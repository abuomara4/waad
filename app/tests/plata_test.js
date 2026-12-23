// node app/tests/plata_test.js — 0332 masked values, the security feed file (JSON Lines, CEF, CSV), the bell's notification categories (must say 0 failed)
const P = require('../src/plata_pure.js');
let pass = 0, fail = 0;
const ok = (c, n, x) => { if (c) pass++; else { fail++; console.log('FAIL', n, x === undefined ? '' : JSON.stringify(x)); } };

ok(P.sensMask('iban', 'SA03 8000 0000 6080 1016 7519') === 'SA' + '•'.repeat(18) + '7519', 'IBAN: country and last four', P.sensMask('iban', 'SA0380000000608010167519'));
ok(P.sensMask('national_id', '1012345678') === '••••••5678', 'ID: last four');
ok(P.sensMask('basic', '8000') === '••••' && P.sensMask('basic', '') === '' && P.sensMask('iban', null) === '', 'money: nothing shown; empty stays empty');

const ev = [{ ts: '2026-12-01T10:00:00+03:00', src: 'signin', rid: '7', actor: 'u1', actor_name: null, action: 'login_failed', entity: 'password', entity_id: null, ip: '1.2.3.4', detail: 'Mozilla' },
  { ts: '2026-12-01T11:00:00+03:00', src: 'change', rid: '9', actor: 'u2', actor_name: null, action: 'delete', entity: 'parties', entity_id: 'x|y=z', ip: null, detail: '=cmd' }];
const jl = P.siemText(ev, 'jsonl', 'شركة').trim().split('\n');
ok(jl.length === 2 && JSON.parse(jl[0]).company === 'شركة' && JSON.parse(jl[1]).action === 'delete', 'JSON Lines: one event a line with the company');
const cef = P.siemText(ev, 'cef', 'A|B').trim().split('\n');
ok(cef[0].startsWith('CEF:0|Waad|Waad|1|signin:login_failed|') && /\|5\|rt=1796108400000 /.test(cef[0]), 'CEF: header, failed sign-in severity 5, time in ms', cef[0]);
ok(cef[1].includes('cs2=x|y\\=z') && cef[1].includes('cs3=A|B') && /\|4\|/.test(cef[1]), 'CEF: = escaped in extensions, a deletion is severity 4', cef[1]);
const csv = P.siemText(ev, 'csv', 'x');
ok(csv.startsWith('\ufefftime,source') && csv.includes(`"'=cmd"`), 'CSV: header and a formula-like cell neutralised');
ok(P.siemText([], 'jsonl', 'x') === '' && P.siemText([], 'cef', 'x') === '', 'nothing to write: an empty file');

ok(P.notifCatOf('#/approvals') === 'approvals' && P.notifCatOf('#/payroll/abc') === 'payroll' && P.notifCatOf('#/requests?x=1') === 'myreq', 'bell links to categories');
ok(P.notifCatOf('#/items') === 'other' && P.notifCatOf('') === 'other', 'an unknown link is «other» (#/it does not catch #/items)');
ok(P.NOTIF_CATS.map(c => c[0]).join() === 'approvals,myreq,payroll,docs,chat,ann,visitors,reminders,gov,it,finance,other', 'categories in step with notif_cats() in 0332');
console.log(`plata: ${pass} passed, ${fail} failed`);
if (fail) process.exit(1);
