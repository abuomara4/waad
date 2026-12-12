'use strict';
/* ===== «تقنية المعلومات» (0225): the IT team's page (#/it: helpdesk, devices, software and seats, access register, team) and every
   employee's own page (#/myit: open a ticket, follow it, my devices and access). The IT team = owner, system admin, or a member the
   owner named (it_team). Response targets by priority are the company's own (urgent 4 h, high 1 day, normal 3 days, low 5 days). ===== */
const IT_CAT = { hardware: 'جهاز', software: 'برنامج', access: 'صلاحية أو حساب', network: 'شبكة وإنترنت', email: 'بريد إلكتروني', printer: 'طابعة', other: 'أخرى', onboarding: 'موظف جديد', offboarding: 'انتهاء خدمة', request: 'طلب خدمة' };
const IT_PRI = { low: 'منخفضة', normal: 'عادية', high: 'عالية', urgent: 'عاجلة' };
const IT_ST = { pending_approval: 'بانتظار الموافقة', rejected: 'مرفوض', open: 'جديد', in_progress: 'قيد العمل', waiting: 'بانتظار المستخدم', resolved: 'تم الحل', closed: 'مغلق' };
const IT_KIND = { laptop: 'حاسب محمول', desktop: 'حاسب مكتبي', phone: 'جوال', tablet: 'جهاز لوحي', monitor: 'شاشة', printer: 'طابعة', server: 'خادم', network: 'جهاز شبكة', storage: 'تخزين', other: 'أخرى' };
const IT_AST = { in_stock: 'في المخزن', assigned: 'مسلّم لموظف', repair: 'في الصيانة', retired: 'مستبعد', lost: 'مفقود' };
const IT_SWK = { subscription: 'اشتراك', perpetual: 'ترخيص دائم', free: 'مجاني', domain: 'نطاق (دومين)', cloud: 'خدمة سحابية' };
const IT_BILL = { monthly: 'شهري', yearly: 'سنوي', once: 'مرة واحدة' };
const IT_APPR = { none: 'بدون موافقة', manager: 'المدير المباشر', owner: 'المالك', admin: 'مدير النظام', hr: 'الموارد البشرية', finance: 'المالية' };
const IT_CHK = { normal: 'عادي', standard: 'قياسي (معتمد مسبقا)', emergency: 'طارئ' };
const IT_RISK = { low: 'منخفضة', medium: 'متوسطة', high: 'عالية' };
const IT_CHS = { draft: 'مسودة', submitted: 'بانتظار الاعتماد', approved: 'معتمد', rejected: 'مرفوض', done: 'نُفّذ', failed: 'فشل', cancelled: 'ملغى' };
const IT_PRS = { open: 'قيد التحليل', known_error: 'خطأ معروف وله حل مؤقت', resolved: 'حُلّت' };
const itTeam = () => has('owner', 'admin') || !!S.itTeam;
const itPriBadge = p => `<span class="badge ${p === 'urgent' ? 'bad' : p === 'high' ? 'wait' : ''}">${esc(tr(IT_PRI[p]))}</span>`;
const itStBadge = (t) => `<span class="badge ${['resolved', 'closed'].includes(t.status) ? 'ok' : t.due_at && new Date(t.due_at) < new Date() ? 'bad' : 'wait'}">${esc(tr(IT_ST[t.status]))}</span>`;

// a new ticket (any member)
function itTicketForm(assets) {
  dlg(tr('طلب دعم فني'), `<div class="fg">${field('الموضوع', inp('subject', '', 'maxlength="200" required'), 'wide')}
    ${field('النوع', `<select name="cat">${Object.entries(IT_CAT).map(([k, v]) => opt(k, tr(v), 'hardware')).join('')}</select>`)}
    ${field('الأولوية', `<select name="pri">${Object.entries(IT_PRI).map(([k, v]) => opt(k, tr(v), 'normal')).join('')}</select>`)}
    ${assets && assets.length ? field('الجهاز (اختياري)', `<select name="asset"><option value="">—</option>${assets.map(a => opt(a.id, a.tag + ' · ' + tr(IT_KIND[a.kind]) + (a.model ? ' ' + a.model : ''))).join('')}</select>`, 'wide') : ''}
    ${field('التفاصيل', `<textarea name="body" rows="4" maxlength="4000" placeholder="${esc(tr('ما المشكلة، ومتى بدأت، وما الذي جربته'))}"></textarea>`, 'wide')}</div>`,
    async f => { await db.rpc('it_ticket_open', { p_company: S.cid, p_category: f.cat, p_priority: f.pri, p_subject: f.subject, p_body: f.body, p_asset: blank(f.asset) }); toast(tr('وصل طلبك إلى فريق تقنية المعلومات')); }, { ok: tr('إرسال') });
}
// one ticket: its notes, and the IT team's actions
async function itTicketView(t) {
  const [notes, tasks] = await Promise.all([db.get('it_ticket_notes', { ticket_id: 'eq.' + t.id, order: 'at' }).catch(() => []), db.get('it_ticket_tasks', { ticket_id: 'eq.' + t.id, order: 'sort' }).catch(() => [])]);
  const team = itTeam(), mem = team ? await db.get('members', { company_id: 'eq.' + S.cid, select: 'user_id,employee_id' }).catch(() => []) : [], em = team ? await employeesMap() : {};
  const nm = m => (m.employee_id && em[m.employee_id] ? em[m.employee_id].full_name : m.user_id.slice(0, 8));
  const probs = team ? await db.get('it_problems', { company_id: 'eq.' + S.cid, status: 'neq.resolved', select: 'id,no,title' }).catch(() => []) : [];
  const d = modal(t.no + ' · ' + t.subject, `<p class="small muted" style="margin-top:0">${esc(t.requester_name || '')} · ${esc(tr(IT_CAT[t.category]))} · ${itPriBadge(t.priority)} · ${itStBadge(t)}
      · ${esc(tr('المستهدف'))} <span class="num">${esc(String(t.due_at).slice(0, 16).replace('T', ' '))}</span></p>
    ${t.body ? `<p style="white-space:pre-wrap">${esc(t.body)}</p>` : ''}${t.resolution ? `<div class="note ok"><b>${esc(tr('الحل'))}:</b> ${esc(t.resolution)}</div>` : ''}
    ${tasks.length ? `<h3>${esc(tr('خطوات التنفيذ'))} <span class="badge num">${tasks.filter(k => k.done).length} / ${tasks.length}</span></h3>${tasks.map(k => `<label class="small" style="display:flex;gap:8px;align-items:center;padding:3px 0"><input type="checkbox" data-itk="${k.id}" ${k.done ? 'checked' : ''} ${team ? '' : 'disabled'}> ${esc(k.title)}${k.done_by_name ? ` <span class="muted">(${esc(k.done_by_name)})</span>` : ''}</label>`).join('')}` : ''}
    <h3>${esc(tr('المتابعة'))}</h3>${notes.length ? notes.map(n => `<div class="small" style="border-bottom:1px solid var(--line);padding:6px 0"><b>${esc(n.by_name || '')}</b> <span class="muted num">${esc(String(n.at).slice(0, 16).replace('T', ' '))}</span><div style="white-space:pre-wrap" data-xm="it:${n.id}"${n.by_user === S.session.user.id ? ' data-mine' : ''}>${esc(n.body)}</div></div>`).join('') : `<p class="muted small">${esc(tr('لا توجد ملاحظات بعد'))}</p>`}
    <div class="fg" style="margin-top:10px">${field('ملاحظة', `<textarea id="itn" rows="2" maxlength="2000"></textarea>`, 'wide')}
    ${team ? field('الحالة', `<select id="its">${Object.entries(IT_ST).map(([k, v]) => opt(k, tr(v), t.status)).join('')}</select>`) + field('المكلّف', `<select id="ita"><option value="">—</option>${mem.map(m => opt(m.user_id, nm(m), t.assignee)).join('')}</select>`) + field('الحل', `<textarea id="itr" rows="2" maxlength="2000">${esc(t.resolution || '')}</textarea>`, 'wide') + (probs.length || t.problem_id ? field('مرتبط بمشكلة', `<select id="itp"><option value="">—</option>${probs.map(p => opt(p.id, p.no + ' · ' + p.title, t.problem_id)).join('')}</select>`, 'wide') : '') : ''}</div>`, {
    ok: tr('حفظ'), wide: true, onOk: async (f, dd) => {
      const note = $('#itn', dd).value.trim(); if (note) await db.rpc('it_ticket_note', { p_id: t.id, p_body: note });
      if (team) await db.rpc('it_ticket_update', { p_id: t.id, p_status: $('#its', dd).value, p_assignee: blank($('#ita', dd).value), p_resolution: blank($('#itr', dd).value.trim()) });
      if (team && $('#itp', dd) && ($('#itp', dd).value || null) !== (t.problem_id || null)) await db.rpc('it_ticket_problem', { p_ticket: t.id, p_problem: blank($('#itp', dd).value) });
      route(); } });
  if (!team && !['resolved', 'closed'].includes(t.status)) $('.mb', d) && $('.mb', d).insertAdjacentHTML('afterbegin', `<button type="button" class="btn" id="itcl">${esc(tr('إغلاق الطلب'))}</button>`);
  $$('[data-itk]', d).forEach(c => c.onchange = async () => { try { await db.upd('it_ticket_tasks', { id: 'eq.' + c.dataset.itk }, { done: c.checked }); } catch (e) { c.checked = !c.checked; toast(e.message); } });
  const cl = $('#itcl', d); if (cl) cl.onclick = async () => { await db.rpc('it_ticket_update', { p_id: t.id, p_status: 'closed' }); d.close(); route(); };
}

