// ---------- rendering ----------
const AVATAR = '<svg viewBox="0 0 24 24" width="20" height="20" fill="currentColor" aria-hidden="true"><path d="M12 12a5 5 0 1 0 0-10 5 5 0 0 0 0 10zm0 2c-4.4 0-8 2.2-8 5v1h16v-1c0-2.8-3.6-5-8-5z"/></svg>';
const NAV_ICONS = {
  live: '<svg viewBox="0 0 24 24" width="22" height="22" fill="currentColor" aria-hidden="true"><path d="M12 3 2 12h3v8h5v-6h4v6h5v-8h3z"/></svg>',
  mine: '<svg viewBox="0 0 24 24" width="22" height="22" fill="currentColor" aria-hidden="true"><path d="M4 5h2v2H4zm4 0h12v2H8zM4 11h2v2H4zm4 0h12v2H8zM4 17h2v2H4zm4 0h12v2H8z"/></svg>',
  new: '<svg viewBox="0 0 24 24" width="26" height="26" fill="currentColor" aria-hidden="true"><path d="M19 13h-6v6h-2v-6H5v-2h6V5h2v6h6v2z"/></svg>'
};
function renderNav() {
  const t = [['live', 'Home', NAV_ICONS.live]];
  if (me) {
    t.push(['mine', 'My sessions', NAV_ICONS.mine]);
    if (can(me, 'add_sessions')) t.push(['new', 'New session', NAV_ICONS.new]);
    t.push(['stats', 'Stats', ICON_STATS]);
  }
  // Inside a session the "+" adds a match to it.
  const open = me && inSession() ? sessionById(openId) : null;
  const blocked = open ? addBlock(open) : '';
  if (open) {
    const i = t.findIndex(x => x[0] === 'new');
    t.splice(i < 0 ? 2 : i, i < 0 ? 0 : 1, ['add', sessionEnded(open.session) && !open.session.backdated ? 'Add missed match' : 'Add match', NAV_ICONS.new]);
  }
  t.push(['account', me ? 'Account' : 'Log in', AVATAR]);
  $('nav').innerHTML = t.map(([k, label, icon]) => k === 'add' ? `<button type="button" class="nav-new nav-add ${blocked ? 'off' : ''}" data-add="${openId}" aria-disabled="${!!blocked}"><span class="nico">${icon}</span><span class="nlab">${label}</span></button>` : `<button type="button" class="${tab === k || (k === 'account' && tab === 'venues') ? 'on' : ''} nav-${k}${k === 'account' ? ' avatar' : ''}" data-tab="${k}" ${tab === k ? 'aria-current="page"' : ''} ${k === 'account' ? `title="${me ? esc(me.display_name) : 'Log in'}" aria-label="${me ? 'Account: ' + esc(me.display_name) : 'Log in'}"` : ''}><span class="nico">${icon}</span><span class="nlab">${label}</span></button>`).join('');
}

function standingsSection(rows, p) {
  const flags = new Map(p ? p.players.map(x => [pkey(x), x]) : []);
  const g = p ? p.session : {};
  // nobody who hasn't played is ranked above someone who has
  rows = [...rows].sort((a, b) => !a.played - !b.played);
  const rk = ranks(rows).map((n, i) => rows[i].played ? n : '–'), draws = rows.some(r => r.drawn);
  const table = rows.length ? `<table class="stand"><tr><th>#</th><th class="name">Player</th><th>P</th><th>W</th>${draws ? '<th title="Draws">D</th>' : ''}<th>L</th><th>Win%</th><th>+/−</th></tr>
    ${rows.map((r, i) => `<tr><td>${rk[i]}</td><td class="name">${mark(r, g)}${esc(r.name)}${isMe(r) ? ' <span class="you">You</span>' : ''}${(flags.get(pkey(r)) || {}).no_show ? ' <span class="st ns">No-show</span>' : ''}</td><td>${r.played}</td><td>${r.won}</td>${draws ? `<td>${r.drawn || 0}</td>` : ''}<td>${r.lost}</td>
    <td>${r.played ? Math.round(100 * r.won / r.played) + '%' : '–'}</td><td>${r.diff > 0 ? '+' : ''}${r.diff}</td></tr>`).join('')}</table>` : '<div class="pad mute">No players.</div>';
  return section('Standings', {count: rows.length ? rows.length : '', body: `<div class="sec-body flush">${table}</div>`});
}

