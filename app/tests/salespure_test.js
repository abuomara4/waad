// node app/tests/salespure_test.js — sales figures worked by hand (must say 0 failed)
const SLP = require('../src/salespure.js');
let pass = 0, fail = 0;
const ok = (c, n, x) => { if (c) pass++; else { fail++; console.log('FAIL', n, x === undefined ? '' : JSON.stringify(x)); } };
const eq = (a, b) => JSON.stringify(a) === JSON.stringify(b);
// rounding as Postgres: 14.50 × 15 % = 2.175 → 2.18, 2.18345 at four decimals → 2.1835, negative half away from zero
ok(SLP.r2(14.5 * 0.15) === 2.18 && SLP.rnd(2.18345, 4) === 2.1835 && SLP.rnd(-2.5, 0) === -3, 'rounding: half away from zero on the decimal value');
// two decimals (the default): the typed price is cut to halalas, exactly as before 0310
let l = SLP.line({ qty: 1000, price: 2.1834, vat: 15 }, { dec: 2 });
ok(l.unit === 2.18 && l.amount === 2180 && l.vat === 327, 'two decimals: 2.1834 is priced 2.18, 1,000 litres = 2,180 + VAT 327', l);
// four decimals: the fuel price is kept, the amount and VAT stay in halalas
l = SLP.line({ qty: 1000, price: 2.18345, vat: 15 }, { dec: 4 });
ok(l.unit === 2.1835 && l.amount === 2183.5 && l.vat === 327.53, 'four decimals: 2.1835 × 1,000 = 2,183.50 + VAT 327.53', l);
l = SLP.line({ qty: 3, price: 2.1834, vat: 15 }, { dec: 4 });
ok(l.amount === 6.55 && l.vat === 0.98, 'four decimals: 3 × 2.1834 = 6.5502 → 6.55, VAT 0.98', l);
// three decimals with a discount: the net price at three decimals before the amount
l = SLP.line({ qty: 7, price: 12.345, disc: 3.5, vat: 15 }, { dec: 3 });
ok(l.unit === 12.345 && l.net === 11.913 && l.amount === 83.39 && l.discount === 3.03, 'three decimals: 12.345 less 3.5 % = 11.913, × 7 = 83.39, discount 3.03', l);
// a foreign currency: 100 USD less 10 % at 3.75 = 337.50 riyals each, 2 = 675 + VAT 101.25; abroad 180 + 27 = 207
l = SLP.line({ qty: 2, price: 100, disc: 10, vat: 15 }, { dec: 2, rate: 3.75 });
ok(l.unit === 375 && l.net === 337.5 && l.amount === 675 && l.vat === 101.25 && l.fxGross === 207, 'foreign currency: the quote in dollars, the books in riyals (as the DB test)', l);
// zero-rated line
l = SLP.line({ qty: 4, price: 10, vat: 0 }, { dec: 2 });
ok(l.vat === 0 && l.gross === 40, 'zero rate: no VAT');
// early payment: 2 % of 1,150 = 23 = 20 + 3
ok(eq(SLP.earlySplit(23, [{ rate: 15, gross: 1150 }]), [{ rate: 15, share: 23, net: 20, vat: 3 }]), 'early payment: 23 on a 15 % invoice is 20 + VAT 3');
const sp = SLP.earlySplit(100, [{ rate: 15, gross: 1150 }, { rate: 0, gross: 350 }]);
ok(eq(sp, [{ rate: 15, share: 76.67, net: 66.67, vat: 10 }, { rate: 0, share: 23.33, net: 23.33, vat: 0 }]), 'early payment: shared by gross over two rates, the last takes the rounding (as early_disc_split)', sp);
ok(SLP.r2(sp.reduce((a, x) => a + x.share, 0)) === 100, 'early payment: the shares add up to the discount');
ok(eq(SLP.earlySplit(10, []), []) && eq(SLP.earlySplit(10, [{ rate: 15, gross: 0 }]), []), 'early payment: nothing to share on an empty invoice');
// distance: 0.001° of latitude ≈ 111 m; Riyadh → Jeddah ≈ 850 km
ok(Math.abs(SLP.metres({ lat: 24.7136, lng: 46.6753 }, { lat: 24.7146, lng: 46.6753 }) - 111) <= 1, 'distance: 0.001° of latitude is about 111 m (as the DB check-in)');
const rj = SLP.metres({ lat: 24.7136, lng: 46.6753 }, { lat: 21.4858, lng: 39.1925 });
ok(rj > 840000 && rj < 860000, 'distance: Riyadh to Jeddah about 850 km', rj);
// route: nearest next from the start; a job without coordinates is left out
const r = SLP.route([{ id: 'far', lat: 24.9, lng: 46.9 }, { id: 'near', lat: 24.72, lng: 46.68 }, { id: 'mid', lat: 24.8, lng: 46.8 }, { id: 'none', lat: null, lng: null }], { lat: 24.7136, lng: 46.6753 });
ok(eq(r.map(x => x.id), ['near', 'mid', 'far']) && r[0].leg > 0, 'route: nearest next, jobs without a place left out', r.map(x => x.id));
ok(eq(SLP.route([]), []), 'route: an empty day');
const b = SLP.box([{ id: 1, lat: 24.7, lng: 46.6 }, { id: 2, lat: 24.9, lng: 46.8 }]);
ok(b[0].x === 0.05 && b[0].y === 0.95 && b[1].x === 0.95 && b[1].y === 0.05, 'box: west-south at the bottom left, north-east at the top right', b);
ok(SLP.box([{ lat: 24.7, lng: 46.6 }])[0].x === 0.05, 'box: one point does not divide by zero');
console.log(`salespure: ${pass} passed, ${fail} failed`);
if (fail) process.exit(1);
