# Feature Specification: Badminton Tracker (Multi-user, Supabase-backed)

**Feature Branch**: `001-badminton-tracker`
**Created**: 2026-12-19
**Status**: Draft (design agreed, schema not yet applied)
**Input**: Host the existing single-file Badminton Tracker on GitHub Pages with Supabase storage, role-based users, time-boxed sessions, and per-session version history.

## User Scenarios & Testing

### User Story 1 - Watch live sessions without logging in (Priority: P1)
Anyone opening the GitHub Pages site sees all currently live sessions, their matches, and standings, refreshed automatically.

**Why P1**: It is the original app's core value and needs no auth.
**Independent Test**: With one open session in the DB, an anonymous browser shows it and updates within ~1 minute of a new match.

**Acceptance Scenarios**
1. **Given** a session is open and under 4 hours old, **When** anyone loads the site, **Then** it appears under "Live" with standings.
2. **Given** a session is closed or older than 4 hours, **When** an anonymous visitor loads the site, **Then** it is not shown.
3. **Given** a new match is added, **When** up to 60 seconds pass (or the viewer taps Refresh now / returns to the tab), **Then** viewers see it without reloading.

### User Story 2 - Admin runs a session (Priority: P1)
An admin logs in, creates a session, adds participants (existing users), and closes it when done.

**Acceptance Scenarios**
1. **Given** an admin is logged in, **When** they create a session with 2+ participants, **Then** it is live with `expires_at = now + 4h` and version 1.
2. **Given** an admin owns a session, **When** they close it, **Then** status becomes `closed`, it leaves the public view, and a history entry is written.
3. **Given** an admin did not create a session, **When** they try to edit or close it, **Then** the request is denied.

### User Story 3 - Participants record and edit matches (Priority: P1)
A player who is a participant of an open session adds matches (1v1, 1v2, 2v1 or 2v2 with scores) and corrects them.

**Acceptance Scenarios**
1. **Given** I am a participant of an open session, **When** I add a match whose players are all participants, **Then** it is saved and the version increments.
2. **Given** I am not a participant, **When** I try to add/edit a match, **Then** it is denied.
3. **Given** the session is closed or expired, **When** a player tries to edit, **Then** it is denied.
4. **Given** I am a player (even a participant), **When** I try to delete a match, **Then** it is denied.
5. **Given** my view is at version N and the session is now at N+1, **When** I submit with `expected_version = N`, **Then** I get a conflict error and the UI refreshes.

### User Story 4 - Players see their own history (Priority: P2)
A logged-in user sees every finished session they participated in, with standings and matches.

