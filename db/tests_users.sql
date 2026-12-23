-- User-management tests. One transaction; always rolls back (expect message TESTS_PASSED).
--   supabase db query --remote --yes -f db/tests_users.sql
do $$
declare
  sa uuid; sa2 uuid; adm uuid; pl uuid;
  t_sa text; t_adm text; t_pl text;
  u jsonb; ok boolean; n int; pc text;
begin
  -- isolate from real users so the last-super-admin guard is deterministic (rolled back with everything else)
  update public.users set active = false;
  insert into public.users (username, display_name, passcode_hash, role)
  values ('t_root', 'Root', extensions.crypt('735190', extensions.gen_salt('bf')), 'super_admin') returning id into sa;
  t_sa := public.login('t_root', '735190')->>'token';

  -- create with chosen usernames
  u := public.create_user(t_sa, 'T_Admin', 'Admin One', '482917', 'admin');
  adm := (u->>'id')::uuid;
  assert u->>'username' = 'T_Admin' and u->>'role' = 'admin', 'admin created with chosen username';
  u := public.create_user(t_sa, 't_player', 'Player One', '573820', 'player');
  pl := (u->>'id')::uuid;
  assert not (u ? 'passcode_hash'), 'hash never returned';

  -- validation
  ok := false; begin perform public.create_user(t_sa, 't_ADMIN', 'Dup', '381945', 'player'); exception when others then ok := sqlerrm = 'username_taken'; end;
  assert ok, 'case-insensitive duplicate rejected';
  ok := false; begin perform public.create_user(t_sa, 'a b', 'X', '381945', 'player'); exception when others then ok := sqlerrm = 'invalid_input'; end;
  assert ok, 'bad username rejected';
  ok := false; begin perform public.create_user(t_sa, 'short_pw', 'X', '123', 'player'); exception when others then ok := sqlerrm = 'invalid_input'; end;
  assert ok, 'short passcode rejected';
  foreach pc in array array['12345', '1234567', '12345a', 'abcdef', ' 12345', '12 345', '000000', '111111', '999999', '123456', '234567', '654321', '098765', '012345']::text[] loop
    ok := false; begin perform public.create_user(t_sa, 'pw_chk', 'X', pc, 'player'); exception when others then ok := sqlerrm = 'invalid_input'; end;
    assert ok, 'passcode rejected: ' || pc;
  end loop;
  u := public.create_user(t_sa, 'pw_ok', 'Pw Ok', '482915', 'player');
  assert u->>'username' = 'pw_ok', 'a 6-digit non-trivial passcode is accepted';
  assert (public.login('pw_ok', '482915')->>'ok')::boolean, 'login works with it';
  ok := false; begin perform public.create_user(t_sa, 'bad_role', 'X', '381945', 'owner'); exception when others then ok := sqlerrm = 'invalid_input'; end;
  assert ok, 'unknown role rejected';

  -- non-super-admins are denied everything
  t_adm := public.login('t_admin', '482917')->>'token';
  t_pl  := public.login('t_player', '573820')->>'token';
  -- admins: add/update players only, never admins/super admins, never delete
  assert (select count(*) from jsonb_array_elements(public.list_users(t_adm)) e where e->>'role' <> 'player') = 0, 'admin sees players only';
  assert jsonb_array_length(public.list_roles(t_adm)) = 1 and public.list_roles(t_adm)->0->>'name' = 'player', 'admin sees the player role only';
  u := public.create_user(t_adm, 'adm_made', 'Made By Admin', '381945', 'player');
  assert u->>'role' = 'player', 'admin can create a player';
  ok := false; begin perform public.create_user(t_adm, 'adm_nope', 'X', '381945', 'admin'); exception when others then ok := sqlerrm = 'forbidden'; end;
  assert ok, 'admin cannot create an admin';
  ok := false; begin perform public.create_user(t_adm, 'adm_nope', 'X', '381945', 'super_admin'); exception when others then ok := sqlerrm = 'forbidden'; end;
  assert ok, 'admin cannot create a super admin';
  u := public.update_user(t_adm, (u->>'id')::uuid, 'Renamed By Admin', 'player', true);
  assert u->>'display_name' = 'Renamed By Admin', 'admin can update a player';
  ok := false; begin perform public.update_user(t_adm, (u->>'id')::uuid, 'X', 'admin', true); exception when others then ok := sqlerrm = 'forbidden'; end;
  assert ok, 'admin cannot promote a player';
  ok := false; begin perform public.update_user(t_adm, adm, 'Me', 'admin', true); exception when others then ok := sqlerrm = 'forbidden'; end;
  assert ok, 'admin cannot edit an admin (even themselves)';
  ok := false; begin perform public.update_user(t_adm, sa, 'Root', 'player', true); exception when others then ok := sqlerrm = 'forbidden'; end;
  assert ok, 'admin cannot edit a super admin';
  ok := false; begin perform public.reset_passcode(t_adm, sa, '102938'); exception when others then ok := sqlerrm = 'forbidden'; end;
  assert ok, 'admin cannot reset a super admin passcode';
  perform public.reset_passcode(t_adm, (u->>'id')::uuid, '924013');
  assert (public.login('adm_made', '924013')->>'ok')::boolean, 'admin can reset a player passcode';
  u := public.update_user(t_adm, (u->>'id')::uuid, 'Renamed By Admin', 'player', false);
  assert not (u->>'active')::boolean, 'admin can deactivate a player';
  ok := false; begin perform public.delete_user(t_adm, (u->>'id')::uuid); exception when others then ok := sqlerrm = 'forbidden'; end;
  assert ok, 'admin cannot delete a user';
  ok := false; begin perform public.delete_user(t_adm, pl); exception when others then ok := sqlerrm = 'forbidden'; end;
  assert ok, 'admin cannot delete users';
  ok := false; begin perform public.update_user(t_pl, pl, 'Me', 'super_admin', true); exception when others then ok := sqlerrm = 'forbidden'; end;
  assert ok, 'player cannot self-promote';
  ok := false; begin perform public.reset_passcode(t_pl, adm, '102938'); exception when others then ok := sqlerrm = 'forbidden'; end;
  assert ok, 'player cannot reset passcodes';
  ok := false; begin perform public.list_users('bogus-token-bogus-token-bogus'); exception when others then ok := sqlerrm = 'unauthenticated'; end;
  assert ok, 'bad token rejected';

  assert jsonb_array_length(public.list_users(t_sa)) = (select count(*) from public.users), 'super admin lists all users';
  assert jsonb_array_length(public.list_roles(t_sa)) = 3, 'super admin lists roles';

  -- update / deactivate revokes logins
  u := public.update_user(t_sa, pl, 'Player Renamed', 'player', false);
  assert u->>'display_name' = 'Player Renamed' and not (u->>'active')::boolean, 'updated';
  select count(*) into n from public.login_sessions where user_id = pl;
  assert n = 0, 'deactivation revokes logins';
  assert public.login('t_player', '573820')->>'error' = 'invalid_credentials', 'deactivated cannot log in';
  perform public.update_user(t_sa, pl, 'Player Renamed', 'player', true);

  -- reset passcode revokes logins and works
  t_pl := public.login('t_player', '573820')->>'token';
  perform public.reset_passcode(t_sa, pl, '619204');
  select count(*) into n from public.login_sessions where user_id = pl;
  assert n = 0, 'reset revokes logins';
  assert (public.login('t_player', '619204')->>'ok')::boolean, 'new passcode works';
  assert public.login('t_player', '573820')->>'error' is not null, 'old passcode fails';

  -- last super admin guard
  ok := false; begin perform public.delete_user(t_sa, sa); exception when others then ok := sqlerrm = 'last_super_admin'; end;
  assert ok, 'cannot delete last super admin';
  ok := false; begin perform public.update_user(t_sa, sa, 'Root', 'admin', true); exception when others then ok := sqlerrm = 'last_super_admin'; end;
  assert ok, 'cannot demote last super admin';
  ok := false; begin perform public.update_user(t_sa, sa, 'Root', 'super_admin', false); exception when others then ok := sqlerrm = 'last_super_admin'; end;
  assert ok, 'cannot deactivate last super admin';

  -- with a second super admin, the first can be demoted
  u := public.create_user(t_sa, 't_root2', 'Root Two', '846201', 'super_admin');
  sa2 := (u->>'id')::uuid;
  perform public.update_user(t_sa, sa, 'Root', 'admin', true);

  -- delete
  t_sa := public.login('t_root2', '846201')->>'token';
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
