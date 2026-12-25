-- "Court 1" wooden and "Court 1" synthetic are different courts: venue, name and type together.
drop index public.courts_venue_name_idx;
create unique index courts_venue_name_type_idx on public.courts (venue_id, lower(name), court_type_id) nulls not distinct;

drop function public.app_court_id(uuid, text, uuid);
create function public.app_court_id(p_venue uuid, p_name text, p_user uuid, p_type text default null)
returns uuid language plpgsql security definer set search_path = public, extensions
as $$
declare
  v_name text := public.app_clean_name(p_name);
  v_type smallint;
  v_id uuid;
  v_count int;
begin
  if v_name = '' then return null; end if;
  if p_venue is null or length(v_name) > 30 then raise exception 'invalid_input' using detail = 'court'; end if;
  if coalesce(btrim(p_type), '') <> '' then
    select id into v_type from public.court_types where lower(name) = lower(btrim(p_type));
    if v_type is null then raise exception 'invalid_input' using detail = 'court_type'; end if;
    select id into v_id from public.courts where venue_id = p_venue and lower(name) = lower(v_name) and court_type_id = v_type;
    if v_id is not null then return v_id; end if;
    -- a court without a type takes the first one given for it
    update public.courts set court_type_id = v_type
     where venue_id = p_venue and lower(name) = lower(v_name) and court_type_id is null returning id into v_id;
    if v_id is not null then return v_id; end if;
  else
    select id into v_id from public.courts where venue_id = p_venue and lower(name) = lower(v_name) and court_type_id is null;
    if v_id is not null then return v_id; end if;
    select count(*) into v_count from public.courts where venue_id = p_venue and lower(name) = lower(v_name);
    if v_count > 1 then raise exception 'invalid_input' using detail = 'court_which'; end if;
    select id into v_id from public.courts where venue_id = p_venue and lower(name) = lower(v_name);
    if v_id is not null then return v_id; end if;
  end if;
  insert into public.courts (venue_id, name, court_type_id, created_by) values (p_venue, v_name, v_type, p_user) on conflict do nothing;
  select id into v_id from public.courts where venue_id = p_venue and lower(name) = lower(v_name) and court_type_id is not distinct from v_type;
  return v_id;
end $$;
revoke execute on function public.app_court_id(uuid, text, uuid, text) from public, anon, authenticated;

create or replace function public.app_court_name(p_id uuid)
returns text language sql stable security definer set search_path = public, extensions
as $$ select c.name || coalesce(' (' || t.name || ')', '') from public.courts c left join public.court_types t on t.id = c.court_type_id where c.id = p_id $$;

drop function public.create_session(text, text, uuid[], timestamptz, timestamptz, text, text);
drop function public.update_session(text, uuid, text, integer, timestamptz, text, text);
drop function public.find_overlaps(text, text, text, timestamptz, timestamptz);

CREATE OR REPLACE FUNCTION public.create_session(p_token text, p_title text, p_player_ids uuid[], p_starts_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_ends_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_venue text DEFAULT NULL::text, p_court text DEFAULT NULL::text, p_court_type text DEFAULT NULL::text)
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
  v_court := public.app_court_id(v_venue, p_court, v_me, p_court_type);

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

CREATE OR REPLACE FUNCTION public.update_session(p_token text, p_session_id uuid, p_title text, p_expected_version integer, p_ends_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_venue text DEFAULT NULL::text, p_court text DEFAULT NULL::text, p_court_type text DEFAULT NULL::text)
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
    v_new_court := public.app_court_id(v_venue, p_court, v_me, p_court_type);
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

