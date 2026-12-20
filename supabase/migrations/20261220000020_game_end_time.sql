-- Game end time (ends_at), 30-minute entry grace, automatic check-out at the end.
-- expires_at stays the end of the edit window and is now always ends_at + 30 minutes.

alter table public.games add column if not exists ends_at timestamptz;
update public.games set ends_at = expires_at - interval '30 minutes' where ends_at is null;
alter table public.games alter column ends_at set not null;
alter table public.games alter column ends_at set default now() + interval '2 hours';
alter table public.games add constraint games_ends_after_start check (ends_at > starts_at);

-- Data fix: the PlayZone game of 19 Dec 2026 ended at 20:00 IST; every attendance batch ends then.
do $$
declare
  v_end constant timestamptz := timestamptz '2026-12-19 20:00:00+05:30';
  v_game uuid;
begin
  select id into v_game from public.games
   where title = 'PlayZone Sahakarnagar - Saturday 6-8pm' and starts_at = timestamptz '2026-12-19 18:00:00+05:30';
  if v_game is not null then
    update public.games set ends_at = v_end, expires_at = v_end + interval '30 minutes' where id = v_game;
    update public.game_presence set end_at = v_end, updated_at = now() where game_id = v_game and start_at < v_end;
  end if;
end $$;

-- Any other game that has already ended: close its open batches at the end.
update public.game_presence pr
   set end_at = greatest(least(coalesce(g.closed_at, g.ends_at), g.ends_at), pr.start_at + interval '1 second'), updated_at = now()
  from public.games g
 where pr.game_id = g.id and pr.end_at is null and (g.status = 'closed' or now() >= g.ends_at);

-- Write the end time on open batches when a game is closed or reopened.
create or replace function public.app_finalize_presence(p_game_id uuid)
returns void
language sql
security definer
set search_path = public, extensions
as $$
  update public.game_presence pr
     set end_at = greatest(least(clock_timestamp(), g.ends_at), pr.start_at + interval '1 second'), updated_at = now()
    from public.games g
   where g.id = pr.game_id and pr.game_id = p_game_id and pr.end_at is null;
$$;
revoke execute on function public.app_finalize_presence(uuid) from public, anon, authenticated;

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
      'created_at', g.created_at, 'starts_at', g.starts_at, 'ends_at', g.ends_at, 'expires_at', g.expires_at,
      'closed_at', g.closed_at, 'created_by', g.created_by,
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
  v_ended boolean;
  v_admins jsonb;
  v_players jsonb;
begin
  if s is null then raise exception 'not_found'; end if;
  select * into g from public.games where id = p_game_id;
  v_ended := g.status = 'closed' or now() >= g.ends_at;

  s := jsonb_set(s, '{game,is_live}', to_jsonb(g.status = 'open' and g.starts_at <= now() and g.expires_at > now()));
  s := jsonb_set(s, '{game,is_upcoming}', to_jsonb(g.status = 'open' and g.starts_at > now()));
  s := jsonb_set(s, '{game,in_grace}', to_jsonb(g.status = 'open' and now() >= g.ends_at and now() < g.expires_at));

  select coalesce(jsonb_agg(jsonb_build_object('user_id', x.id, 'name', x.display_name, 'owner', x.ord = 0) order by x.ord, lower(x.display_name)), '[]'::jsonb)
    into v_admins
  from (
    select u.id, u.display_name, 0 as ord from public.users u where u.id = g.created_by
    union
    select u.id, u.display_name, 1 from public.users u
      join public.game_players gp on gp.user_id = u.id and gp.game_id = p_game_id
     where u.active and u.role in ('admin', 'super_admin') and u.id is distinct from g.created_by
    union
    select u.id, u.display_name, 2 from public.users u
     where u.active and u.role = 'super_admin' and u.id is distinct from g.created_by
       and not exists (select 1 from public.game_players gp where gp.game_id = p_game_id and gp.user_id = u.id)
  ) x;
  s := jsonb_set(s, '{game,admins}', v_admins);

  select coalesce(jsonb_agg(
    jsonb_build_object('user_id', gp.user_id, 'name', gp.display_name,
      'here', (not v_ended) and exists (select 1 from public.game_presence pr
                      where pr.game_id = gp.game_id and pr.user_id = gp.user_id and pr.end_at is null),
      'attended', exists (select 1 from public.game_presence pr
                      where pr.game_id = gp.game_id and pr.user_id = gp.user_id),
      'no_show', (gp.no_show or (v_ended and not exists (select 1 from public.game_presence pr
                                  where pr.game_id = gp.game_id and pr.user_id = gp.user_id))))
    order by gp.display_name, gp.id), '[]'::jsonb) into v_players
  from public.game_players gp where gp.game_id = p_game_id;
  s := jsonb_set(s, '{players}', v_players);

  return s || jsonb_build_object('standings', public.app_standings(s));
