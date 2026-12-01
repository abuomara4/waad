// Tests for app/src/whatif.js (prescriptive analytics, 0175). Every expected figure is worked out by hand in the comment beside it.
// Run: node app/tests/whatif_test.js   (must end with "0 failed")
const WI = require('../src/whatif.js');
let pass = 0, fail = 0;
const ok = (c, name) => { if (c) pass++; else fail++; console.log((c ? 'PASS ' : 'FAIL ') + name); };
const eq = (a, b) => Math.abs(a - b) < 0.005;

// three weeks, opening 1,000, payroll 500
//   week 1: in 200 (customers)                   out 100 bills + 50 other = 150   → 1,050
//   week 2: in 100 (recurring)                   out 500 payroll + 50 other = 550 → 600
//   week 3: in 300 (customers)                   out 400 bills + 50 other = 450   → 450  (< 500: short)
const P = (o) => Object.assign({ ar: 0, rec: 0, bills: 0, loans: 0, pay: 0, vat: 0, ren: 0, other: 50 }, o);
const cf = { opening: 1000, payroll: 500, first_low_week: 3, weeks: [
  { week: '2026-12-01', in: 200, out: 150, balance: 1050, parts: P({ ar: 200, bills: 100 }) },
  { week: '2026-12-08', in: 100, out: 550, balance: 600, parts: P({ rec: 100, pay: 500 }) },
  { week: '2026-12-15', in: 300, out: 450, balance: 450, parts: P({ ar: 300, bills: 400 }) }] };

// ---- cash what-if ----
let r = WI.cash(cf);
ok(r.weeks.map(w => w.balance).join() === '1050,600,450' && r.first_low_week === 3 && eq(r.min_balance, 450) && r.min_week === 3, 'cash: no change reproduces the forecast (1,050 / 600 / 450, short in week 3)');
r = WI.cash(cf, { collectDelay: 1 });   // customers' 200 moves to week 2, their 300 leaves the period: 850 / 600 / 150
ok(r.weeks.map(w => w.balance).join() === '850,600,150' && eq(r.beyond.collections, 300) && r.first_low_week === 3, 'cash: customers paying a week later (850 / 600 / 150, 300 moves past the period)');
r = WI.cash(cf, { collectPct: 50 });    // half of 200 and of 300 arrives: 950 / 500 / 200; 250 not collected; 500 is not below 500
ok(r.weeks.map(w => w.balance).join() === '950,500,200' && eq(r.beyond.lost, 250) && r.first_low_week === 3, 'cash: only half the customers pay (950 / 500 / 200, 250 not collected)');
r = WI.cash(cf, { payrollPct: 10 });    // payroll 550: week 2 out 600 → 550 (not below 550), week 3 → 400
ok(r.weeks.map(w => w.balance).join() === '1050,550,400' && eq(r.payroll, 550) && r.first_low_week === 3, 'cash: payroll +10% (1,050 / 550 / 400, payroll level 550)');
r = WI.cash(cf, { billDelay: 1 });      // bills 100 move to week 2, 400 leaves the period: 1,150 / 600 / 850 — no short week
ok(r.weeks.map(w => w.balance).join() === '1150,600,850' && eq(r.beyond.bills, 400) && r.first_low_week === null, 'cash: paying suppliers a week later (1,150 / 600 / 850, no short week)');
r = WI.cash(cf, { extra: [{ week: 2, amount: -1000 }] });   // a 1,000 payment in week 2: 1,050 / −400 / −550
ok(r.weeks.map(w => w.balance).join() === '1050,-400,-550' && r.first_low_week === 2 && eq(r.min_balance, -550), 'cash: a one-off payment of 1,000 in week 2 (short from week 2, lowest −550)');
r = WI.cash(cf, { extra: [{ week: 3, amount: 200 }] });     // 200 coming in week 3 → 650: no short week
ok(r.weeks[2].balance === 650 && r.first_low_week === null, 'cash: 200 extra in week 3 covers the shortage');
r = WI.cash(cf, { otherPct: -100 });    // no other spending: 1,100 / 700 / 600
ok(r.weeks.map(w => w.balance).join() === '1100,700,600', 'cash: other spending cut to nothing (1,100 / 700 / 600)');

