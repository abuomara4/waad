/* ===== HR batch three (0162): salary review, 9-box, career paths, e-learning, leave provision, overtime budget, trip booking options ===== */
const RV_ST = { open: ['مفتوحة للاقتراحات', 'wait'], approved: ['معتمدة', 'ok'], applied: ['مطبّقة', 'ok'], cancelled: ['ملغاة', ''] };
const srvBadge = s => `<span class="badge ${(RV_ST[s] || [])[1] || ''}">${esc(tr((RV_ST[s] || [s])[0]))}</span>`;
const hrPayView = () => has('owner', 'admin', 'hr', 'finance') || (typeof hrCan === 'function' && hrCan('hr_pay'));

/* ----- 1. annual salary review ----- */
VIEWS['#/salaryreview'] = async (page, arg) => {
  if (!hrPayView()) return rvManager(page);
  if (arg) return rvDetail(page, arg);
  const rows = await db.get('salary_reviews', { company_id: 'eq.' + S.cid, order: 'year.desc,created_at.desc' });
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('مراجعة الرواتب السنوية'))}</h1><div class="muted">${esc(tr('ميزانية الزيادات بنسبة من الرواتب الأساسية، يقترح كل مدير نسبة لفريقه دون أن يرى الرواتب، ثم يعتمدها المالك وتطبّقها الموارد البشرية في تاريخ السريان.'))}</div></div>
    ${has('owner', 'admin', 'hr') ? `<button class="btn pri" id="rvn">+ ${esc(tr('مراجعة جديدة'))}</button>` : ''}</div>
    ${tbl([{ t: 'المراجعة', h: r => `<b data-nt>${esc(r.title)}</b>` }, { t: 'السنة', h: r => `<span class="num">${r.year}</span>` }, { t: 'الميزانية', r: 1, h: r => `<span class="num">${+r.budget_pct}%</span>` },
      { t: 'تاريخ السريان', h: r => fdate(r.effective_on) }, { t: 'الحالة', h: r => srvBadge(r.status) }], rows, { empty: 'لا توجد مراجعات رواتب', onRow: true })}`;
  bindRows(page, rows, r => location.hash = '#/salaryreview/' + r.id);
  if ($('#rvn', page)) $('#rvn', page).onclick = () => { const y = +today().slice(0, 4) + 1;
    modal(tr('مراجعة رواتب جديدة'), `<div class="fg">${field('العنوان', inp('t', tr('مراجعة الرواتب') + ' ' + y, 'required maxlength="120"'), 'wide')}${field('السنة', inp('y', y, 'type="number" min="2020" max="2100" required'))}
      ${field('ميزانية الزيادات (% من الرواتب الأساسية)', inp('b', 5, 'type="number" min="0" max="100" step="0.1" required'))}${field('تاريخ السريان', `<input type="date" name="d" value="${y}-01-01" required>`)}</div>
      <p class="muted small">${esc(tr('يُضاف كل الموظفين على رأس العمل برواتبهم الحالية، ونسبة كل واحد صفر حتى يقترح مديره أو الموارد البشرية.'))}</p>`,
      { onOk: async f => { const id = await db.rpc('review_create', { p_company: S.cid, p_year: +f.y, p_title: f.t, p_budget_pct: +f.b, p_effective: f.d }); location.hash = '#/salaryreview/' + id; } }); };
};
async function rvDetail(page, id) {
  const [rv] = await db.get('salary_reviews', { id: 'eq.' + id }); if (!rv) { page.innerHTML = `<div class="err">${esc(tr('المراجعة غير موجودة'))}</div>`; return; }
  const [lines, sm, em] = await Promise.all([db.get('salary_review_lines', { review_id: 'eq.' + id }), db.rpc('review_summary', { p_review: id }), employeesMap(true)]);
  lines.forEach(l => l._e = em[l.employee_id] || {}); lines.sort((a, b) => String(a._e.full_name || '').localeCompare(String(b._e.full_name || ''), 'ar'));
  const edit = rv.status === 'open' && has('owner', 'admin', 'hr');
  page.innerHTML = `<div class="head"><div><a href="#/salaryreview" class="small">← ${esc(tr('مراجعات الرواتب'))}</a><h1>${esc(uT(rv.title))} ${srvBadge(rv.status)}</h1><div class="muted">${esc(tr('تاريخ السريان'))} <span class="num">${fdate(rv.effective_on)}</span></div></div>
      <div class="row" style="gap:6px">${rv.status === 'open' && has('owner', 'admin') ? `<button class="btn pri" id="rva">${esc(tr('اعتماد المراجعة'))}</button>` : ''}${rv.status === 'approved' && has('owner', 'admin', 'hr') ? `<button class="btn pri" id="rvp">${esc(tr('تطبيق الزيادات'))}</button>` : ''}<button class="btn" id="rvx">${esc(tr('Excel'))}</button><button class="btn" id="rvpr">${esc(tr('طباعة'))}</button></div></div>
    <div class="grid">${[['الرواتب الأساسية الحالية', money(sm.current)], ['بعد الزيادات', money(sm.proposed)], ['الزيادة', money(sm.increase) + ` <span class="small num">(${sm.pct}%)</span>`],
      ['الميزانية', money(sm.budget_amount) + ` <span class="small num">(${+sm.budget_pct}%)</span>`], ['موظفون بزيادة', `<span class="num">${sm.people}</span>`]].map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v">${v}</div></div>`).join('')}</div>
    ${sm.over ? `<div class="note bad">⚠️ ${esc(tr('الزيادات المقترحة تتجاوز الميزانية'))}</div>` : ''}
    <div class="card" id="rvt">${tbl([{ t: 'الموظف', h: l => `<span data-nt>${esc(l._e.full_name || '')}</span><div class="small muted">${esc(uN(l._e.job_title) || '')}</div>` },
      { t: 'الأساسي الحالي', r: 1, h: l => money(l.cur_basic) }, { t: 'النسبة', r: 1, h: l => `<b class="num">${+l.pct}%</b>` }, { t: 'الأساسي الجديد', r: 1, h: l => money(l.new_basic) },
      { t: 'السبب', h: l => `<span class="small" data-nt>${esc(l.reason || '')}</span>` }], lines, { onRow: edit })}</div>
    <p class="muted small">${esc(tr('يرى المدير المباشر فريقه والنسب فقط. الزيادة لا تُطبَّق قبل تاريخ السريان، وتُسجَّل في سجل الرواتب مع السبب، ويُعاد حساب مسير الشهر المفتوح.'))}</p>`;
  if (edit) bindRows($('#rvt', page), lines, l => modal(tr('نسبة الزيادة') + ' · ' + (uT(l._e.full_name) || ''), `<div class="fg">${field('النسبة %', inp('p', +l.pct, 'type="number" min="0" max="100" step="0.1" required'))}${field('السبب', inp('r', l.reason || '', 'maxlength="300"'), 'wide')}</div>
      <p class="small">${esc(tr('الأساسي الحالي'))}: ${money(l.cur_basic)}</p>`, { onOk: async f => { await db.rpc('review_propose', { p_review: id, p_emp: l.employee_id, p_pct: +f.p, p_reason: f.r || null }); route(); } }));
  if ($('#rva', page)) $('#rva', page).onclick = async () => { if (!(await confirmBox(tr('اعتماد المراجعة'), tr('بعد الاعتماد تُقفل النسب ولا يقترح المديرون.')))) return;
    try { await db.rpc('review_approve', { p_review: id }); toast(tr('اعتُمدت المراجعة')); route(); } catch (e) { toast(e.message); } };
  if ($('#rvp', page)) $('#rvp', page).onclick = async () => { if (!(await confirmBox(tr('تطبيق الزيادات'), tr('تُحدَّث الرواتب الأساسية للموظفين ويُسجَّل ذلك في سجل الرواتب.')))) return;
    try { const n = await db.rpc('review_apply', { p_review: id }); toast(tr('طُبّقت الزيادات') + ' (' + n + ')'); route(); } catch (e) { toast(e.message); } };
  $('#rvx', page).onclick = () => tablesXlsx($('#rvt', page), rv.title);
  $('#rvpr', page).onclick = () => printBlock($('#rvt', page), rv.title);
}
// a direct manager: proposes a % for each person in his team, never sees salaries
async function rvManager(page) {
  const open = S.emp ? await db.rpc('reviews_open_for_me', { p_company: S.cid }).catch(() => []) : [];
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('مراجعة رواتب فريقي'))}</h1><div class="muted">${esc(tr('اقترح نسبة زيادة لكل موظف في فريقك مع السبب. الرواتب لا تظهر لك، والاعتماد للمالك.'))}</div></div></div>
    ${open.length ? '' : `<div class="note">${esc(tr('لا توجد مراجعة رواتب مفتوحة لفريقك الآن.'))}</div>`}<div id="rvm"></div>`;
  for (const r of open) {
    const team = await db.rpc('review_my_team', { p_review: r.id });
    const box = document.createElement('div'); box.className = 'card';
    box.innerHTML = `<h2>${esc(uT(r.title))} <span class="small muted">${esc(tr('تاريخ السريان'))} <span class="num">${fdate(r.effective_on)}</span></span></h2>
      <div class="tw"><table><thead><tr><th>${esc(tr('الموظف'))}</th><th class="r">${esc(tr('النسبة %'))}</th><th>${esc(tr('السبب'))}</th><th></th></tr></thead><tbody>
      ${team.map(t => `<tr><td data-nt>${esc(t.name)}<div class="small muted">${esc(uN(t.job) || '')}</div></td><td class="r"><input type="number" min="0" max="100" step="0.1" value="${+t.pct}" data-rp="${t.employee_id}" style="width:90px" aria-label="${esc(tr('النسبة %'))}"></td>
        <td><input maxlength="300" value="${esc(t.reason || '')}" data-rr="${t.employee_id}" aria-label="${esc(tr('السبب'))}"></td><td><button class="btn sm pri" data-rs="${t.employee_id}">${esc(tr('حفظ'))}</button></td></tr>`).join('')}</tbody></table></div>`;
    $('#rvm', page).appendChild(box);
    $$('[data-rs]', box).forEach(b => b.onclick = () => busy(b, async () => { const e = b.dataset.rs; try { await db.rpc('review_propose', { p_review: r.id, p_emp: e, p_pct: +$(`[data-rp="${e}"]`, box).value, p_reason: $(`[data-rr="${e}"]`, box).value || null }); toast(tr('تم الحفظ')); } catch (er) { toast(er.message); } }));
  }
}

