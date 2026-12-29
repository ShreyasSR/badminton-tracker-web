# Tasks: Badminton Tracker

Legend: `[ ]` todo, `[x]` done, `[P]` can run in parallel. Update this file with every change (constitution, Governance).

## Phase 0: Spec
- [x] T001 Constitution (`.specify/memory/constitution.md`)
- [x] T002 Spec, plan, research, data model, RPC contracts, quickstart
- [x] T003 Confirm the two open assumptions in spec.md (super admin bypasses window; players cannot delete matches)
- [x] T004 Remove the superseded single-document `schema.sql` (open policies, never applied)

## Phase 1: Foundation (US: all)
- [x] T010 `supabase/migrations/…_schema.sql`: tables (applied to remote 2026-12-19), constraints, unique `lower(username)`, enable RLS, revoke all from anon/authenticated
- [x] T011 `supabase/migrations/…_permissions.sql`: seed (applied 2026-12-19) roles, permissions, role_permissions, and `can(user, perm, game)`

## Phase 2: Auth (FR-002, FR-014)
- [x] T020 `supabase/migrations/…_auth.sql`: `login`, `logout`, `whoami`, token hashing, lockout (applied; `db/tests_auth.sql` passes)
- [x] T021 `db/seed_super_admin.example.sql`; super admin created from the gitignored `.local.sql` copy

## Phase 3: Users (US6, FR-003/004/008/015)
- [x] T030 `supabase/migrations/…_users.sql`: list, create, update, reset passcode, delete, list roles, last-super-admin guard (applied; `db/tests_users.sql` passes). Also made `game_players.user_id` nullable/SET NULL
- [x] T031 `admin.html`, `assets/app.js`, `assets/style.css` (login, user table, add/edit/delete, reset passcode, roles view). Browser check pending until the super admin is seeded (T021)

## Phase 4: Games and matches (US2, US3, US7, FR-005–010)
- [x] T040 `supabase/migrations/…_games.sql`: `app_write_version` (bump, history, snapshot), `app_game_for_write` (lock, permission, window, version), `app_standings` (works on any snapshot), `app_game_payload`
- [x] T041 Game RPCs: create, update, set players, close, reopen, delete
- [x] T042 Match RPCs: add, edit, delete with validation (each team 1–2 players: 1v1, 1v2, 2v1, 2v2; used by both add and edit)

## Phase 5: Reads (US1, US4, US5, FR-001/011/012/013)
- [x] T050 `get_live_games` (public form, no user ids), `my_games`, `get_game`
- [x] T051 `get_game_history`, `get_game_version` (`db/tests_reads.sql` passes)

## Phase 6: UI
- [x] T060 `assets/app.js` (client, session in localStorage, rpc wrapper, error mapping); polling lives in `index.html`
- [x] T061 `index.html`: single page with tabs (Live, My games, New game, Log in/Account); Spotify-inspired dark theme from `DESIGN.md`; live games, standings, login, my games, create game, match entry (UI hint and validation: 1v1, 1v2, 2v1, 2v2; the original tracker only allowed equal sizes)
- [x] T062 History panel: timeline, before/after, view version N

## Phase 7: Verify and deploy
- [x] T070 `db/tests_auth|users|games|reads.sql`: allow/deny matrix, anon lockdown, conflict, window, lockout (all pass on remote)
- [x] T071 Quickstart checklist run by the owner in a browser (2026-12-19)
- [ ] T072 Enable GitHub Pages (personal account `ShreyasSR`)

## Phase 8: Improvements (2026-12-19)
- [x] T080 Migration 11: `games.starts_at`, `schedule_games` permission, `create_game(..., p_starts_at)`, `not_started` check, `is_upcoming`, `list_players` username (+ tests in `db/tests_games.sql`)
- [x] T081 Player search picker (new game, edit game): name + @username in different colours, removable chips
- [x] T082 Form footer layout for Save/Cancel on every form (user page and admin page)
- [x] T083 Bordered sections and scrollable standings/matches/history on every screen
- [x] T084 Match filter drawer: Player and Pair panes, own entries first; filter also narrows history
- [x] T085 Scheduled games UI: super admin start-time picker (max 7 days), Upcoming section, upcoming card state
- [x] T086 Re-run headless end-to-end test and all SQL tests

## Phase 9: Improvements (2026-12-19, round 2)
- [x] T090 Poll interval 60 s + Refresh now (FR-022)
- [x] T091 Profile icon in nav, right-aligned (FR-023)
- [x] T092 Account screen: administration list rows (FR-024)
- [x] T093 Migration 12: admins get add_users/edit_users limited to players; tests (FR-025)
- [x] T094 Inline "Add as new user" in the player picker (FR-026) and `admin.html` open to admins (no delete, players only)
- [x] T095 Re-run SQL suites and headless end-to-end

