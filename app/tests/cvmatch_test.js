// Tests for app/src/cvmatch.js (CV analysis, 0177). Run: node app/tests/cvmatch_test.js  (must end with "0 failed")
const CVM = require('../src/cvmatch.js');
let pass = 0, fail = 0;
const ok = (c, name) => { if (c) pass++; else fail++; console.log((c ? 'PASS ' : 'FAIL ') + name); };

// ---- an Arabic CV for an HR specialist ----
const ar = `سارة محمد العتيبي
تاريخ الميلاد: 1995/04/12   الجنسية: سعودية   الحالة الاجتماعية: متزوجة
البريد: sara.o@example.com   الجوال: 055 123 4567
المؤهل: بكالوريوس إدارة الموارد البشرية - جامعة الملك سعود 2013 - 2017
الخبرات:
أخصائية موارد بشرية - شركة النخبة 2019 - 2022
إعداد مسيرات الرواتب ورفعها في مدد، ومتابعة التأمينات الاجتماعية والتوظيف.
مسؤولة موارد بشرية - مؤسسة الأفق 01/2022 - حتى الآن
تطبيق نظام العمل السعودي، تقييم الأداء، إعداد التقارير باستخدام إكسل.
مهارات: Excel متقدم، AutoCAD، التسويق الرقمي، القيادة
اللغات: العربية (الأم)، الإنجليزية (جيد)
الشهادات: SHRM-CP`;
const reqAr = { must: ['الرواتب', 'التأمينات الاجتماعية', 'نظام العمل', 'Excel', 'مدد', 'قوى'], nice: ['تقييم الأداء', 'Power BI'], years: 5, edu: 'bachelor', langs: ['ar', 'en'], certs: ['shrm-cp'] };
const a = CVM.analyse(ar, reqAr, { today: '2026-12-01' });
// must: payroll ✓ GOSI ✓ labour law ✓ Excel ✓ (إكسل) Mudad ✓ Qiwa ✗ → 5/6
ok(a.matched.map(x => x.term).join('|') === 'الرواتب|التأمينات الاجتماعية|نظام العمل|Excel|مدد' && a.missing.join() === 'قوى', 'Arabic CV: 5 of 6 required skills found, «قوى» missing');
ok(a.matched.every(x => x.evidence.length > 10), 'Arabic CV: each match carries the CV text that proves it');
ok(a.matched[0].evidence.includes('إعداد مسيرات الرواتب') && a.matched.find(x => x.term === 'نظام العمل').evidence.includes('مؤسسة الأفق'), 'evidence: shown in the CV\'s own spelling (إعداد، مؤسسة), not the normalised one');
const mixed = 'إِدارةُ  الموارد\tالبشريّة ٢٠١٩—٢٠٢٢ ـــ Excel';
ok(CVM.normMap(mixed).t === CVM.norm(mixed) && CVM.normMap(ar).t === CVM.norm(ar), 'evidence: the position map gives exactly the same normalised text');
// years: 2019–2022 and 01/2022–now (Dec 2026) overlap from Jan 2022 → Jan 2019 … Dec 2026 = 7.9 → 8; the 2013–2017 line is university, not counted
ok(a.years === 8, 'Arabic CV: 8 years of experience from the date ranges, the university years left out (got ' + a.years + ')');
ok(a.edu === 'bachelor' && a.langs.join() === 'ar,en' && a.certs.join() === 'shrm-cp', 'Arabic CV: bachelor, Arabic and English, SHRM-CP');
// score: must 5/6 × 50 = 41.67; nice 1/2 × 15 = 7.5; years 8 ≥ 5 → 15; edu bachelor = bachelor → 10; langs 2/2 → 5; certs 1/1 → 5 → 84.17 → 84
ok(a.score === 84 && a.band === 'high', 'Arabic CV: score 84 (41.67 + 7.5 + 15 + 10 + 5 + 5), high match (got ' + a.score + ')');
ok(a.personal.join() === 'age,nationality,marital', 'Arabic CV: birth date, nationality and marital status found and kept out of the score');
ok(a.unrelated.includes('autocad') && a.unrelated.includes('digital marketing') && a.unrelated.includes('leadership') && !a.unrelated.includes('excel') && !a.unrelated.includes('payroll'),
  'Arabic CV: AutoCAD, digital marketing and leadership are listed as not related to this job; the required skills are not');
