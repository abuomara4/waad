// «stores» (0361): the link with a company's own Salla or Zid store. Everything the function does, with the database, the network and the
// clock passed in, so it is tested offline against invented platforms (stores_core_test.ts). The addresses people and platforms call:
//   POST /stores {op}                 the app, with the user's own login: cfg, start, confirm, sync, items, off · op sweep: the scheduled job (its database key)
//   GET  /stores/start/{platform}     where a platform sends a merchant who pressed «install»: back to Waad's screen, he starts there
//   GET  /stores/callback/{platform}  the platform's sign-in came back: the state counts once, the keys wait for the same user to confirm
//   POST /stores/hook/salla           Salla's webhook (app and orders), signed with the app's webhook secret
//   POST /stores/hook/zid/{link}      Zid's order webhook, signed with that store's own password
//   POST /stores/app/zid              Zid's app events: unsigned by Zid, so a secret header the owner sets there
// While a platform's keys are not set in the function's secrets it is «not available yet» and nothing is called. Keys are sealed before
// they reach the database, and never appear in an answer, a log or an error. An order's content is always read again from the store.
import { hmacHex, iso, type NOrder, num, type Platform, type PRow, riyadhText, sallaExpiry, sallaOrder, sallaProducts, sameText, seal, sha256, signedBy, unseal, zidOrder, zidProducts } from './stores.ts';

// deno-lint-ignore no-explicit-any
type Any = any;
export type Deps = {
  env: (k: string) => string; appUrl: string; selfUrl: string; now: () => number; fetch: typeof fetch; sleep: (ms: number) => Promise<void>; defer: (p: Promise<unknown>) => void;
  rpc: (fn: string, a: Record<string, unknown>) => Promise<Any>;                       // the service key
  userRpc: (auth: string, fn: string, a: Record<string, unknown>) => Promise<Any>;     // the caller's own login; throws UserError
};
export class UserError extends Error { constructor(m: string, public status = 400) { super(m); } }
class ApiErr extends Error { constructor(public kind: 'auth' | 'rate' | 'down' | 'scope' | 'other', public status = 0, public body: Any = null) { super(kind); } }
type Keys = { link: string; platform: Platform; merchant: string; live: boolean; status: string; access: string; refresh: string | null; bearer: string | null; hook: string | null; expires: string | null; issued: string; ver: number; watermark: string; since: string; err: string | null; resume: string | null; resume_mark: string | null };

const CORS = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, GET, OPTIONS' };
const reply = (b: unknown, status = 200) => new Response(JSON.stringify(b), { status, headers: { ...CORS, 'Content-Type': 'application/json', 'Cache-Control': 'no-store' } });
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/, DAY = 864e5, MAX_BODY = 1_500_000;
const S_EV = /^order\.(created|updated|status\.updated|cancelled|refunded|deleted|products\.updated|payment\.updated|coupon\.updated|total\.price\.updated)$/;
const Z_EV = ['order.create', 'order.status.update', 'order.payment_status.update', 'order.refund.create'];
const OFF = 'الربط مع هذه المنصة غير متاح بعد';

