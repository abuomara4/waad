'use strict';
/* ===== purchase cycle: purchase requests → purchase orders → goods receipts → supplier bills ===== */
const poBadge = o => { const m = { open: ['قيد التنفيذ', 'wait'], closed: [o.reason ? 'مغلق' : 'مكتمل', o.reason ? '' : 'ok'], cancelled: ['ملغى', ''] }[o.status] || [o.status, ''];
  return `<span class="badge ${m[1]}">${esc(m[0])}</span>` + (o.appr === 'pending' ? ` <span class="badge wait">${esc(tr('بانتظار الاعتماد'))}</span>` : o.appr === 'rejected' ? ` <span class="badge bad" title="${esc(o.appr_note || '')}">${esc(tr('مرفوض'))}</span>` : ''); };
async function poLookups() {
  const [parties, items, acc] = await Promise.all([can('purch') ? db.get('parties', Object.assign(C(), { kind: 'eq.supplier', order: 'name' })) : [], db.get('items', Object.assign(C(), { order: 'code' })), can('purch') ? accounts() : []]);
  const pm = {}, im = {}, am = {}; (can('purch') ? parties : await docParties()).forEach(p => pm[p.id] = p); items.forEach(i => im[i.id] = i); acc.forEach(a => am[a.code] = a);
  const expAcc = acc.filter(a => !a.is_header && (a.type === 'exp' || a.type === 'asset') && !['1110', '1120', '1200', '1300', '1400'].includes(a.code) && a.parent_code !== '1100');
  return { parties, items, pm, im, am, expAcc };
}
const poLineName = (L, l) => l.item_id ? ((L.im[l.item_id] || {}).name || '') : l.account_code + ' · ' + ((L.am[l.account_code] || {}).name || '');
const poStock = (L, l) => !!l.item_id && (L.im[l.item_id] || {}).type === 'stock';
const poBillCap = (L, l, doc) => r2((poStock(L, l) ? n0(l.received) : doc && doc.needs_cert ? n0(l.cert_qty) : n0(l.qty)) - n0(l.billed));

/* ----- approved purchase requests waiting for a PO ----- */
VIEWS['#/purchreq'] = async page => {
  if (!can('purch')) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const rows = await db.rpc('purchase_requests', { p_company: S.cid });
  const nm = r => (LANG === 'en' && r.employee_en) || uT(r.employee), free = r => !r.po_id && !r.rfq_id;
  page.innerHTML = `<div class="head"><div><h1>طلبات الشراء المعتمدة</h1><div class="muted small">يرفعها الموظف من «طلباتي» وتمر على مديره ثم المالية ثم المدير العام، ثم يصدر منها أمر الشراء هنا</div></div>
      <div class="row"><button class="btn" id="prcons" disabled>${esc(tr('تجميع المحدد في طلب عروض أسعار واحد'))}</button><a class="btn" href="#/porders/new">أمر شراء مباشر</a></div></div>
    ${tbl([{ t: '', h: r => free(r) && !r.catalog ? `<input type="checkbox" data-prc="${r.id}" style="width:auto" aria-label="${esc(tr('تحديد'))}">` : '' }, { t: 'التاريخ', h: r => fdate(r.created_at) }, { t: 'الموظف', h: r => esc(nm(r)) + (r.dept ? `<div class="small muted">${esc(uN(r.dept))}</div>` : '') },
      { t: 'البنود', h: r => (r.catalog ? `<span class="badge info">${esc(tr('من الكتالوج'))}</span>` : '') + (r.lines || []).map(l => `<div class="small">${esc(uT(l.desc))} × <span class="num">${+l.qty}</span>${l.sku ? ' ' + bdg('صنف', 'ok') : l.acct ? ` <span class="badge num">${esc(l.acct)}</span>` : ''}</div>`).join('') }, { t: 'مطلوب بتاريخ', h: r => fdate(r.needed_by) },
      { t: 'التقديري', r: 1, h: r => money(r.amount) }, { t: 'أمر الشراء', h: r => (r.pos || []).length ? r.pos.map(p => `<a href="#/porders/${p.id}" class="num">${esc(p.no)}</a>`).join(' ') : r.rfq_id ? `<a href="#/rfq/${r.rfq_id}" class="num">${esc(r.rfq_no)}</a>`
        : r.catalog ? `<button class="btn sm pri" data-ctp="${r.id}">${esc(tr('إصدار أوامر الكتالوج'))}</button>` : `<a class="btn sm pri" href="#/porders/new?req=${r.id}">إنشاء أمر شراء</a>${r.catalog ? '' : ` <button type="button" class="btn sm" data-prk="${r.id}">${esc(tr('تصنيف البنود'))}</button>`}` }],
      rows, { empty: 'لا توجد طلبات شراء معتمدة' })}`;
  const picked = () => $$('[data-prc]', page).filter(c => c.checked).map(c => rows.find(r => r.id === c.dataset.prc));
  page.addEventListener('change', e => { if (e.target.matches('[data-prc]')) $('#prcons', page).disabled = picked().length < 2; });
  $$('[data-prk]', page).forEach(b => b.onclick = async () => { const r = rows.find(x => x.id === b.dataset.prk), L = await poLookups(); prClassify(r, L.expAcc); });
  $$('[data-ctp]', page).forEach(b => b.onclick = () => busy(b, async () => { try { const ids = await db.rpc('catalog_po', { p_request: b.dataset.ctp }); toast(tr('أُنشئت أوامر الشراء')); location.hash = '#/porders/' + ids[0]; } catch (e) { toast(e.message); } }));
  // 0288: requests of several departments for the same things go out in one RFQ (a better price for the larger quantity)
  $('#prcons', page).onclick = async () => { const rs = picked(), L = await poLookups(), ls = []; rs.forEach(r => (r.lines || []).forEach(l => ls.push({ desc: l.desc, qty: +l.qty, from: nm(r), w: l.sku ? 'i:' + l.sku : l.acct ? 'a:' + l.acct : '' })));
    const opts = L.items.filter(i => i.active !== false).map(i => opt('i:' + i.id, i.code + ' · ' + uN(i.name))).join('') + `<optgroup label="${esc(tr('حسابات المصروفات'))}">${L.expAcc.map(a => opt('a:' + a.code, a.code + ' · ' + uN(a.name))).join('')}</optgroup>`;
    const d = modal(tr('تجميع الطلبات في طلب عروض أسعار'), `<p class="small">${esc(tr('اختر لكل بند الصنف أو حساب المصروف؛ البنود المتشابهة تُجمع كمياتها في بند واحد.'))}</p>
      <div class="fg">${field('العنوان', inp('title', tr('طلب مجمّع') + ' ' + today(), 'required'), 'wide')}${field('آخر موعد للرد', `<input type="date" name="reply_by" value="${addDays(today(), 7)}">`)}</div>
      <div class="tw"><table class="lines"><thead><tr><th>${esc(tr('البند المطلوب'))}</th><th>${esc(tr('الكمية'))}</th><th>${esc(tr('صنف أو حساب مصروف'))}</th></tr></thead><tbody>${ls.map((l, i) => `<tr><td>${esc(uT(l.desc))}<div class="small muted">${esc(l.from)}</div></td><td class="num">${qtyTxt(l.qty)}</td><td><select name="w_${i}" aria-label="${esc(tr('صنف أو حساب مصروف'))}"><option value="">—</option>${opts}</select></td></tr>`).join('')}</tbody></table></div>`, {
      wide: true, ok: 'إنشاء طلب العروض', onOk: async f => { if (ls.some((l, i) => !f['w_' + i])) throw new Error(tr('اختر لكل بند الصنف أو حساب المصروف'));
        const lines = ls.map((l, i) => { const w = f['w_' + i]; return w.startsWith('i:') ? { item: w.slice(2), qty: l.qty } : { account: w.slice(2), qty: l.qty, desc: l.desc }; });
        const id = await db.rpc('rfq_from_requests', { p_company: S.cid, p_doc: { title: f.title, reply_by: blank(f.reply_by), requests: rs.map(r => r.id), lines } }); location.hash = '#/rfq/' + id; } });
    ls.forEach((l, i) => { if (l.w) $(`[name=w_${i}]`, d).value = l.w; }); };
};

