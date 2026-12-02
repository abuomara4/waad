/* ===== critical path (CPM) for project tasks — pure, no screen code (tests: node app/tests/cpm_test.js) =====
   tasks: [{ id, dur (days ≥ 0), deps: [ids of tasks that must finish first] }]
   Forward pass: earliest start = latest earliest-finish of its predecessors (0 with none), earliest finish = start + duration.
   Backward pass: latest finish = earliest latest-start of its successors (the project's end with none), latest start = finish − duration.
   Slack = latest start − earliest start; the critical path is every task with no slack (a delay there delays the whole project). */
const CPM = (() => {
  function run(tasks) {
    const by = new Map(tasks.map(t => [t.id, { id: t.id, dur: Math.max(0, +t.dur || 0), deps: (t.deps || []).filter(d => d !== t.id) }]));
    for (const t of by.values()) t.deps = t.deps.filter(d => by.has(d));   // a link to a task outside the list is ignored
    const succ = new Map([...by.keys()].map(k => [k, []]));
    const indeg = new Map([...by.keys()].map(k => [k, 0]));
    for (const t of by.values()) for (const d of t.deps) { succ.get(d).push(t.id); indeg.set(t.id, indeg.get(t.id) + 1); }
    const order = [], q = [...by.keys()].filter(k => indeg.get(k) === 0);
    while (q.length) { const k = q.shift(); order.push(k); for (const s of succ.get(k)) { indeg.set(s, indeg.get(s) - 1); if (indeg.get(s) === 0) q.push(s); } }
    if (order.length !== by.size) throw new Error('cycle');
    const es = {}, ef = {}, ls = {}, lf = {}, slack = {};
    for (const k of order) { const t = by.get(k); es[k] = t.deps.length ? Math.max(...t.deps.map(d => ef[d])) : 0; ef[k] = es[k] + t.dur; }
    const total = order.length ? Math.max(...order.map(k => ef[k])) : 0;
    for (const k of [...order].reverse()) { const t = by.get(k), ss = succ.get(k); lf[k] = ss.length ? Math.min(...ss.map(s => ls[s])) : total; ls[k] = lf[k] - t.dur; slack[k] = ls[k] - es[k]; }
    const critical = order.filter(k => slack[k] === 0);
    return { order, es, ef, ls, lf, slack, critical, total };
  }
  // calendar dates from a start date (yyyy-mm-dd): a task with earliest start 0 and 3 days runs start … start + 2
  const addD = (s, n) => { const d = new Date(s + 'T12:00:00Z'); d.setUTCDate(d.getUTCDate() + n); return d.toISOString().slice(0, 10); };
  function dates(res, start, tasks) {
    const out = {};
    for (const t of tasks) { const dur = Math.max(0, +t.dur || 0); out[t.id] = { start: addD(start, res.es[t.id]), end: addD(start, res.es[t.id] + Math.max(dur, 1) - 1), late_start: addD(start, res.ls[t.id]) }; }
    return out;
  }
  return { run, dates, addD };
})();
if (typeof module !== 'undefined') module.exports = CPM;
