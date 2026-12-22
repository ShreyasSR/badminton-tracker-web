-- Past (back-dated) games, behind a permission that can later be granted to admins.

alter table public.games add column if not exists backdated boolean not null default false;

insert into public.permissions (key, description)
values ('backdate_games', 'Create games that already happened (past start and end time)')
on conflict (key) do nothing;
insert into public.role_permissions (role, permission, scope)
values ('super_admin', 'backdate_games', 'all') on conflict do nothing;

insert into public.app_config (key, value) values
  ('backdate_max_days', '365'::jsonb),
  ('backdate_entry_hours', '24'::jsonb)
on conflict (key) do nothing;

create or replace function public.app_config_int(p_key text, p_default int)
returns int
language sql
stable
security definer
set search_path = public, extensions
as $$
  select coalesce((select (value #>> '{}')::int from public.app_config where key = p_key), p_default);
$$;
revoke execute on function public.app_config_int(text, int) from public, anon, authenticated;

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

  perform public.app_write_version(v_game, 'game_created', v_me, jsonb_build_object(
    'after', jsonb_build_object('title', v_title, 'starts_at', v_start, 'ends_at', v_end, 'backdated', v_back,
      'players', (select jsonb_agg(display_name order by display_name) from public.game_players where game_id = v_game))));
  return public.app_game_payload(v_game);
end $$;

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
  s := jsonb_set(s, '{game,backdated}', to_jsonb(g.backdated));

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
      'no_show', (gp.no_show or (v_ended and not g.backdated and not exists (select 1 from public.game_presence pr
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
          'no_show', x.no_show or (v_ended and not g.backdated and x.nbatches = 0),
          'no_show_auto', (not x.no_show) and v_ended and not g.backdated and x.nbatches = 0,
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

-- Past games are not live: keep them out of the public list and out of public get_game.
create or replace function public.get_live_games(p_token text default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare v_me uuid;
begin
  if p_token is not null then v_me := public.app_user_from_token(p_token); end if;
  return coalesce((
    select jsonb_agg(
      case when v_me is not null and public.app_can(v_me, 'view_games', g.id)
           then public.app_game_payload(g.id)
           else public.app_public_payload(public.app_game_payload(g.id)) end
      order by g.created_at desc)
    from public.games g
    where g.status = 'open' and g.expires_at > now() and not g.backdated), '[]'::jsonb);
end $$;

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
  if g.status = 'open' and g.expires_at > now() and not g.backdated then
    return public.app_public_payload(public.app_game_payload(p_game_id));
  end if;
  raise exception 'not_found';
end $$;

-- Auto-close keys off the entry window: 30 minutes after expires_at (= one hour after the end for normal games).
create or replace function public.app_auto_close_games()
returns integer
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  r record;
  n integer := 0;
begin
  for r in select id from public.games
            where status = 'open' and now() >= expires_at + interval '30 minutes'
            for update skip locked loop
    update public.games set status = 'closed', closed_at = expires_at + interval '30 minutes' where id = r.id;
    perform public.app_finalize_presence(r.id);
    perform public.app_write_version(r.id, 'game_closed', null,
      jsonb_build_object('before', jsonb_build_object('status', 'open'),
                         'after', jsonb_build_object('status', 'closed', 'auto', true)));
    n := n + 1;
  end loop;
  return n;
end $$;
