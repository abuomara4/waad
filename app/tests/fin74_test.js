// node app/tests/fin74_test.js — 0374 plain logic (must say 0 failed)
const F = require('../src/fin74pure.js');
let pass = 0, fail = 0;
const ok = (c, n, x) => { if (c) pass++; else { fail++; console.log('FAIL', n, x === undefined ? '' : JSON.stringify(x)); } };
ok(['ADV-PREPAY', 'REPAIR', 'RENTAL', 'PRJ-HRS', 'ASSET-SALE'].every(F.sys) && !F.sys('BM-006') && !F.sys(undefined), 'till: the system\'s own items are not goods');
ok(F.abroad(' ae ') === 'AE' && F.abroad('SA') === null && F.abroad('السعودية') === null && F.abroad(null) === null, 'country: two letters other than SA');
const items = [{ id: 'g', name: 'G', type: 'stock', vat_rate: 15 }, { id: 's', name: 'S', type: 'service', vat_rate: 15 }, { id: 'm', name: 'M', type: 'stock', vat_rate: 0, vat_exempt_code: 'VATEX-SA-35' }, { id: 'x', name: 'X', type: 'stock', vat_rate: 0, vat_exempt_code: 'VATEX-SA-32' }];
const L = (i, vat) => ({ what: 'i:' + i, vat });
ok(F.exports([L('g', 15), L('s', 15)], items).length === 0, 'export: taxed lines ask nothing');
ok(JSON.stringify(F.exports([L('g', 0), L('s', '0'), L('m', 0), L('x', 0), {}], items).map(x => x.what)) === '["goods","service","goods"]', 'export: goods and services at 0%, medicines have their own reason');
const full = { decl_no: '1', decl_on: '2026-11-02', ship_no: '2', ship_on: '2026-11-03', place: 'Dubai' };
ok(F.proof(full, '2026-11-01', '2026-12-26').ok && F.proof({ ...full, place: '' }, '2026-11-01', '2026-12-26').miss.join() === 'place', 'export: the three papers of VAT IR 32(3)');
ok(F.proof(null, '2026-11-01', '2026-12-26').left === 35 && F.proof(null, '2026-09-01', '2026-12-26').left === -26 && F.proof(null, '2026-09-27', '2026-12-26').left === 0, 'export: ninety days from the supply');   // by hand: 1 Nov + 90 = 30 Jan
let a = F.asset('std', 85000, 88666.67); ok(a.vat === 12750 && a.total === 97750 && a.gain === -3666.67, 'asset: 85,000 at 15% = 97,750; the loss does not change', a);
a = F.asset('restricted', 85000, 80000); ok(a.vat === 0 && a.total === 85000 && a.gain === 5000, 'asset: a restricted car has no VAT', a);
ok(F.op({ profit: 100, noncash: 999, adj: [{ amount: 10 }, { amount: 5.5 }], provisions: [{ amount: 1 }], wc: [{ amount: -20.25 }] }) === 96.25 && F.op({ profit: 1, noncash: 2 }) === 3 && F.op(null) === 0, 'cash flow: the operating figure from its parts');
ok(F.std([{ vat_code: 'VATEX-SA-32' }]) && !F.std([{ vat_code: 'VATEX-SA-35' }, {}]) && !F.std(null), 'export: a tax invoice, medicines stay as they were');
ok(F.rest(-5025, [-5000, -25]) === 0 && F.rest('-5025', ['-5000']) === -25 && F.rest(0.3, [0.1, 0.2]) === 0, 'bank: 5,025 = 5,000 + 25');
ok(F.abroad('XX') === null && F.abroad('ZZ') === null && F.abroad('EU') === null && F.abroad('us') === 'US' && F.abroad('BH') === 'BH', 'country: two letters that are no country are refused');
ok(!F.late(14999.99) && F.late(15000) && F.late('17500') && !F.late(5000) && !F.late(null), 'VAT: from 15,000 the filed return is corrected');
console.log(`${pass} passed, ${fail} failed`); process.exit(fail ? 1 : 0);
