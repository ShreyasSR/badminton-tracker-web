-- Rename a game: owner admin while the game is current, super admin at any time.
create or replace function public.rename_game(p_token text, p_game_id uuid, p_title text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_me uuid := public.app_user_from_token(p_token);
  v_title text := btrim(coalesce(p_title, ''));
  g public.games;
begin
  select * into g from public.games where id = p_game_id for update;
  if g.id is null then raise exception 'not_found'; end if;
  if not public.app_can(v_me, 'edit_games', p_game_id) then raise exception 'forbidden'; end if;
  if not public.app_bypasses_window(v_me) then
    if g.status = 'closed' then raise exception 'game_closed'; end if;
    if g.expires_at <= now() then raise exception 'window_expired'; end if;
  end if;
  if length(v_title) not between 1 and 60 then raise exception 'invalid_input' using detail = 'title'; end if;
  if v_title <> g.title then
    update public.games set title = v_title where id = p_game_id;
    perform public.app_write_version(p_game_id, 'game_updated', v_me,
      jsonb_build_object('before', jsonb_build_object('title', g.title), 'after', jsonb_build_object('title', v_title)));
  end if;
  return public.app_game_payload(p_game_id);
end $$;
grant execute on function public.rename_game(text, uuid, text) to anon, authenticated;
