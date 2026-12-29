$('nav').addEventListener('click', async e => {
  const plus = e.target.closest('[data-add]');
  if (plus) {
    const p = sessionById(plus.dataset.add); if (!p) return;
    const why = addBlock(p);
    if (why) toast(why); else { openMatchForm(p, G(p.session.id)); render(); }
    return;
  }
  const b = e.target.closest('[data-tab]'); if (!b) return;
  leaveSession();
  const again = tab === b.dataset.tab;   // tapping the open tab reloads it
  const opening = b.dataset.tab === 'new' && tab !== 'new';
  if (opening) G('__new').from = tab;
  if (b.dataset.tab !== 'new') leaveNew();
  tab = b.dataset.tab; armed = '';
  if (opening) enterNew();
  render();
  try {
    if (tab === 'live' || tab === 'mine' || tab === 'stats') await refresh({force: again});
    if (tab === 'new') await Promise.all([loadPlayers(), loadRecent()]);
  } catch (x) {}
  render();
});

$('view').addEventListener('input', e => {
  const t = e.target, k = t.dataset.in;
  if (t.dataset.bi !== undefined && t.dataset.bf) { const sb = G(t.dataset.g); if (sb.attEdit) sb.attEdit.batches[+t.dataset.bi][t.dataset.bf] = t.value; return; }
  if (!k) return;
  const s = G(t.dataset.g || '__new');
  if (k.startsWith('nu_')) { if (s.nu) s.nu[k.slice(3)] = t.value; return; }
  s[k] = t.value;
  if (k === 'court') {
    const court = courtsOf(s)[+t.dataset.i || 0], picked = splitCourt(t.value);
    court.name = t.value;
    if (picked) { court.name = t.value = picked.name; court.type = picked.type; const group = t.closest('.field').querySelector('.ctypes'); if (group) paintCourtType(group, court.type); }
    return;
  }
  if (k === 'end' && t.dataset.g === '__new') s.endTouched = true;
  if (k === 'venue') { s.vtouched = true; s.err = ''; showSuggestions(t); const dl = document.getElementById('court-list'); if (dl) dl.innerHTML = courtOptions(t.value); return; }
  if (k === 'start' && !t.dataset.g && !s.endTouched && t.value && !isNaN(new Date(t.value))) {
    const b = new Date(t.value);
    s.end = localInput(new Date(b.getTime() + (s.dur === 'custom' ? 120 : s.dur) * 60000));
    const ei = document.querySelector('[data-in="end"][data-g="__new"]');
    if (ei) { ei.value = s.end; ei.min = localInput(new Date(b.getTime() + 15 * 60000)); ei.max = localInput(new Date(b.getTime() + 210 * 60000)); }
  }
  if (k === 'sa' || k === 'sb') {
    if (+t.value > 30) { t.value = '30'; s[k] = '30'; }
    const over = reachedEnd(+s.sa || 0, +s.sb || 0);
    if (over && s.mstatus !== 'completed') { s.mstatus = 'completed'; s.auto = true; paintSeg(t.dataset.g); }
    else if (!over && s.auto && s.mstatus === 'completed') { s.mstatus = 'live'; s.auto = false; paintSeg(t.dataset.g); }
    paintSave(t.dataset.g);
    return;
  }
  if (k === 'q') { const box = document.querySelector(`[data-res="${t.dataset.g}"]`); if (box) box.innerHTML = resultsHtml(t.dataset.g); }
  if (k === 'fq') { const box = document.querySelector(`[data-fres="${t.dataset.g}"]`); if (box) box.innerHTML = filterListHtml(t.dataset.g); }
});
$('view').addEventListener('keydown', e => {
  if ((e.key === 'Enter' || e.key === ' ') && e.target.dataset && e.target.dataset.act === 'open') { e.preventDefault(); openSession(e.target.dataset.g); return; }
  if (e.target.dataset && e.target.dataset.in === 'rtitle') {
    if (e.key === 'Enter') { e.preventDefault(); saveRename(e.target.dataset.g); return; }
    if (e.key === 'Escape') { const s = G(e.target.dataset.g); s.rn = false; s.rerr = ''; render(); return; }
  }
  if (e.key === 'Enter' && e.target.dataset && e.target.dataset.in === 'q') {
    e.preventDefault();
    const id = e.target.dataset.g, first = searchResults(id)[0];
    if (first) { const s = G(id); s.pick[first.id] = true; s.q = ''; focusQ = id; render(); }
  }
});
$('view').addEventListener('change', e => {
  if (e.target.dataset && e.target.dataset.org) {
    const id = e.target.dataset.org, u = e.target.value;
    if (u) run(id, () => rpc('set_session_organiser', {p_session_id: id, p_user_id: u, p_organiser: true}));
    return;
  }
  if (e.target.dataset && e.target.dataset.pref === 'preselect') { setPreselect(e.target.checked); return; }
  if (e.target.dataset && e.target.dataset.chk === 'open') {
    const sb = G(e.target.dataset.g);
    if (sb.attEdit) { const b = sb.attEdit.batches[+e.target.dataset.bi]; b.open = e.target.checked; if (b.open) b.end = ''; render(); }
    return;
  }
  const k = e.target.dataset && e.target.dataset.in;
  if (k && k.startsWith('nu_')) { const s = G(e.target.dataset.g); if (s.nu) s.nu[k.slice(3)] = e.target.value; return; }
  if (e.target.dataset && e.target.dataset.act === 'tsched') {
    const s = G('__new'); s.sched = e.target.checked;
    if (s.sched && !s.start) { const d = new Date(Date.now() + 36e5); d.setMinutes(0, 0, 0); s.start = localInput(d); }
    if (!s.endTouched) s.end = '';
    render();
  }
});

