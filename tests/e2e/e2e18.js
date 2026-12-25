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
  const q = s => all(w).querySelector(s), qa = s => [...all(w).querySelectorAll(s)];
  const submit = f => f.dispatchEvent(new w.Event('submit', {bubbles: true, cancelable: true}));
  const set = (f, n, v) => { f.elements[n].value = v; };

  // venue manager
  click(w, w.document.querySelector('[data-tab=account]')); await until(w, () => q('[data-act=venues]'), 'entry');
  click(w, q('[data-act=venues]')); await until(w, () => q('[data-vform=venue][data-key=new]'), 'manager');
  let f = q('[data-vform=venue][data-key=new]'); set(f, 'name', 'zz Sports Hall'); set(f, 'location', 'javascript:alert(1)'); submit(f);
  await until(w, () => /Enter a web link/.test(txt(w)), 'unsafe'); assert(!q('a.maplink'), 'no link');
  ok('an unsafe location is refused with a message');
  f = q('[data-vform=venue][data-key=new]'); set(f, 'name', 'zz Sports Hall'); set(f, 'location', '12.9716, 77.5946'); submit(f);
  await until(w, () => q('a.maplink'), 'added');
  assert(q('a.maplink').getAttribute('href') === 'https://www.google.com/maps/search/?api=1&query=12.9716%2C77.5946' && q('a.maplink').target === '_blank', q('a.maplink').getAttribute('href'));
  ok('coordinates become a Google Maps link that opens in a new tab');
  const newCourt = () => qa('[data-vform=court]').find(x => !x.dataset.id);
  assert([...newCourt().elements.type.options].map(o => o.textContent).join() === 'No type,Wooden,Synthetic', 'types');
  set(newCourt(), 'name', 'Court 1'); set(newCourt(), 'type', 'Wooden'); submit(newCourt());
  await until(w, () => qa('[data-vform=court]').some(x => x.dataset.id), 'court');
  set(newCourt(), 'name', ' court  1'); submit(newCourt());
  await until(w, () => /already has a court with that name/.test(txt(w)), 'duplicate');
  ok('court added with type Wooden; a duplicate in another case is refused');

  // session with venue and court
  click(w, btnStarts(w, 'New session')); await until(w, () => q('[data-in=court]'), 'new'); await sleep(700);
  setv(w, q('[data-in=venue]'), 'zz sports hall');
  assert(qa('#court-list option').map(o => o.value).join() === 'Court 1 (Wooden)', 'courts suggested for the venue: ' + qa('#court-list option').map(o => o.value));
  setv(w, q('[data-in=court]'), 'court 1');
  for (const n of ['zz_ui_p1', 'zz_ui_p2']) { const real = () => results(all(w)).find(b => !b.classList.contains('add-new') && b.textContent.includes(n)); setv(w, q('[data-in=q]'), n); await until(w, () => real(), n); click(w, real()); }
  click(w, q('[data-act=create]')); await until(w, () => q('[data-card] .maplink'), 'created');
  const c = () => q('[data-card]');
  assert(c().querySelector('.ttl-t').textContent === 'zz Sports Hall' && /^Court 1 \(Wooden\)/.test(c().querySelector('.ssub span:not([class])').textContent.trim()), c().querySelector('.ssub span:not([class])').textContent);
  ok('card: ' + c().querySelector('.ttl-t').textContent + ' / ' + c().querySelector('.ssub span:not([class])').textContent.trim().replace(/\s+/g, ' '));
  click(w, w.document.querySelector('[data-tab=live]'));
  click(w, c().querySelector('a.maplink')); assert(c().classList.contains('sum'), 'tapping Map does not open the session');
  ok('tapping the Map link in the list does not open the session');

  const wa = await load(); await until(wa, () => all(wa).querySelector('[data-card]'), 'anon');
  assert(!all(wa).querySelector('a.maplink') && /Court 1/.test(txt(wa)), 'visitor: court but no map');
  ok('visitors see venue and court but no map link');
  const wp = await load(); await until(wp, () => txt(wp).length > 0, 'wp'); await login(wp, 'zz_ui_p1');
  click(wp, wp.document.querySelector('[data-tab=account]')); await sleep(400);
  assert(!all(wp).querySelector('[data-act=venues]'), 'no manager for players'); ok('players have no venue manager');
  process.exit(0);
})().catch(e => { console.log('FAILED:', e.message, ((e.stack||'').match(/e2e[0-9]+\.js:[0-9]+/g)||[]).join(' ')); process.exit(1); });
