/* ===== 0317: site work on the project (pure rules in sitepure.js) =====
   Project tabs «تصاريح العمل في الموقع» and «سكن العمال», and #/permits (every project's permits, linked from #/safety). */
const PTW_ST = { draft: 'مسودة', approved: 'معتمد', active: 'جارٍ العمل', closed: 'مغلق', rejected: 'مرفوض' };
const PTW_CLS = { draft: '', approved: 'ok', active: 'wait', closed: '', rejected: 'bad' };
// suggestions only: the company edits or replaces them (Waad states no legal list of permit types or precautions)
const PTW_SUGGEST = [
  ['أعمال ساخنة (لحام وقطع وتجليخ)', ['إبعاد المواد القابلة للاشتعال عن منطقة العمل', 'طفاية حريق مناسبة في الموقع', 'مراقب حريق أثناء العمل وبعده', 'فحص المعدات قبل البدء']],
  ['العمل على ارتفاع', ['فحص السقالة أو المنصة قبل الاستخدام', 'حزام أمان كامل مربوط بنقطة تثبيت', 'تطويق المنطقة أسفل العمل', 'تثبيت الأدوات ضد السقوط']],
  ['الأماكن المحصورة', ['قياس الغازات والأكسجين قبل الدخول', 'تهوية المكان', 'مراقب عند المدخل طوال العمل', 'خطة إنقاذ ومعداتها جاهزة']],
  ['الأعمال الكهربائية', ['فصل التيار وقفله ووضع بطاقة عليه', 'التحقق من انعدام الجهد', 'أدوات ومعدات معزولة', 'عامل مؤهل للعمل الكهربائي']]];
const ptwT = ts => { if (!ts) return '—'; const d = new Date(ts), p = n => String(n).padStart(2, '0');
  return `<span class="num">${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())} ${p(d.getHours())}:${p(d.getMinutes())}</span>`; };