$('view').addEventListener('click', async e => {
  const pc = e.target.closest('.pcard');
  if (pc && !e.target.closest('[data-act]')) { pc.classList.toggle('open'); return; }
  if (e.target.closest('a[href]')) return;   // a link inside a card is just a link
  const b = e.target.closest('[data-act]'); if (!b || b.dataset.act === 'tsched') return;
  const act = b.dataset.act, id = b.dataset.g, u = b.dataset.u, m = b.dataset.m;
  const key = act + ':' + (m || id || '');
  if (armed && armed !== key) armed = '';
  const confirm2 = () => { if (armed === key) { armed = ''; return true; } armed = key; render(); return false; };
  const s = id ? G(id) : null;
  const p = id && id !== '__new' ? sessionById(id) : null;

  if (act === 'rn_open') { Object.assign(s, {rn: true, rtitle: p.session.title, rerr: ''}); focusR = id; render(); return; }
  if (act === 'rn_cancel') { s.rn = false; s.rerr = ''; render(); return; }
  if (act === 'rn_save') { await saveRename(id); return; }
  if (act === 'wmode') {
    const n = G('__new'), w2 = b.dataset.w;
    n.sched = w2 === 'later'; n.past = w2 === 'past';
    if (w2 === 'later') { const d = new Date(Date.now() + 36e5); d.setMinutes(0, 0, 0); n.start = localInput(d); }
    else if (w2 === 'past') { const d = new Date(Date.now() - 3 * 36e5); d.setMinutes(0, 0, 0); n.start = localInput(d); }
    else n.start = '';
    if (!n.endTouched) n.end = '';
    render(); return;
  }
  if (act === 'dur') { const n = G('__new'); n.dur = b.dataset.n === 'custom' ? 'custom' : +b.dataset.n; n.endTouched = false; render(); return; }
  if (act === 'same') { const n = G('__new'); n.pick = Object.fromEntries(recent.last.map(u => [u.id, true])); n.err = ''; render(); return; }
  if (act === 'rpick') { const n = G('__new'); if (n.pick[u]) delete n.pick[u]; else n.pick[u] = true; n.err = ''; render(); return; }
  if (act === 'vpick' || act === 'vnew') {
    const n = G(b.dataset.g), field = b.closest('.vsearch').querySelector('input');
    n.venue = field.value = b.dataset.v; n.vtouched = true; n.err = '';
    n.vnew = act === 'vnew' ? b.dataset.v : '';
    const dl = document.getElementById('court-list'); if (dl) dl.innerHTML = courtOptions(n.venue);
    const box = b.closest('[data-vsug]'), msg = b.closest('[data-card], #view').querySelector('.err:not([role])');
    if (msg) msg.textContent = '';
    box.innerHTML = '';   // last: this removes the tapped button
    return;
  }
  if (act === 'venues') { await openVenues(); return; }
  if (act === 'vback') { tab = 'account'; render(); return; }
  if (act === 'courtrm') { if (!confirm2()) return; await vRun(u, () => rpc('delete_court', {p_id: u})); return; }
  if (act === 'vmore') {
    busy = true;
    try { await loadMore(); s.err = ''; } catch (x) { setStatus(x.message); }
    busy = false; render(); return;
  }
  if (act === 'sfmt') { statsFmt = b.dataset.f; if (statsFmt !== '2v1' && statsFmt !== '1v2') statsFmtMore = false; render(); return; }
  if (act === 'sday') { const d = b.dataset.d; await setRange(...(statsRange.from === d && statsRange.to === d ? ['', ''] : [d, d])); return; }
  if (act === 'spo') { partnersOpen = !partnersOpen; render(); return; }
  if (act === 'mfclear') { Object.keys(matchFilters).forEach(k => { matchFilters[k] = null; }); render(); return; }
  if (act === 'mmore') { await loadMatches(); return; }
  if (act === 'sall') { rangeOpen = false; await setRange('', ''); return; }
  if (act === 'srange') { rangeOpen = !rangeOpen; render(); return; }
  if (act === 'smore') { statsMore[b.dataset.t] = !statsMore[b.dataset.t]; render(); return; }
  if (act === 'ssort') {
    const sort = statsSort[b.dataset.t], col = b.dataset.c;
    Object.assign(sort, sort.col === col ? {dir: -sort.dir} : {col, dir: -1});
    render(); return;
  }
  if (act === 'logout') { voiceReset(); delete ui['__pw']; att = {}; sigAtt = ''; await logout(); me = null; tab = 'live'; mineList = []; sigMine = ''; try { await refresh(); } catch (x) {} render(); return; }
  if (act === 'open') { await openSession(id); return; }
  if (act === 'cardadd') { const opened = openSession(id); openMatchForm(p, s); render(); await opened; return; }
  if (act === 'prefpre') { setPreselect(!preselectOn()); render(); return; }
  if (act === 'pwopen') { const pw = G('__pw'); pw.open = !pw.open; pw.perr = pw.pok = ''; render(); return; }
  if (act === 'sfmore') { statsFmtMore = !statsFmtMore; if (!statsFmtMore && (statsFmt === '2v1' || statsFmt === '1v2')) statsFmt = 'all'; render(); return; }
  if (act === 'sback') { backToList(); return; }
  if (act === 'cancel') { if (vs && vs.gid === id) voiceReset(); s.mode = null; s.err = ''; s.vnote = null; s.vuse = ''; render(); return; }
  if (act === 'mvoice') { if (vs && vs.gid === id && vs.phase === 'rec') await finishVoice(id); else if (!vs) await startVoice(id); return; }

  if (act === 'mnext') { openMatchForm(p, s, {next: true}); render(); return; }
  if (act === 'savedx') { s.saved = null; render(); return; }
  if (act === 'mresult') {
    const mm = p.matches.find(x => x.id === m);
    openMatchForm(p, s, {sel: selOf(mm.team_a.filter(x => x.user_id), mm.team_b.filter(x => x.user_id))});
    s.editMatch = m; render(); return;
  }
  if (act === 'mpair') { const [x, y] = pairings(pickablePlayers(p, s))[+b.dataset.n]; teamsChanged(s); Object.assign(s, {sel: selOf(x, y), chips: false}); render(); return; }
  if (act === 'slot') { s.slot = u; render(); return; }
  if (act === 'slotx') { s.slot = null; render(); return; }
  if (act === 'swapin') { s.sel[u] = s.sel[s.slot]; delete s.sel[s.slot]; s.slot = null; teamsChanged(s); render(); return; }
  if (act === 'mswitch') { [s.sel[s.slot], s.sel[u]] = [s.sel[u], s.sel[s.slot]]; s.slot = null; teamsChanged(s); render(); return; }
  if (act === 'mswap') {
    const four = pickablePlayers(p, s).filter(x => s.sel[x.user_id]), list = pairings(four);
    const now = lineKey(four.filter(x => s.sel[x.user_id] === 'A'), four.filter(x => s.sel[x.user_id] === 'B'));
    const [a, b] = list[(list.findIndex(([x, y]) => lineKey(x, y) === now) + 1) % 3];
    teamsChanged(s); s.sel = selOf(a, b); render(); return;
  }
  if (act === 'mchips') { s.chips = !s.chips; render(); return; }
  if (act === 'mrem') { s.slot = null; delete s.sel[u]; teamsChanged(s); render(); return; }
  if (act === 'mwin') {
    s.win = b.dataset.side; s.err = '';
    const loser = s.win === 'a' ? s.sb : s.sa, t = targetOf(id);
    const l = loser !== '' && +loser < winnerScore(+loser, t) ? +loser : null;
    [s.sa, s.sb] = l === null ? (s.win === 'a' ? [String(t), ''] : ['', String(t)])
      : (s.win === 'a' ? [String(winnerScore(l, t)), String(l)] : [String(l), String(winnerScore(l, t))]);
    render();
    const pick = document.querySelector(`[data-card="${id}"] .lpick`); if (pick && pick.scrollIntoView) pick.scrollIntoView({block: 'end', behavior: 'smooth'});
    return;
  }
  if (act === 'mloser') {
    const l = +b.dataset.n, w = winnerScore(l, targetOf(id));
    [s.sa, s.sb] = s.win === 'a' ? [String(w), String(l)] : [String(l), String(w)];
    s.err = ''; render(); return;
  }
  if (act === 'mtarget') {
    setTarget(id, +b.dataset.n);
    const loser = s.win === 'a' ? s.sb : s.sa;
    if (loser !== '') { const w = String(winnerScore(+loser, +b.dataset.n)); if (s.win === 'a') s.sa = w; else s.sb = w; }
    else if (s.win === 'a') s.sa = b.dataset.n; else s.sb = b.dataset.n;
    s.more = false; render(); return;
  }
  if (act === 'mmore') { s.more = !s.more; render(); return; }
  if (act === 'mstatus') { s.mstatus = b.dataset.s; s.auto = false; render(); return; }
  if (act === 'mclear') { teamsChanged(s); Object.assign(s, {sel: {}, keep: [], vnote: null, vuse: ''}); render(); return; }
  if (act === 'mrepeat') {
    const src = p.matches.find(x => x.id === m);
    if (!src) return;
    const sel = {};
    src.team_a.forEach(x => { if (x.user_id) sel[x.user_id] = 'A'; }); src.team_b.forEach(x => { if (x.user_id) sel[x.user_id] = 'B'; });
    Object.assign(s, {mode: 'match', editMatch: null, sel, sa: '', sb: '', err: '', mstatus: 'completed', auto: false, keep: Object.keys(sel), vnote: null, vuse: '', win: null, saved: null, chips: false, slot: null, kind: kindOf(sel)});
    render();
    const f = document.querySelector(`[data-card="${id}"] [data-mseg]`); if (f && f.scrollIntoView) f.scrollIntoView({block: 'center', behavior: 'smooth'});
    return;
  }
  if (act === 'editm') {
    const mm = p.matches.find(x => x.id === m);
    const sel = {}; mm.team_a.forEach(x => { if (x.user_id) sel[x.user_id] = 'A'; }); mm.team_b.forEach(x => { if (x.user_id) sel[x.user_id] = 'B'; });
    Object.assign(s, {win: null, saved: null, chips: false, kind: kindOf(sel), mode: 'match', editMatch: m, sel, sa: String(mm.score_a), sb: String(mm.score_b), err: '', mstatus: mm.status || 'completed', auto: false, keep: Object.keys(sel)}); render(); return;
  }
  if (act === 'pick') {
    s.slot = null;
    const c = s.sel[u], other = c === 'A' ? 'B' : 'A', max = places(kindFor(s, pickablePlayers(p, s).length), s.sel);
    if (!c) { if (sideCount(s.sel, 'A') < max.A) s.sel[u] = 'A'; else if (sideCount(s.sel, 'B') < max.B) s.sel[u] = 'B'; else return; }
    else if (sideCount(s.sel, other) < max[other]) s.sel[u] = other;
    else {   // the other side is full: trade places with someone there
      const swap = Object.keys(s.sel).find(k => s.sel[k] === other);
      s.sel[u] = other; s.sel[swap] = c;
    }
    teamsChanged(s); s.chips = true; render(); return;
  }
  if (act === 'mkind') {
    s.kind = b.dataset.v; s.err = ''; s.chips = false;
    const max = places(s.kind, s.sel);
    if (sideCount(s.sel, 'A') > max.A || sideCount(s.sel, 'B') > max.B) { s.sel = {}; teamsChanged(s); }
    render(); return;
  }
  if (act === 'savematch') {
    s.vnote = null; s.vuse = '';
    const a = Object.keys(s.sel).filter(k => s.sel[k] === 'A'), bb = Object.keys(s.sel).filter(k => s.sel[k] === 'B');
    const bad2 = a.length < 1 ? 'Team A needs at least one player.' : bb.length < 1 ? 'Team B needs at least one player. Tap a name in Team A to move them to Team B.' : a.length > 2 ? 'Team A can have at most 2 players.' : bb.length > 2 ? 'Team B can have at most 2 players.' : '';
    const shape = bad2 || shapeProblem(kindFor(s, pickablePlayers(p, s).length), a.length, bb.length);
    if (shape) { s.err = shape; render(); scrollErr(id); return; }
    const st = canChooseState(p, s) ? s.mstatus : 'completed';
    let sa = s.sa === '' ? 0 : +s.sa, sb = s.sb === '' ? 0 : +s.sb;
    if (st === 'scheduled') { sa = 0; sb = 0; }
    const bad = !Number.isInteger(sa) || !Number.isInteger(sb) || sa < 0 || sb < 0 || sa > 30 || sb > 30 || (st === 'completed' && (s.sa === '' || s.sb === '' || (sa === 0 && sb === 0)));
    if (bad) { s.err = INPUT_FIELDS.scores; render(); scrollErr(id); return; }
    const before = new Set(p.matches.map(x => x.id)), editing = !!s.editMatch;
    await run(id, async () => {
      let out;
      if (s.editMatch) out = await rpc('edit_match', {p_match_id: s.editMatch, p_team_a: a, p_team_b: bb, p_score_a: sa, p_score_b: sb, p_expected_version: ver(id), p_status: st});
      else out = await rpc('add_match', {p_session_id: id, p_team_a: a, p_team_b: bb, p_score_a: sa, p_score_b: sb, p_expected_version: ver(id), p_status: st});
      Object.assign(s, {mode: null, editMatch: null, sel: {}, sa: '', sb: '', auto: false, win: null});
      return out;
    });
    const made = !s.err && !editing && sessionById(id) && sessionById(id).matches.find(x => !before.has(x.id));
    if (made) { s.saved = made.id; render(); }
    return;
  }
  if (act === 'mstart') { await run(id, () => rpc('set_match_status', {p_match_id: m, p_status: 'live', p_expected_version: ver(id)})); return; }
  if (act === 'mcomplete') {
    const mm = p.matches.find(x => x.id === m);
    if (mm.score_a === mm.score_b) { s.err = 'Scores must be different to complete the match.'; render(); return; }
    await run(id, () => rpc('set_match_status', {p_match_id: m, p_status: 'completed', p_expected_version: ver(id)})); return;
  }
  if (act === 'sinc' || act === 'sdec') {
    const mm = p.matches.find(x => x.id === m), side = b.dataset.side, key = side === 'a' ? 'score_a' : 'score_b';
    const d = act === 'sinc' ? 1 : -1, old = mm[key], nv = Math.max(0, Math.min(30, old + d));
    if (nv === old) return;
    mm[key] = nv; paintScore(mm);
    try {
      const r = await rpc('adjust_score', {p_match_id: m, p_side: side, p_delta: d});
      mm.score_a = r.score_a; mm.score_b = r.score_b; paintScore(mm); s.err = '';
    } catch (x) {
      mm[key] = old; paintScore(mm); s.err = x.message;
      if (x.code === 'unauthenticated') { me = null; tab = 'account'; loginErr = x.message; }
      else { try { await refresh({changed: true}); } catch (y) {} }
      render();
    }
    return;
  }
  if (act === 'delm') {
    await run(id, () => rpc('delete_match', {p_match_id: m, p_expected_version: ver(id)}));
    if (!s.err) {
      s.undo = m; render();
      setTimeout(() => { if (s.undo === m) { s.undo = null; if (canRerender()) render(); else { const el = document.querySelector(`[data-card="${id}"] .undo`); if (el) el.remove(); } } }, UNDO_MS);
    }
    return;
  }
  if (act === 'undo') { s.undo = null; await run(id, () => rpc('restore_match', {p_match_id: m, p_expected_version: ver(id)})); return; }
  if (act === 'manage') { s.manage = !s.manage; if (!s.manage) { if (s.mode === 'edit' || s.mode === 'history') s.mode = null; s.mfilter = null; s.rn = false; s.attEdit = null; } render(); return; }

  if (act === 'edit') {
    await loadPlayers();
    await loadRecent();
    s.mode = 'edit'; s.title = p.session.title; s.venue = p.session.venue || ''; s.vnew = ''; s.courts = (p.session.courts || []).map(c => ({name: c.name, type: c.type || '', locked: c.locked})); s.lockV = !!p.session.playo && !!p.session.venue; s.pick = {}; s.q = ''; s.err = '';
    s.end = s.endOrig = localInput(new Date(p.session.ends_at));
    p.players.forEach(x => { if (x.user_id) s.pick[x.user_id] = true; });
    render(); return;
  }
  if (act === 'padd') { s.pick[u] = true; s.q = ''; focusQ = id; render(); return; }
  if (act === 'prem') { delete s.pick[u]; render(); return; }
  if (act === 'nuopen') {
    const q = s.q.trim();
    try { if (me.role === 'super_admin' || can(me, 'edit_users')) roleNames = (await rpc('list_roles')).map(r => r.name); } catch (x) { roleNames = ['player']; }
    if (!roleNames.length) roleNames = ['player'];
    let slug = q.toLowerCase().replace(/[^a-z0-9_.-]+/g, '').slice(0, 24);
    if (slug.length < 3) slug = '';
    s.nu = {name: q, username: slug, pass: '', role: 'player', err: ''};
    render(); return;
  }
  if (act === 'nucancel') { s.nu = null; render(); return; }
  if (act === 'nusave') {
    const n = s.nu;
    try {
      const nu = await rpc('create_user', {p_username: n.username.trim(), p_display_name: n.name.trim(), p_passcode: n.pass, p_role: n.role});
      players.push({id: nu.id, display_name: nu.display_name, username: nu.username});
      s.pick[nu.id] = true; s.nu = null; s.q = ''; focusQ = id;
    } catch (x) {
      n.err = x.message;
      if (x.code === 'unauthenticated') { me = null; tab = 'account'; loginErr = x.message; }
    }
    render(); return;
  }
  if (act === 'savesession') {
    s.err = s.venue.trim() !== (p.session.venue || '') ? checkVenue(s) : '';
    if (s.err) { render(); return; }
    await run(id, async () => {
      let v = ver(id);
      const ids = Object.keys(s.pick).filter(k => s.pick[k]);
      const cur = p.players.filter(x => x.user_id).map(x => x.user_id).sort().join();
      const endChanged = s.end && s.end !== s.endOrig;
      const venueChanged = s.venue.trim() !== (p.session.venue || '');
      const courts = s.venue.trim() ? courtList(s) : [];
      const courtChanged = JSON.stringify(courts) !== JSON.stringify((p.session.courts || []).map(c => ({name: c.name, type: c.type || null})));
      if (s.title.trim() !== p.session.title || venueChanged || courtChanged || endChanged) {
        const a2 = {p_session_id: id, p_title: s.title, p_expected_version: v};
        if (venueChanged) a2.p_venue = s.venue;
        if (courtChanged || venueChanged) a2.p_courts = courts;
        if (endChanged) {
          const d = new Date(s.end);
          if (isNaN(d)) throw new AppError('invalid_input', 'ends_at');
          a2.p_ends_at = d.toISOString();
        }
        const r = await rpc('update_session', a2); v = r.session.version;
      }
      if ([...ids].sort().join() !== cur) await rpc('set_session_players', {p_session_id: id, p_player_ids: ids, p_expected_version: v});
      s.mode = null;
    });
    return;
  }
  if (act === 'close') { if (!confirm2()) return; await run(id, () => rpc('close_session', {p_session_id: id, p_expected_version: ver(id)})); return; }
  if (act === 'reopen') { if (!confirm2()) return; await run(id, () => rpc('reopen_session', {p_session_id: id, p_expected_version: ver(id)})); return; }
  if (act === 'delsession') { if (!confirm2()) return; await run(id, async () => {
    await rpc('delete_session', {p_session_id: id});
    live = live.filter(x => x.session.id !== id); mineList = mineList.filter(x => x.session.id !== id); sigLive = sigMine = '';
    leaveSession();
  }); return; }

  if (act === 'attopen') { s.attOpen = !s.attOpen; render(); return; }
  if (act === 'nsh' || act === 'nsu') {
    try { att[id] = await rpc('mark_no_show', {p_session_id: id, p_user_ids: [u], p_value: act === 'nsh'}); s.err = ''; await refresh({changed: true, att: false}); }
    catch (x) { s.err = x.message; if (x.code === 'unauthenticated') { me = null; tab = 'account'; loginErr = x.message; } }
    render(); return;
  }
  if (act === 'cundo') {
    const o = s.out; s.out = null;
    try { att[id] = await rpc('save_presence', {p_session_id: id, p_user_id: o.uid, p_batches: o.batches}); s.err = ''; await refresh({changed: true, att: false}); }
    catch (x) { s.err = x.message; }
    render(); return;
  }
  if (act === 'cin' || act === 'cout' || act === 'ciall') {
    const was = act === 'cout' && att[id].players.find(x => x.user_id === u);
    s.out = null;
    if (was) {
      const o = s.out = {uid: u, name: was.name, batches: was.batches.map(x => ({start: x.start, end: x.end}))};
      setTimeout(() => { if (s.out === o) { s.out = null; const el = document.querySelector(`[data-card="${id}"] .snack`); if (el) el.remove(); } }, UNDO_MS);
    }
    const ids = act === 'ciall' ? att[id].players.filter(x => !x.checked_in && x.user_id).map(x => x.user_id) : [u];
    try { att[id] = await rpc(act === 'cout' ? 'check_out' : 'check_in', {p_session_id: id, p_user_ids: ids}); s.err = ''; await refresh({changed: true, att: false}); }
    catch (x) { s.err = x.message; if (x.code === 'unauthenticated') { me = null; tab = 'account'; loginErr = x.message; } }
    render(); return;
  }
  if (act === 'attedit') {
    const pl = att[id].players.find(x => x.user_id === u);
    s.attEdit = {uid: u, name: pl.name, err: '', batches: pl.batches.map(x => ({start: localInput(new Date(x.start)), end: x.end ? localInput(new Date(x.end)) : '', open: !x.end}))};
    render(); return;
  }
  if (act === 'attcancel') { s.attEdit = null; render(); return; }
  if (act === 'batchadd') { s.attEdit.batches.push({start: localInput(new Date()), end: '', open: true}); render(); return; }
  if (act === 'batchrm') { s.attEdit.batches.splice(+b.dataset.bi, 1); render(); return; }
  if (act === 'attsave') {
    const e2 = s.attEdit; e2.err = '';
    let batches;
    try {
      batches = e2.batches.map(x => {
        const st = new Date(x.start); if (!x.start || isNaN(st)) throw new Error('start');
        let en = null; if (!x.open) { en = new Date(x.end); if (!x.end || isNaN(en)) throw new Error('end'); }
        return {start: st.toISOString(), end: en ? en.toISOString() : null};
      });
    } catch (x) { e2.err = INPUT_FIELDS.batches; render(); return; }
    try { att[id] = await rpc('save_presence', {p_session_id: id, p_user_id: e2.uid, p_batches: batches}); s.attEdit = null; }
    catch (x) { e2.err = x.message; if (x.code === 'unauthenticated') { me = null; tab = 'account'; loginErr = x.message; } }
    render(); return;
  }

  if (act === 'fopen') { s.fo = !s.fo; render(); return; }
  if (act === 'fpane') { s.fp = b.dataset.pane; s.fq = ''; render(); return; }
  if (act === 'fsel') { s.f = {k: s.fp, key: b.dataset.key, label: b.dataset.label}; s.fo = false; render(); return; }
  if (act === 'fclear') { s.f = null; render(); return; }

  if (act === 'hist') {
    if (s.mode === 'history' && !s.mfilter) { s.mode = null; render(); return; }
    Object.assign(s, {mode: 'history', hist: null, ver: null, mfilter: null, err: ''}); render();
    try { s.hist = await rpc('get_session_history', {p_session_id: id}); } catch (x) { s.err = x.message; s.mode = null; }
    render(); return;
  }
  if (act === 'mhist' || act === 'hall') {
    Object.assign(s, {mode: 'history', hist: null, ver: null, mfilter: act === 'mhist' ? m : null, err: ''}); render();
    try { s.hist = await rpc('get_session_history', {p_session_id: id}); } catch (x) { s.err = x.message; s.mode = null; }
    render(); return;
  }
  if (act === 'hview') {
    try { s.ver = await rpc('get_session_version', {p_session_id: id, p_version: +b.dataset.v}); s.err = ''; } catch (x) { s.err = x.message; }
    render(); return;
  }
  if (act === 'hclose') { s.ver = null; render(); return; }

  if (act === 'orgrm') { if (!confirm2()) return; await run(id, () => rpc('set_session_organiser', {p_session_id: id, p_user_id: m, p_organiser: false})); return; }
  if (act === 'pyes' || act === 'pno' || act === 'punlink') {
    if (act === 'punlink' && !confirm2()) return;
    try { me = await rpc('answer_link', {p_app: 'playo', p_accept: act === 'pyes'}); toast(act === 'pyes' ? 'Thanks, your Playo profile is confirmed.' : 'Unlinked.'); } catch (x) { toast(x.message); }
    render(); return;
  }
  if (act === 'ncancel') {
    if (history.state && history.state.n && history.state.pushed) history.back(); else { leaveNew(); await closeNew(G('__new').from); }
    return;
  }
  if (act === 'ctype') { const c = courtsOf(s)[+b.dataset.i]; c.type = c.type === b.dataset.v ? '' : b.dataset.v; paintCourtType(b.parentElement, c.type); return; }
  if (act === 'xadd') { const list = courtsOf(s); if (list.length < MAX_COURTS && list[list.length - 1].name.trim()) list.push({name: '', type: ''}); render(); return; }
  if (act === 'xrm') { courtsOf(s).splice(+b.dataset.i, 1); render(); return; }
  if (act === 'pclear') { const from = G('__new').from; resetNew(); G('__new').from = from; render(); return; }
  if (act === 'plinkgo') { await playoRead(id); return; }
  if (act === 'pimport') { await playoImport(); return; }
  if (act === 'ptake') { const n = G('__new'); n.playo.take = true; playoFill(n); render(); return; }
  if (act === 'popen') { leaveNew(); tab = 'live'; await openSession(u); try { await refresh(); } catch (x) {} render(); return; }
  if (act === 'prefresh') { await playoRefresh(id); return; }
  if (act === 'papply') { await playoApply(id); return; }
  if (act === 'pnew') { try { await playoNewAccount(s.playo, u); if (id === '__new') s.pick[s.playo.links[u]] = true; s.perr = ''; } catch (x) { s.perr = x.message; } render(); return; }
  if (act === 'pcopy') { const t = b.previousElementSibling; try { await navigator.clipboard.writeText(t.value); b.textContent = 'Copied'; } catch (x) { t.select(); b.textContent = 'Select and copy'; } return; }
  if (act === 'create') {
    const n = G('__new'), ids = Object.keys(n.pick).filter(k => n.pick[k]);
    if (ids.length < 2) { n.err = INPUT_FIELDS.players; render(); return; }
    const args = {p_title: n.title, p_player_ids: ids, p_venue: n.venue, p_courts: n.venue.trim() ? courtList(n) : []};
    if (n.sched) {
      const d = new Date(n.start);
      if (!n.start || isNaN(d) || d < Date.now() - 60000 || d > Date.now() + 7 * 864e5) { n.err = INPUT_FIELDS.starts_at; render(); return; }
      args.p_starts_at = d.toISOString();
    }
    if (n.past) {
      const d = new Date(n.start);
      if (!n.start || isNaN(d) || d > Date.now() - 5 * 60000 || d < Date.now() - 365 * 864e5) { n.err = INPUT_FIELDS.starts_at_past; render(); return; }
      args.p_starts_at = d.toISOString();
    }
    const base2 = (n.sched || n.past) ? new Date(n.start) : new Date();
    const endD = new Date(n.end);
    if (!n.end || isNaN(endD) || endD < new Date(base2.getTime() + 14.9 * 60000) || endD > new Date(base2.getTime() + 210.1 * 60000)) { n.err = INPUT_FIELDS.ends_at; render(); return; }
    args.p_ends_at = endD.toISOString();
    n.err = checkVenue(n); if (n.err) { render(); return; }
    args.p_venue = n.venue;
    const linking = n.playo && (!n.playo.game.existing || n.playo.take);
    if (linking) { n.err = playoGate(n.playo, n.pick[me.id]); if (n.err) { render(); return; } }
    busy = true;
    try {
      // warn once about a session at the same place and time; pressing again creates it anyway
      const key = [n.venue, JSON.stringify(args.p_courts), n.sched || n.past ? n.start : 'now', n.end].join('|').toLowerCase();
      if (n.venue.trim() && n.dupKey !== key) {
        const dups = await rpc('find_overlaps', {p_venue: n.venue, p_courts: args.p_courts, p_starts_at: args.p_starts_at || null, p_ends_at: args.p_ends_at});
        n.dupKey = key;
        if (dups.length) { n.dups = dups; busy = false; render(); return; }
      }
      const made = await rpc('create_session', args);
      if (linking) {
        try { await rpc('save_playo', {p_session_id: made.session.id, ...playoSaved(n.playo)}); made.session.playo = true; } catch (x) { toast('The session was created, but not linked to Playo: ' + x.message); }
      }

      const wasPast = !!made.session.backdated;
      resetNew();
      leaveNew(); tab = wasPast ? 'mine' : 'live';
      await refresh({changed: true});
      openId = null; await openSession(made.session.id);
    } catch (x) { n.err = x.message; if (x.code === 'unauthenticated') { me = null; tab = 'account'; } }
    busy = false; render(); return;
  }
});

