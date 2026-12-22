-- One row per voice attempt (who, which game, when, outcome, input tokens). No audio, text, names or cost.

create table if not exists public.voice_log (
  id           bigserial primary key,
  created_at   timestamptz not null default now(),
  user_id      uuid references public.users(id) on delete set null,
  game_id      uuid references public.games(id) on delete set null,
  outcome      text not null,
  input_tokens int
);
create index if not exists voice_log_created_idx on public.voice_log (created_at desc);
create index if not exists voice_log_user_idx on public.voice_log (user_id, created_at desc);
create index if not exists voice_log_game_idx on public.voice_log (game_id);
alter table public.voice_log enable row level security;
revoke all on public.voice_log from anon, authenticated;
revoke all on sequence public.voice_log_id_seq from anon, authenticated;

create or replace function public.voice_record(p_token text, p_game_id uuid, p_outcome text, p_input_tokens int)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_user uuid;
begin
  if p_token is null or length(p_token) < 20 then return; end if;
  select s.user_id into v_user
  from public.sessions s join public.users u on u.id = s.user_id
  where s.token_hash = encode(digest(p_token, 'sha256'), 'hex') and s.expires_at > now() and u.active;
  if v_user is null then return; end if;
  insert into public.voice_log (user_id, game_id, outcome, input_tokens)
  values (v_user, (select id from public.games where id = p_game_id), left(coalesce(p_outcome, 'unknown'), 40), p_input_tokens);
end $$;
revoke execute on function public.voice_record(text, uuid, text, int) from public, anon, authenticated;
grant execute on function public.voice_record(text, uuid, text, int) to service_role;
