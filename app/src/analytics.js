'use strict';
/* ===== Company analytics: one page for the general manager, finance, HR, sales, purchasing and each manager's team.
   Every section comes from company_analytics() and is shown only to whoever may see it. Exports: PDF, Excel (one sheet
   per table), CSV, Word and a PNG of the charts — all built in the browser from the same model. ===== */

const AN_C = ['#217FE1', '#C9B27B', '#ef4444', '#3fc392', '#8b5cf6', '#06b6d4'];
const anISO = d => d.toISOString().slice(0, 10);
const anEnd = (y, m) => anISO(new Date(Date.UTC(y, m, 0)));   // last day of month m (1-12)
function anPreset(k) {
  const t = today(), y = +t.slice(0, 4), m = +t.slice(5, 7), q = Math.floor((m - 1) / 3) * 3 + 1, p2 = n => String(n).padStart(2, '0');
  if (k === 'lastm') { const ly = m === 1 ? y - 1 : y, lm = m === 1 ? 12 : m - 1; return [`${ly}-${p2(lm)}-01`, anEnd(ly, lm)]; }
  // 0304: the quarter and the year follow the company's fiscal year (fy_end_month), as the books do
  const fe = n0((S.company || {}).fy_end_month) || 12;
  if (k === 'q') return RPX.period('quarter', t, fe);
  if (k === 'y') return RPX.fyBounds(t, fe);
  if (k === 'ly') return RPX.fyBounds(addDays(RPX.fyBounds(t, fe)[0], -1), fe);
  if (k === 'l12') return [anISO(new Date(Date.UTC(y, m - 12, 1))), anEnd(y, m)];
  return [`${y}-${p2(m)}-01`, anEnd(y, m)];
}
// a ratio beyond ±300% (revenue tiny next to costs) says nothing useful on screen: «غير ذي دلالة»; exports keep the raw figure (review 2026-12-09)
const anFmt = (v, f) => v == null || v === '' ? '—' : f === 'money' ? money(v) : f === 'pct' ? (Math.abs(n0(v)) > 300 ? tr('غير ذي دلالة') : r2(n0(v)) + '%') : f === 'num' ? String(r2(n0(v))) : String(v);
const anChg = (v, p) => p == null || n0(p) === 0 ? null : r2((n0(v) - n0(p)) / Math.abs(n0(p)) * 100);
const anNm = x => (LANG === 'en' && x.name_en) || uN(x.name);

// the attention indicators' targets: the company's own (0304, «أهداف المؤشرات»), else the earlier defaults
const AN_TG = [['payroll_ratio', 'تكلفة الرواتب من الإيرادات (حد أعلى %)', 40], ['top_customer', 'حصة أكبر عميل من المبيعات (حد أعلى %)', 30], ['turnover', 'معدل الدوران في الفترة (حد أعلى %)', 10],
  ['margin', 'هامش صافي الربح (حد أدنى %)', null], ['gross_margin', 'هامش الربح الإجمالي (حد أدنى %)', null], ['dso', 'أيام التحصيل (حد أعلى)', null],
  ['saudi', 'نسبة نطاقات الموزونة (حد أدنى %)', null], ['budget_var', 'تجاوز المصروفات للموازنة (حد أعلى %)', null], ['net_sales_growth', 'نمو صافي المبيعات (حد أدنى %)', null]];
const anTarget = k => { const v = ((S.company || {}).kpi_targets || {})[k]; return v != null && v !== '' ? n0(v) : (AN_TG.find(x => x[0] === k) || [])[2]; };
// the screen behind a figure (0304: every figure opens the documents or the report it adds up)
const anQ = (d, o) => new URLSearchParams(Object.assign({ from: d.from, to: d.to }, o || {})).toString();
// the model: sections → KPIs, notes, charts and tables (labels stay Arabic here and are translated when shown or exported)
function anModel(d, lt) {
  const S_ = [], ltn = {}; (lt || []).forEach(l => ltn[l.code] = LANG === 'en' ? l.name_en : l.name_ar);
  const mon = m => m.slice(2);
  const K = (l, v, f, p, inv, sp, h, sub) => ({ l, v, f, p, inv, sp, h, sub });
  const TG = anTarget, q = o => anQ(d, o);
  const col = (arr, k) => (arr || []).map(x => n0(x[k]));   // pluck a monthly series for a sparkline
  if (d.exec) { const x = d.exec, notes = [];
    if (x.revenue_prev > 0) notes.push(['الإيرادات مقارنة بالفترة السابقة', anChg(x.revenue, x.revenue_prev), 'pct', anChg(x.revenue, x.revenue_prev) >= 0]);
    if (x.margin != null && TG('margin') == null) notes.push(['هامش صافي الربح', x.margin, 'pct', x.margin >= 0]);
    if (x.payroll_ratio != null) notes.push(['تكلفة الرواتب من الإيرادات', x.payroll_ratio, 'pct', x.payroll_ratio <= TG('payroll_ratio'), TG('payroll_ratio')]);
    if (x.margin != null && TG('margin') != null) notes.push(['هامش صافي الربح مقابل الهدف', x.margin, 'pct', x.margin >= TG('margin'), TG('margin')]);
    if (x.gross_margin != null && TG('gross_margin') != null) notes.push(['هامش الربح الإجمالي مقابل الهدف', x.gross_margin, 'pct', x.gross_margin >= TG('gross_margin'), TG('gross_margin')]);
    if (x.ar > 0 && x.revenue > 0) { const dso = Math.round(x.ar / x.revenue * ((new Date(d.to) - new Date(d.from)) / 864e5 + 1)); notes.push(['أيام التحصيل التقريبية (DSO)', dso, 'num', TG('dso') == null ? null : dso <= TG('dso'), TG('dso')]); }
    if (x.budget && n0(x.budget.exp) > 0) { const ov = r2((n0(x.expenses) - n0(x.budget.exp)) / n0(x.budget.exp) * 100); notes.push(['المصروفات مقابل الموازنة (الفرق %)', ov, 'pct', TG('budget_var') == null ? ov <= 0 : ov <= TG('budget_var'), TG('budget_var')]); }
    const bu = x.budget, vd = x.vat_due, vc = x.vat_cur;
    S_.push({ k: 'exec', t: 'نظرة عامة', kpis: [K('الإيرادات', x.revenue, 'money', x.revenue_prev, 0, col(x.months, 'revenue'), '#/reports?' + q({ r: 'is' })), K('المصروفات', x.expenses, 'money', x.expenses_prev, 1, col(x.months, 'expenses'), '#/reports?' + q({ r: 'is' })), K('صافي الربح', x.profit, 'money', x.profit_prev, 0, col(x.months, 'profit'), '#/reports?' + q({ r: 'is' })),
      ...(bu ? [K('الإيرادات مقابل الموازنة', x.revenue, 'money', null, 0, null, '#/budgets?y=' + String(d.to).slice(0, 4) + '&to=' + +String(d.to).slice(5, 7), ['الموازنة', bu.rev]),
        K('المصروفات مقابل الموازنة', x.expenses, 'money', null, 1, null, '#/budgets?y=' + String(d.to).slice(0, 4) + '&to=' + +String(d.to).slice(5, 7), ['الموازنة', bu.exp])] : []),
      // 0371: nothing due for a period that ended before the company joined
      ...(vd && !(n0(vd.net) === 0 && String((S.company || {}).created_at || '').slice(0, 10) > String(vd.due)) ? [K('ضريبة القيمة المضافة المستحقة', vd.net, 'money', null, 1, null, '#/reports?' + new URLSearchParams({ r: 'vat', from: vd.from, to: vd.to }), ['آخر موعد', vd.due, 'date'])] : []),
      ...(vc ? [K('ضريبة الفترة الحالية حتى اليوم', vc.net, 'money', null, 1, null, '#/reports?' + new URLSearchParams({ r: 'vat', from: vc.from, to: today() }), ['تستحق في', vc.due, 'date'])] : []),
      K('هامش الربح', x.margin, 'pct', null, 0, null, '#/reports?' + q({ r: 'is' })), K('هامش الربح الإجمالي', x.gross_margin, 'pct', null, 0, null, '#/reports?' + q({ r: 'is' })), K('تكلفة الرواتب', x.payroll, 'money', x.payroll_prev, 1, null, '#/payroll'), K('الرواتب من الإيرادات', x.payroll_ratio, 'pct'),
      K('النقد في البنك والصندوق', x.cash, 'money', x.cash_prev, 0, null, '#/reports?r=ledger&code=1120&' + q()), K('ذمم العملاء', x.ar, 'money', null, 0, null, '#/reports?r=ar&to=' + (d.to > today() ? today() : d.to)), K('ذمم الموردين', x.ap, 'money', null, 0, null, '#/reports?r=ap&to=' + (d.to > today() ? today() : d.to)), K('قيمة المخزون', x.inventory, 'money', null, 0, null, '#/items'),
      K('عدد الموظفين', x.headcount, 'num', null, 0, null, '#/employees'), K('الإيراد لكل موظف', x.rev_per_emp, 'money')], notes,
      charts: [{ t: 'الإيرادات والمصروفات شهريا', bars: x.months.map(m => ({ label: mon(m.m), values: [m.revenue, m.expenses] })), series: ['الإيرادات', 'المصروفات'], f: 'money' }],
      tables: [{ t: 'الأداء الشهري', cols: [['الشهر'], ['الإيرادات', 'money'], ['المصروفات', 'money'], ['صافي الربح', 'money']], rows: x.months.map(m => [m.m, m.revenue, m.expenses, m.profit]) }] }); }
  if (d.finance) { const x = d.finance, ag = a => [n0(a && a.cur), n0(a && a.d30), n0(a && a.d60), n0(a && a.d90), n0(a && a.over)], vq = '#/reports?' + q({ r: 'vat' });
    S_.push({ k: 'finance', t: 'المالية', kpis: [K('ضريبة المخرجات', x.vat.output, 'money', null, 0, null, vq), K('ضريبة المدخلات', x.vat.input, 'money', null, 0, null, vq), K('صافي الضريبة المستحقة', n0(x.vat.output) - n0(x.vat.input), 'money', null, 0, null, vq),
      K('ذمم عملاء متأخرة أكثر من 90 يوما', ag(x.ar_aging)[4], 'money', null, 1, null, '#/reports?r=ar&to=' + (d.to > today() ? today() : d.to)), K('ذمم موردين متأخرة أكثر من 90 يوما', ag(x.ap_aging)[4], 'money', null, 1, null, '#/reports?r=ap&to=' + (d.to > today() ? today() : d.to))],
      charts: [{ t: 'التدفق النقدي شهريا', bars: x.cash_flow.map(m => ({ label: mon(m.m), values: [m.in, m.out] })), series: ['داخل', 'خارج'], f: 'money' },
        { t: 'أكبر المصروفات', h: x.expense_accounts.slice(0, 10).map(a => ({ label: anNm(a), v: a.amount })), f: 'money' }],
      tables: [{ t: 'المصروفات حسب الحساب', cols: [['الحساب'], ['الاسم'], ['المبلغ', 'money']], rows: x.expense_accounts.map(a => [a.code, anNm(a), a.amount]), links: x.expense_accounts.map(a => '#/reports?' + q({ r: 'ledger', code: a.code })) },
        { t: 'أعمار الذمم', cols: [['البيان'], ['لم تستحق بعد', 'money'], ['1–30 يوما', 'money'], ['31–60', 'money'], ['61–90', 'money'], ['أكثر من 90', 'money']], rows: [[tr('ذمم العملاء'), ...ag(x.ar_aging)], [tr('ذمم الموردين'), ...ag(x.ap_aging)]],
          links: ['#/reports?r=ar&to=' + d.to, '#/reports?r=ap&to=' + d.to] },
        { t: 'التدفق النقدي', cols: [['الشهر'], ['داخل', 'money'], ['خارج', 'money'], ['الصافي', 'money']], rows: x.cash_flow.map(m => [m.m, m.in, m.out, n0(m.in) - n0(m.out)]) }] }); }
  if (d.sales) { const x = d.sales, sq = '#/sales?' + q(), net = n0(x.total) - n0(x.returns), netp = x.total_prev == null ? null : n0(x.total_prev) - n0(x.returns_prev), gm = RPX.margin(x.total, x.cost);
    const sn = []; if (x.total > 0 && x.customers.length) sn.push(['حصة أكبر عميل من المبيعات', r2(x.customers[0].total / x.total * 100), 'pct', x.customers[0].total / x.total * 100 <= TG('top_customer'), TG('top_customer')]);
    if (gm != null && TG('gross_margin') != null) sn.push(['هامش الربح الإجمالي للمبيعات', gm, 'pct', gm >= TG('gross_margin'), TG('gross_margin')]);
    if (TG('net_sales_growth') != null && netp) { const gr = RPX.chg(net, netp); if (gr != null) sn.push(['نمو صافي المبيعات', gr, 'pct', gr >= TG('net_sales_growth'), TG('net_sales_growth')]); }
    const mrow = r => [anNm(r), r.total, r.cost, n0(r.total) - n0(r.cost), RPX.margin(r.total, r.cost)];
    S_.push({ k: 'sales', t: 'المبيعات', kpis: [K('المبيعات قبل الضريبة', x.total, 'money', x.total_prev, 0, col(x.months, 'total'), sq), K('صافي المبيعات بعد المرتجعات', net, 'money', netp, 0, null, sq),
      K('هامش الربح الإجمالي', gm, 'pct', null, 0, null, '#/reports?' + q({ r: 'is' })), K('عدد الفواتير', x.count, 'num', null, 0, null, sq), K('متوسط الفاتورة', x.count ? x.total / x.count : null, 'money'),
      K('المرتجعات', x.returns, 'money', null, 1, null, sq), K('المحصّل', x.collected, 'money', null, 0, null, '#/payments'), ...(n0(x.settled) ? [K('سُوّي بلا نقد (شطب ومقاصة وخصم)', x.settled, 'money', null, 0, null, '#/payments')] : [])],
      notes: sn,
      charts: [{ t: 'المبيعات شهريا', bars: x.months.map(m => ({ label: mon(m.m), values: [m.total] })), series: ['المبيعات'], f: 'money' },
        { t: 'أكبر العملاء', h: x.customers.map(c => ({ label: anNm(c), v: c.total, href: '#/sales?' + q({ party: c.id }) })), f: 'money' }],
      tables: [{ t: 'الأصناف الأكثر مبيعا', cols: [['الصنف'], ['الكمية', 'num'], ['المبلغ', 'money']], rows: x.items.map(i => [anNm(i), i.qty, i.total]), links: x.items.map(i => '#/items') },
        { t: 'هامش الربح حسب الصنف', cols: [['الصنف'], ['المبيعات', 'money'], ['التكلفة', 'money'], ['الربح الإجمالي', 'money'], ['الهامش', 'pct']], rows: x.items.map(mrow), links: x.items.map(i => '#/items') },
        { t: 'هامش الربح حسب العميل', cols: [['العميل'], ['المبيعات', 'money'], ['التكلفة', 'money'], ['الربح الإجمالي', 'money'], ['الهامش', 'pct']], rows: x.customers.map(mrow), links: x.customers.map(c => '#/sales?' + q({ party: c.id })) },
        { t: 'أقل الأصناف هامشا', cols: [['الصنف'], ['المبيعات', 'money'], ['التكلفة', 'money'], ['الربح الإجمالي', 'money'], ['الهامش', 'pct']], rows: (x.low_margin || []).map(mrow), links: (x.low_margin || []).map(i => '#/items') }] }); }
  if (d.supply) { const x = d.supply;
    S_.push({ k: 'supply', t: 'المشتريات والمخزون', kpis: [K('المشتريات قبل الضريبة', x.purchases, 'money', x.purchases_prev, 1, col(x.months, 'total'), '#/purchases?' + q()), K('المدفوع للموردين', x.paid, 'money', null, 0, null, '#/payments'), ...(n0(x.settled) ? [K('سُوّي للموردين بلا نقد (مقاصة وخصم وضريبة محتجزة)', x.settled, 'money', null, 0, null, '#/payments')] : []), K('قيمة المخزون', x.stock_value, 'money', null, 0, null, '#/items'),
      K('أصناف تحت حد الطلب', x.low_stock.length, 'num', null, 1, null, '#/demand'), K('أصناف راكدة', x.slow.length, 'num', null, 1, null, '#/predict/stock')],
      charts: [{ t: 'المشتريات شهريا', bars: x.months.map(m => ({ label: mon(m.m), values: [m.total] })), series: ['المشتريات'], f: 'money' },
        { t: 'أكبر الموردين', h: x.suppliers.map(c => ({ label: anNm(c), v: c.total, href: '#/purchases?' + q({ party: c.id }) })), f: 'money' }],
      tables: [{ t: 'أصناف تحت حد الطلب', cols: [['الرمز'], ['الصنف'], ['الكمية', 'num'], ['حد الطلب', 'num']], rows: x.low_stock.map(i => [i.code, anNm(i), i.qty, i.reorder]) },
        { t: 'أصناف راكدة (بلا مبيعات في الفترة)', cols: [['الرمز'], ['الصنف'], ['الكمية', 'num'], ['القيمة', 'money']], rows: x.slow.map(i => [i.code, anNm(i), i.qty, i.value]) }] }); }
  if (d.hr) { const x = d.hr, p = x.payroll || {}, rs = Object.entries(Object.entries(x.leavers_by_reason || {}).reduce((a, [k, v]) => { const g = EOS_REASONS[k] ? k : 'other'; a[g] = (a[g] || 0) + n0(v); return a; }, {})), lv = Object.entries(x.leave_days || {});
    // 0304: Nitaqat's weighted ratio (wage and category weights, as on the Nitaqat screen), not a raw count of Saudis
    const notes = [['نسبة نطاقات (الموزونة)', x.nit_pct, 'pct', TG('saudi') == null ? null : n0(x.nit_pct) >= TG('saudi'), TG('saudi')], ['معدل الدوران في الفترة', x.turnover, 'pct', x.turnover <= TG('turnover'), TG('turnover')]];
    if (x.headcount && p.gross) notes.push(['متوسط تكلفة الموظف في الفترة', (n0(p.gross) + n0(p.employer_gosi)) / x.headcount, 'money', null]);
    S_.push({ k: 'hr', t: 'الموارد البشرية', kpis: [K('عدد الموظفين', x.headcount, 'num', x.headcount_start, 0, null, '#/employees'), K('منضمون', x.joiners, 'num', null, 0, null, '#/employees'), K('مغادرون', x.leavers, 'num', null, 1, null, '#/employees'), K('معدل الدوران', x.turnover, 'pct', null, 1),
      K('نسبة نطاقات (الموزونة)', x.nit_pct, 'pct', null, 0, null, '#/nitaqat'), K('السعوديون (عدد)', x.saudi, 'num', null, 0, null, '#/nitaqat'), K('النساء', x.female, 'num'), K('متوسط مدة الخدمة (سنة)', x.tenure, 'num'), K('أيام الغياب', x.absent_days, 'num', null, 1),
      K('ساعات التأخير', x.late_hours, 'num', null, 1, null, '#/att'), K('ساعات العمل الإضافي', x.ot_hours, 'num', null, 0, null, '#/att'), K('إجمالي الرواتب', p.gross, 'money', null, 0, null, '#/payroll'), K('تأمينات المنشأة', p.employer_gosi, 'money', null, 0, null, '#/payroll'), K('الاستقطاعات', p.deductions, 'money', null, 0, null, '#/payroll')], notes,
      charts: [{ t: 'أيام الإجازات حسب النوع', h: lv.map(([k, v]) => ({ label: ltn[k] || k, v })), f: 'num', donut: 1 }, { t: 'المغادرون حسب السبب', h: rs.map(([k, v]) => ({ label: tr(EOS_REASONS[k] || 'أخرى'), v })), f: 'num', donut: 1 }],
      tables: [{ t: 'الإجازات حسب النوع', cols: [['النوع'], ['الأيام', 'num']], rows: lv.map(([k, v]) => [ltn[k] || k, v]) },
        { t: 'المغادرون حسب السبب', cols: [['السبب'], ['العدد', 'num']], rows: rs.map(([k, v]) => [tr(EOS_REASONS[k] || 'أخرى'), v]) },
        { t: 'الرواتب في الفترة', cols: [['البيان'], ['المبلغ', 'money']], rows: [[tr('الإجمالي'), p.gross], [tr('العمل الإضافي'), p.overtime], [tr('الاستقطاعات'), p.deductions], [tr('الصافي'), p.net], [tr('تأمينات المنشأة'), p.employer_gosi]] }] }); }
  if (d.departments && d.departments.length) { const x = d.departments, dn = r => r.name === '—' ? tr('بلا قسم') : anNm(r);
    S_.push({ k: 'departments', t: 'الأقسام', kpis: [K('عدد الأقسام', x.filter(r => r.name !== '—').length, 'num'), K('أعلى تكلفة', x.length ? dn(x.slice().sort((a, b) => b.cost - a.cost)[0]) : null, 'txt')],
      charts: [{ t: 'تكلفة الأقسام', h: x.map(r => ({ label: dn(r), v: r.cost })), f: 'money' }, { t: 'الموظفون حسب القسم', h: x.map(r => ({ label: dn(r), v: r.headcount })), f: 'num' }],
      tables: [{ t: 'مقارنة الأقسام', cols: [['القسم'], ['الموظفون', 'num'], ['السعوديون', 'num'], ['المغادرون', 'num'], ['متوسط الأجر', 'money'], ['التكلفة', 'money'], ['أيام الغياب', 'num'], ['ساعات التأخير', 'num'], ['ساعات إضافية', 'num'], ['أيام الإجازات', 'num']],
        rows: x.map(r => [dn(r), r.headcount, r.saudi, r.leavers, r.avg_wage, r.cost, r.absent_days, r.late_hours, r.ot_hours, r.leave_days]) }] }); }
  if (d.team && d.team.length) { const x = d.team;
    S_.push({ k: 'team', t: 'فريقي', kpis: [K('أعضاء الفريق', x.length, 'num'), K('ساعات التأخير', x.reduce((a, r) => a + n0(r.late_hours), 0), 'num', null, 1), K('طلبات بانتظار الاعتماد', x.reduce((a, r) => a + n0(r.pending), 0), 'num', null, 1)],
      charts: [{ t: 'ساعات التأخير', h: x.map(r => ({ label: anNm({ name: r.name, name_en: r.name_en }), v: r.late_hours })), f: 'num' }],
      tables: [{ t: 'فريقي', cols: [['الموظف'], ['أيام الحضور', 'num'], ['ساعات التأخير', 'num'], ['ساعات إضافية', 'num'], ['أيام الإجازات', 'num'], ['طلبات معلقة', 'num']],
        rows: x.map(r => [anNm({ name: r.name, name_en: r.name_en }), r.present, r.late_hours, r.ot_hours, r.leave_days, r.pending]) }] }); }
  return S_;
}

