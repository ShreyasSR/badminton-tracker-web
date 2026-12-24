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
  click(w, btnStarts(w, 'New session')); await until(w, () => all(w).querySelector('[data-in=q]'), 'form'); await sleep(700);
  setv(w, all(w).querySelector('[data-in=title]'), 'Badminton N1');
  for (const q of ['zz_ui_p1', 'zz_ui_p2', 'zz_ui_p3', 'zz_ui_p4']) { const real = () => results(all(w)).filter(b => !b.classList.contains('add-new') && b.textContent.includes(q)); for (let i = 0; i < 100 && !real().length; i++) { await search(w, all(w), q); await sleep(150); } click(w, real()[0]); }
  click(w, btn(w, 'Start session')); await until(w, () => all(w).querySelector('[data-card]'), 'created');
  const c = () => enter(w, x => x.querySelector('h3 .ttl-t') && x.querySelector('h3 .ttl-t').textContent === 'Badminton N1');
  const q = s => c().querySelector(s), qa = s => [...c().querySelectorAll(s)];
  const val = k => q(`[data-in=${k}]`).value, save = () => q('[data-act=savematch]');
  await until(w, () => btn(w, 'Check in all', c()), 'att'); click(w, btn(w, 'Check in all', c())); await until(w, () => !btn(w, 'Check in all', c()), 'in');

  click(w, w.document.querySelector('#nav [data-add]'));
  assert(q('.section.sheet') && q('.sheet [aria-label=Cancel] svg') && !q('.sheet .sec-head').textContent.includes('Cancel'), 'full-screen sheet with a close icon');
  assert(qa('.pairc').length === 3 && !q('.pairc.on') && save().textContent === 'Choose a line-up' && save().classList.contains('off') && !q('[data-act=mwin]'), 'first match: three line-ups, none preselected, save dimmed');
  click(w, save()); assert(/Team A needs at least one player/.test(txt(w, q('.form-err'))), 'tapping the dimmed button says what is missing');
  ok('sheet: 3 pairing cards, nothing preselected for the first match, dimmed save explains what is missing');
  click(w, qa('.pairc')[0]);
  assert(q('.pairc.on') && qa('[data-act=mwin]').length === 2 && !q('[data-act=mloser]'), 'line-up chosen, winner buttons appear');
  click(w, q('[data-act=mwin][data-side=b]'));
  assert(val('sb') === '21' && val('sa') === '' && qa('[data-act=mloser]').length === 30, 'winner gets 21, loser chips offered');
  click(w, q('[data-act=mloser][data-n="17"]'));
  assert(val('sa') === '17' && val('sb') === '21' && save().textContent === 'Save 17–21' && !save().classList.contains('off'), 'filled: ' + val('sa') + '-' + val('sb') + ' ' + save().textContent);
  ok('pairing card, tap winner, tap loser score: button reads "Save 17–21"');
  click(w, q('[data-act=mmore]')); click(w, q('[data-act=mloser][data-n="22"]')); assert(val('sa') === '22' && val('sb') === '24', 'deuce: winner = loser + 2');
  click(w, q('[data-act=mloser][data-n="29"]')); assert(val('sb') === '30', 'cap 30');
  click(w, q('[data-act=mtarget][data-n="11"]')); click(w, q('[data-act=mloser][data-n="7"]')); assert(val('sa') === '7' && val('sb') === '11', 'to 11');
  assert(w.localStorage.getItem('bt-target:' + c().dataset.card) === '11', 'target remembered');
  click(w, q('[data-act=mtarget][data-n="21"]')); assert(val('sb') === '21', 'back to 21 keeps the loser score');
  ok('deuce gives loser + 2 (22 → 24), cap 30, "to 11" is supported and remembered for the session');
  setv(w, q('[data-in=sa]'), '12'); setv(w, q('[data-in=sb]'), '12'); assert(save().textContent === 'Save 12–12' && !save().classList.contains('off'), 'typed draw updates the button');
  setv(w, q('[data-in=sa]'), '17'); setv(w, q('[data-in=sb]'), '21');
  click(w, save()); await until(w, () => q('.saved'), 'saved strip');
  assert(!q('.sheet') && /Saved 17–21/.test(txt(w, q('.saved'))) && btn(w, 'Rematch', q('.saved')) && btn(w, 'Next match', q('.saved')), 'strip');
  ok('after saving: "' + txt(w, q('.saved b')).trim() + '" with Rematch and Next match');

  const teamText = (c, x) => 'Team ' + x + ' ' + [...c.querySelectorAll('.tscore.' + x + ' .tpill .nm')].map(e => e.textContent).join(' & ');
  const teams = () => [teamText(c(), 'A'), teamText(c(), 'B')].map(x => x.slice(7)).join(' | ');
  click(w, btn(w, 'Rematch', q('.saved'))); const re = teams(); assert(!q('.saved') && val('sa') === '' && q('.pairc.on'), 'rematch: same teams, empty scores');
  click(w, q('.sheet [data-act=cancel]')); click(w, w.document.querySelector('#nav [data-add]'));
  const none = () => !q('.pairc.on') && !q('[data-act=mwin]') && !qa('.chip.A, .chip.B').length;
  assert(none() && !q('[data-pre]'), 'nothing preselected with the preference off; no checkbox in the form');
  ok('with the preference off nothing is preselected, and the form has no checkbox');
  const pre = v => { w.localStorage.setItem('bt-preselect', v ? '1' : '0'); click(w, q('.sheet [data-act=cancel]')); click(w, w.document.querySelector('#nav [data-add]')); };
  pre(true); assert(teams() === re && q('.pairs').hidden && !qa('.pgrid .chip').length, 'turning it on selects the last line-up: ' + teams());
  assert(qa('.tscore .tpill').length === 4 && qa('button.chip').length === 4 && !q('.tlabel'), 'names are shown once, in the score boxes');
  ok('switched on: the last line-up is selected, names appear once (in the team boxes)');
  click(w, q('.sheet [data-act=cancel]')); click(w, w.document.querySelector('#nav [data-add]')); assert(teams() === re, 'remembered');
  click(w, q('[data-act=mwin][data-side=a]')); click(w, q('[data-act=mloser][data-n="15"]')); click(w, save()); await until(w, () => q('.saved') && qa('.m').length === 2, 'second');
  click(w, btn(w, 'Next match', q('.saved'))); assert(teams() !== re && teams() !== ' | ', 'next match rotates: ' + teams());
  ok('with the option on, Next match moves to the next line-up (' + teams() + ')');
  pre(false); click(w, q('.sheet [data-act=cancel]')); click(w, w.document.querySelector('#nav [data-add]')); assert(none(), 'off again: nothing selected');
  click(w, q('.sheet [data-act=cancel]')); click(w, q('.saved') ? btn(w, 'Next match', q('.saved')) : w.document.querySelector('#nav [data-add]')); assert(none(), 'next match with the option off selects nothing');
  ok('switched off: Add match and Next match select nothing');
  click(w, qa('.pairc')[1]);

  click(w, q('[data-act=mstatus][data-s=scheduled]')); assert(save().textContent === 'Schedule match' && qa('.tscore input').every(i => i.hidden), 'schedule');
  click(w, save()); await until(w, () => q('[data-act=mresult]'), 'scheduled row');
  click(w, q('[data-act=mresult]')); assert(q('.sheet') && save().textContent === 'Enter the score' && qa('[data-act=mwin]').length === 2 && val('sa') === '', 'add result form');
  click(w, q('[data-act=mwin][data-side=a]')); click(w, q('[data-act=mloser][data-n="9"]')); click(w, save());
  await until(w, () => !q('.sheet') && !q('[data-act=mresult]') && /21 – 9/.test(txt(w, c())), 'result saved');
  assert(qa('.m').length === 3, 'same match updated, not duplicated');
  ok('a scheduled match has "Add result": winner + loser score completes it in place');

  click(w, w.document.querySelector('#nav [data-add]')); click(w, q('[data-act=mclear]'));
  for (const n of ['ZZ One', 'ZZ Two', 'ZZ Three']) click(w, chip(w, c(), n));
  assert(chip(w, c(), 'ZZ One').classList.contains('A') && chip(w, c(), 'ZZ Two').classList.contains('A') && chip(w, c(), 'ZZ Three').classList.contains('B'), 'taps fill A then B');
  assert(qa('.pgrid .chip').length === 1 && qa('.tscore.A .tpill').length === 2 && qa('.tscore.B .tpill').length === 1 && !q('.tlabel'), 'picked players left the list and sit in their boxes');
  ok('tapped players move into Team A then Team B; the Team A / Team B label goes once filled');
  click(w, chip(w, c(), 'ZZ One')); assert(chip(w, c(), 'ZZ One').classList.contains('B'), 'tap the name switches side');
  require('./enter').drop(w, q('.tscore.B .tpill button')); require('./enter').drop(w, q('.tscore.B .tpill button'));
  assert(!qa('.tscore.B .tpill').length && /Team B/.test(q('.tscore.B').textContent) && qa('.pgrid .chip').length === 3, 'the cross removes and returns players to the list');
  ok('tapping a name switches sides; the cross removes the player back to the list');

  click(w, q('[data-act=editm]')); // newest completed match
  const seg = () => qa('.sheet [data-mseg] button').length;
  click(w, q('.sheet [data-act=cancel]'));
  const rows = qa('.m'); const done = rows.find(r => !r.querySelector('[data-act=mresult]'));
  click(w, done.querySelector('[data-act=editm]')); assert(q('.sheet') && seg() === 0, 'editing a completed match offers no Live / Schedule');
  ok('editing a completed match shows no Live or Schedule');
  click(w, q('.sheet [data-act=cancel]')); click(w, w.document.querySelector('#nav [data-add]')); assert(seg() === 3, 'running session: all three');
  click(w, q('.sheet [data-act=cancel]')); click(w, btn(w, 'Close session', c())); click(w, btn(w, 'Tap to confirm', c()));
  await until(w, () => !c().querySelector('[data-act=close]'), 'closed'); click(w, w.document.querySelector('[data-tab=mine]')); await until(w, () => c(), 'mine');
  if (c().classList.contains('sum')) click(w, c().querySelector('.session-head'));
  await sleep(300);
  ok('running session offers Completed, Live and Schedule');
  const wr = await load(); await until(wr, () => txt(wr).length > 0, 'wr'); await login(wr, 'zz_ui_root');
  click(wr, wr.document.querySelector('[data-tab=mine]'));
  const rc = () => [...all(wr).querySelectorAll('[data-card]')].find(x => x.querySelector('h3 .ttl-t') && x.querySelector('h3 .ttl-t').textContent === 'Badminton N1');
  await until(wr, () => rc(), 'root card'); click(wr, rc().querySelector('.session-head')); await until(wr, () => wr.document.querySelector('#nav [data-add]:not(.off)'), 'opened');
  click(wr, wr.document.querySelector('#nav [data-add]'));
  assert(/Add a missed match/.test(txt(wr, rc().querySelector('.sheet'))) && rc().querySelectorAll('.sheet [data-mseg] button').length === 0, 'closed session: Completed only');
  ok('a closed session offers no Live or Schedule');
  process.exit(0);
})().catch(e => { console.log('FAILED:', e.message, ((e.stack||'').match(/e2e[0-9]+\.js:[0-9]+/g)||[]).join(' ')); process.exit(1); });
