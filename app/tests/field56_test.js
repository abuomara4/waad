// node app/tests/field56_test.js — 0356 plain logic (must say 0 failed)
const F = require('../src/field56pure.js');
let pass = 0, fail = 0;
const ok = (c, n, x) => { if (c) pass++; else { fail++; console.log('FAIL', n, x === undefined ? '' : JSON.stringify(x)); } };
const eq = (a, b, n) => ok(JSON.stringify(a) === JSON.stringify(b), n, a);
// the price, as list_price() on the server
const it = { id: 'a', price: 10 }, L = { pct: 5, rules: [['a', 1, 9, null], ['a', 10, null, 20], ['b', 1, 3, null]] };
eq([F.price(it, null, 1), F.price(it, L, 1), F.price(it, L, 9.5), F.price(it, L, 10), F.price({ id: 'z', price: 33.33 }, L, 1)], [10, 9, 9, 8, 31.66], 'price: the list\'s rule by quantity, else its percentage, else the item\'s price');
eq(F.price({ id: 'z', price: 1.005 }, { pct: 50, rules: [] }, 1, 4), 0.5025, 'price: the company\'s decimals');
eq(F.totals([{ qty: 3, price: 10, vat: 15 }, { qty: 1, price: 20, vat: 0, disc: 10 }], 2), { net: 48, vat: 4.5, gross: 52.5 }, 'totals: discount and VAT');
eq(F.totals([1, 2, 3].map(() => ({ qty: 1, price: 100.1, vat: 15 })), 2), { net: 300.3, vat: 45.05, gross: 345.35 }, 'totals (0368): 45.045 of VAT once, not 15.02 three times');
// the suggested order
const P = [{ id: 1, lat: 24.9, lng: 46.7 }, { id: 2, lat: 24.7, lng: 46.7 }, { id: 3, lat: null, lng: null }, { id: 4, lat: 24.8, lng: 46.7 }];
const r = F.stops(P, { lat: 24.6, lng: 46.7 });
eq(r.order.map(x => x.id), [2, 4, 1, 3], 'route: nearest next from the start, no point last');
ok(r.blind === 1 && Math.abs(r.metres - 33358) < 60, 'route: the length in a straight line', r.metres);
eq(F.stops(P).order.map(x => x.id), [1, 4, 2, 3], 'route: with no start it begins at the first'); ok(F.stops([]).metres === 0, 'route: an empty day');
ok(F.length(P, null) > F.length(r.order, null), 'route: the suggestion is shorter than the order as it stood');
// the day with the entries waiting on the phone
const pack = { day: '2026-12-25', visits: [{ id: 'v1', party: 'p1', seq: 1, status: 'planned', orders: [] }, { id: 'v2', party: 'p2', seq: 2, status: 'planned', orders: [] }] };
const q = [{ kind: 'field', op: 'in', day: '2026-12-25', at: 'T1', p: { visit: 'v1' } }, { kind: 'field', op: 'order', day: '2026-12-25', p: { visit: 'v1', lines: [] } }, { kind: 'field', op: 'out', day: '2026-12-25', at: 'T2', p: { visit: 'v1', result: 'order' } },
  { kind: 'field', op: 'in', day: '2026-12-25', err: 'refused', p: { visit: 'v2' } }, { kind: 'field', op: 'add', day: '2026-12-25', p: { id: 'v3', party: 'p3' } }, { kind: 'pos', id: 'x' }, { kind: 'field', op: 'in', day: '2026-12-24', p: { visit: 'v2' } }];
const d = F.local(pack, q);
eq(d.map(v => [v.id, v.status, v.wait.length, v.bad.length]), [['v1', 'done', 3, 0], ['v2', 'planned', 0, 1], ['v3', 'planned', 1, 0]], 'offline: waiting entries show, a refused one does not change the visit');
ok(pack.visits[0].status === 'planned', 'offline: the server\'s copy is not touched');
eq(F.trip({ stops: [{ id: 's1', status: 'pending' }, { id: 's2', status: 'pending' }] }, [{ kind: 'field', op: 'stop', p: { stop: 's1', result: 'refused' } }]).stops.map(s => s.status), ['refused', 'pending'], 'trip: a waiting result shows on the driver\'s phone');
// loading and the board
const S = [{ seq: 1, lines: [{ item: 'i', code: 'A', qty: 2 }] }, { seq: 2, lines: [{ item: 'i', code: 'A', qty: 0.1 }, { item: 'j', code: 'B', qty: 1 }] }];
eq(F.load(S).map(x => x.seq), [2, 1], 'load: the last stop goes in first'); eq(F.sum(S).map(x => x.qty), [2.1, 1], 'load: the sum by item');
eq(F.week('2026-12-25')[0] + F.week('2026-12-25')[6], '2026-12-202026-12-26', 'board: the week starts on Sunday');
ok(F.dayOf('2026-12-24T22:30:00Z') === '2026-12-25' && F.hm('2026-12-24T22:30:00Z') === '01:30', 'board: days and hours in Riyadh time');
ok(F.move('2026-12-24T07:00:00Z', '2026-12-27') === '2026-12-27T07:00:00.000Z', 'board: moving to another day keeps the hour');
ok(F.tm(607) === '10:00' && F.tm(608) === '10:15' && F.mins('10:15') === 615, 'board: a quarter of an hour');
console.log(pass + ' passed, ' + fail + ' failed'); process.exit(fail ? 1 : 0);
