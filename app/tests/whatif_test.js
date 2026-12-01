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

console.log(pass + ' passed, ' + fail + ' failed');
process.exit(fail ? 1 : 0);
