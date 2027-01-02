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
  const SAY = {}; ('كيف:شلون,اشلون,ازاي,ازي,كيفاش,كيفية,شلونها|وين:فين,وينه,منين,فينه|كم:كام,قديش,اديش,قداش,جم|بكم:بكام,بقديش|ابي:عايز,عاوز,عايزه,عاوزه,بدي,اشتي,ابغا,ابغى,أبغى,ابغي,بغيت|لي:ليا,الي|اليوم:النهارده,النهاردة|الان:دلوقتي,دلوقت,هلق,الحين,هلحين,ذحين|زوجي:جوزي,رجلي_|وش:شو,ايش,إيش,ايه,إيه,شنو,وشو,اش|راتب:معاش,مرتب|راتبي:معاشي,مرتبي|راتبه:معاشه,مرتبه|مجانيه:ببلاش|هل:هو_|بدون:بلا,بلاش,من_غير|لانه:عشان_|رمضان:رمظان|اضافي:اظافي,اضافى|موظف:موضف|الموظف:الموضف|موظفين:موضفين|الموظفين:الموضفين|مرضيه:مرظيه|انجليزي:انقليزي|مرضيه:سكليف,السكليف,سكليڤ|استقالتي:استقالتى,استئالتي').split('|').forEach(g => { const [to, fr] = g.split(':'); fr.split(',').forEach(w => { if (!w.includes('_')) SAY[norm(w)] = to; }); });
  const say = q => String(q == null ? '' : q).replace(/[\u0621-\u0652]+/g, w => SAY[norm(w)] || w).replace(/صاحب (ال)?(شغل|دوام)/g, 'صاحب $1عمل');
  // ---- the figures of a question: wage, basic, housing, years, months, days, hours, people, dates. First every number is read, however
  // it is written («٥ الاف ونص», «خمسه الاف وثمانميه», «8k», «سنتين ونص», «سنه الا شهر»), then each gets its meaning from its unit or
  // from the words beside it; an age, an employee number or a year («مسجل من 2015») is never an amount. ----
  const ONES = { واحد: 1, واحده: 1, وحده: 1, اثنين: 2, اتنين: 2, ثنتين: 2, ثلاث: 3, ثلاثه: 3, تلات: 3, تلاته: 3, ثلث: 3, اربع: 4, اربعه: 4, خمس: 5, خمسه: 5, ست: 6, سته: 6, ستت: 6, سبع: 7, سبعه: 7, ثمان: 8, ثماني: 8, ثمانيه: 8, تمن: 8, تمنيه: 8, تمان: 8, ثمن: 8, تسع: 9, تسعه: 9, عشر: 10, عشره: 10,
    احدعش: 11, حدعش: 11, احدعشر: 11, اثنعش: 12, اطنعش: 12, اثناعشر: 12, ثلطعش: 13, تلتطعش: 13, اربعطعش: 14, خمسطعش: 15, خمستعش: 15, ستطعش: 16, سبعطعش: 17, ثمنطعش: 18, تمنطعش: 18, تسعطعش: 19, عشرين: 20, عشرون: 20, ثلاثين: 30, تلاتين: 30, ثلاثون: 30, اربعين: 40, اربعون: 40, خمسين: 50, خمسون: 50, ستين: 60, ستون: 60, سبعين: 70, ثمانين: 80, تمانين: 80, تسعين: 90,
    ميه: 100, مايه: 100, ميت: 100, ميتين: 200, مايتين: 200, two: 2, three: 3, four: 4, five: 5, six: 6, seven: 7, eight: 8, nine: 9, ten: 10, eleven: 11, twelve: 12, fifteen: 15, twenty: 20, thirty: 30, forty: 40, fifty: 50, sixty: 60, ninety: 90, one: 1 };
  Object.entries({ ثلاث: 3, تلات: 3, ثلث: 3, تلت: 3, اربع: 4, خمس: 5, ست: 6, سبع: 7, ثمان: 8, ثمن: 8, تمن: 8, تمان: 8, تسع: 9 }).forEach(([k, v]) => ['ميه', 'مايه', 'ميت'].forEach(h => { ONES[k + h] = v * 100; }));
  Object.entries({ ثلاث: 13, ثلث: 13, تلات: 13, تلت: 13, اربع: 14, خمس: 15, ست: 16, سبع: 17, ثمان: 18, ثمن: 18, تمن: 18, تمان: 18, تسع: 19 })
    .forEach(([k, v]) => ['طعش', 'تعش', 'طعشر', 'تعشر', 'اطعش', 'تاعش'].forEach(h => { ONES[k + h] = v; }));
  Object.entries({ ثلاث: 3, تلات: 3, اربع: 4, خمس: 5, ست: 6, سبع: 7, ثمان: 8, ثمن: 8, تمن: 8, تمان: 8, تسع: 9, عشر: 10 })
    .forEach(([k, v]) => ['تلاف', 'تالاف', 'تلالاف', 'طلاف', 'لاف'].forEach(h => { ONES[k + h] = v * 1000; }));   // «خمستلاف»
  const TH = /^(الف|الاف|تالاف|تلاف|تلالاف|آلاف|الفا|k|thousand|grand)$/, HALF = /^(نص|نصف|نصيه|half)$/, JOIN = /^(و|and)$/;
  const U_Y = /^(سنه|سنين|سنوات|سنوت|سنتي|سني|عام|اعوام|عاما|year|years|yr|yrs)$/, U_M = /^(شهر|شهور|اشهر|شهرا|month|months)$/, U_D = /^(يوم|ايام|يوما|ليله|day|days)$/, U_H = /^(ساعه|ساعات|سويعات|hour|hours|hr|hrs)$/;
  const W_WAGE = /^(راتب|رتب|معاش|مرتب|اجر|اجره|ماهي|يقبض|اقبض|بقبض|تقبض|استلم|يستلم|تستلم|ياخذ|اخذ|بياخذ|باخد|بياخد|اتقاضي|يتقاضي|تتقاضي|يعطوني|ينزل|دخلي|salary|wage|pay|paid|earn|earns|make|makes|earning|gross)/, W_BASIC = /^(اساس|basic)/, W_HOUSE = /^(سكن|السكن|housing)/, W_TRANS = /^(نقل|مواصلات|انتقال|بدلات|بدل$|طبيعه|transport|allowance|other$)/, W_TOTAL = /^(اجمال|كلي|كله|كلها|كامل|مجموع|شامل|gross|total)/, W_NOT = /^(عمر|رقم|الوظيفي|وظيفي|هوي|اقام|تحويل|جوال|قسم|فرع|age|aged|old|id|number|no|employee|phone|since|مسجل|مسجله|زملا|عددنا|كنا)/;
  const core = w => w.replace(/^و(?=.{3})/, '').replace(/^(بال|بـ|لل|ال|ب(?=راتب|معاش|مرتب|اجر|اساس|سكن))/, '');
  const dayNo = (y, m, d) => (m >= 1 && m <= 12 && d >= 1 && d <= 31 ? Date.UTC(y, m - 1, d) : NaN);
  const MN = [/^(يناير|كانون الثاني|jan)/, /^(فبراير|شباط|feb)/, /^(مارس|اذار|mar)/, /^(ابريل|نيسان|apr)/, /^(مايو|ايار|may)/, /^(يونيو|يونيه|حزيران|jun)/, /^(يوليو|يوليه|تموز|jul)/, /^(اغسطس|اب$|aug)/, /^(سبتمبر|ايلول|sep)/, /^(اكتوبر|تشرين الاول|oct)/, /^(نوفمبر|تشرين الثاني|nov)/, /^(ديسمبر|كانون الاول|dec)/];
  const iso = t => new Date(t).toISOString().slice(0, 10);
  function slots(q) {
    let s = ' ' + String(q == null ? '' : q).toLowerCase().replace(DIAC, '').replace(/[٠-٩]/g, d => '٠١٢٣٤٥٦٧٨٩'.indexOf(d)).replace(/[۰-۹]/g, d => '۰۱۲۳۴۵۶۷۸۹'.indexOf(d)).replace(/[إأآ]/g, 'ا') + ' ';
    const o = { rest: [] }, dates = [];
    s = s.replace(/(\d{4})\s?[-\/.]\s?(\d{1,2})\s?[-\/.]\s?(\d{1,2})(?!\d)|(\d{1,2})\s?[-\/.]\s?(\d{1,2})\s?[-\/.]\s?(\d{4})/g, (m, a, b, c, d, e, f) => { const t = a ? dayNo(+a, +b, +c) : dayNo(+f, +e, +d); if (isNaN(t)) return m; dates.push(t); return ' § '; });
    s = s.replace(/(\d{1,2})\s+([\u0621-\u064a]+(?: (?:الاول|الثاني))?|[a-z]{3,9})\.?,?\s+(?:سنه |عام )?(\d{4})(?!\d)/g, (m, d, w, y) => { const k = MN.findIndex(r => r.test(w)); if (k < 0) return m; dates.push(dayNo(+y, k + 1, +d)); return ' § '; });
    s = s.replace(/(\d)[,٬](?=\d{3}(?!\d))/g, '$1').replace(/٫/g, '.').replace(/(\d)\.(\d)/g, '$1٭$2').replace(/%|٪/g, ' pct ').replace(/§/g, ' dateword ');
    s = norm(s.replace(/٭/g, 'زززز')).replace(/زززز/g, '.').replace(/(\d)([a-z\u0621-\u064a])/g, '$1 $2').replace(/([a-z\u0621-\u064a])(\d)/g, '$1 $2');
    // duals and joined «و»: «وشهرين» → «و 2 شهر»
    const DU = { سنتين: ['2', 'سنه'], سنتان: ['2', 'سنه'], عامين: ['2', 'سنه'], شهرين: ['2', 'شهر'], يومين: ['2', 'يوم'], ساعتين: ['2', 'ساعه'], الفين: ['2', 'الف'], الفان: ['2', 'الف'] }, raw = s.split(' ').filter(Boolean), t = [];
    raw.forEach((w0, i) => { let w = w0, and = false; const bare = w.replace(/^و/, ''); if (w[0] === 'و' && w.length > 1 && (/^\d/.test(bare) || ONES[bare] != null || DU[bare] || TH.test(bare) || HALF.test(bare) || U_Y.test(bare) || U_M.test(bare) || U_D.test(bare) || bare === 'ربع' || bare === 'الا') && !(w in ONES)) { and = true; w = bare; }
      if (and) t.push('و'); const l = w.replace(/^ل(?=.)/, ''); const p = w.replace(/^ب(?=.{2})/, ''); if (DU[w]) t.push(...DU[w]); else if (DU[l]) t.push(...DU[l]); else if (p !== w && DU[p]) t.push(...DU[p]); else if (p !== w && (TH.test(p) || ONES[p] >= 3)) t.push(p); else t.push(w); });
    // read the numbers: [{ v, a, z }] (tokens a..z)
    const num = w => (/^\d+(\.\d+)?$/.test(w || '') ? +w : ONES[w] != null ? ONES[w] : /^ال/.test(w || '') && ONES[w.slice(2)] > 1 && ONES[w.slice(2)] < 100 ? ONES[w.slice(2)] : null), N = [];
    for (let i = 0; i < t.length; i++) {
      let v = num(t[i]), z = i; if (v == null && /^(مليون|million)$/.test(t[i])) { v = 1e6; if (JOIN.test(t[i + 1] || '') && HALF.test(t[i + 2] || '')) { v += 5e5; z = i + 2; } N.push({ v, a: i, z }); i = z; continue; }
      if (v == null && !TH.test(t[i])) continue;
      const digits = /^\d/.test(t[i]);
      if (v == null) { if (t[i] === 'k') continue; v = 1000; }
      else if (!digits && v < 10 && /^(عشر|عشره)$/.test(t[z + 1] || '')) { v += 10; z++; if (TH.test(t[z + 1] || '')) { v *= 1000; z++; } }
      else {
        // «خمسه وعشرين», «ثلاث ميه», «ميه وخمسين»
        if (!digits) { if (/^(ميه|مايه|ميت)$/.test(t[z + 1] || '') && v < 10) { v *= 100; z++; } while (JOIN.test(t[z + 1] || '') && ONES[t[z + 2]] != null && !/^\d/.test(t[z + 2]) && ((v < 10 && ONES[t[z + 2]] >= 20 && ONES[t[z + 2]] < 100) || (v >= 100 && v < 1000 && v % 100 === 0 && ONES[t[z + 2]] < 100 && !U_Y.test(t[z + 3] || '') && !U_M.test(t[z + 3] || '')))) {
          v += ONES[t[z + 2]]; z += 2; if (v >= 100 && v % 100 < 10 && /^(عشر|عشره)$/.test(t[z + 1] || '')) { v += 10; z++; } } }
        let half = 0; if (JOIN.test(t[z + 1] || '') && HALF.test(t[z + 2] || '') && TH.test(t[z + 3] || '')) { half = 0.5; z += 2; }   // «سبعه ونص الف»
        if (TH.test(t[z + 1] || '') && v < 1000) { v = (v + half) * 1000; z++; } else if (half) { v += half; }
      }
      if (/^(مليون|ملايين|million)$/.test(t[z + 1] || '')) { v *= 1e6; z++; if (JOIN.test(t[z + 1] || '') && HALF.test(t[z + 2] || '')) { v += 5e5; z += 2; } }
      if (v >= 1000 && v < 1e6 && (TH.test(t[z]) || (!digits && v % 1000 === 0))) {   // after «الف»: a half of it, hundreds, or the rest in digits
        if (JOIN.test(t[z + 1] || '') && HALF.test(t[z + 2] || '')) { v += 500; z += 2; }
        else if (JOIN.test(t[z + 1] || '') && t[z + 2] === 'ربع') { v += 250; z += 2; }
        else if (JOIN.test(t[z + 1] || '')) { let u = num(t[z + 2]), y = z + 2; if (u != null) { if (/^(ميه|مايه|ميت)$/.test(t[y + 1] || '') && u < 10) { u *= 100; y++; } while (JOIN.test(t[y + 1] || '') && ONES[t[y + 2]] != null && u >= 100 && ONES[t[y + 2]] < 100 && !U_Y.test(t[y + 3] || '') && !U_M.test(t[y + 3] || '')) { u += ONES[t[y + 2]]; y += 2; }
          const nx = t[y + 1] || ''; if (u < 1000 && u >= 50 && !U_Y.test(nx) && !U_M.test(nx) && !U_D.test(nx) && !U_H.test(nx) && !TH.test(nx) && (/^و/.test(nx) || (!W_HOUSE.test(core(nx)) && !W_TRANS.test(core(nx))))) { v += u; z = y; } } } }
      N.push({ v, a: i, z }); i = z; }
    const put = (k, v) => { if (o[k] == null) o[k] = v; }, time = {}, spans = N.map(x => [x.a, x.z]), inN = i => spans.some(([a, z]) => i >= a && i <= z);
    // what stands before a number, up to three words back and never past another number
    const back = x => { const l = []; for (let i = x.a - 1; i >= 0 && l.length < 4 && !inN(i); i--) { if (!JOIN.test(t[i])) l.push(core(t[i])); } return l; }, fwd = x => { const l = []; for (let i = x.z + 1; i < t.length && l.length < 3 && !inN(i); i++) { if (!JOIN.test(t[i])) l.push(core(t[i])); } return l; };
    const claimed = new Set();
    N.forEach(x => { let e = x.z; while (e - x.z < 3 && /^(extra|overtime|additional|more|full|unused|leave|sick|working|consecutive)$/.test(t[e + 1] || '')) e++; if (e > x.z && (U_D.test(t[e + 1] || '') || U_H.test(t[e + 1] || '') || U_Y.test(t[e + 1] || '') || U_M.test(t[e + 1] || ''))) { x.over = 1; } else e = x.z;
      const u = t[e + 1] || '', b = back(x), f = fwd(x); x.b = b; x.f = f;
      const half = y => (JOIN.test(t[y + 1] || '') && HALF.test(t[y + 2] || '') && !TH.test(t[y + 3] || '') ? 0.5 : JOIN.test(t[y + 1] || '') && t[y + 2] === 'ربع' ? 0.25 : 0);
      let k = U_Y.test(u) ? 'years' : U_M.test(u) ? 'months' : U_D.test(u) ? 'days' : U_H.test(u) ? 'hours' : '';
      if (!k && half(x.z) && x.v < 60) { const h = t[x.z + 3] || ''; if (U_Y.test(h)) { x.v += half(x.z); x.kind = 'time'; if (!/^(عمر|age)/.test(b[0] || '')) put('years', x.v); return; } }   // «ثلاثه ونص سنه»
      if (!k) return; x.kind = 'time'; if (b.slice(0, 2).some(w => /^(عمر|age|aged)/.test(w)) && !/(اهلاك|depreciat)/.test(s) || (/^(old|عمر)/.test(f[1] || f[0] || '') && !N.some(y => y.a > x.z && y.a - x.z <= 4)) || /^(من عمر)/.test(f.join(' '))) return;
      let v = x.v + half(x.z + 1); if (k === 'years' && t[x.z + 2] === 'and' && t[x.z + 3] === 'a' && t[x.z + 4] === 'half') v = x.v + 0.5;
      // what is left of a contract, and the days already taken, are not the length asked about
      const LEFT = /^(باقي|باقيه|متبقي|تبقي|بقي|باقيلي|remaining|left)/;
      if (LEFT.test(b[0] || '') || LEFT.test(b[1] || '') || LEFT.test(b[2] || '') || LEFT.test(b[3] || '') || LEFT.test(f[1] || '') || (/^بعد$/.test(b[0] || '') && /^(ينتهي|يخلص)/.test(b[1] || ''))) { if (k === 'months') { o.left = v; return; } if (k === 'years') { o.left = v * 12; return; } }
      if (k === 'years' && /^(عقد|عقدي|contract)/.test(b[0] || '') && /(باقي|متبقي|left|remaining)/.test(s)) return;
      const DONE = /^(سبق|استهلك|مستهلك|قبل|قبلها|سابق)/;
      if (k === 'days' && /(مرض|sick)/.test(s) && N.filter(y => U_D.test(t[y.z + 1] || '')).length > 1 && (DONE.test(b[0] || '') || /^(استهلك|مستهلك|سابق|قبل$)/.test(f[1] || '') || /^(استهلك|مستهلك|سابق|قبل$)/.test(f[2] || '') || b.some(w => /^(استهلك|قبلها|سبق)/.test(w)) || (b[0] === 'كذا' && b[1] === 'قبل'))) { o.prev = (o.prev || 0) + v; return; }
      if (k === 'years' && t[x.z + 2] === 'الا') { const n2 = N.find(y => y.a === x.z + 3), m = n2 && U_M.test(t[n2.z + 1] || '') ? n2.v : U_M.test(t[x.z + 3] || '') ? 1 : t[x.z + 3] === 'ربع' ? 3 : 0; if (m) { v -= m / 12; if (n2) n2.kind = 'gone'; } }
      if (k === 'years' && (x.v > 60 || x.v === 0)) return;
      if (k === 'months' && /^(قبل|من|منذ)$/.test(b[0] || '') && /(تزوج|اتجوز|تجوز|زواج|ولد|وضع|استقل|استقال|married)/.test(s)) { o.ago = v; return; }
      if (k === 'hours') { if (/^(دوام|يومي)/.test(b[0] || '') && !b.some(w => /^(زدت|على|فوق)/.test(w))) return put('daily', v); if (x.over || b.some(w => /^(زدت|زياده|ازيد|فوق|اضاف)/.test(w))) { o.hours = v; claimed.add('hours'); return; } if (/^(دوام|يومي|daily)/.test(b[0] || '') || /^(دوام)/.test(b[1] || '') || /^(يوم|يوميا|اليوم|باليوم|day|daily)$/.test(t[x.z + 2] || '') || (/^(في|a|per)$/.test(t[x.z + 2] || '') && /^(اليوم|يوم|day)$/.test(t[x.z + 3] || ''))) return put('daily', v); if (/^(زياده|زايده|اضافي|اضافيه|اوفرتايم|اوفر|overtime|extra)$/.test(core(t[x.z + 2] || '')) || /^(اضافي|اضافيه|زياده|اوفرتايم|تايم|overtime|extra)$/.test(b[0] || '')) { o.hours = v; claimed.add('hours'); return; } if (!claimed.has('hours')) put('hours', v); return; }
      if (k === 'years' && x.gone) return; if (x.kind === 'gone') return; put(k, v); });
    if (o.left == null && /(باقي|باقيه|متبقي|بقي)/.test(s)) t.forEach((w, i) => { if (o.left != null || num(t[i - 1]) != null || !/^(باقي|باقيه|متبقي|بقي|عقدي|عليه|فيه|منه)$/.test(t[i - 1] || '')) return; if (U_Y.test(w)) o.left = 12 + (JOIN.test(t[i + 1] || '') && HALF.test(t[i + 2] || '') ? 6 : 0); else if (/^شهر$/.test(w)) o.left = 1; });
    // a bare «سنه» or «سنه ونص» after a word of service, «نص سنه»
    if (o.years == null) t.forEach((w, i) => { if (o.years != null || !/^(سنه|عام|year)$/.test(w) || (i && num(t[i - 1]) != null)) return; if (/^(كل|هذي|هذه|هال|اخر|الجايه|في|بال|per|a?each|ال)$/.test(t[i - 1] || '') || /^(كل|في|per)$/.test(t[i - 1] || '')) return; if (HALF.test(t[i - 1] || '')) { put('months', 6); return; }
      const sv = /^(خدم|اشتغل|لي|له|صار|صارلي|كمل|كملت|بعد|مكمل|قضيت|عندهم|معهم|a)/.test(core(t[i - 1] || '')) || (JOIN.test(t[i + 1] || '') && HALF.test(t[i + 2] || '')) || t[i + 1] === 'الا' || /^(وحده|واحده)$/.test(t[i + 1] || ''); if (!sv) return;
      let v = 1 + (JOIN.test(t[i + 1] || '') && HALF.test(t[i + 2] || '') ? 0.5 : 0); if (t[i + 1] === 'الا') { const n2 = N.find(y => y.a === i + 2); v -= (n2 ? n2.v : 1) / 12; if (n2) n2.kind = 'gone'; if (o.months != null && n2) delete o.months; } o.years = v; });
    if (o.years != null && /(^| )نص سنه (فوق|على|زياده)/.test(s)) { o.years += 0.5; }
    if (dates.length >= 2) { dates.sort((a, b) => a - b); const a = new Date(dates[0]), e = new Date(dates[dates.length - 1] + 864e5); let y = 0; while (addY(a, y + 1) <= e) y++; o.years = y + (e - addY(a, y)) / (addY(a, y + 1) - addY(a, y)); delete o.months; } else if (dates.length) o.date = iso(dates[0]);
    // the amounts
    // «10000 اساسي و 2500 سكن»: when the words follow their amounts, each amount takes the word after it
    const lab = i => { const w = core(t[i] || ''); return W_BASIC.test(w) ? 'basic' : W_HOUSE.test(w) ? 'housing' : W_TRANS.test(w) && w !== 'بدل' ? 'transport' : ''; }, SKIPW = /^(ريال|sar|riyals?|بدل|هو|كان|=|في|the|for|as)$/;
    const side = (i, d) => { while (SKIPW.test(t[i] || '')) i += d; return i; }, amt = N.filter(x => !x.kind && x.v >= 100);
    const aftL = amt.map(x => { const j = side(x.z + 1, 1); return JOIN.test(t[j] || '') || /^و/.test(t[j] || '') ? '' : lab(j); }), befL = amt.map(x => { const j = side(x.a - 1, -1); return JOIN.test(t[j] || '') ? '' : lab(j); });
    if (aftL.filter(Boolean).length >= 2 && aftL.filter(Boolean).length > befL.filter(Boolean).length) amt.forEach((x, i) => { const k = aftL[i]; if (!k) return; x.done = 1; if (k === 'transport' && o.transport != null) o.transport += x.v; else if (o[k] == null) o[k] = x.v; else o.rest.push(x.v); });
    const big = [];
    N.forEach(x => { if (x.kind || x.done) return; const { b, f, v } = x, u = t[x.z + 1] || '';
      if (/^pct$/.test(u)) return put('pct', v); if (/^(جيجا|gb|giga|gigabytes?)$/.test(u)) return put('gb', v);
      if (/^(سعودي|سعوديين|سعوديه|saudi|saudis)$/.test(u) && v < 1000 && !W_HOUSE.test(b[0] || '') && !W_TRANS.test(b[0] || '') && !W_BASIC.test(b[0] || '')) return put('saudis', v);
      if (/^(موظف|موظفين|موظفه|موظفات|عامل|عمال|شخص|نفر|انفار|عمالي|employee|employees|staff|worker|workers|people)$/.test(u) && v < 1e5 && (v < 1000 || (!W_BASIC.test(b[0] || '') && !W_HOUSE.test(b[0] || '') && !W_WAGE.test(b[0] || '')))) return put('people', v);
      if (v < 300 && (/^(ساع|hours)/.test(b[0] || '') || (b.some(w => /^ساع/.test(w)) && /^(عدد|مجموع)/.test(b[0] || '')))) return put('hours', v);
      if (v >= 1990 && v <= 2045 && Number.isInteger(v) && MN.some(r => r.test(b[0] || ''))) return;   // «يوليو 2024»
      if (v >= 1990 && v <= 2045 && Number.isInteger(v) && !W_WAGE.test(b[0] || '') && !W_BASIC.test(b[0] || '') && !W_HOUSE.test(b[0] || '') && !W_TRANS.test(b[0] || '') && !W_TRANS.test(b[1] || '') && !/^(ريال|sar)/.test(u) && (N.some(y => y !== x && !y.kind && y.v >= 1000 && !(y.v >= 1990 && y.v <= 2045)) || /(سجل|اول مره|اشترك|مشترك|توظف)/.test(s))) return;
      if (v >= 1990 && v <= 2045 && Number.isInteger(v) && (/^(من|في|منذ|سنه|عام|قبل|بعد|سجل|مسجل|since|in|from|before|after|year)$/.test(b[0] || '') || /^(مسجل|سجل)/.test(b[1] || '')) && !/^(ريال|sar)/.test(u)) return;
      if (b.slice(0, 2).some(w => W_NOT.test(w)) && !b.slice(0, 1).some(w => W_WAGE.test(w) || W_BASIC.test(w))) { if (!/^(ريال|الف)/.test(u)) return; }
      // its own word just before («اساسي 4000», «السكن هو 1000»), else just after («خمسه الاف راتبي», «4000 اساسي»)
      const L = l => { for (let i = 0; i < l.length; i++) { const w = l[i]; if (W_TRANS.test(w) && l[i + 1] === 'مع') continue; if (W_BASIC.test(w)) return 'basic'; if (W_HOUSE.test(w)) return 'housing'; if (W_TRANS.test(w) && !/^(بدل)$/.test(w)) return 'transport'; if (w === 'بدل') continue; if (W_TOTAL.test(w) || W_WAGE.test(w)) return l.slice(i + 1, i + 3).some(y => W_BASIC.test(y)) && !W_TOTAL.test(w) ? 'basic' : 'wage'; } return ''; };
      const b1 = b[0] && W_TOTAL.test(b[0]) && !W_WAGE.test(b[0]) && N.some(y => y.took != null && (y.took === x.a - 1 || y.took === x.a - 2)) ? [] : W_TRANS.test(b[0] || '') && b[1] === 'مع' ? b.slice(2, 3) : b.slice(0, 1), near1 = L(b1), next1 = /^و/.test(t[x.z + 1] || '') || JOIN.test(t[x.z + 1] || '') ? (/^(و?)(طبيعه)/.test(t[x.z + 1] || '') ? 'transport' : '') : /^(ريال|sar|riyals?)$/.test(f[0] || '') ? L(f.slice(1, 2)) : L(f.slice(0, 1)); const own = b1.length ? b : b.slice(1), free = !N.some(y => y.a > x.z && !y.kind && y.a - x.z <= 3 && !JOIN.test(t[y.a - 1] || '') && !/^و/.test(t[y.a - 1] || ''));   // the word after is this number's own when no other number follows it
      let k = near1 === 'wage' && next1 === 'basic' && free ? 'basic' : near1 || L(own) || next1;
      if (W_TOTAL.test(core(t[x.z + 1] || ''))) x.took = x.z + 1;   // «13500 كامل و9000 اساسي»: «كامل» belongs to the first
      if (k && v >= (k === 'wage' ? 100 : 1)) { if (o[k] == null) { o[k] = v; return; } if (k === 'transport') { o[k] += v; return; } }
      if (/^(خدم|service)/.test(b[0] || '') && v < 60) return put('years', v);
      if (/^(موظفيني|موظفينا|موظفين|عمالي|عددنا|employees|staff)/.test(b[0] || '') && v < 1e5) return put('people', v);
      o.rest.push(v); });
    const top = Math.max(o.wage || 0, o.basic || 0); ['wage', 'basic', 'housing', 'transport'].forEach(k => { if (o[k] != null && o[k] < 100 && top >= 1000) o[k] *= 1000; });   // «7 الاف منها الاساسي 5»
    if (o.wage == null && o.basic == null) ['housing', 'transport'].forEach(k => { if (o[k] >= 1000 && /(الاساسي|اساسي|الراتب|راتبه?ي?) (مع|و) ?(ال)?(سكن|بدلات)/.test(s)) { o.wage = o[k]; delete o[k]; } });   // «راتبي الاساسي مع السكن 60 الف»: one amount for both
    if (o.wage == null && o.basic != null) { const k = o.rest.findIndex(v => v > o.basic + (o.housing || 0) + (o.transport || 0)); if (k >= 0) { o.wage = o.rest[k]; o.rest.splice(k, 1); } }
    if (o.wage != null && o.basic != null && o.wage < o.basic) { const x = o.wage; o.wage = o.basic; o.basic = x; }
    { const m = s.match(/(?:^| )(?:و?صار|و?صارت|و?اخر شي|و?اخر راتب|وصل|وصلت)(?: [^\d ]+){0,3} (\d{4,6})(?= |$)/), v = m && +m[1]; if (v && o.wage != null && o.wage !== v && o.basic == null && o.rest.includes(v)) { o.rest[o.rest.indexOf(v)] = o.wage; o.wage = v; } }   // «كان 5000 وصار 10000»: the last wage
    // «سلفه 10 الاف وراتبي 5»: the small number after the wage word is in thousands, and the loan is not the wage
    { const m = s.match(/(?:^| )و?(?:راتبي|راتبه|راتبها|الراتب|راتب) (\d{1,2})(?= |$)(?! (?:سن|شه|يوم|ايام|اي|ساع))/), v = m && +m[1] * 1000; if (v && /(سلف|قرض)/.test(s) && o.wage >= 1000 && o.wage !== v && o.basic == null) { o.loan = o.wage; o.wage = v; o.rest = o.rest.filter(x => x !== +m[1]); } }
    if (o.wage == null && o.basic == null) { const w = o.rest.find(v => v >= 1000); if (w != null) o.guess = w; }
    const pr = []; N.forEach((x, i) => { const y = N[i + 1]; if (y && !y.kind && x.v < 1000 && y.v >= 1000 && y.v < 1e5 && y.a - x.z <= 4 && (/(راتب|رواتب|اجر|اجور| ب |براتب|كل واحد)/.test(' ' + t.slice(x.z + 1, y.a).join(' ') + ' ') || (pr.length && /سعودي/.test(t.slice(x.z + 1, y.a).join(' '))))) pr.push([x.v, y.v]); }); if (pr.length) o.pairs = pr;
    o.exp = /(غير (ال)?سعودي|مو سعودي|مش سعودي|اجنبي|وافد|مقيم|هندي|باكستاني|مصري|بنقالي|بنغالي|فلبيني|يمني|سوداني|سوري|اردني|non ?saudi|expat|foreign)/.test(s) ? 1 : /(سعودي|saudi)/.test(s) ? 0 : null;
    // which GOSI system: by the date of the first contribution (3 July 2024); a year counts only beside a word of joining
    const J_ = /(سجل|تسجيل|اول|اشترك|مشترك|اشتراك|بدا|توظف|التحق|جديد|قديم|من |قبل|بعد|joined|first|registered|hired|since|before|after|started|new|old)/.test(s), ys = [...s.matchAll(/(\S+) (19[89]\d|20(?:0[1-9]|[1-4]\d))(?= |$)/g)].filter(m => !/^(و?(ال)?(سكن|اساس|نقل|راتب|رتب|بدل|اجر|مبلغ)|و$|basic|housing|wage|salary)/.test(m[1])).map(m => +m[2]), y0 = J_ && ys.length ? Math.min(...ys) : null, aft = /بعد (?:يوليو )?2024|من يوليو 2024|after (?:july )?2024/.test(s), bef = /قبل (?:يوليو )?2024|before (?:july )?2024/.test(s);
    o.neu = aft ? 1 : bef ? 0 : o.date && /(اول|اشترك|سجل|توظف|التحق|بدا|first|joined|registered)/.test(s) ? (o.date >= '2024-07-03' ? 1 : 0) : y0 != null && y0 !== 2024 ? (y0 > 2024 ? 1 : 0) : /(جديد|اول مره|اول (وظيف|شغل|عمل|تسجيل|اشتراك)|توي (متخرج|توظف)|متخرج|new (contributor|subscriber|employee|graduate)|first (time|job))/.test(s) ? 1 : /(قديم|من زمان|قبل النظام الجديد)/.test(s) ? 0 : null;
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
    gosi: (base0, isNew, day) => { const base = Math.min(Math.max(base0, 1500), 45000), an = SUM.annuity(isNew, day); return { base, emp: r2(base * (an + 0.75) / 100), er: r2(base * (an + 2.75) / 100), pe: an + 0.75, pr: an + 2.75, exp: r2(Math.min(Math.max(base0, 400), 45000) * 0.02) }; },
    ot: (total, basic, h, dh) => { const d = dh || 8, rate = total / 30 / d + 0.5 * basic / 30 / d; return { rate: r2(rate), pay: r2(rate * h) }; },
    sick: (w, n, p0) => { const p = p0 || 0, seg = (lo, hi) => Math.max(0, Math.min(p + n, hi) - Math.max(p, lo)), a = seg(0, 30), b = seg(30, 90), c = seg(90, 120); return { a, b, c, over: Math.max(p + n - 120, 0), pay: r2(a * w / 30 + b * w / 30 * 0.75) }; },
    vat: (a, inc) => { const net = inc ? a / 1.15 : a; return { net: r2(net), v: r2(net * 0.15), t: r2(net * 1.15) }; },
    probation: (d, n) => new Date(Date.parse(d + 'T00:00:00Z') + (Math.min(n, 180) - 1) * 864e5).toISOString().slice(0, 10),
  };
  // ZATCA's withholding rates (General Guideline, May 2026), as in the calculator
  const WHT = [[/(اداره|اداريه|management)/, 20, 'أتعاب الإدارة', 'management fees'], [/(اتاو|حقوق (الامتياز|استخدام)|royalt|امتياز)/, 15, 'الإتاوات', 'royalties'], [/(ارباح|توزيع|dividend)/, 5, 'توزيعات الأرباح', 'dividends'], [/(ايجار|rent)/, 5, 'الإيجار', 'rent'], [/(قرض|فوايد|عوايد|loan|interest)/, 5, 'عوائد القروض', 'loan charges'], [/(تامين|insurance)/, 5, 'أقساط التأمين', 'insurance premiums'], [/(فني|استشار|تقني|برمج|technical|consult)/, 5, 'الخدمات الفنية والاستشارية', 'technical and consulting services'], [/(طيران|جوي|بحري|air|sea)/, 5, 'تذاكر الطيران والشحن', 'air tickets and freight'], [/(بري|land)/, 15, 'النقل البري', 'land transport']];
  const Q_OT = /(اضافي|اضافيه|اوفر ?تايم|overtime|ساع[^ ]* (ال)?(زياده|زايده))/;
  const Q_EOS = /(مكاف|نهايه (ال)?خدم|gratuity|end of service|(^| )eos( |$))/, Q_RES = /(استقال|استقل|ستقيل|resign|quit)/, Q_FIRE = /(فنش|فصل|طرد|مشتني|مشوني|تمشيني|يمشوني|انهوني|انهاء|انهت|انهو|ينهي|تنهي|فسخ|terminat|fired|dismiss|محتاجينك|نحتاجك|مستغنين|استغنوا|لا تجي|لا تداوم)/;
  const Q_HOWM = /(كم|احسب|حساب|احسبها|حاسبه|how much|calculat|compute)/, Q_UNF = /(تعسفي|(^| )ظلم( |$)|(^| )ظلما|غير مشروع|بدون (اي )?سبب|بلا (اي )?سبب|دون (اي )?سبب|من غير سبب|(^| )77( |$)|unfair|unjustif|no (valid )?reason|without (a )?(valid )?reason|wrongful|بدون وجه حق|بدون مبرر|بلا مبرر)/;
  // which sum a question asks for; null = none
  const PART = /(مباشر|باشر|وظفت|توظف|عينت|عينا|بدا (ال)?(دوام|عمل|شغل)|بدا يوم|التحق|داوم من|اشتغل من|طلع يوم|اخر يوم|استقال يوم|start|joined|hired)/;
  // part of the notice was served: [days served, the notice in days, ended by the worker]; null = not that question
  function noticePart(n) {
    if (!/(اشعار|انذار|مهله|notice)/.test(n) || Q_EOS.test(n) || !/(باقي|يبقي|بقي|بدل|بس|فقط|ناقص|كمل|داوم|الا|rest|remaining|only|worked|left)/.test(n)) return null;
    const res = Q_RES.test(n) || /(ترك|طلع من نفسه|quit)/.test(n), fire = Q_FIRE.test(n); if (res === fire) return null;
    const ds = [...n.matchAll(/(?:^| )(\d{1,3}) ?(?:يوم|ايام|days?)(?= |$)|(?:اشعار|انذار|مهله|notice)[^\d]{0,14}?(\d{1,3})(?= |$)/g)].map(m => +(m[1] || m[2])).filter(v => v && v <= 180), t = [...new Set(ds)].sort((x, y) => x - y);
    if (!t.length || t.length > 2) return null; const k = t[1] || (res ? 30 : 60); return t[0] < k ? [t[0], k, res] : null;
  }
  function sumKind(n, s) {
    if (/(اضافي|الاضافيه|اوفر ?تايم|زياده|overtime)/.test(n) && /(بدل|بدلها|بدله|تعويض|نعوض|يعوض|instead of)/.test(n) && /(اجازه|راحه|time off|day off)/.test(n) && !/(راتب|رصيد|سنويه|(^| )عيد)/.test(n)) return null;   // time off instead of overtime pay: a rule
    if (/(متي|موعد|اخر يوم|اخر موعد|تاريخ تقديم|when|deadline)/.test(n) && /(اقرار|ضريب|زكاه|تامينات|فاتوره|مدد|vat|return|zakat|gosi)/.test(n) && !/((^| )كم( |$)|كام|احسب|calculat|how much)/.test(n)) return null;
    const w = s.wage || s.basic || s.guess, lv = /(اجاز|رصيدي|رصيد سنوي|leave|vacation)/.test(n);
    if (s.pairs && /(سعوديين|نطاقات|سعودي .*رواتبهم|saudi)/.test(n)) return 'nitw';
    if (s.people && s.saudis != null && !s.basic && !s.wage) return 'nit';
    if (s.date && /(تجرب|probation)/.test(n)) return 'prob';
    if ((/(استقطاع|نستقطع|يستقطع|withholding|withhold)/.test(n) || (/(اتاوه|اتاوات|royalt)/.test(n) && /(اجنبي|برا|الخارج|غير مقيم|foreign|non.?resident)/.test(n))) && (w || s.rest[0]) && !/(راتب|تامينات|موظف|gosi)/.test(n)) return 'wht';
    if (s.gb && /(مساحه|زياده|اضافي|تكلف|بكم|كم|سعر|storage|extra)/.test(n)) return 'gb';
    if (/(زكاه|zakat)/.test(n) && !/(راتب|الفطر|فطر|تاخير|غرام|اقرار|متي|salary|fitr)/.test(n) && !/\b(1[34]\d\d|20[2-4]\d) ?(هـ|ه)?$/.test(n) && (s.guess || s.wage || s.rest.find(v => v >= 1000) || 0) >= 1000) return 'zakat';
    if (w && /(انصب|انصاب|اصاب|اصيب|تعور|انكسر|حادث|injur)/.test(n) && (s.days || s.months) && !/(عجز|توفي|مات|وفاه|تامينات|مرض|sick|disab|died)/.test(n)) return 'injt';
    if (w && lv && (s.months || s.days) && /(ما (اخذت|خذيت|تمتع|استخدم)|من غير ما اخذ|بدون ما اخذ|لم (اخذ|ياخذ)|رصيد|بدل|بالفلوس|فلوس|تعويض|unused|not taken)/.test(n) && /(ترك|طلع|استقل|استقال|فصل|انته|خدم|مشيت|left|resign|end)/.test(n) && !/(مرض|sick)/.test(n) && s.months && !s.years) return 'lvpart';
    if (w && /(حكم|محكمه|تنفيذ|قضايي|نفقه|court|alimony)/.test(n) && /(خصم|يخصم|نخصم|نقتطع|يقتطع|اقتطاع|حجز|يحجز|حسم|كم|deduct|attach)/.test(n) && !/(مكاف|نهايه|فصل|رفعت|عمالي|دعوي|ارفع)/.test(n)) return 'court';
    if (/(تعادل|اتعادل|break ?even)/.test(n) && s.rest.length >= 3) return 'be';
    if (/(اهلاك|depreciation)/.test(n) && s.years && (w || s.rest[0])) return 'dep';
    if (/(تسجيل|اسجل|نسجل|سجل|register)/.test(n) && /(ضريب|vat|مضافه)/.test(n) && /(مبيعات|ايراد|دخل|توريد|بالسنه|سنوي|sales|revenue|turnover)/.test(n) && (s.guess || s.rest[0] || s.wage) >= 1000) return 'vatreg';
    if (w && !s.years && !/(اجاز|مرض|تامين|ضريب|زكاه|مكاف)/.test(n) && (/(نص|نصف|منتصف) الشهر/.test(n) || (PART.test(n) && /(?:يوم|تاريخ|من|on the|day) \d{1,2}(?:st|nd|rd|th)?(?= |$)(?! (?:يوم|ايام|سن|شه|ساع|day))/.test(n)))) return 'part';
    if (w && !s.hours && !s.years && /((اجر|قيمه|سعر|تكلفه|كم) (ال)?ساعه|hourly (rate|wage|pay)|per hour|an hour)/.test(n) && !Q_OT.test(n) && !/(تامين|مرض)/.test(n)) return 'hour';
    if (/(غرامه|غرم|\bfine)/.test(n) && w && !/(زكاه|ضريب|تاخير الاقرار)/.test(n)) return 'fine';
    if (/(ضريب|vat|مضافه)/.test(n) && !/(استقطاع|زكاه|withholding|شركات|شركتين|مره وحده|شهر|ارباع|انواع)/.test(n) && (s.guess || s.wage || s.rest[0] >= 10 || (s.rest[0] && /(ريال|sar)/.test(n))) && !s.people && !/(راتب|2024|2025|2026|2027|عندنا|علينا|سعر (باقه|وعد|النظام|الاشتراك)|باقه|ماده|يلزم|نسجل|اسجل|تسجيل|دخلنا|بالسنه|نطلع من|نلغي|الاقرار|اقرار|تصدير|مستعمل|هدايا|عينات|معدوم|هرب|ما دفع|ما سدد|مادفع|ماسدد|(دفعنا|وردنا|سددنا) ضريبته)/.test(n)) return 'vat';
    if (s.pct === 15 && (s.rest[0] || s.guess)) return 'vat';
    if (/(مرض|مريض|sick)/.test(n) && s.days && !w && /(بعد (ال)?(\d+|ثلاثين|تسعين|ستين|شهر)|(\d+|ثلاثين|ستين|تسعين) يوم \S+ (و)?بعدها|after \d+)/.test(n) && /(نسبه|كم|راتب|اجر|يوقف|ينزل|يصير|rate|pay|percent)/.test(n) && !/(اخذت|اخذ |عندي|taken)/.test(n)) return 'sickafter';
    if (/(مرض|مريض|sick)/.test(n) && !/(زميلي|صاحبي) مريض/.test(n) && s.days && (w || Q_HOWM.test(n) || /(تنقسم|تتوزع|تتقسم|كيف تنحسب|كيف تحسب)/.test(n))) return 'sick';
    if ((lv || /(رصيد|تمتعت|unused|leave days)/.test(n)) && s.days && w && !/(مرض|sick)/.test(n)) return 'lvpay';
    if (w && noticePart(n)) return 'nrest';
    if (/(مهله|بدل|فتره) (ال)?(انذار|اشعار|مهله)/.test(n) && w && Q_FIRE.test(n) && !Q_EOS.test(n)) return 'nbreak';
    if (w && s.pct && s.pct < 100 && /(عجز|disab)/.test(n) && /(جزيي|نسبه|partial)/.test(n) && !/(تامينات|gosi)/.test(n)) return 'injp';
    if (w && /(اصاب|حادث).*(عمل|الشغل|شغل|الدوام)|(work|job) (injury|accident)/.test(n) && /(توفي|مات|وفاه|ورثه|عجز كلي|died|death|total disab)/.test(n)) return 'injd';
    if ((Q_UNF.test(n) || (/(تعويض|compensat)/.test(n) && Q_FIRE.test(n) && !Q_EOS.test(n) && !Q_RES.test(n))) && w && (s.years || s.months || s.left)) return 'unfair';
    if (s.left && !w && Q_FIRE.test(n) && !Q_EOS.test(n)) return 'unfair';
    if (s.left && w && (Q_FIRE.test(n) || Q_UNF.test(n) || /(تعويض|compensat)/.test(n))) return 'unfair';
    if (/(اشعار|انذار|يبلغ|بلغنا|يعطينا خبر|notice)/.test(n) && w && /(بدون|دون|ما اكملت|ما كملت|بلا|قبل ما اكمل|ما بلغ|مافي|ما في|ما فيه|مافيه|ما عطوني|من غير|without)/.test(n) && !Q_EOS.test(n)) return 'nbreak';
    if (w && s.hours && !/(تامين|نطاقات)/.test(n)) return 'ot';   // hours beside a wage
    if (Q_OT.test(n) && Q_HOWM.test(n) && (w || s.hours) && !/(سياس|ميزاني|اقصي|حد)/.test(n)) return 'ot';
    if (/(صافي|(^| )net( |$)|يوصلني|كم استلم|ينزل بحساب|يدخل حساب|بيدخل|كم بستلم|take home)/.test(n) && !Q_EOS.test(n) && w && (s.basic || s.exp != null || /(راتب|salary|pay)/.test(n)) && !/(مبيعات|ربح|ضريب)/.test(n)) return 'net';
    if (!Q_EOS.test(n) && (/(تامين|gosi)/.test(n) || (s.exp != null && /(حصه|حصته|حصتي|حصص|اشتراك|اشتراكه|يخصمون|ينخصم|يخصم|خصمه|shares?|contribution)/.test(n))) && w && !/(طبي|medical|(^| )حد )/.test(n)) return 'gosi';
    if (/(سلف|قرض|loan|advance)/.test(n) && w && /(حد|خصم|قسط|يخصم|حسم|اقصي|كم|limit|deduct|max)/.test(n) && !Q_EOS.test(n)) return 'loan';
    if (w && s.days && /(غبت|غاب|غياب|غايب|تغيب|absent)/.test(n) && !/(مكافاه|افصل|فصل|بدون مكاف)/.test(n)) return 'absent';
    if (w && !s.years && !s.days && /(يوميتي|اليوم بكم|بكم اليوم|كم اليوم|اجره اليوم|a day|per day)/.test(n)) return 'day';
    if (w && /((اجر|راتب|قيمه|اجره) (ال)?يوم|يوميه|daily (wage|rate))/.test(n)) return 'day';
    if (Q_UNF.test(n) && w && Q_HOWM.test(n)) return 'unfair';
    if (w && /(خصم|خصومات|حسم|حسومات|استقطاع|deduct)/.test(n) && /(اقصي|اعلي|حد|مجموع|كل الخصومات|max|limit)/.test(n) && !/(تامين|جزاء|غرام)/.test(n)) return 'half';
    if (Q_OT.test(n) && /(^| )(احسب|احسبها|احسبلي|نحسب) /.test(n) && !/كيف/.test(n) && !/(في النظام|مسير)/.test(n)) return 'ot';
    if (Q_EOS.test(n) && w && (s.years || s.months)) return 'eos';
    if (w && s.years && (Q_RES.test(n) || Q_FIRE.test(n) || /(خدم|service|كم (لي|يطلع|استحق|اخذ)|حقوقي|مستحقات)/.test(n)) && !lv) return 'eos';
    if (Q_EOS.test(n) && !/(اطبع|طباعه|print)/.test(n) && /(^(احسب|احسبها|calculate|compute)|احسب لي)/.test(n)) return 'eos';
    if (Q_EOS.test(n) && Q_HOWM.test(n) && !/(كيف|تنحسب|how is|يوم)/.test(n) && ((w && !Q_UNF.test(n)) || s.years)) return 'eos';
    if (w && (s.years || s.months) && !lv && !/(تامين|ضريب|مرض|اصاب|انصب|انصاب|علاج|تعالج|عجز|زكاه|تجربه|اقامه|رخصه|متاخر|تاخر|ايجار|injur|اضافي|اوفر|سلف|قرض|سعر|باقه|(^| )حد |صافي|gosi|vat|overtime|sick|net)/.test(n)) return 'eos';   // a wage and a length of service: what is he owed?
    if (lv && s.years && !/(مرض|sick|حج|hajj|بدون|زواج|وضع|دعوي)/.test(n)) return 'annual';
    return null;
  }
  // the sum itself: a card, or one short question for the figure that is missing. E = { W, F, M, day, tools }
  function sum(kind, s, n, E) {
    const { F, W, M } = E, w = s.wage || (s.basic ? s.basic + (s.housing || 0) + (s.transport || 0) : 0) || s.guess;
    const need = (slot, ar, en, opts) => ({ ask: slot, text: W(ar, en), opts });
    const tool = (id, ar, en) => ({ link: 'tools.html#' + id, linkLabel: W(ar, en) });
    const YR = [W('سنتان', '2 years'), W('5 سنوات', '5 years'), W('10 سنوات', '10 years')], WG = ['5000', '8000', '12000'];
    const yrs = (s.years || 0) + (s.months || 0) / 12, ry = s.years ? Math.round(s.years * 100) / 100 : 0, svc = (s.years ? ry + ' ' + W('سنة', 'years') : '') + (s.years && s.months ? ' ' + W('و', 'and') + ' ' : '') + (s.months ? s.months + ' ' + W('شهر', 'months') : '');
    if (kind === 'eos') {
      // a resignation with its years but no wage: the share is already known
      if (!w && yrs && Q_RES.test(n)) { const q3 = SUM.eos(1, yrs).fr, a = need('wage', '', '', WG); a.law = 85; a.title = ['مكافأة نهاية الخدمة عند الاستقالة', 'End-of-service award on resignation'];
        a.text = F('من يستقيل بعد خدمة {0} يستحق {1} (المادة 85). كم آخر أجر شهري بالريال لأحسب المبلغ؟', 'Resigning after {0} of service gives {1} (Article 85). What is the last monthly wage in riyals, so I work out the amount?', svc, q3 === 0 ? W('لا شيء من المكافأة، لأنها تبدأ من سنتين', 'none of the award, which starts at two years') : q3 === 1 ? W('المكافأة كاملة', 'the full award') : q3 > 0.5 ? W('ثلثي المكافأة', 'two thirds of the award') : W('ثلث المكافأة', 'one third of the award')); return a; }
      if (!w && yrs) { const q3 = SUM.eos(1, yrs), a = need('wage', '', '', WG); a.law = 84; a.title = ['مكافأة نهاية الخدمة', 'End-of-service award'];
        a.text = F('مكافأة خدمة {0} إذا انتهت العلاقة بغير الاستقالة، ومنه إغلاق المنشأة أو إنهاء صاحب العمل للعقد، كاملة وتساوي أجر {1} شهر (المادة 84)، وعند الاستقالة أجر {2} شهر (المادة 85). كم آخر أجر شهري بالريال لأحسب المبلغ؟', 'After {0} of service, when it ends other than by resignation (the company closing or ending the contract included), the award is full: {1} months\' wage (Article 84); on resignation {2} months\' (Article 85). What is the last monthly wage in riyals, so I work out the amount?', svc, q3.full, q3.res); return a; }
      if (!w) return need('wage', 'كم آخر أجر شهري بالريال؟ (الأساسي مع البدلات الثابتة)', 'What is the last monthly wage in riyals? (basic plus fixed allowances)', WG);
      if (!yrs) return need('years', 'كم سنة خدمة؟ اكتب عدد السنوات والأشهر.', 'How many years of service? Type the years and months.', YR);
      const r = SUM.eos(w, yrs);
      return Object.assign({ title: ['مكافأة نهاية الخدمة', 'End-of-service award'], law: 84, text: (Q_RES.test(n) && r.fr === 0 ? W('لا، لا مكافأة عند الاستقالة قبل إكمال سنتين (المادة 85).', 'No: nothing is due on resignation before two full years (Article 85).') + ' ' : '') + F('مكافأة نهاية الخدمة لأجر {0} ريال وخدمة {1}: إذا انتهت العلاقة بغير الاستقالة {2} ريال (م84)، وإذا كانت استقالة {3} ريال، أي {4}% منها (م85). الأجر هنا هو الأجر الفعلي: الأساسي مع البدلات الثابتة، ولا يشمل بدل الإجازة.',
        'End of service for a wage of SAR {0} and {1} of service: SAR {2} if it ends other than by resignation (Art. 84), SAR {3} on resignation, {4}% of it (Art. 85). The wage is the actual wage: basic plus fixed allowances; unused leave is not included.', M(w), svc, M(r.full), M(r.res), Math.round(r.fr * 100))
        + ((Q_RES.test(n) || s.ago || /(اترك|تركت|بترك|اطلع)/.test(n)) && /(تزوج|اتجوز|تجوز|زواج|ولدت|وضعت|married|birth)/.test(n) ? ' ' + F('والعاملة التي تنهي العقد خلال ستة أشهر من عقد زواجها أو ثلاثة أشهر من وضعها تستحق المكافأة كاملة: {0} ريال (المادة 87).', 'A woman who ends the contract within six months of her marriage or three of giving birth is due the full award: SAR {0} (Article 87).', M(r.full)) : '') + (yrs >= 10 ? ' ' + W('ومن أكمل عشر سنوات يستحقها كاملة ولو استقال.', 'After ten full years it is due in full even on resignation.') : '') + (yrs < 2 ? ' ' + W('ولا مكافأة عند الاستقالة قبل إكمال سنتين.', 'There is no award on resignation before two full years.') : '') }, tool('teos', 'حاسبة نهاية الخدمة', 'End-of-service calculator'));
    }
    if (kind === 'unfair') {
      const left = s.left || 0;
      if (left && !w) { const a = need('wage', '', '', WG); a.law = 77; a.title = ['التعويض عن الإنهاء لسبب غير مشروع', 'Compensation for unjustified termination'];
        a.text = F('إذا أُنهي العقد المحدد المدة لسبب غير مشروع فالتعويض أجر المدة الباقية ({0} شهر)، ولا يقل عن أجر شهرين، ما لم يحدد العقد تعويضا آخر (المادة 77). كم الأجر الشهري بالريال لأحسب المبلغ؟', 'When a fixed-term contract is ended for no valid reason, the compensation is the wage of the remaining term ({0} months), never less than two months\', unless the contract sets another (Article 77). What is the monthly wage in riyals, so I work out the amount?', left); return a; }
      if (!left && !yrs) return need('years', 'كم سنة خدمت إن كان عقدك غير محدد المدة؟ أو اكتب: باقي في عقدي 5 شهور.', 'How many years of service, if the contract is open-ended? Or type: 5 months remaining.', YR);
      const v = SUM.unfair(w, yrs, left);
      return Object.assign({ title: ['التعويض عن الإنهاء لسبب غير مشروع', 'Compensation for unjustified termination'], law: 77, text: (left ? F('التعويض لأجر {0} ريال وباقي {1} شهر من عقد محدد المدة: {2} ريال، وهو أجر المدة الباقية ولا يقل عن أجر شهرين (المادة 77).', 'Compensation for a wage of SAR {0} with {1} months left on a fixed-term contract: SAR {2}, the wage of the remaining term and never less than two months (Article 77).', M(w), left, M(v))
        : F('التعويض لأجر {0} ريال وخدمة {1} بعقد غير محدد المدة: {2} ريال، وهو أجر 15 يوما عن كل سنة ولا يقل عن أجر شهرين (المادة 77). وإن كان عقدك محدد المدة فهو أجر المدة الباقية.', 'Compensation for a wage of SAR {0} and {1} of service on an open-ended contract: SAR {2}, 15 days\' wage per year and never less than two months (Article 77). On a fixed-term contract it is the wage of the remaining term.', M(w), svc, M(v)))
        + (yrs && !left ? ' ' + F('ومكافأة نهاية الخدمة معه {0} ريال (المادة 84).', 'The end-of-service award beside it is SAR {0} (Article 84).', M(SUM.eos(w, yrs).full)) : '') + ' ' + W('وهو غير مكافأة نهاية الخدمة، فتستحقان معا، ما لم يحدد العقد تعويضا آخر.', 'It is separate from the end-of-service award, so both are due, unless the contract sets another compensation.') }, tool('tnot', 'حاسبة الإشعار والتعويض', 'Notice and compensation calculator'));
    }
    if (kind === 'ot') {
      if (!s.hours && w) { const total = s.wage || w, basic = s.basic && s.basic <= total ? s.basic : total, r = SUM.ot(total, basic, 1, s.daily || 8);
        return Object.assign({ law: 107, title: ['أجر الساعة الإضافية', 'Pay for one overtime hour'], ask: 'hours', opts: [W('5 ساعات', '5 hours'), W('10 ساعات', '10 hours'), W('20 ساعة', '20 hours')], text: F('الساعة الإضافية لأجر شهري {0} ريال (الأساسي {1} ريال): {2} ريال (المادة 107). كم ساعة إضافية لأحسب المجموع؟', 'One overtime hour on SAR {0} a month (basic SAR {1}): SAR {2} (Article 107). How many overtime hours, so I work out the total?', M(total), M(basic), M(r.pay)) }); }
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
      // the system is by the date of the first contribution (3 July 2024): one figure when the question says it, else he asks, with both named
      const old = kind === 'net' ? F('من له اشتراك قبل 3 يوليو 2024: الصافي {0} ريال (إجمالي {1} ناقص {2}، أي {3}%).', 'With contributions before 3 July 2024: net SAR {0} (gross {1} less {2}, {3}%).', M(r2(all - o.base * o.pe / 100)), M(all), M(o.emp), o.pe) : F('من له اشتراك قبل 3 يوليو 2024: يقتطع منه {1} ريال ({2}%) ويدفع صاحب العمل {3} ريال ({4}%)، على أجر خاضع للاشتراك {0} ريال.', 'With contributions before 3 July 2024: SAR {1} from the employee ({2}%) and SAR {3} from the employer ({4}%), on a contribution wage of SAR {0}.', M(o.base), M(o.emp), o.pe, M(o.er), o.pr);
      const nw = kind === 'net' ? F('من كان أول اشتراك له من 3 يوليو 2024: الصافي {0} ريال (إجمالي {1} ناقص {2}، أي {3}% الآن، وترتفع نصف نقطة كل 1 يوليو حتى 2028).', 'First contribution from 3 July 2024: net SAR {0} (gross {1} less {2}, {3}% now, rising half a point each 1 July until 2028).', M(r2(all - x.base * x.pe / 100)), M(all), M(x.emp), x.pe) : F('من كان أول اشتراك له من 3 يوليو 2024: يقتطع منه {1} ريال ({2}% الآن) ويدفع صاحب العمل {3} ريال ({4}%)، على أجر خاضع للاشتراك {0} ريال. وترتفع نسبة المعاشات نصف نقطة كل 1 يوليو حتى 2028.', 'First contribution from 3 July 2024: SAR {1} from the employee ({2}% now) and SAR {3} from the employer ({4}%), on a contribution wage of SAR {0}. The pension rate rises half a point each 1 July until 2028.', M(x.base), M(x.emp), x.pe, M(x.er), x.pr);
      if (s.exp === 1) t.text = (kind === 'net' ? F('صافي الراتب {0} ريال.', 'Net pay SAR {0}.', M(all)) + ' ' : '') + exp;
      else if (s.neu != null) t.text = s.neu ? nw : old;
      else { t.ask = 'first'; t.opts = [W('له اشتراك قبل يوليو 2024', 'Contributed before July 2024'), W('أول اشتراك بعد يوليو 2024', 'First contribution after July 2024')].concat(s.exp === 0 ? [] : W('غير سعودي', 'Not a Saudi'));
        t.text = W('متى كان أول اشتراك له في التأمينات؟ النسبة تختلف:', 'When was the first GOSI contribution? The rate differs:') + ' ' + old + ' ' + nw + (s.exp === 0 ? '' : ' ' + exp); }
      t.text += as; return Object.assign(t, tool(kind === 'net' ? 'tnet' : 'tgosi', 'افتح الحاسبة', 'Open the calculator'));
    }
    // both sides, always: who ended the contract is easily misread, and a wrong side is a wrong figure
    if (kind === 'nrest') { const [d, k, res] = noticePart(n), l = k - d, v = r2(w / 30 * l); return Object.assign({ title: ['بدل ما بقي من مهلة الإشعار', 'Pay for the rest of the notice'], law: 76, text: (res ? F('من مهلة {0} يوما مضى {1} وبقي {2}، فيدفع العامل لصاحب العمل {3} ريال: {4} ÷ 30 × {2} (المادة 76)، إلا إذا أعفاه منها. والمهلة في العقد غير المحدد بأجر شهري 30 يوما إذا أنهاه العامل، ما لم يتفقا على أكثر (المادة 75).', 'Of a notice of {0} days, {1} were served and {2} remain, so the worker pays the employer SAR {3}: {4} ÷ 30 × {2} (Article 76), unless excused. On an open-ended contract paid monthly the worker\'s notice is 30 days unless they agreed on more (Article 75).', k, d, l, M(v), M(w)) : F('من مهلة {0} يوما مضى {1} وبقي {2}، فيدفع صاحب العمل للعامل {3} ريال: {4} ÷ 30 × {2} (المادة 76). والمهلة في العقد غير المحدد بأجر شهري 60 يوما إذا أنهاه صاحب العمل، ما لم يتفقا على أكثر (المادة 75). وهذا غير مكافأة نهاية الخدمة وغير التعويض إن كان الإنهاء بلا سبب مشروع.', 'Of a notice of {0} days, {1} were served and {2} remain, so the employer pays the worker SAR {3}: {4} ÷ 30 × {2} (Article 76). On an open-ended contract paid monthly the employer\'s notice is 60 days unless they agreed on more (Article 75). This is besides the end-of-service award, and besides compensation if there was no valid reason.', k, d, l, M(v), M(w))) }, tool('tnot', 'حاسبة الإشعار والتعويض', 'Notice and compensation calculator')); }
    if (kind === 'nbreak') return Object.assign({ title: ['ترك مهلة الإشعار', 'Not keeping the notice'], law: 76, text: F('في العقد غير محدد المدة والأجر الشهري، من ينهيه دون مهلة الإشعار يدفع أجرها لراتب {0} ريال: إن أنهاه صاحب العمل دفع للعامل {1} ريال (60 يوما)، وإن أنهاه العامل دفع لصاحب العمل {2} ريال (30 يوما)، ما لم يتفقا على أكثر من ذلك (المادتان 75 و76).', 'On an open-ended contract paid monthly, whoever ends it without the notice pays the wage for it. On SAR {0}: the employer pays the worker SAR {1} (60 days), the worker pays the employer SAR {2} (30 days), unless they agreed on more (Articles 75 and 76).', M(w), M(r2(w * 2)), M(w)) }, tool('tnot', 'حاسبة الإشعار والتعويض', 'Notice and compensation calculator'));
    if (kind === 'fine') return { title: ['الحد الأعلى للغرامة', 'Limit on a fine'], law: 70, text: F('أعلى غرامة عن المخالفة الواحدة لراتب {0} ريال: {1} ريال، وهو أجر خمسة أيام، ولا يقتطع للغرامات في الشهر الواحد أكثر منه (المادة 70).', 'The highest fine for one violation on SAR {0}: SAR {1}, five days\' wage, and no more than that is taken for fines in a month (Article 70).', M(w), M(r2(w / 6))) };
    if (kind === 'wht') { const a = s.guess || s.wage || s.rest[0], k = WHT.find(x => x[0].test(n));
      if (!k) return Object.assign({ title: ['ضريبة الاستقطاع', 'Withholding tax'], text: F('على {0} ريال لغير المقيم: {1} ريال إن كانت أتعاب إدارة (20%)، و{2} ريال للإتاوات والنقل البري والمدفوعات الأخرى (15%)، و{3} ريال للخدمات الفنية والاستشارية والإيجار والأرباح والتأمين والقروض وتذاكر الطيران والشحن (5%).', 'On SAR {0} to a non-resident: SAR {1} for management fees (20%), SAR {2} for royalties, land transport and other payments (15%), SAR {3} for technical and consulting services, rent, dividends, insurance, loans, air tickets and freight (5%).', M(a), M(a * 0.2), M(r2(a * 0.15)), M(r2(a * 0.05))) }, tool('twht', 'حاسبة الاستقطاع', 'Withholding calculator'));
      return Object.assign({ title: ['ضريبة الاستقطاع', 'Withholding tax'], ref: W('الدليل العام لضريبة الاستقطاع، هيئة الزكاة والضريبة والجمارك، مايو 2026', 'ZATCA General Guideline for Withholding Tax, May 2026'), text: F('ضريبة الاستقطاع على {0} بمبلغ {1} ريال لغير المقيم: {2} ريال ({3}%)، ويدفع للمستفيد {4} ريال. تورد خلال العشرة الأيام الأولى من الشهر التالي.', 'Withholding tax on {0} of SAR {1} to a non-resident: SAR {2} ({3}%), and SAR {4} goes to the payee. It is paid within the first ten days of the following month.', W(k[2], k[3]), M(a), M(r2(a * k[1] / 100)), k[1], M(r2(a * (1 - k[1] / 100)))) }, tool('twht', 'حاسبة الاستقطاع', 'Withholding calculator')); }
    if (kind === 'gb') { const u = Math.ceil(s.gb / 50); return { title: ['مساحة ملفات إضافية', 'Extra file storage'], link: 'pricing.html', linkLabel: W('صفحة الأسعار', 'Pricing page'), text: F('زيادة {0} جيجابايت = {1} × 50 جيجابايت بـ 49 ريالا للواحدة: {2} ريال شهريا شاملة الضريبة.', '{0} GB more = {1} × 50 GB at SAR 49 each: SAR {2} a month including VAT.', s.gb, u, M(u * 49)) }; }
    if (kind === 'be') { const v = s.rest.slice().sort((a, b) => b - a), fx = v[0], pr = v[1], vc = v[2], u = Math.ceil(fx / (pr - vc)); return Object.assign({ title: ['نقطة التعادل', 'Break-even'], text: F('بتكاليف ثابتة {0} ريال وسعر {1} ريال وتكلفة {2} ريال للوحدة: تتعادل عند بيع {3} وحدة، أي مبيعات {4} ريال. (الثابتة ÷ الربح من كل وحدة).', 'With fixed costs of SAR {0}, a price of SAR {1} and a cost of SAR {2} per unit you break even at {3} units, sales of SAR {4} (fixed costs ÷ profit per unit).', M(fx), M(pr), M(vc), u.toLocaleString('en-US'), M(u * pr)) }, tool('tbe', 'حاسبة نقطة التعادل', 'Break-even calculator')); }
    if (kind === 'dep') { const c = s.guess || s.wage || s.rest[0], y = s.years; return Object.assign({ title: ['الإهلاك بالقسط الثابت', 'Straight-line depreciation'], text: F('إهلاك أصل بتكلفة {0} ريال على {1} سنة دون قيمة متبقية: {2} ريال في السنة، و{3} ريال في الشهر.', 'An asset of SAR {0} over {1} years with no residual value: SAR {2} a year, SAR {3} a month.', M(c), y, M(r2(c / y)), M(r2(c / y / 12))) }, tool('tdep', 'حاسبة الإهلاك', 'Depreciation calculator')); }
    if (kind === 'half') return Object.assign({ title: ['الحد الأعلى للحسم من الأجر', 'Limit on deductions'], law: 93, text: F('أقصى مجموع للحسومات من راتب {0} ريال: {1} ريال، وهو نصف الأجر المستحق (المادة 93). وضمنه: قرض صاحب العمل حتى {2} ريال (10%)، ودين الحكم القضائي حتى {3} ريال (ربع الأجر) ما لم ينص الحكم على غيره (المادة 92).', 'The most that may be deducted in all from SAR {0}: SAR {1}, half the wage due (Article 93). Within it: the employer\'s loan up to SAR {2} (10%), and a court debt up to SAR {3} (a quarter) unless the judgment says otherwise (Article 92).', M(w), M(r2(w / 2)), M(r2(w * 0.1)), M(r2(w / 4))) }, tool('tded', 'حاسبة الحسم', 'Deductions calculator'));
    if (kind === 'sickafter') { const d = s.days, r = d < 30 ? 0 : d < 90 ? 1 : d < 120 ? 2 : 3; return { title: ['أجر الإجازة المرضية بعد ' + d + ' يوما', 'Sick leave pay after ' + d + ' days'], law: 117, text: [W('الأجر كامل حتى تمام 30 يوما، ثم ثلاثة أرباعه (75%) عن الستين يوما التالية، ثم دون أجر للثلاثين التي تليها، خلال السنة الواحدة من تاريخ أول إجازة مرضية (المادة 117).', 'Full pay up to 30 days, then three quarters (75%) for the next sixty, then no pay for the thirty after, within one year from the first sick leave (Article 117).'), F('بعد {0} يوما مرضية في السنة المرضية الواحدة يصبح الأجر 75% من اليوم التالي حتى تمام 90 يوما، ثم دون أجر حتى 120 يوما (المادة 117).', 'After {0} sick days in one sick year the pay becomes 75% from the next day until 90 days, then nothing until 120 days (Article 117).', d), F('بعد {0} يوما مرضية في السنة المرضية الواحدة لا أجر عن الأيام التالية حتى تمام 120 يوما (المادة 117).', 'After {0} sick days in one sick year there is no pay for the days that follow, until 120 days (Article 117).', d), F('بعد {0} يوما تكون مدد الإجازة المرضية للسنة قد استنفدت، ومجموعها 120 يوما: 30 بأجر كامل و60 بثلاثة أرباعه و30 دون أجر (المادة 117).', 'After {0} days the year\'s sick leave is used up: 120 days in all, 30 at full pay, 60 at three quarters and 30 without pay (Article 117).', d)][r] }; }
    if (kind === 'zakat') { const a = s.guess || s.wage || s.rest.find(v => v >= 1000); return { title: ['حساب الزكاة', 'Working out zakat'], text: F('زكاة وعاء زكوي قدره {0} ريال: {1} ريال للسنة الهجرية (2.5%)، ونحو {2} ريال لسنة مالية ميلادية من 365 يوما (2.5% ÷ 354 × 365). هذا إذا كان المبلغ هو الوعاء الزكوي نفسه، لا المبيعات ولا الربح: فالوعاء في الأصل حقوق الملكية وما في حكمها ناقص الأصول التي تحسمها اللائحة. والمبلغ تقديري، والإقرار لدى الهيئة.', 'Zakat on a zakat base of SAR {0}: SAR {1} for a Hijri year (2.5%), and about SAR {2} for a Gregorian fiscal year of 365 days (2.5% ÷ 354 × 365). That is if the amount is the zakat base itself, not sales or profit: the base is in essence equity and the like, less the assets the regulations deduct. It is an estimate; the return is filed with ZATCA.', M(a), M(a * 0.025), M(a * 0.025 / 354 * 365)), ref: W('اللائحة التنفيذية لجباية الزكاة 1445هـ، المادة 15 (zatca.gov.sa)', 'Implementing Regulations for Zakat Collection 1445H, Article 15 (zatca.gov.sa)') }; }
    if (kind === 'injt') { const d = Math.min(s.days || Math.round(s.months * 30), 365), a = w / 30 * Math.min(d, 60), b = w / 30 * 0.75 * Math.max(d - 60, 0); return { title: ['أجر مدة علاج إصابة العمل', 'Pay while treated for a work injury'], law: 137, text: F('عن {0} يوم علاج من إصابة عمل بأجر {1} ريال: {2} ريال. أول 60 يوما بأجر كامل ({3} ريال)، وما بعدها 75% ({4} ريال)، حتى سنة (المادة 137)، على أساس الشهر 30 يوما. ومن يشمله فرع الأخطار المهنية تصرف له التأمينات الاجتماعية البدل اليومي بحسب نظامها.', 'For {0} days of treatment for a work injury on a wage of SAR {1}: SAR {2}. The first 60 days are at full pay (SAR {3}) and the rest at 75% (SAR {4}), up to a year (Article 137), on a 30-day month. Whoever is covered by the occupational hazards branch gets the daily allowance from GOSI under its own law.', d, M(w), M(a + b), M(a), M(b)) }; }
    if (kind === 'lvpart') { const m = Math.min(s.months, 12), d = 21 * m / 12, a = d * w / 30; return { title: ['أجر الإجازة عن جزء من السنة', 'Leave pay for part of a year'], law: 111, text: F('عن {0} شهر دون استعمال الإجازة: {1} يوما، وأجرها {2} ريال لراتب {3} ريال. الحساب: 21 يوما في السنة × {0} ÷ 12 (المادتان 109 و111)، واليوم = الراتب ÷ 30. وإن كان عقدك يعطي أكثر من 21 يوما أو كانت الخدمة خمس سنوات فأكثر (30 يوما) زاد المبلغ بنسبته.', 'For {0} months with no leave taken: {1} days, worth SAR {2} on a wage of SAR {3}. Worked out as 21 days a year × {0} ÷ 12 (Articles 109 and 111), a day being the wage ÷ 30. If your contract gives more than 21 days, or service is five years or more (30 days), it rises in proportion.', m, Math.round(d * 100) / 100, M(a), M(w)) }; }
    if (kind === 'court') return { title: ['الحجز على الراتب بأمر قضائي', 'Attaching pay by court order'], law: 92, text: F('لأجر مستحق {0} ريال: الحد في نظام العمل ربع الأجر، أي {1} ريال شهريا، ما لم يتضمن الحكم خلافه، ودين النفقة يستوفى أولا (المادة 92). ونظام التنفيذ (المادة 26) يجعل الحد نصف إجمالي الراتب للنفقة وثلثه للديون الأخرى، فطبق ما في أمر محكمة التنفيذ نفسه.', 'On a wage due of SAR {0}: the Labor Law limit is a quarter, SAR {1} a month, unless the judgment says otherwise, maintenance first (Article 92). The Enforcement Law (Article 26) sets half the total salary for maintenance and a third for other debts, so apply what the enforcement court\'s own order states.', M(w), M(w / 4)) };
    if (kind === 'injp') { const full = Math.max(w * 36, 54000); return { title: ['تعويض العجز الجزئي الدائم من إصابة العمل', 'Compensation for permanent partial disability from a work injury'], law: 138, text: F('نسبة العجز مضروبة في تعويض العجز الكلي، وهو أجر ثلاث سنوات ولا يقل عن 54,000 ريال (المادة 138). لأجر {0} ريال وعجز {1}%: {2} × {1}% = {3} ريال. ومن يشمله فرع الأخطار المهنية تصرف له التأمينات الاجتماعية بحسب نظامها.', 'The disability percentage times the compensation for total disability, which is three years\' wage and never less than SAR 54,000 (Article 138). For a wage of SAR {0} and {1}% disability: {2} × {1}% = SAR {3}. Whoever is covered by the occupational hazards branch is paid by GOSI under its own law.', M(w), s.pct, M(full), M(full * s.pct / 100)) }; }
    if (kind === 'injd') return { title: ['تعويض الوفاة أو العجز الكلي من إصابة العمل', 'Compensation for death or total disability from a work injury'], law: 138, text: F('أجر ثلاث سنوات ولا يقل عن 54,000 ريال (المادة 138). لأجر {0} ريال: {1} ريال. ومن يشمله فرع الأخطار المهنية تصرف له التأمينات الاجتماعية بحسب نظامها.', 'Three years\' wage, never less than SAR 54,000 (Article 138). On SAR {0}: SAR {1}. Those covered by the occupational hazards branch are paid by GOSI under its law.', M(w), M(Math.max(w * 36, 54000))) };
    if (kind === 'part') { const m = n.match(/(?:يوم|تاريخ|من|on the|day) (\d{1,2})(?:st|nd|rd|th)?(?= |$)/), d = m ? Math.min(30, +m[1]) : 16, out = /(طلع|اخر يوم|استقال|ترك|انتهي|left|last day)/.test(n), k = out ? d : 30 - d + 1;
      return { title: ['راتب جزء من الشهر', 'Pay for part of a month'], text: F(out ? 'من أول الشهر إلى يوم {0}: {1} يوما من 30. لراتب {2} ريال: {3} ريال (الراتب ÷ 30 × الأيام). والشهر ثلاثون يوما ما لم ينص العقد أو لائحة تنظيم العمل على غير ذلك (المادة 2).' : 'من يوم {0} إلى آخر الشهر: {1} يوما من 30. لراتب {2} ريال: {3} ريال (الراتب ÷ 30 × الأيام). والشهر ثلاثون يوما ما لم ينص العقد أو لائحة تنظيم العمل على غير ذلك (المادة 2).', out ? 'From the first of the month to day {0}: {1} days of 30. On SAR {2}: SAR {3} (wage ÷ 30 × days). A month is thirty days unless the contract or the work regulations say otherwise (Article 2).' : 'From day {0} to the end of the month: {1} days of 30. On SAR {2}: SAR {3} (wage ÷ 30 × days). A month is thirty days unless the contract or the work regulations say otherwise (Article 2).', d, k, M(w), M(r2(w / 30 * k))) }; }
    if (kind === 'hour') { const bs = s.basic && s.basic <= w ? s.basic : w, h = w / 30 / (s.daily || 8); return Object.assign({ title: ['أجر الساعة', 'Hourly wage'], text: F('أجر الساعة لراتب {0} ريال: {1} ريال (الراتب ÷ 30 يوما ÷ {2} ساعات). والساعة الإضافية {3} ريال، بزيادة 50% من الأساسي (المادة 107).', 'The hourly wage on SAR {0}: SAR {1} (wage ÷ 30 days ÷ {2} hours). An overtime hour is SAR {3}, with 50% of the basic added (Article 107).', M(w), M(r2(h)), s.daily || 8, M(SUM.ot(w, bs, 1, s.daily || 8).pay)) }, tool('tot', 'حاسبة الإضافي', 'Overtime calculator')); }
    if (kind === 'vatreg') { const a = s.guess || s.rest[0] || s.wage; return { title: ['التسجيل في ضريبة القيمة المضافة', 'Registering for VAT'], ref: W('هيئة الزكاة والضريبة والجمارك (zatca.gov.sa)', 'ZATCA (zatca.gov.sa)'), text: a > 375000 ? F('نعم، يلزم التسجيل: {0} ريال من التوريدات الخاضعة للضريبة خلال 12 شهرا فوق حد التسجيل الإلزامي، وهو 375,000 ريال.', 'Yes, registration is required: SAR {0} of taxable supplies in 12 months is above the mandatory limit of SAR 375,000.', M(a)) : a > 187500 ? F('لا يلزم: {0} ريال من التوريدات الخاضعة للضريبة خلال 12 شهرا دون حد التسجيل الإلزامي، وهو 375,000 ريال. ويجوز لك التسجيل الاختياري لأنها فوق 187,500 ريال.', 'Not required: SAR {0} of taxable supplies in 12 months is under the mandatory limit of SAR 375,000. You may register voluntarily, since it is above SAR 187,500.', M(a)) : F('لا يلزم: {0} ريال من التوريدات الخاضعة للضريبة خلال 12 شهرا دون حد التسجيل الإلزامي (375,000 ريال) ودون حد الاختياري (187,500 ريال)، إلا إن زادت مصروفاتك الخاضعة للضريبة على حد الاختياري فيجوز لك.', 'Not required: SAR {0} of taxable supplies in 12 months is under the mandatory limit (SAR 375,000) and the voluntary one (SAR 187,500), unless your taxable expenses exceed the voluntary limit, in which case you may.', M(a)) }; }
    if (kind === 'nitw') { const full = s.pairs.filter(p => p[1] >= 4000).reduce((a, p) => a + p[0], 0), half = s.pairs.filter(p => p[1] >= 3000 && p[1] < 4000).reduce((a, p) => a + p[0], 0); return Object.assign({ title: ['احتساب السعوديين في نطاقات', 'How the Saudis count in Nitaqat'], ref: W('القراران الوزاريان 61706 و88444 (hrsd.gov.sa)', 'Ministerial decisions 61706 and 88444 (hrsd.gov.sa)'), text: F('يحتسبون {0}: {1} بأجر 4,000 ريال فأكثر كل واحد موظف كامل، و{2} بأجر من 3,000 إلى أقل من 4,000 كل واحد نصف، ومن دون 3,000 لا يحتسب. ومن 25 أبريل 2027 يصبح الحد 5,000 للكامل و4,000 للنصف.', 'They count as {0}: {1} paid SAR 4,000 or more count fully, {2} paid from 3,000 to under 4,000 count as half each, and below 3,000 none. From 25 April 2027 the limits become 5,000 and 4,000.', full + half / 2, full, half) + (s.people && s.people >= full + half ? ' ' + F('ومن {0} موظفا تكون النسبة {1}%.', 'Of {0} employees that is {1}%.', s.people, r2((full + half / 2) / s.people * 100)) : '') }, tool('tnit', 'حاسبة نطاقات', 'Nitaqat calculator')); }
    if (kind === 'day') return { title: ['أجر اليوم', 'Daily wage'], text: F('أجر اليوم لراتب {0} ريال: {1} ريال (الأجر الشهري ÷ 30).', 'The daily wage on SAR {0} a month: SAR {1} (monthly wage ÷ 30).', M(w), M(r2(w / 30))) };
    if (kind === 'absent') return { title: ['أجر أيام الغياب', 'Pay for days absent'], law: 70, text: F('أجر {0} يوم غياب لراتب {1} ريال: {2} ريال (الأجر ÷ 30 × الأيام). لا يستحق العامل أجر ما تغيبه دون عذر، وأي غرامة فوقه لا تكون إلا وفق لائحة تنظيم العمل (المواد 66 و67 و70).', 'Pay for {0} days absent on SAR {1}: SAR {2} (wage ÷ 30 × days). Days missed without an excuse are not paid; any fine on top must follow the work regulation (Articles 66, 67 and 70).', s.days, M(w), M(r2(w / 30 * s.days))) };
    if (kind === 'lvpay') return Object.assign({ title: ['أجر رصيد الإجازة', 'Pay for unused leave'], law: 111, text: F('أجر {0} يوم إجازة غير مستخدمة لراتب {1} ريال: {2} ريال (الأجر ÷ 30 × الأيام). يستحقه العامل إذا ترك العمل قبل استعمالها (المادة 111)، ولا يجوز استبدالها بمال أثناء الخدمة (المادة 109).', 'Pay for {0} unused leave days on SAR {1}: SAR {2} (wage ÷ 30 × days). It is due when the worker leaves before using them (Article 111); leave may not be exchanged for money during service (Article 109).', s.days, M(w), M(r2(w / 30 * s.days))) }, tool('tleave', 'حاسبة الإجازة', 'Leave calculator'));
    if (kind === 'sick') { const r = SUM.sick(w || 0, s.days, s.prev);
      return Object.assign({ title: ['أجر الإجازة المرضية', 'Sick leave pay'], law: 117, text: F('{0} يوم إجازة مرضية في السنة المرضية الواحدة: {1} يوم بأجر كامل، و{2} يوم بثلاثة أرباع الأجر، و{3} يوم دون أجر (المادة 117).', '{0} days of sick leave in one sick-leave year: {1} at full pay, {2} at three-quarters and {3} unpaid (Article 117).', s.days, r.a, r.b, r.c) + (s.prev ? ' ' + F('حُسبت بعد {0} يوم سابقة في السنة نفسها.', 'Counted after {0} earlier days in the same year.', s.prev) : '')
        + (w ? ' ' + F('لراتب {0} ريال يصرف عنها {1} ريال، أي ينقص {2} ريال عن أجر الأيام كاملة.', 'On SAR {0} that pays SAR {1}, SAR {2} less than full pay for those days.', M(w), M(r.pay), M(r2(w / 30 * s.days - r.pay))) : '') + (r.over ? ' ' + W('وما زاد على 120 يوما خارج مدة الإجازة المرضية في النظام.', 'Beyond 120 days is outside the sick leave the law gives.') : '') }, tool('tsick', 'حاسبة الإجازة المرضية', 'Sick leave calculator')); }
    if (kind === 'vat' && /(^| )(ال)?ضريبه (كانت |طلعت |قيمتها |مبلغها )?\d/.test(n) && /(اصل|كم (المبلغ )?قبل|المبلغ الاصلي|كم المبلغ|كم الفاتوره|الاساس)/.test(n)) { const v = s.guess || s.rest[0] || s.wage, b = r2(v / 0.15);
      return Object.assign({ title: ['المبلغ من قيمة الضريبة', 'The amount from the VAT'], ref: W('هيئة الزكاة والضريبة والجمارك (zatca.gov.sa)', 'ZATCA (zatca.gov.sa)'), text: F('إذا كانت الضريبة 15% هي {0} ريال فالمبلغ قبلها {1} ريال ({0} ÷ 0.15)، والإجمالي {2} ريال.', 'If the 15% VAT is SAR {0}, the amount before it is SAR {1} ({0} ÷ 0.15) and the total SAR {2}.', M(v), M(b), M(r2(b + v))) }, tool('tvat', 'حاسبة الضريبة', 'VAT calculator')); }
    if (kind === 'vat') { const a = s.guess || s.rest[0] || s.wage, inc = (/(شامل|شامله|includ|inclusive)/.test(n) || (/مع الضريبه/.test(n) && !/(قبل (ال)?ضريبه|(المجموع|الاجمالي|كم( \S+)?) مع الضريبه)/.test(n))) && !/(غير شامل|exclud)/.test(n), r = SUM.vat(a, inc);
      return Object.assign({ title: ['ضريبة القيمة المضافة 15%', 'VAT 15%'], ref: W('هيئة الزكاة والضريبة والجمارك (zatca.gov.sa)', 'ZATCA (zatca.gov.sa)'), text: F('قبل الضريبة {0} ريال، والضريبة 15% {1} ريال، والإجمالي {2} ريال.', 'Before VAT SAR {0}, VAT 15% SAR {1}, total SAR {2}.', M(r.net), M(r.v), M(r.t)) + (inc ? '' : ' ' + W('اعتبرت المبلغ قبل الضريبة؛ إن كان شاملا لها فاكتب «شامل».', 'I took the amount as before VAT; if it includes VAT, type «inclusive».')) }, tool('tvat', 'حاسبة الضريبة', 'VAT calculator')); }
    if (kind === 'nit') return Object.assign({ title: ['نسبة السعوديين', 'Share of Saudis'], text: F('{0} سعوديين من {1} موظفين = {2}%، إذا كان أجر كل سعودي (الأساسي والسكن) 4,000 ريال فأكثر. ومن 3,000 إلى أقل من 4,000 يحتسب نصف موظف، ومن 25 أبريل 2027 يصبح الحد 5,000. والتصنيف الفعلي ما تعرضه منصة قوى.', '{0} Saudis out of {1} staff = {2}%, if each Saudi\'s wage (basic and housing) is SAR 4,000 or more. From 3,000 to under 4,000 counts as half, and from 25 April 2027 the threshold is 5,000. The actual band is what Qiwa shows.', s.saudis, s.people, r2(s.saudis / s.people * 100)), ref: W('القراران الوزاريان 61706 و88444 (hrsd.gov.sa)', 'Ministerial decisions 61706 and 88444 (hrsd.gov.sa)') }, tool('tnit', 'حاسبة نطاقات', 'Nitaqat calculator'));
    if (kind === 'prob') { const d = s.days || (s.months ? Math.round(s.months * 30) : 0); if (!d) return need('days', 'كم مدة التجربة المكتوبة في العقد؟', 'How long is the probation written in the contract?', [W('90 يوما', '90 days'), W('180 يوما', '180 days')]);
      return Object.assign({ title: ['نهاية فترة التجربة', 'End of probation'], law: 53, text: F('تجربة {0} يوم من {1} تنتهي في {2}. ولا تحسب منها إجازات العيدين واليوم الوطني ويوم التأسيس والإجازة المرضية، فتمد بقدرها، ولا تزيد مدتها على 180 يوما (المادة 53).', 'A probation of {0} days from {1} ends on {2}. The Eid holidays, National Day, Founding Day and sick leave do not count and extend it; it may not exceed 180 days (Article 53).', Math.min(d, 180), s.date, SUM.probation(s.date, d)) }, tool('tprob', 'حاسبة التجربة', 'Probation calculator')); }
    if (kind === 'loan') return Object.assign({ title: ['حسم السلفة من الراتب', 'Deducting a loan'], law: 92, text: F('أقصى ما يحسم شهريا لاسترداد سلفة من راتب {0} ريال: {1} ريال (10% من الأجر، المادة 92)، ومجموع كل الحسومات لا يتجاوز نصف الأجر: {2} ريال (المادة 93).', 'The most that may be deducted each month for a loan on SAR {0}: SAR {1} (10% of the wage, Article 92); all deductions together may not exceed half the wage: SAR {2} (Article 93).', M(w), M(r2(w * 0.1)), M(r2(w / 2))) }, tool('tded', 'حاسبة الحسم', 'Deductions calculator'));
    if (kind === 'annual') return Object.assign({ title: ['الإجازة السنوية', 'Annual leave'], law: 109, text: s.years >= 5 ? F('بعد خدمة {0} تستحق 30 يوما في السنة على الأقل، لأنك أكملت خمس سنوات متصلة عند صاحب العمل نفسه، وقبلها 21 يوما (المادة 109).', 'After {0} of service you are due at least 30 days a year, having completed five continuous years with the same employer; before that it is 21 (Article 109).', svc) : F('في خدمة {0} تستحق 21 يوما في السنة على الأقل، وتصبح 30 يوما بعد إكمال خمس سنوات متصلة عند صاحب العمل نفسه (المادة 109).', 'With {0} of service you are due at least 21 days a year; it becomes 30 after five continuous years with the same employer (Article 109).', svc) }, tool('tleave', 'حاسبة الإجازة', 'Leave calculator'));
    return null;
  }
  // ---- the published plans (pages/pricing.html and migration 0242: keep the three in step); q = by quote, no published price (the owner, 28 Dec 2026) ----
  const PLANS = [{ k: /(^| )و?(ال)?اساس( |$)|asas/, n: ['أساس', 'Asas'], p: 699, inc: 20, x: 15, max: 50, m: ['الموارد البشرية والرواتب، والمالية والمحاسبة، ومكاتب المحاماة الشريكة', 'HR and payroll, finance and accounting, partner law firms'] },
    { k: /(^| )و?نمو( |$)|numow/, n: ['نمو', 'Numow'], p: 1299, inc: 50, x: 12, max: 150, m: ['أساس + المبيعات والفوترة الإلكترونية ونقاط البيع، والمشتريات، والمخزون، وتقنية المعلومات', 'Asas + sales, e-invoicing and POS, purchasing, inventory and IT'] },
    { k: /(^| )و?رياده( |$)|riyada/, n: ['ريادة', 'Riyada'], p: 2499, inc: 150, x: 10, max: 500, m: ['نمو + المشاريع والشؤون القانونية ومسارات الاعتماد المتقدمة ومجلس الإدارة والحوكمة والتدقيق، مع التقارير والتوقعات والفروع', 'Numow + projects, legal affairs, advanced approvals, the board, governance and audit, with reports, forecasts and branches'] },
    { k: /(^| )و?(ال)?موسسات( |$)|enterprise/, n: ['مؤسسات', 'Enterprise'], q: 1, max: 1e9, m: ['ريادة + جدول الصلاحيات والخطة الاستراتيجية ومكافآت المجلس ومجموعات الشركات واتفاقية مستوى خدمة', 'Riyada + the authority matrix, the strategic plan, board remuneration, groups of companies and an SLA'] }];
  // where each department starts, for «which plan has stock?»
  const MODP = [[3, /(جدول (ال)?صلاحيات|استراتيج|مكافات المجلس|مجموعه (ال)?(شركات|منشات)|القوايم الموحده|authority matrix|strategic plan)/], [2, /(مشاريع|مشروع|مقاولات|مستخلص|قانوني|قضايا|مجلس (ال)?اداره|فروع|سوات|تنبوي|project|contracting|legal|board|branches)/], [1, /(مبيعات|فوتره|فاتوره|فواتير|نقاط (ال)?بيع|نقطه (ال)?بيع|كاشير|مخزون|مستودع|مشتريات|تقنيه|عملاء|sales|invoic|pos|stock|inventory|purchas)/], [0, /(رواتب|موارد|حضور|محاسبه|ماليه|اجازات|payroll|hr|accounting|attendance)/]];
  const Q_PRICE = /(ارخص|اغلي|سعر|اسعار|السعر|الاسعار|بكم|تكلف|يكلف|كم الاشتراك|قيمه الاشتراك|كم السنويه|كم الشهريه|price|pricing|cost|how much)/;
  // a price question holds nothing but price words, plan names, Waad and a headcount: «كم سعر الذهب» is not one
  const P_WORDS = /^(كم|سعر|اسعار|السعر|الاسعار|سعركم|اسعاركم|سعره|بكم|تكلفه|التكلفه|تكلف|يكلف|يكلفني|قيمه|اشتراك|الاشتراك|اشتراككم|باقه|الباقه|باقات|الباقات|باقتكم|باقاتكم|اساس|الاساس|نمو|رياده|موسسات|الموسسات|وعد|النظام|نظام|نظامكم|البرنامج|برنامجكم|عندكم|حق|حقكم|سنوي|السنوي|سنويا|شهري|الشهري|شهريا|بالسنه|بالشهر|السنه|الشهر|في|ابي|ابغي|اعرف|هو|هي|ايش|وش|ما|لو|سمحت|ارخص|اغلي|واحد|ادفع|بدفع|ندفع|موظف|موظفين|عامل|عمال|شخص|عندي|عندنا|شركه|شركتي|فيها|لشركه|منشاه|منشاتي|وانا|طيب|و|او|مع|على|علي|من|price|prices|pricing|cost|how|much|is|are|the|it|does|do|you|your|waad|system|plan|plans|subscription|for|of|a|per|month|year|monthly|yearly|asas|numow|riyada|enterprise|employees?|staff|people|we|have|i|what|to|pay|with|company|\d+)$/;
  const onlyPrice = n => n.split(' ').every(w => P_WORDS.test(w));
  function price(q, E, site) {
    const n = norm(q), { W, T, SAR } = E, named = PLANS.filter(p => p.k.test(n)), s = slots(q);
    const page = { link: 'pricing.html', linkLabel: W('صفحة الأسعار', 'Pricing page') }, num = s.people || (/^\D*\d+\D*$/.test(n) && site && Q_PRICE.test(n) && onlyPrice(n) && s.rest[0]) || 0;
    const term = W('الأسعار شاملة الضريبة. كل اشتراك سنوي: تدفعه مرة واحدة بسعر 10 أشهر (وفّر شهرين) أو شهريا لمدة 12 شهرا، وكل الباقات تبدأ بتجربة مجانية 14 يوما لا تنتهي قبل أول مسير رواتب معتمد (حتى 21 يوما إضافية)، ثم 7 أيام لتقرر. وإذا رُفض ملف حماية الأجور بسبب خطأ من وعد فالشهر التالي مجاني.', 'Prices include VAT. Every subscription is yearly: pay once at the price of 10 months (save 2 months) or monthly for 12 months, and every plan starts with a free 14-day trial that does not end before your first approved payroll (up to 21 more days), then 7 days to decide. If a wage protection file is rejected because of an error by Waad, the next month is free.');
    const quote = p => T(p.n) + ': ' + W('بعرض سعر حسب عدد الموظفين والشركات وما تحتاجه، بلا حد للموظفين', 'by quote for your headcount, companies and needs, with no limit on employees');
    const ask = site ? { link: 'request.html?t=quote', linkLabel: W('اطلب عرض سعر', 'Ask for a quote') } : page;
    if (s.saudis != null || s.wage) return null;
    if (/(باقه|باقات|الباقه|plan)/.test(n) && !num && !/(كيف|زاد|تجاوز|الغي|تاخر)/.test(n)) { const m = MODP.find(x => x[1].test(n.replace(/(^| )(ال)?باق[^ ]*/g, ' '))); if (m && !(named.length && /(فرق|difference)/.test(n))) { const p = PLANS[m[0]];
      return Object.assign({ price: 1, title: W('الباقة المناسبة', 'The plan you need'), text: W('ما ذكرته يبدأ من باقة «' + T(p.n) + '» وما فوقها.', 'What you named starts with the ' + T(p.n) + ' plan.') + (named.length && !named.includes(p) && PLANS.indexOf(named[0]) < m[0] ? ' ' + W('وليس في «' + T(named[0].n) + '».', 'It is not in ' + T(named[0].n) + '.') : ''), list: [p.q ? quote(p) + '. ' + T(p.m) : T(p.n) + ': ' + SAR(p.p) + W(' شهريا لمدة 12 شهرا أو ', ' a month for 12 months or ') + SAR(p.p * 10) + W(' مرة واحدة للسنة، تشمل ', ' once for the year, includes ') + p.inc + W(' موظفا. ', ' employees. ') + T(p.m)] }, p.q ? ask : page); } }
    if (num && (Q_PRICE.test(n) || /(ادفع|ندفع|اشتراك|باقه|يطلع|بالشهر|بالسنه|pay|plan)/.test(n) || (site && onlyPrice(n)))) {
      const fit = PLANS.filter(p => num <= p.max), nm = fit.filter(p => named.includes(p)), ok = nm.length ? nm : fit, small = named.filter(p => num > p.max);   // a plan too small for the headcount: the ones that fit
      if (ok.every(p => p.q)) return Object.assign({ price: 1, title: W('باقة «مؤسسات» لـ ' + num + ' موظفا', 'The Enterprise plan for ' + num + ' employees'), text: small.map(p => W('باقة «' + T(p.n) + '» حتى ' + p.max + ' موظفا، فلا تكفي ' + num + '. ', 'The ' + T(p.n) + ' plan goes up to ' + p.max + ' employees, so it does not fit ' + num + '. ')).join('') + W('نجهز لك عرض سعر حسب احتياجك، ونتواصل معك خلال يوم عمل. وكل اشتراك سنوي، تدفعه مرة واحدة أو شهريا.', 'We prepare a quote for your needs and contact you within one business day. Every subscription is yearly, paid once or monthly.'), list: ok.map(p => quote(p) + ' (' + T(p.m) + ')') }, ask);
      return Object.assign({ price: 1, title: W('سعر الاشتراك السنوي لـ ' + num + ' موظفا', 'Yearly subscription price for ' + num + ' employees'), text: small.map(p => W('باقة «' + T(p.n) + '» حتى ' + p.max + ' موظفا، فلا تكفي ' + num + '. ', 'The ' + T(p.n) + ' plan goes up to ' + p.max + ' employees, so it does not fit ' + num + '. ')).join('') + term,
        list: ok.map(p => { if (p.q) return quote(p) + ' (' + T(p.m) + ')'; const m = p.p + Math.max(0, num - p.inc) * p.x; return T(p.n) + ': ' + SAR(m * 10) + W(' مرة واحدة للسنة، أو ', ' once for the year, or ') + SAR(m) + W(' شهريا لمدة 12 شهرا', ' a month for 12 months') + ' (' + T(p.m) + ')'; }) }, page); }
    const row = p => p.q ? quote(p) : T(p.n) + ': ' + SAR(p.p) + W(' شهريا لمدة 12 شهرا', ' a month for 12 months') + W('، أو ', ', or ') + SAR(p.p * 10) + W(' مرة واحدة للسنة، تشمل ', ' once for the year, includes ') + p.inc + W(' موظفا، وكل موظف إضافي ', ' employees, each extra one ') + SAR(p.x) + W(' شهريا', ' a month') + ' (' + (p.max >= 1e9 ? W('بلا حد', 'no limit') : W('حتى ', 'up to ') + p.max) + ')';
    if (named.length && (Q_PRICE.test(n) || /(باقه|باقات|الباقه|plan|الفرق|فرق|مميزات|وش في|فيها|تشمل|difference)/.test(n) || onlyPrice(n)))
      return Object.assign({ price: 1, title: named.length === 1 ? W('باقة «' + T(named[0].n) + '»', 'The ' + T(named[0].n) + ' plan') : W('الفرق بين الباقات', 'The plans compared'), list: named.map(p => row(p) + '. ' + W('فيها: ', 'It has: ') + T(p.m)), text: named.every(p => p.q) ? '' : W('الأسعار شاملة الضريبة.', 'Prices include VAT.') }, named.every(p => p.q) ? ask : page);
    if (Q_PRICE.test(n) && onlyPrice(n) || /^(ال)?(باقات|باقاتكم|الباقات|اسعار|اسعاركم|plans|pricing|price)$/.test(n))
      return Object.assign({ price: 1, title: W('الباقات والأسعار', 'Plans and prices'), list: PLANS.map(row),
        text: W('شاملة الضريبة. كل اشتراك سنوي: ادفعه مرة واحدة بسعر 10 أشهر (وفّر شهرين) أو شهريا لمدة 12 شهرا. اكتب عدد موظفيك (مثل: 40 موظف) وأحسب لك السعر.', 'VAT included. Every subscription is yearly: pay once at the price of 10 months (save 2 months) or monthly for 12 months. Type your headcount (e.g. 40 employees) and I will work out the price.') }, page);
    return null;
  }
  // ---- outside: things Waad has nothing on. He says what he covers, and never offers something near as if it were the answer ----
  const OUT = /(صاحب (ال)?(شقه|بيت|عماره) رافع|رافع علي الايجار|رخصه (ال)?سواقه|(احجز|حجز) (طياره|تذكره|فندق)|للايجار بحي|فيلا للايجار|المسافه بين|اسم لبنتي|اسم لولدي|اسم لبيبي|راسي يعور|يعورني|بلوت|مونتاج|فسخت خطوبتي|رسوم الحج|تامين سيارتي|سيارتي الخاصه|احجز رحله|طقس|درجه الحراره|مطر|مباراه|مباريات|الدوري|كوره|كره القدم|كبسه|(^| )طبخ|طبخه|شاورما|الذهب|بيتكوين|عملات رقميه|سعر الدولار|سعر اليورو|سعر صرف|سهم (ارامكو|سابك)|سعر سهم|سعر السهم|الاسهم|تداول|قصيده|نكته|اغنيه|فيلم|مسلسل|رييس (امريكا|الدوله|الجمهور)|عاصمه|(اوقات|وقت|مواقيت) (ال)?صلاه|صداع|علاج ال|دواء|رخصه قياده|رخصه القياده|قطع الاشاره|نتايج القدرات|القدرات|حساب المواطن|تجديد (ال)?جواز|اجدد جواز|حلمي|اطلق زوجتي|كابتشينو|cappuccino|ساهر|مخالفه (سرعه|مرور)|سيار.*المكينه|الشكمان|حلم |حلمت|تفسير حلم|منام|(ارباح|ربح|مبيعات|راتب|رواتب|سهم|موظفين).*(ارامكو|سابك|الراجحي|(^| )stc)|(مبيعات|ارباح|ربح).*(منافس|جنبنا|اللي جنبي)|قضيتي.*(متي|بكم|رقم|القاضي|اربح)|بيحكم|انحف|تنحيف|ر[ي]?جيم|(اصلح|تصليح) (مكيف|السياره|سيارتي)|مولف (كتاب|روايه)|القمر|قطوه|(^| )قطه|قطتي|كلبي|اجازه (ال)?(مدارس|دراسه|ترم)|اجازه نهايه الترم|سعر تذكره|تذكره (ال)?طيران (ل|الي|من)|تذكره طيران ارخص|افرمل|طليقتي|طلاق|حضانه العيال|حضانه عيالي|كاس العالم|world cup|جوال اشتريه|رحله طيران|تذكره طيران ل|للفرنسي|ترجم لي|منافسي|منافسين|قيود افضل|شركه (قيود|دفتره|جسر|مسار)|رواتب شركه|(اكسب|افوز|اربح) (ال)?(قضيه|دعوي)|weather|football|recipe for|capital of|president of|joke|poem|movie|bitcoin|gold price|stock price)/;
  // a question of the domain that only shares a word with those («مندوب المبيعات… عند منافس» in a contract)
  const isOut = n => OUT.test(n) && !/(اضيف|عمله|فاتوره|ربحيه|رخصه العمل|عقد|contract|المهني|للعمال)/.test(n);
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
    const n = norm(q), s = slots(q);
    if (!C || !C.q) return { q };
    const any = ['wage', 'basic', 'housing', 'years', 'months', 'days', 'hours'].some(k => s[k] != null) || s.guess != null, few = n.split(' ').length;
    const merge = more => { const o = Object.assign({}, C.slots); ['wage', 'basic', 'housing', 'transport', 'years', 'months', 'days', 'hours', 'date', 'neu', 'exp'].forEach(k => { if (s[k] != null) o[k] = s[k]; }); if (s.wage != null || s.guess != null) { delete o.basic; delete o.housing; delete o.guess; o.wage = s.wage || s.guess; if (s.basic != null) o.basic = s.basic; } if (s.years != null && s.months == null) delete o.months; return { q, calc: C.calc, slots: Object.assign(o, more, { rest: [] }), n: C.n + ' ' + n }; };
    const own = sumKind(n, s);   // a question that is a sum by itself starts afresh
    if (own === 'injp') return { q };
    // the second question belongs to the topic before it when that topic knows it (kb/rasheed.py FOLLOW)
    const M_ = typeof AKM !== 'undefined' ? AKM : typeof window !== 'undefined' ? window.AKM : null, nx = M_ && M_.n && M_.n[C.id || C.calc];
    if (nx && few <= 12) { const x = nx.find(y => y[2] && new RegExp(y[0]).test(n)); if (x) return { q: x[1] }; }
    if (nx && (few <= 3 || (LEAD.test(n) && few <= 9)) && s.guess == null && s.wage == null) { const x = nx.find(y => new RegExp(y[0]).test(n)); if (x) return { q: x[1] }; }
    if (C.ask === 'first' && C.calc && few <= 9 && (s.neu != null || s.exp === 1)) return merge();
    if (C.ask && C.calc && few <= 7 && !own) { if (any) return merge(); const v = s.rest[0]; if (v != null && few <= 3) return merge({ [C.ask]: v }); if (/^سنتان$/.test(n)) return merge({ years: 2 }); }
    if (C.price && s.people && few <= 7 && !own && !Q_PRICE.test(n) && !/(ادفع|اشتراك|باقه|تكلفه|pay|plan)/.test(n)) return { q: C.fam + ' ' + s.people + ' موظف' };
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
  const ARZ = {}; 'astaqelt:استقلت esta2elt:استقلت astaqalt:استقلت estaqalt:استقلت ba3d:بعد snin:سنين sneen:سنين sana:سنه shahar:شهر shahr:شهر ratbi:راتبي ratebi:راتبي rateb:راتب ratib:راتب mokafaa:المكافاه mokafa2a:المكافاه mukafaa:المكافاه agaddem:اقدم agadem:اقدم aqaddem:اقدم agdr:اقدر agder:اقدر eta3leg:يعلق ajaza:اجازه ejaza:اجازه ejazah:اجازه ijaza:اجازه ejazat:اجازه altajroba:التجربه tajroba:تجربه aqsa:اقصي moddat:مده modat:مده nesbat:نسبه nisbat:نسبه se3r:سعر s3r:سعر jded:جديد jadid:جديد jdeed:جديد 3ard:عرض 3agd:عقد 3aqd:عقد fatora:فاتوره fatoora:فاتوره shno:شنو shlon:شلون mowazaf:موظف mowazzaf:موظف mwazaf:موظف muwazaf:موظف 3andy:عندي 3andi:عندي 3ndi:عندي shahri:شهري shahry:شهري se3r:سعر agazet:اجازه agaza:اجازه agazah:اجازه zawag:زواج zawaj:زواج alzawaj:الزواج ezay:كيف ezzay:كيف izay:كيف a2addem:اقدم a2adem:اقدم a7jez:احجز ahjez:احجز tayara:طياره dubai:دبي shlon:شلون chlon:شلون aqdar:اقدر agdar:اقدر 7ag:حق 7agi:حقي shift:ورديه yom:يوم youm:يوم ayam:ايام kam:كم km:كم kaif:كيف kif:كيف kef:كيف keef:كيف wen:وين wain:وين ween:وين fen:وين abi:ابي abgha:ابي abga:ابي abghi:ابي abe:ابي ana:انا la:لا law:لو lw:لو eza:اذا itha:اذا idha:اذا hal:هل ya3ni:يعني yani:يعني mta:متي meta:متي mata:متي ay:اي wesh:وش wsh:وش esh:وش eish:وش fe:في fi:في min:من men:من 3la:علي ala:علي 3ala:علي ma:ما mafi:مافي aw:او wala:ولا bas:بس li:لي'.split(' ').forEach(x => { const [a, b] = x.split(':'); ARZ[a] = b; });
  const soft = b => b.replace(/ص/g, 'س').replace(/ط/g, 'ت').replace(/ض/g, 'د').replace(/ظ|ذ/g, 'ز').replace(/ث/g, 'ت');
  function arz(docs, q) { if (/[^\x00-\x7f]/.test(q)) return q; const V = vocab(docs), w = norm(q).split(' ');
    if (!V.sk) { V.sk = new Map(); V.v.forEach((c, k) => { if (c < 3) return; const b = soft(bones(k)); if (b.length < 2) return; const o = V.sk.get(b) || V.sk.set(b, []).get(b); o.push([k, c]); }); V.en = new Set(); docs.forEach(d => (norm((d.t || '') + ' ' + (d.x || '')).match(/(?:^| )[a-z]{2,}(?= |$)/g) || []).forEach(x => V.en.add(x.trim()))); }
    // of the words with these consonants the one whose vowels fit («ejaza» = اجازه, not يجوز), then the commonest
    const pick = (b, x) => { const l = V.sk.get(b); if (!l) return null; const f = k => (/^[aei]/.test(x) === /^(ال)?[اع]/.test(k) ? 2 : 0) + (/(a|ah|eh|at)$/.test(x) === /[ها]$/.test(k) ? 1.5 : 0) + (/(i|y)$/.test(x) === /ي$/.test(k) ? 1 : 0) + (/^(al|el)/.test(x) && /^ال/.test(k) ? 1 : 0) + (/w/.test(x) === /و/.test(k) ? 1 : 0) + (/a[^aeiou]?$|aa|a[a-z]$/.test(x) && /ا.?$/.test(k) ? 1 : 0) - (/(ها|هم|ته|تها)$/.test(k) ? 1.5 : 0) - Math.abs(k.replace(/^ال/, '').length - x.replace(/^(al|el)/, '').replace(/[aeiou]+/g, 'a').length) * 0.2; return l.map(([k, c]) => [k, f(k) + Math.log(c) * 0.35]).sort((p, q) => q[1] - p[1])[0]; };
    const own = w.filter(x => /[a-z]/.test(x) && !/^(al|el|il|lel|bel|fel|the|w)$/.test(x)); if (!own.length || own.filter(x => V.en.has(x) && !ARZ[x]).length > own.length / 2) return q;
    let hit = 0; const out = w.map(x => { if (ARZ[x]) { hit++; return ARZ[x]; } if (/^\d+$/.test(x)) return x; const l = soft(latin(x)), h = soft(latin(x.replace(/h/g, '7'))); const r = pick(l, x) || pick(h, x) || pick(l.replace(/ت$/, ''), x) || pick(h.replace(/ت$/, ''), x); if (r) { hit++; return r[0]; } return x; });
    return hit >= own.length * 0.6 ? out.filter(x => !/^(al|el|il|lel|bel|fel|w)$/.test(x)).join(' ') : q; }
  // a question typed in English (not Arabic in Latin letters): three words or more
  const english = (docs, q) => { const w = norm(q).split(' ').filter(x => /[a-z]/.test(x)); return w.length >= 3 && !/[\u0600-\u06ff]/.test(q) && arz(docs, q) === q; };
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
     { id } answer it · { ask: [ids] } «which one do you mean?» · null = nothing known. The pattern's topic gets a head start; the first
     topic answers only when it is clearly ahead of the next one, and a rule of the law must be further ahead than a screen. */
  // a question of the rule («هل يجوز»، «كم مدة»، «بالنظام»), a question of the way («كيف»، «وين القى»)
  const RULE_Q = /(^| )(هل|يجوز|يحق|نقدر|اقدر|يقدر|يقدرون|لازم|ملزم|ملزمه|الزامي|متي|كم (مده|يوم|ساعه|سنه|شهر|اقصي|اقل|اكثر|الحد|غرامه|فتره)|اقصي|الحد|عقوبه|العقوبه|عقوبته|غرامه|نظاما|بالنظام|القانون|بالقانون|قانونا|علي مين|مين يدفع|من يدفع|يدفع|يلزم|يلزمني|ممنوع|تنحسب|ينحسب|وش نسوي|وش الاجراء|له مكافاه|لها|can|must|may|is it (legal|allowed)|allowed|how (long|many|much)|when)( |$)/, WAY_Q = /(^| )(في النظام|في وعد|بوعد|اكسل|excel|كيف (احسب (مخالص|رواتب|مسير)\S*|اضيف|اسوي|اطبع|ادخل|اربط|اطلع|ارفع|اقدم|استورد|اصدر|الموظف)|وين|فين|how (do|can) i|where)( |$)/;
  const asRule = n => RULE_Q.test(n) && !WAY_Q.test(n);
  const WANT = /(^| )(ابي|ابغي|ابغا|نبي|نبغي|عايز|i want)( |$)/;   // «ابي اقدر زكاة الشركه» asks for the screen
  // a pattern's topic the second reader does not hear at all is not stated on its own: what the reader hears decides, and when he hears
  // nothing clear either, the nearest topics are offered with it
  function decide(M, r, h0, q) {
    const real = h0.filter(x => !isOutId(x.id)), top = real[0], got = (h0.find(x => same(M, x.id, r)) || {}).s || 0;
    if (!(r && r !== 'data:' && top && got < top.s * 0.35 && (/^route/.test(r) ? top.s >= 0.03 : top.s >= 0.12))) return decide1(M, r, h0, q);
    const d = decide1(M, '', h0, q); if (d && d.id && /^route/.test(r)) return d; if (d && d.id) return { ask: [d.id, r] };
    return { ask: [...new Set((d ? d.ask : real.filter(x => x.s >= top.s * 0.6).map(x => x.id)).slice(0, 3).concat(r))] };
  }
  function decide1(M, r, h0, q) {
    const n_ = norm(q || ''), rq = r !== 'data:' && !(r && /^route/.test(r) && h0.length && ((h0.find(x => same(M, x.id, r)) || {}).s || 0) >= h0[0].s * 0.6 && WANT.test(n_)) && asRule(n_), wq = WAY_Q.test(n_); if (rq || wq) { const top = (h0.find(x => (rq ? isLaw(M, x.id) : /^route/.test(x.id))) || {}).s || 0, lawR = r && /^fact/.test(r) && isLaw(M, r);
      // a rule is not answered with a screen or a company figure when a topic of the law fits; a «how do I» prefers its screen
      if (rq && (lawR || (h0.length && top >= h0[0].s * 0.5))) h0 = h0.filter(x => /^(fact|law|calc|out)/.test(x.id)); else if (wq && r && /^route/.test(r)) h0 = h0.map(x => (/^fact/.test(x.id) ? { id: x.id, s: x.s * 0.6 } : x)).sort((a, b) => b.s - a.s); }
    const data = x => /^(data|svc|price|calc):/.test(x), h = h0.filter((x, i) => !h0.slice(0, i).some(y => same(M, y.id, x.id))).map(x => ({ id: x.id, s: x.s }));
    if (wq && r && /^route/.test(r) && !(h0.length && /^route/.test(h0[0].id) && h0[0].id !== r && h0[0].s - ((h0.find(x => same(M, x.id, r)) || {}).s || 0) > 0.15)) return { id: r };
    if (r && M.u && M.u.includes(r.replace('fact:', '')) && !wq && !(h0.length && h0[0].id !== r && h0[0].s - ((h0.find(x => same(M, x.id, r)) || {}).s || 0) > 0.12)) return { id: r };   // a pattern that is right 9 times in 10
    if (r) { const b = /^route/.test(r) ? DEC.screen : r === 'data:' ? DEC.data : DEC.rule, k = h.find(x => same(M, x.id, r) || (r === 'data:' && data(x.id))); if (k) { k.s += b; k.id = r; } else h.push({ id: r, s: b }); h.sort((x, y) => y.s - x.s); }
    if (!h.length || h[0].s < DEC.low) return r ? { id: r } : null;
    // the next topic of another subject: two paragraphs of one guide or one article are no doubt about what is asked
    const kk = x => (/^law:/.test(x) ? 'm' + x.slice(4) : M.k && M.k[x.replace('fact:', '')]), kin = (a, b) => !!kk(a) && kk(a) === kk(b);
    const t = h[0], o = (r && h[0].id === r ? h.slice(1).find(x => !kin(x.id, r)) : h[1]) || { id: '', s: 0 };
    if (isOutId(t.id) && r) return t.s >= 0.15 && t.s - o.s >= DEC.law ? null : { id: r };
    if (isOutId(t.id) || (!r && isOutId(o.id) && o.s > t.s * 0.7)) return null;   // it sounds like what others asked outside the domain
    if (t.s - o.s >= (isLaw(M, t.id) || /^calc/.test(t.id) ? DEC.law : /^fact/.test(t.id) ? DEC.text : DEC.gap)) return { id: t.id };
    const l = h.filter(x => !isOutId(x.id) && x.id !== 'data:' && x.s >= t.s * 0.5).map(x => x.id).slice(0, 4);   // the pattern's own topic is always among them
    return { ask: r && r !== 'data:' && !l.includes(r) ? l.slice(0, 3).concat(r) : l };
  }
  const DEC = { data: 0.08, rule: 0.05, screen: 0.025, law: 0.03, text: 0.03, gap: 0.015, low: 0.045 };   // set on 1,800 natural questions it had not learned
  // ---- a direct answer on the law, a figure or a price is framed: what he understood, what he took from the question, the condition of the
  // question the answer does not cover (its own topic answers beside it, or he says so), and the next nearest topics in one tap ----
  // [id, its name, the question holds it, the answer covers it, the topic that answers it]
  const COND = [
    ['left', ['المدة الباقية من العقد', 'the time left on the contract'], n => /(باقي|باقيه|متبقي|بقي|remaining|left)/.test(n) && /(عقد|contract)/.test(n) && !/(رصيد|اجاز|leave)/.test(n), /(باقي|باقيه|المتبقيه|remaining|months left)/, 'unfair'],
    ['probation', ['أثناء فترة التجربة', 'during probation'], n => /(تحت التجربه|فتره التجربه|اثناء التجربه|بالتجربه|في التجربه|شهور التجربه|probation)/.test(n), /(التجربه|تجربه|probation)/, 'probation-end'],
    ['birth', ['الحمل والوضع', 'pregnancy and birth'], n => /((^| )(حامل|الحمل|الوضع|ولدت|ولاده|الولاده|امومه|الامومه)( |$)|pregnan|maternity|gave birth)/.test(n), /(الوضع|وضعها|حامل|ولاد|حمل|رضاع|مولود|maternity|birth|pregnan|nursing)/, 'lv-maternity'],
    ['sick', ['الإجازة المرضية', 'sick leave'], n => /(مرضيه|المرضيه|sick leave)/.test(n), /(مرض|sick)/, 'lv-sick'],
    ['annual', ['رصيد الإجازة السنوية', 'annual leave balance'], n => /(رصيد (ال)?اجاز|اجازاتي|الاجازه السنويه|اجازه سنويه|annual leave|unused leave)/.test(n), /(اجازته|اجازه|الاجازه|leave)/, 'lv-left'],
    ['notice', ['مهلة الإشعار', 'the notice period'], n => /((^| )(ال)?اشعار( |$)|مهله (ال)?انذار|notice)/.test(n) && !/(اشعار (دائن|مدين|داين)|بدون اشعار|دون اشعار)/.test(n), /(اشعار|مهله|notice)/, 'notice'],
    ['eos', ['مكافأة نهاية الخدمة', 'the end-of-service award'], n => /(مكافاه نهايه|نهايه (ال)?خدم|مكافاتي|المكافاه|gratuity|end of service)/.test(n), /(مكافاه|المكافاه|award)/, 'eos'],
    ['ot', ['العمل الإضافي', 'overtime'], n => /(اوفرتايم|(ال)?ساعات (ال)?اضافيه|العمل الاضافي|overtime)/.test(n), /(اضافي|اضافيه|overtime)/, 'ot'],
    ['ramadan', ['في رمضان', 'in Ramadan'], n => /(رمضان|ramadan)/.test(n), /(رمضان|ramadan)/i, 'hr-ramadan'],
    ['saned', ['ساند', 'SANED'], n => /(ساند|saned)/.test(n), /(ساند|saned)/i, 'gosi-saned'],
    ['gosi', ['التأمينات', 'GOSI'], n => /(التامينات|تامينات|gosi)/.test(n), /(تامين|gosi|contribution)/i, 'gosi'],
    ['resign', ['الاستقالة', 'resignation'], n => Q_RES.test(n) && !/(ما|لا|مو|بدون) (ابي |ابغي )?(استقال|استقيل)/.test(n), /(استقال|مستقيل|من العامل|ترك العمل|ترك العامل|انهاه العامل|الطرفين|الطرف الذي|resign|leaves|either party)/, 'eos-resign'],
    ['fired', ['الفصل من العمل', 'dismissal'], n => /(فصلوني|فصلني|يفصلني|يفصلوني|طردوني|فنشوني|انهوا? (عقدي|خدمات)|fired|dismissed|terminated)/.test(n), /(صاحب العمل|فصل|انهاء|الطرف الذي|terminat|dismiss|employer)/, 'unfair'],
    ['fixed', ['العقد محدد المدة', 'a fixed-term contract'], n => /(عقد[^ ]* (ال)?محدد|محدد المده|fixed)/.test(n) && !/(غير|مو|مب|مش|ما هو) (ال)?محدد/.test(n), { test: x => /(محدد المده|محدده المده|المده الباقيه|fixed)/.test(x.replace(/غير (ال)?محدده? المده/g, '')) }, ''],
    ['part', ['الدوام الجزئي أو المرن', 'part-time or flexible work'], n => /(دوام جزيي|بدوام جزيي|جزيي|العمل المرن|part.?time)/.test(n), /(جزيي|مرن|part.?time)/, ''],
    ['expat', ['غير سعودي', 'not a Saudi'], n => /((^| )(انا|موظف|عامل|عمال|سايق|مهندس|راتب) (اجنبي|وافد|مقيم|هندي|مصري|باكستاني|بنقالي|بنغالي|فلبيني|يمني|سوداني|سوري|اردني)( |$)|غير (ال)?سعودي|وافد|اجنبي|expat|foreign|non saudi)/.test(n), /(غير السعودي|غير سعودي|وافد|اقامه|expat|non saudi|non-saudi|foreign)/i, ''],
  ];
  const TOOK = [['guess', ['المبلغ', 'the amount'], 1], ['wage', ['الأجر', 'wage'], 1], ['basic', ['الأساسي', 'basic'], 1], ['housing', ['السكن', 'housing'], 1], ['transport', ['النقل والبدلات', 'transport and allowances'], 1], ['years', ['سنوات الخدمة', 'years of service']], ['months', ['الأشهر', 'months']], ['left', ['الأشهر الباقية من العقد', 'months left on the contract']], ['days', ['الأيام', 'days']], ['prev', ['أيام سابقة', 'earlier days']], ['hours', ['الساعات', 'hours']], ['people', ['عدد الموظفين', 'employees']], ['saudis', ['السعوديون', 'Saudis']]];
  function took(a, E) { const s0 = a.slots || {}, s = /^(vat|vatreg|wht|dep|be|gb)$/.test(a.calc || '') && s0.wage != null && s0.guess == null ? Object.assign({}, s0, { guess: s0.wage, wage: null }) : s0, n = a.asked || '', o = TOOK.filter(t => s[t[0]] != null && !(t[0] === 'guess' && (s.wage || s.basic))).map(t => E.W(t[1][0], t[1][1]) + ' ' + (t[2] ? E.M(s[t[0]]) : Math.round(s[t[0]] * 100) / 100));
    if (s.guess == null && s.rest && s.rest.length && !s.wage && !s.basic && a.calc) o.unshift(E.W('المبلغ', 'the amount') + ' ' + E.M(s.rest[0]));
    if (/^(eos|unfair|nbreak|nrest)$/.test(a.calc || '')) { if (Q_RES.test(n)) o.push(E.W('الاستقالة', 'resignation')); else if (Q_FIRE.test(n)) o.push(E.W('الإنهاء من صاحب العمل', 'ended by the employer')); }
    if (/^(gosi|net)$/.test(a.calc || '') && s.exp != null) o.push(s.exp ? E.W('غير سعودي', 'not a Saudi') : E.W('سعودي', 'Saudi'));
    if (a.calc && (s.wage || s.basic) && !/^(be|nitw|vat|wht|dep)$/.test(a.calc)) { const l = (s.rest || []).filter(v => v >= 100); if (l.length) o.push(E.W('لم أحسب', 'not counted') + ': ' + l.map(v => E.M(v)).join('، ')); }
    if (a.price) PLANS.filter(p => p.k.test(n)).forEach(p => o.push(E.T(p.n)));
    return o; }
  // the parts of «كم مهلة الاشعار وهل لي مكافاه»: each with its own question word
  const parts = n => n.split(/\s+(?=و(?:كم|هل|متي|وش|ايش|كيف|يحق|اقدر|يقدر|ينفع|لو|مين)(?: |$))|\s+(?:and|also)\s+(?=how|what|when|can|is|do)/).map(x => x.replace(/^و/, '').trim()).filter(x => x.split(' ').length >= 2);
  const isLaw = (M, id) => !!M && (/^law:/.test(id) || !!M.l && M.l.includes(id.replace(/^fact:/, '')));
  // nothing answers: the nearest topics when it sounds like his subjects, never a bare «I do not know»
  const MINE = /(عامل|عمال|موظف|راتب|رواتب|اجر |الاجر|دوام|بالشغل|عقد|اجاز|شركه|الشركه|صاحب (ال)?عمل|كفيل|تامينات|ضريب|فاتور|زكاه|مكتب العمل|ينخصم|يخصم|اصابه|استقال|مخزون|مورد|worker|employ|salary|contract|on leave|\btax|\bvat\b|gosi|\bboss\b|fired|let go|payroll|invoice)/;
  const near = (M, n, h, title, E) => { if (!M || !MINE.test(n) || isOut(n) || !h.length || (isOutId(h[0].id) && h[0].s > 0.09)) return null; const o = []; h.forEach(x => { const t = !isOutId(x.id) && /^(fact|law|route)/.test(x.id) && x.s >= 0.04 && title(x.id); if (t && o.length < 3 && !o.some(y => y.t === t)) o.push({ t, id: x.id }); });
    return o.length ? { ask: 'which', nearest: true, text: E.W('لم أجد جوابا مباشرا لهذا السؤال. أقرب المواضيع إليه:', 'I have no direct answer to this. The nearest topics:'), opts: o } : null; };
  // a wording that leads straight to a topic (LEAD)
  const lead = (M, n) => { const x = M && M.w && !isOut(n) && M.w.find(r => fits(r[0], n)); return x ? x[1] : ''; };
  // an article as a topic of its own (kb/rasheed_more.py LAWQ): our title, the official text
  const lawTopic = (docs, M, id, E) => { const t = M && M.a && M.a[id], d = t && law(docs, +id.slice(4)); return d ? Object.assign(lawCard(d, E.W), { title: [t[0] + ' · ' + (d.tt || d.t)[0], t[1] + ' · ' + (d.tt || d.t)[1]] }) : null; };
  function frame(docs, M, q, a, h, E, title) {
    if (!a || a.out || a.ask === 'which' || !(a.calc || a.price || a.id)) return a;
    const id = a.id ? 'fact:' + a.id : a.price ? 'price:all' : '', lawish = a.calc || isLaw(M, id);
    if (!lawish && !a.price && !/^(sub-|plan-|trial|old-)/.test(a.id)) return a;   // security, features and how-to say it in their own title
    const n = norm(q), top = d => docs.find(x => x.c === 'k' && x.i === d), body = norm([].concat(a.title || '', a.text || '', a.list || [], a.ref || '').join(' '));
    a.und = 1; const t = took(a, E); if (t.length) a.took = t;
    if (lawish) { const seen = [a.id], add = (d, why) => { if (!d || seen.includes(d.i) || same(M, 'fact:' + d.i, id) || (a.also || []).length > 1 || (a.calc && d.n && new RegExp('(^| )' + Math.floor(d.n) + '( |$)').test(body))) return; seen.push(d.i); const c = factCard(docs, d, E); (a.also || (a.also = [])).push({ id: d.i, title: c.title, text: c.text, ref: c.ref, lawx: c.lawx, why }); };
      const ps = parts(n); if (ps.length > 1) ps.forEach(p => { const d = fact(docs, p); if (d && isLaw(M, 'fact:' + d.i)) add(d, ''); });
      const all = () => body + ' ' + norm((a.also || []).map(x => [].concat(x.title, x.text).join(' ')).join(' '));
      COND.forEach(([k, name, asks, covers, topic]) => { if (!asks(n) || covers.test(all())) return; const near = h.slice(0, 5).map(x => top(x.id.replace('fact:', ''))).find(d => d && isLaw(M, 'fact:' + d.i) && covers.test(norm([].concat(d.tt || d.t, E.T(d.xx || d.x)).join(' '))));
        const d = near || (topic && top(topic)); if (d && (a.also || []).length < 2) add(d, E.W(name[0], name[1])); if (!covers.test(all())) (a.miss || (a.miss = [])).push(E.W(name[0], name[1])); }); }
    const own = E.T(a.title), used = [id].concat((a.also || []).map(x => 'fact:' + x.id)), l = [];
    // beside a law answer the law's topics come first
    (lawish ? h.filter(x => isLaw(M, x.id)).concat(h.filter(x => !isLaw(M, x.id))) : h).forEach(x => { if (l.length > 2 || isOutId(x.id) || !/^(fact|route|law)/.test(x.id) || used.some(u => same(M, u, x.id)) || l.some(y => same(M, y.id, x.id))) return; const t = title(x.id); if (t && t !== own && !l.some(y => y.t === t)) l.push({ t, id: x.id }); });
    if (a.miss && !a.also && !l.some(x => x.id === 'fact:contract-expat') && a.miss.includes(E.W('غير سعودي', 'not a Saudi')) && title('fact:contract-expat')) l.splice(2, 1, { t: title('fact:contract-expat'), id: 'fact:contract-expat' });
    if (l.length) { a.near = l; delete a.rel; }
    return a; }
  // the frame as HTML, the same in the system and on the website
  const lawHtml = (x, E, esc) => (x ? `<details class="aslawx"${String(x.tx).length < 420 ? ' open' : ''}><summary>${esc(E.W('نص ' + x.tt[0] + ' من نظام العمل', x.tt[1] + ' (official text, Arabic)'))}</summary><p class="aslaw" dir="rtl" lang="ar">${esc(x.tx)}</p></details>` : '');
  const headHtml = (a, E, esc) => `<div class="asund">${esc(E.W('سؤالك عن:', 'You asked about:'))} <b>${esc(E.T(a.title))}</b></div>` + (a.took ? `<div class="asref">${esc(E.W('أخذت من سؤالك:', 'Taken from your question:'))} ${esc(a.took.join(' · '))}</div>` : '');
  const tailHtml = (a, E, esc) => (a.also || []).map(x => `<div class="asalso"><div class="asund">${x.why ? esc(E.F('وعن «{0}» في سؤالك:', 'On «{0}» in your question:', x.why)) + ' ' : ''}<b>${esc(E.T(x.title))}</b></div><p>${esc(x.text)}</p>${x.ref ? `<div class="asref">${esc(E.W('المرجع: ', 'Source: ') + x.ref)}</div>` : ''}${lawHtml(x.lawx, E, esc)}</div>`).join('')
    + (a.miss ? `<p class="asmissn">${esc(E.F('ذكرت في سؤالك: {0}. هذا الجواب لا يذكر هذا الشرط.', 'You mentioned: {0}. This answer does not deal with that condition.', a.miss.join('، ')))}</p>` : '')
    + (a.near ? `<div class="asr">${esc(E.W('مو هذا سؤالك؟', 'Not your question?'))} ${a.near.map(r => `<button type="button" class="chip" data-q="${esc(r.t)}" data-t="${esc(r.id)}">${esc(r.t)}</button>`).join('')}</div>` : '');
  // the verb of a «how do I» question, kept for the next one («كيف اضيف عميل» → «طيب والمورد»)
  const howOf = n => { const m = n.match(/^(.*?(?:كيف|وين|ابي|ابغي|how (?:do i|to|can i))\s+\S+)/); return m ? m[1] : ''; };
  // the answer from the sums, the prices, the law's articles and the texts; null when it needs the screens or the search. C keeps the
  // thread of the talk for the next question
  function brain(docs, q, E, C, f) {
    const n = norm(q), s = f && f.calc ? f.slots : slots(q), kind = f && f.calc ? f.calc : sumKind(n, s), keep = o => { Object.assign(C, { q, n, calc: null, id: '', slots: {}, ask: null, fam: '', how: '', price: 0, metric: '' }, o); };
    if (isOut(n)) { keep({}); return outCard(E); }
    const spec = !(f && f.calc) && kind ? fact(docs, q) : null;   // a rule asked beside its years («على الأساسي بس ولا الكل») before the sum's own question
    if (kind) { const c = sum(kind, s, f && f.calc ? f.n : n, E); if (c && !(c.ask && !/^(unfair|gosi|net)$/.test(kind) && spec && !/^(eos|eos-resign|eos-fired|eos-death|ot|gosi|gosi-new|unfair|lv-annual|probation|probation-days|notice)$/.test(spec.i))) { keep({ calc: kind, slots: s, ask: c.ask || null, n: f && f.calc ? f.n : n, fam: { eos: 'مكافاه نهايه الخدمه', unfair: 'مكافاه نهايه الخدمه', gosi: 'التامينات', net: 'التامينات', ot: 'اجر العمل الاضافي', sick: 'اجازه', annual: 'اجازه', lvpay: 'اجازه', vat: 'ضريبه القيمه المضافه', nit: 'نطاقات', prob: 'عقد العمل' }[kind] || 'الاجر' }); if (c.law) c.lawx = law(docs, c.law); delete c.law; c.calc = kind; c.slots = s; c.asked = f && f.calc ? f.n + ' ' + n : n; return c; } }
    const two = n.match(/(?:^| )(\d{2,3})(?= ).*(?: |و)(\d{2,3})(?= |$)/), ff = fact(docs, q);
    if (!(two && ff)) { const lf = lawFind(docs, q); if (lf && !(ff && /(كم|هل|متي|وش الفرق)/.test(n) && ff.n === lf.n)) { keep({ fam: '' }); return lawCard(lf, E.W); } }
    const p = !(ff && /^(sub-|plan-|old-|trial)/.test(ff.i) && !s.people && !(ff.i === 'plan-what' && Q_PRICE.test(n))) && price(q, E, !E.app); if (p) { p.slots = slots(q); p.asked = n; const pl = PLANS.find(x => x.k.test(n)); keep({ price: 1, fam: 'سعر باقه ' + (pl ? norm(pl.n[0]) : '') }); return p; }
    if (ff) { const c = factCard(docs, ff, E), k = { 'eos-resign': 'eos', eos: 'eos', 'eos-fired': 'eos', gosi: 'gosi', ot: 'ot' }[ff.i];
      keep({ fam: norm(ff.f || ''), id: ff.i });
      if (k && /(كم|احسب|how much)/.test(n) && /(لي|لنا|علي|مني|خدمتي|مكافاتي|خدمتي|حقتي|حقي|راتبي|يطلع|يطلعلي|اخذ|يعطوني|يخصم|ينخصم|my|i get|me)( |$)|يطلعلي/.test(n) && !/(نسبه|كيف|(^| )متي)/.test(n)) { const a = sum(k, Object.assign({}, s, { guess: null, wage: null, basic: null }), n, E); if (a && a.ask) { c.ask = a.ask; c.opts = a.opts; c.text += ' ' + E.W('أحسبها لك: ', 'I can work it out: ') + a.text; Object.assign(C, { calc: k, slots: s, ask: a.ask, n }); } }
      return c; }
    return null;
  }
  return { near, lead, lawTopic, norm, tokens, stem, index, search, has, expand, docText, lawFind, lawCard, lawCited, slots, SUM, PLANS, price, fact, fits, factCard, sum, sumKind, fix, follow, howOf, brain, outCard, isOut, say, arz, english, cnt, same, decide, frame, asRule, headHtml, tailHtml, lawHtml, DEC, topics, feats, slot, B64, SURE: nq => (nq >= 5 ? 0.72 : nq >= 3 ? 0.8 : 0.9) };
})();
