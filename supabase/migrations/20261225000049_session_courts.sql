-- Several courts per session; courts that came from a linked game are fixed.
create table public.session_courts (
  session_id uuid not null references public.sessions(id) on delete cascade,
  court_id   uuid not null references public.courts(id) on delete cascade,
  position   smallint not null default 0,
  locked     boolean not null default false,
  primary key (session_id, court_id)
);
create index session_courts_court_idx on public.session_courts (court_id);
alter table public.session_courts enable row level security;
revoke all on public.session_courts from anon, authenticated;
insert into public.session_courts (session_id, court_id, locked)
select id, court_id, external_ids ? 'playo' from public.sessions where court_id is not null;

create function public.app_courts_text(p_session_id uuid) returns text language sql stable security definer set search_path = public, extensions
as $$ select string_agg(public.app_court_name(court_id), ', ' order by position) from public.session_courts where session_id = p_session_id $$;

-- Replace the courts of a session with p_courts: [{name, type}]. Locked ones must stay.
create function public.app_set_courts(p_session_id uuid, p_courts jsonb, p_user uuid) returns void
language plpgsql security definer set search_path = public, extensions
as $$
declare
  v_venue uuid := (select venue_id from public.sessions where id = p_session_id);
  v_ids uuid[] := '{}';
  v_id uuid;
  e jsonb;
begin
  if jsonb_typeof(p_courts) is distinct from 'array' or jsonb_array_length(p_courts) > 20 then
    raise exception 'invalid_input' using detail = 'courts';
  end if;
  for e in select x from jsonb_array_elements(p_courts) with ordinality t(x, o) order by o loop
    v_id := public.app_court_id(v_venue, e ->> 'name', p_user, e ->> 'type');
    if v_id is not null and not v_id = any (v_ids) then v_ids := v_ids || v_id; end if;
  end loop;
  if exists (select 1 from public.session_courts where session_id = p_session_id and locked and not court_id = any (v_ids)) then
    raise exception 'court_locked';
  end if;
  delete from public.session_courts where session_id = p_session_id and not court_id = any (v_ids);
  insert into public.session_courts (session_id, court_id, position)
  select p_session_id, x, o from unnest(v_ids) with ordinality t(x, o)
  on conflict (session_id, court_id) do update set position = excluded.position;
end $$;
revoke execute on function public.app_courts_text(uuid), public.app_set_courts(uuid, jsonb, uuid) from public, anon, authenticated;

drop function public.create_session(text, text, uuid[], timestamptz, timestamptz, text, text, text);
drop function public.update_session(text, uuid, text, integer, timestamptz, text, text, text);
drop function public.find_overlaps(text, text, text, timestamptz, timestamptz, text);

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
      'court', (select c.name from public.session_courts sc join public.courts c on c.id = sc.court_id where sc.session_id = g.id order by sc.position limit 1),
      'court_type', (select t.name from public.session_courts sc join public.courts c on c.id = sc.court_id left join public.court_types t on t.id = c.court_type_id
                      where sc.session_id = g.id order by sc.position limit 1),
      'courts', coalesce((select jsonb_agg(jsonb_build_object('name', c.name, 'type', t.name, 'locked', sc.locked) order by sc.position)
                            from public.session_courts sc join public.courts c on c.id = sc.court_id left join public.court_types t on t.id = c.court_type_id
                           where sc.session_id = g.id), '[]'::jsonb), 'status', g.status, 'version', g.version,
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

CREATE OR REPLACE FUNCTION public.create_session(p_token text, p_title text, p_player_ids uuid[], p_starts_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_ends_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_venue text DEFAULT NULL::text, p_court text DEFAULT NULL::text, p_court_type text DEFAULT NULL::text, p_courts jsonb DEFAULT NULL::jsonb)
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

  insert into public.sessions (title, venue_id, created_by, version, starts_at, ends_at, expires_at, backdated)
  values (v_title, v_venue, v_me, 0, v_start, v_end, v_expires, v_back) returning id into v_session;
  perform public.app_set_courts(v_session, coalesce(p_courts, jsonb_build_array(jsonb_build_object('name', p_court, 'type', p_court_type))), v_me);
  insert into public.session_players (session_id, user_id, display_name)
  select v_session, u.id, u.display_name from public.users u where u.id = any(v_ids);

  if v_back then
    insert into public.session_presence (session_id, user_id, display_name, start_at, end_at, created_by, updated_by)
    select v_session, gp.user_id, gp.display_name, v_start, v_end, v_me, v_me from public.session_players gp where gp.session_id = v_session;
  end if;

  perform public.app_write_version(v_session, 'session_created', v_me, jsonb_build_object(
    'after', jsonb_build_object('title', v_title, 'venue', public.app_venue_name(v_venue), 'court', public.app_courts_text(v_session), 'starts_at', v_start, 'ends_at', v_end, 'backdated', v_back,
      'players', (select jsonb_agg(display_name order by display_name) from public.session_players where session_id = v_session))));
  return public.app_session_payload(v_session);
