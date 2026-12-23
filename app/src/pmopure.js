'use strict';
/* ===== 0326: the project office's arithmetic — pure, no screen code (tests: node app/tests/pmopure_test.js) =====
   feas: a project request's business case. Cost C is spent at the start (year 0); each of `years` years brings benefit − running cost.
     NPV = −C + Σ (B − O) ÷ (1 + r)^t, t = 1…years;  ROI % = ((B − O) × years − C) ÷ C × 100;  simple payback = C ÷ (B − O) years.
     Standard finance formulas (no rate is assumed: the company types its own discount rate).
   pick: requests ranked by score, taken in that order while they fit the budget (one that does not fit is skipped, the next may fit).
   roll: a programme's projects added up; progress weighted by each project's cost budget (else contract value, else equally). ===== */
const PMO = (() => {
  const r2 = x => Math.round((+x || 0) * 100) / 100;
  function feas(x) {
    const C = +x.cost || 0, net = (+x.benefit || 0) - (+x.opex || 0), n = Math.max(0, Math.round(+x.years || 0)), r = (+x.rate || 0) / 100;
    if (!C && !net) return null;
    let npv = -C; for (let t = 1; t <= n; t++) npv += net / Math.pow(1 + r, t);
    return { net: r2(net), npv: r2(npv), roi: C > 0 && n ? r2((net * n - C) / C * 100) : null, payback: net > 0 && C > 0 ? Math.round(C / net * 10) / 10 : null, pays: n > 0 && net > 0 && net * n >= C };
  }
  function pick(rows, budget) {
    const B = +budget || 0; let used = 0;
    return rows.map(x => { const c = +x.cost || 0, fit = B > 0 && used + c <= B + 0.005; if (fit) used += c; return Object.assign({}, x, { fit, used: r2(used) }); });
  }
  const RANK = { none: 0, green: 1, amber: 2, red: 3 };
  function roll(rows, progBudget) {
    const o = { n: rows.length, contract: 0, budget: 0, cost: 0, progress: 0, red: 0, amber: 0, green: 0, none: 0, worst: 'none' };
    let w = 0, wp = 0;
    rows.forEach(x => { o.contract += +x.contract || 0; o.budget += +x.budget || 0; o.cost += +x.cost || 0; const c = x.rag || 'none'; o[c]++; if (RANK[c] > RANK[o.worst]) o.worst = c; });
    const by = o.budget > 0 ? 'budget' : o.contract > 0 ? 'contract' : null;
    rows.forEach(x => { const k = by ? (+x[by] || 0) : 1; w += k; wp += k * Math.min(+x.actual || 0, 100); });
    o.progress = w > 0 ? Math.round(wp / w * 10) / 10 : 0;
    ['contract', 'budget', 'cost'].forEach(k => o[k] = r2(o[k]));
    const PB = +progBudget || 0;
    o.left = PB > 0 ? r2(PB - o.budget) : null;           // programme budget not yet given to a project
    o.over = PB > 0 && o.budget > PB + 0.005;
    return o;
  }
  // the reporting period a date falls in (weekly: Sunday–Saturday; monthly: the calendar month), as ISO dates
  function period(kind, iso) {
    const d = new Date(iso + 'T00:00:00Z'), f = x => x.toISOString().slice(0, 10);
    if (kind === 'weekly') { const s = new Date(d); s.setUTCDate(d.getUTCDate() - d.getUTCDay()); const e = new Date(s); e.setUTCDate(s.getUTCDate() + 6); return { from: f(s), to: f(e) }; }
    const s = new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), 1)), e = new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth() + 1, 0)); return { from: f(s), to: f(e) };
  }
  return { feas, pick, roll, period, RANK };
})();
if (typeof module !== 'undefined') module.exports = PMO;
