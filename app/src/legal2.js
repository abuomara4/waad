'use strict';
/* ===== «الشؤون القانونية»، الإضافات (0291): the documents of every legal record, matters, the compliance calendar, entities, IP,
   notices, legal hold, conflict checks, self-service templates, contract versions and comparison, spend and exposure, execution and
   collection, the labour defence file and the use of powers of attorney. New tabs of #/legal are LEGAL_TABS2 (called by legalx.js);
   #/mylegal gains the ready documents and the preservation notices. Waad states no legal deadline: every date is the user's. ===== */
const LF_DOC = { pleading: 'لائحة أو مذكرة', memo: 'رأي أو مذكرة داخلية', judgment: 'حكم أو قرار', poa: 'وكالة', evidence: 'مستند إثبات', contract: 'عقد',
  correspondence: 'مراسلة', certificate: 'شهادة أو ترخيص', articles: 'عقد التأسيس أو تعديله', proof: 'دليل إنجاز', other: 'أخرى' };
const LM_KIND = { transaction: 'صفقة أو استحواذ', incorporation: 'تأسيس أو فرع', licensing: 'ترخيص', investigation: 'تحقيق داخلي', restructuring: 'إعادة هيكلة',
  regulatory: 'التزام تنظيمي', ip: 'ملكية فكرية', employment: 'شؤون عمالية', real_estate: 'عقارات', other: 'أخرى' };
const LM_ST = { open: 'مفتوحة', on_hold: 'معلقة', closed: 'مغلقة' };
const LPRI = { low: 'منخفضة', normal: 'عادية', high: 'عالية' };
const LOB_CAT = { license: 'ترخيص', filing: 'إيداع أو إقرار', trademark: 'علامة تجارية', registration: 'تحديث بيانات لدى جهة', tax: 'ضريبة أو زكاة', labor: 'عمالي',
  commercial: 'تجاري', municipal: 'بلدي', other: 'أخرى' };
const LCAL = { obligation: 'التزام نظامي', hearing: 'جلسة', poa: 'انتهاء وكالة', ip: 'تجديد ملكية فكرية', notice: 'رد على إنذار', task: 'مهمة مسألة',
  contract: 'التزام عقد', company_doc: 'مستند المنشأة', entity: 'انتهاء السجل التجاري' };
const LE_FORM = { llc: 'ذات مسؤولية محدودة', sole_llc: 'ذات مسؤولية محدودة لشخص واحد', closed_jsc: 'مساهمة مقفلة', listed_jsc: 'مساهمة مدرجة', simple_jsc: 'مساهمة مبسطة',
  sole: 'مؤسسة فردية', partnership: 'تضامن أو توصية', foreign_branch: 'فرع شركة أجنبية', nonprofit: 'غير ربحية', other: 'أخرى' };
const LE_ROLE = { shareholder: 'مساهم', partner: 'شريك', manager: 'مدير', director: 'عضو مجلس', chair: 'رئيس المجلس', ceo: 'الرئيس التنفيذي', signatory: 'مفوض بالتوقيع',
  beneficial_owner: 'مستفيد حقيقي', secretary: 'أمين السر', auditor: 'مراجع حسابات' };
const LE_EV = { incorporation: 'التأسيس', articles_amendment: 'تعديل عقد التأسيس', capital_change: 'تغيير رأس المال', share_transfer: 'نقل حصص أو أسهم', manager_change: 'تغيير المدير',
  name_change: 'تغيير الاسم', address_change: 'تغيير العنوان', branch_opened: 'فتح فرع', branch_closed: 'إغلاق فرع', dissolution: 'حل أو تصفية', other: 'أخرى' };
const LE_ST = { active: 'قائم', dormant: 'غير نشط', liquidating: 'تحت التصفية', dissolved: 'منحل' };
const LIP_KIND = { trademark: 'علامة تجارية', patent: 'براءة اختراع', design: 'تصميم صناعي', copyright: 'حق مؤلف', domain: 'نطاق إنترنت', trade_secret: 'سر تجاري', other: 'أخرى' };
const LIP_ST = { draft: 'قيد الإعداد', filed: 'مودعة', published: 'منشورة', registered: 'مسجلة', opposed: 'عليها معارضة', expired: 'منتهية', abandoned: 'متروكة', rejected: 'مرفوضة' };
const LN_METHOD = { najiz: 'ناجز', registered_mail: 'بريد مسجل', courier: 'شركة شحن', email: 'بريد إلكتروني', hand: 'تسليم باليد', notary: 'كاتب عدل', other: 'أخرى' };
const LN_ST = { open: 'مفتوح', responded: 'تم الرد', closed: 'مغلق' };
const LT_KIND = { nda: 'اتفاقية عدم إفشاء', notice: 'خطاب إنذار', authorization: 'تفويض', letter: 'خطاب رسمي', undertaking: 'تعهد', agreement: 'اتفاقية', other: 'أخرى' };
const LD_ST = { ready: 'جاهز', review: 'قيد المراجعة القانونية', approved: 'معتمد', rejected: 'مرفوض' };
const LX_ST = { filed: 'مقدم', in_progress: 'قيد التنفيذ', partially_collected: 'محصل جزئيا', collected: 'محصل بالكامل', closed: 'مغلق', failed: 'متعذر' };
const LC_RES = { won: 'كسب', lost: 'خسارة', partial: 'كسب جزئي', settled: 'صلح', withdrawn: 'ترك أو تنازل', dismissed: 'صرف النظر أو عدم قبول' };
const LPEN = { open: 'قيد التحقيق', applied: 'طُبق الجزاء', dropped: 'أُسقطت', overturned: 'أُلغي بالتظلم' };
const LAM = { pending: 'قيد التسوية', settled: 'تمت التسوية', not_settled: 'لم تتم التسوية', referred: 'أحيلت للمحكمة', withdrawn: 'تنازل' };
const CF_SRC = { party: 'عميل أو مورد', case: 'قضية', matter: 'مسألة قانونية', entity_person: 'شريك أو مدير في كيانات المنشأة', entity: 'كيان تابع', employee: 'موظف' };
const CF_DET = { related: 'طرف ذو علاقة', customer: 'عميل', supplier: 'مورد', current: 'على رأس العمل', former: 'موظف سابق' };
const LEGAL_TABS2 = {};
const lgDate = (n, v) => `<input type="date" name="${n}" value="${esc(v || '')}">`;
const lgSel = (n, map, v, empty) => `<select name="${n}">${empty ? `<option value="">${esc(tr(empty))}</option>` : ''}${Object.entries(map).map(([k, t]) => opt(k, tr(t), v)).join('')}</select>`;
const lgTxt = (n, v, rows = 3, max = 2000) => `<textarea name="${n}" rows="${rows}" maxlength="${max}">${esc(v || '')}</textarea>`;
const lgLate = (d, done) => !done && d && d < today() ? ` <span class="badge bad">${esc(tr('متأخر'))}</span>` : '';
const lgPlus = (d, n) => new Date(new Date(d + 'T12:00:00Z').getTime() + n * 864e5).toISOString().slice(0, 10);

// the legal team (owner / admin and the members on the team) for owners and assignees
async function legalPeople() {
  const [mem, team, em] = await Promise.all([membersNamed(),
    db.get('legal_team', { company_id: 'eq.' + S.cid }).catch(() => []), namesMap().catch(() => ({}))]);
  return mem.filter(m => team.length ? team.some(t => t.user_id === m.user_id) : ['owner', 'admin'].includes(m.role))
    .map(m => ({ id: m.user_id, name: m.name }));
}
const lgPeopleSel = (n, ppl, v) => `<select name="${n}">${none(v || '')}${ppl.map(p => opt(p.id, uN(p.name), v || '')).join('')}</select>`;
const lgPartiesGet = () => db.get('parties', { company_id: 'eq.' + S.cid, select: 'id,name,kind', order: 'name' }).catch(() => []);   // 0341: every page (was cut at 2,000)

