/* ===== contracting and site work (0181): project tabs + workers' housing =====
   subs     — subcontracts and their progress claims (approval = the subcontractor's bill on the project's cost centre)
   site     — daily site report, material requests (issued from stock), equipment hours charged to the project
   pdocs    — drawings / specs / permits with revisions, RFIs, meeting minutes with action items
   handover — snag list, handover date and the defects-liability period; save the plan as a template
   cpmCard  — the critical path of the tasks (CPM in cpm.js) under the timeline
   #/housing — workers' housing: units, beds, who lives where */
const SC_ST = { active: ['ساري', 'ok'], closed: ['مغلق', ''] };
// retention falls due at handover + the defects-liability period (0269); null = no handover date yet
const prjRetDue = p => { if (!p.handover_date) return null; const d = new Date(p.handover_date + 'T12:00:00Z'); d.setUTCMonth(d.getUTCMonth() + (+p.defects_months || 0)); return d.toISOString().slice(0, 10); };
const dlg = (title, body, onOk, o = {}) => modal(title, body, Object.assign({ onOk: async (f, d) => { await onOk(f, d); route(); } }, o));

async function projectSubsTab(body, p) {
  const [subs, sups] = await Promise.all([db.get('subcontracts', { project_id: 'eq.' + p.id, order: 'created_at' }), prjNames('supplier')]);
  const cls = subs.length ? await db.get('subcontract_claims', { subcontract_id: 'in.(' + subs.map(s => s.id).join(',') + ')', order: 'seq' }) : [];
  const pn = {}; sups.forEach(x => pn[x.id] = x.name);
  const done = s => Math.max(0, ...cls.filter(c => c.subcontract_id === s.id && c.status === 'approved').map(c => +c.work_to_date));
  const held = s => cls.filter(c => c.subcontract_id === s.id && c.status === 'approved' && !c.retention_released).reduce((a, c) => a + n0(c.retention), 0);
  body.innerHTML = `<div class="grid" style="margin-bottom:14px">${[['قيمة عقود الباطن', subs.reduce((a, s) => a + n0(s.value), 0)], ['المنجز المعتمد', subs.reduce((a, s) => a + done(s), 0)], ['محتجز ضمان لديكم', subs.reduce((a, s) => a + held(s), 0)]]
      .map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num">${money(v)}</div></div>`).join('')}</div>
    <div class="card"><div class="row" style="justify-content:space-between;align-items:center"><h2>${esc(tr('عقود مقاولي الباطن'))}</h2><button class="btn pri" id="scn">${esc(tr('+ عقد باطن'))}</button></div>
      ${tbl([{ t: 'الرقم', h: s => `<span class="num">${esc(s.no)}</span>` }, { t: 'المقاول', h: s => esc(pn[s.party_id] || '') }, { t: 'النطاق', k: 'scope' }, { t: 'القيمة', r: 1, h: s => money(s.value) },
        { t: 'المنجز', r: 1, h: s => money(done(s)) + ` <span class="muted small num">${s.value ? Math.round(done(s) / s.value * 100) : 0}%</span>` }, { t: 'المحتجز', r: 1, h: s => money(held(s)) + ` <span class="muted small num">(${+s.retention_pct}%)</span>` },
        { t: 'الحالة', h: s => `<span class="badge ${SC_ST[s.status][1]}">${esc(tr(SC_ST[s.status][0]))}</span>` }], subs, { onRow: true, empty: 'لا توجد عقود باطن لهذا المشروع' })}</div>
    <p class="muted small">${esc(tr('المستخلص = قيمة الأعمال المنجزة حتى تاريخه ناقص ما سبق اعتماده. عند الاعتماد تُنشأ فاتورة المقاول على مركز تكلفة المشروع (حساب 5400) ويبقى محتجز الضمان مستحقا عليها حتى يُفرج عنه.'))}</p>`;
  const form = s => dlg(s ? s.no : tr('عقد باطن'), `<div class="fg">${field('المقاول (من الموردين)', `<select name="party" ${s ? 'disabled' : 'required'}>${s ? '' : `<option value="">${esc(tr('اختر'))}</option>`}${sups.filter(x => x.active !== false || (s && x.id === s.party_id)).map(x => opt(x.id, uN(x.name), s && s.party_id)).join('')}</select>`)}
      ${field('قيمة العقد قبل الضريبة', inp('value', s ? s.value : '', 'type="number" step="0.01" min="0" required'))}${field('نسبة محتجز الضمان %', inp('ret', s ? s.retention_pct : 5, `type="number" step="0.5" min="0" max="20" ${s && cls.some(c => c.subcontract_id === s.id) ? 'readonly' : ''}`))}
      ${field('الضريبة', `<select name="vat">${opt('15', '15%', s ? String(+s.vat_rate) : '15')}${opt('0', '0%', s ? String(+s.vat_rate) : '15')}</select>`)}${field('نطاق الأعمال', `<textarea name="scope" rows="2" required>${esc(s ? s.scope : '')}</textarea>`, 'wide')}
      ${s ? field('الحالة', `<select name="status">${opt('active', tr('ساري'), s.status)}${opt('closed', tr('مغلق'), s.status)}</select>`) : ''}</div>
      <p class="muted small">${esc(tr('نسبة المحتجز شرط في العقد بينكم، لا نسبة نظامية.'))}</p>`,
    f => { if (!s && !f.party) throw new Error(tr('اختر المقاول')); return db.rpc('sc_save', { p_project: p.id, p_doc: { id: s ? s.id : null, party: s ? s.party_id : f.party, value: +f.value, retention: +f.ret || 0, vat: +f.vat, scope: f.scope, status: f.status || null } }); });
  $('#scn', body).onclick = () => form(null);
  bindRows(body, subs, s => {
    const sc = cls.filter(c => c.subcontract_id === s.id), dr = sc.find(c => c.status === 'draft');
    const d = modal(s.no + ' — ' + (pn[s.party_id] || ''), `<p>${esc(uT(s.scope))}</p><p class="small">${esc(tr('القيمة'))} ${money(s.value)} · ${esc(tr('المنجز المعتمد'))} ${money(done(s))} · ${esc(tr('المحتجز'))} ${money(held(s))}</p>
      ${tbl([{ t: '#', h: c => `<span class="num">${c.seq}</span>` }, { t: 'حتى', h: c => fdate(c.period_to) }, { t: 'المنجز حتى تاريخه', r: 1, h: c => money(c.work_to_date) }, { t: 'هذا المستخلص', r: 1, h: c => money(c.this_gross) },
        { t: 'المحتجز', r: 1, h: c => money(c.retention) }, { t: 'الحالة', h: c => c.status === 'approved' ? (c.bill_id ? `<a href="#/purchases/${c.bill_id}">${esc(tr('معتمد — الفاتورة'))}</a>` : badge('approved')) : badge('draft') }], sc, { empty: 'لا توجد مستخلصات' })}
      <div class="row" style="gap:6px;flex-wrap:wrap;margin-top:8px">${s.status === 'active' ? `<button type="button" class="btn pri" id="scc">${esc(tr(dr ? 'تعديل المستخلص المسودة' : '+ مستخلص'))}</button>` : ''}
        ${dr && can('purch') ? `<button type="button" class="btn" id="sca">${esc(tr('اعتماد المستخلص وإنشاء الفاتورة'))}</button>` : ''}${held(s) > 0 && can('purch') ? `<button type="button" class="btn" id="scr">${esc(tr('الإفراج عن المحتجز'))}</button>` : ''}
        <button type="button" class="btn" id="sce">${esc(tr('تعديل العقد'))}</button></div>`, { wide: true });
    if ($('#scc', d)) $('#scc', d).onclick = () => dlg(tr('مستخلص'), `<div class="fg">${field('الأعمال حتى تاريخ', inp('to', dr ? dr.period_to : today(), 'type="date" required'))}
        ${field('قيمة الأعمال المنجزة حتى تاريخه (تراكمي)', inp('w', dr ? dr.work_to_date : '', `type="number" step="0.01" min="${done(s)}" max="${s.value}" required`))}${field('ملاحظة', inp('note', dr ? dr.note || '' : ''), 'wide')}</div>
        <p class="muted small">${esc(tr('آخر مستخلص معتمد'))}: ${money(done(s))} · ${esc(tr('قيمة العقد'))}: ${money(s.value)}</p>`,
      f => db.rpc('sc_claim_save', { p_sub: s.id, p_period_to: f.to, p_work_to_date: +f.w, p_note: f.note || null }));
    if ($('#sca', d)) $('#sca', d).onclick = () => dlg(tr('اعتماد المستخلص'), `<p>${esc(tr('هذا المستخلص'))}: <b>${money(dr.this_gross)}</b> + ${esc(tr('الضريبة'))} · ${esc(tr('المحتجز'))} ${money(dr.retention)}</p>${field('رقم فاتورة المقاول (اختياري)', inp('ref', '', 'maxlength="40"'))}`,
      f => db.rpc('sc_claim_approve', { p_claim: dr.id, p_ref: f.ref || null }), { ok: 'اعتماد' });
    if ($('#scr', d)) $('#scr', d).onclick = async () => { const due = prjRetDue(p);
      if (due && today() >= due) { if (!await confirmBox(tr('الإفراج عن المحتجز'), tr('يصبح محتجز الضمان مستحق الدفع للمقاول بعد انتهاء فترة الضمان أو حسب العقد.'), tr('إفراج'))) return;
        try { const n = await db.rpc('sc_retention_release', { p_sub: s.id }); toast(tr('أُفرج عن') + ' ' + money(n)); route(); } catch (e) { toast(e.message); } return; }
      d.close();
      modal(tr('الإفراج عن المحتجز'), `<p class="note">${esc(due ? tr('فترة ضمان العيوب تنتهي في') + ' ' + fdate(due) : tr('لم يُسجَّل تاريخ تسليم المشروع'))}. ${esc(tr('اكتب سبب الإفراج قبلها (مثل نص العقد).'))}</p>
        <div class="fg">${field('السبب', inp('r', '', 'required minlength="3" maxlength="300"'), 'wide')}</div>`,
        { ok: 'إفراج', onOk: async f => { const n = await db.rpc('sc_retention_release', { p_sub: s.id, p_reason: f.r }); toast(tr('أُفرج عن') + ' ' + money(n)); route(); } }); };
    $('#sce', d).onclick = () => form(s);
  });
}

async function projectSiteTab(body, p) {
  const [reps, mrs, eqs, items] = await Promise.all([db.get('project_daily_reports', { project_id: 'eq.' + p.id, order: 'date.desc', limit: 60 }),
    db.get('project_material_requests', { project_id: 'eq.' + p.id, order: 'created_at.desc' }), db.get('project_equipment_logs', { project_id: 'eq.' + p.id, order: 'date.desc', limit: 200 }),
    prjNames('item')]);
  const im = {}; items.forEach(i => im[i.id] = i); const mrl = l => esc(uN((im[l.item] || {}).name) || '?') + ' × <span class="num">' + +l.qty + '</span>' + (+l.issued ? ` <span class="small muted">(${esc(tr('صُرف'))} <span class="num">${+l.issued}</span>)</span>` : '');
  const MR = { requested: ['بانتظار الصرف', 'wait'], partial: ['صُرف جزء منه', 'wait'], issued: ['صُرف', 'ok'], rejected: ['مرفوض', 'bad'] };
  body.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between;align-items:center"><h2>${esc(tr('التقرير اليومي للموقع'))}</h2><button class="btn pri" id="drn">${esc(tr('+ تقرير اليوم'))}</button></div>
      ${tbl([{ t: 'التاريخ', h: r => fdate(r.date) }, { t: 'العمال', r: 1, h: r => `<span class="num">${r.workers ?? '—'}</span>` }, { t: 'الطقس', h: r => esc(r.weather || '') }, { t: 'الأعمال المنجزة', h: r => esc(String(r.work_done).slice(0, 120)) },
        { t: 'معوقات', h: r => r.issues ? `<span class="badge wait">${esc(tr('نعم'))}</span>` : '' }], reps, { onRow: true, empty: 'لا توجد تقارير' })}</div>
    <div class="card"><div class="row" style="justify-content:space-between;align-items:center"><h2>${esc(tr('طلبات مواد الموقع'))}</h2><button class="btn" id="mrn">${esc(tr('+ طلب مواد'))}</button></div>
      ${tbl([{ t: 'الرقم', h: m => `<span class="num">${esc(m.no || '')}</span>` }, { t: 'المواد', h: m => (m.lines || []).map(mrl).join('، ') },
        { t: 'مطلوبة قبل', h: m => fdate(m.needed_by) }, { t: 'الحالة', h: m => `<span class="badge ${MR[m.status][1]}">${esc(tr(MR[m.status][0]))}</span>` }], mrs, { onRow: true, empty: 'لا توجد طلبات' })}</div>
    <div class="card"><div class="row" style="justify-content:space-between;align-items:center;flex-wrap:wrap;gap:6px"><h2>${esc(tr('ساعات المعدات'))}</h2><div class="row" style="gap:6px">
        <button class="btn" id="eqn">${esc(tr('+ ساعات معدة'))}</button>${can('je') ? `<button class="btn" id="eqp">${esc(tr('تحميل التكلفة على المشروع'))}</button>` : ''}</div></div>
      ${tbl([{ t: 'التاريخ', h: e => fdate(e.date) }, { t: 'المعدة', k: 'equipment' }, { t: 'الساعات', r: 1, h: e => `<span class="num">${+e.hours}</span>` }, { t: 'سعر الساعة', r: 1, h: e => money(e.rate) },
        { t: 'التكلفة', r: 1, h: e => money(e.amount) }, { t: '', h: e => e.entry_id ? `<span class="badge ok">${esc(tr('محمّلة'))}</span>` : `<span class="badge wait">${esc(tr('لم تُحمّل'))}</span>` }], eqs, { onRow: true, empty: 'لا توجد ساعات' })}
      <p class="muted small">${esc(tr('التحميل ينقل التكلفة من مصروف المعدات العام إلى مركز تكلفة المشروع (مدين 5250 للمشروع، دائن 5250 العام)؛ إيجار المعدات من مورد يُسجل بفاتورته على مركز المشروع.'))}</p></div>`;
  const repForm = r => dlg(tr('التقرير اليومي'), `<div class="fg">${field('التاريخ', inp('date', r ? r.date : today(), `type="date" required max="${today()}"`))}${field('عدد العمال', inp('workers', r ? r.workers ?? '' : '', 'type="number" min="0"'))}
      ${field('الطقس', inp('weather', r ? r.weather || '' : '', 'maxlength="60"'))}${field('المعدات العاملة', inp('equipment', r ? r.equipment || '' : '', 'maxlength="300"'))}
      ${field('الأعمال المنجزة اليوم', `<textarea name="work_done" rows="3" required>${esc(r ? r.work_done : '')}</textarea>`, 'wide')}${field('المعوقات والتأخير', `<textarea name="issues" rows="2">${esc(r ? r.issues || '' : '')}</textarea>`, 'wide')}
      ${field('السلامة والحوادث', `<textarea name="safety" rows="2">${esc(r ? r.safety || '' : '')}</textarea>`, 'wide')}${field('الزوار والتعليمات', inp('visitors', r ? r.visitors || '' : '', 'maxlength="300"'), 'wide')}</div>`,
    async f => { const row = { date: f.date, workers: f.workers === '' ? null : +f.workers, weather: blank(f.weather), equipment: blank(f.equipment), work_done: f.work_done, issues: blank(f.issues), safety: blank(f.safety), visitors: blank(f.visitors) };
      if (r) await db.upd('project_daily_reports', { id: 'eq.' + r.id }, row); else await db.ins('project_daily_reports', Object.assign(row, { company_id: S.cid, project_id: p.id })); }, { wide: true });
  $('#drn', body).onclick = () => repForm(null);
  const mrForm = () => dlg(tr('طلب مواد للموقع'), `<div class="fg">${field('مطلوبة قبل', inp('need', '', 'type="date"'))}${field('ملاحظة', inp('note', ''), 'wide')}</div>
      <div class="tw"><table class="lines"><thead><tr><th>${esc(tr('الصنف'))}</th><th>${esc(tr('الكمية'))}</th></tr></thead><tbody>${[0, 1, 2, 3, 4].map(i => `<tr><td><select name="it${i}" aria-label="${esc(tr('الصنف'))} ${i + 1}"><option value="">—</option>${items.filter(x => x.active !== false).map(x => opt(x.id, x.code + ' · ' + uN(x.name))).join('')}</select></td><td><input name="q${i}" type="number" min="0" step="0.001" style="width:100px" aria-label="${esc(tr('الكمية'))} ${i + 1}"></td></tr>`).join('')}</tbody></table></div>`,
    async f => { const lines = [0, 1, 2, 3, 4].filter(i => f['it' + i] && +f['q' + i] > 0).map(i => ({ item: f['it' + i], qty: +f['q' + i] }));
      if (!lines.length) throw new Error(tr('أضف صنفا وكمية'));
      await db.ins('project_material_requests', { company_id: S.cid, project_id: p.id, needed_by: blank(f.need), note: blank(f.note), lines }); }, { wide: true });
  $('#mrn', body).onclick = mrForm;
  const eqForm = () => dlg(tr('ساعات معدة'), `<div class="fg">${field('التاريخ', inp('date', today(), `type="date" required max="${today()}"`))}${field('المعدة', inp('eq', '', 'required maxlength="80"'))}
      ${field('الساعات', inp('h', '', 'type="number" step="0.5" min="0.5" max="24" required'))}${field('سعر الساعة', inp('rate', '', 'type="number" step="0.01" min="0" required'))}${field('ملاحظة', inp('note', ''), 'wide')}</div>`,
    f => db.ins('project_equipment_logs', { company_id: S.cid, project_id: p.id, date: f.date, equipment: f.eq, hours: +f.h, rate: +f.rate, note: blank(f.note) }));
  $('#eqn', body).onclick = eqForm;
  if ($('#eqp', body)) $('#eqp', body).onclick = () => busy($('#eqp', body), async () => { try { const n = await db.rpc('project_equipment_post', { p_project: p.id, p_through: today() }); toast(tr('حُمّلت') + ' ' + n); route(); } catch (e) { toast(e.message); } });
  const cards = $$('.card', body);
  bindRows(cards[0], reps, r => repForm(r));
  bindRows(cards[1], mrs, async m => { if (can('stock') && ['requested', 'partial'].includes(m.status)) return mrIssue((await db.rpc('site_requests', { p_company: S.cid }).catch(() => [])).find(x => x.id === m.id) || Object.assign({}, m, { lines: (m.lines || []).map((l, i) => Object.assign({ i, name: (im[l.item] || {}).name, unit: (im[l.item] || {}).unit }, l)) }));
    modal(m.no || '', `<p>${(m.lines || []).map(mrl).join('<br>')}</p>${m.note ? `<p class="small" data-nt>${esc(m.note)}</p>` : ''}${m.reason ? `<p class="note small" data-nt>${esc(m.reason)}</p>` : ''}`); });
  bindRows(cards[2], eqs, e => { if (e.entry_id && !has('owner', 'admin', 'finance')) return;
    confirmBox(tr('حذف'), tr(e.entry_id ? 'تُحذف الساعات ويُعكس قيدها.' : 'تُحذف الساعات.'), tr('حذف')).then(async y => { if (!y) return; try { await db.del('project_equipment_logs', { id: 'eq.' + e.id }); route(); } catch (er) { toast(er.message); } }); });
}

