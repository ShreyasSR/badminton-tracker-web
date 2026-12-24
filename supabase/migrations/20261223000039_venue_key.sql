-- One venue per name, ignoring case, spaces and punctuation ("Play Zone" = "PlayZone" = "play-zone").
create or replace function public.app_venue_key(p text)
returns text language sql immutable
as $$ select lower(regexp_replace(coalesce(p, ''), '[^[:alnum:]]+', '', 'g')) $$;
revoke execute on function public.app_venue_key(text) from public, anon, authenticated;

drop index public.venues_name_idx;
create unique index venues_key_idx on public.venues (public.app_venue_key(name));

create or replace function public.app_venue_id(p_name text, p_user uuid)
returns uuid language plpgsql security definer set search_path = public, extensions
as $$
declare
  v_name text := public.app_clean_name(p_name);
  v_id uuid;
begin
  if v_name = '' then return null; end if;
  if length(v_name) > 40 or public.app_venue_key(v_name) = '' then raise exception 'invalid_input' using detail = 'venue'; end if;
  insert into public.venues (name, created_by) values (v_name, p_user) on conflict (public.app_venue_key(name)) do nothing;
  select id into v_id from public.venues where public.app_venue_key(name) = public.app_venue_key(v_name);
  return v_id;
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
  if length(v_name) not between 1 and 40 or public.app_venue_key(v_name) = '' then raise exception 'invalid_input' using detail = 'venue'; end if;
  if exists (select 1 from public.venues where public.app_venue_key(name) = public.app_venue_key(v_name) and id is distinct from p_id) then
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

-- the search needs every venue, not just the latest twenty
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
                   join lateral (select jsonb_agg(name order by lower(name)) as names from public.courts where venue_id = v.id) c on c.names is not null), '{}'::jsonb),
      'last_court', (select c.name from public.sessions s join public.courts c on c.id = s.court_id
                      where s.id = (select id from mine where n = 1)),
      'last', coalesce((select jsonb_agg(jsonb_build_object('id', u.id, 'username', u.username, 'display_name', u.display_name) order by lower(u.display_name))
                          from public.session_players p join public.users u on u.id = p.user_id and u.active
                         where p.session_id = (select id from mine where n = 1)), '[]'::jsonb),
      'recent', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'username', x.username, 'display_name', x.display_name))
                            from (select * from seen order by n, times desc, lower(display_name) limit 12) x), '[]'::jsonb)));
end $function$;
