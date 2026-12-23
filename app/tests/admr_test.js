// Tests for app/src/admrpure.js (0336: a KPI's achievement, the report builder's cross table, fleet totals, the PowerPoint and
// OpenDocument writers). Run: node app/tests/admr_test.js   (must end with "0 failed")
const A = require('../src/admrpure.js');
let pass = 0, fail = 0;
const ok = (c, name) => { if (c) pass++; else fail++; console.log((c ? 'PASS ' : 'FAIL ') + name); };
const eq = (a, b) => JSON.stringify(a) === JSON.stringify(b);

// ---- achievement of one KPI ----
ok(A.achieve({ value: 80, target: 100 }) === 80, 'achieve: 80 of a target of 100 = 80%');
ok(A.achieve({ value: 200, target: 100 }) === 150, 'achieve: capped at 150%');
ok(A.achieve({ value: 5, target: 10, direction: 'below' }) === 150 && A.achieve({ value: 20, target: 10, direction: 'below' }) === 50, 'achieve: «below» = target ÷ value (half the target = capped, double = 50%)');
ok(A.achieve({ value: 0, target: 10, direction: 'below' }) === 100, 'achieve: «below» with nothing at all is met');
ok(A.achieve({ value: null, target: 10 }) === null && A.achieve({ value: '', target: 10 }) === null, 'achieve: no value = no score (never 0)');
ok(A.achieve({ value: 0, target: 0 }) === 100, 'achieve: a zero target reached');
ok(A.state({ value: 100, target: 100 }) === 'met' && A.state({ value: 95, target: 100 }) === 'near' && A.state({ value: 50, target: 100 }) === 'miss', 'state: met / near (90%+) / missed');
ok(A.state({ value: 85, target: 100, warn: 80 }) === 'near' && A.state({ value: 12, target: 10, direction: 'below', warn: 12 }) === 'near', 'state: the own warning line of the KPI, both directions');

// ---- cross table ----
const rows = [{ d: 'IT', s: 'posted', v: 100 }, { d: 'IT', s: 'draft', v: 50 }, { d: 'HR', s: 'posted', v: 30 }, { d: 'HR', s: 'posted', v: 20 }, { d: null, s: 'posted', v: 5 }];
const pv = A.pivot(rows, 'd', 's', 'v');
ok(eq(pv.cols, ['posted', 'draft']), 'pivot: columns by their total, largest first');
ok(pv.rows[0].key === 'IT' && pv.rows[0].cells.posted === 100 && pv.rows[0].cells.draft === 50 && pv.rows[0].total === 150, 'pivot: one line per value, cells summed');
ok(pv.rows.find(r => r.key === '—').total === 5, 'pivot: an empty value has its own line');
ok(pv.colTotals.posted === 155 && pv.grand === 205, 'pivot: column totals and the grand total');
const pc = A.pivot(rows, 'd', 's', null);
ok(pc.rows.find(r => r.key === 'HR').cells.posted === 2 && pc.grand === 5, 'pivot: without a number column it counts');
const many = Array.from({ length: 20 }, (_, i) => ({ r: 'x', c: 'c' + i, v: 20 - i }));
const pm = A.pivot(many, 'r', 'c', 'v', null, 5);
ok(pm.cols.length === 6 && pm.cols[5] === '…' && pm.rows[0].total === 210 && pm.colTotals['…'] === 210 - (20 + 19 + 18 + 17 + 16), 'pivot: beyond the column limit the rest are added in «…», nothing lost');
ok(A.pivot(rows, 'd', 's', 'v', (k, v) => v === 'posted' ? 'مرحّلة' : v).cols[0] === 'مرحّلة', 'pivot: values shown with their labels');

// ---- fleet ----
const ft = A.fleetTotals([{ km: 1000, fuel: 200, maint: 300, other: 0, total: 500, liters: 80 }, { km: 0, fuel: 50, maint: 0, other: 10, total: 60, liters: 0 }]);
ok(ft.km === 1000 && ft.total === 560 && ft.per_km === 0.56 && ft.l100 === 8, 'fleet totals: cost per km and litres per 100 km of the whole fleet');
ok(A.fleetTotals([]).per_km === null, 'fleet totals: no kilometres, no cost per km');