// 0376: the storekeeper issues what he has; the rest stays open, or is closed with its reason
function mrIssue(m) {
  const left = l => Math.round((n0(l.qty) - n0(l.issued)) * 1000) / 1000, open = m.lines.filter(l => left(l) > 0);
  const d = dlg(tr('صرف طلب المواد') + ' ' + (m.no || ''), `${m.project ? `<p class="small muted"><span class="num">${esc(m.project_no || '')}</span> <span data-nt>${esc(m.project)}</span>${m.by ? ' · ' + esc(tr('طلبه')) + ' ' + esc(m.by) : ''}</p>` : ''}${m.note ? `<p class="small" data-nt>${esc(m.note)}</p>` : ''}
      <div class="tw"><table class="lines"><thead><tr><th>${esc(tr('الصنف'))}</th><th class="r">${esc(tr('المتبقي'))}</th>${open.some(l => l.stock != null) ? `<th class="r">${esc(tr('الرصيد'))}</th>` : ''}<th>${esc(tr('يُصرف الآن'))}</th></tr></thead><tbody>${open.map(l => `<tr><td><span data-nt>${esc(l.name || '?')}</span> <span class="small muted">${esc(uN(l.unit) || '')}</span></td><td class="r num">${left(l)}</td>${l.stock != null ? `<td class="r num ${n0(l.stock) < left(l) ? 'bad' : ''}" data-mrs="${l.i}">${n0(l.stock)}</td>` : ''}<td><input type="number" name="q${l.i}" min="0" max="${left(l)}" step="0.001" style="width:100px" value="${l.stock != null ? Math.max(0, Math.min(left(l), n0(l.stock))) : left(l)}" aria-label="${esc(tr('يُصرف الآن'))} ${esc(uN(l.name) || '')}"></td></tr>`).join('')}</tbody></table></div>
      <div class="fg"><div id="mrw"></div>${field('الباقي', `<select name="rest">${opt('open', tr('يبقى الطلب مفتوحا للباقي'))}${opt('close', tr('لن يُصرف الباقي'))}</select>`)}${field('السبب إن لم يُصرف الباقي', inp('reason', '', 'maxlength="300"'), 'wide')}</div>`,
    f => db.rpc('mr_issue', { p_id: m.id, p_warehouse: f.warehouse || f.wh || null, p_lines: open.map(l => ({ i: l.i, qty: +f['q' + l.i] || 0 })), p_close: f.rest === 'close', p_reason: blank(f.reason) }), { wide: true, ok: tr('حفظ') });
  // 0379: what the chosen warehouse holds, not the sum of them all; changing it proposes again
  const fill = () => { const s = $('select[name=warehouse]', d); if (!s) return; open.forEach(l => { if (!l.wh) return; const q = Math.max(0, n0(l.wh[s.value])), c = $(`[data-mrs="${l.i}"]`, d), i = $(`[name=q${l.i}]`, d); c.textContent = q; c.classList.toggle('bad', q < left(l)); i.value = Math.min(left(l), q); }); };
  if (typeof whField === 'function') whField(null, 'يُصرف من مستودع').then(h => { const w = $('#mrw', d); if (!w) return; w.outerHTML = h; const s = $('select[name=warehouse]', d); if (s) { s.onchange = fill; fill(); } }).catch(() => {});
}
VIEWS['#/sitereqs'] = async page => {
  if (!can('stock')) { page.innerHTML = `<div class="note">${esc(tr('هذه الصفحة لأمين المخزن.'))}</div>`; return; }
  const rows = await db.rpc('site_requests', { p_company: S.cid }), ST = { requested: ['بانتظار الصرف', 'wait'], partial: ['صُرف جزء منه', 'wait'], issued: ['صُرف', 'ok'], short: ['صُرف جزء وأُغلق', 'wait'], rejected: ['مرفوض', 'bad'] }, live = r => ['requested', 'partial'].includes(r.status);
  rows.forEach(r => { if (r.status === 'issued' && r.lines.some(l => +l.qty > +l.issued) && r.lines.some(l => +l.issued)) r.status = 'short'; });
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('طلبات مواد المشاريع'))}</h1><div class="muted">${esc(tr('ما طلبته مواقع المشاريع من المخزون: اصرف المتوفر، ويبقى الباقي مفتوحا أو يُغلق بسببه.'))}</div></div></div>
    <div class="card">${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.no || '')}</span>` }, { t: 'المشروع', h: r => `<span class="num small muted">${esc(r.project_no || '')}</span> <span data-nt>${esc(r.project)}</span>` },
      { t: 'المواد', h: r => r.lines.map(l => `<span data-nt>${esc(l.name || '?')}</span> × <span class="num">${+l.qty}</span>${+l.issued ? ` <span class="small muted">(${esc(tr('صُرف'))} <span class="num">${+l.issued}</span>)</span>` : ''}`).join('، ') },
      { t: 'مطلوبة قبل', h: r => fdate(r.needed_by) + (live(r) && r.needed_by && r.needed_by < today() ? ` <span class="badge bad">${esc(tr('متأخر'))}</span>` : '') }, { t: 'الحالة', h: r => `<span class="badge ${ST[r.status][1]}">${esc(tr(ST[r.status][0]))}</span>` }], rows, { onRow: true, cards: true, empty: 'لا توجد طلبات' })}</div>`;
  bindRows(page, rows, r => live(r) ? mrIssue(r) : modal(r.no || '', `<p>${r.lines.map(l => `<span data-nt>${esc(l.name || '?')}</span>: ${esc(tr('صُرف'))} <span class="num">${+l.issued}</span> / <span class="num">${+l.qty}</span>`).join('<br>')}</p>${r.reason ? `<p class="note small" data-nt>${esc(r.reason)}</p>` : ''}`));
};

