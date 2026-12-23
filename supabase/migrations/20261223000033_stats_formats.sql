-- Stats per match format, with only the rows any sort order can show.

create or replace function public.app_my_stats(p_user uuid, p_format text)
returns jsonb
language sql
stable
security definer
set search_path = public, extensions
as $$
  with me as (select p_user as id),
  mine as (
    select m.id, m.session_id, m.created_at, mp.team,
           case when mp.team = 'A' then m.score_a else m.score_b end as pf,
           case when mp.team = 'A' then m.score_b else m.score_a end as pa
    from public.match_players mp
    join public.matches m on m.id = mp.match_id
    where mp.user_id = (select id from me) and m.status = 'completed'
      and (p_format = 'all' or p_format = (
        select case when count(*) filter (where x.team = 'A') = 1 and count(*) filter (where x.team = 'B') = 1 then '1v1'
                    when count(*) filter (where x.team = 'A') = 2 and count(*) filter (where x.team = 'B') = 2 then '2v2'
                    else '2v1' end
        from public.match_players x where x.match_id = m.id))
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
    from others group by partner, k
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
    'form', coalesce((select jsonb_agg(r order by n) from res where n <= 10), '[]'::jsonb),
    'streak', (select jsonb_build_object('result', f.r, 'count', (select count(*) from runs x where x.r = f.r and x.grp = f.grp))
                 from runs f where f.n = 1),
    'best_win_streak', coalesce((select max(c) from (select count(*) as c from runs where r = 'W' group by grp) w), 0),
    'partners', coalesce((select jsonb_agg(jsonb_build_object('k', k, 'name', name, 'played', played, 'won', won, 'drawn', drawn) order by r1)
                            from kept where partner), '[]'::jsonb),
    'opponents', coalesce((select jsonb_agg(jsonb_build_object('k', k, 'name', name, 'played', played, 'won', won, 'drawn', drawn) order by r1)
                             from kept where not partner), '[]'::jsonb));
$$;
revoke all on function public.app_my_stats(uuid, text) from public, anon, authenticated;

create or replace function public.my_stats(p_token text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare v_me uuid := public.app_user_from_token(p_token);
begin
  return jsonb_build_object('formats', jsonb_build_object(
    'all', public.app_my_stats(v_me, 'all'), '1v1', public.app_my_stats(v_me, '1v1'),
    '2v1', public.app_my_stats(v_me, '2v1'), '2v2', public.app_my_stats(v_me, '2v2')));
end $$;
