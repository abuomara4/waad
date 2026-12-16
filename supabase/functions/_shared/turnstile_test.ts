import { assert, assertEquals } from 'jsr:@std/assert@1';
import { ACTION, clientIp, handler, hostList, hostOk, limiter, MAX_BODY, parseInput, SITEVERIFY, verify, type Deps } from './turnstile.ts';

const APP = { name: 'مكتب الاختبار', license_no: 'L-1', email: 'a@b.sa' };
type Call = { url: string; body: string; headers: Record<string, string> };
// a mocked network: Cloudflare's siteverify answers `cf`, the database answers `db`
function net(cf: unknown, db: { status: number; body: unknown } = { status: 204, body: null }, cfStatus = 200) {
  const calls: Call[] = [];
  const f = (async (i: string | URL | Request, o?: RequestInit) => {
    const url = String(i), body = o && o.body ? String(o.body) : '';
    calls.push({ url, body, headers: (o && o.headers || {}) as Record<string, string> });
    if (url === SITEVERIFY) return new Response(JSON.stringify(cf), { status: cfStatus });
    if (url.endsWith('/rest/v1/rpc/law_firm_apply_verified')) return new Response(db.body === null ? null : JSON.stringify(db.body), { status: db.status });
    throw new Error('unexpected ' + url);
  }) as typeof fetch;
  return { f, calls };
}
const deps = (f: typeof fetch, over: Partial<Deps> = {}): Deps => ({ secret: 'sec-123', url: 'https://x.supabase.co', serviceKey: 'svc', hosts: hostList(''), fetch: f, allow: limiter(), ...over });
const post = (body: unknown, ip = '198.51.100.9', raw?: string) => new Request('https://x.supabase.co/functions/v1/lawfirm', { method: 'POST',
  headers: { 'content-type': 'application/json', 'cf-connecting-ip': ip }, body: raw ?? JSON.stringify(body) });
const GOOD = { success: true, hostname: 'abuomara4.github.io', action: ACTION };