// the four figures that open each dashboard; the rest come under the charts
const DASH_K = { exec: ['الإيرادات', 'المصروفات', 'صافي الربح', 'النقد في البنك والصندوق'], hr: ['عدد الموظفين', 'نسبة نطاقات (الموزونة)', 'معدل الدوران', 'إجمالي الرواتب'] };
const anFmtS = (v, f) => f === 'money' ? moneyS(v) : anFmt(v, f);
// dash (owner's decision 2026-12-27): the analysis first, amounts in short, the whole amount in the figure's title and behind the click
function anSectionHtml(s, cmpLbl, dash) {
  const F = dash ? anFmtS : anFmt;
  const pl = tr(cmpLbl || 'السابقة');
  const kpi = k => { const c = anChg(k.v, k.p), good = c == null ? null : (c >= 0) !== !!k.inv;
    const sub = k.sub ? `<div class="small muted">${esc(tr(k.sub[0]))}: <span class="num">${esc(k.sub[2] === 'date' ? fdate(k.sub[1]) : F(k.sub[1], k.f))}</span>${k.sub[2] !== 'date' && n0(k.sub[1]) ? ` · <span class="${(n0(k.v) >= n0(k.sub[1])) !== !!k.inv ? 'ok' : 'bad'}">${esc(r2((n0(k.v) - n0(k.sub[1])) / Math.abs(n0(k.sub[1])) * 100) + '%')}</span>` : ''}</div>` : '';
    // the trend line only when there is a trend (3+ periods with figures); «السابقة» only when the previous period had one
    const sp = dash && k.sp && k.sp.filter(v => n0(v) !== 0).length >= 3 ? `<div class="dsp">${sparkline(k.sp, good === false ? 'var(--bad)' : good ? 'var(--ok)' : 'var(--accent)')}</div>` : (k.sp && k.sp.filter(v => n0(v) !== 0).length >= 3) ? `<div style="margin-top:6px">${sparkline(k.sp, good === false ? 'var(--bad)' : good ? 'var(--ok)' : 'var(--accent)')}</div>` : '';
    const tag = k.h ? `a href="${esc(k.h)}" title="${esc((dash && k.f === 'money' ? anFmt(k.v, k.f) + ' · ' : '') + tr('افتح ما وراء الرقم'))}"` : 'div' + (dash && k.f === 'money' ? ` title="${esc(anFmt(k.v, k.f))}"` : '');
    return `<${tag} class="card kpi"><div class="muted small">${esc(tr(k.l))}${k.h ? ' <span class="muted">↗</span>' : ''}</div><div class="v num">${esc(F(k.v, k.f))}</div>${k.p != null && n0(k.p) !== 0 ? `<div class="small ${good === false ? 'bad' : good ? 'ok' : 'muted'}">${c == null ? '' : (c >= 0 ? '▲ ' : '▼ ') + Math.abs(c) + '% '}<span class="muted">${esc(pl)}: <span class="num">${esc(F(k.p, k.f))}</span></span></div>` : ''}${sub}${sp}</${k.h ? 'a' : 'div'}>`; };
  const chart = c => `<div class="card"><h2>${esc(tr(c.t))}</h2>${c.h ? (c.h.length ? (c.donut ? donut(c.h, v => F(v, c.f)) : hbars(c.h, v => F(v, c.f))) : `<p class="muted small">${esc(tr('لا توجد بيانات'))}</p>`)
    : c.bars.length ? barChart(c.bars.map(b => ({ label: b.label, values: b.values.map(v => Math.max(0, n0(v))) })), c.series.map((n, i) => ({ name: n, color: AN_C[i] })), { fmt: v => F(v, c.f) }) : `<p class="muted small">${esc(tr('لا توجد بيانات'))}</p>`}</div>`;
  // 0333: a click on a column title sorts the table (rptnw.js, table[data-srt]); numbers sort by their raw value (data-v)
  const table = t => `<div class="card"><h2>${esc(tr(t.t))}</h2>${t.rows.length ? `<div class="tw"><table data-srt><thead><tr>${t.cols.map(c => `<th tabindex="0" aria-sort="none"${c[1] ? ' class="r"' : ''}>${esc(tr(c[0]))}</th>`).join('')}</tr></thead><tbody>
      ${t.rows.map((r, ri) => `<tr>${r.map((v, i) => `<td${t.cols[i][1] ? ` class="r num" data-v="${esc(v == null ? '' : v)}"` : ''}>${i === 0 && t.links && t.links[ri] ? `<a href="${esc(t.links[ri])}">${esc(anFmt(v, t.cols[i][1]))}</a>` : esc(anFmt(v, t.cols[i][1]))}</td>`).join('')}</tr>`).join('')}</tbody></table></div>` : `<p class="muted small">${esc(tr('لا توجد بيانات'))}</p>`}</div>`;
  const note = n => `<div style="margin:6px 0"><div class="row small" style="gap:8px"><span class="${n[3] === false ? 'bad' : n[3] ? 'ok' : 'muted'}">●</span><span style="flex:1">${esc(tr(n[0]))}</span><b class="num">${esc(anFmt(n[1], n[2]))}</b>${n[4] != null ? `<span class="muted" style="min-width:70px;text-align:end">${esc(tr('الهدف'))} <span class="num">${esc(anFmt(n[4], n[2]))}</span></span>` : ''}</div>${n[4] != null ? bullet(n[1], n[4], { fmt: v => anFmt(v, n[2]), good: n[3] }) : ''}</div>`;
  const notes = (s.notes || []).length ? `<div class="card"><h2>${esc(tr('مؤشرات تستحق الانتباه'))}</h2>${s.notes.map(note).join('')}</div>` : '';
  if (dash && s.charts.length && s.kpis.length > 5) {
    const pick = (DASH_K[s.k] || []).map(l => s.kpis.find(k => k.l === l)).filter(Boolean), top = pick.length === 4 ? pick : s.kpis.slice(0, 4), rest = s.kpis.filter(k => !top.includes(k));
    return `<section class="ansec" data-an="${s.k}"><h2 class="anh">${esc(tr(s.t))}</h2><div class="grid dk">${top.map(kpi).join('')}</div>
      <div class="dc">${s.charts.map(chart).join('')}${notes}</div><h2 class="dkh">${esc(tr('أرقام أخرى'))}</h2><div class="grid">${rest.map(kpi).join('')}</div></section>`;
  }
  if (dash && s.charts.length) return `<section class="ansec" data-an="${s.k}"><h2 class="anh">${esc(tr(s.t))}</h2><div class="grid dk">${s.kpis.map(kpi).join('')}</div><div class="dc">${s.charts.map(chart).join('')}${notes}</div></section>`;
  return `<section class="ansec" data-an="${s.k}"><h2 class="anh">${esc(tr(s.t))}</h2><div class="grid">${s.kpis.map(kpi).join('')}</div>${notes}
    <div class="grid" style="grid-template-columns:repeat(auto-fit,minmax(min(320px,100%),1fr))">${s.charts.map(chart).join('')}</div>${s.tables.map(table).join('')}</section>`;
}

