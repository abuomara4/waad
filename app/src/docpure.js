// 0368: the figures of a sales or purchase document as the database works them out (fx_apply, so_totals, pay_signed): plain logic,
// node app/tests/doc_test.js compares it with sums done by hand.
const DOCP = (() => {
  const n = v => Number(v || 0), rd = (v, d) => { const x = n(v), k = Math.pow(10, d), a = Math.abs(x); return Math.sign(x) * Math.round(Number((Number(a.toPrecision(14)) * k).toPrecision(14))) / k || 0; };
  const r2 = v => rd(v, 2);
  // what a voucher takes off its document: money given back is put back. A cancelled voucher has its counter voucher (a negative amount)
  const signed = p => (p.direction === 'out' && p.invoice_id) || (p.direction === 'in' && p.bill_id) ? -n(p.amount) : n(p.amount);
  const paid = ps => r2((ps || []).reduce((a, p) => a + signed(p), 0));
  const byRate = rows => { const m = {}; rows.forEach(x => { m[x.r] = (m[x.r] || 0) + x.a; }); return r2(Object.keys(m).reduce((s, r) => s + r2(m[r] * r / 100), 0)); };
  // lines [{ qty, price, disc, vat }]. opt: dec = price decimals (riyals), rate = riyals for one unit of the currency (0 = riyals),
  // The VAT is rounded once per rate on the document (ZATCA), a supplier's bill included; opt.printed = the VAT written on his invoice, kept as it is.
  // In a currency quantity x price is rounded once, in the currency; the riyals of the lines add up to round(total x rate)
  const doc = (lines, opt = {}) => {
    const rate = n(opt.rate), dec = rate ? 4 : opt.dec == null ? 2 : opt.dec, given = opt.printed != null && opt.printed !== '', vat = byRate;
    let run = 0, gross = 0; const amounts = [], rows = [], sar = [];
    lines.forEach(l => { const q = n(l.qty), p = rd(l.price, dec), a = r2(q * rd(p * (1 - n(l.disc) / 100), dec)), r = l.vat == null ? 15 : n(l.vat);
      gross += r2(q * p); amounts.push(a); rows.push({ a, r }); if (rate) { const b = r2(r2(run + a) * rate) - r2(run * rate); run = r2(run + a); sar.push({ a: r2(b), r }); } });
    const sum = x => r2(x.reduce((s, y) => s + y.a, 0)), out = { amounts, gross: r2(gross), net: sum(rows), vat: given ? r2(opt.printed) : vat(rows) }; out.total = r2(out.net + out.vat);
    if (rate) { const s = { net: sum(sar), vat: given ? r2(n(opt.printed) * rate) : vat(sar), amounts: sar.map(x => x.a) }; s.total = r2(s.net + s.vat); out.sar = s; } else out.sar = { net: out.net, vat: out.vat, total: out.total, amounts };
    return out; };
  return { r2, rd, signed, paid, doc };
})();
if (typeof module !== 'undefined') module.exports = DOCP;
