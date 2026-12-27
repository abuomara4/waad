'use strict';
// a meeting's time (stored as an instant) in the viewer's own clock, for the form and the lists; saved back with new Date(local)
// (security review WAD-41: the stored UTC clock was shown as local, so an unchanged save moved the meeting 3 hours earlier)
const atLocal = d => { const t = new Date(d); return isNaN(t) ? '' : new Date(t.getTime() - t.getTimezoneOffset() * 60000).toISOString().slice(0, 16); };
/* ===== «مجلس الإدارة» (0227; «الحوكمة ومجلس الإدارة» before 0338): the governance team's page (#/gov: meetings and resolutions, boards and committees, the
   authority matrix, team), the authority matrix for everyone (#/doa, printable) and the resolutions assigned to me (#/myres).
   Waad states no legal quorum or notice period: the company records its own. ===== */
const GB_KIND = { board: 'مجلس الإدارة', committee: 'لجنة', assembly: 'الجمعية العامة', management: 'لجنة إدارية', other: 'أخرى' };
const GM_ROLE = { chair: 'رئيس', vice_chair: 'نائب الرئيس', member: 'عضو', independent: 'عضو مستقل', secretary: 'أمين السر', observer: 'مراقب' };
const GM_ST = { planned: 'مجدول', held: 'منعقد', cancelled: 'ملغى' };
const GR_ST = { open: 'لم يبدأ', in_progress: 'قيد التنفيذ', done: 'منفّذ', cancelled: 'ملغى' };
const GV_V = { for: 'موافق', against: 'معارض', abstain: 'ممتنع' };
const govTeam = () => govR();   // 0307: the secretariat, and the owner to read
const grBadge = r => `<span class="badge ${r.status === 'done' ? 'ok' : r.status === 'cancelled' ? '' : r.due && r.due < today() ? 'bad' : 'wait'}">${esc(tr(GR_ST[r.status]))}${r.status !== 'done' && r.due && r.due < today() ? ' · ' + esc(tr('متأخر')) : ''}</span>`;

// the authority matrix, for everyone (printable)
const doaTable = rows => tbl([{ t: 'المجال', h: r => esc(uN(r.area)) }, { t: 'الإجراء', h: r => esc(r.action) },
  { t: 'من', r: 1, h: r => r.limit_from != null ? money(r.limit_from) : '—' }, { t: 'إلى', r: 1, h: r => r.limit_to != null ? money(r.limit_to) : esc(tr('بلا حد')) },
  { t: 'يعتمده', h: r => `<b>${esc(r.approver)}</b>${r.second_approver ? `<div class="small muted">${esc(tr('ثم'))} ${esc(r.second_approver)}</div>` : ''}` }, { t: 'ملاحظات', h: r => esc(uN(r.notes) || '') }], rows, { onRow: govTeam(), empty: 'لم يُحدد جدول الصلاحيات بعد' });
VIEWS['#/doa'] = async page => {
  const rows = await db.get('doa_rules', { company_id: 'eq.' + S.cid, order: 'sort,area,limit_from.nullsfirst' });
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('جدول الصلاحيات المالية والإدارية'))}</h1><div class="muted">${esc(tr('من يعتمد ماذا، وحتى أي مبلغ، كما أقرته المنشأة.'))}</div></div><button class="btn" id="doap">${esc(tr('طباعة'))}</button></div>
    <div class="card">${doaTable(rows)}</div>`;
  $('#doap', page).onclick = () => printWhenReady(document.body, () => window.print());
};
// resolutions assigned to me: report progress
VIEWS['#/myres'] = async page => {
  const rs = S.emp ? await db.get('gov_resolutions', { owner_emp: 'eq.' + S.emp, order: 'due.nullslast' }).catch(() => []) : [];
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('القرارات المكلّف بها'))}</h1><div class="muted">${esc(tr('قرارات المجلس أو اللجان المطلوب منك تنفيذها، حدّث حالتها هنا.'))}</div></div></div>
    <div class="card">${tbl([{ t: 'القرار', h: r => `<span class="num">${esc(r.no)}</span> ${esc(uT(r.text))}` }, { t: 'الموعد', h: r => fdate(r.due) }, { t: 'الحالة', h: grBadge }], rs, { onRow: true, empty: 'لا توجد قرارات مكلّف بها' })}</div><div id="myinit"></div>`;
  myInitCard($('#myinit', page));   // 0327: strategic initiatives I own, and my insider notice
  bindRows(page, rs, r => dlg(r.no, `<p>${esc(uT(r.text))}</p><div class="fg">${field('الحالة', `<select name="st">${['open', 'in_progress', 'done'].map(k => opt(k, tr(GR_ST[k]), r.status)).join('')}</select>`)}
    ${field('ما تم', `<textarea name="fu" rows="3" maxlength="4000">${esc(r.followup || '')}</textarea>`, 'wide')}</div>`, async f => { await db.rpc('gov_resolution_progress', { p_id: r.id, p_status: f.st, p_followup: f.fu }); }));
};

