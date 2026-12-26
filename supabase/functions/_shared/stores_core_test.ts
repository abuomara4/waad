// «stores» (0361) against invented Salla and Zid servers and a small stand-in for the database's sl_* functions (the real ones are tested in
// supabase/tests/10_test_all.sql, and the two together by the browser tests).
// deno-lint-ignore-file no-explicit-any
import { assertEquals } from 'jsr:@std/assert@1';
import { stores, UserError } from './stores_core.ts';
import { hmacHex } from './stores.ts';
import { platforms, sallaSample, zidSample } from './stores_mock.ts';

const ENV: Record<string, string> = { STORE_TOKEN_KEY: 'test-only-'.repeat(4), SALLA_CLIENT_ID: 'sc', SALLA_CLIENT_SECRET: 'salla-secret', SALLA_WEBHOOK_SECRET: 'hook-salla', SALLA_APP_ID: '77', ZID_CLIENT_ID: 'zc', ZID_CLIENT_SECRET: 'zid-secret', ZID_APP_EVENT_SECRET: 'zid-app',
  SALLA_ACCOUNTS: 'http://127.0.0.1:1/salla', SALLA_API: 'http://127.0.0.1:1/salla/admin/v2', ZID_OAUTH: 'http://127.0.0.1:1/zid', ZID_API: 'http://127.0.0.1:1/zid' };
