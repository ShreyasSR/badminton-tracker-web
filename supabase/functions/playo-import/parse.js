// Reading a public Playo game page. Pure functions, so they can be tested without the network.
const HOSTS = ["go.playo.app", "playo.co", "www.playo.co"];

// Only Playo addresses over https are ever fetched.
export function playoUrl(input) {
  const found = /(?:https?:\/\/)?(?:go\.playo\.app|(?:www\.)?playo\.co)\/[^\s"'<>]*/i.exec(String(input || "").slice(0, 2000));
  if (!found) return null;
  try {
    const url = new URL(/^https?:/i.test(found[0]) ? found[0] : "https://" + found[0]);
    url.protocol = "https:";
    return HOSTS.includes(url.hostname) && !url.port && !url.username && !url.password ? url.href : null;
  } catch {
    return null;
  }
}

const text = (v, max) => String(v ?? "").replace(/\s+/g, " ").trim().slice(0, max);

// Returns {game} or {code}. Only the fields the app needs leave this function.
export function parseGame(html, now = Date.now()) {
  let props;
  try {
    props = JSON.parse(/<script id="__NEXT_DATA__"[^>]*>(.*?)<\/script>/s.exec(html)[1]).props.pageProps;
  } catch {
    return { code: "unreadable" };
  }
  const d = props?.activityDetailInfo?.activityDetails, a = props?.activityDetailInfo?.activityInfo;
  // times come from the UTC fields: the text on the page is shown in the server's time zone
  const start = Date.parse(d?.startTimeUtc), end = Date.parse(d?.endTimeUtc);
  if (!d?.id || !a || !Number.isFinite(start) || !Number.isFinite(end)) return { code: "unreadable" };
  if (d.cancelled || a.cancelled) return { code: "cancelled" };
  if (a.sportName !== "Badminton") return { code: "not_badminton" };
  if (end <= now) return { code: "past" };

  const people = new Map();
  for (const p of [d.host, d.cohost, ...(d.joinedPlayers || [])]) {
    const name = text(String(p?.name || "").normalize("NFKC"), 60);
    if (p?.id && name && !people.has(p.id)) people.set(p.id, { id: String(p.id), name, guests: Math.max(0, (Number(p.count) || 1) - 1) });
  }
  // venue names are cut short except in the list of venues nearby
  const full = (props.venueList || []).find((v) => v.id === d.venueId)?.name || d.venueName;
  const venue = text(String(full || "").replace(/\s*\(.*$/, ""), 40);
  const court = a.courts?.[0];
  const courtName = text(a.courtInfo || court?.courtName, 30);
  const lat = Number(d.lat), lng = Number(d.lng);
  return {
    game: {
      id: String(d.id),
      starts_at: new Date(start).toISOString(),
      ends_at: new Date(end).toISOString(),
      venue: { id: String(d.venueId || ""), name: venue, location: lat && lng ? `${lat},${lng}` : null },
      court: courtName ? { id: String(court?.courtId || ""), name: courtName, type: /wooden|synthetic/i.exec(court?.courtName || "")?.[0] || null } : null,
      players: [...people.values()],
    },
  };
}
