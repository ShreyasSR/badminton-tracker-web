-- A link to another app made by someone else is unconfirmed until its owner accepts or removes it.
alter table public.users add column external_unconfirmed text[] not null default '{}';
alter table public.users add column external_rejected jsonb not null default '{}';
-- links made before this were matched by name
update public.users set external_unconfirmed = array['playo'] where external_ids ? 'playo';

create function public.app_unlink(p_user uuid, p_app text) returns void language sql security definer set search_path = public, extensions
as $$
  update public.users
     set external_rejected = jsonb_set(external_rejected, array[p_app], coalesce(external_rejected -> p_app, '[]'::jsonb) || jsonb_build_array(external_ids ->> p_app)),
         external_ids = external_ids - p_app,
         external_unconfirmed = array_remove(external_unconfirmed, p_app)
   where id = p_user and external_ids ? p_app;
$$;
revoke execute on function public.app_unlink(uuid, text) from public, anon, authenticated;

create function public.answer_link(p_token text, p_app text, p_accept boolean) returns jsonb
language plpgsql security definer set search_path = public, extensions
as $$
declare v_me uuid := public.app_user_from_token(p_token);
begin
  if coalesce(p_app, '') <> 'playo' or p_accept is null then raise exception 'invalid_input' using detail = 'app'; end if;
  if p_accept then update public.users set external_unconfirmed = array_remove(external_unconfirmed, p_app) where id = v_me;
  else perform public.app_unlink(v_me, p_app); end if;
  return public.app_user_payload(v_me);
end $$;

create function public.unlink_user_link(p_token text, p_user_id uuid, p_app text) returns jsonb
language plpgsql security definer set search_path = public, extensions
as $$
declare v_me uuid := public.app_user_from_token(p_token); u public.users;
begin
  if not public.app_bypasses_window(v_me) then raise exception 'forbidden'; end if;
  if coalesce(p_app, '') <> 'playo' then raise exception 'invalid_input' using detail = 'app'; end if;
  perform public.app_unlink(p_user_id, p_app);
  select * into u from public.users where id = p_user_id;
  if u.id is null then raise exception 'not_found'; end if;
  return public.app_user_json(u);
end $$;
grant execute on function public.answer_link(text, text, boolean) to anon, authenticated;
grant execute on function public.unlink_user_link(text, uuid, text) to anon, authenticated;

CREATE OR REPLACE FUNCTION public.app_user_payload(p_user_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
  select jsonb_build_object(
    'id', u.id,
    'username', u.username,
    'display_name', u.display_name,
    'role', u.role,
    'playo', case when u.external_ids ? 'playo' then jsonb_build_object('id', u.external_ids ->> 'playo', 'confirmed', not ('playo' = any(u.external_unconfirmed))) end,
    'must_change_passcode', u.must_change_passcode,
    'permissions', coalesce((
      select jsonb_agg(jsonb_build_object('permission', rp.permission, 'scope', rp.scope)
                       order by rp.permission, rp.scope)
      from public.role_permissions rp where rp.role = u.role), '[]'::jsonb)
  )
  from public.users u where u.id = p_user_id;
$function$;

CREATE OR REPLACE FUNCTION public.app_user_json(u users)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  select jsonb_build_object('id', u.id, 'username', u.username, 'display_name', u.display_name,
                            'role', u.role, 'active', u.active, 'created_at', u.created_at,
                            'playo', case when not u.external_ids ? 'playo' then null when 'playo' = any(u.external_unconfirmed) then 'unconfirmed' else 'confirmed' end);
$function$;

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
    select id into v_court from public.courts
     where venue_id = v_venue and (external_ids ->> 'playo' = p_game #>> '{court,id}' or lower(name) = lower(p_game #>> '{court,name}'))
     order by (external_ids ->> 'playo' = p_game #>> '{court,id}') desc nulls last limit 1;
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
notify pgrst, 'reload schema';