/* ----- purchase orders ----- */
VIEWS['#/porders'] = async (page, arg, q) => {
  if (arg === 'new') return poForm(page, null, q && q.get('req'), q);
  if (arg && arg.endsWith('/edit')) return poForm(page, arg.split('/')[0]);
  if (arg) return poView(page, arg);
  const cur = { q: (q && q.get('q')) || '', f: (q && q.get('f')) || '', o: +((q && q.get('o')) || 0) }, pg = await db.rpc('po_page', { p_company: S.cid, p_q: cur.q || null, p_status: cur.f || null, p_off: cur.o, p_lim: 50 }).then(r => { if (!r || !r.rows) throw new Error('demo'); return r; }).catch(async () => { const ds = await db.get('purchase_orders', Object.assign(C(), { order: 'date.desc,no.desc' })), L = await poLookups(); return { total: ds.length, off: 0, lim: ds.length || 1, rows: ds.map(d => Object.assign({}, d, { supplier: (L.pm[d.party_id] || {}).name })) }; }), docs = pg.rows;   // 0308: searched and paged by the server
  const pct = (a, b) => b ? Math.round(a / b * 100) + '%' : '—';
  page.innerHTML = `<div class="head"><div><h1>أوامر الشراء</h1><div class="muted small">من الأمر يُسجَّل استلام البضاعة ثم فاتورة المورد، ولا تُفوتر بضاعة لم تُستلم</div></div>${can('purch') ? '<a class="btn pri" href="#/porders/new">أمر شراء جديد</a>' : ''}</div>
    ${pgBar(pg, { q: cur.q, f: cur.f, ph: 'بحث برقم الأمر أو المورد', flags: [['', 'كل الأوامر'], ['open', 'قيد التنفيذ'], ['pending', 'بانتظار الاعتماد'], ['late', 'متأخرة عن موعدها'], ['closed', 'مكتملة'], ['cancelled', 'ملغاة']] })}
    ${tbl([{ t: 'الرقم', h: d => `<span class="num">${esc(d.no)}</span>` }, { t: 'التاريخ', h: d => fdate(d.date) }, { t: 'المورد', h: d => esc(uT(d.supplier) || '—') }, { t: 'التوريد المتوقع', h: d => fdate(d.expected_date) },
      { t: 'الاستلام', h: d => pct(n0(d.r), n0(d.rq)) }, { t: 'الفوترة', h: d => pct(n0(d.b), n0(d.q)) },
      { t: 'الإجمالي', r: 1, h: d => d.currency ? curAmt(d.fx_total, d.currency) + `<div class="small muted">${money(d.total)}</div>` : money(d.total) }, { t: 'الحالة', h: poBadge }], docs, { empty: cur.q || cur.f ? 'لا توجد أوامر بهذا البحث' : 'لا توجد أوامر شراء', onRow: true })}`;
  pgBind(page, '#/porders', cur);
  bindRows(page, docs, d => location.hash = '#/porders/' + d.id);
};

