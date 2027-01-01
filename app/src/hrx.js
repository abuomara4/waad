'use strict';
/* ===== HR gaps of the department review (0297): screens loaded on their first visit (build.py LAZY_VIEWS) =====
   Organisation: #/positions (positions, approved / filled / vacant), #/jobhistory (job history with effective dates, scheduled changes),
                 #/grouptransfer (moving an employee to another company of the group)
   Performance:  #/perfsetup (one review form: self-review, mid-year, competencies and OKRs by weight; rating scale; calibration),
                 #/myperf (the employee's self-review, mid-year notes, his PIP; the reviewer's mid-year and competency ratings),
                 #/merit (merit matrix and the annual bonus plan), #/pip (performance improvement plans), #/idp (development plans,
                 training needs, training impact and cost)
   Recruiting:   #/offers (offer approval and acceptance by link), #/candhub (a candidate: checks, tests, booking link, former employee,
                 talent pool), #/talentpool, #/interviews (slots, booking, calendar files), #/recruitabroad, #/formeremps (rehire)
   People:       #/onboardplus (distributed onboarding tasks and templates), #/mytasks, #/preboard (before the first day),
                 #/family (dependants), #/licenses (professional licences)
   Saudization:  #/nitaqatplus (weights entered from Qiwa, the weekly average, a 12-month plan), #/hadaf (support programmes)
   Insight:      #/hranalytics, #/pulse (recurring pulse surveys, heat map by department, action plans) */
const hxNo = page => { page.innerHTML = `<div class="err">${esc(tr('غير مصرح'))}</div>`; };
const hxHead = (t, sub, btns = '') => `<div class="head"><div><h1>${esc(tr(t))}</h1>${sub ? `<div class="muted">${esc(tr(sub))}</div>` : ''}</div>${btns ? `<div class="row">${btns}</div>` : ''}</div>`;
const hxBtn = (id, t, c = '') => `<button type="button" class="btn ${c}" id="${id}">${esc(tr(t))}</button>`;
const hxB = (m, k) => { const [t, c] = m[k] || [k || '—', '']; return `<span class="badge ${c}">${esc(tr(t))}</span>`; };
const hxKpi = xs => `<div class="grid">${xs.map(([t, v, m, c]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num ${c || ''}">${m ? money(v) : esc(String(v == null ? '—' : v))}</div></div>`).join('')}</div>`;
const hxEmp = e => e ? `${esc(uT(e.full_name) || uN(e.name) || uT(e.employee) || '')} <span class="muted small num">${esc(e.emp_no || e.no || '')}</span>` : '—';
const hxOn = (root, id, fn) => { const b = $('#' + id, root); if (b) b.onclick = () => fn(b); };
const hxDo = (b, fn, msg) => busy(b, async () => { try { await fn(); if (msg) toast(tr(msg)); route(); } catch (e) { toast(e.message); } });
const hxActive = em => Object.values(em).filter(e => !e.end_date || e.end_date >= today());
const hxEmpSel = (list, sel, name = 'e', req = true) => `<select name="${name}"${req ? ' required' : ''}><option value="">—</option>${list.map(e => opt(e.id, (e.emp_no || '') + ' · ' + uT(e.full_name), sel)).join('')}</select>`;
const hxPick = (rows, sel, name, all = '—', lab = 'name') => `<select name="${name}"><option value="">${esc(tr(all))}</option>${rows.map(r => opt(r.id, r[lab] || uN(r.title) || uN(r.name) || '', sel)).join('')}</select>`;
const hxDate = (name, v, req) => `<input type="date" name="${name}" value="${esc(v || '')}"${req ? ' required' : ''}>`;
const hxNum = (name, v, extra = '') => inp(name, v == null ? '' : v, 'type="number" step="0.01" ' + extra);
const hxGet = (t, q = {}) => db.get(t, Object.assign({ company_id: 'eq.' + S.cid }, q)).catch(() => []);
const hxDepts = () => cache.hxd || (cache.hxd = hxGet('departments', { order: 'name', select: 'id,name,head_id' }));
const hxYear = q => +((q && q.get('y')) || new Date().getFullYear());
const hxTabs = (base, cur, list) => `<div class="tabs" style="flex-wrap:wrap">${list.map(([k, t]) => `<a class="tab${cur === k ? ' on' : ''}" href="${base}${base.includes('?') ? '&' : '?'}t=${k}">${esc(tr(t))}</a>`).join('')}</div>`;
// a private link for a candidate: copy it or send it on WhatsApp
async function hxShare(token, title, phone, msg, cand) {
  let held = {}; try { held = await contactHeld(cand, phone, ''); } catch (e) { held = { phone: true }; } if (held.phone) phone = '';   // 0358
  const url = hrxLink(token), text = (msg ? tr(msg) + '\n' : '') + url;
  const d = modal(tr(title), `<p class="small muted">${esc(tr('الرابط خاص بالمرشح ويظهر مرة واحدة؛ إنشاء رابط جديد يوقف القديم.'))}</p><input readonly id="hxu" value="${esc(url)}" dir="ltr">
    <div class="row" style="gap:8px;margin-top:10px;flex-wrap:wrap"><button type="button" class="btn" id="hxc">${esc(tr('نسخ الرابط'))}</button>${phone ? waBtn(phone, text, tr('إرسال واتساب'), 'btn wa') : ''}</div>${heldNote(held)}`, { ok: 'إغلاق' });
  $('#hxc', d).onclick = () => { navigator.clipboard && navigator.clipboard.writeText(url).then(() => toast(tr('نُسخ الرابط'))).catch(() => $('#hxu', d).select()); };
}

/* ======================= positions ======================= */
const HX_POS = { active: ['نشط', 'ok'], frozen: ['مجمّد', 'wait'], closed: ['مغلق', ''] };
VIEWS['#/positions'] = async page => {
  if (!(isHR() || hrCan('hr_emp') || hrCan('hr_recruit') || has('finance'))) return hxNo(page);
  const [x, ds, grades, jds, brs, ccs, em, plans] = await Promise.all([db.rpc('positions_report', { p_company: S.cid }), hxDepts(), hxGet('job_grades', { order: 'name', select: 'id,name' }),
    hxGet('job_descriptions', { order: 'title', select: 'id,title' }), hxGet('branches', { select: 'id,name' }), hxGet('cost_centers', { select: 'id,name,code' }), employeesMap(),
    hxGet('headcount_plans', { status: 'eq.approved', order: 'created_at.desc', select: 'id,title,positions,department_id,year' })]);
  const rows = x.rows || [], dm = Object.fromEntries(ds.map(d => [d.id, d.name])), edit = isHR();
  const tot = k => rows.filter(r => r.status === 'active').reduce((s, r) => s + n0(r[k]), 0);
  page.innerHTML = hxHead('المناصب والشواغر', 'المنصب مستقل عن شاغله: له رقم وقسم ودرجة وميزانية ومدير، ويبقى شاغرا عند خروج شاغله، ويُربط به التوظيف والإحلال. المعتمد = عدد المقاعد في المناصب النشطة.',
      edit ? hxBtn('psn', 'منصب جديد', 'pri') + (plans.length ? hxBtn('psp', 'من خطة القوى العاملة') : '') + hxBtn('psa', 'ربط موظف بمنصب') : '') +
    hxKpi([['المعتمد', tot('headcount')], ['المشغول', tot('filled')], ['الشاغر', tot('vacant'), 0, tot('vacant') ? 'bad' : ''], ['موظفون بلا منصب', x.unassigned || 0]]) +
    `<div class="card"><h2>${esc(tr('حسب القسم'))}</h2>${tbl([{ t: 'القسم', h: d => esc(dm[d.department_id] || tr('بلا قسم')) }, { t: 'المعتمد', r: 1, h: d => `<span class="num">${d.approved}</span>` },
      { t: 'المشغول', r: 1, h: d => `<span class="num">${d.filled}</span>` }, { t: 'الشاغر', r: 1, h: d => `<span class="num ${d.vacant ? 'bad' : ''}">${d.vacant}</span>` }], x.depts || [], { empty: 'لا توجد مناصب بعد' })}</div>
    <div class="card" id="pst">${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.code)}</span>` }, { t: 'المنصب', h: r => esc(uN(r.title)) + `<div class="muted small">${esc(dm[r.department_id] || '')}</div>` },
      { t: 'المعتمد', r: 1, h: r => `<span class="num">${r.headcount}</span>` }, { t: 'الشاغلون', h: r => (r.holders || []).map(h => esc(uN(h.name))).join('، ') || '—' },
      { t: 'الشاغر', r: 1, h: r => `<span class="num ${r.vacant ? 'bad' : ''}">${r.vacant}</span>` + (r.openings ? ` <span class="badge info">${esc(tr('وظيفة مفتوحة'))}</span>` : '') },
      ...(rows.some(r => r.cost != null) ? [{ t: 'الميزانية الشهرية', r: 1, h: r => r.budget_monthly ? money(r.budget_monthly) : '—' }, { t: 'التكلفة الفعلية', r: 1, h: r => money(r.cost) }] : []),
      { t: 'الحالة', h: r => hxB(HX_POS, r.status) }], rows, { onRow: edit, empty: 'لا توجد مناصب' })}</div>`;
  const box = p => modal(p ? uN(p.title) : tr('منصب جديد'), `<div class="fg">${field('رقم المنصب', inp('code', p ? p.code : '', 'required maxlength="30" dir="ltr"'))}${field('المسمى', inp('title', p ? p.title : '', 'required maxlength="120"'))}
      ${field('المسمى بالإنجليزية', inp('title_en', p ? p.title_en || '' : '', 'maxlength="120" dir="ltr"'))}${field('القسم', hxPick(ds, p && p.department_id, 'department_id'))}
      ${field('الدرجة', hxPick(grades, p && p.grade_id, 'grade_id'))}${field('الوصف الوظيفي', hxPick(jds, p && p.jd_id, 'jd_id', '—', 'title'))}${field('الفرع', hxPick(brs, p && p.branch_id, 'branch_id'))}
      ${field('مركز التكلفة', hxPick(ccs, p && p.cost_center_id, 'cost_center_id'))}${field('يتبع المنصب', hxPick(rows.filter(r => !p || r.id !== p.id).map(r => ({ id: r.id, name: r.code + ' · ' + r.title })), p && p.reports_to, 'reports_to'))}
      ${field('عدد المقاعد', inp('headcount', p ? p.headcount : 1, 'type="number" min="1" max="999" required'))}${field('الميزانية الشهرية', hxNum('budget_monthly', p ? p.budget_monthly : '', 'min="0"'))}
      ${field('الحالة', `<select name="status">${Object.entries(HX_POS).map(([k, [t]]) => opt(k, tr(t), p ? p.status : 'active')).join('')}</select>`)}${field('ملاحظة', inp('note', p ? p.note || '' : '', 'maxlength="500"'), 'wide')}</div>`,
    { onOk: async f => { await db.rpc('position_save', { p_company: S.cid, p_id: p ? p.id : null, p: f }); route(); } });
  hxOn(page, 'psn', () => box(null));
  if (edit) bindRows($('#pst', page), rows, box);
  hxOn(page, 'psp', () => modal(tr('من خطة القوى العاملة'), field('الخطة المعتمدة', `<select name="p" required>${plans.map(p => opt(p.id, `${p.year} · ${uN(p.title)} (${p.positions}) · ${dm[p.department_id] || ''}`)).join('')}</select>`, 'wide'),
    { ok: 'إنشاء المنصب', onOk: async f => { await db.rpc('position_from_plan', { p_plan: f.p }); route(); } }));
  hxOn(page, 'psa', () => !rows.some(r => r.status === 'active') ? toast(tr('أضف منصبا أولا، ثم اربط الموظف به')) : modal(tr('ربط موظف بمنصب'), `<div class="fg">${field('الموظف', hxEmpSel(hxActive(em)), 'wide')}${field('المنصب', `<select name="p" required>${rows.filter(r => r.status === 'active').map(r => opt(r.id, r.code + ' · ' + uN(r.title) + ' (' + tr('شاغر') + ' ' + r.vacant + ')')).join('')}</select>`, 'wide')}
      ${field('من تاريخ', hxDate('on', today(), 1))}<label class="row small wide" style="gap:6px"><input type="checkbox" name="sync" checked> ${esc(tr('نقل قسم المنصب ودرجته وفرعه ومركز تكلفته إلى ملف الموظف'))}</label>${field('السبب', inp('r', '', 'maxlength="300"'), 'wide')}</div>`,
    { onOk: async f => { await db.rpc('position_assign', { p_emp: f.e, p_pos: f.p, p_on: f.on, p_sync: !!f.sync, p_reason: f.r || null }); cache.emps = null; route(); } }));
};

/* ======================= job history with effective dates ======================= */
const HX_JH = { department_id: 'القسم', job_title: 'المسمى', grade_id: 'الدرجة', manager_id: 'المدير المباشر', branch_id: 'الفرع', cost_center_id: 'مركز التكلفة', position_id: 'المنصب', jd_id: 'الوصف الوظيفي' };
VIEWS['#/jobhistory'] = async (page, arg, q) => {
  // «زائدة» 2026-12-22: one employee's history is a tab of his file; the old address #/jobhistory/<id> opens it there
  if (arg) { location.replace('#/emp/' + arg + '?t=jobs'); return; }
  if (!isHR()) return hxNo(page);
  const [em, ds, grades, brs, ccs, pos, due] = await Promise.all([employeesMap(), hxDepts(), hxGet('job_grades', { select: 'id,name' }), hxGet('branches', { select: 'id,name' }),
    hxGet('cost_centers', { select: 'id,name' }), hxGet('positions', { select: 'id,code,title,status' }), hxGet('job_changes', { status: 'eq.scheduled', order: 'effective_on' })]);
  const nm = { department_id: Object.fromEntries(ds.map(d => [d.id, d.name])), grade_id: Object.fromEntries(grades.map(g => [g.id, g.name])), branch_id: Object.fromEntries(brs.map(b => [b.id, b.name])),
    cost_center_id: Object.fromEntries(ccs.map(c => [c.id, c.name])), position_id: Object.fromEntries(pos.map(p => [p.id, p.code + ' · ' + p.title])), manager_id: Object.fromEntries(Object.values(em).map(e => [e.id, e.full_name])) };
  const val = (k, v) => v == null || v === '' ? '—' : esc((nm[k] && nm[k][v]) || v);
  const desc = n => Object.entries(n || {}).map(([k, v]) => esc(tr(HX_JH[k] || k)) + ': ' + val(k, v)).join(' · ');
  page.innerHTML = hxHead('السجل الوظيفي والتغييرات المجدولة', 'كل تغيير في القسم أو المسمى أو الدرجة أو المدير أو الفرع أو مركز التكلفة أو المنصب يُحفظ بتاريخ نفاذه، والتغيير المستقبلي يسري تلقائيا في تاريخه.',
      hxBtn('jhn', 'جدولة تغيير', 'pri') + (due.some(c => c.effective_on <= today()) ? hxBtn('jha', 'تطبيق المستحق الآن') : '')) +
    `<div class="card"><div class="row" style="gap:8px">${field('الموظف', `<select id="jhe"><option value="">—</option>${Object.values(em).map(x => opt(x.id, x.emp_no + ' · ' + uT(x.full_name), '')).join('')}</select>`)}</div><p class="muted small">${esc(tr('سجل كل موظف في ملفه، تبويب «السجل الوظيفي».'))}</p></div>
    <div class="card"><h2>${esc(tr('تغييرات مجدولة'))}</h2><div id="jhd">${tbl([{ t: 'الموظف', h: c => hxEmp(em[c.employee_id]) }, { t: 'تاريخ النفاذ', h: c => fdate(c.effective_on) }, { t: 'التغيير', h: c => desc(c.new) },
      { t: 'السبب', h: c => esc(uN(c.reason) || '') }], due, { onRow: true, empty: 'لا توجد تغييرات مجدولة' })}</div></div>`;
  $('#jhe', page).onchange = ev => { if (ev.target.value) location.hash = '#/emp/' + ev.target.value + '?t=jobs'; };
  bindRows($('#jhd', page), due, c => modal(tr('إلغاء التغيير المجدول'), field('سبب الإلغاء', inp('n', '', 'maxlength="300" required'), 'wide'), { ok: 'إلغاء التغيير', onOk: async f => { await db.rpc('job_change_cancel', { p_id: c.id, p_note: f.n }); route(); } }));
  hxOn(page, 'jha', b => hxDo(b, () => db.rpc('job_changes_apply', { p_company: S.cid }).then(() => { cache.emps = null; }), 'طُبّقت التغييرات المستحقة'));
  const nw = q && q.get && q.get('new');
  const jhn = () => modal(tr('جدولة تغيير'), `<div class="fg">${field('الموظف', hxEmpSel(hxActive(em), nw || ''), 'wide')}${field('تاريخ النفاذ', hxDate('on', today(), 1))}
      ${field('القسم', hxPick(ds, '', 'department_id', 'بدون تغيير'))}${field('المسمى', inp('job_title', '', 'maxlength="120"'))}${field('الدرجة', hxPick(grades, '', 'grade_id', 'بدون تغيير'))}
      ${field('المدير المباشر', hxPick(Object.values(em).map(x => ({ id: x.id, name: x.full_name })), '', 'manager_id', 'بدون تغيير'))}${field('الفرع', hxPick(brs, '', 'branch_id', 'بدون تغيير'))}
      ${field('مركز التكلفة', hxPick(ccs, '', 'cost_center_id', 'بدون تغيير'))}${field('المنصب', hxPick(pos.filter(p => p.status === 'active').map(p => ({ id: p.id, name: p.code + ' · ' + p.title })), '', 'position_id', 'بدون تغيير'))}
      ${field('السبب', inp('reason', '', 'maxlength="500"'), 'wide')}<p class="muted small wide">${esc(tr('تاريخ اليوم أو قبله يُطبّق فورا، والتاريخ المستقبلي يسري تلقائيا في يومه. الراتب يتغير من «مراجعة الرواتب» أو ملف الموظف (سجل الرواتب).'))}</p></div>`,
    { onOk: async f => { const n = {}; Object.keys(HX_JH).forEach(k => { if (f[k]) n[k] = f[k]; }); if (!Object.keys(n).length) throw new Error(tr('حدد ما يتغير'));
      await db.rpc('job_change_schedule', { p_emp: f.e, p_on: f.on, p_new: n, p_reason: f.reason || null }); cache.emps = null; location.hash = '#/emp/' + f.e + '?t=jobs'; } });
  hxOn(page, 'jhn', jhn);
  if (nw) jhn();
};

/* ======================= one review form, rating scale and calibration ======================= */
VIEWS['#/perfsetup'] = async (page, arg) => {
  if (!(isHR() || hrCan('hr_disc'))) return hxNo(page);
  if (arg) return hxCal(page, arg);
  const [cycles, sess, ds] = await Promise.all([hxGet('review_cycles', { order: 'period_end.desc' }), hxGet('calibration_sessions', { order: 'created_at.desc' }), hxDepts()]);
  const co = S.company || {}, sc = co.perf_scale || {}, tg = co.perf_targets || { 1: 5, 2: 15, 3: 50, 4: 20, 5: 10 }, cm = Object.fromEntries(cycles.map(c => [c.id, c.name])), dm = Object.fromEntries(ds.map(d => [d.id, d.name]));
  page.innerHTML = hxHead('نموذج التقييم والمعايرة', 'تقييم ذاتي قبل تقييم المدير، ومراجعة منتصف العام، والنتيجة من الأهداف والجدارات والأهداف الرئيسية (OKRs) بأوزان كل دورة، ومقياس تقدير بأسماء المنشأة، وجلسات معايرة لكل قسم مقابل التوزيع المستهدف.') +
    `<div class="card"><h2>${esc(tr('إعداد الدورات'))}</h2><div id="pct">${tbl([{ t: 'الدورة', h: c => esc(uN(c.name)) }, { t: 'الفترة', h: c => `<span class="num">${fdate(c.period_start)} – ${fdate(c.period_end)}</span>` },
      { t: 'تقييم ذاتي', h: c => c.self_review ? '✓' : '—' }, { t: 'منتصف العام', h: c => fdate(c.mid_year) }, { t: 'الأوزان (أهداف/جدارات/OKRs)', h: c => `<span class="num">${c.w_goals}/${c.w_comp}/${c.w_okr}</span>` },
      { t: 'الحالة', h: c => badge(c.status === 'open' ? 'pending' : 'approved') }], cycles, { onRow: isHR(), empty: 'أنشئ دورة التقييم من «تقييم الأداء» أولا' })}</div></div>
    <div class="card"><h2>${esc(tr('مقياس التقدير والتوزيع المستهدف'))}</h2><form id="psf" class="fg">${[1, 2, 3, 4, 5].map(k => field(tr('التقدير') + ' ' + k, inp('l' + k, sc[k] || '', 'maxlength="40" placeholder="' + esc(tr(['', 'دون التوقعات بكثير', 'دون التوقعات', 'يحقق التوقعات', 'يفوق التوقعات', 'استثنائي'][k])) + '"')) + field(tr('المستهدف %') + ' ' + k, inp('t' + k, tg[k] == null ? '' : tg[k], 'type="number" min="0" max="100" step="0.5" required'))).join('')}
      ${isHR() ? `<div class="wide"><button class="btn pri">${esc(tr('حفظ'))}</button></div>` : ''}</form><p class="muted small">${esc(tr('التوزيع المستهدف سياسة منشأتك وليس شرطا نظاميا، ومجموعه 100%.'))}</p></div>
    <div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('جلسات المعايرة'))}</h2>${isHR() ? hxBtn('csn', 'جلسة جديدة', 'pri') : ''}</div><div id="cst">${tbl([{ t: 'الجلسة', h: s => esc(uN(s.title)) },
      { t: 'الدورة', h: s => esc(cm[s.cycle_id] || '') }, { t: 'القسم', h: s => esc(dm[s.department_id] || tr('كل المنشأة')) }, { t: 'الحالة', h: s => s.status === 'locked' ? `<span class="badge ok">${esc(tr('مقفلة'))}</span>` : `<span class="badge wait">${esc(tr('مفتوحة'))}</span>` }],
      sess, { onRow: true, empty: 'لا توجد جلسات' })}</div></div>`;
  bindRows($('#cst', page), sess, s => location.hash = '#/perfsetup/' + s.id);
  if (isHR()) bindRows($('#pct', page), cycles, c => modal(uN(c.name), `<div class="fg"><label class="row small wide" style="gap:6px"><input type="checkbox" name="self_review"${c.self_review ? ' checked' : ''}> ${esc(tr('يرسل الموظف تقييمه الذاتي قبل أن يرسل المدير تقييمه'))}</label>
      ${field('موعد مراجعة منتصف العام', hxDate('mid_year', c.mid_year))}${field('وزن الأهداف %', inp('w_goals', c.w_goals, 'type="number" min="1" max="100" required'))}${field('وزن الجدارات %', inp('w_comp', c.w_comp, 'type="number" min="0" max="99" required'))}
      ${field('وزن الأهداف الرئيسية (OKRs) %', inp('w_okr', c.w_okr, 'type="number" min="0" max="99" required'))}<p class="muted small wide">${esc(tr('مجموع الأوزان 100%. جزء لا يُقاس عند الموظف يوزَّع وزنه على الباقي. لا تتغير الأوزان بعد إرسال أي تقييم.'))}</p></div>`,
    { onOk: async f => { await db.rpc('perf_cycle_setup', { p_cycle: c.id, p: { self_review: !!f.self_review, mid_year: f.mid_year || null, w_goals: +f.w_goals, w_comp: +f.w_comp, w_okr: +f.w_okr } }); route(); } }));
  $('#psf', page).onsubmit = async ev => { ev.preventDefault(); const f = formData(ev.target), l = {}, t = {}; [1, 2, 3, 4, 5].forEach(k => { if (f['l' + k]) l[k] = f['l' + k]; t[k] = +f['t' + k]; });
    try { await db.rpc('perf_scale_set', { p_company: S.cid, p_labels: l, p_targets: t }); Object.assign(S.company, { perf_scale: l, perf_targets: t }); toast(tr('حُفظ')); } catch (e) { toast(e.message); } };
  hxOn(page, 'csn', () => modal(tr('جلسة معايرة جديدة'), `<div class="fg">${field('دورة التقييم', hxPick(cycles, '', 'c', '—'), 'wide')}${field('القسم', hxPick(ds, '', 'd', 'كل المنشأة'))}${field('العنوان', inp('t', '', 'maxlength="150"'))}</div>`,
    { onOk: async f => { if (!f.c) throw new Error(tr('اختر الدورة')); const id = await db.rpc('cal_session_create', { p_cycle: f.c, p_dept: blank(f.d), p_title: f.t || null, p_targets: null }); location.hash = '#/perfsetup/' + id; } }));
};
async function hxCal(page, id) {
  const x = await db.rpc('cal_view', { p_session: id }), s = x.session, open = s.status === 'open' && isHR(), rated = +x.rated || 0, tg = s.targets || {};
  page.innerHTML = `<div class="head"><div><a href="#/perfsetup" class="small back">${esc(tr('نموذج التقييم والمعايرة'))}</a><h1>${esc(uN(s.title))}</h1><div class="muted">${esc(x.cycle || '')} · ${esc(arCount(rated, 'موظف'))}</div></div>
      <div class="row">${open ? hxBtn('cll', 'إقفال الجلسة', 'pri') : `<span class="badge ok">${esc(tr('مقفلة'))}</span>`}</div></div>
    <div class="card"><h2>${esc(tr('التوزيع الفعلي مقابل المستهدف'))}</h2>${tbl([{ t: 'التقدير', h: k => `<span class="num">${k}</span> ${esc(((S.company || {}).perf_scale || {})[k] || '')}` },
      { t: 'المستهدف', r: 1, h: k => `<span class="num">${n0(tg[k])}% (${Math.round(rated * n0(tg[k]) / 100)})</span>` }, { t: 'الفعلي', r: 1, h: k => { const a = n0((x.actual || {})[k]); return `<span class="num">${rated ? Math.round(a * 100 / rated) : 0}% (${a})</span>`; } }], ['5', '4', '3', '2', '1'], { page: false, search: false })}</div>
    <div class="card" id="clt">${tbl([{ t: 'الموظف', h: r => hxEmp(r) + `<div class="muted small">${esc(uN(r.job_title) || '')}${r.mgr ? ' · ' + esc(r.mgr) : ''}</div>` }, { t: 'الحالة', h: r => badge(r.status === 'approved' ? 'approved' : r.status === 'submitted' ? 'pending' : 'draft') },
      { t: 'الذاتي', r: 1, h: r => r.self_overall || '—' }, { t: 'الأهداف/الجدارات/OKRs', h: r => `<span class="num small">${[r.goals_score, r.comp_score, r.okr_score].map(v => v == null ? '—' : v).join(' / ')}</span>` },
      { t: 'تقدير المدير', r: 1, h: r => r.overall == null ? '—' : `<span class="num">${r.overall}</span>` }, { t: 'بعد المعايرة', r: 1, h: r => r.calibrated == null ? '—' : `<b class="num">${r.calibrated}</b><div class="muted small">${esc(r.cal_reason || '')}</div>` }],
      x.rows, { onRow: open, empty: 'لا توجد تقييمات في هذا النطاق' })}</div>
    ${(x.changes || []).length ? `<div class="card"><h2>${esc(tr('سجل التعديلات'))}</h2>${tbl([{ t: 'الموظف', h: c => hxEmp(x.rows.find(r => r.id === c.review_id)) }, { t: 'من', r: 1, h: c => c.from == null ? '—' : c.from }, { t: 'إلى', r: 1, h: c => c.to }, { t: 'السبب', h: c => esc(uN(c.reason)) }], x.changes, { page: false })}</div>` : ''}`;
  if (open) bindRows($('#clt', page), x.rows, r => { if (!['submitted', 'approved'].includes(r.status)) return toast(tr('يُعاير التقييم بعد إرساله'));
    modal(tr('معايرة') + ': ' + uT(r.full_name), `<div class="fg">${field('التقدير بعد المعايرة', inp('v', r.calibrated == null ? r.overall : r.calibrated, 'type="number" min="1" max="5" step="0.01" required'))}${field('السبب (يُسجَّل)', inp('why', '', 'maxlength="500" required'), 'wide')}</div>`,
      { onOk: async f => { await db.rpc('cal_adjust', { p_session: id, p_review: r.id, p_rating: +f.v, p_reason: f.why }); route(); } }); });
  hxOn(page, 'cll', async () => { if (await confirmBox(tr('إقفال الجلسة'), tr('بعد الإقفال لا تتغير التقديرات المعايرة في هذه الجلسة.'), tr('إقفال'))) hxDo(null, () => db.rpc('cal_lock', { p_session: id })); });
}

