// node app/tests/stores61_test.js — 0361 plain logic of the linked stores' screen (must say 0 failed)
const S = require('../src/stores61pure.js');
let pass = 0, fail = 0;
const ok = (c, n, x) => { if (c) pass++; else { fail++; console.log('FAIL', n, x === undefined ? '' : JSON.stringify(x)); } };
const L = (kind, net) => ({ kind, net });
let r = S.sums({ lines: [L('item', 100), L('item', 0.1), L('item', 0.2), L('ship', 20)], vat: 18.05, total: 138.35 });
ok(r.goods === 100.3 && r.ship === 20 && r.cod === 0 && r.diff === 0, 'the parts add up without float noise', r);
ok(S.sums({ lines: [L('item', 100)], vat: 15, total: 115.01 }).diff === 0.01, 'a halala is seen');
ok(S.sums({ lines: null, vat: null, total: 5 }).diff === 5, 'missing parts are not an error');
const fs = require('fs'), sql = fs.readFileSync(__dirname + '/../../supabase/migrations/0361_store_links.sql', 'utf8'), ts = fs.readFileSync(__dirname + '/../../supabase/functions/_shared/stores_core.ts', 'utf8');
[...new Set([...sql.matchAll(/bad \|\| '(\w+)'::text/g)].map(m => m[1]).concat(['lines', 'fields', 'currency', 'total']))].forEach(k => ok(!!S.WHY[k], 'every reason the database gives has its words: ' + k));
sql.match(/err in \(([^)]*)\)/)[1].match(/\w+/g).forEach(k => ok(!!S.ERR[k], 'every link error has its fix: ' + k));
[...ts.matchAll(/back\('err=(\w+)'\)/g)].forEach(m => ok(!!S.BACK[m[1]], 'every return message has its words: ' + m[1]));
[...ts.matchAll(/no\((?:r|part\[0\]), '(\w+)'\)/g)].forEach(m => ok(!!S.PERR[m[1]], 'every refused item has its words: ' + m[1]));
ok(S.why(['items', 'zzz']).length === 2 && S.why(null).length === 0, 'an unknown reason still says something');
ok(S.canAccept({ status: 'ready', shop_order_id: 'x' }) && !S.canAccept({ status: 'held', shop_order_id: 'x' }) && !S.canAccept(null), 'only a ready order is accepted');
ok(S.setErr({ push_stock: true, warehouse: '' }) && !S.setErr({ push_stock: true, warehouse: 'w', safety: '0' }) && S.setErr({ safety: '-1' }), 'settings are checked before saving');
console.log(`${pass} passed, ${fail} failed`); process.exit(fail ? 1 : 0);
