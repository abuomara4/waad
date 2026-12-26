void 'v';   // not strict, as inside the page
'use strict';
/* ===== 0325: screens of the supply chain group B, loaded on their first visit: production execution (issues, returns, receipts in
   parts, scrap and rework, by-products, work in progress, variance), bill versions and alternatives, engineering changes, the
   manufacturing settings, cycle counts by value class, directed put-away, wave picking and the shop floor. ===== */
const mfxDeny = page => { page.innerHTML = `<div class="err">${esc(tr('غير مصرح'))}</div>`; };
const mfxKpi = (t, v, cls) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><b class="num ${cls || ''}">${v}</b></div>`;
const mfxQ = v => `<span class="num">${qtyTxt(v)}</span>`;
const MFX_MO = { planned: ['مخطط', ''], open: ['مؤكد', 'info'], in_progress: ['قيد التنفيذ', 'wait'], done: ['منتهٍ', 'ok'], closed: ['مقفل', ''], cancelled: ['ملغى', ''] };
const MFX_IK = { issue: 'صرف مواد', extra: 'صرف إضافي', return: 'مرتجع مواد', backflush: 'صرف مع الاستلام' };
const MFX_ECO = { draft: ['مسودة', ''], submitted: ['بانتظار الاعتماد', 'wait'], approved: ['معتمد ينتظر تاريخه', 'info'], rejected: ['مرفوض', 'bad'], applied: ['مطبّق', 'ok'], cancelled: ['ملغى', ''] };
const MFX_WV = { open: ['مفتوحة', 'wait'], picked: ['جُهّزت', 'ok'], cancelled: ['ملغاة', ''] };
const MFX_WHY = { rule: 'قاعدة الصنف', cat: 'قاعدة الفئة', same: 'موقع فيه الصنف', empty: 'موقع فارغ' };
const MFX_SR = ['مواد معيبة', 'خطأ تشغيل', 'عطل آلة', 'ضبط الآلة', 'تلف أثناء النقل'];
const mfxB = (m, k) => bdg((m[k] || [k])[0], (m[k] || [])[1]);
const mfxItems = () => db.get('items', { company_id: 'eq.' + S.cid, type: 'eq.stock', order: 'name', select: 'id,code,name,unit,category,track_expiry,shelf_days,active' });
const mfxWhSel = (ws, sel, name, blank) => `<select name="${name || 'wh'}">${blank ? opt('', tr(blank), sel || '') : ''}${ws.map(w => opt(w.id, w.code + ' · ' + whName(w), sel)).join('')}</select>`;

/* ---------- the production orders being executed ---------- */
VIEWS['#/mfgexec'] = async (page, arg) => {
  if (!(can('stock') || can('purch'))) return mfxDeny(page);
  if (arg) return mfxMoView(page, arg);
  const [mos, its] = await Promise.all([db.get('production_orders', { company_id: 'eq.' + S.cid, status: 'in.(planned,open,in_progress,done)', order: 'created_at.desc', limit: 300 }), mfxItems()]);
  const im = {}; its.forEach(i => im[i.id] = i);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('تنفيذ الإنتاج'))}</h1><div class="muted">${esc(tr('صرف المواد قبل الإنتاج وإضافيا ومرتجعا، واستلام الإنتاج على دفعات مع الهالك وإعادة التشغيل، والإنتاج تحت التشغيل والانحراف عن القائمة.'))}</div></div>
      <div class="row"><a class="btn" href="#/mfg?t=mo">${esc(tr('أوامر الإنتاج'))}</a><a class="btn" href="#/wip">${esc(tr('الإنتاج تحت التشغيل والانحرافات'))}</a></div></div>
    <div class="card">${tbl([{ t: 'الرقم', h: o => `<span class="num">${esc(o.no)}</span>` }, { t: 'الصنف', h: o => `<span data-nt>${esc((im[o.item_id] || {}).name || '')}</span>${o.bom_alt ? ' ' + bdg(tr('قائمة بديلة') + ' ' + o.bom_alt, 'info') : ''}` },
      { t: 'الكمية', r: 1, h: o => mfxQ(o.qty) }, { t: 'المستلم', r: 1, h: o => o.wip ? mfxQ(o.qty_done) : '—' }, { t: 'الهالك', r: 1, h: o => +o.scrap_done ? mfxQ(o.scrap_done) : '—' },
      { t: 'الحالة', h: o => mfxB(MFX_MO, o.status) }, { t: 'أمر البيع', h: o => o.sales_order_id ? bdg('مرتبط', 'info') : '' }], mos, { empty: 'لا توجد أوامر إنتاج', onRow: true })}</div>`;
  bindRows(page, mos, o => location.hash = '#/mfgexec/' + o.id);
};
async function mfxMoView(page, id) {
  const v = await db.rpc('mo_exec_view', { p_mo: id }), o = v.order, it = v.item, live = ['open', 'in_progress'].includes(o.status), edit = ['planned', 'open'].includes(o.status) && !o.wip, cs = can('stock');
  const wipv = v.wip.reduce((s, w) => s + n0(w.value), 0), subs = (v.ver && v.ver.subs) || [];
  const var8 = (o.wip || ['done', 'closed'].includes(o.status)) ? await db.rpc('mo_variance', { p_mo: id }).catch(() => null) : null;
  page.innerHTML = `<div class="head"><div><a href="#/mfgexec" class="small back">${esc(tr('تنفيذ الإنتاج'))}</a><h1>${esc(tr('أمر إنتاج'))} <span class="num">${esc(o.no)}</span> ${mfxB(MFX_MO, o.status)}</h1>
      <div class="muted"><b data-nt>${esc(it.name)}</b> × ${mfxQ(o.qty)} ${esc(uN(it.unit) || '')} · ${esc(tr('الخامات من'))} <span data-nt>${esc(v.src_wh || '')}</span> · ${esc(tr('الإنتاج إلى'))} <span data-nt>${esc(v.wh || '')}</span>
      ${v.ver ? ` · ${esc(tr('إصدار القائمة'))} <span class="num">${v.ver.ver}</span>${v.ver.alt ? ` (${esc(v.ver.alt)} <span data-nt>${esc(v.ver.name || '')}</span>)` : ''}` : ''}${v.so ? ` · ${esc(tr('لأمر البيع'))} <a class="num" href="#/orders/${v.so.id}">${esc(v.so.no)}</a> <span data-nt>${esc(v.so.customer || '')}</span>` : ''}</div></div>
      <div class="row" style="flex-wrap:wrap;gap:6px" id="mfxbar"><button class="btn" id="mfxp">${esc(tr('طباعة'))}</button></div></div>
    <div class="grid4">${mfxKpi('المخطط', qtyTxt(o.qty))}${mfxKpi('المستلم السليم', qtyTxt(o.wip ? o.qty_done : ['done', 'closed'].includes(o.status) ? o.qty : 0), 'ok')}${mfxKpi('الهالك', qtyTxt(o.scrap_done), +o.scrap_done ? 'bad' : '')}${mfxKpi('تحت التشغيل', money(r2(wipv)))}</div>
    <div id="mfxdoc"><div class="card"><h2>${esc(tr('مواد الأمر'))}</h2>${tbl([{ t: 'المادة', h: m => `<span class="num">${esc(m.code)}</span> <span data-nt>${esc(m.name)}</span>${m.sub_of ? ' ' + bdg(tr('بديل') + ' ×' + (+m.ratio), 'info') : ''}` },
        { t: 'المخطط', r: 1, h: m => `${mfxQ(m.planned)} <span class="small muted">${esc(uN(m.unit) || '')}</span>` }, { t: 'المصروف', r: 1, h: m => mfxQ(m.issued) },
        { t: '', h: m => cs && !m.sub_of && ['planned', 'open', 'in_progress'].includes(o.status) && subs.some(s => s.of === m.item) ? `<button type="button" class="btn sm" data-mfsb="${m.id}">${esc(tr('مادة بديلة'))}</button>` : '' }], v.materials, { search: false, empty: 'تُثبَّت مواد الأمر عند أول صرف أو استلام' })}</div>
      ${v.wip.length ? `<div class="card"><h2>${esc(tr('الإنتاج تحت التشغيل'))}</h2>${tbl([{ t: 'المادة', h: w => `<span data-nt>${esc(w.name)}</span>` }, { t: 'المصروف', r: 1, h: w => mfxQ(w.issued) }, { t: 'المستهلك', r: 1, h: w => mfxQ(w.used) },
        { t: 'في الأمر الآن', r: 1, h: w => mfxQ(w.qty) }, { t: 'القيمة', r: 1, h: w => money(w.value) }], v.wip, { search: false })}</div>` : ''}
      ${v.receipts.length ? `<div class="card"><h2>${esc(tr('الاستلامات'))}</h2>${tbl([{ t: '#', h: r => `<span class="num">${r.seq}</span>${r.final ? ' ' + bdg('الأخير', 'ok') : ''}` }, { t: 'التاريخ', h: r => fdate(r.date) },
        { t: 'سليم', r: 1, h: r => mfxQ(r.good_qty) }, { t: 'هالك', r: 1, h: r => +r.scrap_qty ? `${mfxQ(r.scrap_qty)} <span class="small muted" data-nt>${esc(r.scrap_reason || '')}</span>` : '—' }, { t: 'إعادة تشغيل', r: 1, h: r => +r.rework_qty ? mfxQ(r.rework_qty) : '—' },
        { t: 'المواد', r: 1, h: r => money(r.material) }, { t: 'التحويل', r: 1, h: r => money(n0(r.extra_fixed) + n0(r.routing)) }, { t: 'للهالك', r: 1, h: r => +r.scrap_cost ? money(r.scrap_cost) : '—' },
        { t: 'تكلفة الوحدة', r: 1, h: r => +r.good_qty ? money(r2(n0(r.main_value) / n0(r.good_qty))) : '—' }, { t: 'سجّله', h: r => `<span data-nt>${esc(r.by_name || '')}</span>` }], v.receipts, { search: false })}</div>` : ''}
      ${v.issues.length ? `<div class="card"><h2>${esc(tr('حركات المواد'))}</h2>${tbl([{ t: 'النوع', h: x => esc(tr(MFX_IK[x.kind] || x.kind)) }, { t: 'التاريخ', h: x => fdate(x.date) },
        { t: 'المواد', h: x => (x.lines || []).map(l => `<span data-nt>${esc(l.name)}</span> ${mfxQ(l.qty)}${l.batch ? ` <span class="small muted num">${esc(l.batch)}</span>` : ''}`).join('، ') },
        { t: 'القيمة', r: 1, h: x => money(x.value) }, { t: 'السبب', h: x => `<span data-nt>${esc(x.reason || '')}</span>` }, { t: 'سجّلها', h: x => `<span data-nt>${esc(x.by || '')}</span>` }], v.issues, { search: false })}</div>` : ''}
      ${var8 && var8.rows.length ? `<div class="card"><h2>${esc(tr('الاستهلاك الفعلي مقابل القائمة'))}</h2><p class="small muted">${esc(tr('المنتج'))} ${mfxQ(var8.made)} (${esc(tr('سليم'))} ${mfxQ(var8.good)}) · ${esc(tr('نسبة السليم'))} ${var8.yield == null ? '—' : `<span class="num">${+var8.yield}%</span>`}</p>
        ${tbl([{ t: 'المادة', h: r => `<span data-nt>${esc(r.name)}</span>` }, { t: 'حسب القائمة', r: 1, h: r => mfxQ(r.std) }, { t: 'الفعلي', r: 1, h: r => mfxQ(r.actual) },
          { t: 'الفرق', r: 1, h: r => `<span class="num ${n0(r.diff) > 0 ? 'bad' : ''}">${qtyTxt(r.diff)}</span>${r.pct == null ? '' : ` <span class="small muted num">(${+r.pct}%)</span>`}` }, { t: 'قيمة الفرق', r: 1, h: r => money(r.value) }], var8.rows, { search: false })}</div>` : ''}</div>`;
  $('#mfxp', page).onclick = () => printBlock($('#mfxdoc', page), tr('أمر إنتاج') + ' ' + o.no + ' · ' + it.name);
  $$('[data-mfsb]', page).forEach(b => b.onclick = () => mfxSubDlg(o, v, +b.dataset.mfsb));
  if (!cs) return;
  const bar = $('#mfxbar', page), add = (t, fn, cls) => { const b = document.createElement('button'); b.className = 'btn ' + (cls || ''); b.textContent = tr(t); b.onclick = fn; bar.insertBefore(b, bar.firstChild); };
  if (edit) add('المستودعات وأمر البيع', () => mfxLinkDlg(o, it));
  if (live) {
    add('مرتجع مواد', () => mfxIssueDlg(o, v, 'return')); add('صرف إضافي', () => mfxIssueDlg(o, v, 'extra')); add('صرف مواد', () => mfxIssueDlg(o, v, 'issue'));
    add('إنهاء الأمر', () => mfxRecvDlg(o, v, true)); add('استلام إنتاج', () => mfxRecvDlg(o, v, false), 'pri');
  }
}
async function mfxIssueDlg(o, v, kind) {
  const left = m => Math.max(0, r2(n0(m.planned) - n0(m.issued)));
  const rows = kind === 'return' ? v.wip.filter(w => n0(w.qty) > 0).map(w => ({ item: w.item, name: w.name, unit: w.unit, max: w.qty, def: '' })) : kind === 'issue' ? v.materials.map(m => ({ item: m.item, name: m.name, unit: m.unit, max: left(m), def: left(m) || '' })) : [];
  if (kind === 'return' && !rows.length) return toast(tr('لا مواد في الأمر لإرجاعها'));
  const snSet = typeof mfxSnPrep === 'function' ? await mfxSnPrep(rows) : new Set();   // 0341: serial numbers of tracked materials
  const line = (r, i) => `<div class="row" style="gap:8px;align-items:center;margin:4px 0;flex-wrap:wrap" data-mfl="${r.item}"><span style="flex:2" data-nt>${esc(r.name)}</span><input type="number" min="0" step="0.001" ${r.max != null && kind === 'return' ? `max="${+r.max}"` : ''} value="${r.def}" style="width:110px" aria-label="${esc(tr('الكمية'))}"> <span class="small muted">${esc(uN(r.unit) || '')}${r.max != null ? ' · ' + esc(tr(kind === 'return' ? 'في الأمر' : 'المتبقي')) + ' ' + qtyTxt(r.max) : ''}</span>${typeof mfxSnBox === 'function' ? mfxSnBox(r.item, snSet) : ''}</div>`;
  const d = modal(tr(MFX_IK[kind]) + ' · ' + o.no, `${kind === 'extra' ? `<div id="mfxel">${[0, 1].map(i => `<div class="row" style="gap:6px;align-items:end" data-mfx>${field(i ? '' : 'المادة', itemPick('xi' + i, { src: 'stock' }))}${field(i ? '' : 'الكمية', inp('xq' + i, '', 'type="number" min="0.001" step="0.001" style="width:110px"'))}</div>`).join('')}</div>` : rows.map(line).join('')}
    <div class="fg">${field('التاريخ', `<input type="date" name="d" value="${today()}" max="${today()}">`)}${kind !== 'issue' ? field('السبب', inp('reason', '', 'required maxlength="300"'), 'wide') : ''}</div>
    <p class="small muted">${esc(tr(kind === 'return' ? 'تعود المواد إلى مستودع الخامات بتكلفتها في الأمر.' : kind === 'extra' ? 'الصرف الإضافي فوق القائمة يظهر انحرافا في الاستهلاك.' : 'تُصرف المواد من مستودع الخامات إلى الإنتاج تحت التشغيل.'))}</p>`, {
    ok: MFX_IK[kind], onOk: async f => {
      const ls = kind === 'extra' ? $$('[data-mfx]', d).map((x, i) => ({ item: f['xi' + i], qty: +f['xq' + i] || 0 })) : $$('[data-mfl]', d).map(x => ({ item: x.dataset.mfl, qty: +$('input', x).value || 0 }));
      const sn = typeof mfxSnRead === 'function' ? mfxSnRead(d) : null, args = { p_mo: o.id, p_kind: kind, p_lines: ls.filter(x => x.item && x.qty > 0), p_date: f.d, p_reason: f.reason || null };
      const r = await db.rpc(sn ? 'mo_issue_sn' : 'mo_issue', sn ? Object.assign(args, { p_serials: sn }) : args); toast(tr('تم') + ' · ' + money(Math.abs(n0(r.value)))); route(); } });
}
async function mfxRecvDlg(o, v, fin) {
  const it = v.item, fl = v.floor || {}, outs = v.outputs_items || [];
  const d = modal(tr(fin ? 'إنهاء الأمر' : 'استلام إنتاج') + ' · ' + o.no, `<p><b data-nt>${esc(it.name)}</b> · ${esc(tr('المخطط'))} ${mfxQ(o.qty)} · ${esc(tr('استُلم'))} ${mfxQ(o.qty_done)}${n0(fl.good) ? ` · ${esc(tr('أبلغت أرضية المصنع'))} ${mfxQ(fl.good)}` : ''}</p>
    <div class="fg">${field('الكمية السليمة', inp('good', fin ? Math.max(0, r2(n0(o.qty) - n0(o.qty_done) - n0(o.scrap_done))) : '', 'type="number" min="0" step="0.001"'))}${field('الهالك', inp('scrap', '', 'type="number" min="0" step="0.001"'))}
      ${field('سبب الهالك', `<input name="reason" list="mfxsr" maxlength="200"><datalist id="mfxsr">${MFX_SR.map(x => `<option value="${esc(tr(x))}">`).join('')}</datalist>`)}${field('لإعادة التشغيل', inp('rework', '', 'type="number" min="0" step="0.001"'))}
      ${field('التاريخ', `<input type="date" name="d" value="${today()}" max="${today()}">`)}${field('رقم الدفعة', inp('batch', o.batch || o.no, 'dir="ltr" maxlength="60"'))}${it.track_expiry ? field('تاريخ الانتهاء', `<input type="date" name="expiry" value="${o.expiry || (it.shelf_days ? addDays(today(), it.shelf_days) : '')}">`) : ''}</div>
    ${outs.length ? `<h3>${esc(tr('النواتج الثانوية والمشتركة'))}</h3>${outs.map(x => `<label class="row small" style="gap:8px;margin:4px 0"><span style="flex:2" data-nt>${esc(x.name)}</span> ${bdg(x.kind === 'co' ? 'مشترك' : 'ثانوي', 'info')} <input type="number" min="0" step="0.001" data-mfo="${x.item}" placeholder="${esc(tr('حسب القائمة'))}" style="width:110px"> <span class="muted">${esc(uN(x.unit) || '')}</span></label>`).join('')}` : ''}
    <p class="muted small">${esc(tr(fin ? 'الاستلام الأخير يستهلك كل ما بقي من مواد في الأمر وينهيه. أرجع المواد الزائدة قبله إن وُجدت.' : 'يُصرف مع الاستلام ما ينقص من مواد الكمية المنتجة، ويدخل الصنف بتكلفة ما استهلكه.'))}</p>`, {
    ok: fin ? 'إنهاء' : 'استلام', onOk: async f => { const ou = {}; $$('[data-mfo]', d).forEach(i => { if (i.value !== '') ou[i.dataset.mfo] = +i.value; });
      const r = await db.rpc('mo_receive', { p_mo: o.id, p: { good: +f.good || 0, scrap: +f.scrap || 0, rework: +f.rework || 0, reason: f.reason, date: f.d, batch: f.batch, expiry: f.expiry || null, final: fin, outputs: ou } });
      toast(tr('تم الاستلام') + (r.unit_cost != null ? ' · ' + tr('تكلفة الوحدة') + ' ' + money(r.unit_cost) : '')); route(); } });
}
function mfxSubDlg(o, v, lineId) {
  const m = v.materials.find(x => x.id === lineId), subs = ((v.ver && v.ver.subs) || []).filter(s => s.of === m.item);
  modal(tr('مادة بديلة') + ' · ' + uN(m.name), `<div class="fg">${field('البديل المعتمد', `<select name="it">${subs.map(s => opt(s.item, uN((v.materials.find(x => x.item === s.item) || {}).name) || uT(s.item.slice(0, 8)), '') ).join('')}</select>`, 'wide')}
    ${field('الكمية من المكوّن الأصلي', inp('q', Math.max(0, r2(n0(m.planned) - n0(m.issued))), 'type="number" min="0.001" step="0.001" required'))}</div><p class="small muted">${esc(tr('تُحسب كمية البديل بنسبته في قائمة المكوّنات.'))}</p>`, {
    ok: 'استبدال', onOk: async f => { await db.rpc('mo_substitute', { p_mo: o.id, p_line: lineId, p_item: f.it, p_qty: +f.q }); toast(tr('تم')); route(); } });
  // names of substitutes not yet in the order
  db.get('items', { id: 'in.(' + subs.map(s => s.item).join(',') + ')', select: 'id,code,name' }).then(rs => rs.forEach(r => { const op = $(`#dlg option[value="${r.id}"]`); if (op) op.textContent = r.code + ' · ' + r.name; })).catch(() => {});
}
async function mfxLinkDlg(o, it) {
  const ws = (await whList()).filter(w => w.active && !w.is_transit), sos = await db.get('sales_orders', { company_id: 'eq.' + S.cid, kind: 'eq.order', status: 'eq.open', select: 'id,no', order: 'date.desc', limit: 200 }).catch(() => []);
  const ls = sos.length ? await db.get('sales_order_lines', { item_id: 'eq.' + it.id, order_id: 'in.(' + sos.map(s => s.id).join(',') + ')', select: 'id,order_id,qty,delivered' }).catch(() => []) : [];
  const son = {}; sos.forEach(s => son[s.id] = s.no);
  modal(tr('المستودعات وأمر البيع') + ' · ' + o.no, `<div class="fg">${field('مستودع الخامات', mfxWhSel(ws, o.src_wh_id || o.warehouse_id, 'src'))}
    ${field('بند أمر البيع', `<select name="sol">${opt('', tr('بلا ربط'), o.so_line_id || '')}${ls.map(l => opt(l.id, son[l.order_id] + ' · ' + qtyTxt(n0(l.qty) - n0(l.delivered)), o.so_line_id || '')).join('')}</select>`, 'wide')}</div>`, {
    onOk: async f => { await db.rpc('mo_save', { p_company: S.cid, p: { id: o.id, qty: +o.qty, date: o.planned_date, batch: o.batch, expiry: o.expiry || '', note: o.note, src_wh: f.src, so_line: f.sol || '' } }); toast(tr('تم الحفظ')); route(); } });
}

