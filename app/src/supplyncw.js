'use strict';
/* ===== 0331: supply chain group C — the parts shown inside existing pages: the promised delivery date on a sales order (for
   «في الموعد وكاملا»), cash on delivery on a delivery note, and on «توصيلاتي» the driver's collection and location sharing.
   The screens themselves are in supplync.js (loaded on their first visit). ===== */
const SNC_PM = { cash: 'نقدا', card: 'بطاقة (مدى)', transfer: 'تحويل' };
// the sales order: when the customer was promised the goods
async function soScmC(page, doc) {
  if (doc.kind !== 'order') return;
  const card = document.createElement('div'); card.className = 'card';
  card.innerHTML = `<dl class="kv"><dt>${esc(tr('موعد التسليم الموعود للعميل'))}</dt><dd>${doc.promised_on ? fdate(doc.promised_on) : `<span class="muted">${esc(tr('غير محدد (يُحسب من إعدادات المؤشرات)'))}</span>`}
    ${can('sales') && doc.status === 'open' ? ` <button type="button" class="btn sm" id="sncpr">${esc(tr('تعديل'))}</button>` : ''}</dd></dl>`;
  page.appendChild(card);
  const b = $('#sncpr', card); if (b) b.onclick = () => modal(tr('موعد التسليم الموعود للعميل'), field('التاريخ', `<input type="date" name="d" value="${esc(doc.promised_on || '')}" min="${esc(doc.date)}">`),
    { onOk: async f => { await db.rpc('so_promise_set', { p_order: doc.id, p_date: f.d || null }); toast(tr('تم الحفظ')); route(); } });
}
// the delivery note: the amount to collect at the door, what was collected and whether it was settled
function dnScmC(page, n) {
  if (n.status === 'void' || !(can('sales') || can('stock') || n.cod_amount != null)) return;
  const card = document.createElement('div'); card.className = 'card';
  const st = n.cod_settle_id ? bdg('سُوّي مع المندوب', 'ok') : n.cod_collected != null ? bdg('مع المندوب', 'wait') : n.cod_amount != null ? bdg('لم يُحصّل', '') : '';
  card.innerHTML = `<h2>${esc(tr('التحصيل عند التسليم'))} ${st}</h2><dl class="kv"><dt>${esc(tr('المبلغ المطلوب تحصيله'))}</dt><dd>${n.cod_amount != null ? money(n.cod_amount) : '—'}
      ${can('sales') && n.cod_collected == null && n.dstatus !== 'delivered' ? ` <button type="button" class="btn sm" id="sncset">${esc(tr(n.cod_amount != null ? 'تعديل' : 'تحديد مبلغ'))}</button>` : ''}</dd>
    ${n.cod_collected != null ? `<dt>${esc(tr('المحصّل'))}</dt><dd>${money(n.cod_collected)} · ${esc(tr(SNC_PM[n.cod_method] || ''))} · <span class="small muted" data-nt>${esc(n.cod_by_name || '')}</span></dd>` : ''}</dl>
    ${n.cod_amount != null && n.cod_collected == null && n.dstatus === 'delivered' && (can('sales') || can('stock')) ? `<button type="button" class="btn sm pri" id="snccol">${esc(tr('تسجيل المحصّل'))}</button>` : ''}`;
  page.appendChild(card);
  const s = $('#sncset', card); if (s) s.onclick = () => modal(tr('التحصيل عند التسليم'), `${field('المبلغ (شامل الضريبة)', inp('a', n.cod_amount ?? '', 'type="number" min="0" step="0.01"'))}<p class="small muted">${esc(tr('اتركه فارغا أو صفرا إن لم يكن الدفع عند التسليم.'))}</p>`,
    { onOk: async f => { await db.rpc('cod_set', { p_note: n.id, p_amount: f.a === '' ? null : +f.a }); toast(tr('تم الحفظ')); route(); } });
  const c = $('#snccol', card); if (c) c.onclick = () => sncCollectDlg(n.id, n.cod_amount);
}
function sncCollectDlg(id, amt) {
  modal(tr('تسجيل المحصّل'), `<div class="fg">${field('المبلغ المحصّل', inp('a', amt, `type="number" min="0" max="${+amt}" step="0.01" required`))}${field('طريقة الدفع', `<select name="m">${Object.entries(SNC_PM).map(([k, t]) => opt(k, tr(t), 'cash')).join('')}</select>`)}</div>
    <p class="small muted">${esc(tr('النقد يبقى عهدة مع المندوب حتى يسلّمه ويُسوّى من موظف آخر.'))}</p>`,
    { onOk: async f => { await db.rpc('cod_collect', { p_note: id, p_amount: +f.a, p_method: f.m }); toast(tr('سُجّل التحصيل')); route(); } });
}
// «توصيلاتي»: the amount to collect on each delivery, and sharing the phone's location while deliveries are out
let SNC_WATCH = null;
async function myDelivScm(page, rows) {
  const ids = rows.map(r => r.id), cards = $$('.card', page);
  const dn = ids.length ? await db.rpc('my_cod', { p_company: S.cid }).catch(() => []) : [];
  dn.forEach(n => {
    const card = cards[ids.indexOf(n.id)];
    if (!card || n.cod_amount == null) return;
    const el = document.createElement('div'); el.className = 'row small'; el.style.cssText = 'gap:8px;flex-wrap:wrap;margin-top:6px';
    el.innerHTML = `<span>${esc(tr('تحصيل عند التسليم'))}: <b>${money(n.cod_amount)}</b></span>${n.cod_collected != null ? `<span class="badge ok">${esc(tr('حُصّل'))} ${money(n.cod_collected)}</span>` : n.dstatus === 'delivered' ? `<button type="button" class="btn sm pri" data-snccl="${n.id}">${esc(tr('تسجيل المحصّل'))}</button>` : ''}`;
    card.appendChild(el);
    const c = $('[data-snccl]', el); if (c) c.onclick = () => sncCollectDlg(n.id, n.cod_amount);
  });
  const cfg = await db.rpc('scmc_settings_get', { p_company: S.cid }).catch(() => null);
  if (!cfg || !cfg.track_on || !rows.some(r => r.status === 'out') || !navigator.geolocation) return;
  const box = document.createElement('div'); box.className = 'card';
  const draw = () => { box.innerHTML = `<div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:8px"><div><b>${esc(tr('مشاركة موقعي أثناء التوصيل'))}</b><div class="small muted">${esc(tr('يرى المشرف آخر موقع لك ما دامت عندك توصيلات خارجة فقط، ويتوقف عند إغلاق الصفحة أو الضغط على إيقاف.'))}</div></div>
    <button type="button" class="btn ${SNC_WATCH != null ? 'danger' : 'pri'}" id="snctr">${esc(tr(SNC_WATCH != null ? 'إيقاف المشاركة' : 'بدء المشاركة'))}</button></div>`;
    $('#snctr', box).onclick = () => { if (SNC_WATCH != null) { navigator.geolocation.clearWatch(SNC_WATCH); SNC_WATCH = null; return draw(); }
      SNC_WATCH = navigator.geolocation.watchPosition(p => db.rpc('driver_ping', { p_company: S.cid, p_lat: +p.coords.latitude.toFixed(6), p_lng: +p.coords.longitude.toFixed(6), p_acc: Math.round(p.coords.accuracy || 0) }).catch(() => {}),
        () => { toast(tr('لم يُسمح بالموقع في الجوال')); if (SNC_WATCH != null) navigator.geolocation.clearWatch(SNC_WATCH); SNC_WATCH = null; draw(); }, { enableHighAccuracy: true, maximumAge: 30000, timeout: 20000 });
      draw(); }; };
  draw(); page.insertBefore(box, page.children[1] || null);
}
window.addEventListener('hashchange', () => { if (SNC_WATCH != null && !location.hash.startsWith('#/mydeliveries')) { navigator.geolocation.clearWatch(SNC_WATCH); SNC_WATCH = null; } });
