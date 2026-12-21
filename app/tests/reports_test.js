// Tests for app/src/rptpure.js (0304: fiscal-year periods, comparison periods, Rasheed's management questions, the custom report
// builder's grouping, gross margin, the Power Query script). Run: node app/tests/reports_test.js   (must end with "0 failed")
const R = require('../src/rptpure.js');
let pass = 0, fail = 0;
const ok = (c, name) => { if (c) pass++; else fail++; console.log((c ? 'PASS ' : 'FAIL ') + name); };
const eq = (a, b) => JSON.stringify(a) === JSON.stringify(b);
const norm = s => String(s).toLowerCase().replace(/[إأآ]/g, 'ا').replace(/ة/g, 'ه').replace(/ى/g, 'ي').replace(/[^\p{L}\p{N}]+/gu, ' ').trim();

// ---- fiscal year ----
ok(eq(R.fyBounds('2026-12-21', 12), ['2026-01-01', '2026-12-31']), 'fiscal year: a calendar year');
ok(eq(R.fyBounds('2026-12-21', 6), ['2026-07-01', '2027-06-30']), 'fiscal year ending June: December 2026 is in July 2026 – June 2027');
ok(eq(R.fyBounds('2026-03-31', 3), ['2025-04-01', '2026-03-31']), 'fiscal year ending March: 31 March is its last day');
ok(eq(R.fyBounds('2026-04-01', 3), ['2026-04-01', '2027-03-31']), 'fiscal year ending March: 1 April starts the next');
ok(eq(R.fyBounds('2026-05-05', 0), ['2026-01-01', '2026-12-31']), 'fiscal year: an invalid month falls back to December');
ok(eq(R.period('year', '2026-12-21', 6), ['2026-07-01', '2027-06-30']) && eq(R.period('half', '2026-12-21', 6), ['2026-07-01', '2026-12-31'])
  && eq(R.period('half', '2027-01-02', 6), ['2027-01-01', '2027-06-30']), 'periods: year and halves follow a June year end');
ok(eq(R.period('quarter', '2026-12-21', 12), ['2026-10-01', '2026-12-31']) && eq(R.period('quarter', '2026-05-15', 2), ['2026-03-01', '2026-05-31']),
  'periods: calendar quarters for December; March–May for a February year end');
ok(eq(R.period('half', '2026-12-21', 12), ['2026-07-01', '2026-12-31']) && eq(R.period('year', '2026-02-10', 12), ['2026-01-01', '2026-12-31']), 'periods: a calendar year is unchanged');
ok(eq(R.period('week', '2026-12-21', 12), ['2026-12-20', '2026-12-26']), 'periods: the week runs Sunday to Saturday (21 Dec 2026 is a Monday)');
ok(eq(R.period('month', '2028-02-10', 12), ['2028-02-01', '2028-02-29']), 'periods: February in a leap year');

// ---- comparison ----
ok(eq(R.prevRange('2026-11-01', '2026-11-30', 'prev'), ['2026-10-01', '2026-10-31']), 'compare: November with the whole of October');
ok(eq(R.prevRange('2026-10-01', '2026-12-31', 'prev'), ['2026-07-01', '2026-09-30']), 'compare: a quarter with the quarter before');
ok(eq(R.prevRange('2026-11-03', '2026-11-12', 'prev'), ['2026-10-24', '2026-11-02']), 'compare: a part-month with the same number of days before');
ok(eq(R.prevRange('2026-01-01', '2026-12-21', 'ly'), ['2025-01-01', '2025-12-21']), 'compare: the same period last year');
ok(eq(R.prevRange('2028-02-01', '2028-02-29', 'ly'), ['2027-02-01', '2027-02-28']), 'compare: 29 February last year becomes the 28th');
ok(R.chg(120, 100) === 20 && R.chg(80, 100) === -20 && R.chg(5, 0) === null && R.chg(5, null) === null, 'change %: up, down, none against zero');
ok(R.margin(1000, 600) === 40 && R.margin(0, 10) === null && R.margin(100, 130) === -30, 'gross margin %: profit, no sales, sold below cost');

