-- User-management tests. One transaction; always rolls back (expect message TESTS_PASSED).
--   supabase db query --remote --yes -f db/tests_users.sql
do $$
declare
  sa uuid; sa2 uuid; adm uuid; pl uuid;
  t_sa text; t_adm text; t_pl text;
  u jsonb; ok boolean; n int;
begin
  -- isolate from real users so the last-super-admin guard is deterministic (rolled back with everything else)
  update public.users set active = false;
  insert into public.users (username, display_name, passcode_hash, role)
  values ('t_root', 'Root', extensions.crypt('rootpass1', extensions.gen_salt('bf')), 'super_admin') returning id into sa;
  t_sa := public.login('t_root', 'rootpass1')->>'token';

  -- create with chosen usernames
  u := public.create_user(t_sa, 'T_Admin', 'Admin One', 'adminpass', 'admin');
  adm := (u->>'id')::uuid;
  assert u->>'username' = 'T_Admin' and u->>'role' = 'admin', 'admin created with chosen username';
  u := public.create_user(t_sa, 't_player', 'Player One', 'playerpass', 'player');
  pl := (u->>'id')::uuid;
  assert not (u ? 'passcode_hash'), 'hash never returned';

  -- validation
  ok := false; begin perform public.create_user(t_sa, 't_ADMIN', 'Dup', 'abcdef', 'player'); exception when others then ok := sqlerrm = 'username_taken'; end;
  assert ok, 'case-insensitive duplicate rejected';
  ok := false; begin perform public.create_user(t_sa, 'a b', 'X', 'abcdef', 'player'); exception when others then ok := sqlerrm = 'invalid_input'; end;
  assert ok, 'bad username rejected';
  ok := false; begin perform public.create_user(t_sa, 'short_pw', 'X', '123', 'player'); exception when others then ok := sqlerrm = 'invalid_input'; end;
  assert ok, 'short passcode rejected';
  ok := false; begin perform public.create_user(t_sa, 'bad_role', 'X', 'abcdef', 'owner'); exception when others then ok := sqlerrm = 'invalid_input'; end;
  assert ok, 'unknown role rejected';

  -- non-super-admins are denied everything
  t_adm := public.login('t_admin', 'adminpass')->>'token';
  t_pl  := public.login('t_player', 'playerpass')->>'token';
  ok := false; begin perform public.list_users(t_adm); exception when others then ok := sqlerrm = 'forbidden'; end;
  assert ok, 'admin cannot list users';
  ok := false; begin perform public.create_user(t_adm, 'nope_1', 'X', 'abcdef', 'player'); exception when others then ok := sqlerrm = 'forbidden'; end;
  assert ok, 'admin cannot create users';
  ok := false; begin perform public.delete_user(t_adm, pl); exception when others then ok := sqlerrm = 'forbidden'; end;
  assert ok, 'admin cannot delete users';
  ok := false; begin perform public.update_user(t_pl, pl, 'Me', 'super_admin', true); exception when others then ok := sqlerrm = 'forbidden'; end;
  assert ok, 'player cannot self-promote';
  ok := false; begin perform public.reset_passcode(t_pl, adm, 'hacked123'); exception when others then ok := sqlerrm = 'forbidden'; end;
  assert ok, 'player cannot reset passcodes';
  ok := false; begin perform public.list_users('bogus-token-bogus-token-bogus'); exception when others then ok := sqlerrm = 'unauthenticated'; end;
  assert ok, 'bad token rejected';

  assert jsonb_array_length(public.list_users(t_sa)) = (select count(*) from public.users), 'super admin lists all users';
  assert jsonb_array_length(public.list_roles(t_sa)) = 3, 'super admin lists roles';

  -- update / deactivate revokes sessions
  u := public.update_user(t_sa, pl, 'Player Renamed', 'player', false);
  assert u->>'display_name' = 'Player Renamed' and not (u->>'active')::boolean, 'updated';
  select count(*) into n from public.sessions where user_id = pl;
  assert n = 0, 'deactivation revokes sessions';
  assert public.login('t_player', 'playerpass')->>'error' = 'invalid_credentials', 'deactivated cannot log in';
  perform public.update_user(t_sa, pl, 'Player Renamed', 'player', true);

  -- reset passcode revokes sessions and works
  t_pl := public.login('t_player', 'playerpass')->>'token';
  perform public.reset_passcode(t_sa, pl, 'newpass99');
  select count(*) into n from public.sessions where user_id = pl;
  assert n = 0, 'reset revokes sessions';
  assert (public.login('t_player', 'newpass99')->>'ok')::boolean, 'new passcode works';
  assert public.login('t_player', 'playerpass')->>'error' is not null, 'old passcode fails';

  -- last super admin guard
  ok := false; begin perform public.delete_user(t_sa, sa); exception when others then ok := sqlerrm = 'last_super_admin'; end;
  assert ok, 'cannot delete last super admin';
  ok := false; begin perform public.update_user(t_sa, sa, 'Root', 'admin', true); exception when others then ok := sqlerrm = 'last_super_admin'; end;
  assert ok, 'cannot demote last super admin';
  ok := false; begin perform public.update_user(t_sa, sa, 'Root', 'super_admin', false); exception when others then ok := sqlerrm = 'last_super_admin'; end;
  assert ok, 'cannot deactivate last super admin';

  -- with a second super admin, the first can be demoted
  u := public.create_user(t_sa, 't_root2', 'Root Two', 'rootpass2', 'super_admin');
  sa2 := (u->>'id')::uuid;
  perform public.update_user(t_sa, sa, 'Root', 'admin', true);

  -- delete
  t_sa := public.login('t_root2', 'rootpass2')->>'token';
  perform public.delete_user(t_sa, pl);
  assert not exists (select 1 from public.users where id = pl), 'user deleted';
  ok := false; begin perform public.delete_user(t_sa, pl); exception when others then ok := sqlerrm = 'not_found'; end;
  assert ok, 'delete missing user -> not_found';

  -- anon cannot call user RPC helpers
  ok := false;
  begin set local role anon; perform public.app_other_super_admins(sa); exception when insufficient_privilege then ok := true; end;
  reset role;
  assert ok, 'anon cannot call internal helper';

  raise exception 'TESTS_PASSED';
end $$;
