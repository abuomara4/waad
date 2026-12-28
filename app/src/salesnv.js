'use strict';
/* ===== 0323: sales «غير موجودة» group A — screens (loaded on first visit): backorders, price approvals and rules, lead scoring and
   assignment, the sales mailbox, customer groups, product options ===== */
const s7vDeny = page => { page.innerHTML = `<div class="err">${esc(tr('غير مصرح'))}</div>`; };
const S7V_BO = { ready: ['جاهز للتسليم', 'ok'], partial: ['جاهز جزئيا', 'wait'], waiting: ['بانتظار البضاعة', 'bad'] };

/* ---------- backorders ---------- */
VIEWS['#/backorders'] = async (page, arg, q) => {
  if (!(can('sales') || can('stock'))) return s7vDeny(page);
  const rows = await db.rpc('backorder_list', { p_company: S.cid }), f = (q && q.get('f')) || '';
  const view = rows.filter(r => !f || r.status === f || (f === 'late' && r.late));
  const cols = [{ t: 'أمر البيع', h: r => `<a href="#/orders/${r.order}" class="num">${esc(r.no)}</a><div class="small muted">${fdate(r.date)}</div>` }, { t: 'العميل', h: r => esc(r.party_name) },
    { t: 'الصنف', h: r => `<span class="num">${esc(r.code)}</span> ${esc(uN(r.name))}` }, { t: 'المتبقي', r: 1, h: r => `<span class="num">${+r.left}</span> ${esc(uN(r.unit) || '')}` },
    { t: 'يمكن تسليمه الآن', r: 1, h: r => `<span class="num">${+r.ship_now}</span>` }, { t: 'الحالة', h: r => `<span class="badge ${S7V_BO[r.status][1]}">${esc(tr(S7V_BO[r.status][0]))}</span>` },
    { t: 'وارد من المشتريات', h: r => r.incoming && n0(r.incoming.qty) ? `<span class="num">${+r.incoming.qty}</span>${r.incoming.eta ? ' · ' + fdate(r.incoming.eta) : ''}` : '—' },
    { t: 'الموعد للعميل', h: r => r.promised_on ? `<span class="${r.late ? 'bad' : ''}">${fdate(r.promised_on)}</span>` : '—' }, { t: 'أُبلغ العميل', h: r => r.notified_at ? fdate(saT(r.notified_at).slice(0, 10)) : '—' },
    { t: '', h: r => can('sales') ? `<button type="button" class="btn sm" data-bo="${r.line}">${esc(tr('متابعة'))}</button>` : '' }];
  const cnt = k => rows.filter(r => r.status === k).length;
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('الطلبات المؤجلة'))}</h1><div class="muted">${esc(tr('ما بقي من أوامر البيع المفتوحة بانتظار البضاعة، موزعا على المخزون المتاح بحسب أقدم أمر: ما يمكن تسليمه الآن، وما ينتظر، والوارد من أوامر الشراء.'))}</div></div>
      <div class="row"><button type="button" class="btn" id="s7vbx">${esc(tr('تصدير وطباعة'))}</button></div></div>
    <div class="grid" style="margin-bottom:12px">${['ready', 'partial', 'waiting'].map(k => `<a class="card kpi" href="#/backorders?f=${k}"><div class="muted small">${esc(tr(S7V_BO[k][0]))}</div><div class="v num">${cnt(k)}</div></a>`).join('')}
      <a class="card kpi" href="#/backorders?f=late"><div class="muted small">${esc(tr('تجاوز الموعد'))}</div><div class="v num">${rows.filter(r => r.late).length}</div></a></div>
    ${f ? `<p class="small"><a href="#/backorders">${esc(tr('عرض الكل'))}</a></p>` : ''}<div class="card" id="s7vbt">${tbl(cols, view, { empty: 'لا توجد طلبات مؤجلة' })}</div>`;
  $('#s7vbx', page).onclick = () => exportMenu($('#s7vbt', page), tr('الطلبات المؤجلة'));
  $$('[data-bo]', page).forEach(b => b.onclick = () => { const r = rows.find(x => String(x.line) === b.dataset.bo); if (!r) return;
    const same = rows.filter(x => x.party === r.party), msg = tr('السادة') + ' ' + r.party_name + tr('،') + '\n' + tr('نفيدكم بحالة البنود المتبقية من طلباتكم:') + '\n'
      + same.map(x => '- ' + x.no + ' · ' + x.name + ': ' + (+x.left) + ' ' + (x.unit || '') + (x.promised_on ? ' · ' + tr('الموعد المتوقع') + ' ' + x.promised_on : '')).join('\n');
    const d = modal(tr('متابعة الطلب المؤجل') + ' · ' + r.no, `<div class="fg">${field('الموعد المتوقع للتسليم', `<input type="date" name="p" value="${esc(r.promised_on || '')}">`)}${field('ملاحظة', inp('n', r.note || '', 'maxlength="300"'), 'wide')}
      <label class="row wide" style="gap:6px"><input type="checkbox" name="told" style="width:auto"> ${esc(tr('أبلغت العميل الآن'))}</label></div>
      <p class="small muted">${esc(tr('الإرسال من جوالك أو بريدك أنت؛ لا يرسل وعد رسائل نيابة عنك.'))}</p><div class="row" style="gap:6px;flex-wrap:wrap">${r.phone && typeof waBtn === 'function' ? waBtn(r.phone, msg, tr('واتساب'), 'btn sm wa') : ''}${r.email ? `<a class="btn sm" href="mailto:${encodeURIComponent(r.email)}?subject=${encodeURIComponent(tr('الطلبات المؤجلة'))}&body=${encodeURIComponent(msg)}">${esc(tr('إيميل'))}</a>` : ''}</div>`, {
      onOk: async x => { await db.rpc('backorder_note_set', { p_line: r.line, p_promised: x.p || null, p_note: blank(x.n), p_notified: !!x.told }); toast(tr('تم الحفظ')); route(); } });
    return d; });
};

/* ---------- price approvals, rules and log ---------- */
VIEWS['#/priceappr'] = async (page, arg, q) => {
  const mgr = has('owner', 'admin', 'finance'); if (!(mgr || can('sales'))) return s7vDeny(page);
  const t = (q && q.get('t')) || 'inbox';
  const tabs = `<div class="tabs" role="tablist">${[['inbox', 'بانتظار الاعتماد'], ['rules', 'قواعد الخصم والهامش'], ['log', 'السجل']].map(([k, n]) => `<a role="tab" class="tab ${k === t ? 'on' : ''}" href="#/priceappr?t=${k}">${esc(tr(n))}</a>`).join('')}</div>`;
  const head = `<div class="head"><div><h1>${esc(tr('اعتماد الخصومات والأسعار'))}</h1><div class="muted">${esc(tr('الخصم فوق حد المنشأة، والبيع تحت التكلفة أو بهامش أقل من الحد: يعتمده المدير بدل رفض البيع، ولا يعتمد أحد خصمه بنفسه.'))}</div></div></div>${tabs}`;
  if (t === 'rules') {
    const its = await db.get('items', { company_id: 'eq.' + S.cid, select: 'id,code,name,min_margin,min_price,sale_price', order: 'code' }).catch(() => db.get('items', { company_id: 'eq.' + S.cid, select: 'id,code,name,min_margin', order: 'code' })).catch(() => []);
    const [r] = await db.get('sales_price_rules', { company_id: 'eq.' + S.cid }).catch(() => []), v = r || { margin_act: 'warn', below_cost: 'off', approvers: ['owner', 'admin', 'finance'] };
    page.innerHTML = head + `<form class="card" id="s7vpr" novalidate><div class="fg">${field('أعلى خصم بلا اعتماد % (فارغ = بلا حد)', inp('disc_limit', v.disc_limit == null ? '' : +v.disc_limit, `type="number" min="0" max="100" step="0.01" ${mgr ? '' : 'disabled'}`))}
      ${field('البيع تحت التكلفة', `<select name="below_cost" ${mgr ? '' : 'disabled'}>${[['off', 'مسموح'], ['warn', 'تنبيه فقط'], ['approve', 'يحتاج اعتماد المدير']].map(([k, n]) => opt(k, tr(n), v.below_cost)).join('')}</select>`)}
      ${field('أقل هامش ربح % من صافي السعر (فارغ = بلا حد)', inp('min_margin', v.min_margin == null ? '' : +v.min_margin, `type="number" min="-100" max="100" step="0.1" ${mgr ? '' : 'disabled'}`))}
      ${field('عند هامش أقل من الحد', `<select name="margin_act" ${mgr ? '' : 'disabled'}>${[['warn', 'تنبيه فقط'], ['approve', 'يحتاج اعتماد المدير']].map(([k, n]) => opt(k, tr(n), v.margin_act)).join('')}</select>`)}
      <div class="wide"><div class="small">${esc(tr('من يعتمد (إضافة إلى مديري المبيعات المسمين في إعدادات المبيعات)'))}</div>${[['owner', 'المالك'], ['admin', 'مدير النظام'], ['finance', 'المدير المالي']].map(([k, n]) => `<label class="row" style="gap:6px;display:inline-flex;margin-inline-end:12px"><input type="checkbox" name="ap_${k}" style="width:auto" ${(v.approvers || []).includes(k) ? 'checked' : ''} ${mgr ? '' : 'disabled'}> ${esc(tr(n))}</label>`).join('')}</div></div>
      <p class="small muted">${esc(tr('التكلفة تقديرية: التكلفة المعيارية للصنف إن وُجدت، وإلا متوسط تكلفة المخزون. لا يرى المندوب رقم التكلفة، بل التنبيه فقط. ويمكن وضع هامش أدنى خاص لصنف أدناه.'))}</p>
      ${mgr ? `<button class="btn pri">${esc(tr('حفظ'))}</button>` : ''}<div id="s7vpe"></div></form>
      <div class="card"><h2 style="margin-top:0">${esc(tr('هامش أدنى خاص بصنف'))}</h2>${tbl([{ t: 'الصنف', h: i => `<span class="num">${esc(i.code)}</span> ${esc(uN(i.name))}` }, { t: 'الهامش الأدنى', r: 1, h: i => `<span class="num">${+i.min_margin}%</span>` },
        { t: '', h: i => mgr ? `<button type="button" class="btn sm" data-mmx="${i.id}">${esc(tr('إلغاء'))}</button>` : '' }], its.filter(i => i.min_margin != null), { empty: 'لا توجد أصناف بهامش خاص', search: false })}
      ${mgr ? `<div class="row" style="gap:8px;margin-top:8px"><select id="s7vmi">${its.map(i => opt(i.id, i.code + ' · ' + uN(i.name))).join('')}</select><input id="s7vmp" type="number" min="-100" max="100" step="0.1" style="width:90px" placeholder="%"><button type="button" class="btn" id="s7vms">${esc(tr('حفظ'))}</button></div>` : ''}</div>`;
    if (mgr) { $('#s7vms', page).onclick = e => busy(e.target, async () => { const v0 = $('#s7vmp', page).value; if (v0 === '') throw new Error(tr('أدخل النسبة')); await db.rpc('item_min_margin_set', { p_item: $('#s7vmi', page).value, p_pct: +v0 }); toast(tr('تم الحفظ')); route(); }).catch(er => toast(er.message));
      $$('[data-mmx]', page).forEach(b => b.onclick = async () => { await db.rpc('item_min_margin_set', { p_item: b.dataset.mmx, p_pct: null }); route(); }); }
    if (typeof minPriceCard === 'function') minPriceCard(page, mgr, its, !!r);   // 0341: an item's minimum price; the till's limit when no rules are saved
    if (mgr) $('#s7vpr', page).onsubmit = async e => { e.preventDefault(); const f = formData(e.target);
      try { await db.rpc('price_rules_set', { p_company: S.cid, p: { disc_limit: f.disc_limit, below_cost: f.below_cost, min_margin: f.min_margin, margin_act: f.margin_act, approvers: ['owner', 'admin', 'finance'].filter(k => f['ap_' + k]) } }); toast(tr('تم الحفظ')); } catch (er) { showErr($('#s7vpe', page), er); } };
    return;
  }
  if (t === 'log') {
    const rows = await db.get('price_overrides', { company_id: 'eq.' + S.cid, order: 'at.desc', limit: 1000 }), ppl = await snPeople(rows.map(r => r.by_user));
    const un = {}; ppl.forEach(p => un[p.id] = p.name);
    const K = { request: ['طلب اعتماد', 'wait'], approval: ['اعتماد', 'ok'], rejection: ['رفض', 'bad'], role: ['ترحيل مباشر بصلاحية المعتمد', 'info'] };
    page.innerHTML = head + `<div class="row" style="margin-bottom:8px"><button type="button" class="btn" id="s7vlx">${esc(tr('تصدير وطباعة'))}</button></div><div class="card" id="s7vlt">${tbl([{ t: 'التاريخ', h: r => fdate(saT(r.at).slice(0, 10)) },
      { t: 'المستند', h: r => `<a class="num" href="${r.doc_kind === 'quote' ? '#/quotes/' : r.doc_kind === 'order' ? '#/orders/' : '#/sales/'}${r.doc_id}">${esc(r.doc_no || '')}</a>` }, { t: 'الإجراء', h: r => `<span class="badge ${K[r.kind][1]}">${esc(tr(K[r.kind][0]))}</span>` },
      { t: 'البنود', h: r => esc((r.issues || []).map(x => x.code + ': ' + tr(SN_ISS[x.kind])).join('، ')) }, { t: 'بواسطة', h: r => esc(un[r.by_user] || '') }, { t: 'ملاحظة', h: r => esc(uN(r.note) || '') }], rows, { empty: 'لا يوجد سجل' })}</div>`;
    $('#s7vlx', page).onclick = () => exportMenu($('#s7vlt', page), tr('سجل اعتماد الخصومات والأسعار'));
    return;
  }
  const rows = await db.rpc('price_approver_me', { p_company: S.cid }).then(ok => ok ? db.rpc('price_pending', { p_company: S.cid }) : null).catch(() => null);
  page.innerHTML = head + (rows == null ? `<div class="note">${esc(tr('يعتمد الخصومات المالك أو المدير أو المدير المالي أو مديرو المبيعات المسمون في إعدادات المبيعات.'))}</div>`
    : `<div class="card">${tbl([{ t: 'المستند', h: r => `<a class="num" href="${r.kind === 'quote' ? '#/quotes/' : '#/orders/'}${r.id}">${esc(r.no)}</a> <span class="small muted">${esc(tr(r.kind === 'quote' ? 'عرض سعر' : 'أمر بيع'))}</span>` }, { t: 'التاريخ', h: r => fdate(r.date) },
      { t: 'العميل', h: r => esc(uT(r.party)) }, { t: 'الإجمالي', r: 1, h: r => money(r.total) }, { t: 'السبب', h: r => esc((r.issues || []).map(x => x.code + ': ' + tr(SN_ISS[x.kind]) + (x.v != null ? ' ' + x.v + '%' : '')).join('، ')) },
      { t: '', h: r => r.mine ? `<span class="small muted">${esc(tr('مستندك: يعتمده غيرك'))}</span>` : `<button type="button" class="btn sm pri" data-pa="${r.id}">${esc(tr('اعتماد'))}</button> <button type="button" class="btn sm danger" data-pr="${r.id}">${esc(tr('رفض'))}</button>` }], rows, { empty: 'لا يوجد ما ينتظر الاعتماد' })}</div>`);
  $$('[data-pa]', page).forEach(b => b.onclick = () => modal(tr('اعتماد الخصم أو السعر'), field('ملاحظة (اختيارية)', inp('n', '', 'maxlength="500"')), { ok: tr('اعتماد'), onOk: async f => { await db.rpc('so_price_decide', { p_id: b.dataset.pa, p_ok: true, p_note: blank(f.n) }); toast(tr('اعتُمد')); route(); } }));
  $$('[data-pr]', page).forEach(b => b.onclick = () => modal(tr('رفض الخصم أو السعر'), field('السبب', inp('n', '', 'required maxlength="500"')), { ok: tr('رفض'), onOk: async f => { await db.rpc('so_price_decide', { p_id: b.dataset.pr, p_ok: false, p_note: f.n }); toast(tr('تم')); route(); } }));
};

/* ---------- lead scoring and automatic assignment ---------- */
const S7V_F = { source: 'المصدر', city: 'المدينة', value_min: 'القيمة المتوقعة لا تقل عن', has_email: 'لديه بريد', has_phone: 'لديه جوال', customer: 'عميل حالي', form: 'من نموذج الموقع', campaign: 'من حملة تسويقية' };
VIEWS['#/crmrules'] = async page => {
  if (!can('sales')) return s7vDeny(page);
  const [[r], ppl, leads, sset] = await Promise.all([db.get('crm_rules', { company_id: 'eq.' + S.cid }).catch(() => []), snPeople(),
    db.get('crm_leads', { company_id: 'eq.' + S.cid, stage: 'not.in.(won,lost)', score: 'not.is.null', order: 'score.desc', limit: 30, select: 'id,no,title,prospect,score,owner_id,assigned_how,city' }).catch(() => []), salesSet().catch(() => ({}))]);
  const v = r || { assign_mode: 'off', reps: [], regions: {}, score_rules: [], hot_from: 60 }, me = ((S.session || {}).user || {}).id;
  const mgr = has('owner', 'admin') || (sset.rep_managers || []).includes(me), un = {}; ppl.forEach(p => un[p.id] = p.name);
  const srcs = typeof CRM_SRC !== 'undefined' ? CRM_SRC : {};
  // the lead's source is picked by its name, never typed as a code
  const valBox = (f, val) => f === 'source' && Object.keys(srcs).length ? `<select data-rv aria-label="${esc(tr('القيمة'))}" style="width:140px">${(val && !srcs[val] ? opt(val, val, val) : '') + Object.entries(srcs).map(([k, n]) => opt(k, tr(n), val)).join('')}</select>` : `<input data-rv aria-label="${esc(tr('القيمة'))}" value="${esc(val == null ? '' : val)}" style="width:140px">`;
  const ruleRow = x => `<tr><td><select data-rf>${Object.entries(S7V_F).map(([k, n]) => opt(k, tr(n), x.f)).join('')}</select></td><td>${valBox(x.f, x.v)}</td><td><input data-rp type="number" min="-100" max="100" value="${esc(x.pts == null ? 10 : x.pts)}" style="width:80px"></td><td><button type="button" class="btn sm" data-rx>×</button></td></tr>`;
  const cityOf = id => Object.entries(v.regions || {}).filter(([, u]) => u === id).map(([c]) => c).join('، ');
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('تقييم العملاء المحتملين وتوزيعهم'))}</h1><div class="muted">${esc(tr('نقاط لكل محتمل بحسب قواعد المنشأة، وتوزيع آلي للمحتملين الجدد بلا مندوب (من نماذج الموقع والاستيراد والربط البرمجي) على المندوبين: بالتناوب أو بالمدينة أو للأقل حملا.'))}</div></div></div>
    <form class="card" id="s7vcr" novalidate><h2 style="margin-top:0">${esc(tr('التوزيع'))}</h2><div class="fg">${field('طريقة التوزيع', `<select name="mode">${[['off', 'بلا توزيع آلي'], ['round', 'بالتناوب'], ['region', 'بالمدينة (وإلا بالتناوب)'], ['load', 'للأقل فرصا مفتوحة']].map(([k, n]) => opt(k, tr(n), v.assign_mode)).join('')}</select>`)}
      <label class="row" style="gap:6px"><input type="checkbox" name="all" style="width:auto" ${v.assign_all ? 'checked' : ''}> ${esc(tr('وزّع أيضا ما يدخله غير المندوبين (استيراد مدير مثلا)'))}</label></div>
      <div class="tw"><table class="lines"><thead><tr><th>${esc(tr('المندوب'))}</th><th>${esc(tr('يستلم'))}</th><th>${esc(tr('مدنه (مفصولة بفاصلة)'))}</th></tr></thead><tbody>${ppl.map(p => `<tr><td>${esc(uN(p.name))}</td><td><input type="checkbox" data-rep="${p.id}" style="width:auto" ${(v.reps || []).includes(p.id) ? 'checked' : ''}></td><td><input data-cities="${p.id}" value="${esc(cityOf(p.id))}" style="min-width:200px"></td></tr>`).join('')}</tbody></table></div>
      <h2>${esc(tr('قواعد النقاط'))}</h2>
      <div class="tw"><table class="lines"><thead><tr><th>${esc(tr('الشرط'))}</th><th>${esc(tr('القيمة'))}</th><th>${esc(tr('النقاط'))}</th><th></th></tr></thead><tbody id="s7vrb">${(v.score_rules || []).map(ruleRow).join('')}</tbody></table></div>
      <div class="row" style="gap:8px;margin-top:8px"><button type="button" class="btn sm" id="s7vra">+ ${esc(tr('قاعدة'))}</button>${field('محتمل ساخن من (نقطة)', inp('hot', v.hot_from, 'type="number" min="1" max="1000" style="width:90px"'))}</div>
      ${mgr ? `<div class="row" style="gap:8px"><button class="btn pri">${esc(tr('حفظ'))}</button><button type="button" class="btn" id="s7vrs">${esc(tr('إعادة التقييم وتوزيع غير المسندة'))}</button></div>` : `<p class="small muted">${esc(tr('يعدّل القواعد المالك أو المدير أو مدير المبيعات.'))}</p>`}<div id="s7vce"></div></form>
    <div class="card"><h2 style="margin-top:0">${esc(tr('أعلى المحتملين المفتوحين تقييما'))}</h2>${tbl([{ t: 'الفرصة', h: l => `<a href="#/crm/${l.id}" class="num">${esc(l.no)}</a> ${esc(uT(l.title))}` }, { t: 'الجهة', h: l => esc(uT(l.prospect) || '') },
      { t: 'التقييم', r: 1, h: l => `<span class="badge ${l.score >= (v.hot_from || 60) ? 'ok' : 'info'}">${l.score}</span>` }, { t: 'المندوب', h: l => esc(un[l.owner_id] || '—') + (l.assigned_how ? ` <span class="small muted">(${esc(tr('آليا'))})</span>` : '') }], leads, { empty: 'لا توجد فرص مقيّمة' })}</div>`;
  const rb = $('#s7vrb', page);
  $('#s7vra', page).onclick = () => rb.insertAdjacentHTML('beforeend', ruleRow({ f: 'source', v: 'website', pts: 10 }));
  rb.addEventListener('click', e => { if (e.target.matches('[data-rx]')) e.target.closest('tr').remove(); });
  rb.addEventListener('change', e => { if (e.target.matches('[data-rf]')) $('[data-rv]', e.target.closest('tr')).parentElement.innerHTML = valBox(e.target.value, null); });
  if (!mgr) return;
  $('#s7vcr', page).onsubmit = async e => { e.preventDefault(); const f = formData(e.target);
    const reps = $$('[data-rep]', page).filter(x => x.checked).map(x => x.dataset.rep), regions = {};
    reps.forEach(id => String(($(`[data-cities="${id}"]`, page) || {}).value || '').split(/[,،]/).map(c => c.trim()).filter(c => c.length >= 2).forEach(c => regions[c] = id));
    const rules = $$('tr', rb).map(tr0 => ({ f: $('[data-rf]', tr0).value, v: $('[data-rv]', tr0).value.trim() || null, pts: +$('[data-rp]', tr0).value || 0 }));
    try { await db.rpc('crm_rules_set', { p_company: S.cid, p: { assign_mode: f.mode, assign_all: !!f.all, reps, regions, score_rules: rules, hot_from: +f.hot || 60 } }); toast(tr('تم الحفظ')); } catch (er) { showErr($('#s7vce', page), er); } };
  $('#s7vrs', page).onclick = e => busy(e.target, async () => { const n = await db.rpc('crm_rescore', { p_company: S.cid }); toast(tr('قُيّمت') + ' ' + n); route(); }).catch(er => toast(er.message));
};

