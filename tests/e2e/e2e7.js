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

(async () => {
  const w = await load();
  await until(w, () => txt(w).length > 0, 'render');
  await login(w, 'zz_ui_admin');

  // ---- New session: end time ----
  click(w, btnStarts(w, 'New session')); await until(w, () => all(w).querySelector('[data-in=end]'), 'end field');
  await sleep(400);
  const ei = () => all(w).querySelector('[data-in=end]');
  const diffMin = v => Math.round((new Date(v) - Date.now()) / 60000);
  assert(Math.abs(diffMin(ei().value) - 120) <= 1, 'default end is about 2 hours from now: ' + ei().value);
  assert(Math.abs(diffMin(ei().min) - 15) <= 1 && Math.abs(diffMin(ei().max) - 210) <= 1, 'min 15 min, max 3h30: ' + ei().min + ' / ' + ei().max);
  assert(/30 minutes after the end time/.test(txt(w, all(w))), 'hint about the 30 minute window');
  ok('New session has "Ends at" (default now + 2h, min +15 min, max +3h30) and the hint "Matches can be added until 30 minutes after the end time."');
  setv(w, all(w).querySelector('[data-in=title]'), 'Badminton E1');
  for (const q of ['zz_ui_admin', 'zz_ui_p1', 'zz_ui_p2', 'zz_ui_p3']) { await search(w, all(w), q); await until(w, () => results(all(w)).some(b => !b.classList.contains('add-new') && b.textContent.includes(q)), q); click(w, results(all(w)).find(b => !b.classList.contains('add-new') && b.textContent.includes(q))); }
  setv(w, ei(), li(new Date(Date.now() + 5 * 60000)));
  click(w, btn(w, 'Start session')); await until(w, () => /between 15 minutes and 3.5 hours/.test(txt(w, all(w))), 'too short end rejected');
  ok('an end time 5 minutes ahead is rejected: "The end time must be between 15 minutes and 3.5 hours after the start."');
  setv(w, ei(), li(new Date(Date.now() + 90 * 60000)));
  click(w, btn(w, 'Start session')); await until(w, () => C(w, 'Badminton E1') && C(w, 'Badminton E1').querySelector('.section'), 'session created');
  const E1 = 'Badminton E1';
  const head1 = txt(w, C(w, E1).querySelector('.sinfo'));
  assert(/–/.test(head1) && /\d{1,2}:\d{2}/.test(head1), 'header shows start – end time: ' + head1);
  assert(/(1h 2\d|1h 3\d|1h 29|1h 30|1h 1\d)m left|(8\d|9\d)m left/.test(C(w, E1).querySelector('.badge').textContent) || /left/.test(C(w, E1).querySelector('.badge').textContent), 'badge counts down to the end');
  ok('session created with a 90-minute end; header "' + C(w, E1).querySelector('.sinfo .mute').textContent + '", badge "' + C(w, E1).querySelector('.badge').textContent.trim() + '"');

  // ---- Edit session: change the end time, versioned ----
  click(w, btn(w, 'Edit session', C(w, E1))); await until(w, () => C(w, E1).querySelector('[data-in=end]'), 'edit end');
  const ee = () => C(w, E1).querySelector('[data-in=end]');
  assert(Math.abs(diffMin(ee().value) - 90) <= 1, 'prefilled with the current end');
  setv(w, ee(), li(new Date(Date.now() + 150 * 60000)));
  click(w, btn(w, 'Save', C(w, E1))); await until(w, () => !C(w, E1).querySelector('[data-in=end]') && /\b2h \d+m left\b/.test(C(w, E1).querySelector('.badge').textContent), 'end changed');
  click(w, btn(w, 'Change log', C(w, E1))); await until(w, () => /Changed end time/.test(txt(w, C(w, E1))), 'history');
  assert(C(w, E1).querySelector('.h .diff del') && C(w, E1).querySelector('.h .diff ins'), 'before -> after shown');
  ok('Edit session changed the end time to +2h30; History shows "Changed end time" with before → after');
  click(w, btn(w, 'Hide change log', C(w, E1)));

  // ---- check in, add a match, then let the session end (SQL moves the clock) ----
  await until(w, () => btn(w, 'Check in all', C(w, E1)), 'attendance');
  click(w, btn(w, 'Check in all', C(w, E1))); await until(w, () => !btn(w, 'Check in all', C(w, E1)), 'all in');
  click(w, btn(w, 'Check out', row(C(w, E1), 'ZZ Three'))); await until(w, () => row(C(w, E1), 'ZZ Three').querySelector('.st.away'), 'P3 away');
  click(w, btn(w, 'Add match', C(w, E1))); await until(w, () => C(w, E1).querySelector('[data-mseg]'), 'form');
  assert(chipNames(C(w, E1)).join() === 'ZZ Admin,ZZ One,ZZ Two', 'before the end only checked-in players: ' + chipNames(C(w, E1)));
  put(w, C(w, E1), 'ZZ One', 'A'); put(w, C(w, E1), 'ZZ Two', 'B');
  setv(w, C(w, E1).querySelector('[data-in=sa]'), '21'); setv(w, C(w, E1).querySelector('[data-in=sb]'), '15');
  click(w, form(C(w, E1))); await until(w, () => /21 – 15/.test(txt(w, C(w, E1))), 'match 1');
  ok('before the end, the match form lists only checked-in players (ZZ Three is Away, so not listed)');
  sql("update public.sessions set starts_at = now() - interval '2 hours', ends_at = now() - interval '10 minutes', expires_at = now() + interval '20 minutes' where title = 'Badminton E1'");
  sql("update public.session_presence set start_at = now() - interval '110 minutes' where session_id = (select id from public.sessions where title = 'Badminton E1') and start_at > now() - interval '110 minutes'");
  await refreshNow(w, () => C(w, E1) && /Ended · entries close in/.test(C(w, E1).querySelector('.badge').textContent), 'grace badge');
  const gb = C(w, E1).querySelector('.badge');
  assert(/entries close in (1\d|20)m/.test(gb.textContent), 'about 20 minutes left: ' + gb.textContent);
  ok('10 minutes after the end the card says: "' + gb.textContent.trim() + '"');
  const rowsA = [...C(w, E1).querySelectorAll('.att-row')];
  assert(rowsA.some(r => /ZZ One/.test(r.textContent) && r.querySelector('.st.away') && /Checked out/.test(r.textContent)), 'ZZ One shows Checked out');
  assert(!btn(w, 'Check in all', C(w, E1)) && !btn(w, 'Check out', C(w, E1)) && !btn(w, 'Check in', C(w, E1)) && !btn(w, 'No-show', C(w, E1)), 'no check-in/out/no-show buttons after the end');
  assert(/checked out automatically at the end time/.test(txt(w, C(w, E1))), 'explanation in the section');
  assert(btn(w, 'Edit times', rowsA[0]), 'times can still be corrected');
  ok('after the end everyone shows "Checked out"; Check in / Check out / No-show buttons are gone; Edit times remains');
  // match form during grace: attendees
  click(w, btn(w, 'Add missed match', C(w, E1))); await until(w, () => C(w, E1).querySelector('[data-mseg]'), 'grace form');
  const names = chipNames(C(w, E1));
  assert(names.join() === 'ZZ Admin,ZZ One,ZZ Three,ZZ Two', 'attendees are listed after the end (including ZZ Three who left earlier): ' + names);
  assert(/The session has ended\. Players who attended are shown\. Matches can be added until \d{1,2}:\d{2}/.test(txt(w, C(w, E1))), 'note with the closing time');
  ok('match form during grace lists everyone who attended: ' + names.join(', ') + ' — note: "' + txt(w, C(w, E1).querySelector('.hint.small')).trim() + '"');
  put(w, C(w, E1), 'ZZ Three', 'A'); put(w, C(w, E1), 'ZZ Admin', 'B');
  setv(w, C(w, E1).querySelector('[data-in=sa]'), '21'); setv(w, C(w, E1).querySelector('[data-in=sb]'), '9');
  click(w, form(C(w, E1))); await until(w, () => /21 – 9/.test(txt(w, C(w, E1))), 'grace match');
  ok('a match was added 10 minutes after the end (inside the 30-minute grace)');

  // ---- window closed ----
  sql("update public.sessions set ends_at = now() - interval '40 minutes', expires_at = now() - interval '10 minutes' where title = 'Badminton E1'");
  click(w, w.document.querySelector('[data-tab=live]'));
  await refreshNow(w, () => ![...w.document.querySelectorAll('#view [data-card] h3')].some(h => h.textContent.startsWith('Badminton E1')), 'session leaves live');
  click(w, w.document.querySelector('[data-tab=mine]')); await until(w, () => C(w, E1), 'in my sessions');
  await until(w, () => C(w, E1).querySelector('table'), 'expanded');
  assert(!C(w, E1).querySelector('[data-act=add]'), 'no Add match once the window has closed');
  assert(C(w, E1).querySelector('.badge').textContent === 'Ended', 'says Ended');
  ok('30 minutes after the end the session leaves Live, says Ended under My sessions, and has no Add match button');

  // ---- scheduled session: end follows the start unless edited ----
  const wr = await load(); await until(wr, () => txt(wr).length > 0, 'wr'); await login(wr, 'zz_ui_root');
  click(wr, btnStarts(wr, 'New session')); await until(wr, () => all(wr).querySelector('[data-act=wmode][data-w=later]'), 'sched'); await sleep(400);
  click(wr, all(wr).querySelector('[data-act=wmode][data-w=later]'));
  await until(wr, () => all(wr).querySelector('[data-in=start]'), 'start input');
  const startIn = () => all(wr).querySelector('[data-in=start]'), endIn = () => all(wr).querySelector('[data-in=end]');
  const d2 = new Date(Date.now() + 3 * 864e5 + 5 * 36e5); d2.setSeconds(0, 0);
  setv(wr, startIn(), li(d2));
  assert(Math.abs((new Date(endIn().value) - d2) / 60000 - 120) <= 1, 'end follows the new start (+2h): ' + endIn().value);
  setv(wr, endIn(), li(new Date(d2.getTime() + 60 * 60000)));
  setv(wr, startIn(), li(new Date(d2.getTime() + 24 * 36e5)));
  assert(Math.abs((new Date(endIn().value) - d2) / 60000 - 60) <= 1, 'a manually chosen end is kept when the start changes');
  ok('scheduled session: the default end follows the start (+2h); once you set an end yourself it stays put');
  process.exit(0);
})().catch(e => { console.log('FAILED:', e.message, ((e.stack||'').match(/e2e[0-9]+\.js:[0-9]+/g)||[]).join(' ')); process.exit(1); });
