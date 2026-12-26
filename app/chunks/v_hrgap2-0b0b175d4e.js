void 'v';   // not strict, as inside the page
'use strict';
/* ===== HR gaps, second round (0305): screens loaded on their first visit (build.py LAZY_VIEWS) =====
   #/dues (end-of-service dues against the Art. 88 date), #/estabs (establishments in Mudad / GOSI), #/govfees (government fees paid),
   #/workreg (the work regulation, Art. 13), #/safetykpi (indicators and safety talks), #/grouphr (all the group's companies),
   #/attreview (punches worth a look), #/insfile (additions / removals file and the class by grade), #/loans (loans with written consent) */
const h2No = page => { page.innerHTML = `<div class="err">${esc(tr('غير مصرح'))}</div>`; };
const h2Head = (t, sub, btns = '') => `<div class="head"><div><h1>${esc(tr(t))}</h1>${sub ? `<div class="muted">${esc(tr(sub))}</div>` : ''}</div>${btns ? `<div class="row">${btns}</div>` : ''}</div>`;
const h2Btn = (id, t, c = '') => `<button type="button" class="btn ${c}" id="${id}">${esc(tr(t))}</button>`;
const h2Kpi = xs => `<div class="grid" style="margin-bottom:12px">${xs.map(([t, v, m, c]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num ${c || ''}">${m ? money(v) : esc(String(v == null ? '—' : v))}</div></div>`).join('')}</div>`;
const h2B = (m, k) => { const [t, c] = m[k] || [k || '—', '']; return `<span class="badge ${c}">${esc(tr(t))}</span>`; };
const h2On = (root, id, fn) => { const b = $('#' + id, root); if (b) b.onclick = () => fn(b); };
const h2Do = (b, fn, msg) => busy(b, async () => { try { await fn(); if (msg) toast(tr(msg)); route(); } catch (e) { toast(e.message); } });
const h2Get = (t, q = {}) => db.get(t, Object.assign({ company_id: 'eq.' + S.cid }, q));
const h2Emp = e => e ? `<span data-nt>${esc(e.full_name || e.name || '')}</span> <span class="muted small num">${esc(e.emp_no || '')}</span>` : '—';
const h2Act = em => Object.values(em).filter(e => !e.end_date || e.end_date >= today()).sort((a, b) => String(a.emp_no).localeCompare(String(b.emp_no), undefined, { numeric: true }));
const h2Sel = (em, name, sel, req, none = '—') => `<select name="${name}"${req ? ' required' : ''}><option value="">${esc(tr(none))}</option>${h2Act(em).map(e => opt(e.id, e.emp_no + ' · ' + uT(e.full_name), sel)).join('')}</select>`;
const h2Date = (name, v, req) => `<input type="date" name="${name}" value="${esc(v || '')}"${req ? ' required' : ''}>`;
const h2Checks = (rows, name) => `<div class="card" style="max-height:260px;overflow:auto;margin:0">${rows.map(e => `<label class="row small" style="gap:6px"><input type="checkbox" data-${name}="${esc(e.id)}" style="width:auto"> <span data-nt>${esc(e.full_name)}</span> <span class="num muted">${esc(e.emp_no)}</span></label>`).join('')}</div>`;

/* ---------- end-of-service dues (Art. 88) ---------- */
const H2_DUE = { none: ['لم تُعدّ المخالصة', 'wait'], draft: ['مسودة', 'wait'], approved: ['معتمدة بانتظار الصرف', 'info'], paid: ['صُرفت', 'ok'] };
VIEWS['#/dues'] = async page => {
  if (!has('owner', 'admin', 'hr', 'finance')) return h2No(page);
  const [rows, late] = await Promise.all([db.rpc('dues_list', { p_company: S.cid }), db.rpc('wages_late_list', { p_company: S.cid }).catch(() => [])]);
  const open = rows.filter(r => r.status !== 'paid'), over = open.filter(r => r.late > 0), paid = rows.filter(r => r.status === 'paid');
  const onTime = paid.length ? Math.round(paid.filter(r => !r.late).length / paid.length * 100) + '%' : '—', co = S.company || {};
  page.innerHTML = h2Head('مستحقات نهاية الخدمة', 'تُصفّى حقوق العامل خلال أسبوع من انتهاء العلاقة، وخلال أسبوعين إذا كان هو من أنهى العقد (م88). تظهر هنا كل نهاية خدمة في آخر سنة مع موعدها، ويصل تنبيه على الجوال قبل الموعد بيومين وعند تجاوزه.', `<a class="btn pri" href="#/eos">${esc(tr('حساب مخالصة'))}</a>`) +
    h2Kpi([['بانتظار الصرف', open.length], ['تجاوزت الموعد', over.length, 0, over.length ? 'bad' : ''], ['المبلغ المعتمد غير المصروف', open.filter(r => r.status === 'approved').reduce((a, r) => a + n0(r.total), 0), 1], ['صُرفت في موعدها', onTime]]) +
    `<div class="card" id="dut">${tbl([{ t: 'الموظف', h: r => h2Emp(r) }, { t: 'آخر يوم عمل', h: r => fdate(r.end_date) }, { t: 'آخر موعد للصرف', h: r => `<span class="num">${fdate(r.due_on)}</span>` + (r.late ? ` <span class="badge bad">${esc(tr('تأخير'))} ${r.late} ${esc(tr('يوم'))}</span>` : '') },
      { t: 'الحالة', h: r => h2B(H2_DUE, r.status) }, { t: 'الإجمالي', r: 1, h: r => r.total == null ? '—' : money(r.total) }, { t: 'تاريخ الصرف', h: r => fdate(r.paid_on) },
      { t: '', h: r => r.status === 'none' || r.status === 'draft' ? `<a class="btn sm" href="#/eos?e=${esc(r.emp)}">${esc(tr('فتح المخالصة'))}</a>` + (r.status === 'draft' && has('owner', 'admin', 'hr') ? ` <button type="button" class="btn sm pri" data-dap="${esc(r.settlement)}">${esc(tr('اعتماد'))}</button>` : '')
        : r.status === 'approved' && has('owner', 'admin', 'finance') ? `<a class="btn sm" href="#/eos?e=${esc(r.emp)}">${esc(tr('عرض'))}</a> <button type="button" class="btn sm pri" data-dpd="${esc(r.settlement)}">${esc(tr('تسجيل الصرف'))}</button>` : `<a class="btn sm" href="#/eos?e=${esc(r.emp)}">${esc(tr('عرض'))}</a>` }], rows, { empty: 'لا توجد نهايات خدمة في آخر سنة' })}</div>
    <div class="card"><h2>${esc(tr('موعد صرف الأجور'))}</h2><p class="small muted">${esc(tr('أجور العمال ذوي الأجر الشهري تُصرف مرة في الشهر (م90)، وتأخيرها دون مسوغ يعرّض المنشأة لغرامة (م94). حدد يوم الصرف في منشأتك ليصلك تنبيه إذا مضى ولم يُسجّل صرف المسير.'))}</p>
      ${late.length ? late.map(w => `<div class="note">${esc(tr('لم يُسجّل صرف رواتب'))} <span class="num">${w.month}/${w.year}</span> · ${esc(tr('موعده'))} <span class="num">${fdate(w.due)}</span> <a href="#/payroll">${esc(tr('مسير الرواتب'))}</a></div>`).join('') : ''}
      <form id="pdf" class="row" style="gap:8px;align-items:end">${field('يوم صرف الرواتب من الشهر', inp('d', co.pay_day || '', 'type="number" min="1" max="31" placeholder="' + esc(tr('آخر الشهر')) + '"'))}<button class="btn">${esc(tr('حفظ'))}</button></form></div>`;
  $$('[data-dap]', page).forEach(b => b.onclick = async () => { const w = rows.find(r => r.settlement === b.dataset.dap) || {}, op = (await db.rpc('clearance_status', { p_emp: w.emp }).catch(() => [])).filter(s => !s.ok && s.step !== 'advance');   // 0370
    modal(tr('اعتماد المخالصة'), `<p>${h2Emp(w)} · <b class="num">${money(w.total)}</b></p><p class="small">${esc(tr('بعد الاعتماد لا تُعدّل إلا بإعادة فتحها بسبب، ويخرج أجر الشهر الأخير من مسير الشهر لأنه يُصرف في المخالصة.'))}</p>
      ${op.length ? `<div class="note">${esc(tr('إخلاء الطرف غير مكتمل'))}: ${op.map(s => esc(tr(CLR_T[s.step] || s.step))).join('، ')}</div>${field('سبب الاعتماد قبل اكتمال إخلاء الطرف', '<textarea name="n" rows="2" required maxlength="500"></textarea>', 'wide')}` : ''}`,
      { ok: 'اعتماد', onOk: async f => { await db.rpc('settlement_act', { p_id: b.dataset.dap, p_act: 'approve', p_note: blank(f.n) }); toast(tr('تم الاعتماد')); route(); } }); });
  $$('[data-dpd]', page).forEach(b => b.onclick = () => modal(tr('تسجيل الصرف'), field('تاريخ الصرف', `<input type="date" name="d" value="${today()}" max="${today()}" required>`) + `<p class="small muted">${esc(tr('يسجل الموعد فقط. لترحيل القيد وملف البنك استخدم «مسيرات خارج الدورة» من نوع مخالصات، فتُسجل المخالصة مصروفة تلقائيا.'))}</p>`,
    { onOk: async f => { await db.rpc('settlement_act', { p_id: b.dataset.dpd, p_act: 'paid', p_on: f.d }); route(); } }));
  $('#pdf', page).onsubmit = async ev => { ev.preventDefault(); const v = formData(ev.target).d; try { await db.rpc('pay_day_set', { p_company: S.cid, p_day: v ? +v : null }); co.pay_day = v ? +v : null; toast(tr('تم الحفظ')); route(); } catch (e) { toast(e.message); } };
};

/* ---------- loans with written consent (Art. 92) ---------- */
const H2_LOAN = { housing: 'قرض سكن', car: 'قرض سيارة', other: 'قرض آخر' };
VIEWS['#/loans'] = async page => {
  if (!has('owner', 'admin', 'hr', 'finance')) return h2No(page);
  const [rq, em, dd, sd] = await Promise.all([h2Get('requests', { kind: 'eq.advance', status: 'in.(pending,approved)', order: 'created_at.desc' }), employeesMap(true), db.get('advance_deductions', { select: 'request_id,amount' }).catch(() => []), db.rpc('loans_settled', { p_company: S.cid }).catch(() => [])]);   // 0375: what a settlement took back
  const taken = {}; dd.concat(sd || []).forEach(x => taken[x.request_id] = n0(taken[x.request_id]) + n0(x.amount));
  const rows = rq.map(r => { const p = r.payload || {}; return Object.assign({ left: r.status === 'approved' ? r2(n0(r.amount) - n0(taken[r.id])) : null, per: r2(n0(r.amount) / Math.max(1, n0(p.inst) || 1)), p }, r); });
  const co = S.company || {};
  page.innerHTML = h2Head('السلف والقروض', 'قسط السلفة لا يزيد على 10% من الأجر إلا بموافقة العامل الخطية (م92)، ومجموع كل الحسميات لا يزيد على نصف الأجر (م93). هنا قروض السكن والسيارات التي تسجلها الموارد البشرية مع تاريخ الموافقة، والسلف الافتتاحية من نظامك السابق.',
      isHR() ? h2Btn('lnn', 'قرض جديد', 'pri') + h2Btn('lno', 'سلفة افتتاحية') : '') +
    h2Kpi([['سلف وقروض قائمة', rows.filter(r => r.left > 0).length], ['المتبقي', rows.reduce((a, r) => a + Math.max(0, n0(r.left)), 0), 1], ['بموافقة تتجاوز 10%', rows.filter(r => r.p.consent).length]]) +
    `<div class="card">${tbl([{ t: 'الموظف', h: r => h2Emp(em[r.employee_id]) }, { t: 'النوع', h: r => esc(tr(H2_LOAN[r.p.loan] || (r.p.opening ? 'رصيد افتتاحي' : 'سلفة'))) }, { t: 'المبلغ', r: 1, h: r => money(r.amount) }, { t: 'القسط', r: 1, h: r => money(r.per) },
      { t: 'الموافقة الخطية', h: r => r.p.consent ? `<span class="num">${fdate(saT(r.p.consent.at).slice(0, 10))}</span> <span class="muted small">${esc(tr(r.p.consent.by === 'app' ? 'من التطبيق' : 'على الورق'))}${r.p.consent.pct ? ' · <span class="num">' + r.p.consent.pct + '%</span>' : ''}</span>` : '—' },
      { t: 'المتبقي', r: 1, h: r => r.left == null ? '—' : money(r.left) }, { t: 'الحالة', h: r => badge(r.status) }], rows, { empty: 'لا توجد سلف قائمة' })}</div>
    ${has('owner', 'admin') ? `<div class="card"><label class="row" style="gap:8px"><input type="checkbox" id="lnc" style="width:auto"${co.advance_over10 ? ' checked' : ''}> ${esc(tr('السماح للموظف بطلب سلفة بقسط يتجاوز 10% مع إقراره بالموافقة الخطية داخل الطلب'))}</label></div>` : ''}`;
  if ($('#lnc', page)) $('#lnc', page).onchange = async ev => { try { await db.rpc('advance_over10_set', { p_company: S.cid, p_on: ev.target.checked }); co.advance_over10 = ev.target.checked; toast(tr('تم الحفظ')); } catch (e) { ev.target.checked = !ev.target.checked; toast(e.message); } };
  h2On(page, 'lnn', () => modal(tr('قرض جديد'), `<div class="fg">${field('الموظف', h2Sel(em, 'e', '', 1), 'wide')}${field('النوع', `<select name="k">${Object.entries(H2_LOAN).map(([k, t]) => opt(k, tr(t))).join('')}</select>`)}${field('المبلغ', inp('a', '', 'type="number" step="0.01" min="1" required'))}
      ${field('عدد الأقساط الشهرية', inp('i', 12, 'type="number" min="1" max="120" required'))}${field('تاريخ موافقة الموظف الكتابية (إذا زاد القسط على 10%)', h2Date('c'))}${field('ملاحظة', inp('n', '', 'maxlength="300"'), 'wide')}</div><p class="small muted">${esc(tr('يُرسل للمالية لاعتماده، ثم يُصرف ويُرحّل قيده ويُحسم من المسير.'))}</p>`,
    { onOk: async f => { await db.rpc('emp_loan_create', { p_emp: f.e, p_loan: f.k, p_amount: +f.a, p_inst: +f.i, p_consent_on: blank(f.c), p_note: blank(f.n) }); toast(tr('أُرسل للمالية')); route(); } }));
  h2On(page, 'lno', () => modal(tr('سلفة افتتاحية'), `<div class="fg">${field('الموظف', h2Sel(em, 'e', '', 1), 'wide')}${field('المتبقي من السلفة', inp('a', '', 'type="number" step="0.01" min="0.01" required'))}${field('القسط الشهري', inp('i', '', 'type="number" step="0.01" min="0.01" required'))}</div>
      <p class="small muted">${esc(tr('سلفة من نظامك السابق ما زال جزء منها على الموظف. تُحسم من المسيرات القادمة ولا يُنشأ لها قيد، لأن رصيدها ضمن الأرصدة الافتتاحية.'))}</p>`,
    { onOk: async f => { await db.rpc('advance_opening_add', { p_emp: f.e, p_left: +f.a, p_inst: +f.i }); route(); } }));
};

/* ---------- establishments ---------- */
VIEWS['#/estabs'] = async page => {
  if (!has('owner', 'admin', 'hr', 'finance')) return h2No(page);
  const [rows, em] = await Promise.all([h2Get('establishments', { order: 'name' }), employeesMap(true)]), act = h2Act(em), cnt = id => act.filter(e => (e.establishment_id || null) === id).length, edit = isHR();
  page.innerHTML = h2Head('المنشآت في مدد والتأمينات', 'إذا كان لشركتك أكثر من رقم منشأة في مدد، سجّلها هنا واربط بها موظفيها: يصدر ملف حماية الأجور لكل منشأة وحدها من المسير نفسه.', edit ? h2Btn('esa', 'ربط موظفين') + h2Btn('esn', 'منشأة جديدة', 'pri') : '') +
    (rows.length && cnt(null) ? `<div class="note">${esc(tr('موظفون بلا منشأة'))}: <b class="num">${cnt(null)}</b></div>` : '') +
    `<div class="card" id="est">${tbl([{ t: 'المنشأة', h: r => `<span data-nt>${esc(r.name)}</span>` + (r.active ? '' : ` <span class="badge">${esc(tr('موقوف'))}</span>`) }, { t: 'رقم المنشأة (مدد)', h: r => `<span class="num">${esc(r.mol_no)}</span>` }, { t: 'رقم اشتراك التأمينات', h: r => `<span class="num">${esc(r.gosi_no || '—')}</span>` },
      { t: 'السجل التجاري', h: r => `<span class="num">${esc(r.cr_no || '—')}</span>` }, { t: 'الموظفون', r: 1, h: r => `<span class="num">${cnt(r.id)}</span>` }], rows, { onRow: edit, empty: 'منشأة واحدة: لا حاجة لتسجيل شيء هنا' })}</div>`;
  const box = r => modal(r ? uN(r.name) : tr('منشأة جديدة'), `<div class="fg">${field('الاسم', inp('name', r ? r.name : '', 'required maxlength="120"'))}${field('رقم المنشأة (مدد)', inp('mol_no', r ? r.mol_no : '', 'required maxlength="30" dir="ltr"'))}
      ${field('رقم اشتراك التأمينات', inp('gosi_no', r ? r.gosi_no || '' : '', 'maxlength="30" dir="ltr"'))}${field('السجل التجاري', inp('cr_no', r ? r.cr_no || '' : '', 'maxlength="30" dir="ltr"'))}${r ? `<label class="row small" style="gap:6px"><input type="checkbox" name="active" style="width:auto"${r.active ? ' checked' : ''}> ${esc(tr('فعّال'))}</label>` : ''}</div>`,
    { onOk: async f => { await db.rpc('establishment_save', { p_company: S.cid, p_id: r ? r.id : null, p: Object.assign({}, f, { active: r ? !!f.active : true }) }); route(); } });
  h2On(page, 'esn', () => box(null)); if (edit) bindRows($('#est', page), rows, box);
  h2On(page, 'esa', async () => { const ds = await db.get('departments', { company_id: 'eq.' + S.cid, order: 'name', select: 'id,name' }), d = modal(tr('ربط موظفين'), `<div class="fg">${field('المنشأة', `<select name="es"><option value="">${esc(tr('بلا منشأة'))}</option>${rows.filter(r => r.active).map(r => opt(r.id, uN(r.name) + ' · ' + r.mol_no)).join('')}</select>`)}
      ${field('القسم', `<select id="esd"><option value="">${esc(tr('كل الأقسام'))}</option>${ds.map(x => opt(x.id, uN(x.name))).join('')}</select>`)}<div class="wide" id="esl"></div></div>`,
      { ok: 'ربط', onOk: async f => { const ids = $$('[data-es]:checked', d).map(x => x.dataset.es); if (!ids.length) throw new Error(tr('اختر الموظفين')); const n = await db.rpc('establishment_assign', { p_company: S.cid, p_est: blank(f.es), p_emps: ids }); toast(n + ' ' + tr('موظف')); delete cache.emps; route(); } });
    const draw = () => { const k = $('#esd', d).value; $('#esl', d).innerHTML = `<label class="row small" style="gap:6px"><input type="checkbox" id="esall" style="width:auto"> ${esc(tr('تحديد الكل'))}</label>` + h2Checks(act.filter(e => !k || e.department_id === k), 'es'); $('#esall', d).onchange = ev => $$('[data-es]', d).forEach(c => c.checked = ev.target.checked); };
    $('#esd', d).onchange = draw; draw(); });
};

/* ---------- government fees ---------- */
const H2_FEE = { iqama: 'رسوم الإقامة', work_permit: 'رخصة العمل', exit_reentry: 'خروج وعودة', transfer: 'نقل خدمات', visa: 'تأشيرة', fine: 'غرامة', other: 'أخرى' };
const H2_FST = { recorded: ['بانتظار الترحيل', 'wait'], posted: ['مرحّل', 'ok'], void: ['ملغى', ''] };
VIEWS['#/govfees'] = async (page, arg, q) => {
  if (!(has('owner', 'admin', 'hr', 'finance') || hrCan('hr_emp'))) return h2No(page);
  const y = +((q && q.get('y')) || today().slice(0, 4)), [rows, em] = await Promise.all([h2Get('gov_fees', { paid_on: 'gte.' + y + '-01-01', and: `(paid_on.lte.${y}-12-31)`, order: 'paid_on.desc' }), employeesMap(true)]);
  const live = rows.filter(r => r.status !== 'void'), sum = a => a.reduce((s, r) => s + n0(r.amount), 0), fin = has('owner', 'admin', 'finance'), wait = rows.filter(r => r.status === 'recorded');
  const kinds = Object.keys(H2_FEE).map(k => [k, sum(live.filter(r => r.kind === k))]).filter(x => x[1]);
  page.innerHTML = h2Head('الرسوم الحكومية المدفوعة', 'كل رسم مدفوع لموظف برقم سداده وتاريخه، تسجله الموارد البشرية أو المعقّب، وترحّله المالية للحسابات (5260 رسوم حكومية للموظفين) على فرع الموظف ومركز تكلفته.',
      `<a class="btn" href="#/govfees?y=${y - 1}">${y - 1}</a><a class="btn" href="#/govfees?y=${y + 1}">${y + 1}</a>${h2Btn('gfn', 'تسجيل رسم', 'pri')}`) +
    h2Kpi([['مدفوع خلال السنة', sum(live), 1], ['بانتظار الترحيل', wait.length], ...kinds.slice(0, 3).map(([k, v]) => [H2_FEE[k], v, 1])]) +
    `<div class="card" id="gft">${fin && wait.length ? `<div class="row" style="margin-bottom:8px">${h2Btn('gfp', 'ترحيل المحدد', 'pri sm')}</div>` : ''}${tbl([...(fin ? [{ t: '', h: r => r.status === 'recorded' ? `<input type="checkbox" data-gf="${esc(r.id)}" style="width:auto" checked aria-label="${esc(tr('تحديد'))}">` : '' }] : []),
      { t: 'التاريخ', h: r => fdate(r.paid_on) }, { t: 'الرسم', h: r => esc(tr(H2_FEE[r.kind])) }, { t: 'الموظف', h: r => h2Emp(em[r.employee_id]) }, { t: 'المبلغ', r: 1, h: r => money(r.amount) }, { t: 'رقم السداد', h: r => `<span class="num">${esc(r.ref_no || '—')}</span>` },
      { t: 'عن الفترة', h: r => r.period_from ? `<span class="num">${fdate(r.period_from)} – ${fdate(r.period_to)}</span>` : '—' }, { t: 'الحالة', h: r => h2B(H2_FST, r.status) + (r.note ? `<div class="small muted">${esc(uN(r.note))}</div>` : '') },
      { t: '', h: r => r.status === 'void' || (r.status === 'posted' && !fin) ? '' : `<button type="button" class="btn sm" data-gv="${esc(r.id)}">${esc(tr('إلغاء'))}</button>` }], rows, { empty: 'لا توجد رسوم مسجلة لهذه السنة' })}</div>`;
  h2On(page, 'gfn', () => modal(tr('تسجيل رسم'), `<div class="fg">${field('الرسم', `<select name="kind">${Object.entries(H2_FEE).map(([k, t]) => opt(k, tr(t))).join('')}</select>`)}${field('الموظف', h2Sel(em, 'employee_id', '', 0, 'للمنشأة'))}${field('المبلغ', inp('amount', '', 'type="number" step="0.01" min="0.01" required'))}
      ${field('تاريخ السداد', `<input type="date" name="paid_on" value="${today()}" max="${today()}" required>`)}${field('رقم السداد', inp('ref_no', '', 'maxlength="60" dir="ltr"'))}${field('عن الفترة من', h2Date('period_from'))}${field('إلى', h2Date('period_to'))}${field('ملاحظة', inp('note', '', 'maxlength="300"'), 'wide')}</div>`,
    { onOk: async f => { await db.rpc('gov_fee_add', { p_company: S.cid, p: f }); toast(tr('تم الحفظ')); route(); } }));
  h2On(page, 'gfp', () => { const ids = $$('[data-gf]:checked', page).map(x => x.dataset.gf); if (!ids.length) return toast(tr('حدد الرسوم')); modal(tr('ترحيل الرسوم'), field('من حساب', `<select name="a">${opt('1120', tr('البنك'))}${opt('1110', tr('الصندوق'))}</select>`), { ok: 'ترحيل', onOk: async f => { const n = await db.rpc('gov_fee_post', { p_ids: ids, p_account: f.a }); toast(tr('رُحّل') + ' ' + n); route(); } }); });
  $$('[data-gv]', page).forEach(b => b.onclick = () => modal(tr('إلغاء الرسم'), field('السبب', inp('n', '', 'required maxlength="200"')) + `<p class="small muted">${esc(tr('إذا كان مرحّلا يُنشأ قيد عكسي بتاريخ اليوم.'))}</p>`, { ok: 'إلغاء الرسم', onOk: async f => { await db.rpc('gov_fee_void', { p_id: b.dataset.gv, p_note: f.n }); route(); } }));
};

/* ---------- the work regulation (Art. 13) ---------- */
VIEWS['#/workreg'] = async page => {
  if (!(isHR() || hrCan('hr_disc'))) return h2No(page);
  const [s, pols] = await Promise.all([db.rpc('work_reg_status', { p_company: S.cid }), h2Get('policies', { active: 'eq.true', select: 'id,title,version', order: 'title' }).catch(() => [])]), w = s || {};
  const row = (t, v) => `<tr><td class="muted">${esc(tr(t))}</td><td>${v || '—'}</td></tr>`, pc = s && s.staff ? Math.round(s.acked / s.staff * 100) : 0;
  page.innerHTML = h2Head('لائحة تنظيم العمل', 'يلتزم كل صاحب عمل بإعداد لائحة لتنظيم العمل وفق نموذج الوزارة، وإعلانها وأي تعديل عليها بوسيلة تكفل علم العاملين بها (م13). تُربط بها المخالفات، ويحتفظ كل جزاء بنسخة اللائحة التي استند إليها.',
      `<a class="btn" href="#/policies">${esc(tr('السياسات واللوائح'))}</a>${isHR() ? h2Btn('wrs', s ? 'تعديل البيانات' : 'تسجيل اللائحة', 'pri') : ''}`) +
    (s ? h2Kpi([['نسخة اللائحة', s.version || 1], ['أقرّ بها', s.acked + ' / ' + s.staff], ['نسبة الإقرار', pc + '%', 0, pc < 100 ? 'bad' : '']]) + `<div class="card"><div class="tw"><table><tbody>${row('اللائحة', `<span data-nt>${esc(s.title || '')}</span>`)}${row('رقم الاعتماد', `<span class="num">${esc(w.ref_no || '—')}</span>`)}${row('تاريخ الاعتماد', fdate(w.approved_on))}
        ${row('تاريخ السريان', fdate(w.effective_on))}${row('تاريخ الإعلان', fdate(w.announced_on))}${row('طريقة الإعلان', esc(w.announced_how || ''))}</tbody></table></div>
        <p class="small muted">${esc(tr('كل تعديل على نص اللائحة في «السياسات واللوائح» يصدر نسخة جديدة ويُطلب الإقرار بها من جديد.'))}</p></div>`
      : `<div class="note">${esc(tr('لم تُسجّل لائحة منشأتك بعد. أضف نصها أولا في «السياسات واللوائح»، ثم سجّل رقم اعتمادها هنا.'))}</div>`);
  h2On(page, 'wrs', () => modal(tr('لائحة تنظيم العمل'), `<div class="fg">${field('اللائحة', `<select name="policy_id" required><option value="">—</option>${pols.map(p => opt(p.id, uT(p.title), w.policy_id)).join('')}</select>`, 'wide')}${field('رقم الاعتماد', inp('ref_no', w.ref_no || '', 'maxlength="60"'))}${field('تاريخ الاعتماد', h2Date('approved_on', w.approved_on))}
      ${field('تاريخ السريان', h2Date('effective_on', w.effective_on))}${field('تاريخ الإعلان', h2Date('announced_on', w.announced_on))}${field('طريقة الإعلان', inp('announced_how', w.announced_how || '', 'maxlength="200" placeholder="' + esc(tr('لوحة الإعلانات، التطبيق…')) + '"'), 'wide')}</div>`,
    { onOk: async f => { await db.rpc('work_reg_set', { p_company: S.cid, p: f }); toast(tr('تم الحفظ')); route(); } }));
};

/* ---------- safety: indicators and talks ---------- */
const H2_TALK = { talk: 'محضر توعية', induction: 'تعريف بالسلامة للجدد', drill: 'تمرين إخلاء', ppe: 'استعمال معدات الوقاية' };
VIEWS['#/safetykpi'] = async (page, arg, q) => {
  if (!(isHR() || hrCan('hr_emp') || hrCan('hr_safety'))) return h2No(page);
  const y = +((q && q.get('y')) || today().slice(0, 4)), [k, talks, att, em, inc, risks, brs] = await Promise.all([db.rpc('safety_kpis', { p_company: S.cid, p_year: y }), h2Get('safety_talks', { held_on: 'gte.' + y + '-01-01', and: `(held_on.lte.${y}-12-31)`, order: 'held_on.desc' }), h2Get('safety_talk_att').catch(() => []), isHR() || hrCan('hr_emp') ? employeesMap(true) : safetyPeople(),   // 0328: the safety officer gets names only
    h2Get('safety_incidents', { order: 'occurred_on.desc', limit: 100, select: 'id,occurred_on,description' }), h2Get('risks', { select: 'id,title' }).catch(() => []), h2Get('branches', { select: 'id,name' }).catch(() => [])]);
  const rm = Object.fromEntries(risks.map(r => [r.id, r.title])), im = Object.fromEntries(inc.map(i => [i.id, i])), of = t => att.filter(a => a.talk_id === t.id), seen = new Set(talks.flatMap(t => of(t).map(a => a.employee_id))), staff = h2Act(em);
  page.innerHTML = h2Head('مؤشرات السلامة والتوعية', 'معدل تكرار الإصابات المضيِّعة للوقت وشدتها لكل مليون ساعة عمل، ومعدل الإصابات المسجلة لكل 200 ألف ساعة. الساعات من الحضور، ويمكن إدخالها لكل شهر إذا لم يكن الحضور في وعد.',
      `<a class="btn" href="#/safetykpi?y=${y - 1}">${y - 1}</a><a class="btn" href="#/safetykpi?y=${y + 1}">${y + 1}</a>${h2Btn('skh', 'ساعات شهر')}${h2Btn('skn', 'محضر توعية', 'pri')}`) +
    h2Kpi([['معدل تكرار الإصابات (LTIFR)', k.ltifr, 0, k.ltifr > 0 ? 'bad' : ''], ['معدل الشدة', k.sev], ['الإصابات المسجلة (TRIR)', k.trir], ['ساعات العمل', Math.round(n0(k.hours))], ['حوادث وشيكة', k.near], ['موظفون حضروا توعية', seen.size + ' / ' + staff.length]]) +
    `<div class="card"><h2>${esc(tr('حسب الشهر'))}</h2>${tbl([{ t: 'الشهر', h: r => `<span class="num">${esc(r.m)}</span>` }, { t: 'الساعات', r: 1, h: r => `<span class="num">${Math.round(n0(r.hours))}</span>` + (r.manual ? ` <span class="badge">${esc(tr('مُدخلة'))}</span>` : '') }, { t: 'إصابات مضيِّعة للوقت', r: 1, h: r => `<span class="num ${r.lti ? 'bad' : ''}">${r.lti}</span>` },
      { t: 'مسجلة', r: 1, h: r => `<span class="num">${r.rec}</span>` }, { t: 'وشيكة', r: 1, h: r => `<span class="num">${r.near}</span>` }, { t: 'أيام ضائعة', r: 1, h: r => `<span class="num">${n0(r.days)}</span>` }, { t: 'محاضر توعية', r: 1, h: r => `<span class="num">${r.talks}</span>` }], k.rows || [], { search: false, page: false })}</div>
    <div class="card" id="skt"><h2>${esc(tr('محاضر التوعية بالسلامة'))}</h2>${tbl([{ t: 'التاريخ', h: t => fdate(t.held_on) }, { t: 'الموضوع', h: t => `<span data-nt>${esc(t.topic)}</span><div class="small muted">${esc(tr(H2_TALK[t.kind]))}${t.risk_id && rm[t.risk_id] ? ' · ' + esc(tr('الخطر')) + ': <span data-nt>' + esc(rm[t.risk_id]) + '</span>' : ''}${t.incident_id && im[t.incident_id] ? ' · ' + esc(tr('بعد حادث')) + ' ' + fdate(im[t.incident_id].occurred_on) : ''}</div>` },
      { t: 'المقدّم', h: t => `<span data-nt>${esc(t.presenter || '—')}</span>` }, { t: 'الحضور', r: 1, h: t => `<span class="num">${of(t).length}</span>` }, { t: 'أكدوا بأنفسهم', r: 1, h: t => `<span class="num">${of(t).filter(a => a.ack_at).length}</span>` }], talks, { onRow: true, empty: 'لا توجد محاضر لهذه السنة' })}</div>`;
  h2On(page, 'skh', () => modal(tr('ساعات العمل لشهر'), `<div class="fg">${field('الشهر', `<input type="month" name="m" value="${today().slice(0, 7)}" required>`)}${field('إجمالي ساعات عمل كل الموظفين', inp('h', '', 'type="number" min="0" step="0.5" required'))}</div>`, { onOk: async f => { await db.rpc('safety_hours_set', { p_company: S.cid, p_month: f.m + '-01', p_hours: +f.h }); route(); } }));
  h2On(page, 'skn', () => { const d = modal(tr('محضر توعية'), `<div class="fg">${field('الموضوع', inp('topic', '', 'required maxlength="200"'), 'wide')}${field('النوع', `<select name="kind">${Object.entries(H2_TALK).map(([a, t]) => opt(a, tr(t))).join('')}</select>`)}${field('التاريخ', `<input type="date" name="held_on" value="${today()}" max="${today()}" required>`)}
      ${field('المقدّم', inp('presenter', S.myEmp ? S.myEmp.full_name : '', 'maxlength="120"'))}${field('المدة بالدقائق', inp('minutes', 15, 'type="number" min="1" max="600"'))}${field('المكان', inp('place', '', 'maxlength="200"'))}${brs.length ? field('الفرع', `<select name="branch_id"><option value="">—</option>${brs.map(b => opt(b.id, uN(b.name))).join('')}</select>`) : ''}
      ${risks.length ? field('الخطر المرتبط', `<select name="risk_id"><option value="">—</option>${risks.map(r => opt(r.id, uT(r.title))).join('')}</select>`) : ''}${inc.length ? field('بعد حادث', `<select name="incident_id"><option value="">—</option>${inc.map(i => opt(i.id, i.occurred_on + ' · ' + uT(String(i.description).slice(0, 50)))).join('')}</select>`) : ''}
      ${field('النقاط', '<textarea name="points" rows="3" maxlength="3000"></textarea>', 'wide')}<div class="wide"><b class="small">${esc(tr('الحاضرون'))}</b>${h2Checks(staff, 'sk')}</div></div>`,
      { wide: true, onOk: async f => { await db.rpc('safety_talk_save', { p_company: S.cid, p: f, p_emps: $$('[data-sk]:checked', d).map(x => x.dataset.sk) }); toast(tr('تم الحفظ')); route(); } }); });
  bindRows($('#skt', page), talks, t => { const xs = of(t), d = modal(t.topic, `<div id="skp"><p>${esc(tr(H2_TALK[t.kind]))} · <span class="num">${fdate(t.held_on)}</span>${t.place ? ' · ' + esc(uN(t.place)) : ''} · ${esc(tr('المقدّم'))}: ${esc(t.presenter || '—')}</p>${t.points ? `<p style="white-space:pre-wrap" data-nt>${esc(t.points)}</p>` : ''}
      ${tbl([{ t: 'الموظف', h: a => h2Emp(em[a.employee_id]) }, { t: 'التوقيع', h: a => a.ack_at ? esc(tr('أكد من التطبيق')) + ' <span class="num">' + fdate(saT(a.ack_at).slice(0, 10)) + '</span>' : '................' }], xs, { search: false, page: false })}</div>${h2Btn('skx', 'طباعة المحضر')}`, { wide: true, ok: 'إغلاق' });
    $('#skx', d).onclick = () => printBlock($('#skp', d), tr('محضر توعية بالسلامة') + ' · ' + t.topic); });
};

/* ---------- the group's companies side by side ---------- */
VIEWS['#/grouphr'] = async page => {
  if (!isHR()) return h2No(page);
  const rows = await db.rpc('group_hr_report', { p_company: S.cid }), sum = k => rows.reduce((a, r) => a + n0(r[k]), 0), cost = r => r.last_cost ? n0(r.last_cost.amount) : 0;
  // 0342: each company's headcount, movement, turnover and Nitaqat ratio from the one HR reference (the same figures as its own HR screens)
  const refs = await Promise.all(rows.map(r => db.rpc('hr_kpi_ref', { p_company: r.id, p_from: null, p_to: null }).catch(() => null)));
  rows.forEach((r, i) => { const f = refs[i]; if (f) Object.assign(r, { head: f.headcount, saudi: f.saudi, hired: f.joiners, left: f.leavers, turnover: f.turnover, nit: f.nit_pct }); });
  page.innerHTML = h2Head('الموارد البشرية لشركات المجموعة', 'كل شركات المجموعة التي لك فيها صلاحية الموارد البشرية أو الإدارة: العدد والتوطين والدوران وتكلفة الرواتب، بعملة الريال وبأرقام اليوم.', h2Btn('ghp', 'طباعة')) +
    h2Kpi([['الموظفون', sum('head')], ['السعوديون', sum('saudi')], ['التحقوا خلال سنة', sum('hired')], ['غادروا خلال سنة', sum('left')], ['الرواتب الشهرية', sum('wages'), 1]]) + hrRefNote(refs.find(Boolean)) +
    `<div class="card" id="ght">${tbl([{ t: 'الشركة', h: r => `<span data-nt>${esc((LANG === 'en' && r.name_en) || r.name)}</span>` }, { t: 'الموظفون', r: 1, h: r => `<span class="num">${r.head}</span>` }, { t: 'السعوديون', r: 1, h: r => `<span class="num">${r.saudi}</span>` }, { t: 'النساء', r: 1, h: r => `<span class="num">${r.women}</span>` }, { t: 'نسبة نطاقات', r: 1, h: r => r.nit == null ? '—' : `<span class="num">${r.nit}%</span>` },
      { t: 'التحقوا', r: 1, h: r => `<span class="num">${r.hired}</span>` }, { t: 'غادروا', r: 1, h: r => `<span class="num">${r.left}</span>` }, { t: 'الدوران السنوي', r: 1, h: r => r.turnover == null ? '—' : `<span class="num">${r.turnover}%</span>` }, { t: 'الرواتب الشهرية', r: 1, h: r => money(r.wages) },
      { t: 'آخر مسير مع حصة المنشأة', r: 1, h: r => r.last_cost ? money(cost(r)) + ` <span class="small muted num">${r.last_cost.month}/${r.last_cost.year}</span>` : '—' }], rows, { foot: `<td>${esc(tr('الإجمالي'))}</td>${['head', 'saudi', 'women'].map(k => `<td class="r num">${sum(k)}</td>`).join('')}<td></td><td class="r num">${sum('hired')}</td><td class="r num">${sum('left')}</td><td></td><td class="r num">${money(sum('wages'))}</td><td class="r num">${money(rows.reduce((a, r) => a + cost(r), 0))}</td>` })}</div>
    ${rows.length < 2 ? `<div class="note">${esc(tr('تظهر الشركات الأخرى عندما تكون في مجموعة واحدة ولك فيها صلاحية الموارد البشرية.'))}</div>` : ''}`;
  h2On(page, 'ghp', () => printBlock($('#ght', page), tr('الموارد البشرية لشركات المجموعة')));
};

/* ---------- attendance review ---------- */
const H2_SUS = { same_point: ['الموقع نفسه بالضبط', 'موقع الجوال الحقيقي يتغير قليلا كل مرة، وتكراره بالأرقام نفسها أياما كثيرة يشير إلى موقع ثابت مزيف.'], same_photo: ['الصورة نفسها', 'الصورة أُرسلت أكثر من مرة كما هي.'], no_accuracy: ['موقع بلا دقة', 'الجوال يرسل دقة الموقع عادة، وبعض برامج تزييف الموقع ترسل صفرا.'], together: ['نقطة واحدة لموظفين', 'موظفان سجلا من الإحداثيات نفسها خلال دقيقتين، وقد يكون جوالا واحدا.'], jump: ['انتقال غير ممكن', 'مسافة بين بصمتين لا تُقطع في الوقت بينهما.'],
  // 0319: what the employee's own device saw at the punch
  dev_stale_fix: ['موقع قديم من الجهاز', 'طُلب موقع جديد فأعطى الجهاز موقعا عمره أكثر من دقيقتين.'], dev_round_coords: ['إحداثيات مقربة', 'الإحداثيات بأربعة أرقام عشرية أو أقل، والجوال يعطي عادة أكثر.'],
  dev_perfect_acc: ['دقة مثالية', 'دقة متر واحد أو أفضل نادرة في الجوال الحقيقي.'], dev_speed: ['سرعة غير ممكنة', 'الجهاز سجّل سرعة تزيد على 300 كم/ساعة.'],
  dev_no_face: ['لا وجه في الصورة', 'لم يجد كاشف الوجه في الجهاز وجها في صورة البصمة.'], dev_many_faces: ['أكثر من وجه', 'في صورة البصمة أكثر من وجه.'] };
VIEWS['#/attreview'] = async (page, arg, q) => {
  if (!(isHR() || hrCan('hr_att'))) return h2No(page);
  const to = (q && q.get('t')) || today(), from = (q && q.get('f')) || new Date(Date.now() - 30 * 864e5).toISOString().slice(0, 10);
  const [rows, em] = await Promise.all([db.rpc('att_suspects', { p_company: S.cid, p_from: from, p_to: to }), employeesMap(true)]);
  page.innerHTML = h2Head('بصمات تحتاج مراجعة', 'إشارات من بيانات البصمة نفسها لتراجعها أنت، وليست دليلا على مخالفة. الصورة يراجعها الموظف المختص.', `<form id="arf" class="row" style="gap:6px"><input type="date" name="f" value="${esc(from)}" aria-label="${esc(tr('من'))}"><input type="date" name="t" value="${esc(to)}" aria-label="${esc(tr('إلى'))}"><button class="btn">${esc(tr('عرض'))}</button></form>`) +
    `<div class="card">${tbl([{ t: 'الموظف', h: r => h2Emp(em[r.emp]) }, { t: 'اليوم', h: r => fdate(r.day) }, { t: 'الإشارة', h: r => `<b>${esc(tr((H2_SUS[r.kind] || [r.kind])[0]))}</b>${r.detail ? ` <span class="badge">${r.kind === 'together' ? `<span data-nt>${esc(r.detail)}</span>` : esc(uT(r.detail))}</span>` : ''}<div class="small muted">${esc(tr((H2_SUS[r.kind] || ['', ''])[1]))}</div>` },
      { t: '', h: r => `<a class="btn sm" href="#/att/month/${esc(String(r.day).slice(0, 7))}">${esc(tr('الكشف الشهري'))}</a>` }], rows, { empty: 'لا توجد بصمات تلفت النظر في هذه الفترة' })}</div>`;
  $('#arf', page).onsubmit = ev => { ev.preventDefault(); const f = formData(ev.target); location.hash = '#/attreview?f=' + f.f + '&t=' + f.t; };
};

/* ---------- medical insurance: the insurer's additions / removals file and the class by grade ---------- */
const H2_INF = { '': '— فارغ —', op: 'الحركة (إضافة/حذف)', policy_no: 'رقم الوثيقة', member_no: 'رقم العضوية', emp_no: 'الرقم الوظيفي', emp_id: 'هوية الموظف', name: 'اسم المؤمَّن عليه', name_en: 'الاسم بالإنجليزية', id_no: 'رقم الهوية / الإقامة', relation: 'صلة القرابة', birth: 'تاريخ الميلاد', gender: 'الجنس', nationality: 'الجنسية', class: 'الفئة', start: 'بداية التغطية', end: 'نهاية التغطية', phone: 'الجوال' };
const h2InfGuess = h => { h = String(h || '').toLowerCase(); return /action|transaction|حركة|العملية/.test(h) ? 'op' : /policy|وثيقة/.test(h) ? 'policy_no' : /member.*(no|id)|عضوية/.test(h) ? 'member_no' : /sponsor|principal|employee.*id|هوية الموظف/.test(h) ? 'emp_id' : /staff|emp|وظيفي/.test(h) ? 'emp_no' : /relation|قرابة/.test(h) ? 'relation' : /birth|dob|ميلاد/.test(h) ? 'birth'
  : /gender|sex|جنس$/.test(h) ? 'gender' : /nation|جنسية/.test(h) ? 'nationality' : /class|plan|فئة/.test(h) ? 'class' : /start|effective|بداية/.test(h) ? 'start' : /end|expiry|نهاية/.test(h) ? 'end' : /mobile|phone|جوال/.test(h) ? 'phone' : /iqama|national|id|هوية|إقامة/.test(h) ? 'id_no' : /name.*en|english|إنجليز/.test(h) ? 'name_en' : /name|اسم/.test(h) ? 'name' : ''; };
VIEWS['#/insfile'] = async (page, arg, q) => {
  if (!isHR()) return h2No(page);
  const now = today(), from = (q && q.get('f')) || now.slice(0, 7) + '-01', to = (q && q.get('t')) || now;
  const [mem, pols, em, grades, gaps] = await Promise.all([h2Get('insurance_members'), h2Get('insurance_policies'), employeesMap(true), h2Get('job_grades', { order: 'code' }).catch(() => []), db.rpc('ins_class_gaps', { p_company: S.cid }).catch(() => [])]);
  const pm = Object.fromEntries(pols.map(p => [p.id, p])), mv = HRC.insMoves(mem, from, to), rows = mv.add.map(m => ({ op: 'add', m })).concat(mv.del.map(m => ({ op: 'del', m }))), tpl = ((S.company || {}).file_tpls || {}).ins;
  const en = LANG === 'en';
  const val = (k, r) => { const m = r.m, e = em[m.employee_id] || {}, self = m.relation === 'self'; return { op: tr(r.op === 'add' ? 'إضافة' : 'حذف'), policy_no: (pm[m.policy_id] || {}).policy_no || '', member_no: m.member_no || '', emp_no: e.emp_no || '', emp_id: e.national_id || '', name: self ? e.full_name || '' : m.name || '', name_en: self ? e.full_name_en || '' : '',
    id_no: self ? e.national_id || '' : m.id_no || '', relation: tr(REL[m.relation] || m.relation), birth: (self ? e.birth_date : m.birth_date) || '', gender: self ? tr(e.gender === 'f' ? 'أنثى' : 'ذكر') : '', nationality: self ? natName(e.nationality || (e.is_saudi ? 'SA' : '')) : '', class: m.class || '', start: m.start_date || '', end: m.end_date || '', phone: e.phone || '', '': '' }[k]; };
  const miss = r => ['id_no', 'birth', 'name'].filter(k => !val(k, r)).map(k => tr(H2_INF[k]));
  page.innerHTML = h2Head('ملف التأمين الطبي والفئات', 'ملف الإضافة والحذف لشركة التأمين من حركات الفترة، بترتيب نموذج شركتك بعد رفعه مرة واحدة؛ وفئة التغطية لكل درجة وظيفية.', `<form id="iff" class="row" style="gap:6px"><input type="date" name="f" value="${esc(from)}" aria-label="${esc(tr('من'))}"><input type="date" name="t" value="${esc(to)}" aria-label="${esc(tr('إلى'))}"><button class="btn">${esc(tr('عرض'))}</button></form>`) +
    `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('حركات الفترة'))}: ${esc(tr('إضافة'))} <span class="num">${mv.add.length}</span> · ${esc(tr('حذف'))} <span class="num">${mv.del.length}</span></h2><div class="row">${h2Btn('ift', tpl ? 'تعديل نموذج شركة التأمين' : 'رفع نموذج شركة التأمين')}${rows.length ? h2Btn('ifd', 'تنزيل الملف', 'pri') : ''}</div></div>
      ${tbl([{ t: 'الحركة', h: r => `<span class="badge ${r.op === 'add' ? 'ok' : 'bad'}">${esc(tr(r.op === 'add' ? 'إضافة' : 'حذف'))}</span>` }, { t: 'المؤمَّن عليه', h: r => `<span data-nt>${esc(val('name', r))}</span> <span class="small muted">${esc(val('relation', r))}</span>` }, { t: 'الفئة', h: r => esc(r.m.class || '') }, { t: 'التاريخ', h: r => fdate(r.op === 'add' ? r.m.start_date : r.m.end_date) },
        { t: 'ناقص', h: r => miss(r).length ? `<span class="bad small">${esc(miss(r).join('، '))}</span>` : '<span class="ok">✓</span>' }], rows, { empty: 'لا إضافات ولا حذف في هذه الفترة' })}</div>
    <div class="card"><h2>${esc(tr('فئة التغطية حسب الدرجة الوظيفية'))}</h2>${gaps.length ? `<div class="note">${esc(tr('مؤمَّن عليهم بفئة تختلف عن درجتهم'))}: <b class="num">${gaps.length}</b> · ${gaps.slice(0, 8).map(g => `<span data-nt>${esc(g.name)}</span> (${esc(g.class)} ← ${esc(g.should)})`).join('، ')} ${h2Btn('ifg', 'توحيد الفئات', 'sm')}</div>` : ''}
      ${grades.length ? `<form id="ifc" class="fg">${grades.map(g => field(g.code + ' · ' + ((en && g.name_en) || g.name), inp('g_' + g.id, g.ins_class || '', 'maxlength="10" dir="ltr"'))).join('')}<div class="wide"><button class="btn pri">${esc(tr('حفظ'))}</button></div></form><p class="small muted">${esc(tr('عند إضافة مؤمَّن عليه بلا فئة تؤخذ فئة درجة الموظف تلقائيا، ولأفراد عائلته أيضا.'))}</p>` : `<div class="muted">${esc(tr('أضف الدرجات الوظيفية أولا'))} <a href="#/grades">${esc(tr('الدرجات الوظيفية'))}</a></div>`}</div>`;
  $('#iff', page).onsubmit = ev => { ev.preventDefault(); const f = formData(ev.target); location.hash = '#/insfile?f=' + f.f + '&t=' + f.t; };
  if ($('#ifc', page)) $('#ifc', page).onsubmit = async ev => { ev.preventDefault(); const f = formData(ev.target); try { await db.rpc('grade_ins_class_set', { p_company: S.cid, p_map: Object.fromEntries(grades.map(g => [g.id, f['g_' + g.id] || ''])) }); toast(tr('تم الحفظ')); route(); } catch (e) { toast(e.message); } };
  h2On(page, 'ifg', b => h2Do(b, () => db.rpc('ins_class_apply', { p_company: S.cid }), 'وُحّدت الفئات'));
  h2On(page, 'ift', () => fileTplBox({ title: 'نموذج شركة التأمين', key: 'ins', tpl, fields: H2_INF, guess: h2InfGuess, need: m => m.includes('id_no') || tr('طابق عمود رقم الهوية على الأقل'), done: route }));
  h2On(page, 'ifd', () => { const t = tpl || { headers: Object.keys(H2_INF).filter(k => k).map(k => tr(H2_INF[k])), map: Object.keys(H2_INF).filter(k => k), ext: 'xlsx' }; accessNote('export', { ref: 'insurance', label: tr('ملف التأمين الطبي') }); fileTplDownload(t, rows.map(r => t.map.map(k => val(k, r))), 'insurance-' + from + '-' + to); });
};
