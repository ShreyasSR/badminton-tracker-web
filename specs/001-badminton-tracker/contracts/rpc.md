# RPC Contracts

All functions are `SECURITY DEFINER`, `SET search_path = public`, and executable by `anon` (the app has no other DB role). Authenticated calls pass `p_token` (the raw session token). Every function resolves `p_token` to a user, rejects inactive users, and then checks `can(user, permission, game)`.

Errors are raised as `RAISE EXCEPTION` with a stable code in `MESSAGE`: `unauthenticated`, `forbidden`, `not_started`, `game_ended`, `not_found`, `invalid_input`, `username_taken`, `locked_out`, `window_expired`, `game_closed`, `version_conflict`, `last_super_admin`.

Every game payload also carries `game.backdated`, `game.ends_at`, `game.in_grace`, `players[].attended`, and
 `players[].here` (open presence batch), `players[].no_show` (explicit mark, or automatic once the game has ended with no batch) and `game.admins` `[{name, owner, user_id}]` (owner admin, then admins/super admins who are participants, then other active super admins; `user_id` removed in the public form).

Mutating game RPCs take `p_expected_version int`, and return the game payload: `{game:{id,title,status,version,created_at,expires_at,closed_at,created_by,created_by_name,is_live,is_upcoming}, players:[{user_id,name}], matches:[{id,score_a,score_b,team_a:[{user_id,name}],team_b:[...],created_at,updated_at}], standings:[{user_id,name,played,won,lost,points_for,points_against,diff}]}`. Check order: not_found, forbidden, window/closed (skipped for super admin), then version_conflict. A no-op `update_game`/`set_game_players` returns the payload without bumping the version.

## Public (no token)
| function | returns | notes |
|---|---|---|
| `get_live_games(p_token default null)` | list of live game payloads. Games the caller can view (participant, owning admin, super admin) come back in full; all others in public form (names and scores only: no user ids, no `created_by`) | polled every 60 s |
| `login(p_username, p_passcode)` | success: `{ok:true, token, user:{id, username, display_name, role, permissions:[{permission, scope}]}}`; failure: `{ok:false, error:'invalid_credentials'\|'locked_out'}` | returned, not raised, so failed attempts are recorded; 30-day session |

## Session
| function | permission | notes |
|---|---|---|
| `logout(p_token)` | – | deletes session |
| `whoami(p_token)` | – | user and permission list, used by UI to show or hide controls |
| `change_passcode(p_token, p_current, p_new)` | – (own account) | success `{ok:true}`; failure `{ok:false, error:'invalid_credentials'\|'locked_out'}` (returned so the attempt is recorded); `invalid_input` (detail `passcode`) if the new one is under 6 characters or equals the current. Revokes the user's other sessions |

## Games
| function | permission (scope) | notes |
|---|---|---|
| `create_game(p_token, p_title, p_player_ids uuid[], p_starts_at timestamptz default null, p_ends_at timestamptz default null)` (a start more than 5 minutes ago needs `backdate_games`; more than 5 minutes ahead needs `schedule_games`) | add_games; schedule_games when `p_starts_at` is given | `starts_at` = now or `p_starts_at` (not in the past, at most 7 days ahead, else `invalid_input` detail `starts_at`); `expires_at = starts_at + 4h`; version 1, history `game_created` |
| `update_game(p_token, p_game_id, p_title, p_expected_version, p_ends_at default null)` | edit_games (own/all) | optional new end time: within `starts_at + 15 min .. + 3h30`; not in the past and not after the game ended (super admin exempt); also moves `expires_at`; recorded in history |
| `rename_game(p_token, p_game_id, p_title)` | edit_games (own/all) | title only, no version check; non-super: game open and within the entry window (`game_closed` / `window_expired` otherwise); super admin: any time; versioned |
| `set_game_players(p_token, p_game_id, p_player_ids, p_expected_version)` | edit_games (own/all) | cannot remove a player who has matches |
| `close_game(p_token, p_game_id, p_expected_version)` | close_games (own/all) | |
| `reopen_game(p_token, p_game_id, p_expected_version)` | edit_games (all) | super admin only; starts a fresh 4-hour window |
| `delete_game(p_token, p_game_id)` | delete_games (all) | hard delete, cascades matches and history |
| `my_games(p_token)` | view_games (participant/own/all) | up to 100 full payloads, newest first, including live ones |
| `get_game(p_game_id, p_token default null)` | view_games (participant/own/all), or live and public | full payload |

