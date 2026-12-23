// node app/tests/rptn_test.js — 0333 sorting a report column, the employee's full cost per department and targets against figures,
// every figure worked out by hand (must say 0 failed)
const R = require('../src/rptnpure.js');
let pass = 0, fail = 0;
const ok = (c, n, x) => { if (c) pass++; else { fail++; console.log('FAIL', n, x === undefined ? '' : JSON.stringify(x)); } };

// numbers as a cell shows them
ok(R.num('\u2066\u20C11,234.50\u2069') === 1234.5, 'money with the riyal sign and commas');
ok(R.num('١٢٬٣٤٥٫٥') === 12345.5, 'Arabic-Indic digits and separators');
ok(R.num('15.5%') === 15.5 && R.num('-3') === -3 && R.num('−3') === -3 && R.num('(250.00)') === -250, 'percent, minus signs and brackets');
ok(R.num('محمد') === null && R.num('—') === null && R.num('2025-03-01') === null, 'text, an empty cell and a date are not numbers');
// order
const s = a => a.slice().sort(R.cmp);
ok(JSON.stringify(s(['1,000.00', '200', '—', '30.5', '-5'])) === JSON.stringify(['-5', '30.5', '200', '1,000.00', '—']), 'numbers by value, the empty cell last', s(['1,000.00', '200', '—', '30.5', '-5']));
ok(JSON.stringify(s(['2025-12', '2025-02', '2024-11'])) === JSON.stringify(['2024-11', '2025-02', '2025-12']), 'months by date');
ok(JSON.stringify(s(['2025-03-10', '2025-03-02'])) === JSON.stringify(['2025-03-02', '2025-03-10']), 'days by date');
ok(R.cmp('باء', 'ألف') > 0 && R.cmp('ألف', 'باء') < 0, 'text in Arabic order');
ok(R.cmp('12', 'نص') < 0, 'a number before text');

// the full cost: the DB test's two employees for 2025 (emp_cost_report)
const A = { dept: 'المالية', branch: 'أ', days: 365, pay: 10000, gosi: 1175, eos: 10000, med: 1850, iqama: 0, wp: 0, fees: 0, tickets: 1800 };
const B = { dept: '', branch: 'ب', days: 365, pay: 5000, gosi: 600, eos: 2500, med: 0, iqama: 594.79, wp: 9600, fees: 0, tickets: 0 };
const C = { dept: 'المالية', branch: 'ب', days: 182, pay: 3000, gosi: 351, eos: 625, med: 0, iqama: 0, wp: 0, fees: 120.5, tickets: 0 };
ok(R.costTotal(A) === 24825 && R.costTotal(B) === 18294.79, 'one employee: the sum of every part', [R.costTotal(A), R.costTotal(B)]);
const g = R.costGroup([A, B, C]);
ok(g.length === 2 && g[0].key === 'المالية' && g[0].n === 2 && g[0].total === 24825 + 4096.5 && g[0].days === 547, 'per department, the largest first', g[0]);
// a head-month = 30.4375 days: 28,921.50 × 30.4375 ÷ 547 = 1,609.32
ok(g[0].monthly === 1609.32, 'the average monthly cost of a head', g[0].monthly);
ok(g[1].key === '' && g[1].iqama === 594.79 && g[1].wp === 9600 && g[1].monthly === 1525.61, 'staff without a department in their own row', g[1]);
const gb = R.costGroup([A, B, C], 'branch');
ok(gb.find(x => x.key === 'ب').n === 2 && gb.find(x => x.key === 'ب').total === 18294.79 + 4096.5, 'per branch');
ok(R.costGroup([]).length === 0, 'no staff, no rows');

// targets
const T = '2026-12-16';   // 16 of 31 days of December gone
const m = { metric: 'd_sales', target: 31000, from: '2026-12-01', end: '2026-12-31', direction: 'above' };
let k = R.kpiState(Object.assign({ actual: 17000 }, m), T);
ok(k.expected === 16000 && k.state === 'on_track' && k.pct === 54.8 && k.elapsed === 51.6, 'sales ahead of pace: 16 of 31 days → 16,000 expected', k);
k = R.kpiState(Object.assign({ actual: 15000 }, m), T); ok(k.state === 'behind', 'sales behind pace', k);
k = R.kpiState(Object.assign({ actual: 31500 }, m), T); ok(k.state === 'met', 'the target reached early', k);
k = R.kpiState(Object.assign({ actual: 30000 }, m), '2026-12-31'); ok(k.state === 'behind' && k.elapsed === 100, 'the last day: below target is behind', k);
const ex = { metric: 'd_expenses', target: 62000, from: '2026-12-01', end: '2026-12-31', direction: 'below' };
k = R.kpiState(Object.assign({ actual: 30000 }, ex), T); ok(k.state === 'on_track' && k.expected === 32000, 'expenses within their pace', k);
k = R.kpiState(Object.assign({ actual: 40000 }, ex), T); ok(k.state === 'behind', 'expenses above their pace', k);
k = R.kpiState(Object.assign({ actual: 63000 }, ex), T); ok(k.state === 'off', 'expenses over the cap', k);
k = R.kpiState(Object.assign({ actual: 60000 }, ex), '2026-12-31'); ok(k.state === 'met', 'expenses under the cap at the end', k);
const hc = { metric: 'd_headcount', target: 50, warn: 45, direction: 'above', from: '2026-01-01', end: '2026-12-31' };
ok(R.kpiState(Object.assign({ actual: 50 }, hc), T).state === 'met' && R.kpiState(Object.assign({ actual: 46 }, hc), T).state === 'behind'
  && R.kpiState(Object.assign({ actual: 40 }, hc), T).state === 'off', 'a level: met, near the warning line, off');
ok(R.kpiState(Object.assign({ actual: 40 }, hc), T).pct === 80, 'a level: 40 of 50 = 80%');
const wps = { metric: 'd_wps_on_time', target: 100, direction: 'above' };
ok(R.kpiState(Object.assign({ actual: 91.7 }, wps), T).state === 'off', 'a rate below its target without a warning line is off');
const ot = { metric: 'd_overdue', target: 5, direction: 'below' };
ok(R.kpiState(Object.assign({ actual: 4 }, ot), T).state === 'met' && R.kpiState(Object.assign({ actual: 10 }, ot), T).pct === 50, 'a cap on a level: met, and 5 of 10 = 50%');
ok(R.kpiState({ metric: 'd_sales', target: 10, actual: null }, T).state === 'none', 'no figure, no judgement');

console.log(`${pass} passed, ${fail} failed`); process.exit(fail ? 1 : 0);
