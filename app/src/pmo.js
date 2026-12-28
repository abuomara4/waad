'use strict';
/* ===== 0326: the project management office — programmes, project requests (business case, weighted scoring, approval before the
   project and its cost centre exist), stage gates, periodic status reports, charter / stakeholders / communication plan, the issue
   log, baselines against the current plan, and plans to and from MS Project (XML) and Primavera (XER). Pure parts: pmopure.js, schedx.js. ===== */

const PRQ_ST = { draft: ['مسودة', ''], submitted: ['مقدم', 'wait'], returned: ['معاد للاستكمال', 'wait'], reviewed: ['موصى به بانتظار الإدارة العليا', 'wait'], approved: ['معتمد', 'ok'], rejected: ['مرفوض', 'bad'], converted: ['فُتح المشروع', 'info'] };
const ISS_P = { low: 'منخفضة', medium: 'متوسطة', high: 'عالية', critical: 'حرجة' };
const ISS_C = { scope: 'النطاق', time: 'الوقت', cost: 'التكلفة', quality: 'الجودة', resources: 'الموارد', supplier: 'الموردون', customer: 'العميل', technical: 'فنية', safety: 'السلامة', other: 'أخرى' };
const ISS_S = { open: ['مفتوحة', 'wait'], doing: ['قيد المعالجة', 'info'], resolved: ['محلولة', 'ok'], closed: ['مغلقة', ''] };
const PSR_S = { draft: ['مسودة', ''], submitted: ['بانتظار المراجعة', 'wait'], approved: ['معتمد', 'ok'], returned: ['معاد', 'bad'] };
const GATE_S = { open: ['مفتوحة', ''], pending: ['بانتظار الاعتماد', 'wait'], approved: ['معتمدة', 'ok'], rejected: ['مرفوضة', 'bad'] };
const BL_S = { proposed: ['بانتظار الاعتماد', 'wait'], approved: ['معتمد', 'ok'], rejected: ['مرفوض', 'bad'] };
const PGM_S = { active: 'جارٍ', on_hold: 'متوقف مؤقتا', closed: 'مغلق' };
const CH_SEC = [['purpose', 'الغرض من المشروع'], ['objectives', 'الأهداف القابلة للقياس'], ['scope_in', 'النطاق: ما يشمله'], ['scope_out', 'خارج النطاق'], ['deliverables', 'المخرجات'], ['success', 'معايير النجاح'],
  ['assumptions', 'الافتراضات'], ['constraints', 'القيود'], ['risks', 'المخاطر الرئيسية'], ['budget', 'الموازنة التقديرية'], ['milestones', 'المراحل الرئيسية والتواريخ']];
const ATT = { supportive: 'داعم', neutral: 'محايد', resistant: 'معارض', unknown: 'غير معروف' };
const CM_CH = { meeting: 'اجتماع', email: 'بريد إلكتروني', report: 'تقرير', portal: 'بوابة العميل', chat: 'محادثة', letter: 'خطاب', other: 'أخرى' };
const CM_FQ = { daily: 'يومي', weekly: 'أسبوعي', biweekly: 'كل أسبوعين', monthly: 'شهري', milestone: 'عند كل مرحلة', adhoc: 'عند الحاجة' };
const pmoB = (M, s) => s ? `<span class="badge ${(M[s] || [])[1] || ''}">${esc(tr((M[s] || [s])[0]))}</span>` : '—';
const pmoName = (em, id) => { const e = em && em[id]; return e ? ((LANG === 'en' && e.full_name_en) || uT(e.full_name)) : ''; };
const pmoTxt = v => v ? `<div class="small" data-nt style="white-space:pre-wrap">${esc(v)}</div>` : '<span class="muted">—</span>';
const pmoUid = () => (S.session && S.session.user && S.session.user.id) || '';
const pmoSet = () => (S.company || {}).pmo_settings || {};
const pmoTabs = (base, tabs, cur) => `<div class="seg" style="margin-bottom:12px">${tabs.map(([k, t]) => `<a class="${cur === k ? 'on' : ''}" href="${base}${k}">${esc(tr(t))}</a>`).join('')}</div>`;
// the stakeholder's quadrant on the power / interest grid
const shQuad = s => s.influence >= 4 ? (s.interest >= 4 ? 'إدارة عن قرب' : 'إبقاؤه راضيا') : (s.interest >= 4 ? 'إبقاؤه على اطلاع' : 'متابعة');

/* ----- the office's desk ----- */
VIEWS['#/pmo'] = async (page, arg, q) => {
  if (!prjOffice()) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const t = (q && q.get('t')) || 'desk';
  page.innerHTML = `<div class="head"><div><a href="#/projects" class="small back">${esc(tr('المشاريع'))}</a><h1>${esc(tr('مكتب إدارة المشاريع'))}</h1><div class="muted small">${esc(tr('طلبات المشاريع وترتيب أولوياتها، والبرامج، وما ينتظر اعتماد المكتب من بوابات وتقارير وخطوط أساس.'))}</div></div>
      <div class="row"><a class="btn" href="#/portfolio">${esc(tr('محفظة المشاريع'))}</a></div></div>
    ${pmoTabs('#/pmo?t=', [['desk', 'ما ينتظر المكتب'], ['requests', 'طلبات المشاريع'], ['rank', 'ترتيب الأولويات'], ['programs', 'البرامج'], ['settings', 'الإعدادات والمعايير']], t === 'program' ? 'programs' : t)}<div id="pmob"></div>`;
  const b = $('#pmob', page);
  if (t === 'requests') return prqList(b, true);
  if (t === 'rank') return pmoRank(b);
  if (t === 'programs') return pmoPrograms(b);
  if (t === 'program') return pmoProgram(b, q.get('id'));
  if (t === 'settings') return pmoSettings(b);
  const td = today(), cfg = pmoSet();
  const [rq, gates, psr, bls, iss, projs, reps] = await Promise.all([db.get('project_requests', Object.assign(C(), { status: 'in.(submitted,reviewed)', order: 'submitted_at' })),
    db.get('project_milestones', Object.assign(C(), { gate_status: 'eq.pending', select: 'id,name,project_id,gate_req_name,gate_req_at' })),
    db.get('project_status_reports', Object.assign(C(), { status: 'eq.submitted', select: 'id,project_id,kind,period_from,period_to,overall,prepared_name' })),
    db.get('project_baselines', Object.assign(C(), { status: 'eq.proposed', select: 'id,project_id,no,name,set_name,set_at' })),
    db.get('project_issues', Object.assign(C(), { status: 'in.(open,doing)', order: 'due_date.asc.nullslast' })),
    db.get('projects', Object.assign(C(), { status: 'eq.active', select: 'id,no,name,manager_id', order: 'no' })),
    cfg.psr ? db.get('project_status_reports', Object.assign(C(), { kind: 'eq.' + cfg.psr, period_from: 'eq.' + PMO.period(cfg.psr, td).from, select: 'project_id' })) : []]);
  const pn = {}; projs.forEach(p => pn[p.id] = p);
  const pl = id => pn[id] ? `<span class="num small">${esc(pn[id].no)}</span> <span data-nt>${esc(pn[id].name)}</span>` : '';
  const hot = iss.filter(i => i.escalated || (i.due_date && i.due_date < td) || i.priority === 'critical');
  const missing = cfg.psr ? projs.filter(p => !reps.some(r => r.project_id === p.id)) : [];
  const card = (ttl, n, body, id) => `<div class="card" id="${id}"><h2>${esc(tr(ttl))} <span class="badge ${n ? 'wait' : 'ok'} num">${n}</span></h2>${body}</div>`;
  b.innerHTML = `<div class="grid" style="margin-bottom:12px">${[['طلبات بانتظار القرار', rq.length], ['بوابات بانتظار الاعتماد', gates.length], ['تقارير حالة للمراجعة', psr.length], ['خطوط أساس للاعتماد', bls.length], ['قضايا متأخرة أو مصعّدة', hot.length]]
      .map(([x, n]) => `<div class="card kpi"><div class="muted small">${esc(tr(x))}</div><div class="v num ${n ? 'bad' : ''}">${n}</div></div>`).join('')}</div>
    ${card('طلبات بانتظار القرار', rq.length, tbl([{ t: 'الطلب', h: r => `<span class="num small">${esc(r.no)}</span> <b data-nt>${esc(r.title)}</b>` }, { t: 'التكلفة التقديرية', r: 1, h: r => money(r.est_cost) }, { t: 'التقييم', r: 1, h: r => r.score == null ? '—' : `<span class="num">${r.score}</span>` }, { t: 'الحالة', h: r => pmoB(PRQ_ST, r.status) }], rq, { page: false, search: false, onRow: true, empty: 'لا شيء' }), 'pd0')}
    ${card('بوابات بانتظار الاعتماد', gates.length, tbl([{ t: 'المشروع', h: g => pl(g.project_id) }, { t: 'المرحلة', h: g => `<b data-nt>${esc(g.name)}</b>` }, { t: 'طلبها', h: g => esc(g.gate_req_name || '') }], gates, { page: false, search: false, onRow: true, empty: 'لا شيء' }), 'pd1')}
    ${card('تقارير حالة للمراجعة', psr.length, tbl([{ t: 'المشروع', h: s => pl(s.project_id) }, { t: 'الفترة', h: s => fdate(s.period_from) + ' – ' + fdate(s.period_to) }, { t: 'العام', h: s => ragDot(s.overall || 'none') }, { t: 'أعدّه', h: s => esc(uT(s.prepared_name) || '') }], psr, { page: false, search: false, onRow: true, empty: 'لا شيء' }), 'pd2')}
    ${card('خطوط أساس للاعتماد', bls.length, tbl([{ t: 'المشروع', h: x => pl(x.project_id) }, { t: 'خط الأساس', h: x => `<span class="num">${x.no}</span> <span data-nt>${esc(x.name)}</span>` }, { t: 'حفظه', h: x => esc(x.set_name || '') }], bls, { page: false, search: false, onRow: true, empty: 'لا شيء' }), 'pd3')}
    ${card('قضايا متأخرة أو مصعّدة', hot.length, tbl([{ t: 'المشروع', h: i => pl(i.project_id) }, { t: 'القضية', h: i => `<span class="num small">${esc(i.no)}</span> <b data-nt>${esc(i.title)}</b>${i.escalated ? ` <span class="badge bad">${esc(tr('مصعّدة'))}</span>` : ''}` }, { t: 'الأولوية', h: i => esc(tr(ISS_P[i.priority])) }, { t: 'الموعد', h: i => fdate(i.due_date) }], hot, { page: false, search: false, onRow: true, empty: 'لا شيء' }), 'pd4')}
    ${cfg.psr ? card('مشاريع بلا تقرير حالة لهذه الفترة', missing.length, tbl([{ t: 'المشروع', h: p => pl(p.id) }], missing, { page: false, search: false, onRow: true, empty: 'كل المشاريع الجارية قدمت تقريرها' }), 'pd5') : ''}`;
  bindRows($('#pd0', b), rq, r => prqOpen(r, true));
  bindRows($('#pd1', b), gates, g => location.hash = '#/projects/' + g.project_id + '?t=gates');
  bindRows($('#pd2', b), psr, s => location.hash = '#/projects/' + s.project_id + '?t=status');
  bindRows($('#pd3', b), bls, x => location.hash = '#/projects/' + x.project_id + '?t=baseline');
  bindRows($('#pd4', b), hot, i => location.hash = '#/projects/' + i.project_id + '?t=issues');
  if ($('#pd5', b)) bindRows($('#pd5', b), missing, p => location.hash = '#/projects/' + p.id + '?t=status');
};

