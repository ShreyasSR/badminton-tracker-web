-- Court types, courts per venue, venue location, venue manager; stats split 2v1 / 1v2.

alter table public.venues add column if not exists location text check (location is null or length(location) <= 500);

create table if not exists public.court_types (
  id   smallserial primary key,
  name text not null check (length(name) between 1 and 30)
);
create unique index if not exists court_types_name_idx on public.court_types (lower(name));
insert into public.court_types (name) values ('Wooden'), ('Synthetic') on conflict (lower(name)) do nothing;

create table if not exists public.courts (
  id            uuid primary key default gen_random_uuid(),
  venue_id      uuid not null references public.venues(id) on delete cascade,
  name          text not null check (length(name) between 1 and 30),
  court_type_id smallint references public.court_types(id) on delete set null,
  created_by    uuid references public.users(id) on delete set null,
  created_at    timestamptz not null default now()
);
create unique index if not exists courts_venue_name_idx on public.courts (venue_id, lower(name));

alter table public.court_types enable row level security;
alter table public.courts enable row level security;
revoke all on public.court_types, public.courts from anon, authenticated;
revoke all on sequence public.court_types_id_seq from anon, authenticated;

alter table public.sessions add column if not exists court_id uuid references public.courts(id) on delete set null;
create index if not exists sessions_court_idx on public.sessions (court_id);

insert into public.permissions (key, description) values ('manage_venues', 'Add and edit venues and courts') on conflict (key) do nothing;
insert into public.role_permissions (role, permission, scope) values ('admin', 'manage_venues', 'all'), ('super_admin', 'manage_venues', 'all') on conflict do nothing;

create or replace function public.app_clean_name(p text)
returns text language sql immutable
as $$ select btrim(regexp_replace(coalesce(p, ''), '\s+', ' ', 'g')) $$;

create or replace function public.app_court_name(p_id uuid)
returns text language sql stable security definer set search_path = public, extensions
as $$ select name from public.courts where id = p_id $$;

-- The court of this venue with this name (ignoring case), created if new; null for a blank name.
create or replace function public.app_court_id(p_venue uuid, p_name text, p_user uuid)
returns uuid language plpgsql security definer set search_path = public, extensions
as $$
declare
  v_name text := public.app_clean_name(p_name);
  v_id uuid;
begin
  if v_name = '' then return null; end if;
  if p_venue is null or length(v_name) > 30 then raise exception 'invalid_input' using detail = 'court'; end if;
  insert into public.courts (venue_id, name, created_by) values (p_venue, v_name, p_user) on conflict (venue_id, lower(name)) do nothing;
  select id into v_id from public.courts where venue_id = p_venue and lower(name) = lower(v_name);
  return v_id;
end $$;

-- A link (http or https only) or "latitude,longitude"; blank means none.
create or replace function public.app_location(p text)
returns text language plpgsql immutable
as $$
declare v text := btrim(coalesce(p, ''));
begin
  if v = '' then return null; end if;
  if length(v) <= 500 and v ~* '^https?://[^[:space:]<>"'']+$' then return v; end if;
  if v ~ '^-?[0-9]{1,2}(\.[0-9]+)?[[:space:]]*,[[:space:]]*-?[0-9]{1,3}(\.[0-9]+)?$'
     and abs(split_part(v, ',', 1)::numeric) <= 90 and abs(split_part(v, ',', 2)::numeric) <= 180 then
    return regexp_replace(v, '[[:space:]]', '', 'g');
  end if;
  raise exception 'invalid_input' using detail = 'location';
end $$;

revoke execute on function public.app_clean_name(text), public.app_court_name(uuid), public.app_court_id(uuid, text, uuid), public.app_location(text) from public, anon, authenticated;