/* ----- 2. the 9-box grid ----- */
const NB = { '3-3': ['نجم المستقبل', 'جهّزه للترقية والإحلال'], '2-3': ['إمكانات عالية', 'حدّد له تحديات أكبر'], '1-3': ['إمكانات غير مستغلة', 'افهم سبب ضعف الأداء ووجّهه'],
  '3-2': ['أداء عالٍ', 'وسّع مسؤولياته تدريجيا'], '2-2': ['ركيزة أساسية', 'حافظ عليه وطوّره'], '1-2': ['أداء غير ثابت', 'خطة تحسين ومتابعة'],
  '3-1': ['محترف موثوق', 'قدّره واستفد من خبرته'], '2-1': ['مساهم ثابت', 'حافظ على أدائه'], '1-1': ['يحتاج مراجعة', 'خطة تحسين أداء واضحة'] };
const GP_ST = { approved: ['اعتمدتها الموارد البشرية', 'ok'], adjusted: ['عدّلتها الموارد البشرية', 'info'], rejected: ['رفضتها الموارد البشرية', 'bad'] };
// 0315 bell: HR sees the managers' proposals waiting; a manager sees HR's decision on his proposals for two weeks
async function gridNotifs(add, safe) {
  if (isHR() || has('owner', 'admin')) { const w = await safe(db.get('talent_grid_props', { company_id: 'eq.' + S.cid, status: 'eq.pending', select: 'id,employee_id,period', order: 'period.desc' }));
    const l = (w || []).filter(x => x.employee_id !== S.emp); if (l.length) add(l.length + ' ' + tr('اقتراحات مصفوفة المواهب بانتظار اعتمادك'), '#/ninebox?y=' + l[0].period, { hot: 1 }); return; }
  if (!S.emp || !isMgr()) return;
  const d = await safe(db.get('talent_grid_props', { company_id: 'eq.' + S.cid, proposed_by: 'eq.' + S.session.user.id, status: 'neq.pending', decided_at: 'gte.' + new Date(Date.now() - 14 * 864e5).toISOString(), select: 'status,period,decided_at' }));
  (d || []).forEach(x => add(tr('مصفوفة المواهب') + ' ' + x.period + ': ' + tr((GP_ST[x.status] || ['تم البت'])[0]), '#/ninebox?y=' + x.period, { at: x.decided_at, ok: x.status !== 'rejected' }));
}
VIEWS['#/ninebox'] = async (page, arg, q) => {
  const hr = isHR() || has('owner', 'admin');
  if (!hr && !isMgr() && !S.emp) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const per = (q && q.get('y')) || today().slice(0, 4);
  const [rows, em, props] = await Promise.all([db.get('talent_grid', { company_id: 'eq.' + S.cid, period: 'eq.' + per }), employeesMap(true),
    db.get('talent_grid_props', { company_id: 'eq.' + S.cid, period: 'eq.' + per, order: 'proposed_at.desc' }).catch(() => [])]);   // 0315: a manager's placement waits for HR
  const emps = Object.values(em).filter(e => (!e.end_date || e.end_date >= today()) && (hr || (e.manager_id === S.emp && e.id !== S.emp)));
  const at = {}; rows.forEach(r => at[r.employee_id] = r);
  const pend = {}, last = {}; props.forEach(x => { if (x.status === 'pending') pend[x.employee_id] = x; else if (!last[x.employee_id]) last[x.employee_id] = x; });
  const boxName = (p, o) => esc(tr(NB[p + '-' + o][0]));
  const waitList = hr ? props.filter(x => x.status === 'pending' && x.employee_id !== S.emp) : [];
  const cell = (p, o) => { const k = p + '-' + o, ins = rows.filter(r => r.performance === p && r.potential === o);
    return `<div class="nbc nb${k}"><div class="small"><b>${esc(tr(NB[k][0]))}</b> <span class="num muted">(${ins.length})</span></div><div class="small muted">${esc(tr(NB[k][1]))}</div>
      <div style="margin-top:6px">${ins.map(r => `<span class="badge" data-nt>${esc((em[r.employee_id] || {}).full_name || '')}</span>`).join(' ')}</div></div>`; };
  page.innerHTML = `<style>.nbg{display:grid;grid-template-columns:28px repeat(3,1fr);gap:6px}.nbc{border:1px solid var(--line);border-radius:12px;padding:10px;min-height:96px;background:var(--card)}
      .nb3-3,.nb2-3,.nb3-2{background:color-mix(in srgb,var(--ok,#2e7d32) 10%,var(--card))}.nb1-1,.nb1-2{background:color-mix(in srgb,var(--bad,#c62828) 8%,var(--card))}.nbax{writing-mode:vertical-rl;transform:rotate(180deg);text-align:center;font-size:12px;color:var(--muted)}
      @media(max-width:640px){.nbg{grid-template-columns:1fr}.nbax{display:none}}</style>
    <div class="head"><div><h1>${esc(tr('مصفوفة المواهب (9-Box)'))}</h1><div class="muted">${esc(tr('الأداء (أفقيا) مقابل الإمكانات (رأسيا) لكل موظف. سرية: تراها الموارد البشرية والمدير المباشر فقط.'))}</div></div>
      <form id="nbf" class="row" style="gap:6px"><input type="number" name="y" min="2020" max="2100" value="${esc(per)}" style="width:100px" aria-label="${esc(tr('السنة'))}"><button class="btn">${esc(tr('عرض'))}</button></form></div>
    <div class="card"><div class="nbg">${[3, 2, 1].map(o => `<div class="nbax">${esc(tr(['', 'إمكانات منخفضة', 'إمكانات متوسطة', 'إمكانات عالية'][o]))}</div>${[1, 2, 3].map(p => cell(p, o)).join('')}`).join('')}
      <div></div>${['أداء منخفض', 'أداء متوسط', 'أداء عالٍ'].map(t => `<div class="c small muted">${esc(tr(t))}</div>`).join('')}</div></div>
    ${waitList.length ? `<div class="card" id="nbw"><h2>${esc(tr('اقتراحات المديرين بانتظار اعتمادك'))} <span class="badge wait num">${waitList.length}</span></h2><p class="muted small" style="margin-top:0">${esc(tr('يقترح المدير المباشر مربع كل موظف في فريقه، ولا يدخل المصفوفة حتى تعتمده الموارد البشرية كما هو أو بعد تعديله.'))}</p>
      ${tbl([{ t: 'الموظف', h: x => `<span data-nt>${esc((em[x.employee_id] || {}).full_name || '')}</span>` }, { t: 'المقترح', h: x => boxName(x.performance, x.potential) },
        { t: 'الحالي', h: x => at[x.employee_id] ? boxName(at[x.employee_id].performance, at[x.employee_id].potential) : '<span class="muted">—</span>' },
        { t: 'ملاحظة المدير', h: x => `<span class="small" data-nt>${esc(x.note || '')}</span>` },
        { t: '', h: x => `<span class="row" style="gap:4px;flex-wrap:wrap"><button type="button" class="btn sm pri" data-gpa="${x.id}">${esc(tr('اعتماد'))}</button><button type="button" class="btn sm" data-gpe="${x.id}">${esc(tr('تعديل واعتماد'))}</button><button type="button" class="btn sm" data-gpr="${x.id}">${esc(tr('رفض'))}</button></span>` }], waitList)}</div>` : ''}
    <div class="card" id="nbe"><h2>${esc(tr('الموظفون'))}</h2>${tbl([{ t: 'الموظف', h: e => `<span data-nt>${esc(e.full_name)}</span><div class="small muted">${esc(uN(e.job_title) || '')}</div>` },
      { t: 'المربع', h: e => (at[e.id] ? boxName(at[e.id].performance, at[e.id].potential) : '<span class="muted">—</span>')
          + (pend[e.id] ? `<div class="small"><span class="badge wait">${esc(tr('بانتظار اعتماد الموارد البشرية'))}</span> ${esc(tr('المقترح'))}: ${boxName(pend[e.id].performance, pend[e.id].potential)}</div>`
            : !hr && last[e.id] && GP_ST[last[e.id].status] ? `<div class="small"><span class="badge ${GP_ST[last[e.id].status][1]}">${esc(tr(GP_ST[last[e.id].status][0]))}</span>${last[e.id].decision_note ? ` <span data-nt>${esc(last[e.id].decision_note)}</span>` : ''}</div>` : '') },
      { t: 'ملاحظة', h: e => `<span class="small" data-nt>${esc((at[e.id] || {}).note || '')}</span>` }], emps, { onRow: true, empty: 'لا يوجد موظفون' })}</div>`;
  $('#nbf', page).onsubmit = ev => { ev.preventDefault(); location.hash = '#/ninebox?y=' + formData(ev.target).y; };
  const lv = (n, v) => `<select name="${n}">${[[1, 'منخفض'], [2, 'متوسط'], [3, 'عالٍ']].map(([k, t]) => opt(k, tr(t), v || 2)).join('')}</select>`;
  // HR's decision on a manager's proposal: as proposed, adjusted, or rejected with a reason the manager sees
  const gp = id => props.find(x => x.id === id), decide = async (x, ok, f) => { const st = await db.rpc('grid_decide', { p_id: x.id, p_ok: ok, p_perf: f && f.p ? +f.p : null, p_pot: f && f.o ? +f.o : null, p_note: (f && f.n) || null });
    toast(tr(GP_ST[st] ? GP_ST[st][0] : 'تم الحفظ')); route(); };
  $$('[data-gpa]', page).forEach(b => b.onclick = () => busy(b, async () => { try { await decide(gp(b.dataset.gpa), true); } catch (er) { toast(er.message); } }));
  $$('[data-gpe]', page).forEach(b => b.onclick = () => { const x = gp(b.dataset.gpe);
    modal(tr('تعديل واعتماد') + ' · ' + (uT((em[x.employee_id] || {}).full_name) || ''), `<div class="fg">${field('الأداء', lv('p', x.performance))}${field('الإمكانات', lv('o', x.potential))}${field('ملاحظة', inp('n', x.note || '', 'maxlength="500"'), 'wide')}</div>`,
      { onOk: f => decide(x, true, f) }); });
  $$('[data-gpr]', page).forEach(b => b.onclick = () => { const x = gp(b.dataset.gpr);
    modal(tr('رفض الاقتراح') + ' · ' + (uT((em[x.employee_id] || {}).full_name) || ''), `<div class="fg">${field('السبب (يراه المدير)', inp('n', '', 'maxlength="500"'), 'wide')}</div>`, { ok: 'رفض', onOk: f => decide(x, false, f) }); });
  bindRows($('#nbe', page), emps, e => { const r = pend[e.id] || at[e.id] || {};
    modal(tr('تحديد المربع') + ' · ' + uT(e.full_name), `<div class="fg">${field('الأداء', lv('p', r.performance))}${field('الإمكانات', lv('o', r.potential))}${field('ملاحظة', inp('n', r.note || '', 'maxlength="500"'), 'wide')}</div>
      ${hr ? '' : `<p class="muted small">${esc(tr('يصل اقتراحك للموارد البشرية، ولا يدخل المصفوفة حتى تعتمده.'))}</p>`}`,
      { onOk: async f => { await db.rpc('grid_set', { p_company: S.cid, p_emp: e.id, p_period: per, p_perf: +f.p, p_pot: +f.o, p_note: f.n || null }); if (!hr) toast(tr('أُرسل للموارد البشرية للاعتماد')); route(); } }); });
};

