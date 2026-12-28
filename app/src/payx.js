'use strict';
/* ===== Payroll and attendance gaps of the department review (0298) =====
   Payroll:   #/offcycle (off-cycle runs: bonus, correction, final settlement, retro), #/retro (retroactive differences), #/payvar
              (variance against the previous payroll), #/eosliab (end-of-service liability, IAS 19 estimate)
   Costs:     #/paybudget, #/costsplit, #/gosirecon (GOSI monthly invoice), #/housingadv (housing paid in advance), #/ticketprov,
              #/abroad (staff outside the Kingdom)
   Attendance:#/autoroster, #/flexshifts, #/attdevices (devices that push their punches)
   Leave:     #/leavepol (policies above the law, company leave types), #/leaveplan (plan, carry-over Art. 110, blackouts), #/absence
              (Art. 80 counter and warning letter); employee: #/myleave */
const PXR = () => has('owner', 'admin', 'hr', 'finance') || hrCan('hr_pay');
const PXF = () => has('owner', 'finance');
const pxNo = page => { page.innerHTML = `<div class="err">${esc(tr('غير مصرح'))}</div>`; };
const pxHead = (t, sub, btns = '') => `<div class="head"><div><h1>${esc(tr(t))}</h1>${sub ? `<div class="muted">${esc(tr(sub))}</div>` : ''}</div>${btns ? `<div class="row">${btns}</div>` : ''}</div>`;
const pxKpi = xs => `<div class="grid">${xs.map(([t, v, m, c]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num ${c || ''}">${m ? money(v) : esc(String(v))}</div></div>`).join('')}</div>`;
const pxBtn = (id, t, c = '') => `<button type="button" class="btn ${c}" id="${id}">${esc(tr(t))}</button>`;
const pxEmp = e => e ? `${esc(uT(e.full_name) || uN(e.name) || '')} <span class="muted small num">${esc(e.emp_no || '')}</span>` : '—';
const pxYM = (y, m) => `<span class="num">${String(m).padStart(2, '0')}/${y}</span>`;
const pxDl = (rows, name) => { const a = document.createElement('a'); a.href = URL.createObjectURL(templateXlsx(rows)); a.download = name; a.click(); };
const pxDepts = () => cache.pxd || (cache.pxd = db.get('departments', { company_id: 'eq.' + S.cid, order: 'name', select: 'id,name' }).catch(() => []));

/* ---------- off-cycle runs ---------- */
const OC_KIND = { bonus: 'مكافآت', correction: 'تصحيح بعد الاعتماد', settlement: 'مخالصات نهائية', retro: 'فروقات بأثر رجعي', other: 'أخرى' };
VIEWS['#/offcycle'] = async (page, arg) => {
  if (!(PXR() || payPrep())) return pxNo(page);
  if (arg) return ocRun(page, arg);
  const runs = await db.get('pay_oc_runs', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 200 });
  const d = new Date();
  page.innerHTML = pxHead('مسيرات خارج الدورة', 'مسير مكافآت مستقل، أو تصحيح بعد اعتماد المسير الشهري، أو صرف مخالصة نهائية خلال الشهر، أو فروقات بأثر رجعي. لكل مسير اعتماد الموارد البشرية ثم المالية، وقيده، وملف حماية الأجور وملف البنك. المسير الشهري يبقى واحدا لكل شهر.',
      payPrep() ? pxBtn('ocn', 'مسير جديد', 'pri') : '') +
    `<div class="card">${tbl([{ t: 'المسير', h: r => esc(uT(r.title)) }, { t: 'النوع', h: r => esc(tr(OC_KIND[r.kind])) }, { t: 'الشهر', h: r => pxYM(r.year, r.month) },
      { t: 'الحالة', h: r => badge(r.status) + (r.status === 'draft' && r.hr_ok_at ? ` <span class="badge info">${esc(tr('اعتمدته الموارد البشرية'))}</span>` : '') }], runs, { onRow: true, empty: 'لا توجد مسيرات خارج الدورة' })}</div>`;
  bindRows(page, runs, r => location.hash = '#/offcycle/' + r.id);
  if ($('#ocn', page)) $('#ocn', page).onclick = () => modal(tr('مسير جديد'), `<div class="fg">${field('النوع', `<select name="k">${Object.entries(OC_KIND).map(([k, t]) => opt(k, tr(t))).join('')}</select>`)}
      ${field('العنوان', inp('t', '', 'required maxlength="120"'))}${field('السنة', inp('y', d.getFullYear(), 'type="number" min="2020" max="2100"'))}
      ${field('الشهر', `<select name="m">${[...Array(12)].map((_, i) => opt(i + 1, i + 1, d.getMonth() + 1)).join('')}</select>`)}${field('تاريخ الصرف', `<input type="date" name="pd" value="${today()}">`)}
      ${field('ملاحظة', inp('n', '', 'maxlength="500"'), 'wide')}</div>`,
    { ok: 'إنشاء', onOk: async f => { const id = await db.rpc('pay_oc_create', { p_company: S.cid, p_kind: f.k, p_title: f.t, p_year: +f.y, p_month: +f.m, p_pay_date: blank(f.pd), p_note: blank(f.n) }); location.hash = '#/offcycle/' + id; } });
};
// an off-cycle line in the shape of a payroll line, for the WPS / bank files and the payslip (hr.js)
const ocAsLine = l => Object.assign({ transport: 0, allowances: 0, arrears: 0, overtime: 0, bonus: n0(l.other), absence: 0, att_absence: 0, late_deduction: 0, sick_deduction: 0,
  penalty_fine: 0, damages: 0, advance: 0, leave_paid: 0, carry_in: 0, housing_paid: 0, paid_days: 30 }, l);
async function ocRun(page, id) {
  const [[r], lines, em] = await Promise.all([db.get('pay_oc_runs', { id: 'eq.' + id }), db.get('pay_oc_lines', { run_id: 'eq.' + id }), employeesMap()]);
  if (!r) { page.innerHTML = `<div class="err">${esc(tr('المسير غير موجود'))}</div>`; return; }
  lines.sort((a, b) => String((em[a.employee_id] || {}).emp_no).localeCompare(String((em[b.employee_id] || {}).emp_no)));
  const draft = r.status === 'draft', edit = draft && payPrep(), sum = k => lines.reduce((a, l) => a + n0(l[k]), 0);
  const signBtn = !draft || !lines.length ? '' : !r.hr_ok_at ? (has('owner', 'admin', 'hr') ? pxBtn('ocs', 'اعتماد الموارد البشرية', 'pri') : '') : PXF() ? pxBtn('oca', 'الاعتماد وترحيل القيد', 'pri') : '';
  page.innerHTML = `<div class="head"><div><a href="#/offcycle" class="small back">${esc(tr('مسيرات خارج الدورة'))}</a><h1>${esc(uT(r.title))} ${badge(r.status)}</h1>
      <div class="muted">${esc(tr(OC_KIND[r.kind]))} · ${pxYM(r.year, r.month)} · ${esc(arCount(lines.length, 'موظف'))} · ${esc(tr('الصافي'))} <b class="num">${money(sum('net'))}</b></div>
      ${r.prepared_name ? `<div class="muted small">${esc(tr('أعدّه'))}: ${esc(uT(r.prepared_name))}${r.hr_ok_name ? ' · ' + esc(tr('اعتمدته الموارد البشرية')) + ': ' + esc(r.hr_ok_name) : ''}${r.approved_name ? ' · ' + esc(tr('الاعتماد النهائي')) + ': ' + esc(uT(r.approved_name)) : ''}</div>` : ''}
      ${draft && r.return_note ? `<div class="note">${esc(tr('أُعيد المسير للتعديل'))}: ${esc(r.return_note)}</div>` : ''}</div>
    <div class="row">${edit ? pxBtn('ocl', r.kind === 'settlement' ? 'إضافة مخالصة' : 'إضافة موظف') : ''}${edit && ['bonus', 'other', 'correction'].includes(r.kind) ? pxBtn('ocb', 'تعبئة جماعية') : ''}
      ${edit && r.kind === 'retro' ? pxBtn('ocr', 'جلب الفروقات المعتمدة') : ''}${signBtn}${draft && r.hr_ok_at && has('owner', 'admin', 'hr', 'finance') ? pxBtn('ocx', 'إرجاع للتعديل') : ''}
      ${r.status === 'approved' && PXF() ? pxBtn('ocp', 'تسجيل الصرف', 'pri') : ''}${lines.length ? pxBtn('ocw', 'ملف حماية الأجور') + pxBtn('ock', 'ملف البنك') : ''}${pxBtn('ocprn', 'طباعة')}
      ${edit && !r.hr_ok_at ? pxBtn('ocd', 'حذف المسير') : ''}</div></div>
    <div class="card" id="oct">${tbl([{ t: 'الموظف', h: l => pxEmp(em[l.employee_id]) + (l.note ? ` <div class="muted small">${esc(uN(l.note))}</div>` : '') },
      { t: 'الأساسي', r: 1, h: l => money(l.basic) }, { t: 'السكن', r: 1, h: l => money(l.housing) },
      { t: 'مبالغ أخرى', r: 1, h: l => money(l.other) + (l.parts ? `<div class="muted small">${l.parts.map(p => esc(tr(p.t || '')) + ' ' + money(p.amt) + ' (' + esc(p.a) + ')').join('<br>')}</div>` : '') },
      { t: 'التأمينات', r: 1, h: l => money(l.gosi) }, { t: 'حسميات', r: 1, h: l => money(l.deductions) }, { t: 'الصافي', r: 1, h: l => '<b>' + money(l.net) + '</b>' }], lines,
      { onRow: true, sticky: true, empty: 'لا توجد بنود بعد', foot: `<td>${esc(tr('الإجمالي'))}</td>${['basic', 'housing', 'other', 'gosi', 'deductions', 'net'].map(k => `<td class="r num">${money(sum(k))}</td>`).join('')}` })}
      <p class="muted small">${esc(tr('حصة المنشأة في التأمينات'))}: <span class="num">${money(sum('employer_gosi'))}</span>. ${esc(tr('التأمينات تُحسب على الأساسي والسكن فقط (فرق الاشتراك على أجر الشهر)، والمكافآت والمبالغ الأخرى لا تدخل في الأجر الخاضع. الحسميات لا تزيد على نصف المبلغ (م93) إلا في المخالصة النهائية حيث تُحسم الديون المستحقة بسبب العمل (م88).'))}</p></div>`;
  const lineBox = (l, e) => {
    const settle = r.kind === 'settlement', parts = (l && l.parts) || [];
    const d = modal(tr('بند') + ': ' + (e ? uT(e.full_name) : tr('موظف')), `<div class="fg">${l ? '' : field('الموظف', `<select name="e" required><option value="">—</option>${Object.values(em).filter(x => !x.end_date || x.end_date >= r.year + '-' + String(r.month).padStart(2, '0') + '-01' || settle).map(x => opt(x.id, x.emp_no + ' · ' + uT(x.full_name))).join('')}</select>`, 'wide')}
      ${settle ? `${field('آخر يوم عمل', `<input type="date" name="end" value="${(e && e.end_date) || today()}">`)}${field('سبب انتهاء الخدمة', `<select name="why">${eosOpts(e && e.end_reason, e && e.gender)}</select>`)}${eosEvent()}
        <div class="wide muted small">${esc(tr('يُحسب من «مكافأة نهاية الخدمة»: المكافأة على حساب 2500 (المخصص) وبدل الإجازات على 2510 إن وُجدا، وإلا على مصروف الرواتب. يمكن تعديل المبالغ بعد الحساب.'))}</div>
        ${parts.map((p, i) => field(tr(p.t || '') + ' (' + p.a + ')', inp('pa' + i, p.amt, 'type="number" step="0.01" min="0"'))).join('')}`
      : `${r.kind === 'bonus' ? '' : field('فرق الأساسي', inp('b', l ? l.basic : 0, 'type="number" step="0.01" min="0"')) + field('فرق السكن', inp('h', l ? l.housing : 0, 'type="number" step="0.01" min="0"'))}
        ${field(r.kind === 'bonus' ? 'المكافأة' : 'مبالغ أخرى (إضافي، بدلات، مكافأة)', inp('o', l ? l.other : 0, 'type="number" step="0.01" min="0"'))}`}
      ${field('حسميات (سلفة أو مستحق على الموظف)', inp('dd', l ? l.deductions : 0, 'type="number" step="0.01" min="0"'))}${field('ملاحظة', inp('nt', l ? l.note || '' : '', 'maxlength="300"'), 'wide')}</div>
      ${l ? `<button type="button" class="btn sm" id="ocrm">${esc(tr('حذف البند'))}</button>` : ''}`, {
      onOk: async f => { const emp = l ? l.employee_id : f.e; if (!emp) throw new Error(tr('اختر الموظف'));
        if (settle && (!l || !parts.length)) { if (!f.why) throw new Error(tr('اختر سبب انتهاء العلاقة'));
          await db.rpc('pay_oc_fill_settlement', Object.assign({ p_run: id, p_emp: emp, p_end: f.end, p_reason: f.why, p_deductions: +f.dd || 0 }, f.why === 'resignw' ? { p_event: blank(f.ev), p_event_on: blank(f.evd) } : {})); }
        else if (settle) await db.rpc('pay_oc_set_line', { p_run: id, p_emp: emp, p_basic: 0, p_housing: 0, p_other: 0, p_deductions: +f.dd || 0, p_note: blank(f.nt), p_parts: parts.map((p, i) => Object.assign({}, p, { amt: +f['pa' + i] || 0 })) });
        else await db.rpc('pay_oc_set_line', { p_run: id, p_emp: emp, p_basic: +f.b || 0, p_housing: +f.h || 0, p_other: +f.o || 0, p_deductions: +f.dd || 0, p_note: blank(f.nt) });
        route(); } });
    if (settle) { const es = $('[name=e]', d), rs = eosReason(d, $('[name=why]', d), () => ((e || em[es && es.value]) || {}).gender);
      if (es) es.addEventListener('change', () => { const x = em[es.value]; if (x && x.end_date) { $('[name=end]', d).value = x.end_date; if (EOS_REASONS[x.end_reason]) $('[name=why]', d).value = x.end_reason; } rs(); }); }
    if ($('#ocrm', d)) $('#ocrm', d).onclick = () => busy($('#ocrm', d), async () => { try { await db.rpc('pay_oc_remove_line', { p_run: id, p_emp: l.employee_id }); d.close(); route(); } catch (er) { toast(er.message); } });
  };
  // 0370: a run of settlements takes the approved ones as they are; a line is removed, never retyped
  const ocPick = async () => { const xs = await db.rpc('settlements_to_pay', { p_company: S.cid }).catch(e => { toast(e.message); return null; }); if (!xs) return;
    modal(tr('إضافة مخالصة'), xs.length ? `<p class="small">${esc(tr('المخالصات المعتمدة التي لم تُصرف. يُصرف المبلغ المعتمد كما هو.'))}</p>${xs.map(x => `<label class="row small" style="gap:6px"><input type="checkbox" data-ocf="${esc(x.id)}" style="width:auto"> ${pxEmp({ full_name: x.name, emp_no: x.emp_no })} · <span class="num">${fdate(x.end)}</span> · <b class="num">${money(x.total)}</b></label>`).join('')}`
        : `<div class="note">${esc(tr('لا توجد مخالصة معتمدة تنتظر الصرف. احسبها واحفظها من «مكافأة نهاية الخدمة»، ثم اعتمدها من «مستحقات نهاية الخدمة».'))} <a href="#/dues" data-ia="dlgx">${esc(tr('مستحقات نهاية الخدمة'))}</a></div>`,
      xs.length ? { ok: 'إضافة', onOk: async (f, d) => { const ids = $$('[data-ocf]:checked', d).filter(lfSeen).map(x => x.dataset.ocf); if (!ids.length) throw new Error(tr('اختر مخالصة واحدة على الأقل')); for (const s of ids) await db.rpc('pay_oc_fill_final', { p_run: id, p_settlement: s }); route(); } } : { ok: 'إغلاق' }); };
  const ocLine = l => { const d = modal(tr('بند') + ': ' + (uT((em[l.employee_id] || {}).full_name) || ''), `<div class="tw"><table><tbody>${(l.parts || []).map(p => `<tr><td>${esc(tr(p.t || ''))}</td><td class="r num">${money(p.amt)}</td></tr>`).join('')}<tr><td>${esc(tr('التأمينات'))}</td><td class="r num">${money(l.gosi)}</td></tr><tr><td>${esc(tr('حسميات'))}</td><td class="r num">${money(l.deductions)}</td></tr></tbody><tfoot><tr><td>${esc(tr('الصافي'))}</td><td class="r num">${money(l.net)}</td></tr></tfoot></table></div>
      <p class="muted small">${esc(tr('المبلغ من المخالصة المعتمدة. لتغييره احذف البند ثم أعد فتح المخالصة بسبب من «مكافأة نهاية الخدمة».'))}</p><button type="button" class="btn sm" id="ocrm">${esc(tr('حذف البند'))}</button>`, { ok: 'إغلاق' });
    $('#ocrm', d).onclick = () => busy($('#ocrm', d), async () => { try { await db.rpc('pay_oc_remove_line', { p_run: id, p_emp: l.employee_id }); d.close(); route(); } catch (er) { toast(er.message); } }); };
  if (edit && r.kind === 'settlement') bindRows(page, lines, ocLine);
  else if (edit) bindRows(page, lines, l => lineBox(l, em[l.employee_id]));
  else bindRows(page, lines, l => payslip(Object.assign({ _r: { year: r.year, month: r.month } }, ocAsLine(l)), em[l.employee_id]));
  const on = (k, fn) => { const b = $('#' + k, page); if (b) b.onclick = () => fn(b); };
  on('ocl', () => r.kind === 'settlement' ? ocPick() : lineBox(null, null));
  on('ocb', () => modal(tr('تعبئة جماعية'), `<div class="fg">${field('القسم', `<select name="dp"><option value="">${esc(tr('كل الموظفين'))}</option></select>`)}${field('مبلغ لكل موظف', inp('a', '', 'type="number" step="0.01" min="0"'))}
      ${field('أو نسبة من الأساسي %', inp('p', '', 'type="number" step="0.1" min="0"'))}${field('ملاحظة', inp('n', '', 'maxlength="300"'))}</div>`, {
    ok: 'تعبئة', onOk: async f => { const ids = Object.values(em).filter(x => !x.end_date && (!f.dp || x.department_id === f.dp)).map(x => x.id);
      const n = await db.rpc('pay_oc_fill', { p_run: id, p_emps: ids, p_amount: +f.a || 0, p_pct: +f.p || null, p_note: blank(f.n) }); toast(tr('أُضيف') + ' ' + n); route(); } }));
  if ($('#ocb', page)) pxDepts().then(ds => { const s = $('#dlg [name=dp]'); if (s) s.insertAdjacentHTML('beforeend', ds.map(x => opt(x.id, uN(x.name))).join('')); });
  on('ocr', b => busy(b, async () => { try { const n = await db.rpc('pay_oc_fill_retro', { p_run: id }); toast(n ? tr('أُضيفت فروقات') + ' ' + n + ' ' + tr('موظف') : tr('لا توجد فروقات معتمدة غير مصروفة')); route(); } catch (e) { toast(e.message); } }));
  on('ocs', b => busy(b, async () => { try { await db.rpc('pay_oc_sign', { p_run: id }); toast(tr('تم الاعتماد')); route(); } catch (e) { toast(e.message); } }));
  on('oca', async () => { if (!await confirmBox(tr('اعتماد المسير'), tr('بعد الاعتماد يُرحّل القيد ولا يمكن تعديل المسير.'), tr('اعتماد'))) return;
    try { await db.rpc('pay_oc_approve', { p_run: id }); toast(tr('تم الاعتماد')); route(); } catch (e) { toast(e.message); } });
  on('ocx', () => modal(tr('إرجاع المسير للتعديل'), field('سبب الإرجاع', '<textarea name="n" rows="3"></textarea>'), { ok: 'إرجاع', onOk: async f => { await db.rpc('pay_oc_return', { p_run: id, p_note: f.n || '' }); route(); } }));
  on('ocp', () => s81Cash(modal(tr('تسجيل الصرف'), field('من حساب', `<select name="acc">${opt('1120', tr('البنك'))}${opt('1110', tr('الصندوق'))}</select>`) + `<div data-why hidden>${field('سبب الصرف بهذا المبلغ', '<textarea name="why" rows="2" maxlength="500"></textarea>', 'wide')}</div>`, { ok: 'تسجيل', onOk: async (f, d) => { try { await db.rpc('pay_oc_mark_paid', { p_run: id, p_account: f.acc, ...((f.why || '').trim() ? { p_why: f.why } : {}) }); } catch (e) { if (/لا تساوي مخالصة/.test(e.message)) $('[data-why]', d).hidden = false; throw e; } toast(tr('سُجل الصرف')); route(); } }), lines.reduce((a, l) => a + n0(l.net), 0), HS81.noIban(lines, em), em));
  const asRun = { id: r.id, year: r.year, month: r.month, pay_date: r.pay_date };
  on('ocw', () => wpsFile(asRun, lines.map(ocAsLine), em));
  on('ock', () => bankFile(asRun, lines.map(ocAsLine), em));
  on('ocprn', () => printBlock($('#oct', page), r.title + ' ' + r.month + '/' + r.year));
  on('ocd', async () => { if (!await confirmBox(tr('حذف المسير'), tr('يُحذف المسير وبنوده.'), tr('حذف'))) return; try { await db.rpc('pay_oc_delete', { p_run: id }); location.hash = '#/offcycle'; } catch (e) { toast(e.message); } });
}

/* ---------- retroactive differences ---------- */
VIEWS['#/retro'] = async page => {
  if (!PXR()) return pxNo(page);
  const rows = await db.rpc('retro_list', { p_company: S.cid }); setTimeout(() => tripsTaken(page), 0);   // after the list: its notes are put under the title, which must be there first
  const pend = rows.filter(x => x.status === 'pending'), sum = a => a.reduce((s, x) => s + n0(x.amount), 0);
  const ST = { pending: ['بانتظار القرار', 'wait'], approved: ['معتمد', 'ok'], dismissed: ['مرفوض', ''] };
  page.innerHTML = pxHead('الأثر الرجعي للرواتب', 'زيادة أو بدل بتاريخ سريان داخل مسير معتمد: يحسب وعد الفرق لكل شهر (الأساسي والسكن والبدلات والإضافي) مع فرق التأمينات، وبعد موافقتك يُصرف في المسير الشهري التالي ضمن «مستحقات الشهر السابق» أو في مسير فروقات خارج الدورة.',
      payPrep() ? pxBtn('rsc', 'البحث عن الفروقات', 'pri') + pxBtn('rsa', 'فحص كل الموظفين') : '') +
    pxKpi([['فروقات بانتظار القرار', pend.length], ['مبلغها', sum(pend.filter(x => n0(x.amount) > 0)), 1], ['معتمدة لم تُصرف بعد', sum(rows.filter(x => x.status === 'approved' && !(x.settled && (x.settled.status && x.settled.status !== 'draft')) && !(x.settled && (x.settled.oc || x.settled.fs)))), 1]]) +
    `<div class="card">${pend.length && has('owner', 'admin', 'hr') ? `<div class="row" style="margin-bottom:8px">${pxBtn('rap', 'اعتماد المحدد', 'pri sm')}${pxBtn('rdm', 'رفض المحدد', 'sm')}</div>` : ''}
    ${tbl([{ t: '', h: x => x.status === 'pending' && n0(x.amount) > 0 && has('owner', 'admin', 'hr') ? `<input type="checkbox" data-ri="${x.id}" aria-label="${esc(tr('تحديد'))}" checked>` : '' },
      { t: 'الموظف', h: x => pxEmp(x) }, { t: 'شهر المسير', h: x => pxYM(x.year, x.month) },
      { t: 'الأساسي', r: 1, h: x => money(x.basic) }, { t: 'السكن', r: 1, h: x => money(x.housing) }, { t: 'بدلات أخرى', r: 1, h: x => money(x.other) }, { t: 'الإضافي', r: 1, h: x => money(x.overtime) },
      { t: 'الفرق', r: 1, h: x => '<b>' + money(x.amount) + '</b>' }, { t: 'تأمينات الموظف', r: 1, h: x => money(x.gosi) },
      { t: 'الحالة', h: x => `<span class="badge ${ST[x.status][1]}">${esc(tr(ST[x.status][0]))}</span>` + (x.settled ? ' <span class="muted small">' + (x.settled.fs ? esc(tr('في المخالصة')) : x.settled.oc ? esc(tr('في مسير خارج الدورة')) : esc(tr('في مسير')) + ' ' + pxYM(x.settled.year, x.settled.month)) + '</span>' : '') + (n0(x.amount) < 0 ? ` <span class="badge bad">${esc(tr('صُرف زيادة'))}</span>` : '') }],
      rows, { empty: 'لا توجد فروقات. اضغط «البحث عن الفروقات» بعد تعديل راتب أو بدل بتاريخ سابق.' })}</div>
    <p class="muted small">${esc(tr('الفرق بالسالب يعني أن الموظف صُرف له أكثر من المستحق؛ لا يحسمه وعد من الراتب لأن الحسم يحتاج موافقة العامل الكتابية (م92). الحسميات على الأيام (الغياب والإجازة بدون أجر) لا يعاد حسابها على الأجر الجديد لصالح الموظف.'))}</p>`;
  s88Look(page).catch(() => {});
  const scan = all => b => busy(b, async () => { try { let n = 0; const t = new Date(today() + 'T00:00:00Z'); for (let i = 12; i >= 0; i--) n += n0(await db.rpc('retro_scan', { p_company: S.cid, p_months: 12, p_all: all, p_on: new Date(Date.UTC(t.getUTCFullYear(), t.getUTCMonth() - i, 1)).toISOString().slice(0, 10) })); toast(n ? tr('وُجدت فروقات') + ': ' + n : tr('لا توجد فروقات جديدة')); route(); } catch (e) { toast(e.message); } });
  if ($('#rsc', page)) $('#rsc', page).onclick = e => scan(false)(e.currentTarget);
  if ($('#rsa', page)) $('#rsa', page).onclick = e => scan(true)(e.currentTarget);
  const decide = ok => async () => { const ids = $$('[data-ri]:checked', page).filter(lfSeen).map(x => x.dataset.ri); if (!ids.length) return toast(tr('حدد فرقا واحدا على الأقل'));
    try { await db.rpc('retro_decide', { p_ids: ids, p_approve: ok, p_note: null }); toast(tr('تم')); route(); } catch (e) { toast(e.message); } };
  if ($('#rap', page)) { $('#rap', page).onclick = decide(true); $('#rdm', page).onclick = decide(false); }
};

// on #/retro: what approved payrolls counted twice, and fines cancelled before Waad gave them back by itself. Both are read only until HR decides
async function s88Look(page) {
  if (!payPrep()) return;   // the server answers only who prepares pay (pay_prep_ok); a finance reader of this screen has nothing to decide here
  const em = await employeesMap(true), np = Math.max(1, Math.ceil(Object.keys(em).length / 1000)), twice = async () => { let o = []; for (let i = 0; i < np; i++) o = o.concat(await db.rpc('payroll_twice', np > 1 ? { p_company: S.cid, p_part: i, p_parts: np } : { p_company: S.cid })); return o; };
  const [tw0, dn0, fi0] = await Promise.all([twice().catch(() => null), db.rpc('pay_missed_list', { p_company: S.cid }).catch(() => null), db.rpc('fines_unreturned', { p_company: S.cid }).catch(() => null)]), tw = tw0 || [], fi = fi0 || [], dn = dn0 || [], ym = x => `${x.year}-${String(x.month).padStart(2, '0')}-01`; if (!page.isConnected) return;
  // not checked is not the same as nothing found
  if (!tw0 || !fi0 || !dn0) { const w = document.createElement('div'); w.className = 'note'; w.id = 's88x'; w.innerHTML = `${esc(tr('تعذر البحث عما حُسب مرتين أو لم يُصرف في المسيرات المعتمدة. هذا لا يعني أنه لا يوجد شيء.'))} <button type="button" class="btn sm">${esc(tr('إعادة المحاولة'))}</button>`; $('.head', page).insertAdjacentElement('afterend', w); $('button', w).onclick = () => { w.remove(); $$('#s88t,#s88d,#s88f', page).forEach(n => n.remove()); s88Look(page).catch(() => {}); }; }
  if (!(tw.length || fi.length || dn.length)) return;
  const n = document.createElement('div'), T = HS81.twiceSum(tw), who = x => s81Who([x.employee_id], em) + ` <span class="muted small num">${esc((em[x.employee_id] || {}).emp_no || '')}</span>`;
  n.innerHTML = (tw.length ? `<div class="card" id="s88t"><h2>${esc(tr('حُسب مرتين أو لم يُصرف في مسيرات معتمدة'))}</h2><p class="small">${esc(tr('أُعدّ مسير وكان الشهر الذي قبله مسودة، أو سُجل صرف مسير فيه غرامة، فدخلت الأيام أو المبالغ نفسها في مسيرين. لا يرد وعد شيئا ولا يحسمه بنفسه: راجع الأسماء ثم رد ما حُسم مكررا بمسير خارج الدورة. وما صُرف مكررا لا يُحسم من أجر الموظف بغير موافقته الكتابية (م92).'))}</p>${tw.some(x => x.kind === 'missed') ? `<p class="note small">${esc(tr('أيام عمل لم تدخل في أي مسير'))}: ${esc(tr(S88_CHK))}</p>` : ''}
      ${pxKpi([['للموظفين: حُسم مرتين أو لم يُصرف', T.taken, 1], ['صُرف مرتين', T.paid, 1], ['موظفون', new Set(tw.map(x => x.employee_id)).size]])}
      ${tbl([{ t: 'الموظف', h: who }, { t: 'شهر المسير', h: x => pxYM(x.year, x.month) }, { t: 'النوع', h: x => esc(tr((HS81.TWICE[x.kind] || [x.kind])[0])) + (x.kind === 'missed' ? `<div class="small">${s88Seen(x.paid)}</div>` : '') }, { t: 'المقدار', r: 1, h: x => x.qty == null ? '—' : `<span class="num">${n0(x.qty)}</span> ${esc(tr(x.kind === 'ot' ? 'ساعة' : x.kind === 'late' ? 'دقيقة' : 'يوم'))}` }, { t: 'المبلغ', r: 1, h: x => money(x.amount) }, { t: '', h: x => x.kind === 'missed' && isHR() ? `<button type="button" class="btn sm" data-md="${ym(x)}" data-e="${esc(x.employee_id)}">${esc(tr('تمت معالجتها'))}</button>` : '' }], tw, {})}</div>` : '')
    + (dn.length ? `<div class="card" id="s88d"><h2>${esc(tr('أيام أُغلقت بعد المراجعة'))}</h2>
      ${tbl([{ t: 'الموظف', h: who }, { t: 'شهر المسير', h: x => pxYM(x.year, x.month) }, { t: 'المقدار', r: 1, h: x => `<span class="num">${n0(x.qty)}</span> ${esc(tr('يوم'))}` }, { t: 'المبلغ', r: 1, h: x => money(x.amount) }, { t: 'ملاحظة', h: x => `<span data-nt>${esc(x.note)}</span><div class="muted small"><span data-nt>${esc(x.by_name || '')}</span> <span class="num">${esc(saT(x.at))}</span></div>` }, { t: '', h: x => isHR() ? `<button type="button" class="btn sm" data-md="${ym(x)}" data-o="1" data-e="${esc(x.employee_id)}">${esc(tr('إعادة فتح'))}</button>` : '' }], dn, {})}</div>` : '')
    + (fi.length ? `<div class="card" id="s88f"><h2>${esc(tr('غرامات أُلغيت بعد التظلم ولم تُرد'))}</h2><p class="small">${esc(tr('أُلغيت قبل أن يصبح ردها تلقائيا. قرر لكل موظف: تُرد في مسيره القادم أو مخالصته، أو سبق ردها بطريق آخر.'))}</p>
      ${tbl([{ t: 'الموظف', h: who }, { t: 'شهر المسير', h: x => pxYM(x.year, x.month) }, { t: 'المبلغ', r: 1, h: x => money(x.amount) }, { t: '', h: x => isHR() ? `<button type="button" class="btn sm pri" data-fr="1" data-e="${esc(x.employee_id)}" data-r="${esc(x.run_id)}">${esc(tr('رد المبلغ'))}</button> <button type="button" class="btn sm" data-fr="0" data-e="${esc(x.employee_id)}" data-r="${esc(x.run_id)}">${esc(tr('سبق رده'))}</button>` : '' }], fi, { page: false, search: false })}</div>` : '');
  $('.head', page).insertAdjacentElement('afterend', n);
  n.addEventListener('click', ev => { const b = ev.target.closest('[data-md]'); if (!b) return; const at = { p_company: S.cid, p_emp: b.dataset.e, p_month: b.dataset.md };
    if (b.dataset.o) return busy(b, async () => { try { await db.rpc('pay_missed_set', { ...at, p_note: null }); toast(tr('تم')); route(); } catch (e) { toast(e.message); } });
    modal(tr('تمت معالجتها'), `<p class="small">${esc(tr('يُغلق القيد بملاحظتك واسمك وتاريخ اليوم، ولا يصرف وعد شيئا. ويمكن إعادة فتحه.'))}</p>${field('ماذا وجدت؟', '<textarea name="w" maxlength="500" required></textarea>')}`,
      { ok: 'إغلاق القيد', onOk: async f => { await db.rpc('pay_missed_set', { ...at, p_note: (f.w || '').trim() }); toast(tr('تم')); setTimeout(route, 0); } }); });
  $$('[data-fr]', n).forEach(b => b.onclick = () => busy(b, async () => { try { await db.rpc('fine_return_set', { p_run: b.dataset.r, p_emp: b.dataset.e, p_pay: b.dataset.fr === '1' }); toast(tr('تم')); route(); } catch (e) { toast(e.message); } }));
}

/* ---------- payroll variance ---------- */
const PV_FLAG = { wage: 'تغير الراتب', overtime: 'إضافي غير معتاد', bonus: 'مكافأة', ded: 'حسميات غير معتادة', arrears: 'مستحقات سابقة', net: 'تغير الصافي', days: 'جزء من الشهر' };
VIEWS['#/payvar'] = async (page, arg, q) => {
  if (!(PXR() || payPrep())) return pxNo(page);
  const runs = await db.get('payroll_runs', { company_id: 'eq.' + S.cid, order: 'year.desc,month.desc', select: 'id,year,month,status', limit: 36 });
  if (!runs.length) { page.innerHTML = pxHead('فروقات المسير') + `<div class="note">${esc(tr('لا توجد مسيرات بعد'))}</div>`; return; }
  const rid = (q && q.get('run')) || runs[0].id, pid = q && q.get('prev'), pct = +((q && q.get('pct')) || 10);
  const x = await db.rpc('payroll_variance', { p_run: rid, p_prev: pid || null, p_pct: pct });
  const v = (r, k, i) => n0(r.v[k][i]), diff = (r, k) => r2(v(r, k, 0) - v(r, k, 1));
  const ST = { new: ['منضم', 'info'], left: ['مغادر', 'wait'] };
  const flt = (q && q.get('f')) || 'chg', rows = x.rows.filter(r => flt === 'all' || r.status || r.flags.length);
  const T = x.totals, tdiff = k => r2(n0(T[k][0]) - n0(T[k][1]));
  page.innerHTML = pxHead('فروقات المسير', 'مراجعة المسير قبل الاعتماد: الفرق عن المسير السابق لكل موظف وبند، والمنضمون والمغادرون، والإضافي والحسميات غير المعتادة.') +
    `<form class="row" id="pvf" style="gap:6px;margin-bottom:10px">${field('المسير', `<select name="run">${runs.map(r => opt(r.id, r.month + '/' + r.year + ' · ' + tr(STATUS[r.status][0]), rid)).join('')}</select>`)}
      ${field('مقارنة مع', `<select name="prev"><option value="">${esc(tr('المسير السابق'))}</option>${runs.filter(r => r.id !== rid).map(r => opt(r.id, r.month + '/' + r.year, pid)).join('')}</select>`)}
      ${field('حد التغير غير المعتاد %', inp('pct', pct, 'type="number" min="1" max="500" style="width:90px"'))}
      ${field('العرض', `<select name="f">${opt('chg', tr('التغيرات فقط'), flt)}${opt('all', tr('كل الموظفين'), flt)}</select>`)}<button class="btn">${esc(tr('عرض'))}</button></form>` +
    (x.prev ? pxKpi([['عدد الموظفين', x.totals.count[0] + ' (' + (x.totals.count[0] - x.totals.count[1] >= 0 ? '+' : '') + (x.totals.count[0] - x.totals.count[1]) + ')'],
      ['الإجمالي', tdiff('gross'), 1, tdiff('gross') ? 'bad' : ''], ['الصافي', tdiff('net'), 1], ['حصة المنشأة في التأمينات', tdiff('er_gosi'), 1]])
      + `<p class="muted small">${esc(tr('الأرقام أعلاه فرق المسير'))} ${pxYM(x.run.year, x.run.month)} ${esc(tr('عن'))} ${pxYM(x.prev.year, x.prev.month)}. ${esc(tr('الإجمالي الآن'))} <span class="num">${money(T.gross[0])}</span>.</p>`
      : `<div class="note">${esc(tr('لا يوجد مسير سابق للمقارنة'))}</div>`) +
    `<div class="card" id="pvt">${tbl([{ t: 'الموظف', h: r => pxEmp(r) + (r.status ? ` <span class="badge ${ST[r.status][1]}">${esc(tr(ST[r.status][0]))}</span>` : '') + (r.dept ? `<div class="muted small">${esc(uN(r.dept))}</div>` : '') },
      ...[['basic', 'الأساسي'], ['housing', 'السكن'], ['other', 'النقل والبدلات'], ['overtime', 'الإضافي'], ['bonus', 'مكافأة'], ['arrears', 'مستحقات سابقة'], ['ded', 'الحسميات'], ['gosi', 'التأمينات'], ['net', 'الصافي']]
        .map(([k, t]) => ({ t, r: 1, h: r => `${money(v(r, k, 0))}${diff(r, k) ? `<div class="small ${diff(r, k) > 0 ? 'ok' : 'bad'}">${diff(r, k) > 0 ? '+' : ''}${moneyN(diff(r, k))}</div>` : ''}` })),
      { t: 'ملاحظات', h: r => r.flags.map(f => `<span class="badge wait">${esc(tr(PV_FLAG[f]))}</span>`).join(' ') }], rows, { sticky: true, empty: 'لا توجد تغيرات عن المسير السابق' })}</div>
    <div class="row">${pxBtn('pvp', 'طباعة')}${pxBtn('pvx', 'تنزيل Excel')}<a class="btn" href="#/payroll/${rid}">${esc(tr('فتح المسير'))}</a></div>`;
  $('#pvf', page).onsubmit = ev => { ev.preventDefault(); const f = formData(ev.target); location.hash = '#/payvar?run=' + f.run + (f.prev ? '&prev=' + f.prev : '') + '&pct=' + (f.pct || 10) + '&f=' + f.f; };
  $('#pvp', page).onclick = () => printBlock($('#pvt', page), tr('فروقات المسير') + ' ' + x.run.month + '/' + x.run.year);
  $('#pvx', page).onclick = () => pxDl([[tr('الرقم'), tr('الموظف'), tr('الحالة'), ...['basic', 'housing', 'other', 'overtime', 'bonus', 'arrears', 'ded', 'gosi', 'net'].flatMap(k => [k, k + ' prev'])],
    ...rows.map(r => [r.emp_no, r.name, r.status, ...['basic', 'housing', 'other', 'overtime', 'bonus', 'arrears', 'ded', 'gosi', 'net'].flatMap(k => [v(r, k, 0), v(r, k, 1)])])], 'payroll-variance-' + x.run.year + '-' + x.run.month + '.xlsx');
};

/* ---------- end-of-service liability and the IAS 19 estimate ---------- */
VIEWS['#/eosliab'] = async (page, arg, q) => {
  if (!has('owner', 'admin', 'hr', 'finance')) return pxNo(page);
  const asOf = (q && q.get('d')) || today(), hist = await db.get('eos_assumptions', { company_id: 'eq.' + S.cid, order: 'at.desc', limit: 50 }).catch(() => []), pick = q && q.get('a'), off = pick === '0';
  const cur = off ? null : hist.find(h => String(h.id) === pick) || hist.find(h => h.as_of <= asOf) || hist[0], A = cur ? cur.a : null;
  const x = await db.rpc('eos_liability', { p_company: S.cid, p_as_of: asOf, p_assume: A });
  page.innerHTML = pxHead('التزام نهاية الخدمة', 'مكافأة نهاية الخدمة المستحقة لكل الموظفين في تاريخ، على أساس انتهاء العقد من صاحب العمل (م84) وعلى أساس الاستقالة (م85)، مقابل رصيد مخصص نهاية الخدمة في الدفاتر.',
      `<form id="elf" class="row" style="gap:6px"><input type="date" name="d" value="${esc(asOf)}" aria-label="${esc(tr('التاريخ'))}"><button class="btn">${esc(tr('عرض'))}</button></form>${pxBtn('elx', 'تنزيل بيانات الموظفين للخبير الاكتواري')}`) +
    pxKpi([['الالتزام على أساس الإنهاء (م84)', x.full, 1], ['على أساس الاستقالة (م85)', x.resign, 1], ['المقيّد في حساب المخصص 2500', x.booked, 1], ['الفرق عن الإنهاء', r2(n0(x.full) - n0(x.booked)), 1, Math.abs(n0(x.full) - n0(x.booked)) > 1 ? 'bad' : '']]) +
    `<div class="card"><h2>${esc(tr('تقدير المعيار المحاسبي الدولي 19 (وحدة الائتمان المتوقعة)'))}</h2>
      <p class="muted small">${esc(tr('تقدير تقريبي بافتراضات منشأتك لمناقشته مع خبير اكتواري، وليس تقييما اكتواريا. لا يُرحّل قيدا: قيد الفرق يُسجل يدويا بعد اعتماد التقييم.'))}</p>
      <form id="iaf" class="fg">${field('معدل الخصم السنوي %', inp('disc', A ? A.disc : '', 'type="number" step="0.01" min="0" max="30" required'))}${field('نمو الرواتب السنوي %', inp('growth', A ? A.growth : '', 'type="number" step="0.01" min="0" max="30" required'))}
        ${field('معدل ترك العمل السنوي %', inp('turnover', A ? A.turnover : '', 'type="number" step="0.1" min="0" max="100" required'))}${field('سن التقاعد', inp('ret_age', A ? A.ret_age : '', 'type="number" min="40" max="80" required'))}
        ${field('سنوات الخدمة المتبقية لمن لا يُعرف تاريخ ميلاده', inp('horizon', A ? A.horizon : '', 'type="number" min="1" max="50" required'))}${field('ملاحظة أو مصدر الافتراضات', inp('note', cur ? cur.note || '' : '', 'maxlength="500"'), 'wide')}<div class="wide"><button class="btn pri">${esc(tr('حفظ الافتراضات واحتساب التقدير'))}</button>${A ? ' ' + pxBtn('iac', 'إلغاء التقدير', 'sm') : ''}</div></form>
      ${x.dbo != null ? pxKpi([['التزام المنافع المحددة (تقدير)', x.dbo, 1], ['تكلفة الخدمة الحالية للسنة', x.service_cost, 1], ['تكلفة الفائدة للسنة', x.interest, 1]]) : ''}
      ${hist.length ? `<h3>${esc(tr('سجل الافتراضات'))}</h3><div id="iah">${tbl([{ t: 'كما في', h: h => fdate(h.as_of) + (cur && cur.id === h.id ? ` <span class="badge ok">${esc(tr('المستخدمة'))}</span>` : '') }, { t: 'الخصم / النمو / الترك %', h: h => `<span class="num">${h.a.disc} / ${h.a.growth} / ${h.a.turnover}</span>` }, { t: 'أدخلها', h: h => `<span data-nt>${esc(h.by_name || '—')}</span> <span class="num small muted">${fdate(saT(h.at).slice(0, 10))}</span>` }, { t: 'ملاحظة', h: h => `<span data-nt>${esc(h.note || '')}</span>` }], hist, { onRow: true, search: false })}</div>` : ''}</div>
    <div class="card" id="elt">${tbl([{ t: 'الموظف', h: r => pxEmp(r) + (r.dept ? `<div class="muted small">${esc(uN(r.dept))}</div>` : '') }, { t: 'تاريخ المباشرة', h: r => fdate(r.hire) },
      { t: 'الأجر', r: 1, h: r => money(r.wage) }, { t: 'سنوات الخدمة', r: 1, h: r => `<span class="num">${(+r.years).toFixed(2)}</span>` },
      { t: 'على أساس الإنهاء', r: 1, h: r => money(r.full) }, { t: 'على أساس الاستقالة', r: 1, h: r => money(r.resign) }, ...(x.dbo != null ? [{ t: 'التقدير الاكتواري', r: 1, h: r => money(r.ias && r.ias.dbo) }] : [])], x.rows, { empty: 'لا يوجد موظفون' })}</div>
    <p class="muted small">${esc(tr('الأجر = آخر أجر شامل (الأساسي والسكن والنقل والبدلات). سنوات الخدمة بتقويم عقود العمل (م10) بعد استبعاد الإجازات بدون أجر التي تجاوزت 20 يوما (م116). لا يشمل بدل الإجازات (انظر مخصص الإجازات).'))}</p>`;
  $('#elf', page).onsubmit = ev => { ev.preventDefault(); location.hash = '#/eosliab?d=' + formData(ev.target).d; };
  if (has('owner', 'finance') || can('je')) $('#elt', page).insertAdjacentHTML('beforebegin', `<div class="note small">${esc(tr('القيد الشهري للمخصص (مدين المصروف، دائن 2500) من شاشة'))} <a href="#/eosprov">${esc(tr('مخصص نهاية الخدمة'))}</a></div>`);
  $('#iaf', page).onsubmit = ev => { ev.preventDefault(); const f = formData(ev.target); db.rpc('eos_assume_save', { p_company: S.cid, p_as_of: asOf, p_a: { disc: +f.disc, growth: +f.growth, turnover: +f.turnover, ret_age: +f.ret_age, horizon: +f.horizon }, p_note: blank(f.note) }).then(id => { toast(tr('حُفظت الافتراضات')); const h = '#/eosliab?d=' + asOf + '&a=' + id; if (location.hash === h) route(); else location.hash = h; }).catch(e => toast(e.message)); };
  if (hist.length) bindRows($('#iah', page), hist, h => location.hash = '#/eosliab?d=' + asOf + '&a=' + h.id);
  if ($('#iac', page)) $('#iac', page).onclick = () => location.hash = '#/eosliab?d=' + asOf + '&a=0';
  $('#elx', page).onclick = async () => { accessNote('report', { ref: 'eos:' + asOf, label: tr('بيانات نهاية الخدمة') });
    const em = await employeesMap();
    pxDl([[tr('الرقم الوظيفي'), tr('الاسم'), tr('الجنس'), tr('الجنسية'), tr('تاريخ الميلاد'), tr('تاريخ المباشرة'), tr('القسم'), tr('الأجر الشامل'), tr('الأساسي'), tr('سنوات الخدمة'), tr('على أساس الإنهاء'), tr('على أساس الاستقالة')],
      ...x.rows.map(r => { const e = em[r.emp] || {}; return [r.emp_no, r.name, e.gender || '', e.is_saudi ? 'SA' : (e.nationality || ''), e.birth_date || '', r.hire, r.dept || '', n0(r.wage), n0(e.basic), +(+r.years).toFixed(4), n0(r.full), n0(r.resign)]; })],
      'eos-census-' + asOf + '.xlsx'); };
};

/* ---------- payroll budget ---------- */
VIEWS['#/paybudget'] = async (page, arg, q) => {
  if (!PXR()) return pxNo(page);
  const y = +((q && q.get('y')) || new Date().getFullYear()), [rows, ds] = await Promise.all([db.rpc('pay_budget_report', { p_company: S.cid, p_year: y }), pxDepts()]);
  const sum = (k, a = rows) => a.reduce((s, r) => s + n0(r[k]), 0), act = r => n0(r.a_sal) + n0(r.a_gosi), bud = r => n0(r.b_sal) + n0(r.b_gosi) + n0(r.b_other);
  page.innerHTML = pxHead('ميزانية الرواتب مقابل الفعلي', 'ميزانية تكلفة العاملين لكل قسم وشهر (الرواتب، حصة المنشأة في التأمينات، تكاليف أخرى، العدد والتوظيف المخطط) مقابل المسيرات المعتمدة: الشهري وخارج الدورة وأجور اليومية.',
      `<form id="pbf" class="row" style="gap:6px"><input type="number" name="y" value="${y}" min="2020" max="2100" style="width:90px" aria-label="${esc(tr('السنة'))}"><button class="btn">${esc(tr('عرض'))}</button></form>${has('owner', 'admin', 'hr', 'finance') ? pxBtn('pbn', 'إدخال ميزانية', 'pri') : ''}`) +
    pxKpi([['الميزانية للسنة', rows.reduce((s, r) => s + bud(r), 0), 1], ['الفعلي حتى الآن', rows.reduce((s, r) => s + act(r), 0), 1],
      ['الانحراف', rows.reduce((s, r) => s + act(r) - bud(r), 0), 1, rows.reduce((s, r) => s + act(r) - bud(r), 0) > 0 ? 'bad' : '']]) +
    `<div class="card" id="pbt">${tbl([{ t: 'القسم', h: r => esc(r.dept_name || '') }, { t: 'الشهر', h: r => `<span class="num">${esc(String(r.month).slice(0, 7))}</span>` },
      { t: 'العدد المخطط', r: 1, h: r => `<span class="num">${r.b_head}${r.b_hires ? ' (+' + r.b_hires + ')' : ''}</span>` }, { t: 'العدد الفعلي', r: 1, h: r => `<span class="num">${r.a_head}</span>` },
      { t: 'الميزانية', r: 1, h: r => money(bud(r)) }, { t: 'الفعلي', r: 1, h: r => money(act(r)) },
      { t: 'الانحراف', r: 1, h: r => { const d = r2(act(r) - bud(r)); return `<span class="${d > 0 ? 'bad' : 'ok'}">${money(d)}</span>${bud(r) ? ` <span class="muted small num">${Math.round(d / bud(r) * 100)}%</span>` : ''}`; } }],
      rows, { empty: 'لا توجد ميزانية ولا مسيرات معتمدة لهذه السنة' })}</div>`;
  $('#pbf', page).onsubmit = ev => { ev.preventDefault(); location.hash = '#/paybudget?y=' + formData(ev.target).y; };
  if ($('#pbn', page)) $('#pbn', page).onclick = () => modal(tr('إدخال ميزانية'), `<div class="fg">${field('القسم', `<select name="dp"><option value="">${esc(tr('كل المنشأة / بدون قسم'))}</option>${ds.map(x => opt(x.id, uN(x.name))).join('')}</select>`)}
      ${field('من شهر', `<input type="month" name="m" value="${y}-01" required>`)}${field('عدد الأشهر', inp('n', 12, 'type="number" min="1" max="12"'))}
      ${field('العدد المخطط', inp('hc', 0, 'type="number" min="0"'))}${field('توظيف مخطط', inp('hi', 0, 'type="number" min="0"'))}
      ${field('الرواتب الشهرية', inp('s', 0, 'type="number" step="0.01" min="0"'))}${field('حصة المنشأة في التأمينات', inp('g', 0, 'type="number" step="0.01" min="0"'))}
      ${field('تكاليف أخرى (مخصصات، تذاكر، تأمين طبي)', inp('o', 0, 'type="number" step="0.01" min="0"'))}${field('ملاحظة', inp('nt', '', 'maxlength="300"'))}</div>
      <p class="muted small">${esc(tr('المبالغ لكل شهر، وتُكرر على عدد الأشهر المختار.'))}</p>`,
    { onOk: async f => { await db.rpc('pay_budget_set', { p_company: S.cid, p_dept: blank(f.dp), p_month: f.m + '-01', p_months: +f.n || 1,
      p_row: { headcount: +f.hc || 0, hires: +f.hi || 0, salaries: +f.s || 0, gosi: +f.g || 0, other: +f.o || 0, note: f.nt } }); route(); } });
};

/* ---------- cost split ---------- */
VIEWS['#/costsplit'] = async page => {
  if (!has('owner', 'admin', 'hr', 'finance')) return pxNo(page);
  const [em, ccs, sp] = await Promise.all([employeesMap(), db.get('cost_centers', { company_id: 'eq.' + S.cid, order: 'code' }).catch(() => []), db.get('emp_cost_splits', { company_id: 'eq.' + S.cid })]);
  const by = {}; sp.forEach(s => (by[s.employee_id] = by[s.employee_id] || []).push(s));
  const ccn = id => { const c = ccs.find(x => x.id === id); return c ? c.code + ' · ' + c.name : '—'; };
  const rows = Object.values(em).filter(e => !e.end_date);
  page.innerHTML = pxHead('توزيع تكلفة الموظفين', 'يحمّل قيد المسير راتب الموظف وحصة المنشأة في التأمينات على أكثر من مركز تكلفة أو مشروع بنسب ثابتة (المجموع 100%). بدون توزيع يُحمّل على مركز تكلفة الموظف.') +
    `<div class="card">${tbl([{ t: 'الموظف', h: e => pxEmp(e) }, { t: 'مركز التكلفة الأساسي', h: e => esc(e.cost_center_id ? ccn(e.cost_center_id) : '—') },
      { t: 'التوزيع', h: e => by[e.id] ? by[e.id].map(s => `<span class="badge">${esc(ccn(s.cost_center_id))} <span class="num">${+s.pct}%</span></span>`).join(' ') : '<span class="muted small">' + esc(tr('بدون توزيع')) + '</span>' }],
      rows, { onRow: true, empty: 'لا يوجد موظفون' })}</div>
    <p class="muted small">${esc(tr('مراكز تكلفة المشاريع تُنشأ تلقائيا مع كل مشروع. إن كانت ساعات الموظف تُرحّل إلى المشروع من الجداول الزمنية (تكلفة العمل في المشاريع) فلا توزّع راتبه على المشروع نفسه هنا حتى لا تُحمّل التكلفة مرتين.'))}</p>`;
  bindRows(page, rows, e => { const cur = by[e.id] || [], n = Math.max(cur.length, 2) + 1;
    modal(tr('توزيع تكلفة') + ': ' + uT(e.full_name), `<div id="csr">${[...Array(n)].map((_, i) => `<div class="row" style="gap:6px;margin-bottom:6px"><select data-cc="${i}" aria-label="${esc(tr('مركز التكلفة'))}"><option value="">—</option>${ccs.map(c => opt(c.id, c.code + ' · ' + uN(c.name), (cur[i] || {}).cost_center_id)).join('')}</select>
        <input type="number" data-pc="${i}" min="0" max="100" step="0.01" value="${cur[i] ? +cur[i].pct : ''}" style="width:100px" aria-label="%"> %</div>`).join('')}</div>
      <p class="muted small">${esc(tr('اترك كل الأسطر فارغة لإلغاء التوزيع.'))}</p>`, { onOk: async (f, d) => {
        const rs = [...Array(n)].map((_, i) => ({ cc: $(`[data-cc="${i}"]`, d).value, pct: +$(`[data-pc="${i}"]`, d).value })).filter(x => x.cc && x.pct > 0);
        await db.rpc('cost_split_set', { p_emp: e.id, p_rows: rs }); route(); } }); });
};

/* ---------- GOSI invoice reconciliation ---------- */
VIEWS['#/gosirecon'] = async (page, arg, q) => {
  if (!PXR()) return pxNo(page);
  const runs = await db.get('payroll_runs', { company_id: 'eq.' + S.cid, order: 'year.desc,month.desc', select: 'id,year,month,status', limit: 36 });
  const rid = (q && q.get('run')) || (runs[0] || {}).id;
  const last = rid ? (await db.get('gosi_recons', { run_id: 'eq.' + rid, order: 'created_at.desc', limit: 1 }).catch(() => []))[0] : null;
  const ST = { ok: ['مطابق', 'ok'], wage_diff: ['الأجر المسجل مختلف', 'bad'], amount_diff: ['مبلغ الاشتراك مختلف', 'bad'], not_in_invoice: ['في المسير وليس في الفاتورة (غير مسجل؟)', 'wait'], not_in_payroll: ['في الفاتورة وليس في المسير (لم يُستبعد؟)', 'wait'] };
  page.innerHTML = pxHead('مطابقة فاتورة التأمينات الشهرية', 'نزّل فاتورة الاشتراكات الشهرية من حساب منشأتك في التأمينات الاجتماعية (Excel أو CSV) وارفعها هنا: يطابقها وعد موظفا موظفا مع المسير بالهوية أو الإقامة.') +
    (runs.length ? `<div class="card"><div class="fg">${field('المسير', `<select id="grr">${runs.map(r => opt(r.id, r.month + '/' + r.year, rid)).join('')}</select>`)}
      <div><label class="btn pri" style="margin:0">${esc(tr('رفع ملف الفاتورة'))}<input type="file" id="grf" accept=".xlsx,.csv" hidden></label></div></div><div id="grm"></div></div>` : `<div class="note">${esc(tr('لا توجد مسيرات بعد'))}</div>`) +
    `<div id="grres"></div>`;
  const show = x => { $('#grres', page).innerHTML = pxKpi([['مطابق', x.summary.ok], ['الأجر مختلف', x.summary.wage_diff, 0, x.summary.wage_diff ? 'bad' : ''], ['المبلغ مختلف', x.summary.amount_diff, 0, x.summary.amount_diff ? 'bad' : ''],
      ['غير موجود في الفاتورة', x.summary.not_in_invoice], ['غير موجود في المسير', x.summary.not_in_payroll], ['إجمالي المسير', x.summary.payroll_total, 1], ['إجمالي الفاتورة', x.summary.invoice_total, 1]]) +
    `<div class="card" id="grt">${tbl([{ t: 'الموظف', h: l => esc(uN(l.name) || '') + ` <span class="muted small num">${esc(l.nid || '')}</span>` }, { t: 'الأجر في المسير', r: 1, h: l => money(l.base) }, { t: 'الأجر في الفاتورة', r: 1, h: l => money(l.wage) },
      { t: 'الاشتراك في المسير', r: 1, h: l => money(l.pay) }, { t: 'الاشتراك في الفاتورة', r: 1, h: l => money(l.invoice) }, { t: 'النتيجة', h: l => `<span class="badge ${ST[l.status][1]}">${esc(tr(ST[l.status][0]))}</span>` }], x.lines)}</div>
      <div class="row">${pxBtn('grp', 'طباعة')}</div>`;
    $('#grp', page).onclick = () => printBlock($('#grt', page), tr('مطابقة فاتورة التأمينات')); };
  if (last) show(last);
  if (!runs.length) return;
  $('#grr', page).onchange = e => location.hash = '#/gosirecon?run=' + e.target.value;
  $('#grf', page).onchange = async ev => { const file = ev.target.files[0]; if (!file) return;
    try { const sf = await readSheetFile(file), hdr = sf.hdr.map(h => String(h == null ? '' : h).trim());
      const guess = h => { h = h.toLowerCase(); return /iqama|national|هوية|إقامة|اقامة|id|السجل المدني|رقم المشترك/.test(h) ? 'id' : /wage|أجر|اجر|salary|راتب/.test(h) ? 'wage' : /contrib|اشتراك|amount|مبلغ|total|الإجمالي|اجمالي/.test(h) ? 'amount' : /name|اسم/.test(h) ? 'name' : ''; };
      const F = { '': '—', id: 'رقم الهوية / الإقامة', name: 'الاسم', wage: 'الأجر الخاضع للاشتراك', amount: 'مبلغ الاشتراك الشهري' };
      $('#grm', page).innerHTML = `<div class="tw"><table><thead><tr><th>${esc(tr('عمود الملف'))}</th><th>${esc(tr('يعني'))}</th></tr></thead><tbody>${hdr.map((h, i) => `<tr><td>${esc(h)}</td><td><select data-gi="${i}">${Object.entries(F).map(([k, t]) => opt(k, tr(t), guess(h))).join('')}</select></td></tr>`).join('')}</tbody></table></div>
        <button type="button" class="btn pri" id="grgo" style="margin-top:8px">${esc(tr('مطابقة'))}</button>`;
      $('#grgo', page).onclick = () => busy($('#grgo', page), async () => { const m = hdr.map((h, i) => $(`[data-gi="${i}"]`, page).value);
        if (!m.includes('id') || !(m.includes('amount') || m.includes('wage'))) return toast(tr('حدد عمود الهوية وعمود الأجر أو المبلغ'));
        const rows = sf.body.map(({ r }) => { const o = {}; m.forEach((k, i) => { if (k) o[k] = k === 'id' || k === 'name' ? String(r[i] == null ? '' : r[i]).trim() : Number(String(r[i] == null ? '' : r[i]).replace(/[^\d.-]/g, '')) || 0; }); return o; }).filter(o => o.id);
        try { show(await db.rpc('gosi_recon', { p_run: rid, p_rows: rows, p_tol: 1 })); $('#grm', page).innerHTML = ''; } catch (e) { toast(e.message); } }); } catch (e) { toast(e.message); } };
};

/* ---------- housing allowance paid in advance ---------- */
VIEWS['#/housingadv'] = async page => {
  if (!PXR()) return pxNo(page);
  const [rows, em] = await Promise.all([db.rpc('housing_adv_list', { p_company: S.cid }), employeesMap()]);
  const ST = { pending: ['بانتظار الصرف', 'wait'], paid: ['صُرف', 'ok'], cancelled: ['ملغى', ''] };
  page.innerHTML = pxHead('بدل السكن المدفوع مقدما', 'صرف بدل السكن مقدما (ستة أشهر أو سنة مثلا): يُقيّد سلفة على الموظف، ثم يسترد مسير كل شهر بدل سكن ذلك الشهر من الصافي، فيبقى البدل جزءا من الأجر الشهري ومن أجر التأمينات ولا يُصرف مرتين. المتبقي عند ترك العمل دَين على الموظف يُحسم في المخالصة.',
      payPrep() ? pxBtn('han', 'دفعة سكن مقدمة', 'pri') : '') +
    pxKpi([['بانتظار الصرف', rows.filter(r => r.status === 'pending').reduce((a, r) => a + n0(r.amount), 0), 1], ['المتبقي على الموظفين', rows.filter(r => r.status === 'paid').reduce((a, r) => a + n0(r.left), 0), 1]]) +
    `<div class="card">${tbl([{ t: 'الموظف', h: r => pxEmp(r) + (r.ended ? ` <span class="badge bad">${esc(tr('انتهت خدمته'))}</span>` : '') }, { t: 'من شهر', h: r => `<span class="num">${esc(String(r.start).slice(0, 7))}</span>` },
      { t: 'الأشهر', r: 1, h: r => `<span class="num">${r.months}</span>` }, { t: 'المبلغ', r: 1, h: r => money(r.amount) }, { t: 'المتبقي', r: 1, h: r => r.status === 'paid' ? money(r.left) : '—' },
      { t: 'الحالة', h: r => `<span class="badge ${ST[r.status][1]}">${esc(tr(ST[r.status][0]))}</span>` }], rows, { onRow: true, empty: 'لا توجد دفعات سكن مقدمة' })}</div>`;
  bindRows(page, rows, r => { if (r.status !== 'pending') return;
    const d = modal(uN(r.name), `<p>${esc(tr('المبلغ'))}: <b>${money(r.amount)}</b> · <span class="num">${r.months}</span> ${esc(tr('شهر'))}</p>${PXF() ? field('من حساب', `<select name="acc">${opt('1120', tr('البنك'))}${opt('1110', tr('الصندوق'))}</select>`) : ''}
      <div class="row">${PXF() ? pxBtn('hap', 'صرف الآن', 'pri') : ''}${payPrep() ? pxBtn('hac', 'إلغاء') : ''}</div>`);
    if ($('#hap', d)) $('#hap', d).onclick = () => busy($('#hap', d), async () => { try { await db.rpc('housing_adv_pay', { p_id: r.id, p_account: d.querySelector('[name=acc]').value }); d.close(); toast(tr('تم')); route(); } catch (e) { toast(e.message); } });
    if ($('#hac', d)) $('#hac', d).onclick = () => busy($('#hac', d), async () => { try { await db.rpc('housing_adv_cancel', { p_id: r.id }); d.close(); route(); } catch (e) { toast(e.message); } }); });
  if ($('#han', page)) $('#han', page).onclick = () => modal(tr('دفعة سكن مقدمة'), `<div class="fg">${field('الموظف', `<select name="e" required><option value="">—</option>${Object.values(em).filter(e => !e.end_date && n0(e.housing) > 0).map(e => opt(e.id, e.emp_no + ' · ' + uT(e.full_name) + ' (' + moneyN(e.housing) + ')')).join('')}</select>`, 'wide')}
      ${field('الشهر الأول', `<input type="month" name="m" value="${today().slice(0, 7)}" required>`)}${field('عدد الأشهر', `<select name="n">${[12, 6, 3, 1].map(n => opt(n, n)).join('')}</select>`)}
      ${field('المبلغ (فارغ = بدل السكن × الأشهر)', inp('a', '', 'type="number" step="0.01" min="0"'))}${field('ملاحظة', inp('nt', '', 'maxlength="300"'))}</div>`,
    { onOk: async f => { await db.rpc('housing_adv_create', { p_emp: f.e, p_start: f.m + '-01', p_months: +f.n, p_amount: +f.a || null, p_note: blank(f.nt) }); route(); } });
};

/* ---------- travel-ticket provision ---------- */
VIEWS['#/ticketprov'] = async (page, arg, q) => {
  if (!(has('owner', 'admin', 'finance') || can('je'))) return pxNo(page);
  const asOf = (q && q.get('d')) || today(), x = await db.rpc('ticket_prov_preview', { p_company: S.cid, p_as_of: asOf });
  page.innerHTML = pxHead('مخصص تذاكر السفر', 'التذاكر المستحقة بالعقد ولم تُستخدم، وجزء الدورة الحالية، بسعر التذكرة التقديري في ملف الموظف. القيد يجعل رصيد حساب 2520 مساويا للالتزام (مدين مصروف التذاكر 5220)، وصرف التذكرة لاحقا يُخفّض الالتزام التالي فيُرد الفرق.',
      `<form id="tpf" class="row" style="gap:6px"><input type="date" name="d" value="${esc(asOf)}" max="${today()}" aria-label="${esc(tr('التاريخ'))}"><button class="btn">${esc(tr('عرض'))}</button></form>${Math.abs(n0(x.adjust)) >= 0.01 ? pxBtn('tpp', 'ترحيل قيد التسوية', 'pri') : ''}`) +
    pxKpi([['الالتزام المحسوب', x.total, 1], ['المقيّد في الدفاتر', x.booked, 1], ['التسوية المطلوبة', x.adjust, 1, Math.abs(n0(x.adjust)) >= 0.01 ? 'bad' : '']]) +
    (x.no_price ? `<div class="note warn">${esc(tr('موظفون لهم تذاكر بلا سعر تقديري في ملفهم، لا يدخلون في المخصص'))}: <span class="num">${x.no_price}</span></div>` : '') +
    `<div class="card">${tbl([{ t: 'الموظف', h: r => esc(uN(r.name)) }, { t: 'كل', r: 1, h: r => `<span class="num">${r.every}</span> ${esc(tr('شهر'))}` }, { t: 'الأشخاص', r: 1, h: r => `<span class="num">${r.persons}</span>` },
      { t: 'سعر التذكرة', r: 1, h: r => money(r.amount) }, { t: 'المستحق', r: 1, h: r => `<span class="num">${(+r.earned).toFixed(2)}</span>` }, { t: 'المستخدم', r: 1, h: r => `<span class="num">${r.used}</span>` },
      { t: 'الالتزام', r: 1, h: r => money(r.liability) }], x.rows, { empty: 'لا يوجد موظفون لهم تذاكر سفر في عقودهم' })}</div>`;
  $('#tpf', page).onsubmit = ev => { ev.preventDefault(); location.hash = '#/ticketprov?d=' + formData(ev.target).d; };
  if ($('#tpp', page)) $('#tpp', page).onclick = async () => { if (!await confirmBox(tr('ترحيل قيد التسوية'), money(x.adjust), tr('ترحيل'))) return;
    try { await db.rpc('ticket_prov_post', { p_company: S.cid, p_as_of: asOf }); toast(tr('رُحّل القيد')); route(); } catch (e) { toast(e.message); } };
};

/* ---------- payroll outside the Kingdom ---------- */
VIEWS['#/abroad'] = async (page, arg, q) => {
  if (!has('owner', 'admin', 'hr', 'finance')) return pxNo(page);
  const m = (q && q.get('m')) || today().slice(0, 7), [rows, ds] = await Promise.all([db.get('foreign_payroll', { company_id: 'eq.' + S.cid, month: 'eq.' + m + '-01', order: 'country,person' }), pxDepts()]);
  const sar = r => r2((n0(r.gross) + n0(r.employer_cost)) * n0(r.fx_rate)), open = rows.filter(r => !r.entry_id);
  page.innerHTML = pxHead('رواتب موظفين خارج المملكة', 'لفروع المجموعة في دول أخرى: تُسجل رواتب ذلك البلد يدويا بعملته وسعر الصرف، وتدخل تكلفتها بالريال في القيود وميزانية الرواتب. لا يحسب وعد أنظمة الدول الأخرى.',
      `<form id="abf" class="row" style="gap:6px"><input type="month" name="m" value="${esc(m)}" aria-label="${esc(tr('الشهر'))}"><button class="btn">${esc(tr('عرض'))}</button></form>${pxBtn('abn', 'إضافة', 'pri')}${open.length && PXF() ? pxBtn('abp', 'ترحيل الشهر') : ''}`) +
    pxKpi([['التكلفة بالريال', rows.reduce((a, r) => a + sar(r), 0), 1], ['غير مرحّل', open.reduce((a, r) => a + sar(r), 0), 1]]) +
    `<div class="card">${tbl([{ t: 'الاسم', h: r => esc(uT(r.person)) }, { t: 'البلد', h: r => esc(r.country) }, { t: 'الإجمالي', r: 1, h: r => `<span class="num">${moneyN(r.gross)} ${esc(r.currency)}</span>` },
      { t: 'تكلفة صاحب العمل', r: 1, h: r => `<span class="num">${moneyN(r.employer_cost)} ${esc(r.currency)}</span>` }, { t: 'سعر الصرف', r: 1, h: r => `<span class="num">${+r.fx_rate}</span>` },
      { t: 'التكلفة بالريال', r: 1, h: r => money(sar(r)) }, { t: 'الحالة', h: r => r.entry_id ? badge('posted') : badge('draft') }], rows, { onRow: true, empty: 'لا توجد سجلات لهذا الشهر' })}</div>`;
  $('#abf', page).onsubmit = ev => { ev.preventDefault(); location.hash = '#/abroad?m=' + formData(ev.target).m; };
  const box = r => { const d = modal(r ? uT(r.person) : tr('إضافة'), `<div class="fg">${field('الاسم', inp('person', r ? r.person : '', 'required maxlength="120"'))}${field('البلد', inp('country', r ? r.country : '', 'required maxlength="60"'))}
      ${field('العملة (رمز من 3 أحرف)', inp('currency', r ? r.currency : '', 'required maxlength="3" style="text-transform:uppercase" placeholder="AED"'))}${field('سعر الصرف إلى الريال', inp('fx', r ? +r.fx_rate : '', 'type="number" step="0.000001" min="0" required'))}
      ${field('الإجمالي', inp('gross', r ? +r.gross : '', 'type="number" step="0.01" min="0" required'))}${field('تكلفة صاحب العمل (اشتراكات وغيرها)', inp('employer', r ? +r.employer_cost : 0, 'type="number" step="0.01" min="0"'))}
      ${field('الصافي', inp('net', r ? +r.net : 0, 'type="number" step="0.01" min="0"'))}${field('القسم', `<select name="dept"><option value="">—</option>${ds.map(x => opt(x.id, uN(x.name), r && r.department_id)).join('')}</select>`)}
      ${field('ملاحظة', inp('note', r ? r.note || '' : '', 'maxlength="300"'), 'wide')}</div>${r && !r.entry_id ? pxBtn('abd', 'حذف', 'sm') : ''}`,
      r && r.entry_id ? {} : { onOk: async f => { await db.rpc('foreign_pay_save', { p_company: S.cid, p_id: r ? r.id : null, p_row: Object.assign(f, { month: m + '-01' }) }); route(); } });
    if ($('#abd', d)) $('#abd', d).onclick = () => busy($('#abd', d), async () => { try { await db.rpc('foreign_pay_delete', { p_id: r.id }); d.close(); route(); } catch (e) { toast(e.message); } }); };
  bindRows(page, rows, box); $('#abn', page).onclick = () => box(null);
  if ($('#abp', page)) $('#abp', page).onclick = () => modal(tr('ترحيل الشهر'), field('الحساب الدائن', `<select name="acc">${opt('1120', tr('البنك'))}${opt('1110', tr('الصندوق'))}${opt('2300', tr('الرواتب المستحقة'))}</select>`),
    { ok: 'ترحيل', onOk: async f => { await db.rpc('foreign_pay_post', { p_company: S.cid, p_month: m + '-01', p_account: f.acc }); toast(tr('رُحّل القيد')); route(); } });
};

/* ---------- suggested roster ---------- */
VIEWS['#/autoroster'] = async (page, arg, q) => {
  if (!isHR()) return pxNo(page);
  const [ds, shifts] = await Promise.all([pxDepts(), db.get('shifts', { company_id: 'eq.' + S.cid, order: 'start_time' })]);
  const dep = (q && q.get('d')) || (ds[0] || {}).id;
  if (!dep) { page.innerHTML = pxHead('الجدولة التلقائية') + `<div class="note">${esc(tr('أضف الأقسام أولا'))}</div>`; return; }
  const needs = await db.get('roster_needs', { department_id: 'eq.' + dep });
  const nd = (s, w) => (needs.find(n => n.shift_id === s && n.dow === w) || {}).headcount || '';
  const start = dayAdd(weekSunday(today()), 7);
  page.innerHTML = pxHead('الجدولة التلقائية للورديات', 'حدد احتياج القسم من كل وردية في كل يوم، فيقترح وعد الجدول: يستبعد الإجازات المعتمدة والمعلقة، ويعطي كل موظف يوم راحة في الأسبوع على الأقل (م104) ولا يتجاوز 48 ساعة أسبوعيا (م98)، ويوزع الأيام بالتساوي. تراجعه ثم تعتمده في جدول الورديات.') +
    `<div class="card"><div class="fg">${field('القسم', `<select id="ard">${ds.map(x => opt(x.id, uN(x.name), dep)).join('')}</select>`)}</div>
      <div class="tw"><table><thead><tr><th>${esc(tr('الوردية'))}</th>${DOW.map(d => `<th class="r">${esc(tr(d))}</th>`).join('')}</tr></thead><tbody>${shifts.map(s => `<tr><td>${esc(uN(s.name))} <span class="muted small num">${s.start_time.slice(0, 5)}–${s.end_time.slice(0, 5)}</span></td>
        ${DOW.map((_, w) => `<td class="r"><input type="number" min="0" max="500" data-nd="${s.id}:${w}" value="${nd(s.id, w)}" style="width:64px" aria-label="${esc(uN(s.name) + ' ' + tr(DOW[w]))}"></td>`).join('')}</tr>`).join('')}</tbody></table></div>
      <div class="row" style="margin-top:8px">${pxBtn('arn', 'حفظ الاحتياج')}</div></div>
    <div class="card"><form id="arf" class="row" style="gap:6px">${field('من', `<input type="date" name="f" value="${start}" min="${today()}">`)}${field('إلى', `<input type="date" name="t" value="${dayAdd(start, 6)}">`)}
      ${field('أقصى أيام عمل متتالية', `<select name="mc">${[6, 5, 4].map(n => opt(n, n)).join('')}</select>`)}<button class="btn pri">${esc(tr('اقتراح الجدول'))}</button></form><div id="arr"></div></div>`;
  $('#ard', page).onchange = e => location.hash = '#/autoroster?d=' + e.target.value;
  $('#arn', page).onclick = () => busy($('#arn', page), async () => { try {
    for (const s of shifts) for (let w = 0; w < 7; w++) { const v = +$(`[data-nd="${s.id}:${w}"]`, page).value || 0; if (v !== (+nd(s.id, w) || 0)) await db.rpc('roster_need_set', { p_dept: dep, p_shift: s.id, p_dows: [w], p_count: v }); }
    toast(tr('تم الحفظ')); route(); } catch (e) { toast(e.message); } });
  $('#arf', page).onsubmit = ev => { ev.preventDefault(); const f = formData(ev.target), b = ev.target.querySelector('button');
    busy(b, async () => { try { const x = await db.rpc('roster_suggest', { p_dept: dep, p_from: f.f, p_to: f.t, p_max_consec: +f.mc });
      const days = []; for (let d = f.f; d <= f.t; d = dayAdd(d, 1)) days.push(d);
      const emps = [...new Map(x.rows.map(r => [r.emp, r.name])).entries()], cell = (e, d) => x.rows.filter(r => r.emp === e && r.day === d).map(r => esc(r.shift_name)).join('<br>');
      $('#arr', page).innerHTML = (x.gaps.length ? `<div class="note warn">${esc(tr('احتياج لم يُغطّ'))}: ${x.gaps.map(g => `<span class="num">${esc(g.day)}</span> ${esc(g.shift_name)} (${g.missing})`).join('، ')}</div>` : '') +
        `<div class="tw" id="art"><table><thead><tr><th>${esc(tr('الموظف'))}</th>${days.map(d => `<th class="small">${esc(tr(dayName(d)))}<br><span class="num">${d.slice(5)}</span></th>`).join('')}</tr></thead>
          <tbody>${emps.map(([e, n]) => `<tr><td>${esc(n)}</td>${days.map(d => `<td class="small">${cell(e, d) || '<span class="muted">' + esc(tr('راحة')) + '</span>'}</td>`).join('')}</tr>`).join('')}</tbody></table></div>
        <div class="row" style="margin-top:8px">${x.rows.length ? pxBtn('ara', 'اعتماد الجدول', 'pri') : ''}${pxBtn('arp', 'طباعة')}</div>
        <p class="muted small">${esc(tr('عند الاعتماد يُكتب الجدول لكل موظفي القسم في الفترة: الوردية المقترحة أو راحة، ويحل محل ما كان في الجدول لتلك الأيام.'))}</p>`;
      $('#arp', page).onclick = () => printBlock($('#art', page), tr('جدول الورديات'));
      if ($('#ara', page)) $('#ara', page).onclick = () => busy($('#ara', page), async () => { try { const n = await db.rpc('roster_apply', { p_dept: dep, p_from: f.f, p_to: f.t, p_rows: x.rows }); toast(tr('تم') + ' (' + n + ')'); location.hash = '#/roster'; } catch (e) { toast(e.message); } });
    } catch (e) { toast(e.message); } }); };
};

/* ---------- flexible hours ---------- */
VIEWS['#/flexshifts'] = async (page, arg, q) => {
  if (!isHR()) return pxNo(page);
  const wk = (q && q.get('w')) || dayAdd(weekSunday(today()), -7);
  const [shifts, rep] = await Promise.all([db.get('shifts', { company_id: 'eq.' + S.cid, order: 'start_time' }), db.rpc('flex_week', { p_company: S.cid, p_week_start: wk }).catch(() => [])]);
  const hm = m => `<span class="num">${Math.floor(n0(m) / 60)}:${String(Math.round(n0(m) % 60)).padStart(2, '0')}</span>`;
  page.innerHTML = pxHead('الدوام المرن والمعيار الأسبوعي', 'الوردية المرنة: وقت البداية والنهاية نافذة يعمل فيها الموظف، مع ساعات أساسية يلزم حضورها (اختياري) وساعات عمل مطلوبة في اليوم؛ التأخير من بداية الساعات الأساسية فقط، والنقص عن الساعات المطلوبة يُحسب خروجا مبكرا. المعيار الأسبوعي يسمح بأكثر من 8 ساعات في اليوم (أسبوع مضغوط) ضمن 48 ساعة في الأسبوع و12 ساعة في مكان العمل (م98، م101).') +
    `<div class="card">${tbl([{ t: 'الوردية', h: s => esc(uN(s.name)) + ` <span class="muted small num">${s.start_time.slice(0, 5)}–${s.end_time.slice(0, 5)}</span>` },
      { t: 'النوع', h: s => s.flex ? `<span class="badge ok">${esc(tr('مرنة'))}</span>` : esc(tr('ثابتة')) }, { t: 'المعيار', h: s => esc(tr(s.std === 'w' ? 'أسبوعي' : 'يومي')) },
      { t: 'الساعات المطلوبة', h: s => s.req_min ? hm(s.req_min) : '—' }, { t: 'الساعات الأساسية', h: s => s.core_start ? `<span class="num">${s.core_start.slice(0, 5)}–${s.core_end.slice(0, 5)}</span>` : '—' }], shifts, { onRow: true, empty: 'لا توجد ورديات' })}</div>
    <div class="card"><h2>${esc(tr('ساعات الأسبوع'))}</h2><form id="fwf" class="row" style="gap:6px"><input type="date" name="w" value="${esc(wk)}" aria-label="${esc(tr('بداية الأسبوع'))}"><button class="btn">${esc(tr('عرض'))}</button></form>
      ${tbl([{ t: 'الموظف', h: r => pxEmp(r) }, { t: 'الوردية', h: r => esc(uN(r.shift)) }, { t: 'أيام الحضور', r: 1, h: r => `<span class="num">${r.days}</span>` }, { t: 'المطلوب', r: 1, h: r => hm(r.required) },
        { t: 'الفعلي', r: 1, h: r => hm(r.worked) }, { t: 'الفرق', r: 1, h: r => { const d = n0(r.worked) - n0(r.required); return `<span class="${d < 0 ? 'bad' : 'ok'}">${d < 0 ? '−' : '+'}${hm(Math.abs(d))}</span>`; } }],
        rep, { empty: 'لا يوجد موظفون على ورديات مرنة أو أسبوعية' })}</div>`;
  $('#fwf', page).onsubmit = ev => { ev.preventDefault(); location.hash = '#/flexshifts?w=' + weekSunday(formData(ev.target).w); };
  bindRows(page, shifts, s => modal(tr('الدوام المرن') + ': ' + uN(s.name), `<div class="fg">${field('النوع', `<select name="flex">${opt('0', tr('ثابتة'), s.flex ? '1' : '0')}${opt('1', tr('مرنة'), s.flex ? '1' : '0')}</select>`)}
      ${field('معيار ساعات العمل', `<select name="std">${opt('d', tr('يومي (8 ساعات)'), s.std)}${opt('w', tr('أسبوعي (48 ساعة)'), s.std)}</select>`)}
      ${field('ساعات العمل المطلوبة في اليوم', inp('req', s.req_min ? r2(s.req_min / 60) : 8, 'type="number" step="0.25" min="1" max="12"'))}
      ${field('بداية الساعات الأساسية', `<input type="time" name="cs" value="${s.core_start ? s.core_start.slice(0, 5) : ''}">`)}${field('نهاية الساعات الأساسية', `<input type="time" name="ce" value="${s.core_end ? s.core_end.slice(0, 5) : ''}">`)}</div>
      <p class="muted small">${esc(tr('نافذة الدوام = وقت بداية الوردية ونهايتها. الراحة لا تُحسب من ساعات العمل (م101).'))}</p>`,
    { onOk: async f => { await db.rpc('shift_flex_set', { p_shift: s.id, p_flex: f.flex === '1', p_req_min: f.flex === '1' ? Math.round(+f.req * 60) : null, p_core_start: blank(f.cs), p_core_end: blank(f.ce), p_std: f.std }); route(); } }));
};

/* ---------- fingerprint devices that push their punches ---------- */
// the bridge for ZKTeco devices («ADMS» / cloud server): a small Python 3 program (standard library only) on a computer in the office
// network; the device sends to it, it forwards to Waad. Nothing else is installed; the token stays on that computer.
const pxBridge = (devs, port) => `#!/usr/bin/env python3
# Waad fingerprint bridge (ZKTeco ADMS / iclock protocol). Python 3 standard library only.
# Device: Menu > Comm. > Cloud Server Setting: server address = this computer's IP, port = ${port}, HTTPS off.
# Run: python3 waad_bridge.py   (keep it running; failed sends are kept in waad_queue.json and retried)
import json, os, socket, time, threading, urllib.request, urllib.parse, urllib.error
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
URL = ${JSON.stringify(CFG.url.replace(/\/$/, '') + '/rest/v1/rpc/att_device_push')}
KEY = ${JSON.stringify(CFG.key)}
DEVICES = ${JSON.stringify(devs)}   # serial number -> token (keep this file private)
PORT = ${port}
Q = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'waad_queue.json')
lock = threading.Lock()
def load():
    try:
        with open(Q, encoding='utf-8') as f: return json.load(f)
    except Exception: return []
