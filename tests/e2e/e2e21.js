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
const click = (w, el) => { if (!el) throw new Error('click on missing element'); if (el.dataset && el.dataset.act === 'slot') { el.dispatchEvent(new w.MouseEvent('click', {bubbles: true})); el = (w.document.querySelector('.slotbox [data-act=pick]') || w.document.querySelector('.slotbox [data-act=mswitch]')); } el.dispatchEvent(new w.MouseEvent('click', {bubbles: true})); };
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
  click(w, btnStarts(w, 'New session')); await until(w, () => all(w).querySelector('[data-in=q]'), 'form'); await sleep(900);
  for (const n of ['zz_ui_p1', 'zz_ui_p2', 'zz_ui_p3', 'zz_ui_p4']) { const real = () => results(all(w)).find(b => !b.classList.contains('add-new') && b.textContent.includes(n)); setv(w, all(w).querySelector('[data-in=q]'), n); await until(w, () => real(), n); click(w, real()); }
  click(w, btn(w, 'Start session')); await until(w, () => all(w).querySelector('[data-card]'), 'created');
  const c = () => all(w).querySelector('[data-card]'), q = s => c().querySelector(s), qa = s => [...c().querySelectorAll(s)];
  const team = x => qa('.tscore.' + x + ' .tpill .nm').map(e => e.textContent).join('&'), teams = () => team('A') + '|' + team('B');
  const kind = () => q('.seg.kind .on').textContent;
  await until(w, () => btn(w, 'Check in all', c()), 'att'); click(w, btn(w, 'Check in all', c())); await until(w, () => !btn(w, 'Check in all', c()), 'in');

  const pick = v => click(w, q(`[data-act=mkind][data-v="${v}"]`));
  click(w, w.document.querySelector('#nav [data-add]'));
  assert([...qa('.seg.kind button')].map(b => b.textContent).join() === '2v2,1v1,1v2' && kind() === '2v2' && qa('.pairc').length === 3 && !q('.pairs').hidden, '2v2 by default');
  pick('1v1'); assert(kind() === '1v1' && (!q('.pairs') || q('.pairs').hidden) && qa('.pgrid .chip').length === 4, '1v1: all four offered');
  ok('switch reads 2v2 / 1v1 / 1v2 with 2v2 default; 1v1 shows the player list');
  click(w, chip(w, c(), 'ZZ One')); click(w, chip(w, c(), 'ZZ Three'));
  assert(teams() === 'ZZ One|ZZ Three' && qa('.pgrid .chip').every(b => b.disabled), 'two taps make 1v1: ' + teams());
  click(w, chip(w, c(), 'ZZ One')); assert(teams() === 'ZZ Three|ZZ One', 'tap a name swaps ends: ' + teams());
  ok('two taps make a 1v1, the rest go inactive, tapping a name swaps ends');
  click(w, q('[data-act=mwin][data-side=a]')); click(w, q('[data-act=mloser][data-n="12"]')); click(w, q('[data-act=savematch]'));
  await until(w, () => qa('.m').length === 1 && !q('.sheet'), 'saved');
  assert(/ZZ Three.*21.*ZZ One.*12/.test(txt(w, q('.m'))), txt(w, q('.m'))); ok('the 1v1 is saved: ' + txt(w, q('.m')).slice(0, 30).trim());
  click(w, q('.m [data-act=mrepeat]')); assert(kind() === '1v1' && teams() === 'ZZ Three|ZZ One', 'repeat keeps 1v1: ' + kind() + ' ' + teams());
  pick('1v2'); click(w, chip(w, c(), 'ZZ Two'));
  assert(kind() === '1v2' && teams() === 'ZZ Three|ZZ One&ZZ Two' && qa('.pgrid .chip').every(b => b.disabled), '1v2 keeps the two and adds to the pair: ' + teams());
  ok('1v2: one on Team A, two on Team B, then full');
  click(w, chip(w, c(), 'ZZ Two')); assert(teams() === 'ZZ Two|ZZ One&ZZ Three', 'trade places with the single player: ' + teams());
  ok('tapping a name when the other side is full trades places');
  click(w, q('[data-act=mwin][data-side=b]')); click(w, q('[data-act=mloser][data-n="9"]')); click(w, q('[data-act=savematch]'));
  await until(w, () => qa('.m').length === 2 && !q('.sheet'), 'saved 1v2');
  click(w, q('.m [data-act=mrepeat]')); assert(kind() === '1v2' && teams() === 'ZZ Two|ZZ One&ZZ Three', 'repeat keeps 1v2: ' + teams());
  pick('1v1'); assert(teams() === '|', 'a side with two is cleared for 1v1');
  ok('a saved 1v2 repeats as 1v2; switching to 1v1 clears a side of two');
  // shape must match the switch; scores from "Mark winner" go when the teams change
  click(w, q('.sheet [data-act=cancel]')); click(w, w.document.querySelector('#nav [data-add]')); pick('2v2'); click(w, q('[data-act=mchips]'));
  for (const n of ['ZZ One', 'ZZ Two', 'ZZ Three']) click(w, chip(w, c(), n));
  const save = () => q('[data-act=savematch]');
  click(w, q('[data-act=mwin][data-side=a]')); click(w, q('[data-act=mloser][data-n="11"]'));
  assert(save().classList.contains('off') && !/Save/.test(save().textContent), 'dimmed: ' + save().textContent);
  click(w, save()); assert(/2v2 needs one more player/.test(txt(w, q('.form-err'))), txt(w, q('.form-err')));
  ok('2 and 1 under 2v2 cannot be saved: "' + q('.form-err').textContent.trim() + '"');
  pick('1v2');
  assert(teams() === 'ZZ One&ZZ Two|ZZ Three' && q('[data-in=sa]').value === '21' && q('[data-in=sb]').value === '11' && save().textContent === 'Save 21–11' && !save().classList.contains('off'), 'kept as is: ' + teams() + ' ' + save().textContent);
  ok('switching to 1v2 keeps two on the left and one on the right, ready to save');
  require('./enter').drop(w, q('.tscore.A .tpill button')); assert(q('[data-in=sa]').value === '' && q('[data-in=sb]').value === '', 'scores cleared with the teams');
  ok('scores filled by Mark winner are cleared when the teams change');
  setv(w, q('[data-in=sa]'), '7'); setv(w, q('[data-in=sb]'), '5'); require('./enter').drop(w, q('.tscore.B .tpill button'));
  assert(q('[data-in=sa]').value === '7' && q('[data-in=sb]').value === '5', 'typed scores stay');
  ok('typed scores are left alone');
  process.exit(0);
})().catch(e => { console.log('FAILED:', e.message, ((e.stack||'').match(/e2e[0-9]+\.js:[0-9]+/g)||[]).join(' ')); process.exit(1); });