// ---- the shortage plan (checked week by week) ----
// four weeks: 1,050 / 600 / 450 / 900, payroll 500 → week 3 is short by 50
const cf4 = { opening: 1000, payroll: 500, first_low_week: 3, weeks: [{ week: '2026-12-01', balance: 1050 }, { week: '2026-12-08', balance: 600 }, { week: '2026-12-15', balance: 450 }, { week: '2026-12-22', balance: 900 }],
  collections: [{ name: 'A', no: 'S1', rem: 30, expected: '2026-12-23', risk: 10 }, { name: 'B', no: 'S2', rem: 20, expected: '2026-12-24', risk: 70 }, { name: 'C', no: 'S3', rem: 100, expected: '2026-12-05', risk: 0 }],
  bills: [{ name: 'X', no: 'P1', rem: 150, due: '2026-12-10' }, { name: 'Y', no: 'P2', rem: 80, due: '2026-12-14' }, { name: 'Z', no: 'P3', rem: 500, due: '2026-12-20' }] };
// week 3 short by 50: A (30, arrives week 4) → 480, B (20, week 4) → 500 = payroll, not below → done. C arrives in week 1: bringing it forward helps nothing.
let p = WI.cashPlan(cf4);
ok(p && eq(p.need, 50) && p.week === 3 && p.steps.map(s => s.kind + s.no).join() === 'collectS1,collectS2' && eq(p.after, 500), 'plan: 50 short in week 3 → collect A (30) and B (20), both due after week 3; lowest balance after = 500');
ok(p.steps[1].risk === 70, 'plan: a collection step carries the customer\'s risk score');
// payroll 700: week 2 short (600). A → 630, B → 650, no collection left after week 2 → defer X (150, due week 2) → 800 / 650 in week 3;
// week 3 short (650): bills due by week 3 left: Y 80 (week 2), Z 500 (week 3) → Z → 1,150. Lowest after: 800 (week 2). Y is not needed.
p = WI.cashPlan(Object.assign({}, cf4, { payroll: 700, first_low_week: 2 }));
ok(p && eq(p.need, 250) && p.week === 2 && p.steps.map(s => s.kind + s.no).join() === 'collectS1,collectS2,deferP1,deferP3' && eq(p.after, 800), 'plan: payroll 700 → A, B, defer X, then defer Z for week 3; Y is not needed; lowest after = 800');
// no bills: after A and B: 1,100 / 650 / 500 / 900 → fund week 2's gap (50) by 8 Dec → 700 / 550 / 950 → fund week 3's gap (150) by 15 Dec → 700
p = WI.cashPlan(Object.assign({}, cf4, { payroll: 700, first_low_week: 2, bills: [] }));
ok(p && p.steps.map(s => s.kind + (s.kind === 'fund' ? s.amount + '@' + s.when : s.no)).join() === 'collectS1,collectS2,fund50@2026-12-08,fund150@2026-12-15' && eq(p.funding, 200) && eq(p.after, 700),
  'plan: what collections cannot cover is funded week by week: 50 by 8 Dec, then 150 by 15 Dec (200 in all); afterwards no week is below 700');
