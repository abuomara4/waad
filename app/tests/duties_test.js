// node app/tests/duties_test.js — 0428: the rules of #/duties, their dates and their sums (must say 0 failed)
const D = require('../src/duties_lib.js'), P = require('../src/duties_docs.js'), fs = require('fs'), path = require('path');
let pass = 0, fail = 0; const ok = (c, n) => { if (c) pass++; else { fail++; console.log('FAIL', n); } }, eq = (a, b, n) => ok(JSON.stringify(a) === JSON.stringify(b), n + ' ' + JSON.stringify(a));
const AR = /[\u0621-\u064A]/, R = k => D.R.find(r => r.k === k), day = '2027-01-10';
const src = (k, o = {}) => ({ areas: Object.keys(D.AREAS), facts: o.fx || {}, rules: { [k]: { state: o.state || 'open', data: o.d || {} } }, log: (o.log || []).map(l => Object.assign({ rule: k, data: {} }, l)) });
const one = (k, o) => D.one(R(k), src(k, o), (o || {}).day || day), st = (k, o) => one(k, o).st;
// the catalog itself
eq([D.R.length, new Set(D.R.map(r => r.k)).size], [48, 48], 'forty-eight rules, each once');
const sql = fs.readFileSync(path.join(__dirname, '../../supabase/migrations/0428_company_duties.sql'), 'utf8');
const area = {}; for (const m of sql.matchAll(/when p_rule in \(([^)]*)\) then '(\w+)'/g)) m[1].split(',').forEach(x => { area[x.trim().replace(/'/g, '')] = m[2]; });
eq(D.R.filter(r => area[r.k] !== r.a).map(r => r.k), [], 'the database gives each rule to the same part'); eq(Object.keys(area).length, 48, 'and knows no other');
D.SAUDI_JOBS.forEach(j => ok(sql.includes(`'${j}'`), 'the database knows the occupation ' + j)); eq(D.SAUDI_JOBS.length, 18, 'the eighteen occupations of Article 36');
const two = (a, w) => ok(Array.isArray(a) && a.length === 2 && AR.test(a[0]) && !AR.test(a[1]) && a[1].trim().length > 1, 'Arabic and English: ' + w);
D.R.forEach(r => { two(r.t, r.k); two(r.n, r.k + ' n'); if (r.p) two(r.p, r.k + ' p'); ok(r.u.length && r.u.every(u => /^https:\/\/([\w.-]+\.)?(gov\.sa|nca\.gov\.sa)\//.test(u[2])), r.k + ' official source'); r.u.forEach(u => two(u.slice(0, 2), r.k + ' u'));
  (r.f || []).concat((r.b || [])).forEach(c => two(c[1], r.k + '.' + c[0])); if (r.b) { two(r.log, r.k + ' log'); ok(r.b.some(c => c[0] === 'on_date' && c[3]), r.k + ': a line has its day'); ok(r.b.some(c => ['name', 'employee_id'].includes(c[0]) && c[3]), r.k + ': a line has its name'); }
  ok(!/—/.test(JSON.stringify([r.t, r.n, r.p])), r.k + ' no dash'); if (r.print) ok(!!P[r.print], r.k + ' has its form');
  const z = D.one(r, { areas: [], facts: {}, rules: {}, log: [] }, day); ok(['late', 'ask', 'soon', 'todo', 'ok', 'na'].includes(z.st), r.k + ' an empty company does not break it'); z.facts.forEach(f => two(f.l, r.k + ' fact')); });
Object.values(P).forEach(d => { two(d.t, 'form'); JSON.stringify(d.p).length > 400 || ok(false, 'form too short'); });
// days
eq([D.workdays('2027-01-07', 1), D.workdays('2027-01-07', 3), D.workdays('2027-01-03', 10)], ['2027-01-10', '2027-01-12', '2027-01-17'], 'working days jump Friday and Saturday');
eq([D.months('2026-08-31', 6), D.months('2024-02-29', 12), D.months('2026-12-31', 6)], ['2027-02-28', '2025-02-28', '2027-06-30'], 'months stay inside the month');
eq([D.lastYearEnd('2027-01-10', 12), D.lastYearEnd('2027-01-10', 3), D.lastYearEnd('2026-12-31', 12), D.lastYearEnd('2027-03-01', 2)], ['2026-12-31', '2026-03-31', '2025-12-31', '2027-02-28'], 'the last closed year');
const inc = o => D.incidentDue(Object.assign({ on: '2027-01-07', kind: 'injury', sev: 'medical' }, o));
eq([inc({ death: true }), inc({ sev: 'serious' }), inc({}), inc({ kind: 'near_miss' })], ['2027-01-08', '2027-01-12', '2027-01-14', '2027-01-17'], 'death 24 hours, serious 3 working days, others 7, near miss 10');
// occupations
ok(D.reserved('أمين صندوق') && D.reserved(' كاتب  إستقبال عام ') && !D.reserved('محاسب') && !D.reserved('') && !D.reserved(null), 'a reserved occupation in any spelling');
eq([st('saudi_jobs', { fx: { saudi_jobs: [{ id: 1 }] } }), st('saudi_jobs', { fx: { saudi_jobs: [] } })], ['late', 'ok'], 'one non-Saudi is enough');
// 4% and 2%: the limits themselves
const need = (k, fx, log) => { const f = one(k, { fx, log }).facts; return f[f.length - 1].v; };
eq([st('disabled', { fx: { staff: 24 } }), need('disabled', { staff: 25 }), need('disabled', { staff: 26, disabled: 1 }), need('disabled', { staff: 50, disabled: 2 })], ['na', 1, 1, 0], 'four in a hundred from 25 workers');
eq([st('coop', { fx: { staff: 49 } }), need('coop', { staff: 50 }), need('coop', { staff: 51 }, [{ name: 'أ', on_date: '2027-01-03' }]), need('coop', { staff: 100 }, [{ name: 'أ', on_date: '2026-12-31' }])], ['na', 1, 1, 2], 'two in a hundred from 50, this year only');
eq([D.specialists(49, 50), D.specialists(50, 50), D.specialists(51, 50), D.specialists(100, 100), D.specialists(101, 100)], [0, 1, 2, 1, 2], 'safety specialists');
eq(one('safety_staff', { fx: { staff: 200 }, d: { listed: 'yes', n: 4, s: 2 } }).facts.map(f => f.v), [200, 4, 0, 1], 'seventy in a hundred of them Saudis');
eq([st('childcare', { fx: { women: 49 } }), st('childcare', { fx: { women: 50 } }), st('childcare', { fx: { women: 50 }, d: { kids: 9 } }), st('childcare', { fx: { women: 50 }, d: { kids: 10 } }), st('childcare', { fx: { women: 50 }, d: { kids: 10, place: 'غرفة' } })], ['na', 'ask', 'na', 'late', 'ok'], 'fifty women and ten children');
// the wage file: the 30th day is in time, the 31st is late; an upload closes it
const runs = [{ ym: '2026-11', pay: '2026-12-11' }]; eq([st('wps_file', { fx: { runs } }), st('wps_file', { fx: { runs }, day: '2027-01-11' }), st('wps_file', { fx: { runs }, day: '2027-01-11', log: [{ name: '2026-11', on_date: '2027-01-05' }] })], ['soon', 'late', 'ok'], 'thirty days');
// registers with dates
const lg = (d, o) => [Object.assign({ id: 'x', name: 'أ', on_date: '2026-01-01', due_on: d }, o)];
eq([st('ajeer', { log: lg('2027-01-09', { data: { dir: 'in' } }) }), st('ajeer', { log: lg('2027-01-10', { data: { dir: 'in' } }) }), st('ajeer', { log: lg('2027-01-09', { data: { dir: 'in' }, closed_on: '2027-01-09' }) })], ['late', 'soon', 'ok'], 'a permit is good on its last day, and a closed line asks for nothing');
eq(one('fitness', { log: [{ id: 1, employee_id: 'e', on_date: '2025-01-01', due_on: '2026-01-01' }, { id: 2, employee_id: 'e', on_date: '2026-06-01', due_on: '2027-06-01' }] }).st, 'ok', 'only the newest examination counts');
eq(st('fitness', { fx: { joined: [{ id: 'n' }] } }), 'soon', 'somebody new without an examination');
eq([one('cr_change', { log: [{ id: 1, name: 'المدير', on_date: '2026-12-26' }] }).dues[0].d, st('cr_change', { log: [{ id: 1, name: 'المدير', on_date: '2026-12-26' }] }), st('cr_change', { log: [{ id: 1, name: 'المدير', on_date: '2026-12-25' }] })], ['2027-01-10', 'soon', 'late'], 'fifteen days');
const ej = w => one('ejar', { log: [{ id: 1, name: 'المكتب', ref: '1', on_date: '2026-04-01', data: Object.assign({ end: '2027-03-31' }, w ? { want: w } : {}) }] }); eq([ej().dues[0].d, ej().st, ej('renew').st], ['2027-01-30', 'soon', 'ok'], 'sixty days before the end, and nothing when it is to be renewed');
// the company
eq([st('half_capital', {}), st('half_capital', { d: { cap: 100000, loss: 49999 } }), st('half_capital', { d: { cap: 100000, loss: 50000 } }), one('half_capital', { d: { cap: 100000, loss: 50000, known: '2026-12-01' } }).dues[0].d, st('half_capital', { d: { cap: 100000, loss: 90000, known: '2026-10-01', met: '2026-11-01' } })], ['ask', 'ok', 'late', '2027-01-30', 'ok'], 'half the capital, sixty days'); eq(st('half_capital', { d: { cap: 100000, loss: 50000, known: '2027-01-09' } }), 'soon', 'not done until the partners are called');
eq([one('deposit', { d: { co: 'yes', y: 2025 } }).dues[0].d, st('deposit', { d: { co: 'yes', y: 2026 } }), st('deposit', { d: { co: 'no' } })], ['2027-06-30', 'ok', 'na'], 'six months after the year');
eq(one('assembly', { d: { llc: 'yes', on: '2027-06-20' } }).dues.map(d => d.d), ['2027-05-06', '2027-05-30', '2027-06-30'], 'forty-five and twenty-one days before the assembly');
eq([st('assembly', { d: { llc: 'yes', held: '2027-01-05' } }), st('assembly', { d: { llc: 'no' } })], ['ok', 'na'], 'held, or not a limited liability company');
eq([st('ubo', {}), st('ubo', { d: { apply: 'no' } }), one('ubo', { d: { apply: 'yes', on: '2026-01-09' }, log: [{ name: 'أ', on_date: '2020-01-01' }] }).st], ['ask', 'na', 'late'], 'confirmed every year');
eq([st('merger', {}), one('merger', { d: { plan: 'yes', on: '2027-06-30' } }).dues[0].d], ['na', '2027-04-01'], 'ninety days before');
// the sun: only in its season, only at the marked sites
const sun = (day, d) => st('sun', { day, fx: { noon: [{ site: 's1', n: 3 }] }, d }); eq([sun('2027-06-14', { open: 'yes', sites: ['s1'] }), sun('2027-06-15', { open: 'yes', sites: ['s1'] }), sun('2027-09-15', { open: 'yes', sites: ['s1'] }), sun('2027-09-16', { open: 'yes', sites: ['s1'] }), sun('2027-07-01', { open: 'yes', sites: ['s2'] }), sun('2027-07-01', { open: 'no' }), sun('2027-07-01', {})], ['soon', 'late', 'late', 'ok', 'ok', 'na', 'ask'], 'from 15 June to 15 September');
// night
const nt = (o, log) => st('night', { fx: { night: [Object.assign({ id: 'e', months: 1, short: 0 }, o)] }, d: { pay: 'allowance' }, log }); eq([nt({}), nt({ months: 3 }), nt({ months: 4 }), nt({ months: 4 }, [{ id: 1, employee_id: 'e', on_date: '2026-12-01' }]), nt({ months: 4 }, [{ id: 1, employee_id: 'e', on_date: '2026-12-01', due_on: '2027-01-09' }]), nt({ short: 1 }), st('night', { fx: { night: [] } })], ['ok', 'ok', 'late', 'ok', 'late', 'late', 'na'], 'three months, a consent that still stands, twelve hours');
// personal data and cybersecurity
eq([st('dpo', {}), st('dpo', { d: { pub: 'no', mon: 'no', sens: 'no' } }), st('dpo', { d: { sens: 'yes' } }), st('dpo', { d: { sens: 'yes', who: 'سعد' } })], ['ask', 'na', 'late', 'ok'], 'is an officer required');
eq([D.cyberClass(5, 2), D.cyberClass(6, null), D.cyberClass(5, 3), D.cyberClass(249, 200), D.cyberClass(251, 1), D.cyberClass(10, 200.1)], [null, 'b', 'b', 'b', 'a', 'a'], 'the two classes of the NCA document');
eq([st('ncnicc', { fx: { staff: 5 } }), st('ncnicc', { fx: { staff: 40 } }), st('ncnicc', { fx: { staff: 40 }, d: { told: 'yes', done: 25 } }), st('ncnicc', { fx: { staff: 40 }, d: { told: 'yes', done: 26 } }), st('ncnicc', { fx: { staff: 40 }, d: { told: 'no' } })], ['na', 'ask', 'late', 'ok', 'ok'], 'binding only on whom the Authority circulates it to');
eq(st('breach', { fx: { breaches: [{ no: 'B', by: '2027-01-09' }] } }), 'late', 'seventy-two hours passed');
eq(one('whistle', { fx: {} }).facts.length, 0, 'who does not handle reports is told nothing'); eq(st('whistle', { fx: { retal: 1 } }), 'late', 'who does is warned');
// what the user says wins, and a late date is never hidden by «not applicable» that Waad worked out itself
eq([st('ajeer', { state: 'na', log: lg('2020-01-01') }), st('keep', {}), st('discounts', { fx: { promos: 1 } }), st('discounts', { fx: { promos: 1 }, log: [{ name: 'أ', ref: '1', on_date: '2027-01-01', due_on: '2027-01-10' }] })], ['na', 'ok', 'late', 'ok'], 'the company\'s own word');
const a = D.all({ areas: ['fin'], facts: {}, rules: {}, log: [] }, day); eq(a.map(x => x.r.a), ['fin', 'fin'], 'only the parts one may see');
eq(JSON.parse(fs.readFileSync(path.join(__dirname, '../../site/kb/rasheed_duties.json'), 'utf8')), JSON.parse(JSON.stringify(require('../../site/duty_topics.js'))), 'Rasheed says what the rules say (node site/duty_topics.js)');
console.log(`duties_test: ${pass} passed, ${fail} failed`); process.exit(fail ? 1 : 0);