const ICON_EDIT = '<svg viewBox="0 0 24 24" width="18" height="18" fill="currentColor" aria-hidden="true"><path d="M3 17.25V21h3.75L17.81 9.94l-3.75-3.75L3 17.25zM20.71 7.04a1 1 0 0 0 0-1.41l-2.34-2.34a1 1 0 0 0-1.41 0l-1.83 1.83 3.75 3.75 1.83-1.83z"/></svg>';
const svg18 = d => `<svg viewBox="0 0 24 24" width="18" height="18" fill="currentColor" aria-hidden="true"><path d="${d}"/></svg>`;
const ICON_MANAGE = svg18('M3 17v2h6v-2H3zM3 5v2h10V5H3zm10 16v-2h8v-2h-8v-2h-2v6h2zM7 9v2H3v2h4v2h2V9H7zm14 4v-2H11v2h10zm-6-4h2V7h4V5h-4V3h-2v6z');
const ICON_CHECK = svg18('M9 16.2 4.8 12l-1.4 1.4L9 19 21 7l-1.4-1.4z');
const ICON_HISTORY = svg18('M13 3a9 9 0 0 0-9 9H1l3.9 3.9L9 12H6a7 7 0 1 1 2.05 4.95l-1.42 1.42A9 9 0 1 0 13 3zm-1 5v5l4.25 2.52.77-1.28-3.52-2.09V8z');
const ICON_CLOSE = svg18('M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20zm0 18a8 8 0 0 1-8-8c0-1.85.63-3.55 1.69-4.9L16.9 18.31A7.9 7.9 0 0 1 12 20zm6.31-3.1L7.1 5.69A7.9 7.9 0 0 1 12 4a8 8 0 0 1 8 8c0 1.85-.63 3.55-1.69 4.9z');
const ICON_TRASH = '<svg viewBox="0 0 24 24" width="18" height="18" fill="currentColor" aria-hidden="true"><path d="M6 19a2 2 0 0 0 2 2h8a2 2 0 0 0 2-2V7H6v12zM19 4h-3.5l-1-1h-5l-1 1H5v2h14V4z"/></svg>';
const ICON_MIC = '<svg viewBox="0 0 24 24" width="18" height="18" fill="currentColor" aria-hidden="true"><path d="M12 14c1.66 0 3-1.34 3-3V5c0-1.66-1.34-3-3-3S9 3.34 9 5v6c0 1.66 1.34 3 3 3zm5.3-3c0 3-2.54 5.1-5.3 5.1S6.7 14 6.7 11H5c0 3.41 2.72 6.23 6 6.72V21h2v-3.28c3.28-.48 6-3.3 6-6.72h-1.7z"/></svg>';
const ICON_STOP = '<svg viewBox="0 0 24 24" width="18" height="18" fill="currentColor" aria-hidden="true"><rect x="6" y="6" width="12" height="12" rx="2"/></svg>';
const ICON_CLEAR = '<svg viewBox="0 0 24 24" width="18" height="18" fill="currentColor" aria-hidden="true"><path d="M22 3H7c-.69 0-1.23.35-1.59.88L0 12l5.41 8.11c.36.53.9.89 1.59.89h15c1.1 0 2-.9 2-2V5c0-1.1-.9-2-2-2zm-3 12.59L17.59 17 14 13.41 10.41 17 9 15.59 12.59 12 9 8.41 10.41 7 14 10.59 17.59 7 19 8.41 15.41 12 19 15.59z"/></svg>';
const ICON_REPEAT = '<svg viewBox="0 0 24 24" width="18" height="18" fill="currentColor" aria-hidden="true"><path d="M12 5V1L7 6l5 5V7c3.31 0 6 2.69 6 6s-2.69 6-6 6-6-2.69-6-6H4c0 4.42 3.58 8 8 8s8-3.58 8-8-3.58-8-8-8z"/></svg>';
function matchRow(m, canEdit, canDel, id, canHist, canScore, canRepeat) {
  const over = id && sessionById(id) ? sessionEnded(sessionById(id).session) : false;
  const st = m.status || 'completed';
  const edited = isEdited(m);
  const histBtn = canHist && edited ? `<button class="ghost mg" data-act="mhist" data-g="${id}" data-m="${m.id}">History</button>` : '';
  const editBtn = canEdit ? `<button class="ibtn mg" type="button" title="Edit match" aria-label="Edit match" data-act="editm" data-g="${id}" data-m="${m.id}">${ICON_EDIT}</button>` : '';
  const delBtn = canDel ? `<button class="ibtn danger mg" type="button" title="Delete match" aria-label="Delete match" data-act="delm" data-g="${id}" data-m="${m.id}">${ICON_TRASH}</button>` : '';
  const repBtn = canRepeat ? `<button class="rematch" type="button" title="Same teams again" aria-label="Rematch" data-act="mrepeat" data-g="${id}" data-m="${m.id}">${ICON_REPEAT}<span>Rematch</span></button>` : '';
  const icons = (repBtn || editBtn || delBtn) ? `<div class="macts">${repBtn}${editBtn}${delBtn}</div>` : '';
  const A = esc(names(m.team_a)), B = esc(names(m.team_b));
  const when = `<span class="mute small">${fmtT(m.created_at)}${edited ? ' · <span class="edited">edited</span>' : ''}</span>`;
  const side = (cls, label, right) => `<div class="side2 ${cls}"><span class="tn">${label}</span>${right}</div>`;
  if (st === 'live') {
    const lead = m.score_a === m.score_b ? ['', ''] : (m.score_a > m.score_b ? ['win', 'lose'] : ['lose', 'win']);
    const ctr = (sd, v) => canScore
      ? `<div class="ctr"><button class="cdec" type="button" data-act="sdec" data-g="${id}" data-m="${m.id}" data-side="${sd}" aria-label="Decrease score">−</button><span class="cscore" data-sc="${m.id}:${sd}">${v}</span><button class="cinc" type="button" data-act="sinc" data-g="${id}" data-m="${m.id}" data-side="${sd}" aria-label="Increase score">+</button></div>`
      : `<div class="ctr"><span class="cscore" data-sc="${m.id}:${sd}">${v}</span></div>`;
    const complete = canEdit ? `<button class="${canComplete(m) ? 'pri' : 'sec'} sm" type="button" data-act="mcomplete" data-g="${id}" data-m="${m.id}">Complete match</button>` : '';
    const foot = (complete || histBtn || icons) ? `<div class="mfoot"><div class="macts">${complete}${histBtn}</div>${icons}</div>` : '';
    return `<div class="m m2 live" data-mrow="${m.id}"><div class="lv-top"><span class="badge live"><span class="live-dot"></span>Live</span>${when}</div>
      <div class="mgrid">${side(lead[0], A, ctr('a', m.score_a))}${side(lead[1], B, ctr('b', m.score_b))}</div>${foot}</div>`;
  }
  if (st === 'scheduled') {
    const start = canEdit ? `${over ? '' : `<button class="sec sm" data-act="mstart" data-g="${id}" data-m="${m.id}">Start</button>`}<button class="sec sm" data-act="mresult" data-g="${id}" data-m="${m.id}">Add result</button>` : '';
    const dash = '<span class="ts">–</span>';
    return `<div class="m m2"><div class="lv-top"><span class="badge sched">Scheduled</span>${when}</div>
      <div class="mgrid">${side('', A, dash)}${side('', B, dash)}</div>
      ${(start || histBtn || icons) ? `<div class="mfoot"><div class="macts">${start}${histBtn}</div>${icons}</div>` : ''}</div>`;
  }
  if (m.score_a === m.score_b) {
    return `<div class="m m2"><div class="mgrid">${side('', A, `<span class="ts">${m.score_a}</span>`)}${side('', B, `<span class="ts">${m.score_b}</span>`)}</div>
    <span class="sr">Final score ${m.score_a} – ${m.score_b}, draw</span>
    <div class="mfoot"><span><span class="badge sched">Draw</span> ${when}</span><div class="macts">${histBtn}${icons}</div></div></div>`;
  }
  const aWon = m.score_a > m.score_b;
  const top = aWon ? [A, m.score_a] : [B, m.score_b], bottom = aWon ? [B, m.score_b] : [A, m.score_a];
  return `<div class="m m2"><div class="mgrid">${side('win', top[0], `<span class="ts">${top[1]}</span>`)}${side('lose', bottom[0], `<span class="ts">${bottom[1]}</span>`)}</div>
    <span class="sr">Final score ${m.score_a} – ${m.score_b}</span>
    <div class="mfoot">${when}<div class="macts">${histBtn}${icons}</div></div></div>`;
}

