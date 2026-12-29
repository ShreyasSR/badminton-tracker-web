// ---------- results on cards and the player's own stats ----------
const signed = n => (n > 0 ? '+' : '') + n;
const record = (w, l, d) => `${w}–${l}${d ? ` · ${d} draw${d === 1 ? '' : 's'}` : ''}`;
const initials = name => name.split(/\s+/).map(w => w[0]).join('').slice(0, 2).toUpperCase();
const FACE_COLOURS = 8;
// Within one card everybody gets different initials and, up to eight players, a different colour.
function faceList(players) {
  const used = new Set();
  // the viewer first, so they are never hidden behind "+N"
  const two = x => x.name.trim().includes(' ') ? initials(x.name) : x.name.trim().slice(0, 2).toUpperCase();
  const count = {}, seen = new Set();
  players.forEach(x => { count[two(x)] = (count[two(x)] || 0) + 1; });
  // the viewer first, so they are never hidden behind "+N"
  return [...players].sort((a, b) => isMe(b) - isMe(a)).map(x => {
    const words = x.name.trim().split(/\s+/), last = words[words.length - 1];
    let text = two(x);
    // shared initials: show the start of the last name instead ("Th", "Tw")
    if (count[text] > 1) for (let n = 2; n <= last.length; n++) { text = last[0].toUpperCase() + last.slice(1, n).toLowerCase(); if (!seen.has(text)) break; }
    seen.add(text);
    let colour = [...x.name].reduce((n, c) => n + c.charCodeAt(0), 0) % FACE_COLOURS;
    for (let i = 0; used.has(colour) && i < FACE_COLOURS; i++) colour = (colour + 1) % FACE_COLOURS;
    used.add(colour);
    return {x, text, colour};
  });
}

function mySessionLine(p) {
  if (!me) return null;
  let w = 0, l = 0, d = 0, diff = 0;
  p.matches.filter(m => (m.status || 'completed') === 'completed').forEach(m => {
    const a = m.team_a.some(isMe), b = m.team_b.some(isMe);
    if (!a && !b) return;
    const [mine, theirs] = a ? [m.score_a, m.score_b] : [m.score_b, m.score_a];
    if (mine > theirs) w++; else if (mine < theirs) l++; else d++;
    diff += mine - theirs;
  });
  if (!(w + l + d)) return null;
  return {w, l, d, diff};
}
function cardResult(p, detail) {
  const mine = mySessionLine(p);
  const you = mine ? `<div class="res-me">You <b>${record(mine.w, mine.l, mine.d)}</b> · ${signed(mine.diff)} pts</div>` : '';
  const ended = sessionEnded(p.session);
  const rows = (p.standings || []).filter(r => r.played);
  const lead = rows.filter(r => r.played && rows[0] && sameRecord(r, rows[0]));
  const who = lead.length > 2 ? `${lead.length} players tied` : esc(lead.map(r => r.name).join(ended ? ' & ' : ', '));
  const winner = !lead.length || !lead[0].won ? '' : `<div class="res-top">${ended ? `🏆 ${lead.length > 1 ? 'Winners' : 'Winner'}: ` : 'Leading: '}<b>${who}</b> · ${record(lead[0].won, lead[0].lost, lead[0].drawn)}</div>`;
  if (detail) return (ended ? winner : '') + you;   // while it runs, the standings below already show the lead
  const all = faceList(p.players), shown = all.length > 6 ? all.slice(0, 5) : all;
  const faces = `<div class="faces" aria-label="Players: ${esc(p.players.map(x => x.name).join(', '))}">${shown.map(f => `<span class="${isMe(f.x) ? 'me' : 'f' + f.colour}" title="${esc(f.x.name)}">${esc(f.text)}</span>`).join('')}${all.length > shown.length ? `<span>+${all.length - shown.length}</span>` : ''}</div>`;
  return winner + you + faces;
}

