/* ===== 0341: sales, customer service and supply chain fixes (free batch, 23 Dec 2026) =====
   selFind: a long customer / supplier list gets a search box (Arabic letters folded) and asks the server (party_find) for what the
   list does not hold. Intercompany credit notes in «الوارد من شركات المجموعة». The shop's payment methods. An item's minimum price.
   Standard cost variance periods kept. Serial numbers traced through production. The till's warehouse. Plain logic: salesfixpure.js. */

/* ---------- 1. a searchable customer or supplier list ---------- */
// sel = a <select> of parties; kind = 'customer' | 'supplier' (null: both). Short lists stay as they are.
function selFind(sel, kind, min = 30) {
  if (!sel || sel.dataset.sf || !sel.isConnected) return;
  sel.dataset.sf = '1';
  // the options themselves are kept (0369), with whatever a screen put on them; a screen that fills the list again gives a new set
  const read = () => [...sel.options].map(n => ({ v: n.value, t: n.textContent, n })); let all = read(), mine = null;
  if (all.length < min && !sel.dataset.cap) return;
  const box = document.createElement('input');
  box.type = 'search'; box.className = 'sfq'; box.autocomplete = 'off'; box.style.marginBottom = '4px';
  box.placeholder = tr(kind === false ? 'بحث في القائمة' : 'ابحث بالاسم أو الجوال أو الرقم الضريبي'); box.setAttribute('aria-label', tr('بحث في القائمة'));
  sel.before(box);
  const draw = (rows, want) => {
    const cur = want != null ? want : sel.value, on = new Set(sel.multiple ? [...sel.selectedOptions] : [(all.find(r => r.v === cur) || {}).n]), has = new Set(rows), keep = all.filter(r => on.has(r.n) && !has.has(r)).concat(rows);
    const top = sel.scrollTop; sel.replaceChildren(...(mine = keep.map(r => r.n))); if (sel.multiple) { sel.scrollTop = top; return; }
    if (keep.some(r => r.v === cur)) sel.value = cur;
    else if (keep.length) { sel.value = keep[0].v; sel.dispatchEvent(new Event('change', { bubbles: true })); }
  };
  let tm = null, seq = 0;
  box.addEventListener('input', () => {
    if (mine && (sel.options.length !== mine.length || [...sel.options].some((o, i) => o !== mine[i]))) all = read();
    const q = box.value, hit = SFX.findMatch(all, q);
    // one match: it becomes the choice before the list is redrawn, so the old choice is not kept on top of it
    const one = !sel.multiple && hit.length === 1 && sel.value !== hit[0].v ? hit[0].v : null;
    draw(hit.length ? hit : all, one);
    if (one != null) sel.dispatchEvent(new Event('change', { bubbles: true }));
    clearTimeout(tm);
    if (kind === false || q.trim().length < 2 || !S.cid) return;
    const my = ++seq;
    // the server holds every customer, even those a long list did not load
    tm = setTimeout(async () => {
      const rows = await db.rpc('party_find', { p_company: S.cid, p_kind: kind || null, p_q: q.trim(), p_limit: 30 }).catch(() => []);
      if (my !== seq || !Array.isArray(rows)) return;
      const have = new Set(all.map(r => r.v)); let added = 0;
      rows.forEach(r => { if (!have.has(r.id) && r.active !== false) { const n = document.createElement('option'); n.value = r.id; n.textContent = r.name; all.push({ v: r.id, t: r.name, n }); added++; if (typeof sel.sfAdd === 'function') sel.sfAdd(r); } });
      if (added) draw(SFX.findMatch(all, box.value));
    }, 300);
  });
}

// 0369: any long list in a form (500 employees, a chart of accounts) gets the same box
function longSelects(root) { $$('select', root).forEach(s => { if (s.options.length >= 30 && s.parentElement && s.parentElement.querySelector(':scope > label') && !s.querySelector('optgroup') && !s.dataset.nofind && !s.parentElement.querySelector('input[type=search]')) selFind(s, false); }); }

