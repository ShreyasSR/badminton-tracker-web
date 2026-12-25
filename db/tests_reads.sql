-- Read-path tests. One transaction; always rolls back (expect message TESTS_PASSED).
--   supabase db query --remote --yes -f db/tests_reads.sql
create or replace function pg_temp.fails(p_sql text, p_code text) returns boolean
language plpgsql as $$
begin
  execute p_sql;
  return false;
exception when others then
  return sqlerrm = p_code;
end $$;

create or replace function pg_temp.titled(p_list jsonb, p_title text) returns jsonb
language sql as $f$ select e from jsonb_array_elements(p_list) e where e->'session'->>'title' = p_title limit 1 $f$;

do $$
declare
  ada uuid; adb uuid; p1 uuid; p2 uuid; p5 uuid;
  t_sa text; t_a text; t_b text; t_1 text; t_5 text;
  g jsonb; live uuid; shut uuid; old uuid; r jsonb; txt text;
  hp text := extensions.crypt('passcode1', extensions.gen_salt('bf'));
begin
  insert into public.users (username, display_name, passcode_hash, role) values
    ('r_root', 'Root', hp, 'super_admin'), ('r_ada', 'Ada', hp, 'admin'), ('r_adb', 'Adb', hp, 'admin'),
    ('r_p1', 'P1', hp, 'player'), ('r_p2', 'P2', hp, 'player'), ('r_p5', 'P5', hp, 'player');
  select id into ada from public.users where username = 'r_ada';
  select id into adb from public.users where username = 'r_adb';
  select id into p1 from public.users where username = 'r_p1';
  select id into p2 from public.users where username = 'r_p2';
  select id into p5 from public.users where username = 'r_p5';
  t_sa := public.login('r_root', 'passcode1')->>'token';
  t_a  := public.login('r_ada', 'passcode1')->>'token';
  t_b  := public.login('r_adb', 'passcode1')->>'token';
  t_1  := public.login('r_p1', 'passcode1')->>'token';
  t_5  := public.login('r_p5', 'passcode1')->>'token';

  g := public.create_session(t_a, 'Live', array[p1,p2]::uuid[]);
  live := (g->'session'->>'id')::uuid;
  g := public.add_match(t_1, live, array[p1]::uuid[], array[p2]::uuid[], 21, 10, 1);
  g := public.add_match(t_1, live, array[p2]::uuid[], array[p1]::uuid[], 21, 19, 2);

  g := public.create_session(t_a, 'Closed', array[p1,p2]::uuid[]);
  shut := (g->'session'->>'id')::uuid;
  perform public.close_session(t_a, shut, 1);

  g := public.create_session(t_a, 'Expired', array[p1,p2]::uuid[]);
  old := (g->'session'->>'id')::uuid;
  update public.sessions set expires_at = now() - interval '1 minute' where id = old;

  -- public live list -------------------------------------------------------
  r := jsonb_build_array(pg_temp.titled(public.get_live_sessions(), 'Live'));
  assert r->0 is not null and r->0 <> 'null'::jsonb, 'live session is public';
  assert pg_temp.titled(public.get_live_sessions(), 'Closed') is null and pg_temp.titled(public.get_live_sessions(), 'Expired') is null, 'closed and expired sessions are not public';
  txt := public.get_live_sessions()::text;
  assert position(p1::text in txt) = 0 and position(p2::text in txt) = 0 and position(ada::text in txt) = 0, 'no user ids in public output';
  assert not (r->0->'session' ? 'created_by'), 'no created_by in public output';
  assert r->0->'standings'->0->>'name' is not null and jsonb_array_length(r->0->'matches') = 2, 'public has names, matches, standings';
  assert r->0->'matches'->0->'team_a'->0->>'name' is not null, 'public match has player names';

  -- token-aware live list and participant picker -----------------------------
  r := jsonb_build_array(pg_temp.titled(public.get_live_sessions(t_1), 'Live'));
  assert r->0->'players'->0 ? 'user_id', 'participant gets full live payload';
  r := jsonb_build_array(pg_temp.titled(public.get_live_sessions(t_5), 'Live'));
  assert not (r->0->'players'->0 ? 'user_id'), 'non-participant gets public live payload';
  assert pg_temp.fails('select public.get_live_sessions(''bogus-bogus-bogus-bogus'')', 'unauthenticated'), 'bad token rejected';
  assert jsonb_array_length(public.list_players(t_a)) >= 6, 'admin can list players';
  assert jsonb_array_length(public.list_players(t_1)) > 0 and pg_temp.fails('select public.list_players(''bogus-bogus-bogus-bogus'')', 'unauthenticated'), 'players list players to create sessions';

  -- my_sessions -----------------------------------------------------------------
  assert jsonb_array_length(public.my_sessions(t_1)) = 2, 'participant sees own finished sessions (running ones are on Live)';
  assert jsonb_array_length(public.my_sessions(t_5)) = 0, 'non-participant sees none';
  assert jsonb_array_length(public.my_sessions(t_b)) = 0, 'other admin sees none';
  assert jsonb_array_length(public.my_sessions(t_a)) = 2, 'owner admin sees own';
  assert jsonb_array_length(public.my_sessions(t_sa)) = 2, 'super admin sees all (including other users'' sessions)';
  assert pg_temp.fails('select public.my_sessions(''bogus-bogus-bogus-bogus'')', 'unauthenticated'), 'my_sessions needs login';
  assert jsonb_array_length(public.my_sessions(t_1, 1)) = 1, 'page size is honoured';
  assert public.my_sessions(t_1, 1, 0)->0->'session'->>'id' <> public.my_sessions(t_1, 1, 1)->0->'session'->>'id', 'offset gives the next page';
  assert jsonb_array_length(public.my_sessions(t_1, 10, 2)) = 0, 'nothing past the end';
  assert (public.my_sessions(t_1)->0->'session'->>'starts_at')::timestamptz >= (public.my_sessions(t_1)->1->'session'->>'starts_at')::timestamptz, 'newest first';
  assert jsonb_array_length(public.my_sessions(t_1, 0)) = 1 and jsonb_array_length(public.my_sessions(t_1, null, null)) = 2, 'silly page sizes are clamped';

  -- get_session -------------------------------------------------------------------
  r := public.get_session(live);
  assert r->'players'->0 ? 'name' and not (r->'players'->0 ? 'user_id'), 'anon sees public form of live session';
  assert pg_temp.fails(format('select public.get_session(%L)', shut), 'not_found'), 'anon cannot see closed session';
  assert pg_temp.fails(format('select public.get_session(%L, %L)', shut, t_5), 'not_found'), 'non-participant cannot see closed session';
  assert pg_temp.fails(format('select public.get_session(%L, %L)', shut, t_b), 'not_found'), 'other admin cannot see closed session';
  assert (public.get_session(shut, t_1)->'session'->>'title') = 'Closed', 'participant sees closed session';
  assert (public.get_session(old, t_a)->'session'->>'title') = 'Expired', 'owner sees expired session';
  assert (public.get_session(live, t_1)->'players'->0 ? 'user_id'), 'participants get full payload';
  assert pg_temp.fails(format('select public.get_session(%L)', gen_random_uuid()), 'not_found'), 'unknown session';

  -- history -----------------------------------------------------------------------
  r := public.get_session_history(t_1, live);
  assert jsonb_array_length(r) = 3 and (r->0->>'version')::int = 3, 'history newest first';
  assert r->0->>'action' = 'match_added' and r->0->>'actor_name' = 'P1', 'history entry fields';
  assert not (r->0 ? 'snapshot'), 'history list has no snapshots';
  assert jsonb_array_length(public.get_session_history(t_a, live)) = 3, 'owner admin reads history';
  assert jsonb_array_length(public.get_session_history(t_sa, live)) = 3, 'super admin reads history';
  assert pg_temp.fails(format('select public.get_session_history(%L,%L)', t_5, live), 'forbidden'), 'non-participant cannot read history';
  assert pg_temp.fails(format('select public.get_session_history(%L,%L)', t_b, live), 'forbidden'), 'other admin cannot read history';
  assert pg_temp.fails(format('select public.get_session_history(%L,%L)', 'bogus-bogus-bogus-bogus', live), 'unauthenticated'), 'history needs login';

  -- historical state ------------------------------------------------------------------
  r := public.get_session_version(t_1, live, 1);
  assert jsonb_array_length(r->'matches') = 0 and r->>'action' = 'session_created', 'v1 had no matches';
  assert (r->'standings'->0->>'played')::int = 0, 'v1 standings empty';
  r := public.get_session_version(t_1, live, 2);
  assert jsonb_array_length(r->'matches') = 1 and (r->'standings'->0->>'name') = 'P1' and (r->'standings'->0->>'won')::int = 1, 'v2 standings: P1 leads 1-0';
  r := public.get_session_version(t_1, live, 3);
  assert jsonb_array_length(r->'matches') = 2 and (r->'standings'->0->>'won')::int = 1, 'v3 standings: 1-1 each';
  assert (r->'standings'->0->>'name') = 'P1', 'v3 tiebreak on point difference puts P1 first';
  assert r->'standings' = public.get_session(live, t_1)->'standings', 'latest version matches live standings (SC-004)';
  assert pg_temp.fails(format('select public.get_session_version(%L,%L,99)', t_1, live), 'not_found'), 'unknown version';
  assert pg_temp.fails(format('select public.get_session_version(%L,%L,1)', t_5, live), 'forbidden'), 'version read is permission checked';

  raise exception 'TESTS_PASSED';
end $$;
