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
    'the a an is are was be to of for how what do does i my me we our you your can in on at with please and or it this that long much many get').split(' '));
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
    const k1 = 1.4, b = 0.7, res = [];
    ix.tf.forEach((m, i) => { let s = 0, hit = 0;
      qt.forEach((w, t) => { const f = m.get(t); if (!f) return; hit += w; const idf = Math.log(1 + (ix.n - ix.df.get(t) + 0.5) / (ix.df.get(t) + 0.5));
        s += w * idf * (f * (k1 + 1)) / (f + k1 * (1 - b + b * ix.len[i] / ix.avg)); });
      let kh = 0; if (ix.kw) qt.forEach((w, t) => { if (w === 1 && ix.kw[i].has(t)) kh++; });
      // cov: the share of the question's own words (not their related words) that this document has — Rasheed answers only when
      // most of the question is there (owner 2026-12-14: «اي شي مايعرفه مايجاوب عليه»)
      const base = [...qt].filter(([, v]) => v === 1), cov = base.length ? base.filter(([t]) => m.has(t)).length / base.length : 0;
      if (s > 0) res.push({ d: ix.docs[i], s: s * (0.6 + 0.4 * Math.min(1, hit / [...qt.values()].filter(v => v === 1).length)) * (1 + 0.3 * kh), cov }); });
    return res.sort((a, b) => b.s - a.s).slice(0, n);
  }
  const has = (q, re) => re.test(norm(q));
  // ---- the Labor Law (documents c:'l', site/kb/labor_law.json from the Bureau of Experts' official text) ----
  const docText = d => d.c === 'l' ? [(d.tx || '') + ' ' + (d.nt || []).join(' '), ''] : d.x;   // search text of a document
  const ord = s => ' ' + norm(s).replace(/ين(?= |$)/g, 'ون') + ' ';   // «السابعة والسبعين» = «السابعة والسبعون»
  // an article asked for by number or by name: «المادة 77», «ماده ٧٧», «المادة السابعة والسبعون», «article 77»
  function lawFind(docs, q) {
    const n = norm(q), law = docs.filter(d => d.c === 'l'); if (!law.length) return null;
    const m = n.match(/(?:ماده|مواد|article|art)\s*(\d{1,3})(?!\d)/) || n.match(/(?:^|\s)(\d{1,3})\s*(?:من\s*)?نظام العمل/);
    if (m) return law.find(d => d.n === +m[1]) || { c: 'l', none: +m[1], u: law[0].u };
    if (!/ماده/.test(n)) return null;
    const qo = ord(q); let best = null;
    law.forEach(d => { const k = ord((d.tt || d.t)[0] || d.t).trim(); if (qo.includes(' ' + k + ' ') && (!best || k.length > best.k.length)) best = { d, k }; });
    return best ? best.d : null;
  }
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
      partial: W('عُدّلت هذه المادة جزئيا: هذا نصها الأصلي، وبعده التعديل كما نُشر.', 'This article was amended in part: its original text, then the amendment as published.') }[d.st] || '';
    return { title: [(d.tt || d.t)[0] + ' · نظام العمل', 'Labor Law · Article ' + d.n], text: d.tx || (d.st === 'repealed' ? last : ''), law: true,
      note: note + W('', ' Official text, in Arabic.'), list: d.st === 'partial' ? nt : null,
      ref: W('نظام العمل الصادر بالمرسوم الملكي (م/51) وتاريخ 1426/8/23هـ، النص الرسمي في هيئة الخبراء بمجلس الوزراء', 'Saudi Labor Law, Royal Decree M/51 of 23/8/1426H, official text from the Bureau of Experts at the Council of Ministers'),
      link: d.u, linkLabel: W('النص الرسمي', 'Official text'), rel: d.st === 'merged' && d.into ? d.into : null };
  }
  // a guide paragraph that cites an article («(المادة 117)»): that article, to show its official text with the answer
  function lawCited(docs, d) {
    const src = [].concat(d.xx || d.x || []).join(' ') + ' ' + (d.r || ''), m = src.match(/الماد[ةه]\s*\(?(\d{1,3})(?!\d)/);
    return m ? docs.find(x => x.c === 'l' && x.n === +m[1] && x.tx) || null : null;
  }
  // the questions HR asks most → the article that answers them (numbers as cited in Waad's guides, checked against the
  // official text). Order matters: the more specific question first. Tested on the normalised question (ة→ه, أ→ا, ى→ي).
  const TOPICS = [
    [/(مكافا|نهايه الخدمه|نهايه خدمه|end of service|gratuity)/, /(استقال|استقيل|resign)/, 85],
    [/(مكافا|نهايه الخدمه|نهايه خدمه|end of service|gratuity|فصل|فسخ|طرد|dismiss|fire)/, /(بدون|دون|حرمان|يحرم|لا يستحق|without)/, 80],
    [/(ترك العمل|انقطع عن العمل|غاب|غياب|absent)/, /(بدون|دون|اشعار|عذر|without)/, 80],
    [/(مكافا|نهايه الخدمه|نهايه خدمه|end of service|gratuity)/, null, 84],
    [/(فصل تعسفي|سبب غير مشروع|غير مشروع|unfair|تعويض)/, /(فصل|انهاء|انهي|فسخ|عقد|dismiss|terminat|تعسفي|مشروع)/, 77],
    [/(لم يلتزم|ما التزم|عدم الالتزام|لم يراع|بدون اشعار|دون اشعار)/, /(اشعار|مهله|notice)/, 76],
    [/(اشعار|مهله|انذار بالانهاء|notice period|notice)/, null, 75],
    [/(فتره التجربه|مده التجربه|تحت التجربه|فتره تجربه|مده تجربه|probation)/, null, 53],
    [/(مولود|ولد له|رزق ب|paternity|new baby)/, null, 113],
    [/(وضع|ولاده|امومه|maternity)/, /(اجاز|leave|مده|كم)/, 151],
    [/(زواج|تزوج|عرس|وفاه|توفي|عزاء|marriage|bereavement)/, null, 113],
    [/(حج|hajj)/, null, 114],
    [/(امتحان|اختبار|exam)/, /(اجاز|leave)/, 115],
    [/(مرضيه|مرضي|sick)/, null, 117],
    [/(بدون اجر|بدون راتب|unpaid)/, /(اجاز|leave)/, 116],
    [/(سنويه|annual)/, /(اجاز|leave)/, 109],
    [/(اضافي|اوفر تايم|اوفرتايم|overtime)/, null, 107],
    [/(رمضان|ramadan)/, null, 98],
    [/(ساعات العمل|عدد الساعات|ساعات الدوام|working hours)/, null, 98],
    [/(راحه اسبوعيه|الراحه الاسبوعيه|يوم الراحه|weekly rest)/, null, 104],
    [/(موعد صرف|صرف الاجر|صرف الراتب|تاخير الراتب|تاخر الراتب|wage payment|late salary)/, null, 90],
    [/(حسم|خصم|استقطاع|deduct)/, /(اجر|راتب|salary|wage)/, 92],
    [/(جزاء|جزاءات|عقوبه تاديبيه|penalt|disciplin)/, null, 66],
  ];
  const lawTopic = q => { const n = norm(q); const t = TOPICS.find(([a, b]) => a.test(n) && (!b || b.test(n))); return t ? t[2] : null; };
  // the answer for a topic: the guide paragraph that cites the article and fits the question best, else the article itself
  function lawAnswer(ix, q) {
    const n = lawTopic(q); if (!n) return null;
    const law = ix.docs.find(d => d.c === 'l' && d.n === n); if (!law) return null;
    const c = search(ix, q, 30).filter(h => (h.d.c === 'a' || h.d.c === 'g') && (lawCited(ix.docs, h.d) || {}).n === n);
    if (!c.length) return { law, guide: null };
    // paragraphs of the same guide that fit almost as well: the earlier one states the rule, the later ones its details
    const head = d => String((d.tt || [d.t])[0]).split(' · ')[0], top = c[0];
    const near = c.filter(h => head(h.d) === head(top.d) && h.s >= top.s * 0.75).sort((a, b) => ix.docs.indexOf(a.d) - ix.docs.indexOf(b.d));
    return { law, guide: (near[0] || top).d };
  }
  return { norm, tokens, stem, index, search, has, expand, docText, lawFind, lawCard, lawCited, lawTopic, lawAnswer };
})();