/* ---------- 2. intercompany credit notes (the sister's inbox) ---------- */
async function icCnList(page) {
  const rows = await db.get('ic_cn_docs', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 500 }).catch(() => []);
  const cos = rows.length ? await db.rpc('group_sisters', { p_company: S.cid }).catch(() => []) : [], cm = {}; cos.forEach(c => cm[c.id] = c.name);
  const box = document.createElement('div'); box.className = 'card'; page.appendChild(box);
  box.innerHTML = `<h2 style="margin-top:0">${esc(tr('إشعارات دائنة من شركات المجموعة'))}</h2><p class="small muted">${esc(tr('إذا أصدرت الشقيقة إشعارا دائنا على فاتورتها، يصل هنا ويصبح مرتجع مشتريات على فاتورة المورد بضغطة.'))}</p>
    ${tbl([{ t: 'البائع', h: d => esc(cm[d.src_company] || '') }, { t: 'رقم الإشعار', h: d => `<span class="num">${esc(d.src_no)}</span>` }, { t: 'التاريخ', h: d => fdate(d.src_date) }, { t: 'الإجمالي', r: 1, h: d => money(d.total) },
      { t: 'الحالة', h: d => badge(d.status) }], rows, { empty: 'لا توجد إشعارات واردة', onRow: true })}`;
  bindRows(box, rows, d => location.hash = '#/icinbox/cn-' + d.id);
}
async function icCnView(page, id) {
  const v = await db.rpc('ic_cn_view', { p_id: id }), pend = v.status === 'pending';
  page.innerHTML = `<div class="head"><div><a href="#/icinbox" class="small back">${esc(tr('الوارد من شركات المجموعة'))}</a><h1>${esc(tr('إشعار دائن'))} · ${esc(v.seller)} · <span class="num">${esc(v.src_no)}</span></h1>
      <div class="muted">${fdate(v.src_date)} · ${money(v.total)} · ${esc(tr('على فاتورتها'))} <span class="num">${esc(v.inv_no || '')}</span></div></div>
      <div class="row" style="gap:6px">${v.bill_id ? `<a class="btn" href="#/purchases/${v.bill_id}">${esc(tr('فاتورة المورد'))} <span class="num">${esc(v.bill_no || '')}</span></a>` : ''}${v.cn_id ? `<a class="btn" href="#/purchases/${v.bill_id}">${esc(tr('المرتجع'))}</a>` : ''}</div></div>
    ${v.ic_status !== 'billed' ? `<div class="note">${esc(tr('لم تُنشأ فاتورة المورد من فاتورة الشقيقة بعد: أنشئها أولا ثم سجّل الإشعار.'))} <a href="#/icinbox">${esc(tr('الوارد'))}</a></div>` : ''}
    <div class="card">${v.reason ? `<p>${esc(tr('السبب'))}: ${esc(v.reason)}</p>` : ''}${tbl([{ t: 'البند', h: l => `${esc(l.name || '')}<div class="small muted num">${esc(l.code || '')}</div>` }, { t: 'الكمية', r: 1, h: l => qtyTxt(l.qty) },
      { t: 'السعر', r: 1, h: l => money(l.price) }, { t: 'الضريبة', r: 1, h: l => money(l.vat) }, { t: 'في فاتورة المورد', h: l => l.bill_line ? `<span class="badge ok">${esc(tr('مطابق'))}</span>` : `<span class="badge bad">${esc(tr('بلا مقابل'))}</span>` }], v.lines, { search: false, page: false })}
      ${pend ? `<div id="iccne"></div><div class="row" style="gap:8px;margin-top:10px"><button class="btn pri" id="iccnp">${esc(tr('تسجيل مرتجع المشتريات'))}</button><button type="button" class="btn danger" id="iccnr">${esc(tr('رفض'))}</button></div>`
        : `<p>${badge(v.status)} ${esc(v.note || '')}</p>`}</div>`;
  if (!pend) return;
  $('#iccnp', page).onclick = e => busy(e.target, async () => { await db.rpc('ic_cn_post', { p_id: id, p_date: null }); toast(tr('سُجّل مرتجع المشتريات')); route(); }).catch(er => showErr($('#iccne', page), er));
  $('#iccnr', page).onclick = () => modal(tr('رفض'), field('السبب', '<textarea name="r" rows="2" required></textarea>'), { ok: 'رفض', onOk: async f => { await db.rpc('ic_cn_reject', { p_id: id, p_reason: f.r }); route(); } });
}