/* ----- project requests: everyone files them (#/projreq), the office decides (#/pmo?t=requests) ----- */
VIEWS['#/projreq'] = async page => {
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('طلبات المشاريع'))}</h1><div class="muted small">${esc(tr('اقترح مشروعا بحاجته وتكلفته وعائده ومخاطره؛ يقيّمه مكتب المشاريع ويعتمده قبل أن يبدأ.'))}</div></div></div><div id="prqb"></div>`;
  return prqList($('#prqb', page), false);
};
async function prqList(b, office) {
  const rows = await db.get('project_requests', Object.assign(C(), office ? { order: 'created_at.desc' } : { requested_by: 'eq.' + pmoUid(), order: 'created_at.desc' }));
  b.innerHTML = `<div class="row" style="margin-bottom:10px"><button class="btn pri" id="prqn">${esc(tr('طلب مشروع جديد'))}</button></div>
    <div class="card" id="prql">${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.no)}</span>` }, { t: 'العنوان', h: r => `<b data-nt>${esc(r.title)}</b>` }, ...(office ? [{ t: 'مقدم الطلب', h: r => esc(uT(r.requested_name) || '') }] : []),
      { t: 'التكلفة التقديرية', r: 1, h: r => money(r.est_cost) }, { t: 'التقييم', r: 1, h: r => r.score == null ? '—' : `<span class="num">${r.score}</span>` }, { t: 'الحالة', h: r => pmoB(PRQ_ST, r.status) }],
      rows, { onRow: true, empty: 'لا توجد طلبات' })}<div class="row" style="margin-top:8px"><button type="button" class="btn sm" id="prqx">${esc(tr('تصدير'))}</button></div></div>`;
  $('#prqn', b).onclick = () => prqForm(null);
  $('#prqx', b).onclick = () => exportMenu($('#prql', b), 'project-requests', tr('طلبات المشاريع'));
  bindRows($('#prql', b), rows, r => prqOpen(r, office));
}
async function prqForm(r) {
  const v = r || { years: 5 };
  const [deps, pgs, em] = await Promise.all([db.get('departments', Object.assign(C(), { select: 'id,name,name_en', order: 'name' })).catch(() => []), prjOffice() ? db.get('proj_programs', Object.assign(C(), { status: 'neq.closed', order: 'no' })).catch(() => []) : [],
    prjOffice() ? namesMap() : {}]);
  const ta = (n, l, ph) => field(l, `<textarea name="${n}" rows="3" maxlength="4000"${ph ? ` placeholder="${esc(tr(ph))}"` : ''}>${esc(v[n] || '')}</textarea>`, 'wide');
  const d = modal(r ? tr('تعديل طلب المشروع') : tr('طلب مشروع جديد'), `<div class="fg">${field('عنوان المشروع المقترح', inp('title', v.title, 'required maxlength="150"'), 'wide')}
      ${field('الإدارة', `<select name="department_id">${none(v.department_id)}${deps.map(x => opt(x.id, (LANG === 'en' && x.name_en) || uN(x.name), v.department_id)).join('')}</select>`)}
      ${prjOffice() ? field('الراعي', `<select name="sponsor_emp">${none(v.sponsor_emp)}${Object.values(em).filter(e => onJob(e)).map(e => opt(e.id, uT(e.full_name), v.sponsor_emp)).join('')}</select>`) + field('البرنامج', `<select name="program_id">${none(v.program_id)}${pgs.map(x => opt(x.id, x.no + ' ' + uN(x.name), v.program_id)).join('')}</select>`) : ''}
      ${ta('need', 'الحاجة أو المشكلة', 'لماذا نحتاج هذا المشروع الآن؟')}${ta('objectives', 'الأهداف')}${ta('scope', 'النطاق المبدئي')}${ta('alternatives', 'البدائل التي دُرست')}${ta('risks', 'المخاطر')}
      ${field('التكلفة التقديرية للتنفيذ', inp('est_cost', v.est_cost, 'type="number" min="0" step="0.01"'))}${field('العائد السنوي المتوقع (إيراد أو وفر)', inp('est_benefit', v.est_benefit, 'type="number" min="0" step="0.01"'))}
      ${field('تكلفة التشغيل السنوية بعد التنفيذ', inp('est_opex', v.est_opex, 'type="number" min="0" step="0.01"'))}${field('مدة دراسة الجدوى بالسنوات', inp('years', v.years, 'type="number" min="1" max="30"'))}
      ${field('معدل الخصم السنوي % (تحدده المنشأة)', inp('discount_pct', v.discount_pct, 'type="number" min="0" max="50" step="0.01"'))}${field('البدء المرغوب', inp('start_wanted', v.start_wanted, 'type="date"'))}
      ${field('المدة المتوقعة بالأشهر', inp('months', v.months, 'type="number" min="1" max="240"'))}</div><div id="prqf" class="note small"></div>`,
    { wide: true, onOk: async f => { const id = await db.rpc('prq_save', { p_company: S.cid, p: Object.assign({}, f, { id: r ? r.id : null }) }); toast(tr('تم الحفظ')); route(); return id; } });
  const calc = () => { const f = formData($('#mform', d)), x = PMO.feas({ cost: f.est_cost, benefit: f.est_benefit, opex: f.est_opex, years: f.years, rate: f.discount_pct }); $('#prqf', d).innerHTML = prqFeas(x); };
  $$('input', d).forEach(i => i.addEventListener('input', calc)); calc();
}
const prqFeas = x => x ? `${esc(tr('صافي العائد السنوي'))}: <b class="num">${money(x.net)}</b> · ${esc(tr('صافي القيمة الحالية'))}: <b class="num ${x.npv < 0 ? 'bad' : ''}">${money(x.npv)}</b> · ${esc(tr('العائد على الاستثمار'))}: <b class="num">${x.roi == null ? '—' : x.roi + '%'}</b> · ${esc(tr('فترة الاسترداد'))}: <b class="num">${x.payback == null ? '—' : x.payback}</b> ${esc(tr('سنة'))}`
  : esc(tr('أدخل التكلفة والعائد لتظهر مؤشرات الجدوى'));
async function prqOpen(r, office) {
  const crit = office ? await db.get('proj_criteria', Object.assign(C(), { active: 'is.true', order: 'sort' })).catch(() => []) : [];
  const x = PMO.feas({ cost: r.est_cost, benefit: r.est_benefit, opex: r.est_opex, years: r.years, rate: r.discount_pct }), mine = r.requested_by === pmoUid();
  const row = (t, v) => `<tr><th style="width:32%">${esc(tr(t))}</th><td>${v}</td></tr>`;
  const d = modal(tr('طلب مشروع') + ' ' + r.no, `<div id="prqv"><h3 data-nt>${esc(r.title)}</h3><table class="tbl small"><tbody>
      ${row('الحالة', pmoB(PRQ_ST, r.status))}${row('مقدم الطلب', esc(uT(r.requested_name) || ''))}${row('الحاجة أو المشكلة', pmoTxt(r.need))}${row('الأهداف', pmoTxt(r.objectives))}${row('النطاق المبدئي', pmoTxt(r.scope))}
      ${row('البدائل التي دُرست', pmoTxt(r.alternatives))}${row('المخاطر', pmoTxt(r.risks))}${row('التكلفة التقديرية للتنفيذ', money(r.est_cost))}${row('العائد السنوي المتوقع (إيراد أو وفر)', money(r.est_benefit))}
      ${row('تكلفة التشغيل السنوية بعد التنفيذ', money(r.est_opex))}${row('مدة دراسة الجدوى بالسنوات', `<span class="num">${r.years || '—'}</span>`)}${row('معدل الخصم السنوي % (تحدده المنشأة)', `<span class="num">${r.discount_pct ?? '—'}</span>`)}
      ${row('مؤشرات الجدوى', prqFeas(x))}${row('البدء المرغوب', fdate(r.start_wanted))}${row('التقييم', r.score == null ? '—' : `<b class="num">${r.score}</b> / 100 · ${esc(r.scored_name || '')}`)}
      ${r.reviewed_name ? row('أوصى به', esc(r.reviewed_name) + ' · ' + fdate(saT(r.reviewed_at).slice(0, 10))) : ''}${r.decided_name ? row('القرار', esc(uT(r.decided_name)) + ' · ' + fdate(saT(r.decided_at).slice(0, 10))) : ''}${r.decision_note ? row('ملاحظة القرار', pmoTxt(r.decision_note)) : ''}
      ${r.project_id ? row('المشروع', `<a href="#/projects/${r.project_id}">${esc(tr('فتح المشروع'))}</a>`) : ''}</tbody></table></div>
    ${office && ['submitted', 'reviewed'].includes(r.status) && crit.length ? `<div class="card"><h3>${esc(tr('التقييم بالمعايير الموزونة (0 إلى 5)'))}</h3>${crit.map(c => field(c.name + ' (' + tr('الوزن') + ' ' + c.weight + ')', `<select data-cs="${c.id}"><option value="">—</option>${[0, 1, 2, 3, 4, 5].map(n => opt(n, String(n), (r.scores || {})[c.id])).join('')}</select>`)).join('')}
      <button type="button" class="btn sm" id="prqs">${esc(tr('حفظ التقييم'))}</button></div>` : ''}
    <div class="row" style="gap:6px;flex-wrap:wrap;margin-top:8px"><button type="button" class="btn" id="prqp">${esc(tr('طباعة'))}</button>
      ${['draft', 'returned'].includes(r.status) && (mine || office) ? `<button type="button" class="btn" id="prqe">${esc(tr('تعديل'))}</button><button type="button" class="btn pri" id="prqsub">${esc(tr('تقديم الطلب'))}</button>` : ''}
      ${office && ['submitted', 'reviewed'].includes(r.status) ? `<button type="button" class="btn pri" id="prqa">${esc(tr(r.status === 'reviewed' ? 'اعتماد نهائي' : 'اعتماد'))}</button><button type="button" class="btn" id="prqr">${esc(tr('إعادة للاستكمال'))}</button><button type="button" class="btn" id="prqj">${esc(tr('رفض'))}</button>` : ''}
      ${office && r.status === 'approved' ? `<button type="button" class="btn pri" id="prqc">${esc(tr('فتح المشروع ومركز تكلفته'))}</button>` : ''}</div>`, { wide: true });
  const go = async (fn, msg) => { try { await fn(); toast(tr(msg)); d.close(); route(); } catch (e) { showErr($('#merr', d), e); } };
  $('#prqp', d).onclick = () => printBlock($('#prqv', d), tr('طلب مشروع') + ' ' + r.no);
  if ($('#prqe', d)) $('#prqe', d).onclick = () => { d.close(); prqForm(r); };
  if ($('#prqsub', d)) $('#prqsub', d).onclick = () => go(() => db.rpc('prq_submit', { p_id: r.id }), 'قُدّم الطلب');
  if ($('#prqs', d)) $('#prqs', d).onclick = () => { const s = {}; $$('[data-cs]', d).forEach(x => { if (x.value !== '') s[x.dataset.cs] = +x.value; }); go(() => db.rpc('prq_score', { p_id: r.id, p_scores: s }), 'تم الحفظ'); };
  const why = (act, ttl) => modal(tr(ttl), field('السبب', `<textarea name="n" rows="3" required maxlength="1000"></textarea>`, 'wide'), { ok: ttl, onOk: async f => { await db.rpc('prq_decide', { p_id: r.id, p_act: act, p_note: f.n }); toast(tr('تم')); route(); } });
  if ($('#prqa', d)) $('#prqa', d).onclick = () => go(async () => { const st = await db.rpc('prq_decide', { p_id: r.id, p_act: 'approve', p_note: null }); if (st === 'reviewed') toast(tr('أوصى المكتب به؛ يعتمده المالك أو مدير النظام لأن تكلفته فوق الحد')); }, 'تم');
  if ($('#prqr', d)) $('#prqr', d).onclick = () => why('return', 'إعادة للاستكمال');
  if ($('#prqj', d)) $('#prqj', d).onclick = () => why('reject', 'رفض');
  if ($('#prqc', d)) $('#prqc', d).onclick = async () => { const em = await namesMap();
    modal(tr('فتح المشروع ومركز تكلفته'), `<div class="fg">${field('اسم المشروع', inp('name', r.title, 'maxlength="150"'), 'wide')}${field('مدير المشروع', `<select name="manager_id"><option value="">—</option>${Object.values(em).filter(e => onJob(e)).map(e => opt(e.id, uT(e.full_name) + ' (' + e.emp_no + ')')).join('')}</select>`)}
      ${field('تاريخ البدء', inp('start_date', r.start_wanted, 'type="date"'))}</div><p class="small muted">${esc(tr('يُنشأ المشروع بموازنة التكلفة التقديرية للطلب ومركز تكلفة برقمه، في برنامج الطلب إن وُجد. شروط العقد مع العميل تضاف من تعديل المشروع.'))}</p>`,
      { ok: 'فتح المشروع', onOk: async f => { const id = await db.rpc('prq_convert', { p_id: r.id, p: f }); cache.cc = null; toast(tr('فُتح المشروع')); location.hash = '#/projects/' + id; } }); };
}

