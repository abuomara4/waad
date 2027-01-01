'use strict';
// ZATCA reasons for a 0% line (XML Implementation Standard, VAT exemption reason codes): [code, Arabic label, English text sent to ZATCA]
const VATEX = [['VATEX-SA-32', 'تصدير سلع', 'Export of goods'], ['VATEX-SA-33', 'تصدير خدمات', 'Export of services'],
  ['VATEX-SA-34-1', 'النقل الدولي للسلع', 'The international transport of Goods'], ['VATEX-SA-34-2', 'النقل الدولي للركاب', 'International transport of passengers'],
  ['VATEX-SA-34-3', 'خدمات مرتبطة بنقل الركاب الدولي', 'Services directly connected and incidental to a Supply of international passenger transport'],
  ['VATEX-SA-34-4', 'توريد وسائل النقل المؤهلة', 'Supply of a qualifying means of transport'], ['VATEX-SA-34-5', 'خدمات مرتبطة بنقل السلع والركاب', 'Any services relating to Goods or passenger transportation'],
  ['VATEX-SA-35', 'الأدوية والمعدات الطبية', 'Medicines and medical equipment'], ['VATEX-SA-36', 'المعادن المؤهلة', 'Qualifying metals'],
  ['VATEX-SA-EDU', 'التعليم الخاص للمواطنين', 'Private education to citizen'], ['VATEX-SA-HEA', 'الرعاية الصحية الخاصة للمواطنين', 'Private healthcare to citizen'],
  ['VATEX-SA-MLTRY', 'توريد السلع العسكرية المؤهلة', 'Supply of qualified military goods'],
  ['VATEX-SA-29', 'خدمات مالية (معفاة)', 'Financial services mentioned in Article 29 of the VAT Regulations'], ['VATEX-SA-29-7', 'تأمين على الحياة (معفى)', 'Life insurance services mentioned in Article 29 of the VAT Regulations'],
  ['VATEX-SA-30', 'توريد عقار (معفى)', 'Real estate transactions mentioned in Article 30 of the VAT Regulations'],
  ['VATEX-SA-OOS', 'خارج نطاق الضريبة', 'Not subject to VAT']];   // 0283: category O, left out of the VAT return
/* ===== inventory: items, warehouses, transfers, stock counts, expiry, reorder ===== */
async function whList(force) { if (force || !cache.wh) cache.wh = await db.get('warehouses', Object.assign(C(), { order: 'is_default.desc,code' })); return cache.wh; }
const whName = w => w ? ((LANG === 'en' && w.name_en) || uN(w.name)) : '—';
/* a warehouse picker for documents — only shown when the company has more than one active warehouse */
async function whField(sel, label) {
  const ws = (await whList()).filter(w => w.active);
  if (ws.length < 2) return '';
  // 0341: with «كل فرع يبيع من مستودعه» the form starts on the user's branch warehouse
  const mine = !sel && (S.company || {}).branch_stock ? await db.rpc('my_wh', { p_company: S.cid }).catch(() => null) : null;
  return field(label || 'المستودع', `<select name="warehouse">${ws.map(w => opt(w.id, whName(w) + (w.is_default ? ' ★' : ''), sel || (ws.find(x => x.id === mine) || ws.find(x => x.is_default) || ws[0]).id)).join('')}</select>`);
}
async function whMap() { const m = {}; (await whList()).forEach(w => m[w.id] = w); return m; }
async function stockLevels() { const rows = can('stock') || can('sales') || can('purch') ? await db.rpc('stock_levels', { p_company: S.cid }) : []; const m = {};
  rows.forEach(r => { const x = m[r.item_id] || (m[r.item_id] = { qty: 0, value: 0, by: {} }); x.qty += n0(r.qty); x.value += n0(r.value); x.by[r.warehouse_id] = n0(r.qty); }); return m; }

/* ----- items ----- */
// every item at once, as before 0308 (the public demo, which has no paged list recorded)
async function itemsAll() { const [rows, st] = await Promise.all([db.get('items', Object.assign(C(), { order: 'code' })), stockLevels()]);
  rows.forEach(i => { const x = st[i.id]; if (x) { i._by = x.by; i._val = x.value; } }); return { total: rows.length, off: 0, lim: rows.length || 1, cats: [...new Set(rows.map(i => i.category).filter(Boolean))], rows }; }
const IT_FLAGS = [['', 'كل الأصناف'], ['stock', 'مخزنية'], ['service', 'خدمات'], ['low', 'وصلت حد إعادة الطلب'], ['zero', 'بلا رصيد'], ['held', 'محجوز منها للجودة'], ['inactive', 'موقوفة']];
VIEWS['#/items'] = async (page, arg, q) => {
  const cur = { q: (q && q.get('q')) || '', f: (q && q.get('f')) || '', o: +((q && q.get('o')) || 0) };   // 0308: the server searches and sends fifty at a time
  const [pc, pg, wm, ro, rs, iu] = await Promise.all([can('items') ? db.rpc('my_price_can', { p_company: S.cid }).catch(() => null) : null, db.rpc('items_page', { p_company: S.cid, p_q: cur.q || null, p_flag: cur.f || null, p_off: cur.o, p_lim: 50 }).then(r => r && r.rows ? r : itemsAll(), () => itemsAll()), whMap(),   // itemsAll: the public demo has only its recorded lists
    can('stock') || can('purch') ? db.rpc('reorder_list', { p_company: S.cid }).catch(() => []) : [],
    typeof stockReservedMap === 'function' ? stockReservedMap() : {}, can('stock') ? db.rpc('stock_invoiced_undelivered', { p_company: S.cid }).catch(() => []) : []]);
  const items = pg.rows, st = {}; items.forEach(i => { if (i._by) { const q8 = Object.values(i._by).reduce((a, x) => a + n0(x), 0); if (Object.keys(i._by).length) st[i.id] = { qty: q8, value: n0(i._val), by: i._by }; } });
  if (typeof learnNames === 'function' && BILINGUAL.items) learnNames(items, BILINGUAL.items);
  // on the shelf: the book less what left on a delivery note not yet invoiced, plus what was invoiced but not yet delivered (0256)
  const shelf = {}; (iu || []).forEach(r => { shelf[r.item_id] = n0(r.qty); });
  const onShelf = i => n0((st[i.id] || {}).qty) - n0((rs[i.id] || {}).out) + n0(shelf[i.id]);
  const multi = Object.values(wm).filter(w => w.active).length > 1, low = new Set((ro || []).map(r => r.item_id));
  page.innerHTML = `<div class="head"><div><h1>الأصناف والمخزون</h1></div><div class="row"><a class="btn" href="#/labels">${esc(tr('طباعة ملصقات'))}</a>${can('items') ? `<a class="btn" href="#/variants" id="ivar">${esc(tr('إنشاء متغيرات'))}</a>` : ''}${can('stockadj') ? '<button class="btn" id="adj">تسوية مخزون</button>' : ''}${can('items') ? '<button class="btn" id="iim">استيراد من Excel</button><button class="btn pri" id="ni">صنف جديد</button>' : ''}</div></div>
    ${ro.length ? `<div class="note">${esc(tr('أصناف وصلت حد إعادة الطلب'))}: <b class="num">${ro.length}</b> · <a href="#/reorder">${esc(tr('إعادة الطلب'))}</a></div>` : ''}
    ${pgBar(pg, { q: cur.q, f: cur.f, ph: 'بحث بالرمز أو الاسم أو الباركود أو التصنيف', flags: can('stock') ? IT_FLAGS : IT_FLAGS.filter(x => ['', 'stock', 'service', 'inactive'].includes(x[0])) })}
    ${tbl([{ t: 'الرمز', k: 'code' }, { t: 'الصنف', h: i => escN(i.name, i.name_en) + (i.track_expiry ? ` <span class="badge">${esc(tr('صلاحية'))}</span>` : '') + (i.active === false ? ` <span class="badge">${esc(tr('موقوف'))}</span>` : '') + (i.category || i.barcode ? `<div class="small muted">${esc([i.category, i.barcode].filter(Boolean).join(' · '))}</div>` : '') }, { t: 'النوع', h: i => i.type === 'stock' ? 'مخزني' : 'خدمة' }, { t: 'سعر البيع', r: 1, h: i => money(i.sale_price) + (n0(i.vat_rate) === 0 ? ` <span class="small muted">${esc(tr('ضريبة 0%'))}</span>` : '') },
      ...(can('stock') ? [{ t: 'الكمية', r: 1, h: i => i.type !== 'stock' ? '—' : `<span class="num">${qtyTxt((st[i.id] || {}).qty)}</span>${low.has(i.id) ? ' <span class="badge wait">إعادة طلب</span>' : ''}`
        + (n0(i._held) ? `<div class="small"><a href="#/holds" class="badge wait">${esc(tr('محجوز للجودة'))} <span class="num">${qtyTxt(i._held)}</span></a></div>` : '')
        + (rs[i.id] ? `<div class="small muted">${esc(tr('محجوز'))} <span class="num">${qtyTxt(rs[i.id].reserved)}</span> · ${esc(tr('المتاح'))} <b class="num ${n0((st[i.id] || {}).qty) - rs[i.id].reserved - rs[i.id].out < 0 ? 'bad' : ''}">${qtyTxt(n0((st[i.id] || {}).qty) - rs[i.id].reserved - rs[i.id].out)}</b></div>` : '')
        + (i.type === 'stock' && Math.abs(onShelf(i) - n0((st[i.id] || {}).qty)) > 1e-9 ? `<div class="small muted">${esc(tr('في المستودع فعليا'))} <b class="num">${qtyTxt(onShelf(i))}</b>${shelf[i.id] ? ` · ${esc(tr('مفوتر بانتظار التسليم'))} <span class="num">${qtyTxt(shelf[i.id])}</span>` : ''}${n0((rs[i.id] || {}).out) ? ` · ${esc(tr('مسلّم بانتظار الفوترة'))} <span class="num">${qtyTxt(rs[i.id].out)}</span>` : ''}</div>` : '')
        + (multi && st[i.id] ? `<div class="small muted whlist" dir="rtl">${Object.entries(st[i.id].by).map(([w, q]) => '<span class="whq">' + esc(whName(wm[w])) + ': <span class="num">' + qtyTxt(q) + '</span></span>').join('')}</div>` : '') },
        { t: 'إجمالي تكلفة المخزون', r: 1, h: i => i.type === 'stock' && st[i.id] ? money(st[i.id].value) : '—' }] : [])],
      items, { empty: cur.q || cur.f ? 'لا توجد أصناف بهذا البحث' : 'لا توجد أصناف', onRow: can('items') })}`;
  pgBind(page, '#/items', cur);
  // 0368: the list price and the VAT rate are what a discount is measured against: who sells and does not approve discounts sees them, no more
  const locked = it => !!it && n0(it.sale_price) !== 0 && pc === false;
  const form = it => modal(it ? 'تعديل صنف' : 'صنف جديد', `<div class="fg">${field('الرمز', inp('code', it ? it.code : 'IT-' + String(pg.total + 1).padStart(3, '0'), 'dir="ltr"'))}${field('الاسم', inp('name', it && it.name))}${enF('name_en', it && it.name_en)}
      ${field('النوع', `<select name="type" ${it ? 'disabled' : ''}>${opt('stock', 'مخزني', it && it.type)}${opt('service', 'خدمة', it && it.type)}</select>`)}${field('الوحدة', inp('unit', it && it.unit))}${field('التصنيف', inp('category', it && it.category, 'list="icats"') + `<datalist id="icats">${pg.cats.map(c => `<option value="${esc(c)}">`).join('')}</datalist>`)}${field('الباركود', inp('barcode', it && it.barcode, 'dir="ltr" maxlength="32"'))}${field('رقم الصنف في الميزان (PLU)', inp('plu', it && it.plu, 'dir="ltr" maxlength="8" inputmode="numeric" pattern="[0-9]*" placeholder="—"'))}
      ${field('سعر البيع', inp('sale_price', it ? it.sale_price : '', 'type="number" step="any" min="0"' + (locked(it) ? ' readonly' : '')) + (locked(it) ? `<div class="small muted" data-plock>${esc(tr('السعر ونسبة الضريبة يغيّرهما من لديه صلاحية «تعديل أسعار البيع»'))}</div>` : ''))}${field('الضمان الإضافي من المنشأة (شهرا)', inp('warranty_months', it ? it.warranty_months : '', 'type="number" min="1" max="120" placeholder="—"'))}${field('سعر الشراء الافتراضي', inp('purchase_price', it && it.purchase_price, 'type="number" step="0.01" min="0"'))}
      ${field('ضريبة القيمة المضافة', `<select name="vat_rate" ${locked(it) ? 'disabled' : ''}>${opt(15, '15%', it ? +it.vat_rate : sVat(15))}${opt(0, tr('0% (صفرية أو معفاة)'), it ? +it.vat_rate : 15)}</select>`)}
      ${field('سبب الصفر أو الإعفاء (زاتكا)', `<select name="vat_exempt_code"><option value="">—</option>${VATEX.map(([c, l]) => opt(c, c.replace('VATEX-SA-', '') + ' · ' + tr(l), it && it.vat_exempt_code)).join('')}</select>`, 'vatex')}${it ? field('الحالة', `<label class="row" style="gap:6px"><input type="checkbox" name="active" ${it.active !== false ? 'checked' : ''}> ${esc(tr('نشط، يظهر في الفواتير والأوامر الجديدة'))}</label>`) : ''}
      ${field('حد إعادة الطلب', inp('reorder_level', it ? it.reorder_level : 0, 'type="number" min="0" step="0.001"'))}${field('كمية إعادة الطلب', inp('reorder_qty', it ? it.reorder_qty : 0, 'type="number" min="0" step="0.001"'))}
      ${field('تتبع الصلاحية', `<select name="track_expiry">${opt('false', tr('لا'), String(!!(it && it.track_expiry)))}${opt('true', tr('نعم، دفعات وتواريخ انتهاء'), String(!!(it && it.track_expiry)))}</select>`)}
      ${field('مدة الصلاحية بالأيام (لما تنتجه)', inp('shelf_days', it ? it.shelf_days : '', 'type="number" min="1" max="7300" placeholder="—"'))}${field('ينتظر فحص الجودة', `<select name="qc_hold">${opt('false', tr('لا'), String(!!(it && it.qc_hold)))}${opt('true', tr('نعم، يُحجز عند وصوله حتى يُفحص'), String(!!(it && it.qc_hold)))}</select>`)}
      ${field('وزن الوحدة بالكيلو (اختياري)', inp('weight_kg', it && it.weight_kg != null ? +it.weight_kg : '', 'type="number" min="0" step="0.0001" placeholder="—"'))}${field('حجم الوحدة بالمتر المكعب (اختياري)', inp('volume_m3', it && it.volume_m3 != null ? +it.volume_m3 : '', 'type="number" min="0" step="0.000001" placeholder="—"'))}
      ${field('الأرقام التسلسلية', `<select name="track_serial" ${it && st[it.id] ? 'disabled' : ''}>${opt('false', tr('لا'), String(!!(it && it.track_serial)))}${opt('true', tr('نعم، رقم لكل قطعة'), String(!!(it && it.track_serial)))}</select>`)}${field('منتج مجمّع', `<select name="kit_auto">${opt('false', tr('لا'), String(!!(it && it.kit_auto)))}${opt('true', tr('نعم، يُجمّع من مكوناته عند البيع'), String(!!(it && it.kit_auto)))}</select>`)}${field('يظهر في المتجر الإلكتروني', `<select name="shop">${opt('false', tr('لا'), String(!!(it && it.shop)))}${opt('true', tr('نعم'), String(!!(it && it.shop)))}</select>`)}${field('وصف المتجر', inp('shop_desc', it ? it.shop_desc || '' : '', 'maxlength="500"'), 'wide')}${typeof cfFields === 'function' ? cfFields('item', it && it.custom) : ''}
      ${it && it.type === 'stock' && typeof COST_M !== 'undefined' ? `<p class="small muted wide" style="margin:0">${esc(tr('طريقة التكلفة'))}: <b>${esc(tr(COST_M[it.cost_method]))}</b>${it.cost_method === 'std' ? ' ' + money(it.std_cost) : ''}${has('owner', 'admin', 'finance') ? ` · <a href="#/stockset">${esc(tr('تغييرها'))}</a>` : ''}</p>` : ''}
      ${it ? `<p class="wide" style="margin:0"><button type="button" class="btn sm" id="icp">${esc(tr('بيانات المستهلك'))}</button> <span class="small muted">${esc(tr('بلد المنشأ والعلامة واستثناء حق الفسخ'))}</span></p>` : ''}${it ? `<div class="wide"><label>${esc(tr('وحدات أخرى'))}</label><div id="iul" class="small muted">${esc(tr('جارٍ التحميل…'))}</div>
        <div class="row" style="gap:6px;margin-top:6px"><input id="iun" placeholder="${esc(tr('الوحدة، مثل كرتون'))}" style="max-width:150px"><input id="iuf" type="number" min="0.0001" step="0.0001" placeholder="${esc(tr('كم') + ' ' + (uN(it.unit) || tr('وحدة')))}" style="max-width:120px"><input id="iub" dir="ltr" placeholder="${esc(tr('باركود (اختياري)'))}" style="max-width:170px"><button type="button" class="btn sm" id="iua">${esc(tr('إضافة'))}</button></div><div id="iuerr"></div></div>` : ''}</div>
      <p class="muted small">${esc(tr('عند تتبع الصلاحية يُطلب تاريخ الانتهاء عند الاستلام، ويُصرف الأقرب انتهاء أولا.'))}</p>`, {
    onOk: async f => { if (!f.code || f.name.length < 2) throw new Error('أدخل الرمز والاسم');
      const row = { shop: f.shop === 'true', shop_desc: (f.shop_desc || '').trim() || null, kit_auto: f.kit_auto === 'true', code: f.code, name: f.name, name_en: blank((f.name_en || '').trim()), unit: blank(f.unit), sale_price: +f.sale_price || 0, reorder_level: +f.reorder_level || 0, reorder_qty: +f.reorder_qty || 0, warranty_months: f.warranty_months ? +f.warranty_months : null, track_expiry: f.track_expiry === 'true', shelf_days: f.shelf_days ? +f.shelf_days : null, weight_kg: f.weight_kg === '' ? null : +f.weight_kg, volume_m3: f.volume_m3 === '' ? null : +f.volume_m3, qc_hold: f.qc_hold === 'true',
        category: blank(f.category), barcode: blank(f.barcode), plu: pluClean(f.plu), purchase_price: f.purchase_price === '' ? null : +f.purchase_price, vat_rate: +f.vat_rate,
        vat_exempt_code: +f.vat_rate === 0 ? blank(f.vat_exempt_code) : null, vat_exempt_reason: +f.vat_rate === 0 && f.vat_exempt_code ? (VATEX.find(x => x[0] === f.vat_exempt_code) || [])[2] || null : null };
      if (locked(it)) { row.vat_rate = +it.vat_rate; ['sale_price', 'vat_exempt_code', 'vat_exempt_reason'].forEach(k => { row[k] = it[k]; }); }
      if (row.vat_rate === 0 && !row.vat_exempt_code && S.zatcaOn) throw new Error('اختر سبب الصفر أو الإعفاء، فاتورة زاتكا تطلبه');
      if (f.track_serial !== undefined) row.track_serial = f.track_serial === 'true';
      if (it) row.active = !!f.active;
      if (typeof cfCollect === 'function' && cfDefs('item').length) row.custom = cfCollect(f, 'item', it && it.custom);
      if (it) await db.upd('items', { id: 'eq.' + it.id }, row); else await db.ins('items', Object.assign(row, { company_id: S.cid, type: f.type })); toast('تم الحفظ'); route(); }
  });
  const form0 = form, formU = it => { const d = form0(it); if (it) itemUnits(it, d);
    const vr = d.querySelector('[name=vat_rate]'), vx = d.querySelector('[name=vat_exempt_code]'), show = () => { vx.closest('div').style.display = vr.value === '0' ? '' : 'none'; };
    vr.addEventListener('change', show); show(); return d; };
  if ($('#ni', page)) $('#ni', page).onclick = () => formU(null);
  if ($('#iim', page)) $('#iim', page).onclick = itemImport;
  if (can('items')) bindRows(page, items, formU);
  if ($('#adj', page)) $('#adj', page).onclick = async () => { const wf = await whField();
    modal('تسوية مخزون', `<div class="fg">${field('الصنف', pg.total <= pg.lim && !cur.q && !cur.f ? `<select name="item">${items.filter(i => i.type === 'stock').map(i => opt(i.id, i.code + ' · ' + uN(i.name))).join('')}</select>` : itemPick('item', { src: 'stock' }), 'wide')}${wf}${field('الكمية (+ زيادة / − عجز)', inp('qty', '', 'type="number" step="0.001"'))}${field('تكلفة الوحدة (للزيادة)', inp('cost', '', 'type="number" step="0.01" min="0"'))}${field('تاريخ الصلاحية (للزيادة في صنف بصلاحية)', '<input type="date" name="exp">')}${field('التاريخ', `<input type="date" name="d" value="${today()}">`)}${field('السبب', inp('reason'), 'wide')}
      <label class="row small wide" style="gap:6px;align-items:flex-start"><input type="checkbox" name="opening" style="width:auto;margin-top:4px"> <span>${esc(tr('رصيد افتتاحي (أول إدخال لكمية موجودة عندك)، يُسجَّل في الأرصدة الافتتاحية، ولا يُحسب ربحا أو خسارة'))}</span></label></div>`, {
      onOk: async f => { if (!f.item) throw new Error(tr('اختر الصنف من القائمة')); await db.rpc('stock_adjust', { p_company: S.cid, p_item: f.item, p_date: f.d, p_qty: +f.qty, p_unit_cost: f.cost === '' ? null : +f.cost, p_reason: f.reason, p_warehouse: blank(f.warehouse), p_expiry: blank(f.exp), p_opening: !!f.opening }); toast('سُجلت التسوية'); route(); } }); };
};

