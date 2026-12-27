/* ===== 0334: projects and legal from the «غير موجودة» list (pure rules in pl22pure.js) =====
   Project tabs: «تقويم المشروع», «الالتزامات ونسخ الموازنة», «حجز الموارد», «المطالبات وتمديد المدة», «الاعتمادات الفنية والفحص».
   Pages: #/resbook (booking, availability, capacity), #/rd (R&D ideas and grants), #/myideas (every employee's ideas).
   Legal tabs (legalx.js → LEGAL_TABS2): «فواتير المحامين الخارجيين», «مكتبة المعرفة القانونية». */
const PL_TABS = [['cal', 'تقويم المشروع'], ['commit', 'الالتزامات ونسخ الموازنة'], ['book', 'حجز الموارد'], ['eot', 'المطالبات وتمديد المدة'], ['qa', 'الاعتمادات الفنية والفحص']];
const prjTabsY = () => PL_TABS;
const PL_DOW = ['الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت'];
const plWrite = p => !p.closed_at && p.status !== 'cancelled' && (prjOffice() || (!!S.emp && p.manager_id === S.emp));
const plBadge = (map, cls, k) => `<span class="badge ${cls[k] || ''}">${esc(tr(map[k] || k))}</span>`;
const plTxt = (n, v, rows = 3, max = 2000) => `<textarea name="${n}" rows="${rows}" maxlength="${max}">${esc(v || '')}</textarea>`;
const plDate = (n, v, extra = '') => `<input type="date" name="${n}" value="${esc(v || '')}" ${extra}>`;
const plSel = (n, map, v, empty) => `<select name="${n}">${empty ? `<option value="">${esc(tr(empty))}</option>` : ''}${Object.entries(map).map(([k, t]) => opt(k, tr(t), v)).join('')}</select>`;
const plKpi = (t, v, cls = '') => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num ${cls}">${v}</div></div>`;
const plPrint = (el, title) => printBlock(el, title);
const plDT = ts => ts ? `<span class="num">${esc(saT(ts))}</span>` : '—';

async function prjTabY(tab, body, p) {
  if (tab === 'cal') return plCalTab(body, p);
  if (tab === 'commit') return plCommitTab(body, p);
  if (tab === 'book') return plBookTab(body, p);
  if (tab === 'eot') return plEotTab(body, p);
  if (tab === 'qa') return plQaTab(body, p);
  return false;
}

/* ---------- 1. the project's work calendar ---------- */
async function plCalTab(body, p) {
  const s0 = (p.start_date || today()).slice(0, 7) + '-01', to = p.due_date && p.due_date > s0 ? p.due_date : PLC.addD(s0, 120);
  const c = await db.rpc('project_cal', { p_project: p.id, p_from: s0, p_to: to });
  const cal = { days: c.days || [], off: c.off || [], on: c.on || [] }, w = plWrite(p);
  const mk = {}; (c.marks || []).forEach(m => mk[m.day] = m); const hol = {}; (c.holidays || []).forEach(h => hol[h.day] = h.name);
  const wd = p.start_date && p.due_date ? PLC.workdays(p.start_date, p.due_date, cal) : null;
  const months = []; for (let m = today().slice(0, 7) + '-01', i = 0; i < 3; i++) { months.push(m); const d = new Date(m + 'T12:00:00Z'); d.setUTCMonth(d.getUTCMonth() + 1); m = d.toISOString().slice(0, 10); }
  const grid = m => { const first = new Date(m + 'T12:00:00Z'), pad = first.getUTCDay(), cells = [];
    for (let i = 0; i < pad; i++) cells.push('<div></div>');
    for (let d = m; d.slice(0, 7) === m.slice(0, 7); d = PLC.addD(d, 1)) {
      const work = PLC.isWork(d, cal), k = mk[d] ? mk[d].kind : '', why = (mk[d] && mk[d].note) || hol[d] || '';
      cells.push(`<div title="${esc(why)}" style="padding:4px;border-radius:6px;text-align:center;font-size:12px;background:${k === 'work' ? '#e3f1e6' : !work ? '#f6e1e1' : 'transparent'};border:1px solid var(--line)"><span class="num">${+d.slice(8)}</span>${hol[d] ? '•' : ''}</div>`);
    }
    return `<div class="card" style="min-width:230px;flex:1"><b class="num">${m.slice(0, 7)}</b><div style="display:grid;grid-template-columns:repeat(7,1fr);gap:3px;margin-top:6px">${PL_DOW.map(n => `<div class="small muted" style="text-align:center">${esc(tr(n).slice(0, 2))}</div>`).join('')}${cells.join('')}</div></div>`; };
  body.innerHTML = `<div class="grid" style="margin-bottom:12px">${plKpi('أيام العمل في الأسبوع', cal.days.length ? cal.days.length : esc(tr('كل الأيام')))}${plKpi('أيام العمل من البداية إلى التسليم', wd == null ? '—' : wd)}${plKpi('أيام توقف خاصة بالمشروع', (c.marks || []).filter(x => x.kind === 'off').length)}${plKpi('أيام عمل إضافية', cal.on.length)}</div>
    <div id="plcal"><div class="row" style="gap:10px;flex-wrap:wrap;align-items:flex-start">${months.map(grid).join('')}</div>
      <p class="small muted">${esc(tr('الأحمر يوم لا عمل فيه (عطلة الأسبوع للمشروع أو عطلة رسمية أو توقف للموقع)، والأخضر يوم عمل إضافي. أيام العمل في الأسبوع من «تعديل» المشروع؛ بدونها يُحسب الجدول بالأيام التقويمية.'))}</p>
      <div class="card"><h2>${esc(tr('أيام المشروع الخاصة'))}</h2>${tbl([{ t: 'اليوم', h: m => fdate(m.day) }, { t: 'النوع', h: m => esc(tr(m.kind === 'off' ? 'توقف' : 'عمل إضافي')) }, { t: 'ملاحظة', h: m => `<span data-nt>${esc(m.note || '')}</span>` }], c.marks || [], { page: false, search: false, empty: 'لا توجد أيام خاصة' })}</div>
      <div class="card"><h2>${esc(tr('ورديات الموقع'))}</h2>${tbl([{ t: 'الوردية', h: s => `<span data-nt>${esc(s.name)}</span>` + (s.active ? '' : ` <span class="badge">${esc(tr('موقوفة'))}</span>`) }, { t: 'من', h: s => `<span class="num">${esc(String(s.start_time).slice(0, 5))}</span>` }, { t: 'إلى', h: s => `<span class="num">${esc(String(s.end_time).slice(0, 5))}</span>` },
        { t: 'الأيام', h: s => (s.days || []).map(i => esc(tr(PL_DOW[i]))).join('، ') }, { t: 'عدد الطاقم', r: 1, h: s => s.crew || '—' }], c.shifts || [], { onRow: w, page: false, search: false, empty: 'لا توجد ورديات' })}</div></div>
    <div class="row" style="gap:6px;flex-wrap:wrap">${w ? `<button type="button" class="btn pri" id="plcd">${esc(tr('تحديد أيام'))}</button><button type="button" class="btn" id="plcs">${esc(tr('+ وردية'))}</button>` : ''}<button type="button" class="btn" id="plcp">${esc(tr('طباعة'))}</button></div>`;
  const shift = s => modal(s ? uN(s.name) : tr('وردية موقع'), `<div class="fg">${field('الاسم', inp('name', s ? s.name : '', 'required maxlength="80"'))}${field('عدد الطاقم', inp('crew', s ? s.crew || '' : '', 'type="number" min="1"'))}
      ${field('من', `<input type="time" name="st" required value="${esc(s ? String(s.start_time).slice(0, 5) : '07:00')}">`)}${field('إلى', `<input type="time" name="et" required value="${esc(s ? String(s.end_time).slice(0, 5) : '15:00')}">`)}
      <div class="wide row small" style="gap:8px;flex-wrap:wrap">${PL_DOW.map((n, i) => `<label class="row" style="gap:4px"><input type="checkbox" name="d${i}" style="width:auto"${(s ? s.days : cal.days.length ? cal.days : [0, 1, 2, 3, 4]).includes(i) ? ' checked' : ''}> ${esc(tr(n))}</label>`).join('')}</div>
      ${field('ملاحظة', inp('note', s ? s.note || '' : '', 'maxlength="300"'), 'wide')}${s ? field('الحالة', `<select name="active">${opt('true', tr('مستخدمة'), String(s.active))}${opt('false', tr('موقوفة'), String(s.active))}</select>`) : ''}</div>`,
    { onOk: async f => { await db.rpc('project_shift_save', { p_project: p.id, p: { id: s ? s.id : null, name: f.name, crew: f.crew, start_time: f.st, end_time: f.et, note: f.note, active: s ? f.active === 'true' : true, days: PL_DOW.map((x, i) => f['d' + i] ? i : -1).filter(i => i >= 0) } }); toast(tr('تم الحفظ')); route(); } });
  if ($('#plcd', body)) $('#plcd', body).onclick = () => modal(tr('تحديد أيام'), `<div class="fg">${field('من', plDate('f', today(), 'required'))}${field('إلى', plDate('t', today(), 'required'))}
      ${field('النوع', `<select name="k">${opt('off', tr('توقف (لا عمل)'))}${opt('work', tr('عمل إضافي (ولو كان عطلة)'))}${opt('normal', tr('حسب أيام المشروع المعتادة'))}</select>`)}${field('ملاحظة', inp('n', '', 'maxlength="200"'), 'wide')}</div>`,
    { onOk: async f => { const n = await db.rpc('project_cal_set', { p_project: p.id, p_from: f.f, p_to: f.t, p_kind: f.k, p_note: f.n }); toast(tr('تم') + ' · ' + n); route(); } });
  if ($('#plcs', body)) $('#plcs', body).onclick = () => shift(null);
  if (w) bindRows(body, c.shifts || [], shift);
  $('#plcp', body).onclick = () => plPrint($('#plcal', body), tr('تقويم المشروع') + ' ' + p.no);
}

/* ---------- 2. commitments and budget versions ---------- */
async function plCommitTab(body, p) {
  const [x, vs] = await Promise.all([db.rpc('project_commitments', { p_project: p.id }), db.get('project_budget_versions', { project_id: 'eq.' + p.id, order: 'version' })]);
  const avail = n0(x.budget) - n0(x.actual) - n0(x.committed);
  body.innerHTML = `<div id="plcm"><div class="grid" style="margin-bottom:12px">${plKpi('الموازنة', money(x.budget))}${plKpi('الفعلي من الدفاتر', money(x.actual))}${plKpi('الالتزامات المفتوحة', money(x.committed))}${plKpi('المتاح بعد الالتزامات', money(avail), avail < 0 ? 'bad' : 'ok')}</div>
    ${n0(x.pending) ? `<div class="note">${esc(tr('أوامر شراء بانتظار الاعتماد (لا تُحسب حتى تُعتمد)'))}: <b class="num">${money(x.pending)}</b></div>` : ''}
    <div class="card"><h2>${esc(tr('حسب نوع التكلفة'))}</h2>${tbl([{ t: 'نوع التكلفة', h: r => esc(tr(COST_T[r.type] || r.type)) }, { t: 'الموازنة', r: 1, h: r => money(r.budget) }, { t: 'الفعلي', r: 1, h: r => money(r.actual) }, { t: 'الالتزامات', r: 1, h: r => money(r.committed) },
      { t: 'المتاح', r: 1, h: r => { const a = n0(r.budget) - n0(r.actual) - n0(r.committed); return `<span class="num ${a < 0 ? 'bad' : ''}">${money(a)}</span>`; } }], x.types || [], { page: false, search: false, empty: 'لا توجد موازنة ولا التزامات' })}
      <p class="small muted">${esc(tr('الالتزامات = أوامر الشراء المفتوحة على مركز تكلفة المشروع (الكمية المطلوبة ناقص المفوترة × السعر، قبل الضريبة) + قيمة عقود الباطن ناقص ما اعتُمد من مستخلصاتها. تنقص عند وصول فاتورة المورد أو اعتماد المستخلص فتنتقل إلى الفعلي.'))}</p></div>
    <div class="card"><h2>${esc(tr('أوامر الشراء المفتوحة'))}</h2>${tbl([{ t: 'الرقم', h: o => `<span class="num">${esc(o.no)}</span>` + (o.pending ? ` <span class="badge wait">${esc(tr('بانتظار الاعتماد'))}</span>` : '') }, { t: 'التاريخ', h: o => fdate(o.date) }, { t: 'المورد', h: o => esc(uT(o.party) || '') }, { t: 'المتبقي', r: 1, h: o => money(o.amount) }], x.orders || [], { page: false, search: false, empty: 'لا توجد أوامر شراء مفتوحة' })}</div>
    <div class="card"><h2>${esc(tr('عقود الباطن'))}</h2>${tbl([{ t: 'الرقم', h: s => `<span class="num">${esc(s.no)}</span>` }, { t: 'المقاول', h: s => esc(uT(s.party) || '') }, { t: 'القيمة', r: 1, h: s => money(s.value) }, { t: 'المعتمد', r: 1, h: s => money(s.certified) }, { t: 'المتبقي', r: 1, h: s => money(s.open) }], x.subs || [], { page: false, search: false, empty: 'لا توجد عقود باطن قائمة' })}</div></div>
    <div class="card" id="plvs"><div class="row" style="justify-content:space-between;align-items:center"><h2>${esc(tr('نسخ الموازنة'))}</h2><a class="btn sm" href="#/projects/${p.id}?t=budget">${esc(tr('تعديل البنود'))}</a></div>
      ${tbl([{ t: 'النسخة', h: v => `<span class="num">${v.version}</span> ${plBadge({ original: 'الأصلية', revised: 'معدلة' }, { original: 'ok' }, v.kind)}` }, { t: 'التاريخ', h: v => fdate(v.created_at) }, { t: 'الإجمالي', r: 1, h: v => money(v.total) },
        { t: 'السبب', h: v => `<span data-nt>${esc(v.reason || '')}</span>` + (v.co_id ? ` <span class="badge">${esc(tr('أمر تغيير'))}</span>` : '') }, { t: 'بواسطة', h: v => esc(v.made_name || '') }], vs, { page: false, search: false, empty: 'لا توجد نسخ بعد' })}
      ${vs.length > 1 ? `<div class="row" style="gap:6px;margin-top:8px;flex-wrap:wrap"><select id="pla" aria-label="${esc(tr('من النسخة'))}" style="max-width:140px">${vs.map(v => opt(v.version, tr('النسخة') + ' ' + v.version, vs[0].version)).join('')}</select>
        <select id="plb" aria-label="${esc(tr('إلى النسخة'))}" style="max-width:140px">${vs.map(v => opt(v.version, tr('النسخة') + ' ' + v.version, vs[vs.length - 1].version)).join('')}</select><button type="button" class="btn sm" id="plcmp">${esc(tr('مقارنة'))}</button></div><div id="pldf"></div>` : ''}
      <p class="small muted">${esc(tr('كل تغيير في موازنة التكلفة يحفظ نسخة: الأصلية، وكل تعديل بسببه، وأمر التغيير المعتمد الذي حركها. لا تُعدَّل نسخة محفوظة.'))}</p></div>
    <button type="button" class="btn" id="plcpr">${esc(tr('طباعة'))}</button>`;
  if ($('#plcmp', body)) $('#plcmp', body).onclick = () => { const a = vs.find(v => String(v.version) === $('#pla', body).value), b = vs.find(v => String(v.version) === $('#plb', body).value);
    const la = a.lines.length ? a.lines : [{ type: 'other', name: tr('الموازنة'), amount: a.total }], lb = b.lines.length ? b.lines : [{ type: 'other', name: tr('الموازنة'), amount: b.total }];
    $('#pldf', body).innerHTML = tbl([{ t: 'البند', h: r => `<span data-nt>${esc(r.name)}</span>` }, { t: 'النوع', h: r => esc(tr(COST_T[r.type] || r.type)) }, { t: 'التغيير', h: r => esc(tr({ added: 'أُضيف', removed: 'حُذف', changed: 'تغيّر' }[r.kind])) },
      { t: 'من', r: 1, h: r => money(r.from) }, { t: 'إلى', r: 1, h: r => money(r.to) }, { t: 'الفرق', r: 1, h: r => `<span class="num ${r.delta < 0 ? 'ok' : 'bad'}">${money(r.delta)}</span>` }], PLB.diff(la, lb), { page: false, search: false, empty: 'لا فرق بين النسختين' }); };
  $('#plcpr', body).onclick = () => plPrint(body, tr('الالتزامات ونسخ الموازنة') + ' ' + p.no);
}

