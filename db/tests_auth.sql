-- Auth tests. Runs in one transaction and always rolls back (raises at the end).
--   supabase db query --remote -f db/tests_auth.sql   -> expect error message TESTS_PASSED
do $$
declare
  r jsonb; tok text; i int; ok boolean;
begin
  insert into public.users (username, display_name, passcode_hash, role)
  values ('t_player', 'T Player', extensions.crypt('goodpass1', extensions.gen_salt('bf')), 'player');

  r := public.login('T_PLAYER', 'goodpass1');            -- case-insensitive username
  assert (r->>'ok')::boolean, 'login should succeed';
  assert r->'user'->>'role' = 'player', 'role in payload';
  assert jsonb_array_length(r->'user'->'permissions') = 4, 'player has 4 permission grants';
  tok := r->>'token';

  assert public.whoami(tok)->>'username' = 't_player', 'whoami works';
  assert (select token_hash from public.sessions limit 1) <> tok, 'token stored hashed';

  perform public.logout(tok);
  ok := false;
  begin perform public.whoami(tok); exception when others then ok := sqlerrm = 'unauthenticated'; end;
  assert ok, 'whoami after logout must fail';

  r := public.login('t_player', 'wrong');
  assert r->>'error' = 'invalid_credentials', 'wrong passcode';
  r := public.login('nobody', 'whatever1');
  assert r->>'error' = 'invalid_credentials', 'unknown user looks identical';

  for i in 1..4 loop perform public.login('t_player', 'wrong'); end loop;   -- 5 failures total
  r := public.login('t_player', 'goodpass1');
  assert r->>'error' = 'locked_out', 'locked after 5 failures, even with right passcode';

  delete from public.login_attempts;
  update public.users set active = false where username = 't_player';
  r := public.login('t_player', 'goodpass1');
  assert r->>'error' = 'invalid_credentials', 'deactivated user cannot log in';

  -- API roles must not reach tables or internal helpers
  ok := false;
  begin set local role anon; perform 1 from public.users; exception when insufficient_privilege then ok := true; end;
  reset role;
  assert ok, 'anon cannot select users';
  ok := false;
  begin set local role anon; perform public.app_can(gen_random_uuid(), 'add_users', null); exception when insufficient_privilege then ok := true; end;
  reset role;
  assert ok, 'anon cannot call app_can';

  raise exception 'TESTS_PASSED';
end $$;