/* ----- 3. career paths ----- */
VIEWS['#/careerpaths'] = async page => {
  const hr = isHR() || has('owner', 'admin');
  const [ps, jds] = await Promise.all([db.get('career_paths', { company_id: 'eq.' + S.cid }), db.get('job_descriptions', { company_id: 'eq.' + S.cid, order: 'title', select: 'id,title' })]);
  const jt = {}; jds.forEach(j => jt[j.id] = j.title); const mine = (S.myEmp || {}).jd_id;
  ps.sort((a, b) => String(jt[a.from_jd] || '').localeCompare(String(jt[b.from_jd] || ''), 'ar'));
  const next = id => ps.filter(p => p.from_jd === id), chain = id => { const out = [], seen = new Set([id]); let cur = next(id); while (cur.length && out.length < 6) { const p = cur[0]; if (seen.has(p.to_jd)) break; seen.add(p.to_jd); out.push(p); cur = next(p.to_jd); } return out; };
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('المسارات الوظيفية'))}</h1><div class="muted">${esc(tr('من كل وظيفة إلى الوظيفة التالية: سنوات الخبرة والمتطلبات. يراها كل موظف ليعرف طريقه في المنشأة.'))}</div></div>${hr ? `<button class="btn pri" id="cpn">+ ${esc(tr('مسار'))}</button>` : ''}</div>
    ${mine ? `<div class="card"><h2>${esc(tr('مساري'))}</h2>${chain(mine).length ? `<div class="row" style="gap:6px;flex-wrap:wrap"><span class="badge ok">${esc(jt[mine] || '')}</span>${chain(mine).map(p => `<span>←</span><span class="badge">${esc(jt[p.to_jd] || '')} <span class="numt small">${+p.min_years} ${esc(tr('سنوات'))}</span></span>`).join('')}</div>` : `<p class="muted">${esc(tr('لا يوجد مسار مسجّل لوظيفتك بعد'))}</p>`}</div>` : ''}
    ${jds.length || !hr ? '' : `<div class="note">${esc(tr('أضف الأوصاف الوظيفية أولا من «مكتبة الوصف الوظيفي»'))}</div>`}
    ${tbl([{ t: 'من وظيفة', h: p => `<b>${esc(jt[p.from_jd] || '')}</b>` }, { t: 'إلى', h: p => esc(jt[p.to_jd] || '') }, { t: 'سنوات الخبرة', r: 1, h: p => `<span class="num">${+p.min_years}</span>` },
      { t: 'المتطلبات', h: p => `<span class="small" data-nt>${esc(p.requirements || '')}</span>` }, ...(hr ? [{ t: '', h: p => `<button class="btn sm danger" data-cpd="${p.id}">${esc(tr('حذف'))}</button>` }] : [])], ps, { empty: 'لا توجد مسارات وظيفية' })}`;
  if ($('#cpn', page)) $('#cpn', page).onclick = () => { if (jds.length < 2) return toast(tr('أضف الأوصاف الوظيفية أولا من «مكتبة الوصف الوظيفي»'));
    const js = n => `<select name="${n}" required>${jds.map(j => opt(j.id, uT(j.title))).join('')}</select>`;
    modal(tr('مسار وظيفي'), `<div class="fg">${field('من وظيفة', js('f'))}${field('إلى وظيفة', js('t'))}${field('سنوات الخبرة', inp('y', 2, 'type="number" min="0" max="40" step="0.5"'))}${field('المتطلبات', '<textarea name="r" rows="3" maxlength="1000"></textarea>', 'wide')}</div>`,
      { onOk: async f => { if (f.f === f.t) throw new Error(tr('اختر وظيفتين مختلفتين')); await db.ins('career_paths', [{ company_id: S.cid, from_jd: f.f, to_jd: f.t, min_years: +f.y || 0, requirements: f.r || null }]); route(); } }); };
  $$('[data-cpd]', page).forEach(b => b.onclick = async () => { if (await confirmBox(tr('حذف'), tr('حذف هذا المسار؟'))) { await db.del('career_paths', { id: 'eq.' + b.dataset.cpd }); route(); } });
};

/* ----- 4. e-learning ----- */
const crsCan = () => isHR() || has('owner', 'admin') || (typeof hrCan === 'function' && hrCan('hr_train'));
VIEWS['#/courses'] = async (page, arg) => {
  if (!crsCan()) return VIEWS['#/mycourses'](page, arg);
  const [cs, asg, att, em] = await Promise.all([db.get('courses', { company_id: 'eq.' + S.cid, order: 'created_at.desc' }), db.get('course_assignments', { company_id: 'eq.' + S.cid }), db.get('course_attempts', { company_id: 'eq.' + S.cid, order: 'taken_at.desc' }), employeesMap(true)]);
  const passed = (c, e) => att.some(a => a.course_id === c && a.employee_id === e && a.passed);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('التعلّم الإلكتروني'))}</h1><div class="muted">${esc(tr('دورة داخلية: درس مكتوب أو رابط فيديو، ثم اختبار تُصحَّح إجاباته على الخادم، وشهادة لمن ينجح.'))}</div></div><button class="btn pri" id="crn">+ ${esc(tr('دورة'))}</button></div>
    ${tbl([{ t: 'الدورة', h: c => `<b data-nt>${esc(c.title)}</b>${c.active ? '' : ` <span class="badge">${esc(tr('موقوفة'))}</span>`}` }, { t: 'درجة النجاح', r: 1, h: c => `<span class="num">${c.pass_pct}%</span>` },
      { t: 'المكلّفون', r: 1, h: c => `<span class="num">${asg.filter(a => a.course_id === c.id).length}</span>` }, { t: 'اجتازوا', r: 1, h: c => `<span class="num">${asg.filter(a => a.course_id === c.id && passed(c.id, a.employee_id)).length}</span>` },
      { t: '', h: c => `<button class="btn sm" data-crq="${c.id}">${esc(tr('الاختبار'))}</button> <button class="btn sm" data-cra="${c.id}">${esc(tr('تكليف'))}</button> <button class="btn sm" data-crr="${c.id}">${esc(tr('النتائج'))}</button>` }], cs, { empty: 'لا توجد دورات', onRow: true })}
    <p><a href="#/mycourses">${esc(tr('دوراتي'))}</a></p>`;
  const form = c => modal(c ? tr('تعديل الدورة') : tr('دورة جديدة'), `<div class="fg">${field('العنوان', inp('t', c && c.title, 'required maxlength="150"'), 'wide')}${field('رابط الفيديو أو المادة (https)', inp('l', c && c.link, 'dir="ltr" type="url" placeholder="https://"'), 'wide')}
      ${field('الدرس', `<textarea name="s" rows="8" maxlength="20000">${esc((c && c.lesson) || '')}</textarea>`, 'wide')}${field('درجة النجاح %', inp('p', c ? c.pass_pct : 80, 'type="number" min="1" max="100"'))}
      <label class="row small" style="gap:6px"><input type="checkbox" name="a" style="width:auto" ${!c || c.active ? 'checked' : ''}> ${esc(tr('مفعّلة'))}</label></div>`, { wide: true,
    onOk: async f => { if (f.l && !/^https:\/\//.test(f.l)) throw new Error(tr('الرابط يبدأ بـ https://')); await db.rpc('course_save', { p_company: S.cid, p_id: c ? c.id : null, p_title: f.t, p_lesson: f.s || null, p_link: f.l || null, p_pass: +f.p || 80, p_active: !!f.a }); route(); } });
  $('#crn', page).onclick = () => form(null); bindRows(page, cs, c => form(c));
  const stop = b => b.addEventListener('click', e => e.stopPropagation());
  $$('[data-crq]', page).forEach(b => { stop(b); b.onclick = async () => { const qs0 = await db.rpc('course_quiz_get', { p_course: b.dataset.crq });
    const qrow = (x, i, key) => `<div class="card" data-q style="padding:10px"><div class="row" style="justify-content:space-between"><b class="small">${esc(tr('سؤال'))} <span class="num">${i + 1}</span></b><button type="button" class="btn sm" data-qx>×</button></div>
      ${field('السؤال', `<input data-qq maxlength="500" value="${esc(x.q || '')}">`)}<div class="small muted">${esc(tr('الخيارات: سطر لكل خيار، واختر الصحيح'))}</div>
      ${[0, 1, 2, 3].map(k => `<div class="row" style="gap:6px;margin-top:4px"><input type="radio" name="qa${key}" value="${k}" style="width:auto" ${x.answer === k ? 'checked' : ''} aria-label="${esc(tr('الإجابة الصحيحة'))}"><input data-qo="${k}" maxlength="200" value="${esc((x.options || [])[k] || '')}"></div>`).join('')}</div>`;
    const d = modal(tr('أسئلة الاختبار'), `<div id="qz">${(qs0.length ? qs0 : [{}]).map((x, i) => qrow(x, i, i)).join('')}</div><button type="button" class="btn sm" id="qzadd">+ ${esc(tr('سؤال'))}</button>`, { wide: true,
      onOk: async () => { const items = $$('[data-q]', d).map(c => { const opts = $$('[data-qo]', c).map(i => i.value.trim()), ch = $('input[type=radio]:checked', c), keep = opts.map((o, k) => [o, k]).filter(x => x[0]);
        if (!$('[data-qq]', c).value.trim()) return null; if (keep.length < 2) throw new Error(tr('لكل سؤال خياران على الأقل')); if (!ch || !opts[+ch.value]) throw new Error(tr('حدد الإجابة الصحيحة لكل سؤال'));
        return { q: $('[data-qq]', c).value.trim(), options: keep.map(x => x[0]), answer: keep.findIndex(x => x[1] === +ch.value) }; }).filter(Boolean);
        const n = await db.rpc('course_quiz_set', { p_course: b.dataset.crq, p_items: items }); toast(tr('حُفظت الأسئلة') + ' (' + n + ')'); } });
    // each question's answer group keeps its own name for good (security review WAD-42: after deleting a question, the next one added
    // reused a remaining question's name and the two shared one correct answer)
    let qkey = Math.max(qs0.length, 1);
    $('#qzadd', d).onclick = () => { const n = $$('[data-q]', d).length; $('#qz', d).insertAdjacentHTML('beforeend', qrow({}, n, qkey++)); };
    $('#qz', d).addEventListener('click', e => { if (e.target.matches('[data-qx]')) e.target.closest('[data-q]').remove(); }); }; });
  $$('[data-cra]', page).forEach(b => { stop(b); b.onclick = () => { const live = Object.values(em).filter(e => !e.end_date || e.end_date >= today());
    const d = modal(tr('تكليف الموظفين'), `${field('آخر موعد', `<input type="date" name="due" value="">`)}<label class="row small" style="gap:6px"><input type="checkbox" id="crall" style="width:auto"> ${esc(tr('كل الموظفين'))}</label>
      <div style="max-height:300px;overflow:auto;margin-top:6px">${live.map(e => `<label class="row small" style="gap:6px"><input type="checkbox" data-ce="${e.id}" style="width:auto"> <span data-nt>${esc(e.full_name)}</span></label>`).join('')}</div>`,
      { onOk: async f => { const ids = $$('[data-ce]:checked', d).map(i => i.dataset.ce); if (!$('#crall', d).checked && !ids.length) throw new Error(tr('اختر الموظفين'));
        const n = await db.rpc('course_assign', { p_course: b.dataset.cra, p_emps: $('#crall', d).checked ? [] : ids, p_due: f.due || null }); toast(tr('كُلّف') + ' ' + n); route(); } });
    $('#crall', d).onchange = e => $$('[data-ce]', d).forEach(i => i.checked = e.target.checked); }; });
  $$('[data-crr]', page).forEach(b => { stop(b); b.onclick = () => { const c = cs.find(x => x.id === b.dataset.crr), a = asg.filter(x => x.course_id === c.id);
    modal(tr('النتائج') + ' · ' + uT(c.title), tbl([{ t: 'الموظف', h: x => `<span data-nt>${esc((em[x.employee_id] || {}).full_name || '')}</span>` }, { t: 'آخر موعد', h: x => x.due_on ? fdate(x.due_on) : '—' },
      { t: 'أفضل نتيجة', r: 1, h: x => { const t = att.filter(y => y.course_id === c.id && y.employee_id === x.employee_id).sort((p, q) => q.score / q.total - p.score / p.total)[0]; return t ? `<span class="num">${t.score}/${t.total}</span>` : '—'; } },
      { t: 'الحالة', h: x => passed(c.id, x.employee_id) ? `<span class="badge ok">${esc(tr('اجتاز'))}</span>` : x.due_on && x.due_on < today() ? `<span class="badge bad">${esc(tr('متأخر'))}</span>` : `<span class="badge wait">${esc(tr('لم يجتز بعد'))}</span>` }], a, { empty: 'لم يُكلَّف أحد' }), { ok: 'إغلاق' }); }; });
};
VIEWS['#/mycourses'] = async (page, arg) => {
  if (!S.emp) { page.innerHTML = noEmpNote(); return; }
  const [asg, cs, att] = await Promise.all([db.get('course_assignments', { employee_id: 'eq.' + S.emp }), db.get('courses', { company_id: 'eq.' + S.cid, active: 'is.true' }), db.get('course_attempts', { employee_id: 'eq.' + S.emp, order: 'taken_at.desc' })]);
  const mine = cs.filter(c => asg.some(a => a.course_id === c.id)), ok = id => att.find(a => a.course_id === id && a.passed);
  if (arg) { const c = cs.find(x => x.id === arg); if (!c) { page.innerHTML = `<div class="err">${esc(tr('الدورة غير موجودة'))}</div>`; return; } return crsTake(page, c, ok(c.id)); }
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('دوراتي'))}</h1><div class="muted">${esc(tr('الدورات المطلوبة منك: اقرأ الدرس ثم أجب عن الاختبار.'))}</div></div></div>
    ${tbl([{ t: 'الدورة', h: c => `<b data-nt>${esc(c.title)}</b>` }, { t: 'آخر موعد', h: c => { const a = asg.find(x => x.course_id === c.id); return a && a.due_on ? fdate(a.due_on) : '—'; } },
      { t: 'الحالة', h: c => ok(c.id) ? `<span class="badge ok">${esc(tr('اجتزت'))}</span>` : `<span class="badge wait">${esc(tr('مطلوبة'))}</span>` }], mine, { empty: 'لا توجد دورات مطلوبة منك', onRow: true })}`;
  bindRows(page, mine, c => location.hash = '#/mycourses/' + c.id);
};
async function crsTake(page, c, pass) {
  const qs0 = await db.get('course_questions', { course_id: 'eq.' + c.id, order: 'sort' });
  page.innerHTML = `<div class="head"><div><a href="#/mycourses" class="small">← ${esc(tr('دوراتي'))}</a><h1 data-nt>${esc(c.title)}</h1></div>${pass ? `<button class="btn pri" id="crc">${esc(tr('طباعة الشهادة'))}</button>` : ''}</div>
    ${c.link ? `<div class="card"><a class="btn" href="${esc(c.link)}" target="_blank" rel="noopener noreferrer">${esc(tr('فتح المادة'))} ↗</a></div>` : ''}
    ${c.lesson ? `<div class="card" data-nt style="white-space:pre-wrap;line-height:1.9">${esc(c.lesson)}</div>` : ''}
    ${qs0.length ? `<form class="card" id="crf"><h2>${esc(tr('الاختبار'))} <span class="small muted">${esc(tr('درجة النجاح'))} <span class="num">${c.pass_pct}%</span></span></h2>
      ${qs0.map((x, i) => `<fieldset style="border:0;padding:0;margin:0 0 12px"><legend><b class="num">${i + 1}.</b> <span data-nt>${esc(x.q)}</span></legend>${x.options.map((o, k) => `<label class="row small" style="gap:6px;margin-top:4px"><input type="radio" name="${x.id}" value="${k}" style="width:auto"> <span data-nt>${esc(o)}</span></label>`).join('')}</fieldset>`).join('')}
      <button class="btn pri">${esc(tr('تسليم الإجابات'))}</button><div id="crv" style="margin-top:10px"></div></form>` : ''}`;
  if ($('#crf', page)) $('#crf', page).onsubmit = ev => { ev.preventDefault(); const ans = {}; $$('input[type=radio]:checked', ev.target).forEach(i => ans[i.name] = +i.value);
    busy($('button', ev.target), async () => { try { const r = await db.rpc('course_submit', { p_course: c.id, p_answers: ans });
      $('#crv', page).innerHTML = `<div class="note ${r.passed ? 'ok' : 'bad'}">${esc(tr(r.passed ? 'اجتزت الاختبار' : 'لم تجتز، راجع الدرس وأعد المحاولة'))} · <b class="num">${r.score}/${r.total}</b></div>`;
      if (r.passed) setTimeout(route, 900); } catch (e) { toast(e.message); } }); };
  if ($('#crc', page)) $('#crc', page).onclick = () => { const n = document.createElement('div'), me = S.myEmp || {};
    n.innerHTML = `<div style="text-align:center;padding:18mm 8mm;border:3px double #C9B27B;border-radius:12px"><h1 style="margin:0 0 8mm">${esc(tr('شهادة إتمام'))}</h1><p>${esc(tr('تشهد المنشأة بأن'))}</p>
      <h2 data-nt>${esc(me.full_name || '')}</h2><p>${esc(tr('أتمّ الدورة'))}</p><h2 data-nt>${esc(c.title)}</h2><p>${esc(tr('بنتيجة'))} <b class="num">${pass.score}/${pass.total}</b> · ${esc(tr('بتاريخ'))} <span class="num">${fdate(pass.taken_at)}</span></p>
      <div class="row" style="justify-content:space-around;margin-top:16mm">${['الموارد البشرية', 'الختم'].map(t => `<div style="min-width:50mm"><div>${esc(tr(t))}</div><div style="border-bottom:1px dotted #777;height:12mm"></div></div>`).join('')}</div></div>`;
    printBlock(n, tr('شهادة إتمام')); };
}

/* ----- 5. leave provision ----- */
VIEWS['#/leaveprov'] = async (page, arg, q) => {
  if (!can('je')) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const me = new Date(); me.setDate(0); const d = (q && q.get('d')) || me.toISOString().slice(0, 10);
  const p = await db.rpc('leave_provision_preview', { p_company: S.cid, p_as_of: d });
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('مخصص الإجازات السنوية'))}</h1><div class="muted">${esc(tr('رصيد الإجازة غير المستخدم لكل موظف × أجره اليومي (الأساسي + السكن + النقل ÷ 30)، ويُقيَّد الفرق عن المسجّل شهريا: مدين 5215 / دائن 2510.'))}</div></div>
      <form id="lpf" class="row" style="gap:6px"><input type="date" name="d" value="${d}" max="${today()}" aria-label="${esc(tr('حتى تاريخ'))}"><button class="btn">${esc(tr('عرض'))}</button></form></div>
    <div class="grid">${[['المخصص المطلوب', p.total], ['المسجّل في الدفاتر', p.booked], ['قيد التسوية', p.adjust]].map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v">${money(v)}</div></div>`).join('')}</div>
    <div class="row" style="margin:8px 0"><button class="btn pri" id="lpg" ${Math.abs(p.adjust) < 0.01 ? 'disabled' : ''}>${esc(tr('ترحيل قيد التسوية'))}</button></div>
    <div class="card" id="lpt">${tbl([{ t: 'الموظف', h: r => `<span data-nt>${esc(r.name)}</span>` }, { t: 'الرصيد (أيام)', r: 1, h: r => `<span class="num">${+r.days}</span>` }, { t: 'الأجر اليومي', r: 1, h: r => money(r.daily) }, { t: 'المخصص', r: 1, h: r => money(r.amount) }], p.rows, { empty: 'لا يوجد موظفون' })}</div>
    <p class="muted small">${esc(tr('الأجر الذي تُصرف عليه الإجازة يحدده عقد العمل ولائحة المنشأة؛ عدّل المكوّنات إن كان أجر الإجازة عندكم يختلف.'))}</p>`;
  $('#lpf', page).onsubmit = ev => { ev.preventDefault(); location.hash = '#/leaveprov?d=' + formData(ev.target).d; };
  $('#lpg', page).onclick = () => busy($('#lpg', page), async () => { try { await db.rpc('leave_provision_post', { p_company: S.cid, p_as_of: d }); toast(tr('رُحّل القيد')); route(); } catch (e) { toast(e.message); } });
};

/* ----- 6. overtime budget ----- */
VIEWS['#/otbudget'] = async (page, arg, q) => {
  const edit = has('owner', 'admin', 'hr');
  if (!edit && !has('finance', 'manager') && !(typeof hrCan === 'function' && hrCan('hr_att'))) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const m = (q && q.get('m')) || today().slice(0, 7);
  const [st, deps] = await Promise.all([db.rpc('ot_budget_status', { p_company: S.cid, p_month: m + '-01' }), db.get('departments', { company_id: 'eq.' + S.cid, order: 'name' })]);
  const bar = r => { const p = r.budget > 0 ? Math.min(100, Math.round(r.used / r.budget * 100)) : 0, w = r.budget > 0 ? Math.min(100, Math.round((+r.used + +r.pending) / r.budget * 100)) : 0;
    return `<div style="height:8px;background:var(--line);border-radius:4px;overflow:hidden;position:relative;min-width:120px"><div style="position:absolute;inset:0 auto 0 0;width:${w}%;background:color-mix(in srgb,var(--warn,#f9a825) 60%,transparent)"></div><div style="position:absolute;inset:0 auto 0 0;width:${p}%;background:${+r.used > +r.budget ? 'var(--bad)' : 'var(--brand-blue,#217FE1)'}"></div></div>`; };
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('ميزانية العمل الإضافي'))}</h1><div class="muted">${esc(tr('ساعات إضافية مسموحة لكل قسم في الشهر، مقابل المسجّل في الحضور والطلبات المنتظرة.'))}</div></div>
      <div class="row" style="gap:6px"><form id="obf" class="row" style="gap:6px"><input type="month" name="m" value="${m}" aria-label="${esc(tr('الشهر'))}"><button class="btn">${esc(tr('عرض'))}</button></form>${edit ? `<button class="btn pri" id="obn">+ ${esc(tr('ميزانية'))}</button>` : ''}</div></div>
    ${tbl([{ t: 'القسم', h: r => esc(tr(r.department)) }, { t: 'الميزانية (ساعة)', r: 1, h: r => `<span class="num">${+r.budget}</span>` }, { t: 'المستخدم', r: 1, h: r => `<b class="num ${+r.used > +r.budget ? 'bad' : ''}">${+r.used}</b>` },
      { t: 'طلبات منتظرة', r: 1, h: r => `<span class="num">${+r.pending}</span>` }, { t: 'المتبقي', r: 1, h: r => `<span class="num">${r2(r.budget - r.used)}</span>` }, { t: '', h: bar }], st, { empty: 'لا توجد ميزانية لهذا الشهر', onRow: edit })}
    <p class="muted small">${esc(tr('العمل الإضافي يُحسب بأجر الساعة مضافا إليه 50% من الأجر الأساسي (المادة 107)، وحدّه السنوي 720 ساعة.'))}</p>`;
  $('#obf', page).onsubmit = ev => { ev.preventDefault(); location.hash = '#/otbudget?m=' + formData(ev.target).m; };
  const form = r => modal(tr('ميزانية العمل الإضافي'), `<div class="fg">${field('القسم', `<select name="d"><option value="">${esc(tr('كل المنشأة'))}</option>${deps.map(x => opt(x.id, uN(x.name), r ? r.department_id || '' : '')).join('')}</select>`)}
      ${field('الشهر', `<input type="month" name="m" value="${m}">`)}${field('الساعات (0 = حذف)', inp('h', r ? +r.budget : '', 'type="number" min="0" step="0.5" required'))}</div>`,
    { onOk: async f => { await db.rpc('ot_budget_set', { p_company: S.cid, p_dept: f.d || null, p_month: f.m + '-01', p_hours: +f.h }); route(); } });
  if (edit) { $('#obn', page).onclick = () => form(null); bindRows(page, st, r => form(r)); }
};

