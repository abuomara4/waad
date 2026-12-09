'use strict';
/* ===== «تقنية المعلومات» (0225): the IT team's page (#/it: helpdesk, devices, software and seats, access register, team) and every
   employee's own page (#/myit: open a ticket, follow it, my devices and access). The IT team = owner, system admin, or a member the
   owner named (it_team). Response targets by priority are the company's own (urgent 4 h, high 1 day, normal 3 days, low 5 days). ===== */
const IT_CAT = { hardware: 'جهاز', software: 'برنامج', access: 'صلاحية أو حساب', network: 'شبكة وإنترنت', email: 'بريد إلكتروني', printer: 'طابعة', other: 'أخرى' };
const IT_PRI = { low: 'منخفضة', normal: 'عادية', high: 'عالية', urgent: 'عاجلة' };
const IT_ST = { open: 'جديد', in_progress: 'قيد العمل', waiting: 'بانتظار المستخدم', resolved: 'تم الحل', closed: 'مغلق' };
const IT_KIND = { laptop: 'حاسب محمول', desktop: 'حاسب مكتبي', phone: 'جوال', tablet: 'جهاز لوحي', monitor: 'شاشة', printer: 'طابعة', server: 'خادم', network: 'جهاز شبكة', storage: 'تخزين', other: 'أخرى' };
const IT_AST = { in_stock: 'في المخزن', assigned: 'مسلّم لموظف', repair: 'في الصيانة', retired: 'مستبعد', lost: 'مفقود' };
const IT_SWK = { subscription: 'اشتراك', perpetual: 'ترخيص دائم', free: 'مجاني', domain: 'نطاق (دومين)', cloud: 'خدمة سحابية' };
const IT_BILL = { monthly: 'شهري', yearly: 'سنوي', once: 'مرة واحدة' };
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
  const notes = await db.get('it_ticket_notes', { ticket_id: 'eq.' + t.id, order: 'at' }).catch(() => []);
  const team = itTeam(), mem = team ? await db.get('members', { company_id: 'eq.' + S.cid, select: 'user_id,employee_id' }).catch(() => []) : [], em = team ? await employeesMap() : {};
  const nm = m => (m.employee_id && em[m.employee_id] ? em[m.employee_id].full_name : m.user_id.slice(0, 8));
  const d = modal(t.no + ' · ' + t.subject, `<p class="small muted" style="margin-top:0">${esc(t.requester_name || '')} · ${esc(tr(IT_CAT[t.category]))} · ${itPriBadge(t.priority)} · ${itStBadge(t)}
      · ${esc(tr('المستهدف'))} <span class="num">${esc(String(t.due_at).slice(0, 16).replace('T', ' '))}</span></p>
    ${t.body ? `<p style="white-space:pre-wrap">${esc(t.body)}</p>` : ''}${t.resolution ? `<div class="note ok"><b>${esc(tr('الحل'))}:</b> ${esc(t.resolution)}</div>` : ''}
    <h3>${esc(tr('المتابعة'))}</h3>${notes.length ? notes.map(n => `<div class="small" style="border-bottom:1px solid var(--line);padding:6px 0"><b>${esc(n.by_name || '')}</b> <span class="muted num">${esc(String(n.at).slice(0, 16).replace('T', ' '))}</span><div style="white-space:pre-wrap">${esc(n.body)}</div></div>`).join('') : `<p class="muted small">${esc(tr('لا توجد ملاحظات بعد'))}</p>`}
    <div class="fg" style="margin-top:10px">${field('ملاحظة', `<textarea id="itn" rows="2" maxlength="2000"></textarea>`, 'wide')}
    ${team ? field('الحالة', `<select id="its">${Object.entries(IT_ST).map(([k, v]) => opt(k, tr(v), t.status)).join('')}</select>`) + field('المكلّف', `<select id="ita"><option value="">—</option>${mem.map(m => opt(m.user_id, nm(m), t.assignee)).join('')}</select>`) + field('الحل', `<textarea id="itr" rows="2" maxlength="2000">${esc(t.resolution || '')}</textarea>`, 'wide') : ''}</div>`, {
    ok: tr('حفظ'), wide: true, onOk: async (f, dd) => {
      const note = $('#itn', dd).value.trim(); if (note) await db.rpc('it_ticket_note', { p_id: t.id, p_body: note });
      if (team) await db.rpc('it_ticket_update', { p_id: t.id, p_status: $('#its', dd).value, p_assignee: blank($('#ita', dd).value), p_resolution: blank($('#itr', dd).value.trim()) });
      route(); } });
  if (!team && !['resolved', 'closed'].includes(t.status)) $('.mb', d) && $('.mb', d).insertAdjacentHTML('afterbegin', `<button type="button" class="btn" id="itcl">${esc(tr('إغلاق الطلب'))}</button>`);
  const cl = $('#itcl', d); if (cl) cl.onclick = async () => { await db.rpc('it_ticket_update', { p_id: t.id, p_status: 'closed' }); d.close(); route(); };
}

