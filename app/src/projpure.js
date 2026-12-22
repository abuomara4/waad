/* ===== 0309: the portfolio's colours — pure, no screen code (tests: node app/tests/projpure_test.js) =====
   For each project: time, cost and scope as green / amber / red (or none when there is nothing to judge), and the worst of them.
   Thresholds are the company's (percentage points, «proj_settings»: amber 5, red 10 by default):
     time: planned % − actual % (a project past its due date and not finished is red; a finished one is green)
     cost: (actual cost − budget × actual % ÷ 100) ÷ budget × 100, i.e. spending ahead of progress; over the whole budget is red
     scope: the colour the project manager sets; change orders waiting for a decision make it at least amber. ===== */
const PRG = (() => {
  const RANK = { none: 0, green: 1, amber: 2, red: 3 };
  const lvl = (v, a, r) => v >= r ? 'red' : v >= a ? 'amber' : 'green';
  function rag(x, cfg, todayS) {
    const a = +((cfg || {}).amber ?? 5), r = +((cfg || {}).red ?? 10), act = +(x.actual || 0), pl = x.planned == null ? null : +x.planned;
    let time = 'none';
    if (x.status === 'done' || act >= 100) time = 'green';
    else if (x.due && todayS && x.due < todayS && x.status === 'active') time = 'red';
    else if (pl != null) time = lvl(pl - act, a, r);
    let cost = 'none'; const B = +(x.budget || 0), C = +(x.cost || 0);
    if (B > 0) cost = C > B + 0.005 ? 'red' : lvl((C - B * Math.min(act, 100) / 100) / B * 100, a, r);
    let scope = ['green', 'amber', 'red'].includes(x.scope) ? x.scope : 'none';
    if ((+x.open_cos || 0) > 0 && RANK[scope] < RANK.amber) scope = 'amber';
    const overall = [time, cost, scope].reduce((m, c) => RANK[c] > RANK[m] ? c : m, 'none');
    return { time, cost, scope, overall };
  }
  // group rows by a key and count the colours of each group
  function groups(rows, key) {
    const out = {};
    rows.forEach(x => { const k = x[key] || ''; const g = out[k] = out[k] || { n: 0, red: 0, amber: 0, green: 0, none: 0, contract: 0, cost: 0 }; g.n++; g[x.rag.overall]++; g.contract += +(x.contract || 0); g.cost += +(x.cost || 0); });
    return out;
  }
  return { rag, groups, RANK };
})();
if (typeof module !== 'undefined') module.exports = PRG;
