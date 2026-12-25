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
  const {parseGame, playoUrl} = await import('../../supabase/functions/playo-import/parse.js');
  assert(playoUrl('join me http://go.playo.app/PLAYOO/0-h2W now') === 'https://go.playo.app/PLAYOO/0-h2W' && playoUrl('https://playo.co/match/abc') === 'https://playo.co/match/abc', 'links');
  for (const bad of ['https://evil.example/x', 'https://playo.co.evil.example/x', 'https://playo.co@evil.example/', 'file:///etc/passwd', 'http://127.0.0.1/']) assert(!playoUrl(bad), 'refused ' + bad);
  ok('only Playo addresses are accepted');
  const soon = new Date(Math.ceil((Date.now() + 26 * 36e5) / 36e5) * 36e5), end = new Date(+soon + 2 * 36e5);
  const person = (n, id) => ({id, name: n, count: 1});
  let gameId = 'aaaa-game-1';
  let joined = [person('Uno Playo', '3333-c'), person('Brand New', '4444-d')], extra = {};
  const page = () => `<html><script id="__NEXT_DATA__" type="application/json">${JSON.stringify({props: {pageProps: {venueList: [{id: 'bbbb-1', name: 'zz Playo Arena (Long Name)'}], activityDetailInfo: {
    activityDetails: {id: gameId, venueId: 'bbbb-1', venueName: 'zz Playo Ar', startTimeUtc: soon.toISOString(), endTimeUtc: end.toISOString(), lat: 12.5, lng: 77.5, cancelled: false,
      host: person('Host Playo', '1111-a'), cohost: person('Co Playo', '2222-b'), joinedPlayers: joined, invitedPlayers: [person('Only Invited', '9999-z')]},
    activityInfo: {sportName: 'Badminton', courtInfo: 'Court 6', courts: [{courtId: 77, courtName: 'Standard Wooden Court 6'}], ...extra}}}}})}</script></html>`;
  const p = parseGame(page()).game;
  assert(p.venue.name === 'zz Playo Arena' && p.courts.length === 1 && p.courts[0].name === 'Court 6' && p.courts[0].type === 'Wooden' && p.players.length === 4 && p.starts_at === soon.toISOString(), 'parsed: ' + JSON.stringify(p));
  assert(!JSON.stringify(p).includes('Invited'), 'invited people are ignored');
  extra = {cancelled: true}; assert(parseGame(page()).code === 'cancelled', 'cancelled'); extra = {sportName: 'Cricket'}; assert(parseGame(page()).code === 'not_badminton', 'sport'); extra = {};
  assert(parseGame(page(), +end + 1).code === 'past' && parseGame('<html></html>').code === 'unreadable', 'past / unreadable');
  extra = {courtInfo: 'Court 1, Court 2', courts: [{courtId: 1, courtName: 'Standard Wooden Court 1'}, {courtId: 2, courtName: 'Premium Synthetic Court 2'}]};
  assert(parseGame(page()).game.courts.map(c => c.name + '/' + c.type).join() === 'Court 1/Wooden,Court 2/Synthetic', 'two courts'); extra = {};
  ok('the page is read: venue, court and type, times, host, co-host and joined; cancelled, past and other sports are refused');

  const w = await load(); await until(w, () => txt(w).length > 0, 'render');
  const stub = win => { const real = win.fetch; win.fetch = async (u, o) => {
    if (!String(u).includes('/functions/v1/playo-import')) return real(u, o);
    const body = JSON.parse(o.body), sid = body.session_id || null;
    let out; try {
      win.__a = [parseGame(page()).game, sid];
      // what the import function does with the service key (test workers only serve anonymous requests)
      sql(`do $r$ begin perform public.playo_record('${body.token}', '${JSON.stringify(win.__a[0]).replace(/'/g, "''")}'::jsonb); end $r$`);
      out = {ok: true, game: await win.eval("rpc('playo_resolve', {p_game: __a[0], p_session_id: __a[1]})")};
    } catch (e) { out = {ok: false, message: e.message}; }
    return {ok: out.ok, json: async () => out};
  }; };
  stub(w);
  await login(w, 'zz_ui_p1');
  const d = w.document, q = s => d.querySelector('#view ' + s), qa = s => [...d.querySelectorAll('#view ' + s)], tap = s => click(w, d.querySelector(s));
  const change = (el, v) => { el.value = v; el.dispatchEvent(new w.Event('change', {bubbles: true})); };
  click(w, btnStarts(w, 'New session')); await until(w, () => q('[data-in=purl]'), 'form'); await sleep(700);
  ok('a player has the New session tab, with "Import from Playo"');
  assert(d.body.classList.contains('on-new') && q('.shead [data-act=ncancel]'), 'header with Back');
  setv(w, q('[data-in=title]'), 'zz typed'); click(w, btn(w, 'Cancel', q('.page')));
  await until(w, () => !d.body.classList.contains('on-new'), 'cancelled');
  assert(!d.body.classList.contains('on-new') && d.querySelector('[data-tab=live]').classList.contains('on'), 'back where it came from');
  click(w, btnStarts(w, 'New session')); await until(w, () => q('[data-in=title]'), 'reopened'); await sleep(700);
  assert(q('[data-in=title]').value === '', 'discarded'); ok('Cancel discards the form and returns to the previous screen');
  assert(w.location.hash === '#new', 'own history entry');
  setv(w, q('[data-in=title]'), 'zz typed'); w.history.back();
  await until(w, () => !d.body.classList.contains('on-new'), 'phone back'); assert(!w.location.hash, 'list address: ' + w.location.hash);
  click(w, btnStarts(w, 'New session')); await until(w, () => q('[data-in=title]'), 'again'); await sleep(700);
  assert(q('[data-in=title]').value === '', 'discarded by back'); ok('the phone Back button closes New session');
  setv(w, q('[data-in=purl]'), 'https://go.playo.app/PLAYOO/test'); tap('[data-act=pimport]');
  await until(w, () => qa('.prow').length === 4, 'imported');
  assert(q('[data-in=venue]').value === 'zz Playo Arena' && q('[data-in=court]').value === 'Court 6' && q('[data-act=wmode][data-w=later]').classList.contains('on'), 'filled: ' + q('[data-in=venue]').value);
  assert(!q('[data-act=pnew]'), 'players cannot create accounts');
  const on = () => qa('.ctypes .on').map(b => b.textContent).join();
  assert(on() === 'Wooden', 'type selected from Playo: ' + on());
  assert(!q('[data-in=venue]').readOnly && q('[data-in=court]').readOnly && qa('.ctypes button').every(b => b.disabled) && !q('[data-act=xrm]'), 'a new venue can still be matched; the booked court is fixed');
  tap('[data-act=xadd]'); assert(qa('[data-in=court]').length === 2 && !qa('[data-in=court]')[1].readOnly, 'another court');
  setv(w, qa('[data-in=court]')[1], 'Court 7'); tap('.ctypes [data-i="1"][data-v=Synthetic]'); assert(on() === 'Wooden,Synthetic', 'its own type: ' + on());
  tap('[data-act=xrm]'); assert(qa('[data-in=court]').length === 1, 'removed again');
  tap('[data-act=pclear]'); assert(!q('[data-in=court]').readOnly && !q('[data-in=venue]').value && !qa('.prow').length, 'cleared');
  setv(w, q('[data-in=purl]'), 'https://go.playo.app/PLAYOO/test'); tap('[data-act=pimport]'); await until(w, () => qa('.prow').length === 4, 'imported again');
  assert(/only someone in the game|Choose yourself/i.test(txt(w, q('.page'))) || qa('.prow .mute').length, 'told to say who they are');
  const pick = (name, user) => { const sel = qa('.prow').find(r => r.textContent.startsWith(name)).querySelector('select'); change(q(`select[data-pl="${sel.dataset.pl}"]`), [...sel.options].find(o => o.textContent.includes('(@' + user + ')')).value); };
  pick('Host Playo', 'zz_ui_p1'); pick('Uno Playo', 'zz_ui_p2'); pick('Co Playo', 'zz_ui_p3');
  tap('[data-act=create]'); await until(w, () => q('.card.detail'), 'created');
  assert(/zz Playo Arena/.test(q('.shead').textContent) && /Court 6 \(Wooden\)/.test(q('.shead').textContent), 'card: ' + q('.shead').textContent);
  ok('import fills venue, court and time; matched players are picked; the player schedules the session');
  w.history.back(); await until(w, () => !q('.card.detail'), 'back from the new session');
  assert(!d.body.classList.contains('on-new') && !w.location.hash, 'Back from a just-created session goes to the list, not the form'); ok('after creating, Back goes to the list');

  click(w, btnStarts(w, 'New session')); await until(w, () => q('[data-in=purl]'), 'again'); await sleep(700);
  setv(w, q('[data-in=purl]'), 'https://go.playo.app/PLAYOO/test'); tap('[data-act=pimport]');
  await until(w, () => q('[data-act=popen]'), 'known game');
  assert(/already a session/.test(txt(w, q('.page'))), 'duplicate game'); ok('importing the same game again offers to open the session');

  // the same place and time by hand
  setv(w, q('[data-in=venue]'), 'zz playo arena'); setv(w, q('[data-in=court]'), 'court 6');
  tap('[data-act=wmode][data-w=later]'); setv(w, q('[data-in=start]'), w.eval(`localInput(new Date(${+soon + 36e5}))`));
  if (!qa('.rchip.on').length) tap('[data-act=same]');
  tap('[data-act=create]'); await until(w, () => q('.dups'), 'warned');
  assert(q('[data-act=create]').textContent === 'Create anyway' && q('.dups [data-act=popen]'), 'warning with open and create anyway');
  ok('same venue, court and time: a warning, not a block');
  tap('[data-act=create]'); await until(w, () => q('.card.detail') && !q('.dups'), 'created anyway'); ok('"Create anyway" creates it');

  // refresh: one leaves, the new one joins (linked by an admin)
  joined = [person('Brand New', '4444-d')];
  const wa = await load(); await until(wa, () => txt(wa).length > 0, 'wa'); stub(wa); await login(wa, 'zz_ui_root');
  const da = wa.document, qx = s => da.querySelector('#view ' + s);
  await until(wa, () => qx('.card.sum'), 'root list');
  const cards = [...da.querySelectorAll('#view .card.sum')].filter(c => /zz Playo Arena/.test(c.textContent));
  let opened = false;
  for (const c of cards) {
    const id = c.dataset.card;
    if (!await wa.eval(`[...live].find(p => p.session.id === '${id}').session.playo`)) continue;
    click(wa, c.querySelector('.session-head')); opened = true; break;
  }
  assert(opened, 'the imported session is marked');
  await until(wa, () => qx('[data-act=manage]'), 'detail'); click(wa, qx('[data-act=manage]')); click(wa, qx('[data-act=prefresh]'));
  await until(wa, () => qx('[data-act=papply]'), 'diff');
  const drop = () => [...da.querySelectorAll('#view [data-drop]')].find(x => x.closest('label').textContent.includes('ZZ Two'));
  assert(drop() && drop().checked && /left on Playo/.test(txt(wa, qx('.card'))) && qx('[data-act=pnew]'), 'diff and New account for admins: ' + txt(wa, qx('.card')));
  click(wa, qx('[data-act=pnew]')); await until(wa, () => qx('.pinvite'), 'account made');
  assert(/Temporary passcode: \d{6}/.test(qx('.pinvite').value), 'invite'); ok('refresh lists who left and who joined; an admin creates the new account and gets the invite');
  click(wa, qx('[data-act=papply]')); await until(wa, () => !qx('[data-act=papply]'), 'applied');
  const names = await wa.eval('sessionById(openId).players.map(x => x.name).sort().join()');
  assert(/Brand New/.test(names) && !/ZZ Two/.test(names), 'players: ' + names); ok('applied: ' + names);

  // link a game to a session made by hand
  click(wa, da.querySelector('#nav button.on')); await until(wa, () => !qx('.card.detail'), 'list');
  joined = [person('Brand New', '4444-d')];
  const id = await wa.eval(`(async () => { const u = n => players.find(x => x.username === n).id; const r = await rpc('create_session', {p_title: 'zz link me', p_player_ids: [u('zz_ui_p1'), u('zz_ui_p4')], p_starts_at: '${soon.toISOString()}', p_ends_at: '${end.toISOString()}', p_venue: 'zz Playo Arena', p_courts: [{name: 'Court 8'}]}); await refresh({changed: true}); render(); return r.session.id; })()`);
  click(wa, da.querySelector(`#view .card.sum[data-card="${id}"] .session-head`));
  await until(wa, () => qx('[data-act=manage]'), 'manual session'); click(wa, qx('[data-act=manage]'));
  assert(/Link a Playo game/.test(qx('[data-act=prefresh]').textContent), 'link row'); click(wa, qx('[data-act=prefresh]'));
  await until(wa, () => qx('[data-act=plinkgo]'), 'ask'); setv(wa, qx('[data-in=purl]'), 'https://go.playo.app/PLAYOO/test'); click(wa, qx('[data-act=plinkgo]'));
  await until(wa, () => qx('.err') && /already linked/.test(txt(wa, qx('.card'))), 'taken');
  assert(!qx('[data-act=papply]'), 'cannot apply a taken game'); ok('a game already linked elsewhere is refused');
  gameId = 'aaaa-game-2'; click(wa, qx('[data-act=plinkgo]')); await until(wa, () => qx('[data-act=papply]'), 'link diff');
  assert([...da.querySelectorAll('#view [data-drop]')].every(x => !x.checked), 'nobody is removed unless ticked');
  assert(/Courts to add: Court 6/.test(txt(wa, qx('.card'))), 'courts: ' + txt(wa, qx('.card')));
  click(wa, qx('[data-act=papply]')); await until(wa, () => !qx('[data-act=papply]'), 'linked');
  const after = await wa.eval(`(() => { const p = sessionById('${id}'); return [p.session.playo, p.session.courts.map(c => c.name + ':' + c.locked).join(), p.players.map(x => x.name).sort().join()].join('|'); })()`);
  assert(after.startsWith('true|Court 8:false,Court 6:true|') && /Brand New/.test(after), 'linked: ' + after);
  ok('linking adds the ticked people and the booked court: ' + after);
  click(wa, qx('[data-act=manage]')); click(wa, qx('[data-act=edit]')); await until(wa, () => qx('[data-in=court]'), 'edit');
  const boxes = [...da.querySelectorAll('#view [data-in=court]')];
  assert(qx('[data-in=venue]').readOnly && boxes.map(x => x.value + ':' + x.readOnly).join() === 'Court 8:false,Court 6:true', 'venue and booked court fixed: ' + boxes.map(x => x.value + ':' + x.readOnly).join());
  ok('editing a linked session: the venue and booked court are fixed, other courts can change');

  // the co-host takes the game from a session not run by a host
  const wc = await load(); await until(wc, () => txt(wc).length > 0, 'wc'); stub(wc); await login(wc, 'zz_ui_p3');
  const dc = wc.document, qc = s => dc.querySelector('#view ' + s);
  joined = [person('Brand New', '4444-d')];
  click(wc, btnStarts(wc, 'New session')); await until(wc, () => qc('[data-in=purl]'), 'form'); await sleep(700);
  setv(wc, qc('[data-in=purl]'), 'https://go.playo.app/PLAYOO/test'); click(wc, qc('[data-act=pimport]'));
  await until(wc, () => qc('[data-act=ptake]'), 'offer to move'); click(wc, qc('[data-act=ptake]'));
  assert(qc('[data-in=venue]').value === 'zz Playo Arena' && qc('[data-in=venue]').readOnly, 'form filled');
  click(wc, qc('[data-act=create]')); await until(wc, () => qc('.dups') || qc('.card.detail'), 'create');
  if (qc('.dups')) click(wc, qc('[data-act=create]'));
  await until(wc, () => qc('.card.detail'), 'created by the co-host');
  const moved = await wc.eval('sessionById(openId).session.playo'), old = await wa.eval(`(async () => (await rpc('get_session', {p_session_id: '${id}'})).session.playo)()`);
  assert(moved === true && !old, 'moved: ' + moved + ' ' + old); ok('the co-host moves the game to their own session');
  process.exit(0);
})().catch(e => { console.log('FAILED:', e.message, ((e.stack||'').match(/e2e[0-9]+\.js:[0-9]+/g)||[]).join(' ')); process.exit(1); });
