let me = null, tab = 'live';
let live = [], mineList = [], players = [];
const UNDO_MS = 8000;
const PAGE = 10, FRESH_MS = 5 * 60000;
// My sessions and stats are reused until something changes, they age out, or their tab is tapped again.
let mineAt = 0, statsAt = 0, mineMore = false, mineWanted = PAGE, sigIds = '';
let roleNames = ['player'];
let att = {}, sigAtt = '';
let myStats = null;
const REFRESH_MS = 60000;
let focusR = null;
let sigLive = '', sigMine = '', busy = false, armed = '', loginErr = '', loginUser = '', lastOk = null, focusQ = null;
const ui = {};
const G = id => ui[id] || (ui[id] = {
  exp: undefined, mode: null, err: '', sel: {}, sa: '', sb: '', editMatch: null, title: '', pick: {}, q: '',
  hist: null, ver: null, mfilter: null, f: null, fo: false, fp: 'p', fq: '', sched: false, start: '', nu: null,
  mstatus: 'completed', auto: false, attOpen: true, attEdit: null, keep: [], end: '', endTouched: false, endOrig: '', past: false, venue: '', vnew: '', court: '', vtouched: false, dur: 120, manage: false, undo: null, kind: '2v2', win: null, more: false, chips: false, saved: null, vnote: null, vuse: '', rn: false, rtitle: '', rerr: ''
});

const byName = (p, q) => p.localeCompare(q, undefined, {sensitivity: 'base'});
const names = a => a.map(x => x.name).sort(byName).join(' & ');
const mstr = m => `${names(m.team_a)} ${m.score_a}–${m.score_b} ${names(m.team_b)}`;
const fmt = t => new Date(t).toLocaleString([], {month: 'short', day: 'numeric', hour: '2-digit', minute: '2-digit'});
function left(exp) {
  const m = Math.max(0, Math.round((new Date(exp) - Date.now()) / 60000));
  return m >= 60 ? `${Math.floor(m / 60)}h ${m % 60}m left` : `${m}m left`;
}
function startsIn(t) {
  const m = Math.max(0, Math.round((new Date(t) - Date.now()) / 60000));
  if (m >= 1440) return `${Math.floor(m / 1440)}d ${Math.floor((m % 1440) / 60)}h`;
  return m >= 60 ? `${Math.floor(m / 60)}h ${m % 60}m` : `${m}m`;
}
const fmtT = t => new Date(t).toLocaleTimeString([], {hour: '2-digit', minute: '2-digit'});
const mins = t => Math.max(0, Math.round((new Date(t) - Date.now()) / 60000));
const pad2 = n => String(n).padStart(2, '0');
const localInput = d => `${d.getFullYear()}-${pad2(d.getMonth() + 1)}-${pad2(d.getDate())}T${pad2(d.getHours())}:${pad2(d.getMinutes())}`;
const sessionById = id => [...live, ...mineList].find(p => p.session.id === id);
const hasIds = p => p.players.length > 0 && 'user_id' in p.players[0];
const pkey = x => x.user_id || x.name;
const GEAR = '<svg class="gear" viewBox="0 0 64 64" width="16" height="16" role="img" aria-label="Admin"><title>Admin</title><g fill="#8fd3b6" stroke="#3f3d6e" stroke-width="3" stroke-linejoin="round">' +
  [0, 45, 90, 135].map(a => `<rect x="26" y="3" width="12" height="58" rx="3" transform="rotate(${a} 32 32)"/>`).join('') +
  '<circle cx="32" cy="32" r="20"/></g><circle cx="32" cy="32" r="12" fill="#f1f3f8" stroke="#3f3d6e" stroke-width="3"/><g transform="rotate(-45 32 32)" fill="#777a9c"><rect x="29" y="31" width="6" height="14" rx="3"/><circle cx="32" cy="29" r="7"/><rect x="29.5" y="20" width="5" height="8" fill="#f1f3f8"/></g></svg>';
const adminKeys = g => new Set((g.admins || []).map(a => a.user_id || a.name));
const mark = (x, g) => adminKeys(g).has(pkey(x)) ? GEAR : '';
const adminsHtml = g => (g.admins && g.admins.length) ? `<div class="admins mute small">${g.admins.length > 1 ? 'Admins' : 'Admin'}: ${g.admins.map(a => `<span class="adm-i" title="${a.owner ? 'Session owner' : 'Admin'}">${GEAR}${esc(a.name)}</span>`).join('')}</div>` : '';
const dur = t => { const m = Math.max(0, Math.round((new Date(t) - Date.now()) / 60000)); return m >= 60 ? `${Math.floor(m / 60)}h ${m % 60}m` : `${m}m`; };
const hm = sec => { const m = Math.round((sec || 0) / 60); return `${Math.floor(m / 60)}:${pad2(m % 60)}`; };
const isAdminOf = p => !!me && hasIds(p) && (me.role === 'super_admin' || p.session.created_by === me.id);
const reachedEnd = (a, b) => Math.max(a, b) >= 30 || (Math.max(a, b) >= 21 && Math.abs(a - b) >= 2);
const canComplete = m => reachedEnd(m.score_a, m.score_b);
const sameRecord = (a, b) => a.played === b.played && a.won === b.won && (a.drawn || 0) === (b.drawn || 0) && a.diff === b.diff;
const ranks = rows => rows.reduce((out, r, i) => out.concat(i && sameRecord(r, rows[i - 1]) ? out[i - 1] : i + 1), []);
const isMe = x => !!me && (x.user_id ? x.user_id === me.id : x.name === me.display_name);