end $function$;

CREATE OR REPLACE FUNCTION public.update_session(p_token text, p_session_id uuid, p_title text, p_expected_version integer, p_ends_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_venue text DEFAULT NULL::text, p_court text DEFAULT NULL::text, p_court_type text DEFAULT NULL::text, p_courts jsonb DEFAULT NULL::jsonb)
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
  v_old_courts text;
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
      if g.external_ids ? 'playo' and g.venue_id is not null then raise exception 'venue_locked'; end if;
      v_before := v_before || jsonb_build_object('venue', public.app_venue_name(g.venue_id));
      v_after := v_after || jsonb_build_object('venue', public.app_venue_name(v_venue));
      update public.sessions set venue_id = v_venue where id = p_session_id;
    end if;
  end if;

  -- p_courts is the whole list; p_court is the one-court form; null keeps them. Courts never outlive their venue.
  select venue_id into v_venue from public.sessions where id = p_session_id;
  v_old_courts := public.app_courts_text(p_session_id);
  if p_courts is not null or p_court is not null then
    perform public.app_set_courts(p_session_id, coalesce(p_courts, jsonb_build_array(jsonb_build_object('name', p_court, 'type', p_court_type))), v_me);
  else
    delete from public.session_courts sc using public.courts c where sc.session_id = p_session_id and c.id = sc.court_id and c.venue_id is distinct from v_venue;
  end if;
  if public.app_courts_text(p_session_id) is distinct from v_old_courts then
    v_before := v_before || jsonb_build_object('court', v_old_courts);
    v_after := v_after || jsonb_build_object('court', public.app_courts_text(p_session_id));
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

CREATE OR REPLACE FUNCTION public.find_overlaps(p_token text, p_venue text, p_court text DEFAULT NULL::text, p_starts_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_ends_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_court_type text DEFAULT NULL::text, p_courts jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_me uuid := public.app_user_from_token(p_token);
  v_start timestamptz := coalesce(p_starts_at, now());
  v_end timestamptz := coalesce(p_ends_at, coalesce(p_starts_at, now()) + interval '2 hours');
  v_want jsonb := coalesce(p_courts, jsonb_build_array(jsonb_build_object('name', p_court, 'type', p_court_type)));
begin
  if not public.app_can(v_me, 'add_sessions') then raise exception 'forbidden'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', s.id, 'starts_at', s.starts_at, 'ends_at', s.ends_at, 'venue', v.name, 'court', public.app_courts_text(s.id),
             'created_by_name', u.display_name,
             'can_open', public.app_can(v_me, 'view_sessions', s.id) or (s.status = 'open' and s.expires_at > now() and not s.backdated))
             order by s.starts_at)
    from public.sessions s
    join public.venues v on v.id = s.venue_id
    left join public.users u on u.id = s.created_by
    where public.app_venue_key(v.name) = public.app_venue_key(public.app_clean_name(p_venue))
      -- a shared court, or no court named on either side
      and (not exists (select 1 from jsonb_array_elements(v_want) w where public.app_clean_name(w ->> 'name') <> '')
           or not exists (select 1 from public.session_courts sc where sc.session_id = s.id)
           or exists (select 1 from public.session_courts sc join public.courts c on c.id = sc.court_id left join public.court_types t on t.id = c.court_type_id
                       join jsonb_array_elements(v_want) w on lower(c.name) = lower(public.app_clean_name(w ->> 'name'))
                        and (coalesce(w ->> 'type', '') = '' or t.name is null or lower(t.name) = lower(w ->> 'type'))
                      where sc.session_id = s.id))
      -- closed before it began means cancelled; closed early ends then
      and not (s.status = 'closed' and s.closed_at <= s.starts_at)
      and s.starts_at < v_end
      and (case when s.status = 'closed' then least(s.closed_at, s.ends_at) else s.ends_at end) > v_start
  ), '[]'::jsonb);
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
  v_players jsonb;
  v_out jsonb;
  v_courts jsonb;
  g public.sessions;