## Phase 10: Self-service passcode (2026-12-19)
- [x] T100 Migration 13: `change_passcode` + tests in `db/tests_auth.sql`
- [x] T101 Account screen: Change passcode section (current, new, confirm)

## Phase 11: Passcodes, attendance, match states (2026-12-19)
- [x] T110 Migration 14: 6-digit passcode rule (+ tests, prompt text everywhere)
- [x] T111 Migration 15: match status, live counters (0–50), `score_matches`, standings count completed only, score cap 50 (+ tests)
- [x] T112 Migration 16: attendance (`game_presence`, check in/out, save, `get_attendance`) (+ tests)
- [x] T113 UI: passcode prompt and numeric inputs (change passcode, admin page, inline add user)
- [x] T114 UI: match status selector, auto-select Completed at 21, live counters, Complete match highlighted only at 21+ with a 2-point lead, 50 cap in inputs
- [x] T115 UI: Attendance section (check in/out, check in all, edit batches) and admin-only standings columns
- [x] T116 Re-run all SQL suites and headless end-to-end

## Phase 12: No-show, selection, admins (2026-12-19)
- [x] T120 Migration 17: `no_show` marks, auto no-show, payload flags (`here`, `no_show`, `admins`), `mark_no_show` (+ tests)
- [x] T121 UI: No-Show status and button in Attendance; tags in standings
- [x] T122 UI: match form lists checked-in players only, with the light note
- [x] T123 UI: admins shown with a gear-and-wrench icon (header + next to names)
- [x] T124 Headless end-to-end for rounds 3 and 4 (passcodes, states, counters, attendance, no-show, selection, admins)

## Phase 13: Origin gate (2026-12-19)
- [x] T130 Migration 19: `app_config`, `app_pre_request`, enable via `pgrst.db_pre_request` (+ `db/tests_origin.sql`)
- [x] T131 Verify with curl (allowed, other, missing origin) and re-run headless end-to-end with an Origin header

## Phase 14: Mobile polish (2026-12-19)
- [x] T140 Two-per-row name cards with truncation and tap-to-expand (upcoming players, match selection, picker chips)
- [x] T141 Asset version query string; README note on bumping it
- [x] T142 Admins line: gear stays with the name when wrapping

## Phase 15: End time and auto check-out (2026-12-20)
- [x] T150 Migration 20: `ends_at`, grace window, payload flags, auto check-out, `game_ended`, data fix for the PlayZone game (+ tests)
- [x] T151 UI: end time in New game and Edit game; header/badge countdown and grace state
- [x] T152 UI: attendance after end (Checked out), match form lists attendees during grace
- [x] T153 Verify the backfill on the real game and re-run all suites

## Phase 16: Auto-close and match rows (2026-12-21)
- [x] T160 Migration 22: `pg_cron` job, `app_auto_close_games`, "System" actor in history (+ tests)
- [x] T161 UI: history wording for automatic close
- [x] T162 UI: vertical match rows (winner on top, grey loser), sorted names everywhere, pencil/trash icon buttons
- [x] T163 Update headless tests and re-run all suites

## Phase 17: Past games and repeat matches (2026-12-22)
- [x] T170 Migration 23: `backdated`, `backdate_games`, config limits, create_game for the past, exclusions from public reads, auto-close keyed to the entry window (+ tests, incl. granting the permission to admin)
- [x] T171 UI: New game start mode (Now / Later / Past) for permitted users; past games under My games
- [x] T172 UI: repeat icon on every match; Repeat last in the Add match form
- [x] T173 Headless tests and regression runs

## Phase 18: Rename games (2026-12-22)
- [x] T180 Migration 24: `rename_game` (+ tests)
- [x] T181 UI: pencil next to the title with an inline editor, for owner admin (current games) and super admin (any game)
- [x] T182 Headless test and regression runs

## Phase 19: Past game attendance and header layout (2026-12-22)
- [x] T190 Migration 25: create_game adds start-to-end presence for back-dated games (+ tests)
- [x] T191 Header: badge wraps below the title on narrow screens

