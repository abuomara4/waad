/* ===== critical path (CPM) for project tasks — pure, no screen code (tests: node app/tests/cpm_test.js) =====
   tasks: [{ id, dur (days ≥ 0), deps: [ids of tasks that must finish first], links?: { id: { t: 'FS'|'SS'|'FF'|'SF', lag: days } } }]
   A link without a type is finish-to-start with no lag (the only kind before 0309). For a task S after P with lag L:
     FS: S starts ≥ P finishes + L     SS: S starts ≥ P starts + L     FF: S finishes ≥ P finishes + L     SF: S finishes ≥ P starts + L
   A negative lag is a lead (overlap). No task starts before day 0.
   Forward pass: earliest start = the latest bound its predecessors set (0 with none), earliest finish = start + duration.
   Backward pass: latest finish = the earliest bound its successors set (the project's end with none), latest start = finish − duration.
   Slack = latest start − earliest start; the critical path is every task with no slack (a delay there delays the whole project).
   Dates: calendar days by default; with a calendar { days: [working weekdays 0–6], off: ['yyyy-mm-dd' holidays] } the day numbers count
   working days only (0309). ===== */
const CPM = (() => {
  const TYPES = ['FS', 'SS', 'FF', 'SF'];
  const link = (t, d) => { const l = (t.links || {})[d] || {}; return { t: TYPES.includes(l.t) ? l.t : 'FS', lag: Math.round(+l.lag || 0) }; };
  function run(tasks) {
    const by = new Map(tasks.map(t => [t.id, { id: t.id, dur: Math.max(0, +t.dur || 0), deps: (t.deps || []).filter(d => d !== t.id), links: t.links || {} }]));
    for (const t of by.values()) t.deps = t.deps.filter(d => by.has(d));   // a link to a task outside the list is ignored
    const succ = new Map([...by.keys()].map(k => [k, []]));
    const indeg = new Map([...by.keys()].map(k => [k, 0]));
    for (const t of by.values()) for (const d of t.deps) { succ.get(d).push(t.id); indeg.set(t.id, indeg.get(t.id) + 1); }
    const order = [], q = [...by.keys()].filter(k => indeg.get(k) === 0);
    while (q.length) { const k = q.shift(); order.push(k); for (const s of succ.get(k)) { indeg.set(s, indeg.get(s) - 1); if (indeg.get(s) === 0) q.push(s); } }
    if (order.length !== by.size) throw new Error('cycle');
    const es = {}, ef = {}, ls = {}, lf = {}, slack = {};
    // the earliest start task s may have because of predecessor p
    const fwd = (s, p) => { const l = link(s, p.id); return l.t === 'FS' ? ef[p.id] + l.lag : l.t === 'SS' ? es[p.id] + l.lag : l.t === 'FF' ? ef[p.id] + l.lag - s.dur : es[p.id] + l.lag - s.dur; };
    for (const k of order) { const t = by.get(k); es[k] = Math.max(0, ...t.deps.map(d => fwd(t, by.get(d)))); ef[k] = es[k] + t.dur; }
    const total = order.length ? Math.max(...order.map(k => ef[k])) : 0;
    // the latest finish predecessor p may have because of successor s
    const bwd = (p, s) => { const l = link(s, p.id); return l.t === 'FS' ? ls[s.id] - l.lag : l.t === 'SS' ? ls[s.id] - l.lag + p.dur : l.t === 'FF' ? lf[s.id] - l.lag : lf[s.id] - l.lag + p.dur; };
    for (const k of [...order].reverse()) { const t = by.get(k), ss = succ.get(k); lf[k] = ss.length ? Math.min(total, ...ss.map(s => bwd(t, by.get(s)))) : total; ls[k] = lf[k] - t.dur; slack[k] = ls[k] - es[k]; }
    const critical = order.filter(k => slack[k] === 0);
    return { order, es, ef, ls, lf, slack, critical, total };
  }
  const addD = (s, n) => { const d = new Date(s + 'T12:00:00Z'); d.setUTCDate(d.getUTCDate() + n); return d.toISOString().slice(0, 10); };
  // the n-th working day (0 = the first working day on or after start) of a calendar; without a calendar, start + n
  function workDay(start, n, cal) {
    if (!cal || !(cal.days || []).length) return addD(start, n);
    const days = new Set(cal.days), off = new Set(cal.off || []), on = new Set(cal.on || []), ok = d => on.has(d) || (days.has(new Date(d + 'T12:00:00Z').getUTCDay()) && !off.has(d));   // 0334: on = extra working days of the project
    let d = start, i = 0; while (!ok(d) && i++ < 400) d = addD(d, 1);
    for (let k = 0; k < n; k++) { d = addD(d, 1); let g = 0; while (!ok(d) && g++ < 400) d = addD(d, 1); }
    return d;
  }
  // calendar dates from a start date (yyyy-mm-dd): a task with earliest start 0 and 3 days runs start … start + 2
  function dates(res, start, tasks, cal) {
    const out = {};
    for (const t of tasks) { const dur = Math.max(0, +t.dur || 0); out[t.id] = { start: workDay(start, res.es[t.id], cal), end: workDay(start, res.es[t.id] + Math.max(dur, 1) - 1, cal), late_start: workDay(start, res.ls[t.id], cal) }; }
    return out;
  }
  // the project's last day
  const finish = (res, start, cal) => workDay(start, Math.max(res.total, 1) - 1, cal);
  return { run, dates, addD, workDay, finish, TYPES };
})();
if (typeof module !== 'undefined') module.exports = CPM;
