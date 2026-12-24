// ---------- building blocks ----------
function section(title, {count = '', extra = '', body = '', cls = ''} = {}) {
  return `<div class="section ${cls}"><div class="sec-head"><h2>${title}${count !== '' ? `<span class="count">${count}</span>` : ''}</h2><div class="extra">${extra}</div></div>${body}</div>`;
}
const footer = (cancel, primary) => `<div class="form-actions">${cancel || ''}${primary}</div>`;

// ---------- player picker (search by name or username) ----------
function poolFor(id) {
  const base = [...players];
  if (id !== '__new') {
    const p = sessionById(id);
    if (p) p.players.forEach(x => { if (x.user_id && !base.some(b => b.id === x.user_id)) base.push({id: x.user_id, display_name: x.name, username: ''}); });
  }
  return base;
}
function lockedIds(id) {
  const out = new Set();
  const p = id === '__new' ? null : sessionById(id);
  if (p) p.matches.forEach(m => [...m.team_a, ...m.team_b].forEach(x => { if (x.user_id) out.add(x.user_id); }));
  return out;
}
function searchMatches(id) {
  const s = G(id), q = s.q.trim().toLowerCase();
  if (!q) return [];
  return poolFor(id).filter(x => x.display_name.toLowerCase().includes(q) || (x.username || '').toLowerCase().includes(q))
    .map(x => ({...x, added: !!s.pick[x.id]})).sort((a, b) => a.added - b.added).slice(0, 8);
}
const searchResults = id => searchMatches(id).filter(x => !x.added);
function resultsHtml(id) {
  const s = G(id);
  if (!s.q.trim()) return '<div class="pad mute small">Type a name or username to find players.</div>';
  const r = searchMatches(id);
  return r.length ? r.map(x => x.added
      ? `<div class="res added" aria-disabled="true" title="Already added to this session"><span class="rn">${esc(x.display_name)}</span><span class="ru">@${esc(x.username)}</span><span class="rc">✓ Already added</span></div>`
      : `<button class="res" type="button" data-act="padd" data-g="${id}" data-u="${x.id}"><span class="rn">${esc(x.display_name)}</span><span class="ru">@${esc(x.username)}</span></button>`).join('')
    : `<div class="pad mute small">No players found.</div>${can(me, 'add_users') ? `<button class="res add-new" type="button" data-act="nuopen" data-g="${id}"><span class="rn">Add “${esc(s.q.trim())}” as a new user</span><span class="ru">+</span></button>` : ''}`;
}
function newUserForm(id, s) {
  const n = s.nu;
  const body = `<div class="stack">
    <div><label class="lbl">Display name</label><input type="text" maxlength="40" data-in="nu_name" data-g="${id}" value="${esc(n.name)}" autocomplete="off"></div>
    <div><label class="lbl">Username</label><input type="text" maxlength="24" data-in="nu_username" data-g="${id}" value="${esc(n.username)}" autocomplete="off" autocapitalize="none" placeholder="3–24 letters, numbers, . _ -"></div>
    <div class="grid2"><div><label class="lbl">Passcode</label><input type="text" inputmode="numeric" pattern="[0-9]*" maxlength="6" data-in="nu_pass" data-g="${id}" value="${esc(n.pass)}" autocomplete="off" placeholder="6 digits"></div>
    <div><label class="lbl">Role</label><select data-in="nu_role" data-g="${id}">${roleNames.map(r => `<option value="${esc(r)}" ${n.role === r ? 'selected' : ''}>${esc(r.replace('_', ' '))}</option>`).join('')}</select></div></div>
    <p class="hint" style="margin:0">${esc(PASSCODE_HINT_FOR_OTHERS)}</p>
    <p class="err" style="margin:0">${esc(n.err)}</p>
    ${footer(`<button class="sec" type="button" data-act="nucancel" data-g="${id}">Cancel</button>`, `<button class="pri" type="button" data-act="nusave" data-g="${id}">Add &amp; select</button>`)}</div>`;
  return `<div class="newuser">${section('New user', {body: `<div class="sec-body">${body}</div>`})}</div>`;
}
function pickerHtml(id) {
  const s = G(id), pool = poolFor(id), locked = lockedIds(id);
  const ids = Object.keys(s.pick).filter(k => s.pick[k]);
  const chips = ids.map(uid => {
    const u = pool.find(x => x.id === uid) || {display_name: '?', username: ''};
    return `<div class="pcard" title="${esc(u.display_name)}${u.username ? ' (@' + esc(u.username) + ')' : ''}"><span class="pt"><span class="rn">${esc(u.display_name)}</span>${u.username ? `<span class="ru">@${esc(u.username)}</span>` : ''}</span>${locked.has(uid) ? '<span class="lock" title="Already has matches">🔒</span>' : `<button class="x" type="button" data-act="prem" data-g="${id}" data-u="${uid}" aria-label="Remove ${esc(u.display_name)}">×</button>`}</div>`;
  }).join('');
  return `<label class="lbl">Search players <span class="mute">· ${ids.length} selected (min 2)</span></label>
    <input type="text" data-in="q" data-g="${id}" placeholder="Name or username" autocomplete="off" autocapitalize="none" value="${esc(s.q)}">
    <div class="results" data-res="${id}">${resultsHtml(id)}</div>
    ${s.nu ? newUserForm(id, s) : ''}
    <div class="pgrid sel">${chips || '<span class="mute small" style="grid-column:1/-1">No players selected yet.</span>'}</div>`;
}

