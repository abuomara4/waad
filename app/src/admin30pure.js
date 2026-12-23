/* ===== 0330: administrative services group B — pure figures, no screen code (tests: node app/tests/admin30pure_test.js) =====
   utilCompare: utility bills of a year month by month per site, kind and meter, against the month before and the same month of the
   year before; a jump of at least `pct` % (the screen's choice, 20 by default) in consumption, or in the amount when no consumption
   was entered, is flagged.
   fineStage: where a traffic fine stands (who bears it, the employee's written agreement — Labor Law Art. 92 — and payment).
   lanes: a day's trips of one vehicle or driver laid in rows so that overlapping trips never share a row (the schedule board).
   riyadh: a timestamp shown in Saudi time (UTC+3, no daylight saving). ===== */
const ADM30 = (() => {
  const n = v => (v === null || v === undefined || v === '' || isNaN(+v)) ? null : +v;
  const chg = (a, b) => (a === null || b === null || b === 0) ? null : Math.round((a - b) * 1000 / b) / 10;
  function utilCompare(rows, year, pct) {
    const lim = n(pct) === null ? 20 : +pct, groups = new Map();
    (rows || []).forEach(r => {
      const k = [r.site, r.kind, r.account || ''].join('|');
      if (!groups.has(k)) groups.set(k, { key: k, site: r.site, site_name: r.site_name, kind: r.kind, account: r.account || '', unit: null, by: {} });
      const g = groups.get(k), p = String(r.period).slice(0, 7);
      g.by[p] = { amount: n(r.amount) || 0, cons: n(r.consumption) };
      if (r.unit) g.unit = r.unit;
    });
    const ym = (y, m) => y + '-' + String(m).padStart(2, '0');
    return [...groups.values()].map(g => {
      let total = 0, prevTotal = 0, cons = 0, prevCons = 0, spikes = 0;
      const months = [];
      for (let m = 1; m <= 12; m++) {
        const cur = g.by[ym(year, m)], prev = m === 1 ? g.by[ym(year - 1, 12)] : g.by[ym(year, m - 1)], ly = g.by[ym(year - 1, m)];
        if (ly) { prevTotal += ly.amount; prevCons += ly.cons || 0; }
        if (!cur) { months.push({ m, amount: null, cons: null, mom: null, yoy: null, spike: false }); continue; }
        total += cur.amount; cons += cur.cons || 0;
        const useC = cur.cons !== null;
        const v = useC ? cur.cons : cur.amount, pv = prev ? (useC ? prev.cons : prev.amount) : null, lv = ly ? (useC ? ly.cons : ly.amount) : null;
        const mom = chg(v, pv), yoy = chg(v, lv), spike = (mom !== null && mom >= lim) || (yoy !== null && yoy >= lim);
        if (spike) spikes++;
        months.push({ m, amount: cur.amount, cons: cur.cons, mom, yoy, spike, on: useC ? 'cons' : 'amount' });
      }
      return { key: g.key, site: g.site, site_name: g.site_name, kind: g.kind, account: g.account, unit: g.unit, months,
        total: Math.round(total * 100) / 100, prevTotal: Math.round(prevTotal * 100) / 100, cons: Math.round(cons * 1000) / 1000, prevCons: Math.round(prevCons * 1000) / 1000,
        yoy: chg(total, prevTotal), spikes };
    }).sort((a, b) => String(a.site_name).localeCompare(String(b.site_name)) || a.kind.localeCompare(b.kind) || a.account.localeCompare(b.account));
  }
  // open → (company: unpaid → paid) | (employee: waiting → agreed → deducting | objected) ; void
  function fineStage(f) {
    if (!f) return 'open';
    if (f.status === 'void') return 'void';
    if (f.status !== 'decided') return 'open';
    if (f.bearer === 'company') return f.paid_on ? 'paid' : 'company';
    if (f.emp_answer === 'objected') return 'objected';
    if (f.emp_answer === 'agreed') return f.loan_request ? 'deducting' : 'agreed';
    return 'waiting';
  }
  // trips [{start, end}] (ISO strings or ms) → rows: each trip goes to the first row whose last trip ended before it starts
  function lanes(trips) {
    const t = v => typeof v === 'number' ? v : Date.parse(v);
    const rows = [];
    [...(trips || [])].sort((a, b) => t(a.start) - t(b.start)).forEach(x => {
      const s = t(x.start), e = t(x.end);
      let r = rows.find(row => row.end <= s);
      if (!r) { r = { end: -Infinity, items: [] }; rows.push(r); }
      r.items.push(x); r.end = Math.max(r.end, e);
    });
    return rows.map(r => r.items);
  }
  const riyadh = ts => { if (!ts) return ''; const d = new Date(typeof ts === 'number' ? ts : Date.parse(ts)); if (isNaN(d)) return '';
    return new Date(d.getTime() + 3 * 3600e3).toISOString().slice(0, 16).replace('T', ' '); };
  // a datetime-local value typed in Saudi time → an ISO instant
  const fromRiyadh = v => { if (!v) return null; const m = String(v).match(/^(\d{4}-\d{2}-\d{2})[T ](\d{2}:\d{2})/); if (!m) return null; return new Date(m[1] + 'T' + m[2] + ':00+03:00').toISOString(); };
  return { utilCompare, fineStage, lanes, riyadh, fromRiyadh, chg };
})();
if (typeof module !== 'undefined') module.exports = ADM30;