/* ---------- 3. the shop's payment methods ---------- */
async function shopPayCard(box, mgr) {
  const [p] = await db.get('shop_pay_settings', { company_id: 'eq.' + S.cid }).catch(() => []), v = p || { methods: [] }, has = k => (v.methods || []).includes(k), dis = mgr ? '' : 'disabled';
  const el = document.createElement('form'); el.className = 'card'; el.id = 'sfpay'; box.appendChild(el);
  el.innerHTML = `<h2 style="margin-top:0">${esc(tr('طرق الدفع في المتجر'))}</h2><p class="small muted">${esc(tr('يختار المشتري إحدى الطرق التي تقبلها منشأتك. التحويل إلى حساب منشأتك، وتؤكد وصوله من كشف حسابك. لا يأخذ وعد أي مبلغ.'))}</p>
    <label class="row" style="gap:6px"><input type="checkbox" name="cod" style="width:auto" ${has('cod') ? 'checked' : ''} ${dis}> ${esc(tr('الدفع عند الاستلام'))}</label>
    <label class="row" style="gap:6px"><input type="checkbox" name="transfer" style="width:auto" ${has('transfer') ? 'checked' : ''} ${dis}> ${esc(tr('تحويل بنكي'))}</label>
    <div class="fg">${field('الآيبان', inp('iban', v.iban || '', `dir="ltr" maxlength="34" placeholder="SA00 0000 0000 0000 0000 0000" ${dis}`))}${field('البنك', inp('bank', v.bank || '', `maxlength="80" ${dis}`))}${field('اسم صاحب الحساب', inp('holder', v.holder || '', `maxlength="120" ${dis}`))}</div>
    <p class="small muted">${esc(tr('الدفع بالبطاقة يحتاج مزود دفع باشتراك لكل منشأة، وينتظر قرار المالك.'))}</p><div id="sfpe"></div>${mgr ? `<button class="btn pri">${esc(tr('حفظ'))}</button>` : ''}`;
  if (!mgr) return;
  el.onsubmit = async e => { e.preventDefault(); const f = formData(el), m = ['cod', 'transfer'].filter(k => f[k]);
    if (f.iban && !SFX.ibanNorm(f.iban)) return showErr($('#sfpe', el), new Error(tr('تحقق من الآيبان: أرقام التحقق لا تطابق')));
    try { await db.rpc('shop_pay_set', { p_company: S.cid, p_methods: m, p_iban: f.iban || null, p_bank: f.bank || null, p_holder: f.holder || null }); toast(tr('تم الحفظ')); } catch (er) { showErr($('#sfpe', el), er); } };
}
const SF_PAY = { cod: 'الدفع عند الاستلام', transfer: 'تحويل بنكي' };
// the order's payment in the shop order's window: the method, and for a transfer its confirmation
function shopPayInfo(r) {
  if (!r.pay_method) return '';
  return `<p class="small">${esc(tr('طريقة الدفع'))}: <b>${esc(tr(SF_PAY[r.pay_method] || r.pay_method))}</b>${r.pay_method === 'transfer' ? (r.paid_at ? ` · <span class="badge ok">${esc(tr('وصل التحويل'))}</span> <span class="num">${esc(r.pay_ref || '')}</span> ${x5Time(r.paid_at)}`
    : ` · <span class="badge wait">${esc(tr('بانتظار التحويل'))}</span> <button type="button" class="btn sm" id="sfpc">${esc(tr('تأكيد وصول التحويل'))}</button>`) : ''}</p>`;
}
function shopPayBind(d, r) {
  const b = $('#sfpc', d); if (!b) return;
  b.onclick = () => modal(tr('تأكيد وصول التحويل'), field('رقم الحوالة أو مرجعها في كشف الحساب', inp('ref', '', 'required maxlength="80" dir="ltr"')),
    { onOk: async f => { await db.rpc('shop_pay_confirm', { p_id: r.id, p_ref: f.ref }); d.close(); toast(tr('أُكّد التحويل')); route(); } });
}

