// ---------- import a session from a Playo game ----------
const PLAYO_URL = SUPABASE_URL + '/functions/v1/playo-import';
const PLAYO_CONTACT = 'sr.shreyu2001-at-gmail-dot-com';

async function playoFetch(body) {
  let json = null;
  try {
    const res = await fetch(PLAYO_URL, {method: 'POST', headers: {'content-type': 'application/json', apikey: SUPABASE_KEY}, body: JSON.stringify({token: token(), ...body})});
    json = await res.json();
  } catch (e) { throw new AppError('unknown'); }
  if (json && json.ok) return json.game;
  if (json && json.code === 'unauthenticated') { setToken(null); signedOut(); }
  const err = new AppError('unknown'); if (json && json.message) err.message = json.message;
  throw err;
}
// Who each person in the game is: what we already know, then what was chosen here.
const playoLinks = st => Object.fromEntries(st.game.players.map(x => [x.id, x.user_id || st.links[x.id]]).filter(([, u]) => u));

function playoPeople(st, gid) {
  const links = playoLinks(st), taken = new Set(Object.values(links));
  return st.game.players.map(x => {
    const known = x.user_id && players.find(u => u.id === x.user_id);
    const options = players.filter(u => u.id === links[x.id] || !taken.has(u.id)).map(u => `<option value="${esc(u.id)}" ${u.id === links[x.id] ? 'selected' : ''}>${esc(u.display_name)} (@${esc(u.username)})</option>`).join('');
    const who = x.user_id ? `<span class="mute small">✓ ${esc(known ? known.display_name : 'already linked')}${x.unconfirmed ? ' (not confirmed yet)' : ''}</span>`
      : `<div class="row pwho"><select data-pl="${esc(x.id)}" data-g="${gid}" aria-label="User for ${esc(x.name)}"><option value="">Choose a user…</option>${options}</select>${can(me, 'add_users') && !links[x.id] ? `<button type="button" class="ghost act" data-act="pnew" data-g="${gid}" data-u="${esc(x.id)}">New account</button>` : ''}</div>`;
    // one Playo profile per user: say so before anything is saved
    const said = !x.user_id && (x.rejected_by || []).includes(links[x.id]);
    const clash = said ? `<p class="err small" role="alert">They said this isn't their Playo profile, so this link won't be saved. Contact ${PLAYO_CONTACT} if that's wrong.</p>` : x.blocked || (!x.user_id && links[x.id] && (st.game.linked_users || []).includes(links[x.id]))
      ? `<p class="err small" role="alert">${x.blocked ? 'This Playo profile belongs to a deactivated account.' : 'That user is already linked to another Playo profile, so this link won\'t be saved.'} To change it, contact ${PLAYO_CONTACT}.</p>` : '';
    const invite = st.invites[x.id] ? `<textarea class="pinvite" readonly rows="6">${esc(st.invites[x.id])}</textarea><button type="button" class="sec sm" data-act="pcopy" data-g="${gid}" data-u="${esc(x.id)}">Copy invite</button>` : '';
    return `<div class="prow"><b>${esc(x.name)}${x.guests ? ` <span class="mute small">+${x.guests} guest${x.guests > 1 ? 's' : ''}</span>` : ''}</b>${who}${clash}${invite}</div>`;
  }).join('') + (st.game.players.some(x => x.user_id) ? `<p class="mute small">✓ is a saved link. Its owner can remove it on their Account page. For anything else, contact ${PLAYO_CONTACT}.</p>` : '');
}

function playoImportHtml(s) {
  const st = s.playo;
  const body = `<div class="sec-body"><div class="row"><input type="text" inputmode="url" autocapitalize="none" placeholder="Paste a Playo game link" data-in="purl" data-g="__new" value="${esc(s.purl || '')}" autocomplete="off" aria-label="Playo game link">
      <button type="button" class="sec sm" data-act="pimport" ${s.pbusy ? 'disabled' : ''}>${s.pbusy ? 'Reading…' : 'Import'}</button></div>
    <p class="err form-err" role="alert">${esc(s.perr || '')}</p>
    ${st && st.game.existing ? `<p>This game is already a session.</p><button type="button" class="pri sm" data-act="popen" data-u="${esc(st.game.existing)}">Open it</button>`
      : st ? `<p class="hint">Check the details below, then ${s.sched ? 'schedule' : 'start'} the session.</p>${playoPeople(st, '__new')}` : ''}</div>`;
  return section('Import from Playo', {body});
}