// ---- PowerPoint ----
const files = A.pptxParts([{ cover: true, title: 'حزمة <المجلس> & 2026', sub: 'الربع الرابع' }, { title: 'المؤشرات', kpis: [{ l: 'المبيعات', v: '1,000' }], table: { head: ['أ', 'ب'], rows: [['1', '2']] }, bullets: ['نقطة'] }], { title: 'Waad' });
const names = files.map(f => f[0]), get = n => (files.find(f => f[0] === n) || [])[1] || '';
ok(['[Content_Types].xml', '_rels/.rels', 'ppt/presentation.xml', 'ppt/_rels/presentation.xml.rels', 'ppt/slideMasters/slideMaster1.xml', 'ppt/slideLayouts/slideLayout1.xml', 'ppt/theme/theme1.xml', 'ppt/slides/slide1.xml', 'ppt/slides/slide2.xml', 'ppt/slides/_rels/slide2.xml.rels'].every(n => names.includes(n)), 'pptx: every part of the package');
ok((get('[Content_Types].xml').match(/slide\+xml/g) || []).length === 2 && (get('ppt/presentation.xml').match(/<p:sldId /g) || []).length === 2, 'pptx: each slide declared and listed once');
ok(/rId2" Type="[^"]+\/slide" Target="slides\/slide1.xml"/.test(get('ppt/_rels/presentation.xml.rels')) && /rId4" Type="[^"]+\/theme"/.test(get('ppt/_rels/presentation.xml.rels')), 'pptx: relationships of the presentation');
ok(get('ppt/slides/slide1.xml').includes('حزمة &lt;المجلس&gt; &amp; 2026') && !get('ppt/slides/slide1.xml').includes('<المجلس>'), 'pptx: text is escaped');
ok(/rtl="1"/.test(get('ppt/slides/slide2.xml')) && /<a:tbl>/.test(get('ppt/slides/slide2.xml')), 'pptx: right to left, with a real table');
// every part is well-formed: tags open and close in order
const wellFormed = x => { const st = []; const re = /<(\/?)([A-Za-z][\w:.-]*)((?:\s+[\w:.-]+="[^"]*")*)\s*(\/?)>/g; let m;
  const body = x.replace(/<\?xml[^?]*\?>/, ''); let last = 0, txt = '';
  while ((m = re.exec(body))) { txt += body.slice(last, m.index); last = re.lastIndex; if (m[4]) continue; if (m[1]) { if (st.pop() !== m[2]) return false; } else st.push(m[2]); }
  txt += body.slice(last); return st.length === 0 && !/[<>]/.test(txt); };
ok(files.every(f => wellFormed(f[1])), 'pptx: every XML part is well-formed');
const ts = A.tableSlides('العملاء', ['الاسم'], Array.from({ length: 30 }, (_, i) => ['ع' + i]));
ok(ts.length === 3 && ts[2].table.rows.length === 6 && ts[0].title.includes('(1/3)'), 'pptx: a long table over several slides, 12 rows each');
ok(A.pptxParts([]).filter(f => /slides\/slide\d+\.xml$/.test(f[0])).length === 1, 'pptx: never an empty deck');

// ---- OpenDocument text ----
const od = A.odtContent([{ t: 'h', text: 'تقرير' }, { t: 'p', text: 'نص <مهم>' }, { t: 'table', rows: [['أ', 'ب'], ['1']] }]);
ok(wellFormed(od) && od.includes('نص &lt;مهم&gt;') && od.includes('table:number-columns-repeated="2"') && od.includes('rl-tb'), 'odt: headings, paragraphs and tables, right to left, escaped, short rows filled');
ok(A.odtContent([], { rtl: false }).includes('lr-tb'), 'odt: left to right in English');

console.log(`${pass} passed, ${fail} failed`);
if (fail) process.exit(1);
