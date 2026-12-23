'use strict';
/* ===== 0329: the figures of sales group B, without the page (node tests: app/tests/salesb_test.js).
   rebateRate mirrors public.rebate_rate; the channel files and the order mapping are plain data. ===== */
const SXB = (() => {
  const r2 = v => Math.sign(v) * Math.round(Math.abs(v) * 100 + 1e-9) / 100;
  const r3 = v => Math.sign(v) * Math.round(Math.abs(v) * 1000 + 1e-9) / 1000;
  // tiers [{from, pct}] → {pct, tier_pct, amount, next:{from, pct, gap}|null}; retro: the tier reached on the whole base, else each band its rate
  function rebateRate(tiers, base, retro = true) {
    const t = (tiers || []).map(x => ({ from: +x.from, pct: +x.pct })).filter(x => isFinite(x.from) && isFinite(x.pct)).sort((a, b) => a.from - b.from);
    const b = Math.max(+base || 0, 0); let cur = 0, amt = 0, next = null;
    t.forEach((x, i) => { const nf = i < t.length - 1 ? t[i + 1].from : null;
      if (b >= x.from) { cur = x.pct; if (!retro) amt += (Math.min(b, nf == null ? b : nf) - x.from) * x.pct / 100; }
      else if (!next) next = { from: x.from, pct: x.pct, gap: r3(x.from - b) }; });
    if (retro) amt = b * cur / 100;
    return { pct: b > 0 ? r3(retro ? cur : amt / b * 100) : 0, tier_pct: cur, amount: r2(amt), next };
  }
  // tiers typed as lines «from pct» (or «from: pct»), the way the form takes them
  function parseTiers(txt) {
    return String(txt || '').split(/\n|;|،/).map(s => s.trim()).filter(Boolean).map(s => { const m = s.replace(/[٠-٩]/g, d => '٠١٢٣٤٥٦٧٨٩'.indexOf(d)).replace(/,/g, '').match(/^(\d+(?:\.\d+)?)\s*[:=\s]\s*(\d+(?:\.\d+)?)\s*%?$/);
      return m ? { from: +m[1], pct: +m[2] } : { bad: s }; });
  }
  // a CSV cell / file the stores read (UTF-8 with a BOM so Excel shows Arabic)
  const csvCell = v => { const s = v == null ? '' : String(v); return /[",\n\r]/.test(s) ? '"' + s.replace(/"/g, '""') + '"' : s; };
  const toCsv = rows => '\ufeff' + rows.map(r => r.map(csvCell).join(',')).join('\r\n') + '\r\n';
  // the fields of the files and their default column names (the company writes its store's own names in the channel)
  const OUT = ['sku', 'barcode', 'name', 'qty', 'price'];
  const IN = ['ext_no', 'name', 'phone', 'email', 'city', 'address', 'sku', 'qty', 'price', 'note'];
  // Shopify's published CSV columns (products and orders export); to be checked by the company: the store may rename them
  const PRESETS = {
    shopify: { out: { sku: 'Variant SKU', barcode: 'Variant Barcode', name: 'Title', qty: 'Variant Inventory Qty', price: 'Variant Price' },
      in: { ext_no: 'Name', name: 'Billing Name', phone: 'Billing Phone', email: 'Email', city: 'Shipping City', address: 'Shipping Address1', sku: 'Lineitem sku', qty: 'Lineitem quantity', price: 'Lineitem price', note: 'Notes' } } };
  const norm = s => String(s == null ? '' : s).trim().toLowerCase().replace(/\s+/g, ' ');
  // the stock and price file: the header row in the store's names, one row per item
  function stockRows(rows, map) {
    const m = Object.assign({}, map || {}), cols = OUT.filter(k => m[k] !== '-');
    return [cols.map(k => m[k] || k), ...rows.map(r => cols.map(k => r[k] == null ? '' : r[k]))];
  }
  // the store's order sheet → rows for chan_import; an order's later lines without customer details take the first line's
  function orderRows(hdr, body, map) {
    const m = Object.assign({}, map || {}), idx = {}, H = (hdr || []).map(norm);
    IN.forEach(k => { const want = norm(m[k] || k); const i = H.indexOf(want); if (i >= 0) idx[k] = i; });
    const missing = ['ext_no', 'sku', 'qty'].filter(k => !(k in idx)), out = [], first = {};
    if (missing.length) return { rows: [], missing };
    (body || []).forEach(r => { const x = {}; Object.entries(idx).forEach(([k, i]) => { const v = r[i]; if (v != null && String(v).trim() !== '') x[k] = String(v).trim(); });
      if (!x.ext_no || !x.sku) return;
      if (x.price != null) x.price = +String(x.price).replace(/[^0-9.\-]/g, '') || 0;
      if (x.qty != null) x.qty = +String(x.qty).replace(/[^0-9.\-]/g, '') || 0;
      const f = first[x.ext_no]; if (f) ['name', 'phone', 'email', 'city', 'address', 'note'].forEach(k => { if (!x[k] && f[k]) x[k] = f[k]; }); else first[x.ext_no] = x;
      out.push(x); });
    return { rows: out, missing: [], orders: Object.keys(first).length };
  }
  // a Saudi mobile for wa.me (click-to-chat only): 05XXXXXXXX → 9665XXXXXXXX
  const waNo = p => { const d = String(p || '').replace(/[^0-9]/g, ''); return /^05\d{8}$/.test(d) ? '966' + d.slice(1) : /^9665\d{8}$/.test(d) ? d : /^5\d{8}$/.test(d) ? '966' + d : ''; };
  // a picture for a quick button: the largest side scaled to `max` (the canvas does the drawing in the page)
  const fitBox = (w, h, max = 96) => { const k = Math.min(1, max / Math.max(w, h, 1)); return { w: Math.max(1, Math.round(w * k)), h: Math.max(1, Math.round(h * k)) }; };
  return { r2, r3, rebateRate, parseTiers, csvCell, toCsv, OUT, IN, PRESETS, stockRows, orderRows, waNo, fitBox };
})();
if (typeof module !== 'undefined') module.exports = SXB;
