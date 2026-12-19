-- Games and matches: versioned writes with history snapshots.
-- Error codes: unauthenticated, forbidden, not_found, invalid_input (detail = field),
-- game_closed, window_expired, version_conflict.

-- Snapshot helpers -----------------------------------------------------------
create or replace function public.app_match_json(p_match_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = public, extensions
as $$
  select jsonb_build_object(
    'id', m.id, 'score_a', m.score_a, 'score_b', m.score_b,
    'created_at', m.created_at, 'updated_at', m.updated_at,
    'team_a', coalesce((select jsonb_agg(jsonb_build_object('user_id', mp.user_id, 'name', mp.display_name) order by mp.slot)
                        from public.match_players mp where mp.match_id = m.id and mp.team = 'A'), '[]'::jsonb),
    'team_b', coalesce((select jsonb_agg(jsonb_build_object('user_id', mp.user_id, 'name', mp.display_name) order by mp.slot)
                        from public.match_players mp where mp.match_id = m.id and mp.team = 'B'), '[]'::jsonb))
  from public.matches m where m.id = p_match_id;
$$;

create or replace function public.app_game_snapshot(p_game_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = public, extensions
as $$
  select jsonb_build_object(
    'game', jsonb_build_object(
      'id', g.id, 'title', g.title, 'status', g.status, 'version', g.version,
      'created_at', g.created_at, 'expires_at', g.expires_at, 'closed_at', g.closed_at,
      'created_by', g.created_by,
      'created_by_name', (select u.display_name from public.users u where u.id = g.created_by)),
    'players', coalesce((select jsonb_agg(jsonb_build_object('user_id', gp.user_id, 'name', gp.display_name)
                                          order by gp.display_name, gp.id)
                         from public.game_players gp where gp.game_id = g.id), '[]'::jsonb),
    'matches', coalesce((select jsonb_agg(public.app_match_json(m.id) order by m.created_at, m.id)
                         from public.matches m where m.game_id = g.id), '[]'::jsonb))
  from public.games g where g.id = p_game_id;
$$;

-- Standings from any snapshot (live or historical). Same ordering as the original tracker:
-- wins, win rate, point difference, games played, name.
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

create or replace function public.app_game_payload(p_game_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare
  s jsonb := public.app_game_snapshot(p_game_id);
  g public.games;
begin
  if s is null then raise exception 'not_found'; end if;
  select * into g from public.games where id = p_game_id;
  s := jsonb_set(s, '{game,is_live}', to_jsonb(g.status = 'open' and g.expires_at > now()));
  return s || jsonb_build_object('standings', public.app_standings(s));
end $$;

-- Version writer: bump version and append a history row with a full snapshot.
create or replace function public.app_write_version(p_game_id uuid, p_action text, p_actor uuid, p_changes jsonb)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v int;
begin
  update public.games set version = version + 1 where id = p_game_id returning version into v;
  insert into public.game_history (game_id, version, action, actor_id, actor_name, changes, snapshot)
  values (p_game_id, v, p_action, p_actor,
          coalesce((select display_name from public.users where id = p_actor), 'unknown'),
          p_changes, public.app_game_snapshot(p_game_id));
end $$;

-- Lock the game, then check permission, window, and version (in that order).
create or replace function public.app_game_for_write(p_user uuid, p_game_id uuid, p_permission text, p_expected int)
returns public.games
language plpgsql
security definer
set search_path = public, extensions
as $$
declare g public.games;
begin
  select * into g from public.games where id = p_game_id for update;
  if g.id is null then raise exception 'not_found'; end if;
  if not public.app_can(p_user, p_permission, p_game_id) then raise exception 'forbidden'; end if;
  if p_expected is null then raise exception 'invalid_input' using detail = 'expected_version'; end if;
  if not public.app_bypasses_window(p_user) then
    if g.status = 'closed' then raise exception 'game_closed'; end if;
    if g.expires_at <= now() then raise exception 'window_expired'; end if;
  end if;
  if g.version <> p_expected then raise exception 'version_conflict'; end if;
  return g;
end $$;

-- Matches may be 1v1, 1v2, 2v1 or 2v2 between game participants.
create or replace function public.app_validate_match(p_game_id uuid, p_a uuid[], p_b uuid[], p_sa int, p_sb int)
returns void
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare v_all uuid[];
begin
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
  if p_sa is null or p_sb is null or p_sa < 0 or p_sb < 0 or p_sa = p_sb then
    raise exception 'invalid_input' using detail = 'scores';
  end if;
end $$;

create or replace function public.app_set_match_players(p_match_id uuid, p_game_id uuid, p_a uuid[], p_b uuid[])
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  delete from public.match_players where match_id = p_match_id;
  insert into public.match_players (match_id, slot, user_id, display_name, team)
  select p_match_id, t.ord::smallint, gp.user_id, gp.display_name, 'A'
  from unnest(p_a) with ordinality as t(uid, ord)
  join public.game_players gp on gp.game_id = p_game_id and gp.user_id = t.uid;
  insert into public.match_players (match_id, slot, user_id, display_name, team)
  select p_match_id, (t.ord + 2)::smallint, gp.user_id, gp.display_name, 'B'
  from unnest(p_b) with ordinality as t(uid, ord)
  join public.game_players gp on gp.game_id = p_game_id and gp.user_id = t.uid;
end $$;

-- Games ----------------------------------------------------------------------
create or replace function public.create_game(p_token text, p_title text, p_player_ids uuid[])
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_me uuid := public.app_user_from_token(p_token);
  v_title text := btrim(coalesce(p_title, ''));
  v_ids uuid[];
  v_game uuid;
begin
  if not public.app_can(v_me, 'add_games') then raise exception 'forbidden'; end if;
  if length(v_title) not between 1 and 60 then raise exception 'invalid_input' using detail = 'title'; end if;
  select coalesce(array_agg(distinct x), '{}') into v_ids from unnest(coalesce(p_player_ids, '{}')) x where x is not null;
  if cardinality(v_ids) not between 2 and 30
     or (select count(*) from public.users where id = any(v_ids) and active) <> cardinality(v_ids) then
    raise exception 'invalid_input' using detail = 'players';
  end if;

  insert into public.games (title, created_by, version) values (v_title, v_me, 0) returning id into v_game;
  insert into public.game_players (game_id, user_id, display_name)
  select v_game, u.id, u.display_name from public.users u where u.id = any(v_ids);

  perform public.app_write_version(v_game, 'game_created', v_me, jsonb_build_object(
    'after', jsonb_build_object('title', v_title,
      'players', (select jsonb_agg(display_name order by display_name) from public.game_players where game_id = v_game))));
  return public.app_game_payload(v_game);
end $$;

create or replace function public.update_game(p_token text, p_game_id uuid, p_title text, p_expected_version int)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_me uuid := public.app_user_from_token(p_token);
  v_title text := btrim(coalesce(p_title, ''));
  g public.games;
begin
  g := public.app_game_for_write(v_me, p_game_id, 'edit_games', p_expected_version);
  if length(v_title) not between 1 and 60 then raise exception 'invalid_input' using detail = 'title'; end if;
  if v_title <> g.title then
    update public.games set title = v_title where id = p_game_id;
    perform public.app_write_version(p_game_id, 'game_updated', v_me,
      jsonb_build_object('before', jsonb_build_object('title', g.title), 'after', jsonb_build_object('title', v_title)));
  end if;
  return public.app_game_payload(p_game_id);
end $$;

create or replace function public.set_game_players(p_token text, p_game_id uuid, p_player_ids uuid[], p_expected_version int)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_me uuid := public.app_user_from_token(p_token);
  v_ids uuid[];
  v_removed text[]; v_added text[];
  g public.games;
begin
  g := public.app_game_for_write(v_me, p_game_id, 'edit_games', p_expected_version);
  select coalesce(array_agg(distinct x), '{}') into v_ids from unnest(coalesce(p_player_ids, '{}')) x where x is not null;
  if cardinality(v_ids) not between 2 and 30
     or (select count(*) from public.users where id = any(v_ids) and active) <> cardinality(v_ids) then
    raise exception 'invalid_input' using detail = 'players';
  end if;

  -- Participants who already played cannot be removed.
  if exists (
    select 1 from public.match_players mp
    join public.matches m on m.id = mp.match_id
    where m.game_id = p_game_id and mp.user_id is not null and not (mp.user_id = any(v_ids))) then
    raise exception 'invalid_input' using detail = 'players_in_matches';
  end if;

  select coalesce(array_agg(display_name order by display_name), '{}') into v_removed
  from public.game_players where game_id = p_game_id and (user_id is null or not (user_id = any(v_ids))) and user_id is not null;
  select coalesce(array_agg(u.display_name order by u.display_name), '{}') into v_added
  from public.users u where u.id = any(v_ids)
    and not exists (select 1 from public.game_players gp where gp.game_id = p_game_id and gp.user_id = u.id);

  if cardinality(v_removed) = 0 and cardinality(v_added) = 0 then
    return public.app_game_payload(p_game_id);
  end if;

  delete from public.game_players where game_id = p_game_id and user_id is not null and not (user_id = any(v_ids));
  insert into public.game_players (game_id, user_id, display_name)
  select p_game_id, u.id, u.display_name from public.users u where u.id = any(v_ids)
    and not exists (select 1 from public.game_players gp where gp.game_id = p_game_id and gp.user_id = u.id);

  perform public.app_write_version(p_game_id,
    case when cardinality(v_removed) = 0 then 'player_added'
         when cardinality(v_added) = 0 then 'player_removed' else 'game_updated' end,
    v_me, jsonb_build_object('added', to_jsonb(v_added), 'removed', to_jsonb(v_removed)));
  return public.app_game_payload(p_game_id);
end $$;

create or replace function public.close_game(p_token text, p_game_id uuid, p_expected_version int)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_me uuid := public.app_user_from_token(p_token);
  g public.games;
begin
  g := public.app_game_for_write(v_me, p_game_id, 'close_games', p_expected_version);
  if g.status = 'closed' then raise exception 'game_closed'; end if;
  update public.games set status = 'closed', closed_at = now() where id = p_game_id;
  perform public.app_write_version(p_game_id, 'game_closed', v_me,
    jsonb_build_object('before', jsonb_build_object('status', 'open'), 'after', jsonb_build_object('status', 'closed')));
  return public.app_game_payload(p_game_id);
end $$;

-- Super admin only: reopening starts a fresh 4-hour window.
create or replace function public.reopen_game(p_token text, p_game_id uuid, p_expected_version int)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_me uuid := public.app_user_from_token(p_token);
  g public.games;
begin
  g := public.app_game_for_write(v_me, p_game_id, 'edit_games', p_expected_version);
  if not public.app_bypasses_window(v_me) then raise exception 'forbidden'; end if;
  update public.games set status = 'open', closed_at = null, expires_at = now() + interval '4 hours' where id = p_game_id;
  perform public.app_write_version(p_game_id, 'game_reopened', v_me,
    jsonb_build_object('before', jsonb_build_object('status', g.status, 'expires_at', g.expires_at),
                       'after', jsonb_build_object('status', 'open', 'expires_at', (select expires_at from public.games where id = p_game_id))));
  return public.app_game_payload(p_game_id);
end $$;

create or replace function public.delete_game(p_token text, p_game_id uuid)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_me uuid := public.app_user_from_token(p_token);
begin
  if not exists (select 1 from public.games where id = p_game_id) then raise exception 'not_found'; end if;
  if not public.app_can(v_me, 'delete_games', p_game_id) then raise exception 'forbidden'; end if;
  delete from public.games where id = p_game_id;
end $$;

-- Matches --------------------------------------------------------------------
create or replace function public.add_match(
  p_token text, p_game_id uuid, p_team_a uuid[], p_team_b uuid[], p_score_a int, p_score_b int, p_expected_version int)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_me uuid := public.app_user_from_token(p_token);
  v_match uuid;
  g public.games;
begin
  g := public.app_game_for_write(v_me, p_game_id, 'add_matches', p_expected_version);
  perform public.app_validate_match(p_game_id, p_team_a, p_team_b, p_score_a, p_score_b);
  insert into public.matches (game_id, score_a, score_b, created_by, updated_by)
  values (p_game_id, p_score_a, p_score_b, v_me, v_me) returning id into v_match;
  perform public.app_set_match_players(v_match, p_game_id, p_team_a, p_team_b);
  perform public.app_write_version(p_game_id, 'match_added', v_me,
    jsonb_build_object('after', public.app_match_json(v_match)));
  return public.app_game_payload(p_game_id);
end $$;

create or replace function public.edit_match(
  p_token text, p_match_id uuid, p_team_a uuid[], p_team_b uuid[], p_score_a int, p_score_b int, p_expected_version int)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_me uuid := public.app_user_from_token(p_token);
  v_game uuid;
  v_before jsonb;
  g public.games;
begin
  select game_id into v_game from public.matches where id = p_match_id;
  if v_game is null then raise exception 'not_found'; end if;
  g := public.app_game_for_write(v_me, v_game, 'edit_matches', p_expected_version);
  perform public.app_validate_match(v_game, p_team_a, p_team_b, p_score_a, p_score_b);
  v_before := public.app_match_json(p_match_id);
  update public.matches set score_a = p_score_a, score_b = p_score_b, updated_by = v_me, updated_at = now()
  where id = p_match_id;
  perform public.app_set_match_players(p_match_id, v_game, p_team_a, p_team_b);
  perform public.app_write_version(v_game, 'match_edited', v_me,
    jsonb_build_object('before', v_before, 'after', public.app_match_json(p_match_id)));
  return public.app_game_payload(v_game);
end $$;

create or replace function public.delete_match(p_token text, p_match_id uuid, p_expected_version int)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_me uuid := public.app_user_from_token(p_token);
  v_game uuid;
  v_before jsonb;
  g public.games;
begin
  select game_id into v_game from public.matches where id = p_match_id;
  if v_game is null then raise exception 'not_found'; end if;
  g := public.app_game_for_write(v_me, v_game, 'delete_matches', p_expected_version);
  v_before := public.app_match_json(p_match_id);
  delete from public.matches where id = p_match_id;
  perform public.app_write_version(v_game, 'match_deleted', v_me, jsonb_build_object('before', v_before));
  return public.app_game_payload(v_game);
end $$;

-- Grants ---------------------------------------------------------------------
revoke execute on function public.app_match_json(uuid) from public, anon, authenticated;
revoke execute on function public.app_game_snapshot(uuid) from public, anon, authenticated;
revoke execute on function public.app_standings(jsonb) from public, anon, authenticated;
revoke execute on function public.app_game_payload(uuid) from public, anon, authenticated;
revoke execute on function public.app_write_version(uuid, text, uuid, jsonb) from public, anon, authenticated;
revoke execute on function public.app_game_for_write(uuid, uuid, text, int) from public, anon, authenticated;
revoke execute on function public.app_validate_match(uuid, uuid[], uuid[], int, int) from public, anon, authenticated;
revoke execute on function public.app_set_match_players(uuid, uuid, uuid[], uuid[]) from public, anon, authenticated;

grant execute on function public.create_game(text, text, uuid[]) to anon, authenticated;
grant execute on function public.update_game(text, uuid, text, int) to anon, authenticated;
grant execute on function public.set_game_players(text, uuid, uuid[], int) to anon, authenticated;
grant execute on function public.close_game(text, uuid, int) to anon, authenticated;
grant execute on function public.reopen_game(text, uuid, int) to anon, authenticated;
grant execute on function public.delete_game(text, uuid) to anon, authenticated;
grant execute on function public.add_match(text, uuid, uuid[], uuid[], int, int, int) to anon, authenticated;
grant execute on function public.edit_match(text, uuid, uuid[], uuid[], int, int, int) to anon, authenticated;
grant execute on function public.delete_match(text, uuid, int) to anon, authenticated;
