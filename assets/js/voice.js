// ---- voice entry: recorder (microphone -> 16 kHz mono WAV), request, result ----
function voiceSupported() {
  return !!(navigator.mediaDevices && navigator.mediaDevices.getUserMedia && window.MediaRecorder &&
    (window.AudioContext || window.webkitAudioContext) && (window.OfflineAudioContext || window.webkitOfflineAudioContext));
}
const voiceErr = code => { const e = new Error(VOICE_ERRORS[code] || VOICE_ERRORS.upstream); e.vcode = code; return e; };
function wavFromFloat(f32, rate) {
  const buf = new ArrayBuffer(44 + f32.length * 2), v = new DataView(buf);
  const str = (o, t) => [...t].forEach((c, i) => v.setUint8(o + i, c.charCodeAt(0)));
  str(0, 'RIFF'); v.setUint32(4, 36 + f32.length * 2, true); str(8, 'WAVE'); str(12, 'fmt '); v.setUint32(16, 16, true);
  v.setUint16(20, 1, true); v.setUint16(22, 1, true); v.setUint32(24, rate, true); v.setUint32(28, rate * 2, true); v.setUint16(32, 2, true); v.setUint16(34, 16, true);
  str(36, 'data'); v.setUint32(40, f32.length * 2, true);
  for (let i = 0; i < f32.length; i++) v.setInt16(44 + i * 2, Math.max(-1, Math.min(1, f32[i])) * 0x7fff, true);
  return new Uint8Array(buf);
}
async function blobToWav(blob) {
  const AC = window.AudioContext || window.webkitAudioContext, OAC = window.OfflineAudioContext || window.webkitOfflineAudioContext;
  const ctx = new AC();
  try {
    const audio = await ctx.decodeAudioData(await blob.arrayBuffer());
    const off = new OAC(1, Math.max(1, Math.ceil(audio.duration * 16000)), 16000);
    const src = off.createBufferSource(); src.buffer = audio; src.connect(off.destination); src.start();
    return wavFromFloat((await off.startRendering()).getChannelData(0), 16000);
  } finally { try { ctx.close(); } catch (e) {} }
}
const toB64 = bytes => { let s = ''; for (let i = 0; i < bytes.length; i += 0x8000) s += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000)); return btoa(s); };
const recorder = {
  mr: null, stream: null, chunks: [],
  async start() {
    try { this.stream = await navigator.mediaDevices.getUserMedia({audio: {channelCount: 1, echoCancellation: true, noiseSuppression: true}}); }
    catch (e) { throw voiceErr(e && (e.name === 'NotFoundError' || e.name === 'OverconstrainedError') ? 'mic_missing' : 'mic_denied'); }
    const mime = ['audio/webm;codecs=opus', 'audio/webm', 'audio/mp4', ''].find(m => !m || MediaRecorder.isTypeSupported(m));
    this.chunks = [];
    this.mr = new MediaRecorder(this.stream, mime ? {mimeType: mime} : undefined);
    this.mr.ondataavailable = e => { if (e.data && e.data.size) this.chunks.push(e.data); };
    this.mr.start();
  },
  release() { try { this.stream && this.stream.getTracks().forEach(t => t.stop()); } catch (e) {} this.stream = null; },
  stop() {
    return new Promise((resolve, reject) => {
      this.mr.onstop = async () => {
        this.release();
        try { resolve(await blobToWav(new Blob(this.chunks, {type: this.mr.mimeType || 'audio/webm'}))); } catch (e) { reject(voiceErr('bad_audio')); }
      };
      try { this.mr.stop(); } catch (e) { this.release(); reject(voiceErr('bad_audio')); }
    });
  },
  abort() { try { if (this.mr) { this.mr.onstop = null; if (this.mr.state !== 'inactive') this.mr.stop(); } } catch (e) {} this.release(); }
};
let vs = null;   // the one voice recording in progress: {gid, phase: 'rec' | 'busy', left, started, timer, ctl}
const VOICE_PARTS = {team_a: 'Team A', team_b: 'Team B', score_a: 'the Team A score', score_b: 'the Team B score'};
function voiceReset() { if (vs) { clearInterval(vs.timer); if (vs.ctl) vs.ctl.abort(); if (vs.phase === 'rec') recorder.abort(); vs = null; } }
const isEdited = m => new Date(m.updated_at) - new Date(m.created_at) > 500;
async function startVoice(id) {
  const s = G(id); s.err = ''; s.vnote = null; s.vuse = '';
  if (!voiceSupported()) { s.err = VOICE_ERRORS.unsupported; render(); return; }
  try { await recorder.start(); } catch (e) { s.err = e.message; render(); scrollErr(id); return; }
  const me_ = vs = {gid: id, phase: 'rec', left: VOICE_MAX_SECONDS, started: Date.now(), timer: null, ctl: null};
  me_.timer = setInterval(() => {
    if (vs !== me_ || me_.phase !== 'rec') { clearInterval(me_.timer); return; }
    const used = Date.now() - me_.started;
    me_.left = Math.max(0, Math.ceil(VOICE_MAX_SECONDS - used / 1000));
    const el = document.querySelector(`[data-card="${id}"] [data-vleft]`); if (el) el.textContent = me_.left;
    if (used >= VOICE_MAX_SECONDS * 1000) finishVoice(id);
  }, 200);
  render();
}
function selectedTeams(id) {
  const p = sessionById(id); if (!p) return undefined;
  const {A, B} = teamsOf(p, G(id));
  return A.length && B.length ? {a: A.map(x => x.user_id), b: B.map(x => x.user_id)} : undefined;
}
async function finishVoice(id) {
  const me_ = vs; if (!me_ || me_.gid !== id || me_.phase !== 'rec') return;
  clearInterval(me_.timer); me_.phase = 'busy'; render();
  const s = G(id);
  const fail = async (code, msg, tokens) => {
    if (vs !== me_) return;
    vs = null; s.err = msg || VOICE_ERRORS[code] || VOICE_ERRORS.upstream; s.vnote = null; s.vuse = voiceUse(tokens);
    if (code === 'unauthenticated') { setToken(null); me = null; tab = 'account'; loginErr = VOICE_ERRORS.unauthenticated; }
    else if (['session_closed', 'window_expired', 'forbidden', 'not_found', 'not_started'].includes(code)) { try { await refresh({changed: true}); } catch (x) {} }
    render(); scrollErr(id);
  };
  let audio;
  try { audio = toB64(await recorder.stop()); } catch (e) { return fail(e.vcode || 'bad_audio'); }
  if (vs !== me_) return;
  const ctl = me_.ctl = new AbortController(); let timedOut = false;
  const tm = setTimeout(() => { timedOut = true; ctl.abort(); }, VOICE_TIMEOUT_MS);
  let res, json = null;
  try {
    res = await fetch(VOICE_URL, {method: 'POST', headers: {'content-type': 'application/json', apikey: SUPABASE_KEY}, body: JSON.stringify({token: token(), session_id: id, audio, teams: selectedTeams(id)}), signal: ctl.signal});
    try { json = await res.json(); } catch (e) { json = null; }
  } catch (e) {
    clearTimeout(tm);
    if (vs !== me_) return;                       // cancelled by the user
    return fail(timedOut ? 'client_timeout' : 'network');
  }
  clearTimeout(tm);
  if (vs !== me_) return;
  if (!json || typeof json !== 'object') return fail(res.status === 504 || res.status === 503 ? 'timeout' : 'upstream');
  if (!json.ok) return fail(json.code, VOICE_ERRORS[json.code] ? undefined : json.message, json.tokens);
  vs = null;
  if (s.mode !== 'match' || s.editMatch) { render(); return; }
  const sel = {};
  json.team_a.forEach(x => { sel[x.user_id] = 'A'; }); json.team_b.forEach(x => { sel[x.user_id] = 'B'; });
  Object.assign(s, {sel, keep: [...new Set([...(s.keep || []), ...Object.keys(sel)])], sa: String(json.score_a), sb: String(json.score_b), mstatus: 'completed', auto: false, err: '', chips: false, win: null, kind: kindOf(sel),
    vnote: json.uncertain && json.uncertain.length
      ? {kind: 'warn', text: `Not sure about ${json.uncertain.map(k => VOICE_PARTS[k] || k).join(', ')}. Please verify before adding.`}
      : {kind: 'ok', text: 'Filled in from your voice. Verify, then tap Add match.'}, vuse: voiceUse(json.tokens)});
  render(); scrollErr(id);
}
