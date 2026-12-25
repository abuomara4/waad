import { assertEquals, assertRejects } from 'jsr:@std/assert@1';
import { hmacHex, iso, sallaExpiry, sallaOrder, sallaProducts, sameText, seal, settle, share, signedBy, unseal, zidOrder, zidProducts } from './stores.ts';
import { sallaSample, zidSample } from './stores_mock.ts';
const B = (s: string) => new TextEncoder().encode(s), sum = (o: { lines: { net: number }[]; vat: number }) => Math.round((o.lines.reduce((a, l) => a + l.net, 0) + o.vat) * 100) / 100;
const S = (set = {}) => { const o = sallaSample({ set }); return sallaOrder(o, o.items); };

Deno.test('signature: the exact body and secret only', async () => {
  assertEquals(await hmacHex(B('what do ya want for nothing?'), 'Jefe'), '5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843');   // RFC 4231, case 2
  const h = await hmacHex(B('{"a":1}'), 's');
  assertEquals([await signedBy(B('{"a":1}'), h, 's'), await signedBy(B('{"a":1}'), h.toUpperCase(), 's'), await signedBy(B('{"a": 1}'), h, 's'), await signedBy(B('{"a":1}'), h, 'x'), await signedBy(B('{"a":1}'), null, 's'), await signedBy(B('{"a":1}'), h, '')], [true, true, false, false, false, false]);
  assertEquals([sameText('', ''), sameText('ab', 'ab'), sameText('ab', 'abc')], [false, true, false]);
});
Deno.test('keys at rest: sealed, for their own store only', async () => {
  const k = 'k'.repeat(40), s = await seal('secret-token', k, 'salla:1'); assertEquals([s.startsWith('v1.'), s.includes('secret'), await unseal(s, k, 'salla:1')], [true, false, 'secret-token']);
  await assertRejects(() => unseal(s, k, 'salla:2')); await assertRejects(() => unseal(s, 'z'.repeat(40), 'salla:1')); assertEquals(await seal('a', k, 'x') === await seal('a', k, 'x'), false);
});
Deno.test('shares add up exactly', () => {
  for (const [t, w] of [[100, [1, 1, 1]], [1, [5, 5]], [0, [1, 2]], [9999, [0.333, 7, 0, 12.1]], [7, [0, 0]]] as [number, number[]][]) assertEquals(share(t, w).reduce((a, b) => a + b, 0), t);
});
Deno.test('Salla: discount, delivery and VAT to the halala', () => {
  const o = S(); assertEquals([o.problems, o.total, o.vat, sum(o), o.discount, o.coupons, o.pay, o.state, o.ext_no], [[], 333.5, 43.5, 333.5, 30, 'EID', 'paid', 'open', '7001']);
  assertEquals(o.lines.map(l => [l.kind, l.qty, l.net, l.rate]), [['item', 2, 180, 15], ['item', 1, 90, 15], ['ship', 1, 20, 15]]);
  assertEquals([o.customer.phone, o.created], ['+966501112233', '2026-12-26T09:00:00.000Z']);
});
Deno.test('Salla: the sample of its own documentation (no VAT)', () => {
  const m = (amount: number) => ({ amount, currency: 'SAR' }), o = S({ amounts: { sub_total: m(186), shipping_cost: m(15), cash_on_delivery: m(0), tax: { percent: '0.00', amount: m(0) }, discounts: [{ discount: '5.00' }], total: m(196) }, items: [{ name: 'بيتزا', sku: '', quantity: 1, amounts: { price_without_tax: m(186), tax: { percent: '0.00' } } }], payment_method: 'bank' });
  assertEquals([o.problems, sum(o), o.pay, o.lines.map(l => l.rate), o.lines[0].key], [[], 196, 'check', [0, 0], 'name:بيتزا']);
});
Deno.test('Salla: an item amount for the whole line is understood, a sum that fits neither reading is held', () => {
  const items = sallaSample().items; items[0].amounts.price_without_tax.amount = 200; assertEquals(S({ items }).problems, []);
  const bad = structuredClone(items); bad[0].amounts.price_without_tax.amount = 150; assertEquals(S({ items: bad }).problems.includes('lines'), true);
});
Deno.test('a store total that the parts do not give is held, by one halala too', () => {
  const a = sallaSample().amounts; a.total.amount = 333.51; assertEquals(S({ amounts: a }).problems, ['total']);
  const b = sallaSample().amounts; b.tax.amount.amount = 40; b.total.amount = 330; assertEquals(S({ amounts: b }).problems, ['tax']);
});
Deno.test('delivery that carries no VAT is found from the VAT itself', () => {
  const a = sallaSample().amounts; a.tax.amount.amount = 40.5; a.total.amount = 330.5; const o = S({ amounts: a }); assertEquals([o.problems, o.lines[2].rate, sum(o)], [[], 0, 330.5]);
});
Deno.test('states, payment, currency', () => {
  assertEquals([S({ status: { slug: 'canceled' } }).state, S({ status: { slug: 'restored' } }).state, S({ status: { slug: 'payment_pending' } }).pay, S({ payment_method: 'cod' }).pay], ['cancelled', 'refunded', 'unpaid', 'cod']);
  const a = sallaSample().amounts; a.total.currency = 'KWD'; assertEquals(S({ amounts: a }).problems.includes('currency'), true);
  assertEquals(settle({ goods: [{ key: 'a', sku: null, barcode: null, name: '', qty: 1.5, net: 1, rate: 15 }], ship: 0, cod: 0, disc: 0, vat: 0.15, total: 1.15 }).problems, ['qty']);
  assertEquals(settle({ goods: [{ key: 'a', sku: null, barcode: null, name: '', qty: 1, net: NaN, rate: 15 }], ship: 0, cod: 0, disc: 0, vat: 0, total: 1 }).problems, ['fields']);
});
Deno.test('Zid: the coupon example of its documentation', () => {
  const o = zidOrder(zidSample()); assertEquals([o.problems, o.total, o.vat, sum(o), o.lines.length, o.pay, o.ext_no, o.coupons, o.customer.city], [[], 82.79, 10.8, 82.79, 1, 'cod', 'ZD8001', 'NEW10', 'جدة']);
});
Deno.test('Zid: an unknown amount goes to review; a percent and a fraction are the same rate', () => {
  const z = zidSample(); z.payment.invoice.push({ code: 'new_fee', value: '3.00' }); assertEquals(zidOrder(z).problems.includes('total'), true);
  const p = zidSample(); p.products[0].tax_percentage = 15; assertEquals(zidOrder(p).lines[0].rate, 15);
  assertEquals([zidOrder(zidSample({ set: { order_status: { code: 'cancelled' } } })).state, zidOrder(zidSample({ set: { refunds: [{ amount: 10 }] } })).state, zidOrder(zidSample({ set: { payment: { ...zidSample().payment, method: { code: 'mada' } } } })).pay], ['cancelled', 'partial', 'unpaid']);
});
Deno.test('a thousand random orders add up exactly', () => {
  let seed = 7; const rnd = () => (seed = seed * 16807 % 2147483647) / 2147483647;
  for (let k = 0; k < 1000; k++) {
    const goods = Array.from({ length: 1 + Math.floor(rnd() * 6) }, (_, i) => ({ key: 'k' + i, sku: null, barcode: null, name: '', qty: 1 + Math.floor(rnd() * 5), net: Math.round(rnd() * 90000) / 100 + 1, rate: 15 })), g = goods.reduce((a, x) => a + x.net, 0);
    const disc = Math.round(g * rnd() * 30) / 100, ship = Math.round(rnd() * 3000) / 100, vat = (g - disc + ship) * 0.15, o = settle({ goods, ship, cod: 0, disc, vat, total: g - disc + ship + vat });
    assertEquals([o.problems, sum(o), o.lines.every(l => l.net >= 0)], [[], o.total, true]); }
});
Deno.test('products, dates and expiry', () => {
  const p = sallaProducts([{ id: 1, sku: 'A', name: 'x', gtin: '629', skus: [] }, { id: 2, sku: '', name: 'y', skus: [{ id: 21, sku: 'Y1' }, { id: 22, sku: '' }] }]); assertEquals(p.map(x => [x.key, x.product, x.variant]), [['sku:A', '1', null], ['sku:Y1', '2', '21'], ['id:22', '2', '22']]);
  assertEquals(zidProducts([{ id: 'u1', sku: 'Z', name: { ar: 'ز' } }, { id: 'u2', name: { ar: 'و' }, has_options: true, variants: [{ id: 'v1', sku: 'V', name: { ar: 'أحمر' } }] }]).map(x => [x.key, x.product, x.variant, x.name]), [['sku:Z', 'u1', null, 'ز'], ['sku:V', 'v1', 'v1', 'و أحمر']]);
  assertEquals([iso('2026-12-26 09:00:00', 'utc'), iso({ date: '2026-12-26 12:00:00.000000', timezone: 'Asia/Riyadh' }, 'utc'), iso('x', 'utc')], ['2026-12-26T09:00:00.000Z', '2026-12-26T09:00:00.000Z', null]);
  assertEquals([sallaExpiry(1634819484, 0), sallaExpiry(1209599, 0)], ['2021-10-21T12:31:24.000Z', '1970-01-14T23:59:59.000Z']);
});
