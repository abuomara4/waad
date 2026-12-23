// node app/tests/platf3_test.js — 0339 the letterhead layout (same rule as SQL print_layout_clean), webhook waits (must say 0 failed)
const P = require('../src/platf3pure.js');
let pass = 0, fail = 0;
const ok = (c, n, x) => { if (c) pass++; else { fail++; console.log('FAIL', n, x === undefined ? '' : JSON.stringify(x)); } };
const ks = l => l.map(x => x.k + (x.on ? '' : '-')).join(',');
ok(ks(P.layoutClean(null)) === 'label,logo,name,ids,address,title,date', 'default order');
ok(ks(P.layoutClean([{ k: 'title' }, { k: 'logo', on: false }, { k: 'title' }, { k: 'evil' }])) === 'title,logo-,label,name,ids,address,date', 'known parts once, chosen order, rest appended (as SQL)', ks(P.layoutClean([{ k: 'title' }, { k: 'logo', on: false }, { k: 'title' }, { k: 'evil' }])));
ok(ks(P.layoutMove(null, 'logo', -1)) === 'logo,label,name,ids,address,title,date' && ks(P.layoutMove(null, 'label', -1)) === 'label,logo,name,ids,address,title,date', 'move up; the first stays first');
ok(ks(P.layoutMoveTo(null, 'date', 'logo')) === 'label,date,logo,name,ids,address,title' && ks(P.layoutMoveTo(null, 'logo', null)) === 'label,name,ids,address,title,date,logo', 'drag before another part, or to the end');
const s = P.layoutSides([{ k: 'date' }, { k: 'address' }, { k: 'logo' }, { k: 'ids', on: false }]);
ok(s.brand.join() === 'address,logo,name' && s.meta.join() === 'date,title' && s.top.join() === 'label' && !s.all.includes('ids'), 'split sides keep the order and drop hidden parts', s);
ok(P.whWait(1) === 1 && P.whWait(3) === 30 && P.whWait(5) === 360 && P.whWait(6) === 720 && P.whWait(7) === 1440 && P.whWait(9) === 1440 && P.whWait(0) === 0, 'webhook waits as SQL wh_backoff');
console.log(`${pass} passed, ${fail} failed`); process.exit(fail ? 1 : 0);
