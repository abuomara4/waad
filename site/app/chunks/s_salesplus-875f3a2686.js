void 's';
VIEWS['#/variants'] = async (page, arg) => {
if (!can('items') && !can('stock')) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
const [tps, allItems, st] = await Promise.all([db.get('item_templates', { company_id: 'eq.' + S.cid, order: 'code' }),
db.get('items', { company_id: 'eq.' + S.cid, select: 'id,code,name,barcode,sale_price,template_id,attrs,active', order: 'code' }),
typeof stockLevels === 'function' ? stockLevels().catch(() => ({})) : {}]);
const items = allItems.filter(i => i.template_id);
const onHand = id => { const v = st && (st[id] != null ? st[id] : null); return v == null ? 0 : n0(typeof v === 'object' ? (v.qty ?? v.on_hand ?? 0) : v); };
if (arg) {
const t = tps.find(x => x.id === arg); if (!t) { page.innerHTML = '<div class="err">غير موجود</div>'; return; }
const vs = items.filter(i => i.template_id === t.id), at = t.attrs || [];

const grid = at.length === 2 ? `<div class="tw"><table><thead><tr><th>${esc(uN(at[0].name))} \\ ${esc(uN(at[1].name))}</th>${at[1].values.map(v => `<th class="r">${esc(v)}</th>`).join('')}<th class="r">${esc(tr('الإجمالي'))}</th></tr></thead><tbody>
      ${at[0].values.map(a => { const row = at[1].values.map(b => vs.find(i => i.attrs && i.attrs[at[0].name] === a && i.attrs[at[1].name] === b));
return `<tr><td><b>${esc(a)}</b></td>${row.map(i => `<td class="r num">${i ? onHand(i.id) : '—'}</td>`).join('')}<td class="r num"><b>${row.reduce((s, i) => s + (i ? onHand(i.id) : 0), 0)}</b></td></tr>`; }).join('')}</tbody></table></div>` : '';
page.innerHTML = `<div class="head"><div><a href="#/variants" class="small back">${esc(tr('الأصناف بمتغيرات'))}</a><h1>${esc(uN(t.name))} <span class="muted num">${esc(t.code)}</span></h1>
        <div class="muted">${at.map(a => esc(uN(a.name)) + ': ' + a.values.map(esc).join('، ')).join(' · ')}</div></div><div class="row"><button class="btn" id="vadd">${esc(tr('إضافة قيم'))}</button></div></div>
      ${grid ? `<div class="card"><h2>${esc(tr('المخزون حسب المتغير'))}</h2>${grid}</div>` : ''}
      <div class="card">${tbl([{ t: 'الرمز', h: i => `<span class="num">${esc(i.code)}</span>` }, { t: 'المتغير', h: i => Object.values(i.attrs || {}).map(esc).join(' / ') }, { t: 'الباركود', h: i => `<span class="num">${esc(i.barcode || '—')}</span>` },
{ t: 'السعر', r: 1, h: i => money(i.sale_price) }, { t: 'المتوفر', r: 1, h: i => `<span class="num">${onHand(i.id)}</span>` }], vs)}</div>
      <p class="muted small">${esc(tr('كل متغير صنف مستقل في الفواتير ونقطة البيع والمخزون؛ عدّل سعره أو باركوده من شاشة الأصناف.'))}</p>`;
$('#vadd', page).onclick = () => variantDialog(t);
return;
}
page.innerHTML = `<div class="head"><div><a href="#/items" class="small back">${esc(tr('الأصناف والمخزون'))}</a><h1>${esc(tr('الأصناف بمتغيرات'))}</h1><div class="muted">${esc(tr('صنف واحد بمقاسات وألوان: كل تركيبة صنف مستقل برمزه وباركوده وسعره ومخزونه.'))}</div></div>
      ${can('items') ? `<button class="btn pri" id="vnew">${esc(tr('+ صنف بمتغيرات'))}</button>` : ''}</div>
    <div class="card">${tbl([{ t: 'الرمز', h: t => `<span class="num">${esc(t.code)}</span>` }, { t: 'الصنف', k: 'name' }, { t: 'الخصائص', h: t => (t.attrs || []).map(a => esc(uN(a.name)) + ' (' + a.values.length + ')').join(' × ') },
{ t: 'المتغيرات', r: 1, h: t => `<span class="num">${items.filter(i => i.template_id === t.id).length}</span>` },
{ t: 'المتوفر', r: 1, h: t => `<span class="num">${items.filter(i => i.template_id === t.id).reduce((s, i) => s + onHand(i.id), 0)}</span>` }], tps, { onRow: true, empty: 'لا توجد أصناف بمتغيرات بعد' })}</div>`;
bindRows(page, tps, t => location.hash = '#/variants/' + t.id);
if ($('#vnew', page)) $('#vnew', page).onclick = () => variantDialog(null);
};
function variantDialog(t) {
const at = (t && t.attrs) || [{ name: tr('المقاس'), values: ['S', 'M', 'L', 'XL'] }, { name: tr('اللون'), values: [] }];
const row = (a, i) => `<div class="fg" style="margin:0">${field(tr('الخاصية') + ' ' + (i + 1), inp('an' + i, a ? a.name : '', 'maxlength="30"'))}${field('القيم، تفصل بينها فاصلة', inp('av' + i, a ? a.values.join('، ') : '', 'maxlength="400"'), 'wide')}</div>`;
const d = modal(t ? tr('إضافة قيم') + ': ' + uN(t.name) : tr('صنف بمتغيرات'), `<div class="fg">${field('رمز الصنف الأساسي', inp('code', t ? t.code : '', `required maxlength="20" dir="ltr" ${t ? 'readonly' : ''}`))}${field('اسم الصنف', inp('name', t ? t.name : '', 'required maxlength="120"'))}
      ${field('الاسم بالإنجليزية', inp('name_en', t ? t.name_en || '' : '', 'dir="ltr" maxlength="120"'))}${t ? '' : field('سعر البيع', inp('price', '', 'type="number" min="0" step="0.01" required'))}
      ${t ? '' : field('التصنيف', inp('cat', '', 'maxlength="60"'))}${t ? '' : field('النوع', `<select name="type">${opt('stock', tr('مخزني'))}${opt('service', tr('خدمة'))}</select>`)}</div>
    ${[0, 1, 2].map(i => row(at[i], i)).join('')}<p class="small" id="vcnt" role="status"></p>
    <p class="muted small">${esc(tr('مثال: المقاس = S، M، L، واللون = أبيض، أسود → 6 أصناف. التركيبات الموجودة لا تتكرر.'))}</p>`, {
wide: true, onOk: async f => {
const attrs = [0, 1, 2].map(i => ({ name: (f['an' + i] || '').trim(), values: [...new Set((f['av' + i] || '').split(/[,،]/).map(x => x.trim()).filter(Boolean))] })).filter(a => a.name && a.values.length);
if (!attrs.length) throw new Error(tr('أدخل خاصية واحدة على الأقل بقيمها'));
const r = await db.rpc('variants_generate', { p_company: S.cid, p_doc: { code: f.code, name: f.name, name_en: f.name_en || null, sale_price: f.price || (t ? null : 0), category: f.cat || null, type: f.type || 'stock', attrs } });
cache.items = null; toast(tr('أُنشئت المتغيرات') + ': ' + r.created); location.hash = '#/variants/' + r.template; route();
} });
const cnt = () => { const f = formData($('#mform', d)); const n = [0, 1, 2].map(i => ((f['an' + i] || '').trim() ? (f['av' + i] || '').split(/[,،]/).map(x => x.trim()).filter(Boolean).length : 0)).filter(Boolean).reduce((a, b) => a * b, 1);
$('#vcnt', d).textContent = tr('عدد المتغيرات') + ': ' + n; };
$('#mform', d).addEventListener('input', cnt); cnt();   
}
VIEWS['#/promos'] = async page => {
if (!has('owner', 'admin', 'finance')) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
const [rows, uses, items] = await Promise.all([db.get('pos_promos', { company_id: 'eq.' + S.cid, order: 'created_at.desc' }), db.get('pos_promo_uses', { company_id: 'eq.' + S.cid, select: 'promo_id' }).catch(() => []),
db.get('items', { company_id: 'eq.' + S.cid, active: 'neq.false', select: 'id,code,name,category', order: 'name' })]);
const used = id => uses.filter(u => u.promo_id === id).length, cats = [...new Set(items.map(i => i.category).filter(Boolean))];
const live = p => p.active && (!p.starts || p.starts <= today()) && (!p.ends || p.ends >= today()) && (p.max_uses == null || used(p.id) < p.max_uses);
page.innerHTML = `<div class="head"><div><h1>${esc(tr('العروض والكوبونات'))}</h1><div class="muted">${esc(tr('خصم تلقائي في نقطة البيع على أصناف أو تصنيف لفترة، وكوبونات يكتبها الكاشير. حد خصم الكاشير يُضاف فوق العرض فقط.'))}</div></div>
      <button class="btn pri" id="pnew">${esc(tr('+ عرض أو كوبون'))}</button></div>
    <div class="card">${tbl([{ t: 'العرض', h: p => esc(uN(p.name)) + (p.kind === 'coupon' ? ` <span class="badge num">${esc(p.code)}</span>` : '') }, { t: 'النوع', h: p => esc(tr(p.kind === 'coupon' ? 'كوبون' : 'تلقائي')) },
{ t: 'الخصم', r: 1, h: p => `<span class="num">${+p.pct}%</span>` }, { t: 'يشمل', h: p => p.item_ids ? esc(arCount(p.item_ids.length, 'صنف')) : p.category ? esc(uN(p.category)) : esc(tr('كل الأصناف')) },
{ t: 'الفترة', h: p => `<span class="num">${p.starts ? fdate(p.starts) : '…'} – ${p.ends ? fdate(p.ends) : '…'}</span>` }, { t: 'الاستخدام', r: 1, h: p => `<span class="num">${used(p.id)}${p.max_uses ? ' / ' + p.max_uses : ''}</span>` },
{ t: 'الحالة', h: p => live(p) ? `<span class="badge ok">${esc(tr('ساري'))}</span>` : `<span class="badge">${esc(tr('غير ساري'))}</span>` }], rows, { onRow: true, empty: 'لا توجد عروض' })}</div>`;
const form = p => modal(p ? uN(p.name) : tr('عرض أو كوبون'), `<div class="fg">${field('الاسم', inp('name', p ? p.name : '', 'required maxlength="80"'))}${field('النوع', `<select name="kind" id="pk">${opt('auto', tr('تلقائي في نقطة البيع'), p ? p.kind : 'auto')}${opt('coupon', tr('كوبون برمز'), p ? p.kind : 'auto')}</select>`)}
      <div id="pcw">${field('رمز الكوبون', inp('code', p ? p.code || '' : '', 'maxlength="20" dir="ltr" style="text-transform:uppercase"'))}</div>${field('نسبة الخصم %', inp('pct', p ? p.pct : '', 'type="number" min="0.5" max="100" step="0.5" required'))}
      ${field('يشمل', `<select name="scope" id="psc2">${opt('all', tr('كل الأصناف'), p ? (p.item_ids ? 'items' : p.category ? 'cat' : 'all') : 'all')}${opt('cat', tr('تصنيف'), p ? (p.item_ids ? 'items' : p.category ? 'cat' : 'all') : 'all')}${opt('items', tr('أصناف محددة'), p ? (p.item_ids ? 'items' : p.category ? 'cat' : 'all') : 'all')}</select>`)}
      <div id="pcat">${field('التصنيف', `<select name="cat">${cats.map(c => opt(c, c, p && p.category)).join('')}</select>`)}</div>
      <div id="pits" class="wide">${field('الأصناف', `<select name="items" multiple size="6">${items.map(i => `<option value="${i.id}" ${p && p.item_ids && p.item_ids.includes(i.id) ? 'selected' : ''}>${esc(i.code + ' · ' + uN(i.name))}</option>`).join('')}</select>`)}</div>
      ${field('من', `<input type="date" name="starts" value="${esc(p && p.starts || '')}">`)}${field('إلى', `<input type="date" name="ends" value="${esc(p && p.ends || '')}">`)}
      <div class="cpo">${field('حد أدنى للمشتريات', inp('min', p ? p.min_total : 0, 'type="number" min="0" step="0.01"'))}</div><div class="cpo">${field('عدد مرات الاستخدام (فارغ = بلا حد)', inp('max', p ? p.max_uses || '' : '', 'type="number" min="1"'))}</div>
      ${field('الحالة', `<select name="active">${opt('true', tr('مفعّل'), String(p ? p.active : true))}${opt('false', tr('موقوف'), String(p ? p.active : true))}</select>`)}</div>`, {
onOk: async (f, d) => {
const sel = [...d.querySelector('[name=items]').selectedOptions].map(o => o.value);
const row = { company_id: S.cid, name: f.name, kind: f.kind, code: f.kind === 'coupon' ? (f.code || '').toUpperCase().replace(/\s/g, '') : null, pct: +f.pct,
item_ids: f.scope === 'items' ? (sel.length ? sel : null) : null, category: f.scope === 'cat' ? (f.cat || null) : null, starts: f.starts || null, ends: f.ends || null,
min_total: f.kind === 'coupon' ? +f.min || 0 : 0, max_uses: f.kind === 'coupon' && f.max ? +f.max : null, active: f.active === 'true' };
if (f.kind === 'coupon' && !/^[0-9A-Z_-]{3,20}$/.test(row.code)) throw new Error(tr('رمز الكوبون من 3 إلى 20 حرفا إنجليزيا أو رقما'));
if (f.scope === 'items' && !sel.length) throw new Error(tr('اختر الأصناف'));
if (p) await db.upd('pos_promos', { id: 'eq.' + p.id }, row); else await db.ins('pos_promos', row);
toast(tr('تم الحفظ')); route();
} });
const sync = d => { const k = d.querySelector('[name=kind]').value, sc = d.querySelector('[name=scope]').value;
$('#pcw', d).hidden = k !== 'coupon'; $$('.cpo', d).forEach(x => x.hidden = k !== 'coupon'); $('#pcat', d).hidden = sc !== 'cat'; $('#pits', d).hidden = sc !== 'items'; };
const open = p => { const d = form(p); $('#mform', d).addEventListener('change', () => sync(d)); sync(d); };
$('#pnew', page).onclick = () => open(null);
bindRows(page, rows, p => open(p));
};
VIEWS['#/purchappr'] = async page => {
const rows = await db.rpc('purchase_approvals', { p_company: S.cid }), c = S.company || {}, mh = {}; (await db.get('purchase_bills', { company_id: 'eq.' + S.cid, appr: 'eq.pending', match_hold: 'is.true', select: 'id,match_note' }).catch(() => [])).forEach(b => mh[b.id] = b.match_note);   

const ap = ((await db.rpc('appr_inbox', { p_company: S.cid }).catch(() => [])) || []).filter(x => ['purchase_order', 'purchase_bill'].includes(x.doc_type || x.type));
if (!has('owner', 'admin', 'finance') && !rows.length && !ap.length) { page.innerHTML = `<div class="note">${esc(tr('لا شيء بانتظار اعتمادك'))}</div>`; return; }
page.innerHTML = `<div class="head"><div><h1>${esc(tr('اعتماد المشتريات'))}</h1><div class="muted">${esc(tr('أوامر الشراء وفواتير الموردين التي تتجاوز الحد تنتظر اعتماد المالك أو الإدارة أو المالية قبل الاستلام أو الدفع.'))}</div></div>
      ${can('purch') || has('owner', 'admin', 'finance') ? `<a class="btn" id="plm" href="#/purchmatrix">${esc(tr('حدود الاعتماد وقواعده'))}</a>` : ''}</div>
    <p class="muted small">${esc(tr('أوامر الشراء فوق'))}: <b>${c.po_approve_above == null ? esc(tr('بدون اعتماد')) : money(c.po_approve_above)}</b> · ${esc(tr('فواتير الموردين فوق'))}: <b>${c.bill_approve_above == null ? esc(tr('بدون اعتماد')) : money(c.bill_approve_above)}</b>${c.po_split_days ? ` · ${esc(tr('تجميع أوامر المورد خلال'))}: <b>${c.po_split_days} ${esc(tr('يوم'))}</b>` : c.po_split_set ? ` · ${esc(tr('تجميع أوامر المورد'))}: <b>${esc(tr('بلا تجميع'))}</b>` : ''}</p>
    ${c.po_approve_above != null && !c.po_split_set ? `<div class="note">${esc(tr('لم تختر بعد تجميع أوامر المورد الواحد: بدونه يمكن تجزئة الشراء إلى أوامر تحت حد الاعتماد. اختر مدة بالأيام أو «بلا تجميع» من «حدود الاعتماد».'))}</div>` : ''}
    <div class="card">${tbl([{ t: 'المستند', h: x => esc(tr(x.kind === 'po' ? 'أمر شراء' : 'فاتورة مورد')) + (x.kind === 'po' ? ` <a href="#/porders/${x.id}" class="num">${esc(x.no)}</a>` : ` <span class="num">${esc(x.no)}</span>`)
+ (x.step ? `<div class="small muted">${esc(x.step)}${x.steps > 1 ? ' · ' + x.at + '/' + x.steps : ''}${x.cat ? ' · ' + esc(uN(x.cat)) : ''}</div>` : '') + (mh[x.id] ? `<div class="small bad">${esc(mh[x.id])}</div>` : '') }, { t: 'التاريخ', h: x => fdate(x.date) }, { t: 'المورد', k: 'party' },
{ t: 'الإجمالي', r: 1, h: x => money(x.total) }, { t: '', h: x => x.mine && !has('owner') ? `<span class="muted small">${esc(tr('أنشأته أنت'))}</span>` : `<button class="btn sm pri" data-ok="${x.id}" data-k="${x.kind}">${esc(tr('اعتماد'))}</button> <button class="btn sm danger" data-no="${x.id}" data-k="${x.kind}">${esc(tr('رفض'))}</button>` }],
rows, { empty: 'لا شيء بانتظار الاعتماد' })}</div>
    ${ap.length ? `<div class="card"><h2>${esc(tr('من اعتماد المستندات المالية'))}</h2>${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.no)}</span>` }, { t: 'المستند', h: r => esc(tr(r.doc_type === 'purchase_bill' ? 'فاتورة مشتريات' : 'أمر شراء')) + (r.title ? `<div class="small muted">${esc(uT(r.title))}</div>` : '') },
{ t: 'المبلغ', r: 1, h: r => money(r.amount) }, { t: 'طلبه', h: r => esc(uT(r.maker_name) || '') }, { t: '', h: r => `<button class="btn sm pri" data-aok="${r.id}">${esc(tr('اعتماد'))}</button> <button class="btn sm danger" data-ano="${r.id}">${esc(tr('رفض'))}</button> <a class="btn sm" href="#/docappr?appr=${r.id}">${esc(tr('التفاصيل'))}</a>` }], ap)}</div>` : ''}`;
$$('[data-aok]', page).forEach(b => b.onclick = () => busy(b, async () => { try { const s = typeof soloOne === 'function' && soloOne() ? await db.rpc('appr_act_solo', { p_id: b.dataset.aok, p_note: null }) : await db.rpc('appr_act', { p_id: b.dataset.aok, p_ok: true, p_note: null });
toast(tr(s === 'approved' ? 'اكتمل الاعتماد' : 'اعتمدت، وانتقل للخطوة التالية')); route(); } catch (e) { toast(e.message); } }));
$$('[data-ano]', page).forEach(b => b.onclick = () => modal(tr('رفض'), field('سبب الرفض', '<textarea name="n" rows="3" required></textarea>'),
{ ok: 'رفض', onOk: async f => { await db.rpc('appr_act', { p_id: b.dataset.ano, p_ok: false, p_note: f.n || '' }); toast(tr('رُفض')); route(); } }));
$$('[data-ok]', page).forEach(b => b.onclick = () => busy(b, async () => { try { await db.rpc('purchase_decide', { p_kind: b.dataset.k, p_id: b.dataset.ok, p_ok: true }); toast(tr('تم الاعتماد')); route(); } catch (e) { toast(e.message); } }));
$$('[data-no]', page).forEach(b => b.onclick = () => modal(tr('رفض'), field('سبب الرفض', '<textarea name="n" rows="3" required></textarea>'),
{ ok: 'رفض', onOk: async f => { await db.rpc('purchase_decide', { p_kind: b.dataset.k, p_id: b.dataset.no, p_ok: false, p_note: f.n || '' }); toast(tr('رُفض')); route(); } }));
$$('td [data-ok], td [data-no]', page).forEach(b => b.closest('tr') && (b.closest('tr').onclick = null));
};
