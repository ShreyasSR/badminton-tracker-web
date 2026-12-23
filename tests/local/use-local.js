// Preload for browser tests (node -r .../use-local.js test.js): sends the page and the test's SQL to the
// local Supabase stack (`supabase start`). Any request still aimed at a hosted project throws.
const fs = require('fs'), cp = require('child_process');
const appJs = fs.readFileSync(require('path').join(__dirname, '../../assets/app.js'), 'utf8');
const PROD_URL = appJs.match(/SUPABASE_URL = '([^']+)'/)[1], PROD_KEY = appJs.match(/SUPABASE_KEY = '([^']+)'/)[1];
const env = Object.fromEntries(cp.execSync('supabase status -o env', {cwd: __dirname, stdio: ['ignore', 'pipe', 'ignore']}).toString()
  .split('\n').map(l => l.match(/^([A-Z_]+)="?([^"]*)"?$/)).filter(Boolean).map(m => [m[1], m[2]]));
const LOCAL_URL = env.API_URL, LOCAL_KEY = env.PUBLISHABLE_KEY || env.ANON_KEY;
if (!/127\.0\.0\.1|localhost/.test(LOCAL_URL)) throw new Error('refusing to run tests against ' + LOCAL_URL);
const swap = s => s.split(PROD_URL).join(LOCAL_URL).split(PROD_KEY).join(LOCAL_KEY);

const read = fs.readFileSync;
fs.readFileSync = (file, ...rest) => {
  const out = read(file, ...rest);
  return typeof out === 'string' && /\.(js|mjs|html)$/.test(String(file)) ? swap(out) : out;
};
const realFetch = global.fetch;
global.fetch = (url, opts = {}) => {
  const target = swap(String(url));
  if (/\.supabase\.co/.test(target)) throw new Error('test tried to reach the hosted project: ' + target);
  const headers = Object.fromEntries(Object.entries(opts.headers || {}).map(([k, v]) => [k, swap(String(v))]));
  // a hosted project answers in a few hundred ms; some checks rely on time passing between two requests
  return new Promise(r => setTimeout(r, 250)).then(() => realFetch(target, {...opts, headers}));
};
const DB = cp.execSync("docker ps --format '{{.Names}}'").toString().split('\n').find(n => n.startsWith('supabase_db_'));
const exec = cp.execSync;
cp.execSync = (cmd, opts) => {
  const m = String(cmd).match(/supabase db query --remote(?: --yes)? "([\s\S]*)"/);
  if (m) {
    const sql = m[1].replace(/\\"/g, '"'), psql = `docker exec -i ${DB} psql -U postgres -d postgres -qtA -v ON_ERROR_STOP=1`;
    if (!/^\s*select/i.test(sql)) return exec(psql, {input: sql, stdio: ['pipe', 'pipe', 'pipe']});
    const rows = exec(psql, {input: `select coalesce(json_agg(t), '[]') from (${sql.replace(/;\s*$/, '')}) t`, stdio: ['pipe', 'pipe', 'pipe']}).toString();
    return Buffer.from(JSON.stringify({rows: JSON.parse(rows)}, null, 1));
  }
  if (/--remote/.test(String(cmd))) throw new Error('test tried to run against the hosted project: ' + cmd);
  return exec(cmd, opts);
};
