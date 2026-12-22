// node app/tests/sitework_test.js — housing per project and permit expiry worked by hand (must say 0 failed)
const { HSG, PTW } = require('../src/sitepure.js');
let pass = 0, fail = 0;
const ok = (c, n, x) => { if (c) pass++; else { fail++; console.log('FAIL', n, x === undefined ? '' : JSON.stringify(x)); } };
const D = '2026-12-22';
// the same example as the DB test (0317): a shared unit 4 beds 4,000 and P's camp 2 beds 3,000
const U = [{ id: 'u1', name: 'مشترك', beds: 4, rent_month: 4000, project_id: null }, { id: 'u2', name: 'معسكر', beds: 2, rent_month: 3000, project_id: 'P' }];
const A = [{ unit_id: 'u1', employee_id: 'e1', from_date: '2026-12-12', project_id: 'P' }, { unit_id: 'u1', employee_id: 'e2', from_date: '2026-12-12', project_id: 'P' },
  { unit_id: 'u1', employee_id: 'e3', from_date: '2026-12-12', project_id: 'Q' }, { unit_id: 'u2', employee_id: 'e4', from_date: '2026-12-12', project_id: null },
  { unit_id: 'u1', employee_id: 'e5', from_date: '2026-11-01', to_date: '2026-11-30', project_id: 'P' }];
const p = HSG.projectCost(U, A, 'P', D);
ok(p.workers === 3 && p.cost === 5000, 'P: 3 workers, 2,000 + 3,000', p);
ok(p.units.find(u => u.id === 'u1').cost === 2000 && p.units.find(u => u.id === 'u2').cost === 3000 && p.units.find(u => u.id === 'u2').dedicated, 'P: per unit', p.units);
const q = HSG.projectCost(U, A, 'Q', D);
ok(q.workers === 1 && q.cost === 1000 && q.units.length === 1, 'Q: one bed of the shared unit, nothing of P\'s camp', q);
ok(HSG.projectCost(U, A, 'P', '2026-12-01').workers === 0 && HSG.projectCost(U, A, 'P', '2026-12-01').cost === 3000, 'before the assignments: P still bears its empty camp');
ok(HSG.projectCost(U, A, 'P', '2026-11-15').units.find(u => u.id === 'u1').workers === 1, 'an ended assignment counts only in its period');
// a Q worker inside P's camp lowers P's share
const A2 = A.concat([{ unit_id: 'u2', employee_id: 'e6', from_date: '2026-12-12', project_id: 'Q' }]);
ok(HSG.projectCost(U, A2, 'P', D).units.find(u => u.id === 'u2').cost === 1500 && HSG.projectCost(U, A2, 'Q', D).cost === 2500, 'P\'s camp shared with a Q worker: 1,500 each side', HSG.projectCost(U, A2, 'Q', D));
ok(HSG.projectCost([{ id: 'u3', beds: 3, rent_month: null }], [{ unit_id: 'u3', from_date: D, project_id: 'P' }], 'P', D).cost === 0, 'no rent: no cost');
ok(HSG.projectCost([{ id: 'u4', beds: 3, rent_month: 1000 }], [{ unit_id: 'u4', from_date: D, project_id: 'P' }], 'P', D).cost === 333.33, 'rounded to halalas');
// permits
const now = '2026-12-22T10:00:00Z';
ok(PTW.expired({ status: 'approved', valid_to: '2026-12-22T09:59:00Z' }, now) && PTW.expired({ status: 'active', valid_to: '2026-12-22T10:00:00Z' }, now), 'approved or active past its end is expired');
ok(!PTW.expired({ status: 'closed', valid_to: '2026-12-01T00:00:00Z' }, now) && !PTW.expired({ status: 'draft', valid_to: '2026-12-01T00:00:00Z' }, now) && !PTW.expired({ status: 'active', valid_to: '2026-12-22T11:00:00Z' }, now), 'closed, draft or still valid: not flagged');
ok(PTW.ready({ checklist: [{ done: true }, { done: true }] }) && !PTW.ready({ checklist: [{ done: true }, { done: false }] }) && !PTW.ready({ checklist: [] }), 'ready only with every precaution ticked');
console.log(`${pass} passed, ${fail} failed`);
if (fail) process.exit(1);
