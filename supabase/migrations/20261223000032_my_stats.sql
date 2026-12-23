-- The signed-in player's own record. Takes no user id, so nobody can ask about someone else.
create or replace function public.my_stats(p_token text)
returns jsonb
language sql
stable
security definer
set search_path = public, extensions
as $$
  with me as (select public.app_user_from_token(p_token) as id),
  mine as (
    select m.id, m.session_id, m.created_at, mp.team,
           case when mp.team = 'A' then m.score_a else m.score_b end as pf,
           case when mp.team = 'A' then m.score_b else m.score_a end as pa
    from public.match_players mp
    join public.matches m on m.id = mp.match_id
    where mp.user_id = (select id from me) and m.status = 'completed'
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
  )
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
    'partners', coalesce((select jsonb_agg(jsonb_build_object('name', name, 'played', played, 'won', won, 'drawn', drawn) order by played desc, won desc, name)
                            from tally where partner), '[]'::jsonb),
    'opponents', coalesce((select jsonb_agg(jsonb_build_object('name', name, 'played', played, 'won', won, 'drawn', drawn) order by played desc, won desc, name)
                             from tally where not partner), '[]'::jsonb));
$$;
revoke all on function public.my_stats(text) from public;
grant execute on function public.my_stats(text) to anon, authenticated;