// ---- Rasheed's questions ----
const T = '2026-12-21';
const a1 = R.askPeriod(norm('كم مبيعات الشهر الماضي مقارنة بنفس الشهر من السنة الماضية'), T, 12);
ok(a1.from === '2026-11-01' && a1.to === '2026-11-30' && a1.cmp === 'ly', 'rasheed: last month compared with last year');
const a2 = R.askPeriod(norm('مبيعات نوفمبر مقابل أكتوبر'), T, 12);
ok(a2.from === '2026-11-01' && a2.to === '2026-11-30' && a2.cmp === 'prev', 'rasheed: a named month against the month before');
const a3 = R.askPeriod(norm('الربح من بداية السنة'), T, 6);
ok(a3.from === '2026-07-01' && a3.to === T && a3.cmp === null, 'rasheed: «from the start of the year» uses the fiscal year');
const a4 = R.askPeriod(norm('مبيعات آخر 30 يوم'), T, 12);
ok(a4.from === '2026-11-22' && a4.to === T, 'rasheed: the last 30 days');
const a5 = R.askPeriod(norm('مبيعات مارس'), T, 12), a6 = R.askPeriod(norm('sales in march 2025'), T, 12);
ok(a5.from === '2026-03-01' && a6.from === '2025-03-01' && a6.to === '2025-03-31', 'rasheed: a month name, with or without the year');
const a7 = R.askPeriod(norm('كم المصروفات'), T, 12);
ok(a7.from === '2026-12-01' && a7.to === T && !a7.explicit, 'rasheed: no period said = this month so far');
const a8 = R.askPeriod(norm('المبيعات من 2026-01-01 الى 2026-03-31'), T, 12);
ok(a8.from === '2026-01-01' && a8.to === '2026-03-31', 'rasheed: two dates');
const a9 = R.askPeriod(norm('مبيعات السنة الماضية'), T, 12), a10 = R.askPeriod(norm('مبيعات الربع الماضي'), T, 12);
ok(a9.from === '2025-01-01' && a9.to === '2025-12-31' && a10.from === '2026-07-01' && a10.to === '2026-09-30', 'rasheed: last year and last quarter');
const a11 = R.askPeriod(norm('مبيعات يناير'), '2026-01-05', 12);
ok(a11.from === '2026-01-01' && a11.to === '2026-01-05', 'rasheed: the current month asked by name ends today');
const custs = [{ id: 1, name: 'شركة الأمل' }, { id: 2, name: 'الأمل' }, { id: 3, name: 'نور' }];
ok((R.findNamed(norm('كم مبيعات شركة الأمل هذا الشهر'), custs, norm) || {}).id === 1, 'rasheed: the longest matching customer name wins');
ok(R.findNamed(norm('كم مبيعات النوري'), custs, norm) === null, 'rasheed: a part of a word is not a match');

// ---- custom report builder ----
const rows = [{ c: 'أ', st: 'posted', t: 100 }, { c: 'ب', st: 'posted', t: 50.5 }, { c: 'أ', st: 'void', t: 25.25 }, { c: null, st: 'posted', t: 10 }];
const g = R.groupRows(rows, 'c', ['t']);
ok(g.length === 3 && g.find(x => x._key === 'أ').t === 125.25 && g.find(x => x._key === 'أ')._n === 2 && g.find(x => x._key === '').t === 10, 'builder: grouping sums and counts, an empty value is its own group');
ok(eq(R.sortRows(rows, 't', 'desc').map(r => r.t), [100, 50.5, 25.25, 10]) && eq(R.sortRows(rows, 't', 'asc').map(r => r.t), [10, 25.25, 50.5, 100]), 'builder: sort by a number both ways');
ok(eq(R.sortRows([{ n: '10' }, { n: '9' }, { n: null }], 'n', 'asc').map(r => r.n), ['9', '10', null]), 'builder: number text sorts as numbers, empty last');
ok(R.totals(rows, ['t']).t === 185.75, 'builder: the total row');

// ---- Power Query ----
const m = R.pqScript('https://x.supabase.co/', 'anon"key', 'sales_invoices');
ok(m.includes('RelativePath = "rest/v1/rpc/api_get"') && m.includes('Resource = "sales_invoices"') && m.includes('apikey = "anon""key"') && m.includes('next_offset'),
  'power query: the API call, the resource, quotes escaped, pages followed');

console.log(`${pass} passed, ${fail} failed`);
if (fail) process.exit(1);