/* ---------- 3. resource booking ---------- */
const BK_ST = { tentative: 'مبدئي', confirmed: 'مثبّت', cancelled: 'ملغى' }, BK_CLS = { tentative: 'wait', confirmed: 'ok' };
async function plBookForm(b, projectId, projects, comps, staff) {
  modal(b ? tr('حجز') : tr('حجز مورد'), `<div class="fg">${projectId ? '' : field('المشروع', `<select name="project" required>${none(b && b.project_id)}${(projects || []).map(x => opt(x.id, x.no + ' · ' + uN(x.name), b && b.project_id)).join('')}</select>`)}
      ${field('الدور', inp('role', b ? b.role || '' : '', 'maxlength="80"'))}${field('المهارة', `<select name="comp">${none(b && b.competency_id)}${comps.map(c => opt(c.id, uN(c.name), b && b.competency_id)).join('')}</select>`)}
      ${field('أدنى مستوى', `<select name="lvl"><option value="">—</option>${[1, 2, 3, 4, 5].map(i => opt(i, String(i), b && b.min_level)).join('')}</select>`)}
      ${staff ? field('الموظف (يحدده مكتب المشاريع)', `<select name="emp">${none(b && b.employee_id, tr('بلا اسم بعد'))}${staff.map(e => opt(e.id, uT(e.full_name) + ' (' + e.emp_no + ')', b && b.employee_id)).join('')}</select>`) : ''}
      ${field('من', plDate('f', b ? b.from_date : today(), 'required'))}${field('إلى', plDate('t', b ? b.to_date : PLC.addD(today(), 30), 'required'))}${field('نسبة التفرغ %', inp('pct', b ? b.pct : 100, 'type="number" min="1" max="100" required'))}
      ${field('ملاحظة', inp('note', b ? b.note || '' : '', 'maxlength="300"'), 'wide')}</div><p class="small muted">${esc(tr('الحجز مبدئي حتى يثبّته مكتب المشاريع، ولا يثبّت طالب الحجز حجزه. لا يُثبَّت حجز يتجاوز به الموظف 100% في أي يوم.'))}</p>`,
  { wide: true, onOk: async f => { const pid = projectId || f.project; if (!pid) throw new Error(tr('اختر المشروع'));
    await db.rpc('booking_save', { p_project: pid, p: { id: b ? b.id : null, role: f.role, competency_id: blank(f.comp), min_level: blank(f.lvl), employee_id: staff ? blank(f.emp) : (b ? b.employee_id : null), from_date: f.f, to_date: f.t, pct: +f.pct, note: f.note } });
    toast(tr('تم الحفظ')); route(); } });
}
function plBookView(b, names, comps, projects, staff) {
  const own = b.requested_by === S.session.user.id, office = prjOffice();
  const d = modal(tr('حجز مورد'), `<p>${plBadge(BK_ST, BK_CLS, b.status)}</p><div class="grid2 small"><div><b>${esc(tr('المشروع'))}</b>: ${esc(uN((projects.find(x => x.id === b.project_id) || {}).name) || '')}</div><div><b>${esc(tr('الموظف'))}</b>: ${esc(names[b.employee_id] || tr('بلا اسم بعد'))}</div>
      <div><b>${esc(tr('الدور'))}</b>: ${esc(b.role || '—')}</div><div><b>${esc(tr('المهارة'))}</b>: ${esc(uN((comps.find(c => c.id === b.competency_id) || {}).name) || '—')}${b.min_level ? ' ≥ ' + b.min_level : ''}</div>
      <div><b>${esc(tr('الفترة'))}</b>: ${fdate(b.from_date)} ← ${fdate(b.to_date)}</div><div><b>${esc(tr('نسبة التفرغ %'))}</b>: <span class="num">${b.pct}</span></div>
      <div><b>${esc(tr('طلبه'))}</b>: ${esc(uT(b.requested_name) || '')}</div>${b.decided_name ? `<div><b>${esc(tr(b.status === 'cancelled' ? 'ألغاه' : 'ثبّته'))}</b>: ${esc(uT(b.decided_name))}</div>` : ''}</div>${b.note ? `<p class="small" data-nt>${esc(b.note)}</p>` : ''}
    <div class="row" style="gap:6px;margin-top:10px">${b.status === 'tentative' ? `<button type="button" class="btn" id="bke">${esc(tr('تعديل'))}</button>` : ''}${b.status === 'tentative' && office && (!own || has('owner')) ? `<button type="button" class="btn pri" id="bkc">${esc(tr('تثبيت'))}</button>` : ''}
      ${b.status !== 'cancelled' ? `<button type="button" class="btn" id="bkx">${esc(tr('إلغاء الحجز'))}</button>` : ''}</div>`, { wide: true });
  if ($('#bke', d)) $('#bke', d).onclick = () => plBookForm(b, b.project_id, projects, comps, staff);
  if ($('#bkc', d)) $('#bkc', d).onclick = () => busy($('#bkc', d), () => db.rpc('booking_act', { p_id: b.id, p_act: 'confirm' }).then(() => { d.close(); toast(tr('تم')); route(); }));
  if ($('#bkx', d)) $('#bkx', d).onclick = () => modal(tr('إلغاء الحجز'), field('السبب', inp('r', '', 'maxlength="300"'), 'wide'), { ok: 'إلغاء الحجز', onOk: async f => { await db.rpc('booking_act', { p_id: b.id, p_act: 'cancel', p_note: f.r }); toast(tr('تم')); route(); } });
}
const bkCols = (names, comps, pj) => [...(pj ? [{ t: 'المشروع', h: b => esc(pj[b.project_id] || '') }] : []), { t: 'الموظف', h: b => esc(names[b.employee_id] || '—') }, { t: 'الدور أو المهارة', h: b => esc([b.role, (comps.find(c => c.id === b.competency_id) || {}).name].filter(Boolean).join(' · ')) },
  { t: 'من', h: b => fdate(b.from_date) }, { t: 'إلى', h: b => fdate(b.to_date) }, { t: '%', r: 1, h: b => `<span class="num">${b.pct}</span>` }, { t: 'الحالة', h: b => plBadge(BK_ST, BK_CLS, b.status) }];