async function itemUnits(it, d) {
  const draw = async () => {
    const us = await db.get('item_units', { item_id: 'eq.' + it.id, order: 'factor' }).catch(() => []);
    $('#iul', d).innerHTML = us.length ? us.map(u => `<div class="row" style="gap:8px"><b>${esc(uN(u.name))}</b> = <span class="num">${+u.factor}</span> ${esc(uN(it.unit) || '')}${u.barcode ? ` · <span class="num" dir="ltr">${esc(u.barcode)}</span>` : ''}<button type="button" class="btn sm" data-ud="${u.id}" aria-label="${esc(tr('حذف'))}">×</button></div>`).join('') : esc(tr('لا توجد وحدات أخرى'));
    $$('[data-ud]', d).forEach(b => b.onclick = async () => { try { await db.del('item_units', { id: 'eq.' + b.dataset.ud }); draw(); } catch (er) { showErr($('#iuerr', d), er); } });
  };
  if ($('#icp', d)) $('#icp', d).onclick = () => cpItemDlg(it).catch(e => toast(e.message));   // 0360
  $('#iua', d).onclick = async () => { const n = $('#iun', d).value.trim(), f = +$('#iuf', d).value;
    try { if (!n || !(f > 0) || f === 1) throw new Error('اكتب اسم الوحدة وكم تساوي من الوحدة الأساسية (غير 1)');
      await db.ins('item_units', { company_id: S.cid, item_id: it.id, name: n, factor: f, barcode: blank($('#iub', d).value.trim()) });
      $('#iun', d).value = ''; $('#iuf', d).value = ''; $('#iub', d).value = ''; $('#iuerr', d).innerHTML = ''; draw(); } catch (er) { showErr($('#iuerr', d), er); } };
  draw();
}
const ITEM_COLS = [['code', 'رمز الصنف', 'code|item code|sku|item no|product code|الرمز|رمز|كود الصنف|رقم الصنف', true], ['name', 'اسم الصنف', 'name|item|item name|product|product name|description|الاسم|الصنف|اسم المنتج'], ['name_en', 'الاسم بالإنجليزية', 'name_en|english name'],
  ['type', 'النوع (مخزني / خدمة)', 'type|النوع'], ['unit', 'الوحدة', 'unit|الوحدة'], ['category', 'التصنيف', 'category|التصنيف|الفئة'], ['barcode', 'الباركود', 'barcode|الباركود|ean'],
  ['sale_price', 'سعر البيع', 'sale price|price|سعر البيع'], ['purchase_price', 'سعر الشراء', 'purchase price|cost|سعر الشراء'], ['vat_rate', 'نسبة الضريبة (0 أو 15)', 'vat|vat rate|الضريبة|نسبة الضريبة'],
  ['reorder_level', 'حد إعادة الطلب', 'reorder level|حد إعادة الطلب']];
function itemImport() {
  const d = modal(tr('استيراد الأصناف من Excel'), `<ol class="small" style="padding-inline-start:18px;margin-top:0"><li>${esc(tr('ارفع ملفك كما هو من نظامك الحالي أو من القالب: يتعرف وعد على الأعمدة وتعدّل المطابقة قبل الاستيراد. الرمز مطلوب، والاسم مطلوب للصنف الجديد.'))}</li>
    <li>${esc(tr('الرمز الموجود تُحدَّث بياناته من الخانات المعبأة فقط، والجديد يُضاف. نوع الصنف لا يتغير بعد إنشائه.'))}</li><li>${esc(tr('الكميات الافتتاحية تُدخل من «الأرصدة الافتتاحية».'))}</li><li>${esc(tr('الملف بصيغة xlsx أو CSV، حتى 3000 سطر. إذا كان في أي سطر خطأ لا يُستورد شيء.'))}</li></ol>
    <div class="row"><button type="button" class="btn" id="itpl">${esc(tr('تنزيل القالب'))}</button><label class="btn pri" style="margin:0;color:var(--prim-ink)">${esc(tr('اختيار الملف'))}<input type="file" id="iimf" accept=".xlsx,.csv,text/csv" hidden></label></div><div id="iimp"></div>`, { wide: true });
  $('#itpl', d).onclick = () => { const a = document.createElement('a'); a.href = URL.createObjectURL(templateXlsx([ITEM_COLS.map(c => tr(c[1]) + (c[3] ? ' *' : ''))])); a.download = 'waad-items.xlsx'; a.click(); };
  $('#iimf', d).onchange = async ev => {
    const file = ev.target.files[0]; if (!file) return; const box0 = $('#iimp', d);
    try { const raw = await readRawFile(file); colMapStep(box0, ITEM_COLS, raw, 'items', (hi, idx, box) => { try { itemPreview(raw, hi, idx, box); } catch (er) { showErr(box, er); } }); } catch (er) { showErr(box0, er); }
    ev.target.value = '';
  };
  function itemPreview(raw, hi, idx, box) {
      const body = raw.slice(hi + 1).map((r, i) => ({ r, no: hi + i + 2 })).filter(x => x.r && x.r.some(v => String(v == null ? '' : v).trim()));
      if (!body.length) throw new Error('لا توجد صفوف تحت العناوين');
      if (body.length > 3000) throw new Error('الحد الأقصى 3000 سطر في الملف الواحد');
      const seen = {}, rows = body.map(({ r, no }) => { const x = { _row: no }, errs = [];
        ITEM_COLS.forEach(([k]) => { if (idx[k] != null) { const v = arDigits(String(r[idx[k]] == null ? '' : r[idx[k]]).trim()); if (v) x[k] = ['sale_price', 'purchase_price', 'reorder_level'].includes(k) ? NUMX.cell(v) : v; } });
        if (!x.code) errs.push(tr('رمز الصنف مطلوب')); else if (seen[x.code]) errs.push(tr('الرمز مكرر في الملف')); seen[x.code] = 1;
        ['sale_price', 'purchase_price', 'reorder_level'].forEach(k => { if (x[k] && !(+x[k] >= 0)) errs.push(tr('الأسعار والكميات أرقام فقط')); });
        if (x.vat_rate && !['0', '15'].includes(x.vat_rate.replace('%', ''))) errs.push(tr('نسبة الضريبة 0 أو 15'));
        return { x, errs }; });
      const bad = rows.filter(i => i.errs.length);
      box.innerHTML = `<div class="${bad.length ? 'err' : 'note'}">${rows.length} ${esc(tr('سطر في الملف'))}${bad.length ? ` · ${bad.length} ${esc(tr('سطر به أخطاء، صحّحها في الملف ثم ارفعه مجددا'))}` : ' · ' + esc(tr('جاهز للاستيراد'))}</div>
        ${tbl([{ t: 'السطر', h: i => i.x._row }, { t: 'الرمز', h: i => `<span class="num">${esc(i.x.code || '')}</span>` }, { t: 'الاسم', h: i => esc(uN(i.x.name) || '') }, { t: 'سعر البيع', r: 1, h: i => esc(i.x.sale_price || '') },
          { t: 'الملاحظات', h: i => i.errs.length ? `<span class="bad">${esc(i.errs.join('، '))}</span>` : '<span class="ok">✓</span>' }], (bad.length ? bad : rows).slice(0, 300))}
        ${bad.length ? '' : `<div class="row" style="margin-top:12px"><button type="button" class="btn pri" id="igo">${esc(tr('استيراد'))} ${rows.length} ${esc(tr('سطر'))}</button></div><div id="iier"></div>`}`;
      if ($('#igo', d)) $('#igo', d).onclick = async () => { try { await busy($('#igo', d), async () => {
        const res = await db.rpc('import_items', { p_company: S.cid, p_rows: rows.map(i => i.x) }); d.close(); cache.items = null;
        toast(tr('أُضيف') + ' ' + res.added + ' · ' + tr('حُدّث') + ' ' + res.updated); route(); }); } catch (er) { showErr($('#iier', d), er); } };
  }
}

