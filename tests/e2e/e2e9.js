const enter = require('./enter');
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
const card = (w, prefix) => enter(w, d => d.querySelector('h3') && d.querySelector('h3').textContent.startsWith(prefix));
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
const click = (w, el) => { if (!el) throw new Error('click on missing element'); if (el.dataset && el.dataset.act === 'slot') { el.dispatchEvent(new w.MouseEvent('click', {bubbles: true})); el = (w.document.querySelector('.slotbox [data-act=pick]') || w.document.querySelector('.slotbox [data-act=mswitch]')); } el = matchKind(w, el); el.dispatchEvent(new w.MouseEvent('click', {bubbles: true})); if (el.dataset && el.dataset.act === 'add') { const c = w.document.querySelector('.sheet [data-act=mclear]'); if (c) c.dispatchEvent(new w.MouseEvent('click', {bubbles: true})); } };
const btn = (w, text, root) => ([...(root || w.document).querySelectorAll('button')].find(b => b.textContent.trim() === text || ((b.getAttribute('aria-label') || '').split(' ')[0] === text || (b.getAttribute('aria-label') || '').startsWith(text + ' ')) && !b.textContent.trim())) || (/^Add (missed )?match$/.test(text) && root && root.dataset && w.document.querySelector(`#nav [data-add="${root.dataset.card}"]:not(.off)`)) || undefined;
const btnStarts = (w, text, root) => {
  // inside a session the "+" adds a match: go back to the list first to start a new one
  if (text === 'New session' && w.document.querySelector('.card.detail')) w.document.querySelector('#nav button.on').dispatchEvent(new w.MouseEvent('click', {bubbles: true}));
  return [...(root || w.document).querySelectorAll('button')].find(b => b.textContent.trim().startsWith(text));
};
const chip = (w, root, name) => [...root.querySelectorAll('button.chip')].find(b => (b.querySelector('.nm') ? b.querySelector('.nm').textContent : b.textContent).trim() === name);
const put = (w, root, name, side) => { const id = root.dataset.card; const cur = () => chip(w, id ? w.document.querySelector(`[data-card="${id}"]`) : root, name); for (let i = 0; i < 3 && !cur().classList.contains(side); i++) click(w, cur()); if (!cur().classList.contains(side)) throw new Error('could not put ' + name + ' on ' + side); };
const setv = (w, el, v) => { el.value = v; el.dispatchEvent(new w.Event('input', {bubbles: true})); };
const ok = m => console.log('ok  -', m);
const assert = (c, m) => { if (!c) throw new Error('ASSERT: ' + m); };
async function login(w, user) {
  w.localStorage.setItem('bt-preselect', '0');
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
const chipNames = c => [...c.querySelectorAll('button.chip')].map(b => (b.querySelector('.nm') ? b.querySelector('.nm').textContent : b.textContent).trim());
const form = c => c.querySelector('.section .form-actions .pri');
async function newSession(w, title, queries) {
  click(w, btnStarts(w, 'New session'));
  await until(w, () => all(w).querySelector('[data-in=q]'), 'new session form');
  await sleep(500);
  setv(w, all(w).querySelector('[data-in=title]'), title);
  for (const q of queries) { await search(w, all(w), q); await until(w, () => results(all(w)).length >= 1, 'result ' + q); click(w, results(all(w))[0]); }
  click(w, btn(w, 'Start session'));
  await until(w, () => C(w, title) && C(w, title).querySelector('.section'), 'session ' + title + ' created');
}
const openAdd = async (w, t) => { click(w, btn(w, 'Add match', C(w, t))); await until(w, () => C(w, t).querySelector('[data-mseg]'), 'form open'); };
const pickTeams = (w, t, a, b) => { a.forEach(n => put(w, C(w, t), n, 'A')); b.forEach(n => put(w, C(w, t), n, 'B')); };


const {execSync} = require('child_process');
const PROJ = require('path').join(__dirname, '../..');
const sql = q => execSync(`supabase db query --remote --yes "${q.replace(/"/g, '\\"')}"`, {cwd: PROJ, stdio: 'pipe'}).toString();
const pad = n => String(n).padStart(2, '0');
const li = d => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}T${pad(d.getHours())}:${pad(d.getMinutes())}`;
const refreshNow = async (w, cond, label) => { await sleep(300); await w.eval('refresh({mine: true}).then(render)'); await until(w, cond, label); };


const side = (c, i) => c.querySelectorAll('.m .mgrid .side2')[i];
(async () => {
  const w = await load(); await until(w, () => txt(w).length > 0, 'render'); await login(w, 'zz_ui_admin');
  click(w, btnStarts(w, 'New session')); await until(w, () => all(w).querySelector('[data-in=q]'), 'form'); await sleep(500);
  setv(w, all(w).querySelector('[data-in=title]'), 'Badminton V1');
  for (const q of ['zz_ui_admin', 'zz_ui_p1', 'zz_ui_p2', 'zz_ui_p3', 'zz_ui_p4']) { await search(w, all(w), q); await until(w, () => results(all(w)).some(b => !b.classList.contains('add-new') && b.textContent.includes(q)), q); click(w, results(all(w)).find(b => !b.classList.contains('add-new') && b.textContent.includes(q))); }
  click(w, btn(w, 'Start session')); await until(w, () => C(w, 'Badminton V1') && C(w, 'Badminton V1').querySelector('.section'), 'created');
  const V = 'Badminton V1', cv = () => C(w, V);
  await until(w, () => btn(w, 'Check in all', cv()), 'att'); click(w, btn(w, 'Check in all', cv())); await until(w, () => !btn(w, 'Check in all', cv()), 'in');

  const addDone = async (a, b, sa, sb) => {
    click(w, btn(w, 'Add match', cv())); await until(w, () => cv().querySelector('[data-mseg]'), 'form');
    a.forEach(n => put(w, cv(), n, 'A')); b.forEach(n => put(w, cv(), n, 'B'));
    setv(w, cv().querySelector('[data-in=sa]'), String(sa)); setv(w, cv().querySelector('[data-in=sb]'), String(sb));
    const before = cv().querySelectorAll('.m').length;
    click(w, form(cv())); await until(w, () => cv().querySelectorAll('.m').length === before + 1, 'row added');
  };
  // B wins; Team A was picked "Two, One" (reverse order) to prove the names are sorted
  await addDone(['ZZ Two', 'ZZ One'], ['ZZ Three', 'ZZ Four'], 10, 21);
  let r = cv().querySelector('.m');
  const t0 = side(cv(), 0), t1 = side(cv(), 1);
  assert(t0.classList.contains('win') && t1.classList.contains('lose'), 'winner row first, loser second');
  assert(t0.querySelector('.tn').textContent === 'ZZ Four & ZZ Three', 'winner names sorted alphabetically: ' + t0.querySelector('.tn').textContent);
  assert(t1.querySelector('.tn').textContent === 'ZZ One & ZZ Two', 'loser names sorted even though picked "Two, One": ' + t1.querySelector('.tn').textContent);
  assert(t0.querySelector('.ts').textContent === '21' && t1.querySelector('.ts').textContent === '10', 'scores on the same rows');
  assert(/Final score 10 – 21/.test(r.querySelector('.sr').textContent), 'screen-reader text keeps the stored order');
  ok('completed match: winner on top "' + t0.querySelector('.tn').textContent + ' | 21" (bold), loser below "' + t1.querySelector('.tn').textContent + ' | 10" (grey); names sorted although Team B won');
  // A wins
  await addDone(['ZZ One'], ['ZZ Two'], 21, 5);
  let top = cv().querySelector('.m .side2');     // newest completed row is first in the list
  assert(top.classList.contains('win') && top.querySelector('.tn').textContent === 'ZZ One' && top.querySelector('.ts').textContent === '21', 'when Team A wins it is on top too');
  ok('when Team A wins, it is on top as well (winner first regardless of team)');

  // icons
  const mfoot = cv().querySelector('.m .mfoot');
  const ed = mfoot.querySelector('[data-act=editm]'), dl = mfoot.querySelector('[data-act=delm]');
  assert(ed.classList.contains('ibtn') && ed.querySelector('svg') && ed.textContent.trim() === '' && /Edit match/.test(ed.title + ed.getAttribute('aria-label')), 'pencil icon button with tooltip + aria-label, no text');
  assert(dl.classList.contains('ibtn') && dl.querySelector('svg') && dl.textContent.trim() === '' && /Delete match/.test(dl.title + dl.getAttribute('aria-label')), 'trash icon button with tooltip + aria-label, no text');
  assert(mfoot.lastElementChild.classList.contains('macts') && mfoot.lastElementChild.contains(ed) && mfoot.lastElementChild.contains(dl), 'icons sit in the right-hand group of the row footer');
  assert(!/\bEdit\b|\bDelete\b/.test(txt(w, mfoot)), 'no "Edit"/"Delete" text left in the row');
  ok('Edit and Delete are icon buttons (pencil, trash) in the right-hand group of each match row, with tooltips and aria-labels');
  const n0 = cv().querySelectorAll('.m').length;
  const before = [...cv().querySelectorAll('.m')].map(m => m.querySelector('.mgrid').textContent);
  click(w, dl); await until(w, () => cv().querySelectorAll('.m').length === n0 - 1 && cv().querySelector('.undo'), 'deleted');
  ok('one tap deletes and shows "Match deleted · Undo"');
  click(w, cv().querySelector('[data-act=undo]')); await until(w, () => cv().querySelectorAll('.m').length === n0, 'restored');
  assert([...cv().querySelectorAll('.m')].map(m => m.querySelector('.mgrid').textContent).join() === before.join() && !cv().querySelector('.undo'), 'same match, same place');
  ok('Undo puts the same match back in the same place');
  click(w, cv().querySelector('.m [data-act=delm]')); await until(w, () => cv().querySelectorAll('.m').length === n0 - 1, 'deleted again');
  click(w, cv().querySelector('[data-act=editm]')); await until(w, () => cv().querySelector('[data-in=sa]'), 'edit opens');
  ok('the pencil opens the edit form'); click(w, btn(w, 'Cancel', cv()));

  // live: leader emphasised, updates instantly
  click(w, btn(w, 'Add match', cv())); await until(w, () => cv().querySelector('[data-mseg]'), 'live form');
  put(w, cv(), 'ZZ Three', 'A'); put(w, cv(), 'ZZ Admin', 'A'); put(w, cv(), 'ZZ Four', 'B');
  click(w, cv().querySelector('[data-act=mstatus][data-s=live]'));
  click(w, form(cv())); await until(w, () => cv().querySelector('.m.live'), 'live row');
  const lv = () => cv().querySelector('.m.live');
  const L0 = lv().querySelectorAll('.side2');
  assert(L0[0].querySelector('.tn').textContent === 'ZZ Admin & ZZ Three', 'live names sorted: ' + L0[0].querySelector('.tn').textContent);
  assert(!L0[0].classList.contains('win') && !L0[1].classList.contains('win'), 'no emphasis at 0 – 0');
  click(w, lv().querySelector('.cinc[data-side=b]'));
  assert(lv().querySelectorAll('.side2')[1].classList.contains('win') && lv().querySelectorAll('.side2')[0].classList.contains('lose'), 'the side that is ahead becomes bold, the other greys out immediately');
  ok('live match: names sorted; at 0–0 no emphasis; the side that goes ahead turns bold and the other greys out as you tap +');
  assert(lv().querySelector('.macts [data-act=editm]') && lv().querySelector('[data-act=mcomplete]'), 'live row still has Complete match and the icons');

  // automatic close one hour after the end (SQL moves the clock and runs the sweep the cron job would run)
  sql("update public.sessions set starts_at = now() - interval '3 hours', ends_at = now() - interval '61 minutes', expires_at = now() - interval '31 minutes' where title = 'Badminton V1'");
  sql("update public.session_presence set start_at = now() - interval '170 minutes' where session_id = (select id from public.sessions where title = 'Badminton V1')");
  const closed = sql("select public.app_auto_close_sessions() as closed");
  assert(/"closed": [1-9]/.test(closed), 'sweep closed the session: ' + closed.slice(-80));
  click(w, w.document.querySelector('[data-tab=live]'));
  await sleep(300); await w.eval('refresh({mine: true}).then(render)'); await until(w, () => ![...w.document.querySelectorAll('#view [data-card] h3')].some(h => h.textContent.startsWith('Badminton V1')), 'left the live tab');
  click(w, w.document.querySelector('[data-tab=mine]')); await until(w, () => C(w, V), 'in my sessions');
  assert(C(w, V).querySelector('.shead .badge').textContent === 'Ended', 'says Ended');
  await until(w, () => C(w, V).querySelector('table'), 'expanded');
  click(w, btn(w, 'Change log', C(w, V))); await until(w, () => /Closed automatically/.test(txt(w, C(w, V))), 'history');
  const hrow = [...C(w, V).querySelectorAll('.h')].find(h => /Closed automatically/.test(h.textContent));
  assert(/System/.test(hrow.textContent), 'actor shown as System');
  ok('auto-close: session closed by the sweep has no badge; History: "' + hrow.textContent.replace(/\s+/g, ' ').trim().slice(0, 90) + '"');
  process.exit(0);
})().catch(e => { console.log('FAILED:', e.message, ((e.stack||'').match(/e2e[0-9]+\.js:[0-9]+/g)||[]).join(' ')); process.exit(1); });
