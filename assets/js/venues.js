// ---------- venues and courts manager ----------
const ICON_PIN = '<svg viewBox="0 0 24 24" width="14" height="14" fill="currentColor" aria-hidden="true"><path d="M12 2a7 7 0 0 0-7 7c0 5.250 7 13 7 13s7-7.750 7-13a7 7 0 0 0-7-7zm0 9.500A2.500 2.500 0 1 1 12 6.500a2.500 2.500 0 0 1 0 5z"/></svg>';
let vm = {data: null, err: {}};

// Only http(s) links and coordinates are ever turned into a link.
function mapHref(location) {
  if (!location) return '';
  if (/^https?:\/\//i.test(location)) return location;
  return /^-?\d+(\.\d+)?,-?\d+(\.\d+)?$/.test(location) ? 'https://www.google.com/maps/search/?api=1&query=' + encodeURIComponent(location) : '';
}
const mapLink = location => { const h = mapHref(location); return h ? `<a class="maplink" href="${esc(h)}" target="_blank" rel="noopener noreferrer">${ICON_PIN} Map</a>` : ''; };

async function openVenues() {
  tab = 'venues'; vm = {data: null, err: {}}; render();
  try { vm.data = await rpc('list_venues'); } catch (e) { vm.err.top = e.message; }
  render();
}
const typeOptions = current => ['', ...vm.data.court_types].map(t => `<option value="${esc(t)}" ${(current || '') === t ? 'selected' : ''}>${t ? esc(t) : 'No type'}</option>`).join('');
const vErr = key => `<p class="err" role="alert">${esc(vm.err[key] || '')}</p>`;

function courtForm(venueId, court) {
  const key = court ? court.id : 'new-' + venueId;
  return `<form class="vform court" data-vform="court" data-id="${court ? court.id : ''}" data-venue="${venueId}" data-key="${key}">
    <input name="name" type="text" maxlength="30" placeholder="${court ? 'Court name' : 'New court'}" aria-label="Court name" value="${esc(court ? court.name : '')}">
    <select name="type" aria-label="Court type">${typeOptions(court && court.type)}</select>
    <button class="${court ? 'sec' : 'pri'} sm" type="submit">${court ? 'Save' : 'Add'}</button>
    ${court ? `<button class="ghost danger" type="button" data-act="courtrm" data-u="${court.id}">${armed === 'courtrm:' + court.id ? 'Tap to confirm' : 'Remove'}</button>` : ''}${vErr(key)}</form>`;
}
function venueForm(v) {
  const key = v ? v.id : 'new';
  return `<form class="vform" data-vform="venue" data-id="${v ? v.id : ''}" data-key="${key}">
    <label class="lbl">Venue name</label><input name="name" type="text" maxlength="40" value="${esc(v ? v.name : '')}">
    <label class="lbl">Location (map link or latitude, longitude)</label><input name="location" type="text" maxlength="500" placeholder="https://maps.app.goo.gl/… or 12.97, 77.59" value="${esc(v && v.location || '')}">
    <div class="row" style="justify-content:space-between;margin-top:10px">${v ? mapLink(v.location) || '<span></span>' : '<span></span>'}<button class="${v ? 'sec' : 'pri'} sm" type="submit">${v ? 'Save venue' : 'Add venue'}</button></div>${vErr(key)}</form>`;
}
function renderVenues() {
  const back = '<button class="ghost act" type="button" data-act="vback">‹ Account</button>';
  if (!vm.data) return `<div class="card">${back}<h2>Venues and courts</h2><p class="${vm.err.top ? 'err' : 'mute'}">${esc(vm.err.top || 'Loading…')}</p></div>`;
  return `<div class="card">${back}<h2>Venues and courts</h2>
    ${vm.data.venues.map(v => section(esc(v.name), {count: v.courts.length || '', body: `<div class="sec-body">${venueForm(v)}<h3 class="stat-h">Courts</h3>${v.courts.map(c => courtForm(v.id, c)).join('') || '<p class="mute small">No courts yet.</p>'}${courtForm(v.id, null)}</div>`})).join('') || '<p class="mute">No venues yet.</p>'}
    ${section('New venue', {body: `<div class="sec-body">${venueForm(null)}</div>`})}</div>`;
}
async function vRun(key, fn) {
  busy = true;
  try { vm.data = await fn(); vm.err = {}; invalidate(); }
  catch (e) { vm.err = {[key]: e.message}; if (e.code === 'unauthenticated') { me = null; tab = 'account'; loginErr = e.message; } }
  busy = false; render();
}
$('view').addEventListener('submit', async e => {
  const f = e.target.closest('[data-vform]'); if (!f) return;
  e.preventDefault();
  const d = f.dataset, val = n => f.elements[n].value;
  if (d.vform === 'venue') {
    const near = nearVenue(val('name'), vm.data.venues.filter(v => v.id !== d.id).map(v => v.name));
    if (near && vm.confirm !== val('name')) {
      vm.confirm = val('name'); vm.err = {[d.key]: `“${near}” looks like the same place. Press the button again to save anyway.`};
      f.querySelector('.err').textContent = vm.err[d.key]; return;
    }
  }
  if (d.vform === 'venue') await vRun(d.key, () => rpc('save_venue', {p_id: d.id || null, p_name: val('name'), p_location: val('location')}));
  else await vRun(d.key, () => rpc('save_court', {p_id: d.id || null, p_venue_id: d.venue, p_name: val('name'), p_type: val('type')}));
});

// ---------- venue search: find near matches while typing, so one place is not added twice ----------
const venueKey = v => (v || '').toLowerCase().replace(/[^\p{L}\p{N}]+/gu, '');
function editDistance(a, b) {
  let row = Array.from({length: b.length + 1}, (_, j) => j);
  for (let i = 1; i <= a.length; i++) {
    let diag = row[0]; row[0] = i;
    for (let j = 1; j <= b.length; j++) {
      const next = Math.min(row[j] + 1, row[j - 1] + 1, diag + (a[i - 1] === b[j - 1] ? 0 : 1));
      diag = row[j]; row[j] = next;
    }
  }
  return row[b.length];
}
const bigrams = s => new Set(Array.from({length: Math.max(0, s.length - 1)}, (_, i) => s.slice(i, i + 2)));
function overlap(a, b) {
  const x = bigrams(a), y = bigrams(b);
  return x.size && y.size ? 2 * [...x].filter(g => y.has(g)).length / (x.size + y.size) : 0;
}
// 0..1: how likely two names mean the same place.
function sameness(a, b) {
  const x = venueKey(a), y = venueKey(b);
  if (!x || !y) return 0;
  if (x === y) return 1;
  const contained = (x.includes(y) || y.includes(x)) && Math.min(x.length, y.length) / Math.max(x.length, y.length) >= 0.6 ? 0.9 : 0;
  return Math.max(contained, 1 - editDistance(x, y) / Math.max(x.length, y.length), overlap(x, y) >= 0.8 ? overlap(x, y) : 0);
}
function searchVenues(typed, names) {
  const q = venueKey(typed);
  if (!q) return names.slice(0, 6);
  const words = typed.toLowerCase().split(/\s+/).filter(Boolean).map(venueKey);
  return names.map(n => {
    const k = venueKey(n), parts = n.toLowerCase().split(/\s+/).map(venueKey);
    const prefixTypo = q.length >= 4 && editDistance(q, k.slice(0, q.length)) <= Math.floor(q.length / 4);
    const score = k === q ? 3 : k.startsWith(q) ? 2.5 : k.includes(q) ? 2 : words.every(w => parts.some(p => p.startsWith(w))) ? 1.8
      : prefixTypo ? 1.5 : Math.max(sameness(typed, n), overlap(q, k));
    return {n, score};
  }).filter(x => x.score >= 0.45).sort((a, b) => b.score - a.score || byName(a.n, b.n)).slice(0, 6).map(x => x.n);
}
// An existing venue the typed name is suspiciously close to (but not the same as).
const nearVenue = (typed, names) => venueKey(typed) && !names.some(n => venueKey(n) === venueKey(typed))
  ? names.map(n => ({n, s: sameness(typed, n)})).filter(x => x.s >= 0.75).sort((a, b) => b.s - a.s)[0]?.n || '' : '';
const exactVenue = (typed, names) => names.find(n => venueKey(n) === venueKey(typed)) || '';

function venueSuggestions(typed, g) {
  const names = recent.venues || [], found = searchVenues(typed, names), t = typed.trim();
  if (found.length === 1 && found[0] === t) return '';
  const rows = found.map(n => `<button type="button" class="vopt" data-act="vpick" data-g="${g}" data-v="${esc(n)}">${esc(n)}</button>`).join('');
  const add = t && !exactVenue(t, names) ? `<button type="button" class="vopt add" data-act="vnew" data-g="${g}" data-v="${esc(t)}">Add “${esc(t)}” as a new venue</button>` : '';
  return rows || add ? `${nearVenue(t, names) ? '<div class="vhint">Did you mean one of these?</div>' : ''}${rows}${add}` : '';
}
function showSuggestions(input) {
  const box = input.parentElement.querySelector('[data-vsug]');
  if (box) box.innerHTML = venueSuggestions(input.value, input.dataset.g);
}
// Before saving: use the existing spelling, or stop if the name is close to another and not confirmed as new.
function checkVenue(s) {
  const names = recent.venues || [], same = exactVenue(s.venue, names);
  if (same) { s.venue = same; return ''; }
  const near = nearVenue(s.venue, names);
  return near && s.vnew !== s.venue.trim() ? `“${near}” already exists. Pick it under Venue, or choose “Add as a new venue”.` : '';
}
$('view').addEventListener('focusin', e => { if (e.target.dataset && e.target.dataset.in === 'venue') showSuggestions(e.target); });
document.addEventListener('click', e => {
  if (!e.target.closest('.vsearch')) document.querySelectorAll('[data-vsug]').forEach(b => { b.innerHTML = ''; });
});
