-- Rights over a session come from being one of its organisers, not from the account's role.
create table public.session_organisers (
  session_id uuid not null references public.sessions(id) on delete cascade,
  user_id    uuid not null references public.users(id) on delete cascade,
  added_by   uuid references public.users(id) on delete set null,
  created_at timestamptz not null default now(),
  primary key (session_id, user_id)
);
create index session_organisers_user_idx on public.session_organisers (user_id);
alter table public.session_organisers enable row level security;
revoke all on public.session_organisers from anon, authenticated;

insert into public.session_organisers (session_id, user_id, added_by)
select id, created_by, created_by from public.sessions where created_by is not null;

create function public.app_add_creator_organiser() returns trigger language plpgsql security definer set search_path = public, extensions
as $$
begin
  if new.created_by is not null then
    insert into public.session_organisers (session_id, user_id, added_by) values (new.id, new.created_by, new.created_by) on conflict do nothing;
  end if;
  return new;
end $$;
create trigger sessions_creator_organiser after insert on public.sessions for each row execute function public.app_add_creator_organiser();

-- leaving the players ends that role, except for the creator, who may organise without playing
create function public.app_drop_player_organiser() returns trigger language plpgsql security definer set search_path = public, extensions
as $$
begin
  delete from public.session_organisers a using public.sessions s
   where a.session_id = old.session_id and a.user_id = old.user_id and s.id = a.session_id and s.created_by is distinct from a.user_id;
  return old;
end $$;
create trigger session_players_drop_organiser after delete on public.session_players for each row execute function public.app_drop_player_organiser();
revoke execute on function public.app_add_creator_organiser(), public.app_drop_player_organiser() from public, anon, authenticated;

-- the 'own' scope of a permission now means "an organiser of this session"
create or replace function public.app_can(p_user_id uuid, p_permission text, p_session_id uuid default null)
returns boolean language sql stable security definer set search_path = public, extensions
as $$
  select exists (
    select 1
    from public.users u
    join public.role_permissions rp on rp.role = u.role and rp.permission = p_permission
    where u.id = p_user_id
      and u.active
      and (
        rp.scope = 'all'
        or (rp.scope = 'own' and p_session_id is not null and exists (
              select 1 from public.session_organisers a where a.session_id = p_session_id and a.user_id = u.id))
        or (rp.scope = 'participant' and p_session_id is not null and exists (
              select 1 from public.session_players gp where gp.session_id = p_session_id and gp.user_id = u.id))
      )
  );
$$;

alter table public.session_history drop constraint session_history_action_check;
alter table public.session_history add constraint session_history_action_check check (action in
  ('session_created','session_updated','player_added','player_removed','match_added','match_edited','match_deleted',
   'session_closed','session_reopened','organiser_added','organiser_removed'));

create function public.set_session_organiser(p_token text, p_session_id uuid, p_user_id uuid, p_organiser boolean)
returns jsonb language plpgsql security definer set search_path = public, extensions
as $$
declare
  v_me uuid := public.app_user_from_token(p_token);
  v_super boolean := public.app_bypasses_window(v_me);
  g public.sessions;
  v_name text;
  v_mine boolean;
  v_creator_here boolean;
begin
  -- one change at a time, so two people leaving together cannot empty the list
  select * into g from public.sessions where id = p_session_id for update;
  if g.id is null then raise exception 'not_found'; end if;
  v_mine := exists (select 1 from public.session_organisers where session_id = g.id and user_id = v_me);
  if not (v_super or v_mine) then raise exception 'forbidden'; end if;
  v_creator_here := exists (select 1 from public.session_organisers where session_id = g.id and user_id = g.created_by);
  select display_name into v_name from public.users where id = p_user_id;
  if v_name is null or p_organiser is null then raise exception 'not_found'; end if;

  if p_organiser then
    if not (v_super or v_me = g.created_by or not v_creator_here) then raise exception 'forbidden'; end if;
    if not exists (select 1 from public.users where id = p_user_id and active)
       or not (p_user_id = g.created_by or exists (select 1 from public.session_players where session_id = g.id and user_id = p_user_id)) then
      raise exception 'invalid_input' using detail = 'organiser';
    end if;
    insert into public.session_organisers (session_id, user_id, added_by) values (g.id, p_user_id, v_me) on conflict do nothing;
  else
    if not (v_super or p_user_id = v_me or (v_me = g.created_by and v_mine)) then raise exception 'forbidden'; end if;
    if not exists (select 1 from public.session_organisers where session_id = g.id and user_id = p_user_id) then
      return public.app_session_payload(g.id);
    end if;
    if (select count(*) from public.session_organisers where session_id = g.id) < 2 then raise exception 'last_organiser'; end if;
    delete from public.session_organisers where session_id = g.id and user_id = p_user_id;
  end if;
  if found then
    perform public.app_write_version(g.id, case when p_organiser then 'organiser_added' else 'organiser_removed' end, v_me,
      jsonb_build_object('organiser', v_name));
  end if;
  return public.app_session_payload(g.id);
end $$;
grant execute on function public.set_session_organiser(text, uuid, uuid, boolean) to anon, authenticated;

-- the organisers of a session are its own list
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

  select coalesce(jsonb_agg(jsonb_build_object('user_id', u.id, 'name', u.display_name, 'owner', u.id is not distinct from g.created_by)
                            order by (u.id is not distinct from g.created_by) desc, lower(u.display_name)), '[]'::jsonb)
    into v_admins
    from public.session_organisers a join public.users u on u.id = a.user_id
   where a.session_id = p_session_id;
  s := jsonb_set(s - 'admins', '{session,organisers}', v_admins);
  s := s #- '{session,admins}';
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
-- visitors get the organisers' names, never their ids
CREATE OR REPLACE FUNCTION public.app_public_payload(p jsonb)
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'extensions'
AS $function$
  select jsonb_build_object(
    'session', jsonb_set((p->'session') - 'created_by' - 'venue_location' - 'playo', '{organisers}',
              coalesce((select jsonb_agg(a - 'user_id') from jsonb_array_elements(p->'session'->'organisers') a), '[]'::jsonb)),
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
