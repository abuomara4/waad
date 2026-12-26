'use strict';
/* «نقطة البيع» (#/pos): a till for shops on any tablet or phone browser. The cashier opens a shift with the cash float, picks
   items by tapping, typing or scanning the barcode (camera too), gives a discount within the company's limit, takes cash, card,
   a cheque, or a mix of them (the rest on credit), and pos_sale posts a simplified sales invoice on the shift, records the receipts, takes the stock out,
   sends it to ZATCA when linked, and prints a small receipt with the QR. Closing the shift counts the cash and prints the Z
   report; a shortage or overage is posted at once (0144). */
const POS_CASH = 'عميل نقدي';
// a document's VAT as the server posts it (0268, ZATCA standard ch. 10): per rate, round(Σ line amounts × rate / 100) — not the
// sum of each line rounded. rows = [[amount, rate], …]; used by the till, the restaurant and the invoice form.
function vatByRate(rows) {
  const by = {}; rows.forEach(([a, r]) => { r = n0(r); if (r) by[r] = (by[r] || 0) + Math.round(n0(a) * 100); });
  return Object.keys(by).reduce((v, r) => { const c = Math.round(by[r] * +r); return v + Math.sign(c) * Math.floor((Math.abs(c) + 50) / 100); }, 0) / 100;
}
const posUid = () => ((S.session || {}).user || {}).id;
VIEWS['#/pos'] = async (page, arg, q) => {
  if (!can('sales')) { page.innerHTML = `<div class="note">${esc(tr('نقطة البيع لمن لديه صلاحية المبيعات.'))}</div>`; return; }
  const [shifts, items, units, custs, promos] = await Promise.all([db.get('pos_shifts', { company_id: 'eq.' + S.cid, opened_by: 'eq.' + posUid(), status: 'eq.open', select: 'id,no,opened_at,opening_float' }).catch(() => []),
    db.get('items', { company_id: 'eq.' + S.cid, active: 'eq.true', order: 'name', select: 'id,code,name,name_en,barcode,plu,sale_price,vat_rate,type,track_serial,unit,category' }).then(r => r.filter(i => !F74.sys(i.code))),
    db.get('item_units', { company_id: 'eq.' + S.cid, select: 'item_id,name,factor,barcode' }).catch(() => []),
    db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.customer', order: 'name', select: 'id,name,vat_no' }),
    db.rpc('pos_promos_active', { p_company: S.cid }).catch(() => []), scaleLoad()]);   // 0357: the shop scale's barcodes, kept for selling offline
  const shift = shifts[0], mgr = has('owner', 'admin', 'finance'), lim = n0((S.company || {}).pos_max_disc ?? 10);
  const headBtns = `<button type="button" class="btn" id="phs">${esc(tr('سجل الورديات'))}</button>${has('owner', 'admin', 'finance') ? `<button type="button" class="btn" id="pst">${esc(tr('إعدادات'))}</button>` : ''}`;
  const bindHead = () => {
    setTimeout(() => { if (q && q.get && q.get('set') === '1' && $('#pst', page) && page.isConnected) $('#pst', page).click(); }, 0);   // #/offline lands here
    $('#phs', page).onclick = () => posHistory();
    // «زائدة» 2026-12-22: the offline sale switch (was #/offline) sits in the POS settings with the cashier's discount limit
    const own = has('owner', 'admin');
    if ($('#pst', page)) $('#pst', page).onclick = () => { const d = modal(tr('إعدادات نقطة البيع'), `${own ? `<div class="fg">${field('أعلى خصم يعطيه الكاشير %', inp('d', lim, 'type="number" min="0" max="100" step="0.5" required'))}</div>
      <p class="muted small">${esc(tr('المالك ومدير النظام والمالية يتجاوزون الحد. الحد يُفحص في الخادم عند كل بيع.'))}</p>
      <label class="row" style="gap:8px"><input type="checkbox" name="bs" style="width:auto" ${(S.company || {}).branch_stock ? 'checked' : ''}> ${esc(tr('كل فرع يبيع من مستودعه'))}</label>
      <p class="muted small">${esc(tr('عند التفعيل تبيع وردية الكاشير والمستندات بلا مستودع محدد من مستودع فرع البائع، لا من المستودع الافتراضي. انقل رصيد كل فرع إلى مستودعه قبل التفعيل. ويختار الكاشير مستودعا آخر من فروعه عند فتح الوردية.'))}</p>` : ''}<div id="posoff"></div>`, own ? {
      wide: true, onOk: async f => { await db.upd('companies', { id: 'eq.' + S.cid }, { pos_max_disc: +f.d, branch_stock: !!f.bs }); await loadContext(); toast(tr('تم الحفظ')); route(); } } : { wide: true });
      if (typeof offCard === 'function') offCard($('#posoff', d), 'pos').catch(e => toast(e.message)); };
  };
  if (!shift) {
    page.innerHTML = `<div class="head"><div><h1>${esc(tr('نقطة البيع'))}</h1><div class="muted">${esc(tr('ابدأ ورديتك بعدّ النقد الموجود في الصندوق.'))}</div></div><div class="row" style="gap:6px">${headBtns}</div></div>
      <div class="card" style="max-width:420px"><h2>${esc(tr('فتح وردية'))}</h2><form id="pof" class="fg">${field('النقد في الصندوق عند البدء', inp('f', '0', 'type="number" min="0" step="0.01" required inputmode="decimal"'), 'wide')}${typeof posWhField === 'function' ? await posWhField().catch(() => '') : ''}
        <div class="wide"><div id="poe"></div><button class="btn pri" id="pob" style="min-height:44px">${esc(tr('فتح الوردية'))}</button></div></form></div>`;
    bindHead();
    $('#pof', page).onsubmit = async e => { e.preventDefault(); const f = formData(e.target);
      try { await busy($('#pob', page), async () => { await db.rpc('pos_shift_open', Object.assign({ p_company: S.cid, p_float: +f.f || 0 }, f.wh ? { p_wh: f.wh } : {})); route(); }); } catch (er) { showErr($('#poe', page), er); } };
    return;
  }
  const sellable = items.filter(i => !i.track_serial && !/^PRJ-/.test(i.code || ''));   // project hours / claims items are invoiced from the project
  const cart = [];   // { it, qty, disc }
  const priceOf = l => l.bc ? l.price : r2(n0(l.it.sale_price) * (1 - n0(l.disc) / 100));   // 0357: a price label (bc) keeps its printed total
  const find = v => { v = String(v || '').trim(); if (!v) return null;
    const it = sellable.find(i => i.barcode === v || i.code === v); if (it) return { it, f: 1 };
    const u = units.find(x => x.barcode === v); if (u) { const i2 = sellable.find(i => i.id === u.item_id); if (i2) return { it: i2, f: +u.factor }; }
    const sc = scaleHit(v, sellable); if (sc) return { it: sc.it, f: sc.qty, sc };
    const byName = sellable.filter(i => arHit([i.name, i.name_en], v));
    return byName.length === 1 ? { it: byName[0], f: 1 } : null; };
  let coupon = null;   // { code, pct, items, category } from pos_coupon_check (0180)
  let gift = null;     // { code, balance } from gift_card_check (0207): a gift card or customer credit pays part of the bill
  let saleKey = null;  // the sale's own key (0262): the same cart sent again after a lost answer returns the first invoice, never a second one
  const extra = it => Math.max(promoPct(promos, it), coupon && promoFits(coupon, it) ? +coupon.pct : 0);   // promotion %, on top of which the cashier's limit applies
  const add = (it, q = 1) => { const l = cart.find(x => x.it.id === it.id && !x.bc); if (l) l.qty = OP57.r3(l.qty + q); else cart.push({ it, qty: q, disc: Math.max(extra(it), n0($('#pdall', page) && $('#pdall', page).value)) }); draw(); };
  const tot = () => { let net = 0, disc = 0; const vr = []; const lb = cartLabels(cart); cart.forEach(l => { if (l.bc) return; const p = priceOf(l), a = r2(l.qty * p); net += a; vr.push([a, sVat(n0(l.it.vat_rate == null ? 15 : l.it.vat_rate))]); disc += r2(l.qty * (n0(l.it.sale_price) - p)); });
    net += lb.net; const vat = r2(vatByRate(vr.concat(lb.vr)) + lb.vat); return { net: r2(net), vat, total: r2(net + vat), disc: r2(disc) }; };
  const addLabel = sc => { cart.push({ it: sc.it, qty: sc.qty, price: sc.price, disc: 0, bc: sc.bc, value: sc.value, incl: sc.incl }); draw(); };
  const okDisc = (d, it) => mgr || d <= (it ? extra(it) : 0) + lim + 0.0001;
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('نقطة البيع'))}</h1><div class="muted">${esc(tr('وردية'))} <span class="num">${esc(shift.no)}</span> · ${esc(tr('منذ'))} <span class="num">${esc(saT(shift.opened_at).slice(11))}</span></div></div>
      <div class="row" style="gap:6px;flex-wrap:wrap">${headBtns}${typeof posRetBtns === 'function' ? posRetBtns() : ''}<button type="button" class="btn danger" id="pcl">${esc(tr('إغلاق الوردية'))}</button></div></div>
    <div class="pos" style="display:grid;grid-template-columns:minmax(0,3fr) minmax(280px,2fr);gap:14px">
      <div><div class="row" style="gap:8px;margin-bottom:10px"><input id="psc" aria-label="${esc(tr('بحث عن صنف'))}" placeholder="${esc(tr('امسح الباركود أو اكتب اسم الصنف أو رمزه'))}" autocomplete="off" style="flex:1">
        ${'BarcodeDetector' in window ? `<button type="button" class="btn" id="pcam">${esc(tr('الكاميرا'))}</button>` : ''}</div><div class="small" id="pmsg" role="status"></div>
        <div id="pgrid" style="display:grid;grid-template-columns:repeat(auto-fill,minmax(130px,1fr));gap:8px;margin-top:8px"></div></div>
      <div class="card" style="align-self:start"><div id="pcart"></div>
        <div class="fg" style="margin-top:10px">${field('خصم على كل الأصناف %', inp('dall', '', `id="pdall" type="number" min="0" max="${mgr ? 100 : lim}" step="0.5" placeholder="0"`), 'wide')}
          <div class="wide"><label for="pcp">${esc(tr('كوبون'))}</label><div class="row" style="gap:6px"><input id="pcp" dir="ltr" maxlength="20" autocomplete="off" style="flex:1;text-transform:uppercase"><button type="button" class="btn" id="pcpb">${esc(tr('تطبيق'))}</button></div><div class="small" id="pcpm" role="status">${promos.length ? esc(tr('عروض سارية')) + ': ' + promos.map(p => esc(uN(p.name)) + ' <span class="num">' + +p.pct + '%</span>').join(' · ') : ''}</div></div>
          <div class="wide"><label for="pgc">${esc(tr('بطاقة هدية أو رصيد عميل'))}</label><div class="row" style="gap:6px"><input id="pgc" dir="ltr" maxlength="24" autocomplete="off" style="flex:1;text-transform:uppercase" placeholder="GC-"><button type="button" class="btn" id="pgcb">${esc(tr('تحقق'))}</button></div><div class="small" id="pgcm" role="status"></div></div>
          ${field('العميل', `<select id="pcu"><option value="">${esc(tr(POS_CASH))}</option>${custs.filter(c => c.name !== POS_CASH).map(c => opt(c.id, uN(c.name))).join('')}</select>`, 'wide')}<div class="wide" id="ploy"></div>
          ${field('طريقة الدفع', `<select id="ppm">${opt('cash', tr('نقدا'))}${opt('card', tr('شبكة / بطاقة'))}${opt('cheque', tr('شيك'))}${opt('credit', tr('آجل، بدون قبض'))}${opt('mix', tr('أكثر من طريقة'))}</select>`, 'wide')}
          <div class="wide" id="ppx"></div></div>
        <div id="perr"></div><button class="btn pri" id="pok" style="width:100%;margin-top:8px;min-height:48px">${esc(tr('إتمام البيع'))}</button></div></div>
    <div class="posbar" id="pbar"></div>`;
  bindHead();
  if (typeof selFind === 'function') selFind($('#pcu', page), 'customer');   // 0341: a long customer list is searched
  // cash: what the customer handed over and the change; cheque: its number, bank and date; mix: cash, card and cheque amounts —
  // whatever is left stays on credit
  const chqF = () => `<div class="fg">${field('رقم الشيك', '<input id="pqn" maxlength="30" dir="ltr" inputmode="numeric">')}${field('البنك', '<input id="pqb" maxlength="60">')}${field('تاريخ الاستحقاق', `<input id="pqd" type="date" value="${today()}" min="${today()}">`)}</div>`;
  const amtF = (id, t) => field(t, `<input id="${id}" type="number" min="0" step="0.01" inputmode="decimal">`);
  const payBox = () => { const m = $('#ppm', page).value, t = tot();
    $('#ppx', page).innerHTML = m === 'cash' ? `${field('المستلم من العميل', `<input id="prc" type="number" min="0" step="0.01" inputmode="decimal" placeholder="${money(t.total)}">`)}<div class="small" id="pchg"></div>`
      : m === 'cheque' ? chqF()
      : m === 'mix' ? `<div class="fg">${amtF('pmc', 'نقدا')}${amtF('pmd', 'شبكة / بطاقة')}${amtF('pmq', 'شيك')}</div><div id="pmqx"></div><div class="small" id="pchg"></div>` : '';
    const upd = () => { const t2 = tot();
      if ($('#prc', page)) { const g = n0($('#prc', page).value); $('#pchg', page).innerHTML = g ? (g >= t2.total ? `${esc(tr('الباقي للعميل'))} <b class="num">${money(r2(g - t2.total))}</b>` : `<span class="bad">${esc(tr('المستلم أقل من الإجمالي'))}</span>`) : ''; }
      if ($('#pmc', page)) { const paid = r2(n0($('#pmc', page).value) + n0($('#pmd', page).value) + n0($('#pmq', page).value)), rest = r2(t2.total - paid);
        if (n0($('#pmq', page).value) > 0 && !$('#pqn', page)) $('#pmqx', page).innerHTML = chqF(); else if (!(n0($('#pmq', page).value) > 0)) $('#pmqx', page).innerHTML = '';
        $('#pchg', page).innerHTML = rest < 0 ? `<span class="bad">${esc(tr('المدفوع أكبر من الإجمالي'))}</span>` : rest > 0 ? `${esc(tr('الباقي آجل على العميل'))} <b class="num">${money(rest)}</b>` : `<span class="ok">${esc(tr('مدفوع بالكامل'))}</span>`; } };
    ['#prc', '#pmc', '#pmd', '#pmq'].forEach(x => { if ($(x, page)) $(x, page).oninput = upd; }); upd(); };
  const grid = $('#pgrid', page), draw = () => {
    if ($('#perr', page) && $('#perr .err', page)) $('#perr', page).innerHTML = '';   // 0368: the cart changed, the last refusal is about another one
    const t = tot(); LS.set('waad.poscart.' + shift.id, cart.length ? cart.map(l => ({ id: l.it.id, qty: l.qty, disc: l.disc, bc: l.bc })) : null);
    $('#pcart', page).innerHTML = cart.length ? `<table class="lines" style="width:100%"><tbody>${cart.map((l, i) => l.bc ? labelRow(l, i) : `<tr><td>${esc(uN(l.it.name))}<div class="small muted num">${n0(l.disc) ? `<s>${money(l.it.sale_price)}</s> ` : ''}${money(priceOf(l))}</div></td>
        <td style="white-space:nowrap"><button class="btn sm" data-m="${i}" aria-label="-">−</button> <b class="num">${+l.qty}</b> <button class="btn sm" data-p="${i}" aria-label="+">+</button></td>
        <td class="num r">${money(r2(l.qty * priceOf(l)))}</td><td style="white-space:nowrap"><button class="btn sm" data-d="${i}" aria-label="${esc(tr('خصم'))}" title="${esc(tr('خصم'))}">${n0(l.disc) ? `<span class="num">${n0(l.disc)}%</span>` : '%'}</button> <button class="btn sm" data-x="${i}" aria-label="${esc(tr('حذف'))}">×</button></td></tr>`).join('')}</tbody></table>
      <p class="r" style="margin:8px 0 0">${t.disc ? `${esc(tr('الخصم'))} <span class="num">${money(t.disc)}</span> · ` : ''}${esc(tr('قبل الضريبة'))} <span class="num">${money(t.net)}</span> · ${esc(tr('الضريبة'))} <span class="num">${money(t.vat)}</span></p>
      <p class="r" style="font-size:1.4em;margin:4px 0 0"><b>${esc(tr('الإجمالي'))} <span class="num">${money(t.total)}</span></b></p>`
      : `<p class="muted">${esc(tr('السلة فارغة، اختر صنفا.'))}</p>`;
    // phones: the total and «complete sale» stay at the bottom of the screen while picking items
    $('#pbar', page).innerHTML = cart.length ? `<b>${esc(tr('الإجمالي'))} <span class="num">${money(t.total)}</span> <span class="small muted">(${OP57.r3(cart.reduce((a, l) => a + l.qty, 0))})</span></b>
      <button type="button" class="btn pri" id="pbgo">${esc(tr('السلة والدفع'))}</button>` : '';
    if ($('#pbgo', page)) $('#pbgo', page).onclick = () => $('#pcart', page).scrollIntoView({ behavior: 'smooth', block: 'start' });
    $$('[data-p]', page).forEach(b => b.onclick = () => { cart[+b.dataset.p].qty = OP57.r3(cart[+b.dataset.p].qty + 1); draw(); });
    $$('[data-m]', page).forEach(b => b.onclick = () => { const l = cart[+b.dataset.m]; l.qty = OP57.r3(l.qty - 1); if (l.qty <= 0) cart.splice(+b.dataset.m, 1); draw(); });
    $$('[data-x]', page).forEach(b => b.onclick = () => { cart.splice(+b.dataset.x, 1); draw(); });
    $$('[data-d]', page).forEach(b => b.onclick = () => { const l = cart[+b.dataset.d];
      modal(tr('خصم على') + ' ' + uN(l.it.name), `<div class="fg">${field('نسبة الخصم %', inp('d', l.disc || '', `type="number" min="0" max="${mgr ? 100 : lim}" step="0.5" required`))}</div>
        <p class="muted small">${esc(mgr ? tr('بلا حد لدورك.') : tr('أعلى خصم مسموح') + ' ' + lim + '%')}</p>`, {
        onOk: async f => { const d = n0(f.d); if (d < 0 || d > 100) throw new Error(tr('نسبة الخصم بين 0 و 100')); if (!okDisc(d, l.it)) throw new Error(tr('أعلى خصم مسموح') + ' ' + r2(extra(l.it) + lim) + '%'); l.disc = d; draw(); } }); });
    if ($('#ppx', page)) payBox();
    if (typeof posxCast === 'function') posxCast(cart, t, priceOf);   // 0329: the customer display
  };
  $('#pgcb', page).onclick = () => busy($('#pgcb', page), async () => { const code = $('#pgc', page).value.trim().toUpperCase();
    if (!code) { gift = null; $('#pgcm', page).textContent = ''; return; }
    try { const g = await db.rpc('gift_card_check', { p_company: S.cid, p_code: code });
      if (!g.usable || !(n0(g.balance) > 0)) { gift = null; $('#pgcm', page).innerHTML = `<span class="bad">${esc(tr(!g.usable ? 'البطاقة موقوفة أو منتهية' : 'لا رصيد في البطاقة'))}</span>`; return; }
      gift = { code: g.code, balance: n0(g.balance) };
      $('#pgcm', page).innerHTML = `<span class="ok">${esc(tr('رصيد البطاقة'))} <b class="num">${money(gift.balance)}</b> · ${esc(tr('يُخصم منه عند إتمام البيع'))}</span>`;
    } catch (e) { gift = null; $('#pgcm', page).textContent = e.message; } });
  $('#pcpb', page).onclick = () => busy($('#pcpb', page), async () => { const code = $('#pcp', page).value.trim();
    if (!code) { coupon = null; cart.filter(l => !l.bc).forEach(l => l.disc = Math.max(extra(l.it), n0($('#pdall', page).value))); return draw(); }
    try { const c = await db.rpc('pos_coupon_check', { p_company: S.cid, p_code: code, p_total: r2(cart.reduce((a, l) => a + l.qty * n0(l.it.sale_price), 0)) });
      coupon = Object.assign({ code }, c); cart.filter(l => !l.bc).forEach(l => l.disc = Math.max(l.disc || 0, extra(l.it))); $('#pcpm', page).textContent = tr('طُبّق الكوبون') + ': ' + c.name + ' ' + c.pct + '%'; draw();
    } catch (e) { coupon = null; $('#pcpm', page).textContent = e.message; } });
  $('#pdall', page).oninput = e => { let d = n0(e.target.value); if (d < 0 || !okDisc(d)) { d = d < 0 ? 0 : lim; e.target.value = d; toast(tr('أعلى خصم مسموح') + ' ' + lim + '%'); }   // 0368: what the box says is what the cart gets
    cart.filter(l => !l.bc).forEach(l => l.disc = Math.max(extra(l.it), d)); draw(); };
  $('#ppm', page).onchange = payBox;
  const showItems = q => { if (!q && typeof posxGrid === 'function' && posxGrid(grid, sellable, it => add(it))) return;   // 0329: favourites and categories
    const list = (q ? sellable.filter(i => arHit([i.name, i.name_en, i.code], q)) : sellable).slice(0, 60);
    grid.innerHTML = list.map(i => `<button type="button" class="card" data-i="${i.id}" style="text-align:start;padding:10px;cursor:pointer"><b>${esc(uN(i.name))}</b><div class="small muted num">${money(i.sale_price)}</div></button>`).join('')
      || `<p class="muted">${esc(tr('لا توجد أصناف مطابقة.'))}</p>`;
    $$('[data-i]', grid).forEach(b => b.onclick = () => add(sellable.find(i => i.id === b.dataset.i))); };
  const scan = v => { const r = find(v); if (r && r.sc && r.sc.err) { $('#pmsg', page).innerHTML = `<span class="bad">${esc(r.sc.err)}</span>`; return false; }
    if (r) { if (r.sc && r.sc.bc) addLabel(r.sc); else add(r.it, r.f); $('#pmsg', page).innerHTML = `<span class="ok">${esc(uN(r.it.name))}${r.sc ? ' · <span class="num">' + qtyTxt(r.sc.qty) + '</span> ' + esc(uN(r.it.unit) || '') : ''}</span>`; return true; }
    $('#pmsg', page).innerHTML = `<span class="bad">${esc(tr('لم يُعثر على الصنف'))}: ${esc(v)}</span>`; return false; };
  $('#psc', page).oninput = e => showItems(e.target.value.trim());
  $('#psc', page).onkeydown = e => { if (e.key !== 'Enter') return; e.preventDefault(); if (scan(e.target.value)) { e.target.value = ''; showItems(''); } };
  if ($('#pcam', page)) $('#pcam', page).onclick = async () => {
    let stream; try { stream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: 'environment' } }); } catch (e) { return toast(tr('لم يُسمح باستخدام الكاميرا')); }
    const d = modal(tr('المسح بالكاميرا'), `<video id="cv" playsinline muted style="width:100%;max-height:60vh;background:#000;border-radius:8px"></video><p class="small" id="cvm">${esc(tr('وجّه الكاميرا إلى الباركود'))}</p>`, { ok: 'تم' });
    const v = $('#cv', d); v.srcObject = stream; await v.play().catch(() => {});
    const det = new BarcodeDetector(); let last = '', lastAt = 0, live = true;
    d.addEventListener('close', () => { live = false; stream.getTracks().forEach(t => t.stop()); }, { once: true });
    const loop = async () => { if (!live) return; try { const r = await det.detect(v), code = r[0] && r[0].rawValue;
      if (code && (code !== last || Date.now() - lastAt > 1500)) { last = code; lastAt = Date.now(); scan(code); $('#cvm', d).textContent = $('#pmsg', page).textContent; if (navigator.vibrate) navigator.vibrate(60); } } catch (e) {}
      setTimeout(loop, 250); };
    loop(); };
  $('#pcl', page).onclick = () => posClose(shift.id);
  if (typeof posRetBind === 'function') posRetBind(page, shift);   // 0310: returns, exchanges and the drawer at the till
  let selling = false;
  $('#pok', page).onclick = async () => {
    if (selling) return;   // 0368: a second tap while the first sale is being saved or printed
    $('#perr', page).innerHTML = '';   // an old message beside a finished sale looked like a refusal
    if (!cart.length) return showErr($('#perr', page), new Error('السلة فارغة'));
    selling = true;
    try { await busy($('#pok', page), async () => {
      const t = tot(), m = $('#ppm', page).value, v = x => $(x, page) ? r2(n0($(x, page).value)) : 0;
      let party = $('#pcu', page).value;
      const pts = S.company && S.company.loyalty_on && party && $('#ppts', page) ? Math.floor(n0($('#ppts', page).value)) : 0, ptsVal = r2(pts * n0((S.company || {}).loyalty_value)),
        gAmt = gift ? r2(Math.min(gift.balance, t.total - ptsVal)) : 0, due = r2(t.total - ptsVal - gAmt);
      const card = m === 'card' ? due : m === 'mix' ? v('#pmd') : 0, chq = m === 'cheque' ? due : m === 'mix' ? v('#pmq') : 0;
      const cash = m === 'cash' ? due : m === 'mix' ? v('#pmc') : 0, rest = r2(due - cash - card - chq);
      if (rest < -0.004) throw new Error(tr('المدفوع أكبر من الإجمالي'));
      if ((rest > 0.004 || chq > 0) && !party) throw new Error(tr(chq > 0 ? 'الدفع بشيك لعميل مسجّل، اختر العميل' : 'البيع الآجل لعميل مسجّل، اختر العميل'));
      if (m === 'cash' && $('#prc', page) && $('#prc', page).value !== '' && n0($('#prc', page).value) < due) throw new Error(tr('المستلم أقل من الإجمالي'));
      const cheque = chq > 0 ? { amount: chq, cheque_no: ($('#pqn', page) || {}).value || '', bank: ($('#pqb', page) || {}).value || '', due_date: ($('#pqd', page) || {}).value || today() } : null;
      if (cheque && !cheque.cheque_no.trim()) throw new Error(tr('أدخل رقم الشيك'));
      if (!party) { try { const [w] = await db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.customer', name: 'eq.' + POS_CASH, select: 'id' });
        party = w ? w.id : (await db.ins('parties', { company_id: S.cid, kind: 'customer', name: POS_CASH }))[0].id; LS.set('waad.poscash.' + S.cid, party); }
        catch (er) { if (typeof netErr === 'function' && netErr(er) && LS.get('waad.poscash.' + S.cid)) party = LS.get('waad.poscash.' + S.cid); else throw er; } }
      const doc = { party, points: pts, coupon: coupon ? coupon.code : null, lines: cart.map(l => ({ item: l.it.id, qty: l.qty, price: priceOf(l), vat: sVat(n0(l.it.vat_rate == null ? 15 : l.it.vat_rate)), ...(l.bc ? { bc: l.bc } : {}) })) }; let res;
      const fp = JSON.stringify([doc, cash, card, cheque, gAmt, gift && gift.code]);
      if (!saleKey || saleKey.fp !== fp) saleKey = { fp, id: window.crypto && crypto.randomUUID ? crypto.randomUUID() : Date.now().toString(36) + '-' + Math.random().toString(36).slice(2, 12) };
      // a credit sale above the approval rule (WAD-64, 0268): sent for approval from here and held (nothing recorded); once approved the
      // same cart completes it here (or «إصدار المستند» in «مسارات الاعتماد»); another sale meanwhile leaves the request as it is
      const hk = 'waad.poshold.' + S.cid, held = LS.get(hk);
      if (held && held.fp === fp) {
        const r = await db.rpc('pos_appr_complete', { p_id: held.id, p_rpc: held.rpc, p_args: { ...held.args, p_shift: shift.id } });
        if (r.status === 'pending') { throw new Error(tr('البيع بانتظار الاعتماد') + ' (' + held.no + ')'); }
        if (r.status !== 'done') { LS.set(hk, null); throw new Error(tr('رُفض البيع الآجل') + (r.note ? ': ' + r.note : '') + '. ' + tr('خذ المبلغ كاملا أو عدّل البيع.')); }
        LS.set(hk, null); res = r;
      } else {
      doc.client = saleKey.id;
      const rpcName = gAmt > 0 ? 'pos_sale_gift' : 'pos_sale_pts', args = gAmt > 0 ? { p_shift: shift.id, p_doc: doc, p_cash: cash, p_card: card, p_cheque: cheque, p_gift_code: gift.code, p_gift: gAmt }
        : { p_shift: shift.id, p_doc: doc, p_cash: cash, p_card: card, p_cheque: cheque };
      try { res = await db.rpc(rpcName, { p_company: S.cid, ...args }); }
      catch (er) {
        if (/WAAD_APPR/.test(er.message || '')) {
          if (!await confirmBox(tr('يحتاج اعتمادا'), tr('الجزء الآجل من هذا البيع يتجاوز حد الاعتماد. أرسله للاعتماد؟ يبقى معلقا دون فاتورة حتى يُعتمد، ثم تكمله من هنا بنفس السلة.'), 'إرسال للاعتماد'))
            throw new Error(tr('لم يُرسل البيع للاعتماد: خذ المبلغ كاملا أو عدّل البيع.'));
          const r = await db.rpc('pos_appr_submit', { p_company: S.cid, p_rpc: rpcName, p_args: args });
          LS.set(hk, { id: r.id, no: r.no, fp, rpc: rpcName, args }); posHeld(page); return;   // the cart stays on the screen
        }
        // no connection: the sale waits on this device (0166) — cash or card only, no points, no credit
        if (typeof netErr === 'function' && netErr(er) && S.company && S.company.pos_offline && !cheque && !pts && !gAmt && rest <= 0.004) {
          offPosSale(shift.id, doc, cash, card, cart.map(l => ({ ...l, price: priceOf(l) })), t.total); saleKey = null; cart.length = 0; $('#pdall', page).value = ''; coupon = null; $('#pcp', page).value = ''; draw(); return; }
        throw er; }
      }
      const id = res.invoice; saleKey = null;
      if (gAmt > 0) { toast(tr('رصيد البطاقة المتبقي') + ': ' + moneyN(res.gift_left)); gift = null; $('#pgc', page).value = ''; $('#pgcm', page).textContent = ''; }
      if (res.loyalty && res.loyalty.earned) toast(tr('نقاط مكتسبة') + ': ' + res.loyalty.earned + ' · ' + tr('الرصيد') + ' ' + res.loyalty.balance);
      const got = m === 'cash' && $('#prc', page) ? n0($('#prc', page).value) : 0;
      const lines = cart.map(l => ({ ...l, price: priceOf(l) })); cart.length = 0; $('#pdall', page).value = ''; coupon = null; $('#pcp', page).value = ''; draw();
      toast(tr('تم البيع')); if (typeof posxCast === 'function') posxCast(null, null, null, { total: t.total, change: got >= t.total ? r2(got - t.total) : 0 });
      await posReceipt(id, lines, { cash, card, chq, got, disc: t.disc, gift: gAmt });
    }); } catch (er) { showErr($('#perr', page), er); } finally { selling = false; }
  };
  // 0352: leaving the till no longer empties the cart: it waits on this device until the sale or the shift's end
  if (!cart.length) (LS.get('waad.poscart.' + shift.id) || []).forEach(l => { const it = sellable.find(i => i.id === l.id); if (it && l.bc) { const sc = scaleHit(l.bc, [it]); if (sc && sc.bc) cart.push({ it, qty: sc.qty, price: sc.price, disc: 0, bc: sc.bc, value: sc.value, incl: sc.incl }); } else if (it) cart.push({ it, qty: l.qty, disc: Math.min(n0(l.disc), mgr ? 100 : extra(it) + lim) }); });
  showItems(''); draw(); setTimeout(() => $('#psc', page).focus(), 50); posHeld(page);
  if (typeof posxInit === 'function') posxInit(page, { shift, cart, sellable, add, draw }).catch(() => {});   // 0329: parked sales, quick buttons, customer display
  if (typeof posLoyalty === 'function') posLoyalty(page).catch(() => {});
};
// a sale waiting for approval on this device (0268): where it stands, under the pay button
async function posHeld(page) {
  const held = LS.get('waad.poshold.' + S.cid), box = $('#perr', page); if (!held || !box) return;
  const st = await db.rpc('pos_appr_status', { p_id: held.id }).catch(() => null);
  if (!st || ['cancelled', 'done'].includes(st.status)) { if (st) LS.set('waad.poshold.' + S.cid, null); return; }
  box.innerHTML = `<div class="note ${st.status === 'rejected' ? 'warn' : ''}">${esc(tr('بيع آجل أُرسل للاعتماد'))} <b class="num">${esc(st.no)}</b> (<span class="num">${money(st.amount)}</span>): ${esc(tr(
    st.status === 'approved' ? 'اعتُمد، اضغط «إتمام البيع» بنفس السلة لإكماله.' : st.status === 'rejected' ? 'رُفض البيع الآجل' : 'بانتظار الاعتماد، والسلة محفوظة. بعد اعتماده اضغط «إتمام البيع» بنفس السلة.'))}${st.status === 'rejected' && st.note ? ': ' + esc(uN(st.note)) : ''}</div>`;
}
// close the shift: the figures, the cash counted, then the Z report
async function posClose(id) {
  const s = await db.rpc('pos_shift_summary', { p_shift: id });
  const row = (t, v, b) => `<tr><td>${esc(tr(t))}</td><td class="num r">${b ? '<b>' + v + '</b>' : v}</td></tr>`;
  modal(tr('إغلاق الوردية') + ' ' + s.no, `<div class="tw"><table><tbody>${row('الفواتير', s.invoices)}${row('إجمالي المبيعات', money(s.gross))}${row('الخصومات', money(s.discounts))}
      ${row('شبكة / بطاقة', money(s.card))}${row('شيكات', money(s.cheque))}${row('آجل', money(s.credit))}${row('النقد في البداية', money(s.opening_float))}${row('نقدا', money(s.cash))}${row('النقد المتوقع في الصندوق', money(s.expected_cash), 1)}</tbody></table></div>
    <div class="fg" style="margin-top:10px">${field('النقد المعدود فعلا', inp('c', '', 'type="number" min="0" step="0.01" required inputmode="decimal" id="pcc"'))}${field('ملاحظة', inp('n', '', 'maxlength="500"'))}</div><div class="small" id="pcdf"></div>
    <p class="muted small">${esc(tr('العجز أو الزيادة يُقيّد فورا على حساب «عجز وزيادة الصندوق».'))}</p>`, {
    ok: 'إغلاق وطباعة', onOk: async f => { const r = await db.rpc('pos_shift_close', { p_shift: id, p_counted: +f.c, p_note: f.n || null }); toast(tr('أُغلقت الوردية')); posZ(r); route(); } });
  const cc = document.getElementById('pcc'); if (cc) cc.oninput = () => { const d = r2(n0(cc.value) - n0(s.expected_cash));
    document.getElementById('pcdf').innerHTML = cc.value === '' ? '' : d === 0 ? `<span class="ok">${esc(tr('مطابق'))}</span>` : `<span class="bad">${esc(tr(d < 0 ? 'عجز' : 'زيادة'))} <b class="num">${money(Math.abs(d))}</b></span>`; };
}
// the Z report (80 mm)
function posZ(s) {
  const c = S.company || {}, ln = (t, v) => `<div style="display:flex;justify-content:space-between"><span>${t}</span><span class="num">${v}</span></div>`;
  const w = document.createElement('div'); w.className = 'rcpt'; w.setAttribute('data-nt', ''); w.dir = 'rtl';
  w.innerHTML = `<div style="text-align:center"><div style="font-weight:700;font-size:12pt">${esc(uN(c.name) || '')}</div><div style="font-weight:700;margin-top:2mm">تقرير إغلاق الوردية<br>Shift Z report</div>
      <div><span class="num">${esc(s.no)}</span> · ${esc(s.cashier || '')}</div><div class="num">${esc(saT(s.opened_at))} → ${esc(saT(s.closed_at))}</div></div>
    <div style="border-top:1px dashed #000;margin-top:2mm;padding-top:2mm">${ln('الفواتير Invoices', s.invoices)}${ln('المبيعات Sales', money(s.gross))}${ln('الخصومات Discounts', money(s.discounts))}
      ${ln('شبكة Card', money(s.card))}${ln('شيكات Cheques', money(s.cheque))}${ln('آجل Credit', money(s.credit))}${ln('نقد البداية Float', money(s.opening_float))}${ln('نقدا Cash', money(s.cash))}${n0(s.refunds) ? ln('المرتجعات المردودة Refunds', money(s.refunds)) : ''}</div>
    <div style="border-top:1px dashed #000;margin-top:2mm;padding-top:2mm;font-weight:700">${ln('المتوقع Expected', money(s.expected_cash))}${ln('المعدود Counted', money(s.counted_cash))}${ln('الفرق Difference', money(s.difference))}</div>
    ${s.note ? `<div style="margin-top:2mm">${esc(uN(s.note))}</div>` : ''}<div style="margin-top:8mm">توقيع الكاشير ____________</div><div style="margin-top:6mm">توقيع المستلم ____________</div>`;
  printWith(w, '@page{size:80mm auto;margin:4mm}.rcpt{font-family:WaadSAR,"IBM Plex Sans Arabic",Tahoma,Arial,sans-serif;font-size:9.5pt;color:#000;width:72mm}');
}
// the shifts: the cashier's own, or every cashier's for management; a closed one reprints its Z report
async function posHistory() {
  const mgr = has('owner', 'admin', 'finance');
  const rows = await db.get('pos_shifts', Object.assign({ company_id: 'eq.' + S.cid, order: 'opened_at.desc', limit: 40 }, mgr ? {} : { opened_by: 'eq.' + posUid() }));
  const d = modal(tr('سجل الورديات'), tbl([{ t: 'الوردية', h: s => `<span class="num">${esc(s.no)}</span>` }, { t: 'الفتح', h: s => `<span class="num">${esc(saT(s.opened_at))}</span>` },
    { t: 'الحالة', h: s => `<span class="badge ${s.status === 'open' ? 'info' : ''}">${esc(tr(s.status === 'open' ? 'مفتوحة' : 'مغلقة'))}</span>` }, { t: 'المبيعات', r: 1, h: s => s.gross != null ? money(s.gross) : '—' },
    { t: 'نقدا', r: 1, h: s => s.cash != null ? money(s.cash) : '—' }, { t: 'شبكة', r: 1, h: s => s.card != null ? money(s.card) : '—' }, { t: 'شيكات', r: 1, h: s => s.cheque != null ? money(s.cheque) : '—' },
    { t: 'الفرق', r: 1, h: s => s.difference == null ? '—' : `<span class="${n0(s.difference) ? 'bad' : 'ok'}">${money(s.difference)}</span>` },
    { t: '', h: s => s.status === 'closed' ? `<button type="button" class="btn sm" data-z="${s.id}">${esc(tr('طباعة'))}</button>` : mgr && s.opened_by !== posUid() ? `<button type="button" class="btn sm" data-zc="${s.id}">${esc(tr('إغلاق'))}</button>` : '' }], rows, { empty: 'لا توجد ورديات' }), { wide: true });
  $$('[data-z]', d).forEach(b => b.onclick = async () => posZ(await db.rpc('pos_shift_summary', { p_shift: b.dataset.z })));
  $$('[data-zc]', d).forEach(b => b.onclick = () => { d.close(); posClose(b.dataset.zc); });
}
// 0368: the slip of a till return (80 mm): the credit note the customer is entitled to, with what was given back and how
async function posReturnSlip(noteId, refund, how, invNo) {   // invNo: the receipt of a sale of another branch, which he may not read
  const [n] = await db.get('credit_notes', { id: 'eq.' + noteId }); if (!n) return; const c = S.company || {}; let held = null;
  if (S.zatcaOn) { await fnCall('zatca', { action: 'process', company: S.cid }).catch(() => null);
    const [z] = await db.get('zatca_docs', { doc_id: 'eq.' + noteId, select: 'qr,inv_type,status,last_error' }).catch(() => []); if (z && z.qr) n._zqr = z.qr; if (zatcaHeld(z)) held = z; }
  const [ls, [iv]] = await Promise.all([db.get('credit_note_lines', { note_id: 'eq.' + noteId, order: 'id' }), db.get('sales_invoices', { id: 'eq.' + n.doc_id, select: 'no,date' })]);
  const ids = [...new Set(ls.map(l => l.item_id).filter(Boolean))], im = {}; if (ids.length) (await db.get('items', { id: 'in.(' + ids.join(',') + ')', select: 'id,name' })).forEach(i => im[i.id] = i.name);
  const ln = (t, v, b) => `<div style="display:flex;justify-content:space-between${b ? ';font-weight:700;font-size:12pt' : ''}"><span>${t}</span><span class="num">${v}</span></div>`;
  const w = document.createElement('div'); w.className = 'rcpt'; w.setAttribute('data-nt', ''); w.setAttribute('data-ret', ''); w.dir = 'rtl';
  w.innerHTML = `<div style="text-align:center">${c.logo ? `<img src="${esc(c.logo)}" alt="" style="max-height:18mm;max-width:50mm">` : ''}<div style="font-weight:700;font-size:12pt">${esc(uN(c.name) || '')}</div>
      ${c.vat_no ? `<div>الرقم الضريبي VAT <span class="num">${esc(c.vat_no)}</span></div>` : ''}${addrLine(c) || c.address ? `<div style="font-size:8.5pt">${esc(addrLine(c) || uN(c.address))}</div>` : ''}<div style="font-weight:700;margin-top:2mm">${c.vat_no ? 'إشعار دائن للفاتورة الضريبية المبسطة<br>Simplified Tax Invoice Credit Note' : 'إشعار مرتجع<br>Return'}</div>
      <div>${esc(n.no)} · <span class="num">${esc(saT(n.created_at))}</span></div><div>الفاتورة الأصلية Original invoice <span class="num">${esc(iv ? iv.no : invNo || '')}</span></div><div>السبب Reason: ${esc(uN(n.reason))}</div></div>
    <table style="width:100%;border-collapse:collapse;margin-top:2mm">${ls.map(l => `<tr><td>${esc(im[l.item_id] || '')}<br><span class="num">${+l.qty} × ${moneyP(l.unit_price)}</span></td><td class="num" style="text-align:end;vertical-align:bottom">${money(l.amount)}</td></tr>`).join('')}</table>
    <div style="border-top:1px dashed #000;margin-top:2mm;padding-top:2mm">${ln('الإجمالي قبل الضريبة', money(n.subtotal))}${ln('ضريبة القيمة المضافة', money(n.vat))}${ln('إجمالي المرتجع Total', money(n.total), 1)}
      ${refund > 0 ? ln(how === 'card' ? 'رُدّ إلى البطاقة Refunded to card' : 'رُدّ نقدا Refunded in cash', money(refund)) : ''}${r2(n0(n.total) - refund) > 0 ? ln('يُخصم من حسابكم To your account', money(r2(n0(n.total) - refund))) : ''}</div>
    <div style="text-align:center;margin-top:3mm">${held ? '<b>مسودة غير معتمدة من زاتكا<br>DRAFT, not cleared by ZATCA</b>' : zatcaQr(n, 150)}</div>`;
  printWith(w, '@page{size:80mm auto;margin:4mm}.rcpt{font-family:WaadSAR,"IBM Plex Sans Arabic",Tahoma,Arial,sans-serif;font-size:9.5pt;color:#000;width:72mm}');
}
// the small receipt (80 mm): a simplified tax invoice with the QR; when linked to Fatoora, it waits a few seconds for the signed QR
async function posReceipt(id, lines, pay) {
  const [doc] = await db.get('sales_invoices', { id: 'eq.' + id }), c = S.company || {}; let held = null;   // 0306: not cleared yet = a draft slip
  if (typeof cpLoad === 'function') await Promise.all([cpLoad().catch(() => null), salesSet().catch(() => null)]); const ct = cpContact(), wn = cpWarrantyNote(null, doc.date);   // 0360: the seller's contact on the receipt
  if (S.zatcaOn) { await fnCall('zatca', { action: 'process', company: S.cid }).catch(() => null);
    const [z] = await db.get('zatca_docs', { doc_id: 'eq.' + id, select: 'qr,inv_type,status,last_error' }).catch(() => []); if (z && z.qr) doc._zqr = z.qr; if (zatcaHeld(z)) held = z; }
  const ln = (t, v, b) => `<div style="display:flex;justify-content:space-between${b ? ';font-weight:700;font-size:12pt' : ''}"><span>${t}</span><span class="num">${v}</span></div>`;
  const parts = [[pay.cash, 'نقدا Cash'], [pay.card, 'شبكة Card'], [pay.chq, 'شيك Cheque'], [pay.gift, 'بطاقة هدية Gift card']].filter(x => n0(x[0]) > 0), rest = r2(n0(doc.total) - n0(pay.cash) - n0(pay.card) - n0(pay.chq) - n0(pay.gift));
  const how = parts.length === 1 && rest <= 0 ? parts[0][1] : !parts.length ? 'آجل Credit' : '';
  const w = document.createElement('div'); w.className = 'rcpt'; w.setAttribute('data-nt', ''); w.dir = 'rtl';
  w.innerHTML = `<div style="text-align:center">${c.logo ? `<img src="${esc(c.logo)}" alt="" style="max-height:18mm;max-width:50mm">` : ''}<div style="font-weight:700;font-size:12pt">${esc(uN(c.name) || '')}</div>
      ${c.vat_no ? `<div>الرقم الضريبي VAT <span class="num">${esc(c.vat_no)}</span></div>` : ''}${addrLine(c) || c.address ? `<div style="font-size:8.5pt">${esc(addrLine(c) || uN(c.address))}</div>` : ''}${ct.phone ? `<div>هاتف Tel. <bdi dir="ltr" class="num">${esc(ct.phone)}</bdi></div>` : ''}${ct.email ? `<div dir="ltr" style="font-size:8.5pt;overflow-wrap:anywhere">${esc(ct.email)}</div>` : ''}<div style="font-weight:700;margin-top:2mm">${c.vat_no ? 'فاتورة ضريبية مبسطة<br>Simplified Tax Invoice' : 'فاتورة<br>Invoice'}</div>
      <div>${esc(doc.no)} · <span class="num">${esc(doc.created_at ? new Date(doc.created_at).toLocaleString('sv-SE', { timeZone: 'Asia/Riyadh' }).slice(0, 16) : '')}</span></div></div>
    <table style="width:100%;border-collapse:collapse;margin-top:2mm">${lines.map(l => `<tr><td>${esc(uN(l.it.name))}<br><span class="num">${+l.qty} × ${money(l.price)}</span>${n0(l.disc) ? ` <span class="num">(−${n0(l.disc)}%)</span>` : ''}</td><td class="num" style="text-align:end;vertical-align:bottom">${money(r2(l.qty * l.price))}</td></tr>`).join('')}</table>
    <div style="border-top:1px dashed #000;margin-top:2mm;padding-top:2mm">
      ${pay.disc ? ln('الخصم Discount', money(pay.disc)) : ''}${ln('الإجمالي قبل الضريبة', money(doc.subtotal))}${ln('ضريبة القيمة المضافة', money(doc.vat))}${ln('الإجمالي Total', money(doc.total), 1)}
      ${how ? `<div>${how}</div>` : parts.map(x => ln(x[1], money(x[0]))).join('') + (rest > 0 ? ln('آجل Credit', money(rest)) : '')}${ln('المدفوع Paid', money(r2(n0(doc.total) - Math.max(0, rest))))}
      ${pay.got && pay.got >= doc.total ? ln('المستلم Received', money(pay.got)) + ln('الباقي Change', money(r2(pay.got - doc.total))) : ''}</div>
    <div style="text-align:center;margin-top:3mm">${held ? '<b>مسودة غير معتمدة من زاتكا<br>DRAFT, not cleared by ZATCA</b>' : zatcaQr(doc, 150)}</div>${wn ? `<div style="font-size:8.5pt;margin-top:2mm;white-space:pre-wrap">${esc(wn)}</div>` : ''}<div style="text-align:center">شكرا لزيارتكم · Thank you</div>`;
  printWith(w, '@page{size:80mm auto;margin:4mm}.rcpt{font-family:WaadSAR,"IBM Plex Sans Arabic",Tahoma,Arial,sans-serif;font-size:9.5pt;color:#000;width:72mm}');
}