/* ---------- every employee: my tickets, my devices, my access ---------- */
VIEWS['#/myit'] = async page => {
  const [tk, as, ac, cat, wait] = await Promise.all([db.get('it_tickets', { company_id: 'eq.' + S.cid, requester: 'eq.' + S.session.user.id, order: 'created_at.desc' }).catch(() => []),
    S.emp ? db.get('it_assets', { employee_id: 'eq.' + S.emp, order: 'tag' }).catch(() => []) : [], S.emp ? db.get('it_access', { employee_id: 'eq.' + S.emp, revoked_on: 'is.null', order: 'system' }).catch(() => []) : [],
    db.get('it_catalog', { company_id: 'eq.' + S.cid, active: 'is.true', order: 'name' }).catch(() => []),
    db.get('it_tickets', { company_id: 'eq.' + S.cid, approver_user: 'eq.' + S.session.user.id, status: 'eq.pending_approval', order: 'created_at' }).catch(() => [])]);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('الدعم الفني'))}</h1><div class="muted">${esc(tr('ارفع طلبك لفريق تقنية المعلومات وتابعه هنا.'))}</div></div><button class="btn pri" id="itnew">${esc(tr('طلب دعم فني'))}</button></div>
    ${wait.length ? `<div class="card" id="itwait" style="margin-bottom:14px"><h2>${esc(tr('طلبات بانتظار موافقتك'))}</h2>${wait.map(w => `<div class="row" style="justify-content:space-between;gap:8px;border-bottom:1px solid var(--line);padding:6px 0;flex-wrap:wrap"><span><span class="num">${esc(w.no)}</span> <b>${esc(w.subject)}</b> · ${esc(w.requester_name || '')}${w.body ? `<div class="small muted">${esc(w.body)}</div>` : ''}</span>
      <span class="row" style="gap:6px"><button type="button" class="btn sm pri" data-itok="${w.id}">${esc(tr('موافقة'))}</button><button type="button" class="btn sm danger" data-itno="${w.id}">${esc(tr('رفض'))}</button></span></div>`).join('')}</div>` : ''}
    ${cat.length ? `<div class="card" style="margin-bottom:14px"><h2>${esc(tr('اطلب خدمة'))}</h2><div class="row" style="gap:8px;flex-wrap:wrap">${cat.map(c => `<button type="button" class="btn" data-itcat="${c.id}" title="${esc(c.description || '')}">${esc(c.name)}</button>`).join('')}</div></div>` : ''}
    <div class="card" id="itmine"><h2>${esc(tr('طلباتي'))}</h2>${tbl([{ t: 'الرقم', h: t => `<span class="num">${esc(t.no)}</span>` }, { t: 'الموضوع', h: t => esc(t.subject) + `<div class="small muted">${esc(tr(IT_CAT[t.category]))}</div>` },
      { t: 'الأولوية', h: t => itPriBadge(t.priority) }, { t: 'الحالة', h: itStBadge }, { t: 'التاريخ', h: t => `<span class="num">${esc(String(t.created_at).slice(0, 10))}</span>` }], tk, { onRow: true, empty: 'لا توجد طلبات' })}</div>
    <div class="g2p">
      <div class="card"><h2>${esc(tr('أجهزتي'))}</h2>${tbl([{ t: 'الجهاز', h: a => `<b class="num">${esc(a.tag)}</b> ${esc(tr(IT_KIND[a.kind]))}<div class="small muted">${esc([a.brand, a.model].filter(Boolean).join(' '))}</div>` }, { t: 'منذ', h: a => fdate(a.assigned_on) }], as, { empty: 'لا توجد أجهزة مسجلة باسمك' })}</div>
      <div class="card"><h2>${esc(tr('صلاحياتي في الأنظمة'))}</h2>${tbl([{ t: 'النظام', h: a => esc(a.system) + (a.level ? `<div class="small muted">${esc(a.level)}</div>` : '') }, { t: 'منذ', h: a => fdate(a.granted_on) }], ac, { empty: 'لا توجد صلاحيات مسجلة' })}</div></div>`;
  $('#itnew', page).onclick = () => itTicketForm(as);
  bindRows($('#itmine', page), tk, t => itTicketView(t));
  $$('[data-itcat]', page).forEach(b => b.onclick = () => { const c = cat.find(x => x.id === b.dataset.itcat);
    dlg(c.name, `${c.description ? `<p class="muted small" style="margin-top:0">${esc(c.description)}</p>` : ''}${c.approver !== 'none' ? `<p class="small">${esc(tr('يحتاج موافقة'))}: <b>${esc(tr(IT_APPR[c.approver]))}</b></p>` : ''}<div class="fg">${field('التفاصيل', `<textarea name="body" rows="3" maxlength="4000"></textarea>`, 'wide')}</div>`,
      async f => { await db.rpc('it_catalog_order', { p_item: c.id, p_body: f.body }); toast(tr('وصل طلبك')); route(); }, { ok: tr('إرسال') }); });
  $$('[data-itok]', page).forEach(b => b.onclick = () => busy(b, async () => { await db.rpc('it_request_decide', { p_id: b.dataset.itok, p_ok: true }); toast(tr('تمت الموافقة')); route(); }));
  $$('[data-itno]', page).forEach(b => b.onclick = () => dlg(tr('سبب الرفض'), `<div class="fg">${field('السبب', inp('why', '', 'required maxlength="300"'), 'wide')}</div>`,
    async f => { await db.rpc('it_request_decide', { p_id: b.dataset.itno, p_ok: false, p_note: f.why }); route(); }));
};

/* ---------- the IT team ---------- */
VIEWS['#/it'] = async (page, arg, q) => {
  if (!itTeam()) { page.innerHTML = `<div class="note">${esc(tr('هذه الصفحة لفريق تقنية المعلومات. لطلب دعم فني افتح «الدعم الفني».'))} <a href="#/myit">${esc(tr('الدعم الفني'))}</a></div>`; return; }
  const tab = (q && q.get && q.get('t')) || 'tickets';
  const [al, em] = await Promise.all([db.rpc('it_alerts', { p_company: S.cid }), employeesMap()]);
  const en = id => (em[id] || {}).full_name || '—', act = Object.values(em).filter(e => !e.end_date);
  const empSel = (n, v, req) => `<select name="${n}" ${req ? 'required' : ''}><option value="">—</option>${act.map(e => opt(e.id, e.full_name + ' (' + e.emp_no + ')', v)).join('')}</select>`;
  const TABS = [['tickets', 'طلبات الدعم'], ['catalog', 'كتالوج الخدمات'], ['changes', 'التغييرات'], ['problems', 'المشكلات'], ['assets', 'الأجهزة'], ['software', 'البرامج والاشتراكات'], ['access', 'صلاحيات الأنظمة'], ['sla', 'مستوى الخدمة'], ['team', 'الفريق والإعدادات']];
  const alerts = [].concat(al.leavers_access.map(x => `${esc(tr('صلاحية مفتوحة لموظف انتهت خدمته'))}: <b>${esc(x.name)}</b> · ${esc(x.system)}`),
    al.leavers_assets.map(x => `${esc(tr('جهاز لم يُسترد من موظف انتهت خدمته'))}: <b>${esc(x.name)}</b> · <span class="num">${esc(x.tag)}</span>`),
    al.seats_over.map(x => `${esc(tr('مستخدمون أكثر من التراخيص'))}: <b>${esc(x.name)}</b> <span class="num">${x.used} / ${x.seats}</span>`),
    al.renewals.map(x => `${esc(tr('تجديد اشتراك'))}: <b>${esc(x.name)}</b> <span class="num">${esc(x.renews_on)}</span>${x.cost ? ' · ' + money(x.cost) : ''}`),
    al.warranty.map(x => `${esc(tr('ينتهي الضمان'))}: <span class="num">${esc(x.tag)} · ${esc(x.until)}</span>`));
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('تقنية المعلومات'))}</h1><div class="muted">${esc(tr('طلبات الدعم، وأجهزة المنشأة، والبرامج وتراخيصها، وصلاحيات الموظفين في الأنظمة.'))}</div></div>
      <a class="btn" href="#/myit">${esc(tr('الدعم الفني'))}</a></div>
    <div class="grid" style="margin-bottom:14px">${[['طلبات مفتوحة', al.tickets_open], ['متأخرة عن المستهدف', al.tickets_late], ['صلاحيات تحتاج مراجعة', al.review_due], ['تنبيهات', alerts.length]]
      .map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num ${t === 'متأخرة عن المستهدف' && v ? 'bad' : ''}">${v}</div></div>`).join('')}</div>
    ${alerts.length ? `<div class="card" style="margin-bottom:14px"><h2>${esc(tr('ما يحتاج انتباهك'))}</h2>${alerts.map(a => `<div class="small" style="padding:4px 0">• ${a}</div>`).join('')}</div>` : ''}
    <nav class="tabs ctabs" style="margin-bottom:12px;flex-wrap:wrap">${TABS.map(([k, t]) => `<a href="#/it?t=${k}" class="${k === tab ? 'on' : ''}">${esc(tr(t))}</a>`).join('')}</nav><div id="itbody"></div>`;
  const box = $('#itbody', page);

  if (tab === 'tickets') {
    const tk = await db.get('it_tickets', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 500 });
    const open = tk.filter(t => !['resolved', 'closed'].includes(t.status)), done = tk.filter(t => ['resolved', 'closed'].includes(t.status));
    const cols = [{ t: 'الرقم', h: t => `<span class="num">${esc(t.no)}</span>` }, { t: 'الموضوع', h: t => esc(t.subject) + `<div class="small muted">${esc(t.requester_name || '')} · ${esc(tr(IT_CAT[t.category]))}</div>` },
      { t: 'الأولوية', h: t => itPriBadge(t.priority) }, { t: 'الحالة', h: itStBadge }, { t: 'المكلّف', h: t => esc(t.assignee_name || '—') }, { t: 'المستهدف', h: t => `<span class="num">${esc(String(t.due_at).slice(0, 16).replace('T', ' '))}</span>` }];
    box.innerHTML = `<div class="card"><h2>${esc(tr('مفتوحة'))} <span class="badge num">${open.length}</span></h2>${tbl(cols, open, { onRow: true, empty: 'لا توجد طلبات مفتوحة' })}</div>
      <div class="card" style="margin-top:14px"><h2>${esc(tr('منتهية'))}</h2>${tbl(cols, done.slice(0, 100), { onRow: true, empty: 'لا توجد' })}</div>`;
    const cards = $$('.card', box); bindRows(cards[0], open, itTicketView); bindRows(cards[1], done.slice(0, 100), itTicketView);
  }

  if (tab === 'assets') {
    const as = await db.get('it_assets', { company_id: 'eq.' + S.cid, order: 'tag' });
    const form = a => dlg(a ? a.tag : tr('جهاز جديد'), `<div class="fg">${field('رقم الجهاز (الوسم)', inp('tag', a ? a.tag : '', 'maxlength="40" required'))}
        ${field('النوع', `<select name="kind">${Object.entries(IT_KIND).map(([k, v]) => opt(k, tr(v), a ? a.kind : 'laptop')).join('')}</select>`)}
        ${field('الشركة المصنعة', inp('brand', a ? a.brand || '' : '', 'maxlength="60"'))}${field('الطراز', inp('model', a ? a.model || '' : '', 'maxlength="80"'))}
        ${field('الرقم التسلسلي', inp('serial', a ? a.serial || '' : '', 'maxlength="80" dir="ltr"'))}${field('تاريخ الشراء', `<input type="date" name="pur" value="${esc(a ? a.purchased_on || '' : '')}">`)}
        ${field('التكلفة', inp('cost', a ? a.cost || '' : '', 'type="number" min="0" step="0.01"'))}${field('الضمان حتى', `<input type="date" name="war" value="${esc(a ? a.warranty_until || '' : '')}">`)}
        ${field('الحالة', `<select name="st">${Object.entries(IT_AST).map(([k, v]) => opt(k, tr(v), a ? a.status : 'in_stock')).join('')}</select>`)}${field('الموظف', empSel('emp', a ? a.employee_id : ''))}
        ${field('الموقع', inp('loc', a ? a.location || '' : '', 'maxlength="120"'))}${field('ملاحظات', `<textarea name="notes" rows="2" maxlength="1000">${esc(a ? a.notes || '' : '')}</textarea>`, 'wide')}</div>`,
      async f => { const emp = blank(f.emp), row = { tag: f.tag.trim(), kind: f.kind, brand: blank(f.brand), model: blank(f.model), serial: blank(f.serial), purchased_on: blank(f.pur), cost: blank(f.cost), warranty_until: blank(f.war),
          status: emp && f.st === 'in_stock' ? 'assigned' : f.st, employee_id: emp, assigned_on: emp ? (a && a.employee_id === emp ? a.assigned_on : today()) : null, location: blank(f.loc), notes: blank(f.notes) };
        if (a) await db.upd('it_assets', { id: 'eq.' + a.id }, row); else await db.ins('it_assets', Object.assign(row, { company_id: S.cid })); }, { wide: true });
    box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('أجهزة المنشأة'))} <span class="badge num">${as.length}</span></h2><button class="btn pri" id="itan">${esc(tr('+ جهاز'))}</button></div>
      ${tbl([{ t: 'الجهاز', h: a => `<b class="num">${esc(a.tag)}</b> ${esc(tr(IT_KIND[a.kind]))}<div class="small muted">${esc([a.brand, a.model].filter(Boolean).join(' '))}${a.serial ? ' · <span dir="ltr">' + esc(a.serial) + '</span>' : ''}</div>` },
        { t: 'الحالة', h: a => `<span class="badge ${a.status === 'assigned' ? 'ok' : a.status === 'repair' || a.status === 'lost' ? 'wait' : ''}">${esc(tr(IT_AST[a.status]))}</span>` },
        { t: 'الموظف', h: a => a.employee_id ? esc(en(a.employee_id)) + (em[a.employee_id] && em[a.employee_id].end_date ? ` <span class="badge bad">${esc(tr('انتهت خدمته'))}</span>` : '') : '—' },
        { t: 'الضمان', h: a => fdate(a.warranty_until) }, { t: 'التكلفة', r: 1, h: a => a.cost ? money(a.cost) : '—' }], as, { onRow: true, empty: 'لا توجد أجهزة مسجلة' })}</div>`;
    $('#itan', box).onclick = () => form(null); bindRows(box, as, form);
  }

  if (tab === 'software') {
    const [sw, su] = await Promise.all([db.get('it_software', { company_id: 'eq.' + S.cid, order: 'name' }), db.get('it_software_users', { company_id: 'eq.' + S.cid })]);
    const users = id => su.filter(u => u.software_id === id);
    const yearCost = s => !s.cost ? 0 : s.billing === 'monthly' ? s.cost * 12 : s.billing === 'yearly' ? s.cost : 0;
    const form = s => dlg(s ? s.name : tr('برنامج أو اشتراك'), `<div class="fg">${field('الاسم', inp('name', s ? s.name : '', 'maxlength="120" required'))}${field('المزوّد', inp('vendor', s ? s.vendor || '' : '', 'maxlength="120"'))}
        ${field('النوع', `<select name="kind">${Object.entries(IT_SWK).map(([k, v]) => opt(k, tr(v), s ? s.kind : 'subscription')).join('')}</select>`)}${field('عدد التراخيص', inp('seats', s && s.seats != null ? s.seats : '', 'type="number" min="0"'))}
        ${field('التكلفة', inp('cost', s ? s.cost || '' : '', 'type="number" min="0" step="0.01"'))}${field('الدفع', `<select name="bill">${Object.entries(IT_BILL).map(([k, v]) => opt(k, tr(v), s ? s.billing : 'yearly')).join('')}</select>`)}
        ${field('التجديد في', `<input type="date" name="ren" value="${esc(s ? s.renews_on || '' : '')}">`)}${field('المسؤول', empSel('own', s ? s.owner_emp : ''))}
        ${field('ملاحظات', `<textarea name="notes" rows="2" maxlength="1000">${esc(s ? s.notes || '' : '')}</textarea>`, 'wide')}
        ${s ? field('المستخدمون', `<select name="users" multiple size="8" style="height:auto">${act.map(e => `<option value="${e.id}" ${users(s.id).some(u => u.employee_id === e.id) ? 'selected' : ''}>${esc(e.full_name)}</option>`).join('')}</select>`, 'wide') : ''}
        ${s ? field('الحالة', `<select name="act">${opt('true', tr('نشط'), String(s.active))}${opt('false', tr('موقوف'), String(s.active))}</select>`) : ''}</div>`,
      async (f, d) => { const row = { name: f.name.trim(), vendor: blank(f.vendor), kind: f.kind, seats: f.seats === '' ? null : +f.seats, cost: blank(f.cost), billing: f.bill, renews_on: blank(f.ren), owner_emp: blank(f.own), notes: blank(f.notes) };
        if (!s) { await db.ins('it_software', Object.assign(row, { company_id: S.cid })); return; }
        await db.upd('it_software', { id: 'eq.' + s.id }, Object.assign(row, { active: f.act === 'true' }));
        const want = [...$('select[name=users]', d).selectedOptions].map(o => o.value), had = users(s.id).map(u => u.employee_id);
        for (const e of want.filter(x => !had.includes(x))) await db.ins('it_software_users', { software_id: s.id, employee_id: e, company_id: S.cid });
        for (const e of had.filter(x => !want.includes(x))) await db.del('it_software_users', { software_id: 'eq.' + s.id, employee_id: 'eq.' + e }); }, { wide: true });
    box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('البرامج والاشتراكات'))}</h2><button class="btn pri" id="itsn">${esc(tr('+ برنامج'))}</button></div>
      <p class="muted small" style="margin-top:0">${esc(tr('التكلفة السنوية للاشتراكات النشطة'))}: <b>${money(sw.filter(s => s.active).reduce((a, s) => a + yearCost(s), 0))}</b></p>
      ${tbl([{ t: 'البرنامج', h: s => `<b>${esc(s.name)}</b>${s.active ? '' : ` <span class="badge">${esc(tr('موقوف'))}</span>`}<div class="small muted">${esc(s.vendor || '')} · ${esc(tr(IT_SWK[s.kind]))}</div>` },
        { t: 'التراخيص', r: 1, h: s => { const n = users(s.id).length; return `<span class="num ${s.seats != null && n > s.seats ? 'bad' : ''}">${n}${s.seats != null ? ' / ' + s.seats : ''}</span>`; } },
        { t: 'التكلفة', r: 1, h: s => s.cost ? money(s.cost) + ` <span class="small muted">${esc(tr(IT_BILL[s.billing]))}</span>` : '—' },
        { t: 'التجديد', h: s => fdate(s.renews_on) + (s.renews_on && s.renews_on <= addDays(today(), 30) ? ` <span class="badge wait">${esc(tr('قريب'))}</span>` : '') }], sw, { onRow: true, empty: 'لا توجد برامج مسجلة' })}</div>`;
    $('#itsn', box).onclick = () => form(null); bindRows(box, sw, form);
  }

  if (tab === 'access') {
    const ac = await db.get('it_access', { company_id: 'eq.' + S.cid, order: 'revoked_on.nullsfirst,system' });
    const live = ac.filter(a => !a.revoked_on), due = a => !a.revoked_on && (a.reviewed_on || a.granted_on) < addDays(today(), -90);
    const form = a => dlg(a ? a.system : tr('صلاحية جديدة'), `<div class="fg">${field('الموظف', empSel('emp', a ? a.employee_id : '', true))}${field('النظام', `<input name="sys" list="itsys" maxlength="120" required value="${esc(a ? a.system : '')}"><datalist id="itsys">${['البريد الإلكتروني', 'الخدمات المصرفية للشركات', 'نظام وعد', 'التخزين السحابي', 'نظام المحاسبة السابق', 'الشبكة الداخلية (VPN)', 'منصة قوى', 'منصة مدد', 'التأمينات الاجتماعية', 'فاتورة (زاتكا)'].map(x => `<option value="${esc(x)}">`).join('')}</datalist>`)}
        ${field('المستوى', inp('lvl', a ? a.level || '' : '', 'maxlength="80" placeholder="' + esc(tr('مثال: مدير، قراءة فقط')) + '"'))}${field('تاريخ المنح', `<input type="date" name="on" value="${esc(a ? a.granted_on : today())}" required>`)}
        ${field('ملاحظات', inp('notes', a ? a.notes || '' : '', 'maxlength="500"'), 'wide')}</div>`,
      async f => { const row = { employee_id: f.emp, system: f.sys.trim(), level: blank(f.lvl), granted_on: f.on, notes: blank(f.notes) };
        if (a) await db.upd('it_access', { id: 'eq.' + a.id }, row); else await db.ins('it_access', Object.assign(row, { company_id: S.cid, granted_by: (S.myEmp && S.myEmp.full_name) || S.session.user.email })); });
    const who = (S.myEmp && S.myEmp.full_name) || S.session.user.email;
    box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('صلاحيات الموظفين في الأنظمة'))}</h2><button class="btn pri" id="itxn">${esc(tr('+ صلاحية'))}</button></div>
      <p class="muted small" style="margin-top:0">${esc(tr('سجّل كل نظام عند كل موظف، وأكّد كل صلاحية كل 90 يوما، وأغلقها عند انتهاء خدمته.'))}</p>
      ${tbl([{ t: 'الموظف', h: a => esc(en(a.employee_id)) + (em[a.employee_id] && em[a.employee_id].end_date && !a.revoked_on ? ` <span class="badge bad">${esc(tr('انتهت خدمته'))}</span>` : '') },
        { t: 'النظام', h: a => esc(a.system) + (a.level ? `<div class="small muted">${esc(a.level)}</div>` : '') }, { t: 'منذ', h: a => fdate(a.granted_on) },
        { t: 'آخر مراجعة', h: a => a.revoked_on ? `<span class="badge">${esc(tr('مغلقة'))} ${esc(a.revoked_on)}</span>` : fdate(a.reviewed_on) + (due(a) ? ` <span class="badge wait">${esc(tr('تحتاج مراجعة'))}</span>` : '') },
        { t: '', h: a => a.revoked_on ? '' : `<div class="row" style="gap:4px;flex-wrap:nowrap"><button class="btn sm" data-itrv="${a.id}">${esc(tr('تأكيد'))}</button><button class="btn sm danger" data-itrk="${a.id}">${esc(tr('إغلاق'))}</button></div>` }],
        live.concat(ac.filter(a => a.revoked_on).slice(0, 100)), { onRow: true, empty: 'لا توجد صلاحيات مسجلة' })}</div>`;
    $('#itxn', box).onclick = () => form(null); bindRows(box, live, form);
    $$('[data-itrv]', box).forEach(b => b.onclick = async e => { e.stopPropagation(); await db.upd('it_access', { id: 'eq.' + b.dataset.itrv }, { reviewed_on: today(), reviewed_by: who }); toast(tr('تم التأكيد')); route(); });
    $$('[data-itrk]', box).forEach(b => b.onclick = async e => { e.stopPropagation(); await db.upd('it_access', { id: 'eq.' + b.dataset.itrk }, { revoked_on: today(), revoked_by: who }); toast(tr('أُغلقت الصلاحية')); route(); });
  }


  if (tab === 'catalog') {   // 0232: what employees can request, with the approver and the checklist IT follows
    const items = await db.get('it_catalog', { company_id: 'eq.' + S.cid, order: 'name' });
    const form = c => dlg(c ? c.name : tr('خدمة جديدة'), `<div class="fg">${field('اسم الخدمة', inp('name', c ? c.name : '', 'maxlength="120" required placeholder="' + esc(tr('مثال: جهاز محمول جديد')) + '"'))}
        ${field('النوع', `<select name="cat">${Object.entries(IT_CAT).filter(([k]) => !['onboarding', 'offboarding'].includes(k)).map(([k, v]) => opt(k, tr(v), c ? c.category : 'request')).join('')}</select>`)}
        ${field('يوافق عليها', `<select name="ap">${Object.entries(IT_APPR).map(([k, v]) => opt(k, tr(v), c ? c.approver : 'manager')).join('')}</select>`)}${field('مدة التنفيذ (أيام)', inp('days', c ? c.days : 3, 'type="number" min="1" max="60"'))}
        ${field('الوصف', inp('desc', c ? c.description || '' : '', 'maxlength="1000"'), 'wide')}
        ${field('خطوات التنفيذ (سطر لكل خطوة)', `<textarea name="tasks" rows="4">${esc(c ? (c.tasks || []).join('\n') : '')}</textarea>`, 'wide')}
        ${c ? field('الحالة', `<select name="act">${opt('true', tr('متاحة'), String(c.active))}${opt('false', tr('موقوفة'), String(c.active))}</select>`) : ''}</div>`,
      async f => { const row = { name: f.name.trim(), category: f.cat, approver: f.ap, days: +f.days || 3, description: blank(f.desc), tasks: f.tasks.split('\n').map(x => x.trim()).filter(Boolean) };
        if (c) await db.upd('it_catalog', { id: 'eq.' + c.id }, Object.assign(row, { active: f.act === 'true' })); else await db.ins('it_catalog', Object.assign(row, { company_id: S.cid })); }, { wide: true });
    box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('كتالوج الخدمات'))}</h2><button class="btn pri" id="itcn">${esc(tr('+ خدمة'))}</button></div>
      <p class="muted small" style="margin-top:0">${esc(tr('يطلبها الموظف من «الدعم الفني». إذا احتاجت موافقة تصل لمن يوافق عليها أولا، ثم تفتح لفريق التقنية بخطواتها.'))}</p>
      ${tbl([{ t: 'الخدمة', h: c => `<b>${esc(c.name)}</b>${c.active ? '' : ` <span class="badge">${esc(tr('موقوفة'))}</span>`}<div class="small muted">${esc(c.description || '')}</div>` },
        { t: 'يوافق عليها', h: c => esc(tr(IT_APPR[c.approver])) }, { t: 'الخطوات', r: 1, h: c => (c.tasks || []).length }, { t: 'المدة', h: c => `<span class="num">${c.days}</span> ${esc(tr('يوم'))}` }], items, { onRow: true, empty: 'لا توجد خدمات' })}</div>`;
    $('#itcn', box).onclick = () => form(null); bindRows(box, items, form);
  }

  if (tab === 'changes') {   // 0232: change management
    const ch = await db.get('it_changes', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 300 });
    const view = c => { const ed = !c || c.status === 'draft';
      const d = dlg(c ? c.no + ' · ' + c.title : tr('طلب تغيير'), `<div class="fg">${field('التغيير', inp('title', c ? c.title : '', 'maxlength="200" required' + (ed ? '' : ' disabled')), 'wide')}
          ${field('النوع', `<select name="kind" ${ed ? '' : 'disabled'}>${Object.entries(IT_CHK).map(([k, v]) => opt(k, tr(v), c ? c.kind : 'normal')).join('')}</select>`)}
          ${field('الخطورة', `<select name="risk" ${ed ? '' : 'disabled'}>${Object.entries(IT_RISK).map(([k, v]) => opt(k, tr(v), c ? c.risk : 'medium')).join('')}</select>`)}
          ${field('من', `<input type="datetime-local" name="s" value="${esc(c && c.starts_at ? String(c.starts_at).slice(0, 16) : '')}" ${ed ? '' : 'disabled'}>`)}${field('إلى', `<input type="datetime-local" name="e" value="${esc(c && c.ends_at ? String(c.ends_at).slice(0, 16) : '')}" ${ed ? '' : 'disabled'}>`)}
          ${field('السبب', `<textarea name="reason" rows="2" maxlength="2000" ${ed ? '' : 'disabled'}>${esc(c ? c.reason || '' : '')}</textarea>`, 'wide')}
          ${field('خطة التنفيذ', `<textarea name="plan" rows="3" maxlength="4000" ${ed ? '' : 'disabled'}>${esc(c ? c.plan || '' : '')}</textarea>`, 'wide')}
          ${field('خطة التراجع', `<textarea name="rb" rows="2" maxlength="4000" ${ed ? '' : 'disabled'}>${esc(c ? c.rollback || '' : '')}</textarea>`, 'wide')}
          ${c && !ed ? `<div class="wide small">${esc(tr('الحالة'))}: <b>${esc(tr(IT_CHS[c.status]))}</b>${c.approver_name ? ' · ' + esc(c.approver_name) : ''}${c.decision_note ? ' · ' + esc(c.decision_note) : ''}${c.result_note ? `<div>${esc(tr('النتيجة'))}: ${esc(c.result_note)}</div>` : ''}</div>` + field('ملاحظة', `<textarea id="chn" rows="2" maxlength="2000"></textarea>`, 'wide')
            + `<div class="wide row" style="gap:6px;flex-wrap:wrap">${c.status === 'submitted' ? `<button type="button" class="btn pri" data-cha="approve">${esc(tr('اعتماد'))}</button><button type="button" class="btn danger" data-cha="reject">${esc(tr('رفض'))}</button>` : ''}
              ${c.status === 'approved' ? `<button type="button" class="btn pri" data-cha="done">${esc(tr('نُفّذ بنجاح'))}</button><button type="button" class="btn danger" data-cha="failed">${esc(tr('فشل التنفيذ'))}</button>` : ''}
              ${['submitted', 'approved'].includes(c.status) ? `<button type="button" class="btn" data-cha="cancelled">${esc(tr('إلغاء'))}</button>` : ''}</div>` : ''}</div>`,
        async f => { if (!ed) return; const row = { title: f.title.trim(), kind: f.kind, risk: f.risk, starts_at: f.s ? new Date(f.s).toISOString() : null, ends_at: f.e ? new Date(f.e).toISOString() : null, reason: blank(f.reason), plan: blank(f.plan), rollback: blank(f.rb) };
          let id = c && c.id; if (c) await db.upd('it_changes', { id: 'eq.' + c.id }, row); else { const [n] = await db.ins('it_changes', Object.assign(row, { company_id: S.cid })); id = n && n.id; }
          if (id) await db.rpc('it_change_step', { p_id: id, p_action: 'submit' }); }, { ok: ed ? tr('إرسال للاعتماد') : tr('إغلاق'), wide: true });
      $$('#dlg [data-cha]').forEach(b => b.onclick = async () => { try { await db.rpc('it_change_step', { p_id: c.id, p_action: b.dataset.cha, p_note: blank($('#chn').value.trim()) }); $('#dlg').close(); route(); } catch (e) { toast(e.message); } });
      return d; };
    box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('إدارة التغييرات'))}</h2><button class="btn pri" id="ichn">${esc(tr('+ طلب تغيير'))}</button></div>
      <p class="muted small" style="margin-top:0">${esc(tr('أي تغيير على الأنظمة أو الشبكة يُعتمد قبل تنفيذه. التغيير القياسي معتمد مسبقا، والعالي الخطورة يعتمده المالك أو مدير النظام، ولا يعتمد صاحب التغيير تغييره.'))}</p>
      ${tbl([{ t: 'الرقم', h: c => `<span class="num">${esc(c.no)}</span>` }, { t: 'التغيير', h: c => esc(c.title) + `<div class="small muted">${esc(tr(IT_CHK[c.kind]))} · ${esc(c.requester_name || '')}</div>` },
        { t: 'الخطورة', h: c => `<span class="badge ${c.risk === 'high' ? 'bad' : c.risk === 'medium' ? 'wait' : ''}">${esc(tr(IT_RISK[c.risk]))}</span>` },
        { t: 'الموعد', h: c => c.starts_at ? `<span class="num">${esc(String(c.starts_at).slice(0, 16).replace('T', ' '))}</span>` : '—' },
        { t: 'الحالة', h: c => `<span class="badge ${['done', 'approved'].includes(c.status) ? 'ok' : ['rejected', 'failed'].includes(c.status) ? 'bad' : 'wait'}">${esc(tr(IT_CHS[c.status]))}</span>` }], ch, { onRow: true, empty: 'لا توجد طلبات تغيير' })}</div>`;
    $('#ichn', box).onclick = () => view(null); bindRows(box, ch, view);
  }

  if (tab === 'problems') {   // 0232: repeated incidents grouped under a problem
    const [pr, tk] = await Promise.all([db.get('it_problems', { company_id: 'eq.' + S.cid, order: 'created_at.desc' }), db.get('it_tickets', { company_id: 'eq.' + S.cid, problem_id: 'not.is.null', select: 'id,no,subject,problem_id' })]);
    const form = p => dlg(p ? p.no + ' · ' + p.title : tr('مشكلة جديدة'), `<div class="fg">${field('المشكلة', inp('title', p ? p.title : '', 'maxlength="200" required'), 'wide')}
        ${field('الوصف', `<textarea name="d" rows="2" maxlength="4000">${esc(p ? p.description || '' : '')}</textarea>`, 'wide')}${field('السبب الجذري', `<textarea name="rc" rows="2" maxlength="4000">${esc(p ? p.root_cause || '' : '')}</textarea>`, 'wide')}
        ${field('الحل المؤقت', `<textarea name="wa" rows="2" maxlength="4000">${esc(p ? p.workaround || '' : '')}</textarea>`, 'wide')}
        ${field('الحالة', `<select name="st">${Object.entries(IT_PRS).map(([k, v]) => opt(k, tr(v), p ? p.status : 'open')).join('')}</select>`)}
        ${p ? `<div class="wide small"><b>${esc(tr('الطلبات المرتبطة'))}:</b> ${tk.filter(t => t.problem_id === p.id).map(t => `<span class="num">${esc(t.no)}</span> ${esc(t.subject)}`).join(' · ') || '—'}</div>` : ''}</div>`,
      async f => { const row = { title: f.title.trim(), description: blank(f.d), root_cause: blank(f.rc), workaround: blank(f.wa), status: f.st, resolved_at: f.st === 'resolved' ? (p && p.resolved_at) || new Date().toISOString() : null };
        if (p) await db.upd('it_problems', { id: 'eq.' + p.id }, row); else await db.ins('it_problems', Object.assign(row, { company_id: S.cid })); }, { wide: true });
    box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('المشكلات'))}</h2><button class="btn pri" id="iprn">${esc(tr('+ مشكلة'))}</button></div>
      <p class="muted small" style="margin-top:0">${esc(tr('اجمع طلبات الدعم المتكررة تحت مشكلة واحدة، وسجّل سببها الجذري وحلها المؤقت. اربط الطلب بالمشكلة من نافذة الطلب.'))}</p>
      ${tbl([{ t: 'الرقم', h: p => `<span class="num">${esc(p.no)}</span>` }, { t: 'المشكلة', h: p => esc(p.title) }, { t: 'الطلبات', r: 1, h: p => tk.filter(t => t.problem_id === p.id).length },
        { t: 'الحالة', h: p => `<span class="badge ${p.status === 'resolved' ? 'ok' : 'wait'}">${esc(tr(IT_PRS[p.status]))}</span>` }], pr, { onRow: true, empty: 'لا توجد مشكلات' })}</div>`;
    $('#iprn', box).onclick = () => form(null); bindRows(box, pr, form);
  }

  if (tab === 'sla') {   // 0232: service level per priority
    const to = today(), from = addDays(to, -90), rows = await db.rpc('it_sla_report', { p_company: S.cid, p_from: from, p_to: to });
    box.innerHTML = `<div class="card"><h2>${esc(tr('مستوى الخدمة آخر 90 يوما'))}</h2>${tbl([{ t: 'الأولوية', h: r => itPriBadge(r.priority) }, { t: 'الطلبات', r: 1, h: r => r.n }, { t: 'تم حلها', r: 1, h: r => r.resolved },
        { t: 'في الموعد', r: 1, h: r => r.resolved ? `<b class="${r.met / r.resolved >= 0.9 ? 'ok' : 'bad'}">${Math.round(100 * r.met / r.resolved)}%</b>` : '—' },
        { t: 'مفتوحة ومتأخرة', r: 1, h: r => r.late_open ? `<span class="bad">${r.late_open}</span>` : 0 }, { t: 'متوسط وقت الحل (ساعة)', r: 1, h: r => r.avg_hours == null ? '—' : r.avg_hours }], rows, { empty: 'لا توجد طلبات' })}
      <p class="muted small">${esc(tr('المستهدف حسب الأولوية: عاجلة 4 ساعات، عالية يوم، عادية 3 أيام، منخفضة 5 أيام. يُحسب بساعات العمل إذا فُعّل ذلك في «الفريق والإعدادات».'))}</p></div>`;
  }

  if (tab === 'team') {
    const [mem, team, [st]] = await Promise.all([db.get('members', { company_id: 'eq.' + S.cid, select: 'user_id,employee_id,role' }), db.get('it_team', { company_id: 'eq.' + S.cid }), db.get('it_settings', { company_id: 'eq.' + S.cid }).catch(() => [])]);
    const can = has('owner', 'admin');
    box.innerHTML = `<div class="card"><h2>${esc(tr('فريق تقنية المعلومات'))}</h2><p class="muted small" style="margin-top:0">${esc(tr('المالك ومدير النظام يرون كل شيء. أضف من يعمل في التقنية ليرى طلبات الدعم والأجهزة والصلاحيات.'))}</p>
      ${tbl([{ t: 'المستخدم', h: m => esc(m.employee_id && em[m.employee_id] ? em[m.employee_id].full_name : m.user_id.slice(0, 8)) + ` <span class="badge">${esc(tr(ROLES[m.role] || m.role))}</span>` },
        { t: 'في فريق التقنية', h: m => ['owner', 'admin'].includes(m.role) ? `<span class="muted small">${esc(tr('دائما'))}</span>` : `<input type="checkbox" data-itt="${m.user_id}" ${team.some(t => t.user_id === m.user_id) ? 'checked' : ''} ${can ? '' : 'disabled'} aria-label="${esc(tr('في فريق التقنية'))}">` }], mem)}</div>`;
    box.insertAdjacentHTML('beforeend', `<div class="card" style="margin-top:14px"><h2>${esc(tr('ربط التقنية بالموارد البشرية'))}</h2>
      <p class="muted small" style="margin-top:0">${esc(tr('عند إضافة موظف جديد يُفتح طلب تجهيز بخطواته، وعند تسجيل انتهاء خدمة موظف يُفتح طلب إيقاف يذكر كل صلاحياته وأجهزته المسجلة.'))}</p>
      <form id="itsf" class="fg"><label class="row" style="gap:8px"><input type="checkbox" name="on" ${st && st.auto_onboard ? 'checked' : ''}> ${esc(tr('طلب تجهيز تلقائي للموظف الجديد'))}</label>
        <label class="row" style="gap:8px"><input type="checkbox" name="off" ${st && st.auto_offboard ? 'checked' : ''}> ${esc(tr('طلب إيقاف تلقائي عند انتهاء الخدمة'))}</label>
        ${field('خطوات التجهيز (سطر لكل خطوة)', `<textarea name="ont" rows="4">${esc(st ? st.onboard_tasks.join('\n') : 'إنشاء البريد الإلكتروني\nإنشاء حسابات الأنظمة حسب الوظيفة\nتجهيز الجهاز وتسليمه\nتعريف الموظف بسياسة استخدام الأجهزة')}</textarea>`, 'wide')}
        ${field('خطوات الإيقاف (تُضاف إليها صلاحياته وأجهزته)', `<textarea name="offt" rows="3">${esc(st ? st.offboard_tasks.join('\n') : 'إيقاف البريد الإلكتروني وتحويله\nنسخ ملفات العمل المهمة\nإيقاف كل الحسابات')}</textarea>`, 'wide')}
        <div class="wide"><h3>${esc(tr('مستوى الخدمة بساعات العمل'))}</h3></div>
        <label class="row" style="gap:8px"><input type="checkbox" name="uh" ${st && st.use_hours ? 'checked' : ''}> ${esc(tr('احسب مواعيد الطلبات بساعات العمل لا بالساعات الفعلية'))}</label>
        ${field('بداية الدوام', `<input type="time" name="ds" value="${esc(st ? String(st.day_start).slice(0, 5) : '08:00')}">`)}${field('نهاية الدوام', `<input type="time" name="de" value="${esc(st ? String(st.day_end).slice(0, 5) : '17:00')}">`)}
        <div class="wide row" style="gap:10px;flex-wrap:wrap">${['الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت'].map((dn, i) => `<label class="small"><input type="checkbox" name="wd${i}" style="width:auto" ${(st ? st.work_days : [0, 1, 2, 3, 4]).includes(i) ? 'checked' : ''}> ${esc(tr(dn))}</label>`).join('')}</div>
        <p class="muted small wide">${esc(tr('تُستثنى العطل الرسمية المسجلة في المنشأة. الأولوية العاجلة 4 ساعات عمل، والعالية يوم عمل، والعادية 3 أيام عمل، والمنخفضة 5 أيام عمل.'))}</p>
        <div class="wide"><button type="submit" class="btn pri" id="itss">${esc(tr('حفظ'))}</button></div></form></div>`);
    $('#itsf', box).onsubmit = async ev => { ev.preventDefault(); const f = formData($('#itsf', box)), lines = v => (v || '').split('\n').map(x => x.trim()).filter(Boolean);
      const wd = [0, 1, 2, 3, 4, 5, 6].filter(i => f['wd' + i]); if (!wd.length) { toast(tr('اختر يوم عمل واحدا على الأقل')); return; }
      const row = { company_id: S.cid, auto_onboard: !!f.on, auto_offboard: !!f.off, onboard_tasks: lines(f.ont), offboard_tasks: lines(f.offt), use_hours: !!f.uh, day_start: f.ds || '08:00', day_end: f.de || '17:00', work_days: wd, updated_at: new Date().toISOString() };
      try { if (st) await db.upd('it_settings', { company_id: 'eq.' + S.cid }, row); else await db.ins('it_settings', row); toast(tr('تم الحفظ')); route(); } catch (e) { toast(e.message); } };
    $$('[data-itt]', box).forEach(c => c.onchange = async () => { try { await db.rpc('it_team_set', { p_company: S.cid, p_user: c.dataset.itt, p_on: c.checked }); toast(tr('تم الحفظ')); } catch (e) { c.checked = !c.checked; toast(e.message); } });
  }
};
