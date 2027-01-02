'use strict';
/* ===== Projects (0058, phase one 0123): project file with its own cost center, milestones (WBS weights), Kanban and Gantt,
   timesheets with approval, hours → sales invoice, labor cost from wage + GOSI, materials from stock, profitability. Module: 'proj'. ===== */

const PRJ_STATUS = { active: 'جارٍ', on_hold: 'متوقف مؤقتا', done: 'منتهٍ', cancelled: 'ملغى' };
const PRJ_BILLING = { fixed: 'مقطوعية (سعر ثابت)', hourly: 'زمن ومواد (بالساعة)', claims: 'مستخلصات (مقاولات)', internal: 'داخلي (غير مفوتر)' };
const TASK_STATUS = { todo: 'لم تبدأ', doing: 'جارية', done: 'منجزة' };
const TS_STATUS = { submitted: ['بانتظار الاعتماد', 'wait'], approved: ['معتمدة', 'ok'], rejected: ['مرفوضة', 'bad'] };
const prjOffice = () => has('owner', 'admin') || can('proj');   // runs all projects; otherwise a manager of his own projects (0125)
const prjPeople = async () => { if (isHR() || has('finance')) return employeesMap(true);   // 0371: a project manager got only the people whose files he reads (54 of 500)
   const m = {}; (await db.rpc('project_people', { p_company: S.cid })).forEach(e => m[e.id] = e); return m; };
// 0376: names only, for whoever runs a project without the sales, purchasing or stock files (customer | supplier | item)
const prjNames = kind => db.rpc('proj_names', { p_company: S.cid, p_kind: kind }).catch(() => kind === 'item' ? db.get('items', Object.assign(C(), { type: 'eq.stock', select: 'id,code,name,unit,active', order: 'name' })) : db.get('parties', Object.assign(C(), { kind: 'eq.' + kind, select: 'id,name,active', order: 'name' }))).catch(() => []);
const prjBadge = s => `<span class="badge ${s === 'active' ? 'ok' : s === 'cancelled' ? 'bad' : s === 'on_hold' ? 'wait' : 'info'}">${esc(tr(PRJ_STATUS[s] || s))}</span>`;
const taskBadge = s => `<span class="badge ${s === 'done' ? 'ok' : s === 'doing' ? 'info' : 'wait'}">${esc(tr(TASK_STATUS[s] || s))}</span>`;
const prjPct = v => v == null ? '—' : `<span class="num">${(+v).toFixed(0)}%</span>`;
// actual vs planned progress as two thin bars
const progBar = pg => { const a = n0(pg && pg.actual), p = pg && pg.planned;
  return `<div title="${esc(tr('الفعلي'))} ${a}% · ${esc(tr('المخطط'))} ${p == null ? '—' : p + '%'}" style="min-width:110px"><div style="height:7px;border-radius:4px;background:var(--line3);overflow:hidden"><div style="height:100%;width:${Math.min(a, 100)}%;background:${p != null && a + 10 < p ? 'var(--bad)' : 'var(--ok,#16a34a)'}"></div></div>
    ${p == null ? '' : `<div style="height:3px;border-radius:2px;background:var(--line3);margin-top:2px;overflow:hidden"><div style="height:100%;width:${Math.min(p, 100)}%;background:var(--muted)"></div></div>`}<div class="small muted num">${a}%${p == null ? '' : ' / ' + p + '%'}</div></div>`; };
const prjFlags = (r, p) => { const f = [], a = n0(r.progress && r.progress.actual), pl = r.progress && r.progress.planned;
  if (pl != null && a + 10 < pl) f.push(`<span class="badge bad">${esc(tr('متأخر عن الخطة'))}</span>`);
  const cost = n0(r.cost) + n0(r.unposted_labor);
  if (n0(r.cost_budget) > 0 && cost > n0(r.cost_budget) * Math.max(a, 1) / 100 + 0.01 && a < 100 && cost > 0) f.push(`<span class="badge wait">${esc(tr('التكلفة أسرع من الإنجاز'))}</span>`);
  if (n0(r.cost_budget) > 0 && cost > n0(r.cost_budget)) f.push(`<span class="badge bad">${esc(tr('تجاوز موازنة التكلفة'))}</span>`);
  return f.join(' '); };

