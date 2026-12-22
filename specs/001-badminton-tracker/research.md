# Research & Decisions

## D1: Custom passcode auth in Postgres vs Supabase Auth
- **Decision**: Custom `users` / `sessions` tables with bcrypt and RPCs.
- **Why**: Supabase Auth user creation needs the service-role key, which can't live in a static page. Username + passcode, with the super admin choosing usernames, maps directly onto our own table.
- **Rejected**: Supabase Auth with synthetic emails (needs a server or Edge Function for admin-created users); passcode-only login (low entropy, uniqueness leaks other users' passcodes).
- **Risk**: We own brute-force protection, so we have a `login_attempts` lockout, and sessions are stored hashed.

## D2: Polling vs Supabase Realtime for live games
- **Decision**: Poll `get_live_games()` every 60 seconds (was 5 s; reduced to limit database load), plus on tab focus, after the user's own actions, and via a Refresh now button.
- **Why**: Realtime requires table-level SELECT policies, which would expose private history and conflict with fully locked tables.
- **Trade-off**: Up to 60 s latency for other people's changes, acceptable for badminton. Poll only while the tab is visible.

## D3: Permissions as data
- **Decision**: `roles`, `permissions`, and `role_permissions(scope)`, with one `can()` function.
- **Why**: Requested explicitly (add_users, edit_games, ...), and scopes (`own`, `participant`, `all`) express "admins manage own games only" and "participants edit their games" without special cases.

## D4: Versioned history with full snapshots
- **Decision**: `games.version` plus append-only `game_history` with `changes` (before/after) and a full `snapshot`.
- **Why**: Games are small (tens of matches), so snapshots are cheap and make "state at version N" and diffs trivial. `expected_version` doubles as optimistic concurrency control.
- **Rejected**: Reconstructing state by replaying events (more code, more bugs); row-level triggers per table (harder to attach a meaningful action and actor).

## D5: Deleting users with history
- **Decision**: Hard delete is allowed (super admin only). `match_players.user_id` and `games.created_by` use `ON DELETE SET NULL`, with `display_name` snapshots so history still reads correctly. Deactivation is the soft alternative.

## D6: Time window is computed
- **Decision**: `expires_at` stored on the game and compared with `now()` in each RPC. No cron or scheduled closing.
- **Why**: Fewer moving parts, and it works on the free tier even when the project is idle.

## D8: Origin allowlist
- **Decision**: A `db_pre_request` gate that rejects browser requests whose `Origin` is not on `app_config.allowed_origins`.
- **Why**: Supabase has no allowed-origins or IP setting for its web API (CORS answers `*`, any origin is accepted; verified). A pre-request function is the supported hook.
- **Limits**: Non-browser clients can fake or omit headers (omitted is rejected, faked is not). It stops other websites from calling the API with the public key from a visitor's browser. It does not replace RLS, role checks, or lockouts. IP restriction was rejected: visitors' IPs are arbitrary and Network Restrictions only cover direct database connections (paid).
- **Operate**: add an origin with `update app_config set value = value || '"https://example.com"' where key = 'allowed_origins';`. Disable everything with `alter role authenticator reset pgrst.db_pre_request; notify pgrst, 'reload config';`.

## D9: Automatic closing
- **Decision**: A `pg_cron` job (`auto-close-games`, every 5 minutes) calls `app_auto_close_games()`, which closes games one hour after `ends_at` and writes a normal version/history entry attributed to "System".
- **Why**: a database never acts on its own; without a scheduled job a game would stay `open` forever after its window. pg_cron is available on the free tier.
- **Operate**: `select * from cron.job_run_details order by start_time desc limit 5;` shows runs; `select cron.unschedule('auto-close-games');` turns it off.

## D7: Spec Kit usage
- **Decision**: Hand-authored Spec Kit layout (`.specify/memory/constitution.md`, `specs/001-badminton-tracker/*`). The `specify` CLI is not required. `specify init --here --integration <agent>` can be run later to add the slash commands without changing these files' structure.
