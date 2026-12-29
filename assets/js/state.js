let me = null, tab = 'live';
let live = [], mineList = [], players = [];
const UNDO_MS = 8000;
const PAGE = 10, FRESH_MS = 5 * 60000;
// My sessions and stats are reused until something changes, they age out, or their tab is tapped again.
let mineAt = 0, statsAt = 0, mineMore = false, mineWanted = PAGE, sigIds = '';
let roleNames = ['player'];
let att = {}, sigAtt = '';
let myStats = null;
// Stats for chosen dates ('yyyy-mm-dd'); empty means all time, the latest matches.
let statsRange = {from: '', to: ''}, rangeStats = null, rangeOpen = false, rangeError = '';
const REFRESH_MS = 60000;
let focusR = null;
let sigLive = '', sigMine = '', busy = false, armed = '', loginErr = '', loginUser = '', lastOk = null, focusQ = null;
const ui = {};
const G = id => ui[id] || (ui[id] = {
  mode: null, err: '', sel: {}, sa: '', sb: '', editMatch: null, title: '', pick: {}, q: '',
  hist: null, ver: null, mfilter: null, f: null, fo: false, fp: 'p', fq: '', sched: false, start: '', nu: null,
  mstatus: 'completed', auto: false, attOpen: true, attEdit: null, keep: [], end: '', endTouched: false, endOrig: '', past: false, venue: '', vnew: '', courts: null, lockV: false, vtouched: false, dur: 120, manage: false, undo: null, kind: '2v2', win: null, more: false, chips: false, saved: null, vnote: null, vuse: '', rn: false, rtitle: '', rerr: ''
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
const sessionById = id => [...live, ...(solo ? [solo] : []), ...mineList].find(p => p.session.id === id);
const hasIds = p => p.players.length > 0 && 'user_id' in p.players[0];
const pkey = x => x.user_id || x.name;
// Each session has an organiser (who created it) and any co-organisers.
const orgTag = o => `<span class="gear org-tag">${o.owner ? 'Organiser' : 'Co-organiser'}</span>`;
const orgKey = o => o.user_id || o.name;
const mark = (x, g) => { const o = (g.organisers || []).find(o => orgKey(o) === pkey(x)); return o ? orgTag(o) + ' ' : ''; };
function organisersHtml(g) {
  const all = g.organisers || [];
  const line = (list, one, many) => list.length ? `<span class="org-i">${list.length > 1 ? many : one}: ${list.map(o => esc(o.name)).join(', ')}</span>` : '';
  return all.length ? `<div class="organisers mute small">${line(all.filter(o => o.owner), 'Organiser', 'Organisers')}${line(all.filter(o => !o.owner), 'Co-organiser', 'Co-organisers')}</div>` : '';
}
const dur = t => { const m = Math.max(0, Math.round((new Date(t) - Date.now()) / 60000)); return m >= 60 ? `${Math.floor(m / 60)}h ${m % 60}m` : `${m}m`; };
const hm = sec => { const m = Math.round((sec || 0) / 60); return `${Math.floor(m / 60)}:${pad2(m % 60)}`; };
// Rights over a session come from its organisers (the super admin runs the platform).
const isOrganiser = g => !!me && (g.organisers || []).some(o => o.user_id === me.id);
const isOrganiserOf = p => !!me && hasIds(p) && (me.role === 'super_admin' || isOrganiser(p.session));
// The organiser adds co-organisers; once the organiser has stepped down, any co-organiser may.
function organisersSection(p) {
  const g = p.session, all = g.organisers || [], isSuper = me.role === 'super_admin', mine = isOrganiser(g);
  const creator = mine && g.created_by === me.id;
  const canAdd = isSuper || creator || (mine && !all.some(o => o.owner));
  const rows = all.map(o => {
    const self = o.user_id === me.id, key = 'orgrm:' + o.user_id;
    const may = all.length > 1 && (isSuper || self || creator);
    return `<div class="arow"><span class="grow">${esc(o.name)}${self ? ' <span class="you">You</span>' : ''}<span class="mute small arole">${o.owner ? 'Organiser' : 'Co-organiser'}</span></span>${may ? `<button type="button" class="ghost ${armed === key ? 'danger' : ''}" data-act="orgrm" data-g="${g.id}" data-m="${o.user_id}" aria-label="${self ? 'Step down' : 'Remove ' + esc(o.name)}">${armed === key ? 'Tap to confirm' : self ? 'Step down' : 'Remove'}</button>` : ''}</div>`;
  }).join('');
  const others = p.players.filter(x => x.user_id && !all.some(o => o.user_id === x.user_id));
  const add = canAdd && others.length ? `<select data-org="${g.id}" aria-label="Add a co-organiser"><option value="">Add a co-organiser…</option>${others.map(x => `<option value="${x.user_id}">${esc(x.name)}</option>`).join('')}</select>` : '';
  const why = all.length < 2 && mine ? '<p class="hint small">To step down, first add a co-organiser.</p>' : '';
  return section('Organisers', {count: all.length, body: `<div class="sec-body">${rows}${add}${why}</div>`});
}
const reachedEnd = (a, b) => Math.max(a, b) >= 30 || (Math.max(a, b) >= 21 && Math.abs(a - b) >= 2);
const canComplete = m => reachedEnd(m.score_a, m.score_b);
const sameRecord = (a, b) => a.played === b.played && a.won === b.won && (a.drawn || 0) === (b.drawn || 0) && a.diff === b.diff;
const ranks = rows => rows.reduce((out, r, i) => out.concat(i && sameRecord(r, rows[i - 1]) ? out[i - 1] : i + 1), []);
const isMe = x => !!me && (x.user_id ? x.user_id === me.id : x.name === me.display_name);

// ---------- data ----------
const invalidate = () => { mineAt = statsAt = 0; };
const stale = at => !at || Date.now() - at > FRESH_MS;
// Fetch what the current screen shows. changed: something was written, so cached lists are out of date.
// A login that ended (expired, passcode reset, user removed) goes to the login screen, not "offline".
function signedOut() {
  leaveSession(); setToken(null); me = null; tab = 'account'; loginErr = ERRORS.unauthenticated;
  att = {}; mineList = []; sigMine = ''; myStats = null; statsRange = {from: '', to: ''}; rangeStats = null; matchPages = {}; Object.keys(matchFilters).forEach(k => { matchFilters[k] = null; }); matchOptions = {partners: [], venues: []}; mineMore = false; mineWanted = PAGE; invalidate(); render();
}
async function refresh(options) {
  try { return await fetchScreen(options); }
  catch (e) { if (e.code !== 'unauthenticated') throw e; signedOut(); return true; }
}
async function fetchScreen({changed = false, force = false, att: withAtt = true} = {}) {
  let dirty = false;
  if (changed) invalidate();
  if (changed || force || tab === 'live' || openId || !sigLive) {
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
  if (openId && !live.some(p => p.session.id === openId)) {
    try {
      const one = await rpc('get_session', {p_session_id: openId, p_token: token()}, {auth: false});
      if (JSON.stringify(one) !== JSON.stringify(solo)) { solo = one; dirty = true; }
      mineList = mineList.map(x => x.session.id === one.session.id ? one : x); sigMine = JSON.stringify(mineList);
    } catch (e) {
      if (e.code !== 'not_found') throw e;
      leaveSession(); invalidate(); dirty = true; toast('That session is no longer available.');
    }
  } else solo = null;
  if (me && tab === 'mine' && !openId && (force || stale(mineAt) || mineList.some(p => p.session.is_live))) {
    const m = await rpc('my_sessions', {p_limit: mineWanted + 1, p_offset: 0});
    mineMore = m.length > mineWanted; mineAt = Date.now();
    const list = m.slice(0, mineWanted), nm = JSON.stringify(list);
    if (nm !== sigMine) { sigMine = nm; mineList = list; dirty = true; }
  }
  if (me && tab === 'stats' && (force || stale(statsAt))) {
    let t = null; try { t = await rpc('my_stats'); statsAt = Date.now(); } catch (e) { if (e.code === 'unauthenticated') throw e; }
    if (force || JSON.stringify(t) !== JSON.stringify(myStats)) { myStats = t; matchPages = {}; dirty = true; }
    if (statsRange.from && await loadRange()) dirty = true;
  }
  if (me && withAtt) {
    const open = openId && sessionById(openId);
    if (open && isOrganiserOf(open)) await loadAtt(openId);
    Object.keys(att).forEach(k => { if (k !== openId) delete att[k]; });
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
  live = swap(live); if (solo && solo.session.id === id) solo = p; mineList = swap(mineList); sigLive = JSON.stringify(live); sigMine = JSON.stringify(mineList);
  statsAt = 0;
  if (id === openId && isOrganiserOf(p)) await loadAtt(id);
  lastOk = new Date();
}
async function loadAtt(id) {
  try { att[id] = await rpc('get_attendance', {p_session_id: id}); }
  catch (e) { delete att[id]; if (e.code === 'unauthenticated') me = null; }
}
async function loadPlayers() {
  try { players = await rpc('list_players'); } catch (e) { players = []; }
}
