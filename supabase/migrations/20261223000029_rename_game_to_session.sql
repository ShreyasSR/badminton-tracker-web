-- Terminology: game -> session everywhere. The old login table `sessions` becomes `login_sessions`.
-- Generated from the live definitions on 2026-12-23. Release together with the matching frontend and Edge Function.
set local check_function_bodies = off;

drop function add_match(text,uuid,uuid[],uuid[],integer,integer,integer,text);
drop function adjust_score(text,uuid,text,integer);
drop function app_attendance(uuid);
drop function app_auto_close_games();
drop function app_can(uuid,text,uuid);
drop function app_finalize_presence(uuid);
drop function app_game_for_presence(uuid,uuid);
drop function app_game_for_write(uuid,uuid,text,integer);
drop function app_game_payload(uuid);
drop function app_game_snapshot(uuid);
drop function app_public_payload(jsonb);
drop function app_set_match_players(uuid,uuid,uuid[],uuid[]);
drop function app_user_from_token(text);
drop function app_validate_match(uuid,uuid[],uuid[],integer,integer,text);
drop function app_write_version(uuid,text,uuid,jsonb);
drop function change_passcode(text,text,text);
drop function check_in(text,uuid,uuid[]);
drop function check_out(text,uuid,uuid[]);
drop function close_game(text,uuid,integer);
drop function create_game(text,text,uuid[],timestamp with time zone,timestamp with time zone);
drop function delete_game(text,uuid);
drop function delete_match(text,uuid,integer);
drop function edit_match(text,uuid,uuid[],uuid[],integer,integer,integer,text);
drop function get_attendance(text,uuid);
drop function get_game_history(text,uuid);
drop function get_game_version(text,uuid,integer);
drop function get_game(uuid,text);
drop function get_live_games(text);
drop function list_players(text);
drop function login(text,text);
drop function logout(text);
drop function mark_no_show(text,uuid,uuid[],boolean);
drop function my_games(text);
drop function rename_game(text,uuid,text);
drop function reopen_game(text,uuid,integer);
drop function reset_passcode(text,uuid,text);
drop function save_presence(text,uuid,uuid,jsonb);
drop function set_game_players(text,uuid,uuid[],integer);
drop function set_match_status(text,uuid,text,integer);
drop function update_game(text,uuid,text,integer,timestamp with time zone);
drop function update_user(text,uuid,text,text,boolean);
drop function voice_begin(text,uuid);
drop function voice_record(text,uuid,text,integer);

alter table public.sessions rename to login_sessions;
alter table public.login_sessions rename constraint sessions_pkey to login_sessions_pkey;
alter table public.login_sessions rename constraint sessions_user_id_fkey to login_sessions_user_id_fkey;
alter index public.sessions_user_idx rename to login_sessions_user_idx;
alter table public.games rename to sessions;
alter table public.game_history rename to session_history;
alter table public.game_players rename to session_players;
alter table public.game_presence rename to session_presence;
alter table public.session_history rename column game_id to session_id;
alter table public.session_players rename column game_id to session_id;
alter table public.session_presence rename column game_id to session_id;
alter table public.matches rename column game_id to session_id;
alter table public.voice_log rename column game_id to session_id;
alter table public.session_history rename constraint game_history_action_check to session_history_action_check;
alter table public.session_history rename constraint game_history_actor_id_fkey to session_history_actor_id_fkey;
alter table public.session_history rename constraint game_history_game_id_fkey to session_history_session_id_fkey;
alter table public.session_history rename constraint game_history_game_id_version_key to session_history_session_id_version_key;
alter table public.session_history rename constraint game_history_pkey to session_history_pkey;
alter table public.session_players rename constraint game_players_game_id_fkey to session_players_session_id_fkey;
alter table public.session_players rename constraint game_players_game_user_key to session_players_session_user_key;
alter table public.session_players rename constraint game_players_no_show_by_fkey to session_players_no_show_by_fkey;
alter table public.session_players rename constraint game_players_pkey to session_players_pkey;
alter table public.session_players rename constraint game_players_user_id_fkey to session_players_user_id_fkey;
alter table public.session_presence rename constraint game_presence_check to session_presence_check;
alter table public.session_presence rename constraint game_presence_created_by_fkey to session_presence_created_by_fkey;
alter table public.session_presence rename constraint game_presence_game_id_fkey to session_presence_session_id_fkey;
alter table public.session_presence rename constraint game_presence_pkey to session_presence_pkey;
alter table public.session_presence rename constraint game_presence_updated_by_fkey to session_presence_updated_by_fkey;
alter table public.session_presence rename constraint game_presence_user_id_fkey to session_presence_user_id_fkey;
alter table public.sessions rename constraint games_created_by_fkey to sessions_created_by_fkey;
alter table public.sessions rename constraint games_ends_after_start to sessions_ends_after_start;
alter table public.sessions rename constraint games_pkey to sessions_pkey;
alter table public.sessions rename constraint games_status_check to sessions_status_check;
alter table public.sessions rename constraint games_title_check to sessions_title_check;
alter table public.matches rename constraint matches_game_id_fkey to matches_session_id_fkey;
alter table public.voice_log rename constraint voice_log_game_id_fkey to voice_log_session_id_fkey;
alter index public.game_players_user_idx rename to session_players_user_idx;
alter index public.game_presence_lookup_idx rename to session_presence_lookup_idx;
alter index public.games_created_by_idx rename to sessions_created_by_idx;
alter index public.games_live_idx rename to sessions_live_idx;
alter index public.matches_game_idx rename to matches_session_idx;
alter index public.voice_log_game_idx rename to voice_log_session_idx;
alter sequence public.game_history_id_seq rename to session_history_id_seq;
alter sequence public.game_players_id_seq rename to session_players_id_seq;
alter sequence public.game_presence_id_seq rename to session_presence_id_seq;
alter function game_history_append_only() rename to session_history_append_only;
alter trigger game_history_no_update on public.session_history rename to session_history_no_update;
alter trigger game_history_no_delete on public.session_history rename to session_history_no_delete;

-- stored history (append-only trigger paused for this one-off rewrite)
alter table public.session_history disable trigger user;
alter table public.session_history drop constraint session_history_action_check;
update public.session_history set action = replace(action, 'game', 'session') where action like '%game%';
update public.session_history set changes = (changes - 'game') || jsonb_build_object('session', changes->'game') where jsonb_typeof(changes) = 'object' and changes ? 'game';
update public.session_history set snapshot = (snapshot - 'game') || jsonb_build_object('session', snapshot->'game') where jsonb_typeof(snapshot) = 'object' and snapshot ? 'game';
alter table public.session_history add constraint session_history_action_check CHECK ((action = ANY (ARRAY['session_created'::text, 'session_updated'::text, 'player_added'::text, 'player_removed'::text, 'match_added'::text, 'match_edited'::text, 'match_deleted'::text, 'session_closed'::text, 'session_reopened'::text])));
alter table public.session_history enable trigger user;

