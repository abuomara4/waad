/* ===== 0310: sales figures — pure, no screen code (tests: node app/tests/salespure_test.js) =====
   r2 / rnd: half away from zero on the decimal value, as Postgres round(numeric, n) posts it.
   line(): one quote / order line as so_fill_lines (0310) stores it: the price at the company's decimals (2, 3 or 4), in a foreign currency
     the riyal price = price × rate at those decimals, the net price after the discount at those decimals, the amount and VAT in halalas.
   earlySplit(): the early-payment discount shared over the invoice's VAT rates by gross, the last rate taking the rounding (early_disc_split).
   metres(): great-circle distance (the same formula as field_job_checkin).
   route(): the day's visits in a nearest-next order from a start point (a suggestion for the dispatcher, not an optimised route). ===== */
const SLP = (() => {
  const rnd = (n, d) => { const f = Math.pow(10, d), a = Math.abs(n), c = Number((Number(a.toPrecision(12)) * f).toPrecision(12)); return Math.sign(n) * Math.round(c) / f || 0; };
  const r2 = n => rnd(n, 2);
  function line(l, o) {
    const d = Math.min(4, Math.max(2, +((o || {}).dec || 2))), rate = (o || {}).rate ? +o.rate : null, q = +l.qty || 0, dc = +(l.disc || 0), vr = l.vat == null ? 15 : +l.vat;
    const typed = rnd(+l.price || 0, d), unit = rate ? rnd(typed * rate, d) : typed, net = rnd(unit * (1 - dc / 100), d), amount = r2(q * net), vat = r2(amount * vr / 100);
    const fxNet = rate ? rnd(typed * (1 - dc / 100), d) : null, fxAmount = rate ? r2(q * fxNet) : null;
    return { unit, net, amount, vat, gross: r2(amount + vat), discount: r2(r2(q * unit) - amount), fxAmount, fxGross: rate ? r2(fxAmount + r2(fxAmount * vr / 100)) : null };
  }
  function earlySplit(disc, groups) {
    const tot = groups.reduce((a, g) => a + +g.gross, 0); if (!(tot > 0)) return [];
    let left = r2(disc);
    return groups.map((g, i) => { const share = i === groups.length - 1 ? left : r2(disc * g.gross / tot); left = r2(left - share);
      const net = r2(share / (1 + g.rate / 100)); return { rate: g.rate, share, net, vat: r2(share - net) }; });
  }
  const rad = x => x * Math.PI / 180;
  function metres(a, b) {
    const s = Math.pow(Math.sin(rad(b.lat - a.lat) / 2), 2) + Math.cos(rad(a.lat)) * Math.cos(rad(b.lat)) * Math.pow(Math.sin(rad(b.lng - a.lng) / 2), 2);
    return Math.round(2 * 6371000 * Math.asin(Math.sqrt(s)));
  }
  function route(points, start) {
    const left = points.filter(p => p.lat != null && p.lng != null), out = []; let at = start || left[0];
    while (left.length) { let bi = 0, bd = Infinity; left.forEach((p, i) => { const d = metres(at, p); if (d < bd) { bd = d; bi = i; } }); const p = left.splice(bi, 1)[0]; out.push(Object.assign({}, p, { leg: bd })); at = p; }
    return out;
  }
  // the points on a plain box (no map tiles): x / y between 0 and 1, north up, a small margin
  function box(points) {
    const ps = points.filter(p => p.lat != null && p.lng != null); if (!ps.length) return [];
    const la = ps.map(p => +p.lat), lo = ps.map(p => +p.lng), a0 = Math.min(...la), a1 = Math.max(...la), o0 = Math.min(...lo), o1 = Math.max(...lo), sa = (a1 - a0) || 1, so = (o1 - o0) || 1;
    return ps.map(p => Object.assign({}, p, { x: rnd(0.05 + 0.9 * (+p.lng - o0) / so, 4), y: rnd(0.05 + 0.9 * (a1 - +p.lat) / sa, 4) }));
  }
  return { rnd, r2, line, earlySplit, metres, route, box };
})();
if (typeof module !== 'undefined') module.exports = SLP;