/* ---------- the sales mailbox ---------- */
VIEWS['#/salesmail'] = async (page, arg, q) => {
  if (!can('sales')) return s7vDeny(page);
  const f = (q && q.get('f')) || 'open';
  const [[mb], mails, ps, lds, sset] = await Promise.all([db.get('sales_mailboxes', { company_id: 'eq.' + S.cid }).catch(() => []),
    db.get('sales_mails', Object.assign({ company_id: 'eq.' + S.cid, order: 'at.desc', limit: 300 }, f === 'open' ? { party_id: 'is.null', lead_id: 'is.null', ignored: 'eq.false' } : {})).catch(() => []),
    db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.customer', select: 'id,name', order: 'name' }).catch(() => []), db.get('crm_leads', { company_id: 'eq.' + S.cid, stage: 'not.in.(won,lost)', select: 'id,no,title', order: 'created_at.desc', limit: 500 }).catch(() => []), salesSet().catch(() => ({}))]);
  const me = ((S.session || {}).user || {}).id, mgr = has('owner', 'admin') || (sset.rep_managers || []).includes(me), pm = {}; ps.forEach(p => pm[p.id] = p.name);
  const stt = mb ? (mb.enabled ? (mb.last_status === 'ok' ? ['يعمل', 'ok'] : mb.last_status ? ['تعذر الاتصال', 'bad'] : ['بانتظار أول قراءة', 'wait']) : ['موقوف', '']) : null;
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('بريد المبيعات'))}</h1><div class="muted">${esc(tr('يقرأ وعد صندوق بريد المبيعات (قراءة فقط) كل بضع دقائق: رسالة العميل تُسجَّل في ملفه أو فرصته، ورسالة يرسلها المندوب مع نسخة مخفية (Bcc) إلى هذا الصندوق تُسجَّل في ملف المستلم. الإرسال يبقى من بريد المنشأة.'))}</div></div></div>
    <div class="card">${mb ? `<p>${esc(mb.email)} · <span class="badge ${stt[1]}">${esc(tr(stt[0]))}</span>${mb.last_check_at ? ' · ' + esc(tr('آخر قراءة')) + ' ' + fdate(saT(mb.last_check_at).slice(0, 10)) : ''} · ${esc(tr('المجموع'))} <span class="num">${mb.total}</span></p>` : `<p class="muted">${esc(tr('لم يُربط صندوق بعد.'))}</p>`}
      ${mgr ? `<div class="row" style="gap:6px"><button type="button" class="btn" id="s7vms">${esc(tr(mb ? 'تعديل الربط' : 'ربط صندوق المبيعات'))}</button>${mb && mb.enabled ? `<button type="button" class="btn danger" id="s7vmo">${esc(tr('إيقاف'))}</button>` : ''}</div>` : ''}</div>
    <div class="tabs" role="tablist"><a role="tab" class="tab ${f === 'open' ? 'on' : ''}" href="#/salesmail?f=open">${esc(tr('غير مربوطة'))}</a><a role="tab" class="tab ${f === 'all' ? 'on' : ''}" href="#/salesmail?f=all">${esc(tr('كل الرسائل'))}</a></div>
    <div class="card">${tbl([{ t: 'التاريخ', h: m => fdate(saT(m.at).slice(0, 10)) }, { t: 'الاتجاه', h: m => `<span class="badge ${m.direction === 'in' ? 'info' : ''}">${esc(tr(m.direction === 'in' ? 'وارد' : 'صادر'))}</span>` },
      { t: 'من', h: m => esc(uT(m.from_name) || '') + `<div class="small muted" dir="ltr">${esc(m.from_email || '')}</div>` }, { t: 'الموضوع', h: m => esc(uT(m.subject) || '') + (m.body ? `<div class="small muted" style="white-space:pre-wrap">${esc(uT(String(m.body).slice(0, 300)))}</div>` : '') },
      { t: 'مربوطة بـ', h: m => m.party_id ? `<a href="#/statement/${m.party_id}">${esc(pm[m.party_id] || '')}</a>` : m.lead_id ? `<a href="#/crm/${m.lead_id}">${esc(tr('فرصة'))}</a>` : m.ignored ? esc(tr('مُستبعدة')) : '—' },
      { t: '', h: m => `<button type="button" class="btn sm" data-ml="${m.id}">${esc(tr('ربط'))}</button>` }], mails, { empty: f === 'open' ? 'لا توجد رسائل تنتظر الربط' : 'لا توجد رسائل' })}</div>`;
  if ($('#s7vms', page)) $('#s7vms', page).onclick = () => modal(tr('ربط صندوق المبيعات'), `<p class="small">${esc(tr('استعمل كلمة مرور تطبيق (App password) لا كلمة المرور العادية. القراءة فقط: لا يُحذف شيء ولا يُعلَّم كمقروء ولا يُرسل.'))}</p>
      <div class="fg">${field('البريد', inp('e', mb ? mb.email : '', 'type="email" dir="ltr" required'))}${field('خادم IMAP', inp('h', mb ? mb.host : '', 'dir="ltr" placeholder="imap.gmail.com" required'))}${field('اسم المستخدم (فارغ = البريد)', inp('u', mb ? mb.username : '', 'dir="ltr"'))}${field('كلمة مرور التطبيق', inp('p', '', 'type="password" dir="ltr" autocomplete="new-password"'))}</div>`,
    { onOk: async x => { await db.rpc('sales_mailbox_set', { p_company: S.cid, p_email: x.e, p_host: x.h, p_username: blank(x.u), p_password: blank(x.p) }); toast(tr('تم الحفظ')); route(); } });
  if ($('#s7vmo', page)) $('#s7vmo', page).onclick = async () => { if (!await confirmBox(tr('إيقاف بريد المبيعات'), tr('تتوقف القراءة وتُحذف كلمة مرور التطبيق المحفوظة. تبقى الرسائل المسجلة.'), tr('إيقاف'))) return; await db.rpc('sales_mailbox_off', { p_company: S.cid }); route(); };
  $$('[data-ml]', page).forEach(b => b.onclick = () => { const m = mails.find(x => x.id === b.dataset.ml); if (!m) return;
    const d = modal(tr('ربط الرسالة'), `<div class="fg">${field('العميل', `<select name="p">${none(m.party_id)}${ps.map(p => opt(p.id, uN(p.name), m.party_id)).join('')}</select>`)}${field('الفرصة', `<select name="l">${none(m.lead_id)}${lds.map(l => opt(l.id, l.no + ' · ' + uT(l.title), m.lead_id)).join('')}</select>`)}
      <label class="row wide" style="gap:6px"><input type="checkbox" name="c" style="width:auto"> ${esc(tr('أضف المرسل جهة اتصال للعميل'))}</label></div><p class="small muted">${esc(tr('اترك الاثنين فارغين لاستبعاد الرسالة.'))}</p>`, {
      onOk: async x => { await db.rpc('sales_mail_link', { p_id: m.id, p_party: blank(x.p), p_lead: blank(x.l) });
        if (x.c && x.p && m.from_email && m.direction === 'in') await db.rpc('party_contact_save', { p_party: x.p, p_doc: { name: m.from_name || m.from_email, email: m.from_email } }).catch(e => toast(e.message));
        toast(tr('تم')); route(); } });
    return d; });
};

/* ---------- customer groups ---------- */
VIEWS['#/custgroups'] = async page => {
  if (!(can('sales') || has('owner', 'admin', 'finance'))) return s7vDeny(page);
  const gs = await db.rpc('customer_groups', { p_company: S.cid });
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('مجموعات العملاء'))}</h1><div class="muted">${esc(tr('شركة أم وفروعها حساب واحد في الائتمان: رصيد كل عضو وأوامره المفتوحة مقابل حد المجموعة. تُنشأ المجموعة من بطاقة العميل الفرع («مجموعة العميل»).'))}</div></div><div class="row"><button type="button" class="btn" id="s7vgx">${esc(tr('تصدير وطباعة'))}</button></div></div>
    <div id="s7vgt">${gs.length ? gs.map(g => { const ex = g.members.reduce((a, m) => a + n0(m.balance) + n0(m.open_orders), 0), over = g.limit != null && ex > n0(g.limit);
      return `<div class="card"><h2 style="margin-top:0">${esc(uN(g.name))}</h2><p>${esc(tr('حد المجموعة'))} ${g.limit != null ? money(g.limit) : '—'} · ${esc(tr('تعرض المجموعة'))} <b class="${over ? 'bad' : ''}">${money(ex)}</b>${g.limit != null ? ' · ' + esc(tr('المتاح')) + ' ' + money(Math.max(0, n0(g.limit) - ex)) : ''}</p>
        ${tbl([{ t: 'العميل', h: m => `<a href="#/statement/${m.id}">${esc(uN(m.name))}</a>${m.head ? ` <span class="badge">${esc(tr('رأس المجموعة'))}</span>` : ''}` }, { t: 'حده الخاص', r: 1, h: m => m.own_limit != null ? money(m.own_limit) : '—' },
          { t: 'الرصيد', r: 1, h: m => money(m.balance) }, { t: 'أوامر مفتوحة', r: 1, h: m => money(m.open_orders) }, { t: 'أقدم تأخير (يوما)', r: 1, h: m => n0(m.overdue_days) ? `<span class="num">${m.overdue_days}</span>` : '—' }], g.members, { search: false })}</div>`; }).join('')
      : `<div class="card"><p class="muted">${esc(tr('لا توجد مجموعات. افتح بطاقة العميل الفرع واختر «مجموعة العميل».'))}</p></div>`}</div>`;
  $('#s7vgx', page).onclick = () => exportMenu($('#s7vgt', page), tr('مجموعات العملاء'));
};

