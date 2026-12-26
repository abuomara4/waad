// node app/tests/aireg_test.js — 0377 the register of AI systems: the layers' result, what needs attention, the four stages, what is missing before approval (must say 0 failed)
const A = require('../src/airegpure.js');
let pass = 0, fail = 0; const ok = (c, n) => { if (c) pass++; else { fail++; console.log('FAIL', n); } }, eq = (a, b, n) => ok(JSON.stringify(a) === JSON.stringify(b), n + ' ' + JSON.stringify(a));
ok(A.LAYERS.length === 8 && A.LAYERS.filter(l => !A.CROSS.has(l[0])).length === 6 && A.LAYERS.every(l => l[2].length === 2 && l[2].every(q => /؟$/.test(q))), 'six layers and two that cross them, two questions each');
const sql = require('fs').readFileSync(require('path').join(__dirname, '../../supabase/migrations/0377_ai_register.sql'), 'utf8'); ok(sql.split(`^(${A.LAYERS.map(l => l[0]).join('|')})[12]$`).length === 3, 'the database knows the same questions');
const an = (a, b) => [a && { q: 'data1', answer: a }, b && { q: 'data2', answer: b }].filter(Boolean), L = (a, b) => A.layer('data', an(a, b));
eq([L(), L('yes'), L('no'), L('yes', 'yes'), L('yes', 'na'), L('na', 'na'), L('partly', 'yes'), L('no', 'partly')], ['open', 'open', 'open', 'yes', 'yes', 'na', 'partly', 'no'], 'a layer is as good as its weaker answer');
const T = '2026-12-27', s = o => Object.assign({ status: 'use', owner_user: 'u', decision: 'approved', decides_people: false, human_review: null, personal_data: false, ropa_id: null, review_on: '2027-12-27' }, o), F = o => A.flags(s(o), T);
eq(F(), [], 'nothing to follow'); eq(F({ owner_user: null, decision: null }), ['owner', 'decision'], 'no owner, no decision');
eq([F({ decides_people: true }), F({ decides_people: true, human_review: false }), F({ decides_people: true, human_review: true })], [['human'], ['human'], []], 'decides about people without a person');
eq([F({ personal_data: true }), F({ personal_data: true, ropa_id: 'r' })], [['ropa'], []], 'personal data and its record');
eq([F({ review_on: T }), F({ review_on: '2026-12-28' }), F({ review_on: null })], [['review'], [], []], 'the review is due on its day');
eq([F({ status: 'study', owner_user: null, review_on: T }), F({ status: 'trial', owner_user: null, review_on: T }), F({ status: 'stopped', review_on: T })], [[], ['review'], []], 'what is not in use');
const r = o => Object.assign({ status: 'open', treatment: 'reduce', action: '' }, o), G = (o, rs) => A.stages(s(Object.assign({ purpose: 'x', leaves_ksa: false }, o)), rs, T);
eq(G({}, []), [true, false, false, true], 'no risk assessed yet'); eq(G({ leaves_ksa: null, review_on: T }, [r()]), [false, true, false, false], 'open questions, an untreated risk, a review due');
eq(G({}, [r({ action: 'تدريب' }), r({ treatment: 'accept' }), r({ status: 'closed' })]), [true, true, true, true], 'every open risk has its treatment');
eq(A.missing({}), ['purpose', 'owner', 'decides', 'personal', 'leaves'], 'missing'); eq(A.missing({ purpose: 'x', owner_user: 'u', decides_people: true, personal_data: false, leaves_ksa: false }), ['human'], 'the human review is asked when it decides about people');
console.log(`aireg_test: ${pass} passed, ${fail} failed`); process.exit(fail ? 1 : 0);
