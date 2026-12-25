// node app/tests/ops57_test.js — 0357 plain logic (must say 0 failed)
const O = require('../src/ops57pure.js');
let pass = 0, fail = 0;
const ok = (c, n, x) => { if (c) pass++; else { fail++; console.log('FAIL', n, x === undefined ? '' : JSON.stringify(x)); } };
const eq = (a, b) => JSON.stringify(a) === JSON.stringify(b);
const W = { id: 'w', prefix: '2x', code_len: 5, gap: 0, value_len: 5, kind: 'weight', decimals: 3, check_digit: true, active: true }, P = { ...W, id: 'p', prefix: '21', kind: 'price', decimals: 2, vat_incl: true };
const items = [{ id: 'a', plu: '123', sale_price: 30 }, { id: 'b', plu: '7', sale_price: 3.5, active: false }];
ok(O.gs1('629104150021') === 3 && O.gs1('400638133393') === 1, 'check digit: two published EAN-13 numbers');
const wb = O.sample(W, 123, 1.235), pb = O.sample(P, 123, 37.03);
ok(wb.length === 13 && wb.startsWith('2000123') && O.total(W) === 13, 'sample is a 13-digit code', wb);
ok(O.scaleParse(wb, [W, P], items).value === 1.235 && O.scaleParse(wb, [W, P], items).it.id === 'a', 'weight read with three decimals');
ok(O.scaleParse(pb, [W, P], items).kind === 'price' && O.scaleParse(pb, [W, P], items).value === 37.03, 'the exact prefix wins over 2x');
ok(!O.scaleParse(wb.slice(0, 12) + ((+wb[12] + 1) % 10), [W, P], items), 'a wrong check digit is refused');
ok(!O.scaleParse('6291041500213', [W, P], items) && !O.scaleParse('ABC', [W], items) && !O.scaleParse('', [W], items), 'an ordinary barcode is not a scale label');
ok(!O.scaleParse(O.sample(W, 999, 1), [W], items) && !O.scaleParse(O.sample(W, 7, 1), [W], items) && !O.scaleParse(O.sample(W, 123, 0), [W], items), 'unknown PLU, stopped item, zero weight');
ok(!O.scaleParse(wb, [{ ...W, active: false }], items), 'a stopped format reads nothing');
{ const g = { ...W, gap: 1, value_len: 4 }; ok(O.scaleParse(O.sample(g, 123, 1.234), [g], items).value === 1.234, 'an ignored digit between the item and the value'); }
// every printed price from 0.01 to 999.99 keeps its total, whatever the item's price
let bad = 0, far = 0; for (const pr of [0.87, 3.5, 30, 99.99, 26.0870, 434.78]) for (let h = 1; h <= 99999; h += 7) { const l = O.labels([{ value: h / 100, rate: 15, incl: true }])[0], f = O.scaleFit(l.net, pr);
  if (Math.round((l.net + l.vat) * 100) !== h || (l.net > 0 && (!f || Math.round(Math.round(f.qty * 1000) * Math.round(f.price * 1e4) / 1e5) !== Math.round(l.net * 100)))) bad++;
  if (Math.abs(Math.round(l.vat * 100) - l.net * 15) > 1) far++; }
ok(bad === 0, 'printed totals kept to the halala, quantity × price = net', bad); ok(far === 0, 'VAT within a halala of net × 15%', far);
{ const ls = O.labels(Array.from({ length: 300 }, () => ({ value: 0.04, rate: 15, incl: true }))), net = ls.reduce((a, x) => a + Math.round(x.net * 100), 0), vat = ls.reduce((a, x) => a + Math.round(x.vat * 100), 0);
  ok(net + vat === 1200 && Math.abs(vat - net * 0.15) <= 1, '300 small labels: no drift in the VAT', [net, vat]); }
