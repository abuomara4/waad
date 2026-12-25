// Invented Salla and Zid servers for the tests of «stores» (0361). As the docs describe them (docs/STORE_LINKS.md), nothing more:
//   refresh tokens count once (Salla: a second use closes everything), access tokens expire, 429 with Retry-After, partial outages.
// Used inside the process by stores_core_test.ts, and as a server for the browser tests: deno run --allow-net stores_mock.ts <port>.
// Only for tests: the function reaches it only when it runs on 127.0.0.1 itself.
// deno-lint-ignore-file no-explicit-any
export function platforms() {
  const S: any = { log: [] as string[], salla: { orders: {}, products: [], tokens: {}, refresh: {}, used: {}, closed: false }, zid: { orders: {}, products: [], tokens: {}, refresh: {}, hooks: [], loc: 'loc-1' }, stock: {}, price: {}, fail: [] as { match: string; status: number; times: number; retry?: string }[], n: 0, slow: 0, codes: {} as any, refuse: [] as string[] };
  const J = (b: unknown, status = 200, h: Record<string, string> = {}) => new Response(JSON.stringify(b), { status, headers: { 'Content-Type': 'application/json', ...h } });
  const issue = (p: 'salla' | 'zid', m: string) => { const i = ++S.n, a = `${p}-at-${m}-${i}`, r = `${p}-rt-${m}-${i}`, z = `zid-jwt-${m}-${i}`; S[p].tokens = Object.fromEntries(Object.entries(S[p].tokens).filter(([, v]) => v !== m)); S[p].tokens[a] = m; S[p].refresh[r] = m; if (p === 'zid') S.zid.jwt = { ...(S.zid.jwt || {}), [m]: z };
    return p === 'salla' ? { access_token: a, refresh_token: r, expires_in: 1209600, token_type: 'Bearer', scope: 'orders.read offline_access' } : { authorization: z, access_token: a, refresh_token: r, expires_in: 94608000, token_type: 'Bearer' }; };
  async function handle(req: Request): Promise<Response> {
    const u = new URL(req.url), at = u.pathname, body = req.method === 'GET' ? '' : await req.text(); S.log.push(`${req.method} ${at}${u.search}`);
    if (at === '/_set') { Object.assign(S, JSON.parse(body)); return J({ ok: true }); }
    if (at === '/_put') { const b = JSON.parse(body); S[b.p][b.k] = b.v; return J({ ok: true }); }
    if (at === '/_state') return J(S);
    if (at === '/_issue') { const b = JSON.parse(body); return J(issue(b.p, b.m)); }
    const f = S.fail.find((x: any) => x.times > 0 && (req.method + ' ' + at).includes(x.match)); if (f) { f.times--; return J({ error: 'mock' }, f.status, f.retry ? { 'Retry-After': f.retry } : {}); }
    if (S.slow) await new Promise(r => setTimeout(r, S.slow));
    if (at === '/salla/oauth2/token' || at === '/zid/oauth/token') {
      const p = at.startsWith('/salla') ? 'salla' : 'zid', q = new URLSearchParams(body); if (q.get('client_secret') !== p + '-secret') return J({ error: 'invalid_client' }, 401);
      if (q.get('grant_type') === 'authorization_code') { const c = S.codes[q.get('code')!]; if (!c || !q.get('redirect_uri')) return J({ error: 'invalid_grant' }, 400); delete S.codes[q.get('code')!]; if (p === 'zid' && !/^[0-9a-f]{64}$/.test(q.get('code_verifier') || '')) return J({ error: 'pkce' }, 400); return J(issue(p, c)); }
      const r = q.get('refresh_token')!, m = S[p].refresh[r]; if (!m) { if (S[p].used?.[r]) { S[p].closed = true; S[p].tokens = {}; S[p].refresh = {}; } return J({ error: 'invalid_grant' }, 400); }
      delete S[p].refresh[r]; (S[p].used ||= {})[r] = 1; return J(issue(p, m)); }
    if (at.startsWith('/salla/')) {
      const m = S.salla.tokens[(req.headers.get('authorization') || '').replace('Bearer ', '')]; if (!m) return J({ status: 401, success: false, error: { code: 'Unauthorized' } }, 401);
      const x = at.replace('/salla', '').replace('/admin/v2', '');
      if (x === '/oauth2/user/info') return J({ status: 200, success: true, data: { id: 1, merchant: { id: Number(m), name: 'متجر ' + m } } });
      const all = Object.values(S.salla.orders).filter((o: any) => String(o.merchant) === m) as any[];
      if (x === '/orders/items') { const o = all.find(o => String(o.id) === u.searchParams.get('order_id')); return o ? J({ status: 200, success: true, data: o.items }) : J({}, 404); }
      if (x === '/orders') {   // newest change first; pages only in sequence: jumping ahead gives an empty page (its documentation)
        const pg = Number(u.searchParams.get('page') || 1), per = Number(u.searchParams.get('per_page') || 15), when = (o: any) => String(o.updated_at?.date || ''); all.sort((a, b) => when(b).localeCompare(when(a)) || b.id - a.id);
        const okp = pg === 1 || S.salla.page === pg - 1; if (okp) S.salla.page = pg;
        return J({ status: 200, success: true, data: (okp ? all.slice((pg - 1) * per, pg * per) : []).map(o => ({ id: o.id, reference_id: o.reference_id, total: o.amounts.total, date: o.date, status: o.status })), pagination: { totalPages: Math.ceil(all.length / per) || 1, currentPage: pg } }); }
      if (x.startsWith('/orders/')) { const o = all.find(o => String(o.id) === x.slice(8)); if (!o) return J({}, 404); const { items: _i, merchant: _m, ...r } = o; return J({ status: 200, success: true, data: r }); }
      if (x === '/products') return J({ status: 200, success: true, data: S.salla.products, pagination: { totalPages: 1 } });
      const b = JSON.parse(body || '{}');
      if (x === '/products/quantities/bulk') { if (b.products.some((p: any) => S.refuse.includes(String(p.identifer)))) return J({ status: 422, success: false, error: { code: 'error' } }, 422); b.products.forEach((p: any) => S.stock[p.identifer] = p.quantity); return J({ status: 201, success: true, data: { code: 201 } }, 201); }
      if (x === '/products/prices/bulkPrice') { b.products.forEach((p: any) => S.price[p.id] = p.price); return J({ status: 201, success: true, data: { code: 201 } }, 201); }
    }
    if (at.startsWith('/zid/')) {
      const m = S.zid.tokens[req.headers.get('x-manager-token') || '']; if (!m || req.headers.get('authorization') !== 'Bearer ' + S.zid.jwt[m]) return J({ status: 'error' }, 401);
      const x = at.slice(4), all = Object.values(S.zid.orders).filter((o: any) => String(o.merchant) === m) as any[];
      if (x === '/v1/managers/account/store') return J({ status: 'object', store: { id: Number(m), title: 'زد ' + m } });
      if (req.headers.get('store-id') !== m) return J({ detail: 'store' }, 403);
      if (x === '/v1/managers/webhooks') { if (req.method === 'DELETE') { S.zid.hooks = S.zid.hooks.filter((h: any) => h.original_id !== u.searchParams.get('original_id')); return J({ status: 'success' }); } S.zid.hooks.push(JSON.parse(body)); return J({ status: 'object', data: {} }); }
      if (x === '/v1/managers/store/orders') { const per = Number(u.searchParams.get('per_page') || 50), from = Number(u.searchParams.get('cursor') || 0), since = u.searchParams.get('date_from') || '', riy = (t: string) => new Date(Date.parse(t.replace(' ', 'T') + 'Z') + 3 * 3600e3).toISOString().slice(0, 19).replace('T', ' ');
        const l = all.filter(o => riy(o.updated_at) >= since); return J({ status: 'object', orders: l.slice(from, from + per), next_cursor: from + per < l.length ? String(from + per) : null }); }
      const v = x.match(/^\/v1\/managers\/store\/orders\/(\d+)\/view$/); if (v) { const o = all.find(o => String(o.id) === v[1]); return o ? J({ status: 'object', order: o }) : J({ status: 'error' }, 404); }
      if (x === '/v1/products/') return J({ results: S.zid.products, next: null });
      if (x === '/v1/locations/') return J({ results: [{ id: S.zid.loc, is_default: true }] });
      if (x === `/v1/locations/${S.zid.loc}/stock-update/`) { JSON.parse(body).forEach((p: any) => S.stock[p.product_id] = p.available_quantity); return new Response(null, { status: 204 }); }
      if (x === '/v1/products/bulk-update/') { const l = JSON.parse(body), bad = l.filter((p: any) => S.refuse.includes(p.id)); l.forEach((p: any) => bad.includes(p) || (S.price[p.id] = p.price)); return bad.length ? J({ response: 'Partially Updated with errors', validation_errors: bad.map((p: any) => ({ error: 'x', product_id: p.id })) }, 400) : J('Successfully Updated'); }
    }
    return J({ error: 'not found' }, 404);
  }
  return { S, handle, issue };
}
// invented orders: VAT 15% on everything
const at = (d: string) => ({ date: d + '.000000', timezone_type: 3, timezone: 'Asia/Riyadh' }), sar = (amount: number) => ({ amount, currency: 'SAR' });
export function sallaSample(o: any = {}): any {
  const ds = o.date || '2026-12-26 12:00:00';
  return { merchant: 5001, id: 9001, reference_id: 7001, date: at(ds), updated_at: at(o.updated || ds), status: { slug: 'under_review', name: 'بانتظار المراجعة' }, payment_method: 'mada',
    amounts: { sub_total: sar(300), shipping_cost: sar(20), cash_on_delivery: sar(0), tax: { percent: '15.00', amount: sar(43.5) }, discounts: [{ title: 'خصم', code: 'EID', discount: '30.00', currency: 'SAR' }], total: sar(333.5) },
    customer: { full_name: 'عميل تجريبي', mobile: 501112233, mobile_code: '+966', email: 'a@example.test', city: 'الرياض' },
    items: [{ id: 1, name: 'صنف أول', sku: 'SL-1', quantity: 2, amounts: { price_without_tax: sar(100), tax: { percent: '15.00' } } }, { id: 2, name: 'صنف ثان', sku: 'SL-2', quantity: 1, amounts: { price_without_tax: sar(100), tax: { percent: '15.00' } } }], ...o.set };
}
export function zidSample(o: any = {}): any {
  return { merchant: 6001, id: 8001, code: 'ZD8001', order_status: { code: 'new', name: 'جديد' }, payment_status: 'pending', order_total: '82.78965', currency_code: 'SAR', created_at: '2026-12-26 09:00:00', updated_at: '2026-12-26 09:00:00',
    payment: { method: { code: 'zid_cod', name: 'الدفع عند الاستلام' }, invoice: [['sub_totals_before_vat', '79.99'], ['coupon', '-7.999'], ['sub_totals_after_coupon_discount', '71.991'], ['taxable_amount', '71.991'], ['vat', '10.79865'], ['sub_totals_after_vat', '82.78965'], ['shipping', '15.00'], ['free_shipping_coupon', '-15.00'], ['zid_cod', '5.00'], ['coupon_cod_discount', '-5.00'], ['total', '82.78965']].map(([code, value]) => ({ code, value })) },
    products: [{ id: '3f2b8c1e-5a4d-4e8f-9b7a-1c2d3e4f5a6b', name: 'صنف زد', sku: 'ZD-1', barcode: null, quantity: '1', net_price_with_additions: 79.99, tax_percentage: 0.15, is_taxable: true }], coupons: [{ code: 'NEW10' }],
    customer: { name: 'مشتر تجريبي', mobile: '966502223344', email: 'b@example.test' }, shipping: { address: { city: { id: 1, name: 'جدة' }, district: 'حي', street: 'شارع' } }, refunds: [], ...o.set };
}
if (import.meta.main) { const p = platforms(); Deno.serve({ port: Number(Deno.args[0] || 54390), hostname: '127.0.0.1', onListen: () => {} }, r => p.handle(r)); }
