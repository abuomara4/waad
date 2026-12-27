// node app/tests/deptwork_test.js: the periods and percentages of the department's work (0385)
const D = require('../src/deptworkpure.js'), A = require('assert');
A.deepStrictEqual(D.span('week', '2026-12-27'), ['2026-12-27', '2027-01-02']); A.deepStrictEqual(D.span('week', '2027-01-02'), ['2026-12-27', '2027-01-02']);
A.deepStrictEqual(D.span('month', '2028-02-10'), ['2028-02-01', '2028-02-29']); A.deepStrictEqual(D.span('quarter', '2026-12-27'), ['2026-10-01', '2026-12-31']);
A.deepStrictEqual(D.span('quarter', '2026-03-31'), ['2026-01-01', '2026-03-31']); A.deepStrictEqual(D.span('year', '2026-06-01'), ['2026-01-01', '2026-12-31']); A.deepStrictEqual(D.span('day', '2026-06-01'), ['2026-06-01', '2026-06-01']);
A.strictEqual(D.next('month', '2026-12-05'), '2027-01-01'); A.strictEqual(D.next('week', '2026-12-29'), '2027-01-03'); A.strictEqual(D.next('quarter', '2026-11-01'), '2027-01-01');
A.strictEqual(D.days('2026-03-02').length, 8); A.strictEqual(D.days('2026-03-02')[7], '2026-02-23');
A.strictEqual(D.lastWeek('2026-12-27'), '2026-12-20'); A.strictEqual(D.lastWeek('2026-12-28'), null); A.strictEqual(D.lastWeek('2027-01-02'), null);
A.strictEqual(D.pct(20, 50), 40); A.strictEqual(D.pct(1, 3), 33); A.strictEqual(D.pct(80, 50), 100); A.strictEqual(D.pct(0, 50), 0); A.strictEqual(D.pct(-1, 50), null); A.strictEqual(D.pct(5, 0), null);
console.log('deptwork: ok');
