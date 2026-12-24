-- Temporary passcodes must be changed at first login; sessions report when they really ended.
alter table public.users add column must_change_passcode boolean not null default false;

CREATE OR REPLACE FUNCTION public.create_user(p_token text, p_username text, p_display_name text, p_passcode text, p_role text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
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

  insert into public.users (username, display_name, passcode_hash, role, created_by, must_change_passcode)
  values (v_username, v_name, crypt(p_passcode, gen_salt('bf')), p_role, v_me, true)
  returning * into v_user;
  return public.app_user_json(v_user);
end $function$;

CREATE OR REPLACE FUNCTION public.reset_passcode(p_token text, p_user_id uuid, p_new_passcode text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_me uuid := public.app_user_from_token(p_token);
  v_old public.users;
begin
  if not public.app_can(v_me, 'edit_users') then raise exception 'forbidden'; end if;
  select * into v_old from public.users where id = p_user_id;
  if v_old.id is null then raise exception 'not_found'; end if;
  if not public.app_can_manage_role(v_me, v_old.role) then raise exception 'forbidden'; end if;
  perform public.app_check_passcode(p_new_passcode);
  update public.users set passcode_hash = crypt(p_new_passcode, gen_salt('bf')), must_change_passcode = (id <> v_me) where id = p_user_id;
  delete from public.login_sessions where user_id = p_user_id;
  delete from public.login_attempts where lower(username) = lower(v_old.username);
end $function$;

CREATE OR REPLACE FUNCTION public.change_passcode(p_token text, p_current text, p_new text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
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

  update public.users set passcode_hash = crypt(p_new, gen_salt('bf')), must_change_passcode = false where id = v_id;
  delete from public.login_sessions
  where user_id = v_id and token_hash <> encode(digest(p_token, 'sha256'), 'hex');
  delete from public.login_attempts where lower(username) = lower(v_user.username) and not success;
  return jsonb_build_object('ok', true);
end $function$;

CREATE OR REPLACE FUNCTION public.app_user_payload(p_user_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
  select jsonb_build_object(
    'id', u.id,
    'username', u.username,
    'display_name', u.display_name,
    'role', u.role,
    'must_change_passcode', u.must_change_passcode,
    'permissions', coalesce((
      select jsonb_agg(jsonb_build_object('permission', rp.permission, 'scope', rp.scope)
                       order by rp.permission, rp.scope)
      from public.role_permissions rp where rp.role = u.role), '[]'::jsonb)
  )
  from public.users u where u.id = p_user_id;
$function$;

CREATE OR REPLACE FUNCTION public.app_session_payload(p_session_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  s jsonb := public.app_session_snapshot(p_session_id);
  g public.sessions;
  v_ended boolean;
  v_admins jsonb;
  v_players jsonb;
begin
  if s is null then raise exception 'not_found'; end if;
  select * into g from public.sessions where id = p_session_id;
  v_ended := g.status = 'closed' or now() >= g.ends_at;

  s := jsonb_set(s, '{session,is_live}', to_jsonb(g.status = 'open' and g.starts_at <= now() and g.expires_at > now()));
  s := jsonb_set(s, '{session,is_upcoming}', to_jsonb(g.status = 'open' and g.starts_at > now()));
  s := jsonb_set(s, '{session,in_grace}', to_jsonb(g.status = 'open' and now() >= g.ends_at and now() < g.expires_at));
  s := jsonb_set(s, '{session,backdated}', to_jsonb(g.backdated));

  select coalesce(jsonb_agg(jsonb_build_object('user_id', x.id, 'name', x.display_name, 'owner', x.ord = 0) order by x.ord, lower(x.display_name)), '[]'::jsonb)
    into v_admins
  from (
    select u.id, u.display_name, 0 as ord from public.users u where u.id = g.created_by
    union
    select u.id, u.display_name, 1 from public.users u
      join public.session_players gp on gp.user_id = u.id and gp.session_id = p_session_id
     where u.active and u.role in ('admin', 'super_admin') and u.id is distinct from g.created_by
    union
    select u.id, u.display_name, 2 from public.users u
     where u.active and u.role = 'super_admin' and u.id is distinct from g.created_by
       and not exists (select 1 from public.session_players gp where gp.session_id = p_session_id and gp.user_id = u.id)
  ) x;
  s := jsonb_set(s, '{session,admins}', v_admins);
  -- set only when the session was closed before its planned end
  if g.status = 'closed' and g.closed_at < g.ends_at then
    s := jsonb_set(s, '{session,ended_at}', to_jsonb(g.closed_at));
  end if;

  select coalesce(jsonb_agg(
    jsonb_build_object('user_id', gp.user_id, 'name', gp.display_name,
      'here', (not v_ended) and exists (select 1 from public.session_presence pr
                      where pr.session_id = gp.session_id and pr.user_id = gp.user_id and pr.end_at is null),
      'attended', exists (select 1 from public.session_presence pr
                      where pr.session_id = gp.session_id and pr.user_id = gp.user_id),
      'no_show', (gp.no_show or (v_ended and not g.backdated and not exists (select 1 from public.session_presence pr
                                  where pr.session_id = gp.session_id and pr.user_id = gp.user_id))))
    order by gp.display_name, gp.id), '[]'::jsonb) into v_players
  from public.session_players gp where gp.session_id = p_session_id;
  s := jsonb_set(s, '{players}', v_players);

  return s || jsonb_build_object('standings', public.app_standings(s));
end $function$;
