// node app/tests/face62_test.js — 0362 face matching: what a comparison means, which photo is good enough (must say 0 failed)
const F = require('../src/face62pure.js');
let pass = 0, fail = 0;
const ok = (c, n, x) => { if (c) pass++; else { fail++; console.log('FAIL', n, x === undefined ? '' : JSON.stringify(x)); } };
const base = Array.from({ length: 128 }, (_, i) => (i % 2 ? 1 : -1) * 0.088), at = d => base.map((x, i) => i ? x : x + d), f = (tpl, w = 150, score = 0.9) => ({ w, score, tpl });
ok(F.tplOk(base) && F.tplOk(Float32Array.from(base)) && !F.tplOk(base.slice(1)) && !F.tplOk(null) && !F.tplOk(base.map(() => 0)) && !F.tplOk([NaN, ...base.slice(1)]) && !F.tplOk([3, ...base.slice(1)]) && !F.tplOk(['1', ...base.slice(1)]), 'tplOk: 128 finite numbers, not all zero');
ok(F.dist(base, base) === 0 && Math.abs(F.dist(base, at(0.3)) - 0.3) < 1e-9 && Number.isNaN(F.dist(base, [1])), 'dist: the straight distance; nothing to compare = NaN');
const j = d => F.judge([f(at(d))], base);
ok(j(0).result === 'match' && j(0.399).band === '0-0.4' && j(0.41).band === '0.4-0.5' && j(0.49).result === 'match', 'judge: below 0.5 is a match');
ok(j(0.51).result === 'unclear' && j(0.59).band === '0.5-0.6' && j(0.61).result === 'different' && j(1).band === '0.6+', 'judge: 0.5 to 0.6 is for a person to look at, from 0.6 (the library\'s limit) different');
ok(F.LIMIT === 0.6 && [0, .41, .55, .7].every(d => j(d).why === null), 'judge: a comparison carries no other reason');
ok(F.judge([], base).why === 'no_face' && F.judge(null, base).result === 'unclear', 'judge: no face is unclear, never different');
ok(F.judge([f(base), f(base, 140)], base).why === 'many_faces' && F.judge([f(at(0.1)), f(at(1), 40)], base).result === 'match' && F.judge([f(at(1), 40), f(at(0.1))], base).result === 'match', 'judge: two people are unclear; a small face behind does not count');
ok(F.judge([f(base)], null).result === 'unchecked' && F.judge([f([1])], base).why === 'model', 'judge: without a template nothing is claimed');
ok(F.enrolErr([f(base)], 360) === null && F.enrolErr([], 360) === 'no_face' && F.enrolErr([f(base), f(base)], 360) === 'many_faces' && F.enrolErr([f(base, 60)], 360) === 'small' && F.enrolErr([f(base, 150, 0.55)], 360) === 'weak' && F.enrolErr([f(base, 150)], 1000) === 'small', 'enrolErr: one clear face, near enough');
console.log(`face62_test: ${pass} passed, ${fail} failed`); process.exit(fail ? 1 : 0);
