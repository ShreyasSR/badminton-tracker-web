// Voice entry of a match: audio in, teams and scores out.
// Secrets: GEMINI_API_KEY, APP_PUBLISHABLE_KEY (public key, same as assets/app.js), optional ALLOWED_ORIGINS (comma separated).
// Deployed with --no-verify-jwt: authentication is the app's own session token, checked through the voice_begin RPC.

const GEMINI_URL = "https://generativelanguage.googleapis.com/v1beta/decisions";
const MODEL = "gemini-decision-2";
const GEMINI_TIMEOUT_MS = 8000; // keep below the page's VOICE_TIMEOUT_MS (10 s)
const MIN_AUDIO_SECONDS = 0.5;
const MAX_AUDIO_SECONDS = 30;
const MAX_BODY_CHARS = 3_500_000;
const DRAIN_LIMIT_BYTES = 12_000_000;
const SILENCE_PEAK = 400; // out of 32768
const MIN_CONFIDENCE = 0.6;
const MIN_RESULT_PROB = 0.5;
const MAX_SCORE = 30;
const NOBODY = "nobody";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const APP_KEY = Deno.env.get("APP_PUBLISHABLE_KEY") ?? Deno.env.get("SUPABASE_ANON_KEY") ?? "";
const GEMINI_KEY = Deno.env.get("GEMINI_API_KEY") ?? "";
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";   // injected by Supabase; only used to write voice_log
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const ALLOWED = (Deno.env.get("ALLOWED_ORIGINS") ?? "https://shreyassr.github.io").split(",").map((s) => s.trim()).filter(Boolean);

const INTRO = "A badminton match result, announced by the players. The first pair named is Team A and the second pair is Team B. " +
  "Each pair is followed by its score, e.g. 'player A player B 21, player C player D 10'. Names may be mispronounced.\n";

const MESSAGES: Record<string, string> = {
  bad_request: "The request was not valid.",
  bad_audio: "The recording couldn't be read. Please try again.",
  too_short: "That was too short. Say both teams and their scores.",
  too_long: "That recording was too long.",
  no_speech: "I couldn't hear anything. Check your microphone and try again.",
  unauthenticated: "You have been logged out. Please log in again.",
  forbidden: "You are not allowed to use voice entry for this session.",
  not_found: "Session not found.",
  session_closed: "This session is closed.",
  not_started: "This session has not started yet.",
  window_expired: "The edit window for this session has ended.",
  rate_limited: "You've used today's voice limit. Enter this match by hand.",
  not_a_result: "That didn't sound like a match result. Try: “Anish Naveen 21, Shreyas Yeshwanth 10”.",
  no_players: "I couldn't make out the players. Say both teams' names with their scores, or pick the teams first and say just the scores.",
  ambiguous: "I heard the same player more than once. Please try again, saying each name clearly.",
  timeout: "The voice service took too long. Please try again.",
  busy: "The voice service is busy. Try again in a minute.",
  blocked: "The recording was rejected by the voice service. Please try again.",
  upstream: "The voice service had a problem. Please try again, or enter the match by hand.",
  misconfigured: "Voice entry isn't set up correctly yet. Please tell the admin.",
  origin: "This page isn't allowed to use voice entry.",
};
const STATUS: Record<string, number> = {
  bad_request: 400, bad_audio: 400, too_short: 400, too_long: 400, no_speech: 400, blocked: 400,
  unauthenticated: 401, forbidden: 403, origin: 403, not_found: 404,
  session_closed: 409, not_started: 409, window_expired: 409,
  not_a_result: 422, no_players: 422, ambiguous: 422,
  rate_limited: 429, busy: 429, misconfigured: 500, upstream: 502, timeout: 504,
};

function corsHeaders(origin: string | null): Record<string, string> {
  const h: Record<string, string> = { "Vary": "Origin" };
  if (origin && ALLOWED.includes(origin)) {
    h["Access-Control-Allow-Origin"] = origin;
    h["Access-Control-Allow-Headers"] = "content-type, apikey, authorization, x-client-info";
    h["Access-Control-Allow-Methods"] = "POST, OPTIONS";
    h["Access-Control-Max-Age"] = "600";
  }
  return h;
}

function reply(origin: string | null, body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: { ...corsHeaders(origin), "content-type": "application/json" } });
}