/* ---------- every employee: my tickets, my devices, my access ---------- */
VIEWS['#/myit'] = async page => {
  const [tk, as, ac] = await Promise.all([db.get('it_tickets', { company_id: 'eq.' + S.cid, requester: 'eq.' + S.session.user.id, order: 'created_at.desc' }).catch(() => []),
    S.emp ? db.get('it_assets', { employee_id: 'eq.' + S.emp, order: 'tag' }).catch(() => []) : [], S.emp ? db.get('it_access', { employee_id: 'eq.' + S.emp, revoked_on: 'is.null', order: 'system' }).catch(() => []) : []]);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('الدعم الفني'))}</h1><div class="muted">${esc(tr('ارفع طلبك لفريق تقنية المعلومات وتابعه هنا.'))}</div></div><button class="btn pri" id="itnew">${esc(tr('طلب دعم فني'))}</button></div>
    <div class="card"><h2>${esc(tr('طلباتي'))}</h2>${tbl([{ t: 'الرقم', h: t => `<span class="num">${esc(t.no)}</span>` }, { t: 'الموضوع', h: t => esc(t.subject) + `<div class="small muted">${esc(tr(IT_CAT[t.category]))}</div>` },
      { t: 'الأولوية', h: t => itPriBadge(t.priority) }, { t: 'الحالة', h: itStBadge }, { t: 'التاريخ', h: t => `<span class="num">${esc(String(t.created_at).slice(0, 10))}</span>` }], tk, { onRow: true, empty: 'لا توجد طلبات' })}</div>
    <div class="g2p">
      <div class="card"><h2>${esc(tr('أجهزتي'))}</h2>${tbl([{ t: 'الجهاز', h: a => `<b class="num">${esc(a.tag)}</b> ${esc(tr(IT_KIND[a.kind]))}<div class="small muted">${esc([a.brand, a.model].filter(Boolean).join(' '))}</div>` }, { t: 'منذ', h: a => fdate(a.assigned_on) }], as, { empty: 'لا توجد أجهزة مسجلة باسمك' })}</div>
      <div class="card"><h2>${esc(tr('صلاحياتي في الأنظمة'))}</h2>${tbl([{ t: 'النظام', h: a => esc(a.system) + (a.level ? `<div class="small muted">${esc(a.level)}</div>` : '') }, { t: 'منذ', h: a => fdate(a.granted_on) }], ac, { empty: 'لا توجد صلاحيات مسجلة' })}</div></div>`;
  $('#itnew', page).onclick = () => itTicketForm(as);
  bindRows(page.querySelector('.card'), tk, t => itTicketView(t));
};

/* ---------- the IT team ---------- */
VIEWS['#/it'] = async (page, arg, q) => {
  if (!itTeam()) { page.innerHTML = `<div class="note">${esc(tr('هذه الصفحة لفريق تقنية المعلومات. لطلب دعم فني افتح «الدعم الفني».'))} <a href="#/myit">${esc(tr('الدعم الفني'))}</a></div>`; return; }
  const tab = (q && q.get && q.get('t')) || 'tickets';
  const [al, em] = await Promise.all([db.rpc('it_alerts', { p_company: S.cid }), employeesMap()]);
  const en = id => (em[id] || {}).full_name || '—', act = Object.values(em).filter(e => !e.end_date);
  const empSel = (n, v, req) => `<select name="${n}" ${req ? 'required' : ''}><option value="">—</option>${act.map(e => opt(e.id, e.full_name + ' (' + e.emp_no + ')', v)).join('')}</select>`;
  const TABS = [['tickets', 'طلبات الدعم'], ['assets', 'الأجهزة'], ['software', 'البرامج والاشتراكات'], ['access', 'صلاحيات الأنظمة'], ['team', 'فريق التقنية']];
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

  if (tab === 'team') {
    const [mem, team] = await Promise.all([db.get('members', { company_id: 'eq.' + S.cid, select: 'user_id,employee_id,role' }), db.get('it_team', { company_id: 'eq.' + S.cid })]);
    const can = has('owner', 'admin');
    box.innerHTML = `<div class="card"><h2>${esc(tr('فريق تقنية المعلومات'))}</h2><p class="muted small" style="margin-top:0">${esc(tr('المالك ومدير النظام يرون كل شيء. أضف من يعمل في التقنية ليرى طلبات الدعم والأجهزة والصلاحيات.'))}</p>
      ${tbl([{ t: 'المستخدم', h: m => esc(m.employee_id && em[m.employee_id] ? em[m.employee_id].full_name : m.user_id.slice(0, 8)) + ` <span class="badge">${esc(tr(ROLES[m.role] || m.role))}</span>` },
        { t: 'في فريق التقنية', h: m => ['owner', 'admin'].includes(m.role) ? `<span class="muted small">${esc(tr('دائما'))}</span>` : `<input type="checkbox" data-itt="${m.user_id}" ${team.some(t => t.user_id === m.user_id) ? 'checked' : ''} ${can ? '' : 'disabled'} aria-label="${esc(tr('في فريق التقنية'))}">` }], mem)}</div>`;
    $$('[data-itt]', box).forEach(c => c.onchange = async () => { try { await db.rpc('it_team_set', { p_company: S.cid, p_user: c.dataset.itt, p_on: c.checked }); toast(tr('تم الحفظ')); } catch (e) { c.checked = !c.checked; toast(e.message); } });
  }
};
