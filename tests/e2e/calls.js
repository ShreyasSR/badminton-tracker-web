const {JSDOM} = require('jsdom'), fs = require('fs');
const ROOT = require('path').join(__dirname, '../../');
const sleep = ms => new Promise(r => setTimeout(r, ms));
const now = Date.now(), iso = m => new Date(now + m * 60000).toISOString();
const U = n => `00000000-0000-0000-0000-00000000000${n}`;
const names = ['Me', 'B', 'C', 'D'], players = names.map((n, i) => ({user_id: U(i + 1), name: n, here: true, attended: true, no_show: false}));
const match = {id: 'm1', status: 'live', score_a: 3, score_b: 2, created_at: iso(-5), updated_at: iso(-5), team_a: players.slice(0, 2), team_b: players.slice(2)};
const sess = (id, live) => ({session: {id, title: 'S ' + id, status: live ? 'open' : 'closed', version: 1, created_at: iso(-60), starts_at: iso(live ? -60 : -3000), ends_at: iso(live ? 60 : -2880), expires_at: iso(live ? 90 : -2850), created_by: U(1), is_live: live, is_upcoming: false, in_grace: false, backdated: false, admins: []}, players, matches: [match], standings: []});
const me = {id: U(1), username: 'me', display_name: 'Me', role: 'super_admin', permissions: ['add_sessions', 'edit_sessions', 'close_sessions', 'delete_sessions', 'view_sessions', 'add_matches', 'edit_matches', 'delete_matches', 'score_matches', 'manage_presence', 'view_history', 'voice_matches'].map(p => ({permission: p, scope: 'all'}))};
async function load({login, running}) {
  const log = []; let renders = 0;
  const live = running ? [sess('r1', true)] : [], mine = [sess('old1', false), sess('old2', false)];
  const data = {whoami: () => me, get_live_sessions: () => live, my_sessions: () => mine, my_stats: () => ({formats: {all: {played: 0}}}),
    get_attendance: () => ({as_of: new Date().toISOString(), elapsed_seconds: Math.round(performance.now()), total_matches: 0, ended: false, players: players.map(p => ({...p, checked_in: true, present_seconds: 60, played: 0, fair_share: 0, diff: 0, batches: []}))}),
    list_players: () => [], get_session_history: () => [], adjust_score: () => ({score_a: 4, score_b: 2}), add_match: () => live[0], set_match_status: () => live[0]};
  let html = fs.readFileSync(ROOT + 'index.html', 'utf8');
  html = html.replace(/<script src="https:[^>]*><\/script>/, `<script>window.supabase={createClient:()=>({rpc:async(n,a)=>({data:window.__rpc(n,a),error:null})})};${login ? "localStorage.setItem('bt-token','x'.repeat(40));" : ''}</script>`)
    .replace(/<script src="(assets\/[^"?]+)[^"]*"><\/script>/g, (m, f) => `<script>${fs.readFileSync(ROOT + f, 'utf8')}</script>`)
    .replace(/<link rel="stylesheet"[^>]*assets[^>]*>/, '');
  const w = new JSDOM(html, {runScripts: 'dangerously', url: 'http://localhost/', pretendToBeVisual: true,
    beforeParse(w) { w.__rpc = n => { log.push(n); if (n === 'whoami' && !login) return null; return data[n] ? data[n]() : null; }; w.addEventListener('error', e => console.log('PAGE ERROR', e.message)); }}).window;
  new w.MutationObserver(() => renders++).observe(w.document.getElementById('view'), {childList: true});
  await sleep(300);
  return {w, log, renders: () => renders};
}
const count = l => Object.entries(l.reduce((a, n) => (a[n] = (a[n] || 0) + 1, a), {})).map(([k, v]) => v > 1 ? `${k}×${v}` : k).join(', ') || '—';
(async () => {
  for (const [label, opt] of [['visitor, nothing running', {login: false, running: false}], ['visitor, 1 running', {login: false, running: true}], ['admin, nothing running', {login: true, running: false}], ['admin, 1 running', {login: true, running: true}]]) {
    const p = await load(opt), {w} = p;
    console.log(`\n## ${label}\n  open the site: ${p.log.length} [${count(p.log)}]`);
    const step = async (name, fn) => { const at = p.log.length, r = p.renders(); await fn(); await sleep(150); const calls = p.log.slice(at); console.log(`  ${name}: ${calls.length} [${count(calls)}] redraws=${p.renders() - r}`); };
    const tap = sel => { const el = w.document.querySelector(sel); if (!el) throw new Error('missing ' + sel); el.dispatchEvent(new w.MouseEvent('click', {bubbles: true})); };
    const tick = () => w.eval('poll()');
    await step('one idle minute on Live', tick);
    await step('return to the tab (phone unlock)', async () => { w.document.dispatchEvent(new w.Event('visibilitychange')); await sleep(100); });
    if (!opt.login) continue;
    await step('tap My sessions', () => tap('[data-tab=mine]'));
    await step('one idle minute on My sessions', tick);
    await step('open a finished card', () => tap('[data-card=old1] .session-head'));
    await step('open History', () => tap('[data-card=old1] [data-act=hist]'));
    await step('tap the stats icon', () => tap('[data-tab=stats]'));
    await step('one idle minute on Stats', tick);
    await step('change stats filter / sort', () => { const b = w.document.querySelector('[data-act=sfmt][data-f="2v2"]'); if (b) b.click(); });
    await step('tap New session', () => tap('[data-tab=new]'));
    await step('one idle minute on New session', tick);
    await step('tap Live', () => tap('[data-tab=live]'));
    if (!opt.running) continue;
    await step('open Add match', () => tap('[data-card=r1] [data-act=add]'));
    await step('one idle minute with Add match open', tick);
    await step('close it', () => tap('[data-card=r1] .sheet [data-act=cancel]'));
    await step('live score +1', () => tap('[data-card=r1] .cinc'));
    await step('save a new match', async () => { tap('[data-card=r1] [data-act=add]'); tap('[data-act=mpair][data-n="0"]'); tap('[data-act=mwin][data-side=a]'); tap('[data-act=mloser][data-n="5"]'); tap('[data-act=savematch]'); });
  }
  process.exit(0);
})().catch(e => { console.log('FAILED', e.message); process.exit(1); });
