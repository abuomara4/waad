'use strict';
/* ===== 0357: the parts of the free operations features that live inside other pages — a shop scale's label read at the till, on the invoice and in
   the counts; the bell for websites and sanctions matches. The screens are in ops57.js (loaded on their first visit), the plain logic in ops57pure.js. ===== */
let SCF = { cid: null, rows: [] };
// the company's scale formats, once per company (the till keeps them for selling without a connection)
async function scaleLoad(again) {
  if (!S.cid || (SCF.cid === S.cid && !again)) return SCF.rows;
  const c = S.cid, k = 'waad.scalefmt.' + c;
  try { SCF = { cid: c, rows: await db.get('scale_formats', { company_id: 'eq.' + c, active: 'is.true' }) }; LS.set(k, SCF.rows.length ? SCF.rows : null); }
  catch (e) { return SCF.cid === c ? SCF.rows : (SCF = { cid: null, rows: LS.get(k) || [] }).rows; }
  return SCF.rows;
}
// a scanned value → { it, qty } for a weight, { it, qty, price, bc, value, incl } for a printed price, { it, err } when it cannot be sold, null when it is no scale label
function scaleHit(v, items) {
  const r = OP57.scaleParse(String(v || '').trim(), SCF.rows, items); if (!r) return null;
  if (r.kind === 'weight') return { it: r.it, qty: r.value };
  if (!(n0(r.it.sale_price) > 0)) return { it: r.it, err: tr('حدد سعر البيع للصنف أولا') + ': ' + r.it.name };
  const x = OP57.labels([{ value: r.value, incl: r.vat_incl, rate: sVat(n0(r.it.vat_rate == null ? 15 : r.it.vat_rate)) }])[0], f = OP57.scaleFit(x.net, n0(r.it.sale_price));
  return f ? { it: r.it, qty: f.qty, price: f.price, bc: String(v).trim(), value: r.value, incl: r.vat_incl } : { it: r.it, err: tr('تعذر حساب كمية هذا الباركود، أدخل الصنف يدويا') };
}
// the price labels of a bill, as the server posts them: net and VAT inside the printed totals; labels printed before VAT join the other lines' VAT (vr)
function cartLabels(ls) {
  const a = (ls || []).filter(l => l.bc), x = OP57.labels(a.map(l => ({ value: l.value, incl: l.incl, rate: l.vat != null ? n0(l.vat) : l.it ? sVat(n0(l.it.vat_rate == null ? 15 : l.it.vat_rate)) : 15 }))), o = { net: 0, vat: 0, vr: [], by: x };
  a.forEach((l, i) => { const f = OP57.scaleFit(x[i].net, n0(l.it ? l.it.sale_price : l.sp)); if (f) { l.qty = f.qty; l.price = f.price; }   // the halala moved with its place in the bill
    o.net += x[i].net; if (x[i].own) o.vr.push([x[i].net, l.vat != null ? n0(l.vat) : l.it ? sVat(n0(l.it.vat_rate == null ? 15 : l.it.vat_rate)) : 15]); else o.vat += x[i].vat; });
  o.net = r2(o.net); o.vat = r2(o.vat); return o;
}
const labelRow = (l, i) => `<tr><td>${esc(uN(l.it.name))}<div class="small muted">${esc(tr('ملصق ميزان'))} · ${esc(tr(l.incl ? 'شامل الضريبة' : 'قبل الضريبة'))}</div></td>
  <td style="white-space:nowrap"><b class="num">${qtyTxt(l.qty)}</b> <span class="small muted">${esc(uN(l.it.unit) || '')}</span></td><td class="num r">${money(l.value)}</td><td><button class="btn sm" data-x="${i}" aria-label="${esc(tr('حذف'))}">×</button></td></tr>`;
const pluClean = v => { const s = String(v == null ? '' : v).trim().replace(/[٠-٩]/g, d => '٠١٢٣٤٥٦٧٨٩'.indexOf(d)).replace(/^0+/, ''); if (s && !/^\d{1,8}$/.test(s)) throw new Error(tr('رقم الصنف في الميزان أرقام فقط، حتى 8 خانات')); return s || null; };

const sancCan = () => tierOn('riyada') && (has('owner', 'admin', 'finance') || !!(S.grc && S.grc.has('compliance')));
const webCan = () => (has('owner', 'admin', 'itadmin') || !!S.itTeam) && tierOn('numow');
async function ops57Notifs(add, safe) {
  if (!S.cid || !S.session) return;
  if (webCan()) { const w = await safe(db.rpc('web_alerts', { p_company: S.cid }));
    if (w) { w.down.forEach(x => add(tr('موقع متوقف') + ': ' + x.name, '#/webmon', { hot: 1, at: x.at })); w.back.forEach(x => add(tr('عاد الموقع للعمل') + ': ' + x.name, '#/webmon', { at: x.at, ok: true }));
      w.cert.forEach(x => add(tr('شهادة الموقع تنتهي') + ': ' + x.name + ' · ' + x.until, '#/webmon', { hot: 1 })); } }
  if (sancCan()) { const s = await safe(db.rpc('sanction_alerts', { p_company: S.cid }));
    if (s && s.open) add(s.open + ' ' + tr('تطابقات محتملة في قوائم العقوبات بانتظار قرارك'), '#/sanctions', { hot: 1 });
    if (s && s.stale) add(tr('قائمة العقوبات قديمة، استورد نسخة أحدث. آخر استيراد') + ' ' + s.stale, '#/sanctions?t=lists', { hot: 1 }); }
}