/* ======================= the employee's self-review, mid-year notes and PIP; the reviewer's part ======================= */
VIEWS['#/myperf'] = async (page, arg) => {
  if (!S.emp) { page.innerHTML = noEmpNote(); return; }
  if (arg) return hxSelf(page, arg);
  const me = S.emp && S.myEmp ? S.myEmp.id : null;
  const [tasks, mine, pips, comps] = await Promise.all([db.rpc('my_perf_tasks', { p_company: S.cid }), me ? hxGet('reviews', { reviewer_id: 'eq.' + me, status: 'eq.draft', select: 'id,employee_id,cycle_id,mid_at,mid_note,comp' }) : [],
    me ? hxGet('pip_plans', { employee_id: 'eq.' + me, status: 'in.(active,extended)' }) : [], hxGet('competencies', { select: 'id,name', order: 'name' })]);
  const em = mine.length ? await employeesMap() : {};
  page.innerHTML = hxHead('تقييمي الذاتي', 'قيّم نفسك على أهدافك قبل تقييم مديرك، واطّلع على ملاحظات منتصف العام.') +
    `<div class="card"><h2>${esc(tr('تقييماتي المفتوحة'))}</h2><div id="mpt">${tbl([{ t: 'الدورة', h: t => esc(t.cycle) }, { t: 'التقييم الذاتي', h: t => t.self_review ? (t.self_at ? `<span class="badge ok">${esc(tr('أُرسل'))}</span>` : `<span class="badge wait">${esc(tr('مطلوب'))}</span>`) : '—' },
      { t: 'منتصف العام', h: t => t.mid_at ? (t.mid_emp_at ? `<span class="badge ok">${esc(tr('اطّلعت'))}</span>` : `<span class="badge wait">${esc(tr('ملاحظة جديدة'))}</span>`) : fdate(t.mid_year) }], tasks, { onRow: true, empty: 'لا توجد تقييمات مفتوحة' })}</div></div>
    ${pips.length ? `<div class="card"><h2>${esc(tr('خطة تحسين الأداء'))}</h2>${pips.map(p => `<p>${esc(uN(p.reason))} · <span class="num">${fdate(p.start_on)} – ${fdate(p.end_on)}</span></p><ol>${(p.goals || []).map(g => `<li>${esc(g.t || '')}${g.m ? ' — ' + esc(g.m) : ''}</li>`).join('')}</ol>
      ${p.emp_ack_at ? `<span class="badge ok">${esc(tr('اطّلعت'))}</span>` : `<button class="btn sm pri" data-pipack="${esc(p.id)}">${esc(tr('تأكيد الاطلاع'))}</button>`}`).join('<hr>')}</div>` : ''}
    ${mine.length ? `<div class="card"><h2>${esc(tr('تقييمات فريقي: منتصف العام والجدارات'))}</h2><div id="mpr">${tbl([{ t: 'الموظف', h: r => hxEmp(em[r.employee_id]) }, { t: 'منتصف العام', h: r => r.mid_at ? fdate(r.mid_at) : '—' },
      { t: 'الجدارات', h: r => Object.keys(r.comp || {}).length ? '✓' : '—' }], mine, { onRow: true })}</div></div>` : ''}`;
  bindRows($('#mpt', page), tasks, t => location.hash = '#/myperf/' + t.id);
  $$('[data-pipack]', page).forEach(b => b.onclick = () => modal(tr('تأكيد الاطلاع'), field('تعليقك (اختياري)', '<textarea name="c" rows="3" maxlength="1000"></textarea>'), { ok: 'تأكيد', onOk: async f => { await db.rpc('pip_ack', { p_pip: b.dataset.pipack, p_comment: f.c || null }); route(); } }));
  if (mine.length) bindRows($('#mpr', page), mine, r => { const d = modal(tr('تقييم') + ': ' + (uT((em[r.employee_id] || {}).full_name) || ''), `<h3>${esc(tr('ملاحظة منتصف العام'))}</h3>
      <textarea id="mpn" rows="3" maxlength="2000">${esc(r.mid_note || '')}</textarea><button type="button" class="btn sm" id="mpns">${esc(tr('حفظ الملاحظة'))}</button>
      ${comps.length ? `<h3>${esc(tr('تقدير الجدارات (1 إلى 5)'))}</h3><div class="fg">${comps.map(c => field(c.name, `<select name="c_${esc(c.id)}"><option value="">—</option>${[1, 2, 3, 4, 5].map(k => opt(k, k, (r.comp || {})[c.id])).join('')}</select>`)).join('')}</div>` : ''}`,
    { ok: comps.length ? 'حفظ الجدارات' : 'إغلاق', onOk: comps.length ? async f => { const v = {}; comps.forEach(c => { if (f['c_' + c.id]) v[c.id] = f['c_' + c.id]; }); await db.rpc('review_comp_save', { p_review: r.id, p_ratings: v }); route(); } : null });
    $('#mpns', d).onclick = () => busy($('#mpns', d), async () => { try { await db.rpc('review_mid_save', { p_review: r.id, p_note: $('#mpn', d).value }); toast(tr('حُفظ')); } catch (e) { toast(e.message); } }); });
};
async function hxSelf(page, id) {
  const r = await db.rpc('self_review_get', { p_review: id }), sg = r.self_goals || [], done = !!r.self_at || !r.cycle_open || r.status !== 'draft';
  const goals = (r.goals || []).length ? r.goals : [{ t: tr('الأداء العام') }];
  page.innerHTML = `<div class="head"><div><a href="#/myperf" class="small back">${esc(tr('تقييمي الذاتي'))}</a><h1>${esc(r.cycle)}</h1><div class="muted num">${fdate(r.period_start)} – ${fdate(r.period_end)}</div></div></div>
    ${r.mid_at ? `<div class="card"><h2>${esc(tr('ملاحظة منتصف العام من مديرك'))}</h2><p>${esc(r.mid_note || '')}</p>${r.mid_emp_at ? `<p class="muted small">${esc(tr('ردك'))}: ${esc(r.mid_emp_note || '')}</p>` : `<textarea id="mrn" rows="2" maxlength="1000" placeholder="${esc(tr('ردك (اختياري)'))}"></textarea><button class="btn sm" id="mra">${esc(tr('تأكيد الاطلاع'))}</button>`}</div>` : ''}
    ${r.self_review ? `<form class="card" id="srf"><h2>${esc(tr('تقييمي الذاتي'))}</h2>${goals.map((g, i) => `<div class="fg">${field((i + 1) + '. ' + (g.t || ''), `<select name="s${i}"${done ? ' disabled' : ''}><option value="">—</option>${[1, 2, 3, 4, 5].map(k => opt(k, k, (sg[i] || {}).s)).join('')}</select>`)}${field('تعليقي', inp('c' + i, (sg[i] || {}).c || '', 'maxlength="500"' + (done ? ' disabled' : '')))}</div>`).join('')}
      <div class="fg">${field('تقديري العام لنفسي', `<select name="o"${done ? ' disabled' : ''}><option value="">—</option>${[1, 2, 3, 4, 5].map(k => opt(k, k, r.self_overall)).join('')}</select>`)}${field('ما أنجزته وما أحتاجه', `<textarea name="cm" rows="3" maxlength="2000"${done ? ' disabled' : ''}>${esc(r.self_comment || '')}</textarea>`, 'wide')}</div>
      ${done ? `<div class="note">${esc(tr(r.self_at ? 'أُرسل تقييمك الذاتي.' : 'التقييم الذاتي مغلق.'))}</div>` : `<div class="row" style="gap:8px"><button type="button" class="btn" id="srs">${esc(tr('حفظ مسودة'))}</button><button class="btn pri">${esc(tr('إرسال لمديري'))}</button></div>`}</form>`
      : `<div class="note">${esc(tr('لا يطلب هذا التقييم تقييما ذاتيا.'))}</div>`}`;
  const save = submit => { const f = formData($('#srf', page)); return db.rpc('self_review_save', { p_review: id, p_goals: goals.map((g, i) => ({ t: g.t, s: f['s' + i] ? +f['s' + i] : null, c: f['c' + i] || null })),
    p_overall: f.o ? +f.o : null, p_comment: f.cm || null, p_submit: submit }); };
  hxOn(page, 'srs', b => hxDo(b, () => save(false), 'حُفظ'));
  if ($('#srf', page) && !done) $('#srf', page).onsubmit = async ev => { ev.preventDefault(); if (await confirmBox(tr('إرسال التقييم الذاتي'), tr('لا يُعدّل بعد الإرسال.'), tr('إرسال'))) hxDo(null, () => save(true), 'أُرسل'); };
  hxOn(page, 'mra', b => hxDo(b, () => db.rpc('review_mid_ack', { p_review: id, p_note: $('#mrn', page).value || null })));
}

/* ======================= merit matrix and the annual bonus plan ======================= */
const HX_BAND = { low: 'أقل من منتصف الدرجة', mid: 'حول منتصف الدرجة', high: 'أعلى من منتصف الدرجة' };
const HX_BP = { draft: ['مسودة', 'wait'], approved: ['معتمدة', 'ok'], paid: ['صُرفت', 'ok'], cancelled: ['ملغاة', ''] };
VIEWS['#/merit'] = async (page, arg, q) => {
  if (!(isHR() || hrCan('hr_pay'))) return hxNo(page);
  if (arg) return hxBonus(page, arg);
  const [mm, plans, srs, cycles, grades] = await Promise.all([hxGet('merit_matrix'), hxGet('bonus_plans', { order: 'year.desc,created_at.desc' }), hxGet('salary_reviews', { order: 'year.desc', select: 'id,title,year,status,budget_pct' }),
    hxGet('review_cycles', { order: 'period_end.desc', select: 'id,name' }), hxGet('job_grades', { order: 'name', select: 'id,name' })]);
  const cell = (r, b) => { const x = mm.find(m => m.rating === r && m.band === b); return x ? x.pct : ''; }, bands = (S.company || {}).merit_bands || { low: 0.9, high: 1.1 }, edit = isHR();
  page.innerHTML = hxHead('الزيادات والمكافأة السنوية', 'مصفوفة الزيادة حسب التقدير وموقع الراتب في الدرجة، تُطبَّق على مراجعة الرواتب السنوية ضمن ميزانيتها؛ وخطة مكافأة سنوية: نسبة مستهدفة حسب الدرجة × معامل أداء الفرد × معامل أداء المنشأة، بتناسب مدة الخدمة، ثم اعتماد وصرف في المسير.') +
    `<form class="card" id="mmf"><h2>${esc(tr('مصفوفة الزيادات (% من الأساسي)'))}</h2><div class="tw"><table><thead><tr><th>${esc(tr('التقدير'))}</th>${Object.values(HX_BAND).map(t => `<th>${esc(tr(t))}</th>`).join('')}</tr></thead><tbody>
      ${[5, 4, 3, 2, 1].map(r => `<tr><td class="num">${r}</td>${Object.keys(HX_BAND).map(b => `<td><input name="m_${r}_${b}" value="${esc(cell(r, b))}" type="number" step="0.1" min="0" max="100" style="width:80px"${edit ? '' : ' disabled'}></td>`).join('')}</tr>`).join('')}</tbody></table></div>
      <div class="fg">${field('حد «أقل من المنتصف» (نسبة الراتب إلى منتصف الدرجة)', hxNum('low', bands.low, 'min="0.5" max="1" required'))}${field('حد «أعلى من المنتصف»', hxNum('high', bands.high, 'min="1" max="2" required'))}</div>
      ${edit ? `<div class="row" style="gap:8px"><button class="btn pri">${esc(tr('حفظ المصفوفة'))}</button>${srs.some(s => s.status === 'open') ? hxBtn('mma', 'تطبيق على مراجعة الرواتب') : ''}</div>` : ''}</form>
    <div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('خطط المكافأة السنوية'))}</h2>${edit ? hxBtn('bpn', 'خطة جديدة', 'pri') : ''}</div><div id="bpt">${tbl([{ t: 'الخطة', h: p => esc(uN(p.title)) }, { t: 'السنة', h: p => `<span class="num">${p.year}</span>` },
      { t: 'النسبة المستهدفة', r: 1, h: p => `<span class="num">${p.target_pct}%</span>` }, { t: 'معامل المنشأة', r: 1, h: p => `<span class="num">${p.company_factor}%</span>` }, { t: 'الحالة', h: p => hxB(HX_BP, p.status) }], plans, { onRow: true, empty: 'لا توجد خطط' })}</div></div>`;
  $('#mmf', page).onsubmit = async ev => { ev.preventDefault(); const f = formData(ev.target), cells = [];
    [1, 2, 3, 4, 5].forEach(r => Object.keys(HX_BAND).forEach(b => { const v = f['m_' + r + '_' + b]; if (v !== '') cells.push({ rating: r, band: b, pct: +v }); }));
    try { await db.rpc('merit_matrix_set', { p_company: S.cid, p_cells: cells, p_low: +f.low, p_high: +f.high }); S.company.merit_bands = { low: +f.low, high: +f.high }; toast(tr('حُفظ')); } catch (e) { toast(e.message); } };
  hxOn(page, 'mma', () => modal(tr('تطبيق على مراجعة الرواتب'), `<div class="fg">${field('مراجعة الرواتب', `<select name="r" required>${srs.filter(s => s.status === 'open').map(s => opt(s.id, s.year + ' · ' + uN(s.title) + ' (' + s.budget_pct + '%)')).join('')}</select>`, 'wide')}
      ${field('دورة التقييم (التقدير المعتمد أو المعاير)', hxPick(cycles, '', 'c'), 'wide')}<label class="row small wide" style="gap:6px"><input type="checkbox" name="fit" checked> ${esc(tr('تخفيض النسب بالتساوي لتبقى ضمن ميزانية المراجعة'))}</label>
      <p class="muted small wide">${esc(tr('تُكتب النسب في بنود المراجعة كاقتراح، ويبقى اعتمادها في «مراجعة الرواتب السنوية». لا يتجاوز الراتب الجديد سقف الدرجة.'))}</p></div>`,
    { ok: 'تطبيق', onOk: async f => { if (!f.c) throw new Error(tr('اختر الدورة')); const x = await db.rpc('merit_apply', { p_review: f.r, p_cycle: f.c, p_fit: !!f.fit });
      toast(tr('حُدّث') + ' ' + x.lines + ' · ' + tr('بلا تقييم معتمد') + ' ' + x.skipped + ' · ' + tr('عند سقف الدرجة') + ' ' + x.capped + (x.factor < 1 ? ' · ' + tr('مُعدّلة للميزانية') : '')); } }));
  hxOn(page, 'bpn', () => hxPlanBox(null));
  bindRows($('#bpt', page), plans, p => location.hash = '#/merit/' + p.id);
};
async function hxPlanBox(p) {
  const [cycles, grades] = await Promise.all([hxGet('review_cycles', { order: 'period_end.desc', select: 'id,name' }), hxGet('job_grades', { order: 'name', select: 'id,name' })]);
  modal(p ? uN(p.title) : tr('خطة مكافأة جديدة'), `<div class="fg">${field('العنوان', inp('title', p ? p.title : '', 'required maxlength="150"'))}${field('السنة', inp('year', p ? p.year : new Date().getFullYear(), 'type="number" min="2020" max="2100" required'))}
      ${field('أساس الحساب', `<select name="base">${opt('basic', tr('الأساسي × 12'), p && p.base)}${opt('gross', tr('الأساسي والسكن والنقل × 12'), p && p.base)}</select>`)}${field('النسبة المستهدفة العامة %', hxNum('target_pct', p ? p.target_pct : 10, 'min="0" max="500" required'))}
      ${field('معامل أداء المنشأة %', hxNum('company_factor', p ? p.company_factor : 100, 'min="0" max="300" required'))}${field('دورة التقييم', hxPick(cycles, p && p.cycle_id, 'cycle_id', 'بدون (معامل الأداء 100%)'))}
      ${field('أقل مدة خدمة في السنة (أشهر)', inp('min_months', p ? p.min_months : 3, 'type="number" min="0" max="12"'))}<label class="row small" style="gap:6px"><input type="checkbox" name="prorate"${!p || p.prorate ? ' checked' : ''}> ${esc(tr('بتناسب أشهر الخدمة في السنة'))}</label>
      <div class="wide"><b class="small">${esc(tr('معامل الأداء لكل تقدير %'))}</b><div class="row" style="gap:6px">${[1, 2, 3, 4, 5].map(k => `<label class="small">${k} <input name="rf${k}" type="number" min="0" max="300" step="1" style="width:70px" value="${esc(p ? (p.rating_factors || {})[k] : [0, 0, 50, 100, 125, 150][k])}" required></label>`).join('')}</div></div>
      ${grades.length ? `<div class="wide"><b class="small">${esc(tr('نسبة مستهدفة خاصة بالدرجة % (اختياري)'))}</b><div class="fg">${grades.map(g => field(g.name, hxNum('g_' + g.id, p ? (p.grade_targets || {})[g.id] : '', 'min="0" max="500"'))).join('')}</div></div>` : ''}
      <p class="muted small wide">${esc(tr('المكافأة = الأساس × النسبة المستهدفة × معامل الأداء × معامل المنشأة × (أشهر الخدمة ÷ 12). معاملات الأداء الافتراضية مثال تعدّله المنشأة.'))}</p></div>`,
    { onOk: async f => { const rf = {}, gt = {}; [1, 2, 3, 4, 5].forEach(k => { rf[k] = +f['rf' + k]; }); grades.forEach(g => { if (f['g_' + g.id] !== '' && f['g_' + g.id] != null) gt[g.id] = +f['g_' + g.id]; });
      const id = await db.rpc('bonus_plan_save', { p_company: S.cid, p_id: p ? p.id : null, p: { title: f.title, year: +f.year, base: f.base, target_pct: +f.target_pct, company_factor: +f.company_factor, cycle_id: f.cycle_id || null,
        min_months: +f.min_months || 0, prorate: !!f.prorate, rating_factors: rf, grade_targets: gt } }); location.hash = '#/merit/' + id; } });
}
async function hxBonus(page, id) {
  const [[p], lines, em, runs] = await Promise.all([hxGet('bonus_plans', { id: 'eq.' + id }), hxGet('bonus_lines', { plan_id: 'eq.' + id }), employeesMap(), hxGet('payroll_runs', { status: 'eq.draft', select: 'id,year,month', order: 'year.desc,month.desc' })]);
  if (!p) { page.innerHTML = `<div class="err">${esc(tr('غير موجود'))}</div>`; return; }
  const draft = p.status === 'draft' && isHR(), amt = l => n0(l.override == null ? l.amount : l.override), tot = lines.reduce((s, l) => s + amt(l), 0);
  page.innerHTML = `<div class="head"><div><a href="#/merit" class="small back">${esc(tr('الزيادات والمكافأة السنوية'))}</a><h1>${esc(uN(p.title))} ${hxB(HX_BP, p.status)}</h1><div class="muted">${esc(arCount(lines.length, 'موظف'))} · ${esc(tr('الإجمالي'))} <b class="num">${money(tot)}</b></div></div>
    <div class="row">${draft ? hxBtn('bpe', 'تعديل الخطة') + hxBtn('bpc', 'احتساب', 'pri') + (lines.length ? hxBtn('bpa', 'اعتماد') : '') : ''}${p.status === 'approved' && payPrep() ? hxBtn('bpp', 'الصرف في مسير الشهر', 'pri') : ''}</div></div>
    <div class="card" id="blt">${tbl([{ t: 'الموظف', h: l => hxEmp(em[l.employee_id]) }, { t: 'الأساس السنوي', r: 1, h: l => money(l.base) }, { t: 'النسبة', r: 1, h: l => `<span class="num">${l.target_pct}%</span>` },
      { t: 'التقدير', r: 1, h: l => l.rating == null ? '—' : `<span class="num">${l.rating}</span>` }, { t: 'معامل الأداء', r: 1, h: l => l.perf_factor == null ? `<span class="badge wait">${esc(tr('بلا تقييم معتمد'))}</span>` : `<span class="num">${l.perf_factor}%</span>` },
      { t: 'الأشهر', r: 1, h: l => `<span class="num">${l.months}</span>` }, { t: 'المحسوب', r: 1, h: l => money(l.amount) }, { t: 'المعتمد', r: 1, h: l => '<b>' + money(amt(l)) + '</b>' + (l.note ? `<div class="muted small">${esc(uN(l.note))}</div>` : '') + (l.paid_run ? ' ✓' : '') }],
      lines, { onRow: draft, empty: 'اضغط «احتساب»' })}</div>`;
  hxOn(page, 'bpe', () => hxPlanBox(p));
  hxOn(page, 'bpc', b => hxDo(b, () => db.rpc('bonus_plan_calc', { p_plan: id })));
  hxOn(page, 'bpa', async b => { if (await confirmBox(tr('اعتماد الخطة'), tr('بعد الاعتماد لا تتغير المبالغ، وتُصرف في مسير الشهر.'), tr('اعتماد'))) hxDo(b, () => db.rpc('bonus_plan_approve', { p_plan: id })); });
  hxOn(page, 'bpp', () => modal(tr('الصرف في مسير الشهر'), field('المسير (مسودة)', `<select name="r" required>${runs.map(r => opt(r.id, r.month + '/' + r.year)).join('')}</select>`, 'wide'),
    { ok: 'صرف', onOk: async f => { const x = await db.rpc('bonus_plan_pay', { p_plan: id, p_run: f.r }); toast(tr('صُرف') + ' ' + x.paid + ((x.skipped || []).length ? ' · ' + tr('لم يُصرف') + ' ' + x.skipped.length : '')); route(); } }));
  if (draft) bindRows($('#blt', page), lines, l => modal(tr('تعديل المكافأة') + ': ' + (uT((em[l.employee_id] || {}).full_name) || ''), `<div class="fg">${field('المبلغ المعتمد (فارغ = المحسوب)', hxNum('o', l.override, 'min="0"'))}${field('السبب', inp('n', l.note || '', 'maxlength="300"'), 'wide')}</div>`,
    { onOk: async f => { await db.rpc('bonus_line_set', { p_plan: id, p_emp: l.employee_id, p_override: blank(f.o) == null ? null : +f.o, p_note: f.n || null }); route(); } }));
}