CREATE OR REPLACE FUNCTION public.find_overlaps(p_token text, p_venue text, p_court text DEFAULT NULL::text, p_starts_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_ends_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_court_type text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_me uuid := public.app_user_from_token(p_token);
  v_start timestamptz := coalesce(p_starts_at, now());
  v_end timestamptz := coalesce(p_ends_at, coalesce(p_starts_at, now()) + interval '2 hours');
  v_court text := lower(public.app_clean_name(p_court));
begin
  if not public.app_can(v_me, 'add_sessions') then raise exception 'forbidden'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', s.id, 'starts_at', s.starts_at, 'ends_at', s.ends_at, 'venue', v.name, 'court', public.app_court_name(c.id),
             'created_by_name', u.display_name,
             'can_open', public.app_can(v_me, 'view_sessions', s.id) or (s.status = 'open' and s.expires_at > now() and not s.backdated))
             order by s.starts_at)
    from public.sessions s
    join public.venues v on v.id = s.venue_id
    left join public.courts c on c.id = s.court_id
    left join public.users u on u.id = s.created_by
    where public.app_venue_key(v.name) = public.app_venue_key(public.app_clean_name(p_venue))
      and (v_court = '' or c.name is null or lower(c.name) = v_court)
      and (coalesce(btrim(p_court_type), '') = '' or c.court_type_id is null
           or c.court_type_id = (select id from public.court_types where lower(name) = lower(btrim(p_court_type))))
      -- closed before it began means cancelled; closed early ends then
      and not (s.status = 'closed' and s.closed_at <= s.starts_at)
      and s.starts_at < v_end
      and (case when s.status = 'closed' then least(s.closed_at, s.ends_at) else s.ends_at end) > v_start
  ), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.save_court(p_token text, p_id uuid, p_venue_id uuid, p_name text, p_type text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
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
  if exists (select 1 from public.courts where venue_id = v_venue and lower(name) = lower(v_name)
             and (court_type_id is null or v_type is null or court_type_id = v_type) and id is distinct from p_id) then
    raise exception 'invalid_input' using detail = 'court_taken';
  end if;
  if p_id is null then
    insert into public.courts (venue_id, name, court_type_id, created_by) values (v_venue, v_name, v_type, v_me);
  else
    update public.courts set name = v_name, court_type_id = v_type where id = p_id;
  end if;
  return public.list_venues(p_token);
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
                   limit 500) z), '[]'::jsonb),
      'last_venue', (select v.name from public.sessions s join public.venues v on v.id = s.venue_id
                      where s.id = (select id from mine where n = 1)),
      'courts', coalesce((select jsonb_object_agg(v.name, c.names) from public.venues v
                   join lateral (select jsonb_agg(jsonb_build_object('name', ct.name, 'type', y.name) order by lower(ct.name), y.name) as names
                     from public.courts ct left join public.court_types y on y.id = ct.court_type_id where ct.venue_id = v.id) c on c.names is not null), '{}'::jsonb),
      'court_types', coalesce((select jsonb_agg(name order by id) from public.court_types), '[]'::jsonb),
      'last_court', (select c.name from public.sessions s join public.courts c on c.id = s.court_id
                      where s.id = (select id from mine where n = 1)),
      'last', coalesce((select jsonb_agg(jsonb_build_object('id', u.id, 'username', u.username, 'display_name', u.display_name) order by lower(u.display_name))
                          from public.session_players p join public.users u on u.id = p.user_id and u.active
                         where p.session_id = (select id from mine where n = 1)), '[]'::jsonb),
      'recent', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'username', x.username, 'display_name', x.display_name))
                            from (select * from seen order by n, times desc, lower(display_name) limit 12) x), '[]'::jsonb)));
end $function$;