/* ----- ranking within a budget ----- */
async function pmoRank(b) {
  const rows = await db.rpc('prq_rank', { p_company: S.cid });
  b.innerHTML = `<div class="card"><div class="row" style="gap:8px;align-items:end;flex-wrap:wrap">${field('الميزانية المتاحة للمشاريع الجديدة', `<input type="number" min="0" step="1000" id="rkb" value="">`)}<button type="button" class="btn" id="rkx">${esc(tr('تصدير'))}</button></div>
      <p class="small muted">${esc(tr('الطلبات مرتبة بالتقييم الموزون؛ يُختار كل طلب بالترتيب ما دام يتسع له الباقي من الميزانية، وما لا يتسع يُتخطى إلى ما بعده. القرار للمكتب والإدارة.'))}</p><div id="rkl"></div></div>`;
  const draw = () => { const P = PMO.pick(rows, $('#rkb', b).value);
    $('#rkl', b).innerHTML = tbl([{ t: 'الترتيب', h: x => `<span class="num">${P.indexOf(x) + 1}</span>` }, { t: 'الطلب', h: x => `<span class="num small">${esc(x.no)}</span> <b data-nt>${esc(x.title)}</b>` }, { t: 'التقييم', r: 1, h: x => x.score == null ? '—' : `<b class="num">${x.score}</b>` },
      { t: 'التكلفة التقديرية', r: 1, h: x => money(x.cost) }, { t: 'التراكمي', r: 1, h: x => x.fit ? money(x.used) : '—' }, { t: 'ضمن الميزانية', h: x => x.fit ? `<span class="badge ok">${esc(tr('نعم'))}</span>` : `<span class="badge">${esc(tr('لا'))}</span>` }, { t: 'الحالة', h: x => pmoB(PRQ_ST, x.status) }],
      P, { page: false, search: false, empty: 'لا توجد طلبات مقدمة' }); };
  $('#rkb', b).oninput = draw; draw();
  $('#rkx', b).onclick = () => exportMenu($('#rkl', b), 'project-ranking', tr('ترتيب أولويات المشاريع'));
}

/* ----- programmes ----- */
async function pmoRollRows() {
  const [projs, pnl] = await Promise.all([db.get('projects', Object.assign(C(), { select: 'id,no,name,status,due_date,scope_rag,program_id,manager_id', order: 'no' })), db.rpc('project_pnl', { p_company: S.cid }).catch(() => [])]);
  const rm = {}; pnl.forEach(r => rm[r.project_id] = r); const cfg = (S.company || {}).proj_settings || {}, td = today();
  return projs.filter(p => p.status !== 'cancelled').map(p => { const r = rm[p.id] || {}, pg = r.progress || {}, cost = n0(r.cost) + n0(r.unposted_labor);
    return { p, program_id: p.program_id, contract: n0(r.contract), budget: n0(r.cost_budget), cost, actual: n0(pg.actual), margin: r.margin,
      rag: PRG.rag({ actual: n0(pg.actual), planned: pg.planned, status: p.status, due: p.due_date, budget: n0(r.cost_budget), cost, scope: p.scope_rag, open_cos: 0 }, cfg, td).overall }; });
}
async function pmoPrograms(b) {
  const [pgs, rows] = await Promise.all([db.get('proj_programs', Object.assign(C(), { order: 'no' })), pmoRollRows()]);
  const R = {}; pgs.forEach(g => R[g.id] = PMO.roll(rows.filter(x => x.program_id === g.id), g.budget));
  b.innerHTML = `<div class="row" style="margin-bottom:10px"><button class="btn pri" id="pgn">${esc(tr('برنامج جديد'))}</button></div>
    <div class="card" id="pgl">${tbl([{ t: 'البرنامج', h: g => `<span class="num small">${esc(g.no)}</span> <b data-nt>${esc(g.name)}</b>` }, { t: 'الحالة', h: g => esc(tr(PGM_S[g.status])) }, { t: 'المشاريع', r: 1, h: g => `<span class="num">${R[g.id].n}</span>` },
      { t: 'العام', h: g => ragDot(R[g.id].worst) }, { t: 'الإنجاز', r: 1, h: g => `<span class="num">${R[g.id].progress}%</span>` }, { t: 'موازنة البرنامج', r: 1, h: g => money(g.budget) }, { t: 'موازنات المشاريع', r: 1, h: g => `<span class="${R[g.id].over ? 'bad' : ''}">${money(R[g.id].budget)}</span>` },
      { t: 'التكلفة الفعلية', r: 1, h: g => money(R[g.id].cost) }, { t: 'قيمة العقود', r: 1, h: g => money(R[g.id].contract) }], pgs, { onRow: true, empty: 'لا توجد برامج. اجمع المشاريع المترابطة (مثل توسعة الفروع) في برنامج واحد.' })}</div>`;
  $('#pgn', b).onclick = () => pmoProgramForm(null);
  bindRows($('#pgl', b), pgs, g => location.hash = '#/pmo?t=program&id=' + g.id);
}
async function pmoProgramForm(g) {
  const v = g || { status: 'active' }, em = await namesMap(), es = Object.values(em).filter(e => !e.end_date || e.id === v.sponsor_emp || e.id === v.manager_emp);
  modal(g ? tr('تعديل البرنامج') : tr('برنامج جديد'), `<div class="fg">${field('اسم البرنامج', inp('name', v.name, 'required maxlength="150"'), 'wide')}${field('الهدف', `<textarea name="goal" rows="2" maxlength="2000">${esc(v.goal || '')}</textarea>`, 'wide')}
      ${field('الراعي', `<select name="sponsor_emp">${none(v.sponsor_emp)}${es.map(e => opt(e.id, uT(e.full_name), v.sponsor_emp)).join('')}</select>`)}${field('مدير البرنامج', `<select name="manager_emp">${none(v.manager_emp)}${es.map(e => opt(e.id, uT(e.full_name), v.manager_emp)).join('')}</select>`)}
      ${field('موازنة البرنامج', inp('budget', v.budget, 'type="number" min="0" step="0.01"'))}${field('الحالة', `<select name="status">${Object.entries(PGM_S).map(([k, t]) => opt(k, tr(t), v.status)).join('')}</select>`)}
      ${field('من', inp('start_date', v.start_date, 'type="date"'))}${field('إلى', inp('end_date', v.end_date, 'type="date"'))}</div>`,
    { onOk: async f => { const id = await db.rpc('program_save', { p_company: S.cid, p: Object.assign({}, f, { id: g ? g.id : null }) }); toast(tr('تم الحفظ')); location.hash = '#/pmo?t=program&id=' + id; route(); } });
}
async function pmoProgram(b, id) {
  const [[g], rows, em] = await Promise.all([db.get('proj_programs', { id: 'eq.' + id }), pmoRollRows(), namesMap()]);
  if (!g) { b.innerHTML = `<div class="note">${esc(tr('البرنامج غير موجود'))}</div>`; return; }
  const mine = rows.filter(x => x.program_id === g.id), R = PMO.roll(mine, g.budget), kpi = (t, v, c = '') => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num ${c}">${v}</div></div>`;
  b.innerHTML = `<div id="pgv"><div class="row" style="justify-content:space-between;align-items:center"><div><h2 data-nt>${esc(g.no)} · ${esc(g.name)}</h2><div class="small muted">${esc(tr('الراعي'))}: ${esc(pmoName(em, g.sponsor_emp) || '—')} · ${esc(tr('مدير البرنامج'))}: ${esc(pmoName(em, g.manager_emp) || '—')} · ${fdate(g.start_date)} – ${fdate(g.end_date)}</div>${pmoTxt(g.goal)}</div>
      <div class="row"><button type="button" class="btn" id="pge">${esc(tr('تعديل'))}</button><button type="button" class="btn" id="pga">${esc(tr('إضافة مشروع'))}</button><button type="button" class="btn" id="pgp">${esc(tr('طباعة'))}</button><button type="button" class="btn" id="pgx">${esc(tr('تصدير'))}</button></div></div>
    <div class="grid" style="margin:10px 0">${kpi('المشاريع', R.n)}${kpi('الإنجاز الموزون', R.progress + '%')}${kpi('موازنة البرنامج', money(g.budget))}${kpi('موازنات المشاريع', money(R.budget), R.over ? 'bad' : '')}${kpi('غير الموزع من موازنة البرنامج', R.left == null ? '—' : money(R.left), n0(R.left) < 0 ? 'bad' : '')}
      ${kpi('التكلفة الفعلية', money(R.cost))}${kpi('قيمة العقود', money(R.contract))}<div class="card kpi"><div class="muted small">${esc(tr('الألوان'))}</div><div class="v">${['red', 'amber', 'green'].map(c => R[c] ? `${ragDot(c)} <span class="num">${R[c]}</span>` : '').join(' ') || '—'}</div></div></div>
    <div class="card" id="pgt">${tbl([{ t: 'المشروع', h: x => `<span class="num small">${esc(x.p.no)}</span> <b data-nt>${esc(x.p.name)}</b>` }, { t: 'مدير المشروع', h: x => esc(pmoName(em, x.p.manager_id)) }, { t: 'العام', h: x => ragDot(x.rag) },
      { t: 'الإنجاز', r: 1, h: x => `<span class="num">${Math.round(x.actual)}%</span>` }, { t: 'الموازنة', r: 1, h: x => money(x.budget) }, { t: 'التكلفة', r: 1, h: x => money(x.cost) }, { t: 'العقد', r: 1, h: x => money(x.contract) },
      { t: '', h: x => `<button type="button" class="btn sm" data-pgr="${x.p.id}">${esc(tr('إخراج'))}</button>` }], mine, { page: false, search: false, onRow: true, empty: 'لا مشاريع في البرنامج بعد' })}</div></div>
    <p class="small muted">${esc(tr('الإنجاز الموزون = إنجاز كل مشروع × موازنة تكلفته ÷ مجموع الموازنات. لون البرنامج أسوأ ألوان مشاريعه.'))}</p>`;
  $('#pge', b).onclick = () => pmoProgramForm(g);
  $('#pgp', b).onclick = () => printBlock($('#pgv', b), tr('تقرير البرنامج') + ' ' + g.no);
  $('#pgx', b).onclick = () => exportMenu($('#pgt', b), 'program-' + g.no, tr('تقرير البرنامج') + ' ' + g.no);
  bindRows($('#pgt', b), mine, x => location.hash = '#/projects/' + x.p.id);
  $$('[data-pgr]', b).forEach(x => x.onclick = async ev => { ev.stopPropagation(); await db.rpc('project_program_set', { p_project: x.dataset.pgr, p_program: null }); toast(tr('تم')); route(); });
  $('#pga', b).onclick = () => { const free = rows.filter(x => x.program_id !== g.id);
    modal(tr('إضافة مشروع'), field('المشروع', `<select name="p">${free.map(x => opt(x.p.id, x.p.no + ' · ' + uN(x.p.name))).join('')}</select>`, 'wide'), { onOk: async f => { await db.rpc('project_program_set', { p_project: f.p, p_program: g.id }); toast(tr('تم')); route(); } }); };
}