async function poForm(page, id, reqId, q) {
  if (!can('purch')) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const L = await poLookups();
  if (!L.parties.length) { page.innerHTML = '<div class="note">أضف موردا أولا. <a href="#/parties/supplier">الموردون</a></div>'; return; }
  let doc = null, lines = [{}], req = null;
  if (id) {
    [doc] = await db.get('purchase_orders', { id: 'eq.' + id });
    if (!doc) throw new Error('الأمر غير موجود');
    reqId = doc.request_id;
    lines = (await db.get('purchase_order_lines', { order_id: 'eq.' + id, order: 'id' })).map(l => ({ what: l.item_id ? 'i:' + l.item_id : 'a:' + l.account_code, qty: +l.qty, price: +(l.fx_price == null ? l.unit_price : l.fx_price), vat: +l.vat_rate, desc: l.description || '' }));
  }
  if (reqId) { req = (await db.rpc('purchase_requests', { p_company: S.cid })).find(r => r.id === reqId) || null;
    if (req && !id) lines = (req.lines || []).map(l => ({ what: l.sku && L.im[l.sku] ? 'i:' + l.sku : l.acct ? 'a:' + l.acct : '', vat: l.sku && L.im[l.sku] ? n0(L.im[l.sku].vat_rate == null ? 15 : L.im[l.sku].vat_rate) : undefined, desc: l.desc, qty: +l.qty, price: +l.price || '' })); }
  let supSel = doc && doc.party_id;
  if (!id && q && q.get('items')) { supSel = q.get('sup') || null;   // from «إعادة الطلب»
    lines = q.get('items').split(',').map(x => x.split(':')).filter(x => L.im[x[0]]).map(([it, qt, pr]) => ({ what: 'i:' + it, qty: +qt || 1, price: pr === '' ? '' : +pr })); }
  const back = id ? '#/porders/' + id : reqId ? '#/purchreq' : q && q.get('items') ? '#/reorder' : '#/porders';
  const whf = await whField(doc && doc.warehouse_id, 'يُستلم في مستودع'), ccf = await ccField(doc && doc.cost_center_id), curs = (await currencies()).filter(c => c.code !== 'SAR'), ss8 = await supSet();
  page.innerHTML = `<div class="head"><div><a href="${back}" class="small back">أوامر الشراء</a><h1>${id ? 'تعديل أمر الشراء <span class="num">' + esc(doc.no) + '</span>' : 'أمر شراء جديد'}</h1>
      ${req ? `<div class="muted small">من طلب شراء ${esc((LANG === 'en' && req.employee_en) || uT(req.employee))} · ${fdate(req.created_at)}${req.note ? ' · ' + esc(uN(req.note)) : ''}</div>` : ''}</div></div><form id="pf" class="card" novalidate>
    <div class="fg">${field('المورد', `<select name="party">${partyOpts(L.parties.filter(p => p.active !== false || p.id === supSel), supSel)}</select>`)}${field('التاريخ', `<input type="date" name="date" value="${doc ? doc.date : today()}" max="${today()}">`)}
      ${field('التوريد المتوقع', `<input type="date" name="expected" value="${doc && doc.expected_date || (req && req.needed_by) || ''}">`)}
      ${curs.length ? field('العملة', `<select name="currency"><option value="">${esc(tr('ريال سعودي'))}</option>${curs.map(c => opt(c.code, c.code + ' · ' + uN(c.name), doc && doc.currency)).join('')}</select>`) + `<div id="fxw" hidden>${field('سعر الصرف يوم الأمر', inp('fx_rate', (doc && doc.fx_rate) || '', 'type="number" min="0.000001" step="0.000001"'))}</div>` : ''}
      ${whf}${ccf}<div id="msw" style="display:contents"></div>${field('ملاحظات', inp('note', doc && doc.note), 'wide')}${field('الشروط (تظهر في المطبوع)', `<textarea name="terms" rows="2">${esc(doc && doc.terms || '')}</textarea>`, 'wide')}
      <label class="row small wide" style="gap:6px"><input type="checkbox" name="needs_cert" style="width:auto" ${(doc ? doc.needs_cert : ss8.service_cert) ? 'checked' : ''}> ${esc(tr('خدمات هذا الأمر تُفوتر بشهادة إنجاز معتمدة'))}</label></div>
    ${req && !id ? '<p class="small" style="color:var(--gold)">اختر لكل بند الصنف أو حساب المصروف، وعدّل السعر حسب عرض المورد.</p>' : ''}
    <div style="height:14px"></div><div class="tw"><table class="lines"><thead><tr><th>صنف أو حساب مصروف</th><th>الوصف</th><th>الكمية</th><th>السعر</th><th>الضريبة</th><th class="r">المبلغ</th><th></th></tr></thead><tbody id="lb"></tbody>
    </table></div>
    <div class="dtot" role="group" aria-label="${esc(tr('الإجماليات'))}"><div><span>الإجمالي قبل الضريبة</span><b class="num" id="ts">0.00</b></div><div><span>ضريبة القيمة المضافة</span><b class="num" id="tv">0.00</b></div><div class="dtt"><span>الإجمالي</span><b class="num" id="tt">0.00</b></div></div>
    <div class="row" style="margin-top:10px"><button type="button" class="btn sm" id="al">+ بند</button></div><div id="perr"></div>
    <div class="row" style="margin-top:14px"><button class="btn pri" id="ps">حفظ</button><a class="btn" href="${back}">إلغاء</a></div></form>`;
  const opts = L.items.filter(i => i.active !== false || lines.some(l => l.what === 'i:' + i.id)).map(i => opt('i:' + i.id, i.code + ' · ' + uN(i.name))).join('') + `<optgroup label="${esc(tr('حسابات المصروفات'))}">${L.expAcc.map(a => opt('a:' + a.code, a.code + ' · ' + uN(a.name))).join('')}</optgroup>`;
  const draw = () => {
    $('#lb', page).innerHTML = lines.map((l, i) => `<tr data-i="${i}"><td style="min-width:210px"><select data-f="what"><option value="">—</option>${opts}</select></td><td><input data-f="desc" value="${esc(l.desc || '')}" style="min-width:140px"></td>
      <td><input data-f="qty" type="number" step="0.001" min="0" value="${esc(l.qty == null ? 1 : l.qty)}" style="width:80px"></td><td><input data-f="price" type="number" step="any" min="0" value="${esc(l.price == null ? '' : l.price)}" style="width:110px"></td>
      <td><select data-f="vat" style="width:80px">${opt(15, '15%', l.vat == null ? 15 : l.vat)}${opt(0, '0%', l.vat)}</select></td><td class="r num" data-amt></td><td><button type="button" class="btn sm" data-rm aria-label="حذف البند">×</button></td></tr>`).join('');
    $$('tr', $('#lb', page)).forEach(tr => { $('[data-f=what]', tr).value = lines[+tr.dataset.i].what || ''; });
    calc();
  };
  const curSel = $('[name=currency]', page), curNow = () => curSel ? curSel.value : '', fxSw = async () => { const c8 = curNow(), w = $('#fxw', page); if (!w) return; w.hidden = !c8; if (c8) { const c = curs.find(x => x.code === c8), r = await db.rpc('fx_rate_on', { p_company: S.cid, p_code: c8, p_day: $('[name=date]', page).value }).catch(() => null); $('[name=fx_rate]', page).value = r || (c || {}).rate || ''; if (!id) { lines.forEach(l => { l.vat = 0; }); draw(); return; } } calc(); };
  // 0368: the VAT once per rate, as the supplier's invoice will have it
  const calc = () => { const c8 = curNow(), rt = c8 ? n0($('[name=fx_rate]', page).value) : 0, x = DOCP.doc(lines.map(l => ({ qty: l.qty == null ? 1 : l.qty, price: l.price, vat: l.vat })), { rate: c8 ? rt || 1 : 0 }), s = x.net, v = x.vat;
    $$('tr', $('#lb', page)).forEach(tr => { $('[data-amt]', tr).innerHTML = curAmt(x.amounts[+tr.dataset.i], c8); }); $('#ts', page).innerHTML = curAmt(s, c8); $('#tv', page).innerHTML = curAmt(v, c8); $('#tt', page).innerHTML = curAmt(s + v, c8) + (c8 && rt ? `<div class="small muted">≈ ${money(x.sar.total)}</div>` : ''); };
  $('#lb', page).addEventListener('input', e => { const tr = e.target.closest('tr'); if (!tr) return; const l = lines[+tr.dataset.i]; l[e.target.dataset.f] = e.target.value;
    if (e.target.dataset.f === 'what' && l.what.startsWith('i:') && typeof agreedPrice === 'function') agreedPrice($('[name=party]', page).value, l.what.slice(2)).then(ap => { if (ap != null) { l.price = ap; $('[data-f=price]', tr).value = ap; calc(); toast(tr('سعر اتفاقية الشراء')); } });   // a framework agreement's price (0187)
    if (e.target.dataset.f === 'what' && l.what.startsWith('i:')) { const it = L.im[l.what.slice(2)]; if (it) { if (!l.price && it.purchase_price != null) { l.price = it.purchase_price; $('[data-f=price]', tr).value = it.purchase_price; } l.vat = curNow() ? 0 : n0(it.vat_rate == null ? 15 : it.vat_rate); $('[data-f=vat]', tr).value = String(l.vat); } }   // an order abroad: no Saudi VAT on the supplier's invoice (customs collects it)
    calc(); });
  $('#lb', page).addEventListener('click', e => { if (e.target.matches('[data-rm]')) { lines.splice(+e.target.closest('tr').dataset.i, 1); if (!lines.length) lines.push({}); draw(); } });
  $('#al', page).onclick = () => { lines.push({}); draw(); };
  if (curSel) { $('#fxw', page).hidden = !curNow(); curSel.onchange = fxSw; $('[name=fx_rate]', page).oninput = calc; }
  draw();
  bindMsPick(page, doc && doc.milestone_id);
  $('#pf', page).onsubmit = async e => {
    e.preventDefault(); const f = formData(e.target);
    if (lines.some(l => !l.what && (l.desc || '').trim())) return showErr($('#perr', page), 'اختر لكل بند الصنف أو حساب المصروف');
    const ls = lines.filter(l => l.what).map(l => { const o = { qty: +(l.qty == null ? 1 : l.qty), price: +l.price, vat: +(l.vat == null ? 15 : l.vat), desc: blank((l.desc || '').trim()) }; if (l.what.startsWith('i:')) o.item = l.what.slice(2); else o.account = l.what.slice(2); return o; });
    if (!f.party) return showErr($('#perr', page), 'اختر المورد');
    if (!ls.length) return showErr($('#perr', page), 'أضف بندا واحدا على الأقل');
    if (ls.some(l => !(l.qty > 0) || !(l.price >= 0) || isNaN(l.price))) return showErr($('#perr', page), 'تحقق من الكميات والأسعار');
    const d = { party: f.party, date: f.date, expected: blank(f.expected), note: blank(f.note), terms: blank(f.terms), warehouse: blank(f.warehouse), cost_center: blank(f.cost_center), milestone: blank(f.milestone), lines: ls, currency: f.currency || null, fx_rate: f.currency ? f.fx_rate : null, needs_cert: !!f.needs_cert }; if (id) d.id = id; if (reqId) d.request = reqId; if (q && /^[0-9a-f-]{36}$/.test(q.get('pa') || '')) d.agreement = q.get('pa');   // 0288: a release order from a framework agreement
    try { await busy($('#ps', page), async () => { const nid = await db.rpc('po_save_wh', { p_company: S.cid, p_doc: d }); toast('تم الحفظ'); location.hash = '#/porders/' + nid; }); } catch (er) { showErr($('#perr', page), er); }
  };
}

