/* ===== operations batch (0164): stock demand forecast, consignment, preventive maintenance, quality inspection ===== */

/* ----- 15. stock demand forecast ----- */
const FC_M = { linear: 'خط اتجاه', avg3: 'متوسط 3 أشهر', avg: 'متوسط الفترة', season: 'الشهر نفسه من العام الماضي' };
VIEWS['#/demand'] = async (page, arg, q) => {
  if (!(can('stock') || can('purch'))) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const mo = +((q && q.get('m')) || 12), cv = +((q && q.get('c')) || 1), me = (q && q.get('k')) || '';
  const r8 = await db.rpc('demand_forecast', { p_company: S.cid, p_months: mo, p_cover: cv, p_method: me || null }), rows = r8.rows;
  const spark = a => { const m = Math.max(1, ...a); return `<span style="display:inline-flex;gap:1px;align-items:flex-end;height:18px" title="${a.map((v, i) => r8.months[i] + ': ' + v).join('\n')}">${a.map(v => `<span style="width:4px;height:${Math.max(1, Math.round(v / m * 18))}px;background:var(--brand-blue,#217FE1)"></span>`).join('')}</span>`; };
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('توقع الطلب على المخزون'))}</h1><div class="muted">${esc(tr('ما بيع وما استُهلك في الإنتاج شهريا لكل صنف، والمتوقع للشهر القادم بأقرب طريقة لحركة الصنف في آخر ثلاثة أشهر، والكمية المقترحة لتغطية المدة المختارة.'))}</div></div>
      <form id="dmf" class="row" style="gap:6px;flex-wrap:wrap">${field('أشهر التاريخ', `<select name="m">${[3, 6, 12, 24, 36].map(n => opt(n, n, mo)).join('')}</select>`)}${field('تغطية (أشهر)', `<select name="c">${[0.5, 1, 2, 3].map(n => opt(n, n, cv)).join('')}</select>`)}${field('الطريقة', `<select name="k"><option value="">${esc(tr('الأدق لكل صنف'))}</option>${Object.entries(FC_M).map(([k, t]) => opt(k, tr(t), me)).join('')}</select>`)}<button class="btn">${esc(tr('عرض'))}</button><button type="button" class="btn" id="dmx">${esc(tr('Excel'))}</button></form></div>
    <div class="card" id="dmt">${tbl([{ t: 'الصنف', h: r => `<span class="num">${esc(r.code)}</span> <span data-nt>${esc(r.name)}</span>` }, { t: 'آخر الأشهر', h: r => spark(r.v) },
      { t: 'متوسط الشهر', r: 1, h: r => `<span class="num">${+r.avg}</span>` }, { t: 'المتوقع للشهر القادم', r: 1, h: r => `<b class="num">${+r.next}</b>${r.manual != null ? `<div class="small">${bdg('معدّل', 'info')} <span class="muted">${esc(tr('المحسوب'))} <span class="num">${+r.calc}</span> · ${esc(uN(r.reason) || '')}</span></div>` : `<div class="small muted">${esc(tr(FC_M[r.method]))}${r.error_pct != null ? ` · ${esc(tr('خطأ'))} <span class="num">${+r.error_pct}%</span>` : ''}</div>`}` },
      { t: 'الرصيد', r: 1, h: r => `<span class="num">${+r.on_hand}</span>` }, { t: 'قادم', r: 1, h: r => n0(r.incoming) ? `<span class="num">${+r.incoming}</span>` : '—' }, { t: 'يكفي (أشهر)', r: 1, h: r => r.cover == null ? '—' : `<span class="num ${+r.cover < cv ? 'bad' : ''}">${+r.cover}</span>` }, { t: 'احتياج مدة التغطية', r: 1, h: r => +r.suggest ? `<b class="num">${+r.suggest}</b> <span class="small muted">${esc(uN(r.unit) || '')}</span>` : '—' },
      { t: '', h: r => `<button type="button" class="btn sm" data-dmp="${r.item}">${esc(tr('تعديل التوقع'))}</button>` }], rows, { empty: 'لا توجد أصناف مخزنية لها حركة' })}</div>
    <p class="muted small">${esc(tr('احتياج مدة التغطية = المتوقع × مدة التغطية + حد إعادة الطلب − الرصيد − القادم، لتخطيط الموسم. «خطأ» هو بعد التوقع عن الفعلي في آخر ثلاثة أشهر. التوقع من الحركة السابقة: عدّله للمواسم والعروض بقرار مكتوب.'))} <a href="#/reorder">${esc(tr('الكمية التي تُطلب فعلا في «إعادة الطلب»'))}</a></p>`;
  $('#dmf', page).onsubmit = ev => { ev.preventDefault(); const f = formData(ev.target); location.hash = `#/demand?m=${f.m}&c=${f.c}${f.k ? '&k=' + f.k : ''}`; };
  $('#dmx', page).onclick = () => tablesXlsx($('#dmt', page), tr('توقع الطلب على المخزون'));
  $('#dmt', page).addEventListener('click', e => { const b = e.target.closest && e.target.closest('[data-dmp]'); if (!b) return; const r = rows.find(x => x.item === b.dataset.dmp); modal(tr('تعديل التوقع') + ' · ' + uN(r.name), `<p class="small muted">${esc(tr('المحسوب لشهر'))} <span class="num">${r8.next}</span>: <b class="num">${+r.calc}</b></p><div class="fg">${field('الكمية المتوقعة (فارغ = المحسوب)', inp('q', r.manual ?? '', 'type="number" min="0" step="0.001"'))}${field('السبب', inp('r', r.reason || '', 'maxlength="300"'), 'wide')}</div>`,
    { onOk: async f => { await db.rpc('demand_plan_set', { p_company: S.cid, p_item: r.item, p_month: r8.next + '-01', p_qty: f.q === '' ? null : +f.q, p_reason: f.r }); toast(tr('تم الحفظ')); route(); } }); });
};