-- permissions
insert into public.permissions (key, description) values ('add_sessions', 'Create sessions');
update public.role_permissions set permission = 'add_sessions' where permission = 'add_games';
delete from public.permissions where key = 'add_games';
update public.permissions set description = 'Add matches to a session' where key = 'add_matches';
insert into public.permissions (key, description) values ('backdate_sessions', 'Create sessions that already happened (past start and end time)');
update public.role_permissions set permission = 'backdate_sessions' where permission = 'backdate_games';
delete from public.permissions where key = 'backdate_games';
insert into public.permissions (key, description) values ('close_sessions', 'Close sessions');
update public.role_permissions set permission = 'close_sessions' where permission = 'close_games';
delete from public.permissions where key = 'close_games';
insert into public.permissions (key, description) values ('delete_sessions', 'Delete sessions');
update public.role_permissions set permission = 'delete_sessions' where permission = 'delete_games';
delete from public.permissions where key = 'delete_games';
update public.permissions set description = 'Delete matches from a session' where key = 'delete_matches';
insert into public.permissions (key, description) values ('edit_sessions', 'Edit session title and participants');
update public.role_permissions set permission = 'edit_sessions' where permission = 'edit_games';
delete from public.permissions where key = 'edit_games';
update public.permissions set description = 'Edit matches in a session' where key = 'edit_matches';
insert into public.permissions (key, description) values ('schedule_sessions', 'Create sessions that start in the future (up to 7 days ahead)');
update public.role_permissions set permission = 'schedule_sessions' where permission = 'schedule_games';
delete from public.permissions where key = 'schedule_games';
insert into public.permissions (key, description) values ('view_sessions', 'View finished sessions');
update public.role_permissions set permission = 'view_sessions' where permission = 'view_games';
delete from public.permissions where key = 'view_games';
update public.permissions set description = 'View a session''s version history' where key = 'view_history';

-- functions
CREATE OR REPLACE FUNCTION public.add_match(p_token text, p_session_id uuid, p_team_a uuid[], p_team_b uuid[], p_score_a integer, p_score_b integer, p_expected_version integer, p_status text DEFAULT 'completed'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_me uuid := public.app_user_from_token(p_token);
  v_match uuid;
  v_sa int := p_score_a;
  v_sb int := p_score_b;
  g public.sessions;
begin
  g := public.app_session_for_write(v_me, p_session_id, 'add_matches', p_expected_version);
  if p_status = 'scheduled' then v_sa := 0; v_sb := 0; end if;
  perform public.app_validate_match(p_session_id, p_team_a, p_team_b, v_sa, v_sb, p_status);
  insert into public.matches (session_id, score_a, score_b, status, created_by, updated_by)
  values (p_session_id, v_sa, v_sb, p_status, v_me, v_me) returning id into v_match;
  perform public.app_set_match_players(v_match, p_session_id, p_team_a, p_team_b);
  perform public.app_write_version(p_session_id, 'match_added', v_me,
    jsonb_build_object('after', public.app_match_json(v_match)));
  return public.app_session_payload(p_session_id);
end $function$;

revoke all on function public.add_match(text,uuid,uuid[],uuid[],integer,integer,integer,text) from public, anon, authenticated, service_role;
grant execute on function public.add_match(text,uuid,uuid[],uuid[],integer,integer,integer,text) to anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.adjust_score(p_token text, p_match_id uuid, p_side text, p_delta integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_me uuid := public.app_user_from_token(p_token);
  m public.matches;
  g public.sessions;
  r record;
begin
  select * into m from public.matches where id = p_match_id;
  if m.id is null then raise exception 'not_found'; end if;
  select * into g from public.sessions where id = m.session_id;
  if not public.app_can(v_me, 'score_matches', m.session_id) then raise exception 'forbidden'; end if;
  if p_side is null or p_side not in ('a', 'b') then raise exception 'invalid_input' using detail = 'side'; end if;
  if p_delta is null or p_delta not in (-1, 1) then raise exception 'invalid_input' using detail = 'delta'; end if;
  if not public.app_bypasses_window(v_me) then
    if g.status = 'closed' then raise exception 'session_closed'; end if;
    if g.starts_at > now() then raise exception 'not_started'; end if;
    if g.expires_at <= now() then raise exception 'window_expired'; end if;
  end if;
  if m.status <> 'live' then raise exception 'invalid_input' using detail = 'match_not_live'; end if;

  update public.matches set
    score_a = case when p_side = 'a' then greatest(0, least(50, score_a + p_delta)) else score_a end,
    score_b = case when p_side = 'b' then greatest(0, least(50, score_b + p_delta)) else score_b end
  where id = p_match_id and status = 'live'
  returning score_a, score_b into r;
  if r.score_a is null then raise exception 'invalid_input' using detail = 'match_not_live'; end if;
  return jsonb_build_object('score_a', r.score_a, 'score_b', r.score_b);
end $function$;

revoke all on function public.adjust_score(text,uuid,text,integer) from public, anon, authenticated, service_role;
grant execute on function public.adjust_score(text,uuid,text,integer) to anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.app_attendance(p_session_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  g public.sessions;
  v_end timestamptz;
  v_elapsed numeric;
  v_total int;
  v_ended boolean;
begin
  select * into g from public.sessions where id = p_session_id;
  v_ended := g.status = 'closed' or now() >= g.ends_at;
  v_end := least(now(), g.ends_at, coalesce(g.closed_at, g.ends_at));
  v_elapsed := greatest(0, extract(epoch from (v_end - g.starts_at)));
  select count(*) into v_total from public.matches where session_id = p_session_id and status = 'completed';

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
          exists (select 1 from public.session_presence pr
                  where pr.session_id = gp.session_id and pr.user_id = gp.user_id and pr.end_at is null) as open_batch,
          (select count(*) from public.session_presence pr where pr.session_id = gp.session_id and pr.user_id = gp.user_id) as nbatches,
          coalesce((select sum(greatest(0, extract(epoch from
                      (least(coalesce(pr.end_at, v_end), v_end) - greatest(pr.start_at, g.starts_at)))))
                    from public.session_presence pr
                    where pr.session_id = gp.session_id and pr.user_id = gp.user_id), 0) as present,
          (select count(distinct mp.match_id) from public.match_players mp
             join public.matches m on m.id = mp.match_id
           where m.session_id = gp.session_id and m.status = 'completed' and mp.user_id = gp.user_id)::int as played,
          coalesce((select jsonb_agg(jsonb_build_object('start', pr.start_at,
                                                         'end', coalesce(pr.end_at, case when v_ended then v_end end))
                                     order by pr.start_at)
                    from public.session_presence pr
                    where pr.session_id = gp.session_id and pr.user_id = gp.user_id), '[]'::jsonb) as batches
        from public.session_players gp where gp.session_id = p_session_id
      ) x), '[]'::jsonb));
