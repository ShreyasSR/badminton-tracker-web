const SUPABASE_URL = 'https://plpyasirkjygoxpyueap.supabase.co';
const SUPABASE_KEY = 'sb_publishable_gpVw62i3essbmS1aS6nvHA_wlsPPSdB';
const TOKEN_KEY = 'bt-token';

const sb = window.supabase.createClient(SUPABASE_URL, SUPABASE_KEY, {auth: {persistSession: false, autoRefreshToken: false}});

const $ = id => document.getElementById(id);
const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({'&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;'}[c]));

const ERRORS = {
  unauthenticated: 'You have been logged out. Please log in again.',
  forbidden: 'You are not allowed to do that.',
  playo_unread: 'Read the game from Playo again, then retry.',
  playo_not_in_game: 'Only someone in the Playo game can import or link it.',
  venue_locked: "The venue comes from Playo and can't be changed.",
  court_locked: "A court booked on Playo can't be removed.",
  last_organiser: 'A session needs at least one organiser. Add a co-organiser first.',
  not_found: 'Not found.',
  username_taken: 'That username is already taken.',
  last_super_admin: 'There must always be at least one active super admin.',
  locked_out: 'Too many failed attempts. Try again in 10 minutes.',
  invalid_credentials: 'Wrong username or passcode.',
  version_conflict: 'Someone else changed this session. Refreshed, please retry.',
  window_expired: 'The 4-hour edit window has ended.',
  session_closed: 'This session is closed.',
  not_started: 'This session has not started yet.',
  session_ended: 'This session has ended.',
  invalid_input: 'Invalid input.'
};
const INPUT_FIELDS = {
  courts: 'A session can have at most 20 courts.',
  game: "That doesn't match this session's Playo game.",
  game_taken: 'That Playo game is already linked to another session.',
  court_which: 'There is more than one court with that name here. Choose Wooden or Synthetic.',
  username: 'Username must be 3–24 characters: letters, numbers, . _ -',
  display_name: 'Name must be 1–40 characters.',
  passcode: 'Passcode must be exactly 6 digits.',
  passcode_weak: 'That passcode is too easy to guess. Avoid repeated digits and runs like 123456.',
  role: 'Pick a valid role.',
  title: 'Title can be at most 60 characters.',
  venue: 'Venue name must be 1–40 characters.',
  venue_taken: 'A venue with that name already exists.',
  court: 'Court name must be 1–30 characters, and needs a venue.',
  court_taken: 'This venue already has a court with that name.',
  court_type: 'Pick a court type from the list.',
  location: 'Enter a web link (https://…) or coordinates like 12.9716, 77.5946.',
  players: 'Pick at least 2 players.',
  players_in_matches: 'A player who already has matches cannot be removed.',
  teams: 'Each team needs 1 or 2 participants, and nobody can be on both teams.',
  scores: 'Scores must be between 0 and 30, and a completed match cannot be 0–0.',
  status: 'Pick a valid match state.',
  match_not_live: 'This match is not live.',
  batches: 'Check the times: each batch needs an end after its start, batches cannot overlap, and only the last one can be open.',
  starts_at: 'Pick a start time from now up to 7 days ahead.',
  ends_at: 'The end time must be between 15 minutes and 3.5 hours after the start.',
  starts_at_past: 'Pick a start time in the past (at most a year back).',
  expected_version: 'Please refresh and try again.'
};

class AppError extends Error {
  constructor(code, detail) {
    super(code === 'invalid_input' && INPUT_FIELDS[detail] ? INPUT_FIELDS[detail] : (ERRORS[code] || 'Something went wrong.'));
    this.code = code; this.detail = detail;
  }
}

const token = () => { try { return localStorage.getItem(TOKEN_KEY); } catch (e) { return null; } };
const setToken = t => { try { t ? localStorage.setItem(TOKEN_KEY, t) : localStorage.removeItem(TOKEN_KEY); } catch (e) {} };