VIEWS['#/projects'] = async (page, arg) => {
  if (!prjOffice() && !S.myPM) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  if (arg) return projectView(page, arg);
  const [projs, pnl, em] = await Promise.all([db.get('projects', Object.assign(C(), { order: 'created_at.desc', limit: 500 })), db.rpc('project_pnl', { p_company: S.cid }).catch(() => []), prjPeople()]);
  const rm = {}; pnl.forEach(r => rm[r.project_id] = r);
  const act = projs.filter(p => p.status === 'active'), sum = k => act.reduce((a, p) => a + n0((rm[p.id] || {})[k]), 0);
  const nm = e => e ? ((LANG === 'en' && e.full_name_en) || uT(e.full_name)) : '—';
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('المشاريع'))}</h1><div class="muted small">${esc(tr('ملف كل مشروع ومراحله ومهامه وساعات فريقه وتكلفته وربحيته من الدفاتر'))}</div></div>
      <div class="row"><a class="btn" href="#/portfolio">${esc(tr('محفظة المشاريع'))}</a>${prjOffice() ? `<a class="btn" href="#/resources">${esc(tr('إشغال الفريق'))}</a>` : ''}<a class="btn" href="#/mytime">${esc(tr('ساعات عملي'))}</a>${prjOffice() ? `<button class="btn pri" id="nprj">${esc(tr('مشروع جديد'))}</button>` : ''}</div></div>
    <div class="grid" style="margin-bottom:14px">
      <div class="card kpi"><div class="muted small">${esc(tr('مشاريع جارية'))}</div><div class="v num">${act.length} <span class="small muted">/ ${projs.length}</span></div></div>
      <div class="card kpi"><div class="muted small">${esc(tr('قيمة العقود الجارية'))}</div><div class="v num">${money(sum('contract'))}</div></div>
      <div class="card kpi"><div class="muted small">${esc(tr('المفوتر'))}</div><div class="v num">${money(sum('invoiced'))}</div></div>
      <div class="card kpi"><div class="muted small">${esc(tr('التكلفة الفعلية'))}</div><div class="v num">${money(sum('cost') + sum('unposted_labor'))}</div></div>
      <div class="card kpi"><div class="muted small">${esc(tr('الهامش المتوقع'))}</div><div class="v num ${sum('margin') < 0 ? 'bad' : 'ok'}">${money(sum('margin'))}</div></div></div>
    ${tbl([{ t: 'الرقم', h: p => `<span class="num">${esc(p.no)}</span>` }, { t: 'المشروع', h: p => `<b>${esc(uN(p.name))}</b><div class="small muted">${esc(nm(em[p.manager_id]))}${p.location ? ' · ' + esc(uN(p.location)) : ''}</div>` },
      { t: 'الحالة', h: p => prjBadge(p.status) + ' ' + prjFlags(rm[p.id] || {}, p) }, { t: 'الإنجاز', h: p => progBar((rm[p.id] || {}).progress) },
      { t: 'العقد', r: 1, h: p => money((rm[p.id] || {}).contract) }, { t: 'التكلفة', r: 1, h: p => money(n0((rm[p.id] || {}).cost) + n0((rm[p.id] || {}).unposted_labor)) },
      { t: 'الهامش المتوقع', r: 1, h: p => { const m = (rm[p.id] || {}).margin; return m == null ? '—' : `<span class="num ${n0(m) < 0 ? 'bad' : ''}">${money(m)}</span>`; } }],
      projs, { empty: 'لا توجد مشاريع بعد، ابدأ بمشروع جديد', onRow: true })}`;
  if ($('#nprj', page)) $('#nprj', page).onclick = () => projectForm(null);
  bindRows(page, projs, p => location.hash = '#/projects/' + p.id);
};

async function projectForm(p) {
  const [parties, em, tpls, deps] = await Promise.all([prjNames('customer'), prjPeople(),
    p ? [] : db.get('project_templates', { company_id: 'eq.' + S.cid, select: 'id,name', order: 'name' }).catch(() => []), db.get('departments', Object.assign(C(), { select: 'id,name,name_en', order: 'name' })).catch(() => [])]);
  const v = p || { billing: 'fixed', status: 'active' };
  const emps = Object.values(em).filter(e => !e.end_date || e.end_date >= today() || e.id === v.manager_id).sort((a, b) => String(a.emp_no).localeCompare(String(b.emp_no)));
  modal(p ? tr('تعديل المشروع') : tr('مشروع جديد'), `<div class="fg">
    ${field('اسم المشروع', inp('name', v.name, 'required maxlength="150"'), 'wide')}
    ${field('العميل', `<select name="party_id">${none(v.party_id, tr('— بلا عميل —'))}${parties.filter(x => x.active !== false || x.id === v.party_id).map(x => opt(x.id, uN(x.name), v.party_id)).join('')}</select>`)}
    ${field('نوع العقد', `<select name="billing">${Object.entries(PRJ_BILLING).map(([k, t]) => opt(k, tr(t), v.billing)).join('')}</select>`)}
    ${field('قيمة العقد', inp('contract_value', v.contract_value, 'type="number" step="0.01" min="0"'))}
    ${field('سعر الساعة (للعقد بالساعة)', inp('hourly_rate', v.hourly_rate, 'type="number" step="0.01" min="0"'))}
    ${field('موازنة التكلفة', inp('cost_budget', v.cost_budget, 'type="number" step="0.01" min="0"'))}
    ${field('مدير المشروع', `<select name="manager_id">${none(v.manager_id)}${emps.map(e => opt(e.id, ((LANG === 'en' && e.full_name_en) || uT(e.full_name)) + ' (' + e.emp_no + ')', v.manager_id)).join('')}</select>`)}
    ${field('الموقع', inp('location', v.location, 'maxlength="200"'))}
    ${field('نسبة محتجز الضمان % (للمستخلصات)', inp('retention_pct', v.retention_pct || 0, 'type="number" step="0.01" min="0" max="100"'))}
    ${field('يُحسب المحتجز على', `<select name="retention_base">${opt('excl', tr('قيمة المستخلص قبل الضريبة'), v.retention_base)}${opt('incl', tr('إجمالي الفاتورة شاملا الضريبة'), v.retention_base)}</select>`)}
    ${field('نسبة استرداد الدفعة المقدمة من كل مستخلص %', inp('advance_recovery_pct', v.advance_recovery_pct || 0, 'type="number" step="0.01" min="0" max="100"'))}
    ${field('الحالة', `<select name="status">${Object.entries(PRJ_STATUS).map(([k, t]) => opt(k, tr(t), v.status)).join('')}</select>`)}
    ${field('تاريخ البدء', inp('start_date', v.start_date, 'type="date"'))}
    ${field('تاريخ التسليم', inp('due_date', v.due_date, 'type="date"'))}
    ${p ? field('تاريخ الاستلام الفعلي (التسليم للعميل)', inp('handover_date', v.handover_date, 'type="date"')) + field('فترة ضمان العيوب بالأشهر', inp('defects_months', v.defects_months ?? '', 'type="number" min="0" max="120"'))
      : tpls.length ? field('خطة من قالب', `<select name="tpl"><option value="">${esc(tr('— بدون قالب —'))}</option>${tpls.map(t => opt(t.id, uN(t.name))).join('')}</select>`) : ''}
    ${typeof prjFormX === 'function' ? prjFormX(v, deps) : ''}${field('ملاحظات', `<textarea name="note" rows="2">${esc(v.note || '')}</textarea>`, 'wide')}${typeof cfFields === 'function' ? cfFields('project', v.custom) : ''}</div>
    <p class="muted small">${esc(tr('يُنشأ للمشروع مركز تكلفة برقمه تلقائيا؛ اختره في فواتير المبيعات والمشتريات وأوامر الشراء والعهد ليُحمَّل عليه.'))}</p>`, {
    wide: true, onOk: async (f, dlg) => {
      const row = { company_id: S.cid, name: f.name, party_id: blank(f.party_id), billing: f.billing, contract_value: blank(f.contract_value), cost_budget: blank(f.cost_budget),
        hourly_rate: blank(f.hourly_rate), manager_id: blank(f.manager_id), location: blank(f.location), retention_pct: +f.retention_pct || 0, retention_base: f.retention_base, advance_recovery_pct: +f.advance_recovery_pct || 0, status: f.status, start_date: blank(f.start_date), due_date: blank(f.due_date), note: blank(f.note) };
      if (typeof cfCollect === 'function' && cfDefs('project').length) row.custom = cfCollect(f, 'project', p && p.custom);   // 0303
      if (typeof prjFormGet === 'function') Object.assign(row, prjFormGet(f, dlg));   // 0309
      if (p) Object.assign(row, { handover_date: blank(f.handover_date), defects_months: f.defects_months === '' || f.defects_months == null ? null : +f.defects_months });
      if (p) await db.upd('projects', { id: 'eq.' + p.id }, row); else { const [n] = await db.ins('projects', row); cache.cc = null; if (n && n.id) {
        if (f.tpl) { try { const k = await db.rpc('project_template_apply', { p_project: n.id, p_template: f.tpl }); toast(tr('أُضيفت خطة القالب') + ': ' + k); } catch (e) { toast(e.message); } } else toast(tr('تم الحفظ'));
        location.hash = '#/projects/' + n.id; return; } }
      cache.cc = null; toast(tr('تم الحفظ')); route();
    } });
}

async function projectView(page, id) {
  const tab = (new URLSearchParams(location.hash.split('?')[1] || '')).get('t') || 'over';
  const [[p], tasks, ts, ms, mem, em, parties, pnl, pend] = await Promise.all([
    db.get('projects', Object.assign(C(), { id: 'eq.' + id })),
    db.get('project_tasks', Object.assign(C(), { project_id: 'eq.' + id, order: 'created_at' })),
    prjOffice() ? db.get('timesheets', Object.assign(C(), { project_id: 'eq.' + id, order: 'work_date.desc' })) : db.rpc('project_hours', { p_project: id }),
    db.get('project_milestones', Object.assign(C(), { project_id: 'eq.' + id, order: 'sort,start_date,created_at' })),
    db.get('project_members', Object.assign(C(), { project_id: 'eq.' + id })),
    prjPeople(), prjNames('customer'),
    db.rpc('project_pnl', { p_company: S.cid }).catch(() => []), db.rpc('timesheets_pending', { p_company: S.cid, p_project: id }).catch(() => [])]);
  if (!p) { page.innerHTML = `<div class="note">${esc(tr('المشروع غير موجود'))}</div>`; return; }
  const r = pnl.find(x => x.project_id === id) || {}, pg = r.progress || {};
  const pm = {}; parties.forEach(x => pm[x.id] = x.name);
  const nm = e => e ? ((LANG === 'en' && e.full_name_en) || uT(e.full_name)) : '—';
  const msName = mid => (ms.find(m => m.id === mid) || {}).name || '';
  const liveEmps = Object.values(em).filter(e => !e.end_date || e.end_date >= today()).sort((a, b) => String(a.emp_no).localeCompare(String(b.emp_no)));
  const TABS = [['over', 'نظرة عامة'], ...(p.billing === 'claims' ? [['claims', 'البنود والمستخلصات']] : []), ['plan', 'المراحل والمهام'], ['gantt', 'الجدول الزمني'], ['hours', 'ساعات العمل'], ['team', 'الفريق'], ['changes', 'أوامر التغيير'], ['risks', 'المخاطر'],
    ['subs', 'مقاولو الباطن'], ['site', 'الموقع اليومي'], ['pdocs', 'المستندات والاجتماعات'], ['handover', 'التسليم والعيوب'], ...(typeof prjTabsX === 'function' ? prjTabsX(p) : []), ...(typeof prjTabsN === 'function' ? prjTabsN(p) : []), ...(typeof prjTabsY === 'function' ? prjTabsY(p) : [])];
  const kpi = (t, v, cls = '') => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num ${cls}">${v}</div></div>`;
  const cost = n0(r.cost) + n0(r.unposted_labor);
  page.innerHTML = `<div class="head"><div><a href="#/projects" class="small back">${esc(tr('المشاريع'))}</a><h1>${esc(uN(p.name))} <span class="muted num small">${esc(p.no)}</span></h1>
      <div class="muted small">${prjBadge(p.status)} ${prjFlags(r, p)} · ${esc(tr(PRJ_BILLING[p.billing] || p.billing))}${p.party_id ? ' · ' + esc(pm[p.party_id] || '') : ''}${p.manager_id ? ' · ' + esc(tr('مدير المشروع')) + ': ' + esc(nm(em[p.manager_id])) : ''}${p.location ? ' · ' + esc(uN(p.location)) : ''}${p.due_date ? ' · ' + esc(tr('التسليم')) + ' ' + fdate(p.due_date) : ''}</div></div>
      <div class="row"><button class="btn" id="pportal">${esc(tr('رابط للعميل'))}</button>${prjOffice() ? `<button class="btn" id="pedit">${esc(tr('تعديل'))}</button>` : ''}</div></div>
    <div class="seg" style="margin-bottom:12px">${TABS.map(([k, t]) => `<a class="${tab === k ? 'on' : ''}" href="#/projects/${id}?t=${k}">${esc(tr(t))}${k === 'hours' && pend.some(x => x.project_id === id) ? ` <span class="badge wait num">${pend.filter(x => x.project_id === id).length}</span>` : ''}</a>`).join('')}</div>
    <div id="pbody"></div>`;
  if ($('#pedit', page)) $('#pedit', page).onclick = () => projectForm(p);
  $('#pportal', page).onclick = () => projectPortalBtn(p).catch(e => toast(e.message));
  const body = $('#pbody', page);
  // 0303: the IT changes and tickets linked to this project (shown only when there are some; errors stay silent)
  db.rpc('project_it_items', { p_project: id }).then(x => { if (!x || !page.isConnected || (!(x.changes || []).length && !(x.tickets || []).length)) return;
    const c = document.createElement('div'); c.className = 'card'; c.style.marginTop = '14px';
    c.innerHTML = `<h2>${esc(tr('أعمال التقنية المرتبطة'))}</h2>${(x.changes || []).map(r => `<div class="small">${esc(tr('تغيير'))} <span class="num">${esc(r.no)}</span> · ${esc(uT(r.title))} <span class="badge">${esc(tr(typeof IT_CHS !== 'undefined' && IT_CHS[r.status] || r.status))}</span></div>`).join('')}
      ${(x.tickets || []).map(r => `<div class="small">${esc(tr('طلب دعم'))} <span class="num">${esc(r.no)}</span> · ${esc(uT(r.subject))} <span class="badge">${esc(tr(typeof IT_ST !== 'undefined' && IT_ST[r.status] || r.status))}</span></div>`).join('')}`;
    page.appendChild(c); }).catch(() => {});

  if (tab === 'over') {
    body.innerHTML = `<div class="grid" style="margin-bottom:14px">${kpi('قيمة العقد', money(r.contract))}${kpi('المفوتر', money(r.invoiced))}${kpi('المحصّل', money(r.collected))}
        ${kpi('موازنة التكلفة', money(r.cost_budget))}${kpi('التكلفة الفعلية', money(cost))}${kpi('التكلفة المتوقعة عند الإنجاز', money(r.eac))}${kpi('الهامش المتوقع', money(r.margin), n0(r.margin) < 0 ? 'bad' : 'ok')}</div>
      <div class="card"><h2>${esc(tr('الإنجاز'))}</h2>${progBar(pg)}<p class="small muted">${esc(tr('الفعلي = أوزان المراحل × إنجاز كل مرحلة (المهام المنجزة أو النسبة المدخلة). المخطط = ما مضى من مدة كل مرحلة حسب تواريخها.'))}</p>
        ${evmBox(r, cost)}
        ${n0(pg.weights) && n0(pg.weights) !== 100 ? `<p class="small bad">${esc(tr('مجموع أوزان المراحل'))} <span class="num">${n0(pg.weights)}%</span> · ${esc(tr('يُفضّل أن يكون 100%'))}</p>` : ''}</div>
      <div class="card"><h2>${esc(tr('التكلفة من الدفاتر'))}</h2><p class="small">${esc(tr('كل ما يُقيَّد على مركز تكلفة المشروع'))} <span class="num">${esc(p.no)}</span>: ${esc(tr('فواتير الموردين وأوامر الشراء والعهد والمواد المصروفة من المخزون وتكلفة ساعات الفريق.'))}</p>
        <div class="row" style="gap:6px;flex-wrap:wrap">${can('stock') ? `<button class="btn" id="pmat">${esc(tr('صرف مواد من المخزون'))}</button>` : ''}${can('purch') ? `<a class="btn" href="#/porders/new">${esc(tr('أمر شراء'))}</a>` : ''}
          ${p.cost_center_id && can('reports') ? `<a class="btn" href="#/costcenters">${esc(tr('تقرير مراكز التكلفة'))}</a>` : ''}</div>
        ${n0(r.unposted_labor) ? `<p class="small muted">${esc(tr('تكلفة ساعات معتمدة لم تُرحَّل بعد'))}: <span class="num">${money(r.unposted_labor)}</span></p>` : ''}</div>`;
    if (typeof prjGovBox === 'function') prjGovBox(body, p).catch(e => toast(e.message));   // 0401
    if ($('#pmat', body)) $('#pmat', body).onclick = async () => {
      const [items, whf] = await Promise.all([db.get('items', Object.assign(C(), { type: 'eq.stock', order: 'code' })), whField(null, 'يُصرف من مستودع')]);
      modal(tr('صرف مواد للمشروع'), `<div class="fg">${field('الصنف', `<select name="item">${items.map(i => opt(i.id, i.code + ' · ' + uN(i.name))).join('')}</select>`)}${field('الكمية', inp('qty', '', 'type="number" step="0.001" min="0.001" required'))}
          ${whf}${field('التاريخ', `<input type="date" name="date" value="${today()}" max="${today()}">`)}${ms.length ? field('المرحلة', `<select name="milestone"><option value="">—</option>${ms.map(m => opt(m.id, uN(m.name))).join('')}</select>`) : ''}${field('ملاحظة', inp('note', '', 'maxlength="150"'), 'wide')}</div>
          <p class="muted small">${esc(tr('قيد: من ح/ مواد مصروفة على المشاريع (5120) على مركز تكلفة المشروع، إلى ح/ المخزون، بمتوسط التكلفة.'))}</p>`,
        { ok: 'صرف', onOk: async f => { await db.rpc('stock_issue_project', { p_project: id, p_doc: { item: f.item, qty: +f.qty, warehouse: blank(f.warehouse), date: f.date, note: f.note, milestone: blank(f.milestone) } }); toast(tr('تم الترحيل')); route(); } });
    };
    db.rpc('project_contract', { p_project: id }).then(ct => { const g = (ct && ct.guarantees) || []; if (!g.length) return;
      body.insertAdjacentHTML('beforeend', `<div class="card"><h2>${esc(tr('خطابات الضمان للمشروع'))}</h2>${tbl([{ t: 'البنك', h: x => esc(x.bank) + (x.ref ? ` <span class="num small muted">${esc(x.ref)}</span>` : '') }, { t: 'المبلغ', r: 1, h: x => money(x.amount) },
        { t: 'ينتهي', h: x => fdate(x.expiry) + (x.status === 'active' && x.expiry < today() ? ` <span class="badge bad">${esc(tr('منتهٍ'))}</span>` : '') }, { t: 'الحالة', h: x => esc(tr(x.status === 'active' ? 'قائم' : 'مُفرج عنه')) }], g)}<a class="btn sm" href="#/facilities">${esc(tr('القروض وخطابات الضمان'))}</a></div>`); }).catch(() => {});
    notesBox(page, 'project', id);
  }

  if (['budget', 'links', 'permits', 'housing', 'close'].includes(tab) && typeof prjTabX === 'function') return prjTabX(tab, body, p);   // 0309
  if (['gates', 'status', 'charter', 'issues', 'baseline'].includes(tab) && typeof prjTabN === 'function') return prjTabN(tab, body, p);   // 0326 (pmo.js)
  if (typeof PL_TABS !== 'undefined' && PL_TABS.some(x => x[0] === tab)) return prjTabY(tab, body, p);   // 0334 (pl22.js)
  if (tab === 'claims') return projectClaimsTab(body, p);
  if (tab === 'changes') return projectChangesTab(body, p);
  if (tab === 'risks') return projectRisksTab(body, p, em);
  if (tab === 'subs') return projectSubsTab(body, p);
  if (tab === 'site') return projectSiteTab(body, p);
  if (tab === 'pdocs') return projectDocsTab(body, p);
  if (tab === 'handover') return projectHandoverTab(body, p);
  if (tab === 'plan') {
    const col = s => tasks.filter(t => t.status === s), msCost = await db.rpc('project_milestone_costs', { p_project: id }).catch(() => ({}));
    body.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between;align-items:center"><h2>${esc(tr('المراحل'))}</h2><button class="btn sm pri" id="nms">${esc(tr('مرحلة جديدة'))}</button></div>
        ${tbl([{ t: 'المرحلة', h: m => `<b>${esc(uN(m.name))}</b>` }, { t: 'الوزن', r: 1, h: m => prjPct(m.weight) }, { t: 'من', h: m => fdate(m.start_date) }, { t: 'إلى', h: m => fdate(m.end_date) },
          { t: 'الإنجاز', r: 1, h: m => { const ts2 = tasks.filter(t => t.milestone_id === m.id); return ts2.length ? `${prjPct(100 * ts2.filter(t => t.status === 'done').length / ts2.length)} <span class="small muted">(${ts2.filter(t => t.status === 'done').length}/${ts2.length})</span>` : prjPct(m.progress); } }, { t: 'التكلفة', r: 1, h: m => msCost[m.id] ? money(msCost[m.id]) : '' }, ...(typeof msBillCol === 'function' ? msBillCol(p, ms) : [])],
          ms, { empty: 'لا توجد مراحل، قسّم المشروع إلى مراحل بأوزان مجموعها 100%', onRow: true })}</div>
      <div class="card"><div class="row" style="justify-content:space-between;align-items:center"><h2>${esc(tr('المهام'))}</h2><button class="btn sm pri" id="ntask">${esc(tr('مهمة جديدة'))}</button></div>
        <div class="kanban" style="display:grid;grid-template-columns:repeat(auto-fit,minmax(220px,1fr));gap:10px">${Object.keys(TASK_STATUS).map(s => `<div class="kcol" data-col="${s}" style="background:var(--soft);border-radius:10px;padding:8px;min-height:120px">
          <div class="small" style="font-weight:700;margin-bottom:6px">${esc(tr(TASK_STATUS[s]))} <span class="num muted">${col(s).length}</span></div>
          ${col(s).map(t => `<div class="kcard card" draggable="true" data-t="${t.id}" style="padding:8px 10px;margin:0 0 6px;cursor:grab">
            <div>${esc(uT(t.title))}</div><div class="small muted">${esc(nm(em[t.assignee_id]))}${t.due_date ? ' · ' + fdate(t.due_date) : ''}${t.milestone_id ? ' · ' + esc(msName(t.milestone_id)) : ''}</div>${t.report_note ? `<div class="small" data-tnote><span data-nt>${esc(t.report_note)}</span> <span class="muted num">${esc(saT(t.reported_at).slice(0, 10))}</span></div>` : ''}
            <div class="row" style="gap:4px;margin-top:4px">${s !== 'todo' ? `<button type="button" class="btn sm" data-mv="${t.id}" data-to="${s === 'done' ? 'doing' : 'todo'}" aria-label="${esc(tr('رجوع'))}">‹</button>` : ''}${s !== 'done' ? `<button type="button" class="btn sm" data-mv="${t.id}" data-to="${s === 'todo' ? 'doing' : 'done'}" aria-label="${esc(tr('التالي'))}">›</button>` : ''}
              <button type="button" class="btn sm" data-tedit="${t.id}">${esc(tr('تعديل'))}</button></div></div>`).join('')}</div>`).join('')}</div></div>`;
    const msForm = m => { const d = modal(m ? tr('تعديل المرحلة') : tr('مرحلة جديدة'), `<div class="fg">${field('اسم المرحلة', inp('name', m && m.name, 'required maxlength="150"'), 'wide')}
        ${field('الوزن من المشروع %', inp('weight', m ? m.weight : '', 'type="number" min="0" max="100" step="0.01"'))}${field('نسبة الإنجاز % (إن لم تكن لها مهام)', inp('progress', m ? m.progress : 0, 'type="number" min="0" max="100"'))}
        ${field('من', inp('start_date', m && m.start_date, 'type="date"'))}${field('إلى', inp('end_date', m && m.end_date, 'type="date"'))}${p.billing === 'fixed' ? field('مبلغ الفوترة عند إنجاز المرحلة', inp('bill_amount', m && m.bill_amount != null ? m.bill_amount : '', 'type="number" min="0" step="0.01"')) : ''}</div>
        ${m ? `<button type="button" class="btn danger sm" id="msdel">${esc(tr('حذف المرحلة'))}</button>` : ''}`, {
      onOk: async f => { const row = { name: f.name, weight: +f.weight || 0, progress: +f.progress || 0, start_date: blank(f.start_date), end_date: blank(f.end_date) };
        if (p.billing === 'fixed' && !(m && m.bill_invoice_id)) row.bill_amount = f.bill_amount === '' || f.bill_amount == null ? null : +f.bill_amount;   // 0309
        if (m) await db.upd('project_milestones', { id: 'eq.' + m.id }, row); else await db.ins('project_milestones', Object.assign(row, { company_id: S.cid, project_id: id, sort: ms.length })); toast(tr('تم الحفظ')); route(); } });
      if (m) $('#msdel', d).onclick = async () => { try { await db.del('project_milestones', { id: 'eq.' + m.id }); d.close(); route(); } catch (e) { showErr($('#merr', d), e); } }; };
    $('#nms', body).onclick = () => msForm(null);
    if (typeof msBillBind === 'function') msBillBind(body);
    bindRows(body.querySelector('.card'), ms, m => msForm(m));
    const taskForm = t => { const d = modal(t ? tr('تعديل المهمة') : tr('مهمة جديدة'), `<div class="fg">${field('عنوان المهمة', inp('title', t ? t.title : '', 'required'), 'wide')}
      ${field('المرحلة', `<select name="milestone_id">${none(t && t.milestone_id)}${ms.map(m => opt(m.id, uN(m.name), t && t.milestone_id)).join('')}</select>`)}
      ${field('المكلّف', `<select name="assignee_id">${none(t && t.assignee_id, tr('— بلا تكليف —'))}${liveEmps.map(e => opt(e.id, nm(e) + ' (' + e.emp_no + ')', t && t.assignee_id)).join('')}</select>`)}
      ${field('تاريخ البداية', inp('start_date', t ? t.start_date || '' : '', 'type="date"'))}${field('تاريخ التسليم', inp('due_date', t ? t.due_date || '' : '', 'type="date"'))}
      ${field('المدة بالأيام (للمسار الحرج)', inp('duration_days', t && t.duration_days != null ? t.duration_days : '', 'type="number" min="0" max="3650"'))}
      ${depEditor(tasks, t)}</div>
      ${t ? `<button type="button" class="btn danger sm" id="tdel">${esc(tr('حذف المهمة'))}</button>` : ''}`, {
      onOk: async (f, dd) => { const row = { title: f.title, milestone_id: blank(f.milestone_id), assignee_id: blank(f.assignee_id), start_date: blank(f.start_date), due_date: blank(f.due_date),
          duration_days: f.duration_days === '' ? null : +f.duration_days, ...depGet(dd) };
        if (t) await db.upd('project_tasks', { id: 'eq.' + t.id }, row); else await db.ins('project_tasks', Object.assign(row, { company_id: S.cid, project_id: id })); toast(tr('تم الحفظ')); route(); } });
      if (t) $('#tdel', d).onclick = async () => { if (!await confirmBox(tr('حذف المهمة'), tr('تُحذف المهمة، وتبقى الساعات المسجلة عليها في المشروع بلا مهمة.'), tr('حذف'))) return;
        try { await db.del('project_tasks', { id: 'eq.' + t.id }); toast(tr('حُذفت المهمة')); route(); } catch (er) { toast(er.message); } }; };
    $('#ntask', body).onclick = () => taskForm(null);
    $$('[data-tedit]', body).forEach(b => b.onclick = () => taskForm(tasks.find(x => x.id === b.dataset.tedit)));
    const move = async (tid, to) => { try { await db.upd('project_tasks', { id: 'eq.' + tid }, { status: to }); route(); } catch (e) { toast(e.message); } };
    $$('[data-mv]', body).forEach(b => b.onclick = () => move(b.dataset.mv, b.dataset.to));
    $$('.kcard', body).forEach(c => c.addEventListener('dragstart', e => e.dataTransfer.setData('text/plain', c.dataset.t)));
    $$('.kcol', body).forEach(c => { c.addEventListener('dragover', e => e.preventDefault()); c.addEventListener('drop', e => { e.preventDefault(); const tid = e.dataTransfer.getData('text/plain'); const t = tasks.find(x => x.id === tid); if (t && t.status !== c.dataset.col) move(tid, c.dataset.col); }); });
  }

  if (tab === 'gantt') {
    const rows = [], s0 = p.start_date || today(), pc = (p.work_days || []).length ? await db.rpc('project_cal', { p_project: p.id, p_from: s0, p_to: addDays(s0, 1460) }).catch(() => null) : null, off = pc ? pc.off : null;   // 0309: working days; 0334: the project's own calendar
    if (pc) p._calOn = pc.on || [];
    ms.forEach(m => { rows.push({ k: 'm', name: m.name, s: m.start_date, e: m.end_date, done: null });
      tasks.filter(t => t.milestone_id === m.id).forEach(t => rows.push({ k: 't', name: t.title, s: t.start_date || t.due_date, e: t.due_date || t.start_date, done: t.status })); });
    tasks.filter(t => !t.milestone_id).forEach(t => rows.push({ k: 't', name: t.title, s: t.start_date || t.due_date, e: t.due_date || t.start_date, done: t.status }));
    const ds = [p.start_date, p.due_date, ...rows.flatMap(x => [x.s, x.e])].filter(Boolean).sort();
    if (!ds.length) { body.innerHTML = `<div class="note">${esc(tr('أدخل تواريخ المراحل والمهام ليظهر الجدول الزمني.'))}</div>` + cpmCard(tasks, p, off); return; }
    const t0 = new Date(ds[0]).getTime(), t1 = new Date(ds[ds.length - 1]).getTime() + 864e5, span = Math.max(t1 - t0, 864e5);
    const pos = d => ((new Date(d).getTime() - t0) / span * 100);
    const now = Date.now(), nowP = now >= t0 && now <= t1 ? ((now - t0) / span * 100) : null;
    const months = []; for (let d = new Date(ds[0].slice(0, 8) + '01'); d.getTime() < t1; d.setMonth(d.getMonth() + 1)) months.push(d.toISOString().slice(0, 7));
    // time runs from the reading side (right to left in Arabic) for months, bars and the today line alike: they are placed by inline-start, and
    // that side follows the element's OWN direction, so a .num (always left to right) is never the element that is placed (G35)
    const every = Math.max(1, Math.ceil(months.length / 7));   // a month needs some 60 px beside the next one
    body.innerHTML = `<div class="card" style="overflow-x:auto"><div style="min-width:640px">
      <div style="display:grid;grid-template-columns:200px 1fr;gap:6px;align-items:center"><div></div><div style="position:relative;height:18px">${months.map((m, i) => { const x = Math.max(0, pos(m + '-01')); return i % every || x > 91 ? '' : `<span class="small muted gm" style="position:absolute;inset-inline-start:${x}%"><span class="num">${esc(m)}</span></span>`; }).join('')}</div>
      ${rows.map(x => `<div class="small" style="${x.k === 'm' ? 'font-weight:700' : 'padding-inline-start:12px'};white-space:nowrap;overflow:hidden;text-overflow:ellipsis" title="${esc(uN(x.name))}">${esc(uN(x.name))}</div>
        <div style="position:relative;height:${x.k === 'm' ? 14 : 10}px;background:var(--line3);border-radius:4px">${x.s && x.e ? `<div style="position:absolute;inset-inline-start:${pos(x.s)}%;width:${Math.max(pos(x.e) - pos(x.s) + 864e5 / span * 100, 0.8)}%;top:0;bottom:0;border-radius:4px;background:${x.k === 'm' ? 'var(--prim,#1B6CC9)' : x.done === 'done' ? 'var(--ok,#16a34a)' : x.done === 'doing' ? 'var(--gold,#C9B27B)' : 'var(--muted)'}"></div>` : ''}
          ${nowP != null ? `<div style="position:absolute;inset-inline-start:${nowP}%;top:-3px;bottom:-3px;width:2px;background:var(--bad)"></div>` : ''}</div>`).join('')}</div>
      <p class="small muted" style="margin-top:10px">${esc(tr('الخط الأحمر = اليوم. المراحل بالأزرق، والمهام: الأخضر منجزة، والذهبي جارية، والرمادي لم تبدأ.'))}</p></div></div>` + cpmCard(tasks, p, off);
  }

  if (tab === 'hours') {
    const mine = pend.filter(x => x.project_id === id);
    const logged = ts.filter(x => x.status !== 'rejected').reduce((a, x) => a + n0(x.hours), 0), billable = ts.filter(x => x.status === 'approved' && x.billable).reduce((a, x) => a + n0(x.hours), 0);
    const toBill = ts.filter(x => x.status === 'approved' && x.billable && !x.invoice_id).reduce((a, x) => a + n0(x.hours), 0);
    body.innerHTML = `<div class="grid" style="margin-bottom:14px">${kpi('الساعات المسجلة', r2(logged))}${kpi('ساعات معتمدة قابلة للفوترة', r2(billable))}${kpi('لم تُفوتر بعد', r2(toBill))}${prjOffice() ? kpi('تكلفة الساعات', money(ts.reduce((a, x) => a + n0(x.cost), 0) + n0(r.unposted_labor))) : ''}</div>
      ${mine.length ? `<div class="card"><h2>${esc(tr('بانتظار اعتمادك'))} <span class="badge wait num">${mine.length}</span></h2>${tsPendingTable(mine)}</div>` : ''}
      <div class="card"><div class="row" style="justify-content:space-between;align-items:center;flex-wrap:wrap;gap:6px"><h2>${esc(tr('ساعات العمل'))}</h2><div class="row" style="gap:6px;flex-wrap:wrap">
          ${p.billing === 'hourly' && can('sales') && toBill > 0 ? `<button class="btn sm" id="pinv">${esc(tr('فوترة الساعات المعتمدة'))}</button>` : ''}
          ${can('jepost') && n0(r.unposted_labor) > 0 ? `<button class="btn sm" id="plab">${esc(tr('ترحيل تكلفة الساعات'))}</button>` : ''}
          ${prjOffice() ? `<button class="btn sm pri" id="nts">${esc(tr('تسجيل ساعات'))}</button>` : ''}</div></div>
        ${tbl([{ t: 'التاريخ', h: x => fdate(x.work_date) }, { t: 'الموظف', h: x => esc(nm(em[x.employee_id])) }, { t: 'المهمة', h: x => esc(uT((tasks.find(t => t.id === x.task_id) || {}).title) || '—') },
          { t: 'الساعات', r: 1, h: x => `<span class="num">${r2(x.hours)}</span>` }, { t: 'مفوترة', h: x => x.billable ? (x.invoice_id ? `<a class="badge ok" href="#/sales/${x.invoice_id}">${esc(tr('فُوترت'))}</a>` : `<span class="badge info">${esc(tr('قابلة'))}</span>`) : `<span class="badge">${esc(tr('داخلية'))}</span>` },
          { t: 'الحالة', h: x => `<span class="badge ${TS_STATUS[x.status][1]}">${esc(tr(TS_STATUS[x.status][0]))}</span>${x.reject_note ? `<div class="small bad">${esc(uN(x.reject_note))}</div>` : ''}` },
          { t: 'التكلفة', r: 1, h: x => x.cost != null ? money(x.cost) : '' },
          { t: '', h: x => prjOffice() && !x.invoice_id && !x.cost_entry ? `<button class="btn sm danger" data-del="${x.id}">${esc(tr('حذف'))}</button>` : '' }], ts, { empty: 'لا توجد ساعات مسجلة' })}
        <p class="small muted">${esc(tr('تكلفة الساعة = (الأجر الشهري مع البدلات + حصة المنشأة في التأمينات الاجتماعية) ÷ 240 ساعة (30 يوما × 8 ساعات). الترحيل ينقل هذه التكلفة من الرواتب إلى مركز تكلفة المشروع دون تغيير إجمالي المصروف.'))}</p></div>`;
    bindTsPending(body);
    if ($('#nts', body)) $('#nts', body).onclick = () => modal(tr('تسجيل ساعات عمل'), `<div class="fg">
      ${field('الموظف', `<select name="employee_id" required>${liveEmps.map(e => opt(e.id, nm(e) + ' (' + e.emp_no + ')')).join('')}</select>`)}
      ${field('المهمة (اختياري)', `<select name="task_id"><option value="">${esc(tr('— بلا مهمة —'))}</option>${tasks.map(t => opt(t.id, uT(t.title))).join('')}</select>`)}
      ${field('التاريخ', inp('work_date', today(), 'type="date" required max="' + today() + '"'))}
      ${field('عدد الساعات', inp('hours', '', 'type="number" step="0.25" min="0.25" max="24" required'))}
      ${field('قابلة للفوترة؟', `<select name="billable">${opt('true', tr('نعم'), p.billing === 'internal' ? 'false' : 'true')}${opt('false', tr('لا'), p.billing === 'internal' ? 'false' : 'true')}</select>`)}
      ${field('ملاحظة', inp('note', ''), 'wide')}</div>`, {
      onOk: async f => { if (!f.employee_id) throw new Error(tr('اختر الموظف'));
        await db.ins('timesheets', { company_id: S.cid, project_id: id, task_id: blank(f.task_id), employee_id: f.employee_id, work_date: f.work_date, hours: +f.hours, billable: f.billable === 'true', note: blank(f.note) });
        toast(tr('تم الحفظ')); route(); } });
    $$('[data-del]', body).forEach(b => b.onclick = async () => { try { await db.del('timesheets', { id: 'eq.' + b.dataset.del }); toast(tr('تم الحذف')); route(); } catch (e) { toast(e.message); } });
    if ($('#pinv', body)) $('#pinv', body).onclick = () => modal(tr('فوترة الساعات المعتمدة'), `<p>${esc(tr('تصدر فاتورة مبيعات واحدة للعميل بالساعات المعتمدة القابلة للفوترة غير المفوترة حتى التاريخ، بسعر كل عضو في الفريق أو سعر ساعة المشروع.'))}</p>
        <div class="fg">${field('حتى تاريخ', `<input type="date" name="d" value="${today()}" max="${today()}">`)}</div>`,
      { ok: 'إصدار الفاتورة', onOk: async f => { const iid = await db.rpc('project_invoice_hours', { p_project: id, p_through: f.d }); toast(tr('صدرت الفاتورة')); if (typeof zatcaKick === 'function') zatcaKick(); location.hash = '#/sales/' + iid; } });
    if ($('#plab', body)) $('#plab', body).onclick = () => modal(tr('ترحيل تكلفة الساعات'), `<p>${esc(tr('يُرحَّل قيد لكل مشروع بتكلفة الساعات المعتمدة حتى التاريخ: من ح/ الرواتب (مركز تكلفة المشروع) إلى ح/ الرواتب (مركز الموظف).'))}</p>
        <div class="fg">${field('حتى تاريخ', `<input type="date" name="d" value="${today()}" max="${today()}">`)}</div>`,
      { ok: 'ترحيل', onOk: async f => { const n = await db.rpc('project_labor_post', { p_company: S.cid, p_through: f.d }); toast(tr('رُحّل') + ' ' + n + ' ' + tr('قيد')); route(); } });
  }

  if (tab === 'team') {
    body.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between;align-items:center"><h2>${esc(tr('فريق المشروع'))}</h2><button class="btn sm pri" id="nmem">${esc(tr('إضافة عضو'))}</button></div>
      ${tbl([{ t: 'الموظف', h: m => esc(nm(em[m.employee_id])) }, { t: 'الدور', h: m => esc(m.role || '') }, { t: 'سعر الساعة للعميل', r: 1, h: m => m.rate != null ? money(m.rate) : `<span class="muted small">${esc(tr('سعر المشروع'))}</span>` },
        { t: 'نسبة التفرغ', r: 1, h: m => prjPct(m.alloc) }, ...(prjOffice() ? [{ t: 'تكلفة الساعة', r: 1, h: m => money(empHourEst(em[m.employee_id])) }] : [])], mem, { empty: 'لا يوجد أعضاء، أضف الفريق ليسجّلوا ساعاتهم من «ساعات عملي»', onRow: true })}
      <p class="small muted">${esc(tr('أعضاء الفريق ومدير المشروع ومن كُلّف بمهمة يسجّلون ساعاتهم بأنفسهم، ويعتمدها مدير المشروع. تكلفة الساعة هنا تقديرية من الأجر الحالي.'))}</p></div>`;
    const memForm = m => { const d = modal(m ? tr('تعديل العضو') : tr('إضافة عضو'), `<div class="fg">${m ? '' : field('الموظف', `<select name="employee_id">${liveEmps.filter(e => !mem.some(x => x.employee_id === e.id)).map(e => opt(e.id, nm(e) + ' (' + e.emp_no + ')')).join('')}</select>`)}
        ${field('الدور في المشروع', inp('role', m && m.role, 'maxlength="80"'))}${can('sales') ? field('سعر الساعة للعميل (اختياري)', inp('rate', m && m.rate, 'type="number" min="0" step="0.01"')) : ''}${field('نسبة التفرغ %', inp('alloc', m && m.alloc, 'type="number" min="1" max="100"'))}</div>
        ${m ? `<button type="button" class="btn danger sm" id="mdel">${esc(tr('إزالة من الفريق'))}</button>` : ''}`, {
      onOk: async f => { const row = { role: blank(f.role), alloc: blank(f.alloc) }; if (can('sales')) row.rate = blank(f.rate);   // the customer rate is for sales/finance (0269)
        if (m) await db.upd('project_members', { id: 'eq.' + m.id }, row); else await db.ins('project_members', Object.assign(row, { company_id: S.cid, project_id: id, employee_id: f.employee_id })); toast(tr('تم الحفظ')); route(); } });
      if (m) $('#mdel', d).onclick = async () => { await db.del('project_members', { id: 'eq.' + m.id }); d.close(); route(); }; };
    $('#nmem', body).onclick = () => memForm(null);
    bindRows(body, mem, m => memForm(m));
  }
}
// earned value: PV = budget × planned %, EV = budget × actual %, AC = actual cost; SPI = EV ÷ PV, CPI = EV ÷ AC
function evmBox(r, ac) {
  const bac = n0(r.cost_budget), pg = r.progress || {}; if (!bac || pg.actual == null) return '';
  const ev = bac * n0(pg.actual) / 100, pv = pg.planned == null ? null : bac * n0(pg.planned) / 100, spi = pv ? ev / pv : null, cpi = ac ? ev / ac : null;
  const ix = (v, t) => v == null ? '' : `<span class="badge ${v < 0.9 ? 'bad' : v < 1 ? 'wait' : 'ok'}">${esc(tr(t))} <span class="num">${v.toFixed(2)}</span></span>`;
  return `<div class="row" style="gap:6px;flex-wrap:wrap;margin-top:8px">${ix(spi, 'مؤشر الجدول SPI')} ${ix(cpi, 'مؤشر التكلفة CPI')}</div><p class="small muted">${esc(tr('القيمة المكتسبة'))} <span class="num">${money(ev)}</span>${pv != null ? ' · ' + esc(tr('المخطط')) + ' <span class="num">' + money(pv) + '</span>' : ''} · ${esc(tr('التكلفة الفعلية'))} <span class="num">${money(ac)}</span> · ${esc(tr('أقل من 1 يعني تأخرا أو تجاوزا للتكلفة.'))}</p>`;
}
const empHourEst = e => e ? (n0(e.basic) + n0(e.housing) + n0(e.transport)) / 240 : 0;   // display only; the posted cost adds allowances and GOSI (emp_hour_cost)