function matchesSection(p, s, canEditM, canDelM, canHist, canScore, canRepeat) {
  const g = p.session, f = s.f;
  const rank = {live: 0, scheduled: 1, completed: 2};
  const all = [...p.matches].reverse().sort((x, y) => (rank[x.status || 'completed'] - rank[y.status || 'completed'])), list = all.filter(m => matchFilter(m, f));
  const extra = `<button class="ghost ${f || s.fo ? 'act' : ''}" data-act="fopen" data-g="${g.id}">Filter${f ? ' · 1' : ''}</button>`;
  const active = f ? `<div class="af"><span>${f.k === 'p' ? 'Player' : 'Pair'}: <b>${esc(f.label)}</b></span><button class="ghost" data-act="fclear" data-g="${g.id}">Clear</button></div>` : '';
  const rows = list.length ? list.map(m => matchRow(m, canEditM, canDelM, g.id, canHist, canScore, canRepeat)).join('') :
    `<div class="pad mute">${f ? 'No matches for this filter.' : 'No matches yet.'}</div>`;
  return section('Matches', {count: f ? `${list.length} of ${all.length}` : all.length, extra,
    body: `${s.fo ? filterDrawer(p, s) : ''}${active}<div class="sec-body flush">${rows}</div>`});
}

function msgLine(s) {
  const use = s.vuse ? `<span class="vuse">${esc(s.vuse)}</span>` : '';
  if (s.err) return `<p class="err form-err" role="alert" style="margin:12px 0 0">${esc(s.err)}${use}</p>`;
  if (s.vnote) return `<p class="${s.vnote.kind === 'warn' ? 'vwarn' : 'vok'} form-err" role="status" style="margin:12px 0 0">${esc(s.vnote.text)}${use}</p>`;
  return `<p class="err form-err" role="alert" style="margin:12px 0 0"></p>`;
}
function editPanel(p, s) {
  const g = p.session;
  const super_ = !!me && me.role === 'super_admin', ended = Date.now() >= new Date(g.ends_at);
  const st = new Date(g.starts_at);
  const endField = ended && !super_ ? `<div class="field"><label class="lbl">Ended at</label><p class="mute" style="margin:0">${fmt(g.ends_at)}. The end time can't be changed after the session has ended.</p></div>`
    : `<div class="field"><label class="lbl">Ends at</label><input type="datetime-local" data-in="end" data-g="${g.id}" min="${localInput(super_ ? new Date(st.getTime() + 15 * 60000) : new Date(Math.max(Date.now(), st.getTime() + 15 * 60000)))}" max="${localInput(new Date(st.getTime() + 210 * 60000))}" value="${esc(s.end)}"><p class="hint" style="margin:6px 0 0">Matches can be added until 30 minutes after this time. Everyone is checked out automatically at the end.</p></div>`;
  const body = `${venueField(s.venue, g.id)}${courtField(s.court, s.venue, g.id)}
    <div class="field"><label class="lbl">Title <span class="mute">(optional)</span></label><input type="text" maxlength="60" data-in="title" data-g="${g.id}" value="${esc(s.title)}"></div>
    ${endField}
    <div class="field">${pickerHtml(g.id)}</div>
    <p class="hint">Players who already have matches (🔒) can't be removed.</p>
    <p class="err form-err" role="alert" style="margin:8px 0 0">${esc(s.err)}</p>
    ${footer(`<button class="sec" type="button" data-act="cancel" data-g="${g.id}">Cancel</button>`, `<button class="pri" type="button" data-act="savesession" data-g="${g.id}">Save</button>`)}`;
  return section('Edit session', {body: `<div class="sec-body">${body}</div>`});
}

