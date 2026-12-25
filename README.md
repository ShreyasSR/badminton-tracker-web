# 🏸 Badminton Tracker

Live badminton scores and standings, hosted free on GitHub Pages with a Supabase Postgres backend. No server of its own.

- `index.html`: live sessions, My sessions, New session, login
- `admin.html`: user management (super admin only)
- `supabase/migrations/`: schema, permissions, and all RPC functions (`supabase db push --remote`)
- `db/tests_*.sql`: rollback-only SQL tests (`supabase db query --remote --yes -f db/tests_sessions.sql` should end with `TESTS_PASSED`)
- `db/seed_super_admin.example.sql`: copy to `seed_super_admin.local.sql` (gitignored), fill in, run once
- `specs/001-badminton-tracker/`: spec, data model, RPC contracts, tasks (Spec Kit layout)
- `DESIGN.md`: Spotify-inspired design reference

## How it works
All tables are locked. The browser only calls Postgres functions with a session token from `login`. Roles and permissions live in tables (`roles`, `permissions`, `role_permissions`). Every session change is versioned and recorded in `session_history`. Live sessions are public and read-only; sessions last 4 hours.

The Supabase URL and publishable key in `assets/app.js` are public by design. Never commit the service-role or secret key.

## Deploy
GitHub repo → Settings → Pages → Deploy from branch → `main` / root.

## Allowed origins
The API gate (`app_pre_request`) accepts browser calls only from the origins in `app_config.allowed_origins` (GitHub Pages, `http://localhost:8000`, `http://127.0.0.1:8000`). To add one (for example a LAN address when testing on a phone):
```sql
update app_config set value = value || '"http://192.168.1.20:8000"' where key = 'allowed_origins';
```
To turn the gate off: `alter role authenticator reset pgrst.db_pre_request; notify pgrst, 'reload config';`. It is a deterrent against other websites, not a security boundary (see `specs/001-badminton-tracker/research.md`, D8).

## Deploying changes
`index.html` and `admin.html` load `assets/style.css?v=…` and `assets/app.js?v=…`. Bump the version before every push so phones do not keep a stale cached copy:
```bash
sed -i '' "s/?v=[0-9]*/?v=$(date +%Y%m%d%H%M)/g" index.html admin.html
```

## Letting admins create past sessions
Past sessions are controlled by the `backdate_sessions` permission (super admin only by default). To allow admins:
```sql
insert into role_permissions (role, permission, scope) values ('admin', 'backdate_sessions', 'all');
```
To take it away again: `delete from role_permissions where role = 'admin' and permission = 'backdate_sessions';`. Limits live in `app_config`: `backdate_max_days` (default 365) and `backdate_entry_hours` (default 24). Users see the change after their next login.

## Voice entry (Edge Function)
Admins can record a result ("Anish Naveen 21, Shreyas Yeshwanth 10") in **Add match** and the form is filled in.

- Code: `supabase/functions/voice-match/index.ts`. It calls the Gemini Decisions API (`gemini-decision-2`).
- One-time setup (the Gemini key lives only as a Supabase secret, never in the repo or the page):
  ```bash
  supabase secrets set GEMINI_API_KEY=<your key> APP_PUBLISHABLE_KEY=<the publishable key from assets/app.js>
  supabase functions deploy playo-import --no-verify-jwt --use-api
supabase functions deploy voice-match --no-verify-jwt
  ```
  (`--no-verify-jwt` because the site uses a publishable key; the function checks the app's own session through the `voice_begin` RPC.)
- Allowed sites: `https://shreyassr.github.io` by default; set the `ALLOWED_ORIGINS` secret (comma separated) to change it.
- Who: the `voice_matches` permission (super admin, and admins for sessions they own or play in). Give it to players with `insert into role_permissions values ('player','voice_matches','participant');`
- Limits: `app_config.voice_daily_limits` is a role-to-limit map (`{"default":30,"super_admin":100}`); anyone without an entry, including new users, gets `default`. Change one with `update app_config set value = jsonb_set(value, '{super_admin}', '150') where key = 'voice_daily_limits';`. Recording length `VOICE_MAX_SECONDS` (10) and the wait `VOICE_TIMEOUT_MS` (10000) are constants at the bottom of `assets/app.js`. The function itself gives the model 8 s and accepts clips up to 30 s.
- Usage log: every voice attempt by a signed-in user is a row in `voice_log` (user, session, time, outcome, input tokens; no audio, text, names or cost; Google's response has token counts only). Only the function can write it. Read it in the SQL editor, for example:
  ```sql
  -- calls, successes and tokens per user, last 30 days
  select u.display_name, count(*) calls, count(*) filter (where l.outcome = 'ok') ok, coalesce(sum(l.input_tokens), 0) tokens
  from voice_log l left join users u on u.id = l.user_id
  where l.created_at > now() - interval '30 days' group by 1 order by calls desc;
  -- per session
  select g.title, count(*) calls, coalesce(sum(l.input_tokens), 0) tokens from voice_log l left join sessions g on g.id = l.session_id group by 1 order by 2 desc;
  -- cost = tokens / 1e6 * your current price per 1M input tokens
  ```
- Logs: Supabase dashboard → Edge Functions → voice-match → Logs (outcome code, time and token count only; no audio or names).
- Experiments: `voice/` has the notebook used to design the questions.

## Running tests locally (never against the live project)
Needs Docker. All tests run against a throwaway Supabase on your machine.
```bash
supabase start                      # first run applies every migration to an empty database
supabase migration up --local       # later: apply new migrations
C=$(docker ps --format '{{.Names}}' | grep supabase_db)
for f in sessions reads users auth origin; do docker exec -i $C psql -U postgres -v ON_ERROR_STOP=1 < db/tests_$f.sql 2>&1 | grep -o TESTS_PASSED; done
tests/local/run.sh                  # all browser tests (tests/e2e), or name some: run.sh e2e2 e2e4
                                    # 4 run in parallel, each on a copy of the database (JOBS=1 for one at a time)
supabase stop
```
`tests/local/use-local.js` rewrites the project URL and key and throws if a test tries to reach a hosted project.

After a test run, and on `preview.sh`, the local database gets the test logins and two sessions running from now for 2 hours (`tests/local/seed.sql`).

To look at unreleased changes in a browser, use `tests/local/preview.sh` (local database only). Opening the working copy directly talks to the live database, which may not have the new functions yet.
