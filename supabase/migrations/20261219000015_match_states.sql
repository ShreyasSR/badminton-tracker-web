-- Match states (scheduled / live / completed), live counters (0-50), score cap 50.

alter table public.matches add column if not exists status text not null default 'completed'
  check (status in ('scheduled', 'live', 'completed'));

do $$
declare c text;
begin
  for c in select conname from pg_constraint
           where conrelid = 'public.matches'::regclass and contype = 'c'
             and pg_get_constraintdef(oid) like '%score_a <> score_b%' loop
    execute format('alter table public.matches drop constraint %I', c);
  end loop;
end $$;
alter table public.matches add constraint matches_completed_no_tie check (status <> 'completed' or score_a <> score_b);
alter table public.matches add constraint matches_score_a_max check (score_a <= 50);
alter table public.matches add constraint matches_score_b_max check (score_b <= 50);

insert into public.permissions (key, description) values
  ('score_matches', 'Use the live counters on a live match'),
  ('manage_presence', 'Check players in/out and set their present times')
on conflict (key) do nothing;
insert into public.role_permissions (role, permission, scope) values
  ('player', 'score_matches', 'participant'),
  ('admin', 'score_matches', 'own'),
  ('admin', 'score_matches', 'participant'),
  ('admin', 'manage_presence', 'own'),
  ('super_admin', 'score_matches', 'all'),
  ('super_admin', 'manage_presence', 'all')
on conflict do nothing;

create or replace function public.app_match_json(p_match_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = public, extensions
as $$
  select jsonb_build_object(
    'id', m.id, 'status', m.status, 'score_a', m.score_a, 'score_b', m.score_b,
    'created_at', m.created_at, 'updated_at', m.updated_at,
    'team_a', coalesce((select jsonb_agg(jsonb_build_object('user_id', mp.user_id, 'name', mp.display_name) order by mp.slot)
                        from public.match_players mp where mp.match_id = m.id and mp.team = 'A'), '[]'::jsonb),
    'team_b', coalesce((select jsonb_agg(jsonb_build_object('user_id', mp.user_id, 'name', mp.display_name) order by mp.slot)
                        from public.match_players mp where mp.match_id = m.id and mp.team = 'B'), '[]'::jsonb))
  from public.matches m where m.id = p_match_id;
$$;

-- Standings count completed matches only (older snapshots without a status count as completed).
create or replace function public.app_standings(p_snapshot jsonb)
returns jsonb
language sql
immutable
set search_path = public, extensions
as $$
  with rows as (
    select coalesce(e->>'user_id', 'n:' || (e->>'name')) as k, e->>'name' as nm,
           case when t.team = 'A' then (m->>'score_a')::int else (m->>'score_b')::int end as pf,
           case when t.team = 'A' then (m->>'score_b')::int else (m->>'score_a')::int end as pa
    from jsonb_array_elements(p_snapshot->'matches') m
    cross join lateral (values ('A'), ('B')) as t(team)
    cross join lateral jsonb_array_elements(case when t.team = 'A' then m->'team_a' else m->'team_b' end) e
    where coalesce(m->>'status', 'completed') = 'completed'
  ), agg as (
    select k, max(nm) as nm, count(*)::int as played, (count(*) filter (where pf > pa))::int as won,
           sum(pf)::int as pf, sum(pa)::int as pa
    from rows group by k
  ), allp as (
    select coalesce(p->>'user_id', 'n:' || (p->>'name')) as k, p->>'name' as nm
    from jsonb_array_elements(p_snapshot->'players') p
  ), merged as (
    select coalesce(ap.k, a.k) as k, coalesce(ap.nm, a.nm) as nm,
           coalesce(a.played, 0) as played, coalesce(a.won, 0) as won,
           coalesce(a.pf, 0) as pf, coalesce(a.pa, 0) as pa
    from allp ap full join agg a on a.k = ap.k
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'user_id', case when k like 'n:%' then null else k end,
           'name', nm, 'played', played, 'won', won, 'lost', played - won,
           'points_for', pf, 'points_against', pa, 'diff', pf - pa)
         order by won desc,
                  (case when played > 0 then won::numeric / played else 0 end) desc,
                  (pf - pa) desc, played desc, nm), '[]'::jsonb)
  from merged;