function fail(origin: string | null, code: string, started: number, extra: Record<string, unknown> = {}): Response {
  console.log(JSON.stringify({ outcome: code, ms: Date.now() - started, ...extra }));
  const tokens = typeof extra.tokens === "number" ? { tokens: extra.tokens } : {};
  return reply(origin, { ok: false, code, message: MESSAGES[code] ?? "Something went wrong.", ...tokens }, STATUS[code] ?? 500);
}

type WavInfo = { seconds: number; peak: number };
function readWav(b: Uint8Array): WavInfo | null {
  if (b.length < 44) return null;
  const v = new DataView(b.buffer, b.byteOffset, b.byteLength);
  const tag = (o: number) => String.fromCharCode(b[o], b[o + 1], b[o + 2], b[o + 3]);
  if (tag(0) !== "RIFF" || tag(8) !== "WAVE") return null;
  let pos = 12, fmt: { fmt: number; ch: number; rate: number; bits: number } | null = null, dataAt = -1, dataLen = 0;
  while (pos + 8 <= b.length) {
    const id = tag(pos), len = v.getUint32(pos + 4, true), body = pos + 8;
    if (id === "fmt " && body + 16 <= b.length) {
      fmt = { fmt: v.getUint16(body, true), ch: v.getUint16(body + 2, true), rate: v.getUint32(body + 4, true), bits: v.getUint16(body + 14, true) };
    } else if (id === "data") {
      dataAt = body; dataLen = Math.min(len, b.length - body); break;
    }
    pos = body + len + (len % 2);
  }
  if (!fmt || dataAt < 0 || fmt.fmt !== 1 || fmt.bits !== 16 || fmt.ch < 1 || fmt.rate < 8000) return null;
  const frame = fmt.ch * 2;
  let peak = 0;
  for (let o = dataAt; o + 1 < dataAt + dataLen; o += 2) {
    const s = Math.abs(v.getInt16(o, true));
    if (s > peak) peak = s;
  }
  return { seconds: dataLen / (fmt.rate * frame), peak };
}

async function appRpc(name: string, args: Record<string, unknown>, key = APP_KEY): Promise<{ ok: true; data: any } | { ok: false; code: string }> {
  let res: Response;
  try {
    res = await fetch(`${SUPABASE_URL}/rest/v1/rpc/${name}`, {
      method: "POST",
      headers: { apikey: key, authorization: `Bearer ${key}`, "content-type": "application/json", origin: ALLOWED[0] },
      body: JSON.stringify(args),
      signal: AbortSignal.timeout(4000),
    });
  } catch (_e) {
    return { ok: false, code: "upstream" };
  }
  const text = await res.text();
  let json: any = null;
  try { json = JSON.parse(text); } catch (_e) { /* not json */ }
  if (res.ok) return { ok: true, data: json };
  const code = String(json?.message ?? "").trim();
  return { ok: false, code: code in MESSAGES ? code : "upstream" };
}

type Player = { user_id: string; name: string };
// The teams already selected on screen, if they are a valid selection of this session's players.
function chosenTeams(teams: any, players: Player[]): { a: Player[]; b: Player[] } | null {
  if (!teams || !Array.isArray(teams.a) || !Array.isArray(teams.b)) return null;
  const pick = (ids: unknown[]) => ids.map((id) => players.find((p) => p.user_id === id)).filter(Boolean) as Player[];
  const a = pick(teams.a), b = pick(teams.b);
  if (a.length !== teams.a.length || b.length !== teams.b.length || a.length < 1 || a.length > 2 || b.length < 1 || b.length > 2) return null;
  if (new Set([...a, ...b].map((p) => p.user_id)).size !== a.length + b.length) return null;
  return { a, b };
}

