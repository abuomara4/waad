// node app/tests/mkt55_test.js — 0355 plain logic (must say 0 failed)
const M = require('../src/mkt55pure.js');
let pass = 0, fail = 0;
const ok = (c, n, x) => { if (c) pass++; else { fail++; console.log('FAIL', n, x === undefined ? '' : JSON.stringify(x)); } };
const eq = (a, b) => JSON.stringify(a) === JSON.stringify(b);

// sharing a job
const j = { company: 'شركة الاختبار', company_en: 'Test Co', title: 'محاسب', title_en: 'Accountant', city: 'الرياض', dept: 'المالية', positions: 2, description: 'وصف', requirements: 'خبرة سنتين' }, u = 'https://app.test/#/jobs/test?j=1';
const t = M.jobText(j, u, false);
ok(t.startsWith('شركة الاختبار توظف: محاسب') && t.includes('عدد الشواغر: 2') && t.endsWith(u), 'job: the Arabic text names the company, the job and ends with the link', t);
ok(M.jobText(j, u, true).startsWith('Test Co is hiring: Accountant') && M.jobText({ company: 'x', title: 'y' }, u, true).startsWith('x is hiring: y'), 'job: the English text, falling back to the Arabic names');
const L = M.shareLinks(t, u, 'محاسب');
ok(Object.values(L).every(x => decodeURIComponent(x).includes(u)), 'job: every share address carries the public link');
ok(new URL(L.x).searchParams.get('text').length <= 280 && M.shortText('أ'.repeat(900), u).length <= 280, 'job: the X text fits', new URL(L.x).searchParams.get('text').length);
ok(decodeURIComponent(M.shareLinks(M.jobText(Object.assign({}, j, { description: 'كلمة '.repeat(400), requirements: 'شرط '.repeat(400) }), u), u, 's').email).includes(u), 'job: a long text cut for e-mail keeps its link');

// the survey's file
ok(eq(M.surveyCols(['المسمى أو الدرجة *', 'الربيع الأدنى', 'الوسيط *', 'الربيع الأعلى']), { label: 0, p25: 1, median: 2, p75: 3 }), 'survey: the Arabic headers');
ok(eq(M.surveyCols(['P75', 'Job Title', 'Median (SAR)', 'P25']), { label: 1, p25: 3, median: 2, p75: 0 }), 'survey: English headers in any order', M.surveyCols(['P75', 'Job Title', 'Median (SAR)', 'P25']));
ok(M.amount('12,500.50') === 12500.5 && M.amount('١٢٥٠٠') === 12500 && M.amount('SAR 9000') === 9000 && M.amount('') === null && M.amount('abc') === undefined && M.amount('-5') === undefined && M.amount('0') === undefined, 'survey: amounts in either digits; words, zero and negatives refused');
const c = { label: 0, p25: 1, median: 2, p75: 3 }, B = rs => rs.map((r, i) => ({ r, no: i + 2 }));
let s = M.surveyRows(B([['محاسب', '7000', '8000', '9500'], ['فني', '', '4000', ''], ['', '', '', ''], ['مدير', '20000', '18000', '25000'], ['محاسبه', 'x', '5', ''], ['محاسب', '1', '2', '3'], ['بلا وسيط', '1', '', '']]), c, 'month');
ok(s.rows.length === 2 && eq(s.bad, [5, 6, 7, 8]) && s.rows[1].p25 === null, 'survey: good rows kept; out of order, unreadable, repeated and without a median reported by line', s);
s = M.surveyRows(B([['محاسب', '84000', '96000', '120000']]), c, 'year'); ok(eq(s.rows[0], { label: 'محاسب', p25: 7000, median: 8000, p75: 10000 }), 'survey: a year\'s pay becomes a month\'s');
const G = [{ id: 'g1', code: 'G5', name: 'إدارة وسطى', name_en: 'Middle' }];
ok(M.suggest('g5', G, []) === 'g:g1' && M.suggest('إداره وسطي', G, ['محاسب أول']) === 'g:g1' && M.suggest('محاسب اول', G, ['محاسب أول']) === 't:محاسب أول' && M.suggest('محاسب', G, ['محاسب أول']) === '', 'survey: matched by the same name only, never by likeness');

// the comparison
const R = [{ row: 1, label: 'محاسب', p25: 7000, median: 8000, p75: 9500, pay: 6000 }, { row: 1, label: 'محاسب', p25: 7000, median: 8000, p75: 9500, pay: 7500 }, { row: 1, label: 'محاسب', p25: 7000, median: 8000, p75: 9500, pay: 8000 },
  { row: 2, label: 'مدير', p25: 15000, median: 20000, p75: 24000, pay: 25000 }, { row: null, pay: 3000, median: null }];
ok(eq(R.map(M.band), ['low', 'below', 'above', 'high', 'none']), 'market: the five places', R.map(M.band));
const q = M.summary(R);
ok(q.n === 4 && q.out === 1 && q.gap === 2500 && q.year === 30000 && q.under === 2 && q.compa === M.compa(46500, 44000), 'market: 2,500 a month (30,000 a year) brings two people to the median', q);
ok(M.compa(6000, 8000) === 75 && M.compa(5, 0) === null && M.summary([]).compa === null, 'market: compa-ratio is pay over the median');
const br = M.byRow(R); ok(br[0].label === 'محاسب' && br[0].n === 3 && br[0].avg === 7166.67 && br[0].gap === 2500 && br[1].compa === 125, 'market: by survey row, the furthest below first', br);
ok(M.band({ pay: 5, median: 6, p25: null, p75: null }) === 'below' && M.band({ pay: 7, median: 6, p25: null, p75: null }) === 'above', 'market: a survey with a median only');

// the mailing: the same rule as the sender (mkt_mail.py)
ok(M.fill('مرحبا {الاسم}، من {المنشأة}', '', 'أ') === 'مرحبا، من أ' && M.fill('Hi { name }', 'Sara$&', '') === 'Hi Sara$&', 'mail: the name, or a greeting without it');
ok(M.subject('عرض {الاسم}', 'سارة', '') === 'إعلان: عرض سارة' && M.subject('New', '', '') === 'Ad: New' && M.subject('إعلان افتتاح', '', '') === 'إعلان افتتاح', 'mail: the subject says it is an advertisement');
ok(M.mailDays(250, 100) === 3 && M.mailDays(0, 100) === 0 && M.mailDays(100, 100) === 1, 'mail: how many days the daily limit takes');
ok(eq(M.tplVars('مرحبا {الاسم} {الرقم} {company}'), ['{الرقم}']) && M.holes(M.TPL[0].ar[2]).length === 4 && M.holes('نص كامل').length === 0, 'mail: an unknown field and blanks left in a starter are named', M.holes(M.TPL[0].ar[2]));
ok(M.TPL.every(x => ['ar', 'en'].every(k => x[k].length === 3 && x[k][1].length <= 150 && x[k][2].length >= 10) && M.isAr(x.ar[2]) && !M.isAr(x.en[2])), 'mail: every starter in both languages');

// the calendar
const w = M.month('2026-12'); ok(w[0][0].d === '2026-11-29' && w[0][2].d === '2026-12-01' && w[0][2].in && !w[0][0].in && w[w.length - 1].some(x => x.d === '2026-12-31'), 'calendar: December 2026 starts on a Tuesday', w[0]);
ok(M.month('2026-02').length === 4 && M.shift('2026-12', 1) === '2027-01' && M.shift('2026-01', -1) === '2025-12', 'calendar: a four-week month, the next and the previous');
console.log(pass + ' passed, ' + fail + ' failed'); process.exit(fail ? 1 : 0);
