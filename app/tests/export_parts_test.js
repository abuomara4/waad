// node app/tests/export_parts_test.js — 0390: the export read in parts: order, retry, going on after a stop, a refusal, the JSON file (must say 0 failed)
const fs = require('fs'), vm = require('vm'), path = require('path');
const ctx = { console, setTimeout, Blob, LANG: 'ar', document: {}, $: () => null, esc: x => x, xT: a => a }; vm.createContext(ctx);
vm.runInContext(fs.readFileSync(path.join(__dirname, '../src/export_lib.js'), 'utf8') + '\nthis.E = { exportFetch, exportJson, EXP_RUN };', ctx);
const { exportFetch, exportJson, EXP_RUN } = ctx.E, plain = x => JSON.parse(JSON.stringify(x));
let pass = 0, fail = 0; const eq = (a, b, n) => { if (JSON.stringify(a) === JSON.stringify(b)) pass++; else { fail++; console.log('FAIL', n, JSON.stringify(a)); } };
const start = { start: 's1', company_id: 'c', started_at: 'T0', expires_at: 'T9', with_files: true, tables: ['a', 'b', 'c'], company_name: 'x', file_key: 'k' };
// three looks: «b» is cut twice by its key and comes back in the order it was written
const P = { '1|null': { parts: [['a', [{ id: 1 }]], ['b', [{ id: 'd', created_at: '2026-02' }]]], withheld: { b: 1 }, next: { at: 2, after: ['d'] }, done: 1, of: 3, at: 'T1' },
  '2|["d"]': { parts: [['b', [{ id: 'e', created_at: '2026-01' }]]], withheld: { b: 2 }, next: { at: 2, after: ['e'] }, done: 1, of: 3, at: 'T2' },
  '2|["e"]': { parts: [['b', []]], withheld: {}, next: null, done: 3, of: 3, at: 'T3' } };
const make = bad => { const calls = []; let left = bad ? bad.n : 0; return { calls, rpc: async (f, a) => { const k = a.p_at + '|' + JSON.stringify(a.p_after); calls.push(k); if (bad && k === bad.at && left-- > 0) throw Object.assign(new Error('x'), bad.e || { status: 500 }); return plain(P[k]); } }; };
const quick = async () => {};
(async () => {
  let begins = 0; const begin = async () => { begins++; return plain(start); };
  const said = []; let m = make(); let d = await exportFetch('k', begin, x => said.push(plain(x)), m.rpc, quick);
  const want = { company_id: 'c', with_files: true, company_name: 'x', file_key: 'k', exported_at: 'T0', finished_at: 'T3', tables: { a: [{ id: 1 }], b: [{ id: 'e', created_at: '2026-01' }, { id: 'd', created_at: '2026-02' }], c: [] }, withheld: { b: 3 } };
  eq(plain(d), want, 'the whole, in the shape of the one-call copy, between two times'); eq([begins, m.calls.length], [1, 3], 'one start, three looks'); eq(said.map(x => x.tables + '/' + x.of + ':' + x.rows), ['0/3:0', '1/3:2', '1/3:3', '3/3:3'], 'the progress');
  m = make({ at: '2|["d"]', n: 3 }); d = await exportFetch('k', begin, null, m.rpc, quick); eq(plain(d), want, 'a part that failed three times is asked again, and only that one'); eq(m.calls, ['1|null', '2|["d"]', '2|["d"]', '2|["d"]', '2|["d"]', '2|["e"]'], 'the calls');
  m = make({ at: '2|["d"]', n: 4 }); let err = null; await exportFetch('k', begin, null, m.rpc, quick).catch(e => { err = e; }); eq([!!err, !!EXP_RUN.k, begins], [true, true, 3], 'a fourth failure stops it, what was read stays');
  const m2 = make(); d = await exportFetch('k', begin, null, m2.rpc, quick); eq([m2.calls, begins], [['2|["d"]', '2|["e"]'], 3], 'the next press goes on from the same place without a new start'); eq(plain(d), want, 'and nothing is missing or twice'); eq(EXP_RUN.k === undefined, true, 'nothing kept after the end');
  m = make({ at: '2|["e"]', n: 1, e: { status: 403, code: '42501' } }); err = null; await exportFetch('k', begin, null, m.rpc, quick).catch(e => { err = e; }); eq([err && err.code, EXP_RUN.k === undefined, m.calls.length], ['42501', true, 3], 'a refusal is not asked again, and nothing is kept');
  const txt = await exportJson(want).text(); const { tables: wt, ...wh } = want; const jx = JSON.parse(txt), lo = jx.left_out; delete jx.left_out; eq([Object.keys(lo).length, Object.values(lo).every(x => x.length > 40)], [7, true], 'what was left out is said in seven languages'); eq(jx, { ...wh, tables: wt }, 'the JSON file holds the same'); eq((({ left_out, ...x }) => x)(JSON.parse(await exportJson({ tables: {}, n: 1 }).text())), { n: 1, tables: {} }, 'also when empty');
  console.log(`export in parts: ${pass} passed, ${fail} failed`); process.exit(fail ? 1 : 0);
})();
