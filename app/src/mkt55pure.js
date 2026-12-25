'use strict';
/* ===== 0355: the plain logic of the marketing and HR free batch, without the page (node tests: app/tests/mkt55_test.js).
   A job's text and share addresses, a salary survey's file, the comparison with the market, a mailing's text, the calendar's month.
   Not in the translation list (i18n/extract.py): the texts here are the user's own drafts, written in the two languages. ===== */
const MK5 = (() => {
  const S = v => String(v == null ? '' : v).trim();
  const r2 = n => Math.round((n + Number.EPSILON) * 100) / 100;
  const west = s => String(s).replace(/[٠-٩]/g, d => '٠١٢٣٤٥٦٧٨٩'.indexOf(d)).replace(/[۰-۹]/g, d => '۰۱۲۳۴۵۶۷۸۹'.indexOf(d));
  const fold = s => west(S(s)).toLowerCase().replace(/[ًٌٍَُِّْـ]/g, '').replace(/[أإآ]/g, 'ا').replace(/ة/g, 'ه').replace(/ى/g, 'ي').replace(/\s+/g, ' ').trim();
  const cut = (s, n) => { s = S(s); return s.length <= n ? s : s.slice(0, n - 1).replace(/\s+\S*$/, '') + '…'; };

  /* ----- sharing a job ----- */
  function jobText(j, url, en) {
    const co = (en && j.company_en) || j.company, t = (en && j.title_en) || j.title, L = [];
    L.push(en ? `${co} is hiring: ${t}` : `${co} توظف: ${t}`);
    const f = [j.city, j.dept, j.positions > 1 ? (en ? `${j.positions} openings` : `عدد الشواغر: ${j.positions}`) : ''].filter(Boolean);
    if (f.length) L.push(f.join(' · '));
    if (S(j.description)) L.push('', cut(j.description, 600));
    if (S(j.requirements)) L.push('', (en ? 'Requirements: ' : 'المتطلبات: ') + cut(j.requirements, 500));
    L.push('', (en ? 'Apply here: ' : 'التقديم من هنا: ') + url);
    return L.join('\n');
  }
  // X counts a web address as 23 characters: the first line and the link always fit in 280
  function shortText(text, url) { const first = S(text).split('\n')[0]; return cut(first, Math.max(60, 278 - url.length)) + '\n' + url; }
  function shareLinks(text, url, subject) {
    const e = encodeURIComponent;
    return { linkedin: 'https://www.linkedin.com/feed/?shareActive=true&text=' + e(cut(text, 2900)), x: 'https://x.com/intent/post?text=' + e(shortText(text, url)),
      whatsapp: 'https://wa.me/?text=' + e(text), email: 'mailto:?subject=' + e(subject) + '&body=' + e(cut(text, 1700).includes(url) ? cut(text, 1700) : cut(text, 1500) + '\n' + url) };
  }

  /* ----- the salary survey ----- */
  const COLS = { label: ['المسمى', 'الوظيفة', 'المسمى الوظيفي', 'الدرجة', 'المسمى أو الدرجة', 'job', 'job title', 'title', 'position', 'role', 'grade', 'level', 'job or grade'],
    p25: ['الربيع الأدنى', 'الربيع الادنى', 'p25', '25th', '25th percentile', 'q1', '25%'], median: ['الوسيط', 'median', 'p50', '50th', '50th percentile', 'q2', '50%', 'mid', 'midpoint'],
    p75: ['الربيع الأعلى', 'الربيع الاعلى', 'p75', '75th', '75th percentile', 'q3', '75%'] };
  function surveyCols(hdr) {
    const o = {}, h = (hdr || []).map(x => fold(x).replace(/\s*\*$/, '').replace(/\(.*\)/, '').trim());
    for (const [k, names] of Object.entries(COLS)) { const n = names.map(fold); let i = h.findIndex((x, ix) => n.includes(x) && !Object.values(o).includes(ix)); if (i >= 0) o[k] = i; }
    return o;
  }
  // «12,500.50», «١٢٥٠٠», «SAR 12500»: a positive amount, else null; undefined = written but not a number
  function amount(v) {
    if (S(v) === '') return null;
    const t = west(S(v)).replace(/[٬,\s\u00a0]/g, '').replace(/٫/g, '.').replace(/^(sar|sr|ر\.?س\.?|ريال|\u20c1)|(sar|sr|ر\.?س\.?|ريال|\u20c1)$/gi, '');
    return /^\d+(\.\d+)?$/.test(t) && +t > 0 ? r2(+t) : undefined;
  }
  // rows of the file → {rows, bad:[line]}; per: 'month' | 'year' (a year's pay is divided by 12)
  function surveyRows(body, cols, per) {
    const rows = [], bad = [], seen = new Set(), div = per === 'year' ? 12 : 1;
    for (const { r, no } of body) {
      const label = S(r[cols.label]), g = k => cols[k] == null ? null : amount(r[cols[k]]);
      const a = g('p25'), m = g('median'), b = g('p75');
      if (!label && a == null && m == null && b == null) continue;
      if (!label || !m || a === undefined || b === undefined || (a && a > m) || (b && b < m) || seen.has(fold(label))) { bad.push(no); continue; }
      seen.add(fold(label)); rows.push({ label: label.slice(0, 160), p25: a ? r2(a / div) : null, median: r2(m / div), p75: b ? r2(b / div) : null });
    }
    return { rows, bad };
  }
  // the grade (by code or name) or the job title written the same way; nothing is guessed from a likeness
  function suggest(label, grades, titles) {
    const f = fold(label), g = grades.find(x => [x.code, x.name, x.name_en, x.code + ' ' + x.name, x.code + ' - ' + x.name].some(v => v && fold(v) === f));
    const t = titles.find(x => fold(x) === f);
    return t ? 't:' + t : g ? 'g:' + g.id : '';
  }
  const compa = (pay, med) => med > 0 ? Math.round(pay / med * 1000) / 10 : null;   // compa-ratio: pay ÷ the market's median, %
  function band(x) {
    if (!(x.median > 0)) return 'none';
    if (x.p25 != null && x.pay < x.p25) return 'low';
    if (x.pay < x.median) return 'below';
    if (x.p75 != null && x.pay > x.p75) return 'high';
    return 'above';
  }
  function summary(rows) {
    const m = rows.filter(x => x.median > 0), sum = (a, f) => a.reduce((s, x) => s + f(x), 0), cnt = { low: 0, below: 0, above: 0, high: 0 };
    m.forEach(x => cnt[band(x)]++);
    const gap = r2(sum(m, x => Math.max(0, x.median - x.pay)));
    return { all: rows.length, n: m.length, out: rows.length - m.length, compa: m.length ? compa(sum(m, x => +x.pay), sum(m, x => +x.median)) : null, cnt, under: cnt.low + cnt.below, gap, year: r2(gap * 12) };
  }
  // the same per market row
  function byRow(rows) {
    const g = new Map(); rows.filter(x => x.median > 0).forEach(x => { if (!g.has(x.row)) g.set(x.row, []); g.get(x.row).push(x); });
    return [...g.values()].map(a => { const s = summary(a), avg = r2(a.reduce((t, x) => t + +x.pay, 0) / a.length); return { row: a[0].row, label: a[0].label, p25: a[0].p25, median: a[0].median, p75: a[0].p75, n: a.length, avg, compa: compa(avg, a[0].median), gap: s.gap }; })
      .sort((x, y) => x.compa - y.compa);
  }

  /* ----- a mailing's text: the same rule as .github/scripts/mkt_mail.py ----- */
  function fill(t, name, company) {
    t = String(t).replace(/\{\s*(?:المنشأة|company)\s*\}/g, () => company || '');
    return S(name) ? t.replace(/\{\s*(?:الاسم|name)\s*\}/g, () => S(name)) : t.replace(/[ \u00a0]*\{\s*(?:الاسم|name)\s*\}/g, '');
  }
  const isAr = t => /[ء-ي]/.test(String(t));
  function subject(t, name, company) { const s = fill(t, name, company).replace(/\s+/g, ' ').trim(); return /^(إعلان|Ad\b|Advertisement\b)/.test(s) ? s : (isAr(s) ? 'إعلان: ' : 'Ad: ') + s; }
  const mailDays = (n, cap) => n > 0 ? Math.ceil(n / Math.max(1, cap)) : 0;
  const tplVars = t => [...new Set((String(t).match(/\{[^{}\n]{1,40}\}/g) || []).filter(v => !/^\{\s*(الاسم|name|المنشأة|company)\s*\}$/.test(v)))];   // left to fill in by hand
  const TPL = [
    { ar: ['عرض خاص', 'عرض خاص لك من {المنشأة}', 'مرحبا {الاسم}،\n\nيسرنا أن نقدم لك عرضا خاصا على [المنتج أو الخدمة]: [تفاصيل العرض].\n\nالعرض ساري حتى [التاريخ].\nللطلب أو الاستفسار: [رابط أو رقم]\n\nمع التحية،\n{المنشأة}'],
      en: ['Special offer', 'A special offer from {company}', 'Hello {name},\n\nWe are pleased to offer you [offer details] on [product or service].\n\nThe offer runs until [date].\nTo order or ask: [link or phone]\n\nRegards,\n{company}'] },
    { ar: ['منتج جديد', 'جديدنا: [اسم المنتج]', 'مرحبا {الاسم}،\n\nأطلقنا [اسم المنتج]، وهذا ما يقدمه لك:\n1. [الفائدة الأولى]\n2. [الفائدة الثانية]\n\nالتفاصيل: [رابط]\n\nمع التحية،\n{المنشأة}'],
      en: ['New product', 'New: [product name]', 'Hello {name},\n\nWe have launched [product name]. What it gives you:\n1. [first benefit]\n2. [second benefit]\n\nDetails: [link]\n\nRegards,\n{company}'] },
    { ar: ['دعوة إلى فعالية', 'دعوة إلى [اسم الفعالية]', 'مرحبا {الاسم}،\n\nندعوك إلى [اسم الفعالية] يوم [التاريخ] الساعة [الوقت] في [المكان].\n\nللتسجيل: [رابط]\n\nنسعد بحضورك،\n{المنشأة}'],
      en: ['Event invitation', 'Invitation to [event name]', 'Hello {name},\n\nYou are invited to [event name] on [date] at [time], [place].\n\nRegister: [link]\n\nWe look forward to seeing you,\n{company}'] },
    { ar: ['اشتقنا لك', 'مر وقت على آخر زيارة لك', 'مرحبا {الاسم}،\n\nمر وقت على آخر طلب لك، ويسعدنا أن نخدمك من جديد.\nجهزنا لك [العرض أو الجديد].\n\nللطلب: [رابط أو رقم]\n\nمع التحية،\n{المنشأة}'],
      en: ['We miss you', 'It has been a while', 'Hello {name},\n\nIt has been a while since your last order, and we would be glad to serve you again.\nWe have prepared [offer or news] for you.\n\nTo order: [link or phone]\n\nRegards,\n{company}'] }];
  const holes = t => [...new Set(String(t).match(/\[[^\[\]\n]{2,60}\]/g) || [])];   // a starter's blanks still in the text

  /* ----- the content calendar: weeks from Sunday; each cell {d, in} ----- */
  function month(ym) {
    const [y, m] = ym.split('-').map(Number), iso = t => new Date(t).toISOString().slice(0, 10), first = Date.UTC(y, m - 1, 1), start = first - new Date(first).getUTCDay() * 864e5, end = Date.UTC(y, m, 0), w = [];
    for (let t = start; t <= end; t += 7 * 864e5) w.push([0, 1, 2, 3, 4, 5, 6].map(i => { const d = iso(t + i * 864e5); return { d, in: d.slice(0, 7) === ym }; }));
    return w;
  }
  const shift = (ym, n) => { const [y, m] = ym.split('-').map(Number); return new Date(Date.UTC(y, m - 1 + n, 1)).toISOString().slice(0, 7); };
  return { jobText, shortText, shareLinks, surveyCols, amount, surveyRows, suggest, compa, band, summary, byRow, fill, subject, mailDays, tplVars, holes, TPL, month, shift, isAr, fold };
})();
if (typeof module !== 'undefined') module.exports = MK5;
