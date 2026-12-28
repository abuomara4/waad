'use strict';
/* ===== 0309: projects — the portfolio in colours (time, cost, scope) grouped by department, customer or manager, with a printable
   report; cost budget by line and cost type against the books; milestone billing; closing checklist and lessons learned; site safety
   and intellectual property per project; research and development projects and their phases; dependency types and working days. ===== */

const RAG_C = { green: ['#16a34a', 'أخضر'], amber: ['#d97706', 'أصفر'], red: ['#dc2626', 'أحمر'], none: ['#9ca3af', 'لا يُقاس'] };
const ragDot = c => `<span title="${esc(tr(RAG_C[c][1]))}" aria-label="${esc(tr(RAG_C[c][1]))}" style="display:inline-block;width:12px;height:12px;border-radius:50%;background:${RAG_C[c][0]};vertical-align:middle"></span>`;
const COST_T = { material: 'مواد', labor: 'عمالة', subcontract: 'مقاولو الباطن', equipment: 'معدات', overhead: 'مصاريف عامة', other: 'أخرى' };
const CLOSE_L = [['final_invoice', 'أُصدرت الفاتورة أو المستخلص الختامي'], ['retention', 'سُوّيت المحتجزات (أُفرج عنها أو جُدولت)'], ['subcontracts', 'سُوّيت حسابات مقاولي الباطن والموردين'],
  ['custody', 'سُوّيت العهد النقدية والعينية للفريق'], ['documents', 'أُرشفت المستندات والمخططات والمحاضر'], ['handover', 'وُقّع محضر الاستلام مع العميل']];
const LES_A = { scope: 'النطاق', time: 'الوقت', cost: 'التكلفة', quality: 'الجودة', safety: 'السلامة', procurement: 'المشتريات', people: 'الفريق', customer: 'العميل', risk: 'المخاطر', other: 'أخرى' };

