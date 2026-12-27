'use strict';
/* ===== 0385 pure parts of the department's work (app/tests/deptwork_test.js): the period chosen on the screens and the start of a task's period ===== */
const DWP = (() => {
  const iso = d => d.toISOString().slice(0, 10), at = s => new Date(s + 'T00:00:00Z'), plus = (s, n) => { const d = at(s); d.setUTCDate(d.getUTCDate() + n); return iso(d); };
  // [first day, last day] of the week (Sunday to Saturday, as the reports), month, quarter or year that holds the day
  function span(kind, day) {
    const d = at(day), y = d.getUTCFullYear(), m = d.getUTCMonth();
    if (kind === 'week') { const a = plus(day, -d.getUTCDay()); return [a, plus(a, 6)]; }
    if (kind === 'quarter') { const q = m - m % 3; return [iso(new Date(Date.UTC(y, q, 1))), iso(new Date(Date.UTC(y, q + 3, 0)))]; }
    if (kind === 'year') return [y + '-01-01', y + '-12-31'];
    if (kind === 'day') return [day, day];
    return [iso(new Date(Date.UTC(y, m, 1))), iso(new Date(Date.UTC(y, m + 1, 0)))];
  }
  // the first day of the period after the one that holds the day
  const next = (kind, day) => plus(span(kind, day)[1], 1);
  // the last seven days a log may be about, today first
  const days = day => Array.from({ length: 8 }, (_, i) => plus(day, -i));
  // a week's log starts at most seven days back: last week can be written about on Sunday only; else null
  const lastWeek = day => { const a = plus(span('week', day)[0], -7); return a >= plus(day, -7) ? a : null; };
  // the percentage a number makes of its target, as the database counts it
  const pct = (val, target) => +target > 0 && +val >= 0 ? Math.min(100, Math.floor(+val * 100 / +target)) : null;
  return { span, next, days, lastWeek, pct, plus };
})();
if (typeof module !== 'undefined') module.exports = DWP;