/* ----- settings and the weighted criteria ----- */
async function pmoSettings(b) {
  const crit = await db.get('proj_criteria', Object.assign(C(), { active: 'is.true', order: 'sort' })), cfg = pmoSet(), top = has('owner', 'admin');
  const rows = crit.map(c => ({ id: c.id, name: c.name, weight: c.weight }));
  b.innerHTML = `<div class="card"><h2>${esc(tr('معايير تقييم طلبات المشاريع'))}</h2><p class="small muted">${esc(tr('أمثلة: التوافق مع الاستراتيجية، العائد المالي، المخاطر، الإلزام النظامي، الأثر على العملاء. يقيّم المكتب كل طلب من 0 إلى 5 في كل معيار، والتقييم من 100.'))}</p>
      <div id="crl"></div><div class="row" style="gap:6px"><button type="button" class="btn sm" id="cra">+ ${esc(tr('معيار'))}</button><button type="button" class="btn sm pri" id="crs">${esc(tr('حفظ المعايير'))}</button></div></div>
    <form class="card" id="pms"><h2>${esc(tr('إعدادات مكتب المشاريع'))}</h2>
      <label class="row small" style="gap:6px"><input type="checkbox" name="require_request" style="width:auto"${cfg.require_request ? ' checked' : ''}${top ? '' : ' disabled'}> ${esc(tr('كل مشروع جديد يبدأ بطلب مشروع معتمد (لا يُنشأ مشروع مباشرة)'))}</label>
      ${field('تكلفة يعتمد فوقها الطلب المالك أو مدير النظام بعد توصية المكتب (فارغ = يعتمده المكتب)', inp('exec_over', cfg.exec_over, 'type="number" min="0" step="1000"' + (top ? '' : ' disabled')))}
      ${field('دورية تقرير حالة المشروع', `<select name="psr"><option value="">${esc(tr('بلا دورية'))}</option>${opt('weekly', tr('أسبوعي'), cfg.psr)}${opt('monthly', tr('شهري'), cfg.psr)}</select>`)}
      <label class="row small" style="gap:6px"><input type="checkbox" name="charter_req" style="width:auto"${cfg.charter_req ? ' checked' : ''}> ${esc(tr('لا تُطلب أول بوابة مرحلة قبل اعتماد ميثاق المشروع'))}</label>
      <button class="btn pri" style="margin-top:8px">${esc(tr('حفظ'))}</button><div id="pmse"></div></form>`;
  const draw = () => { $('#crl', b).innerHTML = rows.map((r, i) => `<div class="row" style="gap:6px;margin:4px 0"><input data-cn="${i}" value="${esc(r.name)}" maxlength="120" aria-label="${esc(tr('المعيار'))}" style="flex:2"><input type="number" min="1" max="100" data-cw="${i}" value="${esc(r.weight)}" aria-label="${esc(tr('الوزن'))}" style="width:90px">
      <button type="button" class="btn sm" data-cx="${i}" aria-label="${esc(tr('حذف'))}">×</button></div>`).join('') || `<p class="muted small">${esc(tr('لا معايير بعد'))}</p>`;
    $$('[data-cn]', b).forEach(x => x.oninput = () => rows[+x.dataset.cn].name = x.value); $$('[data-cw]', b).forEach(x => x.oninput = () => rows[+x.dataset.cw].weight = x.value);
    $$('[data-cx]', b).forEach(x => x.onclick = () => { rows.splice(+x.dataset.cx, 1); draw(); }); };
  draw();
  $('#cra', b).onclick = () => { rows.push({ name: '', weight: 20 }); draw(); };
  $('#crs', b).onclick = async () => { try { await db.rpc('pmo_criteria_set', { p_company: S.cid, p: rows.filter(r => String(r.name).trim()).map(r => ({ id: r.id || null, name: String(r.name).trim(), weight: +r.weight })) }); toast(tr('تم الحفظ')); route(); } catch (e) { toast(errWords(e.message)); } };
  $('#pms', b).onsubmit = async ev => { ev.preventDefault(); const f = formData(ev.target);
    try { await db.rpc('pmo_settings_set', { p_company: S.cid, p: { require_request: top ? !!f.require_request : !!cfg.require_request, exec_over: top ? f.exec_over : cfg.exec_over, psr: f.psr, charter_req: !!f.charter_req } }); await loadContext(); toast(tr('تم الحفظ')); route(); } catch (e) { showErr($('#pmse', b), e); } };
}

