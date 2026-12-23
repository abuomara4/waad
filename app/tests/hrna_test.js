// node app/tests/hrna_test.js — 0319 org restructuring figures, punch signs and attendance grouping worked out by hand (must say 0 failed)
const H = require('../src/hrnapure.js');
let pass = 0, fail = 0;
const ok = (c, n, x) => { if (c) pass++; else { fail++; console.log('FAIL', n, x === undefined ? '' : JSON.stringify(x)); } };

// structure in force: a GM, two managers, three staff
const A = [
  { id: 'gm', name: 'GM', mgr: null, dept: 'D0', title: 'المدير العام', cost: 30000 },
  { id: 'm1', name: 'M1', mgr: 'gm', dept: 'D1', title: 'مدير', cost: 15000 },
  { id: 'm2', name: 'M2', mgr: 'gm', dept: 'D2', title: 'مدير', cost: 14000 },
  { id: 'e1', name: 'E1', mgr: 'm1', dept: 'D1', title: 'محاسب', cost: 8000 },
  { id: 'e2', name: 'E2', mgr: 'm1', dept: 'D1', title: 'محاسب', cost: 7000 },
  { id: 'e3', name: 'E3', mgr: 'm2', dept: 'D2', title: 'فني', cost: 6000 }];
// draft: D2 merged into D1 under m1, m2 leaves, e1 promoted (title + cost), two vacancies at 9,000 in D1
const B = A.map(r => Object.assign({}, r));
B.find(r => r.id === 'm2').out = true;
Object.assign(B.find(r => r.id === 'e3'), { mgr: 'm1', dept: 'D1' });
Object.assign(B.find(r => r.id === 'e1'), { title: 'رئيس حسابات', cost: 9500 });
const d = H.orgDiff(A, B, [{ title: 'محلل', dept: 'D1', n: 2, cost: 9000 }]);
ok(d.before.n === 6 && d.before.cost === 80000, 'before: 6 people, 80,000 a month', d.before);
// after: 5 people (m2 out) + 2 vacancies = 7; cost 80,000 − 14,000 + 1,500 + 18,000 = 85,500
ok(d.after.n === 7 && d.after.cost === 85500, 'after: 7 positions, 85,500 a month', d.after);
ok(d.monthly === 5500 && d.yearly === 66000, 'difference 5,500 a month, 66,000 a year', [d.monthly, d.yearly]);
ok(d.moved.length === 1 && d.moved[0].id === 'e3' && d.moved[0].to.dept === 'D1', 'one person changes manager and department', d.moved);
ok(d.titles.length === 1 && d.titles[0].to === 'رئيس حسابات' && d.costs.length === 1 && d.costs[0].to === 9500, 'one new title, one new cost');
ok(d.leaving.length === 1 && d.leaving[0].id === 'm2' && d.vacancies === 2 && d.joined.length === 0, 'one leaves, two vacancies');
const D1 = d.depts.find(x => x.dept === 'D1'), D2 = d.depts.find(x => x.dept === 'D2');
ok(D1.n0 === 3 && D1.n1 === 6 && D1.c0 === 30000 && D1.c1 === 30000 + 1500 + 6000 + 18000 && D1.vac === 2, 'D1: 3 → 6 (incl. 2 vacancies)', D1);
ok(D2.n0 === 2 && D2.n1 === 0 && D2.c1 === 0, 'D2 empties', D2);
ok(d.shape.before.managers === 3 && d.shape.before.span === 1.67 && d.shape.before.depth === 3, 'before: 3 managers, span 5 ÷ 3, 3 levels', d.shape.before);
ok(d.shape.after.managers === 2 && d.shape.after.span === 2 && d.shape.after.depth === 3, 'after: 2 managers (gm 1, m1 3), span 2', d.shape.after);
ok(H.orgDiff(A, A, []).monthly === 0 && H.orgDiff(A, A, []).moved.length === 0, 'the same structure: no change');
ok(H.orgDiff([], [{ id: 'x', cost: 100 }], null).joined.length === 1, 'someone hired after the copy shows as joined');
ok(H.orgCircle(A) === null, 'no circle in a tree');
const C = A.map(r => Object.assign({}, r)); C[0].mgr = 'e1';
ok(H.orgCircle(C) && H.orgCircle(C).id, 'a manager under his own report is a circle');

// punch signs
const now = 1766500000000;
ok(H.geoFlags({ lat: 24.713552, lng: 46.675296, acc: 12, ts: now - 2000, speed: 0 }, now).length === 0, 'a normal phone fix: no sign');
ok(H.geoFlags({ lat: 24.7136, lng: 46.6753, acc: 12, ts: now }, now).join() === 'round_coords', '4 decimals on both: round');
ok(H.geoFlags({ lat: 24.71, lng: 46.675296, acc: 12, ts: now }, now).length === 0, 'one long coordinate is enough to be normal');
ok(H.geoFlags({ lat: 24.713552, lng: 46.675296, acc: 1, ts: now - 180000 }, now).join() === 'stale_fix,perfect_acc', 'old fix and 1 m accuracy', H.geoFlags({ lat: 24.713552, lng: 46.675296, acc: 1, ts: now - 180000 }, now));
ok(H.geoFlags({ lat: 24.713552, lng: 46.675296, acc: 0, ts: now }, now).length === 0, "accuracy 0 is the server's own sign (no_accuracy), not repeated");
ok(H.geoFlags({ lat: 24.713552, lng: 46.675296, acc: 10, ts: now, speed: 90 }, now).join() === 'speed', 'over 300 km/h');
ok(H.geoFlags(null, now).length === 0, 'no fix: nothing');
ok(H.faceFlags(0).join() === 'no_face' && H.faceFlags(2).join() === 'many_faces' && H.faceFlags(1).length === 0 && H.faceFlags(null).length === 0, 'faces: none, several, one, unknown');

// attendance by branch / department
const R = [{ branch: 'الرياض', dept: 'المالية', present: 20, absent: 2, late_min: 30 }, { branch: 'الرياض', dept: 'المبيعات', present: 18, absent: 0, late_min: 10 },
  { branch: 'جدة', dept: 'المالية', present: 21, absent: 1, late_min: 0 }];
const gb = H.attGroup(R, 'branch'), gd = H.attGroup(R, 'dept'), gx = H.attGroup(R, 'both');
ok(gb.length === 2 && gb.find(g => g.branch === 'الرياض').staff === 2 && gb.find(g => g.branch === 'الرياض').late_min === 40, 'by branch', gb);
ok(gd.find(g => g.dept === 'المالية').present === 41 && gd.find(g => g.dept === 'المالية').absent === 3 && gd.find(g => g.dept === 'المالية').branch === null, 'by department', gd);
ok(gx.length === 3, 'by branch and department');
ok(gb.find(g => g.branch === 'الرياض').absence_rate === 5, 'absence rate 2 / 40 = 5%', gb);

console.log(`${pass} passed, ${fail} failed`);
if (fail) process.exit(1);