create or replace function public.list_venues(p_token text)
returns jsonb language plpgsql stable security definer set search_path = public, extensions
as $$
declare v_me uuid := public.app_user_from_token(p_token);
begin
  if not (public.app_can(v_me, 'manage_venues') or public.app_can(v_me, 'add_sessions')) then raise exception 'forbidden'; end if;
  return jsonb_build_object(
    'court_types', coalesce((select jsonb_agg(name order by id) from public.court_types), '[]'::jsonb),
    'venues', coalesce((select jsonb_agg(jsonb_build_object('id', v.id, 'name', v.name, 'location', v.location,
        'courts', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'type', t.name) order by lower(c.name))
                              from public.courts c left join public.court_types t on t.id = c.court_type_id where c.venue_id = v.id), '[]'::jsonb))
        order by lower(v.name)) from public.venues v), '[]'::jsonb));
end $$;

create or replace function public.save_venue(p_token text, p_id uuid, p_name text, p_location text default null)
returns jsonb language plpgsql security definer set search_path = public, extensions
as $$
declare
  v_me uuid := public.app_user_from_token(p_token);
  v_name text := public.app_clean_name(p_name);
  v_loc text := public.app_location(p_location);
begin
  if not public.app_can(v_me, 'manage_venues') then raise exception 'forbidden'; end if;
  if length(v_name) not between 1 and 40 then raise exception 'invalid_input' using detail = 'venue'; end if;
  if exists (select 1 from public.venues where lower(name) = lower(v_name) and id is distinct from p_id) then
    raise exception 'invalid_input' using detail = 'venue_taken';
  end if;
  if p_id is null then
    insert into public.venues (name, location, created_by) values (v_name, v_loc, v_me);
  else
    update public.venues set name = v_name, location = v_loc where id = p_id;
    if not found then raise exception 'not_found'; end if;
  end if;
  return public.list_venues(p_token);
end $$;

create or replace function public.save_court(p_token text, p_id uuid, p_venue_id uuid, p_name text, p_type text default null)
returns jsonb language plpgsql security definer set search_path = public, extensions
as $$
declare
  v_me uuid := public.app_user_from_token(p_token);
  v_name text := public.app_clean_name(p_name);
  v_type smallint;
  v_venue uuid := p_venue_id;
begin
  if not public.app_can(v_me, 'manage_venues') then raise exception 'forbidden'; end if;
  if p_id is not null then select venue_id into v_venue from public.courts where id = p_id; end if;
  if v_venue is null or not exists (select 1 from public.venues where id = v_venue) then raise exception 'not_found'; end if;
  if length(v_name) not between 1 and 30 then raise exception 'invalid_input' using detail = 'court'; end if;
  if coalesce(btrim(p_type), '') <> '' then
    select id into v_type from public.court_types where lower(name) = lower(btrim(p_type));
    if v_type is null then raise exception 'invalid_input' using detail = 'court_type'; end if;
  end if;
  if exists (select 1 from public.courts where venue_id = v_venue and lower(name) = lower(v_name) and id is distinct from p_id) then
    raise exception 'invalid_input' using detail = 'court_taken';
  end if;
  if p_id is null then
    insert into public.courts (venue_id, name, court_type_id, created_by) values (v_venue, v_name, v_type, v_me);
  else
    update public.courts set name = v_name, court_type_id = v_type where id = p_id;
  end if;
  return public.list_venues(p_token);
end $$;

create or replace function public.delete_court(p_token text, p_id uuid)
returns jsonb language plpgsql security definer set search_path = public, extensions
as $$
declare v_me uuid := public.app_user_from_token(p_token);
begin
  if not public.app_can(v_me, 'manage_venues') then raise exception 'forbidden'; end if;
  delete from public.courts where id = p_id;
  if not found then raise exception 'not_found'; end if;
  return public.list_venues(p_token);
end $$;

grant execute on function public.list_venues(text), public.save_venue(text, uuid, text, text),
  public.save_court(text, uuid, uuid, text, text), public.delete_court(text, uuid) to anon, authenticated;

drop function public.create_session(text, text, uuid[], timestamptz, timestamptz, text);
drop function public.update_session(text, uuid, text, integer, timestamptz, text);

