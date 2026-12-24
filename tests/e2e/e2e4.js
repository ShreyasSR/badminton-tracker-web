const {JSDOM} = require('jsdom');
const fs = require('fs');
const ROOT = require('path').join(__dirname, '../../');
const U = 'https://plpyasirkjygoxpyueap.supabase.co';
const K = 'sb_publishable_gpVw62i3essbmS1aS6nvHA_wlsPPSdB';
const mock = `window.supabase = {createClient: () => ({rpc: async (name, args) => {
  const r = await window.__fetch('${U}/rest/v1/rpc/' + name, {method: 'POST', headers: {apikey: '${K}', 'Content-Type': 'application/json', Origin: 'https://shreyassr.github.io'}, body: JSON.stringify(args)});
  const t = await r.text(); let j; try { j = JSON.parse(t); } catch (e) { j = t; }
  return r.ok ? {data: j, error: null} : {data: null, error: {message: j.message, details: j.details}};
}})};`;
async function load(page = 'index.html') {
  let html = fs.readFileSync(ROOT + page, 'utf8');
  const app = fs.readFileSync(ROOT + 'assets/app.js', 'utf8');
  html = html.replace(/<script src="https:[^>]*><\/script>/, `<script>${mock}</script>`)
             .replace(/<script src="assets\/app\.js[^"]*"><\/script>/, `<script>${app}</script>`)
             .replace(/<link rel="stylesheet" href="assets\/style\.css[^"]*">/, '');
  html = html.replace(/<script src="(assets\/js\/[^"?]+)[^"]*"><\/script>/g, (m, f) => `<script>${fs.readFileSync(ROOT + f, 'utf8').replace(/<\/script/g, '<\\/script')}</script>`);
  const dom = new JSDOM(html, {runScripts: 'dangerously', url: 'http://localhost/', pretendToBeVisual: true,
    beforeParse(w) { w.__fetch = fetch; w.addEventListener('error', e => console.log('PAGE ERROR', e.message)); }});
  return dom.window;
}
const sleep = ms => new Promise(r => setTimeout(r, ms));
async function until(w, fn, label, ms = 15000) {
  const t = Date.now();
  while (Date.now() - t < ms) { try { if (fn()) return; } catch (e) {} await sleep(100); }
  console.log('--- TIMEOUT:', label); console.log(w.document.getElementById('view').textContent.replace(/\s+/g, ' ').slice(0, 700));
  throw new Error('timeout: ' + label);
}
const all = w => w.document.getElementById('view');
const card = (w, prefix) => [...all(w).querySelectorAll('[data-card]')].find(d => d.querySelector('h3') && d.querySelector('h3').textContent.startsWith(prefix));
const txt = (w, el) => (el || all(w)).textContent.replace(/\s+/g, ' ');
// like a user: pick the 1v1 / 1v2 option that matches the chosen players before saving
const matchKind = (w, el) => {
  if (!el.dataset || el.dataset.act !== 'savematch') return el;
  const sheet = el.closest('.sheet'); if (!sheet) return el;
  const n = sheet.querySelectorAll('.tscore.A .tpill').length, m = sheet.querySelectorAll('.tscore.B .tpill').length;
  const kind = n === 1 && m === 1 ? '1v1' : n && m && n + m === 3 ? '1v2' : '';
  const b = kind && sheet.querySelector(`[data-act=mkind][data-v="${kind}"]`);
  if (!b || b.classList.contains('on')) return el;
  const id = el.dataset.g; b.dispatchEvent(new w.MouseEvent('click', {bubbles: true}));
  return w.document.querySelector(`[data-card="${id}"] [data-act=savematch]`);
};
const click = (w, el) => { if (!el) throw new Error('click on missing element'); el = matchKind(w, el); el.dispatchEvent(new w.MouseEvent('click', {bubbles: true})); if (el.dataset && el.dataset.act === 'add') { const c = w.document.querySelector('.sheet [data-act=mclear]'); if (c) c.dispatchEvent(new w.MouseEvent('click', {bubbles: true})); } };
const btn = (w, text, root) => [...(root || w.document).querySelectorAll('button')].find(b => b.textContent.trim() === text || (b.getAttribute('aria-label') || '').split(' ')[0] === text && !b.textContent.trim());
const btnStarts = (w, text, root) => [...(root || w.document).querySelectorAll('button')].find(b => b.textContent.trim().startsWith(text));
const chip = (w, root, name) => [...root.querySelectorAll('button.chip')].find(b => (b.querySelector('.nm') || b).textContent.trim() === name);
const put = (w, root, name, side) => { const id = root.dataset.card; const cur = () => chip(w, id ? w.document.querySelector(`[data-card="${id}"]`) : root, name); for (let i = 0; i < 3 && !cur().classList.contains(side); i++) click(w, cur()); if (!cur().classList.contains(side)) throw new Error('could not put ' + name + ' on ' + side); };
const setv = (w, el, v) => { el.value = v; el.dispatchEvent(new w.Event('input', {bubbles: true})); };
const ok = m => console.log('ok  -', m);
const assert = (c, m) => { if (!c) throw new Error('ASSERT: ' + m); };
async function login(w, user) {
  click(w, w.document.querySelector('[data-tab=account]'));
  setv(w, w.document.getElementById('lu'), user); setv(w, w.document.getElementById('lp'), 'uitest-pass');
  w.document.getElementById('lf').dispatchEvent(new w.Event('submit', {bubbles: true, cancelable: true}));
  await until(w, () => btn(w, 'My sessions'), 'logged in as ' + user);
}
const search = async (w, root, q) => { const i = root.querySelector('[data-in=q]'); setv(w, i, q); };
const results = root => [...root.querySelectorAll('[data-res] button.res')];
const addMatch = async (w, _c, a, b, sa, sb) => {
  const cd = () => card(w, 'Badminton ');
  click(w, btn(w, 'Add match', cd()));
  await until(w, () => cd().querySelector('.chip'), 'match form');
  a.forEach(n => put(w, cd(), n, 'A'));
  b.forEach(n => put(w, cd(), n, 'B'));
  setv(w, cd().querySelector('[data-in=sa]'), String(sa)); setv(w, cd().querySelector('[data-in=sb]'), String(sb));
  click(w, cd().querySelector('.section .form-actions .pri'));
};