/* ---------- 1. documents of any legal record ---------- */
async function legalFiles(el, kind, id, { add = true, del = false, proof = false } = {}) {
  if (!el) return;
  const draw = async () => {
    const fs = await db.get('legal_files', { parent_kind: 'eq.' + kind, parent_id: 'eq.' + id, select: 'id,title,version,doc_type,file_name,mime,author,created_at,note', order: 'title,version.desc' }).catch(() => []);
    el.innerHTML = `<h3 style="margin-bottom:4px">${esc(tr('المستندات'))} <span class="badge num">${fs.length}</span></h3>
      ${fs.map(f => `<div class="row small" style="justify-content:space-between;border-bottom:1px solid var(--line);padding:5px 0;gap:6px;flex-wrap:wrap">
        <span><a href="#" data-lfo="${f.id}">${esc(uT(f.title))}</a> <span class="badge">${esc(tr('الإصدار'))} <span class="num">${f.version}</span></span>
        <span class="muted">${esc(tr(LF_DOC[f.doc_type] || 'أخرى'))} · ${esc(f.author || '')} · <span class="num">${esc(saT(f.created_at).slice(0, 10))}</span></span></span>
        ${del ? `<button type="button" class="btn sm" data-lfd="${f.id}">${esc(tr('حذف'))}</button>` : ''}</div>`).join('') || `<p class="muted small" style="margin:4px 0">${esc(tr('لا توجد مستندات'))}</p>`}
      ${add ? `<div class="row" style="gap:6px;flex-wrap:wrap;margin-top:6px;align-items:center"><input type="file" data-lff style="width:auto;max-width:220px" aria-label="${esc(tr('الملف'))}">
        <input data-lft maxlength="200" placeholder="${esc(tr('عنوان المستند'))}" style="width:auto" aria-label="${esc(tr('عنوان المستند'))}">
        <select data-lfy style="width:auto" aria-label="${esc(tr('نوع المستند'))}">${Object.entries(LF_DOC).map(([k, v]) => opt(k, tr(v), proof ? 'proof' : 'other')).join('')}</select>
        <button type="button" class="btn sm" data-lfu>${esc(tr('رفع'))}</button></div>
        <p class="muted small" style="margin:4px 0 0">${esc(tr('رفع ملف بنفس العنوان يحفظه إصدارا جديدا ويبقى السابق.'))}</p>` : ''}`;
    $$('[data-lfo]', el).forEach(a => a.onclick = async ev => { ev.preventDefault(); try { const f = await fileBytes('legal_files', a.dataset.lfo);
      anSave(new Blob([f.u], { type: f.mime || 'application/octet-stream' }), f.name || 'file'); } catch (e) { toast(e.message); } });
    $$('[data-lfd]', el).forEach(b => b.onclick = () => busy(b, async () => { if (!confirm(tr('حذف المستند؟'))) return;
      try { await db.del('legal_files', { id: 'eq.' + b.dataset.lfd }); await draw(); } catch (e) { toast(e.message); } }));
    const fi = $('[data-lff]', el);
    if (fi) fi.onchange = () => { const f = fi.files[0], t = $('[data-lft]', el); if (f && !t.value) t.value = f.name.replace(/\.[^.]+$/, '').slice(0, 200); };
    const up = $('[data-lfu]', el);
    if (up) up.onclick = () => busy(up, async () => { const f = fi.files[0], t = $('[data-lft]', el).value.trim();
      if (!f) return toast(tr('اختر الملف'));
      if (f.size > 15 * 1048576) return toast(tr('المستند أكبر من 15 ميجابايت'));
      if (t.length < 2) return toast(tr('اكتب عنوان المستند'));
      try { await db.ins('legal_files', { company_id: S.cid, parent_kind: kind, parent_id: id, doc_type: $('[data-lfy]', el).value, title: t, file_name: f.name.slice(0, 200), mime: f.type || null, data: await blobB64(f) });
        toast(tr('حُفظ المستند')); await draw(); } catch (e) { toast(e.message); } });
  };
  await draw();
}

/* ---------- 7. conflict check (in a case, matter or notice form) ---------- */
function conflictBind(d, nameSel, forId) {
  const b = $('[data-cfc]', d); if (!b) return;
  b.onclick = () => busy(b, async () => { const v = ($(nameSel, d) || {}).value || '', out = $('[data-cfr]', d);
    try { const hs = await db.rpc('legal_conflict_check', { p_company: S.cid, p_name: v.trim(), p_id_no: null, p_for: forId || null });
      out.innerHTML = hs.length ? `<div class="note bad"><b>${esc(tr('نتائج قد تعني تعارضا، راجعها قبل المتابعة'))}:</b>${hs.map(h => `<div class="small">• ${esc(tr(CF_SRC[h.src] || h.src))}: <b>${esc(uN(h.label))}</b>${h.detail ? ' · ' + esc(tr(CF_DET[h.detail] || h.detail)) : ''}</div>`).join('')}</div>`
        : `<div class="note ok small">${esc(tr('لا تعارض ظاهر في سجلات المنشأة'))}</div>`; } catch (e) { toast(e.message); } });
}
const conflictBtn = () => `<div class="wide"><button type="button" class="btn sm" data-cfc>${esc(tr('فحص تعارض المصالح'))}</button><div data-cfr style="margin-top:6px"></div></div>`;

/* ---------- the case window: documents, powers of attorney used, conflict, execution, labour file ---------- */
function legalCaseFormExtra(c) {
  return `${c && c.conflict_checked_at ? `<div class="wide small muted">${esc(tr('آخر فحص تعارض'))} <span class="num">${esc(saT(c.conflict_checked_at).slice(0, 10))}</span> · ${esc(tr('النتائج'))} <span class="num">${c.conflict_hits || 0}</span></div>` : ''}${conflictBtn()}
    ${field('نتيجة القضية', lgSel('res', LC_RES, c ? c.result || '' : '', '—'))}
    ${c && c.kind === 'labor' || !c ? `<div class="wide"><h3>${esc(tr('التسوية الودية قبل المحكمة العمالية'))}</h3><p class="muted small" style="margin-top:0">${esc(tr('سجّل رقم الطلب وتواريخه كما هي لديك، وعد لا يحدد مراحلها أو مددها.'))}</p></div>
      ${field('رقم طلب التسوية', inp('amr', c ? c.amicable_ref || '' : '', 'maxlength="80" dir="ltr"'))}${field('تاريخ تقديمه', lgDate('amf', c ? c.amicable_filed_on : ''))}
      ${field('نتيجة التسوية', lgSel('amres', LAM, c ? c.amicable_result || '' : '', '—'))}${field('تاريخ انتهائها', lgDate('amc', c ? c.amicable_closed_on : ''))}
      ${field('ملاحظات التسوية', lgTxt('amn', c ? c.amicable_notes : '', 2))}` : ''}
    ${c ? `<div class="wide row" style="gap:6px;flex-wrap:wrap"><button type="button" class="btn sm" id="lcexe">${esc(tr('التنفيذ والتحصيل'))}</button>${c.employee_id ? `<button type="button" class="btn sm" id="lclab">${esc(tr('ملف الدفاع العمالي'))}</button>` : ''}</div>
      <div class="wide" id="lcpoa"></div><div class="wide" id="lcfiles"></div>` : ''}`;
}
const legalCaseRow = f => ({ result: blank(f.res), amicable_ref: blank(f.amr), amicable_filed_on: blank(f.amf), amicable_result: blank(f.amres), amicable_closed_on: blank(f.amc), amicable_notes: blank(f.amn) });
async function legalCaseExtras(d, c) {
  conflictBind(d, '[name="opp"]', c && c.id);
  if (!c) return;
  legalFiles($('#lcfiles', d), 'case', c.id, { del: true });
  poaUsesBox($('#lcpoa', d), 'case_id', c.id);
  if ($('#lcexe', d)) $('#lcexe', d).onclick = () => { d.close(); legalExec(c); };
  if ($('#lclab', d)) $('#lclab', d).onclick = () => { d.close(); legalLaborFile(c); };
}

/* ---------- 14. powers of attorney used in a case / contract / matter ---------- */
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
// the power of attorney window: where it is used and its documents
async function legalPoaExtras(d, p) {
  if (!p) return;
  const el = $('#lpuse', d); legalFiles($('#lpfiles', d), 'poa', p.id, { del: true });
  const us = await db.get('legal_poa_uses', { poa_id: 'eq.' + p.id, order: 'used_on' }).catch(() => []);
  const [cs, ms] = await Promise.all([db.get('legal_cases', { company_id: 'eq.' + S.cid, select: 'id,no,title,status' }).catch(() => []), db.get('legal_matters', { company_id: 'eq.' + S.cid, select: 'id,no,title' }).catch(() => [])]);
  if (el) el.innerHTML = `<h3 style="margin-bottom:4px">${esc(tr('استُخدمت في'))}</h3>${us.map(u => { const c = cs.find(x => x.id === u.case_id), m = ms.find(x => x.id === u.matter_id);
    return `<div class="small">• ${c ? esc(tr('قضية')) + ` <span class="num">${esc(c.no)}</span> ${esc(uT(c.title))}` : m ? esc(tr('مسألة')) + ` <span class="num">${esc(m.no)}</span> ${esc(uT(m.title))}` : esc(tr('عقد'))} · <span class="num">${esc(u.used_on)}</span></div>`; }).join('') || `<p class="muted small">${esc(tr('لم تُستخدم بعد'))}</p>`}`;
}

/* ---------- 12. execution and collection of a case ---------- */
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

/* ---------- 13. the labour case defence file (printable) ---------- */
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

