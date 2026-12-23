// node app/tests/salesnpure_test.js — 0323 sales helpers worked by hand (must say 0 failed)
const SNP = require('../src/salesnpure.js');
let pass = 0, fail = 0;
const ok = (c, n, x) => { if (c) pass++; else { fail++; console.log('FAIL', n, x === undefined ? '' : JSON.stringify(x)); } };
const eq = (a, b) => JSON.stringify(a) === JSON.stringify(b);
// the same quote as the DB test: 2 × 145 (alternative A, first), 2 × 120 (alternative A), 1 × 50, optional 1 × 80
const q = [{ qty: 2, price: 145, alt: 'أ', picked: false }, { qty: 2, price: 120, alt: 'أ', picked: false }, { qty: 1, price: 50 }, { qty: 1, price: 80, opt: true }];
ok(eq(SNP.chosen(q), [true, false, true, false]), 'chosen: the first alternative when none is chosen, an optional line only when chosen');
let t = SNP.totals(q, 2);
ok(t.subtotal === 340 && t.vat === 51 && t.total === 391, 'totals: 290 + 50 = 340, VAT 51, total 391 (as the server)', t);
t = SNP.totals([{ qty: 2, price: 145, alt: 'أ' }, { qty: 2, price: 120, alt: 'أ', picked: true }, { qty: 1, price: 50 }, { qty: 1, price: 80, opt: true, picked: true }], 2);
ok(t.subtotal === 370, 'totals: the other alternative and the optional line chosen = 240 + 50 + 80', t);
ok(eq(SNP.chosen([{ alt: 'x', picked: true }, { alt: 'x', picked: true }]), [true, false]), 'chosen: two chosen in one group keeps the first');
t = SNP.totals([{ qty: 3, price: 33.333, disc: 10, vat: 15 }], 2);
ok(t.subtotal === 90 && t.discount === 9.99 && t.vat === 13.5, 'totals: 33.33 less 10 % = 30.00 × 3, discount 9.99', t);
// configurator
const opts = [{ grp: 'القدرة', name: '1 حصان', add: 0, required: true }, { grp: 'القدرة', name: '2 حصان', add: 40, required: true }, { grp: 'اللون', name: 'أحمر', add: 5 }];
const cfg = [{ grp: 'القدرة', name: '2 حصان', add: 40 }, { grp: 'اللون', name: 'أحمر', add: 5 }];
ok(SNP.cfgPrice(100, cfg, 2) === 145 && SNP.cfgAdd(cfg) === 45 && SNP.cfgText(cfg) === 'القدرة: 2 حصان، اللون: أحمر', 'configurator: 100 + 40 + 5 = 145 and its description');
ok(eq(SNP.cfgCheck(opts, cfg), []) && eq(SNP.cfgCheck(opts, [{ grp: 'اللون', name: 'أحمر' }]), [['req', 'القدرة']]), 'configurator: a required group must be chosen');
ok(eq(SNP.cfgCheck(opts, [{ grp: 'القدرة', name: '1 حصان' }, { grp: 'القدرة', name: '2 حصان' }]), [['two', 'القدرة']]) && eq(SNP.cfgCheck(opts, [{ grp: 'القدرة', name: '9 حصان' }]), [['na', '9 حصان'], ['req', 'القدرة']]), 'configurator: one per group, only the item\'s options');
// revisions
const r0 = [{ item_id: 'a', qty: 2, unit_price: 145, disc_pct: 0, picked: true }, { item_id: 'b', qty: 2, unit_price: 120 }, { item_id: 'c', qty: 1, unit_price: 50 }];
const r1 = [{ item_id: 'b', qty: 1, unit_price: 120 }, { item_id: 'c', qty: 1, unit_price: 50 }, { item_id: 'd', qty: 1, unit_price: 80 }];
const d = SNP.revDiff(r0, r1);
ok(d.added.length === 1 && d.added[0].item_id === 'd' && d.removed.length === 1 && d.removed[0].item_id === 'a' && d.changed.length === 1 && d.changed[0].to.qty === 1, 'revisions: one added, one removed, one quantity changed', d);
// lead score as crm_score_calc
const rules = [{ f: 'source', v: 'website', pts: 20 }, { f: 'has_email', pts: 10 }, { f: 'value_min', v: '50000', pts: 30 }, { f: 'city', v: 'الرياض', pts: -5 }];
ok(SNP.score({ source: 'website', email: 'a@b.sa', value: 60000 }, rules).score === 60 && SNP.score({ source: 'call', city: ' الرياض ' }, rules).score === 0, 'score: 20 + 10 + 30 = 60; never under zero');
// backorders: oldest first from the free stock
const a = SNP.allocate([{ item: 'p', wh: 'w', qty: 3, delivered: 0 }, { item: 'p', wh: 'w', qty: 10, delivered: 0 }, { item: 'p', wh: 'w', qty: 2, delivered: 1 }], { 'p:w': 4 });
ok(a[0].status === 'ready' && a[1].ship_now === 1 && a[1].status === 'partial' && a[2].status === 'waiting' && a[2].left === 1, 'backorders: 4 in stock — the first order ready, the second 1 of 10, the third waits', a);
console.log(pass + ' passed, ' + fail + ' failed');
if (fail) process.exit(1);