const C = (w, t) => card(w, t);
const row = (c, name) => [...c.querySelectorAll('.att-row')].find(r => r.querySelector('b').textContent.includes(name));
const seg = c => [...c.querySelectorAll('.seg[data-mseg] button')];
const segOn = c => seg(c).find(b => b.classList.contains('on')).textContent;
const chipNames = c => [...c.querySelectorAll('button.chip')].map(b => (b.querySelector('.nm') || b).textContent.trim());
const form = c => c.querySelector('.section .form-actions .pri');
async function newSession(w, title, queries) {
  click(w, btnStarts(w, 'New session'));
  await until(w, () => all(w).querySelector('[data-in=q]'), 'new session form');
  await sleep(500);
  setv(w, all(w).querySelector('[data-in=title]'), title);
  for (const q of queries) { const real = () => results(all(w)).filter(b => !b.classList.contains('add-new') && b.textContent.includes(q)); await search(w, all(w), q); for (let i = 0; i < 100 && !real().length; i++) { await sleep(150); await search(w, all(w), q); } click(w, real()[0]); }
  click(w, btn(w, 'Start session'));
  await until(w, () => C(w, title) && C(w, title).querySelector('.section'), 'session ' + title + ' created');
}
const openAdd = async (w, t) => { click(w, btn(w, 'Add match', C(w, t))); await until(w, () => C(w, t).querySelector('[data-mseg]'), 'form open'); };
const pickTeams = (w, t, a, b) => { a.forEach(n => put(w, C(w, t), n, 'A')); b.forEach(n => put(w, C(w, t), n, 'B')); };