$$;

drop function if exists public.app_validate_match(uuid, uuid[], uuid[], int, int);
create or replace function public.app_validate_match(p_game_id uuid, p_a uuid[], p_b uuid[], p_sa int, p_sb int, p_status text)
returns void
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare v_all uuid[];
begin
  if p_status is null or p_status not in ('scheduled', 'live', 'completed') then
    raise exception 'invalid_input' using detail = 'status';
  end if;
  if p_a is null or p_b is null
     or cardinality(p_a) not between 1 and 2 or cardinality(p_b) not between 1 and 2 then
    raise exception 'invalid_input' using detail = 'teams';
  end if;
  v_all := p_a || p_b;
  if (select count(distinct x) from unnest(v_all) x) <> cardinality(v_all) or null = any(v_all) then
    raise exception 'invalid_input' using detail = 'teams';
  end if;
  if (select count(*) from public.game_players where game_id = p_game_id and user_id = any(v_all)) <> cardinality(v_all) then
    raise exception 'invalid_input' using detail = 'teams';
  end if;
  if p_sa is null or p_sb is null or p_sa < 0 or p_sb < 0 or p_sa > 50 or p_sb > 50
     or (p_status = 'completed' and p_sa = p_sb) then
    raise exception 'invalid_input' using detail = 'scores';
  end if;
end $$;
revoke execute on function public.app_validate_match(uuid, uuid[], uuid[], int, int, text) from public, anon, authenticated;

drop function if exists public.add_match(text, uuid, uuid[], uuid[], int, int, int);
create or replace function public.add_match(
  p_token text, p_game_id uuid, p_team_a uuid[], p_team_b uuid[], p_score_a int, p_score_b int,
  p_expected_version int, p_status text default 'completed')
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_me uuid := public.app_user_from_token(p_token);
  v_match uuid;
  v_sa int := p_score_a;
  v_sb int := p_score_b;
  g public.games;
begin
  g := public.app_game_for_write(v_me, p_game_id, 'add_matches', p_expected_version);
  if p_status = 'scheduled' then v_sa := 0; v_sb := 0; end if;
  perform public.app_validate_match(p_game_id, p_team_a, p_team_b, v_sa, v_sb, p_status);
  insert into public.matches (game_id, score_a, score_b, status, created_by, updated_by)
  values (p_game_id, v_sa, v_sb, p_status, v_me, v_me) returning id into v_match;
  perform public.app_set_match_players(v_match, p_game_id, p_team_a, p_team_b);
  perform public.app_write_version(p_game_id, 'match_added', v_me,
    jsonb_build_object('after', public.app_match_json(v_match)));
  return public.app_game_payload(p_game_id);
end $$;

drop function if exists public.edit_match(text, uuid, uuid[], uuid[], int, int, int);
create or replace function public.edit_match(
  p_token text, p_match_id uuid, p_team_a uuid[], p_team_b uuid[], p_score_a int, p_score_b int,
  p_expected_version int, p_status text default null)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_me uuid := public.app_user_from_token(p_token);
  v_game uuid;
  v_before jsonb;
  v_status text;
  v_sa int := p_score_a;
  v_sb int := p_score_b;
  g public.games;