CREATE OR REPLACE FUNCTION public.playo_resolve(p_token text, p_game jsonb DEFAULT NULL::jsonb, p_session_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_me uuid := public.app_user_from_token(p_token);
  v_game text;
  v_venue uuid;
  v_court uuid;
  v_players jsonb;
  v_out jsonb;
begin
  if p_session_id is null then
    if not public.app_can(v_me, 'add_sessions') then raise exception 'forbidden'; end if;
  else
    if not public.app_can(v_me, 'edit_sessions', p_session_id) then raise exception 'forbidden'; end if;
    select external_ids ->> 'playo' into v_game from public.sessions where id = p_session_id;
    if v_game is null then raise exception 'not_found'; end if;
    if p_game is not null and p_game ->> 'id' is distinct from v_game then raise exception 'invalid_input' using detail = 'game'; end if;
  end if;
  if p_game is null then return jsonb_build_object('game', v_game); end if;
  if jsonb_typeof(p_game -> 'players') <> 'array' or jsonb_array_length(p_game -> 'players') > 40 then
    raise exception 'invalid_input' using detail = 'players';
  end if;

  select id into v_venue from public.venues where external_ids ->> 'playo' = p_game #>> '{venue,id}';
  if v_venue is null then
    select id into v_venue from public.venues where public.app_venue_key(name) = public.app_venue_key(p_game #>> '{venue,name}');
  end if;
  if v_venue is not null then
    -- by Playo's ID first, then by name, never a court of the other type
    select c.id into v_court from public.courts c left join public.court_types t on t.id = c.court_type_id
     where c.venue_id = v_venue
       and (c.external_ids ->> 'playo' = p_game #>> '{court,id}'
            or (lower(c.name) = lower(p_game #>> '{court,name}')
                and (t.name is null or p_game #>> '{court,type}' is null or lower(t.name) = lower(p_game #>> '{court,type}'))))
     order by (c.external_ids ->> 'playo' = p_game #>> '{court,id}') desc nulls last,
              (lower(t.name) = lower(p_game #>> '{court,type}')) desc nulls last
     limit 1;
  end if;
  -- "blocked": the ID belongs to a deactivated account, so it can't be linked to anyone else
  select coalesce(jsonb_agg(e || jsonb_build_object('user_id', case when u.active then u.id end, 'blocked', coalesce(not u.active, false),
           'unconfirmed', coalesce('playo' = any(u.external_unconfirmed), false),
           'rejected_by', (select coalesce(jsonb_agg(r.id), '[]'::jsonb) from public.users r where coalesce(r.external_rejected -> 'playo' ? (e ->> 'id'), false))) order by ord), '[]'::jsonb) into v_players
    from jsonb_array_elements(p_game -> 'players') with ordinality t(e, ord)
    left join public.users u on u.external_ids ->> 'playo' = e ->> 'id';

  v_out := p_game || jsonb_build_object('players', v_players,
    'linked_users', (select coalesce(jsonb_agg(id), '[]'::jsonb) from public.users where active and external_ids ? 'playo'),
    'our_venue', (select name from public.venues where id = v_venue),
    'our_court', (select name from public.courts where id = v_court),
    'our_court_type', (select t.name from public.courts c join public.court_types t on t.id = c.court_type_id where c.id = v_court),
    'existing', (select s.id from public.sessions s
                  where s.external_ids ->> 'playo' = p_game ->> 'id' and not (s.status = 'closed' and s.closed_at <= s.starts_at)
                  order by s.created_at desc limit 1));
  if p_session_id is not null then
    -- only people linked to Playo can have "left": others were added by hand
    v_out := v_out || jsonb_build_object(
      'current', (select coalesce(jsonb_agg(user_id), '[]'::jsonb) from public.session_players where session_id = p_session_id and user_id is not null),
      'left', (select coalesce(jsonb_agg(jsonb_build_object('user_id', u.id, 'name', u.display_name,
                        'played', exists (select 1 from public.match_players mp join public.matches m on m.id = mp.match_id
                                           where m.session_id = p_session_id and mp.user_id = u.id)) order by lower(u.display_name)), '[]'::jsonb)
                 from public.session_players p join public.users u on u.id = p.user_id
                where p.session_id = p_session_id and u.external_ids ? 'playo'
                  and not exists (select 1 from jsonb_array_elements(p_game -> 'players') e where e ->> 'id' = u.external_ids ->> 'playo')));
  end if;
  return v_out;
end $function$;

grant execute on function public.create_session(text, text, uuid[], timestamptz, timestamptz, text, text, text) to anon, authenticated;
grant execute on function public.update_session(text, uuid, text, integer, timestamptz, text, text, text) to anon, authenticated;
grant execute on function public.find_overlaps(text, text, text, timestamptz, timestamptz, text) to anon, authenticated;
notify pgrst, 'reload schema';
