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
const chip = (w, root, name) => [...root.querySelectorAll('button.chip')].find(b => (b.querySelector('.nm') ? b.querySelector('.nm').textContent : b.textContent).trim() === name);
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
const refreshNow = async (w, cond, label) => { await sleep(300); click(w, btn(w, 'Refresh now', w.document)); await until(w, cond, label); };



const rows = c => [...c.querySelectorAll('.m')];
(async () => {
  const w = await load(); await until(w, () => txt(w).length > 0, 'render'); await login(w, 'zz_ui_admin');

  // ---------- repeat last / repeat match ----------
  click(w, btnStarts(w, 'New session')); await until(w, () => all(w).querySelector('[data-in=q]'), 'form'); await sleep(500);
  assert(!all(w).querySelector('[data-act=wmode]'), 'plain admin sees no start-mode switch (no schedule/past permission)');
  setv(w, all(w).querySelector('[data-in=title]'), 'Badminton R1');
  for (const q of ['zz_ui_p1', 'zz_ui_p2', 'zz_ui_p3', 'zz_ui_p4']) { await search(w, all(w), q); await until(w, () => results(all(w)).some(b => !b.classList.contains('add-new') && b.textContent.includes(q)), q); click(w, results(all(w)).find(b => !b.classList.contains('add-new') && b.textContent.includes(q))); }
  click(w, btn(w, 'Start session')); await until(w, () => C(w, 'Badminton R1') && C(w, 'Badminton R1').querySelector('.section'), 'created');
  const R = 'Badminton R1', cr = () => C(w, R);
  await until(w, () => btn(w, 'Check in all', cr()), 'att'); click(w, btn(w, 'Check in all', cr())); await until(w, () => !btn(w, 'Check in all', cr()), 'in');

  click(w, btn(w, 'Add match', cr())); await until(w, () => cr().querySelector('[data-mseg]'), 'form');
  const rl = cr().querySelector('[data-act=mlast]');
  assert(rl && rl.disabled && rl.textContent.trim() === '' && rl.querySelector('svg'), 'Repeat last is shown with an icon and disabled when there are no matches yet');
  ok('Add match: "Repeat last" (curved-arrow icon) is disabled while the session has no matches');
  chip(w, cr(), 'ZZ Three') && 0;
  put(w, cr(), 'ZZ One', 'A'); put(w, cr(), 'ZZ Two', 'A');
  put(w, cr(), 'ZZ Three', 'B'); put(w, cr(), 'ZZ Four', 'B');
  setv(w, cr().querySelector('[data-in=sa]'), '21'); setv(w, cr().querySelector('[data-in=sb]'), '12');
  click(w, form(cr())); await until(w, () => rows(cr()).length === 1, 'first match');
  ok('recorded ZZ One & ZZ Two vs ZZ Four & ZZ Three, 21–12');

  // repeat icon on the match
  const rep = cr().querySelector('.m [data-act=mrepeat]');
  assert(rep && rep.classList.contains('ibtn') && rep.querySelector('svg') && rep.textContent.trim() === '' && /Repeat/.test(rep.title), 'curved-arrow icon button with tooltip');
  const grp = cr().querySelector('.m .mfoot > .macts:last-child');
  assert(grp.contains(rep) && grp.contains(cr().querySelector('.m [data-act=editm]')) && grp.contains(cr().querySelector('.m [data-act=delm]')), 'repeat sits with the pencil and trash on the right');
  assert([...grp.querySelectorAll('button')].map(b => b.dataset.act).join() === 'mrepeat,editm,delm', 'order: repeat, edit, delete');
  ok('every match has a repeat icon next to the pencil and trash (order: repeat, edit, delete)');
  click(w, rep); await until(w, () => cr().querySelector('[data-mseg]'), 'form from repeat');
  const teamText = (c, x) => 'Team ' + x + ' ' + [...c.querySelectorAll('.tscore.' + x + ' .tpill .nm')].map(e => e.textContent).join(' & ');
  const sideA = () => teamText(cr(), 'A'), sideB = () => teamText(cr(), 'B');
  assert(/ZZ One & ZZ Two/.test(sideA()) && /ZZ Four & ZZ Three/.test(sideB()), 'same teams preselected: ' + sideA() + ' / ' + sideB());
  assert(cr().querySelector('[data-in=sa]').value === '' && cr().querySelector('[data-in=sb]').value === '', 'scores empty');
  ok('repeat icon opens Add match with the same teams preselected (' + sideA() + ' | ' + sideB() + ') and empty scores');
  setv(w, cr().querySelector('[data-in=sa]'), '21'); setv(w, cr().querySelector('[data-in=sb]'), '18');
  click(w, form(cr())); await until(w, () => rows(cr()).length === 2, 'repeated match saved');
  ok('the repeated match was saved in one more tap');

  // different combination, then "Repeat last"
  click(w, btn(w, 'Add match', cr())); await until(w, () => cr().querySelector('[data-mseg]'), 'form 3');
  const rl2 = cr().querySelector('[data-act=mlast]');
  assert(!rl2.disabled && /ZZ One & ZZ Two vs ZZ Four & ZZ Three/.test(rl2.title), 'enabled; tooltip names the last match: ' + rl2.title);
  put(w, cr(), 'ZZ One', 'A'); put(w, cr(), 'ZZ Three', 'B');      // a different selection
  click(w, cr().querySelector('[data-act=mlast]'));
  assert(/ZZ One & ZZ Two/.test(sideA()) && /ZZ Four & ZZ Three/.test(sideB()), 'Repeat last replaced the selection with the last match: ' + sideA() + ' / ' + sideB());
  ok('"Repeat last" replaces whatever is selected with the last match\'s teams (' + sideA() + ' | ' + sideB() + ')');
  const clr = cr().querySelector('[data-act=mclear]');
  assert(clr && clr.textContent.trim() === '' && clr.querySelector('svg'), 'clear is an icon-only button');
  click(w, clr);
  assert(!/ZZ One/.test(sideA()) && !/ZZ Four/.test(sideB()) && /Team A/.test(txt(w, cr().querySelector('.side.A'))), 'teams are empty after Clear');
  assert(cr().querySelectorAll('.side.A .tn, .side.B .tn').length === 0 || !/ZZ/.test(sideA() + sideB()), 'no players selected');
  ok('Clear (icon only) empties both teams; Repeat last (icon only) fills them back');
  click(w, cr().querySelector('[data-act=mlast]')); assert(/ZZ One & ZZ Two/.test(sideA()), 'repeat last after clear');
  click(w, btn(w, 'Cancel', cr()));

  // repeat works for a player not checked in right now
  click(w, btn(w, 'Check out', row(cr(), 'ZZ Four'))); await until(w, () => row(cr(), 'ZZ Four').querySelector('.st.away'), 'away');
  click(w, cr().querySelector('.m [data-act=mrepeat]')); await until(w, () => cr().querySelector('[data-mseg]'), 'repeat with an absent player');
  assert(/ZZ Four & ZZ Three/.test(sideB()) && chipNames(cr()).includes('ZZ Four'), 'a repeated player who is Away is still shown and selected');
  ok('repeat still selects a player who is currently checked out (they stay visible in the list)');
  click(w, btn(w, 'Cancel', cr()));

  // ---------- past sessions: super admin only ----------
  const ws = await load(); await until(ws, () => txt(ws).length > 0, 'ws'); await login(ws, 'zz_ui_root');
  click(ws, btnStarts(ws, 'New session')); await until(ws, () => all(ws).querySelector('[data-act=wmode]'), 'modes'); await sleep(400);
  const labels = [...all(ws).querySelectorAll('[data-wseg] button')].map(b => b.textContent);
  assert(labels.join() === 'Start now,Schedule,Past session', 'super admin sees all three start modes: ' + labels);
  ok('super admin sees the start modes: ' + labels.join(' / ') + ' (plain admins see none)');
  click(ws, all(ws).querySelector('[data-act=wmode][data-w=past]')); await until(ws, () => all(ws).querySelector('[data-in=start]'), 'start input');
  const startIn = () => all(ws).querySelector('[data-in=start]'), endIn = () => all(ws).querySelector('[data-in=end]');
  assert(new Date(startIn().value) < Date.now() && /past session is filled in afterwards/.test(txt(ws, all(ws))), 'start defaults to the past; hint explains the 24 hour window');
  const day = new Date(Date.now() - 2 * 864e5); day.setHours(18, 0, 0, 0);
  setv(ws, startIn(), li(day));
  assert(Math.abs((new Date(endIn().value) - day) / 60000 - 120) <= 1, 'end follows the start (+2h)');
  setv(ws, all(ws).querySelector('[data-in=title]'), 'Badminton Past');
  for (const q of ['zz_ui_p1', 'zz_ui_p2', 'zz_ui_p3', 'zz_ui_p4']) { await search(ws, all(ws), q); await until(ws, () => results(all(ws)).some(b => !b.classList.contains('add-new') && b.textContent.includes(q)), q); click(ws, results(all(ws)).find(b => !b.classList.contains('add-new') && b.textContent.includes(q))); }
  setv(ws, startIn(), li(new Date(Date.now() + 36e5)));           // a future start in past mode is rejected on the page
  click(ws, btn(ws, 'Add past session')); await until(ws, () => /Pick a start time in the past/.test(txt(ws, all(ws))), 'future start rejected');
  ok('a start time in the future is rejected in Past mode: "Pick a start time in the past (at most a year back)."');
  setv(ws, startIn(), li(day));
  click(ws, btn(ws, 'Add past session')); await until(ws, () => w && C(ws, 'Badminton Past'), 'past session shows under My sessions');
  assert(ws.document.querySelector('[data-tab=mine]').classList.contains('on'), 'lands on My sessions');
  const pc = () => C(ws, 'Badminton Past');
  assert(/Past session · closes in (2[0-3]|24)h/.test(pc().querySelector('.badge').textContent), 'badge: ' + pc().querySelector('.badge').textContent);
  assert(pc().querySelector('.section'), 'expanded right away');
  ok('"Add past session" lands on My sessions, expanded, with the badge "' + pc().querySelector('.badge').textContent.trim() + '"');
  click(ws, btn(ws, 'Add match', pc())); await until(ws, () => pc().querySelector('[data-mseg]'), 'past form');
  assert(chipNames(pc()).length === 4 && /Past session: every participant is listed/.test(txt(ws, pc())), 'every participant is listed (nobody could have checked in)');
  put(ws, pc(), 'ZZ One', 'A'); put(ws, pc(), 'ZZ Two', 'B');
  setv(ws, pc().querySelector('[data-in=sa]'), '21'); setv(ws, pc().querySelector('[data-in=sb]'), '17');
  click(ws, form(pc())); await until(ws, () => rows(pc()).length === 1, 'past match');
  ok('Add match in a past session lists all 4 participants with the note "Past session: every participant is listed." and saves');
  console.log('PC:', txt(ws, pc()).replace(/\s+/g,' ').slice(0, 700));
  assert(/2:00 present/.test(txt(ws, pc())), 'everyone shows 2:00 present from the auto check-in/out: ' + (txt(ws, pc()).match(/\d+:\d\d present/g) || []).join());
  ok('past session: every participant is auto checked in at the start and out at the end (2:00 present)');
  // not public, not on the Live tab
  const wa = await load(); await until(wa, () => txt(wa).length > 0, 'anon');
  await sleep(500);
  assert(!C(wa, 'Badminton Past'), 'not on the public Live tab');
  click(ws, ws.document.querySelector('[data-tab=live]')); await sleep(800);
  assert(!C(ws, 'Badminton Past'), 'not on the owner\'s Live tab either');
  ok('the past session is not on the public Live tab, nor on the owner\'s Live tab');
  process.exit(0);
})().catch(e => { console.log('FAILED:', e.message); process.exit(1); });