VIEWS['#/gov'] = async (page, arg, q) => {
  if (!govTeam()) { page.innerHTML = `<div class="note">${esc(tr('هذه الصفحة لأمانة المجلس.'))}${tierOn('enterprise') ? ` <a href="#/doa">${esc(tr('جدول الصلاحيات'))}</a>` : ''}</div>`; return; }
  // «زائدة» 2026-12-22: the «المخاطر والمراجعة» tab (two counts and a link the secretariat could not open) is gone; its old address opens the meetings
  const tab = (q && q.get && q.get('t')) === 'risks' ? 'meetings' : (q && q.get && q.get('t')) || 'meetings';
  const top = tierOn('enterprise');   // 0359: the board from «ريادة»; its pay, the authority matrix and the strategic plan in «مؤسسات»
  if (!top && ['remun', 'doa'].includes(tab)) { page.innerHTML = tierNote('enterprise'); return; }
  const [al, bodies, em] = await Promise.all([db.rpc('gov_alerts', { p_company: S.cid }), db.get('gov_bodies', { company_id: 'eq.' + S.cid, order: 'kind,name' }), namesMap()]);
  const bn = id => (bodies.find(b => b.id === id) || {}).name || '—', act = Object.values(em).filter(e => onJob(e));
  const TABS = [['meetings', 'الاجتماعات والقرارات'], ['minutes', 'اعتماد المحاضر'], ['calendar', 'التقويم والمواثيق'], ['circular', 'التصويت والقرارات بالتمرير'], ['bodies', 'المجالس واللجان'], ['register', 'سجل الأعضاء والحضور'], ['remun', 'المكافآت والبدلات'], ['annual', 'التقرير السنوي'], ['shares', 'المساهمون'], ['insiders', 'المطلعون وفترات الحظر'], ['disclosures', 'الإفصاحات'], ['policies', 'السياسات'], ['evaluations', 'تقييم المجلس'], ['rpt', 'الأطراف ذات العلاقة'], ['doa', 'جدول الصلاحيات'], ['team', 'أمانة المجلس']].filter(x => top || !['remun', 'doa'].includes(x[0]));
  const alerts = [].concat(al.meetings.map(m => `${esc(tr('اجتماع'))} <b>${esc(uT(m.body))}</b> <span class="num">${esc(atLocal(m.at).replace('T', ' '))}</span>${m.place ? ' · ' + esc(uN(m.place)) : ''}`),
    al.overdue.map(r => `${esc(tr('قرار متأخر'))} <span class="num">${esc(r.no)}</span>: ${esc(uT(r.text))}${r.owner ? ' · ' + esc(r.owner) : ''} · <span class="num">${esc(r.due)}</span>`),
    al.terms_ending.map(b => `${esc(tr('تنتهي دورة'))} <b>${esc(uN(b.name))}</b> <span class="num">${esc(b.term_to)}</span>`), al.minutes_missing ? [`${esc(tr('اجتماعات منعقدة بلا محضر'))}: <b class="num">${al.minutes_missing}</b>`] : [],
    al.votes_open ? [`${esc(tr('تصويت مفتوح'))}: <b class="num">${al.votes_open}</b>`] : [], al.disclosures_missing ? [`${esc(tr('أعضاء لم يقدموا إفصاح هذه السنة'))}: <b class="num">${al.disclosures_missing}</b>`] : [],
    al.policies_review ? [`${esc(tr('سياسات حان موعد مراجعتها'))}: <b class="num">${al.policies_review}</b>`] : [], al.risks_review ? [`${esc(tr('مخاطر حان موعد مراجعتها'))}: <b class="num">${al.risks_review}</b>`] : [],
    al.findings_overdue ? [`${esc(tr('ملاحظات مراجعة متأخرة'))}: <b class="num">${al.findings_overdue}</b>`] : []);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('مجلس الإدارة'))}</h1><div class="muted">${esc(tr(top ? 'المجالس واللجان، واجتماعاتها ومحاضرها، والقرارات ومتابعة تنفيذها، وجدول الصلاحيات.' : 'المجالس واللجان، واجتماعاتها ومحاضرها، والقرارات ومتابعة تنفيذها.'))}</div></div>${top ? `<a class="btn" href="#/doa">${esc(tr('جدول الصلاحيات'))}</a>` : ''}</div>
    <div class="grid" style="margin-bottom:14px">${[['قرارات قيد المتابعة', al.open], ['قرارات متأخرة', al.overdue.length], ['مستحقة خلال أسبوعين', al.due_soon], ['اجتماعات قادمة', al.meetings.length]]
      .map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num ${t === 'قرارات متأخرة' && v ? 'bad' : ''}">${v}</div></div>`).join('')}</div>
    ${alerts.length ? `<div class="card" style="margin-bottom:14px"><h2>${esc(tr('ما يحتاج انتباهك'))}</h2><div data-lf>${alerts.map(a => `<div class="small" style="padding:4px 0">• ${a}</div>`).join('')}</div></div>` : ''}
    <nav class="tabs ctabs" style="margin-bottom:12px;flex-wrap:wrap">${TABS.map(([k, t]) => `<a href="#/gov?t=${k}" class="${k === tab ? 'on' : ''}">${esc(tr(t))}</a>`).join('')}</nav><div id="gvbody"></div>`;
  roGate(page, govW(), 'تطلع على سجلات المجلس دون تعديل: يكتبها من عيّنتهم في أمانة المجلس.', 'gov_team_set');
  const box = $('#gvbody', page);
  if (tab === 'meeting') return govMeetingFile(box, bodies, q);   // 0307
  if (tab === 'shares') return sharesTab(box, q);
  if (['register', 'remun', 'annual', 'insiders'].includes(tab)) return gov27Tab(tab, box);   // 0327
  const empSel = (n, v) => `<select name="${n}">${none(v)}${act.map(e => opt(e.id, uT(e.full_name) + ' (' + e.emp_no + ')', v)).join('')}</select>`;

  if (tab === 'meetings') {
    if (!bodies.length) { box.innerHTML = `<div class="note">${esc(tr('أضف مجلس الإدارة أو اللجان أولا من تبويب «المجالس واللجان».'))}</div>`; return; }
    const [ms, rs, gds, ags] = await Promise.all([db.get('gov_meetings', { company_id: 'eq.' + S.cid, order: 'at.desc' }), db.get('gov_resolutions', { company_id: 'eq.' + S.cid, order: 'created_at' }),
      db.get('gov_docs', { company_id: 'eq.' + S.cid, select: 'id,meeting_id,title,file_name', order: 'created_at' }).catch(() => []), db.get('gov_agenda_items', { company_id: 'eq.' + S.cid, select: 'id,meeting_id,seq,title', order: 'seq' }).catch(() => [])]);
    const resForm = (m, r) => { const vl = r && r.vote_status, lk = m && m.minutes_status === 'approved'; const d = dlg(r ? r.no : tr('قرار جديد'), `<div class="fg">${field('نص القرار', `<textarea name="text" rows="3" maxlength="4000" required>${esc(r ? r.text : '')}</textarea>`, 'wide')}
        ${field('موافق', inp('vf', r && r.votes_for != null ? r.votes_for : '', 'type="number" min="0"'))}${field('معارض', inp('va', r && r.votes_against != null ? r.votes_against : '', 'type="number" min="0"'))}${field('ممتنع', inp('vb', r && r.votes_abstain != null ? r.votes_abstain : '', 'type="number" min="0"'))}
        ${m ? field('بند جدول الأعمال', `<select name="ag">${none(r ? r.agenda_id || '' : '')}${ags.filter(x => x.meeting_id === m.id).map(x => opt(x.id, x.seq + '. ' + uT(x.title), r ? r.agenda_id || '' : '')).join('')}</select>`) : ''}
        ${field('نتيجة القرار', `<select name="oc"><option value="">—</option>${Object.entries(GOUT).map(([k, v]) => opt(k, tr(v), r ? r.outcome || '' : '')).join('')}</select>`)}${field('سبب الرفض أو التأجيل', inp('on', r ? r.outcome_note || '' : '', 'maxlength="2000"'))}
        ${field('المسؤول عن التنفيذ (موظف)', empSel('emp', r ? r.owner_emp : ''))}${field('أو اسم المسؤول', inp('own', r ? r.owner_name || '' : '', 'maxlength="150"'))}${field('موعد التنفيذ', `<input type="date" name="due" value="${esc(r ? r.due || '' : '')}">`)}
        ${r ? field('الحالة', `<select name="st">${Object.entries(GR_ST).map(([k, v]) => opt(k, tr(v), r.status)).join('')}</select>`) + field('المتابعة', `<textarea name="fu" rows="2" maxlength="4000">${esc(r.followup || '')}</textarea>`, 'wide') : ''}</div>`,
      async f => { const emp = blank(f.emp), row = { text: f.text.trim(), votes_for: blank(f.vf), votes_against: blank(f.va), votes_abstain: blank(f.vb), owner_emp: emp, owner_name: blank(f.own) || (emp && em[emp] ? em[emp].full_name : null), due: blank(f.due), outcome: blank(f.oc), outcome_note: blank(f.on) };
        if (m) row.agenda_id = blank(f.ag);
        if (vl || lk) ['text'].concat(vl === 'closed' || lk ? ['votes_for', 'votes_against', 'votes_abstain'] : []).concat(lk ? ['outcome', 'outcome_note', 'agenda_id'] : vl === 'closed' && f.oc !== 'postponed' ? ['outcome'] : []).forEach(k => delete row[k]);   // locked by the vote or the approved minutes
        if (r) await db.upd('gov_resolutions', { id: 'eq.' + r.id }, Object.assign(row, { status: f.st, followup: blank(f.fu) })); else await db.ins('gov_resolutions', Object.assign(row, { meeting_id: m.id, company_id: S.cid })); }, { wide: true });
      const F = $('#mform', d); if (vl || lk) F.text.readOnly = true; if (vl === 'closed' || lk) ['vf', 'va', 'vb'].forEach(k => { F[k].readOnly = true; }); if (lk) ['oc', 'on', 'ag'].forEach(k => { if (F[k]) F[k].disabled = true; });
      return d; };
    const meetForm = m => dlg(m ? m.no + ' · ' + bn(m.body_id) : tr('اجتماع جديد'), `<div class="fg">${field('المجلس أو اللجنة', `<select name="body" required>${bodies.filter(b => b.active || (m && m.body_id === b.id)).map(b => opt(b.id, uN(b.name), m ? m.body_id : '')).join('')}</select>`)}
        ${field('الموعد', `<input type="datetime-local" name="at" required value="${esc(m ? atLocal(m.at) : '')}">`)}${field('المكان', inp('place', m ? m.place || '' : '', 'maxlength="200"'))}${m ? field('وقت الانتهاء', `<input type="datetime-local" name="end" value="${esc(m.ended_at ? atLocal(m.ended_at) : '')}">`) : ''}
        ${m ? `<div class="wide"><a class="btn sm pri" id="gmfile" href="#/gov?t=meeting&id=${m.id}">${esc(tr('ملف الاجتماع: البنود والحضور والدعوات والحزمة والمحضر'))}</a> ${m.minutes_status === 'approved' ? `<span class="badge ok">${esc(tr('المحضر معتمد ومقفل'))}</span>` : ''}</div>` : ''}
        ${field('الحالة', `<select name="st">${Object.entries(GM_ST).map(([k, v]) => opt(k, tr(v), m ? m.status : 'planned')).join('')}</select>`)}
        ${field('جدول الأعمال', `<textarea name="agenda" rows="4" maxlength="6000">${esc(m ? m.agenda || '' : '')}</textarea>`, 'wide')}
        ${m ? field('الحضور', `<textarea name="att" rows="2" maxlength="2000">${esc(m.attendees || '')}</textarea>`, 'wide') + field('اكتمل النصاب', `<select name="q">${opt('', '—', m.quorum_met == null ? '' : String(m.quorum_met))}${opt('true', tr('نعم'), String(m.quorum_met))}${opt('false', tr('لا'), String(m.quorum_met))}</select>`)
          + field('المحضر', `<textarea name="min" rows="6" maxlength="20000">${esc(m.minutes || '')}</textarea>`, 'wide')
          + `<div class="wide"><h3>${esc(tr('القرارات'))}</h3>${rs.filter(r => r.meeting_id === m.id).map(r => `<div class="small" style="border-bottom:1px solid var(--line);padding:6px 0"><span class="num">${esc(r.no)}</span> ${esc(uT(r.text))} ${grBadge(r)}${r.owner_name ? ' · ' + esc(uN(r.owner_name)) : ''}${r.due ? ' · <span class="num">' + esc(r.due) + '</span>' : ''}
              ${r.vote_status === 'open' ? ` <span class="badge wait">${esc(tr('تصويت مفتوح'))}</span> <button type="button" class="btn sm" data-gvc="${r.id}">${esc(tr('إغلاق التصويت'))}</button>` : r.vote_status === 'closed' ? ` <span class="small numt">(${esc(tr('موافق'))} ${r.votes_for || 0} · ${esc(tr('معارض'))} ${r.votes_against || 0} · ${esc(tr('ممتنع'))} ${r.votes_abstain || 0})</span> ${goutB(r)}` : ` ${goutB(r)} <button type="button" class="btn sm" data-gvo="${r.id}">${esc(tr('تصويت إلكتروني'))}</button>`}</div>`).join('') || `<p class="muted small">${esc(tr('لا توجد قرارات'))}</p>`}
            <button type="button" class="btn sm" id="grn" style="margin-top:8px">${esc(tr('+ قرار'))}</button></div>
            <div class="wide"><h3>${esc(tr('مستندات الاجتماع'))}</h3>${gds.filter(d => d.meeting_id === m.id).map(d => `<div class="small row" style="justify-content:space-between;border-bottom:1px solid var(--line);padding:4px 0"><a href="#" data-gdl="${d.id}">📎 ${esc(uT(d.title))}</a><button type="button" class="btn sm danger" data-gdd="${d.id}">${esc(tr('حذف'))}</button></div>`).join('') || `<p class="muted small">${esc(tr('لا توجد مستندات'))}</p>`}
              <div class="row" style="gap:6px;flex-wrap:wrap;margin-top:6px"><input id="gdt" placeholder="${esc(tr('عنوان المستند'))}" maxlength="200" style="width:auto"><input type="file" id="gdf" style="width:auto"><button type="button" class="btn sm" id="gdu">${esc(tr('رفع'))}</button></div>
              <p class="muted small">${esc(tr('يراها أعضاء المجلس أو اللجنة في «بوابة المجلس». الحد 5 ميجابايت للملف.'))}</p></div>` : ''}</div>`,
      async f => { const row = { body_id: f.body, at: new Date(f.at).toISOString(), place: blank(f.place), status: f.st, agenda: blank(f.agenda) };
        if (!m) { await db.ins('gov_meetings', Object.assign(row, { company_id: S.cid })); return; }
        if (m.minutes_status === 'approved') throw new Error(tr('اعتُمد المحضر وقُفل الاجتماع: افتح ملفه لتصحيحه بإصدار جديد'));
        await db.upd('gov_meetings', { id: 'eq.' + m.id }, Object.assign(row, { ended_at: f.end ? new Date(f.end).toISOString() : null }, { attendees: blank(f.att), quorum_met: f.q === '' ? null : f.q === 'true', minutes: blank(f.min) })); }, { wide: true });
    const openR = rs.filter(r => ['open', 'in_progress'].includes(r.status) && !['rejected', 'postponed'].includes(r.outcome));
    box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('الاجتماعات'))}</h2><button class="btn pri" id="gmn">${esc(tr('+ اجتماع'))}</button></div>
      ${tbl([{ t: 'الاجتماع', h: m => `<span class="num">${esc(m.no)}</span> <b>${esc(bn(m.body_id))}</b><div class="small muted">${esc(uN(m.place) || '')}</div>` }, { t: 'الموعد', h: m => `<span class="num">${esc(atLocal(m.at).replace('T', ' '))}</span>` },
        { t: 'القرارات', r: 1, h: m => rs.filter(r => r.meeting_id === m.id).length }, { t: 'المحضر', h: m => m.minutes || m.minutes_status !== 'draft' ? (m.minutes_status === 'approved' ? bdg('معتمد', 'ok') : m.minutes_status === 'circulated' ? bdg('معروض على الأعضاء', 'wait') : `<span class="badge ok">${esc(tr('مكتمل'))}</span>`) : m.status === 'held' ? `<span class="badge bad">${esc(tr('ناقص'))}</span>` : '—' },
        { t: 'الحالة', h: m => `<span class="badge ${m.status === 'held' ? 'ok' : m.status === 'planned' ? 'wait' : ''}">${esc(tr(GM_ST[m.status]))}</span>` }], ms, { onRow: true, empty: 'لا توجد اجتماعات' })}</div>
      <div class="card" id="grt" style="margin-top:14px"><h2>${esc(tr('القرارات قيد المتابعة'))}</h2>${tbl([{ t: 'القرار', h: r => `<span class="num">${esc(r.no)}</span> ${esc(uT(r.text))}` }, { t: 'المسؤول', h: r => esc(uN(r.owner_name) || '—') },
        { t: 'الموعد', h: r => fdate(r.due) }, { t: 'الحالة', h: grBadge }], openR, { onRow: true, empty: 'لا توجد قرارات مفتوحة' })}</div>`;
    $('#gmn', box).onclick = () => meetForm(null);
    bindRows($$('.card', box)[0], ms, m => { const d = meetForm(m); setTimeout(() => { const b = $('#grn'); if (b) b.onclick = () => { $('#dlg').close(); resForm(m, null); };
      const dd = $('#dlg');
      $$('[data-gvo]', dd).forEach(x => x.onclick = () => { dd.close(); dlg(tr('تصويت إلكتروني'), `<div class="fg">${field('إغلاق التصويت', `<input type="datetime-local" name="ends" required value="${esc(new Date(Date.now() + 2 * 864e5 + 3 * 36e5).toISOString().slice(0, 16))}">`)}</div>`,
        async f => { await db.rpc('gov_vote_open', { p_res: x.dataset.gvo, p_ends: new Date(f.ends).toISOString() }); toast(tr('فُتح التصويت')); }, { ok: tr('فتح التصويت') }); });
      $$('[data-gvc]', dd).forEach(x => x.onclick = () => busy(x, async () => { const r = await db.rpc('gov_vote_close', { p_res: x.dataset.gvc }); toast(tr('موافق') + ' ' + r.for + ' · ' + tr('معارض') + ' ' + r.against + ' · ' + tr('ممتنع') + ' ' + r.abstain); dd.close(); route(); }));
      $$('[data-gdl]', dd).forEach(x => x.onclick = e => { e.preventDefault(); govDocLink(x.dataset.gdl); });
      $$('[data-gdd]', dd).forEach(x => x.onclick = async () => { try { await db.del('gov_docs', { id: 'eq.' + x.dataset.gdd }); x.closest('.row').remove(); } catch (e) { toast(e.message); } });
      const up = $('#gdu', dd); if (up) up.onclick = () => busy(up, async () => { const fl = $('#gdf', dd).files[0], ti = $('#gdt', dd).value.trim() || (fl && fl.name);
        if (!fl) { toast(tr('اختر ملفا')); return; } const data = await govFile(fl).catch(e => { toast(e.message); return null; }); if (!data) return;
        await db.ins('gov_docs', { meeting_id: m.id, company_id: S.cid, title: ti, file_name: fl.name, mime: fl.type || null, data }); toast(tr('رُفع المستند')); dd.close(); route(); });
    }, 50); return d; });
    bindRows($('#grt', box), openR, r => resForm(ms.find(m => m.id === r.meeting_id), r));
  }

  if (tab === 'minutes') return govMinutesTab(box, bodies);   // 0287
  if (tab === 'calendar') return govCalendarTab(box, bodies);   // 0287
  if (tab === 'bodies') {
    const [mem, users, brr] = await Promise.all([db.get('gov_members', { company_id: 'eq.' + S.cid, order: 'role' }), membersNamed(),
      db.get('board_report_rules', { company_id: 'eq.' + S.cid, select: 'body_id,kinds' }).catch(() => [])]);
    const brRules = {}; brr.forEach(x => brRules[x.body_id] = x.kinds || []);
    const uName = u => { const x = users.find(m => m.user_id === u); return x ? x.name : '—'; };
    const form = b => dlg(b ? uN(b.name) : tr('مجلس أو لجنة'), `<div class="fg">${field('الاسم', inp('name', b ? b.name : '', 'maxlength="120" required'))}${field('النوع', `<select name="kind">${Object.entries(GB_KIND).map(([k, v]) => opt(k, tr(v), b ? b.kind : 'board')).join('')}</select>`)}
        ${field('بداية الدورة', `<input type="date" name="tf" value="${esc(b ? b.term_from || '' : '')}">`)}${field('نهاية الدورة', `<input type="date" name="tt" value="${esc(b ? b.term_to || '' : '')}">`)}
        <div class="wide"><h3>${esc(tr('قواعد التصويت والنصاب'))}</h3><p class="muted small" style="margin:0">${esc(tr('أدخلها من نظام المنشأة الأساس أو لائحة اللجنة (للتحقق). وعد يحسب بها النتيجة ولا يفترض قاعدة نظامية.'))}</p></div>
        ${field('تُحسب الأغلبية على', `<select name="mb">${Object.entries(GMAJ).map(([k, v]) => opt(k, tr(v), b ? b.maj_base : 'cast')).join('')}</select>`)}${field('يُقر القرار بأكثر من (%)', inp('mp', b ? +b.maj_pct : 50, 'type="number" min="0" max="99.99" step="0.01"'))}
        ${field('نصاب الاجتماع (%)', inp('qp', b && b.quorum_pct != null ? +b.quorum_pct : '', 'type="number" min="1" max="100" step="0.01"'))}${field('مدة الإشعار بالاجتماع (يوم)', inp('nd', b && b.notice_days != null ? b.notice_days : '', 'type="number" min="0" max="90"'))}
        <label class="row small wide" style="gap:8px"><input type="checkbox" name="cc" style="width:auto" ${b && b.chair_casting ? 'checked' : ''}> ${esc(tr('عند تساوي الأصوات يرجّح صوت الرئيس'))}</label>
        ${field('المهام والصلاحيات', `<textarea name="mandate" rows="3" maxlength="2000">${esc(b ? b.mandate || '' : '')}</textarea>`, 'wide')}
        ${b && has('owner', 'admin') ? `<div class="wide"><h3>${esc(tr('تقارير الإدارة الدورية التي تصله تلقائيا'))}</h3><div class="row" style="gap:6px 14px;flex-wrap:wrap">${BR_K.map(([k, t]) => `<label class="row small" style="gap:5px"><input type="checkbox" name="brk_${k}" style="width:auto" ${(brRules[b.id] || []).includes(k) ? 'checked' : ''}> ${esc(tr(t))}</label>`).join('')}</div>
          <p class="muted small">${esc(tr('يصل التقرير الكامل كما أُرسل للمالك إلى بوابة المجلس عند إرساله، ويبقى محفوظا فيها.'))}</p></div>` : ''}
        ${b ? `<div class="wide"><h3>${esc(tr('الأعضاء'))}</h3>${mem.filter(x => x.body_id === b.id).map(x => `<div class="small row" style="justify-content:space-between;border-bottom:1px solid var(--line);padding:5px 0"><span><b>${esc(uN(x.name))}</b> · ${esc(tr(GM_ROLE[x.role]))}${x.user_id ? ` <span class="badge ok">${esc(tr('يدخل البوابة'))}</span>` : x.portal_at ? ` <span class="badge ok">${esc(tr('رابط خاص فعّال'))}</span>` : ''}</span>
                ${x.user_id ? '' : `<button type="button" class="btn sm" data-gml="${x.id}">${esc(tr(x.portal_at ? 'الرابط' : 'رابط خاص للعضو'))}</button>`}<button type="button" class="btn sm" data-gmr="${x.id}">${esc(tr('الملف'))}</button><button type="button" class="btn sm danger" data-gmd="${x.id}">${esc(tr('حذف'))}</button></div>`).join('') || `<p class="muted small">${esc(tr('لا يوجد أعضاء'))}</p>`}
          <div class="row" style="gap:6px;margin-top:8px;flex-wrap:wrap"><input name="mn" placeholder="${esc(tr('اسم العضو'))}" maxlength="150" style="width:auto"><select name="mr" style="width:auto">${Object.entries(GM_ROLE).map(([k, v]) => opt(k, tr(v), 'member')).join('')}</select>${empSel('me', '')}<input name="mem" type="email" placeholder="${esc(tr('بريد العضو (لإرسال رابطه)'))}" maxlength="200" dir="ltr" style="width:auto"><select name="mu" style="width:auto"><option value="">${esc(tr('حساب في وعد (للبوابة والتصويت)'))}</option>${users.map(m => opt(m.user_id, uName(m.user_id), '')).join('')}</select></div>
          <p class="muted small">${esc(tr('لإضافة عضو اكتب اسمه أو اختر موظفا ثم احفظ.'))}</p></div>` + field('الحالة', `<select name="act">${opt('true', tr('نشط'), String(b.active))}${opt('false', tr('منتهي'), String(b.active))}</select>`) : ''}</div>`,
      async f => { const row = { name: f.name.trim(), kind: f.kind, term_from: blank(f.tf), term_to: blank(f.tt), mandate: blank(f.mandate), maj_base: f.mb, maj_pct: f.mp === '' ? 50 : +f.mp, quorum_pct: blank(f.qp), notice_days: blank(f.nd), chair_casting: !!f.cc };
        if (!b) { await db.ins('gov_bodies', Object.assign(row, { company_id: S.cid })); return; }
        await db.upd('gov_bodies', { id: 'eq.' + b.id }, Object.assign(row, { active: f.act === 'true' }));
        if (has('owner', 'admin')) await db.rpc('board_reports_set', { p_body: b.id, p_kinds: BR_K.map(x => x[0]).filter(k => f['brk_' + k]) });   // 0304
        const me = blank(f.me), nm = (f.mn || '').trim() || (me && em[me] ? em[me].full_name : '');
        if (nm) await db.ins('gov_members', { body_id: b.id, company_id: S.cid, name: nm, role: f.mr, employee_id: me, user_id: blank(f.mu), email: blank(f.mem) }); }, { wide: true });
    box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('المجالس واللجان'))}</h2><button class="btn pri" id="gbn">${esc(tr('+ مجلس أو لجنة'))}</button></div>
      ${tbl([{ t: 'الاسم', h: b => `<b>${esc(uN(b.name))}</b>${b.active ? '' : ` <span class="badge">${esc(tr('منتهي'))}</span>`}<div class="small muted">${esc(tr(GB_KIND[b.kind]))}</div>` },
        { t: 'الأعضاء', r: 1, h: b => mem.filter(x => x.body_id === b.id).length }, { t: 'الرئيس', h: b => esc(uN((mem.find(x => x.body_id === b.id && x.role === 'chair') || {}).name) || '—') },
        { t: 'الدورة', h: b => `<span class="num">${esc(b.term_from || '')}${b.term_to ? ' – ' + esc(b.term_to) : ''}</span>` }], bodies, { onRow: true, empty: 'لا توجد مجالس أو لجان' })}</div>`;
    $('#gbn', box).onclick = () => form(null);
    bindRows(box, bodies, b => { const d = form(b); setTimeout(() => { $$('[data-gmd]').forEach(x => x.onclick = async () => { try { await db.del('gov_members', { id: 'eq.' + x.dataset.gmd }); x.closest('.row').remove(); } catch (e) { toast(e.message); } });
      $$('[data-gmr]').forEach(x => x.onclick = () => { $('#dlg').close(); govMemberFile(x.dataset.gmr); });
      $$('[data-gml]').forEach(x => x.onclick = () => { const mm = mem.find(z => z.id === x.dataset.gml); $('#dlg').close(); govMemberLink(mm); }); }, 50); return d; });
  }

  if (tab === 'circular') {   // 0234: circular resolutions and electronic votes
    const rs = (await db.get('gov_resolutions', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 500 })).filter(r => r.circular || r.vote_status);
    const form = () => dlg(tr('قرار بالتمرير'), `<div class="fg">${field('المجلس أو اللجنة', `<select name="body" required>${bodies.filter(b => b.active).map(b => opt(b.id, uN(b.name), '')).join('')}</select>`)}
        ${field('إغلاق التصويت', `<input type="datetime-local" name="ends" required value="${esc(new Date(Date.now() + 3 * 864e5 + 3 * 36e5).toISOString().slice(0, 16))}">`)}
        ${field('نص القرار', `<textarea name="text" rows="4" maxlength="4000" required></textarea>`, 'wide')}</div>
        <p class="muted small">${esc(tr('يصوت الأعضاء المرتبطون بحساب في وعد من «بوابة المجلس». أمين السر والمراقب لا يصوتان. القاعدة النظامية لاعتماد القرار بالتمرير يحددها نظام المنشأة الأساسي.'))}</p>`,
      async f => { const [r] = await db.ins('gov_resolutions', { body_id: f.body, company_id: S.cid, text: f.text.trim() }); await db.rpc('gov_vote_open', { p_res: r.id, p_ends: new Date(f.ends).toISOString() }); toast(tr('فُتح التصويت')); }, { ok: tr('فتح التصويت'), wide: true });
    box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('القرارات بالتمرير والتصويت الإلكتروني'))}</h2><button class="btn pri" id="gcn">${esc(tr('+ قرار بالتمرير'))}</button></div>
      ${tbl([{ t: 'القرار', h: r => `<span class="num">${esc(r.no)}</span> ${esc(uT(r.text))}<div class="small muted">${esc(bn(r.body_id))}${r.circular ? ' · ' + esc(tr('بالتمرير')) : ''}</div>` },
        { t: 'التصويت', h: r => r.vote_status === 'open' ? `<span class="badge wait">${esc(tr('مفتوح حتى'))} <span class="num">${esc(saT(r.vote_ends))}</span></span>`
          : r.vote_status === 'closed' ? `<span class="numt">${esc(tr('موافق'))} ${r.votes_for || 0} · ${esc(tr('معارض'))} ${r.votes_against || 0} · ${esc(tr('ممتنع'))} ${r.votes_abstain || 0}</span> ${goutB(r)}` : '—' },
        { t: '', h: r => (r.vote_status === 'open' ? `<button type="button" class="btn sm" data-gvc="${r.id}">${esc(tr('إغلاق التصويت'))}</button> <button type="button" class="btn sm" data-gvn="${r.id}">${esc(tr('إشعار كل عضو'))}</button> ` : '') + `<button type="button" class="btn sm" data-gvw="${r.id}">${esc(tr('الأصوات والأسباب'))}</button>` }], rs, { empty: 'لا توجد قرارات بالتمرير' })}</div>`;
    $('#gcn', box).onclick = form; govNotifyBind(box);   // 0327
    const gvm = await db.get('gov_members', { company_id: 'eq.' + S.cid, select: 'id,name' }).catch(() => []); $$('[data-gvw]', box).forEach(b => b.onclick = () => govVotesDlg(rs.find(r => r.id === b.dataset.gvw), gvm));
    $$('[data-gvc]', box).forEach(b => b.onclick = () => busy(b, async () => { const x = await db.rpc('gov_vote_close', { p_res: b.dataset.gvc });
      toast(tr('أُغلق التصويت') + ': ' + tr('موافق') + ' ' + x.for + ' · ' + tr('معارض') + ' ' + x.against + ' · ' + tr('ممتنع') + ' ' + x.abstain + ' · ' + tr('لم يصوت') + ' ' + x.not_voted + ' · ' + tr(GOUT[x.passed ? 'approved' : 'rejected'])); route(); }));
  }

  if (tab === 'disclosures') {   // 0234: annual conflict-of-interest disclosures
    const y = new Date().getFullYear(), [mem, ds] = await Promise.all([db.get('gov_members', { company_id: 'eq.' + S.cid, order: 'name' }), db.get('gov_disclosures', { company_id: 'eq.' + S.cid, year: 'eq.' + y })]);
    const voters = mem.filter(m => !['secretary', 'observer'].includes(m.role) && (!m.until || m.until >= today()));
    box.innerHTML = `<div class="card"><h2>${esc(tr('إفصاحات تعارض المصالح'))} <span class="num">${y}</span></h2>
      <p class="muted small" style="margin-top:0">${esc(tr('يقدمها كل عضو بنفسه من «بوابة المجلس» مرة كل سنة. العضو غير المرتبط بحساب في وعد يُربط من تبويب «المجالس واللجان».'))}</p>
      ${tbl([{ t: 'العضو', h: m => `<b>${esc(uN(m.name))}</b><div class="small muted">${esc(bn(m.body_id))} · ${esc(tr(GM_ROLE[m.role]))}</div>` },
        { t: 'الإفصاح', h: m => { const d = ds.find(x => x.member_id === m.id); return d ? `<span class="badge ${d.has_conflict ? 'wait' : 'ok'}">${esc(tr(d.has_conflict ? 'يوجد تعارض' : 'لا يوجد تعارض'))}</span>${d.details ? `<div class="small">${esc(uT(d.details))}</div>` : ''}${d.related_parties ? `<div class="small muted">${esc(tr('أطراف ذات علاقة'))}: ${esc(d.related_parties)}</div>` : ''}`
          : `<span class="badge bad">${esc(tr('لم يُقدّم'))}</span>${m.user_id ? '' : ` <span class="small muted">${esc(tr('غير مرتبط بحساب'))}</span>`}`; } },
        { t: 'التاريخ', h: m => { const d = ds.find(x => x.member_id === m.id); return d ? `<span class="num">${esc(saT(d.signed_at).slice(0, 10))}</span>` : '—'; } }], voters, { empty: 'لا يوجد أعضاء' })}</div>`;
    await govDiscCard(box, act);   // 0307: the executives and the shareholders' link
  }

  if (tab === 'policies') {   // 0234: policies with owner, version, review and acknowledgement rate
    const ps = await db.rpc('policy_ack_stats', { p_company: S.cid });
    const form = p => dlg(uT(p.title), `<div class="fg">${field('مالك السياسة', inp('own', p.owner || '', 'maxlength="150"'))}${field('موعد المراجعة', `<input type="date" name="rev" value="${esc(p.review_due || '')}">`)}
        </div><p class="muted small">${esc(tr('يُعدّل نص السياسة ويُعتمد من «السياسات» (مسودة ثم اعتماد). تغيير النص يرفع الإصدار ويطلب إقرار الموظفين من جديد.'))}</p>`,
      async f => { await db.rpc('policy_meta_set', { p_policy: p.id, p_owner: f.own, p_review: blank(f.rev), p_approve: false }); });   // «زائدة» 2026-12-22: no second approval path here
    box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('السياسات'))}</h2><a class="btn" href="#/policies">${esc(tr('تحرير السياسات'))}</a></div>
      ${tbl([{ t: 'السياسة', h: p => `<b>${esc(uT(p.title))}</b>${p.active ? '' : ` <span class="badge">${esc(tr('موقوفة'))}</span>`}<div class="small muted">${esc(p.owner || '')}</div>` },
        { t: 'الإصدار', r: 1, h: p => p.version }, { t: 'معتمدة', h: p => p.approved_by ? `<span class="badge ok">${esc(p.approved_by)}</span>` : `<span class="badge wait">${esc(tr('غير معتمد'))}</span>` },
        { t: 'إقرار الموظفين', r: 1, h: p => p.employees ? `<b class="${p.acked / p.employees >= 0.9 ? 'ok' : 'bad'}">${Math.round(100 * p.acked / p.employees)}%</b> <span class="small muted num">${p.acked} / ${p.employees}</span>` : '—' },
        { t: 'المراجعة', h: p => p.review_due ? fdate(p.review_due) + (p.review_due <= today() ? ` <span class="badge bad">${esc(tr('حان موعدها'))}</span>` : '') : '—' }], ps, { onRow: true, empty: 'لا توجد سياسات' })}</div>`;
    bindRows(box, ps, form);
  }

  if (tab === 'evaluations') {   // 0237: annual board and committee evaluation
    const [evs, members] = await Promise.all([db.get('gov_evaluations', { company_id: 'eq.' + S.cid, order: 'year.desc' }), db.get('gov_members', { company_id: 'eq.' + S.cid, select: 'id,body_id,role' })]);
    const DEF = ['وضوح استراتيجية المنشأة وأهدافها لدى المجلس', 'جودة مواد الاجتماعات ووصولها في وقت كاف', 'فعالية النقاش واتخاذ القرار', 'متابعة تنفيذ القرارات', 'فعالية اللجان وتقاريرها',
      'تنوع خبرات الأعضاء واستقلاليتهم', 'الإشراف على المخاطر والرقابة الداخلية', 'وضوح العلاقة مع الإدارة التنفيذية'];
    const form = () => dlg(tr('تقييم سنوي'), `<div class="fg">${field('المجلس أو اللجنة', `<select name="b">${bodies.filter(b => b.active).map(b => opt(b.id, uN(b.name), '')).join('')}</select>`)}${field('السنة', inp('y', new Date().getFullYear(), 'type="number" min="2000" max="2100"'))}
        ${field('الأسئلة (سطر لكل سؤال، الإجابة من 1 إلى 5)', `<textarea name="q" rows="9">${esc(DEF.map(tr).join('\n'))}</textarea>`, 'wide')}</div>
        <p class="muted small">${esc(tr('يجيب الأعضاء من بوابة المجلس أو من رابطهم الخاص. النتائج تُعرض مجمّعة دون اسم المجيب.'))}</p>`,
      async f => { const qs = f.q.split('\n').map(x => x.trim()).filter(Boolean); if (!qs.length) throw new Error(tr('اكتب سؤالا واحدا على الأقل'));
        await db.ins('gov_evaluations', { company_id: S.cid, body_id: f.b, year: +f.y, questions: qs }); }, { wide: true });
    box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('تقييم المجالس واللجان'))}</h2><button class="btn pri" id="gevn">${esc(tr('+ تقييم سنوي'))}</button></div>
      ${tbl([{ t: 'المجلس أو اللجنة', h: e => `<b>${esc(bn(e.body_id))}</b>` }, { t: 'السنة', r: 1, h: e => e.year }, { t: 'الأسئلة', r: 1, h: e => e.questions.length },
        { t: 'الحالة', h: e => `<span class="badge ${e.status === 'open' ? 'wait' : 'ok'}">${esc(tr(e.status === 'open' ? 'مفتوح' : 'مغلق'))}</span>` }], evs, { onRow: true, empty: 'لا توجد تقييمات' })}</div>`;
    $('#gevn', box).onclick = form;
    bindRows(box, evs, async e => { const r = await db.rpc('gov_eval_results', { p_eval: e.id });
      const d = modal(bn(e.body_id) + ' · ' + e.year, `<p class="small">${esc(tr('أجاب'))} <b class="num">${r.answers}</b> ${esc(tr('من'))} <b class="num">${r.members}</b></p>
        ${tbl([{ t: 'السؤال', h: q => esc(q.q) }, { t: 'المتوسط من 5', r: 1, h: q => q.avg == null ? '—' : `<b class="${q.avg >= 4 ? 'ok' : q.avg < 3 ? 'bad' : ''}">${q.avg}</b>` }], r.questions || [])}
        ${r.comments.length ? `<h3>${esc(tr('ملاحظات الأعضاء'))}</h3>${r.comments.map(c => `<p class="small" style="border-bottom:1px solid var(--line);padding:4px 0">${esc(c)}</p>`).join('')}` : ''}
        ${e.status === 'open' ? `<button type="button" class="btn" id="gevc">${esc(tr('إغلاق التقييم'))}</button>` : ''}`, { wide: true });
      const c = $('#gevc', d); if (c) c.onclick = async () => { await db.upd('gov_evaluations', { id: 'eq.' + e.id }, { status: 'closed' }); d.close(); route(); }; });
  }

  if (tab === 'rpt') {   // 0237: related-party transactions — the register and what the books show
    const to = today(), from = addDays(to, -365), [rows, act, ps, mem, rs] = await Promise.all([db.get('gov_rpt', { company_id: 'eq.' + S.cid, order: 'date.desc' }), db.rpc('gov_rpt_activity', { p_company: S.cid, p_from: from, p_to: to }),
      db.get('parties', { company_id: 'eq.' + S.cid, select: 'id,name,kind,related_party', order: 'name' }).catch(() => []), db.get('gov_members', { company_id: 'eq.' + S.cid, select: 'id,name' }),
      db.get('gov_resolutions', { company_id: 'eq.' + S.cid, select: 'id,no,text', order: 'created_at.desc', limit: 200 })]);
    const APR = { pending: 'بانتظار الموافقة', board: 'وافق المجلس', assembly: 'وافقت الجمعية العامة', rejected: 'مرفوض' };
    const form = r => dlg(r ? r.party_name : tr('تعامل مع طرف ذي علاقة'), `<div class="fg">${field('الطرف (من العملاء أو الموردين)', `<select name="p">${none(r ? r.party_id : '')}${ps.map(p => opt(p.id, uN(p.name), r ? r.party_id : '')).join('')}</select>`)}
        ${field('أو اسم الطرف', inp('pn', r ? r.party_name : '', 'maxlength="200"'))}${field('العلاقة', inp('rel', r ? r.relation || '' : '', 'maxlength="200" placeholder="' + esc(tr('مثال: يملكها قريب عضو مجلس')) + '"'))}
        ${field('طبيعة التعامل', inp('nat', r ? r.nature : '', 'maxlength="500" required'), 'wide')}${field('المبلغ', inp('amt', r ? r.amount || '' : '', 'type="number" min="0" step="0.01"'))}${field('التاريخ', inp('d', r ? r.date : today(), 'type="date"'))}
        ${field('العضو صاحب المصلحة', `<select name="m">${none(r ? r.member_id : '')}${mem.map(m => opt(m.id, uN(m.name), r ? r.member_id : '')).join('')}</select>`)}
        ${field('الموافقة', `<select name="ap">${Object.entries(APR).map(([k, v]) => opt(k, tr(v), r ? r.approval : 'pending')).join('')}</select>`)}
        ${field('قرار الموافقة', `<select name="res">${none(r ? r.resolution_id : '')}${rs.map(x => opt(x.id, x.no + ' · ' + uT(String(x.text).slice(0, 60)), r ? r.resolution_id : '')).join('')}</select>`, 'wide')}
        ${field('ملاحظة', inp('note', r ? r.note || '' : '', 'maxlength="1000"'), 'wide')}</div><p class="muted small">${esc(tr('العضو صاحب المصلحة لا يستطيع التصويت على القرار المرتبط بتعامله.'))}</p>`,
      async f => { const pn = (f.pn || '').trim() || (ps.find(p => p.id === f.p) || {}).name || '';
        const row = { party_id: blank(f.p), party_name: pn, relation: blank(f.rel), nature: f.nat.trim(), amount: blank(f.amt), date: f.d || today(), member_id: blank(f.m), approval: f.ap, resolution_id: blank(f.res), note: blank(f.note) };
        if (r) await db.upd('gov_rpt', { id: 'eq.' + r.id }, row); else await db.ins('gov_rpt', Object.assign(row, { company_id: S.cid })); }, { wide: true });
    box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('سجل التعاملات مع الأطراف ذات العلاقة'))}</h2><button class="btn pri" id="grpn">${esc(tr('+ تعامل'))}</button></div>
      ${tbl([{ t: 'الطرف', h: r => `<b data-nt>${esc(r.party_name)}</b><div class="small muted">${esc(r.relation || '')}</div>` }, { t: 'التعامل', h: r => esc(r.nature) }, { t: 'المبلغ', r: 1, h: r => r.amount != null ? money(r.amount) : '—' },
        { t: 'الموافقة', h: r => `<span class="badge ${['board', 'assembly'].includes(r.approval) ? 'ok' : r.approval === 'rejected' ? 'bad' : 'wait'}">${esc(tr(APR[r.approval]))}</span>` }], rows, { onRow: true, empty: 'لا توجد تعاملات مسجلة' })}</div>
      <div class="card" style="margin-top:14px"><div class="row" style="justify-content:space-between"><h2>${esc(tr('ما تظهره الدفاتر آخر سنة'))}</h2><button type="button" class="btn sm" id="grpm">${esc(tr('تحديد طرف ذي علاقة'))}</button></div>
        ${tbl([{ t: 'الطرف', h: a => `<b data-nt>${esc(a.name)}</b><div class="small muted">${esc(a.relation || '')}</div>` }, { t: 'مبيعات له', r: 1, h: a => money(a.sales) }, { t: 'مشتريات منه', r: 1, h: a => money(a.purchases) },
          { t: 'المعتمد في السجل', r: 1, h: a => money(a.approved) }, { t: '', h: a => (+a.sales + +a.purchases) > +a.approved ? `<span class="badge bad">${esc(tr('تعامل أكبر من المعتمد'))}</span>` : `<span class="badge ok">${esc(tr('مغطى'))}</span>` }],
          act, { empty: 'لم يُحدد أي عميل أو مورد طرفا ذا علاقة' })}</div>`;
    $('#grpn', box).onclick = () => form(null); bindRows($$('.card', box)[0], rows, form);
    $('#grpm', box).onclick = () => dlg(tr('تحديد طرف ذي علاقة'), `<div class="fg">${field('العميل أو المورد', `<select name="p">${ps.map(p => opt(p.id, uN(p.name) + (p.related_party ? ' ✓' : ''), '')).join('')}</select>`, 'wide')}
        ${field('العلاقة', inp('rel', '', 'maxlength="200"'), 'wide')}<label class="row small" style="gap:6px"><input type="checkbox" name="on" style="width:auto" checked> ${esc(tr('طرف ذو علاقة'))}</label></div>`,
      async f => { await db.rpc('gov_party_related', { p_party: f.p, p_on: !!f.on, p_relation: f.rel }); });
  }



  if (tab === 'doa') {
    const rows = await db.get('doa_rules', { company_id: 'eq.' + S.cid, order: 'sort,area,limit_from.nullsfirst' });
    const form = r => dlg(r ? r.action : tr('صلاحية'), `<div class="fg">${field('المجال', `<input name="area" list="doal" maxlength="120" required value="${esc(r ? r.area : '')}"><datalist id="doal">${['المشتريات', 'المدفوعات', 'المبيعات والخصومات', 'التوظيف', 'الرواتب والمكافآت', 'العقود', 'الأصول', 'الموازنة', 'القروض والضمانات'].map(x => `<option value="${esc(x)}">`).join('')}</datalist>`)}
        ${field('الإجراء', inp('action', r ? r.action : '', 'maxlength="200" required'))}${field('من مبلغ', inp('lf', r && r.limit_from != null ? r.limit_from : '', 'type="number" min="0" step="0.01"'))}${field('إلى مبلغ (فارغ = بلا حد)', inp('lt', r && r.limit_to != null ? r.limit_to : '', 'type="number" min="0" step="0.01"'))}
        ${field('يعتمده', inp('ap', r ? r.approver : '', 'maxlength="150" required placeholder="' + esc(tr('مثال: المدير المالي')) + '"'))}${field('ثم (اعتماد ثانٍ)', inp('ap2', r ? r.second_approver || '' : '', 'maxlength="150"'))}
        ${field('ملاحظات', inp('notes', r ? r.notes || '' : '', 'maxlength="1000"'), 'wide')}${field('الترتيب', inp('sort', r ? r.sort : rows.length, 'type="number"'))}
        <div class="wide"><h3>${esc(tr('ربطها بمسارات الاعتماد (اختياري)'))}</h3></div>
        ${field('نوع المستند', `<select name="dt"><option value="">—</option>${Object.entries(AP_TYPES).map(([k, v]) => opt(k, tr(v), r ? r.doc_type : '')).join('')}</select>`)}
        ${field('نوع العقد (إن كان المستند عقدا)', `<select name="ak"><option value="">${esc(tr('كل أنواع العقود'))}</option>${Object.keys(AG_KIND).map(k => opt(k, agT(AG_KIND[k]), r ? r.agreement_kind || '' : '')).join('')}</select>`)}
        ${field('دور المعتمد', `<select name="ar"><option value="">—</option>${AP_ROLES.map(k => opt(k, tr(ROLES[k] || k), r ? r.approver_role : '')).join('')}</select>`)}
        ${field('دور الاعتماد الثاني', `<select name="ar2"><option value="">—</option>${AP_ROLES.map(k => opt(k, tr(ROLES[k] || k), r ? r.second_role : '')).join('')}</select>`)}</div>`,
      async f => { const row = { area: f.area.trim(), action: f.action.trim(), limit_from: blank(f.lf), limit_to: blank(f.lt), approver: f.ap.trim(), second_approver: blank(f.ap2), notes: blank(f.notes), sort: +f.sort || 0, doc_type: blank(f.dt), approver_role: blank(f.ar), second_role: blank(f.ar2), agreement_kind: f.dt === 'agreement' ? blank(f.ak) : null };
        if (r) await db.upd('doa_rules', { id: 'eq.' + r.id }, row); else await db.ins('doa_rules', Object.assign(row, { company_id: S.cid })); });
    box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('جدول الصلاحيات المالية والإدارية'))}</h2><div class="row" style="gap:6px">${has('owner', 'admin') ? `<button class="btn" id="doaap">${esc(tr('تطبيق على مسارات الاعتماد'))}</button>` : ''}<button class="btn pri" id="doan">${esc(tr('+ صلاحية'))}</button></div></div>
      <p class="muted small" style="margin-top:0">${esc(tr('يراه كل موظفي المنشأة من «جدول الصلاحيات». الصفوف المربوطة بنوع مستند ودور معتمد تتحول إلى قواعد في «مسارات الاعتماد» بزر «تطبيق على مسارات الاعتماد»، فيُفرض الاعتماد فعليا.'))}</p>${doaTable(rows)}</div>`;
    $('#doan', box).onclick = () => form(null); bindRows(box, rows, form);
    if ($('#doaap', box)) $('#doaap', box).onclick = () => busy($('#doaap', box), async () => { const n = await db.rpc('doa_apply', { p_company: S.cid });
      toast(n ? tr('أُنشئت أو حُدّثت قواعد الاعتماد') + ': ' + n : tr('حدد نوع المستند ودور المعتمد في الصفوف أولا')); });
  }

  if (tab === 'team') {
    const [mem, team] = await Promise.all([membersNamed(), db.get('gov_team', { company_id: 'eq.' + S.cid })]);
    const can = has('owner');
    box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('أمانة المجلس'))}</h2><button type="button" class="btn sm" id="gvlog">${esc(tr('سجل التغييرات'))}</button></div><p class="muted small" style="margin-top:0">${esc(tr('يعيّن المالك أمانة المجلس. من يوم التعيين تكتب الأمانة وحدها، ويطلع المالك دون تعديل، ولا يرى مدير النظام سجلات المجلس. إن أردت الكتابة بنفسك فأضف نفسك.'))}</p>
      ${tbl([{ t: 'المستخدم', h: m => esc(uN(m.name)) + (m.role ? ` <span class="badge">${esc(tr(ROLES[m.role] || m.role))}</span>` : '') },
        { t: 'في أمانة المجلس', h: m => `<input type="checkbox" data-gvt="${m.user_id}" ${team.some(t => t.user_id === m.user_id) ? 'checked' : ''} ${can ? '' : 'disabled'} aria-label="${esc(tr('في أمانة المجلس'))}">` }], mem)}</div>`;
    $$('[data-gvt]', box).forEach(c => c.onchange = async () => { try { await db.rpc('gov_team_set', { p_company: S.cid, p_user: c.dataset.gvt, p_on: c.checked }); S.ta = await db.rpc('team_access', { p_company: S.cid }); toast(tr('تم الحفظ')); route(); } catch (e) { c.checked = !c.checked; toast(e.message); } });
    $('#gvlog', box).onclick = () => areaLog('gov');
  }
};

/* ---------- 0234: the board portal for members linked to a Waad login ---------- */
const govFile = file => new Promise((ok, no) => { if (file.size > 15 * 1024 * 1024) { no(new Error(tr('الحد الأعلى للملف 15 ميجابايت'))); return; }
  const r = new FileReader(); r.onload = () => ok(String(r.result).split(',')[1]); r.onerror = () => no(new Error(tr('تعذرت قراءة الملف'))); r.readAsDataURL(file); });
const govSave = (u, name, mime) => { const a = document.createElement('a'); a.href = URL.createObjectURL(new Blob([u], { type: mime || 'application/octet-stream' })); a.download = name || 'file'; a.click(); setTimeout(() => URL.revokeObjectURL(a.href), 4000); };
const govDocLink = async id => { try { const f = await fileBytes('gov_docs', id); govSave(f.u, f.name, f.mime); } catch (e) { toast(e.message); } };
// an external member's private link: issue, copy, share, revoke
async function govMemberLink(m) {
  const show = t => { const url = location.origin + location.pathname + '#/gp/' + t, msg = tr('رابطك الخاص لبوابة المجلس (لا تشاركه مع أحد):') + '\n' + url;
    const d = modal(tr('رابط العضو') + ' · ' + uN(m.name), `<p class="small muted" style="margin-top:0">${esc(tr('يفتح العضو بوابة المجلس من هذا الرابط دون حساب: الاجتماعات ومستنداتها، والتصويت، والإفصاح، والتقييم. يتوقف عند انتهاء عضويته أو عند إلغائه.'))}</p>
      <input readonly id="gmlu" value="${esc(url)}" dir="ltr"><div class="row" style="gap:8px;margin-top:10px;flex-wrap:wrap"><button type="button" class="btn" id="gmlc">${esc(tr('نسخ الرابط'))}</button>
      <a class="btn" target="_blank" rel="noopener" href="https://wa.me/?text=${encodeURIComponent(msg)}">${esc(tr('واتساب'))}</a><a class="btn" href="mailto:?subject=${encodeURIComponent(tr('بوابة المجلس'))}&body=${encodeURIComponent(msg)}">${esc(tr('بريد'))}</a>
      <button type="button" class="btn danger" id="gmlx">${esc(tr('إلغاء الرابط'))}</button></div>
      <div class="row" style="gap:6px;margin-top:12px;flex-wrap:wrap;align-items:end">${field('بريد العضو', `<input id="gmle" type="email" maxlength="200" dir="ltr" value="${esc(m.email || '')}">`)}<button type="button" class="btn pri" id="gmlm">${esc(tr('أرسل الرابط بالبريد من وعد'))}</button></div>
      ${m.link_mailed_at ? `<p class="small muted">${esc(tr('آخر إرسال بالبريد'))}: <span class="num">${esc(saT(m.link_mailed_at))}</span></p>` : ''}`, { wide: true });
    $('#gmlc', d).onclick = () => { navigator.clipboard && navigator.clipboard.writeText(url); toast(tr('نُسخ الرابط')); };
    $('#gmlm', d).onclick = () => busy($('#gmlm', d), async () => { try { const em = $('#gmle', d).value.trim();
      if (em !== (m.email || '')) await db.upd('gov_members', { id: 'eq.' + m.id }, { email: em || null });
      await db.rpc('gov_member_link_mail', { p_member: m.id }); toast(tr('سيصله البريد من وعد خلال دقائق')); } catch (e) { toast(e.message); } });
    $('#gmlx', d).onclick = async () => { await db.rpc('gov_member_link', { p_member: m.id, p_on: false }); toast(tr('أُلغي الرابط')); d.close(); route(); }; };
  try { show(await db.rpc('gov_member_link', { p_member: m.id, p_on: true })); } catch (e) { toast(e.message); }
}
VIEWS['#/board'] = async page => {
  const me = S.session.user.id, [mine, bodies] = await Promise.all([db.get('gov_members', { user_id: 'eq.' + me }), db.get('gov_bodies', { order: 'name' }).catch(() => [])]);
  if (!mine.length) { page.innerHTML = `<div class="note">${esc(tr('بوابة المجلس لأعضاء المجالس واللجان المرتبطين بحساب في وعد.'))}</div>`; return; }
  const ids = mine.map(m => m.body_id), y = new Date().getFullYear();
  const evs = await db.get('gov_evaluations', { status: 'eq.open', body_id: 'in.(' + ids.join(',') + ')' }).catch(() => []), myEv = evs.length ? await db.get('gov_eval_answers', { member_id: 'in.(' + mine.map(m => m.id).join(',') + ')', select: 'evaluation_id' }).catch(() => []) : [];
  const [ms, rs, docs, votes, ds] = await Promise.all([db.get('gov_meetings', { body_id: 'in.(' + ids.join(',') + ')', order: 'at.desc', limit: 50 }), db.get('gov_resolutions', { body_id: 'in.(' + ids.join(',') + ')', order: 'created_at.desc', limit: 100 }),
    db.get('gov_docs', { select: 'id,meeting_id,title,file_name,mime,agenda_id,seq', order: 'seq,created_at' }).catch(() => []), db.get('gov_votes', { member_id: 'in.(' + mine.map(m => m.id).join(',') + ')' }).catch(() => []),
    db.get('gov_disclosures', { member_id: 'in.(' + mine.map(m => m.id).join(',') + ')', year: 'eq.' + y }).catch(() => [])]);
  const [agi, vers, dnotes, myNames] = await Promise.all([db.get('gov_agenda_items', { order: 'seq', select: 'id,meeting_id,seq,title,kind,presenter' }).catch(() => []), db.get('gov_minutes_versions', { order: 'version.desc', select: 'id,meeting_id,version' }).catch(() => []), db.get('gov_doc_notes', { order: 'at' }).catch(() => []),
    db.get('gov_members', { body_id: 'in.(' + ids.join(',') + ')', select: 'id,name' }).catch(() => [])]);   // 0307
  ms.forEach(m => { m.items = agi.filter(i => i.meeting_id === m.id); m.docs = docs.filter(d => d.meeting_id === m.id).map(d => Object.assign({}, d, { item: (agi.find(i => i.id === d.agenda_id) || {}).seq, notes: dnotes.filter(n => n.doc_id === d.id).map(n => ({ by: (myNames.find(x => x.id === n.member_id) || {}).name, body: n.body, shared: n.shared })) })); });
  const bn = id => (bodies.find(b => b.id === id) || {}).name || '', mOf = bid => mine.find(m => m.body_id === bid), voteOf = r => votes.find(v => v.resolution_id === r.id);
  const openV = rs.filter(r => r.vote_status === 'open' && new Date(r.vote_ends) > new Date()), upcoming = ms.filter(m => m.status === 'planned');
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('بوابة المجلس'))}</h1><div class="muted">${esc(mine.map(m => bn(m.body_id) + ' (' + tr(GM_ROLE[m.role]) + ')').join(' · '))}</div></div></div>
    ${openV.length ? `<div class="card" style="margin-bottom:14px"><h2>${esc(tr('قرارات بانتظار تصويتك'))}</h2>${openV.map(r => { const v = voteOf(r), m = mOf(r.body_id), can = m && !['secretary', 'observer'].includes(m.role);
      return `<div style="border-bottom:1px solid var(--line);padding:8px 0"><div><span class="num">${esc(r.no)}</span> <b>${esc(uT(r.text))}</b></div><div class="small muted">${esc(bn(r.body_id))} · ${esc(tr('يُغلق'))} <span class="num">${esc(saT(r.vote_ends))}</span>${v ? ' · ' + esc(tr('صوتك')) + ': <b>' + esc(tr(GV_V[v.vote])) + '</b>' : ''}</div>
        ${can ? `<div class="row" style="gap:6px;margin-top:6px">${Object.entries(GV_V).map(([k, t]) => `<button type="button" class="btn sm ${v && v.vote === k ? 'pri' : ''}" data-vt="${r.id}" data-v="${k}">${esc(tr(t))}</button>`).join('')}</div>` : ''}</div>`; }).join('')}</div>` : ''}
    ${evs.length ? `<div class="card" style="margin-bottom:14px"><h2>${esc(tr('تقييم المجلس'))}</h2>${evs.map(e => `<div class="row" style="justify-content:space-between;padding:6px 0"><span>${esc(bn(e.body_id))} · <span class="num">${e.year}</span></span>
      ${myEv.some(a => a.evaluation_id === e.id) ? `<span class="badge ok">${esc(tr('قُدّم'))}</span>` : `<button type="button" class="btn sm pri" data-evm="${e.id}">${esc(tr('تقديم التقييم'))}</button>`}</div>`).join('')}</div>` : ''}
    <div id="bmin"></div><div class="card" style="margin-bottom:14px"><h2>${esc(tr('الاجتماعات'))}</h2>${ms.map(m => `<div style="border-bottom:1px solid var(--line);padding:8px 0"><b>${esc(bn(m.body_id))}</b> · <span class="num">${esc(atLocal(m.at).replace('T', ' '))}</span> <span class="badge ${m.status === 'planned' ? 'wait' : 'ok'}">${esc(tr(GM_ST[m.status]))}</span>${m.place ? ' · ' + esc(uN(m.place)) : ''}
      ${m.agenda ? `<div class="small" style="white-space:pre-wrap" data-nt>${esc(m.agenda)}</div>` : ''}${m.items.length ? `<ol class="small" style="margin:4px 0">${m.items.map(i => `<li>${esc(uT(i.title))}</li>`).join('')}</ol>` : ''}${memberDocs(m.docs, m)}
      ${vers.filter(v => v.meeting_id === m.id).slice(0, 1).map(v => `<div style="margin-top:4px"><button type="button" class="btn sm" data-mvv="${v.id}">${esc(tr('المحضر المعتمد'))}</button></div>`).join('')}</div>`).join('') || `<p class="muted small">${esc(tr('لا توجد اجتماعات'))}</p>`}
      ${upcoming.length ? '' : ''}</div>
    <div class="card" style="margin-bottom:14px"><h2>${esc(tr('القرارات'))}</h2>${tbl([{ t: 'القرار', h: r => `<span class="num">${esc(r.no)}</span> ${esc(uT(r.text))}<div class="small muted">${esc(bn(r.body_id))}</div>` },
      { t: 'التصويت', h: r => r.vote_status === 'closed' ? `<span class="numt">${esc(tr('موافق'))} ${r.votes_for || 0} · ${esc(tr('معارض'))} ${r.votes_against || 0} · ${esc(tr('ممتنع'))} ${r.votes_abstain || 0}</span>` : r.vote_status === 'open' ? esc(tr('مفتوح')) : '—' },
      { t: 'التنفيذ', h: grBadge }], rs, { empty: 'لا توجد قرارات' })}</div>
    <div class="card"><h2>${esc(tr('إفصاح تعارض المصالح'))} <span class="num">${y}</span></h2>${mine.filter(m => !['secretary', 'observer'].includes(m.role)).map(m => { const d = ds.find(x => x.member_id === m.id);
      return `<div style="border-bottom:1px solid var(--line);padding:6px 0">${esc(bn(m.body_id))}: ${d ? `<span class="badge ok">${esc(tr('قُدّم'))}</span> <span class="small muted num">${esc(saT(d.signed_at).slice(0, 10))}</span>` : `<span class="badge bad">${esc(tr('لم يُقدّم'))}</span>`}
        <button type="button" class="btn sm" data-dsc="${m.id}">${esc(tr(d ? 'تحديث' : 'تقديم الإفصاح'))}</button></div>`; }).join('') || `<p class="muted small">${esc(tr('لا يطلب منك إفصاح'))}</p>`}</div>`;
  boardMinutesCard($('#bmin', page));   // 0287
  const brBox = document.createElement('div'); $('#bmin', page).after(brBox);   // 0304: the periodic reports the owner sends this body
  $$('[data-vt]', page).forEach(b => b.onclick = () => voteAsk(b.dataset.v, async n => { try { await db.rpc('gov_vote_cast', { p_res: b.dataset.vt, p_vote: b.dataset.v, p_note: n }); toast(tr('سُجّل صوتك')); route(); } catch (e) { if (n) throw e; toast(e.message); } }));
  memberDocsBind(page, ms, id => fileBytes('gov_docs', id), (d, b, s) => db.rpc('gov_doc_note', { p_doc: d, p_body: b, p_shared: s }), mine[0].name, m => bn(m.body_id), route);
  $$('[data-mvv]', page).forEach(b => b.onclick = () => minutesVersion(b.dataset.mvv));
  { const iv = document.createElement('div'); $('.head', page).after(iv); boardInvites(iv); }
  $$('[data-evm]', page).forEach(b => b.onclick = () => { const e = evs.find(x => x.id === b.dataset.evm); govEvalForm(e, async (sc, c) => { await db.rpc('gov_eval_answer', { p_eval: e.id, p_scores: sc, p_comment: c }); route(); }); });
  $$('[data-dsc]', page).forEach(b => b.onclick = () => { const d = ds.find(x => x.member_id === b.dataset.dsc);
    dlg(tr('إفصاح تعارض المصالح') + ' ' + y, `<div class="fg"><label class="row" style="gap:8px"><input type="radio" name="c" value="no" style="width:auto" ${d && !d.has_conflict ? 'checked' : ''}> ${esc(tr('أقر بعدم وجود أي مصلحة تتعارض مع عضويتي'))}</label>
      <label class="row" style="gap:8px"><input type="radio" name="c" value="yes" style="width:auto" ${d && d.has_conflict ? 'checked' : ''}> ${esc(tr('توجد مصلحة أفصح عنها'))}</label>
      ${field('تفاصيل التعارض', `<textarea name="det" rows="3" maxlength="4000">${esc(d ? d.details || '' : '')}</textarea>`, 'wide')}
      ${field('الأطراف ذات العلاقة (شركات أو أقارب يتعاملون مع المنشأة)', `<textarea name="rel" rows="2" maxlength="4000">${esc(d ? d.related_parties || '' : '')}</textarea>`, 'wide')}</div>`,
      async () => { const F = $('#mform'), yes = coiPick(F);
        await db.rpc('gov_disclose', { p_member: b.dataset.dsc, p_year: y, p_conflict: yes, p_details: F.det.value, p_related: F.rel.value }); toast(tr('سُجّل الإفصاح')); route(); }, { ok: tr('توقيع وإرسال'), wide: true }); });
  const lists = await Promise.all(mine.map(m => db.rpc('board_reports', { p_body: m.body_id }).then(l => l.map(x => Object.assign(x, { body: m.body_id }))).catch(() => [])));   // last: the buttons above must work before the reports arrive
  boardReportsCard(brBox, [].concat(...lists), id => { const x = [].concat(...lists).find(z => z.id === id); return db.rpc('board_reports', { p_body: x.body, p_id: id }); }, bn);
};