/* ---------- 2. matters ---------- */
LEGAL_TABS2.matters = async (box, { em }) => {
  const [ms, ppl, pts, tm] = await Promise.all([db.get('legal_matters', { company_id: 'eq.' + S.cid, order: 'created_at.desc' }), legalPeople(), lgPartiesGet(),
    db.get('legal_time', { company_id: 'eq.' + S.cid, matter_id: 'not.is.null', select: 'matter_id,amount,hours' }).catch(() => [])]);
  const spent = m => tm.filter(t => t.matter_id === m.id).reduce((s, t) => s + +(t.amount || 0), 0);
  const form = m => { const d = dlg(m ? m.no + ' · ' + uT(m.title) : tr('مسألة قانونية جديدة'), `<div class="fg">${field('عنوان المسألة', inp('title', m ? m.title : '', 'maxlength="200" required'), 'wide')}
      ${field('النوع', lgSel('kind', LM_KIND, m ? m.kind : 'transaction'))}${field('الحالة', lgSel('st', LM_ST, m ? m.status : 'open'))}${field('الأولوية', lgSel('pri', LPRI, m ? m.priority : 'normal'))}
      ${field('الطرف الآخر أو الجهة', inp('cp', m ? m.counterparty || '' : '', 'maxlength="200"'))}${field('العميل أو المورد', `<select name="party">${none(m ? m.party_id : '')}${pts.map(p => opt(p.id, uN(p.name), m ? m.party_id : '')).join('')}</select>`)}
      ${field('الموظف المعني', `<select name="emp">${none(m ? m.employee_id : '')}${Object.values(em).map(e => opt(e.id, uT(e.full_name) + ' (' + e.emp_no + ')', m ? m.employee_id : '')).join('')}</select>`)}
      ${field('المسؤول في الفريق', lgPeopleSel('own', ppl, m ? m.owner_user : ''))}${field('المحامي', inp('law', m ? m.lead_lawyer || '' : '', 'maxlength="150"'))}${field('مكتب المحاماة', inp('firm', m ? m.firm || '' : '', 'maxlength="150"'))}
      ${field('الميزانية', inp('bud', m ? m.budget || '' : '', 'type="number" min="0" step="0.01"'))}${field('تاريخ الفتح', lgDate('op', m ? m.opened_on : today()))}${field('التاريخ المستهدف', lgDate('tg', m ? m.target_on : ''))}
      ${field('الوصف', lgTxt('desc', m ? m.description : '', 3, 4000), 'wide')}${field('النتيجة', lgTxt('out', m ? m.outcome : '', 2), 'wide')}${conflictBtn()}${confBox(m)}
      ${m ? `<div class="wide" id="lmtasks"></div><div class="wide" id="lmtime"></div><div class="wide" id="lmpoa"></div><div class="wide" id="lmfiles"></div>` : ''}</div>`,
    async f => { const row = { title: f.title.trim(), kind: f.kind, status: f.st, priority: f.pri, counterparty: blank(f.cp), party_id: blank(f.party), employee_id: blank(f.emp), owner_user: blank(f.own),
        lead_lawyer: blank(f.law), firm: blank(f.firm), budget: blank(f.bud), opened_on: f.op || today(), target_on: blank(f.tg), description: blank(f.desc), outcome: blank(f.out), confidential: !!f.conf };
      if (m) await db.upd('legal_matters', { id: 'eq.' + m.id }, row); else await db.ins('legal_matters', Object.assign(row, { company_id: S.cid })); }, { wide: true });
    conflictBind(d, '[name="cp"]', m && m.id);
    if (m) { legalWall($('#lwall', d), 'matter', m, ppl); matterTasks($('#lmtasks', d), m, ppl); matterTime($('#lmtime', d), 'matter_id', m); poaUsesBox($('#lmpoa', d), 'matter_id', m.id); legalFiles($('#lmfiles', d), 'matter', m.id, { del: true }); }
    return d; };
  box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('المسائل القانونية غير القضائية'))} <span class="badge num">${ms.length}</span></h2><button class="btn pri" id="lmnew">${esc(tr('+ مسألة'))}</button></div>
    <p class="muted small" style="margin-top:0">${esc(tr('الصفقات والتأسيس والتراخيص والتحقيقات الداخلية: بمهامها ومسؤوليها وساعاتها وتكاليفها ومستنداتها.'))}</p>
    ${tbl([{ t: 'المسألة', h: m => `<span class="num">${esc(m.no)}</span> <b>${esc(uT(m.title))}</b>${confB(m)}<div class="small muted">${esc(tr(LM_KIND[m.kind]))}${m.counterparty ? ' · ' + esc(uT(m.counterparty)) : ''}</div>` },
      { t: 'الأولوية', h: m => `<span class="badge ${m.priority === 'high' ? 'bad' : ''}">${esc(tr(LPRI[m.priority]))}</span>` },
      { t: 'المستهدف', h: m => fdate(m.target_on) + lgLate(m.target_on, m.status === 'closed') }, { t: 'التكلفة', r: 1, h: m => money(spent(m)) + (m.budget ? `<div class="small muted">${esc(tr('من'))} ${money(m.budget)}</div>` : '') },
      { t: 'الحالة', h: m => `<span class="badge ${m.status === 'closed' ? '' : 'wait'}">${esc(tr(LM_ST[m.status]))}</span>` }], ms, { onRow: true, empty: 'لا توجد مسائل' })}</div>`;
  $('#lmnew', box).onclick = () => form(null); bindRows(box, ms, form);
};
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

/* ---------- 3. the compliance calendar ---------- */
LEGAL_TABS2.calendar = async (box, ctx, q) => {
  const days = +((q && q.get && q.get('d')) || 90), from = lgPlus(today(), -7), to = lgPlus(today(), days);
  const [ev, obs, ppl, ents, cds] = await Promise.all([db.rpc('legal_calendar', { p_company: S.cid, p_from: from, p_to: to }), db.get('legal_obligations', { company_id: 'eq.' + S.cid, order: 'due_on', limit: 500 }),
    legalPeople(), db.get('legal_entities', { company_id: 'eq.' + S.cid, select: 'id,name' }).catch(() => []), db.rpc('cdoc_brief', { p_company: S.cid }).catch(() => [])]);
  // 0318: an obligation linked to a company document (CR, licence) takes its date from it and is alerted once, as the document
  const cdn = d => coDocName(d) + (d.expiry_date ? ' · ' + d.expiry_date : '');
  const open = obs.filter(o => o.status === 'open'), done = obs.filter(o => o.status !== 'open').reverse().slice(0, 30);
  const form = o => { const ro = o && o.status !== 'open'; const d = dlg(o ? uT(o.title) : tr('التزام نظامي جديد'), `<div class="fg">${field('الالتزام', inp('title', o ? o.title : '', 'maxlength="200" required' + (ro ? ' readonly' : '')), 'wide')}
      ${field('التصنيف', lgSel('cat', LOB_CAT, o ? o.category : 'license'))}${field('الجهة', inp('auth', o ? o.authority || '' : '', 'maxlength="150"'))}${field('الرقم المرجعي', inp('ref', o ? o.ref_no || '' : '', 'maxlength="80" dir="ltr"'))}
      ${field('الكيان', `<select name="ent">${none(o ? o.entity_id : '')}${ents.map(e => opt(e.id, uN(e.name), o ? o.entity_id : '')).join('')}</select>`)}
      ${field('مستند المنشأة المرتبط (السجل أو الرخصة)', `<select name="cdoc">${none(o ? o.company_doc_id || '' : '')}${cds.map(x => opt(x.id, cdn(x), o ? o.company_doc_id || '' : '')).join('')}</select>`, 'wide')}
      ${field('المسؤول', lgPeopleSel('own', ppl, o ? o.owner_user : ''))}${field('الموعد', `<input type="date" name="due" value="${esc(o ? o.due_on : '')}">`)}
      ${field('التكرار', `<select name="rep"><option value="">${esc(tr('مرة واحدة'))}</option>${[1, 3, 6, 12, 24, 36, 60].map(n => opt(String(n), tr('كل') + ' ' + n + ' ' + tr('شهر'), o && o.every_months ? String(o.every_months) : '')).join('')}</select>`)}
      ${field('التذكير قبل (أيام)', inp('rem', o ? (o.remind_days || []).join(', ') : '30, 7, 1', 'dir="ltr" maxlength="40"'))}${field('ملاحظات', lgTxt('notes', o ? o.notes : '', 2, 1000), 'wide')}
      ${o && o.status !== 'open' ? `<div class="wide note ok small">${esc(tr(o.status === 'done' ? 'أُنجز' : 'لا حاجة'))} <span class="num">${esc(o.done_on || '')}</span> · ${esc(o.done_by_name || '')}${o.done_note ? ' · ' + esc(uN(o.done_note)) : ''}</div>` : ''}
      ${o && o.status === 'open' ? `<div class="wide row" style="gap:6px"><button type="button" class="btn pri sm" id="lobd">${esc(tr('تم الإنجاز'))}</button><button type="button" class="btn sm" id="lobs">${esc(tr('لا حاجة هذه المرة'))}</button></div>` : ''}
      ${o ? `<div class="wide" id="lobf"></div>` : ''}</div>`,
    async f => { if (ro) return; const rem = String(f.rem || '').split(/[,،\s]+/).filter(Boolean).map(Number);
      if (rem.some(n => !Number.isInteger(n) || n < 0 || n > 365)) throw new Error(tr('أيام التذكير أرقام بين 0 و365'));
      const row = { title: f.title.trim(), category: f.cat, authority: blank(f.auth), ref_no: blank(f.ref), entity_id: blank(f.ent), owner_user: blank(f.own), owner_name: f.own ? (ppl.find(p => p.id === f.own) || {}).name : null,
        due_on: f.due || (cds.find(x => x.id === f.cdoc) || {}).expiry_date || null, every_months: blank(f.rep) ? +f.rep : null, remind_days: rem, notes: blank(f.notes), company_doc_id: blank(f.cdoc) };
      if (!row.due_on) throw new Error(tr('حدد الموعد'));
      if (o) await db.upd('legal_obligations', { id: 'eq.' + o.id }, row); else await db.ins('legal_obligations', Object.assign(row, { company_id: S.cid })); }, { wide: true });
    if (o) { legalFiles($('#lobf', d), 'obligation', o.id, { proof: true, add: o.status === 'open' });
      const act = (fn, msg) => async () => { const n = prompt(tr(msg)); if (n === null) return; try { await db.rpc(fn, { p_id: o.id, p_note: n }); d.close(); toast(tr('تم الحفظ')); route(); } catch (e) { toast(e.message); } };
      if ($('#lobd', d)) { $('#lobd', d).onclick = act('legal_obligation_done', 'رقم الإيصال أو المرجع أو وصف الدليل (أو أرفق الدليل أولا)'); $('#lobs', d).onclick = act('legal_obligation_skip', 'سبب عدم الحاجة'); } }
    return d; };
  const byMonth = {}; ev.forEach(x => (byMonth[String(x.date).slice(0, 7)] = byMonth[String(x.date).slice(0, 7)] || []).push(x));
  box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:8px"><h2>${esc(tr('تقويم الامتثال والمواعيد القانونية'))}</h2>
      <div class="row" style="gap:6px">${[30, 90, 180, 365].map(n => `<a class="btn sm${n === days ? ' pri' : ''}" href="#/legal?t=calendar&d=${n}">${esc(arCount(n, 'يوم'))}</a>`).join('')}</div></div>
    <p class="muted small" style="margin-top:0">${esc(tr('كل المواعيد يدخلها الفريق القانوني أو تأتي من سجلات المنشأة: الجلسات والوكالات والعقود ومستندات المنشأة والملكية الفكرية والإنذارات.'))}</p>
    ${Object.keys(byMonth).sort().map(mo => `<h3>${esc(mo)}</h3>${byMonth[mo].map(x => `<div class="row small" style="gap:8px;border-bottom:1px solid var(--line);padding:5px 0;flex-wrap:wrap"><span class="num" style="min-width:86px">${esc(String(x.date).slice(0, 10))}</span>
        <span class="badge ${x.kind === 'obligation' ? 'wait' : ''}">${esc(tr(LCAL[x.kind] || x.kind))}</span><b>${esc(uT(x.title) || '')}</b>${x.sub ? `<span class="muted">${esc(x.sub)}</span>` : ''}${x.owner ? `<span class="muted">· ${esc(x.owner)}</span>` : ''}${x.late ? ` <span class="badge bad">${esc(tr('متأخر'))}</span>` : ''}</div>`).join('')}`).join('')
      || `<p class="muted">${esc(tr('لا مواعيد في هذه الفترة'))}</p>`}</div>
    <div class="card" style="margin-top:14px"><div class="row" style="justify-content:space-between"><h2>${esc(tr('الالتزامات النظامية الدورية'))} <span class="badge num">${open.length}</span></h2><button class="btn pri" id="lobn">${esc(tr('+ التزام'))}</button></div>
      <p class="muted small" style="margin-top:0">${esc(tr('تجديد التراخيص والإيداعات والعلامات وتحديث البيانات لدى الجهات: بمسؤول وتكرار وتذكير متدرج، ويُغلق الالتزام بدليل الإنجاز.'))} ${esc(tr('السجل التجاري والرخص التي لها مستند تُسجَّل في «مستندات المنشأة» وتظهر في التقويم أعلاه تلقائيا، فلا تكررها هنا.'))} <a href="#/companydocs">${esc(tr('مستندات المنشأة'))}</a></p>
      ${tbl([{ t: 'الالتزام', h: o => `<b>${esc(uT(o.title))}</b><div class="small muted">${esc(tr(LOB_CAT[o.category]))}${o.authority ? ' · ' + esc(o.authority) : ''}</div>` }, { t: 'الموعد', h: o => fdate(o.due_on) + (o.company_doc_id ? ` <a class="small" href="#/companydocs" data-stop>${esc(tr('من مستندات المنشأة'))}</a>` : lgLate(o.due_on)) },
        { t: 'المسؤول', h: o => esc(uN(o.owner_name) || '—') }, { t: 'التكرار', h: o => o.every_months ? esc(tr('كل')) + ` <span class="num">${o.every_months}</span> ` + esc(tr('شهر')) : '—' }], open, { onRow: true, empty: 'لا توجد التزامات' })}
      ${done.length ? `<h3>${esc(tr('آخر ما أُنجز'))}</h3>${tbl([{ t: 'الالتزام', h: o => esc(uT(o.title)) }, { t: 'أُنجز في', h: o => fdate(o.done_on) }, { t: 'الدليل', h: o => esc(uN(o.done_note) || '—') }], done, { onRow: true, search: false })}` : ''}</div>`;
  $('#lobn', box).onclick = () => form(null); const cards = $$('.card', box); bindRows(cards[1], open, form); bindRows(cards[1], done, form);
};