ok(a.contact.email === 'sara.o@example.com' && /055 ?123 ?4567/.test(a.contact.phone), 'Arabic CV: e-mail and phone read');
// the same CV without the personal lines scores the same: they never count
const clean = ar.split('\n').filter(l => !l.startsWith('تاريخ الميلاد')).join('\n');   // only the personal line goes
ok(CVM.analyse(clean, reqAr, { today: '2026-12-01' }).score === a.score, 'fairness: removing birth date, nationality and marital status changes nothing in the score');
ok(CVM.analyse(ar.replace('سارة محمد العتيبي', 'Mohammed Khan'), reqAr, { today: '2026-12-01' }).score === a.score, 'fairness: another name gives the same score');

// ---- an English CV for an accountant ----
const en = `JOHN DOE — Accountant
Date of birth: 1990  |  Gender: Male
Education: BSc Accounting, University of Lahore, 2008 - 2012
Experience
Senior Accountant, Alpha Trading LLC        03/2016 - 02/2020
- Bank reconciliation, accounts payable, VAT returns
Accountant, Beta Contracting                 2020 - present
- Financial statements under IFRS, budgeting, SAP
Skills: MS Office, Python, Negotiation
Certifications: CMA`;
const reqEn = { must: ['VAT', 'IFRS', 'Financial statements', 'Bank reconciliation', 'Zakat'], nice: ['SAP', 'Oracle'], years: 6, edu: 'bachelor', langs: [], certs: ['socpa'] };
const e = CVM.analyse(en, reqEn, { today: '2026-12-01' });
ok(e.matched.length === 4 && e.missing.join() === 'Zakat' && e.nice_matched.map(x => x.term).join() === 'SAP', 'English CV: 4 of 5 required (zakat missing), SAP of the preferred');
// years: Mar 2016 – Feb 2020 (3.92) + 2020 – Dec 2026 (6.92) — overlap Jan–Feb 2020 counted once: Mar 2016 … Dec 2026 = 10.83 → 11
ok(e.years === 11, 'English CV: 11 years from the dated jobs, the university years left out (got ' + e.years + ')');
// must 4/5 × 50 = 40; nice 1/2 × 15 = 7.5; years 11 ≥ 6 → 15; edu bachelor → 10; certs SOCPA asked, CMA held → 0 of 5 → 72.5 ÷ 95 × 100 = 76.3 → 76 (no languages asked: weight not used)
ok(e.score === 76 && e.band === 'high', 'English CV: score 72.5 of 95 → 76 (got ' + e.score + ')');
ok(e.personal.includes('age') && e.personal.includes('gender') && e.unrelated.includes('python') && e.unrelated.includes('cma'), 'English CV: age and gender kept out; Python and CMA not related to this job');

// ---- years: stated experience and edge cases ----
ok(CVM.years('خبرة 7 سنوات في المبيعات', '2026-12-01') === 7 && CVM.years('over 12 years of experience', '2026-12-01') === 12, 'years: «خبرة 7 سنوات» and «12 years of experience»');
ok(CVM.years('2015 - 2018\n2016 - 2019', '2026-12-01') === 5, 'years: overlapping jobs 2015–2018 and 2016–2019 → 2015 … end of 2019 = 5 years, not 6');
ok(CVM.years('Phone 0551234567, ID 1098765432', '2026-12-01') === 0, 'years: phone and ID numbers are not dates');

