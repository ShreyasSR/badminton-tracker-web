// ---------- match entry: pairings, winner + loser's score, save ----------
const ICON_X = '<svg viewBox="0 0 24 24" width="18" height="18" fill="currentColor" aria-hidden="true"><path d="M19 6.41 17.59 5 12 10.59 6.41 5 5 6.41 10.59 12 5 17.59 6.41 19 12 13.41 17.59 19 19 17.59 13.41 12z"/></svg>';
const TARGETS = [21, 15, 11];
const targetOf = id => { try { return +localStorage.getItem('bt-target:' + id) || 21; } catch (e) { return 21; } };
const setTarget = (id, t) => { try { localStorage.setItem('bt-target:' + id, String(t)); } catch (e) {} };
const winnerScore = (loser, target) => loser <= target - 2 ? target : Math.min(30, loser + 2);

const sessionEnded = g => g.status === 'closed' || Date.now() >= new Date(g.ends_at);
function pickablePlayers(p, s) {
  const g = p.session, keep = new Set(s.keep || []), ended = sessionEnded(g);
  const ok = x => g.backdated ? true : ended ? (x.attended && !x.no_show) : x.here;
  return p.players.filter(x => x.user_id && (ok(x) || keep.has(x.user_id)));
}
// The three doubles line-ups of four players, in a fixed order.
function pairings(parts) {
  const [a, b, c, d] = [...parts].sort((x, y) => byName(x.name, y.name));
  return [[[a, b], [c, d]], [[a, c], [b, d]], [[a, d], [b, c]]];
}
const teamKey = team => team.map(x => x.user_id).sort().join();
const lineKey = (a, b) => [teamKey(a), teamKey(b)].sort().join('|');
const selOf = (a, b) => Object.fromEntries([...a.map(x => [x.user_id, 'A']), ...b.map(x => [x.user_id, 'B'])]);

const mineOn = () => preselectOn();
// The signed-in user's latest match here, if all its players can be listed.
function myLast(p) {
  const m = [...p.matches].reverse().find(x => [...x.team_a, ...x.team_b].some(isMe));
  if (!m) return {why: "you haven't played in this session yet"};
  const listed = new Set(pickablePlayers(p, {keep: []}).map(x => x.user_id));
  const out = [...m.team_a, ...m.team_b].filter(x => !listed.has(x.user_id));
  return out.length ? {why: `${names(out)} is not checked in`} : {sel: selOf(m.team_a, m.team_b)};
}
const preselectOn = () => { try { return localStorage.getItem('bt-preselect') !== '0'; } catch (e) { return true; } };
const setPreselect = v => { try { localStorage.setItem('bt-preselect', v ? '1' : '0'); } catch (e) {} };
// Selection for a new match, unless pre-selection is switched off. With at most four players:
// then the last line-up, or for "Next match" the one after it.
function startSelection(p, next) {
  const parts = pickablePlayers(p, {keep: []});
  const last = p.matches.length ? p.matches[p.matches.length - 1] : null;
  if (parts.length > 4) return (mineOn() && myLast(p).sel) || {};
  if (!preselectOn() || !last) return {};
  const listed = new Set(parts.map(x => x.user_id));
  if (![...last.team_a, ...last.team_b].every(x => listed.has(x.user_id))) return {};
  if (next && parts.length === 4 && last.team_a.length === 2) {
    const list = pairings(parts), i = list.findIndex(([a, b]) => lineKey(a, b) === lineKey(last.team_a, last.team_b));
    if (i >= 0) return selOf(...list[(i + 1) % 3]);
  }
  return selOf(last.team_a, last.team_b);
}
// Live and Schedule only make sense while play can still happen.
function canChooseState(p, s) {
  const g = p.session, m = s.editMatch && p.matches.find(x => x.id === s.editMatch);
  return !g.backdated && !sessionEnded(g) && !(m && (m.status || 'completed') === 'completed');
}
const sideCount = (sel, k) => Object.values(sel).filter(v => v === k).length;
// The kind of match a selection is ('2v1' is a 1v2 the other way round).
const kindOf = sel => { const a = sideCount(sel, 'A'), b = sideCount(sel, 'B'); return a === 1 && b === 1 ? '1v1' : a + b === 3 ? '1v2' : '2v2'; };
// The kind in force: what was chosen, limited to what the listed players allow.
const kindFor = (s, listed) => listed <= 2 ? '1v1' : listed === 3 && s.kind === '2v2' ? '1v2' : s.kind;
// Places per side. In 1v2 the pair sits on B unless A already has two.
const places = (kind, sel) => kind === '1v1' ? {A: 1, B: 1} : kind === '2v2' ? {A: 2, B: 2} : sideCount(sel, 'A') >= 2 ? {A: 2, B: 1} : {A: 1, B: 2};
function openMatchForm(p, s, {next = false, sel = null} = {}) {
  const picked = sel || startSelection(p, next);
  Object.assign(s, {mode: 'match', editMatch: null, sel: picked, sa: '', sb: '', err: '', mstatus: 'completed', auto: false, keep: sel ? Object.keys(sel) : [],
    vnote: null, vuse: '', win: null, more: false, chips: false, saved: null, slot: null, kind: Object.keys(picked).length ? kindOf(picked) : '2v2'});
}

