// Like a user: find a session on screen; if it is only a summary, open it (going back to the list first if needed).
module.exports = (w, match) => {
  const tap = el => el.dispatchEvent(new w.MouseEvent('click', {bubbles: true}));
  const find = () => [...w.document.querySelectorAll('#view [data-card]')].find(match);
  let c = find();
  // go back to the list only if it really holds the session being looked for
  const other = () => w.eval('[...live, ...mineList].filter(p => p.session.id !== openId).map(p => sessionHeading(p.session).name)')
    .some(name => match({textContent: name, querySelector: () => ({textContent: name})}));
  if (!c && w.document.querySelector('.card.detail') && other()) { tap(w.document.querySelector('#nav button.on')); c = find(); }
  if (c && c.classList.contains('sum')) { tap(c.querySelector('.session-head')); c = find(); }
  return c;
};
// Remove a selected player the way a user does: tap the name, then "Remove from match".
module.exports.drop = (w, pill) => {
  const tap = el => el.dispatchEvent(new w.MouseEvent('click', {bubbles: true}));
  tap(pill); tap(w.document.querySelector('.slotbox [data-act=mrem]'));
};