async function poView(page, id) {
  const [[doc], lines, L] = await Promise.all([db.get('purchase_orders', { id: 'eq.' + id }), db.get('purchase_order_lines', { order_id: 'eq.' + id, order: 'id' }), poLookups()]);
  if (!doc) throw new Error('الأمر غير موجود');
  const party = L.pm[doc.party_id], wmm = await whMap(), multiWh = Object.values(wmm).filter(w => w.active).length > 1, whTxt = multiWh && doc.warehouse_id ? ' · ' + esc(whName(wmm[doc.warehouse_id])) : '';
  const [grns, bills] = await Promise.all([db.get('goods_receipts', { order_id: 'eq.' + id, order: 'date,no' }), can('purch') ? db.get('purchase_bills', { order_id: 'eq.' + id, order: 'date,no' }) : []]);
  const open = doc.status === 'open', touched = lines.some(l => n0(l.received) || n0(l.billed));
  const leftRec = lines.some(l => l.item_id && n0(l.qty) > n0(l.received)), billable = lines.some(l => poBillCap(L, l, doc) > 0), pr8 = l => l.fx_price == null ? n0(l.unit_price) : n0(l.fx_price), svc = lines.filter(l => !poStock(L, l));
  const btns = [];
  if (open && leftRec && (can('purch') || can('stock'))) btns.push('<button class="btn" id="prc">استلام بضاعة</button>');
  if (open && can('purch')) {
    if (billable) btns.push('<button class="btn pri" id="pbl">فاتورة المورد</button>');
    if (!touched) btns.push('<a class="btn" id="ped">تعديل</a>');
    if (doc.needs_cert && svc.some(l => n0(l.qty) > n0(l.cert_qty))) btns.push(`<button class="btn" id="psc">${esc(tr('شهادة إنجاز'))}</button>`);
    btns.push('<button class="btn danger" id="pcn">' + (touched ? 'إغلاق الباقي' : 'إلغاء الأمر') + '</button>');
  }
  if (can('purch') && doc.status !== 'cancelled' && lines.some(l => n0(l.received) > 0 || n0(l.billed) > 0)) btns.push('<button class="btn" id="prate">' + esc(tr('تقييم المورد')) + '</button>');
  btns.push('<button class="btn" id="pprint">طباعة</button>');
  if (party && doc.status !== 'cancelled' && typeof sendDocDialog === 'function') btns.push('<button class="btn wa" id="psend">' + esc(tr('إرسال للمورد')) + '</button>');   // 0303
  page.innerHTML = `<div class="head"><div><a href="#/porders" class="small back">أوامر الشراء</a><h1>أمر شراء <span class="num">${esc(doc.no)}</span> ${poBadge(doc)}</h1>
      <div class="muted">${esc(party ? uN(party.name) : '')} · ${fdate(doc.date)}${doc.expected_date ? ' · التوريد المتوقع ' + fdate(doc.expected_date) : ''}${whTxt}${doc.request_id && can('purch') ? ' · <a href="#/purchreq">من طلب شراء معتمد</a>' : ''}</div></div>
      <div class="row">${btns.join('')}</div></div>
    <div class="card">${tbl([{ t: 'البند', h: l => esc(poLineName(L, l)) + (l.description ? `<div class="small muted">${esc(uT(l.description))}</div>` : '') }, { t: 'الكمية', r: 1, h: l => qtyTxt(l.qty) },
      { t: 'المُستلم', r: 1, h: l => poStock(L, l) ? qtyTxt(l.received) : doc.needs_cert ? `${qtyTxt(l.cert_qty)} <span class="small muted">${esc(tr('معتمد'))}</span>` : l.item_id ? qtyTxt(l.received) : '—' }, { t: 'المُفوتر', r: 1, h: l => qtyTxt(l.billed) },
      { t: 'السعر', r: 1, h: l => curPx(pr8(l), doc.currency) }, { t: 'الضريبة', r: 1, h: l => +l.vat_rate + '%' }, { t: 'المبلغ', r: 1, h: l => curAmt(l.fx_amount == null ? l.amount : l.fx_amount, doc.currency) }], lines,
      { foot: `<td colspan="6">الإجمالي قبل الضريبة / الضريبة / الإجمالي</td><td class="r num">${money(doc.subtotal)} / ${money(doc.vat)} / <b>${money(doc.total)}</b></td>` })}
      ${doc.currency ? `<p class="small">${esc(tr('إجمالي الأمر بعملته'))}: <b>${curAmt(doc.fx_total, doc.currency)}</b> · ${esc(tr('سعر الصرف يوم الأمر'))} <span class="num">${+doc.fx_rate}</span>. ${esc(tr('الاستلام والفاتورة بسعر يومهما، والفرق فروقات عملة.'))}</p>` : ''}
      ${doc.terms ? `<p class="small"><b>الشروط:</b> ${esc(uT(doc.terms))}</p>` : ''}${doc.note ? `<p class="muted small">${esc(uN(doc.note))}</p>` : ''}${doc.reason ? `<p class="small">السبب: ${esc(uN(doc.reason))}</p>` : ''}</div>
    ${grns.length ? '<h2>استلام البضاعة</h2><div id="tgr">' + tbl([{ t: 'الرقم', h: n => `<span class="num">${esc(n.no)}</span>` }, { t: 'التاريخ', h: n => fdate(n.date) }, { t: 'إشعار المورد', h: n => `<span class="num">${esc(n.supplier_doc || '—')}</span>` }, { t: 'الحالة', h: n => badge(n.status) }], grns, { onRow: true }) + '</div>' : ''}
    ${bills.length ? '<div style="height:12px"></div><h2>فواتير المورد</h2><div id="tbl">' + tbl([{ t: 'الرقم', h: v => `<span class="num">${esc(v.no)}</span>` }, { t: 'رقم المورد', h: v => `<span class="num">${esc(v.supplier_ref || '—')}</span>` }, { t: 'التاريخ', h: v => fdate(v.date) }, { t: 'الإجمالي', r: 1, h: v => money(v.total) }, { t: 'الحالة', h: v => badge(v.status) }], bills, { onRow: true }) + '</div>' : ''}`;
  if (open && lines.some(l => l.account_code)) db.rpc('po_budget', { p_order: id }).then(o => { const w = budgetWarn(o); if (w) $('.head', page).insertAdjacentHTML('afterend', w); }).catch(() => {});
  if (can('purch') && (grns.length || bills.length)) db.rpc('po_match', { p_order: id }).then(ms => {
    const IS = { billed_over_received: tr('فُوتر أكثر من المستلم'), price_diff: tr('سعر الفاتورة يختلف عن أمر الشراء'), short_received: tr('لم تُستلم الكمية كاملة'), not_billed: tr('مستلم ولم يُفوتر بعد') };
    const bad = ms.filter(m => m.issue && m.issue !== 'not_billed').length;
    page.insertAdjacentHTML('beforeend', `<div class="card" style="margin-top:14px"><h2>${esc(tr('المطابقة الثلاثية'))} ${bad ? `<span class="badge bad">${bad}</span>` : `<span class="badge ok">${esc(tr('متطابق'))}</span>`}</h2>
      <p class="muted small" style="margin-top:-4px">${esc(tr('أمر الشراء مقابل الاستلام مقابل فاتورة المورد، لكل بند.'))}</p>` +
      tbl([{ t: 'البند', h: m => esc(uN(m.label) || '') }, { t: 'المطلوب', r: 1, h: m => qtyTxt(m.ordered) }, { t: 'المُستلم', r: 1, h: m => qtyTxt(m.received) }, { t: 'المُفوتر', r: 1, h: m => qtyTxt(m.billed) },
        { t: 'سعر الأمر', r: 1, h: m => curPx(m.po_price, m.currency) }, { t: 'سعر الفاتورة', r: 1, h: m => m.bill_price == null ? '—' : curPx(m.bill_price, m.currency) + (n0(m.variance) ? `<div class="small ${n0(m.variance) > 0 ? 'bad' : 'ok'}">${esc(tr('الفرق'))} ${curAmt(m.variance, m.currency)}</div>` : '') },
        { t: 'الحالة', h: m => m.issue ? `<span class="badge ${m.issue === 'not_billed' ? '' : 'bad'}">${esc(IS[m.issue])}</span>` : `<span class="badge ok">${esc(tr('متطابق'))}</span>` }], ms) + '</div>');
  }).catch(() => {});
  if (grns.length) bindRows($('#tgr', page), grns, n => location.hash = '#/receipts/' + n.id);
  if (bills.length) bindRows($('#tbl', page), bills, v => location.hash = '#/purchases/' + v.id);
  if (typeof poExtra === 'function') poExtra(page, doc, lines, L).catch(() => {});   // 0288: change orders, versions, supplier confirmation, approval steps, returns
  if (typeof poSupplyNew === 'function') poSupplyNew(page, doc, lines, L).catch(() => {});   // 0321: Incoterms, the sales order bought for, drop shipping
  const on = (s, fn) => { const b = $(s, page); if (b) b.onclick = fn; };
  on('#psend', () => sendDocDialog({ kind: 'po', title: tr('أمر شراء'), no: doc.no, party, total: doc.currency ? null : n0(doc.total), due: doc.expected_date, printBtn: $('#pprint', page) }));
  on('#pprint', () => { const w = document.createElement('div'); w.innerHTML = poSheet({ kind: 'po', doc, lines, party, L }); printWith(w.firstElementChild, '@page{size:A4 portrait;margin:12mm}'); });
  on('#ped', () => location.hash = '#/porders/' + id + '/edit');
  on('#pcn', () => modal(touched ? 'إغلاق باقي الأمر' : 'إلغاء الأمر', field('السبب', '<textarea name="r" rows="2" required></textarea>') + (touched ? '<p class="muted small">يبقى ما استُلم وفُوتر كما هو، ويُغلق الباقي.</p>' : ''), {
    ok: touched ? 'إغلاق' : 'إلغاء الأمر', onOk: async f => { await db.rpc('po_cancel', { p_id: id, p_reason: f.r }); toast('تم'); route(); } }));
  const qtyRows = (key, max, hint) => `<div class="tw"><table class="lines"><thead><tr><th>البند</th><th>${esc(tr(hint))}</th><th>الكمية</th></tr></thead><tbody>${lines.filter(l => max(l) > 0).map(l => `<tr><td>${esc(poLineName(L, l))}</td><td class="num">${qtyTxt(max(l))}</td><td><input name="${key}_${l.id}" type="number" min="0" step="0.001" max="${max(l)}" value="${max(l)}" style="width:110px"></td></tr>`).join('')}</tbody></table></div><div style="height:10px"></div>`;
  const pick = (f, key) => lines.map(l => ({ line: l.id, qty: +(f[key + '_' + l.id] || 0) })).filter(x => x.qty > 0);
  const trk = l => l.item_id && (L.im[l.item_id] || {}).track_expiry;
  const recRows = () => `<div class="tw"><table class="lines"><thead><tr><th>البند</th><th>المتبقي</th><th>الكمية</th><th>${esc(tr('الدفعة / تاريخ الصلاحية'))}</th></tr></thead><tbody>${lines.filter(l => l.item_id && n0(l.qty) > n0(l.received)).map(l => { const m = r2(n0(l.qty) - n0(l.received));
    return `<tr><td>${esc(poLineName(L, l))}</td><td class="num">${qtyTxt(m)}</td><td><input name="r_${l.id}" type="number" min="0" step="0.001" max="${m}" value="${m}" style="width:100px"></td><td>${trk(l) ? `<input name="rb_${l.id}" placeholder="${esc(tr('الدفعة'))}" style="width:110px"> <input name="rx_${l.id}" type="date" required style="width:150px">` : ''}${(L.im[l.item_id] || {}).track_serial ? `<textarea name="rs_${l.id}" rows="2" dir="ltr" placeholder="${esc(tr('الأرقام التسلسلية، رقم في كل سطر'))}" style="min-width:200px"></textarea>` : ''}${!trk(l) && !(L.im[l.item_id] || {}).track_serial ? '<span class="muted">—</span>' : ''}</td></tr>`; }).join('')}</tbody></table></div><div style="height:10px"></div>`;
  on('#prc', async () => { const recv = lines.filter(l => l.item_id && n0(l.qty) > n0(l.received)), units = await db.get('item_units', Object.assign(C(), { select: 'item_id,factor,barcode' })).catch(() => []);
    const dr = modal('استلام بضاعة', `<div style="margin-bottom:8px">${scanBox('prs')}</div>` + recRows() + `<div class="fg">${multiWh ? field('يُستلم في مستودع', `<select name="warehouse">${Object.values(wmm).filter(w => w.active).map(w => opt(w.id, whName(w), doc.warehouse_id)).join('')}</select>`) : ''}${field('تاريخ الاستلام', `<input type="date" name="date" value="${today()}" max="${today()}">`)}${field('رقم إشعار تسليم المورد', inp('supplier_doc', '', 'dir="ltr"'))}${field('ملاحظات', inp('note'), 'wide')}</div><p class="muted small">تدخل الأصناف المخزنية المخزون بسعر الأمر فورا، فتُباع قبل وصول فاتورة المورد. بالمسح: أول مسحة تصفّر الكميات ثم تعدّ ما تمسحه.</p>`, {
    wide: true, ok: 'تسجيل الاستلام', onOk: async f => { const ls = pick(f, 'r').map(x => Object.assign(x, { batch: blank(f['rb_' + x.line]), expiry: blank(f['rx_' + x.line]), serials: snSplit(f['rs_' + x.line]) })); if (!ls.length) throw new Error('أدخل كمية مستلمة لبند واحد على الأقل');
      if (ls.some(x => trk(lines.find(l => l.id === x.line)) && !x.expiry)) throw new Error(tr('أدخل تاريخ الصلاحية للأصناف التي تتبع الصلاحية'));
      const gid = await db.rpc('grn_post_sn', { p_order: id, p_doc: { date: f.date, warehouse: blank(f.warehouse), supplier_doc: blank(f.supplier_doc), note: blank(f.note), lines: ls } }); toast('سُجّل الاستلام'); location.hash = '#/receipts/' + gid; } });
    let first = true; scanBind(dr, 'prs', scanFind(recv.map(l => L.im[l.item_id]).filter(Boolean), units), (it, n) => { const inps = recv.filter(l => l.item_id === it.id).map(l => $(`[name=r_${l.id}]`, dr)); if (first) { $$('[name^=r_]', dr).filter(i => /^r_\d+$/.test(i.name)).forEach(i => { i.value = 0; }); first = false; }
      const i = inps.find(x => +x.value + n <= +x.max + 1e-9); if (!i) return tr('أكثر من المتبقي في الأمر من') + ' ' + it.name; i.value = OP57.r3(+i.value + n); i.scrollIntoView({ block: 'center' }); return it.name + ': ' + i.value; }); });
  on('#prate', () => rateSupplier(doc, party));
  on('#psc', () => certForm(doc, svc, L));
  on('#pbl', async () => { const ss = await supSet(), bl = lines.filter(l => poBillCap(L, l, doc) > 0), rows8 = `<div class="tw"><table class="lines"><thead><tr><th>${esc(tr('البند'))}</th><th>${esc(tr('القابل للفوترة'))}</th><th>${esc(tr('الكمية'))}</th><th>${esc(tr('السعر في الفاتورة'))}</th></tr></thead><tbody>${bl.map(l => { const m = poBillCap(L, l, doc); return `<tr><td>${esc(poLineName(L, l))}</td><td class="num">${qtyTxt(m)}</td><td><input name="b_${l.id}" type="number" min="0" step="0.001" max="${m}" value="${m}" style="width:100px" aria-label="${esc(tr('الكمية'))}"></td><td><input name="bp_${l.id}" type="number" min="0" step="any" value="${+pr8(l)}" data-o="${+pr8(l)}" style="width:120px" aria-label="${esc(tr('السعر في الفاتورة'))}">${doc.currency ? ' ' + esc(doc.currency) : ''}</td></tr>`; }).join('')}</tbody></table></div><div class="dtot" style="margin-bottom:10px"><div><span>${esc(tr('قبل الضريبة'))}</span><b class="num" id="pbs"></b></div><div><span>${esc(tr('الضريبة المحسوبة'))}</span><b class="num" id="pbv"></b></div><div class="dtt"><span>${esc(tr('الإجمالي'))}</span><b class="num" id="pbt"></b></div></div><div class="small" id="pbw"></div>`;
    const db8 = modal('فاتورة المورد من الأمر', rows8 + `<div class="fg">${field('ضريبة الفاتورة كما كتبها المورد (إن اختلفت بهللات)', inp('vt', '', 'type="number" min="0" step="0.01"'))}${doc.currency ? field('سعر الصرف يوم الفاتورة (فارغ = سعر اليوم المسجل)', inp('rt', '', 'type="number" min="0.000001" step="0.000001"')) : ''}${field('رقم فاتورة المورد', inp('ref', '', 'dir="ltr" required'))}${field('تاريخ الفاتورة', `<input type="date" name="date" value="${today()}" max="${today()}">`)}${field('تاريخ الاستحقاق', `<input type="date" name="due" value="${addDays(today(), n0(party && party.terms_days))}">`)}</div>
      <p class="muted small">${esc(tr('الأصناف المخزنية تُفوتر بقدر ما استُلم فقط. اكتب سعر المورد كما في فاتورته، فإن زاد على الأمر بأكثر من الهامش المسموح انتظرت الفاتورة اعتماد شخص ثانٍ قبل السداد.'))}</p>`, {
    wide: true, ok: 'ترحيل الفاتورة', onOk: async f => { const ls = pick(f, 'b').map(x => { const v = f['bp_' + x.line], o = $(`[name=bp_${x.line}]`, db8).dataset.o; return v === '' || +v === +o ? x : Object.assign(x, { price: +v }); }); if (!ls.length) throw new Error('أدخل كمية لبند واحد على الأقل'); if (!(f.ref || '').trim()) throw new Error('اكتب رقم فاتورة المورد');
      const bid = await db.rpc('po_bill', { p_order: id, p_doc: { ref: f.ref.trim(), date: f.date, due: f.due || f.date, lines: ls, vat_total: f.vt === '' ? null : f.vt, fx_rate: f.rt || null } }); const [bb] = await db.get('purchase_bills', { id: 'eq.' + bid, select: 'match_hold' }); toast(bb && bb.match_hold ? tr('رُحّلت الفاتورة وتنتظر اعتماد فرق السعر قبل السداد') : tr('رُحّلت الفاتورة')); location.hash = '#/purchases/' + bid; } });
    const sum8 = () => { let s = 0, v = 0, w = []; const vr = []; bl.forEach(l => { const q8 = +$(`[name=b_${l.id}]`, db8).value || 0, pi = $(`[name=bp_${l.id}]`, db8), p8 = +pi.value || 0, a = r2(q8 * p8), e = r2(q8 * +pi.dataset.o); s += a; vr.push([a, n0(l.vat_rate)]); if (q8 && a - e > Math.max(+ss.price_tol_amt, e * ss.price_tol_pct / 100) + 0.01) w.push(poLineName(L, l)); });
      v = $('[name=vt]', db8).value === '' ? vatByRate(vr) : r2($('[name=vt]', db8).value); $('#pbs', db8).innerHTML = curAmt(s, doc.currency); $('#pbv', db8).innerHTML = curAmt(v, doc.currency); $('#pbt', db8).innerHTML = curAmt(s + v, doc.currency); $('#pbw', db8).innerHTML = w.length ? `<div class="note bad">${esc(tr('أعلى من سعر الأمر'))}: ${w.map(esc).join('، ')}</div>` : ''; }; $('#mform', db8).addEventListener('input', sum8); sum8(); });
}

