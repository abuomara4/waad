'use strict';
/* ===== 0308: supply chain — what several screens share: the settings, picking an item from the server, pages of a long list, addresses with
   coordinates, holds and batches in words, and what waits for me in the bell. The screens themselves are in supplyv.js (loaded on their first visit). ===== */
const COST_M = { avg: 'متوسط مرجح للمنشأة', wh: 'متوسط لكل مستودع', fifo: 'الوارد أولا صادر أولا', std: 'تكلفة معيارية' };
const MO_ST = { planned: ['مخطط', ''], open: ['مؤكد', 'info'], in_progress: ['قيد التنفيذ', 'wait'], done: ['منتهٍ', 'ok'], closed: ['مقفل', 'ok'], cancelled: ['ملغى', ''] };
const TRF_ST = { done: ['مرحّل', 'ok'], transit: ['في الطريق', 'wait'], received: ['مُستلم', 'ok'] };
const LIVE_MO = 'in.(planned,open,in_progress)';
const stB = (m, s) => bdg((m[s] || [s])[0], (m[s] || [])[1]);
const SUP_DEF = { cost_method: 'avg', transfer_two_step: false, count_blind: false, block_expired: false, qc_auto_hold: false, service_cert: false, price_tol_pct: 0, price_tol_amt: 0, vat_tol: 1, price_var_to: 'stock', labor_basis: 'center', mfg_days: [0, 1, 2, 3, 4], abc_a: 80, abc_b: 95, xyz_x: 50, xyz_y: 100, aging_buckets: [30, 60, 90, 180, 365] };
async function supSet(force) { if (force || !cache.supset || cache.supset.cid !== S.cid) cache.supset = Object.assign({}, SUP_DEF, (await db.get('supply_settings', { company_id: 'eq.' + S.cid }).catch(() => []))[0], { cid: S.cid }); return cache.supset; }
// money in the document's own currency (the riyal sign only for riyals)
const curAmt = (v, cur) => cur && cur !== 'SAR' ? `<span class="num" dir="ltr">${moneyN(v)} ${esc(cur)}</span>` : money(v);

const curPx = (v, cur) => cur && cur !== 'SAR' ? `<span class="num" dir="ltr">${n0(v).toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 4 })} ${esc(cur)}</span>` : money(v);   // a unit price abroad has up to four decimals

/* ---------- picking one item out of thousands: the server searches, the list shows thirty ---------- */
const itemPick = (name, o = {}) => `<div class="ipick" data-src="${o.src || 'items'}"><input type="text" autocomplete="off" role="combobox" aria-expanded="false" data-ipq placeholder="${esc(tr(o.ph || 'اكتب رمز الصنف أو اسمه'))}" value="${esc(o.text || '')}" ${o.attrs || ''}><input type="hidden" name="${name}" value="${esc(o.id || '')}"><div class="iplist" role="listbox" hidden></div></div>`;
const IPK = new Map();   // the items already seen, by id
async function ipSearch(box, q) { const pr = box.dataset.src === 'pr', rows = pr ? await db.rpc('pr_items', { p_company: S.cid, p_q: q }) : (await db.rpc('items_page', { p_company: S.cid, p_q: q, p_flag: box.dataset.src === 'stock' ? 'stock' : null, p_off: 0, p_lim: 30 })).rows; rows.forEach(r => IPK.set(r.id, r)); return rows; }
function ipSet(box, it) { const q = $('[data-ipq]', box), h = $('input[type=hidden]', box); q.value = it ? it.code + ' · ' + it.name : ''; h.value = it ? it.id : ''; $('.iplist', box).hidden = true; q.setAttribute('aria-expanded', 'false'); h.dispatchEvent(new CustomEvent('ipick', { bubbles: true, detail: it })); }
document.addEventListener('input', e => { const q = e.target.closest && e.target.closest('[data-ipq]'); if (!q) return; const box = q.closest('.ipick'); $('input[type=hidden]', box).value = ''; clearTimeout(box._t);
  box._t = setTimeout(async () => { const v = q.value.trim(), n = box._n = (box._n || 0) + 1; let rows = []; try { rows = await ipSearch(box, v); } catch (er) { return toast(er.message); } if (n !== box._n || !box.isConnected) return;
    const l = $('.iplist', box); l.innerHTML = rows.length ? rows.map(r => `<button type="button" role="option" data-ipo="${r.id}"><span class="num">${esc(r.code)}</span> ${esc(uN(r.name))}${r.unit ? ` <span class="muted small">${esc(uN(r.unit))}</span>` : ''}</button>`).join('') : `<div class="small muted" style="padding:8px">${esc(tr('لا يوجد صنف بهذا الاسم'))}</div>`; l.hidden = false; q.setAttribute('aria-expanded', 'true'); }, 220); });
