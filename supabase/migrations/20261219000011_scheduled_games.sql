-- Scheduled games (starts_at), schedule_games permission, username in list_players.

alter table public.games add column if not exists starts_at timestamptz;
update public.games set starts_at = created_at where starts_at is null;
alter table public.games alter column starts_at set not null;
alter table public.games alter column starts_at set default now();

insert into public.permissions (key, description)
values ('schedule_games', 'Create games that start in the future (up to 7 days ahead)')
on conflict (key) do nothing;
insert into public.role_permissions (role, permission, scope)
values ('super_admin', 'schedule_games', 'all') on conflict do nothing;

-- Snapshot now records starts_at (older history rows simply lack it).
create or replace function public.app_game_snapshot(p_game_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = public, extensions
as $$
  select jsonb_build_object(
    'game', jsonb_build_object(
      'id', g.id, 'title', g.title, 'status', g.status, 'version', g.version,
      'created_at', g.created_at, 'starts_at', g.starts_at, 'expires_at', g.expires_at, 'closed_at', g.closed_at,
      'created_by', g.created_by,
      'created_by_name', (select u.display_name from public.users u where u.id = g.created_by)),
    'players', coalesce((select jsonb_agg(jsonb_build_object('user_id', gp.user_id, 'name', gp.display_name)
                                          order by gp.display_name, gp.id)
                         from public.game_players gp where gp.game_id = g.id), '[]'::jsonb),
    'matches', coalesce((select jsonb_agg(public.app_match_json(m.id) order by m.created_at, m.id)
                         from public.matches m where m.game_id = g.id), '[]'::jsonb))
  from public.games g where g.id = p_game_id;
$$;

create or replace function public.app_game_payload(p_game_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare
  s jsonb := public.app_game_snapshot(p_game_id);
  g public.games;
begin
  if s is null then raise exception 'not_found'; end if;
  select * into g from public.games where id = p_game_id;
  s := jsonb_set(s, '{game,is_live}', to_jsonb(g.status = 'open' and g.starts_at <= now() and g.expires_at > now()));
  s := jsonb_set(s, '{game,is_upcoming}', to_jsonb(g.status = 'open' and g.starts_at > now()));
  return s || jsonb_build_object('standings', public.app_standings(s));
end $$;

-- Match writes are rejected before the game starts (super admin bypasses, like the window).
create or replace function public.app_game_for_write(p_user uuid, p_game_id uuid, p_permission text, p_expected int)
returns public.games
language plpgsql
security definer
set search_path = public, extensions
as $$
declare g public.games;
begin
  select * into g from public.games where id = p_game_id for update;
  if g.id is null then raise exception 'not_found'; end if;
  if not public.app_can(p_user, p_permission, p_game_id) then raise exception 'forbidden'; end if;
  if p_expected is null then raise exception 'invalid_input' using detail = 'expected_version'; end if;
  if not public.app_bypasses_window(p_user) then
    if g.status = 'closed' then raise exception 'game_closed'; end if;
    if g.starts_at > now() and p_permission in ('add_matches', 'edit_matches', 'delete_matches') then
      raise exception 'not_started';
    end if;
    if g.expires_at <= now() then raise exception 'window_expired'; end if;
  end if;
  if g.version <> p_expected then raise exception 'version_conflict'; end if;
  return g;
end $$;

drop function if exists public.create_game(text, text, uuid[]);

create or replace function public.create_game(p_token text, p_title text, p_player_ids uuid[], p_starts_at timestamptz default null)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_me uuid := public.app_user_from_token(p_token);
  v_title text := btrim(coalesce(p_title, ''));
  v_ids uuid[];
  v_game uuid;
  v_start timestamptz := now();
begin
  if not public.app_can(v_me, 'add_games') then raise exception 'forbidden'; end if;
  if p_starts_at is not null then
    if not public.app_can(v_me, 'schedule_games') then raise exception 'forbidden'; end if;
    if p_starts_at > now() + interval '7 days' or p_starts_at < now() - interval '5 minutes' then
      raise exception 'invalid_input' using detail = 'starts_at';
    end if;
    v_start := greatest(p_starts_at, now());
  end if;
  if length(v_title) not between 1 and 60 then raise exception 'invalid_input' using detail = 'title'; end if;
  select coalesce(array_agg(distinct x), '{}') into v_ids from unnest(coalesce(p_player_ids, '{}')) x where x is not null;
  if cardinality(v_ids) not between 2 and 30
     or (select count(*) from public.users where id = any(v_ids) and active) <> cardinality(v_ids) then
    raise exception 'invalid_input' using detail = 'players';
  end if;

  insert into public.games (title, created_by, version, starts_at, expires_at)
  values (v_title, v_me, 0, v_start, v_start + interval '4 hours') returning id into v_game;
  insert into public.game_players (game_id, user_id, display_name)
  select v_game, u.id, u.display_name from public.users u where u.id = any(v_ids);

  perform public.app_write_version(v_game, 'game_created', v_me, jsonb_build_object(
    'after', jsonb_build_object('title', v_title, 'starts_at', v_start,
      'players', (select jsonb_agg(display_name order by display_name) from public.game_players where game_id = v_game))));
  return public.app_game_payload(v_game);
end $$;

-- Reopen starts a fresh 4-hour window (from now, or from the start time if that is still ahead).
create or replace function public.reopen_game(p_token text, p_game_id uuid, p_expected_version int)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_me uuid := public.app_user_from_token(p_token);
  g public.games;
begin
  if not public.app_bypasses_window(v_me) then raise exception 'forbidden'; end if;
  g := public.app_game_for_write(v_me, p_game_id, 'edit_games', p_expected_version);
  update public.games set status = 'open', closed_at = null,
         expires_at = greatest(now(), starts_at) + interval '4 hours' where id = p_game_id;
  perform public.app_write_version(p_game_id, 'game_reopened', v_me,
    jsonb_build_object('before', jsonb_build_object('status', g.status, 'expires_at', g.expires_at),
                       'after', jsonb_build_object('status', 'open', 'expires_at', (select expires_at from public.games where id = p_game_id))));
  return public.app_game_payload(p_game_id);
end $$;

create or replace function public.list_players(p_token text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare v_me uuid := public.app_user_from_token(p_token);
begin
  if not public.app_can(v_me, 'add_games') then raise exception 'forbidden'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', u.id, 'display_name', u.display_name, 'username', u.username)
                                    order by lower(u.display_name))
                   from public.users u where u.active), '[]'::jsonb);
end $$;

grant execute on function public.create_game(text, text, uuid[], timestamptz) to anon, authenticated;