const NOW = Date.parse('2026-12-26T10:00:00Z'), CO = '11111111-1111-4111-8111-111111111111', L = (n: number) => `00000000-0000-4000-8000-00000000000${n}`, U = 'Bearer user-token-0123456789';
function world(env: Record<string, string> = ENV) {
  const P = platforms(), w: any = { t: NOW, links: {}, installs: {}, starts: {}, events: {}, orders: {}, push: [], pushed: [], items: [], problems: [], calls: [], jobs: [] as Promise<unknown>[], failSave: 0 }; let n = 0;
  const live = (l: any) => l && l.status === 'on';
  const mk = (p: string, m: string, s: any) => { const id = L(++n); w.links[id] = { id, platform: p, merchant: m, status: 'on', s: { ...s }, ver: 1, lease: null, issued: new Date(w.t).toISOString(), watermark: new Date(w.t).toISOString(), since: new Date(w.t - 864e5).toISOString(), err: null }; return id; };
  const F: Record<string, (a: any) => any> = {
    file_sweep_ok: a => a.p_key === 'job', sl_state_take: a => { const s = w.starts[a.p_state]; if (!s || s.used || s.p !== a.p_platform) return null; s.used = true; return a.p_state; },
    sl_pending_put: a => { const c = 'c'.repeat(63) + (++n % 10); w.starts[a.p_start].pending = { ...a, claim: c }; return c; },
    sl_install_put: a => { const l: any = Object.values(w.links).find((x: any) => x.platform === a.p_platform && x.merchant === a.p_merchant && x.status !== 'off'); if (l) { l.s = a.p_sealed; l.ver++; l.lease = null; l.status = 'on'; return 'renewed'; } w.installs[a.p_merchant] = a; return 'waiting'; },
    sl_install_claim: a => { const c = a.p_code.replace(/\W/g, '').toUpperCase(), s = w.starts[c]; if (!s) return 'bad_code'; const i = w.installs[a.p_merchant]; if (!i) return 'no_install'; delete w.starts[c]; mk('salla', a.p_merchant, i.p_sealed); return 'linked'; },
    sl_keys: a => { const l = w.links[a.p_link]; return l && l.s ? { link: l.id, platform: l.platform, merchant: l.merchant, live: live(l), status: l.status, access: l.s.access, refresh: l.s.refresh, bearer: l.s.bearer, hook: l.s.hook, expires: l.s.expires, issued: l.issued, ver: l.ver, watermark: l.watermark, since: l.since, err: l.err, resume: l.resume || null, resume_mark: l.resume_mark || null } : null; },
    sl_progress: a => { const l = w.links[a.p_link]; l.resume_mark = a.p_resume === null ? null : l.resume && l.resume_mark < a.p_mark ? l.resume_mark : a.p_mark; l.resume = a.p_resume; },
    sl_refresh_begin: a => { const l = w.links[a.p_link]; if (!l?.s || l.ver !== a.p_ver || l.lease) return null; return l.lease = 'lease' + ++n; },
    sl_refresh_done: a => { if (w.failSave-- > 0) throw new Error('db'); const l = w.links[a.p_link]; if (!l?.s || l.lease !== a.p_lease) return false; l.s = { ...l.s, ...a.p_sealed, hook: l.s.hook }; l.ver++; l.lease = null; l.issued = new Date(w.t).toISOString(); return true; },
    sl_problem: a => { w.problems.push(a.p_err); const l = w.links[a.p_link]; if (l) { l.err = a.p_err; if (a.p_err === 'auth' && l.status === 'on') l.status = 'reconnect'; } },
    sl_event: a => { const l: any = Object.values(w.links).find((x: any) => x.platform === a.p_platform && x.merchant === a.p_merchant && x.status !== 'off'); if (!live(l)) return null; if (Object.values(w.events).some((e: any) => e.hash === a.p_hash && e.link === l.id)) return null; const id = 'e' + ++n; w.events[id] = { id, link: l.id, event: a.p_event, ext_id: a.p_ext, status: 'new', hash: a.p_hash }; return id; },
    sl_event_get: a => w.events[a.p_id] || null, sl_event_done: a => { if (a.p_ok) w.events[a.p_id].status = 'done'; else w.events[a.p_id].tries = (w.events[a.p_id].tries || 0) + 1; },
    sl_due: () => ({ events: Object.values(w.events).filter((e: any) => e.status === 'new').map((e: any) => e.id), links: Object.values(w.links).filter(live).map((l: any) => l.id) }),
    sl_synced: a => { const l = w.links[a.p_link]; l.watermark = a.p_mark; l.err = null; l.resume = l.resume_mark = null; }, sl_known: a => Object.fromEntries(a.p_ids.filter((i: string) => w.orders[i]).map((i: string) => [i, { raw: w.orders[i].raw, total: w.orders[i].total.toFixed(2) }])),
    sl_order_put: a => { if (!live(w.links[a.p_link])) return 'off'; w.puts = (w.puts || 0) + 1; w.orders[a.p_n.ext_id] = a.p_n; return a.p_n.problems.length ? 'held' : 'ready'; }, sl_order_gone: a => { if (w.orders[a.p_ext]) w.orders[a.p_ext].state = 'cancelled'; },
    sl_items_put: a => { w.items.push(...a.p_rows); return a.p_rows.length; }, sl_push_rows: () => w.push, sl_push_done: a => { w.pushed.push(...a.p_rows); w.push = []; },
    sl_uninstalled: a => { delete w.installs[a.p_merchant]; Object.values(w.links).forEach((l: any) => { if (l.platform === a.p_platform && l.merchant === a.p_merchant) { l.status = 'off'; l.s = null; } }); },
  };
  const app = stores({ env: k => env[k] || '', appUrl: 'https://app.test/', selfUrl: 'http://127.0.0.1:9/functions/v1/stores', now: () => w.t, sleep: () => new Promise(r => setTimeout(r, 2)), defer: p => { w.jobs.push(p); },
    fetch: ((u: string, o: RequestInit) => { w.calls.push(String(u)); return P.handle(new Request(u, { method: o.method, headers: o.headers, body: o.body as BodyInit })); }) as typeof fetch,
    rpc: (f, a) => { if (!F[f]) throw new Error('no ' + f); return Promise.resolve().then(() => F[f](JSON.parse(JSON.stringify(a)))); },
    userRpc: (auth, f, a: any) => { if (auth !== U) throw new UserError('غير مصرح', 403);
      if (f === 'store_link_start') { const raw = a.p_kind === 'oauth' ? 'a'.repeat(63) + (++n % 10) : 'ABCDEF' + String(100000 + ++n); w.starts[raw] = { p: a.p_platform }; return Promise.resolve({ raw }); }
      if (f === 'store_link_confirm') { const s: any = Object.values(w.starts).find((x: any) => x.pending?.claim === a.p_claim); if (!s) throw new UserError('ابدأ الربط من جديد'); return Promise.resolve(mk(s.p, s.pending.p_merchant, s.pending.p_sealed)); }
      if (f === 'store_link_off') { w.links[a.p_link].status = 'off'; w.links[a.p_link].s = null; } return Promise.resolve(null); } });
  const post = (path: string, b: unknown, h: Record<string, string> = {}) => app.handle(new Request('https://x.test/functions/v1/stores' + path, { method: 'POST', headers: h, body: typeof b === 'string' ? b : JSON.stringify(b) }));
  const get = (path: string) => app.handle(new Request('https://x.test/functions/v1/stores' + path)), op = (b: unknown) => post('', b, { Authorization: U }), idle = async () => { while (w.jobs.length) await w.jobs.shift(); };
  const salla = async (event: string, data: unknown, o: { merchant?: number; at?: string; secret?: string } = {}) => { const b = JSON.stringify({ event, merchant: o.merchant ?? 5001, created_at: o.at || 'Sat Dec 26 2026 13:00:00 GMT+0300', data }); return post('/hook/salla', b, { 'x-salla-signature': await hmacHex(new TextEncoder().encode(b), o.secret || 'hook-salla') }); };
  const linkSalla = async () => { const t = P.issue('salla', '5001'); await salla('app.store.authorize', { access_token: t.access_token, refresh_token: t.refresh_token, expires: NOW / 1000 + 14 * 86400 }); const c = await (await op({ op: 'start', platform: 'salla', company: CO })).json(); await salla('app.settings.updated', { settings: { waad_code: c.code.toLowerCase() } }); return Object.values(w.links as any).at(-1) as any; };
  const linkZid = async () => { const s = await (await op({ op: 'start', platform: 'zid', company: CO })).json(), st = new URL(s.url).searchParams.get('state')!; P.S.codes.good = '6001'; const r = await get(`/callback/zid?code=good&state=${st}`), claim = r.headers.get('Location')!.split('claim=')[1]; const x = await (await op({ op: 'confirm', company: CO, claim })).json(); await idle(); return w.links[x.link]; };
  return { P, w, app, post, get, op, idle, salla, linkSalla, linkZid, S: P.S };
}