/* ----- my part: issues given to me and charters waiting for me as sponsor ----- */
VIEWS['#/mypmo'] = async page => {
  const [mine, iss, chs] = await Promise.all([db.rpc('my_project_tasks', { p_company: S.cid }).catch(() => []), S.emp ? db.get('project_issues', { owner_emp: 'eq.' + S.emp, order: 'due_date.asc.nullslast' }) : [], S.emp ? db.get('project_charters', { sponsor_emp: 'eq.' + S.emp, order: 'updated_at.desc' }) : []]);
  const td = today();
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('مهامي في المشاريع'))}</h1><div class="muted small">${esc(tr('المهام والقضايا المسندة إليك في المشاريع، ومواثيق المشاريع التي أنت راعيها.'))}</div></div></div>
    <div class="card" id="mpt"><h2>${esc(tr('مهامي'))}</h2>${tbl([{ t: 'المهمة', h: t => `<b data-nt>${esc(t.title)}</b>${t.note ? `<div class="small muted" data-nt>${esc(t.note)}</div>` : ''}` }, { t: 'المشروع', h: t => `<span data-nt>${esc(t.project)}</span> <span class="num small muted">${esc(t.no || '')}</span>${t.stage ? `<div class="small muted" data-nt>${esc(t.stage)}</div>` : ''}` },
      { t: 'مدير المشروع', h: t => esc((LANG === 'en' && t.manager_en) || t.manager || '—') }, { t: 'الموعد', h: t => fdate(t.due) + (t.late ? ` <span class="badge bad">${esc(tr('متأخرة'))}</span>` : '') }, { t: 'الحالة', h: t => taskBadge(t.status) }, { t: '', h: t => `<button type="button" class="btn sm${t.status === 'done' ? '' : ' pri'}" data-mtr="${t.id}">${esc(tr('تحديث'))}</button>` }], mine, { page: false, search: false, cards: true, empty: 'لا مهام مسندة إليك' })}</div>
    <div class="card" id="mpi"><h2>${esc(tr('القضايا المسندة إلي'))}</h2>${tbl([{ t: 'القضية', h: i => `<span class="num small">${esc(i.no)}</span> <b data-nt>${esc(i.title)}</b>${pmoTxt(i.detail)}` }, { t: 'الأولوية', h: i => esc(tr(ISS_P[i.priority])) },
      { t: 'الموعد', h: i => fdate(i.due_date) + (i.due_date && i.due_date < td && ['open', 'doing'].includes(i.status) ? ` <span class="badge bad">${esc(tr('متأخرة'))}</span>` : '') }, { t: 'الحالة', h: i => pmoB(ISS_S, i.status) },
      { t: '', h: i => i.status === 'open' ? `<button type="button" class="btn sm" data-ist="${i.id}">${esc(tr('بدء المعالجة'))}</button>` : ['open', 'doing'].includes(i.status) ? `<button type="button" class="btn sm pri" data-isr="${i.id}">${esc(tr('تم الحل'))}</button>` : '' }], iss, { page: false, empty: 'لا قضايا مسندة إليك' })}</div>
    <div class="card" id="mpc"><h2>${esc(tr('مواثيق أنا راعيها'))}</h2>${tbl([{ t: 'الإصدار', h: c => `<span class="num">${c.version}</span>` }, { t: 'الغرض من المشروع', h: c => pmoTxt((c.body || {}).purpose) }, { t: 'الحالة', h: c => c.status === 'approved' ? `<span class="badge ok">${esc(tr('معتمد'))}</span>` : `<span class="badge wait">${esc(tr('بانتظار اعتمادك'))}</span>` },
      { t: '', h: c => c.status === 'draft' ? `<button type="button" class="btn sm pri" data-cha="${c.project_id}">${esc(tr('اعتماد الميثاق'))}</button>` : '' }], chs, { page: false, search: false, empty: 'لا مواثيق' })}</div>`;
  $$('[data-mtr]', page).forEach(x => x.onclick = () => { const t = mine.find(y => y.id === x.dataset.mtr); modal(uT(t.title), `<div class="fg">${field('الحالة', `<select name="s">${Object.entries(TASK_STATUS).map(([k, w]) => opt(k, tr(w), t.status)).join('')}</select>`)}${field('ما تم', `<textarea name="n" rows="3" maxlength="1000">${esc(t.note || '')}</textarea>`, 'wide')}</div><p class="small muted">${esc(tr('يراها مدير المشروع على المهمة.'))}</p>`,
    { onOk: async f => { await db.rpc('my_task_report', { p_id: t.id, p_status: f.s, p_note: blank(f.n) }); toast(tr('تم الحفظ')); route(); } }); });
  $$('[data-ist]', page).forEach(x => x.onclick = async () => { await db.rpc('issue_step', { p_id: x.dataset.ist, p_status: 'doing', p_note: null }); toast(tr('تم')); route(); });
  $$('[data-isr]', page).forEach(x => x.onclick = () => modal(tr('حل القضية'), field('الحل', `<textarea name="n" rows="3" required maxlength="4000"></textarea>`, 'wide'), { onOk: async f => { await db.rpc('issue_step', { p_id: x.dataset.isr, p_status: 'resolved', p_note: f.n }); toast(tr('تم')); route(); } }));
  $$('[data-cha]', page).forEach(x => x.onclick = async () => { const c = chs.find(y => y.project_id === x.dataset.cha);
    modal(tr('ميثاق المشروع'), CH_SEC.filter(([k]) => (c.body || {})[k]).map(([k, t]) => `<h4>${esc(tr(t))}</h4>${pmoTxt(c.body[k])}`).join(''), { ok: 'اعتماد الميثاق', onOk: async () => { await db.rpc('charter_approve', { p_project: c.project_id }); toast(tr('اعتُمد الميثاق')); route(); } }); });
};

/* ----- the project's new tabs (projects.js asks for them) ----- */
const prjTabsN = p => [['gates', 'بوابات المراحل'], ['status', 'تقارير الحالة'], ['charter', 'الميثاق وأصحاب المصلحة'], ['issues', 'سجل القضايا'], ['baseline', 'خط الأساس والجدول']];
async function prjTabN(tab, body, p) {
  if (tab === 'gates') return prjGatesTab(body, p);
  if (tab === 'status') return prjStatusTab(body, p);
  if (tab === 'charter') return prjCharterTab(body, p);
  if (tab === 'issues') return prjIssuesTab(body, p);
  if (tab === 'baseline') return prjBaselineTab(body, p);
  return false;
}
async function prjGatesTab(body, p) {
  const ms = await db.get('project_milestones', Object.assign(C(), { project_id: 'eq.' + p.id, order: 'sort,start_date,created_at' }));
  const blockedBy = i => { const g = ms.slice(0, i).find(m => m.gate && m.gate_status !== 'approved'); return g ? g.name : null; };
  body.innerHTML = `<div class="note small">${esc(tr('اجعل نهاية أي مرحلة بوابة بقائمة تحقق: لا تبدأ مهام المراحل التالية ولا يزيد إنجازها حتى يعتمد مكتب المشاريع البوابة، ولا يعتمدها من طلبها.'))}</div>
    ${ms.length ? ms.map((m, i) => `<div class="card"><div class="row" style="justify-content:space-between;align-items:center;flex-wrap:wrap"><h3 data-nt style="margin:0">${esc(m.name)} <span class="small muted num">${n0(m.progress)}%</span></h3>
        <div>${m.gate ? pmoB(GATE_S, m.gate_status || 'open') : `<span class="muted small">${esc(tr('ليست بوابة'))}</span>`}${blockedBy(i) ? ` <span class="badge bad">${esc(tr('بانتظار بوابة'))}: <span data-nt>${esc(blockedBy(i))}</span></span>` : ''}</div></div>
      ${m.gate ? `<ul class="small" style="list-style:none;padding:0">${(m.gate_items || []).map((c, k) => `<li><label class="row" style="gap:6px"><input type="checkbox" data-gt="${m.id}:${k}" style="width:auto"${c.done ? ' checked' : ''}${['open', 'rejected'].includes(m.gate_status) && !p.closed_at ? '' : ' disabled'}> <span data-nt>${esc(c.item)}</span></label></li>`).join('')}</ul>
        ${m.gate_req_name ? `<div class="small muted">${esc(tr('طلبها'))}: ${esc(m.gate_req_name)} · ${fdate(saT(m.gate_req_at).slice(0, 10))}${m.gate_name ? ' · ' + esc(tr('القرار')) + ': ' + esc(m.gate_name) + ' ' + fdate(saT(m.gate_at).slice(0, 10)) : ''}</div>` : ''}${m.gate_note ? pmoTxt(m.gate_note) : ''}` : ''}
      ${p.closed_at ? '' : `<div class="row" style="gap:6px;flex-wrap:wrap;margin-top:6px">${!['pending', 'approved'].includes(m.gate_status) ? `<button type="button" class="btn sm" data-gs="${m.id}">${esc(tr(m.gate ? 'تعديل قائمة التحقق' : 'جعلها بوابة'))}</button>` : ''}
        ${m.gate && ['open', 'rejected'].includes(m.gate_status) ? `<button type="button" class="btn sm pri" data-gr="${m.id}">${esc(tr('طلب اعتماد البوابة'))}</button>` : ''}
        ${m.gate_status === 'pending' && prjOffice() ? `<button type="button" class="btn sm pri" data-ga="${m.id}">${esc(tr('اعتماد البوابة'))}</button><button type="button" class="btn sm" data-gj="${m.id}">${esc(tr('رفض'))}</button>` : ''}</div>`}</div>`).join('')
    : `<div class="note">${esc(tr('أضف مراحل المشروع أولا من تبويب «المراحل والمهام».'))}</div>`}`;
  const M = id => ms.find(m => m.id === id);
  $$('[data-gt]', body).forEach(x => x.onchange = async () => { const [id, k] = x.dataset.gt.split(':'); try { await db.rpc('ms_gate_tick', { p_ms: id, p_idx: +k, p_done: x.checked }); } catch (e) { toast(errWords(e.message)); x.checked = !x.checked; } });
  $$('[data-gs]', body).forEach(x => x.onclick = () => { const m = M(x.dataset.gs);
    modal(tr('بوابة المرحلة'), `<label class="row small" style="gap:6px"><input type="checkbox" name="g" style="width:auto"${m.gate ? ' checked' : ''}> ${esc(tr('نهاية هذه المرحلة بوابة تحتاج اعتمادا'))}</label>
      ${field('قائمة التحقق (بند في كل سطر)', `<textarea name="items" rows="6" maxlength="6000" placeholder="${esc(tr('مثال: اعتماد المخططات من العميل'))}">${esc((m.gate_items || []).map(c => c.item).join('\n'))}</textarea>`, 'wide')}`,
      { onOk: async f => { await db.rpc('ms_gate_set', { p_ms: m.id, p_gate: !!f.g, p_items: String(f.items || '').split('\n').map(s => s.trim()).filter(Boolean) }); toast(tr('تم الحفظ')); route(); } }); });
  $$('[data-gr]', body).forEach(x => x.onclick = () => modal(tr('طلب اعتماد البوابة'), field('ملاحظة', `<textarea name="n" rows="2" maxlength="1000"></textarea>`, 'wide'), { ok: 'إرسال', onOk: async f => { await db.rpc('ms_gate_request', { p_ms: x.dataset.gr, p_note: f.n }); toast(tr('أُرسل للاعتماد')); route(); } }));
  $$('[data-ga]', body).forEach(x => x.onclick = () => modal(tr('اعتماد البوابة'), field('ملاحظة', `<textarea name="n" rows="2" maxlength="1000"></textarea>`, 'wide'), { ok: 'اعتماد', onOk: async f => { await db.rpc('ms_gate_decide', { p_ms: x.dataset.ga, p_ok: true, p_note: f.n }); toast(tr('اعتُمدت البوابة')); route(); } }));
  $$('[data-gj]', body).forEach(x => x.onclick = () => modal(tr('رفض'), field('السبب', `<textarea name="n" rows="2" required maxlength="1000"></textarea>`, 'wide'), { ok: 'رفض', onOk: async f => { await db.rpc('ms_gate_decide', { p_ms: x.dataset.gj, p_ok: false, p_note: f.n }); toast(tr('تم')); route(); } }));
}
async function prjStatusTab(body, p) {
  const rs = await db.get('project_status_reports', Object.assign(C(), { project_id: 'eq.' + p.id, order: 'period_from.desc' }));
  body.innerHTML = `<div class="row" style="margin-bottom:10px">${p.closed_at ? '' : `<button type="button" class="btn pri" id="psn">${esc(tr('تقرير حالة جديد'))}</button>`}</div>
    <div class="card" id="psl">${tbl([{ t: 'الفترة', h: s => `${esc(tr(s.kind === 'weekly' ? 'أسبوعي' : 'شهري'))} · ${fdate(s.period_from)} – ${fdate(s.period_to)}` }, { t: 'العام', h: s => ragDot(s.overall || 'none') }, { t: 'الوقت', h: s => ragDot(s.time_rag || 'none') }, { t: 'التكلفة', h: s => ragDot(s.cost_rag || 'none') }, { t: 'النطاق', h: s => ragDot(s.scope_rag || 'none') },
      { t: 'أعدّه', h: s => esc(uT(s.prepared_name) || '') }, { t: 'الحالة', h: s => pmoB(PSR_S, s.status) }], rs, { onRow: true, empty: 'لا توجد تقارير حالة' })}</div>`;
  if ($('#psn', body)) $('#psn', body).onclick = () => psrForm(p, null);
  bindRows($('#psl', body), rs, s => psrOpen(p, s));
}
function psrForm(p, s) {
  const k = (s && s.kind) || pmoSet().psr || 'monthly', per = PMO.period(k, today()), v = s || { kind: k, period_from: per.from, period_to: today() < per.to ? today() : per.to };
  const rag = (n, l) => field(l, `<select name="${n}"><option value="">—</option>${['green', 'amber', 'red'].map(c => opt(c, tr(RAG_C[c][1]), v[n])).join('')}</select>`);
  const ta = (n, l) => field(l, `<textarea name="${n}" rows="3" maxlength="4000">${esc(v[n] || '')}</textarea>`, 'wide');
  const d = modal(tr('تقرير حالة المشروع'), `<div class="fg">${field('الدورية', `<select name="kind">${opt('weekly', tr('أسبوعي'), v.kind)}${opt('monthly', tr('شهري'), v.kind)}</select>`)}${field('من', inp('period_from', v.period_from, 'type="date" required'))}${field('إلى', inp('period_to', v.period_to, 'type="date" required'))}
      ${rag('overall', 'اللون العام')}${rag('time_rag', 'الوقت')}${rag('cost_rag', 'التكلفة')}${rag('scope_rag', 'النطاق')}
      ${ta('summary', 'الملخص وتعليق مدير المشروع')}${ta('done_text', 'ما أُنجز في الفترة')}${ta('next_text', 'المخطط للفترة القادمة')}${ta('issues_text', 'القضايا والمخاطر البارزة')}${ta('decisions_text', 'القرارات المطلوبة من الإدارة')}</div>
      <p class="small muted">${esc(tr('عند التقديم تُحفظ أرقام المشروع في ذلك اليوم مع التقرير (الإنجاز والتكلفة والموازنة والمفوتر والقضايا والمخاطر).'))}</p>`,
    { wide: true, onOk: async f => { await db.rpc('psr_save', { p_project: p.id, p: Object.assign({}, f, { id: s ? s.id : null }) }); toast(tr('تم الحفظ')); route(); } });
  $('[name=kind]', d).onchange = e => { const x = PMO.period(e.target.value, today()); $('[name=period_from]', d).value = x.from; $('[name=period_to]', d).value = today() < x.to ? today() : x.to; };
}
function psrOpen(p, s) {
  const sn = s.snapshot || {}, pg = sn.progress || {}, row = (t, v) => `<tr><th style="width:30%">${esc(tr(t))}</th><td>${v}</td></tr>`;
  const d = modal(tr('تقرير حالة المشروع'), `<div id="psv"><h3 data-nt>${esc(p.no)} · ${esc(p.name)}</h3><p class="small">${esc(tr(s.kind === 'weekly' ? 'أسبوعي' : 'شهري'))} · ${fdate(s.period_from)} – ${fdate(s.period_to)} · ${pmoB(PSR_S, s.status)}</p>
      <table class="tbl small"><tbody>${row('اللون العام', ragDot(s.overall || 'none') + ' ' + esc(tr(RAG_C[s.overall || 'none'][1])))}${row('الوقت / التكلفة / النطاق', ragDot(s.time_rag || 'none') + ' ' + ragDot(s.cost_rag || 'none') + ' ' + ragDot(s.scope_rag || 'none'))}
      ${s.snapshot ? row('الإنجاز الفعلي / المخطط', `<span class="num">${n0(pg.actual)}%${pg.planned == null ? '' : ' / ' + pg.planned + '%'}</span>`) + row('موازنة التكلفة', money(sn.cost_budget)) + row('التكلفة الفعلية', money(sn.cost)) + row('قيمة العقد', money(sn.contract)) + row('المفوتر', money(sn.invoiced))
        + row('قضايا مفتوحة / مخاطر عالية', `<span class="num">${n0(sn.open_issues)} / ${n0(sn.high_risks)}</span>`) + row('نهاية الخطة الحالية', fdate(sn.finish)) : ''}
      ${row('الملخص وتعليق مدير المشروع', pmoTxt(s.summary))}${row('ما أُنجز في الفترة', pmoTxt(s.done_text))}${row('المخطط للفترة القادمة', pmoTxt(s.next_text))}${row('القضايا والمخاطر البارزة', pmoTxt(s.issues_text))}${row('القرارات المطلوبة من الإدارة', pmoTxt(s.decisions_text))}
      ${row('أعدّه', esc(uT(s.prepared_name) || '') + (s.submitted_at ? ' · ' + fdate(saT(s.submitted_at).slice(0, 10)) : ''))}${s.reviewed_name ? row('راجعه', esc(s.reviewed_name) + ' · ' + fdate(saT(s.reviewed_at).slice(0, 10))) : ''}${s.review_note ? row('ملاحظة المراجعة', pmoTxt(s.review_note)) : ''}</tbody></table>
      <div style="display:flex;justify-content:space-between;margin-top:30px"><div>${esc(tr('مدير المشروع'))}: ____________</div><div>${esc(tr('مكتب إدارة المشاريع'))}: ____________</div></div></div>
    <div class="row" style="gap:6px;flex-wrap:wrap;margin-top:8px"><button type="button" class="btn" id="psp">${esc(tr('طباعة'))}</button>
      ${['draft', 'returned'].includes(s.status) && !p.closed_at ? `<button type="button" class="btn" id="pse">${esc(tr('تعديل'))}</button><button type="button" class="btn pri" id="pss">${esc(tr('تقديم للمكتب'))}</button>` : ''}
      ${s.status === 'submitted' && prjOffice() ? `<button type="button" class="btn pri" id="psa">${esc(tr('اعتماد'))}</button><button type="button" class="btn" id="psr">${esc(tr('إعادة'))}</button>` : ''}</div>`, { wide: true });
  const go = async (fn, msg) => { try { await fn(); toast(tr(msg)); d.close(); route(); } catch (e) { showErr($('#merr', d), e); } };
  $('#psp', d).onclick = () => printBlock($('#psv', d), tr('تقرير حالة المشروع') + ' ' + p.no);
  if ($('#pse', d)) $('#pse', d).onclick = () => { d.close(); psrForm(p, s); };
  if ($('#pss', d)) $('#pss', d).onclick = () => go(() => db.rpc('psr_submit', { p_id: s.id }), 'قُدّم التقرير');
  if ($('#psa', d)) $('#psa', d).onclick = () => go(() => db.rpc('psr_review', { p_id: s.id, p_ok: true, p_note: null }), 'اعتُمد التقرير');
  if ($('#psr', d)) $('#psr', d).onclick = () => modal(tr('إعادة'), field('السبب', `<textarea name="n" rows="2" required maxlength="1000"></textarea>`, 'wide'), { ok: 'إعادة', onOk: async f => { await db.rpc('psr_review', { p_id: s.id, p_ok: false, p_note: f.n }); toast(tr('تم')); route(); } });
}
async function prjCharterTab(body, p) {
  const [[c], sh, cm, em] = await Promise.all([db.get('project_charters', { project_id: 'eq.' + p.id }), db.get('project_stakeholders', Object.assign(C(), { project_id: 'eq.' + p.id, active: 'is.true', order: 'created_at' })),
    db.get('project_comms', Object.assign(C(), { project_id: 'eq.' + p.id, active: 'is.true', order: 'created_at' })), prjPeople()]);
  const B = (c && c.body) || {}, live = !p.closed_at;
  body.innerHTML = `<div class="card" id="chv"><div class="row" style="justify-content:space-between;align-items:center;flex-wrap:wrap"><h2>${esc(tr('ميثاق المشروع'))}${c ? ` <span class="small muted">${esc(tr('الإصدار'))} <span class="num">${c.version}</span></span> ` + (c.status === 'approved' ? `<span class="badge ok">${esc(tr('معتمد'))}</span>` : `<span class="badge wait">${esc(tr('مسودة'))}</span>`) : ''}</h2>
        <div class="row" style="gap:6px">${live ? `<button type="button" class="btn sm" id="che">${esc(tr(c ? 'تعديل الميثاق' : 'كتابة الميثاق'))}</button>` : ''}${c && c.status !== 'approved' && prjOffice() ? `<button type="button" class="btn sm pri" id="cha">${esc(tr('اعتماد الميثاق'))}</button>` : ''}<button type="button" class="btn sm" id="chp">${esc(tr('طباعة'))}</button></div></div>
      ${c ? `<p class="small muted">${esc(tr('الراعي'))}: ${esc(pmoName(em, c.sponsor_emp) || '—')} · ${esc(tr('أعدّه'))}: ${esc(uT(c.prepared_name) || '')}${c.approved_name ? ' · ' + esc(tr('اعتمده')) + ': ' + esc(uT(c.approved_name)) + ' ' + fdate(saT(c.approved_at).slice(0, 10)) : ''}</p>
        <table class="tbl small"><tbody>${CH_SEC.map(([k, t]) => `<tr><th style="width:28%">${esc(tr(t))}</th><td>${pmoTxt(B[k])}</td></tr>`).join('')}</tbody></table>
        ${(c.history || []).length ? `<details class="small"><summary>${esc(tr('الإصدارات السابقة المعتمدة'))} <span class="num">${c.history.length}</span></summary>${c.history.map(h => `<div class="card" style="margin:4px 0"><b>${esc(tr('الإصدار'))} <span class="num">${h.version}</span></b> · ${esc(h.approved_by || '')} ${fdate(saT(h.approved_at).slice(0, 10))}${CH_SEC.filter(([k]) => (h.body || {})[k]).map(([k, t]) => `<div><b>${esc(tr(t))}:</b> <span data-nt>${esc(h.body[k])}</span></div>`).join('')}</div>`).join('')}</details>` : ''}`
      : `<p class="muted small">${esc(tr('الميثاق يعرّف المشروع: غرضه وأهدافه ونطاقه وراعيه. يكتبه مدير المشروع ويعتمده الراعي أو مكتب المشاريع.'))}</p>`}</div>
    <div class="card" id="shv"><div class="row" style="justify-content:space-between;align-items:center"><h2>${esc(tr('سجل أصحاب المصلحة'))}</h2>${live ? `<button type="button" class="btn sm" id="shn">+ ${esc(tr('صاحب مصلحة'))}</button>` : ''}</div>
      ${tbl([{ t: 'الاسم', h: s => `<b data-nt>${esc(s.name)}</b><div class="small muted" data-nt>${esc([s.org, s.role_text].filter(Boolean).join(' · '))}</div>` }, { t: 'التأثير', r: 1, h: s => `<span class="num">${s.influence}</span>` }, { t: 'الاهتمام', r: 1, h: s => `<span class="num">${s.interest}</span>` },
        { t: 'الموقف', h: s => esc(tr(ATT[s.attitude])) }, { t: 'طريقة التعامل', h: s => `<b class="small">${esc(tr(shQuad(s)))}</b>${pmoTxt(s.strategy)}` }, { t: 'التواصل', h: s => `<span class="small" data-nt>${esc(s.contact || '')}</span>` },
        { t: '', h: s => live ? `<button type="button" class="btn sm" data-she="${s.id}">${esc(tr('تعديل'))}</button> <button type="button" class="btn sm" data-shx="${s.id}">${esc(tr('حذف'))}</button>` : '' }], sh, { page: false, search: false, empty: 'لا أحد بعد' })}
      <p class="small muted">${esc(tr('التأثير والاهتمام من 1 إلى 5: العالي في الاثنين يُدار عن قرب، والعالي تأثيرا يُبقى راضيا، والعالي اهتماما يُبقى على اطلاع.'))}</p></div>
    <div class="card" id="cmv"><div class="row" style="justify-content:space-between;align-items:center"><h2>${esc(tr('خطة التواصل'))}</h2>${live ? `<button type="button" class="btn sm" id="cmn">+ ${esc(tr('بند تواصل'))}</button>` : ''}</div>
      ${tbl([{ t: 'ما يُبلَّغ', h: x => `<b data-nt>${esc(x.what)}</b>` }, { t: 'إلى', h: x => `<span data-nt>${esc(x.audience)}</span>` }, { t: 'الوسيلة', h: x => esc(tr(CM_CH[x.channel])) }, { t: 'الدورية', h: x => esc(tr(CM_FQ[x.frequency])) },
        { t: 'المسؤول', h: x => esc(pmoName(em, x.owner_emp)) }, { t: 'ملاحظة', h: x => `<span class="small" data-nt>${esc(x.note || '')}</span>` }, { t: '', h: x => live ? `<button type="button" class="btn sm" data-cme="${x.id}">${esc(tr('تعديل'))}</button> <button type="button" class="btn sm" data-cmx="${x.id}">${esc(tr('حذف'))}</button>` : '' }], cm, { page: false, search: false, empty: 'لا بنود بعد' })}</div>`;
  const emps = Object.values(em).filter(e => onJob(e));
  $('#chp', body).onclick = () => { const n = document.createElement('div'); n.innerHTML = `<h2 style="text-align:center">${esc(tr('ميثاق المشروع'))} · <span data-nt>${esc(p.no)} ${esc(p.name)}</span></h2>` + $('#chv', body).innerHTML + $('#shv', body).innerHTML + $('#cmv', body).innerHTML
    + `<div style="display:flex;justify-content:space-between;margin-top:30px"><div>${esc(tr('مدير المشروع'))}: ____________</div><div>${esc(tr('الراعي'))}: ____________</div></div>`; printBlock(n, tr('ميثاق المشروع') + ' ' + p.no); };
  if ($('#che', body)) $('#che', body).onclick = () => modal(tr('ميثاق المشروع'), `<div class="fg">${field('الراعي', `<select name="sponsor_emp">${none(c && c.sponsor_emp)}${emps.map(e => opt(e.id, (LANG === 'en' && e.full_name_en) || uT(e.full_name), c && c.sponsor_emp)).join('')}</select>`)}
      ${CH_SEC.map(([k, t]) => field(t, `<textarea name="b_${k}" rows="${k === 'purpose' ? 3 : 2}" maxlength="4000"${k === 'purpose' ? ' required' : ''}>${esc(B[k] || '')}</textarea>`, 'wide')).join('')}</div>
      ${c && c.status === 'approved' ? `<p class="small muted">${esc(tr('الميثاق معتمد: التعديل يصنع إصدارا جديدا يُعتمد من جديد، ويبقى المعتمد في السجل.'))}</p>` : ''}`,
    { wide: true, onOk: async f => { const b = {}; CH_SEC.forEach(([k]) => b[k] = f['b_' + k]); await db.rpc('charter_save', { p_project: p.id, p: { sponsor_emp: blank(f.sponsor_emp), body: b } }); toast(tr('تم الحفظ')); route(); } });
  if ($('#cha', body)) $('#cha', body).onclick = async () => { try { await db.rpc('charter_approve', { p_project: p.id }); toast(tr('اعتُمد الميثاق')); route(); } catch (e) { toast(errWords(e.message)); } };
  const shForm = s => { const v = s || { interest: 3, influence: 3, attitude: 'neutral' }, n5 = n => `<select name="${n}">${[1, 2, 3, 4, 5].map(i => opt(i, String(i), v[n])).join('')}</select>`;
    modal(tr('صاحب مصلحة'), `<div class="fg">${field('الاسم', inp('name', v.name, 'maxlength="150"'))}${field('أو موظف من المنشأة', `<select name="employee_id">${none(v.employee_id)}${emps.map(e => opt(e.id, uT(e.full_name), v.employee_id)).join('')}</select>`)}
      ${field('الجهة', inp('org', v.org, 'maxlength="150"'))}${field('الدور في المشروع', inp('role_text', v.role_text, 'maxlength="150"'))}${field('التأثير (1–5)', n5('influence'))}${field('الاهتمام (1–5)', n5('interest'))}
      ${field('الموقف', `<select name="attitude">${Object.entries(ATT).map(([k, t]) => opt(k, tr(t), v.attitude)).join('')}</select>`)}${field('وسيلة التواصل', inp('contact', v.contact, 'maxlength="200"'))}${field('طريقة التعامل', `<textarea name="strategy" rows="2" maxlength="1000">${esc(v.strategy || '')}</textarea>`, 'wide')}</div>`,
      { onOk: async f => { await db.rpc('stakeholder_save', { p_project: p.id, p: Object.assign({}, f, { id: s ? s.id : null }) }); toast(tr('تم الحفظ')); route(); } }); };
  const cmForm = x => { const v = x || { channel: 'meeting', frequency: 'weekly' };
    modal(tr('بند تواصل'), `<div class="fg">${field('ما يُبلَّغ', inp('what', v.what, 'required maxlength="200"'))}${field('إلى', inp('audience', v.audience, 'required maxlength="200"'))}${field('الوسيلة', `<select name="channel">${Object.entries(CM_CH).map(([k, t]) => opt(k, tr(t), v.channel)).join('')}</select>`)}
      ${field('الدورية', `<select name="frequency">${Object.entries(CM_FQ).map(([k, t]) => opt(k, tr(t), v.frequency)).join('')}</select>`)}${field('المسؤول', `<select name="owner_emp">${none(v.owner_emp)}${emps.map(e => opt(e.id, uT(e.full_name), v.owner_emp)).join('')}</select>`)}${field('ملاحظة', inp('note', v.note, 'maxlength="500"'), 'wide')}</div>`,
      { onOk: async f => { await db.rpc('comm_plan_save', { p_project: p.id, p: Object.assign({}, f, { id: x ? x.id : null }) }); toast(tr('تم الحفظ')); route(); } }); };
  if ($('#shn', body)) $('#shn', body).onclick = () => shForm(null);
  if ($('#cmn', body)) $('#cmn', body).onclick = () => cmForm(null);
  $$('[data-she]', body).forEach(x => x.onclick = () => shForm(sh.find(s => s.id === x.dataset.she)));
  $$('[data-cme]', body).forEach(x => x.onclick = () => cmForm(cm.find(s => s.id === x.dataset.cme)));
  $$('[data-shx]', body).forEach(x => x.onclick = async () => { await db.rpc('pmo_reg_off', { p_kind: 'stakeholder', p_id: x.dataset.shx }); toast(tr('تم')); route(); });
  $$('[data-cmx]', body).forEach(x => x.onclick = async () => { await db.rpc('pmo_reg_off', { p_kind: 'comm', p_id: x.dataset.cmx }); toast(tr('تم')); route(); });
}
async function prjIssuesTab(body, p) {
  const [is, em, rk] = await Promise.all([db.get('project_issues', Object.assign(C(), { project_id: 'eq.' + p.id, order: 'created_at.desc' })), prjPeople(), db.get('project_risks', Object.assign(C(), { project_id: 'eq.' + p.id, select: 'id,title' })).catch(() => [])]);
  const td = today(), live = !p.closed_at;
  body.innerHTML = `<div class="note small">${esc(tr('القضية مشكلة وقعت فعلا وتحتاج حلا بمسؤول وموعد؛ المخاطرة احتمال لم يقع بعد (تبويب «المخاطر»).'))}</div>
    <div class="row" style="margin:10px 0;gap:6px">${live ? `<button type="button" class="btn pri" id="isn">${esc(tr('قضية جديدة'))}</button>` : ''}<button type="button" class="btn" id="isx">${esc(tr('تصدير'))}</button></div>
    <div class="card" id="isl">${tbl([{ t: 'الرقم', h: i => `<span class="num">${esc(i.no)}</span>` }, { t: 'القضية', h: i => `<b data-nt>${esc(i.title)}</b>${i.escalated ? ` <span class="badge bad">${esc(tr('مصعّدة'))}</span>` : ''}` }, { t: 'النوع', h: i => esc(tr(ISS_C[i.category])) },
      { t: 'الأولوية', h: i => `<span class="badge ${['high', 'critical'].includes(i.priority) ? 'bad' : ''}">${esc(tr(ISS_P[i.priority]))}</span>` }, { t: 'المسؤول', h: i => esc(pmoName(em, i.owner_emp)) },
      { t: 'الموعد', h: i => fdate(i.due_date) + (i.due_date && i.due_date < td && ['open', 'doing'].includes(i.status) ? ` <span class="badge bad">${esc(tr('متأخرة'))}</span>` : '') }, { t: 'الحالة', h: i => pmoB(ISS_S, i.status) }], is, { onRow: true, empty: 'لا قضايا مسجلة' })}</div>`;
  $('#isx', body).onclick = () => exportMenu($('#isl', body), 'issues-' + p.no, tr('سجل القضايا') + ' ' + p.no);
  const form = i => { const v = i || { priority: 'medium', category: 'other' }, emps = Object.values(em).filter(e => !e.end_date || e.id === v.owner_emp);
    modal(tr('قضية'), `<div class="fg">${field('العنوان', inp('title', v.title, 'required maxlength="200"'), 'wide')}${field('التفاصيل', `<textarea name="detail" rows="3" maxlength="4000">${esc(v.detail || '')}</textarea>`, 'wide')}
      ${field('النوع', `<select name="category">${Object.entries(ISS_C).map(([k, t]) => opt(k, tr(t), v.category)).join('')}</select>`)}${field('الأولوية', `<select name="priority">${Object.entries(ISS_P).map(([k, t]) => opt(k, tr(t), v.priority)).join('')}</select>`)}
      ${field('المسؤول عن الحل', `<select name="owner_emp">${none(v.owner_emp)}${emps.map(e => opt(e.id, (LANG === 'en' && e.full_name_en) || uT(e.full_name), v.owner_emp)).join('')}</select>`)}${field('موعد الحل', inp('due_date', v.due_date, 'type="date"'))}
      ${field('نشأت من مخاطرة', `<select name="risk_id">${none(v.risk_id)}${rk.map(r => opt(r.id, uT(r.title), v.risk_id)).join('')}</select>`)}
      <label class="row small" style="gap:6px"><input type="checkbox" name="escalated" style="width:auto"${v.escalated ? ' checked' : ''}> ${esc(tr('تصعيد إلى مكتب المشاريع'))}</label></div>`,
      { wide: true, onOk: async f => { await db.rpc('issue_save', { p_project: p.id, p: Object.assign({}, f, { id: i ? i.id : null }) }); toast(tr('تم الحفظ')); route(); } }); };
  if ($('#isn', body)) $('#isn', body).onclick = () => form(null);
  bindRows($('#isl', body), is, i => {
    const d = modal(tr('قضية') + ' ' + i.no, `<h3 data-nt>${esc(i.title)}</h3>${pmoTxt(i.detail)}<p class="small">${pmoB(ISS_S, i.status)} · ${esc(tr(ISS_P[i.priority]))} · ${esc(pmoName(em, i.owner_emp) || '—')} · ${fdate(i.due_date)} · ${esc(tr('سجّلها'))}: ${esc(i.raised_name || '')}</p>${i.resolution ? `<h4>${esc(tr('الحل'))}</h4>${pmoTxt(i.resolution)}` : ''}
      <div class="row" style="gap:6px;flex-wrap:wrap;margin-top:8px">${live && i.status !== 'closed' ? `<button type="button" class="btn" id="ise">${esc(tr('تعديل'))}</button>` : ''}${i.status === 'open' ? `<button type="button" class="btn" id="isd">${esc(tr('بدء المعالجة'))}</button>` : ''}
        ${['open', 'doing'].includes(i.status) ? `<button type="button" class="btn pri" id="isr">${esc(tr('تم الحل'))}</button>` : ''}${i.status === 'resolved' ? `<button type="button" class="btn pri" id="isc">${esc(tr('إغلاق'))}</button>` : ''}${['resolved', 'closed'].includes(i.status) ? `<button type="button" class="btn" id="iso">${esc(tr('إعادة فتح'))}</button>` : ''}</div>`, { wide: true });
    const step = (st, note) => db.rpc('issue_step', { p_id: i.id, p_status: st, p_note: note || null }).then(() => { toast(tr('تم')); d.close(); route(); }).catch(e => showErr($('#merr', d), e));
    const why = (st, ttl, lab) => modal(tr(ttl), field(lab, `<textarea name="n" rows="3" required maxlength="4000"></textarea>`, 'wide'), { onOk: async f => { await db.rpc('issue_step', { p_id: i.id, p_status: st, p_note: f.n }); toast(tr('تم')); route(); } });
    if ($('#ise', d)) $('#ise', d).onclick = () => { d.close(); form(i); };
    if ($('#isd', d)) $('#isd', d).onclick = () => step('doing');
    if ($('#isc', d)) $('#isc', d).onclick = () => step('closed');
    if ($('#isr', d)) $('#isr', d).onclick = () => why('resolved', 'حل القضية', 'الحل');
    if ($('#iso', d)) $('#iso', d).onclick = () => why('open', 'إعادة فتح', 'السبب');
  });
}
async function prjBaselineTab(body, p) {
  const [bls, cmp, ms, tasks] = await Promise.all([db.get('project_baselines', Object.assign(C(), { project_id: 'eq.' + p.id, select: 'id,no,name,reason,status,set_name,set_at,decided_name,decided_at,note', order: 'no.desc' })),
    db.rpc('baseline_compare', { p_project: p.id, p_baseline: null }), db.get('project_milestones', Object.assign(C(), { project_id: 'eq.' + p.id, order: 'sort,start_date,created_at' })),
    db.get('project_tasks', Object.assign(C(), { project_id: 'eq.' + p.id, order: 'start_date.nullslast,created_at' }))]);
  const live = !p.closed_at, pend = bls.find(x => x.status === 'proposed'), vd = v => v == null ? '—' : `<span class="num ${v > 0 ? 'bad' : v < 0 ? 'ok' : ''}">${v > 0 ? '+' : ''}${v}</span>`;
  const CHG = { added: 'أضيفت بعد خط الأساس', removed: 'حُذفت من الخطة', same: '' };
  body.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between;align-items:center;flex-wrap:wrap"><h2>${esc(tr('خط الأساس'))}</h2><div class="row" style="gap:6px">${live && !pend ? `<button type="button" class="btn sm pri" id="bln">${esc(tr('حفظ الخطة الحالية خط أساس'))}</button>` : ''}</div></div>
      <p class="small muted">${esc(tr('خط الأساس صورة من الخطة المعتمدة (التواريخ والموازنة) يُقارن بها ما يجري. يحفظه مدير المشروع ويعتمده مكتب المشاريع، وتغييره بعد ذلك يحتاج سببا (مثل أمر تغيير أو تمديد مدة).'))}</p>
      ${tbl([{ t: 'رقم', h: x => `<span class="num">${x.no}</span>` }, { t: 'الاسم', h: x => `<b data-nt>${esc(x.name)}</b>${x.reason ? `<div class="small muted" data-nt>${esc(x.reason)}</div>` : ''}` }, { t: 'حفظه', h: x => esc(x.set_name || '') + ' · ' + fdate(saT(x.set_at).slice(0, 10)) },
        { t: 'الحالة', h: x => pmoB(BL_S, x.status) + (x.decided_name ? ` <span class="small muted">${esc(uT(x.decided_name))}</span>` : '') },
        { t: '', h: x => x.status === 'proposed' && prjOffice() ? `<button type="button" class="btn sm pri" data-bla="${x.id}">${esc(tr('اعتماد'))}</button> <button type="button" class="btn sm" data-blj="${x.id}">${esc(tr('رفض'))}</button>` : '' }], bls, { page: false, search: false, empty: 'لم يُحفظ خط أساس بعد' })}</div>
    ${cmp ? `<div class="card" id="blc"><h2>${esc(tr('الخطة الحالية مقابل خط الأساس'))} <span class="small muted num">${cmp.baseline.no}</span> <span class="small" data-nt>${esc(cmp.baseline.name)}</span></h2>
      <div class="grid" style="margin-bottom:8px">${[['نهاية خط الأساس', fdate(cmp.project.base_finish)], ['النهاية حسب الخطة الحالية', fdate(cmp.project.finish)], ['الانحراف بالأيام', vd(cmp.project.finish_var)], ['موازنة خط الأساس', money(cmp.project.base_budget)], ['الموازنة الحالية', money(cmp.project.budget)]]
        .map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v">${v}</div></div>`).join('')}</div>
      ${tbl([{ t: 'المرحلة', h: m => `<b data-nt>${esc(m.name)}</b>${CHG[m.change] ? ` <span class="badge">${esc(tr(CHG[m.change]))}</span>` : ''}` }, { t: 'نهاية خط الأساس', h: m => fdate(m.base_finish) }, { t: 'النهاية الحالية', h: m => fdate(m.finish) }, { t: 'الانحراف بالأيام', r: 1, h: m => vd(m.var_finish) }], cmp.milestones, { page: false, search: false, empty: 'لا مراحل' })}
      ${tbl([{ t: 'المهمة', h: t => `<span data-nt>${esc(t.title)}</span>${CHG[t.change] ? ` <span class="badge">${esc(tr(CHG[t.change]))}</span>` : ''}` }, { t: 'بداية خط الأساس', h: t => fdate(t.base_start) }, { t: 'البداية الحالية', h: t => fdate(t.start) }, { t: 'نهاية خط الأساس', h: t => fdate(t.base_finish) }, { t: 'النهاية الحالية', h: t => fdate(t.finish) },
        { t: 'انحراف البداية', r: 1, h: t => vd(t.var_start) }, { t: 'انحراف النهاية', r: 1, h: t => vd(t.var_finish) }], cmp.tasks, { empty: 'لا مهام' })}
      <div class="row" style="gap:6px;margin-top:8px"><button type="button" class="btn sm" id="blx">${esc(tr('تصدير'))}</button><button type="button" class="btn sm" id="blp">${esc(tr('طباعة'))}</button></div>
      <p class="small muted">${esc(tr('الموجب تأخر عن خط الأساس والسالب تقدم عليه. يصلح الجدول دليلا في مطالبات تمديد المدة لأنه يقارن بالخطة المعتمدة المحفوظة بتاريخها.'))}</p></div>` : ''}
    <div class="card"><h2>${esc(tr('الجدول مع MS Project وPrimavera'))}</h2><p class="small muted">${esc(tr('تُقرأ الملفات وتُكتب داخل وعد ولا تُرسل إلى أي جهة. الاستيراد لمشروع بلا مراحل ولا مهام: المهام الرئيسية في الملف وعناصر هيكل تجزئة العمل العليا تصبح مراحل، والمهام تصبح مهاما بتواريخها ومددها وعلاقاتها.'))}</p>
      <div class="row" style="gap:6px;flex-wrap:wrap">${live && !ms.length && !tasks.length ? `<label class="btn">${esc(tr('استيراد ملف (XML أو XER)'))}<input type="file" id="sxf" accept=".xml,.xer,text/xml" hidden></label>` : ''}
        <button type="button" class="btn" id="sxm"${tasks.length ? '' : ' disabled'}>${esc(tr('تصدير إلى MS Project (XML)'))}</button><button type="button" class="btn" id="sxp"${tasks.length ? '' : ' disabled'}>${esc(tr('تصدير إلى Primavera (XER)'))}</button></div></div>`;
  if ($('#bln', body)) $('#bln', body).onclick = () => modal(tr('حفظ الخطة الحالية خط أساس'), `${field('الاسم', inp('n', bls.length ? '' : tr('خط الأساس التعاقدي'), 'required maxlength="120"'), 'wide')}${field(bls.some(x => x.status === 'approved') ? 'سبب التغيير (مطلوب)' : 'ملاحظة', `<textarea name="r" rows="2" maxlength="1000"></textarea>`, 'wide')}`,
    { onOk: async f => { await db.rpc('baseline_save', { p_project: p.id, p_name: f.n, p_reason: f.r }); toast(tr('حُفظ ويُنتظر اعتماده')); route(); } });
  $$('[data-bla]', body).forEach(x => x.onclick = async () => { try { await db.rpc('baseline_decide', { p_id: x.dataset.bla, p_ok: true, p_note: null }); toast(tr('اعتُمد')); route(); } catch (e) { toast(errWords(e.message)); } });
  $$('[data-blj]', body).forEach(x => x.onclick = () => modal(tr('رفض'), field('السبب', `<textarea name="n" rows="2" required maxlength="1000"></textarea>`, 'wide'), { ok: 'رفض', onOk: async f => { await db.rpc('baseline_decide', { p_id: x.dataset.blj, p_ok: false, p_note: f.n }); toast(tr('تم')); route(); } }));
  if ($('#blx', body)) $('#blx', body).onclick = () => exportMenu($('#blc', body), 'baseline-' + p.no, tr('الخطة الحالية مقابل خط الأساس') + ' ' + p.no);
  if ($('#blp', body)) $('#blp', body).onclick = () => printBlock($('#blc', body), tr('الخطة الحالية مقابل خط الأساس') + ' ' + p.no);
  const save = (text, ext, mime) => anSave(new Blob([text], { type: mime }), String(p.no || 'project') + '.' + ext);
  $('#sxm', body).onclick = () => save(SCH.writeMsp({ no: p.no, name: p.name, start: p.start_date }, ms, tasks), 'xml', 'application/xml');
  $('#sxp', body).onclick = () => save(SCH.writeXer({ no: p.no, name: p.name, start: p.start_date }, ms, tasks), 'xer', 'text/plain');
  if ($('#sxf', body)) $('#sxf', body).onchange = async e => { const fl = e.target.files[0]; if (!fl) return;
    if (fl.size > 20 * 1024 * 1024) { toast(tr('الملف كبير: حتى 20 ميغابايت')); return; }
    const buf = await fl.arrayBuffer(); let txt = new TextDecoder('utf-8').decode(buf);
    if (txt.includes('\uFFFD')) txt = new TextDecoder('windows-1256').decode(buf);   // older XER files are saved in the Windows Arabic code page
    let plan; try { plan = SCH.parse(txt); } catch (er) { toast(tr('الملف ليس من MS Project (XML) ولا Primavera (XER)')); return; }
    modal(tr('استيراد الجدول'), `<p>${esc(tr('في الملف'))}: <b class="num">${plan.tasks.length}</b> ${esc(tr('مهمة'))} · <b class="num">${plan.milestones.length}</b> ${esc(tr('مرحلة'))} · <b class="num">${plan.tasks.reduce((a, t) => a + t.deps.length, 0)}</b> ${esc(tr('علاقة'))}</p>
      ${tbl([{ t: 'المهمة', h: t => `<span data-nt>${esc(t.title)}</span>` }, { t: 'البداية', h: t => fdate(t.start) }, { t: 'النهاية', h: t => fdate(t.finish) }, { t: 'المدة بالأيام', r: 1, h: t => `<span class="num">${t.days ?? '—'}</span>` }], plan.tasks.slice(0, 15), { page: false, search: false })}
      ${plan.tasks.length > 15 ? `<p class="small muted">… ${esc(tr('والمزيد'))}</p>` : ''}`, { ok: 'استيراد', wide: true, onOk: async () => { const r = await db.rpc('project_schedule_import', { p_project: p.id, p: plan }); toast(tr('تم الاستيراد') + ': ' + r.tasks); location.hash = '#/projects/' + p.id + '?t=gantt'; } }); };
}