/* ----- warehouses ----- */
VIEWS['#/warehouses'] = async page => {
  const [ws, st] = await Promise.all([whList(true), stockLevels()]);
  const tot = {}; Object.values(st).forEach(x => Object.entries(x.by).forEach(([w, q]) => { const t = tot[w] || (tot[w] = { n: 0, q: 0 }); if (q > 0) t.n++; t.q += q; }));
  page.innerHTML = `<div class="head"><div><h1>المستودعات</h1><div class="muted small">لكل مستودع رصيده، وطريقة التكلفة من إعدادات المخزون</div></div>${can('items') ? '<button class="btn pri" id="nw">مستودع جديد</button>' : ''}</div>
    ${tbl([{ t: 'الرمز', h: w => `<span class="num">${esc(w.code)}</span>` }, { t: 'المستودع', h: w => esc(whName(w)) + (w.is_transit ? ` <span class="badge info">${esc(tr('للتحويلات'))}</span>` : '') + (w.is_default ? ` <span class="badge ok">${esc(tr('افتراضي'))}</span>` : '') + (w.active || w.is_transit ? '' : ` <span class="badge">${esc(tr('موقوف'))}</span>`) },
      { t: 'أصناف فيها رصيد', r: 1, h: w => (tot[w.id] || {}).n || 0 }, { t: '', h: w => can('items') && !w.is_default && w.active ? `<button class="btn sm" data-def="${w.id}">${esc(tr('اجعله الافتراضي'))}</button>` : '' }], ws, { onRow: can('items') })}`;
  const form = w => modal(w ? 'تعديل مستودع' : 'مستودع جديد', `<div class="fg">${field('الرمز (حروف إنجليزية وأرقام)', inp('code', w ? w.code : '', 'dir="ltr" maxlength="12" required'))}${field('الاسم', inp('name', w && w.name, 'required'))}${enF('name_en', w && w.name_en)}
      ${w ? field('الحالة', `<select name="active">${opt('true', tr('نشط'), String(w.active))}${opt('false', tr('موقوف'), String(w.active))}</select>`) : ''}</div>`, {
    onOk: async f => { await db.rpc('warehouse_save', { p_company: S.cid, p_doc: { id: w ? w.id : null, code: f.code, name: f.name, name_en: blank(f.name_en), active: w ? f.active === 'true' : true } }); cache.wh = null; toast('تم الحفظ'); route(); } });
  if ($('#nw', page)) $('#nw', page).onclick = () => form(null);
  if (can('items')) bindRows(page, ws, w => { if (!w.is_transit) form(w); });
  $$('[data-def]', page).forEach(b => b.onclick = async e => { e.stopPropagation(); const w = ws.find(x => x.id === b.dataset.def); if (!await confirmBox(tr('المستودع الافتراضي'), tr('يصبح هذا المستودع هو الافتراضي لكل المنشأة: تُصرف منه الفواتير الجديدة ويُستلم فيه ما لم يُختر غيره.') + ' (' + whName(w) + ')', 'اجعله الافتراضي')) return; await db.rpc('warehouse_set_default', { p_company: S.cid, p_id: b.dataset.def }); cache.wh = null; toast('تم الحفظ'); route(); });
};