/* ----- goods receipts ----- */
VIEWS['#/receipts'] = async (page, arg) => {
  if (arg) return grnView(page, arg);
  const [rows, orders, L] = await Promise.all([db.get('goods_receipts', Object.assign(C(), { order: 'date.desc,no.desc', limit: 300 })), db.get('purchase_orders', Object.assign(C(), { select: 'id,no' })), poLookups()]);
  const om = {}; orders.forEach(o => om[o.id] = o.no);
  page.innerHTML = `<div class="head"><div><h1>استلام البضاعة</h1><div class="muted small">يُسجَّل من أمر الشراء عند وصول البضاعة</div></div><a class="btn" href="#/porders">أوامر الشراء</a></div>
    ${tbl([{ t: 'الرقم', h: n => `<span class="num">${esc(n.no)}</span>` }, { t: 'التاريخ', h: n => fdate(n.date) }, { t: 'أمر الشراء', h: n => `<span class="num">${esc(om[n.order_id] || '')}</span>` }, { t: 'المورد', h: n => esc(uN((L.pm[n.party_id] || {}).name) || '—') }, { t: 'إشعار المورد', h: n => `<span class="num">${esc(n.supplier_doc || '—')}</span>` }, { t: 'الحالة', h: n => badge(n.status) }],
      rows, { empty: 'لا يوجد استلام بضاعة', onRow: true })}`;
  bindRows(page, rows, n => location.hash = '#/receipts/' + n.id);
};
async function grnView(page, id) {
  const [[g], lines, L] = await Promise.all([db.get('goods_receipts', { id: 'eq.' + id }), db.get('goods_receipt_lines', { receipt_id: 'eq.' + id, order: 'id' }), poLookups()]);
  if (!g) throw new Error('الاستلام غير موجود');
  const [o] = await db.get('purchase_orders', { id: 'eq.' + g.order_id, select: 'id,no' });
  const party = L.pm[g.party_id], wmm = await whMap(), whTxt = Object.keys(wmm).length > 1 && g.warehouse_id ? ' · ' + esc(whName(wmm[g.warehouse_id])) : '';
  page.innerHTML = `<div class="head"><div><a href="#/receipts" class="small back">استلام البضاعة</a><h1>استلام بضاعة <span class="num">${esc(g.no)}</span> ${badge(g.status)}</h1>
      <div class="muted">${esc(party ? uN(party.name) : '')} · ${fdate(g.date)} · أمر الشراء <a href="#/porders/${g.order_id}" class="num">${esc(o ? o.no : '')}</a>${g.supplier_doc ? ' · إشعار المورد <span class="num">' + esc(g.supplier_doc) + '</span>' : ''}${whTxt}</div></div>
      <div class="row">${g.status === 'posted' && can('purch') ? `<a class="btn" href="#/consumer?t=trade&gr=${g.id}">${esc(tr('تسجيل نقص أو عيب'))}</a>` : ''}${g.status === 'posted' && (can('purch') || can('stock')) ? '<button class="btn danger" id="gvd">إلغاء الاستلام</button>' : ''}<button class="btn" id="gprint">طباعة</button></div></div>
    <div class="card">${tbl([{ t: 'الصنف', h: l => esc(((L.im[l.item_id] || {}).code || '') + ' · ' + (uN((L.im[l.item_id] || {}).name) || '')) }, { t: 'الوحدة', h: l => esc(uN((L.im[l.item_id] || {}).unit) || '—') }, { t: 'الكمية المستلمة', r: 1, h: l => qtyTxt(l.qty) }, ...(lines.some(l => l.expiry) ? [{ t: 'الدفعة / الصلاحية', h: l => l.expiry ? `<span class="num">${esc(l.batch || '—')}</span> · ${fdate(l.expiry)}` : '—' }] : [])], lines)}
      ${g.note ? `<p class="muted small">${esc(uN(g.note))}</p>` : ''}${g.void_reason ? `<p class="small">سبب الإلغاء: ${esc(uN(g.void_reason))}</p>` : ''}</div>`;
  $('#gprint', page).onclick = () => { const w = document.createElement('div'); w.innerHTML = poSheet({ kind: 'grn', doc: g, lines, party, L, order: o }); printWith(w.firstElementChild, '@page{size:A4 portrait;margin:12mm}'); };
  if ($('#gvd', page)) $('#gvd', page).onclick = () => modal('إلغاء الاستلام', field('السبب', '<textarea name="r" rows="2" required></textarea>') + '<p class="muted small">تخرج الكميات من المخزون ويُعكس القيد وتعود للمتبقي في أمر الشراء. لا يُلغى استلام فُوتر أو صُرف منه.</p>', {
    ok: 'إلغاء الاستلام', onOk: async f => { await db.rpc('grn_void', { p_id: id, p_reason: f.r }); toast('أُلغي الاستلام'); route(); } });
}