/* ---------- work in progress and variance ---------- */
VIEWS['#/wip'] = async (page, arg, q) => {
  if (!(can('stock') || can('reports') || can('je'))) return mfxDeny(page);
  const t = (q && q.get('t')) === 'var' ? 'var' : 'wip', from = (q && q.get('f')) || addDays(today(), -30), to = (q && q.get('to')) || today();
  const head = `<div class="head"><div><h1>${esc(tr('الإنتاج تحت التشغيل والانحرافات'))}</h1><div class="muted">${esc(tr('قيمة المواد المصروفة للأوامر ولم تُستهلك بعد مقابل حساب 1310، والاستهلاك الفعلي مقابل قائمة المكوّنات.'))}</div></div>
      <div class="row"><button class="btn" id="mfxx">${esc(tr('تصدير وطباعة'))}</button></div></div>
    <div class="tabs" role="tablist">${[['wip', 'تحت التشغيل'], ['var', 'الانحرافات والهالك']].map(([k, l]) => `<a href="#/wip?t=${k}" class="tab${k === t ? ' on' : ''}" role="tab" aria-selected="${k === t}">${esc(tr(l))}</a>`).join('')}</div>`;
  if (t === 'wip') {
    const r = await db.rpc('wip_report', { p_company: S.cid }), sum = r.rows.reduce((s, x) => s + n0(x.wip), 0);
    page.innerHTML = head + `<div class="grid4">${mfxKpi('تحت التشغيل حسب الأوامر', money(r2(sum)))}${r.ledger != null ? mfxKpi('رصيد حساب 1310', money(r.ledger), Math.abs(n0(r.ledger) - sum) >= 0.01 ? 'bad' : 'ok') : ''}</div>
      <div class="card" id="mfxt">${tbl([{ t: 'الأمر', h: x => `<a class="num" href="#/mfgexec/${x.mo}">${esc(x.no)}</a>` }, { t: 'الصنف', h: x => `<span data-nt>${esc(x.item)}</span>` }, { t: 'الحالة', h: x => mfxB(MFX_MO, x.status) },
        { t: 'المخطط', r: 1, h: x => mfxQ(x.qty) }, { t: 'المستلم', r: 1, h: x => mfxQ(x.done) }, { t: 'المصروف', r: 1, h: x => money(x.issued) }, { t: 'المستهلك', r: 1, h: x => money(x.used) }, { t: 'تحت التشغيل', r: 1, h: x => `<b>${money(x.wip)}</b>` }], r.rows, { empty: 'لا مواد في أوامر الإنتاج الآن' })}
      ${r.ledger == null ? `<p class="small muted">${esc(tr('رصيد الحساب يظهر لمن يرى كل الفروع.'))}</p>` : ''}</div>`;
  } else {
    const rows = await db.rpc('mfg_variance', { p_company: S.cid, p_from: from, p_to: to });
    page.innerHTML = head + `<form class="row card" id="mfxf" style="gap:8px;align-items:end">${field('من', `<input type="date" name="f" value="${from}">`)}${field('إلى', `<input type="date" name="to" value="${to}">`)}<button class="btn">${esc(tr('عرض'))}</button></form>
      <div class="card" id="mfxt">${tbl([{ t: 'الأمر', h: x => `<a class="num" href="#/mfgexec/${x.mo}">${esc(x.no)}</a>` }, { t: 'الصنف', h: x => `<span data-nt>${esc(x.item)}</span>` }, { t: 'انتهى', h: x => fdate(x.done_on) },
        { t: 'سليم', r: 1, h: x => mfxQ(x.good) }, { t: 'هالك', r: 1, h: x => +x.scrap ? mfxQ(x.scrap) : '—' }, { t: 'نسبة السليم', r: 1, h: x => `<span class="num">${+x.yield}%</span>` }, { t: 'التكلفة', r: 1, h: x => money(x.cost) },
        { t: 'انحراف المواد', r: 1, h: x => `<span class="${n0(x.var) > 0 ? 'bad' : ''}">${money(x.var)}</span>` }], rows, { empty: 'لا أوامر منتهية في الفترة' })}
      <p class="small muted">${esc(tr('الانحراف = (الفعلي − حسب القائمة للكمية المنتجة) × تكلفة المادة. موجب = استهلاك زائد.'))}</p></div>`;
    $('#mfxf', page).onsubmit = e => { e.preventDefault(); const f = formData(e.target); location.hash = `#/wip?t=var&f=${f.f}&to=${f.to}`; };
  }
  $('#mfxx', page).onclick = () => exportMenu($('#mfxt', page), tr(t === 'wip' ? 'الإنتاج تحت التشغيل' : 'انحرافات الإنتاج'));
};

