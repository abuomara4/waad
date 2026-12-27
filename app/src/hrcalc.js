/* ===== HR calculations shown before the server computes them — pure, no screen code (tests: node app/tests/hrcalc_test.js) =====
   nitSim:  a 12-month Saudization plan from the company's current weighted count (Waad states no Qiwa weight: a Saudi hire counts 1 here,
            a Saudi moved from the half weight to the full one adds the difference the company entered, 0.5 when it entered none).
            Each month: saudi += sh − sx + sw × (1 − halfW); total += sh + fh − sx − fx; pct = saudi ÷ total × 100 (2 decimals, 0 with no staff).
   bonus:   the annual bonus line as bonus_plan_calc (0297) computes it: base × target% × performance% × company% × (months ÷ 12 when prorated),
            0 below the minimum months or without an approved rating when the plan follows a review cycle; rounded to halalas.
   band:    where a basic salary sits in its grade, as merit_apply (0297): ratio to the grade's midpoint below `low` → low, above `high` → high.
   NIT_PHASES / nitRuleOn / nitWeight (0299, same as hr4_nit_official / hr4_nit_rule / hr4_nit_w): the official Nitaqat weight in force on a day.
            Until 24 Apr 2027 decision 61706: wage (basic + housing) ≥ 4,000 = 1, 3,000 to < 4,000 = ½, part-time ½ (wage ≥ 3,000), flexible ⅓.
            Decision 88444 (25 Oct 2026): from 25 Apr 2027 ≥ 5,000 = 1, 4,000 to < 5,000 = ½, part-time ½ (≥ 4,000), flexible 1 and disabled 4
            (wage ≥ 5,000); from 25 Apr 2028 the same with 6,000 / 5,000. Below a category's wage floor the worker counts by the ordinary wage rule.
            Average over 26 weeks (decision 1407). A figure the company entered (its `nit_rules`) wins over the official one.
   hadafPct / hadafMonthly / hadafEligible: HRDF employment support (programme guide Feb 2026): 30% + 10% per factor (female, disabled, small or
            medium company, targeted sector, outside Riyadh/Jeddah/Dammam/Khobar, targeted occupation), never above 50% of the wage nor 3,000 a month;
            wage 4,000–15,000; 24 months.
   tamheerCheck: the Tamheer conditions Waad can see (age ≤ 30, experience ≤ 1 year, 3–6 months, trainees ≤ 10% of Saudi staff). */