/* ----- bilingual printouts: purchase order, goods received note ----- */
function poSheet({ kind, doc, lines, party, L, order }) {
  const c = S.company || {}, grn = kind === 'grn';
  const enOf = s => { const t = trTo(s); return t !== s ? t : ''; };
  const two = (ar, en) => `<div>${esc(ar)}</div>${en && en !== ar ? `<div class="iv-en" dir="ltr">${esc(en)}</div>` : ''}`;
  const B = (ar, en) => `<div>${ar}</div><div class="iv-en" dir="ltr">${en}</div>`;
  const title = grn ? ['سند استلام بضاعة', 'Goods Received Note'] : ['أمر شراء', 'Purchase Order'];
  const itm = l => { if (l.item_id) { const it = L.im[l.item_id] || {}; return two(it.name || '', it.name_en || enOf(it.name || '')) + (l.description ? `<div class="small">${esc(uT(l.description))}</div>` : ''); }
    const a = L.am[l.account_code] || {}; return two(a.name || l.account_code, a.name_en || enOf(a.name || '')) + (l.description ? `<div class="small">${esc(uT(l.description))}</div>` : ''); };
  const row = (ar, en, v) => `<tr><td>${B(esc(ar), esc(en))}</td><td class="num r">${v}</td></tr>`;
  const head = `<div class="iv-head"><div class="ph-brand">${c.logo ? `<img class="ph-logo" src="${esc(c.logo)}" alt="">` : ''}<div><div class="ph-co">${esc(uN(c.name) || '')}</div>${c.name_en ? `<div class="iv-en" dir="ltr"><b>${esc(c.name_en)}</b></div>` : ''}
      <div class="ph-ids">${c.vat_no ? 'الرقم الضريبي <bdi dir="ltr">VAT No.</bdi> <span class="num">' + esc(c.vat_no) + '</span>' : ''}${c.cr_no ? ' · س.ت <bdi dir="ltr">C.R.</bdi> <span class="num">' + esc(c.cr_no) + '</span>' : ''}</div>${c.address ? `<div class="ph-ids">${esc(uT(c.address))}</div>` : ''}</div></div>
      <div class="iv-title">${B(title[0], title[1])}</div></div>`;
  const meta = `<table class="iv-meta"><tbody>
      <tr><td>${B('الرقم', 'No.')}</td><td class="num">${esc(doc.no)}</td><td>${B('التاريخ', 'Date')}</td><td class="num">${esc(fdate(doc.date))}</td></tr>
      <tr><td>${B('المورد', 'Supplier')}</td><td>${two(party ? party.name : '', party ? (party.name_en || enOf(party.name)) : '')}</td>${grn ? `<td>${B('أمر الشراء', 'Purchase order')}</td><td class="num">${esc(order ? order.no : '')}</td>` : `<td>${B('التوريد المتوقع', 'Expected delivery')}</td><td class="num">${esc(fdate(doc.expected_date))}</td>`}</tr>
      ${party && party.vat_no ? `<tr><td>${B('الرقم الضريبي للمورد', "Supplier's VAT No.")}</td><td class="num" colspan="3">${esc(party.vat_no)}</td></tr>` : ''}
      ${grn && doc.supplier_doc ? `<tr><td>${B('إشعار تسليم المورد', "Supplier's delivery note")}</td><td class="num" colspan="3">${esc(doc.supplier_doc)}</td></tr>` : ''}
      ${doc.status === 'void' || doc.status === 'cancelled' ? `<tr><td colspan="4"><b>${B('ملغى', 'VOID')}</b></td></tr>` : ''}</tbody></table>`;
  const body = grn ? `<table class="iv-lines"><thead><tr><th>${B('الصنف', 'Item')}</th><th>${B('الوحدة', 'Unit')}</th><th class="r">${B('الكمية المستلمة', 'Qty received')}</th></tr></thead>
      <tbody>${lines.map(l => `<tr><td>${itm(l)}${l.expiry ? `<div class="small">${B('الدفعة / الصلاحية', 'Batch / expiry')} <span class="num">${esc(l.batch || '—')} · ${esc(fdate(l.expiry))}</span></div>` : ''}</td><td>${esc(uN((L.im[l.item_id] || {}).unit) || '')}</td><td class="num r">${qtyTxt(l.qty)}</td></tr>`).join('')}</tbody></table>
    <table class="iv-meta"><tbody><tr><td>${B('استلمها', 'Received by')}</td><td></td><td>${B('التوقيع', 'Signature')}</td><td style="height:16mm"></td></tr>
      <tr><td>${B('سلّمها (المورد)', 'Delivered by (supplier)')}</td><td></td><td>${B('التاريخ', 'Date')}</td><td></td></tr></tbody></table>`
    : `<table class="iv-lines"><thead><tr><th>${B('البند', 'Item')}</th><th class="r">${B('الكمية', 'Qty')}</th><th class="r">${B('سعر الوحدة', 'Unit price')}</th><th class="r">${B('المبلغ قبل الضريبة', 'Taxable amount')}</th><th class="r">${B('نسبة الضريبة', 'VAT rate')}</th><th class="r">${B('الإجمالي شامل الضريبة', 'Total incl. VAT')}</th></tr></thead>
      <tbody>${lines.map(l => `<tr><td>${itm(l)}</td><td class="num r">${qtyTxt(l.qty)}</td><td class="num r">${curPx(l.fx_price == null ? l.unit_price : l.fx_price, doc.currency)}</td><td class="num r">${curAmt(l.fx_amount == null ? l.amount : l.fx_amount, doc.currency)}</td><td class="num r">${n0(l.vat_rate)}%</td><td class="num r">${curAmt(l.fx_amount == null ? n0(l.amount) + n0(l.vat) : n0(l.fx_amount) + r2(n0(l.fx_amount) * n0(l.vat_rate) / 100), doc.currency)}</td></tr>`).join('')}</tbody></table>
    <table class="iv-tot"><tbody>${doc.currency ? '' : row('الإجمالي قبل الضريبة', 'Total excl. VAT', money(doc.subtotal)) + row('ضريبة القيمة المضافة', 'VAT', money(doc.vat))}
      <tr class="iv-grand"><td>${B('الإجمالي', 'Total')}</td><td class="num r">${doc.currency ? curAmt(doc.fx_total, doc.currency) : money(doc.total)}</td></tr></tbody></table>
    ${doc.terms ? `<p class="small"><b>${B('الشروط', 'Terms')}</b>${esc(uT(doc.terms))}</p>` : ''}
    <table class="iv-meta"><tbody><tr><td>${B('اعتمده', 'Approved by')}</td><td></td><td>${B('التوقيع', 'Signature')}</td><td style="height:14mm"></td></tr></tbody></table>`;
  return `<div class="iv" dir="rtl" data-nt>${head}${meta}${body}${doc.note ? `<p class="small">${esc(doc.note)}</p>` : ''}
    <div class="iv-foot">${B('صدر من نظام وعد · تاريخ الطباعة <span class="num">' + esc(today()) + '</span>', 'Issued by Waad · printed <span class="num">' + esc(today()) + '</span>')}</div></div>`;
}

