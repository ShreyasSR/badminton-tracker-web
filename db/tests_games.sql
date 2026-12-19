-- Game/match tests. One transaction; always rolls back (expect message TESTS_PASSED).
--   supabase db query --remote --yes -f db/tests_games.sql
create or replace function pg_temp.fails(p_sql text, p_code text) returns boolean
language plpgsql as $$
begin
  execute p_sql;
  return false;
exception when others then
  return sqlerrm = p_code;
end $$;

do $$
declare
  sa uuid; ada uuid; adb uuid; p1 uuid; p2 uuid; p3 uuid; p4 uuid; p5 uuid;
  t_sa text; t_a text; t_b text; t_1 text; t_5 text;
  g jsonb; gid uuid; mid uuid; v int; n int; s jsonb;
  hp text := extensions.crypt('passcode1', extensions.gen_salt('bf'));
begin
  insert into public.users (username, display_name, passcode_hash, role) values
    ('g_root', 'Root', hp, 'super_admin'), ('g_ada', 'Ada', hp, 'admin'), ('g_adb', 'Adb', hp, 'admin'),
    ('g_p1', 'P1', hp, 'player'), ('g_p2', 'P2', hp, 'player'), ('g_p3', 'P3', hp, 'player'),
    ('g_p4', 'P4', hp, 'player'), ('g_p5', 'P5', hp, 'player');
  select id into sa  from public.users where username = 'g_root';
  select id into ada from public.users where username = 'g_ada';
  select id into adb from public.users where username = 'g_adb';
  select id into p1 from public.users where username = 'g_p1';
  select id into p2 from public.users where username = 'g_p2';
  select id into p3 from public.users where username = 'g_p3';
  select id into p4 from public.users where username = 'g_p4';
  select id into p5 from public.users where username = 'g_p5';
  t_sa := public.login('g_root', 'passcode1')->>'token';
  t_a  := public.login('g_ada', 'passcode1')->>'token';
  t_b  := public.login('g_adb', 'passcode1')->>'token';
  t_1  := public.login('g_p1', 'passcode1')->>'token';
  t_5  := public.login('g_p5', 'passcode1')->>'token';

  -- create ---------------------------------------------------------------
  assert pg_temp.fails(format('select public.create_game(%L, %L, %L)', t_1, 'x', array[p1,p2]::uuid[]), 'forbidden'), 'player cannot create game';
  assert pg_temp.fails(format('select public.create_game(%L, %L, %L)', t_a, 'x', array[p1]::uuid[]), 'invalid_input'), 'need 2+ players';
  g := public.create_game(t_a, 'Saturday', array[p1,p2,p3,p4]::uuid[]);
  gid := (g->'game'->>'id')::uuid;
  assert (g->'game'->>'version')::int = 1, 'created at version 1';
  assert (g->'game'->>'is_live')::boolean, 'live';
  assert (g->'game'->>'expires_at')::timestamptz between now() + interval '3 hours 59 minutes' and now() + interval '4 hours 1 minute', '4h window';
  assert jsonb_array_length(g->'players') = 4, '4 participants';

  -- matches: formats -----------------------------------------------------
  g := public.add_match(t_1, gid, array[p1,p2]::uuid[], array[p3,p4]::uuid[], 21, 15, 1);   -- 2v2 by participant
  assert (g->'game'->>'version')::int = 2, 'v2 after match';
  g := public.add_match(t_1, gid, array[p1]::uuid[], array[p3,p4]::uuid[], 21, 19, 2);      -- 1v2
  g := public.add_match(t_1, gid, array[p2,p1]::uuid[], array[p4]::uuid[], 10, 21, 3);       -- 2v1
  g := public.add_match(t_1, gid, array[p1]::uuid[], array[p2]::uuid[], 21, 5, 4);           -- 1v1
  v := 5;
  assert pg_temp.fails(format('select public.add_match(%L,%L,%L,%L,21,5,%s)', t_1, gid, array[p1,p2,p3]::uuid[], array[p4]::uuid[], v), 'invalid_input'), '3 on a side rejected';
  assert pg_temp.fails(format('select public.add_match(%L,%L,%L,%L,21,5,%s)', t_1, gid, '{}'::uuid[], array[p4]::uuid[], v), 'invalid_input'), 'empty side rejected';
  assert pg_temp.fails(format('select public.add_match(%L,%L,%L,%L,21,5,%s)', t_1, gid, array[p1]::uuid[], array[p1]::uuid[], v), 'invalid_input'), 'same player both sides rejected';
  assert pg_temp.fails(format('select public.add_match(%L,%L,%L,%L,21,21,%s)', t_1, gid, array[p1]::uuid[], array[p2]::uuid[], v), 'invalid_input'), 'tie rejected';
  assert pg_temp.fails(format('select public.add_match(%L,%L,%L,%L,21,5,%s)', t_1, gid, array[p1]::uuid[], array[p5]::uuid[], v), 'invalid_input'), 'non-participant opponent rejected';
  assert pg_temp.fails(format('select public.add_match(%L,%L,%L,%L,21,5,%s)', t_5, gid, array[p1]::uuid[], array[p2]::uuid[], v), 'forbidden'), 'non-participant cannot add';
  assert pg_temp.fails(format('select public.add_match(%L,%L,%L,%L,21,5,%s)', t_1, gid, array[p1]::uuid[], array[p2]::uuid[], 2), 'version_conflict'), 'stale version rejected';

  -- standings ------------------------------------------------------------
  s := g->'standings';
  assert s->0->>'name' = 'P1', 'P1 leads standings: ' || (s->0->>'name');
  assert (s->0->>'played')::int = 4 and (s->0->>'won')::int = 3, 'P1 3-1';
  assert (select (e->>'diff')::int from jsonb_array_elements(s) e where e->>'name' = 'P3') = -8, 'P3 point diff -8';

  -- edit / delete permissions ---------------------------------------------
  select (g->'matches'->0->>'id')::uuid into mid;
  g := public.edit_match(t_1, mid, array[p1,p2]::uuid[], array[p3,p4]::uuid[], 21, 19, 5);
  assert (g->'game'->>'version')::int = 6, 'edit bumps version';
  assert pg_temp.fails(format('select public.delete_match(%L,%L,6)', t_1, mid), 'forbidden'), 'player cannot delete match';
  assert pg_temp.fails(format('select public.delete_match(%L,%L,6)', t_b, mid), 'forbidden'), 'other admin cannot delete';
  assert pg_temp.fails(format('select public.update_game(%L,%L,%L,6)', t_1, gid, 'Hacked'), 'forbidden'), 'player cannot edit game';
  assert pg_temp.fails(format('select public.close_game(%L,%L,6)', t_1, gid), 'forbidden'), 'player cannot close';
  assert pg_temp.fails(format('select public.update_game(%L,%L,%L,6)', t_b, gid, 'Hacked'), 'forbidden'), 'admin cannot edit others game';
  assert pg_temp.fails(format('select public.close_game(%L,%L,6)', t_b, gid), 'forbidden'), 'admin cannot close others game';
  assert pg_temp.fails(format('select public.delete_game(%L,%L)', t_a, gid), 'forbidden'), 'admin cannot delete game';

  g := public.update_game(t_a, gid, 'Saturday Night', 6);
  assert g->'game'->>'title' = 'Saturday Night' and (g->'game'->>'version')::int = 7, 'owner renames';
  g := public.update_game(t_a, gid, 'Saturday Night', 7);                      -- no-op: no version bump
  assert (g->'game'->>'version')::int = 7, 'no-op does not bump';

  -- participants -----------------------------------------------------------
  assert pg_temp.fails(format('select public.set_game_players(%L,%L,%L,7)', t_a, gid, array[p1,p2,p3]::uuid[]), 'invalid_input'), 'cannot remove player with matches';
  g := public.set_game_players(t_a, gid, array[p1,p2,p3,p4,p5]::uuid[], 7);
  assert jsonb_array_length(g->'players') = 5 and (g->'game'->>'version')::int = 8, 'player added';
  g := public.add_match(t_5, gid, array[p5]::uuid[], array[p1]::uuid[], 21, 18, 8);
  assert (g->'game'->>'version')::int = 9, 'new participant can add';

  -- history ----------------------------------------------------------------
  select count(*) into n from public.game_history where game_id = gid;
  assert n = 9, 'one history row per version, got ' || n;
  assert (select action from public.game_history where game_id = gid and version = 1) = 'game_created', 'v1 is creation';
  assert (select jsonb_array_length(snapshot->'matches') from public.game_history where game_id = gid and version = 1) = 0, 'v1 snapshot has no matches';
  assert (select jsonb_array_length(snapshot->'matches') from public.game_history where game_id = gid and version = 5) = 4, 'v5 snapshot has 4 matches';
  assert (select changes->'before'->>'score_b' from public.game_history where game_id = gid and version = 6) = '15', 'edit history has before value';
  assert (select changes->'after'->>'score_b' from public.game_history where game_id = gid and version = 6) = '19', 'edit history has after value';
  assert (select actor_name from public.game_history where game_id = gid and version = 6) = 'P1', 'actor recorded';
  assert pg_temp.fails(format('update public.game_history set action = %L where game_id = %L', 'game_closed', gid), 'game_history is append-only'), 'history is immutable';
  assert pg_temp.fails(format('delete from public.game_history where game_id = %L', gid), 'game_history is append-only'), 'history cannot be deleted directly';

  -- admin deletes a match, close, closed rules ------------------------------
  select (g->'matches'->0->>'id')::uuid into mid;
  g := public.delete_match(t_a, mid, 9);
  assert (g->'game'->>'version')::int = 10 and jsonb_array_length(g->'matches') = 4, 'owner deletes match';
  g := public.close_game(t_a, gid, 10);
  assert g->'game'->>'status' = 'closed' and not (g->'game'->>'is_live')::boolean, 'closed, not live';
  assert pg_temp.fails(format('select public.add_match(%L,%L,%L,%L,21,5,11)', t_1, gid, array[p1]::uuid[], array[p2]::uuid[]), 'game_closed'), 'closed game rejects players';
  assert pg_temp.fails(format('select public.add_match(%L,%L,%L,%L,21,5,11)', t_a, gid, array[p1]::uuid[], array[p2]::uuid[]), 'game_closed'), 'closed game rejects owner';
  g := public.add_match(t_sa, gid, array[p1]::uuid[], array[p2]::uuid[], 21, 5, 11);
  assert (g->'game'->>'version')::int = 12, 'super admin edits closed game';
  assert pg_temp.fails(format('select public.reopen_game(%L,%L,12)', t_a, gid), 'forbidden'), 'only super admin reopens';
  g := public.reopen_game(t_sa, gid, 12);
  assert g->'game'->>'status' = 'open' and (g->'game'->>'is_live')::boolean, 'reopened';

  -- 4-hour window -------------------------------------------------------------
  g := public.create_game(t_a, 'Old', array[p1,p2]::uuid[]);
  gid := (g->'game'->>'id')::uuid;
  update public.games set expires_at = now() - interval '1 minute' where id = gid;
  assert pg_temp.fails(format('select public.add_match(%L,%L,%L,%L,21,5,1)', t_1, gid, array[p1]::uuid[], array[p2]::uuid[]), 'window_expired'), 'expired rejects player';
  assert pg_temp.fails(format('select public.update_game(%L,%L,%L,1)', t_a, gid, 'Late'), 'window_expired'), 'expired rejects owner';
  g := public.add_match(t_sa, gid, array[p1]::uuid[], array[p2]::uuid[], 21, 5, 1);
  assert (g->'game'->>'version')::int = 2, 'super admin edits after window';
  assert not (g->'game'->>'is_live')::boolean, 'expired is not live';

  -- delete game + user keeps participants ------------------------------------
  assert pg_temp.fails(format('select public.delete_game(%L,%L)', t_a, gid), 'forbidden'), 'owner cannot delete';
  perform public.delete_user(t_sa, p2);
  assert (select count(*) from public.game_players where game_id = gid and user_id is null and display_name = 'P2') = 1, 'deleted user stays on participant list by name';
  assert (select count(*) from public.match_players mp join public.matches m on m.id = mp.match_id
          where m.game_id = gid and mp.user_id is null and mp.display_name = 'P2') = 1, 'deleted user stays in match by name';
  assert (public.app_game_payload(gid)->'standings') @> '[{"name":"P2"}]'::jsonb, 'deleted user still in standings';
  perform public.delete_game(t_sa, gid);
  assert not exists (select 1 from public.games where id = gid), 'game deleted';
  assert not exists (select 1 from public.game_history where game_id = gid), 'history cascaded with game';
  assert not exists (select 1 from public.matches where game_id = gid), 'matches cascaded';

  -- API roles cannot reach helpers --------------------------------------------
  assert (select count(*) from information_schema.routine_privileges
          where routine_schema = 'public' and routine_name like 'app\_%' and grantee in ('anon', 'authenticated', 'PUBLIC')) = 0,
         'no app_* helper is executable by API roles';

  raise exception 'TESTS_PASSED';
end $$;
