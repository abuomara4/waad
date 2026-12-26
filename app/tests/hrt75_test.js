// node app/tests/hrt75_test.js : figures of 0370, worked out by hand
const H = require('../src/hrt75pure.js'); let ok = 0, bad = 0; const eq = (a, b, n) => { if (JSON.stringify(a) === JSON.stringify(b)) ok++; else { bad++; console.log('FAIL', n, a, b); } };
eq(H.addM('2026-01-31', 1), '2026-02-28', 'a shorter month'); eq(H.addM('2026-12-26', 4), '2027-04-26', 'over the year'); eq(H.addM('2026-12-26', -24), '2024-12-26', 'two years back'); eq(H.add('2026-02-28', 1), '2026-03-01', 'a day');
eq(H.leaveEnd('maternity', '2026-01-01'), '2026-03-25', '84 days: 31 January, 28 February, 25 March'); eq(H.daysOf('2026-01-01', '2026-03-25'), 84, 'counted');
eq(H.leaveEnd('iddah', '2026-01-01', '2026-01-01'), '2026-05-10', 'four months and ten days'); eq(H.daysOf('2026-01-01', '2026-05-10'), 130, '130 days'); eq(H.leaveEnd('iddahn', '2026-01-01', '2026-01-01'), '2026-01-15', 'fifteen days');
eq(H.leaveEnd('death', '2026-01-03', '2026-01-01'), '2026-01-05', 'five days from the day itself'); eq(H.leaveEnd('death2', '2026-01-01', '2026-01-01'), '2026-01-03', 'three');
eq(H.leaveEnd('birth', '2026-01-02', '2026-01-01'), '2026-01-04', 'three days'); eq(H.leaveEnd('birth', '2026-01-06', '2026-01-01'), '2026-01-07', 'within seven days of the birth'); eq(H.leaveEnd('annual', '2026-01-01'), null, 'his own choice');
const x = { award: 20000, leave_pay: 3000, compensation: 0, last: { amount: 5000, absent: 500, gosi: 700 }, notice: { side: 'worker', amount: 1000 }, comp_pay: 200, tickets: { pay: 1500 }, advance: 2500 };
eq(H.settleSum(x), 25000, '20,000 + 3,000 + 5,000 - 500 - 700 - 1,000 + 200 + 1,500 - 2,500'); eq(H.settleSum(Object.assign({}, x, { notice: { side: 'company', amount: 1000 } })), 27000, 'the notice paid to the worker'); eq(H.settleRows(x).length, 9, 'no empty rows'); eq(H.settleSum({}), 0, 'nothing');
console.log(ok + ' passed, ' + bad + ' failed'); process.exit(bad ? 1 : 0);
