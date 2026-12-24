// ---------- results on cards and the player's own stats ----------
const signed = n => (n > 0 ? '+' : '') + n;
const record = (w, l, d) => `${w}–${l}${d ? ` · ${d} draw${d === 1 ? '' : 's'}` : ''}`;
const initials = name => name.split(/\s+/).map(w => w[0]).join('').slice(0, 2).toUpperCase();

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
function cardResult(p) {
  const rows = p.standings || [];
  const lead = rows.filter(r => r.played && rows[0] && sameRecord(r, rows[0]));
  const winner = !lead.length || !lead[0].won ? '' : `<div class="res-top">🏆 <b>${lead.length > 2 ? `${lead.length} players tied` : esc(lead.map(r => r.name).join(', '))}</b>${lead.length === 2 ? ' (tied)' : ''} · ${lead[0].won} win${lead[0].won === 1 ? '' : 's'} of ${lead[0].played}</div>`;
  const mine = mySessionLine(p);
  const you = mine ? `<div class="res-me">You <b>${record(mine.w, mine.l, mine.d)}</b> · ${signed(mine.diff)} pts</div>` : '';
  const faces = `<div class="faces" aria-label="Players: ${esc(p.players.map(x => x.name).join(', '))}">${p.players.slice(0, 8).map(x => `<span class="${isMe(x) ? 'me' : ''}" title="${esc(x.name)}">${esc(initials(x.name))}</span>`).join('')}${p.players.length > 8 ? `<span>+${p.players.length - 8}</span>` : ''}</div>`;
  return winner + you + faces;
}

const TOP_ROWS = 10, SHOWN_ROWS = 5;
let statsFmt = 'all';
const statsMore = {partners: false, opponents: false};
const statsSort = {partners: {col: 'played', dir: -1}, opponents: {col: 'played', dir: -1}};
// Same ordering as the server: the chosen column, then more played, more won, name.
function topRows(list, {col, dir}) {
  const val = x => col === 'rate' ? x.won / x.played : x[col];
  const text = (a, b) => a < b ? -1 : a > b ? 1 : 0;
  return [...list].sort((x, y) => (val(x) - val(y)) * dir || y.played - x.played || y.won - x.won || text(x.name.toLowerCase(), y.name.toLowerCase()) || text(x.k, y.k)).slice(0, TOP_ROWS);
}
const rate = r => r.won / r.played;
const ICON_STATS = '<svg viewBox="0 0 24 24" width="20" height="20" fill="currentColor" aria-hidden="true"><path d="M4 20h16v2H2V2h2v18zm3-9h3v7H7v-7zm5-5h3v12h-3V6zm5 8h3v4h-3v-4z"/></svg>';
function renderStats() {
  const all = myStats && myStats.formats && myStats.formats.all;
  if (!me) return '';
  if (!all || !all.played) return `<div class="empty"><b>${all ? 'No stats yet' : 'Loading your stats…'}</b>${all ? 'Your record shows up after your first completed match.' : ''}</div>`;
  const t = myStats.formats[statsFmt] || {played: 0};   // an older database may not send every format
  const filters = `<div class="seg fseg" role="group" aria-label="Match format">${['all', '1v1', '2v1', '1v2', '2v2'].map(f => `<button type="button" class="${statsFmt === f ? 'on' : ''}" aria-pressed="${statsFmt === f}" data-act="sfmt" data-f="${f}">${f === 'all' ? 'All' : f}</button>`).join('')}</div>`;
  const wrap = inner => `<div class="card statcard">${section('Your stats', {body: `<div class="sec-body">${filters}${inner}</div>`})}</div>`;
  if (!t.played) return wrap(`<p class="mute">No completed ${statsFmt} matches yet.</p>`);
  const pct = r => Math.round(100 * rate(r)) + '%';
  const best = t.best_partner, tough = t.toughest_opponent;
  const tile = (value, label) => `<div class="tile"><b>${value}</b><span>${label}</span></div>`;
  const streak = t.streak ? `${t.streak.count} ${t.streak.result === 'W' ? 'win' : t.streak.result === 'L' ? 'loss' : 'draw'}${t.streak.count === 1 ? '' : t.streak.result === 'L' ? 'es' : 's'}` : '–';
  const table = (key, title, list) => {
    if (!list.length) return `<h3 class="stat-h">${title}</h3><p class="mute small">${key === 'partners' && (statsFmt === '1v1' || statsFmt === '1v2') ? 'You played alone, so there are no partners.' : 'Nothing yet.'}</p>`;
    const sort = statsSort[key], rows = topRows(list, sort), extra = rows.length - SHOWN_ROWS;
    const th = (col, label) => `<th aria-sort="${sort.col === col ? (sort.dir < 0 ? 'descending' : 'ascending') : 'none'}"><button type="button" class="sortb ${sort.col === col ? 'on' : ''}" data-act="ssort" data-t="${key}" data-c="${col}">${label}<i>${sort.col === col ? (sort.dir < 0 ? '▼' : '▲') : ''}</i></button></th>`;
    return `<h3 class="stat-h">${title}</h3><div data-top="${key}"><table class="stand"><tr><th class="name">Player</th>${th('played', 'P')}${th('won', 'W')}${th('rate', 'Win%')}</tr>${(statsMore[key] ? rows : rows.slice(0, SHOWN_ROWS)).map(x => `<tr><td class="name">${esc(x.name)}</td><td>${x.played}</td><td>${x.won}</td><td>${pct(x)}</td></tr>`).join('')}</table>${extra > 0 ? `<button type="button" class="ghost act" data-act="smore" data-t="${key}" aria-expanded="${statsMore[key]}">${statsMore[key] ? 'Show less' : `Show ${extra} more`}</button>` : ''}</div>`;
  };
  const callout = (label, x) => x ? `<div class="callout"><span>${label}</span><b>${esc(x.name)}</b><span>${x.won} of ${x.played} won</span></div>` : '';
  const body = `
    <div class="tiles">${tile(pct(t), 'win rate')}${tile(record(t.won, t.lost, 0), t.drawn ? `${t.drawn} drawn` : 'won – lost')}${tile(signed(t.points_for - t.points_against), 'points')}</div>
    <div class="form" aria-label="Last results, newest first"><span class="mute small">Latest</span>${t.form.map(r => `<i class="${r}">${r}</i>`).join('')}</div>
    <p class="mute small" style="margin:6px 0 0">Current streak: <b>${streak}</b> · Best winning streak: <b>${t.best_win_streak}</b> · ${t.played} matches in ${t.sessions} session${t.sessions === 1 ? '' : 's'}</p>
    ${best || tough ? `<div class="callouts">${callout('Best partner', best)}${callout('Toughest opponent', tough)}</div>` : ''}
    ${table('partners', 'Partners', t.partners)}${table('opponents', 'Opponents', t.opponents)}`;
  return wrap(body);
}