/* ---------- 4. legal entities ---------- */
LEGAL_TABS2.entities = async box => {
  // «زائدة» 2026-12-22: the company's own commercial register dates live in «مستندات المنشأة» (one record, one reminder); the entity of
  // the company itself shows them from there. Other entities (subsidiaries, sister companies) keep their own dates here.
  const [es, crd] = await Promise.all([db.get('legal_entities', { company_id: 'eq.' + S.cid, order: 'is_self.desc,name' }),
    db.rpc('cdoc_brief', { p_company: S.cid }).catch(() => [])]);
  const cr0 = crd.filter(d => d.doc_type === 'cr' && !d.branch_id)[0] || null;   // cdoc_brief: by type, the latest expiry first
  const form = e => { const self = e ? e.is_self : !es.some(x => x.is_self); const c = S.company || {};
    const d = dlg(e ? uN(e.name) : tr('كيان جديد'), `<div class="fg">${field('اسم الكيان', inp('name', e ? e.name : self ? c.name || '' : '', 'maxlength="200" required'), 'wide')}
      <label class="row small" style="gap:6px"><input type="checkbox" name="self" style="width:auto" ${self ? 'checked' : ''}> ${esc(tr('هذه المنشأة نفسها'))}</label>
      ${field('الشكل النظامي', lgSel('form', LE_FORM, e ? e.legal_form : 'llc'))}${field('الحالة', lgSel('st', LE_ST, e ? e.status : 'active'))}
      ${field('السجل التجاري', inp('cr', e ? e.cr_no || '' : self ? c.cr_no || '' : '', 'maxlength="30" dir="ltr"'))}${field('الرقم الموحد', inp('un', e ? e.unified_no || '' : '', 'maxlength="30" dir="ltr"'))}
      ${self ? `<div class="wide small note">${esc(tr('تاريخا إصدار السجل التجاري للمنشأة وانتهائه في «مستندات المنشأة»، ومنها التنبيه'))}: ${cr0 ? `${fdate(cr0.issue_date)} → <b>${fdate(cr0.expiry_date)}</b>` : esc(tr('لم يُسجل بعد'))} · <a href="#/companydocs">${esc(tr('مستندات المنشأة'))}</a></div>`
        : field('تاريخ إصدار السجل', lgDate('cri', e ? e.cr_issued_on : '')) + field('تاريخ انتهاء السجل', lgDate('cre', e ? e.cr_expires_on : ''))}${field('تاريخ التأسيس', lgDate('inc', e ? e.incorporated_on : ''))}
      ${field('رأس المال', inp('cap', e ? e.capital || '' : '', 'type="number" min="0" step="0.01"'))}${field('رأس المال المدفوع', inp('paid', e ? e.paid_capital || '' : '', 'type="number" min="0" step="0.01"'))}${field('عدد الحصص أو الأسهم', inp('sh', e ? e.shares_count || '' : '', 'type="number" min="1" step="1"'))}
      ${field('الدولة', inp('ctry', e ? e.country : 'SA', 'maxlength="60"'))}${field('العنوان المسجل', inp('addr', e ? e.address || '' : '', 'maxlength="300"'), 'wide')}${field('ملاحظات', lgTxt('notes', e ? e.notes : '', 2), 'wide')}
      ${e ? `<div class="wide" id="lepeople"></div><div class="wide" id="leev"></div>${e.is_self ? '<div class="wide" id="lebr"></div>' : ''}<div class="wide" id="lefiles"></div>` : ''}</div>`,
    async f => { const row = { name: f.name.trim(), is_self: !!f.self, legal_form: f.form, status: f.st, cr_no: blank(f.cr), unified_no: blank(f.un), cr_issued_on: blank(f.cri), cr_expires_on: blank(f.cre), incorporated_on: blank(f.inc),
        capital: blank(f.cap), paid_capital: blank(f.paid), shares_count: blank(f.sh), country: f.ctry || 'SA', address: blank(f.addr), notes: blank(f.notes) };
      if (self) { delete row.cr_issued_on; delete row.cr_expires_on; }   // kept in «مستندات المنشأة»
      if (e) await db.upd('legal_entities', { id: 'eq.' + e.id }, row); else await db.ins('legal_entities', Object.assign(row, { company_id: S.cid })); }, { wide: true });
    if (e) { entityPeople($('#lepeople', d), e); entityEvents($('#leev', d), e); legalFiles($('#lefiles', d), 'entity', e.id, { del: true });
      if ($('#lebr', d)) db.get('branches', { company_id: 'eq.' + S.cid, select: 'code,name,city,cr_sub', order: 'code' }).then(bs => { $('#lebr', d).innerHTML = `<h3 style="margin-bottom:4px">${esc(tr('الفروع وسجلاتها'))}</h3>`
        + (bs.map(b => `<div class="small">• <span class="num">${esc(b.code)}</span> ${esc(uN(b.name))}${b.city ? ' · ' + esc(b.city) : ''} · ${esc(tr('السجل الفرعي'))} <span class="num" dir="ltr">${esc(b.cr_sub || '—')}</span></div>`).join('') || `<p class="muted small">${esc(tr('لا توجد فروع'))}</p>`); }).catch(() => {}); }
    return d; };
  box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('سجل الكيانات القانونية'))}</h2><button class="btn pri" id="lenew">${esc(tr('+ كيان'))}</button></div>
    <p class="muted small" style="margin-top:0">${esc(tr('رأس المال والشركاء وحصصهم، والمديرون والمفوضون بالتوقيع وحدودهم، والمستفيد الحقيقي، وعقد التأسيس وتعديلاته. متطلبات سجل المستفيد الحقيقي تُراجع في نظام الشركات ولوائحه لدى وزارة التجارة.'))}</p>
    ${tbl([{ t: 'الكيان', h: e => `<b>${esc(uN(e.name))}</b>${e.is_self ? ` <span class="badge ok">${esc(tr('المنشأة'))}</span>` : ''}<div class="small muted">${esc(tr(LE_FORM[e.legal_form]))}</div>` },
      { t: 'السجل التجاري', h: e => `<span class="num" dir="ltr">${esc(e.cr_no || '—')}</span>` }, { t: 'رأس المال', r: 1, h: e => e.capital ? money(e.capital) : '—' },
      { t: 'ينتهي السجل', h: e => e.is_self ? (cr0 ? fdate(cr0.expiry_date) + lgLate(cr0.expiry_date) : '—') + ` <a class="small" href="#/companydocs" data-stop>${esc(tr('من مستندات المنشأة'))}</a>` : fdate(e.cr_expires_on) + lgLate(e.cr_expires_on) }, { t: 'الحالة', h: e => esc(tr(LE_ST[e.status])) }], es, { onRow: true, empty: 'لا توجد كيانات' })}</div>`;
  $('#lenew', box).onclick = () => form(null); bindRows(box, es, form);
};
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

/* ---------- 5. intellectual property ---------- */
LEGAL_TABS2.ip = async box => {
  const [ips, ents, pj9] = await Promise.all([db.get('legal_ip', { company_id: 'eq.' + S.cid, order: 'expires_on.nullslast' }), db.get('legal_entities', { company_id: 'eq.' + S.cid, select: 'id,name' }).catch(() => []), db.rpc('proj_pick', { p_company: S.cid }).catch(() => [])]);
  const soon = i => i.expires_on && !['abandoned', 'rejected', 'expired'].includes(i.status) && i.expires_on <= lgPlus(today(), i.remind_days);
  const form = i => { const d = dlg(i ? uT(i.title) : tr('حق ملكية فكرية جديد'), `<div class="fg">${field('الاسم أو العلامة', inp('title', i ? i.title : '', 'maxlength="200" required'), 'wide')}
      ${field('النوع', lgSel('kind', LIP_KIND, i ? i.kind : 'trademark'))}${field('الحالة', lgSel('st', LIP_ST, i ? i.status : 'filed'))}
      ${field('المالك (الكيان)', `<select name="ent">${none(i ? i.entity_id : '')}${ents.map(e => opt(e.id, uN(e.name), i ? i.entity_id : '')).join('')}</select>`)}${field('اسم المالك كما في الشهادة', inp('own', i ? i.owner_name || '' : '', 'maxlength="200"'))}
      ${field('رقم الإيداع', inp('fno', i ? i.filing_no || '' : '', 'maxlength="60" dir="ltr"'))}${field('رقم التسجيل', inp('rno', i ? i.reg_no || '' : '', 'maxlength="60" dir="ltr"'))}${field('الفئات', inp('cls', i ? i.classes || '' : '', 'maxlength="200" dir="ltr"'))}
      ${field('الدولة', inp('ctry', i ? i.country : 'SA', 'maxlength="60"'))}${field('الجهة', inp('auth', i ? i.authority || '' : '', 'maxlength="150"'))}${field('الوكيل', inp('agent', i ? i.agent || '' : '', 'maxlength="150"'))}
      ${field('تاريخ الإيداع', lgDate('fd', i ? i.filed_on : ''))}${field('تاريخ التسجيل', lgDate('rd', i ? i.registered_on : ''))}${field('تاريخ انتهاء الحماية', lgDate('ex', i ? i.expires_on : ''))}
      ${field('التذكير قبل (أيام)', inp('rem', i ? i.remind_days : 90, 'type="number" min="0" max="730"'))}${pj9.length ? field('المشروع أو البحث الذي نتج عنه', `<select name="pj">${none(i ? i.project_id || '' : '')}${pj9.map(x => opt(x.id, x.no + ' · ' + uN(x.name), i ? i.project_id || '' : '')).join('')}</select>`) : ''}${field('المعارضات', lgTxt('opp', i ? i.opposition : '', 2), 'wide')}${field('ملاحظات', lgTxt('notes', i ? i.notes : '', 2), 'wide')}
      ${i ? '<div class="wide" id="lipf"></div>' : ''}</div>`,
    async f => { const row = { title: f.title.trim(), kind: f.kind, status: f.st, entity_id: blank(f.ent), owner_name: blank(f.own), filing_no: blank(f.fno), reg_no: blank(f.rno), classes: blank(f.cls), country: f.ctry || 'SA',
        authority: blank(f.auth), agent: blank(f.agent), filed_on: blank(f.fd), registered_on: blank(f.rd), expires_on: blank(f.ex), remind_days: +f.rem || 0, opposition: blank(f.opp), notes: blank(f.notes) };
      if (f.pj !== undefined) row.project_id = blank(f.pj);   // 0309
      if (i) await db.upd('legal_ip', { id: 'eq.' + i.id }, row); else await db.ins('legal_ip', Object.assign(row, { company_id: S.cid })); }, { wide: true });
    if (i) legalFiles($('#lipf', d), 'ip', i.id, { del: true }); return d; };
  box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('سجل الملكية الفكرية'))}</h2><button class="btn pri" id="lipn">${esc(tr('+ حق'))}</button></div>
    <p class="muted small" style="margin-top:0">${esc(tr('العلامات التجارية وبراءات الاختراع والتصاميم وحقوق المؤلف والنطاقات. التواريخ من شهادة التسجيل لدى الجهة المختصة.'))}</p>
    ${tbl([{ t: 'الحق', h: i => `<b>${esc(uT(i.title))}</b><div class="small muted">${esc(tr(LIP_KIND[i.kind]))}${i.classes ? ' · ' + esc(i.classes) : ''}</div>` }, { t: 'رقم التسجيل', h: i => `<span class="num" dir="ltr">${esc(i.reg_no || i.filing_no || '—')}</span>` },
      { t: 'تنتهي الحماية', h: i => fdate(i.expires_on) + (soon(i) ? ` <span class="badge ${i.expires_on < today() ? 'bad' : 'wait'}">${esc(tr(i.expires_on < today() ? 'منتهية' : 'جدّد قريبا'))}</span>` : '') },
      { t: 'الحالة', h: i => `<span class="badge ${i.status === 'registered' ? 'ok' : i.status === 'opposed' ? 'bad' : ''}">${esc(tr(LIP_ST[i.status]))}</span>` }], ips, { onRow: true, empty: 'لا توجد حقوق مسجلة' })}</div>`;
  $('#lipn', box).onclick = () => form(null); bindRows(box, ips, form);
};

