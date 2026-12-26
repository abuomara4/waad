/* ===== Labor Law payment rules (0179) =====
   #/leaveadv  — Art. 109(1): annual leave «بأجر يدفع مقدمًا». HR orders the advance on an approved annual leave, finance pays it;
                 each payroll covering leave days takes back what was paid (payroll_lines.leave_paid), so nothing is paid twice.
   #/dailypay  — Art. 90(1-a): daily workers are paid at least once a week. Weekly wage sheets from attendance × the daily rate. */
const payStaff = () => has('owner', 'admin', 'hr', 'finance') || (typeof hrCan === 'function' && hrCan('hr_pay'));
const payFin = () => has('owner', 'finance');
const LA_ST = { pending: ['بانتظار الصرف', 'wait'], paid: ['صُرف', 'ok'], refunded: ['استُرد', ''], cancelled: ['ملغى', ''] };

VIEWS['#/leaveadv'] = async page => {
  if (!payStaff()) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const rows = await db.rpc('leave_advances_list', { p_company: S.cid });
  const st = r => r.status ? `<span class="badge ${LA_ST[r.status][1]}">${esc(tr(LA_ST[r.status][0]))}</span>` : (r.asked ? `<span class="badge wait">${esc(tr('طلبه الموظف'))}</span>` : '—');
  const due = rows.filter(r => !r.status || r.status === 'pending');
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('أجر الإجازة المدفوع مقدما'))}</h1>
      <div class="muted">${esc(tr('الإجازة السنوية بأجر يُدفع مقدما (المادة 109). يُصرف أجر أيام الإجازة قبل بدايتها، ثم يسترده مسير كل شهر عن أيام الإجازة التي تقع فيه، فلا يُصرف مرتين.'))}</div></div></div>
    <div class="grid">${[['إجازات بانتظار الصرف', due.length, 0], ['مبالغ بانتظار الصرف', due.reduce((a, r) => a + n0(r.amount || r.est), 0), 1], ['صُرف ولم يُسترد بعد', rows.filter(r => r.status === 'paid').reduce((a, r) => a + n0(r.amount) - n0(r.taken), 0), 1]]
      .map(([t, v, m]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num">${m ? money(v) : v}</div></div>`).join('')}</div>
    <div class="card">${tbl([{ t: 'الموظف', h: r => `${esc(uN(r.name))} <span class="muted small num">${esc(r.emp_no || '')}</span>` },
      { t: 'الإجازة', h: r => `<span class="num">${fdate(r.from)} – ${fdate(r.to)}</span> <span class="muted small">(${r.days} ${esc(tr('يوم'))})</span>${r.abroad ? ' <span class="badge">' + esc(tr('خارجية')) + '</span>' : ''}` },
      { t: 'الأجر اليومي', r: 1, h: r => money(r.daily || r.est / r.days) }, { t: 'المبلغ', r: 1, h: r => money(r.amount || r.est) },
      { t: 'استرده المسير', r: 1, h: r => r.status === 'paid' ? money(r.taken) : '—' }, { t: 'الحالة', h: st }], rows, { onRow: true, empty: 'لا توجد إجازات سنوية معتمدة قادمة' })}</div>
    <p class="muted small">${esc(tr('الأجر اليومي = إجمالي الأجر الشهري ÷ 30 كما يحسبه مسير الرواتب. يُقيّد المصروف على حساب «سلف الموظفين» ثم يُقفل من المسير.'))}</p>`;
  bindRows(page, rows, r => {
    const acts = [];
    if (!r.status && has('owner', 'admin', 'hr')) acts.push(['mk', 'طلب صرف الأجر مقدما', 'pri']);
    if (r.status === 'pending' && payFin()) acts.push(['py', 'صرف الآن', 'pri']);
    if (r.status === 'pending') acts.push(['cn', 'إلغاء الطلب', '']);
    if (r.status === 'paid' && payFin() && !n0(r.taken)) acts.push(['rf', 'استرداد المبلغ', '']);
    const d = modal(uN(r.name), `<p>${esc(tr('الإجازة'))}: <b class="num">${fdate(r.from)} – ${fdate(r.to)}</b> (${r.days} ${esc(tr('يوم'))})</p>
      <p>${esc(tr('المبلغ'))}: <b>${money(r.amount || r.est)}</b>${r.status ? ' ' + st(r) : ''}${r.paid_at ? ` <span class="muted small">${esc(tr('صُرف في'))} <span class="num">${fdate(r.paid_at)}</span></span>` : ''}</p>
      ${r.status === 'paid' ? `<p class="muted small">${esc(tr('استرده المسير حتى الآن'))}: ${money(r.taken)}</p>` : ''}
      ${acts.some(a => a[0] === 'py' || a[0] === 'rf') ? field('من حساب', `<select name="acc">${opt('1120', 'البنك')}${opt('1110', 'الصندوق')}</select>`) : ''}
      <div class="row" style="gap:6px;margin-top:8px">${acts.map(([k, t, c]) => `<button type="button" class="btn ${c}" data-a="${k}">${esc(tr(t))}</button>`).join('') || `<span class="muted small">${esc(tr('لا إجراء متاح لك'))}</span>`}</div>`);
    $$('[data-a]', d).forEach(b => b.onclick = () => busy(b, async () => {
      const acc = (d.querySelector('[name=acc]') || {}).value || '1120';
      try {
        if (b.dataset.a === 'mk') await db.rpc('leave_advance_create', { p_request: r.request });
        if (b.dataset.a === 'py') await db.rpc('leave_advance_pay', { p_id: r.adv, p_account: acc });
        if (b.dataset.a === 'cn') await db.rpc('leave_advance_cancel', { p_id: r.adv });
        if (b.dataset.a === 'rf') { if (!await confirmBox(tr('استرداد المبلغ'), tr('يُقيّد استرداد المبلغ من الموظف إلى الحساب المختار.'), tr('استرداد'))) return; await db.rpc('leave_advance_refund', { p_id: r.adv, p_account: acc }); }
        toast(tr('تم')); d.close(); route();
      } catch (e) { toast(e.message); }
    }));
  });
};

// the Sunday that starts the week of a date (yyyy-mm-dd)
const weekSunday = s => { const d = new Date(s + 'T12:00:00Z'); d.setUTCDate(d.getUTCDate() - d.getUTCDay()); return d.toISOString().slice(0, 10); };
const dayAdd = (s, n) => { const d = new Date(s + 'T12:00:00Z'); d.setUTCDate(d.getUTCDate() + n); return d.toISOString().slice(0, 10); };
VIEWS['#/dailypay'] = async (page, arg, q) => {
  if (!payStaff()) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const wid = q && q.get('w');
  if (wid) return dailyWeek(page, wid);
  const [weeks, workers] = await Promise.all([db.get('wage_weeks', { company_id: 'eq.' + S.cid, order: 'week_start.desc', limit: 60 }),
    db.get('employees', { company_id: 'eq.' + S.cid, pay_basis: 'eq.daily', end_date: 'is.null', select: 'id' }).catch(() => [])]);
  const lastSun = dayAdd(weekSunday(today()), -7);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('أجور عمال اليومية'))}</h1>
      <div class="muted">${esc(tr('العمال باليومية تُصرف أجورهم مرة كل أسبوع على الأقل (المادة 90). الأيام من سجل الحضور، ويمكن تعديلها قبل الاعتماد.'))}</div></div>
    ${has('owner', 'admin', 'hr') || hrCanPay() ? `<form id="dwf" class="row" style="gap:6px"><input type="date" name="d" value="${lastSun}" max="${today()}" aria-label="${esc(tr('بداية الأسبوع'))}"><button class="btn pri">${esc(tr('إعداد مسير الأسبوع'))}</button></form>` : ''}</div>
    <p class="muted small">${esc(tr('عمال اليومية الحاليون'))}: <b class="num">${workers.length}</b>${workers.length ? '' : ' — ' + esc(tr('اختر «باليومية» في طريقة الأجر من ملف الموظف'))}</p>
    <div class="card">${tbl([{ t: 'الأسبوع', h: w => `<span class="num">${fdate(w.week_start)} – ${fdate(w.week_end)}</span>` }, { t: 'الحالة', h: w => badge(w.status) }],
      weeks, { onRow: true, empty: 'لا توجد مسيرات أسبوعية بعد' })}</div>`;
  if ($('#dwf', page)) $('#dwf', page).onsubmit = ev => { ev.preventDefault(); const b = ev.target.querySelector('button');
    busy(b, async () => { try { const id = await db.rpc('wage_week_prepare', { p_company: S.cid, p_start: weekSunday(formData(ev.target).d) }); location.hash = '#/dailypay?w=' + id; } catch (e) { toast(e.message); } }); };
  bindRows(page, weeks, w => location.hash = '#/dailypay?w=' + w.id);
};
const hrCanPay = () => typeof hrCan === 'function' && hrCan('hr_pay');
async function dailyWeek(page, wid) {
  const [[w], lines, em] = await Promise.all([db.get('wage_weeks', { id: 'eq.' + wid }), db.get('wage_week_lines', { week_id: 'eq.' + wid }), employeesMap()]);
  if (!w) { page.innerHTML = '<div class="err">غير موجود</div>'; return; }
  const draft = w.status === 'draft', edit = draft && (has('owner', 'admin', 'hr') || hrCanPay()), sum = k => lines.reduce((a, l) => a + n0(l[k]), 0);
  page.innerHTML = `<div class="head"><div><a href="#/dailypay" class="small back">${esc(tr('أجور عمال اليومية'))}</a><h1>${esc(tr('أسبوع'))} <span class="num">${fdate(w.week_start)} – ${fdate(w.week_end)}</span> ${badge(w.status)}</h1>
      <div class="muted">${esc(arCount(lines.length, 'عامل'))} · ${esc(tr('الصافي'))} <b class="num">${money(sum('net'))}</b></div></div>
    <div class="row">${edit ? `<button class="btn" id="dre">${esc(tr('إعادة الاحتساب من الحضور'))}</button>` : ''}${draft && payFin() ? `<button class="btn pri" id="dap">${esc(tr('اعتماد وترحيل القيد'))}</button>` : ''}${w.status === 'approved' && payFin() ? `<button class="btn pri" id="dpd">${esc(tr('تسجيل الصرف'))}</button>` : ''}<button class="btn" id="dpr">${esc(tr('طباعة'))}</button></div></div>
    <div class="card" id="dwt">${tbl([{ t: 'العامل', h: l => esc(uT((em[l.employee_id] || {}).full_name) || '') + (l.note ? ` <span class="muted small">${esc(uN(l.note))}</span>` : '') },
      { t: 'أيام الحضور', r: 1, h: l => `<span class="num">${l.att_days}</span>` }, { t: 'الأيام المستحقة', r: 1, h: l => `<span class="num">${+l.days}</span>` }, { t: 'الأجر اليومي', r: 1, h: l => money(l.rate) },
      { t: 'إضافي', r: 1, h: l => money(l.overtime) + (n0(l.ot_hours) ? ` <span class="muted small num">(${r2(l.ot_hours)})</span>` : '') + (r2(l.ot_hours) !== r2(l.att_ot_hours) ? ` <span class="badge">${esc(tr('المعتمد في الحضور'))} <span class="num">${r2(l.att_ot_hours)}</span></span>` : '') }, { t: 'الإجمالي', r: 1, h: l => money(l.gross) },
      { t: 'حسميات', r: 1, h: l => money(l.deductions) }, { t: 'الصافي', r: 1, h: l => '<b>' + money(l.net) + '</b>' }], lines,
      { onRow: true, empty: 'لا يوجد عمال يومية في هذا الأسبوع', foot: `<td>${esc(tr('الإجمالي'))}</td><td></td><td></td><td></td><td class="r num">${money(sum('overtime'))}</td><td class="r num">${money(sum('gross'))}</td><td class="r num">${money(sum('deductions'))}</td><td class="r num">${money(sum('net'))}</td>` })}</div>
    <p class="muted small">${esc(tr('أجر ساعة العمل الإضافي = أجر الساعة + 50% (المادة 107)، وأجر الساعة = الأجر اليومي ÷ 8 أو ÷ ساعات ورديته حسب إعداد «أجر الساعة». الإضافي المعتمد يأتي من الحضور، ويوم الراحة أو العطلة الذي اعتُمد كله إضافيا يُحسب إضافيا لا يوما. الحسميات (الغرامات) لا تتجاوز نصف الأجر المستحق (المادة 93). اشتراكات التأمينات لعمال اليومية تُسجّل في منصة التأمينات وتُخصم هنا يدويا إن وُجدت.'))}</p>`;
  if (edit) bindRows(page, lines, l => modal(tr('تعديل') + ': ' + (uT((em[l.employee_id] || {}).full_name) || ''), `<div class="fg">${field('الأيام المستحقة', inp('days', +l.days, 'type="number" step="0.5" min="0" max="7"'))}${field('ساعات العمل الإضافي', inp('ot', +l.ot_hours, 'type="number" step="0.5" min="0"'))}${field('حسميات', inp('de', +l.deductions, 'type="number" step="0.01" min="0"'))}${field('ملاحظة', inp('note', l.note || ''))}</div>`,
    { onOk: async f => { await db.rpc('wage_week_set_line', { p_week: wid, p_emp: l.employee_id, p_days: +f.days || 0, p_ot: +f.ot || 0, p_deductions: +f.de || 0, p_note: f.note || null }); route(); } }));
  if ($('#dre', page)) $('#dre', page).onclick = () => busy($('#dre', page), async () => { try { await db.rpc('wage_week_prepare', { p_company: S.cid, p_start: w.week_start }); route(); } catch (e) { toast(e.message); } });
  if ($('#dap', page)) $('#dap', page).onclick = async () => { if (!await confirmBox(tr('اعتماد مسير الأسبوع'), tr('بعد الاعتماد يُرحّل قيد الأجور ولا يمكن تعديل المسير.'), tr('اعتماد'))) return;
    try { await db.rpc('wage_week_approve', { p_week: wid }); toast(tr('تم الاعتماد')); route(); } catch (e) { toast(e.message); } };
  if ($('#dpd', page)) $('#dpd', page).onclick = () => modal(tr('تسجيل الصرف'), field('من حساب', `<select name="acc">${opt('1120', 'البنك')}${opt('1110', 'الصندوق')}</select>`),
    { ok: 'تسجيل', onOk: async f => { await db.rpc('wage_week_mark_paid', { p_week: wid, p_account: f.acc }); toast(tr('سُجل الصرف')); route(); } });
  $('#dpr', page).onclick = () => printBlock($('#dwt', page), tr('أجور عمال اليومية') + ' ' + fdate(w.week_start) + ' – ' + fdate(w.week_end));
}