/* ---------- bill versions, alternatives, substitutes, by-products, engineering changes ---------- */
function mfxBill(its, n, withName) {
  const so = sel => its.map(i => opt(i.id, (i.code ? i.code + ' · ' : '') + uN(i.name), sel)).join('');
  const L = l => `<div class="row" style="gap:6px;margin:3px 0" data-mbl><select style="flex:2" aria-label="${esc(tr('المكوّن'))}">${opt('', '—', '')}${so(l && l.item)}</select><input type="number" min="0.0001" step="0.0001" placeholder="${esc(tr('الكمية'))}" value="${l ? +l.qty : ''}" style="flex:1"><input type="number" min="0" max="90" step="0.5" placeholder="${esc(tr('هدر %'))}" value="${l && +l.scrap ? +l.scrap : ''}" style="flex:1"></div>`;
  const O = x => `<div class="row" style="gap:6px;margin:3px 0" data-mbo><select style="flex:2" aria-label="${esc(tr('الناتج'))}">${opt('', '—', '')}${so(x && x.item)}</select><input type="number" min="0.0001" step="0.0001" placeholder="${esc(tr('الكمية'))}" value="${x ? +x.qty : ''}" style="flex:1">
      <select style="flex:1" aria-label="${esc(tr('النوع'))}">${opt('by', tr('ثانوي'), x ? x.kind : 'by')}${opt('co', tr('مشترك'), x ? x.kind : '')}</select><input type="number" min="0" step="0.01" placeholder="${esc(tr('قيمة الوحدة أو الحصة %'))}" value="${x ? (x.kind === 'co' ? +x.share : x.value == null ? '' : +x.value) : ''}" style="flex:1"></div>`;
  const B = x => `<div class="row" style="gap:6px;margin:3px 0" data-mbs><select style="flex:2" aria-label="${esc(tr('المكوّن'))}">${opt('', '—', '')}${so(x && x.of)}</select><select style="flex:2" aria-label="${esc(tr('البديل'))}">${opt('', '—', '')}${so(x && x.item)}</select><input type="number" min="0.0001" step="0.0001" placeholder="${esc(tr('النسبة'))}" value="${x ? +x.ratio : ''}" style="flex:1"></div>`;
  const ls = (n && n.lines) || [], os = (n && n.outputs) || [], ss = (n && n.subs) || [];
  return `<div class="fg">${withName ? field('اسم القائمة البديلة', inp('bname', n && n.name, 'maxlength="80"')) : ''}${field('كمية الدفعة', inp('bout', n ? +n.output_qty : 1, 'type="number" min="0.001" step="0.001"'))}${field('تكلفة إضافية للدفعة', inp('bext', n ? +n.extra_cost : 0, 'type="number" min="0" step="0.01"'))}</div>
    <h3>${esc(tr('المكوّنات لكل دفعة'))}</h3><div data-mbw="l">${[...ls, null, null].map(L).join('')}</div>
    <h3>${esc(tr('النواتج الثانوية والمشتركة'))}</h3><p class="small muted">${esc(tr('الثانوي بقيمة للوحدة تُخصم من التكلفة، والمشترك بحصة من التكلفة.'))}</p><div data-mbw="o">${[...os, null].map(O).join('')}</div>
    <h3>${esc(tr('مواد بديلة'))}</h3><p class="small muted">${esc(tr('النسبة = كم وحدة من البديل مقابل وحدة من المكوّن.'))}</p><div data-mbw="s">${[...ss, null].map(B).join('')}</div>`;
}
function mfxBillRead(d) {
  const v = x => [...x.querySelectorAll('select,input')].map(e => e.value);
  return { output_qty: +$('[name=bout]', d).value || 1, extra_cost: +$('[name=bext]', d).value || 0, name: $('[name=bname]', d) ? $('[name=bname]', d).value : null,
    lines: $$('[data-mbl]', d).map(v).filter(a => a[0] && +a[1] > 0).map(a => ({ item: a[0], qty: +a[1], scrap: +a[2] || 0 })),
    outputs: $$('[data-mbo]', d).map(v).filter(a => a[0] && +a[1] > 0).map(a => ({ item: a[0], qty: +a[1], kind: a[2], share: a[2] === 'co' ? +a[3] : null, value: a[2] === 'by' && a[3] !== '' ? +a[3] : null })),
    subs: $$('[data-mbs]', d).map(v).filter(a => a[0] && a[1] && +a[2] > 0).map(a => ({ of: a[0], item: a[1], ratio: +a[2] })) };
}
VIEWS['#/bomver'] = async (page, arg, q) => {
  if (!(can('stock') || can('purch'))) return mfxDeny(page);
  const t = (q && q.get('t')) === 'eco' ? 'eco' : 'ver';
  const [its, boms, set] = await Promise.all([mfxItems(), db.get('boms', { company_id: 'eq.' + S.cid, select: 'id,item_id' }), db.rpc('mfg_settings_get', { p_company: S.cid })]);
  const im = {}; its.forEach(i => im[i.id] = i); const nm = id => (im[id] || {}).name || '—';
  const head = `<div class="head"><div><h1>${esc(tr('إصدارات القوائم والتغييرات الهندسية'))}</h1><div class="muted">${esc(tr('كل حفظ لقائمة المكوّنات يُبقي التركيبة السابقة بتاريخها، وللصنف قوائم بديلة ومواد بديلة ونواتج ثانوية، والتغيير الهندسي يعتمده غير طالبه ويسري في تاريخه.'))}</div></div>
      <div class="row"><a class="btn" href="#/mfg?t=bom">${esc(tr('قوائم المكوّنات'))}</a>${has('owner', 'admin', 'finance') ? `<a class="btn" href="#/mfgset">${esc(tr('إعدادات التصنيع'))}</a>` : ''}${can('stock') ? `<button class="btn pri" id="mfxen">+ ${esc(tr('أمر تغيير هندسي'))}</button>` : ''}</div></div>
    ${set.eco_required ? `<div class="note">${esc(tr('إعداد المنشأة: تُعدَّل القوائم بأمر تغيير هندسي معتمد فقط.'))}</div>` : ''}
    <div class="tabs" role="tablist">${[['ver', 'الإصدارات والبدائل'], ['eco', 'أوامر التغيير الهندسي']].map(([k, l]) => `<a href="#/bomver?t=${k}" class="tab${k === t ? ' on' : ''}" role="tab" aria-selected="${k === t}">${esc(tr(l))}</a>`).join('')}</div>`;
  const ecoForm = async (e, item) => { const it0 = e ? e.item_id : item, cur = it0 ? (await db.get('bom_versions', { item_id: 'eq.' + it0, alt: 'eq.' + ((e && e.alt) || ''), status: 'eq.active' }).catch(() => []))[0] : null, n = e ? e.proposed : cur;
    const d = modal(e ? tr('أمر تغيير هندسي') + ' ' + e.no : tr('أمر تغيير هندسي'), `<div class="fg">${field('الصنف', `<select name="item" ${e ? 'disabled' : ''}>${its.map(i => opt(i.id, (i.code ? i.code + ' · ' : '') + uN(i.name), it0)).join('')}</select>`, 'wide')}
      ${field('رمز القائمة البديلة (فارغ = الرئيسية)', inp('alt', e ? e.alt : '', `dir="ltr" maxlength="20" ${e ? 'disabled' : ''}`))}${field('يسري من', `<input type="date" name="eff" value="${e ? e.effective : today()}" min="${today()}">`)}
      ${field('عنوان التغيير', inp('title', e && e.title, 'required maxlength="150"'), 'wide')}${field('السبب', `<textarea name="reason" rows="2" maxlength="1000">${esc((e && e.reason) || '')}</textarea>`, 'wide')}</div>${mfxBill(its, n, true)}`, {
      wide: true, ok: 'حفظ مسودة', onOk: async f => { const p = mfxBillRead(d); const id = await db.rpc('eco_save', { p_company: S.cid, p_doc: { id: e ? e.id : null, item: f.item || it0, alt: f.alt || '', title: f.title, reason: f.reason, effective: f.eff, proposed: p } }); toast(tr('حُفظت المسودة')); location.hash = '#/bomver?t=eco&e=' + id; } }); return d; };
  if (t === 'eco') {
    const es = await db.get('eng_changes', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 300 }), me = S.session && S.session.user && S.session.user.id, appr = has('owner', 'admin') || can('stockadj');
    page.innerHTML = head + `<div class="card">${tbl([{ t: 'الرقم', h: e => `<span class="num">${esc(e.no)}</span>` }, { t: 'الصنف', h: e => `<span data-nt>${esc(nm(e.item_id))}</span>${e.alt ? ' ' + bdg(e.alt, 'info') : ''}` }, { t: 'التغيير', h: e => `<span data-nt>${esc(e.title)}</span>` },
      { t: 'يسري من', h: e => fdate(e.effective) }, { t: 'طلبه', h: e => `<span data-nt>${esc(e.req_name || '')}</span>` }, { t: 'الحالة', h: e => mfxB(MFX_ECO, e.status) + (e.dec_note ? `<div class="small muted" data-nt>${esc(e.dec_note)}</div>` : '') },
      { t: '', h: e => { const B = (k, l, c) => `<button type="button" class="btn sm ${c || ''}" data-${k}="${e.id}">${esc(tr(l))}</button> `, mine = e.req_by === me;
        return (e.status === 'draft' && (mine || has('owner', 'admin')) ? B('mfee', 'تعديل') + B('mfes', 'رفع للاعتماد', 'pri') : '') + (e.status === 'submitted' && appr && (!mine || has('owner')) ? B('mfea', 'اعتماد', 'pri') + B('mfer', 'رفض') : '')
          + B('mfev', 'المقارنة') + (['draft', 'submitted', 'approved'].includes(e.status) && (mine || has('owner', 'admin')) ? B('mfec', 'إلغاء', 'danger') : ''); } }], es, { empty: 'لا توجد أوامر تغيير هندسي' })}
      <p class="small muted">${esc(tr('يعتمد التغيير المالك أو الإدارة أو صاحب صلاحية تسويات المخزون، ولا يعتمد صاحب الطلب طلبه. المعتمد بتاريخ لاحق يُطبَّق في تاريخه تلقائيا.'))}</p></div>`;
    const by = id => es.find(x => x.id === id), act = (k, a, note) => $$(`[data-${k}]`, page).forEach(b => b.onclick = async () => {
      const go = async n => { const r = await db.rpc('eco_act', { p_id: b.dataset[k], p_act: a, p_note: n || null }); toast(tr(r === 'applied' ? 'طُبّق التغيير على القائمة' : 'تم')); route(); };
      if (note) modal(tr('رفض التغيير'), field('السبب', inp('n', '', 'required maxlength="500"'), 'wide'), { ok: 'رفض', onOk: async f => go(f.n) }); else busy(b, () => go().catch(er => toast(er.message))); });
    act('mfes', 'submit'); act('mfea', 'approve'); act('mfer', 'reject', true); act('mfec', 'cancel');
    $$('[data-mfee]', page).forEach(b => b.onclick = () => ecoForm(by(b.dataset.mfee)));
    $$('[data-mfev]', page).forEach(b => b.onclick = () => { const e = by(b.dataset.mfev), side = n => n ? tbl([{ t: 'المكوّن', h: l => `<span data-nt>${esc(nm(l.item))}</span>` }, { t: 'الكمية', r: 1, h: l => mfxQ(l.qty) }, { t: 'هدر %', r: 1, h: l => +l.scrap ? `<span class="num">${+l.scrap}</span>` : '—' }], n.lines || [], { search: false, page: false }) + `<p class="small muted">${esc(tr('كمية الدفعة'))} ${mfxQ(n.output_qty)} · ${esc(tr('تكلفة إضافية للدفعة'))} ${money(n.extra_cost)} · ${esc(tr('نواتج'))} <span class="num">${(n.outputs || []).length}</span> · ${esc(tr('بدائل'))} <span class="num">${(n.subs || []).length}</span></p>` : `<p class="muted">—</p>`;
      modal(tr('المقارنة') + ' · ' + e.no, `<div class="grid2"><div><h3>${esc(tr('قبل'))}${e.before ? ` (${esc(tr('الإصدار'))} <span class="num">${e.before.ver}</span>)` : ''}</h3>${side(e.before)}</div><div><h3>${esc(tr('بعد'))}</h3>${side(e.proposed)}</div></div>`, { wide: true }); });
    const qe = q && q.get('e'); if (qe && by(qe) && by(qe).status === 'draft') ecoForm(by(qe));
    if ($('#mfxen', page)) $('#mfxen', page).onclick = () => ecoForm(null, null);
    return;
  }
  const made = boms.map(b => b.item_id), item = (q && q.get('i')) || made[0];
  const vs = item ? await db.get('bom_versions', { item_id: 'eq.' + item, order: 'alt,ver.desc' }) : [];
  const main = vs.filter(x => !x.alt), alts = vs.filter(x => x.alt && x.status === 'active'), act = main.find(x => x.status === 'active');
  const lineTxt = x => (x.lines || []).map(l => `<span data-nt>${esc(nm(l.item))}</span> <span class="num">${+l.qty}</span>`).join('، ');
  page.innerHTML = head + `<div class="card"><form class="row" id="mfxi" style="gap:8px;align-items:end">${field('الصنف المصنّع', `<select name="i">${made.map(id => opt(id, nm(id), item)).join('')}</select>`)}<button class="btn">${esc(tr('عرض'))}</button></form></div>
    ${!item ? `<div class="note">${esc(tr('عرّف قائمة مكوّنات لصنف أولا.'))}</div>` : `<div class="card"><div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:6px"><h2 style="margin:0">${esc(tr('إصدارات القائمة الرئيسية'))}</h2>
      ${can('stock') && act ? `<button class="btn" id="mfxsb">${esc(tr(set.eco_required ? 'اقتراح تغيير (أمر تغيير هندسي)' : 'البدائل والنواتج'))}</button>` : ''}</div>
      ${tbl([{ t: 'الإصدار', h: x => `<span class="num">${x.ver}</span> ${x.status === 'active' ? bdg('ساري', 'ok') : ''}` }, { t: 'من', h: x => fdate(x.valid_from) }, { t: 'إلى', h: x => x.valid_to ? fdate(x.valid_to) : '—' },
        { t: 'المكوّنات', h: lineTxt }, { t: 'نواتج', r: 1, h: x => `<span class="num">${(x.outputs || []).length}</span>` }, { t: 'بدائل', r: 1, h: x => `<span class="num">${(x.subs || []).length}</span>` },
        { t: 'السبب', h: x => `<span data-nt>${esc(x.reason || '')}</span>` }, { t: 'بواسطة', h: x => `<span data-nt>${esc(x.by_name || '')}</span>` }], main, { search: false })}</div>
    <div class="card"><div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:6px"><h2 style="margin:0">${esc(tr('القوائم البديلة'))}</h2>${can('stock') && !set.eco_required ? `<button class="btn" id="mfxan">+ ${esc(tr('قائمة بديلة'))}</button>` : ''}</div>
      ${tbl([{ t: 'الرمز', h: x => `<b class="num">${esc(x.alt)}</b> <span data-nt>${esc(x.name || '')}</span>` }, { t: 'الإصدار', r: 1, h: x => `<span class="num">${x.ver}</span>` }, { t: 'من', h: x => fdate(x.valid_from) }, { t: 'المكوّنات', h: lineTxt },
        { t: '', h: x => can('stock') ? `<button type="button" class="btn sm danger" data-mfao="${esc(x.alt)}">${esc(tr('إيقاف'))}</button>` : '' }], alts, { search: false, empty: 'لا قوائم بديلة: تُختار عند إنشاء أمر الإنتاج' })}</div>`}`;
  $('#mfxi', page).onsubmit = e => { e.preventDefault(); location.hash = '#/bomver?i=' + formData(e.target).i; };
  if ($('#mfxen', page)) $('#mfxen', page).onclick = () => ecoForm(null, item);
  if ($('#mfxsb', page)) $('#mfxsb', page).onclick = () => { if (set.eco_required) return ecoForm(null, item);
    const d = modal(tr('البدائل والنواتج') + ' · ' + nm(item), mfxBill(its, act) + field('سبب التعديل', inp('why', '', 'maxlength="300"'), 'wide'), { wide: true, onOk: async f => { const p = mfxBillRead(d); p.cost_src = undefined; p.reason = f.why;
      await db.rpc('bom_save', { p_company: S.cid, p_item: item, p: { output_qty: p.output_qty, extra_cost: p.extra_cost, lines: p.lines, outputs: p.outputs, subs: p.subs, reason: f.why } }); toast(tr('حُفظ إصدار جديد')); route(); } }); };
  if ($('#mfxan', page)) $('#mfxan', page).onclick = () => { const d = modal(tr('قائمة بديلة') + ' · ' + nm(item), field('الرمز', inp('code', '', 'dir="ltr" maxlength="20" required placeholder="B"')) + mfxBill(its, act ? Object.assign({}, act, { name: '', outputs: [], subs: [] }) : null, true), {
    wide: true, onOk: async f => { const p = mfxBillRead(d); await db.rpc('bom_alt_save', { p_company: S.cid, p_item: item, p_alt: f.code, p: p }); toast(tr('تم الحفظ')); route(); } }); };
  $$('[data-mfao]', page).forEach(b => b.onclick = () => busy(b, async () => { try { await db.rpc('bom_alt_off', { p_company: S.cid, p_item: item, p_alt: b.dataset.mfao }); route(); } catch (e) { toast(e.message); } }));
};