/* ---------- 10. notices in and out ---------- */
LEGAL_TABS2.notices = async (box, { em }) => {
  const [ns, pts, cs] = await Promise.all([db.get('legal_notices', { company_id: 'eq.' + S.cid, order: 'notice_date.desc', limit: 500 }), lgPartiesGet(), db.get('legal_cases', { company_id: 'eq.' + S.cid, select: 'id,no,title', order: 'created_at.desc' }).catch(() => [])]);
  const form = n => { const d = dlg(n ? n.no + ' · ' + uT(n.subject) : tr('إنذار أو خطاب رسمي'), `<div class="fg">${field('الموضوع', inp('sub', n ? n.subject : '', 'maxlength="200" required'), 'wide')}
      ${field('الاتجاه', `<select name="dir">${opt('out', tr('صادر منا'), n ? n.direction : 'out')}${opt('in', tr('وارد إلينا'), n ? n.direction : 'out')}</select>`)}${field('الطرف الآخر', inp('cp', n ? n.counterparty || '' : '', 'maxlength="200"'))}
      ${field('العميل أو المورد', `<select name="party">${none(n ? n.party_id : '')}${pts.map(p => opt(p.id, uN(p.name), n ? n.party_id : '')).join('')}</select>`)}
      ${field('الموظف', `<select name="emp">${none(n ? n.employee_id : '')}${Object.values(em).map(e => opt(e.id, uT(e.full_name) + ' (' + e.emp_no + ')', n ? n.employee_id : '')).join('')}</select>`)}
      ${field('القضية', `<select name="case">${none(n ? n.case_id : '')}${cs.map(c => opt(c.id, c.no + ' · ' + uT(c.title), n ? n.case_id : '')).join('')}</select>`)}
      ${field('تاريخ الإنذار', `<input type="date" name="dt" value="${esc(n ? n.notice_date : today())}" required>`)}${field('طريقة التبليغ', lgSel('m', LN_METHOD, n ? n.method : 'registered_mail'))}
      ${field('إثبات التبليغ', inp('proof', n ? n.proof_ref || '' : '', 'maxlength="150"'))}${field('موعد الرد (يحدده الفريق)', lgDate('due', n ? n.response_due : ''))}
      ${field('الحالة', lgSel('st', LN_ST, n ? n.status : 'open'))}${field('تاريخ الرد', lgDate('rd', n ? n.responded_on : ''))}
      ${field('نص الإنذار', lgTxt('body', n ? n.body : '', 5, 8000), 'wide')}${field('الرد', lgTxt('resp', n ? n.response : '', 3, 4000), 'wide')}${conflictBtn()}
      ${n ? `<div class="wide"><button type="button" class="btn sm" id="lnpr">${esc(tr('طباعة'))}</button></div><div class="wide" id="lnf"></div>` : ''}</div>`,
    async f => { const row = { subject: f.sub.trim(), direction: f.dir, counterparty: blank(f.cp), party_id: blank(f.party), employee_id: blank(f.emp), case_id: blank(f.case), notice_date: f.dt, method: f.m,
        proof_ref: blank(f.proof), response_due: blank(f.due), status: f.st, responded_on: blank(f.rd), body: blank(f.body), response: blank(f.resp) };
      if (n) await db.upd('legal_notices', { id: 'eq.' + n.id }, row); else await db.ins('legal_notices', Object.assign(row, { company_id: S.cid })); }, { wide: true });
    conflictBind(d, '[name="cp"]', null);
    if (n) { legalFiles($('#lnf', d), 'notice', n.id, { del: true });
      $('#lnpr', d).onclick = () => { const x = document.createElement('div'); x.innerHTML = `<p>${esc(tr('التاريخ'))}: <span class="num">${esc(n.notice_date)}</span> · ${esc(tr('الرقم'))}: <span class="num">${esc(n.no)}</span></p>
        <p>${esc(tr('إلى'))}: <b>${esc(uT(n.counterparty) || '')}</b></p><h3>${esc(tr('الموضوع'))}: ${esc(uT(n.subject))}</h3><div style="white-space:pre-wrap">${esc(uT(n.body) || '')}</div>`; printBlock(x, n.subject); }; }
    return d; };
  box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('سجل الإنذارات والمراسلات الرسمية'))}</h2><button class="btn pri" id="lnnew">${esc(tr('+ إنذار'))}</button></div>
    <p class="muted small" style="margin-top:0">${esc(tr('الوارد والصادر بتاريخه وطريقة تبليغه وإثباته، وموعد الرد الذي يحدده الفريق القانوني، مربوطا بالعقد أو القضية.'))}</p>
    ${tbl([{ t: 'الإنذار', h: n => `<span class="num">${esc(n.no)}</span> <b>${esc(uT(n.subject))}</b><div class="small muted">${esc(tr(n.direction === 'in' ? 'وارد' : 'صادر'))}${n.counterparty ? ' · ' + esc(uT(n.counterparty)) : ''}</div>` },
      { t: 'التاريخ', h: n => fdate(n.notice_date) + `<div class="small muted">${esc(tr(LN_METHOD[n.method]))}</div>` }, { t: 'موعد الرد', h: n => fdate(n.response_due) + lgLate(n.response_due, n.status !== 'open') },
      { t: 'الحالة', h: n => `<span class="badge ${n.status === 'open' ? 'wait' : 'ok'}">${esc(tr(LN_ST[n.status]))}</span>` }], ns, { onRow: true, empty: 'لا توجد إنذارات' })}</div>`;
  $('#lnnew', box).onclick = () => form(null); bindRows(box, ns, form);
};

/* ---------- 6. legal hold ---------- */
LEGAL_TABS2.holds = async (box, { em }) => {
  const [hs, ns, pts, cs, ms] = await Promise.all([db.get('legal_holds', { company_id: 'eq.' + S.cid, order: 'issued_at.desc' }), db.get('legal_hold_notices', { company_id: 'eq.' + S.cid }).catch(() => []), lgPartiesGet(),
    db.get('legal_cases', { company_id: 'eq.' + S.cid, select: 'id,no,title', order: 'created_at.desc' }).catch(() => []), db.get('legal_matters', { company_id: 'eq.' + S.cid, select: 'id,no,title' }).catch(() => [])]);
  const emps = Object.values(em), multi = (n, rows, lab) => `<select name="${n}" multiple size="5" style="min-height:110px">${rows.map(r => opt(r.id, lab(r), '')).join('')}</select>`;
  const pick = (d, n) => [...$(`[name="${n}"]`, d).selectedOptions].map(o => o.value);
  const issue = () => { const d = modal(tr('حجز قانوني جديد'), `<div class="fg">${field('العنوان', inp('title', '', 'maxlength="200" required'), 'wide')}${field('السبب (للفريق القانوني فقط)', lgTxt('reason', '', 2), 'wide')}
      ${field('القضية', `<select name="case"><option value="">—</option>${cs.map(c => opt(c.id, c.no + ' · ' + uT(c.title), '')).join('')}</select>`)}${field('المسألة', `<select name="matter"><option value="">—</option>${ms.map(m => opt(m.id, m.no + ' · ' + uT(m.title), '')).join('')}</select>`)}
      ${field('سجلات الموظفين المحجوزة', multi('emps', emps, e => e.full_name + ' (' + e.emp_no + ')'))}${field('العملاء والموردون المحجوزون', multi('pts', pts, p => p.name))}
      ${field('من تاريخ', lgDate('from', ''))}${field('إلى تاريخ', lgDate('to', ''))}
      ${field('أمناء الحفظ (يصلهم إشعار)', multi('cus', emps, e => e.full_name + ' (' + e.emp_no + ')'))}${field('تعليمات الحفظ لأمناء الحفظ', lgTxt('note', '', 3), 'wide')}
      <label class="row small wide" style="gap:6px"><input type="checkbox" name="pause" style="width:auto" checked> ${esc(tr('إيقاف الحذف التلقائي لمدد الحفظ أثناء الحجز'))}</label>
      <p class="muted small wide">${esc(tr('أثناء الحجز لا تُحذف سجلات الموظفين والأطراف المحددين ولا مستندات القضية أو المسألة، حتى يرفعه الفريق القانوني. اضغط Ctrl أو ⌘ لاختيار أكثر من اسم.'))}</p></div>`,
    { wide: true, ok: tr('إصدار الحجز'), onOk: async (f, dd) => { await db.rpc('legal_hold_issue', { p_company: S.cid, p: { title: f.title, reason: f.reason, case: blank(f.case), matter: blank(f.matter), employees: pick(dd, 'emps'), parties: pick(dd, 'pts'),
        custodians: pick(dd, 'cus'), from: blank(f.from), to: blank(f.to), note: f.note, pause_retention: !!f.pause } }); toast(tr('صدر الحجز القانوني')); route(); } }); return d; };
  const view = h => { const nn = ns.filter(x => x.hold_id === h.id), en = id => (em[id] || {}).full_name || '—';
    const d = modal(h.no + ' · ' + uT(h.title), `<p class="small" style="margin-top:0"><span class="badge ${h.status === 'active' ? 'bad' : ''}">${esc(tr(h.status === 'active' ? 'ساري' : 'مرفوع'))}</span> · ${esc(h.issued_by_name || '')} · <span class="num">${esc(saT(h.issued_at).slice(0, 10))}</span>${h.released_at ? ` · ${esc(tr('رُفع'))} <span class="num">${esc(saT(h.released_at).slice(0, 10))}</span> ${esc(h.release_note || '')}` : ''}</p>
      ${h.reason ? `<p style="white-space:pre-wrap">${esc(uN(h.reason))}</p>` : ''}
      <p class="small">${esc(tr('الموظفون'))}: ${h.employee_ids.map(en).map(esc).join('، ') || '—'}<br>${esc(tr('الأطراف'))}: ${h.party_ids.map(id => (pts.find(p => p.id === id) || {}).name || '—').map(esc).join('، ') || '—'}
        ${h.case_id ? `<br>${esc(tr('القضية'))}: ${esc((cs.find(c => c.id === h.case_id) || {}).no || '')}` : ''}${h.matter_id ? `<br>${esc(tr('المسألة'))}: ${esc((ms.find(m => m.id === h.matter_id) || {}).no || '')}` : ''}
        ${h.date_from || h.date_to ? `<br>${esc(tr('الفترة'))}: <span class="num">${esc(h.date_from || '…')} – ${esc(h.date_to || '…')}</span>` : ''}${h.pause_retention ? `<br>${esc(tr('الحذف التلقائي متوقف'))}` : ''}</p>
      <h3>${esc(tr('إشعارات أمناء الحفظ'))}</h3>${nn.map(x => `<div class="small">• ${esc(en(x.employee_id))} · ${x.acknowledged_at ? `<span class="badge ok">${esc(tr('اطّلع'))}</span> <span class="num">${esc(saT(x.acknowledged_at).slice(0, 10))}</span>` : `<span class="badge wait">${esc(tr('لم يطّلع بعد'))}</span>`}</div>`).join('') || `<p class="muted small">${esc(tr('لا يوجد'))}</p>`}
      <div id="lhf"></div>${h.status === 'active' ? `<button type="button" class="btn danger" id="lhrel" style="margin-top:10px">${esc(tr('رفع الحجز'))}</button>` : ''}`, { wide: true });
    legalFiles($('#lhf', d), 'hold', h.id, { add: h.status === 'active' });
    if ($('#lhrel', d)) $('#lhrel', d).onclick = async () => { const n = prompt(tr('سبب رفع الحجز')); if (!n) return; try { await db.rpc('legal_hold_release', { p_hold: h.id, p_note: n }); d.close(); toast(tr('رُفع الحجز')); route(); } catch (e) { toast(e.message); } }; };
  box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('الحجز القانوني على السجلات'))}</h2><button class="btn pri" id="lhnew">${esc(tr('+ حجز'))}</button></div>
    <p class="muted small" style="margin-top:0">${esc(tr('يجمّد حذف السجلات والملفات المتعلقة بنزاع أو تحقيق، ويُشعر أمناء الحفظ بالمحافظة عليها.'))}</p>
    ${tbl([{ t: 'الحجز', h: h => `<span class="num">${esc(h.no)}</span> <b>${esc(uT(h.title))}</b>` }, { t: 'يشمل', h: h => `<span class="small">${h.employee_ids.length ? `<span class="num">${h.employee_ids.length}</span> ${esc(tr('موظف'))} ` : ''}${h.party_ids.length ? `<span class="num">${h.party_ids.length}</span> ${esc(tr('طرف'))} ` : ''}${h.case_id ? esc(tr('قضية')) + ' ' : ''}${h.matter_id ? esc(tr('مسألة')) : ''}</span>` },
      { t: 'صدر', h: h => fdate(h.issued_at) }, { t: 'الإشعارات', h: h => { const nn = ns.filter(x => x.hold_id === h.id); return nn.length ? `<span class="num">${nn.filter(x => x.acknowledged_at).length}/${nn.length}</span>` : '—'; } },
      { t: 'الحالة', h: h => `<span class="badge ${h.status === 'active' ? 'bad' : ''}">${esc(tr(h.status === 'active' ? 'ساري' : 'مرفوع'))}</span>` }], hs, { onRow: true, empty: 'لا يوجد حجز' })}</div>`;
  $('#lhnew', box).onclick = issue; bindRows(box, hs, view);
};