/* ---------- 4. an item's minimum price (quotes, orders, invoices and the till) ---------- */
function minPriceCard(box, mgr, its, hasRules) {
  const el = document.createElement('div'); el.className = 'card'; box.appendChild(el);
  el.innerHTML = `<h2 style="margin-top:0">${esc(tr('السعر الأدنى للصنف'))}</h2><p class="small muted">${esc(tr('البيع تحت السعر الأدنى يحتاج اعتماد المدير في العرض والأمر والفاتورة، ويُرفض في نقطة البيع إلا للمالك ومدير النظام والمالية.'))}</p>
    ${hasRules ? '' : `<div class="note">${esc(tr('لم تُحفظ قواعد الخصم بعد: يُطبّق حد خصم الكاشير في نقطة البيع على العروض والأوامر والفواتير أيضا.'))} <b class="num">${n0((S.company || {}).pos_max_disc ?? 10)}%</b></div>`}
    ${tbl([{ t: 'الصنف', h: i => `<span class="num">${esc(i.code)}</span> ${esc(i.name)}` }, { t: 'سعر البيع', r: 1, h: i => money(i.sale_price) }, { t: 'السعر الأدنى', r: 1, h: i => money(i.min_price) },
      { t: '', h: i => mgr ? `<button type="button" class="btn sm" data-mpx="${i.id}">${esc(tr('إلغاء'))}</button>` : '' }], its.filter(i => i.min_price != null), { empty: 'لا توجد أصناف بسعر أدنى', search: false })}
    ${mgr ? `<div class="row" style="gap:8px;margin-top:8px;flex-wrap:wrap"><select id="sfmi" aria-label="${esc(tr('الصنف'))}">${its.map(i => opt(i.id, i.code + ' · ' + i.name)).join('')}</select><input id="sfmp" type="number" min="0" step="0.01" style="width:120px" placeholder="${esc(tr('السعر الأدنى'))}" aria-label="${esc(tr('السعر الأدنى'))}"><button type="button" class="btn" id="sfms">${esc(tr('حفظ'))}</button></div>` : ''}`;
  if (!mgr) return;
  selFind($('#sfmi', el), null, 60);
  $('#sfms', el).onclick = e => busy(e.target, async () => { const v = $('#sfmp', el).value; if (v === '') throw new Error(tr('أدخل السعر')); await db.rpc('item_min_price_set', { p_item: $('#sfmi', el).value, p_price: +v }); toast(tr('تم الحفظ')); route(); }).catch(er => toast(er.message));
  $$('[data-mpx]', el).forEach(b => b.onclick = async () => { await db.rpc('item_min_price_set', { p_item: b.dataset.mpx, p_price: null }); route(); });
}

/* ---------- 5. standard cost variances: a period kept as it stood ---------- */
async function svSnapCard(page, from, to) {
  const rows = await db.get('std_var_snaps', { company_id: 'eq.' + S.cid, order: 'date_to.desc', limit: 60, select: 'id,date_from,date_to,totals,note,by_name,created_at' }).catch(() => []);
  const can2 = has('owner', 'admin', 'finance') || can('je'), el = document.createElement('div'); el.className = 'card'; page.appendChild(el);
  el.innerHTML = `<div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:8px"><h2 style="margin:0">${esc(tr('الفترات المقفلة'))}</h2>${can2 ? `<button type="button" class="btn" id="svsc">${esc(tr('إقفال هذه الفترة'))}</button>` : ''}</div>
    <p class="small muted">${esc(tr('الإقفال يحفظ تقرير الانحرافات كما هو في نهاية الفترة ولا يتغير بعدها. لا يُرحّل قيد للانحرافات: ترحيلها يغيّر طريقة تقييم المخزون، وينتظر قرار المالك.'))}</p>
    ${tbl([{ t: 'الفترة', h: s => `${fdate(s.date_from)} — ${fdate(s.date_to)}` }, { t: 'المعياري', r: 1, h: s => money((s.totals || {}).std) }, { t: 'الفعلي', r: 1, h: s => money((s.totals || {}).actual) },
      { t: 'الانحراف الكلي', r: 1, h: s => money((s.totals || {}).total) }, { t: 'أقفلها', h: s => `${esc(s.by_name || '')}<div class="small muted">${x5Time(s.created_at)}</div>` }, { t: '', h: s => `<button type="button" class="btn sm" data-svp="${s.id}">${esc(tr('طباعة'))}</button>` }], rows, { empty: 'لا فترات مقفلة', search: false })}`;
  if ($('#svsc', el)) $('#svsc', el).onclick = () => modal(tr('إقفال هذه الفترة'), `<p>${fdate(from)} — ${fdate(to)}</p>${field('ملاحظة', inp('n', '', 'maxlength="300"'), 'wide')}`,
    { onOk: async f => { await db.rpc('std_var_close', { p_company: S.cid, p_from: from, p_to: to, p_note: f.n || null }); toast(tr('أُقفلت الفترة')); route(); } });
  $$('[data-svp]', el).forEach(b => b.onclick = async () => { const [s] = await db.get('std_var_snaps', { id: 'eq.' + b.dataset.svp }); if (!s) return;
    const t = s.totals || {}, n = document.createElement('div');
    n.innerHTML = `<h2>${esc((S.company || {}).name || '')}</h2><h3>${esc(tr('انحرافات التكلفة المعيارية'))} · ${fdate(s.date_from)} — ${fdate(s.date_to)}</h3>
      <table class="lines"><tbody>${[['المعياري', t.std], ['الفعلي', t.actual], ['انحراف سعر المواد', t.price], ['انحراف كمية المواد', t.usage], ['انحراف كفاءة التشغيل', t.eff], ['انحراف إنفاق التشغيل', t.spend], ['الانحراف الكلي', t.total]].map(([k, x]) => `<tr><td>${esc(tr(k))}</td><td class="num">${money(x)}</td></tr>`).join('')}</tbody></table>
      <table class="lines" style="margin-top:10px"><thead><tr><th>${esc(tr('الأمر'))}</th><th>${esc(tr('الصنف'))}</th><th>${esc(tr('المعياري'))}</th><th>${esc(tr('الفعلي'))}</th><th>${esc(tr('الكلي'))}</th></tr></thead><tbody>
      ${((s.data || {}).rows || []).map(o => `<tr><td class="num">${esc(o.no)}</td><td>${esc(o.name)}</td><td class="num">${money(o.std_total)}</td><td class="num">${money(o.actual)}</td><td class="num">${money(o.total_var)}</td></tr>`).join('')}</tbody></table>
      <p class="small">${esc(tr('أقفلها'))}: ${esc(s.by_name || '')} · ${x5Time(s.created_at)}${s.note ? ' · ' + esc(s.note) : ''}</p>`;
    printBlock(n, tr('انحرافات التكلفة المعيارية')); });
}