end $$;

create or replace function public.app_attendance(p_game_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare
  g public.games;
  v_end timestamptz;
  v_elapsed numeric;
  v_total int;
  v_ended boolean;
begin
  select * into g from public.games where id = p_game_id;
  v_ended := g.status = 'closed' or now() >= g.ends_at;
  v_end := least(now(), g.ends_at, coalesce(g.closed_at, g.ends_at));
  v_elapsed := greatest(0, extract(epoch from (v_end - g.starts_at)));
  select count(*) into v_total from public.matches where game_id = p_game_id and status = 'completed';

  return jsonb_build_object(
    'as_of', now(), 'elapsed_seconds', round(v_elapsed), 'total_matches', v_total, 'ended', v_ended,
    'players', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'user_id', x.user_id, 'name', x.name,
          'checked_in', (not v_ended) and x.open_batch,
          'attended', x.nbatches > 0,
          'no_show', x.no_show or (v_ended and x.nbatches = 0),
          'no_show_auto', (not x.no_show) and v_ended and x.nbatches = 0,
          'present_seconds', round(x.present), 'played', x.played,
          'fair_share', case when v_elapsed > 0 then round(v_total * x.present / v_elapsed, 2) end,
          'diff', case when v_elapsed > 0 then round(x.played - v_total * x.present / v_elapsed, 2) end,
          'batches', x.batches)
        order by x.name)
      from (
        select gp.user_id, gp.display_name as name, gp.no_show,
          exists (select 1 from public.game_presence pr
                  where pr.game_id = gp.game_id and pr.user_id = gp.user_id and pr.end_at is null) as open_batch,
          (select count(*) from public.game_presence pr where pr.game_id = gp.game_id and pr.user_id = gp.user_id) as nbatches,
          coalesce((select sum(greatest(0, extract(epoch from
                      (least(coalesce(pr.end_at, v_end), v_end) - greatest(pr.start_at, g.starts_at)))))
                    from public.game_presence pr
                    where pr.game_id = gp.game_id and pr.user_id = gp.user_id), 0) as present,
          (select count(distinct mp.match_id) from public.match_players mp
             join public.matches m on m.id = mp.match_id
           where m.game_id = gp.game_id and m.status = 'completed' and mp.user_id = gp.user_id)::int as played,
          coalesce((select jsonb_agg(jsonb_build_object('start', pr.start_at,
                                                         'end', coalesce(pr.end_at, case when v_ended then v_end end))
                                     order by pr.start_at)
                    from public.game_presence pr
                    where pr.game_id = gp.game_id and pr.user_id = gp.user_id), '[]'::jsonb) as batches
        from public.game_players gp where gp.game_id = p_game_id
      ) x), '[]'::jsonb));
end $$;

-- Attendance actions are only possible until the game ends.
create or replace function public.check_in(p_token text, p_game_id uuid, p_user_ids uuid[])
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_me uuid := public.app_user_from_token(p_token);
  g public.games;
  v_ids uuid[];
begin
  g := public.app_game_for_presence(v_me, p_game_id);
  if g.status = 'closed' or now() >= g.ends_at then raise exception 'game_ended'; end if;
  if g.starts_at > now() and not public.app_bypasses_window(v_me) then raise exception 'not_started'; end if;
  select coalesce(array_agg(distinct x), '{}') into v_ids from unnest(coalesce(p_user_ids, '{}')) x where x is not null;
  if cardinality(v_ids) = 0
     or (select count(*) from public.game_players where game_id = p_game_id and user_id = any(v_ids)) <> cardinality(v_ids) then
    raise exception 'invalid_input' using detail = 'players';
  end if;

  insert into public.game_presence (game_id, user_id, display_name, start_at, created_by, updated_by)
  select p_game_id, gp.user_id, gp.display_name, clock_timestamp(), v_me, v_me
  from public.game_players gp
  where gp.game_id = p_game_id and gp.user_id = any(v_ids)
    and not exists (select 1 from public.game_presence pr
                    where pr.game_id = p_game_id and pr.user_id = gp.user_id and pr.end_at is null);
  update public.game_players set no_show = false, no_show_by = null, no_show_at = null
   where game_id = p_game_id and user_id = any(v_ids) and no_show;
  return public.app_attendance(p_game_id);
