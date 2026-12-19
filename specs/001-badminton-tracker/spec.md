# Feature Specification: Badminton Tracker (Multi-user, Supabase-backed)

**Feature Branch**: `001-badminton-tracker`
**Created**: 2026-12-19
**Status**: Draft (design agreed, schema not yet applied)
**Input**: Host the existing single-file Badminton Tracker on GitHub Pages with Supabase storage, role-based users, time-boxed games, and per-game version history.

## User Scenarios & Testing

### User Story 1 - Watch live games without logging in (Priority: P1)
Anyone opening the GitHub Pages site sees all currently live games, their matches, and standings, refreshed automatically.

**Why P1**: It is the original app's core value and needs no auth.
**Independent Test**: With one open game in the DB, an anonymous browser shows it and updates within ~5s of a new match.

**Acceptance Scenarios**
1. **Given** a game is open and under 4 hours old, **When** anyone loads the site, **Then** it appears under "Live" with standings.
2. **Given** a game is closed or older than 4 hours, **When** an anonymous visitor loads the site, **Then** it is not shown.
3. **Given** a new match is added, **When** 5 seconds pass, **Then** viewers see it without reloading.

### User Story 2 - Admin runs a game (Priority: P1)
An admin logs in, creates a game, adds participants (existing users), and closes it when done.

**Acceptance Scenarios**
1. **Given** an admin is logged in, **When** they create a game with 2+ participants, **Then** it is live with `expires_at = now + 4h` and version 1.
2. **Given** an admin owns a game, **When** they close it, **Then** status becomes `closed`, it leaves the public view, and a history entry is written.
3. **Given** an admin did not create a game, **When** they try to edit or close it, **Then** the request is denied.

### User Story 3 - Participants record and edit matches (Priority: P1)
A player who is a participant of an open game adds matches (1v1, 1v2, 2v1 or 2v2 with scores) and corrects them.

**Acceptance Scenarios**
1. **Given** I am a participant of an open game, **When** I add a match whose players are all participants, **Then** it is saved and the version increments.
2. **Given** I am not a participant, **When** I try to add/edit a match, **Then** it is denied.
3. **Given** the game is closed or expired, **When** a player tries to edit, **Then** it is denied.
4. **Given** I am a player (even a participant), **When** I try to delete a match, **Then** it is denied.
5. **Given** my view is at version N and the game is now at N+1, **When** I submit with `expected_version = N`, **Then** I get a conflict error and the UI refreshes.

### User Story 4 - Players see their own history (Priority: P2)
A logged-in user sees every finished game they participated in, with standings and matches.

