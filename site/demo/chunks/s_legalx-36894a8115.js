void 's';
const LG_ROLE = { plaintiff: 'مدعية', defendant: 'مدعى عليها', other: 'أخرى' };
const LG_ST = { open: 'منظورة', judgment: 'صدر حكم', appeal: 'استئناف', execution: 'تنفيذ', settled: 'صلح أو تسوية', closed: 'منتهية' };
const LR_ST = { open: 'جديد', in_progress: 'قيد الدراسة', answered: 'تم الرد', closed: 'مغلق' };
const lrBadge = r => `<span class="badge ${r.status === 'answered' || r.status === 'closed' ? 'ok' : r.needed_by && r.needed_by < today() ? 'bad' : 'wait'}">${esc(tr(LR_ST[r.status]))}</span>`;
const dtl = v => v ? saT(v) : '—';
function legalRequestForm() {
dlg(tr('طلب قانوني'), `<div class="fg">${field('الموضوع', inp('subject', '', 'maxlength="200" required'), 'wide')}
    ${field('النوع', `<select name="kind">${Object.entries(LR_KIND).map(([k, v]) => opt(k, tr(v), 'consultation')).join('')}</select>`)}${field('مطلوب قبل', `<input type="date" name="need">`)}
    ${field('التفاصيل', `<textarea name="body" rows="5" maxlength="4000" placeholder="${esc(tr('اكتب الوقائع والسؤال، واذكر رقم العقد أو المستند إن وجد'))}"></textarea>`, 'wide')}</div>`,
async f => { await db.rpc('legal_request_open', { p_company: S.cid, p_kind: f.kind, p_subject: f.subject, p_body: f.body, p_needed_by: blank(f.need) }); toast(tr('وصل طلبك إلى الشؤون القانونية')); }, { ok: tr('إرسال') });
}
function legalRequestView(r) {
const team = legalTeam();
const d = modal(r.no + ' · ' + uT(r.subject), `<p class="small muted" style="margin-top:0">${esc(uT(r.requester_name) || '')} · ${esc(tr(LR_KIND[r.kind]))} · ${lrBadge(r)}${r.needed_by ? ' · ' + esc(tr('مطلوب قبل')) + ' <span class="num">' + esc(r.needed_by) + '</span>' : ''}</p>
    ${r.body ? `<p style="white-space:pre-wrap">${esc(uT(r.body))}</p>` : ''}${r.answer ? `<div class="note ok"><b>${esc(tr('الرد'))}${r.assignee_name ? ' (' + esc(r.assignee_name) + ')' : ''}:</b><div style="white-space:pre-wrap">${esc(uT(r.answer))}</div></div>` : ''}
    <div id="lrfiles" style="margin-bottom:10px"></div>${team ? `<div class="fg">${field('الحالة', `<select id="lrs">${Object.entries(LR_ST).map(([k, v]) => opt(k, tr(v), r.status === 'open' ? 'answered' : r.status)).join('')}</select>`)}${field('الرد', `<textarea id="lra" rows="5" maxlength="6000">${esc(r.answer || '')}</textarea>`, 'wide')}</div>` : ''}`, {
ok: team ? tr('حفظ') : tr('إغلاق الطلب'), wide: true, onOk: async (f, dd) => {
if (team) await db.rpc('legal_request_answer', { p_id: r.id, p_status: $('#lrs', dd).value, p_answer: blank($('#lra', dd).value.trim()) });
else if (r.status !== 'closed') await db.rpc('legal_request_answer', { p_id: r.id, p_status: 'closed' });
route(); } });
legalFiles($('#lrfiles', d), 'request', r.id, { add: r.status !== 'closed', del: team });   
return d;
}
VIEWS['#/mylegal'] = async page => {
const rs = await db.get('legal_requests', { company_id: 'eq.' + S.cid, requester: 'eq.' + S.session.user.id, order: 'created_at.desc' }).catch(() => []);
page.innerHTML = `<div class="head"><div><h1>${esc(tr('طلباتي القانونية'))}</h1><div class="muted">${esc(tr('اطلب استشارة أو مراجعة عقد أو خطابا رسميا من الشؤون القانونية.'))}</div></div><button class="btn pri" id="lrnew">${esc(tr('طلب قانوني'))}</button></div>
    <div class="card">${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.no)}</span>` }, { t: 'الموضوع', h: r => esc(uT(r.subject)) + `<div class="small muted">${esc(tr(LR_KIND[r.kind]))}</div>` },
{ t: 'الحالة', h: lrBadge }, { t: 'التاريخ', h: r => `<span class="num">${esc(saT(r.created_at).slice(0, 10))}</span>` }], rs, { onRow: true, empty: 'لا توجد طلبات' })}</div>`;
$('#lrnew', page).onclick = legalRequestForm; bindRows(page, rs, legalRequestView);
await myLegalExtras(page);   
};
VIEWS['#/legal'] = async (page, arg, q) => {
if (!legalTeam()) { page.innerHTML = `<div class="note">${esc(tr('هذه الصفحة للشؤون القانونية.'))} <a href="#/mylegal">${esc(tr('طلباتي القانونية'))}</a></div>`; return; }
const dept = tierOn('riyada'), tab = dept ? ((q && q.get && q.get('t')) || 'cases') : 'firms';   
if (!dept) { page.innerHTML = `<div class="head"><div><h1>${esc(tr('مكاتب المحاماة الشريكة'))}</h1><div class="muted">${esc(tr('القضايا والوكالات والعقود والطلبات القانونية في باقة «ريادة» وما فوقها.'))}</div></div></div><div id="lgbody"></div>`; }
const [al, em] = dept ? await Promise.all([db.rpc('legal_alerts', { p_company: S.cid }), namesMap()]) : [{ hearings: [], poa_expiring: [] }, {}];
const TABS = [['cases', 'القضايا والجلسات'], ['matters', 'المسائل القانونية'], ['contracts', 'العقود'], ['clauses', 'مكتبة البنود'], ['templates', 'القوالب'], ['poas', 'الوكالات'], ['requests', 'الطلبات القانونية'],
['notices', 'الإنذارات'], ['calendar', 'تقويم الامتثال'], ['entities', 'الكيانات'], ['shares', 'المساهمون'], ['archive', 'أرشيف العقود'], ['ip', 'الملكية الفكرية'], ['holds', 'الحجز القانوني'], ['reports', 'التقارير'], ['kpis', 'مؤشرات القانونية'], ['bills', 'فواتير المحامين الخارجيين'], ['kb', 'مكتبة المعرفة القانونية'], ['firms', 'مكاتب المحاماة الشريكة'], ['team', 'الفريق القانوني']];   
const alerts = [].concat(al.hearings.map(h => `${esc(tr('جلسة'))} <span class="num">${esc(dtl(h.at))}</span>: <b>${esc(uT(h.title))}</b> <span class="num">${esc(h.no)}</span>${h.place ? ' · ' + esc(uN(h.place)) : ''}`),
al.poa_expiring.map(p => `${esc(tr('وكالة تنتهي'))} <span class="num">${esc(p.expires_on)}</span>: <b>${esc(uT(p.agent))}</b>`),
(al.obligations || []).map(o => `${esc(tr('التزام نظامي'))} <span class="num">${esc(o.due)}</span>: <b>${esc(uT(o.title))}</b>${o.late ? ` <span class="badge bad">${esc(tr('متأخر'))}</span>` : ''}`),
(al.ip_renewals || []).map(i => `${esc(tr('تجديد ملكية فكرية'))} <span class="num">${esc(i.expires_on)}</span>: <b>${esc(uT(i.title))}</b>`),
(al.notices_due || []).map(n => `${esc(tr('رد على إنذار'))} <span class="num">${esc(n.due)}</span>: <b>${esc(uT(n.subject))}</b>`),
(al.poa_bad_use || []).map(x => `<span class="badge bad">${esc(tr('وكالة ملغاة أو منتهية'))}</span> <b>${esc(uT(x.agent))}</b> ${esc(tr('في القضية'))} <span class="num">${esc(x.no)}</span>`));   
if (dept) page.innerHTML = `<div class="head"><div><h1>${esc(tr('الشؤون القانونية'))}</h1><div class="muted">${esc(tr('القضايا وجلساتها، والوكالات، والطلبات القانونية من الموظفين. كل المواعيد يدخلها الفريق القانوني.'))}</div></div>
      <a class="btn" href="#/mylegal">${esc(tr('طلباتي القانونية'))}</a></div>
    <div class="grid" style="margin-bottom:14px">${[['قضايا منظورة', al.cases_open], ['المطالبات على المنشأة', money(al.exposure)], ['طلبات مفتوحة', al.requests_open], ['طلبات تجاوزت موعدها', al.requests_late]]
.map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num">${v}</div></div>`).join('')}</div>
    ${alerts.length ? `<div class="card" style="margin-bottom:14px"><h2>${esc(tr('خلال الأسبوعين القادمين'))}</h2><div data-lf>${alerts.map(a => `<div class="small" style="padding:4px 0">• ${a}</div>`).join('')}</div></div>` : ''}
    <nav class="tabs ctabs" style="margin-bottom:12px;flex-wrap:wrap">${TABS.map(([k, t]) => `<a href="#/legal?t=${k}" class="${k === tab ? 'on' : ''}">${esc(tr(t))}</a>`).join('')}</nav><div id="lgbody"></div>`;
if (dept) { roGate(page, legalW(), 'تطلع على سجلات الشؤون القانونية دون تعديل: يكتبها من عيّنتهم في الفريق القانوني.', 'legal_team_set'); const lb = document.createElement('div'); $('.head', page).after(lb); legalOrphans(lb); }
const box = $('#lgbody', page);
if (tab === 'cases') {
const [cs, hs, fees] = await Promise.all([db.get('legal_cases', { company_id: 'eq.' + S.cid, order: 'created_at.desc' }), db.get('legal_hearings', { company_id: 'eq.' + S.cid, order: 'at' }),
db.get('legal_case_fees', { company_id: 'eq.' + S.cid, order: 'date' }).catch(() => [])]);
const us7 = await memberNames(), ppl7 = await legalPeople();
const finOk = has('owner', 'admin', 'finance', 'accountant'), LIK = { probable: 'مرجحة (أكثر احتمالا من عدمه)', possible: 'ممكنة', remote: 'مستبعدة' };
const next = c => hs.find(h => h.case_id === c.id && new Date(h.at) >= new Date(Date.now() - 864e5));
const form = c => dlg(c ? c.no + ' · ' + uT(c.title) : tr('قضية جديدة'), `<div class="fg">${field('عنوان القضية', inp('title', c ? c.title : '', 'maxlength="200" required'), 'wide')}
        ${field('النوع', `<select name="kind">${Object.entries(LG_KIND).map(([k, v]) => opt(k, tr(v), c ? c.kind : 'commercial')).join('')}</select>`)}${field('صفة المنشأة', `<select name="role">${Object.entries(LG_ROLE).map(([k, v]) => opt(k, tr(v), c ? c.our_role : 'defendant')).join('')}</select>`)}
        ${field('الطرف الآخر', inp('opp', c ? c.opponent || '' : '', 'maxlength="200"'))}${field('الموظف (للقضايا العمالية)', `<select name="emp">${none(c ? c.employee_id : '')}${Object.values(em).map(e => opt(e.id, uT(e.full_name) + ' (' + e.emp_no + ')', c ? c.employee_id : '')).join('')}</select>`)}
        ${field('المحكمة أو الجهة', inp('court', c ? c.court || '' : '', 'maxlength="200"'))}${field('رقم القضية', inp('cno', c ? c.case_no || '' : '', 'maxlength="80" dir="ltr"'))}
        ${field('تاريخ القيد', `<input type="date" name="filed" value="${esc(c ? c.filed_on || '' : '')}">`)}${field('مبلغ المطالبة', inp('claim', c ? c.claim_amount || '' : '', 'type="number" min="0" step="0.01"'))}
        ${field('المحامي', inp('law', c ? c.lawyer || '' : '', 'maxlength="150"'))}${field('المحامي المسؤول (مستخدم يُذكَّر بالجلسات)', `<select name="lu">${none(c ? c.lawyer_user || '' : '')}${us7.map(u => opt(u.user_id, uN(u.name), c ? c.lawyer_user || '' : '')).join('')}</select>`)}${field('الأتعاب', inp('fees', c ? c.fees || '' : '', 'type="number" min="0" step="0.01"'))}
        ${field('الحالة', `<select name="st">${Object.entries(LG_ST).map(([k, v]) => opt(k, tr(v), c ? c.status : 'open')).join('')}</select>`)}${field('المبلغ المحكوم به', inp('jud', c ? c.judgment_amount || '' : '', 'type="number" min="0" step="0.01"'))}
        ${field('النتيجة', `<textarea name="out" rows="2" maxlength="2000">${esc(c ? c.outcome || '' : '')}</textarea>`, 'wide')}${field('ملاحظات', `<textarea name="notes" rows="3" maxlength="4000">${esc(c ? c.notes || '' : '')}</textarea>`, 'wide')}${confBox(c)}
        ${c ? `<div class="wide"><h3>${esc(tr('الجلسات'))}</h3>${hs.filter(h => h.case_id === c.id).map(h => `<div class="small" style="border-bottom:1px solid var(--line);padding:6px 0"><b class="num">${esc(dtl(h.at))}</b> ${esc(uN(h.place) || '')}${h.attendee ? ' · ' + esc(h.attendee) : ''}${h.result ? `<div>${esc(tr('النتيجة'))}: ${esc(h.result)}</div>` : ''}</div>`).join('') || `<p class="muted small">${esc(tr('لا توجد جلسات'))}</p>`}
          <div class="row" style="gap:6px;margin-top:8px;flex-wrap:wrap"><input type="datetime-local" name="hat" style="width:auto"><input name="hpl" placeholder="${esc(tr('المكان أو الدائرة'))}" maxlength="200" style="width:auto"><input name="hwho" placeholder="${esc(tr('من يحضر'))}" maxlength="150" style="width:auto"></div>
          <p class="muted small">${esc(tr('لإضافة جلسة اكتب موعدها ثم احفظ.'))}</p></div>
          <div class="wide"><h3>${esc(tr('أتعاب المحامين الخارجيين'))}</h3>${(() => { const fs = fees.filter(x => x.case_id === c.id), tot = fs.reduce((t, x) => t + +x.amount, 0);
return fs.map(x => `<div class="small" style="border-bottom:1px solid var(--line);padding:4px 0"><span class="num">${esc(x.date)}</span> · ${money(x.amount)} · ${esc(uT(x.description) || '')}${x.invoice_no ? ' · ' + esc(x.invoice_no) : ''}</div>`).join('')
+ `<p class="small">${esc(tr('الإجمالي'))}: <b>${money(tot)}</b>${c.fee_budget ? ` / ${esc(tr('الميزانية'))} ${money(c.fee_budget)} ${tot > c.fee_budget ? `<span class="badge bad">${esc(tr('تجاوز الميزانية'))}</span>` : ''}` : ''}</p>`; })()}
            <div class="row" style="gap:6px;flex-wrap:wrap"><input name="fa" type="number" min="0" step="0.01" placeholder="${esc(tr('مبلغ أتعاب جديد'))}" style="width:auto"><input name="fd" placeholder="${esc(tr('الوصف'))}" maxlength="300" style="width:auto"><input name="fi" placeholder="${esc(tr('رقم فاتورة المحامي'))}" maxlength="60" style="width:auto"></div></div>
          ${field('ميزانية الأتعاب', inp('fb', c.fee_budget || '', 'type="number" min="0" step="0.01"'))}
          <div class="wide"><h3>${esc(tr('المخصص في الدفاتر (معيار المحاسبة الدولي 37)'))}</h3><p class="muted small" style="margin-top:0">${esc(tr('يُقيد المخصص فقط إذا كانت الخسارة مرجحة ويمكن تقديرها، والممكنة يُفصح عنها ولا تُقيد.'))} ${esc(tr('المخصص الحالي'))}: <b>${money(c.provision || 0)}</b></p>
            ${finOk ? `<div class="row" style="gap:6px;flex-wrap:wrap"><select id="lpl" style="width:auto">${Object.entries(LIK).map(([k, v]) => opt(k, tr(v), c.likelihood || 'possible')).join('')}</select><input id="lpa" type="number" min="0" step="0.01" value="${esc(c.provision || '')}" placeholder="${esc(tr('مبلغ الخسارة المقدر'))}" style="width:auto"><button type="button" class="btn sm" id="lpb">${esc(tr('قيد المخصص'))}</button></div>` : `<p class="small">${esc(tr('احتمال الخسارة'))}: ${esc(tr(LIK[c.likelihood] || '—'))}</p>`}</div>` : ''}${legalCaseFormExtra(c)}</div>`,
async f => { const row = { title: f.title.trim(), kind: f.kind, our_role: f.role, opponent: blank(f.opp), employee_id: blank(f.emp), court: blank(f.court), case_no: blank(f.cno), filed_on: blank(f.filed), claim_amount: blank(f.claim),
lawyer: blank(f.law), fees: blank(f.fees), status: f.st, judgment_amount: blank(f.jud), outcome: blank(f.out), notes: blank(f.notes), lawyer_user: blank(f.lu), confidential: !!f.conf, closed_on: ['settled', 'closed'].includes(f.st) ? (c && c.closed_on) || today() : null, ...legalCaseRow(f) };
if (!c) { await db.ins('legal_cases', Object.assign(row, { company_id: S.cid })); return; }
await db.upd('legal_cases', { id: 'eq.' + c.id }, row);
if (f.hat) await db.ins('legal_hearings', { case_id: c.id, company_id: S.cid, at: new Date(f.hat).toISOString(), place: blank(f.hpl), attendee: blank(f.hwho) });
if (+f.fa > 0) await db.ins('legal_case_fees', { case_id: c.id, company_id: S.cid, amount: +f.fa, description: blank(f.fd), invoice_no: blank(f.fi) });
if ((+f.fb || null) !== (+c.fee_budget || null)) await db.upd('legal_cases', { id: 'eq.' + c.id }, { fee_budget: blank(f.fb) }); }, { wide: true });
box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('القضايا'))} <span class="badge num">${cs.length}</span></h2><button class="btn pri" id="lgcn">${esc(tr('+ قضية'))}</button></div>
      ${tbl([{ t: 'القضية', h: c => `<span class="num">${esc(c.no)}</span> <b>${esc(uT(c.title))}</b>${confB(c)}<div class="small muted">${esc(tr(LG_KIND[c.kind]))} · ${esc(tr(LG_ROLE[c.our_role]))}${c.opponent ? ' · ' + esc(c.opponent) : ''}</div>` },
{ t: 'المحكمة', h: c => esc(c.court || '—') + (c.case_no ? `<div class="small muted num" dir="ltr">${esc(c.case_no)}</div>` : '') },
{ t: 'المطالبة', r: 1, h: c => c.claim_amount ? money(c.claim_amount) : '—' }, { t: 'الجلسة القادمة', h: c => { const h = next(c); return h ? `<span class="num">${esc(dtl(h.at))}</span>` : '—'; } },
{ t: 'الحالة', h: c => `<span class="badge ${['settled', 'closed'].includes(c.status) ? '' : 'wait'}">${esc(tr(LG_ST[c.status]))}</span>` }], cs, { onRow: true, empty: 'لا توجد قضايا مسجلة' })}</div>`;
$('#lgcn', box).onclick = () => legalCaseExtras(form(null), null);
const openCase = c => { const d = form(c); legalCaseExtras(d, c); legalWall($('#lwall', d), 'case', c, ppl7); setTimeout(() => { const b = $('#lpb'); if (b) b.onclick = () => busy(b, async () => { try {
const dl = await db.rpc('legal_provision_set', { p_case: c.id, p_likelihood: $('#lpl').value, p_amount: +$('#lpa').value || 0 });
toast(+dl ? tr('قُيد فرق المخصص') + ': ' + money(dl) : tr('لا تغيير في المخصص')); $('#dlg').close(); route(); } catch (e) { toast(e.message); } }); }, 50); return d; };
bindRows(box, cs, openCase); openById(cs, openCase);
}
if (tab === 'firms') {   
const [fs, rq, cs, unr] = await Promise.all([db.rpc('law_firms_list'), db.get('law_firm_requests', { company_id: 'eq.' + S.cid, order: 'created_at.desc' }),
db.get('legal_cases', { company_id: 'eq.' + S.cid, select: 'id,no,title', order: 'created_at.desc' }), db.rpc('law_unread', { p_company: S.cid }).catch(() => ({}))]);
const fn = id => (fs.find(f => f.id === id) || {}).name || '—';
const RST = { sent: ['بانتظار رد المكتب', 'wait'], accepted: ['قبل المكتب', 'ok'], declined: ['اعتذر المكتب', 'bad'], closed: ['مغلق', ''] };
box.innerHTML = `<div class="note" style="margin-bottom:12px">${esc(tr('مكاتب محاماة مرخصة شريكة لوعد. وعد يوصلك بالمكتب فقط ولا يقدم رأيا قانونيا، والعقد والأتعاب بينك وبين المكتب مباشرة.'))}</div>
      ${rq.some(r => r.held_at) ? `<div class="note" id="lgheld" style="margin-bottom:12px"><b>${esc(tr('طلبات تنتظر موافقتكم من جديد'))}</b><p class="small">${esc(tr('تغيّر بريد المكتب أو أُنشئ له مدير جديد برابط إعداد جديد، فتوقف اطلاعه. تأكدوا من المكتب على رقم تعرفونه، ثم افتحوا الطلب ووافقوا، أو أغلقوه.'))}</p>${rq.filter(r => r.held_at).map(r => `<button type="button" class="btn sm" data-lgh="${r.id}" style="margin:2px"><span data-nt>${esc(r.subject)}</span> · <span data-nt>${esc(fn(r.firm_id))}</span></button>`).join('')}</div>` : ''}
      <div class="grid" style="margin-bottom:14px">${fs.map(f => `<div class="card"><h3 style="margin-top:0" data-nt>${esc(LANG === 'en' && f.name_en ? f.name_en : f.name)}</h3>
          <div class="small muted">${esc(tr('رقم الترخيص'))} <span class="num" dir="ltr">${esc(f.license_no)}</span>${f.city ? ' · ' + esc(f.city) : ''}${f.rating ? ` · ★ <span class="num">${f.rating}</span> (<span class="num">${f.ratings}</span>)` : ''}</div>
          ${(f.specialties || []).length ? `<div style="margin:6px 0">${f.specialties.map(x => `<span class="badge" data-nt>${esc(x)}</span>`).join(' ')}</div>` : ''}
          ${f.about ? `<p class="small" data-nt>${esc(f.about)}</p>` : ''}${f.phone ? `<p class="small"><a href="tel:${esc(String(f.phone).replace(/[^0-9+]/g, ''))}" dir="ltr">${esc(f.phone)}</a></p>` : ''}${f.address ? `<p class="small" data-nt>${esc(f.address)}${f.map_url ? ` · <a href="${esc(f.map_url)}" target="_blank" rel="noopener noreferrer">${esc(tr('على الخرائط'))}</a>` : ''}</p>` : ''}${f.website ? `<p class="small"><a href="${esc(/^https?:/i.test(f.website) ? f.website : 'https://' + f.website)}" target="_blank" rel="noopener noreferrer" dir="ltr">${esc(f.website)}</a></p>` : ''}<button type="button" class="btn pri sm" data-lfo="${f.id}">${esc(tr('تواصل مع المكتب'))}</button></div>`).join('')
|| `<div class="card muted">${esc(tr('لا توجد مكاتب شريكة بعد'))}</div>`}</div>
      <div class="card"><h2>${esc(tr('طلباتي للمكاتب'))}</h2><p class="small muted">${esc(tr('افتح الطلب للمحادثة مع المكتب وإرسال المستندات والاتصال صوتا أو فيديو.'))}</p>${tbl([{ t: 'الموضوع', h: r => `<b data-nt>${esc(r.subject)}</b>${unr[r.id] ? ` <span class="badge wait"><span class="num">${unr[r.id]}</span> ${esc(tr('جديد'))}</span>` : ''}` }, { t: 'مكتب المحاماة', h: r => `<span data-nt>${esc(fn(r.firm_id))}</span>` },
{ t: 'الحالة', h: r => `<span class="badge ${RST[r.status][1]}">${esc(tr(RST[r.status][0]))}</span>${r.held_at ? ` <span class="badge bad">${esc(tr('ينتظر موافقتكم من جديد'))}</span>` : ''}` }, { t: 'التاريخ', h: r => `<span class="num">${esc(saT(r.created_at).slice(0, 10))}</span>` }], rq, { onRow: true, empty: 'لا توجد طلبات' })}</div>`;
$$('[data-lfo]', box).forEach(b => b.onclick = () => { const f = fs.find(x => x.id === b.dataset.lfo);
dlg(tr('تواصل مع المكتب') + ' · ' + uN(f.name), `<div class="fg">${field('الموضوع', inp('sub', '', 'maxlength="200" required'), 'wide')}
          ${field('التفاصيل', '<textarea name="det" rows="5" minlength="10" maxlength="5000" required></textarea>', 'wide')}
          ${field('القضية المرتبطة (اختياري)', `<select name="case"><option value="">—</option>${cs.map(c => opt(c.id, c.no + ' · ' + uT(c.title), '')).join('')}</select>`)}
          <label class="row small" style="gap:8px"><input type="checkbox" name="shc" style="width:auto"> ${esc(tr('شارك ملخص القضية مع المكتب'))}</label>
          ${field('اسم من يتواصل معه المكتب', inp('cn', '', 'maxlength="150" required'))}${field('جواله', inp('cp', '', 'maxlength="30" dir="ltr"'))}${field('بريده (لإشعارك برد المكتب)', inp('ce', '', 'type="email" maxlength="200" dir="ltr"'))}
          <label class="row small wide" style="gap:8px"><input type="checkbox" name="ok" style="width:auto" required> ${esc(tr('أوافق على مشاركة هذا الطلب وبيانات التواصل مع المكتب'))}</label></div>`,
async x => { await db.rpc('law_request_open', { p_company: S.cid, p_firm: f.id, p_subject: x.sub, p_details: x.det, p_contact_name: x.cn, p_contact_phone: blank(x.cp), p_contact_email: blank(x.ce),
p_case: blank(x.case), p_share_case: !!x.shc, p_consent: !!x.ok }); toast(tr('أُرسل الطلب، ويصل المكتب بريد من وعد خلال دقائق')); }, { wide: true, ok: tr('إرسال') }); });
bindRows(box, rq, r => lawChat(r.id, null, () => route()));
$$('[data-lgh]', box).forEach(b => b.onclick = () => lawChat(b.dataset.lgh, null, () => route()));
}
if (tab === 'poas') {
const ps = await db.get('legal_poas', { company_id: 'eq.' + S.cid, order: 'expires_on.nullslast' });
const form = p => dlg(p ? uT(p.agent) : tr('وكالة جديدة'), `<div class="fg">${field('الوكيل', inp('agent', p ? p.agent : '', 'maxlength="150" required'))}${field('رقم هوية الوكيل', inp('aid', p ? p.agent_id_no || '' : '', 'maxlength="30" dir="ltr"'))}
        ${field('رقم الوكالة', inp('no', p ? p.no || '' : '', 'maxlength="80" dir="ltr"'))}${field('تاريخ الإصدار', `<input type="date" name="iss" value="${esc(p ? p.issued_on || '' : '')}">`)}
        ${field('تاريخ الانتهاء', `<input type="date" name="exp" value="${esc(p ? p.expires_on || '' : '')}">`)}${field('الحالة', `<select name="st">${opt('active', tr('سارية'), p ? p.status : 'active')}${opt('revoked', tr('ملغاة'), p ? p.status : '')}${opt('expired', tr('منتهية'), p ? p.status : '')}</select>`)}
        ${field('نطاق الوكالة', `<textarea name="scope" rows="3" maxlength="2000" required>${esc(p ? p.scope : '')}</textarea>`, 'wide')}${field('ملاحظات', inp('notes', p ? p.notes || '' : '', 'maxlength="1000"'), 'wide')}${p ? '<div class="wide" id="lpuse"></div><div class="wide" id="lpfiles"></div>' : ''}</div>`,
async f => { const row = { agent: f.agent.trim(), agent_id_no: blank(f.aid), no: blank(f.no), issued_on: blank(f.iss), expires_on: blank(f.exp), status: f.st, revoked_on: f.st === 'revoked' ? (p && p.revoked_on) || today() : null, scope: f.scope.trim(), notes: blank(f.notes) };
if (p) await db.upd('legal_poas', { id: 'eq.' + p.id }, row); else await db.ins('legal_poas', Object.assign(row, { company_id: S.cid })); }, { wide: true });
box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('الوكالات'))}</h2><button class="btn pri" id="lgpn">${esc(tr('+ وكالة'))}</button></div>
      ${tbl([{ t: 'الوكيل', h: p => `<b>${esc(uT(p.agent))}</b><div class="small muted">${esc(uT(String(p.scope).slice(0, 80)))}</div>` }, { t: 'الرقم', h: p => `<span class="num" dir="ltr">${esc(p.no || '—')}</span>` },
{ t: 'تنتهي', h: p => fdate(p.expires_on) + (p.status === 'active' && p.expires_on && p.expires_on <= addDays(today(), 30) ? ` <span class="badge ${p.expires_on < today() ? 'bad' : 'wait'}">${esc(tr(p.expires_on < today() ? 'منتهية' : 'قريبا'))}</span>` : '') },
{ t: 'الحالة', h: p => `<span class="badge ${p.status === 'active' ? 'ok' : ''}">${esc(tr({ active: 'سارية', revoked: 'ملغاة', expired: 'منتهية' }[p.status]))}</span>` }], ps, { onRow: true, empty: 'لا توجد وكالات مسجلة' })}</div>`;
$('#lgpn', box).onclick = () => form(null); bindRows(box, ps, p => { const d = form(p); legalPoaExtras(d, p); return d; });
}
if (tab === 'requests') {
const rs = await db.get('legal_requests', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 500 });
box.innerHTML = `<div class="card">${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.no)}</span>` }, { t: 'الموضوع', h: r => esc(uT(r.subject)) + `<div class="small muted">${esc(uT(r.requester_name) || '')} · ${esc(tr(LR_KIND[r.kind]))}</div>` },
{ t: 'مطلوب قبل', h: r => fdate(r.needed_by) }, { t: 'الحالة', h: lrBadge }], rs, { onRow: true, empty: 'لا توجد طلبات' })}</div>`;
bindRows(box, rs, legalRequestView);
}
if (tab === 'clauses') {   
const cls = await db.get('contract_clauses', { company_id: 'eq.' + S.cid, order: 'category,title' });
const form = c => { const d = dlg(c ? uT(c.title) : tr('بند جديد'), `<div class="fg">${field('عنوان البند', inp('title', c ? c.title : '', 'maxlength="150" required'))}
        ${field('التصنيف', `<select name="cat">${Object.entries(CL_CAT).map(([k, v]) => opt(k, tr(v), c ? c.category : 'general')).join('')}</select>`)}
        ${field('يُطبق على', `<select name="ap"><option value="">${esc(tr('كل أنواع العقود'))}</option>${Object.entries(typeof AG_KIND !== 'undefined' ? AG_KIND : {}).map(([k, v]) => opt(k, typeof agT === 'function' ? agT(v) : k, c ? c.applies_to : '')).join('')}</select>`)}
        ${field('نص البند', `<textarea name="body" rows="6" maxlength="8000" required>${esc(c ? c.body : '')}</textarea>`, 'wide')}
        <label class="row small" style="gap:6px"><input type="checkbox" name="mand" style="width:auto" ${c && c.mandatory ? 'checked' : ''}> ${esc(tr('إلزامي: يدخل كل عقد من نوعه'))}</label>
        <label class="row small" style="gap:6px"><input type="checkbox" name="lock" style="width:auto" ${c && c.locked ? 'checked' : ''}> ${esc(tr('مقفل: لا يُعدّل داخل العقد'))}</label>
        ${c ? `<div class="wide small">${esc(tr('الحالة'))}: <b>${esc(tr(c.status === 'approved' ? 'معتمد' : c.status === 'retired' ? 'متوقف' : 'مسودة'))}</b> · ${esc(tr('الإصدار'))} <span class="num">${c.version}</span>${c.approved_by_name ? ' · ' + esc(uT(c.approved_by_name)) : ''}
          ${c.status !== 'approved' ? ` <button type="button" class="btn sm pri" id="clap">${esc(tr('اعتماد البند'))}</button>` : ''}</div>` : ''}</div>`,
async f => { const row = { title: f.title.trim(), category: f.cat, applies_to: blank(f.ap), body: f.body.trim(), mandatory: !!f.mand, locked: !!f.lock };
if (c) await db.upd('contract_clauses', { id: 'eq.' + c.id }, row); else await db.ins('contract_clauses', Object.assign(row, { company_id: S.cid })); }, { wide: true });
setTimeout(() => { const b = $('#clap'); if (b) b.onclick = () => busy(b, async () => { try { await db.rpc('clause_approve', { p_id: c.id }); toast(tr('اعتُمد البند')); $('#dlg').close(); route(); } catch (e) { toast(e.message); } }); }, 50); return d; };
box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('مكتبة البنود'))}</h2><button class="btn pri" id="clnew">${esc(tr('+ بند'))}</button></div>
      <p class="muted small" style="margin-top:0">${esc(tr('البنود المعتمدة فقط تُستخدم في العقود. تعديل بند معتمد يعيده مسودة بإصدار جديد حتى يُعتمد.'))}</p>
      ${tbl([{ t: 'البند', h: c => `<b>${esc(uT(c.title))}</b>${c.mandatory ? ` <span class="badge wait">${esc(tr('إلزامي'))}</span>` : ''}${c.locked ? ` <span class="badge">${esc(tr('مقفل'))}</span>` : ''}<div class="small muted">${esc(uT(String(c.body).slice(0, 90)))}</div>` },
{ t: 'التصنيف', h: c => esc(tr(CL_CAT[c.category])) }, { t: 'الإصدار', r: 1, h: c => c.version },
{ t: 'الحالة', h: c => `<span class="badge ${c.status === 'approved' ? 'ok' : 'wait'}">${esc(tr(c.status === 'approved' ? 'معتمد' : c.status === 'retired' ? 'متوقف' : 'مسودة'))}</span>` }], cls, { onRow: true, empty: 'لا توجد بنود' })}</div>`;
$('#clnew', box).onclick = () => form(null); bindRows(box, cls, form);
}
if (tab === 'contracts') {   
const [ags, obs] = await Promise.all([db.get('agreements', { company_id: 'eq.' + S.cid, lifecycle: 'not.is.null', order: 'updated_at.desc', limit: 200 }).catch(() => []), db.rpc('obligations_due', { p_company: S.cid }).catch(() => [])]);
const rev = ags.filter(a => a.lifecycle === 'legal_review');
box.innerHTML = `<div class="card"><h2>${esc(tr('عقود بانتظار المراجعة القانونية'))} <span class="badge num">${rev.length}</span></h2>${tbl([{ t: 'العقد', h: a => `<span class="num">${esc(a.no)}</span> <b>${esc(uT(a.title))}</b>` }, { t: 'القيمة', r: 1, h: a => money(a.value) }, { t: 'المرحلة', h: a => lcBadge(a.lifecycle) }], rev, { onRow: true, empty: 'لا توجد عقود بانتظار المراجعة' })}</div>
      <div class="card" style="margin-top:14px"><h2>${esc(tr('التزامات العقود خلال أسبوعين'))}</h2>${tbl([{ t: 'العقد', h: o => `<span class="num">${esc(o.no)}</span>` }, { t: 'الالتزام', h: o => esc(uT(o.title)) + `<div class="small muted">${esc(tr(o.side === 'us' ? 'علينا' : 'على الطرف الآخر'))}</div>` },
{ t: 'الموعد', h: o => fdate(o.due) + (o.late ? ` <span class="badge bad">${esc(tr('متأخر'))}</span>` : '') }], obs, { empty: 'لا توجد التزامات قريبة' })}</div>
      <div class="card" style="margin-top:14px"><h2>${esc(tr('كل العقود في دورة الاعتماد'))}</h2>${tbl([{ t: 'العقد', h: a => `<span class="num">${esc(a.no)}</span> ${esc(uT(a.title))}` }, { t: 'المرحلة', h: a => lcBadge(a.lifecycle) }], ags, { onRow: true, empty: 'لا توجد' })}</div>`;
const cards = $$('.card', box); bindRows(cards[0], rev, agClm); bindRows(cards[2], ags, agClm);
}
if (tab === 'team') {
const [mem, team] = await Promise.all([membersNamed(), db.get('legal_team', { company_id: 'eq.' + S.cid })]);
const can = has('owner');
box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('الفريق القانوني'))}</h2><button type="button" class="btn sm" id="lglog">${esc(tr('سجل التغييرات'))}</button></div><p class="muted small" style="margin-top:0">${esc(tr('يعيّن المالك الفريق القانوني. من يوم التعيين يكتب الفريق وحده، ويطلع المالك دون تعديل، ولا يرى مدير النظام سجلات القانونية. الملف السري لا يراه إلا المسمّون فيه.'))}</p>
      ${tbl([{ t: 'المستخدم', h: m => esc(uN(m.name)) + (m.role ? ` <span class="badge">${esc(tr(ROLES[m.role] || m.role))}</span>` : '') },
{ t: 'في الفريق القانوني', h: m => `<input type="checkbox" data-lgt="${m.user_id}" ${team.some(t => t.user_id === m.user_id) ? 'checked' : ''} ${can ? '' : 'disabled'} aria-label="${esc(tr('في الفريق القانوني'))}">` }], mem)}</div>`;
$$('[data-lgt]', box).forEach(c => c.onchange = async () => { try { await db.rpc('legal_team_set', { p_company: S.cid, p_user: c.dataset.lgt, p_on: c.checked }); S.ta = await db.rpc('team_access', { p_company: S.cid }); toast(tr('تم الحفظ')); route(); } catch (e) { c.checked = !c.checked; toast(e.message); } });
$('#lglog', box).onclick = () => areaLog('legal');
}
if (dept && LEGAL_TABS2[tab]) await LEGAL_TABS2[tab](box, { em, al }, q);   
};