async function projectDocsTab(body, p) {
  const [docs, rfis, mts] = await Promise.all([db.get('project_docs', { project_id: 'eq.' + p.id, order: 'created_at.desc', select: 'id,kind,title,rev,status,file_name,size,created_at' }),
    db.get('project_rfis', { project_id: 'eq.' + p.id, order: 'created_at.desc' }), db.get('project_meetings', { project_id: 'eq.' + p.id, order: 'date.desc' })]);
  const KIND = { drawing: 'مخطط', spec: 'مواصفات', contract: 'عقد', permit: 'تصريح', report: 'تقرير', other: 'أخرى' }, RS = { open: ['مفتوح', 'wait'], answered: ['أُجيب', 'ok'], closed: ['مغلق', ''] };
  const openActs = mts.flatMap(m => (m.actions || []).filter(a => !a.done).map(a => Object.assign({ m }, a)));
  body.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between;align-items:center"><h2>${esc(tr('مستندات المشروع'))}</h2><button class="btn pri" id="pdn">${esc(tr('+ مستند'))}</button></div>
      ${tbl([{ t: 'النوع', h: d => esc(tr(KIND[d.kind])) }, { t: 'العنوان', h: d => esc(uT(d.title)) + (d.status === 'superseded' ? ` <span class="badge">${esc(tr('مُستبدل'))}</span>` : '') }, { t: 'المراجعة', h: d => `<span class="num">${esc(d.rev || '—')}</span>` },
        { t: 'الملف', h: d => d.file_name ? `<a href="#" data-of="${d.id}">${esc(d.file_name)}</a> <span class="muted small num">${Math.round(n0(d.size) / 1024)} KB</span>` : '—' }, { t: 'التاريخ', h: d => fdate(saT(d.created_at).slice(0, 10)) }], docs, { empty: 'لا توجد مستندات' })}</div>
    <div class="card"><div class="row" style="justify-content:space-between;align-items:center"><h2>${esc(tr('طلبات الاستيضاح (RFI)'))}</h2><button class="btn" id="rfn">${esc(tr('+ استيضاح'))}</button></div>
      ${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.no || '')}</span>` }, { t: 'الموضوع', k: 'subject' }, { t: 'موجه إلى', h: r => esc(r.asked_to || '') }, { t: 'الرد قبل', h: r => fdate(r.due_date) + (r.status === 'open' && r.due_date && r.due_date < today() ? ` <span class="badge bad">${esc(tr('متأخر'))}</span>` : '') },
        { t: 'الحالة', h: r => `<span class="badge ${RS[r.status][1]}">${esc(tr(RS[r.status][0]))}</span>` }], rfis, { onRow: true, empty: 'لا توجد طلبات استيضاح' })}</div>
    <div class="card"><div class="row" style="justify-content:space-between;align-items:center"><h2>${esc(tr('محاضر الاجتماعات'))}</h2><button class="btn" id="mtn">${esc(tr('+ محضر'))}</button></div>
      ${openActs.length ? `<p class="small"><b>${esc(tr('مهام مفتوحة من الاجتماعات'))}:</b> ${openActs.map(a => esc(uT(a.text)) + (a.owner ? ' — ' + esc(a.owner) : '') + (a.due ? ' <span class="num">' + fdate(a.due) + '</span>' : '')).join(' · ')}</p>` : ''}
      ${tbl([{ t: 'التاريخ', h: m => fdate(m.date) }, { t: 'الاجتماع', k: 'title' }, { t: 'الحضور', h: m => esc(String(m.attendees || '').slice(0, 80)) }, { t: 'المهام', r: 1, h: m => `<span class="num">${(m.actions || []).filter(a => a.done).length}/${(m.actions || []).length}</span>` }], mts, { onRow: true, empty: 'لا توجد محاضر' })}</div>`;
  $$('[data-of]', body).forEach(a => a.onclick = e => { e.preventDefault(); openAttachment(a.dataset.of, 'project_docs'); });
  $('#pdn', body).onclick = () => dlg(tr('مستند'), `<div class="fg">${field('النوع', `<select name="kind">${Object.entries(KIND).map(([k, t]) => opt(k, tr(t))).join('')}</select>`)}${field('العنوان', inp('title', '', 'required maxlength="150"'))}
      ${field('رقم المراجعة', inp('rev', '', 'maxlength="20" dir="ltr"'))}${field('يحل محل', `<select name="sup"><option value="">—</option>${docs.filter(d => d.status === 'current').map(d => opt(d.id, uT(d.title) + (d.rev ? ' (' + d.rev + ')' : ''))).join('')}</select>`)}
      <div class="wide"><label for="pdf1">${esc(tr('الملف (حتى 5 ميجابايت)'))}</label><input type="file" id="pdf1"></div></div>`,
    async f => { const fl = $('#pdf1').files[0]; let row = { company_id: S.cid, project_id: p.id, kind: f.kind, title: f.title, rev: blank(f.rev) };
      if (fl) { if (fl.size > 5 * 1048576) throw new Error(tr('حجم الملف أكبر من 5 ميجابايت')); row = Object.assign(row, { file_name: fl.name.slice(0, 150), mime: fl.type || 'application/octet-stream', data: await blobB64(fl) }); }
      await db.ins('project_docs', row); if (f.sup) await db.upd('project_docs', { id: 'eq.' + f.sup }, { status: 'superseded' }); });
  const rfiForm = r => dlg(r ? r.no : tr('طلب استيضاح'), `<div class="fg">${field('الموضوع', inp('subject', r ? r.subject : '', 'required maxlength="150"'), 'wide')}${field('السؤال', `<textarea name="question" rows="3" required>${esc(r ? r.question : '')}</textarea>`, 'wide')}
      ${field('موجه إلى (الاستشاري، المالك…)', inp('to', r ? r.asked_to || '' : '', 'maxlength="100"'))}${field('الرد مطلوب قبل', inp('due', r ? r.due_date || '' : '', 'type="date"'))}
      ${r ? field('الرد', `<textarea name="answer" rows="3">${esc(r.answer || '')}</textarea>`, 'wide') + field('الحالة', `<select name="status">${Object.entries(RS).map(([k, [t]]) => opt(k, tr(t), r.status)).join('')}</select>`) : ''}</div>`,
    async f => { const row = { subject: f.subject, question: f.question, asked_to: blank(f.to), due_date: blank(f.due) };
      if (r) await db.upd('project_rfis', { id: 'eq.' + r.id }, Object.assign(row, { answer: blank(f.answer), status: f.status, answered_on: f.answer && !r.answered_on ? today() : r.answered_on }));
      else await db.ins('project_rfis', Object.assign(row, { company_id: S.cid, project_id: p.id })); }, { wide: true });
  $('#rfn', body).onclick = () => rfiForm(null);
  const mtForm = m => { const acts = (m && m.actions) || [];
    dlg(m ? uT(m.title) : tr('محضر اجتماع'), `<div class="fg">${field('التاريخ', inp('date', m ? m.date : today(), 'type="date" required'))}${field('عنوان الاجتماع', inp('title', m ? m.title : '', 'required maxlength="150"'))}
      ${field('الحضور', inp('att', m ? m.attendees || '' : '', 'maxlength="500"'), 'wide')}${field('المحضر', `<textarea name="minutes" rows="4">${esc(m ? m.minutes || '' : '')}</textarea>`, 'wide')}</div>
      <h3>${esc(tr('المهام المتفق عليها'))}</h3><div class="tw"><table class="lines"><tbody>${[...acts, {}, {}, {}].slice(0, Math.max(acts.length + 2, 3)).map((a, i) => `<tr><td><input name="at${i}" value="${esc(a.text || '')}" placeholder="${esc(tr('المهمة'))}" aria-label="${esc(tr('المهمة'))} ${i + 1}"></td><td><input name="ao${i}" value="${esc(a.owner || '')}" placeholder="${esc(tr('المسؤول'))}" aria-label="${esc(tr('المسؤول'))} ${i + 1}" style="width:120px"></td><td><input name="ad${i}" type="date" value="${esc(a.due || '')}" aria-label="${esc(tr('الموعد'))} ${i + 1}"></td><td><label class="row small" style="gap:4px"><input type="checkbox" name="ax${i}" ${a.done ? 'checked' : ''} style="width:auto">${esc(tr('تمت'))}</label></td></tr>`).join('')}</tbody></table></div>`,
      async f => { const actions = Object.keys(f).filter(k => /^at\d+$/.test(k) && f[k]).map(k => { const i = k.slice(2); return { text: f[k], owner: f['ao' + i] || null, due: f['ad' + i] || null, done: !!f['ax' + i] }; });
        const row = { date: f.date, title: f.title, attendees: blank(f.att), minutes: blank(f.minutes), actions };
        if (m) await db.upd('project_meetings', { id: 'eq.' + m.id }, row); else await db.ins('project_meetings', Object.assign(row, { company_id: S.cid, project_id: p.id })); }, { wide: true }); };
  $('#mtn', body).onclick = () => mtForm(null);
  const cards = $$('.card', body);
  bindRows(cards[1], rfis, r => rfiForm(r));
  bindRows(cards[2], mts, m => mtForm(m));
}