Deno.test('turnstile: a passed check sends the application with the visitor address to the server-only path', async () => {
  const n = net(GOOD);
  const r = await handler(deps(n.f))(post({ p: APP, token: 'tok-ok' }));
  assertEquals(r.status, 200); assertEquals(await r.json(), { ok: true });
  assertEquals(n.calls.length, 2);
  const sv = new URLSearchParams(n.calls[0].body);
  assertEquals([sv.get('secret'), sv.get('response'), sv.get('remoteip')], ['sec-123', 'tok-ok', '198.51.100.9']);
  assertEquals(n.calls[1].url, 'https://x.supabase.co/rest/v1/rpc/law_firm_apply_verified');
  assertEquals(JSON.parse(n.calls[1].body), { p: APP, p_ip: '198.51.100.9' });
  assertEquals(n.calls[1].headers.Authorization, 'Bearer svc');
});
Deno.test('turnstile: a failed check never reaches the database', async () => {
  const n = net({ success: false, 'error-codes': ['invalid-input-response'] });
  const r = await handler(deps(n.f))(post({ p: APP, token: 'bad' }));
  assertEquals(r.status, 400); const j = await r.json();
  assertEquals(j.code, 'robot'); assert(j.message.includes('روبوت') && j.message_en.includes('robot'));
  assertEquals(n.calls.length, 1);
});
Deno.test('turnstile: a used or old token asks for a new check', async () => {
  const n = net({ success: false, 'error-codes': ['timeout-or-duplicate'] });
  assertEquals((await (await handler(deps(n.f))(post({ p: APP, token: 't' }))).json()).code, 'expired');
});
Deno.test('turnstile: without TURNSTILE_SECRET every application is refused (fails closed), in Arabic', async () => {
  const n = net(GOOD);
  const r = await handler(deps(n.f, { secret: '' }))(post({ p: APP, token: 't' }));
  assertEquals(r.status, 503); const j = await r.json();
  assertEquals(j.code, 'off'); assert(/الخادم/.test(j.message));
  assertEquals(n.calls.length, 0);
  assertEquals(await (await handler(deps(n.f, { secret: '' }))(new Request('https://x/', { method: 'GET' }))).json(), { ready: false });
  assertEquals(await (await handler(deps(n.f))(new Request('https://x/', { method: 'GET' }))).json(), { ready: true });
});
Deno.test('turnstile: another site\'s hostname or another action is refused', async () => {
  for (const cf of [{ ...GOOD, hostname: 'evil.example' }, { ...GOOD, hostname: 'github.io' }, { ...GOOD, action: 'login' }, { ...GOOD, hostname: undefined }]) {
    const n = net(cf);
    const r = await handler(deps(n.f))(post({ p: APP, token: 't' }));
    assertEquals([r.status, (await r.json()).code, n.calls.length], [400, 'robot', 1]);
  }
  assertEquals((await verify(net({ ...GOOD, hostname: 'waad-4k1.pages.dev' }).f, 's', 't', null, hostList(''))).ok, true);
  assertEquals((await verify(net({ ...GOOD, hostname: 'abc123.waad-4k1.pages.dev' }).f, 's', 't', null, hostList(''))).ok, true);   // a Pages preview
  assertEquals((await verify(net({ ...GOOD, hostname: 'waad.sa' }).f, 's', 't', null, hostList(' Waad.sa ,bad host'))).ok, true);   // the own domain, from the environment
  assert(!hostOk('xwaad-4k1.pages.dev', hostList('')));
});
Deno.test('turnstile: an oversized or malformed input is refused before Cloudflare is asked', async () => {
  const n = net(GOOD), h = handler(deps(n.f));
  assertEquals((await h(post(null, '1.1.1.1', JSON.stringify({ p: { note: 'x'.repeat(MAX_BODY) }, token: 't' })))).status, 413);
  assertEquals((await h(post(null, '1.1.1.2', '{not json'))).status, 400);
  assertEquals((await (await h(post({ p: [1, 2], token: 't' }, '1.1.1.3'))).json()).code, 'bad');
  const many: Record<string, number> = {}; for (let i = 0; i < 41; i++) many['k' + i] = i;
  assertEquals((await (await h(post({ p: many, token: 't' }, '1.1.1.4'))).json()).code, 'bad');
  assertEquals((await (await h(post({ p: APP }, '1.1.1.5'))).json()).code, 'robot');
  assertEquals((await (await h(post({ p: APP, token: 'x'.repeat(2049) }, '1.1.1.6'))).json()).code, 'robot');
  assertEquals(parseInput(JSON.stringify({ p: APP, token: 'a b' })), 'robot');
  assertEquals(n.calls.length, 0);
});
Deno.test('turnstile: one address is limited before Cloudflare is asked', async () => {
  const n = net(GOOD), h = handler(deps(n.f, { allow: limiter(3, 60000) }));
  const st: number[] = [];
  for (let i = 0; i < 5; i++) st.push((await h(post({ p: APP, token: 't' }, '203.0.113.5'))).status);
  assertEquals(st, [200, 200, 200, 429, 429]);
  assertEquals((await h(post({ p: APP, token: 't' }, '203.0.113.6'))).status, 200);   // another address is not held back
  const l = limiter(1, 1000); assert(l('a', 0) && !l('a', 500) && l('a', 1500));
});
Deno.test('turnstile: the database\'s own refusal reaches the applicant; an outage does not leak details', async () => {
  let n = net(GOOD, { status: 400, body: { message: 'طلبات كثيرة من هذا الجهاز اليوم، حاول غدا أو تواصل معنا' } });
  let r = await handler(deps(n.f))(post({ p: APP, token: 't' }));
  assertEquals([r.status, (await r.json()).message], [400, 'طلبات كثيرة من هذا الجهاز اليوم، حاول غدا أو تواصل معنا']);
  n = net(GOOD, { status: 500, body: { message: 'internal detail' } });
  r = await handler(deps(n.f))(post({ p: APP, token: 't' }));
  assertEquals([r.status, (await r.json()).code], [503, 'down']);
  n = net({}, undefined, 502);
  r = await handler(deps(n.f))(post({ p: APP, token: 't' }));
  assertEquals([r.status, (await r.json()).code, n.calls.length], [503, 'down', 1]);
});
Deno.test('turnstile: the visitor address comes from Cloudflare first, anything malformed is ignored', () => {
  assertEquals(clientIp(new Headers({ 'cf-connecting-ip': '203.0.113.1', 'x-forwarded-for': '10.0.0.1' })), '203.0.113.1');
  assertEquals(clientIp(new Headers({ 'x-forwarded-for': '2001:db8::1, 10.0.0.1' })), '2001:db8::1');
  assertEquals(clientIp(new Headers({ 'x-forwarded-for': '<script>' })), null);
  assertEquals(clientIp(new Headers()), null);
});
Deno.test('turnstile: preflight and other methods', async () => {
  const h = handler(deps(net(GOOD).f));
  const o = await h(new Request('https://x/', { method: 'OPTIONS' }));
  assertEquals(o.status, 200); assert((o.headers.get('access-control-allow-methods') || '').includes('POST'));
  assertEquals((await h(new Request('https://x/', { method: 'PUT', body: 'x' }))).status, 405);
});
