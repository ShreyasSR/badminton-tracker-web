-- Read functions: public live games, my games, single game, history.
-- Public output never contains user ids (names and scores only).

create or replace function public.app_public_payload(p jsonb)
returns jsonb
language sql
immutable
set search_path = public, extensions
as $$
  select jsonb_build_object(
    'game', (p->'game') - 'created_by',
    'players', coalesce((select jsonb_agg(e - 'user_id' order by ord)
                         from jsonb_array_elements(p->'players') with ordinality t(e, ord)), '[]'::jsonb),
    'matches', coalesce((
      select jsonb_agg((m - 'team_a' - 'team_b') || jsonb_build_object(
        'team_a', (select coalesce(jsonb_agg(x - 'user_id'), '[]'::jsonb) from jsonb_array_elements(m->'team_a') x),
        'team_b', (select coalesce(jsonb_agg(x - 'user_id'), '[]'::jsonb) from jsonb_array_elements(m->'team_b') x)) order by ord)
      from jsonb_array_elements(p->'matches') with ordinality t(m, ord)), '[]'::jsonb),
    'standings', coalesce((select jsonb_agg(e - 'user_id' order by ord)
                           from jsonb_array_elements(p->'standings') with ordinality t(e, ord)), '[]'::jsonb));
$$;

create or replace function public.get_live_games()
returns jsonb
language sql
stable
security definer
set search_path = public, extensions
as $$
  select coalesce(jsonb_agg(public.app_public_payload(public.app_game_payload(g.id)) order by g.created_at desc), '[]'::jsonb)
  from public.games g
  where g.status = 'open' and g.expires_at > now();
$$;

create or replace function public.my_games(p_token text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare v_me uuid := public.app_user_from_token(p_token);
begin
  return coalesce((
    select jsonb_agg(public.app_game_payload(x.id) order by x.created_at desc)
    from (select g.id, g.created_at from public.games g
          where public.app_can(v_me, 'view_games', g.id)
          order by g.created_at desc limit 100) x), '[]'::jsonb);
end $$;

-- Viewers with view_games get the full payload; everyone else may only see live games (public form).
create or replace function public.get_game(p_game_id uuid, p_token text default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare
  v_me uuid;
  g public.games;
begin
  if p_token is not null then v_me := public.app_user_from_token(p_token); end if;
  select * into g from public.games where id = p_game_id;
  if g.id is null then raise exception 'not_found'; end if;
  if v_me is not null and public.app_can(v_me, 'view_games', p_game_id) then
    return public.app_game_payload(p_game_id);
  end if;
  if g.status = 'open' and g.expires_at > now() then
    return public.app_public_payload(public.app_game_payload(p_game_id));
  end if;
  raise exception 'not_found';
end $$;

create or replace function public.get_game_history(p_token text, p_game_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare v_me uuid := public.app_user_from_token(p_token);
begin
  if not exists (select 1 from public.games where id = p_game_id) then raise exception 'not_found'; end if;
  if not public.app_can(v_me, 'view_history', p_game_id) then raise exception 'forbidden'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('version', h.version, 'action', h.action, 'actor_name', h.actor_name,
                                        'at', h.at, 'changes', h.changes) order by h.version desc)
    from public.game_history h where h.game_id = p_game_id), '[]'::jsonb);
end $$;

create or replace function public.get_game_version(p_token text, p_game_id uuid, p_version int)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare
  v_me uuid := public.app_user_from_token(p_token);
  h public.game_history;
begin
  if not exists (select 1 from public.games where id = p_game_id) then raise exception 'not_found'; end if;
  if not public.app_can(v_me, 'view_history', p_game_id) then raise exception 'forbidden'; end if;
  select * into h from public.game_history where game_id = p_game_id and version = p_version;
  if h.id is null then raise exception 'not_found'; end if;
  return h.snapshot
      || jsonb_build_object('standings', public.app_standings(h.snapshot),
                            'version', h.version, 'action', h.action, 'actor_name', h.actor_name, 'at', h.at);
end $$;

revoke execute on function public.app_public_payload(jsonb) from public, anon, authenticated;
grant execute on function public.get_live_games() to anon, authenticated;
grant execute on function public.my_games(text) to anon, authenticated;
grant execute on function public.get_game(uuid, text) to anon, authenticated;
grant execute on function public.get_game_history(text, uuid) to anon, authenticated;
grant execute on function public.get_game_version(text, uuid, int) to anon, authenticated;
