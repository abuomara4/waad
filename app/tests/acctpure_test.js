'use strict';
// 0380: the auditor's rules (Companies Law art. 17 to 20, executive regulation art. 6 to 8). node app/tests/acctpure_test.js
const A = require('../src/acctpure.js'); let n = 0, bad = 0;
const eq = (a, b, t) => { n++; if (JSON.stringify(a) !== JSON.stringify(b)) { bad++; console.error('FAIL', t, JSON.stringify(a), JSON.stringify(b)); } };
const S = { revenue: 9e6, assets: 5e6, staff: 60 }, B = { revenue: 11e6, assets: 12e6, staff: 10 };
eq(A.small(S).ok, true, 'two of three'); eq(A.small(B).ok, false, 'one of three'); eq(A.small({ revenue: 10e6, assets: 10e6, staff: 49 }).met, 3, 'the limits themselves count'); eq(A.small({ revenue: 10000000.01, assets: 10e6, staff: 50 }).ok, false, 'just over'); eq(A.small({ revenue: '', assets: 1, staff: 1 }), null, 'a missing figure is no answer');
const need = o => A.need(Object.assign({ form: 'company', now: S, prev: S }, o));
eq(need({}).r, 'no', 'small two years in a row'); eq(need({}).why[0][0], '19/2', 'and its article'); eq(need({ prev: B }).r, 'yes', 'small this year only'); eq(need({ prev: B, first: true }).r, 'no', 'first year since registration'); eq(need({ now: B }).r, 'yes', 'not small');
eq(need({ prev: {} }).r, 'more', 'last year not filled'); eq(need({ now: {} }).r, 'more', 'nothing filled'); eq(need({ ten: true }).r, 'vote', 'partners of 10% asked');
for (const k of ['articles', 'listed', 'debt', 'otherLaw', 'foreign']) eq(need({ [k]: true }), { r: 'yes', why: [['19/1', k]] }, k);
eq(need({ related: true }).r, 'yes', 'owns another company'); eq(need({ related: true, relatedSmall: true }).r, 'no', 'all of them small'); eq(need({ form: 'partnership', now: B }).r, 'no', 'a general partnership'); eq(need({ form: 'partnership', legalPartners: true }).r, 'yes', 'all partners legal persons'); eq(need({ form: 'sole' }).r, 'out', 'an establishment is not a company');
eq(A.deposit('2026-12-31'), '2027-06-30', 'deposit'); eq(A.deposit('2027-06-30'), '2027-12-30', 'deposit, June year'); eq(A.deposit('2027-08-31'), '2028-02-29', 'deposit, leap February'); eq(A.askBy('2026-12-31'), '2026-12-01', '30 days before');
eq(A.run([2024, 2025, 2026], 0), 3, 'three in a row'); eq(A.run([2024, 2026], 0), 2, 'a stop of one year goes on'); eq(A.run([2023, 2026], 5), 1, 'a stop of two years starts again'); eq(A.run([2026], 8), 9, 'years before Waad'); eq(A.run([2026, 2026]), 1, 'the same year once');
eq(A.tenure([2026], 7, 'individual').s, 'ok', 'eighth'); eq(A.tenure([2026], 8, 'individual').s, 'warn', 'ninth'); eq(A.tenure([2026], 9, 'individual').s, 'warn', 'tenth'); eq(A.tenure([2026], 10, 'individual').s, 'over', 'eleventh'); eq(A.tenure([2026], 8, 'firm').s, 'warn', 'ninth, a firm'); eq(A.tenure([2026], 10, 'firm').s, 'renew', 'eleventh, a firm'); eq(A.tenure([2026], 18, 'firm').s, 'renew', 'nineteenth'); eq(A.tenure([2026], 20, 'firm').s, 'over', 'twenty-first'); eq(A.tenure([2026], 10, 'partner').s, 'over', 'the partner');
const L = [{ role: 'audit', status: 'ended', accepted_at: 'x', fy_from: 2025, fy_to: 2025 }, { role: 'audit', status: 'declined', fy_from: 2027, fy_to: 2027 }];
eq(A.clash(L, 'books', 2025, 2026), true, 'audited before'); eq(A.clash(L, 'books', 2026, 2027), false, 'declined counts for nothing'); eq(A.clash(L, 'audit', 2025, 2025), false, 'the same job');
eq(A.balance([{ d: 0.1 }, { d: 0.2 }, { c: 0.3 }]).ok, true, 'halalas'); eq(A.balance([{ d: 1 }, { c: 2 }]).ok, false, 'unbalanced'); eq(A.balance([]).ok, false, 'empty');
console.log(`acctpure: ${n - bad} passed, ${bad} failed`); process.exit(bad ? 1 : 0);
