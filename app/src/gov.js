'use strict';
/* ===== «الحوكمة ومجلس الإدارة» (0227): the governance team's page (#/gov: meetings and resolutions, boards and committees, the
   authority matrix, team), the authority matrix for everyone (#/doa, printable) and the resolutions assigned to me (#/myres).
   Waad states no legal quorum or notice period: the company records its own. ===== */
const GB_KIND = { board: 'مجلس الإدارة', committee: 'لجنة', assembly: 'الجمعية العامة', management: 'لجنة إدارية', other: 'أخرى' };
const GM_ROLE = { chair: 'رئيس', vice_chair: 'نائب الرئيس', member: 'عضو', independent: 'عضو مستقل', secretary: 'أمين السر', observer: 'مراقب' };
const GM_ST = { planned: 'مجدول', held: 'منعقد', cancelled: 'ملغى' };
const GR_ST = { open: 'لم يبدأ', in_progress: 'قيد التنفيذ', done: 'منفّذ', cancelled: 'ملغى' };
const govTeam = () => has('owner', 'admin') || !!S.govTeam;
const grBadge = r => `<span class="badge ${r.status === 'done' ? 'ok' : r.status === 'cancelled' ? '' : r.due && r.due < today() ? 'bad' : 'wait'}">${esc(tr(GR_ST[r.status]))}${r.status !== 'done' && r.due && r.due < today() ? ' · ' + esc(tr('متأخر')) : ''}</span>`;

// the authority matrix, for everyone (printable)
const doaTable = rows => tbl([{ t: 'المجال', h: r => esc(r.area) }, { t: 'الإجراء', h: r => esc(r.action) },
  { t: 'من', r: 1, h: r => r.limit_from != null ? money(r.limit_from) : '—' }, { t: 'إلى', r: 1, h: r => r.limit_to != null ? money(r.limit_to) : esc(tr('بلا حد')) },
  { t: 'يعتمده', h: r => `<b>${esc(r.approver)}</b>${r.second_approver ? `<div class="small muted">${esc(tr('ثم'))} ${esc(r.second_approver)}</div>` : ''}` }, { t: 'ملاحظات', h: r => esc(r.notes || '') }], rows, { onRow: govTeam(), empty: 'لم يُحدد جدول الصلاحيات بعد' });
VIEWS['#/doa'] = async page => {
  const rows = await db.get('doa_rules', { company_id: 'eq.' + S.cid, order: 'sort,area,limit_from.nullsfirst' });
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('جدول الصلاحيات المالية والإدارية'))}</h1><div class="muted">${esc(tr('من يعتمد ماذا، وحتى أي مبلغ، كما أقرته المنشأة.'))}</div></div><button class="btn" id="doap">${esc(tr('طباعة'))}</button></div>
    <div class="card">${doaTable(rows)}</div>`;
  $('#doap', page).onclick = () => window.print();
};
// resolutions assigned to me: report progress
VIEWS['#/myres'] = async page => {
  const rs = S.emp ? await db.get('gov_resolutions', { owner_emp: 'eq.' + S.emp, order: 'due.nullslast' }).catch(() => []) : [];
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('القرارات المكلّف بها'))}</h1><div class="muted">${esc(tr('قرارات المجلس أو اللجان المطلوب منك تنفيذها، حدّث حالتها هنا.'))}</div></div></div>
    <div class="card">${tbl([{ t: 'القرار', h: r => `<span class="num">${esc(r.no)}</span> ${esc(r.text)}` }, { t: 'الموعد', h: r => fdate(r.due) }, { t: 'الحالة', h: grBadge }], rs, { onRow: true, empty: 'لا توجد قرارات مكلّف بها' })}</div>`;
  bindRows(page, rs, r => dlg(r.no, `<p>${esc(r.text)}</p><div class="fg">${field('الحالة', `<select name="st">${['open', 'in_progress', 'done'].map(k => opt(k, tr(GR_ST[k]), r.status)).join('')}</select>`)}
    ${field('ما تم', `<textarea name="fu" rows="3" maxlength="4000">${esc(r.followup || '')}</textarea>`, 'wide')}</div>`, async f => { await db.rpc('gov_resolution_progress', { p_id: r.id, p_status: f.st, p_followup: f.fu }); }));
};

