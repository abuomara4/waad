/* ===== 0319 «غير موجودة» HR part A — pure logic, no screen code (tests: node app/tests/hrna_test.js) =====
   orgDiff:   compares two org structures (a dated copy or the structure in force `a`, a restructuring draft `b`) and the draft's vacancies:
              headcount and monthly cost before/after (the cost of a row marked `out` leaves, vacancies add n × cost), people who change manager
              or department, title or cost, who leave, who joined since the copy, per-department figures, and the managers' span and depth.
   geoFlags:  in-device signs on a location fix at the punch (never proof, HR reviews them): a fix older than 2 minutes although a fresh one
              was asked for, both coordinates with 4 decimals or fewer, an accuracy of 1 m or better, a speed over 300 km/h.
   faceFlags: what a face count from the browser's own detector means: none or several faces. Unknown (no detector) = no sign.
   attGroup:  the monthly attendance rows summed by branch, by department or by both. */
const HNA = (() => {
  const r2 = x => Math.round((+x || 0) * 100) / 100;
  const live = rows => (rows || []).filter(r => !r.out);
  const tree = rows => {
    const by = new Map(rows.map(r => [r.id, r])), kids = new Map();
    rows.forEach(r => { if (r.mgr && by.has(r.mgr)) kids.set(r.mgr, (kids.get(r.mgr) || 0) + 1); });
    let depth = 0;
    for (const r of rows) { let d = 1, cur = r, seen = new Set([r.id]);
      while (cur.mgr && by.has(cur.mgr) && !seen.has(cur.mgr)) { seen.add(cur.mgr); cur = by.get(cur.mgr); d++; }
      if (d > depth) depth = d; }
    const n = kids.size, tot = [...kids.values()].reduce((a, b) => a + b, 0);
    return { managers: n, span: n ? r2(tot / n) : 0, depth: rows.length ? depth : 0 };
  };
  function orgDiff(a, b, vac) {
    const A = live(a), B = live(b), am = new Map(A.map(r => [r.id, r])), bm = new Map((b || []).map(r => [r.id, r]));
    const V = (vac || []).map(v => ({ title: v.title, dept: v.dept || null, n: Math.max(0, parseInt(v.n == null ? 1 : v.n, 10) || 0), cost: +v.cost || 0 }));
    const vn = V.reduce((s, v) => s + v.n, 0), vc = V.reduce((s, v) => s + v.n * v.cost, 0);
    const moved = [], titles = [], costs = [], leaving = [], joined = [];
    for (const r of A) { const x = bm.get(r.id);
      if (!x || x.out) { leaving.push(r); continue; }
      if ((x.mgr || null) !== (r.mgr || null) || (x.dept || null) !== (r.dept || null)) moved.push({ id: r.id, name: r.name, from: { mgr: r.mgr || null, dept: r.dept || null }, to: { mgr: x.mgr || null, dept: x.dept || null } });
      if (String(x.title || '') !== String(r.title || '')) titles.push({ id: r.id, name: r.name, from: r.title || '', to: x.title || '' });
      if (r2(x.cost) !== r2(r.cost)) costs.push({ id: r.id, name: r.name, from: r2(r.cost), to: r2(x.cost) }); }
    for (const x of B) if (!am.has(x.id)) joined.push(x);
    const dk = d => d || '';
    const depts = new Map(); const dep = k => { if (!depts.has(k)) depts.set(k, { dept: k || null, n0: 0, n1: 0, c0: 0, c1: 0, vac: 0 }); return depts.get(k); };
    A.forEach(r => { const d = dep(dk(r.dept)); d.n0++; d.c0 += +r.cost || 0; });
    B.forEach(r => { const d = dep(dk(r.dept)); d.n1++; d.c1 += +r.cost || 0; });
    V.forEach(v => { const d = dep(dk(v.dept)); d.n1 += v.n; d.c1 += v.n * v.cost; d.vac += v.n; });
    const c0 = A.reduce((s, r) => s + (+r.cost || 0), 0), c1 = B.reduce((s, r) => s + (+r.cost || 0), 0) + vc;
    return { before: { n: A.length, cost: r2(c0) }, after: { n: B.length + vn, cost: r2(c1) }, monthly: r2(c1 - c0), yearly: r2((c1 - c0) * 12),
      moved, titles, costs, leaving, joined, vacancies: vn,
      depts: [...depts.values()].map(d => Object.assign(d, { c0: r2(d.c0), c1: r2(d.c1) })).sort((x, y) => (y.n0 + y.n1) - (x.n0 + x.n1)),
      shape: { before: tree(A), after: tree(B) } };
  }
  // a circle in the draft: the first employee whose chain of managers comes back to him (the server refuses the same)
  function orgCircle(rows) {
    const by = new Map(live(rows).map(r => [r.id, r]));
    for (const r of by.values()) { let cur = r.mgr, n = 0; while (cur && n < 500) { if (cur === r.id) return r; const m = by.get(cur); cur = m ? m.mgr : null; n++; } }
    return null;
  }
  function geoFlags(c, now) {
    if (!c) return [];
    const f = [], four = x => typeof x === 'number' && isFinite(x) && Math.abs(x * 1e4 - Math.round(x * 1e4)) < 1e-6;
    if (c.ts && now && now - c.ts > 120000) f.push('stale_fix');
    if (four(c.lat) && four(c.lng)) f.push('round_coords');
    if (c.acc != null && +c.acc > 0 && +c.acc <= 1) f.push('perfect_acc');
    if (c.speed != null && +c.speed > 83.4) f.push('speed');
    return f;
  }
  const faceFlags = n => n == null ? [] : n === 0 ? ['no_face'] : n > 1 ? ['many_faces'] : [];
  const NUMS = ['present', 'noout', 'absent', 'leave', 'late_min', 'early_min', 'ot_min', 'worked_min'];
  function attGroup(rows, by) {
    const m = new Map();
    for (const r of rows || []) {
      const k = by === 'branch' ? (r.branch || '') : by === 'dept' ? (r.dept || '') : (r.branch || '') + '\u0001' + (r.dept || '');
      if (!m.has(k)) m.set(k, Object.assign({ branch: by === 'dept' ? null : r.branch || null, dept: by === 'branch' ? null : r.dept || null, staff: 0 }, Object.fromEntries(NUMS.map(n => [n, 0]))));
      const g = m.get(k); g.staff++; NUMS.forEach(n => { g[n] += +r[n] || 0; });
    }
    return [...m.values()].map(g => Object.assign(g, { absence_rate: g.present + g.absent ? r2(g.absent * 100 / (g.present + g.absent)) : 0 }));
  }
  return { orgDiff, orgCircle, geoFlags, faceFlags, attGroup, r2 };
})();
if (typeof module !== 'undefined') module.exports = HNA;