async function playoImport() {
  const n = G('__new');
  n.perr = '';
  if (!(n.purl || '').trim()) { n.perr = 'Paste a Playo game link first.'; render(); return; }
  n.pbusy = true; n.playo = null; render();
  try {
    await loadPlayers();
    const game = await playoFetch({url: n.purl});
    n.playo = {game, links: {}, invites: {}};
    if (!game.existing) {
      const start = new Date(game.starts_at), later = start - Date.now() > 5 * 60000;
      // a game already under way starts now and keeps its end time
      Object.assign(n, {venue: game.our_venue || game.venue.name, vtouched: true, court: game.our_court || (game.court ? game.court.name : ''),
        sched: later, past: false, start: later ? localInput(start) : '', dur: 'custom', end: localInput(new Date(game.ends_at)), endTouched: true, err: '', dups: null,
        pick: Object.fromEntries(game.players.filter(x => x.user_id).map(x => [x.user_id, true]))});
    }
  } catch (e) { n.perr = e.message; }
  n.pbusy = false; render();
}

// The imported court's type, shown while that court is still the one entered.
function courtTypeHint(s) {
  const st = s.playo, court = st && !st.game.existing && st.game.court;
  if (!court || !court.type) return '';
  const name = st.game.our_court || court.name;
  return `<p class="hint ctype" data-ctype="${esc(name)}" ${s.court.trim().toLowerCase() === name.toLowerCase() ? '' : 'hidden'}>Playo lists it as a <b>${esc(court.type)}</b> court.</p>`;
}

// What save_playo needs, taken from the imported game.
const playoSaved = st => ({
  p_game: {id: st.game.id, venue: {id: st.game.venue.id, location: st.game.venue.location}, court: st.game.court ? {id: st.game.court.id, type: st.game.court.type} : null},
  p_links: Object.entries(playoLinks(st)).map(([playo, user_id]) => ({playo, user_id}))
});

async function playoNewAccount(st, pid) {
  const x = st.game.players.find(p => p.id === pid);
  const base = x.name.toLowerCase().trim().replace(/\s+/g, '.').replace(/[^a-z0-9_.-]/g, '').slice(0, 20);
  let username = base.length >= 3 ? base : 'player', pass;
  while (players.some(u => u.username.toLowerCase() === username)) username = (base.length >= 3 ? base : 'player') + Math.floor(Math.random() * 100);
  do { pass = String(crypto.getRandomValues(new Uint32Array(1))[0] % 1000000).padStart(6, '0'); } while (new Set(pass).size < 3);
  const u = await rpc('create_user', {p_username: username, p_display_name: x.name.slice(0, 40), p_passcode: pass, p_role: 'player'});
  players.push({id: u.id, display_name: u.display_name, username: u.username});
  st.links[pid] = u.id;
  st.invites[pid] = `You've been added to Badminton Tracker.\nOpen ${location.href.replace(/[#?].*$/, '').replace(/index\.html$/, '')}\nUsername: ${u.username}\nTemporary passcode: ${pass}\nYou'll be asked to choose your own when you first log in.`;
}