/* ======================= performance improvement plans ======================= */
const HX_PIP = { draft: ['مسودة', 'wait'], active: ['قائمة', 'info'], extended: ['ممددة', 'wait'], completed: ['أتمّها بنجاح', 'ok'], failed: ['لم تتحقق', 'bad'], cancelled: ['ملغاة', ''] };
const HX_PROG = { on_track: ['على المسار', 'ok'], at_risk: ['معرّض للتأخر', 'wait'], off_track: ['خارج المسار', 'bad'] };
VIEWS['#/pip'] = async (page, arg) => {
  if (!(isHR() || hrCan('hr_disc') || isMgr())) return hxNo(page);
  const [list, em] = await Promise.all([hxGet('pip_plans', { order: 'created_at.desc' }), employeesMap()]), hr = isHR() || hrCan('hr_disc');
  if (arg) {
    const p = list.find(x => x.id === arg); if (!p) { page.innerHTML = `<div class="err">${esc(tr('غير موجود'))}</div>`; return; }
    const ck = await hxGet('pip_checkins', { pip_id: 'eq.' + arg, order: 'on_date.desc' }), live = ['active', 'extended'].includes(p.status);
    page.innerHTML = `<div class="head"><div><a href="#/pip" class="small back">${esc(tr('خطط تحسين الأداء'))}</a><h1>${hxEmp(em[p.employee_id])} ${hxB(HX_PIP, p.status)}</h1><div class="muted numt">${fdate(p.start_on)} – ${fdate(p.end_on)} · ${esc(tr('متابعة كل'))} ${esc(arCount(p.check_every, 'يوم'))}</div></div>
      <div class="row">${p.status === 'draft' && isHR() ? hxBtn('ppe', 'تعديل') + hxBtn('pps', 'بدء الخطة', 'pri') : ''}${live ? hxBtn('ppc', 'متابعة دورية', 'pri') : ''}${(live || p.status === 'draft') && isHR() ? hxBtn('ppx', 'إغلاق بنتيجة') : ''}${hxBtn('ppp', 'طباعة')}</div></div>
      <div class="card" id="ppb"><p><b>${esc(tr('السبب'))}:</b> ${esc(uN(p.reason))}</p><ol>${(p.goals || []).map(g => `<li>${esc(g.t || '')}${g.m ? ` — <span class="muted">${esc(tr('المقياس'))}: ${esc(g.m)}</span>` : ''}${g.d ? ` <span class="num muted">(${fdate(g.d)})</span>` : ''}</li>`).join('')}</ol>
        ${p.support ? `<p><b>${esc(tr('الدعم المقدم'))}:</b> ${esc(p.support)}</p>` : ''}<p class="small">${esc(tr('إقرار الموظف'))}: ${p.emp_ack_at ? fdate(p.emp_ack_at) + (p.emp_comment ? ' — ' + esc(p.emp_comment) : '') : '—'}</p>
        ${p.outcome_note ? `<p><b>${esc(tr('النتيجة'))}:</b> ${esc(p.outcome_note)}</p>` : ''}</div>
      <div class="card"><h2>${esc(tr('المتابعات'))}</h2>${tbl([{ t: 'التاريخ', h: c => fdate(c.on_date) }, { t: 'التقدم', h: c => hxB(HX_PROG, c.progress) }, { t: 'الملاحظة', h: c => esc(uN(c.note) || '') }, { t: 'بواسطة', h: c => esc(uT(c.by_name) || '') }], ck, { empty: 'لا توجد متابعات' })}</div>`;
    hxOn(page, 'pps', b => hxDo(b, () => db.rpc('pip_start', { p_pip: arg })));
    hxOn(page, 'ppe', () => hxPipBox(p, em));
    hxOn(page, 'ppc', () => modal(tr('متابعة دورية'), `<div class="fg">${field('التقدم', `<select name="p">${Object.entries(HX_PROG).map(([k, [t]]) => opt(k, tr(t))).join('')}</select>`)}${field('الملاحظة', '<textarea name="n" rows="3" maxlength="1000" required></textarea>', 'wide')}</div>`,
      { onOk: async f => { await db.rpc('pip_checkin', { p_pip: arg, p_progress: f.p, p_note: f.n }); route(); } }));
    hxOn(page, 'ppx', () => modal(tr('إغلاق بنتيجة'), `<div class="fg">${field('النتيجة', `<select name="o">${['completed', 'extended', 'failed', 'cancelled'].map(k => opt(k, tr(HX_PIP[k][0]))).join('')}</select>`)}${field('نهاية جديدة (للتمديد)', hxDate('d', ''))}
        ${field('ملخص النتيجة', '<textarea name="n" rows="3" maxlength="1000" required></textarea>', 'wide')}<p class="muted small wide">${esc(tr('أي إجراء بعد الخطة (نقل، إنذار، إنهاء) يتم من مساره النظامي في وعد، ولا تنهي الخطة العقد وحدها.'))}</p></div>`,
      { onOk: async f => { await db.rpc('pip_close', { p_pip: arg, p_outcome: f.o, p_note: f.n, p_new_end: f.d || null }); route(); } }));
    hxOn(page, 'ppp', () => printBlock($('#ppb', page), tr('خطة تحسين الأداء')));
    return;
  }
  page.innerHTML = hxHead('خطط تحسين الأداء', 'أهداف واضحة بمقاييس وتواريخ، ودعم مقدم، ومتابعة دورية من المدير، وإقرار الموظف، ونتيجة: إتمام أو تمديد أو عدم تحقق.', hr ? hxBtn('ppn', 'خطة جديدة', 'pri') : '') +
    `<div class="card" id="ppt">${tbl([{ t: 'الموظف', h: p => hxEmp(em[p.employee_id]) }, { t: 'الفترة', h: p => `<span class="num">${fdate(p.start_on)} – ${fdate(p.end_on)}</span>` }, { t: 'الحالة', h: p => hxB(HX_PIP, p.status) },
      { t: 'إقرار الموظف', h: p => p.emp_ack_at ? '✓' : '—' }], list, { onRow: true, empty: 'لا توجد خطط' })}</div>`;
  bindRows($('#ppt', page), list, p => location.hash = '#/pip/' + p.id);
  hxOn(page, 'ppn', () => hxPipBox(null, em));
};
function hxPipBox(p, em) {
  const g = (p && p.goals) || [{}, {}, {}];
  modal(p ? tr('تعديل الخطة') : tr('خطة تحسين أداء جديدة'), `<div class="fg">${p ? '' : field('الموظف', hxEmpSel(hxActive(em)), 'wide')}${field('السبب', '<textarea name="reason" rows="2" maxlength="1000" required>' + esc(p ? uN(p.reason) : '') + '</textarea>', 'wide')}
    ${g.concat([{}]).slice(0, 5).map((x, i) => field(tr('الهدف') + ' ' + (i + 1), inp('g' + i, x.t || '', 'maxlength="300"')) + field(tr('المقياس'), inp('m' + i, x.m || '', 'maxlength="200"')) + field(tr('الموعد'), hxDate('d' + i, x.d || ''))).join('')}
    ${field('الدعم المقدم (تدريب، توجيه، أدوات)', '<textarea name="support" rows="2" maxlength="2000">' + esc(p ? p.support || '' : '') + '</textarea>', 'wide')}
    ${field('من', hxDate('start_on', p ? p.start_on : today(), 1))}${field('إلى', hxDate('end_on', p ? p.end_on : '', 1))}${field('المتابعة كل (يوما)', inp('check_every', p ? p.check_every : 14, 'type="number" min="7" max="60"'))}</div>`,
  { onOk: async f => { const goals = [0, 1, 2, 3, 4].map(i => ({ t: f['g' + i], m: f['m' + i] || null, d: f['d' + i] || null })).filter(x => x.t);
    const id = await db.rpc('pip_save', { p_company: S.cid, p_id: p ? p.id : null, p: { employee_id: p ? p.employee_id : f.e, reason: f.reason, goals, support: f.support || null, start_on: f.start_on, end_on: f.end_on, check_every: +f.check_every || 14 } });
    location.hash = '#/pip/' + id; route(); } });
}

/* ======================= development plans, training needs, training impact and cost ======================= */
const HX_IDP = { planned: ['مخطط', 'info'], in_progress: ['جارٍ', 'wait'], done: ['منجز', 'ok'], cancelled: ['ملغى', ''] };
const HX_ACT = { course: 'دورة إلكترونية', training: 'تدريب', project: 'مشروع أو مهمة', mentoring: 'توجيه وإرشاد', reading: 'قراءة', other: 'أخرى' };
VIEWS['#/idp'] = async (page, arg, q) => {
  if (!(isHR() || hrCan('hr_train') || isMgr())) return hxNo(page);
  const y = hxYear(q), t = (q && q.get('t')) || 'plans', base = '#/idp?y=' + y;
  const head = hxHead('خطط التطوير وأثر التدريب', 'خطة تطوير فردية من فجوات الجدارات والتقييم، وتحليل الاحتياج التدريبي على مستوى المنشأة، وأثر التدريب (رضا المتدرب، الاختبار القبلي والبعدي، الأثر على الأداء)، وتكلفة التدريب لكل موظف مقابل الميزانية.') +
    `<form id="iyf" class="row" style="gap:6px;margin-bottom:8px"><input type="number" name="y" value="${y}" min="2020" max="2100" style="width:90px" aria-label="${esc(tr('السنة'))}"><button class="btn">${esc(tr('عرض'))}</button></form>` +
    hxTabs(base, t, [['plans', 'الخطط الفردية'], ...(isHR() || hrCan('hr_train') ? [['tna', 'تحليل الاحتياج'], ['cost', 'الأثر والتكلفة']] : [])]);
  const yf = () => { $('#iyf', page).onsubmit = ev => { ev.preventDefault(); location.hash = '#/idp?t=' + t + '&y=' + formData(ev.target).y; }; };
  if (t === 'tna') {
    const rows = await db.rpc('tna_report', { p_company: S.cid, p_year: y });
    page.innerHTML = head + `<div class="card">${tbl([{ t: 'الجدارة', h: r => esc(uN(r.name)) + (r.category ? `<div class="muted small">${esc(uN(r.category))}</div>` : '') }, { t: 'قُيّم', r: 1, h: r => `<span class="num">${r.assessed}</span>` },
      { t: 'ضعيف (1-2)', r: 1, h: r => `<span class="num ${r.weak ? 'bad' : ''}">${r.weak}</span>` }, { t: 'المتوسط', r: 1, h: r => r.avg == null ? '—' : `<span class="num">${r.avg}</span>` },
      { t: 'في الخطط / منجز', r: 1, h: r => `<span class="num">${r.planned} / ${r.done}</span>` }, { t: 'الأقسام الأكثر احتياجا', h: r => Object.entries(r.depts || {}).sort((a, b) => b[1] - a[1]).slice(0, 3).map(([d, n]) => esc(d) + ' (' + n + ')').join('، ') || '—' },
      { t: 'دورات مقترحة', h: r => (r.courses || []).map(c => esc(uN(c.title))).join('، ') || '—' }], rows, { empty: 'لا توجد جدارات مقيّمة' })}</div>`;
    return yf();
  }
  if (t === 'cost') {
    const x = await db.rpc('training_cost_report', { p_company: S.cid, p_year: y }), em = await employeesMap();
    page.innerHTML = head + hxKpi([['تكلفة التدريب', x.cost_all, 1], ['الميزانية', x.budget_all || 0, 1], ['المتبقي', n0(x.budget_all) - n0(x.cost_all), 1, n0(x.budget_all) && n0(x.cost_all) > n0(x.budget_all) ? 'bad' : '']]) +
      `<div class="card"><h2>${esc(tr('أثر كل تدريب'))}</h2><div id="itt">${tbl([{ t: 'التدريب', h: r => esc(uN(r.title)) + `<div class="muted small num">${fdate(r.start)}</div>` }, { t: 'الحضور', r: 1, h: r => `<span class="num">${r.attendees}</span>` },
        { t: 'التكلفة', r: 1, h: r => money(r.cost) }, { t: 'الرضا / الملاءمة (من 5)', r: 1, h: r => `<span class="num">${r.sat == null ? '—' : r.sat} / ${r.rel == null ? '—' : r.rel}</span>` },
        { t: 'تحسن الاختبار', r: 1, h: r => r.gain == null ? '—' : `<span class="num">${r.gain}</span>` }, { t: 'الأثر على الأداء (من 5)', r: 1, h: r => r.impact == null ? '—' : `<span class="num">${r.impact}</span>` }], x.trainings || [], { onRow: isHR() || hrCan('hr_train'), empty: 'لا توجد تدريبات في هذه السنة' })}</div></div>
      <div class="card"><h2>${esc(tr('حسب القسم'))}</h2>${tbl([{ t: 'القسم', h: d => esc(uN(d.name)) }, { t: 'التكلفة', r: 1, h: d => money(d.cost) }, { t: 'الميزانية', r: 1, h: d => d.budget == null ? '—' : money(d.budget) }], x.depts || [], { page: false })}</div>
      <div class="card"><h2>${esc(tr('لكل موظف'))}</h2>${tbl([{ t: 'الموظف', h: r => esc(uN(r.name)) }, { t: 'التدريبات', r: 1, h: r => `<span class="num">${r.trainings}</span>` }, { t: 'الساعات', r: 1, h: r => `<span class="num">${r.hours}</span>` },
        { t: 'الدورات الإلكترونية', r: 1, h: r => `<span class="num">${r.courses}</span>` }, { t: 'التكلفة', r: 1, h: r => money(r.cost) }], x.employees || [], { empty: 'لا يوجد' })}</div>`;
    yf();
    bindRows($('#itt', page), x.trainings || [], async tr0 => { const att = await hxGet('training_attendees', { training_id: 'eq.' + tr0.id, select: 'employee_id,status' }), ev = await hxGet('training_evals', { training_id: 'eq.' + tr0.id }), evm = Object.fromEntries(ev.map(v => [v.employee_id, v]));
      const d = modal(uN(tr0.title), `<p class="muted small">${esc(tr('درجات الاختبار القبلي والبعدي، وأثر التدريب على أداء الموظف بعد عودته (يقدّره مديره أو الموارد البشرية).'))}</p>
        <div class="tw"><table><thead><tr><th>${esc(tr('الموظف'))}</th><th>${esc(tr('قبلي'))}</th><th>${esc(tr('بعدي'))}</th><th>${esc(tr('الأثر (1-5)'))}</th><th></th></tr></thead><tbody>${att.filter(a => a.status !== 'no_show' && a.status !== 'withdrawn').map(a => { const v = evm[a.employee_id] || {};
          return `<tr><td>${hxEmp(em[a.employee_id])}</td><td><input data-pre="${esc(a.employee_id)}" type="number" min="0" max="100" style="width:70px" value="${esc(v.pre_score == null ? '' : v.pre_score)}"></td><td><input data-post="${esc(a.employee_id)}" type="number" min="0" max="100" style="width:70px" value="${esc(v.post_score == null ? '' : v.post_score)}"></td>
            <td><select data-imp="${esc(a.employee_id)}"><option value="">—</option>${[1, 2, 3, 4, 5].map(k => opt(k, k, v.impact)).join('')}</select></td><td><button type="button" class="btn sm" data-sv="${esc(a.employee_id)}">${esc(tr('حفظ'))}</button></td></tr>`; }).join('')}</tbody></table></div>`, { ok: 'إغلاق' });
      $$('[data-sv]', d).forEach(b => b.onclick = () => busy(b, async () => { const e = b.dataset.sv, g = k => d.querySelector(`[data-${k}="${e}"]`).value;
        try { if (g('pre') !== '' || g('post') !== '') await db.rpc('training_scores_set', { p_training: tr0.id, p_emp: e, p_pre: g('pre') === '' ? null : +g('pre'), p_post: g('post') === '' ? null : +g('post') });
          if (g('imp')) await db.rpc('training_impact_set', { p_training: tr0.id, p_emp: e, p_impact: +g('imp'), p_note: null }); toast(tr('حُفظ')); } catch (er) { toast(er.message); } })); });
    return;
  }
  const [items, em, comps, courses, trs] = await Promise.all([hxGet('idp_items', { year: 'eq.' + y, order: 'created_at.desc' }), employeesMap(), hxGet('competencies', { select: 'id,name', order: 'name' }),
    hxGet('courses', { active: 'eq.true', select: 'id,title', order: 'title' }), hxGet('trainings', { select: 'id,title,start_date', order: 'start_date.desc', limit: 200 })]);
  const cm = Object.fromEntries(comps.map(c => [c.id, c.name])), can0 = isHR() || hrCan('hr_train') || isMgr();
  page.innerHTML = head + `<div class="row" style="gap:8px;margin-bottom:8px">${can0 ? hxBtn('idn', 'بند تطوير جديد', 'pri') + hxBtn('ids', 'اقتراح من الفجوات') : ''}</div>
    <div class="card" id="idt">${tbl([{ t: 'الموظف', h: i => hxEmp(em[i.employee_id]) }, { t: 'الجدارة', h: i => esc(cm[i.competency_id] || '—') }, { t: 'الإجراء', h: i => esc(tr(HX_ACT[i.action] || i.action)) + ': ' + esc(uN(i.title) || '') },
      { t: 'الموعد', h: i => fdate(i.due_on) }, { t: 'الحالة', h: i => hxB(HX_IDP, i.status) }], items, { onRow: can0, empty: 'لا توجد خطط تطوير لهذه السنة' })}</div>`;
  yf();
  const box = (i, pre) => { const v = i || pre || {}; const d = modal(i ? tr('بند تطوير') : tr('بند تطوير جديد'), `<div class="fg">${i ? '' : field('الموظف', hxEmpSel(hxActive(em), v.employee_id), 'wide')}${field('الجدارة', hxPick(comps, v.competency_id, 'competency_id'))}
      ${field('الفجوة', inp('gap', v.gap || '', 'maxlength="500"'), 'wide')}${field('نوع الإجراء', `<select name="action">${Object.entries(HX_ACT).map(([k, t0]) => opt(k, tr(t0), v.action || 'course')).join('')}</select>`)}${field('العنوان', inp('title', v.title || '', 'maxlength="200" required'))}
      ${field('دورة إلكترونية', hxPick(courses, v.course_id, 'course_id', '—', 'title'))}${field('تدريب', hxPick(trs, v.training_id, 'training_id', '—', 'title'))}${field('الموعد', hxDate('due_on', v.due_on))}
      ${field('الحالة', `<select name="status">${Object.entries(HX_IDP).map(([k, [t0]]) => opt(k, tr(t0), v.status || 'planned')).join('')}</select>`)}${field('ملاحظة', inp('note', v.note || '', 'maxlength="500"'), 'wide')}</div>
      ${i ? `<button type="button" class="btn sm" id="idd">${esc(tr('حذف'))}</button>` : ''}`, { onOk: async f => { await db.rpc('idp_save', { p_company: S.cid, p_id: i ? i.id : null, p: Object.assign({ year: y, employee_id: i ? i.employee_id : f.e }, f) }); route(); } });
    if (i) $('#idd', d).onclick = () => busy($('#idd', d), async () => { try { await db.rpc('idp_delete', { p_id: i.id }); d.close(); route(); } catch (e) { toast(e.message); } }); };
  hxOn(page, 'idn', () => box(null));
  bindRows($('#idt', page), items, i => box(i));
  hxOn(page, 'ids', () => modal(tr('اقتراح من الفجوات'), field('الموظف', hxEmpSel(hxActive(em)), 'wide'), { ok: 'اقتراح', onOk: async f => { const x = await db.rpc('idp_suggest', { p_emp: f.e });
    setTimeout(() => { const g = x.gaps || []; const d = modal(tr('الفجوات المقترحة'), (x.review && x.review.improvements ? `<p class="small"><b>${esc(tr('مجالات التحسين في آخر تقييم'))}:</b> ${esc(x.review.improvements)}</p>` : '') +
      (g.length ? g.map((c, k) => `<div class="card"><b>${esc(uN(c.name))}</b> <span class="muted small">${esc(tr('المستوى'))} ${c.level == null ? '—' : c.level}${c.required ? ' / ' + esc(tr('المطلوب')) + ' ' + c.required : ''}</span>
        <div class="small">${(c.courses || []).concat(c.trainings || []).map(x0 => esc(uN(x0.title))).join('، ') || esc(tr('لا توجد دورة مطابقة'))}</div><button type="button" class="btn sm" data-k="${k}">${esc(tr('إضافة إلى الخطة'))}</button></div>`).join('') : `<p class="muted">${esc(tr('لا توجد فجوات مسجلة'))}</p>`), { ok: 'إغلاق' });
      d.querySelectorAll('[data-k]').forEach(b => b.onclick = () => { const c = g[+b.dataset.k], co = (c.courses || [])[0], tn = (c.trainings || [])[0]; d.close();
        box(null, { employee_id: f.e, competency_id: c.competency_id, gap: c.name + (c.required ? ` (${c.level == null ? 0 : c.level} → ${c.required})` : ''), action: co ? 'course' : tn ? 'training' : 'other', title: (co || tn || {}).title || c.name, course_id: co && co.id, training_id: tn && tn.id }); }); }, 50); } }));
};

