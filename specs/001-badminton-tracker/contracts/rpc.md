# RPC Contracts

All functions are `SECURITY DEFINER`, `SET search_path = public`, and executable by `anon` (the app has no other DB role). Authenticated calls pass `p_token` (the raw session token). Every function resolves `p_token` to a user, rejects inactive users, and then checks `can(user, permission, game)`.

Errors are raised as `RAISE EXCEPTION` with a stable code in `MESSAGE`: `unauthenticated`, `forbidden`, `not_found`, `invalid_input`, `username_taken`, `locked_out`, `window_expired`, `game_closed`, `version_conflict`, `last_super_admin`.

Mutating game RPCs take `p_expected_version int`, and return the game payload: `{game:{id,title,status,version,created_at,expires_at,closed_at,created_by,created_by_name,is_live}, players:[{user_id,name}], matches:[{id,score_a,score_b,team_a:[{user_id,name}],team_b:[...],created_at,updated_at}], standings:[{user_id,name,played,won,lost,points_for,points_against,diff}]}`. Check order: not_found, forbidden, window/closed (skipped for super admin), then version_conflict. A no-op `update_game`/`set_game_players` returns the payload without bumping the version.

## Public (no token)
| function | returns | notes |
|---|---|---|
| `get_live_games(p_token default null)` | list of live game payloads. Games the caller can view (participant, owning admin, super admin) come back in full; all others in public form (names and scores only: no user ids, no `created_by`) | polled every ~5s |
| `login(p_username, p_passcode)` | success: `{ok:true, token, user:{id, username, display_name, role, permissions:[{permission, scope}]}}`; failure: `{ok:false, error:'invalid_credentials'\|'locked_out'}` | returned, not raised, so failed attempts are recorded; 30-day session |

## Session
| function | permission | notes |
|---|---|---|
| `logout(p_token)` | – | deletes session |
| `whoami(p_token)` | – | user and permission list, used by UI to show or hide controls |

## Games
| function | permission (scope) | notes |
|---|---|---|
| `create_game(p_token, p_title, p_player_ids uuid[])` | add_games | sets `expires_at`, version 1, history `game_created` |
| `update_game(p_token, p_game_id, p_title, p_expected_version)` | edit_games (own/all) | |
| `set_game_players(p_token, p_game_id, p_player_ids, p_expected_version)` | edit_games (own/all) | cannot remove a player who has matches |
| `close_game(p_token, p_game_id, p_expected_version)` | close_games (own/all) | |
| `reopen_game(p_token, p_game_id, p_expected_version)` | edit_games (all) | super admin only; starts a fresh 4-hour window |
| `delete_game(p_token, p_game_id)` | delete_games (all) | hard delete, cascades matches and history |
| `my_games(p_token)` | view_games (participant/own/all) | up to 100 full payloads, newest first, including live ones |
| `get_game(p_game_id, p_token default null)` | view_games (participant/own/all), or live and public | full payload |

## Matches
| function | permission (scope) | notes |
|---|---|---|
| `add_match(p_token, p_game_id, p_team_a uuid[], p_team_b uuid[], p_score_a, p_score_b, p_expected_version)` | add_matches | validates participants, each team 1–2 players (1v1, 1v2, 2v1, 2v2), no tie |
| `edit_match(p_token, p_match_id, p_team_a, p_team_b, p_score_a, p_score_b, p_expected_version)` | edit_matches | |
| `delete_match(p_token, p_match_id, p_expected_version)` | delete_matches (own/all) | players do not have this permission |

All match RPCs require the game to be open and unexpired, except for super admin.

## History
| function | permission (scope) | returns |
|---|---|---|
| `get_game_history(p_token, p_game_id)` | view_history | rows of `{version, action, actor_name, at, changes}` (no snapshots) |
| `get_game_version(p_token, p_game_id, p_version)` | view_history | the game as of that version: `{game, players, matches, standings, version, action, actor_name, at}` |

## Players
| function | permission | notes |
|---|---|---|
| `list_players(p_token)` | add_games | `[{id, display_name}]` of active users, for choosing participants |

## Users (admin.html)
| function | permission | notes |
|---|---|---|
| `list_users(p_token)` | edit_users | |
| `create_user(p_token, p_username, p_display_name, p_passcode, p_role)` | add_users | super admin picks username |
| `update_user(p_token, p_user_id, p_display_name, p_role, p_active)` | edit_users | revokes sessions when deactivated; cannot demote last super admin |
| `reset_passcode(p_token, p_user_id, p_new_passcode)` | edit_users | revokes sessions |
| `delete_user(p_token, p_user_id)` | delete_users | match history kept via display_name snapshot; cannot delete last super admin |
| `list_roles(p_token)` | edit_users | roles and their permissions, read-only |

## Seed
`seed_super_admin.sql`, run manually in the Supabase SQL editor. It contains a `CHANGE_ME` placeholder for the username and passcode, and is never committed with real values.
