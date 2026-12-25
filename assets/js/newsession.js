// ---------- new session: venue, recent players, duration ----------
const DURATIONS = [[60, '1h'], [90, '1.5h'], [120, '2h']];
let recent = {last: [], recent: [], venues: [], last_venue: null, courts: {}, court_types: []};
const newStart = s => (s.sched || s.past) && s.start && !isNaN(new Date(s.start)) ? new Date(s.start) : new Date();
async function loadRecent() {
  try { recent = await rpc('recent_players') || recent; } catch (e) { recent = {last: [], recent: [], venues: [], last_venue: null, courts: {}}; }
}
function resetNew() {
  Object.assign(G('__new'), {title: '', venue: '', vnew: '', courts: null, lockV: false, vtouched: false, dur: 120, pick: {}, q: '', nu: null, err: '', sched: false, past: false, start: '', end: '', endTouched: false, playo: null, purl: '', perr: '', dups: null, dupKey: ''});
}
// New session has its own history entry, so the phone's Back button leaves it like Cancel does.
const enterNew = () => history.pushState({n: true, from: G('__new').from, pushed: true}, '', '#new');
function leaveNew() { if (history.state && history.state.n) history.replaceState(null, '', listUrl()); }
async function closeNew(from) {
  resetNew(); tab = from || 'live'; render(); window.scrollTo(0, 0);
  try { await refresh(); } catch (x) {}
  render();
}
window.addEventListener('popstate', async e => {
  if (e.state && e.state.n && me) {
    tab = 'new'; G('__new').from = e.state.from; render();
    await Promise.all([loadPlayers(), loadRecent()]); render();
  } else if (tab === 'new') await closeNew(G('__new').from);
});
const picked = s => Object.keys(s.pick).filter(k => s.pick[k]);
function recentHtml(s) {
  if (!recent.recent.length) return '';
  const same = recent.last.length >= 2 ? `<button type="button" class="sec sm" data-act="same">Same as last time</button>` : '';
  return `<div class="field">${same}<p class="mute small rlabel">${recent.recent.length === 12 ? 'Your 12 most recent players' : 'Your recent players'}. Search below for anyone else.</p><div class="rchips">${recent.recent.map(u => `<button type="button" class="rchip ${s.pick[u.id] ? 'on' : ''}" aria-pressed="${!!s.pick[u.id]}" data-act="rpick" data-u="${u.id}">${esc(u.display_name)}</button>`).join('')}</div></div>`;
}
function durationHtml(s, base) {
  const custom = s.dur === 'custom';
  return `<div class="field"><label class="lbl">Duration</label><div class="seg" role="group" aria-label="Duration">${DURATIONS.map(([n, label]) => `<button type="button" class="${s.dur === n ? 'on' : ''}" data-act="dur" data-n="${n}">${label}</button>`).join('')}<button type="button" class="${custom ? 'on' : ''}" data-act="dur" data-n="custom">Custom</button></div>
    <div ${custom ? '' : 'hidden'}><label class="lbl" style="margin-top:12px">Ends at</label><input type="datetime-local" data-in="end" data-g="__new" min="${localInput(new Date(base.getTime() + 15 * 60000))}" max="${localInput(new Date(base.getTime() + 210 * 60000))}" value="${esc(s.end)}"></div>
    ${custom ? '' : `<p class="hint" style="margin:6px 0 0">Ends at ${fmtT(new Date(base.getTime() + s.dur * 60000).toISOString())}.</p>`}</div>`;
}
const venueField = (value, g, locked) => locked ? `<div class="field"><label class="lbl">Venue</label><input type="text" data-in="venue" data-g="${g}" value="${esc(value)}" readonly><p class="hint locked">From Playo</p></div>` : `<div class="field vsearch"><label class="lbl">Venue</label><input type="text" maxlength="40" placeholder="Search or add a venue" data-in="venue" data-g="${g}" autocomplete="off" spellcheck="false" autocapitalize="words" value="${esc(value)}"><div class="vsug" data-vsug></div></div>`;

