'use strict';
/* ===== 0394: the plain logic of internal vacancies and the career path, without the page (node test: app/tests/career_test.js).
   propose: the first draft of the steps between jobs, by rules only. 1. A job description that says who it reports to leads to that job.
   2. Otherwise, inside the same department, it leads to the jobs of the next grade up. Each line says which rule gave it; nothing is saved
   until HR reviews it. ===== */
const CRP = (() => {
  // the grades in order, by their lowest basic pay and then their code; two grades with the same lowest pay stand on one step
  const ranks = grades => { const g = (grades || []).slice().sort((a, b) => (+a.min_basic || 0) - (+b.min_basic || 0) || String(a.code).localeCompare(String(b.code))), out = {}; let r = -1, last = null;
    for (const x of g) { const m = +x.min_basic || 0; if (last === null || m !== last) { r++; last = m; } out[x.id] = r; } return out; };
  const pair = (a, b) => a + '>' + b;
  function propose(jds, grades, paths, key, months) {
    const rk = ranks(grades), by = {}, have = new Set((paths || []).map(p => pair(p.from_jd, p.to_jd))), out = [], rank = j => j.grade_id != null && rk[j.grade_id] != null ? rk[j.grade_id] : null;
    for (const j of jds) { const k = key(j.title).trim(); by[k] = by[k] === undefined ? j : null; }   // two jobs with one title: the name alone does not say which
    const add = (a, b, why) => { if (a.id === b.id || have.has(pair(a.id, b.id)) || have.has(pair(b.id, a.id))) return; have.add(pair(a.id, b.id)); out.push({ from_jd: a.id, to_jd: b.id, min_months: months, note: '', why }); };
    const depts = {}; for (const j of jds) if (j.department_id && rank(j) !== null) (depts[j.department_id] = depts[j.department_id] || []).push(j);
    for (const j of jds) {
      const up = j.reports_to ? by[key(j.reports_to).trim()] : null, a = rank(j);
      if (up && up.id !== j.id && !(a !== null && rank(up) !== null && rank(up) < a)) { add(j, up, 'reports'); continue; }
      if (a === null || !j.department_id) continue;
      const above = depts[j.department_id].filter(x => rank(x) > a), next = Math.min(...above.map(rank));
      above.filter(x => rank(x) === next).slice(0, 3).forEach(x => add(j, x, 'grade'));
    }
    return out;
  }
  // what is met and what is missing in one step: [{ k, ok, have, need, name }]
  function checks(s) {
    const out = [{ k: 'months', ok: s.months >= s.need, have: s.months, need: s.need }];
    (s.comps || []).forEach(c => out.push({ k: 'comp', ok: (c.level || 0) >= c.need, have: c.level || 0, need: c.need, name: c.name, courses: c.courses || [], trainings: c.trainings || [] }));
    if (s.lic) out.push({ k: 'lic', ok: !!s.lic_ok, name: s.lic });
    return out;
  }
  const left = s => checks(s).filter(c => !c.ok).length;
  // the days of an opening: kept for the employees until a day that has not passed, and whether they may still apply
  const only = (o, today) => !!(o.internal && o.internal_only_until && o.internal_only_until >= today);
  const forStaff = (o, today) => !!(o.internal && o.status === 'open' && (!o.internal_until || o.internal_until >= today));
  // the days HR typed: a problem in words, or null
  function daysBad(f) {
    if (!f.internal) return null;
    if (f.only && !f.pub) return 'only_no_pub';
    if (f.only && f.until && f.until < f.only) return 'until_first';
    return null;
  }
  return { ranks, propose, checks, left, only, forStaff, daysBad };
})();
if (typeof module !== 'undefined') module.exports = CRP;
