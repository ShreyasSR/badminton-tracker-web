-- 002_permissions.sql: roles, permissions, seed matrix, and the permission check.
-- Run after 001_schema.sql. Safe to re-run.

insert into public.roles (name, description) values
  ('player',      'Takes part in games; adds and edits matches in games they are in'),
  ('admin',       'Creates and manages their own games'),
  ('super_admin', 'Full access to all users and games')
on conflict (name) do nothing;

insert into public.permissions (key, description) values
  ('add_users',      'Create users'),
  ('edit_users',     'Edit users, reset passcodes, deactivate'),
  ('delete_users',   'Delete users'),
  ('add_games',      'Create games'),
  ('edit_games',     'Edit game title and participants'),
  ('close_games',    'Close games'),
  ('delete_games',   'Delete games'),
  ('view_games',     'View finished games'),
  ('add_matches',    'Add matches to a game'),
  ('edit_matches',   'Edit matches in a game'),
  ('delete_matches', 'Delete matches from a game'),
  ('view_history',   'View a game''s version history')
on conflict (key) do nothing;

-- Seed matrix (see specs/001-badminton-tracker/data-model.md)
insert into public.role_permissions (role, permission, scope) values
  -- player
  ('player', 'view_games',   'participant'),
  ('player', 'add_matches',  'participant'),
  ('player', 'edit_matches', 'participant'),
  ('player', 'view_history', 'participant'),
  -- admin
  ('admin', 'add_games',      'all'),
  ('admin', 'edit_games',     'own'),
  ('admin', 'close_games',    'own'),
  ('admin', 'view_games',     'own'),
  ('admin', 'view_games',     'participant'),
  ('admin', 'add_matches',    'own'),
  ('admin', 'add_matches',    'participant'),
  ('admin', 'edit_matches',   'own'),
  ('admin', 'edit_matches',   'participant'),
  ('admin', 'delete_matches', 'own'),
  ('admin', 'view_history',   'own'),
  ('admin', 'view_history',   'participant')
on conflict do nothing;

-- super_admin gets every permission with scope 'all'
insert into public.role_permissions (role, permission, scope)
select 'super_admin', key, 'all' from public.permissions
on conflict do nothing;

-- Permission check ----------------------------------------------------------
-- app_can(user, permission, game)
--   game is null  -> only 'all' scope grants count (user management, creating games)
--   game provided -> 'own' needs games.created_by = user; 'participant' needs a game_players row
create or replace function public.app_can(p_user_id uuid, p_permission text, p_game_id uuid default null)
returns boolean
language sql
stable
security definer
set search_path = public, extensions
as $$
  select exists (
    select 1
    from public.users u
    join public.role_permissions rp on rp.role = u.role and rp.permission = p_permission
    where u.id = p_user_id
      and u.active
      and (
        rp.scope = 'all'
        or (rp.scope = 'own' and p_game_id is not null and exists (
              select 1 from public.games g where g.id = p_game_id and g.created_by = u.id))
        or (rp.scope = 'participant' and p_game_id is not null and exists (
              select 1 from public.game_players gp where gp.game_id = p_game_id and gp.user_id = u.id))
      )
  );
$$;

-- Only the super admin bypasses the 4-hour window and closed state.
create or replace function public.app_bypasses_window(p_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, extensions
as $$
  select exists (select 1 from public.users where id = p_user_id and active and role = 'super_admin');
$$;

-- Helpers are internal: callable only by RPC functions (which run as owner), not by API roles.
revoke execute on function public.app_can(uuid, text, uuid) from public, anon, authenticated;
revoke execute on function public.app_bypasses_window(uuid) from public, anon, authenticated;
