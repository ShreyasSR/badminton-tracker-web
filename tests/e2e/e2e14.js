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
const click = (w, el) => { if (!el) throw new Error('click on missing element'); el = matchKind(w, el); el.dispatchEvent(new w.MouseEvent('click', {bubbles: true})); };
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




const titleOf = c => c.querySelector('h3 .ttl-t').textContent;
const cardBy = (w, t) => [...all(w).querySelectorAll('[data-card]')].find(c => c.querySelector('h3 .ttl-t') && c.querySelector('h3 .ttl-t').textContent === t);
(async () => {
  const w = await load(); await until(w, () => txt(w).length > 0, 'render'); await login(w, 'zz_ui_admin');
  click(w, btnStarts(w, 'New session')); await until(w, () => all(w).querySelector('[data-in=q]'), 'form'); await sleep(700);
  setv(w, all(w).querySelector('[data-in=title]'), 'Badminton M5');
  for (const q of ['zz_ui_admin', 'zz_ui_p1', 'zz_ui_p2', 'zz_ui_p3', 'zz_ui_p4', 'zz_ui_p5']) { const real = () => results(all(w)).filter(b => !b.classList.contains('add-new') && b.textContent.includes(q)); for (let i = 0; i < 100 && !real().length; i++) { await search(w, all(w), q); await sleep(150); } click(w, real()[0]); }
  click(w, btn(w, 'Start session')); await until(w, () => all(w).querySelector('[data-card]'), 'created');
  const c = () => [...all(w).querySelectorAll('[data-card]')].find(x => x.querySelector('h3 .ttl-t') && x.querySelector('h3 .ttl-t').textContent === 'Badminton M5');
  const q = s => c().querySelector(s), qa = s => [...c().querySelectorAll(s)];
  const team = x => qa('.tscore.' + x + ' .tpill .nm').map(e => e.textContent).join(' & '), teams = () => team('A') + ' | ' + team('B');
  await until(w, () => btn(w, 'Check in all', c()), 'att'); click(w, btn(w, 'Check in all', c())); await until(w, () => !btn(w, 'Check in all', c()), 'in');
  const mine = () => q('[data-pre][data-kind=mine]');
  const tick = v => { const x = mine(); x.checked = v; x.dispatchEvent(new w.Event('change', {bubbles: true})); };
  const add = async (names, sa, sb, n) => { click(w, q('[data-act=add]')); for (const nm of names) click(w, chip(w, c(), nm)); setv(w, q('[data-in=sa]'), sa); setv(w, q('[data-in=sb]'), sb); click(w, q('[data-act=savematch]')); await until(w, () => qa('.m').length === n && !q('.sheet'), 'match ' + n); };

  click(w, q('[data-act=add]'));
  assert(mine() && mine().disabled && !mine().checked && /haven't played in this session yet/.test(txt(w, q('.sheet'))), 'disabled before I have played');
  ok('6 players: "Pre-select my last match" is disabled with the reason before you have played');
  click(w, q('.sheet [data-act=cancel]'));
  await add(['ZZ Admin', 'ZZ One', 'ZZ Two', 'ZZ Three'], '21', '12', 1);
  await add(['ZZ Four', 'ZZ One', 'ZZ Two', 'ZZ Three'], '21', '15', 2);   // the latest match does not include me
  click(w, q('[data-act=add]'));
  assert(!mine().disabled && !mine().checked && teams() === ' | ', 'off by default: nothing selected');
  tick(true);
  assert(teams() === 'ZZ Admin & ZZ One | ZZ Three & ZZ Two', 'my last match, not the newest one: ' + teams());
  assert(qa('.pgrid .chip').length === 2, 'the other players stay in the list');
  ok('ticking it selects my last match (' + teams() + '), not the newest match I did not play');
  click(w, q('.sheet [data-act=cancel]')); click(w, q('[data-act=add]'));
  assert(mine().checked && teams() === 'ZZ Admin & ZZ One | ZZ Three & ZZ Two', 'remembered on open');
  tick(false); click(w, q('.sheet [data-act=cancel]')); click(w, q('[data-act=add]')); assert(teams() === ' | ', 'off again');
  ok('the choice is remembered; switched off, nothing is selected');
  click(w, q('.sheet [data-act=cancel]')); click(w, btn(w, 'Check out', row(c(), 'ZZ Two'))); await until(w, () => row(c(), 'ZZ Two').querySelector('.st.away'), 'away');
  click(w, q('[data-act=add]')); assert(mine().disabled && /ZZ Two is not checked in/.test(txt(w, q('.sheet'))), 'disabled when a player left');
  ok('disabled with the reason when a player from that match is not checked in');
  click(w, q('.sheet [data-act=cancel]')); click(w, q('[data-act=add]'));
  const avail = qa('.pgrid .chip'); for (let i = 0; i < 4; i++) click(w, qa('.pgrid .chip')[0]);
  assert(qa('.tscore.A .tpill').length === 2 && qa('.tscore.B .tpill').length === 2, 'two a side');
  assert(qa('.pgrid .chip').every(b => b.disabled) && /Both teams are full/.test(txt(w, q('.sheet'))), 'the rest are inactive');
  click(w, qa('.pgrid .chip')[0]); assert(qa('.tpill').length === 4 && qa('.tscore.B .tpill').length === 2, 'a fifth player cannot be added');
  assert(qa('[data-act=mwin]').map(b => b.textContent).join() === 'Mark winner,Mark winner', 'clear winner labels');
  click(w, q('[data-act=mwin][data-side=b]')); assert(qa('[data-act=mwin]').map(b => b.textContent).join() === 'Mark winner,Winner ✓', 'chosen side marked');
  assert(q('.tpill .trem svg') && q('.tpill').classList.contains('A'), 'cross is inside the pill');
  ok('max two a side (the rest go inactive), winner labels are clear, the cross is inside the pill');
  process.exit(0);
})().catch(e => { console.log('FAILED:', e.message); process.exit(1); });