const courtsAt = venue => { const k = Object.keys(recent.courts || {}).find(n => n.toLowerCase() === venue.trim().toLowerCase()); return k ? recent.courts[k] : []; };
const courtTypes = () => recent.court_types && recent.court_types.length ? recent.court_types : ['Wooden', 'Synthetic'];
const courtLabel = c => c.type ? `${c.name} (${c.type})` : c.name;
const courtOptions = venue => courtsAt(venue).map(c => `<option value="${esc(courtLabel(c))}">`).join('');
// A picked suggestion reads "Court 1 (Wooden)": split it into the name and the type.
function splitCourt(text) {
  const m = /^(.*\S)\s*\(([^()]+)\)$/.exec(text), type = m && courtTypes().find(t => t.toLowerCase() === m[2].trim().toLowerCase());
  return type ? {name: m[1], type} : null;
}
function paintCourtType(group, type) { group.querySelectorAll('button').forEach(b => { b.classList.toggle('on', b.dataset.v === type); b.setAttribute('aria-pressed', b.dataset.v === type); }); }
const courtsOf = s => s.courts && s.courts.length ? s.courts : (s.courts = [{name: '', type: ''}]);
// What is sent: only courts with a name.
const courtList = s => courtsOf(s).filter(c => c.name.trim()).map(c => ({name: c.name.trim(), type: c.type || null}));
const MAX_COURTS = 20;
function courtsField(s, g) {
  const list = courtsOf(s);
  const one = (c, i) => `<div class="field court"><label class="lbl">${i ? `Court ${i + 1} of ${list.length}` : 'Court <span class="mute">(optional)</span>'}</label>
    <div class="row"><input type="text" maxlength="30" placeholder="e.g. Court 1" data-in="court" data-g="${g}" data-i="${i}" list="court-list" autocomplete="off" aria-label="Court ${i + 1}" value="${esc(c.name)}" ${c.locked ? 'readonly' : ''}>${i && !c.locked ? `<button type="button" class="ghost" data-act="xrm" data-g="${g}" data-i="${i}" aria-label="Remove court ${i + 1}">✕</button>` : ''}</div>
    <div class="seg ctypes" role="group" aria-label="Court type">${courtTypes().map(t => `<button type="button" class="${c.type === t ? 'on' : ''}" aria-pressed="${c.type === t}" data-act="ctype" data-g="${g}" data-i="${i}" data-v="${esc(t)}" ${c.locked ? 'disabled' : ''}>${esc(t)}</button>`).join('')}</div>${c.locked ? '<p class="hint locked">Booked on Playo</p>' : ''}</div>`;
  return list.map(one).join('') + `<datalist id="court-list">${courtOptions(s.venue)}</datalist>
    ${list.length < MAX_COURTS ? `<button type="button" class="ghost act addcourt" data-act="xadd" data-g="${g}">+ Add another court</button>` : ''}`;
}

// Card heading and the line under it, with or without a title.
function sessionHeading(g) {
  const venue = g.venue || '', title = g.title || '';
  const start = new Date(g.starts_at);
  const day = start.toLocaleDateString([], {weekday: 'short', day: 'numeric', month: 'short', ...(start.getFullYear() !== new Date().getFullYear() ? {year: 'numeric'} : {})});
  const time = `${fmtT(g.starts_at)} – ${fmtT(g.ended_at || g.ends_at)}${g.ended_at ? ' (closed early)' : ''}`;
  return {
    // dates and times are shown in the viewer's own time zone
    today: start.toDateString() === new Date().toDateString(), time,
    name: title || venue || 'Badminton',
    place: title && venue && !title.toLowerCase().includes(venue.toLowerCase()) ? venue : '',
    court: (g.courts || []).map(courtLabel).join(', '),
    when: `${day} · ${time}`
  };
}
