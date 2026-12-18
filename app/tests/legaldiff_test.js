// node app/tests/legaldiff_test.js — contract version comparison (0291), must say 0 failed
const D = require('../src/legaldiff.js');
let pass = 0, fail = 0;
const ok = (c, n, x) => { if (c) pass++; else { fail++; console.log('FAIL', n, x === undefined ? '' : JSON.stringify(x)); } };
const back = (r, side) => r.filter(([t]) => t === '=' || t === side).map(([, s]) => s).join('');

const a = 'يلتزم المورد بالتسليم خلال ثلاثين يوما من تاريخ أمر الشراء.';
const b = 'يلتزم المورد بالتسليم خلال خمسة وأربعين يوما من تاريخ أمر الشراء.';
const r = D.diff(a, b);
ok(back(r, '-') === a && back(r, '+') === b, 'both texts are rebuilt exactly from the runs', r);
ok(r.some(([t, s]) => t === '-' && s.includes('ثلاثين')) && r.some(([t, s]) => t === '+' && s.includes('خمسة وأربعين')), 'the changed words are marked', r);
ok(D.stats(r).removed === 1 && D.stats(r).added === 2, 'one word out, two words in', D.stats(r));
ok(D.stats(D.diff(a, a)).same && D.diff(a, a).length === 1, 'the same text has no change');
ok(D.stats(D.diff('البند الأول\nالبند   الثاني', 'البند الأول\nالبند الثاني')).same, 'extra spaces are not a change');
ok(!D.stats(D.diff('سطر واحد', 'سطر\nواحد')).same, 'a new line is a change');
ok(D.diff('', 'نص جديد').length === 1 && D.diff('', 'نص جديد')[0][0] === '+', 'an empty first version: everything is added');
ok(D.diff('نص قديم', '')[0][0] === '-', 'an empty second version: everything is removed');
const x = 'المادة الأولى: التعريفات. المادة الثانية: مدة العقد سنة. المادة الثالثة: الدفع خلال 30 يوما.';
const y = 'المادة الأولى: التعريفات. المادة الثالثة: الدفع خلال 60 يوما. المادة الرابعة: السرية.';
const rx = D.diff(x, y);
ok(back(rx, '-') === x && back(rx, '+') === y, 'a removed article, a changed figure and an added article rebuild both texts', rx);
ok(rx.some(([t, s]) => t === '-' && s.includes('30')) && rx.some(([t, s]) => t === '+' && s.includes('60')), 'the figure 30 → 60 shows');
// a very large middle does not freeze the page: one removal, one addition
const big1 = Array.from({ length: 2500 }, (_, i) => 'كلمة' + i).join(' '), big2 = Array.from({ length: 2500 }, (_, i) => 'لفظ' + i).join(' ');
const rb = D.diff(big1, big2);
ok(rb.length === 2 && back(rb, '-') === big1 && back(rb, '+') === big2, 'over the size limit: whole removal and addition', rb.length);
const h = D.html([['=', 'أ<'], ['-', 'ب'], ['+', 'ج']], s => s.replace(/</g, '&lt;'));
ok(h.includes('أ&lt;') && /<del[^>]*>ب<\/del>/.test(h) && /<ins[^>]*>ج<\/ins>/.test(h), 'html marks removals and additions and escapes the text', h);
console.log(pass + ' passed, ' + fail + ' failed');
process.exit(fail ? 1 : 0);
