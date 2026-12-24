/* ===== 0322 «غير موجودة» HR part B — pure logic, no screen code (tests: node app/tests/hrnb_test.js) =====
   months:   whole months from one day to another, as Postgres age() counts them (a day of the month not reached = one month less).
   vestAt:   units vested on a day (same as SQL lti_vest_at): nothing before the cliff, then the months served in whole steps of `every`,
             everything at the end of the vesting period; whole units for shares/options/RSU, two decimals for cash and phantom plans.
   schedule: the grant's tranches (date, units, running total) from the same rule.
   risk:     a 5×5 likelihood × severity score and its band, the bands of the company's risk register (extras7 / grc): ≥15 critical,
             ≥10 high, ≥5 medium, else low. A company rule, not a legal one. hseMax: the highest initial and residual score of an assessment.
   calWeeks: the weeks of a month for a calendar grid (Saturday first, the Saudi working week).
   inspScore: answered / passed / failed items of an inspection and the pass share. */
const HNB = (() => {
  const r2 = x => Math.round((+x || 0) * 100) / 100;
  const ymd = s => String(s).slice(0, 10).split('-').map(Number);
  const months = (from, to) => { const [y1, m1, d1] = ymd(from), [y2, m2, d2] = ymd(to); return (y2 - y1) * 12 + (m2 - m1) - (d2 < d1 ? 1 : 0); };
  const addMonths = (d, n) => { const [y, m, dd] = ymd(d), t = new Date(Date.UTC(y, m - 1 + n, 1)), last = new Date(Date.UTC(t.getUTCFullYear(), t.getUTCMonth() + 1, 0)).getUTCDate();
    t.setUTCDate(Math.min(dd, last)); return t.toISOString().slice(0, 10); };
  const whole = kind => kind !== 'cash' && kind !== 'phantom';
  function vestAt(units, grant, vest, cliff, every, day, isWhole) {
    if (!day || String(day) < String(grant)) return 0;
    const mo = months(grant, day);
    if (mo < cliff) return 0;
    if (mo >= vest) return +units;
    const v = units * (Math.floor(mo / every) * every) / vest;
    return isWhole ? Math.floor(v + 1e-9) : r2(v);
  }
  function schedule(g) {
    const at = new Set([g.cliff_months, g.vest_months]);
    for (let m = g.every_months; m < g.vest_months; m += g.every_months) at.add(m);
    let prev = 0; const out = [];
    [...at].filter(m => m > 0 || g.vest_months === 0).sort((a, b) => a - b).forEach(m => {
      const on = addMonths(g.grant_date, m), v = vestAt(g.units, g.grant_date, g.vest_months, g.cliff_months, g.every_months, on, whole(g.kind));
      if (v > prev) { out.push({ on, units: r2(v - prev), cum: v }); prev = v; } });
    return out;
  }
  const risk = s => s >= 15 ? ['حرج', 'bad'] : s >= 10 ? ['عالٍ', 'bad'] : s >= 5 ? ['متوسط', 'wait'] : ['منخفض', 'ok'];
  const score = (h, res) => res && h.l2 && h.s2 ? h.l2 * h.s2 : (h.l || 0) * (h.s || 0);
  const hseMax = hz => (hz || []).reduce((a, h) => ({ init: Math.max(a.init, score(h, false)), res: Math.max(a.res, score(h, true)), open: a.open + (h.more && !h.done ? 1 : 0) }), { init: 0, res: 0, open: 0 });
  function calWeeks(y, m) {
    const first = new Date(Date.UTC(y, m - 1, 1)), days = new Date(Date.UTC(y, m, 0)).getUTCDate(), lead = (first.getUTCDay() + 1) % 7;   // Saturday = 0
    const cells = []; for (let i = 0; i < lead; i++) cells.push(null);
    for (let d = 1; d <= days; d++) cells.push(`${y}-${String(m).padStart(2, '0')}-${String(d).padStart(2, '0')}`);
    while (cells.length % 7) cells.push(null);
    const w = []; for (let i = 0; i < cells.length; i += 7) w.push(cells.slice(i, i + 7)); return w;
  }
  const inspScore = res => { const a = (res || []).filter(x => x.ok === true || x.ok === false), y = a.filter(x => x.ok === true).length;
    return { items: (res || []).length, answered: a.length, ok: y, fail: a.length - y, pct: a.length ? Math.round(y * 100 / a.length) : 0 }; };
  // garnish: the most that may be taken from a month's wage for debts under a court order, maintenance first.
  //   Enforcement Law Art. 26 (Umm Al-Qura 2026-05-01, in force 2026-10-28): half the total wage for maintenance, a third for other debts; both together:
  //   half for maintenance and a third of the other half for the rest. Labor Law Art. 92(6): a quarter a month unless the judgment says otherwise.
  const garnish = (wage, ali, oth, stated) => { const g = Math.max(+wage || 0, 0), a = Math.max(+ali || 0, 0), o = Math.max(+oth || 0, 0), f2 = x => Math.floor(x * 100 + 1e-6) / 100;
    const capA = f2(g / 2), capO = f2(a > 0 ? g / 6 : g / 3), q = f2(g / 4);
    let ta = Math.min(a, capA), to = Math.min(o, capO);
    if (!stated) { ta = Math.min(ta, q); to = Math.min(to, f2(q - ta)); }
    return { capA, capO, quarter: q, alimony: r2(ta), other: r2(to), total: r2(ta + to), left: r2(g - ta - to), short: r2(a + o - ta - to), overHalf: ta + to > g / 2 + 0.004 }; };
  // nitCaps: decision 88444 (from 25 Apr 2027): disabled Saudis over 10% of the Saudis count as any other Saudi, trainee students over 4% count zero; the first one always counts
  const nitCaps = (saudis, disabled, students) => { const lim = p => Math.max(Math.floor((+saudis || 0) * p + 1e-9), 1);
    return { disMax: lim(0.10), disOver: Math.max((+disabled || 0) - lim(0.10), 0), stuMax: lim(0.04), stuOver: Math.max((+students || 0) - lim(0.04), 0) }; };
  return { garnish, nitCaps, months, addMonths, vestAt, schedule, risk, score, hseMax, calWeeks, inspScore, whole, r2 };
})();
if (typeof module !== 'undefined') module.exports = HNB;