/* ======================= job offers: approval, link, acceptance, hiring ======================= */
const HX_OFR = { draft: ['مسودة', 'wait'], pending: ['بانتظار الاعتماد', 'wait'], approved: ['معتمد', 'ok'], sent: ['أُرسل للمرشح', 'info'], accepted: ['قبله المرشح', 'ok'], declined: ['اعتذر المرشح', 'bad'], expired: ['انتهت مدته', ''], withdrawn: ['سُحب', ''] };
const HX_WHY = { out_of_range: 'الأساسي خارج نطاق الدرجة', over_limit: 'فوق حد الاعتماد للمنشأة', over_budget: 'فوق ميزانية المنصب' };
VIEWS['#/offers'] = async (page, arg, q) => {
  if (!(isHR() || hrCan('hr_recruit') || has('finance'))) return hxNo(page);
  const [offers, cands, pos, grades] = await Promise.all([hxGet('job_offers', { order: 'created_at.desc', limit: 300 }), hxGet('candidates', { stage: 'not.in.(hired,rejected)', select: 'id,full_name,phone,is_saudi,gender,national_id,opening_id,stage,expected_salary', order: 'created_at.desc', limit: 500 }),
    hxGet('positions', { status: 'eq.active', select: 'id,code,title,grade_id,budget_monthly' }), hxGet('job_grades', { select: 'id,name,min_basic,max_basic', order: 'name' })]);
  const cm = Object.fromEntries(cands.map(c => [c.id, c])), rec = isHR() || hrCan('hr_recruit'), co = S.company || {};
  const one = arg && offers.find(o => o.id === arg);
  if (one) {
    const o = one, c = cm[o.candidate_id] || (await hxGet('candidates', { id: 'eq.' + o.candidate_id, select: 'id,full_name,phone,is_saudi,gender,national_id' }))[0] || {};
    const myTurn = o.status === 'pending' && ((o.needs || [])[0] === 'fin' ? has('owner', 'finance') : has('owner'));
    page.innerHTML = `<div class="head"><div><a href="#/offers" class="small back">${esc(tr('العروض الوظيفية'))}</a><h1>${esc(uT(c.full_name) || '')} ${hxB(HX_OFR, o.status)}</h1><div class="muted">${esc(uN(o.job_title))} · ${esc(tr('ينتهي'))} <span class="num">${fdate(o.expires_on)}</span></div></div>
      <div class="row">${rec && o.status === 'draft' ? hxBtn('ofe', 'تعديل') + hxBtn('ofs', 'إرسال للاعتماد', 'pri') : ''}${myTurn ? hxBtn('ofa', 'اعتماد', 'pri') + hxBtn('ofr', 'إعادة للتعديل') : ''}
        ${rec && ['approved', 'sent'].includes(o.status) ? hxBtn('ofl', o.status === 'sent' ? 'رابط جديد للمرشح' : 'إرسال الرابط للمرشح', 'pri') : ''}${rec && o.status === 'accepted' && !o.employee_id ? hxBtn('ofh', 'تعيين المرشح', 'pri') : ''}
        ${rec && ['draft', 'pending', 'approved', 'sent'].includes(o.status) ? hxBtn('ofw', 'سحب العرض') : ''}${hxBtn('ofp', 'طباعة')}</div></div>
      ${(o.reasons || []).length ? `<div class="note">${esc(tr('يحتاج اعتماد المالية ثم المدير العام'))}: ${o.reasons.map(r => esc(tr(HX_WHY[r] || r))).join('، ')}</div>` : ''}${o.decided_note ? `<div class="note">${esc(tr('ملاحظة الاعتماد'))}: ${esc(o.decided_note)}</div>` : ''}
      <div class="card" id="ofb"><div class="tw"><table><tbody>${[['الراتب الأساسي', money(o.basic)], ['بدل السكن', money(o.housing)], ['بدل النقل', money(o.transport)], ['بدلات أخرى', money(o.other_allow)],
        ['الإجمالي الشهري', '<b>' + money(n0(o.basic) + n0(o.housing) + n0(o.transport) + n0(o.other_allow)) + '</b>'], ['تاريخ المباشرة', fdate(o.start_on)], ['فترة التجربة (يوما)', o.probation_days || '—'],
        ['نوع العقد', esc(tr(o.contract_type === 'indefinite' ? 'غير محدد المدة' : 'محدد المدة')) + (o.contract_months ? ' · ' + esc(arCount(o.contract_months, 'شهر')) : '')], ['المزايا', esc(o.benefits || '—')],
        ['قبول المرشح', o.responded_at ? fdate(o.responded_at) + (o.signer_name ? ' · ' + esc(o.signer_name) : '') + (o.response_note ? ' · ' + esc(o.response_note) : '') : '—']].map(([k, v]) => `<tr><td>${esc(tr(k))}</td><td class="r">${v}</td></tr>`).join('')}</tbody></table></div></div>`;
    hxOn(page, 'ofe', () => hxOfferBox(o, cands, pos, grades));
    hxOn(page, 'ofs', b => busy(b, async () => { try { const x = await db.rpc('offer_submit', { p_offer: o.id }); toast(tr(x.status !== 'approved' ? 'أُرسل للاعتماد' : x.checked ? 'اعتُمد العرض: ضمن النطاق والحدود' : 'اعتُمد العرض. لا نطاق درجة ولا حد ولا ميزانية مسجلة ليُراجع عليها')); route(); } catch (e) { toast(e.message); } }));
    hxOn(page, 'ofa', b => hxDo(b, () => db.rpc('offer_decide', { p_offer: o.id, p_approve: true, p_note: null }), 'اعتُمد'));
    hxOn(page, 'ofr', () => modal(tr('إعادة للتعديل'), field('السبب', inp('n', '', 'required maxlength="300"'), 'wide'), { ok: 'إعادة', onOk: async f => { await db.rpc('offer_decide', { p_offer: o.id, p_approve: false, p_note: f.n }); route(); } }));
    hxOn(page, 'ofl', b => busy(b, async () => { try { const t = await db.rpc('offer_send', { p_offer: o.id }); hxShare(t, 'رابط العرض الوظيفي', c.phone, 'عرضنا الوظيفي لك، اطّلع عليه واقبله من الرابط:', c.id); } catch (e) { toast(e.message); } }));
    hxOn(page, 'ofw', () => modal(tr('سحب العرض'), field('السبب', inp('n', '', 'required maxlength="300"'), 'wide'), { ok: 'سحب', onOk: async f => { await db.rpc('offer_withdraw', { p_offer: o.id, p_note: f.n }); route(); } }));
    hxOn(page, 'ofh', async () => { const [ds, brF, em] = await Promise.all([hxDepts(), empBranchField(null, 'br'), employeesMap(true)]); modal(tr('تعيين المرشح'), `<div class="fg">${field('الرقم الوظيفي', inp('emp_no', '', 'required maxlength="20"'))}${field('تاريخ المباشرة', hxDate('hire_date', o.start_on, 1))}${hireAsk(c)}${field('القسم', hxPick(ds, '', 'department_id', 'قسم المنصب'))}
      ${brF.html}${field('المدير المباشر', `<select name="manager_id"><option value="">${esc(tr('مدير المنصب'))}</option>${hxActive(em).map(e => opt(e.id, uT(e.full_name) + ' (' + e.emp_no + ')')).join('')}</select>`)}</div>
      <p class="small muted">${esc(o.contract_type === 'indefinite' ? tr('يُسجَّل له العقد غير محدد المدة المتفق عليه في العرض، من تاريخ المباشرة.') : tr('يُسجَّل له العقد المتفق عليه في العرض من تاريخ المباشرة، ومدته بالأشهر') + ': ' + n0(o.contract_months))}</p>`,
      { ok: 'تعيين', onOk: async f => { await db.rpc('offer_hire', { p_offer: o.id, p_emp: Object.assign({ emp_no: f.emp_no, hire_date: f.hire_date, department_id: f.department_id || null, branch_id: f.br || null, manager_id: f.manager_id || null }, hireSaid(f, f.hire_date)) }); cache.emps = null; toast(tr('عُيّن المرشح')); route(); } }); });
    hxOn(page, 'ofp', () => printBlock($('#ofb', page), tr('العرض الوظيفي') + ' · ' + (c.full_name || '')));
    return;
  }
  page.innerHTML = hxHead('العروض الوظيفية', 'العرض ضمن نطاق الدرجة وميزانية المنصب وحد المنشأة يُعتمد مباشرة، وما يتجاوزها يعتمده المالية ثم المدير العام. يفتح المرشح رابطا خاصا فيقبل العرض باسمه أو يعتذر، ويُتابع انتهاء مدته.',
      (rec ? hxBtn('ofn', 'عرض جديد', 'pri') : '') + (has('owner', 'admin') ? hxBtn('ofm', 'حد الاعتماد') : '')) +
    `<div class="card" id="oft">${tbl([{ t: 'المرشح', h: o => esc(uT((cm[o.candidate_id] || {}).full_name) || '') }, { t: 'الوظيفة', h: o => esc(uN(o.job_title)) }, { t: 'الإجمالي', r: 1, h: o => money(n0(o.basic) + n0(o.housing) + n0(o.transport) + n0(o.other_allow)) },
      { t: 'ينتهي', h: o => fdate(o.expires_on) }, { t: 'الحالة', h: o => hxB(HX_OFR, o.status) + (o.status === 'pending' ? ` <span class="muted small">${esc(tr((o.needs || [])[0] === 'fin' ? 'المالية' : 'المدير العام'))}</span>` : '') }], offers, { onRow: true, empty: 'لا توجد عروض' })}</div>`;
  bindRows($('#oft', page), offers, o => location.hash = '#/offers/' + o.id);
  hxOn(page, 'ofn', () => hxOfferBox(null, cands, pos, grades, q && q.get('c')));
  hxOn(page, 'ofm', () => modal(tr('حد الاعتماد'), `<div class="fg">${field('الإجمالي الشهري الذي يحتاج فوقه اعتماد المالية والمدير العام', hxNum('l', co.offer_limit, 'min="0"'), 'wide')}<p class="muted small wide">${esc(tr('اتركه فارغا لعدم وضع حد. قرار المنشأة.'))}</p></div>`,
    { onOk: async f => { await db.rpc('offer_limit_set', { p_company: S.cid, p_limit: blank(f.l) == null ? null : +f.l }); S.company.offer_limit = blank(f.l) == null ? null : +f.l; } }));
  if (q && q.get('c') && rec) hxOfferBox(null, cands, pos, grades, q.get('c'));
};
function hxOfferBox(o, cands, pos, grades, cand) {
  const v = o || { expires_on: new Date(Date.now() + 10 * 864e5).toISOString().slice(0, 10), probation_days: 90, contract_type: 'fixed', contract_months: 12 };
  modal(o ? tr('تعديل العرض') : tr('عرض جديد'), `<div class="fg">${o ? '' : field('المرشح', `<select name="candidate_id" required><option value="">—</option>${cands.map(c => opt(c.id, uT(c.full_name), cand)).join('')}</select>`, 'wide')}
    ${field('المسمى', inp('job_title', v.job_title || '', 'required maxlength="120"'))}${field('المنصب', hxPick(pos.map(p => ({ id: p.id, name: p.code + ' · ' + p.title })), v.position_id, 'position_id'))}
    ${field('الدرجة', hxPick(grades.map(g => ({ id: g.id, name: g.name + (g.min_basic != null ? ` (${g.min_basic} – ${g.max_basic})` : '') })), v.grade_id, 'grade_id'))}
    ${field('الراتب الأساسي', hxNum('basic', v.basic, 'min="0" required'))}${field('بدل السكن', hxNum('housing', v.housing, 'min="0"'))}${field('بدل النقل', hxNum('transport', v.transport, 'min="0"'))}${field('بدلات أخرى', hxNum('other_allow', v.other_allow, 'min="0"'))}
    ${field('تاريخ المباشرة', hxDate('start_on', v.start_on))}${field('فترة التجربة (يوما)', inp('probation_days', v.probation_days == null ? '' : v.probation_days, 'type="number" min="0" max="180"'))}
    ${field('نوع العقد', `<select name="contract_type">${opt('fixed', tr('محدد المدة'), v.contract_type)}${opt('indefinite', tr('غير محدد المدة'), v.contract_type)}</select>`)}${field('مدة العقد (أشهر)', inp('contract_months', v.contract_months || '', 'type="number" min="1" max="120"'))}
    ${field('ينتهي العرض في', hxDate('expires_on', v.expires_on, 1))}${field('المزايا', '<textarea name="benefits" rows="2" maxlength="1000">' + esc(v.benefits || '') + '</textarea>', 'wide')}
    <p class="muted small wide">${esc(tr('تُنص فترة التجربة صراحة في العقد، ولا يزيد مجموعها في جميع الأحوال على 180 يوما (م53).'))}</p></div>`,
  { onOk: async f => { const id = await db.rpc('offer_save', { p_company: S.cid, p_id: o ? o.id : null, p: Object.assign({}, f, { candidate_id: o ? o.candidate_id : f.candidate_id }) }); location.hash = '#/offers/' + id; route();
    if (typeof profWageWarn === 'function') profWageWarn(f.job_title, f.basic, f.housing, (+f.basic || 0) + (+f.housing || 0) + (+f.transport || 0) + (+f.other_allow || 0), null); } });
}

/* ======================= a candidate: checks before hiring, tests, booking link, former employee, talent pool ======================= */
const HX_CK = { reference: 'معرِّف', employment: 'جهة عمل سابقة', education: 'المؤهل الدراسي', certificate: 'شهادة مهنية', license: 'رخصة مهنية', identity: 'الهوية', medical: 'الفحص الطبي', other: 'أخرى' };
const HX_CKS = { pending: ['قيد التحقق', 'wait'], verified: ['تم التحقق', 'ok'], failed: ['لم يثبت', 'bad'], na: ['لا ينطبق', ''] };
const HX_REH = { yes: ['يصلح لإعادة التوظيف', 'ok'], conditional: ['بشروط', 'wait'], no: ['لا يصلح', 'bad'] };
VIEWS['#/candhub'] = async (page, arg) => {
  if (!(isHR() || hrCan('hr_recruit'))) return hxNo(page);
  if (!arg) {
    const [cands, ops] = await Promise.all([hxGet('candidates', { stage: 'not.in.(hired,rejected)', order: 'created_at.desc', limit: 500, select: 'id,full_name,opening_id,stage,former_emp_id,pool,internal_emp' }), hxGet('job_openings', { select: 'id,title' })]);
    const om = Object.fromEntries(ops.map(o => [o.id, o.title]));
    page.innerHTML = hxHead('ملفات المرشحين', 'التحقق من المعرِّفين وجهات العمل والمؤهلات قبل التعيين، والاختبارات عبر رابط، وحجز المقابلة، وتنبيه الموظف السابق.') +
      `<div class="card" id="cht">${tbl([{ t: 'المرشح', h: c => esc(uT(c.full_name)) + (c.internal_emp ? ` <span class="badge info">${esc(tr('موظف حالي'))}</span>` : '') + (c.former_emp_id ? ` <span class="badge wait">${esc(tr('موظف سابق'))}</span>` : '') + (c.pool ? ` <span class="badge info">${esc(tr('في المخزون'))}</span>` : '') },
        { t: 'الوظيفة', h: c => esc(om[c.opening_id] || '—') }, { t: 'المرحلة', h: c => esc(tr(STAGES[c.stage] || c.stage)) }], cands, { onRow: true, empty: 'لا يوجد مرشحون' })}</div>`;
    bindRows($('#cht', page), cands, c => location.hash = '#/candhub/' + c.id);
    return;
  }
  const [[c], checks, tests, courses, former] = await Promise.all([hxGet('candidates', { id: 'eq.' + arg }), hxGet('candidate_checks', { candidate_id: 'eq.' + arg, order: 'created_at' }),
    hxGet('candidate_tests', { candidate_id: 'eq.' + arg, order: 'sent_at.desc' }), hxGet('courses', { active: 'eq.true', select: 'id,title', order: 'title' }), db.rpc('candidate_former', { p_cand: arg }).catch(() => null)]), noOffer = c && c.stage === 'offer' && !(await hxGet('job_offers', { candidate_id: 'eq.' + arg, select: 'id', limit: 1 }).catch(() => [1])).length;
  if (!c) { page.innerHTML = `<div class="err">${esc(tr('غير موجود'))}</div>`; return; }
  const cm = Object.fromEntries(courses.map(x => [x.id, x.title])), co = S.company || {};
  page.innerHTML = `<div class="head"><div><a href="#/candhub" class="small back">${esc(tr('ملفات المرشحين'))}</a><h1>${esc(uT(c.full_name))}</h1><div class="muted">${esc(tr(STAGES[c.stage] || c.stage))}${c.phone ? ' · <span class="num" dir="ltr">' + esc(c.phone) + '</span>' : ''}</div></div>
    <div class="row">${hxBtn('chs', 'رابط حجز المقابلة')}${courses.length ? hxBtn('cht2', 'إرسال اختبار') : ''}${hxBtn('chp', c.pool ? 'تعديل الحفظ في المخزون' : 'حفظ في مخزون المرشحين')}${hxBtn('cho', 'عرض وظيفي', 'pri')}</div></div>
    ${noOffer ? `<div class="note">${esc(tr('المرحلة «عرض وظيفي» ولم يُنشأ عرض بعد. أنشئه من «عرض وظيفي» أو أعد المرشح إلى مرحلته.'))}</div>` : ''}
    ${former && former.id ? `<div class="note">${esc(tr('موظف سابق'))}: ${esc(uN(former.name))} · ${esc(uN(former.job_title) || '')} · <span class="num">${fdate(former.hire_date)} – ${fdate(former.end_date)}</span> ${former.rehire ? hxB(HX_REH, former.rehire) : ''}${former.rehire_note ? ' — ' + esc(former.rehire_note) : ''}</div>` : ''}
    <div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('التحقق قبل التعيين'))}</h2><div class="row">${checks.length ? '' : hxBtn('chd', 'القائمة المعتادة')}${hxBtn('chn', 'بند تحقق')}</div></div>
      <div id="chk">${tbl([{ t: 'البند', h: k => esc(tr(HX_CK[k.kind] || k.kind)) + (k.name || k.org ? `<div class="muted small">${esc([k.name, k.org, k.contact].filter(Boolean).join(' · '))}</div>` : '') },
        { t: 'الحالة', h: k => hxB(HX_CKS, k.status) }, { t: 'النتيجة', h: k => esc(k.result || '') }], checks, { onRow: true, empty: 'لا توجد بنود تحقق' })}</div>
      ${isHR() ? `<label class="row small" style="gap:6px;margin-top:8px"><input type="checkbox" id="chr"${co.hire_checks_required ? ' checked' : ''}> ${esc(tr('لا يُعيَّن مرشح قبل اكتمال كل بنود التحقق (لكل المنشأة)'))}</label>` : ''}</div>
    <div class="card"><h2>${esc(tr('الاختبارات'))}</h2>${tbl([{ t: 'الاختبار', h: x => esc(cm[x.course_id] || '') }, { t: 'أُرسل', h: x => fdate(x.sent_at) }, { t: 'الموعد النهائي', h: x => fdate(x.due_at) },
      { t: 'النتيجة', h: x => x.taken_at ? `<span class="num">${x.score}/${x.total} (${x.pct}%)</span> ${x.passed ? `<span class="badge ok">${esc(tr('ناجح'))}</span>` : `<span class="badge bad">${esc(tr('لم ينجح'))}</span>`}` : '—' }], tests, { empty: 'لا توجد اختبارات' })}</div>`;
  const ckBox = k => modal(k ? tr(HX_CK[k.kind] || k.kind) : tr('بند تحقق'), `<div class="fg">${field('النوع', `<select name="kind">${Object.entries(HX_CK).map(([x, t]) => opt(x, tr(t), k ? k.kind : 'reference')).join('')}</select>`)}
      ${field('الاسم', inp('name', k ? k.name || '' : '', 'maxlength="150"'))}${field('الجهة', inp('org', k ? k.org || '' : '', 'maxlength="150"'))}${field('وسيلة التواصل', inp('contact', k ? k.contact || '' : '', 'maxlength="150"'))}
      ${field('الحالة', `<select name="status">${Object.entries(HX_CKS).map(([x, [t]]) => opt(x, tr(t), k ? k.status : 'pending')).join('')}</select>`)}${field('النتيجة', '<textarea name="result" rows="2" maxlength="1000">' + esc(k ? k.result || '' : '') + '</textarea>', 'wide')}</div>
      ${k ? `<button type="button" class="btn sm" id="ckd">${esc(tr('حذف'))}</button>` : ''}`, { onOk: async f => { await db.rpc('cand_check_save', { p_cand: arg, p_id: k ? k.id : null, p: f }); route(); } });
  bindRows($('#chk', page), checks, k => { const d = ckBox(k); $('#ckd', d).onclick = () => busy($('#ckd', d), async () => { try { await db.rpc('cand_check_delete', { p_id: k.id }); d.close(); route(); } catch (e) { toast(e.message); } }); });
  hxOn(page, 'chn', () => ckBox(null));
  hxOn(page, 'chd', b => hxDo(b, () => db.rpc('cand_checks_default', { p_cand: arg })));
  if ($('#chr', page)) $('#chr', page).onchange = async ev => { try { await db.rpc('hire_checks_set', { p_company: S.cid, p_on: ev.target.checked }); S.company.hire_checks_required = ev.target.checked; toast(tr('حُفظ')); } catch (e) { toast(e.message); ev.target.checked = !ev.target.checked; } };
  hxOn(page, 'chs', () => modal(tr('رابط حجز المقابلة'), field('صلاحية الرابط (أيام)', inp('d', 5, 'type="number" min="1" max="30"')), { ok: 'إنشاء الرابط', onOk: async f => { const t = await db.rpc('slot_link', { p_cand: arg, p_days: +f.d || 5 });
    setTimeout(() => hxShare(t, 'رابط حجز المقابلة', c.phone, 'اختر موعد مقابلتك من الرابط:'), 50); } }));
  hxOn(page, 'cht2', () => modal(tr('إرسال اختبار'), `<div class="fg">${field('الاختبار (دورة إلكترونية بأسئلة)', `<select name="c" required>${courses.map(x => opt(x.id, uN(x.title))).join('')}</select>`, 'wide')}${field('المهلة (أيام)', inp('d', 3, 'type="number" min="1" max="30"'))}</div>`,
    { ok: 'إنشاء الرابط', onOk: async f => { const t = await db.rpc('cand_test_send', { p_cand: arg, p_course: f.c, p_days: +f.d || 3 }); setTimeout(() => hxShare(t, 'رابط الاختبار', c.phone, 'رابط الاختبار الخاص بك:'), 50); } }));
  hxOn(page, 'chp', () => modal(tr('حفظ في مخزون المرشحين'), `<div class="fg">${field('مدة الحفظ (أشهر)', inp('m', 12, 'type="number" min="1" max="24" required'))}${field('المهارات (مفصولة بفواصل)', inp('s', (c.skills || []).join('، '), 'maxlength="1000"'), 'wide')}
      <p class="muted small wide">${esc(tr('يُطلب من المرشح الموافقة على الاحتفاظ ببياناته ومدتها (نظام حماية البيانات الشخصية)، وتُحذف بعد انتهاء المدة.'))}</p></div>`,
    { onOk: async f => { await db.rpc('pool_add', { p_cand: arg, p_months: +f.m, p_skills: snSplit(f.s) }); route(); } }));
  hxOn(page, 'cho', () => { location.hash = '#/offers?c=' + arg; });
};

