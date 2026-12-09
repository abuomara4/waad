'use strict';
/* ===== «الشؤون القانونية» (0226): the legal team's page (#/legal: cases and hearings, powers of attorney, requests, team) and every
   member's requests (#/mylegal). Waad states no legal deadline: hearing dates, expiries and «needed by» are the user's own. ===== */
const LG_KIND = { labor: 'عمالية', commercial: 'تجارية', administrative: 'إدارية', execution: 'تنفيذ', criminal: 'جزائية', real_estate: 'عقارية', other: 'أخرى' };
const LG_ROLE = { plaintiff: 'مدعية', defendant: 'مدعى عليها', other: 'أخرى' };
const LG_ST = { open: 'منظورة', judgment: 'صدر حكم', appeal: 'استئناف', execution: 'تنفيذ', settled: 'صلح أو تسوية', closed: 'منتهية' };
const LR_KIND = { consultation: 'استشارة', contract_review: 'مراجعة عقد', notice: 'إنذار أو خطاب رسمي', dispute: 'خلاف أو مطالبة', other: 'أخرى' };
const LR_ST = { open: 'جديد', in_progress: 'قيد الدراسة', answered: 'تم الرد', closed: 'مغلق' };
const legalTeam = () => has('owner', 'admin') || !!S.legalTeam;
const lrBadge = r => `<span class="badge ${r.status === 'answered' || r.status === 'closed' ? 'ok' : r.needed_by && r.needed_by < today() ? 'bad' : 'wait'}">${esc(tr(LR_ST[r.status]))}</span>`;
const dtl = v => v ? String(v).slice(0, 16).replace('T', ' ') : '—';

function legalRequestForm() {
  dlg(tr('طلب قانوني'), `<div class="fg">${field('الموضوع', inp('subject', '', 'maxlength="200" required'), 'wide')}
    ${field('النوع', `<select name="kind">${Object.entries(LR_KIND).map(([k, v]) => opt(k, tr(v), 'consultation')).join('')}</select>`)}${field('مطلوب قبل', `<input type="date" name="need">`)}
    ${field('التفاصيل', `<textarea name="body" rows="5" maxlength="4000" placeholder="${esc(tr('اكتب الوقائع والسؤال، واذكر رقم العقد أو المستند إن وجد'))}"></textarea>`, 'wide')}</div>`,
    async f => { await db.rpc('legal_request_open', { p_company: S.cid, p_kind: f.kind, p_subject: f.subject, p_body: f.body, p_needed_by: blank(f.need) }); toast(tr('وصل طلبك إلى الشؤون القانونية')); }, { ok: tr('إرسال') });
}
function legalRequestView(r) {
  const team = legalTeam();
  const d = modal(r.no + ' · ' + r.subject, `<p class="small muted" style="margin-top:0">${esc(r.requester_name || '')} · ${esc(tr(LR_KIND[r.kind]))} · ${lrBadge(r)}${r.needed_by ? ' · ' + esc(tr('مطلوب قبل')) + ' <span class="num">' + esc(r.needed_by) + '</span>' : ''}</p>
    ${r.body ? `<p style="white-space:pre-wrap">${esc(r.body)}</p>` : ''}${r.answer ? `<div class="note ok"><b>${esc(tr('الرد'))}${r.assignee_name ? ' (' + esc(r.assignee_name) + ')' : ''}:</b><div style="white-space:pre-wrap">${esc(r.answer)}</div></div>` : ''}
    ${team ? `<div class="fg">${field('الحالة', `<select id="lrs">${Object.entries(LR_ST).map(([k, v]) => opt(k, tr(v), r.status === 'open' ? 'answered' : r.status)).join('')}</select>`)}${field('الرد', `<textarea id="lra" rows="5" maxlength="6000">${esc(r.answer || '')}</textarea>`, 'wide')}</div>` : ''}`, {
    ok: team ? tr('حفظ') : tr('إغلاق الطلب'), wide: true, onOk: async (f, dd) => {
      if (team) await db.rpc('legal_request_answer', { p_id: r.id, p_status: $('#lrs', dd).value, p_answer: blank($('#lra', dd).value.trim()) });
      else if (r.status !== 'closed') await db.rpc('legal_request_answer', { p_id: r.id, p_status: 'closed' });
      route(); } });
  return d;
}