## Passcodes
`create_user`, `reset_passcode`, `change_passcode` require exactly 6 digits: `invalid_input` detail `passcode` (format) or `passcode_weak` (repeated digit or straight run). Login accepts any existing passcode.

## Matches
| function | permission (scope) | notes |
|---|---|---|
| `add_match(p_token, p_game_id, p_team_a uuid[], p_team_b uuid[], p_score_a, p_score_b, p_expected_version, p_status default 'completed')` | add_matches | validates participants, each team 1–2 players (1v1, 1v2, 2v1, 2v2); no tie when `completed`; `scheduled` stores 0–0 |
| `edit_match(p_token, p_match_id, p_team_a, p_team_b, p_score_a, p_score_b, p_expected_version, p_status default null)` | edit_matches | null keeps the current status |
| `set_match_status(p_token, p_match_id, p_status, p_expected_version)` | edit_matches | scheduled/live/completed; completed needs different scores; versioned |
| `adjust_score(p_token, p_match_id, p_side 'a'\|'b', p_delta -1\|1)` | score_matches | live matches only; 0–50 (`+1` at 50 and `-1` at 0 are no-ops); returns `{score_a, score_b}`; no version check, no version bump, no history |
| `delete_match(p_token, p_match_id, p_expected_version)` | delete_matches (own/all) | players do not have this permission |

All match RPCs require the game to be open and unexpired, except for super admin.

## Voice (2026-12-22)
| RPC | Permission | Notes |
|---|---|---|
| `voice_begin(p_token, p_game_id)` | voice_matches | Same game-state rules as add_match (without a version). Counts one use against `voice_daily_limit` (`rate_limited` when exceeded). Returns `{players:[{user_id,name}], remaining, limit}`; the limit comes from `voice_daily_limits` by the user's role, else its `default`. Called by the Edge Function, not by the page. |

| `voice_record(p_token, p_game_id, p_outcome, p_input_tokens)` | service role only | Appends a `voice_log` row for the session's user; silently ignores an unknown session. Called by the Edge Function, never by the page. |

### Edge Function `POST /functions/v1/voice-match`
Request (JSON): `{token, game_id, audio}`, `audio` = base64 WAV (16-bit PCM, 0.5 to 30 s). Headers: `Content-Type`, `apikey` (publishable key). CORS: only allowlisted origins.

Success `200`: `{ok:true, tokens, team_a:[{user_id,name}], team_b:[...], score_a, score_b, uncertain:["team_a"|"team_b"|"score_a"|"score_b"]}`.
Failure: `{ok:false, code, message, tokens?}` (`tokens` only when the model was reached) with status 400 (`bad_request`, `bad_audio`, `too_short`, `too_long`, `no_speech`, `blocked`), 401 `unauthenticated`, 403 `forbidden` / `origin`, 404 `not_found`, 409 (`game_closed`, `not_started`, `window_expired`), 422 (`not_a_result`, `no_players`, `ambiguous`), 429 `rate_limited` / `busy`, 500 `misconfigured`, 502 `upstream`, 504 `timeout`.

## History
| function | permission (scope) | returns |
|---|---|---|
| `get_game_history(p_token, p_game_id)` | view_history | rows of `{version, action, actor_name, at, changes}` (no snapshots) |
| `get_game_version(p_token, p_game_id, p_version)` | view_history | the game as of that version: `{game, players, matches, standings, version, action, actor_name, at}` |

## Players
| function | permission | notes |
|---|---|---|
| `list_players(p_token)` | add_games | `[{id, display_name, username}]` of active users, for choosing participants (searchable by both) |

## Attendance (admins of the game only: manage_presence)
| function | notes |
|---|---|
| `check_in(p_token, p_game_id, p_user_ids uuid[])` | starts a batch at server time for each listed participant who is not already checked in; game must be live (super admin bypass) |
| `check_out(p_token, p_game_id, p_user_ids uuid[])` | ends the open batch at server time |
| `save_presence(p_token, p_game_id, p_user_id, p_batches jsonb)` | replaces a player's batches with `[{start, end\|null}]` (sorted, non-overlapping, end after start, only the last may be open) |
| `mark_no_show(p_token, p_game_id, p_user_ids uuid[], p_value default true)` | marks (or with `false` clears) an explicit No-Show; game must be active (super admin bypass); only players with no batches (`invalid_input` detail `has_presence` otherwise). `check_in` also clears the mark |
| `get_attendance(p_token, p_game_id)` | `{as_of, elapsed_seconds, total_matches, players:[{user_id, name, checked_in, present_seconds, played, fair_share, diff, batches:[{start,end}]}]}` |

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
