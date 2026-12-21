// Tests for the pure helpers of app/src/fingap2.js (0306): the ZATCA hold on a tax invoice, the fiscal year of the finance screens,
// cost centres in levels. Run: node app/tests/fingap_test.js   (must end with "0 failed")
const fs = require('fs'), path = require('path'), vm = require('vm');
let pass = 0, fail = 0;
const ok = (c, name) => { if (c) pass++; else fail++; console.log((c ? 'PASS ' : 'FAIL ') + name); };
const ctx = { RPX: require('../src/rptpure.js'), S: { company: { fy_end_month: 6 } }, n0: v => +v || 0, r2: v => Math.round((+v + Number.EPSILON) * 100) / 100, today: () => '2026-12-21', tr: x => x,
  addDays: (d, k) => { const x = new Date(d + 'T00:00:00Z'); x.setUTCDate(x.getUTCDate() + k); return x.toISOString().slice(0, 10); } };
vm.createContext(ctx);
vm.runInContext(fs.readFileSync(path.join(__dirname, '../src/fingap2.js'), 'utf8') + '\nthis.X = { fyStart, fyEnd, fyPrevEnd, zatcaHeld, zatcaHoldText, ccTree, ccRoll };', ctx);
const { fyStart, fyEnd, fyPrevEnd, zatcaHeld, zatcaHoldText, ccTree, ccRoll } = ctx.X;

// ---- fiscal year ----
ok(fyStart() === '2026-07-01' && fyEnd() === '2027-06-30' && fyPrevEnd() === '2026-06-30', 'fiscal year ending June: starts 1 July, the last one ended 30 June');
ok(fyStart('2026-06-30') === '2025-07-01', 'fiscal year ending June: 30 June belongs to the year before');
ctx.S.company = { fy_end_month: 12 }; ok(fyStart() === '2026-01-01' && fyPrevEnd() === '2025-12-31', 'a calendar year is unchanged');
ctx.S.company = null; ok(fyStart() === '2026-01-01', 'no setting: the calendar year');

// ---- a tax invoice before clearance (Detailed Guidelines for E-Invoicing v2, 6.4) ----
const z = (status, inv_type = 'standard', last_error = null) => ({ status, inv_type, last_error });
ok(['pending', 'error', 'rejected', 'failed'].every(s => zatcaHeld(z(s))), 'a tax invoice pending, failed or refused is held');
ok(!zatcaHeld(z('cleared')) && !zatcaHeld(z('warning', 'standard', 'تنبيه')), 'a cleared one is not, nor one cleared with warnings');
ok(zatcaHeld(z('warning', 'standard', 'سبق إرسال المستند ولم تصل نسخته المعتمدة من زاتكا: نزّلها')), 'sent twice without its stamped copy: held');
ok(['pending', 'error', 'reported', 'rejected'].every(s => !zatcaHeld(z(s, 'simplified'))), 'a simplified invoice is handed over at once');
ok(!zatcaHeld(null) && !zatcaHeld(undefined), 'a company not linked to Fatoora holds nothing');
ok(zatcaHoldText(z('rejected')) !== zatcaHoldText(z('pending')), 'waiting and refused say different things');

// ---- cost centres in levels ----
const cs = [{ id: 'b', parent_id: 'a' }, { id: 'a', parent_id: null }, { id: 'c', parent_id: 'b' }, { id: 'd', parent_id: 'gone' }], t = ccTree(cs);
ok(t.map(c => c.id + c._d).join() === 'a0,b1,c2,d0', 'tree order with depth; a centre whose parent is missing stays at the top');
const s = ccRoll(t, { a: { v: 1 }, b: { v: 10.1 }, c: { v: 100.2 } }, ['v']);
ok(s.a.v === 111.3 && s.b.v === 110.3 && s.c.v === 100.2 && s.d.v === 0, 'each centre adds up what is under it, once');
ok(ccTree([]).length === 0, 'no centres');

console.log(`${pass} passed, ${fail} failed`); process.exit(fail ? 1 : 0);