/* ---------- 0237: board evaluation form (portal with a login, or the private link) ---------- */
// 0371: a declaration and an evaluation start empty: one press used to sign «no conflict» and to mark 3 for every question
const coiPick = F => { const x = F.querySelector('input[name=c]:checked'); if (!x) throw new Error(tr('اختر: لا توجد مصلحة، أو توجد مصلحة تفصح عنها')); return x.value === 'yes'; };
function govEvalForm(e, save) {
  dlg(tr('تقييم المجلس') + ' ' + e.year, `<p class="muted small" style="margin-top:0">${esc(tr('من 1 (ضعيف) إلى 5 (ممتاز). النتائج تُعرض مجمّعة دون اسمك.'))}</p>
    ${e.questions.map((q, i) => `<div style="border-bottom:1px solid var(--line);padding:6px 0"><div class="small"><b class="num">${i + 1}.</b> ${esc(q)}</div><div class="row" style="gap:10px;margin-top:4px">${[1, 2, 3, 4, 5].map(n => `<label class="small"><input type="radio" name="q${i}" value="${n}" style="width:auto"> ${n}</label>`).join('')}</div></div>`).join('')}
    <div class="fg">${field('ملاحظاتك (اختياري)', `<textarea name="c" rows="3" maxlength="2000"></textarea>`, 'wide')}</div>`,
    async () => { const F = $('#mform'), sc = e.questions.map((q, i) => +((F.querySelector(`input[name=q${i}]:checked`) || {}).value || 0)), miss = sc.map((x, i) => x ? 0 : i + 1).filter(Boolean); if (miss.length) throw new Error(tr('أجب عن كل الأسئلة. الباقي') + ': ' + miss.join('، ')); await save(sc, F.c.value); toast(tr('شكرا، سُجّل تقييمك')); }, { ok: tr('إرسال'), wide: true });
}