def save(q):
    with open(Q, 'w', encoding='utf-8') as f: json.dump(q, f)
def send(sn, rows):
    body = json.dumps({'p_serial': sn, 'p_token': DEVICES[sn], 'p_rows': rows}).encode()
    req = urllib.request.Request(URL, data=body, headers={'apikey': KEY, 'Content-Type': 'application/json'})
    with urllib.request.urlopen(req, timeout=30) as r: return json.loads(r.read() or b'null')
def too_slow(e):
    # the server gave up on the time it took (57014, a gateway time-out), not a refusal and not a lost connection
    if isinstance(e, urllib.error.HTTPError):
        try: return e.code in (408, 413, 502, 503, 504) or '57014' in e.read().decode('utf-8', 'replace')
        except Exception: return e.code >= 500
    return isinstance(e, (TimeoutError, socket.timeout)) or isinstance(getattr(e, 'reason', None), (TimeoutError, socket.timeout))
def push(sn, rows):
    # returns what is still to be sent: a batch that takes too long is cut in two, down to 25 punches; then it waits for the next round
    try: print('sent', send(sn, rows)); return []
    except Exception as e:
        if not too_slow(e) or len(rows) <= 25: print('waiting:', e); return [rows]
    h = len(rows) // 2; print('too slow, cut to', h); a = push(sn, rows[:h])
    return a + ([rows[h:]] if a else push(sn, rows[h:]))
