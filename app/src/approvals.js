'use strict';
/* ===== «اعتماد المستندات المالية» (0228; 0340: was «مسارات الاعتماد», the same name as the requests' paths #/workflows): one approval engine for financial documents. The server refuses a document above a rule's amount
   (WAAD_APPR); apprCatch() then sends the same call for approval. #/docappr: my inbox, my requests (issue after approval),
   the log and the rules (owner/admin). ===== */
const AP_TYPES = { sales_invoice: 'فاتورة مبيعات', sales_order: 'أمر بيع', quote: 'عرض سعر', credit_note: 'إشعار دائن', payment_out: 'سند صرف',
  journal: 'قيد يومية يدوي', purchase_order: 'أمر شراء', purchase_bill: 'فاتورة مشتريات', agreement: 'عقد' };
const AP_ST = { pending: 'بانتظار الاعتماد', approved: 'معتمد، جاهز للإصدار', rejected: 'مرفوض', cancelled: 'ملغى', done: 'صدر المستند' };
const AP_ROLES = ['owner', 'admin', 'finance', 'accountant', 'hr', 'sales', 'purch', 'storekeeper'];
const AP_RN = r => ROLES[r] || { sales: 'مسؤول المبيعات', purch: 'مسؤول المشتريات' }[r] || r;   // the extra roles have no entry in ROLES
const apBadge = r => `<span class="badge ${r.status === 'done' || r.status === 'approved' ? 'ok' : r.status === 'rejected' ? 'bad' : r.status === 'pending' ? 'wait' : ''}">${esc(tr(AP_ST[r.status]))}</span>`;
const apStep = (s, mem) => { const nm = u => ((mem || []).find(m => m.user_id === u) || {}).name || tr('شخص محدد'), rs = s.roles || (s.role ? [s.role] : []), us = s.users || (s.user ? [s.user] : []);
  return rs.map(r => tr(AP_RN(r))).concat(us.map(nm)).join(s.mode === 'all' ? ' + ' : ' / ') + (us.length > 1 ? ` (${tr(s.mode === 'all' ? 'الجميع' : 'أي واحد')})` : ''); };

// the server refused a document for lack of approval: send the same call for approval and tell the user
async function apprCatch(e, fn, args) {
  if (!e || !/WAAD_APPR/.test(e.message || '') || fn === 'appr_submit' || DEMO) throw e;
  if (/^pos_sale_(pts|gift)$/.test(fn)) throw e;   // the till asks the cashier first and holds the sale (pos.js, 0268)
  const { p_company, ...rest } = args || {};
  const r = await db.rpc('appr_submit', { p_company: p_company || S.cid, p_rpc: fn, p_args: rest });
  const msg = tr('يتجاوز هذا المستند حد الاعتماد، فأُرسل للاعتماد برقم') + ' ' + r.no + ' (' + tr(AP_TYPES[r.type] || r.type) + ' · ' + money(r.amount) + '). ' + tr('بعد اعتماده تصدره من «اعتماد المستندات المالية».');
  toast(msg); throw new ApiError(msg, 409, 'WAAD_APPR');
}

async function apMembers() {
  const [mem, em] = await Promise.all([db.get('members', { company_id: 'eq.' + S.cid, select: 'user_id,employee_id,role' }), employeesMap()]);
  return mem.map(m => ({ user_id: m.user_id, role: m.role, name: (m.employee_id && em[m.employee_id] ? em[m.employee_id].full_name : m.user_id.slice(0, 8)) }));
}
function apView(r, mem, acts) {
  const steps = r.steps.map((s, i) => { const a = acts.filter(x => x.step === i).pop();
    return `<div class="small" style="padding:5px 0;border-bottom:1px solid var(--line)"><b class="num">${i + 1}.</b> ${esc(uN(s.label) || '')} ${esc(apStep(s, mem))} — ${a ? `<span class="badge ${a.ok ? 'ok' : 'bad'}">${esc(tr(a.ok ? 'اعتمد' : 'رفض'))}</span> ${esc(a.actor_name || '')} <span class="num">${esc(saT(a.at))}</span>${a.note ? ' · ' + esc(uN(a.note)) : ''}` : r.status === 'pending' && i === r.step ? `<span class="badge wait">${esc(tr('عنده الآن'))}</span>` : '—'}</div>`; }).join('');
  return `<p class="small muted" style="margin-top:0">${esc(tr(AP_TYPES[r.doc_type] || r.doc_type))} · <b class="num">${money(r.amount)}</b> · ${esc(tr('طلبه'))} ${esc(uT(r.maker_name) || '')} · ${apBadge(r)}</p>${r.title ? `<p>${esc(uT(r.title))}</p>` : ''}<h3>${esc(tr('خطوات الاعتماد'))}</h3>${steps}`;
}

