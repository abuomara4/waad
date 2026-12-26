'use strict';
/* ===== pure helpers of the HR findings of the trial company (0370): node app/tests/hrt75_test.js ===== */
const HT75 = (() => {
  const add = (d, n) => { const t = new Date(d + 'T12:00:00Z'); t.setUTCDate(t.getUTCDate() + n); return t.toISOString().slice(0, 10); };
  // PostgreSQL's date + n months: the same day, or the last day of a shorter month
  const addM = (d, n) => { const [y, m, dd] = d.split('-').map(Number), k = y * 12 + m - 1 + n, yy = Math.floor(k / 12), mm = k % 12, last = new Date(Date.UTC(yy, mm + 1, 0)).getUTCDate(); return new Date(Date.UTC(yy, mm, Math.min(dd, last), 12)).toISOString().slice(0, 10); };
  // the last day of a leave whose length the law gives (Arts. 113, 151, 160); ev = the day of the event; null = the employee chooses
  const leaveEnd = (code, from, ev) => !from ? null : code === 'maternity' ? add(from, 83) : code === 'iddah' ? add(addM(ev || from, 4), 9) : code === 'iddahn' ? add(ev || from, 14)
    : code === 'marriage' || code === 'death' ? add(ev || from, 4) : code === 'death2' ? add(ev || from, 2) : code === 'birth' ? [add(from, 2), ev ? add(ev, 6) : add(from, 2)].sort()[0] : code === 'newbornd' ? add(from, 29) : null;
  const daysOf = (a, b) => Math.round((new Date(b + 'T12:00:00Z') - new Date(a + 'T12:00:00Z')) / 864e5) + 1;
  // the rows of a settlement as they are paid: [label, amount signed, how many, of what]; they add up to the total
  const settleRows = x => { const n = v => +(v || 0), L = x.last || {}, N = x.notice || {}, t = x.tickets || {}, O = x.owes || {};
    return [['المكافأة المستحقة', n(x.award)], ['بدل الإجازة', n(x.leave_pay), n(x.leave_days), 'يوم'], ['تعويض الإنهاء لغير سبب مشروع (م77)', n(x.compensation)], ['أجر أيام الشهر الأخير', n(L.amount), n(L.days), 'يوم'], ['أجر أيام الشهر السابق التي لم تدخل في مسير', n(L.prev), n(L.prev_days), 'يوم'], ['غياب وإجازة بدون أجر في الشهر الأخير', -n(L.absent), n(L.absent_days), 'يوم'], ['خصم الإجازة المرضية (م117)', -n(L.sick), n(L.sick_days), 'يوم'], ['حسم دقائق التأخير', -n(L.late), n(L.late_min), 'دقيقة'],
      ['العمل الإضافي المعتمد (م107)', n(L.ot), Math.round((n(L.ot_min) / 60 + n(L.ot_typed)) * 100) / 100, 'ساعة'], ['عمولات معتمدة', n(L.commission)], ['مكافأة', n(L.bonus)],
      ['حصة الموظف في التأمينات عن الشهر الأخير', -Math.round((n(L.gosi) - n(L.prev_gosi)) * 100) / 100], ['حصة الموظف في التأمينات عن أيام الشهر السابق', -n(L.prev_gosi)], [N.side === 'company' ? 'مقابل مهلة الإشعار التي لم تُراعَ، للموظف (م76)' : 'مقابل مهلة الإشعار التي لم تُراعَ، على الموظف (م76)', (N.side === 'company' ? 1 : -1) * n(N.amount), n(N.short), 'يوم'],
      ['رصيد الإجازة التعويضية', n(x.comp_pay), n(x.comp_hours), 'ساعة'], ['تذاكر سفر مستحقة لم تُستخدم، حسب العقد', n(t.pay)], ['مبالغ مستردة وفروقات رواتب سابقة', n((x.refunds || {}).amount)], ['حصة الموظف في التأمينات عن الفروقات', -n((x.refunds || {}).gosi)], ['سلفة متبقية تُحسم', -n(x.advance)], ['أجر إجازة صُرف مقدما', -n(O.leave)], ['بدل سكن صُرف مقدما', -n(O.housing)], ['مستحق من مسير سابق', -n(O.carry)]].filter(r => r[1] !== 0); };
  const settleSum = x => Math.round(settleRows(x).reduce((a, r) => a + r[1], 0) * 100) / 100;
  return { add, addM, leaveEnd, daysOf, settleRows, settleSum };
})();
if (typeof module !== 'undefined') module.exports = HT75;
