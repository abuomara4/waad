'use strict';
/* ===== 0329: sales group B — the parts used inside other pages: the volume tiers under a document's customer, the till's parked
   sales, quick buttons and customer display (#/posdisplay), and the two public pages (#/unsub/<key>, #/evreg/<key>). The screens
   are in salesbv.js (loaded on their first visit); the figures in salesbpure.js (SXB). ===== */
const sxDate = d => d ? fdate(d) : '—';
const MK_CH = { email: 'البريد', sms: 'الرسائل النصية', whatsapp: 'واتساب', call: 'الاتصال' };
const EV_KIND = { exhibition: 'معرض', conference: 'مؤتمر', workshop: 'ورشة عمل', webinar: 'ندوة عن بعد', launch: 'إطلاق منتج', other: 'أخرى' };
// the customer's programs under the document's customer picker (invoice, quote, order): the rate reached and the next tier
async function rbHint(box, party) {
  if (!box) return; box.innerHTML = ''; if (!party || !can('sales')) return;
  const r = await db.rpc('rebate_customer', { p_company: S.cid, p_party: party }).catch(() => []);
  if (!r.length) return;
  box.innerHTML = `<div class="note small">${r.map(x => `${esc(uN(x.name))}: <b class="num">${+x.pct}%</b>${x.next ? ` · ${esc(tr('الشريحة التالية'))} <span class="num">${+x.next.pct}%</span>${x.next.gap != null ? ` ${esc(tr('بعد'))} <span class="num">${x.basis === 'qty' ? +x.next.gap : moneyN(x.next.gap)}</span>` : ''}` : ''}`).join('<br>')}</div>`;
}

