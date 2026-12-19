# Badminton Tracker Constitution

## Core Principles

### I. Zero-Server Hosting
The app is static files served by GitHub Pages plus a Supabase Postgres database. No Edge Functions, no custom backend. Anything that needs trust runs inside Postgres (RPC functions), never in the browser.

### II. Database Is the Authority
Every table is locked: `anon` and `authenticated` roles get no direct table access. All reads and writes go through `SECURITY DEFINER` RPC functions or narrow public views. Authorization (role, scope, 4-hour window, version check) is enforced in SQL, not in JavaScript.

### III. Permission-Driven Roles
Capabilities are data (`roles`, `permissions`, `role_permissions`), not hard-coded `if role = 'admin'` branches. Adding a capability means inserting rows, not rewriting functions.

### IV. Every Game Change Is Versioned
Any mutation to a game (metadata, participants, matches, close) bumps `games.version` and writes an immutable `game_history` row. History is append-only. Writers must send `expected_version` so concurrent edits are rejected instead of overwriting.

> **Scope of Principle IV:** it covers the game record (metadata, participants, matches, close). Two things are deliberately outside the version history: attendance batches (audited by `updated_by`/`updated_at`, so check-ins never cause edit conflicts) and live score counters (atomic, no sequence stored).

### V. No Secrets in Git
The repo contains only the public Supabase URL and anon key. Passcodes, the super-admin seed passcode, and the service-role key never appear in committed files.

### VI. Simple Static Front End
Plain HTML/CSS/JS, no build step. One shared `app.js` module for RPC calls and session handling. Mobile-first, dark-mode aware (as in the original tracker).

## Constraints
- Live games are public and read-only for anonymous visitors; finished games are private to participants, owning admin, and super admin.
- Game edit window is 4 hours from creation. Super admin may override after expiry.
- Hard deletes (users, games) are super admin only.

## Governance
This constitution and `specs/001-badminton-tracker/` are the source of truth. Any change to behavior, schema, or RPC contracts updates the spec first, then `tasks.md` status, then code. Amendments are recorded in the spec's Change Log.

**Version**: 1.0.0 | **Ratified**: 2026-12-19
