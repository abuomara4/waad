#!/usr/bin/env node
// A stand-in for Supabase's front (Auth + PostgREST) that holds a pool of database connections as PostgREST does, so that load can be measured (the dev server
// starts a psql for each call). Same rules as the live service: ten connections, a signed-in call stops after 8 s, a visitor's after 3 s, 1,000 rows a page.
// Usage: gate.js [STATIC_DIR]   HTTP / PGP / POOL from the environment. GET /sim/stats gives the times of each call since the last /sim/reset.
'use strict';
const http = require('http'), fs = require('fs'), path = require('path'), crypto = require('crypto'), zlib = require('zlib'), { open, lit } = require('./pg.js');
const HTTP = +(process.env.HTTP || 54601), N = +(process.env.POOL || 10), ROOT = process.env.ROOT, STATIC = process.argv[2] || path.join(ROOT, 'app'), SITE = path.join(ROOT, 'site');
const ID = /^[a-z_][a-z0-9_]*$/, OPS = { eq: '=', neq: '<>', gt: '>', gte: '>=', lt: '<', lte: '<=' }, refresh = new Map();
let stats = {}, errs = {}, waits = [], fns = null, tcache = new Map(); const bad = (code, msg, st = 400) => Object.assign(new Error(msg), { code, st });
const free = [], queue = []; let cpool = [];
async function take() { if (free.length) return free.pop(); return new Promise((ok, no) => { const w = { ok, t: setTimeout(() => { queue.splice(queue.indexOf(w), 1); no(bad('PGRST003', 'Timed out acquiring connection from connection pool.', 504)); }, 10000) }; queue.push(w); }); }
function give(c) { const w = queue.shift(); if (w) { clearTimeout(w.t); w.ok(c); } else free.push(c); }
async function run(claims, sql, tag) {   // one round trip: the claims, the role and the query in a transaction
  const t0 = process.hrtime.bigint(), c = await take(), t1 = process.hrtime.bigint(); let failed = null;
  try {
    const u = claims && claims.sub; const r = await c.query(`begin; select set_config('statement_timeout', '${u ? 8000 : 3000}', true), set_config('request.jwt.claim.sub', ${lit(u || '')}, true), set_config('request.jwt.claims', ${lit(claims ? JSON.stringify(claims) : '{}')}, true); set local role ${u ? 'authenticated' : 'anon'}; ${sql}; commit`);
    return r.length > 1 ? r[r.length - 1][0] : null;
  } catch (e) { failed = e; if (c.dead) { cpool.push(open()); } else await c.query('rollback').catch(() => {}); throw e; }
  finally { if (c.dead) { open().then(give); } else give(c); const t2 = process.hrtime.bigint(), ms = Number(t2 - t1) / 1e6, w = Number(t1 - t0) / 1e6; const s = (stats[tag] = stats[tag] || { t: [], w: 0, e: 0 }); s.t.push(ms); s.w += w; waits.push(w); if (failed) { s.e++; const k = tag + ' ' + failed.code + ' ' + String(failed.message).slice(0, 90); errs[k] = (errs[k] || 0) + 1; } }
}
const cond = (k, v) => { if (!ID.test(k)) throw bad('PGRST100', 'bad column ' + k); if (v.startsWith('not.')) return `not (${cond(k, v.slice(4))})`; const i = v.indexOf('.'), op = v.slice(0, i), x = v.slice(i + 1);
  if (op === 'is') return `${k} is ${x === 'null' ? 'null' : x === 'true' ? 'true' : 'false'}`; if (op === 'in') { const l = x.replace(/^\(|\)$/g, '').split(',').filter(Boolean).map(s => s.replace(/^"|"$/g, '')); return l.length ? `${k} in (${l.map(lit)})` : 'false'; } if (op === 'cs') return `${k} @> ${lit(x)}`; if (op === 'ilike' || op === 'like') return `${k}::text ${op} ${lit(x.replace(/\*/g, '%'))}`; if (OPS[op]) return `${k} ${OPS[op]} ${lit(x)}`; throw bad('PGRST100', 'unsupported op ' + op); };