/* ---------- manufacturing settings and the workers of each centre ---------- */
VIEWS['#/mfgset'] = async page => {
  if (!(can('stock') || has('owner', 'admin', 'finance'))) return mfxDeny(page);
  const [s, ws, wcs, emps] = await Promise.all([db.rpc('mfg_settings_get', { p_company: S.cid }), whList(), can('stock') ? db.get('work_centers', { company_id: 'eq.' + S.cid, active: 'eq.true', order: 'code' }) : [],
    can('stock') ? db.get('employees', { company_id: 'eq.' + S.cid, end_date: 'is.null', select: 'id,emp_no,full_name', order: 'full_name' }).catch(() => []) : []]);
  const wa = ws.filter(w => w.active && !w.is_transit), ed = has('owner', 'admin', 'finance'), en = {}; emps.forEach(e => en[e.id] = e.full_name);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('إعدادات التصنيع والجرد الدوري'))}</h1><div class="muted">${esc(tr('اختيارات المنشأة: لا يفرضها نظام ولا معيار، راجعها مع محاسبك.'))}</div></div></div>
    <form class="card" id="mfxs"><div class="fg">${field('مستودع الخامات الافتراضي', mfxWhSel(wa, s.raw_wh || '', 'raw_wh', 'مستودع الأمر نفسه'))}${field('مستودع الإنتاج التام الافتراضي', mfxWhSel(wa, s.fg_wh || '', 'fg_wh', 'المستودع الافتراضي'))}
      ${field('تكلفة الهالك', `<select name="scrap_acct">${opt('absorb', tr('تُحمّل على الوحدات السليمة'), s.scrap_acct)}${opt('expense', tr('مصروف هالك الإنتاج (5195)'), s.scrap_acct)}</select>`, 'wide')}
      <label class="row small" style="gap:6px"><input type="checkbox" name="eco_required" ${s.eco_required ? 'checked' : ''} style="width:auto"> ${esc(tr('تعديل القوائم بأمر تغيير هندسي معتمد فقط'))}</label></div>
      <h3>${esc(tr('الجرد الدوري: كل كم يوما يُعدّ الصنف حسب فئته'))}</h3><div class="fg">${[['cc_a', 'الفئة A'], ['cc_b', 'الفئة B'], ['cc_c', 'الفئة C'], ['cc_n', 'بلا حركة']].map(([k, l]) => field(l, inp(k, s[k], 'type="number" min="1" max="730"'))).join('')}</div>
      ${ed ? `<button class="btn pri">${esc(tr('حفظ'))}</button>` : `<p class="small muted">${esc(tr('يعدّلها المالك أو الإدارة أو المالية.'))}</p>`}</form>
    ${wcs.length ? `<div class="card"><h2>${esc(tr('عمال مراكز العمل (أرضية المصنع)'))}</h2>${tbl([{ t: 'المركز', h: w => `<span class="num">${esc(w.code)}</span> <span data-nt>${esc(w.name)}</span>` },
      { t: 'العمال', h: w => (w.operators || []).map(id => `<span data-nt>${esc(en[id] || '')}</span>`).join('، ') || '—' }, { t: '', h: w => `<button type="button" class="btn sm" data-mfwo="${w.id}">${esc(tr('تعديل'))}</button>` }], wcs, { search: false })}
      <p class="small muted">${esc(tr('يرى العامل مراكزه فقط في «أرضية المصنع»: يبدأ المرحلة ويوقفها ويبلغ الكمية من جهاز لوحي.'))}</p></div>` : ''}`;
  $('#mfxs', page).onsubmit = async e => { e.preventDefault(); if (!ed) return; const f = formData(e.target);
    try { await db.rpc('mfg_settings_set', { p_company: S.cid, p_doc: { raw_wh: f.raw_wh, fg_wh: f.fg_wh, scrap_acct: f.scrap_acct, eco_required: !!f.eco_required, cc_a: f.cc_a, cc_b: f.cc_b, cc_c: f.cc_c, cc_n: f.cc_n } }); toast(tr('تم الحفظ')); route(); } catch (er) { toast(er.message); } };
  $$('[data-mfwo]', page).forEach(b => b.onclick = () => { const w = wcs.find(x => x.id === b.dataset.mfwo), on = new Set(w.operators || []);
    const d = modal(tr('عمال المركز') + ' · ' + uN(w.name), `<div style="max-height:50vh;overflow:auto">${emps.map(e => `<label class="row small" style="gap:6px;margin:3px 0"><input type="checkbox" value="${e.id}" ${on.has(e.id) ? 'checked' : ''} style="width:auto"> <span class="num">${esc(e.emp_no || '')}</span> <span data-nt>${esc(e.full_name)}</span></label>`).join('')}</div>`, {
      onOk: async () => { await db.rpc('wc_operators_set', { p_wc: w.id, p_emps: $$('input[type=checkbox]:checked', d).map(x => x.value) }); toast(tr('تم الحفظ')); route(); } }); });
};

/* ---------- cycle counts by value class ---------- */
VIEWS['#/cyclecount'] = async (page, arg, q) => {
  if (!can('stock')) return mfxDeny(page);
  const ws = (await whList()).filter(w => w.active && !w.is_transit), wh = (q && q.get('w')) || (ws.find(w => w.is_default) || ws[0] || {}).id;
  if (!wh) { page.innerHTML = `<div class="note">${esc(tr('أضف مستودعا أولا.'))}</div>`; return; }
  const r = await db.rpc('cycle_count_due', { p_company: S.cid, p_wh: wh }), due = r.rows.filter(x => x.due), ac = r.accuracy || {};
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('الجرد الدوري حسب أهمية الصنف'))}</h1><div class="muted">${esc(tr('أصناف الفئة A تُعدّ أكثر من B وC. القائمة تبين آخر عدّ لكل صنف ومتى يستحق، ويُفتح جرد للمستحق وحده.'))}</div></div>
      <div class="row"><a class="btn" href="#/counts">${esc(tr('الجرد'))}</a><a class="btn" href="#/mfgset">${esc(tr('أيام كل فئة'))}</a><button class="btn" id="mfxx">${esc(tr('تصدير وطباعة'))}</button></div></div>
    <div class="card"><form class="row" id="mfxw" style="gap:8px;align-items:end">${field('المستودع', mfxWhSel(ws, wh, 'w'))}<button class="btn">${esc(tr('عرض'))}</button></form>
      <p class="small">${['A', 'B', 'C', 'N'].map(k => `<b>${k === 'N' ? esc(tr('بلا حركة')) : k}</b>: ${esc(tr('كل'))} ${esc(arCount(r.days[k], 'يوم'))}${ac[k] ? ` · ${esc(tr('دقة الجرد'))} <span class="num">${ac[k].pct}%</span> (<span class="num">${ac[k].lines}</span>)` : ''}`).join(' · ')}</p>
      ${r.open ? `<div class="note">${esc(tr('يوجد جرد مفتوح لهذا المستودع'))} <span class="num">${esc(r.open)}</span>: ${esc(tr('أنهه أولا.'))}</div>` : ''}</div>
    <div class="card" id="mfxt">${tbl([{ t: '', h: x => `<input type="checkbox" data-mfcc="${x.item}" ${x.due ? 'checked' : ''} aria-label="${esc(tr('اختيار'))}">` }, { t: 'الصنف', h: x => `<span class="num">${esc(x.code)}</span> <span data-nt>${esc(x.name)}</span>` },
      { t: 'الفئة', h: x => bdg(x.abc === 'N' ? 'بلا حركة' : x.abc, x.abc === 'A' ? 'bad' : x.abc === 'B' ? 'wait' : '') }, { t: 'الرصيد', r: 1, h: x => mfxQ(x.on_hand) }, { t: 'آخر عدّ', h: x => x.last ? fdate(x.last) : '—' },
      { t: 'يستحق', h: x => x.due ? bdg(x.last ? tr('متأخر') + ' ' + arCount(x.late, 'يوم') : 'لم يُعدّ بعد', 'wait') : fdate(x.next) }], r.rows, { empty: 'لا أصناف في المستودع' })}
      ${r.open ? '' : `<div class="row" style="gap:8px;margin-top:8px"><label class="row small" style="gap:6px"><input type="checkbox" id="mfxbl" style="width:auto"> ${esc(tr('جرد أعمى'))}</label><button class="btn pri" id="mfxo">${esc(tr('فتح جرد دوري للمحدد'))} (<span class="num">${due.length}</span>)</button></div>`}</div>`;
  $('#mfxw', page).onsubmit = e => { e.preventDefault(); location.hash = '#/cyclecount?w=' + formData(e.target).w; };
  $('#mfxx', page).onclick = () => exportMenu($('#mfxt', page), tr('الجرد الدوري'));
  const o = $('#mfxo', page); if (o) o.onclick = () => busy(o, async () => { const ids = $$('[data-mfcc]:checked', page).map(x => x.dataset.mfcc); if (!ids.length) return toast(tr('اختر الأصناف المستحق جردها'));
    try { const id = await db.rpc('cycle_count_open', { p_company: S.cid, p_wh: wh, p_items: ids, p_blind: $('#mfxbl', page).checked }); location.hash = '#/counts/' + id; } catch (e) { toast(e.message); } });
};