async function projectHandoverTab(body, p) {
  const sn = await db.get('project_snags', { project_id: 'eq.' + p.id, order: 'created_at' });
  const ST = { open: ['مفتوحة', 'wait'], fixed: ['أُصلحت', 'ok'], closed: ['مغلقة', ''] };
  const dEnd = p.handover_date && p.defects_months != null ? (() => { const d = new Date(p.handover_date + 'T12:00:00Z'); d.setUTCMonth(d.getUTCMonth() + +p.defects_months); return d.toISOString().slice(0, 10); })() : null;
  const left = dEnd ? Math.round((new Date(dEnd) - new Date(today())) / 864e5) : null;
  body.innerHTML = `<div class="grid" style="margin-bottom:14px">${[['تاريخ التسليم للعميل', p.handover_date ? fdate(p.handover_date) : '—'], ['نهاية فترة ضمان العيوب', dEnd ? fdate(dEnd) : '—'],
      ['متبقٍ على نهاية الضمان', left == null ? '—' : left < 0 ? tr('انتهت') : left + ' ' + tr('يوم')], ['ملاحظات مفتوحة', sn.filter(s => s.status === 'open').length]]
      .map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num">${esc(String(v))}</div></div>`).join('')}</div>
    ${!p.handover_date ? `<div class="note">${esc(tr('سجّل تاريخ التسليم وفترة ضمان العيوب من «تعديل» المشروع.'))}</div>` : ''}
    <div class="card"><div class="row" style="justify-content:space-between;align-items:center;flex-wrap:wrap;gap:6px"><h2>${esc(tr('قائمة الملاحظات (Snag list)'))}</h2><div class="row" style="gap:6px">
        <button class="btn pri" id="sgn">${esc(tr('+ ملاحظة'))}</button><button class="btn" id="sgp">${esc(tr('طباعة'))}</button>${typeof prjOffice !== 'function' || prjOffice() ? `<button class="btn" id="tpl">${esc(tr('حفظ خطة المشروع كقالب'))}</button>` : ''}</div></div>
      <div id="sgt">${tbl([{ t: 'الموقع', h: s => esc(uN(s.location) || '') }, { t: 'الملاحظة', k: 'description' }, { t: 'المسؤول', h: s => esc(s.responsible || '') }, { t: 'المرحلة', h: s => esc(tr(s.phase === 'defects' ? 'فترة الضمان' : 'قبل التسليم')) },
        { t: 'الموعد', h: s => fdate(s.due_date) + (s.status === 'open' && s.due_date && s.due_date < today() ? ` <span class="badge bad">${esc(tr('متأخر'))}</span>` : '') }, { t: 'الحالة', h: s => `<span class="badge ${ST[s.status][1]}">${esc(tr(ST[s.status][0]))}</span>` }], sn, { onRow: true, empty: 'لا توجد ملاحظات' })}</div></div>`;
  const form = s => dlg(tr('ملاحظة'), `<div class="fg">${field('الموقع (الدور، الغرفة…)', inp('loc', s ? s.location || '' : '', 'maxlength="100"'))}${field('المسؤول عن الإصلاح', inp('resp', s ? s.responsible || '' : '', 'maxlength="100"'))}
      ${field('الملاحظة', `<textarea name="desc" rows="2" required>${esc(s ? s.description : '')}</textarea>`, 'wide')}${field('موعد الإصلاح', inp('due', s ? s.due_date || '' : '', 'type="date"'))}
      ${field('المرحلة', `<select name="phase">${opt('handover', tr('قبل التسليم'), s ? s.phase : (p.handover_date ? 'defects' : 'handover'))}${opt('defects', tr('فترة الضمان'), s ? s.phase : (p.handover_date ? 'defects' : 'handover'))}</select>`)}
      ${s ? field('الحالة', `<select name="st">${Object.entries(ST).map(([k, [t]]) => opt(k, tr(t), s.status)).join('')}</select>`) : ''}</div>`,
    async f => { const row = { location: blank(f.loc), responsible: blank(f.resp), description: f.desc, due_date: blank(f.due), phase: f.phase };
      if (s) await db.upd('project_snags', { id: 'eq.' + s.id }, Object.assign(row, { status: f.st, closed_on: f.st !== 'open' ? (s.closed_on || today()) : null }));
      else await db.ins('project_snags', Object.assign(row, { company_id: S.cid, project_id: p.id })); });
  $('#sgn', body).onclick = () => form(null);
  bindRows(body, sn, s => form(s));
  $('#sgp', body).onclick = () => printBlock($('#sgt', body), tr('قائمة الملاحظات') + ' — ' + p.name);
  if ($('#tpl', body)) $('#tpl', body).onclick = () => dlg(tr('حفظ كقالب'), field('اسم القالب', inp('n', p.name, 'required maxlength="100"')) + `<p class="muted small">${esc(tr('تُحفظ المراحل والمهام ومددها وترابطها؛ اختر القالب عند إنشاء مشروع جديد فتُنشأ خطته من تاريخ بدايته.'))}</p>`,
    async f => { await db.rpc('project_template_save', { p_project: p.id, p_name: f.n }); toast(tr('حُفظ القالب')); });
}

// the critical path under the timeline (tasks with a duration or dates; links from «تبدأ بعد انتهاء»)
function cpmCard(tasks, p, off) {
  const cal = (p.work_days || []).length ? { days: p.work_days, off: off || [], on: p._calOn || [] } : null;   // 0309: working days and the company's holidays; 0334: the project's extra working days
  const ts = tasks.filter(t => t.duration_days != null || (t.start_date && t.due_date)).map(t => ({ id: t.id, title: t.title,
    dur: t.duration_days != null ? +t.duration_days : Math.round((new Date(t.due_date) - new Date(t.start_date)) / 864e5) + 1, deps: t.depends_on || [], links: t.dep_links || {} }));
  if (ts.length < 2 || !ts.some(t => t.deps.length)) return `<div class="card"><h2>${esc(tr('المسار الحرج'))}</h2><p class="muted small">${esc(tr('أدخل مدة كل مهمة وما تبدأ بعده (من تعديل المهمة) ليُحسب المسار الحرج: سلسلة المهام التي يؤخر تأخر أي منها تسليم المشروع.'))}</p></div>`;
  let r; try { r = CPM.run(ts); } catch (e) { return `<div class="note">${esc(tr('هذا الربط يصنع دائرة بين المهام'))}</div>`; }
  const start = p.start_date || today(), dt = CPM.dates(r, start, ts, cal), byId = {}; ts.forEach(t => byId[t.id] = t);
  const lk = k => Object.entries(byId[k].links).map(([d, l]) => byId[d] ? esc(uT(byId[d].title)) + ' ' + l.t + (l.lag ? (l.lag > 0 ? '+' : '') + l.lag : '') : '').filter(Boolean).join('، ');
  return `<div class="card"><h2>${esc(tr('المسار الحرج'))} <span class="muted small numt">${r.total} ${esc(tr(cal ? 'يوم عمل' : 'يوم'))} · ${esc(tr('ينتهي'))} ${fdate(CPM.finish(r, start, cal))}</span></h2>
    ${tbl([{ t: 'المهمة', h: k => (r.slack[k] === 0 ? '<b class="bad">' : '<span>') + esc(uT(byId[k].title)) + (r.slack[k] === 0 ? '</b>' : '</span>') }, { t: 'المدة', r: 1, h: k => `<span class="num">${byId[k].dur}</span>` }, { t: 'الاعتماديات', h: k => `<span class="small num">${lk(k)}</span>` },
      { t: 'أبكر بداية', h: k => fdate(dt[k].start) }, { t: 'أبكر نهاية', h: k => fdate(dt[k].end) }, { t: 'أقصى تأخير مسموح (يوم)', r: 1, h: k => r.slack[k] === 0 ? `<span class="badge bad">${esc(tr('حرجة'))}</span>` : `<span class="num">${r.slack[k]}</span>` }], r.order)}
    <p class="muted small">${esc(tr('المهام الحرجة بالأحمر: أي تأخير فيها يؤخر نهاية المشروع بنفس المدة. المحسوب من بداية المشروع'))} ${fdate(start)}.</p></div>`;
}

/* ---------- workers' housing ---------- */
VIEWS['#/housing'] = async (page, arg, q) => {
  if (!(has('owner', 'admin', 'hr') || (typeof hrCan === 'function' && hrCan('hr_emp')))) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const [units, asg, em, pjl] = await Promise.all([db.get('housing_units', { company_id: 'eq.' + S.cid, order: 'name' }), db.get('housing_assignments', { company_id: 'eq.' + S.cid, order: 'from_date.desc' }), employeesMap(), db.rpc('proj_pick', { p_company: S.cid }).catch(() => [])]);
  const now = today(), live = a => a.from_date <= now && (!a.to_date || a.to_date >= now), occ = u => asg.filter(a => a.unit_id === u.id && live(a)).length;
  const housed = new Set(asg.filter(live).map(a => a.employee_id));
  // 0317: the project each worker is housed for (the assignment's, else the unit's); filter and cost per project (HSG in sitepure.js)
  const pjn = {}; pjl.forEach(p => pjn[p.id] = p.no + ' · ' + p.name);
  const uOf = {}; units.forEach(u => uOf[u.id] = u); const pOf = a => a.project_id || (uOf[a.unit_id] || {}).project_id || null;
  const pf = (q && q.get('p')) || '', inF = a => !pf || (pf === 'none' ? !pOf(a) : pOf(a) === pf);
  const shown = pf ? units.filter(u => (pf !== 'none' && u.project_id === pf) || asg.some(a => a.unit_id === u.id && live(a) && inF(a))) : units;
  const byPj = pjl.map(p => Object.assign({ p }, HSG.projectCost(units, asg, p.id, now))).filter(x => x.workers || x.units.length);
  const pjSel = (nm, sel, extra = '') => `<select ${nm} ${extra}><option value="">${esc(tr('بلا مشروع'))}</option>${pjl.map(p => opt(p.id, p.no + ' · ' + uN(p.name), sel || '')).join('')}</select>`;
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('سكن العمال'))}</h1><div class="muted">${esc(tr('الوحدات السكنية وعدد الأسرّة ومن يسكن أين، وعقود الإيجار وانتهاؤها.'))}</div></div><button class="btn pri" id="hun">${esc(tr('+ وحدة سكنية'))}</button></div>
    <div class="grid" style="margin-bottom:14px">${[['الوحدات', units.filter(u => u.active).length], ['الأسرّة', units.filter(u => u.active).reduce((a, u) => a + u.beds, 0)], ['المشغول', units.reduce((a, u) => a + occ(u), 0)],
      ['الإيجار الشهري', money(units.filter(u => u.active).reduce((a, u) => a + n0(u.rent_month), 0))]].map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num">${v}</div></div>`).join('')}</div>
    ${pjl.length ? `<div class="row" style="gap:6px;margin-bottom:10px;flex-wrap:wrap"><select id="hpf" aria-label="${esc(tr('المشروع'))}" style="max-width:320px"><option value="">${esc(tr('كل المشاريع'))}</option>${opt('none', tr('بلا مشروع'), pf)}${pjl.map(p => opt(p.id, p.no + ' · ' + uN(p.name), pf)).join('')}</select>
      ${pf && pf !== 'none' ? `<span class="small">${esc(tr('عمال المشروع المسكَّنون'))}: <b class="num">${asg.filter(a => live(a) && inF(a)).length}</b> · ${esc(tr('تكلفة السكن الشهرية على المشروع'))}: <b class="num">${money(HSG.projectCost(units, asg, pf, now).cost)}</b></span>` : ''}</div>` : ''}
    ${!pf && byPj.length ? `<div class="card" style="margin-bottom:14px"><h2>${esc(tr('السكن حسب المشروع'))}</h2>${tbl([{ t: 'المشروع', h: x => `<a href="#/housing?p=${esc(x.p.id)}">${esc(x.p.no + ' · ' + uN(x.p.name))}</a>` }, { t: 'العمال', r: 1, h: x => `<span class="num">${x.workers}</span>` },
      { t: 'الوحدات', r: 1, h: x => `<span class="num">${x.units.length}</span>` }, { t: 'تكلفة السكن الشهرية', r: 1, h: x => money(x.cost) }], byPj, { page: false, search: false })}
      <p class="small muted">${esc(tr('حصة المشروع = الإيجار ÷ الأسرّة × أسرّة عماله، والوحدة المخصصة للمشروع يتحمل إيجارها كاملا عدا أسرّة عمال المشاريع الأخرى.'))}</p></div>` : ''}
    <div class="card">${tbl([{ t: 'الوحدة', h: u => esc(uN(u.name)) + (u.active ? '' : ` <span class="badge">${esc(tr('موقوفة'))}</span>`) + (u.project_id ? ` <span class="badge ok">${esc(pjn[u.project_id] || tr('مخصصة لمشروع'))}</span>` : '') }, { t: 'الموقع', h: u => esc(uN(u.location) || '') }, { t: 'الإشغال', r: 1, h: u => `<span class="num ${occ(u) >= u.beds ? 'bad' : ''}">${occ(u)} / ${u.beds}</span>` },
      { t: 'الإيجار الشهري', r: 1, h: u => money(u.rent_month) }, { t: 'نهاية العقد', h: u => fdate(u.contract_end) + (u.contract_end && u.contract_end <= CPM.addD(now, 60) ? ` <span class="badge wait">${esc(tr('قريبا'))}</span>` : '') }], shown, { onRow: true, empty: 'لا توجد وحدات سكنية' })}</div>`;
  if ($('#hpf', page)) $('#hpf', page).onchange = e => { location.hash = '#/housing' + (e.target.value ? '?p=' + encodeURIComponent(e.target.value) : ''); };
  const unitForm = u => dlg(u ? uN(u.name) : tr('وحدة سكنية'), `<div class="fg">${field('الاسم', inp('name', u ? u.name : '', 'required maxlength="100"'))}${field('الموقع', inp('loc', u ? u.location || '' : '', 'maxlength="200"'))}
      ${field('عدد الأسرّة', inp('beds', u ? u.beds : '', 'type="number" min="1" required'))}${field('الإيجار الشهري', inp('rent', u ? u.rent_month ?? '' : '', 'type="number" min="0" step="0.01"'))}
      ${field('المؤجر', inp('ll', u ? u.landlord || '' : '', 'maxlength="100"'))}${field('نهاية عقد الإيجار', inp('end', u ? u.contract_end || '' : '', 'type="date"'))}
      ${pjl.length ? field('مخصصة لمشروع', pjSel('name="pj"', u && u.project_id)) : ''}
      ${u ? field('الحالة', `<select name="active">${opt('true', tr('مستخدمة'), String(u.active))}${opt('false', tr('موقوفة'), String(u.active))}</select>`) : ''}</div>`,
    async f => { const row = { name: f.name, location: blank(f.loc), beds: +f.beds, rent_month: f.rent === '' ? null : +f.rent, landlord: blank(f.ll), contract_end: blank(f.end) };
      if (pjl.length) row.project_id = blank(f.pj);
      if (u) await db.upd('housing_units', { id: 'eq.' + u.id }, Object.assign(row, { active: f.active === 'true' })); else await db.ins('housing_units', Object.assign(row, { company_id: S.cid })); });
  $('#hun', page).onclick = () => unitForm(null);
  bindRows(page, shown, u => {
    const cur = asg.filter(a => a.unit_id === u.id && (live(a) || a.from_date > now));
    const free = Object.values(em).filter(e => (!e.end_date || e.end_date >= now) && !housed.has(e.id)).sort((a, b) => String(a.emp_no).localeCompare(String(b.emp_no)));
    const d = modal(uN(u.name), `<p class="small">${esc(tr('الإشغال'))} <b class="num">${occ(u)} / ${u.beds}</b></p>
      ${tbl([{ t: 'الموظف', h: a => esc(uT((em[a.employee_id] || {}).full_name) || '') }, ...(pjl.length ? [{ t: 'المشروع', h: a => pjSel(`data-hpj="${a.id}"`, a.project_id, `aria-label="${esc(tr('المشروع'))}"`) }] : []), { t: 'من', h: a => fdate(a.from_date) }, { t: 'إلى', h: a => fdate(a.to_date) }, { t: '', h: a => `<button type="button" class="btn sm" data-out="${a.id}">${esc(tr('إخلاء'))}</button>` }], cur, { empty: 'لا يسكنها أحد' })}
      <div class="fg" style="margin-top:8px">${field('تسكين موظف', `<select id="hae"><option value="">—</option>${free.map(e => opt(e.id, uT(e.full_name) + ' (' + e.emp_no + ')')).join('')}</select>`)}${field('من تاريخ', `<input type="date" id="haf" value="${now}">`)}${pjl.length ? field('لمشروع', pjSel('id="hap"', u.project_id)) : ''}</div>
      <div class="row" style="gap:6px"><button type="button" class="btn pri" id="has">${esc(tr('تسكين'))}</button><button type="button" class="btn" id="hed">${esc(tr('تعديل الوحدة'))}</button></div>`, { wide: true });
    $('#has', d).onclick = () => busy($('#has', d), async () => { const e = $('#hae', d).value; if (!e) return toast(tr('اختر الموظف'));
      try { await db.ins('housing_assignments', { company_id: S.cid, unit_id: u.id, employee_id: e, from_date: $('#haf', d).value || now, project_id: $('#hap', d) ? blank($('#hap', d).value) : null }); d.close(); route(); } catch (er) { toast(er.message); } });
    $$('[data-hpj]', d).forEach(x => x.onchange = () => db.upd('housing_assignments', { id: 'eq.' + x.dataset.hpj }, { project_id: blank(x.value) }).then(() => toast(tr('تم الحفظ'))).catch(er => toast(er.message)));
    $$('[data-out]', d).forEach(b => b.onclick = () => busy(b, async () => { try { await db.upd('housing_assignments', { id: 'eq.' + b.dataset.out }, { to_date: now }); d.close(); route(); } catch (er) { toast(er.message); } }));
    $('#hed', d).onclick = () => unitForm(u);
  });
};