// the rules of «مسارات الاعتماد» (appr_rules). «زائدة» 2026-12-22: types = only these documents (the purchase order and bill rules are also shown and
// edited in the purchasing approval settings #/purchmatrix?t=paths, same rows); only the owner and admins edit (appr_rules_write)
async function apRules(box, mem, types, admin) {
  const [rules0, brs, ccs, dps] = await Promise.all([db.get('appr_rules', { company_id: 'eq.' + S.cid, order: 'doc_type,min_amount' }), db.get('branches', { company_id: 'eq.' + S.cid, select: 'id,name' }).catch(() => []),
    db.get('cost_centers', { company_id: 'eq.' + S.cid, select: 'id,code,name', order: 'code' }).catch(() => []), db.get('departments', { company_id: 'eq.' + S.cid, select: 'id,name', order: 'name' }).catch(() => [])]);
  const rules = types ? rules0.filter(r => types.includes(r.doc_type)) : rules0, DT = Object.entries(AP_TYPES).filter(([k]) => !types || types.includes(k));
  const ppl = mem.filter(m => m.role !== 'employee');
  // one step: a role, one person, a group (any one / everyone) or the maker's managers
  const kindOf = s => !s ? '' : s.manager ? 'mgr:' + s.manager : (s.users && s.users.length > 1) || s.mode === 'all' ? 'group' : s.role || (s.roles && s.roles.length === 1 && !(s.users || []).length) ? 'role:' + (s.role || s.roles[0]) : (s.user || (s.users || [])[0]) ? 'user:' + (s.user || s.users[0]) : '';
  const stepRow = (i, s) => { const k = kindOf(s), us = s ? (s.users || (s.user ? [s.user] : [])) : [];
    return `<div class="apst" data-i="${i}" style="border-bottom:1px solid var(--line);padding:6px 0"><div class="row" style="gap:6px;flex-wrap:wrap"><b class="num">${i + 1}.</b>
      <select data-k style="width:auto"><option value="">—</option><optgroup label="${esc(tr('دور'))}">${AP_ROLES.map(r => opt('role:' + r, tr('كل من دوره') + ' ' + tr(AP_RN(r)), k)).join('')}</optgroup>
        <optgroup label="${esc(tr('شخص'))}">${ppl.map(m => opt('user:' + m.user_id, uN(m.name), k)).join('')}</optgroup>
        ${tierOn('riyada') || k === 'group' || k.startsWith('mgr:') ? `<optgroup label="${esc(tr('أخرى'))}">${opt('group', tr('مجموعة أشخاص'), k)}${[1, 2, 3].map(n => opt('mgr:' + n, n === 1 ? tr('المدير المباشر لمقدم الطلب') : tr('مدراء مقدم الطلب حتى المستوى') + ' ' + n, k)).join('')}</optgroup>` : ''}</select>
      <input data-l placeholder="${esc(tr('اسم الخطوة'))}" maxlength="60" value="${esc(s && s.label || '')}" style="width:auto"></div>
      <div data-g class="row" style="gap:6px;margin-top:6px;flex-wrap:wrap" ${k === 'group' ? '' : 'hidden'}><select data-u multiple size="4" style="width:auto;min-width:220px">${ppl.map(m => `<option value="${m.user_id}" ${us.includes(m.user_id) ? 'selected' : ''}>${esc(uN(m.name))}</option>`).join('')}</select>
        <select data-m style="width:auto">${opt('any', tr('يكفي اعتماد أي واحد منهم'), s && s.mode || 'any')}${opt('all', tr('يعتمد الجميع'), s && s.mode || 'any')}</select></div></div>`; };
  const readSteps = d => $$('.apst', d).map(x => { const k = $('[data-k]', x).value, l = $('[data-l]', x).value.trim(); if (!k) return null;
    const o = k.startsWith('role:') ? { role: k.slice(5) } : k.startsWith('user:') ? { user: k.slice(5) } : k.startsWith('mgr:') ? { manager: +k.slice(4) }
      : { users: [...$('[data-u]', x).selectedOptions].map(o => o.value), mode: $('[data-m]', x).value };
    return Object.assign(o, l ? { label: l } : {}); }).filter(Boolean);
  const form = r => { const d = dlg(r ? tr(AP_TYPES[r.doc_type]) : tr('قاعدة اعتماد'), `<div class="fg">${field('المستند', `<select name="dt">${DT.map(([k, v]) => opt(k, tr(v), r ? r.doc_type : DT[0][0])).join('')}</select>`)}
      ${field('يحتاج اعتمادا إذا زاد المبلغ عن', inp('min', r ? r.min_amount : 0, 'type="number" min="0" step="0.01" required'))}
      ${!tierOn('riyada') ? `<p class="note small wide">${esc(tr('مسار الاعتماد حسب الفرع، والتصعيد، ومجموعات الأشخاص، والمدير المباشر في باقة «ريادة» وما فوقها.'))}</p>` : ''}
      ${brs.length && tierOn('riyada') ? field('الفرع', `<select name="br"><option value="">${esc(tr('كل الفروع'))}</option>${brs.map(b => opt(b.id, uN(b.name), r ? r.branch_id : '')).join('')}</select>`) : ''}
      ${tierOn('riyada') && ccs.length ? field('مركز التكلفة', `<select name="cc"><option value="">${esc(tr('كل المراكز'))}</option>${ccs.map(c => opt(c.id, c.code + ' · ' + uN(c.name), r ? r.cost_center_id : '')).join('')}</select>`) : ''}
      ${tierOn('riyada') ? field('قسم مقدم الطلب', `<select name="dp"><option value="">${esc(tr('كل الأقسام'))}</option>${dps.map(c => opt(c.id, uN(c.name), r ? r.department_id : '')).join('')}</select>`) + field('العملة', inp('cur', r && r.currency || '', 'maxlength="3" dir="ltr" placeholder="' + esc(tr('كل العملات')) + '" style="text-transform:uppercase"')) : ''}
      ${field('نوع العقد (إن كان المستند عقدا)', `<select name="ak"><option value="">${esc(tr('كل أنواع العقود'))}</option>${Object.keys(AG_KIND).map(k => opt(k, agT(AG_KIND[k]), r ? r.agreement_kind || '' : '')).join('')}</select>`)}
      ${tierOn('riyada') ? field('التصعيد إذا تأخر الاعتماد (ساعات)', inp('esc', r && r.escalate_hours || '', 'type="number" min="1" max="720" placeholder="' + esc(tr('بلا تصعيد')) + '"')) : ''}
      <div class="wide"><h3>${esc(tr('خطوات الاعتماد بالترتيب'))}</h3>${[0, 1, 2, 3, 4].map(i => stepRow(i, r && r.steps[i])).join('')}
        <p class="muted small">${esc(tr('لا يعتمد أحد طلبه بنفسه، ولا يعتمد الشخص خطوتين في الطلب نفسه. المالك يستطيع الاعتماد في أي خطوة. المعتمد في إجازة يغطيه من فوّضه في «تفويض الاعتماد». بعد ساعات التصعيد يستطيع مدير النظام الاعتماد.'))}</p></div>
      ${r ? field('الحالة', `<select name="act">${opt('true', tr('مفعلة'), String(r.active))}${opt('false', tr('موقوفة'), String(r.active))}</select>`) : ''}${field('ملاحظة', inp('note', r ? r.note || '' : '', 'maxlength="500"'), 'wide')}</div>`,
    async f => { const steps = readSteps($('#dlg'));
      if (!steps.length) throw new Error(tr('اختر خطوة واحدة على الأقل'));
      const row = { doc_type: f.dt, min_amount: +f.min || 0, steps, note: blank(f.note), branch_id: blank(f.br), escalate_hours: blank(f.esc), cost_center_id: blank(f.cc), department_id: blank(f.dp), currency: blank((f.cur || '').trim().toUpperCase()), agreement_kind: f.dt === 'agreement' ? blank(f.ak) : null };
      if (r) await db.upd('appr_rules', { id: 'eq.' + r.id }, Object.assign(row, { active: f.act === 'true' })); else await db.ins('appr_rules', Object.assign(row, { company_id: S.cid })); }, { wide: true });
    $$('#dlg [data-k]').forEach(s => s.onchange = () => { $('[data-g]', s.closest('.apst')).hidden = s.value !== 'group'; }); return d; };
  const desc = s => s.manager ? (s.manager === 1 ? tr('المدير المباشر') : tr('المدراء حتى المستوى') + ' ' + s.manager) : s.users && s.users.length > 1
    ? s.users.map(u => (mem.find(m => m.user_id === u) || {}).name || '?').join(s.mode === 'all' ? ' + ' : ' / ') + ` (${tr(s.mode === 'all' ? 'الجميع' : 'أي واحد')})` : apStep(s.roles ? { role: s.roles[0], user: (s.users || [])[0] } : s, mem);
  box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('قواعد الاعتماد'))}</h2>${admin ? `<button class="btn pri" id="aprn">${esc(tr('+ قاعدة'))}</button>` : ''}</div>
    <p class="muted small" style="margin-top:0">${esc(tr('عند تجاوز المبلغ تُطبق قاعدة الفرع أولا ثم القاعدة ذات الحد الأعلى. لا تشمل مبيعات نقاط البيع والأرصدة الافتتاحية ودفعات الموردين المجمعة (لها اعتمادها). يمكن توليد القواعد من جدول الصلاحيات في «الحوكمة».'))}</p>
    ${tbl([{ t: 'المستند', h: r => esc(tr(AP_TYPES[r.doc_type])) + (r.active ? '' : ` <span class="badge">${esc(tr('موقوفة'))}</span>`) + (r.branch_id ? `<div class="small muted">${esc(uN((brs.find(b => b.id === r.branch_id) || {}).name) || '')}</div>` : '') + [r.cost_center_id && tr('مركز التكلفة') + ': ' + ((ccs.find(c => c.id === r.cost_center_id) || {}).name || ''), r.department_id && tr('القسم') + ': ' + ((dps.find(c => c.id === r.department_id) || {}).name || ''), r.currency && tr('العملة') + ': ' + r.currency].filter(Boolean).map(x => `<div class="small muted">${esc(x)}</div>`).join('') },
      { t: 'إذا زاد عن', r: 1, h: r => money(r.min_amount) },
      { t: 'الخطوات', h: r => r.steps.map((s, i) => `<span class="num">${i + 1}.</span> ${esc(s.label ? uN(s.label) + ': ' : '')}${esc(desc(s))}`).join(' ← ') + (r.escalate_hours ? `<div class="small muted">${esc(tr('تصعيد بعد'))} <span class="num">${r.escalate_hours}</span> ${esc(tr('ساعة'))}</div>` : '') }],
      rules, { onRow: admin, empty: 'لا توجد قواعد اعتماد' })}</div>`;
  if (!types) $('.card', box).insertAdjacentHTML('beforeend', `<p class="small muted">${esc(tr('قواعد أوامر الشراء وفواتير المشتريات تظهر وتُعدّل أيضا في'))} <a href="#/purchmatrix/paths">${esc(tr('مصفوفة اعتماد المشتريات والإعدادات'))}</a></p>`);
  if (admin) { $('#aprn', box).onclick = () => form(null); bindRows(box, rules, form); }
}
VIEWS['#/docappr'] = async (page, arg, q) => {
  // «زائدة» 2026-12-22: the rules tab is for the owner, admins and finance (the others only send and approve)
  const admin = has('owner', 'admin'), rulesOk = has('owner', 'admin', 'finance'), t0 = (q && q.get && q.get('t')) || 'inbox', tab = t0 === 'rules' && !rulesOk ? 'inbox' : t0;
  const TABS = [['inbox', 'بانتظار اعتمادي'], ['mine', 'طلباتي'], ['log', 'السجل']].concat(rulesOk ? [['rules', 'قواعد الاعتماد'], ['stats', 'سرعة الاعتماد']] : []);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('اعتماد المستندات المالية'))}</h1><div class="muted">${esc(tr('المستند الذي يتجاوز حد الاعتماد لا يصدر حتى يعتمده كل من في مساره، بالترتيب. يرسله النظام للاعتماد تلقائيا عند حفظه.'))}</div></div></div>
    <nav class="tabs" style="margin-bottom:12px;flex-wrap:wrap">${TABS.map(([k, t]) => `<a href="#/docappr?t=${k}" class="${k === tab ? 'on' : ''}">${esc(tr(t))}</a>`).join('')}</nav><div id="apbody"></div>`;
  const box = $('#apbody', page), mem = await apMembers();
  const open = async (r, actions) => { const acts = await db.get('appr_actions', { request_id: 'eq.' + r.id, order: 'at' }).catch(() => []);
    modal(r.no, apView(r, mem, acts) + (actions || ''), { wide: true, ok: null });
    const d = $('#dlg');
    const ok = $('#apok', d), no = $('#apno', d), ex = $('#apex', d), cn = $('#apcn', d);
    // 0293: the sole owner approves every step at once (appr_act_solo)
    if (ok) ok.onclick = async () => { try { const nt = blank($('#apnote', d).value.trim()), s = typeof soloOne === 'function' && soloOne() ? await db.rpc('appr_act_solo', { p_id: r.id, p_note: nt }) : await db.rpc('appr_act', { p_id: r.id, p_ok: true, p_note: nt }); toast(tr(s === 'approved' ? 'اكتمل الاعتماد' : 'اعتمدت، وانتقل للخطوة التالية')); d.close(); route(); } catch (e) { toast(e.message); } };
    if (no) no.onclick = async () => { try { await db.rpc('appr_act', { p_id: r.id, p_ok: false, p_note: $('#apnote', d).value.trim() }); toast(tr('رُفض الطلب')); d.close(); route(); } catch (e) { toast(e.message); } };
    if (ex) ex.onclick = async () => { try { await db.rpc('appr_execute', { p_id: r.id }); toast(tr('صدر المستند')); d.close(); route(); } catch (e) { toast(e.message); } };
    if (cn) cn.onclick = async () => { try { await db.rpc('appr_cancel', { p_id: r.id }); toast(tr('أُلغي الطلب')); d.close(); route(); } catch (e) { toast(e.message); } }; };
  const cols = [{ t: 'الرقم', h: r => `<span class="num">${esc(r.no)}</span>` }, { t: 'المستند', h: r => esc(tr(AP_TYPES[r.doc_type || r.type] || '')) + (r.title ? `<div class="small muted">${esc(uT(r.title))}</div>` : '') },
    { t: 'المبلغ', r: 1, h: r => money(r.amount) }, { t: 'طلبه', h: r => esc(uT(r.maker_name) || r.maker || '') }];

  if (tab === 'inbox') {
    const rows = await db.rpc('appr_inbox', { p_company: S.cid });
    box.innerHTML = `<div class="card">${rows.length > 1 ? `<div class="row" style="gap:8px;align-items:center;flex-wrap:wrap;margin-bottom:8px"><label class="row small" style="gap:4px"><input type="checkbox" id="apall" style="width:auto"> ${esc(tr('تحديد الكل'))}</label><button type="button" class="btn sm pri" id="apmok">${esc(tr('اعتماد المحدد'))}</button><button type="button" class="btn sm danger" id="apmno">${esc(tr('رفض المحدد'))}</button><span class="small muted" id="apmn"></span></div>` : ''}${tbl([{ t: '', h: r => `<input type="checkbox" data-apsel="${esc(r.id)}" style="width:auto" aria-label="${esc(tr('تحديد'))} ${esc(r.no)}">` }].concat(cols).concat([{ t: 'الخطوة', h: r => `<span class="num">${r.step} / ${r.steps}</span>${r.overdue ? ` <span class="badge bad">${esc(tr('متأخر'))}</span>` : ''}` }]), rows, { onRow: true, empty: 'لا شيء بانتظار اعتمادك' })}</div>`;
    bindRows(box, rows, async x => { const [r] = await db.get('appr_requests', { id: 'eq.' + x.id });
      open(r, `<div class="fg">${field('ملاحظة (مطلوبة عند الرفض)', `<textarea id="apnote" rows="2" maxlength="1000"></textarea>`, 'wide')}</div><div class="row" style="gap:8px"><button type="button" class="btn pri" id="apok">${esc(tr('اعتماد'))}</button><button type="button" class="btn danger" id="apno">${esc(tr('رفض'))}</button></div>`); });
    // 0303: several documents at once (each decided on its own; one refused does not stop the rest)
    $$('[data-apsel]', box).forEach(c => c.addEventListener('click', ev => ev.stopPropagation()));
    const sel = () => $$('[data-apsel]', box).filter(c => c.checked && lfSeen(c)).map(c => c.dataset.apsel), cnt = () => { if ($('#apmn', box)) $('#apmn', box).textContent = sel().length ? tr('المحدد') + ': ' + sel().length : ''; };
    $$('[data-apsel]', box).forEach(c => c.addEventListener('change', cnt));
    if ($('#apall', box)) $('#apall', box).onchange = ev => { $$('[data-apsel]', box).forEach(c => c.checked = ev.target.checked); cnt(); };
    const many = async (ok, note) => { const ids = sel(); if (!ids.length) return toast(tr('حدد مستندا واحدا على الأقل'));
      const r = await db.rpc('appr_act_many', { p_ids: ids, p_ok: ok, p_note: note || null }); toast(tr(ok ? 'اعتُمد' : 'رُفض') + ': ' + r.done + (r.failed.length ? ' · ' + tr('لم يتم') + ': ' + r.failed.map(x => x.no + ' (' + x.error + ')').join('، ') : '')); route(); };
    if ($('#apmok', box)) $('#apmok', box).onclick = ev => busy(ev.target, () => many(true).catch(e => toast(e.message)));
    if ($('#apmno', box)) $('#apmno', box).onclick = () => { if (!sel().length) return toast(tr('حدد مستندا واحدا على الأقل'));
      modal(tr('رفض المحدد'), field('سبب الرفض', inp('r', '', 'required minlength="3" maxlength="1000"')), { ok: tr('رفض'), onOk: async f => many(false, f.r) }); };
    // a phone alert opens the document itself (#/docappr?appr=<id>)
    const want = q && q.get && q.get('appr'); if (want) { const x = rows.find(y => y.id === want); if (x) { const tr0 = $(`[data-apsel="${want}"]`, box); if (tr0) { tr0.closest('tr').click(); if (typeof f3ApprFocus === 'function') f3ApprFocus(q); } } }
  }
  if (tab === 'mine' || tab === 'log') {
    const rows = await db.get('appr_requests', Object.assign({ company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 300 }, tab === 'mine' ? { maker: 'eq.' + S.session.user.id } : {}));
    box.innerHTML = `<div class="card">${tbl(cols.concat([{ t: 'الحالة', h: apBadge }, { t: 'التاريخ', h: r => `<span class="num">${esc(saT(r.created_at).slice(0, 10))}</span>` }]), rows, { onRow: true, empty: 'لا توجد طلبات اعتماد' })}</div>`;
    bindRows(box, rows, r => { const mine = r.maker === S.session.user.id || admin;
      open(r, `<div class="row" style="gap:8px;margin-top:10px">${r.status === 'approved' && mine ? `<button type="button" class="btn pri" id="apex">${esc(tr('إصدار المستند'))}</button>` : ''}${['pending', 'approved'].includes(r.status) && mine ? `<button type="button" class="btn" id="apcn">${esc(tr('إلغاء الطلب'))}</button>` : ''}</div>`); });
  }
  if (tab === 'rules') await apRules(box, mem, null, admin);
  if (tab === 'stats') {
    const to = today(), from = addDays(to, -90), x = await db.rpc('appr_stats', { p_company: S.cid, p_from: from, p_to: to });
    box.innerHTML = `<div class="card"><h2>${esc(tr('آخر 90 يوما حسب المستند'))}</h2>${tbl([{ t: 'المستند', h: r => esc(tr(AP_TYPES[r.type] || r.type)) }, { t: 'الطلبات', r: 1, h: r => r.n },
        { t: 'معتمد', r: 1, h: r => r.approved }, { t: 'مرفوض', r: 1, h: r => r.rejected }, { t: 'بانتظار', r: 1, h: r => r.pending }, { t: 'متوسط مدة القرار (ساعة)', r: 1, h: r => r.avg_hours == null ? '—' : r.avg_hours }], x.types, { empty: 'لا توجد طلبات اعتماد' })}</div>
      <div class="card" style="margin-top:14px"><h2>${esc(tr('المعتمدون'))}</h2>${tbl([{ t: 'المعتمد', h: r => esc(uN(r.name) || '') }, { t: 'قرارات', r: 1, h: r => r.n }, { t: 'رفض', r: 1, h: r => r.rejected },
        { t: 'متوسط مدة اعتماده (ساعة)', r: 1, h: r => r.avg_hours == null ? '—' : r.avg_hours }], x.people, { empty: 'لا توجد قرارات' })}</div>
      <div class="card" style="margin-top:14px"><h2>${esc(tr('بانتظار الاعتماد الآن'))}</h2>${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.no)}</span>` }, { t: 'المستند', h: r => esc(tr(AP_TYPES[r.type] || r.type)) },
        { t: 'المبلغ', r: 1, h: r => money(r.amount) }, { t: 'الخطوة', h: r => `<span class="num">${r.step}</span> ${esc(uN(r.label) || '')}` }, { t: 'منذ (أيام)', r: 1, h: r => `<span class="${r.days > 2 ? 'bad' : ''}">${r.days}</span>` }], x.waiting, { empty: 'لا شيء بانتظار الاعتماد' })}</div>`;
  }
};
