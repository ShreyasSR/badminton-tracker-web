-- Session/match tests. One transaction; always rolls back (expect message TESTS_PASSED).
--   supabase db query --remote --yes -f db/tests_sessions.sql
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
  g jsonb; gid uuid; mid uuid; v int; n int; s jsonb; ts timestamptz; r_live jsonb; r jsonb; ts_n int;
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
  assert pg_temp.fails(format('select public.create_session(%L, %L, %L)', t_a, 'x', array[p1]::uuid[]), 'invalid_input'), 'need 2+ players';
  g := public.create_session(t_a, 'Saturday', array[p1,p2,p3,p4]::uuid[]);
  gid := (g->'session'->>'id')::uuid;
  assert (g->'session'->>'version')::int = 1, 'created at version 1';
  assert (g->'session'->>'is_live')::boolean, 'live';
  assert (g->'session'->>'ends_at')::timestamptz between now() + interval '1 hour 59 minutes' and now() + interval '2 hours 1 minute' and (g->'session'->>'expires_at')::timestamptz between now() + interval '2 hours 29 minutes' and now() + interval '2 hours 31 minutes', 'default end is 2 h after the start; the window closes 30 minutes later';
  assert jsonb_array_length(g->'players') = 4, '4 participants';

  -- matches: formats -----------------------------------------------------
  g := public.add_match(t_1, gid, array[p1,p2]::uuid[], array[p3,p4]::uuid[], 21, 15, 1);   -- 2v2 by participant
  assert (g->'session'->>'version')::int = 2, 'v2 after match';
  g := public.add_match(t_1, gid, array[p1]::uuid[], array[p3,p4]::uuid[], 21, 19, 2);      -- 1v2
  g := public.add_match(t_1, gid, array[p2,p1]::uuid[], array[p4]::uuid[], 10, 21, 3);       -- 2v1
  g := public.add_match(t_1, gid, array[p1]::uuid[], array[p2]::uuid[], 21, 5, 4);           -- 1v1
  v := 5;
  assert pg_temp.fails(format('select public.add_match(%L,%L,%L,%L,21,5,%s)', t_1, gid, array[p1,p2,p3]::uuid[], array[p4]::uuid[], v), 'invalid_input'), '3 on a side rejected';
  assert pg_temp.fails(format('select public.add_match(%L,%L,%L,%L,21,5,%s)', t_1, gid, '{}'::uuid[], array[p4]::uuid[], v), 'invalid_input'), 'empty side rejected';
  assert pg_temp.fails(format('select public.add_match(%L,%L,%L,%L,21,5,%s)', t_1, gid, array[p1]::uuid[], array[p1]::uuid[], v), 'invalid_input'), 'same player both sides rejected';
  assert pg_temp.fails(format('select public.add_match(%L,%L,%L,%L,0,0,%s)', t_1, gid, array[p1]::uuid[], array[p2]::uuid[], v), 'invalid_input'), '0-0 is not a result';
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
  assert (g->'session'->>'version')::int = 6, 'edit bumps version';
  assert pg_temp.fails(format('select public.delete_match(%L,%L,6)', t_1, mid), 'forbidden'), 'player cannot delete match';
  assert pg_temp.fails(format('select public.delete_match(%L,%L,6)', t_b, mid), 'forbidden'), 'other admin cannot delete';
  assert pg_temp.fails(format('select public.update_session(%L,%L,%L,6)', t_1, gid, 'Hacked'), 'forbidden'), 'player cannot edit session';
  assert pg_temp.fails(format('select public.close_session(%L,%L,6)', t_1, gid), 'forbidden'), 'player cannot close';
  assert pg_temp.fails(format('select public.update_session(%L,%L,%L,6)', t_b, gid, 'Hacked'), 'forbidden'), 'admin cannot edit others session';
  assert pg_temp.fails(format('select public.close_session(%L,%L,6)', t_b, gid), 'forbidden'), 'admin cannot close others session';
  assert pg_temp.fails(format('select public.delete_session(%L,%L)', t_a, gid), 'forbidden'), 'admin cannot delete session';

  g := public.update_session(t_a, gid, 'Saturday Night', 6);
  assert g->'session'->>'title' = 'Saturday Night' and (g->'session'->>'version')::int = 7, 'owner renames';
  g := public.update_session(t_a, gid, 'Saturday Night', 7);                      -- no-op: no version bump
  assert (g->'session'->>'version')::int = 7, 'no-op does not bump';

  -- participants -----------------------------------------------------------
  assert pg_temp.fails(format('select public.set_session_players(%L,%L,%L,7)', t_a, gid, array[p1,p2,p3]::uuid[]), 'invalid_input'), 'cannot remove player with matches';
  g := public.set_session_players(t_a, gid, array[p1,p2,p3,p4,p5]::uuid[], 7);
  assert jsonb_array_length(g->'players') = 5 and (g->'session'->>'version')::int = 8, 'player added';
  g := public.add_match(t_5, gid, array[p5]::uuid[], array[p1]::uuid[], 21, 18, 8);
  assert (g->'session'->>'version')::int = 9, 'new participant can add';

  -- history ----------------------------------------------------------------
  select count(*) into n from public.session_history where session_id = gid;
  assert n = 9, 'one history row per version, got ' || n;
  assert (select action from public.session_history where session_id = gid and version = 1) = 'session_created', 'v1 is creation';
  assert (select jsonb_array_length(snapshot->'matches') from public.session_history where session_id = gid and version = 1) = 0, 'v1 snapshot has no matches';
  assert (select jsonb_array_length(snapshot->'matches') from public.session_history where session_id = gid and version = 5) = 4, 'v5 snapshot has 4 matches';
  assert (select changes->'before'->>'score_b' from public.session_history where session_id = gid and version = 6) = '15', 'edit history has before value';
  assert (select changes->'after'->>'score_b' from public.session_history where session_id = gid and version = 6) = '19', 'edit history has after value';
  assert (select actor_name from public.session_history where session_id = gid and version = 6) = 'P1', 'actor recorded';
  assert pg_temp.fails(format('update public.session_history set action = %L where session_id = %L', 'session_closed', gid), 'session_history is append-only'), 'history is immutable';
  assert pg_temp.fails(format('delete from public.session_history where session_id = %L', gid), 'session_history is append-only'), 'history cannot be deleted directly';

  -- admin deletes a match, close, closed rules ------------------------------
  select (g->'matches'->0->>'id')::uuid into mid;
  g := public.delete_match(t_a, mid, 9);
  assert (g->'session'->>'version')::int = 10 and jsonb_array_length(g->'matches') = 4, 'owner deletes match';
  g := public.close_session(t_a, gid, 10);
  assert g->'session'->>'status' = 'closed' and not (g->'session'->>'is_live')::boolean, 'closed, not live';
  assert pg_temp.fails(format('select public.add_match(%L,%L,%L,%L,21,5,11)', t_1, gid, array[p1]::uuid[], array[p2]::uuid[]), 'session_closed'), 'closed session rejects players';
  assert pg_temp.fails(format('select public.add_match(%L,%L,%L,%L,21,5,11)', t_a, gid, array[p1]::uuid[], array[p2]::uuid[]), 'session_closed'), 'closed session rejects owner';
  g := public.add_match(t_sa, gid, array[p1]::uuid[], array[p2]::uuid[], 21, 5, 11);
  assert (g->'session'->>'version')::int = 12, 'super admin edits closed session';
  assert pg_temp.fails(format('select public.reopen_session(%L,%L,12)', t_a, gid), 'forbidden'), 'only super admin reopens';
  g := public.reopen_session(t_sa, gid, 12);
  assert g->'session'->>'status' = 'open' and (g->'session'->>'is_live')::boolean, 'reopened';

  -- 4-hour window -------------------------------------------------------------
  g := public.create_session(t_a, 'Old', array[p1,p2]::uuid[]);
  gid := (g->'session'->>'id')::uuid;
  update public.sessions set expires_at = now() - interval '1 minute' where id = gid;
  assert pg_temp.fails(format('select public.add_match(%L,%L,%L,%L,21,5,1)', t_1, gid, array[p1]::uuid[], array[p2]::uuid[]), 'window_expired'), 'expired rejects player';
  assert pg_temp.fails(format('select public.update_session(%L,%L,%L,1)', t_a, gid, 'Late'), 'window_expired'), 'expired rejects owner';
  g := public.add_match(t_sa, gid, array[p1]::uuid[], array[p2]::uuid[], 21, 5, 1);
  assert (g->'session'->>'version')::int = 2, 'super admin edits after window';
  assert not (g->'session'->>'is_live')::boolean, 'expired is not live';

  -- delete session + user keeps participants ------------------------------------
  assert pg_temp.fails(format('select public.delete_session(%L,%L)', t_a, gid), 'forbidden'), 'owner cannot delete';
  perform public.delete_user(t_sa, p2);
  assert (select count(*) from public.session_players where session_id = gid and user_id is null and display_name = 'P2') = 1, 'deleted user stays on participant list by name';
  assert (select count(*) from public.match_players mp join public.matches m on m.id = mp.match_id
          where m.session_id = gid and mp.user_id is null and mp.display_name = 'P2') = 1, 'deleted user stays in match by name';
  assert (public.app_session_payload(gid)->'standings') @> '[{"name":"P2"}]'::jsonb, 'deleted user still in standings';
  perform public.delete_session(t_sa, gid);
  assert not exists (select 1 from public.sessions where id = gid), 'session deleted';
  assert not exists (select 1 from public.session_history where session_id = gid), 'history cascaded with session';
  assert not exists (select 1 from public.matches where session_id = gid), 'matches cascaded';

  -- (p2 was deleted above, so this block uses p3/p4/p5)
  -- scheduled sessions -----------------------------------------------------------
  ts := now() + interval '2 days';
  assert pg_temp.fails(format('select public.create_session(%L,%L,%L,%L)', t_sa, 'Future', array[p1,p3]::uuid[], now() + interval '8 days'), 'invalid_input'), 'more than 7 days ahead rejected';
  assert pg_temp.fails(format('select public.create_session(%L,%L,%L,%L)', t_a, 'Future', array[p1,p3]::uuid[], now() - interval '1 hour'), 'forbidden'), 'a past start is refused without the backdate permission';
  g := public.create_session(t_sa, 'Future', array[p1,p3,p4]::uuid[], now() + interval '7 days' - interval '1 minute');
  assert (g->'session'->>'is_upcoming')::boolean and not (g->'session'->>'is_live')::boolean, '7 days ahead is accepted and upcoming';
  g := public.create_session(t_sa, 'Future', array[p1,p3,p4]::uuid[], ts);
  gid := (g->'session'->>'id')::uuid;
  assert (g->'session'->>'is_upcoming')::boolean and not (g->'session'->>'is_live')::boolean, 'future session is upcoming, not live';
  assert (g->'session'->>'ends_at')::timestamptz - (g->'session'->>'starts_at')::timestamptz = interval '2 hours' and (g->'session'->>'expires_at')::timestamptz - (g->'session'->>'ends_at')::timestamptz = interval '30 minutes', 'end and window run from the start';
  assert (g->'session'->>'starts_at')::timestamptz between ts - interval '1 second' and ts + interval '1 second', 'start time stored';
  r_live := public.get_live_sessions();
  assert exists (select 1 from jsonb_array_elements(r_live) e where e->'session'->>'id' = gid::text and (e->'session'->>'is_upcoming')::boolean), 'upcoming session is listed publicly';
  assert not exists (select 1 from jsonb_array_elements(r_live) e where e->'session'->>'id' = gid::text and (e->'session' ? 'created_by')), 'public upcoming has no created_by';
  assert pg_temp.fails(format('select public.add_match(%L,%L,%L,%L,21,5,1)', t_1, gid, array[p1]::uuid[], array[p3]::uuid[]), 'not_started'), 'players cannot add matches before start';
  g := public.update_session(t_sa, gid, 'Future (renamed)', 1);
  g := public.set_session_players(t_sa, gid, array[p1,p3,p4,p5]::uuid[], 2);
  assert (g->'session'->>'version')::int = 3 and jsonb_array_length(g->'players') = 4, 'owner edits an upcoming session';
  g := public.close_session(t_sa, gid, 3);
  assert g->'session'->>'status' = 'closed' and not (g->'session'->>'is_upcoming')::boolean, 'upcoming session can be cancelled (closed)';
  g := public.create_session(t_sa, 'Starting', array[p1,p3]::uuid[], now() + interval '1 hour');
  gid := (g->'session'->>'id')::uuid;
  update public.sessions set starts_at = now() - interval '1 minute', expires_at = now() + interval '4 hours' where id = gid;
  g := public.add_match(t_1, gid, array[p1]::uuid[], array[p3]::uuid[], 21, 5, 1);
  assert (g->'session'->>'is_live')::boolean and (g->'session'->>'version')::int = 2, 'matches accepted once the session has started';
  assert (select snapshot->'session'->>'starts_at' from public.session_history where session_id = gid and version = 1) is not null, 'history snapshot records starts_at';
  assert (public.list_players(t_a)->0 ? 'username'), 'list_players returns usernames';

  -- match states, live counters, 30 cap ----------------------------------------------
  g := public.create_session(t_a, 'States', array[p1,p3,p4,p5]::uuid[]);
  gid := (g->'session'->>'id')::uuid;
  assert pg_temp.fails(format('select public.add_match(%L,%L,%L,%L,0,0,1,%L)', t_1, gid, array[p1]::uuid[], array[p3]::uuid[], 'completed'), 'invalid_input'), 'a completed match cannot be 0-0';
  assert pg_temp.fails(format('select public.add_match(%L,%L,%L,%L,31,3,1,%L)', t_1, gid, array[p1]::uuid[], array[p3]::uuid[], 'completed'), 'invalid_input'), 'score above 30 rejected';
  assert pg_temp.fails(format('select public.add_match(%L,%L,%L,%L,3,31,1,%L)', t_1, gid, array[p1]::uuid[], array[p3]::uuid[], 'live'), 'invalid_input'), 'score above 30 rejected for live too';
  assert pg_temp.fails(format('select public.add_match(%L,%L,%L,%L,-1,3,1,%L)', t_1, gid, array[p1]::uuid[], array[p3]::uuid[], 'live'), 'invalid_input'), 'negative score rejected';
  assert pg_temp.fails(format('select public.add_match(%L,%L,%L,%L,1,2,1,%L)', t_1, gid, array[p1]::uuid[], array[p3]::uuid[], 'bogus'), 'invalid_input'), 'unknown status rejected';
  g := public.add_match(t_1, gid, array[p1]::uuid[], array[p3]::uuid[], 30, 29, 1, 'completed');
  assert (g->'matches'->0->>'status') = 'completed', '30-29 completed is allowed (cap is inclusive, one point win)';
  g := public.add_match(t_1, gid, array[p1,p4]::uuid[], array[p3,p5]::uuid[], 7, 7, 2, 'live');
  select (g->'matches'->1->>'id')::uuid into mid;
  assert (g->'matches'->1->>'status') = 'live' and (g->'matches'->1->>'score_a')::int = 7, 'live match may be level';
  g := public.add_match(t_1, gid, array[p1]::uuid[], array[p4]::uuid[], 9, 9, 3, 'scheduled');
  assert (g->'matches'->2->>'score_a')::int = 0 and (g->'matches'->2->>'score_b')::int = 0, 'scheduled stores 0-0';
  assert (select (e->>'played')::int from jsonb_array_elements(g->'standings') e where e->>'name' = 'P1') = 1, 'only completed matches count in standings';
  assert (select (e->>'played')::int from jsonb_array_elements(g->'standings') e where e->>'name' = 'P4') = 0, 'live/scheduled matches do not count';
  v := (g->'session'->>'version')::int;
  select count(*) into n from public.session_history where session_id = gid;

  -- counters: anyone in the session (even if not in the match) may adjust; outsiders may not
  r := public.adjust_score(t_1, mid, 'a', 1);
  assert (r->>'score_a')::int = 8 and (r->>'score_b')::int = 7, 'participant increments side A';
  r := public.adjust_score(t_5, mid, 'b', 1);
  assert (r->>'score_b')::int = 8, 'a participant who is IN the match also works';
  r := public.adjust_score(t_a, mid, 'b', -1);
  assert (r->>'score_b')::int = 7, 'owner admin decrements';
  r := public.adjust_score(t_sa, mid, 'a', 1);
  assert (r->>'score_a')::int = 9, 'super admin can adjust';
  assert pg_temp.fails(format('select public.adjust_score(%L,%L,%L,1)', t_b, mid, 'a'), 'forbidden'), 'other admin (not in session) cannot adjust';
  assert pg_temp.fails(format('select public.adjust_score(%L,%L,%L,2)', t_1, mid, 'a'), 'invalid_input'), 'delta must be +/-1';
  assert pg_temp.fails(format('select public.adjust_score(%L,%L,%L,1)', t_1, mid, 'c'), 'invalid_input'), 'side must be a or b';
  update public.matches set score_a = 30 where id = mid;
  r := public.adjust_score(t_1, mid, 'a', 1);
  assert (r->>'score_a')::int = 30, 'counter stops at 30';
  update public.matches set score_b = 0 where id = mid;
  r := public.adjust_score(t_1, mid, 'b', -1);
  assert (r->>'score_b')::int = 0, 'counter stops at 0';
  assert (select (g2->'session'->>'version')::int from (select public.get_session(gid, t_1) g2) x) = v, 'counters do not bump the session version';
  select count(*) into ts_n from public.session_history where session_id = gid;
  assert ts_n = n, 'counters write no history rows';
  assert pg_temp.fails(format('select public.adjust_score(%L,%L,%L,1)', t_1, (g->'matches'->0->>'id')::uuid, 'a'), 'invalid_input'), 'completed match has no counters';
  update public.matches set score_a = 21, score_b = 19 where id = mid;

  -- status changes are versioned and recorded
  assert pg_temp.fails(format('select public.set_match_status(%L,%L,%L,%s)', t_1, mid, 'bogus', v), 'invalid_input'), 'unknown status';
  g := public.set_match_status(t_1, mid, 'completed', v);
  assert (g->'session'->>'version')::int = v + 1, 'completing bumps the version';
  assert (select action from public.session_history where session_id = gid and version = v + 1) = 'match_edited', 'completion recorded';
  assert (select changes->'before'->>'status' from public.session_history where session_id = gid and version = v + 1) = 'live'
     and (select changes->'after'->>'status' from public.session_history where session_id = gid and version = v + 1) = 'completed', 'before/after status recorded';
  assert (select (e->>'played')::int from jsonb_array_elements(g->'standings') e where e->>'name' = 'P5') = 1, 'completed match now counts';
  assert pg_temp.fails(format('select public.adjust_score(%L,%L,%L,1)', t_1, mid, 'a'), 'invalid_input'), 'no counters once completed';
  g := public.set_match_status(t_1, mid, 'live', v + 1);
  update public.matches set score_a = 0, score_b = 0 where id = mid;
  assert pg_temp.fails(format('select public.set_match_status(%L,%L,%L,%s)', t_1, mid, 'completed', v + 2), 'invalid_input'), 'cannot complete a 0-0 match';
  g := public.close_session(t_a, gid, v + 2);
  assert pg_temp.fails(format('select public.adjust_score(%L,%L,%L,1)', t_1, mid, 'a'), 'session_closed'), 'counters stop when the session is closed';

  -- attendance ----------------------------------------------------------------------
  g := public.create_session(t_a, 'Attendance', array[p1,p3,p4,p5]::uuid[]);
  gid := (g->'session'->>'id')::uuid;
  update public.sessions set starts_at = now() - interval '2 hours', expires_at = now() + interval '2 hours' where id = gid;
  assert pg_temp.fails(format('select public.check_in(%L,%L,%L)', t_1, gid, array[p1]::uuid[]), 'forbidden'), 'players have no check-in';
  assert pg_temp.fails(format('select public.check_in(%L,%L,%L)', t_b, gid, array[p1]::uuid[]), 'forbidden'), 'other admin cannot check in';
  assert pg_temp.fails(format('select public.get_attendance(%L,%L)', t_1, gid), 'forbidden'), 'players cannot see attendance';
  assert pg_temp.fails(format('select public.get_attendance(%L,%L)', t_b, gid), 'forbidden'), 'other admin cannot see attendance';
  assert pg_temp.fails(format('select public.save_presence(%L,%L,%L,%L)', t_1, gid, p1, '[]'), 'forbidden'), 'players cannot set times';
  assert pg_temp.fails(format('select public.check_in(%L,%L,%L)', t_a, gid, array[gen_random_uuid()]::uuid[]), 'invalid_input'), 'unknown player rejected';
  v := (public.get_session(gid, t_a)->'session'->>'version')::int;
  r := public.check_in(t_a, gid, array[p1,p3]::uuid[]);
  assert (select (e->>'checked_in')::boolean from jsonb_array_elements(r->'players') e where e->>'name' = 'P1'), 'P1 checked in';
  assert not (select (e->>'checked_in')::boolean from jsonb_array_elements(r->'players') e where e->>'name' = 'P4'), 'P4 not checked in';
  r := public.check_in(t_a, gid, array[p1]::uuid[]);
  assert (select count(*) from public.session_presence where session_id = gid and user_id = p1) = 1, 'checking in twice keeps one open batch';
  r := public.check_out(t_a, gid, array[p1]::uuid[]);
  assert not (select (e->>'checked_in')::boolean from jsonb_array_elements(r->'players') e where e->>'name' = 'P1'), 'P1 checked out';
  r := public.check_in(t_a, gid, array[p1]::uuid[]);
  assert (select count(*) from public.session_presence where session_id = gid and user_id = p1) = 2, 'checking in again starts a second batch';
  assert (public.get_session(gid, t_a)->'session'->>'version')::int = v, 'attendance does not bump the session version';
  assert (select count(*) from public.session_history where session_id = gid) = 1, 'attendance writes no session history';

  -- deterministic numbers: session is exactly 2h old (now() is fixed inside a transaction)
  delete from public.session_presence where session_id = gid;
  insert into public.session_presence (session_id, user_id, display_name, start_at, end_at) values
    (gid, p1, 'P1', now() - interval '2 hours', null),                                            -- whole session
    (gid, p3, 'P3', now() - interval '1 hour', null),                                             -- last hour
    (gid, p4, 'P4', now() - interval '2 hours', now() - interval '90 minutes'),                   -- 30 min
    (gid, p4, 'P4', now() - interval '1 hour', now() - interval '30 minutes'),                    -- + 30 min = 1h in two batches
    (gid, p5, 'P5', now() - interval '3 hours', now() - interval '2 hours 30 minutes');           -- before the session starts: clipped to 0
  g := public.get_session(gid, t_a);
  g := public.add_match(t_a, gid, array[p1]::uuid[], array[p3]::uuid[], 21, 10, 1);
  g := public.add_match(t_a, gid, array[p1]::uuid[], array[p4]::uuid[], 21, 12, 2);
  g := public.add_match(t_a, gid, array[p1]::uuid[], array[p5]::uuid[], 21, 8, 3);
  g := public.add_match(t_a, gid, array[p3]::uuid[], array[p4]::uuid[], 21, 18, 4);
  g := public.add_match(t_a, gid, array[p3]::uuid[], array[p4]::uuid[], 11, 4, 5, 'live');   -- live match must not count
  r := public.get_attendance(t_a, gid);
  assert (r->>'elapsed_seconds')::int = 7200 and (r->>'total_matches')::int = 4, 'elapsed 2h and 4 completed matches (live excluded)';
  assert (select (e->>'present_seconds')::int from jsonb_array_elements(r->'players') e where e->>'name' = 'P1') = 7200, 'P1 present 2h';
  assert (select (e->>'present_seconds')::int from jsonb_array_elements(r->'players') e where e->>'name' = 'P3') = 3600, 'P3 present 1h';
  assert (select (e->>'present_seconds')::int from jsonb_array_elements(r->'players') e where e->>'name' = 'P4') = 3600, 'P4 present 1h over two batches';
  assert (select (e->>'present_seconds')::int from jsonb_array_elements(r->'players') e where e->>'name' = 'P5') = 0, 'time before the session starts is clipped';
  assert (select (e->>'fair_share')::numeric from jsonb_array_elements(r->'players') e where e->>'name' = 'P1') = 4.00, 'P1 fair share 4 x 2h/2h = 4.00';
  assert (select (e->>'fair_share')::numeric from jsonb_array_elements(r->'players') e where e->>'name' = 'P3') = 2.00, 'P3 fair share 4 x 1h/2h = 2.00';
  assert (select (e->>'fair_share')::numeric from jsonb_array_elements(r->'players') e where e->>'name' = 'P5') = 0.00, 'P5 fair share 0';
  assert (select (e->>'played')::int from jsonb_array_elements(r->'players') e where e->>'name' = 'P1') = 3, 'P1 played 3';
  assert (select (e->>'diff')::numeric from jsonb_array_elements(r->'players') e where e->>'name' = 'P1') = -1.00, 'P1 diff 3 - 4 = -1';
  assert (select (e->>'diff')::numeric from jsonb_array_elements(r->'players') e where e->>'name' = 'P5') = 1.00, 'P5 played 1 with no time present: +1';
  assert (select jsonb_array_length(e->'batches') from jsonb_array_elements(r->'players') e where e->>'name' = 'P4') = 2, 'P4 has two batches';

  -- save_presence validation and replacement
  assert pg_temp.fails(format('select public.save_presence(%L,%L,%L,%L)', t_a, gid, p4, jsonb_build_array(jsonb_build_object('start', now() - interval '90 minutes', 'end', now() - interval '30 minutes'), jsonb_build_object('start', now() - interval '45 minutes', 'end', now() - interval '10 minutes'))), 'invalid_input'), 'overlapping batches rejected';
  assert pg_temp.fails(format('select public.save_presence(%L,%L,%L,%L)', t_a, gid, p4, jsonb_build_array(jsonb_build_object('start', now() - interval '30 minutes', 'end', now() - interval '40 minutes'))), 'invalid_input'), 'end before start rejected';
  assert pg_temp.fails(format('select public.save_presence(%L,%L,%L,%L)', t_a, gid, p4, jsonb_build_array(jsonb_build_object('start', now() + interval '2 hours', 'end', null))), 'invalid_input'), 'future start rejected';
  assert pg_temp.fails(format('select public.save_presence(%L,%L,%L,%L)', t_a, gid, p4, jsonb_build_array(jsonb_build_object('start', now() - interval '90 minutes', 'end', null), jsonb_build_object('start', now() - interval '30 minutes', 'end', null))), 'invalid_input'), 'only the last batch may be open';
  assert pg_temp.fails(format('select public.save_presence(%L,%L,%L,%L)', t_a, gid, p4, '{"a":1}'::jsonb), 'invalid_input'), 'batches must be an array';
  assert pg_temp.fails(format('select public.save_presence(%L,%L,%L,%L)', t_a, gid, p4, jsonb_build_array(jsonb_build_object('start', 'not a date'))), 'invalid_input'), 'bad timestamp rejected';
  r := public.save_presence(t_a, gid, p4, jsonb_build_array(
        jsonb_build_object('start', now() - interval '110 minutes', 'end', now() - interval '80 minutes'),
        jsonb_build_object('start', now() - interval '20 minutes', 'end', null)));
  assert (select (e->>'present_seconds')::int from jsonb_array_elements(r->'players') e where e->>'name' = 'P4') = 1800 + 1200, 'edited batches recalculated (30 min + 20 min)';
  assert (select (e->>'checked_in')::boolean from jsonb_array_elements(r->'players') e where e->>'name' = 'P4'), 'open last batch means checked in';
  r := public.save_presence(t_a, gid, p4, '[]'::jsonb);
  assert (select (e->>'present_seconds')::int from jsonb_array_elements(r->'players') e where e->>'name' = 'P4') = 0, 'all batches can be removed';

  -- upcoming / closed sessions
  g := public.create_session(t_a, 'Soon', array[p1,p3]::uuid[]);
  update public.sessions set starts_at = now() + interval '1 day', ends_at = now() + interval '1 day 2 hours', expires_at = now() + interval '1 day 2 hours 30 minutes' where id = (g->'session'->>'id')::uuid;
  assert pg_temp.fails(format('select public.check_in(%L,%L,%L)', t_a, (g->'session'->>'id')::uuid, array[p1]::uuid[]), 'not_started'), 'owner cannot check in before the session starts';
  perform public.close_session(t_a, gid, (public.get_session(gid, t_a)->'session'->>'version')::int);
  assert pg_temp.fails(format('select public.check_in(%L,%L,%L)', t_a, gid, array[p1]::uuid[]), 'session_closed'), 'owner cannot check in after close (session_closed)';
  assert pg_temp.fails(format('select public.check_in(%L,%L,%L)', t_sa, gid, array[p5]::uuid[]), 'session_ended'), 'nobody checks in after the session has ended, not even the super admin';
  r := public.save_presence(t_sa, gid, p5, jsonb_build_array(jsonb_build_object('start', now() - interval '90 minutes', 'end', now() - interval '60 minutes')));
  assert (select (e->>'present_seconds')::int from jsonb_array_elements(r->'players') e where e->>'name' = 'P5') = 1800, 'super admin can still fix attendance times after close';
  assert not has_table_privilege('anon', 'public.session_presence', 'select'), 'anon cannot read the presence table';
  perform public.delete_session(t_sa, gid);
  assert not exists (select 1 from public.session_presence where session_id = gid), 'presence is removed with the session';

  -- no-show, presence flags, organisers in the payload --------------------------------------
  g := public.create_session(t_a, 'NoShow', array[p1,p3,p4,p5]::uuid[]);
  gid := (g->'session'->>'id')::uuid;
  assert (select count(*) from jsonb_array_elements(g->'players') e where (e->>'here')::boolean) = 0, 'nobody is here at first';
  assert g->'session'->'organisers'->0->>'name' = 'Ada' and (g->'session'->'organisers'->0->>'owner')::boolean, 'the creator is listed first';
  assert jsonb_array_length(g->'session'->'organisers') = 1, 'only the session''s own organisers are listed';
  assert (select count(*) from jsonb_array_elements(public.get_live_sessions()) e,
                 jsonb_array_elements(e->'session'->'organisers') a where e->'session'->>'id' = gid::text and a ? 'user_id') = 0, 'public organisers carry no user ids';
  assert pg_temp.fails(format('select public.mark_no_show(%L,%L,%L)', t_1, gid, array[p4]::uuid[]), 'forbidden'), 'players cannot mark no-show';
  assert pg_temp.fails(format('select public.mark_no_show(%L,%L,%L)', t_b, gid, array[p4]::uuid[]), 'forbidden'), 'other admin cannot mark no-show';
  r := public.check_in(t_a, gid, array[p1,p3]::uuid[]);
  g := public.get_session(gid, t_1);
  assert (select (e->>'here')::boolean from jsonb_array_elements(g->'players') e where e->>'name' = 'P1'), 'P1 shows as here in the payload';
  assert not (select (e->>'here')::boolean from jsonb_array_elements(g->'players') e where e->>'name' = 'P4'), 'P4 is not here';
  assert not (select (e->>'no_show')::boolean from jsonb_array_elements(g->'players') e where e->>'name' = 'P4'), 'P4 is not a no-show while the session is active';
  r := public.mark_no_show(t_a, gid, array[p4]::uuid[]);
  assert (select (e->>'no_show')::boolean from jsonb_array_elements(r->'players') e where e->>'name' = 'P4'), 'P4 marked no-show';
  assert not (select (e->>'no_show_auto')::boolean from jsonb_array_elements(r->'players') e where e->>'name' = 'P4'), 'explicit mark is not auto';
  assert (select (e->>'no_show')::boolean from jsonb_array_elements((select x from jsonb_array_elements(public.get_live_sessions()) x where x->'session'->>'id' = gid::text)->'players') e where e->>'name' = 'P4') is not null, 'no_show is in the public payload';
  assert pg_temp.fails(format('select public.mark_no_show(%L,%L,%L)', t_a, gid, array[p1]::uuid[]), 'invalid_input'), 'a player who was present cannot be marked no-show';
  r := public.check_out(t_a, gid, array[p1]::uuid[]);
  assert pg_temp.fails(format('select public.mark_no_show(%L,%L,%L)', t_a, gid, array[p1]::uuid[]), 'invalid_input'), 'an Away player cannot be marked no-show';
  r := public.mark_no_show(t_a, gid, array[p4]::uuid[], false);
  assert not (select (e->>'no_show')::boolean from jsonb_array_elements(r->'players') e where e->>'name' = 'P4'), 'no-show can be undone';
  r := public.mark_no_show(t_a, gid, array[p4]::uuid[]);
  r := public.check_in(t_a, gid, array[p4]::uuid[]);
  assert not (select (e->>'no_show')::boolean from jsonb_array_elements(r->'players') e where e->>'name' = 'P4'), 'checking in clears the mark';
  assert (select (e->>'checked_in')::boolean from jsonb_array_elements(r->'players') e where e->>'name' = 'P4'), 'and the player is checked in';
  -- auto no-show once the session has ended: P5 never checked in
  assert not (select (e->>'no_show')::boolean from jsonb_array_elements(public.get_session(gid, t_a)->'players') e where e->>'name' = 'P5'), 'P5 is not a no-show yet';
  perform public.close_session(t_a, gid, (public.get_session(gid, t_a)->'session'->>'version')::int);
  g := public.get_session(gid, t_a);
  assert (select (e->>'no_show')::boolean from jsonb_array_elements(g->'players') e where e->>'name' = 'P5'), 'P5 is a No-Show automatically after the session ends';
  assert not (select (e->>'no_show')::boolean from jsonb_array_elements(g->'players') e where e->>'name' = 'P1'), 'players who checked in are not no-shows';
  assert (select (e->>'no_show_auto')::boolean from jsonb_array_elements(public.get_attendance(t_a, gid)->'players') e where e->>'name' = 'P5'), 'attendance flags it as automatic';
  assert pg_temp.fails(format('select public.mark_no_show(%L,%L,%L)', t_a, gid, array[p5]::uuid[]), 'session_closed'), 'no manual marking after the session has ended';
  update public.sessions set status = 'open', closed_at = null, starts_at = now() - interval '3 hours', ends_at = now() - interval '1 minute', expires_at = now() + interval '29 minutes' where id = gid;
  assert (select (e->>'no_show')::boolean from jsonb_array_elements(public.get_session(gid, t_sa)->'players') e where e->>'name' = 'P5'), 'also auto no-show once the end time has passed (still inside the 30-minute entry grace)';

  -- an account admin who only plays is not an admin of the session ----------------------------
  g := public.create_session(t_a, 'AdminsA', array[p1,p3,adb]::uuid[]);
  assert not exists (select 1 from jsonb_array_elements(g->'session'->'organisers') e where e->>'name' = 'Adb'), 'playing does not make an account admin a session organiser';
  assert g->'session'->'organisers'->0->>'name' = 'Ada' and (g->'session'->'organisers'->0->>'owner')::boolean, 'the owner is still first';
  assert not exists (select 1 from jsonb_array_elements(g->'session'->'organisers') e where e->>'name' in ('P1', 'P3')), 'plain players are not listed';
  g := public.create_session(t_a, 'AdminsB', array[p1,p3]::uuid[]);
  assert not exists (select 1 from jsonb_array_elements(g->'session'->'organisers') e where e->>'name' = 'Adb'), 'an account admin who is not in the session is not listed';
  g := public.create_session(t_sa, 'AdminsC', array[p1,p3]::uuid[]);
  assert (select count(*) from jsonb_array_elements(g->'session'->'organisers') e where e->>'name' = 'Root') = 1, 'a super admin owner appears once';

  -- end time, grace window, auto check-out ------------------------------------------------
  assert pg_temp.fails(format('select public.create_session(%L,%L,%L,null,%L)', t_a, 'Short', array[p1,p3]::uuid[], now() + interval '10 minutes'), 'invalid_input'), 'end less than 15 minutes after the start rejected';
  assert pg_temp.fails(format('select public.create_session(%L,%L,%L,null,%L)', t_a, 'Long', array[p1,p3]::uuid[], now() + interval '3 hours 31 minutes'), 'invalid_input'), 'end more than 3h30 after the start rejected';
  g := public.create_session(t_a, 'Custom end', array[p1,p3,p4,p5]::uuid[], null, now() + interval '90 minutes');
  gid := (g->'session'->>'id')::uuid;
  assert (g->'session'->>'ends_at')::timestamptz = now() + interval '90 minutes' and (g->'session'->>'expires_at')::timestamptz = now() + interval '2 hours', 'custom end time; window = end + 30 min';
  assert not (g->'session'->>'in_grace')::boolean and (g->'session'->>'is_live')::boolean, 'running session is live and not in grace';
  -- extend / shorten the end time (versioned), with limits
  v := (g->'session'->>'version')::int;
  g := public.update_session(t_a, gid, 'Custom end', v, now() + interval '3 hours');
  assert (g->'session'->>'ends_at')::timestamptz = now() + interval '3 hours' and (g->'session'->>'expires_at')::timestamptz = now() + interval '3 hours 30 minutes', 'end time changed, window moved';
  assert (select changes->'before' ? 'ends_at' and changes->'after' ? 'ends_at' and not (changes->'after' ? 'title') from public.session_history where session_id = gid and version = v + 1), 'end-time change recorded in history';
  assert pg_temp.fails(format('select public.update_session(%L,%L,%L,%s,%L)', t_a, gid, 'Custom end', v + 1, now() + interval '4 hours'), 'invalid_input'), 'cannot extend beyond start + 3h30';
  assert pg_temp.fails(format('select public.update_session(%L,%L,%L,%s,%L)', t_a, gid, 'Custom end', v + 1, now() - interval '5 minutes'), 'invalid_input'), 'owner cannot set an end time in the past';
  assert pg_temp.fails(format('select public.update_session(%L,%L,%L,%s,%L)', t_1, gid, 'Custom end', v + 1, now() + interval '2 hours'), 'forbidden'), 'players cannot change the end time';
  g := public.update_session(t_a, gid, 'Custom end', v + 1, now() + interval '3 hours');
  assert (g->'session'->>'version')::int = v + 1, 'same end time and title: no new version';

  -- attendance, then the session ends: everyone is checked out at the end
  r := public.check_in(t_a, gid, array[p1,p3,p4]::uuid[]);
  g := public.get_session(gid, t_1);
  assert (select (e->>'here')::boolean from jsonb_array_elements(g->'players') e where e->>'name' = 'P1'), 'P1 is here while the session runs';
  update public.sessions set starts_at = now() - interval '2 hours', ends_at = now() - interval '10 minutes', expires_at = now() + interval '20 minutes' where id = gid;
  update public.session_presence set start_at = now() - interval '2 hours' where session_id = gid and user_id = p1;
  update public.session_presence set start_at = now() - interval '1 hour' where session_id = gid and user_id = p3;
  g := public.get_session(gid, t_1);
  assert (g->'session'->>'in_grace')::boolean and (g->'session'->>'is_live')::boolean, 'after the end time the session is in grace but still accepts entries';
  assert not (select (e->>'here')::boolean from jsonb_array_elements(g->'players') e where e->>'name' = 'P1'), 'automatically checked out when the session ended';
  assert (select (e->>'attended')::boolean from jsonb_array_elements(g->'players') e where e->>'name' = 'P1'), 'but still counted as attended';
  assert not (select (e->>'attended')::boolean from jsonb_array_elements(g->'players') e where e->>'name' = 'P5'), 'a player who never checked in did not attend';
  assert (select (e->>'no_show')::boolean from jsonb_array_elements(g->'players') e where e->>'name' = 'P5'), 'and is a No-Show from the end time on';
  r := public.get_attendance(t_a, gid);
  assert (r->>'ended')::boolean and (r->>'elapsed_seconds')::int = 6600, 'elapsed stops at the end time (1h50m)';
  assert (select (e->>'present_seconds')::int from jsonb_array_elements(r->'players') e where e->>'name' = 'P1') = 6600, 'P1 present from start until the end only';
  assert (select (e->>'present_seconds')::int from jsonb_array_elements(r->'players') e where e->>'name' = 'P3') = 3000, 'P3 present 1h until the end (50 minutes)';
  assert not (select (e->>'checked_in')::boolean from jsonb_array_elements(r->'players') e where e->>'name' = 'P1'), 'attendance reports checked out';
  assert (select e->'batches'->0->>'end' from jsonb_array_elements(r->'players') e where e->>'name' = 'P1') is not null, 'the open batch is reported with its effective end';
  assert pg_temp.fails(format('select public.check_in(%L,%L,%L)', t_a, gid, array[p5]::uuid[]), 'session_ended'), 'no check-in after the end';
  assert pg_temp.fails(format('select public.check_out(%L,%L,%L)', t_a, gid, array[p1]::uuid[]), 'session_ended'), 'no manual check-out after the end';
  assert pg_temp.fails(format('select public.mark_no_show(%L,%L,%L)', t_a, gid, array[p5]::uuid[]), 'session_ended'), 'no manual no-show after the end';
  assert pg_temp.fails(format('select public.update_session(%L,%L,%L,%s,%L)', t_a, gid, 'Custom end', v + 1, now() + interval '1 hour'), 'session_ended'), 'owner cannot change the end time after the session ended';
  g := public.update_session(t_sa, gid, 'Custom end', v + 1, now() - interval '30 minutes');
  assert (g->'session'->>'ends_at')::timestamptz = now() - interval '30 minutes', 'super admin may correct the end time afterwards';
  update public.sessions set ends_at = now() - interval '10 minutes', expires_at = now() + interval '20 minutes' where id = gid;
  v := (public.get_session(gid, t_a)->'session'->>'version')::int;
  g := public.add_match(t_1, gid, array[p1]::uuid[], array[p3]::uuid[], 21, 15, v);
  assert (g->'session'->>'version')::int = v + 1, 'players can still add matches during the 30-minute grace';
  g := public.add_match(t_1, gid, array[p1]::uuid[], array[p4]::uuid[], 15, 11, v + 1, 'live');
  select (g->'matches'->1->>'id')::uuid into mid;
  r := public.adjust_score(t_1, mid, 'a', 1);
  assert (r->>'score_a')::int = 16, 'counters still work in the grace window';
  update public.sessions set ends_at = now() - interval '40 minutes', expires_at = now() - interval '10 minutes' where id = gid;
  assert pg_temp.fails(format('select public.add_match(%L,%L,%L,%L,21,5,%s)', t_1, gid, array[p1]::uuid[], array[p3]::uuid[], v + 2), 'window_expired'), 'no entries 30 minutes after the end';
  assert pg_temp.fails(format('select public.adjust_score(%L,%L,%L,1)', t_1, mid, 'a'), 'window_expired'), 'no counters after the window';
  assert not (public.get_session(gid, t_a)->'session'->>'is_live')::boolean, 'no longer live after the window';

  -- closing and reopening write explicit batch ends
  g := public.create_session(t_a, 'Finalize', array[p1,p3]::uuid[]);
  gid := (g->'session'->>'id')::uuid;
  r := public.check_in(t_a, gid, array[p1,p3]::uuid[]);
  assert (select count(*) from public.session_presence where session_id = gid and end_at is null) = 2, 'two open batches while the session runs';
  g := public.close_session(t_a, gid, (g->'session'->>'version')::int);
  assert (select count(*) from public.session_presence where session_id = gid and end_at is null) = 0, 'closing the session ends every open batch';
  assert (select bool_and(end_at <= clock_timestamp() + interval '1 second' and end_at > now() - interval '1 minute') from public.session_presence where session_id = gid), 'batches end at the closing time';
  g := public.reopen_session(t_sa, gid, (g->'session'->>'version')::int);
  assert (g->'session'->>'ends_at')::timestamptz = now() + interval '2 hours', 'reopening gives a new 2 h end time';
  assert (select count(*) from public.session_presence where session_id = gid and end_at is null) = 0, 'old batches stay finished after reopening';
  assert not (select (e->>'here')::boolean from jsonb_array_elements(g->'players') e where e->>'name' = 'P1'), 'nobody is automatically here after a reopen';

  -- automatic close one hour after the end ------------------------------------------------
  g := public.create_session(t_a, 'AutoA', array[p1,p3]::uuid[]);
  gid := (g->'session'->>'id')::uuid;
  r := public.check_in(t_a, gid, array[p1]::uuid[]);
  update public.sessions set starts_at = now() - interval '3 hours', ends_at = now() - interval '59 minutes', expires_at = now() - interval '29 minutes' where id = gid;
  perform public.app_auto_close_sessions();
  assert (select status from public.sessions where id = gid) = 'open', 'still open 59 minutes after the end';
  update public.sessions set ends_at = now() - interval '61 minutes', expires_at = now() - interval '31 minutes' where id = gid;
  update public.session_presence set start_at = now() - interval '2 hours' where session_id = gid;
  v := (select version from public.sessions where id = gid);
  n := public.app_auto_close_sessions();
  assert n >= 1, 'the sweep closed at least this session';
  assert (select status from public.sessions where id = gid) = 'closed', 'closed 61 minutes after the end';
  assert (select closed_at from public.sessions where id = gid) = (select ends_at + interval '1 hour' from public.sessions where id = gid), 'closed_at = end + 1 hour';
  assert (select version from public.sessions where id = gid) = v + 1, 'version bumped';
  assert (select actor_name from public.session_history where session_id = gid and version = v + 1) = 'System', 'history actor is System';
  assert (select action from public.session_history where session_id = gid and version = v + 1) = 'session_closed' and (select (changes->'after'->>'auto')::boolean from public.session_history where session_id = gid and version = v + 1), 'history says automatic close';
  assert (select count(*) from public.session_presence where session_id = gid and end_at is null) = 0, 'open attendance batches were ended';
  assert (select end_at from public.session_presence where session_id = gid and user_id = p1) <= (select ends_at from public.sessions where id = gid), 'batch ends at the session end, not at the sweep time';
  assert public.app_auto_close_sessions() = 0, 'running again closes nothing (idempotent)';
  assert (select version from public.sessions where id = gid) = v + 1, 'no second version';
  -- closed sessions and upcoming sessions are left alone
  g := public.create_session(t_sa, 'AutoUpcoming', array[p1,p3]::uuid[], now() + interval '1 day');
  perform public.app_auto_close_sessions();
  assert (select status from public.sessions where id = (g->'session'->>'id')::uuid) = 'open', 'an upcoming session is not closed';
  g := public.reopen_session(t_sa, gid, (select version from public.sessions where id = gid));
  assert (g->'session'->>'status') = 'open' and (g->'session'->>'ends_at')::timestamptz > now(), 'a super admin can still reopen an auto-closed session';
  assert not has_function_privilege('anon', 'public.app_auto_close_sessions()', 'execute'), 'anon cannot run the sweep';
  assert exists (select 1 from cron.job where jobname = 'auto-close-sessions' and schedule = '*/5 * * * *' and active), 'the 5-minute cron job is scheduled';

  -- past (back-dated) sessions ---------------------------------------------------------------
  ts := now() - interval '3 days';
  assert pg_temp.fails(format('select public.create_session(%L,%L,%L,%L,%L)', t_a, 'Past', array[p1,p3]::uuid[], ts, ts + interval '2 hours'), 'forbidden'), 'admin cannot create a past session';
  assert pg_temp.fails(format('select public.create_session(%L,%L,%L,%L,%L)', t_1, 'Past', array[p1,p3]::uuid[], ts, ts + interval '2 hours'), 'forbidden'), 'player cannot create a past session';
  assert pg_temp.fails(format('select public.create_session(%L,%L,%L,%L,%L)', t_sa, 'Past', array[p1,p3]::uuid[], now() - interval '366 days', now() - interval '366 days' + interval '2 hours'), 'invalid_input'), 'more than a year back is refused';
  assert pg_temp.fails(format('select public.create_session(%L,%L,%L,%L,%L)', t_sa, 'Past', array[p1,p3]::uuid[], ts, ts + interval '4 hours'), 'invalid_input'), 'the usual end-time limits still apply';
  g := public.create_session(t_sa, 'Past', array[p1,p3,p4]::uuid[], ts, ts + interval '2 hours');
  gid := (g->'session'->>'id')::uuid;
  assert (g->'session'->>'backdated')::boolean, 'flagged as back-dated';
  assert (g->'session'->>'starts_at')::timestamptz = ts and (g->'session'->>'ends_at')::timestamptz = ts + interval '2 hours', 'exact start and end kept';
  assert (g->'session'->>'expires_at')::timestamptz between now() + interval '23 hours 59 minutes' and now() + interval '24 hours 1 minute', 'entries stay open for 24 hours';
  assert (g->'session'->>'is_live')::boolean and (g->'session'->>'in_grace')::boolean, 'open for entries';
  assert not exists (select 1 from jsonb_array_elements(public.get_live_sessions()) e where e->'session'->>'id' = gid::text), 'not on the public live list';
  assert not exists (select 1 from jsonb_array_elements(public.get_live_sessions(t_sa)) e where e->'session'->>'id' = gid::text), 'not on the live list even for the owner (it is under My sessions)';
  assert pg_temp.fails(format('select public.get_session(%L)', gid), 'not_found'), 'visitors cannot open it';
  assert exists (select 1 from jsonb_array_elements(public.my_sessions(t_sa)) e where e->'session'->>'id' = gid::text), 'owner sees it in My sessions';
  assert exists (select 1 from jsonb_array_elements(public.my_sessions(t_1)) e where e->'session'->>'id' = gid::text), 'participants see it in My sessions';
  assert not (select (e->>'no_show')::boolean from jsonb_array_elements(g->'players') e where e->>'name' = 'P1'), 'nobody is an automatic No-Show in a past session';
  assert (select count(*) from public.session_presence where session_id = gid and start_at = ts and end_at = ts + interval '2 hours') = 3, 'every participant auto checked in at start and out at end';
  assert (select bool_and((e->>'attended')::boolean and not (e->>'checked_in')::boolean and (e->>'present_seconds')::int = 7200) from jsonb_array_elements(public.get_attendance(t_sa, gid)->'players') e), 'attendance shows the full two hours for everyone';
  v := (g->'session'->>'version')::int;
  g := public.add_match(t_sa, gid, array[p1]::uuid[], array[p3]::uuid[], 21, 14, v);
  g := public.add_match(t_1, gid, array[p1,p4]::uuid[], array[p3]::uuid[], 12, 21, v + 1);
  assert jsonb_array_length(g->'matches') = 2, 'matches can be entered into a past session (owner and participants)';
  r := public.save_presence(t_sa, gid, p1, jsonb_build_array(jsonb_build_object('start', ts + interval '5 minutes', 'end', ts + interval '115 minutes')));
  assert (select (e->>'present_seconds')::int from jsonb_array_elements(r->'players') e where e->>'name' = 'P1') = 6600, 'attendance times can be entered afterwards';
  assert not (select (e->>'no_show')::boolean from jsonb_array_elements(r->'players') e where e->>'name' = 'P3'), 'still no automatic no-show';
  -- the same action works for admins once the permission is granted (rolled back with the test)
  insert into public.role_permissions (role, permission, scope) values ('admin', 'backdate_sessions', 'all');
  g := public.create_session(t_a, 'Past by admin', array[p1,p3]::uuid[], ts, ts + interval '90 minutes');
  assert (g->'session'->>'backdated')::boolean and (g->'session'->>'created_by_name') = 'Ada', 'admin can back-date after the permission is granted';
  delete from public.role_permissions where role = 'admin' and permission = 'backdate_sessions';
  assert pg_temp.fails(format('select public.create_session(%L,%L,%L,%L,%L)', t_a, 'Past', array[p1,p3]::uuid[], ts, ts + interval '2 hours'), 'forbidden'), 'and it is refused again once revoked';
  -- a running session started earlier (end still ahead) is not back-dated
  g := public.create_session(t_sa, 'Started earlier', array[p1,p3]::uuid[], now() - interval '1 hour', now() + interval '1 hour');
  assert not (g->'session'->>'backdated')::boolean and (g->'session'->>'expires_at')::timestamptz = now() + interval '1 hour 30 minutes', 'started-earlier session is normal';
  -- auto-close waits for the long window, then closes
  update public.sessions set expires_at = now() - interval '29 minutes' where id = gid;
  perform public.app_auto_close_sessions();
  assert (select status from public.sessions where id = gid) = 'open', 'past session still open 29 minutes after its window';
  update public.sessions set expires_at = now() - interval '31 minutes' where id = gid;
  perform public.app_auto_close_sessions();
  assert (select status from public.sessions where id = gid) = 'closed', 'past session closes 30 minutes after its entry window';

  -- rename a session ----------------------------------------------------------------------------
  g := public.create_session(t_a, 'Rename me', array[p1,p3]::uuid[]);
  gid := (g->'session'->>'id')::uuid;
  v := (g->'session'->>'version')::int;
  g := public.rename_session(t_a, gid, '  Renamed by owner  ');
  assert g->'session'->>'title' = 'Renamed by owner' and (g->'session'->>'version')::int = v + 1, 'owner admin renames a current session (trimmed), version bumped';
  assert (select changes->'before'->>'title' = 'Rename me' and changes->'after'->>'title' = 'Renamed by owner' and actor_name = 'Ada' and action = 'session_updated' from public.session_history where session_id = gid and version = v + 1), 'history records before/after and who';
  g := public.rename_session(t_a, gid, 'Renamed by owner');
  assert (g->'session'->>'version')::int = v + 1, 'same title: no new version';
  assert pg_temp.fails(format('select public.rename_session(%L,%L,%L)', t_b, gid, 'Hijack'), 'forbidden'), 'another admin cannot rename';
  assert pg_temp.fails(format('select public.rename_session(%L,%L,%L)', t_1, gid, 'Hijack'), 'forbidden'), 'a player cannot rename';
  assert (public.rename_session(t_a, gid, '   ')->'session'->>'title') = '', 'the title can be cleared';
  g := public.rename_session(t_a, gid, 'Renamed by owner');
  assert pg_temp.fails(format('select public.rename_session(%L,%L,%L)', t_a, gid, repeat('x', 61)), 'invalid_input'), 'title over 60 characters rejected';
  assert pg_temp.fails(format('select public.rename_session(%L,%L,%L)', t_a, gen_random_uuid(), 'x'), 'not_found'), 'unknown session';
  assert pg_temp.fails(format('select public.rename_session(%L,%L,%L)', 'bogus-bogus-bogus-bogus', gid, 'x'), 'unauthenticated'), 'needs a session';
  g := public.rename_session(t_sa, gid, 'Renamed by super admin');
  assert g->'session'->>'title' = 'Renamed by super admin', 'super admin renames any current session';
  -- expired window: owner refused, super admin allowed
  update public.sessions set starts_at = now() - interval '4 hours', ends_at = now() - interval '2 hours', expires_at = now() - interval '1 hour 30 minutes' where id = gid;
  assert pg_temp.fails(format('select public.rename_session(%L,%L,%L)', t_a, gid, 'Too late'), 'window_expired'), 'owner cannot rename once the entry window has passed';
  g := public.rename_session(t_sa, gid, 'Fixed later by super admin');
  assert g->'session'->>'title' = 'Fixed later by super admin', 'super admin can rename after the window';
  -- closed session
  g := public.create_session(t_a, 'Will close', array[p1,p3]::uuid[]);
  gid := (g->'session'->>'id')::uuid;
  g := public.close_session(t_a, gid, (g->'session'->>'version')::int);
  assert pg_temp.fails(format('select public.rename_session(%L,%L,%L)', t_a, gid, 'Too late'), 'session_closed'), 'owner cannot rename a closed session';
  g := public.rename_session(t_sa, gid, 'Closed but renamed');
  assert g->'session'->>'title' = 'Closed but renamed' and g->'session'->>'status' = 'closed', 'super admin can rename a closed (past) session';
  -- upcoming session
  g := public.create_session(t_sa, 'Soon rename', array[p1,p3]::uuid[], now() + interval '1 day');
  g := public.rename_session(t_sa, (g->'session'->>'id')::uuid, 'Soon renamed');
  assert g->'session'->>'title' = 'Soon renamed', 'upcoming sessions can be renamed';

  -- draws ----------------------------------------------------------------------------------
  g := public.create_session(t_a, 'Draws', array[p1,p3]::uuid[]);
  gid := (g->'session'->>'id')::uuid;
  g := public.add_match(t_a, gid, array[p1]::uuid[], array[p3]::uuid[], 12, 12, (g->'session'->>'version')::int, 'completed');
  assert (select bool_and((e->>'played')::int = 1 and (e->>'won')::int = 0 and (e->>'lost')::int = 0 and (e->>'drawn')::int = 1 and (e->>'diff')::int = 0) from jsonb_array_elements(g->'standings') e), 'a level match counts as played and drawn, no win or loss';
  g := public.add_match(t_a, gid, array[p1]::uuid[], array[p3]::uuid[], 11, 6, (g->'session'->>'version')::int, 'completed');
  assert (select (e->>'won')::int = 1 and (e->>'lost')::int = 0 and (e->>'drawn')::int = 1 and (e->>'played')::int = 2 from jsonb_array_elements(g->'standings') e where e->>'name' = 'P1'), '11 point win beside a draw';
  g := public.add_match(t_a, gid, array[p1]::uuid[], array[p3]::uuid[], 0, 0, (g->'session'->>'version')::int, 'live');
  mid := (g->'matches'->2->>'id')::uuid;
  assert pg_temp.fails(format('select public.set_match_status(%L,%L,%L,%s)', t_a, mid, 'completed', (g->'session'->>'version')::int), 'invalid_input'), 'a 0-0 live match cannot be completed';
  perform public.adjust_score(t_a, mid, 'a', 1); perform public.adjust_score(t_a, mid, 'b', 1);
  g := public.set_match_status(t_a, mid, 'completed', (g->'session'->>'version')::int);
  assert (select (e->>'drawn')::int = 2 from jsonb_array_elements(g->'standings') e where e->>'name' = 'P3'), 'a level live match can be completed as a draw';

  -- my_stats: own record only ----------------------------------------------------------------
  delete from public.sessions;
  g := public.create_session(t_a, 'Stats', array[p1,p3,p4,p5]::uuid[]);
  gid := (g->'session'->>'id')::uuid;
  g := public.add_match(t_a, gid, array[p1,p3]::uuid[], array[p4,p5]::uuid[], 21, 10, (g->'session'->>'version')::int, 'completed');
  g := public.add_match(t_a, gid, array[p4,p5]::uuid[], array[p1,p3]::uuid[], 12, 21, (g->'session'->>'version')::int, 'completed');
  g := public.add_match(t_a, gid, array[p1,p4]::uuid[], array[p3,p5]::uuid[], 15, 21, (g->'session'->>'version')::int, 'completed');
  g := public.add_match(t_a, gid, array[p1]::uuid[], array[p3]::uuid[], 9, 9, (g->'session'->>'version')::int, 'completed');
  g := public.add_match(t_a, gid, array[p1]::uuid[], array[p3]::uuid[], 0, 0, (g->'session'->>'version')::int, 'scheduled');
  update public.matches set created_at = now() - interval '4 minutes' where session_id = gid and score_a = 21;
  update public.matches set created_at = now() - interval '3 minutes' where session_id = gid and score_a = 12;
  update public.matches set created_at = now() - interval '2 minutes' where session_id = gid and score_a = 15;
  update public.matches set created_at = now() - interval '1 minute' where session_id = gid and score_a = 9;
  r := public.my_stats(t_1)->'formats'->'all';
  assert (r->>'played')::int = 4 and (r->>'won')::int = 2 and (r->>'lost')::int = 1 and (r->>'drawn')::int = 1, 'totals count completed matches only: ' || r::text;
  assert (r->>'points_for')::int = 66 and (r->>'points_against')::int = 52 and (r->>'sessions')::int = 1, 'points and sessions: ' || r::text;
  assert r->'form' = '["D","L","W","W"]'::jsonb, 'form is newest first: ' || (r->'form')::text;
  assert r->'streak' = '{"result":"D","count":1}'::jsonb and (r->>'best_win_streak')::int = 2, 'streaks: ' || r::text;
  assert not exists (select 1 from jsonb_array_elements((r->'partners') || (r->'opponents')) e where (e->>'played')::int < 3), 'fewer than 3 matches together are not listed';
  assert (select (e->>'played')::int = 3 and (e->>'won')::int = 2 from jsonb_array_elements(r->'opponents') e where e->>'name' = 'P5'), 'opponent record: ' || (r->'opponents')::text;
  assert (public.my_stats(t_b)->'formats'->'all'->>'played')::int = 0 and public.my_stats(t_b)->'formats'->'all'->'form' = '[]'::jsonb, 'no matches: zeros';
  assert pg_temp.fails(format('select public.my_stats(%L)', 'bogus-bogus-bogus-bogus'), 'unauthenticated'), 'needs a session';
  assert (public.my_matches(t_1)->>'total')::int = 4 and jsonb_array_length(public.my_matches(t_1)->'matches') = 4
     and jsonb_array_length(public.my_matches(t_1, p_offset => 3)->'matches') = 1 and public.my_matches(t_1, p_offset => 4)->'matches' = '[]'::jsonb, 'matches in pages';
  assert (public.my_matches(t_1, '1v1')->>'total')::int = 1 and (public.my_matches(t_1, p_from => now() + interval '1 day')->>'total')::int = 0, 'by format and date';
  r := public.my_matches(t_1);
  assert (public.my_matches(t_1, p_result => 'W')->>'total')::int = 2 and (public.my_matches(t_1, p_result => 'D')->>'total')::int = 1, 'by result';
  assert jsonb_array_length(r->'partners') = 2 and (public.my_matches(t_1, p_partner => r->'partners'->0->>'k')->>'total')::int >= 1
     and jsonb_array_length(public.my_matches(t_1, p_partner => 'nobody')->'partners') = 2, 'by partner: ' || (r->'partners')::text;
  assert (public.my_matches(t_1, p_venue => gen_random_uuid())->>'total')::int = 0, 'by venue';
  r := public.my_stats(t_1)->'formats'->'all';
  r := public.my_stats(t_1, now() + interval '1 day', null)->'formats'->'all';
  assert (r->>'played')::int = 0 and jsonb_array_length(r->'trend') = 1, 'outside the dates, the chart stays: ' || r::text;
  assert (public.my_stats(t_1, now() - interval '1 day', now() + interval '1 day')->'formats'->'all'->>'played')::int = 4, 'inside the dates';
  r := public.my_stats(t_1)->'formats'->'all';

  g := public.add_match(t_a, gid, array[p1,p3]::uuid[], array[p4]::uuid[], 21, 5, (public.get_session(gid, t_a)->'session'->>'version')::int, 'completed');
  r := public.my_stats(t_1)->'formats';
  assert (r->'all'->>'played')::int = 5 and (r->'1v1'->>'played')::int = 1 and (r->'2v1'->>'played')::int = 1 and (r->'1v2'->>'played')::int = 0 and (r->'2v2'->>'played')::int = 3, 'split by format: ' || r::text;
  assert (public.my_stats(t_5)->'formats'->'1v2') is not null and (select count(*) from jsonb_object_keys(public.my_stats(t_1)->'formats')) = 5, 'five formats';
  assert r->'1v1'->'partners' = '[]'::jsonb and (r->'2v1'->>'won')::int = 1, '1v1 has no partners';
  assert (public.my_stats(t_b)->'formats'->'2v2'->>'played')::int = 0, 'empty format';
  assert (select (public.app_my_stats(u.id, '1v2')->>'played')::int = 1 from public.users u
            join public.match_players mp on mp.user_id = u.id join public.matches m on m.id = mp.match_id
           where m.session_id = gid and m.score_a = 21 and m.score_b = 5 and mp.team = 'B'), 'alone against a pair is 1v2';
  -- top 10 of each ordering, each player once
  insert into public.users (username, display_name, passcode_hash, role)
  select 'zz_st_' || i, 'Opp ' || lpad(i::text, 2, '0'), 'x', 'player' from generate_series(1, 25) i;
  insert into public.matches (session_id, score_a, score_b, status, created_by, updated_by)
  select gid, case when (i + q) % 3 = 0 then 5 else 21 end, case when (i + q) % 3 = 0 then 21 else 5 end, 'completed', u.created_by, u.created_by
  from generate_series(1, 25) i cross join lateral generate_series(1, 1 + i % 7) q cross join public.sessions u where u.id = gid;
  insert into public.match_players (match_id, user_id, display_name, team, slot)
  select x.id, (select id from public.users where display_name = 'P1'), 'P1', 'A', 1 from (select id from public.matches where session_id = gid and not exists (select 1 from public.match_players mp where mp.match_id = matches.id)) x;
  with blank as (
    select id, row_number() over (order by id) as rn from public.matches m where session_id = gid and (select count(*) from public.match_players mp where mp.match_id = m.id) = 1
  ), who as (
    select u.id, u.display_name, row_number() over (order by i, q) as rn
    from generate_series(1, 25) i cross join lateral generate_series(1, 1 + i % 7) q join public.users u on u.username = 'zz_st_' || i
  )
  insert into public.match_players (match_id, user_id, display_name, team, slot)
  select blank.id, who.id, who.display_name, 'B', 2 from blank join who using (rn);
  r := public.my_stats(t_1)->'formats'->'1v1'->'opponents';
  assert jsonb_array_length(r) between 10 and 26 and jsonb_array_length(r) = (select count(distinct e->>'k') from jsonb_array_elements(r) e), 'deduplicated subset: ' || jsonb_array_length(r);
  with full_set as (
    select o.user_id::text as k, max(o.display_name) as name, count(*)::int as played,
           (count(*) filter (where case when me.team = 'A' then m.score_a > m.score_b else m.score_b > m.score_a end))::int as won
    from public.match_players me join public.matches m on m.id = me.match_id and m.status = 'completed'
    join public.match_players o on o.match_id = m.id and o.team <> me.team
    where me.user_id = (select id from public.users where display_name = 'P1') and (select count(*) from public.match_players z where z.match_id = m.id) = 2
    group by o.user_id having count(*) >= 3
  ), tops as (
    (select k from full_set order by played desc, won desc, lower(name) collate "C", k limit 10)
    union (select k from full_set order by played, won desc, lower(name) collate "C", k limit 10)
    union (select k from full_set order by won desc, played desc, lower(name) collate "C", k limit 10)
    union (select k from full_set order by won, played desc, lower(name) collate "C", k limit 10)
    union (select k from full_set order by won::float8 / played desc, played desc, won desc, lower(name) collate "C", k limit 10)
    union (select k from full_set order by won::float8 / played, played desc, won desc, lower(name) collate "C", k limit 10)
  )
  select (select count(*) from tops) into n;
  assert n = jsonb_array_length(r), 'exactly the union of the six top tens: ' || n || ' vs ' || jsonb_array_length(r);
  -- the best partner survives even when one-off 100% players fill the trimmed rows
  g := public.create_session(t_a, 'Best', array[p1,p3,p4,p5]::uuid[]);
  gid := (g->'session'->>'id')::uuid;
  insert into public.matches (session_id, score_a, score_b, status, created_by, updated_by)
  select gid, 21, case when i = 1 then 22 else 3 end, 'completed', s.created_by, s.created_by from generate_series(1, 30) i cross join public.sessions s where s.id = gid;
  with x as (select id, row_number() over (order by id) as rn from public.matches where session_id = gid),
  lone as (select u.id, u.display_name, row_number() over (order by u.username) + 4 as rn from public.users u where u.username like 'zz_st_%')
  insert into public.match_players (match_id, user_id, display_name, team, slot)
  select x.id, p.uid, p.nm, p.team, p.slot from x
  cross join lateral (
    select (select id from public.users where display_name = 'P1') as uid, 'P1' as nm, 'A' as team, 1 as slot
    union all
    select case when x.rn <= 4 then (select id from public.users where display_name = 'P5') else l.id end, case when x.rn <= 4 then 'P5' else l.display_name end, 'A', 2
      from (select 1) z left join lone l on l.rn = x.rn) p
  where p.nm is not null;
  -- all of P5's matches are wins, whatever order the random ids came out in
  update public.matches m set score_a = 21, score_b = 3 where m.session_id = gid
     and exists (select 1 from public.match_players mp where mp.match_id = m.id and mp.display_name = 'P5');
  r := public.my_stats(t_1)->'formats'->'all';
  assert r->'best_partner'->>'name' = 'P5' and (r->'best_partner'->>'played')::int >= 3, 'best partner comes from everyone: ' || coalesce(r->>'best_partner', 'null');
  assert not has_function_privilege('anon', 'public.app_my_stats(uuid,text,timestamptz,timestamptz)', 'execute'), 'helper is not callable';

  -- restore a deleted match, and recent players ------------------------------------------------
  delete from public.sessions;
  g := public.create_session(t_a, 'Undo', array[p1,p3,p4,p5]::uuid[]);
  gid := (g->'session'->>'id')::uuid;
  g := public.add_match(t_a, gid, array[p1,p3]::uuid[], array[p4,p5]::uuid[], 21, 17, (g->'session'->>'version')::int, 'completed');
  mid := (g->'matches'->0->>'id')::uuid;
  r := g->'matches'->0;
  g := public.delete_match(t_a, mid, (g->'session'->>'version')::int);
  v := (g->'session'->>'version')::int;
  assert pg_temp.fails(format('select public.restore_match(%L,%L,%s)', t_1, mid, v), 'forbidden'), 'a player cannot restore';
  assert pg_temp.fails(format('select public.restore_match(%L,%L,%s)', t_b, mid, v), 'forbidden'), 'an unrelated admin cannot restore';
  assert pg_temp.fails(format('select public.restore_match(%L,%L,%s)', t_a, mid, v - 1), 'version_conflict'), 'stale version refused';
  assert pg_temp.fails(format('select public.restore_match(%L,%L,%s)', t_a, gen_random_uuid(), v), 'not_found'), 'unknown match';
  g := public.restore_match(t_a, mid, v);
  assert jsonb_array_length(g->'matches') = 1 and (g->'matches'->0) - 'updated_at' = r - 'updated_at', 'the same match is back: ' || (g->'matches'->0)::text;
  assert (select changes->>'restored' = 'true' and action = 'match_added' from public.session_history where session_id = gid order by version desc limit 1), 'recorded in history';
  assert pg_temp.fails(format('select public.restore_match(%L,%L,%s)', t_a, mid, v + 1), 'not_found'), 'cannot restore twice';
  r := public.recent_players(t_a);
  assert jsonb_array_length(r->'last') = 4 and jsonb_array_length(r->'recent') = 4, 'last line-up and recent players: ' || r::text;
  assert public.recent_players(t_1) ? 'last', 'players may create sessions, so they see recent players';
  r := public.recent_players(t_b); assert r->'last' = '[]'::jsonb and r->'recent' = '[]'::jsonb, 'nobody else''s players';

  -- venues and optional titles ---------------------------------------------------------------
  delete from public.sessions;
  g := public.create_session(t_a, '', array[p1,p3]::uuid[], null, null, '  Test   Arena ');
  gid := (g->'session'->>'id')::uuid;
  assert g->'session'->>'title' = '' and g->'session'->>'venue' = 'Test Arena', 'title optional, venue tidied: ' || (g->'session')::text;
  g := public.create_session(t_a, 'Named', array[p1,p3]::uuid[], null, null, 'test arena');
  assert g->'session'->>'venue' = 'Test Arena' and (select count(*) from public.venues where lower(name) = 'test arena') = 1, 'one venue per name, any case';
  g := public.create_session(t_a, 'No venue', array[p1,p3]::uuid[]);
  assert g->'session'->'venue' = 'null'::jsonb, 'venue optional';
  assert pg_temp.fails(format('select public.create_session(%L,%L,%L,null,null,%L)', t_a, '', array[p1,p3]::uuid[], repeat('v', 41)), 'invalid_input'), 'venue over 40 characters';
  g := public.get_session(gid, t_a);
  g := public.update_session(t_a, gid, '', (g->'session'->>'version')::int, null, 'Other Court');
  assert g->'session'->>'venue' = 'Other Court', 'venue can change';
  assert (select changes->'before'->>'venue' = 'Test Arena' and changes->'after'->>'venue' = 'Other Court' from public.session_history where session_id = gid order by version desc limit 1), 'venue change in history';
  v := (g->'session'->>'version')::int;
  g := public.update_session(t_a, gid, '', v, null, null);
  assert g->'session'->>'venue' = 'Other Court' and (g->'session'->>'version')::int = v, 'null keeps the venue';
  g := public.update_session(t_a, gid, 'Now titled', v, null, '');
  assert g->'session'->'venue' = 'null'::jsonb and g->'session'->>'title' = 'Now titled', 'blank removes the venue';
  g := public.rename_session(t_a, gid, '   ');
  assert g->'session'->>'title' = '', 'a title can be removed';
  r := public.recent_players(t_a);
  assert r->'venues' ? 'Test Arena' and r->'venues' ? 'Other Court', 'venue suggestions: ' || (r->'venues')::text;
  assert not has_table_privilege('anon', 'public.venues', 'select') and not has_function_privilege('anon', 'public.app_venue_id(text, uuid)', 'execute'), 'venues closed to API roles';
  assert public.get_live_sessions()->0->'session' ? 'venue', 'visitors see the venue';

  -- courts, types, location, venue manager --------------------------------------------------
  delete from public.sessions; delete from public.venues;
  g := public.create_session(t_a, '', array[p1,p3]::uuid[], null, null, 'Arena', ' Court  1 ');
  gid := (g->'session'->>'id')::uuid;
  assert g->'session'->>'court' = 'Court 1' and g->'session'->'court_type' = 'null'::jsonb, 'court created from its name';
  g := public.create_session(t_a, '', array[p1,p3]::uuid[], null, null, 'arena', 'COURT 1');
  assert g->'session'->>'court' = 'Court 1' and (select count(*) from public.courts) = 1, 'no duplicate court, any case';
  g := public.create_session(t_a, '', array[p1,p3]::uuid[], null, null, 'Other hall', 'Court 1');
  assert (select count(*) from public.courts) = 2, 'the same name is fine at another venue';
  assert pg_temp.fails(format('select public.create_session(%L,%L,%L,null,null,null,%L)', t_a, '', array[p1,p3]::uuid[], 'Court 1'), 'invalid_input'), 'a court needs a venue';
  r := public.list_venues(t_a);
  assert r->'court_types' = '["Wooden","Synthetic"]'::jsonb and jsonb_array_length(r->'venues') = 2, 'list: ' || r::text;
  mid := (r->'venues'->0->>'id')::uuid;
  assert pg_temp.fails(format('select public.save_court(%L,null,%L,%L)', t_a, mid, 'court 1'), 'invalid_input'), 'duplicate court refused by the manager';
  r := public.save_court(t_a, null, mid, 'Court 2', 'synthetic');
  assert r->'venues'->0->'courts'->1->>'type' = 'Synthetic', 'court with a type';
  assert pg_temp.fails(format('select public.save_court(%L,null,%L,%L,%L)', t_a, mid, 'Court 3', 'Clay'), 'invalid_input'), 'unknown court type';
  r := public.save_court(t_a, (r->'venues'->0->'courts'->0->>'id')::uuid, null, 'Court 1', 'Wooden');
  g := public.get_session(gid, t_a);
  assert g->'session'->>'court_type' = 'Wooden', 'session shows the court type';
  r := public.save_venue(t_a, mid, 'Arena', '12.9716, 77.5946');
  assert r->'venues'->0->>'location' = '12.9716,77.5946', 'coordinates';
  r := public.save_venue(t_a, mid, 'Arena', 'https://maps.app.goo.gl/abc123');
  assert (public.get_session(gid, t_a)->'session'->>'venue_location') = 'https://maps.app.goo.gl/abc123', 'link stored';
  assert not (public.get_session(gid)->'session' ? 'venue_location') and public.get_session(gid)->'session' ? 'venue', 'visitors get no location';
  assert pg_temp.fails(format('select public.save_venue(%L,%L,%L,%L)', t_a, mid, 'Arena', 'javascript:alert(1)'), 'invalid_input'), 'unsafe scheme refused';
  assert pg_temp.fails(format('select public.save_venue(%L,%L,%L,%L)', t_a, mid, 'Arena', '200,10'), 'invalid_input'), 'impossible coordinates';
  assert pg_temp.fails(format('select public.save_venue(%L,null,%L)', t_a, 'ARENA'), 'invalid_input'), 'duplicate venue refused';
  assert pg_temp.fails(format('select public.save_venue(%L,null,%L)', t_1, 'Mine'), 'forbidden'), 'players cannot manage venues';
  g := public.update_session(t_a, gid, '', (g->'session'->>'version')::int, null, 'Other hall');
  assert g->'session'->'court' = 'null'::jsonb, 'changing the venue clears the court';
  g := public.update_session(t_a, gid, '', (g->'session'->>'version')::int, null, null, 'Court 1');
  assert g->'session'->>'court' = 'Court 1', 'court can be set again';
  g := public.update_session(t_a, gid, '', (g->'session'->>'version')::int, null, null, '');
  assert g->'session'->'court' = 'null'::jsonb and g->'session'->>'venue' = 'Other hall', 'and removed';
  r := public.delete_court(t_a, (public.list_venues(t_a)->'venues'->0->'courts'->0->>'id')::uuid);
  assert jsonb_array_length(r->'venues'->0->'courts') = 1 and (select count(*) from public.sessions) = 3, 'removing a court keeps the sessions';
  assert not has_table_privilege('anon', 'public.courts', 'select') and not has_table_privilege('authenticated', 'public.court_types', 'select'), 'tables closed to API roles';

  -- one venue per name, ignoring spaces and punctuation --------------------------------------
  delete from public.sessions; delete from public.venues;
  g := public.create_session(t_a, '', array[p1,p3]::uuid[], null, null, 'PlayZone Test');
  g := public.create_session(t_a, '', array[p1,p3]::uuid[], null, null, ' play-zone  test ');
  assert g->'session'->>'venue' = 'PlayZone Test' and (select count(*) from public.venues) = 1, 'same venue despite spaces and punctuation: ' || (g->'session'->>'venue');
  assert pg_temp.fails(format('select public.save_venue(%L,null,%L)', t_a, 'Play Zone, Test'), 'invalid_input'), 'manager refuses it too';
  assert pg_temp.fails(format('select public.create_session(%L,%L,%L,null,null,%L)', t_a, '', array[p1,p3]::uuid[], '---'), 'invalid_input'), 'punctuation is not a name';

  -- voice_begin ---------------------------------------------------------------------------
  g := public.create_session(t_a, 'Voice session', array[p1,p3,p4]::uuid[]);
  gid := (g->'session'->>'id')::uuid;
  r := public.voice_begin(t_a, gid);
  assert jsonb_array_length(r->'players') = 3 and (r->>'remaining')::int = 29, 'owner admin gets the participants and 29 uses left';
  assert (select count(*) from jsonb_array_elements(r->'players') e where e->>'user_id' is not null and e->>'name' is not null) = 3, 'players carry id and name';
  assert pg_temp.fails(format('select public.voice_begin(%L,%L)', t_1, gid), 'forbidden'), 'a player has no voice entry';
  assert pg_temp.fails(format('select public.voice_begin(%L,%L)', t_b, gid), 'forbidden'), 'an unrelated admin has no voice entry';
  assert pg_temp.fails(format('select public.voice_begin(%L,%L)', 'bogus-bogus-bogus-bogus', gid), 'unauthenticated'), 'needs a session';
  assert pg_temp.fails(format('select public.voice_begin(%L,%L)', t_a, gen_random_uuid()), 'not_found'), 'unknown session';
  r := public.voice_begin(t_sa, gid);
  assert jsonb_array_length(r->'players') = 3, 'super admin may use it on any session';
  g := public.create_session(t_sa, 'Voice later', array[p1,p3]::uuid[], now() + interval '1 day');
  update public.sessions set created_by = (select id from public.users where display_name = 'Ada') where id = (g->'session'->>'id')::uuid;
  insert into public.session_organisers (session_id, user_id) select (g->'session'->>'id')::uuid, id from public.users where display_name = 'Ada';
  assert pg_temp.fails(format('select public.voice_begin(%L,%L)', t_a, (g->'session'->>'id')::uuid), 'not_started'), 'not before the start (owner admin)';
  assert (public.voice_begin(t_sa, (g->'session'->>'id')::uuid)->>'remaining')::int >= 0, 'super admin bypasses, like adding a match';
  update public.sessions set starts_at = now() - interval '4 hours', ends_at = now() - interval '2 hours', expires_at = now() - interval '1 hour' where id = gid;
  assert pg_temp.fails(format('select public.voice_begin(%L,%L)', t_a, gid), 'window_expired'), 'not after the entry window (owner)';
  r := public.voice_begin(t_sa, gid);
  assert (r->>'remaining')::int >= 0, 'super admin bypasses the window';
  update public.sessions set status = 'closed', closed_at = now() where id = gid;
  assert pg_temp.fails(format('select public.voice_begin(%L,%L)', t_a, gid), 'session_closed'), 'not on a closed session';
  -- daily limit: per role, with a default for every other role
  assert (select value from public.app_config where key = 'voice_daily_limits') = '{"default": 30, "super_admin": 100}'::jsonb, 'default 30, super admin 100';
  g := public.create_session(t_a, 'Voice limit', array[p1,p3]::uuid[]);
  gid := (g->'session'->>'id')::uuid;
  delete from public.voice_usage;
  r := public.voice_begin(t_a, gid);
  assert (r->>'limit')::int = 30 and (r->>'remaining')::int = 29, 'an admin gets 30 a day';
  r := public.voice_begin(t_sa, gid);
  assert (r->>'limit')::int = 100 and (r->>'remaining')::int = 99, 'the super admin gets 100 a day';
  update public.app_config set value = '{"default": 2, "super_admin": 3}'::jsonb where key = 'voice_daily_limits';
  delete from public.voice_usage;
  perform public.voice_begin(t_a, gid);
  r := public.voice_begin(t_a, gid);
  assert (r->>'remaining')::int = 0, 'second use leaves none';
  assert pg_temp.fails(format('select public.voice_begin(%L,%L)', t_a, gid), 'rate_limited'), 'third use is refused';
  assert (select calls from public.voice_usage where day = (now() at time zone 'utc')::date and user_id = (select id from public.users where display_name = 'Ada')) = 2, 'refused calls are not counted';
  perform public.voice_begin(t_sa, gid); perform public.voice_begin(t_sa, gid); perform public.voice_begin(t_sa, gid);
  assert pg_temp.fails(format('select public.voice_begin(%L,%L)', t_sa, gid), 'rate_limited'), 'the super admin has its own, higher limit';
  update public.app_config set value = '{"super_admin": 3}'::jsonb where key = 'voice_daily_limits';
  delete from public.voice_usage;
  assert (public.voice_begin(t_a, gid)->>'limit')::int = 30, 'a role without an entry falls back to 30 (new users start there)';
  update public.app_config set value = '{"default": 30, "super_admin": 100}'::jsonb where key = 'voice_daily_limits';
  delete from public.voice_usage;
  insert into public.role_permissions (role, permission, scope) values ('player', 'voice_matches', 'participant');
  assert (public.voice_begin(t_1, gid)->>'remaining')::int = 29, 'granting the permission to players works';
  delete from public.role_permissions where role = 'player' and permission = 'voice_matches';
  assert pg_temp.fails(format('select public.voice_begin(%L,%L)', t_1, gid), 'forbidden'), 'and is refused again once revoked';

  -- voice_log ------------------------------------------------------------------------------
  g := public.create_session(t_a, 'Voice log', array[p1,p3]::uuid[]);
  gid := (g->'session'->>'id')::uuid;
  delete from public.voice_log;
  perform public.voice_record(t_a, gid, 'ok', 188);
  perform public.voice_record(t_a, gid, 'no_speech', null);
  assert (select count(*) from public.voice_log where session_id = gid and user_id = (select id from public.users where display_name = 'Ada')) = 2, 'rows are tagged with user and session';
  assert (select input_tokens from public.voice_log where outcome = 'ok') = 188 and (select input_tokens from public.voice_log where outcome = 'no_speech') is null, 'tokens kept, null when the model was not reached';
  perform public.voice_record('bogus-bogus-bogus-bogus', gid, 'ok', 1);
  perform public.voice_record(null, gid, 'ok', 1);
  assert (select count(*) from public.voice_log) = 2, 'unknown or missing logins are not logged';
  perform public.voice_record(t_a, gen_random_uuid(), 'timeout', null);
  assert (select count(*) from public.voice_log where outcome = 'timeout' and session_id is null) = 1, 'an unknown session is logged without a session reference';
  perform public.close_session(t_sa, gid, (public.get_session(gid, t_sa)->'session'->>'version')::int);
  delete from public.sessions where id = gid;
  assert (select count(*) from public.voice_log where outcome in ('ok', 'no_speech') and session_id is null) = 2, 'deleting a session keeps its log rows';
  assert not has_function_privilege('anon', 'public.voice_record(text, uuid, text, int)', 'execute')
     and not has_function_privilege('authenticated', 'public.voice_record(text, uuid, text, int)', 'execute')
     and has_function_privilege('service_role', 'public.voice_record(text, uuid, text, int)', 'execute'), 'only the service role may write the log';
  assert not has_table_privilege('anon', 'public.voice_log', 'select') and not has_table_privilege('authenticated', 'public.voice_log', 'select'), 'the table is closed to API roles';

  -- API roles cannot reach helpers --------------------------------------------
  assert (select count(*) from information_schema.routine_privileges
          where routine_schema = 'public' and routine_name like 'app\_%' and routine_name <> 'app_pre_request' and grantee in ('anon', 'authenticated', 'PUBLIC')) = 0,
         'no app_* helper is executable by API roles (except the origin gate, which PostgREST must call)';

  raise exception 'TESTS_PASSED';
end $$;
