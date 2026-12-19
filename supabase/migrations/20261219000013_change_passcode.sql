-- Self-service passcode change. A wrong current passcode counts toward the same lockout as login.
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

  if length(coalesce(p_new, '')) < 6 or p_new = p_current then
    raise exception 'invalid_input' using detail = 'passcode';
  end if;

  update public.users set passcode_hash = crypt(p_new, gen_salt('bf')) where id = v_id;
  delete from public.sessions
  where user_id = v_id and token_hash <> encode(digest(p_token, 'sha256'), 'hex');
  delete from public.login_attempts where lower(username) = lower(v_user.username) and not success;
  return jsonb_build_object('ok', true);
end $$;

grant execute on function public.change_passcode(text, text, text) to anon, authenticated;