document.addEventListener('click', e => { const o = e.target.closest && e.target.closest('[data-ipo]'); if (o) return ipSet(o.closest('.ipick'), IPK.get(o.dataset.ipo)); $$('.iplist:not([hidden])').forEach(l => { if (!l.parentNode.contains(e.target)) l.hidden = true; }); });
document.addEventListener('keydown', async e => { const q = e.target.closest && e.target.closest('[data-ipq]'); if (!q) return; const box = q.closest('.ipick'), l = $('.iplist', box);
  if (e.key === 'Escape' && !l.hidden) { e.preventDefault(); e.stopPropagation(); l.hidden = true; }
  if (e.key === 'ArrowDown') { const b = $('button', l); if (b && !l.hidden) { e.preventDefault(); b.focus(); } }
  if (e.key === 'Enter') { e.preventDefault(); e.stopPropagation(); const v = q.value.trim(); if (!v || $('input[type=hidden]', box).value) return; const rows = await ipSearch(box, v).catch(() => []), x = rows.find(r => r.barcode === v || String(r.code).toLowerCase() === v.toLowerCase()) || (rows.length === 1 ? rows[0] : null); if (x) ipSet(box, x); } }, true);

/* ---------- pages of a long list: the search and the pager above it ---------- */
const pgBar = (r, o) => { const a = r.total ? r.off + 1 : 0, z = Math.min(r.off + r.lim, r.total); return `<div class="row pgbar" style="gap:8px;flex-wrap:wrap;margin-bottom:10px"><form data-pgq class="row" style="gap:6px;flex:1 1 260px"><input type="search" name="q" value="${esc(o.q || '')}" placeholder="${esc(tr(o.ph))}" aria-label="${esc(tr(o.ph))}" autocomplete="off">
    ${o.flags ? `<select name="f" aria-label="${esc(tr('التصفية'))}" style="width:auto">${o.flags.map(([k, t]) => opt(k, tr(t), o.f || '')).join('')}</select>` : ''}<button class="btn sm">${esc(tr('بحث'))}</button></form>
    <span class="small muted"><span class="num">${a}</span>–<span class="num">${z}</span> ${esc(tr('من'))} <span class="num" data-pgt>${r.total.toLocaleString('en')}</span></span>
    ${r.total > r.lim ? `<button type="button" class="btn sm" data-pg="${Math.max(0, r.off - r.lim)}" ${r.off ? '' : 'disabled'}>${esc(tr('السابق'))}</button><button type="button" class="btn sm" data-pg="${r.off + r.lim}" ${z < r.total ? '' : 'disabled'}>${esc(tr('التالي'))}</button>` : ''}</div>`; };
const pgBind = (page, route0, cur) => { const go = x => { const p = new URLSearchParams(Object.entries(Object.assign({}, cur, x)).filter(([, v]) => v && v !== '0' && v !== 0)); location.hash = route0 + ([...p].length ? '?' + p : ''); };
  const f = $('[data-pgq]', page); if (f) { f.onsubmit = e => { e.preventDefault(); const d = formData(f); go({ q: (d.q || '').trim(), f: d.f || '', o: 0 }); }; const s = $('select[name=f]', f); if (s) s.onchange = () => f.requestSubmit(); }
  $$('[data-pg]', page).forEach(b => b.onclick = () => go({ o: +b.dataset.pg })); };

