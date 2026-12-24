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
  const w = await load(); await until(w, () => txt(w).length > 0, 'render'); await login(w, 'zz_ui_root');
  const d = w.document, q = s => d.querySelector('#view ' + s), tap = s => click(w, d.querySelector(s));
  const nav = () => [...d.querySelectorAll('#nav button')].map(b => b.textContent.trim()).join();
  const note = () => d.getElementById('toast') && !d.getElementById('toast').hidden ? d.getElementById('toast').textContent : '';
  const pickP = async name => { const real = () => results(all(w)).find(b => !b.classList.contains('add-new') && b.textContent.includes(name)); setv(w, q('[data-in=q]'), name); await until(w, () => real(), name); click(w, real()); };
  const make = async (title, later) => {
    click(w, btnStarts(w, 'New session')); await until(w, () => q('[data-in=q]'), 'form'); await sleep(700);
    setv(w, q('[data-in=title]'), title);
    if (later) { tap('[data-act=wmode][data-w=later]'); }
    await pickP('zz_ui_p1'); await pickP('zz_ui_p2'); tap('[data-act=create]');
    await until(w, () => q('.card.detail .ttl-t') && q('.card.detail .ttl-t').textContent === title, 'opened ' + title);
  };
  await make('Badminton X1');
  assert(d.body.classList.contains('in-session') && /#s=/.test(w.location.hash) && q('.shead [data-act=sback]') && q('.shead [data-act=manage]'), 'own screen with header');
  assert(!q('[data-act=add]') && nav() === 'Live,My sessions,Add match,Stats,Account', 'plus is Add match: ' + nav());
  ok('a new session opens on its own screen: header with Back and Manage, "+" reads Add match');
  tap('[data-act=sback]'); await until(w, () => q('.card.sum'), 'list');
  assert(!d.body.classList.contains('in-session') && !w.location.hash && !q('.section') && !q('.actions') && nav() === 'Live,My sessions,New session,Stats,Account', 'list: ' + nav());
  ok('Back returns to a list of summary cards, and "+" reads New session');
  await make('Badminton X2');
  tap('#nav [data-tab=live]'); assert(d.querySelectorAll('#view .card.sum').length === 2 && !w.location.hash, 'two summaries');
  tap('.card.sum .session-head'); await until(w, () => q('.card.detail'), 'open');
  await until(w, () => btn(w, 'Check in all', q('.card')), 'attendance'); click(w, btn(w, 'Check in all', q('.card')));
  await until(w, () => !btn(w, 'Check in all', q('.card')), 'in');
  await until(w, () => w.eval('sessionById(openId).players.every(x => x.here)'), 'checked in');
  tap('#nav [data-add]'); assert(q('.sheet'), 'form');
  w.history.back(); await until(w, () => !q('.sheet'), 'form closed by Back');
  assert(q('.card.detail') && /#s=/.test(w.location.hash), 'still in the session');
  ok('the phone Back button closes the match form first and stays in the session');
  tap('#nav [data-add]'); if (!q('.tpill')) for (const n of ['ZZ One', 'ZZ Two']) click(w, chip(w, q('.sheet'), n)); tap('.sheet [data-act=mwin][data-side=a]'); tap('.sheet [data-act=mloser][data-n="12"]'); tap('.sheet [data-act=savematch]');
  await until(w, () => q('.m') && !q('.sheet'), 'saved');
  ok('"+" adds a match to the open session');
  w.history.back(); await until(w, () => q('.card.sum'), 'Back to list');
  assert(!w.location.hash, 'no session in the address');
  ok('the phone Back button returns to the list');
  await make('Badminton X3', true);
  assert(q('[data-act=manage]') && d.querySelector('#nav [data-add]').classList.contains('off'), 'dimmed');
  tap('#nav [data-add]'); assert(!q('.sheet') && /once the session starts/.test(note()), 'why: ' + note());
  ok('upcoming session: "+" is dimmed and says why: ' + note());
  tap('[data-act=sback]'); await until(w, () => q('.card.sum'), 'list');
  tap('.card.sum .session-head'); await until(w, () => q('.card.detail'), 'open');
  const id = w.location.hash.slice(3);
  await w.eval(`rpc('delete_session', {p_session_id: '${id}'})`).catch(() => {});
  if (await w.eval(`rpc('get_session', {p_session_id: '${id}', p_token: token()}).then(() => true, () => false)`)) {
    require('child_process').execSync(`supabase db query --yes --local "delete from public.sessions where id='${id}'"`, {cwd: require('path').join(__dirname, '../..'), stdio: 'pipe'});
  }
  await w.eval('refresh({changed: true}).then(render)');
  await until(w, () => !q('.card.detail'), 'left the deleted session');
  assert(/no longer available/.test(note()) && !w.location.hash, 'message: ' + note());
  ok('a session that is gone returns to the list with a message');
  const wa = await load(); await until(wa, () => wa.document.querySelector('#view .card.sum'), 'anon list');
  click(wa, wa.document.querySelector('#view .card.sum .session-head'));
  assert(wa.document.querySelector('#view .card.detail .shead') && !wa.document.querySelector('[data-add]') && !wa.document.querySelector('#view [data-act=manage]'), 'anon read-only');
  ok('a visitor can open a session, read-only, with no "+"');
  process.exit(0);
})().catch(e => { console.log('FAILED:', e.message, ((e.stack||'').match(/e2e[0-9]+\.js:[0-9]+/g)||[]).join(' ')); process.exit(1); });
