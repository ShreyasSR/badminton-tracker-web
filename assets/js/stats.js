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

const TOP_ROWS = 10, SHOWN_ROWS = 5, MIN_MATCHES = 3;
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
const ICON_STATS = '<svg viewBox="0 0 24 24" width="20" height="20" fill="currentColor" aria-hidden="true"><path d="M4 20h16v2H2V2h2v18zm3-9h3v7H7v-7zm5-5h3v12h-3V6zm5 8h3v4h-3v-4z"/></svg>';
function renderStats() {
  const all = myStats && myStats.formats && myStats.formats.all;
  if (!me) return '';
  if (!all || !all.played) return `<div class="empty"><b>${all ? 'No stats yet' : 'Loading your stats…'}</b>${all ? 'Your record shows up after your first completed match.' : ''}</div>`;
  const t = myStats.formats[statsFmt] || {played: 0};   // an older database may not send every format
  const rare = statsFmtMore || statsFmt === '2v1' || statsFmt === '1v2';
  const fbtn = ([f, label]) => `<button type="button" class="${statsFmt === f ? 'on' : ''}" aria-pressed="${statsFmt === f}" data-act="sfmt" data-f="${f}">${label}</button>`;
  const filters = `<div class="seg fseg" role="group" aria-label="Match format">${[['all', 'All'], ['1v1', 'Singles'], ['2v2', 'Doubles']].map(fbtn).join('')}<button type="button" data-act="sfmore" aria-expanded="${rare}">More</button></div>${rare ? `<div class="seg fseg" role="group" aria-label="Other formats">${[['2v1', '2v1'], ['1v2', '1v2']].map(fbtn).join('')}</div>` : ''}`;
  const wrap = inner => `<div class="page statcard">${filters}${inner}</div>`;
  if (!t.played) return wrap(`<p class="mute">No completed ${statsFmt === '1v1' ? 'singles' : statsFmt === '2v2' ? 'doubles' : statsFmt === 'all' ? '' : statsFmt} matches yet.</p>`);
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
  const trend = t.trend || [];
  const day = at => new Date(at).toLocaleDateString([], {day: 'numeric', month: 'short'});
  const chart = trend.length < 5 ? ''
    : `<h3 class="stat-h">Win rate by session</h3><div class="trend" role="img" aria-label="Win rate by session, oldest first: ${trend.map(x => `${day(x.at)} ${pct(x)}`).join(', ')}">${trend.map(x => `<span title="${day(x.at)}: ${x.won} of ${x.played} won"><b>${Math.round(100 * rate(x))}</b><i style="height:${Math.max(3, Math.round(56 * rate(x)))}px"></i></span>`).join('')}</div><div class="ends mute small"><span>${day(trend[0].at)}</span><span>${day(trend[trend.length - 1].at)}</span></div>`;
  const body = `
    <div class="tiles">${tile(pct(t), 'win rate')}${tile(record(t.won, t.lost, 0), t.drawn ? `${t.drawn} drawn` : 'won – lost')}${tile(signed(t.points_for - t.points_against), 'point difference')}</div>
    <div class="form" aria-label="Last results, oldest to newest"><span class="mute small">Oldest</span>${[...t.form].reverse().map(r => `<i class="${r}">${r}</i>`).join('')}<span class="mute small">Newest</span></div>
    <p class="mute small" style="margin:6px 0 0">${t.streak && t.streak.result === 'W' && t.streak.count > 1 && t.streak.count === t.best_win_streak ? `<b>${t.streak.count}-win streak</b>, your best yet` : `Current streak: <b>${streak}</b> · Best winning streak: <b>${t.best_win_streak}</b>`} · ${t.played} matches in ${t.sessions} session${t.sessions === 1 ? '' : 's'}</p>
    ${chart}
    ${callouts}
    <p class="mute small fine">Only players from ${MIN_MATCHES} or more matches are listed.</p>
    ${table('partners', 'Partners', t.partners)}${table('opponents', 'Opponents', t.opponents)}`;
  return wrap(body);
}