/* 0308: a completion certificate for the services of an order: what was done this period, less any deduction, verified by someone who saw it */
async function certForm(doc, svc, L) {
  const us = (await memberNames()).filter(u => u.user_id !== S.session.user.id), ls = svc.filter(l => n0(l.qty) > n0(l.cert_qty));
  modal(tr('شهادة إنجاز') + ' · ' + doc.no, `<div class="tw"><table class="lines"><thead><tr><th>${esc(tr('الخدمة'))}</th><th>${esc(tr('المتبقي'))}</th><th>${esc(tr('أُنجز الآن'))}</th><th>${esc(tr('حسم (ريال)'))}</th><th>${esc(tr('سبب الحسم'))}</th></tr></thead><tbody>${ls.map(l => { const m = r2(n0(l.qty) - n0(l.cert_qty)); return `<tr><td>${esc(uT(l.description) || poLineName(L, l))}</td><td class="num">${qtyTxt(m)}</td><td><input name="q_${l.id}" type="number" min="0" max="${m}" step="0.001" value="" style="width:100px" aria-label="${esc(tr('أُنجز الآن'))}"></td><td><input name="d_${l.id}" type="number" min="0" step="0.01" style="width:100px" aria-label="${esc(tr('حسم (ريال)'))}"></td><td><input name="r_${l.id}" maxlength="300" style="min-width:140px" aria-label="${esc(tr('سبب الحسم'))}"></td></tr>`; }).join('')}</tbody></table></div>
    <div class="fg" style="margin-top:10px">${field('عن الفترة من', '<input type="date" name="from">')}${field('إلى', '<input type="date" name="to">')}${field('يتحقق منها', `<select name="v"><option value="">${esc(tr('المالك أو الإدارة أو المالية'))}</option>${us.map(u => opt(u.user_id, uN(u.name))).join('')}</select>`)}${field('تقييم الخدمة', `<select name="g"><option value="">—</option>${[5, 4, 3, 2, 1].map(n => opt(n, '★'.repeat(n))).join('')}</select>`)}${field('ملاحظات', inp('n', '', 'maxlength="1000"'), 'wide')}</div>`,
    { wide: true, ok: 'إرسال للتحقق', onOk: async f => { await db.rpc('cert_save', { p_company: S.cid, p_doc: { order: doc.id, from: f.from, to: f.to, verifier: f.v || null, rating: f.g || null, note: f.n, lines: ls.map(l => ({ line: l.id, qty: f['q_' + l.id], deduct: f['d_' + l.id], reason: f['r_' + l.id] })).filter(x => +x.qty > 0) } }); toast(tr('أُرسلت الشهادة للتحقق')); location.hash = '#/servcerts'; } });
}
/* 0308: the lines of a purchase request, each named as an item of the list or an expense account; the budget is then read account by account */
async function prClassify(r, expAcc) {
  const bud = await db.rpc('pr_budget', { p_request: r.id }).catch(() => []), sk = (r.lines || []).filter(l => l.sku).map(l => l.sku), its = sk.length ? await db.get('items', { id: 'in.(' + sk.join(',') + ')', select: 'id,code,name' }).catch(() => []) : [], im = {}; its.forEach(i => im[i.id] = i.code + ' · ' + i.name);
  modal(tr('تصنيف بنود الطلب'), `${(r.lines || []).map((l, i) => l.item ? '' : `<div class="card" style="padding:10px;margin-bottom:8px"><b>${esc(uT(l.desc))}</b> × <span class="num">${+l.qty}</span><div class="fg" style="margin-top:6px">${field('الصنف', itemPick('s_' + i, { id: l.sku, text: l.sku ? im[l.sku] : '' }))}${field('أو حساب المصروف', `<select name="a_${i}"><option value="">—</option>${expAcc.map(a => opt(a.code, a.code + ' · ' + uN(a.name), l.acct)).join('')}</select>`)}</div></div>`).join('')}
    ${bud.length ? `<h3>${esc(tr('الموازنة'))}</h3>${tbl([{ t: 'الحساب', h: b => b.stock ? esc(tr('مخزون، لا يُحسب مصروفا الآن')) : b.account ? `<span class="num">${esc(uN(b.account))}</span> ${esc(uN(b.name) || '')}` : esc(tr('بنود غير مصنفة')) }, { t: 'المبلغ', r: 1, h: b => money(b.amount) }, { t: 'المتبقي في الموازنة', r: 1, h: b => b.has ? `<span class="${b.over ? 'bad' : ''}">${money(b.remaining)}</span>` : '—' }], bud)}` : ''}`,
    { wide: true, onOk: async f => { await db.rpc('pr_classify', { p_request: r.id, p_lines: (r.lines || []).map((l, i) => l.item ? null : { i, sku: f['s_' + i] || null, acct: f['s_' + i] ? null : f['a_' + i] || null }).filter(Boolean) }); toast(tr('تم الحفظ')); route(); } });
}