async function plBookData() {
  const [comps, em] = await Promise.all([db.get('competencies', { company_id: 'eq.' + S.cid, order: 'name' }).catch(() => []), prjOffice() ? namesMap().catch(() => ({})) : Promise.resolve({})]);
  const staff = prjOffice() ? Object.values(em).filter(e => !e.end_date || e.end_date >= today()) : null, names = {};
  Object.values(em).forEach(e => names[e.id] = e.full_name);
  return { comps, staff, names };
}
async function plBookTab(body, p) {
  const [rows, x, people] = await Promise.all([db.get('resource_bookings', { project_id: 'eq.' + p.id, order: 'from_date' }), plBookData(), db.rpc('project_people', { p_company: S.cid }).catch(() => [])]);
  (people || []).forEach(e => { if (e.id && !x.names[e.id]) x.names[e.id] = e.full_name || e.name; });
  const projects = [{ id: p.id, no: p.no, name: p.name }];
  body.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between;align-items:center"><h2>${esc(tr('حجز الموارد'))}</h2><div class="row" style="gap:6px">${prjOffice() ? `<a class="btn sm" href="#/resbook">${esc(tr('حجز الموارد والسعة'))}</a>` : ''}${plWrite(p) ? `<button type="button" class="btn sm pri" id="bkn">${esc(tr('+ حجز'))}</button>` : ''}</div></div>
    ${tbl(bkCols(x.names, x.comps, null), rows, { onRow: true, page: false, empty: 'لا توجد حجوزات لهذا المشروع' })}
    <p class="small muted">${esc(tr('اطلب المورد بالدور أو المهارة والفترة ونسبة التفرغ؛ يختار مكتب المشاريع الموظف المتاح ويثبّت الحجز. الإشغال في «إشغال الفريق» يجمع الحجوزات المثبّتة ونسب أعضاء فرق المشاريع.'))}</p></div>`;
  if ($('#bkn', body)) $('#bkn', body).onclick = () => plBookForm(null, p.id, projects, x.comps, x.staff);
  bindRows(body, rows, b => plBookView(b, x.names, x.comps, projects, x.staff));
}
VIEWS['#/resbook'] = async (page, arg, q) => {
  if (!prjOffice()) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const tab = (q && q.get('t')) || 'list';
  const [x, projects] = await Promise.all([plBookData(), db.rpc('proj_pick', { p_company: S.cid }).catch(() => [])]);
  const pj = {}; projects.forEach(p => pj[p.id] = p.no + ' · ' + p.name);
  page.innerHTML = `<div class="head"><div><a href="#/resources" class="small back">${esc(tr('إشغال الفريق'))}</a><h1>${esc(tr('حجز الموارد والسعة'))}</h1><div class="muted">${esc(tr('حجز مبدئي ونهائي للموظفين على المشاريع حسب الدور والمهارة، والبحث عن موظف متاح، وتخطيط السعة لأسابيع قادمة.'))}</div></div>
      <button class="btn pri" id="bkn">${esc(tr('+ حجز'))}</button></div>
    <div class="seg" style="margin-bottom:12px">${[['list', 'الحجوزات'], ['find', 'البحث عن موظف متاح'], ['cap', 'تخطيط السعة']].map(([k, t]) => `<a class="${tab === k ? 'on' : ''}" href="#/resbook?t=${k}">${esc(tr(t))}</a>`).join('')}</div><div id="bkb"></div>`;
  $('#bkn', page).onclick = () => plBookForm(null, null, projects, x.comps, x.staff);
  const box = $('#bkb', page);
  if (tab === 'list') {
    const rows = await db.get('resource_bookings', { company_id: 'eq.' + S.cid, status: 'neq.cancelled', order: 'from_date.desc' });
    const wait = rows.filter(b => b.status === 'tentative');
    box.innerHTML = `${wait.length ? `<div class="note">${esc(tr('حجوزات مبدئية بانتظار التثبيت'))}: <b class="num">${wait.length}</b></div>` : ''}<div class="card">${tbl(bkCols(x.names, x.comps, pj), rows, { onRow: true, empty: 'لا توجد حجوزات' })}</div>`;
    bindRows(box, rows, b => plBookView(b, x.names, x.comps, projects, x.staff));
  } else if (tab === 'find') {
    const f0 = (q && q.get('f')) || today(), t0 = (q && q.get('to')) || PLC.addD(today(), 30), c0 = (q && q.get('c')) || '', l0 = (q && q.get('l')) || '', p0 = (q && q.get('p')) || '100', s0 = (q && q.get('s')) || '';
    box.innerHTML = `<form id="bkf" class="card fg">${field('من', plDate('f', f0, 'required'))}${field('إلى', plDate('to', t0, 'required'))}${field('المهارة', `<select name="c">${none(c0)}${x.comps.map(c => opt(c.id, uN(c.name), c0)).join('')}</select>`)}
        ${field('أدنى مستوى', `<select name="l"><option value="">—</option>${[1, 2, 3, 4, 5].map(i => opt(i, String(i), l0)).join('')}</select>`)}${field('نسبة التفرغ المطلوبة %', inp('p', p0, 'type="number" min="1" max="100"'))}${field('الاسم أو المسمى', inp('s', s0, 'maxlength="60"'))}
        <div class="wide"><button class="btn pri">${esc(tr('بحث'))}</button></div></form><div class="card" id="bkr"></div>`;
    $('#bkf', box).onsubmit = e => { e.preventDefault(); const f = formData(e.target); location.hash = '#/resbook?t=find&f=' + f.f + '&to=' + f.to + '&c=' + encodeURIComponent(f.c || '') + '&l=' + (f.l || '') + '&p=' + (f.p || '') + '&s=' + encodeURIComponent(f.s || ''); };
    if (q && q.get('f')) {
      const r = await db.rpc('resource_find', { p_company: S.cid, p: { from: f0, to: t0, competency_id: c0 || null, min_level: l0 || null, pct: +p0 || 100, q: s0 } });
      $('#bkr', box).innerHTML = tbl([{ t: 'الموظف', h: e => esc(uN(e.name)) + ` <span class="num small muted">${esc(e.no)}</span>` }, { t: 'المسمى', h: e => esc(uT(e.title) || '') }, ...(c0 ? [{ t: 'المستوى', r: 1, h: e => e.level || '—' }] : []),
        { t: 'المحجوز %', r: 1, h: e => `<span class="num">${e.load}</span>` }, { t: 'المتاح %', r: 1, h: e => `<span class="num ${e.fits ? 'ok' : 'bad'}">${e.free}</span>` }, { t: 'مبدئي %', r: 1, h: e => e.tentative ? `<span class="num">${e.tentative}</span>` : '—' },
        { t: 'أيام إجازة في الفترة', r: 1, h: e => e.leave_days ? `<span class="badge wait num">${e.leave_days}</span>` : '—' }], r, { empty: 'لا يوجد موظف بهذه الشروط' }) +
        `<p class="small muted">${esc(tr('المحجوز = أعلى إشغال في أي يوم من الفترة (الحجوزات المثبّتة ونسب أعضاء فرق المشاريع النشطة). الإجازات المعتمدة والمعلقة تظهر بعددها فقط.'))}</p>`;
    }
  } else {
    const w = +((q && q.get('w')) || 8), r = await db.rpc('resource_capacity', { p_company: S.cid, p_from: today(), p_weeks: w });
    box.innerHTML = `<div class="card" id="bkcap"><h2>${esc(tr('الطلب على المهارات والأدوار مقابل المتاح'))}</h2><div style="overflow:auto"><table class="tbl"><thead><tr><th>${esc(tr('المهارة أو الدور'))}</th><th>${esc(tr('من يملكها'))}</th>${r.weeks.map(x => `<th class="num">${esc(x.slice(5))}</th>`).join('')}</tr></thead>
      <tbody>${(r.rows || []).map(row => `<tr><td>${esc(uN(row.name))}</td><td class="num">${row.supply == null ? '—' : row.supply}</td>${row.cells.map(c => { const tot = n0(c.confirmed) + n0(c.tentative), over = row.supply != null && tot > row.supply;
        return `<td class="num ${over ? 'bad' : ''}" title="${esc(tr('مثبّت'))} ${c.confirmed} · ${esc(tr('مبدئي'))} ${c.tentative}">${tot ? tot : '·'}</td>`; }).join('')}</tr>`).join('') || `<tr><td colspan="${r.weeks.length + 2}" class="muted">${esc(tr('لا توجد حجوزات بمهارة أو دور في هذه الأسابيع'))}</td></tr>`}</tbody></table></div>
      <p class="small muted">${esc(tr('كل خلية = عدد الموظفين بدوام كامل المطلوبين في الأسبوع (المثبّت + المبدئي). الأحمر طلب يتجاوز عدد من يملك المهارة.'))}</p></div>
      <div class="row" style="gap:6px"><a class="btn" href="#/resbook?t=cap&w=${w === 8 ? 16 : 8}">${esc(tr(w === 8 ? '16 أسبوعا' : '8 أسابيع'))}</a><button type="button" class="btn" id="bkcp">${esc(tr('طباعة'))}</button></div>`;
    $('#bkcp', box).onclick = () => plPrint($('#bkcap', box), tr('تخطيط السعة'));
  }
};

/* ---------- 4. extension-of-time and cost claims ---------- */
const EOT_ST = { draft: 'مسودة', notified: 'أُرسل الإشعار', submitted: 'مقدمة', approved: 'مقبولة', partial: 'مقبولة جزئيا', rejected: 'مرفوضة', withdrawn: 'مسحوبة' };
const EOT_CLS = { notified: 'wait', submitted: 'wait', approved: 'ok', partial: 'ok', rejected: 'bad' };
const EOT_KIND = { time: 'تمديد مدة', cost: 'تعويض مالي', both: 'تمديد وتعويض' };
const EOT_CAUSE = { client: 'من المالك', consultant: 'من الاستشاري', design_change: 'تغيير في التصميم', late_access: 'تأخر تسليم الموقع', late_payment: 'تأخر الدفعات', late_approval: 'تأخر الاعتمادات', force_majeure: 'قوة قاهرة', authority: 'جهة حكومية', other: 'أخرى' };
const EOT_EV = { notice: 'إشعار', letter: 'خطاب', response: 'رد', evidence: 'دليل', meeting: 'اجتماع', note: 'ملاحظة' };
async function plEotTab(body, p) {
  const [rows, docs] = await Promise.all([db.get('project_eot_claims', { project_id: 'eq.' + p.id, order: 'created_at.desc' }), db.get('project_docs', { project_id: 'eq.' + p.id, select: 'id,title,rev', order: 'created_at.desc' }).catch(() => [])]);
  const w = plWrite(p), nl = c => PLC.noticeLate(c, today());
  body.innerHTML = `<div class="grid" style="margin-bottom:12px">${plKpi('الأيام المطالب بها', rows.filter(c => !['withdrawn', 'rejected'].includes(c.status)).reduce((s, c) => s + c.days_claimed, 0))}${plKpi('الأيام الممنوحة', rows.reduce((s, c) => s + n0(c.days_granted), 0))}
      ${plKpi('المبالغ المطالب بها', money(rows.filter(c => !['withdrawn', 'rejected'].includes(c.status)).reduce((s, c) => s + n0(c.amount_claimed), 0)))}${plKpi('المبالغ الممنوحة', money(rows.reduce((s, c) => s + n0(c.amount_granted), 0)))}</div>
    <div class="card" id="pleot"><div class="row" style="justify-content:space-between;align-items:center"><h2>${esc(tr('المطالبات وتمديد المدة'))}</h2>${w ? `<button type="button" class="btn sm pri" id="eotn">${esc(tr('+ مطالبة'))}</button>` : ''}</div>
      ${tbl([{ t: 'الرقم', h: c => `<span class="num">${esc(c.no)}</span>` }, { t: 'الموضوع', h: c => `<span data-nt>${esc(c.title)}</span>` }, { t: 'النوع', h: c => esc(tr(EOT_KIND[c.kind])) }, { t: 'السبب', h: c => esc(tr(EOT_CAUSE[c.cause])) },
        { t: 'أيام', r: 1, h: c => `<span class="num">${c.days_claimed}${c.days_granted != null ? ' / ' + c.days_granted : ''}</span>` }, { t: 'المبلغ', r: 1, h: c => money(c.amount_claimed) },
        { t: 'الإشعار', h: c => { const x = nl(c); return x ? (x.late ? `<span class="badge bad">${esc(tr(x.sent ? 'متأخر عن مدة العقد' : 'لم يُرسل وتجاوز المدة'))}</span>` : x.sent ? `<span class="badge ok">${esc(tr('في المدة'))}</span>` : `<span class="small">${esc(tr('قبل'))} ${fdate(x.due)}</span>`) : '—'; } },
        { t: 'الحالة', h: c => plBadge(EOT_ST, EOT_CLS, c.status) }], rows, { onRow: true, page: false, empty: 'لا توجد مطالبات' })}
      <p class="small muted">${esc(tr('مدة الإشعار وشروط المطالبة من عقد المشروع: يدخلها الفريق ولا يحدد وعد مدة نظامية. القرار يُسجَّل كما ورد من المالك أو الاستشاري، والتمديد الممنوح يصبح أمر تغيير يعتمده العميل.'))}</p></div>`;
  const form = c => modal(c ? c.no : tr('مطالبة جديدة'), `<div class="fg">${field('الموضوع', inp('title', c ? c.title : '', 'required maxlength="200"'), 'wide')}${field('النوع', plSel('kind', EOT_KIND, c ? c.kind : 'time'))}${field('السبب', plSel('cause', EOT_CAUSE, c ? c.cause : 'client'))}
      ${field('بداية الحدث', plDate('event_from', c ? c.event_from : '', 'required'))}${field('نهاية الحدث', plDate('event_to', c ? c.event_to : ''))}${field('تاريخ العلم بالحدث', plDate('aware_on', c ? c.aware_on : '', 'required'))}${field('مدة الإشعار في العقد (أيام)', inp('notice_days', c ? c.notice_days || '' : '', 'type="number" min="1" max="365"'))}
      ${field('الأيام المطالب بها', inp('days_claimed', c ? c.days_claimed : 0, 'type="number" min="0" max="3650"'))}${field('المبلغ المطالب به', inp('amount_claimed', c ? c.amount_claimed : 0, 'type="number" min="0" step="0.01"'))}
      ${field('سند المطالبة في العقد', inp('basis', c ? c.basis || '' : '', 'maxlength="300"'), 'wide')}${field('الوصف', plTxt('description', c ? c.description : '', 4, 4000), 'wide')}</div>`,
    { wide: true, onOk: async f => { await db.rpc('eot_save', { p_project: p.id, p: Object.assign({ id: c ? c.id : null }, f) }); toast(tr('تم الحفظ')); route(); } });
  if ($('#eotn', body)) $('#eotn', body).onclick = () => form(null);
  bindRows(body, rows, async c => {
    const ev = await db.get('project_eot_events', { claim_id: 'eq.' + c.id, order: 'at' }), x = nl(c);
    const d = modal(c.no + ' · ' + uT(c.title), `<div id="eotv"><p>${plBadge(EOT_ST, EOT_CLS, c.status)} ${esc(tr(EOT_KIND[c.kind]))} · ${esc(tr(EOT_CAUSE[c.cause]))}</p>
        <div class="grid2 small"><div><b>${esc(tr('المشروع'))}</b>: ${esc(p.no + ' · ' + uN(p.name))}</div><div><b>${esc(tr('الحدث'))}</b>: ${fdate(c.event_from)}${c.event_to ? ' ← ' + fdate(c.event_to) : ''}</div>
          <div><b>${esc(tr('تاريخ العلم بالحدث'))}</b>: ${fdate(c.aware_on)}</div><div><b>${esc(tr('الإشعار'))}</b>: ${c.notice_on ? fdate(c.notice_on) : '—'}${x && x.late ? ` <span class="badge bad">${esc(tr('متأخر عن مدة العقد'))}</span>` : ''}</div>
          <div><b>${esc(tr('المطالب به'))}</b>: ${esc(arCount(c.days_claimed, 'يوم'))} · ${money(c.amount_claimed)}</div>${c.days_granted != null ? `<div><b>${esc(tr('الممنوح'))}</b>: ${esc(arCount(c.days_granted, 'يوم'))} · ${money(c.amount_granted)}${c.decision_ref ? ' · ' + esc(c.decision_ref) : ''}</div>` : ''}
          ${c.basis ? `<div class="wide"><b>${esc(tr('سند المطالبة في العقد'))}</b>: <span data-nt>${esc(c.basis)}</span></div>` : ''}</div>${c.description ? `<p class="small" data-nt>${esc(c.description)}</p>` : ''}${c.decision_note ? `<p class="small muted" data-nt>${esc(c.decision_note)}</p>` : ''}
        <h3>${esc(tr('السجل والأدلة'))}</h3>${tbl([{ t: 'التاريخ', h: e => fdate(e.at) }, { t: 'النوع', h: e => esc(tr(EOT_EV[e.kind])) }, { t: 'البيان', h: e => `<span data-nt>${esc(e.note)}</span>` + (e.doc_id ? ` <span class="badge">${esc(uT((docs.find(x => x.id === e.doc_id) || {}).title) || tr('مستند'))}</span>` : '') }, { t: 'بواسطة', h: e => esc(uT(e.by_name) || '') }], ev, { page: false, search: false, empty: 'لا يوجد سجل بعد' })}</div>
      <div class="row" style="gap:6px;flex-wrap:wrap;margin-top:10px">${w && ['draft', 'notified'].includes(c.status) ? `<button type="button" class="btn" id="eote">${esc(tr('تعديل'))}</button>` : ''}${w ? `<button type="button" class="btn" id="eota">${esc(tr('+ سجل أو دليل'))}</button>` : ''}
        ${w && c.status === 'draft' ? `<button type="button" class="btn" data-ea="notify">${esc(tr('تسجيل الإشعار'))}</button>` : ''}${w && ['draft', 'notified'].includes(c.status) ? `<button type="button" class="btn pri" data-ea="submit">${esc(tr('تقديم المطالبة'))}</button>` : ''}
        ${w && c.status === 'submitted' ? `<button type="button" class="btn pri" id="eotd">${esc(tr('تسجيل القرار'))}</button>` : ''}${w && ['approved', 'partial'].includes(c.status) && !c.co_id ? `<button type="button" class="btn pri" data-ea="to_co">${esc(tr('إنشاء أمر تغيير'))}</button>` : ''}
        ${c.co_id ? `<a class="btn" href="#/projects/${p.id}?t=changes">${esc(tr('أمر التغيير'))}</a>` : ''}${w && !['approved', 'partial', 'rejected', 'withdrawn'].includes(c.status) ? `<button type="button" class="btn" data-ea="withdraw">${esc(tr('سحب'))}</button>` : ''}
        <button type="button" class="btn" id="eotp">${esc(tr('طباعة'))}</button></div>`, { wide: true });
    const act = (a, x2) => db.rpc('eot_act', { p_id: c.id, p_act: a, p: x2 || {} }).then(() => { d.close(); toast(tr('تم')); route(); }).catch(e => toast(e.message));
    $$('[data-ea]', d).forEach(b => b.onclick = () => b.dataset.ea === 'notify' ? modal(tr('تسجيل الإشعار'), `<div class="fg">${field('تاريخ الإشعار', plDate('on', today(), 'required'))}${field('رقم الخطاب أو البيان', inp('note', '', 'maxlength="500"'), 'wide')}</div>`, { onOk: async f => { await db.rpc('eot_act', { p_id: c.id, p_act: 'notify', p: f }); toast(tr('تم')); route(); } })
      : b.dataset.ea === 'withdraw' ? modal(tr('سحب المطالبة'), field('السبب', inp('note', '', 'maxlength="500"'), 'wide'), { ok: 'سحب', onOk: async f => { await db.rpc('eot_act', { p_id: c.id, p_act: 'withdraw', p: f }); toast(tr('تم')); route(); } })
      : busy(b, () => act(b.dataset.ea)));
    if ($('#eote', d)) $('#eote', d).onclick = () => form(c);
    if ($('#eota', d)) $('#eota', d).onclick = () => modal(tr('+ سجل أو دليل'), `<div class="fg">${field('التاريخ', plDate('at', today(), 'required'))}${field('النوع', plSel('kind', EOT_EV, 'evidence'))}${field('البيان', plTxt('note', '', 3, 2000), 'wide')}
        ${field('مستند من مستندات المشروع', `<select name="doc_id"><option value="">—</option>${docs.map(x => opt(x.id, uT(x.title) + (x.rev ? ' · ' + x.rev : ''))).join('')}</select>`, 'wide')}</div>`, { onOk: async f => { await db.rpc('eot_event_add', { p_claim: c.id, p: f }); toast(tr('تم الحفظ')); route(); } });
    if ($('#eotd', d)) $('#eotd', d).onclick = () => modal(tr('تسجيل القرار'), `<div class="fg">${field('الأيام الممنوحة', inp('days', 0, `type="number" min="0" max="${c.days_claimed}"`))}${field('المبلغ الممنوح', inp('amount', 0, `type="number" min="0" step="0.01" max="${c.amount_claimed}"`))}
        ${field('تاريخ القرار', plDate('on', today(), 'required'))}${field('مرجع القرار', inp('ref', '', 'maxlength="120"'))}${field('ملاحظات', plTxt('note', '', 3, 2000), 'wide')}</div><p class="small muted">${esc(tr('صفر أيام وصفر مبلغ = رفض. أقل من المطالب به = قبول جزئي.'))}</p>`,
      { onOk: async f => { await db.rpc('eot_act', { p_id: c.id, p_act: 'decide', p: f }); toast(tr('تم')); route(); } });
    $('#eotp', d).onclick = () => plPrint($('#eotv', d), tr('مطالبة') + ' ' + c.no);
  });
}

/* ---------- 5. submittals, inspection and test plans, inspection requests ---------- */
const SBM_ST = { draft: 'مسودة', submitted: 'مقدم للاستشاري', approved: 'معتمد', approved_noted: 'معتمد بملاحظات', revise: 'يُعدَّل ويُعاد تقديمه', rejected: 'مرفوض', superseded: 'استُبدل بمراجعة أحدث' };
const SUB_CLS = { submitted: 'wait', approved: 'ok', approved_noted: 'ok', revise: 'bad', rejected: 'bad' };
const SUB_KIND = { shop_drawing: 'مخطط تنفيذي', material: 'اعتماد مادة', method: 'طريقة تنفيذ', sample: 'عينة', calc: 'حسابات', other: 'أخرى' };
const ITP_PT = { hold: 'نقطة توقف', witness: 'نقطة شهود', review: 'مراجعة مستندات' };
const IR_ST = { requested: 'مطلوب', passed: 'مقبول', passed_noted: 'مقبول بملاحظات', failed: 'غير مقبول', cancelled: 'ملغى' };
const IR_CLS = { requested: 'wait', passed: 'ok', passed_noted: 'ok', failed: 'bad' };
async function plQaTab(body, p) {
  const [subs, itps, irs, docs] = await Promise.all([db.get('project_submittals', { project_id: 'eq.' + p.id, order: 'no,rev' }), db.get('project_itps', { project_id: 'eq.' + p.id, order: 'created_at' }),
    db.get('project_inspections', { project_id: 'eq.' + p.id, order: 'requested_for.desc' }), db.get('project_docs', { project_id: 'eq.' + p.id, select: 'id,title,rev', order: 'created_at.desc' }).catch(() => [])]);
  const w = plWrite(p), cur = subs.filter(s => s.status !== 'superseded'), late = cur.filter(s => s.status === 'submitted' && s.due_on && s.due_on < today());
  const holds = irs.filter(r => r.point === 'hold' && r.status === 'failed' && !irs.some(x => x.reinspect_of === r.id && ['passed', 'passed_noted'].includes(x.status)));
  body.innerHTML = `<div class="grid" style="margin-bottom:12px">${plKpi('بانتظار رد الاستشاري', cur.filter(s => s.status === 'submitted').length)}${plKpi('تجاوزت موعد الرد', late.length, late.length ? 'bad' : '')}${plKpi('تُعدَّل وتُعاد', cur.filter(s => s.status === 'revise' || s.status === 'rejected').length)}${plKpi('طلبات فحص مفتوحة', irs.filter(r => r.status === 'requested').length)}</div>
    ${holds.length ? `<div class="note">${esc(tr('نقاط توقف لم تُقبل بعد: لا يستمر العمل بعدها حتى يُقبل الفحص'))}: <b class="num">${holds.length}</b></div>` : ''}
    <div class="card" id="plsub"><div class="row" style="justify-content:space-between;align-items:center"><h2>${esc(tr('سجل الاعتمادات الفنية'))}</h2><div class="row" style="gap:6px"><button type="button" class="btn sm" id="sbp">${esc(tr('طباعة السجل'))}</button>${w ? `<button type="button" class="btn sm pri" id="sbn">${esc(tr('+ اعتماد'))}</button>` : ''}</div></div>
      ${tbl([{ t: 'الرقم', h: s => `<span class="num">${esc(s.no)} R${s.rev}</span>` }, { t: 'الموضوع', h: s => `<span data-nt>${esc(s.title)}</span>` }, { t: 'النوع', h: s => esc(tr(SUB_KIND[s.kind])) }, { t: 'البند في المواصفات', h: s => `<span class="num">${esc(s.spec_ref || '')}</span>` },
        { t: 'قُدم', h: s => fdate(s.submitted_on) }, { t: 'موعد الرد', h: s => s.due_on ? fdate(s.due_on) + (s.status === 'submitted' && s.due_on < today() ? ` <span class="badge bad">${esc(tr('متأخر'))}</span>` : '') : '—' }, { t: 'الحالة', h: s => plBadge(SBM_ST, SUB_CLS, s.status) }],
        subs, { onRow: true, empty: 'لا توجد اعتمادات فنية' })}
      <p class="small muted">${esc(tr('مسودة ← مقدم للاستشاري ← معتمد، أو معتمد بملاحظات، أو يُعدَّل ويُعاد تقديمه، أو مرفوض. إعادة التقديم مراجعة جديدة بالرقم نفسه، والسابقة تبقى في السجل.'))}</p></div>
    <div class="card" id="plitp"><div class="row" style="justify-content:space-between;align-items:center"><h2>${esc(tr('خطط الفحص والاختبار'))}</h2>${w ? `<button type="button" class="btn sm pri" id="itn">${esc(tr('+ خطة'))}</button>` : ''}</div>
      ${tbl([{ t: 'الخطة', h: t => `<span data-nt>${esc(t.title)}</span>` }, { t: 'العمل', h: t => `<span data-nt>${esc(t.activity || '')}</span>` }, { t: 'نقاط الفحص', r: 1, h: t => (t.points || []).length }, { t: 'الحالة', h: t => plBadge({ draft: 'مسودة', approved: 'معتمدة', retired: 'موقوفة' }, { approved: 'ok' }, t.status) }], itps, { onRow: true, page: false, search: false, empty: 'لا توجد خطط فحص' })}</div>
    <div class="card" id="plir"><div class="row" style="justify-content:space-between;align-items:center"><h2>${esc(tr('طلبات الفحص'))}</h2>${w ? `<button type="button" class="btn sm pri" id="irn">${esc(tr('+ طلب فحص'))}</button>` : ''}</div>
      ${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.no)}</span>` + (r.reinspect_of ? ` <span class="badge">${esc(tr('إعادة فحص'))}</span>` : '') }, { t: 'العمل', h: r => `<span data-nt>${esc(r.activity)}</span>` }, { t: 'الموقع', h: r => `<span data-nt>${esc(r.location || '')}</span>` },
        { t: 'النوع', h: r => esc(tr(ITP_PT[r.point])) }, { t: 'الموعد', h: r => plDT(r.requested_for) }, { t: 'الحالة', h: r => plBadge(IR_ST, IR_CLS, r.status) }], irs, { onRow: true, empty: 'لا توجد طلبات فحص' })}</div>`;
  const subForm = s => modal(s ? s.no : tr('اعتماد فني جديد'), `<div class="fg">${field('الموضوع', inp('title', s ? s.title : '', 'required maxlength="200"'), 'wide')}${field('النوع', plSel('kind', SUB_KIND, s ? s.kind : 'shop_drawing'))}${field('البند في المواصفات', inp('spec_ref', s ? s.spec_ref || '' : '', 'maxlength="120"'))}
      ${field('التخصص', inp('discipline', s ? s.discipline || '' : '', 'maxlength="80"'))}${field('الاستشاري', inp('consultant', s ? s.consultant || '' : '', 'maxlength="150"'))}${field('المستند (من مستندات المشروع)', `<select name="doc_id">${none(s && s.doc_id)}${docs.map(x => opt(x.id, uT(x.title) + (x.rev ? ' · ' + x.rev : ''), s && s.doc_id)).join('')}</select>`, 'wide')}</div>`,
    { wide: true, onOk: async f => { await db.rpc('submittal_save', { p_project: p.id, p: Object.assign({ id: s ? s.id : null }, f) }); toast(tr('تم الحفظ')); route(); } });
  if ($('#sbn', body)) $('#sbn', body).onclick = () => subForm(null);
  $('#sbp', body).onclick = () => plPrint($('#plsub', body), tr('سجل الاعتمادات الفنية') + ' ' + p.no);
  const subAct = (s, a, f) => db.rpc('submittal_act', { p_id: s.id, p_act: a, p: f || {} }).then(() => { toast(tr('تم')); route(); });
  bindRows($('#plsub', body), subs, s => { const d = modal(s.no + ' R' + s.rev, `<p>${plBadge(SBM_ST, SUB_CLS, s.status)} ${esc(tr(SUB_KIND[s.kind]))}</p><div class="grid2 small"><div><b>${esc(tr('الموضوع'))}</b>: <span data-nt>${esc(s.title)}</span></div><div><b>${esc(tr('الاستشاري'))}</b>: ${esc(s.consultant || '—')}</div>
      <div><b>${esc(tr('قُدم'))}</b>: ${fdate(s.submitted_on)}</div><div><b>${esc(tr('موعد الرد'))}</b>: ${fdate(s.due_on)}</div>${s.replied_on ? `<div><b>${esc(tr('الرد'))}</b>: ${fdate(s.replied_on)} ${esc(s.reply_by || '')}</div>` : ''}${s.doc_id ? `<div><b>${esc(tr('المستند'))}</b>: ${esc(uT((docs.find(x => x.id === s.doc_id) || {}).title) || '')}</div>` : ''}</div>
      ${s.reply_note ? `<p class="small" data-nt><b>${esc(tr('ملاحظات الاستشاري'))}</b>: ${esc(s.reply_note)}</p>` : ''}
      <div class="row" style="gap:6px;flex-wrap:wrap;margin-top:10px">${w && s.status === 'draft' ? `<button type="button" class="btn" id="sbe">${esc(tr('تعديل'))}</button><button type="button" class="btn pri" id="sbs">${esc(tr('تقديم للاستشاري'))}</button>` : ''}
        ${w && s.status === 'submitted' ? `<button type="button" class="btn pri" id="sbr">${esc(tr('تسجيل رد الاستشاري'))}</button>` : ''}${w && ['approved_noted', 'revise', 'rejected'].includes(s.status) ? `<button type="button" class="btn pri" id="sbx">${esc(tr('إعادة التقديم بمراجعة جديدة'))}</button>` : ''}</div>`, { wide: true });
    if ($('#sbe', d)) $('#sbe', d).onclick = () => subForm(s);
    if ($('#sbs', d)) $('#sbs', d).onclick = () => modal(tr('تقديم للاستشاري'), `<div class="fg">${field('تاريخ التقديم', plDate('on', today(), 'required'))}${field('موعد الرد حسب العقد', plDate('due_on', PLC.addD(today(), 14)))}</div>`, { onOk: f => subAct(s, 'submit', f) });
    if ($('#sbr', d)) $('#sbr', d).onclick = () => modal(tr('تسجيل رد الاستشاري'), `<div class="fg">${field('الرد', `<select name="code">${['approved', 'approved_noted', 'revise', 'rejected'].map(k => opt(k, tr(SBM_ST[k]))).join('')}</select>`)}${field('تاريخ الرد', plDate('on', today(), 'required'))}
        ${field('المهندس المراجع', inp('by', s.consultant || '', 'maxlength="150"'))}${field('ملاحظات الاستشاري', plTxt('note', '', 3, 2000), 'wide')}</div>`, { onOk: f => subAct(s, 'reply', f) });
    if ($('#sbx', d)) $('#sbx', d).onclick = () => modal(tr('إعادة التقديم بمراجعة جديدة'), field('المستند المعدل', `<select name="doc_id"><option value="">${esc(tr('المستند نفسه'))}</option>${docs.map(x => opt(x.id, uT(x.title) + (x.rev ? ' · ' + x.rev : ''))).join('')}</select>`, 'wide'), { onOk: f => subAct(s, 'resubmit', f) }); });
  // inspection and test plans
  const itpForm = t => { const pts = t ? (t.points || []).slice() : [{ check: '', point: 'hold', by: '', criteria: '' }];
    const d = modal(t ? uT(t.title) : tr('خطة فحص واختبار'), `<div class="fg">${field('الخطة', inp('title', t ? t.title : '', 'required maxlength="200"'))}${field('العمل', inp('activity', t ? t.activity || '' : '', 'maxlength="200"'))}</div><div id="itpl"></div><button type="button" class="btn sm" id="itpa">${esc(tr('+ نقطة فحص'))}</button>`,
      { wide: true, onOk: async f => { await db.rpc('itp_save', { p_project: p.id, p: { id: t ? t.id : null, title: f.title, activity: f.activity, points: pts.filter(x => String(x.check).trim()) } }); toast(tr('تم الحفظ')); route(); } });
    const draw = () => { $('#itpl', d).innerHTML = pts.map((x, i) => `<div class="fg card" style="padding:6px;margin:4px 0">${field('نقطة الفحص', `<input data-ic="${i}" value="${esc(x.check)}" maxlength="200">`, 'wide')}${field('النوع', `<select data-ip="${i}">${Object.entries(ITP_PT).map(([k, v]) => opt(k, tr(v), x.point)).join('')}</select>`)}
        ${field('يفحصها', `<input data-ib="${i}" value="${esc(x.by || '')}" maxlength="100">`)}${field('معيار القبول', `<input data-ik="${i}" value="${esc(x.criteria || '')}" maxlength="300">`, 'wide')}</div>`).join('');
      $$('[data-ic]', d).forEach(e => e.oninput = () => pts[+e.dataset.ic].check = e.value); $$('[data-ip]', d).forEach(e => e.onchange = () => pts[+e.dataset.ip].point = e.value);
      $$('[data-ib]', d).forEach(e => e.oninput = () => pts[+e.dataset.ib].by = e.value); $$('[data-ik]', d).forEach(e => e.oninput = () => pts[+e.dataset.ik].criteria = e.value); };
    draw(); $('#itpa', d).onclick = () => { pts.push({ check: '', point: 'witness', by: '', criteria: '' }); draw(); }; };
  if ($('#itn', body)) $('#itn', body).onclick = () => itpForm(null);
  bindRows($('#plitp', body), itps, t => { const d = modal(uT(t.title), `<div id="itpv"><p>${plBadge({ draft: 'مسودة', approved: 'معتمدة', retired: 'موقوفة' }, { approved: 'ok' }, t.status)} ${t.approved_name ? esc(tr('اعتمدها')) + ': ' + esc(uT(t.approved_name)) : ''}</p>
      ${tbl([{ t: '#', h: (x) => '' }, { t: 'نقطة الفحص', h: x => `<span data-nt>${esc(x.check)}</span>` }, { t: 'النوع', h: x => esc(tr(ITP_PT[x.point])) }, { t: 'يفحصها', h: x => esc(x.by || '') }, { t: 'معيار القبول', h: x => `<span data-nt>${esc(x.criteria || '')}</span>` }], t.points || [], { page: false, search: false })}</div>
      <div class="row" style="gap:6px;margin-top:10px">${w && t.status === 'draft' ? `<button type="button" class="btn" id="ite">${esc(tr('تعديل'))}</button>${t.created_by !== S.session.user.id || has('owner') ? `<button type="button" class="btn pri" id="ita">${esc(tr('اعتماد'))}</button>` : ''}` : ''}
        ${w && t.status === 'approved' ? `<button type="button" class="btn" id="itr">${esc(tr('إيقاف'))}</button>` : ''}<button type="button" class="btn" id="itp">${esc(tr('طباعة'))}</button></div>`, { wide: true });
    if ($('#ite', d)) $('#ite', d).onclick = () => itpForm(t);
    [['#ita', 'approve'], ['#itr', 'retire']].forEach(([s, a]) => { if ($(s, d)) $(s, d).onclick = () => busy($(s, d), () => db.rpc('itp_act', { p_id: t.id, p_act: a }).then(() => { d.close(); toast(tr('تم')); route(); })); });
    $('#itp', d).onclick = () => plPrint($('#itpv', d), tr('خطة الفحص والاختبار') + ' · ' + t.title); });
  // inspection requests
  const ok = itps.filter(t => t.status === 'approved');
  if ($('#irn', body)) $('#irn', body).onclick = () => { const d = modal(tr('طلب فحص'), `<div class="fg">${field('من خطة', `<select name="itp_id" id="irit"><option value="">${esc(tr('بلا خطة'))}</option>${ok.map(t => opt(t.id, uT(t.title))).join('')}</select>`)}${field('نقطة الفحص', '<select name="point_idx" id="irpt"><option value="">—</option></select>')}
      ${field('العمل المطلوب فحصه', inp('activity', '', 'maxlength="200"'), 'wide')}${field('النوع', plSel('point', ITP_PT, 'witness'))}${field('الموقع', inp('location', '', 'maxlength="200"'))}${field('موعد الفحص', `<input type="datetime-local" name="rf" required>`)}</div>
      <p class="small muted">${esc(tr('عند اختيار خطة يؤخذ العمل ونوع النقطة منها.'))}</p>`, { wide: true, onOk: async f => { await db.rpc('inspection_request', { p_project: p.id, p: { itp_id: blank(f.itp_id), point_idx: blank(f.point_idx), activity: f.activity, point: f.point, location: f.location, requested_for: new Date(f.rf).toISOString() } }); toast(tr('تم الحفظ')); route(); } });
    $('#irit', d).onchange = e => { const t = ok.find(x => x.id === e.target.value); $('#irpt', d).innerHTML = '<option value="">—</option>' + (t ? t.points.map((x, i) => opt(i, x.check + ' · ' + tr(ITP_PT[x.point]))).join('') : ''); }; };
  bindRows($('#plir', body), irs, r => { const d = modal(r.no + ' · ' + uN(r.activity), `<div id="irv"><p>${plBadge(IR_ST, IR_CLS, r.status)} ${esc(tr(ITP_PT[r.point]))}</p><div class="grid2 small"><div><b>${esc(tr('المشروع'))}</b>: ${esc(p.no + ' · ' + uN(p.name))}</div><div><b>${esc(tr('الموقع'))}</b>: ${esc(uN(r.location) || '—')}</div>
      <div><b>${esc(tr('الموعد'))}</b>: ${plDT(r.requested_for)}</div><div><b>${esc(tr('طلبه'))}</b>: ${esc(uT(r.requested_name) || '')}</div>${r.inspector ? `<div><b>${esc(tr('قام بالفحص'))}</b>: ${esc(r.inspector)} ${plDT(r.inspected_at)}</div>` : ''}</div>${r.result_note ? `<p class="small" data-nt>${esc(r.result_note)}</p>` : ''}
      <div style="display:flex;justify-content:space-between;margin-top:30px" class="small"><div>${esc(tr('ممثل المقاول'))}: ____________</div><div>${esc(tr('ممثل الاستشاري'))}: ____________</div></div></div>
      <div class="row" style="gap:6px;flex-wrap:wrap;margin-top:10px">${w && r.status === 'requested' ? `<button type="button" class="btn pri" id="irr">${esc(tr('تسجيل النتيجة'))}</button><button type="button" class="btn" id="irc">${esc(tr('إلغاء الطلب'))}</button>` : ''}
        ${w && r.status === 'failed' && !irs.some(x => x.reinspect_of === r.id && x.status !== 'cancelled') ? `<button type="button" class="btn pri" id="irx">${esc(tr('طلب إعادة فحص'))}</button>` : ''}<button type="button" class="btn" id="irp">${esc(tr('طباعة'))}</button></div>`, { wide: true });
    const go = (a, f) => db.rpc('inspection_act', { p_id: r.id, p_act: a, p: f }).then(() => { toast(tr('تم')); route(); });
    if ($('#irr', d)) $('#irr', d).onclick = () => modal(tr('تسجيل النتيجة'), `<div class="fg">${field('النتيجة', `<select name="result">${['passed', 'passed_noted', 'failed'].map(k => opt(k, tr(IR_ST[k]))).join('')}</select>`)}${field('قام بالفحص', inp('inspector', '', 'required maxlength="150"'))}${field('الملاحظات', plTxt('note', '', 3, 2000), 'wide')}</div>`, { onOk: f => go('result', f) });
    if ($('#irc', d)) $('#irc', d).onclick = () => modal(tr('إلغاء الطلب'), field('السبب', inp('note', '', 'maxlength="500"'), 'wide'), { onOk: f => go('cancel', f) });
    if ($('#irx', d)) $('#irx', d).onclick = () => modal(tr('طلب إعادة فحص'), field('موعد الفحص', `<input type="datetime-local" name="rf" required>`), { onOk: f => go('reinspect', { requested_for: new Date(f.rf).toISOString() }) });
    $('#irp', d).onclick = () => plPrint($('#irv', d), tr('طلب فحص') + ' ' + r.no); });
}