const TOP_ROWS = 10, SHOWN_ROWS = 3, MIN_MATCHES = 3;
let statsFmt = 'all', statsFmtMore = false;
const statsMore = {partners: false, opponents: false};
const statsSort = {partners: {col: 'played', dir: -1}, opponents: {col: 'played', dir: -1}};
// Same ordering as the server: the chosen column, then more played, more won, name.
function topRows(list, {col, dir}) {
  const val = x => col === 'rate' ? x.won / x.played : x[col];
  const text = (a, b) => a < b ? -1 : a > b ? 1 : 0;
  return list.filter(x => x.played >= MIN_MATCHES).sort((x, y) => (val(x) - val(y)) * dir || y.played - x.played || y.won - x.won || text(x.name.toLowerCase(), y.name.toLowerCase()) || text(x.k, y.k)).slice(0, TOP_ROWS);
}
const rate = r => r.won / r.played;

// ---------- dates ----------
document.getElementById('view').addEventListener('change', e => {
  const f = e.target.dataset && e.target.dataset.mf;
  if (f) {
    matchFilters[f] = e.target.value ? {v: e.target.value, label: e.target.options[e.target.selectedIndex].textContent} : null;
    e.target.blur(); render(); return;
  }
  const k = e.target.dataset && e.target.dataset.sr;
  if (k) setRange(k === 'from' ? e.target.value : statsRange.from, k === 'to' ? e.target.value : statsRange.to);
});
const dayKey = at => { const d = new Date(at); return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`; };
const dayDate = key => new Date(key + 'T00:00');
const dayName = key => dayDate(key).toLocaleDateString([], {day: 'numeric', month: 'short'});
const rangeName = () => statsRange.from === statsRange.to ? dayName(statsRange.from) : `${dayName(statsRange.from)} – ${dayName(statsRange.to)}`;
async function loadRange() {
  const {from, to} = statsRange, end = dayDate(to);
  end.setDate(end.getDate() + 1);
  const t = await rpc('my_stats', {p_from: dayDate(from).toISOString(), p_to: end.toISOString()});
  if (statsRange.from !== from || statsRange.to !== to) return false;   // another choice was made meanwhile
  const changed = JSON.stringify(t) !== JSON.stringify(rangeStats);
  rangeStats = t;
  return changed;
}
async function setRange(from, to) {
  if (from && !to) to = from;
  if (to && !from) from = to;
  if (from > to) [from, to] = [to, from];
  statsRange = {from, to}; rangeStats = null; rangeError = ''; render();
  if (!from) return;
  try { await loadRange(); } catch (e) { rangeError = e.message; }
  render();
}
// One bar for each day played, the last 10 days.
function dayChart(trend) {
  const days = new Map();
  trend.forEach(x => { const k = dayKey(x.at), d = days.get(k) || {k, played: 0, won: 0}; d.played += x.played; d.won += x.won; days.set(k, d); });
  const list = [...days.values()].slice(-10);
  if (!list.length) return '';
  const picked = d => !!statsRange.from && d.k >= statsRange.from && d.k <= statsRange.to;
  return `<div class="trend ${list.some(picked) ? 'picked' : ''}" role="group" aria-label="Win rate by day, oldest first">${list.map(d => `<button type="button" class="${picked(d) ? 'on' : ''}" aria-pressed="${picked(d)}" data-act="sday" data-d="${d.k}" aria-label="${dayName(d.k)}: ${d.won} of ${d.played} won" title="${dayName(d.k)}: ${d.won} of ${d.played} won"><b>${Math.round(100 * rate(d))}</b><i style="height:${Math.max(3, Math.round(56 * rate(d)))}px"></i></button>`).join('')}</div>
    <div class="ends mute small"><span>${dayName(list[0].k)}</span><span>Win %, tap a day</span><span>${list.length > 1 ? dayName(list[list.length - 1].k) : ''}</span></div>`;
}
function statsHead() {
  const r = statsRange;
  const input = (k, label) => `<label>${label}<input type="date" data-sr="${k}" value="${r[k]}" max="${dayKey(Date.now())}"></label>`;
  return `<div class="shd"><h3>${r.from ? `Stats for ${esc(rangeName())}` : 'Overall Stats'}</h3>
      <button type="button" class="sec sm" data-act="srange" aria-expanded="${rangeOpen}">${r.from ? esc(rangeName()) : 'All dates'} ▾</button></div>
    ${rangeOpen ? `<div class="daterange">${input('from', 'From')}${input('to', 'To')}</div>` : ''}
    ${r.from ? '<button type="button" class="ghost act" data-act="sall">‹ Back to overall</button>' : ''}`;
}
// ---------- the matches behind the figures, newest first, ten at a time ----------
let matchPages = {};
// Filters inside Recent matches. Each is {v, label}, or null for any.
const matchFilters = {partner: null, result: null, venue: null};
let matchOptions = {partners: [], venues: []}, partnersOpen = true;
const matchKey = () => [statsFmt, statsRange.from, statsRange.to, ...Object.values(matchFilters).map(f => f && f.v)].join('|');
async function loadMatches() {
  const key = matchKey(), page = matchPages[key] || (matchPages[key] = {list: [], total: null});
  if (page.busy || (page.total !== null && page.list.length >= page.total)) return;
  page.busy = true; page.error = '';
  const args = {p_format: statsFmt, p_offset: page.list.length};
  Object.entries(matchFilters).forEach(([k, f]) => { if (f) args['p_' + k] = f.v; });
  if (statsRange.from) {
    const end = dayDate(statsRange.to); end.setDate(end.getDate() + 1);
    Object.assign(args, {p_from: dayDate(statsRange.from).toISOString(), p_to: end.toISOString()});
  }
  try {
    const got = await rpc('my_matches', args);
    page.total = got.matches.length ? got.total : page.list.length;
    matchOptions = {partners: got.partners || [], venues: got.venues || []};
    page.list.push(...got.matches.filter(m => !page.list.some(x => x.id === m.id)));
  } catch (e) { page.error = e.message; }
  page.busy = false;
  if (tab === 'stats' && matchPages[key] === page) render();
}
let moreWatch = null;
function watchMore() {
  if (moreWatch) moreWatch.disconnect();
  if (!window.IntersectionObserver) return;
  const end = document.querySelector('[data-mmore]');
  if (!end) return;
  moreWatch = new IntersectionObserver(seen => { if (seen.some(x => x.isIntersecting)) loadMatches(); }, {rootMargin: '0px 0px 300px'});
  moreWatch.observe(end);
}
function matchList() {
  const page = matchPages[matchKey()];
  setTimeout(() => { if (!matchPages[matchKey()]) loadMatches(); else watchMore(); }, 0);
  const title = statsRange.from ? 'Matches' : 'Recent matches';
  const select = (k, any, options) => {
    const f = matchFilters[k];
    // keep what was chosen listed, even when these dates have none of it
    const all = !f || options.some(o => o[0] === f.v) ? options : [[f.v, f.label], ...options];
    return `<select data-mf="${k}" class="${f ? 'on' : ''}" aria-label="Filter by ${k}"><option value="">${any}</option>${all.map(([v, label]) => `<option value="${esc(v)}" ${f && f.v === v ? 'selected' : ''}>${esc(label)}</option>`).join('')}</select>`;
  };
  const filtered = Object.values(matchFilters).some(Boolean);
  const bar = `<div class="mfilters">${select('partner', 'Partner', matchOptions.partners.map(x => [x.k, x.name]))}${select('result', 'Result', [['W', 'Won'], ['L', 'Lost'], ['D', 'Draw']])}${select('venue', 'Venue', matchOptions.venues.map(x => [x.id, x.name]))}</div>
    ${filtered ? '<button type="button" class="ghost act" data-act="mfclear">Clear filters</button>' : ''}`;
  const note = text => section(title, {body: `${bar}<div class="sec-body"><p class="mute" style="margin:0">${text}</p></div>`});
  if (!page || page.total === null) return note(page && page.error ? `Couldn't load matches. ${esc(page.error)} <button type="button" class="ghost act" data-act="mmore">Try again</button>` : 'Loading…');
  if (!page.total) return note(filtered ? 'No matches with these filters.' : 'No matches.');
  const names = a => a.map(esc).join(' &amp; ');
  const side = (cls, label, score) => `<div class="side2 ${cls}"><span class="tn">${label}</span><span class="ts">${score}</span></div>`;
  let session = '';
  const rows = page.list.map(m => {
    const head = m.session === session ? '' : `<div class="mday mute small">${esc(new Date(m.at).toLocaleDateString([], {weekday: 'short', day: 'numeric', month: 'short'}))}${m.venue ? ' · ' + esc(m.venue) : ''}</div>`;
    session = m.session;
    const you = ['You', ...m.mine.map(esc)].join(' &amp; '), them = names(m.theirs);
    const draw = m.pf === m.pa, won = m.pf > m.pa;
    const top = draw || won ? [you, m.pf] : [them, m.pa], bottom = draw || won ? [them, m.pa] : [you, m.pf];
    return `${head}<div class="m m2">${draw ? '<span class="badge sched">Draw</span>' : `<span class="sr">${won ? 'Won' : 'Lost'} ${m.pf} – ${m.pa}</span>`}<div class="mgrid">${side(draw ? '' : 'win', top[0], top[1])}${side(draw ? '' : 'lose', bottom[0], bottom[1])}</div></div>`;
  }).join('');
  const more = page.list.length < page.total ? `<div class="mmore" data-mmore><button type="button" class="ghost act" data-act="mmore">${page.error ? 'Try again' : page.busy ? 'Loading…' : 'Show more'}</button></div>` : '';
  return section(title, {count: page.total, body: `${bar}<div class="sec-body flush">${rows}${more}</div>`});
}
const ICON_STATS = '<svg viewBox="0 0 24 24" width="20" height="20" fill="currentColor" aria-hidden="true"><path d="M4 20h16v2H2V2h2v18zm3-9h3v7H7v-7zm5-5h3v12h-3V6zm5 8h3v4h-3v-4z"/></svg>';
function renderStats() {
  const all = myStats && myStats.formats && myStats.formats.all;
  if (!me) return '';
  if (!all || !all.played) return `<div class="empty"><b>${all ? 'No stats yet' : 'Loading your stats…'}</b>${all ? 'Your record shows up after your first completed match.' : ''}</div>`;
  const source = statsRange.from ? rangeStats : myStats;
  const t = (source && source.formats[statsFmt]) || {played: 0};   // an older database may not send every format
  const overall = myStats.formats[statsFmt] || {};
  const rare = statsFmtMore || statsFmt === '2v1' || statsFmt === '1v2';
  const fbtn = ([f, label]) => `<button type="button" class="${statsFmt === f ? 'on' : ''}" aria-pressed="${statsFmt === f}" data-act="sfmt" data-f="${f}">${label}</button>`;
  const filters = `<div class="seg fseg" role="group" aria-label="Match format">${[['all', 'All'], ['1v1', 'Singles'], ['2v2', 'Doubles']].map(fbtn).join('')}<button type="button" data-act="sfmore" aria-expanded="${rare}">More</button></div>${rare ? `<div class="seg fseg" role="group" aria-label="Other formats">${[['2v1', '2v1'], ['1v2', '1v2']].map(fbtn).join('')}</div>` : ''}`;
  const wrap = inner => `<div class="page statcard">${filters}${statsHead()}${dayChart(overall.trend || [])}${inner}</div>`;
  const kind = statsFmt === '1v1' ? 'singles ' : statsFmt === '2v2' ? 'doubles ' : statsFmt === 'all' ? '' : statsFmt + ' ';
  if (!source) return wrap(rangeError ? `<p class="err" role="alert">Couldn't load these dates. ${esc(rangeError)}</p>` : '<p class="mute">Loading…</p>');
  if (!t.played) return wrap(`<p class="mute">No completed ${kind}matches ${statsRange.from ? 'on these dates' : 'yet'}.</p>`);
  const pct = r => Math.round(100 * rate(r)) + '%';
  const best = t.best_partner, tough = t.toughest_opponent;
  const tile = (value, label) => `<div class="tile"><b>${value}</b><span>${label}</span></div>`;
  const streak = t.streak ? `${t.streak.count} ${t.streak.result === 'W' ? 'win' : t.streak.result === 'L' ? 'loss' : 'draw'}${t.streak.count === 1 ? '' : t.streak.result === 'L' ? 'es' : 's'}` : '–';
  const table = (key, title, list) => {
    if (!list.some(x => x.played >= MIN_MATCHES)) return `<h3 class="stat-h">${title}</h3><p class="mute small">${key === 'partners' && (statsFmt === '1v1' || statsFmt === '1v2') ? 'You played alone, so there are no partners.' : `No one yet: play ${MIN_MATCHES} matches ${key === 'partners' ? 'with' : 'against'} the same player.`}</p>`;
    const sort = statsSort[key], rows = topRows(list, sort), extra = rows.length - SHOWN_ROWS;
    const th = (col, label) => `<th aria-sort="${sort.col === col ? (sort.dir < 0 ? 'descending' : 'ascending') : 'none'}"><button type="button" class="sortb ${sort.col === col ? 'on' : ''}" data-act="ssort" data-t="${key}" data-c="${col}">${label}<i>${sort.col === col ? (sort.dir < 0 ? '▼' : '▲') : ''}</i></button></th>`;
    return `<h3 class="stat-h">${title}</h3><div data-top="${key}"><table class="stand"><tr><th class="name">Player</th>${th('played', 'P')}${th('won', 'W')}${th('rate', 'Win%')}</tr>${(statsMore[key] ? rows : rows.slice(0, SHOWN_ROWS)).map(x => `<tr><td class="name">${esc(x.name)}</td><td>${x.played}</td><td>${x.won}</td><td>${pct(x)}</td></tr>`).join('')}</table>${extra > 0 ? `<button type="button" class="ghost act" data-act="smore" data-t="${key}" aria-expanded="${statsMore[key]}">${statsMore[key] ? 'Show less' : `Show ${extra} more`}</button>` : ''}</div>`;
  };
  const callout = (label, x) => `<div class="callout"><span>${label}</span><b>${esc(x.name)}</b><span>You've won ${x.won} of ${x.played}</span></div>`;
  const alone = statsFmt === '1v1' || statsFmt === '1v2';
  // Someone you usually beat is not a tough opponent.
  const hard = tough && tough.won * 2 <= tough.played;
  const cards = (best ? callout('Best partner', best) : alone ? '' : '<div class="callout"><span>Best partner</span><span>Play 3 matches with the same partner to see this.</span></div>') + (hard ? callout('Toughest opponent', tough) : '');
  const callouts = cards ? `<div class="callouts">${cards}</div>` : '';
  const body = `
    <div class="tiles">${tile(pct(t), 'win rate')}${tile(record(t.won, t.lost, 0), t.drawn ? `${t.drawn} drawn` : 'won – lost')}${tile(signed(t.points_for - t.points_against), 'point difference')}</div>
    <div class="form" aria-label="Last results, oldest to newest"><span class="mute small">Oldest</span>${[...t.form].reverse().map(r => `<i class="${r}">${r}</i>`).join('')}<span class="mute small">Newest</span></div>
    <p class="mute small" style="margin:6px 0 0">${t.streak && t.streak.result === 'W' && t.streak.count > 1 && t.streak.count === t.best_win_streak ? `<b>${t.streak.count}-win streak</b>, your best yet` : `Current streak: <b>${streak}</b> · Best winning streak: <b>${t.best_win_streak}</b>`} · ${t.played} matches in ${t.sessions} session${t.sessions === 1 ? '' : 's'}</p>
    ${section(`<button type="button" class="sectog" data-act="spo" aria-expanded="${partnersOpen}">Partners &amp; opponents <i>${partnersOpen ? '▴' : '▾'}</i></button>`, {cls: 'tog', body: !partnersOpen ? '' : `<div class="sec-body">${callouts}<p class="mute small fine">Only players from ${MIN_MATCHES} or more matches are listed.</p>
    ${table('partners', 'Partners', t.partners)}${table('opponents', 'Opponents', t.opponents)}</div>`})}
    ${matchList()}`;
  return wrap(body);
}