/* ----- the portfolio ----- */
const PF_ISP = { low: 'منخفضة', medium: 'متوسطة', high: 'عالية', critical: 'حرجة' }, PF_ISR = { low: 1, medium: 2, high: 3, critical: 4 };   // 0342: open issues in the portfolio report
VIEWS['#/portfolio'] = async (page, arg, q) => {
  if (!prjOffice() && !S.myPM) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const by = (q && q.get('g')) || 'department_id';
  const [projs, pnl, em, deps, parties, cos, risks, iss] = await Promise.all([db.get('projects', Object.assign(C(), { order: 'no' })), db.rpc('project_pnl', { p_company: S.cid }).catch(() => []), prjPeople(),
    db.get('departments', Object.assign(C(), { select: 'id,name,name_en' })).catch(() => []), db.get('parties', Object.assign(C(), { kind: 'eq.customer', select: 'id,name' })).catch(() => []),
    db.get('project_change_orders', Object.assign(C(), { status: 'in.(draft,sent)', select: 'project_id' })).catch(() => []), db.get('project_risks', Object.assign(C(), { status: 'eq.open', select: 'project_id,probability,impact' })).catch(() => []),
    db.get('project_issues', Object.assign(C(), { status: 'in.(open,doing)', select: 'id,project_id,no,title,priority,due_date,escalated,owner_emp,status', order: 'created_at' })).catch(() => [])]);   // 0342: the issue log in the report
  const cfg = (S.company || {}).proj_settings || {}, td = today(), rm = {}; pnl.forEach(r => rm[r.project_id] = r);
  const dn = {}; deps.forEach(d => dn[d.id] = (LANG === 'en' && d.name_en) || uN(d.name)); const pn = {}; parties.forEach(x => pn[x.id] = x.name);
  const nm = id => { const e = em[id]; return e ? ((LANG === 'en' && e.full_name_en) || uT(e.full_name)) : ''; };
  const rows = projs.filter(p => p.status !== 'cancelled').map(p => { const r = rm[p.id] || {}, pg = r.progress || {}, cost = n0(r.cost) + n0(r.unposted_labor);
    const x = { p, contract: n0(r.contract), cost, budget: n0(r.cost_budget), margin: r.margin, actual: n0(pg.actual), planned: pg.planned, open_cos: cos.filter(c => c.project_id === p.id).length,
      risks: risks.filter(k => k.project_id === p.id && n0(k.probability) * n0(k.impact) >= 12).length, issues: iss.filter(k => k.project_id === p.id).length, department_id: p.department_id, party_id: p.party_id, manager_id: p.manager_id };
    x.rag = PRG.rag({ actual: x.actual, planned: x.planned, status: p.status, due: p.due_date, budget: x.budget, cost, scope: p.scope_rag, open_cos: x.open_cos }, cfg, td); return x; });
  const gname = k => by === 'department_id' ? (dn[k] || tr('بلا إدارة')) : by === 'party_id' ? (pn[k] || tr('بلا عميل')) : by === 'manager_id' ? (nm(k) || tr('بلا مدير')) : '';
  const cnt = c => rows.filter(x => x.rag.overall === c).length, G = PRG.groups(rows, by);
  page.innerHTML = `<div class="head"><div><a href="#/projects" class="small back">${esc(tr('المشاريع'))}</a><h1>${esc(tr('محفظة المشاريع'))}</h1><div class="muted small">${esc(tr('لون كل مشروع في الوقت والتكلفة والنطاق، والأسوأ منها هو لونه العام. الحدود من إعدادات المشاريع.'))}</div></div>
      <div class="row"><button class="btn" id="pfx">${esc(tr('تقرير المحفظة (Excel وPDF وWord)'))}</button>${prjOffice() ? `<button class="btn" id="pfs">${esc(tr('إعدادات المشاريع'))}</button>` : ''}<a class="btn" href="#/lessons">${esc(tr('الدروس المستفادة'))}</a><a class="btn" href="#/rdreport">${esc(tr('البحث والتطوير'))}</a></div></div>
    <div class="grid" style="margin-bottom:12px">${['red', 'amber', 'green', 'none'].map(c => `<div class="card kpi"><div class="muted small">${ragDot(c)} ${esc(tr(RAG_C[c][1]))}</div><div class="v num">${cnt(c)}</div></div>`).join('')}</div>
    <div class="seg" style="margin-bottom:10px">${[['department_id', 'حسب الإدارة'], ['party_id', 'حسب العميل'], ['manager_id', 'حسب مدير المشروع']].map(([k, t]) => `<a class="${by === k ? 'on' : ''}" href="#/portfolio?g=${k}">${esc(tr(t))}</a>`).join('')}</div>
    <div id="pfr"><div class="card"><h2>${esc(tr('الملخص'))}</h2>${tbl([{ t: 'المجموعة', h: k => `<b>${esc(gname(k))}</b>` }, { t: 'المشاريع', r: 1, h: k => `<span class="num">${G[k].n}</span>` },
      { t: 'الألوان', h: k => ['red', 'amber', 'green'].map(c => G[k][c] ? `${ragDot(c)} <span class="num">${G[k][c]}</span>` : '').join(' ') }, { t: 'قيمة العقود', r: 1, h: k => money(G[k].contract) }, { t: 'التكلفة الفعلية', r: 1, h: k => money(G[k].cost) }], Object.keys(G), { page: false, search: false })}</div>
    <div class="card"><h2>${esc(tr('المشاريع'))}</h2>${tbl([{ t: 'المشروع', h: x => `<span class="num small">${esc(x.p.no)}</span> <b data-nt>${esc(x.p.name)}</b><div class="small muted">${esc(gname(x[by]))}</div>` },
      { t: 'الوقت', h: x => ragDot(x.rag.time) }, { t: 'التكلفة', h: x => ragDot(x.rag.cost) }, { t: 'النطاق', h: x => ragDot(x.rag.scope) }, { t: 'العام', h: x => ragDot(x.rag.overall) + ' <span class="small">' + esc(tr(RAG_C[x.rag.overall][1])) + '</span>' },
      { t: 'الإنجاز الفعلي / المخطط', h: x => `<span class="num">${Math.round(x.actual)}%${x.planned == null ? '' : ' / ' + Math.round(x.planned) + '%'}</span>` }, { t: 'العقد', r: 1, h: x => money(x.contract) }, { t: 'الموازنة', r: 1, h: x => money(x.budget) },
      { t: 'التكلفة', r: 1, h: x => money(x.cost) }, { t: 'الهامش المتوقع', r: 1, h: x => x.margin == null ? '—' : `<span class="num ${n0(x.margin) < 0 ? 'bad' : ''}">${money(x.margin)}</span>` },
      { t: 'مخاطر عالية', r: 1, h: x => `<span class="num ${x.risks ? 'bad' : ''}">${x.risks}</span>` }, { t: 'أوامر تغيير معلقة', r: 1, h: x => `<span class="num">${x.open_cos}</span>` }, { t: 'قضايا مفتوحة', r: 1, h: x => `<span class="num ${x.issues ? 'bad' : ''}">${x.issues}</span>` }, { t: 'ملاحظة النطاق', h: x => `<span class="small" data-nt>${esc(x.p.scope_note || '')}</span>` }],
      rows.sort((a, b) => PRG.RANK[b.rag.overall] - PRG.RANK[a.rag.overall]), { onRow: true, empty: 'لا توجد مشاريع' })}</div>
    <div class="card" id="pfiss"><h2>${esc(tr('القضايا المفتوحة'))} <span class="num small muted">${iss.length}</span></h2>${tbl([{ t: 'المشروع', h: k => { const x = rows.find(r => r.p.id === k.project_id); return x ? `<span class="num small">${esc(x.p.no)}</span> <span data-nt>${esc(x.p.name)}</span>` : ''; } },
      { t: 'القضية', h: k => `<span class="num small">${esc(k.no)}</span> <span data-nt>${esc(k.title)}</span>${k.escalated ? ` <span class="badge bad">${esc(tr('مصعّدة'))}</span>` : ''}` }, { t: 'الأولوية', h: k => esc(tr(PF_ISP[k.priority] || k.priority)) },
      { t: 'المسؤول', h: k => esc(nm(k.owner_emp) || '—') }, { t: 'الاستحقاق', h: k => k.due_date ? `<span class="num ${k.due_date < td ? 'bad' : ''}">${fdate(k.due_date)}</span>` : '—' }],
      iss.filter(k => rows.some(r => r.p.id === k.project_id)).sort((a, b) => (PF_ISR[b.priority] || 0) - (PF_ISR[a.priority] || 0) || String(a.due_date || '9').localeCompare(String(b.due_date || '9'))), { empty: 'لا توجد قضايا مفتوحة' })}</div></div>`;
  bindRows($('#pfr', page).children[1], rows, x => location.hash = '#/projects/' + x.p.id);
  $('#pfx', page).onclick = () => exportMenu($('#pfr', page), 'portfolio-' + td, tr('تقرير محفظة المشاريع') + ' ' + td);
  if ($('#pfs', page)) $('#pfs', page).onclick = () => modal(tr('إعدادات المشاريع'), `<div class="fg">${field('حد الأصفر (نقاط مئوية)', inp('amber', cfg.amber ?? 5, 'type="number" min="1" max="50" step="0.5"'))}${field('حد الأحمر (نقاط مئوية)', inp('red', cfg.red ?? 10, 'type="number" min="2" max="90" step="0.5"'))}</div>
      ${has('owner', 'admin') ? `<label class="row small" style="gap:6px;margin-top:8px"><input type="checkbox" name="rd" style="width:auto"${cfg.rd_cap ? ' checked' : ''}> ${esc(tr('السماح برسملة تكاليف مرحلة التطوير في مشاريع البحث والتطوير'))}</label>
      <p class="small muted">${esc(tr('للتحقق: متى تُرسمل تكاليف التطوير ومتى تبقى مصروفا قرار محاسبي تتخذه المنشأة مع مراجع حساباتها حسب المعيار المحاسبي المعتمد لديها؛ وعد لا يحدده.'))}</p>` : ''}`,
    { onOk: async f => { await db.rpc('proj_settings_set', { p_company: S.cid, p: { amber: +f.amber, red: +f.red, rd_cap: !!f.rd } }); await loadContext(); toast(tr('تم الحفظ')); route(); } });
};

