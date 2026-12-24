# Research & Decisions

## D1: Custom passcode auth in Postgres vs Supabase Auth
- **Decision**: Custom `users` / `login_sessions` tables with bcrypt and RPCs.
- **Why**: Supabase Auth user creation needs the service-role key, which can't live in a static page. Username + passcode, with the super admin choosing usernames, maps directly onto our own table.
- **Rejected**: Supabase Auth with synthetic emails (needs a server or Edge Function for admin-created users); passcode-only login (low entropy, uniqueness leaks other users' passcodes).
- **Risk**: We own brute-force protection, so we have a `login_attempts` lockout, and login sessions are stored hashed.

## D2: Polling vs Supabase Realtime for live sessions
- **Decision**: Poll `get_live_sessions()` every 60 seconds (was 5 s; reduced to limit database load), plus on tab focus, after the user's own actions, and via a Refresh now button.
- **Why**: Realtime requires table-level SELECT policies, which would expose private history and conflict with fully locked tables.
- **Trade-off**: Up to 60 s latency for other people's changes, acceptable for badminton. Poll only while the tab is visible.

## D3: Permissions as data
- **Decision**: `roles`, `permissions`, and `role_permissions(scope)`, with one `can()` function.
- **Why**: Requested explicitly (add_users, edit_sessions, ...), and scopes (`own`, `participant`, `all`) express "admins manage own sessions only" and "participants edit their sessions" without special cases.

## D4: Versioned history with full snapshots
- **Decision**: `sessions.version` plus append-only `session_history` with `changes` (before/after) and a full `snapshot`.
- **Why**: Sessions are small (tens of matches), so snapshots are cheap and make "state at version N" and diffs trivial. `expected_version` doubles as optimistic concurrency control.
- **Rejected**: Reconstructing state by replaying events (more code, more bugs); row-level triggers per table (harder to attach a meaningful action and actor).

## D5: Deleting users with history
- **Decision**: Hard delete is allowed (super admin only). `match_players.user_id` and `sessions.created_by` use `ON DELETE SET NULL`, with `display_name` snapshots so history still reads correctly. Deactivation is the soft alternative.

## D6: Time window is computed
- **Decision**: `expires_at` stored on the session and compared with `now()` in each RPC. No cron or scheduled closing.
- **Why**: Fewer moving parts, and it works on the free tier even when the project is idle.

## D8: Origin allowlist
- **Decision**: A `db_pre_request` gate that rejects browser requests whose `Origin` is not on `app_config.allowed_origins`.
- **Why**: Supabase has no allowed-origins or IP setting for its web API (CORS answers `*`, any origin is accepted; verified). A pre-request function is the supported hook.
- **Limits**: Non-browser clients can fake or omit headers (omitted is rejected, faked is not). It stops other websites from calling the API with the public key from a visitor's browser. It does not replace RLS, role checks, or lockouts. IP restriction was rejected: visitors' IPs are arbitrary and Network Restrictions only cover direct database connections (paid).
- **Operate**: add an origin with `update app_config set value = value || '"https://example.com"' where key = 'allowed_origins';`. Disable everything with `alter role authenticator reset pgrst.db_pre_request; notify pgrst, 'reload config';`.

## D9: Automatic closing
- **Decision**: A `pg_cron` job (`auto-close-sessions`, every 5 minutes) calls `app_auto_close_sessions()`, which closes sessions one hour after `ends_at` and writes a normal version/history entry attributed to "System".
- **Why**: a database never acts on its own; without a scheduled job a session would stay `open` forever after its window. pg_cron is available on the free tier.
- **Operate**: `select * from cron.job_run_details order by start_time desc limit 5;` shows runs; `select cron.unschedule('auto-close-sessions');` turns it off.

## D10: Voice entry via Supabase Edge Function
- **Decision**: A Deno Edge Function `voice-match` holds the Gemini key (Supabase secret), checks the app session through the `voice_begin` RPC, and calls the Gemini Decisions API (`gemini-decision-2`).
- **Why**: the site is static and public, so a key in the page would be copied. Edge Functions are on the free plan (500,000 invocations a month, 150 s request limit, 256 MB), same platform and CLI as the database, and the app's own login and permission model is reused.
- **Why Decisions**: it answers typed questions (pick-one, yes/no) with calibrated probabilities and no output tokens, so extraction is seven pick-one questions plus a confidence check instead of free-text parsing.
- **Gateway**: the function is deployed with `--no-verify-jwt` because the site uses a publishable key, not a JWT; authentication is the app session token. It calls PostgREST with an allowed `Origin` so the origin gate (D8) still applies.
- **Limits**: daily per-user counter limited by role (`voice_daily_limits`: 30 default, 100 super admin); client timeout 10 s, server model timeout 8 s; recording capped at 10 s. Audio is not stored. Gemini free-tier content may be used by Google to improve products; use a paid key if that matters.
- **Operate**: `supabase secrets set GEMINI_API_KEY=...`, `supabase functions deploy voice-match --no-verify-jwt`.

## D11: Voice privacy alternatives (considered, not adopted)
- **Context**: D10 sends the recorded audio to Google (Gemini Decisions API). If privacy of the recordings becomes a concern, these are the options, from simplest to heaviest. None has been built or tested in this app.
- **Pitch shifting with Web Audio or Tone.js**: shift the pitch (and optionally formants) before upload. Cheap, real time, and easy to add to the existing recorder. Weak anonymization: a simple pitch shift can often be reversed and speaker traits survive.
- **SoundTouchJS or Rubber Band (WASM)**: higher quality pitch and tempo change than raw Web Audio, still client side. Same weakness: it disguises the voice but does not remove the speaker's identity.
- **Voice conversion models (RVC, kNN-VC, OpenVoice) via ONNX Runtime Web or TensorFlow.js**: replace the voice with another speaker's, which is real anonymization. The models are tens to hundreds of MB, slow on phones, and not practical for a 10 second clip on a static site.
- **On-device speech-to-text, then send only the text**: the strongest privacy option. Whisper in the browser (Transformers.js or whisper.cpp WASM, "tiny" or "base" model, about 40 to 150 MB, cached after the first load) turns speech into text locally, so Google never receives audio, only something like "Anish Naveen 21, Shreyas Yeshwanth 10". The Decisions API already accepts text input, and the notebook (`tts/voice_score.ipynb`, section 4) shows that path works.
- **Two points that matter for this app**:
  1. Anonymizing the voice does not hide the content. The spoken names identify people, and a pitch shift leaves them in the audio.
  2. Speech-to-text may fit better than anonymization. It removes audio from the path entirely and shrinks the request, which also trims tokens and cost. Trade-offs: a large first download, slower and less accurate recognition on cheap phones, and odd name spellings, because Whisper tiny is weaker than Gemini at accented or mispronounced names.
- **Recommendation if privacy of recordings is the worry**: try local speech-to-text before any voice-changing approach. The simpler mitigations already available are a paid Gemini key (content is not used to improve products) and the no-storage design of D10 (audio is processed in memory; `voice_log` keeps no audio, text or names).

## D12: Database reads per screen (measured 2026-12-23)
- **How measured**: the real page run against a fake database that logs each call, logged in as admin. "Running" = one session in progress.
- **Decision**: fetch only what the screen shows, reuse My sessions and stats, use the data returned by saves, page My sessions by 10 (FR-093 to FR-095).

| Action | Nothing running: old → new | Running: old → new |
|---|---|---|
| Open the site | 4 → 2 | 5 → 3 |
| Live, each idle minute | 1 → 1 | 2 → 2 |
| Return to the app | 1 → 1 | 2 → 2 |
| My sessions, tap | 3 → 1 | 4 → 1 |
| My sessions, each idle minute | 3 → 0 | 4 → 0 |
| Stats, tap | 3 → 1 | 4 → 1 |
| Stats, each idle minute | 3 → 0 | 4 → 0 |
| New session, tap | 1 → 1 | 1 → 1 |
| New session, each idle minute | 1 → 0 | 2 → 0 |
| Open a card or History | 1 → 1 | 1 → 1 |
| Tap Live | 1 → 1 | 2 → 2 |
| Add match open, each idle minute | – | 2 → 2 |
| Live score +1 | – | 1 → 1 |
| Save a match | – | 5 → 2 |

A visitor makes 1 call on opening and 1 a minute, before and after.

- **Payload**: about 9.4 KB per session. My sessions with 5 sessions: 47 KB. At 100 sessions (estimate): about 940 KB a load and 56 MB an hour before; about 94 KB, once, after. Stats: about 8 KB.
- **Since phase 4**: tapping New session, or Edit session, makes 2 calls (`list_players`, `recent_players`) instead of 1. Deleting or restoring a match costs the write plus `get_attendance`, like a save.
- **Watch**: the free plan includes a monthly download allowance (5 GB at the time of writing).

## D7: Spec Kit usage
- **Decision**: Hand-authored Spec Kit layout (`.specify/memory/constitution.md`, `specs/001-badminton-tracker/*`). The `specify` CLI is not required. `specify init --here --integration <agent>` can be run later to add the slash commands without changing these files' structure.