/* ---------- approval table shared by the project page and «ساعات عملي» ---------- */
function tsPendingTable(rows) {
  return `<div class="tw"><table><thead><tr><th><input type="checkbox" id="tsall" aria-label="${esc(tr('تحديد الكل'))}"></th><th>${esc(tr('التاريخ'))}</th><th>${esc(tr('الموظف'))}</th><th>${esc(tr('المشروع'))}</th><th>${esc(tr('المهمة'))}</th><th class="r">${esc(tr('الساعات'))}</th><th>${esc(tr('ملاحظة'))}</th></tr></thead><tbody>
    ${rows.map(x => `<tr><td><input type="checkbox" data-tsr="${x.id}" checked aria-label="${esc(tr('اعتماد'))}"></td><td>${fdate(x.date)}</td><td>${esc((LANG === 'en' && x.employee_en) || uT(x.employee))}</td><td>${esc(uT(x.project))}</td><td>${esc(x.task || '—')}</td><td class="r num">${r2(x.hours)}</td><td class="small">${esc(uN(x.note) || '')}</td></tr>`).join('')}</tbody></table></div>
    <div class="row" style="gap:6px;margin-top:8px"><button class="btn pri sm" id="tsok">${esc(tr('اعتماد المحدد'))}</button><button class="btn danger sm" id="tsno">${esc(tr('رفض المحدد'))}</button></div>`;
}
function bindTsPending(root) {
  if (!$('#tsok', root)) return;
  const ids = () => $$('[data-tsr]:checked', root).filter(lfSeen).map(c => c.dataset.tsr);
  $('#tsall', root).onchange = e => $$('[data-tsr]', root).forEach(c => c.checked = e.target.checked);
  $('#tsok', root).onclick = () => busy($('#tsok', root), async () => { if (!ids().length) return; const n = await db.rpc('timesheet_review', { p_ids: ids(), p_ok: true, p_note: null }); toast(tr('اعتُمدت') + ' ' + n); route(); });
  $('#tsno', root).onclick = () => { if (!ids().length) return; const sel = ids(); modal(tr('رفض الساعات'), field('السبب', inp('r', '', 'required maxlength="300"'), 'wide'),
    { ok: 'رفض', onOk: async f => { await db.rpc('timesheet_review', { p_ids: sel, p_ok: false, p_note: f.r }); toast(tr('تم')); route(); } }); };
}

