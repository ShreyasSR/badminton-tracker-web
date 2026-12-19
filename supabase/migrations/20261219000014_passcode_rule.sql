-- Passcodes set from now on must be exactly 6 digits and not trivially guessable.
-- Login still accepts any existing passcode.
create or replace function public.app_check_passcode(p text)
returns void
language plpgsql
immutable
set search_path = public, extensions
as $$
begin
  if p is null or p !~ '^[0-9]{6}$' then
    raise exception 'invalid_input' using detail = 'passcode';
  end if;
  if p ~ '^([0-9])\1{5}$' or p in ('012345', '123456', '234567', '345678', '456789', '567890',
                                  '098765', '987654', '876543', '765432', '654321', '543210') then
    raise exception 'invalid_input' using detail = 'passcode_weak';
  end if;
end $$;
revoke execute on function public.app_check_passcode(text) from public, anon, authenticated;

create or replace function public.create_user(
  p_token text, p_username text, p_display_name text, p_passcode text, p_role text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_me uuid := public.app_user_from_token(p_token);
  v_username text := btrim(coalesce(p_username, ''));
  v_name text := btrim(coalesce(p_display_name, ''));
  v_user public.users;
begin
  if not public.app_can(v_me, 'add_users') then raise exception 'forbidden'; end if;
  if not public.app_can_manage_role(v_me, p_role) then raise exception 'forbidden'; end if;
  if v_username !~ '^[A-Za-z0-9_.-]{3,24}$' then raise exception 'invalid_input' using detail = 'username'; end if;
  if length(v_name) not between 1 and 40 then raise exception 'invalid_input' using detail = 'display_name'; end if;
  perform public.app_check_passcode(p_passcode);
  if not exists (select 1 from public.roles where name = p_role) then raise exception 'invalid_input' using detail = 'role'; end if;
  if exists (select 1 from public.users where lower(username) = lower(v_username)) then raise exception 'username_taken'; end if;

  insert into public.users (username, display_name, passcode_hash, role, created_by)
  values (v_username, v_name, crypt(p_passcode, gen_salt('bf')), p_role, v_me)
  returning * into v_user;
  return public.app_user_json(v_user);
end $$;

create or replace function public.reset_passcode(p_token text, p_user_id uuid, p_new_passcode text)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_me uuid := public.app_user_from_token(p_token);
  v_old public.users;
begin
  if not public.app_can(v_me, 'edit_users') then raise exception 'forbidden'; end if;
  select * into v_old from public.users where id = p_user_id;
  if v_old.id is null then raise exception 'not_found'; end if;
  if not public.app_can_manage_role(v_me, v_old.role) then raise exception 'forbidden'; end if;
  perform public.app_check_passcode(p_new_passcode);
  update public.users set passcode_hash = crypt(p_new_passcode, gen_salt('bf')) where id = p_user_id;
  delete from public.sessions where user_id = p_user_id;
  delete from public.login_attempts where lower(username) = lower(v_old.username);
end $$;

create or replace function public.change_passcode(p_token text, p_current text, p_new text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_id uuid := public.app_user_from_token(p_token);
  v_user public.users;
  v_fails int;
begin
  select * into v_user from public.users where id = v_id;

  select count(*) into v_fails from public.login_attempts
  where lower(username) = lower(v_user.username) and not success and at > now() - interval '10 minutes';
  if v_fails >= 5 then
    return jsonb_build_object('ok', false, 'error', 'locked_out');
  end if;

  if coalesce(p_current, '') = '' or v_user.passcode_hash <> crypt(p_current, v_user.passcode_hash) then
    insert into public.login_attempts (username, success) values (lower(v_user.username), false);
    return jsonb_build_object('ok', false, 'error', 'invalid_credentials');
  end if;

  perform public.app_check_passcode(p_new);
  if p_new = p_current then raise exception 'invalid_input' using detail = 'passcode'; end if;

  update public.users set passcode_hash = crypt(p_new, gen_salt('bf')) where id = v_id;
  delete from public.sessions
  where user_id = v_id and token_hash <> encode(digest(p_token, 'sha256'), 'hex');
  delete from public.login_attempts where lower(username) = lower(v_user.username) and not success;
  return jsonb_build_object('ok', true);
end $$;