def flush():
    with lock:
        todo, keep = load(), []
        while todo:
            item = todo.pop(0)
            keep += [{'sn': item['sn'], 'rows': r} for r in push(item['sn'], item['rows'])]
            save(keep + todo)   # what went is off the list at once; what waits is tried again in a minute, in its smaller parts
def queue(sn, rows):
    with lock:
        q = load(); q.append({'sn': sn, 'rows': rows}); save(q)
    flush()
class WaadBridgeHandler(BaseHTTPRequestHandler):
    def reply(self, text):
        b = text.encode(); self.send_response(200); self.send_header('Content-Type', 'text/plain'); self.send_header('Content-Length', str(len(b))); self.end_headers(); self.wfile.write(b)
    def do_GET(self):
        p = urllib.parse.urlparse(self.path); qs = urllib.parse.parse_qs(p.query); sn = (qs.get('SN') or [''])[0]
        if p.path.endswith('/cdata') and sn in DEVICES:
            return self.reply('GET OPTION FROM: %s\\nATTLOGStamp=None\\nOPERLOGStamp=9999\\nATTPHOTOStamp=None\\nErrorDelay=30\\nDelay=10\\nTransTimes=00:00;14:05\\nTransInterval=1\\nTransFlag=TransData AttLog\\nRealtime=1\\nEncrypt=None\\n' % sn)
        self.reply('OK')
    def do_POST(self):
        p = urllib.parse.urlparse(self.path); qs = urllib.parse.parse_qs(p.query); sn = (qs.get('SN') or [''])[0]
        data = self.rfile.read(int(self.headers.get('Content-Length') or 0)).decode('utf-8', 'replace')
        if p.path.endswith('/cdata') and (qs.get('table') or [''])[0] == 'ATTLOG' and sn in DEVICES:
            rows = []
            for line in data.splitlines():
                f = line.split('\\t')
                if len(f) >= 2 and f[0].strip() and len(f[1].strip()) >= 19: rows.append({'pin': f[0].strip(), 'at': f[1].strip()[:19]})
            for i in range(0, len(rows), 2000): queue(sn, rows[i:i + 2000])
            return self.reply('OK: %d' % len(rows))
        self.reply('OK')
    def log_message(self, *a): pass