/* ---------- several addresses, with coordinates ---------- */
const mapUrl = a => 'https://www.google.com/maps/search/?api=1&query=' + a.lat + ',' + a.lng;
const mapLink = a => a && a.lat != null ? ` <a href="${mapUrl(a)}" target="_blank" rel="noopener noreferrer">${esc(tr('الموقع على الخريطة'))}</a>` : '';
const adrText = a => [[a.bld_no, a.street].filter(Boolean).join(' '), a.district, a.city, [a.postal_code, a.add_no].filter(Boolean).join('-'), a.short_address].filter(Boolean).join('، ');
// coordinates typed, pasted from a map link («…@24.7,46.6…» or «q=24.7,46.6»), or this phone's own place
const latLng = s => { const m = String(s || '').match(/(-?\d{1,2}\.\d+)\s*[,،]\s*(-?\d{1,3}\.\d+)/); return m && Math.abs(+m[1]) <= 90 && Math.abs(+m[2]) <= 180 ? [(+m[1]).toFixed(6), (+m[2]).toFixed(6)] : null; };
async function partyAddresses(party) {
  const rows = await db.get('party_addresses', { party_id: 'eq.' + party.id, order: 'active.desc,is_default.desc,label' });
  const d = modal(tr('العناوين') + ' · ' + uN(party.name), `<div id="adl">${tbl([{ t: 'العنوان', h: a => `<b>${esc(uN(a.label))}</b>${a.is_default ? ' ' + bdg('الافتراضي', 'ok') : ''}${a.active ? '' : ' ' + bdg('موقوف')}<div class="small muted">${esc(adrText(a))}</div>` }, { t: 'المستلم', h: a => esc(uT(a.contact) || '') + (a.phone ? ` <a class="num" href="tel:${esc(a.phone)}">${esc(a.phone)}</a>` : '') },
      { t: 'الموقع', h: a => a.lat != null ? mapLink(a) : '—' }, { t: '', h: a => `<button type="button" class="btn sm" data-ade="${a.id}">${esc(tr('تعديل'))}</button>` }], rows, { empty: 'لا توجد عناوين بعد، يُستعمل عنوان بطاقته' })}</div><button type="button" class="btn sm pri" id="adn" style="margin-top:10px">+ ${esc(tr('عنوان'))}</button>`, { wide: true });
  const form = a => { a = a || { country: 'SA', use: 'ship', active: true };
    const f = modal(a.id ? tr('تعديل العنوان') : tr('عنوان جديد'), `<div class="fg">${field('اسم العنوان', inp('label', a.label, 'required maxlength="80" placeholder="' + esc(tr('مستودع الشمال')) + '"'))}${field('يُستعمل', `<select name="use">${opt('ship', tr('للتوصيل'), a.use)}${opt('bill', tr('للفوترة'), a.use)}${opt('both', tr('للاثنين'), a.use)}</select>`)}
      ${field('المدينة', inp('city', a.city, 'maxlength="80"'))}${field('الحي', inp('district', a.district, 'maxlength="80"'))}${field('الشارع', inp('street', a.street, 'maxlength="120"'))}${field('رقم المبنى', inp('bld_no', a.bld_no, 'dir="ltr" maxlength="10" inputmode="numeric"'))}
      ${field('الرمز البريدي', inp('postal_code', a.postal_code, 'dir="ltr" maxlength="12" inputmode="numeric"'))}${field('الرقم الإضافي', inp('add_no', a.add_no, 'dir="ltr" maxlength="10" inputmode="numeric"'))}${field('العنوان المختصر', inp('short_address', a.short_address, 'dir="ltr" maxlength="12"'))}${field('الدولة (حرفان)', inp('country', a.country, 'dir="ltr" maxlength="2"'))}
      ${field('الإحداثيات أو رابط الخريطة', inp('geo', a.lat != null ? a.lat + ', ' + a.lng : '', 'dir="ltr" maxlength="600" placeholder="24.7136, 46.6753"'), 'wide')}<div class="wide"><button type="button" class="btn sm" id="adg">${esc(tr('موقعي الآن'))}</button> <span class="small muted" id="adgm">${esc(tr('الصق رابط الموقع من تطبيق الخرائط، أو اكتب خط العرض ثم خط الطول.'))}</span></div>
      ${field('اسم المستلم', inp('contact', a.contact, 'maxlength="120"'))}${field('جواله', inp('phone', a.phone, 'dir="ltr" maxlength="30"'))}${field('ملاحظة للسائق', inp('note', a.note, 'maxlength="300"'), 'wide')}
      <label class="row small" style="gap:6px"><input type="checkbox" name="is_default" style="width:auto" ${a.is_default ? 'checked' : ''}> ${esc(tr('الافتراضي'))}</label>${a.id ? `<label class="row small" style="gap:6px"><input type="checkbox" name="active" style="width:auto" ${a.active ? 'checked' : ''}> ${esc(tr('مستعمل'))}</label>` : ''}</div>`, { wide: true,
      onOk: async v => { let g = null; if ((v.geo || '').trim()) { g = latLng(v.geo); if (!g) throw new Error(tr('لم أجد إحداثيات في النص: اكتب خط العرض ثم خط الطول، مثل 24.7136, 46.6753')); }
        await db.rpc('party_address_save', { p_party: party.id, p_doc: Object.assign({}, v, { id: a.id || null, lat: g ? g[0] : '', lng: g ? g[1] : '', is_default: !!v.is_default, active: a.id ? !!v.active : true }) }); toast(tr('تم الحفظ')); setTimeout(() => partyAddresses(party), 0); } });
    $('#adg', f).onclick = () => navigator.geolocation ? navigator.geolocation.getCurrentPosition(p => { $('[name=geo]', f).value = p.coords.latitude.toFixed(6) + ', ' + p.coords.longitude.toFixed(6); }, () => { $('#adgm', f).textContent = tr('لم يُسمح بقراءة الموقع'); }, { enableHighAccuracy: true, timeout: 15000 }) : ($('#adgm', f).textContent = tr('الجهاز لا يحدد الموقع')); };
  $('#adn', d).onclick = () => form(null); $$('[data-ade]', d).forEach(b => b.onclick = () => form(rows.find(a => a.id === b.dataset.ade)));
}
// the address of an order or a delivery note: shown, and changed until it is delivered
async function docAddress(el, kind, id, canEdit) {
  if (!el) return; let r; try { r = await db.rpc('doc_addresses', { p_kind: kind, p_id: id }); } catch (e) { return; } if (!r.list.length && !r.snap) return;
  // 0316: the document keeps the address as it was (r.snap); a locked document shows that, not the customer's address today
  const live = r.list.find(a => a.id === r.current), cur = r.snap || live, keep = r.snap && canEdit && r.snap.text !== ((live || r.list[0] || {}).text) ? `<span class="muted">${esc(tr('المحفوظ في المستند'))}: ${esc(uT(r.snap.text) || uN(r.snap.label) || '')}</span>` : '';
  el.innerHTML = `<div class="row small" style="gap:8px;flex-wrap:wrap;margin-bottom:10px"><b>${esc(tr('عنوان التوصيل'))}</b>${canEdit ? `<select data-dad aria-label="${esc(tr('عنوان التوصيل'))}" style="width:auto;max-width:100%"><option value="">${esc(tr(kind === 'order' ? 'الافتراضي للعميل' : 'عنوان بطاقة العميل'))}</option>${r.list.map(a => opt(a.id, uN(a.label) + ' · ' + uT(a.text), r.current || '')).join('')}</select>${keep}` : cur ? `<span>${esc(uN(cur.label))} · ${esc(uT(cur.text))}</span>` : ''}${cur ? mapLink(cur) : ''}</div>`;
  const s = $('[data-dad]', el); if (s) s.onchange = async () => { try { await db.rpc('doc_address_set', { p_kind: kind, p_id: id, p_address: s.value || null }); toast(tr('تم الحفظ')); docAddress(el, kind, id, canEdit); } catch (e) { toast(e.message); } };
}