/* ----- 7. the public pages: unsubscribe and event registration (no sign-in) ----- */
const mkxToken = () => { const m = location.hash.match(/^#\/(unsub|evreg)\/([0-9a-f]{32})/); return m ? { k: m[1], key: m[2] } : null; };
async function mkxPublicView(t) {
  if (!$('.portal')) $('#app').innerHTML = `<div class="portal"><div class="muted">${esc(tr('جاري التحميل…'))}</div></div>`;
  const box = $('.portal'), lang = `<button class="btn sm" id="plg">${LANG === 'en' ? 'العربية' : 'English'}</button>`;
  const rpc = t.k === 'unsub' ? 'unsub_view' : 'event_reg_view';
  let o = null; try { o = await db.rpc(rpc, { p_key: t.key }); } catch (e) { o = null; }
  if (!o) { box.innerHTML = `<div class="card"><h2>${esc(tr('الرابط غير صالح'))}</h2></div>`; return; }
  const head = title => `<div class="phead"><div>${o.logo && /^data:image\//.test(o.logo) ? `<img src="${esc(o.logo)}" alt="" style="max-height:48px">` : ''}<h1 data-nt>${esc(LANG === 'en' && o.company_en ? o.company_en : o.company)}</h1><div class="small muted">${esc(title)}</div></div>${lang}</div>`;
  if (t.k === 'unsub') {
    document.title = tr('إلغاء الاشتراك') + ' · ' + tr('وعد');
    box.innerHTML = `${head(tr('إلغاء الاشتراك في الرسائل التسويقية'))}<div class="card"><p>${esc(tr('اختر ما لا تريد أن تصلك عبره رسائل تسويقية من هذه المنشأة:'))}</p>
      <form id="usf">${Object.entries(MK_CH).map(([k, n]) => `<label class="row" style="gap:6px"><input type="checkbox" name="${k}" style="width:auto" ${o.now[k] === false ? 'disabled' : 'checked'}> ${esc(tr(n))}${o.now[k] === false ? ' <span class="small muted">(' + esc(tr('أُلغي')) + ')</span>' : ''}</label>`).join('')}
      <button class="btn pri" style="margin-top:8px">${esc(tr('إلغاء الاشتراك'))}</button></form></div><p class="small muted" style="text-align:center">${esc(tr('نظام وعد'))}</p>`;
    $('#usf').onsubmit = ev => { ev.preventDefault(); const ch = Object.keys(MK_CH).filter(k => ev.target[k].checked && !ev.target[k].disabled);
      busy(ev.target.querySelector('button'), async () => { try { await db.rpc('unsub_set', { p_key: t.key, p_channels: ch }); box.querySelector('.card').innerHTML = `<h2>${esc(tr('تم، لن تصلك رسائل تسويقية عبر ما اخترت.'))}</h2>`; } catch (e) { toast(e.message); } }); };
  } else {
    document.title = o.name + ' · ' + tr('وعد');
    box.innerHTML = `${head(o.name)}<div class="card"><p><b>${esc(tr(EV_KIND[o.kind]))}</b> · ${sxDate(o.starts)}${o.ends !== o.starts ? ' – ' + sxDate(o.ends) : ''}${o.at_time ? ' · <span class="num">' + esc(o.at_time) + '</span>' : ''}${o.venue || o.city ? ' · <span data-nt>' + esc([o.venue, o.city].filter(Boolean).join('، ')) + '</span>' : ''}</p>
      ${o.intro ? `<p data-nt style="white-space:pre-wrap">${esc(o.intro)}</p>` : ''}${o.full ? `<p class="bad">${esc(tr('اكتمل العدد'))}</p>` : `<form id="erf" class="fg" novalidate>${field('الاسم', inp('name', '', 'required maxlength="120" autocomplete="name"'))}${field('الجوال', inp('phone', '', 'dir="ltr" inputmode="tel" autocomplete="tel"'))}
        ${field('البريد', inp('email', '', 'type="email" dir="ltr" autocomplete="email"'))}${field('الجهة', inp('org', '', 'maxlength="120" autocomplete="organization"'))}${field('المسمى', inp('job_title', '', 'maxlength="80"'))}${field('المدينة', inp('city', '', 'maxlength="60"'))}
        ${o.consent ? `<label class="row small wide" style="gap:6px"><input type="checkbox" name="consent" style="width:auto"> <span data-nt>${esc(o.consent)}</span></label>` : ''}<div class="wide"><button class="btn pri" id="erb">${esc(tr('تسجيل'))}</button></div></form>`}</div>
      <p class="small muted" style="text-align:center">${esc(tr('بياناتك تصل إلى هذه المنشأة فقط.'))}</p>`;
    if ($('#erf')) $('#erf').onsubmit = ev => { ev.preventDefault(); const f = formData(ev.target);
      busy($('#erb'), async () => { try { const c = await db.rpc('event_reg_submit', { p_key: t.key, p: Object.assign({}, f, { consent: !!f.consent }) });
        box.querySelector('.card').innerHTML = `<h2>${esc(tr('تم تسجيلك'))}</h2><p>${esc(tr('رمز التسجيل، أظهره عند الدخول:'))}</p><p class="num" style="font-size:2em;letter-spacing:4px">${esc(c)}</p>`; } catch (e) { toast(e.message); } }); };
  }
  $('#plg').onclick = () => { setLang(LANG === 'en' ? 'ar' : 'en'); mkxPublicView(t); };
}

/* ----- 8. the till: parked sales, quick buttons and the customer display ----- */
const PX = { cid: null, buttons: [], cat: '' };
const pxChan = () => typeof BroadcastChannel === 'function' ? (PX.bc && PX.bcid === S.cid ? PX.bc : (PX.bc = new BroadcastChannel('waad-cd-' + S.cid), PX.bcid = S.cid, PX.bc)) : null;
// what the customer sees: sent on every change of the cart, and the change due after the sale
function posxCast(cart, t, priceOf, done) {
  const ch = pxChan(); let msg;
  if (done) msg = { done };
  else msg = { lines: (cart || []).map(l => ({ n: l.it.name, ne: l.it.name_en || '', q: +l.qty, p: priceOf ? priceOf(l) : n0(l.it.sale_price), d: n0(l.disc) })).slice(-12), net: t ? t.net : 0, vat: t ? t.vat : 0, total: t ? t.total : 0, disc: t ? t.disc : 0 };
  msg.at = Date.now(); try { localStorage.setItem('waad.cd.' + S.cid, JSON.stringify(msg)); } catch (e) {}
  if (ch) ch.postMessage(msg);
}
// the item grid: favourites (the quick buttons) and one tab per category, pictures and colours from the buttons
function posxGrid(grid, sellable, add) {
  if (PX.cid !== S.cid) return false;
  const cats = [...new Set(sellable.map(i => i.category).filter(Boolean))].sort(), bm = {}; PX.buttons.forEach(b => bm[b.item_id] = b);
  if (!cats.length && !PX.buttons.length) return false;
  const fav = PX.buttons.filter(b => b.active).sort((a, b) => a.sort - b.sort).map(b => sellable.find(i => i.id === b.item_id)).filter(Boolean);
  if (!PX.cat) PX.cat = fav.length ? '*' : '';
  const list = PX.cat === '*' ? fav : PX.cat ? sellable.filter(i => i.category === PX.cat) : sellable.slice(0, 60);
  const tile = i => { const b = bm[i.id] || {}; return `<button type="button" class="card" data-i="${i.id}" style="text-align:start;padding:8px;cursor:pointer;${b.color ? `border-inline-start:6px solid ${b.color};` : ''}">
      ${b.img ? `<img src="${esc(b.img)}" alt="" style="width:100%;height:72px;object-fit:contain;display:block;margin-bottom:4px">` : ''}<b>${esc(uN(b.label) || uN(i.name))}</b><div class="small muted num">${money(i.sale_price)}</div></button>`; };
  grid.innerHTML = `<div class="row" style="grid-column:1/-1;gap:6px;flex-wrap:wrap">${fav.length ? `<button type="button" class="btn sm ${PX.cat === '*' ? 'pri' : ''}" data-cat="*">★ ${esc(tr('المفضلة'))}</button>` : ''}<button type="button" class="btn sm ${PX.cat === '' ? 'pri' : ''}" data-cat="">${esc(tr('الكل'))}</button>
      ${cats.map(c => `<button type="button" class="btn sm ${PX.cat === c ? 'pri' : ''}" data-cat="${esc(c)}">${esc(c)}</button>`).join('')}</div>${list.map(tile).join('') || `<p class="muted">${esc(tr('لا توجد أصناف مطابقة.'))}</p>`}`;
  $$('[data-cat]', grid).forEach(b => b.onclick = () => { PX.cat = b.dataset.cat; posxGrid(grid, sellable, add); });
  $$('[data-i]', grid).forEach(b => b.onclick = () => add(sellable.find(i => i.id === b.dataset.i)));
  return true;
}
async function posxInit(page, ctx) {
  const { shift, cart, sellable, add, draw } = ctx, mgr = has('owner', 'admin', 'finance'), bar = $('.head .row', page);
  if (!bar) return;
  bar.insertAdjacentHTML('afterbegin', `<button type="button" class="btn" id="pxp">${esc(tr('تعليق البيع'))}</button><button type="button" class="btn" id="pxr">${esc(tr('البيوع المعلقة'))} <span class="num" id="pxn"></span></button>
    <button type="button" class="btn" id="pxd">${esc(tr('شاشة العميل'))}</button>${mgr ? `<button type="button" class="btn" id="pxq">${esc(tr('الأزرار السريعة'))}</button>` : ''}`);
  const count = async () => { const l = await db.rpc('pos_parked_list', { p_company: S.cid }).catch(() => []); $('#pxn', page).textContent = l.length ? '(' + l.length + ')' : ''; return l; };
  PX.buttons = await db.get('pos_buttons', { company_id: 'eq.' + S.cid, select: 'item_id,label,color,img,sort,active' }).catch(() => []); PX.cid = S.cid;
  const grid = $('#pgrid', page), sc = $('#psc', page); if (grid && sc && !sc.value.trim()) posxGrid(grid, sellable, add);
  count();
  $('#pxp', page).onclick = () => { if (!cart.length) return toast(tr('السلة فارغة'));
    modal(tr('تعليق البيع'), field('اسم يميزه (اختياري)', inp('l', '', 'maxlength="60" placeholder="' + esc(tr('مثلا: العميل بالقميص الأزرق')) + '"')), { ok: 'تعليق', onOk: async f => {
      const total = cart.reduce((a, l) => a + l.qty * (l.bc ? l.price : n0(l.it.sale_price) * (1 - n0(l.disc) / 100)), 0);
      const r = await db.rpc('pos_park', { p_company: S.cid, p_shift: shift.id, p: { label: f.l, party: ($('#pcu', page) || {}).value || null, total: r2(total), cart: cart.map(l => ({ item: l.it.id, qty: l.qty, disc: n0(l.disc), ...(l.bc ? { bc: l.bc } : {}) })) } });
      cart.length = 0; draw(); toast(tr('عُلّق البيع') + ' ' + r.no); count(); } }); };
  $('#pxr', page).onclick = async () => { const l = await count();
    const d = modal(tr('البيوع المعلقة'), tbl([{ t: 'الرقم', h: x => `<span class="num">${esc(x.no)}</span>` }, { t: 'الوصف', h: x => esc(uN(x.label) || '') + (x.mine ? '' : ` <span class="small muted">(${esc(tr('كاشير آخر'))})</span>`) },
      { t: 'البنود', r: 1, h: x => `<span class="num">${x.lines}</span>` }, { t: 'الإجمالي', r: 1, h: x => money(x.total) }, { t: 'الوقت', h: x => x5Time(x.at) },
      { t: '', h: x => `<button type="button" class="btn sm pri" data-pt="${x.id}">${esc(tr('استدعاء'))}</button> <button type="button" class="btn sm" data-pd="${x.id}">${esc(tr('إلغاء'))}</button>` }], l, { empty: 'لا توجد بيوع معلقة', search: false, page: false }), { ok: null, wide: true });
    $$('[data-pt]', d).forEach(b => b.onclick = async () => { if (cart.length) return toast(tr('أكمل البيع الحالي أو علّقه أولا'));
      try { const r = await db.rpc('pos_park_take', { p_id: b.dataset.pt }); let miss = 0;
        r.cart.forEach(x => { const it = sellable.find(i => i.id === x.item); const sc = it && x.bc ? scaleHit(x.bc, [it]) : null; if (sc && sc.bc) cart.push({ it, qty: sc.qty, price: sc.price, disc: 0, bc: sc.bc, value: sc.value, incl: sc.incl }); else if (it && !x.bc) cart.push({ it, qty: +x.qty, disc: n0(x.disc) }); else miss++; });
        if (r.party && $('#pcu', page) && [...$('#pcu', page).options].some(o => o.value === r.party)) $('#pcu', page).value = r.party;
        d.close(); draw(); count(); toast(tr('استُدعي') + ' ' + r.no + (miss ? ' · ' + tr('أصناف لم تعد متاحة') + ': ' + miss : '')); } catch (e) { toast(e.message); } });
    $$('[data-pd]', d).forEach(b => b.onclick = async () => { try { await db.rpc('pos_park_drop', { p_id: b.dataset.pd, p_reason: null }); d.close(); count(); toast(tr('أُلغي')); } catch (e) { toast(e.message); } }); };
  $('#pxd', page).onclick = () => { if (shellNative()) return toast(tr('شاشة العميل تحتاج شاشة ثانية، افتح نقطة البيع من متصفح الكمبيوتر')); window.open(location.pathname + '#/posdisplay', 'waadcd', 'popup,width=1024,height=700'); setTimeout(draw, 800); };
  if ($('#pxq', page)) $('#pxq', page).onclick = () => posxButtons(sellable, () => { if (grid && sc && !sc.value.trim()) posxGrid(grid, sellable, add); });
}
// the quick buttons and the customer display's line (owner, admin, finance)
async function posxButtons(sellable, after) {
  const cfg = await db.rpc('salesx_get', { p_company: S.cid }).catch(() => ({}));
  const im = {}; sellable.forEach(i => im[i.id] = i);
  const d = modal(tr('الأزرار السريعة'), `<p class="small muted" style="margin-top:0">${esc(tr('الأصناف المفضلة تظهر أولا في نقطة البيع، بلون وصورة صغيرة.'))}</p><div id="pxbl"></div>
    <div class="fg" style="margin-top:8px">${field('الصنف', `<select id="pxbi"><option value="">—</option>${sellable.map(i => opt(i.id, (i.code ? i.code + ' · ' : '') + uN(i.name))).join('')}</select>`)}${field('اسم الزر', '<input id="pxbt" maxlength="40">')}
      ${field('اللون', '<input id="pxbc" type="color" value="#1B6CC9">')}${field('الترتيب', '<input id="pxbs" type="number" min="0" max="9999" value="0">')}${field('صورة', '<input id="pxbf" type="file" accept="image/png,image/jpeg,image/webp">')}
      <div class="wide"><button type="button" class="btn pri" id="pxbo">${esc(tr('حفظ الزر'))}</button></div></div>
    <hr>${field('رسالة شاشة العميل عند الانتظار', `<input id="pxcm" maxlength="200" value="${esc(cfg.cd_message || '')}">`, 'wide')}<button type="button" class="btn" id="pxcs">${esc(tr('حفظ الرسالة'))}</button>`, { ok: null, wide: true });
  const list = () => { $('#pxbl', d).innerHTML = tbl([{ t: 'الصنف', h: b => `${b.img ? `<img src="${esc(b.img)}" alt="" style="height:28px;vertical-align:middle">` : ''} ${esc(uN(b.label) || uN((im[b.item_id] || {}).name) || '')}` },
      { t: 'اللون', h: b => b.color ? `<span style="display:inline-block;width:18px;height:18px;border-radius:4px;background:${esc(b.color)}"></span>` : '—' }, { t: 'الترتيب', r: 1, h: b => `<span class="num">${b.sort}</span>` },
      { t: '', h: b => `<button type="button" class="btn sm" data-bo="${b.item_id}">${esc(tr(b.active ? 'إخفاء' : 'إظهار'))}</button>` }], PX.buttons, { empty: 'لا توجد أزرار بعد', search: false, page: false });
    $$('[data-bo]', d).forEach(x => x.onclick = async () => { const b = PX.buttons.find(y => y.item_id === x.dataset.bo);
      try { await db.rpc('pos_button_save', { p_company: S.cid, p: { item: b.item_id, label: b.label, color: b.color, sort: b.sort, active: !b.active } }); b.active = !b.active; list(); after(); } catch (e) { toast(e.message); } }); };
  list();
  const pic = file => new Promise((res, rej) => { if (!file) return res(undefined); const img = new Image(), u = URL.createObjectURL(file);
    img.onload = () => { const s = SXB.fitBox(img.width, img.height, 96), c = document.createElement('canvas'); c.width = s.w; c.height = s.h; c.getContext('2d').drawImage(img, 0, 0, s.w, s.h); URL.revokeObjectURL(u); res(c.toDataURL('image/jpeg', 0.82)); };
    img.onerror = () => rej(new Error(tr('الصورة غير صالحة'))); img.src = u; });
  $('#pxbo', d).onclick = () => busy($('#pxbo', d), async () => { const it = $('#pxbi', d).value; if (!it) return toast(tr('اختر الصنف'));
    try { const img = await pic($('#pxbf', d).files[0]), p = { item: it, label: $('#pxbt', d).value, color: $('#pxbc', d).value, sort: +$('#pxbs', d).value || 0, active: true }; if (img) p.img = img;
      await db.rpc('pos_button_save', { p_company: S.cid, p });
      PX.buttons = await db.get('pos_buttons', { company_id: 'eq.' + S.cid, select: 'item_id,label,color,img,sort,active' }); PX.cat = ''; list(); after(); toast(tr('تم الحفظ')); } catch (e) { toast(e.message); } });
  $('#pxcs', d).onclick = async () => { try { await db.rpc('salesx_set', { p_company: S.cid, p: { cd_message: $('#pxcm', d).value } }); toast(tr('تم الحفظ')); } catch (e) { toast(e.message); } };
}
// the customer display: a second window of the same browser (BroadcastChannel); nothing leaves the device
VIEWS['#/posdisplay'] = async page => {
  const c = S.company || {}, cfg = await db.rpc('salesx_get', { p_company: S.cid }).catch(() => ({}));
  let ov = document.getElementById('cdov'); if (ov) ov.remove();
  ov = document.createElement('div'); ov.id = 'cdov'; ov.setAttribute('role', 'region'); ov.setAttribute('aria-label', tr('شاشة العميل'));
  ov.style.cssText = 'position:fixed;inset:0;z-index:9999;background:var(--bg,#f6f7f9);color:var(--ink,#142039);display:flex;flex-direction:column;padding:24px;overflow:auto';
  document.body.appendChild(ov); page.innerHTML = '';
  const head = `<div style="display:flex;align-items:center;gap:16px;margin-bottom:16px">${c.logo ? `<img src="${esc(c.logo)}" alt="" style="max-height:64px">` : ''}<h1 style="margin:0;flex:1" data-nt>${esc(c.name || '')}</h1>
    <button type="button" class="btn sm" id="cdfs">${esc(tr('ملء الشاشة'))}</button><a class="btn sm" href="#/pos" id="cdx">${esc(tr('خروج'))}</a></div>`;
  const show = m => {
    if (!m || (!m.done && !(m.lines || []).length)) { ov.innerHTML = head + `<div style="flex:1;display:flex;align-items:center;justify-content:center;text-align:center"><div><div style="font-size:3em;font-weight:700" data-nt>${esc(cfg.cd_message || tr('أهلا وسهلا'))}</div></div></div>`; }
    else if (m.done) { ov.innerHTML = head + `<div style="flex:1;display:flex;align-items:center;justify-content:center;text-align:center"><div><div style="font-size:2.4em;font-weight:700">${esc(tr('شكرا لزيارتكم'))}</div>
        <div style="font-size:2em;margin-top:16px">${esc(tr('الإجمالي'))} <b class="num">${money(m.done.total)}</b></div>${n0(m.done.change) > 0 ? `<div style="font-size:2.4em;margin-top:10px">${esc(tr('الباقي لك'))} <b class="num">${money(m.done.change)}</b></div>` : ''}</div></div>`; }
    else { ov.innerHTML = head + `<div style="flex:1;display:grid;grid-template-columns:minmax(0,3fr) minmax(260px,2fr);gap:24px"><table style="width:100%;font-size:1.4em;border-collapse:collapse"><tbody>${m.lines.map(l => `<tr style="border-bottom:1px solid var(--line,#e3e6ec)"><td style="padding:8px 0">${esc(LANG === 'en' && l.ne ? l.ne : l.n)}${l.d ? ` <span class="small muted num">(−${l.d}%)</span>` : ''}</td><td class="num" style="padding:8px">${l.q} ×</td><td class="num" style="text-align:end">${money(r2(l.q * l.p))}</td></tr>`).join('')}</tbody></table>
      <div class="card" style="align-self:start;font-size:1.4em">${m.disc ? `<div>${esc(tr('الخصم'))} <span class="num">${money(m.disc)}</span></div>` : ''}<div>${esc(tr('قبل الضريبة'))} <span class="num">${money(m.net)}</span></div><div>${esc(tr('الضريبة'))} <span class="num">${money(m.vat)}</span></div>
        <div style="font-size:2em;font-weight:700;margin-top:10px">${esc(tr('الإجمالي'))} <span class="num">${money(m.total)}</span></div></div></div>`; }
    $('#cdfs', ov).onclick = () => { (document.documentElement.requestFullscreen || (() => {})).call(document.documentElement); };
    $('#cdx', ov).onclick = () => { ov.remove(); };
  };
  let last = null; try { last = JSON.parse(localStorage.getItem('waad.cd.' + S.cid) || 'null'); } catch (e) {}
  show(last && Date.now() - last.at < 3600e3 ? last : null);
  const ch = pxChan(); let tm = null;
  if (ch) ch.onmessage = ev => { if (!document.getElementById('cdov')) return; clearTimeout(tm); show(ev.data); if (ev.data && ev.data.done) tm = setTimeout(() => show(null), 15000); };
  window.addEventListener('hashchange', () => { const o = document.getElementById('cdov'); if (o && location.hash !== '#/posdisplay') o.remove(); }, { once: true });
};
