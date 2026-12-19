-- Auth: session lookup, login with lockout, logout, whoami.
-- Login failures are returned (not raised) so the attempt row is committed.

create or replace function public.app_user_from_token(p_token text)
returns uuid
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_user uuid;
begin
  if p_token is null or length(p_token) < 20 then
    raise exception 'unauthenticated';
  end if;

  select s.user_id into v_user
  from public.sessions s
  join public.users u on u.id = s.user_id
  where s.token_hash = encode(digest(p_token, 'sha256'), 'hex')
    and s.expires_at > now()
    and u.active;

  if v_user is null then
    raise exception 'unauthenticated';
  end if;
  return v_user;
end $$;

create or replace function public.app_user_payload(p_user_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = public, extensions
as $$
  select jsonb_build_object(
    'id', u.id,
    'username', u.username,
    'display_name', u.display_name,
    'role', u.role,
    'permissions', coalesce((
      select jsonb_agg(jsonb_build_object('permission', rp.permission, 'scope', rp.scope)
                       order by rp.permission, rp.scope)
      from public.role_permissions rp where rp.role = u.role), '[]'::jsonb)
  )
  from public.users u where u.id = p_user_id;
$$;

create or replace function public.login(p_username text, p_passcode text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_user public.users;
  v_fails int;
  v_token text;
  v_username text := btrim(coalesce(p_username, ''));
begin
  if v_username = '' or coalesce(p_passcode, '') = '' then
    return jsonb_build_object('ok', false, 'error', 'invalid_credentials');
  end if;

  select count(*) into v_fails
  from public.login_attempts
  where lower(username) = lower(v_username) and not success and at > now() - interval '10 minutes';

  if v_fails >= 5 then
    return jsonb_build_object('ok', false, 'error', 'locked_out');
  end if;

  select * into v_user from public.users where lower(username) = lower(v_username);

  if v_user.id is null then
    -- Burn comparable time so unknown usernames are not distinguishable.
    perform crypt(p_passcode, gen_salt('bf'));
  end if;

  if v_user.id is null or not v_user.active or v_user.passcode_hash <> crypt(p_passcode, v_user.passcode_hash) then
    insert into public.login_attempts (username, success) values (lower(v_username), false);
    return jsonb_build_object('ok', false, 'error', 'invalid_credentials');
  end if;

  insert into public.login_attempts (username, success) values (lower(v_username), true);
  -- A successful login clears earlier failures from the lockout count.
  delete from public.login_attempts where lower(username) = lower(v_username) and not success;
  delete from public.sessions where expires_at < now();

  v_token := encode(gen_random_bytes(32), 'hex');
  insert into public.sessions (token_hash, user_id)
  values (encode(digest(v_token, 'sha256'), 'hex'), v_user.id);

  return jsonb_build_object('ok', true, 'token', v_token, 'user', public.app_user_payload(v_user.id));
end $$;

create or replace function public.logout(p_token text)
returns void
language sql
security definer
set search_path = public, extensions
as $$
  delete from public.sessions where token_hash = encode(digest(coalesce(p_token, ''), 'sha256'), 'hex');
$$;

create or replace function public.whoami(p_token text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
begin
  return public.app_user_payload(public.app_user_from_token(p_token));
end $$;

revoke execute on function public.app_user_from_token(text) from public, anon, authenticated;
revoke execute on function public.app_user_payload(uuid) from public, anon, authenticated;
grant execute on function public.login(text, text) to anon, authenticated;
grant execute on function public.logout(text) to anon, authenticated;
grant execute on function public.whoami(text) to anon, authenticated;
