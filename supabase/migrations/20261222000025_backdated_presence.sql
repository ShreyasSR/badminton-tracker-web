-- Back-dated games: everyone is checked in at the start and out at the end.

create or replace function public.create_game(
  p_token text, p_title text, p_player_ids uuid[], p_starts_at timestamptz default null, p_ends_at timestamptz default null)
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
  v_end timestamptz;
  v_expires timestamptz;
  v_back boolean := false;
begin
  if not public.app_can(v_me, 'add_games') then raise exception 'forbidden'; end if;
  if p_starts_at is not null then
    if p_starts_at > now() + interval '5 minutes' then
      if not public.app_can(v_me, 'schedule_games') then raise exception 'forbidden'; end if;
      if p_starts_at > now() + interval '7 days' then raise exception 'invalid_input' using detail = 'starts_at'; end if;
      v_start := p_starts_at;
    elsif p_starts_at < now() - interval '5 minutes' then
      if not public.app_can(v_me, 'backdate_games') then raise exception 'forbidden'; end if;
      if p_starts_at < now() - make_interval(days => public.app_config_int('backdate_max_days', 365)) then
        raise exception 'invalid_input' using detail = 'starts_at';
      end if;
      v_start := p_starts_at;
    else
      v_start := greatest(p_starts_at, now());
    end if;
  end if;
  v_end := coalesce(p_ends_at, v_start + interval '2 hours');
  if v_end < v_start + interval '15 minutes' or v_end > v_start + interval '3 hours 30 minutes' then
    raise exception 'invalid_input' using detail = 'ends_at';
  end if;
  v_back := v_end <= now();
  v_expires := case when v_back then now() + make_interval(hours => public.app_config_int('backdate_entry_hours', 24))
                    else v_end + interval '30 minutes' end;
  if length(v_title) not between 1 and 60 then raise exception 'invalid_input' using detail = 'title'; end if;
  select coalesce(array_agg(distinct x), '{}') into v_ids from unnest(coalesce(p_player_ids, '{}')) x where x is not null;
  if cardinality(v_ids) not between 2 and 30
     or (select count(*) from public.users where id = any(v_ids) and active) <> cardinality(v_ids) then
    raise exception 'invalid_input' using detail = 'players';
  end if;

  insert into public.games (title, created_by, version, starts_at, ends_at, expires_at, backdated)
  values (v_title, v_me, 0, v_start, v_end, v_expires, v_back) returning id into v_game;
  insert into public.game_players (game_id, user_id, display_name)
  select v_game, u.id, u.display_name from public.users u where u.id = any(v_ids);

  if v_back then
    insert into public.game_presence (game_id, user_id, display_name, start_at, end_at, created_by, updated_by)
    select v_game, gp.user_id, gp.display_name, v_start, v_end, v_me, v_me from public.game_players gp where gp.game_id = v_game;
  end if;

  perform public.app_write_version(v_game, 'game_created', v_me, jsonb_build_object(
    'after', jsonb_build_object('title', v_title, 'starts_at', v_start, 'ends_at', v_end, 'backdated', v_back,
      'players', (select jsonb_agg(display_name order by display_name) from public.game_players where game_id = v_game))));
  return public.app_game_payload(v_game);
end $$;