/* ---------- every member: my legal requests ---------- */
VIEWS['#/mylegal'] = async page => {
  const rs = await db.get('legal_requests', { company_id: 'eq.' + S.cid, requester: 'eq.' + S.session.user.id, order: 'created_at.desc' }).catch(() => []);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('طلباتي القانونية'))}</h1><div class="muted">${esc(tr('اطلب استشارة أو مراجعة عقد أو خطابا رسميا من الشؤون القانونية.'))}</div></div><button class="btn pri" id="lrnew">${esc(tr('طلب قانوني'))}</button></div>
    <div class="card">${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.no)}</span>` }, { t: 'الموضوع', h: r => esc(r.subject) + `<div class="small muted">${esc(tr(LR_KIND[r.kind]))}</div>` },
      { t: 'الحالة', h: lrBadge }, { t: 'التاريخ', h: r => `<span class="num">${esc(String(r.created_at).slice(0, 10))}</span>` }], rs, { onRow: true, empty: 'لا توجد طلبات' })}</div>`;
  $('#lrnew', page).onclick = legalRequestForm; bindRows(page, rs, legalRequestView);
};

/* ---------- the legal team ---------- */
VIEWS['#/legal'] = async (page, arg, q) => {
  if (!legalTeam()) { page.innerHTML = `<div class="note">${esc(tr('هذه الصفحة للشؤون القانونية.'))} <a href="#/mylegal">${esc(tr('طلباتي القانونية'))}</a></div>`; return; }
  const tab = (q && q.get && q.get('t')) || 'cases';
  const [al, em] = await Promise.all([db.rpc('legal_alerts', { p_company: S.cid }), employeesMap()]);
  const TABS = [['cases', 'القضايا والجلسات'], ['poas', 'الوكالات'], ['requests', 'الطلبات القانونية'], ['team', 'الفريق القانوني']];
  const alerts = [].concat(al.hearings.map(h => `${esc(tr('جلسة'))} <span class="num">${esc(dtl(h.at))}</span>: <b>${esc(h.title)}</b> <span class="num">${esc(h.no)}</span>${h.place ? ' · ' + esc(h.place) : ''}`),
    al.poa_expiring.map(p => `${esc(tr('وكالة تنتهي'))} <span class="num">${esc(p.expires_on)}</span>: <b>${esc(p.agent)}</b>`));
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('الشؤون القانونية'))}</h1><div class="muted">${esc(tr('القضايا وجلساتها، والوكالات، والطلبات القانونية من الموظفين. كل المواعيد يدخلها الفريق القانوني.'))}</div></div>
      <a class="btn" href="#/mylegal">${esc(tr('طلباتي القانونية'))}</a></div>
    <div class="grid" style="margin-bottom:14px">${[['قضايا منظورة', al.cases_open], ['المطالبات على المنشأة', money(al.exposure)], ['طلبات مفتوحة', al.requests_open], ['طلبات تجاوزت موعدها', al.requests_late]]
      .map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num">${v}</div></div>`).join('')}</div>
    ${alerts.length ? `<div class="card" style="margin-bottom:14px"><h2>${esc(tr('خلال الأسبوعين القادمين'))}</h2>${alerts.map(a => `<div class="small" style="padding:4px 0">• ${a}</div>`).join('')}</div>` : ''}
    <nav class="tabs ctabs" style="margin-bottom:12px;flex-wrap:wrap">${TABS.map(([k, t]) => `<a href="#/legal?t=${k}" class="${k === tab ? 'on' : ''}">${esc(tr(t))}</a>`).join('')}</nav><div id="lgbody"></div>`;
  const box = $('#lgbody', page);

  if (tab === 'cases') {
    const [cs, hs] = await Promise.all([db.get('legal_cases', { company_id: 'eq.' + S.cid, order: 'created_at.desc' }), db.get('legal_hearings', { company_id: 'eq.' + S.cid, order: 'at' })]);
    const next = c => hs.find(h => h.case_id === c.id && new Date(h.at) >= new Date(Date.now() - 864e5));
    const form = c => dlg(c ? c.no + ' · ' + c.title : tr('قضية جديدة'), `<div class="fg">${field('عنوان القضية', inp('title', c ? c.title : '', 'maxlength="200" required'), 'wide')}
        ${field('النوع', `<select name="kind">${Object.entries(LG_KIND).map(([k, v]) => opt(k, tr(v), c ? c.kind : 'commercial')).join('')}</select>`)}${field('صفة المنشأة', `<select name="role">${Object.entries(LG_ROLE).map(([k, v]) => opt(k, tr(v), c ? c.our_role : 'defendant')).join('')}</select>`)}
        ${field('الطرف الآخر', inp('opp', c ? c.opponent || '' : '', 'maxlength="200"'))}${field('الموظف (للقضايا العمالية)', `<select name="emp"><option value="">—</option>${Object.values(em).map(e => opt(e.id, e.full_name + ' (' + e.emp_no + ')', c ? c.employee_id : '')).join('')}</select>`)}
        ${field('المحكمة أو الجهة', inp('court', c ? c.court || '' : '', 'maxlength="200"'))}${field('رقم القضية', inp('cno', c ? c.case_no || '' : '', 'maxlength="80" dir="ltr"'))}
        ${field('تاريخ القيد', `<input type="date" name="filed" value="${esc(c ? c.filed_on || '' : '')}">`)}${field('مبلغ المطالبة', inp('claim', c ? c.claim_amount || '' : '', 'type="number" min="0" step="0.01"'))}
        ${field('المحامي', inp('law', c ? c.lawyer || '' : '', 'maxlength="150"'))}${field('الأتعاب', inp('fees', c ? c.fees || '' : '', 'type="number" min="0" step="0.01"'))}
        ${field('الحالة', `<select name="st">${Object.entries(LG_ST).map(([k, v]) => opt(k, tr(v), c ? c.status : 'open')).join('')}</select>`)}${field('المبلغ المحكوم به', inp('jud', c ? c.judgment_amount || '' : '', 'type="number" min="0" step="0.01"'))}
        ${field('النتيجة', `<textarea name="out" rows="2" maxlength="2000">${esc(c ? c.outcome || '' : '')}</textarea>`, 'wide')}${field('ملاحظات', `<textarea name="notes" rows="3" maxlength="4000">${esc(c ? c.notes || '' : '')}</textarea>`, 'wide')}
        ${c ? `<div class="wide"><h3>${esc(tr('الجلسات'))}</h3>${hs.filter(h => h.case_id === c.id).map(h => `<div class="small" style="border-bottom:1px solid var(--line);padding:6px 0"><b class="num">${esc(dtl(h.at))}</b> ${esc(h.place || '')}${h.attendee ? ' · ' + esc(h.attendee) : ''}${h.result ? `<div>${esc(tr('النتيجة'))}: ${esc(h.result)}</div>` : ''}</div>`).join('') || `<p class="muted small">${esc(tr('لا توجد جلسات'))}</p>`}
          <div class="row" style="gap:6px;margin-top:8px;flex-wrap:wrap"><input type="datetime-local" name="hat" style="width:auto"><input name="hpl" placeholder="${esc(tr('المكان أو الدائرة'))}" maxlength="200" style="width:auto"><input name="hwho" placeholder="${esc(tr('من يحضر'))}" maxlength="150" style="width:auto"></div>
          <p class="muted small">${esc(tr('لإضافة جلسة اكتب موعدها ثم احفظ.'))}</p></div>` : ''}</div>`,
      async f => { const row = { title: f.title.trim(), kind: f.kind, our_role: f.role, opponent: blank(f.opp), employee_id: blank(f.emp), court: blank(f.court), case_no: blank(f.cno), filed_on: blank(f.filed), claim_amount: blank(f.claim),
          lawyer: blank(f.law), fees: blank(f.fees), status: f.st, judgment_amount: blank(f.jud), outcome: blank(f.out), notes: blank(f.notes), closed_on: ['settled', 'closed'].includes(f.st) ? (c && c.closed_on) || today() : null };
        if (!c) { await db.ins('legal_cases', Object.assign(row, { company_id: S.cid })); return; }
        await db.upd('legal_cases', { id: 'eq.' + c.id }, row);
        if (f.hat) await db.ins('legal_hearings', { case_id: c.id, company_id: S.cid, at: new Date(f.hat).toISOString(), place: blank(f.hpl), attendee: blank(f.hwho) }); }, { wide: true });
    box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('القضايا'))} <span class="badge num">${cs.length}</span></h2><button class="btn pri" id="lgcn">${esc(tr('+ قضية'))}</button></div>
      ${tbl([{ t: 'القضية', h: c => `<span class="num">${esc(c.no)}</span> <b>${esc(c.title)}</b><div class="small muted">${esc(tr(LG_KIND[c.kind]))} · ${esc(tr(LG_ROLE[c.our_role]))}${c.opponent ? ' · ' + esc(c.opponent) : ''}</div>` },
        { t: 'المحكمة', h: c => esc(c.court || '—') + (c.case_no ? `<div class="small muted num" dir="ltr">${esc(c.case_no)}</div>` : '') },
        { t: 'المطالبة', r: 1, h: c => c.claim_amount ? money(c.claim_amount) : '—' }, { t: 'الجلسة القادمة', h: c => { const h = next(c); return h ? `<span class="num">${esc(dtl(h.at))}</span>` : '—'; } },
        { t: 'الحالة', h: c => `<span class="badge ${['settled', 'closed'].includes(c.status) ? '' : 'wait'}">${esc(tr(LG_ST[c.status]))}</span>` }], cs, { onRow: true, empty: 'لا توجد قضايا مسجلة' })}</div>`;
    $('#lgcn', box).onclick = () => form(null); bindRows(box, cs, form);
  }

  if (tab === 'poas') {
    const ps = await db.get('legal_poas', { company_id: 'eq.' + S.cid, order: 'expires_on.nullslast' });
    const form = p => dlg(p ? p.agent : tr('وكالة جديدة'), `<div class="fg">${field('الوكيل', inp('agent', p ? p.agent : '', 'maxlength="150" required'))}${field('رقم هوية الوكيل', inp('aid', p ? p.agent_id_no || '' : '', 'maxlength="30" dir="ltr"'))}
        ${field('رقم الوكالة', inp('no', p ? p.no || '' : '', 'maxlength="80" dir="ltr"'))}${field('تاريخ الإصدار', `<input type="date" name="iss" value="${esc(p ? p.issued_on || '' : '')}">`)}
        ${field('تاريخ الانتهاء', `<input type="date" name="exp" value="${esc(p ? p.expires_on || '' : '')}">`)}${field('الحالة', `<select name="st">${opt('active', tr('سارية'), p ? p.status : 'active')}${opt('revoked', tr('ملغاة'), p ? p.status : '')}${opt('expired', tr('منتهية'), p ? p.status : '')}</select>`)}
        ${field('نطاق الوكالة', `<textarea name="scope" rows="3" maxlength="2000" required>${esc(p ? p.scope : '')}</textarea>`, 'wide')}${field('ملاحظات', inp('notes', p ? p.notes || '' : '', 'maxlength="1000"'), 'wide')}</div>`,
      async f => { const row = { agent: f.agent.trim(), agent_id_no: blank(f.aid), no: blank(f.no), issued_on: blank(f.iss), expires_on: blank(f.exp), status: f.st, revoked_on: f.st === 'revoked' ? (p && p.revoked_on) || today() : null, scope: f.scope.trim(), notes: blank(f.notes) };
        if (p) await db.upd('legal_poas', { id: 'eq.' + p.id }, row); else await db.ins('legal_poas', Object.assign(row, { company_id: S.cid })); }, { wide: true });
    box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('الوكالات'))}</h2><button class="btn pri" id="lgpn">${esc(tr('+ وكالة'))}</button></div>
      ${tbl([{ t: 'الوكيل', h: p => `<b>${esc(p.agent)}</b><div class="small muted">${esc(String(p.scope).slice(0, 80))}</div>` }, { t: 'الرقم', h: p => `<span class="num" dir="ltr">${esc(p.no || '—')}</span>` },
        { t: 'تنتهي', h: p => fdate(p.expires_on) + (p.status === 'active' && p.expires_on && p.expires_on <= addDays(today(), 30) ? ` <span class="badge ${p.expires_on < today() ? 'bad' : 'wait'}">${esc(tr(p.expires_on < today() ? 'منتهية' : 'قريبا'))}</span>` : '') },
        { t: 'الحالة', h: p => `<span class="badge ${p.status === 'active' ? 'ok' : ''}">${esc(tr({ active: 'سارية', revoked: 'ملغاة', expired: 'منتهية' }[p.status]))}</span>` }], ps, { onRow: true, empty: 'لا توجد وكالات مسجلة' })}</div>`;
    $('#lgpn', box).onclick = () => form(null); bindRows(box, ps, form);
  }

  if (tab === 'requests') {
    const rs = await db.get('legal_requests', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 500 });
    box.innerHTML = `<div class="card">${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.no)}</span>` }, { t: 'الموضوع', h: r => esc(r.subject) + `<div class="small muted">${esc(r.requester_name || '')} · ${esc(tr(LR_KIND[r.kind]))}</div>` },
      { t: 'مطلوب قبل', h: r => fdate(r.needed_by) }, { t: 'الحالة', h: lrBadge }], rs, { onRow: true, empty: 'لا توجد طلبات' })}</div>`;
    bindRows(box, rs, legalRequestView);
  }

  if (tab === 'team') {
    const [mem, team] = await Promise.all([db.get('members', { company_id: 'eq.' + S.cid, select: 'user_id,employee_id,role' }), db.get('legal_team', { company_id: 'eq.' + S.cid })]);
    const can = has('owner', 'admin');
    box.innerHTML = `<div class="card"><h2>${esc(tr('الفريق القانوني'))}</h2><p class="muted small" style="margin-top:0">${esc(tr('المالك ومدير النظام يرون كل شيء. أضف المستشار القانوني ومن يتابع القضايا.'))}</p>
      ${tbl([{ t: 'المستخدم', h: m => esc(m.employee_id && em[m.employee_id] ? em[m.employee_id].full_name : m.user_id.slice(0, 8)) + ` <span class="badge">${esc(tr(ROLES[m.role] || m.role))}</span>` },
        { t: 'في الفريق القانوني', h: m => ['owner', 'admin'].includes(m.role) ? `<span class="muted small">${esc(tr('دائما'))}</span>` : `<input type="checkbox" data-lgt="${m.user_id}" ${team.some(t => t.user_id === m.user_id) ? 'checked' : ''} ${can ? '' : 'disabled'} aria-label="${esc(tr('في الفريق القانوني'))}">` }], mem)}</div>`;
    $$('[data-lgt]', box).forEach(c => c.onchange = async () => { try { await db.rpc('legal_team_set', { p_company: S.cid, p_user: c.dataset.lgt, p_on: c.checked }); toast(tr('تم الحفظ')); } catch (e) { c.checked = !c.checked; toast(e.message); } });
  }
};
