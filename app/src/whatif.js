'use strict';
/* ===== prescriptive analytics (0175): «what should we do?» on top of the forecasts. Pure calculations, no screen and no database:
   the forecast pages (predict.js) draw them, app/tests/whatif_test.js checks every rule with figures worked out by hand.
   Excluded from i18n/extract.py (no UI text). ===== */
const WI = (() => {
  const n = x => (x == null || x === '' || isNaN(+x)) ? 0 : +x;
  const r2 = x => Math.round((x + Number.EPSILON) * 100) / 100;

  // ---- 1. cash «what if» over the forecast weeks (pr_cashflow with parts) ----
  // o: collectPct  share of the customers' expected payments that really arrive (0–100, default 100)
  //    collectDelay weeks every customer payment comes later (0+); billDelay weeks the supplier bills are paid later (0+)
  //    payrollPct / otherPct  change of payroll / of the other spending in % (−100…+∞)
  //    extra  one-off amounts: [{ week: 1-based, amount: + cash in, − cash out }]
  // A payment moved past the last week leaves the period: it is reported in `beyond`, never silently lost.
  function cash(cf, o = {}) {
    const W = cf.weeks || [], k = W.length, cp = (o.collectPct == null ? 100 : n(o.collectPct)) / 100;
    const cd = Math.max(0, Math.round(n(o.collectDelay))), bd = Math.max(0, Math.round(n(o.billDelay)));
    const pp = 1 + n(o.payrollPct) / 100, op = 1 + n(o.otherPct) / 100, pay = n(cf.payroll) * pp;
    let bal = n(cf.opening), first = null, minB = Infinity, minW = null;
    const weeks = [];
    for (let i = 0; i < k; i++) {
      const P = W[i].parts || {};
      const ar = i - cd >= 0 ? n((W[i - cd].parts || {}).ar) * cp : 0;
      const bills = i - bd >= 0 ? n((W[i - bd].parts || {}).bills) : 0;
      const ex = (o.extra || []).filter(x => +x.week === i + 1).reduce((a, x) => a + n(x.amount), 0);
      const cin = ar + n(P.rec) + Math.max(ex, 0);
      const cout = bills + n(P.loans) + n(P.pay) * pp + n(P.vat) + n(P.ren) + n(P.other) * op + Math.max(-ex, 0);
      bal += cin - cout;
      const low = bal < pay;
      if (low && first == null) first = i + 1;
      if (bal < minB) { minB = bal; minW = i + 1; }
      weeks.push({ week: W[i].week, in: r2(cin), out: r2(cout), balance: r2(bal), low });
    }
    const sum = (f, from) => W.slice(from).reduce((a, w) => a + f(w.parts || {}), 0);
    return { weeks, payroll: r2(pay), first_low_week: first, min_balance: r2(minB === Infinity ? n(cf.opening) : minB), min_week: minW,
      end: r2(bal), beyond: { collections: r2(sum(p => n(p.ar), Math.max(0, k - cd)) * cp), lost: r2(sum(p => n(p.ar), 0) * (1 - cp)), bills: r2(sum(p => n(p.bills), Math.max(0, k - bd))) } };
  }

  // ---- 2. a plan for a cash shortage, checked week by week ----
  // A week is short when its expected balance is below the payroll level (as in the forecast). Repeat until no week is short:
  // take the earliest short week; bring forward the largest customer payment that would only arrive AFTER it (it lifts every week
  // before its expected week); if none is left, ask to defer the largest supplier bill due ON OR BEFORE it until after the period
  // (it lifts every week from its due week on); if none is left, fund only that week's gap by then (it lifts every week from it)
  // and carry on with the later weeks, so a large bill further on is deferred instead of funded.
  // Every step therefore covers a real gap, and `after` is the lowest balance once the steps are done.
  function cashPlan(cf) {
    const W = cf.weeks || [], k = W.length, pay = n(cf.payroll); if (!k) return null;
    const bal = W.map(w => n(w.balance)), short = () => bal.findIndex(b => b < pay - 0.005);
    let s = short(); if (s < 0) return null;
    const first = s, need = r2(Math.max(...bal.map(b => pay - b)));
    const t0 = Date.parse(W[0].week + 'T00:00:00Z'), wk = d => Math.max(0, Math.min(k, Math.floor((Date.parse(String(d).slice(0, 10) + 'T00:00:00Z') - t0) / 864e5 / 7)));
    const cols = (cf.collections || []).filter(c => n(c.rem) > 0).map(c => Object.assign({}, c, { e: wk(c.expected) }));
    const bills = (cf.bills || []).filter(b => n(b.rem) > 0).map(b => Object.assign({}, b, { u: wk(b.due) }));
    const big = (a, b) => n(b.rem) - n(a.rem) || (String(a.no) < String(b.no) ? -1 : 1), steps = [];
    for (let guard = 0; (s = short()) >= 0 && guard < 500; guard++) {
      const c = cols.filter(x => !x.used && x.e > s).sort(big)[0];
      if (c) { c.used = 1; for (let i = 0; i < Math.min(c.e, k); i++) bal[i] += n(c.rem); steps.push({ kind: 'collect', name: c.name, no: c.no, amount: r2(n(c.rem)), when: c.expected, risk: n(c.risk) }); continue; }
      const b = bills.filter(x => !x.used && x.u <= s).sort(big)[0];
      if (b) { b.used = 1; for (let i = b.u; i < k; i++) bal[i] += n(b.rem); steps.push({ kind: 'defer', name: b.name, no: b.no, amount: r2(n(b.rem)), when: b.due }); continue; }
      const gap = pay - bal[s]; for (let i = s; i < k; i++) bal[i] += gap;
      steps.push({ kind: 'fund', amount: r2(gap), when: W[s].week });
    }
    return { need, week: first + 1, date: W[first].week, steps, after: r2(Math.min(...bal)), funding: r2(steps.filter(x => x.kind === 'fund').reduce((a, x) => a + x.amount, 0)) };
  }

  // ---- 3. profit: break-even, the sales a target profit needs, «what if» on price / volume / costs, and what moves profit most ----
  // From the months that had any activity among the last 12 (pr_profit_base): monthly averages of sales R, cost of goods sold C
  // (moves with volume) and the other expenses F (treated as fixed). Contribution margin ratio = (R − C) ÷ R.
  function profitBase(pb) {
    const ms = ((pb && pb.months) || []).filter(m => n(m.rev) || n(m.cogs) || n(m.opex)), k = ms.length;
    if (!k) return null;
    const R = ms.reduce((a, m) => a + n(m.rev), 0) / k, C = ms.reduce((a, m) => a + n(m.cogs), 0) / k, F = ms.reduce((a, m) => a + n(m.opex), 0) / k;
    const cm = R > 0 ? (R - C) / R : null, profit = R - C - F;
    const be = cm != null && cm > 0 ? F / cm : null;
    // cm is shown rounded (%); cmx keeps the exact ratio for every calculation (a rounded margin shifts the target sales)
    return { months: k, R: r2(R), C: r2(C), F: r2(F), Rx: R, Cx: C, Fx: F, cm: cm == null ? null : Math.round(cm * 10000) / 100, cmx: cm, profit: r2(profit),
      breakeven: be == null ? null : r2(be), safety: be == null || R <= 0 ? null : Math.round((R - be) / R * 1000) / 10 };
  }
  // the monthly sales that give a monthly profit `t` (null when the business loses on every sale)
  function targetSales(b, t) { if (!b || b.cmx == null || b.cmx <= 0) return null; return r2(((b.Fx != null ? b.Fx : b.F) + n(t)) / b.cmx); }
  // o: pricePct, volumePct, cogsPct (cost per unit), opexPct — each a % change
  function profitIf(b, o = {}) {
    if (!b) return null;
    const p = 1 + n(o.pricePct) / 100, v = 1 + n(o.volumePct) / 100, c = 1 + n(o.cogsPct) / 100, f = 1 + n(o.opexPct) / 100;
    const x = k => b[k + 'x'] != null ? b[k + 'x'] : b[k];   // exact figures; rounded only for display
    const R = x('R') * p * v, C = x('C') * v * c, F = x('F') * f;
    return { R: r2(R), C: r2(C), F: r2(F), profit: r2(R - C - F), change: r2(R - C - F - (x('R') - x('C') - x('F'))) };
  }
  // sensitivity: the profit change of a 1% move in each driver, largest effect first (the lecture's «which input matters most»)
  function sensitivity(b) {
    if (!b) return [];
    const R = b.Rx != null ? b.Rx : b.R, C = b.Cx != null ? b.Cx : b.C, F = b.Fx != null ? b.Fx : b.F;
    return [['price', R / 100], ['volume', (R - C) / 100], ['cogs', -C / 100], ['opex', -F / 100]]
      .map(([k, v]) => ({ k, per1: r2(v) })).sort((a, b2) => Math.abs(b2.per1) - Math.abs(a.per1));
  }

  // ---- 4. recommendations from the other forecasts (each with the figure that triggered it) ----
  const stockPlan = (st, days = 30) => (st || []).filter(s => s.days_left != null && +s.days_left <= 14 && n(s.per_day) > 0)
    .sort((a, b) => a.days_left - b.days_left).map(s => ({ code: s.code, name: s.name, unit: s.unit, days_left: +s.days_left, runs_out: s.runs_out, per_day: n(s.per_day),
      qty: Math.max(0, Math.ceil(n(s.per_day) * days - Math.max(0, n(s.on_hand)))), cover: days })).filter(s => s.qty > 0);   // already enough: nothing to order
  const slowPlan = st => (st || []).filter(s => s.slow && n(s.value) > 0).sort((a, b) => n(b.value) - n(a.value)).slice(0, 5)
    .map(s => ({ code: s.code, name: s.name, value: r2(n(s.value)), last_sale: s.last_sale || null }));
  const winBack = bu => (bu || []).filter(b => b.risk === 'high').sort((a, b) => n(b.avg_amount) - n(a.avg_amount)).slice(0, 5)
    .map(b => ({ name: b.name, every: n(b.every_days), last: b.last_date, avg: r2(n(b.avg_amount)) }));
  const creditWatch = cu => (cu || []).filter(c => n(c.risk) >= 60 && n(c.open_amount) > 0).sort((a, b) => n(b.overdue) - n(a.overdue) || n(b.open_amount) - n(a.open_amount)).slice(0, 5)
    .map(c => ({ name: c.name, risk: n(c.risk), open: r2(n(c.open_amount)), overdue: r2(n(c.overdue)), late: n(c.avg_late) }));
  const talks = at => (at || []).filter(a => n(a.score) >= 50).sort((a, b) => n(b.score) - n(a.score)).slice(0, 5).map(a => ({ name: a.name, department: a.department, score: n(a.score), factors: a.factors || [] }));
  const leavePlan = lb => (lb || []).filter(x => n(x.year_end) >= 30).sort((a, b) => n(b.year_end) - n(a.year_end)).slice(0, 5).map(x => ({ name: x.name, year_end: n(x.year_end) }));
  const otPlan = ot => (ot || []).filter(x => x.over).map(x => ({ department: x.department, budget: n(x.budget), projected: n(x.projected) }));
  const projPlan = pj => (pj || []).filter(p => n(p.over_pct) > 0 || n(p.late_days) > 0)
    .sort((a, b) => n(b.over_pct) - n(a.over_pct) || n(b.late_days) - n(a.late_days)).slice(0, 5)
    .map(p => ({ name: p.name, over: n(p.over_pct), late: n(p.late_days), eac: p.eac == null ? null : r2(n(p.eac)), budget: p.budget == null ? null : r2(n(p.budget)) }));

  // ---- 5. Monte Carlo for cash (0176): a range instead of one figure ----
  // risk = pr_cash_risk: every open customer invoice, each customer's past delays, all customers' delays, 13 weekly buckets of other
  // spending. Each run: every open invoice arrives at max(today, due + a delay drawn from that customer's own history — or from all
  // customers' when it has none); other spending each week is one of the 13 real weeks drawn at random; supplier bills, payroll,
  // instalments, VAT, renewals and recurring invoices stay as in the forecast (they are commitments). Seeded, so a result can be repeated.
  function rng(seed) { let a = (seed >>> 0) || 1; return () => { a |= 0; a = a + 0x6D2B79F5 | 0; let t = Math.imul(a ^ a >>> 15, 1 | a); t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t; return ((t ^ t >>> 14) >>> 0) / 4294967296; }; }
  function monteCarlo(cf, risk, o = {}) {
    const W = cf.weeks || [], k = W.length, runs = Math.max(10, Math.round(n(o.runs) || 1000)), R = rng(o.seed == null ? 1 : o.seed), pay = n(cf.payroll);
    if (!k) return null;
    const day = d => Math.floor(Date.parse(String(d).slice(0, 10) + 'T00:00:00Z') / 864e5), t0 = day(W[0].week), today = day((risk && risk.today) || W[0].week);
    const open = (risk && risk.open) || [], all = ((risk && risk.all) || []).map(n), oth = ((risk && risk.other) || []).map(n);
    const pick = arr => arr[Math.floor(R() * arr.length)];
    const fixed = W.map(w => { const p = w.parts || {}; return n(p.rec) - n(p.bills) - n(p.loans) - n(p.pay) - n(p.vat) - n(p.ren); });
    const bals = W.map(() => new Float64Array(runs)); let anyLow = 0;
    for (let r = 0; r < runs; r++) {
      const inw = new Float64Array(k);
      for (const v of open) {
        const ds = ((risk.delays || {})[v.party] || []).map(n), src = ds.length ? ds : all.length ? all : [0];
        const w = Math.floor((Math.max(today, day(v.due) + pick(src)) - t0) / 7);
        if (w >= 0 && w < k) inw[w] += n(v.rem);
      }
      let bal = n(cf.opening), low = false;
      for (let i = 0; i < k; i++) {
        bal += inw[i] + fixed[i] - (oth.length ? pick(oth) : n((W[i].parts || {}).other));
        bals[i][r] = bal; if (bal < pay) low = true;
      }
      if (low) anyLow++;
    }
    const q = (arr, p) => arr[Math.min(arr.length - 1, Math.max(0, Math.floor(p * (arr.length - 1))))];
    const weeks = W.map((w, i) => { const a = Array.from(bals[i]).sort((x, y) => x - y);
      return { week: w.week, p10: r2(q(a, 0.1)), p50: r2(q(a, 0.5)), p90: r2(q(a, 0.9)), low: Math.round(a.filter(x => x < pay).length / runs * 1000) / 10 }; });
    return { runs, weeks, any_low: Math.round(anyLow / runs * 1000) / 10, payroll: r2(pay), first_likely_low: (weeks.findIndex(w => w.low >= 50) + 1) || null };
  }

  // ---- 6. how accurate the forecasts have been (pr_accuracy backtest) ----
  // WAPE = Σ|forecast − actual| ÷ Σ|actual| (robust when a month is near zero); accuracy = 100 − WAPE, never below 0;
  // bias = average of forecast − actual (positive: the method tends to forecast too high).
  function accuracy(rows) {
    const r = (rows || []).filter(x => x.predicted != null && x.actual != null); if (!r.length) return null;
    const err = r.reduce((a, x) => a + Math.abs(n(x.predicted) - n(x.actual)), 0), act = r.reduce((a, x) => a + Math.abs(n(x.actual)), 0);
    const wape = act > 0 ? Math.round(err / act * 1000) / 10 : null;
    return { n: r.length, mae: r2(err / r.length), wape, accuracy: wape == null ? null : Math.max(0, Math.round((100 - wape) * 10) / 10),
      bias: r2(r.reduce((a, x) => a + n(x.predicted) - n(x.actual), 0) / r.length) };
  }
  // collection dates: err = real payment − expected (days; positive = paid later than expected)
  function dateAccuracy(rows) {
    const e = (rows || []).map(x => n(x.err)); if (!e.length) return null;
    const ab = e.map(Math.abs).sort((a, b) => a - b), m = ab.length;
    return { n: m, median: m % 2 ? ab[(m - 1) / 2] : (ab[m / 2 - 1] + ab[m / 2]) / 2, within7: Math.round(ab.filter(x => x <= 7).length / m * 1000) / 10,
      bias: Math.round(e.reduce((a, x) => a + x, 0) / m * 10) / 10 };
  }

  return { cash, cashPlan, monteCarlo, accuracy, dateAccuracy, profitBase, targetSales, profitIf, sensitivity, stockPlan, slowPlan, winBack, creditWatch, talks, leavePlan, otPlan, projPlan, r2 };
})();
if (typeof module !== 'undefined') module.exports = WI;
