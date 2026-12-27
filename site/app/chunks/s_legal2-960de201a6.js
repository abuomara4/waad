void 's';
const LE_ROLE = { shareholder: 'مساهم', partner: 'شريك', manager: 'مدير', director: 'عضو مجلس', chair: 'رئيس المجلس', ceo: 'الرئيس التنفيذي', signatory: 'مفوض بالتوقيع',
beneficial_owner: 'مستفيد حقيقي', secretary: 'أمين السر', auditor: 'مراجع حسابات' };
const LE_EV = { incorporation: 'التأسيس', articles_amendment: 'تعديل عقد التأسيس', capital_change: 'تغيير رأس المال', share_transfer: 'نقل حصص أو أسهم', manager_change: 'تغيير المدير',
name_change: 'تغيير الاسم', address_change: 'تغيير العنوان', branch_opened: 'فتح فرع', branch_closed: 'إغلاق فرع', dissolution: 'حل أو تصفية', other: 'أخرى' };
const LX_ST = { filed: 'مقدم', in_progress: 'قيد التنفيذ', partially_collected: 'محصل جزئيا', collected: 'محصل بالكامل', closed: 'مغلق', failed: 'متعذر' };
const LPEN = { open: 'قيد التحقيق', applied: 'طُبق الجزاء', dropped: 'أُسقطت', overturned: 'أُلغي بالتظلم' };
async function legalPeople() {
const [mem, team, em] = await Promise.all([membersNamed(),
db.get('legal_team', { company_id: 'eq.' + S.cid }).catch(() => []), namesMap().catch(() => ({}))]);
return mem.filter(m => team.length ? team.some(t => t.user_id === m.user_id) : ['owner', 'admin'].includes(m.role))
.map(m => ({ id: m.user_id, name: m.name }));
}
async function legalCaseExtras(d, c) {
conflictBind(d, '[name="opp"]', c && c.id);
if (!c) return;
legalFiles($('#lcfiles', d), 'case', c.id, { del: true });
poaUsesBox($('#lcpoa', d), 'case_id', c.id);
if ($('#lcexe', d)) $('#lcexe', d).onclick = () => { d.close(); legalExec(c); };
if ($('#lclab', d)) $('#lclab', d).onclick = () => { d.close(); legalLaborFile(c); };
}
async function poaUsesBox(el, col, id) {
if (!el) return;
const draw = async () => {
const [us, ps] = await Promise.all([db.get('legal_poa_uses', { [col]: 'eq.' + id, order: 'used_on' }).catch(() => []), db.get('legal_poas', { company_id: 'eq.' + S.cid, order: 'agent' }).catch(() => [])]);
const pn = x => ps.find(p => p.id === x) || {}, bad = p => p.status !== 'active' || (p.expires_on && p.expires_on < today());
el.innerHTML = `<h3 style="margin-bottom:4px">${esc(tr('الوكالات المستخدمة'))}</h3>${us.map(u => { const p = pn(u.poa_id); return `<div class="small" style="padding:3px 0">• <b>${esc(uT(p.agent) || '—')}</b> <span class="num" dir="ltr">${esc(p.no || '')}</span> · <span class="num">${esc(u.used_on)}</span>${bad(p) ? ` <span class="badge bad">${esc(tr(p.status === 'revoked' ? 'ملغاة' : 'منتهية'))}</span>` : ''}</div>`; }).join('') || `<p class="muted small" style="margin:4px 0">${esc(tr('لم تُربط وكالة'))}</p>`}
      <div class="row" style="gap:6px;flex-wrap:wrap"><select data-pu style="width:auto" aria-label="${esc(tr('الوكالة'))}"><option value="">${esc(tr('اختر وكالة سارية'))}</option>${ps.filter(p => !bad(p)).map(p => opt(p.id, uT(p.agent) + (p.no ? ' · ' + p.no : ''), '')).join('')}</select><button type="button" class="btn sm" data-pua>${esc(tr('ربط'))}</button></div>`;
$('[data-pua]', el).onclick = e => busy(e.target, async () => { const v = $('[data-pu]', el).value; if (!v) return;
try { await db.ins('legal_poa_uses', { company_id: S.cid, poa_id: v, [col]: id }); await draw(); } catch (er) { toast(er.message); } });
};
await draw();
}
async function legalPoaExtras(d, p) {
if (!p) return;
const el = $('#lpuse', d); legalFiles($('#lpfiles', d), 'poa', p.id, { del: true });
const us = await db.get('legal_poa_uses', { poa_id: 'eq.' + p.id, order: 'used_on' }).catch(() => []);
const [cs, ms] = await Promise.all([db.get('legal_cases', { company_id: 'eq.' + S.cid, select: 'id,no,title,status' }).catch(() => []), db.get('legal_matters', { company_id: 'eq.' + S.cid, select: 'id,no,title' }).catch(() => [])]);
if (el) el.innerHTML = `<h3 style="margin-bottom:4px">${esc(tr('استُخدمت في'))}</h3>${us.map(u => { const c = cs.find(x => x.id === u.case_id), m = ms.find(x => x.id === u.matter_id);
return `<div class="small">• ${c ? esc(tr('قضية')) + ` <span class="num">${esc(c.no)}</span> ${esc(uT(c.title))}` : m ? esc(tr('مسألة')) + ` <span class="num">${esc(m.no)}</span> ${esc(uT(m.title))}` : esc(tr('عقد'))} · <span class="num">${esc(u.used_on)}</span></div>`; }).join('') || `<p class="muted small">${esc(tr('لم تُستخدم بعد'))}</p>`}`;
}
async function legalExec(c) {
const [xs, cols] = await Promise.all([db.get('legal_executions', { case_id: 'eq.' + c.id, order: 'created_at' }), db.get('legal_collections', { company_id: 'eq.' + S.cid, void_on: 'is.null', order: 'received_on' }).catch(() => [])]);
const sales = can('sales'), [invs, accs] = sales && c.party_id ? await Promise.all([db.get('sales_invoices', { party_id: 'eq.' + c.party_id, status: 'eq.posted', select: 'id,no,total,date', order: 'date' }).catch(() => []),
db.get('accounts', { company_id: 'eq.' + S.cid, parent_code: 'eq.1100', is_header: 'eq.false', select: 'code,name', order: 'code' }).catch(() => [])]) : [[], []];
const got = x => cols.filter(k => k.execution_id === x.id && k.kind === 'collection').reduce((t, k) => t + +k.amount, 0);
const d = modal(tr('التنفيذ والتحصيل') + ' · ' + c.no, `<p class="small muted" style="margin-top:0">${esc(uT(c.title))}${c.party_id ? '' : ' · ' + esc(tr('اربط القضية بعميل لقيد التحصيل في ذممه'))}</p>
    ${xs.map(x => `<div class="card" style="margin-bottom:10px"><div class="row" style="justify-content:space-between;flex-wrap:wrap"><b><span class="num">${esc(x.no)}</span>${x.exec_no ? ` · ${esc(tr('رقم طلب التنفيذ'))} <span class="num" dir="ltr">${esc(x.exec_no)}</span>` : ''}</b>
        <span class="badge ${['collected', 'closed'].includes(x.status) ? 'ok' : x.status === 'failed' ? 'bad' : 'wait'}">${esc(tr(LX_ST[x.status]))}</span></div>
      <p class="small">${esc(tr('المطلوب'))} ${money(x.amount_due)} · ${esc(tr('المحصل'))} <b>${money(got(x))}</b> · ${esc(tr('المتبقي'))} ${money(x.amount_due - got(x))}${x.court ? ' · ' + esc(x.court) : ''}</p>
      ${cols.filter(k => k.execution_id === x.id).map(k => `<div class="small" style="border-bottom:1px solid var(--line);padding:3px 0"><span class="num">${esc(k.received_on)}</span> · ${esc(tr(k.kind === 'writeoff' ? 'شطب' : 'تحصيل'))} ${money(k.amount)}${k.ref ? ' · ' + esc(k.ref) : ''}${k.payment_id ? ` <span class="badge ok">${esc(tr('قُيد في الذمم'))}</span>` : ''}</div>`).join('')}
      ${['collected', 'closed', 'failed'].includes(x.status) ? '' : `<div class="row" style="gap:6px;flex-wrap:wrap;margin-top:8px">
        <input type="number" min="0" step="0.01" data-xa="${x.id}" placeholder="${esc(tr('المبلغ المحصل'))}" style="width:auto"><input type="date" data-xd="${x.id}" value="${today()}" style="width:auto" aria-label="${esc(tr('التاريخ'))}">
        <input data-xr="${x.id}" maxlength="100" placeholder="${esc(tr('المرجع'))}" style="width:auto">
        ${sales && c.party_id ? `<label class="row small" style="gap:4px"><input type="checkbox" data-xp="${x.id}" style="width:auto" checked> ${esc(tr('قيد سند قبض في ذمم العميل'))}</label>
          <select data-xac="${x.id}" style="width:auto" aria-label="${esc(tr('الصندوق أو البنك'))}">${accs.map(a => opt(a.code, a.code + ' · ' + uN(a.name), '1120')).join('')}</select>
          <select data-xi="${x.id}" style="width:auto" aria-label="${esc(tr('الفاتورة'))}"><option value="">${esc(tr('دون فاتورة محددة'))}</option>${invs.map(i => opt(i.id, i.no + ' · ' + moneyN(i.total), '')).join('')}</select>` : ''}
        <button type="button" class="btn sm pri" data-xadd="${x.id}">${esc(tr('تسجيل التحصيل'))}</button>
        <select data-xs="${x.id}" style="width:auto" aria-label="${esc(tr('الحالة'))}">${Object.entries(LX_ST).map(([k, v]) => opt(k, tr(v), x.status)).join('')}</select><button type="button" class="btn sm" data-xst="${x.id}">${esc(tr('حفظ الحالة'))}</button>
        ${sales && c.party_id && invs.length ? `<button type="button" class="btn sm" data-xwo="${x.id}">${esc(tr('شطب المتبقي من فاتورة'))}</button>` : ''}</div>`}</div>`).join('') || `<p class="muted">${esc(tr('لا توجد طلبات تنفيذ'))}</p>`}
    <h3>${esc(tr('طلب تنفيذ جديد'))}</h3><div class="fg">${field('رقم طلب التنفيذ', inp('xno', '', 'maxlength="80" dir="ltr"'))}${field('محكمة التنفيذ', inp('xc', '', 'maxlength="200"'))}
      ${field('تاريخ التقديم', lgDate('xf', ''))}${field('المبلغ المطلوب تنفيذه', inp('xa', c.judgment_amount || '', 'type="number" min="0.01" step="0.01"'))}</div>`,
{ wide: true, ok: tr('إضافة طلب التنفيذ'), onOk: async f => { if (!(+f.xa > 0)) throw new Error(tr('اكتب المبلغ المطلوب تنفيذه'));
await db.ins('legal_executions', { company_id: S.cid, case_id: c.id, exec_no: blank(f.xno), court: blank(f.xc), filed_on: blank(f.xf), amount_due: +f.xa }); setTimeout(() => legalExec(c), 50); } });
const again = () => { d.close(); legalExec(c); };
$$('[data-xadd]', d).forEach(b => b.onclick = () => busy(b, async () => { const id = b.dataset.xadd, v = k => { const e = $(`[data-${k}="${id}"]`, d); return e ? (e.type === 'checkbox' ? e.checked : e.value) : null; };
try { await db.rpc('legal_collection_add', { p_execution: id, p: { amount: +v('xa'), date: v('xd'), ref: v('xr'), post: !!v('xp'), account: v('xac'), invoice: v('xi') || null } }); toast(tr('سُجل التحصيل')); again(); } catch (e) { toast(e.message); } }));
$$('[data-xst]', d).forEach(b => b.onclick = () => busy(b, async () => { try { await db.upd('legal_executions', { id: 'eq.' + b.dataset.xst }, { status: $(`[data-xs="${b.dataset.xst}"]`, d).value }); again(); } catch (e) { toast(e.message); } }));
$$('[data-xwo]', d).forEach(b => b.onclick = () => busy(b, async () => { const inv = $(`[data-xi="${b.dataset.xwo}"]`, d).value; if (!inv) return toast(tr('اختر الفاتورة'));
const why = prompt(tr('سبب الشطب')); if (!why) return;
try { await db.rpc('legal_execution_writeoff', { p_execution: b.dataset.xwo, p_invoice: inv, p_reason: why }); toast(tr('شُطب المتبقي')); again(); } catch (e) { toast(e.message); } }));
}
async function legalLaborFile(c) {
let f; try { f = await db.rpc('legal_labor_file', { p_case: c.id }); } catch (e) { return toast(e.message); }
const e = f.employee, eos = f.eos;
const d = modal(tr('ملف الدفاع العمالي') + ' · ' + c.no, `<div id="lflab"><h3 style="margin-top:0">${esc(uN(e.name))} <span class="num">${esc(e.emp_no || '')}</span></h3>
    <p class="small">${esc(tr('المسمى'))}: ${esc(uN(e.job) || '—')} · ${esc(tr('تاريخ المباشرة'))} <span class="num">${esc(e.hire_date || '—')}</span> · ${esc(tr('آخر يوم عمل'))} <span class="num">${esc(e.end_date || '—')}</span>${e.end_reason ? ' · ' + esc(tr('سبب الانتهاء')) + ': ' + esc(typeof EOS_REASONS !== 'undefined' && EOS_REASONS[e.end_reason] ? tr(EOS_REASONS[e.end_reason]) : e.end_reason) : ''}</p>
    <h3>${esc(tr('التسوية الودية'))}</h3><p class="small">${f.case.amicable_ref ? `${esc(tr('رقم الطلب'))} <span class="num" dir="ltr">${esc(f.case.amicable_ref)}</span> · ` : ''}${esc(tr('قُدم في'))} <span class="num">${esc(f.case.amicable_filed_on || '—')}</span> · ${esc(tr(LAM[f.case.amicable_result] || 'لم تُسجل'))}${f.case.amicable_closed_on ? ` · <span class="num">${esc(f.case.amicable_closed_on)}</span>` : ''}</p>
    <h3>${esc(tr('عقود العمل'))}</h3>${f.contracts.map(k => `<div class="small">• ${esc(tr(k.type === 'fixed' ? 'محدد المدة' : 'غير محدد المدة'))} · <span class="num">${esc(k.start)}</span>${k.end ? ` – <span class="num">${esc(k.end)}</span>` : ''} · ${esc(tr('التجديد'))} <span class="num">${k.renewal_no}</span></div>`).join('') || `<p class="muted small">${esc(tr('لا توجد عقود مسجلة'))}</p>`}
    <h3>${esc(tr('المخالفات والجزاءات'))}</h3>${f.penalties.map(p => `<div class="small" style="border-bottom:1px solid var(--line);padding:3px 0"><span class="num">${esc(p.occurred_on)}</span> · ${esc(uN(p.name) || p.code)} · ${esc(p.action || '')} · <b>${esc(tr(LPEN[p.status] || p.status))}</b>
        <div class="muted">${esc(tr('التحقيق'))} <span class="num">${esc(p.inv_on || '—')}</span> · ${esc(tr('القرار'))} <span class="num">${esc(p.decided_on || '—')}</span> · ${esc(tr('الإبلاغ'))} <span class="num">${esc(p.notified_on || '—')}</span> · ${esc(tr(p.defense ? 'قدّم دفاعه كتابيا' : 'لا دفاع مكتوب'))}${p.griev_on ? ' · ' + esc(tr('تظلم')) + ' <span class="num">' + esc(p.griev_on) + '</span>' : ''}</div></div>`).join('') || `<p class="muted small">${esc(tr('لا توجد مخالفات مسجلة'))}</p>`}
    <h3>${esc(tr('الإنذارات والمراسلات'))}</h3>${f.notices.map(n => `<div class="small">• <span class="num">${esc(n.no)}</span> ${esc(uT(n.subject))} · <span class="num">${esc(n.date)}</span> · ${esc(tr(LN_METHOD[n.method] || ''))}</div>`).join('') || `<p class="muted small">${esc(tr('لا توجد'))}</p>`}
    ${f.hr ? `<h3>${esc(tr('مستحقات نهاية الخدمة'))}</h3>${eos && !eos.error ? `<p class="small">${esc(tr('الأجر'))} ${money(eos.wage)} · ${esc(tr('مدة الخدمة بالسنوات'))} <span class="num">${eos.years}</span> · ${esc(tr('المكافأة'))} ${money(eos.award)} · ${esc(tr('بدل الإجازات'))} ${money(eos.leave_pay)}${+eos.compensation ? ' · ' + esc(tr('التعويض')) + ' ' + money(eos.compensation) : ''} · <b>${esc(tr('الإجمالي'))} ${money(eos.total)}</b></p>`
: `<p class="muted small">${esc(eos && eos.error ? eos.error : tr('سجّل آخر يوم عمل وسبب الانتهاء في ملف الموظف لحساب المستحقات'))}</p>`}
      <h3>${esc(tr('آخر مسيرات الرواتب'))}</h3>${tbl([{ t: 'الشهر', h: x => `<span class="num">${x.month}/${x.year}</span>` }, { t: 'الإجمالي', r: 1, h: x => money(x.gross) }, { t: 'الصافي', r: 1, h: x => money(x.net) },
{ t: 'الحالة', h: x => esc(tr(x.status === 'paid' ? 'مدفوع' : 'معتمد')) + (x.paid_at ? ` <span class="num small">${esc(saT(x.paid_at).slice(0, 10))}</span>` : '') }], f.payroll, { empty: 'لا توجد', search: false })}`
: `<div class="note small">${esc(tr('الأجر ومستحقات نهاية الخدمة ومسيرات الرواتب تظهر للمالك ومدير النظام والموارد البشرية فقط. اطلبها من الموارد البشرية.'))}</div>`}</div>
    <button type="button" class="btn" id="lflp">${esc(tr('طباعة الملف'))}</button>`, { wide: true });
$('#lflp', d).onclick = () => printBlock($('#lflab', d), tr('ملف الدفاع العمالي') + ' ' + c.no);
}
async function matterTasks(el, m, ppl) {
const draw = async () => {
const ts = await db.get('legal_matter_tasks', { matter_id: 'eq.' + m.id, order: 'sort,created_at' }).catch(() => []);
el.innerHTML = `<h3 style="margin-bottom:4px">${esc(tr('المهام'))}</h3>${ts.map(t => `<label class="row small" style="gap:8px;padding:3px 0"><input type="checkbox" data-mtk="${t.id}" style="width:auto" ${t.status === 'done' ? 'checked' : ''}>
        <span style="${t.status === 'done' ? 'text-decoration:line-through' : ''}">${esc(uT(t.title))}</span><span class="muted">${esc(t.assignee_name || '')}${t.due_on ? ' · <span class="num">' + esc(t.due_on) + '</span>' : ''}</span>${lgLate(t.due_on, t.status !== 'open')}</label>`).join('') || `<p class="muted small" style="margin:4px 0">${esc(tr('لا توجد مهام'))}</p>`}
      <div class="row" style="gap:6px;flex-wrap:wrap"><input data-mt maxlength="200" placeholder="${esc(tr('المهمة'))}" style="width:auto"><select data-ma style="width:auto" aria-label="${esc(tr('المسؤول'))}"><option value="">—</option>${ppl.map(p => opt(p.id, uN(p.name), '')).join('')}</select>
        <input type="date" data-md style="width:auto" aria-label="${esc(tr('الموعد'))}"><button type="button" class="btn sm" data-mta>${esc(tr('+ مهمة'))}</button></div>`;
$$('[data-mtk]', el).forEach(c => c.onchange = async () => { try { await db.upd('legal_matter_tasks', { id: 'eq.' + c.dataset.mtk }, { status: c.checked ? 'done' : 'open' }); await draw(); } catch (e) { toast(e.message); } });
$('[data-mta]', el).onclick = e => busy(e.target, async () => { const t = $('[data-mt]', el).value.trim(), a = $('[data-ma]', el).value; if (t.length < 2) return toast(tr('اكتب المهمة'));
try { await db.ins('legal_matter_tasks', { matter_id: m.id, company_id: S.cid, title: t, assignee_user: blank(a), assignee_name: a ? (ppl.find(p => p.id === a) || {}).name : null, due_on: blank($('[data-md]', el).value), sort: ts.length + 1 }); await draw(); } catch (er) { toast(er.message); } });
};
await draw();
}
async function matterTime(el, col, rec) {
const draw = async () => {
const ts = await db.get('legal_time', { [col]: 'eq.' + rec.id, order: 'worked_on.desc' }).catch(() => []);
const hrs = ts.reduce((s, t) => s + +(t.hours || 0), 0), amt = ts.reduce((s, t) => s + +(t.amount || 0), 0);
el.innerHTML = `<h3 style="margin-bottom:4px">${esc(tr('الساعات والتكاليف'))}</h3><p class="small" style="margin:0 0 4px">${esc(tr('الساعات'))} <b class="num">${hrs}</b> · ${esc(tr('التكلفة'))} <b>${money(amt)}</b>${rec.budget ? ` / ${money(rec.budget)}${amt > rec.budget ? ` <span class="badge bad">${esc(tr('تجاوز الميزانية'))}</span>` : ''}` : ''}</p>
      ${ts.map(t => `<div class="small" style="border-bottom:1px solid var(--line);padding:3px 0"><span class="num">${esc(t.worked_on)}</span> · ${esc(tr(t.kind === 'external' ? 'خارجي' : 'داخلي'))} · ${esc(uT(t.firm) || uT(t.person) || '')}${t.hours ? ` · <span class="num">${t.hours}</span> ${esc(tr('ساعة'))}` : ''}${t.amount ? ' · ' + money(t.amount) : ''}${t.description ? ' · ' + esc(uT(t.description)) : ''}</div>`).join('')}
      <div class="row" style="gap:6px;flex-wrap:wrap;margin-top:6px"><select data-tk style="width:auto" aria-label="${esc(tr('النوع'))}">${opt('internal', tr('داخلي'), 'internal')}${opt('external', tr('خارجي'), '')}</select>
        <input type="date" data-td value="${today()}" style="width:auto" aria-label="${esc(tr('التاريخ'))}"><input data-tp maxlength="150" placeholder="${esc(tr('الشخص أو المكتب'))}" style="width:auto">
        <input type="number" data-th min="0" max="24" step="0.25" placeholder="${esc(tr('ساعات'))}" style="width:90px"><input type="number" data-ta min="0" step="0.01" placeholder="${esc(tr('المبلغ'))}" style="width:110px">
        <input data-tx maxlength="500" placeholder="${esc(tr('الوصف'))}" style="width:auto"><button type="button" class="btn sm" data-tad>${esc(tr('إضافة'))}</button></div>`;
$('[data-tad]', el).onclick = e => busy(e.target, async () => { const k = $('[data-tk]', el).value, p = $('[data-tp]', el).value.trim();
try { await db.ins('legal_time', { company_id: S.cid, [col]: rec.id, kind: k, worked_on: $('[data-td]', el).value || today(), person: k === 'internal' ? blank(p) : null, firm: k === 'external' ? blank(p) : null,
hours: blank($('[data-th]', el).value), amount: blank($('[data-ta]', el).value), description: blank($('[data-tx]', el).value.trim()) }); await draw(); } catch (er) { toast(er.message); } });
};
await draw();
}
async function entityPeople(el, e) {
const draw = async () => {
const ps = await db.get('legal_entity_people', { entity_id: 'eq.' + e.id, order: 'role,name' }).catch(() => []);
const cur = p => !p.to_on || p.to_on >= today(), tot = ps.filter(p => ['shareholder', 'partner'].includes(p.role) && cur(p)).reduce((s, p) => s + +(p.share_pct || 0), 0);
el.innerHTML = `<h3 style="margin-bottom:4px">${esc(tr('الشركاء والمديرون والمفوضون'))}</h3><p class="small muted" style="margin:0">${esc(tr('مجموع الحصص الحالية'))} <b class="num">${Math.round(tot * 10000) / 10000}%</b></p>
      ${ps.map(p => `<div class="row small" style="justify-content:space-between;border-bottom:1px solid var(--line);padding:4px 0;gap:6px;flex-wrap:wrap${cur(p) ? '' : ';opacity:.6'}"><span><span class="badge">${esc(tr(LE_ROLE[p.role]))}</span> <b>${esc(uN(p.name))}</b>${p.id_no ? ` <span class="num" dir="ltr">${esc(p.id_no)}</span>` : ''}${p.share_pct ? ` · <span class="num">${+p.share_pct}%</span>` : ''}${p.authority ? ' · ' + esc(p.authority) : ''}${p.limit_amount ? ' · ' + esc(tr('حتى')) + ' ' + money(p.limit_amount) : ''}${p.to_on ? ` · ${esc(tr('حتى'))} <span class="num">${esc(p.to_on)}</span>` : ''}</span>
        <button type="button" class="btn sm" data-epd="${p.id}">${esc(tr('حذف'))}</button></div>`).join('')}
      <div class="row" style="gap:6px;flex-wrap:wrap;margin-top:6px"><select data-er style="width:auto" aria-label="${esc(tr('الصفة'))}">${Object.entries(LE_ROLE).map(([k, v]) => opt(k, tr(v), 'partner')).join('')}</select>
        <input data-en maxlength="200" placeholder="${esc(tr('الاسم'))}" style="width:auto"><input data-ei maxlength="40" placeholder="${esc(tr('الهوية أو السجل'))}" dir="ltr" style="width:130px">
        <input type="number" data-es min="0" max="100" step="0.0001" placeholder="${esc(tr('الحصة ٪'))}" style="width:90px"><input data-ea maxlength="1000" placeholder="${esc(tr('الصلاحيات'))}" style="width:auto">
        <input type="number" data-el min="0" step="0.01" placeholder="${esc(tr('حد التفويض'))}" style="width:110px"><input type="date" data-ef style="width:auto" aria-label="${esc(tr('من'))}">
        <button type="button" class="btn sm" data-eadd>${esc(tr('إضافة'))}</button></div>`;
$$('[data-epd]', el).forEach(b => b.onclick = () => busy(b, async () => { try { await db.del('legal_entity_people', { id: 'eq.' + b.dataset.epd }); await draw(); } catch (er) { toast(er.message); } }));
$('[data-eadd]', el).onclick = ev => busy(ev.target, async () => { const n = $('[data-en]', el).value.trim(); if (n.length < 2) return toast(tr('اكتب الاسم'));
try { await db.ins('legal_entity_people', { entity_id: e.id, company_id: S.cid, role: $('[data-er]', el).value, name: n, id_no: blank($('[data-ei]', el).value.trim()), share_pct: blank($('[data-es]', el).value),
authority: blank($('[data-ea]', el).value.trim()), limit_amount: blank($('[data-el]', el).value), from_on: blank($('[data-ef]', el).value) }); await draw(); } catch (er) { toast(er.message); } });
};
await draw();
}
async function entityEvents(el, e) {
const draw = async () => {
const vs = await db.get('legal_entity_events', { entity_id: 'eq.' + e.id, order: 'on_date.desc' }).catch(() => []);
el.innerHTML = `<h3 style="margin-bottom:4px">${esc(tr('التأسيس والتعديلات'))}</h3>${vs.map(v => `<div class="small" style="border-bottom:1px solid var(--line);padding:3px 0"><span class="num">${esc(v.on_date)}</span> · <span class="badge">${esc(tr(LE_EV[v.kind]))}</span> <b>${esc(uT(v.title))}</b>${v.resolution_ref ? ' · ' + esc(v.resolution_ref) : ''}${v.description ? `<div class="muted">${esc(uT(v.description))}</div>` : ''}</div>`).join('') || `<p class="muted small" style="margin:4px 0">${esc(tr('لا توجد'))}</p>`}
      <div class="row" style="gap:6px;flex-wrap:wrap;margin-top:6px"><select data-vk style="width:auto" aria-label="${esc(tr('النوع'))}">${Object.entries(LE_EV).map(([k, v]) => opt(k, tr(v), 'articles_amendment')).join('')}</select>
        <input type="date" data-vd style="width:auto" aria-label="${esc(tr('التاريخ'))}"><input data-vt maxlength="200" placeholder="${esc(tr('العنوان'))}" style="width:auto"><input data-vr maxlength="100" placeholder="${esc(tr('رقم القرار'))}" style="width:auto">
        <button type="button" class="btn sm" data-vadd>${esc(tr('إضافة'))}</button></div>`;
$('[data-vadd]', el).onclick = ev => busy(ev.target, async () => { const t = $('[data-vt]', el).value.trim(), dt = $('[data-vd]', el).value; if (t.length < 2 || !dt) return toast(tr('اكتب العنوان والتاريخ'));
try { await db.ins('legal_entity_events', { entity_id: e.id, company_id: S.cid, kind: $('[data-vk]', el).value, on_date: dt, title: t, resolution_ref: blank($('[data-vr]', el).value.trim()) }); await draw(); } catch (er) { toast(er.message); } });
};
await draw();
}
async function agNegotiation(a) {
const [vs, cm, dev] = await Promise.all([db.get('agreement_versions', { agreement_id: 'eq.' + a.id, order: 'version' }).catch(() => []), db.get('agreement_comments', { agreement_id: 'eq.' + a.id, order: 'created_at' }).catch(() => []),
db.rpc('agreement_deviation', { p_agreement: a.id }).catch(() => [])]);
const signed = a.lifecycle === 'signed', vl = v => `${tr('النسخة')} ${v.version} · ${tr(v.source === 'ours' ? 'نسختنا' : 'الطرف الآخر')}`;
const DEV = { standard: ['مطابق للمكتبة', 'ok'], changed: ['معدّل عن المكتبة', 'bad'], custom: ['بند خاص', 'wait'], removed: ['حُذف من المكتبة', ''] };
const d = modal(tr('النسخ والتفاوض') + ' · ' + (a.no || ''), `<p class="small muted" style="margin-top:0">${esc(uT(a.title))}</p>
    <h3>${esc(tr('النسخ'))}</h3>${tbl([{ t: 'النسخة', h: v => `<b>${esc(vl(v))}</b>${v.note ? `<div class="small muted">${esc(uN(v.note))}</div>` : ''}` }, { t: 'بواسطة', h: v => esc(v.author_name || '') + `<div class="small muted num">${esc(saT(v.created_at))}</div>` },
{ t: 'البصمة', h: v => `<span class="muted num" dir="ltr" style="font-size:11px">${esc(String(v.hash).slice(0, 12))}…</span>` }], vs, { empty: 'لا توجد نسخ محفوظة', search: false })}
    ${signed ? '' : `<div class="row" style="gap:6px;flex-wrap:wrap;margin:8px 0"><button type="button" class="btn sm" id="ngours">${esc(tr('حفظ نصنا الحالي كنسخة'))}</button><button type="button" class="btn sm" id="ngtheirs">${esc(tr('إضافة نسخة الطرف الآخر'))}</button></div>
      <div id="ngth" hidden><textarea id="ngtx" rows="6" maxlength="200000" placeholder="${esc(tr('الصق نص الطرف الآخر كاملا'))}"></textarea><input id="ngnote" maxlength="500" placeholder="${esc(tr('ملاحظة'))}" style="margin-top:6px"><button type="button" class="btn sm pri" id="ngsave" style="margin-top:6px">${esc(tr('حفظ النسخة'))}</button></div>`}
    ${vs.length >= 2 ? `<h3>${esc(tr('مقارنة نسختين'))}</h3><div class="row" style="gap:6px;flex-wrap:wrap"><select id="nga" style="width:auto" aria-label="${esc(tr('من'))}">${vs.map(v => opt(v.id, vl(v), vs[vs.length - 2].id)).join('')}</select> ←
      <select id="ngb" style="width:auto" aria-label="${esc(tr('إلى'))}">${vs.map(v => opt(v.id, vl(v), vs[vs.length - 1].id)).join('')}</select><button type="button" class="btn sm" id="ngcmp">${esc(tr('قارن'))}</button></div><div id="ngdiff" style="margin-top:8px"></div>` : ''}
    <h3>${esc(tr('البنود مقارنة بالمكتبة المعتمدة'))}</h3>${dev.map((x, i) => `<div style="border-bottom:1px solid var(--line);padding:6px 0"><b>${esc(uT(x.title))}</b> <span class="badge ${DEV[x.state][1]}">${esc(tr(DEV[x.state][0]))}</span>
      ${x.state === 'changed' ? ` <button type="button" class="btn sm" data-dvs="${i}">${esc(tr('عرض الفرق'))}</button><div data-dvo="${i}" hidden style="white-space:pre-wrap;line-height:1.9;margin-top:6px"></div>` : ''}</div>`).join('') || `<p class="muted small">${esc(tr('لا توجد بنود في العقد'))}</p>`}
    <h3>${esc(tr('التعليقات'))}</h3>${cm.map(c => `<div class="small" style="border-bottom:1px solid var(--line);padding:5px 0${c.resolved ? ';opacity:.6' : ''}"><span class="badge ${c.side === 'theirs' ? 'wait' : ''}">${esc(tr(c.side === 'theirs' ? 'الطرف الآخر' : 'نحن'))}</span>
      ${c.clause_ref ? `<b>${esc(c.clause_ref)}</b> · ` : ''}${esc(uT(c.body))} <span class="muted">· ${esc(c.author_name || '')}</span> <label class="row" style="display:inline-flex;gap:4px"><input type="checkbox" data-cmr="${c.id}" style="width:auto" ${c.resolved ? 'checked' : ''}> ${esc(tr('حُسم'))}</label></div>`).join('') || `<p class="muted small">${esc(tr('لا توجد تعليقات'))}</p>`}
    <div class="row" style="gap:6px;flex-wrap:wrap;margin-top:6px"><select id="ngcs" style="width:auto" aria-label="${esc(tr('صاحب التعليق'))}">${opt('theirs', tr('الطرف الآخر'), 'theirs')}${opt('ours', tr('نحن'), '')}</select>
      <select id="ngcv" style="width:auto" aria-label="${esc(tr('النسخة'))}"><option value="">${esc(tr('دون نسخة'))}</option>${vs.map(v => opt(v.id, vl(v), vs.length ? vs[vs.length - 1].id : '')).join('')}</select>
      <input id="ngcc" maxlength="100" placeholder="${esc(tr('البند'))}" style="width:110px"><input id="ngcb" maxlength="4000" placeholder="${esc(tr('التعليق'))}" style="width:auto;flex:1"><button type="button" class="btn sm" id="ngcadd">${esc(tr('إضافة'))}</button></div>`, { wide: true });
const again = () => { d.close(); agNegotiation(a); };
const run = (b, fn) => busy(b, async () => { try { await fn(); again(); } catch (e) { toast(e.message); } });
if ($('#ngours', d)) { $('#ngours', d).onclick = e => run(e.target, () => db.rpc('agreement_version_save', { p_agreement: a.id, p_source: 'ours', p_body: null, p_note: null }));
$('#ngtheirs', d).onclick = () => { $('#ngth', d).hidden = false; $('#ngtx', d).focus(); };
$('#ngsave', d).onclick = e => run(e.target, () => db.rpc('agreement_version_save', { p_agreement: a.id, p_source: 'theirs', p_body: $('#ngtx', d).value, p_note: $('#ngnote', d).value })); }
if ($('#ngcmp', d)) $('#ngcmp', d).onclick = () => { const A = vs.find(v => v.id === $('#nga', d).value), B = vs.find(v => v.id === $('#ngb', d).value), r = LegalDiff.diff(A.body, B.body), s = LegalDiff.stats(r);
$('#ngdiff', d).innerHTML = `<p class="small">${s.same ? esc(tr('النسختان متطابقتان')) : `${esc(tr('كلمات حُذفت'))} <b class="num">${s.removed}</b> · ${esc(tr('كلمات أُضيفت'))} <b class="num">${s.added}</b>`}</p>
      <div style="white-space:pre-wrap;line-height:1.9;border:1px solid var(--line);border-radius:8px;padding:10px;max-height:50vh;overflow:auto">${LegalDiff.html(r, esc)}</div>`; };
$$('[data-dvs]', d).forEach(b => b.onclick = () => { const x = dev[+b.dataset.dvs], o = $(`[data-dvo="${b.dataset.dvs}"]`, d); o.hidden = !o.hidden; if (!o.innerHTML) o.innerHTML = LegalDiff.html(LegalDiff.diff(x.library || '', x.body || ''), esc); });
$$('[data-cmr]', d).forEach(c => c.onchange = async () => { try { await db.rpc('agreement_comment_resolve', { p_comment: c.dataset.cmr, p_on: c.checked }); } catch (e) { c.checked = !c.checked; toast(e.message); } });
$('#ngcadd', d).onclick = e => run(e.target, () => db.rpc('agreement_comment_add', { p_agreement: a.id, p_version: $('#ngcv', d).value || null, p_side: $('#ngcs', d).value, p_clause: $('#ngcc', d).value, p_body: $('#ngcb', d).value }));
}
async function myLegalExtras(page) {
if (!tierOn('riyada')) return;
const [ts, ds, hn] = await Promise.all([db.get('legal_templates', { company_id: 'eq.' + S.cid, status: 'eq.approved', order: 'title' }).catch(() => []),
db.get('legal_docs', { company_id: 'eq.' + S.cid, requester: 'eq.' + S.session.user.id, order: 'created_at.desc', limit: 100 }).catch(() => []),
S.emp ? db.get('legal_hold_notices', { employee_id: 'eq.' + S.emp, released_at: 'is.null', order: 'notified_at.desc' }).catch(() => []) : []]);
const box = document.createElement('div');
box.innerHTML = `${hn.length ? `<div class="card" style="margin-top:14px"><h2>${esc(tr('إشعارات الحفظ القانوني'))}</h2><p class="muted small" style="margin-top:0">${esc(tr('طلبت منك الشؤون القانونية المحافظة على سجلات وملفات وعدم حذفها حتى إشعار آخر.'))}</p>
      ${hn.map(n => `<div style="border-bottom:1px solid var(--line);padding:8px 0"><b>${esc(uT(n.title))}</b> <span class="small muted num">${esc(saT(n.notified_at).slice(0, 10))}</span>${n.instructions ? `<div style="white-space:pre-wrap" class="small">${esc(n.instructions)}</div>` : ''}
        ${n.acknowledged_at ? `<span class="badge ok">${esc(tr('اطّلعت'))}</span>` : `<button type="button" class="btn sm pri" data-hak="${n.id}">${esc(tr('اطّلعت وسألتزم'))}</button>`}</div>`).join('')}</div>` : ''}
    ${ts.length || ds.length ? `<div class="card" style="margin-top:14px"><h2>${esc(tr('مستندات جاهزة'))}</h2><p class="muted small" style="margin-top:0">${esc(tr('قوالب اعتمدتها الشؤون القانونية: عبّئ الحقول واطبع المستند مباشرة.'))}</p>
      <div class="row" style="gap:8px;flex-wrap:wrap">${ts.map(t => `<button type="button" class="btn" data-ltg="${t.id}">${esc(uT(t.title))}</button>`).join('') || `<span class="muted small">${esc(tr('لا توجد قوالب معتمدة بعد'))}</span>`}</div>
      ${ds.length ? `<h3>${esc(tr('مستنداتي'))}</h3>${tbl([{ t: 'المستند', h: x => `<span class="num">${esc(x.no)}</span> ${esc(uT(x.title))}` }, { t: 'التاريخ', h: x => fdate(x.created_at) },
{ t: 'الحالة', h: x => `<span class="badge ${x.status === 'review' ? 'wait' : x.status === 'rejected' ? 'bad' : 'ok'}">${esc(tr(LD_ST[x.status]))}</span>` }], ds, { onRow: true, search: false })}` : ''}</div>` : ''}`;
page.appendChild(box);
$$('[data-hak]', box).forEach(b => b.onclick = () => busy(b, async () => { try { await db.rpc('legal_hold_ack', { p_notice: b.dataset.hak }); toast(tr('تم الحفظ')); route(); } catch (e) { toast(e.message); } }));
const show = x => { const d = modal(x.no + ' · ' + uT(x.title), `<div id="ldoc" style="white-space:pre-wrap;line-height:1.9">${esc(uT(x.body))}</div>${x.review_note ? `<p class="small muted">${esc(uN(x.review_note))}</p>` : ''}
      ${['ready', 'approved'].includes(x.status) ? `<button type="button" class="btn pri" id="ldpr" style="margin-top:10px">${esc(tr('طباعة'))}</button>` : `<p class="note small">${esc(tr(x.status === 'review' ? 'عُدّل النص فأُرسل للمراجعة القانونية، ويُطبع بعد اعتماده.' : 'رفضت الشؤون القانونية النص المعدّل.'))}</p>`}`, { wide: true });
if ($('#ldpr', d)) $('#ldpr', d).onclick = () => { const n = document.createElement('div'); n.innerHTML = `<h2>${esc(uT(x.title))}</h2><p class="small">${esc(x.no)}</p><div style="white-space:pre-wrap;line-height:1.9">${esc(uT(x.body))}</div>`; printBlock(n, x.title); }; };
const crd = $$('.card', box); if (ds.length) bindRows(crd[crd.length - 1], ds, show);
$$('[data-ltg]', box).forEach(b => b.onclick = () => { const t = ts.find(x => x.id === b.dataset.ltg);
const d = modal(uT(t.title), `${t.description ? `<p class="small muted" style="margin-top:0">${esc(uT(t.description))}</p>` : ''}<div class="fg">${(t.fields || []).map(f => field(f.l, f.type === 'long' ? `<textarea data-lv="${esc(f.k)}" rows="3" maxlength="2000"${f.req ? ' required' : ''}></textarea>`
: `<input data-lv="${esc(f.k)}" maxlength="2000" type="${f.type === 'date' ? 'date' : f.type === 'number' ? 'number' : 'text'}"${f.type === 'number' ? ' step="any"' : ''}${f.req ? ' required' : ''}>`, f.type === 'long' ? 'wide' : '')).join('')}</div>
      <h3>${esc(tr('معاينة'))}</h3><textarea id="ldbody" rows="10" ${t.locked ? 'readonly' : ''} style="line-height:1.8">${esc(t.body)}</textarea>
      <p class="muted small">${esc(tr(t.locked ? 'نص القالب مقفل: تعبئة الحقول فقط.' : 'يمكنك تعديل النص، وعندها يُرسل للمراجعة القانونية قبل الطباعة.'))}</p>`,
{ wide: true, ok: tr('إنشاء المستند'), onOk: async (f, dd) => { const vals = {}; $$('[data-lv]', dd).forEach(x => { vals[x.dataset.lv] = x.value.trim(); });
const cur = $('#ldbody', dd).value, edited = !t.locked && !!$('#ldbody', dd).dataset.touched && cur.replace(/\s+/g, ' ').trim() !== lgRender(t.body, t.fields, vals).replace(/\s+/g, ' ').trim();
const r = await db.rpc('legal_doc_generate', { p_template: t.id, p_vals: vals, p_body: edited ? cur : null });
toast(tr(r.status === 'review' ? 'أُرسل المستند المعدّل للمراجعة القانونية' : 'المستند جاهز'));
const [x] = await db.get('legal_docs', { id: 'eq.' + r.id }); setTimeout(() => { if (x) show(x); else route(); }, 60); } });
const bd = $('#ldbody', d), sync = () => { if (!bd.dataset.touched) { const vals = {}; $$('[data-lv]', d).forEach(x => { vals[x.dataset.lv] = x.value.trim(); }); bd.value = lgRender(t.body, t.fields, vals); } };
$$('[data-lv]', d).forEach(x => x.oninput = sync); bd.oninput = () => { bd.dataset.touched = '1'; }; });
}
