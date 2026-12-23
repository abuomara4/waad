// node app/tests/salesfix_test.js — 0341 plain logic (must say 0 failed)
const SFX = require('../src/salesfixpure.js');
let pass = 0, fail = 0;
const ok = (c, n, x) => { if (c) pass++; else { fail++; console.log('FAIL', n, x === undefined ? '' : JSON.stringify(x)); } };
const eq = (a, b) => JSON.stringify(a) === JSON.stringify(b);

// the offline queue: two copies (browser storage and its mirror) joined, nothing lost, nothing twice
const a = [{ id: 'x1', at: '2026-12-23T08:00:00Z', kind: 'pos' }, { id: 'x3', at: '2026-12-23T10:00:00Z', kind: 'pos' }];
const b = [{ id: 'x2', at: '2026-12-23T09:00:00Z', kind: 'clock' }, { id: 'x1', at: '2026-12-23T08:00:00Z', kind: 'pos' }];
ok(eq(SFX.offMerge(a, b).map(x => x.id), ['x1', 'x2', 'x3']), 'offline: the union of both copies, oldest first, each once', SFX.offMerge(a, b));
ok(eq(SFX.offMerge(null, b).map(x => x.id), ['x1', 'x2']) && SFX.offMerge(null, undefined).length === 0, 'offline: a missing copy is empty');
ok(SFX.offMerge([{ at: 'z' }, { id: 'k', at: 'a' }], []).length === 1, 'offline: an entry without its id is dropped (the server could not tell it from another)');

// the picker filter
const R = [{ v: '1', t: 'مؤسسة الأمل للتجارة' }, { v: '2', t: 'شركة إبداع' }, { v: '3', t: 'Ahmed Trading 0551234567' }, { v: '4', t: 'مكتبة الهدى' }];
ok(eq(SFX.findMatch(R, 'امل').map(r => r.v), ['1']), 'search: «امل» finds «الأمل» (alef with hamza)');
ok(eq(SFX.findMatch(R, 'ابداع').map(r => r.v), ['2']), 'search: «ابداع» finds «إبداع»');
ok(eq(SFX.findMatch(R, 'الهدي').map(r => r.v), ['4']), 'search: «ى» and «ي» are one letter');
ok(eq(SFX.findMatch(R, 'ahmed ٠٥٥١').map(r => r.v), ['3']), 'search: words in any order, Arabic digits match');
ok(SFX.findMatch(R, '  ').length === 4 && SFX.findMatch(R, 'غير موجود').length === 0, 'search: an empty query keeps all, a wrong one none');

// serial numbers typed or pasted
ok(eq(SFX.snParse('A1\nA2, A3،A2\n\n  A4 '), ['A1', 'A2', 'A3', 'A4']), 'serials: lines, commas, Arabic commas; each once');
ok(eq(SFX.snParse(''), []), 'serials: nothing typed');

// the shop's IBAN
ok(SFX.ibanNorm('sa03 8000 0000 6080 1016 7519') === 'SA0380000000608010167519', 'IBAN: spaces and small letters accepted, check digits right');
ok(SFX.ibanNorm('SA0380000000608010167518') === null, 'IBAN: a wrong digit is caught by the check digits');
ok(SFX.ibanNorm('AE070331234567890123456') === null && SFX.ibanNorm('SA12') === null, 'IBAN: Saudi only, 24 characters');

console.log(`salesfix: ${pass} passed, ${fail} failed`);
if (fail) process.exit(1);