/* ---------- 6. a serial number through production ---------- */
async function snTraceTab(page, head, q) {
  const s = (q && q.get('s')) || '', rows = s ? await db.rpc('sn_mo_trace', { p_company: S.cid, p_serial: s }).catch(e => { toast(e.message); return []; }) : [];
  page.innerHTML = head + `<form id="sntq" class="row" style="gap:6px;margin-bottom:10px;flex-wrap:nowrap"><input type="search" name="s" dir="ltr" value="${esc(s)}" placeholder="${esc(tr('الرقم التسلسلي'))}" aria-label="${esc(tr('الرقم التسلسلي'))}"><button class="btn">${esc(tr('بحث'))}</button></form>
    <div class="card" id="sntt">${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.serial)}</span>` }, { t: 'المكوّن', h: r => esc(r.item) }, { t: 'الحركة', h: r => `<span class="badge ${r.dir > 0 ? 'info' : ''}">${esc(tr(r.dir > 0 ? 'صُرف للأمر' : 'أُرجع للمخزون'))}</span>` },
      { t: 'أمر الإنتاج', h: r => `<a href="#/mfgexec/${r.mo}" class="num">${esc(r.mo_no)}</a> ${badge(r.status)}` }, { t: 'المنتج', h: r => `${esc(r.product)}${r.batch ? `<div class="small muted">${esc(tr('الدفعة'))} <span class="num">${esc(r.batch)}</span></div>` : ''}` }, { t: 'التاريخ', h: r => x5Time(r.at) }],
      rows, { empty: s ? 'لم يدخل هذا الرقم في أمر إنتاج' : 'اكتب الرقم التسلسلي للمكوّن', search: false })}</div>`;
  $('#sntq', page).onsubmit = e => { e.preventDefault(); location.hash = '#/trace?t=sn&s=' + encodeURIComponent(formData(e.target).s.trim()); };
}
// the issue / return window of an order: a box of serial numbers for each material tracked by serial number
async function mfxSnPrep(rows) {
  const ids = [...new Set(rows.map(r => r.item).filter(Boolean))];
  if (!ids.length) return new Set();
  const its = await db.get('items', { id: 'in.(' + ids.join(',') + ')', track_serial: 'is.true', select: 'id' }).catch(() => []);
  return new Set(its.map(i => i.id));
}
const mfxSnBox = (item, set) => set.has(item) ? `<textarea data-sn="${item}" rows="2" dir="ltr" style="width:100%;margin-top:4px" placeholder="${esc(tr('الأرقام التسلسلية، رقم في كل سطر (فارغ = الأقدم في المستودع)'))}" aria-label="${esc(tr('الأرقام التسلسلية'))}"></textarea>` : '';
function mfxSnRead(d) { const o = {}; $$('[data-sn]', d).forEach(t => { const v = SFX.snParse(t.value); if (v.length) o[t.dataset.sn] = v; }); return Object.keys(o).length ? o : null; }

/* ---------- 7. the till's warehouse ---------- */
async function posWhField() {
  const ws = (await whList()).filter(w => w.active); if (ws.length < 2) return '';
  const mine = await db.rpc('my_wh', { p_company: S.cid }).catch(() => null), def = mine || (ws.find(w => w.is_default) || ws[0]).id;
  return field('تبيع الوردية من مستودع', `<select name="wh">${ws.map(w => opt(w.id, whName(w) + (w.is_default ? ' ★' : ''), def)).join('')}</select>`, 'wide');
}