begin
  if p_session_id is null then
    if not public.app_can(v_me, 'add_sessions') then raise exception 'forbidden'; end if;
  else
    if not public.app_can(v_me, 'edit_sessions', p_session_id) then raise exception 'forbidden'; end if;
    select * into g from public.sessions where id = p_session_id;
    v_game := g.external_ids ->> 'playo';
    if v_game is not null and p_game is not null and p_game ->> 'id' is distinct from v_game then raise exception 'invalid_input' using detail = 'game'; end if;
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
  end if;
  -- "blocked": the ID belongs to a deactivated account, so it can't be linked to anyone else
  select coalesce(jsonb_agg(e || jsonb_build_object('user_id', case when u.active then u.id end, 'blocked', coalesce(not u.active, false),
           'unconfirmed', coalesce('playo' = any(u.external_unconfirmed), false),
           'rejected_by', (select coalesce(jsonb_agg(r.id), '[]'::jsonb) from public.users r where coalesce(r.external_rejected -> 'playo' ? (e ->> 'id'), false))) order by ord), '[]'::jsonb) into v_players
    from jsonb_array_elements(p_game -> 'players') with ordinality t(e, ord)
    left join public.users u on u.external_ids ->> 'playo' = e ->> 'id';

  -- every court of the game, with ours where we know it
  select coalesce(jsonb_agg(e || jsonb_build_object('our_name', m.name, 'our_type', m.type) order by ord), '[]'::jsonb) into v_courts
    from jsonb_array_elements(coalesce(p_game -> 'courts', '[]'::jsonb)) with ordinality x(e, ord)
    left join lateral (
      select c.name, t.name as type from public.courts c left join public.court_types t on t.id = c.court_type_id
       where c.venue_id = v_venue
         and (c.external_ids ->> 'playo' = x.e ->> 'id'
              or (lower(c.name) = lower(x.e ->> 'name') and (t.name is null or x.e ->> 'type' is null or lower(t.name) = lower(x.e ->> 'type'))))
       order by (c.external_ids ->> 'playo' = x.e ->> 'id') desc nulls last, (lower(t.name) = lower(x.e ->> 'type')) desc nulls last
       limit 1) m on true;

  v_out := p_game || jsonb_build_object('players', v_players, 'courts', v_courts,
    'linked_users', (select coalesce(jsonb_agg(id), '[]'::jsonb) from public.users where active and external_ids ? 'playo'),
    'our_venue', (select name from public.venues where id = v_venue),
    'existing', (select s.id from public.sessions s
                  where s.external_ids ->> 'playo' = p_game ->> 'id' and not (s.status = 'closed' and s.closed_at <= s.starts_at)
                  order by s.created_at desc limit 1));
  if p_session_id is not null then
    -- what linking would have to respect
    v_out := v_out || jsonb_build_object(
      'linked', g.external_ids ? 'playo',
      'session_venue', (select name from public.venues where id = g.venue_id),
      'venue_differs', g.venue_id is not null and not (
          exists (select 1 from public.venues where id = g.venue_id and (external_ids ->> 'playo' = p_game #>> '{venue,id}'
                  or public.app_venue_key(name) = public.app_venue_key(p_game #>> '{venue,name}')))),
      'starts_at_session', g.starts_at, 'ends_at_session', g.ends_at,
      'members', (select coalesce(jsonb_agg(jsonb_build_object('user_id', u.id, 'name', u.display_name, 'linked', u.external_ids ? 'playo',
                    'played', exists (select 1 from public.match_players mp join public.matches m on m.id = mp.match_id
                                       where m.session_id = p_session_id and mp.user_id = u.id)) order by lower(u.display_name)), '[]'::jsonb)
                  from public.session_players p join public.users u on u.id = p.user_id where p.session_id = p_session_id));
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

CREATE OR REPLACE FUNCTION public.save_playo(p_token text, p_session_id uuid, p_game jsonb, p_links jsonb DEFAULT '[]'::jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_me uuid := public.app_user_from_token(p_token);
  g public.sessions;
  v_venue_id text := p_game #>> '{venue,id}';
  v_court uuid;
  v_location text := p_game #>> '{venue,location}';
  r record;
  v_c jsonb;
  c_id constant text := '^[A-Za-z0-9_-]{1,40}$';
begin
  select * into g from public.sessions where id = p_session_id for update;
  if g.id is null then raise exception 'not_found'; end if;
  if not public.app_can(v_me, 'edit_sessions', p_session_id) then raise exception 'forbidden'; end if;
  if coalesce(p_game ->> 'id', '') !~ c_id then raise exception 'invalid_input' using detail = 'game'; end if;
  if coalesce(jsonb_array_length(p_links), 0) > 40 then raise exception 'invalid_input' using detail = 'players'; end if;

  update public.sessions set external_ids = external_ids || jsonb_build_object('playo', p_game ->> 'id')
   where id = p_session_id and not external_ids ? 'playo';

  if exists (select 1 from public.sessions where id = p_session_id and external_ids ->> 'playo' is distinct from p_game ->> 'id') then
    raise exception 'invalid_input' using detail = 'game';
  end if;
  if exists (select 1 from public.sessions where id <> p_session_id and external_ids ->> 'playo' = p_game ->> 'id'
              and not (status = 'closed' and closed_at <= starts_at)) then
    raise exception 'invalid_input' using detail = 'game_taken';
  end if;

  if v_venue_id ~ c_id and g.venue_id is not null then
    update public.venues v set external_ids = v.external_ids || jsonb_build_object('playo', v_venue_id)
     where v.id = g.venue_id and not v.external_ids ? 'playo'
       and not exists (select 1 from public.venues o where o.external_ids ->> 'playo' = v_venue_id);
    if v_location is not null then
      update public.venues set location = public.app_location(v_location) where id = g.venue_id and location is null;
    end if;
  end if;
  -- the game's courts are fixed to the session and remembered by their ids
  for v_c in select x from jsonb_array_elements(coalesce(p_game -> 'courts', '[]'::jsonb)) x limit 20 loop
    select c.id into v_court from public.session_courts sc join public.courts c on c.id = sc.court_id left join public.court_types t on t.id = c.court_type_id
     where sc.session_id = p_session_id
       and (c.external_ids ->> 'playo' = v_c ->> 'id'
            or (lower(c.name) = lower(v_c ->> 'name') and (t.name is null or v_c ->> 'type' is null or lower(t.name) = lower(v_c ->> 'type'))))
     order by (c.external_ids ->> 'playo' = v_c ->> 'id') desc nulls last limit 1;
    if v_court is null then continue; end if;
    update public.session_courts set locked = true where session_id = p_session_id and court_id = v_court;
    update public.courts c set court_type_id = t.id from public.court_types t
     where c.id = v_court and c.court_type_id is null and lower(t.name) = lower(v_c ->> 'type')
       and not exists (select 1 from public.courts o where o.venue_id = c.venue_id and lower(o.name) = lower(c.name) and o.court_type_id = t.id);
    if coalesce(v_c ->> 'id', '') ~ c_id then
      update public.courts c set external_ids = c.external_ids || jsonb_build_object('playo', v_c ->> 'id')
       where c.id = v_court and not c.external_ids ? 'playo'
         and not exists (select 1 from public.courts o where o.external_ids ->> 'playo' = v_c ->> 'id');
    end if;
  end loop;

  for r in select e ->> 'playo' as pid, (e ->> 'user_id')::uuid as uid from jsonb_array_elements(coalesce(p_links, '[]')) e loop
    if r.pid ~ c_id then
      -- someone else's link waits for its owner; a rejected one only the owner can make again
      update public.users u set external_ids = u.external_ids || jsonb_build_object('playo', r.pid),
             external_unconfirmed = case when u.id = v_me then array_remove(u.external_unconfirmed, 'playo')
                                         else array_append(array_remove(u.external_unconfirmed, 'playo'), 'playo') end,
             external_rejected = case when u.id = v_me and u.external_rejected ? 'playo'
                                      then jsonb_set(u.external_rejected, '{playo}', (u.external_rejected -> 'playo') - r.pid) else u.external_rejected end
       where u.id = r.uid and not u.external_ids ? 'playo'
         and (u.id = v_me or not coalesce(u.external_rejected -> 'playo' ? r.pid, false))
         and exists (select 1 from public.session_players p where p.session_id = p_session_id and p.user_id = u.id)
         and not exists (select 1 from public.users o where o.external_ids ->> 'playo' = r.pid);
    end if;
  end loop;
end $function$;

alter table public.sessions drop column court_id;
grant execute on function public.create_session(text, text, uuid[], timestamptz, timestamptz, text, text, text, jsonb) to anon, authenticated;
grant execute on function public.update_session(text, uuid, text, integer, timestamptz, text, text, text, jsonb) to anon, authenticated;
grant execute on function public.find_overlaps(text, text, text, timestamptz, timestamptz, text, jsonb) to anon, authenticated;
notify pgrst, 'reload schema';