end $function$;

revoke all on function public.app_attendance(uuid) from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.app_auto_close_sessions()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  r record;
  n integer := 0;
begin
  for r in select id from public.sessions
            where status = 'open' and now() >= expires_at + interval '30 minutes'
            for update skip locked loop
    update public.sessions set status = 'closed', closed_at = expires_at + interval '30 minutes' where id = r.id;
    perform public.app_finalize_presence(r.id);
    perform public.app_write_version(r.id, 'session_closed', null,
      jsonb_build_object('before', jsonb_build_object('status', 'open'),
                         'after', jsonb_build_object('status', 'closed', 'auto', true)));
    n := n + 1;
  end loop;
  return n;
end $function$;

revoke all on function public.app_auto_close_sessions() from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.app_can(p_user_id uuid, p_permission text, p_session_id uuid DEFAULT NULL::uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
  select exists (
    select 1
    from public.users u
    join public.role_permissions rp on rp.role = u.role and rp.permission = p_permission
    where u.id = p_user_id
      and u.active
      and (
        rp.scope = 'all'
        or (rp.scope = 'own' and p_session_id is not null and exists (
              select 1 from public.sessions g where g.id = p_session_id and g.created_by = u.id))
        or (rp.scope = 'participant' and p_session_id is not null and exists (
              select 1 from public.session_players gp where gp.session_id = p_session_id and gp.user_id = u.id))
      )
  );
$function$;

revoke all on function public.app_can(uuid,text,uuid) from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.app_finalize_presence(p_session_id uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
  update public.session_presence pr
     set end_at = greatest(least(clock_timestamp(), g.ends_at), pr.start_at + interval '1 second'), updated_at = now()
    from public.sessions g
   where g.id = pr.session_id and pr.session_id = p_session_id and pr.end_at is null;
$function$;

revoke all on function public.app_finalize_presence(uuid) from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.app_session_for_presence(p_user uuid, p_session_id uuid)
 RETURNS sessions
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare g public.sessions;
begin
  select * into g from public.sessions where id = p_session_id for update;
  if g.id is null then raise exception 'not_found'; end if;
  if not public.app_can(p_user, 'manage_presence', p_session_id) then raise exception 'forbidden'; end if;
  if not public.app_bypasses_window(p_user) then
    if g.status = 'closed' then raise exception 'session_closed'; end if;
    if g.expires_at <= now() then raise exception 'window_expired'; end if;
  end if;
  return g;
end $function$;

revoke all on function public.app_session_for_presence(uuid,uuid) from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.app_session_for_write(p_user uuid, p_session_id uuid, p_permission text, p_expected integer)
 RETURNS sessions
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare g public.sessions;
begin
  select * into g from public.sessions where id = p_session_id for update;
  if g.id is null then raise exception 'not_found'; end if;
  if not public.app_can(p_user, p_permission, p_session_id) then raise exception 'forbidden'; end if;
  if p_expected is null then raise exception 'invalid_input' using detail = 'expected_version'; end if;
  if not public.app_bypasses_window(p_user) then
    if g.status = 'closed' then raise exception 'session_closed'; end if;
    if g.starts_at > now() and p_permission in ('add_matches', 'edit_matches', 'delete_matches') then
      raise exception 'not_started';
    end if;
    if g.expires_at <= now() then raise exception 'window_expired'; end if;
  end if;
  if g.version <> p_expected then raise exception 'version_conflict'; end if;
  return g;
end $function$;

revoke all on function public.app_session_for_write(uuid,uuid,text,integer) from public, anon, authenticated, service_role;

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

revoke all on function public.app_session_payload(uuid) from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.app_session_snapshot(p_session_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
  select jsonb_build_object(
    'session', jsonb_build_object(
      'id', g.id, 'title', g.title, 'status', g.status, 'version', g.version,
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

revoke all on function public.app_session_snapshot(uuid) from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.app_public_payload(p jsonb)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'extensions'
AS $function$
  select jsonb_build_object(
    'session', jsonb_set((p->'session') - 'created_by', '{admins}',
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

revoke all on function public.app_public_payload(jsonb) from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.app_set_match_players(p_match_id uuid, p_session_id uuid, p_a uuid[], p_b uuid[])
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  delete from public.match_players where match_id = p_match_id;
  insert into public.match_players (match_id, slot, user_id, display_name, team)
  select p_match_id, t.ord::smallint, gp.user_id, gp.display_name, 'A'
  from unnest(p_a) with ordinality as t(uid, ord)
  join public.session_players gp on gp.session_id = p_session_id and gp.user_id = t.uid;
  insert into public.match_players (match_id, slot, user_id, display_name, team)
  select p_match_id, (t.ord + 2)::smallint, gp.user_id, gp.display_name, 'B'
  from unnest(p_b) with ordinality as t(uid, ord)
  join public.session_players gp on gp.session_id = p_session_id and gp.user_id = t.uid;
end $function$;

revoke all on function public.app_set_match_players(uuid,uuid,uuid[],uuid[]) from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.app_user_from_token(p_token text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_user uuid;
begin
  if p_token is null or length(p_token) < 20 then
    raise exception 'unauthenticated';
  end if;

  select s.user_id into v_user
  from public.login_sessions s
  join public.users u on u.id = s.user_id
  where s.token_hash = encode(digest(p_token, 'sha256'), 'hex')
    and s.expires_at > now()
    and u.active;

  if v_user is null then
    raise exception 'unauthenticated';
  end if;
  return v_user;
end $function$;

revoke all on function public.app_user_from_token(text) from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.app_validate_match(p_session_id uuid, p_a uuid[], p_b uuid[], p_sa integer, p_sb integer, p_status text)
 RETURNS void
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare v_all uuid[];
begin
  if p_status is null or p_status not in ('scheduled', 'live', 'completed') then
    raise exception 'invalid_input' using detail = 'status';
  end if;
  if p_a is null or p_b is null
     or cardinality(p_a) not between 1 and 2 or cardinality(p_b) not between 1 and 2 then
    raise exception 'invalid_input' using detail = 'teams';
  end if;
  v_all := p_a || p_b;
  if (select count(distinct x) from unnest(v_all) x) <> cardinality(v_all) or null = any(v_all) then
    raise exception 'invalid_input' using detail = 'teams';
  end if;
  if (select count(*) from public.session_players where session_id = p_session_id and user_id = any(v_all)) <> cardinality(v_all) then
    raise exception 'invalid_input' using detail = 'teams';
  end if;
  if p_sa is null or p_sb is null or p_sa < 0 or p_sb < 0 or p_sa > 50 or p_sb > 50
     or (p_status = 'completed' and p_sa = p_sb) then
    raise exception 'invalid_input' using detail = 'scores';
  end if;
end $function$;

revoke all on function public.app_validate_match(uuid,uuid[],uuid[],integer,integer,text) from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.app_write_version(p_session_id uuid, p_action text, p_actor uuid, p_changes jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare v int;
begin
  update public.sessions set version = version + 1 where id = p_session_id returning version into v;
  insert into public.session_history (session_id, version, action, actor_id, actor_name, changes, snapshot)
  values (p_session_id, v, p_action, p_actor,
          coalesce((select display_name from public.users where id = p_actor),
                   case when p_actor is null then 'System' else 'unknown' end),
          p_changes, public.app_session_snapshot(p_session_id));
end $function$;

revoke all on function public.app_write_version(uuid,text,uuid,jsonb) from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.change_passcode(p_token text, p_current text, p_new text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_id uuid := public.app_user_from_token(p_token);
  v_user public.users;
  v_fails int;
begin
  select * into v_user from public.users where id = v_id;

  select count(*) into v_fails from public.login_attempts
  where lower(username) = lower(v_user.username) and not success and at > now() - interval '10 minutes';
  if v_fails >= 5 then
    return jsonb_build_object('ok', false, 'error', 'locked_out');
  end if;

  if coalesce(p_current, '') = '' or v_user.passcode_hash <> crypt(p_current, v_user.passcode_hash) then
    insert into public.login_attempts (username, success) values (lower(v_user.username), false);
    return jsonb_build_object('ok', false, 'error', 'invalid_credentials');
  end if;

  perform public.app_check_passcode(p_new);
  if p_new = p_current then raise exception 'invalid_input' using detail = 'passcode'; end if;

  update public.users set passcode_hash = crypt(p_new, gen_salt('bf')) where id = v_id;
  delete from public.login_sessions
  where user_id = v_id and token_hash <> encode(digest(p_token, 'sha256'), 'hex');
  delete from public.login_attempts where lower(username) = lower(v_user.username) and not success;
  return jsonb_build_object('ok', true);
end $function$;

revoke all on function public.change_passcode(text,text,text) from public, anon, authenticated, service_role;
grant execute on function public.change_passcode(text,text,text) to anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.check_in(p_token text, p_session_id uuid, p_user_ids uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_me uuid := public.app_user_from_token(p_token);
  g public.sessions;
  v_ids uuid[];
begin
  g := public.app_session_for_presence(v_me, p_session_id);
  if g.status = 'closed' or now() >= g.ends_at then raise exception 'session_ended'; end if;
  if g.starts_at > now() and not public.app_bypasses_window(v_me) then raise exception 'not_started'; end if;
  select coalesce(array_agg(distinct x), '{}') into v_ids from unnest(coalesce(p_user_ids, '{}')) x where x is not null;
  if cardinality(v_ids) = 0
     or (select count(*) from public.session_players where session_id = p_session_id and user_id = any(v_ids)) <> cardinality(v_ids) then
    raise exception 'invalid_input' using detail = 'players';
  end if;

  insert into public.session_presence (session_id, user_id, display_name, start_at, created_by, updated_by)
  select p_session_id, gp.user_id, gp.display_name, clock_timestamp(), v_me, v_me
  from public.session_players gp
  where gp.session_id = p_session_id and gp.user_id = any(v_ids)
    and not exists (select 1 from public.session_presence pr
                    where pr.session_id = p_session_id and pr.user_id = gp.user_id and pr.end_at is null);
  update public.session_players set no_show = false, no_show_by = null, no_show_at = null
   where session_id = p_session_id and user_id = any(v_ids) and no_show;
  return public.app_attendance(p_session_id);
end $function$;

revoke all on function public.check_in(text,uuid,uuid[]) from public, anon, authenticated, service_role;
grant execute on function public.check_in(text,uuid,uuid[]) to anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.check_out(p_token text, p_session_id uuid, p_user_ids uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_me uuid := public.app_user_from_token(p_token);
  g public.sessions;
  v_ids uuid[];
begin
  g := public.app_session_for_presence(v_me, p_session_id);
  if g.status = 'closed' or now() >= g.ends_at then raise exception 'session_ended'; end if;
  select coalesce(array_agg(distinct x), '{}') into v_ids from unnest(coalesce(p_user_ids, '{}')) x where x is not null;
  if cardinality(v_ids) = 0 then raise exception 'invalid_input' using detail = 'players'; end if;
  update public.session_presence
     set end_at = greatest(clock_timestamp(), start_at + interval '1 second'), updated_by = v_me, updated_at = now()
   where session_id = p_session_id and user_id = any(v_ids) and end_at is null;
  return public.app_attendance(p_session_id);
end $function$;

revoke all on function public.check_out(text,uuid,uuid[]) from public, anon, authenticated, service_role;
grant execute on function public.check_out(text,uuid,uuid[]) to anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.close_session(p_token text, p_session_id uuid, p_expected_version integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_me uuid := public.app_user_from_token(p_token);
  g public.sessions;
begin
  g := public.app_session_for_write(v_me, p_session_id, 'close_sessions', p_expected_version);
  if g.status = 'closed' then raise exception 'session_closed'; end if;
  update public.sessions set status = 'closed', closed_at = now() where id = p_session_id;
  perform public.app_finalize_presence(p_session_id);
  perform public.app_write_version(p_session_id, 'session_closed', v_me,
    jsonb_build_object('before', jsonb_build_object('status', 'open'), 'after', jsonb_build_object('status', 'closed')));
  return public.app_session_payload(p_session_id);
end $function$;

revoke all on function public.close_session(text,uuid,integer) from public, anon, authenticated, service_role;
grant execute on function public.close_session(text,uuid,integer) to anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.create_session(p_token text, p_title text, p_player_ids uuid[], p_starts_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_ends_at timestamp with time zone DEFAULT NULL::timestamp with time zone)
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
  if length(v_title) not between 1 and 60 then raise exception 'invalid_input' using detail = 'title'; end if;
  select coalesce(array_agg(distinct x), '{}') into v_ids from unnest(coalesce(p_player_ids, '{}')) x where x is not null;
  if cardinality(v_ids) not between 2 and 30
     or (select count(*) from public.users where id = any(v_ids) and active) <> cardinality(v_ids) then
    raise exception 'invalid_input' using detail = 'players';
  end if;

  insert into public.sessions (title, created_by, version, starts_at, ends_at, expires_at, backdated)
  values (v_title, v_me, 0, v_start, v_end, v_expires, v_back) returning id into v_session;
  insert into public.session_players (session_id, user_id, display_name)
  select v_session, u.id, u.display_name from public.users u where u.id = any(v_ids);

  if v_back then
    insert into public.session_presence (session_id, user_id, display_name, start_at, end_at, created_by, updated_by)
    select v_session, gp.user_id, gp.display_name, v_start, v_end, v_me, v_me from public.session_players gp where gp.session_id = v_session;
  end if;

  perform public.app_write_version(v_session, 'session_created', v_me, jsonb_build_object(
    'after', jsonb_build_object('title', v_title, 'starts_at', v_start, 'ends_at', v_end, 'backdated', v_back,
      'players', (select jsonb_agg(display_name order by display_name) from public.session_players where session_id = v_session))));
  return public.app_session_payload(v_session);
end $function$;

revoke all on function public.create_session(text,text,uuid[],timestamp with time zone,timestamp with time zone) from public, anon, authenticated, service_role;
grant execute on function public.create_session(text,text,uuid[],timestamp with time zone,timestamp with time zone) to anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.delete_session(p_token text, p_session_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare v_me uuid := public.app_user_from_token(p_token);
begin
  if not exists (select 1 from public.sessions where id = p_session_id) then raise exception 'not_found'; end if;
  if not public.app_can(v_me, 'delete_sessions', p_session_id) then raise exception 'forbidden'; end if;
  delete from public.sessions where id = p_session_id;
end $function$;

revoke all on function public.delete_session(text,uuid) from public, anon, authenticated, service_role;
grant execute on function public.delete_session(text,uuid) to anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.delete_match(p_token text, p_match_id uuid, p_expected_version integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_me uuid := public.app_user_from_token(p_token);
  v_session uuid;
  v_before jsonb;
  g public.sessions;
begin
  select session_id into v_session from public.matches where id = p_match_id;
  if v_session is null then raise exception 'not_found'; end if;
  g := public.app_session_for_write(v_me, v_session, 'delete_matches', p_expected_version);
  v_before := public.app_match_json(p_match_id);
  delete from public.matches where id = p_match_id;
  perform public.app_write_version(v_session, 'match_deleted', v_me, jsonb_build_object('before', v_before));
  return public.app_session_payload(v_session);
end $function$;

revoke all on function public.delete_match(text,uuid,integer) from public, anon, authenticated, service_role;
grant execute on function public.delete_match(text,uuid,integer) to anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.edit_match(p_token text, p_match_id uuid, p_team_a uuid[], p_team_b uuid[], p_score_a integer, p_score_b integer, p_expected_version integer, p_status text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_me uuid := public.app_user_from_token(p_token);
  v_session uuid;
  v_before jsonb;
  v_status text;
  v_sa int := p_score_a;
  v_sb int := p_score_b;
  g public.sessions;
begin
  select session_id, status into v_session, v_status from public.matches where id = p_match_id;
  if v_session is null then raise exception 'not_found'; end if;
  g := public.app_session_for_write(v_me, v_session, 'edit_matches', p_expected_version);
  v_status := coalesce(p_status, v_status);
  if v_status = 'scheduled' then v_sa := 0; v_sb := 0; end if;
  perform public.app_validate_match(v_session, p_team_a, p_team_b, v_sa, v_sb, v_status);
  v_before := public.app_match_json(p_match_id);
  update public.matches set score_a = v_sa, score_b = v_sb, status = v_status,
         updated_by = v_me, updated_at = clock_timestamp()
  where id = p_match_id;
  perform public.app_set_match_players(p_match_id, v_session, p_team_a, p_team_b);
  perform public.app_write_version(v_session, 'match_edited', v_me,
    jsonb_build_object('before', v_before, 'after', public.app_match_json(p_match_id)));
  return public.app_session_payload(v_session);
end $function$;

revoke all on function public.edit_match(text,uuid,uuid[],uuid[],integer,integer,integer,text) from public, anon, authenticated, service_role;
grant execute on function public.edit_match(text,uuid,uuid[],uuid[],integer,integer,integer,text) to anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.session_history_append_only()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
begin
  if tg_op = 'UPDATE' then
    raise exception 'session_history is append-only';
  end if;
  -- DELETE is only allowed as a cascade from deleting the session itself.
  if tg_op = 'DELETE' and exists (select 1 from public.sessions where id = old.session_id) then
    raise exception 'session_history is append-only';
  end if;
  return old;
end $function$;


CREATE OR REPLACE FUNCTION public.get_attendance(p_token text, p_session_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare v_me uuid := public.app_user_from_token(p_token);
begin
  if not exists (select 1 from public.sessions where id = p_session_id) then raise exception 'not_found'; end if;
  if not public.app_can(v_me, 'manage_presence', p_session_id) then raise exception 'forbidden'; end if;
  return public.app_attendance(p_session_id);
end $function$;

revoke all on function public.get_attendance(text,uuid) from public, anon, authenticated, service_role;
grant execute on function public.get_attendance(text,uuid) to anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.get_session_history(p_token text, p_session_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare v_me uuid := public.app_user_from_token(p_token);
begin
  if not exists (select 1 from public.sessions where id = p_session_id) then raise exception 'not_found'; end if;
  if not public.app_can(v_me, 'view_history', p_session_id) then raise exception 'forbidden'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('version', h.version, 'action', h.action, 'actor_name', h.actor_name,
                                        'at', h.at, 'changes', h.changes) order by h.version desc)
    from public.session_history h where h.session_id = p_session_id), '[]'::jsonb);
end $function$;

revoke all on function public.get_session_history(text,uuid) from public, anon, authenticated, service_role;
grant execute on function public.get_session_history(text,uuid) to anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.get_session_version(p_token text, p_session_id uuid, p_version integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_me uuid := public.app_user_from_token(p_token);
  h public.session_history;
begin
  if not exists (select 1 from public.sessions where id = p_session_id) then raise exception 'not_found'; end if;
  if not public.app_can(v_me, 'view_history', p_session_id) then raise exception 'forbidden'; end if;
  select * into h from public.session_history where session_id = p_session_id and version = p_version;
  if h.id is null then raise exception 'not_found'; end if;
  return h.snapshot
      || jsonb_build_object('standings', public.app_standings(h.snapshot),
                            'version', h.version, 'action', h.action, 'actor_name', h.actor_name, 'at', h.at);
end $function$;

revoke all on function public.get_session_version(text,uuid,integer) from public, anon, authenticated, service_role;
grant execute on function public.get_session_version(text,uuid,integer) to anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.get_session(p_session_id uuid, p_token text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_me uuid;
  g public.sessions;
begin
  if p_token is not null then v_me := public.app_user_from_token(p_token); end if;
  select * into g from public.sessions where id = p_session_id;
  if g.id is null then raise exception 'not_found'; end if;
  if v_me is not null and public.app_can(v_me, 'view_sessions', p_session_id) then
    return public.app_session_payload(p_session_id);
  end if;
  if g.status = 'open' and g.expires_at > now() and not g.backdated then
    return public.app_public_payload(public.app_session_payload(p_session_id));
  end if;
  raise exception 'not_found';
end $function$;

revoke all on function public.get_session(uuid,text) from public, anon, authenticated, service_role;
grant execute on function public.get_session(uuid,text) to anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.get_live_sessions(p_token text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare v_me uuid;
begin
  if p_token is not null then v_me := public.app_user_from_token(p_token); end if;
  return coalesce((
    select jsonb_agg(
      case when v_me is not null and public.app_can(v_me, 'view_sessions', g.id)
           then public.app_session_payload(g.id)
           else public.app_public_payload(public.app_session_payload(g.id)) end
      order by g.created_at desc)
    from public.sessions g
    where g.status = 'open' and g.expires_at > now() and not g.backdated), '[]'::jsonb);
end $function$;

revoke all on function public.get_live_sessions(text) from public, anon, authenticated, service_role;
grant execute on function public.get_live_sessions(text) to anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.list_players(p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare v_me uuid := public.app_user_from_token(p_token);
begin
  if not public.app_can(v_me, 'add_sessions') then raise exception 'forbidden'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', u.id, 'display_name', u.display_name, 'username', u.username)
                                    order by lower(u.display_name))
                   from public.users u where u.active), '[]'::jsonb);
end $function$;

revoke all on function public.list_players(text) from public, anon, authenticated, service_role;
grant execute on function public.list_players(text) to anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.login(p_username text, p_passcode text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_user public.users;
  v_fails int;
  v_token text;
  v_username text := btrim(coalesce(p_username, ''));
begin
  if v_username = '' or coalesce(p_passcode, '') = '' then
    return jsonb_build_object('ok', false, 'error', 'invalid_credentials');
  end if;

  select count(*) into v_fails
  from public.login_attempts
  where lower(username) = lower(v_username) and not success and at > now() - interval '10 minutes';

  if v_fails >= 5 then
    return jsonb_build_object('ok', false, 'error', 'locked_out');
  end if;

  select * into v_user from public.users where lower(username) = lower(v_username);

  if v_user.id is null then
    -- Burn comparable time so unknown usernames are not distinguishable.
    perform crypt(p_passcode, gen_salt('bf'));
  end if;

  if v_user.id is null or not v_user.active or v_user.passcode_hash <> crypt(p_passcode, v_user.passcode_hash) then
    insert into public.login_attempts (username, success) values (lower(v_username), false);
    return jsonb_build_object('ok', false, 'error', 'invalid_credentials');
  end if;

  insert into public.login_attempts (username, success) values (lower(v_username), true);
  -- A successful login clears earlier failures from the lockout count.
  delete from public.login_attempts where lower(username) = lower(v_username) and not success;
  delete from public.login_sessions where expires_at < now();

  v_token := encode(gen_random_bytes(32), 'hex');
  insert into public.login_sessions (token_hash, user_id)
  values (encode(digest(v_token, 'sha256'), 'hex'), v_user.id);

  return jsonb_build_object('ok', true, 'token', v_token, 'user', public.app_user_payload(v_user.id));
end $function$;

revoke all on function public.login(text,text) from public, anon, authenticated, service_role;
grant execute on function public.login(text,text) to anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.logout(p_token text)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
  delete from public.login_sessions where token_hash = encode(digest(coalesce(p_token, ''), 'sha256'), 'hex');
$function$;

revoke all on function public.logout(text) from public, anon, authenticated, service_role;
grant execute on function public.logout(text) to anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.mark_no_show(p_token text, p_session_id uuid, p_user_ids uuid[], p_value boolean DEFAULT true)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_me uuid := public.app_user_from_token(p_token);
  g public.sessions;
  v_ids uuid[];
begin
  g := public.app_session_for_presence(v_me, p_session_id);
  if g.status = 'closed' or now() >= g.ends_at then raise exception 'session_ended'; end if;
  if g.starts_at > now() and not public.app_bypasses_window(v_me) then raise exception 'not_started'; end if;
  select coalesce(array_agg(distinct x), '{}') into v_ids from unnest(coalesce(p_user_ids, '{}')) x where x is not null;
  if cardinality(v_ids) = 0
     or (select count(*) from public.session_players where session_id = p_session_id and user_id = any(v_ids)) <> cardinality(v_ids) then
    raise exception 'invalid_input' using detail = 'players';
  end if;
  if coalesce(p_value, true) then
    if exists (select 1 from public.session_presence where session_id = p_session_id and user_id = any(v_ids)) then
      raise exception 'invalid_input' using detail = 'has_presence';
    end if;
    update public.session_players set no_show = true, no_show_by = v_me, no_show_at = now()
     where session_id = p_session_id and user_id = any(v_ids);
  else
    update public.session_players set no_show = false, no_show_by = null, no_show_at = null
     where session_id = p_session_id and user_id = any(v_ids);
  end if;
  return public.app_attendance(p_session_id);
end $function$;

revoke all on function public.mark_no_show(text,uuid,uuid[],boolean) from public, anon, authenticated, service_role;
grant execute on function public.mark_no_show(text,uuid,uuid[],boolean) to anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.my_sessions(p_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare v_me uuid := public.app_user_from_token(p_token);
begin
  return coalesce((
    select jsonb_agg(public.app_session_payload(x.id) order by x.created_at desc)
    from (select g.id, g.created_at from public.sessions g
          where public.app_can(v_me, 'view_sessions', g.id)
          order by g.created_at desc limit 100) x), '[]'::jsonb);
end $function$;

revoke all on function public.my_sessions(text) from public, anon, authenticated, service_role;
grant execute on function public.my_sessions(text) to anon, authenticated, service_role;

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
  if length(v_title) not between 1 and 60 then raise exception 'invalid_input' using detail = 'title'; end if;
  if v_title <> g.title then
    update public.sessions set title = v_title where id = p_session_id;
    perform public.app_write_version(p_session_id, 'session_updated', v_me,
      jsonb_build_object('before', jsonb_build_object('title', g.title), 'after', jsonb_build_object('title', v_title)));
  end if;
  return public.app_session_payload(p_session_id);
end $function$;

revoke all on function public.rename_session(text,uuid,text) from public, anon, authenticated, service_role;
grant execute on function public.rename_session(text,uuid,text) to anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.reopen_session(p_token text, p_session_id uuid, p_expected_version integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_me uuid := public.app_user_from_token(p_token);
  g public.sessions;
  v_new_end timestamptz;
begin
  if not public.app_bypasses_window(v_me) then raise exception 'forbidden'; end if;
  g := public.app_session_for_write(v_me, p_session_id, 'edit_sessions', p_expected_version);
  perform public.app_finalize_presence(p_session_id);
  v_new_end := greatest(now(), g.starts_at) + interval '2 hours';
  update public.sessions set status = 'open', closed_at = null, ends_at = v_new_end, expires_at = v_new_end + interval '30 minutes'
   where id = p_session_id;
  perform public.app_write_version(p_session_id, 'session_reopened', v_me,
    jsonb_build_object('before', jsonb_build_object('status', g.status, 'ends_at', g.ends_at),
                       'after', jsonb_build_object('status', 'open', 'ends_at', v_new_end)));
  return public.app_session_payload(p_session_id);
end $function$;

revoke all on function public.reopen_session(text,uuid,integer) from public, anon, authenticated, service_role;
grant execute on function public.reopen_session(text,uuid,integer) to anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.reset_passcode(p_token text, p_user_id uuid, p_new_passcode text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_me uuid := public.app_user_from_token(p_token);
  v_old public.users;
begin
  if not public.app_can(v_me, 'edit_users') then raise exception 'forbidden'; end if;
  select * into v_old from public.users where id = p_user_id;
  if v_old.id is null then raise exception 'not_found'; end if;
  if not public.app_can_manage_role(v_me, v_old.role) then raise exception 'forbidden'; end if;
  perform public.app_check_passcode(p_new_passcode);
  update public.users set passcode_hash = crypt(p_new_passcode, gen_salt('bf')) where id = p_user_id;
  delete from public.login_sessions where user_id = p_user_id;
  delete from public.login_attempts where lower(username) = lower(v_old.username);
end $function$;

revoke all on function public.reset_passcode(text,uuid,text) from public, anon, authenticated, service_role;
grant execute on function public.reset_passcode(text,uuid,text) to anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.save_presence(p_token text, p_session_id uuid, p_user_id uuid, p_batches jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_me uuid := public.app_user_from_token(p_token);
  g public.sessions;
  v_name text;
  b jsonb;
  v_start timestamptz;
  v_end timestamptz;
  v_prev_end timestamptz;
  v_prev_open boolean := false;
  v_rows jsonb := '[]'::jsonb;
  r jsonb;
begin
  g := public.app_session_for_presence(v_me, p_session_id);
  select display_name into v_name from public.session_players where session_id = p_session_id and user_id = p_user_id;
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

  delete from public.session_presence where session_id = p_session_id and user_id = p_user_id;
  for r in select e from jsonb_array_elements(v_rows) e loop
    insert into public.session_presence (session_id, user_id, display_name, start_at, end_at, created_by, updated_by)
    values (p_session_id, p_user_id, v_name, (r->>'s')::timestamptz, nullif(r->>'e', '')::timestamptz, v_me, v_me);
  end loop;
  return public.app_attendance(p_session_id);
end $function$;

revoke all on function public.save_presence(text,uuid,uuid,jsonb) from public, anon, authenticated, service_role;
grant execute on function public.save_presence(text,uuid,uuid,jsonb) to anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.set_session_players(p_token text, p_session_id uuid, p_player_ids uuid[], p_expected_version integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_me uuid := public.app_user_from_token(p_token);
  v_ids uuid[];
  v_removed text[]; v_added text[];
  g public.sessions;
begin
  g := public.app_session_for_write(v_me, p_session_id, 'edit_sessions', p_expected_version);
  select coalesce(array_agg(distinct x), '{}') into v_ids from unnest(coalesce(p_player_ids, '{}')) x where x is not null;
  if cardinality(v_ids) not between 2 and 30
     or (select count(*) from public.users where id = any(v_ids) and active) <> cardinality(v_ids) then
    raise exception 'invalid_input' using detail = 'players';
  end if;

  -- Participants who already played cannot be removed.
  if exists (
    select 1 from public.match_players mp
    join public.matches m on m.id = mp.match_id
    where m.session_id = p_session_id and mp.user_id is not null and not (mp.user_id = any(v_ids))) then
    raise exception 'invalid_input' using detail = 'players_in_matches';
  end if;

  select coalesce(array_agg(display_name order by display_name), '{}') into v_removed
  from public.session_players where session_id = p_session_id and (user_id is null or not (user_id = any(v_ids))) and user_id is not null;
  select coalesce(array_agg(u.display_name order by u.display_name), '{}') into v_added
  from public.users u where u.id = any(v_ids)
    and not exists (select 1 from public.session_players gp where gp.session_id = p_session_id and gp.user_id = u.id);

  if cardinality(v_removed) = 0 and cardinality(v_added) = 0 then
    return public.app_session_payload(p_session_id);
  end if;

  delete from public.session_players where session_id = p_session_id and user_id is not null and not (user_id = any(v_ids));
  insert into public.session_players (session_id, user_id, display_name)
  select p_session_id, u.id, u.display_name from public.users u where u.id = any(v_ids)
    and not exists (select 1 from public.session_players gp where gp.session_id = p_session_id and gp.user_id = u.id);

  perform public.app_write_version(p_session_id,
    case when cardinality(v_removed) = 0 then 'player_added'
         when cardinality(v_added) = 0 then 'player_removed' else 'session_updated' end,
    v_me, jsonb_build_object('added', to_jsonb(v_added), 'removed', to_jsonb(v_removed)));
  return public.app_session_payload(p_session_id);
end $function$;

revoke all on function public.set_session_players(text,uuid,uuid[],integer) from public, anon, authenticated, service_role;
grant execute on function public.set_session_players(text,uuid,uuid[],integer) to anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.set_match_status(p_token text, p_match_id uuid, p_status text, p_expected_version integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_me uuid := public.app_user_from_token(p_token);
  v_session uuid;
  m public.matches;
  v_before jsonb;
  g public.sessions;
begin
  select * into m from public.matches where id = p_match_id;
  if m.id is null then raise exception 'not_found'; end if;
  v_session := m.session_id;
  g := public.app_session_for_write(v_me, v_session, 'edit_matches', p_expected_version);
  if p_status is null or p_status not in ('scheduled', 'live', 'completed') then
    raise exception 'invalid_input' using detail = 'status';
  end if;
  if p_status = 'completed' and m.score_a = m.score_b then
    raise exception 'invalid_input' using detail = 'scores';
  end if;
  if p_status <> m.status then
    v_before := public.app_match_json(p_match_id);
    update public.matches set status = p_status where id = p_match_id;
    perform public.app_write_version(v_session, 'match_edited', v_me,
      jsonb_build_object('before', v_before, 'after', public.app_match_json(p_match_id)));
  end if;
  return public.app_session_payload(v_session);
end $function$;

revoke all on function public.set_match_status(text,uuid,text,integer) from public, anon, authenticated, service_role;
grant execute on function public.set_match_status(text,uuid,text,integer) to anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.update_session(p_token text, p_session_id uuid, p_title text, p_expected_version integer, p_ends_at timestamp with time zone DEFAULT NULL::timestamp with time zone)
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
begin
  g := public.app_session_for_write(v_me, p_session_id, 'edit_sessions', p_expected_version);
  if length(v_title) not between 1 and 60 then raise exception 'invalid_input' using detail = 'title'; end if;

  if v_title <> g.title then
    v_before := v_before || jsonb_build_object('title', g.title);
    v_after := v_after || jsonb_build_object('title', v_title);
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

revoke all on function public.update_session(text,uuid,text,integer,timestamp with time zone) from public, anon, authenticated, service_role;
grant execute on function public.update_session(text,uuid,text,integer,timestamp with time zone) to anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.update_user(p_token text, p_user_id uuid, p_display_name text, p_role text, p_active boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_me uuid := public.app_user_from_token(p_token);
  v_name text := btrim(coalesce(p_display_name, ''));
  v_old public.users;
  v_user public.users;
begin
  if not public.app_can(v_me, 'edit_users') then raise exception 'forbidden'; end if;
  select * into v_old from public.users where id = p_user_id for update;
  if v_old.id is null then raise exception 'not_found'; end if;
  if not public.app_can_manage_role(v_me, v_old.role) or not public.app_can_manage_role(v_me, p_role) then
    raise exception 'forbidden';
  end if;
  if length(v_name) not between 1 and 40 then raise exception 'invalid_input' using detail = 'display_name'; end if;
  if not exists (select 1 from public.roles where name = p_role) then raise exception 'invalid_input' using detail = 'role'; end if;
  if p_active is null then raise exception 'invalid_input' using detail = 'active'; end if;

  if v_old.role = 'super_admin' and v_old.active and (p_role <> 'super_admin' or not p_active)
     and public.app_other_super_admins(v_old.id) = 0 then
    raise exception 'last_super_admin';
  end if;

  update public.users set display_name = v_name, role = p_role, active = p_active
  where id = p_user_id returning * into v_user;

  if not p_active then delete from public.login_sessions where user_id = p_user_id; end if;
  return public.app_user_json(v_user);
end $function$;

revoke all on function public.update_user(text,uuid,text,text,boolean) from public, anon, authenticated, service_role;
grant execute on function public.update_user(text,uuid,text,text,boolean) to anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.voice_begin(p_token text, p_session_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_me uuid := public.app_user_from_token(p_token);
  g public.sessions;
  v_role text;
  v_cfg jsonb;
  v_limit int;
  v_day date := (now() at time zone 'utc')::date;
  v_calls int;
begin
  select * into g from public.sessions where id = p_session_id;
  if g.id is null then raise exception 'not_found'; end if;
  if not public.app_can(v_me, 'voice_matches', p_session_id) or not public.app_can(v_me, 'add_matches', p_session_id) then
    raise exception 'forbidden';
  end if;
  if not public.app_bypasses_window(v_me) then
    if g.status = 'closed' then raise exception 'session_closed'; end if;
    if g.starts_at > now() then raise exception 'not_started'; end if;
    if g.expires_at <= now() then raise exception 'window_expired'; end if;
  end if;

  select role into v_role from public.users where id = v_me;
  select value into v_cfg from public.app_config where key = 'voice_daily_limits';
  v_limit := coalesce((v_cfg ->> v_role)::int, (v_cfg ->> 'default')::int, 30);

  insert into public.voice_usage (user_id, day, calls) values (v_me, v_day, 0) on conflict do nothing;
  update public.voice_usage set calls = calls + 1
   where user_id = v_me and day = v_day and calls < v_limit
  returning calls into v_calls;
  if v_calls is null then raise exception 'rate_limited'; end if;

  return jsonb_build_object(
    'limit', v_limit,
    'remaining', v_limit - v_calls,
    'players', coalesce((select jsonb_agg(jsonb_build_object('user_id', gp.user_id, 'name', gp.display_name) order by gp.display_name, gp.id)
                           from public.session_players gp where gp.session_id = p_session_id and gp.user_id is not null), '[]'::jsonb));
end $function$;

revoke all on function public.voice_begin(text,uuid) from public, anon, authenticated, service_role;
grant execute on function public.voice_begin(text,uuid) to anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.voice_record(p_token text, p_session_id uuid, p_outcome text, p_input_tokens integer)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare
  v_user uuid;
begin
  if p_token is null or length(p_token) < 20 then return; end if;
  select s.user_id into v_user
  from public.login_sessions s join public.users u on u.id = s.user_id
  where s.token_hash = encode(digest(p_token, 'sha256'), 'hex') and s.expires_at > now() and u.active;
  if v_user is null then return; end if;
  insert into public.voice_log (user_id, session_id, outcome, input_tokens)
  values (v_user, (select id from public.sessions where id = p_session_id), left(coalesce(p_outcome, 'unknown'), 40), p_input_tokens);
end $function$;

revoke all on function public.voice_record(text,uuid,text,integer) from public, anon, authenticated, service_role;
grant execute on function public.voice_record(text,uuid,text,integer) to service_role;

select cron.schedule('auto-close-games', '*/5 * * * *', 'select 1');
select cron.unschedule('auto-close-games');
select cron.schedule('auto-close-sessions', '*/5 * * * *', 'select public.app_auto_close_sessions()');
notify pgrst, 'reload schema';