// ---------- polling ----------
function canRerender() {
  if (tab !== 'live' && tab !== 'mine' && tab !== 'stats') return false;
  const a = document.activeElement;
  if (a && ['INPUT', 'SELECT', 'TEXTAREA'].includes(a.tagName)) return false;
  return !Object.values(ui).some(s => s.mode === 'match' || s.mode === 'edit' || s.mode === 'playo' || s.fo || s.attEdit || s.rn);
}
async function poll() {
  if (document.hidden || busy || (tab !== 'live' && tab !== 'mine' && tab !== 'stats')) return;
  try {
    const changed = await refresh();
    if (changed && canRerender()) render(); else setStatus();
  } catch (e) { setStatus('Offline – retrying…'); }
}

(async () => {
  history.scrollRestoration = 'manual';
  me = await whoami();
  if (location.hash === '#new' && me && can(me, 'add_sessions')) {
    tab = 'new'; G('__new').from = history.state && history.state.from;
    await Promise.all([loadPlayers(), loadRecent()]);
  }
  const linked = location.hash.match(/^#s=([0-9a-f-]{36})$/i);
  if (linked) { openId = linked[1]; tab = history.state && history.state.tab === 'mine' && me ? 'mine' : 'live'; }
  render();
  try { await refresh(); } catch (e) { setStatus('Could not reach the server.'); }
  render();
  if (typeof booted === 'function') booted();
  setInterval(poll, REFRESH_MS);
  document.addEventListener('visibilitychange', () => { if (!document.hidden) poll(); });
})();