/* ---------- «ساعات عملي»: the employee logs his own hours; the project manager approves his team's ---------- */
VIEWS['#/mytime'] = async page => {
  if (!S.emp && !prjOffice()) { page.innerHTML = `<div class="note">${esc(tr('هذه الصفحة للموظفين المرتبطين بملف موظف.'))}</div>`; return; }
  const [projs, mine, pend, pendN] = await Promise.all([db.rpc('my_time_projects', { p_company: S.cid }), S.emp ? db.get('timesheets', Object.assign(C(), { employee_id: 'eq.' + S.emp, order: 'work_date.desc', limit: 200 })).catch(() => []) : [],
    db.rpc('timesheets_pending', { p_company: S.cid }).catch(() => []), db.rpc('timesheets_pending_n', { p_company: S.cid }).catch(() => 0)]);
  const pm = {}; projs.forEach(p => pm[p.id] = p);
  const wk = new Date(Date.now() - 6 * 864e5).toISOString().slice(0, 10), week = mine.filter(x => x.work_date >= wk && x.status !== 'rejected').reduce((a, x) => a + n0(x.hours), 0);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('ساعات عملي'))}</h1><div class="muted small">${esc(tr('سجّل ساعات عملك على مشاريعك، ويعتمدها مدير المشروع.'))}</div></div>
      ${projs.length ? `<div class="row"><button class="btn" id="mtw">${esc(tr('جدول الأسبوع'))}</button><button class="btn pri" id="mtn">${esc(tr('تسجيل ساعات'))}</button></div>` : ''}</div>
    ${pend.length ? `<div class="card"><h2>${esc(tr('بانتظار اعتمادك'))} <span class="badge wait num">${Math.max(+pendN || 0, pend.length)}</span></h2>${+pendN > pend.length ? `<p class="muted small">${esc(tr('المعروض'))} <span class="num">${pend.length}</span> · ${esc(tr('الأقدم أولا'))}</p>` : ''}${tsPendingTable(pend)}</div>` : ''}
    ${projs.length || !S.emp ? '' : `<div class="note">${esc(tr('لست ضمن فريق أي مشروع جارٍ. يضيفك مدير المشروع أو يكلّفك بمهمة.'))}</div>`}
    <div class="grid" style="margin-bottom:14px"><div class="card kpi"><div class="muted small">${esc(tr('ساعاتك آخر 7 أيام'))}</div><div class="v num">${r2(week)}</div></div>
      <div class="card kpi"><div class="muted small">${esc(tr('بانتظار الاعتماد'))}</div><div class="v num">${mine.filter(x => x.status === 'submitted').length}</div></div></div>
    ${tbl([{ t: 'التاريخ', h: x => fdate(x.work_date) }, { t: 'المشروع', h: x => esc(uN((pm[x.project_id] || {}).name) || '') }, { t: 'الساعات', r: 1, h: x => `<span class="num">${r2(x.hours)}</span>` },
      { t: 'ملاحظة', h: x => esc(uN(x.note) || '') }, { t: 'الحالة', h: x => `<span class="badge ${TS_STATUS[x.status][1]}">${esc(tr(TS_STATUS[x.status][0]))}</span>${x.reject_note ? `<div class="small bad">${esc(uN(x.reject_note))}</div>` : ''}` },
      { t: '', h: x => x.status !== 'approved' ? `<button class="btn sm" data-wd="${x.id}">${esc(tr('سحب'))}</button>` : '' }], mine, { empty: 'لم تسجّل ساعات بعد' })}`;
  bindTsPending(page);
  if ($('#mtw', page)) $('#mtw', page).onclick = () => timeWeek(projs, mine);
  $$('[data-wd]', page).forEach(b => b.onclick = async () => { try { await db.rpc('timesheet_withdraw', { p_id: b.dataset.wd }); route(); } catch (e) { toast(e.message); } });
  if ($('#mtn', page)) $('#mtn', page).onclick = () => { const d = modal(tr('تسجيل ساعات'), `<div class="fg">${field('المشروع', `<select name="p">${projs.map(p => opt(p.id, p.no + ' · ' + uN(p.name))).join('')}</select>`)}
      ${field('المهمة (اختياري)', '<select name="t"></select>')}${field('التاريخ', `<input type="date" name="d" value="${today()}" max="${today()}">`)}${field('عدد الساعات', inp('h', '', 'type="number" step="0.25" min="0.25" max="24" required'))}
      ${field('ملاحظة', inp('n', '', 'maxlength="200"'), 'wide')}</div>`, {
    onOk: async f => { await db.rpc('timesheet_submit', { p_company: S.cid, p_doc: { project: f.p, task: blank(f.t), date: f.d, hours: +f.h, note: f.n } }); toast(tr('أُرسلت للاعتماد')); route(); } });
    const fill = () => { const p = pm[$('[name=p]', d).value]; $('[name=t]', d).innerHTML = `<option value="">—</option>` + ((p && p.tasks) || []).map(t => opt(t.id, uT(t.title))).join(''); };
    $('[name=p]', d).onchange = fill; fill(); };
};

/* the week on one screen: a row per project / task, a box per day; everything is sent for approval together */
function timeWeek(projs, mine) {
  const iso = d => new Date(d.getTime() - d.getTimezoneOffset() * 6e4).toISOString().slice(0, 10), now = new Date(today() + 'T12:00:00');
  let start = new Date(now); start.setDate(now.getDate() - now.getDay());   // the week starts on Sunday
  const pm = {}; projs.forEach(p => pm[p.id] = p);
  const days = () => [...Array(7)].map((_, i) => { const d = new Date(start); d.setDate(start.getDate() + i); return iso(d); });
  const taskOpts = pid => `<option value="">—</option>` + (((pm[pid] || {}).tasks) || []).map(t => opt(t.id, uT(t.title))).join('');
  const row = () => `<tr><td style="min-width:150px"><select data-w="p" aria-label="${esc(tr('المشروع'))}">${projs.map(p => opt(p.id, p.no + ' · ' + uN(p.name))).join('')}</select><select data-w="t" aria-label="${esc(tr('المهمة'))}" style="margin-top:4px">${taskOpts(projs[0].id)}</select></td>
    ${days().map(d => `<td><input type="number" data-d="${d}" min="0" max="24" step="0.25" style="width:62px" aria-label="${esc(d)}" ${d > today() ? 'disabled' : ''}></td>`).join('')}</tr>`;
  const d = modal(tr('جدول الأسبوع'), `<div class="row" style="justify-content:space-between;align-items:center;margin-bottom:8px"><button type="button" class="btn sm" id="wkp">‹ ${esc(tr('الأسبوع السابق'))}</button><b class="num" id="wkt"></b><button type="button" class="btn sm" id="wkn">${esc(tr('الأسبوع التالي'))} ›</button></div>
    <div class="tw"><table class="lines"><thead id="wkh"></thead><tbody id="wkb"></tbody><tfoot id="wkf"></tfoot></table></div><button type="button" class="btn sm" id="wka" style="margin-top:6px">+ ${esc(tr('سطر'))}</button>`, { wide: true, ok: 'إرسال للاعتماد', onOk: async () => {
      const rows = []; $$('#wkb tr', d).forEach(r => $$('[data-d]', r).forEach(i => { if (+i.value > 0) rows.push({ project: $('[data-w=p]', r).value, task: $('[data-w=t]', r).value || null, date: i.dataset.d, hours: +i.value }); }));
      if (!rows.length) throw new Error(tr('أدخل ساعات يوم واحد على الأقل'));
      await db.rpc('timesheet_submit_many', { p_company: S.cid, p_rows: rows }); toast(tr('أُرسلت للاعتماد')); route(); } });
  const foot = () => { const ds = days(), sum = x => $$(`#wkb [data-d="${x}"]`, d).reduce((a, i) => a + n0(i.value), 0), old = x => mine.filter(m => m.work_date === x && m.status !== 'rejected').reduce((a, m) => a + n0(m.hours), 0);
    $('#wkf', d).innerHTML = `<tr><td>${esc(tr('مسجل سابقا'))}</td>${ds.map(x => `<td class="num">${old(x) ? r2(old(x)) : ''}</td>`).join('')}</tr><tr><td><b>${esc(tr('الإجمالي'))}</b></td>${ds.map(x => `<td class="num ${old(x) + sum(x) > 24 ? 'bad' : ''}"><b>${old(x) + sum(x) ? r2(old(x) + sum(x)) : ''}</b></td>`).join('')}</tr>`; };
  const draw = () => { const ds = days(); $('#wkt', d).textContent = ds[0] + ' · ' + ds[6]; $('#wkn', d).disabled = ds[6] >= today();
    $('#wkh', d).innerHTML = `<tr><th>${esc(tr('المشروع'))}</th>${ds.map(x => `<th class="num small">${esc(x.slice(5))}</th>`).join('')}</tr>`; $('#wkb', d).innerHTML = row(); foot(); };
  $('#wkp', d).onclick = () => { start.setDate(start.getDate() - 7); draw(); }; $('#wkn', d).onclick = () => { start.setDate(start.getDate() + 7); draw(); };
  $('#wka', d).onclick = () => $('#wkb', d).insertAdjacentHTML('beforeend', row());
  $('#wkb', d).addEventListener('input', foot);
  $('#wkb', d).addEventListener('change', e => { if (e.target.dataset.w === 'p') e.target.closest('tr').querySelector('[data-w=t]').innerHTML = taskOpts(e.target.value); });
  draw();
}