def retry():
    while True: time.sleep(60); flush()
threading.Thread(target=retry, daemon=True).start()
print('Waad bridge listening on port', PORT); ThreadingHTTPServer(('0.0.0.0', PORT), WaadBridgeHandler).serve_forever()
`;
VIEWS['#/attdevices'] = async page => {
  if (!isHR()) return pxNo(page);
  const [devs, brs, pun] = await Promise.all([db.get('att_devices', { company_id: 'eq.' + S.cid, select: 'id,branch_id,name,serial,active,last_seen,last_count,total_count', order: 'name' }),
    db.get('branches', { company_id: 'eq.' + S.cid, order: 'name' }).catch(() => []), db.get('att_device_punches', { company_id: 'eq.' + S.cid, order: 'received_at.desc', limit: 30 }).catch(() => [])]);
  const em = await employeesMap(), brn = id => (brs.find(b => b.id === id) || {}).name || '—';
  page.innerHTML = pxHead('ربط أجهزة البصمة مباشرة', 'يرسل الجهاز الحركات تلقائيا بدل رفع الملف يدويا. لكل جهاز رقمه التسلسلي ورمز سري. أجهزة زد كي تيكو (خاصية الخادم السحابي) ترسل إلى برنامج ربط صغير على جهاز كمبيوتر في شبكة المنشأة يمرّرها إلى وعد. أول بصمة في اليوم حضور وآخرها انصراف، والرقم في الجهاز هو الرقم الوظيفي.',
      pxBtn('adn', 'إضافة جهاز', 'pri')) +
    `<div class="card">${tbl([{ t: 'الجهاز', h: d => esc(uN(d.name)) + ` <span class="muted small num">${esc(d.serial)}</span>` }, { t: 'الفرع', h: d => esc(brn(d.branch_id)) },
      { t: 'آخر اتصال', h: d => d.last_seen ? `<span class="num">${esc(saT(d.last_seen))}</span>` : `<span class="muted">${esc(tr('لم يتصل بعد'))}</span>` },
      { t: 'الحركات', r: 1, h: d => `<span class="num">${d.total_count}</span>` }, { t: 'الحالة', h: d => d.active ? `<span class="badge ok">${esc(tr('مفعّل'))}</span>` : `<span class="badge">${esc(tr('موقوف'))}</span>` }], devs, { onRow: true, empty: 'لا توجد أجهزة مربوطة' })}</div>
    <div class="card"><h2>${esc(tr('آخر الحركات المستلمة'))}</h2>${tbl([{ t: 'الموظف', h: p => pxEmp(em[p.employee_id]) }, { t: 'الوقت', h: p => `<span class="num">${esc(new Date(p.at).toLocaleString('en-GB', { timeZone: 'Asia/Riyadh' }))}</span>` },
      { t: 'الجهاز', h: p => esc(uN((devs.find(d => d.id === p.device_id) || {}).name) || '') }], pun, { empty: 'لا توجد حركات بعد' })}</div>
    <div class="card small"><b>${esc(tr('خطوات الربط'))}</b><ol style="padding-inline-start:18px">
      <li>${esc(tr('أضف الجهاز برقمه التسلسلي (من قائمة معلومات الجهاز) واحفظ الرمز السري الذي يظهر مرة واحدة.'))}</li>
      <li>${esc(tr('نزّل برنامج الربط وشغّله على كمبيوتر يبقى يعمل في شبكة المنشأة (يحتاج بايثون 3 فقط).'))}</li>
      <li>${esc(tr('في الجهاز: الاتصال ثم إعداد الخادم السحابي: عنوان الخادم = عنوان الكمبيوتر في الشبكة، والمنفذ نفسه في البرنامج.'))}</li>
      <li>${esc(tr('الأنظمة الأخرى (أجهزة أو برامج حضور ترسل بيانات) ترسل إلى نقطة الاستقبال نفسها برقم الجهاز والرمز.'))}</li></ol>
      <p class="muted">${esc(tr('الأيام ضمن مسير معتمد لا تتغير، وتصحيح الموارد البشرية أو طلب نسيان البصمة المعتمد يبقى كما هو.'))}</p></div>`;
  const save = (d0) => modal(d0 ? uN(d0.name) : tr('إضافة جهاز'), `<div class="fg">${field('اسم الجهاز', inp('n', d0 ? d0.name : '', 'required maxlength="80"'))}${field('الرقم التسلسلي', inp('sn', d0 ? d0.serial : '', 'required maxlength="40" dir="ltr"'))}
      ${field('الفرع', `<select name="b"><option value="">—</option>${brs.map(b => opt(b.id, uN(b.name), d0 && d0.branch_id)).join('')}</select>`)}${d0 ? field('الحالة', `<select name="a">${opt('1', tr('مفعّل'), d0.active ? '1' : '0')}${opt('0', tr('موقوف'), d0.active ? '1' : '0')}</select>`) : ''}
      ${d0 ? `<label class="row small" style="gap:6px"><input type="checkbox" name="nt"> ${esc(tr('إصدار رمز سري جديد (يتوقف الرمز القديم)'))}</label>` : ''}</div>${d0 ? pxBtn('add', 'حذف الجهاز', 'sm') : ''}`, {
    onOk: async f => { const x = await db.rpc('att_device_save', { p_company: S.cid, p_id: d0 ? d0.id : null, p_name: f.n, p_serial: f.sn, p_branch: blank(f.b), p_active: d0 ? f.a === '1' : true, p_new_token: !!f.nt });
      if (x.token) setTimeout(() => { const port = 8081, dv = {}; dv[f.sn] = x.token;
        const m = modal(tr('الرمز السري للجهاز'), `<p class="small">${esc(tr('احفظه الآن، لا يظهر مرة أخرى.'))}</p><input readonly dir="ltr" value="${esc(x.token)}" style="width:100%">
          <div class="row" style="margin-top:8px"><a class="btn pri" id="adl" download="waad_bridge.py">${esc(tr('تنزيل برنامج الربط'))}</a></div>
          <p class="muted small">${esc(tr('البرنامج يحمل رمز هذا الجهاز؛ لأكثر من جهاز أضف رقمه ورمزه في سطر الأجهزة داخل البرنامج.'))}</p>`);
        $('#adl', m).href = URL.createObjectURL(new Blob([pxBridge(dv, port)], { type: 'text/x-python' })); }, 50);
      route(); } });
  $('#adn', page).onclick = () => save(null);
  bindRows(page, devs, d0 => { const d = save(d0);
    if ($('#add', d)) $('#add', d).onclick = async () => { if (!await confirmBox(tr('حذف الجهاز'), tr('تُحذف الحركات المستلمة منه، ويبقى سجل الحضور.'), tr('حذف'))) return; try { await db.rpc('att_device_delete', { p_id: d0.id }); route(); } catch (e) { toast(e.message); } }; });
};

/* ---------- leave policies above the law (Art. 109: «لا تقل مدتها عن») and the company's own leave types ---------- */
const LV_ABS = { ok: ['سليم', 'ok'], watch: ['متابعة', 'info'], warn_due: ['يستحق الإنذار', 'wait'], warned: ['أُنذر', 'wait'], art80: ['تجاوز حد م80 بعد الإنذار', 'bad'], art80_no_warning: ['تجاوز الحد دون إنذار سابق', 'bad'] };
const lvBadge = (m, k) => { const [t, c] = m[k] || [k, '']; return `<span class="badge ${c}">${esc(tr(t))}</span>`; };
VIEWS['#/leavepol'] = async page => {
  if (!isHR()) return pxNo(page);
  const [pols, types, grades, em] = await Promise.all([db.get('leave_policies', { company_id: 'eq.' + S.cid, order: 'name' }),
    db.get('leave_types', { company_id: 'eq.' + S.cid, order: 'name_ar' }), db.get('job_grades', { company_id: 'eq.' + S.cid, order: 'name', select: 'id,name' }).catch(() => []), employeesMap()]);
  const gm = Object.fromEntries(grades.map(g => [g.id, g.name])), cnt = id => Object.values(em).filter(e => atWork(e) && e.leave_policy_id === id).length;
  page.innerHTML = pxHead('سياسات الإجازات', 'النظام حد أدنى: 21 يوما في السنة، و30 يوما بعد خمس سنوات متصلة (م109). تستطيع المنشأة منح أكثر حسب الدرجة أو لموظفين محددين، وإضافة أنواع إجازات خاصة بها. يدخل الرصيد الإضافي في الطلب والرصيد والمخصص والمخالصة.',
      pxBtn('lpn', 'سياسة جديدة', 'pri') + pxBtn('ltn', 'نوع إجازة خاص بالمنشأة') + pxBtn('lpa', 'ربط موظفين بسياسة')) +
    `<div class="card"><h2>${esc(tr('احتساب أيام الإجازة السنوية'))}</h2><div class="row" style="gap:16px;flex-wrap:wrap">${[[false, 'بأيام التقويم (تُحسب أيام الراحة الأسبوعية)'], [true, 'بأيام العمل فقط (لا تُحسب أيام الراحة)']].map(([v, t]) => `<label class="row small" style="gap:6px"><input type="radio" name="awd" value="${v}" style="width:auto"${!!(S.company || {}).annual_workdays === v ? ' checked' : ''}> ${esc(tr(t))}</label>`).join('')}</div>
      <p class="muted small">${esc(tr('العطل الرسمية لا تُحسب في الحالتين. أيام العمل أسخى للموظف، فتبقى 21 أو 30 يوما فوق حد النظام. يسري على الطلبات الجديدة، والطلبات السابقة تبقى كما احتُسبت.'))}</p></div>
    <div class="card"><h2>${esc(tr('السياسات'))}</h2>${tbl([{ t: 'السياسة', h: p => esc(uN(p.name)) + (p.is_default ? ` <span class="badge ok">${esc(tr('الافتراضية'))}</span>` : '') },
      { t: 'قبل خمس سنوات', r: 1, h: p => `<span class="num">${p.annual_days}</span>` }, { t: 'بعد خمس سنوات', r: 1, h: p => `<span class="num">${p.annual_days_5y}</span>` },
      { t: 'الدرجات', h: p => esc((p.grade_ids || []).map(g => gm[g] || '').join('، ') || '—') }, { t: 'موظفون مربوطون', r: 1, h: p => `<span class="num">${cnt(p.id)}</span>` },
      { t: 'من تاريخ', h: p => fdate(p.effective_from) }], pols, { onRow: true, empty: 'لا توجد سياسات: الجميع على حد النظام' })}</div>
    <div class="card" id="ltt"><h2>${esc(tr('أنواع إجازات المنشأة'))}</h2>${tbl([{ t: 'النوع', h: t => esc(t.name_ar) + (t.active === false ? ` <span class="badge">${esc(tr('موقوف'))}</span>` : '') },
      { t: 'بأجر', h: t => esc(tr(t.paid === false ? 'بدون أجر' : 'بأجر')) }, { t: 'أقصى مدة', r: 1, h: t => t.max_days ? `<span class="num">${t.max_days}</span>` : '—' },
      { t: 'رصيد سنوي', r: 1, h: t => t.yearly_days ? `<span class="num">${t.yearly_days}</span>` : '—' }, { t: 'إشعار مسبق', r: 1, h: t => t.notice_days ? `<span class="num">${t.notice_days}</span>` : '—' }], types, { onRow: true, empty: 'لا توجد أنواع خاصة' })}</div>`;
  const polBox = p => modal(p ? uN(p.name) : tr('سياسة جديدة'), `<div class="fg">${field('اسم السياسة', inp('name', p ? p.name : '', 'required maxlength="80"'))}
      ${field('أيام السنة قبل خمس سنوات (21 فأكثر)', inp('a', p ? p.annual_days : 21, 'type="number" min="21" max="60" required'))}${field('أيام السنة بعد خمس سنوات (30 فأكثر)', inp('a5', p ? p.annual_days_5y : 30, 'type="number" min="30" max="60" required'))}
      ${field('من تاريخ', `<input type="date" name="from" value="${esc(p ? p.effective_from : today())}">`)}
      <div class="wide"><div class="small muted">${esc(tr('الدرجات (تطبق تلقائيا على موظفيها)'))}</div>${grades.map(g => `<label class="row small" style="gap:6px"><input type="checkbox" name="g_${esc(g.id)}"${p && (p.grade_ids || []).includes(g.id) ? ' checked' : ''}> ${esc(uN(g.name))}</label>`).join('') || `<span class="muted small">${esc(tr('لا توجد درجات وظيفية'))}</span>`}</div>
      <label class="row small wide" style="gap:6px"><input type="checkbox" name="def"${p && p.is_default ? ' checked' : ''}> ${esc(tr('السياسة الافتراضية لمن لا درجة له ولا سياسة'))}</label>
      ${field('ملاحظة', inp('note', p ? p.note || '' : '', 'maxlength="300"'), 'wide')}</div>${p ? `<button type="button" class="btn sm" id="lpd">${esc(tr('حذف السياسة'))}</button>` : ''}`, {
    onOk: async f => { await db.rpc('leave_policy_save', { p_company: S.cid, p_id: p ? p.id : null, p_row: { name: f.name, annual_days: +f.a, annual_days_5y: +f.a5, effective_from: f.from || null,
      is_default: !!f.def, note: f.note || null, grades: grades.filter(g => f['g_' + g.id]).map(g => g.id) } }); route(); } });
  $('#lpn', page).onclick = () => polBox(null);
  bindRows(page.querySelector('.card'), pols, p => { const d = polBox(p); $('#lpd', d).onclick = async () => { if (!await confirmBox(tr('حذف السياسة'), tr('يعود موظفوها إلى حد النظام أو السياسة الافتراضية.'), tr('حذف'))) return;
    try { await db.rpc('leave_policy_delete', { p_id: p.id }); route(); } catch (e) { toast(e.message); } }; });
  const typeBox = t => modal(t ? t.name_ar : tr('نوع إجازة جديد'), `<div class="fg">${field('الاسم بالعربية', inp('ar', t ? t.name_ar : '', 'required maxlength="80"'))}${field('الاسم بالإنجليزية', inp('en', t ? t.name_en : '', 'maxlength="80" dir="ltr"'))}
      ${field('الأجر', `<select name="paid">${opt('1', tr('بأجر'), t && t.paid === false ? '0' : '1')}${opt('0', tr('بدون أجر'), t && t.paid === false ? '0' : '1')}</select>`)}
      ${field('رصيد سنوي (أيام)', inp('yd', t ? t.yearly_days || '' : '', 'type="number" min="1" max="365"'))}${field('أقصى مدة للطلب', inp('mx', t ? t.max_days || '' : '', 'type="number" min="1" max="365"'))}
      ${field('أقل مدة للطلب', inp('mn', t ? t.min_days || '' : '', 'type="number" min="1" max="365"'))}${field('إشعار مسبق (أيام)', inp('nd', t ? t.notice_days || '' : '', 'type="number" min="0" max="365"'))}
      ${field('الجنس', `<select name="g">${opt('', tr('الجميع'), t && t.gender)}${opt('m', tr('ذكر'), t && t.gender)}${opt('f', tr('أنثى'), t && t.gender)}</select>`)}
      ${field('مستند مطلوب', inp('doc', t ? t.doc_label || '' : '', 'maxlength="80"'))}${t ? field('الحالة', `<select name="act">${opt('1', tr('فعّال'), t.active === false ? '0' : '1')}${opt('0', tr('موقوف'), t.active === false ? '0' : '1')}</select>`) : ''}</div>`, {
    onOk: async f => { await db.rpc('leave_type_save', { p_company: S.cid, p_code: t ? t.code : null, p_row: { name_ar: f.ar, name_en: f.en || null, paid: f.paid === '1', yearly_days: blank(f.yd), max_days: blank(f.mx),
      min_days: blank(f.mn), notice_days: blank(f.nd), gender: f.g || null, doc_label: f.doc || null, active: t ? f.act === '1' : true } }); route(); } });
  $('#ltn', page).onclick = () => typeBox(null);
  bindRows($('#ltt', page), types, typeBox);
  $('#lpa', page).onclick = () => modal(tr('ربط موظفين بسياسة'), `<div class="fg">${field('السياسة', `<select name="p"><option value="">${esc(tr('بدون سياسة (حسب الدرجة أو الافتراضية)'))}</option>${pols.map(p => opt(p.id, uN(p.name))).join('')}</select>`, 'wide')}
      <div class="wide" style="max-height:300px;overflow:auto">${Object.values(em).filter(e => onJob(e)).map(e => `<label class="row small" style="gap:6px"><input type="checkbox" name="e_${esc(e.id)}"> ${esc(e.emp_no + ' · ' + uT(e.full_name))}</label>`).join('')}</div></div>`,
    { ok: 'ربط', onOk: async f => { const ids = Object.values(em).filter(e => f['e_' + e.id]).map(e => e.id); if (!ids.length) throw new Error(tr('اختر موظفا واحدا على الأقل'));
      const n = await db.rpc('leave_policy_assign', { p_company: S.cid, p_emps: ids, p_policy: blank(f.p) }); toast(tr('رُبط') + ' ' + n); cache.emps = null; route(); } });
  $$('[name=awd]', page).forEach(r => r.onchange = async () => { const on = r.value === 'true'; try { await db.rpc('annual_workdays_set', { p_company: S.cid, p_on: on }); S.company.annual_workdays = on; toast(tr('تم الحفظ')); } catch (e) { toast(e.message); } });
};

/* ---------- the annual leave plan (Art. 109/2), carry-over by leave year (Art. 110), blackout periods and the absent limit ---------- */
const LV_CARRY = { grace: ['ضمن مهلة الـ90 يوما', 'info'], needs_action: ['يحتاج جدولة أو تأجيلا', 'wait'], deferred: ['مؤجل', 'ok'], needs_consent: ['بانتظار موافقة العامل الكتابية', 'wait'], expired: ['انتهى التأجيل', 'bad'], beyond: ['تجاوز نهاية السنة التالية', 'bad'] };
VIEWS['#/leaveplan'] = async (page, arg, q) => {
  if (!(isHR() || hrCan('hr_att'))) return pxNo(page);
  const y = +((q && q.get('y')) || new Date().getFullYear()), tab = (q && q.get('t')) || 'plan';
  const tabs = `<div class="tabs">${[['plan', 'خطة الإجازات'], ...(isHR() || hrCan('hr_emp') ? [['carry', 'الترحيل والتأجيل (م110)']] : []), ['block', 'فترات المنع وحد الغياب']].map(([k, t]) => `<a class="tab${tab === k ? ' on' : ''}" href="#/leaveplan?t=${k}&y=${y}">${esc(tr(t))}</a>`).join('')}</div>`;
  const head = pxHead('خطة الإجازات والترحيل', 'تحدد المنشأة مواعيد الإجازة السنوية وتشعر العامل قبل 30 يوما على الأقل (م109)، ويُتابَع رصيد كل سنة استحقاق: تأجيل صاحب العمل حتى 90 يوما ثم بموافقة العامل كتابة وبحد نهاية السنة التالية (م110). الرصيد لا يسقط ويُصرف أجره عند ترك العمل (م111).');
  if (tab === 'carry') {
    const rows = await db.rpc('leave_carry_report', { p_company: S.cid, p_as_of: null });
    const flat = []; rows.forEach(r => r.years.forEach(x => flat.push(Object.assign({ r }, x))));
    page.innerHTML = head + tabs + `<div class="card" id="lct">${tbl([{ t: 'الموظف', h: x => pxEmp(x.r) }, { t: 'سنة الاستحقاق', h: x => `<span class="num">${fdate(x.from)} – ${fdate(x.to)}</span>` },
      { t: 'المتبقي منها', r: 1, h: x => `<span class="num">${x.left}</span>` }, { t: 'الحالة', h: x => lvBadge(LV_CARRY, x.status) + (x.deferral ? `<div class="muted small">${esc(tr('حتى'))} <span class="num">${fdate(x.deferral.until)}</span></div>` : '') },
      { t: 'نهاية المهلة', h: x => `<span class="num">${fdate(x.grace_to)}</span>` }, { t: 'الحد الأقصى للتأجيل', h: x => `<span class="num">${fdate(x.limit)}</span>` }], flat,
      { onRow: true, empty: 'لا توجد أرصدة سنوات سابقة غير مستخدمة' })}</div>`;
    bindRows($('#lct', page), flat, x => modal(tr('تأجيل الإجازة') + ': ' + uN(x.r.name), `<div class="fg">${field('نوع التأجيل', `<select name="k">${opt('employer', tr('تأجيل صاحب العمل (م110/2)'))}${opt('worker', tr('بطلب العامل وموافقة صاحب العمل (م110/1)'))}</select>`, 'wide')}
        ${field('عدد الأيام', inp('d', x.left, 'type="number" step="0.5" min="0.5" required'))}${field('حتى تاريخ', `<input type="date" name="u" value="${esc(x.grace_to)}" max="${esc(x.limit)}" required>`)}
        <label class="row small wide" style="gap:6px"><input type="checkbox" name="pp"> ${esc(tr('لدينا موافقة العامل الكتابية على الورق'))}</label>${field('ملاحظة', inp('n', '', 'maxlength="300"'), 'wide')}
        <p class="muted small wide">${esc(tr('أكثر من 90 يوما بعد نهاية سنة الاستحقاق يحتاج موافقة العامل كتابة، ويوافق العامل من «خطة إجازاتي» أو تُسجَّل موافقته الورقية.'))}</p></div>`,
      { onOk: async f => { await db.rpc('leave_defer_set', { p_emp: x.r.emp, p_year_from: x.from, p_kind: f.k, p_days: +f.d, p_until: f.u, p_paper: !!f.pp, p_note: f.n || null }); route(); } }));
    return;
  }
  if (tab === 'block') {
    const [bl, ds, brs] = await Promise.all([db.get('leave_blackouts', { company_id: 'eq.' + S.cid, order: 'from_date.desc', limit: 200 }), pxDepts(), db.get('branches', { company_id: 'eq.' + S.cid, select: 'id,name' }).catch(() => [])]);
    const dm = Object.fromEntries(ds.map(d => [d.id, d.name])), bm = Object.fromEntries(brs.map(b => [b.id, b.name])), co = S.company || {};
    page.innerHTML = head + tabs + `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('فترات منع الإجازات'))}</h2>${isHR() ? pxBtn('lbn', 'فترة جديدة', 'pri') : ''}</div>
      <div id="lbt">${tbl([{ t: 'من', h: b => fdate(b.from_date) }, { t: 'إلى', h: b => fdate(b.to_date) }, { t: 'النطاق', h: b => esc([dm[b.department_id], bm[b.branch_id]].filter(Boolean).join(' · ') || tr('كل المنشأة')) },
        { t: 'الإجراء', h: b => esc(tr(b.mode === 'warn' ? 'تحذير فقط' : 'منع الطلب')) }, { t: 'السبب', h: b => esc(uN(b.reason) || '') }], bl, { onRow: isHR(), empty: 'لا توجد فترات منع' })}</div></div>
      <div class="card"><h2>${esc(tr('حد الغائبين معا في القسم'))}</h2><form id="lmf" class="row" style="gap:8px;align-items:end">${field('أقصى نسبة غائبين في اليوم %', inp('p', co.leave_max_absent_pct || '', 'type="number" min="1" max="100"'))}
        <label class="row small" style="gap:6px"><input type="checkbox" name="b"${co.leave_absent_block ? ' checked' : ''}> ${esc(tr('منع الطلب عند التجاوز (وإلا تحذير للمعتمد)'))}</label>${isHR() ? `<button class="btn">${esc(tr('حفظ'))}</button>` : ''}</form>
        <p class="muted small">${esc(tr('اتركها فارغة لإلغاء الحد. تُحسب الإجازات المعتمدة والمعلقة في القسم نفسه.'))}</p></div>`;
    const bBox = b => modal(b ? tr('فترة منع') : tr('فترة جديدة'), `<div class="fg">${field('من', `<input type="date" name="from" value="${esc(b ? b.from_date : today())}" required>`)}${field('إلى', `<input type="date" name="to" value="${esc(b ? b.to_date : today())}" required>`)}
        ${field('القسم', `<select name="dept"><option value="">${esc(tr('كل الأقسام'))}</option>${ds.map(d => opt(d.id, uN(d.name), b && b.department_id)).join('')}</select>`)}${field('الفرع', `<select name="branch"><option value="">${esc(tr('كل الفروع'))}</option>${brs.map(x => opt(x.id, uN(x.name), b && b.branch_id)).join('')}</select>`)}
        ${field('الإجراء', `<select name="mode">${opt('block', tr('منع الطلب'), b && b.mode)}${opt('warn', tr('تحذير فقط'), b && b.mode)}</select>`)}${field('السبب', inp('reason', b ? b.reason || '' : '', 'maxlength="200" required'), 'wide')}</div>
        ${b ? `<button type="button" class="btn sm" id="lbd">${esc(tr('حذف الفترة'))}</button>` : ''}`, { onOk: async f => { await db.rpc('leave_blackout_save', { p_company: S.cid, p_id: b ? b.id : null, p_row: f }); route(); } });
    if ($('#lbn', page)) $('#lbn', page).onclick = () => bBox(null);
    if (isHR()) bindRows($('#lbt', page), bl, b => { const d = bBox(b); $('#lbd', d).onclick = async () => { try { await db.rpc('leave_blackout_delete', { p_id: b.id }); d.close(); route(); } catch (e) { toast(e.message); } }; });
    $('#lmf', page).onsubmit = async ev => { ev.preventDefault(); const f = formData(ev.target); try { await db.rpc('leave_absent_limit_set', { p_company: S.cid, p_pct: blank(f.p) == null ? null : +f.p, p_block: !!f.b });
      Object.assign(S.company, { leave_max_absent_pct: blank(f.p) == null ? null : +f.p, leave_absent_block: !!f.b }); toast(tr('حُفظ')); } catch (e) { toast(e.message); } };
    return;
  }
  const [rows, em] = await Promise.all([db.rpc('leave_plan_list', { p_company: S.cid, p_year: y }), employeesMap()]);
  const PL = { planned: ['مخطط', 'info'], requested: ['قُدّم الطلب', 'ok'], cancelled: ['ملغى', ''] };
  page.innerHTML = head + tabs + `<div class="row" style="gap:8px;margin:8px 0"><form id="lyf" class="row" style="gap:6px"><input type="number" name="y" value="${y}" min="2020" max="2100" style="width:90px" aria-label="${esc(tr('السنة'))}"><button class="btn">${esc(tr('عرض'))}</button></form>${isHR() ? pxBtn('lpn', 'إضافة إلى الخطة', 'pri') : ''}</div>
    <div class="card" id="lpt">${tbl([{ t: 'الموظف', h: p => pxEmp(p) + (p.dept ? `<div class="muted small">${esc(uN(p.dept))}</div>` : '') }, { t: 'من', h: p => fdate(p.from) }, { t: 'إلى', h: p => fdate(p.to) },
      { t: 'أُشعر في', h: p => fdate(p.notified) + (p.agreed ? ` <span class="badge">${esc(tr('بموافقة العامل'))}</span>` : '') }, { t: 'اطلاع العامل', h: p => p.ack ? '✓' : '—' },
      { t: 'الحالة', h: p => lvBadge(PL, p.status) + (p.req_status ? ' ' + badge(p.req_status) : '') }], rows, { onRow: isHR(), empty: 'لا توجد إجازات مخططة لهذه السنة' })}</div>`;
  $('#lyf', page).onsubmit = ev => { ev.preventDefault(); location.hash = '#/leaveplan?t=plan&y=' + formData(ev.target).y; };
  if ($('#lpn', page)) $('#lpn', page).onclick = () => modal(tr('إضافة إلى الخطة'), `<div class="fg">${field('الموظف', `<select name="e" required><option value="">—</option>${Object.values(em).filter(e => onJob(e)).map(e => opt(e.id, e.emp_no + ' · ' + uT(e.full_name))).join('')}</select>`, 'wide')}
      ${field('من', `<input type="date" name="from" required>`)}${field('إلى', `<input type="date" name="to" required>`)}
      <label class="row small wide" style="gap:6px"><input type="checkbox" name="ag"> ${esc(tr('وافق العامل على موعد أقرب من 30 يوما'))}</label>${field('ملاحظة', inp('n', '', 'maxlength="300"'), 'wide')}</div>`,
    { onOk: async f => { await db.rpc('leave_plan_set', { p_emp: f.e, p_from: f.from, p_to: f.to, p_agreed: !!f.ag, p_note: f.n || null }); route(); } });
  if (isHR()) bindRows($('#lpt', page), rows, async p => { if (p.status !== 'planned') return; if (!await confirmBox(tr('إلغاء من الخطة'), uN(p.name) + ' · ' + p.from + ' – ' + p.to, tr('إلغاء'))) return;
    try { await db.rpc('leave_plan_cancel', { p_id: p.id }); route(); } catch (e) { toast(e.message); } });
};

/* ---------- the employee's own leave plan, deferral consents and leave years ---------- */
VIEWS['#/myleave'] = async page => {
  if (!S.emp) { page.innerHTML = noEmpNote(); return; }
  const o = await db.rpc('my_leave_overview', { p_company: S.cid }), en = o.entitlement || {};
  page.innerHTML = pxHead('خطة إجازاتي', 'مواعيد إجازتك السنوية التي حددتها المنشأة، وطلبات التأجيل التي تحتاج موافقتك، ورصيد كل سنة استحقاق.') +
    pxKpi([['أيام الإجازة السنوية لك', en.days || '—'], ['حد النظام', en.law || '—']]) + (en.policy ? `<p class="muted small">${esc(tr('سياسة المنشأة'))}: ${esc(en.policy)}</p>` : '') +
    `<div class="card"><h2>${esc(tr('إجازاتي المخططة'))}</h2>${tbl([{ t: 'من', h: p => fdate(p.from) }, { t: 'إلى', h: p => fdate(p.to) }, { t: 'أُشعرت في', h: p => fdate(p.notified) },
      { t: '', h: p => p.status === 'planned' ? `<button class="btn sm" data-ack="${esc(p.id)}"${p.ack ? ' disabled' : ''}>${esc(tr(p.ack ? 'اطّلعت' : 'تأكيد الاطلاع'))}</button> <button class="btn sm pri" data-req="${esc(p.id)}">${esc(tr('تقديم طلب الإجازة'))}</button>` : badge(p.status === 'requested' ? 'pending' : p.status) }],
      o.plans, { empty: 'لا توجد إجازات مخططة' })}</div>
    <div class="card"><h2>${esc(tr('التأجيل'))}</h2>${tbl([{ t: 'سنة الاستحقاق من', h: d => fdate(d.year_from) }, { t: 'الأيام', r: 1, h: d => `<span class="num">${d.days}</span>` }, { t: 'حتى', h: d => fdate(d.until) },
      { t: '', h: d => d.consent ? `<span class="badge ok">${esc(tr('موافق'))}</span>` : d.needs ? `<button class="btn sm pri" data-con="${esc(d.id)}">${esc(tr('أوافق على التأجيل'))}</button>` : '—' }], o.deferrals, { empty: 'لا يوجد تأجيل' })}</div>
    <div class="card"><h2>${esc(tr('أرصدة السنوات السابقة'))}</h2>${tbl([{ t: 'سنة الاستحقاق', h: x => `<span class="num">${fdate(x.from)} – ${fdate(x.to)}</span>` }, { t: 'المتبقي', r: 1, h: x => `<span class="num">${x.left}</span>` },
      { t: 'الحالة', h: x => lvBadge(LV_CARRY, x.status) }], o.years || [], { empty: 'لا توجد أيام متبقية من سنوات سابقة' })}</div>`;
  const run = (sel, fn) => $$(sel, page).forEach(b => b.onclick = () => busy(b, async () => { try { await fn(b); route(); } catch (e) { toast(e.message); } }));
  run('[data-ack]', b => db.rpc('leave_plan_ack', { p_id: b.dataset.ack }));
  run('[data-req]', b => db.rpc('leave_plan_request', { p_id: b.dataset.req }).then(() => toast(tr('قُدّم طلب الإجازة'))));
  run('[data-con]', b => db.rpc('leave_defer_consent', { p_id: b.dataset.con }));
};

/* ---------- the absence counter of Art. 80/7 and its warning letter (Waad warns, it never dismisses) ---------- */
VIEWS['#/absence'] = async (page, arg) => {
  if (!(isHR() || hrCan('hr_att') || hrCan('hr_disc'))) return pxNo(page);
  if (arg) {
    const [s, em] = await Promise.all([db.rpc('absence_status', { p_emp: arg, p_as_of: null }), employeesMap()]), e = em[arg] || {};
    const canW = isHR() || hrCan('hr_disc'), canM = isHR() || hrCan('hr_att_edit');
    page.innerHTML = `<div class="head"><div><a href="#/absence" class="small back">${esc(tr('عداد الغياب (م80)'))}</a><h1>${esc(uT(e.full_name) || '')} ${lvBadge(LV_ABS, s.level)}</h1>
      <div class="muted">${esc(tr('السنة العقدية'))}: <span class="num">${fdate(s.from)} – ${fdate(s.to)}</span></div></div>
      <div class="row">${canW && s.total >= 20 && !s.warned_total ? pxBtn('awt', 'إنذار غياب 20 يوما', 'pri') : ''}${canW && s.streak_max >= 10 && !s.warned_streak ? pxBtn('aws', 'إنذار انقطاع 10 أيام', 'pri') : ''}${pxBtn('awp', 'طباعة خطاب الإنذار')}${canM ? pxBtn('amk', 'تصحيح يوم') : ''}</div></div>` +
      pxKpi([['أيام الغياب دون سبب في السنة العقدية', s.total], ['أطول انقطاع متتال', s.streak_max], ['الانقطاع الحالي', s.streak_now]]) +
      `<div class="card"><p class="small">${esc(tr('م80/7: يجوز الفصل دون مكافأة أو إشعار أو تعويض إذا تغيب العامل دون سبب مشروع أكثر من ثلاثين يوما خلال السنة العقدية أو أكثر من خمسة عشر يوما متتالية، على أن يسبق ذلك إنذار كتابي بعد عشرين يوما في الأولى وعشرة أيام في الثانية، مع إتاحة الفرصة للعامل لإبداء أسباب معارضته. وعد يعدّ وينبّه ويجهّز الخطاب، والقرار للمنشأة.'))}</p>
      ${s.warned_total ? `<div class="note small">${esc(tr('أُنذر عند'))} ${esc(arCount(s.warned_total, 'يوم'))}</div>` : ''}${s.warned_streak ? `<div class="note small">${esc(tr('أُنذر عند انقطاع'))} ${esc(arCount(s.warned_streak, 'يوم'))}</div>` : ''}
      <h2>${esc(tr('أيام الغياب'))}</h2><div class="row" style="gap:4px;flex-wrap:wrap">${(s.days || []).map(d => `<span class="badge num">${esc(d)}</span>`).join('') || `<span class="muted">${esc(tr('لا يوجد'))}</span>`}</div></div>`;
    const on = (id, fn) => { const b = $('#' + id, page); if (b) b.onclick = () => fn(b); };
    const warn = k => modal(tr('إصدار الإنذار'), field('ملاحظة', '<textarea name="n" rows="3" maxlength="500"></textarea>'), { ok: 'إصدار', onOk: async f => { await db.rpc('absence_warn_issue', { p_emp: arg, p_kind: k, p_note: f.n || null }); route(); } });
    on('awt', () => warn('total')); on('aws', () => warn('streak'));
    on('amk', () => modal(tr('تصحيح يوم'), `<div class="fg">${field('اليوم', `<input type="date" name="d" required>`)}${field('الحالة', `<select name="k">${opt('excused', tr('غياب بعذر مقبول (لا يدخل في عدّاد المادة 80، ويُحسم أجر اليوم)'))}${opt('absent', tr('غياب دون سبب'))}</select>`)}${field('ملاحظة', inp('n', '', 'maxlength="300"'), 'wide')}</div>`,
      { onOk: async f => { await db.rpc('absence_mark_set', { p_emp: arg, p_day: f.d, p_kind: f.k, p_note: f.n || null }); route(); } }));
    on('awp', () => { const co = S.company || {}, n = s.streak_max >= 10 && s.streak_max >= s.total / 2 ? 'streak' : 'total', w = document.createElement('div');
      w.innerHTML = `<p>${esc(uN(co.name) || '')}</p><p>${esc(tr('التاريخ'))}: <span class="num">${today()}</span></p><h3>${esc(tr('إنذار كتابي بسبب الغياب'))}</h3>
        <p>${esc(tr('السيد/ة'))} ${esc(uT(e.full_name) || '')} — ${esc(tr('الرقم الوظيفي'))} <span class="num">${esc(e.emp_no || '')}</span></p>
        <p>${esc(tr(n === 'streak' ? 'نحيطكم علما بأنكم انقطعتم عن العمل دون سبب مشروع مدة' : 'نحيطكم علما بأن مجموع غيابكم دون سبب مشروع خلال السنة العقدية الحالية بلغ'))} <b>${esc(arCount(n === 'streak' ? s.streak_max : s.total, 'يوم'))}</b>.
        ${esc(tr(n === 'streak' ? 'وعملا بالمادة الثمانين (الفقرة 7) من نظام العمل، يُعدّ هذا إنذارا كتابيا بأن استمرار الانقطاع أكثر من خمسة عشر يوما متتالية يجيز لصاحب العمل فسخ العقد دون مكافأة أو إشعار أو تعويض.' : 'وعملا بالمادة الثمانين (الفقرة 7) من نظام العمل، يُعدّ هذا إنذارا كتابيا بأن تجاوز الغياب ثلاثين يوما خلال السنة العقدية يجيز لصاحب العمل فسخ العقد دون مكافأة أو إشعار أو تعويض.'))}</p>
        <p>${esc(tr('ولكم الحق في إبداء أسبابكم أو اعتراضكم كتابة.'))}</p><p>${esc(tr('توقيع صاحب العمل'))}: ____________ &nbsp; ${esc(tr('توقيع العامل بالاستلام'))}: ____________</p>`;
      printBlock(w, tr('إنذار غياب')); });
    return;
  }
  const rows = await db.rpc('absence_report', { p_company: S.cid, p_as_of: null });
  rows.sort((a, b) => ['art80', 'art80_no_warning', 'warn_due', 'warned', 'watch', 'ok'].indexOf(a.level) - ['art80', 'art80_no_warning', 'warn_due', 'warned', 'watch', 'ok'].indexOf(b.level));
  page.innerHTML = pxHead('عداد الغياب (م80)', 'أيام الغياب دون سبب مشروع في السنة العقدية لكل موظف (من سجل الحضور وتصحيحات الموارد البشرية)، وأطول انقطاع متتال، وموعد الإنذار الكتابي: بعد 20 يوما في السنة أو 10 أيام متتالية (م80/7).') +
    pxKpi([['يستحقون الإنذار', rows.filter(r => r.level === 'warn_due').length, 0, rows.some(r => r.level === 'warn_due') ? 'bad' : ''], ['تجاوزوا الحد', rows.filter(r => /^art80/.test(r.level)).length], ['تحت المتابعة', rows.filter(r => r.level === 'watch').length]]) +
    `<div class="card" id="abt">${tbl([{ t: 'الموظف', h: r => pxEmp(r) + (r.dept ? `<div class="muted small">${esc(uN(r.dept))}</div>` : '') }, { t: 'الغياب في السنة العقدية', r: 1, h: r => `<span class="num">${r.total}</span>` },
      { t: 'أطول انقطاع', r: 1, h: r => `<span class="num">${r.streak_max}</span>` }, { t: 'الحالة', h: r => lvBadge(LV_ABS, r.level) }], rows, { onRow: true, empty: 'لا يوجد غياب دون سبب' })}</div>`;
  bindRows($('#abt', page), rows, r => location.hash = '#/absence/' + r.emp);
};
