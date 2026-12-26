// node app/tests/hrs81_test.js : figures of 0375, worked out by hand
const H = require('../src/hrs81pure.js'), T = require('../src/hrt75pure.js'); let ok = 0, bad = 0; const eq = (a, b, n) => { if (JSON.stringify(a) === JSON.stringify(b)) ok++; else { bad++; console.log('FAIL', n, a, b); } };
// Art. 107: 8,000 of which 6,000 basic: 33.3333 + 12.5
eq(Math.round(H.otHour(8000, 6000, 8) * 10000) / 10000, 45.8333, 'the extra hour of an eight-hour day'); eq(H.otHour(3000, 3000, 8), 18.75, 'a four-hour worker by eight'); eq(H.otHour(3000, 3000, 4), 37.5, 'by his four hours'); eq(H.otHour(3000, 3000, null), 18.75, 'nothing chosen: eight');
// the settlement of the database test: 5,066.67 + 437.71 + 400 + 250 - 22.22 - 463.13 = 5,669.03, less a loan of 900
const x = { award: 0, leave_pay: 0, last: { amount: 5066.67, days: 19, ot: 437.71, ot_min: 453, ot_typed: 2, late: 22.22, late_min: 40, commission: 400, bonus: 250, gosi: 463.13 }, notice: {}, advance: 900, owes: { advance: 900 } };
eq(T.settleSum(x), 4769.03, 'the rows add up to the total'); eq(T.settleRows(x).find(r => r[0].includes('الإضافي')).slice(1, 3), [437.71, 9.55], '453 minutes and 2 hours typed'); eq(T.settleRows(x).filter(r => r[1] === -900).length, 1, 'the loan once');
eq(T.settleSum(Object.assign({}, x, { owes: { advance: 900, leave: 1066.67, housing: 100, carry: 50 } })), 3552.36, 'what was paid early comes back'); eq(T.settleSum({ last: { amount: 100 }, advance: 30 }), 70, 'one approved before 0375');
// nine days of the month before in no payroll: 2,400 and its share of insurance 219.38, in rows of their own
const pv = { last: Object.assign({}, x.last, { prev: 2400, prev_days: 9, prev_gosi: 219.38, gosi: 682.51 }) }; eq(T.settleSum(pv), 7849.65, 'with the month before the rows still add up'); eq(T.settleRows(pv).filter(r => /السابق/.test(r[0])).map(r => r[1]), [2400, -219.38], 'its days and its share are said apart');
eq(H.leftRows({ left: [{ k: 'prev_none' }, { k: 'prev_out' }, { k: 'prev_run' }] }).map(r => r.href), ['#/payroll', '#/offcycle', '#/payroll'], 'the month before: three different truths, one place to look');
eq(H.leftRows({ left: [{ k: 'ot_open', n: 92 }, { k: 'expense', n: 1, amt: 120 }, { k: 'unknown' }] }).map(r => [r.k, r.n, r.amt]), [['ot_open', 92, null], ['expense', 1, 120]], 'what is left out, only what can be said'); eq(H.leftRows({}), [], 'nothing left out'); eq(H.leftRows(null), [], 'nor without a settlement');
eq(Object.keys(H.LEFT).length, 19, 'a sentence for each'); eq(H.noIban([{ employee_id: 1, net: 5 }, { employee_id: 2, net: 5 }, { employee_id: 3, net: 0 }], { 1: { iban: 'SA1' }, 2: { iban: ' ' } }).map(l => l.employee_id), [2], 'a bank file: whoever has a net and no IBAN');
// the tester's phone: 8,775.00 and a net of 8,837.63 with nothing deducted
eq(H.slip({ gross: 8775, overtime: 62.63, net: 8837.63 }), { earn: 8837.63, ded: 0, net: 8837.63 }, 'a payslip adds up'); eq(H.slip({ gross: 1000, arrears: 100, bonus: 50, net: 900 }).ded, 250, 'whatever the deductions are');
console.log(ok + ' passed, ' + bad + ' failed'); process.exit(bad ? 1 : 0);