// ---------- data ----------
const invalidate = () => { mineAt = statsAt = 0; };
const stale = at => !at || Date.now() - at > FRESH_MS;
const isExpanded = (p, where) => { const e = ui[p.session.id] && ui[p.session.id].exp; return e !== undefined ? e : where === 'live'; };
// Fetch what the current screen shows. changed: something was written, so cached lists are out of date.
// A login that ended (expired, passcode reset, user removed) goes to the login screen, not "offline".
function signedOut() {
  setToken(null); me = null; tab = 'account'; loginErr = ERRORS.unauthenticated;
  att = {}; mineList = []; sigMine = ''; myStats = null; mineMore = false; mineWanted = PAGE; invalidate(); render();
}
async function refresh(options) {
  try { return await fetchScreen(options); }
  catch (e) { if (e.code !== 'unauthenticated') throw e; signedOut(); return true; }
}
async function fetchScreen({changed = false, force = false, att: withAtt = true} = {}) {
  let dirty = false;
  if (changed) invalidate();
  if (changed || force || tab === 'live' || !sigLive) {
    let pub;
    try { pub = await rpc('get_live_sessions', {p_token: token()}, {auth: false}); }
    catch (e) {
      if (e.code !== 'unauthenticated' || me) throw e;
      pub = await rpc('get_live_sessions', {p_token: null}, {auth: false});
    }
    const nl = JSON.stringify(pub);
    if (nl !== sigLive) { sigLive = nl; live = pub; dirty = true; }
    // a session that left the live list now belongs to My sessions and the stats
    const ids = pub.map(p => p.session.id).join();
    if (sigIds && ids !== sigIds) invalidate();
    sigIds = ids;
  }
  if (!me) { mineList = []; sigMine = ''; att = {}; myStats = null; mineMore = false; mineWanted = PAGE; invalidate(); }
  if (me && tab === 'mine' && (force || stale(mineAt) || mineList.some(p => p.session.is_live))) {
    const m = await rpc('my_sessions', {p_limit: mineWanted + 1, p_offset: 0});
    mineMore = m.length > mineWanted; mineAt = Date.now();
    const list = m.slice(0, mineWanted), nm = JSON.stringify(list);
    if (nm !== sigMine) { sigMine = nm; mineList = list; dirty = true; }
  }
  if (me && tab === 'stats' && (force || stale(statsAt))) {
    let t = null; try { t = await rpc('my_stats'); statsAt = Date.now(); } catch (e) { if (e.code === 'unauthenticated') throw e; }
    if (JSON.stringify(t) !== JSON.stringify(myStats)) { myStats = t; dirty = true; }
  }
  if (me && withAtt) {
    const shown = tab === 'live' ? live : tab === 'mine' ? mineList : [];
    await Promise.all(shown.filter(p => p.session.is_live && isAdminOf(p) && isExpanded(p, tab)).map(p => loadAtt(p.session.id)));
    Object.keys(att).forEach(k => { const p = sessionById(k); if (!p || (!p.session.is_live && !(ui[k] && ui[k].exp))) delete att[k]; });
    const na = JSON.stringify(att, (k, v) => k === 'as_of' ? undefined : v);
    if (na !== sigAtt) { sigAtt = na; dirty = true; }
  }
  lastOk = new Date();
  return dirty;
}
// "View more": only the next page is fetched and added.
async function loadMore() {
  const m = await rpc('my_sessions', {p_limit: PAGE + 1, p_offset: mineList.length});
  mineMore = m.length > PAGE;
  mineList = [...mineList, ...m.slice(0, PAGE).filter(p => !mineList.some(q => q.session.id === p.session.id))];
  mineWanted = Math.max(PAGE, mineList.length); sigMine = JSON.stringify(mineList);
}
// A match or title change returns the whole session: use it instead of reading the lists again.
async function applySession(p) {
  const id = p.session.id, swap = list => list.map(x => x.session.id === id ? p : x);
  live = swap(live); mineList = swap(mineList); sigLive = JSON.stringify(live); sigMine = JSON.stringify(mineList);
  statsAt = 0;
  if (p.session.is_live && isAdminOf(p)) await loadAtt(id); else if (att[id]) await loadAtt(id);
  lastOk = new Date();
}
async function loadAtt(id) {
  try { att[id] = await rpc('get_attendance', {p_session_id: id}); }
  catch (e) { delete att[id]; if (e.code === 'unauthenticated') me = null; }
}
async function loadPlayers() {
  try { players = await rpc('list_players'); } catch (e) { players = []; }
}
