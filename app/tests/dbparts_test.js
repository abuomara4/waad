'use strict';
// 0399: a list of ids too long for one address is asked for in parts and comes back in the order asked for. node app/tests/dbparts_test.js
const src = require('fs').readFileSync(__dirname + '/../src/core.js', 'utf8'), i = src.indexOf('const dbLong ='), j = src.indexOf('const db = {', i);
const calls = [], db = { get: async (t, q) => { const ids = q.id.slice(4, -1).split(','); calls.push(ids.length); return ids.map(x => ({ id: x, d: parseInt(x.slice(-4), 16) % 7 || null })); } };
const { dbLong, dbSort, dbParts } = new Function('db', src.slice(i, j) + '; return { dbLong, dbSort, dbParts };')(db); let n = 0, bad = 0;
const eq = (a, b, t) => { n++; if (JSON.stringify(a) !== JSON.stringify(b)) { bad++; console.error('FAIL', t, JSON.stringify(a), JSON.stringify(b)); } };
const id = k => '00000000-0000-4000-8000-' + k.toString(16).padStart(12, '0'), many = [...Array(250)].map((_, k) => id(k)), long = 'in.(' + many.concat(many.slice(0, 5)).join(',') + ')';
(async () => {
  eq(dbLong({ id: long }), 'id', 'a long list'); eq(dbLong({ id: 'in.(' + many.slice(0, 50).join(',') + ')' }), undefined, 'a short one goes as it is'); eq(dbLong({ id: long, limit: 5 }), null, 'a page of its own is left alone');
  eq(dbLong({ name: 'in.(' + '"a b",'.repeat(900) + ')' }), undefined, 'names are not split');
  const r = await dbParts('x', { id: long, order: 'd.desc,id' }, 'id'); eq(calls, [100, 100, 50], 'parts of a hundred, nobody twice'); eq(r.length, 250, 'all of them'); eq(r[0].d, null, 'empty first when descending, as the server does'); eq(r[r.length - 1].d, 1, 'the smallest last');
  eq(dbSort([{ a: 2 }, { a: null }, { a: 1 }], 'a').map(x => x.a), [1, 2, null], 'empty last when ascending'); eq(dbSort([{ a: 2 }, { a: null }, { a: 1 }], 'a.desc.nullslast').map(x => x.a), [2, 1, null], 'or where asked');
  console.log(`dbparts: ${n - bad} passed, ${bad} failed`); process.exit(bad ? 1 : 0);
})();