/* ----- the bell: what waits for the office, for the person responsible and for the requester ----- */
async function pmoNotifs(add, safe) {
  if (!modOn('proj')) return;
  const td = today();
  if (prjOffice() || S.emp) for (const x of await safe(db.rpc('govc_alerts', { p_company: S.cid })) || []) add((x.days < 0 ? 'انتهت مهلة الضمان النهائي للمشروع ' : 'موعد الضمان النهائي للمشروع ') + x.no + ' · ' + fdate(x.due), '#/projects/' + x.id, { hot: 1 });   // 0401
  if (prjOffice()) {
    const [rq, g, s, bl] = await Promise.all([safe(db.get('project_requests', Object.assign(C(), { status: 'in.(submitted,reviewed)', select: 'id' }))), safe(db.get('project_milestones', Object.assign(C(), { gate_status: 'eq.pending', select: 'id' }))),
      safe(db.get('project_status_reports', Object.assign(C(), { status: 'eq.submitted', select: 'id' }))), safe(db.get('project_baselines', Object.assign(C(), { status: 'eq.proposed', select: 'id' })))]);
    const n = (rq || []).length + (g || []).length + (s || []).length + (bl || []).length;
    if (n) add(n + ' بانتظار اعتماد مكتب المشاريع', '#/pmo', { hot: 1 });
  }
  if (S.emp) {
    const [is, ch] = await Promise.all([safe(db.get('project_issues', { owner_emp: 'eq.' + S.emp, status: 'in.(open,doing)', select: 'id,due_date' })), safe(db.get('project_charters', { sponsor_emp: 'eq.' + S.emp, status: 'eq.draft', select: 'project_id' }))]);
    if ((is || []).length) add((is || []).length + ' قضايا مشاريع مسندة إليك', '#/mypmo', { hot: (is || []).some(i => i.due_date && i.due_date < td) ? 1 : 0 });
    if ((ch || []).length) add((ch || []).length + ' مواثيق مشاريع بانتظار اعتمادك', '#/mypmo', { hot: 1 });
  }
  const back = await safe(db.get('project_requests', Object.assign(C(), { requested_by: 'eq.' + pmoUid(), status: 'in.(returned,approved,rejected)', select: 'id,status,decided_at' })));
  (back || []).filter(r => r.decided_at && Date.now() - Date.parse(r.decided_at) < 7 * 864e5).forEach(r => add(r.status === 'returned' ? 'أُعيد طلب مشروعك للاستكمال' : r.status === 'approved' ? 'اعتُمد طلب مشروعك' : 'رُفض طلب مشروعك', '#/projreq', { at: r.decided_at }));
}
// self-service: a request anyone files, and the person's issues / charters
function pmoNavEmp(it) { if (modOn('proj')) it.push({ h: '#/projreq', t: 'طلبات المشاريع' }, { h: '#/mypmo', t: 'مهامي في المشاريع', pill: NAVC.wtask }); }