VIEWS['#/gov'] = async (page, arg, q) => {
  if (!govTeam()) { page.innerHTML = `<div class="note">${esc(tr('هذه الصفحة لأمانة المجلس.'))} <a href="#/doa">${esc(tr('جدول الصلاحيات'))}</a></div>`; return; }
  const tab = (q && q.get && q.get('t')) || 'meetings';
  const [al, bodies, em] = await Promise.all([db.rpc('gov_alerts', { p_company: S.cid }), db.get('gov_bodies', { company_id: 'eq.' + S.cid, order: 'kind,name' }), employeesMap()]);
  const bn = id => (bodies.find(b => b.id === id) || {}).name || '—', act = Object.values(em).filter(e => !e.end_date);
  const TABS = [['meetings', 'الاجتماعات والقرارات'], ['bodies', 'المجالس واللجان'], ['doa', 'جدول الصلاحيات'], ['team', 'أمانة المجلس']];
  const alerts = [].concat(al.meetings.map(m => `${esc(tr('اجتماع'))} <b>${esc(m.body)}</b> <span class="num">${esc(String(m.at).slice(0, 16).replace('T', ' '))}</span>${m.place ? ' · ' + esc(m.place) : ''}`),
    al.overdue.map(r => `${esc(tr('قرار متأخر'))} <span class="num">${esc(r.no)}</span>: ${esc(r.text)}${r.owner ? ' · ' + esc(r.owner) : ''} · <span class="num">${esc(r.due)}</span>`),
    al.terms_ending.map(b => `${esc(tr('تنتهي دورة'))} <b>${esc(b.name)}</b> <span class="num">${esc(b.term_to)}</span>`), al.minutes_missing ? [`${esc(tr('اجتماعات منعقدة بلا محضر'))}: <b class="num">${al.minutes_missing}</b>`] : []);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('الحوكمة ومجلس الإدارة'))}</h1><div class="muted">${esc(tr('المجالس واللجان، واجتماعاتها ومحاضرها، والقرارات ومتابعة تنفيذها، وجدول الصلاحيات.'))}</div></div><a class="btn" href="#/doa">${esc(tr('جدول الصلاحيات'))}</a></div>
    <div class="grid" style="margin-bottom:14px">${[['قرارات قيد المتابعة', al.open], ['قرارات متأخرة', al.overdue.length], ['مستحقة خلال أسبوعين', al.due_soon], ['اجتماعات قادمة', al.meetings.length]]
      .map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num ${t === 'قرارات متأخرة' && v ? 'bad' : ''}">${v}</div></div>`).join('')}</div>
    ${alerts.length ? `<div class="card" style="margin-bottom:14px"><h2>${esc(tr('ما يحتاج انتباهك'))}</h2>${alerts.map(a => `<div class="small" style="padding:4px 0">• ${a}</div>`).join('')}</div>` : ''}
    <nav class="tabs ctabs" style="margin-bottom:12px;flex-wrap:wrap">${TABS.map(([k, t]) => `<a href="#/gov?t=${k}" class="${k === tab ? 'on' : ''}">${esc(tr(t))}</a>`).join('')}</nav><div id="gvbody"></div>`;
  const box = $('#gvbody', page);
  const empSel = (n, v) => `<select name="${n}"><option value="">—</option>${act.map(e => opt(e.id, e.full_name + ' (' + e.emp_no + ')', v)).join('')}</select>`;

  if (tab === 'meetings') {
    if (!bodies.length) { box.innerHTML = `<div class="note">${esc(tr('أضف مجلس الإدارة أو اللجان أولا من تبويب «المجالس واللجان».'))}</div>`; return; }
    const [ms, rs] = await Promise.all([db.get('gov_meetings', { company_id: 'eq.' + S.cid, order: 'at.desc' }), db.get('gov_resolutions', { company_id: 'eq.' + S.cid, order: 'created_at' })]);
    const resForm = (m, r) => dlg(r ? r.no : tr('قرار جديد'), `<div class="fg">${field('نص القرار', `<textarea name="text" rows="3" maxlength="4000" required>${esc(r ? r.text : '')}</textarea>`, 'wide')}
        ${field('موافق', inp('vf', r && r.votes_for != null ? r.votes_for : '', 'type="number" min="0"'))}${field('معارض', inp('va', r && r.votes_against != null ? r.votes_against : '', 'type="number" min="0"'))}${field('ممتنع', inp('vb', r && r.votes_abstain != null ? r.votes_abstain : '', 'type="number" min="0"'))}
        ${field('المسؤول عن التنفيذ (موظف)', empSel('emp', r ? r.owner_emp : ''))}${field('أو اسم المسؤول', inp('own', r ? r.owner_name || '' : '', 'maxlength="150"'))}${field('موعد التنفيذ', `<input type="date" name="due" value="${esc(r ? r.due || '' : '')}">`)}
        ${r ? field('الحالة', `<select name="st">${Object.entries(GR_ST).map(([k, v]) => opt(k, tr(v), r.status)).join('')}</select>`) + field('المتابعة', `<textarea name="fu" rows="2" maxlength="4000">${esc(r.followup || '')}</textarea>`, 'wide') : ''}</div>`,
      async f => { const emp = blank(f.emp), row = { text: f.text.trim(), votes_for: blank(f.vf), votes_against: blank(f.va), votes_abstain: blank(f.vb), owner_emp: emp, owner_name: blank(f.own) || (emp && em[emp] ? em[emp].full_name : null), due: blank(f.due) };
        if (r) await db.upd('gov_resolutions', { id: 'eq.' + r.id }, Object.assign(row, { status: f.st, followup: blank(f.fu) })); else await db.ins('gov_resolutions', Object.assign(row, { meeting_id: m.id, company_id: S.cid })); }, { wide: true });
    const meetForm = m => dlg(m ? m.no + ' · ' + bn(m.body_id) : tr('اجتماع جديد'), `<div class="fg">${field('المجلس أو اللجنة', `<select name="body" required>${bodies.filter(b => b.active || (m && m.body_id === b.id)).map(b => opt(b.id, b.name, m ? m.body_id : '')).join('')}</select>`)}
        ${field('الموعد', `<input type="datetime-local" name="at" required value="${esc(m ? String(m.at).slice(0, 16) : '')}">`)}${field('المكان', inp('place', m ? m.place || '' : '', 'maxlength="200"'))}
        ${field('الحالة', `<select name="st">${Object.entries(GM_ST).map(([k, v]) => opt(k, tr(v), m ? m.status : 'planned')).join('')}</select>`)}
        ${field('جدول الأعمال', `<textarea name="agenda" rows="4" maxlength="6000">${esc(m ? m.agenda || '' : '')}</textarea>`, 'wide')}
        ${m ? field('الحضور', `<textarea name="att" rows="2" maxlength="2000">${esc(m.attendees || '')}</textarea>`, 'wide') + field('اكتمل النصاب', `<select name="q">${opt('', '—', m.quorum_met == null ? '' : String(m.quorum_met))}${opt('true', tr('نعم'), String(m.quorum_met))}${opt('false', tr('لا'), String(m.quorum_met))}</select>`)
          + field('المحضر', `<textarea name="min" rows="6" maxlength="20000">${esc(m.minutes || '')}</textarea>`, 'wide')
          + `<div class="wide"><h3>${esc(tr('القرارات'))}</h3>${rs.filter(r => r.meeting_id === m.id).map(r => `<div class="small" style="border-bottom:1px solid var(--line);padding:6px 0"><span class="num">${esc(r.no)}</span> ${esc(r.text)} ${grBadge(r)}${r.owner_name ? ' · ' + esc(r.owner_name) : ''}${r.due ? ' · <span class="num">' + esc(r.due) + '</span>' : ''}</div>`).join('') || `<p class="muted small">${esc(tr('لا توجد قرارات'))}</p>`}
            <button type="button" class="btn sm" id="grn" style="margin-top:8px">${esc(tr('+ قرار'))}</button></div>` : ''}</div>`,
      async f => { const row = { body_id: f.body, at: new Date(f.at).toISOString(), place: blank(f.place), status: f.st, agenda: blank(f.agenda) };
        if (!m) { await db.ins('gov_meetings', Object.assign(row, { company_id: S.cid })); return; }
        await db.upd('gov_meetings', { id: 'eq.' + m.id }, Object.assign(row, { attendees: blank(f.att), quorum_met: f.q === '' ? null : f.q === 'true', minutes: blank(f.min) })); }, { wide: true });
    const openR = rs.filter(r => ['open', 'in_progress'].includes(r.status));
    box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('الاجتماعات'))}</h2><button class="btn pri" id="gmn">${esc(tr('+ اجتماع'))}</button></div>
      ${tbl([{ t: 'الاجتماع', h: m => `<span class="num">${esc(m.no)}</span> <b>${esc(bn(m.body_id))}</b><div class="small muted">${esc(m.place || '')}</div>` }, { t: 'الموعد', h: m => `<span class="num">${esc(String(m.at).slice(0, 16).replace('T', ' '))}</span>` },
        { t: 'القرارات', r: 1, h: m => rs.filter(r => r.meeting_id === m.id).length }, { t: 'المحضر', h: m => m.minutes ? `<span class="badge ok">${esc(tr('مكتمل'))}</span>` : m.status === 'held' ? `<span class="badge bad">${esc(tr('ناقص'))}</span>` : '—' },
        { t: 'الحالة', h: m => `<span class="badge ${m.status === 'held' ? 'ok' : m.status === 'planned' ? 'wait' : ''}">${esc(tr(GM_ST[m.status]))}</span>` }], ms, { onRow: true, empty: 'لا توجد اجتماعات' })}</div>
      <div class="card" id="grt" style="margin-top:14px"><h2>${esc(tr('القرارات قيد المتابعة'))}</h2>${tbl([{ t: 'القرار', h: r => `<span class="num">${esc(r.no)}</span> ${esc(r.text)}` }, { t: 'المسؤول', h: r => esc(r.owner_name || '—') },
        { t: 'الموعد', h: r => fdate(r.due) }, { t: 'الحالة', h: grBadge }], openR, { onRow: true, empty: 'لا توجد قرارات مفتوحة' })}</div>`;
    $('#gmn', box).onclick = () => meetForm(null);
    bindRows($$('.card', box)[0], ms, m => { const d = meetForm(m); setTimeout(() => { const b = $('#grn'); if (b) b.onclick = () => { $('#dlg').close(); resForm(m, null); }; }, 50); return d; });
    bindRows($('#grt', box), openR, r => resForm(ms.find(m => m.id === r.meeting_id), r));
  }

  if (tab === 'bodies') {
    const mem = await db.get('gov_members', { company_id: 'eq.' + S.cid, order: 'role' });
    const form = b => dlg(b ? b.name : tr('مجلس أو لجنة'), `<div class="fg">${field('الاسم', inp('name', b ? b.name : '', 'maxlength="120" required'))}${field('النوع', `<select name="kind">${Object.entries(GB_KIND).map(([k, v]) => opt(k, tr(v), b ? b.kind : 'board')).join('')}</select>`)}
        ${field('بداية الدورة', `<input type="date" name="tf" value="${esc(b ? b.term_from || '' : '')}">`)}${field('نهاية الدورة', `<input type="date" name="tt" value="${esc(b ? b.term_to || '' : '')}">`)}
        ${field('المهام والصلاحيات', `<textarea name="mandate" rows="3" maxlength="2000">${esc(b ? b.mandate || '' : '')}</textarea>`, 'wide')}
        ${b ? `<div class="wide"><h3>${esc(tr('الأعضاء'))}</h3>${mem.filter(x => x.body_id === b.id).map(x => `<div class="small row" style="justify-content:space-between;border-bottom:1px solid var(--line);padding:5px 0"><span><b>${esc(x.name)}</b> · ${esc(tr(GM_ROLE[x.role]))}</span><button type="button" class="btn sm danger" data-gmd="${x.id}">${esc(tr('حذف'))}</button></div>`).join('') || `<p class="muted small">${esc(tr('لا يوجد أعضاء'))}</p>`}
          <div class="row" style="gap:6px;margin-top:8px;flex-wrap:wrap"><input name="mn" placeholder="${esc(tr('اسم العضو'))}" maxlength="150" style="width:auto"><select name="mr" style="width:auto">${Object.entries(GM_ROLE).map(([k, v]) => opt(k, tr(v), 'member')).join('')}</select>${empSel('me', '')}</div>
          <p class="muted small">${esc(tr('لإضافة عضو اكتب اسمه أو اختر موظفا ثم احفظ.'))}</p></div>` + field('الحالة', `<select name="act">${opt('true', tr('نشط'), String(b.active))}${opt('false', tr('منتهي'), String(b.active))}</select>`) : ''}</div>`,
      async f => { const row = { name: f.name.trim(), kind: f.kind, term_from: blank(f.tf), term_to: blank(f.tt), mandate: blank(f.mandate) };
        if (!b) { await db.ins('gov_bodies', Object.assign(row, { company_id: S.cid })); return; }
        await db.upd('gov_bodies', { id: 'eq.' + b.id }, Object.assign(row, { active: f.act === 'true' }));
        const me = blank(f.me), nm = (f.mn || '').trim() || (me && em[me] ? em[me].full_name : '');
        if (nm) await db.ins('gov_members', { body_id: b.id, company_id: S.cid, name: nm, role: f.mr, employee_id: me }); }, { wide: true });
    box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('المجالس واللجان'))}</h2><button class="btn pri" id="gbn">${esc(tr('+ مجلس أو لجنة'))}</button></div>
      ${tbl([{ t: 'الاسم', h: b => `<b>${esc(b.name)}</b>${b.active ? '' : ` <span class="badge">${esc(tr('منتهي'))}</span>`}<div class="small muted">${esc(tr(GB_KIND[b.kind]))}</div>` },
        { t: 'الأعضاء', r: 1, h: b => mem.filter(x => x.body_id === b.id).length }, { t: 'الرئيس', h: b => esc((mem.find(x => x.body_id === b.id && x.role === 'chair') || {}).name || '—') },
        { t: 'الدورة', h: b => `<span class="num">${esc(b.term_from || '')}${b.term_to ? ' – ' + esc(b.term_to) : ''}</span>` }], bodies, { onRow: true, empty: 'لا توجد مجالس أو لجان' })}</div>`;
    $('#gbn', box).onclick = () => form(null);
    bindRows(box, bodies, b => { const d = form(b); setTimeout(() => $$('[data-gmd]').forEach(x => x.onclick = async () => { await db.del('gov_members', { id: 'eq.' + x.dataset.gmd }); x.closest('.row').remove(); }), 50); return d; });
  }

  if (tab === 'doa') {
    const rows = await db.get('doa_rules', { company_id: 'eq.' + S.cid, order: 'sort,area,limit_from.nullsfirst' });
    const form = r => dlg(r ? r.action : tr('صلاحية'), `<div class="fg">${field('المجال', `<input name="area" list="doal" maxlength="120" required value="${esc(r ? r.area : '')}"><datalist id="doal">${['المشتريات', 'المدفوعات', 'المبيعات والخصومات', 'التوظيف', 'الرواتب والمكافآت', 'العقود', 'الأصول', 'الموازنة', 'القروض والضمانات'].map(x => `<option value="${esc(x)}">`).join('')}</datalist>`)}
        ${field('الإجراء', inp('action', r ? r.action : '', 'maxlength="200" required'))}${field('من مبلغ', inp('lf', r && r.limit_from != null ? r.limit_from : '', 'type="number" min="0" step="0.01"'))}${field('إلى مبلغ (فارغ = بلا حد)', inp('lt', r && r.limit_to != null ? r.limit_to : '', 'type="number" min="0" step="0.01"'))}
        ${field('يعتمده', inp('ap', r ? r.approver : '', 'maxlength="150" required placeholder="' + esc(tr('مثال: المدير المالي')) + '"'))}${field('ثم (اعتماد ثانٍ)', inp('ap2', r ? r.second_approver || '' : '', 'maxlength="150"'))}
        ${field('ملاحظات', inp('notes', r ? r.notes || '' : '', 'maxlength="1000"'), 'wide')}${field('الترتيب', inp('sort', r ? r.sort : rows.length, 'type="number"'))}</div>`,
      async f => { const row = { area: f.area.trim(), action: f.action.trim(), limit_from: blank(f.lf), limit_to: blank(f.lt), approver: f.ap.trim(), second_approver: blank(f.ap2), notes: blank(f.notes), sort: +f.sort || 0 };
        if (r) await db.upd('doa_rules', { id: 'eq.' + r.id }, row); else await db.ins('doa_rules', Object.assign(row, { company_id: S.cid })); });
    box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('جدول الصلاحيات المالية والإدارية'))}</h2><button class="btn pri" id="doan">${esc(tr('+ صلاحية'))}</button></div>
      <p class="muted small" style="margin-top:0">${esc(tr('يراه كل موظفي المنشأة من «جدول الصلاحيات». لتطبيق الاعتماد فعليا على المستندات استخدم «مسارات الاعتماد».'))}</p>${doaTable(rows)}</div>`;
    $('#doan', box).onclick = () => form(null); bindRows(box, rows, form);
  }

  if (tab === 'team') {
    const [mem, team] = await Promise.all([db.get('members', { company_id: 'eq.' + S.cid, select: 'user_id,employee_id,role' }), db.get('gov_team', { company_id: 'eq.' + S.cid })]);
    const can = has('owner', 'admin');
    box.innerHTML = `<div class="card"><h2>${esc(tr('أمانة المجلس'))}</h2><p class="muted small" style="margin-top:0">${esc(tr('المالك ومدير النظام يرون كل شيء. أضف أمين سر المجلس ومن يتابع القرارات.'))}</p>
      ${tbl([{ t: 'المستخدم', h: m => esc(m.employee_id && em[m.employee_id] ? em[m.employee_id].full_name : m.user_id.slice(0, 8)) + ` <span class="badge">${esc(tr(ROLES[m.role] || m.role))}</span>` },
        { t: 'في أمانة المجلس', h: m => ['owner', 'admin'].includes(m.role) ? `<span class="muted small">${esc(tr('دائما'))}</span>` : `<input type="checkbox" data-gvt="${m.user_id}" ${team.some(t => t.user_id === m.user_id) ? 'checked' : ''} ${can ? '' : 'disabled'} aria-label="${esc(tr('في أمانة المجلس'))}">` }], mem)}</div>`;
    $$('[data-gvt]', box).forEach(c => c.onchange = async () => { try { await db.rpc('gov_team_set', { p_company: S.cid, p_user: c.dataset.gvt, p_on: c.checked }); toast(tr('تم الحفظ')); } catch (e) { c.checked = !c.checked; toast(e.message); } });
  }
};