/* ----- transfers ----- */
VIEWS['#/transfers'] = async (page, arg, q) => {
  if (arg === 'new') return trForm(page);
  if (arg) return trView(page, arg);
  const tf = q && q.get('f') === 'transit', [rows, wm] = await Promise.all([db.get('stock_transfers', Object.assign(C(), { order: 'date.desc,no.desc' }, tf ? { status: 'eq.transit' } : {})), whMap()]), real = Object.values(wm).filter(w => !w.is_transit).length, lostT = new Set((await db.get('stock_transfer_acts', Object.assign(C(), { action: 'eq.lost', select: 'transfer_id' })).catch(() => [])).map(x => x.transfer_id));   // 0374: written off, not «received»
  page.innerHTML = `<div class="head"><div><h1>تحويلات المخزون</h1><div class="muted small">نقل كميات بين المستودعات بالتكلفة نفسها، مع دفعاتها وتواريخ صلاحيتها</div></div><div class="row"><a class="btn" href="#/transfers${tf ? '' : '?f=transit'}">${esc(tr(tf ? 'كل التحويلات' : 'في الطريق'))}</a>${can('stock') && real > 1 ? '<a class="btn pri" href="#/transfers/new">تحويل جديد</a>' : ''}</div></div>
    ${real < 2 ? `<div class="note">${esc(tr('أضف مستودعا ثانيا لتحويل الكميات بينهما.'))} <a href="#/warehouses">${esc(tr('المستودعات'))}</a></div>` : ''}
    ${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.no)}</span>` }, { t: 'التاريخ', h: r => fdate(r.date) }, { t: 'من', h: r => esc(whName(wm[r.from_wh])) }, { t: 'إلى', h: r => esc(whName(wm[r.to_wh])) }, { t: 'الحالة', h: r => (lostT.has(r.id) ? bdg('أُغلق بنقص', 'bad') : stB(TRF_ST, r.status)) + (r.status === 'transit' && r.expected_on ? `<div class="small ${r.expected_on < today() ? 'bad' : 'muted'}">${esc(tr('متوقع'))} ${fdate(r.expected_on)}</div>` : '') }, { t: 'ملاحظات', h: r => esc(uN(r.note) || '') }],
      rows, { empty: tf ? 'لا يوجد شيء في الطريق' : 'لا توجد تحويلات', onRow: true })}`;
  bindRows(page, rows, r => location.hash = '#/transfers/' + r.id);
};
async function trForm(page) {
  if (!can('stock')) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const [ws, items, st, ss, units] = await Promise.all([whList(), db.get('items', Object.assign(C(), { type: 'eq.stock', order: 'code' })), stockLevels(), supSet(), db.get('item_units', Object.assign(C(), { select: 'item_id,factor,barcode' })).catch(() => [])]);
  const act = ws.filter(w => w.active), lines = [{}];
  page.innerHTML = `<div class="head"><div><a href="#/transfers" class="small back">تحويلات المخزون</a><h1>تحويل جديد</h1></div></div><form id="tf" class="card" novalidate>
    <div class="fg">${field('من مستودع', `<select name="from">${act.map(w => opt(w.id, whName(w))).join('')}</select>`)}${field('إلى مستودع', `<select name="to">${act.map((w, i) => opt(w.id, whName(w), (act[1] || act[0]).id)).join('')}</select>`)}${field('التاريخ', `<input type="date" name="date" value="${today()}" max="${today()}">`)}${field('الطريقة', `<select name="two">${opt('0', tr('نقل فوري'), ss.transfer_two_step ? '1' : '0')}${opt('1', tr('شحن ثم استلام'), ss.transfer_two_step ? '1' : '0')}</select>`)}
      <div data-two hidden>${field('موعد الوصول', `<input type="date" name="expected" min="${today()}">`)}</div><div data-two hidden>${field('الناقل أو السائق', inp('carrier', '', 'maxlength="200"'))}</div>${field('ملاحظات', inp('note'), 'wide')}</div>
    <div style="margin:12px 0">${scanBox('tsc')}</div><div class="tw"><table class="lines"><thead><tr><th>الصنف</th><th>المتوفر في المصدر</th><th>الكمية</th><th></th></tr></thead><tbody id="lb"></tbody></table></div>
    <div class="row" style="margin-top:10px"><button type="button" class="btn sm" id="al">+ بند</button></div><div id="terr"></div>
    <div class="row" style="margin-top:14px"><button class="btn pri" id="ts">ترحيل التحويل</button><a class="btn" href="#/transfers">إلغاء</a></div></form>`;
  const from = () => $('[name=from]', page).value, two = $('[name=two]', page), sw = () => { $$('[data-two]', page).forEach(x => x.hidden = two.value !== '1'); $('#ts', page).textContent = tr(two.value === '1' ? 'شحن التحويل' : 'ترحيل التحويل'); }; two.onchange = sw; sw();
  const draw = () => { $('#lb', page).innerHTML = lines.map((l, i) => `<tr data-i="${i}"><td style="min-width:220px"><select data-f="item"><option value="">—</option>${items.map(it => opt(it.id, it.code + ' · ' + uN(it.name), l.item)).join('')}</select></td>
      <td class="num" data-av>${l.item ? qtyTxt(((st[l.item] || {}).by || {})[from()]) : '—'}</td><td><input data-f="qty" type="number" min="0" step="0.001" value="${esc(l.qty || '')}" style="width:100px"></td><td><button type="button" class="btn sm" data-rm aria-label="حذف البند">×</button></td></tr>`).join(''); };
  $('#lb', page).addEventListener('input', e => { const tr = e.target.closest('tr'); if (!tr) return; lines[+tr.dataset.i][e.target.dataset.f] = e.target.value; if (e.target.dataset.f === 'item') draw(); });
  $('#lb', page).addEventListener('click', e => { if (e.target.matches('[data-rm]')) { lines.splice(+e.target.closest('tr').dataset.i, 1); if (!lines.length) lines.push({}); draw(); } });
  $('[name=from]', page).onchange = draw; $('#al', page).onclick = () => { lines.push({}); draw(); }; draw();
  scanBind(page, 'tsc', scanFind(items, units), (it, n) => { let l = lines.find(x => x.item === it.id); if (!l) { l = lines.find(x => !x.item); if (!l) { l = {}; lines.push(l); } l.item = it.id; l.qty = 0; } l.qty = OP57.r3(n0(l.qty) + n); draw(); return it.name + ': ' + l.qty; });
  $('#tf', page).onsubmit = async e => { e.preventDefault(); const f = formData(e.target); const ls = lines.filter(l => l.item && +l.qty > 0).map(l => ({ item: l.item, qty: +l.qty }));
    if (!ls.length) return showErr($('#terr', page), 'أضف بندا واحدا على الأقل');
    try { await busy($('#ts', page), async () => { const id = await db.rpc('stock_transfer', { p_company: S.cid, p_doc: { from: f.from, to: f.to, date: f.date, note: blank(f.note), lines: ls, two_step: f.two === '1', expected: f.two === '1' ? f.expected : '', carrier: f.carrier || null } }); cache.wh = null; toast(f.two === '1' ? tr('شُحن التحويل وينتظر الاستلام') : 'رُحّل التحويل'); location.hash = '#/transfers/' + id; }); } catch (er) { showErr($('#terr', page), er); } };
}
const TRA_ACT = { ship: 'شحن', receive: 'استلام', lost: 'نقص في الطريق', back: 'عودة إلى المصدر' };
async function trView(page, id) {
  const [[t], lines, items, wm, parcels, acts] = await Promise.all([db.get('stock_transfers', { id: 'eq.' + id }), db.get('stock_transfer_lines', { transfer_id: 'eq.' + id, order: 'id' }), db.get('items', Object.assign(C(), { select: 'id,code,name,name_en,unit,barcode' })), whMap(), db.get('stock_transfer_parcels', { transfer_id: 'eq.' + id, order: 'id' }).catch(() => []), db.get('stock_transfer_acts', { transfer_id: 'eq.' + id, order: 'id' }).catch(() => [])]);
  if (!t) throw new Error('التحويل غير موجود');
  const im = {}; items.forEach(i => im[i.id] = i); const nm = x => (im[x.item_id] || {}).code + ' · ' + (im[x.item_id] || {}).name, left = p => r2(n0(p.qty) - n0(p.received) - n0(p.lost) - n0(p.back)), road = t.status === 'transit', mine = t.shipped_by === S.session.user.id && !has('owner', 'admin', 'finance');
  page.innerHTML = `<div class="head"><div><a href="#/transfers" class="small back">تحويلات المخزون</a><h1>تحويل <span class="num">${esc(t.no)}</span> ${t.status === 'done' ? '' : parcels.some(p => n0(p.lost) > 0) ? bdg('أُغلق بنقص', 'bad') : stB(TRF_ST, t.status)}</h1><div class="muted">${fdate(t.date)} · ${esc(whName(wm[t.from_wh]))} ← ${esc(whName(wm[t.to_wh]))}${t.carrier ? ' · ' + esc(t.carrier) : ''}${road && t.expected_on ? ' · ' + esc(tr('متوقع')) + ' ' + fdate(t.expected_on) : ''}</div></div>
      <div class="row">${road && can('stock') && wm[t.to_wh] ? `<button class="btn pri" id="trc" ${mine ? 'disabled' : ''}>${esc(tr('استلام'))}</button>` : ''}${road && can('stock') ? `<button class="btn" id="trs">${esc(tr('تسوية الباقي'))}</button>` : ''}<button class="btn" id="tprint">طباعة</button></div></div>
    ${road && mine ? `<div class="note">${esc(tr('شحنته أنت، فيستلمه شخص آخر في المستودع المستقبِل.'))}</div>` : ''}
    <div class="card">${parcels.length ? tbl([{ t: 'الصنف', h: p => esc(nm(p)) + (p.batch != null ? `<div class="small muted num">${esc(batchName(p))}</div>` : '') }, { t: 'المشحون', r: 1, h: p => qtyTxt(p.qty) }, { t: 'المُستلم', r: 1, h: p => qtyTxt(p.received) }, { t: 'في الطريق', r: 1, h: p => left(p) ? `<b class="num">${qtyTxt(left(p))}</b>` : '—' }, { t: 'نقص / عاد', r: 1, h: p => n0(p.lost) || n0(p.back) ? `<span class="bad num">${qtyTxt(p.lost)}</span> / <span class="num">${qtyTxt(p.back)}</span>` : '—' }], parcels)
      : tbl([{ t: 'الصنف', h: l => esc(nm(l)) }, { t: 'الوحدة', h: l => esc(uN((im[l.item_id] || {}).unit) || '—') }, { t: 'الكمية', r: 1, h: l => qtyTxt(l.qty) }], lines)}${t.note ? `<p class="muted small">${esc(uN(t.note))}</p>` : ''}</div>
    ${acts.length ? `<div class="card"><h2>${esc(tr('السجل'))}</h2>${tbl([{ t: 'التاريخ', h: a => fdate(a.date) }, { t: 'الإجراء', h: a => esc(tr(TRA_ACT[a.action])) }, { t: 'من', h: a => esc(uT(a.by_name) || '') }, { t: 'ملاحظات', h: a => esc(uN(a.note) || '') }], acts)}</div>` : ''}`;
  if ($('#trc', page)) $('#trc', page).onclick = () => { const ps = parcels.filter(p => left(p) > 0), d = modal(tr('استلام التحويل') + ' ' + t.no, `${scanBox('trx')}<div class="tw" style="margin-top:8px"><table class="lines"><thead><tr><th>${esc(tr('الصنف'))}</th><th>${esc(tr('في الطريق'))}</th><th>${esc(tr('وصل فعلا'))}</th></tr></thead><tbody>${ps.map(p => `<tr data-pr="${p.id}"><td>${esc(nm(p))}${p.batch != null ? `<div class="small muted num">${esc(batchName(p))}</div>` : ''}</td><td class="num">${qtyTxt(left(p))}</td><td><input name="p_${p.id}" type="number" min="0" max="${left(p)}" step="0.001" value="${left(p)}" style="width:110px" aria-label="${esc(nm(p))}"></td></tr>`).join('')}</tbody></table></div>
        <div class="fg" style="margin-top:10px">${field('تاريخ الاستلام', `<input type="date" name="date" value="${today()}" min="${t.date}" max="${today()}">`)}${field('ملاحظات', inp('note', '', 'maxlength="500"'), 'wide')}</div><p class="small muted">${esc(tr('ما لم يصل يبقى «في الطريق» حتى يصل أو تُسوّى كميته. بالمسح: أول مسحة تصفّر الكميات ثم تعدّ ما تمسحه.'))}</p>`,
      { wide: true, ok: 'تسجيل الاستلام', onOk: async f => { const ls = ps.map(p => ({ parcel: p.id, qty: +(f['p_' + p.id] || 0) })).filter(x => x.qty > 0); if (!ls.length) throw new Error(tr('أدخل الكمية المستلمة')); const r = await db.rpc('transfer_receive', { p_transfer: id, p_doc: { date: f.date, note: f.note, lines: ls } }); toast(n0(r.left) ? tr('سُجّل الاستلام، وبقي في الطريق') + ' ' + qtyTxt(r.left) : tr('استُلم التحويل كاملا')); route(); } });
    let first = true; scanBind(d, 'trx', scanFind(ps.map(p => im[p.item_id]).filter(Boolean), []), (it, n) => { if (first) { $$('[name^=p_]', d).forEach(i => i.value = 0); first = false; } const c = ps.filter(p => p.item_id === it.id), p = c.find(x => +$(`[name=p_${x.id}]`, d).value < left(x)) || c[c.length - 1], i = $(`[name=p_${p.id}]`, d); if (+i.value + n > left(p)) return tr('أكثر مما شُحن من') + ' ' + it.name; i.value = OP57.r3(+i.value + n); return it.name + ': ' + i.value; }); };
  if ($('#trs', page)) $('#trs', page).onclick = () => modal(tr('تسوية الباقي في الطريق'), `<div class="fg">${field('ما حدث', `<select name="a">${opt('back', tr('عاد إلى المستودع المصدر'))}${can('stockadj') && !mine ? opt('lost', tr('فُقد أو تلف: يُقيد نقصا في المخزون')) : ''}</select>`)}${field('السبب', inp('r', '', 'required maxlength="500"'), 'wide')}</div>`, { ok: 'تسوية', onOk: async f => { await db.rpc('transfer_settle', { p_transfer: id, p_action: f.a, p_reason: f.r }); toast(tr('تم')); route(); } });
  $('#tprint', page).onclick = () => { const w = document.createElement('div');
    w.innerHTML = invSheet(['سند تحويل مخزون', 'Stock Transfer Note'], [[['الرقم', 'No.'], t.no], [['التاريخ', 'Date'], fdate(t.date)], [['من مستودع', 'From'], whName(wm[t.from_wh])], [['إلى مستودع', 'To'], whName(wm[t.to_wh])], ...(t.status === 'done' ? [] : [[['الحالة', 'Status'], tr(TRF_ST[t.status][0])], [['الناقل', 'Carrier'], t.carrier || '—']])],
      [['الصنف', 'Item'], ['الوحدة', 'Unit'], ['الكمية', 'Qty'], ...(parcels.length ? [['المُستلم', 'Received']] : [])], (parcels.length ? parcels : lines).map(l => [esc(nm(l)) + (l.batch ? ` <span class="num">${esc(batchName(l))}</span>` : ''), esc(uN((im[l.item_id] || {}).unit) || ''), qtyTxt(l.qty), ...(parcels.length ? [n0(l.received) ? qtyTxt(l.received) : ''] : [])]), [['سلّمها', 'Issued by'], ['استلمها', 'Received by']], t.note);
    printWith(w.firstElementChild, '@page{size:A4 portrait;margin:12mm}'); };
}

/* ----- stock counts ----- */
VIEWS['#/counts'] = async (page, arg) => {
  if (arg) { const [c0] = await db.get('stock_counts', { id: 'eq.' + arg, select: 'id,blind,status' }); return c0 && c0.blind && c0.status === 'draft' ? blindCount(page, arg, '#/counts') : countView(page, arg); }
  const [rows, ws] = await Promise.all([db.get('stock_counts', Object.assign(C(), { order: 'created_at.desc', limit: 200 })), whList()]);
  const wm = {}; ws.forEach(w => wm[w.id] = w);
  const stb = s => ({ draft: `<span class="badge wait">${esc(tr('قيد العد'))}</span>`, counted: `<span class="badge info">${esc(tr('بانتظار المراجعة'))}</span>`, posted: badge('posted'), cancelled: badge('cancelled') }[s]);
  page.innerHTML = `<div class="head"><div><h1>الجرد</h1><div class="muted small">ورقة عد لكل مستودع، وعند الترحيل تُقيد الفروقات بتكلفة الصنف</div></div>${can('stockadj') ? '<button class="btn pri" id="nc">جرد جديد</button>' : ''}</div>
    ${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.no)}</span>` }, { t: 'التاريخ', h: r => fdate(r.date) }, { t: 'المستودع', h: r => esc(whName(wm[r.warehouse_id])) }, { t: 'زيادة', r: 1, h: r => r.status === 'posted' ? money(r.gain) : '—' }, { t: 'عجز', r: 1, h: r => r.status === 'posted' ? money(r.loss) : '—' }, { t: 'الحالة', h: r => stb(r.status) + (r.blind ? ' ' + bdg('أعمى') : '') }],
      rows, { empty: 'لا يوجد جرد', onRow: true })}`;
  bindRows(page, rows, r => location.hash = '#/counts/' + r.id);
  if ($('#nc', page)) $('#nc', page).onclick = async () => { const [ss, us] = await Promise.all([supSet(), memberNames()]);
    modal('جرد جديد', `<div class="fg">${field('المستودع', `<select name="wh">${ws.filter(w => w.active).map(w => opt(w.id, whName(w))).join('')}</select>`)}${field('ملاحظات', inp('note'), 'wide')}
      <label class="row small wide" style="gap:8px;align-items:flex-start;flex-wrap:nowrap"><input type="checkbox" name="blind" style="width:auto;margin-top:4px" ${ss.count_blind ? 'checked' : ''}> <span>${esc(tr('جرد أعمى: لا يرى من يعدّ الكمية المسجلة، ويرحّل الفروقات شخص آخر'))}</span></label>
      ${us.length ? field('يعدّه (اختياري، ويكفي حساب موظف بلا صلاحية مخزون)', `<select name="cn" multiple size="${Math.min(5, us.length)}">${us.map(u => opt(u.user_id, uN(u.name))).join('')}</select>`, 'wide') : ''}</div><p class="muted small">${esc(tr('تُنشأ ورقة بكل الأصناف المخزنية وكمياتها في النظام الآن. اطبعها للعد ثم أدخل الكميات المعدودة.'))}</p>`, {
    ok: 'إنشاء ورقة الجرد', onOk: async (f, d) => { const sel = $('[name=cn]', d), id = await db.rpc('count_open', { p_company: S.cid, p_wh: f.wh, p_note: blank(f.note), p_blind: !!f.blind, p_counters: sel ? [...sel.selectedOptions].map(o => o.value) : null }); location.hash = '#/counts/' + id; } }); };
};
/* 0308: the sheet of a blind count, for whoever counts: a member of the stock team, or an employee named for it («جرد مطلوب منك») */
VIEWS['#/mycount'] = async (page, arg) => {
  if (arg) return blindCount(page, arg, '#/mycount');
  const rows = await db.rpc('my_counts', { p_company: S.cid });
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('جرد مطلوب مني'))}</h1><div class="muted">${esc(tr('عدّ ما تراه أمامك واكتبه، ثم سلّم الورقة.'))}</div></div></div><div class="card">${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.no)}</span>` }, { t: 'المستودع', h: r => esc(uN(r.warehouse)) }, { t: 'التاريخ', h: r => fdate(r.date) }, { t: 'الحالة', h: r => r.status === 'draft' ? bdg('قيد العد', 'wait') : bdg('سُلّم', 'ok') }], rows, { empty: 'لا يوجد جرد مطلوب منك', onRow: true })}</div>`;
  bindRows(page, rows, r => { if (r.status === 'draft') location.hash = '#/mycount/' + r.id; });
};
async function blindCount(page, id, back) {
  const c = await db.rpc('count_sheet', { p_id: id }), op = c.status === 'draft';
  page.innerHTML = `<div class="head"><div><a href="${back}" class="small back">${esc(tr('الجرد'))}</a><h1>${esc(tr('جرد'))} <span class="num">${esc(c.no)}</span> ${bdg('أعمى')} ${op ? bdg('قيد العد', 'wait') : bdg('سُلّم', 'ok')}</h1><div class="muted">${esc(uN(c.warehouse))} · ${fdate(c.date)}${c.note ? ' · ' + esc(uN(c.note)) : ''}</div></div>
      <div class="row">${op ? `<button class="btn" id="bcs">${esc(tr('حفظ'))}</button><button class="btn pri" id="bcd">${esc(tr('تسليم ورقة العد'))}</button>` : ''}<button class="btn" id="bcp">${esc(tr('طباعة ورقة العد'))}</button></div></div>
    ${op ? `<div class="card">${scanBox('bcx')}</div>` : ''}<div class="card" id="bct"><div class="tw tcards"><table><thead><tr><th>${esc(tr('الصنف'))}</th><th>${esc(tr('الوحدة'))}</th><th class="r">${esc(tr('المعدود'))}</th><th>${esc(tr('الدفعة / الصلاحية (للزيادة)'))}</th></tr></thead><tbody>${c.lines.map(l => `<tr data-l="${l.id}" data-it="${l.item}"><td data-l="${esc(tr('الصنف'))}"><span class="num">${esc(l.code)}</span> ${esc(uN(l.name))}</td><td data-l="${esc(tr('الوحدة'))}">${esc(uN(l.unit) || '—')}</td><td class="r" data-l="${esc(tr('المعدود'))}">${op ? `<input data-c type="number" min="0" step="0.001" inputmode="decimal" value="${l.counted == null ? '' : +l.counted}" style="width:110px" aria-label="${esc(uN(l.name))}">` : `<span class="num">${l.counted == null ? '—' : qtyTxt(l.counted)}</span>`}</td><td data-l="${esc(tr('الدفعة / الصلاحية (للزيادة)'))}">${op && l.expiry_tracked ? `<input data-b value="${esc(l.batch || '')}" placeholder="${esc(tr('الدفعة'))}" aria-label="${esc(tr('الدفعة'))}" style="width:110px"> <input data-x type="date" value="${l.expiry || ''}" aria-label="${esc(tr('تاريخ الصلاحية'))}" style="width:150px">` : '—'}</td></tr>`).join('')}</tbody></table></div>
      <p class="muted small">${esc(tr('اترك الصنف الذي لم تعدّه فارغا، واكتب صفرا لما لم تجد منه شيئا. لا تظهر لك الكمية المسجلة.'))}</p></div>`;
  const collect = () => $$('#bct tr[data-it]', page).map(t => ({ id: +t.dataset.l, counted: $('[data-c]', t).value, batch: $('[data-b]', t) ? $('[data-b]', t).value : null, expiry: $('[data-x]', t) ? $('[data-x]', t).value : null })), save = () => db.rpc('count_save', { p_id: id, p_lines: collect() });
  $('#bcp', page).onclick = () => { const w = document.createElement('div'); w.innerHTML = invSheet(['ورقة جرد', 'Stock Count Sheet'], [[['الرقم', 'No.'], c.no], [['التاريخ', 'Date'], fdate(c.date)], [['المستودع', 'Warehouse'], c.warehouse]], [['الصنف', 'Item'], ['الوحدة', 'Unit'], ['المعدود', 'Counted']], c.lines.map(l => [esc(l.code + ' · ' + uN(l.name)), esc(uN(l.unit) || ''), '']), [['عدّها', 'Counted by'], ['راجعها', 'Checked by']], c.note); printWith(w.firstElementChild, '@page{size:A4 portrait;margin:12mm}'); };
  if (!op) return;
  const its = c.lines.map(l => ({ id: l.item, code: l.code, name: l.name, barcode: l.barcode, plu: l.plu, sale_price: l.sale_price, vat_rate: l.vat_rate }));
  scanBind(page, 'bcx', scanFind(its, c.units), (it, n) => { const t = $(`#bct tr[data-it="${it.id}"]`, page), i = $('[data-c]', t); i.value = OP57.r3(n0(i.value) + n); $$('tr.hl', page).forEach(x => x.classList.remove('hl')); t.classList.add('hl'); t.scrollIntoView({ block: 'center' }); return it.name + ': ' + i.value; });
  $('#bcs', page).onclick = () => busy($('#bcs', page), async () => { try { await save(); toast(tr('تم الحفظ')); } catch (e) { toast(e.message); } });
  $('#bcd', page).onclick = async () => { const n = $$('[data-c]', page).filter(x => x.value === '').length; if (!await confirmBox(tr('تسليم ورقة العد'), (n ? n + ' ' + tr('صنف لم يُعدّ وسيبقى رصيده كما هو.') + ' ' : '') + tr('لا يمكنك التعديل بعد التسليم. متابعة؟'), 'تسليم')) return; try { await save(); await db.rpc('count_submit', { p_id: id }); toast(tr('سُلّمت الورقة للمراجعة')); if (back === '#/mycount') location.hash = back; else route(); } catch (e) { toast(e.message); } };
}
async function countView(page, id) {
  const [[c], lines, items, wm, units] = await Promise.all([db.get('stock_counts', { id: 'eq.' + id }), db.get('stock_count_lines', { count_id: 'eq.' + id, order: 'id' }), db.get('items', Object.assign(C(), { select: 'id,code,name,name_en,unit,track_expiry,barcode,type,plu,sale_price,vat_rate,active' })), whMap(), db.get('item_units', Object.assign(C(), { select: 'item_id,factor,barcode' })).catch(() => [])]);
  if (!c) throw new Error('الجرد غير موجود');
  const im = {}; items.forEach(i => im[i.id] = i); const draft = c.status === 'draft' && can('stockadj'), rev = c.status === 'counted', adj8 = can('stockadj');
  const nm = l => esc((im[l.item_id] || {}).code + ' · ' + uN((im[l.item_id] || {}).name));
  page.innerHTML = `<div class="head"><div><a href="#/counts" class="small back">الجرد</a><h1>جرد <span class="num">${esc(c.no)}</span> ${c.status === 'draft' ? `<span class="badge wait">${esc(tr('قيد العد'))}</span>` : rev ? `<span class="badge info">${esc(tr('بانتظار المراجعة'))}</span>` : badge(c.status)}</h1><div class="muted">${esc(whName(wm[c.warehouse_id]))} · ${fdate(c.date)}${c.counted_by_name ? ' · ' + esc(tr('عدّه')) + ' ' + esc(c.counted_by_name) : ''}${c.posted_by_name ? ' · ' + esc(tr('رحّله')) + ' ' + esc(c.posted_by_name) : ''}${c.note ? ' · ' + esc(uN(c.note)) : ''}</div></div>
      <div class="row">${draft ? '<button class="btn" id="csv">حفظ</button><button class="btn pri" id="cpost">ترحيل الجرد</button><button class="btn danger" id="ccn">إلغاء</button>' : rev && adj8 ? `<button class="btn" id="crec">${esc(tr('إعادة عد المحدد'))}</button><button class="btn pri" id="cpost">${esc(tr('ترحيل الفروقات'))}</button><button class="btn danger" id="ccn">${esc(tr('إلغاء'))}</button>` : ''}<button class="btn" id="cprint">${c.status === 'draft' ? 'طباعة ورقة العد' : 'طباعة'}</button></div></div>
    ${draft ? `<div class="card"><div class="row" style="gap:8px;flex-wrap:wrap"><input id="cscan" dir="ltr" autocomplete="off" placeholder="${esc(tr('امسح الباركود أو اكتب رمز الصنف ثم اضغط إدخال، كل مسحة تزيد المعدود'))}" style="max-width:420px">
      <button type="button" class="btn" id="ccam">${esc(tr('المسح بكاميرا الجوال'))}</button><span class="small" id="cmsg" role="status"></span></div></div>` : ''}
    <div class="card"><div class="tw"><table><thead><tr><th>الصنف</th><th class="r">في النظام</th><th class="r">المعدود</th>${c.status === 'posted' || rev ? `<th class="r">الفرق</th><th class="r">${rev ? '' : 'القيمة'}</th>` : '<th>الدفعة / الصلاحية (للزيادة)</th>'}</tr></thead><tbody>
      ${lines.map(l => `<tr data-l="${l.id}" data-it="${l.item_id}"><td>${nm(l)}</td><td class="r num">${qtyTxt(l.system_qty)}</td>
        <td class="r">${draft ? `<input data-c type="number" min="0" step="0.001" value="${l.counted == null ? '' : +l.counted}" style="width:100px">` : `<span class="num">${l.counted == null ? '—' : qtyTxt(l.counted)}</span>`}</td>
        ${rev ? `<td class="r num ${l.counted == null ? '' : n0(l.counted) < n0(l.system_qty) ? 'bad' : n0(l.counted) > n0(l.system_qty) ? 'ok' : ''}">${l.counted == null ? '—' : qtyTxt(n0(l.counted) - n0(l.system_qty))}</td><td>${adj8 && l.counted != null ? `<input type="checkbox" data-rc="${l.id}" style="width:auto" aria-label="${esc(tr('إعادة العد'))}">` : ''}</td>` : c.status === 'posted' ? `<td class="r num ${n0(l.diff) < 0 ? 'bad' : n0(l.diff) > 0 ? 'ok' : ''}">${l.diff == null ? '—' : qtyTxt(l.diff)}</td><td class="r num">${l.value == null ? '—' : money(l.value)}</td>`
          : `<td>${(im[l.item_id] || {}).track_expiry && draft ? `<input data-b placeholder="${esc(tr('الدفعة'))}" value="${esc(l.batch || '')}" style="width:110px"> <input data-x type="date" value="${l.expiry || ''}" style="width:150px">` : ''}</td>`}</tr>`).join('')}</tbody></table></div>
      <p class="muted small">${esc(tr('اترك المعدود فارغا للأصناف التي لم تُعد؛ لا تتغير. «في النظام» هو الرصيد لحظة فتح الجرد (أو لحظة إضافة الصنف إليه)، والفرق = المعدود ناقص هذا الرصيد؛ ما يُباع أو يُصرف أو يُستلم بعده يبقى كما هو، فلا حاجة لإيقاف المستودع.'))}</p></div>`;
  if (typeof countApprBox === 'function' && ['draft', 'counted'].includes(c.status)) countApprBox(page, c).catch(() => {});   // 0321: differences above the company's limit
  const collect = () => $$('tr[data-l]', page).map(tr => ({ id: +tr.dataset.l, counted: $('[data-c]', tr).value, batch: $('[data-b]', tr) ? $('[data-b]', tr).value : null, expiry: $('[data-x]', tr) ? $('[data-x]', tr).value : null }));
  const on = (s, fn) => { const b = $(s, page); if (b) b.onclick = fn; };
  // scanning: each scan adds one piece (or a carton's worth when its unit barcode is scanned) to the counted quantity
  scaleLoad();
  const scan = v => { v = String(v || '').trim(); if (!v) return;
    const un = units.find(u => u.barcode === v), it0 = un ? items.find(i => i.id === un.item_id) : items.find(i => i.barcode === v || String(i.code).toLowerCase() === v.toLowerCase());
    const sc = it0 ? null : scaleHit(v, items), it = it0 || (sc && !sc.err ? sc.it : null), one = un ? +un.factor : sc && !sc.err ? sc.qty : 1;   // 0357
    const row = it && $(`tr[data-it="${it.id}"]`, page);
    if (!row && it && it.type === 'stock') {   // an item made after the count was opened joins the sheet with its balance now (0269)
      db.rpc('count_save', { p_id: id, p_lines: collect().concat([{ item: it.id, counted: one }]) }).then(() => { toast(tr('أُضيف الصنف إلى ورقة الجرد')); route(); }, e => toast(e.message)); return; }
    if (!row) { $('#cmsg', page).innerHTML = `<span class="bad">${esc(tr('ليس في ورقة هذا الجرد'))}: ${esc(v)}</span>`; return; }
    const inp = $('[data-c]', row); inp.value = OP57.r3(n0(inp.value) + one);
    $$('tr.hl', page).forEach(x => x.classList.remove('hl')); row.classList.add('hl'); row.scrollIntoView({ block: 'center' });
    $('#cmsg', page).innerHTML = `<span class="ok">${esc(uN(it.name))}: <b class="num">${inp.value}</b></span>`; };
  if ($('#cscan', page)) $('#cscan', page).onkeydown = e => { if (e.key !== 'Enter') return; e.preventDefault(); scan(e.target.value); e.target.value = ''; };
  on('#ccam', () => barCam(v => { scan(v); return $('#cmsg', page).textContent; }));   // 0308: iPhone too
  on('#csv', async e => { await busy(e.target, () => db.rpc('count_save', { p_id: id, p_lines: collect() })); toast('تم الحفظ'); });
  on('#cpost', async e => { if (!await confirmBox('ترحيل الجرد', tr('تُقيد الفروقات على المخزون ولا يمكن التعديل بعدها. متابعة؟'), 'ترحيل الجرد')) return;
    try { await busy(e.target, async () => { if (draft) await db.rpc('count_save', { p_id: id, p_lines: collect() }); const r = await db.rpc('count_post', { p_id: id }); toast(tr('رُحّل الجرد') + ' · ' + tr('زيادة') + ' ' + money(r.gain) + ' · ' + tr('عجز') + ' ' + money(r.loss)); route(); }); } catch (er) { toast(er.message); } });
  on('#ccn', async () => { if (!await confirmBox('إلغاء الجرد', tr('تُلغى ورقة العد بدون أي أثر على المخزون.'), 'إلغاء الجرد')) return; await db.rpc('count_cancel', { p_id: id }); toast('تم'); route(); });
  on('#crec', async () => { const ls = $$('[data-rc]', page).filter(x => x.checked && lfSeen(x)).map(x => +x.dataset.rc); if (!ls.length) return toast(tr('حدد الأصناف التي يُعاد عدها')); try { await db.rpc('count_recount', { p_id: id, p_lines: ls }); toast(tr('أُعيدت الورقة للعد')); route(); } catch (e) { toast(e.message); } });
  on('#cprint', () => { const w = document.createElement('div'); const posted = c.status === 'posted';
    w.innerHTML = invSheet(['ورقة جرد', 'Stock Count Sheet'], [[['الرقم', 'No.'], c.no], [['التاريخ', 'Date'], fdate(c.date)], [['المستودع', 'Warehouse'], whName(wm[c.warehouse_id])], [['الحالة', 'Status'], posted ? tr('مرحّل') : tr('قيد العد')]],
      [['الصنف', 'Item'], ['الوحدة', 'Unit'], ['في النظام', 'System qty'], ['المعدود', 'Counted'], ...(posted ? [['الفرق', 'Difference']] : [])],
      lines.map(l => [nm(l), esc(uN((im[l.item_id] || {}).unit) || ''), qtyTxt(posted && l.posted_qty != null ? l.posted_qty : l.system_qty), l.counted == null ? '' : qtyTxt(l.counted), ...(posted ? [l.diff == null ? '' : qtyTxt(l.diff)] : [])]), [['عدّها', 'Counted by'], ['راجعها', 'Checked by']], c.note);
    printWith(w.firstElementChild, '@page{size:A4 portrait;margin:12mm}'); });
}

