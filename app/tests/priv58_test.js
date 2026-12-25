// node app/tests/priv58_test.js — 0358 pure rules: hidden fields in a form, screens that need a hidden kind, the layout of invoices and letters
const A = require('assert'), P = require('../src/priv58pure.js'); let n = 0; const ok = (c, m) => { A.ok(c, m); n++; };
// hidden kinds
ok(P.fpRouteKinds('#/payroll', { pay: 'mask' }).join() === 'pay', 'payroll needs pay'); ok(P.fpRouteKinds('#/payroll', { id: 'mask' }).length === 0, 'payroll opens with the ID hidden');
ok(P.fpRouteKinds('#/payroll', null).length === 0 && P.fpRouteKinds('#/employees', { pay: 'mask', id: 'mask' }).length === 0, 'nothing hidden, nothing stopped'); ok(P.fpRouteKinds('#/gosirecon', { id: 'reveal' }).join() === 'id', 'reveal is not enough for a whole file');
ok(P.fpPartRoute('#/hrdash', { pay: 'mask' }) && !P.fpPartRoute('#/hrdash', { id: 'mask' }) && !P.fpPartRoute('#/hrdash', null) && !P.fpPartRoute('#/employees', { pay: 'mask' }) && P.FP_PART.every(r => !P.FP_ROUTES[r]), 'screens that go on without pay say so');
const H = ['id', 'iban', 'pay'];
ok(P.fpFormDrop({ national_id: '••••••7561', border_no: '', iban: '••••••1234', basic: '', housing: '0', transport: '0' }, H).sort().join() === 'basic,border_no,daily_rate,housing,iban,national_id,transport', 'a form that shows masks sends none of them');
ok(!P.fpFormDrop({ national_id: '1093847561', iban: 'SA4420000001234567891234' }, H).some(k => k === 'national_id' || k === 'iban'), 'a number typed in full is sent');
ok(P.fpFormDrop({ national_id: '1093847561', iban: 'SA44 2000 0001 2345 6789 1234' }, H, { national_id: '1093847561', iban: 'SA4420000001234567891234' }).filter(k => ['national_id', 'iban'].includes(k)).length === 2, 'a value only shown is not sent back');
ok(P.fpFormDrop({ basic: '5000' }, []).length === 0 && P.fpFormDrop({ basic: '5000' }, null).length === 0 && P.fpFormDrop({ basic: '9000' }, ['pay']).includes('basic'), 'pay is dropped only when hidden');
// the layout
for (const k of ['invoice', 'letter']) {
  const d = P.dlDefault(k); ok(P.dlIssues(k, d).length === 0, k + ': the standard has no overlap'); ok(d.blocks.every(b => b.x >= 0 && b.y >= 0 && b.x + b.w <= P.DL_W && b.y + b.h <= P.DL_H), k + ': inside the page');
  const all = P.dlClean(k, { blocks: d.blocks.map(b => ({ ...b, on: true })) }); ok(P.dlIssues(k, all).length === 0, k + ': and none with every part shown');
  const off = P.dlClean(k, { blocks: Object.keys(P.DL_BLOCKS[k]).map(x => ({ k: x, on: false, w: 1, h: 1, x: -50, y: 9999 })) });
  Object.entries(P.DL_BLOCKS[k]).forEach(([x, b]) => { const o = off.blocks.find(y => y.k === x); ok(!!b.must === o.on, k + '.' + x + ': a required part cannot be hidden'); ok(o.w >= b.min[0] && o.h >= b.min[1] && o.x >= 0 && o.y + o.h <= P.DL_H, k + '.' + x + ': nor made unreadable or pushed off the page'); });
  ok(JSON.stringify(P.dlClean(k, d)) === JSON.stringify(d), k + ': cleaning twice changes nothing');
}
['seller', 'title', 'info', 'buyer', 'items', 'totals', 'qr'].forEach(k => ok(P.DL_BLOCKS.invoice[k].must, 'invoice: ' + k + ' is required'));
let l = P.dlDefault('invoice'); const g = k => l.blocks.find(b => b.k === k);
l = P.dlMove('invoice', l, 'logo', 7, 3, 5); ok(g('logo').x === 5 && g('logo').y === 5, 'moves snap to the grid'); ok(P.dlIssues('invoice', l).some(i => i.t === 'over' && [i.a, i.b].includes('seller')), 'an overlap is found');
l = P.dlMove('invoice', P.dlDefault('invoice'), 'totals', 500, 500, 5); ok(g('totals').x + g('totals').w === 186 && g('totals').y + g('totals').h === 273, 'a move stops at the edge');
l = P.dlSize('invoice', P.dlDefault('invoice'), 'qr', -100, -100, 5); ok(g('qr').w === 30 && g('qr').h === 35, 'a resize stops at the smallest readable size'); l = P.dlSize('invoice', P.dlDefault('invoice'), 'totals', 100, 0, 5); ok(g('totals').x === 75 && g('totals').w === 111, 'and at the page edge');
l = P.dlSet('invoice', P.dlSet('invoice', P.dlDefault('invoice'), 'items', { w: 140 }), 'stamp', { on: true, x: 146, y: 80, w: 40, h: 25 }); ok(P.dlIssues('invoice', l).some(i => i.t === 'beside' && i.a === 'stamp'), 'nothing beside the items table');
ok(P.dlClean('invoice', { blocks: [{ k: 'x', on: true }, null, 5, { k: 'logo', x: 'a' }], cols: { total: false, code: 1 }, size: 40 }).blocks.length === Object.keys(P.DL_BLOCKS.invoice).length && P.dlClean('zzz', {}) === null, 'unknown input is dropped');
ok(P.dlClean('invoice', { cols: { total: false, code: true } }).cols.code === true && P.dlClean('invoice', { cols: { total: false } }).cols.total === false, 'columns');
const z = P.dlZones(P.dlDefault('invoice')); ok(z.table.k === 'items' && z.head.map(b => b.k).join() === 'logo,seller,title,info,buyer' && z.foot[0].k === 'qr', 'zones around the table'); ok(P.dlZones(P.dlDefault('invoice'), k => k !== 'qr').foot.every(b => b.k !== 'qr') && P.dlZones(P.dlDefault('letter')).table === null, 'an absent part leaves the zone');
const G = P.dlGrid(z.head); ok(G.cols.reduce((a, b) => a + b, 0) === 186 && G.rows.every(r => r > 0) && G.cols.every(c => c > 0), 'the tracks fill the width'); ok(G.at.seller[1] === 2 && G.at.title[3] === G.cols.length + 1, 'each part spans its own edges'); ok(P.dlGrid([]) === null, 'an empty zone');
console.log('priv58: ' + n + ' passed');