ok(eq(O.labels([{ value: 10, rate: 0, incl: true }])[0], { net: 10, vat: 0, total: 10, own: false }) && O.labels([{ value: 10, rate: 15, incl: false }])[0].total === 11.5, 'zero rate, and a label printed before VAT');
ok(O.scaleFit(37.02, 30).qty === 1.234 && O.scaleFit(37.02, 30).price === 30 && O.scaleFit(10, 0) === null, 'the item\'s own price when it fits; no price, no quantity');
ok(O.r3(0.1 + 0.2) === 0.3 && O.r3(1.2345) === 1.235, 'three decimals');
// OEE: 480 planned, 30 break, 45 stopped, 60 s ideal, 380 made, 19 rejected → 90% × 93.8% × 95% = 80.2%
ok(eq(O.oee({ planned: 480, pstop: 30, ustop: 45, ideal: 60, produced: 380, rejected: 19 }), { ppt: 450, run: 405, a: 90, p: 93.8, q: 95, oee: 80.2 }), 'OEE worked example', O.oee({ planned: 480, pstop: 30, ustop: 45, ideal: 60, produced: 380, rejected: 19 }));
ok(O.oee({ planned: 60, pstop: 60, ustop: 0, ideal: 1, produced: 0, rejected: 0 }).oee === null && O.oee({ planned: 60, pstop: 0, ustop: 60, ideal: 1, produced: 0 }).oee === 0, 'OEE without production time');
// files
ok(eq(O.csv('\uFEFFname;dob\r\n"A; ""B""";1970\n\nC;'), [['name', 'dob'], ['A; "B"', '1970'], ['C', '']]), 'csv: quotes, separators, empty lines');
{ const l = O.csvList(O.csv('الاسم,الأسماء الأخرى,النوع,تاريخ الميلاد,الدولة\nسعيد اختبار,Saeed Test؛ S. Test,شخص,12/03/1970,بلد\nشركة اختبار,,كيان,,')); ok(l.rows.length === 2 && eq(l.rows[0].names, ['Saeed Test', 'S. Test']) && eq(l.rows[0].years, [1970]) && l.rows[1].type === 'entity', 'csv list with Arabic headers', l); }
ok(O.csvList([['x', 'y'], ['1', '2']]) === null, 'csv without a name column is refused');
const xml = `<?xml version="1.0" encoding="utf-8"?><CONSOLIDATED_LIST xmlns:xsi="u" dateGenerated="2026-12-01T10:00:00Z"><INDIVIDUALS><INDIVIDUAL><FIRST_NAME>SAEED</FIRST_NAME><SECOND_NAME>TEST &amp; CO</SECOND_NAME><UN_LIST_TYPE>T</UN_LIST_TYPE><REFERENCE_NUMBER>TSi.001</REFERENCE_NUMBER><COMMENTS1><![CDATA[a < b]]></COMMENTS1><NATIONALITY><VALUE>Nowhere</VALUE></NATIONALITY>
<INDIVIDUAL_ALIAS><QUALITY>Good</QUALITY><ALIAS_NAME>Sa'id Test</ALIAS_NAME></INDIVIDUAL_ALIAS><INDIVIDUAL_ALIAS><ALIAS_NAME/></INDIVIDUAL_ALIAS><INDIVIDUAL_DATE_OF_BIRTH><TYPE_OF_DATE>BETWEEN</TYPE_OF_DATE><FROM_YEAR>1970</FROM_YEAR><TO_YEAR>1972</TO_YEAR></INDIVIDUAL_DATE_OF_BIRTH></INDIVIDUAL></INDIVIDUALS><ENTITIES><ENTITY><FIRST_NAME>TEST GROUP</FIRST_NAME><REFERENCE_NUMBER>TSe.001</REFERENCE_NUMBER><ENTITY_ALIAS><ALIAS_NAME>TG</ALIAS_NAME></ENTITY_ALIAS></ENTITY></ENTITIES></CONSOLIDATED_LIST>`;
{ const u = O.unList(O.xmlTree(xml)); ok(u.date === '2026-12-01' && u.rows.length === 2 && u.rows[0].name === 'SAEED TEST & CO' && eq(u.rows[0].names, ["Sa'id Test"]) && eq(u.rows[0].years, [1970, 1971, 1972]) && u.rows[0].countries === 'Nowhere' && u.rows[1].type === 'entity' && u.rows[1].names[0] === 'TG', 'UN list read', u); }
const thr = f => { try { f(); return false; } catch (e) { return true; } };
ok(thr(() => O.xmlTree('<!DOCTYPE x [<!ENTITY a "b">]><x>&a;</x>')) && thr(() => O.xmlTree(xml.slice(0, 400))) && thr(() => O.xmlTree('hello')) && O.unList(O.xmlTree('<a/>')) === null, 'xml: outside entities, a cut file and another format are refused');
console.log(`${pass} passed, ${fail} failed`); process.exit(fail ? 1 : 0);
