-- game.admins: owner first, then every admin / super admin playing in the game, then the other active super admins.
create or replace function public.app_game_payload(p_game_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare
  s jsonb := public.app_game_snapshot(p_game_id);
  g public.games;
  v_ended boolean;
  v_admins jsonb;
  v_players jsonb;
begin
  if s is null then raise exception 'not_found'; end if;
  select * into g from public.games where id = p_game_id;
  v_ended := g.status = 'closed' or g.expires_at <= now();

  s := jsonb_set(s, '{game,is_live}', to_jsonb(g.status = 'open' and g.starts_at <= now() and g.expires_at > now()));
  s := jsonb_set(s, '{game,is_upcoming}', to_jsonb(g.status = 'open' and g.starts_at > now()));

  select coalesce(jsonb_agg(jsonb_build_object('user_id', x.id, 'name', x.display_name, 'owner', x.ord = 0) order by x.ord, lower(x.display_name)), '[]'::jsonb)
    into v_admins
  from (
    select u.id, u.display_name, 0 as ord from public.users u where u.id = g.created_by
    union
    select u.id, u.display_name, 1 from public.users u
      join public.game_players gp on gp.user_id = u.id and gp.game_id = p_game_id
     where u.active and u.role in ('admin', 'super_admin') and u.id is distinct from g.created_by
    union
    select u.id, u.display_name, 2 from public.users u
     where u.active and u.role = 'super_admin' and u.id is distinct from g.created_by
       and not exists (select 1 from public.game_players gp where gp.game_id = p_game_id and gp.user_id = u.id)
  ) x;
  s := jsonb_set(s, '{game,admins}', v_admins);

  select coalesce(jsonb_agg(
    jsonb_build_object('user_id', gp.user_id, 'name', gp.display_name,
      'here', exists (select 1 from public.game_presence pr
                      where pr.game_id = gp.game_id and pr.user_id = gp.user_id and pr.end_at is null),
      'no_show', (gp.no_show or (v_ended and not exists (select 1 from public.game_presence pr
                                  where pr.game_id = gp.game_id and pr.user_id = gp.user_id))))
    order by gp.display_name, gp.id), '[]'::jsonb) into v_players
  from public.game_players gp where gp.game_id = p_game_id;
  s := jsonb_set(s, '{players}', v_players);

  return s || jsonb_build_object('standings', public.app_standings(s));
end $$;