// ---- requirements from a job description ----
const jd = { skills: 'إعداد مسيرات الرواتب\nالتأمينات الاجتماعية\nإجادة Excel\nيفضل: Power BI', qualifications: 'بكالوريوس في الموارد البشرية أو إدارة الأعمال\nإجادة اللغة الإنجليزية\nشهادة SHRM-CP ميزة', experience: '3 سنوات خبرة في مجال مشابه' };
const rq = CVM.reqsFrom(jd, { requirements: 'معرفة نظام العمل السعودي' });
ok(rq.years === 3 && rq.edu === 'bachelor' && rq.langs.join() === 'en' && rq.certs.join() === 'shrm-cp', 'requirements: 3 years, bachelor, English and SHRM-CP read from the job description');
ok(rq.must.length === 4 && rq.must.some(m => /الرواتب/.test(m)) && rq.must.some(m => /نظام العمل/.test(m)) && rq.nice.join() === 'Power BI', 'requirements: payroll, GOSI, Excel and labour law required; Power BI preferred');

// ---- matching rules ----
ok(CVM.find(CVM.norm('خبرة بالتسويق'), 'التسويق') >= 0 && CVM.find(CVM.norm('وبالتسويق الرقمي'), 'التسويق') >= 0, 'match: Arabic prefixes (بال، وبال) are the same word');
ok(CVM.find(CVM.norm('javascript'), 'java') < 0 && CVM.find(CVM.norm('SAPPHIRE'), 'sap') < 0, 'match: Java is not found inside JavaScript, SAP not inside Sapphire');
ok(CVM.analyse('', { must: ['excel'] }).score === 0 && CVM.analyse('anything', {}).score === null, 'match: an empty CV scores 0; a job with no requirements gives no score');

// ---- PDF lines from glyph positions (as Chromium / some Word exports write Arabic) ----
// «سارة العتيبي» on one line: glyphs given left to right as on the page, in presentation forms; then an English line below
const G = (str, x, w, y, dir) => ({ str, dir: dir || 'rtl', transform: [10, 0, 0, 10, x, y], width: w, height: 10 });
const glyphs = [G('ﻲ', 100, 4, 700), G('ﺒ', 104, 4, 700), G('ﻴ', 108, 4, 700), G('ﺘ', 112, 4, 700), G('ﻌ', 116, 4, 700), G('ﻟ', 120, 4, 700), G('ا', 124, 4, 700),
  G('ة', 134, 4, 700), G('ر', 138, 4, 700), G('ا', 142, 4, 700), G('ﺳ', 146, 4, 700), G('Excel', 100, 25, 680, 'ltr'), G('Advanced', 130, 40, 680, 'ltr')];
ok(CVM.pdfLines(glyphs.slice().reverse()) === 'سارة العتيبي\nExcel Advanced', 'PDF: glyphs left to right in presentation forms → «سارة العتيبي», and the English line stays in order (any item order)');
// an Arabic line with an English word inside: «مهارات Power BI متقدمة» — the English run keeps its order
const mix = [G('ﺔ', 100, 4, 600), G('ﻣ', 104, 4, 600), G('ﺪ', 108, 4, 600), G('ﻘ', 112, 4, 600), G('ﺘ', 116, 4, 600), G('ﻣ', 120, 4, 600), G('Power', 130, 22, 600, 'ltr'), G('BI', 155, 8, 600, 'ltr'),
  G('ت', 170, 4, 600), G('ا', 174, 4, 600), G('ر', 178, 4, 600), G('ﺎ', 182, 4, 600), G('ﻬ', 186, 4, 600), G('ﻣ', 190, 4, 600)];
ok(CVM.pdfLines(mix) === 'مهارات Power BI متقدمة', 'PDF: an English run inside an Arabic line keeps its own order (got «' + CVM.pdfLines(mix) + '»)');

ok(CVM.norm('بكالوریوس مھارات کمبیوتر') === CVM.norm('بكالوريوس مهارات كمبيوتر') && CVM.normMap('ی ھ ک').t === CVM.norm('ی ھ ک'), 'PDF: the Persian shapes of yeh, heh and kaf that PDF fonts carry count as the Arabic letters');
console.log(pass + ' passed, ' + fail + ' failed');
process.exit(fail ? 1 : 0);
