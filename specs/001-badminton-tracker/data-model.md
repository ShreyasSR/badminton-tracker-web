# Data Model

All tables live in `public`, with RLS enabled and **no policies**, and all privileges revoked from `anon` and `authenticated`. Access is only via RPCs (see `contracts/rpc.md`). Requires `pgcrypto`.

## Authorization tables

### roles
| column | type | notes |
|---|---|---|
| name | text PK | `player`, `admin`, `super_admin` |
| description | text | |

### permissions
| column | type | notes |
|---|---|---|
| key | text PK | see list below |
| description | text | |

Permission keys: `add_users`, `edit_users`, `delete_users`, `add_sessions`, `edit_sessions`, `close_sessions`, `delete_sessions`, `schedule_sessions`, `view_sessions`, `add_matches`, `edit_matches`, `delete_matches`, `view_history`.

### role_permissions
| column | type | notes |
|---|---|---|
| role | text FK roles | |
| permission | text FK permissions | |
| scope | text | `own` (created by me), `participant` (I'm in session_players), `all` |
| PK | (role, permission, scope) | |

Check used by every RPC: `can(user, permission, session)` is true if a row exists for the user's role where `scope='all'`, or `scope='own' AND session.created_by = user`, or `scope='participant' AND user ∈ session_players`.

### Seed matrix
| permission | player | admin | super_admin |
|---|---|---|---|
| add_users / edit_users | – | all, players only (enforced in RPCs) | all |
| delete_users | – | – | all |
| add_sessions | – | all (creates own) | all |
| schedule_sessions (future start, max 7 days) | – | – | all |
| edit_sessions, close_sessions | – | own | all |
| delete_sessions | – | – | all |
| view_sessions (finished sessions) | participant | own, participant | all |
| add_matches, edit_matches | participant | own, participant | all |
| delete_matches | – | own | all |
| view_history | participant | own, participant | all |

Super admin also bypasses the 4-hour window.

## Identity tables

### users
| column | type | notes |
|---|---|---|
| id | uuid PK default gen_random_uuid() | |
| username | text not null | unique on `lower(username)`, check `^[a-z0-9_.-]{3,24}$`, chosen by super admin |
| display_name | text not null | |
| passcode_hash | text not null | `crypt(passcode, gen_salt('bf'))` |
| role | text FK roles | |
| active | bool default true | |
| created_by | uuid FK users null | |
| created_at | timestamptz default now() | |

### `login_sessions`
`token_hash text PK` (sha256 of token), `user_id uuid FK users ON DELETE CASCADE`, `created_at`, `expires_at` (30 days).

### login_attempts
`id bigserial PK`, `username text`, `success bool`, `at timestamptz default now()`. Used for the 5-in-10-minutes lockout.

## Session tables

### sessions
| column | type | notes |
|---|---|---|
| id | uuid PK | |
| title | text | |
| created_by | uuid FK users ON DELETE SET NULL | |
| created_at | timestamptz default now() | |
| expires_at | timestamptz | `created_at + interval '4 hours'` |
| status | text | `open` or `closed` |
| closed_at | timestamptz null | |
| version | int not null default 1 | bumped by every mutation |

`starts_at` (timestamptz, default now(), at most 7 days ahead) is when play begins. `ends_at` (default `starts_at + 2h`; range `starts_at + 15 min` to `starts_at + 3h30`) is when it ends. `expires_at = ends_at + 30 min` is the end of the edit window (entries accepted).

Live = `status='open' AND starts_at <= now() AND now() < expires_at` (includes the 30-minute grace). In grace = `now() >= ends_at AND now() < expires_at`. Upcoming = `status='open' AND starts_at > now()`. The session has ended when `status='closed'` or `now() >= ends_at`.

### session_players
`id bigserial PK`, `session_id FK sessions ON DELETE CASCADE`, `user_id FK users ON DELETE SET NULL` (nullable so deleting a user keeps them on the session's participant list), `display_name text` (snapshot), unique (session_id, user_id).

### matches
`id uuid PK`, `session_id FK sessions ON DELETE CASCADE`, `score_a int`, `score_b int` (check `score_a <> score_b`, both >= 0), `created_by`, `created_at`, `updated_by`, `updated_at`.

### match_players
`match_id FK matches ON DELETE CASCADE`, `slot smallint` (1–4, PK with match_id), `user_id uuid FK users ON DELETE SET NULL`, `display_name text` (snapshot, so deleted users still render), `team char(1)` check in (`A`,`B`). Validated in RPC: user must be in `session_players`, each team has 1 or 2 players. Allowed formats: 1v1, 1v2, 2v1, 2v2 (team A and B are distinct sides, so 1v2 and 2v1 are different). No player on both teams.

## Match states, live counters and attendance (added 2026-12-19)

### matches (additions)
`status text` in (`scheduled`,`live`,`completed`), default `completed`. A check forbids level scores when `completed`. Scores are 0–50 (database check; also enforced by the counters and forms). Standings, win/loss, fair share count `completed` only.

### session_presence
| column | type | notes |
|---|---|---|
| id | bigserial PK | |
| session_id | uuid FK sessions ON DELETE CASCADE | |
| user_id | uuid FK users ON DELETE SET NULL | |
| display_name | text | snapshot |
| start_at | timestamptz | |
| end_at | timestamptz null | null = still present |
| created_by / updated_by | uuid FK users ON DELETE SET NULL | audit |
| updated_at | timestamptz | audit |

One row per batch; batches of a player do not overlap. Not part of `session_history`.

### session_players (additions)
`no_show boolean not null default false`, `no_show_by uuid`, `no_show_at timestamptz`. An explicit admin mark; the automatic no-show after the session ends is computed, not stored. Not versioned.

### Voice entry (2026-12-22)
`voice_usage(user_id uuid, day date, calls int, primary key (user_id, day))`, RLS-locked. `app_config.voice_daily_limits` (JSON role map with a `default`; `{"default":30,"super_admin":100}`). Permission `voice_matches`: super_admin all; admin own and participant. Function `voice_begin(p_token, p_session_id)` checks session, permission and session state, enforces and increments the daily counter, and returns the participants.

`voice_log(id bigserial, created_at timestamptz, user_id uuid null → users on delete set null, session_id uuid null → sessions on delete set null, outcome text, input_tokens int null)`, RLS-locked, written only by `voice_record(p_token, p_session_id, p_outcome, p_input_tokens)` which is executable by `service_role` only. Rows exist only when the token resolves to an active user. No audio, text, names or cost.

### sessions (additions, 2026-12-22)
`backdated boolean not null default false`: true when the session was created with an end time already in the past. Its `expires_at` is `created time + backdate_entry_hours`.

### app_config keys
`allowed_origins`, `backdate_max_days` (365), `backdate_entry_hours` (24).

### New permissions
`backdate_sessions` (super admin: all; grant to admins with `insert into role_permissions values ('admin','backdate_sessions','all')`). `score_matches` (player: participant; admin: own, participant; super admin: all). `manage_presence` (admin: own; super admin: all).

## Version history

### session_history (append-only)
| column | type | notes |
|---|---|---|
| id | bigserial PK | |
| session_id | uuid FK sessions ON DELETE CASCADE | |
| version | int | unique with session_id |
| action | text | `session_created`, `session_updated`, `player_added`, `player_removed`, `match_added`, `match_edited`, `match_deleted`, `session_closed`, `session_reopened` (super admin only) |
| actor_id | uuid null | |
| actor_name | text | snapshot |
| at | timestamptz default now() | |
| changes | jsonb | `{ "before": {...}, "after": {...} }` for the affected row |
| snapshot | jsonb | full session state at this version: session fields, players, matches with players and scores |

UI diffs `snapshot[v]` against `snapshot[v-1]` for a readable summary and uses `changes` for the headline line.

## Views and public functions
- `live_sessions()` returns open and unexpired sessions with players, matches (names and scores only), and no ids of users beyond display names.
- `standings` is computed in SQL from `matches` and `match_players` and returned within session payloads.

## Venues (2026-12-23)
`venues(id uuid, name text unique on lower(name), created_by, created_at)`, RLS-locked. `sessions.venue_id uuid null → venues on delete set null`. `sessions.title` may be empty.

## Courts (2026-12-23)
`court_types(id, name unique on lower(name))` seeded Wooden, Synthetic. `courts(id, venue_id → venues cascade, name, court_type_id → court_types null, created_by, created_at)`, unique `(venue_id, lower(name))`. `venues.location text null`. `sessions.court_id null → courts on delete set null`. All RLS-locked. Permission `manage_venues` (admin, super_admin).

## External IDs
`users.external_ids`, `venues.external_ids`, `courts.external_ids`: `jsonb not null default '{}'`, an object of app name to that app's ID (string), e.g. `{"playo": "438fa85a-…"}`. Unique per app and table (partial index on `external_ids->>'playo'`; add one per new app). `courts.venue_id` references `venues(id)` (cascade), so a court's ID is only meaningful within its venue.

## session_organisers
`session_organisers(session_id → sessions cascade, user_id → users cascade, added_by → users null, created_at)`, primary key `(session_id, user_id)`, RLS-locked. A trigger adds the creator on insert; another removes a non-creator who leaves `session_players`. The `own` scope of `role_permissions` means "has a row here".

Courts are unique on `(venue_id, lower(name), court_type_id)`, nulls not distinct (FR-170).

## session_courts
`session_courts(session_id → sessions cascade, court_id → courts cascade, position smallint, locked bool)`, primary key `(session_id, court_id)`, RLS-locked. Replaces `sessions.court_id`. `locked` marks courts that came from a linked game (FR-172).

Courts are unique on `(venue_id, app_court_key(name), court_type_id)` (FR-175).

## playo_reads
`playo_reads(user_id, game_id, game jsonb, read_at)`, written only by `playo_record` (service role), RLS-locked (FR-178).
