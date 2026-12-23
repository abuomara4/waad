/* ===== 0333 reports «غير موجودة» part A — pure logic, no screen code (tests: node app/tests/rptn_test.js) =====
   num:       the number a table cell shows (riyal sign, thousands commas, %, Arabic-Indic digits, a minus or a trailing −), else null.
   cmp:       the order of two cells when a column is sorted: numbers as numbers, dates (YYYY-MM[-DD]) as dates, empty cells («—») last,
              text in Arabic order.
   costTotal: one employee's fully loaded cost (payroll, GOSI, end-of-service accrual, medical, iqama, work permit, other fees, tickets).
   costGroup: the employees' costs summed per department (or per branch), with the average monthly cost of a head (days worked ÷ 30.4375).
   kpiState:  a target against its figure: met / on track / behind / off. A flow (sales, expenses…) is judged against the share of the
              period gone (pace); a level (headcount, cash…) or a rate against the target itself, with the warning line when one is set. */
const RNP = (() => {
  const r2 = x => Math.round((+x || 0) * 100) / 100;
  const AR = '٠١٢٣٤٥٦٧٨٩', FA = '۰۱۲۳۴۵۶۷۸۹';
  const digits = s => String(s).replace(/[٠-٩]/g, d => AR.indexOf(d)).replace(/[۰-۹]/g, d => FA.indexOf(d)).replace(/٫/g, '.').replace(/٬/g, ',');
  function num(s) {
    if (s == null) return null;
    let t = digits(s).replace(/[\u2066-\u2069\u200e\u200f\u00a0\s]/g, '');
    if (!/\d/.test(t) || /^\d{4}-\d{2}(-\d{2})?/.test(t)) return null;
    const neg = /^[-−(]|[-−]$|\)$/.test(t.replace(/[^\d.,\-−()]/g, ''));
    t = t.replace(/[^\d.]/g, '');
    if (!t || (t.match(/\./g) || []).length > 1) return null;
    const v = parseFloat(t); return isFinite(v) ? (neg ? -v : v) : null;
  }
  const blank = s => s == null || /^[\s—–\-]*$/.test(String(s));
  function cmp(a, b) {
    const ea = blank(a), eb = blank(b); if (ea || eb) return ea === eb ? 0 : ea ? 1 : -1;
    const da = /^\d{4}-\d{2}(-\d{2})?/.test(String(a).trim()), db = /^\d{4}-\d{2}(-\d{2})?/.test(String(b).trim());
    if (da && db) return String(a).trim() < String(b).trim() ? -1 : String(a).trim() > String(b).trim() ? 1 : 0;
    const na = num(a), nb = num(b);
    if (na != null && nb != null) return na - nb;
    if (na != null) return -1; if (nb != null) return 1;
    return String(a).trim().localeCompare(String(b).trim(), 'ar');
  }
  const PARTS = ['pay', 'gosi', 'eos', 'med', 'iqama', 'wp', 'fees', 'tickets'];
  const costTotal = r => r2(PARTS.reduce((a, k) => a + (+r[k] || 0), 0));
  function costGroup(rows, by = 'dept') {
    const m = new Map();
    for (const r of rows || []) {
      const k = (by === 'branch' ? r.branch : r.dept) || '';
      const g = m.get(k) || Object.assign({ key: k, n: 0, days: 0, total: 0 }, Object.fromEntries(PARTS.map(p => [p, 0])));
      g.n++; g.days += +r.days || 0; PARTS.forEach(p => g[p] = r2(g[p] + (+r[p] || 0))); g.total = r2(g.total + costTotal(r)); m.set(k, g);
    }
    return [...m.values()].map(g => Object.assign(g, { monthly: g.days ? r2(g.total / (g.days / 30.4375)) : 0 })).sort((a, b) => b.total - a.total);
  }
  const FLOW = ['d_sales', 'd_net_sales', 'd_profit', 'd_collections', 'd_expenses', 'd_purchases', 'd_payroll', 'd_new_hires'];
  const days = (a, b) => Math.round((Date.parse(b + 'T12:00:00Z') - Date.parse(a + 'T12:00:00Z')) / 864e5);
  function kpiState(k, today) {
    const a = k.actual == null ? null : +k.actual, t = +k.target, below = k.direction === 'below';
    if (a == null || !isFinite(t)) return { state: 'none', pct: null, expected: null, elapsed: null };
    const flow = FLOW.includes(k.metric) && k.from && k.end;
    const elapsed = flow ? Math.max(0, Math.min(1, (days(k.from, today) + 1) / (days(k.from, k.end) + 1))) : 1;
    const expected = flow ? r2(t * elapsed) : t;
    const pct = t ? Math.round((below ? (a ? t / a : 1) : a / t) * 1000) / 10 : null;
    let state;
    if (!below) state = a >= t ? 'met' : flow ? (a >= expected ? 'on_track' : 'behind') : (k.warn != null && a >= +k.warn ? 'behind' : 'off');
    else state = flow ? (a > t ? 'off' : a <= expected ? 'on_track' : 'behind') : (a <= t ? 'met' : k.warn != null && a <= +k.warn ? 'behind' : 'off');
    if (flow && elapsed >= 1 && state === 'on_track') state = 'met';
    return { state, pct, expected, elapsed: Math.round(elapsed * 1000) / 10 };
  }
  return { num, cmp, costTotal, costGroup, kpiState, FLOW, PARTS };
})();
if (typeof module !== 'undefined') module.exports = RNP;