begin
  select game_id, status into v_game, v_status from public.matches where id = p_match_id;
  if v_game is null then raise exception 'not_found'; end if;
  g := public.app_game_for_write(v_me, v_game, 'edit_matches', p_expected_version);
  v_status := coalesce(p_status, v_status);
  if v_status = 'scheduled' then v_sa := 0; v_sb := 0; end if;
  perform public.app_validate_match(v_game, p_team_a, p_team_b, v_sa, v_sb, v_status);
  v_before := public.app_match_json(p_match_id);
  update public.matches set score_a = v_sa, score_b = v_sb, status = v_status,
         updated_by = v_me, updated_at = clock_timestamp()
  where id = p_match_id;
  perform public.app_set_match_players(p_match_id, v_game, p_team_a, p_team_b);
  perform public.app_write_version(v_game, 'match_edited', v_me,
    jsonb_build_object('before', v_before, 'after', public.app_match_json(p_match_id)));
  return public.app_game_payload(v_game);
end $$;

create or replace function public.set_match_status(p_token text, p_match_id uuid, p_status text, p_expected_version int)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_me uuid := public.app_user_from_token(p_token);
  v_game uuid;
  m public.matches;
  v_before jsonb;
  g public.games;
begin
  select * into m from public.matches where id = p_match_id;
  if m.id is null then raise exception 'not_found'; end if;
  v_game := m.game_id;
  g := public.app_game_for_write(v_me, v_game, 'edit_matches', p_expected_version);
  if p_status is null or p_status not in ('scheduled', 'live', 'completed') then
    raise exception 'invalid_input' using detail = 'status';
  end if;
  if p_status = 'completed' and m.score_a = m.score_b then
    raise exception 'invalid_input' using detail = 'scores';
  end if;
  if p_status <> m.status then
    v_before := public.app_match_json(p_match_id);
    update public.matches set status = p_status where id = p_match_id;
    perform public.app_write_version(v_game, 'match_edited', v_me,
      jsonb_build_object('before', v_before, 'after', public.app_match_json(p_match_id)));
  end if;
  return public.app_game_payload(v_game);
end $$;

-- Live counter: atomic, no version check, no history, no sequence stored.
create or replace function public.adjust_score(p_token text, p_match_id uuid, p_side text, p_delta int)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_me uuid := public.app_user_from_token(p_token);
  m public.matches;
  g public.games;
  r record;
begin
  select * into m from public.matches where id = p_match_id;
  if m.id is null then raise exception 'not_found'; end if;
  select * into g from public.games where id = m.game_id;
  if not public.app_can(v_me, 'score_matches', m.game_id) then raise exception 'forbidden'; end if;
  if p_side is null or p_side not in ('a', 'b') then raise exception 'invalid_input' using detail = 'side'; end if;
  if p_delta is null or p_delta not in (-1, 1) then raise exception 'invalid_input' using detail = 'delta'; end if;
  if not public.app_bypasses_window(v_me) then
    if g.status = 'closed' then raise exception 'game_closed'; end if;
    if g.starts_at > now() then raise exception 'not_started'; end if;
    if g.expires_at <= now() then raise exception 'window_expired'; end if;
  end if;
  if m.status <> 'live' then raise exception 'invalid_input' using detail = 'match_not_live'; end if;

  update public.matches set
    score_a = case when p_side = 'a' then greatest(0, least(50, score_a + p_delta)) else score_a end,
    score_b = case when p_side = 'b' then greatest(0, least(50, score_b + p_delta)) else score_b end
  where id = p_match_id and status = 'live'
  returning score_a, score_b into r;
  if r.score_a is null then raise exception 'invalid_input' using detail = 'match_not_live'; end if;
  return jsonb_build_object('score_a', r.score_a, 'score_b', r.score_b);
end $$;

grant execute on function public.add_match(text, uuid, uuid[], uuid[], int, int, int, text) to anon, authenticated;
grant execute on function public.edit_match(text, uuid, uuid[], uuid[], int, int, int, text) to anon, authenticated;
grant execute on function public.set_match_status(text, uuid, text, int) to anon, authenticated;
grant execute on function public.adjust_score(text, uuid, text, int) to anon, authenticated;