function attEditor(id, e) {
  const rows = e.batches.map((b, i) => `<div class="batch"><label class="lbl">Batch ${i + 1}</label>
    <div class="grid2"><input type="datetime-local" data-bi="${i}" data-bf="start" data-g="${id}" value="${esc(b.start)}"><input type="datetime-local" data-bi="${i}" data-bf="end" data-g="${id}" value="${esc(b.end)}" ${b.open ? 'disabled' : ''}></div>
    <div class="row" style="justify-content:space-between"><label class="check"><input type="checkbox" data-bi="${i}" data-g="${id}" data-chk="open" ${b.open ? 'checked' : ''}> Still here (no end time)</label><button class="ghost danger" type="button" data-act="batchrm" data-g="${id}" data-bi="${i}">Remove</button></div></div>`).join('');
  return `<div class="att-edit"><h2 style="margin:0 0 8px">Times for ${esc(e.name)}</h2>${rows || '<p class="mute">No batches yet.</p>'}
    <button class="ghost act" type="button" data-act="batchadd" data-g="${id}">+ Add batch</button>
    <p class="err" style="margin:6px 0 0">${esc(e.err || '')}</p>
    ${footer(`<button class="sec" type="button" data-act="attcancel" data-g="${id}">Cancel</button>`, `<button class="pri" type="button" data-act="attsave" data-g="${id}">Save times</button>`)}</div>`;
}
function attendanceSection(p, s, a, canEdit) {
  const g = p.session;
  const canAct = canEdit && !a.ended;
  const here = a.players.filter(x => x.checked_in).length;
  const extra = `${canAct && a.players.some(x => !x.checked_in) ? `<button class="ghost act" type="button" data-act="ciall" data-g="${g.id}">Check in all</button>` : ''}<button class="ghost" type="button" data-act="attopen" data-g="${g.id}">${s.attOpen ? 'Hide' : 'Show'}</button>`;
  const rows = a.players.map(x => {
    // "Here" and "Not checked in" are what the switch already shows, so only exceptions are visible tags.
    const st = x.no_show ? `<span class="st ns">No-show${x.no_show_auto ? ' (auto)' : ''}</span>` : x.checked_in ? '<span class="st in sr">Here</span>' : x.present_seconds > 0 ? (a.ended ? '<span class="st away sr">Checked out</span>' : '<span class="st away">Left</span>') : '<span class="st none sr">Not checked in</span>';
    const ns = !canAct || !x.user_id ? '' : (x.no_show ? (x.no_show_auto ? '' : `<button class="sec sm" type="button" data-act="nsu" data-g="${g.id}" data-u="${x.user_id}">Undo no-show</button>`) : (!x.checked_in && !x.batches.length ? `<button class="sec sm danger" type="button" data-act="nsh" data-g="${g.id}" data-u="${x.user_id}">No-show</button>` : ''));
    const btn = !canAct || !x.user_id ? '' : `<button class="switch ${x.checked_in ? 'on' : ''}" type="button" role="switch" aria-checked="${x.checked_in}" data-act="${x.checked_in ? 'cout' : 'cin'}" data-g="${g.id}" data-u="${x.user_id}" aria-label="${x.checked_in ? 'Check out' : 'Check in'} ${esc(x.name)}" title="${x.checked_in ? 'Check out' : 'Check in'}"><i></i></button>`;
    const edit = canEdit && x.user_id ? `<button class="ghost mg" type="button" data-act="attedit" data-g="${g.id}" data-u="${x.user_id}">Edit times</button>` : '';
    const row = `<div class="att-row"><div class="att-id"><div class="who"><b>${mark(x, g)}${esc(x.name)}</b>${st}</div><div class="mute small">${hm(x.present_seconds)} present${x.batches.length > 1 ? ` · ${x.batches.length} batches` : ''} · played ${x.played}${x.fair_share === null ? '' : ` · fair ${x.fair_share.toFixed(1)} <span class="${x.diff < -0.05 ? 'neg' : x.diff > 0.05 ? 'pos' : ''}">(${x.diff > 0 ? '+' : ''}${x.diff.toFixed(1)})</span>`}</div></div><div class="btns">${ns}${edit}${btn}</div></div>`;
    return row + (s.attEdit && s.attEdit.uid === x.user_id ? attEditor(g.id, s.attEdit) : '');
  }).join('');
  return section('Attendance', {count: a.ended ? `${a.players.filter(x => x.present_seconds > 0).length} attended` : `${here}/${a.players.length} here`, extra, body: s.attOpen ? `<div class="sec-body flush">${rows}<p class="hint small">Organisers only. Fair = completed matches × time present ÷ session time; the bracket is played minus fair. ${a.ended ? (g.ended_at ? `The session was closed at ${fmtT(g.ended_at)}, and everyone was checked out then.` : 'The session has ended: everyone was checked out automatically at the end time.') : 'The switch starts and stops each player’s timer. Everyone is checked out automatically when the session ends. Late arrivals and breaks are separate batches.'}</p></div>` : ''});
}

function histText(h) {
  const c = h.changes || {};
  const pl = () => [c.added && c.added.length ? 'Added ' + c.added.join(', ') : '', c.removed && c.removed.length ? 'Removed ' + c.removed.join(', ') : ''].filter(Boolean).join('. ');
  switch (h.action) {
    case 'session_created': return `Created ${c.after && c.after.title ? `“${c.after.title}” ` : ''}${c.after && c.after.venue ? `at ${c.after.venue}${c.after.court ? `, ${c.after.court}` : ''} ` : ''}with ${((c.after && c.after.players) || []).join(', ')}`;
    case 'session_updated': { const parts = []; if (c.before && c.before.title !== undefined) parts.push('Renamed session'); if (c.before && c.before.venue !== undefined) parts.push('Changed venue'); if (c.before && c.before.court !== undefined) parts.push('Changed court'); if (c.before && c.before.ends_at !== undefined) parts.push('Changed end time'); return parts.length ? parts.join(' and ') : pl(); }
    case 'player_added': case 'player_removed': return pl();
    case 'match_added': return 'Added match';
    case 'match_edited': return 'Edited match';
    case 'match_deleted': return 'Deleted match';
    case 'session_closed': return c.after && c.after.auto ? 'Closed automatically, 1 hour after the end' : 'Closed the session';
    case 'organiser_added': return `Made ${c.organiser} a co-organiser`;
    case 'organiser_removed': return `Removed ${c.organiser} as organiser`;
    case 'session_reopened': return 'Reopened the session';
    default: return h.action;
  }
}
function histDiff(h) {
  const c = h.changes || {};
  if (h.action === 'match_added' && c.after) return `<ins>${esc(mstr(c.after))}</ins>`;
  if (h.action === 'match_deleted' && c.before) return `<del>${esc(mstr(c.before))}</del>`;
  if (h.action === 'match_edited' && c.before && c.after) return `<del>${esc(mstr(c.before))}</del> → <ins>${esc(mstr(c.after))}</ins>`;
  if (h.action === 'session_updated' && c.before) {
    const lines = [];
    if (c.before.title !== undefined) lines.push(`<del>${esc(c.before.title || 'No title')}</del> → <ins>${esc(c.after.title || 'No title')}</ins>`);
    if (c.before.court !== undefined) lines.push(`Court <del>${esc(c.before.court || 'none')}</del> → <ins>${esc(c.after.court || 'none')}</ins>`);
    if (c.before.venue !== undefined) lines.push(`Venue <del>${esc(c.before.venue || 'none')}</del> → <ins>${esc(c.after.venue || 'none')}</ins>`);
    if (c.before.ends_at !== undefined) lines.push(`Ends <del>${fmt(c.before.ends_at)}</del> → <ins>${fmt(c.after.ends_at)}</ins>`);
    return lines.join('<br>');
  }
  return '';
}
const histMatch = h => { const c = h.changes || {}; return c.after && c.after.team_a ? c.after : (c.before && c.before.team_a ? c.before : null); };

