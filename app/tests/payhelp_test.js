// node app/tests/payhelp_test.js : the words and sums of «المساعد» (0395)
const P = require('../src/payhelppure.js'), fs = require('fs'), path = require('path'); let ok = 0, bad = 0;
const eq = (a, b, n) => { if (JSON.stringify(a) === JSON.stringify(b)) ok++; else { bad++; console.log('FAIL', n, JSON.stringify(a), '<>', JSON.stringify(b)); } };
// every code the database gives has its words, and no word stands for a code it does not give
const sql = fs.readFileSync(path.join(__dirname, '../../supabase/migrations/0395_bill_hint_pay_helper.sql'), 'utf8'), body = sql.slice(sql.indexOf('function public.pay_help_rows'), sql.indexOf('function public.pay_help_sig'));
Object.keys(P.C).forEach(c => eq(body.includes("'" + c + "'"), true, 'the database gives ' + c));
const given = new Set([...body.matchAll(/'(?:error|check|info)'(?: lv)?(?: end)?, '([a-z_]+)'/g)].map(m => m[1])); eq([...given].filter(c => !P.C[c]), [], 'a sentence for each code'); eq(given.size > 10, true, 'the codes were found');
Object.entries(P.C).forEach(([c, x]) => { eq(x.length === 4 && x.every(Boolean), true, c + ' is whole'); eq(/[A-Za-z]/.test(x[0] + x[1] + x[2]), false, c + ' is in Arabic only'); });
const R = (code, level, facts = {}, o = {}) => ({ emp: 'e1', code, level, ref: '', facts, amount: null, ...o });
// counts: a finding HR has looked into is not open
const rows = [R('half', 'error', { ded: 4731.25, half: 4000 }), R('gosi', 'error', { line: 10, calc: 731.25, er_line: 881.25, er_calc: 881.25 }, { mark: { note: 'x' } }), R('changed', 'error', { why: ['wage'] }), R('paper', 'check', { doc: 'iqama', due: '2026-12-08' }), R('loan', 'info', { want: 500, here: 300, rest: 900 })];
eq(P.count(rows), { error: 2, check: 1, info: 1, done: 1 }, 'counted by level, the confirmed one apart');
eq(P.open(rows).map(r => r.code), ['half', 'changed'], 'open errors'); eq(P.open(rows, P.SAID).map(r => r.code), ['half'], 'without what the approval window says itself');
eq([P.pick(rows).length, P.pick(rows, { lv: 'done' }).length, P.pick(rows, { lv: 'all' }).length, P.pick(rows, { lv: 'check' }).length, P.pick(rows, { lv: 'all', code: 'gosi' }).length], [4, 1, 5, 1, 1], 'the filters');
eq(P.group([...rows, R('paper', 'check')]).map(g => [g.code, g.rows.length]), [['paper', 2], ['changed', 1], ['gosi', 1], ['half', 1], ['loan', 1]], 'groups, the largest first');
// words that turn with the facts
eq(P.say(rows[3]).t, 'إقامته منتهية', 'which paper'); eq(P.say(R('wage', 'error', {}, { ref: 'nolog' })).t === P.say(R('wage', 'check', {}, { ref: 'reason' })).t, false, 'two kinds of a changed wage');
eq(P.say(rows[4]).fix, '#/loans', 'a limit of the law is not repaired by another calculation'); eq(P.say(R('allow', 'check', { twin: 'housing' })).t.includes('سكن'), true, 'an allowance that repeats the housing'); eq(P.say(R('no_att', 'error', { shift: false })).why.includes('وردية'), true, 'no shift is the reason');
// figures
eq(P.figs(rows[0]), [['مجموع الحسميات', 'm', 4731.25], ['نصف الأجر', 'm', 4000]], 'half the wage'); eq(P.figs(rows[1]).length, 2, 'the employer share only when it differs'); eq(P.figs(R('ot_typed', 'check', { typed: 30, approved: 0, att: 0 })), [['ساعات مكتوبة', 'n', 30], ['ساعات بطلب معتمد', 'n', 0]], 'a zero that means something is said');
eq(P.figs(R('jump', 'check', { was: 7268.75, now: 12268.75, pct: 69, wage: 0, bonus: 5000, gosi: 10, ded: 0 })), [['كان', 'm', 7268.75], ['صار', 'm', 12268.75], ['نسبة التغير', 'p', 69], ['مكافأة', '+', 5000], ['التأمينات', '+', 10]], 'what moved the net, the largest first');
eq(P.figs(R('iban_dup', 'error', { last: '0004', n: 1, with: [] })), [['آخر أربعة أرقام', 't', '0004'], ['موظفون في فرع آخر', 'n', 1]], 'somebody of another branch is not named');
// where each is put right
eq([P.href(R('half', 'error'), 'r1'), P.href(R('iban_dup', 'error'), 'r1'), P.href(R('jump', 'check'), 'r1'), P.href(R('settle', 'check'), 'r1'), P.href(R('gosi', 'error'), 'r1')], ['#/payroll/r1?e=e1', '#/emp/e1', '#/payvar?run=r1', '#/eos?e=e1', ''], 'the place to repair it');
eq([P.canMark(R('stale', 'error')), P.canMark(R('half', 'error'))], [false, true], 'what the server refuses is not confirmed away');
// a bill
eq(P.account({ account: { code: '5101', used: 8, of: 10 } }, ['5100', '5101']).used, 8, 'the usual account'); eq(P.account({ account: { code: '5101', used: 8, of: 10 } }, ['5100']), null, 'an account that is gone is not offered'); eq(P.account(null, ['5100']), null, 'a new supplier');
eq([P.far(2301, { median: 1150, of: 4 }), P.far(2300, { median: 1150, of: 4 }), P.far(9000, { median: 1150, of: 3 }), P.far(9000, null)], [2, 0, 0, 0], 'more than twice the middle of at least four');
eq([P.dearer(12.5, { price: 10 }), P.dearer(12, { price: 10 }), P.dearer(9, { price: 10 }), P.dearer(13, null), P.dearer('', { price: 10 }), P.dearer(1, { price: 0 })], [25, 0, 0, 0, 0, 0], 'more than 20% above the last price');
eq([P.dearer(5, { price: 15, fx: 4, cur: 'USD' }, 'USD', 3.75), P.dearer(5, { price: 15 }, 'USD', 3.75), P.dearer(4, { price: 15, fx: 4, cur: 'EUR' }, 'USD', 3.75)], [25, 25, 0], 'in a currency: the same one, or both in riyals');
console.log(ok + ' passed, ' + bad + ' failed'); process.exit(bad ? 1 : 0);
