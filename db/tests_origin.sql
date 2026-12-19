-- Origin gate tests (rollback-only). Expect message TESTS_PASSED.
--   supabase db query --remote --yes -f db/tests_origin.sql
create or replace function pg_temp.gate(p_headers text) returns text
language plpgsql as $$
begin
  perform set_config('request.headers', coalesce(p_headers, ''), true);
  perform public.app_pre_request();
  return 'ok';
exception when others then
  return sqlstate || ':' || sqlerrm;
end $$;

do $$
begin
  assert pg_temp.gate(null) = 'ok', 'no request headers (direct SQL) is allowed';
  assert pg_temp.gate('{"origin":"https://shreyassr.github.io"}') = 'ok', 'GitHub Pages origin allowed';
  assert pg_temp.gate('{"origin":"http://localhost:8000"}') = 'ok', 'localhost:8000 allowed';
  assert pg_temp.gate('{"origin":"http://127.0.0.1:8000"}') = 'ok', '127.0.0.1:8000 allowed';
  assert pg_temp.gate('{"origin":"https://evil.example"}') = 'PT403:origin_not_allowed', 'other origin rejected';
  assert pg_temp.gate('{"origin":"https://shreyassr.github.io/"}') = 'PT403:origin_not_allowed', 'trailing slash is not an exact match';
  assert pg_temp.gate('{"origin":"https://SHREYASSR.github.io"}') = 'PT403:origin_not_allowed', 'case differs: rejected (browsers send lowercase)';
  assert pg_temp.gate('{"origin":"null"}') = 'PT403:origin_not_allowed', 'file:// pages (Origin: null) rejected';
  assert pg_temp.gate('{"user-agent":"curl/8"}') = 'PT403:origin_not_allowed', 'headers present but no Origin: rejected';
  assert pg_temp.gate('{"origin":"http://localhost:3000"}') = 'PT403:origin_not_allowed', 'other localhost port rejected';
  update public.app_config set value = value || '"http://localhost:8080"'::jsonb where key = 'allowed_origins';
  assert pg_temp.gate('{"origin":"http://localhost:8080"}') = 'ok', 'an origin added to the config is accepted';
  assert not has_table_privilege('anon', 'public.app_config', 'select'), 'anon cannot read the config table';
  raise exception 'TESTS_PASSED';
end $$;
