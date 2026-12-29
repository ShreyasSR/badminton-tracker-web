-- Matches move out of my_stats into their own paged list.
CREATE OR REPLACE FUNCTION public.app_my_stats(p_user uuid, p_format text, p_from timestamp with time zone DEFAULT NULL::timestamp with time zone, p_to timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
  with me as (select p_user as id),
  every as (
    select m.id, m.session_id, m.created_at, mp.team, s.starts_at, s.venue_id,
           case when mp.team = 'A' then m.score_a else m.score_b end as pf,
           case when mp.team = 'A' then m.score_b else m.score_a end as pa
    from public.match_players mp
    join public.matches m on m.id = mp.match_id
    join public.sessions s on s.id = m.session_id
    where mp.user_id = (select id from me) and m.status = 'completed'
      and (p_format = 'all' or p_format = (
        select case when count(*) filter (where x.team = 'A') = 1 and count(*) filter (where x.team = 'B') = 1 then '1v1'
                    when count(*) filter (where x.team = 'A') = 2 and count(*) filter (where x.team = 'B') = 2 then '2v2'
                    -- '2v1' = their pair against one person, '1v2' = alone against a pair
                    when count(*) filter (where x.team = mp.team) = 2 then '2v1' else '1v2' end
        from public.match_players x where x.match_id = m.id))
  ),
  -- the dates asked for, by when the session started
  mine as (
    select * from every where (p_from is null or starts_at >= p_from) and (p_to is null or starts_at < p_to)
  ),
  res as (
    select *, case when pf > pa then 'W' when pf < pa then 'L' else 'D' end as r,
           row_number() over (order by created_at desc, id desc) as n
    from mine
  ),
  runs as (select r, n, n - row_number() over (partition by r order by n) as grp from res),
  others as (
    select (o.team = res.team) as partner, coalesce(o.user_id::text, o.display_name) as k,
           coalesce(u.display_name, o.display_name) as name, res.r
    from res
    join public.match_players o on o.match_id = res.id and o.user_id is distinct from (select id from me)
    left join public.users u on u.id = o.user_id
  ),
  tally as (
    select partner, k, max(name) as name, count(*)::int as played,
           (count(*) filter (where r = 'W'))::int as won, (count(*) filter (where r = 'D'))::int as drawn
    from others group by partner, k having count(*) >= 3
  ),
  -- Union of the top 10 under each of the six orderings; each player is kept once.
  ranked as (
    select t.*,
      row_number() over (partition by partner order by played desc, won desc, lower(name) collate "C", k) as r1,
      row_number() over (partition by partner order by played asc, won desc, lower(name) collate "C", k) as r2,
      row_number() over (partition by partner order by won desc, played desc, lower(name) collate "C", k) as r3,
      row_number() over (partition by partner order by won asc, played desc, lower(name) collate "C", k) as r4,
      row_number() over (partition by partner order by won::float8 / played desc, played desc, won desc, lower(name) collate "C", k) as r5,
      row_number() over (partition by partner order by won::float8 / played asc, played desc, won desc, lower(name) collate "C", k) as r6
    from tally t
  ),
  kept as (select * from ranked where least(r1, r2, r3, r4, r5, r6) <= 10)
  select jsonb_build_object(
    'played', (select count(*) from res),
    'won', (select count(*) from res where r = 'W'),
    'lost', (select count(*) from res where r = 'L'),
    'drawn', (select count(*) from res where r = 'D'),
    'points_for', (select coalesce(sum(pf), 0) from res),
    'points_against', (select coalesce(sum(pa), 0) from res),
    'sessions', (select count(distinct session_id) from res),
    -- win rate by session over all dates, the last 30, oldest first
    'trend', coalesce((select jsonb_agg(jsonb_build_object('at', t.starts_at, 'played', t.played, 'won', t.won) order by t.starts_at)
                         from (select starts_at, count(*)::int as played, (count(*) filter (where pf > pa))::int as won
                                 from every group by session_id, starts_at order by starts_at desc limit 30) t), '[]'::jsonb),
    'form', coalesce((select jsonb_agg(r order by n) from res where n <= 10), '[]'::jsonb),
    'streak', (select jsonb_build_object('result', f.r, 'count', (select count(*) from runs x where x.r = f.r and x.grp = f.grp))
                 from runs f where f.n = 1),
    'best_win_streak', coalesce((select max(c) from (select count(*) as c from runs where r = 'W' group by grp) w), 0),
    -- chosen from everyone (at least 3 matches together), not only from the rows sent below
    'best_partner', (select jsonb_build_object('name', name, 'played', played, 'won', won) from tally where partner and played >= 3
                      order by won::float8 / played desc, played desc, lower(name) collate "C", k limit 1),
    'toughest_opponent', (select jsonb_build_object('name', name, 'played', played, 'won', won) from tally where not partner and played >= 3
                           order by won::float8 / played, played desc, lower(name) collate "C", k limit 1),
    'partners', coalesce((select jsonb_agg(jsonb_build_object('k', k, 'name', name, 'played', played, 'won', won, 'drawn', drawn) order by r1)
                            from kept where partner), '[]'::jsonb),
    'opponents', coalesce((select jsonb_agg(jsonb_build_object('k', k, 'name', name, 'played', played, 'won', won, 'drawn', drawn) order by r1)
                             from kept where not partner), '[]'::jsonb));
$function$;

create function public.my_matches(p_token text, p_format text default 'all', p_from timestamptz default null, p_to timestamptz default null, p_offset int default 0)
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
    page as (
      select *, row_number() over (order by starts_at desc, session_id, created_at desc, id desc) as n from mine
       order by n limit 10 offset greatest(coalesce(p_offset, 0), 0)
    )
    select jsonb_build_object('total', (select count(*) from mine), 'matches', coalesce((
      select jsonb_agg(jsonb_build_object('id', r.id, 'session', r.session_id, 'at', r.starts_at, 'venue', v.name, 'pf', r.pf, 'pa', r.pa,
               'mine', (select coalesce(jsonb_agg(coalesce(u.display_name, o.display_name) order by lower(coalesce(u.display_name, o.display_name))), '[]'::jsonb)
                          from public.match_players o left join public.users u on u.id = o.user_id
                         where o.match_id = r.id and o.team = r.team and o.user_id is distinct from v_me),
               'theirs', (select coalesce(jsonb_agg(coalesce(u.display_name, o.display_name) order by lower(coalesce(u.display_name, o.display_name))), '[]'::jsonb)
                            from public.match_players o left join public.users u on u.id = o.user_id
                           where o.match_id = r.id and o.team <> r.team)) order by r.n)
        from page r left join public.venues v on v.id = r.venue_id), '[]'::jsonb)));
end $$;
revoke all on function public.my_matches(text, text, timestamptz, timestamptz, int) from public;
grant execute on function public.my_matches(text, text, timestamptz, timestamptz, int) to anon, authenticated;
notify pgrst, 'reload schema';
