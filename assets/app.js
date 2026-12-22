const SUPABASE_URL = 'https://plpyasirkjygoxpyueap.supabase.co';
const SUPABASE_KEY = 'sb_publishable_gpVw62i3essbmS1aS6nvHA_wlsPPSdB';
const TOKEN_KEY = 'bt-token';

const sb = window.supabase.createClient(SUPABASE_URL, SUPABASE_KEY, {auth: {persistSession: false, autoRefreshToken: false}});

const $ = id => document.getElementById(id);
const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({'&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;'}[c]));

const ERRORS = {
  unauthenticated: 'Your session has expired. Please log in again.',
  forbidden: 'You are not allowed to do that.',
  not_found: 'Not found.',
  username_taken: 'That username is already taken.',
  last_super_admin: 'There must always be at least one active super admin.',
  locked_out: 'Too many failed attempts. Try again in 10 minutes.',
  invalid_credentials: 'Wrong username or passcode.',
  version_conflict: 'Someone else changed this game. Refreshed, please retry.',
  window_expired: 'The 4-hour edit window has ended.',
  game_closed: 'This game is closed.',
  not_started: 'This game has not started yet.',
  game_ended: 'This game has ended.',
  invalid_input: 'Invalid input.'
};
const INPUT_FIELDS = {
  username: 'Username must be 3–24 characters: letters, numbers, . _ -',
  display_name: 'Name must be 1–40 characters.',
  passcode: 'Passcode must be exactly 6 digits.',
  passcode_weak: 'That passcode is too easy to guess. Avoid repeated digits and runs like 123456.',
  role: 'Pick a valid role.',
  title: 'Title must be 1–60 characters.',
  players: 'Pick at least 2 players.',
  players_in_matches: 'A player who already has matches cannot be removed.',
  teams: 'Each team needs 1 or 2 participants, and nobody can be on both teams.',
  scores: 'Scores must be between 0 and 50, and different for a completed match.',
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
const isSixDigits = p => /^[0-9]{6}$/.test(p || '');
