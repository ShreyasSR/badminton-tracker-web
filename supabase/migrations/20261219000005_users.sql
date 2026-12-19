-- User management RPCs (super admin only via role_permissions) and game_players tweak.
-- Errors are stable codes in the message: unauthenticated, forbidden, not_found, invalid_input
-- (detail = field), username_taken, last_super_admin.

-- Deleting a user must not remove them from a game's participant list.
-- game_players keeps its display_name snapshot and user_id becomes nullable.
alter table public.game_players drop constraint game_players_pkey;
alter table public.game_players add column id bigserial primary key;
alter table public.game_players alter column user_id drop not null;
alter table public.game_players drop constraint game_players_user_id_fkey;
alter table public.game_players
  add constraint game_players_user_id_fkey foreign key (user_id) references public.users(id) on delete set null;
alter table public.game_players add constraint game_players_game_user_key unique (game_id, user_id);

create or replace function public.app_user_json(u public.users)
returns jsonb
language sql
immutable
as $$
  select jsonb_build_object('id', u.id, 'username', u.username, 'display_name', u.display_name,
                            'role', u.role, 'active', u.active, 'created_at', u.created_at);
$$;

-- Number of active super admins other than p_except.
create or replace function public.app_other_super_admins(p_except uuid)
returns int
language sql
stable
security definer
set search_path = public, extensions
as $$
  select count(*)::int from public.users where role = 'super_admin' and active and id <> p_except;
$$;

create or replace function public.list_users(p_token text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare v_me uuid := public.app_user_from_token(p_token);
begin
  if not public.app_can(v_me, 'edit_users') then raise exception 'forbidden'; end if;
  return coalesce((select jsonb_agg(public.app_user_json(u) order by lower(u.username)) from public.users u), '[]'::jsonb);
end $$;

create or replace function public.list_roles(p_token text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare v_me uuid := public.app_user_from_token(p_token);
begin
  if not public.app_can(v_me, 'edit_users') then raise exception 'forbidden'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'name', r.name, 'description', r.description,
      'permissions', coalesce((select jsonb_agg(jsonb_build_object('permission', rp.permission, 'scope', rp.scope)
                                                order by rp.permission, rp.scope)
                               from public.role_permissions rp where rp.role = r.name), '[]'::jsonb))
      order by r.name)
    from public.roles r), '[]'::jsonb);
end $$;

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
  if v_username !~ '^[A-Za-z0-9_.-]{3,24}$' then raise exception 'invalid_input' using detail = 'username'; end if;
  if length(v_name) not between 1 and 40 then raise exception 'invalid_input' using detail = 'display_name'; end if;
  if length(coalesce(p_passcode, '')) < 6 then raise exception 'invalid_input' using detail = 'passcode'; end if;
  if not exists (select 1 from public.roles where name = p_role) then raise exception 'invalid_input' using detail = 'role'; end if;
  if exists (select 1 from public.users where lower(username) = lower(v_username)) then raise exception 'username_taken'; end if;

  insert into public.users (username, display_name, passcode_hash, role, created_by)
  values (v_username, v_name, crypt(p_passcode, gen_salt('bf')), p_role, v_me)
  returning * into v_user;
  return public.app_user_json(v_user);
end $$;

create or replace function public.update_user(
  p_token text, p_user_id uuid, p_display_name text, p_role text, p_active boolean)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_me uuid := public.app_user_from_token(p_token);
  v_name text := btrim(coalesce(p_display_name, ''));
  v_old public.users;
  v_user public.users;
begin
  if not public.app_can(v_me, 'edit_users') then raise exception 'forbidden'; end if;
  select * into v_old from public.users where id = p_user_id for update;
  if v_old.id is null then raise exception 'not_found'; end if;
  if length(v_name) not between 1 and 40 then raise exception 'invalid_input' using detail = 'display_name'; end if;
  if not exists (select 1 from public.roles where name = p_role) then raise exception 'invalid_input' using detail = 'role'; end if;
  if p_active is null then raise exception 'invalid_input' using detail = 'active'; end if;

  if v_old.role = 'super_admin' and v_old.active and (p_role <> 'super_admin' or not p_active)
     and public.app_other_super_admins(v_old.id) = 0 then
    raise exception 'last_super_admin';
  end if;

  update public.users set display_name = v_name, role = p_role, active = p_active
  where id = p_user_id returning * into v_user;

  if not p_active then delete from public.sessions where user_id = p_user_id; end if;
  return public.app_user_json(v_user);
end $$;

create or replace function public.reset_passcode(p_token text, p_user_id uuid, p_new_passcode text)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v_me uuid := public.app_user_from_token(p_token);
begin
  if not public.app_can(v_me, 'edit_users') then raise exception 'forbidden'; end if;
  if length(coalesce(p_new_passcode, '')) < 6 then raise exception 'invalid_input' using detail = 'passcode'; end if;
  update public.users set passcode_hash = crypt(p_new_passcode, gen_salt('bf')) where id = p_user_id;
  if not found then raise exception 'not_found'; end if;
  delete from public.sessions where user_id = p_user_id;
  delete from public.login_attempts where lower(username) = (select lower(username) from public.users where id = p_user_id);
end $$;

create or replace function public.delete_user(p_token text, p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_me uuid := public.app_user_from_token(p_token);
  v_old public.users;
begin
  if not public.app_can(v_me, 'delete_users') then raise exception 'forbidden'; end if;
  select * into v_old from public.users where id = p_user_id for update;
  if v_old.id is null then raise exception 'not_found'; end if;
  if v_old.role = 'super_admin' and v_old.active and public.app_other_super_admins(v_old.id) = 0 then
    raise exception 'last_super_admin';
  end if;
  delete from public.users where id = p_user_id;
end $$;

revoke execute on function public.app_user_json(public.users) from public, anon, authenticated;
revoke execute on function public.app_other_super_admins(uuid) from public, anon, authenticated;
grant execute on function public.list_users(text) to anon, authenticated;
grant execute on function public.list_roles(text) to anon, authenticated;
grant execute on function public.create_user(text, text, text, text, text) to anon, authenticated;
grant execute on function public.update_user(text, uuid, text, text, boolean) to anon, authenticated;
grant execute on function public.reset_passcode(text, uuid, text) to anon, authenticated;
grant execute on function public.delete_user(text, uuid) to anon, authenticated;