/* ----- lessons learned, searchable across projects ----- */
VIEWS['#/lessons'] = async (page, arg, q) => {
  const s = (q && q.get('q')) || '', a = (q && q.get('a')) || '';
  const rows = await db.rpc('lessons_search', { p_company: S.cid, p_q: s || null, p_area: a || null });
  page.innerHTML = `<div class="head"><div><a href="#/portfolio" class="small back">${esc(tr('محفظة المشاريع'))}</a><h1>${esc(tr('الدروس المستفادة'))}</h1><div class="muted small">${esc(tr('ما تعلمته المشاريع السابقة، يبحث فيه كل مدير مشروع قبل أن يبدأ.'))}</div></div></div>
    <form id="lsq" class="row" style="gap:6px;margin-bottom:10px;flex-wrap:wrap"><input name="q" value="${esc(s)}" placeholder="${esc(tr('كلمة مثل: توريد، تأخر، عميل'))}" aria-label="${esc(tr('بحث'))}" style="max-width:300px"><select name="a" aria-label="${esc(tr('المجال'))}"><option value="">${esc(tr('كل المجالات'))}</option>${Object.entries(LES_A).map(([k, t]) => opt(k, tr(t), a)).join('')}</select><button class="btn">${esc(tr('بحث'))}</button></form>
    <div class="card" id="lsl">${tbl([{ t: 'المشروع', h: x => `<span data-nt>${esc(x.project)}</span>` }, { t: 'المجال', h: x => esc(tr(LES_A[x.area] || x.area)) }, { t: 'ما حدث', h: x => `<span data-nt>${esc(x.what)}</span>` }, { t: 'الدرس', h: x => `<b data-nt>${esc(x.lesson)}</b>` }, { t: 'كلمات', h: x => `<span class="small" data-nt>${esc(x.tags || '')}</span>` }, { t: 'سجله', h: x => esc(x.by || '') }], rows, { empty: 'لا توجد دروس مسجلة' })}
      <div class="row" style="margin-top:8px"><button type="button" class="btn sm" id="lsx">${esc(tr('تصدير'))}</button></div></div>`;
  $('#lsq', page).onsubmit = e => { e.preventDefault(); const f = formData(e.target); location.hash = '#/lessons?q=' + encodeURIComponent(f.q) + '&a=' + f.a; };
  $('#lsx', page).onclick = () => exportMenu($('#lsl', page), 'lessons-learned', tr('الدروس المستفادة'));
};