end $$;

create or replace function public.check_out(p_token text, p_game_id uuid, p_user_ids uuid[])
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_me uuid := public.app_user_from_token(p_token);
  g public.games;
  v_ids uuid[];
begin
  g := public.app_game_for_presence(v_me, p_game_id);
  if g.status = 'closed' or now() >= g.ends_at then raise exception 'game_ended'; end if;
  select coalesce(array_agg(distinct x), '{}') into v_ids from unnest(coalesce(p_user_ids, '{}')) x where x is not null;
  if cardinality(v_ids) = 0 then raise exception 'invalid_input' using detail = 'players'; end if;
  update public.game_presence
     set end_at = greatest(clock_timestamp(), start_at + interval '1 second'), updated_by = v_me, updated_at = now()
   where game_id = p_game_id and user_id = any(v_ids) and end_at is null;
  return public.app_attendance(p_game_id);
end $$;

create or replace function public.mark_no_show(p_token text, p_game_id uuid, p_user_ids uuid[], p_value boolean default true)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_me uuid := public.app_user_from_token(p_token);
  g public.games;
  v_ids uuid[];
begin
  g := public.app_game_for_presence(v_me, p_game_id);
  if g.status = 'closed' or now() >= g.ends_at then raise exception 'game_ended'; end if;
  if g.starts_at > now() and not public.app_bypasses_window(v_me) then raise exception 'not_started'; end if;
  select coalesce(array_agg(distinct x), '{}') into v_ids from unnest(coalesce(p_user_ids, '{}')) x where x is not null;
  if cardinality(v_ids) = 0
     or (select count(*) from public.game_players where game_id = p_game_id and user_id = any(v_ids)) <> cardinality(v_ids) then
    raise exception 'invalid_input' using detail = 'players';
  end if;
  if coalesce(p_value, true) then
    if exists (select 1 from public.game_presence where game_id = p_game_id and user_id = any(v_ids)) then
      raise exception 'invalid_input' using detail = 'has_presence';
    end if;
    update public.game_players set no_show = true, no_show_by = v_me, no_show_at = now()
     where game_id = p_game_id and user_id = any(v_ids);
  else
    update public.game_players set no_show = false, no_show_by = null, no_show_at = null
     where game_id = p_game_id and user_id = any(v_ids);
  end if;
  return public.app_attendance(p_game_id);
end $$;

-- Create a game with an end time.
drop function if exists public.create_game(text, text, uuid[], timestamptz);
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
begin
  if not public.app_can(v_me, 'add_games') then raise exception 'forbidden'; end if;
  if p_starts_at is not null then
    if not public.app_can(v_me, 'schedule_games') then raise exception 'forbidden'; end if;
    if p_starts_at > now() + interval '7 days' or p_starts_at < now() - interval '5 minutes' then
      raise exception 'invalid_input' using detail = 'starts_at';
    end if;
    v_start := greatest(p_starts_at, now());
  end if;
  v_end := coalesce(p_ends_at, v_start + interval '2 hours');
  if v_end < v_start + interval '15 minutes' or v_end > v_start + interval '3 hours 30 minutes' then
    raise exception 'invalid_input' using detail = 'ends_at';
  end if;
  if length(v_title) not between 1 and 60 then raise exception 'invalid_input' using detail = 'title'; end if;
  select coalesce(array_agg(distinct x), '{}') into v_ids from unnest(coalesce(p_player_ids, '{}')) x where x is not null;
  if cardinality(v_ids) not between 2 and 30
     or (select count(*) from public.users where id = any(v_ids) and active) <> cardinality(v_ids) then
    raise exception 'invalid_input' using detail = 'players';
  end if;

  insert into public.games (title, created_by, version, starts_at, ends_at, expires_at)
  values (v_title, v_me, 0, v_start, v_end, v_end + interval '30 minutes') returning id into v_game;
  insert into public.game_players (game_id, user_id, display_name)
  select v_game, u.id, u.display_name from public.users u where u.id = any(v_ids);

  perform public.app_write_version(v_game, 'game_created', v_me, jsonb_build_object(
    'after', jsonb_build_object('title', v_title, 'starts_at', v_start, 'ends_at', v_end,
      'players', (select jsonb_agg(display_name order by display_name) from public.game_players where game_id = v_game))));
  return public.app_game_payload(v_game);
