-- Venues are their own table; the session title is optional.

create table if not exists public.venues (
  id         uuid primary key default gen_random_uuid(),
  name       text not null check (length(name) between 1 and 40),
  created_by uuid references public.users(id) on delete set null,
  created_at timestamptz not null default now()
);
create unique index if not exists venues_name_idx on public.venues (lower(name));
alter table public.venues enable row level security;
revoke all on public.venues from anon, authenticated;

alter table public.sessions add column if not exists venue_id uuid references public.venues(id) on delete set null;
create index if not exists sessions_venue_idx on public.sessions (venue_id);
alter table public.sessions drop constraint sessions_title_check;
alter table public.sessions add constraint sessions_title_check check (length(title) <= 60);

create or replace function public.app_venue_name(p_id uuid)
returns text language sql stable security definer set search_path = public, extensions
as $$ select name from public.venues where id = p_id $$;

-- The venue with this name (ignoring case and extra spaces), created if new; null for a blank name.
create or replace function public.app_venue_id(p_name text, p_user uuid)
returns uuid language plpgsql security definer set search_path = public, extensions
as $$
declare
  v_name text := btrim(regexp_replace(coalesce(p_name, ''), '\s+', ' ', 'g'));
  v_id uuid;
begin
  if v_name = '' then return null; end if;
  if length(v_name) > 40 then raise exception 'invalid_input' using detail = 'venue'; end if;
  insert into public.venues (name, created_by) values (v_name, p_user) on conflict (lower(name)) do nothing;
  select id into v_id from public.venues where lower(name) = lower(v_name);
  return v_id;
end $$;
revoke execute on function public.app_venue_name(uuid) from public, anon, authenticated;
revoke execute on function public.app_venue_id(text, uuid) from public, anon, authenticated;

drop function public.create_session(text, text, uuid[], timestamptz, timestamptz);
drop function public.update_session(text, uuid, text, integer, timestamptz);

CREATE OR REPLACE FUNCTION public.app_session_snapshot(p_session_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
  select jsonb_build_object(
    'session', jsonb_build_object(
      'id', g.id, 'title', g.title, 'venue', (select v.name from public.venues v where v.id = g.venue_id), 'status', g.status, 'version', g.version,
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

CREATE OR REPLACE FUNCTION public.create_session(p_token text, p_title text, p_player_ids uuid[], p_starts_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_ends_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_venue text DEFAULT NULL)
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

  insert into public.sessions (title, venue_id, created_by, version, starts_at, ends_at, expires_at, backdated)
  values (v_title, v_venue, v_me, 0, v_start, v_end, v_expires, v_back) returning id into v_session;
  insert into public.session_players (session_id, user_id, display_name)
  select v_session, u.id, u.display_name from public.users u where u.id = any(v_ids);

  if v_back then
    insert into public.session_presence (session_id, user_id, display_name, start_at, end_at, created_by, updated_by)
    select v_session, gp.user_id, gp.display_name, v_start, v_end, v_me, v_me from public.session_players gp where gp.session_id = v_session;
  end if;

  perform public.app_write_version(v_session, 'session_created', v_me, jsonb_build_object(
    'after', jsonb_build_object('title', v_title, 'venue', public.app_venue_name(v_venue), 'starts_at', v_start, 'ends_at', v_end, 'backdated', v_back,
      'players', (select jsonb_agg(display_name order by display_name) from public.session_players where session_id = v_session))));
  return public.app_session_payload(v_session);
end $function$;

CREATE OR REPLACE FUNCTION public.update_session(p_token text, p_session_id uuid, p_title text, p_expected_version integer, p_ends_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_venue text DEFAULT NULL)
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

CREATE OR REPLACE FUNCTION public.rename_session(p_token text, p_session_id uuid, p_title text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_me uuid := public.app_user_from_token(p_token);
  v_title text := btrim(coalesce(p_title, ''));
  g public.sessions;
begin
  select * into g from public.sessions where id = p_session_id for update;
  if g.id is null then raise exception 'not_found'; end if;
  if not public.app_can(v_me, 'edit_sessions', p_session_id) then raise exception 'forbidden'; end if;
  if not public.app_bypasses_window(v_me) then
    if g.status = 'closed' then raise exception 'session_closed'; end if;
    if g.expires_at <= now() then raise exception 'window_expired'; end if;
  end if;
  if length(v_title) > 60 then raise exception 'invalid_input' using detail = 'title'; end if;
  if v_title <> g.title then
    update public.sessions set title = v_title where id = p_session_id;
    perform public.app_write_version(p_session_id, 'session_updated', v_me,
      jsonb_build_object('before', jsonb_build_object('title', g.title), 'after', jsonb_build_object('title', v_title)));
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
      'last', coalesce((select jsonb_agg(jsonb_build_object('id', u.id, 'username', u.username, 'display_name', u.display_name) order by lower(u.display_name))
                          from public.session_players p join public.users u on u.id = p.user_id and u.active
                         where p.session_id = (select id from mine where n = 1)), '[]'::jsonb),
      'recent', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'username', x.username, 'display_name', x.display_name))
                            from (select * from seen order by n, times desc, lower(display_name) limit 12) x), '[]'::jsonb)));
end $function$;

grant execute on function public.create_session(text, text, uuid[], timestamptz, timestamptz, text) to anon, authenticated;
grant execute on function public.update_session(text, uuid, text, integer, timestamptz, text) to anon, authenticated;
notify pgrst, 'reload schema';