function historyPanel(p, s) {
  const g = p.session;
  let list = s.hist;
  if (list && s.mfilter) list = list.filter(h => { const m = histMatch(h); return m && m.id === s.mfilter; });
  else if (list && s.f) list = list.filter(h => { const m = histMatch(h); return m && matchFilter(m, s.f); });
  const empty = s.mfilter || s.f ? 'No changes for this filter.' : 'No history.';
  const rows = list === null ? '<div class="pad mute">Loading…</div>' : !list.length ? `<div class="pad mute">${empty}</div>` :
    list.map(h => `<div class="h"><div class="top"><span><span class="v">v${h.version}</span> · ${esc(h.actor_name)}</span><span class="mute small">${fmt(h.at)}</span></div>
      <div>${esc(histText(h))}</div>${histDiff(h) ? `<div class="diff">${histDiff(h)}</div>` : ''}
      <button class="ghost" style="padding-left:0" data-act="hview" data-g="${g.id}" data-v="${h.version}">View this version</button></div>`).join('');
  let ver = '';
  if (s.ver) {
    const v = s.ver;
    ver = `<div style="padding:12px;border-top:1px solid var(--bd)">${section(`Session as of v${v.version} · ${fmt(v.at)}`, {extra: `<button class="ghost" data-act="hclose" data-g="${g.id}">Close</button>`,
      body: `<div class="sec-body flush"><table class="stand"><tr><th>#</th><th class="name">Player</th><th>P</th><th>W</th><th>L</th><th>+/−</th></tr>${[...v.standings].sort((a, b) => !a.played - !b.played).map((r, i) => `<tr><td>${r.played ? i + 1 : '–'}</td><td class="name">${esc(r.name)}</td><td>${r.played}</td><td>${r.won}</td><td>${r.lost}</td><td>${r.diff > 0 ? '+' : ''}${r.diff}</td></tr>`).join('')}</table>
      <div>${v.matches.length ? [...v.matches].reverse().map(m => matchRow(m, false, false, g.id, false)).join('') : '<div class="pad mute">No matches yet.</div>'}</div></div>`})}</div>`;
  }
  const note = s.mfilter ? 'This match' : s.f ? `${s.f.k === 'p' ? 'Player' : 'Pair'}: ${esc(s.f.label)}` : '';
  const extra = s.mfilter ? `<button class="ghost" data-act="hall" data-g="${g.id}">Show whole session</button>` : '';
  return section('Change log', {count: list ? list.length : '', extra,
    body: `${note ? `<div class="af"><span>Filtered · <b>${note}</b></span></div>` : ''}<div class="sec-body flush">${rows}${ver}</div>`});
}