CREATE OR REPLACE FUNCTION public.app_session_snapshot(p_session_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
  select jsonb_build_object(
    'session', jsonb_build_object(
      'id', g.id, 'title', g.title, 'venue', (select v.name from public.venues v where v.id = g.venue_id),
      'venue_location', (select v.location from public.venues v where v.id = g.venue_id),
      'court', (select c.name from public.courts c where c.id = g.court_id),
      'court_type', (select t.name from public.courts c join public.court_types t on t.id = c.court_type_id where c.id = g.court_id), 'status', g.status, 'version', g.version,
      'created_at', g.created_at, 'starts_at', g.starts_at, 'ends_at', g.ends_at, 'expires_at', g.expires_at,
      'closed_at', g.closed_at, 'created_by', g.created_by,
      'created_by_name', (select u.display_name from public.users u where u.id = g.created_by)),
    'players', coalesce((select jsonb_agg(jsonb_build_object('user_id', gp.user_id, 'name', gp.display_name)
                                          order by gp.display_name, gp.id)
                         from public.session_players gp where gp.session_id = g.id), '[]'::jsonb),
    'matches', coalesce((select jsonb_agg(public.app_match_json(m.id) order by m.created_at, m.id)
                         from public.matches m where m.session_id = g.id), '[]'::jsonb))
  from public.sessions g where g.id = p_session_id;
$function$;

CREATE OR REPLACE FUNCTION public.create_session(p_token text, p_title text, p_player_ids uuid[], p_starts_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_ends_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_venue text DEFAULT NULL::text, p_court text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_me uuid := public.app_user_from_token(p_token);
  v_title text := btrim(coalesce(p_title, ''));
  v_ids uuid[];
  v_session uuid;
  v_venue uuid;
  v_court uuid;
  v_start timestamptz := now();
  v_end timestamptz;
  v_expires timestamptz;
  v_back boolean := false;
begin
  if not public.app_can(v_me, 'add_sessions') then raise exception 'forbidden'; end if;
  if p_starts_at is not null then
    if p_starts_at > now() + interval '5 minutes' then
      if not public.app_can(v_me, 'schedule_sessions') then raise exception 'forbidden'; end if;
      if p_starts_at > now() + interval '7 days' then raise exception 'invalid_input' using detail = 'starts_at'; end if;
      v_start := p_starts_at;
    elsif p_starts_at < now() - interval '5 minutes' then
      if not public.app_can(v_me, 'backdate_sessions') then raise exception 'forbidden'; end if;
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
  if length(v_title) > 60 then raise exception 'invalid_input' using detail = 'title'; end if;
  select coalesce(array_agg(distinct x), '{}') into v_ids from unnest(coalesce(p_player_ids, '{}')) x where x is not null;
  if cardinality(v_ids) not between 2 and 30
     or (select count(*) from public.users where id = any(v_ids) and active) <> cardinality(v_ids) then
    raise exception 'invalid_input' using detail = 'players';
  end if;

  v_venue := public.app_venue_id(p_venue, v_me);
  v_court := public.app_court_id(v_venue, p_court, v_me);

  insert into public.sessions (title, venue_id, court_id, created_by, version, starts_at, ends_at, expires_at, backdated)
  values (v_title, v_venue, v_court, v_me, 0, v_start, v_end, v_expires, v_back) returning id into v_session;
  insert into public.session_players (session_id, user_id, display_name)
  select v_session, u.id, u.display_name from public.users u where u.id = any(v_ids);

  if v_back then
    insert into public.session_presence (session_id, user_id, display_name, start_at, end_at, created_by, updated_by)
    select v_session, gp.user_id, gp.display_name, v_start, v_end, v_me, v_me from public.session_players gp where gp.session_id = v_session;
  end if;

  perform public.app_write_version(v_session, 'session_created', v_me, jsonb_build_object(
    'after', jsonb_build_object('title', v_title, 'venue', public.app_venue_name(v_venue), 'court', public.app_court_name(v_court), 'starts_at', v_start, 'ends_at', v_end, 'backdated', v_back,
      'players', (select jsonb_agg(display_name order by display_name) from public.session_players where session_id = v_session))));
  return public.app_session_payload(v_session);
end $function$;

CREATE OR REPLACE FUNCTION public.update_session(p_token text, p_session_id uuid, p_title text, p_expected_version integer, p_ends_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_venue text DEFAULT NULL::text, p_court text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_me uuid := public.app_user_from_token(p_token);
  v_title text := btrim(coalesce(p_title, ''));
  g public.sessions;
  v_before jsonb := '{}'::jsonb;
  v_after jsonb := '{}'::jsonb;
  v_venue uuid;
  v_court uuid;
  v_new_court uuid;
begin
  g := public.app_session_for_write(v_me, p_session_id, 'edit_sessions', p_expected_version);
  if length(v_title) > 60 then raise exception 'invalid_input' using detail = 'title'; end if;

  if v_title <> g.title then
    v_before := v_before || jsonb_build_object('title', g.title);
    v_after := v_after || jsonb_build_object('title', v_title);
  end if;

  -- p_venue: null keeps the venue, '' removes it
  if p_venue is not null then
    v_venue := public.app_venue_id(p_venue, v_me);
    if v_venue is distinct from g.venue_id then
      v_before := v_before || jsonb_build_object('venue', public.app_venue_name(g.venue_id));
      v_after := v_after || jsonb_build_object('venue', public.app_venue_name(v_venue));
      update public.sessions set venue_id = v_venue where id = p_session_id;
    end if;
  end if;

  -- p_court: null keeps the court, '' removes it. A court never outlives a change of venue.
  select court_id, venue_id into v_court, v_venue from public.sessions where id = p_session_id;
  if p_court is not null then
    v_new_court := public.app_court_id(v_venue, p_court, v_me);
  elsif v_court is not null and exists (select 1 from public.courts c where c.id = v_court and c.venue_id = v_venue) then
    v_new_court := v_court;
  end if;
  if v_new_court is distinct from g.court_id then
    v_before := v_before || jsonb_build_object('court', public.app_court_name(g.court_id));
    v_after := v_after || jsonb_build_object('court', public.app_court_name(v_new_court));
    update public.sessions set court_id = v_new_court where id = p_session_id;
  end if;

  if p_ends_at is not null and p_ends_at <> g.ends_at then
    if p_ends_at < g.starts_at + interval '15 minutes' or p_ends_at > g.starts_at + interval '3 hours 30 minutes' then
      raise exception 'invalid_input' using detail = 'ends_at';
    end if;
    if not public.app_bypasses_window(v_me) then
      if now() >= g.ends_at then raise exception 'session_ended'; end if;
      if p_ends_at <= now() then raise exception 'invalid_input' using detail = 'ends_at'; end if;
    end if;
    v_before := v_before || jsonb_build_object('ends_at', g.ends_at);
    v_after := v_after || jsonb_build_object('ends_at', p_ends_at);
    update public.sessions set ends_at = p_ends_at, expires_at = p_ends_at + interval '30 minutes' where id = p_session_id;
  end if;

  if v_after <> '{}'::jsonb then
    update public.sessions set title = v_title where id = p_session_id;
    perform public.app_write_version(p_session_id, 'session_updated', v_me,
      jsonb_build_object('before', v_before, 'after', v_after));
  end if;
  return public.app_session_payload(p_session_id);
end $function$;

CREATE OR REPLACE FUNCTION public.recent_players(p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_me uuid := public.app_user_from_token(p_token);
begin
  if not public.app_can(v_me, 'add_sessions') then raise exception 'forbidden'; end if;
  return (
    with mine as (
      select s.id, row_number() over (order by s.starts_at desc, s.id) as n
      from public.sessions s
      where s.created_by = v_me or exists (select 1 from public.session_players p where p.session_id = s.id and p.user_id = v_me)
      order by s.starts_at desc, s.id limit 10
    ),
    seen as (
      select u.id, u.username, u.display_name, min(mine.n) as n, count(*) as times
      from mine join public.session_players p on p.session_id = mine.id
      join public.users u on u.id = p.user_id and u.active
      group by u.id
    )
    select jsonb_build_object(
      'venues', coalesce((select jsonb_agg(name) from (
                   select v.name from public.venues v left join public.sessions s on s.venue_id = v.id
                   group by v.id order by max(case when s.created_by = v_me then s.starts_at end) desc nulls last, max(s.starts_at) desc nulls last, lower(v.name)
                   limit 20) z), '[]'::jsonb),
      'last_venue', (select v.name from public.sessions s join public.venues v on v.id = s.venue_id
                      where s.id = (select id from mine where n = 1)),
      'courts', coalesce((select jsonb_object_agg(v.name, c.names) from public.venues v
                   join lateral (select jsonb_agg(name order by lower(name)) as names from public.courts where venue_id = v.id) c on c.names is not null), '{}'::jsonb),
      'last_court', (select c.name from public.sessions s join public.courts c on c.id = s.court_id
                      where s.id = (select id from mine where n = 1)),
      'last', coalesce((select jsonb_agg(jsonb_build_object('id', u.id, 'username', u.username, 'display_name', u.display_name) order by lower(u.display_name))
                          from public.session_players p join public.users u on u.id = p.user_id and u.active
                         where p.session_id = (select id from mine where n = 1)), '[]'::jsonb),
      'recent', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'username', x.username, 'display_name', x.display_name))
                            from (select * from seen order by n, times desc, lower(display_name) limit 12) x), '[]'::jsonb)));
