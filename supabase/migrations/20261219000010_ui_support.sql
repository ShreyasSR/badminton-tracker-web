-- UI support: one live call that upgrades to full payloads for games the caller can view,
-- and a participant picker for admins.

drop function if exists public.get_live_games();

create or replace function public.get_live_games(p_token text default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare v_me uuid;
begin
  if p_token is not null then v_me := public.app_user_from_token(p_token); end if;
  return coalesce((
    select jsonb_agg(
      case when v_me is not null and public.app_can(v_me, 'view_games', g.id)
           then public.app_game_payload(g.id)
           else public.app_public_payload(public.app_game_payload(g.id)) end
      order by g.created_at desc)
    from public.games g
    where g.status = 'open' and g.expires_at > now()), '[]'::jsonb);
end $$;

create or replace function public.list_players(p_token text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare v_me uuid := public.app_user_from_token(p_token);
begin
  if not public.app_can(v_me, 'add_games') then raise exception 'forbidden'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', u.id, 'display_name', u.display_name)
                                    order by lower(u.display_name))
                   from public.users u where u.active), '[]'::jsonb);
end $$;

grant execute on function public.get_live_games(text) to anon, authenticated;
grant execute on function public.list_players(text) to anon, authenticated;