/* ---------- directed put-away ---------- */
VIEWS['#/putaway'] = async (page, arg, q) => {
  if (!can('stock')) return mfxDeny(page);
  const ws = (await whList()).filter(w => w.active && !w.is_transit), wh = (q && q.get('w')) || (ws.find(w => w.is_default) || ws[0] || {}).id, t = ['rules', 'bins'].includes(q && q.get('t')) ? q.get('t') : 'go';
  if (!wh) { page.innerHTML = `<div class="note">${esc(tr('أضف مستودعا أولا.'))}</div>`; return; }
  const head = `<div class="head"><div><h1>${esc(tr('الإيداع الموجّه'))}</h1><div class="muted">${esc(tr('ما في المستودع بلا موقع يقترح له النظام موقعا حسب قواعد الصنف أو فئته، ثم موقعا فيه الصنف، ثم موقعا فارغا بترتيب المسار، دون تجاوز سعة الموقع.'))}</div></div>
      <div class="row"><a class="btn" href="#/bins">${esc(tr('مواقع التخزين'))}</a><a class="btn" href="#/waves">${esc(tr('التجهيز بالدفعات'))}</a></div></div>
    <div class="card"><form class="row" id="mfxw" style="gap:8px;align-items:end">${field('المستودع', mfxWhSel(ws, wh, 'w'))}<button class="btn">${esc(tr('عرض'))}</button></form></div>
    <div class="tabs" role="tablist">${[['go', 'اقتراحات الإيداع'], ['rules', 'القواعد'], ['bins', 'المناطق والسعة']].map(([k, l]) => `<a href="#/putaway?w=${wh}&t=${k}" class="tab${k === t ? ' on' : ''}" role="tab" aria-selected="${k === t}">${esc(tr(l))}</a>`).join('')}</div>`;
  const wf = () => { $('#mfxw', page).onsubmit = e => { e.preventDefault(); location.hash = '#/putaway?t=' + t + '&w=' + formData(e.target).w; }; };
  if (t === 'go') {
    const rows = await db.rpc('putaway_suggest', { p_company: S.cid, p_wh: wh }), flat = [];
    rows.forEach(r => r.bins.forEach(b => flat.push({ r, b })));
    page.innerHTML = head + `<div class="card">${tbl([{ t: 'الصنف', h: r => `<span class="num">${esc(r.code)}</span> <span data-nt>${esc(r.name)}</span>` }, { t: 'بلا موقع', r: 1, h: r => mfxQ(r.unplaced) },
      { t: 'المقترح', h: r => r.bins.map(b => `<label class="row small" style="gap:6px"><input type="checkbox" checked data-mfpi="${r.item}" data-mfpb="${b.bin}" style="width:auto"> <b class="num">${esc(b.code)}</b> <input type="number" min="0" step="0.001" value="${+b.qty}" data-mfpq style="width:90px"> <span class="muted">${esc(tr(MFX_WHY[b.why] || ''))}</span></label>`).join('') || `<span class="muted">${esc(tr('لا موقع مناسب'))}</span>` },
      { t: 'يبقى بلا موقع', r: 1, h: r => +r.left ? `<span class="bad num">${qtyTxt(r.left)}</span>` : '—' }], rows, { empty: 'كل ما في المستودع في مواقعه' })}
      ${flat.length ? `<button class="btn pri" id="mfxpd" style="margin-top:8px">${esc(tr('تأكيد الإيداع المحدد'))}</button>` : ''}</div>`;
    wf(); const b = $('#mfxpd', page); if (b) b.onclick = () => busy(b, async () => { const ls = $$('[data-mfpi]:checked', page).map(x => ({ item: x.dataset.mfpi, bin: x.dataset.mfpb, qty: +$('[data-mfpq]', x.closest('label')).value || 0 })).filter(x => x.qty > 0);
      try { await db.rpc('putaway_do', { p_company: S.cid, p_wh: wh, p_lines: ls }); toast(tr('تم الإيداع')); route(); } catch (e) { toast(e.message); } });
    return;
  }
  const bins = await db.get('stock_bins', { warehouse_id: 'eq.' + wh, order: 'seq,code' });
  if (t === 'bins') {
    page.innerHTML = head + `<div class="card">${tbl([{ t: 'الموقع', h: b => `<b class="num">${esc(b.code)}</b> <span data-nt>${esc(b.name || '')}</span>${b.active ? '' : ' ' + bdg('موقوف')}` },
      { t: 'المنطقة', h: b => `<input data-mfz="${b.id}" value="${esc(b.zone || '')}" dir="ltr" maxlength="20" style="width:90px" aria-label="${esc(tr('المنطقة'))}">` },
      { t: 'السعة (وحدات)', h: b => `<input type="number" min="0" step="0.001" data-mfc="${b.id}" value="${b.max_qty == null ? '' : +b.max_qty}" style="width:100px" aria-label="${esc(tr('السعة'))}">` },
      { t: 'ترتيب المسار', h: b => `<input type="number" min="0" max="99999" data-mfs="${b.id}" value="${b.seq || 0}" style="width:80px" aria-label="${esc(tr('ترتيب المسار'))}">` }], bins, { empty: 'لا مواقع في المستودع: أضفها من «مواقع التخزين»' })}
      ${bins.length ? `<button class="btn pri" id="mfxbs" style="margin-top:8px">${esc(tr('حفظ'))}</button>` : ''}<p class="small muted">${esc(tr('السعة فارغة = بلا حد. ترتيب المسار يحدد ترتيب المرور على المواقع في الإيداع والتجهيز.'))}</p></div>`;
    wf(); const s = $('#mfxbs', page); if (s) s.onclick = () => busy(s, async () => { try { for (const b of bins) { const z = $(`[data-mfz="${b.id}"]`, page).value.trim(), c = $(`[data-mfc="${b.id}"]`, page).value, sq = $(`[data-mfs="${b.id}"]`, page).value;
      if (z !== (b.zone || '') || String(c) !== (b.max_qty == null ? '' : String(+b.max_qty)) || +sq !== +(b.seq || 0)) await db.rpc('bin_attr_set', { p_bin: b.id, p_doc: { zone: z, max_qty: c === '' ? '' : +c, seq: +sq || 0 } }); } toast(tr('تم الحفظ')); route(); } catch (e) { toast(e.message); } });
    return;
  }
  const [rules, its] = await Promise.all([db.get('putaway_rules', { warehouse_id: 'eq.' + wh, order: 'priority' }), mfxItems()]), im = {}; its.forEach(i => im[i.id] = i); const bn = {}; bins.forEach(b => bn[b.id] = b.code);
  const zones = [...new Set(bins.map(b => b.zone).filter(Boolean))], cats = [...new Set(its.map(i => i.category).filter(Boolean))];
  page.innerHTML = head + `<div class="card"><div class="row" style="justify-content:flex-end"><button class="btn pri" id="mfxrn">+ ${esc(tr('قاعدة'))}</button></div>${tbl([{ t: 'الأولوية', r: 1, h: x => `<span class="num">${x.priority}</span>` },
    { t: 'لـ', h: x => x.item_id ? `<span data-nt>${esc((im[x.item_id] || {}).name || '')}</span>` : `${esc(tr('فئة'))} <span data-nt>${esc(x.category)}</span>` }, { t: 'إلى', h: x => x.bin_id ? `${esc(tr('الموقع'))} <b class="num">${esc(bn[x.bin_id] || '')}</b>` : `${esc(tr('المنطقة'))} <b class="num">${esc(x.zone)}</b>` },
    { t: 'الحالة', h: x => x.active ? bdg('فعالة', 'ok') : bdg('موقوفة') }, { t: '', h: x => `<button type="button" class="btn sm" data-mfro="${x.id}" data-on="${x.active ? 0 : 1}">${esc(tr(x.active ? 'إيقاف' : 'تفعيل'))}</button>` }], rules, { empty: 'لا قواعد بعد' })}</div>`;
  wf();
  $('#mfxrn', page).onclick = () => modal(tr('قاعدة إيداع'), `<div class="fg">${field('الصنف', `<select name="item">${opt('', tr('— أو اختر فئة —'), '')}${its.map(i => opt(i.id, (i.code ? i.code + ' · ' : '') + uN(i.name), '')).join('')}</select>`, 'wide')}
      ${field('الفئة', `<select name="cat">${opt('', '—', '')}${cats.map(c => opt(c, c, '')).join('')}</select>`)}${field('إلى المنطقة', `<select name="zone">${opt('', '—', '')}${zones.map(z => opt(z, z, '')).join('')}</select>`)}
      ${field('أو إلى الموقع', `<select name="bin">${opt('', '—', '')}${bins.filter(b => b.active).map(b => opt(b.id, b.code, '')).join('')}</select>`)}${field('الأولوية (الأقل أولا)', inp('pri', 10, 'type="number" min="1" max="999"'))}</div>`, {
    onOk: async f => { await db.rpc('putaway_rule_save', { p_company: S.cid, p_doc: { warehouse: wh, item: f.item || null, category: f.item ? null : f.cat, zone: f.bin ? null : f.zone, bin: f.bin || null, priority: +f.pri || 10 } }); toast(tr('تم الحفظ')); route(); } });
  $$('[data-mfro]', page).forEach(b => b.onclick = () => busy(b, async () => { const x = rules.find(r => r.id === b.dataset.mfro);
    try { await db.rpc('putaway_rule_save', { p_company: S.cid, p_doc: { id: x.id, item: x.item_id, category: x.category, zone: x.zone, bin: x.bin_id, priority: x.priority, active: b.dataset.on === '1' } }); route(); } catch (e) { toast(e.message); } }));
};

