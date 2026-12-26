// node app/tests/doc_test.js — 0368: a document's figures; the expected sums are done by hand, and with whole numbers (BigInt) for the sweep
const D = require('../src/docpure.js');
let pass = 0, fail = 0;
const ok = (c, n, x) => { if (c) pass++; else { fail++; console.log('FAIL', n, x === undefined ? '' : JSON.stringify(x)); } }, eq = (a, b, n) => ok(JSON.stringify(a) === JSON.stringify(b), n, a);
let x = D.doc([{ qty: 10000, price: 0.05, vat: 0 }], { rate: 3.75 });
eq([x.total, x.sar.total], [500, 1875], 'the bill of the trial company: 10,000 at 0.05 dollars');
x = D.doc([{ qty: 10000, price: 0.05, vat: 15 }], { rate: 3.75 }); eq([x.net, x.vat, x.total, x.sar.net, x.sar.vat, x.sar.total], [500, 75, 575, 1875, 281.25, 2156.25], 'the same as a sale with VAT');
x = D.doc([{ qty: 3, price: 111.11, vat: 0 }, { qty: 1, price: 666.67, vat: 0 }], { rate: 3.75 }); eq([x.total, x.sar.total], [1000, 3750], '333.33 + 666.67 dollars'); ok(D.r2(x.sar.amounts[0] + x.sar.amounts[1]) === 3750, 'its lines add up');
x = D.doc([1, 2, 3].map(() => ({ qty: 1, price: 100.1, vat: 15 })), {}); eq([x.net, x.vat, x.total], [300.3, 45.05, 345.35], 'VAT once per rate: 45.045 is 45.05');
x = D.doc([1, 2, 3].map(() => ({ qty: 1, price: 100.1, vat: 15 })), { printed: '45.06' }); eq([x.vat, x.total], [45.06, 345.36], 'the VAT printed on the supplier\'s invoice is kept');
x = D.doc([{ qty: 1, price: 100, vat: 15 }], { rate: 3.75, printed: 15.01 }); eq([x.total, x.sar.vat, x.sar.total], [115.01, 56.29, 431.29], 'printed in dollars: 15.01 x 3.75');
x = D.doc([{ qty: 2, price: 99.99, disc: 10, vat: 15 }, { qty: 1, price: 50, vat: 0 }], {}); eq([x.gross, x.net, x.vat, x.total], [249.98, 229.98, 27, 256.98], 'a discount at two decimals: 2 x 89.99, and a zero rate');
eq(D.doc([{ qty: 1, price: 0.055, vat: 0 }], { dec: 3 }).amounts, [0.06], 'three price decimals');
// vouchers: a refund to a customer and a cancelled voucher
eq(D.paid([{ direction: 'in', invoice_id: 'a', amount: 134.61 }, { direction: 'out', invoice_id: 'a', amount: 45.78 }]), 88.83, 'received 134.61, given back 45.78');
eq(D.paid([{ direction: 'out', bill_id: 'b', amount: 100 }, { direction: 'out', bill_id: 'b', amount: -100, void_of: 'x' }, { direction: 'in', bill_id: 'b', amount: 5 }]), -5, 'a cancelled payment and a supplier refund');
// sweep: the riyals of the lines add up to round(total x rate), each line within a halala of its own; worked in whole numbers
let bad = 0, seed = 7; const rnd = m => (seed = (seed * 1103515245 + 12345) % 2147483648) % m;
const hr = (n, d) => (2n * n + d) / (2n * d);   // half up, positive
for (let i = 0; i < 4000; i++) { const rate4 = 10000 + rnd(60000), ls = Array.from({ length: 1 + rnd(6) }, () => ({ q: 1 + rnd(90000), p: 1 + rnd(900000) }));
  const fx = ls.map(l => hr(BigInt(l.q) * BigInt(l.p), 100000n)), tot = fx.reduce((a, b) => a + b, 0n), want = hr(tot * BigInt(rate4), 10000n);   // qty in thousandths, price in ten-thousandths, amounts in cents
  const g = D.doc(ls.map(l => ({ qty: l.q / 1000, price: l.p / 10000, vat: 0 })), { rate: rate4 / 10000 });
  if (Math.round(g.net * 100) !== Number(tot) || Math.round(g.sar.net * 100) !== Number(want) || Math.round(g.sar.amounts.reduce((a, b) => a + b, 0) * 100) !== Number(want)
    || g.sar.amounts.some((a, k) => Math.abs(a * 100 - Number(fx[k]) * rate4 / 10000) > 1.0001)) bad++; }
ok(bad === 0, 'sweep of 4,000 documents', bad);
console.log(pass + ' passed, ' + fail + ' failed'); process.exit(fail ? 1 : 0);
