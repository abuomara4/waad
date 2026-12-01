'use strict';
/* ===== «تحليل السيرة الذاتية» (ATS-style, 0177): a CV is measured ONLY against the job's requirements. Pure: no screen and no database;
   the recruitment screens (talent.js) draw it, app/tests/cvmatch_test.js checks it. Everything runs on the device — no CV leaves Waad.
   Fair by design (owner's decision): name, age, gender, nationality, marital status, religion and photo never enter the score; what is
   in the CV but not asked for by the job is listed apart as «غير مرتبط بالوظيفة» and does not count; nothing is rejected automatically.
   Excluded from i18n/extract.py (no UI text). ===== */
const CVM = (() => {
  // Arabic and English made comparable: diacritics and tatweel out, hamza/alef/taa marbuta/alef maqsura unified, Arabic digits → 0-9
  const norm = s => String(s == null ? '' : s).toLowerCase().replace(/[ً-ٰٟـ]/g, '')
    .replace(/[إأآٱ]/g, 'ا').replace(/[ىیۍێ]/g, 'ي').replace(/[ةھہە]/g, 'ه').replace(/ک/g, 'ك').replace(/ؤ/g, 'و').replace(/ئ/g, 'ي')   // + Persian/Urdu shapes PDFs often carry
    .replace(/[٠-٩]/g, d => '٠١٢٣٤٥٦٧٨٩'.indexOf(d)).replace(/[۰-۹]/g, d => '۰۱۲۳۴۵۶۷۸۹'.indexOf(d))
    .replace(/[‐-―−]/g, '-').replace(/[ \t ‏‎]+/g, ' ');

  // the same normalisation, keeping for every output character the place it came from in the original text,
  // so a match found in the normalised text is shown to HR in the CV's own words (normMap(s).t === norm(s))
  function normMap(s) {
    s = String(s == null ? '' : s); let t = '', map = [];
    for (let i = 0; i < s.length; i++) {
      let c = s[i];
      if (/[\u064B-\u065F\u0670\u0640]/.test(c)) continue;
      c = c.toLowerCase();
      if (/[إأآٱ]/.test(c)) c = 'ا'; else if (/[ىئیۍێ]/.test(c)) c = 'ي'; else if (/[ةھہە]/.test(c)) c = 'ه'; else if (c === 'ک') c = 'ك'; else if (c === 'ؤ') c = 'و';
      else if (/[٠-٩]/.test(c)) c = String('٠١٢٣٤٥٦٧٨٩'.indexOf(c)); else if (/[۰-۹]/.test(c)) c = String('۰۱۲۳۴۵۶۷۸۹'.indexOf(c));
      else if (/[\u2010-\u2015\u2212]/.test(c)) c = '-';
      else if (/[ \t\u00a0\u200f\u200e]/.test(c)) { if (t.endsWith(' ')) continue; c = ' '; }
      for (const ch of c) { t += ch; map.push(i); }
    }
    return { t, map };
  }

  // skills, tools and fields an SME job usually asks for: each group = one meaning in Arabic and English
  const SKILLS = [
    ['excel', 'اكسل', 'ms excel', 'microsoft excel', 'مايكروسوفت اكسل'], ['word', 'وورد', 'ms word'], ['powerpoint', 'باوربوينت', 'بوربوينت'], ['ms office', 'microsoft office', 'مايكروسوفت اوفيس', 'حزمه اوفيس', 'اوفيس'],
    ['sap'], ['oracle', 'اوراكل'], ['erp', 'تخطيط موارد المؤسسات', 'تخطيط موارد المنشاه'], ['quickbooks', 'كويك بوكس'], ['odoo', 'اودو'],
    ['payroll', 'الرواتب', 'مسير الرواتب', 'مسيرات الرواتب', 'اعداد الرواتب'], ['gosi', 'التامينات الاجتماعيه', 'التامينات'], ['mudad', 'مدد', 'حمايه الاجور', 'wps'],
    ['qiwa', 'قوي'], ['muqeem', 'مقيم'], ['saudi labor law', 'نظام العمل', 'نظام العمل السعودي', 'labor law', 'labour law'], ['nitaqat', 'نطاقات', 'السعوده', 'saudization'],
    ['recruitment', 'التوظيف', 'الاستقطاب', 'استقطاب', 'recruiting', 'talent acquisition'], ['onboarding', 'التهيئه', 'تهيئه الموظفين'], ['performance management', 'اداره الاداء', 'تقييم الاداء'],
    ['training', 'التدريب', 'تدريب الموظفين'], ['employee relations', 'علاقات الموظفين'], ['hr', 'الموارد البشريه', 'human resources'],
    ['accounting', 'المحاسبه', 'محاسبه', 'محاسب'], ['ifrs', 'المعايير الدوليه للتقارير الماليه', 'المعايير الدوليه'], ['vat', 'ضريبه القيمه المضافه', 'القيمه المضافه'],
    ['zatca', 'زاتكا', 'هيئه الزكاه والضريبه والجمارك', 'الفوتره الالكترونيه', 'فاتوره'], ['zakat', 'الزكاه'], ['budgeting', 'الموازنه', 'الموازنات', 'الميزانيه التقديريه', 'budget'],
    ['financial statements', 'القوائم الماليه'], ['reconciliation', 'التسويات البنكيه', 'التسويات', 'المطابقه البنكيه', 'bank reconciliation'], ['auditing', 'التدقيق', 'المراجعه الداخليه', 'audit'],
    ['accounts payable', 'الذمم الدائنه', 'حسابات الموردين'], ['accounts receivable', 'الذمم المدينه', 'حسابات العملاء', 'التحصيل'], ['cost accounting', 'محاسبه التكاليف'],
    ['sales', 'المبيعات'], ['crm', 'اداره علاقات العملاء', 'salesforce'], ['negotiation', 'التفاوض'], ['customer service', 'خدمه العملاء'], ['marketing', 'التسويق'],
    ['digital marketing', 'التسويق الرقمي', 'التسويق الالكتروني'], ['social media', 'التواصل الاجتماعي', 'السوشال ميديا', 'السوشيال ميديا'], ['seo', 'تحسين محركات البحث'],
    ['procurement', 'المشتريات', 'التوريد'], ['supply chain', 'سلاسل الامداد', 'سلسله الامداد', 'سلاسل الإمداد'], ['inventory', 'المخزون', 'المستودعات', 'warehouse', 'warehousing'], ['logistics', 'اللوجستيات', 'الخدمات اللوجستيه'],
    ['project management', 'اداره المشاريع', 'اداره مشاريع'], ['autocad', 'اوتوكاد'], ['revit', 'ريفت'], ['primavera', 'بريمافيرا'], ['ms project', 'مايكروسوفت بروجكت'],
    ['python', 'بايثون'], ['javascript', 'جافاسكربت', 'جافا سكربت'], ['java', 'جافا'], ['sql', 'قواعد البيانات'], ['power bi', 'باور بي اي'], ['tableau'], ['data analysis', 'تحليل البيانات'],
    ['networking', 'الشبكات'], ['cybersecurity', 'الامن السيبراني', 'امن المعلومات'], ['technical support', 'الدعم الفني'],
    ['communication', 'مهارات الاتصال', 'مهارات التواصل', 'التواصل الفعال'], ['leadership', 'القياده'], ['teamwork', 'العمل الجماعي', 'العمل ضمن فريق', 'روح الفريق'],
    ['time management', 'اداره الوقت'], ['problem solving', 'حل المشكلات'], ['report writing', 'كتابه التقارير'], ['driving license', 'رخصه قياده', 'رخصه القياده'],
    ['cashier', 'الكاشير', 'كاشير', 'نقاط البيع', 'pos'], ['hse', 'الصحه والسلامه', 'السلامه المهنيه', 'osha'], ['quality', 'الجوده', 'اداره الجوده', 'iso 9001'],
  ];
  const CERTS = [['cpa'], ['cma'], ['socpa', 'زماله الهيئه السعوديه للمراجعين', 'الهيئه السعوديه للمراجعين والمحاسبين'], ['cia'], ['acca'], ['cfa'], ['pmp'], ['shrm-cp', 'shrm cp'], ['shrm-scp', 'shrm scp'],
    ['cipd'], ['phr'], ['sphr'], ['ccna'], ['itil'], ['six sigma', 'سته سيجما'], ['nebosh'], ['iosh'], ['ielts', 'ايلتس'], ['toefl', 'توفل'], ['step', 'اختبار ستيب']];
  const LANGS = { ar: ['عربي', 'العربيه', 'arabic'], en: ['انجليزي', 'الانجليزيه', 'english'], fr: ['فرنسي', 'الفرنسيه', 'french'], ur: ['اوردو', 'الاورديه', 'urdu'], hi: ['هندي', 'الهنديه', 'hindi'], tl: ['فلبيني', 'tagalog', 'filipino'] };
  const EDU = [['phd', ['دكتوراه', 'phd', 'ph.d', 'doctorate']], ['master', ['ماجستير', 'master', 'msc', 'm.sc', 'mba', 'm.b.a']], ['bachelor', ['بكالوريوس', 'bachelor', 'bsc', 'b.sc', 'b.a.', 'bba', 'ليسانس']],
    ['diploma', ['دبلوم', 'diploma']], ['secondary', ['ثانوي', 'الثانويه', 'high school']]];
  const EDU_RANK = { secondary: 1, diploma: 2, bachelor: 3, master: 4, phd: 5 };
  // what never counts (it is not about the job) — found, reported, ignored
  const PERSONAL = [['age', /(تاريخ الميلاد|مواليد|العمر|السن\b|date of birth|birth ?date|\bdob\b|\bage\b|\bborn\b)/], ['gender', /(الجنس\b|\bذكر\b|\bانثي\b|\bmale\b|\bfemale\b|\bgender\b)/],
    ['nationality', /(الجنسيه|nationality)/], ['marital', /(الحاله الاجتماعيه|متزوج|اعزب|عزباء|marital|\bmarried\b|\bsingle\b)/], ['religion', /(الديانه|religion)/],
    ['photo_id', /(رقم الهويه|رقم الاقامه|رقم الجواز|passport no|iqama no|national id)/]];
  const EDU_LINE = /(جامعه|كليه|بكالوريوس|ماجستير|دبلوم|دكتوراه|ثانويه|معهد|university|college|bachelor|master|diploma|school|degree|institute|gpa|المعدل)/;

  // ---- does the text contain this word/phrase as a whole word (Arabic: with its usual prefixes)? ----
  const AR = /[؀-ۿ]/;
  function find(text, v) {
    v = norm(v).trim(); if (!v) return -1;
    let i = text.indexOf(v);
    while (i >= 0) {
      const after = text.charAt(i + v.length);
      // Arabic: «و/ف» + «ب/ل/ك» + «ال/لل» may come before the word (وبالتسويق = التسويق)
      const okB = i === 0 || !/[\p{L}\p{N}]/u.test(text.charAt(i - 1)) || (AR.test(v) && /(^|[^\p{L}])(و|ف)?(ب|ل|ك)?(ال|لل)?$/u.test(text.slice(Math.max(0, i - 6), i)));
      const okA = !after || !/[\p{L}\p{N}]/u.test(after) || (AR.test(v) && /^(ه|ات|ين|ون|يه|ها)?([^\p{L}]|$)/u.test(text.slice(i + v.length, i + v.length + 4)));
      if (okB && okA) return i;
      i = text.indexOf(v, i + 1);
    }
    return -1;
  }
  // a requirement as typed by HR → the variants that satisfy it: a known skill or certificate brings its synonyms; otherwise the phrase itself
  const STOP = new Set('في من على الى عن مع او و ذات ذو لدي القدره خبره معرفه جيده جيد ممتازه ممتاز قوي قويه متقدم المتقدم اجاده اتقان استخدام مهاره مهارات القدره على يفضل with in of and or the a an good strong excellent advanced knowledge experience skills ability to use using proficiency proficient'.split(' '));
  function variants(req) {
    const r = norm(req).trim();
    for (const g of SKILLS.concat(CERTS)) if (g.some(x => find(r, x) >= 0 || norm(x) === r)) return { label: req.trim(), any: g, group: g[0] };
    const words = r.split(/[^\p{L}\p{N}+#.]+/u).filter(w => w.length >= 3 && !STOP.has(w));
    return { label: req.trim(), all: words.length ? words : [r] };
  }
  function hit(text, vr) {
    if (vr.any) { for (const x of vr.any) { const i = find(text, x); if (i >= 0) return i; } return -1; }
    let first = -1; for (const w of vr.all) { const i = find(text, w); if (i < 0) return -1; if (first < 0 || i < first) first = i; } return first;
  }
  // a line of evidence from the ORIGINAL CV text around a match found at i in the normalised text
  const snippet = (nm, orig, i, len) => { const a0 = Math.max(0, i - 45), b0 = Math.min(nm.t.length, i + len + 45);
    const a = nm.map[a0] || 0, b = b0 >= nm.map.length ? orig.length : nm.map[b0];
    return (a ? '…' : '') + orig.slice(a, b).replace(/\s+/g, ' ').trim() + (b < orig.length ? '…' : ''); };

  // ---- years of experience: date ranges outside education lines (overlaps counted once) and «N years of experience» ----
  function years(text, today) {
    text = norm(text);
    const now = today ? new Date(today + 'T00:00:00Z') : new Date(), Y = now.getUTCFullYear() + now.getUTCMonth() / 12;
    const iv = [];
    const RX = /(?:(\d{1,2})\s*[\/.-]\s*)?((?:19|20)\d{2})\s*(?:-|الي|الى|to|until|till|حتي|–)\s*(?:(\d{1,2})\s*[\/.-]\s*)?((?:19|20)\d{2}|الان|حاليا|حتي الان|present|current|now|to date|date)/g;
    for (const line of text.split('\n')) {
      if (EDU_LINE.test(line)) continue;
      let m; RX.lastIndex = 0;
      while ((m = RX.exec(line))) {
        const a = +m[2] + (m[1] ? (Math.min(12, Math.max(1, +m[1])) - 1) / 12 : 0);
        const b = /^\d/.test(m[4]) ? +m[4] + (m[3] ? Math.min(12, Math.max(1, +m[3])) / 12 : 1) : Y;
        if (b > a && a >= 1960 && b <= Y + 0.1) iv.push([a, Math.min(b, Y)]);
      }
    }
    iv.sort((p, q) => p[0] - q[0]); let tot = 0, cur = null;
    for (const [a, b] of iv) { if (!cur || a > cur[1]) { if (cur) tot += cur[1] - cur[0]; cur = [a, b]; } else cur[1] = Math.max(cur[1], b); }
    if (cur) tot += cur[1] - cur[0];
    let said = 0; const SX = /(\d{1,2})\s*\+?\s*(?:سنوات|سنه|سنين|اعوام|عاما|عام|years?|yrs)\s*(?:من\s*)?(?:ال)?(?:خبره|خبرات|experience|of experience)/g; let s;
    while ((s = SX.exec(text))) said = Math.max(said, +s[1]);
    const SX2 = /(?:خبره|experience)\s*(?:عمليه|عملية|of)?\s*:?\s*(\d{1,2})\s*\+?\s*(?:سنوات|سنه|عام|اعوام|years?)/g;
    while ((s = SX2.exec(text))) said = Math.max(said, +s[1]);
    return Math.min(45, Math.round(Math.max(tot, said) * 2) / 2);
  }
  function eduLevel(text) { text = norm(text); for (const [k, ws] of EDU) if (ws.some(w => find(text, w) >= 0)) return k; return null; }

  // ---- requirements from the job description and the opening (HR then edits them) ----
  // must = skills (and the opening's own requirements); nice = lines marked preferred; years / education / languages / certificates read from the text
  function reqsFrom(jd, opening) {
    const parts = s => String(s || '').split(/\n|•|·|،|,|;|؛|\|/).map(x => x.replace(/^[\s\-–*\d.)]+/, '').trim()).filter(x => x.length >= 2 && x.length <= 80);
    const nice = /(يفضل|يُفضل|ميزه|مرغوب|preferred|a plus|nice to have|desirable)/;
    const out = { must: [], nice: [], years: null, edu: null, langs: [], certs: [] };
    const all = [jd && jd.skills, jd && jd.qualifications, jd && jd.experience, opening && opening.requirements].map(String).join('\n');
    const n = norm(all);
    const ym = n.match(/(\d{1,2})\s*\+?\s*(?:سنوات|سنه|سنين|اعوام|عاما|عام|years?)/); if (ym) out.years = +ym[1];
    let best = null; for (const [k, ws] of EDU) if (ws.some(w => find(n, w) >= 0) && (!best || EDU_RANK[k] < EDU_RANK[best])) best = k;   // the lowest degree named is the minimum asked
    out.edu = best;
    for (const [k, ws] of Object.entries(LANGS)) if (ws.some(w => find(n, w) >= 0)) out.langs.push(k);
    for (const g of CERTS) if (g.some(x => find(n, x) >= 0)) out.certs.push(g[0]);
    const seen = new Set();
    for (const src of [jd && jd.skills, opening && opening.requirements, jd && jd.qualifications]) for (const p of parts(src)) {
      const np = norm(p);
      if (/(\d{1,2})\s*\+?\s*(سنوات|سنه|عام|years?)/.test(np) || EDU.some(([, ws]) => ws.some(w => find(np, w) >= 0)) || Object.values(LANGS).some(ws => ws.some(w => find(np, w) >= 0)) || CERTS.some(g => g.some(x => find(np, x) >= 0))) continue;
      const key = (variants(p).group || np); if (seen.has(key)) continue; seen.add(key);
      (nice.test(np) ? out.nice : out.must).push(p.replace(/(يفضل|يُفضل|preferred|a plus)\s*:?\s*/gi, '').trim());
    }
    return out;
  }

  // ---- PDF text (pdf.js getTextContent items) rebuilt from positions: many PDFs (Chromium, some Word exports) store Arabic as one glyph
  // per item, in the order they sit on the page (left to right) and as presentation forms (ﻲ ﺑ …). Items are grouped into lines by their
  // baseline, a mostly-Arabic line is read right to left (an English run inside it keeps its own order), a gap wider than a quarter of the
  // letter height is a space, and NFKC turns presentation forms back into letters. item = { str, dir, transform: [a, b, c, d, x, y], width, height }
  function pdfLines(items) {
    const it = (items || []).filter(x => x && x.str != null && x.transform).map(x => ({ s: x.str, dir: x.dir, x: x.transform[4], y: x.transform[5], w: x.width || 0, h: Math.abs(x.height || x.transform[3] || 10) || 10 }));
    it.sort((p, q) => q.y - p.y || p.x - q.x);
    const lines = [];
    for (const t of it) { const L = lines.find(l => Math.abs(l.y - t.y) < Math.max(2, 0.5 * Math.min(l.h, t.h))); if (L) L.it.push(t); else lines.push({ y: t.y, h: t.h, it: [t] }); }
    lines.sort((p, q) => q.y - p.y);
    const out = lines.map(l => {
      const txt = l.it.map(t => t.s).join(''), ar = (txt.match(/[\u0600-\u06FF\uFB50-\uFDFF\uFE70-\uFEFF]/g) || []).length, la = (txt.match(/[A-Za-z0-9]/g) || []).length, rtl = ar > la;
      let seq = l.it.slice().sort((p, q) => rtl ? (q.x + q.w) - (p.x + p.w) : p.x - q.x);
      if (rtl) {   // an English / number run inside an Arabic line: back to left-to-right
        const r = []; let run = [];
        for (const t of seq) { if (t.dir === 'ltr' && /[A-Za-z0-9@.+]/.test(t.s)) run.push(t); else { if (run.length) { r.push(...run.reverse()); run = []; } r.push(t); } }
        if (run.length) r.push(...run.reverse()); seq = r;
      }
      let s = '';
      seq.forEach((t, i) => { if (i) { const pv = seq[i - 1], gap = rtl && !(t.dir === 'ltr' && pv.dir === 'ltr') ? pv.x - (t.x + t.w) : t.x - (pv.x + pv.w);
        if (gap > 0.25 * Math.min(pv.h, t.h) && !/\s$/.test(s) && !/^\s/.test(t.s)) s += ' '; } s += t.s; });
      return s.replace(/\s+/g, ' ').trim();
    });
    return out.join('\n').normalize('NFKC');
  }

  // ---- the analysis ----
  const W = { must: 50, nice: 15, years: 15, edu: 10, langs: 5, certs: 5 };
  function analyse(cvText, req, o = {}) {
    const nm = normMap(cvText), text = nm.t, orig = String(cvText == null ? '' : cvText), r = req || {};
    const must = (r.must || []).filter(Boolean).map(variants), nice = (r.nice || []).filter(Boolean).map(variants);
    const res = { matched: [], missing: [], nice_matched: [], nice_missing: [], parts: [] };
    for (const v of must) { const i = hit(text, v); if (i >= 0) res.matched.push({ term: v.label, evidence: snippet(nm, orig, i, 20) }); else res.missing.push(v.label); }
    for (const v of nice) { const i = hit(text, v); if (i >= 0) res.nice_matched.push({ term: v.label, evidence: snippet(nm, orig, i, 20) }); else res.nice_missing.push(v.label); }
    res.years = years(text, o.today); res.edu = eduLevel(text);
    res.langs = Object.entries(LANGS).filter(([, ws]) => ws.some(w => find(text, w) >= 0)).map(([k]) => k);
    res.certs = CERTS.filter(g => g.some(x => find(text, x) >= 0)).map(g => g[0]);
    // the score: only what the job asks for, weights spread over the criteria the job has
    const add = (k, got, detail) => res.parts.push({ k, w: W[k], got: Math.max(0, Math.min(1, got)), detail });
    if (must.length) add('must', res.matched.length / must.length, res.matched.length + '/' + must.length);
    if (nice.length) add('nice', res.nice_matched.length / nice.length, res.nice_matched.length + '/' + nice.length);
    if (r.years) add('years', res.years / r.years, res.years + '/' + r.years);
    if (r.edu) { const a = EDU_RANK[res.edu] || 0, b = EDU_RANK[r.edu]; add('edu', a >= b ? 1 : a === b - 1 ? 0.5 : 0, (res.edu || '—') + '/' + r.edu); }
    if ((r.langs || []).length) { const g = r.langs.filter(l => res.langs.includes(l)); add('langs', g.length / r.langs.length, g.length + '/' + r.langs.length); }
    if ((r.certs || []).length) { const g = r.certs.filter(c => res.certs.includes(c)); add('certs', g.length / r.certs.length, g.length + '/' + r.certs.length); }
    const tw = res.parts.reduce((a, p) => a + p.w, 0);
    res.score = tw ? Math.round(res.parts.reduce((a, p) => a + p.w * p.got, 0) / tw * 100) : null;
    res.band = res.score == null ? null : res.score >= 75 ? 'high' : res.score >= 50 ? 'mid' : 'low';
    // what is not about the job: personal details (never scored) and skills / certificates the job does not ask for
    res.personal = PERSONAL.filter(([, rx]) => rx.test(text)).map(([k]) => k);
    const asked = new Set(must.concat(nice).map(v => v.group).filter(Boolean).concat(r.certs || []));
    res.unrelated = SKILLS.concat(CERTS).filter(g => !asked.has(g[0]) && g.some(x => find(text, x) >= 0)).map(g => g[0])
      .filter(k => !(r.langs || []).some(l => LANGS[l] && LANGS[l][2] === k));
    res.contact = { email: (cvText.match(/[\w.+-]+@[\w-]+\.[\w.-]+/) || [null])[0], phone: (norm(cvText).match(/(?:\+?966|0)\s*5\d(?:[\s-]?\d){7}/) || [null])[0] };
    res.chars = text.length;
    return res;
  }
  return { norm, normMap, pdfLines, find, variants, years, eduLevel, reqsFrom, analyse, SKILLS, CERTS, LANGS, EDU_RANK, W };
})();
if (typeof module !== 'undefined') module.exports = CVM;
