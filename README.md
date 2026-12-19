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
