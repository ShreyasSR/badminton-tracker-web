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
const chip = (w, root, name) => [...root.querySelectorAll('button.chip')].find(b => (b.querySelector('.nm') || b).textContent.trim() === name);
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

(async () => {
  const w = await load();
  await until(w, () => txt(w).length > 0, 'initial render');
  await login(w, 'zz_ui_admin');
  ok('admin logged in');

  // ---- New session: search picker ----
  click(w, btnStarts(w, 'New session'));
  await until(w, () => all(w).querySelector('[data-in=q]'), 'new session form');
  const sections = [...all(w).querySelectorAll('.section .sec-head h2')].map(h => h.textContent);
  assert(sections.includes('Details') && sections.includes('Players'), 'new session has Details and Players sections: ' + sections);
  ok('new session screen is split into sections: ' + sections.join(' | '));
  await sleep(600);
  await search(w, all(w), 'zz_ui_p');
  await until(w, () => results(all(w)).length >= 5, 'username search results');
  const r0 = results(all(w))[0];
  assert(r0.querySelector('.rn') && r0.querySelector('.ru') && r0.querySelector('.ru').textContent.startsWith('@zz_ui_p'), 'result shows name and @username');
  ok('searching by username "zz_ui_p" lists players with name + @username: ' + results(all(w)).slice(0, 3).map(b => b.textContent.trim()).join(' / '));
  await search(w, all(w), 'three');
  await until(w, () => results(all(w)).length === 1 && txt(w, results(all(w))[0]).includes('ZZ Three'), 'display-name search');
  ok('searching by display name "three" finds ZZ Three (@zz_ui_p3)');
  click(w, results(all(w))[0]);
  await search(w, all(w), 'zz_ui_p1');
  await until(w, () => results(all(w)).length === 1, 'p1 result');
  all(w).querySelector('[data-in=q]').dispatchEvent(new w.KeyboardEvent('keydown', {key: 'Enter', bubbles: true, cancelable: true}));
  await until(w, () => all(w).querySelectorAll('.pcard').length === 2, 'Enter adds first result');
  ok('Enter adds the first result');
  for (const q of ['zz_ui_p2', 'zz_ui_p4']) { await search(w, all(w), q); await until(w, () => results(all(w)).length === 1, q); click(w, results(all(w))[0]); }
  await until(w, () => all(w).querySelectorAll('.pcard').length === 4, '4 chips');
  const x = all(w).querySelector('.pcard .x'); click(w, x);
  await until(w, () => all(w).querySelectorAll('.pcard').length === 3, 'chip removed');
  await search(w, all(w), 'zz_ui_p3'); await until(w, () => results(all(w)).length >= 1, 'readd');
  click(w, results(all(w))[0]);
  await until(w, () => all(w).querySelectorAll('.pcard').length === 4, 'back to 4');
  const fa = all(w).querySelector('.form-actions');
  assert(fa && fa.lastElementChild.classList.contains('pri'), 'primary action is last (right-most) in the footer');
  setv(w, all(w).querySelector('[data-in=title]'), 'Badminton picked');
  click(w, btn(w, 'Start session'));
  await until(w, () => card(w, 'Badminton '), 'session created');
  ok('4 players picked via search (add, remove via ×, re-add) and session started');
  await until(w, () => btn(w, 'Check in all', card(w, 'Badminton ')), 'attendance section');
  click(w, btn(w, 'Check in all', card(w, 'Badminton ')));
  await until(w, () => !btn(w, 'Check in all', card(w, 'Badminton ')), 'all checked in');

  let c = card(w, 'Badminton ');
  const secNames = [...c.querySelectorAll('.section .sec-head h2')].map(h => h.firstChild.textContent);
  assert(secNames.includes('Standings') && secNames.includes('Matches'), 'session card sections: ' + secNames);
  assert(c.querySelector('.section table.stand') && !c.querySelector('.section .scroll'), 'standings and matches do not scroll inside the page');
  ok('session card has bordered sections with no inner scrolling: ' + secNames.join(' | '));

  // ---- matches: 2 doubles + 1 singles ----
  await addMatch(w, c, ['ZZ One', 'ZZ Two'], ['ZZ Three', 'ZZ Four'], 21, 10);
  await until(w, () => txt(w, card(w, 'Badminton ')).includes('21 – 10'), 'match 1');
  await addMatch(w, card(w, 'Badminton '), ['ZZ One', 'ZZ Three'], ['ZZ Two', 'ZZ Four'], 21, 15);
  await until(w, () => txt(w, card(w, 'Badminton ')).includes('21 – 15'), 'match 2');
  await addMatch(w, card(w, 'Badminton '), ['ZZ One'], ['ZZ Two'], 21, 5);
  await until(w, () => txt(w, card(w, 'Badminton ')).includes('21 – 5'), 'match 3');
  ok('recorded 2 doubles + 1 singles match');

  // ---- filter drawer ----
  c = card(w, 'Badminton ');
  const fmt = () => [...card(w, 'Badminton ').querySelectorAll('.sec-head')].find(h => h.textContent.includes('Matches')).querySelector('.count').textContent;
  assert(fmt() === '3', 'unfiltered count is 3, got ' + fmt());
  click(w, btn(w, 'Filter', c));
  await until(w, () => card(w, 'Badminton ').querySelector('.drawer'), 'drawer');
  const panes = [...card(w, 'Badminton ').querySelectorAll('.seg button')].map(b => b.textContent);
  assert(panes.join() === 'Player,Pair', 'two panes: ' + panes);
  ok('filter drawer has two panes: ' + panes.join(' / '));
  let rows = [...card(w, 'Badminton ').querySelectorAll('[data-fres] button.res')];
  const three = rows.find(r => r.textContent.includes('ZZ Three'));
  click(w, three);
  await until(w, () => fmt() === '2 of 3', 'player filter');
  ok('Player filter "ZZ Three" -> ' + fmt() + ' matches');
  click(w, btn(w, 'Filter · 1', card(w, 'Badminton ')));
  click(w, [...card(w, 'Badminton ').querySelectorAll('.seg button')].find(b => b.textContent === 'Pair'));
  await until(w, () => [...card(w, 'Badminton ').querySelectorAll('[data-fres] button.res')].some(r => r.textContent.includes('&')), 'pair list');
  rows = [...card(w, 'Badminton ').querySelectorAll('[data-fres] button.res')];
  ok('Pair pane lists pairs: ' + rows.map(r => r.querySelector('.rn').textContent + ' (' + r.querySelector('.rc').textContent + ')').join(' | '));
  click(w, rows.find(r => r.querySelector('.rn').textContent === 'ZZ One & ZZ Two'));
  await until(w, () => fmt() === '1 of 3', 'pair filter');
  ok('Pair filter "ZZ One & ZZ Two" (same team) -> ' + fmt() + ' match');
  // history narrowed by the same filter
  click(w, btn(w, 'Change log', card(w, 'Badminton ')));
  await until(w, () => card(w, 'Badminton ').querySelector('.h .diff'), 'history rows');
  const hrows = card(w, 'Badminton ').querySelectorAll('.h');
  assert(hrows.length === 1, 'history narrowed to the pair\'s match, got ' + hrows.length);
  ok('History panel is narrowed by the active filter (1 entry)');
  click(w, btn(w, 'Hide change log', card(w, 'Badminton ')));
  click(w, btn(w, 'Clear', card(w, 'Badminton ')));
  await until(w, () => fmt() === '3', 'cleared');

  // ---- player view: "You" first ----
  const w2 = await load();
  await until(w2, () => txt(w2).length > 0, 'w2 render');
  await login(w2, 'zz_ui_p1');
  await until(w2, () => card(w2, 'Badminton '), 'player sees session');
  click(w2, btn(w2, 'Filter', card(w2, 'Badminton ')));
  await until(w2, () => card(w2, 'Badminton ').querySelector('[data-fres] button.res'), 'drawer w2');
  let first = card(w2, 'Badminton ').querySelector('[data-fres] button.res');
  assert(first.textContent.includes('ZZ One') && first.querySelector('.you'), 'own player entry is first with a You badge: ' + first.textContent);
  click(w2, [...card(w2, 'Badminton ').querySelectorAll('.seg button')].find(b => b.textContent === 'Pair'));
  await until(w2, () => card(w2, 'Badminton ').querySelectorAll('[data-fres] button.res').length > 0, 'pairs w2');
  const prow = [...card(w2, 'Badminton ').querySelectorAll('[data-fres] button.res')];
  assert(prow[0].querySelector('.you') && prow[0].textContent.includes('ZZ One'), 'pairs with me come first');
  const mineFirst = prow.findIndex(r => !r.querySelector('.you'));
  assert(mineFirst === -1 || prow.slice(mineFirst).every(r => !r.querySelector('.you')), 'all "You" pairs are grouped at the top');
  ok('logged-in player sees own player entry and own pairs at the top (You badge)');

  // ---- Edit session: search to add a player, locked chips, footer layout ----
  click(w, btn(w, 'Edit session', card(w, 'Badminton ')));
  await until(w, () => card(w, 'Badminton ').querySelector('[data-in=q]'), 'edit panel');
  c = card(w, 'Badminton ');
  assert(c.querySelectorAll('.pcard .lock').length === 4, 'all 4 players have matches -> locked (no remove button)');
  assert(c.querySelectorAll('.pcard .x').length === 0, 'no remove buttons on locked chips');
  ok('players who already have matches show 🔒 and no remove button');
  const fb = [...c.querySelectorAll('.section .form-actions button')].map(b => b.textContent.trim() + ':' + (b.classList.contains('pri') ? 'primary' : 'secondary'));
  assert(fb.join() === 'Cancel:secondary,Save:primary', 'footer order Cancel (secondary) then Save (primary): ' + fb);
  ok('edit footer: ' + fb.join(' → '));
  await search(w, c, 'five');
  await until(w, () => results(card(w, 'Badminton ')).length === 1, 'search five');
  click(w, results(card(w, 'Badminton '))[0]);
  await until(w, () => card(w, 'Badminton ').querySelectorAll('.pcard').length === 5, '5 chips');
  assert(card(w, 'Badminton ').querySelectorAll('.pcard .x').length === 1, 'new player is removable');
  click(w, btn(w, 'Save', card(w, 'Badminton ')));
  await until(w, () => /Standings\s*5/.test(txt(w, card(w, 'Badminton '))), 'player added');
  ok('added ZZ Five to the running session using search');

  // ---- scheduled sessions ----
  const w3 = await load();
  await until(w3, () => txt(w3).length > 0, 'w3 render');
  await login(w3, 'zz_ui_root');
  click(w3, btnStarts(w3, 'New session'));
  await until(w3, () => all(w3).querySelector('[data-act=wmode][data-w=later]'), 'super admin sees schedule option');
  ok('super admin sees "Schedule for later"');
  const w4 = await load();
  await until(w4, () => txt(w4).length > 0, 'w4 render');
  await login(w4, 'zz_ui_admin');
  click(w4, btnStarts(w4, 'New session'));
  await until(w4, () => all(w4).querySelector('[data-in=q]'), 'admin new session');
  assert(all(w4).querySelector('[data-w=later]') && !all(w4).querySelector('[data-w=past]'), 'admin can schedule, not add past sessions');
  ok('an admin can schedule, but not add past sessions');
  setv(w3, all(w3).querySelector('[data-in=title]'), 'Scheduled Cup');
  click(w3, all(w3).querySelector('[data-act=wmode][data-w=later]'));
  await until(w3, () => all(w3).querySelector('[data-in=start]'), 'start picker');
  for (const q of ['zz_ui_p1', 'zz_ui_p2']) { await search(w3, all(w3), q); await until(w3, () => results(all(w3)).length === 1, 'w3 ' + q); click(w3, results(all(w3))[0]); }
  const far = new Date(Date.now() + 8 * 864e5), pad = n => String(n).padStart(2, '0');
  const li = d => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}T${pad(d.getHours())}:${pad(d.getMinutes())}`;
  setv(w3, all(w3).querySelector('[data-in=start]'), li(far));
  click(w3, btn(w3, 'Schedule session'));
  await until(w3, () => txt(w3).includes('7 days ahead'), 'too-far message');
  ok('start time 8 days ahead is rejected: "Pick a start time from now up to 7 days ahead."');
  const when = new Date(Date.now() + 2 * 864e5 + 3 * 36e5);
  setv(w3, all(w3).querySelector('[data-in=start]'), li(when));
  click(w3, btn(w3, 'Schedule session'));
  await until(w3, () => card(w3, 'Scheduled Cup'), 'scheduled session listed');
  click(w3, w3.document.querySelector('[data-tab=live]'));
  const sc = [...all(w3).querySelectorAll('[data-card]')].find(d => d.querySelector('h3').textContent.startsWith('Scheduled Cup'));
  assert(sc.querySelector('.badge.soon') && /Starts in 2d/.test(sc.querySelector('.badge.soon').textContent), 'badge says Starts in 2d…: ' + sc.querySelector('.badge').textContent);
  assert([...all(w3).querySelectorAll('h2.group-title')].some(h => h.textContent === 'Upcoming'), 'Upcoming heading');
  assert(!btn(w3, 'Add match', sc), 'no Add match before start');
  ok('scheduled session is listed under Upcoming: "' + sc.querySelector('.badge').textContent + '", no Add match button');
  // anonymous visitor and a participant
  const wa = await load();
  await until(wa, () => card(wa, 'Scheduled Cup'), 'anon sees upcoming');
  assert(!btn(wa, 'Edit session', card(wa, 'Scheduled Cup')) && !btn(wa, 'Add match', card(wa, 'Scheduled Cup')), 'anon: read-only');
  ok('anonymous visitors see the upcoming session read-only');
  // owner edits title of upcoming session, then cancels it
  click(w3, btn(w3, 'Edit session', card(w3, 'Scheduled Cup')));
  await until(w3, () => card(w3, 'Scheduled Cup').querySelector('[data-in=title]'), 'edit upcoming');
  setv(w3, card(w3, 'Scheduled Cup').querySelector('[data-in=title]'), 'Scheduled Cup 2');
  click(w3, btn(w3, 'Save', card(w3, 'Scheduled Cup')));
  await until(w3, () => card(w3, 'Scheduled Cup 2'), 'renamed');
  ok('owner renamed the upcoming session (versioned)');
  click(w3, btn(w3, 'Cancel session', card(w3, 'Scheduled Cup 2'))); click(w3, btn(w3, 'Tap to confirm', card(w3, 'Scheduled Cup 2')));
  await until(w3, () => !card(w3, 'Scheduled Cup').querySelector('[data-act=close]'), 'cancelled');
  click(w3, w3.document.querySelector('[data-tab=live]'));
  await until(w3, () => ![...w3.document.querySelectorAll('#view [data-card] h3')].some(h => h.textContent.startsWith('Scheduled Cup')), 'off the list');
  ok('upcoming session can be cancelled');

  // ---- close the live session, then admin page layout ----
  click(w, btn(w, 'Close session', card(w, 'Badminton '))); click(w, btn(w, 'Tap to confirm', card(w, 'Badminton ')));
  await until(w, () => !card(w, 'Badminton ').querySelector('[data-act=close]'), 'closed');
  click(w, w.document.querySelector('[data-tab=live]'));
  await until(w, () => ![...w.document.querySelectorAll('#view [data-card] h3')].some(h => h.textContent.startsWith('Badminton ')), 'off the live list');
  ok('closed the session');
  const wad = await load('admin.html');
  await until(wad, () => wad.document.getElementById('lf'), 'admin login form');
  setv(wad, wad.document.getElementById('lu'), 'zz_ui_root'); setv(wad, wad.document.getElementById('lp'), 'uitest-pass');
  wad.document.getElementById('lf').dispatchEvent(new wad.Event('submit', {bubbles: true, cancelable: true}));
  await until(wad, () => wad.document.querySelector('.urow'), 'admin users list');
  click(wad, wad.document.querySelector('.urow'));
  await until(wad, () => wad.document.getElementById('save'), 'person page');
  assert(!wad.document.getElementById('us') && wad.document.getElementById('en') && wad.document.getElementById('reset'), 'own page replaces the list');
  ok('tapping a person opens their page');
  // ================= round 2 =================
  // 5. refresh interval
  assert(w.eval('REFRESH_MS') === 60000, 'poll interval is 60000 ms');
  const st = w.document.getElementById('status');
  assert(st.textContent.trim() === '', 'no refresh line while things work: ' + st.textContent);
  ok('refresh interval is 60 s and no status line is shown while refreshes succeed');

  // 6. profile icon, right-most
  const nav = w.document.getElementById('nav');
  const av = nav.querySelector('[data-tab=account]');
  assert(av && nav.lastElementChild === av && av.querySelector('svg') && av.dataset.tab === 'account', 'account is last in nav with an svg');
  assert(!btn(w, 'ZZ Admin') && av.title === 'ZZ Admin', 'name is a tooltip, not a text tab');
  ok('account entry is a profile icon, last (right-most) in the nav, name only as tooltip');
  const wl = await load();
  await until(wl, () => wl.document.querySelector('nav button.avatar'), 'logged-out avatar');
  assert(wl.document.querySelector('nav button.avatar').title === 'Log in', 'logged-out icon is "Log in"');
  ok('logged-out visitors get the same icon (tooltip "Log in")');

  // 7. Account screen: list row instead of button
  click(w3, w3.document.querySelector('[data-tab=account]'));
  await until(w3, () => w3.document.querySelector('.menu-row'), 'account rows (super admin)');
  const row = w3.document.querySelector('a.menu-row');
  assert(row.getAttribute('href') === 'admin.html' && /Manage users/.test(row.textContent) && row.querySelector('.chev'), 'row is a link with chevron');
  assert(!btn(w3, 'Manage users'), 'no "Manage users" button');
  ok('super admin: "Manage users" is a list row with description and chevron: "' + txt(w3, row) + '"');
  click(w4, w4.document.querySelector('[data-tab=account]'));
  await until(w4, () => w4.document.querySelector('a.menu-row'), 'account rows (admin)');
  assert(/Add and update players/.test(w4.document.querySelector('a.menu-row').textContent), 'admin description');
  ok('admin sees the row too: "' + txt(w4, w4.document.querySelector('a.menu-row')) + '"');
  click(w2, w2.document.querySelector('[data-tab=account]'));
  await until(w2, () => btn(w2, 'Log out'), 'player account');
  assert(!w2.document.querySelector('a.menu-row') && !w2.document.querySelector('[data-act=venues]'), 'player has no admin rows');
  assert(!w2.document.getElementById('pf') && w2.document.querySelector('[data-act=pwopen] .chev'), 'passcode form is folded into a row');
  click(w2, w2.document.querySelector('[data-act=pwopen]'));
  ok('player sees no administration rows');

  // 8. add a missing user from the picker
  click(w4, btnStarts(w4, 'New session'));
  await until(w4, () => all(w4).querySelector('[data-in=q]'), 'w4 new session');
  await sleep(500);
  await search(w4, all(w4), 'Priya Nair');
  await until(w4, () => all(w4).querySelector('.res.add-new'), 'add-new option');
  assert(/Add “Priya Nair” as a new user/.test(all(w4).querySelector('.res.add-new').textContent), 'add-new label');
  ok('no results for "Priya Nair" -> offers: ' + txt(w4, all(w4).querySelector('.res.add-new')));
  click(w4, all(w4).querySelector('.res.add-new'));
  await until(w4, () => all(w4).querySelector('.newuser'), 'new user form');
  const f = all(w4).querySelector('.newuser');
  const val = n => f.querySelector(`[data-in=nu_${n}]`).value;
  assert(val('name') === 'Priya Nair' && val('username') === 'priyanair', 'prefilled from search: ' + val('name') + ' / ' + val('username'));
  const roles4 = [...f.querySelectorAll('select option')].map(o => o.value);
  assert(roles4.join() === 'player', 'admin can only pick Player: ' + roles4);
  ok('form has display name, username, passcode, role; prefilled (' + val('name') + ' / @' + val('username') + '); admin role choices: ' + roles4.join());
  // username taken keeps the form
  setv(w4, f.querySelector('[data-in=nu_username]'), 'zz_ui_p1'); setv(w4, f.querySelector('[data-in=nu_pass]'), '482915');
  click(w4, btn(w4, 'Add & select', all(w4)));
  await until(w4, () => /already taken/.test(txt(w4, all(w4).querySelector('.newuser'))), 'username taken error');
  assert(all(w4).querySelector('.newuser [data-in=nu_name]').value === 'Priya Nair', 'form keeps input after error');
  ok('duplicate username shows "That username is already taken." and keeps the form');
  setv(w4, all(w4).querySelector('.newuser [data-in=nu_username]'), 'zz_ui_priya');
  click(w4, btn(w4, 'Add & select', all(w4)));
  await until(w4, () => [...all(w4).querySelectorAll('.pcard')].some(c => c.textContent.includes('Priya Nair')), 'new user selected');
  assert(!all(w4).querySelector('.newuser'), 'form closed');
  const pchip = [...all(w4).querySelectorAll('.pcard')].find(c => c.textContent.includes('Priya Nair'));
  assert(/@zz_ui_priya/.test(pchip.textContent), 'chip shows @username');
  ok('new user created and auto-selected: "' + pchip.textContent.replace(/\s+/g, ' ').trim() + '"');
  // super admin sees all roles
  click(w3, btnStarts(w3, 'New session'));
  await until(w3, () => all(w3).querySelector('[data-in=q]'), 'w3 new session');
  await sleep(500);
  await search(w3, all(w3), 'Nobody Here');
  await until(w3, () => all(w3).querySelector('.res.add-new'), 'w3 add-new');
  click(w3, all(w3).querySelector('.res.add-new'));
  await until(w3, () => all(w3).querySelector('.newuser select'), 'w3 form');
  const roles3 = [...all(w3).querySelectorAll('.newuser select option')].map(o => o.value);
  assert(roles3.length === 3, 'super admin picks from all roles: ' + roles3);
  ok('super admin role choices: ' + roles3.join(', '));
  // players may create sessions, but not accounts
  assert(btnStarts(w2, 'New session'), 'players can create sessions too');

  // admin.html as an admin: no delete, only Player role, no roles card
  const wp = await load('admin.html');
  await until(wp, () => wp.document.getElementById('lf'), 'admin.html login');
  setv(wp, wp.document.getElementById('lu'), 'zz_ui_admin'); setv(wp, wp.document.getElementById('lp'), 'uitest-pass');
  wp.document.getElementById('lf').dispatchEvent(new wp.Event('submit', {bubbles: true, cancelable: true}));
  await until(wp, () => wp.document.querySelector('.urow'), 'admin.html as admin');
  const names = [...wp.document.querySelectorAll('.urow b')].map(b => b.textContent);
  assert(!names.includes('ZZ Root') && !names.includes('ZZ Admin'), 'admin does not see admins/super admins');
  assert(!wp.document.querySelector('.urow .badge') && !wp.document.querySelector('details.roles') && !wp.document.getElementById('lo'), 'no role tags for players, no roles list, no second log out');
  click(wp, wp.document.getElementById('add'));
  assert([...wp.document.querySelectorAll('#ar option')].map(o => o.value).join() === 'player', 'admin can only add players');
  click(wp, wp.document.querySelector('.modal [data-close]')); click(wp, wp.document.querySelector('.urow'));
  assert(wp.document.getElementById('active') && !wp.document.getElementById('del'), 'admin can deactivate but not delete');
  ok('admin.html as admin: players only, Deactivate but no Delete, only Player role');
  const wr = await load('admin.html');
  await until(wr, () => wr.document.getElementById('lf'), 'admin.html login root');
  setv(wr, wr.document.getElementById('lu'), 'zz_ui_root'); setv(wr, wr.document.getElementById('lp'), 'uitest-pass');
  wr.document.getElementById('lf').dispatchEvent(new wr.Event('submit', {bubbles: true, cancelable: true}));
  await until(wr, () => wr.document.querySelector('.urow'), 'admin.html as root');
  assert(wr.document.querySelector('.urow .badge') && wr.document.querySelector('details.roles'), 'admins are tagged; roles list folded');
  click(wr, wr.document.getElementById('add'));
  assert([...wr.document.querySelectorAll('#ar option')].length === 3, 'super admin can add any role');
  ok('admin.html as super admin: tags for admins and all roles available');
  process.exit(0);

})().catch(e => { console.log('FAILED:', e.message, ((e.stack||'').match(/e2e[0-9]+\.js:[0-9]+/g)||[]).join(' ')); process.exit(1); });