// a big bill later on is deferred, not funded: week 1 short only by the opening (100 under 500), a 1,000 bill in week 2
p = WI.cashPlan({ payroll: 500, weeks: [{ week: '2026-12-01', balance: 400 }, { week: '2026-12-08', balance: -600 }, { week: '2026-12-15', balance: -600 }], collections: [], bills: [{ name: 'Big', no: 'P9', rem: 1000, due: '2026-12-09' }] });
ok(p && p.steps.map(s => s.kind + (s.kind === 'fund' ? s.amount : s.no)).join() === 'fund100,deferP9' && eq(p.after, 500), 'plan: fund the first week\'s 100, then defer the 1,000 bill of week 2 instead of funding it');
ok(WI.cashPlan(Object.assign({}, cf4, { payroll: 400 })) === null, 'plan: nothing to do when no week is short');
// every plan, replayed on the forecast, leaves no week below payroll (a property check on random forecasts)
let allOk = true;
for (let t = 0; t < 300; t++) {
  const rnd = (a, b) => Math.round(a + Math.random() * (b - a)), k = rnd(4, 13), weeks = []; let b = rnd(-5000, 20000);
  for (let i = 0; i < k; i++) { b += rnd(-6000, 6000); weeks.push({ week: new Date(Date.UTC(2026, 11, 1 + 7 * i)).toISOString().slice(0, 10), balance: b }); }
  const day = i => new Date(Date.UTC(2026, 11, 1 + i)).toISOString().slice(0, 10);
  const c = { payroll: rnd(1000, 8000), weeks, collections: Array.from({ length: rnd(0, 6) }, (_, i) => ({ name: 'c' + i, no: 'S' + i, rem: rnd(100, 5000), expected: day(rnd(0, k * 7 - 1)) })),
    bills: Array.from({ length: rnd(0, 6) }, (_, i) => ({ name: 'b' + i, no: 'P' + i, rem: rnd(100, 5000), due: day(rnd(0, k * 7 - 1)) })) };
  const q = WI.cashPlan(c);
  if (q && q.after < c.payroll - 0.01) { allOk = false; console.log('  counterexample', JSON.stringify(c)); break; }
  if (q && q.steps.some(s => s.kind !== 'fund' && !(s.amount > 0))) { allOk = false; break; }
}
ok(allOk, 'plan: on 300 random forecasts, carrying out the plan always leaves every week at or above payroll');

// ---- profit ----
// two active months (an empty month is left out): sales 1,500, cost of goods 900, other expenses 300 a month
//   margin = 600 ÷ 1,500 = 40%; profit 300; break-even = 300 ÷ 0.4 = 750; safety = (1,500 − 750) ÷ 1,500 = 50%
const b = WI.profitBase({ months: [{ rev: 1000, cogs: 600, opex: 300 }, { rev: 0, cogs: 0, opex: 0 }, { rev: 2000, cogs: 1200, opex: 300 }] });
ok(b.months === 2 && eq(b.R, 1500) && eq(b.C, 900) && eq(b.F, 300) && b.cm === 40 && eq(b.profit, 300) && eq(b.breakeven, 750) && b.safety === 50, 'profit: averages of active months, 40% margin, break-even 750, safety 50%');
ok(eq(WI.targetSales(b, 500), 2000), 'profit: a monthly profit of 500 needs sales of (300 + 500) ÷ 0.4 = 2,000');
ok(eq(WI.profitIf(b, { pricePct: 10 }).profit, 450) && eq(WI.profitIf(b, { pricePct: 10 }).change, 150), 'profit: price +10% → 1,650 − 900 − 300 = 450 (+150)');
ok(eq(WI.profitIf(b, { volumePct: 10 }).profit, 360), 'profit: volume +10% → 1,650 − 990 − 300 = 360');
ok(eq(WI.profitIf(b, { cogsPct: 10 }).profit, 210) && eq(WI.profitIf(b, { opexPct: 10 }).profit, 270), 'profit: cost of goods +10% → 210; other expenses +10% → 270');
ok(eq(WI.profitIf(b, { pricePct: -5, volumePct: 20 }).profit, 1710 - 1080 - 300), 'profit: price −5% with volume +20% → 1,710 − 1,080 − 300 = 330');
ok(WI.sensitivity(b).map(s => s.k + ':' + s.per1).join() === 'price:15,cogs:-9,volume:6,opex:-3', 'sensitivity: 1% on price moves profit 15, cost of goods −9, volume 6, other expenses −3');
// a margin that does not round evenly: sales 16,600, cost 7,600, other 8,000 → margin 9,000 ÷ 16,600 = 54.2168…% (shown 54.22%)
// target 10,000 → (8,000 + 10,000) ÷ (9,000 ÷ 16,600) = 33,200 exactly (with the rounded 54.22% it would be 33,198.08)
const b2 = WI.profitBase({ months: [{ rev: 16600, cogs: 7600, opex: 8000 }] });
ok(b2.cm === 54.22 && eq(WI.targetSales(b2, 10000), 33200), 'profit: the target uses the exact margin (33,200), not the rounded 54.22% shown (33,198.08)');
// averages that do not round evenly: sales 49,000 ÷ 3, cost 19,000 ÷ 3, other 20,000 ÷ 3 → price +10%: 17,966.666… − 6,333.333… − 6,666.666… = 4,966.666… → 4,966.67
const b3x = WI.profitBase({ months: [{ rev: 16000, cogs: 6000, opex: 6000 }, { rev: 17000, cogs: 7000, opex: 7000 }, { rev: 16000, cogs: 6000, opex: 7000 }] });
ok(eq(WI.profitIf(b3x, { pricePct: 10 }).profit, 4966.67) && eq(WI.profitIf(b3x, {}).change, 0), 'profit: what-if from the exact averages (4,966.67), not from figures rounded first (4,966.66)');
const lossy = WI.profitBase({ months: [{ rev: 100, cogs: 150, opex: 10 }] });
ok(lossy.cm === -50 && lossy.breakeven === null && WI.targetSales(lossy, 100) === null, 'profit: selling below cost has no break-even (every sale loses)');
ok(WI.profitBase({ months: [{ rev: 0, cogs: 0, opex: 0 }] }) === null, 'profit: no activity, no figures');