/* ----- expiry ----- */
VIEWS['#/expiry'] = async (page, arg, q) => {
  const days = +(q && q.get('d')) || 60;
  const [rows, items, wm] = await Promise.all([db.rpc('expiry_list', { p_company: S.cid, p_days: days }), db.get('items', Object.assign(C(), { select: 'id,code,name,unit' })), whMap()]);
  const im = {}; items.forEach(i => im[i.id] = i);
  page.innerHTML = `<div class="head"><div><h1>صلاحية الأصناف</h1><div class="muted small">الدفعات التي تنتهي خلال المدة المختارة أو انتهت، للأصناف التي تتبع الصلاحية</div></div>
      <div class="row">${[30, 60, 90, 180].map(d => `<a class="btn sm ${d === days ? 'pri' : ''}" href="#/expiry?d=${d}">${d} ${esc(tr('يوم'))}</a>`).join('')}</div></div>
    ${tbl([{ t: 'الصنف', h: r => esc((im[r.item_id] || {}).code + ' · ' + uN((im[r.item_id] || {}).name)) }, { t: 'المستودع', h: r => esc(whName(wm[r.warehouse_id])) }, { t: 'الدفعة', h: r => `<span class="num">${esc(r.batch || '—')}</span>` },
      { t: 'تاريخ الانتهاء', h: r => fdate(r.expiry) }, { t: 'المتبقي', h: r => r.days_left < 0 ? `<span class="badge bad">${esc(tr('منتهٍ'))}</span>` : `<span class="badge ${r.days_left <= 30 ? 'wait' : ''}"><span class="num">${r.days_left}</span> ${esc(tr('يوم'))}</span>` },
      { t: 'الكمية', r: 1, h: r => qtyTxt(r.qty) + ' ' + esc(uN((im[r.item_id] || {}).unit) || '') }], rows, { empty: 'لا توجد دفعات تنتهي خلال هذه المدة' })}`;
};