/* ---------- a hold on a quantity ---------- */
async function holdForm(pre = {}) {
  const wf = await whField(pre.warehouse), d = modal(tr('حجز كمية للجودة'), `<div class="fg">${field('الصنف', itemPick('item', { src: 'stock', id: pre.item, text: pre.text }), 'wide')}${wf}<div class="wide" id="hbt"></div>${field('الكمية', inp('qty', pre.qty || '', 'type="number" min="0.001" step="0.001" required'))}${field('السبب', inp('reason', pre.reason || '', 'required maxlength="500"'), 'wide')}</div>
    <p class="small muted">${esc(tr('الكمية المحجوزة تبقى في الرصيد ولا تُباع ولا تُصرف ولا تُحوّل حتى يُبتّ فيها.'))}</p>`, {
    ok: 'حجز', onOk: async f => { if (!f.item) throw new Error(tr('اختر الصنف من القائمة')); const b = f.batch ? JSON.parse(f.batch) : {}; await db.rpc('stock_hold_add', { p_company: S.cid, p_doc: { item: f.item, warehouse: f.warehouse || null, qty: f.qty, reason: f.reason, batch: b.batch, expiry: b.expiry, inspection: pre.inspection || null } }); toast(tr('حُجزت الكمية')); route(); } });
  const bat = async () => { const it = $('[name=item]', d).value, box = $('#hbt', d); if (!it) { box.innerHTML = ''; return; } const w = $('[name=warehouse]', d), wid = w ? w.value : ((await whList()).find(x => x.is_default) || {}).id, bs = await db.rpc('batch_list', { p_company: S.cid, p_item: it, p_wh: wid }).catch(() => []);
    box.innerHTML = bs.length ? field('الدفعة', `<select name="batch">${bs.map(b => opt(JSON.stringify({ batch: b.batch, expiry: b.expiry }), (b.batch || tr('بلا رقم')) + (b.expiry ? ' · ' + b.expiry : '') + ' · ' + qtyTxt(b.qty))).join('')}</select>`) : ''; };
  $('#mform', d).addEventListener('ipick', bat); if ($('[name=warehouse]', d)) $('[name=warehouse]', d).onchange = bat; if (pre.item) bat();
}
const batchName = b => (b.batch || tr('بلا رقم')) + (b.expiry ? ' · ' + b.expiry : '');