/* ---------- wave picking ---------- */
VIEWS['#/waves'] = async (page, arg) => {
  if (!can('stock')) return mfxDeny(page);
  if (arg) return mfxWave(page, arg);
  const [wv, ws] = await Promise.all([db.get('pick_waves', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 200 }), whList()]), wm = {}; ws.forEach(w => wm[w.id] = w);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('التجهيز بالدفعات (الموجات)'))}</h1><div class="muted">${esc(tr('عدة أوامر بيع تُجهَّز في جولة واحدة: موقعا بعد موقع بترتيب المسار، ثم تُوزَّع الكميات على الأوامر.'))}</div></div>
      <div class="row"><a class="btn" href="#/picking">${esc(tr('قوائم التجهيز والتغليف'))}</a><button class="btn pri" id="mfxwn">+ ${esc(tr('موجة'))}</button></div></div>
    <div class="card">${tbl([{ t: 'الرقم', h: w => `<span class="num">${esc(w.no)}</span>` }, { t: 'المستودع', h: w => esc(whName(wm[w.warehouse_id])) }, { t: 'أنشأها', h: w => `<span data-nt>${esc(w.by_name || '')}</span> ${fdate(w.created_at)}` },
      { t: 'الحالة', h: w => mfxB(MFX_WV, w.status) }], wv, { empty: 'لا موجات بعد', onRow: true })}</div>`;
  bindRows(page, wv, w => location.hash = '#/waves/' + w.id);
  $('#mfxwn', page).onclick = async () => { const wa = ws.filter(w => w.active && !w.is_transit), emps = await db.get('employees', { company_id: 'eq.' + S.cid, end_date: 'is.null', select: 'id,full_name', order: 'full_name' }).catch(() => []);
    const d = modal(tr('موجة تجهيز'), `<div class="fg">${field('المستودع', mfxWhSel(wa, (wa.find(w => w.is_default) || wa[0] || {}).id, 'wh'))}${field('المجهِّز', `<select name="emp">${opt('', '—', '')}${emps.map(e => opt(e.id, uT(e.full_name), '')).join('')}</select>`)}</div><div id="mfxwc" class="small muted">…</div>`, {
      ok: 'إنشاء', onOk: async f => { const ids = $$('[data-mfwo]:checked', d).map(x => x.dataset.mfwo); if (!ids.length) throw new Error(tr('اختر أوامر البيع'));
        const id = await db.rpc('wave_create', { p_company: S.cid, p_wh: f.wh, p_orders: ids, p_assigned: f.emp || null }); location.hash = '#/waves/' + id; } });
    const load = async () => { const c = await db.rpc('wave_candidates', { p_company: S.cid, p_wh: $('[name=wh]', d).value }).catch(e => { toast(e.message); return []; });
      $('#mfxwc', d).innerHTML = c.length ? c.map(x => `<label class="row small" style="gap:6px;margin:3px 0"><input type="checkbox" data-mfwo="${x.order}" checked style="width:auto"> <b class="num">${esc(x.no)}</b> <span data-nt>${esc(x.customer || '')}</span> · ${esc(tr('بنود'))} <span class="num">${x.lines}</span></label>`).join('') : esc(tr('لا أوامر بيع مفتوحة بانتظار التجهيز في هذا المستودع')); };
    $('[name=wh]', d).onchange = load; load(); };
};
async function mfxWave(page, id) {
  const s = await db.rpc('wave_sheet', { p_wave: id }), w = s.wave, open = w.status === 'open';
  page.innerHTML = `<div class="head"><div><a href="#/waves" class="small back">${esc(tr('التجهيز بالدفعات (الموجات)'))}</a><h1>${esc(tr('موجة'))} <span class="num">${esc(w.no)}</span> ${mfxB(MFX_WV, w.status)}</h1>
      <div class="muted"><span data-nt>${esc(s.warehouse || '')}</span>${s.emp ? ` · ${esc(tr('المجهِّز'))} <span data-nt>${esc(s.emp)}</span>` : ''} · ${s.lists.map(l => `<a class="num" href="#/picking">${esc(l.no)}</a> (<span class="num">${esc(l.order || '')}</span>)`).join(' · ')}</div></div>
      <div class="row"><button class="btn" id="mfxwp">${esc(tr('طباعة ورقة الجولة'))}</button>${open ? `<button class="btn danger" id="mfxwx">${esc(tr('إلغاء الموجة'))}</button>` : ''}</div></div>
    <div class="card" id="mfxws">${tbl([{ t: 'الموقع', h: x => x.bin_code ? `<b class="num">${esc(x.bin_code)}</b>${x.zone ? ` <span class="small muted num">${esc(x.zone)}</span>` : ''}` : `<span class="muted">${esc(tr('بلا موقع'))}</span>` },
      { t: 'الصنف', h: x => `<span class="num">${esc(x.code)}</span> <span data-nt>${esc(x.name)}</span>` }, { t: 'المطلوب', r: 1, h: x => `<b class="num">${qtyTxt(x.qty)}</b> <span class="small muted">${esc(uN(x.unit) || '')}</span>` },
      { t: 'التوزيع على الأوامر', h: x => x.split.map(p => `<span class="num">${esc(p.order || p.pick)}</span>: <span class="num">${qtyTxt(p.qty)}</span>`).join(' · ') },
      { t: 'المجهَّز', r: 1, h: x => open ? `<input type="number" min="0" max="${+x.qty}" step="0.001" value="${+x.qty}" data-mfwi="${x.item}" data-mfwb="${x.bin || ''}" style="width:90px" aria-label="${esc(tr('المجهَّز'))}">` : mfxQ(x.picked) }], s.stops, { search: false, page: false })}
      ${open ? `<button class="btn pri" id="mfxwk" style="margin-top:8px">${esc(tr('تأكيد التجهيز'))}</button>` : ''}</div>`;
  $('#mfxwp', page).onclick = () => printBlock($('#mfxws', page), tr('موجة') + ' ' + w.no + ' · ' + (s.warehouse || ''));
  const k = $('#mfxwk', page); if (k) k.onclick = () => busy(k, async () => { try { await db.rpc('wave_confirm', { p_wave: id, p_lines: $$('[data-mfwi]', page).map(x => ({ item: x.dataset.mfwi, bin: x.dataset.mfwb || null, picked: +x.value || 0 })) }); toast(tr('تم')); route(); } catch (e) { toast(e.message); } });
  const x = $('#mfxwx', page); if (x) x.onclick = () => busy(x, async () => { try { await db.rpc('wave_cancel', { p_wave: id }); route(); } catch (e) { toast(e.message); } });
}

/* ---------- shop floor (tablet) ---------- */
const mfxSince = (iso, ps) => { const s = Math.max(0, Math.floor((Date.now() - new Date(iso).getTime()) / 1000) - (ps || 0)); return `${Math.floor(s / 3600)}:${String(Math.floor(s / 60) % 60).padStart(2, '0')}`; };
VIEWS['#/myfloor'] = async page => {
  const b = await db.rpc('floor_board', { p_company: S.cid });
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('أرضية المصنع'))}</h1><div class="muted">${esc(tr('ابدأ المرحلة عند البدء، وأوقفها مؤقتا عند التوقف، وأنهها بالكمية المنتجة.'))}</div></div><div class="row"><button class="btn" id="mfxfr">${esc(tr('تحديث'))}</button></div></div>
    ${b.centers.length ? b.centers.map(c => `<div class="card"><h2><span class="num">${esc(c.code)}</span> <span data-nt>${esc(c.name)}</span></h2>${c.orders.length ? c.orders.map(o => { const mine = o.running.find(r => r.mine);
      return `<div class="card" style="margin:8px 0;padding:12px"><div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:8px"><div><b class="num" style="font-size:1.1em">${esc(o.no)}</b> · <b data-nt>${esc(o.item)}</b> × <span class="num">${qtyTxt(o.qty)}</span> ${esc(uN(o.unit) || '')}
          <div class="small muted">${esc(tr('المرحلة'))} <span class="num">${o.seq}</span>: <span data-nt>${esc(o.step_name)}</span> · ${esc(tr('مخطط'))} <span class="num">${o.planned_min}</span> ${esc(tr('دقيقة'))} · ${esc(tr('فعلي'))} <span class="num">${+o.actual_min}</span> · ${esc(tr('أُبلغ'))} <span class="num">${qtyTxt(o.good)}</span>${+o.scrap ? ` / ${esc(tr('هالك'))} <span class="num">${qtyTxt(o.scrap)}</span>` : ''}</div>
          ${o.running.filter(r => !r.mine).map(r => `<div class="small">${bdg(r.status === 'paused' ? 'متوقف مؤقتا' : 'يعمل', r.status === 'paused' ? 'wait' : 'ok')} <span data-nt>${esc(r.emp || '')}</span></div>`).join('')}</div>
        <div class="row" style="gap:8px">${mine ? `<span class="num" style="font-size:1.3em">${mfxSince(mine.since, mine.paused_sec)}</span>${mine.status === 'running' ? `<button class="btn" style="min-height:52px;min-width:110px" data-mfpz="${mine.id}">${esc(tr('إيقاف مؤقت'))}</button>` : `<button class="btn" style="min-height:52px;min-width:110px" data-mfrs="${mine.id}">${esc(tr('استئناف'))}</button>`}<button class="btn pri" style="min-height:52px;min-width:110px" data-mfst="${mine.id}">${esc(tr('إنهاء وإبلاغ الكمية'))}</button>`
          : `<button class="btn pri" style="min-height:52px;min-width:140px" data-mfgo="${o.mo}" data-step="${o.step}">${esc(tr('بدء'))}</button>`}</div></div></div>`; }).join('') : `<p class="muted">${esc(tr('لا أوامر على هذا المركز الآن'))}</p>`}</div>`).join('')
    : `<div class="note">${esc(tr('لست مسجلا عاملا في أي مركز عمل. يضيفك أمين المخزن من «إعدادات التصنيع».'))}</div>`}`;
  $('#mfxfr', page).onclick = () => route();
  const go = (sel, fn) => $$(sel, page).forEach(x => x.onclick = () => busy(x, async () => { try { await fn(x); route(); } catch (e) { toast(e.message); } }));
  go('[data-mfgo]', x => db.rpc('floor_start', { p_mo: x.dataset.mfgo, p_step: x.dataset.step }));
  go('[data-mfpz]', x => db.rpc('floor_pause', { p_id: +x.dataset.mfpz, p_resume: false })); go('[data-mfrs]', x => db.rpc('floor_pause', { p_id: +x.dataset.mfrs, p_resume: true }));
  $$('[data-mfst]', page).forEach(x => x.onclick = () => modal(tr('إنهاء وإبلاغ الكمية'), `<div class="fg">${field('الكمية السليمة', inp('g', '', 'type="number" min="0" step="0.001" inputmode="decimal" required'))}${field('الهالك', inp('s', '', 'type="number" min="0" step="0.001" inputmode="decimal"'))}
      ${field('ملاحظة أو سبب الهالك', inp('n', '', 'maxlength="200"'), 'wide')}</div>`, { ok: 'إنهاء', onOk: async f => { const r = await db.rpc('floor_stop', { p_id: +x.dataset.mfst, p_good: +f.g || 0, p_scrap: +f.s || 0, p_note: f.n || null }); toast(tr('سُجّل') + ' · ' + uT(r.minutes) + ' ' + tr('دقيقة')); route(); } }));
};
