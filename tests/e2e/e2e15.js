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
  setv(w, all(w).querySelector('[data-in=title]'), 'Badminton S15');
  for (const q of ['zz_ui_admin', 'zz_ui_p1', 'zz_ui_p2', 'zz_ui_p3']) { const real = () => results(all(w)).filter(b => !b.classList.contains('add-new') && b.textContent.includes(q)); for (let i = 0; i < 100 && !real().length; i++) { await search(w, all(w), q); await sleep(150); } click(w, real()[0]); }
  click(w, btn(w, 'Start session')); await until(w, () => all(w).querySelector('[data-card]'), 'created');
  const c = () => enter(w, x => x.querySelector('h3 .ttl-t') && x.querySelector('h3 .ttl-t').textContent === 'Badminton S15');
  const q = s => c().querySelector(s), qa = s => [...c().querySelectorAll(s)];
  const order = () => qa(':scope > .section > .sec-head h2, :scope > .mg > .section > .sec-head h2, :scope > .nm > .section > .sec-head h2').map(h => h.textContent.split(' ')[0].replace(/[0-9\/]+.*$/, '').trim()).filter(n => !n.startsWith('Organisers'));
  await until(w, () => btn(w, 'Check in all', c()), 'att');
  assert([...qa('button')].some(b => b.textContent === 'Check in players') && q('.mg .att-row'), 'attendance is under Manage, with a shortcut before the first match');
  assert(!q('.res-top') && !q('.res-me') && !q('.faces'), 'no result yet, no avatars on the session screen');
  click(w, btn(w, 'Check in all', c())); await until(w, () => !btn(w, 'Check in all', c()), 'in');
  const add = async (a, b, sa, sb, n) => { click(w, w.document.querySelector('#nav [data-add]')); for (const nm of a) click(w, chip(w, c(), nm)); for (const nm of b) put(w, c(), nm, 'B'); setv(w, q('[data-in=sa]'), sa); setv(w, q('[data-in=sb]'), sb); click(w, q('[data-act=savematch]')); await until(w, () => qa('.m').length === n && !q('.sheet'), 'match ' + n); };
  await add(['ZZ Admin', 'ZZ One'], ['ZZ Two', 'ZZ Three'], '21', '12', 1);
  await add(['ZZ Admin', 'ZZ One'], ['ZZ Two', 'ZZ Three'], '21', '15', 2);
  await add(['ZZ Admin', 'ZZ One'], ['ZZ Two', 'ZZ Three'], '21', '19', 3);
  await add(['ZZ Admin', 'ZZ Two'], ['ZZ One', 'ZZ Three'], '10', '21', 4);
  const o = order(); assert(/Attendance/.test(o[0]) && /Standings/.test(o[1]) && /Matches/.test(o[2]), 'order: attendance (Manage), standings, matches: ' + o);
  ok('session page order: attendance (under Manage), standings, matches');
  assert(/^You 3–1 · \+6 pts$/.test(txt(w, q('.res-me'))) && !q('.res-top') && !q('.counts'), 'own result only: ' + txt(w, q('.res-me')));
  ok('session screen shows only "' + txt(w, q('.res-me')).trim() + '" above the standings');
  assert(q('.organisers, .arow'), 'admins inside the opened card');
  click(w, w.document.querySelector('[data-tab=live]')); { const sum = all(w).querySelector('[data-card].sum'); assert(!sum.querySelector('.organisers') && sum.querySelector('.res-me') && sum.querySelectorAll('.faces span').length === 4 && sum.querySelector('.faces span').className === 'me' && new Set([...sum.querySelectorAll('.faces span')].map(x => x.className)).size === 4 && [...sum.querySelectorAll('.faces span')].every(x => /^[A-Z][A-Za-z]$/.test(x.textContent)) && new Set([...sum.querySelectorAll('.faces span')].map(x => x.textContent)).size === 4 && /Leading: ZZ One · 4–0/.test(sum.textContent) && !sum.textContent.includes('🏆') && sum.querySelector('[data-act=cardadd]'), 'list card: ' + sum.textContent); }
  ok('list card: result and initials, no admins line');

  assert(w.document.querySelector('[data-tab=stats] svg') && w.document.querySelector('[data-tab=stats]').textContent.trim() === 'Stats', 'graph icon with a label');
  click(w, w.document.querySelector('[data-tab=stats]'));
  const st = () => all(w).querySelector('.statcard');
  await until(w, () => st(), 'stats card');
  const tiles = [...st().querySelectorAll('.tile b')].map(b => b.textContent).join();
  assert(tiles === '75%,3–1,+6', 'tiles: ' + tiles);
  assert([...st().querySelectorAll('.form i')].map(i => i.textContent).join('') === 'WWWL', 'form oldest to newest');
  assert(/Current streak: 1 loss · Best winning streak: 3 · 4 matches in 1 session/.test(txt(w, st())), txt(w, st()));
  const callouts = [...st().querySelectorAll('.callout')].map(x => x.textContent.replace(/\s+/g, ' '));
  assert(/Best partner.*ZZ One.*You've won 3 of 3/.test(callouts[0]) && callouts.length === 1, 'a beaten-75% opponent is not "toughest": ' + callouts);
  assert(st().querySelectorAll('.trend button').length === 1 && /Overall Stats/.test(st().textContent) && /point difference/.test(st().textContent), 'one bar for the one day');
  await until(w, () => st().querySelectorAll('.section .m.m2').length === 4, 'latest matches');
  assert(/Recent matches/.test(st().textContent) && st().querySelector('.mday') && !st().querySelector('[data-mmore]'), 'headed by day, nothing more to load');
  assert(st().textContent.indexOf('Partners & opponents') < st().textContent.indexOf('Recent matches'), 'partners come first');
  const pickF = (k, v) => { const el = st().querySelector(`[data-mf=${k}]`); el.value = v; el.dispatchEvent(new w.Event('change', {bubbles: true})); };
  pickF('result', 'L');
  await until(w, () => st().querySelectorAll('.section .m.m2').length === 1, 'lost only');
  pickF('partner', [...st().querySelector('[data-mf=partner]').options].find(o => o.textContent === 'ZZ One').value);
  await until(w, () => /No matches with these filters/.test(st().textContent), 'none lost with ZZ One');
  click(w, st().querySelector('[data-act=mfclear]'));
  await until(w, () => st().querySelectorAll('.section .m.m2').length === 4, 'cleared');
  click(w, st().querySelector('[data-act=spo]')); assert(!st().querySelector('[data-top]') && !st().querySelector('.callout'), 'hidden');
  click(w, st().querySelector('[data-act=spo]')); assert(st().querySelector('[data-top]'), 'shown');
  ok('recent matches filter by partner and result; partners and opponents can be hidden');
  click(w, st().querySelector('.trend button'));
  await until(w, () => /Stats for /.test(st().textContent) && st().querySelector('.tiles'), 'one day');
  await until(w, () => st().querySelectorAll('.section .m.m2').length === 4, 'the day matches');
  assert(st().querySelector('.trend button.on') && st().querySelector('[data-act=sfmt]'), 'the day, its matches, filters stay');
  click(w, st().querySelector('[data-act=srange]'));
  assert(st().querySelector('[data-sr=from]').value && st().querySelector('[data-sr=from]').value === st().querySelector('[data-sr=to]').value, 'the dates follow the bar');
  { const from = st().querySelector('[data-sr=from]'); from.value = '2020-01-01'; from.dispatchEvent(new w.Event('change', {bubbles: true})); }
  await until(w, () => /Stats for .*Jan.* – /.test(st().textContent) && st().querySelector('.tiles'), 'range');
  click(w, st().querySelector('[data-act=sall]'));
  assert(/Overall Stats/.test(st().textContent) && !st().querySelector('.trend button.on'), 'back to overall');
  ok('a day bar shows that day and sets the dates; a range works; back to overall');
  w.eval("myStats.formats.all.trend = [{at: '2026-01-01T10:00:00Z', played: 4, won: 1}, {at: '2026-01-08T10:00:00Z', played: 4, won: 3}, {at: '2026-01-15T10:00:00Z', played: 2, won: 1}, {at: '2026-01-22T10:00:00Z', played: 2, won: 2}, {at: '2026-01-29T10:00:00Z', played: 1, won: 0}]; render()");
  assert([...st().querySelectorAll('.trend b')].map(b => b.textContent).join() === '25,75,50,100,0', 'trend oldest first');
  { const played = [...st().querySelectorAll('[data-top] tr td:nth-child(2)')].map(td => +td.textContent);
    assert(played.length && played.every(n => n >= 3) && !w.eval('[...myStats.formats.all.partners, ...myStats.formats.all.opponents].some(x => x.played < 3)'), 'only 3 or more: ' + played); }
  assert(st().querySelectorAll('table').length === 2, 'partners and opponents');
  ok('Your stats screen: 75% · 3–1 · +6, form LWWW, streaks, best partner, no false toughest opponent and both tables');
  const fmtBtn = f => st().querySelector(`[data-act=sfmt][data-f="${f}"]`);
  assert([...st().querySelectorAll('[data-act=sfmt]')].map(b => b.textContent).join() === 'All,Singles,Doubles', 'filters');
  click(w, st().querySelector('[data-act=sfmore]')); assert([...st().querySelectorAll('[data-act=sfmt]')].map(b => b.textContent).join() === 'All,Singles,Doubles,2v1,1v2', 'More reveals the rare formats');
  const col = (k, i) => [...st().querySelectorAll(`[data-top="${k}"] tr`)].slice(1).map(r => r.cells[i].textContent);
  const head = (k, c) => st().querySelector(`[data-top="${k}"] [data-c="${c}"]`);
  assert(head('opponents', 'played').closest('th').getAttribute('aria-sort') === 'descending', 'P descending by default');
  const nums = a => a.map(x => parseInt(x, 10)), sorted = (a, d) => nums(a).every((v, i, l) => !i || (l[i - 1] - v) * d <= 0);
  for (const [c, i] of [['played', 1], ['won', 2], ['rate', 3]]) {
    if (c !== 'played') click(w, head('opponents', c));
    assert(sorted(col('opponents', i), -1), c + ' descending: ' + col('opponents', i));
    click(w, head('opponents', c));
    assert(sorted(col('opponents', i), 1) && head('opponents', c).closest('th').getAttribute('aria-sort') === 'ascending', c + ' ascending: ' + col('opponents', i));
  }
  ok('P, W and Win% headings sort descending, then ascending');
  assert(!st().querySelector('[data-act=smore]'), 'three opponents: nothing to expand');
  w.eval("myStats.formats.all.opponents = Array.from({length: 12}, (_, i) => ({k: 'k' + i, name: 'P' + i, played: 20 - i, won: 1, drawn: 0})); render()");
  const rowsOf = () => col('opponents', 1).length, more = () => st().querySelector('[data-act=smore][data-t=opponents]');
  assert(rowsOf() === 3 && more().textContent === 'Show 7 more', 'three shown');
  click(w, more()); assert(rowsOf() === 10 && more().textContent === 'Show less', 'ten after show more');
  click(w, more()); assert(rowsOf() === 3, 'folded again');
  ok('tables show 3 rows, "Show 7 more" gives 10, "Show less" folds');
  click(w, fmtBtn('1v1')); assert(/No completed singles matches yet/.test(txt(w, st())) && !st().querySelector('.tiles'), 'empty format');
  click(w, fmtBtn('2v2')); assert(st().querySelector('.tiles') && fmtBtn('2v2').classList.contains('on'), '2v2');
  click(w, fmtBtn('all'));
  ok('All / Singles / Doubles / More (2v1, 1v2) filter the whole screen; an empty format says so');
  click(w, w.document.querySelector('[data-tab=mine]')); await until(w, () => /No finished sessions yet/.test(txt(w)) || all(w).querySelector('[data-card]'), 'mine');
  assert(!st(), 'My sessions no longer carries the stats'); ok('My sessions has sessions only');

  const wp = await load(); await until(wp, () => txt(wp).length > 0, 'wp'); await login(wp, 'zz_ui_p4');
  click(wp, wp.document.querySelector('[data-tab=stats]')); await until(wp, () => /No stats yet/.test(txt(wp)), 'empty stats');
  assert(!all(wp).querySelector('.statcard'), 'a player with no matches sees no stats');
  const wa = await load(); await until(wa, () => all(wa).querySelector('[data-card]'), 'anon');
  const ac = [...all(wa).querySelectorAll('[data-card]')].find(x => x.textContent.includes('Badminton S15'));
  assert(ac.querySelector('.res-top') && !ac.querySelector('[data-act=cardadd]') && !ac.querySelector('.res-me') && !all(wa).querySelector('.statcard') && !wa.document.querySelector('[data-tab=stats]'), 'visitor: winner only, no stats icon');
  ok('visitors see the winner but no personal line or stats; a player with no matches sees no stats card');
  process.exit(0);
})().catch(e => { console.log('FAILED:', e.message, ((e.stack||'').match(/e2e[0-9]+\.js:[0-9]+/g)||[]).join(' ')); process.exit(1); });
