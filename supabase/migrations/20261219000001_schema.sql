-- 001_schema.sql: tables, constraints, and lockdown.
-- Run first. Safe to re-run (idempotent where possible).

create extension if not exists pgcrypto with schema extensions;

-- Authorization -------------------------------------------------------------
create table if not exists public.roles (
  name        text primary key,
  description text not null default ''
);

create table if not exists public.permissions (
  key         text primary key,
  description text not null default ''
);

create table if not exists public.role_permissions (
  role       text not null references public.roles(name) on update cascade on delete cascade,
  permission text not null references public.permissions(key) on update cascade on delete cascade,
  scope      text not null check (scope in ('own', 'participant', 'all')),
  primary key (role, permission, scope)
);

-- Identity ------------------------------------------------------------------
create table if not exists public.users (
  id            uuid primary key default gen_random_uuid(),
  username      text not null check (username ~ '^[A-Za-z0-9_.-]{3,24}$'),
  display_name  text not null check (length(btrim(display_name)) between 1 and 40),
  passcode_hash text not null,
  role          text not null references public.roles(name) on update cascade,
  active        boolean not null default true,
  created_by    uuid references public.users(id) on delete set null,
  created_at    timestamptz not null default now()
);
create unique index if not exists users_username_lower_key on public.users (lower(username));

create table if not exists public.sessions (
  token_hash text primary key,
  user_id    uuid not null references public.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '30 days'
);
create index if not exists sessions_user_idx on public.sessions (user_id);

create table if not exists public.login_attempts (
  id       bigserial primary key,
  username text not null,
  success  boolean not null,
  at       timestamptz not null default now()
);
create index if not exists login_attempts_lookup_idx on public.login_attempts (lower(username), at desc);

-- Games ---------------------------------------------------------------------
create table if not exists public.games (
  id         uuid primary key default gen_random_uuid(),
  title      text not null check (length(btrim(title)) between 1 and 60),
  created_by uuid references public.users(id) on delete set null,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '4 hours',
  status     text not null default 'open' check (status in ('open', 'closed')),
  closed_at  timestamptz,
  version    integer not null default 1
);
create index if not exists games_created_by_idx on public.games (created_by);
create index if not exists games_live_idx on public.games (status, expires_at);

create table if not exists public.game_players (
  game_id      uuid not null references public.games(id) on delete cascade,
  user_id      uuid not null references public.users(id) on delete cascade,
  display_name text not null,
  primary key (game_id, user_id)
);
create index if not exists game_players_user_idx on public.game_players (user_id);

create table if not exists public.matches (
  id         uuid primary key default gen_random_uuid(),
  game_id    uuid not null references public.games(id) on delete cascade,
  score_a    integer not null check (score_a >= 0),
  score_b    integer not null check (score_b >= 0),
  created_by uuid references public.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_by uuid references public.users(id) on delete set null,
  updated_at timestamptz not null default now(),
  check (score_a <> score_b)
);
create index if not exists matches_game_idx on public.matches (game_id, created_at);

-- user_id is nullable so deleting a user keeps the match; display_name is the snapshot.
create table if not exists public.match_players (
  match_id     uuid not null references public.matches(id) on delete cascade,
  slot         smallint not null check (slot between 1 and 4),
  user_id      uuid references public.users(id) on delete set null,
  display_name text not null,
  team         char(1) not null check (team in ('A', 'B')),
  primary key (match_id, slot)
);
create index if not exists match_players_user_idx on public.match_players (user_id);

-- Version history (append-only) ---------------------------------------------
create table if not exists public.game_history (
  id         bigserial primary key,
  game_id    uuid not null references public.games(id) on delete cascade,
  version    integer not null,
  action     text not null check (action in (
               'game_created', 'game_updated', 'player_added', 'player_removed',
               'match_added', 'match_edited', 'match_deleted', 'game_closed', 'game_reopened')),
  actor_id   uuid references public.users(id) on delete set null,
  actor_name text not null,
  at         timestamptz not null default now(),
  changes    jsonb not null default '{}'::jsonb,
  snapshot   jsonb not null,
  unique (game_id, version)
);

create or replace function public.game_history_append_only() returns trigger
language plpgsql as $$
begin
  if tg_op = 'UPDATE' then
    raise exception 'game_history is append-only';
  end if;
  -- DELETE is only allowed as a cascade from deleting the game itself.
  if tg_op = 'DELETE' and exists (select 1 from public.games where id = old.game_id) then
    raise exception 'game_history is append-only';
  end if;
  return old;
end $$;

drop trigger if exists game_history_no_update on public.game_history;
create trigger game_history_no_update before update on public.game_history
  for each row execute function public.game_history_append_only();

drop trigger if exists game_history_no_delete on public.game_history;
create trigger game_history_no_delete before delete on public.game_history
  for each row execute function public.game_history_append_only();

-- Lockdown ------------------------------------------------------------------
-- RLS on with no policies = no row access for non-owner roles.
alter table public.roles            enable row level security;
alter table public.permissions      enable row level security;
alter table public.role_permissions enable row level security;
alter table public.users            enable row level security;
alter table public.sessions         enable row level security;
alter table public.login_attempts   enable row level security;
alter table public.games            enable row level security;
alter table public.game_players     enable row level security;
alter table public.matches          enable row level security;
alter table public.match_players    enable row level security;
alter table public.game_history     enable row level security;

-- Belt and braces: remove all table/sequence privileges too.
revoke all on all tables    in schema public from anon, authenticated;
revoke all on all sequences in schema public from anon, authenticated;

-- Future objects created by this role are not exposed by default.
alter default privileges in schema public revoke all on tables    from anon, authenticated;
alter default privileges in schema public revoke all on sequences from anon, authenticated;
alter default privileges in schema public revoke execute on functions from public, anon, authenticated;