async function rpc(name, args = {}, {auth = true} = {}) {
  const {data, error} = await sb.rpc(name, auth ? {p_token: token(), ...args} : args);
  if (error) {
    const code = (error.message || '').trim();
    if (code === 'unauthenticated') setToken(null);
    throw new AppError(ERRORS[code] ? code : 'unknown', error.details);
  }
  return data;
}

async function login(username, passcode) {
  const r = await rpc('login', {p_username: username, p_passcode: passcode}, {auth: false});
  if (!r.ok) throw new AppError(r.error);
  setToken(r.token);
  return r.user;
}
async function logout() { try { await rpc('logout'); } catch (e) {} setToken(null); }
async function whoami() {
  if (!token()) return null;
  try { return await rpc('whoami'); } catch (e) { return null; }
}
const can = (user, permission, scope) => !!user && user.permissions.some(p => p.permission === permission && (!scope || p.scope === scope));

const PASSCODE_HINT = "Use a unique 6-digit passcode. Don't use anything personal or sensitive, such as your date of birth, card PIN or UPI PIN.";
const PASSCODE_HINT_FOR_OTHERS = "Use a unique 6-digit passcode. Don't use anything personal to them, such as a date of birth or PIN. They choose their own at first login.";
const isSixDigits = p => /^[0-9]{6}$/.test(p || '');

// ---------- Voice entry (see specs FR-056 to FR-065) ----------
const VOICE_MAX_SECONDS = 10;     // a recording stops by itself after this long
const VOICE_TIMEOUT_MS = 10000;   // give up waiting for the voice service after this long
const VOICE_INR_PER_M_TOKENS = 9.5;   // rupees per million input tokens, for the approximate cost shown after a voice call
const VOICE_URL = SUPABASE_URL + '/functions/v1/voice-match';
const VOICE_ERRORS = {
  mic_denied: 'Microphone access is blocked. Allow it in your browser settings and try again.',
  mic_missing: 'No microphone was found on this device.',
  unsupported: "Voice entry isn't supported in this browser.",
  network: "Couldn't reach the server. Check your connection and try again.",
  client_timeout: `That took longer than ${Math.round(VOICE_TIMEOUT_MS / 1000)} seconds. Please try again.`,
  bad_audio: "The recording couldn't be read. Please try again.",
  too_short: 'That was too short. Say both teams and their scores.',
  too_long: 'That recording was too long.',
  no_speech: "I couldn't hear anything. Check your microphone and try again.",
  rate_limited: "You've used today's voice limit. Enter this match by hand.",
  not_a_result: "That didn't sound like a match result. Try: “Anish Naveen 21, Shreyas Yeshwanth 10”.",
  no_players: "I couldn't make out the players. Say both teams' names with their scores, or pick the teams first and say just the scores.",
  ambiguous: 'I heard the same player more than once. Please try again, saying each name clearly.',
  timeout: 'The voice service took too long. Please try again.',
  busy: 'The voice service is busy. Try again in a minute.',
  blocked: 'The recording was rejected by the voice service. Please try again.',
  upstream: 'The voice service had a problem. Please try again, or enter the match by hand.',
  misconfigured: "Voice entry isn't set up correctly yet. Please tell the admin.",
  origin: "This page isn't allowed to use voice entry.",
  unauthenticated: ERRORS.unauthenticated, forbidden: 'You are not allowed to use voice entry for this session.',
  not_found: ERRORS.not_found, session_closed: ERRORS.session_closed, not_started: ERRORS.not_started, window_expired: ERRORS.window_expired,
  bad_request: 'Something went wrong. Please try again.'
};

const voiceUse = tokens => typeof tokens === 'number'
  ? `${tokens.toLocaleString('en-IN')} tokens · ≈ ₹${(tokens * VOICE_INR_PER_M_TOKENS / 1e6).toFixed(4)}` : '';