/* ----- reorder ----- */
// «زائدة» 2026-12-22: one reorder page, one suggested quantity that says how it was worked out (reorder_plan, 0288); the item's
// suppliers and lead times and the demand forecast are its tabs (NAV_CYCLES «إعادة الطلب»); the old list (reorder_list) is no longer shown
const RO_WHY = { eoq: 'الكمية الاقتصادية للطلب', rq: 'كمية إعادة الطلب في بطاقة الصنف', gap: 'ما يرفع الرصيد إلى نقطة إعادة الطلب' };
function roWhy(x, rq) {
  const c = [['eoq', n0(x.eoq)], ['rq', n0(rq)], ['gap', n0(x.rop) - n0(x.on_hand) - n0(x.on_order)]].sort((a, b) => b[1] - a[1])[0];
  const base = n0(x.daily) > 0 && x.lead != null ? tr('نقطة إعادة الطلب = الاستهلاك اليومي × مهلة التوريد + حد الأمان') : tr('نقطة إعادة الطلب = حد إعادة الطلب');
  return { k: c[0], t: tr(RO_WHY[c[0]]), base, round: x.moq || x.pack ? tr('مقرّبة للحد الأدنى للطلب والعبوة') : '' };
}
VIEWS['#/reorder'] = async (page, arg, q) => {
  if (!can('stock') && !can('purch')) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const all = q && q.get && q.get('all') === '1';
  const [plan, items, sup] = await Promise.all([db.rpc('reorder_plan', { p_company: S.cid }), db.get('items', Object.assign(C(), { type: 'eq.stock', select: 'id,reorder_qty' })), can('purch') ? db.get('parties', Object.assign(C(), { kind: 'eq.supplier', order: 'name' })) : []]);
  const rq = {}, sm = {}; items.forEach(i => rq[i.id] = i.reorder_qty); sup.forEach(s => sm[s.id] = s);
  const rows = (plan || []).filter(x => all || x.status !== 'ok'), st = { now: ['اطلب الآن', 'bad'], soon: ['خلال أسبوع', 'wait'], ok: ['كافٍ', 'ok'] };
  const top = Object.entries(rows.reduce((a, x) => { if (x.supplier) a[x.supplier] = (a[x.supplier] || 0) + 1; return a; }, {})).sort((a, b) => b[1] - a[1])[0];
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('إعادة الطلب'))}</h1><div class="muted small">${esc(tr('ما يلزم طلبه الآن أو خلال أسبوع، بكمية مقترحة واحدة لكل صنف مع طريقة حسابها.'))}</div></div>
      <a class="btn" href="${all ? '#/reorder' : '#/reorder?all=1'}">${esc(tr(all ? 'ما يلزم طلبه فقط' : 'كل الأصناف المتابَعة'))}</a></div>
    ${rows.length && can('purch') ? `<div class="card row" style="align-items:flex-end">${field('المورد', `<select id="rsup">${sup.map(s => opt(s.id, uN(s.name), top ? top[0] : '')).join('')}</select>`)}<button class="btn pri" id="rpo">${esc(tr('إنشاء أمر شراء بالمحدد'))}</button></div>` : ''}
    <div class="tw"><table><thead><tr>${can('purch') ? '<th></th>' : ''}<th>${esc(tr('الصنف'))}</th><th class="r">${esc(tr('الرصيد'))}</th><th class="r">${esc(tr('تحت الطلب'))}</th><th class="r">${esc(tr('نقطة إعادة الطلب'))}</th><th>${esc(tr('اطلب قبل'))}</th><th class="r">${esc(tr('الكمية المقترحة'))}</th><th>${esc(tr('طريقة الحساب'))}</th><th>${esc(tr('المورد'))}</th><th class="r">${esc(tr('السعر'))}</th><th></th></tr></thead><tbody>
      ${rows.length ? rows.map(x => { const w = roWhy(x, rq[x.item]); return `<tr data-it="${x.item}">${can('purch') ? `<td><input type="checkbox" data-pick ${x.status !== 'ok' ? 'checked' : ''} style="width:auto" aria-label="${esc(x.code)}"></td>` : ''}<td><span class="num">${esc(x.code)}</span> <span data-nt>${esc(x.name)}</span></td><td class="r num">${qtyTxt(x.on_hand)}</td><td class="r num">${qtyTxt(x.on_order)}</td><td class="r num">${qtyTxt(x.rop)}</td>
        <td>${x.order_by ? `<span class="num">${fdate(x.order_by)}</span>` : '—'}</td><td class="r"><input data-q type="number" min="0" step="0.001" value="${+n0(x.qty).toFixed(3)}" style="width:100px" aria-label="${esc(tr('الكمية المقترحة'))}" ${can('purch') ? '' : 'disabled'}></td>
        <td class="small">${esc(w.t)}<div class="muted">${esc(w.base)}${w.round ? ' · ' + esc(w.round) : ''}</div></td><td>${esc(uN((sm[x.supplier] || {}).name) || '—')}</td><td class="r num" data-p="${x.price == null ? '' : x.price}">${x.price == null ? '—' : money(x.price)}</td><td><span class="badge ${st[x.status][1]}">${esc(tr(st[x.status][0]))}</span></td></tr>`; }).join('')
        : `<tr><td colspan="11" class="muted">${esc(tr('لا توجد أصناف تحتاج إعادة طلب'))}</td></tr>`}</tbody></table></div>
    <p class="muted small">${esc(tr('الكمية المقترحة = الأكبر من: الكمية الاقتصادية، وكمية إعادة الطلب في بطاقة الصنف، وما يرفع الرصيد مع ما تحت الطلب إلى نقطة إعادة الطلب؛ ثم تُقرَّب للحد الأدنى للطلب والعبوة. الاستهلاك اليومي = متوسط الصرف خلال 90 يوما. الكمية الاقتصادية = √(2 × الطلب السنوي × تكلفة الطلبية ÷ تكلفة الاحتفاظ السنوية للوحدة)، وتكلفة الطلبية ونسبة الاحتفاظ من «اعتماد المشتريات › إعدادات المشتريات». حدد حد إعادة الطلب وكميته من بطاقة الصنف، والمورد المفضّل ومهلته من «موردو الأصناف».'))}</p>`;
  if ($('#rpo', page)) $('#rpo', page).onclick = () => {
    const pick = $$('tr[data-it]', page).filter(tr => $('[data-pick]', tr).checked).map(tr => [tr.dataset.it, +$('[data-q]', tr).value || 0, $('[data-p]', tr).dataset.p || ''].join(':')).filter(x => !/:0:/.test(x));
    if (!pick.length) return toast(tr('حدد صنفا واحدا على الأقل'));
    location.hash = '#/porders/new?sup=' + $('#rsup', page).value + '&items=' + encodeURIComponent(pick.join(','));
  };
};

/* bilingual inventory printout: title, meta pairs, table, signature boxes */
function invSheet(title, meta, cols, rows, signs, note) {
  const c = S.company || {}, B = (ar, en) => `<div>${esc(ar)}</div><div class="iv-en" dir="ltr">${esc(en)}</div>`;
  const pairs = []; for (let i = 0; i < meta.length; i += 2) pairs.push(meta.slice(i, i + 2));
  return `<div class="iv" dir="rtl" data-nt><div class="iv-head"><div class="ph-brand">${c.logo ? `<img class="ph-logo" src="${esc(c.logo)}" alt="">` : ''}<div><div class="ph-co">${esc(uN(c.name) || '')}</div>${c.name_en ? `<div class="iv-en" dir="ltr"><b>${esc(c.name_en)}</b></div>` : ''}</div></div><div class="iv-title">${B(title[0], title[1])}</div></div>
    <table class="iv-meta"><tbody>${pairs.map(p => `<tr>${p.map(([l, v]) => `<td>${B(l[0], l[1])}</td><td class="num">${esc(v)}</td>`).join('')}${p.length < 2 ? '<td></td><td></td>' : ''}</tr>`).join('')}</tbody></table>
    <table class="iv-lines"><thead><tr>${cols.map((h, i) => `<th${i > 1 ? ' class="r"' : ''}>${B(h[0], h[1])}</th>`).join('')}</tr></thead><tbody>${rows.map(r => `<tr>${r.map((v, i) => `<td${i > 1 ? ' class="num r"' : ''}${i === 3 && v === '' ? ' style="min-width:22mm"' : ''}>${v}</td>`).join('')}</tr>`).join('')}</tbody></table>
    ${note ? `<p class="small">${esc(note)}</p>` : ''}
    <table class="iv-meta"><tbody><tr>${signs.map(s => `<td>${B(s[0], s[1])}</td><td style="height:14mm"></td>`).join('')}</tr></tbody></table>
    <div class="iv-foot">${B('صدر من نظام وعد · تاريخ الطباعة ' + today(), 'Issued by Waad · printed ' + today())}</div></div>`;
}

/* ===== «التصنيع وخطة المواد» (#/mfg, 0145): bills of materials, production orders (components out at average cost, the
   finished item in at that cost + the batch's extra cost) and the materials plan — what to make and what to buy, from open
   sales orders, reorder levels, stock on hand and what is already ordered ===== */
const BOM_CS = { fixed: 'لا تُحمّل، والتكلفة الإضافية وحدها', planned: 'بالزمن المخطط لكل مرحلة', actual: 'بالوقت الفعلي المسجل على الأمر' };
const MFG_T = [['plan', 'خطة المواد'], ['mo', 'أوامر الإنتاج'], ['bom', 'قوائم المكوّنات']];
VIEWS['#/mfg'] = async (page, arg, q) => {
  if (!(can('stock') || can('purch'))) { page.innerHTML = `<div class="note">${esc(tr('التصنيع لصلاحية المخزون أو المشتريات.'))}</div>`; return; }
  const t0 = q && q.get('t'), t = MFG_T.some(x => x[0] === t0) ? t0 : 'plan';
  const [items, boms, lines] = await Promise.all([db.get('items', { company_id: 'eq.' + S.cid, type: 'eq.stock', order: 'name', select: 'id,code,name,unit,sale_price,track_serial,track_expiry,shelf_days,active' }),
    db.get('boms', { company_id: 'eq.' + S.cid }).catch(() => []), db.get('bom_lines', { company_id: 'eq.' + S.cid }).catch(() => [])]);
  const im = {}; items.forEach(i => im[i.id] = i); const iname = id => (im[id] || {}).name || '—';
  const head = `<div class="head"><div><h1>${esc(tr('التصنيع وخطة المواد'))}</h1><div class="muted">${esc(tr('ما يُصنَّع من ماذا، وأوامر الإنتاج، وما يلزم تصنيعه أو شراؤه.'))}</div></div>
      <div class="row" style="gap:6px;flex-wrap:wrap"><a class="btn" href="#/mfgexec">${esc(tr('تنفيذ الإنتاج'))}</a><a class="btn" href="#/bomver">${esc(tr('إصدارات القوائم والتغييرات الهندسية'))}</a><a class="btn" href="#/mfgplan">${esc(tr('جدول الإنتاج'))}</a><a class="btn" href="#/maintenance">${esc(tr('صيانة الآلات'))}</a>${t === 'bom' ? `<button class="btn pri" id="mbn">${esc(tr('+ قائمة مكوّنات'))}</button>` : t === 'mo' ? `<button class="btn pri" id="mon">${esc(tr('+ أمر إنتاج'))}</button>` : ''}</div></div>
    <div class="tabs" role="tablist">${MFG_T.map(([k, l]) => `<a href="#/mfg?t=${k}" class="tab${k === t ? ' on' : ''}" role="tab" aria-selected="${k === t}">${esc(tr(l))}</a>`).join('')}</div>`;
  const stockOpts = (sel, skip) => items.filter(i => i.id !== skip && (i.active !== false || i.id === sel)).map(i => opt(i.id, (i.code ? i.code + ' · ' : '') + uN(i.name), sel)).join('');
  const moForm = async (item, qty, o) => { const made = boms.map(b => b.item_id), wf = await whField();
    if (!made.length) return toast(tr('عرّف مكوّنات صنف أولا من «قوائم المكوّنات».'));
    const d = modal(o ? tr('أمر إنتاج') + ' ' + o.no : tr('أمر إنتاج'), `<div class="fg">${field('الصنف المصنّع', `<select name="item" required ${o ? 'disabled' : ''}>${items.filter(i => made.includes(i.id)).map(i => opt(i.id, uN(i.name), o ? o.item_id : item)).join('')}</select>`, 'wide')}
        ${field('الكمية', inp('qty', o ? +o.qty : qty || '', 'type="number" min="0.001" step="0.001" required'))}${field('تاريخ الإنتاج المخطط', `<input type="date" name="date" value="${o ? o.planned_date : today()}">`)}${o ? '' : wf}
        ${field('رقم الدفعة (فارغ = رقم الأمر)', inp('batch', o && o.batch, 'dir="ltr" maxlength="60"'))}<div id="mox8">${field('تاريخ انتهائها (فارغ = من مدة الصلاحية)', `<input type="date" name="expiry" value="${(o && o.expiry) || ''}">`)}</div>
        ${o ? '' : field('الحالة', `<select name="st">${opt('open', tr('مؤكد'))}${opt('planned', tr('مخطط، يُؤكد لاحقا'))}</select>`)}${field('ملاحظة', inp('note', o && o.note), 'wide')}</div>`, {
      onOk: async f => { await db.rpc('mo_save', { p_company: S.cid, p: { id: o ? o.id : null, item: f.item, qty: +f.qty, date: f.date, warehouse: f.warehouse || null, note: f.note, batch: f.batch, expiry: f.expiry || '', planned: f.st === 'planned' } }); toast(tr('تم الحفظ')); location.hash = '#/mfg?t=mo'; route(); } });
    const sw = () => { $('#mox8', d).hidden = !(im[$('[name=item]', d).value] || {}).track_expiry; }; $('[name=item]', d).onchange = sw; sw(); };
  if (t === 'bom') {
    page.innerHTML = head + tbl([{ t: 'الصنف المصنّع', h: b => `<b data-nt>${esc(iname(b.item_id))}</b>` }, { t: 'يُنتج', r: 1, h: b => `<span class="num">${+b.output_qty}</span> ${esc(uN((im[b.item_id] || {}).unit) || '')}` },
      { t: 'المكوّنات', h: b => lines.filter(l => l.bom_id === b.id).map(l => `<span data-nt>${esc(iname(l.item_id))}</span> <span class="num">${+l.qty}</span>${+l.scrap_pct ? ` <span class="muted small num">(+${+l.scrap_pct}%)</span>` : ''}`).join('، ') },
      { t: 'تكلفة إضافية للدفعة', r: 1, h: b => (n0(b.extra_cost) ? money(b.extra_cost) : '—') + (b.cost_src !== 'fixed' ? `<div class="small muted">+ ${esc(tr(BOM_CS[b.cost_src]))}</div>` : '') }, { t: '', h: b => can('stock') ? `<button type="button" class="btn sm" data-bcost="${b.item_id}">${esc(tr('التكلفة المتوقعة'))}</button>` : '' }], boms, { empty: 'لا توجد قوائم مكوّنات بعد', onRow: true })
      + `<p class="muted small">${esc(tr('قائمة المكوّنات تقول ما تستهلكه دفعة واحدة من الصنف. التكلفة الإضافية (عمالة أو تشغيل) سياسة المنشأة وتُحمّل على الصنف المصنّع.'))}</p>`;
    const bomForm = b => { const ls = b ? lines.filter(l => l.bom_id === b.id) : [];
      const row = l => `<div class="row bl" style="gap:6px;margin:4px 0"><select class="bli" style="flex:2">${stockOpts(l && l.item_id)}</select><input class="blq" type="number" min="0.0001" step="0.0001" placeholder="${esc(tr('الكمية'))}" value="${l ? +l.qty : ''}" style="flex:1">
          <input class="bls" type="number" min="0" max="90" step="0.5" placeholder="${esc(tr('هدر %'))}" value="${l && +l.scrap_pct ? +l.scrap_pct : ''}" style="flex:1"><button type="button" class="btn sm blx" aria-label="${esc(tr('حذف'))}">×</button></div>`;
      const d = modal(b ? tr('قائمة مكوّنات') + ' · ' + iname(b.item_id) : tr('قائمة مكوّنات جديدة'), `<div class="fg">${field('الصنف المصنّع', `<select name="item" required ${b ? 'disabled' : ''}>${stockOpts(b && b.item_id)}</select>`, 'wide')}
          ${field('كمية الدفعة', inp('out', b ? +b.output_qty : 1, 'type="number" min="0.001" step="0.001" required'))}${field('تكلفة إضافية للدفعة (عمالة وتشغيل)', inp('extra', b ? +b.extra_cost : 0, 'type="number" min="0" step="0.01"'))}
          ${field('تكلفة مراحل المسار', `<select name="cs">${Object.entries(BOM_CS).map(([k, t]) => opt(k, tr(t), b ? b.cost_src : 'fixed')).join('')}</select>`, 'wide')}</div>
        <h3 style="margin:10px 0 4px">${esc(tr('المكوّنات لكل دفعة'))}</h3><div id="bll">${(ls.length ? ls : [null]).map(row).join('')}</div><button type="button" class="btn sm" id="bla">${esc(tr('+ مكوّن'))}</button>
        ${b ? `<p style="margin-top:12px"><button type="button" class="btn sm danger" id="bdl">${esc(tr('حذف القائمة'))}</button></p>` : ''}`, {
        wide: true, onOk: async f => { const item = b ? b.item_id : f.item;
          const ln = $$('.bl', d).map(r => ({ item: $('.bli', r).value, qty: n0($('.blq', r).value), scrap: n0($('.bls', r).value) })).filter(x => x.item && x.qty > 0);
          await db.rpc('bom_save', { p_company: S.cid, p_item: item, p: { output_qty: n0(f.out) || 1, extra_cost: n0(f.extra), cost_src: f.cs, lines: ln } }); toast(tr('تم الحفظ')); route(); } });
      const bind = () => $$('.blx', d).forEach(x => x.onclick = () => { x.closest('.bl').remove(); });
      $('#bla', d).onclick = () => { $('#bll', d).insertAdjacentHTML('beforeend', row(null)); bind(); }; bind();
      if ($('#bdl', d)) $('#bdl', d).onclick = async () => { try { await db.rpc('bom_delete', { p_company: S.cid, p_item: b.item_id }); d.close(); toast(tr('تم الحذف')); route(); } catch (er) { showErr($('#merr', d), er); } };
    };
    $$('[data-bcost]', page).forEach(x => x.addEventListener('click', e => { e.stopPropagation(); bomCost(x.dataset.bcost); }));
    bindRows(page, boms, b => bomForm(b)); $('#mbn', page).onclick = () => bomForm(null);
    return;
  }
  if (t === 'mo') {
    const mos = await db.get('production_orders', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 300 });
    page.innerHTML = head + tbl([{ t: 'الرقم', h: o => `<span class="num">${esc(o.no)}</span>` }, { t: 'الصنف', h: o => `<span data-nt>${esc(iname(o.item_id))}</span>${o.batch ? `<div class="small muted num">${esc(batchName(o))}</div>` : ''}` }, { t: 'الكمية', r: 1, h: o => `<span class="num">${+o.qty}</span>` },
      { t: 'التاريخ', h: o => fdate(o.done_on || o.planned_date) }, { t: 'الحالة', h: o => stB(MO_ST, o.status) },
      { t: 'تكلفة الوحدة', r: 1, h: o => o.total_cost != null ? money(r2(o.total_cost / o.qty)) : '—' },
      { t: '', h: o => { const B = (k, t, c) => `<button type="button" class="btn sm ${c || ''}" data-${k}="${o.id}">${esc(tr(t))}</button> `, st = o.status; return !can('stock') ? '' : (st === 'planned' ? B('mok8', 'تأكيد', 'pri') : '') + (['open', 'in_progress'].includes(st) ? B('moc', 'إنهاء', 'pri') : '') + (st === 'open' ? B('mos', 'بدء') : '') + (['planned', 'open'].includes(st) ? B('moe', 'تعديل') : '') + (['open', 'in_progress', 'done'].includes(st) ? B('mop', 'المراحل والوقت') + `<a class="btn sm" href="#/mfgexec/${o.id}">${esc(tr('التنفيذ'))}</a> ` : '') + (st === 'done' ? B('mol', 'إقفال') : '') + (['planned', 'open', 'in_progress'].includes(st) ? B('mox', 'إلغاء') : ''); } }], mos, { empty: 'لا توجد أوامر إنتاج' });
    $('#mon', page).onclick = () => moForm(); const by = id => mos.find(x => x.id === id), step = (sel, k, to) => $$(sel, page).forEach(b => b.onclick = () => busy(b, async () => { try { await db.rpc('mo_step', { p_id: b.dataset[k], p_to: to }); route(); } catch (e) { toast(e.message); } }));
    step('[data-mok8]', 'mok8', 'open'); step('[data-mos]', 'mos', 'in_progress'); step('[data-mol]', 'mol', 'closed');
    $$('[data-moe]', page).forEach(b => b.onclick = () => moForm(null, null, by(b.dataset.moe))); $$('[data-mop]', page).forEach(b => b.onclick = () => moOps(by(b.dataset.mop), iname(by(b.dataset.mop).item_id)));
    $$('[data-mox]', page).forEach(b => b.onclick = () => modal(tr('إلغاء أمر الإنتاج'), `<p>${esc(tr('يُلغى الأمر دون أي حركة على المخزون.'))}</p>`, { ok: 'إلغاء الأمر', onOk: async () => { await db.rpc('mo_cancel', { p_id: b.dataset.mox }); route(); } }));
    $$('[data-moc]', page).forEach(b => b.onclick = async () => { if (typeof mfgPlain === 'function' && !mfgPlain(mos.find(x => x.id === b.dataset.moc))) { location.hash = '#/mfgexec/' + b.dataset.moc; return; }   // 0325: issues, receipts in parts, by-products → execution
      const o = mos.find(x => x.id === b.dataset.moc), need = await db.rpc('mo_needs', { p_id: o.id }), it8 = im[o.item_id] || {}, exp = need.filter(x => x.track_expiry), bats = {}; for (const x of exp) bats[x.item_id] = (await db.rpc('batch_list', { p_company: S.cid, p_item: x.item_id, p_wh: o.warehouse_id }).catch(() => [])).filter(z => !z.expiry || z.expiry >= today());
      const short = need.filter(x => n0(x.available) < n0(x.need));
      const dm = modal(tr('إنهاء أمر الإنتاج') + ' ' + o.no, `<p><b data-nt>${esc(iname(o.item_id))}</b> × <span class="num">${+o.qty}</span></p>
        ${tbl([{ t: 'المكوّن', h: x => `<span data-nt>${esc(x.name)}</span>` }, { t: 'المطلوب', r: 1, h: x => `<span class="num">${+x.need}</span> ${esc(uN(x.unit) || '')}` },
          { t: 'المتوفر في المستودع', r: 1, h: x => `<span class="num ${n0(x.available) < n0(x.need) ? 'bad' : ''}">${+x.available}</span>` }, { t: 'التكلفة التقديرية', r: 1, h: x => money(r2(n0(x.need) * n0(x.avg_cost))) }], need, {})}
        ${short.length ? `<p class="bad small">${esc(tr('لا يكفي المخزون من بعض المكوّنات، اشترها أو حوّلها للمستودع أولا.'))}</p>` : ''}
        ${exp.length ? `<details style="margin:8px 0"><summary>${esc(tr('اختيار دفعات المواد (وإلا يُصرف الأقرب انتهاء)'))}</summary>${exp.map(x => `<div class="small" style="margin-top:8px"><b>${esc(uN(x.name))}</b> · ${esc(tr('المطلوب'))} <span class="num">${+x.need}</span></div>${(bats[x.item_id] || []).map(z => `<label class="row small" style="gap:8px;margin:4px 0"><input type="number" min="0" max="${+z.qty}" step="0.001" data-ub="${x.item_id}" data-b="${esc(z.batch)}" data-x="${z.expiry || ''}" style="width:100px"> <span class="num">${esc(batchName(z))}</span> · ${esc(tr('المتوفر'))} <span class="num">${qtyTxt(z.qty)}</span></label>`).join('') || `<div class="small bad">${esc(tr('لا توجد دفعة صالحة'))}</div>`}`).join('')}</details>` : ''}
        <div class="fg">${field('تاريخ التنفيذ', `<input type="date" name="d" value="${today()}" max="${today()}">`)}${field('رقم دفعة المنتج', inp('batch', o.batch || o.no, 'dir="ltr" maxlength="60"'))}${it8.track_expiry ? field('تاريخ انتهاء المنتج', `<input type="date" name="expiry" value="${o.expiry || (it8.shelf_days ? addDays(today(), it8.shelf_days) : '')}" required>`) : ''}</div>
        <p class="muted small">${esc(tr('تُصرف المكوّنات بتكلفتها ويدخل الصنف المصنّع بها مضافا إليها التكلفة الإضافية وتكلفة المراحل.'))}</p>`, {
        ok: 'إنهاء', onOk: async f => { const use = {}; $$('[data-ub]', dm).forEach(i => { if (+i.value > 0) (use[i.dataset.ub] = use[i.dataset.ub] || []).push({ batch: i.dataset.b, expiry: i.dataset.x || null, qty: +i.value }); }); if (it8.track_expiry && !f.expiry) throw new Error(tr('أدخل تاريخ صلاحية المنتج، أو مدة صلاحيته في بطاقة الصنف'));
          const r = await db.rpc('mo_complete', { p_id: o.id, p_date: f.d, p_batch: f.batch || null, p_expiry: f.expiry || null, p_use: Object.keys(use).length ? use : null }); toast(tr('تم الإنتاج') + ' · ' + tr('تكلفة الوحدة') + ' ' + money(r.unit_cost)); route(); } }); });
    return;
  }
  // the materials plan
  const [rows, sups] = await Promise.all([db.rpc('mrp_plan', { p_company: S.cid }), can('purch') ? db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.supplier', order: 'name', select: 'id,name' }).catch(() => []) : []]);
  const mk = rows.filter(r => r.make), buy = rows.filter(r => !r.make);
  const cols = (k) => [{ t: 'الصنف', h: r => `<b data-nt>${esc(r.name)}</b> <span class="muted small num">${esc(r.code || '')}</span>` }, { t: 'المتوفر', r: 1, h: r => `<span class="num">${+r.on_hand}</span>` },
    { t: 'أوامر البيع', r: 1, h: r => `<span class="num">${+r.demand}</span>` }, { t: 'للتصنيع', r: 1, h: r => n0(r.dependent) ? `<span class="num">${+r.dependent}</span>` : '—' },
    { t: 'حد إعادة الطلب', r: 1, h: r => n0(r.reorder_level) ? `<span class="num">${+r.reorder_level}</span>` : '—' }, { t: 'قادم', r: 1, h: r => n0(r.incoming) ? `<span class="num">${+r.incoming}</span>` : '—' },
    { t: k === 'make' ? 'المقترح تصنيعه' : 'المقترح شراؤه', r: 1, h: r => `<b class="num">${+r.suggest}</b> ${esc(uN(r.unit) || '')}` },
    { t: '', h: r => k === 'make' ? (can('stock') ? `<button type="button" class="btn sm pri" data-mk="${r.item_id}" data-q="${r.suggest}">${esc(tr('أمر إنتاج'))}</button>` : '')
      : (can('purch') ? `<label class="row small" style="gap:4px"><input type="checkbox" data-buy="${r.item_id}" checked style="width:auto"></label>` : '') }];
  page.innerHTML = head + `<div class="card"><h2>${esc(tr('يلزم تصنيعه'))}</h2>${tbl(cols('make'), mk, { empty: 'لا يلزم تصنيع شيء الآن' })}</div>
    <div class="card"><div class="row" style="justify-content:space-between;gap:8px;flex-wrap:wrap;align-items:center"><h2 style="margin:0">${esc(tr('يلزم شراؤه'))}</h2>
      ${can('purch') && buy.length ? `<button type="button" class="btn sm pri" id="mpo">${esc(tr('أمر شراء للمحدد'))}</button>` : ''}</div>${tbl(cols('buy'), buy, { empty: 'لا يلزم شراء شيء الآن' })}</div>
    <p class="muted small">${esc(tr('الحاجة = أوامر البيع المفتوحة غير المسلّمة + ما تحتاجه أوامر التصنيع المقترحة + حد إعادة الطلب − المتوفر − القادم (أوامر شراء لم تُستلم وأوامر إنتاج مفتوحة). كمية الشراء لا تقل عن كمية إعادة الطلب للصنف.'))}</p>`;
  $$('[data-mk]', page).forEach(b => b.onclick = () => moForm(b.dataset.mk, b.dataset.q));
  if ($('#mpo', page)) $('#mpo', page).onclick = () => { const pick = buy.filter(r => { const c = $(`[data-buy="${r.item_id}"]`, page); return c && c.checked; });
    if (!pick.length) return toast(tr('حدد صنفا واحدا على الأقل'));
    const hint = (pick.find(r => r.supplier_hint) || {}).supplier_hint;
    modal(tr('أمر شراء من خطة المواد'), `<div class="fg">${field('المورد', `<select name="party" required>${sups.map(s => opt(s.id, uN(s.name), hint)).join('')}</select>`, 'wide')}</div>
      ${tbl([{ t: 'الصنف', h: r => `<span data-nt>${esc(r.name)}</span>` }, { t: 'الكمية', r: 1, h: r => `<span class="num">${+r.suggest}</span>` }, { t: 'سعر الوحدة', h: r => `<input type="number" min="0" step="0.01" name="p_${r.item_id}" style="width:110px" required>` }], pick, {})}
      <p class="muted small">${esc(tr('يُنشأ أمر الشراء مفتوحا لتراجعه وترسله للمورد.'))}</p>`, {
      wide: true, onOk: async f => { if (!f.party) throw new Error(tr('اختر المورد'));
        const id = await db.rpc('po_save_wh', { p_company: S.cid, p_doc: { party: f.party, date: today(), note: tr('من خطة المواد'), lines: pick.map(r => ({ item: r.item_id, qty: +r.suggest, price: n0(f['p_' + r.item_id]) })) } });
        toast(tr('أُنشئ أمر الشراء')); location.hash = '#/porders/' + id; } }); };
};

/* 0308: the expected cost of a product through every level of its bill of materials, before it is made */
async function bomCost(item) {
  const draw = async (qty, basis) => { const r = await db.rpc('bom_cost', { p_company: S.cid, p_item: item, p_qty: qty, p_basis: basis }), mg = n0(r.sale_price) > 0 ? Math.round((1 - r.unit_cost / r.sale_price) * 100) : null;
    const rows = []; const walk = (x, lv) => x.lines.forEach(l => { rows.push([l, lv]); walk(l, lv + 1); if (l.made) { if (n0(l.extra)) rows.push([{ name: tr('تكلفة إضافية') + ' · ' + l.name, total: l.extra, note: 1 }, lv + 1]); if (l.cost_src !== 'fixed' && n0(l.routing)) rows.push([{ name: tr('المراحل') + ' · ' + l.name, total: l.routing, note: 1 }, lv + 1]); } }); walk(r, 0);
    return `<p><b>${esc(uN(r.name))}</b> × <span class="num">${qtyTxt(r.qty)}</span></p><div class="grid"><div class="card kpi"><div class="muted small">${esc(tr('تكلفة الوحدة المتوقعة'))}</div><b class="num">${money(r2(r.unit_cost))}</b></div>${r.last_unit != null ? `<div class="card kpi"><div class="muted small">${esc(tr('آخر إنتاج'))}</div><b class="num">${money(r2(r.last_unit))}</b></div>` : ''}${n0(r.stock_unit) ? `<div class="card kpi"><div class="muted small">${esc(tr('في المخزون الآن'))}</div><b class="num">${money(r2(r.stock_unit))}</b></div>` : ''}${mg != null ? `<div class="card kpi"><div class="muted small">${esc(tr('هامش على سعر البيع'))}</div><b class="num ${mg < 0 ? 'bad' : ''}">${mg}%</b></div>` : ''}</div>
      ${r.missing ? `<div class="note bad">${esc(tr('مادة أو أكثر بلا تكلفة: لم تُشترَ من قبل ولا سعر شراء في بطاقتها'))}</div>` : ''}
      ${tbl([{ t: 'المادة أو المرحلة', h: ([l, lv]) => `<span style="padding-inline-start:${lv * 18}px" class="${l.note ? 'muted' : ''}">${l.made ? '▾ ' : ''}${esc(uN(l.name))}</span>${l.missing && !l.made ? ' ' + bdg('بلا تكلفة', 'bad') : ''}` }, { t: 'الكمية', r: 1, h: ([l]) => l.note ? '' : qtyTxt(l.qty) + ' ' + esc(uN(l.unit) || '') }, { t: 'تكلفة الوحدة', r: 1, h: ([l]) => l.note ? '' : money(r2(l.unit_cost)) }, { t: 'الإجمالي', r: 1, h: ([l]) => money(r2(l.total)) }], rows)}
      <div class="dtot"><div><span>${esc(tr('المواد'))}</span><b class="num">${money(r2(r.materials))}</b></div><div><span>${esc(tr('التكلفة الإضافية'))}</span><b class="num">${money(r2(r.extra))}</b></div><div><span>${esc(tr('المراحل'))}${r.cost_src === 'fixed' ? ' (' + esc(tr('للمعلومة، لا تُحمّل')) + ')' : ''}</span><b class="num">${money(r2(r.routing))}</b></div><div class="dtt"><span>${esc(tr('الإجمالي'))}</span><b class="num">${money(r2(r.total))}</b></div></div>`; };
  let html; try { html = await draw(1, 'avg'); } catch (e) { return toast(e.message); }
  const d = modal(tr('التكلفة المتوقعة'), `<div class="row" style="gap:8px;flex-wrap:wrap;align-items:flex-end;margin-bottom:8px">${field('الكمية', '<input type="number" id="bcq" value="1" min="0.001" step="0.001" style="width:110px">')}${field('سعر المواد', `<select id="bcb">${opt('avg', tr('متوسط المخزون'))}${opt('last', tr('آخر شراء'))}${opt('std', tr('التكلفة المعيارية'))}</select>`)}</div><div id="bcx">${html}</div>${has('owner', 'admin', 'finance') ? `<button type="button" class="btn sm" id="bcs8">${esc(tr('اعتمادها تكلفة معيارية للصنف'))}</button>` : ''}`, { wide: true });
  if ($('#bcs8', d)) $('#bcs8', d).onclick = async () => { const r = await db.rpc('bom_cost', { p_company: S.cid, p_item: item, p_qty: +$('#bcq', d).value || 1, p_basis: $('#bcb', d).value });
    modal(tr('تكلفة معيارية') + ' · ' + uN(r.name), `<div class="fg">${field('التكلفة المعيارية للوحدة', inp('v', +(+r.unit_cost).toFixed(4), 'type="number" min="0.0001" step="0.0001" required'))}${field('السبب', inp('r', tr('من التكلفة المتوقعة'), 'required maxlength="300"'), 'wide')}</div><p class="small muted">${esc(tr('يُعاد تقييم الموجود من الصنف بقيد على حساب 5180، ويُقيد بعدها كل فرق عنها.'))}</p>`,
      { onOk: async f => { await db.rpc('cost_method_set', { p_company: S.cid, p_method: 'std', p_items: [item], p_std: +f.v, p_reason: f.r }); toast(tr('تم الحفظ')); route(); } }); };
  const go = async () => { if (!(+$('#bcq', d).value > 0)) return; try { $('#bcx', d).innerHTML = await draw(+$('#bcq', d).value, $('#bcb', d).value); } catch (e) { toast(e.message); } }; $('#bcq', d).onchange = go; $('#bcb', d).onchange = go;
}
/* 0308: the steps of an order — its check points, who worked and for how long */
async function moOps(o, name) {
  const [ops, em, ss] = await Promise.all([db.rpc('mo_ops', { p_mo: o.id }), namesMap().catch(() => ({})), supSet()]), live = Object.values(em).filter(e => !e.end_date || e.end_date >= today()), op = ['open', 'in_progress', 'done'].includes(o.status);
  if (!ops.length) return modal(o.no + ' · ' + name, `<p class="muted">${esc(tr('لا مسار لهذا الصنف'))} <a href="#/workcenters">${esc(tr('مراكز العمل ومسارات التصنيع'))}</a></p>`);
  const QS = { none: ['لم يُفحص', 'wait'], pass: ['اجتاز', 'ok'], partial: ['اجتاز جزئيا', 'ok'], fail: ['لم يجتز', 'bad'] };
  const d = modal(o.no + ' · ' + name, `${ops.map(x => `<div class="card" style="margin-bottom:10px"><div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:6px"><b><span class="num">${x.seq}.</span> ${esc(uN(x.name))} <span class="small muted">${esc(x.center)}</span></b><span class="small">${esc(tr('مخطط'))} <span class="num">${+x.planned_min}</span> · ${esc(tr('فعلي'))} <b class="num ${+x.actual_min > +x.planned_min ? 'bad' : ''}">${+x.actual_min}</b> ${esc(tr('دقيقة'))}</span></div>
      ${x.qc ? `<div class="small" style="margin:6px 0">${esc(tr('نقطة فحص'))}: ${stB(QS, x.qc_status)}${op && o.status !== 'done' ? ` <button type="button" class="btn sm" data-qs="${x.step}">${esc(tr('فحص'))}</button>` : ''}</div>` : ''}
      ${x.logs.map(l => `<div class="small row" style="gap:8px;${l.void ? 'text-decoration:line-through;opacity:.6' : ''}"><span class="num">${+l.min}</span> ${esc(tr('دقيقة'))} · ${esc(uT(l.emp) || l.by || '')} · ${fdate(l.on)}${l.note ? ' · ' + esc(uN(l.note)) : ''}${op && !l.void && o.status !== 'done' ? `<button type="button" class="btn sm" data-lv="${l.id}" aria-label="${esc(tr('إلغاء السطر'))}">×</button>` : ''}</div>`).join('')}</div>`).join('')}
    ${op ? `<h3>${esc(tr('تسجيل وقت'))}</h3><div class="fg">${field('المرحلة', `<select name="st">${ops.map(x => opt(x.step, x.seq + '. ' + uN(x.name))).join('')}</select>`)}${field('الموظف' , `<select name="em"><option value="">${ss.labor_basis === 'wage' ? '' : '—'}</option>${live.map(e => opt(e.id, uT(e.full_name))).join('')}</select>`)}${field('الدقائق', inp('mn', '', 'type="number" min="1" max="1440" step="1" inputmode="numeric"'))}${field('التاريخ', `<input type="date" name="on" value="${today()}" max="${today()}">`)}${field('ملاحظة', inp('nt', '', 'maxlength="200"'), 'wide')}</div>` : ''}`,
    { wide: true, ok: 'تسجيل الوقت', onOk: op ? async f => { if (!(+f.mn > 0)) throw new Error(tr('اكتب الدقائق')); await db.rpc('mo_op_log', { p_mo: o.id, p_step: f.st, p_minutes: +f.mn, p_note: f.nt || null, p_emp: f.em || null, p_date: f.on }); toast(tr('تم الحفظ')); route(); } : null });
  $$('[data-lv]', d).forEach(b => b.onclick = () => modal(tr('إلغاء السطر'), field('السبب', inp('r', '', 'required maxlength="200"')), { ok: 'إلغاء السطر', onOk: async f => { await db.rpc('mo_op_void', { p_log: +b.dataset.lv, p_reason: f.r }); setTimeout(() => moOps(o, name), 0); } }));
  $$('[data-qs]', d).forEach(b => b.onclick = async () => { const x = ops.find(y => y.step === b.dataset.qs), [tp] = await db.get('qc_templates', { id: 'eq.' + x.qc }); if (!tp) return toast(tr('النموذج غير موجود'));
    const q = modal(tr('فحص') + ' · ' + uN(x.name), `<p class="small muted">${esc(tr('علّم البنود المطابقة'))}</p>${tp.checks.map((c, i) => `<label class="row small" style="gap:6px"><input type="checkbox" data-qr="${i}" style="width:auto" checked> ${esc(c)}</label>`).join('')}${field('ملاحظة', inp('n', '', 'maxlength="1000"'))}`, { ok: 'حفظ الفحص', onOk: async f => {
      await db.rpc('qc_save', { p_company: S.cid, p: { kind: 'production', ref: o.id, label: o.no, item: o.item_id, step: x.step, template: tp.id, checked: 1, rejected: $$('[data-qr]', q).some(c => !c.checked) ? 1 : 0, results: tp.checks.map((c, i) => ({ check: c, ok: $(`[data-qr="${i}"]`, q).checked })), note: f.n || '' } }); toast(tr('حُفظ الفحص')); setTimeout(() => moOps(o, name), 0); } }); });
}
