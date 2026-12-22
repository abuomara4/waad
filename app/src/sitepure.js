/* ===== 0317: site work — the pure parts (no screen code, tests: node app/tests/sitework_test.js) =====
     HSG.projectCost — the housing a project bears on a day (same rule as project_housing in 0317):
       an assignment's project, else its unit's; shared unit: rent × the project's occupied beds ÷ beds;
       unit dedicated to the project: rent × (beds − beds taken by other projects' workers) ÷ beds
     PTW.expired — an approved or active permit past its end
   The screens are in sitework.js. */
const HSG = (() => {
  const live = (a, day) => a.from_date <= day && (!a.to_date || a.to_date >= day);
  const r2 = x => Math.round(x * 100) / 100;
  function projectCost(units, asg, pid, day) {
    const out = { workers: 0, cost: 0, units: [] };
    (units || []).forEach(u => {
      const here = (asg || []).filter(a => a.unit_id === u.id && live(a, day)), of = a => a.project_id || u.project_id || null;
      const n = here.filter(a => of(a) === pid).length, other = here.filter(a => of(a) && of(a) !== pid).length, dedicated = u.project_id === pid;
      if (!n && !dedicated) return;
      const rent = u.rent_month == null ? 0 : +u.rent_month;
      const cost = r2(dedicated ? rent * Math.max(u.beds - other, 0) / u.beds : rent * n / u.beds);
      out.units.push({ id: u.id, name: u.name, beds: u.beds, workers: n, dedicated, cost });
      out.workers += n; out.cost = r2(out.cost + cost);
    });
    return out;
  }
  return { live, projectCost };
})();
const PTW = (() => {
  const expired = (w, now) => (w.status === 'approved' || w.status === 'active') && new Date(w.valid_to) <= new Date(now);
  const ready = w => (w.checklist || []).length > 0 && (w.checklist || []).every(c => c.done);
  return { expired, ready };
})();
if (typeof module !== 'undefined') module.exports = { HSG, PTW };