/* ---------- 8. templates (the legal team) ---------- */
const lgFieldsText = fs => (fs || []).map(f => [f.k, f.l, f.req ? '*' : '', f.type && f.type !== 'text' ? f.type : ''].filter((x, i) => i < 2 || x).join(' | ')).join('\n');
function lgFieldsParse(s) {
  return String(s || '').split('\n').map(l => l.trim()).filter(Boolean).map(l => { const p = l.split('|').map(x => x.trim()), rest = p.slice(2);
    return { k: p[0], l: p[1] || p[0], req: rest.includes('*'), type: rest.find(x => ['date', 'number', 'long'].includes(x)) || 'text' }; });
}
LEGAL_TABS2.templates = async box => {
  const [ts, ds] = await Promise.all([db.get('legal_templates', { company_id: 'eq.' + S.cid, order: 'title' }), db.get('legal_docs', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 200 })]);
  const form = t => { const d = dlg(t ? uT(t.title) : tr('قالب جديد'), `<div class="fg">${field('اسم القالب', inp('title', t ? t.title : '', 'maxlength="150" required'))}${field('النوع', lgSel('kind', LT_KIND, t ? t.kind : 'nda'))}
      ${field('متى يُستخدم', inp('desc', t ? t.description || '' : '', 'maxlength="500"'), 'wide')}
      ${field('نص القالب', `<textarea name="body" rows="10" maxlength="20000" required>${esc(t ? t.body : '')}</textarea>`, 'wide')}
      ${field('الحقول', `<textarea name="flds" rows="4" dir="ltr" placeholder="party | اسم الطرف | *&#10;date | التاريخ | * | date">${esc(t ? lgFieldsText(t.fields) : '')}</textarea>`, 'wide')}
      <p class="muted small wide" style="margin-top:0">${esc(tr('اكتب في النص {{party}} مكان كل حقل. كل سطر في الحقول: المفتاح | العنوان | * للإلزامي | date أو number أو long.'))}</p>
      <label class="row small wide" style="gap:6px"><input type="checkbox" name="lock" style="width:auto" ${!t || t.locked ? 'checked' : ''}> ${esc(tr('مقفل: تُعبأ الحقول فقط، وأي تعديل في النص يحتاج طلب مراجعة قانونية'))}</label>
      ${t ? `<div class="wide small">${esc(tr('الحالة'))}: <b>${esc(tr(t.status === 'approved' ? 'معتمد' : t.status === 'retired' ? 'متوقف' : 'مسودة'))}</b> · ${esc(tr('الإصدار'))} <span class="num">${t.version}</span>${t.approved_by_name ? ' · ' + esc(uT(t.approved_by_name)) : ''}
        ${t.status !== 'approved' ? ` <button type="button" class="btn sm pri" id="ltap">${esc(tr('اعتماد القالب'))}</button>` : ` <button type="button" class="btn sm" id="ltrt">${esc(tr('إيقاف القالب'))}</button>`}</div>` : ''}</div>`,
    async f => { const fl = lgFieldsParse(f.flds), row = { title: f.title.trim(), kind: f.kind, description: blank(f.desc), body: f.body, fields: fl, locked: !!f.lock };
      const miss = fl.filter(x => !f.body.includes('{{' + x.k + '}}')); if (miss.length) throw new Error(tr('حقل غير مستخدم في النص') + ': ' + miss.map(x => x.k).join(', '));
      if (t) await db.upd('legal_templates', { id: 'eq.' + t.id }, row); else await db.ins('legal_templates', Object.assign(row, { company_id: S.cid })); }, { wide: true });
    setTimeout(() => { const a = $('#ltap'), r = $('#ltrt');
      if (a) a.onclick = () => busy(a, async () => { try { await db.rpc('legal_template_approve', { p_id: t.id }); toast(tr('اعتُمد القالب')); $('#dlg').close(); route(); } catch (e) { toast(e.message); } });
      if (r) r.onclick = () => busy(r, async () => { try { await db.upd('legal_templates', { id: 'eq.' + t.id }, { status: 'retired' }); $('#dlg').close(); route(); } catch (e) { toast(e.message); } }); }, 50);
    return d; };
  const rev = ds.filter(x => x.status === 'review');
  const docView = x => { const d = modal(x.no + ' · ' + uT(x.title), `<p class="small muted" style="margin-top:0">${esc(uT(x.requester_name) || '')} · <span class="num">${esc(saT(x.created_at).slice(0, 10))}</span> · ${esc(tr(LD_ST[x.status]))}</p>
      <div id="ldcmp"></div><div style="white-space:pre-wrap;border:1px solid var(--line);border-radius:8px;padding:10px">${esc(uT(x.body))}</div>
      ${x.status === 'review' ? `<div class="row" style="gap:6px;margin-top:10px"><button type="button" class="btn pri" data-ldd="1">${esc(tr('اعتماد'))}</button><button type="button" class="btn danger" data-ldd="0">${esc(tr('رفض'))}</button></div>` : x.review_note ? `<p class="small">${esc(uN(x.review_note))}</p>` : ''}`, { wide: true });
    const t = ts.find(y => y.id === x.template_id);
    if (x.changed && t) { try { const base = lgRender(t.body, t.fields, x.vals), r = LegalDiff.diff(base, x.body);
      $('#ldcmp', d).innerHTML = `<h3>${esc(tr('ما تغيّر عن نص القالب'))}</h3><div style="white-space:pre-wrap;line-height:1.9;border:1px dashed var(--line);border-radius:8px;padding:10px;margin-bottom:10px">${LegalDiff.html(r, esc)}</div>`; } catch (e) { /* the template changed since */ } }
    $$('[data-ldd]', d).forEach(b => b.onclick = async () => { const ok = b.dataset.ldd === '1', n = ok ? '' : prompt(tr('سبب الرفض')); if (!ok && !n) return;
      try { await db.rpc('legal_doc_decide', { p_doc: x.id, p_ok: ok, p_note: n }); d.close(); route(); } catch (e) { toast(e.message); } }); };
  box.innerHTML = `${rev.length ? `<div class="card" style="margin-bottom:14px"><h2>${esc(tr('مستندات معدلة بانتظار المراجعة'))} <span class="badge wait num">${rev.length}</span></h2>${tbl([{ t: 'المستند', h: x => `<span class="num">${esc(x.no)}</span> ${esc(uT(x.title))}` }, { t: 'الطالب', h: x => esc(uT(x.requester_name) || '') }], rev, { onRow: true, search: false })}</div>` : ''}
    <div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('قوالب المستندات للخدمة الذاتية'))}</h2><button class="btn pri" id="ltnew">${esc(tr('+ قالب'))}</button></div>
    <p class="muted small" style="margin-top:0">${esc(tr('يكتب الفريق القانوني القالب ويعتمده، فيولّد منه الموظفون المستند بتعبئة الحقول من «طلباتي القانونية». النص المعدّل يصل إليكم للمراجعة.'))}</p>
    ${tbl([{ t: 'القالب', h: t => `<b>${esc(uT(t.title))}</b>${t.locked ? ` <span class="badge">${esc(tr('مقفل'))}</span>` : ''}<div class="small muted">${esc(tr(LT_KIND[t.kind]))}</div>` }, { t: 'الإصدار', r: 1, h: t => t.version },
      { t: 'الاستخدام', r: 1, h: t => ds.filter(x => x.template_id === t.id).length }, { t: 'الحالة', h: t => `<span class="badge ${t.status === 'approved' ? 'ok' : 'wait'}">${esc(tr(t.status === 'approved' ? 'معتمد' : t.status === 'retired' ? 'متوقف' : 'مسودة'))}</span>` }], ts, { onRow: true, empty: 'لا توجد قوالب' })}</div>
    <div class="card" style="margin-top:14px"><h2>${esc(tr('آخر المستندات المولدة'))}</h2>${tbl([{ t: 'المستند', h: x => `<span class="num">${esc(x.no)}</span> ${esc(uT(x.title))}` }, { t: 'الطالب', h: x => esc(uT(x.requester_name) || '') },
      { t: 'التاريخ', h: x => fdate(x.created_at) }, { t: 'الحالة', h: x => `<span class="badge ${x.status === 'review' ? 'wait' : x.status === 'rejected' ? 'bad' : 'ok'}">${esc(tr(LD_ST[x.status]))}</span>` }], ds, { onRow: true, empty: 'لا توجد' })}</div>`;
  $('#ltnew', box).onclick = () => form(null); const cards = $$('.card', box);
  if (rev.length) bindRows(cards[0], rev, docView);
  bindRows(cards[rev.length ? 1 : 0], ts, form); bindRows(cards[rev.length ? 2 : 1], ds, docView);
};
// the same rendering as the database's legal_render (for the comparison and the preview)
const lgRender = (body, fields, vals) => (fields || []).reduce((s, f) => s.split('{{' + f.k + '}}').join(String((vals || {})[f.k] || '').trim()), body);

