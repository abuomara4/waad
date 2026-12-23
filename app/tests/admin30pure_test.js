// node app/tests/admin30pure_test.js — utility comparison, fine stages, schedule rows, Saudi time (must say 0 failed)
const A = require('../src/admin30pure.js');
let pass = 0, fail = 0;
const ok = (c, n, x) => { if (c) pass++; else { fail++; console.log('FAIL', n, x === undefined ? '' : JSON.stringify(x)); } };
const S1 = 'site-1';
const rows = [
  { site: S1, site_name: 'المبنى', kind: 'electricity', account: 'M1', period: '2025-03-01', amount: 900, consumption: 4000, unit: 'kwh' },
  { site: S1, site_name: 'المبنى', kind: 'electricity', account: 'M1', period: '2025-12-01', amount: 1000, consumption: 5000, unit: 'kwh' },
  { site: S1, site_name: 'المبنى', kind: 'electricity', account: 'M1', period: '2026-01-01', amount: 1100, consumption: 5500, unit: 'kwh' },
  { site: S1, site_name: 'المبنى', kind: 'electricity', account: 'M1', period: '2026-02-01', amount: 1150, consumption: 5600, unit: 'kwh' },
  { site: S1, site_name: 'المبنى', kind: 'electricity', account: 'M1', period: '2026-03-01', amount: 1500, consumption: 7000, unit: 'kwh' },
  { site: S1, site_name: 'المبنى', kind: 'water', account: '', period: '2026-03-01', amount: 200, consumption: null },
  { site: S1, site_name: 'المبنى', kind: 'water', account: '', period: '2026-04-01', amount: 260, consumption: null }];
const g = A.utilCompare(rows, 2026, 20);
const el = g.find(x => x.kind === 'electricity'), wa = g.find(x => x.kind === 'water');
ok(g.length === 2 && el.months.length === 12, 'one row per site, kind and meter; twelve months');
ok(el.months[0].mom === 10, 'January against December of the year before: 5,500 vs 5,000 kWh = +10 %', el.months[0]);
ok(el.months[1].mom === 1.8 && !el.months[1].spike, 'February +1.8 %: no flag', el.months[1]);
ok(el.months[2].mom === 25 && el.months[2].yoy === 75 && el.months[2].spike, 'March +25 % on February and +75 % on March last year: flagged', el.months[2]);
ok(el.months[3].amount === null && el.months[3].mom === null, 'a month without a bill stays empty');
ok(el.total === 3750 && el.prevTotal === 1900 && el.cons === 18100 && el.unit === 'kwh', 'year totals: this year and last year (March and December 2025 had bills)', el);
ok(el.spikes === 1, 'one flagged month', el.spikes);
ok(wa.months[3].on === 'amount' && wa.months[3].mom === 30 && wa.months[3].spike, 'water without consumption is compared on the amount: +30 % flagged', wa.months[3]);
ok(A.utilCompare(rows, 2026, 40).find(x => x.kind === 'water').months[3].spike === false, 'the threshold is the screen\'s choice (40 %)');
ok(A.utilCompare([], 2026).length === 0 && A.chg(5, 0) === null && A.chg(null, 3) === null, 'nothing to compare gives nothing');
// fine stages
ok(A.fineStage({ status: 'open' }) === 'open', 'fine: open until decided');
ok(A.fineStage({ status: 'decided', bearer: 'company' }) === 'company' && A.fineStage({ status: 'decided', bearer: 'company', paid_on: '2026-12-01' }) === 'paid', 'fine: borne by the company, unpaid then paid');
ok(A.fineStage({ status: 'decided', bearer: 'employee' }) === 'waiting', 'fine: waiting for the employee\'s written agreement');
ok(A.fineStage({ status: 'decided', bearer: 'employee', emp_answer: 'agreed' }) === 'agreed' && A.fineStage({ status: 'decided', bearer: 'employee', emp_answer: 'agreed', loan_request: 'x' }) === 'deducting', 'fine: agreed, then in instalments');
ok(A.fineStage({ status: 'decided', bearer: 'employee', emp_answer: 'objected' }) === 'objected' && A.fineStage({ status: 'void', bearer: 'company' }) === 'void', 'fine: objected; void');
// schedule rows
const L = A.lanes([{ id: 1, start: '2026-12-24T07:00:00Z', end: '2026-12-24T09:00:00Z' }, { id: 2, start: '2026-12-24T08:00:00Z', end: '2026-12-24T10:00:00Z' },
  { id: 3, start: '2026-12-24T09:00:00Z', end: '2026-12-24T11:00:00Z' }, { id: 4, start: '2026-12-24T08:30:00Z', end: '2026-12-24T08:45:00Z' }]);
ok(L.length === 3 && L[0].map(x => x.id).join() === '1,3' && L[1].map(x => x.id).join() === '2' && L[2].map(x => x.id).join() === '4', 'overlapping trips never share a row; a trip starting when another ends does', L.map(r => r.map(x => x.id)));
ok(A.lanes([]).length === 0, 'no trips, no rows');
// Saudi time
ok(A.riyadh('2026-12-24T07:05:00+00:00') === '2026-12-24 10:05', 'UTC 07:05 is 10:05 in Riyadh');
ok(A.fromRiyadh('2026-12-24T10:05') === '2026-12-24T07:05:00.000Z' && A.fromRiyadh('') === null, 'a time typed in Riyadh becomes the right instant');
console.log(pass + ' passed, ' + fail + ' failed');
if (fail) process.exit(1);