// ---------- match filters (player / pair) ----------
function matchFilter(m, f) {
  if (!f) return true;
  if (f.k === 'p') return [...m.team_a, ...m.team_b].some(x => pkey(x) === f.key);
  return [m.team_a, m.team_b].some(t => t.length === 2 && t.map(pkey).sort().join('|') === f.key);
}
function filterOptions(p) {
  const pl = new Map(), pr = new Map();
  p.players.forEach(x => pl.set(pkey(x), {key: pkey(x), label: x.name, n: 0, me: isMe(x)}));
  p.matches.forEach(m => {
    [...m.team_a, ...m.team_b].forEach(x => {
      const e = pl.get(pkey(x)) || {key: pkey(x), label: x.name, n: 0, me: isMe(x)};
      e.n++; pl.set(pkey(x), e);
    });
    [m.team_a, m.team_b].forEach(t => {
      if (t.length !== 2) return;
      const k = t.map(pkey).sort().join('|');
      const e = pr.get(k) || {key: k, label: t.map(x => x.name).sort().join(' & '), n: 0, me: t.some(isMe)};
      e.n++; pr.set(k, e);
    });
  });
  const sort = (a, b) => (b.me - a.me) || (b.n - a.n) || a.label.localeCompare(b.label);
  return {players: [...pl.values()].sort(sort), pairs: [...pr.values()].sort(sort)};
}
function filterListHtml(id) {
  const p = sessionById(id), s = G(id), o = filterOptions(p), q = s.fq.trim().toLowerCase();
  const list = (s.fp === 'p' ? o.players : o.pairs).filter(e => !q || e.label.toLowerCase().includes(q));
  if (!list.length) return `<div class="pad mute small">${s.fp === 'p' ? 'No players found.' : 'No pairs yet. A pair appears once two players have been on the same team.'}</div>`;
  return list.map(e => `<button class="res ${s.f && s.f.k === s.fp && s.f.key === e.key ? 'cur' : ''}" type="button" data-act="fsel" data-g="${id}" data-key="${esc(e.key)}" data-label="${esc(e.label)}">
    <span><span class="rn">${esc(e.label)}</span>${e.me ? ' <span class="you">You</span>' : ''}</span><span class="rc">${e.n} match${e.n === 1 ? '' : 'es'}</span></button>`).join('');
}
function filterDrawer(p, s) {
  const id = p.session.id;
  return `<div class="drawer"><div class="seg"><button type="button" class="${s.fp === 'p' ? 'on' : ''}" data-act="fpane" data-g="${id}" data-pane="p">Player</button><button type="button" class="${s.fp === 'pair' ? 'on' : ''}" data-act="fpane" data-g="${id}" data-pane="pair">Pair</button></div>
    <input type="text" style="margin-top:8px" data-in="fq" data-g="${id}" placeholder="${s.fp === 'p' ? 'Search players' : 'Search pairs'}" autocomplete="off" value="${esc(s.fq)}">
    <div class="results scroll tiny" data-fres="${id}">${filterListHtml(id)}</div></div>`;
}