/* ---------- 11. spend and exposure ---------- */
LEGAL_TABS2.reports = async (box, ctx, q) => {
  const y = (q && q.get && q.get('y')) || '', r = await db.rpc('legal_report', { p_company: S.cid, p_year: y ? +y : null }), yr = +today().slice(0, 4);
  const res = r.results || {}, decided = (res.won || 0) + (res.lost || 0) + (res.partial || 0);
  box.innerHTML = `<div class="card" id="lgrep"><div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:8px"><h2>${esc(tr('الإنفاق القانوني والتعرض للمخاطر'))}</h2>
      <div class="row" style="gap:6px;flex-wrap:wrap"><a class="btn sm${y ? '' : ' pri'}" href="#/legal?t=reports">${esc(tr('كل السنوات'))}</a>${[0, 1, 2, 3].map(i => `<a class="btn sm${+y === yr - i ? ' pri' : ''}" href="#/legal?t=reports&y=${yr - i}"><span class="num">${yr - i}</span></a>`).join('')}<button class="btn sm" id="lgrp">${esc(tr('طباعة'))}</button></div></div>
    <div class="grid" style="margin:10px 0">${[['الإنفاق القانوني', money(r.spend_total)], ['المطالبات على المنشأة', money(r.claims_against)], ['مطالبات المنشأة على الغير', money(r.claims_for)],
      ['المخصصات في الدفاتر', money(r.provisions)], ['مطالبات ممكنة (إفصاح)', money(r.possible)], ['المحصل بالتنفيذ', money(r.collected)], ['المتبقي في طلبات التنفيذ', money(r.executions_open)],
      ['قضايا منظورة', r.open_cases], ['مسائل مفتوحة', r.matters_open], ['نسبة الكسب', decided ? Math.round((res.won || 0) * 100 / decided) + '%' : '—'], ['متوسط مدة القضية (يوم)', r.avg_days == null ? '—' : r.avg_days], ['ساعات العمل المسجلة', r.hours]]
      .map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num">${v}</div></div>`).join('')}</div>
    <h3>${esc(tr('الإنفاق حسب المحامي أو المكتب'))}</h3>${tbl([{ t: 'المحامي أو المكتب', h: x => esc(uN(x.name)) }, { t: 'المبلغ', r: 1, h: x => money(x.amount) }], r.by_lawyer, { empty: 'لا توجد', search: false })}
    <h3>${esc(tr('الإنفاق حسب النوع'))}</h3>${tbl([{ t: 'النوع', h: x => esc(x.kind.startsWith('matter:') ? tr('مسألة') + ': ' + tr(LM_KIND[x.kind.slice(7)] || x.kind) : tr(LG_KIND[x.kind] || x.kind)) }, { t: 'المبلغ', r: 1, h: x => money(x.amount) }], r.by_kind, { empty: 'لا توجد', search: false })}
    <h3>${esc(tr('حسب السنة'))}</h3>${tbl([{ t: 'السنة', h: x => `<span class="num">${x.year}</span>` }, { t: 'الإنفاق', r: 1, h: x => money(x.amount) }, { t: 'قضايا قُيدت', r: 1, h: x => x.opened }, { t: 'قضايا انتهت', r: 1, h: x => x.closed }], r.by_year, { empty: 'لا توجد', search: false })}
    <h3>${esc(tr('نتائج القضايا'))}</h3><p class="small">${Object.entries(LC_RES).map(([k, v]) => `${esc(tr(v))}: <b class="num">${res[k] || 0}</b>`).join(' · ')}</p>
    ${r.over_budget.length ? `<h3>${esc(tr('قضايا تجاوزت ميزانية الأتعاب'))}</h3>${r.over_budget.map(c => `<div class="small">• <span class="num">${esc(c.no)}</span> ${esc(uT(c.title))}: ${money(c.spent)} / ${money(c.budget)}</div>`).join('')}` : ''}
    <p class="muted small">${esc(tr('الإنفاق = أتعاب القضايا وتكاليف المسائل المسجلة. نسبة الكسب من القضايا المنتهية بكسب أو خسارة أو كسب جزئي.'))}</p></div>`;
  $('#lgrp', box).onclick = () => printBlock($('#lgrep', box), tr('تقرير الشؤون القانونية'));
};

/* ---------- 9. contract versions during negotiation ---------- */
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

/* ---------- #/mylegal: ready documents from templates, and preservation notices ---------- */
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

/* ---------- the bell ---------- */
async function legalNotifs(add, safe) {
  // «زائدة» 2026-12-22: below «ريادة» the partner law firms' link (core.js, «الإعدادات») shows once Waad has approved at least one firm
  if (S.cid && !tierOn('riyada') && legalR() && S.lawFirmsN == null) { const lf = await safe(db.rpc('law_firms_list')); S.lawFirmsN = (lf || []).length; if (S.lawFirmsN && typeof drawNav === 'function' && $('#nav')) drawNav(); }
  if (!S.cid || !tierOn('riyada')) return;
  if (S.emp) { const hn = await safe(db.get('legal_hold_notices', { employee_id: 'eq.' + S.emp, acknowledged_at: 'is.null', released_at: 'is.null', select: 'id' }));
    if (hn && hn.length) add(tr('إشعار حفظ قانوني بانتظار اطلاعك'), '#/mylegal', { hot: 1 }); }
  if (!legalR()) return;
  const al = await safe(db.rpc('legal_alerts', { p_company: S.cid })); if (!al) return;
  const ob = al.obligations || [], ip = al.ip_renewals || [], nt = al.notices_due || [], pb = al.poa_bad_use || [];
  if (ob.length) add(ob.length + ' ' + tr('التزامات نظامية حان تذكيرها'), '#/legal?t=calendar', { hot: ob.some(o => o.late) });
  if (ip.length) add(ip.length + ' ' + tr('حقوق ملكية فكرية تقترب من التجديد'), '#/legal?t=ip', { hot: ip.some(o => o.late) });
  if (nt.length) add(nt.length + ' ' + tr('إنذارات ينتظر الرد عليها'), '#/legal?t=notices', { hot: 1 });
  if (pb.length) add(pb.length + ' ' + tr('قضايا تعتمد على وكالة ملغاة أو منتهية'), '#/legal?t=poas', { hot: 1 });
  if (al.tasks_late) add(al.tasks_late + ' ' + tr('مهام مسائل قانونية متأخرة'), '#/legal?t=matters', { hot: 1 });
  if (al.docs_review) add(al.docs_review + ' ' + tr('مستندات معدلة بانتظار المراجعة القانونية'), '#/legal?t=templates', { hot: 1 });
}