/* ----- research and development spending ----- */
VIEWS['#/rdreport'] = async (page, arg, q) => {
  const y = +((q && q.get('y')) || today().slice(0, 4)), rows = await db.rpc('rd_report', { p_company: S.cid, p_from: y + '-01-01', p_to: y + '-12-31' });
  const sum = k => rows.reduce((a, x) => a + n0(x[k]), 0);
  page.innerHTML = `<div class="head"><div><a href="#/portfolio" class="small back">${esc(tr('محفظة المشاريع'))}</a><h1>${esc(tr('إنفاق البحث والتطوير'))} <span class="num">${y}</span></h1><div class="muted small">${esc(tr('مشاريع البحث والتطوير من الدفاتر: مرحلة البحث قبل تاريخ بدء التطوير، ومرحلة التطوير بعده، وما نُقل منها إلى أصل تحت التطوير.'))}</div></div>
      <div class="row"><a class="btn" href="#/rdreport?y=${y - 1}">${y - 1}</a><a class="btn" href="#/rdreport?y=${y + 1}">${y + 1}</a></div></div>
    <div class="grid" style="margin-bottom:12px">${[['البحث', sum('research')], ['التطوير', sum('development')], ['المرسمل', sum('capitalised')]].map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num">${money(v)}</div></div>`).join('')}</div>
    <div class="card" id="rdl">${tbl([{ t: 'المشروع', h: x => `<span class="num small">${esc(x.no)}</span> <b data-nt>${esc(x.name)}</b>` }, { t: 'بداية التطوير', h: x => fdate(x.dev_from) }, { t: 'البحث', r: 1, h: x => money(x.research) }, { t: 'التطوير', r: 1, h: x => money(x.development) },
      { t: 'المرسمل', r: 1, h: x => money(x.capitalised) }, { t: 'ساعات الفريق', r: 1, h: x => `<span class="num">${r2(x.hours)}</span>` }], rows, { onRow: true, empty: 'لا توجد مشاريع بحث وتطوير. صنّف المشروع «بحث وتطوير» من تعديله.' })}
      <div class="row" style="margin-top:8px"><button type="button" class="btn sm" id="rdx">${esc(tr('تصدير'))}</button></div></div>`;
  $('#rdx', page).onclick = () => exportMenu($('#rdl', page), 'rnd-' + y, tr('إنفاق البحث والتطوير') + ' ' + y);
  bindRows($('#rdl', page), rows, x => location.hash = '#/projects/' + x.id + '?t=budget');
};

/* ----- the project's extra fields and tabs (projects.js calls these) ----- */
function prjFormX(v, deps) {
  const wd = v.work_days || [], D = ['الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت'];
  return `${field('الإدارة', `<select name="department_id">${none(v.department_id)}${deps.map(d => opt(d.id, (LANG === 'en' && d.name_en) || uN(d.name), v.department_id)).join('')}</select>`)}
    ${field('لون النطاق (يحدده مدير المشروع)', `<select name="scope_rag"><option value="">—</option>${['green', 'amber', 'red'].map(c => opt(c, tr(RAG_C[c][1]), v.scope_rag)).join('')}</select>`)}
    ${field('ملاحظة النطاق', inp('scope_note', v.scope_note, 'maxlength="500"'), 'wide')}
    <div class="wide"><b class="small">${esc(tr('أيام العمل للجدول الزمني (فارغ = أيام تقويمية)'))}</b><div class="row small" style="gap:8px;flex-wrap:wrap">${D.map((t, i) => `<label class="row" style="gap:4px"><input type="checkbox" data-wd="${i}" style="width:auto"${wd.includes(i) ? ' checked' : ''}> ${esc(tr(t))}</label>`).join('')}</div></div>
    <label class="row small" style="gap:6px"><input type="checkbox" name="rd" style="width:auto"${v.rd ? ' checked' : ''}> ${esc(tr('مشروع بحث وتطوير'))}</label>${field('بداية مرحلة التطوير (لمشاريع البحث والتطوير)', inp('rd_dev_from', v.rd_dev_from, 'type="date"'))}${prjGovForm(v)}`;
}
function prjFormGet(f, d) {
  const wd = $$('[data-wd]:checked', d).map(x => +x.dataset.wd);
  return { department_id: blank(f.department_id), scope_rag: blank(f.scope_rag), scope_note: blank(f.scope_note), work_days: wd.length ? wd : null, rd: !!f.rd, rd_dev_from: blank(f.rd_dev_from), ...prjGovGet(f) };
}
/* 0401: a government contract (Government Tenders and Procurement Law M/76, Arts. 59, 63, 70, 71): the final guarantee's deadline and the cap on delay penalties.
   The database works the figures out (govc_terms); nothing is calculated here. */
const GOV_T = { supply: 'توريد', service: 'خدمات ذات تنفيذ مستمر', other: 'أعمال أو خدمات أخرى' };
const prjGovForm = v => `<details class="wide"${v.gov_type ? ' open' : ''}><summary>${esc(tr('عقد مع جهة حكومية'))}</summary><div class="fg" style="margin-top:8px">
    ${field('نوع العقد الحكومي', `<select name="gov_type"><option value="">${esc(tr('ليس عقدا حكوميا'))}</option>${Object.entries(GOV_T).map(([k, t]) => opt(k, tr(t), v.gov_type)).join('')}</select>`)}
    ${field('تاريخ إبلاغك بقرار الترسية', inp('gov_award_date', v.gov_award_date, 'type="date"'))}
    ${field('قيمة العقد شاملة الضريبة', inp('gov_value', v.gov_value, 'type="number" step="0.01" min="0.01"'))}
    ${field('نسبة الضمان النهائي % (فارغ = 5%)', inp('gov_lg_pct', v.gov_lg_pct, 'type="number" step="0.01" min="0.01" max="100"'))}
    ${field('الحد الأعلى لغرامة التأخير % (فارغ = حد النظام)', inp('gov_penalty_pct', v.gov_penalty_pct, 'type="number" step="0.01" min="0.01" max="100"'))}
    <label class="row small wide" style="gap:6px"><input type="checkbox" name="gov_lg_extended" style="width:auto"${v.gov_lg_extended ? ' checked' : ''}> ${esc(tr('مددت الجهة مهلة الضمان مدة مماثلة'))}</label>
    <label class="row small wide" style="gap:6px"><input type="checkbox" name="gov_lg_exempt" style="width:auto"${v.gov_lg_exempt ? ' checked' : ''}> ${esc(tr('العقد معفى من الضمان النهائي (م59/2)'))}</label></div></details>`;
const prjGovGet = f => f.gov_type ? { gov_type: f.gov_type, gov_award_date: blank(f.gov_award_date), gov_value: blank(f.gov_value), gov_lg_pct: blank(f.gov_lg_pct), gov_penalty_pct: blank(f.gov_penalty_pct), gov_lg_extended: !!f.gov_lg_extended, gov_lg_exempt: !!f.gov_lg_exempt }
  : { gov_type: null, gov_award_date: null, gov_value: null, gov_lg_pct: null, gov_penalty_pct: null, gov_lg_extended: false, gov_lg_exempt: false };
async function prjGovBox(body, p) {
  if (!p.gov_type) return;
  const g = await db.rpc('project_govc', { p_project: p.id }); if (!g || !body.isConnected) return;
  const row = (t, v) => `<tr><td>${esc(tr(t))}</td><td class="r">${v}</td></tr>`;
  const say = g.state === 'before' ? tr('أُبلغت بالترسية قبل العمل بالنظام الجديد (2 يناير 2027)، فلا تُحسب هذه الحدود هنا. راجع شروط عقدك.') : g.state === 'missing' ? tr('أدخل تاريخ إبلاغك بالترسية وقيمة العقد شاملة الضريبة من «تعديل» لتظهر المهلة والحدود.') : '';
  const lg = g.lg_required ? row('الضمان النهائي المطلوب', `<b>${money(g.lg_amount)}</b> <span class="num small muted">${+g.lg_pct}%</span>`) + row('آخر موعد لتقديمه', `<b>${fdate(g.lg_due)}</b>`)
      + row('المسجل على المشروع', `${money(g.lg_have)} <span class="badge ${g.lg_ok ? 'ok' : g.days < 0 ? 'bad' : 'wait'}">${esc(tr(g.lg_ok ? 'مكتمل' : g.days < 0 ? 'انتهت المهلة' : 'لم يكتمل'))}</span>`)
    : row('الضمان النهائي', esc(tr(g.lg_why === 'small' ? 'غير لازم: القيمة لا تتجاوز 300 ألف ريال' : 'غير لازم: حالة معفاة')));
  body.insertAdjacentHTML('beforeend', `<div class="card" id="pgov"><h2>${esc(tr('عقد حكومي'))} · ${esc(tr(GOV_T[p.gov_type]))}</h2>${say ? `<div class="note">${esc(say)}</div>` : `<div class="tw"><table><tbody>${lg}
      ${row('الحد الأعلى لغرامة التأخير', `<b>${money(g.penalty_max)}</b> <span class="num small muted">${+g.penalty_pct}%</span>`)}</tbody></table></div>
    <p class="small muted">${esc(tr('مهلة تقديم الضمان 15 يوم عمل من إبلاغك بالترسية (الأحد إلى الخميس، دون العطل المسجلة في منشأتك)، وقد تمددها الجهة مدة مماثلة. وتُحسم قيمة ما لم يُنفذ إضافة إلى الغرامة.'))}</p>`}
    <p class="small muted">${esc(tr('المصدر: نظام المنافسات والمشتريات الحكومية، المواد 59، 63، 70، 71.'))} <a href="https://www.uqn.gov.sa/decisions-and-regulations/4001762" target="_blank" rel="noopener">${esc(tr('نص النظام'))}</a>${can('je') || can('reports') ? ` · <a href="#/facilities">${esc(tr('القروض وخطابات الضمان'))}</a>` : ''}</p></div>`);
}
const prjTabsX = p => [['budget', 'الموازنة حسب البند'], ['links', 'السلامة والملكية الفكرية'], ['permits', 'تصاريح العمل في الموقع'], ['housing', 'سكن العمال'], ['close', p.closed_at ? 'الإغلاق (مغلق)' : 'الإغلاق والدروس']];
async function prjTabX(tab, body, p) {
  if (tab === 'budget') return prjBudgetTab(body, p);
  if (tab === 'links') return prjLinksTab(body, p);
  if (tab === 'permits') return prjPermitsTab(body, p);   // 0317 (sitework.js)
  if (tab === 'housing') return prjHousingTab(body, p);
  if (tab === 'close') return prjCloseTab(body, p);
  return false;
}
async function prjBudgetTab(body, p) {
  const v = await db.rpc('project_budget_vs', { p_project: p.id });
  const lines = v.lines.map(l => ({ type: l.type, name: l.name, amount: l.amount }));
  body.innerHTML = `<div class="grid" style="margin-bottom:12px">${[['الموازنة حسب البنود', money(v.budget)], ['الفعلي من الدفاتر', money(v.actual)], ['المتبقي', money(n0(v.budget || v.cost_budget) - n0(v.actual))]].map(([t, x]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num">${x}</div></div>`).join('')}</div>
    <div class="card" id="pbv"><h2>${esc(tr('الموازنة مقابل الفعلي حسب نوع التكلفة'))}</h2>${tbl([{ t: 'نوع التكلفة', h: x => `<b>${esc(tr(COST_T[x.type] || x.type))}</b>` }, { t: 'الموازنة', r: 1, h: x => money(x.budget) }, { t: 'الفعلي', r: 1, h: x => money(x.actual) },
      { t: 'الفرق', r: 1, h: x => `<span class="num ${n0(x.actual) > n0(x.budget) ? 'bad' : ''}">${money(n0(x.budget) - n0(x.actual))}</span>` }, { t: 'الحسابات', h: x => `<span class="small num">${(x.accounts || []).map(a => esc(a.code)).join('، ')}</span>` }], v.types, { page: false, search: false, empty: 'لا توجد موازنة ولا تكاليف بعد' })}
      ${n0(v.unposted_labor) ? `<p class="small muted">${esc(tr('يشمل الفعلي تكلفة ساعات معتمدة لم تُرحَّل'))}: <span class="num">${money(v.unposted_labor)}</span></p>` : ''}<div class="row" style="margin-top:6px"><button type="button" class="btn sm" id="pbx">${esc(tr('تصدير'))}</button></div></div>
    <div class="card"><div class="row" style="justify-content:space-between;align-items:center"><h2>${esc(tr('بنود الموازنة'))}</h2>${p.closed_at ? '' : `<button type="button" class="btn sm pri" id="pbe">${esc(tr('تعديل البنود'))}</button>`}</div>
      ${tbl([{ t: 'البند', h: l => `<span data-nt>${esc(l.name)}</span>` }, { t: 'النوع', h: l => esc(tr(COST_T[l.type])) }, { t: 'المبلغ', r: 1, h: l => money(l.amount) }], lines, { page: false, search: false, empty: 'الموازنة رقم واحد. قسّمها إلى بنود لتقارن كل بند بالفعلي.' })}
      <p class="small muted">${esc(tr('عند حفظ البنود تصبح موازنة تكلفة المشروع مجموعها. الفعلي يُقرأ من الدفاتر على مركز تكلفة المشروع: 5120 مواد، 5200 عمالة، 5400 مقاولو الباطن، 5250 معدات، وغيرها «أخرى» ما لم يُربط بنوع.'))}</p></div>
    ${p.rd ? `<div class="card" id="prd"></div>` : ''}`;
  $('#pbx', body).onclick = () => exportMenu($('#pbv', body), 'budget-' + p.no, tr('الموازنة مقابل الفعلي') + ' ' + p.no);
  if ($('#pbe', body)) $('#pbe', body).onclick = () => { const rows = lines.length ? lines.slice() : [{ type: 'material', name: '', amount: '' }];
    const d = modal(tr('بنود الموازنة'), `<div id="pbl"></div><button type="button" class="btn sm" id="pbadd">+ ${esc(tr('بند'))}</button>${field('سبب التعديل (يُحفظ مع نسخة الموازنة)', inp('reason', '', 'maxlength="500"'), 'wide')}`, { wide: true, onOk: async f => {
      await db.rpc('project_budget_revise', { p_reason: f.reason || '', p_project: p.id, p_lines: rows.filter(r => String(r.name).trim() && r.amount !== '').map(r => ({ type: r.type, name: String(r.name).trim(), amount: +r.amount })) }); toast(tr('تم الحفظ')); route(); } });
    const draw = () => { $('#pbl', d).innerHTML = rows.map((r, i) => `<div class="fg card" style="padding:6px;margin:4px 0">${field('البند', `<input data-bn="${i}" value="${esc(r.name)}" maxlength="150">`)}${field('النوع', `<select data-bt="${i}">${Object.entries(COST_T).map(([k, t]) => opt(k, tr(t), r.type)).join('')}</select>`)}${field('المبلغ', `<input type="number" min="0" step="0.01" data-ba="${i}" value="${esc(r.amount)}">`)}</div>`).join('');
      $$('[data-bn]', d).forEach(x => x.oninput = () => rows[+x.dataset.bn].name = x.value); $$('[data-bt]', d).forEach(x => x.onchange = () => rows[+x.dataset.bt].type = x.value); $$('[data-ba]', d).forEach(x => x.oninput = () => rows[+x.dataset.ba].amount = x.value); };
    draw(); $('#pbadd', d).onclick = () => { rows.push({ type: 'other', name: '', amount: '' }); draw(); }; };
  if ($('#prd', body)) {
    const y = today().slice(0, 4), rr = (await db.rpc('rd_report', { p_company: S.cid, p_from: '2000-01-01', p_to: today() }).catch(() => [])).find(x => x.id === p.id) || {}, caps = await db.get('rd_caps', { project_id: 'eq.' + p.id, order: 'through' }).catch(() => []);
    const on = !!((S.company || {}).proj_settings || {}).rd_cap;
    $('#prd', body).innerHTML = `<h2>${esc(tr('البحث والتطوير'))}</h2><p class="small">${esc(tr('مرحلة البحث حتى'))} ${p.rd_dev_from ? fdate(p.rd_dev_from) : '—'}: <b class="num">${money(rr.research)}</b> · ${esc(tr('مرحلة التطوير'))}: <b class="num">${money(rr.development)}</b> · ${esc(tr('المرسمل'))}: <b class="num">${money(rr.capitalised)}</b></p>
      ${tbl([{ t: 'حتى', h: c => fdate(c.through) }, { t: 'المبلغ', r: 1, h: c => money(c.amount) }, { t: 'الحالة', h: c => c.reversed_by ? `<span class="badge">${esc(tr('معكوسة'))}</span>` : `<span class="badge ok">${esc(tr('مرحّلة'))}</span>` }, { t: '', h: c => !c.reversed_by && can('je') ? `<button type="button" class="btn sm" data-rcr="${c.id}">${esc(tr('عكس'))}</button>` : '' }], caps, { page: false, search: false, empty: 'لم تُرسمل تكاليف' })}
      ${on && can('je') && p.rd_dev_from ? `<button type="button" class="btn sm pri" id="prdc">${esc(tr('نقل تكاليف التطوير إلى أصل تحت التطوير'))}</button>` : `<p class="small muted">${esc(tr('للتحقق: الرسملة قرار محاسبي يفعّله المالك من إعدادات المشاريع بعد مراجعته مع مراجع الحسابات.'))}</p>`}`;
    if ($('#prdc', body)) $('#prdc', body).onclick = () => modal(tr('رسملة تكاليف التطوير'), field('حتى تاريخ', `<input type="date" name="t" value="${today()}" max="${today()}" required>`) + `<p class="small muted">${esc(tr('قيد: من ح/ مشروعات تحت التنفيذ (1780) إلى حسابات المصروف على مركز تكلفة المشروع، لما بعد بداية التطوير. يُصحَّح بقيد عكسي فقط.'))}</p>`,
      { ok: 'ترحيل', onOk: async f => { await db.rpc('rd_capitalise', { p_project: p.id, p_through: f.t }); toast(tr('تم الترحيل')); route(); } });
    $$('[data-rcr]', body).forEach(b => b.onclick = () => modal(tr('عكس الرسملة'), field('السبب', inp('r', '', 'required maxlength="200"'), 'wide'), { ok: 'عكس', onOk: async f => { await db.rpc('rd_cap_reverse', { p_id: b.dataset.rcr, p_reason: f.r }); toast(tr('تم العكس')); route(); } }));
    await rdAssessCard($('#prd', body), p);   // 0342 (f6.js): IAS 38 ¶57 before any capitalisation
  }
}
async function prjLinksTab(body, p) {
  const x = await db.rpc('project_links', { p_project: p.id });
  const SK = { injury: 'إصابة', near_miss: 'حادث وشيك دون إصابة', illness: 'مرض مهني', damage: 'ضرر في الممتلكات' }, SV = { first_aid: 'إسعافات أولية', medical: 'علاج طبي', lost_time: 'انقطاع عن العمل', serious: 'إصابة جسيمة' };
  body.innerHTML = `<div class="card"><h2>${esc(tr('حوادث السلامة في موقع المشروع'))}</h2>${tbl([{ t: 'التاريخ', h: s => fdate(s.date) }, { t: 'النوع', h: s => esc(tr(SK[s.kind] || s.kind || '')) }, { t: 'الخطورة', h: s => esc(tr(SV[s.severity] || s.severity || '')) }, { t: 'المكان', h: s => `<span data-nt>${esc(s.place || '')}</span>` },
      { t: 'أيام ضائعة', r: 1, h: s => `<span class="num">${s.days_lost || 0}</span>` }, { t: 'الإجراء', h: s => `<span class="small" data-nt>${esc(s.action || '')}</span>` }, { t: 'الحالة', h: s => esc(tr(s.status === 'closed' ? 'مغلق' : 'مفتوح')) }], x.safety, { page: false, search: false, empty: 'لا توجد حوادث مرتبطة بالمشروع' })}
      <p class="small muted">${esc(tr('تُسجَّل الحوادث في «السلامة المهنية» وتُربط بالمشروع هناك. لا يظهر هنا اسم المصاب ولا علاجه.'))}</p></div>
    <div class="card"><h2>${esc(tr('الملكية الفكرية الناتجة عن المشروع'))}</h2>${tbl([{ t: 'النوع', h: i => esc(i.kind || '') }, { t: 'العنوان', h: i => `<span data-nt>${esc(i.title)}</span>` }, { t: 'رقم الطلب / التسجيل', h: i => `<span class="num">${esc(i.reg_no || i.filing_no || '')}</span>` }, { t: 'الحالة', h: i => esc(i.status || '') }, { t: 'الانتهاء', h: i => fdate(i.expires_on) }], x.ip, { page: false, search: false, empty: 'لا توجد براءات أو علامات مرتبطة' })}
      <p class="small muted">${esc(tr('تُسجَّل في سجل الملكية الفكرية لدى الشؤون القانونية ويُختار المشروع فيها.'))}</p></div>`;
}
async function prjCloseTab(body, p) {
  const [c, ls] = await Promise.all([db.rpc('project_close_check', { p_project: p.id }), db.get('project_lessons', { project_id: 'eq.' + p.id, order: 'created_at' }).catch(() => [])]);
  const ticks = c.ticks || {}, chk = (n, t) => `<li>${n ? '⚠️' : '✅'} ${esc(tr(t))}${n ? ' <span class="num bad">' + n + '</span>' : ''}</li>`;
  body.innerHTML = `${p.closed_at ? `<div class="note">${esc(tr('أُغلق المشروع في'))} ${fdate(saT(p.closed_at).slice(0, 10))}${esc(tr('، ومركز تكلفته موقوف: لا يُقيَّد عليه جديد، والتصحيح بقيد عكسي.'))}</div>` : ''}
    <div class="card"><h2>${esc(tr('ما تجيب عنه الدفاتر'))}</h2><ul class="small">${chk(c.pending_hours, 'ساعات بانتظار الاعتماد')}${chk(c.unposted_labor, 'ساعات معتمدة لم تُرحَّل تكلفتها')}${chk(c.open_mr, 'طلبات مواد مفتوحة')}${chk(c.open_cos, 'أوامر تغيير لم يُبت فيها')}
      ${chk(c.unbilled_ms, 'مراحل بمبلغ فوترة لم تُفوتر')}${chk(c.open_snags, 'عيوب مفتوحة')}${chk(c.open_tasks, 'مهام غير منجزة')}</ul><p class="small muted">${esc(tr('الأربعة الأولى تمنع الإغلاق؛ الباقي للتنبيه.'))}</p></div>
    <div class="card"><h2>${esc(tr('قائمة الإغلاق الإداري والمالي'))}</h2>${CLOSE_L.map(([k, t]) => `<label class="row small" style="gap:6px;margin:4px 0"><input type="checkbox" data-cl="${k}" style="width:auto"${ticks[k] && ticks[k].done ? ' checked' : ''}${p.closed_at ? ' disabled' : ''}> ${esc(tr(t))}${ticks[k] && ticks[k].note ? ` <span class="muted">· ${esc(uN(ticks[k].note))}</span>` : ''}</label>`).join('')}
      ${p.closed_at ? (has('owner', 'admin') ? `<button type="button" class="btn" id="pro">${esc(tr('إعادة فتح المشروع'))}</button>` : '') : prjOffice() && has('owner', 'admin') || can('proj') ? `<button type="button" class="btn pri" id="pcl">${esc(tr('إغلاق المشروع'))}</button>` : ''}</div>
    <div class="card"><div class="row" style="justify-content:space-between;align-items:center"><h2>${esc(tr('الدروس المستفادة'))}</h2><button type="button" class="btn sm pri" id="pln">+ ${esc(tr('درس'))}</button></div>
      ${tbl([{ t: 'المجال', h: l => esc(tr(LES_A[l.area])) }, { t: 'ما حدث', h: l => `<span data-nt>${esc(l.what)}</span>` }, { t: 'الدرس', h: l => `<b data-nt>${esc(l.lesson)}</b>` }, { t: 'سجله', h: l => esc(uT(l.by_name) || '') }], ls, { page: false, search: false, empty: 'سجّل ما تعلمه الفريق قبل الإغلاق' })}</div>`;
  $('#pln', body).onclick = () => modal(tr('درس مستفاد'), `<div class="fg">${field('المجال', `<select name="area">${Object.entries(LES_A).map(([k, t]) => opt(k, tr(t))).join('')}</select>`)}${field('كلمات للبحث', inp('tags', '', 'maxlength="200"'))}
      ${field('ما حدث', `<textarea name="what" rows="3" required maxlength="2000"></textarea>`, 'wide')}${field('الدرس والتوصية', `<textarea name="lesson" rows="3" required maxlength="2000"></textarea>`, 'wide')}</div>`,
    { onOk: async f => { await db.rpc('lesson_add', { p_project: p.id, p: f }); toast(tr('تم الحفظ')); route(); } });
  if ($('#pcl', body)) $('#pcl', body).onclick = () => { const t = {}; $$('[data-cl]', body).forEach(x => t[x.dataset.cl] = { done: x.checked });
    modal(tr('إغلاق المشروع'), `<p>${esc(tr('يصبح المشروع «منتهٍ» ويُوقف مركز تكلفته، فلا يُقيَّد عليه جديد. يعيد فتحه المالك أو مدير النظام بسبب.'))}</p>`, { ok: 'إغلاق', onOk: async () => { await db.rpc('project_close', { p_project: p.id, p_ticks: t }); toast(tr('أُغلق المشروع')); route(); } }); };
  if ($('#pro', body)) $('#pro', body).onclick = () => modal(tr('إعادة فتح المشروع'), field('السبب', inp('r', '', 'required maxlength="300"'), 'wide'), { ok: 'إعادة فتح', onOk: async f => { await db.rpc('project_reopen', { p_project: p.id, p_reason: f.r }); toast(tr('تم')); route(); } });
}
// milestone billing: the amount column and the button (plan tab)
const msBillCol = (p, ms) => p.billing === 'fixed' ? [{ t: 'مبلغ الفوترة', r: 1, h: m => m.bill_amount != null ? money(m.bill_amount) + (m.bill_invoice_id ? ` <a class="badge ok" href="#/sales/${m.bill_invoice_id}">${esc(tr('فُوترت'))}</a>` : can('sales') && !p.closed_at && n0(m.bill_amount) > 0 ? ` <button type="button" class="btn sm" data-msb="${m.id}">${esc(tr('فوترة'))}</button>` : '') : '' }] : [];
function msBillBind(body) {
  $$('[data-msb]', body).forEach(b => b.onclick = ev => { ev.stopPropagation(); modal(tr('فوترة المرحلة'), field('تاريخ الفاتورة', `<input type="date" name="d" value="${today()}" max="${today()}">`) + `<p class="small muted">${esc(tr('تصدر فاتورة ضريبية بمبلغ المرحلة على مركز تكلفة المشروع بعد اعتماد إنجازها 100%. التصحيح بإلغاء الفاتورة أو إشعار دائن.'))}</p>`,
    { ok: 'فوترة', onOk: async f => { await db.rpc('ms_bill', { p_milestone: b.dataset.msb, p_date: f.d }); toast(tr('صدرت الفاتورة')); route(); } }); });
}
// the dependency editor inside the task form: each predecessor with its type and lag
const DEP_T = { FS: 'تنتهي ثم تبدأ', SS: 'تبدآن معا', FF: 'تنتهيان معا', SF: 'تبدأ ثم تنتهي' };
function depEditor(tasks, t) {
  const links = (t && t.dep_links) || {}, on = (t && t.depends_on) || [];
  return `<div class="wide"><b class="small">${esc(tr('تعتمد على (النوع وفترة الانتظار بالأيام، والسالب تداخل)'))}</b><div class="card" style="max-height:200px;overflow:auto;margin:4px 0 0">${tasks.filter(x => !t || x.id !== t.id).map(x => `<div class="row small" style="gap:6px;flex-wrap:wrap;margin:3px 0"><label class="row" style="gap:4px;flex:1;min-width:140px"><input type="checkbox" data-dp="${x.id}" style="width:auto"${on.includes(x.id) ? ' checked' : ''}> <span data-nt>${esc(x.title)}</span></label>
    <select data-dpt="${x.id}" aria-label="${esc(tr('نوع الاعتمادية'))}" style="width:auto">${Object.entries(DEP_T).map(([k, v]) => opt(k, tr(v) + ' (' + k + ')', (links[x.id] || {}).t || 'FS')).join('')}</select><input type="number" min="-999" max="999" data-dpl="${x.id}" value="${(links[x.id] || {}).lag || 0}" aria-label="${esc(tr('فترة الانتظار'))}" style="width:70px"></div>`).join('') || `<span class="muted">${esc(tr('لا مهام أخرى'))}</span>`}</div></div>`;
}
function depGet(d) {
  const ids = $$('[data-dp]:checked', d).map(x => x.dataset.dp), links = {};
  ids.forEach(id => { const ty = $(`[data-dpt="${id}"]`, d).value, lag = Math.round(+$(`[data-dpl="${id}"]`, d).value || 0); if (ty !== 'FS' || lag) links[id] = { t: ty, lag }; });
  return { depends_on: ids, dep_links: links };
}
