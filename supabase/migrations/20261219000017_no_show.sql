-- No-show marks, presence flags and game admins in every game payload.

alter table public.game_players add column if not exists no_show boolean not null default false;
alter table public.game_players add column if not exists no_show_by uuid references public.users(id) on delete set null;
alter table public.game_players add column if not exists no_show_at timestamptz;

-- Payload: players get here / no_show, game gets admins. Computed on read, never stored in history snapshots.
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
  v_ended := g.status = 'closed' or g.expires_at <= now();

  s := jsonb_set(s, '{game,is_live}', to_jsonb(g.status = 'open' and g.starts_at <= now() and g.expires_at > now()));
  s := jsonb_set(s, '{game,is_upcoming}', to_jsonb(g.status = 'open' and g.starts_at > now()));

  select coalesce(jsonb_agg(a order by ord), '[]'::jsonb) into v_admins from (
    select jsonb_build_object('user_id', u.id, 'name', u.display_name, 'owner', true) as a, 0 as ord
      from public.users u where u.id = g.created_by
    union all
    select jsonb_build_object('user_id', u.id, 'name', u.display_name, 'owner', false), 1
      from public.users u where u.role = 'super_admin' and u.active and u.id is distinct from g.created_by
  ) x;
  s := jsonb_set(s, '{game,admins}', v_admins);

  select coalesce(jsonb_agg(
    jsonb_build_object('user_id', gp.user_id, 'name', gp.display_name,
      'here', exists (select 1 from public.game_presence pr
                      where pr.game_id = gp.game_id and pr.user_id = gp.user_id and pr.end_at is null),
      'no_show', (gp.no_show or (v_ended and not exists (select 1 from public.game_presence pr
                                  where pr.game_id = gp.game_id and pr.user_id = gp.user_id))))
    order by gp.display_name, gp.id), '[]'::jsonb) into v_players
  from public.game_players gp where gp.game_id = p_game_id;
  s := jsonb_set(s, '{players}', v_players);

  return s || jsonb_build_object('standings', public.app_standings(s));
end $$;

-- Public form: no user ids anywhere (including game.admins).
create or replace function public.app_public_payload(p jsonb)
returns jsonb
language sql
immutable
set search_path = public, extensions
as $$
  select jsonb_build_object(
    'game', jsonb_set((p->'game') - 'created_by', '{admins}',
              coalesce((select jsonb_agg(a - 'user_id') from jsonb_array_elements(p->'game'->'admins') a), '[]'::jsonb)),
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

-- Attendance gains no_show (effective) and no_show_auto.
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
  v_end := coalesce(g.closed_at, least(now(), g.expires_at));
  v_ended := g.status = 'closed' or g.expires_at <= now();
  v_elapsed := greatest(0, extract(epoch from (v_end - g.starts_at)));
  select count(*) into v_total from public.matches where game_id = p_game_id and status = 'completed';

  return jsonb_build_object(
    'as_of', now(), 'elapsed_seconds', round(v_elapsed), 'total_matches', v_total,
    'players', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'user_id', x.user_id, 'name', x.name, 'checked_in', x.checked_in,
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
                  where pr.game_id = gp.game_id and pr.user_id = gp.user_id and pr.end_at is null) as checked_in,
          (select count(*) from public.game_presence pr where pr.game_id = gp.game_id and pr.user_id = gp.user_id) as nbatches,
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

-- check_in clears an explicit no-show.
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
  update public.game_players set no_show = false, no_show_by = null, no_show_at = null
   where game_id = p_game_id and user_id = any(v_ids) and no_show;
  return public.app_attendance(p_game_id);
end $$;

-- Mark / clear an explicit no-show while the game is active.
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

grant execute on function public.mark_no_show(text, uuid, uuid[], boolean) to anon, authenticated;