function questions(players: { name: string }[]) {
  const options: Record<string, string> = {};
  players.forEach((p, i) => { options[`p${String(i).padStart(2, "0")}`] = `The player named ${p.name}.`; });
  options[NOBODY] = "No player: this team has only one player, or nobody is named in this position.";
  const scores: Record<string, string> = {};
  for (let n = 0; n <= MAX_SCORE; n++) scores[`s${String(n).padStart(2, "0")}`] = `The score is ${n}.`;
  const slot = (text: string) => ({ type: "choice", instructions: text, criteria: options });
  return {
    is_result: { type: "noul", instructions: "Does the input report a badminton match result, i.e. two scores, with or without player names?" },
    names_given: { type: "noul", instructions: "Does the speaker say the name of at least one player in the audio?" },
    a1: slot("The first pair named is Team A. Which player is named FIRST in Team A?"),
    a2: slot("The first pair named is Team A. Which player is named SECOND in Team A? Choose nobody if Team A has one player."),
    b1: slot("The second pair named is Team B. Which player is named FIRST in Team B?"),
    b2: slot("The second pair named is Team B. Which player is named SECOND in Team B? Choose nobody if Team B has one player."),
    score_a: { type: "choice", instructions: "What is Team A's score: the FIRST score the speaker says (after the first pair, if names are said)?", criteria: scores },
    score_b: { type: "choice", instructions: "What is Team B's score: the SECOND score the speaker says (after the second pair, if names are said)?", criteria: scores },
  };
}

// One voice_log row per attempt by a signed-in user (user, session, outcome, input tokens). Never delays or breaks the reply.
function logUse(ctx: { token?: string; session?: string }, outcome: string, tokens: number | null): void {
  if (!SERVICE_KEY || !ctx.token || !ctx.session || !UUID.test(ctx.session)) return;
  const job = appRpc("voice_record", { p_token: ctx.token, p_session_id: ctx.session, p_outcome: outcome, p_input_tokens: tokens }, SERVICE_KEY)
    .then((r) => { if (!r.ok) console.log(JSON.stringify({ voice_log: "failed", code: r.code })); })
    .catch(() => {});
  try { (globalThis as any).EdgeRuntime.waitUntil(job); } catch (_e) { /* runs anyway; the worker usually outlives the reply */ }
}

// Answering before the request body is read makes the platform wait for it (the call hangs), so read or cancel it first.
async function drain(req: Request): Promise<void> {
  try {
    if (!req.body) return;
    const reader = req.body.getReader();
    let seen = 0;
    while (seen < DRAIN_LIMIT_BYTES) {
      const { done, value } = await reader.read();
      if (done) return;
      seen += value?.length ?? 0;
    }
    await reader.cancel();
  } catch (_e) { /* ignore */ }
}