Deno.test('no keys: not available, nothing is called', async () => {
  const x = world({}); assertEquals(await (await x.op({ op: 'cfg' })).json(), { salla: false, zid: false });
  assertEquals([(await x.op({ op: 'start', platform: 'zid', company: CO })).status, (await x.post('/hook/salla', '{}')).status, (await x.post('/app/zid', '{}')).status, await (await x.post('', { op: 'sweep', key: 'job' })).json()], [409, 404, 404, { off: true }]);
  assertEquals([x.w.calls.length, (await x.get('/callback/zid?code=abcd&state=' + 'a'.repeat(64))).headers.get('Location')], [0, 'https://app.test/#/storelinks?err=off']);
  assertEquals((await world({ ...ENV, STORE_TOKEN_KEY: 'short' }).op({ op: 'start', platform: 'zid', company: CO })).status, 409);
});
Deno.test('a test address is used only by a function running on this machine', async () => {
  const seen: string[] = [], app = stores({ env: k => ({ ...ENV, SALLA_OAUTH_MODE: 'custom' } as any)[k] || '', appUrl: '', selfUrl: 'https://real.example/functions/v1/stores', now: () => NOW, sleep: () => Promise.resolve(), defer: () => {}, fetch: fetch, rpc: () => Promise.resolve(null), userRpc: () => Promise.resolve({ raw: 'a'.repeat(64) }) });
  for (const platform of ['salla', 'zid']) seen.push((await (await app.handle(new Request('https://x/stores', { method: 'POST', headers: { Authorization: U }, body: JSON.stringify({ op: 'start', platform, company: CO }) }))).json()).url.split('?')[0]);
  assertEquals(seen, ['https://accounts.salla.sa/oauth2/auth', 'https://oauth.zid.sa/oauth/authorize']);
});
Deno.test('Salla: keys by its signed message, the company by the code typed in the store', async () => {
  const x = world(), l = await x.linkSalla(); assertEquals([l.merchant, l.status, l.s.access.startsWith('v1.')], ['5001', 'on', true]);
  assertEquals(JSON.stringify(x.w).includes('salla-at-'), false);   // nothing in the database in clear
  assertEquals((await (await x.salla('app.settings.updated', { settings: { waad_code: 'ZZZZ-ZZZZ-ZZZZ' } })).json()).ok, false);
});
Deno.test('Salla: bad signature, replay, an old message about the keys', async () => {
  const x = world(), l = await x.linkSalla(), o = sallaSample(); x.S.salla.orders[9001] = o; const calls = x.w.calls.length;
  assertEquals([(await x.salla('order.created', o, { secret: 'other' })).status, (await x.post('/hook/salla', '{"event":"order.created","merchant":5001,"data":{"id":9001}}')).status, Object.keys(x.w.events).length, x.w.calls.length], [401, 401, 0, calls]);
  for (let i = 0; i < 3; i++) assertEquals((await x.salla('order.created', o)).status, 200); await x.idle();
  assertEquals([Object.keys(x.w.events).length, x.w.puts, x.w.orders['9001'].total, x.w.orders['9001'].problems], [1, 1, 333.5, []]);
  const v = l.ver; await x.salla('app.store.authorize', { access_token: 'stolen', refresh_token: 'r' }, { at: 'Fri Dec 25 2026 13:00:00 GMT+0300' }); assertEquals(l.ver, v);
});
Deno.test('Salla: the order is read again from the store, whatever the message says', async () => {
  const x = world(); await x.linkSalla(); x.S.salla.orders[9001] = sallaSample(); await x.salla('order.updated', { ...sallaSample(), amounts: { total: { amount: 1 } } }); await x.idle(); assertEquals(x.w.orders['9001'].total, 333.5);
  await x.salla('order.status.updated', { id: 5, order: { id: 9001 } }); await x.idle(); assertEquals([x.w.puts, x.w.events[Object.keys(x.w.events)[1]].ext_id], [2, '9001']);
  await x.salla('order.deleted', { id: 9001 }); await x.idle(); assertEquals(x.w.orders['9001'].state, 'cancelled');
});
Deno.test('another store: its message reaches no link', async () => {
  const x = world(); await x.linkSalla(); assertEquals([(await x.salla('order.created', sallaSample(), { merchant: 5999 })).status, Object.keys(x.w.events).length], [200, 0]);
  const z = await x.linkZid(), b = JSON.stringify(zidSample()); assertEquals([(await x.post('/hook/zid/' + z.id, b, { 'x-signature': await hmacHex(new TextEncoder().encode(b), 'hook-salla'), 'webhook-event': 'order.create' })).status, (await x.post('/hook/zid/' + L(9), b)).status, (await x.post('/hook/zid/abc', b)).status], [401, 401, 401]);
});
Deno.test('Zid: sign-in with a state that counts once, webhooks with a password of its own, orders', async () => {
  const x = world(), l = await x.linkZid(), h = x.S.zid.hooks; assertEquals([l.merchant, h.length, h[0].target_url.endsWith('/hook/zid/' + l.id), h[0].password.length], ['6001', 4, true, 64]);
  const st = Object.keys(x.w.starts)[0]; x.S.codes.more = '6001'; assertEquals([(await x.get(`/callback/zid?code=more&state=${st}`)).headers.get('Location'), (await x.get('/callback/zid?code=more&state=zz')).headers.get('Location')], ['https://app.test/#/storelinks?err=state', 'https://app.test/#/storelinks?err=state']);
  const o = zidSample(); x.S.zid.orders[8001] = o; const b = JSON.stringify(o), r = await x.post('/hook/zid/' + l.id, b, { 'x-signature': await hmacHex(new TextEncoder().encode(b), h[0].password), 'webhook-event': 'order.create' }); await x.idle();
  assertEquals([r.status, x.w.orders['8001'].total, x.w.orders['8001'].problems], [200, 82.79, []]);
});
Deno.test('renewal: ten at once use the refresh token once', async () => {
  const x = world(), l = await x.linkSalla(); x.S.salla.orders[9001] = sallaSample(); x.S.slow = 5; l.s.expires = new Date(NOW + 864e5).toISOString();
  await Promise.all(Array.from({ length: 10 }, (_, i) => x.salla('order.updated', { id: 9001, i }))); await x.idle();
  assertEquals([x.S.log.filter((c: string) => c.includes('/oauth2/token')).length, x.S.salla.closed, l.status, x.w.puts], [1, false, 'on', 10]);
});
Deno.test('an expired key is renewed once; a refused renewal asks to link again', async () => {
  const x = world(), l = await x.linkSalla(); x.S.salla.orders[9001] = sallaSample(); x.S.salla.tokens = {}; await x.salla('order.created', sallaSample()); await x.idle(); assertEquals([x.w.puts, l.status], [1, 'on']);
  x.S.salla.tokens = {}; x.S.salla.refresh = {}; await x.salla('order.updated', { id: 9001 }); await x.idle(); assertEquals([l.status, x.w.problems.includes('auth')], ['reconnect', true]);
  const n = x.w.calls.length; await x.post('', { op: 'sweep', key: 'job' }); assertEquals(x.w.calls.filter((c: string) => c.includes('token')).length, x.w.calls.slice(0, n).filter((c: string) => c.includes('token')).length);   // and is not tried again
});
Deno.test('renewed keys are kept even when the database fails for a moment', async () => {
  const x = world(), l = await x.linkSalla(); x.S.salla.orders[9001] = sallaSample(); x.S.salla.tokens = {}; x.w.failSave = 3; await x.salla('order.created', sallaSample()); await x.idle(); assertEquals([x.w.puts, l.status], [1, 'on']);
});
Deno.test('Zid keys are renewed before their yearly end', async () => {
  const x = world(), l = await x.linkZid(); l.issued = new Date(NOW - 301 * 864e5).toISOString(); await x.app.sync(l.id, NOW + 1e6); assertEquals([l.ver, l.status], [2, 'on']);
});
Deno.test('too many requests: a short wait is waited, a long one leaves the event for the job', async () => {
  const x = world(); await x.linkSalla(); x.S.salla.orders[9001] = sallaSample(); x.S.fail = [{ match: '/orders/9001', status: 429, times: 1, retry: '2' }]; await x.salla('order.created', sallaSample()); await x.idle(); assertEquals(x.w.puts, 1);
  x.S.fail = [{ match: '/orders/9001', status: 429, times: 1, retry: '60' }]; await x.salla('order.updated', { id: 9001 }); await x.idle(); const e: any = Object.values(x.w.events)[1]; assertEquals([x.w.puts, e.status, x.w.problems.at(-1)], [1, 'new', 'rate']);
  const r = await (await x.post('', { op: 'sweep', key: 'job' })).json(); assertEquals([r.events, e.status], [1, 'done']);
});
Deno.test('a partial outage: nothing is lost, the watermark stays', async () => {
  const x = world(), l = await x.linkZid(), mark = l.watermark; x.S.zid.orders[8001] = zidSample({ set: { updated_at: '2026-12-26 10:00:00' } }); x.S.fail = [{ match: '/v1/managers/store/orders', status: 503, times: 1 }]; x.w.t += 1000;
  assertEquals([(await x.app.sync(l.id, NOW + 1e6)).err, l.watermark === mark, x.w.puts], ['down', true, undefined]); assertEquals([(await x.app.sync(l.id, NOW + 1e6)).orders, l.watermark === mark, l.err], [1, false, null]);
});
Deno.test('catch-up: only orders that are new or changed are read', async () => {
  const x = world(), l = await x.linkSalla(); x.S.salla.orders = { 1: sallaSample({ set: { id: 1 } }), 2: sallaSample({ set: { id: 2 } }), 3: sallaSample({ date: '2026-01-01 00:00:00', set: { id: 3 } }) };
  assertEquals([(await x.app.sync(l.id, NOW + 1e6)).orders, (await x.app.sync(l.id, NOW + 1e6)).orders, Object.keys(x.w.orders)], [2, 0, ['1', '2']]); x.S.salla.orders[2].status = { slug: 'canceled' }; assertEquals([(await x.app.sync(l.id, NOW + 1e6)).orders, x.w.orders['2'].state], [1, 'cancelled']);
});
// a backlog (a pause, an outage): every order arrives, over as many runs as it takes, and «synced» is said only then
const backlog = (n: number, f: (i: number, at: string) => any) => Object.fromEntries(Array.from({ length: n }, (_, i) => [i + 1, f(i + 1, new Date(NOW + 7200e3 - (i + 1) * 60e3).toISOString().slice(0, 19).replace('T', ' '))]));
const ksa = (t: string) => new Date(Date.parse(t.replace(' ', 'T') + 'Z') + 3 * 3600e3).toISOString().slice(0, 19).replace('T', ' ');
const slow = (x: any, ms: number) => { const push = x.S.log.push.bind(x.S.log); x.S.log.push = (s: string) => { x.w.t += ms; return push(s); }; };   // each call takes time
Deno.test('Salla catch-up: a run cut by its time goes on in the next ones and loses nothing', async () => {
  const x = world(), l = await x.linkSalla(), mark = l.watermark; x.S.salla.orders = backlog(90, (i, t) => sallaSample({ date: ksa(t), set: { id: i } })); x.w.t = NOW + 7200e3; slow(x, 300); let runs = 0;
  do { await x.app.sync(l.id, x.w.t + 20000); runs++; if (Object.keys(x.w.orders).length < 90) assertEquals(l.watermark, mark); } while (Object.keys(x.w.orders).length < 90 && runs < 12);
  assertEquals(Object.keys(x.w.orders).length, 90); while (l.watermark === mark && runs++ < 15) await x.app.sync(l.id, x.w.t + 20000); assertEquals(l.watermark !== mark, true);
});
Deno.test('Salla catch-up: a first page the webhooks already brought does not hide the missed ones under it', async () => {
  const x = world(), l = await x.linkSalla(); x.S.salla.orders = backlog(75, (i, t) => sallaSample({ date: ksa(t), set: { id: i } })); x.w.t = NOW + 7200e3;
  for (let i = 1; i <= 40; i++) x.w.orders[i] = { raw: 'under_review', total: 333.5 };
  assertEquals([(await x.app.sync(l.id, x.w.t + 1e7)).orders, Object.keys(x.w.orders).length], [35, 75]);
  x.w.t += 3 * 3600e3; await x.app.sync(l.id, x.w.t + 1e7); const calls = x.w.calls.length; x.w.t += 3600e3; await x.app.sync(l.id, x.w.t + 1e7); assertEquals(x.w.calls.length - calls <= 3, true);   // nothing new: it stops at the first page
});
Deno.test('Salla catch-up: «too many requests» in the middle loses nothing', async () => {
  const x = world(), l = await x.linkSalla(), mark = l.watermark; x.S.salla.orders = backlog(70, (i, t) => sallaSample({ date: ksa(t), set: { id: i } })); x.w.t = NOW + 7200e3; x.S.fail = [{ match: 'GET /salla/admin/v2/orders/45', status: 429, times: 1, retry: '60' }];
  assertEquals([(await x.app.sync(l.id, x.w.t + 1e7)).err, l.watermark], ['rate', mark]); await x.app.sync(l.id, x.w.t + 1e7); assertEquals([Object.keys(x.w.orders).length, l.watermark === mark], [70, false]);
});
Deno.test('Salla catch-up: more than 600 orders in one run', async () => {
  const x = world(), l = await x.linkSalla(); l.since = new Date(NOW - 5 * 864e5).toISOString(); l.watermark = l.since; x.S.salla.orders = backlog(650, (i, t) => sallaSample({ date: ksa(t), set: { id: i } })); x.w.t = NOW + 7200e3; await x.app.sync(l.id, x.w.t + 1e7); assertEquals(Object.keys(x.w.orders).length, 650);
});
Deno.test('Zid catch-up: a backlog longer than one run is finished by the next ones', async () => {
  const x = world(), l = await x.linkZid(), mark = l.watermark = l.since; x.S.zid.orders = backlog(260, (i, t) => zidSample({ set: { id: i, created_at: t, updated_at: t } })); x.w.t = NOW + 7200e3; slow(x, 9000);
  for (let k = 0; k < 4 && l.watermark === mark; k++) await x.app.sync(l.id, x.w.t + 20000); assertEquals([Object.keys(x.w.orders).length, l.watermark === mark], [260, false]);
});
Deno.test('Zid catch-up: cut, then stopped for more than a day: it starts over and finishes', async () => {
  const x = world(), l = await x.linkZid(), mark = l.watermark = l.since; x.S.zid.orders = backlog(260, (i, t) => zidSample({ set: { id: i, created_at: t, updated_at: t } })); x.w.t = NOW + 7200e3; slow(x, 9000);
  await x.app.sync(l.id, x.w.t + 20000); assertEquals([Object.keys(x.w.orders).length < 260, !!l.resume], [true, true]); x.w.t += 30 * 3600e3;
  for (let k = 0; k < 4 && l.watermark === mark; k++) await x.app.sync(l.id, x.w.t + 20000); assertEquals([Object.keys(x.w.orders).length, l.watermark === mark], [260, false]);
});
Deno.test('Zid: linked again, what changed while it was apart is read', async () => {
  const x = world(), l = await x.linkZid(); l.watermark = new Date(NOW - 3 * 864e5).toISOString(); l.since = new Date(NOW).toISOString();   // disconnected three days ago, linked again now
  x.S.zid.orders[8001] = zidSample({ set: { order_status: { code: 'cancelled' }, created_at: '2026-12-20 09:00:00', updated_at: '2026-12-24 09:00:00' } }); await x.app.sync(l.id, NOW + 1e6); assertEquals(x.w.orders['8001']?.state, 'cancelled');
});
Deno.test('new keys that arrive during a renewal are used, not taken for a refusal', async () => {
  for (const refuse of [false, true]) { const x = world(), l = await x.linkSalla(); x.S.salla.orders[9001] = sallaSample(); x.S.salla.tokens = {};
    const old = x.P.handle; let once = true; x.P.handle = async (r: Request) => { if (once && r.url.includes('/oauth2/token')) { once = false; if (refuse) x.S.salla.refresh = {}; const a = refuse ? null : await old(r); const t = x.P.issue('salla', '5001'); await x.salla('app.store.authorize', { ...t, expires: NOW / 1000 + 14 * 86400 }); return a || await old(r); } return old(r); };
    await x.salla('order.created', sallaSample()); await x.idle(); assertEquals([l.status, x.w.puts], ['on', 1]); }
});
Deno.test('while switched off the platforms\' doors do not exist: nothing for the error log', async () => {
  const x = world({}); assertEquals([(await x.post('/hook/salla', '{}')).status, (await x.post('/hook/zid/' + L(1), '{}')).status, (await x.post('/app/zid', '{}')).status], [404, 404, 404]);
});
Deno.test('a total that does not add up is held with its reason', async () => {
  const x = world(); await x.linkSalla(); const o = sallaSample(); o.amounts.total.amount = 333.49; x.S.salla.orders[9001] = o; await x.salla('order.created', o); await x.idle(); assertEquals(x.w.orders['9001'].problems, ['total']);
});
Deno.test('quantities and prices: a wrong item is named and does not hold the others', async () => {
  const x = world(), l = await x.linkSalla(); x.S.refuse = ['12']; x.w.push = [{ id: 'a', product: '11', variant: null, qty: 4, price: 115 }, { id: 'b', product: '12', variant: null, qty: 3, price: null }, { id: 'c', product: '13', variant: '131', qty: 2, price: 10 }];
  await x.app.sync(l.id, NOW + 1e6); const by: any = Object.fromEntries(x.w.pushed.map((r: any) => [r.id, r]));
  assertEquals([x.S.stock, x.S.price, by.a.err, by.b.err, by.b.qty_ok, by.c.qty_ok, by.c.err], [{ 11: 4, 131: 2 }, { 11: 115 }, null, 'refused', false, true, 'variant_price']);
  const z = world(), k = await z.linkZid(); z.S.refuse = ['p2']; z.w.push = [{ id: 'a', product: 'p1', variant: null, qty: 7, price: 5 }, { id: 'b', product: 'p2', variant: null, qty: null, price: 6 }]; await z.app.sync(k.id, NOW + 1e6);
  assertEquals([z.S.stock, z.S.price, z.w.pushed.map((r: any) => r.err)], [{ p1: 7 }, { p1: 5 }, [null, 'refused']]);
});
Deno.test('disconnect: the webhooks and the keys go, a late message changes nothing', async () => {
  const x = world(), l = await x.linkZid(), pw = x.S.zid.hooks[0].password; assertEquals((await x.op({ op: 'off', link: l.id })).status, 200); assertEquals([x.S.zid.hooks.length, l.s, l.status], [0, null, 'off']);
  const b = JSON.stringify(zidSample()); assertEquals([(await x.post('/hook/zid/' + l.id, b, { 'x-signature': await hmacHex(new TextEncoder().encode(b), pw), 'webhook-event': 'order.create' })).status, Object.keys(x.w.events).length], [401, 0]);
  const s = await x.linkSalla(); await x.salla('app.uninstalled', { id: 1 }); assertEquals([s.status, s.s], ['off', null]); await x.salla('order.created', sallaSample()); assertEquals(Object.keys(x.w.events).length, 0);
});
Deno.test('Zid app events: only with the secret header', async () => {
  const x = world(), l = await x.linkZid(), b = { event_name: 'app.market.application.uninstall', store_id: 6001 }; assertEquals([(await x.post('/app/zid', b)).status, l.status], [401, 'on']); assertEquals([(await x.post('/app/zid', b, { 'x-waad-app-secret': 'zid-app' })).status, l.status], [200, 'off']);
});
Deno.test('who may call what', async () => {
  const x = world(); assertEquals([(await x.post('', { op: 'cfg' })).status, (await x.post('', { op: 'start', platform: 'zid', company: CO }, { Authorization: 'Bearer someone-else-0123456789' })).status, (await x.post('', { op: 'sweep', key: 'no' })).status, (await x.op({ op: 'start', platform: 'etsy', company: CO })).status, (await x.op({ op: 'sync', link: 'x' })).status, (await x.get('/x')).status], [401, 403, 403, 400, 400, 404]);
  assertEquals((await x.get('/start/zid')).headers.get('Location'), 'https://app.test/#/storelinks?start=zid');
});
