'use strict';
/* ===== pure helpers of the second round of the trial company, HR (0375): node app/tests/hrs81_test.js ===== */
const HS81 = (() => {
  const n = v => +(v || 0), r2 = v => Math.round((v + Number.EPSILON) * 100) / 100;
  // what a settlement does not contain: [key, sentence, count or amount, is it money]
  const LEFT = {
    future: 'لم يأت آخر يوم عمل بعد: أعد الحساب بعده ليدخل ما يُعتمد من إضافي وما يُسجل من حضور',
    week: 'أجر أسبوعه الأخير يُصرف من مسير أجور اليومية', prev_run: 'أجر الشهر السابق: مسيره ما زال مسودة، ويُصرف منه لا من المخالصة',
    prev_none: 'أجر الشهر السابق: لا مسير له في وعد. إن لم يُصرف خارج وعد فأعدّ مسيره', prev_out: 'أجر الشهر السابق: اعتُمد مسيره دون هذا الموظف. راجع أولا هل صُرف بمسير خارج الدورة',
    open_days: 'أيام عمل ليست في أي مسير ولا في هذه المخالصة: راجع أولا هل صُرفت بمسير خارج الدورة',
    later_bonus: 'مكافأة كُتبت في مسير ولم تُصرف', later_ot: 'ساعات إضافي كُتبت في مسير ولم تُصرف', later_ded: 'حسميات كُتبت في مسير ولم تُحسم، ولا تُحسم هنا',
    ot_open: 'دقائق عمل زائدة لم تُعتمد إضافيا، فلم تدخل', ot_req: 'طلبات عمل إضافي لم يُبت فيها', punch_req: 'طلبات نسيان بصمة لم يُبت فيها',
    expense: 'مصروفات أو رحلات بانتظار الاعتماد', commission: 'عمولات محسوبة لم تُعتمد', retro: 'فروقات رواتب بانتظار القرار',
    raise: 'زيادة بأثر رجعي لم تُحسب فروقاتها: افتح «فروقات الرواتب» وابحث عنها', over: 'صرف له مسير الشهر المعتمد أجر أيام بعد آخر يوم عمل', over_next: 'صُرف له مسير شهر بعد خروجه',
    fines: 'غرامات أو تلفيات على الموظف لم تُحسم هنا', short: 'غياب أو تأخير لم يكف أجر الشهر الأخير لحسمه', debt: 'سلف أو مبالغ مقدمة لم تكف مستحقاته لحسمها، وتبقى عليه' };
  const HREF = { ot_open: '#/att', ot_req: '#/approvals', punch_req: '#/approvals', expense: '#/approvals', commission: '#/commissions', retro: '#/retro', raise: '#/retro', week: '#/dailypay', prev_run: '#/payroll', prev_none: '#/payroll', prev_out: '#/offcycle', open_days: '#/retro' };
  const leftRows = x => (Array.isArray(x && x.left) ? x.left : []).filter(r => LEFT[r.k]).map(r => ({ k: r.k, t: LEFT[r.k], n: r.n == null ? null : n(r.n), amt: r.amt == null ? null : n(r.amt), href: HREF[r.k] || '', ...(r.m ? { m: r.m } : {}) }));
  // Art. 107: the extra hour = the hour's wage + half the hour's basic wage; h = the hours a day's wage is divided by
  const otHour = (gross, basic, h) => (n(gross) + 0.5 * n(basic)) / 30 / (n(h) || 8);
  // lines that a bank can not pay
  const noIban = (lines, em) => (lines || []).filter(l => n(l.net) > 0 && !String(((em || {})[l.employee_id] || {}).iban || '').trim());
  // a payslip in three figures: they always add up
  const slip = l => { const earn = r2(n(l.gross) + n(l.arrears) + n(l.overtime) + n(l.bonus)); return { earn, ded: r2(earn - n(l.net)), net: n(l.net) }; };
  // 0378: what changed for a person after the draft was worked out; what approved payrolls counted twice: 1 = he was paid twice, -1 = it was taken from him twice
  const WHY = { basis: 'تغيّر أساس الأجر', end: 'آخر يوم عمل', hire: 'تاريخ المباشرة', wage: 'زيادة أو بدل', leave: 'إجازة', att: 'حضور أو إضافي', prev: 'أيام من الشهر السابق', new: 'ليس في المسير',
    late: 'أيام حضور لن تدخل في أي مسير', gap: 'أيام من الشهر السابق لا مسير لها', days: 'أيام أجر دخلت في مسير آخر', week: 'أسبوع صُرف بمسير اليومية', att_ot: 'عمل إضافي', att_late: 'تأخير', att_abs: 'غياب', retro: 'فروقات أو مبلغ مردود', fine: 'غرامة', loan: 'سلفة', adv: 'أجر أو سكن صُرف مقدما', carry: 'مستحق من مسير سابق' };
  const TWICE = { ot: ['عمل إضافي صُرف مرتين', 1], late: ['تأخير حُسم مرتين', -1], absent: ['غياب حُسم مرتين', -1], unpaid: ['إجازة بدون أجر حُسمت مرتين', -1], sick: ['إجازة مرضية حُسمت مرتين', -1], fine: ['غرامة حُسمت مرتين', -1], adv: ['أجر أو سكن صُرف مقدما واستُرد مرتين', -1], carry: ['مستحق من مسير سابق استُرد مرتين', -1],
    retro: ['فروقات أو مبلغ مردود صُرف مرتين', 1], days: ['أيام أول شهر صُرفت مرتين', 1], week: ['أسبوع صُرف بمسير اليومية وبالشهري', 1], missed: ['أيام عمل لم تدخل في أي مسير', -1] };
  const twiceSum = rows => (rows || []).reduce((a, r) => { const s = (TWICE[r.kind] || [0, 0])[1]; if (s > 0) a.paid = r2(a.paid + n(r.amount)); if (s < 0) a.taken = r2(a.taken + n(r.amount)); return a; }, { paid: 0, taken: 0 });
  // the lines before and after a recalculation: who changed, who left, who came in
  const diff = (was, now) => { const m = k => Object.fromEntries((k || []).map(l => [l.employee_id, n(l.net)])), a = m(was), b = m(now);
    return [...new Set([...Object.keys(a), ...Object.keys(b)])].filter(e => a[e] !== b[e]).map(e => ({ emp: e, was: e in a ? a[e] : null, now: e in b ? b[e] : null, d: r2((b[e] || 0) - (a[e] || 0)) })).sort((x, y) => Math.abs(y.d) - Math.abs(x.d)); };
  return { WHY, TWICE, twiceSum, diff, LEFT, leftRows, otHour, noIban, slip };
})();
if (typeof module !== 'undefined') module.exports = HS81;
