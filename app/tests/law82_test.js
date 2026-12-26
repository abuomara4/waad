// node app/tests/law82_test.js — 0382: training units, the disclosure sheet, the tender papers of Art. 15, wave 25 (must say 0 failed)
const L = require('../src/law82pure.js');
let pass = 0, fail = 0; const ok = (c, n) => { if (c) pass++; else { fail++; console.log('FAIL', n); } }, eq = (a, b, n) => ok(JSON.stringify(a) === JSON.stringify(b), n + ' ' + JSON.stringify(a));
// the guide's table of units; the same cases as the database test
eq([L.units('course', 2), L.units('workshop', 16), L.units('lecture', 1), L.units('mentoring', 2), L.units('elearning', 4), L.units('study', 99, 1), L.units('ojt', 99, 5), L.units('rotation', null, 2.5)], [1, 8, 0.5, 1, 1, 2, 2, 1], 'units by kind');
eq([L.units('ojt', 8, null), L.units('ojt', 8, ''), L.units('', 8, 1), L.units('course', '', 5), L.units('elearning', null)], [null, null, null, null, null], 'what is missing is not guessed');
const sql = require('fs').readFileSync(require('path').join(__dirname, '../../supabase/migrations/0382_rules_january_2027.sql'), 'utf8');
ok(sql.includes(`check (kind in (${Object.keys(L.KINDS).map(k => `'${k}'`).join(',')}))`), 'the database knows the same kinds'); ok(L.PAPERS.every(p => sql.includes(`'${p[1]}'`) || ['cr'].includes(p[1])), 'and the same papers');
// the sheet
const d = o => Object.assign({ saudi: 2, other: 1, avg: 50, hours: 100, cost: 1000, pay: true, wage: { total: 200000, complete: true, left: [], used: 200000, pct: 0.5 }, gaps: [], plan: { n: 0, titles: [] } }, o);
let s = L.sheet(d()); eq([s.now.workers, s.now.hours, s.now.cost, s.now.wages, s.now.pct], [[2, 1], 2, 1000, 200000, 0.5], 'this year');
ok(['st_s', 'st_o', 'gr_s', 'gr_o', 'n_wk_s', 'n_budget', 'n_wages', 'n_kinds'].every(k => s.miss.includes(k)) && !s.miss.includes('wages') && s.now.students[0] === null, 'what Waad does not hold is named, not zero');
s = L.sheet(d({ wage: { total: 150000, complete: false, left: [{ m: 12, st: 'draft' }], used: null, pct: null } })); ok(s.now.wages === null && s.now.pct === null && s.miss.includes('wages'), 'something left out of the wages: no share, whatever the total');
s = L.sheet(d({ pay: false, wage: null })); ok(s.now.wages === null && s.miss.includes('wages'), 'no wages for who may not see them');
s = L.sheet(d({ wage: { total: 1, complete: false, left: [{}], own: 400000, used: 400000, pct: 0.25 } }), { st_s: 0, st_o: 0 }); eq([s.now.wages, s.now.pct, s.now.students], [400000, 0.25, [0, 0]], 'the figure the database says to use, a written zero is a zero'); ok(!s.miss.includes('st_s') && !s.miss.includes('wages'), 'and not missing');
s = L.sheet(d({ plan: { n: 2, budget: 5000, no_budget: 0, titles: [{ t: 'أ' }, { t: 'ب' }] } }), { n_wages: 1000000 }); eq([s.next.budget, s.next.pct, s.next.kinds], [5000, 0.5, 'أ، ب'], 'next year from the plan');
s = L.sheet(d({ plan: { n: 2, budget: 5000, no_budget: 1, titles: [] } })); ok(s.next.budget === null && s.miss.includes('n_budget'), 'a plan with a programme without budget is not a total');
s = L.sheet(d({ gaps: [{ kind: true, hours: true, open: 2 }, { kind: true, cost: true, open: 0 }], avg: 0 })); eq([s.fix, s.now.hours], [[['hours', 1], ['kind', 2], ['cost', 1], ['open', 1]], null], 'what to complete in the trainings; nobody employed, no average');
// the papers: the day before, the last day, the day after
const doc = (k, e, b) => ({ doc_type: k, expiry_date: e, branch_id: b || null }), st = (ds, on, day, k) => (L.bid(ds, on, day).find(r => r.k === k) || {}).st;
eq(['2027-01-09', '2027-01-10', '2027-01-11'].map(x => st([doc('gosi', '2027-01-10')], {}, x, 'gosi')), ['ok', 'ok', 'expired'], 'good on its last day');
eq([st([], {}, '2027-01-01', 'zakat'), st([doc('zakat', null)], {}, '2027-01-01', 'zakat'), st([doc('zakat', '2028-01-01', 'b')], {}, '2027-01-01', 'zakat'), st([doc('zakat', '2026-01-01'), doc('zakat', '2028-01-01')], {}, '2027-01-01', 'zakat')], ['missing', 'nodate', 'branch', 'ok'], 'missing, without a date, of a branch only, the latest one counts');
eq(L.bid([], {}, 'x').map(r => r.k), ['cr', 'zakat', 'gosi', 'chamber', 'saudization', 'wage_cert'], 'the papers of every tender'); eq(L.bid([], { build: 1, eng: 1, classification: 1, local: 1, licence: 1, sme: 1 }, 'x').length, 12, 'and those of some works');
ok(!L.bidReady(L.bid([], {}, 'x')) && L.bidReady(L.bid(['cr', 'zakat', 'gosi', 'chamber', 'saudization', 'wage_cert'].map(k => doc(k, '2027-12-31')), {}, '2027-01-01')), 'ready only when every paper is good');
// the commercial register: no end date, a yearly confirmation; the day before, the day, the day after
const cr = (o, day = '2027-01-10') => st([Object.assign(doc('cr', null), o)], {}, day, 'cr');
eq([cr({ confirm_due: '2027-01-11' }), cr({ confirm_due: '2027-01-10' }), cr({ confirm_due: '2027-01-09' }), cr({}), cr({ expiry_date: '2026-01-01', confirm_due: '2028-01-01' }), cr({ expiry_date: '2026-01-01' }), cr({ expiry_date: '2028-01-01' })], ['ok', 'ok', 'confirm', 'ask', 'ok', 'expired', 'ok'], 'the register');
const r0 = L.bid([doc('cr', null)].concat(['zakat', 'gosi', 'chamber', 'saudization', 'wage_cert'].map(k => doc(k, '2027-12-31'))), {}, '2027-01-01'); ok(L.bidBad(r0) === 0 && !L.bidReady(r0), 'its confirmation not known: neither missing nor ready');
// wave 25: more than 187,500, not equal to it
eq([187499.99, 187500, 187500.01].map(v => L.wave([{ year: 2024, std: v }]).st), ['ask', 'ask', 'over'], 'the limit itself is not over it');
eq(L.wave([{ year: 2022, std: 200000 }, { year: 2023, std: null }, { year: 2025, std: 190000 }]).years, [2022, 2025], 'any of the years'); eq(L.wave([{ year: 2023, std: 100000, zero: 100000 }]), { st: 'maybe', years: [2023] }, 'only with zero-rated sales: a question');
eq([L.wave([]).st, L.wave(null).st, L.wave([{ year: 2022, std: null, zero: null }]).st], ['ask', 'ask', 'ask'], 'nothing held never means «not included»');
console.log(`law82_test: ${pass} passed, ${fail} failed`); process.exit(fail ? 1 : 0);
