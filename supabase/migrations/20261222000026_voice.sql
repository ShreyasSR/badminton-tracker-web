-- Voice entry: permission, daily usage counter, and the check the Edge Function calls first.

insert into public.permissions (key, description)
values ('voice_matches', 'Enter a match by voice')
on conflict (key) do nothing;
insert into public.role_permissions (role, permission, scope) values
  ('super_admin', 'voice_matches', 'all'),
  ('admin', 'voice_matches', 'own'),
  ('admin', 'voice_matches', 'participant')
on conflict do nothing;

insert into public.app_config (key, value) values ('voice_daily_limit', '30'::jsonb)
on conflict (key) do nothing;

create table if not exists public.voice_usage (
  user_id uuid not null references public.users(id) on delete cascade,
  day     date not null,
  calls   int  not null default 0,
  primary key (user_id, day)
);
alter table public.voice_usage enable row level security;
revoke all on public.voice_usage from anon, authenticated;

create or replace function public.voice_begin(p_token text, p_game_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_me uuid := public.app_user_from_token(p_token);
  g public.games;
  v_limit int := public.app_config_int('voice_daily_limit', 30);
  v_day date := (now() at time zone 'utc')::date;
  v_calls int;
begin
  select * into g from public.games where id = p_game_id;
  if g.id is null then raise exception 'not_found'; end if;
  if not public.app_can(v_me, 'voice_matches', p_game_id) or not public.app_can(v_me, 'add_matches', p_game_id) then
    raise exception 'forbidden';
  end if;
  if not public.app_bypasses_window(v_me) then
    if g.status = 'closed' then raise exception 'game_closed'; end if;
    if g.starts_at > now() then raise exception 'not_started'; end if;
    if g.expires_at <= now() then raise exception 'window_expired'; end if;
  end if;

  insert into public.voice_usage (user_id, day, calls) values (v_me, v_day, 0) on conflict do nothing;
  update public.voice_usage set calls = calls + 1
   where user_id = v_me and day = v_day and calls < v_limit
  returning calls into v_calls;
  if v_calls is null then raise exception 'rate_limited'; end if;

  return jsonb_build_object(
    'remaining', v_limit - v_calls,
    'players', coalesce((select jsonb_agg(jsonb_build_object('user_id', gp.user_id, 'name', gp.display_name) order by gp.display_name, gp.id)
                           from public.game_players gp where gp.game_id = p_game_id and gp.user_id is not null), '[]'::jsonb));
end $$;
grant execute on function public.voice_begin(text, uuid) to anon, authenticated;