// The teams must match the kind shown on the switch. In 1v2 either side may be the pair.
function shapeProblem(kind, a, b) {
  if (!a || !b) return '';
  if (kind === '2v2' && a + b < 4) return `2v2 needs ${a + b === 3 ? 'one more player' : 'two players on each side'}. Add ${a + b === 3 ? 'one' : 'them'}, or choose ${a + b === 3 ? '1v2' : '1v1'}.`;
  if (kind === '1v2' && a + b !== 3) return '1v2 needs one player on one side and two on the other.';
  if (kind === '1v1' && a + b !== 2) return '1v1 needs one player on each side.';
  return '';
}
// Scores filled by "Mark winner" belong to the old teams, so they go when the teams change.
function teamsChanged(s) {
  if (s.win) { s.sa = ''; s.sb = ''; }
  s.win = null; s.err = '';
}
const teamsOf = (p, s) => {
  const parts = pickablePlayers(p, s);
  return {parts, A: parts.filter(x => s.sel[x.user_id] === 'A'), B: parts.filter(x => s.sel[x.user_id] === 'B')};
};
function saveState(p, s) {
  const {parts, A, B} = teamsOf(p, s);
  const teams = A.length >= 1 && A.length <= 2 && B.length >= 1 && B.length <= 2 && !shapeProblem(kindFor(s, parts.length), A.length, B.length);
  const sa = +s.sa, sb = +s.sb;
  const scores = s.mstatus !== 'completed' || (s.sa !== '' && s.sb !== '' && (sa > 0 || sb > 0));
  const label = !teams ? 'Choose a line-up' : !scores ? 'Enter the score' : s.editMatch ? 'Save changes' : s.mstatus === 'scheduled' ? 'Schedule match' : s.mstatus === 'live' ? 'Start live match' : `Save ${sa}–${sb}`;
  return {ready: teams && scores, label};
}
function paintSave(id) {
  const s = G(id), p = sessionById(id), b = document.querySelector(`[data-card="${id}"] [data-act="savematch"]`);
  if (!p || !b) return;
  const st = saveState(p, s);
  b.textContent = st.label; b.classList.toggle('off', !st.ready); b.setAttribute('aria-disabled', String(!st.ready));
}

function loserPicker(s, id) {
  if (s.mstatus !== 'completed' || !s.win) return '';
  const t = targetOf(id), loserNow = s.win === 'a' ? s.sb : s.sa;
  const chip = n => `<button type="button" class="num ${loserNow !== '' && +loserNow === n ? 'on' : ''}" data-act="mloser" data-g="${id}" data-n="${n}">${n}</button>`;
  const low = Array.from({length: t - 1}, (_, i) => chip(i)).join('');
  const high = Array.from({length: 30 - (t - 1)}, (_, i) => chip(t - 1 + i)).join('');
  return `<div class="row" style="justify-content:space-between;margin:12px 0 6px"><label class="lbl" style="margin:0">Loser's score</label>
      <div class="targets" role="group" aria-label="Points to win">${TARGETS.map(x => `<button type="button" class="${x === t ? 'on' : ''}" data-act="mtarget" data-g="${id}" data-n="${x}">to ${x}</button>`).join('')}</div></div>
    <div class="nums">${low}<button type="button" class="num more" data-act="mmore" data-g="${id}">${s.more ? 'Less' : 'Deuce…'}</button></div>
    <div class="nums" ${s.more ? '' : 'hidden'}>${high}</div>`;
}

