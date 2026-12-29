# RPC Contracts

All functions are `SECURITY DEFINER`, `SET search_path = public`, and executable by `anon` (the app has no other DB role). Authenticated calls pass `p_token` (the raw session token). Every function resolves `p_token` to a user, rejects inactive users, and then checks `can(user, permission, session)`.

Errors are raised as `RAISE EXCEPTION` with a stable code in `MESSAGE`: `unauthenticated`, `forbidden`, `not_started`, `session_ended`, `not_found`, `invalid_input`, `username_taken`, `locked_out`, `window_expired`, `session_closed`, `version_conflict`, `last_super_admin`.

Every session payload also carries `session.backdated`, `session.ends_at`, `session.in_grace`, `players[].attended`, and
 `players[].here` (open presence batch), `players[].no_show` (explicit mark, or automatic once the session has ended with no batch) and `session.admins` `[{name, owner, user_id}]` (owner admin, then admins/super admins who are participants, then other active super admins; `user_id` removed in the public form).

Mutating session RPCs take `p_expected_version int`, and return the session payload: `{session:{id,title,status,version,created_at,expires_at,closed_at,created_by,created_by_name,is_live,is_upcoming}, players:[{user_id,name}], matches:[{id,score_a,score_b,team_a:[{user_id,name}],team_b:[...],created_at,updated_at}], standings:[{user_id,name,played,won,lost,points_for,points_against,diff}]}`. Check order: not_found, forbidden, window/closed (skipped for super admin), then version_conflict. A no-op `update_session`/`set_session_players` returns the payload without bumping the version.

## Public (no token)
| function | returns | notes |
|---|---|---|
| `get_live_sessions(p_token default null)` | list of live session payloads. Sessions the caller can view (participant, owning admin, super admin) come back in full; all others in public form (names and scores only: no user ids, no `created_by`) | polled every 60 s |
| `login(p_username, p_passcode)` | success: `{ok:true, token, user:{id, username, display_name, role, permissions:[{permission, scope}]}}`; failure: `{ok:false, error:'invalid_credentials'\|'locked_out'}` | returned, not raised, so failed attempts are recorded; 30-day session |

## Session
| function | permission | notes |
|---|---|---|
| `logout(p_token)` | – | deletes session |
| `whoami(p_token)` | – | user and permission list, used by UI to show or hide controls |
| `change_passcode(p_token, p_current, p_new)` | – (own account) | success `{ok:true}`; failure `{ok:false, error:'invalid_credentials'\|'locked_out'}` (returned so the attempt is recorded); `invalid_input` (detail `passcode`) if the new one is under 6 characters or equals the current. Revokes the user's other sessions |

## Sessions
| function | permission (scope) | notes |
|---|---|---|
| `create_session(p_token, p_title, p_player_ids uuid[], p_starts_at timestamptz default null, p_ends_at timestamptz default null)` (a start more than 5 minutes ago needs `backdate_sessions`; more than 5 minutes ahead needs `schedule_sessions`) | add_sessions; schedule_sessions when `p_starts_at` is given | `starts_at` = now or `p_starts_at` (not in the past, at most 7 days ahead, else `invalid_input` detail `starts_at`); `expires_at = starts_at + 4h`; version 1, history `session_created` |
| `update_session(p_token, p_session_id, p_title, p_expected_version, p_ends_at default null)` | edit_sessions (own/all) | optional new end time: within `starts_at + 15 min .. + 3h30`; not in the past and not after the session ended (super admin exempt); also moves `expires_at`; recorded in history |
| `rename_session(p_token, p_session_id, p_title)` | edit_sessions (own/all) | title only, no version check; non-super: session open and within the entry window (`session_closed` / `window_expired` otherwise); super admin: any time; versioned |
| `set_session_players(p_token, p_session_id, p_player_ids, p_expected_version)` | edit_sessions (own/all) | cannot remove a player who has matches |
| `close_session(p_token, p_session_id, p_expected_version)` | close_sessions (own/all) | |
| `reopen_session(p_token, p_session_id, p_expected_version)` | edit_sessions (all) | super admin only; starts a fresh 4-hour window |
| `delete_session(p_token, p_session_id)` | delete_sessions (all) | hard delete, cascades matches and history |
| `my_sessions(p_token)` | view_sessions (participant/own/all) | up to 100 full payloads, newest first, including live ones |
| `get_session(p_session_id, p_token default null)` | view_sessions (participant/own/all), or live and public | full payload |

## Passcodes
`create_user`, `reset_passcode`, `change_passcode` require exactly 6 digits: `invalid_input` detail `passcode` (format) or `passcode_weak` (repeated digit or straight run). Login accepts any existing passcode.

