'use strict';
/* ===== «مساعد وعد»: the search engine behind the assistant, used by the system (assistant.js) and the website
   (site/build.py copies this file into site/assistant.js). Pure: no network, no outside AI service; everything it knows
   is Waad's own published text. Arabic is normalised (hamza forms, taa marbuta, alef maqsura, diacritics, Arabic digits),
   light-stemmed, and Saudi/Gulf everyday words are mapped to the words the texts use; documents are ranked with BM25.
   Excluded from i18n/extract.py (no UI text here). ===== */
const AE = (() => {
  const DIAC = /[ً-ٰٟـ]/g;
  const norm = s => String(s == null ? '' : s).toLowerCase().replace(DIAC, '')
    .replace(/[إأآٱ]/g, 'ا').replace(/ى/g, 'ي').replace(/ة/g, 'ه').replace(/ؤ/g, 'و').replace(/ئ/g, 'ي')
    .replace(/[٠-٩]/g, d => '٠١٢٣٤٥٦٧٨٩'.indexOf(d)).replace(/[۰-۹]/g, d => '۰۱۲۳۴۵۶۷۸۹'.indexOf(d))
    .replace(/[^\p{L}\p{N}]+/gu, ' ').trim();
  // words that carry no meaning for the search (question words, dialect fillers, pronouns)
  const STOP = new Set(('في من على الى عن هل ما ماذا كيف وش ايش شو شنو ليش لماذا متى وين اين ابي ابغي ابغا ابغى ودي اريد ابا ' +
    'كم اذا اذ لما عند لين حتى لو عندي عندنا انا احنا نحن هو هي هم انت انتم لي لنا يا مع او و ثم هذا هذه ذلك تلك الذي التي اللي كان يكون تكون ' +
    'لا نعم ممكن تقدر اقدر نقدر يمكن يمكنني بس فقط كل اي عشان علشان حق حقي حقنا مرحبا السلام عليكم شكرا لو سمحت ' +
    'the a an is are was be to of for how what do does i my me we our you your can in on at with please and or it this that long much many get طيب زين ايه يعني عنده عندكم عليه فيه وانا اذا مو مب اعرف ابي اقدر يصير تصير صار هالشي بعد كذا حقت').split(' ').map(norm));
  // everyday words → the words Waad's texts use (each group is searched as one meaning)
  const GROUPS = [
    'اجازه اجازات عطله فكه leave vacation holiday', 'راتب رواتب معاش مرتب اجر اجور salary payroll pay wage', 'مسير مسيرات payroll',
    'موظف موظفين عامل عمال عماله منسوب staff employee employees worker', 'استقاله استقال استقل استقيل resign resignation quit', 'سلفه سلف قرض advance loan',
    'حضور انصراف بصمه دوام تاخير تاخر غياب attendance punch late absence', 'استئذان استاذان اذن permission permit',
    'فاتوره فواتير invoice invoices bill', 'عميل عملاء زبون زباين customer customers client', 'مورد موردين supplier suppliers vendor',
    'مخزون مستودع مستودعات بضاعه اصناف صنف stock inventory warehouse item', 'تامينات gosi التامينات', 'زكاه zakat',
    'ضريبه vat قيمه مضافه tax', 'زاتكا فاتوره الكترونيه فوتره zatca einvoice', 'نهايه خدمه مكافاه مخالصه مستحقات استحقاق eos gratuity settlement end of service',
    'خزن تخزين يخزن تخزن حفظ تنحفظ ينحفظ استضافه سيرفر خادم stored storage hosting server', 'تصدير استخراج export',
    'استيراد استورد ارفع رفع اكسل excel import upload', 'زياده علاوه raise increase', 'جماعي جماعيه bulk', 'طباعه اطبع print', 'عرض سعر عروض اسعار quote quotation', 'اصل اصول ثابت ثابته asset assets', 'جرد تسويه stocktake count adjustment', 'مسار مسارات workflow route', 'اضيف اضافه جديد جديده انشئ انشاء add new create',
    'تجربه probation', 'اشعار انذار notice', 'عقد عقود contract', 'مرضيه مرضي sick', 'امومه وضع ولاده maternity', 'زواج marriage',
    'وفاه عزاء bereavement death', 'حج hajj', 'سعوده نطاقات nitaqat saudization', 'اقامه مقيم iqama', 'تاشيره خروج عوده visa exit reentry',
    'عمل اضافي اوفرتايم overtime', 'شفت ورديه ورديات shift', 'عن بعد remote', 'تقييم اداء performance review', 'توظيف تعيين مرشح مرشحين recruit hiring candidate',
    'تدريب training course', 'مشروع مشاريع project projects', 'مبيعات بيع sales', 'مشتريات شراء purchase purchasing', 'محاسبه قيود قيد journal accounting',
    'ميزانيه budget', 'نقطه بيع كاشير pos cashier', 'تقرير تقارير report reports', 'صلاحيه صلاحيات permission permissions access role',
    'كلمه مرور باسورد رمز password', 'دخول تسجيل login signin', 'جوال تطبيق app mobile phone', 'سعر اسعار باقه باقات اشتراك plan pricing price plans subscription',
    'تعريف خطاب شهاده certificate letter', 'تذكره طيران ticket', 'عهده custody', 'مصروف مصروفات مطالبه expense expenses claim',
    'رحله انتداب سفر trip travel', 'جزاء جزاءات مخالفه penalty', 'نموذج نماذج form forms', 'اعتماد اعتمادات موافقه approval approvals approve',
    'طلب طلبات request requests', 'رصيد balance', 'سياسه سياسات لائحه policy policies', 'عربيه انجليزي لغه language', 'دعم مساعده support help',
  ].map(g => g.split(' '));
  const stem = w => {
    if (/^[a-z0-9]+$/.test(w)) return w.length > 4 ? w.replace(/(ing|ed|es|s)$/, '') : w;
    let s = w;
    if (s.length > 4 && /[^ا]ت$/.test(s)) s = s.slice(0, -1);   // verbs: استقلت → استقل
    for (const p of ['وبال', 'وال', 'بال', 'كال', 'فال', 'لل', 'ال']) if (s.startsWith(p) && s.length - p.length >= 3) { s = s.slice(p.length); break; }
    if (s.length > 4 && /^[وف]/.test(s)) s = s.slice(1);
    for (const x of ['هما', 'كما', 'تين', 'ات', 'ون', 'ين', 'ان', 'ها', 'هم', 'كم', 'نا', 'يه', 'ه', 'ي', 'ك'])
      if (s.endsWith(x) && s.length - x.length >= 3) { s = s.slice(0, -x.length); break; }
    return s;
  };
  const GMAP = new Map(); GROUPS.forEach((g, i) => g.forEach(w => GMAP.set(stem(norm(w)), i)));
  const GSTEM = GROUPS.map(g => g.map(w => stem(norm(w))));
  const tokens = s => norm(s).split(' ').filter(w => w && !STOP.has(w)).map(stem).filter(w => w.length > 1);
  const expand = toks => { const out = new Map(); toks.forEach(t => { out.set(t, 1); const g = GMAP.get(t);
    if (g != null) GROUPS[g].forEach(w => { const k = stem(norm(w)); if (!out.has(k)) out.set(k, 0.6); }); }); return out; };
  // docs: [{ t: title, x: text, ... }] → an index; the title counts three times
  function index(docs) {
    const tf = docs.map(d => { const m = new Map(); const add = (s, w) => tokens(s).forEach(t => m.set(t, (m.get(t) || 0) + w)); add(d.t, 3); add(d.k || '', 2); add(d.x, 1); return m; });
    const df = new Map(); tf.forEach(m => m.forEach((_, t) => df.set(t, (df.get(t) || 0) + 1)));
    const len = tf.map(m => [...m.values()].reduce((a, b) => a + b, 0)), avg = len.reduce((a, b) => a + b, 0) / Math.max(1, len.length);
    const kw = docs.map(d => new Set(tokens(d.k || '')));   // a subsection heading names exactly what its paragraph is about
    return { docs, tf, df, len, avg, kw, n: docs.length };
  }
  function search(ix, q, n = 5) {
    const qt = expand(tokens(q)); if (!qt.size) return [];
    const k1 = 1.4, b = 0.7, res = [], base = tokens(q).map(t => [t, GMAP.get(t)]);
    ix.tf.forEach((m, i) => { let s = 0, hit = 0;
      qt.forEach((w, t) => { const f = m.get(t); if (!f) return; hit += w; const idf = Math.log(1 + (ix.n - ix.df.get(t) + 0.5) / (ix.df.get(t) + 0.5));
        s += w * idf * (f * (k1 + 1)) / (f + k1 * (1 - b + b * ix.len[i] / ix.avg)); });
      let kh = 0; if (ix.kw) qt.forEach((w, t) => { if (w === 1 && ix.kw[i].has(t)) kh++; });
      // cov: the share of the question's own words (not their related words) that this document has — Rasheed answers only when
      // most of the question is there (owner 2026-12-14: «اي شي مايعرفه مايجاوب عليه»)
      // a rare word weighs more than a common one, and a word no text has weighs the most («كيف استخرج رخصة قيادة»); a related word counts 0.8
      let a = 0, z = 0; base.forEach(([t, g]) => { const w = Math.log(1 + (ix.n - (ix.df.get(t) || 0) + 0.5) / ((ix.df.get(t) || 0) + 0.5)); z += w; a += m.has(t) ? w : g != null && GSTEM[g].some(x => m.has(x)) ? w * 0.8 : 0; });
      const cov = z ? a / z : 0;
      if (s > 0) res.push({ d: ix.docs[i], s: s * (0.6 + 0.4 * Math.min(1, hit / [...qt.values()].filter(v => v === 1).length)) * (1 + 0.3 * kh), cov }); });
    return res.sort((a, b) => b.s - a.s).slice(0, n);
  }
  const artNo = n => Math.floor(n) + (n % 1 ? ' bis' : '');
  const has = (q, re) => re.test(norm(q));
  // ---- the Labor Law (documents c:'l', site/kb/labor_law.json from the Bureau of Experts' official text) ----
  const docText = d => d.c === 'l' ? [(d.tx || '') + ' ' + (d.nt || []).join(' '), ''] : d.x;   // search text of a document
  const ord = s => ' ' + norm(s).replace(/ين(?= |$)/g, 'ون') + ' ';   // «السابعة والسبعين» = «السابعة والسبعون»
  // an article asked for by number or by name: «المادة 77», «ماده ٧٧», «المادة السابعة والسبعون», «article 77»
  function lawFind(docs, q) {
    const n = norm(q), law = docs.filter(d => d.c === 'l'); if (!law.length) return null;
    const m = n.match(/(?:ماده|مواد|article|art)\s*(\d{1,3})(?!\d)/) || n.match(/(?:^|\s)(\d{1,3})\s*(?:من\s*)?نظام العمل/);
    if (m && /مكرر|bis/.test(n)) { const b = law.find(d => d.n === +m[1] + 0.1); if (b) return b; }
    if (m) return law.find(d => d.n === +m[1]) || { c: 'l', none: +m[1], u: law[0].u };
    if (!/ماده/.test(n)) return null;
    const qo = ord(q); let best = null;
    law.forEach(d => { const k = ord((d.tt || d.t)[0] || d.t).trim(); if (qo.includes(' ' + k + ' ') && (!best || k.length > best.k.length)) best = { d, k }; });
    return best ? best.d : null;
  }
  // a number with its noun: Arabic 3–10 takes the plural, 11–99 the singular «يوما»; English 1 takes the singular
  const NOUN = { 'يوم': ['أيام', 'يوما'], 'ساعة': ['ساعات', 'ساعة'], 'سنة': ['سنوات', 'سنة'], 'شهر': ['أشهر', 'شهرا'], 'فاتورة': ['فواتير', 'فاتورة'], 'دقيقة': ['دقائق', 'دقيقة'], 'موظف': ['موظفين', 'موظفا'] };
  const cnt = (t, en) => en ? t.replace(/(^|[^\d.,])1 (invoice|day|hour|year|month|minute|employee|item|request|customer|document|contract)s\b/g, '$11 $2')
    : t.replace(/(^|[^\d.,])(\d{1,3}(?:,\d{3})*|\d+)\s+(يوم|ساعة|سنة|شهر|فاتورة|دقيقة|موظف)(?![\u0621-\u064A])/g, (m, b, num, w) => { const k = +num.replace(/,/g, '') % 100; return b + num + ' ' + (k >= 3 && k <= 10 ? NOUN[w][0] : k >= 11 ? NOUN[w][1] : w); });
  const DECREE = /\(\s*م\s*\/\s*\d+\s*\)\s*و?تاريخ\s*[\d /]+هـ?/;
  // the answer card for an article: the text in force, what happened to it (decree and date), the official source
  function lawCard(d, W) {
    if (d.none) return { text: W('لم أجد المادة ' + d.none + ' في النص الرسمي المنشور لنظام العمل.', 'Article ' + d.none + ' is not in the published official text of the Labor Law.'), link: d.u, linkLabel: W('النص الرسمي لنظام العمل', 'Official text of the Labor Law') };
    const nt = d.nt || [], last = nt[nt.length - 1] || '';
    const dec = ((last.match(DECREE) || [''])[0]).replace(/\s+/g, ' ').replace(/\(\s*/, '(').replace(/\s*\)/, ')').replace(/\s*\/\s*/g, '/').replace(/(\d) هـ/, '$1هـ').trim();
    const by = dec ? W(' بالمرسوم الملكي ' + dec, ' by Royal Decree ' + dec) : '';
    const note = { replaced: W('هذا نص المادة الساري بعد تعديلها' + by + '.', 'This is the article as in force, amended' + by + '.'),
      added: W('مادة أضيفت إلى النظام' + by + '.', 'An article added to the law' + by + '.'),
      repealed: W('أُلغيت هذه المادة' + by + '.', 'This article was repealed' + by + '.'),
      merged: W('دُمج حكم هذه المادة' + (d.into ? ' في ' + d.into.join(' و') : '') + by + '.', 'This article was merged into ' + (d.into ? d.into.join(', ') : 'other articles') + by + '.'),
      partial: W('عُدّلت هذه المادة جزئيا: هذا نصها، وبعده التعديلات كما نُشرت.', 'This article was amended in part: its text, then the amendments as published.') }[d.st] || '';
    return { title: [(d.tt || d.t)[0] + ' · نظام العمل', 'Labor Law · Article ' + artNo(d.n)], text: d.tx || (d.st === 'repealed' ? last : ''), law: true,
      note: note + W('', ' Official text, in Arabic.'), list: d.st === 'partial' ? nt : null,
      ref: W('نظام العمل الصادر بالمرسوم الملكي (م/51) وتاريخ 1426/8/23هـ، النص الرسمي في هيئة الخبراء بمجلس الوزراء', 'Saudi Labor Law, Royal Decree M/51 of 23/8/1426H, official text from the Bureau of Experts at the Council of Ministers'),
      link: d.u, linkLabel: W('النص الرسمي', 'Official text'), rel: d.st === 'merged' && d.into ? d.into : null };
  }
  // a guide paragraph that cites an article («(المادة 117)»): that article, to show its official text with the answer
  function lawCited(docs, d) {
    const src = [].concat(d.xx || d.x || []).join(' ') + ' ' + (d.r || ''), m = src.match(/الماد[ةه]\s*\(?(\d{1,3})(?!\d)/);
    return m ? docs.find(x => x.c === 'l' && x.n === +m[1] && x.tx) || null : null;
  }
  // ================= what people ask most, answered from one text each (kb/rasheed.py → documents c:'k'), the sums, the prices =================
  const RX = new Map(), rx = p => { let r = RX.get(p); if (!r) RX.set(p, r = [p[0] === '!', new RegExp(p.replace(/^!/, '').replace(/~/g, '(?:^| )[وفب]?(?:ال|لل?)?'))]); return r; };
  const fits = (pats, n) => pats.every(p => { const [no, r] = rx(p); return no ? !r.test(n) : r.test(n); });
  const factDocs = docs => docs.k_ || (docs.k_ = docs.filter(d => d.c === 'k'));
  const fact = (docs, q) => { const n = norm(q); return factDocs(docs).find(d => fits(d.m, n)) || null; };
  const law = (docs, n) => docs.find(d => d.c === 'l' && d.n === n) || null;
  // an answer from one of these documents: its text, its source, and the article's official text under it
  const factCard = (docs, d, E) => ({ id: d.i, title: d.tt || d.t, text: E.T(d.xx || d.x), ref: d.r || '', lawx: d.n ? law(docs, d.n) : null, go: d.go || '', link: d.u && !d.go ? d.u : '', linkLabel: E.W('اقرأ المزيد', 'Read more') });

  // ---- everyday words of the dialects → the words the texts and the patterns know (whole words only) ----
  const SAY = {}; ('كيف:شلون,اشلون,ازاي,ازي,كيفاش,كيفية,شلونها|وين:فين,وينه,منين,فينه|كم:كام,قديش,اديش,قداش,جم|بكم:بكام,بقديش|ابي:عايز,عاوز,عايزه,عاوزه,بدي,اشتي,ابغا,ابغى,أبغى,ابغي,بغيت|لي:ليا,الي|اليوم:النهارده,النهاردة|الان:دلوقتي,دلوقت,هلق,الحين,هلحين,ذحين|زوجي:جوزي,رجلي_|وش:شو,ايش,إيش,ايه,إيه,شنو,وشو,اش|راتب:معاش,مرتب|راتبي:معاشي,مرتبي|راتبه:معاشه,مرتبه|مجانيه:ببلاش|هل:هو_|بدون:بلا,بلاش,من_غير|لانه:عشان_').split('|').forEach(g => { const [to, fr] = g.split(':'); fr.split(',').forEach(w => { if (!w.includes('_')) SAY[norm(w)] = to; }); });
  const say = q => String(q == null ? '' : q).replace(/[\u0621-\u0652]+/g, w => SAY[norm(w)] || w);
  // ---- the figures of a question: wage, basic, housing, years, months, days, hours, people, a date ----
  const WN = { واحد: 1, واحده: 1, اثنين: 2, ثلاث: 3, ثلاثه: 3, اربع: 4, اربعه: 4, خمس: 5, خمسه: 5, ست: 6, سته: 6, سبع: 7, سبعه: 7, ثمان: 8, ثماني: 8, ثمانيه: 8, تسع: 9, تسعه: 9, عشر: 10, عشره: 10, خمسطعش: 15, عشرين: 20, ثلاثين: 30, اربعين: 40, خمسين: 50, ستين: 60, تسعين: 90,
    two: 2, three: 3, four: 4, five: 5, six: 6, seven: 7, eight: 8, nine: 9, ten: 10 };
  const UN = '(?:سنه|سنين|سنوات|سنوت|سنوي|عام|اعوام|شهر|شهور|اشهر|يوم|ايام|ساعه|ساعات|years?|yrs?|months?|days?|hours?|hrs?)';
  function slots(q) {
    let s = ' ' + String(q == null ? '' : q).toLowerCase().replace(DIAC, '').replace(/[٠-٩]/g, d => '٠١٢٣٤٥٦٧٨٩'.indexOf(d)).replace(/[۰-۹]/g, d => '۰۱۲۳۴۵۶۷۸۹'.indexOf(d)) + ' ';
    const o = {};
    // two dates are a length of service («بدأت 1/1/2020 وآخر يوم 31/12/2026»): whole years, then the part of the last one
    const ds = [...s.matchAll(/(\d{4})[-\/](\d{1,2})[-\/](\d{1,2})|(\d{1,2})[-\/](\d{1,2})[-\/](\d{4})/g)].map(x => (x[1] ? Date.UTC(+x[1], x[2] - 1, +x[3]) : Date.UTC(+x[6], x[5] - 1, +x[4]))).sort((a, b) => a - b);
    if (ds.length === 2 && ds[1] - ds[0] > 25 * 864e5) { const a = new Date(ds[0]), e = new Date(ds[1] + 864e5); let y = 0; while (addY(a, y + 1) <= e) y++; o.years = Math.round((y + (e - addY(a, y)) / (addY(a, y + 1) - addY(a, y))) * 100) / 100; s = s.replace(/\d{4}[-\/]\d{1,2}[-\/]\d{1,2}|\d{1,2}[-\/]\d{1,2}[-\/]\d{4}/g, ' '); }
    const dm = s.match(/(\d{1,2})[-\/](\d{1,2})[-\/](\d{4})/), m = s.match(/(\d{4})[-\/](\d{1,2})[-\/](\d{1,2})/) || (dm && [dm[0], dm[3], dm[2], dm[1]]);
    if (m) { o.date = `${m[1]}-${String(m[2]).padStart(2, '0')}-${String(m[3]).padStart(2, '0')}`; s = s.replace(m[0], ' '); }
    // «1 اكتوبر 2026», «1 Oct 2026»
    const MN = [/يناير|كانون الثاني|\bjan/, /فبراير|شباط|\bfeb/, /مارس|اذار|\bmar/, /ابريل|أبريل|نيسان|\bapr/, /مايو|ايار|\bmay/, /يونيو|يونيه|حزيران|\bjun/, /يوليو|يوليه|تموز|\bjul/, /اغسطس|أغسطس|\baug/, /سبتمبر|ايلول|\bsep/, /اكتوبر|أكتوبر|تشرين الاول|\boct/, /نوفمبر|تشرين الثاني|\bnov/, /ديسمبر|كانون الاول|\bdec/];
    const dw = !o.date && s.match(/(\d{1,2})\s*([\u0621-\u064aa-z]+(?: (?:الاول|الثاني))?)\s*(\d{4})/); if (dw) { const k = MN.findIndex(r => r.test(dw[2])); if (k >= 0) { o.date = `${dw[3]}-${String(k + 1).padStart(2, '0')}-${dw[1].padStart(2, '0')}`; s = s.replace(dw[0], ' '); } }
    s = s.replace(/(\d)[,٬](?=\d{3})/g, '$1').replace(/٫/g, '.').replace(/(\d)\.(\d)/g, '$1§$2').replace(/%|٪/g, ' pct ');
    s = ' ' + norm(s.replace(/§/g, 'زززز')).replace(/زززز/g, '.') + ' ';
    s = s.replace(/(\d)([a-z\u0621-\u064a])/g, '$1 $2').replace(/([\u0621-\u064a])(\d)/g, '$1 $2');
    s = s.replace(/ سنتين /g, ' 2 سنه ').replace(/ عامين /g, ' 2 سنه ').replace(/ شهرين /g, ' 2 شهر ').replace(/ يومين /g, ' 2 يوم ').replace(/ ساعتين /g, ' 2 ساعه ').replace(/ الفين /g, ' 2000 ').replace(/ و?(?:ال)?ساعه (?:ال)?(?:وحده|واحده) /g, ' 1 ساعه ');
    s = s.replace(new RegExp(' (' + Object.keys(WN).join('|') + ')(?= (?:' + UN + '|الاف|الف|thousand) )', 'g'), (_, w) => ' ' + WN[w]);
    s = s.replace(/ (\d+(?:\.\d+)?) (?:الف|الاف|k|thousand)(?= )/g, (_, a) => ' ' + a * 1000).replace(/(\d+000) و? ?(\d{3})(?= )/g, (_, a, b) => +a + +b);
    s = s.replace(/ (سنه|سنوات|سنين|شهر) و ?(?:نص|نصف) /g, ' $1 ½ ').replace(/ (\d+) (سنه|سنوات|سنين) ½ /g, (_, a, u) => ` ${+a + 0.5} ${u} `).replace(/ (\d+) (?:years?) and a half /g, (_, a) => ` ${+a + 0.5} years `);
    s = s.replace(/(خدمتي|خدمت|خدم|بعد|لي|اشتغلت|خدمه) (سنه|سنه وحده|سنه واحده)(?= )/g, '$1 1 سنه').replace(/ ½ /g, ' ').replace(/ a year /g, ' 1 year ');
    const pr = [...s.matchAll(/ (\d{1,3}) (?:(?:موظف|موظفين|سعوديين|سعودي|منهم|واحد|نفر|شخص) ){0,2}(?:راتبهم|رواتبهم|اجرهم|اجورهم|ب|براتب|راتب|كل واحد) (\d{4,5}) /g)].map(x => [+x[1], +x[2]]); if (pr.length) o.pairs = pr;   // «10 سعوديين رواتبهم 4500 و4 رواتبهم 3500»
    const t = s.trim().split(/\s+/), isN = x => /^\d+(\.\d+)?$/.test(x), rest = [];
    const near = (i, re) => re.test(t[i - 1] || '') || (/^(ال)?(كلي|اجمالي|شهري|شهريا|كامل|الكامل|كله|كلها|شامل|هو|كان|يساوي|صار|له|لي|هي|of|is|ب|حوالي|حدود|ريال)$/.test(t[i - 1] || '') && re.test(t[i - 2] || ''));
    t.forEach((x, i) => { if (!isN(x)) return; const v = +x, a = t[i + 1] || '', put = (k, val) => { if (o[k] == null) o[k] = val; };
      if (/^(سن(?:ه|وات|وت|ين|وي)|عام$|اعوام|year|yr)/.test(a)) return put('years', v);
      if (/^(شهر$|شهور|اشهر|month)/.test(a) && v < 100) { if (/^(قبل|من|منذ)$/.test(t[i - 1] || '') && /(تزوج|زواج|ولد|وضع|استقل|استقال|married)/.test(s)) { o.ago = v; return; } return put('months', v); }
      if (/^(يوم|ايام|day)/.test(a)) return put('days', v);
      if (/^(ساع|hour|hr)/.test(a)) { if (near(i, /^و?(دوامي|دوامه|دوام|الدوام|يوميا|daily)$/) || /^(باليوم|يوميا|في اليوم|a day)$/.test(t[i + 2] || '')) return put('daily', v); if (/^(زياده|زايده|اضافي|اضافيه|اوفرتايم|overtime)$/.test(t[i + 2] || '')) { o.hours = v; return; } return put('hours', v); }
      if (/^(جيجا|gb|giga)/.test(a)) return put('gb', v);
      if (/^pct/.test(a)) return put('pct', v);
      if (/^(سعودي|سعوديين|saudi)/.test(a) && v < 1000) return put('saudis', v);
      if (/^(موظف|موظفين|موظفه|عامل|عمال|شخص|employee|staff|worker|people)/.test(a)) return put('people', v);
      if (near(i, /^(و?(ال)?اساس(ي|يه|يها|ه|ها)?|basic)$/)) return put('basic', v);
      if (near(i, /^(و?(ال)?سكن(ه|ها|ي)?|housing)$/)) return put('housing', v);
      if (near(i, /^(و?ال?نقل|و?نقل|مواصلات|والمواصلات|transport)$/)) return put('transport', v);
      if (near(i, /^(خدمتي|خدمه|خدمت|خدم|الخدمه|service)$/) && v < 60) return put('years', v);
      if (near(i, /^(راتبي|راتبه|راتبها|راتب|الراتب|الاجمالي|لراتب|براتب|مرتبي|معاشي|اجري|اجره|اجر|الاجر|لاجر|salary|wage|pay|اجمالي)$/) && v >= 100) return put('wage', v);
      if (v >= 1990 && v <= 2040 && /^(من|في|منذ|سنه|عام|قبل|بعد|بسنه|من_سنه|since|in|from|before|after)$/.test(t[i - 1] || '')) return;   // «مسجل من 2015» is a year, never an amount
      rest.push(v); });
    if (o.wage == null && o.basic != null) { const w = rest.find(v => v > o.basic); if (w != null) o.wage = w; }   // «اجر العامل 6000 الاساسي 4500»: the larger is the whole wage
    if (o.wage != null && o.basic != null && o.wage < o.basic) { const x = o.wage; o.wage = o.basic; o.basic = x; }
    if (o.wage == null && o.basic == null) { const w = rest.find(v => v >= 1000); if (w != null) { o.guess = w; } }
    o.rest = rest; o.exp = /(غير (ال)?سعودي|اجنبي|وافد|مقيم|non saudi|expat|foreign)/.test(s) ? 1 : /(سعودي|saudi)/.test(s) ? 0 : null;
    return o;
  }
  // ---- the calculators' formulas (site/pages/tools.html; tests compare the two) ----
  const addY = (d, k) => { const x = new Date(Date.UTC(d.getUTCFullYear() + k, d.getUTCMonth(), d.getUTCDate())); if (x.getUTCMonth() !== d.getUTCMonth()) x.setUTCDate(0); return x; };
  const r2 = v => Math.round((v + Number.EPSILON) * 100) / 100;
  const SUM = {
    // Art. 84 the full award, Art. 85 the share on resignation
    eos: (w, y) => { const full = y <= 5 ? w / 2 * y : w / 2 * 5 + w * (y - 5), fr = y < 2 ? 0 : y <= 5 ? 1 / 3 : y < 10 ? 2 / 3 : 1; return { full: r2(full), fr, res: r2(full * fr) }; },
    // Art. 77: 15 days a year (open-ended) or the remaining term, at least two months
    unfair: (w, y, left) => r2(Math.max(left ? w * left : w / 2 * y, 2 * w)),
    annuity: (isNew, day) => !isNew ? 9 : 9 + 0.5 * ['2025-07-01', '2026-07-01', '2027-07-01', '2028-07-01'].filter(d => day >= d).length,
    gosi: (base0, isNew, day) => { const base = Math.min(Math.max(base0, 1500), 45000), an = SUM.annuity(isNew, day); return { base, emp: r2(base * (an + 0.75) / 100), er: r2(base * (an + 2.75) / 100), pe: an + 0.75, pr: an + 2.75, exp: r2(base * 0.02) }; },
    ot: (total, basic, h, dh) => { const d = dh || 8, rate = total / 30 / d + 0.5 * basic / 30 / d; return { rate: r2(rate), pay: r2(rate * h) }; },
    sick: (w, n) => { const a = Math.min(n, 30), b = Math.min(Math.max(n - 30, 0), 60), c = Math.min(Math.max(n - 90, 0), 30); return { a, b, c, over: Math.max(n - 120, 0), pay: r2(a * w / 30 + b * w / 30 * 0.75) }; },
    vat: (a, inc) => { const net = inc ? a / 1.15 : a; return { net: r2(net), v: r2(net * 0.15), t: r2(net * 1.15) }; },
    probation: (d, n) => new Date(Date.parse(d + 'T00:00:00Z') + (Math.min(n, 180) - 1) * 864e5).toISOString().slice(0, 10),
  };
  // ZATCA's withholding rates (General Guideline, May 2026), as in the calculator
  const WHT = [[/(اداره|اداريه|management)/, 20, 'أتعاب الإدارة', 'management fees'], [/(اتاو|حقوق (الامتياز|استخدام)|royalt|امتياز)/, 15, 'الإتاوات', 'royalties'], [/(ارباح|توزيع|dividend)/, 5, 'توزيعات الأرباح', 'dividends'], [/(ايجار|rent)/, 5, 'الإيجار', 'rent'], [/(قرض|فوايد|عوايد|loan|interest)/, 5, 'عوائد القروض', 'loan charges'], [/(تامين|insurance)/, 5, 'أقساط التأمين', 'insurance premiums'], [/(فني|استشار|تقني|برمج|technical|consult)/, 5, 'الخدمات الفنية والاستشارية', 'technical and consulting services'], [/(طيران|جوي|بحري|air|sea)/, 5, 'تذاكر الطيران والشحن', 'air tickets and freight'], [/(بري|land)/, 15, 'النقل البري', 'land transport']];
  const Q_OT = /(اضافي|اضافيه|اوفر ?تايم|overtime|ساع[^ ]* (ال)?(زياده|زايده))/;
  const Q_EOS = /(مكاف|نهايه (ال)?خدم|gratuity|end of service|(^| )eos( |$))/, Q_RES = /(استقال|استقل|ستقيل|resign|quit)/, Q_FIRE = /(فنش|فصل|طرد|انهاء|انهت|انهو|ينهي|تنهي|فسخ|terminat|fired|dismiss)/;
  const Q_HOWM = /(كم|احسب|حساب|احسبها|حاسبه|how much|calculat|compute)/, Q_UNF = /(تعسفي|غير مشروع|بدون (اي )?سبب|بلا (اي )?سبب|دون (اي )?سبب|من غير سبب|(^| )77( |$)|unfair|without reason|wrongful)/;
  // which sum a question asks for; null = none
  function sumKind(n, s) {
    const w = s.wage || s.basic || s.guess, lv = /(اجاز|رصيدي|رصيد سنوي|leave|vacation)/.test(n);
    if (s.pairs && /(سعودي|سعوديين|نطاقات|saudi)/.test(n)) return 'nitw';
    if (s.people && s.saudis != null) return 'nit';
    if (s.date && /(تجرب|probation)/.test(n)) return 'prob';
    if (/(استقطاع|نستقطع|يستقطع|withholding)/.test(n) && (w || s.rest[0]) && !/(راتب|تامينات|موظف|gosi)/.test(n)) return 'wht';
    if (s.gb && /(مساحه|زياده|اضافي|تكلف|بكم|كم|سعر|storage|extra)/.test(n)) return 'gb';
    if (/(تعادل|اتعادل|break ?even)/.test(n) && s.rest.length >= 3) return 'be';
    if (/(اهلاك|depreciation)/.test(n) && s.years && (w || s.rest[0])) return 'dep';
    if (/(غرامه|غرم|\bfine)/.test(n) && w && !/(زكاه|ضريب|تاخير الاقرار)/.test(n)) return 'fine';
    if (/(ضريب|vat|مضافه)/.test(n) && !/(استقطاع|زكاه|withholding)/.test(n) && (s.guess || s.rest[0] || s.wage) && !s.people && !/(راتب|2024|2025|2026|2027|عندنا|علينا|سعر (باقه|وعد|النظام|الاشتراك)|باقه|ماده|مليون|يلزم|نسجل|اسجل|تسجيل|دخلنا|بالسنه)/.test(n)) return 'vat';
    if (s.pct === 15 && (s.rest[0] || s.guess)) return 'vat';
    if (/(مرض|مريض|sick)/.test(n) && s.days && (w || Q_HOWM.test(n))) return 'sick';
    if (lv && s.days && w && !/(مرض|sick)/.test(n)) return 'lvpay';
    if (Q_UNF.test(n) && w && (s.years || s.months)) return 'unfair';
    if (/(باقي|متبقي)/.test(n) && s.months && w && Q_FIRE.test(n)) return 'unfair';
    if (/(اشعار|انذار|يبلغ|بلغنا|يعطينا خبر|notice)/.test(n) && w && /(بدون|دون|ما اكملت|ما كملت|بلا|قبل ما اكمل|ما بلغ|without)/.test(n) && !Q_EOS.test(n)) return 'nbreak';
    if (Q_OT.test(n) && w && s.hours) return 'ot';
    if (Q_OT.test(n) && Q_HOWM.test(n) && (w || s.hours) && !/(سياس|ميزاني|اقصي|حد)/.test(n)) return 'ot';
    if (/(صافي|net)/.test(n) && w && /(راتب|اساسي|salary|pay)/.test(n)) return 'net';
    if (/(تامين|gosi)/.test(n) && w && !/(طبي|medical|حد)/.test(n)) return 'gosi';
    if (/(سلف|قرض|loan|advance)/.test(n) && w && /(حد|خصم|قسط|يخصم|حسم|اقصي|كم|limit|deduct|max)/.test(n) && !Q_EOS.test(n)) return 'loan';
    if (w && s.days && /(غبت|غياب|غايب|تغيب|absent)/.test(n)) return 'absent';
    if (w && /((اجر|راتب|قيمه|اجره) (ال)?يوم|يوميه|daily (wage|rate))/.test(n)) return 'day';
    if (Q_UNF.test(n) && w && Q_HOWM.test(n)) return 'unfair';
    if (w && /(خصم|خصومات|حسم|حسومات|استقطاع|deduct)/.test(n) && /(اقصي|اعلي|حد|مجموع|كل الخصومات|max|limit)/.test(n) && !/(تامين|جزاء|غرام)/.test(n)) return 'half';
    if (Q_OT.test(n) && /(^| )(احسب|احسبها|احسبلي|نحسب) /.test(n) && !/كيف/.test(n) && !/(في النظام|مسير)/.test(n)) return 'ot';
    if (Q_EOS.test(n) && w && (s.years || s.months)) return 'eos';
    if (w && s.years && (Q_RES.test(n) || Q_FIRE.test(n) || /(خدم|service|كم (لي|يطلع|استحق|اخذ)|حقوقي|مستحقات)/.test(n)) && !lv) return 'eos';
    if (Q_EOS.test(n) && !/(اطبع|طباعه|print)/.test(n) && /(^(احسب|احسبها|calculate|compute)|احسب لي)/.test(n)) return 'eos';
    if (Q_EOS.test(n) && Q_HOWM.test(n) && !/(كيف|تنحسب|how is|يوم)/.test(n) && ((w && !Q_UNF.test(n)) || s.years)) return 'eos';
    if (lv && s.years && !/(مرض|sick|حج|hajj|بدون|زواج|وضع|دعوي)/.test(n)) return 'annual';
    return null;
  }
  // the sum itself: a card, or one short question for the figure that is missing. E = { W, F, M, day, tools }
  function sum(kind, s, n, E) {
    const { F, W, M } = E, w = s.wage || (s.basic ? s.basic + (s.housing || 0) + (s.transport || 0) : 0) || s.guess;
    const need = (slot, ar, en, opts) => ({ ask: slot, text: W(ar, en), opts });
    const tool = (id, ar, en) => ({ link: 'tools.html#' + id, linkLabel: W(ar, en) });
    const YR = [W('سنتان', '2 years'), W('5 سنوات', '5 years'), W('10 سنوات', '10 years')], WG = ['5000', '8000', '12000'];
    const yrs = (s.years || 0) + (s.months || 0) / 12, svc = (s.years ? s.years + ' ' + W('سنة', 'years') : '') + (s.years && s.months ? ' ' + W('و', 'and') + ' ' : '') + (s.months ? s.months + ' ' + W('شهر', 'months') : '');
    if (kind === 'eos') {
      // a resignation with its years but no wage: the share is already known
      if (!w && yrs && Q_RES.test(n)) { const q3 = SUM.eos(1, yrs).fr, a = need('wage', '', '', WG); a.law = 85; a.title = ['مكافأة نهاية الخدمة عند الاستقالة', 'End-of-service award on resignation'];
        a.text = F('من يستقيل بعد خدمة {0} يستحق {1} (المادة 85). كم آخر أجر شهري بالريال لأحسب المبلغ؟', 'Resigning after {0} of service gives {1} (Article 85). What is the last monthly wage in riyals, so I work out the amount?', svc, q3 === 0 ? W('لا شيء من المكافأة، لأنها تبدأ من سنتين', 'none of the award, which starts at two years') : q3 === 1 ? W('المكافأة كاملة', 'the full award') : q3 > 0.5 ? W('ثلثي المكافأة', 'two thirds of the award') : W('ثلث المكافأة', 'one third of the award')); return a; }
      if (!w && yrs) { const q3 = SUM.eos(1, yrs), a = need('wage', '', '', WG); a.law = 84; a.title = ['مكافأة نهاية الخدمة', 'End-of-service award'];
        a.text = F('مكافأة خدمة {0} إذا انتهت العلاقة بغير الاستقالة، ومنه إغلاق المنشأة أو إنهاء صاحب العمل للعقد، كاملة وتساوي أجر {1} شهر (المادة 84)، وعند الاستقالة أجر {2} شهر (المادة 85). كم آخر أجر شهري بالريال لأحسب المبلغ؟', 'After {0} of service, when it ends other than by resignation (the company closing or ending the contract included), the award is full: {1} months\' wage (Article 84); on resignation {2} months\' (Article 85). What is the last monthly wage in riyals, so I work out the amount?', svc, q3.full, q3.res); return a; }
      if (!w) return need('wage', 'كم آخر أجر شهري بالريال؟ (الأساسي مع البدلات الثابتة)', 'What is the last monthly wage in riyals? (basic plus fixed allowances)', WG);
      if (!yrs) return need('years', 'كم سنة خدمة؟ اكتب عدد السنوات والأشهر.', 'How many years of service? Type the years and months.', YR);
      const r = SUM.eos(w, yrs);
      return Object.assign({ title: ['مكافأة نهاية الخدمة', 'End-of-service award'], law: 84, text: F('مكافأة نهاية الخدمة لأجر {0} ريال وخدمة {1}: إذا انتهت العلاقة بغير الاستقالة {2} ريال (م84)، وإذا كانت استقالة {3} ريال، أي {4}% منها (م85). الأجر هنا هو الأجر الفعلي: الأساسي مع البدلات الثابتة، ولا يشمل بدل الإجازة.',
        'End of service for a wage of SAR {0} and {1} of service: SAR {2} if it ends other than by resignation (Art. 84), SAR {3} on resignation, {4}% of it (Art. 85). The wage is the actual wage: basic plus fixed allowances; unused leave is not included.', M(w), svc, M(r.full), M(r.res), Math.round(r.fr * 100))
        + (Q_RES.test(n) && /(تزوج|زواج|ولدت|وضعت|married|birth)/.test(n) ? ' ' + F('والعاملة التي تنهي العقد خلال ستة أشهر من عقد زواجها أو ثلاثة أشهر من وضعها تستحق المكافأة كاملة: {0} ريال (المادة 87).', 'A woman who ends the contract within six months of her marriage or three of giving birth is due the full award: SAR {0} (Article 87).', M(r.full)) : '') + (yrs >= 10 ? ' ' + W('ومن أكمل عشر سنوات يستحقها كاملة ولو استقال.', 'After ten full years it is due in full even on resignation.') : '') + (yrs < 2 ? ' ' + W('ولا مكافأة عند الاستقالة قبل إكمال سنتين.', 'There is no award on resignation before two full years.') : '') }, tool('teos', 'حاسبة نهاية الخدمة', 'End-of-service calculator'));
    }
    if (kind === 'unfair') {
      const left = /(باقي|باقيه|متبقي|تبقي|المده الباقيه|remaining|left)/.test(n) ? (s.months || 0) + (s.years || 0) * 12 : 0;
      if (!left && !yrs) return need('years', 'كم سنة خدمت إن كان عقدك غير محدد المدة؟ أو اكتب: باقي في عقدي 5 شهور.', 'How many years of service, if the contract is open-ended? Or type: 5 months remaining.', YR);
      const v = SUM.unfair(w, yrs, left);
      return Object.assign({ title: ['التعويض عن الإنهاء لسبب غير مشروع', 'Compensation for unjustified termination'], law: 77, text: (left ? F('التعويض لأجر {0} ريال وباقي {1} شهر من عقد محدد المدة: {2} ريال، وهو أجر المدة الباقية ولا يقل عن أجر شهرين (المادة 77).', 'Compensation for a wage of SAR {0} with {1} months left on a fixed-term contract: SAR {2}, the wage of the remaining term and never less than two months (Article 77).', M(w), left, M(v))
        : F('التعويض لأجر {0} ريال وخدمة {1} بعقد غير محدد المدة: {2} ريال، وهو أجر 15 يوما عن كل سنة ولا يقل عن أجر شهرين (المادة 77). وإن كان عقدك محدد المدة فهو أجر المدة الباقية.', 'Compensation for a wage of SAR {0} and {1} of service on an open-ended contract: SAR {2}, 15 days\' wage per year and never less than two months (Article 77). On a fixed-term contract it is the wage of the remaining term.', M(w), svc, M(v)))
        + ' ' + W('وهو غير مكافأة نهاية الخدمة، فتستحقان معا، ما لم يحدد العقد تعويضا آخر.', 'It is separate from the end-of-service award, so both are due, unless the contract sets another compensation.') }, tool('tnot', 'حاسبة الإشعار والتعويض', 'Notice and compensation calculator'));
    }
    if (kind === 'ot') {
      if (!s.hours) return Object.assign({ law: 107 }, need('hours', 'كم ساعة إضافية؟', 'How many overtime hours?', [W('5 ساعات', '5 hours'), W('10 ساعات', '10 hours'), W('20 ساعة', '20 hours')]));
      if (!w) return need('wage', 'كم الراتب الشهري بالريال؟ واكتب الأساسي إن كان مختلفا، مثل: 6000 والأساسي 4000.', 'What is the monthly wage in riyals? Add the basic if it differs, such as: 6000 basic 4000.', WG);
      const total = s.wage || s.guess || w, basic = s.basic && s.basic <= total ? s.basic : total, dh = s.daily || 8, r = SUM.ot(total, basic, s.hours, dh);
      return Object.assign({ title: ['أجر العمل الإضافي', 'Overtime pay'], law: 107, text: F('أجر {0} ساعة إضافية لأجر شهري {1} ريال (الأساسي {2} ريال): {3} ريال. أجر الساعة الإضافية {4} ريال = أجر الساعة + 50% من أجر الساعة الأساسي (م107)، على 30 يوما × 8 ساعات.'.replace('8 ساعات', dh === 8 ? '8 ساعات' : dh + ' ساعة'),
        'Pay for {0} overtime hours on a monthly wage of SAR {1} (basic SAR {2}): SAR {3}. An overtime hour is SAR {4} = the hour\'s wage + 50% of the basic hour\'s wage (Art. 107), on 30 days × 8 hours.'.replace('× 8 hours', '× ' + dh + ' hours'), s.hours, M(total), M(basic), M(r.pay), M(r.rate))
        + (s.basic ? '' : ' ' + W('اعتبرت الراتب كله هو الأساسي لأنك لم تذكره؛ اكتب الأساسي ليكون الحساب أدق.', 'I took the whole wage as the basic because you did not give it; type the basic for an exact figure.')) }, tool('tot', 'حاسبة العمل الإضافي', 'Overtime calculator'));
    }
    if (kind === 'gosi' || kind === 'net') {
      if (!w) return need('wage', 'كم راتبك الأساسي مع بدل السكن بالريال؟', 'What is your basic wage plus housing allowance in riyals?', WG);
      const b0 = s.basic ? s.basic + (s.housing || 0) : w, all = s.basic ? s.basic + (s.housing || 0) + (s.transport || 0) : w, o = SUM.gosi(b0, false, E.day), x = SUM.gosi(b0, true, E.day), as = s.basic ? '' : ' ' + W('اعتبرت المبلغ هو الأساسي مع السكن، فهما الخاضعان للاشتراك.', 'I took the amount as basic plus housing, the wage contributions are based on.');
      const t = { title: kind === 'net' ? ['صافي الراتب بعد التأمينات', 'Net pay after GOSI'] : ['اشتراكات التأمينات', 'GOSI contributions'], ref: W('التأمينات الاجتماعية (gosi.gov.sa)', 'GOSI (gosi.gov.sa)') };
      const exp = F('غير السعودي لا يقتطع منه شيء، ويدفع صاحب العمل {0} ريال (2% للأخطار المهنية).', 'Nothing is taken from a non-Saudi; the employer pays SAR {0} (2% for occupational hazards).', M(o.exp));
      t.text = s.exp === 1 ? (kind === 'net' ? F('صافي الراتب {0} ريال.', 'Net pay SAR {0}.', M(all)) + ' ' : '') + exp
        : kind === 'net' ? F('السعودي المسجل قبل يوليو 2024: الصافي {0} ريال (إجمالي {1} ناقص {2}، أي {3}%).', 'A Saudi registered before July 2024: net SAR {0} (gross {1} less {2}, {3}%).', M(r2(all - o.emp)), M(all), M(o.emp), o.pe) + ' ' + F('والمشترك الجديد بعده: {0} ريال (يقتطع {1}، أي {2}%).', 'A new contributor since then: SAR {0} ({1} taken, {2}%).', M(r2(all - x.emp)), M(x.emp), x.pe)
          : F('على أجر خاضع للاشتراك {0} ريال، السعودي المسجل قبل يوليو 2024: يقتطع منه {1} ريال ({2}%) ويدفع صاحب العمل {3} ريال ({4}%).', 'On a contribution wage of SAR {0}, a Saudi registered before July 2024: SAR {1} from the employee ({2}%) and SAR {3} from the employer ({4}%).', M(o.base), M(o.emp), o.pe, M(o.er), o.pr) + ' ' + F('والمشترك الجديد بعده: {0} ريال ({1}%) و{2} ريال ({3}%).', 'A new contributor since then: SAR {0} ({1}%) and SAR {2} ({3}%).', M(x.emp), x.pe, M(x.er), x.pr) + (s.exp === 0 ? '' : ' ' + exp);
      t.text += as; return Object.assign(t, tool(kind === 'net' ? 'tnet' : 'tgosi', 'افتح الحاسبة', 'Open the calculator'));
    }
    // both sides, always: who ended the contract is easily misread, and a wrong side is a wrong figure
    if (kind === 'nbreak') return Object.assign({ title: ['ترك مهلة الإشعار', 'Not keeping the notice'], law: 76, text: F('في العقد غير محدد المدة والأجر الشهري، من ينهيه دون مهلة الإشعار يدفع أجرها لراتب {0} ريال: إن أنهاه صاحب العمل دفع للعامل {1} ريال (60 يوما)، وإن أنهاه العامل دفع لصاحب العمل {2} ريال (30 يوما)، ما لم يتفقا على أكثر من ذلك (المادتان 75 و76).', 'On an open-ended contract paid monthly, whoever ends it without the notice pays the wage for it. On SAR {0}: the employer pays the worker SAR {1} (60 days), the worker pays the employer SAR {2} (30 days), unless they agreed on more (Articles 75 and 76).', M(w), M(r2(w * 2)), M(w)) }, tool('tnot', 'حاسبة الإشعار والتعويض', 'Notice and compensation calculator'));
    if (kind === 'fine') return { title: ['الحد الأعلى للغرامة', 'Limit on a fine'], law: 70, text: F('أعلى غرامة عن المخالفة الواحدة لراتب {0} ريال: {1} ريال، وهو أجر خمسة أيام، ولا يقتطع للغرامات في الشهر الواحد أكثر منه (المادة 70).', 'The highest fine for one violation on SAR {0}: SAR {1}, five days\' wage, and no more than that is taken for fines in a month (Article 70).', M(w), M(r2(w / 6))) };
    if (kind === 'wht') { const a = s.guess || s.wage || s.rest[0], k = WHT.find(x => x[0].test(n));
      if (!k) return Object.assign({ title: ['ضريبة الاستقطاع', 'Withholding tax'], text: F('على {0} ريال لغير المقيم: {1} ريال إن كانت أتعاب إدارة (20%)، و{2} ريال للإتاوات والنقل البري والمدفوعات الأخرى (15%)، و{3} ريال للخدمات الفنية والاستشارية والإيجار والأرباح والتأمين والقروض وتذاكر الطيران والشحن (5%).', 'On SAR {0} to a non-resident: SAR {1} for management fees (20%), SAR {2} for royalties, land transport and other payments (15%), SAR {3} for technical and consulting services, rent, dividends, insurance, loans, air tickets and freight (5%).', M(a), M(a * 0.2), M(r2(a * 0.15)), M(r2(a * 0.05))) }, tool('twht', 'حاسبة الاستقطاع', 'Withholding calculator'));
      return Object.assign({ title: ['ضريبة الاستقطاع', 'Withholding tax'], ref: W('الدليل العام لضريبة الاستقطاع، هيئة الزكاة والضريبة والجمارك، مايو 2026', 'ZATCA General Guideline for Withholding Tax, May 2026'), text: F('ضريبة الاستقطاع على {0} بمبلغ {1} ريال لغير المقيم: {2} ريال ({3}%)، ويدفع للمستفيد {4} ريال. تورد خلال العشرة الأيام الأولى من الشهر التالي.', 'Withholding tax on {0} of SAR {1} to a non-resident: SAR {2} ({3}%), and SAR {4} goes to the payee. It is paid within the first ten days of the following month.', W(k[2], k[3]), M(a), M(r2(a * k[1] / 100)), k[1], M(r2(a * (1 - k[1] / 100)))) }, tool('twht', 'حاسبة الاستقطاع', 'Withholding calculator')); }
    if (kind === 'gb') { const u = Math.ceil(s.gb / 50); return { title: ['مساحة ملفات إضافية', 'Extra file storage'], link: 'pricing.html', linkLabel: W('صفحة الأسعار', 'Pricing page'), text: F('زيادة {0} جيجابايت = {1} × 50 جيجابايت بـ 49 ريالا للواحدة: {2} ريال شهريا شاملة الضريبة.', '{0} GB more = {1} × 50 GB at SAR 49 each: SAR {2} a month including VAT.', s.gb, u, M(u * 49)) }; }
    if (kind === 'be') { const v = s.rest.slice().sort((a, b) => b - a), fx = v[0], pr = v[1], vc = v[2], u = Math.ceil(fx / (pr - vc)); return Object.assign({ title: ['نقطة التعادل', 'Break-even'], text: F('بتكاليف ثابتة {0} ريال وسعر {1} ريال وتكلفة {2} ريال للوحدة: تتعادل عند بيع {3} وحدة، أي مبيعات {4} ريال. (الثابتة ÷ الربح من كل وحدة).', 'With fixed costs of SAR {0}, a price of SAR {1} and a cost of SAR {2} per unit you break even at {3} units, sales of SAR {4} (fixed costs ÷ profit per unit).', M(fx), M(pr), M(vc), u.toLocaleString('en-US'), M(u * pr)) }, tool('tbe', 'حاسبة نقطة التعادل', 'Break-even calculator')); }
    if (kind === 'dep') { const c = s.guess || s.wage || s.rest[0], y = s.years; return Object.assign({ title: ['الإهلاك بالقسط الثابت', 'Straight-line depreciation'], text: F('إهلاك أصل بتكلفة {0} ريال على {1} سنة دون قيمة متبقية: {2} ريال في السنة، و{3} ريال في الشهر.', 'An asset of SAR {0} over {1} years with no residual value: SAR {2} a year, SAR {3} a month.', M(c), y, M(r2(c / y)), M(r2(c / y / 12))) }, tool('tdep', 'حاسبة الإهلاك', 'Depreciation calculator')); }
    if (kind === 'half') return Object.assign({ title: ['الحد الأعلى للحسم من الأجر', 'Limit on deductions'], law: 93, text: F('أقصى مجموع للحسومات من راتب {0} ريال: {1} ريال، وهو نصف الأجر المستحق (المادة 93). وضمنه: قرض صاحب العمل حتى {2} ريال (10%)، ودين الحكم القضائي حتى {3} ريال (ربع الأجر) ما لم ينص الحكم على غيره (المادة 92).', 'The most that may be deducted in all from SAR {0}: SAR {1}, half the wage due (Article 93). Within it: the employer\'s loan up to SAR {2} (10%), and a court debt up to SAR {3} (a quarter) unless the judgment says otherwise (Article 92).', M(w), M(r2(w / 2)), M(r2(w * 0.1)), M(r2(w / 4))) }, tool('tded', 'حاسبة الحسم', 'Deductions calculator'));
    if (kind === 'nitw') { const full = s.pairs.filter(p => p[1] >= 4000).reduce((a, p) => a + p[0], 0), half = s.pairs.filter(p => p[1] >= 3000 && p[1] < 4000).reduce((a, p) => a + p[0], 0); return Object.assign({ title: ['احتساب السعوديين في نطاقات', 'How the Saudis count in Nitaqat'], ref: W('القراران الوزاريان 61706 و88444 (hrsd.gov.sa)', 'Ministerial decisions 61706 and 88444 (hrsd.gov.sa)'), text: F('يحتسبون {0}: {1} بأجر 4,000 ريال فأكثر كل واحد موظف كامل، و{2} بأجر من 3,000 إلى أقل من 4,000 كل واحد نصف، ومن دون 3,000 لا يحتسب. ومن 25 أبريل 2027 يصبح الحد 5,000 للكامل و4,000 للنصف.', 'They count as {0}: {1} paid SAR 4,000 or more count fully, {2} paid from 3,000 to under 4,000 count as half each, and below 3,000 none. From 25 April 2027 the limits become 5,000 and 4,000.', full + half / 2, full, half) }, tool('tnit', 'حاسبة نطاقات', 'Nitaqat calculator')); }
    if (kind === 'day') return { title: ['أجر اليوم', 'Daily wage'], text: F('أجر اليوم لراتب {0} ريال: {1} ريال (الأجر الشهري ÷ 30).', 'The daily wage on SAR {0} a month: SAR {1} (monthly wage ÷ 30).', M(w), M(r2(w / 30))) };
    if (kind === 'absent') return { title: ['أجر أيام الغياب', 'Pay for days absent'], law: 70, text: F('أجر {0} يوم غياب لراتب {1} ريال: {2} ريال (الأجر ÷ 30 × الأيام). لا يستحق العامل أجر ما تغيبه دون عذر، وأي غرامة فوقه لا تكون إلا وفق لائحة تنظيم العمل (المواد 66 و67 و70).', 'Pay for {0} days absent on SAR {1}: SAR {2} (wage ÷ 30 × days). Days missed without an excuse are not paid; any fine on top must follow the work regulation (Articles 66, 67 and 70).', s.days, M(w), M(r2(w / 30 * s.days))) };
    if (kind === 'lvpay') return Object.assign({ title: ['أجر رصيد الإجازة', 'Pay for unused leave'], law: 111, text: F('أجر {0} يوم إجازة غير مستخدمة لراتب {1} ريال: {2} ريال (الأجر ÷ 30 × الأيام). يستحقه العامل إذا ترك العمل قبل استعمالها (المادة 111)، ولا يجوز استبدالها بمال أثناء الخدمة (المادة 109).', 'Pay for {0} unused leave days on SAR {1}: SAR {2} (wage ÷ 30 × days). It is due when the worker leaves before using them (Article 111); leave may not be exchanged for money during service (Article 109).', s.days, M(w), M(r2(w / 30 * s.days))) }, tool('tleave', 'حاسبة الإجازة', 'Leave calculator'));
    if (kind === 'sick') { const r = SUM.sick(w || 0, s.days);
      return Object.assign({ title: ['أجر الإجازة المرضية', 'Sick leave pay'], law: 117, text: F('{0} يوم إجازة مرضية في السنة المرضية الواحدة: {1} يوم بأجر كامل، و{2} يوم بثلاثة أرباع الأجر، و{3} يوم دون أجر (المادة 117).', '{0} days of sick leave in one sick-leave year: {1} at full pay, {2} at three-quarters and {3} unpaid (Article 117).', s.days, r.a, r.b, r.c)
        + (w ? ' ' + F('لراتب {0} ريال يصرف عنها {1} ريال، أي ينقص {2} ريال عن أجر الأيام كاملة.', 'On SAR {0} that pays SAR {1}, SAR {2} less than full pay for those days.', M(w), M(r.pay), M(r2(w / 30 * s.days - r.pay))) : '') + (r.over ? ' ' + W('وما زاد على 120 يوما خارج مدة الإجازة المرضية في النظام.', 'Beyond 120 days is outside the sick leave the law gives.') : '') }, tool('tsick', 'حاسبة الإجازة المرضية', 'Sick leave calculator')); }
    if (kind === 'vat') { const a = s.guess || s.rest[0] || s.wage, inc = /(شامل|شامله|مع الضريبه|includ|inclusive)/.test(n) && !/(غير شامل|exclud)/.test(n), r = SUM.vat(a, inc);
      return Object.assign({ title: ['ضريبة القيمة المضافة 15%', 'VAT 15%'], ref: W('هيئة الزكاة والضريبة والجمارك (zatca.gov.sa)', 'ZATCA (zatca.gov.sa)'), text: F('قبل الضريبة {0} ريال، والضريبة 15% {1} ريال، والإجمالي {2} ريال.', 'Before VAT SAR {0}, VAT 15% SAR {1}, total SAR {2}.', M(r.net), M(r.v), M(r.t)) + (inc ? '' : ' ' + W('اعتبرت المبلغ قبل الضريبة؛ إن كان شاملا لها فاكتب «شامل».', 'I took the amount as before VAT; if it includes VAT, type «inclusive».')) }, tool('tvat', 'حاسبة الضريبة', 'VAT calculator')); }
    if (kind === 'nit') return Object.assign({ title: ['نسبة السعوديين', 'Share of Saudis'], text: F('{0} سعوديين من {1} موظفين = {2}%، إذا كان أجر كل سعودي (الأساسي والسكن) 4,000 ريال فأكثر. ومن 3,000 إلى أقل من 4,000 يحتسب نصف موظف، ومن 25 أبريل 2027 يصبح الحد 5,000. والتصنيف الفعلي ما تعرضه منصة قوى.', '{0} Saudis out of {1} staff = {2}%, if each Saudi\'s wage (basic and housing) is SAR 4,000 or more. From 3,000 to under 4,000 counts as half, and from 25 April 2027 the threshold is 5,000. The actual band is what Qiwa shows.', s.saudis, s.people, r2(s.saudis / s.people * 100)), ref: W('القراران الوزاريان 61706 و88444 (hrsd.gov.sa)', 'Ministerial decisions 61706 and 88444 (hrsd.gov.sa)') }, tool('tnit', 'حاسبة نطاقات', 'Nitaqat calculator'));
    if (kind === 'prob') { const d = s.days || (s.months ? Math.round(s.months * 30) : 0); if (!d) return need('days', 'كم مدة التجربة المكتوبة في العقد؟', 'How long is the probation written in the contract?', [W('90 يوما', '90 days'), W('180 يوما', '180 days')]);
      return Object.assign({ title: ['نهاية فترة التجربة', 'End of probation'], law: 53, text: F('تجربة {0} يوم من {1} تنتهي في {2}. ولا تحسب منها إجازات العيدين واليوم الوطني ويوم التأسيس والإجازة المرضية، فتمد بقدرها، ولا تزيد مدتها على 180 يوما (المادة 53).', 'A probation of {0} days from {1} ends on {2}. The Eid holidays, National Day, Founding Day and sick leave do not count and extend it; it may not exceed 180 days (Article 53).', Math.min(d, 180), s.date, SUM.probation(s.date, d)) }, tool('tprob', 'حاسبة التجربة', 'Probation calculator')); }
    if (kind === 'loan') return Object.assign({ title: ['حسم السلفة من الراتب', 'Deducting a loan'], law: 92, text: F('أقصى ما يحسم شهريا لاسترداد سلفة من راتب {0} ريال: {1} ريال (10% من الأجر، المادة 92)، ومجموع كل الحسومات لا يتجاوز نصف الأجر: {2} ريال (المادة 93).', 'The most that may be deducted each month for a loan on SAR {0}: SAR {1} (10% of the wage, Article 92); all deductions together may not exceed half the wage: SAR {2} (Article 93).', M(w), M(r2(w * 0.1)), M(r2(w / 2))) }, tool('tded', 'حاسبة الحسم', 'Deductions calculator'));
    if (kind === 'annual') return Object.assign({ title: ['الإجازة السنوية', 'Annual leave'], law: 109, text: s.years >= 5 ? F('بعد خدمة {0} تستحق 30 يوما في السنة على الأقل، لأنك أكملت خمس سنوات متصلة عند صاحب العمل نفسه، وقبلها 21 يوما (المادة 109).', 'After {0} of service you are due at least 30 days a year, having completed five continuous years with the same employer; before that it is 21 (Article 109).', svc) : F('في خدمة {0} تستحق 21 يوما في السنة على الأقل، وتصبح 30 يوما بعد إكمال خمس سنوات متصلة عند صاحب العمل نفسه (المادة 109).', 'With {0} of service you are due at least 21 days a year; it becomes 30 after five continuous years with the same employer (Article 109).', svc) }, tool('tleave', 'حاسبة الإجازة', 'Leave calculator'));
    return null;
  }
  // ---- the published plans (pages/pricing.html and migration 0242: keep the three in step) ----
  const PLANS = [{ k: /(^| )و?(ال)?اساس( |$)|asas/, n: ['أساس', 'Asas'], p: 699, inc: 20, x: 15, max: 50, m: ['الموارد البشرية والرواتب، والمالية والمحاسبة، ومكاتب المحاماة الشريكة', 'HR and payroll, finance and accounting, partner law firms'] },
    { k: /(^| )و?نمو( |$)|numow/, n: ['نمو', 'Numow'], p: 1299, inc: 50, x: 12, max: 150, m: ['أساس + المبيعات والفوترة الإلكترونية ونقاط البيع، والمشتريات، والمخزون، وتقنية المعلومات', 'Asas + sales, e-invoicing and POS, purchasing, inventory and IT'] },
    { k: /(^| )و?رياده( |$)|riyada/, n: ['ريادة', 'Riyada'], p: 2499, inc: 150, x: 10, max: 500, m: ['نمو + المشاريع والشؤون القانونية ومسارات الاعتماد المتقدمة ومجلس الإدارة، مع التقارير والتوقعات والفروع', 'Numow + projects, legal affairs, advanced approvals and the board, with reports, forecasts and branches'] },
    { k: /(^| )و?(ال)?موسسات( |$)|enterprise/, n: ['مؤسسات', 'Enterprise'], p: 4999, inc: 500, x: 8, max: 1e9, m: ['ريادة + جدول الصلاحيات والخطة الاستراتيجية ومكافآت المجلس ومجموعات الشركات واتفاقية مستوى خدمة', 'Riyada + the authority matrix, the strategic plan, board remuneration, groups of companies and an SLA'] }];
  // where each department starts, for «which plan has stock?»
  const MODP = [[3, /(جدول (ال)?صلاحيات|استراتيج|مكافات المجلس|مجموعه (ال)?(شركات|منشات)|القوايم الموحده|authority matrix|strategic plan)/], [2, /(مشاريع|مشروع|مقاولات|مستخلص|قانوني|قضايا|مجلس (ال)?اداره|فروع|سوات|تنبوي|project|contracting|legal|board|branches)/], [1, /(مبيعات|فوتره|فاتوره|فواتير|نقاط (ال)?بيع|نقطه (ال)?بيع|كاشير|مخزون|مستودع|مشتريات|تقنيه|عملاء|sales|invoic|pos|stock|inventory|purchas)/], [0, /(رواتب|موارد|حضور|محاسبه|ماليه|اجازات|payroll|hr|accounting|attendance)/]];
  const Q_PRICE = /(ارخص|اغلي|سعر|اسعار|السعر|الاسعار|بكم|تكلف|يكلف|كم الاشتراك|قيمه الاشتراك|price|pricing|cost|how much)/;
  // a price question holds nothing but price words, plan names, Waad and a headcount: «كم سعر الذهب» is not one
  const P_WORDS = /^(كم|سعر|اسعار|السعر|الاسعار|سعركم|اسعاركم|سعره|بكم|تكلفه|التكلفه|تكلف|يكلف|يكلفني|قيمه|اشتراك|الاشتراك|اشتراككم|باقه|الباقه|باقات|الباقات|باقتكم|باقاتكم|اساس|الاساس|نمو|رياده|موسسات|الموسسات|وعد|النظام|نظام|نظامكم|البرنامج|برنامجكم|عندكم|حق|حقكم|سنوي|السنوي|سنويا|شهري|الشهري|شهريا|بالسنه|بالشهر|السنه|الشهر|في|ابي|ابغي|اعرف|هو|هي|ايش|وش|ما|لو|سمحت|ارخص|اغلي|واحد|ادفع|بدفع|ندفع|موظف|موظفين|عامل|عمال|شخص|عندي|عندنا|شركه|شركتي|فيها|لشركه|منشاه|منشاتي|وانا|طيب|و|او|مع|على|علي|من|price|prices|pricing|cost|how|much|is|are|the|it|does|do|you|your|waad|system|plan|plans|subscription|for|of|a|per|month|year|monthly|yearly|asas|numow|riyada|enterprise|employees?|staff|people|we|have|i|what|to|pay|with|company|\d+)$/;
  const onlyPrice = n => n.split(' ').every(w => P_WORDS.test(w));
  function price(q, E, site) {
    const n = norm(q), { W, T, SAR } = E, named = PLANS.filter(p => p.k.test(n)), s = slots(q);
    const page = { link: 'pricing.html', linkLabel: W('صفحة الأسعار', 'Pricing page') }, num = s.people || (/^\D*\d+\D*$/.test(n) && site && Q_PRICE.test(n) && onlyPrice(n) && s.rest[0]) || 0;
    const term = W('الأسعار شاملة الضريبة. كل اشتراك سنوي: تدفعه مرة واحدة بسعر 10 أشهر (وفّر شهرين) أو شهريا لمدة 12 شهرا، وكل الباقات تبدأ بتجربة مجانية 14 يوما لا تنتهي قبل أول مسير رواتب معتمد (حتى 21 يوما إضافية)، ثم 7 أيام لتقرر. وإذا رُفض ملف حماية الأجور بسبب خطأ من وعد فالشهر التالي مجاني.', 'Prices include VAT. Every subscription is yearly: pay once at the price of 10 months (save 2 months) or monthly for 12 months, and every plan starts with a free 14-day trial that does not end before your first approved payroll (up to 21 more days), then 7 days to decide. If a wage protection file is rejected because of an error by Waad, the next month is free.');
    if (s.saudis != null || s.wage) return null;
    if (/(باقه|باقات|الباقه|plan)/.test(n) && !num && !/(كيف|زاد|تجاوز|الغي|تاخر)/.test(n)) { const m = MODP.find(x => x[1].test(n.replace(/(^| )(ال)?باق[^ ]*/g, ' '))); if (m && !(named.length && /(فرق|difference)/.test(n))) { const p = PLANS[m[0]];
      return Object.assign({ price: 1, title: W('الباقة المناسبة', 'The plan you need'), text: W('ما ذكرته يبدأ من باقة «' + T(p.n) + '» وما فوقها.', 'What you named starts with the ' + T(p.n) + ' plan.') + (named.length && !named.includes(p) && PLANS.indexOf(named[0]) < m[0] ? ' ' + W('وليس في «' + T(named[0].n) + '».', 'It is not in ' + T(named[0].n) + '.') : ''), list: [T(p.n) + ': ' + SAR(p.p) + W(' شهريا لمدة 12 شهرا أو ', ' a month for 12 months or ') + SAR(p.p * 10) + W(' مرة واحدة للسنة، تشمل ', ' once for the year, includes ') + p.inc + W(' موظفا. ', ' employees. ') + T(p.m)] }, page); } }
    if (num && (Q_PRICE.test(n) || /(ادفع|ندفع|اشتراك|باقه|يطلع|بالشهر|بالسنه|pay|plan)/.test(n) || (site && onlyPrice(n)))) {
      const fit = PLANS.filter(p => num <= p.max), nm = fit.filter(p => named.includes(p)), ok = nm.length ? nm : fit;   // a plan too small for the headcount: the ones that fit
      return Object.assign({ price: 1, title: W('سعر الاشتراك السنوي لـ ' + num + ' موظفا', 'Yearly subscription price for ' + num + ' employees'), text: term,
        list: ok.map(p => { const m = p.p + Math.max(0, num - p.inc) * p.x; return T(p.n) + ': ' + SAR(m * 10) + W(' مرة واحدة للسنة، أو ', ' once for the year, or ') + SAR(m) + W(' شهريا لمدة 12 شهرا', ' a month for 12 months') + ' (' + T(p.m) + ')'; }) }, page); }
    const row = p => T(p.n) + ': ' + SAR(p.p) + W(' شهريا لمدة 12 شهرا', ' a month for 12 months') + W('، أو ', ', or ') + SAR(p.p * 10) + W(' مرة واحدة للسنة، تشمل ', ' once for the year, includes ') + p.inc + W(' موظفا، وكل موظف إضافي ', ' employees, each extra one ') + SAR(p.x) + W(' شهريا', ' a month') + ' (' + (p.max >= 1e9 ? W('بلا حد', 'no limit') : W('حتى ', 'up to ') + p.max) + ')';
    if (named.length && (Q_PRICE.test(n) || /(باقه|باقات|الباقه|plan|الفرق|فرق|مميزات|وش في|فيها|تشمل|difference)/.test(n) || onlyPrice(n)))
      return Object.assign({ price: 1, title: named.length === 1 ? W('باقة «' + T(named[0].n) + '»', 'The ' + T(named[0].n) + ' plan') : W('الفرق بين الباقات', 'The plans compared'), list: named.map(p => row(p) + '. ' + W('فيها: ', 'It has: ') + T(p.m)), text: W('الأسعار شاملة الضريبة.', 'Prices include VAT.') }, page);
    if (Q_PRICE.test(n) && onlyPrice(n) || /^(ال)?(باقات|باقاتكم|الباقات|اسعار|اسعاركم|plans|pricing|price)$/.test(n))
      return Object.assign({ price: 1, title: W('الباقات والأسعار', 'Plans and prices'), list: PLANS.map(row).concat([W('من ' + (PLANS[2].inc + Math.floor((PLANS[3].p - PLANS[2].p) / PLANS[2].x) + 1) + ' موظفا «مؤسسات» أقل سعرا من «ريادة» وفيها إدارات أكثر', 'From ' + (PLANS[2].inc + Math.floor((PLANS[3].p - PLANS[2].p) / PLANS[2].x) + 1) + ' employees Enterprise costs less than Riyada and has more departments')]),
        text: W('شاملة الضريبة. كل اشتراك سنوي: ادفعه مرة واحدة بسعر 10 أشهر (وفّر شهرين) أو شهريا لمدة 12 شهرا. اكتب عدد موظفيك (مثل: 40 موظف) وأحسب لك السعر.', 'VAT included. Every subscription is yearly: pay once at the price of 10 months (save 2 months) or monthly for 12 months. Type your headcount (e.g. 40 employees) and I will work out the price.') }, page);
    return null;
  }
  // ---- outside: things Waad has nothing on. He says what he covers, and never offers something near as if it were the answer ----
  const OUT = /(طقس|درجه الحراره|مطر|مباراه|مباريات|الدوري|كوره|كره القدم|كبسه|(^| )طبخ|طبخه|شاورما|الذهب|بيتكوين|عملات رقميه|سعر الدولار|سعر اليورو|سعر صرف|سهم (ارامكو|سابك)|سعر سهم|سعر السهم|الاسهم|تداول|قصيده|نكته|اغنيه|فيلم|مسلسل|رييس (امريكا|الدوله|الجمهور)|عاصمه|(اوقات|وقت|مواقيت) (ال)?صلاه|صداع|علاج ال|دواء|رخصه قياده|رخصه القياده|قطع الاشاره|نتايج القدرات|القدرات|حساب المواطن|تجديد (ال)?جواز|اجدد جواز|حلمي|اطلق زوجتي|كابتشينو|cappuccino|ساهر|مخالفه (سرعه|مرور)|سيار.*المكينه|الشكمان|حلم |حلمت|تفسير حلم|منام|(ارباح|ربح|مبيعات|راتب|رواتب|سهم|موظفين).*(ارامكو|سابك|الراجحي|(^| )stc)|(مبيعات|ارباح|ربح).*(منافس|جنبنا|اللي جنبي)|قضيتي.*(متي|بكم|رقم|القاضي|اربح)|بيحكم|انحف|تنحيف|ر[ي]?جيم|(اصلح|تصليح) (مكيف|السياره|سيارتي)|مولف (كتاب|روايه)|القمر|قطوه|(^| )قطه|قطتي|كلبي|اجازه (ال)?(مدارس|دراسه|ترم)|اجازه نهايه الترم|سعر تذكره|تذكره (ال)?طيران (ل|الي|من)|تذكره طيران ارخص|افرمل|طليقتي|طلاق|حضانه العيال|حضانه عيالي|كاس العالم|world cup|جوال اشتريه|رحله طيران|تذكره طيران ل|للفرنسي|ترجم لي|منافسي|منافسين|قيود افضل|شركه (قيود|دفتره|جسر|مسار)|رواتب شركه|(اكسب|افوز|اربح) (ال)?(قضيه|دعوي)|weather|football|recipe for|capital of|president of|joke|poem|movie|bitcoin|gold price|stock price)/;
  // a question of the domain that only shares a word with those («مندوب المبيعات… عند منافس» in a contract)
  const isOut = n => OUT.test(n) && !/(اضيف|عمله|فاتوره|ربحيه|رخصه العمل|عقد|contract)/.test(n);
  const outCard = (E, rel) => ({ out: true, text: E.app ? E.W('هذا خارج ما أجيب عنه. أجيب عن نظام وعد وأسعاره وطريقة استخدامه، وعن نظام العمل السعودي والتأمينات والضريبة والزكاة، وعن بيانات منشأتك المسموحة لك. إن كان سؤالك عن واحد منها فاكتبه بكلمات أخرى، أو راسل فريق الدعم.', 'This is outside what I cover. I answer about Waad, its prices and how to use it, the Saudi Labor Law, GOSI, VAT and zakat, and the company data you may see. If your question is about one of them, put it in other words, or write to support.')
    : E.W('هذا خارج ما أجيب عنه. أجيب عن نظام وعد وأسعاره وطريقة استخدامه، وعن نظام العمل السعودي والتأمينات والضريبة والزكاة. إن كان سؤالك عن واحد منها فاكتبه بكلمات أخرى، أو تواصل معنا.', 'This is outside what I cover. I answer about Waad, its prices and how to use it, the Saudi Labor Law, GOSI, VAT and zakat. If your question is about one of them, put it in other words, or contact us.'), rel: rel || [] });
  // ---- typing mistakes: a word nobody uses in the texts, one letter away from one they do («الاجازهه»، «مكافئة»، «الاستقالع») ----
  const near1 = (a, b) => { if (Math.abs(a.length - b.length) > 1 || a === b) return false; let i = 0; while (i < a.length && a[i] === b[i]) i++; let x = a.length - 1, y = b.length - 1; while (x >= i && y >= i && a[x] === b[y]) x--, y--;
    return (x - i < 1 && y - i < 1) || (x - i === 1 && y - i === 1 && a[i] === b[y] && a[x] === b[i]); };
  function vocab(docs) { if (docs.v_) return docs.v_; const v = new Map(), fr = [];
    docs.forEach(d => (norm((d.t || '') + ' ' + (d.k || '') + ' ' + (d.x || '')).match(/[\u0621-\u064a]{3,}/g) || []).forEach(w => v.set(w, (v.get(w) || 0) + 1)));
    factDocs(docs).map(d => d.m).concat(((typeof AKR !== 'undefined' && AKR) || []).map(x => x[0])).forEach(m => m.forEach(p => (p.match(/[\u0621-\u064a]{4,}/g) || []).forEach(w => fr.push(w)))); return (docs.v_ = { v, fr: [...new Set(fr)], by: null }); }
  function fix(docs, q) { const V = vocab(docs); let hit = false;
    const out = norm(q).split(' ').map(w => { if (w.length < 5 || !/^[\u0621-\u064a]+$/.test(w) || V.v.has(w) || STOP.has(w) || GMAP.has(stem(w)) || V.fr.some(f => w.includes(f))) return w;
      const sq = w.replace(/(.)\1+/g, '$1'); if (sq !== w && (V.v.has(sq) || V.fr.some(f => sq.includes(f)))) { hit = true; return sq; }
      if (!V.by) { V.by = {}; V.v.forEach((c, k) => { if (c >= 4 && k.length >= 4) (V.by[k.length] = V.by[k.length] || []).push(k); }); }
      let best = null; for (const L of [w.length, w.length - 1, w.length + 1]) for (const k of V.by[L] || []) if (near1(w, k) && (!best || V.v.get(k) > V.v.get(best))) best = k;
      if (best) { hit = true; return best; } return w; }).join(' ');
    return hit ? out : q; }
  // ---- a follow-up question («طيب والاستقالة؟»، «ولو راتبي 12000»، «6 سنوات») completed from the one before ----
  const LEAD = /^(?:(?:طيب|طب|حلو|ممتاز|كويس|اوكي|اوك|زين|تمام|اها|ok|okay|and|what about|how about)\s+)+(?:و(?=ال|لو|اذا))?|^و(?!(?:ش|شو|ين|ينه|عد|صل|صلت|دي|دك|ظيفه|ظايف|رديه|رديات|رديتي|صف|صفه|صفات|فاه|ضع|حده|قت|زير|زاره|ثايق|ثيقه|كيل|كاله|كالات|اتس|اتساب|اجب|اجهه|احد|احده|الد|الدي|الدتي|سط|سيله|لاده|ليد)(?: |$))(?=[\u0621-\u064a]{2,})/;
  function follow(docs, q, C, E) {
    const n = norm(q), s = slots(q); if (!C || !C.q) return { q };
    const any = ['wage', 'basic', 'housing', 'years', 'months', 'days', 'hours'].some(k => s[k] != null) || s.guess != null, few = n.split(' ').length;
    const merge = more => { const o = Object.assign({}, C.slots); ['wage', 'basic', 'housing', 'transport', 'years', 'months', 'days', 'hours', 'date'].forEach(k => { if (s[k] != null) o[k] = s[k]; }); if (s.wage != null || s.guess != null) { delete o.basic; delete o.housing; delete o.guess; o.wage = s.wage || s.guess; if (s.basic != null) o.basic = s.basic; } if (s.years != null && s.months == null) delete o.months; return { q, calc: C.calc, slots: Object.assign(o, more, { rest: [] }), n: C.n + ' ' + n }; };
    const own = sumKind(n, s);   // a question that is a sum by itself starts afresh
    if (C.ask && C.calc && few <= 7 && !own) { if (any) return merge(); const v = s.rest[0]; if (v != null && few <= 3) return merge({ [C.ask]: v }); if (/^سنتان$/.test(n)) return merge({ years: 2 }); }
    if (C.price && few <= 5 && /(تشمل|تغطي|فيها|كم موظف|سنوي|شهري|شامل|yearly|monthly|include)/.test(n)) return { q: C.fam + ' ' + n };
    const lead = LEAD.test(n); let m = n.replace(LEAD, '').trim() || n; const alt = [C.fam && C.fam + ' ' + m, C.how && C.how + ' ' + m, C.metric && C.metric + ' ' + m, C.q.length < 90 && C.q + ' ' + m].filter(Boolean);   // tried when nothing answers the question by itself
    const back = few <= 5 && /(^| )(بدالها|بدالهم|بدلها|بدله|عنها|منها|فيها|لها|عليها|لهم كلهم|تمددها|امددها|احوله|احولها|اطبعها|اطبعه|الغيها|الغيه|اعدلها|اعدله|اسجله|اخذها)( |$)/.test(m), bare = n.split(' ').every(w => /^(كم|وكم|يوم|شهر|سنه|مده|اقصي|اكثر|اقل|براتب|بدون|راتب|متي|كيف|ليش|وين|موظف|بكم|سعر|طريقه|اطبع|how|many|days|long|when)$/.test(w));
    if (C.calc && few <= 6 && (lead || few <= 3) && (any || ((Q_RES.test(n) || Q_FIRE.test(n)) && C.calc === 'eos' && !C.ask)) && (lead ? !own || own === C.calc : !own)) return merge();
    // «نعطيه ايام راحة بدالها؟», «ادفع لهم كلهم»: a word that points back needs the question before it
    if (back && (lead || !own)) { const x = alt.find(a => fact(docs, a) || (typeof AKR !== 'undefined' && AKR.some(r => fits(r[0], norm(a))))); if (x) return { q: x, alt }; }
    if (!lead) return { q, alt: few <= 8 && (back || bare) ? alt : [] };   // a new question that nothing answers is never answered with the one before it
    if (few > 9) return { q: m, alt };
    if (C.calc && !C.ask && few <= 5 && !fact(docs, m) && !price(m, E, false)) return merge();
    if (price(m, E, !!C.price) && (C.price || !fact(docs, m)) || sumKind(norm(m), s)) return { q: m, alt };
    if (fact(docs, m) && !C.how) return { q: m, alt };
    if (C.price) return { q: C.fam + ' ' + m, alt };
    if (C.how) return { q: C.how + ' ' + m, alt };
    if (C.metric) return { q: C.metric + ' ' + m, alt };
    if (C.fam && fact(docs, C.fam + ' ' + m)) return { q: C.fam + ' ' + m, alt };
    return { q: m, alt };
  }
  // ---- the second reader: which topic a question sounds like, learned from about 9,000 phrasings (site/kb/rasheed_train.tsv and the
  // tested bank) by site/assistant_model.js, which ships only its weights (AKM). It knows words, pairs of words, pieces of words and the
  // consonants of a word, so a slip, a dialect ending or Arabic in Latin letters («kam rateb») still counts. Nothing is sent anywhere. ----
  const AZ = [['sh', 'ش'], ['ch', 'ش'], ['kh', 'خ'], ['gh', 'غ'], ['th', 'ث'], ['dh', 'ذ'], ['3', 'ع'], ['7', 'ح'], ['5', 'خ'], ['6', 'ط'], ['8', 'ق'], ['9', 'ص'], ['2', ''], ['b', 'ب'], ['t', 'ت'], ['j', 'ج'], ['g', 'ق'], ['d', 'د'], ['r', 'ر'], ['z', 'ز'], ['s', 'س'], ['f', 'ف'], ['q', 'ق'], ['k', 'ك'], ['l', 'ل'], ['m', 'م'], ['n', 'ن'], ['p', 'ب'], ['v', 'ف'], ['x', 'كس']];
  const latin = w => { let s = w.replace(/^(el|al|il|l)-?(?=.{2})/, '').replace(/(.)\1/g, '$1'), o = ''; while (s) { const r = AZ.find(([a]) => s.startsWith(a)); if (r) { o += r[1]; s = s.slice(r[0].length); } else s = s.slice(1); } return o; };
  const bones = w => w.replace(/^(و|ف|ب|ل|ك)?(ال|لل)/, '').replace(/[اويهء]/g, '');
  function feats(q) {
    const t = say(q), f = new Map(), w = norm(t).split(' ').filter(Boolean), k = tokens(t), a = (x, v) => { if (!(f.get(x) >= v)) f.set(x, v); };
    k.forEach(x => a('w' + x, 1)); for (let i = 0; i + 1 < k.length; i++) a('b' + k[i] + '_' + k[i + 1], 0.6);
    w.forEach(x => { if (x.length < 3) return; const p = '_' + x + '_'; for (let i = 0; i < p.length - 2; i++) a(p.slice(i, i + 3), 0.25); for (let i = 0; i < p.length - 3; i++) a(p.slice(i, i + 4), 0.3);
      const s = /^[a-z0-9]+$/.test(x) ? latin(x) : bones(x); if (s.length > 1) a('s' + s, 0.6); });
    expand(k).forEach((v, x) => { if (v < 1) a('w' + x, 0.25); }); return f;
  }
  // ---- Arabic typed in Latin letters («kam ejazat alzawaj»): each word by its consonants → the commonest word of the texts with the same ones ----
  const ARZ = {}; 'yom:يوم youm:يوم ayam:ايام kam:كم km:كم kaif:كيف kif:كيف kef:كيف keef:كيف wen:وين wain:وين ween:وين fen:وين abi:ابي abgha:ابي abga:ابي abghi:ابي abe:ابي ana:انا la:لا law:لو lw:لو eza:اذا itha:اذا idha:اذا hal:هل ya3ni:يعني yani:يعني mta:متي meta:متي mata:متي ay:اي wesh:وش wsh:وش esh:وش eish:وش fe:في fi:في min:من men:من 3la:علي ala:علي 3ala:علي ma:ما mafi:مافي aw:او wala:ولا bas:بس li:لي'.split(' ').forEach(x => { const [a, b] = x.split(':'); ARZ[a] = b; });
  const soft = b => b.replace(/ص/g, 'س').replace(/ط/g, 'ت').replace(/ض/g, 'د').replace(/ظ|ذ/g, 'ز').replace(/ث/g, 'ت');
  function arz(docs, q) { if (/[^\x00-\x7f]/.test(q)) return q; const V = vocab(docs), w = norm(q).split(' ');
    if (!V.sk) { V.sk = new Map(); V.v.forEach((c, k) => { if (c < 3) return; const b = soft(bones(k)); if (b.length < 2) return; const o = V.sk.get(b) || V.sk.set(b, []).get(b); o.push([k, c]); }); V.en = new Set(); docs.forEach(d => (norm((d.t || '') + ' ' + (d.x || '')).match(/(?:^| )[a-z]{2,}(?= |$)/g) || []).forEach(x => V.en.add(x.trim()))); }
    // of the words with these consonants the one whose vowels fit («ejaza» = اجازه, not يجوز), then the commonest
    const pick = (b, x) => { const l = V.sk.get(b); if (!l) return null; const f = k => (/^[aei]/.test(x) === /^(ال)?[اع]/.test(k) ? 2 : 0) + (/(a|ah|eh|at)$/.test(x) === /[ها]$/.test(k) ? 1.5 : 0) + (/(i|y)$/.test(x) === /ي$/.test(k) ? 1 : 0) + (/^(al|el)/.test(x) && /^ال/.test(k) ? 1 : 0) + (/w/.test(x) === /و/.test(k) ? 1 : 0) + (/a[^aeiou]?$|aa|a[a-z]$/.test(x) && /ا.?$/.test(k) ? 1 : 0) - (/(ها|هم|ته|تها)$/.test(k) ? 1.5 : 0) - Math.abs(k.replace(/^ال/, '').length - x.replace(/^(al|el)/, '').replace(/[aeiou]+/g, 'a').length) * 0.2; return l.map(([k, c]) => [k, f(k) + Math.log(c) * 0.35]).sort((p, q) => q[1] - p[1])[0]; };
    const own = w.filter(x => /[a-z]/.test(x) && !/^(al|el|il|lel|bel|fel|the|w)$/.test(x)); if (!own.length || own.filter(x => V.en.has(x) && !ARZ[x]).length > own.length / 2) return q;
    let hit = 0; const out = w.map(x => { if (ARZ[x]) { hit++; return ARZ[x]; } if (/^\d+$/.test(x)) return x; const l = soft(latin(x)), h = soft(latin(x.replace(/h/g, '7'))); const r = pick(l, x) || pick(h, x) || pick(l.replace(/ت$/, ''), x) || pick(h.replace(/ت$/, ''), x); if (r) { hit++; return r[0]; } return x; });
    return hit >= own.length * 0.6 ? out.filter(x => !/^(al|el|il|lel|bel|fel|w)$/.test(x)).join(' ') : q; }
  const B64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';
  const slot = x => { let h = 2166136261; for (let i = 0; i < x.length; i++) { h ^= x.charCodeAt(i); h = Math.imul(h, 16777619); } return (h ^ (h >>> 15)) & 262143; };   // 18 bits = three letters
  // AKM: { c: [[topic, weights]] }, weights = four letters each: the slot (3) and its weight (1)
  function model(M) { if (M.x_) return M.x_; const at = new Map(), val = {}; [...B64].forEach((c, i) => { val[c] = i; });
    M.c.forEach(([, w], j) => { for (let i = 0; i < w.length; i += 4) { const k = (val[w[i]] << 12) | (val[w[i + 1]] << 6) | val[w[i + 2]]; let a = at.get(k); if (!a) at.set(k, a = []); a.push(j, val[w[i + 3]] / 63); } });
    return (M.x_ = { at, n: M.c.length }); }
  // the topics a question sounds like, best first: [{ id, s }]
  function topics(M, q, keep) { const X = model(M), sc = new Float64Array(X.n); let len = 0;
    feats(q).forEach((v, x) => { const a = X.at.get(slot(x)), idf = Math.log((X.n + 1) / ((a ? a.length / 2 : 0) + 0.5)); len += (v * idf) ** 2 * (a ? 1 : 0.3); if (a) for (let i = 0; i < a.length; i += 2) sc[a[i]] += v * a[i + 1]; });
    const o = []; for (let j = 0; j < X.n; j++) if (sc[j] > 0 && (!keep || keep(M.c[j][0]))) o.push({ id: M.c[j][0], s: sc[j] / (Math.sqrt(len) || 1) });
    return o.sort((a, b) => b.s - a.s).slice(0, 8); }
  // ---- the two readers together ----
  const isOutId = id => /^out/.test(id);
  const same = (M, a, b) => a === b || (isOutId(a) && isOutId(b)) || M.g.some(x => x.includes(a.replace(/^(fact|route):/, '')) && x.includes(b.replace(/^(fact|route):/, '')));
  /* what to do with the topic the patterns found (r, or '' for none) and the topics the second reader heard (h):
     { id } answer it · { ask: [ids] } «which one do you mean?» · null = nothing known. A pattern's answer stands when the second reader has
     it among its own first ones or hears nothing clear; when it clearly hears another topic, the person chooses. */
  function decide(M, r, h) {
    const s1 = h.length ? h[0].s : 0, other = h.find(x => !same(M, x.id, h[0].id)), s2 = other ? other.s : 0, clear = s1 - s2 >= DEC.gap * s1;
    const uniq = l => { const o = []; l.forEach(x => { if (!isOutId(x) && !o.some(y => same(M, x, y))) o.push(x); }); return o.slice(0, 4); };
    // a figure of the company or a service: any topic of that kind among the first ones agrees with it
    if (r) { const k = r === 'data:' ? h.findIndex(x => /^(data|svc|price|calc):/.test(x.id)) : h.findIndex(x => same(M, x.id, r)), sr = k < 0 ? 0 : h[k].s; if (k === 0 || sr >= DEC.near * s1 || s1 < DEC.doubt) return { id: r };
      if (isOutId(h[0].id)) return r !== 'data:' && s1 >= 0.15 && clear ? null : { id: r };
      return { ask: uniq((r === 'data:' ? [] : [r]).concat(h.slice(0, 3).map(x => x.id))) }; }
    if (!s1 || h.slice(0, 3).some(x => isOutId(x.id) && x.s >= s1 * 0.7)) return null;   // it sounds like what others asked outside the domain
    if (s1 >= DEC.sure && clear) return { id: h[0].id };
    return s1 >= DEC.low ? { ask: uniq(h.filter(x => x.s >= s1 * 0.6).slice(0, 5).map(x => x.id)) } : null;
  }
  const DEC = { near: 0.85, doubt: 0.05, sure: 0.11, gap: 0.15, low: 0.06 };   // set on phrasings it had not learned: about 1 question in 12 gets the buttons
  // the verb of a «how do I» question, kept for the next one («كيف اضيف عميل» → «طيب والمورد»)
  const howOf = n => { const m = n.match(/^(.*?(?:كيف|وين|ابي|ابغي|how (?:do i|to|can i))\s+\S+)/); return m ? m[1] : ''; };
  // the answer from the sums, the prices, the law's articles and the texts; null when it needs the screens or the search. C keeps the
  // thread of the talk for the next question
  function brain(docs, q, E, C, f) {
    const n = norm(q), s = f && f.calc ? f.slots : slots(q), kind = f && f.calc ? f.calc : sumKind(n, s), keep = o => { Object.assign(C, { q, n, calc: null, slots: {}, ask: null, fam: '', how: '', price: 0, metric: '' }, o); };
    if (isOut(n)) { keep({}); return outCard(E); }
    const spec = !(f && f.calc) && kind ? fact(docs, q) : null;   // a rule asked beside its years («على الأساسي بس ولا الكل») before the sum's own question
    if (kind) { const c = sum(kind, s, f && f.calc ? f.n : n, E); if (c && !(c.ask && spec && !/^(eos|eos-resign|eos-fired|eos-death|ot|gosi|gosi-new|unfair|lv-annual|probation|probation-days|notice)$/.test(spec.i))) { keep({ calc: kind, slots: s, ask: c.ask || null, n: f && f.calc ? f.n : n, fam: { eos: 'مكافاه نهايه الخدمه', unfair: 'مكافاه نهايه الخدمه', gosi: 'التامينات', net: 'التامينات', ot: 'اجر العمل الاضافي', sick: 'اجازه', annual: 'اجازه', lvpay: 'اجازه', vat: 'ضريبه القيمه المضافه', nit: 'نطاقات', prob: 'عقد العمل' }[kind] || 'الاجر' }); if (c.law) c.lawx = law(docs, c.law); delete c.law; return c; } }
    const two = n.match(/(?:^| )(\d{2,3})(?= ).*(?: |و)(\d{2,3})(?= |$)/), ff = fact(docs, q);
    if (!(two && ff)) { const lf = lawFind(docs, q); if (lf && !(ff && /(كم|هل|متي|وش الفرق)/.test(n) && ff.n === lf.n)) { keep({ fam: '' }); return lawCard(lf, E.W); } }
    const p = !(ff && /^(sub-|plan-|old-|trial)/.test(ff.i) && !s.people) && price(q, E, !E.app); if (p) { const pl = PLANS.find(x => x.k.test(n)); keep({ price: 1, fam: 'سعر باقه ' + (pl ? norm(pl.n[0]) : '') }); return p; }
    if (ff) { const c = factCard(docs, ff, E), k = { 'eos-resign': 'eos', eos: 'eos', 'eos-fired': 'eos', gosi: 'gosi', ot: 'ot' }[ff.i];
      keep({ fam: norm(ff.f || '') });
      if (k && /(كم|احسب|how much)/.test(n) && /(لي|لنا|علي|مني|خدمتي|مكافاتي|خدمتي|حقتي|حقي|راتبي|يطلع|يطلعلي|اخذ|يعطوني|يخصم|ينخصم|my|i get|me)( |$)|يطلعلي/.test(n) && !/(نسبه|كيف|(^| )متي)/.test(n)) { const a = sum(k, Object.assign({}, s, { guess: null, wage: null, basic: null }), n, E); if (a && a.ask) { c.ask = a.ask; c.opts = a.opts; c.text += ' ' + E.W('أحسبها لك: ', 'I can work it out: ') + a.text; Object.assign(C, { calc: k, slots: s, ask: a.ask, n }); } }
      return c; }
    return null;
  }
  return { norm, tokens, stem, index, search, has, expand, docText, lawFind, lawCard, lawCited, slots, SUM, PLANS, price, fact, fits, factCard, sum, sumKind, fix, follow, howOf, brain, outCard, isOut, say, arz, cnt, same, decide, DEC, topics, feats, slot, B64, SURE: nq => (nq >= 5 ? 0.72 : nq >= 3 ? 0.8 : 0.9) };
})();