## Phase 20: Voice entry (2026-12-22)
- [x] T200 Migration 26: `voice_matches` permission, `voice_usage`, `voice_daily_limit`, `voice_begin` (+ SQL tests)
- [x] T201 Edge Function `voice-match` (audio checks, session via RPC, Gemini Decisions, error mapping, CORS, timeouts)
- [x] T202 Deploy: secret, function; end-to-end test with synthesized speech
- [x] T203 UI: mic button, recorder + WAV conversion, countdown, processing animation, prefill, warnings, every error message
- [x] T204 Headless tests (stubbed recorder against the live function) and regression runs

## Phase 21: Voice log (2026-12-22)
- [x] T210 Check the Gemini response for cost (none: tokens only)
- [x] T211 Migration 27: `voice_log`, `voice_record` (service role only) + SQL tests
- [x] T212 Edge Function logs every attempt (non-blocking) and the function is redeployed
- [x] T213 End-to-end check: rows appear for success, errors and rate limit; nothing for unknown sessions

## Phase 22: Voice limits per role and usage display (2026-12-22)
- [x] T220 Migration 28: `voice_daily_limits` (default 30, super admin 100), `voice_begin` uses it (+ tests)
- [x] T221 Edge Function returns `tokens`; redeploy
- [x] T222 UI: tokens and approximate cost (rupees, 4 decimals) in the form's message line; verified at phone width
- [x] T223 Tests and regression runs

## Phase 23: Rename game to session (roadmap phase 0, 2026-12-23)
- [x] T230 Migration 29 generated from the live definitions; rehearsed with the SQL suites in a rolled-back transaction
- [x] T231 Frontend, Edge Function and tests renamed
- [x] T232 Release (needs user go-ahead): back up, apply migration, redeploy function, push, run all suites

## Phase 24: Roadmap phase 1 (2026-12-23)
- [x] T240 Migration 30: score cap 30, draws, `drawn` in standings (+ tests); Edge Function scores 0 to 30
- [x] T241 UI: draws, shared ranks, no nested scroll, fitting table, less clutter, ended wording, Schedule label
- [x] T242 Browser tests, phone width check, release on user go-ahead

## Phase 25: Roadmap phase 2 (2026-12-23)
- [x] T250 Split the page script into `assets/js/` (browser runs identical)
- [x] T251 Match entry sheet, pairing cards, winner + loser score, save label, rematch / next, add result
- [x] T252 Browser tests, phone width check, release on user go-ahead

## Phase 26: Roadmap phase 3 (2026-12-23)
- [x] T260 Migration 32: `my_stats` (+ tests)
- [x] T261 Card results, avatars, section order, Your stats
- [x] T262 Browser tests, phone width check, release on user go-ahead

## Phase 27: Fewer reads and pagination (2026-12-23)
- [x] T270 Local test stack and runner (`tests/local/`)
- [x] T271 Migration 35: paginated `my_sessions` (+ tests)
- [x] T272 Page: per-screen fetching, caching, patched saves, View more
- [ ] T273 Call counts before/after, all tests, release on user go-ahead

## Phase 28: Roadmap phase 4 (2026-12-23)
- [x] T280 Browser tests in `tests/e2e/` with a one-command runner
- [x] T281 Migration 36: `restore_match`, `recent_players` (+ tests)
- [x] T282 Bottom bar, Manage mode, undo
- [x] T283 New session: venue, recent players, same as last time, duration chips
- [x] T283a Venues table, optional title, card layout (migration 37)
- [x] T283b Courts, court types, location, venue manager (migration 38); 2v1 / 1v2 split
- [x] T284 Tests, phone width check, released on user go-ahead (with 2v2 / 1v1 / 1v2 switch, expired-login fix, card action layout)