/* ======================= the talent pool (with the candidate's consent) ======================= */
VIEWS['#/talentpool'] = async (page, arg, q) => {
  if (!(isHR() || hrCan('hr_recruit'))) return hxNo(page);
  const qq = (q && q.get('q')) || '', sk = (q && q.get('s')) || '';
  const [rows, ops, exp] = await Promise.all([db.rpc('pool_search', { p_company: S.cid, p_q: qq || null, p_skills: snSplit(sk) }), hxGet('job_openings', { status: 'eq.open', select: 'id,title' }), db.rpc('pool_expired', { p_company: S.cid }).catch(() => 0)]);
  page.innerHTML = hxHead('مخزون المرشحين', 'المرشحون الجيدون غير المختارين يُحفظون بموافقتهم ومدة محددة، ويُبحث فيهم بالمهارات عند فتح وظيفة جديدة. أضف مرشحا من «ملفات المرشحين».',
      hxBtn('tpc', 'ملفات المرشحين') + (exp ? hxBtn('tpx', 'حذف المنتهية مدتهم (' + exp + ')') : '')) +
    `<form id="tpf" class="row card" style="gap:8px">${field('بحث', inp('q', qq, 'maxlength="100"'))}${field('المهارات (مفصولة بفواصل)', inp('s', sk, 'maxlength="300"'))}<button class="btn pri">${esc(tr('بحث'))}</button></form>
    <div class="card" id="tpt">${tbl([{ t: 'المرشح', h: r => esc(uN(r.name)) + (r.former ? ` <span class="badge wait">${esc(tr('موظف سابق'))}</span>` : '') + `<div class="muted small">${esc(r.opening || '')}</div>` },
      { t: 'المهارات', h: r => (r.skills || []).map(s => `<span class="badge">${esc(s)}</span>`).join(' ') + (sk ? ` <span class="muted small num">(${r.match})</span>` : '') },
      { t: 'التقييم', r: 1, h: r => r.cv_score == null ? (r.rating || '—') : `<span class="num">${r.cv_score}%</span>` }, { t: 'حتى', h: r => fdate(r.until) },
      { t: 'الموافقة', h: r => r.consent ? `<span class="badge ok">${esc(tr('موافق'))}</span>` : `<span class="badge wait">${esc(tr('بانتظار الموافقة'))}</span>` }], rows, { onRow: true, empty: 'لا يوجد مرشحون في المخزون' })}</div>`;
  $('#tpf', page).onsubmit = ev => { ev.preventDefault(); const f = formData(ev.target); location.hash = '#/talentpool?q=' + encodeURIComponent(f.q) + '&s=' + encodeURIComponent(f.s); };
  hxOn(page, 'tpc', () => { location.hash = '#/candhub'; });
  hxOn(page, 'tpx', async b => { if (await confirmBox(tr('حذف المنتهية مدتهم'), tr('تُحذف بيانات المرشحين الذين انتهت مدة حفظهم نهائيا ولا يمكن استرجاعها.'), tr('حذف'))) hxDo(b, () => db.rpc('pool_purge', { p_company: S.cid }), 'حُذفت'); });
  bindRows($('#tpt', page), rows, r => { const d = modal(uN(r.name), `<div class="row" style="gap:8px;flex-wrap:wrap">${r.consent ? '' : `<button type="button" class="btn" id="tpl">${esc(tr('رابط طلب الموافقة'))}</button><button type="button" class="btn" id="tpr">${esc(tr('تسجيل موافقة مكتوبة'))}</button>`}
      <button type="button" class="btn" id="tpo">${esc(tr('ملف المرشح'))}</button><button type="button" class="btn" id="tprm">${esc(tr('إخراج من المخزون'))}</button></div>
      ${ops.length ? `<div class="fg" style="margin-top:10px">${field('ترشيح لوظيفة مفتوحة', `<select name="o"><option value="">—</option>${ops.map(o => opt(o.id, uN(o.title))).join('')}</select>`, 'wide')}</div>` : ''}`,
    { ok: ops.length ? 'ترشيح' : 'إغلاق', onOk: ops.length ? async f => { if (!f.o) throw new Error(tr('اختر الوظيفة')); await db.rpc('pool_attach', { p_cand: r.id, p_opening: f.o }); toast(tr('أُضيف المرشح للوظيفة')); route(); } : null });
    const on = (id, fn) => { const b = $('#' + id, d); if (b) b.onclick = () => busy(b, async () => { try { await fn(); } catch (e) { toast(e.message); } }); };
    on('tpl', async () => { const t = await db.rpc('pool_consent_link', { p_cand: r.id }); d.close(); hxShare(t, 'رابط طلب الموافقة', r.phone, 'نرغب بالاحتفاظ ببياناتك لفرص قادمة، وافق أو ارفض من الرابط:'); });
    on('tpr', async () => { await db.rpc('pool_consent_record', { p_cand: r.id, p_how: tr('موافقة مكتوبة') }); d.close(); route(); });
    on('tpo', async () => { d.close(); location.hash = '#/candhub/' + r.id; });
    on('tprm', async () => { await db.rpc('pool_remove', { p_cand: r.id }); d.close(); route(); }); });
};

