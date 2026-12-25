-- Import a session from a Playo game. The page is read by the playo-import function; these match it to our records.
alter table public.sessions add column external_ids jsonb not null default '{}' check (jsonb_typeof(external_ids) = 'object');

-- With nothing else given, only checks that the caller may import (before anything is fetched).
-- With p_game: adds our users, venue and court. With p_session_id: what a refresh would change.
create or replace function public.playo_resolve(p_token text, p_game jsonb default null, p_session_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path = public, extensions
as $$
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
    select id into v_court from public.courts
     where venue_id = v_venue and (external_ids ->> 'playo' = p_game #>> '{court,id}' or lower(name) = lower(p_game #>> '{court,name}'))
     order by (external_ids ->> 'playo' = p_game #>> '{court,id}') desc nulls last limit 1;
  end if;
  -- "blocked": the ID belongs to a deactivated account, so it can't be linked to anyone else
  select coalesce(jsonb_agg(e || jsonb_build_object('user_id', case when u.active then u.id end, 'blocked', coalesce(not u.active, false)) order by ord), '[]'::jsonb) into v_players
    from jsonb_array_elements(p_game -> 'players') with ordinality t(e, ord)
    left join public.users u on u.external_ids ->> 'playo' = e ->> 'id';

  v_out := p_game || jsonb_build_object('players', v_players,
    'linked_users', (select coalesce(jsonb_agg(id), '[]'::jsonb) from public.users where active and external_ids ? 'playo'),
    'our_venue', (select name from public.venues where id = v_venue),
    'our_court', (select name from public.courts where id = v_court),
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
end $$;

-- Remember which game, venue, court and players a session came from. Only ever fills what is empty.
create or replace function public.save_playo(p_token text, p_session_id uuid, p_game jsonb, p_links jsonb default '[]')
returns void language plpgsql security definer set search_path = public, extensions
as $$
declare
  v_me uuid := public.app_user_from_token(p_token);
  g public.sessions;
  v_venue_id text := p_game #>> '{venue,id}';
  v_court_id text := p_game #>> '{court,id}';
  v_location text := p_game #>> '{venue,location}';
  r record;
  c_id constant text := '^[A-Za-z0-9_-]{1,40}$';
begin
  select * into g from public.sessions where id = p_session_id for update;
  if g.id is null then raise exception 'not_found'; end if;
  if not public.app_can(v_me, 'edit_sessions', p_session_id) then raise exception 'forbidden'; end if;
  if coalesce(p_game ->> 'id', '') !~ c_id then raise exception 'invalid_input' using detail = 'game'; end if;
  if coalesce(jsonb_array_length(p_links), 0) > 40 then raise exception 'invalid_input' using detail = 'players'; end if;

  update public.sessions set external_ids = external_ids || jsonb_build_object('playo', p_game ->> 'id')
   where id = p_session_id and not external_ids ? 'playo';

  if v_venue_id ~ c_id and g.venue_id is not null then
    update public.venues v set external_ids = v.external_ids || jsonb_build_object('playo', v_venue_id)
     where v.id = g.venue_id and not v.external_ids ? 'playo'
       and not exists (select 1 from public.venues o where o.external_ids ->> 'playo' = v_venue_id);
    if v_location is not null then
      update public.venues set location = public.app_location(v_location) where id = g.venue_id and location is null;
    end if;
  end if;
  if v_court_id ~ c_id and g.court_id is not null then
    update public.courts c set external_ids = c.external_ids || jsonb_build_object('playo', v_court_id)
     where c.id = g.court_id and not c.external_ids ? 'playo'
       and not exists (select 1 from public.courts o where o.external_ids ->> 'playo' = v_court_id);
    update public.courts set court_type_id = (select id from public.court_types where lower(name) = lower(p_game #>> '{court,type}'))
     where id = g.court_id and court_type_id is null;
  end if;

  for r in select e ->> 'playo' as pid, (e ->> 'user_id')::uuid as uid from jsonb_array_elements(coalesce(p_links, '[]')) e loop
    if r.pid ~ c_id then
      update public.users u set external_ids = u.external_ids || jsonb_build_object('playo', r.pid)
       where u.id = r.uid and not u.external_ids ? 'playo'
         and exists (select 1 from public.session_players p where p.session_id = p_session_id and p.user_id = u.id)
         and not exists (select 1 from public.users o where o.external_ids ->> 'playo' = r.pid);
    end if;
  end loop;
end $$;

grant execute on function public.playo_resolve(text, jsonb, uuid) to anon, authenticated;
grant execute on function public.save_playo(text, uuid, jsonb, jsonb) to anon, authenticated;

CREATE OR REPLACE FUNCTION public.app_session_payload(p_session_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  s jsonb := public.app_session_snapshot(p_session_id);
  g public.sessions;
  v_ended boolean;
  v_admins jsonb;
  v_players jsonb;
begin
  if s is null then raise exception 'not_found'; end if;
  select * into g from public.sessions where id = p_session_id;
  v_ended := g.status = 'closed' or now() >= g.ends_at;

  s := jsonb_set(s, '{session,is_live}', to_jsonb(g.status = 'open' and g.starts_at <= now() and g.expires_at > now()));
  s := jsonb_set(s, '{session,is_upcoming}', to_jsonb(g.status = 'open' and g.starts_at > now()));
  s := jsonb_set(s, '{session,in_grace}', to_jsonb(g.status = 'open' and now() >= g.ends_at and now() < g.expires_at));
  s := jsonb_set(s, '{session,backdated}', to_jsonb(g.backdated));

  select coalesce(jsonb_agg(jsonb_build_object('user_id', x.id, 'name', x.display_name, 'owner', x.ord = 0) order by x.ord, lower(x.display_name)), '[]'::jsonb)
    into v_admins
  from (
    select u.id, u.display_name, 0 as ord from public.users u where u.id = g.created_by
    union
    select u.id, u.display_name, 1 from public.users u
      join public.session_players gp on gp.user_id = u.id and gp.session_id = p_session_id
     where u.active and u.role in ('admin', 'super_admin') and u.id is distinct from g.created_by
    union
    select u.id, u.display_name, 2 from public.users u
     where u.active and u.role = 'super_admin' and u.id is distinct from g.created_by
       and not exists (select 1 from public.session_players gp where gp.session_id = p_session_id and gp.user_id = u.id)
  ) x;
  s := jsonb_set(s, '{session,admins}', v_admins);
  if g.external_ids ? 'playo' then s := jsonb_set(s, '{session,playo}', 'true'::jsonb); end if;
  -- set only when the session was closed before its planned end
  if g.status = 'closed' and g.closed_at < g.ends_at then
    s := jsonb_set(s, '{session,ended_at}', to_jsonb(g.closed_at));
  end if;

  select coalesce(jsonb_agg(
    jsonb_build_object('user_id', gp.user_id, 'name', gp.display_name,
      'here', (not v_ended) and exists (select 1 from public.session_presence pr
                      where pr.session_id = gp.session_id and pr.user_id = gp.user_id and pr.end_at is null),
      'attended', exists (select 1 from public.session_presence pr
                      where pr.session_id = gp.session_id and pr.user_id = gp.user_id),
      'no_show', (gp.no_show or (v_ended and not g.backdated and not exists (select 1 from public.session_presence pr
                                  where pr.session_id = gp.session_id and pr.user_id = gp.user_id))))
    order by gp.display_name, gp.id), '[]'::jsonb) into v_players
  from public.session_players gp where gp.session_id = p_session_id;
  s := jsonb_set(s, '{players}', v_players);

  return s || jsonb_build_object('standings', public.app_standings(s));
end $function$;

CREATE OR REPLACE FUNCTION public.app_public_payload(p jsonb)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'extensions'
AS $function$
  select jsonb_build_object(
    'session', jsonb_set((p->'session') - 'created_by' - 'venue_location' - 'playo', '{admins}',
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
notify pgrst, 'reload schema';