end $function$;

CREATE OR REPLACE FUNCTION public.app_public_payload(p jsonb)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'extensions'
AS $function$
  select jsonb_build_object(
    'session', jsonb_set((p->'session') - 'created_by' - 'venue_location', '{admins}',
              coalesce((select jsonb_agg(a - 'user_id') from jsonb_array_elements(p->'session'->'admins') a), '[]'::jsonb)),
    'players', coalesce((select jsonb_agg(e - 'user_id' order by ord)
                         from jsonb_array_elements(p->'players') with ordinality t(e, ord)), '[]'::jsonb),
    'matches', coalesce((
      select jsonb_agg((m - 'team_a' - 'team_b') || jsonb_build_object(
        'team_a', (select coalesce(jsonb_agg(x - 'user_id'), '[]'::jsonb) from jsonb_array_elements(m->'team_a') x),
        'team_b', (select coalesce(jsonb_agg(x - 'user_id'), '[]'::jsonb) from jsonb_array_elements(m->'team_b') x)) order by ord)
      from jsonb_array_elements(p->'matches') with ordinality t(m, ord)), '[]'::jsonb),
    'standings', coalesce((select jsonb_agg(e - 'user_id' order by ord)
                           from jsonb_array_elements(p->'standings') with ordinality t(e, ord)), '[]'::jsonb));