const ptwLocal = ts => { const d = ts ? new Date(ts) : new Date(), p = n => String(n).padStart(2, '0'); return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}T${p(d.getHours())}:${p(d.getMinutes())}`; };
const ptwSafety = () => has('owner', 'admin', 'hr') || (typeof hrCan === 'function' && hrCan('hr_emp'));
const ptwBadge = w => `<span class="badge ${PTW_CLS[w.status] || ''}">${esc(tr(PTW_ST[w.status] || w.status))}</span>` + (PTW.expired(w, new Date()) ? ` <span class="badge bad">${esc(tr('منتهي الصلاحية'))}</span>` : '');
const ptwCols = (pj) => [{ t: 'الرقم', h: w => `<span class="num">${esc(w.no)}</span>` }, ...(pj ? [{ t: 'المشروع', h: w => esc(pj[w.project_id] || '') }] : []),
  { t: 'النوع', h: w => `<span data-nt>${esc(w.type_name)}</span>` }, { t: 'المنطقة', h: w => `<span data-nt>${esc(w.area)}</span>` }, { t: 'طالب التصريح', h: w => esc(uT(w.requested_name) || '') },
  { t: 'من', h: w => ptwT(w.valid_from) }, { t: 'إلى', h: w => ptwT(w.valid_to) }, { t: 'الحالة', h: ptwBadge }];

// the company's permit types: add, edit, stop; «الأنواع المقترحة» adds the suggestions the company has not got yet
function ptwTypes(types) {
  const d = modal(tr('أنواع تصاريح العمل'), `<p class="small muted">${esc(tr('قائمة المنشأة: الاسم وقائمة الاحتياطات التي تُنسخ إلى كل تصريح من هذا النوع. الأنواع المقترحة أمثلة عامة تعدّلها حسب أنظمة السلامة المعتمدة لديكم.'))}</p>
    ${tbl([{ t: 'النوع', h: t => `<span data-nt>${esc(t.name)}</span>` + (t.active ? '' : ` <span class="badge">${esc(tr('موقوف'))}</span>`) }, { t: 'الاحتياطات', r: 1, h: t => (t.checklist || []).length }], types, { onRow: true, page: false, search: false, empty: 'لا توجد أنواع بعد' })}
    <div class="row" style="gap:6px;margin-top:8px"><button type="button" class="btn pri" id="ptyn">${esc(tr('+ نوع'))}</button><button type="button" class="btn" id="ptys">${esc(tr('إضافة الأنواع المقترحة'))}</button></div>`, { wide: true });
  const form = t => modal(t ? uN(t.name) : tr('نوع تصريح'), `<div class="fg">${field('الاسم', inp('name', t ? t.name : '', 'required maxlength="100"'), 'wide')}
      ${field('الاحتياطات (بند في كل سطر)', `<textarea name="cl" rows="6" maxlength="6000">${esc((t ? t.checklist || [] : []).join('\n'))}</textarea>`, 'wide')}
      ${t ? field('الحالة', `<select name="active">${opt('true', tr('مستخدم'), String(t.active))}${opt('false', tr('موقوف'), String(t.active))}</select>`) : ''}</div>`,
    { onOk: async f => { await db.rpc('permit_type_save', { p_company: S.cid, p: { id: t ? t.id : null, name: f.name, checklist: String(f.cl || '').split('\n'), active: t ? f.active === 'true' : true } }); toast(tr('تم الحفظ')); route(); } });
  $('#ptyn', d).onclick = () => form(null);
  bindRows(d, types, form);
  $('#ptys', d).onclick = () => busy($('#ptys', d), async () => {
    const have = new Set(types.map(t => t.name));
    for (const [name, cl] of PTW_SUGGEST) if (!have.has(tr(name))) await db.rpc('permit_type_save', { p_company: S.cid, p: { name: tr(name), checklist: cl.map(x => tr(x)) } });
    d.close(); toast(tr('تمت الإضافة')); route(); });
}

// a new permit, or a draft edited: project (when not on a project page), type, area, work, requester, validity
async function ptwForm(w, projectId, projects) {
  const [types, em] = await Promise.all([db.get('work_permit_types', { company_id: 'eq.' + S.cid, order: 'name' }), namesMap().catch(() => ({}))]);
  const act = types.filter(t => t.active || (w && t.id === w.type_id));
  if (!act.length) { toast(tr('أضف نوع تصريح أولا')); if (ptwSafety() || can('proj')) ptwTypes(types); return; }
  const staff = Object.values(em).filter(e => !e.end_date || e.end_date >= today()).sort((a, b) => String(a.emp_no).localeCompare(String(b.emp_no)));
  const clOf = id => ((act.find(t => t.id === id) || {}).checklist || []);
  const d = modal(w ? w.no : tr('تصريح عمل جديد'), `<div class="fg">
      ${projectId ? '' : field('المشروع', `<select name="project" required>${none(w && w.project_id)}${(projects || []).map(p => opt(p.id, p.no + ' · ' + uN(p.name), w && w.project_id)).join('')}</select>`)}
      ${field('نوع التصريح', `<select name="type" id="ptwty" required>${act.map(t => opt(t.id, uN(t.name), w ? w.type_id : '')).join('')}</select>`)}
      ${field('المنطقة أو موقع العمل', inp('area', w ? w.area : '', 'required maxlength="200"'))}
      ${field('العمل المطلوب', `<textarea name="work" rows="2" maxlength="1000">${esc(w ? w.work || '' : '')}</textarea>`, 'wide')}
      ${staff.length ? field('طالب التصريح', `<select name="req">${none(w ? w.requested_by : '', tr('أنا'))}${staff.map(e => opt(e.id, uT(e.full_name) + ' (' + e.emp_no + ')', w ? w.requested_by : '')).join('')}</select>`) : ''}
      ${field('صالح من', `<input type="datetime-local" name="vf" required value="${ptwLocal(w ? w.valid_from : null)}">`)}
      ${field('صالح إلى', `<input type="datetime-local" name="vt" required value="${ptwLocal(w ? w.valid_to : Date.now() + 8 * 36e5)}">`)}
      ${field('الاحتياطات (بند في كل سطر)', `<textarea name="cl" id="ptwcl" rows="5" maxlength="6000">${esc((w ? (w.checklist || []).map(c => c.item) : clOf(act[0].id)).join('\n'))}</textarea>`, 'wide')}</div>
    <p class="small muted">${esc(tr('يعتمده مدير المشروع أو مسؤول السلامة، ولا يعتمد طالب التصريح تصريحه. يبدأ العمل بعد إكمال قائمة الاحتياطات وخلال مدة الصلاحية.'))}</p>`,
  { wide: true, onOk: async f => {
    const pid = projectId || f.project; if (!pid) throw new Error(tr('اختر المشروع'));
    await db.rpc('permit_save', { p_project: pid, p: { id: w ? w.id : null, type_id: f.type, area: f.area, work: f.work, requested_by: blank(f.req), valid_from: new Date(f.vf).toISOString(), valid_to: new Date(f.vt).toISOString(),
      checklist: String(f.cl || '').split('\n').map(x => x.trim()).filter(Boolean) } });
    toast(tr('تم الحفظ')); route(); } });
  if (!w) $('#ptwty', d).onchange = e => { $('#ptwcl', d).value = clOf(e.target.value).join('\n'); };
}

// one permit: details, the precautions to tick, and the next step
function ptwView(w, prj, projects) {
  const me = !!(prj && prj.manager_id && prj.manager_id === S.emp), approver = me || ptwSafety(), office = approver || has('owner', 'admin') || can('proj');
  // 0317: the requester or the account that wrote the permit does not approve it (owner/admin excepted), as permit_act checks
  const own = (w.created_by === S.session.user.id || (!!S.emp && w.requested_by === S.emp)) && !has('owner', 'admin');
  const exp = PTW.expired(w, new Date()), tick = (w.status === 'draft' || w.status === 'approved') && office;
  const d = modal(w.no + ' · ' + w.type_name, `<p>${ptwBadge(w)}</p>
    <div class="grid2 small"><div><b>${esc(tr('المشروع'))}</b>: ${esc(prj ? prj.no + ' · ' + uN(prj.name) : '')}</div><div><b>${esc(tr('المنطقة'))}</b>: <span data-nt>${esc(w.area)}</span></div>
      <div><b>${esc(tr('طالب التصريح'))}</b>: ${esc(uT(w.requested_name) || '')}</div><div><b>${esc(tr('الصلاحية'))}</b>: ${ptwT(w.valid_from)} ← ${ptwT(w.valid_to)}</div>
      ${w.approved_name ? `<div><b>${esc(tr(w.status === 'rejected' ? 'رفضه' : 'اعتمده'))}</b>: ${esc(uT(w.approved_name))} ${ptwT(w.approved_at)}</div>` : ''}${w.activated_at ? `<div><b>${esc(tr('بدأ العمل'))}</b>: ${ptwT(w.activated_at)}</div>` : ''}
      ${w.closed_at ? `<div><b>${esc(tr('أُغلق'))}</b>: ${ptwT(w.closed_at)}</div>` : ''}</div>
    ${w.work ? `<p class="small" data-nt>${esc(w.work)}</p>` : ''}${w.note ? `<p class="small muted"><b>${esc(tr('ملاحظة'))}</b>: <span data-nt>${esc(w.note)}</span></p>` : ''}
    <h3>${esc(tr('قائمة الاحتياطات'))}</h3>${(w.checklist || []).map((c, i) => `<label class="row small" style="gap:6px;margin:4px 0"><input type="checkbox" data-ptc="${i}" style="width:auto"${c.done ? ' checked' : ''}${tick ? '' : ' disabled'}> <span data-nt>${esc(c.item)}</span></label>`).join('')}
    ${exp ? `<div class="note">${esc(tr('انتهت مدة هذا التصريح: لا يستمر العمل به. أغلقه وأصدر تصريحا جديدا إن لزم.'))}</div>` : ''}
    <div class="row" style="gap:6px;flex-wrap:wrap;margin-top:10px">
      ${w.status === 'draft' && office ? `<button type="button" class="btn" id="ptwe">${esc(tr('تعديل'))}</button>` : ''}
      ${w.status === 'draft' && approver && !own ? `<button type="button" class="btn pri" id="ptwa">${esc(tr('اعتماد'))}</button>` : ''}
      ${(w.status === 'draft' || w.status === 'approved') && approver && !(w.status === 'approved' && exp) ? `<button type="button" class="btn" id="ptwr">${esc(tr('رفض'))}</button>` : ''}
      ${w.status === 'approved' && !exp && office ? `<button type="button" class="btn pri" id="ptws">${esc(tr('بدء العمل'))}</button>` : ''}
      ${(w.status === 'approved' || w.status === 'active') && office ? `<button type="button" class="btn" id="ptwc">${esc(tr('إغلاق التصريح'))}</button>` : ''}
      <button type="button" class="btn" id="ptwp">${esc(tr('طباعة'))}</button></div>`, { wide: true });
  const act = (a, note) => db.rpc('permit_act', { p_id: w.id, p_act: a, p_note: note || null }).then(() => { d.close(); toast(tr('تم')); route(); }).catch(e => toast(e.message));
  $$('[data-ptc]', d).forEach(x => x.onchange = () => db.rpc('permit_check', { p_id: w.id, p_idx: +x.dataset.ptc, p_done: x.checked }).then(cl => { w.checklist = cl; }).catch(e => { x.checked = !x.checked; toast(e.message); }));
  if ($('#ptwe', d)) $('#ptwe', d).onclick = () => ptwForm(w, w.project_id, projects);
  if ($('#ptwa', d)) $('#ptwa', d).onclick = () => busy($('#ptwa', d), () => act('approve'));
  if ($('#ptws', d)) $('#ptws', d).onclick = () => busy($('#ptws', d), () => act('activate'));
  if ($('#ptwr', d)) $('#ptwr', d).onclick = () => modal(tr('رفض التصريح'), field('السبب', inp('r', '', 'required maxlength="500"'), 'wide'), { ok: 'رفض', onOk: async f => { await db.rpc('permit_act', { p_id: w.id, p_act: 'reject', p_note: f.r }); toast(tr('تم')); route(); } });
  if ($('#ptwc', d)) $('#ptwc', d).onclick = () => modal(tr('إغلاق التصريح'), field('ملاحظة الإغلاق', inp('r', '', 'maxlength="500"'), 'wide'), { ok: 'إغلاق', onOk: async f => { await db.rpc('permit_act', { p_id: w.id, p_act: 'close', p_note: f.r }); toast(tr('تم')); route(); } });
  $('#ptwp', d).onclick = () => { const n = document.createElement('div');
    n.innerHTML = `<h2 style="text-align:center">${esc(tr('تصريح عمل في الموقع'))} <span class="num">${esc(w.no)}</span></h2>
      ${tbl([{ t: 'البند', h: x => esc(tr(x[0])) }, { t: '', h: x => x[1] }], [['المشروع', esc(prj ? prj.no + ' · ' + uN(prj.name) : '')], ['نوع التصريح', esc(w.type_name)], ['المنطقة', esc(uN(w.area))], ['العمل المطلوب', esc(w.work || '')],
        ['طالب التصريح', esc(uT(w.requested_name) || '')], ['صالح من', ptwT(w.valid_from)], ['صالح إلى', ptwT(w.valid_to)], ['الحالة', esc(tr(PTW_ST[w.status] || w.status))], ['اعتمده', esc(uT(w.approved_name) || '')]], { page: false, search: false })}
      <h3>${esc(tr('قائمة الاحتياطات'))}</h3><ul>${(w.checklist || []).map(c => `<li>${c.done ? '☑' : '☐'} ${esc(uT(c.item))}</li>`).join('')}</ul>
      <div style="display:flex;justify-content:space-between;margin-top:40px"><div>${esc(tr('طالب التصريح'))}: ____________</div><div>${esc(tr('المعتمد'))}: ____________</div></div>`;
    printBlock(n, tr('تصريح عمل') + ' ' + w.no); };
}

// project tab: its permits
async function prjPermitsTab(body, p) {
  const rows = await db.get('work_permits', { project_id: 'eq.' + p.id, order: 'created_at.desc' });
  const now = new Date(), exp = rows.filter(w => PTW.expired(w, now));
  body.innerHTML = `${exp.length ? `<div class="note">${esc(tr('تصاريح انتهت مدتها ولم تُغلق'))}: <b class="num">${exp.length}</b></div>` : ''}
    <div class="card"><div class="row" style="justify-content:space-between;align-items:center"><h2>${esc(tr('تصاريح العمل في الموقع'))}</h2>
      <div class="row" style="gap:6px">${ptwSafety() || can('proj') || has('owner', 'admin') ? `<button type="button" class="btn sm" id="ptwt">${esc(tr('أنواع التصاريح'))}</button>` : ''}${p.closed_at || p.status === 'cancelled' ? '' : `<button type="button" class="btn sm pri" id="ptwn">${esc(tr('+ تصريح عمل'))}</button>`}</div></div>
      ${tbl(ptwCols(null), rows, { onRow: true, page: false, empty: 'لا توجد تصاريح عمل لهذا المشروع' })}
      <p class="small muted">${esc(tr('مسودة ← معتمد ← جارٍ العمل ← مغلق، أو مرفوض. حوادث الموقع تُسجَّل في «السلامة المهنية».'))}</p></div>`;
  if ($('#ptwn', body)) $('#ptwn', body).onclick = () => ptwForm(null, p.id);
  if ($('#ptwt', body)) $('#ptwt', body).onclick = async () => ptwTypes(await db.get('work_permit_types', { company_id: 'eq.' + S.cid, order: 'name' }));
  bindRows(body, rows, w => ptwView(w, p));
}

// project tab: how many of its workers live where, and the housing cost it bears (no names: HR keeps who lives where)
async function prjHousingTab(body, p) {
  const x = await db.rpc('project_housing', { p_project: p.id });
  body.innerHTML = `<div class="grid" style="margin-bottom:14px"><div class="card kpi"><div class="muted small">${esc(tr('عمال المشروع المسكَّنون'))}</div><div class="v num">${n0(x.workers)}</div></div>
      <div class="card kpi"><div class="muted small">${esc(tr('تكلفة السكن الشهرية على المشروع'))}</div><div class="v num">${money(x.cost)}</div></div></div>
    <div class="card"><h2>${esc(tr('سكن عمال المشروع'))}</h2>${tbl([{ t: 'الوحدة', h: u => esc(uN(u.name)) + (u.dedicated ? ` <span class="badge ok">${esc(tr('مخصصة للمشروع'))}</span>` : '') }, { t: 'الموقع', h: u => esc(uN(u.location) || '') },
      { t: 'عمال المشروع', r: 1, h: u => `<span class="num">${u.workers}</span>` }, { t: 'الأسرّة', r: 1, h: u => `<span class="num">${u.beds}</span>` }, { t: 'الإيجار الشهري', r: 1, h: u => money(u.rent_month) }, { t: 'حصة المشروع', r: 1, h: u => money(u.cost) }],
      x.units || [], { page: false, search: false, empty: 'لا يوجد عمال مسكَّنون لهذا المشروع' })}
      <p class="small muted">${esc(tr('يُسكَّن العمال ويُحدَّد مشروعهم في «سكن العمال» لدى الموارد البشرية. حصة المشروع = الإيجار ÷ الأسرّة × أسرّة عماله، والوحدة المخصصة للمشروع يتحمل إيجارها كاملا عدا أسرّة عمال المشاريع الأخرى.'))}</p></div>`;
}

// every project's permits (safety role and project office), linked from #/safety
VIEWS['#/permits'] = async (page, arg, q) => {
  if (!(ptwSafety() || has('owner', 'admin') || can('proj'))) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const pf = (q && q.get('p')) || '', sf = (q && q.get('s')) || '';
  const [rows, projects] = await Promise.all([db.get('work_permits', { company_id: 'eq.' + S.cid, order: 'created_at.desc' }), db.rpc('proj_pick', { p_company: S.cid }).catch(() => [])]);
  const pj = {}; projects.forEach(p => pj[p.id] = p.no + ' · ' + p.name);
  const now = new Date(), exp = rows.filter(w => PTW.expired(w, now));
  const list = rows.filter(w => (!pf || w.project_id === pf) && (!sf || (sf === 'expired' ? PTW.expired(w, now) : w.status === sf)));
  page.innerHTML = `<div class="head"><div><a href="#/safety" class="small back">${esc(tr('السلامة المهنية'))}</a><h1>${esc(tr('تصاريح العمل في الموقع'))}</h1><div class="muted">${esc(tr('تصاريح الأعمال الخطرة في مواقع المشاريع: النوع والمنطقة والصلاحية والاحتياطات ومن اعتمدها.'))}</div></div>
      <div class="row"><button class="btn" id="ptwt">${esc(tr('أنواع التصاريح'))}</button><button class="btn pri" id="ptwn">${esc(tr('+ تصريح عمل'))}</button></div></div>
    <div class="grid" style="margin-bottom:14px">${[['جارٍ العمل', rows.filter(w => w.status === 'active' && !PTW.expired(w, now)).length], ['بانتظار الاعتماد', rows.filter(w => w.status === 'draft').length], ['منتهي الصلاحية ولم يُغلق', exp.length]]
      .map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num ${t.startsWith('منتهي') && v ? 'bad' : ''}">${v}</div></div>`).join('')}</div>
    <form id="ptwf" class="row" style="gap:6px;margin-bottom:10px;flex-wrap:wrap"><select name="p" aria-label="${esc(tr('المشروع'))}" style="max-width:280px"><option value="">${esc(tr('كل المشاريع'))}</option>${projects.map(p => opt(p.id, p.no + ' · ' + uN(p.name), pf)).join('')}</select>
      <select name="s" aria-label="${esc(tr('الحالة'))}" style="max-width:200px"><option value="">${esc(tr('كل الحالات'))}</option>${Object.entries(PTW_ST).map(([k, t]) => opt(k, tr(t), sf)).join('')}${opt('expired', tr('منتهي الصلاحية'), sf)}</select></form>
    <div class="card">${tbl(ptwCols(pj), list, { onRow: true, empty: 'لا توجد تصاريح عمل' })}</div>`;
  $$('#ptwf select', page).forEach(s => s.onchange = () => { const f = formData($('#ptwf', page)); location.hash = '#/permits?p=' + encodeURIComponent(f.p || '') + '&s=' + encodeURIComponent(f.s || ''); });
  $('#ptwn', page).onclick = () => ptwForm(null, null, projects);
  $('#ptwt', page).onclick = async () => ptwTypes(await db.get('work_permit_types', { company_id: 'eq.' + S.cid, order: 'name' }));
  bindRows(page, list, async w => { const p = (await db.get('projects', { id: 'eq.' + w.project_id, select: 'id,no,name,manager_id' }).catch(() => []))[0] || { id: w.project_id, no: '', name: pj[w.project_id] || '' }; ptwView(w, p, projects); });
};