/* ---------- 6. R&D: ideas and grants ---------- */
const IDEA_ST = { idea: 'فكرة', study: 'دراسة', prototype: 'نموذج أولي', launch: 'إطلاق', on_hold: 'معلقة', rejected: 'مرفوضة' };
const IDEA_CLS = { study: 'wait', prototype: 'wait', launch: 'ok', rejected: 'bad' };
const GRT_ST = { applied: 'مقدَّم', awarded: 'ممنوحة', active: 'سارية', closed: 'منتهية', rejected: 'مرفوضة', returned: 'مستردة' };
const GI_KIND = { tranche: 'دفعة', report: 'تقرير', condition: 'شرط' }, GI_ST = { pending: 'قائم', done: 'منجز', missed: 'فات موعده', waived: 'أُعفي منه' };
const ideaForm = () => modal(tr('فكرة أو مقترح جديد'), `<div class="fg">${field('عنوان الفكرة', inp('title', '', 'required maxlength="200"'), 'wide')}${field('المشكلة التي تحلها', plTxt('problem', '', 2, 2000), 'wide')}
    ${field('الفكرة', plTxt('idea', '', 4, 4000), 'wide')}${field('الفائدة المتوقعة', plTxt('benefit', '', 2, 1000), 'wide')}</div><p class="small muted">${esc(tr('يراجعها مكتب البحث والتطوير وينقلها بين المراحل: فكرة ← دراسة ← نموذج أولي ← إطلاق. تتابع مرحلتها من «أفكاري ومقترحاتي».'))}</p>`,
  { wide: true, onOk: async f => { await db.rpc('rd_idea_submit', { p_company: S.cid, p: f }); toast(tr('شكرا، وصلت فكرتك')); route(); } });
