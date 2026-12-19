-- reopen_game: reject non-super-admins before the window/closed checks so they see 'forbidden'.
create or replace function public.reopen_game(p_token text, p_game_id uuid, p_expected_version int)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_me uuid := public.app_user_from_token(p_token);
  g public.games;
begin
  if not public.app_bypasses_window(v_me) then raise exception 'forbidden'; end if;
  g := public.app_game_for_write(v_me, p_game_id, 'edit_games', p_expected_version);
  update public.games set status = 'open', closed_at = null, expires_at = now() + interval '4 hours' where id = p_game_id;
  perform public.app_write_version(p_game_id, 'game_reopened', v_me,
    jsonb_build_object('before', jsonb_build_object('status', g.status, 'expires_at', g.expires_at),
                       'after', jsonb_build_object('status', 'open', 'expires_at', (select expires_at from public.games where id = p_game_id))));
  return public.app_game_payload(p_game_id);
end $$;
