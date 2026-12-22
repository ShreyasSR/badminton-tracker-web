# 🏸 Badminton Tracker

Live badminton scores and standings, hosted free on GitHub Pages with a Supabase Postgres backend. No server of its own.

- `index.html`: live games, My games, New game, login
- `admin.html`: user management (super admin only)
- `supabase/migrations/`: schema, permissions, and all RPC functions (`supabase db push --remote`)
- `db/tests_*.sql`: rollback-only SQL tests (`supabase db query --remote --yes -f db/tests_games.sql` should end with `TESTS_PASSED`)
- `db/seed_super_admin.example.sql`: copy to `seed_super_admin.local.sql` (gitignored), fill in, run once
- `specs/001-badminton-tracker/`: spec, data model, RPC contracts, tasks (Spec Kit layout)
- `DESIGN.md`: Spotify-inspired design reference

## How it works
All tables are locked. The browser only calls Postgres functions with a session token from `login`. Roles and permissions live in tables (`roles`, `permissions`, `role_permissions`). Every game change is versioned and recorded in `game_history`. Live games are public and read-only; games last 4 hours.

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

## Letting admins create past games
Past games are controlled by the `backdate_games` permission (super admin only by default). To allow admins:
```sql
insert into role_permissions (role, permission, scope) values ('admin', 'backdate_games', 'all');
```
To take it away again: `delete from role_permissions where role = 'admin' and permission = 'backdate_games';`. Limits live in `app_config`: `backdate_max_days` (default 365) and `backdate_entry_hours` (default 24). Users see the change after their next login.