Deno.serve(async (req: Request) => {
  const started = Date.now();
  const origin = req.headers.get("origin");
  const ctx: { token?: string; session?: string } = {};
  const bail = (code: string, extra: Record<string, unknown> = {}) => {
    logUse(ctx, code, typeof extra.tokens === "number" ? extra.tokens : null);
    return fail(origin, code, started, extra);
  };
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: corsHeaders(origin) });
  if (!origin || !ALLOWED.includes(origin)) { await drain(req); return bail("origin"); }
  if (req.method !== "POST") { await drain(req); return bail("bad_request"); }
  if (!GEMINI_KEY || !SUPABASE_URL || !APP_KEY) { await drain(req); return bail("misconfigured", { missing: [!GEMINI_KEY && "GEMINI_API_KEY", !APP_KEY && "APP_PUBLISHABLE_KEY"].filter(Boolean) }); }

  if (Number(req.headers.get("content-length") ?? 0) > MAX_BODY_CHARS) { await drain(req); return bail("too_long"); }
  let body: any;
  try { body = JSON.parse(await req.text()); } catch (_e) { return bail("bad_request"); }
  const { token, session_id: sessionId, audio } = body ?? {};
  if (typeof token !== "string" || typeof sessionId !== "string" || typeof audio !== "string" || !token || !sessionId || !audio) return bail("bad_request");
  ctx.token = token; ctx.session = sessionId;
  if (audio.length > MAX_BODY_CHARS) return bail("too_long");

  // 1. audio checks (cheap, and do not use up the daily limit)
  let bytes: Uint8Array;
  try { bytes = Uint8Array.from(atob(audio), (c) => c.charCodeAt(0)); } catch (_e) { return bail("bad_audio"); }
  const wav = readWav(bytes);
  if (!wav) return bail("bad_audio");
  if (wav.seconds < MIN_AUDIO_SECONDS) return bail("too_short");
  if (wav.seconds > MAX_AUDIO_SECONDS) return bail("too_long");
  if (wav.peak < SILENCE_PEAK) return bail("no_speech");

  // 2. session, permission, session state, daily limit, participants
  const begin = await appRpc("voice_begin", { p_token: token, p_session_id: sessionId });
  if (!begin.ok) return bail(begin.code);
  const players: { user_id: string; name: string }[] = begin.data?.players ?? [];
  if (players.length < 2) return bail("no_players");

  const chosen = chosenTeams(body.teams, players);
  const context = chosen
    ? `The teams already selected on screen are Team A: ${chosen.a.map((p) => p.name).join(" and ")}; Team B: ${chosen.b.map((p) => p.name).join(" and ")}. ` +
      "The speaker may say only the two scores, for example '21 12': the first score is Team A's and the second is Team B's.\n"
    : "";

  // 3. ask the Decisions API
  let result: any;
  try {
    const res = await fetch(GEMINI_URL, {
      method: "POST",
      headers: { "x-goog-api-key": GEMINI_KEY, "content-type": "application/json" },
      body: JSON.stringify({
        model: MODEL,
        input: [{ type: "text", text: INTRO + context }, { type: "audio", data: audio, mime_type: "audio/wav" }],
        questions: questions(players),
      }),
      signal: AbortSignal.timeout(GEMINI_TIMEOUT_MS),
    });
    const text = await res.text();
    let json: any = null;
    try { json = JSON.parse(text); } catch (_e) { /* not json */ }
    if (!res.ok) {
      console.log(JSON.stringify({ gemini_status: res.status, gemini_error: String(json?.error?.message ?? text).slice(0, 200) }));
      const c = json?.error?.code;
      if (res.status === 429) return bail("busy");
      if (res.status === 401 || res.status === 403) return bail("misconfigured");
      if (res.status === 400 && ["safety", "prohibited_content", "blocklist", "image_safety", "content_blocked"].includes(String(c))) return bail("blocked");
      return bail("upstream");
    }
    result = json;
  } catch (e) {
    const name = (e as Error)?.name;
    return bail(name === "TimeoutError" || name === "AbortError" ? "timeout" : "upstream");
  }

  // 4. turn answers into a result or a clear error
  const a = result?.answers;
  const tokens = result?.usage?.total_input_tokens ?? null;
  if (!a || !a.is_result || !a.a1 || !a.b1 || !a.score_a || !a.score_b) return bail("upstream", { tokens });
  if (Number(a.is_result.noul) < MIN_RESULT_PROB) return bail("not_a_result", { tokens });

  // Scores only, with teams already selected: keep those teams. Named players take precedence.
  const scoresOnly = !!chosen && Number(a.names_given?.noul ?? 1) < 0.5;
  const who = (k: string) => (a[k].choice === NOBODY ? null : players[Number(String(a[k].choice).slice(1))] ?? null);
  const team_a = scoresOnly ? chosen!.a : [who("a1"), who("a2")].filter(Boolean) as Player[];
  const team_b = scoresOnly ? chosen!.b : [who("b1"), who("b2")].filter(Boolean) as Player[];
  if (!scoresOnly && !chosen && Number(a.names_given?.noul ?? 1) < 0.5) return bail("no_players", { tokens });
  if (!team_a.length || !team_b.length) return bail("no_players", { tokens });
  const all = [...team_a, ...team_b].map((p) => p.user_id);
  if (new Set(all).size !== all.length) return bail("ambiguous", { tokens });

  const score = (k: string) => Number(String(a[k].choice).slice(1));
  const low = (k: string) => Number(a[k].confidence) < MIN_CONFIDENCE;
  const uncertain = [
    ...(!scoresOnly && (low("a1") || low("a2")) ? ["team_a"] : []),
    ...(!scoresOnly && (low("b1") || low("b2")) ? ["team_b"] : []),
    ...(low("score_a") ? ["score_a"] : []),
    ...(low("score_b") ? ["score_b"] : []),
  ];
  console.log(JSON.stringify({ outcome: "ok", ms: Date.now() - started, tokens, uncertain: uncertain.length }));
  logUse(ctx, "ok", typeof tokens === "number" ? tokens : null);
  return reply(origin, { ok: true, tokens: typeof tokens === "number" ? tokens : null, team_a, team_b, score_a: score("score_a"), score_b: score("score_b"), uncertain });
});
