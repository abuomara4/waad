/* ===== HR calculations shown before the server computes them — pure, no screen code (tests: node app/tests/hrcalc_test.js) =====
   nitSim:  a 12-month Saudization plan from the company's current weighted count (Waad states no Qiwa weight: a Saudi hire counts 1 here,
            a Saudi moved from the half weight to the full one adds the difference the company entered, 0.5 when it entered none).
            Each month: saudi += sh − sx + sw × (1 − halfW); total += sh + fh − sx − fx; pct = saudi ÷ total × 100 (2 decimals, 0 with no staff).
   bonus:   the annual bonus line as bonus_plan_calc (0297) computes it: base × target% × performance% × company% × (months ÷ 12 when prorated),
            0 below the minimum months or without an approved rating when the plan follows a review cycle; rounded to halalas.
   band:    where a basic salary sits in its grade, as merit_apply (0297): ratio to the grade's midpoint below `low` → low, above `high` → high. */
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
  return { nitSim, bonus, band, r2 };
})();
if (typeof module !== 'undefined') module.exports = HRC;
