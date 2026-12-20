-- Security hardening from the Supabase linter.

alter function public.game_history_append_only() set search_path = public;
alter function public.app_user_json(public.users) set search_path = public;

-- Event-trigger helper created by Supabase; it must not be callable through /rest/v1/rpc.
do $$
begin
  if to_regprocedure('public.rls_auto_enable()') is not null then
    revoke execute on function public.rls_auto_enable() from public, anon, authenticated;
  end if;
end $$;