/* ======================= interview slots and booking ======================= */
VIEWS['#/interviews'] = async (page, arg, q) => {
  const rec = isHR() || hrCan('hr_recruit');
  const mine = await db.rpc('my_interviews', { p_company: S.cid }).catch(() => []);
  const when = t => new Date(t).toLocaleString(dLoc('ar-SA-u-nu-latn'), { timeZone: 'Asia/Riyadh', weekday: 'short', day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' });
  const myCard = `<div class="card"><h2>${esc(tr('مقابلاتي القادمة'))}</h2><div id="ivm">${tbl([{ t: 'الموعد', h: s => `<span class="num">${esc(when(s.starts_at))}</span>` }, { t: 'المرشح', h: s => esc(s.candidate || '') }, { t: 'الوظيفة', h: s => esc(uN(s.job) || '') },
    { t: 'النوع', h: s => esc(tr(HRX_MODE[s.mode] || s.mode)) + (s.place ? ' · ' + esc(uN(s.place)) : '') }], mine, { onRow: true, empty: 'لا توجد مقابلات قادمة' })}</div></div>`;
  if (!rec) { page.innerHTML = hxHead('مقابلاتي', '') + myCard; bindRows($('#ivm', page), mine, s => hrxIcs(s.starts_at, s.minutes, tr('مقابلة') + ': ' + (s.candidate || ''), s.place || s.link || '')); return; }
  const ops = await hxGet('job_openings', { status: 'eq.open', select: 'id,title', order: 'created_at.desc' }), op = (q && q.get('o')) || (ops[0] || {}).id;
  const [slots, cands, em] = op ? await Promise.all([hxGet('interview_slots', { opening_id: 'eq.' + op, order: 'starts_at', starts_at: 'gte.' + new Date(Date.now() - 864e5).toISOString() }),
    hxGet('candidates', { opening_id: 'eq.' + op, stage: 'not.in.(hired,rejected)', select: 'id,full_name,phone' }), employeesMap()]) : [[], [], {}];
  const cm = Object.fromEntries(cands.map(c => [c.id, c]));
  page.innerHTML = hxHead('مواعيد المقابلات', 'أضف أوقات المقابِلين المتاحة، وأرسل للمرشح رابطا يختار منه موعده، ونزّل ملف التقويم للمقابِل والمرشح.', op ? hxBtn('ivn', 'إضافة مواعيد', 'pri') : '') +
    `<div class="card">${field('الوظيفة', `<select id="ivo">${ops.map(o => opt(o.id, uN(o.title), op)).join('')}</select>`)}<div id="ivt">${tbl([{ t: 'الموعد', h: s => `<span class="num">${esc(when(s.starts_at))}</span> <span class="muted small num">${s.minutes}′</span>` },
      { t: 'النوع', h: s => esc(tr(HRX_MODE[s.mode] || s.mode)) }, { t: 'المقابِلون', h: s => (s.interviewers || []).map(i => esc(uT((em[i] || {}).full_name) || '')).join('، ') || '—' },
      { t: 'المرشح', h: s => s.status === 'cancelled' ? `<span class="badge">${esc(tr('ملغى'))}</span>` : s.candidate_id ? esc(uT((cm[s.candidate_id] || {}).full_name) || '✓') : `<span class="badge info">${esc(tr('متاح'))}</span>` }], slots, { onRow: true, empty: 'لا توجد مواعيد' })}</div></div>` + myCard;
  $('#ivo', page) && ($('#ivo', page).onchange = ev => { location.hash = '#/interviews?o=' + ev.target.value; });
  bindRows($('#ivm', page), mine, s => hrxIcs(s.starts_at, s.minutes, tr('مقابلة') + ': ' + (s.candidate || ''), s.place || s.link || ''));
  bindRows($('#ivt', page), slots, s => { if (s.status === 'cancelled') return; const d = modal(when(s.starts_at), `${s.candidate_id ? '' : field('حجز لمرشح', `<select name="c"><option value="">—</option>${cands.map(c => opt(c.id, uT(c.full_name))).join('')}</select>`, 'wide')}
      <div class="row" style="gap:8px;margin-top:8px"><button type="button" class="btn" id="ivi">${esc(tr('ملف التقويم'))}</button><button type="button" class="btn" id="ivx">${esc(tr('إلغاء الموعد'))}</button></div>`,
    { ok: s.candidate_id ? 'إغلاق' : 'حجز', onOk: s.candidate_id ? null : async f => { if (!f.c) throw new Error(tr('اختر المرشح')); await db.rpc('slot_book', { p_slot: s.id, p_cand: f.c }); route(); } });
    $('#ivi', d).onclick = () => hrxIcs(s.starts_at, s.minutes, tr('مقابلة') + (s.candidate_id ? ': ' + ((cm[s.candidate_id] || {}).full_name || '') : ''), s.place || s.link || '');
    $('#ivx', d).onclick = () => busy($('#ivx', d), async () => { try { await db.rpc('slot_cancel', { p_slot: s.id }); d.close(); route(); } catch (e) { toast(e.message); } }); });
  hxOn(page, 'ivn', () => modal(tr('إضافة مواعيد'), `<div class="fg">${field('اليوم', hxDate('d', today(), 1))}${field('من الساعة', '<input type="time" name="f" value="10:00" required>')}${field('إلى الساعة', '<input type="time" name="t" value="13:00" required>')}
      ${field('مدة المقابلة (دقيقة)', inp('m', 45, 'type="number" min="15" max="240" step="5" required'))}${field('النوع', `<select name="mode">${Object.entries(HRX_MODE).map(([k, t]) => opt(k, tr(t))).join('')}</select>`)}
      ${field('المكان', inp('place', '', 'maxlength="200"'))}${field('رابط الاجتماع (https://)', inp('link', '', 'maxlength="500" dir="ltr"'))}
      <div class="wide" style="max-height:180px;overflow:auto"><div class="small muted">${esc(tr('المقابِلون'))}</div>${hxActive(em).map(e => `<label class="row small" style="gap:6px"><input type="checkbox" name="i_${esc(e.id)}"> ${esc(uT(e.full_name))}</label>`).join('')}</div></div>`,
    { onOk: async f => { const st = [], m = +f.m; let t = new Date(f.d + 'T' + f.f + ':00+03:00'); const end = new Date(f.d + 'T' + f.t + ':00+03:00');
      while (t.getTime() + m * 60000 <= end.getTime() && st.length < 60) { st.push(t.toISOString()); t = new Date(t.getTime() + m * 60000); }
      if (!st.length) throw new Error(tr('الفترة أقصر من مدة المقابلة'));
      const n = await db.rpc('slot_add', { p_opening: op, p_starts: st, p_minutes: m, p_mode: f.mode, p_place: f.place || null, p_link: f.link || null, p_interviewers: hxActive(em).filter(e => f['i_' + e.id]).map(e => e.id) }); toast(tr('أُضيف') + ' ' + n); route(); } }));
};

/* ======================= former employees and rehire eligibility ======================= */
VIEWS['#/formeremps'] = async page => {
  if (!isHR()) return hxNo(page);
  const rows = await hxGet('employees', { end_date: 'not.is.null', order: 'end_date.desc', limit: 1000, select: 'id,emp_no,full_name,job_title,end_date,end_reason,rehire,rehire_note,exit_regretted' });
  page.innerHTML = hxHead('الموظفون السابقون وإعادة التوظيف', 'عند انتهاء الخدمة سجّل أهلية إعادة التوظيف وسببها، وهل كان الخروج مؤسفا للمنشأة. يُنبَّه التوظيف تلقائيا عند تقديم موظف سابق (بالهوية أو الجوال أو البريد).') +
    `<div class="card" id="fet">${tbl([{ t: 'الموظف', h: e => hxEmp(e) + `<div class="muted small">${esc(uN(e.job_title) || '')}</div>` }, { t: 'انتهت الخدمة', h: e => fdate(e.end_date) },
      { t: 'الأهلية', h: e => e.rehire ? hxB(HX_REH, e.rehire) : '—' }, { t: 'خروج مؤسف', h: e => e.exit_regretted == null ? '—' : esc(tr(e.exit_regretted ? 'نعم' : 'لا')) }, { t: 'السبب', h: e => esc(e.rehire_note || '') }], rows, { onRow: true, empty: 'لا يوجد موظفون سابقون' })}</div>`;
  bindRows($('#fet', page), rows, e => modal(uT(e.full_name), `<div class="fg">${field('أهلية إعادة التوظيف', `<select name="r"><option value="">—</option>${Object.entries(HX_REH).map(([k, [t]]) => opt(k, tr(t), e.rehire)).join('')}</select>`)}
      ${field('خروج مؤسف (خسارة للمنشأة)', `<select name="g"><option value="">—</option>${opt('1', tr('نعم'), e.exit_regretted === true ? '1' : e.exit_regretted === false ? '0' : '')}${opt('0', tr('لا'), e.exit_regretted === true ? '1' : e.exit_regretted === false ? '0' : '')}</select>`)}
      ${field('السبب', inp('n', e.rehire_note || '', 'maxlength="500"'), 'wide')}</div>`,
    { onOk: async f => { await db.rpc('rehire_set', { p_emp: e.id, p_rehire: f.r || null, p_note: f.n || null, p_regretted: f.g === '' ? null : f.g === '1' }); route(); } }));
};

/* ======================= onboarding tasks for every party, templates, owners ======================= */
const HX_ROLE = { hr: 'الموارد البشرية', manager: 'المدير المباشر', it: 'تقنية المعلومات', finance: 'المالية', admin: 'الشؤون الإدارية', buddy: 'الزميل المرافق', employee: 'الموظف الجديد' };
const HX_TS = { open: ['مفتوحة', 'wait'], done: ['منجزة', 'ok'], skipped: ['متجاوزة', ''] };
VIEWS['#/onboardplus'] = async (page, arg) => {
  if (!(isHR() || hrCan('hr_emp'))) return hxNo(page);
  const [st, tpls, em, ds, brs, jds] = await Promise.all([db.rpc('onboard_status', { p_company: S.cid }), hxGet('onboard_templates', { order: 'name' }), employeesMap(), hxDepts(), hxGet('branches', { select: 'id,name' }), hxGet('job_descriptions', { select: 'id,title' })]);
  const hr = isHR(), ow = (S.company || {}).onboard_owners || {};
  if (arg) {
    const tasks = await hxGet('onboard_tasks', { employee_id: 'eq.' + arg, order: 'due_on,sort' }), e = em[arg] || {};
    page.innerHTML = `<div class="head"><div><a href="#/onboardplus" class="small back">${esc(tr('مهام التهيئة الموزعة'))}</a><h1>${esc(uT(e.full_name) || '')}</h1><div class="muted">${esc(tr('تاريخ المباشرة'))} <span class="num">${fdate(e.hire_date)}</span></div></div>
      <div class="row">${hr ? hxBtn('obk', 'مهمة إضافية') : ''}</div></div><div class="card" id="obt">${tbl([{ t: 'المهمة', h: t => esc(uN(t.title)) + (t.note ? `<div class="muted small">${esc(uN(t.note))}</div>` : '') },
      { t: 'المسؤول', h: t => esc(tr(HX_ROLE[t.role] || t.role)) + (t.assignee_emp ? ' · ' + esc(uT((em[t.assignee_emp] || {}).full_name) || '') : t.role === 'buddy' && t.status === 'open' ? ` <span class="badge wait">${esc(tr('حدد الزميل المرافق'))}</span>` : '') }, { t: 'الاستحقاق', h: t => `<span class="num ${t.status === 'open' && t.due_on < today() ? 'bad' : ''}">${fdate(t.due_on)}</span>` },
      { t: 'الحالة', h: t => hxB(HX_TS, t.status) }], tasks, { onRow: hr, empty: 'لا توجد مهام' })}</div>`;
    if (hr) bindRows($('#obt', page), tasks, t => modal(uN(t.title), `<div class="fg">${field('الحالة', `<select name="s">${Object.entries(HX_TS).map(([k, [x]]) => opt(k, tr(x), t.status)).join('')}</select>`)}${field('ملاحظة', inp('n', t.note || '', 'maxlength="500"'), 'wide')}
        ${field('المسؤول', hxEmpSel(hxActive(em), t.assignee_emp, 'a', false))}${field('الاستحقاق', hxDate('d', t.due_on))}${field('تُغلق تلقائيا عند', `<select name="l"><option value="">—</option>${[['custody', 'تسليم عهدة'], ['account', 'إنشاء حساب الدخول'], ['it_access', 'منح صلاحية نظام']].map(([k, y]) => opt(k, tr(y), t.link || '')).join('')}</select>`)}</div>`,
      { onOk: async f => { if (f.a !== (t.assignee_emp || '') || f.d !== (t.due_on || '')) await db.rpc('onboard_task_reassign', { p_task: t.id, p_assignee: f.a || null, p_due: f.d || null });
        if (f.s !== t.status || (f.n || '') !== (t.note || '')) await db.rpc('onboard_task_set', { p_task: t.id, p_status: f.s, p_note: f.n || null });
        if ((f.l || '') !== (t.link || '')) await db.rpc('onboard_task_link_set', { p_task: t.id, p_link: f.l || null }); route(); } }));
    hxOn(page, 'obk', () => modal(tr('مهمة إضافية'), `<div class="fg">${field('المهمة', inp('t', '', 'required maxlength="200"'), 'wide')}${field('الجهة', `<select name="r">${Object.entries(HX_ROLE).map(([k, x]) => opt(k, tr(x))).join('')}</select>`)}
        ${field('المسؤول (اختياري)', hxEmpSel(hxActive(em), '', 'a', false))}${field('الاستحقاق', hxDate('d', e.hire_date || today(), 1))}</div>`,
      { onOk: async f => { await db.rpc('onboard_task_add', { p_emp: arg, p_title: f.t, p_role: f.r, p_due: f.d, p_assignee: f.a || null }); route(); } }));
    return;
  }
  page.innerHTML = hxHead('مهام التهيئة الموزعة', 'عند تعيين موظف تُنشأ مهام لكل جهة (الموارد البشرية، المدير، تقنية المعلومات، المالية، الزميل المرافق، الموظف نفسه) بتواريخ استحقاق من قالب حسب الوظيفة أو القسم أو الفرع، ويرى كل مسؤول مهامه في «مهامي في التهيئة».',
      hr ? hxBtn('obs', 'بدء التهيئة لموظف', 'pri') + hxBtn('obn', 'قالب جديد') + hxBtn('obo', 'مسؤولو الجهات') : '') +
    `<div class="card"><h2>${esc(tr('الموظفون في التهيئة'))}</h2><div id="obst">${tbl([{ t: 'الموظف', h: r => esc(uN(r.name)) }, { t: 'المباشرة', h: r => fdate(r.hire_date) },
      { t: 'المنجز', r: 1, h: r => `<span class="num">${r.done}/${r.total}</span>` }, { t: 'المتأخر', r: 1, h: r => `<span class="num ${r.late ? 'bad' : ''}">${r.late}</span>` },
      { t: 'المفتوح لدى', h: r => Object.keys(r.roles || {}).map(k => esc(tr(HX_ROLE[k] || k))).join('، ') || '—' }], st, { onRow: true, empty: 'لا يوجد موظفون في التهيئة' })}</div></div>
    <div class="card"><h2>${esc(tr('القوالب'))}</h2><div id="obtt">${tbl([{ t: 'القالب', h: t => esc(uN(t.name)) + (t.active ? '' : ` <span class="badge">${esc(tr('موقوف'))}</span>`) },
      { t: 'ينطبق على', h: t => esc([((ds.find(d => d.id === t.department_id) || {}).name), ((brs.find(b => b.id === t.branch_id) || {}).name), ((jds.find(j => j.id === t.jd_id) || {}).title)].filter(Boolean).join(' · ') || tr('الجميع')) },
      { t: 'المهام', r: 1, h: t => `<span class="num">${(t.tasks || []).length}</span>` }], tpls, { onRow: hr, empty: 'لا توجد قوالب' })}</div></div>`;
  bindRows($('#obst', page), st, r => location.hash = '#/onboardplus/' + r.employee_id);
  const tBox = t => { const rows = (t ? t.tasks : [{ t: 'تجهيز البريد والحسابات', role: 'it', days: -3 }, { t: 'تسليم جهاز العمل', role: 'it', days: 0 }, { t: 'تعريف بالفريق وخطة الأسبوع الأول', role: 'manager', days: 0 },
      { t: 'جولة تعريفية ومرافقة', role: 'buddy', days: 0 }, { t: 'تسجيل الحساب البنكي في الرواتب', role: 'finance', days: 3 }, { t: 'رفع المستندات وتوقيع العقد والسياسات', role: 'employee', days: -1 }, { t: 'اجتماع نهاية الشهر الأول', role: 'manager', days: 30 }]).concat([{}, {}]);
    modal(t ? uN(t.name) : tr('قالب جديد'), `<div class="fg">${field('اسم القالب', inp('name', t ? t.name : '', 'required maxlength="100"'))}${field('القسم', hxPick(ds, t && t.department_id, 'department_id', 'كل الأقسام'))}
      ${field('الفرع', hxPick(brs, t && t.branch_id, 'branch_id', 'كل الفروع'))}${field('الوصف الوظيفي', hxPick(jds, t && t.jd_id, 'jd_id', 'كل الوظائف', 'title'))}${t ? `<label class="row small" style="gap:6px"><input type="checkbox" name="active"${t.active ? ' checked' : ''}> ${esc(tr('فعّال'))}</label>` : ''}</div>
      <div class="tw"><table><thead><tr><th>${esc(tr('المهمة'))}</th><th>${esc(tr('الجهة'))}</th><th>${esc(tr('اليوم (من المباشرة)'))}</th><th>${esc(tr('تُغلق تلقائيا عند'))}</th></tr></thead><tbody>${rows.map((x, i) => `<tr><td><input name="t${i}" value="${esc(x.t ? tr(x.t) : '')}" maxlength="200"></td>
        <td><select name="r${i}">${Object.entries(HX_ROLE).map(([k, y]) => opt(k, tr(y), x.role || 'hr')).join('')}</select></td><td><input name="d${i}" type="number" min="-60" max="365" style="width:80px" value="${esc(x.days == null ? 0 : x.days)}"></td>
        <td><select name="l${i}"><option value="">—</option>${[['custody', 'تسليم عهدة'], ['account', 'إنشاء حساب الدخول'], ['it_access', 'منح صلاحية نظام']].map(([k, y]) => opt(k, tr(y), x.link || '')).join('')}</select></td></tr>`).join('')}</tbody></table></div>`,
    { wide: true, onOk: async f => { const tasks = rows.map((_, i) => Object.assign({ t: f['t' + i], role: f['r' + i], days: +f['d' + i] || 0 }, f['l' + i] ? { link: f['l' + i] } : {})).filter(x => x.t);   // 0319: link
      await db.rpc('onboard_template_save', { p_company: S.cid, p_id: t ? t.id : null, p: { name: f.name, department_id: f.department_id || null, branch_id: f.branch_id || null, jd_id: f.jd_id || null, tasks, active: t ? !!f.active : true } }); route(); } }); };
  hxOn(page, 'obn', () => tBox(null));
  if (hr) bindRows($('#obtt', page), tpls, tBox);
  hxOn(page, 'obo', () => modal(tr('مسؤولو الجهات'), `<div class="fg">${['it', 'finance', 'admin'].map(k => field(HX_ROLE[k], hxEmpSel(hxActive(em), ow[k], k, false))).join('')}<p class="muted small wide">${esc(tr('مهام المدير والزميل المرافق والموظف تُسند لهم من ملف الموظف، ومهام الموارد البشرية لفريقها.'))}</p></div>`,
    { onOk: async f => { await db.rpc('onboard_owners_set', { p_company: S.cid, p: { it: f.it || null, finance: f.finance || null, admin: f.admin || null } }); S.company.onboard_owners = { it: f.it, finance: f.finance, admin: f.admin }; } }));
  hxOn(page, 'obs', () => modal(tr('بدء التهيئة لموظف'), `<div class="fg">${field('الموظف', hxEmpSel(hxActive(em).filter(e => !e.hire_date || e.hire_date >= new Date(Date.now() - 90 * 864e5).toISOString().slice(0, 10))), 'wide')}
      ${field('القالب', hxPick(tpls.filter(t => t.active), '', 't', 'الأنسب تلقائيا'), 'wide')}</div>`, { ok: 'بدء', onOk: async f => { const n = await db.rpc('onboard_start', { p_emp: f.e, p_template: f.t || null }); toast(tr('أُنشئت مهام') + ' ' + n); location.hash = '#/onboardplus/' + f.e; } }));
};
VIEWS['#/mytasks'] = async page => {
  if (!S.emp) { page.innerHTML = noEmpNote(); return; }
  const me = S.myEmp && S.myEmp.id;
  const [tasks, att] = await Promise.all([db.rpc('my_onboard_tasks', { p_company: S.cid }), me ? hxGet('training_attendees', { employee_id: 'eq.' + me, status: 'eq.completed', select: 'training_id' }) : []]);
  const ev = me && att.length ? await hxGet('training_evals', { employee_id: 'eq.' + me, select: 'training_id,fb_at' }) : [], done = new Set(ev.filter(v => v.fb_at).map(v => v.training_id));
  const pend = att.filter(a => !done.has(a.training_id)), trs = pend.length ? await hxGet('trainings', { id: 'in.(' + pend.map(a => a.training_id).join(',') + ')', select: 'id,title' }) : [];
  page.innerHTML = hxHead('مهامي في التهيئة', 'المهام المسندة إليك لاستقبال موظف جديد، أو مهامك أنت كموظف جديد.') +
    `<div class="card" id="mtt">${tbl([{ t: 'المهمة', h: t => esc(uN(t.title)) + (t.note ? `<div class="muted small">${esc(uN(t.note))}</div>` : '') }, { t: 'للموظف', h: t => t.self ? esc(tr('لي')) : esc(uT(t.employee)) },
      { t: 'الاستحقاق', h: t => `<span class="num ${t.due_on < today() ? 'bad' : ''}">${fdate(t.due_on)}</span>` }], tasks, { onRow: true, empty: 'لا توجد مهام مفتوحة' })}</div>
    ${trs.length ? `<div class="card"><h2>${esc(tr('قيّم التدريب الذي حضرته'))}</h2>${trs.map(t => `<div class="row" style="justify-content:space-between"><span>${esc(uN(t.title))}</span><button class="btn sm" data-tfb="${esc(t.id)}">${esc(tr('تقييم'))}</button></div>`).join('')}</div>` : ''}`;
  bindRows($('#mtt', page), tasks, t => modal(uN(t.title), field('ملاحظة', inp('n', '', 'maxlength="500"'), 'wide') + `<button type="button" class="btn sm" id="mts">${esc(tr('لا تنطبق'))}</button>`,
    { ok: 'تم الإنجاز', onOk: async f => { await db.rpc('onboard_task_set', { p_task: t.id, p_status: 'done', p_note: f.n || null }); route(); } }) && ($('#mts').onclick = () => busy($('#mts'), async () => { try { await db.rpc('onboard_task_set', { p_task: t.id, p_status: 'skipped', p_note: null }); $('#dlg').close(); route(); } catch (e) { toast(e.message); } })));
  $$('[data-tfb]', page).forEach(b => b.onclick = () => modal(tr('تقييم التدريب'), `<div class="fg">${field('رضاك عن التدريب (1-5)', `<select name="s" required>${[5, 4, 3, 2, 1].map(k => opt(k, k)).join('')}</select>`)}${field('ملاءمته لعملك (1-5)', `<select name="r" required>${[5, 4, 3, 2, 1].map(k => opt(k, k)).join('')}</select>`)}
      ${field('تعليق', '<textarea name="c" rows="2" maxlength="1000"></textarea>', 'wide')}</div>`, { onOk: async f => { await db.rpc('training_feedback', { p_training: b.dataset.tfb, p_sat: +f.s, p_rel: +f.r, p_comment: f.c || null }); route(); } }));
};
VIEWS['#/preboard'] = async page => {
  if (!S.emp) { page.innerHTML = noEmpNote(); return; }
  const x = await db.rpc('preboard_me', { p_company: S.cid });
  if (!x || !x.open) { page.innerHTML = hxHead('قبل المباشرة', '') + `<div class="note">${esc(tr('هذه الصفحة للموظف الجديد قبل يومه الأول وحتى أسبوعين بعده.'))}</div>`; return; }
  const p = x.profile || {}, ck = (ok, t, h) => `<li>${ok ? '✓' : '○'} ${h ? `<a href="${h}">${esc(tr(t))}</a>` : esc(tr(t))}</li>`;
  page.innerHTML = hxHead('قبل المباشرة', x.days_to_start > 0 ? tr('يبدأ عملك بعد') + ' ' + arCount(x.days_to_start, 'يوم') : tr('مرحبا بك')) +
    `<div class="card"><ul class="small" style="line-height:2">${ck(p.iban, 'الحساب البنكي (الآيبان)')}${ck(p.emergency, 'جهة الاتصال للطوارئ')}${ck(p.address, 'العنوان الوطني')}${ck(p.birth_date && p.marital, 'البيانات الشخصية')}
      ${ck(x.docs > 0, 'المستندات')}${ck(!x.sign, 'توقيع العقد والمستندات', '#/sign')}${ck(!x.policies, 'الاطلاع على السياسات', '#/policies')}${ck(!x.tasks, 'مهامي', '#/mytasks')}</ul>
      ${x.manager ? `<p class="small">${esc(tr('مديرك'))}: ${esc(x.manager)}</p>` : ''}${x.buddy ? `<p class="small">${esc(tr('زميلك المرافق'))}: ${esc(x.buddy)}</p>` : ''}${x.first_day ? `<p class="small">${esc(x.first_day)}</p>` : ''}</div>
    <form class="card" id="pbf"><h2>${esc(tr('بياناتي'))}</h2><div class="fg">${field('الآيبان', inp('iban', '', 'maxlength="34" dir="ltr" placeholder="SA…"'))}${field('تاريخ الميلاد', hxDate('birth_date', ''))}
      ${field('الحالة الاجتماعية', `<select name="marital_status"><option value="">—</option>${[['single', 'أعزب'], ['married', 'متزوج'], ['divorced', 'مطلق'], ['widowed', 'أرمل']].map(([k, t]) => opt(k, tr(t))).join('')}</select>`)}
      ${field('جهة الاتصال للطوارئ', inp('emergency_name', '', 'maxlength="100"'))}${field('جوالها', inp('emergency_phone', '', 'maxlength="20" dir="ltr"'))}${field('صلة القرابة', inp('emergency_relation', '', 'maxlength="40"'))}
      ${field('العنوان الوطني', inp('national_address', '', 'maxlength="300"'), 'wide')}${field('العنوان المختصر', inp('short_address', '', 'maxlength="8" dir="ltr"'))}</div>
      <p class="muted small">${esc(tr('اترك الحقل فارغا إن لم يتغير.'))}</p><button class="btn pri">${esc(tr('حفظ'))}</button></form>
    <form class="card" id="pdf"><h2>${esc(tr('رفع مستند'))}</h2><div class="fg">${field('النوع', `<select name="t">${[['national_id', 'الهوية الوطنية'], ['iqama', 'الإقامة'], ['passport', 'جواز السفر'], ['health', 'الشهادة الصحية'], ['driving', 'رخصة القيادة'], ['professional', 'رخصة مهنية'], ['other', 'أخرى']].map(([k, t]) => opt(k, tr(t))).join('')}</select>`)}
      ${field('العنوان', inp('ti', '', 'maxlength="120"'))}${field('الرقم', inp('no', '', 'maxlength="40" dir="ltr"'))}${field('تاريخ الانتهاء', hxDate('ex', ''))}${field('الملف (PDF أو صورة، حتى 3 ميجابايت)', '<input type="file" name="f" accept="application/pdf,image/jpeg,image/png,image/webp" required>', 'wide')}</div>
      <button class="btn pri">${esc(tr('رفع'))}</button></form>`;
  $('#pbf', page).onsubmit = async ev => { ev.preventDefault(); const f = formData(ev.target), v = {}; Object.keys(f).forEach(k => { if (f[k]) v[k] = f[k]; });
    if (v.iban && typeof ibanOk === 'function' && !ibanOk(v.iban)) return toast(tr('رقم الآيبان غير صحيح'));
    try { await db.rpc('preboard_set', { p_company: S.cid, p: v }); toast(tr('حُفظ')); route(); } catch (e) { toast(e.message); } };
  $('#pdf', page).onsubmit = async ev => { ev.preventDefault(); const fm = ev.target, file = fm.f.files[0], f = formData(fm); if (!file) return;
    if (file.size > 3 * 1048576) return toast(tr('حجم الملف أكبر من 3 ميجابايت'));
    try { const data = await blobB64(file); await db.rpc('preboard_doc_add', { p_company: S.cid, p_type: f.t, p_title: f.ti || null, p_no: f.no || null, p_expiry: f.ex || null, p_file_name: file.name, p_mime: file.type, p_data: data }); toast(tr('رُفع المستند')); route(); } catch (e) { toast(e.message); } };
};

/* ======================= dependants register ======================= */
const HX_REL = { spouse: 'الزوج/الزوجة', son: 'ابن', daughter: 'ابنة', father: 'الأب', mother: 'الأم', other: 'أخرى' };
const HX_DK = { id: 'الإقامة/الهوية', passport: 'الجواز', visa: 'تأشيرة الخروج والعودة' };
VIEWS['#/family'] = async page => {
  if (!(isHR() || hrCan('hr_emp'))) return hxNo(page);
  const [deps, sum, al, em, pols] = await Promise.all([hxGet('employee_dependents', { order: 'employee_id,birth_date' }), db.rpc('dependents_summary', { p_company: S.cid }), db.rpc('dependents_alerts', { p_company: S.cid, p_within: 60 }),
    employeesMap(), hxGet('insurance_policies', { select: 'id,provider,policy_no,end_date', order: 'end_date.desc' })]);
  const hr = isHR();
  page.innerHTML = hxHead('سجل المرافقين والعائلة', 'أسماء التابعين وأرقام إقاماتهم وجوازاتهم وتأشيراتهم وتواريخ انتهائها، والمقابل المالي ومن يتحمله، وربطهم بالتأمين الطبي. يُحدَّث عدد المرافقين في ملف الموظف تلقائيا.', hr ? hxBtn('fmn', 'تابع جديد', 'pri') : '') +
    hxKpi([['التابعون', sum.count], ['الموظفون', sum.employees], ['مؤمَّن عليهم', sum.insured], ['المقابل المالي السنوي على المنشأة', sum.fee_company, 1], ['على الموظفين', sum.fee_employee, 1]]) +
    (al.length ? `<div class="card"><h2>${esc(tr('تنتهي خلال 60 يوما'))}</h2>${tbl([{ t: 'التابع', h: a => esc(uN(a.name)) + `<div class="muted small">${esc(uT(a.employee))}</div>` }, { t: 'المستند', h: a => esc(tr(HX_DK[a.kind] || a.kind)) },
      { t: 'ينتهي', h: a => `<span class="num ${a.days < 0 ? 'bad' : ''}">${fdate(a.due)}</span>` }], al, { page: false })}</div>` : '') +
    `<div class="card" id="fmt">${tbl([{ t: 'التابع', h: d => esc(uN(d.name)) + (d.active ? '' : ` <span class="badge">${esc(tr('غير نشط'))}</span>`) }, { t: 'الموظف', h: d => hxEmp(em[d.employee_id]) }, { t: 'الصلة', h: d => esc(tr(HX_REL[d.relation] || d.relation)) },
      { t: 'رقم الإقامة', h: d => `<span class="num">${esc(d.id_no || '—')}</span>` }, { t: 'تنتهي', h: d => fdate(d.id_expiry) }, { t: 'المقابل المالي', r: 1, h: d => d.yearly_fee ? money(d.yearly_fee) + ` <span class="muted small">${esc(tr(d.fee_by === 'company' ? 'المنشأة' : d.fee_by === 'employee' ? 'الموظف' : '—'))}</span>` : '—' },
      { t: 'التأمين', h: d => d.insurance_member_id ? '✓' : '—' }], deps, { onRow: hr, empty: 'لا يوجد تابعون مسجلون' })}</div>`;
  const box = d => { const v = d || { active: true, fee_by: 'none' }; const m = modal(d ? uN(d.name) : tr('تابع جديد'), `<div class="fg">${d ? '' : field('الموظف', hxEmpSel(hxActive(em)), 'wide')}
      ${field('الاسم', inp('name', v.name || '', 'required maxlength="150"'))}${field('الاسم بالإنجليزية', inp('name_en', v.name_en || '', 'maxlength="150" dir="ltr"'))}${field('الصلة', `<select name="relation">${Object.entries(HX_REL).map(([k, t]) => opt(k, tr(t), v.relation)).join('')}</select>`)}
      ${field('الجنس', `<select name="gender"><option value="">—</option>${opt('m', tr('ذكر'), v.gender)}${opt('f', tr('أنثى'), v.gender)}</select>`)}${field('تاريخ الميلاد', hxDate('birth_date', v.birth_date))}${field('الجنسية', inp('nationality', v.nationality || '', 'maxlength="60"'))}
      ${field('رقم الإقامة/الهوية', inp('id_no', v.id_no || '', 'maxlength="20" dir="ltr"'))}${field('انتهاء الإقامة', hxDate('id_expiry', v.id_expiry))}${field('رقم الجواز', inp('passport_no', v.passport_no || '', 'maxlength="20" dir="ltr"'))}
      ${field('انتهاء الجواز', hxDate('passport_expiry', v.passport_expiry))}${field('رقم تأشيرة الخروج والعودة', inp('visa_no', v.visa_no || '', 'maxlength="20" dir="ltr"'))}${field('انتهاء التأشيرة', hxDate('visa_expiry', v.visa_expiry))}
      ${field('المقابل المالي السنوي', hxNum('yearly_fee', v.yearly_fee, 'min="0"'))}${field('يتحمله', `<select name="fee_by">${opt('none', tr('لا يوجد'), v.fee_by)}${opt('company', tr('المنشأة'), v.fee_by)}${opt('employee', tr('الموظف'), v.fee_by)}</select>`)}
      ${d ? `<label class="row small" style="gap:6px"><input type="checkbox" name="active"${v.active ? ' checked' : ''}> ${esc(tr('نشط'))}</label>` : ''}${field('ملاحظة', inp('note', v.note || '', 'maxlength="500"'), 'wide')}
      <p class="muted small wide">${esc(tr('قيمة المقابل المالي للمرافقين تُدخل من إيصال السداد الرسمي (للتحقق في أبشر أو مقيم). المنشور رسميا: 100 ريال شهريا عن كل مرافق من يوليو 2017، و200 ريال من يوليو 2018'))} (<a href="https://www.spa.gov.sa/w440627" target="_blank" rel="noopener">${esc(tr('واس'))}</a>)${esc(tr('؛ أما 400 ريال الحالية فلم ترد في صفحة رسمية.'))}</p></div>
      ${d ? `<div class="row" style="gap:8px">${!d.insurance_member_id && pols.length && d.relation !== 'other' ? `<button type="button" class="btn sm" id="fmi">${esc(tr('إضافة للتأمين الطبي'))}</button>` : ''}<button type="button" class="btn sm" id="fmd">${esc(tr('حذف'))}</button></div>` : ''}`,
    { onOk: async f => { await db.rpc('dependent_save', { p_company: S.cid, p_id: d ? d.id : null, p: Object.assign({}, f, { employee_id: d ? d.employee_id : f.e, active: d ? !!f.active : true }) }); cache.emps = null; route(); } });
    if (d) { $('#fmd', m).onclick = async () => { if (!await confirmBox(tr('حذف التابع'), uN(d.name), tr('حذف'))) return; try { await db.rpc('dependent_delete', { p_id: d.id }); cache.emps = null; route(); } catch (e) { toast(e.message); } };
      if ($('#fmi', m)) $('#fmi', m).onclick = () => modal(tr('إضافة للتأمين الطبي'), `<div class="fg">${field('الوثيقة', `<select name="p">${pols.map(p => opt(p.id, p.provider + ' · ' + p.policy_no)).join('')}</select>`, 'wide')}${field('الفئة', inp('c', 'B', 'maxlength="10"'))}</div>`,
        { onOk: async f => { await db.rpc('dependent_insure', { p_id: d.id, p_policy: f.p, p_class: f.c || null }); route(); } }); } };
  hxOn(page, 'fmn', () => box(null));
  if (hr) bindRows($('#fmt', page), deps, box);
};

/* ======================= recruiting from abroad ======================= */
const HX_STG = { visa: 'طلب التأشيرة', agency: 'التعاقد مع الوكالة', medical: 'الفحص الطبي', stamping: 'التفييز', travel: 'حجز السفر', arrived: 'وصل', iqama: 'إصدار الإقامة', done: 'اكتمل', cancelled: 'أُلغي' };
const HX_DT = { visa_requested: 'طلب التأشيرة', visa_issued: 'صدور التأشيرة', agency_signed: 'التعاقد مع الوكالة', medical_done: 'الفحص الطبي', stamped: 'التفييز', travel_booked: 'حجز السفر', arrived: 'الوصول', iqama_issued: 'صدور الإقامة', work_permit: 'رخصة العمل', insurance: 'التأمين الطبي' };
// work visa valid 24 months from issue (HRSD service «إلغاء التأشيرات», 0299)
const HX_VISA_DAYS = 730, HX_VISA_SRC = 'https://www.hrsd.gov.sa/ar/ministry-services/services/%D8%A7%D9%84%D8%BA%D8%A7%D8%A1-%D8%A7%D9%84%D8%AA%D8%A3%D8%B4%D9%8A%D8%B1%D8%A7%D8%AA';
const HX_CO = { visa: 'التأشيرة', agency: 'الوكالة', medical: 'الفحص الطبي', stamping: 'التفييز', ticket: 'التذكرة', iqama: 'الإقامة', work_permit: 'رخصة العمل', insurance: 'التأمين', other: 'أخرى' };
VIEWS['#/recruitabroad'] = async page => {
  if (!(isHR() || hrCan('hr_recruit'))) return hxNo(page);
  const [rows, cands] = await Promise.all([hxGet('expat_recruits', { order: 'created_at.desc' }), hxGet('candidates', { stage: 'not.in.(rejected)', or: '(is_saudi.is.false,is_saudi.is.null)', select: 'id,full_name', limit: 300 })]);
  const dl = (S.company || {}).recruit_deadlines || {}, cost = r => Object.values(r.costs || {}).reduce((s, v) => s + n0(v), 0);
  const late = r => { const d = r.dates || {}, add = (x, n) => x && n ? new Date(new Date(x).getTime() + n * 864e5).toISOString().slice(0, 10) : null;
    const ds = [!d.arrived && add(d.visa_issued, dl.visa_days || HX_VISA_DAYS), !d.medical_done && add(d.visa_issued, dl.medical_days), !d.iqama_issued && add(d.arrived, dl.iqama_days)];
    return ds.filter(Boolean).sort()[0] || null; };
  page.innerHTML = hxHead('الاستقدام من الخارج', 'مراحل الاستقدام وتواريخها وتكلفة كل مرحلة، من طلب التأشيرة حتى إصدار الإقامة ورخصة العمل. وعد يجهّز ويتابع فقط؛ الإجراءات نفسها في منصاتها الرسمية.',
      (isHR() ? hxBtn('rad', 'المهل') : '') + hxBtn('ran', 'استقدام جديد', 'pri')) +
    hxKpi([['قيد الاستقدام', rows.filter(r => !['done', 'cancelled'].includes(r.stage)).length], ['التكلفة الإجمالية', rows.filter(r => r.stage !== 'cancelled').reduce((s, r) => s + cost(r), 0), 1]]) +
    `<div class="card" id="rat">${tbl([{ t: 'العامل', h: r => esc(uT(r.full_name)) + `<div class="muted small">${esc([r.profession, r.nationality].filter(Boolean).join(' · '))}</div>` }, { t: 'المرحلة', h: r => esc(tr(HX_STG[r.stage] || r.stage)) },
      { t: 'الاستحقاق التالي', h: r => { const d = late(r); return d ? `<span class="num ${d < today() ? 'bad' : ''}">${fdate(d)}</span>` : '—'; } }, { t: 'التكلفة', r: 1, h: r => money(cost(r)) }, { t: 'الوكالة', h: r => esc(r.agency || '') }], rows, { onRow: true, empty: 'لا توجد طلبات استقدام' })}</div>
    ${!dl.iqama_days && !dl.medical_days ? `<p class="muted small">${esc(tr('مهل الإقامة والفحص الطبي لم تُحدَّد: أدخلها من «المهل» بعد التحقق منها في منصة مقيم أو أبشر (للتحقق؛ 90 يوما للإقامة وردت في الأخبار فقط، لا في صفحة رسمية).'))}</p>` : ''}`;
  const box = r => { const v = r || { stage: 'visa', dates: {}, costs: {} }; modal(r ? uT(r.full_name) : tr('استقدام جديد'), `<div class="fg">${field('الاسم', inp('full_name', v.full_name || '', 'required maxlength="150"'))}${field('المرشح', hxPick(cands.map(c => ({ id: c.id, name: c.full_name })), v.candidate_id, 'candidate_id'))}
      ${field('الجنسية', inp('nationality', v.nationality || '', 'maxlength="60"'))}${field('المهنة', inp('profession', v.profession || '', 'maxlength="100"'))}${field('رقم الجواز', inp('passport_no', v.passport_no || '', 'maxlength="20" dir="ltr"'))}${field('رقم التأشيرة', inp('visa_no', v.visa_no || '', 'maxlength="30" dir="ltr"'))}
      ${field('الوكالة', inp('agency', v.agency || '', 'maxlength="150"'))}${field('التواصل مع الوكالة', inp('agency_contact', v.agency_contact || '', 'maxlength="150"'))}${field('المرحلة', `<select name="stage">${Object.entries(HX_STG).map(([k, t]) => opt(k, tr(t), v.stage)).join('')}</select>`)}</div>
      <h3>${esc(tr('التواريخ'))}</h3><div class="fg">${Object.entries(HX_DT).map(([k, t]) => field(t, hxDate('d_' + k, (v.dates || {})[k]))).join('')}</div>
      <h3>${esc(tr('التكاليف'))}</h3><div class="fg">${Object.entries(HX_CO).map(([k, t]) => field(t, hxNum('c_' + k, (v.costs || {})[k], 'min="0"'))).join('')}</div>${field('ملاحظة', inp('note', v.note || '', 'maxlength="1000"'), 'wide')}`,
    { wide: true, onOk: async f => { const dates = {}, costs = {}; Object.keys(HX_DT).forEach(k => { if (f['d_' + k]) dates[k] = f['d_' + k]; }); Object.keys(HX_CO).forEach(k => { if (f['c_' + k]) costs[k] = f['c_' + k]; });
      await db.rpc('expat_rec_save', { p_company: S.cid, p_id: r ? r.id : null, p: { full_name: f.full_name, candidate_id: f.candidate_id || null, nationality: f.nationality || null, profession: f.profession || null, passport_no: f.passport_no || null,
        visa_no: f.visa_no || null, agency: f.agency || null, agency_contact: f.agency_contact || null, stage: f.stage, dates, costs, note: f.note || null, employee_id: r ? r.employee_id : null } }); route(); } }); };
  hxOn(page, 'ran', () => box(null));
  bindRows($('#rat', page), rows, box);
  hxOn(page, 'rad', () => modal(tr('المهل'), `<div class="fg">${field('إصدار الإقامة بعد الوصول (أيام)', inp('iqama_days', dl.iqama_days || '', 'type="number" min="1" max="365"'))}${field('الفحص الطبي بعد صدور التأشيرة (أيام)', inp('medical_days', dl.medical_days || '', 'type="number" min="1" max="365"'))}
      ${field('صلاحية التأشيرة (أيام)', inp('visa_days', dl.visa_days || '', 'type="number" min="1" max="999" placeholder="' + HX_VISA_DAYS + '"'))}
      <p class="muted small wide">${esc(tr('صلاحية تأشيرة العمل 24 شهرا من تاريخ الإصدار (730 يوما)'))} · <a href="${HX_VISA_SRC}" target="_blank" rel="noopener">${esc(tr('وزارة الموارد البشرية: إلغاء التأشيرات'))}</a></p>
      <p class="muted small wide">${esc(tr('مهلتا الإقامة والفحص الطبي أرقام منشأتك بعد التحقق منها في منصة مقيم أو أبشر (للتحقق): لا توجد صفحة رسمية بهما، ومهلة 90 يوما لإصدار الإقامة وردت في الأخبار فقط.'))}</p></div>`,
    { onOk: async f => { await db.rpc('recruit_deadlines_set', { p_company: S.cid, p: f }); S.company.recruit_deadlines = { iqama_days: blank(f.iqama_days) && +f.iqama_days, medical_days: blank(f.medical_days) && +f.medical_days, visa_days: blank(f.visa_days) && +f.visa_days }; route(); } }));
};

/* ======================= professional licences ======================= */
VIEWS['#/licenses'] = async page => {
  if (!(isHR() || hrCan('hr_emp'))) return hxNo(page);
  const [x, em] = await Promise.all([db.rpc('license_alerts', { p_company: S.cid, p_within: 90 }), employeesMap()]), hr = isHR();
  page.innerHTML = hxHead('الرخص المهنية', 'رخص الهيئة السعودية للتخصصات الصحية والهيئة السعودية للمهندسين والمحاسبين وغيرها: تُحفظ في مستندات الموظف بنوع «رخصة مهنية» مع رقم التسجيل والجهة وتاريخ الانتهاء، ويُنبَّه قبل التجديد، ويُمنع جدولة الوردية بعد الانتهاء للوظائف التي تشترطها.',
      hr ? hxBtn('lce', 'رخصة مطلوبة لموظف') : '') +
    (hr ? `<label class="row small card" style="gap:6px"><input type="checkbox" id="lcb"${x.block ? ' checked' : ''}> ${esc(tr('منع جدولة الوردية لمن انتهت رخصته المطلوبة'))}</label>` : '') +
    `<div class="card"><h2>${esc(tr('تنتهي خلال 90 يوما'))}</h2>${tbl([{ t: 'الموظف', h: r => `<a href="#/docs/${esc(r.employee_id)}">${esc(uT(r.employee))}</a>` }, { t: 'الرخصة', h: r => esc(uN(r.title) || r.required || '') + (r.issuer ? `<div class="muted small">${esc(r.issuer)}</div>` : '') },
      { t: 'الرقم', h: r => `<span class="num">${esc(r.no || '—')}</span>` }, { t: 'تنتهي', h: r => `<span class="num ${r.days < 0 ? 'bad' : ''}">${fdate(r.expiry)}</span>` }], x.expiring, { empty: 'لا توجد رخص قريبة الانتهاء' })}</div>
    <div class="card"><h2>${esc(tr('مطلوبة وغير سارية'))}</h2>${tbl([{ t: 'الموظف', h: r => `<a href="#/docs/${esc(r.employee_id)}">${esc(uT(r.employee))}</a>` }, { t: 'الوظيفة', h: r => esc(uN(r.job) || '') }, { t: 'الرخصة المطلوبة', h: r => esc(r.required) }], x.missing, { empty: 'لا يوجد' })}</div>
    <div class="card"><h2>${esc(tr('الرخص المطلوبة حسب الوصف الوظيفي'))}</h2><div id="lcj">${tbl([{ t: 'الوظيفة', h: j => esc(uN(j.title)) }, { t: 'الرخصة المطلوبة', h: j => esc(j.license_req || '—') }], x.jobs, { onRow: hr, empty: 'لا توجد أوصاف وظيفية' })}</div></div>`;
  if ($('#lcb', page)) $('#lcb', page).onchange = async ev => { try { await db.rpc('license_settings', { p_company: S.cid, p_block: ev.target.checked }); toast(tr('حُفظ')); } catch (e) { toast(e.message); ev.target.checked = !ev.target.checked; } };
  if (hr) bindRows($('#lcj', page), x.jobs, j => modal(uN(j.title), field('الرخصة المطلوبة (فارغ = لا يشترط)', inp('r', j.license_req || '', 'maxlength="150"'), 'wide'), { onOk: async f => { await db.rpc('license_req_set', { p_company: S.cid, p_jd: j.id, p_emp: null, p_req: f.r || null }); route(); } }));
  hxOn(page, 'lce', () => modal(tr('رخصة مطلوبة لموظف'), `<div class="fg">${field('الموظف', hxEmpSel(hxActive(em)), 'wide')}${field('الرخصة المطلوبة', inp('r', '', 'maxlength="150"'), 'wide')}</div>`,
    { onOk: async f => { await db.rpc('license_req_set', { p_company: S.cid, p_jd: null, p_emp: f.e, p_req: f.r || null }); route(); } }));
};

/* ======================= Nitaqat: weights from Qiwa, the weekly average, a 12-month plan ======================= */
const HX_NCAT = { disabled: 'ذوو الإعاقة', student: 'الطلاب', part_time: 'الدوام الجزئي', remote: 'العمل عن بعد', flexible: 'العمل المرن', gcc: 'مواطنو الخليج', saudi_mother: 'أبناء المواطنة', other: 'فئة أخرى' };
VIEWS['#/nitaqatplus'] = async page => {
  if (!isHR()) return hxNo(page);
  const [x, plans, em] = await Promise.all([db.rpc('nitaqat_series', { p_company: S.cid }), hxGet('nitaqat_plans', { order: 'created_at.desc' }), employeesMap()]);
  const r = x.rules || {}, cur = x.current || {}, sr = x.series || [], mx = Math.max(1, ...sr.map(w => +w.pct || 0));
  const of = x.official || HRC.nitOfficial(today()), nx = x.next || null;
  const src = p => `${esc(tr('القرار الوزاري'))} <a href="${esc(p.url)}" target="_blank" rel="noopener" class="num">${esc(p.ref)}</a>`;
  page.innerHTML = hxHead('نطاقات: المتوسط والخطة', 'الأوزان الرسمية السارية تُطبَّق تلقائيا بحسب التاريخ (القرار 61706، ثم القرار 88444 من 25 أبريل 2027 و25 أبريل 2028)، والمتوسط على 26 أسبوعا (القرار 1407). ما تُدخله المنشأة من منصة قوى يحل محل الرقم الرسمي، وتظهر النسبة الحالية والمتوسط ومحاكاة خطة توطين على 12 شهرا.',
      hxBtn('nqr', 'قواعد منشأتي من قوى') + hxBtn('nqc', 'فئة موظف') + hxBtn('nqp', 'خطة جديدة', 'pri')) +
    `<div class="note small">${esc(tr('القاعدة الرسمية السارية'))}: ${esc(tr('أجر'))} <span class="num">${money(of.full)}</span> ${esc(tr('فأكثر = 1، ومن'))} <span class="num">${money(of.half)}</span> ${esc(tr('إلى أقل منه = نصف'))} · ${src(of)} · ${esc(tr('المتوسط'))}: ${esc(tr('القرار الوزاري'))} <a href="https://www.hrsd.gov.sa/sites/default/files/2023-02/1407.pdf" target="_blank" rel="noopener" class="num">1407</a>
      ${nx ? `<br>${esc(tr('من'))} <span class="num">${fdate(nx.from)}</span>: <span class="num">${money(nx.full)}</span> ${esc(tr('فأكثر = 1، ومن'))} <span class="num">${money(nx.half)}</span> ${esc(tr('إلى أقل منه = نصف'))}، ${esc(tr('وذو الإعاقة = 4 والعمل المرن = 1 بأجر'))} <span class="num">${money(nx.w_min.disabled)}</span> ${esc(tr('فأكثر'))} · ${src(nx)}` : ''}
      ${r.checked_on ? `<br>${esc(tr('أرقام منشأتك'))}: ${esc(tr('تحققت منها المنشأة في'))} <span class="num">${fdate(r.checked_on)}</span>${r.source ? ' · ' + esc(r.source) : ''}` : ''}</div>` +
    hxKpi([['النسبة الحالية', (cur.pct || 0) + '%'], ['السعوديون الموزونون / الإجمالي', `${cur.saudi_w || 0} / ${cur.total || 0}`], ['المتوسط على ' + x.weeks + ' أسبوعا', (x.avg_pct || 0) + '%']]) +
    `<div class="card"><h2>${esc(tr('الأسابيع'))}</h2><div class="row" style="align-items:flex-end;gap:2px;height:120px;overflow-x:auto" role="img" aria-label="${esc(tr('نسبة التوطين لكل أسبوع'))}">${sr.map(w => `<div title="${esc(w.week + ' · ' + w.pct + '%' + (w.approx ? ' · ' + tr('تقريبي') : ''))}" style="flex:1;min-width:6px;height:${Math.round((+w.pct || 0) / mx * 100)}%;background:${w.approx ? 'var(--line3)' : 'var(--gold,#C9B27B)'};border-radius:2px 2px 0 0"></div>`).join('')}</div>
      ${x.approx ? `<p class="muted small">${esc(tr('الأسابيع الرمادية أُعيد بناؤها من تواريخ المباشرة والانتهاء بأجور اليوم (تقريبية)؛ تُحفظ كل أسبوع من الآن.'))}</p>` : ''}</div>
    <div class="card"><h2>${esc(tr('خطط التوطين'))}</h2><div id="nqt">${tbl([{ t: 'الخطة', h: p => esc(uN(p.title)) }, { t: 'النسبة بعد 12 شهرا', r: 1, h: p => `<span class="num">${(HRC.nitSim(cur, p.months, r.half_w)[11] || {}).pct}%</span>` }], plans, { onRow: true, empty: 'لا توجد خطط' })}</div></div>`;
  hxOn(page, 'nqr', () => modal(tr('قواعد منشأتي من قوى'), `<p class="muted small">${esc(tr('الحقل الفارغ = الرقم الرسمي الساري بحسب التاريخ (يظهر باهتا). اكتب رقما فقط إذا اختلف ما تعرضه منصة قوى لمنشأتك.'))}</p>
      <div class="fg">${field('حد الأجر للاحتساب الكامل', hxNum('full', r.full, 'min="0" placeholder="' + of.full + '"'))}${field('حد الأجر لنصف الاحتساب', hxNum('half', r.half, 'min="0" placeholder="' + of.half + '"'))}${field('وزن النصف', hxNum('half_w', r.half_w, 'min="0" max="1" placeholder="' + of.half_w + '"'))}
      ${field('عدد الأسابيع في المتوسط', inp('weeks', r.weeks || '', 'type="number" min="1" max="52" placeholder="26"'))}</div>
      <div class="tw"><table><thead><tr><th>${esc(tr('الفئة'))}</th><th>${esc(tr('الوزن في السعوديين'))}</th><th>${esc(tr('الاحتساب في الإجمالي'))}</th></tr></thead><tbody>${Object.entries(HX_NCAT).map(([k, t]) => `<tr><td>${esc(tr(t))}</td>
        <td><input name="w_${k}" type="number" step="0.001" min="0" max="5" style="width:90px" value="${esc((r.w || {})[k] == null ? '' : r.w[k])}" placeholder="${esc((of.w || {})[k] == null ? '' : of.w[k])}">${(of.w_min || {})[k] ? ` <span class="muted small">${esc(tr('بأجر'))} <span class="num">${money(of.w_min[k])}</span> ${esc(tr('فأكثر'))}</span>` : ''}</td><td><input name="t_${k}" type="number" step="0.001" min="0" max="5" style="width:90px" value="${esc((r.t || {})[k] == null ? '' : r.t[k])}"></td></tr>`).join('')}</tbody></table></div>
      <div class="fg">${field('المصدر', inp('source', r.source || '', 'maxlength="300"'), 'wide')}${field('تاريخ التحقق', hxDate('checked_on', r.checked_on || today()))}</div>`,
    { wide: true, onOk: async f => { const w = {}, t = {}; Object.keys(HX_NCAT).forEach(k => { w[k] = f['w_' + k]; t[k] = f['t_' + k]; });
      await db.rpc('nitaqat_rules_set', { p_company: S.cid, p: { w, t, full: f.full, half: f.half, half_w: f.half_w, weeks: f.weeks, source: f.source, checked_on: f.checked_on } }); route(); } }));
  hxOn(page, 'nqc', () => modal(tr('فئة موظف'), `<div class="fg">${field('الموظف', hxEmpSel(hxActive(em)), 'wide')}${field('الفئة', `<select name="c"><option value="">${esc(tr('بدون فئة خاصة'))}</option>${Object.entries(HX_NCAT).map(([k, t]) => opt(k, tr(t))).join('')}</select>`, 'wide')}</div>`,
    { onOk: async f => { await db.rpc('nit_cat_set', { p_emp: f.e, p_cat: f.c || null }); cache.emps = null; route(); } }));
  const pBox = p => { const ms = (p && p.months) || Array.from({ length: 12 }, () => ({})), now = new Date();
    const d = modal(p ? uN(p.title) : tr('خطة جديدة'), `${field('العنوان', inp('title', p ? p.title : tr('خطة توطين'), 'maxlength="120" required'))}<div class="tw"><table><thead><tr><th>${esc(tr('الشهر'))}</th><th>${esc(tr('تعيين سعوديين'))}</th><th>${esc(tr('خروج سعوديين'))}</th>
      <th>${esc(tr('رفع أجر سعوديين للاحتساب الكامل'))}</th><th>${esc(tr('تعيين غير سعوديين'))}</th><th>${esc(tr('خروج غير سعوديين'))}</th><th>${esc(tr('النسبة'))}</th></tr></thead><tbody>${ms.map((m, i) => `<tr><td class="num">${new Date(now.getFullYear(), now.getMonth() + i + 1, 1).toISOString().slice(0, 7)}</td>
      ${['sh', 'sx', 'sw', 'fh', 'fx'].map(k => `<td><input name="${k}${i}" type="number" min="0" max="999999" style="width:64px" value="${esc(m[k] || '')}"></td>`).join('')}<td class="num" data-pc="${i}"></td></tr>`).join('')}</tbody></table></div>
      ${p ? `<button type="button" class="btn sm" id="nqd">${esc(tr('حذف الخطة'))}</button>` : ''}`, { wide: true, onOk: async f => { await db.rpc('nitaqat_plan_save', { p_company: S.cid, p_id: p ? p.id : null, p_title: f.title, p_months: read(f) }); route(); } });
    const read = f => ms.map((_, i) => { const o = {}; ['sh', 'sx', 'sw', 'fh', 'fx'].forEach(k => { if (+f[k + i] > 0) o[k] = String(Math.round(+f[k + i])); }); return o; });
    const draw = () => { const sim = HRC.nitSim(cur, read(formData($('#mform', d))), r.half_w); sim.forEach((x0, i) => { $(`[data-pc="${i}"]`, d).textContent = x0.pct + '%'; }); };
    d.addEventListener('input', draw); draw();
    if (p) $('#nqd', d).onclick = () => busy($('#nqd', d), async () => { try { await db.rpc('nitaqat_plan_delete', { p_id: p.id }); d.close(); route(); } catch (e) { toast(e.message); } }); };
  hxOn(page, 'nqp', () => pBox(null));
  bindRows($('#nqt', page), plans, pBox);
};

/* ======================= Saudization support programmes (Hadaf, Tamheer) ======================= */
const HX_PRG = { hadaf_wage: 'دعم الأجور (هدف)', tamheer: 'تمهير', hadaf_training: 'دعم التدريب (هدف)', other: 'برنامج آخر' };
const HX_SPS = { active: ['قائم', 'ok'], ended: ['انتهى', ''], stopped: ['توقف', 'bad'] };
// HRDF employment support factors, +10% each (programme guide for establishments, Feb 2026; figures in hrcalc.js)
const HX_HF = { female: 'موظفة', disabled: 'ذو إعاقة', sme: 'منشأة صغيرة أو متوسطة أو متناهية الصغر', sector: 'قطاع اقتصادي مستهدف', outside: 'خارج الرياض وجدة والدمام والخبر', occupation: 'مهنة مستهدفة' };
const HX_HDF = 'https://www.hrdf.org.sa/en/programs/facilities/enable/employment-support/', HX_TMH = 'https://www.hrdf.org.sa/en/products-and-services/programs/establishments/training/graduate-development/',
  HX_HDG = 'https://www.hrdf.org.sa/media/x4shbz33/program-guide-for-establishments-2026-en.pdf';
VIEWS['#/hadaf'] = async page => {
  if (!(has('owner', 'admin', 'hr', 'finance') || hrCan('hr_pay'))) return hxNo(page);
  const [rows, em] = await Promise.all([db.rpc('support_overview', { p_company: S.cid }), employeesMap()]), hr = isHR();
  page.innerHTML = hxHead('برامج دعم التوطين', 'الموظفون والمتدربون المدعومون: البرنامج ونسبة الدعم وسقفه ومدته وشروط الاستمرار، وتواريخ المطالبة والانتهاء، والمبالغ المطالب بها والمستلمة، والتكلفة الفعلية بعد الدعم. الأرقام الافتراضية من دليل برامج صندوق تنمية الموارد البشرية (فبراير 2026)، وتُعدَّل لكل سجل بحسب اتفاقيتك.',
      hr ? hxBtn('hdn', 'تسجيل دعم', 'pri') : '') +
    hxKpi([['برامج قائمة', rows.filter(r => r.status === 'active').length], ['الدعم الشهري', rows.filter(r => r.status === 'active').reduce((s, r) => s + n0(r.monthly), 0), 1],
      ['مطالب به ولم يُستلم', rows.reduce((s, r) => s + n0(r.outstanding), 0), 1], ['ينتهي خلال 60 يوما', rows.filter(r => r.ending_soon).length]]) +
    `<div class="card"><h2>${esc(tr('حالة الأرقام الافتراضية'))}</h2><div class="row small" style="gap:8px;flex-wrap:wrap">${[['ok', 'دعم التوظيف: 30% وحد 3,000 ريال و24 شهرا (من صفحة الصندوق)'], ['ok', 'تمهير: مكافأة 3,000 ريال ومن 3 إلى 6 أشهر (من صفحة الصندوق)'], ['wait', 'تمهير: نسبة الحضور 75% (للتحقق)'], ['wait', 'أي برنامج أو اتفاقية أخرى: تدخلها من اتفاقيتك مع الصندوق (للتحقق)']].map(([c, t]) => `<span class="badge ${c}">${esc(tr(c === 'ok' ? 'من المصدر' : 'للتحقق'))}</span> <span>${esc(tr(t))}</span>`).join('')}</div>
      <p class="muted small">${esc(tr('راجع شروط البرنامج في حسابك لدى الصندوق قبل كل مطالبة، فالشروط تتغير.'))}</p></div>
    <div class="card" id="hdt">${tbl([{ t: 'المدعوم', h: r => esc(uT(r.who) || '') + `<div class="muted small">${esc(tr(HX_PRG[r.program] || r.program))}${r.ref_no ? ' · <span class="num">' + esc(r.ref_no) + '</span>' : ''}</div>` },
      { t: 'المدة', h: r => `<span class="num">${fdate(r.start_on)} – ${fdate(r.end_on)}</span>` }, { t: 'الدعم الشهري', r: 1, h: r => (r.monthly == null ? '—' : money(r.monthly)) + (r.program === 'hadaf_wage' && r.wage != null && !HRC.hadafEligible(r.wage, r.start_on > today() ? r.start_on : today(), r.start_on) ? ` <span class="badge wait" title="${esc(tr('الأجر المؤهل لدعم التوظيف من') + ' ' + HRC.hadafMin(r.start_on > today() ? r.start_on : today(), r.start_on).toLocaleString('en') + ' ' + tr('إلى 15,000 ريال'))}">${esc(tr('خارج نطاق الأجر المؤهل'))}</span>` : '') },
      { t: 'التكلفة الفعلية', r: 1, h: r => r.net_cost == null ? '—' : money(r.net_cost) }, { t: 'المطالب / المستلم', r: 1, h: r => money(r.claimed) + ' / ' + money(r.received) }, { t: 'الحالة', h: r => hxB(HX_SPS, r.status) + (r.ending_soon ? ` <span class="badge wait">${esc(tr('ينتهي قريبا'))}</span>` : '') }],
      rows, { onRow: true, empty: 'لا توجد برامج دعم مسجلة' })}</div>
    <p class="muted small">${esc(tr('المصادر'))}: <a href="${HX_HDF}" target="_blank" rel="noopener">${esc(tr('دعم التوظيف'))}</a> · <a href="${HX_TMH}" target="_blank" rel="noopener">${esc(tr('تمهير'))}</a> · <a href="${HX_HDG}" target="_blank" rel="noopener">${esc(tr('دليل برامج المنشآت 2026'))}</a></p>`;
  const saudis = hxActive(em).filter(e => e.is_saudi).length, tmh = rows.filter(x => x.program === 'tamheer' && x.status === 'active').length;
  const box = r => { const v = r || { program: 'hadaf_wage', status: 'active', support_pct: HRC.HADAF.base, monthly_cap: HRC.HADAF.cap }; const d = modal(r ? uT(r.who) : tr('تسجيل دعم'), `<div class="fg">${field('الموظف', hxEmpSel(hxActive(em), v.employee_id, 'employee_id', false))}${field('أو اسم المتدرب', inp('trainee_name', v.trainee_name || '', 'maxlength="150"'))}
      ${field('البرنامج', `<select name="program">${Object.entries(HX_PRG).map(([k, t]) => opt(k, tr(t), v.program)).join('')}</select>`)}${field('اسم البرنامج/الاتفاقية', inp('name', v.name || '', 'maxlength="150"'))}${field('الرقم المرجعي', inp('ref_no', v.ref_no || '', 'maxlength="60"'))}
      ${field('من', hxDate('start_on', v.start_on, 1))}${field('إلى', hxDate('end_on', v.end_on, 1))}${field('نسبة الدعم من الأجر %', hxNum('support_pct', v.support_pct, 'min="0" max="100"'))}${field('السقف الشهري', hxNum('monthly_cap', v.monthly_cap, 'min="0"'))}
      ${field('أو مبلغ شهري ثابت', hxNum('monthly_amount', v.monthly_amount, 'min="0"'))}${field('يوم المطالبة من الشهر', inp('claim_day', v.claim_day || '', 'type="number" min="1" max="28"'))}
      ${field('شروط الاستمرار', '<textarea name="conditions" rows="2" maxlength="1000">' + esc(v.conditions || '') + '</textarea>', 'wide')}${field('الحالة', `<select name="status">${Object.entries(HX_SPS).map(([k, [t]]) => opt(k, tr(t), v.status)).join('')}</select>`)}${field('سبب التوقف', inp('stop_reason', v.stop_reason || '', 'maxlength="500"'))}</div>
      <div data-prg="hadaf_wage"><p class="small"><b>${esc(tr('دعم التوظيف'))}</b>: ${esc(tr('30% من الأجر، وتزيد 10% لكل عامل مما يلي، بحد أعلى 50% من الأجر أو 3,000 ريال شهريا أيهما أقل، لمدة 24 شهرا، والأجر من 4,000 إلى 15,000 ريال.'))} ${esc(tr('ويرتفع أقل أجر مدعوم إلى 5,000 ريال من 25 أبريل 2027 ثم 6,000 ريال من 25 أبريل 2028، وعلى الدعم القائم من دعم شهر مايو في السنتين.'))} <a href="https://www.al-madina.com/article/1011180" target="_blank" rel="noopener">${esc(tr('إعلان الصندوق'))}</a></p>
        <div class="row small" style="gap:10px;flex-wrap:wrap">${Object.entries(HX_HF).map(([k, t]) => `<label class="row" style="gap:4px"><input type="checkbox" data-hf="${k}"> ${esc(tr(t))}</label>`).join('')}</div></div>
      <div data-prg="tamheer"><p class="small"><b>${esc(tr('تمهير'))}</b>: ${esc(tr('مكافأة 3,000 ريال شهريا يصرفها الصندوق، من 3 إلى 6 أشهر؛ المتدرب سعودي عمره 30 سنة فأقل وخبرته سنة فأقل؛ المنشأة في النطاق الأخضر المتوسط فأعلى، والمتدربون 10% من السعوديين فأقل. نسبة الحضور 75% للتحقق (لم ترد في صفحة الصندوق).'))}</p>
        ${HRC.tamheerCheck({ trainees: tmh + (r ? 0 : 1), saudis }).includes('share') ? `<p class="small bad">${esc(tr('عدد متدربي تمهير يتجاوز 10% من الموظفين السعوديين'))} (<span class="num">${tmh + (r ? 0 : 1)} / ${saudis}</span>)</p>` : ''}</div>`,
    { onOk: async f => { await db.rpc('support_save', { p_company: S.cid, p_id: r ? r.id : null, p: f }); route(); } });
    const fm = $('#mform', d), el = n => fm.querySelector(`[name="${n}"]`);
    const show = () => { const pg = el('program').value; d.querySelectorAll('[data-prg]').forEach(x => { x.hidden = x.dataset.prg !== pg; }); };
    el('program').addEventListener('change', () => { const pg = el('program').value;
      if (pg === 'tamheer') { if (!el('monthly_amount').value) el('monthly_amount').value = HRC.TAMHEER.stipend; if (+el('support_pct').value === HRC.HADAF.base) el('support_pct').value = ''; if (+el('monthly_cap').value === HRC.HADAF.cap) el('monthly_cap').value = ''; }
      if (pg === 'hadaf_wage' && !el('monthly_amount').value) { if (!el('support_pct').value) el('support_pct').value = HRC.HADAF.base; if (!el('monthly_cap').value) el('monthly_cap').value = HRC.HADAF.cap; }
      show(); });
    d.querySelectorAll('[data-hf]').forEach(c => c.addEventListener('change', () => { const fl = {}; d.querySelectorAll('[data-hf]').forEach(x => { fl[x.dataset.hf] = x.checked; }); el('support_pct').value = HRC.hadafPct(fl); }));
    el('start_on').addEventListener('change', () => { const pg = el('program').value, st = el('start_on').value;
      if (st && !el('end_on').value && (pg === 'hadaf_wage' || pg === 'tamheer')) el('end_on').value = HRC.addMonths(st, pg === 'tamheer' ? HRC.TAMHEER.maxMonths : HRC.HADAF.months); });
    show(); };
  hxOn(page, 'hdn', () => box(null));
  bindRows($('#hdt', page), rows, r => { const d = modal(uT(r.who) || '', `<div class="row" style="gap:8px">${hr ? `<button type="button" class="btn" id="hde">${esc(tr('تعديل'))}</button>` : ''}</div>
      <h3>${esc(tr('مطالبة شهرية'))}</h3><div class="fg">${field('الشهر', `<input type="month" name="m" value="${today().slice(0, 7)}" required>`)}${field('المطالب به', hxNum('claimed', r.monthly, 'min="0"'))}${field('تاريخ المطالبة', hxDate('claimed_on', today()))}
      ${field('المستلم', hxNum('received', '', 'min="0"'))}${field('تاريخ الاستلام', hxDate('received_on', ''))}${field('ملاحظة', inp('note', '', 'maxlength="300"'), 'wide')}</div>`,
    { ok: 'حفظ المطالبة', onOk: async f => { await db.rpc('support_claim_save', { p_program: r.id, p_month: f.m + '-01', p: { claimed: f.claimed, received: f.received, claimed_on: f.claimed_on, received_on: f.received_on, note: f.note } }); route(); } });
    if ($('#hde', d)) $('#hde', d).onclick = async () => { const [row] = await hxGet('support_programs', { id: 'eq.' + r.id }); if (row) box(Object.assign(row, { who: r.who })); }; });
};

/* ======================= moving an employee to another company of the group ======================= */
VIEWS['#/grouptransfer'] = async page => {
  if (!has('owner', 'admin', 'hr')) return hxNo(page);
  const [tg, em, hist] = await Promise.all([db.rpc('group_transfer_targets', { p_company: S.cid }), employeesMap(), db.get('employee_transfers', { or: `(from_company.eq.${S.cid},to_company.eq.${S.cid})`, order: 'at.desc', limit: 200 }).catch(() => [])]);
  const cn = Object.fromEntries((S.companies || []).map(c => [c.company_id, c.name]));
  page.innerHTML = hxHead('النقل بين شركات المجموعة', 'ينقل الموظف إلى منشأة أخرى في المجموعة: إما بحفظ مدة الخدمة (يبقى تاريخ المباشرة ويُنقل رصيد الإجازة والمستندات والعائلة)، أو بتسويتها (مخالصة في المنشأة الأولى وبداية جديدة). العهد تُسلَّم أولا. نقل الكفالة ورخصة العمل يتم في المنصات الرسمية.',
      tg.length ? hxBtn('gtn', 'نقل موظف', 'pri') : '') + (tg.length ? '' : `<div class="note">${esc(tr('لا توجد منشأة أخرى في المجموعة تديرها.'))}</div>`) +
    `<div class="card">${tbl([{ t: 'التاريخ', h: h => fdate(h.on_date) }, { t: 'من', h: h => esc(cn[h.from_company] || '—') }, { t: 'إلى', h: h => esc(cn[h.to_company] || '—') }, { t: 'الطريقة', h: h => esc(tr(h.mode === 'carry' ? 'بحفظ مدة الخدمة' : 'بتسوية الخدمة')) },
      { t: 'رصيد الإجازة المنقول', r: 1, h: h => h.leave_days == null ? '—' : `<span class="num">${h.leave_days}</span>` }, { t: 'ملاحظة', h: h => esc(uN(h.note) || '') }], hist, { empty: 'لا توجد عمليات نقل' })}</div>`;
  hxOn(page, 'gtn', () => modal(tr('نقل موظف'), `<div class="fg">${field('الموظف', hxEmpSel(hxActive(em)), 'wide')}${field('إلى المنشأة', `<select name="to" required>${tg.map(c => opt(c.id, uN(c.name))).join('')}</select>`)}${field('تاريخ النقل', hxDate('on', today(), 1))}
      ${field('الطريقة', `<select name="mode">${opt('carry', tr('حفظ مدة الخدمة ونقل الرصيد'))}${opt('settle', tr('تسوية الخدمة ثم بداية جديدة'))}</select>`, 'wide')}${field('الرقم الوظيفي في المنشأة الجديدة', inp('no', '', 'required maxlength="20"'))}${field('ملاحظة', inp('n', '', 'maxlength="300"'), 'wide')}
      <p class="muted small wide">${esc(tr('الطريقة قرار المنشأة. عند «التسوية» تُصرف المكافأة وبدل الإجازة من مسير خارج الدورة (مخالصة نهائية) في المنشأة الأولى.'))}</p></div>`,
    { onOk: async f => { await db.rpc('group_transfer', { p_emp: f.e, p_to: f.to, p_on: f.on, p_mode: f.mode, p_emp_no: f.no, p_note: f.n || null }); cache.emps = null; toast(tr('تم النقل')); route(); } }));
};

/* ======================= advanced HR analytics ======================= */
VIEWS['#/hranalytics'] = async (page, arg, q) => {
  if (!isHR()) return hxNo(page);
  const y = hxYear(q), [x, ops] = await Promise.all([db.rpc('hr_analytics_plus', { p_company: S.cid, p_year: y }), hxGet('job_openings', { select: 'id,title,cost,status', order: 'created_at.desc', limit: 100 })]);
  // 0342: the turnover of the year from the one HR reference (the same figure on every HR screen); the regretted share over the same average
  const ref = await hrRef(y + '-01-01', String(y) + '-12-31' < today() ? y + '-12-31' : today()); if (ref) { x.turnover_pct = ref.turnover; if (n0(ref.avg_headcount) > 0) x.regretted_pct = Math.round(n0(x.regretted) / n0(ref.avg_headcount) * 1000) / 10; }
  page.innerHTML = hxHead('تحليلات الموارد البشرية المتقدمة', 'الدوران المؤسف وغير المؤسف، ودوران السنة الأولى، ومدة التوظيف وتكلفته، ومصادر التوظيف، ومعامل برادفورد للغياب، وساعات التدريب، ونطاق الإشراف.') +
    `<form id="hay" class="row" style="gap:6px;margin-bottom:8px"><input type="number" name="y" value="${y}" min="2020" max="2100" style="width:90px" aria-label="${esc(tr('السنة'))}"><button class="btn">${esc(tr('عرض'))}</button></form>` +
    hxKpi([['الدوران', (x.turnover_pct || 0) + '%'], ['الدوران المؤسف', (x.regretted_pct || 0) + '%'], ['دوران السنة الأولى', (x.first_year_pct || 0) + '%'], ['متوسط أيام التوظيف', x.time_to_hire == null ? '—' : x.time_to_hire],
      ['تكلفة التعيين', x.cost_per_hire || 0, 1], ['ساعات التدريب للموظف', x.training_per_emp || 0], ['متوسط نطاق الإشراف', x.span_avg || 0], ['موظفون لكل مدير', x.staff_per_manager || 0]]) + hrRefNote(ref) +
    `<div class="card"><h2>${esc(tr('ترك العمل'))}</h2><p class="small">${esc(tr('المغادرون'))} <b class="num">${x.leavers}</b> · ${esc(tr('مؤسف'))} <b class="num">${x.regretted}</b> · ${esc(tr('غير مؤسف'))} <b class="num">${x.non_regretted}</b> · ${esc(tr('غير مصنف'))} <b class="num">${x.unclassified}</b> — <a href="#/formeremps">${esc(tr('صنّف من «الموظفون السابقون»'))}</a></p></div>
    <div class="card"><h2>${esc(tr('مصادر التوظيف'))}</h2>${tbl([{ t: 'المصدر', h: s => esc(s.source || '—') }, { t: 'تقدّم', r: 1, h: s => `<span class="num">${s.applied}</span>` }, { t: 'قوبل', r: 1, h: s => `<span class="num">${s.interviewed}</span>` },
      { t: 'عُيّن', r: 1, h: s => `<span class="num">${s.hired}</span>` }, { t: 'نسبة التعيين', r: 1, h: s => `<span class="num">${s.rate}%</span>` }], x.sources || [], { page: false })}</div>
    <div class="card"><h2>${esc(tr('الوظائف: المدة والتكلفة'))}</h2><div id="hao">${tbl([{ t: 'الوظيفة', h: o => esc(uN(o.title)) }, { t: 'عُيّن', r: 1, h: o => `<span class="num">${o.hires}</span>` }, { t: 'الأيام حتى التعيين', r: 1, h: o => o.days == null ? '—' : `<span class="num">${o.days}</span>` },
      { t: 'تكلفة التوظيف', r: 1, h: o => o.cost == null ? '—' : money(o.cost) }], x.openings || [], { page: false, empty: 'لا يوجد' })}</div>${ops.length ? hxBtn('hac', 'إدخال تكلفة وظيفة') : ''}</div>
    <div class="card"><h2>${esc(tr('معامل برادفورد للغياب (مرات² × أيام)'))}</h2>${tbl([{ t: 'الموظف', h: b => esc(uN(b.name)) }, { t: 'مرات الغياب', r: 1, h: b => `<span class="num">${b.spells}</span>` }, { t: 'الأيام', r: 1, h: b => `<span class="num">${b.days}</span>` },
      { t: 'المعامل', r: 1, h: b => `<b class="num">${b.score}</b>` }], x.bradford || [], { empty: 'لا يوجد غياب' })}<p class="muted small">${esc(tr('مؤشر إداري شائع لتكرار الغياب القصير، وليس قاعدة نظامية؛ لا يُتخذ إجراء بناء عليه وحده.'))}</p></div>
    <div class="card"><h2>${esc(tr('نطاق الإشراف'))}</h2>${tbl([{ t: 'المدير', h: s => esc(uN(s.name)) }, { t: 'المرؤوسون المباشرون', r: 1, h: s => `<span class="num">${s.reports}</span>` }], x.spans || [], { empty: 'لا يوجد' })}</div>`;
  $('#hay', page).onsubmit = ev => { ev.preventDefault(); location.hash = '#/hranalytics?y=' + formData(ev.target).y; };
  hxOn(page, 'hac', () => modal(tr('تكلفة التوظيف'), `<div class="fg">${field('الوظيفة', `<select name="o">${ops.map(o => opt(o.id, uN(o.title))).join('')}</select>`, 'wide')}${field('التكلفة (إعلانات، وكالات، اختبارات)', hxNum('c', '', 'min="0" required'))}</div>`,
    { onOk: async f => { await db.upd('job_openings', { id: 'eq.' + f.o }, { cost: +f.c }); route(); } }));
};

/* ======================= pulse surveys: recurrence, heat map by department, action plans ======================= */
const HX_SA = { open: ['مفتوح', 'wait'], in_progress: ['جارٍ', 'info'], done: ['منجز', 'ok'] };
VIEWS['#/pulse'] = async (page, arg) => {
  const me = S.myEmp && S.myEmp.id, mgr = isMgr();
  if (!(isHR() || hrCan('hr_ann') || mgr)) return hxNo(page);
  const can0 = isHR() || hrCan('hr_ann');
  const [svs, acts, ds, em] = await Promise.all([can0 ? hxGet('surveys', { order: 'created_at.desc', limit: 100, select: 'id,title,status,repeat,next_on,series_id,kind,anonymous' }) : [], hxGet('survey_actions', { order: 'created_at.desc' }), hxDepts(), employeesMap()]);
  const dm = Object.fromEntries(ds.map(d => [d.id, d.name]));
  if (arg && can0) {
    const s = svs.find(v => v.id === arg) || {}, [hm, tr0] = await Promise.all([db.rpc('survey_heatmap', { p_survey: arg }), db.rpc('survey_trend', { p_survey: arg })]);
    const col = v => v == null ? '' : `background:hsl(${Math.round(Math.max(0, Math.min(1, (v - 1) / 4)) * 120)},60%,85%)`;
    page.innerHTML = `<div class="head"><div><a href="#/pulse" class="small back">${esc(tr('استبيانات النبض وخطط العمل'))}</a><h1>${esc(uN(s.title) || '')}</h1><div class="muted">${esc(arCount(hm.n || 0, 'إجابة'))}</div></div>
      <div class="row">${hxBtn('psr', s.repeat ? 'تعديل التكرار' : 'تكرار دوري')}${hxBtn('psa', 'خطة عمل', 'pri')}</div></div>
      <div class="card"><h2>${esc(tr('الخريطة الحرارية حسب القسم'))}</h2><div class="tw"><table><thead><tr><th>${esc(tr('القسم'))}</th><th>${esc(tr('الإجابات'))}</th>${(hm.questions || []).map(qq => `<th class="small">${esc(qq.t)}</th>`).join('')}</tr></thead><tbody>
        ${(hm.groups || []).map(g => `<tr><td>${esc(g.group === 'other' ? tr('أقسام أخرى مجتمعة') : uN(g.name) || '—')}</td><td class="num">${g.n}</td>${(hm.questions || []).map(qq => { const v = (g.vals || {})[qq.i]; return `<td class="num" style="${qq.type === 'enps' ? '' : col(v)}">${v == null ? '—' : v}</td>`; }).join('')}</tr>`).join('') || `<tr><td colspan="9" class="muted">${esc(tr('لا يكفي عدد الإجابات للعرض'))}</td></tr>`}</tbody></table></div>
        <p class="muted small">${esc(tr('لحماية الهوية لا يظهر قسم بأقل من 3 إجابات، وتُجمع الأقسام الصغيرة معا متى بلغت 3.'))}${hm.hidden ? ' ' + esc(tr('بعض الإجابات مخفية لقلتها.')) : ''}</p></div>
      ${(tr0 || []).length > 1 ? `<div class="card"><h2>${esc(tr('الاتجاه عبر الدورات'))}</h2>${tbl([{ t: 'الدورة', h: v => esc(uN(v.title)) }, { t: 'الإجابات', r: 1, h: v => `<span class="num">${v.n}</span>` }, { t: 'متوسط التقدير', r: 1, h: v => v.avg == null ? '—' : `<span class="num">${v.avg}</span>` },
        { t: 'eNPS', r: 1, h: v => v.enps == null ? '—' : `<span class="num">${v.enps}</span>` }], tr0, { page: false })}</div>` : ''}`;
    hxOn(page, 'psr', () => modal(tr('تكرار دوري'), `<div class="fg">${field('التكرار', `<select name="r">${opt('', tr('بدون تكرار'), s.repeat)}${opt('monthly', tr('شهري'), s.repeat)}${opt('quarterly', tr('ربع سنوي'), s.repeat)}</select>`)}${field('النسخة القادمة في', hxDate('n', s.next_on))}
        <p class="muted small wide">${esc(tr('في تاريخها تُفتح نسخة جديدة بنفس الأسئلة لمدة 14 يوما وتُغلق السابقة.'))}</p></div>`, { onOk: async f => { await db.rpc('survey_repeat_set', { p_survey: arg, p_repeat: f.r || null, p_next: f.n || null }); route(); } }));
    hxOn(page, 'psa', () => hxActBox(null, arg, ds, em));
    return;
  }
  const mine = a => a.owner_emp === me || (me && ds.some(d => d.id === a.department_id && d.head_id === me));
  const list = can0 ? acts : acts.filter(mine);
  page.innerHTML = hxHead('استبيانات النبض وخطط العمل', 'كرّر الاستبيان شهريا أو ربع سنويا، واعرض النتائج حسب القسم مع حماية الهوية، وتابع خطط العمل التي يلتزم بها المدراء بعد النتائج.',
      can0 ? hxBtn('pud', 'فتح النسخ المستحقة') + `<a class="btn" href="#/surveys">${esc(tr('الاستبيانات'))}</a>` : '') +
    (can0 ? `<div class="card"><h2>${esc(tr('الاستبيانات'))}</h2><div id="pus">${tbl([{ t: 'الاستبيان', h: v => esc(uN(v.title)) }, { t: 'الحالة', h: v => badge(v.status === 'open' ? 'pending' : 'approved') },
      { t: 'التكرار', h: v => v.repeat ? esc(tr(v.repeat === 'monthly' ? 'شهري' : 'ربع سنوي')) + ` <span class="muted small num">${fdate(v.next_on)}</span>` : '—' }], svs, { onRow: true, empty: 'لا توجد استبيانات' })}</div></div>` : '') +
    `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('خطط العمل'))}</h2>${hxBtn('pua', 'خطة عمل', 'pri')}</div><div id="put">${tbl([{ t: 'الإجراء', h: a => esc(uN(a.title)) + (a.note ? `<div class="muted small">${esc(uN(a.note))}</div>` : '') },
      { t: 'القسم', h: a => esc(dm[a.department_id] || '—') }, { t: 'المسؤول', h: a => esc(uT((em[a.owner_emp] || {}).full_name) || '—') }, { t: 'الموعد', h: a => fdate(a.due_on) }, { t: 'الحالة', h: a => hxB(HX_SA, a.status) }], list, { onRow: true, empty: 'لا توجد خطط عمل' })}</div></div>`;
  if (can0) bindRows($('#pus', page), svs, v => location.hash = '#/pulse/' + v.id);
  bindRows($('#put', page), list, a => hxActBox(a, a.survey_id, ds, em));
  hxOn(page, 'pua', () => hxActBox(null, null, ds, em));
  hxOn(page, 'pud', b => busy(b, async () => { try { const n = await db.rpc('survey_repeat_due', { p_company: S.cid }); toast(n ? tr('فُتحت نسخ') + ' ' + n : tr('لا توجد نسخ مستحقة')); route(); } catch (e) { toast(e.message); } }));
};
function hxActBox(a, survey, ds, em) {
  const v = a || { status: 'open' };
  modal(a ? tr('خطة عمل') : tr('خطة عمل جديدة'), `<div class="fg">${field('الإجراء', inp('title', v.title || '', 'required maxlength="300"'), 'wide')}${field('القسم', hxPick(ds, v.department_id, 'department_id'))}
    ${field('المسؤول', hxEmpSel(hxActive(em), v.owner_emp, 'owner_emp', false))}${field('الموعد', hxDate('due_on', v.due_on))}${field('الحالة', `<select name="status">${Object.entries(HX_SA).map(([k, [t]]) => opt(k, tr(t), v.status)).join('')}</select>`)}
    ${field('ملاحظة', inp('note', v.note || '', 'maxlength="1000"'), 'wide')}</div>`,
  { onOk: async f => { await db.rpc('survey_action_save', { p_company: S.cid, p_id: a ? a.id : null, p: Object.assign({ survey_id: survey || null }, f) }); route(); } });
}
