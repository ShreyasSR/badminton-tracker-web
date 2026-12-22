-- Close games automatically one hour after their end time.

create extension if not exists pg_cron with schema pg_catalog;

-- System-made history entries (no user) are attributed to "System".
create or replace function public.app_write_version(p_game_id uuid, p_action text, p_actor uuid, p_changes jsonb)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare v int;
begin
  update public.games set version = version + 1 where id = p_game_id returning version into v;
  insert into public.game_history (game_id, version, action, actor_id, actor_name, changes, snapshot)
  values (p_game_id, v, p_action, p_actor,
          coalesce((select display_name from public.users where id = p_actor),
                   case when p_actor is null then 'System' else 'unknown' end),
          p_changes, public.app_game_snapshot(p_game_id));
end $$;

create or replace function public.app_auto_close_games()
returns integer
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  r record;
  n integer := 0;
begin
  for r in select id from public.games
            where status = 'open' and now() >= ends_at + interval '1 hour'
            for update skip locked loop
    update public.games set status = 'closed', closed_at = ends_at + interval '1 hour' where id = r.id;
    perform public.app_finalize_presence(r.id);
    perform public.app_write_version(r.id, 'game_closed', null,
      jsonb_build_object('before', jsonb_build_object('status', 'open'),
                         'after', jsonb_build_object('status', 'closed', 'auto', true)));
    n := n + 1;
  end loop;
  return n;
end $$;
revoke execute on function public.app_auto_close_games() from public, anon, authenticated;

-- Run every 5 minutes (re-running this migration replaces the job).
do $$
begin
  if exists (select 1 from cron.job where jobname = 'auto-close-games') then
    perform cron.unschedule('auto-close-games');
  end if;
  perform cron.schedule('auto-close-games', '*/5 * * * *', 'select public.app_auto_close_games()');
end $$;

-- Catch up right away.
select public.app_auto_close_games();
