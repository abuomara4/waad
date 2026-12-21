// Tests for the pure helper of app/src/grc7.js (0307): the audit sample size, the same rule as the database's audit_sample_size.
// Run: node app/tests/gov7_test.js   (must end with "0 failed")
const fs = require('fs'), path = require('path'), vm = require('vm');
let pass = 0, fail = 0;
const ok = (c, name) => { if (c) pass++; else fail++; console.log((c ? 'PASS ' : 'FAIL ') + name); };
const src = fs.readFileSync(path.join(__dirname, '../src/grc7.js'), 'utf8'), i = src.indexOf('function sampleSize7'), ctx = {};
vm.createContext(ctx); vm.runInContext(src.slice(i, src.indexOf('\n}', i) + 2) + '\nthis.f = sampleSize7;', ctx);
const f = ctx.f;
ok(f(1000, 95, 5, 0) === 56, 'no error expected, 95% confidence, 5% tolerable, 1,000 records: 56');
ok(f(1e7, 95, 5, 0) === 59, 'a very large population: 59, the known discovery size');
ok(f(1e7, 95, 5, 1) === 93 && f(1e7, 95, 5, 0.5) === 93, 'one error expected: 93, the known binomial size');
ok(f(1e7, 95, 5, 4.9) === Infinity, 'rates too close: no sample size');
ok(f(10, 95, 5, 0) <= 10, 'never more than the population');
ok(f(1000, 99, 5, 0) > f(1000, 95, 5, 0) && f(1000, 95, 5, 1) > f(1000, 95, 5, 0), 'more confidence or more expected error: a larger sample');
ok(f(1000, 95, 5, 5) === null && f(1000, 80, 5, 0) === null && f(0, 95, 5, 0) === null, 'impossible inputs give nothing');
console.log(`${pass} passed, ${fail} failed`); process.exit(fail ? 1 : 0);