## Matches
| function | permission (scope) | notes |
|---|---|---|
| `add_match(p_token, p_session_id, p_team_a uuid[], p_team_b uuid[], p_score_a, p_score_b, p_expected_version, p_status default 'completed')` | add_matches | validates participants, each team 1–2 players (1v1, 1v2, 2v1, 2v2); no tie when `completed`; `scheduled` stores 0–0 |
| `edit_match(p_token, p_match_id, p_team_a, p_team_b, p_score_a, p_score_b, p_expected_version, p_status default null)` | edit_matches | null keeps the current status |
| `set_match_status(p_token, p_match_id, p_status, p_expected_version)` | edit_matches | scheduled/live/completed; completed needs different scores; versioned |
| `adjust_score(p_token, p_match_id, p_side 'a'\|'b', p_delta -1\|1)` | score_matches | live matches only; 0–50 (`+1` at 50 and `-1` at 0 are no-ops); returns `{score_a, score_b}`; no version check, no version bump, no history |
| `delete_match(p_token, p_match_id, p_expected_version)` | delete_matches (own/all) | players do not have this permission |

All match RPCs require the session to be open and unexpired, except for super admin.

## Voice (2026-12-22)
| RPC | Permission | Notes |
|---|---|---|
| `voice_begin(p_token, p_session_id)` | voice_matches | Same session-state rules as add_match (without a version). Counts one use against `voice_daily_limit` (`rate_limited` when exceeded). Returns `{players:[{user_id,name}], remaining, limit}`; the limit comes from `voice_daily_limits` by the user's role, else its `default`. Called by the Edge Function, not by the page. |

| `voice_record(p_token, p_session_id, p_outcome, p_input_tokens)` | service role only | Appends a `voice_log` row for the session's user; silently ignores an unknown session. Called by the Edge Function, never by the page. |

### Edge Function `POST /functions/v1/voice-match`
Request (JSON): `{token, session_id, audio, teams?: {a:[user_id], b:[user_id]}}` (teams already selected on screen), `audio` = base64 WAV (16-bit PCM, 0.5 to 30 s). Headers: `Content-Type`, `apikey` (publishable key). CORS: only allowlisted origins.

Success `200`: `{ok:true, tokens, team_a:[{user_id,name}], team_b:[...], score_a, score_b, uncertain:["team_a"|"team_b"|"score_a"|"score_b"]}`.
Failure: `{ok:false, code, message, tokens?}` (`tokens` only when the model was reached) with status 400 (`bad_request`, `bad_audio`, `too_short`, `too_long`, `no_speech`, `blocked`), 401 `unauthenticated`, 403 `forbidden` / `origin`, 404 `not_found`, 409 (`session_closed`, `not_started`, `window_expired`), 422 (`not_a_result`, `no_players`, `ambiguous`), 429 `rate_limited` / `busy`, 500 `misconfigured`, 502 `upstream`, 504 `timeout`.

| `my_stats(p_token)` | own account | `{formats:{all,'1v1','2v1','2v2'}}`, each `{played,won,lost,drawn,points_for,points_against,sessions,form:['W'|'L'|'D'] (newest first, max 10), streak:{result,count}, best_win_streak, partners:[{name,played,won,drawn}], opponents:[...]}` |

| `my_sessions(p_token, p_limit, p_offset)` | view_sessions | replaces the one-argument form; newest first, finished and back-dated only; `p_limit` 1 to 101 (default 10). |

| `restore_match(p_token, p_match_id, p_expected_version)` | delete_matches | re-inserts a deleted match from history (same id and time); versioned as `match_added`. |
| `recent_players(p_token)` | add_sessions | `{last:[{id,username,display_name}], recent:[…]}` from the caller's latest sessions; active users only. |

Venues (2026-12-23): `create_session` and `update_session` take `p_venue` (name; on update `null` keeps, `''` removes); session payloads carry `session.venue`; `recent_players` also returns `venues` and `last_venue`. Titles may be empty.

| `list_venues(p_token)` | manage_venues or add_sessions | `{venues:[{id,name,location,courts:[{id,name,type}]}], court_types:[name]}` |
| `save_venue(p_token, p_id, p_name, p_location)` | manage_venues | `p_id` null adds; `invalid_input` `venue` / `venue_taken` / `location`. |
| `save_court(p_token, p_id, p_venue_id, p_name, p_type)` | manage_venues | `p_id` null adds; `court` / `court_taken` / `court_type`. |
| `delete_court(p_token, p_id)` | manage_venues | |

`create_session` / `update_session` also take `p_court` (name; needs a venue). Session payloads carry `court`, `court_type`, `venue_location` (signed-in only). `my_stats` formats: `all, 1v1, 2v1, 1v2, 2v2`.

## History
| function | permission (scope) | returns |
|---|---|---|
| `get_session_history(p_token, p_session_id)` | view_history | rows of `{version, action, actor_name, at, changes}` (no snapshots) |
| `get_session_version(p_token, p_session_id, p_version)` | view_history | the session as of that version: `{session, players, matches, standings, version, action, actor_name, at}` |