**Acceptance Scenarios**
1. **Given** I participated in 3 finished sessions, **When** I open "My sessions", **Then** I see exactly those 3.
2. **Given** a finished session I was not part of, **When** I look for it, **Then** it is not visible to me (unless I'm its owning admin or super admin).

### User Story 5 - Per-session edit history (Priority: P2)
On any session I can view, a **History** button opens a timeline: version, time, actor, action, and what changed (before → after). I can inspect the session state at any version.

**Acceptance Scenarios**
1. **Given** a match score was changed from 21–18 to 21–19, **When** I open History, **Then** that version shows both values and who changed it.
2. **Given** a session has versions 1..7, **When** I pick version 4, **Then** I see the session state as of v4.

### User Story 6 - Super admin manages users (Priority: P1)
A super admin uses `admin.html`, logs in with username + passcode, and adds, edits, deactivates, resets passcodes of, and deletes users. The super admin chooses the username at creation.

**Acceptance Scenarios**
1. **Given** I'm super admin, **When** I add a user with username `rahul`, name, role, and passcode, **Then** the user can log in as `rahul`.
2. **Given** username `rahul` exists (case-insensitive), **When** I add `Rahul`, **Then** it is rejected.
3. **Given** I'm an admin or player, **When** I call any user-management function, **Then** it is denied.
4. **Given** I'm the last super admin, **When** I try to delete or demote myself, **Then** it is rejected.

### User Story 7 - Super admin operates on everything (Priority: P2)
Super admin can view, edit, close, and delete any session, including after the 4-hour window.

### User Story 8 - Find and add players by search (Priority: P2)
When creating or editing a session, the admin searches players by display name or username, picks from results that show both, and sees the selection as removable chips.

**Acceptance Scenarios**
1. **Given** users "Chenduran (@chenduran)" and "Yeshwanth (@yeshbobba)", **When** I type `bobba` or `yesh`, **Then** Yeshwanth appears with name and @username in different colours.
2. **Given** a participant already has matches in the session, **When** I edit the session, **Then** their chip has no remove button.

### User Story 9 - Scannable sections with filters (Priority: P2)
Every screen is organised in bordered sections with headers. Standings, matches and history scroll inside their section. The match list has a filter drawer with two panes: **Player** (singles) and **Pair** (two players who were on the same team). The logged-in user's own player entry and pairs are listed first. The same filter narrows the history.

**Acceptance Scenarios**
1. **Given** 20 matches, **When** I filter by player Sam, **Then** only matches Sam played are shown, with "Showing n of 20".
2. **Given** Alex and Sam played doubles together twice, **When** I choose the pair Alex & Sam, **Then** only those two matches are shown (same team, either side).
3. **Given** I am logged in as Sam, **Then** Sam and every pair containing Sam are at the top of the lists.

### User Story 10 - Scheduled sessions (Priority: P2)
A super admin can create a session that starts up to 7 days in the future. Upcoming sessions show publicly in an "Upcoming" section (read-only). Matches can be added once the session starts, and the 4-hour window runs from the start time.

**Acceptance Scenarios**
1. **Given** I am super admin, **When** I schedule a session for tomorrow 18:00, **Then** it is listed as Upcoming with `expires_at = starts_at + 4h`.
2. **Given** a start time more than 7 days ahead or in the past, **Then** it is rejected.
3. **Given** I am an admin (not super admin), **When** I pass a start time, **Then** it is denied.
4. **Given** an upcoming session, **When** a player tries to add a match, **Then** it is denied with `not_started`.
5. **Given** an upcoming session, **When** the owner edits the title or participants or cancels (closes) it, **Then** it works and is versioned.

### User Story 11 - Add a missing player while creating a session (Priority: P2)
When a search in the player picker finds nobody, an admin can add that person as a new user right there (all fields), and the new user is selected automatically.

**Acceptance Scenarios**
1. **Given** I search "Priya" and nobody matches, **When** I tap "Add “Priya” as a new user", **Then** a form with username, display name, passcode and role appears, prefilled from my search.
2. **Given** I submit valid details, **Then** the user is created and appears as a selected chip.
3. **Given** I am an admin (not super admin), **Then** the role can only be Player.
4. **Given** the username is taken, **Then** I see the error and keep my other input.

### User Story 12 - Change my own passcode (Priority: P2)
Any logged-in user can change their own passcode from the Account screen by entering the current passcode and a new one twice.

**Acceptance Scenarios**
1. **Given** I enter my correct current passcode and a valid new one, **Then** it changes, I stay logged in, and my other logins are signed out.
2. **Given** a wrong current passcode, **Then** it is rejected and counts toward the login lockout (5 failures in 10 minutes).
3. **Given** a new passcode shorter than 6 characters, the same as the current one, or a confirmation that does not match, **Then** it is rejected.

### User Story 13 - 6-digit passcodes (Priority: P1)
Passcodes are exactly 6 digits. Wherever a passcode is set, a prompt asks the user to pick a unique one and not to reuse anything sensitive.

**Acceptance Scenarios**
1. **Given** I set or reset a passcode, **When** it is not exactly 6 digits, **Then** it is rejected.
2. **Given** `000000`, `123456` or `654321`, **Then** it is rejected as too easy to guess.
3. **Given** the passcode field, **Then** a prompt below it says to choose a unique 6-digit passcode and not to use a date of birth, card PIN, UPI PIN or similar.
4. **Given** an existing user whose old passcode is not 6 digits, **Then** they can still log in, and must use 6 digits the next time they change it.

### User Story 14 - Time present per player (Priority: P2)
Admins record when each player was present (several batches allowed). An admin-only view shows, per player, time present, actual matches played, and the fair share of matches for that time, so latecomers and people who stepped away cannot claim extra sessions.

**Acceptance Scenarios**
1. **Given** a live session, **When** an admin taps Check in for a player (or Check in all), **Then** a batch starts at the server time.
2. **Given** a player is checked in, **When** an admin taps Check out, **Then** the batch ends; checking in again starts a new batch.
3. **Given** I am an admin of the session, **When** I edit times, **Then** I can change start and end of each batch, add batches and remove batches.
4. **Given** 20 completed matches, a session 2h old, and a player present 1h, **Then** their fair share is 10.0 and the table shows Played, Fair share and the difference.
5. **Given** I am a player or a visitor, **Then** no attendance data is visible and there is no Check in button.

### User Story 15 - Match states and live counters (Priority: P1)
A match is Scheduled, Live or Completed. A live match has +/− counters that anyone in the session can use.

**Acceptance Scenarios**
1. **Given** the add-match form, **When** either score reaches 21, **Then** the state switches to Completed (unless I pick another state).
2. **Given** a live match, **When** any participant of the session (not only the four players) taps + on a side, **Then** that side's score goes up by 1; − lowers it by 1 (not below 0).
3. **Given** a side has 21 or more AND leads by at least 2 (e.g. 21–19, 25–23), **Then** "Complete match" is highlighted; at 21–20 or 20–20 it is not highlighted. Tapping Complete always works when the scores differ.
4. **Given** a live counter is at 50, **Then** + does nothing further; scores can never exceed 50 (counters, add-match and edit-match forms, and the database).
5. **Given** counters are used, **Then** no per-point sequence is stored and the session version does not change.
6. **Given** standings, **Then** only Completed matches count.

### User Story 16 - No-shows, checked-in-only selection, visible admins (Priority: P1)
Players who never check in are marked No-Show. Only checked-in players can be picked for a match. Everyone can see who the session's admins are.

**Acceptance Scenarios**
1. **Given** a session has ended (closed or its 4 hours are over), **When** a player never had a check-in batch, **Then** they show as No-Show automatically.
2. **Given** an active session, **When** an admin taps "No-show" for a player with no batches, **Then** the player shows as No-Show; **When** the admin checks them in later, **Then** the No-Show is cleared.
3. **Given** a player who was present and left (Away), **Then** they cannot be marked No-Show.
4. **Given** the match form, **Then** only players currently checked in are listed, with a light note "Only checked-in players are shown here. An admin needs to check in the others." until everyone is checked in. When nobody is checked in it says so.
5. **Given** I edit an existing match, **Then** its current players stay selectable even if they have since checked out.
6. **Given** any visitor, **Then** the card shows the session's admins (the owner admin, every admin or super admin playing in the session, and the super admins) with a gear-and-wrench icon, and the same icon appears next to an admin's name wherever players are listed.

### User Story 17 - Session end time, grace period, auto check-out (Priority: P1)
A session has an end time. Matches can still be added for 30 minutes after it. When the session ends, everyone is checked out automatically.

**Acceptance Scenarios**
1. **Given** I create a session, **Then** I can set its end time (default 2 hours after the start, between 15 minutes and 3.5 hours).
2. **Given** a session ends at 20:00, **When** it is 20:20, **Then** the card says the session has ended and entries close in 10 minutes, and players can still add matches; **When** it is 20:31, **Then** adding is refused.
3. **Given** players were still checked in at 20:00, **Then** at the end time they count as checked out at 20:00: no attendance time accrues after the end.
4. **Given** the session has ended, **Then** Check in, Check out and No-show are rejected, and the match form lists the players who attended (not only those "here" at that instant) with a note giving the time entries close.
5. **Given** I am the owner or super admin and the session is still running, **When** I change the end time in Edit session, **Then** it is versioned in History; a super admin may also correct it afterwards.
6. **Given** the PlayZone session of 19 Dec, **Then** its end time is 20:00 IST and all attendance batches end at 20:00 IST.

### User Story 18 - Past sessions (Priority: P2)
A super admin can create a session that already happened by choosing its start and end time, then fill in its matches afterwards. The ability is a permission (`backdate_sessions`), so it can be given to admins later without code changes.

**Acceptance Scenarios**
1. **Given** I am a super admin, **When** I choose "Past session" with start 3 days ago 18:00 and end 20:00, **Then** the session is created with those times and stays open for entries for 24 hours.
2. **Given** I am an admin without the permission, **Then** past start times are refused; **When** `backdate_sessions` is granted to the admin role, **Then** the same action works.
3. **Given** a past session, **Then** it does not appear on the public Live tab, appears under My sessions for its participants, owner and super admins, and its match form lists all participants (nobody could have checked in).
4. **Given** a start more than a year in the past, **Then** it is refused.

### User Story 19 - Repeat matches quickly (Priority: P2)
Groups often replay the same combination. Every match has a repeat button that opens "Add match" with the same teams pre-selected, and the form has a "Repeat last" button.

**Acceptance Scenarios**
1. **Given** a match with A & B against C & D, **When** I tap the repeat (curved arrow) icon on it, **Then** Add match opens with A & B on Team A and C & D on Team B, scores empty.
2. **Given** the Add match form, **When** I tap "Repeat last", **Then** the teams of the session's most recent match are selected.
3. **Given** the session has no matches yet, **Then** "Repeat last" is disabled.

### User Story 20 - Rename a session (Priority: P2)
The owner admin can rename a current session, and a super admin can rename any session, including finished and past ones, with a quick pencil on the session card.

**Acceptance Scenarios**
1. **Given** I am the owner admin of a running, upcoming or in-grace session, **When** I tap the pencil next to its title and save, **Then** the title changes and History shows "Renamed session" with before → after.
2. **Given** a session that is closed or whose entry window has ended, **Then** the owner admin has no pencil and the server refuses; **Then** a super admin does have it and can rename it.
3. **Given** another admin who does not own the session, or a player, **Then** there is no pencil and the server refuses.
4. **Given** an empty title or one longer than 60 characters, **Then** it is rejected and the form stays open with the message.

### User Story 21 - Enter a match by voice (Priority: P2)
In Add match, an admin taps a microphone icon, says "Anish Naveen 21, Shreyas Yeshwanth 10", taps again (or waits 10 seconds), and the teams and scores are filled in. They only check and tap Add match.

**Acceptance Scenarios**
1. **Given** I may add matches to a session and have voice permission, **When** I record a result and stop, **Then** a processing animation shows, then Team A, Team B, both scores and the state Completed are filled in, and nothing is saved until I tap Add match.
2. **Given** I keep recording, **Then** it stops by itself at the maximum length (`VOICE_MAX_SECONDS`, 10) and a countdown shows the time left.
3. **Given** the answer takes longer than `VOICE_TIMEOUT_MS` (10 s), **Then** the request is cancelled and I see a clear "took too long" message; the form is unchanged.
4. **Given** silence, a too-short clip, something that is not a match result, names that cannot be matched, a revoked session, a closed session, a busy or failing service, no network, a blocked microphone or an unsupported browser, **Then** each shows its own message inside the form and nothing is overwritten.
5. **Given** the model is unsure about some parts, **Then** the form is still filled and a warning names what to check (Team A, Team B, Team A score, Team B score).
6. **Given** a plain player or a visitor, **Then** there is no microphone and the server refuses.
7. **Given** I already used my daily limit, **Then** I am told so and nothing is sent to the voice service.

### Terminology (2026-12-23)
A **session** is one booking (what was earlier called a game). A **match** is one contest to the points target inside a session. A **login session** is a signed-in browser (`login_sessions`). Code, database, API and screens all use these words.

### Redesign roadmap (2026-12-23, from user feedback)
Decisions: scheduled matches stay (segment label **Schedule**); any score 0 to 30 is valid, including 11 and 15 point games, one point wins and matches cut short; a match ending level is saved as a **draw** (played, no winner); 21 / win by 2 / cap 30 is only the default used by helpers; fair play hints are admin only; players see only their own stats.

| Phase | Scope |
|---|---|
| 0 | Rename game to session everywhere (no behaviour change) |
| 1 | Tied ranks, no nested scrolling or cut-off table, full names, less clutter, ended-session wording, score cap 30, draws, "Schedule" label |
| 2 | Split `index.html`; fast match entry (pairing cards, tap winner, loser score chips, team colours, specific save button, rematch / next match) |
| 3 | Personal result on session cards; own stats profile |
| 4 | Manage mode, delete with undo, recent players and repeat session, venue field, duration chips, bottom bar |
| 5 | Courtside live scoring screen |
| 6 | Visual identity and shareable recap image |

- **FR-070**: A match score is 0 to 30. Any such score is accepted (11 or 15 point matches, one point wins, matches cut short). A completed match may be level (a **draw**: counted as played, no win or loss) but not 0–0. Scores already stored above 30 are left as they are.
- **FR-071**: The form moves to Completed by itself only when a score has reached 21 with a lead of 2, or has reached 30.
- **FR-072**: Players with the same wins, matches played and point difference share a rank (1, 1, 3). A draws column appears only when the session has a draw.
- **FR-073**: Session content has no boxes that scroll inside the page (pickers and search results still may). The standings table fits a 360 px screen; names wrap instead of being cut. For admins, time present, matches played and fair share appear in Attendance.
- **FR-074**: No badge on closed or ended sessions; no "updated" line unless a refresh fails or is running. For an ended session the button reads "Add missed match" and the form is titled "Add a missed match" and Attendance counts "N attended".
- **FR-075**: The match state control reads Schedule / Live / Completed, and the button reads "Schedule match" when Schedule is selected.
- **FR-076**: The page script is split by concern in `assets/js/` (state, pickers, views, entry, voice, actions, events); no build step.
- **FR-077**: Add / edit match is a full-screen sheet with a close button. State defaults to Completed; Live and Schedule stay available.
- **FR-078**: With exactly four listed players the three doubles line-ups are one-tap cards; nothing is preselected unless FR-083 is on. Otherwise, and under "Singles or swap sides", a tap fills Team A (two places), then Team B; tapping again moves A to B, then removes.
- **FR-079**: A result can be entered by tapping the winning team and then the loser's score. The winner's score is the target (21, 15 or 11, remembered per session on that device) or loser + 2, capped at 30. Both score boxes carry the team names and colours and stay editable for draws, cut-off matches and unusual scores.
- **FR-080**: The save button names the result ("Save 21–17") and is dimmed until teams and scores are valid; tapping it then says what is missing.
- **FR-081**: After a new match is saved, the session shows Rematch (same teams) and Next match (with four players, the next line-up). Scheduled matches gain "Add result".
- **FR-082**: Voice entry is a labelled "Say the score" button. Admins see "due" on players at least half a match behind their fair share.
- **FR-083**: A per-device option "Pre-select last line-up" (off by default) appears when at most four players are listed (see FR-087 for more). When on, a new match starts with the last match's teams, and Next match starts with the following line-up. When off, neither preselects anything. Rematch and Add result always carry the teams of their match.
- **FR-084**: Names appear once. A tapped player leaves the list and becomes a pill in Team A (two places), then Team B, inside that team's score box; the "Team A / Team B" label shows only while the box is empty. Each pill contains its own ✕ to remove; tapping the name switches sides. A team never holds more than two: with both full the remaining players are inactive. With four players the line-up cards show while nothing is selected. A "Mark winner" button in each box picks the winner and reads "Winner ✓" on the chosen one.
- **FR-087**: With more than four listed players the form offers "Pre-select my last match" (off by default, per device): it selects the teams of the signed-in user's most recent match in the session, on ticking and on opening a new match. It is disabled, with the reason, if there is no such match or one of its players is not listed.
- **FR-085**: Live and Schedule are offered only while the session is running and the match is not completed. For ended, closed and back-dated sessions, and when editing a completed match, the result is Completed; "Start" is hidden on scheduled matches of an ended session.
- **FR-086**: Voice sends the teams already selected. If the speaker says only scores, those teams are kept and the first score goes to Team A, the second to Team B. Named players still take precedence. With no teams selected and no names, the answer is `no_players` and says to pick teams or say names.
- **FR-088**: A session card (not upcoming) shows its result without opening it: the top player, or two tied players written "A, B (tied)" (never "A & B", which reads as a team), or "N players tied", with wins out of matches played ("7 wins of 9"), the signed-in player's own line ("You 6–1 · +29 pts", draws shown when any; no partner) if they played, and player initials. The admins line moves inside the opened card.
- **FR-089**: An opened session lists standings, matches, then attendance. Attendance stays on top only while the session is running and has no matches yet (for check-in).
- **FR-090**: A separate "Your stats" screen, opened by a graph icon beside the account button, shows the signed-in player only, from `my_stats` (all completed matches, no other user can be asked for): played, won, lost, drawn, win rate, point difference, last 10 results, current and best winning streak, partners and opponents with records. "Best partner" and "Toughest opponent" need at least 3 matches together; otherwise they are not named.
- **FR-091**: Your stats has top filters All, 1v1, 2v1 (either side had two) and 2v2; every figure and table on the screen follows the filter.
- **FR-092**: Partner and opponent tables hold at most 10 rows with 5 shown; "Show N more" expands the table in place and "Show less" folds it. No list on a page traps the swipe: page content has no boxes that block scroll chaining (the full-screen match sheet does, so the page behind stays still). The P, W and Win% headings sort; a new column starts descending and tapping it again flips it. The default is P descending. Ties: more played, then more won, then name. For each filter and table `my_stats` sends the union of the top 10 of all six orderings, each player once; the page sorts that set.
- **FR-093**: The page fetches only what the current screen shows. Every minute it refreshes the Live tab (and on My sessions only while a listed session is still open for entries); My sessions and Your stats are otherwise loaded when opened, reused, and reloaded after a change, after 5 minutes, or when their tab is tapped again. New session and Account do not poll. Attendance is fetched only for running sessions that are open on the current screen.
- **FR-094**: After adding, editing, deleting or changing the state of a match, or renaming, the page uses the session returned by that call and does not reload the lists.
- **FR-095**: My sessions shows the 10 most recent finished sessions; "View more" loads the next 10. `my_sessions(p_token, p_limit default 10, p_offset default 0)` leaves out running and upcoming sessions (they are on Live) and orders by start time, newest first.
- **FR-096**: Tests run against a local Supabase stack (`tests/local/`), never the hosted project.
- **FR-097**: Navigation is a bottom bar: Live, My sessions, New session (prominent "+"), Stats, Account; visitors see Live and Account.
- **FR-098**: A session card opens in play view: add, rematch, score, complete, start and add result, plus check-in while the session runs. A "Manage" button (only for people who may change something) reveals edit, rename, close, reopen, delete, History, match edit and delete, the admins line, gear marks and attendance of finished sessions; "Done" hides them.
- **FR-099**: Deleting a match takes one tap and shows "Match deleted · Undo" for 8 seconds. Undo calls `restore_match`, which puts back the same match (same id, time, players, score and state) from the history, for users who may delete matches.
- **FR-100**: New session offers Venue (optional and empty at first; suggestions from all venues), an optional Title, "Same as last time" and recent players as one-tap picks (`recent_players`), and duration chips 1h / 1.5h / 2h with "Custom" for an exact end. The start button reads "Add 2 players to start" and is dimmed until two are picked.
- **FR-101**: Venues are rows in `venues` (name 1 to 40 characters, unique ignoring case and extra spaces), referenced by `sessions.venue_id`. A session's title is optional (0 to 60 characters) and both can be changed in Edit session; renaming may clear the title. Changes are recorded in history.
- **FR-102**: A session card's heading is the title, else the venue, else "Badminton". Under it: the venue (only when there is a title that does not already contain it), then weekday, date and start–end time, then players and matches.
- **FR-103**: `courts` belong to a venue (name 1 to 30 characters, unique within the venue ignoring case and extra spaces) with an optional `court_type`. `court_types` is a table, seeded with Wooden and Synthetic. A session may name a court of its venue; typing a new court name creates it.
- **FR-104**: A venue has an optional location: an http(s) link or "latitude,longitude". Signed-in users get a "Map" link on the card (coordinates open in Google Maps). Visitors do not receive the location. Other schemes are refused.
- **FR-105**: "Venues and courts" (opened from Account, permission `manage_venues`: admin and super admin) lists venues and courts, adds them, renames them, sets location and court type, and removes a court (sessions keep their venue).
- **FR-106**: Stats filters are All, 1v1, 2v1, 1v2 and 2v2, read from the signed-in player's side: 2v1 means their pair played one person; 1v2 means they played alone against a pair. Supersedes the single 2v1 filter of FR-091.
- **FR-107**: The venue field searches existing venues while typing (ignoring case, spaces and punctuation; tolerating typos and partial words) and offers "Add … as a new venue". Saving a name close to an existing one is stopped until the user picks the existing venue or confirms it is new; an equal name takes the existing spelling. The database allows one venue per name ignoring case, spaces and punctuation.
- **FR-108**: If the login has ended (expired, reset or removed), any screen goes to Log in with a message; it is never reported as being offline.
- **FR-109**: With three or more listed players the match form has a 2v2 / 1v1 / 1v2 switch (2v2 by default; with exactly three, 1v1 and 1v2 with 1v2 default). Each side takes only the places of that kind; in 1v2 Team A is the single player. Tapping a name moves it across, trading places if that side is full. Line-up cards show only for 2v2. Saving needs teams that match the switch (2v2: two a side; 1v1: one a side; 1v2: one and two, either way round, so switching to 1v2 keeps a 2 and 1 selection as it is). Scores filled by "Mark winner" are cleared when the teams change; typed scores stay. Repeating or editing a match opens in its kind (a 2v1 counts as 1v2 with the pair on A).
- **FR-110**: A card's actions are one row (Add match, with Manage / Done beside it). Managing adds a full-width list below: Edit session and History (and Reopen), then Close and Delete set apart in red.
- **FR-111**: Live and My sessions show summary cards only (venue, court, date and time, time left, counts, winner, own result). Tapping a card opens that session on its own screen.
- **FR-112**: The session screen holds Add match, standings, matches, attendance and history. A slim header stays on top with Back, venue and court, time left and Manage (icon only on screens up to 360px); the app title does not show there. The Back button closes an open match form first.
- **FR-113**: The phone's Back button returns from a session to the list at the same scroll position. Reloading keeps the session open; a session that is gone or not visible returns to the list with a message.
- **FR-114**: On the session screen the bottom bar's "+" reads "Add match" and opens the match form. Where a match cannot be added (upcoming, closed, no permission) it is dimmed and tapping it says why. On every other screen it stays "New session". The separate Add match button is removed from the session screen.
- **FR-115**: A card says "Leading" until the session has ended; the trophy shows only afterwards. Live cards have their own "Add match" button for those who may add one.
- **FR-116**: Card avatars show up to six players, otherwise five and "+N". Each player in a card has a distinct colour, and initials that differ.
- **FR-117**: The session screen shows the date and the viewer's own result above the standings (no leader line, counts or avatars).
- **FR-118**: Match rows are compact: time only, no divider bars, and the repeat action reads "Rematch".
- **FR-119**: Attendance rows are compact with one in/out switch; only exceptions (Left, No-show) carry a tag.
- **FR-120**: Stats filters are All, Singles, Doubles and More (2v1, 1v2). The last-results strip runs oldest to newest with both ends labelled. A trend shows the win rate of the last 10 sessions. Player names are brighter than their numbers.
- **FR-121**: Best partner and Toughest opponent count only players met in 3 or more matches, and the screen says so. Toughest opponent shows only if the viewer has won half or fewer of those matches. Wording: "You've won X of Y".
- **FR-122**: On Account, "Change passcode" is a row that opens the form; menu rows carry a chevron.
- **FR-123**: Green is used only for actions, selections and live status. "You", wins and presence are shown in neutral styles.
- **FR-124**: Stats, Account, New session, Venues and the session screen have no outer panel; only single boxes sit on the page.
- **FR-125**: Each main screen is headed by its own name (Live, My sessions, New session, Stats, Account or Log in, Venues and courts) beside a shuttlecock logo, which is also the browser icon.
- **FR-126**: Scores and headings use Barlow Condensed, served with the site (SIL Open Font Licence).
- **FR-127**: The match form's Save button stays at the bottom of the screen. Until it can save it is grey and legible and says what is missing ("Pick the players", "Enter the score"), then "Save 21–17". Empty scores show a dash.
- **FR-128**: Tapping a selected name opens a picker to move, swap or remove that player. "Swap partners" cycles the three pairings of four selected players. One "Clear" button; "Say the score" sits with the scores. No admin gear in the form; only the team box is coloured.
- **FR-129**: Pre-selecting the last line-up is on by default and set on Account.
- **FR-130**: The time-left badge is an outline. Card avatars put the viewer first and always show two capital letters. The leader line reads "Leading: A, B · 1–0".
- **FR-131**: Attendance is part of Manage, with a "Check in players" shortcut before the first match. Checking a player out can be undone for 8 seconds, keeping the original times.
- **FR-132**: The session screen says "Live" or "Ended"; an ended session names its winner or winners.
- **FR-133**: 2v1 and 1v2 filters are revealed only on tapping More. The trend appears from five sessions. "points" reads "point difference".
- **FR-134**: User admin lists people first (search, "Add user", one compact row each; role tag only for admins). Tapping a person opens their page; the phone's Back returns. The page scrolls as a whole, with a back arrow and no second Log out.
- **FR-135**: Deactivate is the main way to remove access. Delete is at the bottom of the person's page and explains what happens to their history before confirming.
- **FR-136**: Adding a user asks for the display name first and suggests the username. A temporary passcode is generated, with "Copy invite". The player must choose their own at first login (also after a reset by someone else).
- **FR-137**: A session closed early shows its real end time, and attendance says it was closed then.
- **FR-138**: An ended session highlights My sessions, offers "Add missed match" and no Rematch; "Checked out" tags are not shown.
- **FR-139**: In Manage: standings hidden, "Change log" (was History), "Delete session" at the very bottom, a small "Admin" label instead of the gear.
- **FR-140**: Avatars show two initials, switching to the start of the last name ("Th", "Tw") when they clash.
- **FR-141**: When the current winning streak is the best, Stats shows one line: "2-win streak, your best yet".
- **FR-142**: Account is one grouped list; the pre-select preference is a switch.
- **FR-143**: Both pages show a loading screen until every script and stylesheet has arrived and the first screen is drawn. If one fails or loading takes over 15 seconds, it says so and offers Retry.
- **FR-144**: In standings, players with no matches are listed last with "–" instead of a rank.
- **FR-145**: The loser's score grid has five columns, with "Deuce…" on its own full-width row. "Swap partners" sits beside Players. Before anyone is picked the team boxes are hidden, the link reads "Choose manually" and the disabled button "Choose a line-up".
- **FR-146**: In the match form the player list closes once both teams are full; a name in a team box offers the others. The list is headed "Pick N for Team A", then Team B. "Say the result" sits at the top; "Score" appears only once someone is picked. Marking a winner brings the loser's score into view with Save.
- **FR-147**: The log-in screen shows the logo, "Badminton Tracker" and a one-line description, labelled fields, a show/hide control, "Forgot your passcode? Ask your admin to reset it." and a "Watch live" button. The passcode opens a number keypad.
- **FR-148**: The player picker is titled "Replace X with" and lists names with their "due" tags. For each player on the other team it offers "Switch with Y"; "Move to Team" appears only when that team has room. "Remove from match" is neutral.
- **FR-149**: A session card in a list shows its date only when the session does not start today (in the viewer's time zone).
- **FR-150**: The Partners and Opponents tables list only players met in 3 or more matches, within the chosen format; the server sends no others. One line above the tables says so.
- **FR-151**: The first tab is "Home" with a house icon, headed "Badminton Tracker". It groups sessions under "Live now" and "Upcoming".
- **FR-152**: Every role, players included, may create sessions, start now or up to 7 days ahead. On a session they created, players may edit, rename and close it, check people in and out, and add, edit, score and delete its matches. Deleting a session, past sessions and voice entry are unchanged.
- **FR-153**: Before creating a session, the app warns if one already exists at the same venue and court with overlapping times (venue and time when either has no court). It shows that session and offers to open it or create anyway. It never blocks.
- **FR-154**: New session offers "Import from Playo": paste a game link to fill venue, court and type, map location, date, start and end, and the players who are host, co-host or joined. Invited and requesting people are ignored. Nothing is saved until the user confirms. A cancelled, past or non-badminton game is refused with a reason.
- **FR-155**: The link is read by a server function that requires a login with permission to create sessions, fetches only Playo addresses, returns only the fields in FR-154 and stores nothing. Times come from the page's local start and end minutes or UTC data, never its visible text. If the page cannot be read, the form stays usable by hand.
- **FR-156**: Players, venues and courts are remembered by their IDs in other apps (FR-159), so a later import matches them by itself. An unmatched player is linked to an existing user; someone who may add users can also create the account and gets the usual invite.
- **FR-157**: Import never creates accounts for people without user-management rights.
- **FR-159**: Users, venues and courts carry `external_ids`, a JSON object of app name to ID (e.g. `{"playo": "…"}`). An ID of one app belongs to at most one user, venue or court. Stored IDs are never sent to the browser (an import carries only the IDs that are on the game's public page).
- **FR-158**: A session made from Playo remembers its game. "Refresh from Playo" lists who joined and who left and applies it on confirmation; players with matches are never removed. Importing the same game again opens that session.
- **FR-160**: Each session has an organiser and may have co-organisers (stored per session). Rights over a session come from being one of them, whatever the person's account role. The creator is the organiser; existing sessions get their creator. Account roles (player, admin, super admin) keep only platform matters (users, venues, voice); the super admin is the platform operator and can act on any session.
- **FR-161**: The organiser may make any player in the session a co-organiser and may remove co-organisers. Nobody else (apart from the super admin) can remove the organiser. Co-organisers can only step down themselves.
- **FR-162**: The organiser can step down only once a co-organiser exists. After that, any co-organiser may add more. A session never loses its last organiser this way.
- **FR-163**: A co-organiser removed from the session's players also stops being one; the organiser does not. Changes are recorded in the change log and allowed after the session has ended.
- **FR-164**: A Playo ID belongs to one user only, and a user has one Playo ID. Where a choice in the import would clash, the app says so and gives the contact "sr.shreyu2001-at-gmail-dot-com" to resolve it.
- **FR-165**: A link to another app made by someone else is unconfirmed until its owner accepts it. The owner is asked on Home and Account ("Yes, it's me" / "Not me"), with a link to that profile, and may unlink later on Account. A link someone makes for themselves is confirmed. Links that already exist start unconfirmed.
- **FR-166**: The super admin may unlink anyone on the user's page. A rejected or removed link is not made again by an import unless the owner does it.
- **FR-167**: On New session, the pill row is labelled as the viewer's most recent players (up to 12) and points to search for anyone else.
- **FR-168**: New session has the fixed header with Back, and a Cancel button under the main one. Either discards the form and returns to the screen it was opened from, as does the phone's Back button. Reloading keeps New session open.
- **FR-169**: Court has an optional Wooden / Synthetic choice under the Court field (New session and Edit). Suggestions read "Court 1 (Wooden)"; a Playo import selects the type.
- **FR-170**: A court is identified by venue, name and type, so "Court 1" Wooden and "Court 1" Synthetic can both exist. A court without a type takes the first type given for it, and the venue manager allows a repeated name only when both courts have different types. A name shared by several courts needs a type. Import matches by the app's court ID first, then name and type; the overlap warning treats different types as different courts.
- **FR-171**: A session can have up to 20 courts. Courts can be added and removed on the session form; the header lists them all. The overlap warning applies when any court is shared, or either side names none.
- **FR-172**: A session made from, or linked to, a Playo game keeps that game's venue and courts: they can't be changed or removed (the database enforces it). More courts can be added. During import the venue is fixed when it is already known; a venue new to the app may be matched to an existing one first. The import can be cleared to start over.
- **FR-173**: Under Manage, an open session without a game offers "Link a Playo game". Refused if the game is over or cancelled, already linked to another session, at a different venue, or at a time that doesn't overlap. Times are never changed.
- **FR-174**: Link and Refresh show the player differences and change nothing until Apply: people to add (ticked), people not in the game (ticked only for those who left a linked game), unknown Playo people (choose, create if permitted, or skip). People with matches can't be removed. Guests are shown, not added.
- **FR-175**: Courts are the same court when their number or letter matches ("5", "C5", "court no. 5", "Wooden Court 5"); Wooden and Synthetic stay apart. A court added by hand and later seen on Playo is that court and takes its Playo ID.
- **FR-176**: Only someone in a Playo game can import or link it: their saved profile is in it, or they say which player they are (and are in the session). The super admin is exempt. A profile can't be proven to be theirs; a claimed one can't be claimed by anyone else.
- **FR-177**: The host or co-host of a game can move it from a session that isn't organised by a host or co-host. The other session keeps its players, matches and courts, and records it in its history.
- **FR-178**: The database links only games the import function itself read for that user in the last 2 hours; details sent by the app are ignored.
- **FR-179**: Stats opens as "Overall Stats" with a bar per day played (the last 10 days, win %) at the top. Tapping a bar shows that day ("Stats for 26 Dec"): figures, partners, opponents and all its matches; tapping it again or "Back to overall" returns.
- **FR-180**: A date button at the top right ("All dates") opens From and To; it shows the day or range in use, including one chosen by tapping a bar. The format filters apply to every view. Supersedes the trend of FR-120.
- **FR-182**: Recent matches has Partner, Result (won, lost, draw) and Venue filters, combined with the format and dates; "Clear filters" resets them. Tapping the "Partners & opponents" heading hides or shows it. Its tables show 3 rows, 10 with "Show more" (supersedes the 5 of FR-092).
- **FR-181**: "Recent matches" lists every match newest first, ten at a time, loading more on scroll, in the same rows as a session (winners on top), headed by date and venue. A chosen day or range lists its matches the same way. Partners, opponents and the best partner / toughest opponent cards sit in one "Partners & opponents" box above it.
- **FR-069**: The terminology above is used in tables, columns, functions, permissions, error codes, the Edge Function, history actions and UI. Old names are not kept as aliases.

### Edge Cases
- Window expires mid-edit: the write fails with `window_expired`.
- Deleting a user who has match history: their matches remain, shown by the stored display name (FK `ON DELETE SET NULL` plus `display_name` snapshot).
- Deleting a session removes its matches and history (hard delete, super admin only, confirmed in UI).
- Login brute force: 5 failures per username in 10 minutes locks that username for 10 minutes.
- Ties are not allowed. Each team has 1 or 2 players, so the only formats are 1v1, 1v2, 2v1 and 2v2 (any other combination is rejected), and a player cannot be on both teams.
- Deactivated users cannot log in; existing logins are revoked.

## Requirements

### Functional Requirements
- **FR-001**: Anonymous visitors MUST see live sessions (open and `starts_at <= now() < expires_at`) and upcoming sessions (open and `starts_at > now()`) read-only, via a polled public function.
- **FR-002**: Login MUST use username + passcode; passcodes are bcrypt-hashed (min 6 chars); success returns a session token (30-day expiry, stored hashed).
- **FR-003**: Usernames MUST be chosen by the super admin at creation, unique case-insensitively, matching `^[A-Za-z0-9_.-]{3,24}$`.
- **FR-004**: `super_admin` MAY create, edit, deactivate, reset passcodes of, and delete any user. `admin` holds `add_users` and `edit_users` but only for users whose role is `player` (see FR-025). Only `super_admin` holds `delete_users`. This is enforced through the `roles` / `permissions` / `role_permissions` tables, with permissions `add_users`, `edit_users`, `delete_users`.
- **FR-005**: A session MUST have an edit window that closes 30 minutes after its end time (`expires_at = ends_at + 30 min`; `starts_at` defaults to creation time). With the allowed end times this keeps the window at most 4 hours from the start. After that, or once closed, it is read-only for everyone except `super_admin`.
- **FR-006**: Admins MAY create sessions and manage (edit, close, add participants, add or edit matches) only sessions they created. `super_admin` MAY do so on all sessions.
- **FR-007**: Players MAY add and edit matches only in open sessions where they are a participant. Players MUST NOT delete matches or sessions. Match deletion is limited to the owning admin (own sessions) and `super_admin`.
- **FR-008**: Only `super_admin` MAY delete sessions (`delete_sessions`) and users (`delete_users`).
- **FR-009**: Every session mutation MUST increment `sessions.version` and append a `session_history` row containing actor, action, `changes` (before/after), and a full `snapshot` of the session at that version.
- **FR-010**: Every mutating RPC on a session MUST take `expected_version` and fail with `version_conflict` on mismatch.
- **FR-011**: Finished sessions MUST be visible only to participants, the owning admin, and `super_admin`, via `my_sessions`.
- **FR-012**: The UI MUST provide a History button on each session that shows the version timeline, per-version changes, and the state at a chosen version.
- **FR-013**: Standings MUST be computed from matches (wins, played, win %, point difference), using the same ordering as the original tracker.
- **FR-014**: A seed script MUST create the initial super admin without committing the passcode.
- **FR-015**: `admin.html` MUST be a separate page, usable only by a logged-in `super_admin`.
- **FR-016**: Choosing participants (new session, edit session) MUST use a search box matching display name or username. Results show the name and `@username` in different colours; selected players show as chips, removable unless they already have matches.
- **FR-017**: Form actions MUST sit in a footer: secondary (Cancel) on the left, primary (Save) on the right, right-aligned; on narrow screens they stack full width with the primary on top.
- **FR-018**: Every screen MUST be organised into bordered sections with a header. Tables and lists longer than their section MUST scroll inside it (sticky table headers).
- **FR-019**: The match list MUST offer a filter drawer with a Player pane and a Pair pane (pair = two players on the same team), each searchable, with the logged-in user's entries first. An active filter also narrows the history panel.
- **FR-020**: Only users with `schedule_sessions` (super admin) MAY create a session with a future `starts_at`, at most 7 days ahead and not in the past. Upcoming sessions are `status='open' AND starts_at > now()`, are publicly listed read-only, allow title/participant edits and closing by the owner or super admin, and reject match writes with `not_started` (super admin API bypass; the UI hides it).
- **FR-021**: `list_players` MUST also return `username`.
- **FR-022**: Live data MUST refresh every 60 seconds while the tab is visible, on returning to the tab, after the user's own actions, and on a "Refresh now" button.
- **FR-023**: The account entry in the top navigation MUST be a profile icon aligned to the right edge (log-in icon when logged out), not a text pill.
- **FR-024**: The Account screen MUST present administration entry points as list rows (title, description, chevron), not buttons.
- **FR-025**: `admin` MAY create users, edit users, deactivate them and reset their passcodes only when the target role is `player` (new role must also be `player`). Admins cannot touch admins or super admins, cannot assign other roles, and cannot delete users. `list_users` and `list_roles` for admins return players only.
- **FR-027**: Any authenticated user MUST be able to change their own passcode via `change_passcode` (current passcode required, new passcode at least 6 characters and different). On success all of the user's other sessions are revoked and failed-attempt counters cleared. A wrong current passcode is recorded as a failed attempt for the lockout.
- **FR-028**: Passcodes set through `create_user`, `reset_passcode`, `change_passcode` and the UI MUST be exactly 6 digits and MUST NOT be trivially guessable (one repeated digit, or a straight ascending/descending run such as 123456). Every passcode field in the UI MUST show the prompt: "Use a unique 6-digit passcode. Don't use anything personal or sensitive, such as your date of birth, card PIN or UPI PIN." Login MUST keep accepting existing passcodes of any format.
- **FR-029**: Presence MUST be stored as batches (`session_presence`: player, start, optional end). Only users with `manage_presence` (owning admin, super admin) MAY check players in/out (server time) or set, add and remove batch times. Players have no check-in. Presence changes are audited with `created_by`/`updated_by`/`updated_at` and do NOT bump `sessions.version`.
- **FR-030**: `get_attendance` (manage_presence only) MUST return per player: time present, actual completed matches played, fair share and difference. `elapsed` = `starts_at` to `min(now, closed_at or expires_at)`; present time is clipped to that range (an open batch runs to the end of the range); `fair share = completed matches in the session × present ÷ elapsed`; `diff = played − fair share`. The standings table shows these columns to such users only.
- **FR-031**: A match has `status` in `scheduled | live | completed`. Completed requires different scores; scheduled/live may be level. Only completed matches count in standings, fair share and win/loss. The add-match form auto-selects Completed when either score is 21 or more.
- **FR-032**: Live matches MUST offer per-side counters (large +1, small −1, range 0–30) to any participant of the session, the owning admin and the super admin (`score_matches`). Counter changes are atomic, are not versioned, produce no history rows, and store no sequence. The "Complete match" action is highlighted only when a side has at least 21 and leads by at least 2 (no auto-complete). Scores are limited to 0–30 everywhere, enforced by a database check as well as the UI.
- **FR-033**: A player is **No-Show** when (a) the session has ended (`status='closed'` or `expires_at <= now()`) and the player has no presence batch (automatic, computed on read), or (b) an admin with `manage_presence` marked them while the session is active. Only players with no batches can be marked; checking a player in clears the mark. No-Show is visible to everyone as a tag next to the name in standings and player lists.
- **FR-034**: The match form MUST list only players currently checked in (open batch). Editing a match also keeps that match's existing players. A light note explains this until every participant is checked in; with nobody checked in it says an admin needs to check players in. This is a UI rule; the database does not reject matches with players who are not checked in, so admins can correct records.
- **FR-035**: The session payload MUST expose to everyone `players[].here`, `players[].no_show` and `session.admins` (the owner admin first, then every active admin or super admin who is a participant, then the remaining active super admins; names, plus `user_id` only in the full payload). The UI MUST show the admins in the card header with the gear-and-wrench icon and the same icon next to an admin's name wherever players are listed.
- **FR-036**: Every request to the Supabase API MUST pass an origin gate (`db_pre_request` function `app_pre_request`): browser requests whose `Origin` header is missing or not in `app_config.allowed_origins` (default `https://shreyassr.github.io`, `http://localhost:8000`, `http://127.0.0.1:8000`) are rejected with HTTP 403 `origin_not_allowed`. Direct SQL (dashboard, CLI, tests) carries no request headers and is not affected. This is a deterrent against other websites using the public key; it is NOT a security boundary, because non-browser clients can send any Origin. Access control remains RLS lockdown plus role checks inside the functions.
- **FR-037**: Player names shown as selectable or listed items (upcoming players, match team selection, selected participants) MUST be laid out as cards, two per row at every width; long names are truncated with an ellipsis and a tap on a (non-action) card expands it to show the full name. Team-selection cards keep their tap action and show the full name in the Team A / Team B boxes and as a tooltip.
- **FR-038**: Each deploy MUST force browsers to fetch fresh `style.css` and `app.js` (version query string on the asset links), so a phone never combines new HTML with a cached old stylesheet.
- **FR-039**: The Users list on `admin.html` MUST have a search box matching display name, username and role (case-insensitive, partial), with the header showing "n of total" while filtering; empty message lines (errors, confirmations) MUST take no space when blank.
- **FR-040**: A session has `ends_at` (default `starts_at + 2h`; allowed `starts_at + 15 min` to `starts_at + 3h30`). The creator sets it when creating the session; the owner or super admin may change it in Edit session while the session has not ended (a super admin may correct it later), recorded in session history. `expires_at` is always `ends_at + 30 min`.
- **FR-041**: Matches, counters, match status changes and attendance edits are accepted until `expires_at`. During the 30 minutes after `ends_at` ("grace") the session is shown as ended with the time entries close.
- **FR-042**: At `ends_at` (or when the session is closed earlier) all players are automatically checked out: `players[].here` is false, open attendance batches count only up to the end, and Check in, Check out and No-show are rejected with `session_ended`. Open batches are written with their end time when the session is closed or reopened and are computed as ended otherwise. No-Show (automatic) applies from `ends_at`.
- **FR-043**: After `ends_at` the match form lists players who attended (`players[].attended`: at least one batch), not only those currently here; No-Shows are excluded. A light note says matches can be added until the window closes.
- **FR-044**: The session header MUST show the end time; the badge counts down to the end, then shows "Ended · entries close in N m" during grace.
- **FR-045**: Data fix (migration 20): the existing session "PlayZone Sahakarnagar - Saturday 6-8pm" gets `ends_at` = 2026-12-19 20:00 IST and every one of its attendance batches ends at that time. For any other session that already ended, open batches are closed at its end.
- **FR-046**: In the player picker, a search result for someone who is already selected for the session MUST still be shown, marked "Already added" and not selectable; "Add as new user" is offered only when nothing matches at all. Pressing Enter adds the first player who can still be added.
- **FR-047**: Every session still open 30 minutes after its entry window closed (`now() >= expires_at + 30 minutes`; for a normal session that is one hour after its end time) MUST be closed automatically by a scheduled job (`pg_cron`, every 5 minutes, function `app_auto_close_sessions`): `status='closed'`, `closed_at = ends_at + 1 hour`, open attendance batches end at `ends_at`, the version is bumped and a `session_closed` history entry is written by the actor "System" with `after.auto = true`. The job is idempotent, never touches closed sessions, and a closed session can still be reopened by a super admin. So an open session is at most about 65 minutes past its end.
- **FR-048**: A match is shown as two stacked rows, each `names | score`, separated by a vertical rule. For a completed match the winner is the top row in bolder white text and the loser is the bottom row in lighter grey text, independent of which side was Team A or B. A live match keeps its entry order and emphasises the side that is ahead. Player names inside a side are always sorted alphabetically (A & B, never B & A) everywhere names are displayed.
- **FR-049**: Edit and Delete on a match are icon buttons (pencil, trash) on the right of the row, with tooltips and accessible labels; Delete asks for a second tap ("Confirm"). Visible text for screen readers keeps the score (for example "21 – 15").
- **FR-050**: `create_session` accepts a start time in the past only for users with `backdate_sessions` (super admin; grantable to `admin` by inserting a `role_permissions` row). The start may be at most `app_config.backdate_max_days` (default 365) days back; the end follows the usual limits (15 min to 3h30 after the start). A session whose end is already in the past is **back-dated**: `sessions.backdated = true`, `expires_at = now() + app_config.backdate_entry_hours` (default 24 h) so matches can be entered, and it is closed automatically 30 minutes after that window.
- **FR-051**: Back-dated sessions are excluded from `get_live_sessions` and from `get_session` for visitors (they are not live), appear in `my_sessions`, never produce automatic No-Show marks, and the match form lists every participant. Attendance times can still be entered with Edit times.
- **FR-055**: When a back-dated session is created, every participant gets one attendance batch from the session's start to its end (auto check-in and check-out), so fair share and attendance work without manual entry. Admins can still correct it with Edit times, and No-Show marks. The match form still lists everyone.
- **FR-056**: Permission `voice_matches` (super admin: all; admin: own, participant; players: none; grantable with one `role_permissions` row). Only users who also hold the add-matches rights for that session see the microphone.
- **FR-057**: The Add match form (not Edit match) has a microphone icon button next to Clear and Repeat last. Tap to record, tap again to stop. Recording stops automatically after `VOICE_MAX_SECONDS` (constant in `assets/app.js`, 10) and shows the seconds left.
- **FR-058**: The browser converts the recording to 16 kHz mono 16-bit WAV and POSTs `{token, session_id, audio}` (base64) to the Supabase Edge Function `voice-match`. The Gemini API key exists only as the Supabase secret `GEMINI_API_KEY`; it is never in the repository or the page.
- **FR-059**: The function (1) allows only origins in its allowlist (CORS), (2) validates the audio (WAV, 0.5 to 30 s, not silent), (3) calls `voice_begin` which checks the session, the permission, the session state (same rules as adding a match: open, started, inside the entry window; super admin bypasses the window) and the per-user daily limit (`app_config.voice_daily_limits`, default 30 for everyone including new users, 100 for the super admin role), then returns the session's participants, (4) calls the Decisions API (`gemini-decision-2`) with seven questions (`is_result`, `a1`, `a2`, `b1`, `b2`, `score_a`, `score_b`) over the audio and the participant list, with its own timeout (8 s).
- **FR-060**: Success returns `{ok:true, team_a, team_b, score_a, score_b, uncertain[]}`. Every failure returns `{ok:false, code, message}` with an HTTP status. Codes: `bad_request`, `bad_audio`, `too_short`, `too_long`, `no_speech`, `unauthenticated`, `forbidden`, `not_found`, `session_closed`, `not_started`, `window_expired`, `rate_limited`, `not_a_result`, `no_players`, `ambiguous`, `timeout`, `busy`, `blocked`, `upstream`, `misconfigured`, `origin`. The page also has client-only codes `mic_denied`, `mic_missing`, `unsupported`, `network`, `client_timeout`.
- **FR-061**: The page cancels the request after `VOICE_TIMEOUT_MS` (constant in `assets/app.js`, 10000), covering upload, checks and the model call.
- **FR-062**: From stopping the recording until the answer, the form shows a processing animation and its buttons are inactive. On success it sets Team A, Team B, both scores and the state Completed. Players named but not currently pickable (not checked in) are shown selected, as with Repeat. Nothing is saved automatically.
- **FR-063**: `uncertain` lists parts whose model confidence is below 0.6. The form is still filled and a warning says what to check. A result that does not look like a match result (`is_result` below 0.5), the same player twice, or an empty team is an error, not a fill.
- **FR-064**: On any error the existing form values are left as they were, and the message appears in the form's error line.
- **FR-065**: Audio is processed in memory and not stored. The function logs only the outcome code and token count, never audio or names. Only input tokens are billed.
- **FR-066**: Every voice attempt made by a signed-in user for a session is recorded in `voice_log`: user, session, time, outcome (`ok` or the error code, for example `no_speech`, `not_a_result`, `timeout`, `rate_limited`) and input tokens (null when the model was not reached). Only the Edge Function can write it (service role). The log holds no audio, transcript or player names, and no cost: Google's response carries token counts only (verified: `usage.total_input_tokens` and a text/audio split, no price), and prices change, so cost is worked out from tokens when needed. Deleting a user or a session keeps the row with that reference emptied. Logging never delays or breaks the voice response.
- **FR-067**: The daily voice limit is `app_config.voice_daily_limits`, a JSON map of role to limit with a `default` entry: `{"default": 30, "super_admin": 100}`. A role without an entry (including roles added later) gets `default`, so every new user starts at 30. Changing a number is one SQL update; no code change.
- **FR-068**: When a voice call finishes the form shows the outcome and, whenever the model was reached, what it used: the input token count and an approximate cost at `VOICE_INR_PER_M_TOKENS` (constant in `assets/app.js`, 9.5 rupees per million input tokens), with 4 decimals, for example "2,370 tokens · ≈ ₹0.0225". It appears in the same line of the form where errors appear (above the Cancel / Add buttons), wraps on narrow screens, and is scrolled into view. The Edge Function returns `tokens` on success and on errors that happened after the model was called (`not_a_result`, `no_players`, `ambiguous`, `upstream` with a result).
- **FR-052**: Every match row has a repeat button (curved-arrow icon) for users who can add matches. It opens Add match with the same Team A / Team B selected, empty scores, and those players selectable even if not currently checked in.
- **FR-053**: The Add match form has a "Repeat last" button that selects the teams of the session's most recent match (any state); it is disabled when the session has no matches. It does not pre-fill automatically.
- **FR-054**: `rename_session(p_token, p_session_id, p_title)` changes only the title, needs `edit_sessions` on the session, does not require `expected_version`, and is versioned (`session_updated`, before/after title). Non-super users can rename only while the session is open and inside its entry window; a super admin may rename at any time, including closed and past sessions. The card shows a pencil next to the title for exactly those users; renaming is also still possible inside Edit session.
- **FR-026**: When a picker search has no results and the user holds `add_users`, the picker MUST offer "Add “<query>” as a new user" with a full form (username, display name, passcode, role), prefilled from the query; on success the new user is selected.

### Key Entities
See `data-model.md`: `roles`, `permissions`, `role_permissions`, `users`, `login_sessions`, `login_attempts`, `sessions`, `session_players`, `matches`, `match_players`, `session_history`.

## Success Criteria
- **SC-001**: An anonymous visitor sees a new match within 90 seconds (poll interval 60 s).
- **SC-002**: No direct `select/insert/update/delete` on any table works with the anon key (verified by test script).
- **SC-003**: Every permission row in the matrix has a passing allow test and a passing deny test.
- **SC-004**: Restoring the view at any version N reproduces the standings at that time.
- **SC-005**: Two concurrent edits from the same version result in one success and one `version_conflict`.

## Assumptions
- Super admin can edit sessions after the 4-hour window; nobody else can. (Confirmed 2026-12-19.)
- Players can add and edit matches in their sessions but cannot delete matches or sessions. (Confirmed 2026-12-19; "create" is read as adding matches, since players don't create sessions.)
- Roles and permissions are seeded by SQL; there is no UI to edit the matrix.
- Anyone who is a user can be added as a participant; there are no guests.

## Open Questions
- None.

## Change Log
- 2026-12-29: Stats by day or date range, with match list (FR-179–FR-181).
- 2026-12-25: Court spellings merge; only people in a Playo game can link it, hosts can move it, and the server verifies the game (FR-175–FR-178).
- 2026-12-25: Several courts per session; venue and courts fixed for Playo sessions; link a game to an existing session (FR-171–FR-174).
- 2026-12-25: Courts are distinct by type, with a type choice on the session form (FR-169, FR-170).
- 2026-12-25: New session no longer pre-fills the last venue and court (FR-100).
- 2026-12-25: Session admins are called organiser and co-organisers; links to other apps are confirmed or removed by their owner (FR-165, FR-166).
- 2026-12-25: Per-session admins replace the creator-only and role-based rights (FR-160–FR-163); Playo link clashes (FR-164).
- 2026-12-25: `external_ids` on users, venues and courts (FR-159); players gain rights on their own sessions, account creation stays with admins (FR-157).
- 2026-12-25: Released: anyone can create a session, duplicate warning, import from Playo (FR-152–FR-158).
- 2026-12-24: "Live" tab renamed "Home", since it also lists upcoming sessions (FR-151).
- 2026-12-24: Stats tables need 3 matches too (FR-150).
- 2026-12-24: Clearer player picker; no date on today's cards (FR-148, FR-149).
- 2026-12-24: Shorter match form and a new log-in screen (FR-146, FR-147).
- 2026-12-24: Unplayed players last in standings; match form grid, swap button and empty state (FR-144, FR-145).
- 2026-12-24: User admin rebuilt, temporary passcodes, real end time, ended-session and account refinements (FR-134–FR-142); supersedes single-rule initials.
- 2026-12-24: Match form, card, session screen and stats refinements (FR-127–FR-133); supersedes the last-match checkbox and repeat-last button.
- 2026-12-24: Visual polish: less green, no outer panels, page names, logo and score typeface (FR-123–FR-126).
- 2026-12-24: Usability round on cards, session screen, attendance, stats and account (FR-115–FR-122); adds a per-session trend to `my_stats`.
- 2026-12-24: Built, not yet released: own screen per session with a slim fixed header, and "+" adds a match there (FR-111–FR-114). Comes before live scoring.
- 2026-12-24: 2v2 / 1v1 / 1v2 switch in the match form (FR-109).
- 2026-12-23: Venue search to prevent duplicates (FR-107).
- 2026-12-23: Courts, court types, venue location and a venue manager; 2v1 and 1v2 separated (FR-103 to FR-106).
- 2026-12-23: Venues table, optional title, venue/date/time on cards (FR-101, FR-102).
- 2026-12-23: Roadmap phase 4: bottom bar, Manage mode, delete with undo, quicker session creation (FR-097 to FR-100); browser tests moved into tests/e2e.
- 2026-12-23: Fewer database reads, paginated My sessions, local test database (FR-093 to FR-096).
- 2026-12-23: Card result drops the partner, labels net points, and shows the winner's wins out of matches played (FR-088).
- 2026-12-23: Stats tables use Show more instead of scrolling inside the page; scroll chaining restored (FR-092).
- 2026-12-23: Stats filters by format and sortable top-10 tables (FR-091, FR-092).
- 2026-12-23: Your stats moved to its own screen with a graph icon (FR-090); partners and opponents are always shown there.
- 2026-12-23: Roadmap phase 3: results on cards, own stats, session page order (FR-088 to FR-090).
- 2026-12-23: Selected players move into the team boxes; "Pre-select my last match" for more than four players (FR-084, FR-087).
- 2026-12-23: Match entry feedback: no preselection by default, names shown once, Completed only for finished play, scores-only voice (FR-083 to FR-086).
- 2026-12-23: Roadmap phase 2: script split and faster match entry (FR-076 to FR-082).
- 2026-12-23: Roadmap phase 1 (FR-070 to FR-075). Supersedes the 0–50 score limit and the need for unequal scores.
- 2026-12-23: Game renamed to session everywhere (FR-069); redesign roadmap recorded. Older entries below keep the wording of their time.
- 2026-12-22: Voice privacy alternatives recorded in research D11 (not adopted).
- 2026-12-22: Per-role daily voice limits (30 default, 100 super admin) and token / approximate cost display after a voice call (FR-067, FR-068).
- 2026-12-22: `voice_log` records each voice attempt with user, game, outcome and input tokens (FR-066).
- 2026-12-22: Voice entry of matches via a Supabase Edge Function (FR-056 to FR-065).
- 2026-12-22: Add match: "Repeat last" is icon-only and a Clear icon empties both teams.
- 2026-12-22: Add match now opens on "Completed" by default (Live and Scheduled stay one tap away); the existing past game was backfilled with start-to-end attendance.
- 2026-12-22: Back-dated games auto check everyone in at the start and out at the end (FR-055); long badges wrap instead of squeezing the title on phones.
- 2026-12-22: Quick rename of a game's title on the card (FR-054): owner admin for current games, super admin for any game.
- 2026-12-22: Past (back-dated) games behind the `backdate_games` permission (FR-050, FR-051); repeat match and Repeat last (FR-052, FR-053); auto-close now keys off the entry window (FR-047).
- 2026-12-21: Auto-close one hour after the end (FR-047); vertical winner-first match rows with alphabetically sorted names (FR-048); pencil and trash icon buttons (FR-049).
- 2026-12-20: Picker shows already-added players as "Already added" instead of hiding them (FR-046).
- 2026-12-20: Game end time with a 30-minute entry grace period and automatic check-out (FR-040..FR-045). Default duration 2 h (was a fixed 4 h window); window stays at most 4 h.
- 2026-12-19: Users search box on admin.html and no reserved space for blank message lines (FR-039).
- 2026-12-19: Names as two-per-row truncating cards (FR-037); cache-busting asset versions after Android showed a stale stylesheet (FR-038); admins line keeps each gear with its name.
- 2026-12-19: Origin gate for API requests (FR-036). IP restriction deliberately not added: players connect from arbitrary IPs and Supabase offers no IP allowlist for the web API.
- 2026-12-19: User edit and passcode reset on `admin.html` use a modal card that names the user being edited (FR-024 scope: admin UX).
- 2026-12-19: `game.admins` now includes admins who are participants, not only the owner and super admins. The gear marks an admin role; only the owner (and super admins) manage the game.
- 2026-12-19: No-show, checked-in-only match selection, visible admins (FR-033..FR-035).
- 2026-12-19: Complete-match highlight requires 21+ and a 2-point lead; score cap 50.
- 2026-12-19: Added 6-digit passcodes (FR-028), presence/attendance (FR-029, FR-030), match states and live counters (FR-031, FR-032). Decisions confirmed with the owner: admins only for check-in/out; fair share vs actual; highlight (not auto-complete) at 21. Known limitation: fair share uses all completed matches, so in doubles with many players everyone shows below fair share; compare players against each other.
- 2026-12-19: Added self-service passcode change (FR-027, User Story 12).
- 2026-12-19: Poll interval 5 s -> 60 s (FR-022); profile icon nav (FR-023); Account admin rows (FR-024); admin may add/update player users only (FR-025); inline add-user from picker (FR-026).
- 2026-12-19: Added player search picker (FR-016), form action layout (FR-017), bordered scrollable sections (FR-018), player/pair filters (FR-019), scheduled games up to 7 days ahead (FR-020), username in `list_players` (FR-021). Rescheduling an existing game is out of scope: delete and recreate.
- 2026-12-19: Initial spec from design discussion.
- 2026-12-19: Match formats widened from equal-size teams to 1v1, 1v2, 2v1, 2v2.
- 2026-12-19: Confirmed super admin window bypass; removed `delete_matches` from players.

## Before a public release (not built)
- Self sign-up (only admins create accounts today), with rate limits and abuse controls.
- Finding players without listing every account: anyone creating a session can currently see all names and usernames.
- Who may edit shared venues and courts.
