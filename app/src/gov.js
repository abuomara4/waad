'use strict';
/* ===== «الحوكمة ومجلس الإدارة» (0227): the governance team's page (#/gov: meetings and resolutions, boards and committees, the
   authority matrix, team), the authority matrix for everyone (#/doa, printable) and the resolutions assigned to me (#/myres).
   Waad states no legal quorum or notice period: the company records its own. ===== */
const GB_KIND = { board: 'مجلس الإدارة', committee: 'لجنة', assembly: 'الجمعية العامة', management: 'لجنة إدارية', other: 'أخرى' };
const GM_ROLE = { chair: 'رئيس', vice_chair: 'نائب الرئيس', member: 'عضو', independent: 'عضو مستقل', secretary: 'أمين السر', observer: 'مراقب' };
const GM_ST = { planned: 'مجدول', held: 'منعقد', cancelled: 'ملغى' };
const GR_ST = { open: 'لم يبدأ', in_progress: 'قيد التنفيذ', done: 'منفّذ', cancelled: 'ملغى' };
const GV_V = { for: 'موافق', against: 'معارض', abstain: 'ممتنع' };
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
  const TABS = [['meetings', 'الاجتماعات والقرارات'], ['circular', 'التصويت والقرارات بالتمرير'], ['bodies', 'المجالس واللجان'], ['disclosures', 'الإفصاحات'], ['policies', 'السياسات'], ['risks', 'المخاطر والمراجعة'], ['doa', 'جدول الصلاحيات'], ['team', 'أمانة المجلس']];
  const alerts = [].concat(al.meetings.map(m => `${esc(tr('اجتماع'))} <b>${esc(m.body)}</b> <span class="num">${esc(String(m.at).slice(0, 16).replace('T', ' '))}</span>${m.place ? ' · ' + esc(m.place) : ''}`),
    al.overdue.map(r => `${esc(tr('قرار متأخر'))} <span class="num">${esc(r.no)}</span>: ${esc(r.text)}${r.owner ? ' · ' + esc(r.owner) : ''} · <span class="num">${esc(r.due)}</span>`),
    al.terms_ending.map(b => `${esc(tr('تنتهي دورة'))} <b>${esc(b.name)}</b> <span class="num">${esc(b.term_to)}</span>`), al.minutes_missing ? [`${esc(tr('اجتماعات منعقدة بلا محضر'))}: <b class="num">${al.minutes_missing}</b>`] : [],
    al.votes_open ? [`${esc(tr('تصويت مفتوح'))}: <b class="num">${al.votes_open}</b>`] : [], al.disclosures_missing ? [`${esc(tr('أعضاء لم يقدموا إفصاح هذه السنة'))}: <b class="num">${al.disclosures_missing}</b>`] : [],
    al.policies_review ? [`${esc(tr('سياسات حان موعد مراجعتها'))}: <b class="num">${al.policies_review}</b>`] : [], al.risks_review ? [`${esc(tr('مخاطر حان موعد مراجعتها'))}: <b class="num">${al.risks_review}</b>`] : [],
    al.findings_overdue ? [`${esc(tr('ملاحظات مراجعة متأخرة'))}: <b class="num">${al.findings_overdue}</b>`] : []);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('الحوكمة ومجلس الإدارة'))}</h1><div class="muted">${esc(tr('المجالس واللجان، واجتماعاتها ومحاضرها، والقرارات ومتابعة تنفيذها، وجدول الصلاحيات.'))}</div></div><a class="btn" href="#/doa">${esc(tr('جدول الصلاحيات'))}</a></div>
    <div class="grid" style="margin-bottom:14px">${[['قرارات قيد المتابعة', al.open], ['قرارات متأخرة', al.overdue.length], ['مستحقة خلال أسبوعين', al.due_soon], ['اجتماعات قادمة', al.meetings.length]]
      .map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num ${t === 'قرارات متأخرة' && v ? 'bad' : ''}">${v}</div></div>`).join('')}</div>
    ${alerts.length ? `<div class="card" style="margin-bottom:14px"><h2>${esc(tr('ما يحتاج انتباهك'))}</h2>${alerts.map(a => `<div class="small" style="padding:4px 0">• ${a}</div>`).join('')}</div>` : ''}
    <nav class="tabs ctabs" style="margin-bottom:12px;flex-wrap:wrap">${TABS.map(([k, t]) => `<a href="#/gov?t=${k}" class="${k === tab ? 'on' : ''}">${esc(tr(t))}</a>`).join('')}</nav><div id="gvbody"></div>`;
  const box = $('#gvbody', page);
  const empSel = (n, v) => `<select name="${n}"><option value="">—</option>${act.map(e => opt(e.id, e.full_name + ' (' + e.emp_no + ')', v)).join('')}</select>`;

  if (tab === 'meetings') {
    if (!bodies.length) { box.innerHTML = `<div class="note">${esc(tr('أضف مجلس الإدارة أو اللجان أولا من تبويب «المجالس واللجان».'))}</div>`; return; }
    const [ms, rs, gds] = await Promise.all([db.get('gov_meetings', { company_id: 'eq.' + S.cid, order: 'at.desc' }), db.get('gov_resolutions', { company_id: 'eq.' + S.cid, order: 'created_at' }),
      db.get('gov_docs', { company_id: 'eq.' + S.cid, select: 'id,meeting_id,title,file_name', order: 'created_at' }).catch(() => [])]);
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
          + `<div class="wide"><h3>${esc(tr('القرارات'))}</h3>${rs.filter(r => r.meeting_id === m.id).map(r => `<div class="small" style="border-bottom:1px solid var(--line);padding:6px 0"><span class="num">${esc(r.no)}</span> ${esc(r.text)} ${grBadge(r)}${r.owner_name ? ' · ' + esc(r.owner_name) : ''}${r.due ? ' · <span class="num">' + esc(r.due) + '</span>' : ''}
              ${r.vote_status === 'open' ? ` <span class="badge wait">${esc(tr('تصويت مفتوح'))}</span> <button type="button" class="btn sm" data-gvc="${r.id}">${esc(tr('إغلاق التصويت'))}</button>` : r.vote_status === 'closed' ? ` <span class="small num">(${esc(tr('موافق'))} ${r.votes_for || 0} · ${esc(tr('معارض'))} ${r.votes_against || 0} · ${esc(tr('ممتنع'))} ${r.votes_abstain || 0})</span>` : ` <button type="button" class="btn sm" data-gvo="${r.id}">${esc(tr('تصويت إلكتروني'))}</button>`}</div>`).join('') || `<p class="muted small">${esc(tr('لا توجد قرارات'))}</p>`}
            <button type="button" class="btn sm" id="grn" style="margin-top:8px">${esc(tr('+ قرار'))}</button></div>
            <div class="wide"><h3>${esc(tr('مستندات الاجتماع'))}</h3>${gds.filter(d => d.meeting_id === m.id).map(d => `<div class="small row" style="justify-content:space-between;border-bottom:1px solid var(--line);padding:4px 0"><a href="#" data-gdl="${d.id}">📎 ${esc(d.title)}</a><button type="button" class="btn sm danger" data-gdd="${d.id}">${esc(tr('حذف'))}</button></div>`).join('') || `<p class="muted small">${esc(tr('لا توجد مستندات'))}</p>`}
              <div class="row" style="gap:6px;flex-wrap:wrap;margin-top:6px"><input id="gdt" placeholder="${esc(tr('عنوان المستند'))}" maxlength="200" style="width:auto"><input type="file" id="gdf" style="width:auto"><button type="button" class="btn sm" id="gdu">${esc(tr('رفع'))}</button></div>
              <p class="muted small">${esc(tr('يراها أعضاء المجلس أو اللجنة في «بوابة المجلس». الحد 5 ميجابايت للملف.'))}</p></div>` : ''}</div>`,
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
    bindRows($$('.card', box)[0], ms, m => { const d = meetForm(m); setTimeout(() => { const b = $('#grn'); if (b) b.onclick = () => { $('#dlg').close(); resForm(m, null); };
      const dd = $('#dlg');
      $$('[data-gvo]', dd).forEach(x => x.onclick = () => { dd.close(); dlg(tr('تصويت إلكتروني'), `<div class="fg">${field('إغلاق التصويت', `<input type="datetime-local" name="ends" required value="${esc(new Date(Date.now() + 2 * 864e5 + 3 * 36e5).toISOString().slice(0, 16))}">`)}</div>`,
        async f => { await db.rpc('gov_vote_open', { p_res: x.dataset.gvo, p_ends: new Date(f.ends).toISOString() }); toast(tr('فُتح التصويت')); }, { ok: tr('فتح التصويت') }); });
      $$('[data-gvc]', dd).forEach(x => x.onclick = () => busy(x, async () => { const r = await db.rpc('gov_vote_close', { p_res: x.dataset.gvc }); toast(tr('موافق') + ' ' + r.for + ' · ' + tr('معارض') + ' ' + r.against + ' · ' + tr('ممتنع') + ' ' + r.abstain); dd.close(); route(); }));
      $$('[data-gdl]', dd).forEach(x => x.onclick = e => { e.preventDefault(); govDocLink(x.dataset.gdl); });
      $$('[data-gdd]', dd).forEach(x => x.onclick = async () => { await db.del('gov_docs', { id: 'eq.' + x.dataset.gdd }); x.closest('.row').remove(); });
      const up = $('#gdu', dd); if (up) up.onclick = () => busy(up, async () => { const fl = $('#gdf', dd).files[0], ti = $('#gdt', dd).value.trim() || (fl && fl.name);
        if (!fl) { toast(tr('اختر ملفا')); return; } const data = await govFile(fl).catch(e => { toast(e.message); return null; }); if (!data) return;
        await db.ins('gov_docs', { meeting_id: m.id, company_id: S.cid, title: ti, file_name: fl.name, mime: fl.type || null, data }); toast(tr('رُفع المستند')); dd.close(); route(); });
    }, 50); return d; });
    bindRows($('#grt', box), openR, r => resForm(ms.find(m => m.id === r.meeting_id), r));
  }

  if (tab === 'bodies') {
    const [mem, users] = await Promise.all([db.get('gov_members', { company_id: 'eq.' + S.cid, order: 'role' }), db.get('members', { company_id: 'eq.' + S.cid, select: 'user_id,employee_id' }).catch(() => [])]);
    const uName = u => { const x = users.find(m => m.user_id === u); return x && x.employee_id && em[x.employee_id] ? em[x.employee_id].full_name : (u || '').slice(0, 8); };
    const form = b => dlg(b ? b.name : tr('مجلس أو لجنة'), `<div class="fg">${field('الاسم', inp('name', b ? b.name : '', 'maxlength="120" required'))}${field('النوع', `<select name="kind">${Object.entries(GB_KIND).map(([k, v]) => opt(k, tr(v), b ? b.kind : 'board')).join('')}</select>`)}
        ${field('بداية الدورة', `<input type="date" name="tf" value="${esc(b ? b.term_from || '' : '')}">`)}${field('نهاية الدورة', `<input type="date" name="tt" value="${esc(b ? b.term_to || '' : '')}">`)}
        ${field('المهام والصلاحيات', `<textarea name="mandate" rows="3" maxlength="2000">${esc(b ? b.mandate || '' : '')}</textarea>`, 'wide')}
        ${b ? `<div class="wide"><h3>${esc(tr('الأعضاء'))}</h3>${mem.filter(x => x.body_id === b.id).map(x => `<div class="small row" style="justify-content:space-between;border-bottom:1px solid var(--line);padding:5px 0"><span><b>${esc(x.name)}</b> · ${esc(tr(GM_ROLE[x.role]))}${x.user_id ? ` <span class="badge ok">${esc(tr('يدخل البوابة'))}</span>` : ''}</span><button type="button" class="btn sm danger" data-gmd="${x.id}">${esc(tr('حذف'))}</button></div>`).join('') || `<p class="muted small">${esc(tr('لا يوجد أعضاء'))}</p>`}
          <div class="row" style="gap:6px;margin-top:8px;flex-wrap:wrap"><input name="mn" placeholder="${esc(tr('اسم العضو'))}" maxlength="150" style="width:auto"><select name="mr" style="width:auto">${Object.entries(GM_ROLE).map(([k, v]) => opt(k, tr(v), 'member')).join('')}</select>${empSel('me', '')}<select name="mu" style="width:auto"><option value="">${esc(tr('حساب في وعد (للبوابة والتصويت)'))}</option>${users.map(m => opt(m.user_id, uName(m.user_id), '')).join('')}</select></div>
          <p class="muted small">${esc(tr('لإضافة عضو اكتب اسمه أو اختر موظفا ثم احفظ.'))}</p></div>` + field('الحالة', `<select name="act">${opt('true', tr('نشط'), String(b.active))}${opt('false', tr('منتهي'), String(b.active))}</select>`) : ''}</div>`,
      async f => { const row = { name: f.name.trim(), kind: f.kind, term_from: blank(f.tf), term_to: blank(f.tt), mandate: blank(f.mandate) };
        if (!b) { await db.ins('gov_bodies', Object.assign(row, { company_id: S.cid })); return; }
        await db.upd('gov_bodies', { id: 'eq.' + b.id }, Object.assign(row, { active: f.act === 'true' }));
        const me = blank(f.me), nm = (f.mn || '').trim() || (me && em[me] ? em[me].full_name : '');
        if (nm) await db.ins('gov_members', { body_id: b.id, company_id: S.cid, name: nm, role: f.mr, employee_id: me, user_id: blank(f.mu) }); }, { wide: true });
    box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('المجالس واللجان'))}</h2><button class="btn pri" id="gbn">${esc(tr('+ مجلس أو لجنة'))}</button></div>
      ${tbl([{ t: 'الاسم', h: b => `<b>${esc(b.name)}</b>${b.active ? '' : ` <span class="badge">${esc(tr('منتهي'))}</span>`}<div class="small muted">${esc(tr(GB_KIND[b.kind]))}</div>` },
        { t: 'الأعضاء', r: 1, h: b => mem.filter(x => x.body_id === b.id).length }, { t: 'الرئيس', h: b => esc((mem.find(x => x.body_id === b.id && x.role === 'chair') || {}).name || '—') },
        { t: 'الدورة', h: b => `<span class="num">${esc(b.term_from || '')}${b.term_to ? ' – ' + esc(b.term_to) : ''}</span>` }], bodies, { onRow: true, empty: 'لا توجد مجالس أو لجان' })}</div>`;
    $('#gbn', box).onclick = () => form(null);
    bindRows(box, bodies, b => { const d = form(b); setTimeout(() => $$('[data-gmd]').forEach(x => x.onclick = async () => { await db.del('gov_members', { id: 'eq.' + x.dataset.gmd }); x.closest('.row').remove(); }), 50); return d; });
  }

  if (tab === 'circular') {   // 0234: circular resolutions and electronic votes
    const rs = (await db.get('gov_resolutions', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 500 })).filter(r => r.circular || r.vote_status);
    const form = () => dlg(tr('قرار بالتمرير'), `<div class="fg">${field('المجلس أو اللجنة', `<select name="body" required>${bodies.filter(b => b.active).map(b => opt(b.id, b.name, '')).join('')}</select>`)}
        ${field('إغلاق التصويت', `<input type="datetime-local" name="ends" required value="${esc(new Date(Date.now() + 3 * 864e5 + 3 * 36e5).toISOString().slice(0, 16))}">`)}
        ${field('نص القرار', `<textarea name="text" rows="4" maxlength="4000" required></textarea>`, 'wide')}</div>
        <p class="muted small">${esc(tr('يصوت الأعضاء المرتبطون بحساب في وعد من «بوابة المجلس». أمين السر والمراقب لا يصوتان. القاعدة النظامية لاعتماد القرار بالتمرير يحددها نظام المنشأة الأساسي.'))}</p>`,
      async f => { const [r] = await db.ins('gov_resolutions', { body_id: f.body, company_id: S.cid, text: f.text.trim() }); await db.rpc('gov_vote_open', { p_res: r.id, p_ends: new Date(f.ends).toISOString() }); toast(tr('فُتح التصويت')); }, { ok: tr('فتح التصويت'), wide: true });
    box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('القرارات بالتمرير والتصويت الإلكتروني'))}</h2><button class="btn pri" id="gcn">${esc(tr('+ قرار بالتمرير'))}</button></div>
      ${tbl([{ t: 'القرار', h: r => `<span class="num">${esc(r.no)}</span> ${esc(r.text)}<div class="small muted">${esc(bn(r.body_id))}${r.circular ? ' · ' + esc(tr('بالتمرير')) : ''}</div>` },
        { t: 'التصويت', h: r => r.vote_status === 'open' ? `<span class="badge wait">${esc(tr('مفتوح حتى'))} <span class="num">${esc(String(r.vote_ends).slice(0, 16).replace('T', ' '))}</span></span>`
          : r.vote_status === 'closed' ? `<span class="num">${esc(tr('موافق'))} ${r.votes_for || 0} · ${esc(tr('معارض'))} ${r.votes_against || 0} · ${esc(tr('ممتنع'))} ${r.votes_abstain || 0}</span>` : '—' },
        { t: '', h: r => r.vote_status === 'open' ? `<button type="button" class="btn sm" data-gvc="${r.id}">${esc(tr('إغلاق التصويت'))}</button>` : '' }], rs, { empty: 'لا توجد قرارات بالتمرير' })}</div>`;
    $('#gcn', box).onclick = form;
    $$('[data-gvc]', box).forEach(b => b.onclick = () => busy(b, async () => { const x = await db.rpc('gov_vote_close', { p_res: b.dataset.gvc });
      toast(tr('أُغلق التصويت') + ': ' + tr('موافق') + ' ' + x.for + ' · ' + tr('معارض') + ' ' + x.against + ' · ' + tr('ممتنع') + ' ' + x.abstain + ' · ' + tr('لم يصوت') + ' ' + x.not_voted); route(); }));
  }

  if (tab === 'disclosures') {   // 0234: annual conflict-of-interest disclosures
    const y = new Date().getFullYear(), [mem, ds] = await Promise.all([db.get('gov_members', { company_id: 'eq.' + S.cid, order: 'name' }), db.get('gov_disclosures', { company_id: 'eq.' + S.cid, year: 'eq.' + y })]);
    const voters = mem.filter(m => !['secretary', 'observer'].includes(m.role) && (!m.until || m.until >= today()));
    box.innerHTML = `<div class="card"><h2>${esc(tr('إفصاحات تعارض المصالح'))} <span class="num">${y}</span></h2>
      <p class="muted small" style="margin-top:0">${esc(tr('يقدمها كل عضو بنفسه من «بوابة المجلس» مرة كل سنة. العضو غير المرتبط بحساب في وعد يُربط من تبويب «المجالس واللجان».'))}</p>
      ${tbl([{ t: 'العضو', h: m => `<b>${esc(m.name)}</b><div class="small muted">${esc(bn(m.body_id))} · ${esc(tr(GM_ROLE[m.role]))}</div>` },
        { t: 'الإفصاح', h: m => { const d = ds.find(x => x.member_id === m.id); return d ? `<span class="badge ${d.has_conflict ? 'wait' : 'ok'}">${esc(tr(d.has_conflict ? 'يوجد تعارض' : 'لا يوجد تعارض'))}</span>${d.details ? `<div class="small">${esc(d.details)}</div>` : ''}${d.related_parties ? `<div class="small muted">${esc(tr('أطراف ذات علاقة'))}: ${esc(d.related_parties)}</div>` : ''}`
          : `<span class="badge bad">${esc(tr('لم يُقدّم'))}</span>${m.user_id ? '' : ` <span class="small muted">${esc(tr('غير مرتبط بحساب'))}</span>`}`; } },
        { t: 'التاريخ', h: m => { const d = ds.find(x => x.member_id === m.id); return d ? `<span class="num">${esc(String(d.signed_at).slice(0, 10))}</span>` : '—'; } }], voters, { empty: 'لا يوجد أعضاء' })}</div>`;
  }

  if (tab === 'policies') {   // 0234: policies with owner, version, review and acknowledgement rate
    const ps = await db.rpc('policy_ack_stats', { p_company: S.cid });
    const form = p => dlg(p.title, `<div class="fg">${field('مالك السياسة', inp('own', p.owner || '', 'maxlength="150"'))}${field('موعد المراجعة', `<input type="date" name="rev" value="${esc(p.review_due || '')}">`)}
        <label class="row small" style="gap:6px"><input type="checkbox" name="ap" style="width:auto"> ${esc(tr('اعتماد هذا الإصدار'))} (<span class="num">${p.version}</span>)</label></div>
        <p class="muted small">${esc(tr('يُعدّل نص السياسة من «السياسات» في الموارد البشرية. تغيير النص يرفع الإصدار ويطلب إقرار الموظفين من جديد.'))}</p>`,
      async f => { await db.rpc('policy_meta_set', { p_policy: p.id, p_owner: f.own, p_review: blank(f.rev), p_approve: !!f.ap }); });
    box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('السياسات'))}</h2><a class="btn" href="#/policies">${esc(tr('تحرير السياسات'))}</a></div>
      ${tbl([{ t: 'السياسة', h: p => `<b>${esc(p.title)}</b>${p.active ? '' : ` <span class="badge">${esc(tr('موقوفة'))}</span>`}<div class="small muted">${esc(p.owner || '')}</div>` },
        { t: 'الإصدار', r: 1, h: p => p.version }, { t: 'معتمدة', h: p => p.approved_by ? `<span class="badge ok">${esc(p.approved_by)}</span>` : `<span class="badge wait">${esc(tr('غير معتمد'))}</span>` },
        { t: 'إقرار الموظفين', r: 1, h: p => p.employees ? `<b class="${p.acked / p.employees >= 0.9 ? 'ok' : 'bad'}">${Math.round(100 * p.acked / p.employees)}%</b> <span class="small muted num">${p.acked} / ${p.employees}</span>` : '—' },
        { t: 'المراجعة', h: p => p.review_due ? fdate(p.review_due) + (p.review_due <= today() ? ` <span class="badge bad">${esc(tr('حان موعدها'))}</span>` : '') : '—' }], ps, { onRow: true, empty: 'لا توجد سياسات' })}</div>`;
    bindRows(box, ps, form);
  }

  if (tab === 'risks') {   // 0234: the existing risk register and internal audit, seen from governance
    box.innerHTML = `<div class="grid">${[['مخاطر حان موعد مراجعتها', al.risks_review], ['ملاحظات مراجعة متأخرة', al.findings_overdue]].map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num ${v ? 'bad' : ''}">${v}</div></div>`).join('')}</div>
      <div class="card" style="margin-top:14px"><p style="margin-top:0">${esc(tr('سجل المخاطر (الاحتمال × الأثر وخريطة المخاطر) والمراجعة الداخلية (المهام والملاحظات وردود الإدارة) في صفحة واحدة.'))}</p><a class="btn pri" href="#/audit">${esc(tr('فتح المخاطر والمراجعة الداخلية'))}</a></div>`;
  }

  if (tab === 'doa') {
    const rows = await db.get('doa_rules', { company_id: 'eq.' + S.cid, order: 'sort,area,limit_from.nullsfirst' });
    const form = r => dlg(r ? r.action : tr('صلاحية'), `<div class="fg">${field('المجال', `<input name="area" list="doal" maxlength="120" required value="${esc(r ? r.area : '')}"><datalist id="doal">${['المشتريات', 'المدفوعات', 'المبيعات والخصومات', 'التوظيف', 'الرواتب والمكافآت', 'العقود', 'الأصول', 'الموازنة', 'القروض والضمانات'].map(x => `<option value="${esc(x)}">`).join('')}</datalist>`)}
        ${field('الإجراء', inp('action', r ? r.action : '', 'maxlength="200" required'))}${field('من مبلغ', inp('lf', r && r.limit_from != null ? r.limit_from : '', 'type="number" min="0" step="0.01"'))}${field('إلى مبلغ (فارغ = بلا حد)', inp('lt', r && r.limit_to != null ? r.limit_to : '', 'type="number" min="0" step="0.01"'))}
        ${field('يعتمده', inp('ap', r ? r.approver : '', 'maxlength="150" required placeholder="' + esc(tr('مثال: المدير المالي')) + '"'))}${field('ثم (اعتماد ثانٍ)', inp('ap2', r ? r.second_approver || '' : '', 'maxlength="150"'))}
        ${field('ملاحظات', inp('notes', r ? r.notes || '' : '', 'maxlength="1000"'), 'wide')}${field('الترتيب', inp('sort', r ? r.sort : rows.length, 'type="number"'))}
        <div class="wide"><h3>${esc(tr('ربطها بمسارات الاعتماد (اختياري)'))}</h3></div>
        ${field('نوع المستند', `<select name="dt"><option value="">—</option>${Object.entries(AP_TYPES).map(([k, v]) => opt(k, tr(v), r ? r.doc_type : '')).join('')}</select>`)}
        ${field('دور المعتمد', `<select name="ar"><option value="">—</option>${AP_ROLES.map(k => opt(k, tr(ROLES[k] || k), r ? r.approver_role : '')).join('')}</select>`)}
        ${field('دور الاعتماد الثاني', `<select name="ar2"><option value="">—</option>${AP_ROLES.map(k => opt(k, tr(ROLES[k] || k), r ? r.second_role : '')).join('')}</select>`)}</div>`,
      async f => { const row = { area: f.area.trim(), action: f.action.trim(), limit_from: blank(f.lf), limit_to: blank(f.lt), approver: f.ap.trim(), second_approver: blank(f.ap2), notes: blank(f.notes), sort: +f.sort || 0, doc_type: blank(f.dt), approver_role: blank(f.ar), second_role: blank(f.ar2) };
        if (r) await db.upd('doa_rules', { id: 'eq.' + r.id }, row); else await db.ins('doa_rules', Object.assign(row, { company_id: S.cid })); });
    box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('جدول الصلاحيات المالية والإدارية'))}</h2><div class="row" style="gap:6px">${has('owner', 'admin') ? `<button class="btn" id="doaap">${esc(tr('تطبيق على مسارات الاعتماد'))}</button>` : ''}<button class="btn pri" id="doan">${esc(tr('+ صلاحية'))}</button></div></div>
      <p class="muted small" style="margin-top:0">${esc(tr('يراه كل موظفي المنشأة من «جدول الصلاحيات». الصفوف المربوطة بنوع مستند ودور معتمد تتحول إلى قواعد في «مسارات الاعتماد» بزر «تطبيق على مسارات الاعتماد»، فيُفرض الاعتماد فعليا.'))}</p>${doaTable(rows)}</div>`;
    $('#doan', box).onclick = () => form(null); bindRows(box, rows, form);
    if ($('#doaap', box)) $('#doaap', box).onclick = () => busy($('#doaap', box), async () => { const n = await db.rpc('doa_apply', { p_company: S.cid });
      toast(n ? tr('أُنشئت أو حُدّثت قواعد الاعتماد') + ': ' + n : tr('حدد نوع المستند ودور المعتمد في الصفوف أولا')); });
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

/* ---------- 0234: the board portal for members linked to a Waad login ---------- */
const govFile = file => new Promise((ok, no) => { if (file.size > 5 * 1024 * 1024) { no(new Error(tr('الحد الأعلى للملف 5 ميجابايت'))); return; }
  const r = new FileReader(); r.onload = () => ok(String(r.result).split(',')[1]); r.onerror = () => no(new Error(tr('تعذرت قراءة الملف'))); r.readAsDataURL(file); });
const govDocLink = async id => { const [d] = await db.get('gov_docs', { id: 'eq.' + id }); if (!d || !d.data) return;
  const a = document.createElement('a'); a.href = 'data:' + (d.mime || 'application/octet-stream') + ';base64,' + d.data; a.download = d.file_name || d.title; a.click(); };
VIEWS['#/board'] = async page => {
  const me = S.session.user.id, [mine, bodies] = await Promise.all([db.get('gov_members', { user_id: 'eq.' + me }), db.get('gov_bodies', { order: 'name' }).catch(() => [])]);
  if (!mine.length) { page.innerHTML = `<div class="note">${esc(tr('بوابة المجلس لأعضاء المجالس واللجان المرتبطين بحساب في وعد.'))}</div>`; return; }
  const ids = mine.map(m => m.body_id), y = new Date().getFullYear();
  const [ms, rs, docs, votes, ds] = await Promise.all([db.get('gov_meetings', { body_id: 'in.(' + ids.join(',') + ')', order: 'at.desc', limit: 50 }), db.get('gov_resolutions', { body_id: 'in.(' + ids.join(',') + ')', order: 'created_at.desc', limit: 100 }),
    db.get('gov_docs', { select: 'id,meeting_id,title,file_name', order: 'created_at' }).catch(() => []), db.get('gov_votes', { member_id: 'in.(' + mine.map(m => m.id).join(',') + ')' }).catch(() => []),
    db.get('gov_disclosures', { member_id: 'in.(' + mine.map(m => m.id).join(',') + ')', year: 'eq.' + y }).catch(() => [])]);
  const bn = id => (bodies.find(b => b.id === id) || {}).name || '', mOf = bid => mine.find(m => m.body_id === bid), voteOf = r => votes.find(v => v.resolution_id === r.id);
  const openV = rs.filter(r => r.vote_status === 'open' && new Date(r.vote_ends) > new Date()), upcoming = ms.filter(m => m.status === 'planned');
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('بوابة المجلس'))}</h1><div class="muted">${esc(mine.map(m => bn(m.body_id) + ' (' + tr(GM_ROLE[m.role]) + ')').join(' · '))}</div></div></div>
    ${openV.length ? `<div class="card" style="margin-bottom:14px"><h2>${esc(tr('قرارات بانتظار تصويتك'))}</h2>${openV.map(r => { const v = voteOf(r), m = mOf(r.body_id), can = m && !['secretary', 'observer'].includes(m.role);
      return `<div style="border-bottom:1px solid var(--line);padding:8px 0"><div><span class="num">${esc(r.no)}</span> <b>${esc(r.text)}</b></div><div class="small muted">${esc(bn(r.body_id))} · ${esc(tr('يُغلق'))} <span class="num">${esc(String(r.vote_ends).slice(0, 16).replace('T', ' '))}</span>${v ? ' · ' + esc(tr('صوتك')) + ': <b>' + esc(tr(GV_V[v.vote])) + '</b>' : ''}</div>
        ${can ? `<div class="row" style="gap:6px;margin-top:6px">${Object.entries(GV_V).map(([k, t]) => `<button type="button" class="btn sm ${v && v.vote === k ? 'pri' : ''}" data-vt="${r.id}" data-v="${k}">${esc(tr(t))}</button>`).join('')}</div>` : ''}</div>`; }).join('')}</div>` : ''}
    <div class="card" style="margin-bottom:14px"><h2>${esc(tr('الاجتماعات'))}</h2>${ms.map(m => `<div style="border-bottom:1px solid var(--line);padding:8px 0"><b>${esc(bn(m.body_id))}</b> · <span class="num">${esc(String(m.at).slice(0, 16).replace('T', ' '))}</span> <span class="badge ${m.status === 'planned' ? 'wait' : 'ok'}">${esc(tr(GM_ST[m.status]))}</span>${m.place ? ' · ' + esc(m.place) : ''}
      ${m.agenda ? `<div class="small" style="white-space:pre-wrap">${esc(m.agenda)}</div>` : ''}${docs.filter(d => d.meeting_id === m.id).map(d => `<button type="button" class="btn sm" data-gdl="${d.id}">📎 ${esc(d.title)}</button>`).join(' ')}
      ${m.minutes ? `<details class="small"><summary>${esc(tr('المحضر'))}</summary><div style="white-space:pre-wrap">${esc(m.minutes)}</div></details>` : ''}</div>`).join('') || `<p class="muted small">${esc(tr('لا توجد اجتماعات'))}</p>`}
      ${upcoming.length ? '' : ''}</div>
    <div class="card" style="margin-bottom:14px"><h2>${esc(tr('القرارات'))}</h2>${tbl([{ t: 'القرار', h: r => `<span class="num">${esc(r.no)}</span> ${esc(r.text)}<div class="small muted">${esc(bn(r.body_id))}</div>` },
      { t: 'التصويت', h: r => r.vote_status === 'closed' ? `<span class="num">${esc(tr('موافق'))} ${r.votes_for || 0} · ${esc(tr('معارض'))} ${r.votes_against || 0} · ${esc(tr('ممتنع'))} ${r.votes_abstain || 0}</span>` : r.vote_status === 'open' ? esc(tr('مفتوح')) : '—' },
      { t: 'التنفيذ', h: grBadge }], rs, { empty: 'لا توجد قرارات' })}</div>
    <div class="card"><h2>${esc(tr('إفصاح تعارض المصالح'))} <span class="num">${y}</span></h2>${mine.filter(m => !['secretary', 'observer'].includes(m.role)).map(m => { const d = ds.find(x => x.member_id === m.id);
      return `<div style="border-bottom:1px solid var(--line);padding:6px 0">${esc(bn(m.body_id))}: ${d ? `<span class="badge ok">${esc(tr('قُدّم'))}</span> <span class="small muted num">${esc(String(d.signed_at).slice(0, 10))}</span>` : `<span class="badge bad">${esc(tr('لم يُقدّم'))}</span>`}
        <button type="button" class="btn sm" data-dsc="${m.id}">${esc(tr(d ? 'تحديث' : 'تقديم الإفصاح'))}</button></div>`; }).join('') || `<p class="muted small">${esc(tr('لا يطلب منك إفصاح'))}</p>`}</div>`;
  $$('[data-vt]', page).forEach(b => b.onclick = () => busy(b, async () => { await db.rpc('gov_vote_cast', { p_res: b.dataset.vt, p_vote: b.dataset.v }); toast(tr('سُجّل صوتك')); route(); }));
  $$('[data-gdl]', page).forEach(b => b.onclick = () => govDocLink(b.dataset.gdl));
  $$('[data-dsc]', page).forEach(b => b.onclick = () => { const d = ds.find(x => x.member_id === b.dataset.dsc);
    dlg(tr('إفصاح تعارض المصالح') + ' ' + y, `<div class="fg"><label class="row" style="gap:8px"><input type="radio" name="c" value="no" style="width:auto" ${!d || !d.has_conflict ? 'checked' : ''}> ${esc(tr('أقر بعدم وجود أي مصلحة تتعارض مع عضويتي'))}</label>
      <label class="row" style="gap:8px"><input type="radio" name="c" value="yes" style="width:auto" ${d && d.has_conflict ? 'checked' : ''}> ${esc(tr('توجد مصلحة أفصح عنها'))}</label>
      ${field('تفاصيل التعارض', `<textarea name="det" rows="3" maxlength="4000">${esc(d ? d.details || '' : '')}</textarea>`, 'wide')}
      ${field('الأطراف ذات العلاقة (شركات أو أقارب يتعاملون مع المنشأة)', `<textarea name="rel" rows="2" maxlength="4000">${esc(d ? d.related_parties || '' : '')}</textarea>`, 'wide')}</div>`,
      async () => { const F = $('#mform'), yes = F.querySelector('input[name=c][value=yes]').checked;
        await db.rpc('gov_disclose', { p_member: b.dataset.dsc, p_year: y, p_conflict: yes, p_details: F.det.value, p_related: F.rel.value }); toast(tr('سُجّل الإفصاح')); route(); }, { ok: tr('توقيع وإرسال'), wide: true }); });
};
