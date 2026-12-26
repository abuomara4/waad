// node app/tests/imp66_test.js — 0366 the checks of the file imports and the Riyadh clock (must say 0 failed)
const I = require('../src/imp66pure.js'), fs = require('fs'), path = require('path');
let pass = 0, fail = 0;
const ok = (c, n, x) => { if (c) pass++; else { fail++; console.log('FAIL', n, x === undefined ? '' : JSON.stringify(x)); } };
ok(I.dateOk('2026-02-28') && I.dateOk('2028-02-29') && !I.dateOk('2026-02-30') && !I.dateOk('2026-13-01') && !I.dateOk('2027-02-29') && !I.dateOk('') && !I.dateOk('30/2/2026') && !I.dateOk('0026-01-01'), 'date: only a day that exists');
ok(I.days('2026-01-01', '2026-06-30') === 180, 'days between two dates');
ok(['0500000001', '500000001', '+966500000001', '966500000001', '00966500000001', '050 000 0001', '050-000-0001', '9660500000001'].every(p => I.phoneOk(I.phone(p))), 'mobile: the ways people write it are taken');
ok(!I.phoneOk(I.phone('12345')) && !I.phoneOk(I.phone('0112345678')) && !I.phoneOk(I.phone('05000000011')) && I.phone('12345') === '12345', 'mobile: a wrong one stays wrong');
ok(I.mailOk('a@b.sa') && !I.mailOk('not-an-email') && !I.mailOk('a b@c.d'), 'e-mail');
ok(I.phoneKey('0500001025') === I.phoneKey('+966500001025') && I.phoneKey('0251') === '0251', 'mobile search key');
const R = (row, emp_no, national_id, iban, x) => Object.assign({ row, emp_no, name: 'م' + emp_no, national_id, iban, hire_date: '2025-01-01' }, x);
let m = I.twice([R(2, '1', '1000000001', 'SA1'), R(3, '2', '1000000001', 'SA2'), R(4, '3', '1000000003', 'SA2'), R(5, '4', '', '')], []);
ok(m.get(2).errs.length === 1 && m.get(3).errs.length === 1 && m.get(2).errs[0].includes('السطر 3') && m.get(3).errs[0].includes('السطر 2'), 'one ID twice in the file: both rows, each names the other', [...m]);
ok(m.get(3).warns.length === 1 && m.get(4).warns.length === 1 && !m.get(4).errs.length && !m.has(5), 'one IBAN twice: a warning on both, never an error; empty values are not the same person');
m = I.twice([R(2, '9', '1000000001', 'SA1')], [{ emp_no: '1', name: 'سابق', national_id: '1000000001', iban: 'SA1', hire_date: '2020-01-01', end_date: '2024-12-31' }]);
ok(!m.get(2).errs.length && m.get(2).warns.length === 2, 'a former employee hired again: a warning');
m = I.twice([R(2, '9', '1000000001', '')], [{ emp_no: '1', name: 'حالي', national_id: '1000000001', hire_date: '2020-01-01' }]);
ok(m.get(2).errs.length === 1 && m.get(2).errs[0].includes('(1)'), 'the ID of someone who works here: an error');
ok(!I.twice([R(2, '1', '1000000001', 'SA1')], [{ emp_no: '1', name: 'هو', national_id: '1000000001', iban: 'SA1' }]).size, 'the update file: a person is not his own double');
ok(!I.twice([R(2, '1', '1•••••••01', '')], [{ emp_no: '2', name: 'x', national_id: '1•••••••01' }]).size, 'masked numbers are not compared');
const A = { 1120: { type: 'asset' }, 3200: { type: 'equity' }, 4100: { type: 'rev' }, 5100: { type: 'exp' }, 1000: { type: 'asset', is_header: true }, 1200: { type: 'asset' } };
const O = [{ t: 'acc', a: '1120', d: 100, c: 0 }, { t: 'acc', a: '4100', d: 0, c: 900 }, { t: 'acc', a: '5100', d: 650, c: 0 }, { t: 'acc', a: '1000', d: 1, c: 0 }, { t: 'acc', a: '9999', d: 1, c: 0 }, { t: 'acc', a: '1200', d: 1, c: 0 },
  { t: 'item', code: 'P1', qty: 0, cost: 1 }, { t: 'item', code: 'NO', qty: 1, cost: 1 }, { t: 'cust', name: 'عميل', amount: 0 }, { t: 'supp', name: 'مورد', amount: 5, branch: 'xx' }];
ok(I.opening(O, A, new Set(['P1']), new Set(['RUH'])).map(x => x.i + x.why).join() === '1pl,2pl,3header,4missing,5detail,6amount,7item,8amount,9branch', 'opening balances: every refused row at once', I.opening(O, A, new Set(['P1']), new Set(['RUH'])));
let y = I.yearResult(O.slice(0, 3), A);
ok(y.result === 250 && y.rows.length === 2 && y.rows[1].a === '3200' && y.rows[1].c === 250 && y.rows[1].d === 0, 'mid-year: income and expenses become the profit on retained earnings', y);
y = I.yearResult([{ t: 'acc', a: '5100', d: 10.1, c: 0, branch: 'RUH' }, { t: 'acc', a: '4100', d: 0, c: 0.2, branch: 'JED' }], A);
ok(y.rows.length === 2 && y.rows.find(r => r.branch === 'RUH').d === 10.1 && y.rows.find(r => r.branch === 'JED').c === 0.2 && y.result === -9.9, 'a loss is a debit, each branch on its own', y);
// saT (core.js): whatever offset the database writes, the screen says Riyadh time
const core = fs.readFileSync(path.join(__dirname, '../src/core.js'), 'utf8'), saT = new Function(core.match(/^const saT = [\s\S]*?\n[\s\S]*?\n[^\n]*\};$/m)[0] + ' return saT;')();
ok(saT('2026-12-26T01:48:00+00:00') === '2026-12-26 04:48' && saT('2026-12-26T01:48:00.123456+00:00') === '2026-12-26 04:48' && saT('2026-12-26T01:48:00Z') === '2026-12-26 04:48' && saT('2026-12-26 01:48:00+00') === '2026-12-26 04:48', 'clock: UTC becomes Riyadh time');
ok(saT('2026-12-26T04:48:00+03:00') === '2026-12-26 04:48' && saT('2026-12-25T22:30:00+00:00').slice(0, 10) === '2026-12-26', 'clock: Riyadh time stays, and a late evening in UTC is the next day');
ok(saT('2026-12-26T10:00:00') === '2026-12-26 10:00' && saT('2026-12-26') === '2026-12-26' && saT(null) === '' && saT(undefined) === '' && saT('—') === '—', 'clock: a day or a time without an offset is left alone');
const cut = fs.readdirSync(path.join(__dirname, '../src')).filter(f => /\.js$/.test(f) && !/i18n|assistant_|pure/.test(f)).flatMap(f => (fs.readFileSync(path.join(__dirname, '../src', f), 'utf8').match(/String\((?:[a-zA-Z_]\w*\.)+(?:\w+_at|at)(?: \|\| '')?\)\.slice\((?:0|11), ?1[06]\)/g) || []).map(x => f + ' ' + x));
ok(!cut.length, 'clock: no screen cuts a moment as the database wrote it', cut.slice(0, 5));
console.log(`${pass} passed, ${fail} failed`); process.exit(fail ? 1 : 0);
