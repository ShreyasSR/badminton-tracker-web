// ---------- actions ----------
async function run(id, fn) {
  const s = G(id); s.err = ''; busy = true;
  try {
    const out = await fn();
    if (out && out.session && out.players) await applySession(out); else await refresh({changed: true});
  }
  catch (e) {
    s.err = e.message;
    if (e.code === 'unauthenticated') { me = null; tab = 'account'; loginErr = e.message; }
    else if (['version_conflict', 'window_expired', 'session_closed', 'not_started'].includes(e.code)) { try { await refresh({changed: true}); } catch (x) {} }
  }
  busy = false;
  render();
  if (s.err) scrollErr(id);
}
const ver = id => sessionById(id).session.version;
async function saveRename(id) {
  const s = G(id);
  if (!s.rtitle.trim() || s.rtitle.trim().length > 60) { s.rerr = INPUT_FIELDS.title; focusR = id; render(); return; }
  busy = true;
  try { const out = await rpc('rename_session', {p_session_id: id, p_title: s.rtitle}); s.rn = false; s.rerr = ''; await applySession(out); }
  catch (e) {
    s.rerr = e.message;
    if (e.code === 'unauthenticated') { me = null; tab = 'account'; loginErr = e.message; }
    else if (['session_closed', 'window_expired', 'forbidden'].includes(e.code)) { try { await refresh({changed: true}); } catch (x) {} }
  }
  busy = false;
  render();
}
function scrollErr(id) { const c = document.querySelector(`[data-card="${id}"] .form-err`); if (c && c.scrollIntoView) c.scrollIntoView({block: 'nearest', behavior: 'smooth'}); }
function paintSeg(id) {
  const s = G(id);
  document.querySelectorAll(`[data-mseg="${id}"] button`).forEach(b => b.classList.toggle('on', b.dataset.s === s.mstatus));
  const box = document.querySelector(`[data-scorebox="${id}"]`); if (box) box.hidden = s.mstatus === 'scheduled';
}
function paintScore(mm) {
  ['a', 'b'].forEach(side => { const el = document.querySelector(`[data-sc="${mm.id}:${side}"]`); if (el) el.textContent = side === 'a' ? mm.score_a : mm.score_b; });
  const rowsEl = document.querySelectorAll(`[data-mrow="${mm.id}"] .side2`);
  if (rowsEl.length === 2) {
    const cls = mm.score_a === mm.score_b ? ['', ''] : (mm.score_a > mm.score_b ? ['win', 'lose'] : ['lose', 'win']);
    rowsEl.forEach((el, i) => { el.classList.remove('win', 'lose'); if (cls[i]) el.classList.add(cls[i]); });
  }
  const btn = document.querySelector(`[data-act="mcomplete"][data-m="${mm.id}"]`);
  if (btn) { const done = canComplete(mm); btn.classList.toggle('pri', done); btn.classList.toggle('sec', !done); }
}