function matchForm(p, s) {
  const g = p.session, id = g.id;
  const ended = sessionEnded(g);
  const {parts, A, B} = teamsOf(p, s);
  const notAll = p.players.some(x => x.user_id && !parts.includes(x));
  const note = g.backdated ? 'Past session: every participant is listed.' : ended ? `The session has ended. Players who attended are shown.${g.in_grace ? ' Matches can be added until ' + fmtT(g.expires_at) + '.' : ''}`
    : !parts.length ? 'No one is checked in yet. An organiser needs to check players in (under Manage) before a match can be created.' : notAll ? 'Only checked-in players are shown here. An organiser needs to check in the others.' : '';
  const seg = ['completed', 'live', 'scheduled'].map(k => `<button type="button" class="${s.mstatus === k ? 'on' : ''}" data-act="mstatus" data-g="${id}" data-s="${k}">${k === 'scheduled' ? 'Schedule' : k[0].toUpperCase() + k.slice(1)}</button>`).join('');

  const mine = vs && vs.gid === id ? vs : null, vbusy = !!mine && mine.phase === 'busy';
  const canVoice = !s.editMatch && can(me, 'voice_matches');
  const micBtn = !canVoice ? '' : mine && mine.phase === 'rec' ? `<button class="ibtn say rec" type="button" data-act="mvoice" data-g="${id}" title="Stop recording" aria-label="Stop recording">${ICON_STOP}<span>Stop</span></button>`
    : vbusy ? `<button class="ibtn say" type="button" disabled aria-label="Working"><span class="spin"></span></button>`
    : `<button class="ibtn say" type="button" data-act="mvoice" data-g="${id}" ${voiceSupported() ? 'title="Say the result, e.g. Anish Naveen 21, Shreyas Yeshwanth 10" aria-label="Enter by voice"' : 'disabled title="Voice entry isn\'t supported in this browser" aria-label="Voice entry not supported"'}>${ICON_MIC}<span>Say the result</span></button>`;
  const vstrip = mine ? (mine.phase === 'rec'
    ? `<div class="vstat rec" role="status"><span class="recdot"></span><span>Listening… <b data-vleft>${mine.left}</b>s left. Say both teams and their scores, then tap Stop.</span></div>`
    : `<div class="vstat" role="status"><span class="spin"></span><span>Understanding what you said…</span><span class="vbar"></span></div>`) : '';

  const mode = kindFor(s, parts.length), max = places(mode, s.sel);
  const kinds = ['2v2', '1v1', '1v2'].filter(k => k !== '2v2' || parts.length >= 4);
  const kindSwitch = parts.length < 3 ? '' : `<div class="seg kind" role="group" aria-label="Kind of match">${kinds.map(k => `<button type="button" class="${mode === k ? 'on' : ''}" aria-pressed="${mode === k}" data-act="mkind" data-g="${id}" data-v="${k}">${k}</button>`).join('')}</div>`;
  const quad = !s.editMatch && parts.length === 4 && mode === '2v2';
  const current = A.length === 2 && B.length === 2 ? lineKey(A, B) : '';
  const none = !A.length && !B.length;
  const cards = !quad ? '' : `<div class="pairs" ${none ? '' : 'hidden'}>${pairings(parts).map(([x, y], i) => `<button type="button" class="pairc ${current === lineKey(x, y) ? 'on' : ''}" data-act="mpair" data-g="${id}" data-n="${i}">
      <span>${esc(names(x))}</span><em>vs</em><span>${esc(names(y))}</span></button>`).join('')}</div>
    <button type="button" class="ghost act" data-act="mchips" data-g="${id}" ${none ? '' : 'hidden'}>${s.chips ? 'Hide player list' : 'Choose manually'}</button>`;
  const am = isOrganiserOf(p) && att[id] ? new Map(att[id].players.map(x => [x.user_id, x])) : null;
  const due = x => am && am.get(x.user_id) && am.get(x.user_id).diff !== null && am.get(x.user_id).diff <= -0.5 ? '<span class="due">due</span>' : '';
  // Selected players leave the list and sit in their team's box.
  const pool = parts.filter(x => !s.sel[x.user_id]);
  const picked = A.length + B.length;
  const showPool = pool.length && (!quad || s.chips || picked);
  const full = A.length >= max.A && B.length >= max.B;
  const need = A.length < max.A ? `Pick ${max.A - A.length} for Team A` : `Pick ${Math.max(0, max.B - B.length)} for Team B`;
  const chips = `<div ${showPool && !full ? '' : 'hidden'}><p class="mute small" style="margin:6px 0 8px">${need}</p>
    <div class="pgrid">${pool.map(x => `<button class="chip" type="button" title="${esc(x.name)}" data-act="pick" data-g="${id}" data-u="${x.user_id}" ${full ? 'disabled' : ''}><span class="nm">${esc(x.name)}</span>${due(x)}</button>`).join('')}</div></div>`;
  const done = s.mstatus === 'completed' && A.length && B.length;
  const pill = (x, side) => `<span class="tpill ${side}"><button class="chip ${side}" type="button" title="Change ${esc(x.name)}" data-act="slot" data-g="${id}" data-u="${x.user_id}"><span class="nm">${esc(x.name)}</span></button></span>`;
  const scoreBox = (side, key, team) => {
    const k = side.toLowerCase();
    return `<div class="tscore side ${side} ${done && s.win === k ? 'won' : ''}">
    ${team.length ? [...team].sort((x, y) => byName(x.name, y.name)).map(x => pill(x, side)).join('') : `<span class="tlabel">Team ${side}</span>`}
    <input type="number" inputmode="numeric" min="0" max="30" placeholder="–" data-in="${key}" data-g="${id}" value="${esc(s[key])}" aria-label="Team ${side} score" ${s.mstatus === 'scheduled' ? 'hidden' : ''}>
    ${done ? `<button type="button" class="wbtn" data-act="mwin" data-g="${id}" data-side="${k}" aria-pressed="${s.win === k}">${s.win === k ? 'Winner ✓' : 'Mark winner'}</button>` : ''}</div>`;
  };
  const st = saveState(p, s);
  const title = s.editMatch ? 'Edit match' : ended && !g.backdated ? 'Add a missed match' : 'New match';
  const slot = parts.find(x => x.user_id === s.slot && s.sel[x.user_id]);
  const item = (act, u, text) => `<button type="button" class="mrow" data-act="${act}" data-g="${id}" data-u="${u}"><span>${text}</span></button>`;
  let slotMenu = '';
  if (slot) {
    const to = s.sel[slot.user_id] === 'A' ? 'B' : 'A', others = to === 'A' ? A : B;
    const change = others.map(x => item('mswitch', x.user_id, `Switch with ${esc(x.name)}`)).join('') + (others.length < max[to] ? item('pick', slot.user_id, `Move to Team ${to}`) : '');
    slotMenu = `<div class="slotmenu"><div class="slotback" data-act="slotx" data-g="${id}"></div><div class="slotbox" role="dialog" aria-label="Replace ${esc(slot.name)}">
    ${pool.length ? `<h3>Replace ${esc(slot.name)} with</h3><div class="mlist">${pool.map(x => item('swapin', x.user_id, `${esc(x.name)}${due(x)}`)).join('')}</div>` : `<h3>${esc(slot.name)}</h3>`}
    ${change ? `<div class="mlist">${change}</div>` : ''}
    <div class="mlist">${item('mrem', slot.user_id, 'Remove from match')}${item('slotx', slot.user_id, 'Cancel')}</div></div></div>`;
  }
  const swap = A.length === 2 && B.length === 2 ? `<button type="button" class="sec sm swapbtn" data-act="mswap" data-g="${id}">Swap partners</button>` : '';
  const body = `<div class="vwrap ${vbusy ? 'vbusy' : ''}" ${vbusy ? 'inert aria-busy="true"' : ''}>
    ${micBtn}${vstrip}
    ${canChooseState(p, s) ? `<div class="seg" data-mseg="${id}">${seg}</div>` : `<div data-mseg="${id}" hidden></div>`}
    <div class="row ptools"><label class="lbl" style="margin:0">Players</label>
      <div class="row" style="gap:6px">${swap}${s.editMatch ? '' : `<button class="ghost" type="button" data-act="mclear" data-g="${id}">Clear</button>`}</div></div>
    ${kindSwitch}${cards}${chips}
    ${note ? `<p class="hint small" style="margin:8px 0 0">${esc(note)}</p>` : ''}
    <div data-scorebox="${id}">${picked ? `<div class="row ptools"><label class="lbl" style="margin:0">Score</label><span class="mute small">Tap a name to change it</span></div>` : ''}
      <div class="tscores" ${picked ? '' : 'hidden'}>${scoreBox('A', 'sa', A)}${scoreBox('B', 'sb', B)}</div><div class="lpick">${loserPicker(s, id)}</div></div>${slotMenu}
    ${msgLine(s)}
    <div class="form-actions sheet-actions"><button class="pri ${st.ready ? '' : 'off'}" aria-disabled="${!st.ready}" type="button" data-act="savematch" data-g="${id}">${st.label}</button></div></div>`;
  return `<div class="section sheet" role="dialog" aria-label="${title}"><div class="sec-head"><h2>${title}</h2><button class="ibtn" type="button" data-act="cancel" data-g="${id}" title="Close" aria-label="Cancel">${ICON_X}</button></div><div class="sec-body">${body}</div></div>`;
}

function savedStrip(p, s) {
  const m = s.saved && p.matches.find(x => x.id === s.saved);
  if (!m || s.mode === 'match') return '';
  const what = m.status === 'scheduled' ? 'Scheduled' : m.status === 'live' ? 'Live now' : `Saved ${m.score_a}–${m.score_b}`;
  return `<div class="saved" role="status"><div><b>${what}</b><div class="mute small">${esc(names(m.team_a))} vs ${esc(names(m.team_b))}</div></div>
    <div class="row" style="gap:6px">${sessionEnded(p.session) ? '' : `<button class="sec sm" type="button" data-act="mrepeat" data-g="${p.session.id}" data-m="${m.id}">Rematch</button>`}<button class="pri sm" type="button" data-act="mnext" data-g="${p.session.id}">Next match</button><button class="ibtn sm" type="button" data-act="savedx" data-g="${p.session.id}" aria-label="Dismiss">${ICON_X}</button></div></div>`;
}
