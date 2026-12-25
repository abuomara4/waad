// «stores» (0361): the plain parts of the link with Salla and Zid: proof of a webhook, sealing of the keys, and each platform's order turned
// into Waad's own shape with its figures checked to the halala. No network and no database here (tested in stores_test.ts).
// The platforms' pages behind every field: docs/STORE_LINKS.md.

export type Platform = 'salla' | 'zid';
export type Line = { key: string; sku: string | null; barcode: string | null; name: string; qty: number; net: number; rate: number; kind: 'item' | 'ship' | 'cod' };
export type NOrder = {
  ext_id: string; ext_no: string; state: 'open' | 'cancelled' | 'refunded' | 'partial'; raw: string; pay: 'paid' | 'unpaid' | 'cod' | 'check'; pay_method: string; currency: string;
  created: string | null; updated: string | null; customer: { name: string; phone: string; email: string; city: string; address: string; vat_no: string };
  lines: Line[]; vat: number; total: number; discount: number; coupons: string; refunded: number; problems: string[];
};
// deno-lint-ignore no-explicit-any
type Any = any;

/* ---------- proof ---------- */
const enc = new TextEncoder();
const hex = (b: ArrayBuffer | Uint8Array) => [...new Uint8Array(b as ArrayBuffer)].map(x => x.toString(16).padStart(2, '0')).join('');
export const sha256 = async (s: string | Uint8Array) => hex(await crypto.subtle.digest('SHA-256', (typeof s === 'string' ? enc.encode(s) : s) as BufferSource));
export async function hmacHex(body: Uint8Array, secret: string) {
  const k = await crypto.subtle.importKey('raw', enc.encode(secret), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  return hex(await crypto.subtle.sign('HMAC', k, body as BufferSource));
}
// compared in constant time; an empty secret never matches
export function sameText(a: string | null, b: string): boolean {
  if (!a || !b || a.length !== b.length) return false;
  let d = 0; for (let i = 0; i < b.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return d === 0;
}
export const signedBy = async (body: Uint8Array, given: string | null, secret: string) => !!secret && /^[0-9a-f]{64}$/i.test(given || '') && sameText((given || '').toLowerCase(), await hmacHex(body, secret));

/* ---------- keys at rest: AES-GCM, bound to the store they belong to ---------- */
const b64 = (u: Uint8Array) => btoa(String.fromCharCode(...u));
const unb64 = (s: string) => Uint8Array.from(atob(s), c => c.charCodeAt(0));
async function aes(secret: string) { return crypto.subtle.importKey('raw', await crypto.subtle.digest('SHA-256', enc.encode('waad-store-links:' + secret)), 'AES-GCM', false, ['encrypt', 'decrypt']); }
export async function seal(text: string, secret: string, bind: string) {
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const c = await crypto.subtle.encrypt({ name: 'AES-GCM', iv, additionalData: enc.encode(bind) }, await aes(secret), enc.encode(text));
  return `v1.${b64(iv)}.${b64(new Uint8Array(c))}`;
}
export async function unseal(s: string, secret: string, bind: string) {
  const [v, iv, c] = s.split('.'); if (v !== 'v1') throw new Error('sealed');
  return new TextDecoder().decode(await crypto.subtle.decrypt({ name: 'AES-GCM', iv: unb64(iv), additionalData: enc.encode(bind) }, await aes(secret), unb64(c)));
}

/* ---------- figures ---------- */
export const num = (x: unknown): number => {
  if (x && typeof x === 'object' && 'amount' in (x as Any)) return num((x as Any).amount);
  if (typeof x === 'number') return x;
  const s = String(x ?? '').trim().replace(/,/g, ''); return /^-?\d+(\.\d+)?$/.test(s) ? Number(s) : NaN;
};
const halala = (x: number) => Math.sign(x) * Math.round(Math.abs(x) * 100 + 1e-6);
const near = (a: number, b: number) => Math.abs(a - b) < 0.00501;
// shares of a whole number of halalas in proportion to the weights; they add up to it exactly
export function share(total: number, w: number[]): number[] {
  const sum = w.reduce((a, b) => a + b, 0); let cum = 0, done = 0;
  if (sum <= 0) return w.map((_, i) => i === 0 ? total : 0);
  return w.map((x, i) => { cum += x; const upto = i === w.length - 1 ? total : Math.round(total * cum / sum); const r = upto - done; done = upto; return r; });
}
type Raw = { goods: { key: string; sku: string | null; barcode: string | null; name: string; qty: number; net: number; rate: number }[]; ship: number; cod: number; disc: number; vat: number; total: number };
// goods before VAT and discount + delivery + fee − discount + VAT must be the store's own total; the VAT must follow from 15% of what is taxed
export function settle(r: Raw): { lines: Line[]; vat: number; total: number; discount: number; problems: string[] } {
  const bad = new Set<string>(), total = halala(r.total), vat = halala(r.vat);
  const fail = (p: string) => { bad.add(p); return { lines: r.goods.map(g => ({ ...g, net: Math.max(halala(g.net), 0) / 100, kind: 'item' as const })), vat: vat / 100, total: total / 100, discount: halala(r.disc) / 100, problems: [...bad] }; };
  if (![r.ship, r.cod, r.disc, r.vat, r.total, ...r.goods.map(g => g.net)].every(Number.isFinite)) return { ...fail('fields'), vat: 0, total: Number.isFinite(total) ? total / 100 : 0, discount: 0 };
  if (r.goods.some(g => !Number.isInteger(g.qty) || g.qty <= 0)) return fail('qty');
  if (r.goods.some(g => g.rate !== 0 && g.rate !== 15)) return fail('tax');
  const goods = r.goods.reduce((a, g) => a + g.net, 0);
  if (!r.goods.length || r.ship < 0 || r.cod < 0 || r.vat < 0 || r.disc < -0.005 || r.disc > goods + 0.005) return fail('lines');
  if (!near(goods - r.disc + r.ship + r.cod + r.vat, r.total)) return fail('total');
  // every part rounded together, so nothing is lost: net halalas of goods, delivery, fee add up to total − VAT
  const nets = share(total - vat, [goods - r.disc, r.ship, r.cod]), gl = share(nets[0], r.goods.map(g => g.net));
  const lines: Line[] = r.goods.map((g, i) => ({ ...g, net: gl[i] / 100, kind: 'item' }));
  // whether delivery and the fee are taxed is not said: the VAT itself shows it
  const base = lines.reduce((a, l) => a + (l.rate === 15 ? Math.round(l.net * 100) : 0), 0);
  let best: { s: number; c: number; d: number } | null = null;
  for (const s of nets[1] > 0 ? [15, 0] : [0]) for (const c of nets[2] > 0 ? [15, 0] : [0]) {
    const d = Math.abs(Math.round((base + (s ? nets[1] : 0) + (c ? nets[2] : 0)) * 0.15 + 1e-9) - vat); if (d <= 1 && (!best || d < best.d)) best = { s, c, d }; }
  if (!best) return fail('tax');
  if (nets[1] > 0) lines.push({ key: 'fee:ship', sku: null, barcode: null, name: 'توصيل', qty: 1, net: nets[1] / 100, rate: best.s, kind: 'ship' });
  if (nets[2] > 0) lines.push({ key: 'fee:cod', sku: null, barcode: null, name: 'رسوم الدفع عند الاستلام', qty: 1, net: nets[2] / 100, rate: best.c, kind: 'cod' });
  return { lines, vat: vat / 100, total: total / 100, discount: halala(r.disc) / 100, problems: [] };
}
export const lineKey = (sku: unknown, id: unknown, name: unknown) => { const s = String(sku ?? '').trim(); return (s ? 'sku:' + s : id != null && String(id) !== '' ? 'id:' + id : 'name:' + String(name ?? '').trim()).slice(0, 140); };
const str = (x: unknown, n = 200) => String(x ?? '').trim().slice(0, n);
const label = (x: Any): string => x && typeof x === 'object' ? str(x.ar || x.en || x.name || '') : str(x);
// a time without a zone: Zid's are UTC, Salla's come with their zone name (Asia/Riyadh)
export function iso(x: Any, zone: 'utc' | 'riyadh'): string | null {
  let s = str(x && typeof x === 'object' ? x.date : x), z = zone; if (x && typeof x === 'object' && x.timezone) z = /utc|^\+00/i.test(x.timezone) ? 'utc' : 'riyadh';
  const m = s.match(/^(\d{4}-\d\d-\d\d)[ T](\d\d:\d\d(:\d\d)?)(\.\d+)?$/); if (m) s = `${m[1]}T${m[2]}${m[3] ? '' : ':00'}${z === 'utc' ? 'Z' : '+03:00'}`;
  const d = new Date(s); return isNaN(+d) ? null : d.toISOString();
}

/* ---------- Salla: GET /orders/{id} + GET /orders/items?order_id= ---------- */
export function sallaOrder(o: Any, items: Any[]): NOrder {
  const a = o.amounts || {}, slug = str(o.status?.slug || o.status?.customized?.slug).toLowerCase(), pm = str(o.payment_method).toLowerCase(), c = o.customer || {}, problems: string[] = [];
  const state = /^cancell?ed$/.test(slug) ? 'cancelled' : slug === 'restored' ? 'refunded' : slug === 'restoring' ? 'partial' : 'open';
  const pay = slug === 'payment_pending' || o.is_pending_payment === true ? 'unpaid' : /^(cod|cash_on_delivery)$/.test(pm) ? 'cod' : /bank/.test(pm) || !pm ? 'check' : 'paid';
  const sub = num(a.sub_total), rows = (items || []).map(i => ({ sku: str(i.sku, 120) || null, name: label(i.name), qty: num(i.quantity), p: num(i.amounts?.price_without_tax), rate: num(i.amounts?.tax?.percent ?? 0), id: i.product_id ?? i.product?.id }));
  // the docs do not say whether an item's amount is for one piece or for the line: the reading that gives the order's own sub_total counts
  const perUnit = near(rows.reduce((s, r) => s + r.p * r.qty, 0), sub), perLine = near(rows.reduce((s, r) => s + r.p, 0), sub);
  const goods = rows.map(r => ({ key: lineKey(r.sku, r.id, r.name), sku: r.sku, barcode: null, name: r.name, qty: r.qty, net: perUnit ? r.p * r.qty : r.p, rate: r.rate }));
  if (!perUnit && !perLine) problems.push('lines');
  const disc = (a.discounts || []).reduce((s: number, d: Any) => s + Math.abs(num(d.discount)), 0);
  const f = settle({ goods, ship: num(a.shipping_cost ?? 0), cod: num(a.cash_on_delivery ?? 0), disc, vat: num(a.tax?.amount ?? 0), total: num(a.total ?? o.total) });
  const cur = str(a.total?.currency || o.currency || 'SAR').toUpperCase(); if (cur !== 'SAR') problems.push('currency');
  const code = str(c.mobile_code).replace(/\D/g, ''), mob = str(c.mobile).replace(/[^\d+]/g, ''), adr = o.shipping?.address || {};
  return { ext_id: str(o.id, 60), ext_no: str(o.reference_id || o.id, 60), state, raw: slug, pay, pay_method: pm.slice(0, 40), currency: cur, created: iso(o.date, 'riyadh'), updated: iso(o.updated_at, 'riyadh'),
    customer: { name: str(c.full_name || [c.first_name, c.last_name].filter(Boolean).join(' '), 80), phone: !mob ? '' : mob.startsWith('+') || mob.startsWith('966') || !code ? mob : '+' + code + mob.replace(/^0/, ''), email: str(c.email, 120), city: str(label(c.city) || label(adr.city), 60),
      address: str(adr.shipping_address || [adr.block, adr.street_number, adr.city].map(label).filter(Boolean).join(' '), 300), vat_no: '' },
    ...f, problems: [...new Set([...problems, ...f.problems])], coupons: (a.discounts || []).map((d: Any) => str(d.code, 40)).filter(Boolean).join('، '), refunded: 0 };
}

/* ---------- Zid: the order as View order / List orders (payload_type=default) give it ---------- */
const Z_SKIP = /^(sub_totals?_after_.*|taxable_amount)$/, Z_DISC = new Set(['coupon', 'products_discount', 'loyalty_redemption', 'qitaf_redemption', 'mokafaa_redemption', 'wallet_redemption']);
export function zidOrder(o: Any): NOrder {
  const problems: string[] = []; let sub = 0, vat = 0, ship = 0, cod = 0, disc = 0, total = NaN;
  for (const i of o.payment?.invoice || []) { const v = num(i.value), k = str(i.code);
    if (k === 'sub_totals_before_vat') sub = v; else if (k === 'vat') vat = v; else if (k === 'total') total = v; else if (k === 'shipping') ship += v; else if (k === 'zid_cod') cod += v;
    else if (k === 'free_shipping_coupon' || k === 'shipping_discount') ship -= Math.abs(v); else if (k === 'coupon_cod_discount') cod -= Math.abs(v);
    else if (Z_DISC.has(k)) disc += Math.abs(v); else if (!Z_SKIP.test(k) && v !== 0) problems.push('total'); }   // a line Waad does not know goes to review
  if (!near(total, num(o.order_total))) problems.push('total');
  const goods = (o.products || []).map((p: Any) => { const q = num(p.quantity), t = num(p.tax_percentage ?? 0), rate = p.is_taxable === false || p.is_taxable === 0 ? 0 : Math.round((t < 1 ? t * 100 : t) * 100) / 100, sku = str(p.sku, 120) || null;
    return { key: lineKey(sku, p.id, label(p.name)), sku, barcode: str(p.barcode, 60) || null, name: label(p.name), qty: q, net: num(p.net_price_with_additions ?? p.net_sale_price ?? p.net_price) * q, rate }; });
  const g = goods.reduce((s: number, x: Any) => s + x.net, 0);
  if (Math.abs(g - sub) > 0.01 * Math.max(goods.length, 1)) problems.push('lines');
  else if (goods.length && Math.abs(g - sub) > 1e-9) goods[0].net += sub - g;   // the lines' own rounding
  const f = settle({ goods, ship: Math.abs(ship) < 1e-6 ? 0 : ship, cod: Math.abs(cod) < 1e-6 ? 0 : cod, disc, vat, total });
  const cur = str(o.currency_code || 'SAR').toUpperCase(); if (cur !== 'SAR') problems.push('currency');
  const st = str(o.order_status?.code).toLowerCase(), m = o.payment?.method || {}, mc = str(m.code).toLowerCase(), ps = str(o.payment_status).toLowerCase(), c = o.customer || {}, ad = o.shipping?.address || {};
  const refunded = (o.refunds || []).reduce((s: number, r: Any) => s + (num(r.amount) || 0), 0);
  const state = st === 'cancelled' ? 'cancelled' : st === 'reversed' || ps === 'refunded' ? 'refunded' : st === 'partially_reversed' || st === 'reverse_in_progress' || refunded > 0 ? 'partial' : 'open';
  const pay = /cod|cash/.test(mc) && !/^pos/.test(mc) ? (ps === 'paid' ? 'paid' : 'cod') : ps === 'paid' ? 'paid' : /bank/.test(mc) ? 'check' : 'unpaid';
  return { ext_id: str(o.id, 60), ext_no: str(o.code || o.id, 60), state, raw: st, pay, pay_method: mc.slice(0, 40), currency: cur, created: iso(o.created_at, 'utc'), updated: iso(o.updated_at, 'utc'),
    customer: { name: str(c.name, 80), phone: str(c.mobile, 20).replace(/[^\d+]/g, ''), email: str(c.email, 120), city: label(ad.city).slice(0, 60), address: str(ad.formatted_address || [label(ad.district), label(ad.street)].filter(Boolean).join(' '), 300), vat_no: str(c.tax_number, 20) },
    ...f, problems: [...new Set([...problems, ...f.problems])], coupons: (o.coupons || []).map((x: Any) => str(x.code, 40)).filter(Boolean).join('، '), refunded: Math.round(refunded * 100) / 100 };
}

/* ---------- products ---------- */
export type PRow = { key: string; sku: string | null; barcode: string | null; name: string; product: string; variant: string | null };
export function sallaProducts(list: Any[]): PRow[] {
  return (list || []).flatMap(p => { const v = Array.isArray(p.skus) ? p.skus : [], base = { name: label(p.name), product: String(p.id) };
    const opts = v.filter((s: Any) => (s.related_option_values || s.related_options || []).length || v.length > 1);
    if (opts.length) return opts.map((s: Any) => ({ ...base, key: lineKey(s.sku, s.id, ''), sku: str(s.sku, 120) || null, barcode: str(s.barcode, 60) || null, variant: String(s.id) }));
    return [{ ...base, key: lineKey(p.sku, p.id, ''), sku: str(p.sku, 120) || null, barcode: str(p.gtin || v[0]?.barcode, 60) || null, variant: null }]; });
}
export function zidProducts(list: Any[]): PRow[] {
  return (list || []).flatMap(p => { const one = (x: Any, n: string, variant: string | null) => ({ key: lineKey(x.sku, x.id, ''), sku: str(x.sku, 120) || null, barcode: str(x.barcode, 60) || null, name: n, product: String(x.id), variant });
    return p.has_options && Array.isArray(p.variants) && p.variants.length ? p.variants.map((v: Any) => one(v, label(p.name) + (label(v.name) && label(v.name) !== label(p.name) ? ' ' + label(v.name) : ''), String(v.id))) : [one(p, label(p.name), null)]; });
}
// Salla's «expires» is written as a time in one place and as seconds in another: both are understood
export const sallaExpiry = (e: unknown, now: number) => { const n = Number(e); return new Date(!Number.isFinite(n) || n <= 0 ? now + 13 * 864e5 : n > 1e9 ? n * 1000 : now + n * 1000).toISOString(); };
export const riyadhText = (d: Date) => new Date(+d + 3 * 3600e3).toISOString().slice(0, 19).replace('T', ' ');