/* ---------- product options (configurator) ---------- */
VIEWS['#/itemopts'] = async (page, arg) => {
  if (!(can('sales') || can('items'))) return s7vDeny(page);
  const items = await db.get('items', { company_id: 'eq.' + S.cid, active: 'neq.false', select: 'id,code,name,sale_price', order: 'code' });
  const cur = arg && items.find(i => i.id === arg) ? arg : '';
  const os = cur ? await db.get('item_options', { item_id: 'eq.' + cur, active: 'eq.true', order: 'pos' }) : [];
  const all = await db.get('item_options', { company_id: 'eq.' + S.cid, active: 'eq.true', select: 'item_id' }).catch(() => []), withOpts = new Set(all.map(o => o.item_id));
  const row = o => `<tr><td><input data-g value="${esc(o.grp || '')}" maxlength="60" style="width:130px"></td><td><input data-n value="${esc(o.name || '')}" maxlength="80" style="width:150px"></td><td><input data-a type="number" step="0.01" value="${esc(o.price_add == null ? 0 : +o.price_add)}" style="width:100px"></td><td><input data-r type="checkbox" style="width:auto" ${o.required ? 'checked' : ''}></td><td><button type="button" class="btn sm" data-x>×</button></td></tr>`;
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('خيارات المنتجات وتسعيرها'))}</h1><div class="muted">${esc(tr('منتج بمواصفات يختارها العميل (القدرة، اللون، المقاس…): خيار واحد من كل مجموعة، ولكل خيار مبلغ يضاف إلى السعر. تظهر عند اختيار الصنف في العرض أو الأمر.'))}</div></div></div>
    <div class="card"><div class="fg">${field('الصنف', `<select id="s7voi">${none(cur)}${items.map(i => opt(i.id, i.code + ' · ' + uN(i.name) + (withOpts.has(i.id) ? ' ⚙' : ''), cur)).join('')}</select>`)}</div>
    ${cur ? `<div class="tw"><table class="lines"><thead><tr><th>${esc(tr('المجموعة'))}</th><th>${esc(tr('الخيار'))}</th><th>${esc(tr('يضاف إلى السعر'))}</th><th>${esc(tr('إلزامية'))}</th><th></th></tr></thead><tbody id="s7vob">${(os.length ? os : [{}]).map(row).join('')}</tbody></table></div>
      <div class="row" style="gap:8px;margin-top:8px"><button type="button" class="btn sm" id="s7voa">+ ${esc(tr('خيار'))}</button><button type="button" class="btn pri" id="s7vos">${esc(tr('حفظ'))}</button></div><div id="s7voe"></div>
      <p class="small muted">${esc(tr('المجموعة الإلزامية يجب اختيار خيار منها. خيار حُذف من القائمة يبقى في المستندات القديمة.'))}</p>` : ''}</div>`;
  $('#s7voi', page).onchange = e => location.hash = '#/itemopts' + (e.target.value ? '/' + e.target.value : '');
  if (!cur) return;
  const ob = $('#s7vob', page);
  $('#s7voa', page).onclick = () => ob.insertAdjacentHTML('beforeend', row({}));
  ob.addEventListener('click', e => { if (e.target.matches('[data-x]')) e.target.closest('tr').remove(); });
  $('#s7vos', page).onclick = e => busy(e.target, async () => {
    const rows = $$('tr', ob).map(t0 => ({ grp: $('[data-g]', t0).value.trim(), name: $('[data-n]', t0).value.trim(), add: +$('[data-a]', t0).value || 0, required: $('[data-r]', t0).checked })).filter(x => x.grp || x.name);
    const n = await db.rpc('item_options_set', { p_item: cur, p_opts: rows }); toast(tr('حُفظت الخيارات') + ' · ' + n); route(); }).catch(er => showErr($('#s7voe', page), er));
};