/* ---------- a letter of credit with its shipment and documents ---------- */
function lcTrack(l, orders) {
  const ds = (l.docs || []).length ? l.docs : ['الفاتورة التجارية', 'بوليصة الشحن', 'قائمة التعبئة', 'شهادة المنشأ'].map(n => ({ name: tr(n) })), row = x => `<div class="row lcd" style="gap:6px;margin:4px 0"><input class="lcn" value="${esc(x.name || '')}" maxlength="120" aria-label="${esc(tr('المستند'))}" style="flex:2"><input class="lco" type="date" value="${esc(x.on || '')}" aria-label="${esc(tr('وصل في'))}" style="flex:1"><button type="button" class="btn sm" data-lcx aria-label="${esc(tr('حذف'))}">×</button></div>`;
  const d = modal(tr('متابعة الاعتماد') + ' ' + l.no, `<div class="fg">${orders ? field('أمر الشراء', `<select name="order"><option value="">—</option>${(orders.some(o => o[0] === l.order_id) || !l.order_id ? orders : [[l.order_id, l.order_no || '']].concat(orders)).map(o => opt(o[0], o[1], l.order_id || '')).join('')}</select>`) : ''}${field('شرط التسليم', inp('incoterm', l.incoterm, 'maxlength="40" dir="ltr" placeholder="CIF Jeddah"'))}${field('آخر موعد للشحن', `<input type="date" name="latest_ship" value="${l.latest_ship || ''}">`)}${field('تجاوز مسموح في المبلغ %', inp('tolerance_pct', l.tolerance_pct, 'type="number" min="0" max="100" step="0.01"'))}
      ${field('شُحنت في', `<input type="date" name="shipped_on" value="${l.shipped_on || ''}">`)}${field('رقم البوليصة', inp('bl_no', l.bl_no, 'maxlength="60" dir="ltr"'))}${field('الوصول المتوقع', `<input type="date" name="eta" value="${l.eta || ''}">`)}</div>
    <h3>${esc(tr('المستندات وتاريخ وصولها'))}</h3><div id="lcds">${ds.map(row).join('')}</div><button type="button" class="btn sm" id="lcda">+ ${esc(tr('مستند'))}</button>`, { wide: true, onOk: async f => {
    const doc = Object.assign({}, f, { docs: $$('.lcd', d).map(r => ({ name: $('.lcn', r).value.trim(), on: $('.lco', r).value || null })).filter(x => x.name) }); await db.rpc('lc_track_set', { p_lc: l.id, p_doc: doc }); toast(tr('تم الحفظ')); route(); } });
  $('#lcda', d).onclick = () => $('#lcds', d).insertAdjacentHTML('beforeend', row({})); $('#mform', d).addEventListener('click', e => { if (e.target.matches && e.target.matches('[data-lcx]')) e.target.closest('.lcd').remove(); });
}

/* ---------- the bell ---------- */
async function supplyNotifs(add, safe) {
  if (!S.cid || !S.session) return; const r = await safe(db.rpc('supply_alerts', { p_company: S.cid })); if (!r) return; const a = (n, t, h, hot) => { if (n) add(n + ' ' + tr(t), h, hot ? { hot: 1 } : undefined); };
  S.count8 = r.counts || 0; S.cert8 = r.certs || 0;
  a(r.counts, 'جرد مطلوب منك', '#/mycount', 1); a(r.certs, 'شهادات إنجاز تنتظر تحققك', '#/servcerts', 1); a(r.transit, 'تحويلات في الطريق إلى مستودعك', '#/transfers?f=transit', r.transit_late); a(r.counted, 'جرد ينتظر مراجعة الفروقات', '#/counts', 1);
  a(r.recalls, 'استدعاءات منتجات مفتوحة', '#/trace?t=recall', 1); a(r.holds, 'كميات محجوزة للجودة', '#/holds'); a(r.lc, 'اعتمادات مستندية يقترب موعدها', can('je') || can('reports') ? '#/treasury' : '#/porders', 1); a(r.breakdowns, 'أعطال تنتظر الإصلاح', '#/breakdowns', 1);
}