function card(p, detail = false) {
  const g = p.session, s = G(g.id), full = hasIds(p);
  const isSuper = !!me && me.role === 'super_admin';
  const isOwner = full && isOrganiser(g);
  const isPart = !!me && full && p.players.some(x => x.user_id === me.id);
  const upcoming = !!g.is_upcoming;
  const open = g.is_live || (isSuper && !upcoming);
  const canAdd = !addBlock(p);
  const canEditM = !!me && full && open && (isPart || isOwner || isSuper) && can(me, 'edit_matches');
  const canDelM = !!me && full && open && (isOwner || isSuper) && can(me, 'delete_matches');
  const canManage = !!me && full && (g.is_live || upcoming || isSuper) && (isOwner || isSuper);
  const canHist = !!me && full && (isPart || isOwner || isSuper);
  const canScore = !!me && full && open && (isPart || isOwner || isSuper) && can(me, 'score_matches');
  const adminOf = isOrganiserOf(p);
  const canRename = !!me && full && (isSuper || (isOwner && g.status === 'open' && (g.is_live || upcoming)));
  const canChange = canManage || canEditM || canDelM || canHist || adminOf;
  const badge = g.backdated && g.is_live ? `<span class="badge warn">Past session · closes in ${dur(g.expires_at)}</span>` : g.in_grace ? `<span class="badge warn">Ended · entries close in ${dur(g.expires_at)}</span>` : g.is_live ? `<span class="badge live"><span class="live-dot"></span>${detail ? 'Live · ' : ''}${left(g.ends_at)}</span>` :
    upcoming ? `<span class="badge soon">Starts in ${startsIn(g.starts_at)}</span>` :
    detail ? '<span class="badge done">Ended</span>' : '';
  const head = sessionHeading(g);
  const counts = [`${p.players.length} players`, upcoming ? '' : `${p.matches.length} match${p.matches.length === 1 ? '' : 'es'}`].filter(Boolean).join(' · ');
  const rename = canRename ? `<button class="ibtn sm mg" type="button" title="Rename session" aria-label="Rename session" data-act="rn_open" data-g="${g.id}">${ICON_EDIT}</button>` : '';
  const title = `<h3 class="ttl"><span class="ttl-t">${esc(head.name)}</span>${detail ? rename : ''}</h3>`;
  const spot = [head.place, head.court].filter(Boolean).join(' · ');
  const when = `<div class="mute when">${upcoming ? 'Starts ' : ''}${esc(!detail && head.today ? head.time : head.when)}</div>${detail ? '' : `<div class="mute small counts">${counts}</div>`}${upcoming ? '' : cardResult(p, detail)}`;
  if (!detail) return `<div class="card sum" data-card="${g.id}"><div class="session-head" data-act="open" data-g="${g.id}" role="button" tabindex="0"><div class="grow">${title}${spot || g.venue_location ? `<div class="place">${esc(spot)}${g.venue_location ? (spot ? ' ' : '') + mapLink(g.venue_location) : ''}</div>` : ''}${when}</div>${badge}<span class="chev" aria-hidden="true">›</span></div>${g.is_live && !addBlock(p) ? `<button type="button" class="pri sm cardadd" data-act="cardadd" data-g="${g.id}">Add match</button>` : ''}</div>`;
  const toggle = canChange && !upcoming || canManage ? `<button class="sec manage" data-act="manage" data-g="${g.id}" aria-pressed="${s.manage}" aria-label="${s.manage ? 'Done' : 'Manage'}" title="${s.manage ? 'Done' : 'Manage'}">${s.manage ? ICON_CHECK + 'Done' : ICON_MANAGE + 'Manage'}</button>` : '';
  let h = `<div class="card detail ${s.manage ? 'managing' : ''}" data-card="${g.id}"><div class="shead"><button type="button" class="ibtn back" data-act="sback" aria-label="Back" title="Back">${ICON_BACK}</button><div class="grow">${title}<div class="ssub">${badge}${spot ? `<span>${esc(spot)}</span>` : ''}</div></div>${toggle}</div>
    <div class="sinfo">${g.venue_location ? mapLink(g.venue_location) : ''}${when}</div>`;
  if (s.rn && canRename) h += section('Rename session', {body: `<div class="sec-body"><label class="lbl">Session title (optional)</label><input type="text" maxlength="60" data-in="rtitle" data-g="${g.id}" value="${esc(s.rtitle)}" autocomplete="off">
    <p class="err form-err" role="alert" style="margin:8px 0 0">${esc(s.rerr)}</p>
    ${footer(`<button class="sec" type="button" data-act="rn_cancel" data-g="${g.id}">Cancel</button>`, `<button class="pri" type="button" data-act="rn_save" data-g="${g.id}">Save</button>`)}</div>`});
  {
    const row = (act, icon, label, cls = '') => `<button type="button" class="mrow ${cls}" data-act="${act}" data-g="${g.id}">${icon}<span>${label}</span></button>`;
    const items = [], danger = [];
    if (canManage && g.status === 'open' && s.mode !== 'edit') items.push(row('edit', ICON_EDIT, 'Edit session'));
    if (canManage && g.status === 'open' && g.playo && s.mode !== 'playo') items.push(row('prefresh', ICON_REPEAT, 'Refresh from Playo'));
    if (canHist) items.push(row('hist', ICON_HISTORY, s.mode === 'history' && !s.mfilter ? 'Hide change log' : 'Change log'));
    if (isSuper && (g.status === 'closed' || (!g.is_live && !upcoming))) items.push(row('reopen', ICON_REPEAT, armed === 'reopen:' + g.id ? 'Tap to confirm' : 'Reopen'));
    if (canManage && g.status === 'open') danger.push(row('close', ICON_CLOSE, armed === 'close:' + g.id ? 'Tap to confirm' : (upcoming ? 'Cancel session' : 'Close session'), 'danger'));
    const list = [items, danger].filter(x => x.length).map(x => `<div class="mlist">${x.join('')}</div>`).join('');
    h += `<div class="mg mpanel">${list}${full && isOrganiserOf(p) ? organisersSection(p) : organisersHtml(g)}</div>`;
    if (s.mode === 'match') h += matchForm(p, s);
    if (s.mode === 'edit') h += editPanel(p, s);
    if (s.mode === 'playo' && canManage) h += playoPanel(p, s);
    if (s.mode === 'history') h += historyPanel(p, s);
    if (upcoming) {
      h += section('Players', {count: p.players.length, body: `<div class="sec-body"><div class="pgrid">${p.players.map(x => `<div class="pcard" title="${esc(x.name)}">${mark(x, g)}<span class="pt"><span class="rn">${esc(x.name)}</span></span>${isMe(x) ? '<span class="you">You</span>' : ''}</div>`).join('')}</div>
        <p class="hint">Matches can be added once the session starts (in ${startsIn(g.starts_at)}).</p></div>`});
    } else {
      const attendance = adminOf && att[g.id] ? attendanceSection(p, s, att[g.id], g.is_live || isSuper) : '';
      const waiting = adminOf && att[g.id] && !sessionEnded(g) && !p.matches.length && att[g.id].players.some(x => !x.checked_in && !x.no_show);
      if (waiting && !s.manage) h += `<button type="button" class="sec more" data-act="manage" data-g="${g.id}">Check in players</button>`;
      if (attendance) h += `<div class="mg">${attendance}</div>`;
      if (s.out) h += `<div class="undo snack" role="status"><span>${esc(s.out.name)} checked out</span><button type="button" class="sec sm" data-act="cundo" data-g="${g.id}">Undo</button></div>`;
      if (s.undo) h += `<div class="undo" role="status"><span>Match deleted</span><button type="button" class="sec sm" data-act="undo" data-g="${g.id}" data-m="${s.undo}">Undo</button></div>`;
      h += savedStrip(p, s);
      h += `<div class="nm">${standingsSection(p.standings, p)}</div>`;
      h += matchesSection(p, s, canEditM, canDelM, canHist, canScore, canAdd && !sessionEnded(g));
    }
  }
  if (detail && !!me && me.role === 'super_admin') h += `<div class="mg mlist delzone"><button type="button" class="mrow danger" data-act="delsession" data-g="${g.id}">${ICON_TRASH}<span>${armed === 'delsession:' + g.id ? 'Tap to confirm delete' : 'Delete session'}</span></button></div>`;
  h += `<p class="err">${s.mode === 'match' || s.mode === 'edit' ? '' : esc(s.err)}</p></div>`;
  return h;
}