// ---- the other recommendations ----
const st = [{ code: 'A', name: 'a', days_left: 5, per_day: 2, on_hand: 10, runs_out: '2026-12-06' }, { code: 'B', name: 'b', days_left: 20, per_day: 1, on_hand: 20 },
  { code: 'C', name: 'c', days_left: null, per_day: 0, on_hand: 5, slow: true, value: 900 }, { code: 'D', name: 'd', days_left: 3, per_day: 0.5, on_hand: 40 }];
const sp = WI.stockPlan(st);   // A: 2 a day × 30 − 10 = 50; D: 0.5 × 30 = 15 − 40 → 0 (already covered)
ok(sp.map(s => s.code + ':' + s.qty).join() === 'A:50', 'stock: order enough for 30 days (A 50); D already has enough, so it is not listed');
ok(WI.slowPlan(st).length === 1 && WI.slowPlan(st)[0].value === 900, 'stock: slow items with their value');
ok(WI.winBack([{ name: 'x', risk: 'high', avg_amount: 10 }, { name: 'y', risk: 'low', avg_amount: 99 }, { name: 'z', risk: 'high', avg_amount: 50 }]).map(x => x.name).join() === 'z,x', 'sales: customers who stopped buying, biggest first');
ok(WI.creditWatch([{ name: 'a', risk: 80, open_amount: 100, overdue: 50 }, { name: 'b', risk: 59, open_amount: 500, overdue: 500 }, { name: 'c', risk: 90, open_amount: 0 }]).map(x => x.name).join() === 'a', 'sales: credit watch only for risk 60+ with something open');
ok(WI.talks([{ name: 'a', score: 49 }, { name: 'b', score: 80 }, { name: 'c', score: 50 }]).map(x => x.name).join() === 'b,c', 'HR: a conversation for an attrition indicator of 50+');
ok(WI.leavePlan([{ name: 'a', year_end: 29 }, { name: 'b', year_end: 45 }]).map(x => x.name).join() === 'b', 'HR: plan leave for whoever reaches 30+ days by the year end');
ok(WI.projPlan([{ name: 'a', over_pct: 0, late_days: 0 }, { name: 'b', over_pct: 12, late_days: 0 }, { name: 'c', over_pct: 0, late_days: 9 }]).map(x => x.name).join() === 'b,c', 'projects: over budget first, then late');

