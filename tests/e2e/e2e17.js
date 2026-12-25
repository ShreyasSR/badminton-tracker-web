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
const click = (w, el) => { if (!el) throw new Error('click on missing element'); if (el.dataset && el.dataset.act === 'slot') { el.dispatchEvent(new w.MouseEvent('click', {bubbles: true})); el = (w.document.querySelector('.slotbox [data-act=pick]') || w.document.querySelector('.slotbox [data-act=mswitch]')); } el = matchKind(w, el); el.dispatchEvent(new w.MouseEvent('click', {bubbles: true})); };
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
const refreshNow = async (w, cond, label) => { await sleep(300); click(w, btn(w, 'Refresh now', w.document)); await until(w, cond, label); };




const titleOf = c => c.querySelector('h3 .ttl-t').textContent;
const cardBy = (w, t) => enter(w, c => c.querySelector('h3 .ttl-t') && c.querySelector('h3 .ttl-t').textContent === t);
(async () => {
  const w = await load(); await until(w, () => txt(w).length > 0, 'render'); await login(w, 'zz_ui_admin');
  const nav = w.document.getElementById('nav');
  assert([...nav.querySelectorAll('button')].map(b => b.textContent.trim()).join() === 'Home,My sessions,New session,Stats,Account', 'bottom bar items');
  ok('bottom bar: Home, My sessions, New session (+), Stats, Account');
  click(w, btnStarts(w, 'New session')); await until(w, () => all(w).querySelector('[data-in=venue]'), 'form'); await sleep(700);
  const q = s => all(w).querySelector(s), start = () => q('[data-act=create]');
  assert(start().textContent === 'Add 2 players to start' && start().classList.contains('off') && !q('.rchip') && q('[data-act=dur][data-n="120"]').classList.contains('on'), 'first time: ' + start().textContent);
  assert(q('[data-in=end]').closest('[hidden]'), 'end time hidden until Custom');
  assert(q('[data-in=title]').value === '' && q('[data-in=venue]').value === '' && /optional/.test(txt(w, all(w))), 'title and venue start empty');
  setv(w, q('[data-in=venue]'), 'zz Court One');
  ok('new session: button says "Add 2 players to start", 2h preselected, title optional and empty');
  const pickP = async name => { const real = () => results(all(w)).find(b => !b.classList.contains('add-new') && b.textContent.includes(name)); setv(w, q('[data-in=q]'), name); await until(w, () => real(), name); click(w, real()); };
  await pickP('zz_ui_p1'); assert(start().textContent === 'Add 1 more player to start', start().textContent);
  await pickP('zz_ui_p2'); assert(start().textContent === 'Start session' && !start().classList.contains('off'), 'ready');
  click(w, q('[data-act=dur][data-n="60"]'));
  click(w, start()); await until(w, () => all(w).querySelector('[data-card]'), 'created');
  const c = () => all(w).querySelector('[data-card]');
  const head = () => [c().querySelector('.ttl-t').textContent, c().querySelector('.ssub span:not([class])') ? c().querySelector('.ssub span:not([class])').textContent : '', c().querySelector('.when').textContent];
  assert(head()[0] === 'zz Court One' && head()[1] === '' && /^\w{3}, .*\d{1,2}:\d\d.* – .*\d{1,2}:\d\d/.test(head()[2]), 'untitled card: ' + head());
  ok('without a title the venue is the heading, with date and time under it: ' + head()[0] + ' / ' + head()[2]);

  // manage mode
  const shown = el => { for (let e = el; e && e !== c(); e = e.parentElement) if (e.classList.contains('mg') && !c().classList.contains('managing')) return false; return !!el; };
  const has = a => shown(c().querySelector(`[data-act=${a}]`));
  assert(w.document.querySelector('#nav [data-add]:not(.off)') && has('manage') && !has('edit') && !has('close') && !has('hist') && !has('rn_open') && !shown(c().querySelector('.organisers, .arow')), 'play view hides management');
  click(w, c().querySelector('[data-act=manage]'));
  assert(has('edit') && has('close') && has('hist') && has('rn_open') && shown(c().querySelector('.organisers, .arow')) && c().querySelector('[data-act=manage]').textContent === 'Done', 'manage view');
  ok('Manage reveals edit, rename, close, history and admins; "Done" hides them');
  click(w, c().querySelector('[data-act=manage]')); assert(!has('edit'), 'done');

  // venue remembered and same as last time
  click(w, btnStarts(w, 'New session')); await until(w, () => q('[data-act=same]'), 'recent');
  assert(q('[data-in=venue]').value === '' && q('[data-in=court]').value === '', 'venue and court start empty');
  assert([...all(w).querySelectorAll('.rchip')].map(b => b.textContent).sort().join() === 'ZZ One,ZZ Two', 'recent players');
  click(w, q('[data-act=same]')); assert(start().textContent === 'Start session' && all(w).querySelectorAll('.rchip.on').length === 2, 'same as last time');
  assert(/Your recent players\. Search below/.test(all(w).querySelector('.rlabel').textContent), 'labelled');
  ok('"Same as last time" picks both players in one tap; venue and court start empty');
  click(w, q('.rchip.on')); assert(start().textContent === 'Add 1 more player to start', 'recent chip toggles');
  ok('recent player chips toggle');
  click(w, w.document.querySelector('[data-tab=live]')); await until(w, () => all(w).querySelector('[data-card]'), 'live again');
  click(w, c().querySelector('.session-head'));
  click(w, c().querySelector('[data-act=manage]')); click(w, c().querySelector('[data-act=edit]'));
  await until(w, () => c().querySelector('[data-in=venue]'), 'edit form');
  assert(c().querySelector('[data-in=venue]').value === 'zz Court One', 'edit prefilled');
  setv(w, c().querySelector('[data-in=title]'), 'Weekend doubles'); click(w, c().querySelector('[data-act=savesession]'));
  await until(w, () => c().querySelector('.ttl-t').textContent === 'Weekend doubles', 'titled');
  assert(head()[1] === 'zz Court One', 'venue shown under the title: ' + head());
  ok('with a title: title as heading, venue under it, then date and time');
  click(w, c().querySelector('[data-act=edit]')); await until(w, () => c().querySelector('[data-in=venue]'), 'edit 2');
  setv(w, c().querySelector('[data-in=title]'), 'zz Court One league'); click(w, c().querySelector('[data-act=savesession]'));
  await until(w, () => c().querySelector('.ttl-t').textContent === 'zz Court One league', 'retitled');
  assert(head()[1] === '', 'venue not repeated when the title has it');
  ok('the venue is not repeated when the title already contains it');
  process.exit(0);
})().catch(e => { console.log('FAILED:', e.message, ((e.stack||'').match(/e2e[0-9]+\.js:[0-9]+/g)||[]).join(' ')); process.exit(1); });