end $$;

-- Title and/or end time.
drop function if exists public.update_game(text, uuid, text, int);
create or replace function public.update_game(p_token text, p_game_id uuid, p_title text, p_expected_version int, p_ends_at timestamptz default null)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_me uuid := public.app_user_from_token(p_token);
  v_title text := btrim(coalesce(p_title, ''));
  g public.games;
  v_before jsonb := '{}'::jsonb;
  v_after jsonb := '{}'::jsonb;
begin
  g := public.app_game_for_write(v_me, p_game_id, 'edit_games', p_expected_version);
  if length(v_title) not between 1 and 60 then raise exception 'invalid_input' using detail = 'title'; end if;

  if v_title <> g.title then
    v_before := v_before || jsonb_build_object('title', g.title);
    v_after := v_after || jsonb_build_object('title', v_title);
  end if;

  if p_ends_at is not null and p_ends_at <> g.ends_at then
    if p_ends_at < g.starts_at + interval '15 minutes' or p_ends_at > g.starts_at + interval '3 hours 30 minutes' then
      raise exception 'invalid_input' using detail = 'ends_at';
    end if;
    if not public.app_bypasses_window(v_me) then
      if now() >= g.ends_at then raise exception 'game_ended'; end if;
      if p_ends_at <= now() then raise exception 'invalid_input' using detail = 'ends_at'; end if;
    end if;
    v_before := v_before || jsonb_build_object('ends_at', g.ends_at);
    v_after := v_after || jsonb_build_object('ends_at', p_ends_at);
    update public.games set ends_at = p_ends_at, expires_at = p_ends_at + interval '30 minutes' where id = p_game_id;
  end if;

  if v_after <> '{}'::jsonb then
    update public.games set title = v_title where id = p_game_id;
    perform public.app_write_version(p_game_id, 'game_updated', v_me,
      jsonb_build_object('before', v_before, 'after', v_after));
  end if;
  return public.app_game_payload(p_game_id);
end $$;

-- Closing writes the end time on open batches.
create or replace function public.close_game(p_token text, p_game_id uuid, p_expected_version int)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_me uuid := public.app_user_from_token(p_token);
  g public.games;
begin
  g := public.app_game_for_write(v_me, p_game_id, 'close_games', p_expected_version);
  if g.status = 'closed' then raise exception 'game_closed'; end if;
  update public.games set status = 'closed', closed_at = now() where id = p_game_id;
  perform public.app_finalize_presence(p_game_id);
  perform public.app_write_version(p_game_id, 'game_closed', v_me,
    jsonb_build_object('before', jsonb_build_object('status', 'open'), 'after', jsonb_build_object('status', 'closed')));
  return public.app_game_payload(p_game_id);
end $$;

-- Reopen: finish the old attendance first, then give the game a new 2 h run plus the 30 min grace.
create or replace function public.reopen_game(p_token text, p_game_id uuid, p_expected_version int)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_me uuid := public.app_user_from_token(p_token);
  g public.games;
  v_new_end timestamptz;
begin
  if not public.app_bypasses_window(v_me) then raise exception 'forbidden'; end if;
  g := public.app_game_for_write(v_me, p_game_id, 'edit_games', p_expected_version);
  perform public.app_finalize_presence(p_game_id);
  v_new_end := greatest(now(), g.starts_at) + interval '2 hours';
  update public.games set status = 'open', closed_at = null, ends_at = v_new_end, expires_at = v_new_end + interval '30 minutes'
   where id = p_game_id;
  perform public.app_write_version(p_game_id, 'game_reopened', v_me,
    jsonb_build_object('before', jsonb_build_object('status', g.status, 'ends_at', g.ends_at),
                       'after', jsonb_build_object('status', 'open', 'ends_at', v_new_end)));
  return public.app_game_payload(p_game_id);
end $$;

grant execute on function public.create_game(text, text, uuid[], timestamptz, timestamptz) to anon, authenticated;
grant execute on function public.update_game(text, uuid, text, int, timestamptz) to anon, authenticated;