const HRC = (() => {
  const r2 = v => Math.round((+v + Number.EPSILON) * 100) / 100;
  function nitSim(cur, months, halfW) {
    const hw = halfW == null || halfW === '' ? 0.5 : +halfW;
    let s = +((cur || {}).saudi_w || 0), t = +((cur || {}).total || 0);
    return (months || []).map(m => {
      const v = k => Math.max(0, +((m || {})[k] || 0));
      s = s + v('sh') - v('sx') + v('sw') * (1 - hw);
      t = t + v('sh') + v('fh') - v('sx') - v('fx');
      if (s < 0) s = 0; if (t < 0) t = 0; if (s > t) s = t;
      return { saudi_w: r2(s), total: r2(t), pct: t > 0 ? r2(s / t * 100) : 0 };
    });
  }
  function bonus(p) {
    const months = +p.months || 0;
    if (months < (+p.minMonths || 0) || p.perf == null) return 0;
    return r2(+p.base * +p.targetPct / 100 * +p.perf / 100 * +p.companyFactor / 100 * (p.prorate ? months / 12 : 1));
  }
  function band(cur, min, max, low, high) {
    if (min == null || max == null || +min + +max === 0) return 'mid';
    const ratio = +cur / ((+min + +max) / 2);
    return ratio < +low ? 'low' : ratio > +high ? 'high' : 'mid';
  }
  const HRSD_NIT = 'https://www.hrsd.gov.sa/knowledge-centre/decisions-and-regulations/ministerial-decisions/778074';
  const NIT_PHASES = [
    { from: null, to: '2027-04-24', ref: '61706', full: 4000, half: 3000, half_w: 0.5, weeks: 26, w: { part_time: 0.5, flexible: 0.333 }, w_min: { part_time: 3000 }, url: HRSD_NIT },
    { from: '2027-04-25', to: '2028-04-24', ref: '88444', full: 5000, half: 4000, half_w: 0.5, weeks: 26, w: { part_time: 0.5, flexible: 1, disabled: 4 }, w_min: { part_time: 4000, flexible: 5000, disabled: 5000 }, url: HRSD_NIT },
    { from: '2028-04-25', to: null, ref: '88444', full: 6000, half: 5000, half_w: 0.5, weeks: 26, w: { part_time: 0.5, flexible: 1, disabled: 4 }, w_min: { part_time: 5000, flexible: 6000, disabled: 6000 }, url: HRSD_NIT }];
  const nitOfficial = day => { const d = String(day || '').slice(0, 10); return NIT_PHASES.filter(p => !p.from || p.from <= d).pop() || NIT_PHASES[0]; };
  const nitNext = day => { const d = String(day || '').slice(0, 10); return NIT_PHASES.find(p => p.from && p.from > d) || null; };
  const has = v => v != null && v !== '';
  function nitRuleOn(day, co) {
    const o = nitOfficial(day), c = co || {};
    return { full: has(c.full) ? +c.full : o.full, half: has(c.half) ? +c.half : o.half, half_w: has(c.half_w) ? +c.half_w : o.half_w, weeks: has(c.weeks) ? +c.weeks : o.weeks,
      w: c.w || {}, t: c.t || {}, ow: o.w, w_min: o.w_min, ref: o.ref, from: o.from, url: o.url };
  }
  function nitWeight(saudi, wage, cat, r) {
    const x = r || nitRuleOn(), wg = +wage || 0;
    if (cat && has((x.w || {})[cat])) return +x.w[cat];
    if (!saudi) return 0;
    if (cat && has((x.ow || {})[cat]) && wg >= +((x.w_min || {})[cat] || 0)) return +x.ow[cat];
    return wg >= x.full ? 1 : wg >= x.half ? x.half_w : 0;
  }
  const HADAF = { base: 30, step: 10, maxPct: 50, cap: 3000, minWage: 4000, maxWage: 15000, months: 24,
    // the fund's announcement of 29 Oct 2026, with decision 88444: new requests from 25 April, running ones from the support of May
    steps: [{ from: '2027-04-25', running: '2027-05-01', min: 5000 }, { from: '2028-04-25', running: '2028-05-01', min: 6000 }] };
  // the lowest wage supported on a day (YYYY-MM-DD) for support that began on `start` (none: a new request)
  const hadafMin = (on, start) => HADAF.steps.reduce((m, s) => on && (start >= s.from ? on >= s.from : on >= (start ? s.running : s.from)) ? s.min : m, HADAF.minWage);
  const HADAF_F = ['female', 'disabled', 'sme', 'sector', 'outside', 'occupation'];
  const hadafPct = f => Math.min(HADAF.maxPct, HADAF.base + HADAF.step * HADAF_F.filter(k => (f || {})[k]).length);
  const hadafMonthly = (wage, pct, cap) => r2(Math.min((+wage || 0) * Math.min(+pct || 0, HADAF.maxPct) / 100, cap == null || cap === '' ? HADAF.cap : +cap));
  const hadafEligible = (wage, on, start) => +wage >= hadafMin(on, start) && +wage <= HADAF.maxWage;
  const TAMHEER = { stipend: 3000, minMonths: 3, maxMonths: 6, maxAge: 30, maxExp: 1, maxShare: 10 };
  function tamheerCheck(p) {   // the conditions not met, as keys
    const x = p || {}, out = [];
    if (has(x.age) && +x.age > TAMHEER.maxAge) out.push('age');
    if (has(x.expYears) && +x.expYears > TAMHEER.maxExp) out.push('experience');
    if (has(x.months) && (+x.months < TAMHEER.minMonths || +x.months > TAMHEER.maxMonths)) out.push('months');
    if (has(x.trainees) && has(x.saudis) && +x.trainees > +x.saudis * TAMHEER.maxShare / 100) out.push('share');
    return out;
  }
  // the day before the same date n months later (a 24-month period from 2027-01-01 ends 2028-12-31)
  function addMonths(day, n) {
    const [y, m, d] = String(day).slice(0, 10).split('-').map(Number), t = new Date(Date.UTC(y, m - 1 + n, 1)), last = new Date(Date.UTC(t.getUTCFullYear(), t.getUTCMonth() + 1, 0)).getUTCDate();
    t.setUTCDate(Math.min(d, last)); t.setUTCDate(t.getUTCDate() - 1); return t.toISOString().slice(0, 10);
  }
  // salary files: which bank file each payroll line goes to. tpls = [{bank, codes: ['80', …]}]; codes = the staff banks (digits 5–6 of
  // the IBAN) one file serves, empty = whatever no other file names. Lines no file takes come back with tpl null.
  function bankSplit(rows, tpls) {
    const T = tpls || [], own = b => T.findIndex(t => (t.codes || []).includes(b)), rest = T.findIndex(t => !(t.codes || []).length), out = new Map();
    (rows || []).forEach(r => { const i = own(r.bank || ''), k = i >= 0 ? i : rest; if (!out.has(k)) out.set(k, []); out.get(k).push(r); });
    return [...out.entries()].sort((a, b) => (a[0] < 0) - (b[0] < 0) || a[0] - b[0]).map(([k, xs]) => ({ tpl: k < 0 ? null : T[k], i: k, rows: xs, total: r2(xs.reduce((s, x) => s + (+x.net || 0), 0)) }));
  }
  // one group per establishment (Mudad number); staff without one come first under null
  function estSplit(rows) { const m = new Map(); (rows || []).forEach(r => { const k = r.est || null; if (!m.has(k)) m.set(k, []); m.get(k).push(r); }); return [...m.entries()].sort((a, b) => (a[0] ? 1 : 0) - (b[0] ? 1 : 0)).map(([est, xs]) => ({ est, rows: xs })); }
  // additions and removals of insured members between two days
  const insMoves = (mem, from, to) => ({ add: (mem || []).filter(m => m.start_date >= from && m.start_date <= to && !(m.end_date && m.end_date < m.start_date)), del: (mem || []).filter(m => m.end_date && m.end_date >= from && m.end_date <= to && m.status !== 'active') });
  return { bankSplit, estSplit, insMoves, nitSim, bonus, band, r2, NIT_PHASES, nitOfficial, nitNext, nitRuleOn, nitWeight, HADAF, HADAF_F, hadafPct, hadafMonthly, hadafMin, hadafEligible, TAMHEER, tamheerCheck, addMonths };
})();
if (typeof module !== 'undefined') module.exports = HRC;