/* ---------- 0237: the private-link portal of an external member (no login) ---------- */
const gpToken = () => (location.hash.match(/^#\/gp\/([0-9a-f]{64})/) || [])[1] || null;
async function gpPublicView(token) {
  token = String(token || '').slice(0, 64);   // 0338: the session key after the one-time code travels apart (gpTk)
  const tk = () => gpTk(token);
  document.title = tr('بوابة المجلس') + ' · ' + tr('وعد');
  $('#app').innerHTML = `<div class="portal"><div class="muted">${esc(tr('جاري التحميل…'))}</div></div>`;
  let o = null, err = ''; try { o = await db.rpc('gov_portal_view', { p_token: token }); } catch (e) { err = e.message; }
  const box = $('.portal'), again = () => gpPublicView(token);
  if (!o) { box.innerHTML = `<div class="card"><h2>${esc(tr('الرابط غير صالح'))}</h2><p class="muted">${esc(err)}</p></div>`; return; }
  const voter = !['secretary', 'observer'].includes(o.role), st = await db.rpc('gov_link_otp_state', { p_token: tk() }).catch(() => ({})), needOtp = !!(st.need && !st.ok);
  box.innerHTML = `<div class="phead"><div><h1>${esc(o.company)}</h1><div class="small muted">${esc(tr('بوابة المجلس'))} · <b>${esc(uT(o.body))}</b> · ${esc(o.member)} (${esc(tr(GM_ROLE[o.role]))})</div></div><button class="btn sm" id="plg">${LANG === 'en' ? 'العربية' : 'English'}</button></div>
    ${o.votes.length ? `<div class="card"><h2>${esc(tr('قرارات بانتظار تصويتك'))}</h2>${o.votes.map(r => `<div style="border-bottom:1px solid var(--line);padding:8px 0"><div><span class="num">${esc(r.no)}</span> <b>${esc(uT(r.text))}</b></div>
      <div class="small muted">${esc(tr('يُغلق'))} <span class="num">${esc(saT(r.ends))}</span>${r.mine ? ' · ' + esc(tr('صوتك')) + ': <b>' + esc(tr(GV_V[r.mine])) + '</b>' : ''}</div>
      ${voter ? `<div class="row" style="gap:6px;margin-top:6px">${Object.entries(GV_V).map(([k, t]) => `<button type="button" class="btn sm ${r.mine === k ? 'pri' : ''}" data-vt="${r.id}" data-v="${k}">${esc(tr(t))}</button>`).join('')}</div>` : ''}</div>`).join('')}</div>` : ''}
    ${o.evaluations.length && voter ? `<div class="card"><h2>${esc(tr('تقييم المجلس'))}</h2>${o.evaluations.map(e => `<div class="row" style="justify-content:space-between;padding:6px 0"><span>${esc(tr('التقييم السنوي'))} <span class="num">${e.year}</span></span>
      ${e.done ? `<span class="badge ok">${esc(tr('قُدّم'))}</span>` : `<button type="button" class="btn sm pri" data-ev="${e.id}">${esc(tr('تقديم التقييم'))}</button>`}</div>`).join('')}</div>` : ''}
    <div class="card"><h2>${esc(tr('الاجتماعات'))}</h2>${o.meetings.map(m => `<div style="border-bottom:1px solid var(--line);padding:8px 0"><span class="num">${esc(atLocal(m.at).replace('T', ' '))}</span> <span class="badge ${m.status === 'planned' ? 'wait' : 'ok'}">${esc(tr(GM_ST[m.status]))}</span>${m.place ? ' · ' + esc(uN(m.place)) : ''}
      ${m.invite && m.status === 'planned' ? `<div class="row" style="gap:6px;margin:4px 0">${m.invite.rsvp ? bdg(GRSVP[m.invite.rsvp], 'ok') : ''}${Object.entries(GRSVP).map(([k, t]) => `<button type="button" class="btn sm" data-prv="${m.invite.id}" data-k="${k}">${esc(tr(t))}</button>`).join('')}</div>` : ''}
      ${m.agenda ? `<div class="small" style="white-space:pre-wrap" data-nt>${esc(m.agenda)}</div>` : ''}${(m.items || []).length ? `<ol class="small" style="margin:4px 0">${m.items.map(i => `<li>${esc(uT(i.title))}</li>`).join('')}</ol>` : ''}${memberDocs(m.docs, m)}
      ${m.approved ? `<details class="small"><summary>${esc(tr('المحضر المعتمد'))}</summary>${minutesHtml(m.approved)}</details>` : ''}</div>`).join('') || `<p class="muted small">${esc(tr('لا توجد اجتماعات'))}</p>`}</div>
    ${voter ? `<div class="card"><h2>${esc(tr('إفصاح تعارض المصالح'))} <span class="num">${o.year}</span></h2>${o.disclosed ? `<span class="badge ok">${esc(tr('قُدّم'))}</span> ` : `<span class="badge bad">${esc(tr('لم يُقدّم'))}</span> `}<button type="button" class="btn sm" id="gpd">${esc(tr(o.disclosed ? 'تحديث' : 'تقديم الإفصاح'))}</button></div>` : ''}
    <p class="small muted" style="text-align:center">${esc(tr('رابطك خاص بك، لا تشاركه مع أحد.'))} · ${esc(tr('نظام وعد'))}</p>`;
  $('#plg').onclick = () => { setLang(LANG === 'en' ? 'ar' : 'en'); again(); };
  gpOtpBar(box, token, st, again);   // 0338: a one-time code by e-mail before voting, signing, documents, evaluation and disclosure
  gpMinutes(tk(), o, box);   // 0287: minutes waiting for this member
  const brBox = document.createElement('div'); box.querySelector('.phead').after(brBox);   // 0304: the periodic reports sent to this body
  db.rpc('gov_portal_reports', { p_token: token }).then(l => boardReportsCard(brBox, l || [], id => db.rpc('gov_portal_reports', { p_token: token, p_id: id }))).catch(() => {});
  $$('[data-vt]', box).forEach(b => b.onclick = () => voteAsk(b.dataset.v, async n => { try { await db.rpc('gov_portal_vote', { p_token: tk(), p_res: b.dataset.vt, p_vote: b.dataset.v, p_note: n }); toast(tr('سُجّل صوتك')); again(); } catch (e) { if (n) throw e; toast(e.message); } }));
  memberDocsBind(box, o.meetings, id => gpBytes(tk(), id), (d, b, s) => db.rpc('gov_portal_note', { p_token: tk(), p_doc: d, p_body: b, p_shared: s }), o.member, () => o.body, again);
  $$('[data-prv]', box).forEach(b => b.onclick = () => busy(b, async () => { try { await db.rpc('gov_portal_rsvp', { p_token: token, p_invite: b.dataset.prv, p_rsvp: b.dataset.k }); toast(tr('تم الحفظ')); again(); } catch (e) { toast(e.message); } }));
  $$('[data-ev]', box).forEach(b => b.onclick = () => { const e = o.evaluations.find(x => x.id === b.dataset.ev);
    govEvalForm(e, async (sc, c) => { await db.rpc('gov_portal_eval', { p_token: tk(), p_eval: e.id, p_scores: sc, p_comment: c }); again(); }); });
  if ($('#gpd', box)) $('#gpd', box).onclick = () => dlg(tr('إفصاح تعارض المصالح') + ' ' + o.year, `<div class="fg"><label class="row" style="gap:8px"><input type="radio" name="c" value="no" style="width:auto"> ${esc(tr('أقر بعدم وجود أي مصلحة تتعارض مع عضويتي'))}</label>
      <label class="row" style="gap:8px"><input type="radio" name="c" value="yes" style="width:auto"> ${esc(tr('توجد مصلحة أفصح عنها'))}</label>
      ${field('تفاصيل التعارض', `<textarea name="det" rows="3" maxlength="4000"></textarea>`, 'wide')}${field('الأطراف ذات العلاقة (شركات أو أقارب يتعاملون مع المنشأة)', `<textarea name="rel" rows="2" maxlength="4000"></textarea>`, 'wide')}</div>`,
    async () => { const F = $('#mform'); await db.rpc('gov_portal_disclose', { p_token: tk(), p_conflict: coiPick(F), p_details: F.det.value, p_related: F.rel.value }); toast(tr('سُجّل الإفصاح')); again(); }, { ok: tr('توقيع وإرسال'), wide: true });
  if (needOtp) box.addEventListener('click', ev => {   // an action before the code: ask for it first (the database refuses anyway)
    if (!ev.target.closest('[data-vt],[data-mdo],[data-mpk],[data-mdn],[data-ev],#gpd,[data-gpma]')) return;
    ev.preventDefault(); ev.stopPropagation(); gpOtpDlg(token, st, again); }, true);
}

/* ----- 0304: the management reports a board receives (a copy of each periodic report as it was sent, report_snapshots) ----- */
const BR_K = [['month', 'التقرير الشهري'], ['quarter', 'التقرير الربعي'], ['half', 'التقرير النصف سنوي'], ['year', 'التقرير السنوي']];
function boardReportsCard(box, list, load, bodyName) {
  if (!list.length) { box.innerHTML = ''; return; }
  box.innerHTML = `<div class="card" style="margin-bottom:14px"><h2>${esc(tr('تقارير الإدارة الدورية'))}</h2>${list.map(x => `<div class="row" style="justify-content:space-between;border-bottom:1px solid var(--line);padding:6px 0;gap:8px">
      <span>${esc(tr((BR_K.find(k => k[0] === x.kind) || [, x.kind])[1]))} · <span class="num">${esc(x.from)} → ${esc(x.to)}</span>${bodyName && x.body ? ` <span class="small muted">${esc(bodyName(x.body))}</span>` : ''}</span>
      <button type="button" class="btn sm" data-brv="${x.id}">${esc(tr('عرض وطباعة'))}</button></div>`).join('')}</div>`;
  $$('[data-brv]', box).forEach(b => b.onclick = () => busy(b, async () => { const r = await load(b.dataset.brv); if (!r || !r.data) return toast(tr('غير متاح'));
    const node = document.createElement('div'); node.innerHTML = boardReportHtml(r);
    const d = modal(tr((BR_K.find(k => k[0] === r.kind) || [, ''])[1]) + ' · ' + r.from + ' → ' + r.to, node.innerHTML + `<div class="row" style="margin-top:10px"><button type="button" class="btn pri" id="brp">${esc(tr('طباعة أو حفظ PDF'))}</button></div>`, { wide: true });
    $('#brp', d).onclick = () => printBlock(node, tr('تقرير الإدارة') + ' ' + r.from + ' → ' + r.to); }));
}
// the report's headline figures as one printable page (the same figures the owner's PDF carries; the board never reaches the books)
function boardReportHtml(r) {
  const d = r.data || {}, c = d.cur || {}, p = d.prev || {}, f = d.fin || {}, h = d.hr || {}, st = d.stock || {}, row = (l, v, pv) => `<tr><td>${esc(tr(l))}</td><td class="r num">${v}</td><td class="r num">${pv == null ? '' : pv}</td></tr>`;
  const pr = n0(f.rev) - n0(f.exp), pp = n0(f.rev_prev) - n0(f.exp_prev);
  const list = (t, a, k) => (a || []).length ? `<h3>${esc(tr(t))}</h3><table><tbody>${a.map(x => `<tr><td>${esc(uN(x.name) || '')}</td><td class="r num">${money(x[k || 'amount'])}</td></tr>`).join('')}</tbody></table>` : '';
  return `<div class="tw"><table><thead><tr><th>${esc(tr('المؤشر'))}</th><th class="r">${esc(tr('الفترة'))}</th><th class="r">${esc(tr('الفترة السابقة'))}</th></tr></thead><tbody>
    ${row('المبيعات', money(c.sales), money(p.sales))}${row('المحصّل', money(c.collected), money(p.collected))}${row('المدفوع', money(c.paid_out), money(p.paid_out))}
    ${d.fin ? row('الإيرادات', money(f.rev), money(f.rev_prev)) + row('المصروفات', money(f.exp), money(f.exp_prev)) + row('صافي الربح', money(pr), money(pp)) : ''}
    ${f.budget ? row('الإيرادات المخططة (الموازنة)', money(f.budget.rev)) + row('المصروفات المخططة (الموازنة)', money(f.budget.exp)) : ''}
    ${row('رصيد الصندوق والبنك', money(c.cash))}${row('متأخر على العملاء', money(c.overdue))}${d.fin ? row('مستحق على العملاء', money(f.receivable)) : ''}
    ${d.stock ? row('المشتريات', money(st.purchases), money(st.purchases_prev)) + row('قيمة المخزون', money(st.stock_value)) : ''}
    ${d.hr ? row('الموظفون', esc(String(n0(h.staff)))) + row('نسبة نطاقات (الموزونة)', h.nit_pct == null ? '—' : esc(String(h.nit_pct)) + '%') : ''}</tbody></table></div>
    ${list('أكبر العملاء', d.top_customers)}${list('المصروفات حسب البند', d.expenses)}
    <p class="small muted">${esc(tr('نسخة التقرير كما أُرسل في'))} <span class="num">${esc(r.to)}</span>. ${esc(tr('الأرقام من دفاتر المنشأة في وعد.'))}</p>`;
}