**Acceptance Scenarios**
1. **Given** I participated in 3 finished games, **When** I open "My games", **Then** I see exactly those 3.
2. **Given** a finished game I was not part of, **When** I look for it, **Then** it is not visible to me (unless I'm its owning admin or super admin).

### User Story 5 - Per-game edit history (Priority: P2)
On any game I can view, a **History** button opens a timeline: version, time, actor, action, and what changed (before → after). I can inspect the game state at any version.

**Acceptance Scenarios**
1. **Given** a match score was changed from 21–18 to 21–19, **When** I open History, **Then** that version shows both values and who changed it.
2. **Given** a game has versions 1..7, **When** I pick version 4, **Then** I see the game state as of v4.

### User Story 6 - Super admin manages users (Priority: P1)
A super admin uses `admin.html`, logs in with username + passcode, and adds, edits, deactivates, resets passcodes of, and deletes users. The super admin chooses the username at creation.

**Acceptance Scenarios**
1. **Given** I'm super admin, **When** I add a user with username `rahul`, name, role, and passcode, **Then** the user can log in as `rahul`.
2. **Given** username `rahul` exists (case-insensitive), **When** I add `Rahul`, **Then** it is rejected.
3. **Given** I'm an admin or player, **When** I call any user-management function, **Then** it is denied.
4. **Given** I'm the last super admin, **When** I try to delete or demote myself, **Then** it is rejected.

### User Story 7 - Super admin operates on everything (Priority: P2)
Super admin can view, edit, close, and delete any game, including after the 4-hour window.

### Edge Cases
- Window expires mid-edit: the write fails with `window_expired`.
- Deleting a user who has match history: their matches remain, shown by the stored display name (FK `ON DELETE SET NULL` plus `display_name` snapshot).
- Deleting a game removes its matches and history (hard delete, super admin only, confirmed in UI).
- Login brute force: 5 failures per username in 10 minutes locks that username for 10 minutes.
- Ties are not allowed. Each team has 1 or 2 players, so the only formats are 1v1, 1v2, 2v1 and 2v2 (any other combination is rejected), and a player cannot be on both teams.
- Deactivated users cannot log in; existing sessions are revoked.

## Requirements

### Functional Requirements
- **FR-001**: Anonymous visitors MUST see live games (open and `now() < expires_at`) read-only, via a polled public function.
- **FR-002**: Login MUST use username + passcode; passcodes are bcrypt-hashed (min 6 chars); success returns a session token (30-day expiry, stored hashed).
- **FR-003**: Usernames MUST be chosen by the super admin at creation, unique case-insensitively, matching `^[A-Za-z0-9_.-]{3,24}$`.
- **FR-004**: Only `super_admin` MAY create, edit, deactivate, or delete users, and reset passcodes. This is enforced through the `roles` / `permissions` / `role_permissions` tables, with permissions `add_users`, `edit_users`, `delete_users`.
- **FR-005**: A game MUST have an edit window of 4 hours from creation (`expires_at`). After that, or once closed, it is read-only for everyone except `super_admin`.
- **FR-006**: Admins MAY create games and manage (edit, close, add participants, add or edit matches) only games they created. `super_admin` MAY do so on all games.
- **FR-007**: Players MAY add and edit matches only in open games where they are a participant. Players MUST NOT delete matches or games. Match deletion is limited to the owning admin (own games) and `super_admin`.
- **FR-008**: Only `super_admin` MAY delete games (`delete_games`) and users (`delete_users`).
- **FR-009**: Every game mutation MUST increment `games.version` and append a `game_history` row containing actor, action, `changes` (before/after), and a full `snapshot` of the game at that version.
- **FR-010**: Every mutating RPC on a game MUST take `expected_version` and fail with `version_conflict` on mismatch.
- **FR-011**: Finished games MUST be visible only to participants, the owning admin, and `super_admin`, via `my_games`.
- **FR-012**: The UI MUST provide a History button on each game that shows the version timeline, per-version changes, and the state at a chosen version.
- **FR-013**: Standings MUST be computed from matches (wins, played, win %, point difference), using the same ordering as the original tracker.
- **FR-014**: A seed script MUST create the initial super admin without committing the passcode.
- **FR-015**: `admin.html` MUST be a separate page, usable only by a logged-in `super_admin`.

### Key Entities
See `data-model.md`: `roles`, `permissions`, `role_permissions`, `users`, `sessions`, `login_attempts`, `games`, `game_players`, `matches`, `match_players`, `game_history`.

## Success Criteria
- **SC-001**: An anonymous visitor sees a new match within 10 seconds.
- **SC-002**: No direct `select/insert/update/delete` on any table works with the anon key (verified by test script).
- **SC-003**: Every permission row in the matrix has a passing allow test and a passing deny test.
- **SC-004**: Restoring the view at any version N reproduces the standings at that time.
- **SC-005**: Two concurrent edits from the same version result in one success and one `version_conflict`.

## Assumptions
- Super admin can edit games after the 4-hour window; nobody else can. (Confirmed 2026-12-19.)
- Players can add and edit matches in their games but cannot delete matches or games. (Confirmed 2026-12-19; "create" is read as adding matches, since players don't create games.)
- Roles and permissions are seeded by SQL; there is no UI to edit the matrix.
- Anyone who is a user can be added as a participant; there are no guests.

## Open Questions
- None.

## Change Log
- 2026-12-19: Initial spec from design discussion.
- 2026-12-19: Match formats widened from equal-size teams to 1v1, 1v2, 2v1, 2v2.
- 2026-12-19: Confirmed super admin window bypass; removed `delete_matches` from players.