/* ----- exports ----- */
// flat rows per section: a KPI table and every data table, with headers translated
function anFlat(model) {
  const out = [];
  for (const s of model) {
    out.push({ name: tr(s.t), rows: [[tr('المؤشر'), tr('القيمة'), tr('الفترة السابقة'), tr('التغير %')], ...s.kpis.map(k => [tr(k.l), k.f === 'txt' ? String(k.v ?? '') : k.v == null ? '' : r2(n0(k.v)), k.p == null ? '' : r2(n0(k.p)), anChg(k.v, k.p) ?? '']),
      ...(s.notes || []).map(n => [tr(n[0]), r2(n0(n[1])), '', ''])] });
    s.tables.forEach(t => out.push({ name: tr(t.t), rows: [t.cols.map(c => tr(c[0])), ...t.rows.map(r => r.map((v, i) => t.cols[i][1] ? (v == null ? '' : r2(n0(v))) : String(v ?? '')))] }));
  }
  return out;
}
const anCsvCell = v => { const t = String(csvSafe(v)); return /[",\n\r]/.test(t) ? '"' + t.replace(/"/g, '""') + '"' : t; };
const anCsv = flat => '\ufeff' + flat.map(s => [[s.name], ...s.rows].map(r => r.map(anCsvCell).join(',')).join('\r\n')).join('\r\n\r\n');
function anWord(model, title, sub) {
  const rtl = LANG !== 'en', e = esc, cell = 'border:1px solid #cbd5e1;padding:4px 6px';
  const tblH = (head, rows, numCols) => `<table style="border-collapse:collapse;width:100%;margin:6px 0 14px"><tr>${head.map(h => `<th style="${cell};background:#eef2f7">${e(h)}</th>`).join('')}</tr>${rows.map(r => `<tr>${r.map((v, i) => `<td style="${cell}${numCols[i] ? ';text-align:' + (rtl ? 'left' : 'right') : ''}">${e(v)}</td>`).join('')}</tr>`).join('')}</table>`;
  const body = model.map(s => `<h2 style="color:#1e3a8a;border-bottom:2px solid #1e3a8a">${e(tr(s.t))}</h2>`
    + tblH([tr('المؤشر'), tr('القيمة'), tr('الفترة السابقة'), tr('التغير %')], s.kpis.map(k => { const c = anChg(k.v, k.p); return [tr(k.l), anFmt(k.v, k.f), k.p == null ? '' : anFmt(k.p, k.f), c == null ? '' : c + '%']; }), [0, 1, 1, 1])
    + ((s.notes || []).length ? `<p><b>${e(tr('مؤشرات تستحق الانتباه'))}</b></p><ul>${s.notes.map(n => `<li>${e(tr(n[0]))}: ${e(anFmt(n[1], n[2]))}</li>`).join('')}</ul>` : '')
    + s.tables.filter(t => t.rows.length).map(t => `<h3>${e(tr(t.t))}</h3>` + tblH(t.cols.map(c => tr(c[0])), t.rows.map(r => r.map((v, i) => anFmt(v, t.cols[i][1]))), t.cols.map(c => !!c[1]))).join('')).join('');
  const html = `<html xmlns:o="urn:schemas-microsoft-com:office:office" xmlns:w="urn:schemas-microsoft-com:office:word" xmlns="http://www.w3.org/TR/REC-html40"><head><meta charset="utf-8"><title>${e(title)}</title>
    <style>body{font-family:Arial,sans-serif;font-size:11pt;direction:${rtl ? 'rtl' : 'ltr'}}@page{size:A4;margin:2cm}</style></head><body dir="${rtl ? 'rtl' : 'ltr'}"><h1>${e(title)}</h1><p>${e(sub)}</p>${body}</body></html>`;
  return new Blob(['﻿', html], { type: 'application/msword' });
}
// one PNG with every chart, drawn on a canvas (no external library)
async function anPng(model, title, sub) {
  const charts = model.flatMap(s => s.charts.filter(c => c.h ? c.h.length : c.bars.length).map(c => ({ ...c, sec: tr(s.t) })));
  const W = 1200, P = 32, font = '"IBM Plex Sans Arabic", Arial, sans-serif', rtl = LANG !== 'en';
  const hOf = c => c.h ? 60 + Math.min(c.h.length, 15) * 30 : 330;
  const H = 110 + charts.reduce((a, c) => a + hOf(c) + 24, 0) + (charts.length ? 0 : 60);
  const cv = document.createElement('canvas'); cv.width = W; cv.height = H; const g = cv.getContext('2d');
  try { await document.fonts.ready; } catch (_) { }
  g.fillStyle = '#ffffff'; g.fillRect(0, 0, W, H); g.direction = rtl ? 'rtl' : 'ltr';
  const txt = (s, x, y, { sz = 14, c = '#0f172a', b = false, al = 'start' } = {}) => { g.font = `${b ? '700 ' : ''}${sz}px ${font}`; g.fillStyle = c; g.textAlign = al; g.fillText(s, x, y); };
  const sx = rtl ? W - P : P;
  txt(title, sx, 46, { sz: 24, b: true }); txt(sub, sx, 76, { sz: 14, c: '#64748b' });
  let y = 110;
  if (!charts.length) txt(tr('لا توجد بيانات'), sx, y + 20, { c: '#64748b' });
  for (const c of charts) {
    const h = hOf(c); g.strokeStyle = '#e2e8f0'; g.lineWidth = 1; g.strokeRect(P / 2, y, W - P, h);
    txt(c.sec + ' · ' + tr(c.t), sx, y + 30, { sz: 16, b: true });
    if (c.h) {
      const rows = c.h.slice(0, 15), max = Math.max(1, ...rows.map(r => n0(r.v))), lw = 260, bw = W - 2 * P - lw - 140;
      rows.forEach((r, i) => { const yy = y + 56 + i * 30, w = Math.max(1, n0(r.v) / max * bw);
        txt(String(r.label).slice(0, 34), rtl ? W - P : P, yy + 14, { sz: 13 });
        g.fillStyle = '#e2e8f0'; g.fillRect(rtl ? W - P - lw - bw : P + lw, yy + 2, bw, 14); g.fillStyle = AN_C[0]; g.fillRect(rtl ? W - P - lw - w : P + lw, yy + 2, w, 14);
        txt(anFmt(r.v, c.f), rtl ? P : W - P, yy + 14, { sz: 13, b: true, al: rtl ? 'left' : 'right' }); });
    } else {
      const bars = c.bars, ns = c.series.length, max = Math.max(1, ...bars.flatMap(b => b.values.map(v => Math.max(0, n0(v))))), top = y + 70, ch = 210, L = P + 70, R = W - P;
      const gw = (R - L) / bars.length, bw = Math.max(3, Math.min(40, (gw - 10) / ns));
      g.direction = 'ltr';
      [0, .5, 1].forEach(f => { const yy = top + ch - f * ch; g.strokeStyle = '#eef2f7'; g.beginPath(); g.moveTo(L, yy); g.lineTo(R, yy); g.stroke(); txt(Math.round(max * f).toLocaleString('en'), L - 8, yy + 4, { sz: 11, c: '#64748b', al: 'right' }); });
      bars.forEach((b, i) => { const x0 = L + i * gw + (gw - bw * ns) / 2;
        b.values.forEach((v, k) => { const bh = Math.max(0, n0(v)) / max * ch; g.fillStyle = AN_C[k]; g.fillRect(x0 + k * bw, top + ch - bh, bw - 2, bh); });
        txt(b.label, L + i * gw + gw / 2, top + ch + 18, { sz: 11, c: '#64748b', al: 'center' }); });
      let lx = L; c.series.forEach((n, k) => { g.fillStyle = AN_C[k]; g.fillRect(lx, y + 44, 12, 12); txt(tr(n), lx + 18, y + 55, { sz: 12 }); g.font = `12px ${font}`; lx += 40 + g.measureText(tr(n)).width; });
      g.direction = rtl ? 'rtl' : 'ltr';
    }
    y += h + 24;
  }
  return new Promise(res => cv.toBlob(res, 'image/png'));
}

// «زائدة» 2026-12-22: the analytics are a view of the interactive report (#/report?v=an); #/analytics still opens them there
const AN_BASE = '#/report?v=an&';
const anRepSeg = on => (isHR() || isFin() || has('manager')) ? `<div class="seg" style="margin-bottom:12px;flex-wrap:wrap"><a href="#/report" class="${on ? '' : 'on'}">${esc(tr('التقرير بالفترة'))}</a><a href="#/report?v=an" class="${on ? 'on' : ''}">${esc(tr('المؤشرات حسب القسم'))}</a></div>` : '';
VIEWS['#/analytics'] = async () => { const x = location.hash.split('?')[1]; location.replace('#/report?v=an' + (x ? '&' + x : '')); };
async function anView(page) {
  const p = new URLSearchParams(location.hash.split('?')[1] || ''), pre = p.get('p') || 'm', cmp = p.get('c') === 'ly' ? 'ly' : 'prev';
  let [from, to] = pre === 'c' && p.get('f') && p.get('t') ? [p.get('f'), p.get('t')] : anPreset(pre);
  const [d, lt] = await Promise.all([db.rpc('company_analytics', { p_company: S.cid, p_from: from, p_to: to, p_cmp: cmp }), LEAVE_TYPES().catch(() => [])]);
  await anHrRef(d, from, to);   // 0342: the HR figures from the one reference every HR screen shows
  const model = anModel(d, lt), tab = model.some(s => s.k === p.get('tab')) ? p.get('tab') : (model[0] || {}).k, cl = cmp === 'ly' ? 'العام الماضي' : 'السابقة';
  const go = o => { const q = new URLSearchParams({ p: pre, ...(pre === 'c' ? { f: from, t: to } : {}), ...(tab ? { tab } : {}), ...(cmp === 'ly' ? { c: 'ly' } : {}), ...o }); location.hash = AN_BASE + q; };
  const title = tr('التحليلات') + ' · ' + S.company.name, sub = `${tr('الفترة')}: ${fdate(from)} – ${fdate(to)} · ${tr(cmp === 'ly' ? 'مقارنة بنفس الفترة من العام الماضي' : 'مقارنة مع')} ${fdate(d.prev_from)} – ${fdate(d.prev_to)}`;
  const fn = ext => `waad-analytics-${from}_${to}.${ext}`;
  const P_ = [['m', 'هذا الشهر'], ['lastm', 'الشهر الماضي'], ['q', 'هذا الربع'], ['y', 'هذه السنة'], ['ly', 'السنة الماضية'], ['l12', 'آخر 12 شهرا'], ['c', 'فترة مخصصة']];
  page.innerHTML = `${anRepSeg(1)}<div class="head"><div><h1>${esc(tr('التحليلات'))}</h1><div class="muted small">${esc(sub)}</div></div>
      <div class="row"><select id="anp" style="width:auto">${P_.map(([k, l]) => opt(k, tr(l), pre)).join('')}</select>
        <select id="ancm" style="width:auto" aria-label="${esc(tr('المقارنة مع'))}">${opt('prev', tr('مقارنة بالفترة السابقة'), cmp)}${opt('ly', tr('مقارنة بنفس الفترة من العام الماضي'), cmp)}</select>
        ${has('owner', 'admin') ? `<button type="button" class="btn" id="antg">${esc(tr('أهداف المؤشرات'))}</button>` : ''}
        <span id="anc" class="row" ${pre === 'c' ? '' : 'hidden'}><input type="date" id="anf" value="${from}" style="width:auto"><input type="date" id="ant" value="${to}" style="width:auto"><button class="btn" id="ango">${esc(tr('عرض'))}</button></span></div></div>
    ${model.length ? `<div class="card row" style="gap:6px;flex-wrap:wrap"><b class="small">${esc(tr('تصدير'))}:</b>
        <button class="btn sm" data-ex="pdf">PDF</button><button class="btn sm" data-ex="xlsx">Excel</button><button class="btn sm" data-ex="csv">CSV</button><button class="btn sm" data-ex="doc">Word</button><button class="btn sm" data-ex="png">${esc(tr('صورة PNG'))}</button>
        <label class="small row" style="gap:4px;margin:0"><input type="checkbox" id="anall" checked style="width:auto">${esc(tr('كل الأقسام'))}</label></div>
      <div class="tabs" role="tablist" style="flex-wrap:wrap">${model.map(s => `<button class="tab ${s.k === tab ? 'on' : ''}" data-tab="${s.k}">${esc(tr(s.t))}</button>`).join('')}</div>
      <div id="anbody">${model.map(s => anSectionHtml(s, cl)).join('')}</div>`
    : `<div class="note">${esc(tr('لا توجد تحليلات متاحة لصلاحياتك.'))}</div>`}`;
  $$('[data-an]', page).forEach(x => x.hidden = x.dataset.an !== tab);
  $('#anp', page).onchange = ev => { if (ev.target.value === 'c') { $('#anc', page).hidden = false; return; } location.hash = AN_BASE + new URLSearchParams({ p: ev.target.value, ...(tab ? { tab } : {}) }); };
  $('#ancm', page).onchange = ev => go({ c: ev.target.value });
  if ($('#antg', page)) $('#antg', page).onclick = () => kpiTargetsDlg();
  $('#ango', page).onclick = () => { const f = $('#anf', page).value, t = $('#ant', page).value; if (!f || !t || t < f) return toast(tr('حدد الفترة')); go({ p: 'c', f, t }); };
  $$('[data-tab]', page).forEach(b => b.onclick = () => go({ tab: b.dataset.tab }));
  $$('[data-ex]', page).forEach(b => b.onclick = async () => {
    const sel = $('#anall', page).checked ? model : model.filter(s => s.k === tab), k = b.dataset.ex;
    try {
      if (k === 'pdf') { toast(tr('تفتح نافذة الطباعة، اختر «حفظ بصيغة PDF»')); const box = document.createElement('div'); box.innerHTML = `<p class="muted small">${esc(sub)}</p>` + sel.map(x => anSectionHtml(x, cl)).join(''); return printBlock(box, title); }
      if (k === 'xlsx') return anSave(xlsxBook(anFlat(sel)), fn('xlsx'));
      if (k === 'csv') return anSave(new Blob([anCsv(anFlat(sel))], { type: 'text/csv;charset=utf-8' }), fn('csv'));
      if (k === 'doc') return anSave(anWord(sel, title, sub), fn('doc'));
      if (k === 'png') return anSave(await anPng(sel, title, sub), fn('png'));
    } catch (er) { toast(er.message); }
  });
};

/* ----- dashboards: the owner's home shows the overview; each menu section opens its own (#/dash/finance, sales, supply)
   with its numbers and charts for a chosen period — the detailed tables stay in «التحليلات» ----- */
const DASH_P = [['m', 'هذا الشهر'], ['lastm', 'الشهر الماضي'], ['q', 'هذا الربع'], ['y', 'هذه السنة'], ['l12', 'آخر 12 شهرا']];
async function dashExec(s, d, from, to) {
  const br = S.nBranches > 1 ? (await db.rpc('branch_summary', { p_company: S.cid, p_from: from, p_to: to }).catch(() => [])).filter(r => n0(r.revenue) > 0) : [];   // the books' revenue without VAT, so the ring adds up to the figure above it
  const cu = ((d.sales || {}).customers || []).filter(c => n0(c.total) > 0), ex = ((d.finance || {}).expense_accounts || []).filter(a => n0(a.amount) > 0);
  if (br.length > 1) s.charts.push({ t: 'المبيعات حسب الفرع', h: br.map(r => ({ label: r.branch_id ? anNm(r) : tr('بلا فرع'), v: r.revenue })), f: 'money', donut: 1 });
  else if (cu.length > 1) s.charts.push({ t: 'أكبر العملاء', h: cu.slice(0, 5).map(c => ({ label: anNm(c), v: c.total, href: '#/sales?' + anQ(d, { party: c.id }) })), f: 'money' });
  if (ex.length > 1) s.charts.push({ t: 'أكبر المصروفات', h: ex.slice(0, 6).map(a => ({ label: anNm(a), v: a.amount, href: '#/reports?' + anQ(d, { r: 'ledger', code: a.code }) })), f: 'money' });
}
async function dashSection(box, k, title) {
  if (k === 'branches') return dashBranches(box, title);
  if (k === 'group') return dashGroup(box, title);
  const pre = LS.get('waad.odp') || 'y', [from, to] = anPreset(pre), cmp = LS.get('waad.odc') === 'ly' ? 'ly' : 'prev';
  box.innerHTML = `<div class="muted small" style="margin:12px 0">${esc(tr('جاري التحميل'))}…</div>`;
  const [d, lt] = await Promise.all([db.rpc('company_analytics', { p_company: S.cid, p_from: from, p_to: to, p_cmp: cmp }), LEAVE_TYPES().catch(() => [])]);
  await anHrRef(d, from, to);   // 0342: the HR figures from the one reference every HR screen shows
  const all = anModel(d, lt), s = all.find(x => x.k === k), hrS = all.find(x => x.k === 'hr');
  // numbers two sections share: payroll and GOSI (HR and finance), medical insurance (HR and finance)
  let extra = null;
  if (k === 'finance' && hrS) { const pick = ['إجمالي الرواتب', 'تأمينات المنشأة', 'الاستقطاعات', 'ساعات العمل الإضافي', 'عدد الموظفين'];
    extra = { k: 'shared', t: 'الرواتب والتأمينات', kpis: hrS.kpis.filter(x => pick.includes(x.l)), notes: (hrS.notes || []).filter(n => /تكلفة الموظف/.test(n[0])), charts: [], tables: [] }; }
  if (k === 'finance' || k === 'hr') { const ins = await db.get('insurance_members', { company_id: 'eq.' + S.cid, status: 'eq.active', select: 'premium' }).catch(() => null);
    if (ins && ins.length) { const kp = [{ l: 'التأمين الطبي: المشمولون', v: ins.length, f: 'num' }, { l: 'التأمين الطبي: الأقساط', v: ins.reduce((a, x) => a + n0(x.premium), 0), f: 'money' }];
      extra = extra ? Object.assign(extra, { kpis: extra.kpis.concat(kp) }) : { k: 'shared', t: 'التأمين الطبي', kpis: kp, notes: [], charts: [], tables: [] }; } }
  if (k === 'exec' && s) await dashExec(s, d, from, to);
  if (!box.isConnected) return;
  box.innerHTML = `<div class="row" style="justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap;margin:${title ? '0' : '18px'} 0 6px">${title || `<h2 style="margin:0">${esc(tr(s ? s.t : 'نظرة عامة'))}</h2>`}
      <div class="row" style="gap:6px"><select class="dashp" style="width:auto" aria-label="${esc(tr('الفترة'))}">${DASH_P.map(([x, l]) => opt(x, tr(l), pre)).join('')}</select>
        <select class="dashc" style="width:auto" aria-label="${esc(tr('المقارنة مع'))}">${opt('prev', tr('بالفترة السابقة'), cmp)}${opt('ly', tr('بنفس الفترة من العام الماضي'), cmp)}</select><a class="btn sm" href="#/analytics?p=${pre}&tab=${k}${cmp === 'ly' ? '&c=ly' : ''}">${esc(tr('التحليلات الكاملة والتصدير'))}</a></div></div>
    <div class="muted small" style="margin-bottom:6px">${fdate(from)} – ${fdate(to)}</div>
    ${s ? anSectionHtml(Object.assign({}, s, { tables: [] }), cmp === 'ly' ? 'العام الماضي' : 'السابقة', true) : `<div class="note">${esc(tr('لا توجد تحليلات متاحة لصلاحياتك.'))}</div>`}${extra && extra.kpis.length ? anSectionHtml(extra, null, true) : ''}`;
  $('.dashp', box).onchange = e => { LS.set('waad.odp', e.target.value); dashSection(box, k, title).catch(() => {}); };
  $('.dashc', box).onchange = e => { LS.set('waad.odc', e.target.value); dashSection(box, k, title).catch(() => {}); };
  if (['exec', 'finance'].includes(k) && typeof depNote === 'function') { const dn = await depNote(to); if (dn && box.isConnected) { const dl = box.querySelector('.muted.small'); if (dl) dl.insertAdjacentHTML('afterend', dn); } }   // 0275
}
// which dashboards a person sees: the owner and admins all of them; otherwise the section they manage
function dashKeys() {
  const br = S.nBranches > 0 ? ['branches'] : [];   // shown once the company has branches
  const gr = S.group && (S.group.reader || has('owner', 'admin', 'finance')) ? ['group'] : [];   // the group's owner (0141), or its accountant (0320)
  if (has('owner', 'admin')) return ['exec', ...gr, ...br, 'finance', 'sales', 'supply', 'hr', 'departments'];
  const k = [];
  if (has('hr')) k.push('hr');
  if (has('finance')) k.push(...gr, 'finance', ...br);   // each department its own dashboard (0193)
  else if (has('accountant')) { k.push(...gr); if (can('reports')) k.push('finance', ...br); }   // 0371: a marketing or a sales person has the accountant role too, and got an empty dashboard
  if (navCan('sales')) k.push('sales');
  if (navCan('purch') || navCan('stock')) k.push('supply');
  if (gr.length && !k.includes('group')) k.push('group');   // 0320: the group accountant in any role
  return k;
}
// the home page shows the dashboard of one's own section (the overview for the owner)
async function ownerDash(page) {
  const k = dashKeys()[0]; if (!k) return;
  let box = $('#odash', page); if (!box) { box = document.createElement('div'); box.id = 'odash'; const gr = $('.grid', page); (gr || $('.head', page)).after(box); }
  return dashSection(box, k);
}
// «زائدة» 2026-12-22: «حصاد السنة» helps near the renewal: in the menu in January, in the subscription's last month and after it ended (#/yearreview always opens)
function yrNear() {
  const end = S.sub && S.sub.status !== 'trial' ? S.sub.sub_ends : null, left = end ? Math.round((new Date(end + 'T12:00:00Z') - new Date(today() + 'T12:00:00Z')) / 864e5) : null;
  return today().slice(5, 7) === '01' || (left != null && left <= 31) || !!(S.renew && ['grace', 'readonly'].includes(S.renew.phase));
}
const DASH_T = { exec: 'نظرة عامة', group: 'المجموعة', branches: 'الفروع', finance: 'المالية', sales: 'المبيعات', supply: 'المشتريات والمخزون', hr: 'الموارد البشرية', departments: 'الأقسام' };
VIEWS['#/dash'] = async (page, arg) => {
  const ks = dashKeys(), k = ks.includes(arg) ? arg : ks[0];
  if (!k) { page.innerHTML = `<div class="note">${esc(tr('لا توجد تحليلات متاحة لصلاحياتك.'))}</div>`; return; }
  page.innerHTML = '<div id="dsec"></div>';
  if (typeof cycleTabs === 'function') cycleTabs(page, '#/dash/' + k);   // one «لوحة التحكم» entry: the other dashboards, the report and the forecasts as tabs (route skips a screen with an argument)
  await dashSection($('#dsec', page), k, `<h1 style="margin:0">${esc(tr('لوحة التحكم'))} · ${esc(tr(DASH_T[k]))}</h1>`);
};

// «الفروع»: every branch's numbers for the period side by side, with a chart (branch_summary)
async function dashBranches(box, title) {
  const pre = LS.get('waad.odp') || 'y', [from, to] = anPreset(pre);
  box.innerHTML = `<div class="muted small" style="margin:12px 0">${esc(tr('جاري التحميل'))}…</div>`;
  const [bs, old] = await Promise.all([db.rpc('branch_summary', { p_company: S.cid, p_from: from, p_to: to }).catch(() => []), db.rpc('branch_goods_unassigned', { p_company: S.cid, p_from: from, p_to: to }).catch(() => [])]);
  const rows = bs.filter(r => r.branch_id || n0(r.sales) || n0(r.purchases) || n0(r.payroll) || n0(r.revenue) || n0(r.expense) || n0(r.headcount));
  if (!box.isConnected) return;
  const nm = r => r.branch_id ? `${r.code} · ${(LANG === 'en' && r.name_en) || uN(r.name)}` : tr('بلا فرع');
  box.innerHTML = `<div class="row" style="justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap;margin:${title ? '0' : '18px'} 0 6px">${title || `<h2 style="margin:0">${esc(tr('الفروع'))}</h2>`}
      <div class="row" style="gap:6px"><select class="dashp" style="width:auto" aria-label="${esc(tr('الفترة'))}">${DASH_P.map(([x, l]) => opt(x, tr(l), pre)).join('')}</select><a class="btn sm" href="#/branches">${esc(tr('إدارة الفروع'))}</a></div></div>
    <div class="muted small" style="margin-bottom:6px">${fdate(from)} – ${fdate(to)}</div>
    ${rows.length ? `<div class="grid" style="grid-template-columns:repeat(auto-fit,minmax(min(320px,100%),1fr))">
        <div class="card"><h2>${esc(tr('المبيعات والربح حسب الفرع'))}</h2>${barChart(rows.map(r => ({ label: r.branch_id ? r.code : '—', values: [Math.max(0, n0(r.sales)), Math.max(0, n0(r.profit))] })), [{ name: tr('المبيعات'), color: AN_C[0] }, { name: tr('صافي الربح'), color: AN_C[1] }], { fmt: v => money(v) })}</div>
        <div class="card"><h2>${esc(tr('تكلفة الرواتب حسب الفرع'))}</h2>${hbars(rows.map(r => ({ label: nm(r), v: n0(r.payroll) })), v => money(v))}</div></div>
      <div class="card">${tbl([{ t: 'الفرع', h: r => `<span data-nt>${esc(nm(r))}</span>` }, { t: 'المبيعات', r: 1, h: r => money(r.sales) }, { t: 'الفواتير', r: 1, h: r => `<span class="num">${r.sales_n}</span>` },
        { t: 'المحصّل', r: 1, h: r => money(r.collected) }, { t: 'المشتريات', r: 1, h: r => money(r.purchases) }, { t: 'الرواتب', r: 1, h: r => money(r.payroll) }, { t: 'الموظفون', r: 1, h: r => `<span class="num">${r.headcount}</span>` },
        { t: 'الإيرادات', r: 1, h: r => money(r.revenue) }, { t: 'المصروفات', r: 1, h: r => money(r.expense) }, { t: 'صافي الربح', r: 1, h: r => `<b class="${n0(r.profit) < 0 ? 'bad' : ''}">${money(r.profit)}</b>` }], rows, {})}
        ${old.length ? `<p class="note small" data-bold>${esc(tr('فواتير سابقة خرجت بضاعتها من مستودع فرع وسُجلت بلا فرع، فهي في سطر «بلا فرع»'))}: ${old.map(x => { const b = rows.find(r => r.branch_id === x.branch_id); return `<span data-nt>${esc(b ? nm(b) : '')}</span> <span class="num">${x.n}</span> · ${money(x.total)}`; }).join('، ')}</p>` : ''}
        <p class="muted small">${esc(tr('الإيرادات والمصروفات والربح من القيود المحمّلة على مركز تكلفة الفرع؛ المبيعات والمشتريات من مستندات الفرع شاملة الضريبة؛ الرواتب من مسيرات موظفيه.'))}</p></div>`
      : `<div class="note">${esc(tr('لا توجد فروع بعد.'))} <a href="#/branches">${esc(tr('إدارة الفروع'))}</a></div>`}`;
  $('.dashp', box).onchange = e => { LS.set('waad.odp', e.target.value); dashBranches(box, title).catch(() => {}); };
}

// «المجموعة» (0141): the group's companies side by side, and its consolidated income statement, balance sheet and trial
// balance — every account with each company's share and the total. Transactions between the companies are not eliminated yet.
const GROUP_V = [['sum', 'الشركات جنبا إلى جنب'], ['is', 'قائمة الدخل الموحدة'], ['bs', 'الميزانية الموحدة'], ['tb', 'ميزان المراجعة الموحد'], ['ic', 'مطابقة المعاملات بين الشركات'], ['upi', 'الربح غير المحقق في المخزون'], ['fa', 'أصول بيعت بين الشركات'], ['fx', 'العملات وأسعار الصرف'], ['own', 'الملكية وحقوق الأقلية'], ['icm', 'مطابقة الفواتير بين الشركات'], ['assoc', 'الشركات الزميلة'], ['zakat', 'الإقرار الزكوي الموحد']];
async function dashGroup(box, title) {
  const g = S.group; if (!g) { box.innerHTML = ''; return; }
  const pre = LS.get('waad.odp') || 'y', [from, to] = anPreset(pre), v = GROUP_V.some(x => x[0] === LS.get('waad.gdv')) ? LS.get('waad.gdv') : 'sum';
  box.innerHTML = `<div class="muted small" style="margin:12px 0">${esc(tr('جاري التحميل'))}…</div>`;
  const cos = g.companies || [], cname = id => (cos.find(c => c.id === id) || {}).name || '—';
  const by = (x, id) => n0((x.by_company || {})[id]);
  const coCols = cos.map(c => ({ t: c.name, r: 1, h: x => by(x, c.id) ? money(by(x, c.id)) : '' }));
  const elCol = { t: 'الاستبعادات', r: 1, h: x => n0(x.elim) ? `<span class="muted">${money(x.elim)}</span>` : '' };
  let body = '', fxInfo = null, ownInfo = null, asInfo = null, zkInfo = null;
  try {
  if (v === 'assoc') {   // 0238: associates by the equity method (IAS 28)
    const x = await db.rpc('group_assoc_list', { p_group: g.id }); asInfo = x;
    const an = id => (x.associates.find(a => a.id === id) || {}).name || '';
    body = `<div class="card"><div class="row" style="justify-content:space-between;gap:8px;flex-wrap:wrap;align-items:center"><p class="muted small" style="margin:0;max-width:680px">${esc(tr('شركة للمجموعة فيها تأثير مهم دون سيطرة (ومنها الحصة المتبقية بعد فقد السيطرة على شركة تابعة) تظهر بالتكلفة مضافا إليها حصة المجموعة من أرباحها ومطروحا منها الأرباح الموزعة المستلمة، وتتوقف الخسائر عند الصفر (معيار المحاسبة الدولي 28). إذا كانت الزميلة من شركات وعد في المجموعة تُقرأ أرباحها من دفاترها تلقائيا، وإلا تُدخل نتائجها.'))}</p>
        <button type="button" class="btn sm pri" id="gasn">+ ${esc(tr('شركة زميلة'))}</button></div></div>
      <div class="card">${tbl([{ t: 'الشركة الزميلة', h: a => `<b data-nt>${esc(a.name)}</b>${a.company_id ? ` <span class="badge">${esc(tr('من دفاترها'))}</span>` : ''}` }, { t: 'النسبة', r: 1, h: a => `<span class="num">${+a.pct}%</span>` },
        { t: 'منذ', h: a => fdate(a.from_date) }, { t: 'القيمة الأولى', r: 1, h: a => money(a.initial_carrying) }, { t: 'القيمة الآن', r: 1, h: a => money(a.carrying) },
        { t: '', h: a => `<button type="button" class="btn sm" data-gasr="${a.id}">${esc(tr('نتائج فترة'))}</button> <button type="button" class="btn sm danger" data-gasd="${a.id}">${esc(tr('حذف'))}</button>` }], x.associates, { empty: 'لا توجد شركات زميلة' })}</div>
      <div class="card"><h2>${esc(tr('نتائج الشركات الزميلة'))}</h2>${tbl([{ t: 'الشركة', h: r => `<span data-nt>${esc(an(r.associate_id))}</span>` }, { t: 'حتى تاريخ', h: r => fdate(r.period_to) },
        { t: 'صافي ربحها', r: 1, h: r => r.profit == null ? esc(tr('من دفاترها')) : money(r.profit) }, { t: 'الدخل الشامل الآخر', r: 1, h: r => money(r.oci) }, { t: 'توزيعات مستلمة', r: 1, h: r => money(r.dividends) },
        { t: '', h: r => `<button type="button" class="btn sm" data-garx="${r.id}">${esc(tr('حذف'))}</button>` }], x.results, { empty: 'لا توجد نتائج' })}</div>`;
  } else if (v === 'icm') {   // 0237: document matching between sisters by rule (invoice number = the sister's supplier reference)
    const [rows, [grow]] = await Promise.all([db.rpc('group_ic_match', { p_group: g.id, p_from: from, p_to: to }), db.get('company_groups', { id: 'eq.' + g.id, select: 'ic_tolerance' }).catch(() => [])]), cn = id => (cos.find(c => c.id === id) || {}).name || '—';
    const ST = { matched: ['مطابق', 'ok'], amount: ['فرق في المبلغ', 'bad'], missing: ['لم تسجلها الشركة المشترية', 'bad'], orphan: ['فاتورة مشتريات بلا فاتورة بيع', 'bad'], reviewed: ['تمت مراجعته', 'wait'] };
    const n = k => rows.filter(r => r.status === k).length;
    body = `<div class="card"><div class="row" style="justify-content:space-between;gap:8px;flex-wrap:wrap;align-items:end"><p class="muted small" style="margin:0;max-width:640px">${esc(tr('كل فاتورة بيع لشركة شقيقة تُطابق مع فاتورة المشتريات التي تحمل رقمها في «رقم فاتورة المورد» لدى الشقيقة، بعملة العرض، ضمن الفرق المقبول. الفرق المفهوم (مثل فاتورة تصل الشهر القادم) يُعلَّم «تمت مراجعته» مع السبب.'))}</p>
        <div class="row" style="gap:6px;align-items:end">${field('الفرق المقبول', `<input id="gict" type="number" min="0" step="0.01" style="width:110px" value="${esc(String(grow ? grow.ic_tolerance : 1))}">`)}<button type="button" class="btn sm" id="gics">${esc(tr('حفظ'))}</button></div></div>
        <div class="row" style="gap:8px;flex-wrap:wrap;margin-top:8px">${Object.entries(ST).map(([k, [t, c]]) => `<span class="badge ${n(k) && k !== 'matched' && k !== 'reviewed' ? c : ''}">${esc(tr(t))}: <span class="num">${n(k)}</span></span>`).join('')}</div></div>
      <div class="card">${tbl([{ t: 'التاريخ', h: r => fdate(r.date) }, { t: 'البائع', h: r => `<span data-nt>${esc(cn(r.seller))}</span>` }, { t: 'المشتري', h: r => `<span data-nt>${esc(cn(r.buyer))}</span>` },
        { t: 'فاتورة البيع', h: r => `<span class="num">${esc(r.doc || '—')}</span>` }, { t: 'قيمتها', r: 1, h: r => r.invoice != null ? money(r.invoice) : '—' }, { t: 'فاتورة المشتريات', h: r => `<span class="num">${esc(r.bill_no || '—')}</span>` },
        { t: 'قيمتها', r: 1, h: r => r.bill != null ? money(r.bill) : '—' }, { t: 'النتيجة', h: r => `<span class="badge ${ST[r.status][1]}">${esc(tr(ST[r.status][0]))}</span>${r.note ? `<div class="small muted">${esc(uN(r.note))}</div>` : ''}` },
        { t: '', h: r => ['amount', 'missing', 'orphan'].includes(r.status) ? `<button type="button" class="btn sm" data-icr="${esc(JSON.stringify([r.seller, r.buyer, r.doc || r.bill_no]))}">${esc(tr('مراجعة'))}</button>` : '' }], rows, { empty: 'لا توجد فواتير بين الشركات في الفترة' })}</div>`;
  } else if (v === 'own') {   // 0235/0236: ownership, goodwill, impairment, ownership changes and loss of control (IFRS 10, IFRS 3, IAS 36)
    const x = await db.rpc('group_ownership_list', { p_group: g.id }); ownInfo = x;
    const cn = id => (x.companies.find(c => c.company_id === id) || {}).name || '';
    body = `<div class="card"><p class="muted small" style="margin-top:0">${esc(tr('لكل شركة تابعة: نسبة ملكية الشركة الأم، وتاريخ الاقتناء، وتكلفة الاستثمار كما في دفاتر الأم، وصافي أصول التابعة بالقيمة العادلة يوم الاقتناء (بعملة العرض). تُحسب القوائم الموحدة تلقائيا: ربح التابعة من تاريخ الاقتناء حتى فقد السيطرة، والشهرة وهبوط قيمتها، وحقوق الأقلية حسب النسبة في كل فترة، وبيع جزء من الحصة دون فقد السيطرة معاملة حقوق ملكية، وفقد السيطرة يخرج التابعة ويسوّي الربح ويقيس الحصة المتبقية بالقيمة العادلة. الشركة الأم نفسها تُترك بلا نسبة.'))}</p>
        ${tbl([{ t: 'الشركة', h: r => `<b data-nt>${esc(r.name)}</b>${r.lost_on ? ` <span class="badge">${esc(tr('فُقدت السيطرة'))} <span class="num">${esc(r.lost_on)}</span></span>` : ''}` },
          { t: 'نسبة الملكية', r: 1, h: r => r.pct != null ? `<span class="num">${+r.pct}%</span>${r.pct_now != null && +r.pct_now !== +r.pct ? `<div class="small muted numt">${esc(tr('الآن'))} ${+r.pct_now}%</div>` : ''}` : '—' },
          { t: 'تاريخ الاقتناء', h: r => r.acquired_on ? fdate(r.acquired_on) : '—' }, { t: 'تكلفة الاستثمار', r: 1, h: r => r.id ? money(r.cost) : '—' },
          { t: 'صافي الأصول عند الاقتناء', r: 1, h: r => r.id ? money(r.net_assets) : '—' }, { t: 'الشهرة', r: 1, h: r => r.id ? money(Math.max(0, +r.cost + +(r.prior_fv || 0) - r.pct / 100 * r.net_assets)) : '—' },
          { t: '', h: r => `<button type="button" class="btn sm" data-gow="${r.company_id}">${esc(tr(r.id ? 'تعديل' : 'شركة تابعة'))}</button>` }], x.companies)}</div>
      <div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('تغيّر نسبة الملكية دون فقد السيطرة'))}</h2><button type="button" class="btn sm" id="gochn">+ ${esc(tr('تغيّر'))}</button></div>
        ${tbl([{ t: 'التاريخ', h: c => fdate(c.date) }, { t: 'الشركة', h: c => `<span data-nt>${esc(cn(c.company_id))}</span>` }, { t: 'النسبة بعده', r: 1, h: c => `<span class="num">${+c.pct_after}%</span>` },
          { t: 'المقابل', r: 1, h: c => money(c.consideration) }, { t: 'التغير في تكلفة الاستثمار', r: 1, h: c => money(c.cost_change) }, { t: '', h: c => `<button type="button" class="btn sm" data-gocd="${c.id}">${esc(tr('حذف'))}</button>` }], x.changes, { empty: 'لا يوجد' })}</div>
      <div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('هبوط قيمة الشهرة'))}</h2><button type="button" class="btn sm" id="goimn">+ ${esc(tr('هبوط'))}</button></div>
        <p class="muted small" style="margin-top:0">${esc(tr('نتيجة اختبار الهبوط السنوي للشهرة يدخلها المحاسب بمبلغ وتاريخ، ولا يُعكس الهبوط بعد تسجيله (معيار المحاسبة الدولي 36).'))}</p>
        ${tbl([{ t: 'التاريخ', h: m => fdate(m.date) }, { t: 'الشركة', h: m => `<span data-nt>${esc(cn(m.company_id))}</span>` }, { t: 'المبلغ', r: 1, h: m => money(m.amount) }, { t: 'ملاحظة', h: m => esc(uN(m.note) || '') },
          { t: '', h: m => `<button type="button" class="btn sm" data-goid="${m.id}">${esc(tr('حذف'))}</button>` }], x.impairments, { empty: 'لا يوجد' })}</div>`;
  } else if (v === 'zakat') {   // 0306: one zakat return for the wholly owned companies (Zakat Implementing Regulation 1445H Art. 16)
    const ye = LS.get('waad.gzy') || fyPrevEnd(), fs = fyStart(ye), x = await db.rpc('group_zakat_info', { p_group: g.id, p_from: fs, p_to: ye }), sv = x.saved, lock = sv && sv.status === 'filed'; zkInfo = { ye, fs, x };
    const K = [['equity', 'حقوق الملكية'], ['liabilities', 'الالتزامات غير المتداولة'], ['deducted', 'الأصول المحسومة (الثابتة)'], ['profit_adj', 'الربح المعدل']], adj = (sv && sv.inputs && sv.inputs.adj) || {};
    body = `<div class="card"><p class="muted small" style="margin-top:0">${esc(tr('إقرار زكوي واحد للشركة القابضة وشركاتها المملوكة لها بالكامل، مباشرة أو غير مباشرة. الشركة غير المملوكة بالكامل تقدّم إقرارها المستقل، والشركة الداخلة في الموحد تقدّم إقرار معلومات. بعد تقديم الموحد لا يُعدل عنه إلا بموافقة الهيئة (اللائحة التنفيذية لجباية الزكاة 1445هـ، م16).'))}</p>
        <div class="row" style="gap:6px;align-items:center"><label style="margin:0">${esc(tr('نهاية السنة المالية'))}</label><input type="date" id="gzy" value="${esc(ye)}" style="width:auto">${sv ? `<span class="badge ${lock ? 'ok' : 'wait'}">${esc(tr(lock ? 'مقدَّم' : 'مسودة'))}</span>` : ''}</div></div>
      <div class="card">${tbl([{ t: '', h: c => `<input type="checkbox" data-gz="${c.id}" style="width:auto"${(sv ? sv.companies.includes(c.id) : c.eligible) ? ' checked' : ''}${c.eligible && !lock ? '' : ' disabled'} aria-label="${esc(uN(c.name))}">` }, { t: 'الشركة', h: c => `<b data-nt>${esc(c.name)}</b>${c.eligible ? '' : ` <span class="badge wait">${esc(tr('إقرار مستقل'))}</span>`}` }, { t: 'الملكية', r: 1, h: c => `<span class="num">${+c.pct}%</span>` },
        ...K.map(([k, t]) => ({ t, r: 1, h: c => money(c.inputs[k]) })), { t: 'استثمار الأم فيها', r: 1, h: c => n0(c.invest) ? money(-c.invest) : '' }], x.companies, { page: false, search: false })}
        <h2>${esc(tr('استبعادات يضيفها المحاسب'))}</h2><p class="small muted">${esc(tr('قروض وأرباح بين الشركات الداخلة في الإقرار: اكتب أثرها بالإشارة (− يخفض).'))}</p><div class="fg">${K.map(([k, t]) => field(t, `<input type="number" step="0.01" data-gza="${k}" value="${n0(adj[k]) || ''}"${lock ? ' disabled' : ''}>`)).join('')}</div>
        ${lock ? '' : `<div class="row" style="gap:6px"><button type="button" class="btn pri" id="gzs">${esc(tr('احسب واحفظ'))}</button>${sv ? `<button type="button" class="btn" id="gzf">${esc(tr('تسجيل التقديم'))}</button>` : ''}</div>`}</div>
      ${sv ? `<div class="card"><h2>${esc(tr('النتيجة'))}</h2><div class="tw"><table><tbody>${[['حقوق الملكية بعد استبعاد الاستثمارات', sv.inputs.equity], ['الالتزامات غير المتداولة', sv.inputs.liabilities], ['الأصول المحسومة (الثابتة)', sv.inputs.deducted], ['الربح المعدل', sv.inputs.profit_adj], ['الوعاء الزكوي', sv.result.base], ['الزكاة', sv.result.zakat]].map(([t, z]) => `<tr><td>${esc(tr(t))}</td><td class="r num"><b>${money(z)}</b></td></tr>`).join('')}</tbody></table></div>
        ${lock ? `<p class="small">${esc(tr('قُدّم في'))} ${fdate(sv.filed_on)} · <span class="num">${esc(sv.filed_ref || '')}</span></p>` : ''}</div>` : ''}`;
  } else if (v === 'fx') {
    const x = await db.rpc('group_fx_info', { p_group: g.id }); fxInfo = x;
    body = `<div class="card"><p class="muted small" style="margin-top:0">${esc(tr('شركة تمسك دفاترها بعملة أخرى تُترجم إلى عملة عرض المجموعة: الأصول والخصوم بسعر الإقفال، والإيرادات والمصروفات بمتوسط الفترة، وحقوق الملكية بالسعر التاريخي، والفرق في «احتياطي فروق ترجمة العملات الأجنبية» (معيار المحاسبة الدولي 21). الأسعار تدخلها المجموعة، ولا يصدر تقرير ينقصه سعر. الاستبعادات بين شركات بعملات مختلفة تُراجع يدويا.'))}</p>
        <div class="row" style="gap:6px;align-items:end;flex-wrap:wrap">${field('عملة عرض المجموعة', `<input id="gpc" value="${esc(x.pres)}" maxlength="3" dir="ltr" style="width:90px;text-transform:uppercase">`)}<button type="button" class="btn sm" id="gpres">${esc(tr('حفظ'))}</button></div></div>
      <div class="card"><h2>${esc(tr('عملة دفاتر كل شركة'))}</h2>${tbl([{ t: 'الشركة', h: c => `<b data-nt>${esc(c.name)}</b>` }, { t: 'العملة', h: c => `<span class="num" dir="ltr">${esc(c.currency)}</span>` },
        { t: 'السعر التاريخي لحقوق الملكية', r: 1, h: c => c.currency === x.pres ? '—' : c.equity_rate ? `<span class="num">${c.equity_rate}</span>` : `<span class="badge bad">${esc(tr('مطلوب'))}</span>` },
        { t: '', h: c => `<button type="button" class="btn sm" data-gcc="${c.id}">${esc(tr('تعديل'))}</button>` }], x.companies)}</div>
      <div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('أسعار الصرف'))}</h2><button type="button" class="btn sm pri" id="gfr">+ ${esc(tr('سعر'))}</button></div>
        <p class="muted small" style="margin-top:0">${esc(tr('كم وحدة من عملة العرض تساوي وحدة واحدة من عملة الشركة. يُستخدم آخر سعر حتى تاريخ التقرير.'))}</p>
        ${tbl([{ t: 'العملة', h: r => `<span class="num" dir="ltr">${esc(r.currency)}</span>` }, { t: 'حتى تاريخ', h: r => fdate(r.as_of) }, { t: 'سعر الإقفال', r: 1, h: r => `<span class="num">${r.closing}</span>` },
          { t: 'متوسط الفترة', r: 1, h: r => `<span class="num">${r.average}</span>` }, { t: 'المصدر', h: r => esc(r.source || '') }, { t: '', h: r => `<button type="button" class="btn sm" data-gfrd="${r.id}">${esc(tr('حذف'))}</button>` }], x.rates, { empty: 'لا توجد أسعار' })}</div>`;
  } else if (v === 'sum') {
    const rows = await db.rpc('group_summary', { p_group: g.id, p_from: from, p_to: to }).catch(e => { throw e; });
    const tot = k => rows.reduce((a, r) => a + n0(r[k]), 0);
    body = `<div class="grid" style="grid-template-columns:repeat(auto-fit,minmax(min(320px,100%),1fr))">
        <div class="card"><h2>${esc(tr('المبيعات والربح حسب الشركة'))}</h2>${barChart(rows.map(r => ({ label: r.name, values: [Math.max(0, n0(r.sales)), Math.max(0, n0(r.profit))] })), [{ name: tr('المبيعات'), color: AN_C[0] }, { name: tr('صافي الربح'), color: AN_C[1] }], { fmt: x => money(x) })}</div>
        <div class="card"><h2>${esc(tr('النقد والبنك حسب الشركة'))}</h2>${hbars(rows.map(r => ({ label: r.name, v: n0(r.cash) })), x => money(x))}</div></div>
      <div class="card">${tbl([{ t: 'الشركة', h: r => `<b data-nt>${esc(r.name)}</b>` }, { t: 'المبيعات', r: 1, h: r => money(r.sales) }, { t: 'الفواتير', r: 1, h: r => `<span class="num">${r.sales_n}</span>` },
        { t: 'المحصّل', r: 1, h: r => money(r.collected) }, { t: 'المشتريات', r: 1, h: r => money(r.purchases) }, { t: 'الرواتب', r: 1, h: r => money(r.payroll) }, { t: 'الموظفون', r: 1, h: r => `<span class="num">${r.headcount}</span>` },
        { t: 'الإيرادات', r: 1, h: r => money(r.revenue) }, { t: 'المصروفات', r: 1, h: r => money(r.expense) }, { t: 'صافي الربح', r: 1, h: r => `<b class="${n0(r.profit) < 0 ? 'bad' : ''}">${money(r.profit)}</b>` }, { t: 'النقد والبنك', r: 1, h: r => money(r.cash) }], rows,
        { foot: `<td><b>${esc(tr('المجموعة'))}</b></td>${['sales'].map(k => `<td class="r"><b>${money(tot(k))}</b></td>`).join('')}<td class="r num"><b>${tot('sales_n')}</b></td>${['collected', 'purchases', 'payroll'].map(k => `<td class="r"><b>${money(tot(k))}</b></td>`).join('')}<td class="r num"><b>${tot('headcount')}</b></td>${['revenue', 'expense', 'profit', 'cash'].map(k => `<td class="r"><b>${money(tot(k))}</b></td>`).join('')}` })}</div>`;
  } else if (v === 'is') {
    const ord = { revenue: 0, cogs: 1, expense: 2, adjust: 3, net_profit: 9, nci: 10, parent: 11 }, sec = { revenue: 'الإيرادات', cogs: 'تكلفة المبيعات', expense: 'المصروفات', adjust: 'تسويات التوحيد', net_profit: '', nci: '', parent: '' };
    const rows = (await db.rpc('group_income_statement_m', { p_group: g.id, p_from: from, p_to: to })).map((x, i) => [x, i]).sort((a, b) => ((ord[a[0].section] ?? 5) - (ord[b[0].section] ?? 5)) || a[1] - b[1]).map(x => x[0]);
    body = `<div class="card">${tbl([{ t: 'القسم', h: x => esc(tr(sec[x.section] || '')) }, { t: 'الحساب', h: x => x.section === 'net_profit' ? `<b>${esc(tr(x.name))}</b>` : `<span class="num">${esc(x.code)}</span> ${esc(uN(x.name))}` },
      ...cos.map(c => ({ t: c.name, r: 1, h: x => x.section === 'net_profit' ? `<b>${money(by(x, c.id))}</b>` : by(x, c.id) ? money(by(x, c.id)) : '' })), elCol,
      { t: 'المجموعة', r: 1, h: x => x.section === 'net_profit' ? `<b class="${n0(x.amount) < 0 ? 'bad' : 'ok'}">${money(x.amount)}</b>` : `<b>${money(x.amount)}</b>` }], rows, { empty: 'لا توجد حركات' })}</div>`;
  } else if (v === 'bs') {
    const sec = { asset: 'الأصول', liab: 'الخصوم', equity: 'حقوق الملكية' };
    const rows = await db.rpc('group_balance_sheet_m', { p_group: g.id, p_as_of: to }), tot = k => rows.filter(x => x.section === k).reduce((a, x) => a + n0(x.amount), 0);
    body = `<div class="card">${tbl([{ t: 'القسم', h: x => esc(tr(sec[x.section])) }, { t: 'الحساب', h: x => `${x.code && x.code !== 'IC' ? `<span class="num">${esc(x.code)}</span> ` : ''}${x.code === 'IC' ? `<b class="bad">${esc(tr(x.name))}</b>` : esc(tr(x.name))}` }, ...coCols, elCol,
      { t: 'المجموعة', r: 1, h: x => `<b>${money(x.amount)}</b>` }], rows, { empty: 'لا توجد أرصدة' })}
      <p>${esc(tr('الأصول'))} <b class="num">${money(tot('asset'))}</b> · ${esc(tr('الخصوم وحقوق الملكية'))} <b class="num">${money(tot('liab') + tot('equity'))}</b></p></div>
      // the elimination takes out the investment's cost (0236); if the parent never booked it, the group's assets come out short by it
      // with the balance sheet still balancing (the 2026-12-14 trial: 40,000 missing): say so
      ${(() => { const inv = -n0((rows.find(x => x.code === 'INV') || {}).amount), sp = ['INV', 'GW', 'ASSOC', 'RETFV', 'IC'];
        const booked = rows.filter(x => x.section === 'asset' && !sp.includes(x.code) && /استثمار|invest/i.test(x.name || '')).reduce((a, x) => a + n0(x.amount) - n0(x.elim), 0);
        return inv > 0.005 && booked + 0.005 < inv ? `<div class="note bad">${esc(tr('يُستبعد في التوحيد استثمار في الشركات التابعة بتكلفة'))} <b class="num">${money(inv)}</b>${esc(tr('، وحسابات الاستثمار في دفاتر الشركات لا تحمل إلا'))} <b class="num">${money(booked)}</b>. ${esc(tr('سجّل الاستثمار في دفاتر الشركة الأم (حساب «استثمارات في شركات تابعة») وإلا ظهرت أصول المجموعة أقل بالفرق.'))}</div>` : ''; })()}`;
  } else if (v === 'ic') {
    const rows = (await db.rpc('group_ic_recon', { p_group: g.id, p_from: from, p_to: to })).filter(r => n0(r.invoiced) || n0(r.recorded) || n0(r.receivable) || n0(r.payable));
    const diff = (a, b) => Math.abs(n0(a) - n0(b)) < 0.01 ? `<span class="badge ok">${esc(tr('مطابق'))}</span>` : `<span class="badge bad">${money(n0(a) - n0(b))}</span>`;
    body = `<div class="card"><div class="row" style="justify-content:space-between;gap:8px;flex-wrap:wrap;align-items:center"><p class="muted small" style="margin:0;max-width:640px">${esc(tr('تُعرف المعاملات بين الشركات من العميل أو المورد المعلَّم «شركة شقيقة». اضغط الزر مرة لتضيف كل شركة عميلا ومورّدا في أخواتها، أو اختر الشركة الشقيقة في بطاقة العميل أو المورد الموجود.'))}</p>
        <button type="button" class="btn sm pri" id="glk">${esc(tr('ربط الشركات كعملاء وموردين'))}</button></div></div>
      <div class="card">${tbl([{ t: 'البائع', h: r => `<b data-nt>${esc(r.seller_name)}</b>` }, { t: 'المشتري', h: r => `<span data-nt>${esc(r.buyer_name)}</span>` },
        { t: 'فوترها البائع', r: 1, h: r => money(r.invoiced) }, { t: 'سجّلها المشتري', r: 1, h: r => money(r.recorded) }, { t: 'الفرق', h: r => diff(r.invoiced, r.recorded) },
        { t: 'رصيد البائع المدين', r: 1, h: r => money(r.receivable) }, { t: 'رصيد المشتري الدائن', r: 1, h: r => money(r.payable) }, { t: 'الفرق', h: r => diff(r.receivable, r.payable) }], rows,
        { empty: 'لا توجد معاملات بين شركات المجموعة في الفترة' })}
      <p class="muted small">${esc(tr('المبالغ شاملة الضريبة وبعد المرتجعات. الفرق يعني مستندا سجلته شركة ولم تسجله أختها أو بمبلغ مختلف، ويظهر في الميزانية الموحدة سطرا مستقلا حتى يُصحّح.'))}</p></div>`;
  } else if (v === 'upi') {
    const x = await db.rpc('group_upi_list', { p_group: g.id, p_at: to });
    body = `<div class="card"><div class="row" style="justify-content:space-between;gap:8px;flex-wrap:wrap;align-items:center"><p class="muted small" style="margin:0;max-width:680px">${esc(tr('بضاعة اشترتها شركة من أختها وما زالت في مخزونها: ربح البائع فيها لم يتحقق للمجموعة بعد، فيُستبعد من تكلفة المبيعات والمخزون في القوائم الموحدة حتى تُباع خارج المجموعة (المعيار الدولي 10، الفقرة ب86). أدخل في نهاية كل فترة قيمة المتبقي بتكلفة المشتري؛ يقترح وعد نسبة الربح من مبيعات البائع لأخته في آخر 12 شهرا.'))}</p>
        <button type="button" class="btn sm pri" id="gun">+ ${esc(tr('تسجيل مخزون متبقٍ'))}</button></div>
      <p>${esc(tr('الربح غير المحقق المستبعد'))} ${esc(tr('حتى تاريخ'))} ${fdate(to)}: <b class="num">${money(x.total)}</b></p></div>
      <div class="card">${tbl([{ t: 'التاريخ', h: r => fdate(r.as_of) + (r.current ? '' : ` <span class="small muted">${esc(tr('(سابق)'))}</span>`) }, { t: 'البائع', h: r => `<b data-nt>${esc(r.seller_name)}</b>` }, { t: 'المشتري', h: r => `<span data-nt>${esc(r.buyer_name)}</span>` },
        { t: 'المخزون المتبقي', r: 1, h: r => money(r.held) }, { t: 'نسبة الربح', r: 1, h: r => `<span class="num">${n0(r.margin_pct)}%</span>` }, { t: 'الربح المستبعد', r: 1, h: r => r.current ? `<b>${money(r.profit)}</b>` : `<span class="muted">${money(r.profit)}</span>` },
        { t: '', h: r => `<button type="button" class="btn sm" data-gud="${r.id}">${esc(tr('حذف'))}</button>` }], x.rows, { empty: 'لا يوجد مخزون مشترى من شركة شقيقة مسجّل' })}</div>`;
  } else if (v === 'fa') {
    const x = await db.rpc('group_fa_list', { p_group: g.id, p_at: to });
    body = `<div class="card"><div class="row" style="justify-content:space-between;gap:8px;flex-wrap:wrap;align-items:center"><p class="muted small" style="margin:0;max-width:680px">${esc(tr('أصل ثابت باعته شركة لأختها: ربح البائع لا يتحقق للمجموعة، فيبقى الأصل في القوائم الموحدة بقيمته الدفترية عند البائع، ويتحقق الربح تدريجيا مع إهلاك المشتري للأصل (المعيار الدولي 10، الفقرة ب86). سجّل البيع في دفاتر الشركتين كالمعتاد، ثم اربط أصل البائع المستبعد بأصل المشتري هنا.'))}</p>
        <button type="button" class="btn sm pri" id="gfn">+ ${esc(tr('ربط أصل بيع بين الشركات'))}</button></div></div>
      <div class="card">${tbl([{ t: 'تاريخ البيع', h: r => fdate(r.sold_on) }, { t: 'البائع', h: r => `<b data-nt>${esc(r.seller_name)}</b><div class="small muted">${esc(r.seller_asset)}</div>` }, { t: 'المشتري', h: r => `<span data-nt>${esc(r.buyer_name)}</span><div class="small muted">${esc(r.buyer_asset)}</div>` },
        { t: 'سعر البيع', r: 1, h: r => money(r.price) }, { t: 'ربح البائع', r: 1, h: r => money(r.gain) }, { t: 'تحقق بالإهلاك', r: 1, h: r => money(r.realised) }, { t: 'غير محقق', r: 1, h: r => `<b>${money(r.unrealised)}</b>` },
        { t: '', h: r => `<button type="button" class="btn sm" data-gfd="${r.id}">${esc(tr('حذف'))}</button>` }], x, { empty: 'لا توجد أصول بيعت بين شركات المجموعة' })}</div>`;
  } else {
    const rows = await db.rpc('group_trial_balance', { p_group: g.id, p_as_of: to }), sd = rows.reduce((a, x) => a + n0(x.debit), 0), sc = rows.reduce((a, x) => a + n0(x.credit), 0);
    body = `<div class="card">${tbl([{ t: 'الحساب', h: x => `<span class="num">${esc(x.code === 'IC' ? '' : x.code)}</span> ${esc(tr(x.name))}` }, ...cos.map(c => ({ t: c.name, r: 1, h: x => by(x, c.id) ? money(by(x, c.id)) : '' })), elCol,
      { t: 'مدين', r: 1, h: x => n0(x.debit) ? money(x.debit) : '' }, { t: 'دائن', r: 1, h: x => n0(x.credit) ? money(x.credit) : '' }], rows,
      { empty: 'لا توجد حركات', foot: `<td colspan="${cos.length + 2}"><b>${esc(tr('الإجمالي'))}</b> ${Math.abs(sd - sc) < 0.01 ? `<span class="badge ok">${esc(tr('متوازن'))}</span>` : `<span class="badge bad">${esc(tr('غير متوازن'))}</span>`}</td><td class="r"><b>${money(sd)}</b></td><td class="r"><b>${money(sc)}</b></td>` })}
      <p class="muted small">${esc(tr('أعمدة الشركات: الرصيد المدين بالموجب والدائن بالسالب.'))}</p></div>`;
  }
  } catch (e) { if (!/سعر/.test(e.message || '')) throw e;
    body = `<div class="note">${esc(e.message)} <button type="button" class="btn sm" id="gtofx">${esc(tr('العملات وأسعار الصرف'))}</button></div>`; }
  if (!box.isConnected) return;
  const vt = (GROUP_V.find(x => x[0] === v) || [])[1];
  box.innerHTML = `<div class="row" style="justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap;margin:${title ? '0' : '18px'} 0 6px">${title || `<h2 style="margin:0">${esc(tr('المجموعة'))}</h2>`}
      <div class="row" style="gap:6px;flex-wrap:wrap"><select class="gdv" style="width:auto" aria-label="${esc(tr('التقرير'))}">${GROUP_V.map(([x, l]) => opt(x, tr(l), v)).join('')}</select>
        <select class="dashp" style="width:auto" aria-label="${esc(tr('الفترة'))}">${DASH_P.map(([x, l]) => opt(x, tr(l), pre)).join('')}</select>
        <button type="button" class="btn sm" id="gx">Excel</button><button type="button" class="btn sm" id="gp">${esc(tr('طباعة'))}</button></div></div>
    <div class="muted small" style="margin-bottom:6px"><b data-nt>${esc(g.name)}</b> · ${v === 'bs' || v === 'tb' ? esc(tr('حتى تاريخ')) + ' ' + fdate(to) : fdate(from) + ' – ' + fdate(to)}</div>
    <div id="gbody">${body}</div>
    <p class="note small">${esc(tr('القوائم تجمع دفاتر شركات المجموعة حسب رمز الحساب، وتُستبعد المعاملات بين شركاتها (الإيراد مقابل التكلفة، والذمم المدينة مقابل الدائنة) دون أن تتغير دفاتر أي شركة. ويُستبعد الربح غير المحقق في بضاعة لم تُبع بعد خارج المجموعة من تبويبه. والأصول الثابتة المبيعة بين الشركات من تبويبها.'))}</p>`;
  if (g.reader) { $$('#gbody button', box).forEach(b => b.remove()); $('#gbody', box).insertAdjacentHTML('afterbegin', `<p class="small muted">${esc(tr('أنت محاسب المجموعة: تقرأ تقاريرها ولا تغيّر إعداداتها.'))}</p>`); }   // 0320: read only
  if ($('#glk', box)) $('#glk', box).onclick = () => busy($('#glk', box), async () => { const n = await db.rpc('group_link_parties', { p_group: g.id }); toast(n ? tr('تم الربط') + ': ' + n : tr('الشركات مرتبطة بالفعل')); });
  if ($('#gun', box)) $('#gun', box).onclick = () => { const f0 = modal(tr('مخزون متبقٍ من شركة شقيقة'), `<div class="fg">${field('التاريخ (نهاية الفترة)', inp('d', to, 'type="date" required'))}
        ${field('البائع', `<select name="s">${cos.map(c => opt(c.id, uN(c.name), '')).join('')}</select>`)}${field('المشتري (الذي ما زالت البضاعة عنده)', `<select name="b">${cos.map(c => opt(c.id, uN(c.name), (cos[1] || {}).id)).join('')}</select>`)}
        ${field('قيمة المتبقي بتكلفة المشتري', inp('h', '', 'type="number" min="0" step="0.01" required'))}${field('نسبة ربح البائع %', inp('m', '', 'type="number" min="0" max="100" step="0.001" required'))}${field('ملاحظة', inp('n', '', 'maxlength="300"'), 'wide')}</div>
        <p class="small muted" id="gum"></p>`, { onOk: async f => { await db.rpc('group_upi_set', { p_group: g.id, p_as_of: f.d, p_seller: f.s, p_buyer: f.b, p_held: +f.h, p_margin: +f.m, p_note: f.n || null }); toast(tr('تم الحفظ')); dashGroup(box, title).catch(() => {}); } });
      const fm = $('#mform', f0), sug = async () => { if (fm.s.value === fm.b.value) { $('#gum', f0).textContent = ''; return; } const m = await db.rpc('group_upi_margin', { p_group: g.id, p_seller: fm.s.value, p_buyer: fm.b.value, p_to: fm.d.value }).catch(() => null);
        $('#gum', f0).textContent = m == null ? tr('لا مبيعات من البائع لهذه الشركة في آخر 12 شهرا؛ أدخل النسبة.') : tr('نسبة ربح البائع على مبيعاته لهذه الشركة في آخر 12 شهرا') + ': ' + m + '%'; if (m != null && !fm.m.value) fm.m.value = m; };
      ['s', 'b', 'd'].forEach(k => fm[k].addEventListener('change', sug)); sug(); };
  if ($('#gfn', box)) $('#gfn', box).onclick = async () => {
    const fas = await db.get('fixed_assets', { company_id: 'in.(' + cos.map(c => c.id).join(',') + ')', select: 'id,company_id,code,name,status,disposed_on,disposal_amount', order: 'code' }).catch(() => []);
    const sold = fas.filter(a => a.status === 'disposed'), act = fas.filter(a => a.status === 'active'), lab = a => cname(a.company_id) + ' · ' + a.code + ' ' + a.name;
    if (!sold.length) return toast(tr('لا يوجد أصل مستبعد (مبيع) في دفاتر شركات المجموعة'));
    modal(tr('ربط أصل بيع بين الشركات'), `<div class="fg">${field('أصل البائع (المستبعد في دفاتره)', `<select name="s">${sold.map(a => opt(a.id, lab(a) + (a.disposed_on ? ' · ' + a.disposed_on : ''), '')).join('')}</select>`, 'wide')}
        ${field('أصل المشتري (في دفاتر الشركة الشقيقة)', `<select name="b">${act.map(a => opt(a.id, lab(a), '')).join('')}</select>`, 'wide')}${field('ملاحظة', inp('n', '', 'maxlength="300"'), 'wide')}</div>`,
      { onOk: async f => { await db.rpc('group_fa_link', { p_group: g.id, p_seller_asset: f.s, p_buyer_asset: f.b, p_note: f.n || null }); toast(tr('تم الحفظ')); dashGroup(box, title).catch(() => {}); } }); };
  $$('[data-gfd]', box).forEach(b => b.onclick = () => busy(b, async () => { await db.rpc('group_fa_unlink', { p_id: b.dataset.gfd }); dashGroup(box, title).catch(() => {}); }));
  $$('[data-gud]', box).forEach(b => b.onclick = () => busy(b, async () => { await db.rpc('group_upi_delete', { p_id: b.dataset.gud }); dashGroup(box, title).catch(() => {}); }));
  if ($('#gtofx', box)) $('#gtofx', box).onclick = () => { LS.set('waad.gdv', 'fx'); dashGroup(box, title).catch(() => {}); };
  if ($('#gpres', box)) $('#gpres', box).onclick = () => busy($('#gpres', box), async () => { await db.rpc('group_pres_set', { p_group: g.id, p_currency: $('#gpc', box).value.trim() }); toast(tr('تم الحفظ')); dashGroup(box, title).catch(() => {}); });
  $$('[data-gcc]', box).forEach(b => b.onclick = () => { const c = fxInfo.companies.find(z => z.id === b.dataset.gcc);
    modal(uN(c.name), `<div class="fg">${field('عملة الدفاتر', inp('c', c.currency, 'maxlength="3" required dir="ltr" style="text-transform:uppercase"'))}${field('السعر التاريخي لحقوق الملكية', inp('r', c.equity_rate || '', 'type="number" min="0" step="0.00000001"'))}</div>
      <p class="muted small">${esc(tr('السعر التاريخي: سعر الصرف يوم تأسيس الشركة أو تملكها، يُترجم به رأس المال والأرباح المحتجزة.'))}</p>`,
      { onOk: async f => { await db.rpc('group_currency_set', { p_company: c.id, p_currency: f.c.trim(), p_equity_rate: blank(f.r) }); toast(tr('تم الحفظ')); dashGroup(box, title).catch(() => {}); } }); });
  if ($('#gfr', box)) $('#gfr', box).onclick = () => { const curs = [...new Set(fxInfo.companies.map(c => c.currency).filter(c => c !== fxInfo.pres))];
    modal(tr('سعر صرف'), `<div class="fg">${field('العملة', curs.length ? `<select name="c">${curs.map(c => opt(c, c, '')).join('')}</select>` : inp('c', '', 'maxlength="3" required dir="ltr"'))}${field('حتى تاريخ', inp('d', to, 'type="date" required'))}
        ${field('سعر الإقفال', inp('cl', '', 'type="number" min="0" step="0.00000001" required'))}${field('متوسط الفترة', inp('av', '', 'type="number" min="0" step="0.00000001" required'))}${field('المصدر', inp('s', '', 'maxlength="200"'), 'wide')}</div>`,
      { onOk: async f => { await db.ins('group_fx_rates', { group_id: g.id, currency: f.c.trim().toUpperCase(), as_of: f.d, closing: +f.cl, average: +f.av, source: blank(f.s) }); toast(tr('تم الحفظ')); dashGroup(box, title).catch(() => {}); } }); };
  $$('[data-gfrd]', box).forEach(b => b.onclick = () => busy(b, async () => { await db.del('group_fx_rates', { id: 'eq.' + b.dataset.gfrd }); dashGroup(box, title).catch(() => {}); }));
  $$('[data-gow]', box).forEach(b => b.onclick = () => { const r = ownInfo.companies.find(z => z.company_id === b.dataset.gow);
    modal(uN(r.name), `<div class="fg">${field('نسبة ملكية الشركة الأم % عند الاقتناء', inp('pct', r.pct || '', 'type="number" min="0.01" max="100" step="0.01" required'))}${field('تاريخ الاقتناء (السيطرة)', inp('on', r.acquired_on || '', 'type="date"'))}
      ${field('المقابل المدفوع للسيطرة', inp('cost', r.cost || 0, 'type="number" min="0" step="0.01"'))}${field('صافي الأصول بالقيمة العادلة عند الاقتناء', inp('na', r.net_assets || 0, 'type="number" step="0.01"'))}
      <div class="wide"><h3>${esc(tr('اقتناء على مراحل (حصة سابقة قبل السيطرة)'))}</h3></div>
      ${field('القيمة العادلة للحصة السابقة يوم السيطرة', inp('pfv', r.prior_fv == null ? '' : r.prior_fv, 'type="number" min="0" step="0.01"'))}${field('قيمتها الدفترية في دفاتر الأم', inp('pcv', r.prior_carrying == null ? '' : r.prior_carrying, 'type="number" min="0" step="0.01"'))}
      <div class="wide"><h3>${esc(tr('فقد السيطرة'))}</h3></div>
      ${field('تاريخ فقد السيطرة', inp('lost', r.lost_on || '', 'type="date"'))}${field('المتحصل من البيع', inp('proc', r.proceeds == null ? '' : r.proceeds, 'type="number" min="0" step="0.01"'))}
      ${field('القيمة العادلة للحصة المتبقية', inp('rfv', r.retained_fv == null ? '' : r.retained_fv, 'type="number" min="0" step="0.01"'))}${field('تكلفتها في دفاتر الأم', inp('rcv', r.retained_cost == null ? '' : r.retained_cost, 'type="number" min="0" step="0.01"'))}
      ${field('ملاحظة', inp('note', r.note || '', 'maxlength="500"'), 'wide')}</div>
      <p class="muted small">${esc(tr('سجّل بيع الاستثمار في دفاتر الأم كالمعتاد، ويسوّي وعد الفرق بين ربحها وربح المجموعة تلقائيا.'))}</p>${r.id ? `<button type="button" class="btn sm danger" id="gowd">${esc(tr('ليست شركة تابعة (حذف)'))}</button>` : ''}`,
      { wide: true, onOk: async f => { const n = v => v === '' || v == null ? null : +v;
        const row = { group_id: g.id, company_id: r.company_id, pct: +f.pct, acquired_on: blank(f.on), cost: +f.cost || 0, net_assets: +f.na || 0, note: blank(f.note),
          prior_fv: n(f.pfv), prior_carrying: n(f.pcv), lost_on: blank(f.lost), proceeds: n(f.proc), retained_fv: n(f.rfv), retained_cost: n(f.rcv) };
        if (r.id) await db.upd('group_ownership', { id: 'eq.' + r.id }, row); else await db.ins('group_ownership', row); toast(tr('تم الحفظ')); dashGroup(box, title).catch(() => {}); } });
    const del = $('#gowd'); if (del) del.onclick = async () => { await db.del('group_ownership', { id: 'eq.' + r.id }); $('#dlg').close(); dashGroup(box, title).catch(() => {}); }; });
  const subs = () => (ownInfo ? ownInfo.companies.filter(c => c.id) : []);
  if ($('#gochn', box)) $('#gochn', box).onclick = () => { if (!subs().length) { toast(tr('سجّل الشركة شركة تابعة أولا')); return; }
    modal(tr('تغيّر نسبة الملكية'), `<div class="fg">${field('الشركة', `<select name="c">${subs().map(c => opt(c.company_id, uN(c.name), '')).join('')}</select>`)}${field('التاريخ', inp('d', today(), 'type="date" required'))}
      ${field('النسبة بعد التغيّر %', inp('p', '', 'type="number" min="0.01" max="100" step="0.01" required'))}${field('المقابل (موجب عند الشراء، سالب عند البيع)', inp('k', '', 'type="number" step="0.01" required'))}
      ${field('التغير في تكلفة الاستثمار في دفاتر الأم (موجب عند الشراء، سالب بتكلفة المباع)', inp('cc', '', 'type="number" step="0.01" required'), 'wide')}${field('ملاحظة', inp('n', '', 'maxlength="500"'), 'wide')}</div>`,
      { onOk: async f => { await db.ins('group_ownership_changes', { group_id: g.id, company_id: f.c, date: f.d, pct_after: +f.p, consideration: +f.k || 0, cost_change: +f.cc || 0, note: blank(f.n) }); toast(tr('تم الحفظ')); dashGroup(box, title).catch(() => {}); } }); };
  if ($('#goimn', box)) $('#goimn', box).onclick = () => { if (!subs().length) { toast(tr('سجّل الشركة شركة تابعة أولا')); return; }
    modal(tr('هبوط قيمة الشهرة'), `<div class="fg">${field('الشركة', `<select name="c">${subs().map(c => opt(c.company_id, uN(c.name), '')).join('')}</select>`)}${field('التاريخ', inp('d', today(), 'type="date" required'))}
      ${field('المبلغ', inp('a', '', 'type="number" min="0.01" step="0.01" required'))}${field('ملاحظة', inp('n', '', 'maxlength="500"'), 'wide')}</div>`,
      { onOk: async f => { await db.ins('group_gw_impairments', { group_id: g.id, company_id: f.c, date: f.d, amount: +f.a, note: blank(f.n) }); toast(tr('تم الحفظ')); dashGroup(box, title).catch(() => {}); } }); };
  $$('[data-gocd]', box).forEach(b => b.onclick = () => busy(b, async () => { await db.del('group_ownership_changes', { id: 'eq.' + b.dataset.gocd }); dashGroup(box, title).catch(() => {}); }));
  $$('[data-goid]', box).forEach(b => b.onclick = () => busy(b, async () => { await db.del('group_gw_impairments', { id: 'eq.' + b.dataset.goid }); dashGroup(box, title).catch(() => {}); }));
  if ($('#gics', box)) $('#gics', box).onclick = () => busy($('#gics', box), async () => { await db.rpc('group_ic_settings', { p_group: g.id, p_tolerance: +$('#gict', box).value || 0 }); toast(tr('تم الحفظ')); dashGroup(box, title).catch(() => {}); });
  $$('[data-icr]', box).forEach(b => b.onclick = () => { const [sl, by, doc] = JSON.parse(b.dataset.icr);
    modal(tr('مراجعة فرق') + ' · ' + doc, `<div class="fg">${field('السبب', inp('n', '', 'required maxlength="500" placeholder="' + esc(tr('مثال: الفاتورة تصل الشهر القادم')) + '"'), 'wide')}</div>`,
      { onOk: async f => { await db.ins('group_ic_reviews', { group_id: g.id, seller_id: sl, buyer_id: by, doc_no: doc, note: f.n.trim(), reviewed_by_name: S.me ? S.me.name : null }); dashGroup(box, title).catch(() => {}); } }); });
  if ($('#gasn', box)) $('#gasn', box).onclick = () => modal(tr('شركة زميلة'), `<div class="fg">${field('الاسم', inp('n', '', 'required maxlength="200"'))}
      ${field('الشركة المستثمرة', `<select name="inv">${cos.map(c => opt(c.id, uN(c.name), '')).join('')}</select>`)}${field('إن كانت من شركات وعد في المجموعة', `<select name="co"><option value="">${esc(tr('شركة خارجية'))}</option>${cos.map(c => opt(c.id, uN(c.name), '')).join('')}</select>`)}
      ${field('نسبة الملكية %', inp('p', '', 'type="number" min="0.01" max="99.99" step="0.01" required'))}${field('منذ تاريخ', inp('d', today(), 'type="date" required'))}
      ${field('القيمة الأولى (التكلفة، أو القيمة العادلة للحصة المتبقية)', inp('ic', '', 'type="number" min="0" step="0.01" required'))}${field('تكلفتها في دفاتر المستثمر', inp('bc', '', 'type="number" min="0" step="0.01"'))}</div>`,
    { wide: true, onOk: async f => { await db.ins('group_associates', { group_id: g.id, investor_id: f.inv, name: f.n.trim(), company_id: blank(f.co), pct: +f.p, from_date: f.d, initial_carrying: +f.ic || 0, book_cost: +f.bc || 0 }); toast(tr('تم الحفظ')); dashGroup(box, title).catch(() => {}); } });
  $$('[data-gasr]', box).forEach(b => b.onclick = () => { const a = asInfo.associates.find(z => z.id === b.dataset.gasr);
    modal(tr('نتائج فترة') + ' · ' + uN(a.name), `<div class="fg">${field('حتى تاريخ', inp('d', today(), 'type="date" required'))}${a.company_id ? '' : field('صافي ربحها للفترة (من قوائمها)', inp('pr', '', 'type="number" step="0.01" required'))}
      ${field('الدخل الشامل الآخر', inp('oci', 0, 'type="number" step="0.01"'))}${field('توزيعات استلمها المستثمر', inp('dv', 0, 'type="number" min="0" step="0.01"'))}</div>`,
      { onOk: async f => { await db.ins('group_associate_results', { associate_id: a.id, group_id: g.id, period_to: f.d, profit: a.company_id ? null : +f.pr || 0, oci: +f.oci || 0, dividends: +f.dv || 0 }); toast(tr('تم الحفظ')); dashGroup(box, title).catch(() => {}); } }); });
  $$('[data-gasd]', box).forEach(b => b.onclick = () => busy(b, async () => { await db.del('group_associates', { id: 'eq.' + b.dataset.gasd }); dashGroup(box, title).catch(() => {}); }));
  $$('[data-garx]', box).forEach(b => b.onclick = () => busy(b, async () => { await db.del('group_associate_results', { id: 'eq.' + b.dataset.garx }); dashGroup(box, title).catch(() => {}); }));
  if (zkInfo) { const again = () => dashGroup(box, title).catch(() => {}), z = zkInfo;
    $('#gzy', box).onchange = e => { if (e.target.value) { LS.set('waad.gzy', fyEnd(e.target.value)); again(); } };
    if ($('#gzs', box)) $('#gzs', box).onclick = () => busy($('#gzs', box), async () => { try { const adj = {}; $$('[data-gza]', box).forEach(i => { if (i.value !== '') adj[i.dataset.gza] = +i.value; });
      await db.rpc('group_zakat_save', { p_group: g.id, p: { year_end: z.ye, from: z.fs, companies: $$('[data-gz]:checked', box).map(i => i.dataset.gz), adj } }); toast(tr('تم الحفظ')); again(); } catch (e) { toast(e.message); } });
    if ($('#gzf', box)) $('#gzf', box).onclick = () => modal(tr('تسجيل التقديم'), `<p class="small">${esc(tr('بعد التسجيل تُقفل أرقام الإقرار الموحد.'))}</p><div class="fg">${field('تاريخ التقديم', `<input type="date" name="d" value="${today()}" max="${today()}">`)}${field('رقم المرجع', inp('r', '', 'dir="ltr"'))}</div>`,
      { onOk: async f => { await db.rpc('group_zakat_file', { p_group: g.id, p_year_end: z.ye, p_on: f.d, p_ref: f.r }); toast(tr('تم الحفظ')); again(); } }); }
  $('.gdv', box).onchange = e => { LS.set('waad.gdv', e.target.value); dashGroup(box, title).catch(() => {}); };
  $('.dashp', box).onchange = e => { LS.set('waad.odp', e.target.value); dashGroup(box, title).catch(() => {}); };
  $('#gx', box).onclick = () => tablesXlsx($('#gbody', box), g.name + ' · ' + tr(vt) + ' ' + to);
  $('#gp', box).onclick = () => printBlock($('#gbody', box), g.name + ' · ' + tr(vt) + (v === 'bs' || v === 'tb' ? ' ' + tr('حتى') + ' ' + to : ' ' + from + ' – ' + to));
}

// «أهداف المؤشرات» (0304): the owner sets the company's own targets for the attention indicators; empty = no target (the defaults for
// payroll 40%, largest customer 30% and turnover 10% apply only until the company sets its own)
function kpiTargetsDlg() {
  const cur = (S.company || {}).kpi_targets || {};
  modal(tr('أهداف المؤشرات'), `<p class="muted small" style="margin-top:0">${esc(tr('ضع أهداف منشأتك: شركة خدمات أو مقاولات تختلف عن متجر. اترك الخانة فارغة لإلغاء الهدف.'))}</p>
    <div class="fg">${AN_TG.map(([k, l, def]) => field(l, `<input type="number" name="${k}" min="0" max="1000" step="0.1" value="${esc(cur[k] != null ? String(cur[k]) : '')}" placeholder="${def == null ? '' : esc(tr('الافتراضي') + ' ' + def)}">`)).join('')}</div>`,
    { ok: 'حفظ', onOk: async f => { const v = {}; AN_TG.forEach(([k]) => { if (f[k] !== '' && f[k] != null) v[k] = +f[k]; });
      await db.rpc('kpi_targets_set', { p_company: S.cid, p: v }); S.company.kpi_targets = v; toast(tr('تم الحفظ')); route(); } });
}
