-- Recent matches: filter by partner, result and venue.
drop function public.my_matches(text, text, timestamptz, timestamptz, int);

create function public.my_matches(p_token text, p_format text default 'all', p_from timestamptz default null, p_to timestamptz default null, p_offset int default 0,
  p_partner text default null, p_result text default null, p_venue uuid default null)
returns jsonb language plpgsql stable security definer set search_path = public, extensions
as $$
declare v_me uuid := public.app_user_from_token(p_token);
begin
  return (
    with mine as (
      select m.id, m.session_id, m.created_at, s.starts_at, s.venue_id, mp.team,
             case when mp.team = 'A' then m.score_a else m.score_b end as pf,
             case when mp.team = 'A' then m.score_b else m.score_a end as pa
        from public.match_players mp
        join public.matches m on m.id = mp.match_id
        join public.sessions s on s.id = m.session_id
       where mp.user_id = v_me and m.status = 'completed'
         and (p_from is null or s.starts_at >= p_from) and (p_to is null or s.starts_at < p_to)
         and (p_format = 'all' or p_format = (
           select case when count(*) filter (where x.team = 'A') = 1 and count(*) filter (where x.team = 'B') = 1 then '1v1'
                       when count(*) filter (where x.team = 'A') = 2 and count(*) filter (where x.team = 'B') = 2 then '2v2'
                       when count(*) filter (where x.team = mp.team) = 2 then '2v1' else '1v2' end
             from public.match_players x where x.match_id = m.id))
    ),
    partners as (
      select r.id, coalesce(o.user_id::text, o.display_name) as k, coalesce(u.display_name, o.display_name) as name
        from mine r
        join public.match_players o on o.match_id = r.id and o.team = r.team and o.user_id is distinct from v_me
        left join public.users u on u.id = o.user_id
    ),
    kept as (
      select * from mine r
       where (p_partner is null or exists (select 1 from partners x where x.id = r.id and x.k = p_partner))
         and (p_result is null or p_result = case when r.pf > r.pa then 'W' when r.pf < r.pa then 'L' else 'D' end)
         and (p_venue is null or r.venue_id = p_venue)
    ),
    page as (
      select *, row_number() over (order by starts_at desc, session_id, created_at desc, id desc) as n from kept
       order by n limit 10 offset greatest(coalesce(p_offset, 0), 0)
    )
    select jsonb_build_object('total', (select count(*) from kept),
      -- what there is to filter by, whatever is chosen now
      'partners', coalesce((select jsonb_agg(jsonb_build_object('k', k, 'name', name) order by lower(name), k)
                              from (select k, max(name) as name from partners group by k) x), '[]'::jsonb),
      'venues', coalesce((select jsonb_agg(jsonb_build_object('id', v.id, 'name', v.name) order by lower(v.name))
                            from public.venues v where v.id in (select venue_id from mine)), '[]'::jsonb),
      'matches', coalesce((
      select jsonb_agg(jsonb_build_object('id', r.id, 'session', r.session_id, 'at', r.starts_at, 'venue', v.name, 'pf', r.pf, 'pa', r.pa,
               'mine', (select coalesce(jsonb_agg(coalesce(u.display_name, o.display_name) order by lower(coalesce(u.display_name, o.display_name))), '[]'::jsonb)
                          from public.match_players o left join public.users u on u.id = o.user_id
                         where o.match_id = r.id and o.team = r.team and o.user_id is distinct from v_me),
               'theirs', (select coalesce(jsonb_agg(coalesce(u.display_name, o.display_name) order by lower(coalesce(u.display_name, o.display_name))), '[]'::jsonb)
                            from public.match_players o left join public.users u on u.id = o.user_id
                           where o.match_id = r.id and o.team <> r.team)) order by r.n)
        from page r left join public.venues v on v.id = r.venue_id), '[]'::jsonb)));
end $$;
revoke all on function public.my_matches(text, text, timestamptz, timestamptz, int, text, text, uuid) from public;
grant execute on function public.my_matches(text, text, timestamptz, timestamptz, int, text, text, uuid) to anon, authenticated;
notify pgrst, 'reload schema';
