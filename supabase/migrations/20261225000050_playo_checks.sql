-- One court however it is spelled; a Playo game is linked only by someone in it, from what the server read.

-- "Court 5", "court no. 5", "C5", "5" and "Wooden Court 5" have the same key.
create function public.app_court_key(p_name text) returns text language sql immutable set search_path = public, extensions
as $$
  select coalesce(nullif(regexp_replace(regexp_replace(regexp_replace(
           regexp_replace(regexp_replace(lower(p_name), '([[:alpha:]])([0-9])', '\1 \2', 'g'), '\m(court|wooden|synthetic|number|no)\M', ' ', 'g'),
           '[^[:alnum:]]', '', 'g'), '^c([0-9]+)$', '\1'), '^0+([0-9])', '\1'), ''), lower(btrim(p_name)))
$$;

-- What a new court is stored as.
create function public.app_court_label(p_name text) returns text language sql immutable set search_path = public, extensions
as $$
  select case when n ~ '^([0-9]{1,3}|[[:alpha:]])$' then 'Court ' || upper(n) else n end
    from (select coalesce(nullif(btrim(regexp_replace(regexp_replace(p_name, '\m(wooden|synthetic)\M', '', 'gi'), '\s+', ' ', 'g')), ''), p_name) as n) x
$$;

-- courts that are now the same: keep the oldest
create temp table court_merge on commit drop as
select id, first_value(id) over w as keep from public.courts
window w as (partition by venue_id, public.app_court_key(name), court_type_id order by created_at, id);
delete from court_merge where id = keep;
insert into public.session_courts (session_id, court_id, position, locked)
select sc.session_id, m.keep, sc.position, sc.locked from public.session_courts sc join court_merge m on m.id = sc.court_id
on conflict (session_id, court_id) do update set locked = public.session_courts.locked or excluded.locked;
create temp table court_ids on commit drop as
select m.keep, c.external_ids from court_merge m join public.courts c on c.id = m.id;
delete from public.courts where id in (select id from court_merge);
update public.courts c set external_ids = i.external_ids || c.external_ids from court_ids i where i.keep = c.id;

drop index public.courts_venue_name_type_idx;
create unique index courts_venue_key_type_idx on public.courts (venue_id, public.app_court_key(name), court_type_id) nulls not distinct;

-- What the import function last read for a user. Only it can write here.
create table public.playo_reads (
  user_id uuid not null references public.users(id) on delete cascade,
  game_id text not null,
  game    jsonb not null,
  read_at timestamptz not null default now(),
  primary key (user_id, game_id)
);
alter table public.playo_reads enable row level security;
revoke all on public.playo_reads from anon, authenticated;

create function public.playo_record(p_token text, p_game jsonb) returns void
language plpgsql security definer set search_path = public, extensions
as $$
declare v_me uuid := public.app_user_from_token(p_token);
begin
  if v_me is null then raise exception 'unauthenticated'; end if;
  if coalesce(p_game ->> 'id', '') !~ '^[A-Za-z0-9_-]{1,40}$' or jsonb_typeof(p_game -> 'players') is distinct from 'array'
     or jsonb_array_length(p_game -> 'players') > 40 then
    raise exception 'invalid_input' using detail = 'game';
  end if;
  delete from public.playo_reads where user_id = v_me and read_at < now() - interval '1 day';
  insert into public.playo_reads (user_id, game_id, game) values (v_me, p_game ->> 'id', p_game)
  on conflict (user_id, game_id) do update set game = excluded.game, read_at = now();
end $$;
revoke execute on function public.playo_record(text, jsonb) from public, anon, authenticated;
grant execute on function public.playo_record(text, jsonb) to service_role;

create function public.app_playo_hosting(p_user uuid, p_game jsonb) returns boolean language sql stable security definer set search_path = public, extensions
as $$ select exists (select 1 from public.users u, jsonb_array_elements(p_game -> 'players') x
                      where u.id = p_user and x ->> 'id' = u.external_ids ->> 'playo' and (x ->> 'host')::boolean) $$;

-- Whether the session is already run by the game's host or co-host.
create function public.app_session_hosted(p_session_id uuid, p_game jsonb) returns boolean language sql stable security definer set search_path = public, extensions
as $$ select exists (select 1 from (select created_by as user_id from public.sessions where id = p_session_id
                                    union select user_id from public.session_organisers where session_id = p_session_id) o
                      where public.app_playo_hosting(o.user_id, p_game)) $$;
revoke execute on function public.app_court_key(text), public.app_court_label(text), public.app_playo_hosting(uuid, jsonb), public.app_session_hosted(uuid, jsonb) from public, anon, authenticated;

