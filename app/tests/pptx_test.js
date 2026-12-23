// node app/tests/pptx_test.js — 0332 the PowerPoint writer: slides cut by rows, header repeated, the package's parts and their links,
// the right-to-left table, characters escaped (must say 0 failed)
const P = require('../src/pptx_lib.js');
let pass = 0, fail = 0;
const ok = (c, n, x) => { if (c) pass++; else { fail++; console.log('FAIL', n, x === undefined ? '' : JSON.stringify(x)); } };

const rows = [['الاسم', 'المبلغ']].concat(Array.from({ length: 30 }, (_, i) => ['بند ' + (i + 1), String(i * 10)]));
const plan = P.pptxPlan({ title: 'تقرير', slides: [{ title: 'المبيعات', rows }, { title: 'ملخص', lines: ['سطر 1', 'سطر 2'] }, { title: 'فارغ', rows: [] }] });
ok(plan.length === 1 + 3 + 1, 'cover + 30 rows in 3 slides of 12 + one text slide; an empty table adds nothing', plan.length);
ok(plan[1].rows.length === 13 && plan[3].rows.length === 7 && plan[2].rows[0][0] === 'الاسم', 'each slide repeats the header', plan.map(p => p.rows && p.rows.length));
ok(plan[1].title === 'المبيعات (1/3)' && plan[3].title === 'المبيعات (3/3)', 'slides of one table are numbered');
ok(plan[2].rows[1][0] === 'بند 13', 'the second slide starts at row 13');

const parts = P.pptxParts({ title: 'A & <B>', sub: 'x', mark: 'صدّره: سارة', slides: [{ title: 'T', rows: [['a', 'b', 'c'], ['1', '2', '3']] }] });
const names = parts.map(p => p[0]), get = n => (parts.find(p => p[0] === n) || [])[1] || '';
['[Content_Types].xml', '_rels/.rels', 'ppt/presentation.xml', 'ppt/_rels/presentation.xml.rels', 'ppt/slideMasters/slideMaster1.xml', 'ppt/slideLayouts/slideLayout1.xml',
  'ppt/theme/theme1.xml', 'ppt/slides/slide1.xml', 'ppt/slides/slide2.xml', 'ppt/slides/_rels/slide2.xml.rels'].forEach(n => ok(names.includes(n), 'part ' + n));
ok((get('[Content_Types].xml').match(/slide\+xml/g) || []).length === 2, 'every slide is declared once');
ok(/rId3" Type="[^"]+\/slide" Target="slides\/slide1.xml"/.test(get('ppt/_rels/presentation.xml.rels')) && /r:id="rId4"/.test(get('ppt/presentation.xml')), 'slides linked from the presentation');
ok(get('ppt/slides/slide1.xml').includes('A &amp; &lt;B&gt;'), 'text is escaped');
const s2 = get('ppt/slides/slide2.xml');
ok(s2.includes('rtl="1"') && s2.indexOf('<a:t>c</a:t>') < s2.indexOf('<a:t>a</a:t>'), 'Arabic deck: the table reads right to left (first column on the right)');
ok(s2.includes('صدّره: سارة'), 'the exporter mark is on every slide');
const en = P.pptxParts({ title: 'x', rtl: false, slides: [{ title: 'T', rows: [['a', 'b'], ['1', '2']] }] }).find(p => p[0] === 'ppt/slides/slide2.xml')[1];
ok(!en.includes('rtl="1"') && en.indexOf('<a:t>a</a:t>') < en.indexOf('<a:t>b</a:t>'), 'English deck: left to right');
// every XML part is well formed enough: tags balance
const bal = x => { const st = []; for (const m of x.replace(/<\?[^>]*\?>/g, '').matchAll(/<(\/?)([a-zA-Z:_][\w:.-]*)[^>]*?(\/?)>/g)) { if (m[3]) continue; if (m[1]) { if (st.pop() !== m[2]) return false; } else st.push(m[2]); } return st.length === 0; };
parts.forEach(([n, x]) => ok(bal(x), 'balanced tags in ' + n));
console.log(`pptx: ${pass} passed, ${fail} failed`);
if (fail) process.exit(1);
