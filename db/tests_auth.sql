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
  assert jsonb_array_length(r->'user'->'permissions') >= 4, 'player has permission grants';
  tok := r->>'token';

  assert public.whoami(tok)->>'username' = 't_player', 'whoami works';
  assert (select token_hash from public.login_sessions limit 1) <> tok, 'token stored hashed';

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

  -- change_passcode ------------------------------------------------------------------
  update public.users set active = true where username = 't_player';
  delete from public.login_attempts;
  r := public.login('t_player', 'goodpass1');
  tok := r->>'token';
  declare tok2 text; begin
    tok2 := public.login('t_player', 'goodpass1')->>'token';             -- a second device
    assert public.change_passcode(tok, 'wrongpass', '591834')->>'error' = 'invalid_credentials', 'wrong current passcode rejected';
    ok := false; begin perform public.change_passcode(tok, 'goodpass1', '12345'); exception when others then ok := sqlerrm = 'invalid_input'; end;
    assert ok, 'short new passcode rejected';
    ok := false; begin perform public.change_passcode(tok, 'goodpass1', 'goodpass1'); exception when others then ok := sqlerrm = 'invalid_input'; end;
    assert ok, 'unchanged passcode rejected';
    ok := false; begin perform public.change_passcode('bogus-bogus-bogus-bogus', 'goodpass1', '591834'); exception when others then ok := sqlerrm = 'unauthenticated'; end;
    assert ok, 'needs a session';
    ok := false; begin perform public.change_passcode(tok, 'goodpass1', '123456'); exception when others then ok := sqlerrm = 'invalid_input'; end;
    assert ok, 'trivial new passcode rejected';
    ok := false; begin perform public.change_passcode(tok, 'goodpass1', 'letters1'); exception when others then ok := sqlerrm = 'invalid_input'; end;
    assert ok, 'non-digit new passcode rejected';
    assert (public.change_passcode(tok, 'goodpass1', '591834')->>'ok')::boolean, 'change succeeds (legacy passcode -> 6 digits)';
    assert public.whoami(tok)->>'username' = 't_player', 'current session stays logged in';
    ok := false; begin perform public.whoami(tok2); exception when others then ok := sqlerrm = 'unauthenticated'; end;
    assert ok, 'other logins are signed out';
    assert public.login('t_player', 'goodpass1')->>'error' = 'invalid_credentials', 'old passcode no longer works';
    assert (public.login('t_player', '591834')->>'ok')::boolean, 'new passcode works';
    -- failed attempts feed the lockout
    delete from public.login_attempts;
    tok := public.login('t_player', '591834')->>'token';
    for i in 1..5 loop perform public.change_passcode(tok, 'nope-nope', '260418'); end loop;
    assert public.change_passcode(tok, '591834', '260418')->>'error' = 'locked_out', 'repeated wrong current passcodes lock the account';
  end;

  raise exception 'TESTS_PASSED';
end $$;