export function stores(d: Deps) {
  const E = (k: string) => (d.env(k) || '').trim(), key = () => E('STORE_TOKEN_KEY');
  const mode = () => E('SALLA_OAUTH_MODE') === 'custom' ? 'custom' : 'easy';
  const ready = (p: Platform) => key().length >= 32 && (p === 'salla' ? !!(E('SALLA_CLIENT_ID') && E('SALLA_CLIENT_SECRET') && E('SALLA_WEBHOOK_SECRET') && (mode() === 'custom' || /^\d+$/.test(E('SALLA_APP_ID')))) : !!(E('ZID_CLIENT_ID') && E('ZID_CLIENT_SECRET') && E('ZID_APP_EVENT_SECRET')));
  // the platforms' addresses; a test server may stand in for them only when the function itself runs on this machine
  const local = /^http:\/\/(127\.0\.0\.1|localhost)[:/]/.test(d.selfUrl), host = (k: string, v: string) => (local && E(k)) || v;
  const SA = () => host('SALLA_ACCOUNTS', 'https://accounts.salla.sa'), SP = () => host('SALLA_API', 'https://api.salla.dev/admin/v2'), ZA = () => host('ZID_OAUTH', 'https://oauth.zid.sa'), ZP = () => host('ZID_API', 'https://api.zid.sa');
  const bind = (p: string, m: string) => p + ':' + m;
  const net = async (url: string, o: RequestInit) => { try { return await d.fetch(url, { ...o, redirect: 'manual', signal: AbortSignal.timeout(20000) }); } catch { throw new ApiErr('down'); } };

  async function sealAll(p: Platform, m: string, t: { access: string; refresh?: string | null; bearer?: string | null; hook?: string | null; expires: string }) {
    const s = (x?: string | null) => x ? seal(x, key(), bind(p, m)) : Promise.resolve(null);
    return { access: await s(t.access), refresh: await s(t.refresh), bearer: await s(t.bearer), hook: await s(t.hook), expires: t.expires };
  }
  const tokens = (p: Platform, j: Any) => p === 'salla' ? { access: String(j.access_token || ''), refresh: j.refresh_token ? String(j.refresh_token) : null, bearer: null, expires: sallaExpiry(j.expires ?? j.expires_in, d.now()) }
    : { access: String(j.access_token || ''), refresh: j.refresh_token ? String(j.refresh_token) : null, bearer: String(j.authorization || ''), expires: new Date(d.now() + (Number(j.expires_in) > 0 ? Number(j.expires_in) : 365 * 86400) * 1000).toISOString() };
  const tokenCall = (p: Platform, f: Record<string, string>) => net(p === 'salla' ? SA() + '/oauth2/token' : ZA() + '/oauth/token', { method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded', Accept: 'application/json' },
    body: new URLSearchParams({ ...f, client_id: E(p === 'salla' ? 'SALLA_CLIENT_ID' : 'ZID_CLIENT_ID'), client_secret: E(p === 'salla' ? 'SALLA_CLIENT_SECRET' : 'ZID_CLIENT_SECRET') }) });
  const callbackUrl = (p: Platform) => `${d.selfUrl}/callback/${p}`;

  /* ----- the store's API with the link's keys ----- */
  const readKeys = async (link: string): Promise<Keys> => { const k = await d.rpc('sl_keys', { p_link: link }); if (!k) throw new ApiErr('auth'); return k; };
  // one renewal at a time: whoever does not hold it waits for the new keys instead of using the same refresh token twice
  async function renew(k: Keys): Promise<Keys> {
    if (!k.refresh) { await d.rpc('sl_problem', { p_link: k.link, p_err: 'auth' }); throw new ApiErr('auth'); }
    const lease = await d.rpc('sl_refresh_begin', { p_link: k.link, p_ver: k.ver });
    if (!lease) { for (let i = 0; i < 12; i++) { await d.sleep(1000); const n = await readKeys(k.link); if (n.ver !== k.ver) return n; } throw new ApiErr('down'); }
    const r = await tokenCall(k.platform, { grant_type: 'refresh_token', refresh_token: await unseal(k.refresh, key(), bind(k.platform, k.merchant)) });   // a lost answer keeps the lease: no second try at once
    if (r.status >= 500 || r.status === 429) throw new ApiErr('down', r.status);
    const j = await r.json().catch(() => ({})), t = tokens(k.platform, j);
    // the platform may send new keys by itself meanwhile (Salla, app.store.authorize): then those count, whatever became of this renewal
    const newer = async () => { const x: Keys | null = await d.rpc('sl_keys', { p_link: k.link }); return x && x.ver !== k.ver ? x : null; };
    if (!r.ok || !t.access || (k.platform === 'zid' && !t.bearer)) { const x = await newer(); if (x) return x; await d.rpc('sl_problem', { p_link: k.link, p_err: 'auth' }); throw new ApiErr('auth', r.status); }
    const s = await sealAll(k.platform, k.merchant, t);
    for (let i = 0; ; i++) { try { if (!(await d.rpc('sl_refresh_done', { p_link: k.link, p_lease: lease, p_sealed: s }))) { const x = await newer(); if (x) return x; throw new ApiErr('auth'); } break; } catch (e) { if (e instanceof ApiErr || i >= 4) throw e; await d.sleep(500 * (i + 1)); } }
    return readKeys(k.link);
  }
  const aging = (k: Keys) => k.platform === 'salla' ? (!!k.expires && Date.parse(k.expires) < d.now() + 3 * DAY) : Date.parse(k.issued) < d.now() - 300 * DAY;   // Zid's refresh token lives a year
  class Api {
    constructor(public k: Keys) {}
    static async open(link: string) { let k = await readKeys(link); if (!ready(k.platform)) throw new ApiErr('down'); if (aging(k)) k = await renew(k); return new Api(k); }
    async raw(method: string, path: string, body?: unknown): Promise<Response> {
      const k = this.k, open = (s: string) => unseal(s, key(), bind(k.platform, k.merchant)), h: Record<string, string> = { Accept: 'application/json' };
      if (k.platform === 'salla') h.Authorization = 'Bearer ' + await open(k.access);
      else Object.assign(h, { Authorization: 'Bearer ' + await open(k.bearer!), 'X-Manager-Token': await open(k.access), 'Store-Id': k.merchant, Role: 'Manager', 'Accept-Language': 'ar' });
      if (body !== undefined) h['Content-Type'] = 'application/json';
      return net((k.platform === 'salla' ? SP() : ZP()) + path, { method, headers: h, ...(body === undefined ? {} : { body: JSON.stringify(body) }) });
    }
    async call(method: string, path: string, body?: unknown): Promise<Any> {
      for (let i = 0, renewed = false; ; i++) {
        const r = await this.raw(method, path, body);
        if (r.status === 401 && !renewed) { renewed = true; const n = await readKeys(this.k.link); this.k = n.ver !== this.k.ver ? n : await renew(this.k); continue; }
        if (r.status === 429) { const w = Number(r.headers.get('Retry-After')) || 0; if (i < 2 && w > 0 && w <= 5) { await d.sleep(w * 1000); continue; } throw new ApiErr('rate', 429); }
        if (r.status === 204) return null;
        const j = await r.json().catch(() => null);
        if (r.ok && (j !== null)) return j;
        if (r.status === 401) { await d.rpc('sl_problem', { p_link: this.k.link, p_err: 'auth' }); throw new ApiErr('auth', 401); }
        throw new ApiErr(r.status === 403 ? 'scope' : r.status >= 500 || r.status < 400 ? 'down' : 'other', r.status, j);
      }
    }
  }
  const kind = (e: unknown) => e instanceof ApiErr ? e.kind : 'other';

  async function readOrder(a: Api, id: string): Promise<NOrder> {
    if (!/^[A-Za-z0-9-]{1,60}$/.test(id)) throw new ApiErr('other', 404);
    if (a.k.platform === 'zid') { const j = await a.call('GET', `/v1/managers/store/orders/${id}/view`); if (!j?.order?.products) throw new ApiErr('other'); return zidOrder(j.order); }
    const o = await a.call('GET', `/orders/${id}?format=light`), it = await a.call('GET', `/orders/items?order_id=${id}`);
    if (!o?.data?.id || !Array.isArray(it?.data)) throw new ApiErr('other'); return sallaOrder(o.data, it.data);
  }
  async function doEvent(id: string): Promise<boolean> {
    const e = await d.rpc('sl_event_get', { p_id: id }); if (!e || e.status !== 'new') return true;
    try {
      if (e.event === 'order.deleted') await d.rpc('sl_order_gone', { p_link: e.link, p_ext: e.ext_id });
      else { const a = await Api.open(e.link);
        try { await d.rpc('sl_order_put', { p_link: e.link, p_n: await readOrder(a, e.ext_id) }); }
        catch (x) { if (x instanceof ApiErr && x.status === 404) await d.rpc('sl_order_gone', { p_link: e.link, p_ext: e.ext_id }); else throw x; } }
      await d.rpc('sl_event_done', { p_id: id, p_ok: true }); return true;
    } catch (x) {
      await d.rpc('sl_event_done', { p_id: id, p_ok: false }); if (kind(x) !== 'other') await d.rpc('sl_problem', { p_link: e.link, p_err: kind(x) }); return false;
    }
  }

  /* ----- catch-up, products, quantities and prices ----- */
  // Everything the store changed since the watermark. A run that its time or a refusal cuts keeps where it reached (sl_progress) and the next one
  // goes on from there; the watermark moves only after a whole pass, to the moment that pass began, so what changed meanwhile is in the next one.
  async function pull(a: Api, until: number): Promise<number> {
    const link = a.k.link, old = !a.k.resume_mark || Date.parse(a.k.resume_mark) < d.now() - DAY, mark = old ? new Date(d.now()).toISOString() : a.k.resume_mark!; let at = old ? null : a.k.resume, n = 0;
    const reached = (r: string | null) => d.rpc('sl_progress', { p_link: link, p_resume: r, p_mark: mark });
    if (old && a.k.resume_mark) await reached(null);   // a place kept for more than a day is dropped with its moment, else every later run would find it old again and start over for ever
    if (a.k.platform === 'zid') {
      const from = encodeURIComponent(riyadhText(new Date(Date.parse(a.k.watermark) - 15 * 60e3))); let cur: string | null = at || '';
      while (cur !== null) {
        if (d.now() > until) return n;
        let j: Any; try { j = await a.call('GET', `/v1/managers/store/orders?payload_type=default&date_attribute=updated_at&date_from=${from}&per_page=50&cursor=${encodeURIComponent(cur)}`); }
        catch (e) { if (at && kind(e) === 'other') await reached(null); throw e; }   // the kept cursor is no longer accepted: the next run starts over
        at = null;
        for (const o of j.orders || []) { if (!o.products) throw new ApiErr('other'); await d.rpc('sl_order_put', { p_link: link, p_n: zidOrder(o) }); n++; }
        cur = j.next_cursor || null; if (cur) await reached(cur);
      }
    } else {
      // newest change first, asked for in sequence (Salla answers a page that is jumped to with nothing). The pages an earlier run finished are only
      // passed over: a change moves an order to the front, so what was unread can only be further on (one page back covers deleted orders).
      const low = Date.parse(a.k.watermark) - 30 * 60e3, done = Math.max(Number(at) - 1 || 0, 0);   // Salla keeps a page for 15 minutes
      for (let page = 1; ; page++) {
        if (d.now() > until) return n;
        const j = await a.call('GET', `/orders?sort_by=updated_at-desc&per_page=30&page=${page}`), all: Any[] = j.data || [], pages = j.pagination?.totalPages || 1;
        if (!all.length && page < pages) throw new ApiErr('down');
        if (all.length && page > done) {
          const known = await d.rpc('sl_known', { p_link: link, p_ids: all.map(o => String(o.id)) });   // an order from before the link counts only when it is already here
          const want = all.filter(o => { const k = known[String(o.id)], t = iso(o.date, 'riyadh'); if (!k) return !t || Date.parse(t) >= Date.parse(a.k.since) - 60e3; return k.raw !== String(o.status?.slug || '').toLowerCase() || k.total !== num(o.total).toFixed(2); });
          for (const o of want) { if (d.now() > until) return n; await d.rpc('sl_order_put', { p_link: link, p_n: await readOrder(a, String(o.id)) }); n++; }
          // the end is an order last changed before the watermark, never «nothing new on this page»: the webhooks may have brought the newest ones only
          if (page < pages) { const z = all[all.length - 1]; let t = iso(z.updated_at, 'riyadh');
            if (!t) try { t = iso((await a.call('GET', `/orders/${z.id}?format=light`))?.data?.updated_at, 'riyadh'); } catch (e) { if (!(e instanceof ApiErr) || e.status !== 404) throw e; }
            if (t && Date.parse(t) < low) break; await reached(String(page + 1)); }
        }
        if (page >= pages) break;
      }
    }
    await d.rpc('sl_synced', { p_link: link, p_mark: mark });
    return n;
  }
  async function products(a: Api, until: number): Promise<{ n: number; whole: boolean }> {
    let n = 0;
    for (let page = 1; page <= 200; page++) {
      if (d.now() > until) return { n, whole: false };
      let rows: PRow[], more: boolean;
      if (a.k.platform === 'salla') { const j = await a.call('GET', `/products?per_page=60&page=${page}`); rows = sallaProducts(j.data); more = page < (j.pagination?.totalPages || 1); }
      else { const j = await a.call('GET', `/v1/products/?extended=true&page_size=100&page=${page}`); rows = zidProducts(j.results); more = !!j.next; }
      if (rows.length) { await d.rpc('sl_items_put', { p_link: a.k.link, p_rows: rows }); n += rows.length; }
      if (!more) break;
    }
    return { n, whole: true };
  }
  type Row = { id: string; product: string; variant: string | null; qty: number | null; price: number | null };
  async function push(a: Api, until: number): Promise<number> {
    const rows: Row[] = await d.rpc('sl_push_rows', { p_link: a.k.link, p_limit: 100 }); if (!rows?.length) return 0;
    const done = new Map<string, Any>(rows.map(r => [r.id, { id: r.id, qty: r.qty, price: r.price, qty_ok: false, price_ok: false, err: null, sent: false }]));
    const salla = a.k.platform === 'salla', no = (r: Row, m: string) => { done.get(r.id).err = m; done.get(r.id).sent = true; };
    // a refused batch is sent again one by one, so one wrong item does not hold the others and is named
    const batch = async (list: Row[], what: 'qty' | 'price', send: (x: Row[]) => Promise<Any>) => {
      const good = (r: Row) => { done.get(r.id)[what + '_ok'] = true; done.get(r.id).sent = true; };
      for (let i = 0; i < list.length; i += 50) { const part = list.slice(i, i + 50); if (d.now() > until) return;
        try { const j = await send(part), bad = new Map((Array.isArray(j?.validation_errors) ? j.validation_errors : []).map((e: Any) => [String(e.product_id), 1])); part.forEach(r => bad.has(r.variant || r.product) ? no(r, 'refused') : good(r)); }
        catch (e) { if (!(e instanceof ApiErr) || e.kind !== 'other') throw e;
          if (e.body?.validation_errors) { const bad = new Set(e.body.validation_errors.map((x: Any) => String(x.product_id))); part.forEach(r => bad.has(r.variant || r.product) ? no(r, 'refused') : good(r)); continue; }
          if (part.length === 1) { no(part[0], 'refused'); continue; }
          for (const r of part) { if (d.now() > until) return; try { await send([r]); good(r); } catch (x) { if (!(x instanceof ApiErr) || x.kind !== 'other') throw x; no(r, 'refused'); } } } } };
    let stop: unknown = null;
    try {
      const q = rows.filter(r => r.qty !== null), p = rows.filter(r => r.price !== null);
      if (q.length) {
        if (salla) await batch(q, 'qty', x => a.call('POST', '/products/quantities/bulk', { products: x.map(r => ({ identifer_type: r.variant ? 'variant_id' : 'id', identifer: r.variant || r.product, quantity: r.qty, mode: 'overwrite' })) }));   // «identifer» is Salla's own spelling
        else { const loc = ((await a.call('GET', '/v1/locations/')).results || []).find((l: Any) => l.is_default); if (!loc) q.forEach(r => no(r, 'location')); else await batch(q, 'qty', x => a.call('POST', `/v1/locations/${encodeURIComponent(loc.id)}/stock-update/`, x.map(r => ({ product_id: r.variant || r.product, available_quantity: r.qty, is_infinite: false })))); }
      }
      if (salla) { p.filter(r => r.variant).forEach(r => no(r, 'variant_price')); await batch(p.filter(r => !r.variant), 'price', x => a.call('POST', '/products/prices/bulkPrice', { products: x.map(r => ({ id: Number(r.product), price: r.price })) })); }
      else await batch(p, 'price', x => a.call('PATCH', '/v1/products/bulk-update/', x.map(r => ({ id: r.variant || r.product, price: r.price }))));
    } catch (e) { stop = e; }
    const out = [...done.values()].filter(x => x.sent); if (out.length) await d.rpc('sl_push_done', { p_link: a.k.link, p_rows: out });
    if (stop) throw stop;
    return out.filter(x => x.qty_ok || x.price_ok).length;
  }
  async function hooks(a: Api) {
    const pw = await unseal(a.k.hook!, key(), bind('zid', a.k.merchant));
    for (const event of Z_EV) await a.call('POST', '/v1/managers/webhooks', { event, target_url: `${d.selfUrl}/hook/zid/${a.k.link}`, original_id: a.k.link, username: 'waad', password: pw });
  }
  async function sync(link: string, until: number): Promise<{ orders: number; sent: number; err: string | null }> {
    let orders = 0, sent = 0, late = false;
    try {
      const a = await Api.open(link);
      if (a.k.platform === 'zid' && a.k.err === 'hooks') { try { await hooks(a); } catch { late = true; } }
      orders = await pull(a, until); if (late) await d.rpc('sl_problem', { p_link: link, p_err: 'hooks' });
      sent = await push(a, until); return { orders, sent, err: null };
    } catch (e) { await d.rpc('sl_problem', { p_link: link, p_err: kind(e) }); return { orders, sent, err: kind(e) }; }
  }

  /* ----- webhooks ----- */
  async function body(req: Request): Promise<Uint8Array | null> { if (Number(req.headers.get('content-length') || 0) > MAX_BODY) return null; const b = new Uint8Array(await req.arrayBuffer()); return b.length > MAX_BODY ? null : b; }
  const parse = (b: Uint8Array): Any => { try { const j = JSON.parse(new TextDecoder().decode(b)); return j && typeof j === 'object' ? j : null; } catch { return null; } };
  async function took(p: Platform, merchant: string, b: Uint8Array, event: string, ext: string) {
    const id = await d.rpc('sl_event', { p_platform: p, p_merchant: merchant, p_hash: await sha256(b), p_event: event, p_ext: ext });
    if (id) d.defer(doEvent(id).catch(() => false));   // recorded first, answered at once, handled after; what fails here waits for the job
    return reply({ ok: true });
  }
  async function hookSalla(req: Request) {
    if (!ready('salla')) return reply({ error: 'off' }, 404);
    const b = await body(req); if (!b) return reply({ error: 'size' }, 413);
    if (!(await signedBy(b, req.headers.get('x-salla-signature'), E('SALLA_WEBHOOK_SECRET')))) return reply({ error: 'signature' }, 401);
    const j = parse(b), m = String(j?.merchant ?? ''), ev = String(j?.event ?? ''), x = j?.data || {}; if (!/^\d{1,30}$/.test(m)) return reply({ ignored: true });
    // the signature carries no time: an old message about the app's keys is not believed again
    const at = Date.parse(String(j.created_at || '').replace(/GMT([+-]\d{4}).*/, 'GMT$1')), old = (ms: number) => Number.isFinite(at) && at < d.now() - ms;
    if (ev === 'app.store.authorize') {
      const t = tokens('salla', x); if (old(3600e3) || !t.access) return reply({ ignored: true });
      let name = ''; try { const r = await net(SA() + '/oauth2/user/info', { headers: { Authorization: 'Bearer ' + t.access, Accept: 'application/json' } }), u = r.ok ? await r.json() : null; if (String(u?.data?.merchant?.id) === m) name = String(u.data.merchant.name || ''); } catch { /* the name is optional */ }
      await d.rpc('sl_install_put', { p_platform: 'salla', p_merchant: m, p_name: name, p_sealed: await sealAll('salla', m, t) }); return reply({ ok: true });
    }
    if (ev === 'app.settings.updated') {
      const code = x.settings?.waad_code; if (typeof code !== 'string' || !code.trim() || old(3600e3)) return reply({ ignored: true });
      const r = await d.rpc('sl_install_claim', { p_platform: 'salla', p_merchant: m, p_code: code }); return r === 'no_install' ? reply({ error: 'later' }, 503) : reply({ ok: r === 'linked' });
    }
    if (ev === 'app.uninstalled') { if (!old(DAY)) await d.rpc('sl_uninstalled', { p_platform: 'salla', p_merchant: m }); return reply({ ok: true }); }
    const ext = String(x.order?.id ?? x.id ?? ''); if (!S_EV.test(ev) || !/^\d{1,30}$/.test(ext)) return reply({ ignored: true });
    return took('salla', m, b, ev, ext);
  }
  async function hookZid(req: Request, link: string) {
    if (!ready('zid')) return reply({ error: 'off' }, 404);
    const b = await body(req); if (!b) return reply({ error: 'size' }, 413);
    const k: Keys | null = await d.rpc('sl_keys', { p_link: link });
    if (!k || k.platform !== 'zid' || !k.hook || !(await signedBy(b, req.headers.get('x-signature'), await unseal(k.hook, key(), bind('zid', k.merchant))))) return reply({ error: 'signature' }, 401);
    const j = parse(b), ev = String(req.headers.get('webhook-event') || ''), ext = String(j?.id ?? ''); if (!Z_EV.includes(ev) || !/^\d{1,30}$/.test(ext)) return reply({ ignored: true });
    return took('zid', k.merchant, b, ev, ext);
  }
  async function appZid(req: Request) {
    if (!ready('zid')) return reply({ error: 'off' }, 404);
    if (!sameText(req.headers.get('x-waad-app-secret'), E('ZID_APP_EVENT_SECRET'))) return reply({ error: 'secret' }, 401);
    const b = await body(req), j = b && parse(b), m = String(j?.store_id ?? '');
    if (j?.event_name === 'app.market.application.uninstall' && /^\d{1,30}$/.test(m)) await d.rpc('sl_uninstalled', { p_platform: 'zid', p_merchant: m });
    return reply({ ok: true });
  }

  /* ----- linking through the platform's sign-in ----- */
  const back = (q: string) => new Response(null, { status: 302, headers: { Location: `${d.appUrl}#/storelinks?${q}`, 'Cache-Control': 'no-store', 'Referrer-Policy': 'no-referrer' } });
  const pkce = (state: string) => hmacHex(new TextEncoder().encode('pkce:' + state), key());
  async function start(auth: string, company: string, p: Platform) {
    if (p === 'salla' && mode() === 'easy') { const s = await d.userRpc(auth, 'store_link_start', { p_company: company, p_platform: p, p_kind: 'code' });
      return reply({ mode: 'code', code: s.raw.match(/.{4}/g).join('-'), minutes: 30, install: `https://s.salla.sa/apps/install/${E('SALLA_APP_ID')}` }); }
    const s = await d.userRpc(auth, 'store_link_start', { p_company: company, p_platform: p, p_kind: 'oauth' }), q: Record<string, string> = { client_id: E(p === 'salla' ? 'SALLA_CLIENT_ID' : 'ZID_CLIENT_ID'), redirect_uri: callbackUrl(p), response_type: 'code', state: s.raw };
    if (p === 'salla') q.scope = 'offline_access';
    else { q.code_challenge = btoa(String.fromCharCode(...new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(await pkce(s.raw)))))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, ''); q.code_challenge_method = 'S256'; }
    return reply({ mode: 'oauth', url: `${p === 'salla' ? SA() + '/oauth2/auth' : ZA() + '/oauth/authorize'}?${new URLSearchParams(q)}` });
  }
  async function callback(p: Platform, u: URL) {
    if (!ready(p)) return back('err=off');
    const state = u.searchParams.get('state') || '', code = u.searchParams.get('code') || '';
    if (!/^[0-9a-f]{64}$/.test(state) || code.length < 4 || code.length > 4000) return back('err=state');
    const st = await d.rpc('sl_state_take', { p_platform: p, p_state: state }); if (!st) return back('err=state');
    try {
      const r = await tokenCall(p, { grant_type: 'authorization_code', code, redirect_uri: callbackUrl(p), ...(p === 'zid' ? { code_verifier: await pkce(state) } : {}) }), j = await r.json().catch(() => ({})), t = tokens(p, j);
      if (!r.ok || !t.access || (p === 'zid' && !t.bearer)) return back('err=exchange');
      const i = p === 'salla' ? await net(SA() + '/oauth2/user/info', { headers: { Authorization: 'Bearer ' + t.access, Accept: 'application/json' } })
        : await net(ZP() + '/v1/managers/account/store', { headers: { Authorization: 'Bearer ' + t.bearer, 'X-Manager-Token': t.access, Role: 'Manager', Accept: 'application/json', 'Accept-Language': 'ar' } });
      const w = i.ok ? await i.json().catch(() => null) : null, m = String((p === 'salla' ? w?.data?.merchant?.id : w?.store?.id) ?? ''), name = String((p === 'salla' ? w?.data?.merchant?.name : w?.store?.title) || '');
      if (!/^\d{1,30}$/.test(m)) return back('err=store');
      const hook = p === 'zid' ? crypto.randomUUID().replace(/-/g, '') + crypto.randomUUID().replace(/-/g, '') : null;
      return back('claim=' + await d.rpc('sl_pending_put', { p_start: st, p_merchant: m, p_name: name, p_sealed: await sealAll(p, m, { ...t, hook }) }));
    } catch { return back('err=exchange'); }
  }

  async function sweep(k: unknown) {
    if (typeof k !== 'string' || !(await d.rpc('file_sweep_ok', { p_key: k }))) return reply({ error: 'forbidden' }, 403);
    if (!ready('salla') && !ready('zid')) return reply({ off: true });
    const until = d.now() + 45000, due = await d.rpc('sl_due', { p_limit: 10 }), out = { events: 0, links: 0, orders: 0, sent: 0, failed: 0 };
    for (const e of due.events) { if (d.now() > until) break; if (await doEvent(e)) out.events++; else out.failed++; }
    for (const l of due.links) { if (d.now() > until) break; const r = await sync(l, Math.min(until, d.now() + 20000)); out.links++; out.orders += r.orders; out.sent += r.sent; if (r.err) out.failed++; }
    return reply(out);
  }

  async function handle(req: Request): Promise<Response> {
    if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
    const u = new URL(req.url), at = u.pathname.split('/stores')[1] || '', [, a, b] = at.split('/');
    if (req.method === 'GET') { if (a === 'start' && (b === 'salla' || b === 'zid')) return back('start=' + b); if (a === 'callback' && (b === 'salla' || b === 'zid')) return callback(b, u); return reply({ error: 'not found' }, 404); }
    if (req.method !== 'POST') return reply({ error: 'method' }, 405);
    if (a === 'hook' && b === 'salla') return hookSalla(req);
    if (a === 'hook' && b === 'zid') { const l = at.split('/')[3] || ''; return UUID.test(l) ? hookZid(req, l) : reply({ error: 'signature' }, 401); }
    if (a === 'app' && b === 'zid') return appZid(req);
    if (a) return reply({ error: 'not found' }, 404);
    const raw = await body(req), p = raw && parse(raw); if (!p) return reply({ error: 'bad request' }, 400);
    if (p.op === 'sweep') return sweep(p.key);
    const auth = req.headers.get('Authorization') || ''; if (!/^Bearer .{20,}/.test(auth)) return reply({ error: 'sign in' }, 401);
    if (p.op === 'cfg') return reply({ salla: ready('salla'), zid: ready('zid') });
    try {
      if (p.op === 'start') { if (!UUID.test(String(p.company)) || (p.platform !== 'salla' && p.platform !== 'zid')) return reply({ error: 'bad request' }, 400); return ready(p.platform) ? await start(auth, p.company, p.platform) : reply({ error: OFF }, 409); }
      if (p.op === 'confirm') { if (!UUID.test(String(p.company)) || !/^[0-9a-f]{64}$/.test(String(p.claim))) return reply({ error: 'bad request' }, 400);
        const link = await d.userRpc(auth, 'store_link_confirm', { p_company: p.company, p_claim: p.claim });
        d.defer((async () => { try { const x = await Api.open(link); if (x.k.platform === 'zid') await hooks(x); } catch (e) { await d.rpc('sl_problem', { p_link: link, p_err: kind(e) === 'auth' ? 'auth' : 'hooks' }); } })().catch(() => {}));
        return reply({ ok: true, link }); }
      if (!UUID.test(String(p.link))) return reply({ error: 'bad request' }, 400);
      if (p.op === 'off') {   // the keys are taken first for one last call (Zid's webhooks), the database decides who may, then they are gone
        const k: Keys | null = await d.rpc('sl_keys', { p_link: p.link }); await d.userRpc(auth, 'store_link_off', { p_link: p.link });
        if (k && k.platform === 'zid' && ready('zid') && k.status !== 'reconnect') { try { await new Api(k).raw('DELETE', '/v1/managers/webhooks?original_id=' + k.link); } catch { /* the store ends it when the app is removed */ } }
        return reply({ ok: true }); }
      if (p.op === 'sync' || p.op === 'items') {
        await d.userRpc(auth, 'store_sync_ask', { p_link: p.link, p_items: p.op === 'items' }); const until = d.now() + 40000;
        if (p.op === 'sync') return reply(await sync(p.link, until));
        try { return reply(await products(await Api.open(p.link), until)); } catch (e) { await d.rpc('sl_problem', { p_link: p.link, p_err: kind(e) }); return reply({ n: 0, err: kind(e) }); } }
      return reply({ error: 'bad request' }, 400);
    } catch (e) { if (e instanceof UserError) return reply({ error: e.message }, e.status); throw e; }
  }
  return { handle, doEvent, sync, ready };
}
