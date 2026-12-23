let me = null, tab = 'live';
let live = [], mineList = [], players = [];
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
  mstatus: 'completed', auto: false, attOpen: true, attEdit: null, keep: [], end: '', endTouched: false, endOrig: '', past: false, win: null, more: false, chips: false, saved: null, vnote: null, vuse: '', rn: false, rtitle: '', rerr: ''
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
async function refresh({mine = false} = {}) {
  let pub;
  try { pub = await rpc('get_live_sessions', {p_token: token()}, {auth: false}); }
  catch (e) {
    if (e.code !== 'unauthenticated') throw e;
    me = null;
    pub = await rpc('get_live_sessions', {p_token: null}, {auth: false});
  }
  let changed = false;
  const nl = JSON.stringify(pub);
  if (nl !== sigLive) { sigLive = nl; live = pub; changed = true; }
  if (mine && me) {
    const m = await rpc('my_sessions');
    const nm = JSON.stringify(m);
    if (nm !== sigMine) { sigMine = nm; mineList = m; changed = true; }
    let t = null; try { t = await rpc('my_stats'); } catch (e) { if (e.code === 'unauthenticated') throw e; }
    if (JSON.stringify(t) !== JSON.stringify(myStats)) { myStats = t; changed = true; }
  }
  if (!me) { mineList = []; sigMine = ''; att = {}; myStats = null; }
  if (me) {
    const cur = [...live, ...mineList].filter(p => p.session.is_live && isAdminOf(p)).map(p => p.session.id);
    const ids = [...new Set(cur)];
    await Promise.all(ids.map(loadAtt));
    Object.keys(att).forEach(k => { if (!ids.includes(k) && !(ui[k] && ui[k].exp)) delete att[k]; });
    const na = JSON.stringify(att, (k, v) => k === 'as_of' ? undefined : v);
    if (na !== sigAtt) { sigAtt = na; changed = true; }
  }
  lastOk = new Date();
  return changed;
}
async function loadAtt(id) {
  try { att[id] = await rpc('get_attendance', {p_session_id: id}); }
  catch (e) { delete att[id]; if (e.code === 'unauthenticated') me = null; }
}
async function loadPlayers() {
  try { players = await rpc('list_players'); } catch (e) { players = []; }
}