const where = p => { const c = []; for (const [k, v] of p) { if (['select', 'order', 'limit', 'offset', 'on_conflict', 'columns'].includes(k)) continue; if (k === 'or' || k === 'and') c.push('(' + v.trim().replace(/^\(|\)$/g, '').split(',').filter(Boolean).map(x => cond(x.slice(0, x.indexOf('.')), x.slice(x.indexOf('.') + 1))).join(k === 'or' ? ' or ' : ' and ') + ')'); else c.push(cond(k, v)); } return c.length ? ' where ' + c.join(' and ') : ''; };
async function rest(m, rel, p, claims, body) {
  if (rel.startsWith('rpc/')) {
    const fn = rel.slice(4), list = fns.get(fn); if (!list) throw bad('PGRST202', 'function not found ' + fn, 404); const a = body || {}, f = list.find(x => Object.keys(a).every(k => x.args.includes(k))) || list[0];
    const parts = f.args.map((n, i) => { if (!(n in a)) return null; const v = a[n], t = f.types[i]; return `${n} := ` + (/^jsonb?$/.test(t) ? `${lit(v === null ? null : JSON.stringify(v))}::${t}` : t.endsWith('[]') && Array.isArray(v) ? `array(select jsonb_array_elements_text(${lit(JSON.stringify(v))}::jsonb))::${t}` : `${lit(typeof v === 'boolean' ? String(v) : v)}::${t}`); }).filter(Boolean).join(', '), call = `public.${fn}(${parts})`;
    return await run(claims, f.set ? `select coalesce(json_agg(t), '[]')::text from ${call} t` : f.ret === 'void' ? `select 'null' from (select ${call}) x` : `select to_json(${call})::text`, 'rpc ' + fn) || 'null'; }
  if (!ID.test(rel)) throw bad('PGRST100', 'bad table'); const w = where(p);
  if (m === 'GET') { const cols = p.get('select') || '*'; if (!cols.split(',').every(c => c === '*' || ID.test(c))) throw bad('PGRST100', 'unsupported select ' + cols); const o = p.get('order') ? ' order by ' + p.get('order').split(',').map(x => { const [c, d, n] = x.split('.'); if (!ID.test(c)) throw bad('PGRST100', 'bad order'); return `${c} ${d === 'desc' ? 'desc' : 'asc'}${/nullslast/.test(x) ? ' nulls last' : /nullsfirst/.test(x) ? ' nulls first' : ''}`; }).join(', ') : '';
    return await run(claims, `select coalesce(json_agg(t), '[]')::text from (select ${cols} from public.${rel}${w}${o} limit ${Math.min(+(p.get('limit') || 1000), 1000)} offset ${+(p.get('offset') || 0)}) t`, 'get ' + rel); }
  if (m === 'POST') { const rows = Array.isArray(body) ? body : [body], keys = [...new Set(rows.flatMap(Object.keys))].sort(); if (!keys.every(k => ID.test(k))) throw bad('PGRST100', 'bad column'); return await run(claims, `with r as (insert into public.${rel} (${keys}) select ${keys} from json_populate_recordset(null::public.${rel}, ${lit(JSON.stringify(rows))}) returning *) select coalesce(json_agg(r), '[]')::text from r`, 'post ' + rel); }
  if (m === 'PATCH') { const keys = Object.keys(body); if (!keys.every(k => ID.test(k))) throw bad('PGRST100', 'bad column'); return await run(claims, `with r as (update public.${rel} set ${keys.map(k => `${k} = (select ${k} from json_populate_record(null::public.${rel}, ${lit(JSON.stringify(body))}))`)}${w} returning *) select coalesce(json_agg(r), '[]')::text from r`, 'patch ' + rel); }
  if (m === 'DELETE') return await run(claims, `with r as (delete from public.${rel}${w} returning *) select coalesce(json_agg(r), '[]')::text from r`, 'delete ' + rel);
  throw bad('X', 'method', 405);
}
const token = c => 'mock.' + Buffer.from(JSON.stringify(c)).toString('base64url') + '.sig', claimsOf = h => { const a = h.authorization || ''; if (!a.startsWith('Bearer mock.')) return null; return JSON.parse(Buffer.from(a.split('.')[1], 'base64url')); };
const session = (id, email) => { const rt = crypto.randomUUID(); refresh.set(rt, [id, email]); return { access_token: token({ sub: id, email, role: 'authenticated', aal: 'aal1' }), refresh_token: rt, expires_in: 3600, token_type: 'bearer', user: { id, email } }; };
let ap;
async function auth(m, ep, p, h, b) {
  if (ep === 'token') { if (p.get('grant_type') === 'refresh_token') { const e = refresh.get(b.refresh_token); if (!e) throw bad('refresh_token_not_found', 'Invalid Refresh Token'); refresh.delete(b.refresh_token); return session(...e); }
    const r = await ap.query(`select id, email from auth.users where lower(email) = ${lit(String(b.email || '').toLowerCase())} and encrypted_password = crypt(${lit(b.password || '')}, encrypted_password)`); if (!r.length) return { _st: 400, code: 400, error_code: 'invalid_credentials', msg: 'Invalid login credentials' }; await ap.query(`update auth.users set last_sign_in_at = now() where id = ${lit(r[0][0])}`); return session(r[0][0], r[0][1]); }
  const c = claimsOf(h); if (ep === 'logout' || ep === 'recover') return {}; if (ep === 'settings') return { external: {} }; if (ep === 'user' && c) return { id: c.sub, email: c.email, factors: [] }; return { _st: c ? 404 : 401, msg: 'no session' };
}
const mime = { '.js': 'application/javascript', '.mjs': 'application/javascript', '.json': 'application/json', '.webmanifest': 'application/manifest+json', '.png': 'image/png', '.css': 'text/css', '.svg': 'image/svg+xml', '.webp': 'image/webp', '.mp4': 'video/mp4', '.xml': 'text/xml', '.txt': 'text/plain', '.woff2': 'font/woff2' }, gz = new Map();
const srv = http.createServer((q, s) => {
  const u = new URL(q.url, 'http://x'), H = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': '*', 'Access-Control-Allow-Methods': '*' }; const send = (st, b, ct = 'application/json') => { const d = Buffer.isBuffer(b) ? b : Buffer.from(typeof b === 'string' ? b : JSON.stringify(b)); s.writeHead(st, { ...H, 'Content-Type': ct, 'Content-Length': d.length }); s.end(d); };
  if (q.method === 'OPTIONS') { s.writeHead(204, { ...H, 'Access-Control-Max-Age': 86400 }); return s.end(); }
  const ch = []; q.on('data', d => ch.push(d)); q.on('end', async () => {
    try {
      const raw = Buffer.concat(ch).toString(), body = raw && /json/.test(q.headers['content-type'] || 'json') ? JSON.parse(raw) : null;
      if (u.pathname.startsWith('/rest/v1/')) return send(q.method === 'POST' && !u.pathname.includes('/rpc/') ? 201 : 200, await rest(q.method, u.pathname.slice(9), u.searchParams, claimsOf(q.headers), body) || '[]');
      if (u.pathname.startsWith('/auth/v1/')) { const r = await auth(q.method, u.pathname.slice(9), u.searchParams, q.headers, body); const st = r._st || 200; delete r._st; return send(st, r); }
      if (u.pathname === '/sim/reset') { stats = {}; errs = {}; waits = []; return send(200, {}); }
      if (u.pathname === '/sim/stats') { const P = (a, x) => a.length ? +a[Math.min(a.length - 1, Math.floor(a.length * x))].toFixed(1) : 0, o = {}; for (const [k, v] of Object.entries(stats)) { v.t.sort((a, b) => a - b); o[k] = { n: v.t.length, p50: P(v.t, .5), p95: P(v.t, .95), p99: P(v.t, .99), max: P(v.t, 1), sum: Math.round(v.t.reduce((a, b) => a + b, 0)), wait: +(v.w / v.t.length).toFixed(1), err: v.e }; } waits.sort((a, b) => a - b); return send(200, { calls: o, errs, wait: { p50: P(waits, .5), p95: P(waits, .95), p99: P(waits, .99), max: P(waits, 1) }, queue: queue.length, pool: N }); }
      let f = u.pathname.startsWith('/site/') ? path.join(SITE, decodeURIComponent(u.pathname.slice(6))) : path.join(STATIC, decodeURIComponent(u.pathname)); if (f.includes('..') || !(f.startsWith(SITE) || f.startsWith(STATIC))) return send(404, {}); if (fs.existsSync(f) && fs.statSync(f).isDirectory()) f = path.join(f, 'index.html'); if (!fs.existsSync(f)) return send(404, { message: 'not found' });
      const ext = path.extname(f), ct = mime[ext] || 'text/html; charset=utf-8', key = f + fs.statSync(f).mtimeMs; let d = gz.get(key); if (!d) { d = fs.readFileSync(f); if (!/png|webp|mp4|woff2/.test(ext)) d = zlib.gzipSync(d); gz.set(key, d); }   // Pages serves gzip too
      s.writeHead(200, { ...H, 'Content-Type': ct, 'Content-Length': d.length, ...(/png|webp|mp4|woff2/.test(ext) ? {} : { 'Content-Encoding': 'gzip' }), 'Cache-Control': 'max-age=600' }); s.end(d);
    } catch (e) { const st = e.st || (e.code === '42501' ? (claimsOf(q.headers) ? 403 : 401) : e.code === '23505' ? 409 : e.code === '57014' || e.code === '53300' ? 500 : 400); send(st, { code: e.code || 'XX', message: e.message, details: null, hint: null }); }
  });
});
(async () => {
  for (let i = 0; i < N; i++) free.push(await open()); ap = await open(); fns = new Map();
  for (const f of await ap.json("select proname n, coalesce(proargnames[1:pronargs], '{}') args, array(select format_type(t, null) from unnest(proargtypes) t) types, proretset set, format_type(prorettype, null) ret from pg_proc where pronamespace = 'public'::regnamespace")) { if (!fns.has(f.n)) fns.set(f.n, []); fns.get(f.n).push(f); }
  srv.keepAliveTimeout = 60000; srv.listen(HTTP, '127.0.0.1', 4096, () => console.log('gate on ' + HTTP + ', pool ' + N));
})();
