// ---------- one session on its own screen ----------
let openId = null, solo = null, listY = 0, toastTimer = null;
const ICON_BACK = '<svg viewBox="0 0 24 24" width="22" height="22" fill="currentColor" aria-hidden="true"><path d="M20 11H7.8l5.6-5.6L12 4l-8 8 8 8 1.4-1.4L7.8 13H20z"/></svg>';
const inSession = () => !!openId && (tab === 'live' || tab === 'mine');
const sessionUrl = id => '#s=' + id;
const listUrl = () => location.pathname + location.search;

function toast(msg) {
  let el = $('toast');
  if (!el) { el = document.createElement('div'); el.id = 'toast'; el.setAttribute('role', 'status'); document.body.appendChild(el); }
  el.textContent = msg; el.hidden = false;
  clearTimeout(toastTimer); toastTimer = setTimeout(() => { el.hidden = true; }, 4000);
}
// Why the "+" can't add a match here; '' when it can.
function addBlock(p) {
  const g = p.session, full = hasIds(p), isSuper = !!me && me.role === 'super_admin';
  if (g.is_upcoming) return `Matches can be added once the session starts (in ${startsIn(g.starts_at)}).`;
  if (!me || !can(me, 'add_matches')) return 'You don\'t have permission to add matches.';
  if (!full || !(isSuper || isOrganiser(g) || p.players.some(x => x.user_id === me.id))) return 'Only players and organisers of this session can add matches.';
  if (!(g.is_live || isSuper)) return 'This session has ended, so matches can no longer be added.';
  return '';
}
function resetSessionUi(id) {
  if (vs && vs.gid === id) voiceReset();
  if (ui[id]) Object.assign(ui[id], {mode: null, editMatch: null, manage: false, rn: false, rerr: '', attEdit: null, playo: null, perr: '', mfilter: null, fo: false, err: '', saved: null});
}
// Forget the open session without moving through the browser history.
function leaveSession() {
  if (!openId) return;
  resetSessionUi(openId); openId = null; solo = null;
  history.replaceState(null, '', listUrl());
}
async function openSessionAtt(id) {
  const p = sessionById(id);
  if (p && isOrganiserOf(p) && !att[id]) { await loadAtt(id); if (openId === id && canRerender()) render(); }
}
async function openSession(id) {
  listY = window.scrollY || 0;
  openId = id; armed = '';
  history.pushState({s: id, tab, pushed: true}, '', sessionUrl(id));
  render(); window.scrollTo(0, 0);
  await openSessionAtt(id);
}
function backToList() {
  if (history.state && history.state.pushed) { history.back(); return; }
  leaveSession(); showList();
}
async function showList() {
  render(); window.scrollTo(0, listY);
  try { if (await refresh() && canRerender()) { render(); window.scrollTo(0, listY); } } catch (x) {}
}
window.addEventListener('popstate', async e => {
  const st = e.state;
  // Back closes an open match form first.
  if (openId && ui[openId] && ui[openId].mode === 'match' && !(st && st.s === openId)) {
    if (vs && vs.gid === openId) voiceReset();
    Object.assign(ui[openId], {mode: null, editMatch: null, err: '', vnote: null, vuse: ''});
    history.pushState({s: openId, tab, pushed: true}, '', sessionUrl(openId));
    render(); return;
  }
  if (st && st.s) {
    openId = st.s; tab = st.tab || 'live'; render(); window.scrollTo(0, 0);
    try { await refresh(); } catch (x) {}
    render(); return;
  }
  if (!openId) return;
  resetSessionUi(openId); openId = null; solo = null;
  await showList();
});