$function$;

CREATE OR REPLACE FUNCTION public.app_my_stats(p_user uuid, p_format text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
  with me as (select p_user as id),
  mine as (
    select m.id, m.session_id, m.created_at, mp.team,
           case when mp.team = 'A' then m.score_a else m.score_b end as pf,
           case when mp.team = 'A' then m.score_b else m.score_a end as pa
    from public.match_players mp
    join public.matches m on m.id = mp.match_id
    where mp.user_id = (select id from me) and m.status = 'completed'
      and (p_format = 'all' or p_format = (
        -- read from this player's side: '2v1' = their pair against one person, '1v2' = alone against a pair
        select (count(*) filter (where x.team = mp.team))::text || 'v' || (count(*) filter (where x.team <> mp.team))::text
        from public.match_players x where x.match_id = m.id))
  ),
  res as (
    select *, case when pf > pa then 'W' when pf < pa then 'L' else 'D' end as r,
           row_number() over (order by created_at desc, id desc) as n
    from mine
  ),
  runs as (select r, n, n - row_number() over (partition by r order by n) as grp from res),
  others as (
    select (o.team = res.team) as partner, coalesce(o.user_id::text, o.display_name) as k,
           coalesce(u.display_name, o.display_name) as name, res.r
    from res
    join public.match_players o on o.match_id = res.id and o.user_id is distinct from (select id from me)
    left join public.users u on u.id = o.user_id
  ),
  tally as (
    select partner, k, max(name) as name, count(*)::int as played,
           (count(*) filter (where r = 'W'))::int as won, (count(*) filter (where r = 'D'))::int as drawn
    from others group by partner, k
  ),
  -- Union of the top 10 under each of the six orderings; each player is kept once.
  ranked as (
    select t.*,
      row_number() over (partition by partner order by played desc, won desc, lower(name) collate "C", k) as r1,
      row_number() over (partition by partner order by played asc, won desc, lower(name) collate "C", k) as r2,
      row_number() over (partition by partner order by won desc, played desc, lower(name) collate "C", k) as r3,
      row_number() over (partition by partner order by won asc, played desc, lower(name) collate "C", k) as r4,
      row_number() over (partition by partner order by won::float8 / played desc, played desc, won desc, lower(name) collate "C", k) as r5,
      row_number() over (partition by partner order by won::float8 / played asc, played desc, won desc, lower(name) collate "C", k) as r6
    from tally t
  ),
  kept as (select * from ranked where least(r1, r2, r3, r4, r5, r6) <= 10)
  select jsonb_build_object(
    'played', (select count(*) from res),
    'won', (select count(*) from res where r = 'W'),
    'lost', (select count(*) from res where r = 'L'),
    'drawn', (select count(*) from res where r = 'D'),
    'points_for', (select coalesce(sum(pf), 0) from res),
    'points_against', (select coalesce(sum(pa), 0) from res),
    'sessions', (select count(distinct session_id) from res),
    'form', coalesce((select jsonb_agg(r order by n) from res where n <= 10), '[]'::jsonb),
    'streak', (select jsonb_build_object('result', f.r, 'count', (select count(*) from runs x where x.r = f.r and x.grp = f.grp))
                 from runs f where f.n = 1),
    'best_win_streak', coalesce((select max(c) from (select count(*) as c from runs where r = 'W' group by grp) w), 0),
    -- chosen from everyone (at least 3 matches together), not only from the rows sent below
    'best_partner', (select jsonb_build_object('name', name, 'played', played, 'won', won) from tally where partner and played >= 3
                      order by won::float8 / played desc, played desc, lower(name) collate "C", k limit 1),
    'toughest_opponent', (select jsonb_build_object('name', name, 'played', played, 'won', won) from tally where not partner and played >= 3
                           order by won::float8 / played, played desc, lower(name) collate "C", k limit 1),
    'partners', coalesce((select jsonb_agg(jsonb_build_object('k', k, 'name', name, 'played', played, 'won', won, 'drawn', drawn) order by r1)
                            from kept where partner), '[]'::jsonb),
    'opponents', coalesce((select jsonb_agg(jsonb_build_object('k', k, 'name', name, 'played', played, 'won', won, 'drawn', drawn) order by r1)
                             from kept where not partner), '[]'::jsonb));
$function$;

CREATE OR REPLACE FUNCTION public.my_stats(p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare v_me uuid := public.app_user_from_token(p_token);
begin
  return jsonb_build_object('formats', jsonb_build_object(
    'all', public.app_my_stats(v_me, 'all'), '1v1', public.app_my_stats(v_me, '1v1'),
    '2v1', public.app_my_stats(v_me, '2v1'), '1v2', public.app_my_stats(v_me, '1v2'), '2v2', public.app_my_stats(v_me, '2v2')));
end $function$;

grant execute on function public.create_session(text, text, uuid[], timestamptz, timestamptz, text, text) to anon, authenticated;
grant execute on function public.update_session(text, uuid, text, integer, timestamptz, text, text) to anon, authenticated;
notify pgrst, 'reload schema';
