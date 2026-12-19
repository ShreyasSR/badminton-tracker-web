-- Attendance: presence batches per player, admin-only check in/out, fair share vs actual.
-- Not part of game_history / games.version on purpose (see constitution, principle IV scope).

create table if not exists public.game_presence (
  id           bigserial primary key,
  game_id      uuid not null references public.games(id) on delete cascade,
  user_id      uuid references public.users(id) on delete set null,
  display_name text not null,
  start_at     timestamptz not null,
  end_at       timestamptz,
  created_by   uuid references public.users(id) on delete set null,
  updated_by   uuid references public.users(id) on delete set null,
  updated_at   timestamptz not null default now(),
  check (end_at is null or end_at > start_at)
);
create index if not exists game_presence_lookup_idx on public.game_presence (game_id, user_id, start_at);
alter table public.game_presence enable row level security;
revoke all on public.game_presence from anon, authenticated;
revoke all on sequence public.game_presence_id_seq from anon, authenticated;

-- Lock the game and check manage_presence plus the edit window (super admin bypasses the window).
create or replace function public.app_game_for_presence(p_user uuid, p_game_id uuid)
returns public.games
language plpgsql
security definer
set search_path = public, extensions
as $$
declare g public.games;
begin
  select * into g from public.games where id = p_game_id for update;
  if g.id is null then raise exception 'not_found'; end if;
  if not public.app_can(p_user, 'manage_presence', p_game_id) then raise exception 'forbidden'; end if;
  if not public.app_bypasses_window(p_user) then
    if g.status = 'closed' then raise exception 'game_closed'; end if;
    if g.expires_at <= now() then raise exception 'window_expired'; end if;
  end if;
  return g;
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
begin
  select * into g from public.games where id = p_game_id;
  v_end := coalesce(g.closed_at, least(now(), g.expires_at));
  v_elapsed := greatest(0, extract(epoch from (v_end - g.starts_at)));
  select count(*) into v_total from public.matches where game_id = p_game_id and status = 'completed';

  return jsonb_build_object(
    'as_of', now(), 'elapsed_seconds', round(v_elapsed), 'total_matches', v_total,
    'players', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'user_id', x.user_id, 'name', x.name, 'checked_in', x.checked_in,
          'present_seconds', round(x.present), 'played', x.played,
          'fair_share', case when v_elapsed > 0 then round(v_total * x.present / v_elapsed, 2) end,
          'diff', case when v_elapsed > 0 then round(x.played - v_total * x.present / v_elapsed, 2) end,
          'batches', x.batches)
        order by x.name)
      from (
        select gp.user_id, gp.display_name as name,
          exists (select 1 from public.game_presence pr
                  where pr.game_id = gp.game_id and pr.user_id = gp.user_id and pr.end_at is null) as checked_in,
          coalesce((select sum(greatest(0, extract(epoch from
                      (least(coalesce(pr.end_at, v_end), v_end) - greatest(pr.start_at, g.starts_at)))))
                    from public.game_presence pr
                    where pr.game_id = gp.game_id and pr.user_id = gp.user_id), 0) as present,
          (select count(distinct mp.match_id) from public.match_players mp
             join public.matches m on m.id = mp.match_id
           where m.game_id = gp.game_id and m.status = 'completed' and mp.user_id = gp.user_id)::int as played,
          coalesce((select jsonb_agg(jsonb_build_object('start', pr.start_at, 'end', pr.end_at) order by pr.start_at)
                    from public.game_presence pr
                    where pr.game_id = gp.game_id and pr.user_id = gp.user_id), '[]'::jsonb) as batches
        from public.game_players gp where gp.game_id = p_game_id
      ) x), '[]'::jsonb));
end $$;

create or replace function public.get_attendance(p_token text, p_game_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare v_me uuid := public.app_user_from_token(p_token);
begin
  if not exists (select 1 from public.games where id = p_game_id) then raise exception 'not_found'; end if;
  if not public.app_can(v_me, 'manage_presence', p_game_id) then raise exception 'forbidden'; end if;
  return public.app_attendance(p_game_id);
end $$;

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
  select coalesce(array_agg(distinct x), '{}') into v_ids from unnest(coalesce(p_user_ids, '{}')) x where x is not null;
  if cardinality(v_ids) = 0 then raise exception 'invalid_input' using detail = 'players'; end if;
  update public.game_presence
     set end_at = greatest(clock_timestamp(), start_at + interval '1 second'), updated_by = v_me, updated_at = now()
   where game_id = p_game_id and user_id = any(v_ids) and end_at is null;
  return public.app_attendance(p_game_id);
end $$;

-- Replace one player's batches. p_batches = [{"start": ts, "end": ts|null}, ...]
create or replace function public.save_presence(p_token text, p_game_id uuid, p_user_id uuid, p_batches jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_me uuid := public.app_user_from_token(p_token);
  g public.games;
  v_name text;
  b jsonb;
  v_start timestamptz;
  v_end timestamptz;
  v_prev_end timestamptz;
  v_prev_open boolean := false;
  v_rows jsonb := '[]'::jsonb;
  r jsonb;
begin
  g := public.app_game_for_presence(v_me, p_game_id);
  select display_name into v_name from public.game_players where game_id = p_game_id and user_id = p_user_id;
  if v_name is null then raise exception 'invalid_input' using detail = 'players'; end if;
  if p_batches is null or jsonb_typeof(p_batches) <> 'array' or jsonb_array_length(p_batches) > 20 then
    raise exception 'invalid_input' using detail = 'batches';
  end if;

  begin
    for b in select e from jsonb_array_elements(p_batches) e
             order by (e->>'start')::timestamptz loop
      v_start := (b->>'start')::timestamptz;
      v_end := nullif(b->>'end', '')::timestamptz;
      if v_prev_open then raise exception 'invalid_input' using detail = 'batches'; end if;       -- only the last may be open
      if v_end is not null and v_end <= v_start then raise exception 'invalid_input' using detail = 'batches'; end if;
      if v_start > now() + interval '5 minutes' or (v_end is not null and v_end > now() + interval '5 minutes') then
        raise exception 'invalid_input' using detail = 'batches';
      end if;
      if v_prev_end is not null and v_start < v_prev_end then raise exception 'invalid_input' using detail = 'batches'; end if;  -- overlap
      v_prev_end := v_end;
      v_prev_open := v_end is null;
      v_rows := v_rows || jsonb_build_array(jsonb_build_object('s', v_start, 'e', v_end));
    end loop;
  exception when invalid_text_representation or datetime_field_overflow or invalid_datetime_format then
    raise exception 'invalid_input' using detail = 'batches';
  end;

  delete from public.game_presence where game_id = p_game_id and user_id = p_user_id;
  for r in select e from jsonb_array_elements(v_rows) e loop
    insert into public.game_presence (game_id, user_id, display_name, start_at, end_at, created_by, updated_by)
    values (p_game_id, p_user_id, v_name, (r->>'s')::timestamptz, nullif(r->>'e', '')::timestamptz, v_me, v_me);
  end loop;
  return public.app_attendance(p_game_id);
end $$;

revoke execute on function public.app_game_for_presence(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.app_attendance(uuid) from public, anon, authenticated;
grant execute on function public.get_attendance(text, uuid) to anon, authenticated;
grant execute on function public.check_in(text, uuid, uuid[]) to anon, authenticated;
grant execute on function public.check_out(text, uuid, uuid[]) to anon, authenticated;
grant execute on function public.save_presence(text, uuid, uuid, jsonb) to anon, authenticated;