// ---- Monte Carlo ----
// two weeks from 1 Dec, opening 1,000, payroll 500; week 1 pays 600 in bills. One invoice of 300 due 1 Dec.
const mcf = { opening: 1000, payroll: 500, weeks: [{ week: '2026-12-01', parts: P({ bills: 600, other: 0 }) }, { week: '2026-12-08', parts: P({ other: 0 }) }] };
// the customer always pays 9 days late → arrives 10 Dec (week 2), no other spending: every run 400 then 700 → range 400–400, week 1 below 500 in all runs
let mc = WI.monteCarlo(mcf, { today: '2026-12-01', open: [{ no: 'S1', party: 'p', due: '2026-12-01', rem: 300 }], delays: { p: [9] }, all: [9], other: [0] }, { runs: 200 });
ok(mc.weeks[0].p10 === 400 && mc.weeks[0].p90 === 400 && mc.weeks[1].p50 === 700 && mc.weeks[0].low === 100 && mc.weeks[1].low === 0 && mc.any_low === 100, 'simulation: one known delay → no spread (400 then 700), week 1 short in every run');
// the customer pays on time half the time (0) and 9 days late the other half → week 1 is 700 or 400: about half the runs short
mc = WI.monteCarlo(mcf, { today: '2026-12-01', open: [{ no: 'S1', party: 'p', due: '2026-12-01', rem: 300 }], delays: { p: [0, 9] }, all: [0, 9], other: [0] }, { runs: 4000, seed: 7 });
ok(mc.weeks[0].p10 === 400 && mc.weeks[0].p90 === 700 && Math.abs(mc.weeks[0].low - 50) < 3 && mc.weeks[1].p10 === 700, 'simulation: on time or 9 days late → week 1 between 400 and 700, short in about 50% of runs; week 2 is 700 either way');
const mc2 = WI.monteCarlo(mcf, { today: '2026-12-01', open: [{ no: 'S1', party: 'p', due: '2026-12-01', rem: 300 }], delays: { p: [0, 9] }, all: [0, 9], other: [0] }, { runs: 4000, seed: 7 });
ok(JSON.stringify(mc) === JSON.stringify(mc2), 'simulation: the same seed gives the same result');
// a customer with no history uses everyone's delays; a delay past the period drops the payment out of it
mc = WI.monteCarlo(mcf, { today: '2026-12-01', open: [{ no: 'S2', party: 'new', due: '2026-12-01', rem: 300 }], delays: {}, all: [30], other: [0] }, { runs: 100 });
ok(mc.weeks[1].p50 === 400, 'simulation: a new customer takes everyone\'s delay (30 days → after the 2 weeks: never arrives in them)');
// other spending drawn from real weeks: 0 or 200 a week, no invoices → week 2 balance is 400 − 0/200/400 → 0, 200 or 400 (median 200)
mc = WI.monteCarlo(mcf, { today: '2026-12-01', open: [], delays: {}, all: [], other: [0, 200] }, { runs: 4000, seed: 3 });
ok(mc.weeks[1].p10 === 0 && mc.weeks[1].p50 === 200 && mc.weeks[1].p90 === 400, 'simulation: other spending of 0 or 200 a week → after 2 weeks 0 / 200 / 400 (10th / 50th / 90th percentile)');

// ---- accuracy ----
// forecasts 100, 200, 300 against 110, 180, 300 → errors 10, 20, 0: MAE 10, WAPE 30 ÷ 590 = 5.1%, accuracy 94.9%, bias (−10 + 20 + 0) ÷ 3 = 3.33
const ac = WI.accuracy([{ predicted: 100, actual: 110 }, { predicted: 200, actual: 180 }, { predicted: 300, actual: 300 }]);
ok(ac.n === 3 && eq(ac.mae, 10) && ac.wape === 5.1 && ac.accuracy === 94.9 && eq(ac.bias, 3.33), 'accuracy: MAE 10, WAPE 5.1%, accuracy 94.9%, bias +3.33');
ok(WI.accuracy([{ predicted: 50, actual: 0 }]).wape === null && WI.accuracy([]) === null, 'accuracy: no WAPE when every actual is zero; nothing to measure, nothing shown');
ok(WI.accuracy([{ predicted: 500, actual: 100 }]).accuracy === 0, 'accuracy: never below 0 (an error of 400 on 100 is 400% off)');
// collection dates: errors −2, 0, 3, 10 days → |·| 0, 2, 3, 10: median 2.5, within 7 days 3 of 4 = 75%, bias (−2 + 0 + 3 + 10) ÷ 4 = 2.8
const da = WI.dateAccuracy([{ err: -2 }, { err: 0 }, { err: 3 }, { err: 10 }]);
ok(da.n === 4 && da.median === 2.5 && da.within7 === 75 && da.bias === 2.8, 'accuracy: payment dates — median 2.5 days off, 75% within a week, paid 2.8 days later than expected on average');

console.log(pass + ' passed, ' + fail + ' failed');
process.exit(fail ? 1 : 0);