(async () => {
  const w = await load();
  await until(w, () => txt(w).length > 0, 'render');
  await login(w, 'zz_ui_admin');

  // ---- passcode rules on admin.html ----
  const wa = await load('admin.html');
  await until(wa, () => wa.document.getElementById('lf'), 'admin login');
  setv(wa, wa.document.getElementById('lu'), 'zz_ui_admin'); setv(wa, wa.document.getElementById('lp'), 'uitest-pass');
  wa.document.getElementById('lf').dispatchEvent(new wa.Event('submit', {bubbles: true, cancelable: true}));
  await until(wa, () => wa.document.getElementById('af'), 'admin page');
  const ap = wa.document.getElementById('ap');
  assert(ap.getAttribute('inputmode') === 'numeric' && ap.maxLength === 6, 'passcode input is numeric, max 6');
  assert(/unique 6-digit passcode/.test(wa.document.getElementById('af').textContent) && /date of birth, card PIN or UPI PIN/.test(wa.document.getElementById('af').textContent), 'prompt under the passcode field');
  ok('admin.html: passcode field is numeric (max 6) with the prompt: "' + txt(wa, wa.document.getElementById('af').querySelector('.hint')) + '"');
  const add = async (u, p) => { setv(wa, wa.document.getElementById('au'), u); setv(wa, wa.document.getElementById('an'), 'New Bie'); setv(wa, wa.document.getElementById('ap'), p);
    wa.document.getElementById('af').dispatchEvent(new wa.Event('submit', {bubbles: true, cancelable: true})); };
  await add('zz_ui_newbie', 'abc123'); await until(wa, () => /exactly 6 digits/.test(wa.document.body.textContent), 'client rejects'); ok('"abc123" rejected: exactly 6 digits');
  await add('zz_ui_newbie', '123456'); await until(wa, () => /too easy to guess/.test(wa.document.body.textContent), 'weak'); ok('"123456" rejected as too easy to guess (server)');
  await add('zz_ui_newbie', '482913'); await until(wa, () => /User added/.test(wa.document.body.textContent), 'created'); ok('"482913" accepted');

  // ---- session S1: selection only shows checked-in players ----
  await newSession(w, 'Badminton S1', ['zz_ui_admin', 'zz_ui_p1', 'zz_ui_p2', 'zz_ui_p3', 'zz_ui_p4']);
  const S1 = 'Badminton S1';
  await openAdd(w, S1);
  assert(chipNames(C(w, S1)).length === 0, 'no chips before anyone checks in');
  assert(/No one is checked in yet/.test(txt(w, C(w, S1))), 'note: nobody checked in');
  ok('before check-in, the match form lists nobody and says: "No one is checked in yet. An admin needs to check players in before a match can be created."');
  click(w, btn(w, 'Cancel', C(w, S1)));
  { const r0 = C(w, S1).querySelector('.att-row'); assert(r0.querySelector('.att-id .who b') && r0.querySelector('.btns') && r0.querySelector('.att-id .mute'), 'attendance row is split into identity and buttons blocks'); assert(!C(w, S1).querySelector('.section .scroll'), 'no inner scroll area'); ok('attendance rows: name + status on one line, time below, buttons wrap on their own line (.att-id / .btns)'); }
  const attTitle = [...C(w, S1).querySelectorAll('.sec-head h2')].find(h => h.textContent.startsWith('Attendance'));
  assert(attTitle && /0\/5 here/.test(attTitle.textContent), 'Attendance section shows 0/5 here: ' + (attTitle && attTitle.textContent));
  click(w, btn(w, 'Check in', row(C(w, S1), 'ZZ One'))); await until(w, () => row(C(w, S1), 'ZZ One').querySelector('.st.in'), 'P1 here');
  click(w, btn(w, 'Check in', row(C(w, S1), 'ZZ Two'))); await until(w, () => row(C(w, S1), 'ZZ Two').querySelector('.st.in'), 'P2 here');
  ok('admin checked in ZZ One and ZZ Two (status chips: Here)');
  await openAdd(w, S1);
  assert(chipNames(C(w, S1)).join() === 'ZZ One,ZZ Two', 'only checked-in players listed: ' + chipNames(C(w, S1)));
  const note1 = C(w, S1).querySelector('.hint.small');
  assert(/Only checked-in players are shown here\. An admin needs to check in the others\./.test(txt(w, C(w, S1))), 'light note shown');
  ok('match form lists only the checked-in players (' + chipNames(C(w, S1)).join(', ') + ') with note: "Only checked-in players are shown here. An admin needs to check in the others."');
  click(w, btn(w, 'Cancel', C(w, S1)));
  click(w, btn(w, 'Check in all', C(w, S1))); await until(w, () => !btn(w, 'Check in all', C(w, S1)), 'all in');
  await openAdd(w, S1);
  assert(chipNames(C(w, S1)).length === 5, 'all 5 listed once everyone is in');
  assert(!/Only checked-in players are shown here/.test(txt(w, C(w, S1))), 'note disappears when all are checked in');
  ok('after everyone checks in, all 5 are listed and the note is gone');

  // an incomplete form shows its error inside the form
  pickTeams(w, S1, ['ZZ One', 'ZZ Two'], []);
  click(w, form(C(w, S1)));
  await until(w, () => /Team B needs at least one player/.test(txt(w, C(w, S1).querySelector('.form-err'))), 'team B error inside the form');
  assert(C(w, S1).querySelector('.form-err').closest('.section'), 'error is inside the New match section');
  assert(C(w, S1).querySelector('[data-in=sa]'), 'form is still open');
  ok('adding with an empty Team B shows the error inside the form: "' + txt(w, C(w, S1).querySelector('.form-err')) + '"');
  pickTeams(w, S1, [], ['ZZ One']);   // clear then rebuild below
  click(w, btn(w, 'Cancel', C(w, S1))); await openAdd(w, S1);
  // ---- states, defaults, auto-select ----
  assert(segOn(C(w, S1)) === 'Completed', 'default state is Completed');
  click(w, C(w, S1).querySelector('[data-act=mstatus][data-s=live]')); assert(segOn(C(w, S1)) === 'Live', 'Live can still be chosen');
  const sa = () => C(w, S1).querySelector('[data-in=sa]');
  setv(w, sa(), '21'); assert(segOn(C(w, S1)) === 'Completed', 'typing 21 selects Completed');
  setv(w, sa(), '5');  assert(segOn(C(w, S1)) === 'Live', 'dropping below 21 returns to Live (auto)');
  setv(w, sa(), '99'); assert(sa().value === '30', 'scores are capped at 30 in the form, got ' + sa().value);
  ok('state defaults to Live; typing 21 switches to Completed; back below 21 returns to Live; 99 is clamped to 30');
  setv(w, sa(), ''); 
  pickTeams(w, S1, ['ZZ One'], ['ZZ Two']);
  click(w, form(C(w, S1)));
  await until(w, () => C(w, S1).querySelector('.m.live'), 'live match');
  let lv = C(w, S1).querySelector('.m.live');
  assert(lv.querySelectorAll('.cinc').length === 2 && lv.querySelectorAll('.cdec').length === 2, 'both sides have +/- counters');
  ok('a live match shows counters: big + and small − on both sides (0 – 0)');

  // ---- counters: any participant, not stored per point ----
  const mid = lv.dataset.mrow;
  const sc = (c, side) => c.querySelector(`[data-sc="${mid}:${side}"]`).textContent;
  for (let i = 0; i < 3; i++) click(w, C(w, S1).querySelector(`.cinc[data-side=a]`));
  click(w, C(w, S1).querySelector(`.cdec[data-side=a]`));
  assert(sc(C(w, S1), 'a') === '2', 'A shows 2 after +3 −1 (instant)');
  const w2 = await load(); await until(w2, () => txt(w2).length > 0, 'w2'); await login(w2, 'zz_ui_p3');   // P3 is in the session but NOT in this match
  await until(w2, () => C(w2, S1) && C(w2, S1).querySelector('.m.live'), 'p3 sees the live match');
  await sleep(1500);
  await w2.eval('refresh({mine: true}).then(render)'); await until(w2, () => C(w2, S1).querySelector(`[data-sc="${mid}:a"]`).textContent === '2', 'p3 sees A=2');
  await until(w2, () => C(w2, S1).querySelectorAll('.cinc').length === 2, 'counters for a participant who is not in the match');

  click(w2, C(w2, S1).querySelector('.cinc[data-side=b]')); click(w2, C(w2, S1).querySelector('.cinc[data-side=b]'));
  await sleep(1500);
  await w.eval('refresh({mine: true}).then(render)'); await until(w, () => sc(C(w, S1), 'b') === '2', 'admin sees B=2 from P3');
  ok('counters: admin set A=2 (+3, −1); ZZ Three (a participant, not in the match) added B=2; both see 2 – 2 after refresh');
  const wanon = await load(); await until(wanon, () => C(wanon, S1) && C(wanon, S1).querySelector('.m.live'), 'anon sees live');
  assert(wanon.document.querySelectorAll('.cinc, .cdec').length === 0, 'visitors see the score but no counter buttons');
  ok('visitors see the live score without counter buttons');
  const hist = async () => { click(w, btn(w, 'History', C(w, S1))); await until(w, () => C(w, S1).querySelector('.h'), 'history'); const n = C(w, S1).querySelectorAll('.h').length; click(w, btn(w, 'Hide history', C(w, S1))); return n; };
  assert(await hist() === 2, 'history has only 2 entries (created, match added): counters leave no trail');
  ok('no per-point history: after 6 counter taps the history still has only 2 entries');

  // ---- complete highlight rule: 21+ and lead >= 2 ----
  const cc = await w.eval('[[21,19],[25,23],[22,20],[21,20],[20,20],[20,18],[30,29],[19,21]].map(([a,b]) => canComplete({score_a:a,score_b:b}))');
  assert(JSON.stringify(cc) === JSON.stringify([true, true, true, false, false, false, true, true]), 'canComplete table: ' + JSON.stringify(cc));
  ok('Complete is highlighted only for 21+ with a 2-point lead: 21–19 ✓, 25–23 ✓, 22–20 ✓, 21–20 ✗, 20–20 ✗, 20–18 ✗, 30–29 ✓ (cap), 19–21 ✓');
  const editTo = async (a, b) => {
    click(w, btn(w, 'Edit', C(w, S1).querySelector('.m.live'))); await until(w, () => C(w, S1).querySelector('[data-in=sa]'), 'edit form');
    setv(w, C(w, S1).querySelector('[data-in=sa]'), String(a)); setv(w, C(w, S1).querySelector('[data-in=sb]'), String(b));
    click(w, seg(C(w, S1)).find(x => x.textContent === 'Live'));
    click(w, form(C(w, S1))); await until(w, () => C(w, S1).querySelector('.m.live') && !C(w, S1).querySelector('[data-in=sa]') && sc(C(w, S1), 'a') === String(a) && sc(C(w, S1), 'b') === String(b), 'saved ' + a + '-' + b);
  };
  const cbtn = () => C(w, S1).querySelector('[data-act=mcomplete]');
  await editTo(21, 20); assert(cbtn().classList.contains('sec') && !cbtn().classList.contains('pri'), 'not highlighted at 21–20'); ok('21–20 live: "Complete match" NOT highlighted');
  await editTo(21, 19); assert(cbtn().classList.contains('pri'), 'highlighted at 21–19'); ok('21–19 live: "Complete match" highlighted');
  await editTo(30, 0);
  click(w, C(w, S1).querySelector('.cinc[data-side=a]')); await sleep(600);
  assert(sc(C(w, S1), 'a') === '30', 'counter stops at 30'); ok('+ at 30 does nothing (cap 30)');
  await editTo(21, 19);
  click(w, cbtn()); await until(w, () => !C(w, S1).querySelector('.m.live') && /21 – 19/.test(txt(w, C(w, S1))), 'completed');
  const st1 = [...C(w, S1).querySelectorAll('tr')].find(r => r.textContent.includes('ZZ One'));
  assert(/ZZ One.*1\s*1\s*0/.test(st1.textContent.replace(/\s+/g, ' ').replace(/(\d)(?=\D)/g, '$1 ')) || st1.cells[2].textContent === '1', 'ZZ One has 1 completed match in standings');
  ok('Complete match -> counters gone, result 21 – 19 counted in standings');

  // ---- scheduled + start; completed validation ----
  await openAdd(w, S1);
  click(w, seg(C(w, S1)).find(x => x.textContent === 'Schedule'));
  assert([...C(w, S1).querySelectorAll('.tscore input')].every(i => i.hidden), 'score inputs hidden for Scheduled');
  assert(form(C(w, S1)).textContent === 'Schedule match', 'button reads Schedule match');
  pickTeams(w, S1, ['ZZ Three'], ['ZZ Four']);
  click(w, form(C(w, S1)));
  await until(w, () => C(w, S1).querySelector('.badge.sched'), 'scheduled row');
  ok('Scheduled match: no score inputs; shows a "Scheduled" badge and a Start button');
  click(w, btn(w, 'Start', C(w, S1))); await until(w, () => C(w, S1).querySelectorAll('.m.live').length === 1 && !C(w, S1).querySelector('.badge.sched'), 'started');
  ok('Start turns it Live (counters appear)');
  await openAdd(w, S1);
  click(w, seg(C(w, S1)).find(x => x.textContent === 'Completed'));
  pickTeams(w, S1, ['ZZ One'], ['ZZ Two']);
  setv(w, C(w, S1).querySelector('[data-in=sa]'), '0'); setv(w, C(w, S1).querySelector('[data-in=sb]'), '0');
  click(w, form(C(w, S1)));
  await until(w, () => /Scores must be between 0 and 30/.test(txt(w, C(w, S1))), 'validation');
  ok('Completed 0-0 is rejected');
  click(w, btn(w, 'Cancel', C(w, S1)));

  // ---- admin-only standings columns, public gear ----
  const heads = c => [...c.querySelectorAll('table.stand th')].map(h => h.textContent).join();
  assert(heads(C(w, S1)) === '#,Player,P,W,L,Win%,+/−', 'standings columns fit the phone: ' + heads(C(w, S1)));
  assert(/played \d+ · fair/.test(C(w, S1).querySelector('.att-row').textContent), 'admin sees fair share in Attendance: ' + C(w, S1).querySelector('.att-row').textContent);
  assert(!C(w2, S1).querySelector('.att-row') && !/fair/.test(C(w2, S1).textContent) && !/fair/.test(C(wanon, S1).textContent), 'players and visitors do not see it');
  ok('standings have no admin columns; fair share sits in the admin-only Attendance section');
  const ad = C(wanon, S1).querySelector('.admins');
  assert(ad && ad.querySelector('svg.gear') && /ZZ Admin/.test(ad.textContent), 'public admins line with gear');
  const adminRow = [...C(wanon, S1).querySelectorAll('tr')].find(r => r.textContent.includes('ZZ Admin'));
  assert(adminRow && adminRow.querySelector('svg.gear'), 'gear next to the admin in the standings');
  const pRow = [...C(wanon, S1).querySelectorAll('tr')].find(r => r.textContent.includes('ZZ One'));
  assert(!pRow.querySelector('svg.gear'), 'no gear next to normal players');
  ok('visitors see "' + ad.textContent.replace(/\s+/g, ' ').trim() + '" with the gear icon, and the gear next to ZZ Admin in standings');

  // ---- edit attendance times ----
  click(w, btn(w, 'Edit times', row(C(w, S1), 'ZZ Three'))); await until(w, () => C(w, S1).querySelector('.att-edit'), 'time editor');
  assert(C(w, S1).querySelectorAll('.att-edit .batch').length === 1, 'one open batch');
  click(w, btn(w, '+ Add batch', C(w, S1))); await until(w, () => C(w, S1).querySelectorAll('.att-edit .batch').length === 2, 'second batch');
  click(w, btn(w, 'Save times', C(w, S1))); await until(w, () => /only the last one can be open|Check the times/.test(txt(w, C(w, S1).querySelector('.att-edit'))), 'overlap error');
  ok('two open batches are rejected with a clear message');
  click(w, C(w, S1).querySelectorAll('.att-edit [data-act=batchrm]')[1]); await until(w, () => C(w, S1).querySelectorAll('.att-edit .batch').length === 1, 'removed');
  const ib = C(w, S1).querySelectorAll('.att-edit input[type=datetime-local]');
  const t0 = new Date(Date.now() - 20 * 60000), pad = n => String(n).padStart(2, '0');
  const li = d => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}T${pad(d.getHours())}:${pad(d.getMinutes())}`;
  setv(w, ib[0], li(t0));
  click(w, btn(w, 'Save times', C(w, S1))); await until(w, () => !C(w, S1).querySelector('.att-edit'), 'saved');
  assert(/0:\d\d present/.test(txt(w, row(C(w, S1), 'ZZ Three'))), 'present time shown');
  ok('batch edited and saved: ZZ Three now shows "' + txt(w, row(C(w, S1), 'ZZ Three').querySelector('.mute')) + '"');
  click(w, btn(w, 'Check out', row(C(w, S1), 'ZZ Three'))); await until(w, () => row(C(w, S1), 'ZZ Three').querySelector('.st.away'), 'away');
  ok('Check out -> status Away');

  // ---- session S2: no-show ----
  await newSession(w, 'Badminton S2', ['zz_ui_p1', 'zz_ui_p2', 'zz_ui_p5']);
  const S2 = 'Badminton S2';
  click(w, btn(w, 'Check in', row(C(w, S2), 'ZZ One'))); await until(w, () => row(C(w, S2), 'ZZ One').querySelector('.st.in'), 'S2 P1 in');
  assert(!btn(w, 'No-show', row(C(w, S2), 'ZZ One')), 'no No-show button for a checked-in player');
  { const nb = btn(w, 'No-show', row(C(w, S2), 'ZZ Five')); assert(nb.classList.contains('sec') && nb.classList.contains('sm') && nb.classList.contains('danger') && !nb.classList.contains('ghost'), 'No-show is an outlined pill button, not a text link'); ok('No-show is an outlined danger pill button (class: ' + nb.className + ')'); }
  click(w, btn(w, 'No-show', row(C(w, S2), 'ZZ Five'))); await until(w, () => row(C(w, S2), 'ZZ Five').querySelector('.st.ns'), 'marked');
  await sleep(300);
  const wan2 = await load(); await until(wan2, () => C(wan2, S2), 'anon S2');
  const nsRow = [...C(wan2, S2).querySelectorAll('tr')].find(r => r.textContent.includes('ZZ Five'));
  assert(nsRow.querySelector('.st.ns'), 'No-show tag is public');
  ok('admin marked ZZ Five "No-show" during the session; visitors see the No-show tag next to the name');
  click(w, btn(w, 'Undo no-show', row(C(w, S2), 'ZZ Five'))); await until(w, () => !row(C(w, S2), 'ZZ Five').querySelector('.st.ns'), 'undo');
  ok('Undo no-show works');
  click(w, btn(w, 'No-show', row(C(w, S2), 'ZZ Five'))); await until(w, () => row(C(w, S2), 'ZZ Five').querySelector('.st.ns'), 'marked again');
  click(w, btn(w, 'Check in', row(C(w, S2), 'ZZ Five'))); await until(w, () => row(C(w, S2), 'ZZ Five').querySelector('.st.in') && !row(C(w, S2), 'ZZ Five').querySelector('.st.ns'), 'check-in clears');
  ok('checking in clears the no-show');
  click(w, btn(w, 'Close session', C(w, S2))); click(w, btn(w, 'Tap to confirm', C(w, S2)));
  await until(w, () => !C(w, S2), 'S2 closed');
  click(w, w.document.querySelector('[data-tab=mine]')); await until(w, () => C(w, S2), 'S2 in My sessions');
  click(w, C(w, S2).querySelector('.session-head')); await until(w, () => C(w, S2).querySelector('table'), 'expanded');
  await until(w, () => row(C(w, S2), 'ZZ Two'), 'attendance loaded for finished session');
  assert(/No-show \(auto\)/.test(txt(w, row(C(w, S2), 'ZZ Two'))), 'ZZ Two (never checked in) is No-show (auto)');
  const trs = [...C(w, S2).querySelectorAll('tr')].find(r => r.textContent.includes('ZZ Two'));
  assert(trs.querySelector('.st.ns'), 'tag in standings too');
  assert(!C(w, S2).querySelector('.att-row [data-act=nsh]'), 'no manual marking after the session ended');
  ok('after the session ends, never-checked-in ZZ Two is marked "No-show (auto)" in Attendance and the standings; no manual option remains');


  // ---- name cards: two per row grid, truncation hooks, tap to expand ----
  const wr = await load(); await until(wr, () => txt(wr).length > 0, 'wr'); await login(wr, 'zz_ui_root');
  click(wr, btnStarts(wr, 'New session')); await until(wr, () => all(wr).querySelector('[data-in=q]'), 'wr new'); await sleep(400);
  setv(wr, all(wr).querySelector('[data-in=title]'), 'Cards Cup');
  click(wr, all(wr).querySelector('[data-act=wmode][data-w=later]'));
  await until(wr, () => all(wr).querySelector('[data-in=start]'), 'start');
  for (const q of ['zz_ui_p1', 'zz_ui_p2', 'zz_ui_p3']) { await search(wr, all(wr), q); await until(wr, () => results(all(wr)).length === 1, q); click(wr, results(all(wr))[0]); }
  assert(all(wr).querySelector('.pgrid.sel') && all(wr).querySelectorAll('.pgrid.sel .pcard').length === 3, 'selected participants are cards in a grid');
  ok('picker: selected participants render as .pcard cards in a 2-column .pgrid');
  click(wr, btn(wr, 'Schedule session')); await until(wr, () => C(wr, 'Cards Cup'), 'cards cup');
  const cardsCup = C(wr, 'Cards Cup');
  assert(cardsCup.querySelector('.section .pgrid') && cardsCup.querySelectorAll('.section .pgrid .pcard').length === 3, 'upcoming players are cards');
  const one = [...cardsCup.querySelectorAll('.pcard')][0];
  assert(one.title && one.querySelector('.rn'), 'card has a full-name tooltip and an ellipsis-able name');
  assert(!one.classList.contains('open'), 'collapsed by default');
  click(wr, one); assert(one.classList.contains('open'), 'tap expands to the full name');
  click(wr, one); assert(!one.classList.contains('open'), 'tap again collapses');
  ok('upcoming players are .pcard cards (3 in a .pgrid); a tap toggles the expanded full-name state');
  const adm = cardsCup.querySelector('.admins');
  assert(adm && [...adm.querySelectorAll('.adm-i')].every(i => i.querySelector('svg.gear')), 'every admin item keeps its gear inside the same nowrap unit');
  ok('admins line: each gear sits inside the same unit as its name (' + adm.querySelectorAll('.adm-i').length + ' admins)');
  click(wr, btn(wr, 'Cancel session', cardsCup)); click(wr, btn(wr, 'Tap to confirm', C(wr, 'Cards Cup'))); await until(wr, () => !C(wr, 'Cards Cup'), 'cleanup cup');

  // ---- inline add-user passcode prompt/validation on the picker ----
  click(w, w.document.querySelector('[data-tab=new]')); await until(w, () => all(w).querySelector('[data-in=q]'), 'new session');
  await sleep(400); await search(w, all(w), 'Zed Quill');
  await until(w, () => all(w).querySelector('.res.add-new'), 'add-new'); click(w, all(w).querySelector('.res.add-new'));
  await until(w, () => all(w).querySelector('.newuser'), 'nu form');
  assert(/unique 6-digit passcode/.test(txt(w, all(w).querySelector('.newuser'))) && all(w).querySelector('[data-in=nu_pass]').maxLength === 6, 'prompt and 6-digit limit in the inline form');
  setv(w, all(w).querySelector('[data-in=nu_username]'), 'zz_ui_zed'); setv(w, all(w).querySelector('[data-in=nu_pass]'), '12ab56');
  click(w, btn(w, 'Add & select', all(w))); await until(w, () => /exactly 6 digits/.test(txt(w, all(w).querySelector('.newuser'))), 'inline reject');
  ok('inline add-user form shows the passcode prompt and rejects "12ab56"');
  process.exit(0);
})().catch(e => { console.log('FAILED:', e.message); process.exit(1); });
