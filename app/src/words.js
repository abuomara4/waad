/* ===== amounts in words (cheques, vouchers): Arabic and English, riyals and halalas. Pure, tested by app/tests/words_test.js ===== */
const AW = (() => {
  const ON = ['', 'واحد', 'اثنان', 'ثلاثة', 'أربعة', 'خمسة', 'ستة', 'سبعة', 'ثمانية', 'تسعة', 'عشرة', 'أحد عشر', 'اثنا عشر', 'ثلاثة عشر', 'أربعة عشر', 'خمسة عشر', 'ستة عشر', 'سبعة عشر', 'ثمانية عشر', 'تسعة عشر'];
  const TE = ['', '', 'عشرون', 'ثلاثون', 'أربعون', 'خمسون', 'ستون', 'سبعون', 'ثمانون', 'تسعون'];
  const HU = ['', 'مائة', 'مائتان', 'ثلاثمائة', 'أربعمائة', 'خمسمائة', 'ستمائة', 'سبعمائة', 'ثمانمائة', 'تسعمائة'];
  // [one, two, 3–10, 11–99 (accusative), 100+]
  const G = [null, ['ألف', 'ألفان', 'آلاف', 'ألفا', 'ألف'], ['مليون', 'مليونان', 'ملايين', 'مليونا', 'مليون'], ['مليار', 'ملياران', 'مليارات', 'مليارا', 'مليار']];
  const RI = ['ريال', 'ريالان', 'ريالات', 'ريالا', 'ريال'], HA = ['هللة', 'هللتان', 'هللات', 'هللة', 'هللة'];
  const u1000 = n => { const h = Math.floor(n / 100), r = n % 100, p = [];
    if (h) p.push(HU[h]);
    if (r) p.push(r < 20 ? ON[r] : (r % 10 ? ON[r % 10] + ' و' + TE[Math.floor(r / 10)] : TE[Math.floor(r / 10)]));
    return p.join(' و'); };
  const form = (n, w) => { const r = n % 100; return n === 1 ? w[0] : n === 2 ? w[1] : r >= 3 && r <= 10 ? w[2] : r >= 11 ? w[3] : w[4]; };
  const counted = (n, w) => n === 1 ? w[0] : n === 2 ? w[1] : n === 200 ? 'مائتا ' + w[4] : u1000(n) + ' ' + form(n, w);
  function ar(n) {
    if (!n) return 'صفر';
    const parts = []; let g = 0;
    while (n > 0) { const c = n % 1000; if (c) parts.unshift(g ? counted(c, G[g]) : u1000(c)); n = Math.floor(n / 1000); g++; }
    return parts.join(' و');
  }
  const cur = (n, w) => n === 1 ? w[0] + ' واحد' : n === 2 ? w[1] : n === 200 ? 'مائتا ' + w[4] : ar(n) + ' ' + form(n, w);
  function arMoney(v) {
    const t = Math.round(Math.abs(+v || 0) * 100), r = Math.floor(t / 100), h = t % 100;
    const s = [r ? cur(r, RI) : '', h ? cur(h, HA) : ''].filter(Boolean).join(' و') || 'صفر ريال';
    return 'فقط ' + s + ' لا غير';
  }
  const EO = ['', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', 'ten', 'eleven', 'twelve', 'thirteen', 'fourteen', 'fifteen', 'sixteen', 'seventeen', 'eighteen', 'nineteen'];
  const ET = ['', '', 'twenty', 'thirty', 'forty', 'fifty', 'sixty', 'seventy', 'eighty', 'ninety'], EG = ['', 'thousand', 'million', 'billion'];
  const e1000 = n => { const h = Math.floor(n / 100), r = n % 100, p = [];
    if (h) p.push(EO[h] + ' hundred'); if (r) p.push(r < 20 ? EO[r] : ET[Math.floor(r / 10)] + (r % 10 ? '-' + EO[r % 10] : ''));
    return p.join(' and '); };
  function en(n) { if (!n) return 'zero'; const p = []; let g = 0; while (n > 0) { const c = n % 1000; if (c) p.unshift(e1000(c) + (g ? ' ' + EG[g] : '')); n = Math.floor(n / 1000); g++; } return p.join(' '); }
  function enMoney(v) {
    const t = Math.round(Math.abs(+v || 0) * 100), r = Math.floor(t / 100), h = t % 100;
    const s = [r ? en(r) + (r === 1 ? ' Saudi riyal' : ' Saudi riyals') : '', h ? en(h) + (h === 1 ? ' halala' : ' halalas') : ''].filter(Boolean).join(' and ') || 'zero Saudi riyals';
    return s.charAt(0).toUpperCase() + s.slice(1) + ' only';
  }
  return { ar, arMoney, en, enMoney };
})();
// a page also answers to the word people type for it in the other language, or to the everyday word
const SET_WORDS = { co: 'الشعار الاسم السجل التجاري الرقم الضريبي العنوان logo name address vat cr', sec: 'كلمة المرور كلمات السر النطاقات التحقق بخطوتين password security domains', docs: 'قوالب واتساب البريد لون المطبوعات الورق طباعة print templates message', int: 'زاتكا فاتورة الكترونية الولاء api webhook zatca integration',
  sub: 'الباقة الفاتورة المساحة التجديد plan subscription storage', data: 'نسخة تنزيل بيانات تجريبية تصدير export backup data', grp: 'الشركات القائمة الملكية group menu' };
const PAGE_WORDS = { '#/payroll': 'payroll salary wages رواتب معاشات', '#/leavecal': 'leave vacation holidays اجازات اجازة', '#/att': 'attendance حضور دوام', '#/employees': 'employees staff', '#/sales': 'invoices sales فواتير', '#/purchases': 'bills purchases فواتير المشتريات',
  '#/items': 'items stock inventory مخزون', '#/projects': 'projects', '#/recruit': 'recruitment jobs hiring', '#/journal': 'journal entries', '#/reports': 'reports income statement balance sheet', '#/tax': 'vat tax zakat ضريبة ضريبه زكاة', '#/zakat': 'zakat زكاة', '#/requests': 'my requests leave request طلب اجازة',
  '#/payslips': 'payslip salary slip راتبي', '#/settings': 'settings logo الشعار شعار', '#/users': 'users invite', '#/permissions': 'permissions roles', '#/tickets': 'tickets support', '#/it': 'it helpdesk', '#/crm': 'crm leads', '#/eos': 'end of service', '#/quotes': 'quotes quotations', '#/pos': 'pos till cashier' };
if (typeof module !== 'undefined') module.exports = AW;
