# Implementation Plan: Badminton Tracker

**Spec**: [spec.md](spec.md) | **Data**: [data-model.md](data-model.md) | **Contracts**: [contracts/rpc.md](contracts/rpc.md) | **Research**: [research.md](research.md)

## Technical Context
- **Front end**: Static HTML/CSS/JS, no build step, `@supabase/supabase-js` v2 from CDN (RPC calls only).
- **Back end**: Supabase Postgres (free tier), `pgcrypto`, SQL functions.
- **Hosting**: GitHub Pages from `main` / root.
- **Testing**: SQL test script run in the Supabase SQL editor (allow and deny per permission, version conflict, window expiry, anon table access denied). Manual browser checklist in `quickstart.md`.
- **Performance**: Under 100 users and under 50 matches per session, so snapshots and polling are fine.

## Constitution Check
| Principle | Status |
|---|---|
| I Zero-server | Pass (no Edge Functions) |
| II DB is authority | Pass (RLS on, no policies, RPC only) |
| III Permission-driven roles | Pass (`role_permissions`) |
| IV Versioned changes | Pass (`session_history`, `expected_version`) |
| V No secrets in git | Pass (seed uses placeholder) |
| VI Simple static front end | Pass |

## Project Structure
```
.specify/memory/constitution.md
specs/001-badminton-tracker/{spec,plan,research,data-model,quickstart,tasks}.md
specs/001-badminton-tracker/contracts/rpc.md
supabase/migrations/   timestamped SQL, applied with `supabase db push --remote`
  20261219000001_schema.sql, 20261219000002_permissions.sql, 20261219000003_revoke_trigger_fn.sql
  (next: auth, users, sessions, public reads)
db/seed_super_admin.sql   placeholder passcode, run manually (not a migration, never committed with real values)
db/tests.sql               allow/deny matrix
index.html                live sessions + login + my sessions + history
admin.html                super admin user management
assets/app.js             supabase client, session, rpc helpers
assets/style.css          shared styles (Spotify-inspired dark theme, see /DESIGN.md)
```

## Phases
1. **Foundation**: schema, lockdown, permissions seed, `can()`.
2. **Auth**: login, login sessions, lockout, super admin seed.
3. **Users + admin page**: user RPCs, `admin.html`.
4. **Sessions + matches**: RPCs with version and history writer.
5. **Public + private reads**: live polling, my sessions, history.
6. **UI**: `index.html` (live, login, my sessions, create session, History button), shared `app.js`.
7. **Verification and deploy**: test script, GitHub Pages setup, quickstart run-through.

## Risks
- A mistake in a `SECURITY DEFINER` function can bypass authorization, so every function sets `search_path`, validates the token first, and is covered by deny tests.
- Accepted linter warnings: Supabase lints `0028`/`0029` (`anon`/`authenticated` can execute `SECURITY DEFINER` functions) fire for every RPC in `contracts/rpc.md`. This is intentional: the app has no Supabase Auth, and each RPC validates `p_token` and permissions in SQL. `app_pre_request` is also flagged; it must stay executable because PostgREST calls it as the `db_pre_request` hook, and it only validates the request origin. Non-RPC helpers (trigger functions, `app_user_json`, `rls_auto_enable`) have `EXECUTE` revoked and set `search_path`.
- The anon key is public by design, so the safety of the whole system rests on the lockdown in `001_schema.sql` and is checked by SC-002.
