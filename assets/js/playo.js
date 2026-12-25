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
const playoState = game => ({game, links: {}, invites: {}, drop: {}, skip: {}});

function playoPeople(st, gid) {
  const links = playoLinks(st), taken = new Set(Object.values(links));
  return st.game.players.map(x => {
    const known = x.user_id && players.find(u => u.id === x.user_id);
    const here = new Set(st.game.current || []);   // people already in the session come first
    const options = players.filter(u => u.id === links[x.id] || !taken.has(u.id)).sort((a, b) => here.has(b.id) - here.has(a.id))
      .map(u => `<option value="${esc(u.id)}" ${u.id === links[x.id] ? 'selected' : ''}>${esc(u.display_name)} (@${esc(u.username)})${here.has(u.id) ? ' · in this session' : ''}</option>`).join('');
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
    ${st && st.game.existing && !st.take ? `<p>This game is already a session.</p><button type="button" class="pri sm" data-act="popen" data-u="${esc(st.game.existing)}">Open it</button>
      ${st.game.can_take ? `<p class="hint">Hosting this game? You can link it to a session of your own instead.</p><button type="button" class="sec sm" data-act="ptake">I'm the host or co-host</button>` : ''}`
      : st ? `<p class="hint">${s.lockV ? 'The venue and courts are as booked on Playo.' : 'This venue is new here. If it is one you already have, pick it below so it is remembered.'} Check the rest, then ${s.sched ? 'schedule' : 'start'} the session.</p>${playoPeople(st, '__new')}
      ${playoGate(st, s.pick[me.id]) ? `<p class="hint warn" role="alert">${esc(playoGate(st, s.pick[me.id]))}</p>` : ''}
      <button type="button" class="ghost" data-act="pclear">Clear import</button>` : ''}</div>`;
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
    n.playo = playoState(game);
    if (!game.existing) playoFill(n);
  } catch (e) { n.perr = e.message; }
  n.pbusy = false; render();
}

// Put the imported game into the New session form.
function playoFill(n) {
  const game = n.playo.game, start = new Date(game.starts_at), later = start - Date.now() > 5 * 60000;
  // a game already under way starts now and keeps its end time
  Object.assign(n, {venue: game.our_venue || game.venue.name, vtouched: true, courts: gameCourts(game).map(c => ({...c, locked: true})), lockV: !!game.our_venue,
    sched: later, past: false, start: later ? localInput(start) : '', dur: 'custom', end: localInput(new Date(game.ends_at)), endTouched: true, err: '', dups: null,
    pick: Object.fromEntries(game.players.filter(x => x.user_id).map(x => [x.user_id, true]))});
}
// Why this person can't link the game yet; '' when they can. Only someone in the game may.
function playoGate(st, playing) {
  const who = st.game.me || {};
  if (who.super || st.game.linked) return '';
  const links = playoLinks(st), mine = st.game.players.find(x => links[x.id] === me.id);
  if (who.linked && !st.game.players.some(x => x.user_id === me.id)) return "Your Playo profile isn't in this game, so you can't import it.";
  if (!mine) return 'Choose yourself in the list above: only someone in the game can import it.';
  if (st.take && !mine.host) return 'Only the host or co-host of the game can move it from another session.';
  if (!who.linked && !playing) return 'Add yourself to the players: you are linking this as someone in the game.';
  return '';
}

// The game's courts, under our names where we know them.
const gameCourts = game => (game.courts || []).map(c => ({name: c.our_name || c.name, type: c.our_type || c.type || ''}));
// What save_playo needs, taken from the imported game.
const playoSaved = st => ({
  p_take: !!st.take,
  p_game: {id: st.game.id, venue: {id: st.game.venue.id, location: st.game.venue.location}, courts: (st.game.courts || []).map(c => ({id: c.id, name: c.our_name || c.name, type: c.our_type || c.type}))},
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

// ---------- refresh a linked session, or link one ----------
// Courts of the game that the session lacks.
function playoNewCourts(p, st) {
  const have = p.session.courts || [], same = (a, b) => a.name.toLowerCase() === b.name.toLowerCase() && (!a.type || !b.type || a.type.toLowerCase() === b.type.toLowerCase());
  return gameCourts(st.game).filter(c => !have.some(h => same(c, h)));
}
// Why this game can't be linked here; '' when it can.
function playoRefusal(p, st) {
  const g = st.game;
  if (g.existing && g.existing !== p.session.id && !g.can_take) return 'This game is already linked to another session.';
  if (g.linked) return '';
  if (g.venue_differs) return `This game is at ${g.venue.name}, but the session is at ${g.session_venue}. Change the session's venue first if it really is the same booking.`;
  if (new Date(g.ends_at) <= new Date(g.starts_at_session) || new Date(g.starts_at) >= new Date(g.ends_at_session)) return `This game is at another time (${fmt(g.starts_at)} – ${fmtT(g.ends_at)}).`;
  return '';
}
function playoChanges(st) {
  const current = new Set(st.game.current || []), inGame = new Set(Object.values(playoLinks(st)));
  const left = new Set((st.game.left || []).map(x => x.user_id));
  const added = [...inGame].filter(u => !current.has(u));
  // people not in the game: ticked only if they had joined through Playo and have now left
  const others = (st.game.members || []).filter(m => !inGame.has(m.user_id))
    .map(m => ({...m, left: left.has(m.user_id), drop: !m.played && (st.drop[m.user_id] ?? (st.game.linked && left.has(m.user_id)))}));
  const add = added.filter(u => !st.skip[u]), remove = others.filter(m => m.drop).map(m => m.user_id);
  return {added, add, others, remove, ids: [...current].filter(u => !remove.includes(u)).concat(add)};
}
function playoPanel(p, s) {
  const st = s.playo, id = p.session.id, linking = !p.session.playo, title = linking ? 'Link a Playo game' : 'Refresh from Playo';
  const cancel = `<button type="button" class="sec" data-act="cancel" data-g="${id}">Cancel</button>`;
  const ask = linking ? `<div class="row"><input type="text" inputmode="url" autocapitalize="none" placeholder="Paste a Playo game link" data-in="purl" data-g="${id}" value="${esc(s.purl || '')}" autocomplete="off" aria-label="Playo game link">
    <button type="button" class="sec sm" data-act="plinkgo" data-g="${id}" ${s.pbusy ? 'disabled' : ''}>${s.pbusy ? 'Reading…' : 'Check'}</button></div>` : '';
  const why = st ? playoRefusal(p, st) : '';
  if (!st || why) return section(title, {body: `<div class="sec-body">${ask}<p class="${why || s.perr ? 'err' : 'mute'}" role="alert">${esc(why || s.perr || (linking ? 'Nothing changes until you press Apply.' : 'Reading the game…'))}</p>
    ${why && st.game.existing ? `<button type="button" class="sec sm" data-act="popen" data-u="${esc(st.game.existing)}">Open that session</button>` : ''}${footer('', cancel)}</div>`});
  const {added, add, others, remove, ids} = playoChanges(st);
  st.take = !!st.game.existing && st.game.existing !== id;
  const gate = linking ? playoGate(st, ids.includes(me.id)) : '';
  const name = u => (players.find(x => x.id === u) || (st.game.members || []).find(m => m.user_id === u) || {}).display_name || 'New player';
  const courts = playoNewCourts(p, st);
  const moved = linking && (st.game.starts_at !== new Date(st.game.starts_at_session).toISOString() || st.game.ends_at !== new Date(st.game.ends_at_session).toISOString());
  const tick = (attr, u, on, label, off) => `<label class="check pick"><input type="checkbox" ${attr}="${esc(u)}" data-g="${id}" ${on ? 'checked' : ''} ${off ? 'disabled' : ''}> <span>${label}</span></label>`;
  return section(title, {body: `<div class="sec-body">
    ${moved ? `<p class="hint warn">Playo has ${esc(fmt(st.game.starts_at))} – ${esc(fmtT(st.game.ends_at))}. The session's times are not changed.</p>` : ''}
    ${st.take ? '<p class="hint warn">Another session has this game. As host or co-host you can move it here; that session keeps its players and matches.</p>' : ''}
    <h3 class="stat-h">On Playo</h3>${playoPeople(st, id)}
    ${added.length ? `<h3 class="stat-h">Add to the session</h3>${added.map(u => tick('data-add', u, !st.skip[u], esc(name(u)))).join('')}` : ''}
    ${others.length ? `<h3 class="stat-h">In the session, not in the game</h3><p class="hint">Ticked people are removed.</p>${others.map(m => tick('data-drop', m.user_id, m.drop, `${esc(m.display_name || m.name)} <span class="mute small">${m.played ? 'has matches, stays' : m.left ? 'left on Playo' : 'added here'}</span>`, m.played)).join('')}` : ''}
    ${courts.length ? `<p><b>Courts to add:</b> ${courts.map(c => esc(courtLabel(c))).join(', ')}</p>` : ''}
    <p class="hint">${add.length} to add, ${remove.length} to remove${linking ? '. After linking, the venue and these courts are fixed' : ''}.</p>
    <p class="err form-err" role="alert">${esc(gate || s.perr || '')}</p>
    ${footer(cancel, `<button type="button" class="pri" data-act="papply" data-g="${id}" ${gate ? 'disabled' : ''}>${linking ? 'Link game' : 'Apply'}</button>`)}</div>`});
}
// Manage row: a linked session is read at once; otherwise the link is asked for first.
async function playoRefresh(id) {
  const s = G(id);
  Object.assign(s, {mode: 'playo', playo: null, perr: '', purl: '', pbusy: false}); render();
  if (sessionById(id).session.playo) await playoRead(id);
}
async function playoRead(id) {
  const s = G(id), linked = sessionById(id).session.playo;
  if (!linked && !(s.purl || '').trim()) { s.perr = 'Paste a Playo game link first.'; render(); return; }
  s.perr = ''; s.pbusy = true; s.playo = null; render();
  try {
    await loadPlayers();
    s.playo = playoState(await playoFetch(linked ? {session_id: id} : {session_id: id, url: s.purl}));
  } catch (e) { s.perr = e.message; }
  s.pbusy = false; render();
}
async function playoApply(id) {
  const s = G(id), st = s.playo, p = sessionById(id), linking = !p.session.playo, {add, remove, ids} = playoChanges(st);
  if (playoRefusal(p, st) || (linking && playoGate(st, ids.includes(me.id)))) return;
  if (ids.length < 2) { s.perr = 'A session needs at least two players.'; render(); return; }
  busy = true; s.perr = '';
  try {
    const courts = playoNewCourts(p, st), venue = p.session.venue || st.game.our_venue || st.game.venue.name;
    if (courts.length || !p.session.venue) {
      const all = [...(p.session.courts || []).map(c => ({name: c.name, type: c.type})), ...courts.map(c => ({name: c.name, type: c.type || null}))];
      await applySession(await rpc('update_session', {p_session_id: id, p_title: p.session.title, p_expected_version: ver(id), p_venue: venue, p_courts: all}));
    }
    if (add.length || remove.length) await applySession(await rpc('set_session_players', {p_session_id: id, p_player_ids: ids, p_expected_version: ver(id)}));
    await rpc('save_playo', {p_session_id: id, ...playoSaved(st)});
    s.mode = null; s.playo = null; await refresh({changed: true});
    toast(`${linking ? 'Linked to Playo' : 'Updated from Playo'}: ${add.length} added, ${remove.length} removed.`);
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
  const tick = e.target.dataset || {};
  if (tick.add || tick.drop) {
    const st = G(tick.g).playo;
    if (tick.add) st.skip[tick.add] = !e.target.checked; else st.drop[tick.drop] = e.target.checked;
    render(); return;
  }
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