async function ideaView(i, office, projects, staff) {
  const steps = await db.get('rd_idea_steps', { idea_id: 'eq.' + i.id, order: 'at' }).catch(() => []);
  const mine = i.submitted_by === S.session.user.id;
  const d = modal(i.no + ' · ' + uT(i.title), `<div id="idv"><p>${plBadge(IDEA_ST, IDEA_CLS, i.stage)}${i.score != null ? ` <span class="badge">${esc(tr('التقييم'))} <span class="num">${i.score}</span></span>` : ''}</p>
      <div class="small"><b>${esc(tr('صاحب الفكرة'))}</b>: ${esc(i.submitted_name || '')} · ${fdate(i.created_at)}</div>${i.problem ? `<p class="small" data-nt><b>${esc(tr('المشكلة'))}</b>: ${esc(i.problem)}</p>` : ''}<p data-nt>${esc(i.idea)}</p>${i.benefit ? `<p class="small" data-nt><b>${esc(tr('الفائدة المتوقعة'))}</b>: ${esc(i.benefit)}</p>` : ''}
      ${i.decision_note ? `<p class="small muted" data-nt>${esc(i.decision_note)}</p>` : ''}${i.project_id && projects ? `<p class="small"><b>${esc(tr('المشروع'))}</b>: ${esc(uN((projects.find(x => x.id === i.project_id) || {}).name) || '')}</p>` : ''}
      <h3>${esc(tr('المراحل'))}</h3>${tbl([{ t: 'التاريخ', h: s => fdate(s.at) }, { t: 'المرحلة', h: s => esc(tr(IDEA_ST[s.to_stage])) }, { t: 'ملاحظة', h: s => `<span data-nt>${esc(s.note || '')}</span>` }, { t: 'بواسطة', h: s => esc(uT(s.by_name) || '') }], steps, { page: false, search: false })}</div>
    <div class="row" style="gap:6px;margin-top:10px">${office && (!mine || has('owner')) ? `<button type="button" class="btn pri" id="idm">${esc(tr('نقل المرحلة'))}</button>` : ''}<button type="button" class="btn" id="idp">${esc(tr('طباعة'))}</button></div>`, { wide: true });
  if ($('#idm', d)) $('#idm', d).onclick = () => modal(tr('نقل المرحلة'), `<div class="fg">${field('المرحلة', plSel('stage', IDEA_ST, i.stage))}${field('التقييم (0–100)', inp('score', i.score == null ? '' : i.score, 'type="number" min="0" max="100"'))}
      ${field('المشروع', `<select name="project_id">${none(i.project_id)}${(projects || []).map(x => opt(x.id, x.no + ' · ' + uN(x.name), i.project_id)).join('')}</select>`)}${staff ? field('المسؤول', `<select name="owner_emp">${none(i.owner_emp)}${staff.map(e => opt(e.id, uT(e.full_name), i.owner_emp)).join('')}</select>`) : ''}
      ${field('ملاحظة (السبب عند التعليق أو الرفض)', plTxt('note', '', 2, 1000), 'wide')}</div>`, { onOk: async f => { await db.rpc('rd_idea_move', { p_id: i.id, p: f }); toast(tr('تم')); route(); } });
  $('#idp', d).onclick = () => plPrint($('#idv', d), tr('فكرة') + ' ' + i.no);
}
VIEWS['#/myideas'] = async page => {
  const rows = await db.get('rd_ideas', { submitted_by: 'eq.' + S.session.user.id, company_id: 'eq.' + S.cid, order: 'created_at.desc' });
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('أفكاري ومقترحاتي'))}</h1><div class="muted">${esc(tr('اقترح فكرة تحسّن العمل أو منتجا جديدا، وتابع مرحلتها.'))}</div></div><button class="btn pri" id="idn">${esc(tr('+ فكرة'))}</button></div>
    <div class="card">${tbl([{ t: 'الرقم', h: i => `<span class="num">${esc(i.no)}</span>` }, { t: 'الفكرة', h: i => `<span data-nt>${esc(i.title)}</span>` }, { t: 'التاريخ', h: i => fdate(i.created_at) }, { t: 'المرحلة', h: i => plBadge(IDEA_ST, IDEA_CLS, i.stage) }], rows, { onRow: true, empty: 'لم تقترح فكرة بعد' })}</div>`;
  $('#idn', page).onclick = ideaForm;
  bindRows(page, rows, i => ideaView(i, false));
};
VIEWS['#/rd'] = async (page, arg, q) => {
  if (!prjOffice()) { location.hash = '#/myideas'; return; }
  const tab = (q && q.get('t')) || 'ideas', [projects, em] = await Promise.all([db.rpc('proj_pick', { p_company: S.cid }).catch(() => []), namesMap().catch(() => ({}))]);
  const staff = Object.values(em).filter(e => !e.end_date || e.end_date >= today());
  page.innerHTML = `<div class="head"><div><a href="#/portfolio" class="small back">${esc(tr('محفظة المشاريع'))}</a><h1>${esc(tr('البحث والتطوير'))}</h1><div class="muted">${esc(tr('أفكار الموظفين ومقترحاتهم بمراحلها، والمنح والدعم البحثي بدفعاته وتقاريره وشروطه.'))}</div></div>
      <div class="row"><a class="btn" href="#/rdreport">${esc(tr('إنفاق البحث والتطوير'))}</a><button class="btn pri" id="rdn">${esc(tr(tab === 'grants' ? '+ منحة' : '+ فكرة'))}</button></div></div>
    <div class="seg" style="margin-bottom:12px">${[['ideas', 'الأفكار والمقترحات'], ['grants', 'المنح والدعم البحثي']].map(([k, t]) => `<a class="${tab === k ? 'on' : ''}" href="#/rd?t=${k}">${esc(tr(t))}</a>`).join('')}</div><div id="rdb"></div>`;
  const box = $('#rdb', page);
  if (tab === 'ideas') {
    $('#rdn', page).onclick = ideaForm;
    const sf = (q && q.get('s')) || '', rows = await db.get('rd_ideas', { company_id: 'eq.' + S.cid, order: 'created_at.desc' }), list = rows.filter(i => !sf || i.stage === sf);
    box.innerHTML = `<div class="grid" style="margin-bottom:12px">${Object.entries(IDEA_ST).map(([k, t]) => `<a class="card kpi" href="#/rd?t=ideas&s=${sf === k ? '' : k}" style="${sf === k ? 'outline:2px solid var(--pri)' : ''}"><div class="muted small">${esc(tr(t))}</div><div class="v num">${rows.filter(i => i.stage === k).length}</div></a>`).join('')}</div>
      <div class="card" id="rdl">${tbl([{ t: 'الرقم', h: i => `<span class="num">${esc(i.no)}</span>` }, { t: 'الفكرة', h: i => `<span data-nt>${esc(i.title)}</span>` }, { t: 'صاحبها', h: i => esc(i.submitted_name || '') }, { t: 'التقييم', r: 1, h: i => i.score == null ? '—' : `<span class="num">${i.score}</span>` },
        { t: 'المرحلة', h: i => plBadge(IDEA_ST, IDEA_CLS, i.stage) }], list, { onRow: true, empty: 'لا توجد أفكار' })}<button type="button" class="btn sm" id="rdp">${esc(tr('طباعة'))}</button></div>`;
    $('#rdp', box).onclick = () => plPrint($('#rdl', box), tr('الأفكار والمقترحات'));
    bindRows(box, list, i => ideaView(i, true, projects, staff));
  } else {
    const rows = await db.get('rd_grants', { company_id: 'eq.' + S.cid, order: 'created_at.desc' }), items = await db.get('rd_grant_items', { company_id: 'eq.' + S.cid, status: 'eq.pending', order: 'due_on' });
    const soon = items.filter(x => x.due_on && x.due_on <= PLC.addD(today(), 30));
    const gForm = g => modal(g ? g.no : tr('منحة أو دعم بحثي'), `<div class="fg">${field('الجهة الداعمة', inp('funder', g ? g.funder : '', 'required maxlength="200"'))}${field('البرنامج', inp('program', g ? g.program || '' : '', 'maxlength="200"'))}${field('العنوان', inp('title', g ? g.title : '', 'required maxlength="200"'), 'wide')}
        ${field('مرجع الجهة', inp('ref', g ? g.ref || '' : '', 'maxlength="100"'))}${field('المبلغ', inp('amount', g ? g.amount : '', 'type="number" min="0.01" step="0.01" required'))}${field('المشروع', `<select name="project_id">${none(g && g.project_id)}${projects.map(x => opt(x.id, x.no + ' · ' + uN(x.name), g && g.project_id)).join('')}</select>`)}
        ${field('الحالة', plSel('status', GRT_ST, g ? g.status : 'applied'))}${field('من', plDate('start_on', g ? g.start_on : ''))}${field('إلى', plDate('end_on', g ? g.end_on : ''))}${field('شروط الصرف والالتزامات', plTxt('conditions', g ? g.conditions : '', 4, 4000), 'wide')}${field('ملاحظة', inp('note', g ? g.note || '' : '', 'maxlength="1000"'), 'wide')}</div>
        <p class="small muted">${esc(tr('للتحقق: المعالجة المحاسبية للمنحة (إيراد مؤجل أو تخفيض للتكلفة) يقررها المحاسب مع مراجع الحسابات؛ وعد يتابع المبالغ والمواعيد ولا يرحّل قيدا.'))}</p>`,
      { wide: true, onOk: async f => { await db.rpc('rd_grant_save', { p_company: S.cid, p: Object.assign({ id: g ? g.id : null }, f) }); toast(tr('تم الحفظ')); route(); } });
    $('#rdn', page).onclick = () => gForm(null);
    box.innerHTML = `${soon.length ? `<div class="note">${esc(tr('مواعيد منح خلال 30 يوما أو متأخرة'))}: <b class="num">${soon.length}</b></div>` : ''}<div class="card">${tbl([{ t: 'الرقم', h: g => `<span class="num">${esc(g.no)}</span>` }, { t: 'الجهة الداعمة', h: g => esc(g.funder) }, { t: 'العنوان', h: g => `<span data-nt>${esc(g.title)}</span>` }, { t: 'المبلغ', r: 1, h: g => money(g.amount) },
      { t: 'الفترة', h: g => g.start_on ? fdate(g.start_on) + ' ← ' + fdate(g.end_on) : '—' }, { t: 'الحالة', h: g => plBadge(GRT_ST, { active: 'ok', awarded: 'ok', rejected: 'bad' }, g.status) }], rows, { onRow: true, empty: 'لا توجد منح' })}</div>`;
    bindRows(box, rows, async g => {
      const [st, its] = await Promise.all([db.rpc('rd_grant_status', { p_grant: g.id }), db.get('rd_grant_items', { grant_id: 'eq.' + g.id, order: 'due_on' })]);
      const d = modal(g.no + ' · ' + uT(g.title), `<div id="grv"><div class="grid" style="margin-bottom:10px">${plKpi('مبلغ المنحة', money(st.amount))}${plKpi('المستلم', money(st.received))}${plKpi('المصروف على المشروع', st.project_linked ? money(st.spent) : '—')}${plKpi('المستلم غير المصروف', st.project_linked ? money(st.unspent) : '—', n0(st.unspent) < 0 ? 'bad' : '')}</div>
          <div class="small"><b>${esc(tr('الجهة الداعمة'))}</b>: ${esc(g.funder)}${g.program ? ' · ' + esc(g.program) : ''}${g.ref ? ' · ' + esc(g.ref) : ''}</div>${g.conditions ? `<p class="small" data-nt><b>${esc(tr('شروط الصرف والالتزامات'))}</b>: ${esc(g.conditions)}</p>` : ''}
          ${tbl([{ t: 'البند', h: x => esc(tr(GI_KIND[x.kind])) + ' · <span data-nt>' + esc(uT(x.title)) + '</span>' }, { t: 'الموعد', h: x => fdate(x.due_on) + (x.status === 'pending' && x.due_on && x.due_on < today() ? ` <span class="badge bad">${esc(tr('متأخر'))}</span>` : '') }, { t: 'المبلغ', r: 1, h: x => x.amount ? money(x.amount) : '—' },
            { t: 'الحالة', h: x => esc(tr(GI_ST[x.status])) + (x.done_on ? ' ' + fdate(x.done_on) : '') }, { t: '', h: x => x.status === 'pending' ? `<button type="button" class="btn sm" data-gid="${x.id}">${esc(tr('تحديث'))}</button>` : '' }], its, { page: false, search: false, empty: 'لا توجد دفعات أو تقارير أو شروط' })}
          <p class="small muted">${esc(tr('المصروف = ما قُيّد في الدفاتر على مركز تكلفة المشروع المرتبط خلال فترة المنحة (حسابات المصروف).'))}</p></div>
        <div class="row" style="gap:6px;flex-wrap:wrap;margin-top:10px"><button type="button" class="btn" id="gre">${esc(tr('تعديل'))}</button><button type="button" class="btn pri" id="gri">${esc(tr('+ دفعة أو تقرير أو شرط'))}</button><button type="button" class="btn" id="grp">${esc(tr('طباعة'))}</button></div>`, { wide: true });
      $('#gre', d).onclick = () => gForm(g);
      $('#gri', d).onclick = () => modal(tr('+ دفعة أو تقرير أو شرط'), `<div class="fg">${field('النوع', plSel('kind', GI_KIND, 'report'))}${field('البيان', inp('title', '', 'required maxlength="200"'))}${field('الموعد', plDate('due_on', ''))}${field('المبلغ (للدفعات)', inp('amount', '', 'type="number" min="0.01" step="0.01"'))}${field('ملاحظة', inp('note', '', 'maxlength="1000"'), 'wide')}</div>`,
        { onOk: async f => { await db.rpc('rd_grant_item_save', { p_grant: g.id, p: f }); toast(tr('تم الحفظ')); route(); } });
      $$('[data-gid]', d).forEach(b => b.onclick = () => modal(tr('تحديث'), `<div class="fg">${field('الحالة', `<select name="st">${['done', 'missed', 'waived'].map(k => opt(k, tr(GI_ST[k]))).join('')}</select>`)}${field('التاريخ', plDate('on', today()))}${field('المرجع', inp('ref', '', 'maxlength="100"'))}${field('ملاحظة (السبب عند الإعفاء أو فوات الموعد)', inp('note', '', 'maxlength="1000"'), 'wide')}</div>`,
        { onOk: async f => { await db.rpc('rd_grant_item_set', { p_id: b.dataset.gid, p_status: f.st, p: f }); toast(tr('تم')); route(); } }));
      $('#grp', d).onclick = () => plPrint($('#grv', d), tr('منحة') + ' ' + g.no);
    });
  }
};

/* ---------- 7. legal: outside counsel invoices, knowledge library ---------- */
const LI_ST = { review: 'قيد المراجعة', approved: 'معتمدة', partial: 'معتمدة جزئيا', disputed: 'معترض عليها', rejected: 'مرفوضة' }, LI_CLS = { review: 'wait', approved: 'ok', partial: 'ok', disputed: 'bad', rejected: 'bad' };
const LT_BASIS = { hourly: 'بالساعة', fixed: 'أتعاب ثابتة', capped: 'بالساعة بسقف' }, LT_ST = { draft: 'مسودة', approved: 'معتمد', ended: 'منتهٍ' };
const LI_FLAG = { rate_above: 'سعر أعلى من المتفق', no_rate: 'دور غير متفق عليه', no_hours: 'بلا ساعات', math: 'الساعات × السعر لا تساوي المبلغ', out_of_period: 'خارج مدة الاتفاق', duplicate: 'مكرر في فاتورة أخرى', fixed_basis: 'الاتفاق أتعاب ثابتة',
  over_cap: 'يتجاوز السقف', over_fixed: 'يتجاوز الأتعاب الثابتة', no_terms: 'بلا اتفاق أتعاب', terms_not_approved: 'الاتفاق غير معتمد', line_flags: 'بنود عليها ملاحظات' };
const liFlags = fl => (fl || []).filter(f => f !== 'line_flags').map(f => `<span class="badge bad">${esc(tr(LI_FLAG[f] || f))}</span>`).join(' ');
async function lgRefs() {
  const [cases, matters] = await Promise.all([db.get('legal_cases', { company_id: 'eq.' + S.cid, select: 'id,no,title', order: 'no' }).catch(() => []), db.get('legal_matters', { company_id: 'eq.' + S.cid, select: 'id,no,title', order: 'no' }).catch(() => [])]);
  const nm = {}; cases.forEach(c => nm[c.id] = c.no + ' · ' + c.title); matters.forEach(m => nm[m.id] = m.no + ' · ' + m.title);
  const pick = (v) => `<select name="ref"><option value="">—</option><optgroup label="${esc(tr('القضايا'))}">${cases.map(c => opt('c:' + c.id, c.no + ' · ' + uT(c.title), v)).join('')}</optgroup><optgroup label="${esc(tr('المسائل القانونية'))}">${matters.map(m => opt('m:' + m.id, m.no + ' · ' + uT(m.title), v)).join('')}</optgroup></select>`;
  return { nm, pick, refOf: x => x.case_id ? 'c:' + x.case_id : x.matter_id ? 'm:' + x.matter_id : '', split: v => ({ case_id: /^c:/.test(v || '') ? v.slice(2) : null, matter_id: /^m:/.test(v || '') ? v.slice(2) : null }) };
}
if (typeof LEGAL_TABS2 !== 'undefined') LEGAL_TABS2.bills = async (box) => {
  const [terms, invs, rf] = await Promise.all([db.get('legal_fee_terms', { company_id: 'eq.' + S.cid, order: 'created_at.desc' }), db.get('legal_invoices', { company_id: 'eq.' + S.cid, order: 'invoice_date.desc' }), lgRefs()]);
  box.innerHTML = `<div class="grid" style="margin-bottom:12px">${plKpi('فواتير قيد المراجعة', invs.filter(i => i.status === 'review').length)}${plKpi('المطالب به هذا العام', money(invs.filter(i => String(i.invoice_date).slice(0, 4) === today().slice(0, 4)).reduce((s, i) => s + n0(i.claimed), 0)))}
      ${plKpi('المعتمد هذا العام', money(invs.filter(i => String(i.invoice_date).slice(0, 4) === today().slice(0, 4)).reduce((s, i) => s + n0(i.approved_amount), 0)))}${plKpi('الوفر من المراجعة', money(invs.filter(i => ['approved', 'partial', 'rejected'].includes(i.status)).reduce((s, i) => s + n0(i.claimed) - n0(i.approved_amount), 0)))}</div>
    <div class="card" id="libox"><div class="row" style="justify-content:space-between;align-items:center"><h2>${esc(tr('فواتير المحامين الخارجيين'))}</h2><button type="button" class="btn sm pri" id="lin">${esc(tr('+ فاتورة'))}</button></div>
      ${tbl([{ t: 'الرقم', h: i => `<span class="num">${esc(i.no)}</span>` }, { t: 'مكتب المحاماة', h: i => esc(uT(i.firm)) }, { t: 'رقم فاتورة المكتب', h: i => `<span class="num">${esc(i.invoice_no || '')}</span>` }, { t: 'القضية أو المسألة', h: i => esc(rf.nm[i.case_id || i.matter_id] || '') },
        { t: 'المطالب به', r: 1, h: i => money(i.claimed) }, { t: 'حسب الاتفاق', r: 1, h: i => money(i.expected) }, { t: 'المعتمد', r: 1, h: i => i.approved_amount == null ? '—' : money(i.approved_amount) }, { t: 'الحالة', h: i => plBadge(LI_ST, LI_CLS, i.status) + ' ' + liFlags(i.flags) }], invs, { onRow: true, empty: 'لا توجد فواتير' })}
      <p class="small muted">${esc(tr('يدخل عضو في الفريق القانوني الفاتورة ويراجعها عضو آخر بندا بندا مقابل اتفاق الأتعاب المعتمد. المعتمد يُسجَّل إنفاقا خارجيا على القضية أو المسألة، ويُدفع بفاتورة مورد في المشتريات.'))}</p></div>
    <div class="card" id="ltbox"><div class="row" style="justify-content:space-between;align-items:center"><h2>${esc(tr('اتفاقات الأتعاب'))}</h2><button type="button" class="btn sm" id="ltn">${esc(tr('+ اتفاق'))}</button></div>
      ${tbl([{ t: 'مكتب المحاماة', h: t => esc(uT(t.firm)) }, { t: 'القضية أو المسألة', h: t => esc(rf.nm[t.case_id || t.matter_id] || tr('عام')) }, { t: 'الأساس', h: t => esc(tr(LT_BASIS[t.basis])) },
        { t: 'الأسعار', h: t => t.basis === 'fixed' ? money(t.fixed_amount) : (t.rates || []).map(r => esc(r.role) + ' ' + money(r.rate)).join('، ') + (t.cap_amount ? ' · ' + esc(tr('السقف')) + ' ' + money(t.cap_amount) : '') },
        { t: 'المدة', h: t => t.valid_from ? fdate(t.valid_from) + ' ← ' + fdate(t.valid_to) : '—' }, { t: 'الحالة', h: t => plBadge(LT_ST, { approved: 'ok' }, t.status) }], terms, { onRow: true, page: false, empty: 'لا توجد اتفاقات أتعاب' })}</div>`;
  const tForm = t => { const rs = t ? (t.rates || []).slice() : [{ role: '', rate: '' }];
    const d = modal(t ? uT(t.firm) : tr('اتفاق أتعاب'), `<div class="fg">${field('مكتب المحاماة', inp('firm', t ? t.firm : '', 'required maxlength="150"'))}${field('القضية أو المسألة', rf.pick(t ? rf.refOf(t) : ''))}${field('الأساس', plSel('basis', LT_BASIS, t ? t.basis : 'hourly'))}
        ${field('الأتعاب الثابتة', inp('fixed_amount', t ? t.fixed_amount || '' : '', 'type="number" min="0" step="0.01"'))}${field('السقف', inp('cap_amount', t ? t.cap_amount || '' : '', 'type="number" min="0" step="0.01"'))}${field('من', plDate('valid_from', t ? t.valid_from : ''))}${field('إلى', plDate('valid_to', t ? t.valid_to : ''))}
        ${field('قاعدة المصروفات', inp('expenses_rule', t ? t.expenses_rule || '' : '', 'maxlength="1000"'), 'wide')}</div><h3>${esc(tr('سعر الساعة لكل دور (قبل الضريبة)'))}</h3><div id="ltr"></div><button type="button" class="btn sm" id="ltra">${esc(tr('+ دور'))}</button>`,
      { wide: true, onOk: async f => { await db.rpc('legal_terms_save', { p_company: S.cid, p: Object.assign({ id: t ? t.id : null, rates: rs.filter(r => String(r.role).trim()) }, f, rf.split(f.ref)) }); toast(tr('تم الحفظ')); route(); } });
    const draw = () => { $('#ltr', d).innerHTML = rs.map((r, i) => `<div class="row" style="gap:6px;margin:4px 0"><input data-lr="${i}" value="${esc(r.role)}" placeholder="${esc(tr('الدور'))}" aria-label="${esc(tr('الدور'))}" maxlength="80"><input data-lv="${i}" type="number" min="0" step="0.01" value="${esc(r.rate)}" placeholder="${esc(tr('السعر'))}" aria-label="${esc(tr('السعر'))}"></div>`).join('');
      $$('[data-lr]', d).forEach(e => e.oninput = () => rs[+e.dataset.lr].role = e.value); $$('[data-lv]', d).forEach(e => e.oninput = () => rs[+e.dataset.lv].rate = e.value); };
    draw(); $('#ltra', d).onclick = () => { rs.push({ role: '', rate: '' }); draw(); }; };
  $('#ltn', box).onclick = () => tForm(null);
  bindRows($('#ltbox', box), terms, t => { const own = t.created_by === S.session.user.id;
    const d = modal(uT(t.firm), `<p>${plBadge(LT_ST, { approved: 'ok' }, t.status)} ${esc(tr(LT_BASIS[t.basis]))}${t.approved_name ? ' · ' + esc(tr('اعتمده')) + ' ' + esc(uT(t.approved_name)) : ''}</p>${tbl([{ t: 'الدور', h: r => esc(r.role) }, { t: 'سعر الساعة', r: 1, h: r => money(r.rate) }], t.rates || [], { page: false, search: false, empty: '—' })}
      <div class="row" style="gap:6px;margin-top:10px">${t.status === 'draft' ? `<button type="button" class="btn" id="lte">${esc(tr('تعديل'))}</button>${!own ? `<button type="button" class="btn pri" id="lta">${esc(tr('اعتماد'))}</button>` : `<span class="small muted">${esc(tr('يعتمده عضو آخر في الفريق القانوني'))}</span>`}` : ''}${t.status === 'approved' ? `<button type="button" class="btn" id="ltx">${esc(tr('إنهاء الاتفاق'))}</button>` : ''}</div>`, { wide: true });
    if ($('#lte', d)) $('#lte', d).onclick = () => tForm(t);
    [['#lta', 'approve'], ['#ltx', 'end']].forEach(([s, a]) => { if ($(s, d)) $(s, d).onclick = () => busy($(s, d), () => db.rpc('legal_terms_act', { p_id: t.id, p_act: a }).then(() => { d.close(); toast(tr('تم')); route(); })); }); });
  // a new invoice: its lines checked live against the chosen terms (LGF.check, the same rules as the database)
  $('#lin', box).onclick = () => { const ls = [{ kind: 'time', worked_on: '', person: '', role: '', description: '', hours: '', rate: '', amount: '' }], ok = terms.filter(t => t.status === 'approved');
    const d = modal(tr('فاتورة محامٍ خارجي'), `<div class="fg">${field('اتفاق الأتعاب', `<select name="terms_id" id="lit"><option value="">${esc(tr('بلا اتفاق'))}</option>${ok.map(t => opt(t.id, uT(t.firm) + ' · ' + (rf.nm[t.case_id || t.matter_id] || tr('عام')))).join('')}</select>`)}${field('مكتب المحاماة', inp('firm', '', 'maxlength="150"'))}
        ${field('القضية أو المسألة', rf.pick(''))}${field('رقم فاتورة المكتب', inp('invoice_no', '', 'maxlength="60"'))}${field('تاريخ الفاتورة', plDate('invoice_date', today(), 'required'))}</div><h3>${esc(tr('بنود الفاتورة'))}</h3><div id="lil"></div><button type="button" class="btn sm" id="lila">${esc(tr('+ بند'))}</button><div id="lisum" class="small" style="margin-top:8px"></div>`,
      { wide: true, onOk: async f => { const lines = ls.filter(l => String(l.description || l.role || '').trim() || l.amount !== '').map(l => ({ kind: l.kind, worked_on: blank(l.worked_on), person: l.person, role: l.role, description: l.description, hours: l.hours === '' ? null : +l.hours, rate: l.rate === '' ? null : +l.rate, amount: l.amount === '' ? null : +l.amount }));
        await db.rpc('legal_invoice_save', { p_company: S.cid, p: Object.assign({}, f, rf.split(f.ref), { lines }) }); toast(tr('تم الحفظ')); route(); } });
    const sum = () => { const t = terms.find(x => x.id === $('#lit', d).value), c = LGF.check(ls.map(l => Object.assign({}, l, { hours: l.hours === '' ? null : +l.hours, rate: l.rate === '' ? null : +l.rate, amount: l.amount === '' ? null : +l.amount })), t,
        invs.filter(i => t && i.terms_id === t.id && ['approved', 'partial'].includes(i.status)).reduce((s, i) => s + n0(i.approved_amount), 0));
      $('#lisum', d).innerHTML = `${esc(tr('المطالب به'))}: <b class="num">${money(c.claimed)}</b> · ${esc(tr('حسب الاتفاق'))}: <b class="num">${money(c.expected)}</b> ${liFlags(c.flags)}` + c.lines.map((x, i) => x.flags.length ? `<div>${esc(tr('البند'))} <span class="num">${i + 1}</span>: ${liFlags(x.flags)}</div>` : '').join(''); };
    const draw = () => { $('#lil', d).innerHTML = ls.map((l, i) => `<div class="fg card" style="padding:6px;margin:4px 0">${field('النوع', `<select data-lk="${i}">${[['time', 'ساعات'], ['fixed', 'أتعاب ثابتة'], ['expense', 'مصروف']].map(([k, t]) => opt(k, tr(t), l.kind)).join('')}</select>`)}
        ${field('التاريخ', `<input type="date" data-lf="worked_on" data-i="${i}" value="${esc(l.worked_on)}">`)}${field('المحامي', `<input data-lf="person" data-i="${i}" value="${esc(l.person)}" maxlength="150">`)}${field('الدور', `<input data-lf="role" data-i="${i}" value="${esc(l.role)}" maxlength="80">`)}
        ${field('البيان', `<input data-lf="description" data-i="${i}" value="${esc(l.description)}" maxlength="500">`, 'wide')}${field('الساعات', `<input type="number" step="0.01" min="0" max="24" data-lf="hours" data-i="${i}" value="${esc(l.hours)}">`)}${field('السعر', `<input type="number" step="0.01" min="0" data-lf="rate" data-i="${i}" value="${esc(l.rate)}">`)}
        ${field('المبلغ', `<input type="number" step="0.01" min="0" data-lf="amount" data-i="${i}" value="${esc(l.amount)}" placeholder="${esc(tr('الساعات × السعر'))}">`)}</div>`).join('');
      $$('[data-lk]', d).forEach(e => e.onchange = () => { ls[+e.dataset.lk].kind = e.value; sum(); }); $$('[data-lf]', d).forEach(e => e.oninput = () => { ls[+e.dataset.i][e.dataset.lf] = e.value; sum(); }); sum(); };
    draw(); $('#lila', d).onclick = () => { ls.push({ kind: 'time', worked_on: '', person: '', role: '', description: '', hours: '', rate: '', amount: '' }); draw(); }; $('#lit', d).onchange = sum; };
  // review line by line
  bindRows($('#libox', box), invs, async i => {
    const ls = await db.get('legal_invoice_lines', { invoice_id: 'eq.' + i.id, order: 'sort' }), open = ['review', 'disputed'].includes(i.status), own = i.entered_by === S.session.user.id;
    const d = modal(i.no + ' · ' + uT(i.firm), `<div id="liv"><p>${plBadge(LI_ST, LI_CLS, i.status)} ${liFlags(i.flags)}</p><div class="grid2 small"><div><b>${esc(tr('القضية أو المسألة'))}</b>: ${esc(rf.nm[i.case_id || i.matter_id] || '')}</div><div><b>${esc(tr('رقم فاتورة المكتب'))}</b>: ${esc(i.invoice_no || '')} · ${fdate(i.invoice_date)}</div>
        <div><b>${esc(tr('أدخلها'))}</b>: ${esc(i.entered_name || '')}</div>${i.decided_name ? `<div><b>${esc(tr('راجعها'))}</b>: ${esc(uT(i.decided_name))}</div>` : ''}</div>
      ${tbl([{ t: '#', h: l => `<span class="num">${l.sort}</span>` }, { t: 'البيان', h: l => `<span data-nt>${esc([l.worked_on, l.person, l.role, l.description].filter(Boolean).join(' · '))}</span> ${liFlags(l.flags)}` }, { t: 'الساعات', r: 1, h: l => l.hours == null ? '—' : `<span class="num">${l.hours}</span>` },
        { t: 'السعر / المتفق', r: 1, h: l => (l.rate == null ? '—' : money(l.rate)) + (l.agreed_rate != null ? ' / ' + money(l.agreed_rate) : '') }, { t: 'المبلغ', r: 1, h: l => money(l.amount) }, { t: 'حسب الاتفاق', r: 1, h: l => l.expected == null ? '—' : money(l.expected) },
        { t: 'القرار', h: l => open && !own ? `<select data-ld="${l.id}" aria-label="${esc(tr('القرار'))}">${[['accept', 'قبول'], ['reduce', 'تخفيض'], ['reject', 'رفض']].map(([k, t]) => opt(k, tr(t), l.flags.length ? (l.expected != null && n0(l.expected) > 0 ? 'reduce' : 'reject') : 'accept')).join('')}</select><input data-la="${l.id}" type="number" min="0" step="0.01" value="${esc(l.expected != null ? Math.min(n0(l.expected), n0(l.amount)) : l.amount)}" aria-label="${esc(tr('المعتمد'))}" style="width:110px"><input data-ln="${l.id}" maxlength="300" placeholder="${esc(tr('السبب'))}" aria-label="${esc(tr('السبب'))}" style="width:160px">`
          : esc(tr({ pending: '—', accept: 'قبول', reduce: 'تخفيض', reject: 'رفض' }[l.decision])) + (l.approved != null ? ' ' + money(l.approved) : '') + (l.note ? ` <span class="small muted" data-nt>${esc(l.note)}</span>` : '') }], ls, { page: false, search: false })}
      <p class="small">${esc(tr('المطالب به'))}: <b class="num">${money(i.claimed)}</b> · ${esc(tr('حسب الاتفاق'))}: <b class="num">${money(i.expected)}</b>${i.approved_amount != null ? ` · ${esc(tr('المعتمد'))}: <b class="num">${money(i.approved_amount)}</b>` : ''}</p>${i.review_note ? `<p class="small" data-nt>${esc(i.review_note)}</p>` : ''}</div>
      ${open && own ? `<p class="small muted">${esc(tr('يراجعها عضو آخر غير من أدخلها'))}</p>` : ''}
      <div class="row" style="gap:6px;flex-wrap:wrap;margin-top:10px">${open && !own ? `<button type="button" class="btn pri" id="lid">${esc(tr('اعتماد القرار'))}</button><button type="button" class="btn" id="lix">${esc(tr('اعتراض على الفاتورة'))}</button>` : ''}<button type="button" class="btn" id="lip">${esc(tr('طباعة'))}</button></div>`, { wide: true });
    if ($('#lid', d)) $('#lid', d).onclick = () => busy($('#lid', d), () => db.rpc('legal_invoice_decide', { p_id: i.id, p_lines: ls.map(l => ({ id: l.id, decision: $(`[data-ld="${l.id}"]`, d).value, approved: $(`[data-la="${l.id}"]`, d).value, note: $(`[data-ln="${l.id}"]`, d).value })) })
      .then(st => { d.close(); toast(tr(LI_ST[st] || st)); route(); }).catch(e => toast(e.message)));
    if ($('#lix', d)) $('#lix', d).onclick = () => modal(tr('اعتراض على الفاتورة'), field('ما يُعترض عليه', plTxt('n', '', 3, 2000), 'wide'), { onOk: async f => { await db.rpc('legal_invoice_decide', { p_id: i.id, p_lines: [], p_note: f.n, p_dispute: true }); toast(tr('تم')); route(); } });
    $('#lip', d).onclick = () => plPrint($('#liv', d), tr('مراجعة فاتورة محام') + ' ' + i.no);
  });
};
const KB_KIND = { opinion: 'رأي قانوني', memo: 'مذكرة', judgment: 'حكم', precedent: 'سابقة', circular: 'تعميم أو قرار', checklist: 'قائمة تحقق', other: 'أخرى' };
const KB_AREA = { labor: 'عمالي', commercial: 'تجاري', contracts: 'عقود', corporate: 'شركات', real_estate: 'عقاري', ip: 'ملكية فكرية', regulatory: 'تنظيمي', litigation: 'تقاضٍ', tax: 'زكاة وضرائب', other: 'أخرى' };
const KB_ST = { draft: 'مسودة', published: 'منشورة', superseded: 'استُبدلت', withdrawn: 'مسحوبة' };
if (typeof LEGAL_TABS2 !== 'undefined') LEGAL_TABS2.kb = async (box, ctx, q) => {
  const qs = (q && q.get('q')) || '', kd = (q && q.get('k')) || '', ar = (q && q.get('a')) || '';
  const [rows, reqs, rf] = await Promise.all([db.rpc('legal_kb_search', { p_company: S.cid, p_q: qs, p_kind: kd || null, p_area: ar || null, p_all: false }),
    db.get('legal_requests', { company_id: 'eq.' + S.cid, status: 'in.(answered,closed)', select: 'id,no,subject,answered_at', order: 'answered_at.desc', limit: 30 }).catch(() => []), lgRefs()]);
  const done = new Set((await db.get('legal_kb', { company_id: 'eq.' + S.cid, request_id: 'not.is.null', select: 'request_id,status' }).catch(() => [])).filter(x => x.status !== 'withdrawn').map(x => x.request_id));
  const fresh = reqs.filter(r => !done.has(r.id)).slice(0, 10);
  box.innerHTML = `<form id="kbf" class="row card" style="gap:6px;flex-wrap:wrap;align-items:center"><input name="q" type="search" value="${esc(qs)}" placeholder="${esc(tr('ابحث في الآراء والمذكرات والأحكام'))}" aria-label="${esc(tr('بحث'))}" style="flex:1;min-width:200px">
      <select name="k" aria-label="${esc(tr('النوع'))}" style="max-width:170px"><option value="">${esc(tr('كل الأنواع'))}</option>${Object.entries(KB_KIND).map(([k, t]) => opt(k, tr(t), kd)).join('')}</select><select name="a" aria-label="${esc(tr('المجال'))}" style="max-width:170px"><option value="">${esc(tr('كل المجالات'))}</option>${Object.entries(KB_AREA).map(([k, t]) => opt(k, tr(t), ar)).join('')}</select>
      <button class="btn pri">${esc(tr('بحث'))}</button><button type="button" class="btn" id="kbn">${esc(tr('+ مادة'))}</button></form>
    <div class="card">${tbl([{ t: 'الرقم', h: k => `<span class="num">${esc(k.no)}</span>` }, { t: 'العنوان', h: k => `<b data-nt>${esc(k.title)}</b><div class="small muted" data-nt>${esc(k.summary || '')}</div>${(k.tags || []).map(t => `<span class="badge">${esc(t)}</span>`).join(' ')}` },
      { t: 'النوع', h: k => esc(tr(KB_KIND[k.kind])) }, { t: 'المجال', h: k => esc(tr(KB_AREA[k.area])) }, { t: 'الحالة', h: k => plBadge(KB_ST, { published: 'ok', draft: 'wait' }, k.status) + (k.review_on && k.review_on < today() ? ` <span class="badge bad">${esc(tr('حان موعد مراجعتها'))}</span>` : '') }], rows, { onRow: true, empty: 'لا توجد مواد' })}
      <p class="small muted">${esc(tr('مكتبة الفريق القانوني: آراء ومذكرات سابقة وأحكام مرجعية يكتبها الفريق ويصنفها. ينشر المادة عضو آخر بعد مراجعتها. المواد المرتبطة بقضية أو مسألة سرية لا يراها إلا من على قائمتها.'))}</p></div>
    ${fresh.length ? `<div class="card"><h2>${esc(tr('طلبات قانونية مجابة لم تُنقل إلى المكتبة'))}</h2>${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.no)}</span>` }, { t: 'الموضوع', h: r => `<span data-nt>${esc(r.subject)}</span>` }, { t: '', h: r => `<button type="button" class="btn sm" data-kfr="${r.id}">${esc(tr('نقل إلى المكتبة'))}</button>` }], fresh, { page: false, search: false })}</div>` : ''}`;
  $('#kbf', box).onsubmit = e => { e.preventDefault(); const f = formData(e.target); location.hash = '#/legal?t=kb&q=' + encodeURIComponent(f.q || '') + '&k=' + (f.k || '') + '&a=' + (f.a || ''); };
  const form = k => modal(k ? k.no : tr('مادة جديدة'), `<div class="fg">${field('العنوان', inp('title', k ? k.title : '', 'required maxlength="200"'), 'wide')}${field('النوع', plSel('kind', KB_KIND, k ? k.kind : 'opinion'))}${field('المجال', plSel('area', KB_AREA, k ? k.area : 'labor'))}
      ${field('الخلاصة', plTxt('summary', k ? k.summary : '', 3, 2000), 'wide')}${field('النص', plTxt('body', k ? k.body : '', 8, 40000), 'wide')}${field('الوسوم (مفصولة بفاصلة)', inp('tags', k ? (k.tags || []).join('، ') : '', 'maxlength="600"'), 'wide')}
      ${field('المصدر (المحكمة أو الجهة ورقم القضية)', inp('source', k ? k.source || '' : '', 'maxlength="300"'), 'wide')}${field('تاريخ الحكم أو الرأي', plDate('decided_on', k ? k.decided_on : ''))}${field('موعد مراجعتها', plDate('review_on', k ? k.review_on : ''))}${field('القضية أو المسألة', rf.pick(k ? rf.refOf(k) : ''))}</div>
      <p class="small muted">${esc(tr('اكتب المصدر كما هو. لا تُضاف معلومة نظامية بلا مصدر.'))}</p>`,
    { wide: true, onOk: async f => { await db.rpc('legal_kb_save', { p_company: S.cid, p: Object.assign({ id: k ? k.id : null }, f, rf.split(f.ref), { tags: String(f.tags || '').split(/[,،]/).map(x => x.trim()).filter(Boolean) }) }); toast(tr('تم الحفظ')); route(); } });
  $('#kbn', box).onclick = () => form(null);
  $$('[data-kfr]', box).forEach(b => b.onclick = () => busy(b, () => db.rpc('legal_kb_from_request', { p_request: b.dataset.kfr }).then(() => { toast(tr('نُقل إلى المكتبة مسودة')); route(); }).catch(e => toast(e.message))));
  bindRows(box, rows, async r => {
    const k = (await db.get('legal_kb', { id: 'eq.' + r.id }))[0]; if (!k) return;
    const own = k.author_uid === S.session.user.id, pubs = rows.filter(x => x.status === 'published' && x.id !== k.id);
    const d = modal(k.no + ' · ' + uT(k.title), `<div id="kbv"><p>${plBadge(KB_ST, { published: 'ok', draft: 'wait' }, k.status)} ${esc(tr(KB_KIND[k.kind]))} · ${esc(tr(KB_AREA[k.area]))}${(k.tags || []).map(t => ` <span class="badge">${esc(t)}</span>`).join('')}</p>
        ${k.summary ? `<p data-nt><b>${esc(tr('الخلاصة'))}</b>: ${esc(uT(k.summary))}</p>` : ''}${k.body ? `<div data-nt style="white-space:pre-wrap">${esc(k.body)}</div>` : ''}
        <div class="small muted" style="margin-top:8px">${k.source ? esc(tr('المصدر')) + ': <span data-nt>' + esc(k.source) + '</span> · ' : ''}${k.decided_on ? fdate(k.decided_on) + ' · ' : ''}${esc(tr('كتبها'))} ${esc(k.author_name || '')}${k.published_by_name ? ' · ' + esc(tr('نشرها')) + ' ' + esc(k.published_by_name) : ''}${rf.nm[k.case_id || k.matter_id] ? ' · ' + esc(rf.nm[k.case_id || k.matter_id]) : ''}</div></div>
      <div class="row" style="gap:6px;flex-wrap:wrap;margin-top:10px">${k.status === 'draft' ? `<button type="button" class="btn" id="kbe">${esc(tr('تعديل'))}</button>${!own ? `<button type="button" class="btn pri" data-ka="publish">${esc(tr('نشر'))}</button>` : ''}` : ''}
        ${k.status === 'published' ? `<button type="button" class="btn" data-ka="redraft">${esc(tr('إعادة إلى مسودة'))}</button>${pubs.length ? `<button type="button" class="btn" id="kbs">${esc(tr('استبدالها بمادة أحدث'))}</button>` : ''}` : ''}
        ${k.status !== 'withdrawn' ? `<button type="button" class="btn" data-ka="withdraw">${esc(tr('سحب'))}</button>` : ''}<button type="button" class="btn" id="kbp">${esc(tr('طباعة'))}</button></div>`, { wide: true });
    if ($('#kbe', d)) $('#kbe', d).onclick = () => form(k);
    $$('[data-ka]', d).forEach(b => b.onclick = () => busy(b, () => db.rpc('legal_kb_act', { p_id: k.id, p_act: b.dataset.ka }).then(() => { d.close(); toast(tr('تم')); route(); })));
    if ($('#kbs', d)) $('#kbs', d).onclick = () => modal(tr('استبدالها بمادة أحدث'), field('المادة الأحدث', `<select name="o">${pubs.map(x => opt(x.id, x.no + ' · ' + uT(x.title))).join('')}</select>`, 'wide'), { onOk: async f => { await db.rpc('legal_kb_act', { p_id: k.id, p_act: 'supersede', p_other: f.o }); toast(tr('تم')); route(); } });
    $('#kbp', d).onclick = () => plPrint($('#kbv', d), k.no + ' · ' + k.title);
  });
};