// ---------- refresh an imported session ----------
function playoChanges(st) {
  const current = new Set(st.game.current || []), links = playoLinks(st);
  const added = Object.values(links).filter(u => !current.has(u));
  const removed = (st.game.left || []).filter(x => !x.played).map(x => x.user_id);
  const ids = [...current].filter(u => !removed.includes(u)).concat(added);
  return {added, removed, ids};
}
function playoPanel(p, s) {
  const st = s.playo, id = p.session.id;
  if (!st) return section('Refresh from Playo', {body: `<div class="sec-body"><p class="${s.perr ? 'err' : 'mute'}">${esc(s.perr || 'Reading the game…')}</p></div>`});
  const {added, removed} = playoChanges(st);
  const stay = (st.game.left || []).filter(x => x.played), gone = (st.game.left || []).filter(x => !x.played);
  return section('Refresh from Playo', {body: `<div class="sec-body">${playoPeople(st, id)}
    ${gone.length ? `<p><b>Left on Playo, will be removed:</b> ${gone.map(x => esc(x.name)).join(', ')}</p>` : ''}
    ${stay.length ? `<p class="mute small">Left on Playo but kept, as they have matches: ${stay.map(x => esc(x.name)).join(', ')}</p>` : ''}
    <p class="hint">${added.length || removed.length ? `${added.length} to add, ${removed.length} to remove.` : 'The players already match.'}</p>
    <p class="err form-err" role="alert">${esc(s.perr || '')}</p>
    ${footer(`<button type="button" class="sec" data-act="cancel" data-g="${id}">Cancel</button>`, `<button type="button" class="pri" data-act="papply" data-g="${id}">Apply</button>`)}</div>`});
}
async function playoRefresh(id) {
  const s = G(id);
  Object.assign(s, {mode: 'playo', playo: null, perr: ''}); render();
  try {
    await loadPlayers();
    const game = await playoFetch({session_id: id});
    s.playo = {game, links: {}, invites: {}};
  } catch (e) { s.perr = e.message; }
  render();
}
async function playoApply(id) {
  const s = G(id), st = s.playo, {added, removed, ids} = playoChanges(st);
  if (ids.length < 2) { s.perr = 'A session needs at least two players.'; render(); return; }
  busy = true; s.perr = '';
  try {
    if (added.length || removed.length) await applySession(await rpc('set_session_players', {p_session_id: id, p_player_ids: ids, p_expected_version: ver(id)}));
    await rpc('save_playo', {p_session_id: id, ...playoSaved(st)});
    s.mode = null; s.playo = null; await refresh({changed: true});
    toast(`Updated from Playo: ${added.length} added, ${removed.length} removed.`);
  } catch (e) { s.perr = e.message; try { await refresh({changed: true}); } catch (x) {} }
  busy = false; render();
}

// ---------- a session that may be the same one ----------
function dupHtml(s) {
  if (!s.dups) return '';
  return `<div class="dups" role="alert"><p><b>A session like this already exists.</b></p>${s.dups.map(d => `<div class="row"><span class="grow">${esc(d.venue)}${d.court ? ' · ' + esc(d.court) : ''}<br><span class="mute small">${esc(fmt(d.starts_at))} – ${esc(fmtT(d.ends_at))}${d.created_by_name ? ' · by ' + esc(d.created_by_name) : ''}</span></span>${d.can_open ? `<button type="button" class="sec sm" data-act="popen" data-u="${d.id}">Open it</button>` : ''}</div>`).join('')}
    <p class="mute small">Press the button below again to create it anyway.</p></div>`;
}

$('view').addEventListener('change', e => {
  const pid = e.target.dataset && e.target.dataset.pl;
  if (!pid) return;
  const gid = e.target.dataset.g, s = G(gid), st = s.playo, before = st.links[pid];
  if (e.target.value) st.links[pid] = e.target.value; else delete st.links[pid];
  if (gid === '__new') { if (before) delete s.pick[before]; if (e.target.value) s.pick[e.target.value] = true; }
  render();
});

// ---------- my own link: confirm it or remove it ----------
const playoProfile = id => `<a href="https://playo.co/profile/${encodeURIComponent(id)}" target="_blank" rel="noopener noreferrer">View that profile</a>`;
function playoAsk() {
  if (!me || !me.playo || me.playo.confirmed) return '';
  return `<div class="pask" role="region" aria-label="Confirm your Playo profile"><p><b>Is this your Playo profile?</b><br><span class="mute small">Someone linked it to your account, so imports pick you. ${playoProfile(me.playo.id)}</span></p>
    <div class="row"><button type="button" class="pri sm" data-act="pyes">Yes, it's me</button><button type="button" class="sec sm" data-act="pno">Not me</button></div></div>`;
}
function playoRow() {
  if (!me || !me.playo || !me.playo.confirmed) return '';
  return `<div class="menu-row"><span class="mt"><b>Playo profile linked</b><span class="mute small">${playoProfile(me.playo.id)}</span></span><button type="button" class="ghost ${armed === 'punlink:' ? 'danger' : ''}" data-act="punlink">${armed === 'punlink:' ? 'Tap to confirm' : 'Unlink'}</button></div>`;
}
