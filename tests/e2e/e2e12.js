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
const refreshNow = async (w, cond, label) => { await sleep(300); await w.eval('refresh({mine: true}).then(render)'); await until(w, cond, label); };



const BASE = 'https://plpyasirkjygoxpyueap.supabase.co', ORIGIN = 'https://shreyassr.github.io';
const rpcN = async (name, args) => (await (await fetch(`${BASE}/rest/v1/rpc/${name}`, {method: 'POST', headers: {apikey: K, 'content-type': 'application/json', origin: ORIGIN}, body: JSON.stringify(args)})).json());
const wavOf = f => new Uint8Array(fs.readFileSync(__dirname + '/voice/' + f));
const teamText = (c, x) => 'Team ' + x + ' ' + [...c.querySelectorAll('.tscore.' + x + ' .tpill .nm')].map(e => e.textContent).join(' & ');
const side = (c, x) => teamText(c, x);
const mic = c => c.querySelector('[data-act=mvoice]');
function realFetch(w) {      // page fetch -> node fetch with the Origin header and a working abort signal
  w.fetch = (url, o) => { const ac = new AbortController(); if (o.signal) o.signal.addEventListener('abort', () => ac.abort()); return w.__fetch(url, {...o, signal: ac.signal, headers: {...o.headers, Origin: ORIGIN}}); };
}
function stubRecorder(w, file) {
  w.eval('voiceSupported = () => true');
  w.__wav = wavOf(file);
  w.eval('recorder.start = async () => {}; recorder.abort = () => {}; recorder.stop = async () => window.__wav;');
}
(async () => {
  // session created from node: 4 speakers + the plain voice player; Yeshwanth is NOT checked in
  const adm = (await rpcN('login', {p_username: 'zz_ui_vadmin', p_passcode: 'uitest-pass'})).token;
  const list = await rpcN('list_players', {p_token: adm}); const ids = {};
  for (const u of (Array.isArray(list) ? list : list.players)) ids[u.display_name] = u.id || u.user_id;
  const names = ['Anish', 'Naveen', 'Shreyas', 'Yeshwanth', 'ZZ Voice Player'];
  const session = (await rpcN('create_session', {p_token: adm, p_title: 'Voice UI', p_player_ids: names.map(n => ids[n])})).session;
  await rpcN('check_in', {p_token: adm, p_session_id: session.id, p_user_ids: ['Anish', 'Naveen', 'Shreyas', 'ZZ Voice Player'].map(n => ids[n])});

  const w = await load(); await until(w, () => txt(w).length > 0, 'render'); await login(w, 'zz_ui_vadmin');
  await until(w, () => C(w, 'Voice UI'), 'session card');
  const c = () => C(w, 'Voice UI');
  click(w, btn(w, 'Add match', c())); await until(w, () => c().querySelector('[data-mseg]'), 'form');

  // ---------- unsupported browser ----------
  assert(mic(c()) && mic(c()).disabled && /isn't supported/.test(mic(c()).title), 'mic is shown but disabled where the browser cannot record');
  ok('unsupported browser: the microphone is disabled with "Voice entry isn\'t supported in this browser."');

  stubRecorder(w, 'a.wav'); realFetch(w);
  click(w, btn(w, 'Cancel', c())); click(w, btn(w, 'Add match', c())); await until(w, () => c().querySelector('[data-mseg]'), 'form2');
  assert(mic(c()) && !mic(c()).disabled, 'mic enabled once supported');
  const order = [...c().querySelectorAll('.row .ibtn')].map(b => b.dataset.act).join();
  assert(c().querySelector('.sheet .vwrap > [data-act=mvoice]'), 'the mic sits at the top');
  ok('"Say the result" is at the top of the form');

  // ---------- recording, countdown, processing, real result ----------
  click(w, mic(c())); await until(w, () => c().querySelector('.vstat.rec'), 'recording strip');
  assert(mic(c()).classList.contains('rec') && /Stop/.test(mic(c()).title), 'mic turns into a stop button');
  assert(/Listening… \d+s left/.test(txt(w, c().querySelector('.vstat'))), 'countdown shown: ' + txt(w, c().querySelector('.vstat')));
  await sleep(1300);
  const left = Number(c().querySelector('[data-vleft]').textContent);
  assert(left <= 9 && left >= 7, 'countdown ticks down: ' + left);
  ok('recording: pulsing stop button and a countdown (' + left + 's left after ~1s)');
  click(w, mic(c()));
  await until(w, () => c().querySelector('.vstat .vbar'), 'processing strip');
  assert(c().querySelector('.vwrap').hasAttribute('inert') && c().querySelector('.vstat .spin') && c().querySelector('.ibtn .spin'), 'processing: spinner + progress bar, form locked');
  ok('processing: spinner and progress bar are shown and the form is locked while waiting');
  await until(w, () => !c().querySelector('.vstat') && /Anish/.test(side(c(), 'A')), 'result applied', 20000);
  assert(side(c(), 'A').includes('Anish & Naveen') && /Shreyas & Yeshwanth/.test(side(c(), 'B')), 'teams: ' + side(c(), 'A') + ' | ' + side(c(), 'B'));
  assert(c().querySelector('[data-in=sa]').value === '21' && c().querySelector('[data-in=sb]').value === '10', 'scores 21 and 10');
  assert([...c().querySelectorAll('[data-mseg] button.on')].map(b => b.textContent).join() === 'Completed', 'state Completed');
  assert(/Filled in from your voice/.test(txt(w, c().querySelector('.vok'))), 'confirmation note');
  assert(!c().querySelector('.vwrap').hasAttribute('inert'), 'form unlocked again');
  const use = c().querySelector('.vuse'); assert(use, 'usage line shown after a successful call');
  const mm = /^([\d,]+) tokens · ≈ ₹(\d+\.\d{4})$/.exec(use.textContent.trim()); assert(mm, 'usage format: ' + use.textContent);
  const tk = Number(mm[1].replace(/,/g, '')); assert(tk > 0 && mm[2] === (tk * 9.5 / 1e6).toFixed(4), 'cost = tokens x 9.5 / 1M to 4 decimals: ' + use.textContent);
  assert(c().querySelector('.form-err .vuse') && c().querySelector('.vok.form-err'), 'shown in the same line as the error messages');
  ok('completion message shows usage in the form-message line: "' + use.textContent.trim() + '"');
  assert(!c().querySelector('.m'), 'nothing saved yet');
  assert(chip(w, c(), 'Yeshwanth').classList.contains('B'), 'a player who is not checked in is still shown selected');
  ok('result: ' + side(c(), 'A') + ' | ' + side(c(), 'B') + ', 21 – 10, state Completed, nothing saved until Add match; a player not checked in is still selected');

  // ---------- real server-side errors keep the form as it was ----------
  const same = () => side(c(), 'A') + '|' + side(c(), 'B') + '|' + c().querySelector('[data-in=sa]').value + '|' + c().querySelector('[data-in=sb]').value;
  const before = same();
  const tryFile = async (file, re, label, ms = 20000) => {
    w.__wav = wavOf(file);
    click(w, mic(c())); await until(w, () => c().querySelector('.vstat.rec'), 'rec ' + label); click(w, mic(c()));
    await until(w, () => !c().querySelector('.vstat') && re.test(txt(w, c().querySelector('.form-err'))), label, ms);
    assert(same() === before, label + ': the form was left unchanged');
    ok(label + ': "' + txt(w, c().querySelector('.form-err')).trim() + '"');
  };
  await tryFile('silence.wav', /couldn't hear anything/, 'silence');
  assert(!c().querySelector('.form-err .vuse'), 'no usage line when the model was never called');
  await tryFile('short.wav', /too short/, 'a clip that is too short');
  await tryFile('d.wav', /didn't sound like a match result/, 'speech that is not a match result');
  assert(/[\d,]+ tokens · ≈ ₹\d+\.\d{4}/.test(c().querySelector('.form-err .vuse').textContent), 'errors after the model call also show usage');
  ok('an error after the model call also shows its usage: ' + c().querySelector('.form-err .vuse').textContent.trim());
  await tryFile('long.wav', /too long/, 'an over-long recording (server)');

  // ---------- failures between page and function ----------
  const stubFetch = (fn) => { w.fetch = fn; };
  const tryNet = async (label, re) => {
    w.__wav = wavOf('a.wav');
    click(w, mic(c())); await until(w, () => c().querySelector('.vstat.rec'), 'rec ' + label); click(w, mic(c()));
    await until(w, () => !c().querySelector('.vstat') && re.test(txt(w, c().querySelector('.form-err'))), label, 20000);
    assert(same() === before, label + ': form unchanged'); ok(label + ': "' + txt(w, c().querySelector('.form-err')).trim() + '"');
  };
  stubFetch(() => Promise.reject(new TypeError('Failed to fetch')));
  await tryNet('no network', /Couldn't reach the server/);
  stubFetch(async () => ({status: 503, ok: false, json: async () => { throw new Error('not json'); }}));
  await tryNet('gateway 503 with no JSON', /took too long/);
  stubFetch(async () => ({status: 502, ok: false, json: async () => ({ok: false, code: 'upstream', message: 'x'})}));
  await tryNet('voice service failing', /voice service had a problem/);
  stubFetch(async () => ({status: 429, ok: false, json: async () => ({ok: false, code: 'rate_limited', message: 'x'})}));
  await tryNet('daily limit', /today's voice limit/);
  stubFetch(async () => ({status: 422, ok: false, json: async () => ({ok: false, code: 'ambiguous', message: 'x'})}));
  await tryNet('same player twice', /same player more than once/);
  stubFetch(async () => ({status: 200, ok: true, json: async () => ({ok: false, code: 'brand_new_code', message: 'Server says hello'})}));
  await tryNet('unknown code falls back to the server message', /Server says hello/);

  // timeout after VOICE_TIMEOUT_MS (10 s)
  stubFetch((u, o) => new Promise((_, rej) => o.signal.addEventListener('abort', () => rej(Object.assign(new Error('aborted'), {name: 'AbortError'})))));
  const t0 = Date.now();
  w.__wav = wavOf('a.wav'); click(w, mic(c())); await until(w, () => c().querySelector('.vstat.rec'), 'rec timeout'); click(w, mic(c()));
  await until(w, () => c().querySelector('.vstat .vbar'), 'busy'); await sleep(3000);
  assert(c().querySelector('.vstat .vbar'), 'still processing after 3 s');
  await until(w, () => /longer than 10 seconds/.test(txt(w, c().querySelector('.form-err'))), 'client timeout', 15000);
  const el = (Date.now() - t0) / 1000;
  assert(el >= 9.5 && el < 13, 'gave up after about 10 s: ' + el);
  assert(same() === before && !c().querySelector('.vstat'), 'timeout: form unchanged, processing strip gone');
  ok('timeout: the animation runs for 10 s, then "' + txt(w, c().querySelector('.form-err')).trim() + '" (' + el.toFixed(1) + 's)');

  // microphone errors
  w.eval("recorder.start = async () => { const e = new Error('x'); e.vcode = 'mic_denied'; e.message = VOICE_ERRORS.mic_denied; throw e; }");
  click(w, mic(c())); await until(w, () => /Microphone access is blocked/.test(txt(w, c().querySelector('.form-err'))), 'mic denied');
  assert(same() === before && !c().querySelector('.vstat'), 'mic denied: unchanged'); ok('microphone blocked: "' + txt(w, c().querySelector('.form-err')).trim() + '"');
  w.eval("recorder.start = async () => { const e = new Error('x'); e.vcode = 'mic_missing'; e.message = VOICE_ERRORS.mic_missing; throw e; }");
  click(w, mic(c())); await until(w, () => /No microphone was found/.test(txt(w, c().querySelector('.form-err'))), 'mic missing'); ok('no microphone: "' + txt(w, c().querySelector('.form-err')).trim() + '"');
  w.eval('recorder.start = async () => {}');

  // unsure parts: still filled, with a warning
  stubFetch(async () => ({status: 200, ok: true, json: async () => ({ok: true, tokens: 1000, uncertain: ['team_b', 'score_a'], score_a: 15, score_b: 21,
    team_a: [{user_id: ids['Anish'], name: 'Anish'}], team_b: [{user_id: ids['Naveen'], name: 'Naveen'}, {user_id: ids['Shreyas'], name: 'Shreyas'}]})}));
  click(w, mic(c())); await until(w, () => c().querySelector('.vstat.rec'), 'rec unsure'); click(w, mic(c()));
  await until(w, () => c().querySelector('.vwarn'), 'warning');
  assert(/Not sure about Team B, the Team A score/.test(txt(w, c().querySelector('.vwarn'))), txt(w, c().querySelector('.vwarn')));
  assert(side(c(), 'A').includes('Anish') && /Naveen & Shreyas/.test(side(c(), 'B')) && c().querySelector('[data-in=sa]').value === '15' && c().querySelector('[data-in=sb]').value === '21', 'still filled in');
  assert(/1,000 tokens · ≈ ₹0\.0095/.test(txt(w, c().querySelector('.vwarn'))), 'usage under the warning: ' + txt(w, c().querySelector('.vwarn')));
  ok('unsure parts: form filled and warned: "' + txt(w, c().querySelector('.vwarn')).trim() + '"');

  // cancel while recording
  click(w, btn(w, 'Cancel', c())); click(w, btn(w, 'Add match', c())); await until(w, () => c().querySelector('[data-mseg]'), 'form 3');
  click(w, mic(c())); await until(w, () => c().querySelector('.vstat.rec'), 'rec cancel');
  click(w, btn(w, 'Cancel', c())); await sleep(300);
  assert(!c().querySelector('.vstat') && !c().querySelector('[data-mseg]') && w.eval('vs') === null, 'cancel while recording stops it and closes the form');
  ok('Cancel while recording stops the recording and closes the form');

  // auto-stop at VOICE_MAX_SECONDS and a normal save
  stubRecorder(w, 'a.wav'); realFetch(w);
  click(w, btn(w, 'Add match', c())); await until(w, () => c().querySelector('[data-mseg]'), 'form 4');
  const t1 = Date.now(); click(w, mic(c()));
  await until(w, () => c().querySelector('.vstat .vbar'), 'auto stop', 14000);
  const rec = (Date.now() - t1) / 1000;
  assert(rec >= 9.8 && rec <= 11.5, 'auto-stopped after about 10 s: ' + rec);
  ok('recording stops by itself after VOICE_MAX_SECONDS (' + rec.toFixed(1) + 's)');
  await until(w, () => !c().querySelector('.vstat') && /Anish/.test(side(c(), 'A')), 'auto result', 20000);
  // Yeshwanth is not checked in: the normal add-match rules apply when saving
  click(w, [...c().querySelectorAll('button[data-act=savematch]')][0]);
  await until(w, () => c().querySelector('.m'), 'the match is saved', 10000);
  ok('Add match saves the voice-filled match (a player who is not checked in is accepted, like Repeat)');

  // players have no mic
  const wp = await load(); await until(wp, () => txt(wp).length > 0, 'wp'); await login(wp, 'zz_ui_vplayer');
  await until(wp, () => C(wp, 'Voice UI'), 'player sees the session');

  click(wp, btn(wp, 'Add match', C(wp, 'Voice UI'))); await until(wp, () => C(wp, 'Voice UI').querySelector('[data-mseg]'), 'player form');
  assert(!mic(C(wp, 'Voice UI')), 'no microphone for a plain player'); ok('a plain player gets the Add match form but no microphone');

  // session expired while recording
  w.localStorage.setItem('bt-token', 'bogus-bogus-bogus-bogus-bogus');
  realFetch(w);
  { const cx = c().querySelector('[data-act=cancel]'); if (cx) click(w, cx); }
  click(w, btn(w, 'Add match', c())); await until(w, () => c().querySelector('[data-mseg]'), 'form 5');
  click(w, mic(c())); await until(w, () => c().querySelector('.vstat.rec'), 'rec expired'); click(w, mic(c()));
  await until(w, () => /have been logged out/i.test(txt(w)), 'expired session', 20000);
  ok('expired session: sent to the login page with "' + (txt(w).match(/You have been logged out[^.]*\./) || [''])[0] + '"');
  process.exit(0);
})().catch(e => { console.log('FAILED:', e.message, ((e.stack||'').match(/e2e[0-9]+\.js:[0-9]+/g)||[]).join(' ')); process.exit(1); });
