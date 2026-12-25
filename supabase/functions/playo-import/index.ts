// Reads a public Playo game for "Import from Playo". Nothing is stored here.
// Secrets: APP_PUBLISHABLE_KEY, optional ALLOWED_ORIGINS (comma separated).
// Deployed with --no-verify-jwt: authentication is the app's own session token, checked by the playo_resolve RPC
// before anything is fetched. What was read is recorded with the service key, so that the database only links
// games it has seen itself.
import { parseGame, playoUrl } from "./parse.js";

const TIMEOUT_MS = 10000;
const MAX_PAGE_CHARS = 3_000_000;
const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const APP_KEY = Deno.env.get("APP_PUBLISHABLE_KEY") ?? Deno.env.get("SUPABASE_ANON_KEY") ?? "";
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const ALLOWED = (Deno.env.get("ALLOWED_ORIGINS") ?? "https://shreyassr.github.io").split(",").map((s) => s.trim()).filter(Boolean);
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

const MESSAGES: Record<string, string> = {
  bad_link: "That isn't a Playo game link.",
  unreadable: "Couldn't read that game from Playo. Please enter the session by hand.",
  cancelled: "That game was cancelled on Playo.",
  not_badminton: "That game isn't badminton.",
  past: "That game is over. Only games that haven't ended can be imported.",
  unauthenticated: "You have been logged out. Please log in again.",
  forbidden: "You are not allowed to import this.",
  not_found: "Session not found.",
  timeout: "Playo took too long to answer. Please try again.",
  upstream: "Couldn't reach Playo. Please try again, or enter the session by hand.",
};

function headers(origin: string | null): Record<string, string> {
  const h: Record<string, string> = { "Vary": "Origin", "content-type": "application/json" };
  if (origin && ALLOWED.includes(origin)) {
    h["Access-Control-Allow-Origin"] = origin;
    h["Access-Control-Allow-Headers"] = "content-type, apikey, authorization, x-client-info";
    h["Access-Control-Allow-Methods"] = "POST, OPTIONS";
  }
  return h;
}

async function rpc(name: string, args: Record<string, unknown>, key = APP_KEY) {
  const res = await fetch(`${SUPABASE_URL}/rest/v1/rpc/${name}`, {
    method: "POST",
    // the database only answers requests that come from the site
    headers: { apikey: key, ...(key.startsWith("eyJ") ? { authorization: `Bearer ${key}` } : {}), "content-type": "application/json", origin: ALLOWED[0] },
    body: JSON.stringify(args),
  });
  const data = await res.json().catch(() => null);
  if (!res.ok) throw new Error(MESSAGES[data?.message] ? data.message : "upstream");
  return data;
}

// Redirects are followed by hand so that every hop is checked.
async function page(url: string): Promise<string> {
  const signal = AbortSignal.timeout(TIMEOUT_MS);
  for (let hop = 0; hop < 4; hop++) {
    const res = await fetch(url, { redirect: "manual", signal, headers: { accept: "text/html" } });
    const next = res.headers.get("location");
    if (res.status >= 300 && res.status < 400 && next) {
      const target = playoUrl(new URL(next, url).href);
      if (!target) throw new Error("bad_link");
      url = target;
      continue;
    }
    if (!res.ok) throw new Error("upstream");
    return (await res.text()).slice(0, MAX_PAGE_CHARS);
  }
  throw new Error("upstream");
}

Deno.serve(async (req) => {
  const origin = req.headers.get("origin");
  const reply = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: headers(origin) });
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: headers(origin) });
  try {
    if (req.method !== "POST" || (origin && !ALLOWED.includes(origin))) return reply({ ok: false, message: "Not allowed." }, 403);
    const body = await req.json().catch(() => null);
    const token = typeof body?.token === "string" ? body.token : "";
    const session = typeof body?.session_id === "string" && UUID.test(body.session_id) ? body.session_id : null;
    // permission first, so that nobody else can make this server fetch anything
    const allowed = await rpc("playo_resolve", { p_token: token, p_session_id: session });
    // a linked session is re-read from its own game; anything else needs the link
    const url = allowed.game ? playoUrl(`playo.co/match/${allowed.game}`) : playoUrl(body?.url);
    if (!url) throw new Error("bad_link");
    const { game, code } = parseGame(await page(url));
    if (!game) throw new Error(code);
    await rpc("playo_record", { p_token: token, p_game: game }, SERVICE_KEY);
    return reply({ ok: true, game: await rpc("playo_resolve", { p_token: token, p_game: game, p_session_id: session }) });
  } catch (e) {
    const code = e instanceof Error && e.name === "TimeoutError" ? "timeout" : e instanceof Error && MESSAGES[e.message] ? e.message : "upstream";
    console.log(JSON.stringify({ outcome: code }));
    return reply({ ok: false, code, message: MESSAGES[code] }, code === "unauthenticated" ? 401 : code === "forbidden" ? 403 : 422);
  }
});