/* ----- 7. business trip booking options (shown inside the trip request) ----- */
const TRO_K = { flight: 'طيران', hotel: 'فندق', car: 'سيارة', other: 'أخرى' };
async function tripOptsBox(r) {
  if (r.kind !== 'trip') return '';
  const os = await db.get('trip_options', { request_id: 'eq.' + r.id, order: 'kind,price' }).catch(() => []);
  const mine = r.employee_id === S.emp, choose = has('owner', 'admin', 'hr', 'finance') || can('je'), add = (mine || choose) && ['pending', 'approved'].includes(r.status);
  const chosen = os.filter(o => o.chosen).reduce((a, o) => a + +o.price, 0);
  return `<div class="card" id="trob" style="margin:10px 0;padding:10px 12px"><b class="small">${esc(tr('خيارات الحجز'))}</b> <span class="muted small">${esc(tr('عروض الطيران والفندق والسيارة، ويختار المعتمد واحدا من كل نوع.'))}</span>
    ${os.length ? `<div class="tw"><table><tbody>${os.map(o => `<tr><td><span class="badge">${esc(tr(TRO_K[o.kind]))}</span></td><td data-nt>${esc(o.vendor)}<div class="small muted">${esc(uT(o.details) || '')}</div></td><td class="r">${money(o.price)}</td>
      <td>${o.chosen ? `<span class="badge ok">${esc(tr('المختار'))}</span>` : `${choose && add ? `<button type="button" class="btn sm" data-toc="${o.id}">${esc(tr('اختيار'))}</button>` : ''} ${add ? `<button type="button" class="btn sm" data-tod="${o.id}">×</button>` : ''}`}</td></tr>`).join('')}</tbody></table></div>` : `<p class="muted small" style="margin:6px 0">${esc(tr('لا توجد خيارات بعد'))}</p>`}
    ${chosen ? `<div class="small">${esc(tr('مجموع المختار'))}: <b>${money(chosen)}</b></div>` : ''}
    ${add ? `<div class="row" style="gap:6px;margin-top:8px;flex-wrap:wrap"><select id="tok" aria-label="${esc(tr('النوع'))}">${Object.entries(TRO_K).map(([k, t]) => opt(k, tr(t))).join('')}</select><input id="tov" placeholder="${esc(tr('الجهة'))}" maxlength="120" style="width:140px">
      <input id="tot" placeholder="${esc(tr('التفاصيل'))}" maxlength="500" style="width:180px"><input id="top" type="number" min="0" step="0.01" placeholder="${esc(tr('السعر'))}" style="width:100px"><button type="button" class="btn sm pri" id="toa">${esc(tr('إضافة'))}</button></div>` : ''}</div>`;
}
function bindTripOpts(d, r, again) {
  const box = $('#trob', d); if (!box) return;
  const redo = () => { d.close(); again(); };
  if ($('#toa', box)) $('#toa', box).onclick = async () => { try { if (($('#tov', box).value || '').trim().length < 2) throw new Error(tr('اكتب الجهة')); if ($('#top', box).value === '') throw new Error(tr('اكتب السعر'));
    await db.rpc('trip_option_add', { p_request: r.id, p_kind: $('#tok', box).value, p_vendor: $('#tov', box).value, p_details: $('#tot', box).value || null, p_price: +$('#top', box).value }); redo(); } catch (e) { toast(e.message); } };
  $$('[data-toc]', box).forEach(b => b.onclick = async () => { try { await db.rpc('trip_option_choose', { p_id: b.dataset.toc }); redo(); } catch (e) { toast(e.message); } });
  $$('[data-tod]', box).forEach(b => b.onclick = async () => { try { await db.rpc('trip_option_del', { p_id: b.dataset.tod }); redo(); } catch (e) { toast(e.message); } });
}
