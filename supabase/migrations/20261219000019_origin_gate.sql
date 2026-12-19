-- Origin gate for the Supabase web API (deterrent, not a security boundary; see research D8).

create table if not exists public.app_config (
  key   text primary key,
  value jsonb not null
);
alter table public.app_config enable row level security;
revoke all on public.app_config from anon, authenticated;

insert into public.app_config (key, value)
values ('allowed_origins', '["https://shreyassr.github.io", "http://localhost:8000", "http://127.0.0.1:8000"]'::jsonb)
on conflict (key) do nothing;

-- Runs before every PostgREST request. No request headers (direct SQL, CLI, tests) = allowed.
create or replace function public.app_pre_request()
returns void
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare
  v_headers json;
  v_origin text;
  v_allowed jsonb;
begin
  v_headers := nullif(current_setting('request.headers', true), '')::json;
  if v_headers is null then
    return;
  end if;
  v_origin := v_headers->>'origin';
  select value into v_allowed from public.app_config where key = 'allowed_origins';
  if v_origin is null or v_allowed is null or not (v_allowed ? v_origin) then
    raise sqlstate 'PT403' using message = 'origin_not_allowed',
      detail = 'This API only accepts requests from the Badminton Tracker site.';
  end if;
end $$;

grant execute on function public.app_pre_request() to anon, authenticated;