alter table public.session_history drop constraint session_history_action_check;
alter table public.session_history add constraint session_history_action_check check (action in ('session_created','session_updated','player_added','player_removed','match_added','match_edited','match_deleted','session_closed','session_reopened','organiser_added','organiser_removed','playo_unlinked'));

drop function public.save_playo(text, uuid, jsonb, jsonb);

CREATE OR REPLACE FUNCTION public.app_court_id(p_venue uuid, p_name text, p_user uuid, p_type text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_name text := public.app_clean_name(p_name);
  v_type smallint;
  v_id uuid;
  v_count int;
begin
  if v_name = '' then return null; end if;
  -- "Wooden Court 5" says the type; "5" is "Court 5"
  if coalesce(btrim(p_type), '') = '' then p_type := substring(lower(v_name) from 'wooden|synthetic'); end if;
  v_name := public.app_court_label(v_name);
  if p_venue is null or length(v_name) > 30 then raise exception 'invalid_input' using detail = 'court'; end if;
  if coalesce(btrim(p_type), '') <> '' then
    select id into v_type from public.court_types where lower(name) = lower(btrim(p_type));
    if v_type is null then raise exception 'invalid_input' using detail = 'court_type'; end if;
    select id into v_id from public.courts where venue_id = p_venue and public.app_court_key(name) = public.app_court_key(v_name) and court_type_id = v_type;
    if v_id is not null then return v_id; end if;
    -- a court without a type takes the first one given for it
    update public.courts set court_type_id = v_type
     where venue_id = p_venue and public.app_court_key(name) = public.app_court_key(v_name) and court_type_id is null returning id into v_id;
    if v_id is not null then return v_id; end if;
  else
    select id into v_id from public.courts where venue_id = p_venue and public.app_court_key(name) = public.app_court_key(v_name) and court_type_id is null;
    if v_id is not null then return v_id; end if;
    select count(*) into v_count from public.courts where venue_id = p_venue and public.app_court_key(name) = public.app_court_key(v_name);
    if v_count > 1 then raise exception 'invalid_input' using detail = 'court_which'; end if;
    select id into v_id from public.courts where venue_id = p_venue and public.app_court_key(name) = public.app_court_key(v_name);
    if v_id is not null then return v_id; end if;
  end if;
  insert into public.courts (venue_id, name, court_type_id, created_by) values (p_venue, v_name, v_type, p_user) on conflict do nothing;
  select id into v_id from public.courts where venue_id = p_venue and public.app_court_key(name) = public.app_court_key(v_name) and court_type_id is not distinct from v_type;
  return v_id;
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
  if exists (select 1 from public.courts where venue_id = v_venue and public.app_court_key(name) = public.app_court_key(v_name)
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
                       join jsonb_array_elements(v_want) w on public.app_court_key(c.name) = public.app_court_key(public.app_clean_name(w ->> 'name'))
                        and (coalesce(w ->> 'type', '') = '' or t.name is null or lower(t.name) = lower(w ->> 'type'))
                      where sc.session_id = s.id))
      -- closed before it began means cancelled; closed early ends then
      and not (s.status = 'closed' and s.closed_at <= s.starts_at)
      and s.starts_at < v_end
      and (case when s.status = 'closed' then least(s.closed_at, s.ends_at) else s.ends_at end) > v_start
  ), '[]'::jsonb);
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
              or (public.app_court_key(c.name) = public.app_court_key(x.e ->> 'name') and (t.name is null or x.e ->> 'type' is null or lower(t.name) = lower(x.e ->> 'type'))))
       order by (c.external_ids ->> 'playo' = x.e ->> 'id') desc nulls last, (lower(t.name) = lower(x.e ->> 'type')) desc nulls last
       limit 1) m on true;

  v_out := p_game || jsonb_build_object('players', v_players, 'courts', v_courts,
    'linked_users', (select coalesce(jsonb_agg(id), '[]'::jsonb) from public.users where active and external_ids ? 'playo'),
    'our_venue', (select name from public.venues where id = v_venue),
    'existing', (select s.id from public.sessions s
                  where s.external_ids ->> 'playo' = p_game ->> 'id' and not (s.status = 'closed' and s.closed_at <= s.starts_at)
                  order by s.created_at desc limit 1));
  -- who is asking, and whether a game linked elsewhere could be moved here
  v_out := v_out || jsonb_build_object(
    'me', (select jsonb_build_object('linked', external_ids ? 'playo', 'super', role = 'super_admin') from public.users where id = v_me),
    'can_take', coalesce((v_out ->> 'existing') is not null and (public.app_playo_hosting(v_me, p_game)
                  or exists (select 1 from public.users where id = v_me and (role = 'super_admin' or not external_ids ? 'playo')))
                and not public.app_session_hosted((v_out ->> 'existing')::uuid, p_game), false));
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