## Players
| function | permission | notes |
|---|---|---|
| `list_players(p_token)` | add_sessions | `[{id, display_name, username}]` of active users, for choosing participants (searchable by both) |

## Attendance (admins of the session only: manage_presence)
| function | notes |
|---|---|
| `check_in(p_token, p_session_id, p_user_ids uuid[])` | starts a batch at server time for each listed participant who is not already checked in; session must be live (super admin bypass) |
| `check_out(p_token, p_session_id, p_user_ids uuid[])` | ends the open batch at server time |
| `save_presence(p_token, p_session_id, p_user_id, p_batches jsonb)` | replaces a player's batches with `[{start, end\|null}]` (sorted, non-overlapping, end after start, only the last may be open) |
| `mark_no_show(p_token, p_session_id, p_user_ids uuid[], p_value default true)` | marks (or with `false` clears) an explicit No-Show; session must be active (super admin bypass); only players with no batches (`invalid_input` detail `has_presence` otherwise). `check_in` also clears the mark |
| `get_attendance(p_token, p_session_id)` | `{as_of, elapsed_seconds, total_matches, players:[{user_id, name, checked_in, present_seconds, played, fair_share, diff, batches:[{start,end}]}]}` |

## Users (admin.html)
| function | permission | notes |
|---|---|---|
| `list_users(p_token)` | edit_users | admins see players only |
| `create_user(p_token, p_username, p_display_name, p_passcode, p_role)` | add_users | caller picks username; admins may only create role `player` (else `forbidden`) |
| `update_user(p_token, p_user_id, p_display_name, p_role, p_active)` | edit_users | revokes sessions when deactivated; cannot demote last super admin; admins may only edit players and keep them players |
| `reset_passcode(p_token, p_user_id, p_new_passcode)` | edit_users | revokes sessions; admins: players only |
| `delete_user(p_token, p_user_id)` | delete_users | match history kept via display_name snapshot; cannot delete last super admin |
| `list_roles(p_token)` | edit_users | roles and their permissions, read-only; admins see `player` only |

## Seed
`seed_super_admin.sql`, run manually in the Supabase SQL editor. It contains a `CHANGE_ME` placeholder for the username and passcode, and is never committed with real values.

## Open sessions and Playo import
- `find_overlaps(p_token, p_venue, p_court, p_starts_at, p_ends_at)` → `[{id, starts_at, ends_at, venue, court, created_by_name, can_open}]`. Needs `add_sessions`.
- `playo_resolve(p_token, p_game, p_session_id)` → with neither: permission check; with a game: the game plus `user_id` per player, `our_venue`, `our_court`, `existing`; with a session: also `current` and `left`, or `{game}` when no game is given. Needs `add_sessions`, or `edit_sessions` on the session.
- `save_playo(p_token, p_session_id, p_game, p_links)` fills empty `external_ids`, venue location and court type. Needs `edit_sessions` on the session; links only players in it.
- Function `playo-import`: POST `{token, url}` or `{token, session_id}` → `{ok, game}` or `{ok: false, code, message}`.
- `set_session_organiser(p_token, p_session_id, p_user_id, p_organiser)` → session. Errors: `forbidden`, `invalid_input` (not a player), `last_organiser`. Rules: FR-161, FR-162.
- `answer_link(p_token, p_app, p_accept)` → own user (with `playo: {id, confirmed}` or null). `unlink_user_link(p_token, p_user_id, p_app)` (super admin) → user. `playo_resolve` players also carry `unconfirmed` and `rejected_by`.

## Courts and Playo linking (FR-171–FR-174)
- `create_session`, `update_session`, `find_overlaps` accept `p_courts: [{name, type}]` (up to 20). `p_court`/`p_court_type` remain as the one-court form. The snapshot has `courts: [{name, type, locked}]`.
- Errors: `venue_locked`, `court_locked`; `invalid_input` with detail `courts`, `court_which`, `game`, `game_taken`.
- `playo_resolve(p_token, p_game, p_session_id)` also works for an unlinked session and returns `linked`, `venue_differs`, `session_venue`, the session's times and `members`.
- `save_playo` links the game to the session and locks its courts.
- `playo_record(p_token, p_game)`: service role only, called by the import function. `save_playo(..., p_take)` uses that record; errors `playo_unread`, `playo_not_in_game`. `playo_resolve` also returns `me` and `can_take`.

## Stats by date
`my_stats(p_token, p_from, p_to)`: optional dates filter by session start (`p_to` exclusive). `my_matches(p_token, p_format, p_from, p_to, p_offset, p_partner, p_result, p_venue)` returns `{total, partners, venues, matches}`, 10 at a time, newest first. `trend` always covers all dates.
