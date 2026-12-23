// node app/tests/pl22pure_test.js — project calendar, budget versions, outside-counsel invoice checks worked by hand (must say 0 failed)
const { PLC, PLB, LGF } = require('../src/pl22pure.js');
const CPM = require('../src/cpm.js');
let pass = 0, fail = 0;
const ok = (c, n, x) => { if (c) pass++; else { fail++; console.log('FAIL', n, x === undefined ? '' : JSON.stringify(x)); } };

// calendar: Sunday–Thursday; 2027-01-03 is a Sunday. Week 3–9 Jan: 5 working days.
const cal = { days: [0, 1, 2, 3, 4], off: [], on: [] };
ok(PLC.workdays('2027-01-03', '2027-01-09', cal) === 5, 'calendar: a Sunday–Thursday week has 5 working days');
ok(PLC.workdays('2027-01-03', '2027-01-09', Object.assign({}, cal, { off: ['2027-01-05'] })) === 4, 'calendar: a project day off takes one away');
ok(PLC.workdays('2027-01-03', '2027-01-09', Object.assign({}, cal, { on: ['2027-01-08'] })) === 6, 'calendar: an extra working Friday adds one');
ok(PLC.workdays('2027-01-03', '2027-01-09', Object.assign({}, cal, { off: ['2027-01-05'], on: ['2027-01-05'] })) === 5, 'calendar: a holiday worked on site counts as a working day');
ok(PLC.workdays('2027-01-03', '2027-01-09', null) === 7 && PLC.workdays('2027-01-09', '2027-01-03', cal) === 0, 'calendar: no calendar = calendar days; a reversed period = 0');
// the critical path counts the same way: 3 working days from Thursday 7 Jan end on Sunday 10 Jan, or on Friday 8 Jan when Friday is worked
const r = CPM.run([{ id: 'A', dur: 3, deps: [] }]);
ok(CPM.dates(r, '2027-01-06', [{ id: 'A', dur: 3 }], cal).A.end === '2027-01-10', 'cpm: three working days Wed–Thu–Sun');
ok(CPM.dates(r, '2027-01-06', [{ id: 'A', dur: 3 }], Object.assign({}, cal, { on: ['2027-01-08'] })).A.end === '2027-01-08', 'cpm: an extra working Friday shortens it');

// claims: notice within the contract's period (the period is the company's entry)
ok(PLC.noticeLate({ aware_on: '2027-01-01', notice_days: 28, notice_on: '2027-01-29' }, '2027-02-10').late === false, 'claim: notice on day 28 of 28 is in time');
ok(PLC.noticeLate({ aware_on: '2027-01-01', notice_days: 28, notice_on: '2027-01-30' }, '2027-02-10').late === true, 'claim: day 29 is late');
ok((x => x.late && !x.sent && x.due === '2027-01-29')(PLC.noticeLate({ aware_on: '2027-01-01', notice_days: 28 }, '2027-02-10')), 'claim: not sent and past the period');
ok(PLC.noticeLate({ aware_on: '2027-01-01' }, '2027-02-10') === null, 'claim: no period entered, nothing to judge');

// budget versions
const v1 = [{ type: 'material', name: 'مواد', amount: 60000 }, { type: 'labor', name: 'عمالة', amount: 50000 }];
const v2 = [{ type: 'material', name: 'مواد', amount: 65000 }, { type: 'labor', name: 'عمالة', amount: 50000 }, { type: 'equipment', name: 'رافعة', amount: 8000 }];
const d = PLB.diff(v1, v2);
ok(d.length === 2 && d[0].kind === 'added' && d[0].delta === 8000 && d[1].kind === 'changed' && d[1].delta === 5000, 'budget: one line added, one changed, the unchanged one left out', d);
ok(PLB.diff(v2, v1).some(x => x.kind === 'removed' && x.delta === -8000) && PLB.total(v2) - PLB.total(v1) === 13000, 'budget: removed lines and totals');

// outside counsel: rates partner 1,000 / lawyer 500 per hour, capped at 10,000
const T = { basis: 'capped', cap_amount: 10000, valid_from: '2027-01-01', valid_to: '2027-03-31', status: 'approved', rates: [{ role: 'شريك', rate: 1000 }, { role: 'محام', rate: 500 }] };
const L = [{ worked_on: '2027-01-10', person: 'أ. خالد', role: 'شريك', description: 'مذكرة دفاع', hours: 2, rate: 1200 },
  { worked_on: '2027-01-10', person: 'أ. سارة', role: 'محام', description: 'بحث', hours: 3, rate: 500 },
  { worked_on: '2027-01-11', person: 'متدرب', role: 'متدرب', description: 'تصوير', hours: 1, rate: 300 },
  { kind: 'expense', description: 'رسوم ترجمة', amount: 200 }];
const c = LGF.check(L, T, 0);
ok(c.claimed === 4400 && c.expected === 3700, 'counsel: claimed 4,400, the terms allow 3,700 (2h × 1,000 + 3h × 500 + expense 200)', c);
ok(c.lines[0].flags.join() === 'rate_above' && c.lines[0].expected === 2000 && c.lines[1].flags.length === 0 && c.lines[2].flags.join() === 'no_rate', 'counsel: rate above the agreed one; a role not agreed', c.lines);
ok(c.flags.join() === 'line_flags', 'counsel: the invoice is flagged when a line is');
const c2 = LGF.check([L[1], { worked_on: '2027-01-12', person: 'أ. خالد', role: 'شريك', description: 'جلسة', hours: 6, rate: 1000 }], T, 3700, [L[1]]);
ok(c2.flags.includes('over_cap') && c2.expected === 6300 && c2.lines[0].flags.includes('duplicate'), 'counsel: over the cap with what was approved before (3,700 + 7,500 > 10,000; 6,300 left); a line billed before is a duplicate', c2);
ok(LGF.check([{ worked_on: '2027-04-02', role: 'محام', hours: 1, rate: 500 }], T, 0).lines[0].flags.join() === 'out_of_period', 'counsel: work outside the period of the terms');
ok(LGF.check([{ role: 'محام', hours: 2, rate: 500, amount: 1200 }], T, 0).lines[0].flags.includes('math'), 'counsel: hours × rate does not match the amount');
const F = { basis: 'fixed', fixed_amount: 20000, status: 'approved', rates: [] };
ok((x => x.flags.includes('over_fixed') && x.expected === 5000)(LGF.check([{ kind: 'fixed', description: 'الدفعة الثانية', amount: 8000 }], F, 15000)), 'counsel: a fixed fee: only what is left of it (20,000 − 15,000)');
ok(LGF.check(L, null, 0).flags.includes('no_terms') && LGF.check(L, Object.assign({}, T, { status: 'draft' }), 0).flags.includes('terms_not_approved'), 'counsel: no terms, or terms not approved yet');

console.log(`${pass} passed, ${fail} failed`);
if (fail) process.exit(1);