function renderSession() {
  const p = sessionById(openId);
  return p ? card(p, true) : `<div class="card detail"><div class="shead"><button type="button" class="ibtn back" data-act="sback" aria-label="Back" title="Back">${ICON_BACK}</button></div><div class="empty"><b>Loading session…</b></div></div>`;
}
function renderLive() {
  const now = live.filter(p => p.session.is_live && !p.session.backdated);
  const soon = live.filter(p => p.session.is_upcoming).sort((a, b) => new Date(a.session.starts_at) - new Date(b.session.starts_at));
  if (!now.length && !soon.length) return playoAsk() + '<div class="empty"><b>No live sessions right now</b>Sessions appear here while they run and for 30 minutes after they end.</div>';
  return playoAsk() + (now.length ? `<h2 class="group-title">Live now</h2>${now.map(p => card(p)).join('')}` : '') +
    (soon.length ? `<h2 class="group-title">Upcoming</h2>${soon.map(p => card(p)).join('')}` : '');
}
function renderMine() {
  const done = mineList.filter(p => !(p.session.is_live && !p.session.backdated) && !p.session.is_upcoming);
  if (!done.length) return mineAt ? '<div class="empty"><b>No finished sessions yet</b>Sessions you played in show up here once they end.</div>' : '<div class="empty"><b>Loading your sessions…</b></div>';
  return done.map(p => card(p)).join('') + (mineMore ? '<button type="button" class="sec more" data-act="vmore">View more</button>' : '');
}
function renderNew() {
  const s = G('__new');
  if (!s.vtouched && !s.venue && recent.last_venue) { s.venue = recent.last_venue; s.court = recent.last_court || ''; }
  const canLater = can(me, 'schedule_sessions'), canPast = can(me, 'backdate_sessions');
  const mode = s.past ? 'past' : s.sched ? 'later' : 'now';
  const seg = (canLater || canPast) ? `<div class="field"><label class="lbl">When</label><div class="seg" data-wseg>
      <button type="button" class="${mode === 'now' ? 'on' : ''}" data-act="wmode" data-w="now">Start now</button>
      ${canLater ? `<button type="button" class="${mode === 'later' ? 'on' : ''}" data-act="wmode" data-w="later">Schedule</button>` : ''}
      ${canPast ? `<button type="button" class="${mode === 'past' ? 'on' : ''}" data-act="wmode" data-w="past">Past session</button>` : ''}</div>
    ${mode !== 'now' ? `<label class="lbl" style="margin-top:12px">Starts at</label><input type="datetime-local" data-in="start" min="${mode === 'past' ? localInput(new Date(Date.now() - 365 * 864e5)) : localInput(new Date())}" max="${mode === 'past' ? localInput(new Date()) : localInput(new Date(Date.now() + 7 * 864e5))}" value="${esc(s.start)}">` : ''}</div>` : '';
  const base = mode !== 'now' && s.start && !isNaN(new Date(s.start)) ? new Date(s.start) : new Date();
  if (s.dur !== 'custom') s.end = localInput(new Date(base.getTime() + s.dur * 60000));
  else if (!s.end) s.end = localInput(new Date(base.getTime() + 120 * 60000));
  const hint = mode === 'past' ? 'A past session is filled in afterwards: it stays open for entries for 24 hours after you create it, everyone who played is listed, and attendance times can be entered with Edit times. It does not show on the Live tab.'
    : `${mode === 'later' ? 'The session starts at the start time. ' : 'The session starts now. '}Matches can be added until 30 minutes after the end time. Everyone is checked out automatically at the end.`;
  const details = `${venueField(s.venue, '__new')}${courtField(s.court, s.venue, '__new')}${courtTypeHint(s)}
    <div class="field"><label class="lbl">Title <span class="mute">(optional)</span></label><input type="text" maxlength="60" placeholder="e.g. Weekend doubles" data-in="title" data-g="__new" value="${esc(s.title)}"></div>${seg}
    ${durationHtml(s, base)}
    <p class="hint">${hint}</p>`;
  const short = 2 - picked(s).length;
  const label = s.dups && short <= 0 ? 'Create anyway' : short > 0 ? `Add ${short === 2 ? '2 players' : '1 more player'} to start` : mode === 'later' ? 'Schedule session' : mode === 'past' ? 'Add past session' : 'Start session';
  return `<div class="page"><div class="shead"><button type="button" class="ibtn back" data-act="ncancel" aria-label="Back" title="Back">${ICON_BACK}</button><div class="grow"><h3 class="ttl">New session</h3></div></div>${playoImportHtml(s)}
    ${section('Details', {body: `<div class="sec-body">${details}</div>`})}
    ${section('Players', {body: `<div class="sec-body">${recentHtml(s)}${pickerHtml('__new')}</div>`})}
    <p class="err">${esc(s.err)}</p>${dupHtml(s)}
    ${footer('<button type="button" class="sec" data-act="ncancel">Cancel</button>', `<button class="pri ${short > 0 ? 'off' : ''}" aria-disabled="${short > 0}" type="button" data-act="create">${label}</button>`)}</div>`;
}
function passcodeForm() {
  const pw = G('__pw');
  return `<form id="pf" autocomplete="off"><div class="sec-body stack">
    <input type="password" data-in="pcur" data-g="__pw" placeholder="Current passcode" autocomplete="current-password" value="${esc(pw.pcur || '')}">
    <input type="password" inputmode="numeric" pattern="[0-9]*" maxlength="6" data-in="pnew" data-g="__pw" placeholder="New passcode (6 digits)" autocomplete="new-password" value="${esc(pw.pnew || '')}">
    <input type="password" inputmode="numeric" pattern="[0-9]*" maxlength="6" data-in="pconf" data-g="__pw" placeholder="Confirm new passcode" autocomplete="new-password" value="${esc(pw.pconf || '')}">
    <p class="hint" style="margin:0">${esc(PASSCODE_HINT)}</p>
    <p class="err" style="margin:0">${esc(pw.perr || '')}</p><p class="ok" style="margin:0">${esc(pw.pok || '')}</p>
    ${footer('', '<button class="pri" type="submit">Update passcode</button>')}</div></form>`;
}
function bindPasscode() {
  const f = $('pf'); if (!f) return;
  f.onsubmit = async e => {
    e.preventDefault();
    const pw = G('__pw'); pw.perr = ''; pw.pok = '';
    if (!pw.pcur) pw.perr = 'Enter your current passcode.';
    else if (!isSixDigits(pw.pnew)) pw.perr = INPUT_FIELDS.passcode;
    else if (pw.pnew !== pw.pconf) pw.perr = 'The new passcode and confirmation do not match.';
    else if (pw.pnew === pw.pcur) pw.perr = 'The new passcode must be different from the current one.';
    if (!pw.perr) {
      try {
        const r = await rpc('change_passcode', {p_current: pw.pcur, p_new: pw.pnew});
        if (!r.ok) pw.perr = r.error === 'invalid_credentials' ? 'Current passcode is incorrect.' : (ERRORS[r.error] || 'Could not change the passcode.');
        else {
          Object.assign(pw, {pcur: '', pnew: '', pconf: '', pok: 'Passcode updated. Your other devices were signed out.'});
          if (me.must_change_passcode) { me.must_change_passcode = false; pw.pok = ''; tab = 'live'; await refresh({changed: true}); }
        }
      } catch (x) {
        pw.perr = x.message;
        if (x.code === 'unauthenticated') { me = null; tab = 'account'; loginErr = x.message; }
      }
    }
    render();
  };
}
// A temporary passcode must be replaced before anything else.
function renderFirstLogin() {
  return `<div class="page"><p>Welcome, ${esc(me.display_name)}. Your passcode is temporary. Choose your own to continue.</p>${section('New passcode', {body: passcodeForm()})}
    <div class="form-actions"><button class="sec" type="button" data-act="logout">Log out</button></div></div>`;
}
function renderAccount() {
  if (me) {
    const canUsers = can(me, 'edit_users') || can(me, 'add_users');
    const usersIcon = '<svg viewBox="0 0 24 24" width="18" height="18" fill="currentColor" aria-hidden="true"><path d="M9 11a4 4 0 1 0 0-8 4 4 0 0 0 0 8zm0 2c-3.3 0-6 1.8-6 4v2h12v-2c0-2.2-2.7-4-6-4zm8-2a3 3 0 1 0 0-6 3 3 0 0 0 0 6zm0 2c-.6 0-1.200.1-1.700.2 1.100.9 1.700 2 1.700 3.300V19h5v-2c0-2-2.200-4-5-4z"/></svg>';
    const row = (tag, attrs, icon, title, sub, end = '<span class="chev">›</span>') => `<${tag} class="menu-row" ${attrs}>${icon ? `<span class="mi">${icon}</span>` : ''}<span class="mt"><b>${title}</b>${sub ? `<span class="mute small">${sub}</span>` : ''}</span>${end}</${tag}>`;
    const on = preselectOn();
    return `<div class="page">${playoAsk()}<div class="group">
      <div class="menu-row profile"><span class="mt"><b>${esc(me.display_name)}</b><span class="mute small">@${esc(me.username)} · ${esc(me.role.replace('_', ' '))}</span></span></div>
      ${canUsers ? row('a', 'href="admin.html"', usersIcon, 'Manage users', me.role === 'super_admin' ? 'Add, edit, deactivate and delete users' : 'Add and update players') : ''}
      ${can(me, 'manage_venues') ? row('button', 'type="button" data-act="venues"', ICON_PIN, 'Venues and courts', 'Locations, courts and court types') : ''}
      ${row('button', `type="button" role="switch" aria-checked="${on}" data-act="prefpre"`, '', 'Pre-select last line-up', 'In a new match', `<span class="switch ${on ? 'on' : ''}" aria-hidden="true"><i></i></span>`)}
      ${playoRow()}
      ${row('button', `type="button" data-act="pwopen" aria-expanded="${!!G('__pw').open}"`, '', 'Change passcode', '')}
      ${G('__pw').open ? passcodeForm() : ''}</div>
      <div class="form-actions"><button class="sec" type="button" data-act="logout">Log out</button></div></div>`;
  }
  return `<div class="page loginbox"><div class="brand"><img src="assets/logo.svg" alt="" width="56" height="56"><h2>Badminton Tracker</h2><p>Scores, standings and stats for your badminton group.</p></div>
    <form id="lf" class="stack">
      <div><label class="lbl" for="lu">Username</label><input type="text" id="lu" autocomplete="username" autocapitalize="none" value="${esc(loginUser)}" required></div>
      <div><label class="lbl" for="lp">Passcode</label>
        <div class="peek"><input type="password" id="lp" inputmode="numeric" autocomplete="current-password" required><button type="button" class="ghost" id="peek" aria-controls="lp" aria-pressed="false">Show</button></div></div>
      <p class="err" role="alert">${esc(loginErr)}</p>
      <button class="pri" type="submit">Log in</button></form>
    <p class="mute small forgot">Forgot your passcode? Ask your admin to reset it.</p>
    <button type="button" class="sec" id="watch">Watch live</button></div>`;
}

