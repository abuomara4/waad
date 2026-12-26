'use strict';
/* ===== 0374: plain logic of the second round of finance findings, without the page (node app/tests/fin74_test.js) ===== */
const F74 = (() => {
  const r2 = x => Math.round((Number(x) + Number.EPSILON * Math.sign(x || 0)) * 100) / 100;
  // items the system makes for its own invoices: never goods on a till
  const SYS = ['ADV-PREPAY', 'PRJ-CLM', 'PRJ-HRS', 'PRJ-MS', 'RENTAL', 'LEASE', 'REPAIR', 'ASSET-SALE'], sys = code => SYS.includes(code);
  // a country other than the Kingdom, as two letters
  const REG = typeof Intl !== 'undefined' && Intl.DisplayNames ? new Intl.DisplayNames(['en'], { type: 'region', fallback: 'none' }) : null, NOT = ['ZZ', 'EU', 'EZ', 'UN', 'QO', 'XA', 'XB'];
  // the browser's own list of the world's regions says whether the letters are a country at all («XX» is none)
  const real = v => { if (NOT.includes(v)) return false; try { return !REG || !!REG.of(v); } catch (e) { return true; } };
  const abroad = c => { const v = String(c || '').trim().toUpperCase(); return /^[A-Z]{2}$/.test(v) && v !== 'SA' && real(v) ? v : null; };
  // tax understated in a filed return: from SAR 15,000 it is corrected with the Authority, below it goes into the next return (VAT IR 63)
  const late = v => r2(v || 0) >= 15000;
  // the lines of a sale at 0% whose item is taxed at 15%: only an export explains them (VAT IR 32, 33). what = goods | service
  const exports_ = (lines, items) => lines.map(l => { const it = l.what && String(l.what).startsWith('i:') ? items.find(i => i.id === l.what.slice(2)) : null;
    if (!it || l.vat == null || Number(l.vat) !== 0) return null;
    const own = Number(it.vat_rate == null ? 15 : it.vat_rate) === 0 && it.vat_exempt_code;
    if (own && !['VATEX-SA-32', 'VATEX-SA-33'].includes(own)) return null;
    return { name: it.name, what: own === 'VATEX-SA-33' || (!own && it.type === 'service') ? 'service' : 'goods' }; }).filter(Boolean);
  // the evidence of an export of goods (VAT IR 32(1), 32(3)): what is missing and the days left of the ninety
  const NEED = ['decl_no', 'decl_on', 'ship_no', 'ship_on', 'place'];
  const day = d => Date.UTC(+d.slice(0, 4), +d.slice(5, 7) - 1, +d.slice(8, 10)) / 864e5;
  const proof = (doc, date, today) => { const miss = NEED.filter(k => !(doc || {})[k]); return { miss, ok: !miss.length, left: day(date) + 90 - day(today) }; };
  // the sale of a fixed asset: the price is before VAT; the gain compares the price without VAT with the book value
  const asset = (kind, price, book) => { const p = r2(price || 0), vat = kind === 'std' ? r2(p * 15 / 100) : 0; return { net: p, vat, total: r2(p + vat), gain: r2(p - (book || 0)) }; };
  // the operating figure of the indirect cash flow, from its parts
  const op = o => { if (!o) return 0; const s = k => (o[k] || []).reduce((a, r) => a + Number(r.amount || 0), 0); return r2(Number(o.profit || 0) + (o.adj ? s('adj') : Number(o.noncash || 0)) + s('provisions') + s('wc')); };
  // an invoice with an export line is a tax invoice, not a simplified one, whoever the customer is
  const std = lines => (lines || []).some(l => ['VATEX-SA-32', 'VATEX-SA-33'].includes(l.vat_code));
  // one bank line against several book lines: what is left is the fee
  const rest = (bank, picks) => r2(Number(bank) - picks.reduce((a, x) => a + Number(x), 0));
  return { sys, std, abroad, late, exports: exports_, proof, asset, op, rest, r2 };
})();
if (typeof module !== 'undefined') module.exports = F74;
