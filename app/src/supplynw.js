'use strict';
/* ===== 0321: supply chain group A — the parts shown inside existing pages: Incoterms, purchasing for a sales order and drop
   shipping on the purchase and sales orders, and the approval of count differences above the company's limit. The screens
   themselves are in supplynv.js (loaded on their first visit); the figures in supplypure.js. ===== */
const SN_INC = () => SCM.INCOTERMS.map(([c, t]) => [c, c + ' · ' + tr(t)]);
const snIncTxt = (c, place) => c ? `<b class="num">${esc(c)}</b> ${esc(tr((SCM.INCOTERMS.find(x => x[0] === c) || [])[1] || ''))}${place ? ' · <span data-nt>' + esc(place) + '</span>' : ''}` : `<span class="muted">${esc(tr('غير محدد'))}</span>`;
function snIncDlg(kind, id, cur, place) {
  modal(tr('شرط التسليم الدولي (Incoterms 2020)'), `<div class="fg">${field('الشرط', `<select name="c"><option value="">—</option>${SN_INC().map(([c, t]) => opt(c, t, cur || '')).join('')}</select>`)}${field('المكان المسمى (ميناء أو مدينة)', inp('p', place || '', 'maxlength="120"'))}</div>
    <p class="small muted">${esc(tr('الشرط يحدد من يتحمل تكلفة النقل والتأمين ومتى تنتقل المخاطر، حسب قواعد غرفة التجارة الدولية. انتقال الملكية يحدده عقدكم.'))}</p>`,
    { onOk: async f => { await db.rpc('incoterm_set', { p_kind: kind, p_id: id, p_code: f.c || null, p_place: f.p || null }); toast(tr('تم الحفظ')); route(); } });
}
// the purchase order: its Incoterm, the sales order it was bought for, drop shipping and the supplier's delivery to the customer
async function poSupplyNew(page, doc, lines, L) {
  const links = await db.rpc('so_links', { p_kind: 'po', p_id: doc.id }).catch(() => []);
  const open = doc.status === 'open', card = document.createElement('div'); card.className = 'card';
  const left = lines.filter(l => l.so_line_id && n0(l.qty) > n0(l.received));
  card.innerHTML = `<h2>${esc(tr('التسليم والارتباط بالمبيعات'))}</h2><dl class="kv"><dt>${esc(tr('شرط التسليم الدولي'))}</dt><dd>${snIncTxt(doc.incoterm, doc.incoterm_place)} ${can('purch') && doc.status !== 'cancelled' ? `<button type="button" class="btn sm" id="sninc">${esc(tr('تعديل'))}</button>` : ''}</dd>
    ${doc.sales_order_id ? `<dt>${esc(tr('أمر البيع'))}</dt><dd><a href="#/orders/${doc.sales_order_id}" class="num">${esc((links[0] || {}).so_no || tr('فتح'))}</a> ${doc.dropship ? bdg('شحن مباشر للعميل', 'info') : bdg('شراء لأمر بيع')}</dd>` : ''}
    ${doc.dropship && doc.ship_to ? `<dt>${esc(tr('يُسلَّم إلى'))}</dt><dd data-nt>${esc(doc.ship_to.text || doc.ship_to.label || '')}${doc.ship_to.phone ? ' · <span class="num">' + esc(doc.ship_to.phone) + '</span>' : ''}</dd>` : ''}</dl>
    ${doc.dropship && open && left.length && can('purch') ? `<button type="button" class="btn pri" id="sndd">${esc(tr('تأكيد تسليم المورد للعميل'))}</button> <span class="small muted">${esc(tr('يسجَّل الاستلام والتسليم معا، وتخرج البضاعة من المخزون عند الفاتورة.'))}</span>` : ''}`;
  page.appendChild(card);
  const b = $('#sninc', card); if (b) b.onclick = () => snIncDlg('po', doc.id, doc.incoterm, doc.incoterm_place);
  const d = $('#sndd', card); if (d) d.onclick = () => {
    const m = modal(tr('تأكيد تسليم المورد للعميل'), `<div class="tw"><table><thead><tr><th>${esc(tr('البند'))}</th><th class="r">${esc(tr('المتبقي'))}</th><th class="r">${esc(tr('سُلّم للعميل'))}</th></tr></thead><tbody>
      ${left.map(l => `<tr><td data-nt>${esc(typeof poLineName === 'function' ? poLineName(L, l) : l.description || '')}</td><td class="r num">${+l.qty - +l.received}</td><td class="r"><input type="number" min="0" max="${+l.qty - +l.received}" step="0.001" value="${+l.qty - +l.received}" data-ddq="${l.id}" style="width:90px" aria-label="${esc(tr('سُلّم للعميل'))}"></td></tr>`).join('')}</tbody></table></div>
      <div class="fg">${field('تاريخ التسليم', `<input type="date" name="d" value="${today()}" max="${today()}">`)}${field('مستند المورد (رقم إشعار التسليم)', inp('sd', '', 'maxlength="60"'))}${field('استلمه لدى العميل', inp('rb', '', 'maxlength="120"'), 'wide')}</div>`,
      { ok: 'تأكيد', onOk: async f => { const ls = left.map(l => ({ line: l.id, qty: +$(`[data-ddq="${l.id}"]`, m).value || 0 })).filter(x => x.qty > 0); if (!ls.length) throw new Error(tr('أدخل الكمية التي سلّمها المورد'));
        await db.rpc('dropship_deliver', { p_po: doc.id, p_doc: { date: f.d, supplier_doc: f.sd, received_by: f.rb, lines: ls } }); toast(tr('سُجّل الاستلام والتسليم')); route(); } });
  };
}
// the sales order: its Incoterm, what was bought for it, and «buy for this order» (normal or drop shipped)
async function soSupplyNew(page, doc, lines, open) {
  const links = await db.rpc('so_links', { p_kind: 'so', p_id: doc.id }).catch(() => []);
  const card = document.createElement('div'); card.className = 'card';
  card.innerHTML = `<h2>${esc(tr('التسليم والمشتريات المرتبطة'))}</h2><dl class="kv"><dt>${esc(tr('شرط التسليم الدولي'))}</dt><dd>${snIncTxt(doc.incoterm, doc.incoterm_place)} ${can('sales') && doc.status !== 'cancelled' ? `<button type="button" class="btn sm" id="sninc">${esc(tr('تعديل'))}</button>` : ''}</dd></dl>
    ${links.length ? tbl([{ t: 'أمر الشراء', h: x => `<a class="num" href="#/porders/${x.po}">${esc(x.po_no)}</a> ${x.dropship ? bdg('شحن مباشر', 'info') : ''}` }, { t: 'الصنف', h: x => `<span data-nt>${esc(x.item)}</span>` }, { t: 'المورد', h: x => x.supplier ? `<span data-nt>${esc(x.supplier)}</span>` : '—' },
      { t: 'المطلوب', r: 1, h: x => `<span class="num">${+x.qty}</span>` }, { t: 'المستلم', r: 1, h: x => `<span class="num">${+x.received}</span>` }], links, { search: false }) : ''}
    ${open && can('purch') && lines.some(l => l.item_id && n0(l.qty) > n0(l.delivered)) ? `<button type="button" class="btn" id="snbuy">${esc(tr('شراء لهذا الأمر'))}</button>` : ''}`;
  page.appendChild(card);
  const b = $('#sninc', card); if (b) b.onclick = () => snIncDlg('so', doc.id, doc.incoterm, doc.incoterm_place);
  const y = $('#snbuy', card); if (y) y.onclick = () => snBuyDlg(doc.id);
}
async function snBuyDlg(soId) {
  const [rows, sups] = await Promise.all([db.rpc('so_buy_list', { p_company: S.cid }), db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.supplier', select: 'id,name', order: 'name' })]);
  const mine = rows.filter(r => r.order === soId);
  if (!mine.length) return toast(tr('كل بنود الأمر مغطاة بأوامر شراء مفتوحة'));
  const d = modal(tr('شراء لأمر البيع'), `<div class="fg">${field('المورد', `<select name="s" required>${none(mine[0].supplier || '')}${sups.map(p => opt(p.id, uN(p.name), mine[0].supplier || '')).join('')}</select>`)}${field('التوريد المتوقع', '<input type="date" name="ex">')}
      <label class="row small wide" style="gap:6px"><input type="checkbox" name="ds" style="width:auto"> ${esc(tr('شحن مباشر: يسلّم المورد البضاعة إلى عنوان العميل في أمر البيع'))}</label></div>
    <div class="tw"><table><thead><tr><th>${esc(tr('الصنف'))}</th><th class="r">${esc(tr('غير مغطى'))}</th><th class="r">${esc(tr('المتوفر'))}</th><th class="r">${esc(tr('الكمية'))}</th><th class="r">${esc(tr('السعر'))}</th></tr></thead><tbody>
    ${mine.map(r => { const need = +r.open - +r.pegged; return `<tr><td><span class="num">${esc(r.code)}</span> <span data-nt>${esc(r.name)}</span></td><td class="r num">${need}</td><td class="r num">${r.free == null ? '—' : +r.free}</td>
      <td class="r"><input type="number" min="0" max="${need}" step="0.001" value="${r.free == null ? need : Math.max(need - +r.free, 0)}" data-bq="${r.line}" style="width:80px" aria-label="${esc(tr('الكمية'))}"></td><td class="r"><input type="number" min="0" step="0.01" value="${r.price == null ? '' : +r.price}" data-bp="${r.line}" style="width:90px" aria-label="${esc(tr('السعر'))}"></td></tr>`; }).join('')}</tbody></table></div>`, {
    ok: 'إنشاء أمر الشراء', onOk: async f => { if (!f.s) throw new Error(tr('اختر المورد'));
      const ls = mine.map(r => ({ line: r.line, qty: +$(`[data-bq="${r.line}"]`, d).value || 0, price: +$(`[data-bp="${r.line}"]`, d).value || 0 })).filter(x => x.qty > 0); if (!ls.length) throw new Error(tr('أدخل كمية لبند واحد على الأقل'));
      const id = await db.rpc('so_purchase', { p_order: soId, p_doc: { supplier: f.s, dropship: !!f.ds, expected: f.ex || null, lines: ls } }); toast(tr('أُنشئ أمر الشراء')); location.hash = '#/porders/' + id; } });
}
// a count: its differences against the company's limits, and the approval by a manager who did not count
async function countApprBox(page, c) {
  if (!can('stockadj') && !has('owner', 'admin', 'finance')) return;
  let v; try { v = await db.rpc('count_variance', { p_id: c.id }); } catch (e) { return; }
  if (!v.needs && !v.appr_at) return;
  const box = document.createElement('div'); box.className = 'card';
  box.innerHTML = `<div class="row" style="gap:10px;flex-wrap:wrap;align-items:center"><b>${esc(tr('اعتماد فروقات الجرد'))}</b>
    <span class="small">${esc(tr('قيمة الفروقات التقديرية'))}: <b>${money(v.total)}</b>${+v.limit_total ? ' · ' + esc(tr('الحد')) + ' ' + money(v.limit_total) : ''}${+v.limit_line ? ' · ' + esc(tr('حد الصنف')) + ' ' + money(v.limit_line) : ''}</span>
    ${v.approved ? bdg('معتمدة', 'ok') + ` <span class="small muted">${esc(v.appr_by || '')} · ${fdate(v.appr_at)} · <span data-nt>${esc(v.appr_note || '')}</span></span>` : v.stale ? bdg('تغيّر العد بعد الاعتماد', 'bad') : bdg('تحتاج اعتمادا قبل الترحيل', 'wait')}
    ${!v.approved && has('owner', 'admin', 'finance') ? `<button type="button" class="btn pri sm" id="snca">${esc(tr('اعتماد الفروقات'))}</button>` : ''}</div>`;
  const h = $('.head', page); if (h) h.after(box); else page.prepend(box);
  const b = $('#snca', box); if (b) b.onclick = () => modal(tr('اعتماد فروقات الجرد'), `${tbl([{ t: 'الصنف', h: l => `<span class="num">${esc(l.code)}</span> <span data-nt>${esc(l.name)}</span>` }, { t: 'الفرق', r: 1, h: l => `<span class="num ${+l.diff < 0 ? 'bad' : 'ok'}">${+l.diff}</span>` }, { t: 'القيمة', r: 1, h: l => money(l.value) }], v.lines, { search: false })}
    ${field('سبب الفروقات وملاحظة الاعتماد', '<textarea name="n" rows="2" maxlength="500" required></textarea>', 'wide')}<p class="small muted">${esc(tr('يعتمد الفروقات شخص لم يفتح الجرد ولم يشارك في العد. أي تعديل على العد بعد الاعتماد يلغيه.'))}</p>`,
    { ok: 'اعتماد', onOk: async f => { await db.rpc('count_approve', { p_id: c.id, p_note: f.n }); toast(tr('اعتُمدت الفروقات')); route(); } });
}