function render() {
  // an ended session belongs to My sessions
  if (me && inSession()) { const p = sessionById(openId); if (p && !p.session.is_live && !p.session.is_upcoming) tab = 'mine'; }
  renderNav();
  document.body.classList.toggle('logging-in', !me && tab === 'account');
  document.body.classList.toggle('first-login', !!(me && me.must_change_passcode));
  $('title').textContent = {live: 'Badminton Tracker', mine: 'My sessions', new: 'New session', stats: me ? 'Stats' : 'Badminton Tracker', venues: me ? 'Venues and courts' : 'Log in'}[tab] || (me ? 'Account' : 'Log in');
  document.body.classList.toggle('in-session', inSession());
  document.body.classList.toggle('on-new', tab === 'new');
  setTimeout(() => document.body.classList.toggle('sheet-open', !!document.querySelector('.sheet')), 0);
  // redrawing an open match form must not lose its place
  const scrolled = (document.querySelector('.sheet') || {}).scrollTop;
  $('view').innerHTML = me && me.must_change_passcode ? renderFirstLogin() : inSession() ? renderSession() : tab === 'live' ? renderLive() : tab === 'mine' ? renderMine() : tab === 'new' ? renderNew() : tab === 'venues' && me ? renderVenues() : tab === 'stats' && me ? renderStats() : tab === 'stats' ? renderLive() : renderAccount();
  const sheet = document.querySelector('.sheet'); if (sheet && scrolled) sheet.scrollTop = scrolled;
  if (tab === 'account' && !me) bindLogin();
  if (me && (tab === 'account' || me.must_change_passcode)) bindPasscode();
  if (focusR) {
    const el = document.querySelector(`[data-in="rtitle"][data-g="${focusR}"]`);
    if (el) { el.focus(); el.select(); }
    focusR = null;
  }
  if (focusQ) {
    const el = document.querySelector(`[data-in="q"][data-g="${focusQ}"]`);
    if (el) { el.focus(); el.setSelectionRange(el.value.length, el.value.length); }
    focusQ = null;
  }
  setStatus();
}
function setStatus(msg) {
  const t = msg || '';
  $('status').innerHTML = t ? `${esc(t)} <button class="ghost" id="rf" type="button">Refresh now</button>` : '';
}
$('status').addEventListener('click', async e => {
  if (!e.target.closest('#rf') || busy) return;
  setStatus('Refreshing…');
  try {
    const changed = await refresh({force: true});
    if (changed && canRerender()) render(); else setStatus();
  } catch (x) { setStatus('Offline – retrying…'); }
});
function bindLogin() {
  const f = $('lf'); if (!f) return;
  $('lu').oninput = e => { loginUser = e.target.value; };
  $('peek').onclick = () => { const show = $('lp').type === 'password'; $('lp').type = show ? 'text' : 'password'; $('peek').textContent = show ? 'Hide' : 'Show'; $('peek').setAttribute('aria-pressed', show); };
  $('watch').onclick = async () => { tab = 'live'; loginErr = ''; render(); try { await refresh(); } catch (e) {} render(); };
  f.onsubmit = async e => {
    e.preventDefault();
    try {
      loginUser = $('lu').value.trim();
      me = await login(loginUser, $('lp').value);
      loginErr = ''; loginUser = ''; leaveSession(); tab = 'live';
      await refresh({changed: true});
    } catch (err) { loginErr = err.message; }
    render();
  };
}