CREATE OR REPLACE FUNCTION public.save_playo(p_token text, p_session_id uuid, p_game jsonb, p_links jsonb DEFAULT '[]'::jsonb, p_take boolean DEFAULT false)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_me uuid := public.app_user_from_token(p_token);
  g public.sessions;
  v_venue_id text;
  v_court uuid;
  v_location text;
  v_super boolean;
  v_mine text;
  v_other uuid;
  r record;
  v_c jsonb;
  c_id constant text := '^[A-Za-z0-9_-]{1,40}$';
begin
  select * into g from public.sessions where id = p_session_id for update;
  if g.id is null then raise exception 'not_found'; end if;
  if not public.app_can(v_me, 'edit_sessions', p_session_id) then raise exception 'forbidden'; end if;
  if coalesce(p_game ->> 'id', '') !~ c_id then raise exception 'invalid_input' using detail = 'game'; end if;
  if coalesce(jsonb_array_length(p_links), 0) > 40 then raise exception 'invalid_input' using detail = 'players'; end if;

  -- only what the import function read from Playo counts; the caller's copy is just the game's id
  select game into p_game from public.playo_reads where user_id = v_me and game_id = p_game ->> 'id' and read_at > now() - interval '2 hours';
  if p_game is null then raise exception 'playo_unread'; end if;
  v_venue_id := p_game #>> '{venue,id}';
  v_location := p_game #>> '{venue,location}';
  select coalesce(jsonb_agg(l), '[]'::jsonb) into p_links from jsonb_array_elements(coalesce(p_links, '[]'::jsonb)) l
   where exists (select 1 from jsonb_array_elements(p_game -> 'players') x where x ->> 'id' = l ->> 'playo');

  select role = 'super_admin', external_ids ->> 'playo' into v_super, v_mine from public.users where id = v_me;
  if g.external_ids ->> 'playo' is distinct from p_game ->> 'id' then
    -- the importer has to be in the game: by their saved profile, or by saying which player they are
    if v_mine is null then
      select l ->> 'playo' into v_mine from jsonb_array_elements(p_links) l
       where l ->> 'user_id' = v_me::text
         and exists (select 1 from public.session_players p where p.session_id = p_session_id and p.user_id = v_me)
         and not exists (select 1 from public.users o where o.external_ids ->> 'playo' = l ->> 'playo')
       limit 1;
    end if;
    if not v_super and not exists (select 1 from jsonb_array_elements(p_game -> 'players') x where x ->> 'id' = v_mine) then
      raise exception 'playo_not_in_game';
    end if;
    -- the host or co-host may move a game that someone else linked
    for v_other in select id from public.sessions where id <> p_session_id and external_ids ->> 'playo' = p_game ->> 'id'
                      and not (status = 'closed' and closed_at <= starts_at) for update loop
      if not p_take or public.app_session_hosted(v_other, p_game)
         or not (v_super or exists (select 1 from jsonb_array_elements(p_game -> 'players') x where x ->> 'id' = v_mine and (x ->> 'host')::boolean)) then
        raise exception 'invalid_input' using detail = 'game_taken';
      end if;
      update public.sessions set external_ids = external_ids - 'playo' where id = v_other;
      update public.session_courts set locked = false where session_id = v_other;
      perform public.app_write_version(v_other, 'playo_unlinked', v_me, '{}'::jsonb);
    end loop;
  end if;

  update public.sessions set external_ids = external_ids || jsonb_build_object('playo', p_game ->> 'id')
   where id = p_session_id and not external_ids ? 'playo';

  if exists (select 1 from public.sessions where id = p_session_id and external_ids ->> 'playo' is distinct from p_game ->> 'id') then
    raise exception 'invalid_input' using detail = 'game';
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
            or (public.app_court_key(c.name) = public.app_court_key(v_c ->> 'name') and (t.name is null or v_c ->> 'type' is null or lower(t.name) = lower(v_c ->> 'type'))))
     order by (c.external_ids ->> 'playo' = v_c ->> 'id') desc nulls last limit 1;
    if v_court is null then continue; end if;
    update public.session_courts set locked = true where session_id = p_session_id and court_id = v_court;
    update public.courts c set court_type_id = t.id from public.court_types t
     where c.id = v_court and c.court_type_id is null and lower(t.name) = lower(v_c ->> 'type')
       and not exists (select 1 from public.courts o where o.venue_id = c.venue_id and public.app_court_key(o.name) = public.app_court_key(c.name) and o.court_type_id = t.id);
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

grant execute on function public.save_playo(text, uuid, jsonb, jsonb, boolean) to anon, authenticated;
notify pgrst, 'reload schema';