## Change Log
- 2026-12-23: Phase 26 released (migrations 32 to 34): card results, own stats screen with format filters and sortable tables.
- 2026-12-23: Phase 24 released (migrations 30 and 31, function redeployed).
- 2026-12-23: Phase 23 released (migration 29, df0c565); SQL suites and browser runs pass on the live project.
- 2026-12-22: Phase 22 done (migration 28, function redeployed): daily voice limit by role (30 default, 100 super admin); tokens and approximate cost (rupees, 4 decimals) shown after a voice call. Checked at phone width.
- 2026-12-22: Phase 21 done (migration 27, function redeployed): `voice_log` with user, game, outcome and input tokens; no cost field exists in Google's response. Not yet committed or pushed.
- 2026-12-22: Phase 20 done (migration 26, Edge Function `voice-match`, mic UI). Verified with synthesized speech against the live function and `e2e12` (stubbed microphone). Not yet committed or pushed.
- 2026-12-22: Phase 18 done (migration 24 + UI): `rename_game` and a pencil next to the game title (owner admin for current games, super admin for any game). SQL suites and headless runs (`e2e11` plus regressions) pass. Not yet committed or pushed.
- 2026-12-22: Phase 17 done (migration 23 + UI): past games behind `backdate_games`, repeat icon on every match, Repeat last in Add match, auto-close keyed to the entry window. SQL suites and headless runs (`e2e10` plus regressions) pass. Not yet committed or pushed.
- 2026-12-21: Phase 16 done: `app_auto_close_games` + pg_cron job every 5 minutes (migration 22; history actor "System"); stacked winner-first match rows with sorted names; pencil/trash icon buttons. SQL suites and headless runs (`e2e9` plus regressions) pass. Not yet committed or pushed.
- 2026-12-20: Picker: already-added players are shown as "Already added" (not hidden); add-new offered only when nothing matches (FR-046). Headless tests pass. Not yet committed.
- 2026-12-20: Phase 15 done (migration 20 + UI): game end time, 30-minute entry grace, automatic check-out, `game_ended`; real PlayZone game set to end 20:00 IST 19 Dec with all 12 batches ended then. SQL suites and headless runs (`e2e7`) pass. Not yet committed or pushed.
- 2026-12-19: Admin Users card: removed the gap (blank err/ok lines), added search (name, username, role). Headless test passes. Not yet committed.
- 2026-12-19: Phase 14 done: name cards (2 per row, ellipsis, tap to expand), asset version tags, admins line wraps with the gear attached. Headless tests pass. Not yet committed.
- 2026-12-19: Origin gate live (migration 19 + `db/enable_origin_gate.sql`): other origins and requests without an Origin get HTTP 403; GitHub Pages and localhost:8000 work. Headless tests now send the Pages origin. Not yet committed.
- 2026-12-19: `admin.html`: Edit and Passcode now open a pop-up card headed with the user's name, @username and role badge (Esc / backdrop / Cancel close it); the user list stays intact with the edited row highlighted. Verified headlessly. Not yet committed.
- 2026-12-19: Bug fix: form errors (empty team, bad scores, server errors) now show inside the New match / Edit game form above the buttons (previously at the bottom of the card, out of view); specific messages for each team. Verified headlessly.
- 2026-12-19: Phases 11 and 12 done (migrations 14-17 + UI). SQL suites pass; headless end-to-end scripts for passcodes, states, counters, attendance, no-show, checked-in-only selection and public admins pass; test data removed. Not yet committed or pushed.
- 2026-12-19: Phase 10 done: `change_passcode` (migration 13) and the Account screen section; SQL auth tests and a headless end-to-end run pass; test data removed. Not yet committed or pushed.
- 2026-12-19: Phase 9 done (migration 12 + UI): 60 s refresh with Refresh now, profile icon nav, Account admin list row, admins may add/update players only (no delete), inline add-user from the picker. `db/tests_users.sql` extended; headless end-to-end passes; test data removed. Not yet committed or pushed.
- 2026-12-19: Phase 8 done (migration 11 + UI). New: search picker, form footers, bordered scrollable sections, player/pair filters, scheduled games. Verified with SQL suites and a headless end-to-end run (`e2e2`) against the live project; test users and games removed afterwards. SQL tests made independent of real data. Not yet committed or pushed.
- 2026-12-19: Pre-publish review: no secrets in tracked files, `.gitignore` covers `*.local.sql`, `.env`, `supabase/.temp`. Added README. Only T072 (GitHub Pages) remains.
- 2026-12-19: History made easier to find. Matches that were edited show an "edited <time>" marker and a per-match History button (shows just that match's add/edit/delete entries, with "Show whole game"). Game action buttons (Add match, Edit game, History, Close) moved above the standings. Verified headlessly for both admin and player editors.
- 2026-12-19: Phase 6 done. UI is a single page with tabs, styled from `DESIGN.md` (Spotify, via `npx getdesign@latest add spotify`). Migration 10 adds `get_live_games(p_token)` (full payload for games the caller can view, public form otherwise) and `list_players` (participant picker for admins). Verified end to end with a headless run (jsdom) of the real page against the live project: login errors, create game, anonymous read-only view, add/edit match, tie validation, history diff and version view, stale-version conflict plus retry, close, My games, logout. Test users and games were deleted afterwards.
- 2026-12-19: Phase 5 done (migration 9). Public live output strips user ids and `created_by`. Latest-version standings equal live standings (SC-004 verified in tests).
- 2026-12-19: Phase 4 done (migrations 6–8). `db/tests_games.sql` passes on remote (formats, permissions, owner scope, window, versions, history, cascade, user deletion). Added `app_standings(snapshot)` so historical versions get standings too; `matches` timestamps use `clock_timestamp()`.
- 2026-12-19: Phase 3 done: user RPCs applied and tested (create/edit/reset/delete, case-insensitive usernames, forbidden for non-super-admins, last-super-admin guard, session revocation). `admin.html` and shared `assets/app.js` written. Live API check with the publishable key: direct table reads denied, helpers not exposed.
- 2026-12-19: Match formats now 1v1, 1v2, 2v1, 2v2 (spec, data model, contracts, tasks updated). No schema change needed.
- 2026-12-19: Applied auth migration (login returns `{ok:false,error}` instead of raising so failed attempts persist). Auth tests pass on remote and roll back.
- 2026-12-19: Linked Supabase project plpyasirkjygoxpyueap; applied migrations 1–3 and verified lockdown (0 table grants to API roles, RLS on all tables, 3 roles / 12 permissions / 28 grants seeded). SQL moved from `db/` to `supabase/migrations/`.
- 2026-12-19: Phase 1 SQL written (`db/001`, `db/002`), not yet applied. Replaced `view_all_games` with scope-driven `view_games`; `match_players` gets a `slot` column.
- 2026-12-19: Initial task list.

## Phase 29: Session screen (before live scoring)
- [x] T285 Summary cards on Live and My sessions; open a session on its own screen (FR-111)
- [x] T286 Slim fixed header with Back and Manage (FR-112)
- [x] T287 Phone Back button, scroll position, reload, missing session (FR-113)
- [x] T288 "+" adds a match inside a session (FR-114)
- [ ] T289 Tests, 320/360px check, release on user go-ahead

## Phase 30: Usability round from preview feedback
- [x] T290 Cards: Leading, Add match, avatars (FR-115, FR-116)
- [x] T291 Session screen, match rows, attendance (FR-117–FR-119)
- [x] T292 Stats and account; migration 40 for the trend (FR-120–FR-122)
- [ ] T293 Tests, 320/390px check, release on user go-ahead

## Phase 31: Visual polish
- [x] T294 Less green, no outer panels, page names, logo, score typeface (FR-123-FR-126)

## Phase 32: Form and session refinements
- [x] T295 FR-127-FR-133

## Phase 33: User admin and ended sessions
- [x] T296 FR-134-FR-142, migration 41

## Phase 34: Loading
- [x] T297 Centred log in and loading screen with Retry (FR-143)

## Phase 35: Standings and match form tidy-up
- [x] T298 FR-144, FR-145

## Phase 36: Match form and log in
- [x] T299 FR-146, FR-147

## Phase 37: Player picker and card time
- [x] T300 FR-148, FR-149

## Phase 38: Stats tables minimum
- [x] T301 FR-150, migration 42
- [x] T302 Released together with FR-151
- [x] T303 FR-151

## Phase 39: External IDs
- [x] T309 `external_ids` columns (FR-159), existing venue and players filled from a Playo game

## Phase 39b: Open session creation
- [x] T304 Player permissions for own sessions (FR-152)
- [x] T305 Overlap warning (FR-153)
## Phase 40: Import from Playo
- [x] T306 Server function reading a game link (FR-154, FR-155)
- [x] T307 Playo IDs for users and venues, import screen, new accounts (FR-154, FR-156, FR-157)
- [x] T308 Refresh from Playo (FR-158)
- [x] Released: migrations 44-47 and playo-import

## Phase 41: Session admins
- [x] T310 FR-160-FR-163, migration 46
- [x] T311 FR-164 clash message

## Phase 42: Organisers and owner-controlled links
- [x] T312 Rename to organiser / co-organiser (FR-160-FR-163)
- [x] T313 Confirm and unlink, migration 47 (FR-165, FR-166)

## Phase 43: New session header
- [x] T314 FR-167, FR-168
- [x] T315 Phone Back button on New session (FR-168)
- [x] T316 Court type on the import form (FR-169)

## Phase 44: Court types
- [x] T317 Empty venue on New session (FR-100), FR-169, FR-170, migration 48

## Phase 45: Courts and linking
- [x] T318 FR-171, FR-172, migration 49
- [x] T319 FR-173, FR-174
- [x] T320 FR-175–FR-178, migration 50

## Phase 46: Stats by date
- [x] T321 FR-179–FR-181, migration 51
- [x] T322 Paged match list, Partners & opponents box, 1v2 filter restored (FR-106, FR-181), migration 52
- [x] T323 FR-182, migration 53
