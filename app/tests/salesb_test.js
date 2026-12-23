// node app/tests/salesb_test.js — sales group B figures worked by hand (must say 0 failed)
const SXB = require('../src/salesbpure.js');
let pass = 0, fail = 0;
const ok = (c, n, x) => { if (c) pass++; else { fail++; console.log('FAIL', n, x === undefined ? '' : JSON.stringify(x)); } };
const eq = (a, b) => JSON.stringify(a) === JSON.stringify(b);
const T = [{ from: 1000, pct: 2 }, { from: 5000, pct: 5 }];
// the same figures as the DB test of rebate_rate (0329)
let r = SXB.rebateRate(T, 6000, true);
ok(r.amount === 300 && r.pct === 5 && r.next === null, 'rebate: 6,000 reaches 5 % on the whole base = 300', r);
r = SXB.rebateRate(T, 6000, false);
ok(r.amount === 130 && r.pct === 2.167, 'rebate by bands: 4,000 × 2 % + 1,000 × 5 % = 130 (2.167 % of the base)', r);
r = SXB.rebateRate(T, 900, true);
ok(r.amount === 0 && eq(r.next, { from: 1000, pct: 2, gap: 100 }), 'rebate: 900 is 100 short of the first tier', r);
r = SXB.rebateRate([{ from: 5000, pct: 5 }, { from: 1000, pct: 2 }], 3000, true);
ok(r.amount === 60 && r.next.gap === 2000, 'rebate: the tiers are sorted whatever their order', r);
ok(SXB.rebateRate(T, -5, true).amount === 0 && SXB.rebateRate([], 5000, true).amount === 0, 'rebate: nothing on a negative base or without tiers');
r = SXB.rebateRate([{ from: 0, pct: 1.5 }], 333.33, true);
ok(r.amount === 5, 'rebate: rounded to halalas (333.33 × 1.5 % = 4.99995 → 5.00)', r);
// tiers typed in the form, Arabic digits too
ok(eq(SXB.parseTiers('1000 2\n5,000: 5%\n١٠٠٠٠ ٧'), [{ from: 1000, pct: 2 }, { from: 5000, pct: 5 }, { from: 10000, pct: 7 }]), 'tiers: «from pct» lines, thousands separators and Arabic digits');
ok(SXB.parseTiers('abc')[0].bad === 'abc', 'tiers: a line that is not two numbers is reported');
// CSV for the stores: quotes, commas and new lines, a BOM for Excel
ok(SXB.toCsv([['a,b', 'x"y', 'z']]) === '\ufeff"a,b","x""y",z\r\n', 'csv: cells with commas and quotes are quoted');
// the stock file in the store's own column names; a field mapped to «-» is left out
const sr = SXB.stockRows([{ sku: 'IG', barcode: '628', name: 'منتج', qty: 5, price: 115 }], { sku: 'SKU', qty: 'Quantity', barcode: '-' });
ok(eq(sr, [['SKU', 'name', 'Quantity', 'price'], ['IG', 'منتج', 5, 115]]), 'stock file: the store headers, the barcode left out', sr);
// the order sheet: matched by the mapped names (case and spaces ignored); later lines take the first line's customer
const o = SXB.orderRows(['Order No', 'Customer', 'Mobile', 'SKU', 'Qty', 'Unit price'], [['S-1', 'نورة', '0551112222', 'IG', '2', '92.00 SAR'], ['S-1', '', '', 'RC', '1', '11.5'], ['S-2', 'سعد', '0551113333', 'IG', '1', '92']],
  { ext_no: 'order no', name: 'customer', phone: 'mobile', sku: 'sku', qty: 'qty', price: 'unit price' });
ok(o.orders === 2 && o.rows.length === 3 && o.rows[1].name === 'نورة' && o.rows[1].phone === '0551112222' && o.rows[0].price === 92 && o.rows[0].qty === 2, 'orders: two orders, three lines, the customer carried to the second line', o);
ok(eq(SXB.orderRows(['A', 'B'], [], {}).missing, ['ext_no', 'sku', 'qty']), 'orders: the missing required columns are named');
const sp = SXB.PRESETS.shopify.in, so = SXB.orderRows(['Name', 'Email', 'Lineitem quantity', 'Lineitem price', 'Lineitem sku', 'Billing Name', 'Billing Phone'], [['#1001', 'a@b.co', '3', '20.00', 'IG', 'Ali', '+966551112222']], sp);
ok(so.rows.length === 1 && so.rows[0].ext_no === '#1001' && so.rows[0].qty === 3 && so.rows[0].email === 'a@b.co', 'orders: the Shopify preset reads its export', so);
// WhatsApp click-to-chat numbers
ok(SXB.waNo('055 111 2222') === '966551112222' && SXB.waNo('+966551112222') === '966551112222' && SXB.waNo('0112223333') === '', 'wa.me: Saudi mobiles only');
ok(eq(SXB.fitBox(400, 200), { w: 96, h: 48 }) && eq(SXB.fitBox(50, 40), { w: 50, h: 40 }), 'button picture: scaled down to 96 px, never up');
console.log(pass + ' passed, ' + fail + ' failed');
if (fail) process.exit(1);
