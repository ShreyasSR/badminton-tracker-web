-- My sessions in pages: finished (and back-dated) sessions, newest first.
-- Running and upcoming sessions come from get_live_sessions.
drop function public.my_sessions(text);

create or replace function public.my_sessions(p_token text, p_limit int default 10, p_offset int default 0)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare v_me uuid := public.app_user_from_token(p_token);
begin
  return coalesce((
    select jsonb_agg(public.app_session_payload(x.id) order by x.starts_at desc, x.id)
    from (select g.id, g.starts_at from public.sessions g
          where public.app_can(v_me, 'view_sessions', g.id)
            and (g.status <> 'open' or g.expires_at <= now() or g.backdated)
          order by g.starts_at desc, g.id
          limit greatest(1, least(coalesce(p_limit, 10), 101))
          offset greatest(0, coalesce(p_offset, 0))) x), '[]'::jsonb);
end $$;
grant execute on function public.my_sessions(text, int, int) to anon, authenticated;