/* ----- 16. consignment ----- */
VIEWS['#/consignment'] = async page => {
  if (!(can('stock') || can('sales'))) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const [cs, whs, ps] = await Promise.all([db.rpc('consign_stock', { p_company: S.cid }), db.get('warehouses', { company_id: 'eq.' + S.cid, active: 'is.true', order: 'code' }), db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.customer', order: 'name', select: 'id,name' })]);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('بضاعة الأمانة لدى العملاء'))}</h1><div class="muted">${esc(tr('مستودع لكل عميل تُرسل له البضاعة بالتحويل المخزني وتبقى ملكك حتى يبلغك بما باعه، فتصدر له فاتورة بالمباع فقط.'))}</div></div>
      <div class="row" style="gap:6px">${can('stock') ? `<button class="btn" id="cnw">${esc(tr('ربط مستودع بعميل'))}</button><a class="btn" href="#/transfers">${esc(tr('إرسال بضاعة (تحويل)'))}</a>` : ''}</div></div>
    ${cs.length ? cs.map(w => `<div class="card"><div class="row" style="justify-content:space-between;flex-wrap:wrap"><h2 style="margin:0"><span data-nt>${esc(w.customer)}</span> <span class="small muted num">${esc(w.code)}</span></h2>
        <span class="small">${esc(tr('مبيعات آخر 90 يوما'))}: <b>${money(w.sold_90)}</b></span></div>
      ${tbl([{ t: 'الصنف', h: i => `<span class="num">${esc(i.code)}</span> <span data-nt>${esc(i.name)}</span>` }, { t: 'الكمية لدى العميل', r: 1, h: i => `<b class="num">${+i.qty}</b>` }, { t: 'التكلفة', r: 1, h: i => money(i.cost) }, { t: 'قيمة البيع', r: 1, h: i => money(i.qty * i.price) }], w.items, { empty: 'لا توجد بضاعة لدى هذا العميل' })}
      ${w.items.length && can('sales') ? `<button class="btn pri sm" data-cns="${w.wh}" style="margin-top:8px">${esc(tr('فاتورة بالمباع'))}</button>` : ''}</div>`).join('') : `<div class="note">${esc(tr('لا توجد مستودعات أمانة. أنشئ مستودعا باسم العميل من «المستودعات» ثم اربطه به هنا.'))}</div>`}`;
  if ($('#cnw', page)) $('#cnw', page).onclick = () => !whs.some(w => !w.is_default) ? toast(tr('أضف مستودعا ثانيا أولا من المستودعات، ثم اربطه بالعميل')) : modal(tr('ربط مستودع بعميل'), `<div class="fg">${field('المستودع', `<select name="w">${whs.filter(w => !w.is_default).map(w => opt(w.id, w.code + ' · ' + uN(w.name), '')).join('')}</select>`)}
      ${field('العميل (اتركه فارغا لإلغاء الربط)', `<select name="p"><option value="">—</option>${ps.map(p => opt(p.id, uN(p.name))).join('')}</select>`)}</div>`, { onOk: async f => { if (!f.w) throw new Error(tr('أنشئ مستودعا للعميل أولا من «المستودعات»')); await db.rpc('consign_set', { p_wh: f.w, p_party: f.p || null }); route(); } });
  $$('[data-cns]', page).forEach(b => b.onclick = () => { const w = cs.find(x => x.wh === b.dataset.cns);
    const d = modal(tr('فاتورة بالمباع') + ' · ' + uT(w.customer), `<div class="tw"><table><thead><tr><th>${esc(tr('الصنف'))}</th><th class="r">${esc(tr('لدى العميل'))}</th><th class="r">${esc(tr('المباع'))}</th><th class="r">${esc(tr('السعر'))}</th></tr></thead><tbody>
      ${w.items.map(i => `<tr><td data-nt>${esc(i.name)}</td><td class="r num">${+i.qty}</td><td class="r"><input type="number" min="0" max="${+i.qty}" step="any" data-cq="${i.item}" value="0" style="width:80px" aria-label="${esc(tr('المباع'))}"></td><td class="r"><input type="number" min="0" step="0.01" data-cp="${i.item}" value="${+i.price}" style="width:90px" aria-label="${esc(tr('السعر'))}"></td></tr>`).join('')}</tbody></table></div>
      ${field('تاريخ الفاتورة', `<input type="date" name="d" value="${today()}" max="${today()}">`)}`, { ok: 'إصدار الفاتورة', onOk: async f => {
        const lines = w.items.map(i => ({ item: i.item, qty: +$(`[data-cq="${i.item}"]`, d).value || 0, price: +$(`[data-cp="${i.item}"]`, d).value || 0 })).filter(l => l.qty > 0);
        if (!lines.length) throw new Error(tr('اكتب الكميات المباعة')); const id = await db.rpc('consign_settle', { p_wh: w.wh, p_lines: lines, p_date: f.d }); toast(tr('صدرت الفاتورة')); if (typeof zatcaKick === 'function') zatcaKick(); location.hash = '#/sales/' + id; } }); });
};

/* ----- 17. preventive maintenance ----- */
// 0309: ready inspection templates — Labor Law Art. 125 (fire prevention, escape exits usable at all times), Art. 142 (a first-aid cabinet),
// Art. 122 (safety instructions posted in Arabic and a language the workers understand) per site/kb/labor_law.json. How often to inspect
// is the company's choice (the law sets no interval); 30 days is only the starting value.
const MT_SAFE = {
  ext: { t: 'فحص طفايات الحريق', eq: 'طفايات الحريق', every: 30, cl: ['مؤشر الضغط في المنطقة الخضراء', 'مسمار الأمان والختم سليمان', 'الطفاية في مكانها وظاهرة وغير معاقة', 'لا تلف في الأسطوانة أو الخرطوم', 'بطاقة آخر صيانة معتمدة سارية'] },
  exits: { t: 'فحص مخارج الطوارئ وإنارتها', eq: 'مخارج الطوارئ', every: 30, cl: ['المخارج ومسارات الإخلاء غير معاقة', 'أبواب الطوارئ تفتح بسهولة', 'لوحات الخروج مضاءة', 'إنارة الطوارئ تعمل', 'مخطط الإخلاء ونقطة التجمع معلقان'] },
  firstaid: { t: 'فحص خزانة الإسعافات الأولية', eq: 'خزانة الإسعافات الأولية', every: 30, cl: ['المحتويات كاملة حسب القائمة', 'لا مواد منتهية الصلاحية', 'الخزانة نظيفة وفي مكان معروف', 'اسم المسعف ورقمه معلقان'] },
  signs: { t: 'فحص لوحات تعليمات السلامة', eq: 'تعليمات السلامة', every: 90, cl: ['تعليمات السلامة معلقة في مكان ظاهر', 'بالعربية وبلغة يفهمها العمال', 'تعليمات منع الحريق معلقة'] } };
VIEWS['#/maintenance'] = async page => {
  const mgr = has('owner', 'admin', 'finance') || can('stock') || can('je');
  const [plans, logs, assets, vehs, em] = await Promise.all([db.get('maint_plans', { company_id: 'eq.' + S.cid, order: 'next_due' }), db.get('maint_logs', { company_id: 'eq.' + S.cid, order: 'done_on.desc', limit: 100 }),
    mgr ? db.get('fixed_assets', { company_id: 'eq.' + S.cid, select: 'id,code,name', order: 'code' }).catch(() => []) : [], mgr ? db.get('vehicles', { company_id: 'eq.' + S.cid, select: 'id,plate,make,model', order: 'plate' }).catch(() => []) : [], namesMap()]);
  const am = {}; assets.forEach(a => am[a.id] = a.code + ' · ' + a.name); const vm = {}; vehs.forEach(v => vm[v.id] = [v.plate, v.make, v.model].filter(Boolean).join(' '));
  const tgt = p => p.asset_id ? '🏷 ' + (am[p.asset_id] || tr('أصل')) : p.vehicle_id ? '🚗 ' + (vm[p.vehicle_id] || tr('سيارة')) : '⚙ ' + p.equipment, td = today(), soon = addDays(td, 7);
  const due = p => p.next_due < td ? `<span class="badge bad">${esc(tr('متأخرة'))}</span>` : p.next_due <= soon ? `<span class="badge wait">${esc(tr('خلال أسبوع'))}</span>` : '';
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('الصيانة الوقائية'))}</h1><div class="muted">${esc(tr('خطة صيانة دورية لكل أصل أو سيارة أو معدّة، بقائمة فحص ومسؤول، وتنبيه قبل موعدها بأسبوع. عند التنفيذ يتحرك الموعد التالي تلقائيا.'))}</div></div><div class="row"><a class="btn" href="#/breakdowns">${esc(tr('الأعطال والإصلاح'))}</a>${mgr ? `<button class="btn pri" id="mpn">+ ${esc(tr('خطة صيانة'))}</button>` : ''}</div></div>
    <div class="card" id="mpt">${tbl([{ t: 'الخطة', h: p => `<b data-nt>${esc(p.title)}</b>${p.active ? '' : ` <span class="badge">${esc(tr('موقوفة'))}</span>`}<div class="small muted" data-nt>${esc(tgt(p))}</div>` }, { t: 'كل', h: p => `${esc(arCount(p.every_days, 'يوم'))}` },
      { t: 'الموعد التالي', h: p => `${fdate(p.next_due)} ${due(p)}` }, { t: 'المسؤول', h: p => esc(uT((em[p.assignee_id] || {}).full_name) || '—') }, { t: '', h: p => `<button class="btn sm pri" data-mpd="${p.id}">${esc(tr('تم التنفيذ'))}</button>` }], plans, { empty: 'لا توجد خطط صيانة', onRow: mgr })}</div>
    <div class="card"><h2>${esc(tr('سجل التنفيذ'))}</h2>${tbl([{ t: 'التاريخ', h: l => fdate(l.done_on) }, { t: 'الخطة', h: l => esc(uT((plans.find(p => p.id === l.plan_id) || {}).title) || '') }, { t: 'التكلفة', r: 1, h: l => money(l.cost) }, { t: 'ملاحظة', h: l => `<span class="small" data-nt>${esc(l.note || '')}</span>` }], logs, { empty: 'لا يوجد تنفيذ مسجل' })}</div>`;
  const form = p => { const live = Object.values(em).filter(e => !e.end_date || e.end_date >= td), kind = !p ? 'equipment' : p.asset_id ? 'asset' : p.vehicle_id ? 'vehicle' : 'equipment';
    const d = modal(p ? tr('تعديل خطة الصيانة') : tr('خطة صيانة جديدة'), `<div class="fg">${p ? '' : field('قالب جاهز للسلامة', `<select id="mptp"><option value="">—</option>${Object.entries(MT_SAFE).map(([k, x]) => opt(k, tr(x.t))).join('')}</select>`, 'wide')}${field('العنوان', inp('t', p && p.title, 'required maxlength="120" placeholder="' + esc(tr('صيانة المكيفات الدورية')) + '"'), 'wide')}
      ${field('على', `<select name="k" id="mpk">${opt('equipment', tr('معدّة'), kind)}${assets.length ? opt('asset', tr('أصل ثابت'), kind) : ''}${vehs.length ? opt('vehicle', tr('سيارة'), kind) : ''}</select>`)}
      <div data-mk="equipment">${field('اسم المعدّة', inp('eq', p && p.equipment, 'maxlength="120"'))}</div><div data-mk="asset">${field('الأصل', `<select name="a">${assets.map(a => opt(a.id, am[a.id], p ? p.asset_id || '' : '')).join('')}</select>`)}</div>
      <div data-mk="vehicle">${field('السيارة', `<select name="v">${vehs.map(v => opt(v.id, vm[v.id], p ? p.vehicle_id || '' : '')).join('')}</select>`)}</div>
      ${field('كل (أيام)', inp('ev', p ? p.every_days : 90, 'type="number" min="1" max="3650" required'))}${field('الموعد التالي', `<input type="date" name="nx" value="${p ? p.next_due : td}" required>`)}
      ${field('المسؤول', `<select name="as"><option value="">—</option>${live.map(e => opt(e.id, uT(e.full_name), p ? p.assignee_id || '' : '')).join('')}</select>`)}
      ${field('قائمة الفحص (سطر لكل بند)', `<textarea name="cl" rows="4">${esc(((p && p.checklist) || []).join('\n'))}</textarea>`, 'wide')}
      <label class="row small" style="gap:6px"><input type="checkbox" name="ac" style="width:auto" ${!p || p.active ? 'checked' : ''}> ${esc(tr('مفعّلة'))}</label></div>`,
      { onOk: async f => { await db.rpc('maint_save', { p_company: S.cid, p_id: p ? p.id : null, p: { title: f.t, equipment: f.k === 'equipment' ? f.eq : '', asset: f.k === 'asset' ? f.a : '', vehicle: f.k === 'vehicle' ? f.v : '', every: +f.ev, next: f.nx, assignee: f.as || '',
        checklist: (f.cl || '').split('\n').map(x => x.trim()).filter(Boolean).slice(0, 30), active: !!f.ac } }); route(); } });
    const sw = () => $$('[data-mk]', d).forEach(x => x.hidden = x.dataset.mk !== $('#mpk', d).value); $('#mpk', d).onchange = sw; sw();
    if ($('#mptp', d)) $('#mptp', d).onchange = e => { const x = MT_SAFE[e.target.value]; if (!x) return; const F = $('#mform', d);   // 0309: fire-safety and first-aid inspections
      F.t.value = tr(x.t); F.k.value = 'equipment'; sw(); F.eq.value = tr(x.eq); F.ev.value = x.every; F.cl.value = x.cl.map(c => tr(c)).join('\n'); }; };
  if ($('#mpn', page)) $('#mpn', page).onclick = () => form(null);
  if (mgr) bindRows($('#mpt', page), plans, p => form(p));
  $$('[data-mpd]', page).forEach(b => b.addEventListener('click', e => { e.stopPropagation(); const p = plans.find(x => x.id === b.dataset.mpd);
    const d = modal(tr('تنفيذ الصيانة') + ' · ' + uT(p.title), `${(p.checklist || []).map((c, i) => `<label class="row small" style="gap:6px"><input type="checkbox" data-mc="${i}" style="width:auto"> <span data-nt>${esc(c)}</span></label>`).join('')}
      <div class="fg" style="margin-top:8px">${field('تاريخ التنفيذ', `<input type="date" name="d" value="${td}" max="${td}">`)}${field('التكلفة', inp('c', 0, 'type="number" min="0" step="0.01"'))}${field('ملاحظة', inp('n', '', 'maxlength="500"'), 'wide')}</div>`,
      { onOk: async f => { const nx = await db.rpc('maint_done', { p_plan: p.id, p_date: f.d, p_cost: +f.c || 0, p_checks: $$('[data-mc]', d).map(x => x.checked), p_note: f.n || null }); toast(tr('الموعد التالي') + ' ' + fdate(nx)); route(); } }); }));
};

/* ----- 18. quality inspection ----- */
const QC_K = { receipt: 'استلام مشتريات', production: 'أمر إنتاج', delivery: 'تسليم لعميل', other: 'أخرى' }, QC_S = { pass: ['مقبول', 'ok'], partial: ['مقبول جزئيا', 'wait'], fail: ['مرفوض', 'bad'] };
// 0308: what follows a refused inspection: its quantity on hold, and a corrective action in the register of 0307
function qcActs(x, im) { const d = $('#dlg'); if ($('#qhl', d)) $('#qhl', d).onclick = () => holdForm({ item: x.item_id, text: im[x.item_id], qty: +x.qty_rejected || '', reason: tr('مرفوض في الفحص') + ' ' + x.no, inspection: x.id }); if ($('#qcp', d)) $('#qcp', d).onclick = async () => { try { const n = await db.rpc('capa_from_inspection', { p_insp: x.id }); toast(tr('فُتح إجراء تصحيحي') + ' ' + n); $('#dlg').close(); location.hash = '#/quality7?t=capa'; } catch (e) { toast(e.message); } }; }
VIEWS['#/quality'] = async page => {
  // 0338: or the quality team
  if (!(can('stock') || can('purch') || (S.ta && S.ta.quality))) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const from = addDays(today(), -180);
  const [tpls, ins, st, grns, mos, items] = await Promise.all([db.get('qc_templates', { company_id: 'eq.' + S.cid, order: 'name' }), db.get('qc_inspections', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 200 }),
    db.rpc('qc_supplier_stats', { p_company: S.cid, p_from: from, p_to: today() }), db.get('goods_receipts', { company_id: 'eq.' + S.cid, status: 'eq.posted', order: 'date.desc', limit: 60, select: 'id,no,date,party_id' }).catch(() => []),
    db.get('production_orders', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 60, select: 'id,no' }).catch(() => []), db.get('items', { company_id: 'eq.' + S.cid, active: 'is.true', order: 'code', select: 'id,code,name' })]);
  const im = {}; items.forEach(i => im[i.id] = i.code + ' · ' + i.name);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('فحص الجودة'))}</h1><div class="muted">${esc(tr('قائمة فحص لكل نوع (استلام من مورد، إنتاج، تسليم)، ونتيجة كل بند والكمية المرفوضة، ونسبة القبول لكل مورد.'))}</div></div>
      <div class="row" style="gap:6px"><button class="btn" id="qtn">+ ${esc(tr('نموذج فحص'))}</button><button class="btn pri" id="qin">+ ${esc(tr('فحص'))}</button></div></div>
    <div class="card" id="qit">${tbl([{ t: 'الرقم', h: x => `<span class="num">${esc(x.no)}</span>` }, { t: 'التاريخ', h: x => fdate(saT(x.created_at).slice(0, 10)) }, { t: 'على', h: x => `${esc(tr(QC_K[x.ref_kind]))} <span class="small num" data-nt>${esc(x.ref_label || '')}</span>` },
      { t: 'الصنف', h: x => `<span data-nt>${esc(im[x.item_id] || '')}</span>` }, { t: 'المفحوص / المرفوض', r: 1, h: x => `<span class="num">${+x.qty_checked} / ${+x.qty_rejected}</span>` }, { t: 'النتيجة', h: x => `<span class="badge ${QC_S[x.status][1]}">${esc(tr(QC_S[x.status][0]))}</span>` }], ins, { empty: 'لا توجد فحوصات', onRow: true })}</div>
    <div class="card"><h2>${esc(tr('جودة الموردين، آخر 6 أشهر'))}</h2>${tbl([{ t: 'المورد', h: r => `<span data-nt>${esc(r.name)}</span>` }, { t: 'الفحوصات', r: 1, h: r => `<span class="num">${r.inspections}</span>` }, { t: 'نسبة القبول', r: 1, h: r => `<b class="num ${+r.pass_pct < 80 ? 'bad' : 'ok'}">${+r.pass_pct}%</b>` },
      { t: 'نسبة المرفوض', r: 1, h: r => r.reject_pct == null ? '—' : `<span class="num">${+r.reject_pct}%</span>` }], st, { empty: 'لا توجد فحوصات على استلامات الموردين' })}</div>
    <div class="card" id="qtt"><h2>${esc(tr('نماذج الفحص'))}</h2>${tbl([{ t: 'النموذج', h: t => `<b data-nt>${esc(t.name)}</b>` }, { t: 'البنود', h: t => `<span class="small" data-nt>${t.checks.map(esc).join('، ')}</span>` }], tpls, { empty: 'لا توجد نماذج فحص', onRow: true })}</div>`;
  const tplForm = t => modal(t ? tr('تعديل نموذج الفحص') : tr('نموذج فحص جديد'), `<div class="fg">${field('الاسم', inp('n', t && t.name, 'required maxlength="120" placeholder="' + esc(tr('فحص استلام المواد الغذائية')) + '"'), 'wide')}
      ${field('البنود (سطر لكل بند)', `<textarea name="c" rows="6" required>${esc(((t && t.checks) || []).join('\n'))}</textarea>`, 'wide')}</div>`,
    { onOk: async f => { const c = (f.c || '').split('\n').map(x => x.trim()).filter(Boolean); if (!c.length) throw new Error(tr('اكتب بندا واحدا على الأقل')); await db.rpc('qc_template_save', { p_company: S.cid, p_id: t ? t.id : null, p_name: f.n, p_checks: c.slice(0, 40), p_active: true }); route(); } });
  $('#qtn', page).onclick = () => tplForm(null);
  bindRows($('#qtt', page), tpls, t => tplForm(t));
  $('#qin', page).onclick = () => { if (!tpls.length) return toast(tr('أضف نموذج فحص أولا'));
    const d = modal(tr('فحص جودة'), `<div class="fg">${field('على', `<select name="k" id="qik">${Object.entries(QC_K).map(([k, t]) => opt(k, tr(t), 'receipt')).join('')}</select>`)}
      <div data-qk="receipt">${field('الاستلام', `<select name="g">${grns.map(g => opt(g.id, g.no + ' · ' + fdate(g.date))).join('')}</select>`)}</div><div data-qk="production">${field('أمر الإنتاج', `<select name="mo">${mos.map(m => opt(m.id, m.no)).join('')}</select>`)}</div>
      <div data-qk="other">${field('المرجع', inp('l', '', 'maxlength="120"'))}</div>${field('الصنف', `<select name="i"><option value="">—</option>${items.map(i => opt(i.id, im[i.id])).join('')}</select>`)}
      ${field('النموذج', `<select name="t" id="qit2">${tpls.map(t => opt(t.id, uN(t.name))).join('')}</select>`)}${field('الكمية المفحوصة', inp('ch', '', 'type="number" min="0" step="any"'))}${field('الكمية المرفوضة', inp('rj', 0, 'type="number" min="0" step="any"'))}</div>
      <div id="qic" style="margin-top:8px"></div>${field('ملاحظة', inp('n', '', 'maxlength="1000"'))}`, { onOk: async f => {
        const tp = tpls.find(t => t.id === f.t), res = tp.checks.map((c, i) => ({ check: c, ok: $(`[data-qr="${i}"]`, d).checked }));
        const ref = f.k === 'receipt' ? f.g : f.k === 'production' ? f.mo : '', lbl = f.k === 'receipt' ? (grns.find(g => g.id === f.g) || {}).no : f.k === 'production' ? (mos.find(m => m.id === f.mo) || {}).no : f.l;
        const qid = await db.rpc('qc_save', { p_company: S.cid, p: { kind: f.k, ref: ref || '', label: lbl || '', item: f.i || '', template: f.t, checked: f.ch || 0, rejected: f.rj || 0, results: res, note: f.n || '' } }); toast(tr('حُفظ الفحص')); route();
        // 0308: a refused quantity that is still in the warehouse is put on hold from here
        if (+f.rj > 0 && f.i && can('stock') && f.k !== 'delivery' && !(await supSet()).qc_auto_hold && !(await db.get('stock_holds', { inspection_id: 'eq.' + qid, select: 'id' }).catch(() => [])).length) setTimeout(() => holdForm({ item: f.i, text: im[f.i], qty: +f.rj, reason: tr('مرفوض في الفحص'), inspection: qid }), 0); } });
    const sw = () => { const k = $('#qik', d).value; $$('[data-qk]', d).forEach(x => x.hidden = !(x.dataset.qk === k || (x.dataset.qk === 'other' && k === 'delivery'))); };
    const ck = () => { const tp = tpls.find(t => t.id === $('#qit2', d).value); $('#qic', d).innerHTML = `<div class="small muted">${esc(tr('علّم البنود المطابقة'))}</div>` + tp.checks.map((c, i) => `<label class="row small" style="gap:6px"><input type="checkbox" data-qr="${i}" style="width:auto" checked> <span data-nt>${esc(c)}</span></label>`).join(''); };
    $('#qik', d).onchange = sw; $('#qit2', d).onchange = ck; sw(); ck(); };
  bindRows($('#qit', page), ins, x => modal(x.no, `<p>${esc(tr(QC_K[x.ref_kind]))} <span class="num" data-nt>${esc(x.ref_label || '')}</span> · <span class="badge ${QC_S[x.status][1]}">${esc(tr(QC_S[x.status][0]))}</span></p>
    <ul class="small">${x.results.map(r => `<li>${r.ok ? '✓' : '✗'} <span data-nt>${esc(r.check)}</span></li>`).join('')}</ul>${x.note ? `<p class="small" data-nt>${esc(x.note)}</p>` : ''}${x.status !== 'pass' ? `<div class="row" style="gap:6px;flex-wrap:wrap">${x.item_id && can('stock') ? `<button type="button" class="btn sm" id="qhl">${esc(tr('حجز الكمية المرفوضة'))}</button>` : ''}${has('owner', 'admin') || can('stock') ? `<button type="button" class="btn sm pri" id="qcp">${esc(tr('إجراء تصحيحي'))}</button>` : ''}<a class="btn sm" href="#/holds">${esc(tr('المحجوز للجودة'))}</a></div>` : ''}`, { ok: 'إغلاق' }) && qcActs(x, im));
};
