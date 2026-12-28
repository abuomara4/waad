// node app/tests/career_test.js: the first draft of the career steps, what is met and missing, the days of an internal opening (0394)
const C = require('../src/careerpure.js'), { arKey } = require('../src/arkey.js'), A = require('assert');
const G = [{ id: 'g3', code: 'C', min_basic: 9000 }, { id: 'g1', code: 'A', min_basic: 4000 }, { id: 'g2', code: 'B', min_basic: 6000 }, { id: 'g2b', code: 'B2', min_basic: 6000 }];
A.deepStrictEqual(C.ranks(G), { g1: 0, g2: 1, g2b: 1, g3: 2 });
const J = [{ id: 'a', title: 'بائع', department_id: 'd', grade_id: 'g1' }, { id: 'b', title: 'مشرف مبيعات', department_id: 'd', grade_id: 'g2', reports_to: 'مدير المبيعات' },
  { id: 'c', title: 'مدير المبيعات', department_id: 'd', grade_id: 'g3' }, { id: 'e', title: 'محاسب', department_id: 'f', grade_id: 'g1' }, { id: 'h', title: 'كاتب', department_id: null, reports_to: 'مديرُ المبيعات ' }, { id: 'k', title: 'أخصائي بيع', department_id: 'd', grade_id: 'g2b' }];
const P = C.propose(J, G, [], arKey, 24), s = x => P.filter(p => p.from_jd === x).map(p => p.to_jd + ':' + p.why).sort().join();
A.strictEqual(s('a'), 'b:grade,k:grade');            // the next grade up only, never two steps
A.strictEqual(s('b'), 'c:reports'); A.strictEqual(s('h'), 'c:reports');   // the written line first, whatever the vowel marks
A.strictEqual(s('c'), ''); A.strictEqual(s('e'), ''); A.strictEqual(s('k'), 'c:grade');
A.ok(P.every(p => p.min_months === 24 && p.note === ''));
A.strictEqual(C.propose(J, G, P, arKey, 24).length, 0);     // what is saved is not proposed again
A.strictEqual(C.propose([{ id: 1, title: 'x', reports_to: 'y' }, { id: 2, title: 'y', reports_to: 'x' }], [], [], arKey, 12).length, 1);   // two that point at each other give one step
A.strictEqual(C.propose([{ id: 1, title: 'x', reports_to: 'x' }], [], [], arKey, 12).length, 0);
A.strictEqual(C.propose([{ id: 1, title: 'x', reports_to: 'y' }, { id: 2, title: 'y' }, { id: 3, title: 'y' }], [], [], arKey, 12).length, 0);   // the name fits two jobs: not guessed
A.strictEqual(C.propose([{ id: 1, title: 'x', reports_to: 'y', grade_id: 'g3' }, { id: 2, title: 'y', grade_id: 'g1' }], G, [], arKey, 12).length, 0);   // never down
const big = Array.from({ length: 800 }, (_, i) => ({ id: i, title: 'وظيفة ' + i, department_id: i % 20, grade_id: ['g1', 'g2', 'g3'][i % 3] })), t0 = Date.now(); A.ok(C.propose(big, G, [], arKey, 24).length > 0); A.ok(Date.now() - t0 < 1500);
const S = { months: 5, need: 6, comps: [{ name: 'q', level: null, need: 2 }, { name: 'w', level: 3, need: 3 }], lic: 'L', lic_ok: true };
A.deepStrictEqual(C.checks(S).map(c => c.ok), [false, false, true, true]); A.strictEqual(C.left(S), 2); A.strictEqual(C.left({ months: 6, need: 6 }), 0);
const o = { internal: true, status: 'open', internal_only_until: '2027-01-05', internal_until: '2027-01-10' };
A.ok(C.only(o, '2027-01-05') && !C.only(o, '2027-01-06') && C.forStaff(o, '2027-01-10') && !C.forStaff(o, '2027-01-11') && !C.only({ ...o, internal: false }, '2027-01-01') && !C.forStaff({ ...o, status: 'closed' }, '2027-01-01'));
A.strictEqual(C.daysBad({ internal: true, only: '2027-01-05', pub: false }), 'only_no_pub'); A.strictEqual(C.daysBad({ internal: true, only: '2027-01-05', until: '2027-01-01', pub: true }), 'until_first');
A.strictEqual(C.daysBad({ internal: true, only: '2027-01-05', until: '2027-01-05', pub: true }), null); A.strictEqual(C.daysBad({ internal: false, only: 'x' }), null);
console.log('career: ok');
