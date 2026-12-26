/* ===== 0356: work in the field — plain logic (node app/tests/field56_test.js).
   price():   the price the phone shows, chosen exactly as list_price() does on the server (which checks it again);
   stops():   a suggested order, nearest next from a start point, straight lines only; places without a point go last;
   local():   the day as the phone knows it: the server's copy with the entries still waiting on the device applied;
   load():    what goes into the vehicle, the last stop first; days / at(): the board's days and a visit moved to another day. ===== */
const F56 = (() => {
  const G = typeof SLP !== 'undefined' ? SLP : require('./salespure.js');
  function price(item, list, qty, dec) {
    const base = +item.price || 0; if (!list) return base;
    const d = Math.min(4, Math.max(2, +dec || 2)), q = +qty || 1;
    const ru = (list.rules || []).filter(r => r[0] === item.id && +r[1] <= q).sort((a, b) => b[1] - a[1])[0];
    if (ru) return ru[2] != null ? +ru[2] : G.rnd(base * (1 - ru[3] / 100), d);
    return G.rnd(base * (1 - (+list.pct || 0) / 100), d);
  }
  function totals(lines, dec) {
    const r = lines.map(l => G.line(l, { dec })), s = k => G.r2(r.reduce((a, x) => a + x[k], 0));
    const by = {}; lines.forEach((l, i) => { const v = l.vat == null ? 15 : +l.vat; by[v] = (by[v] || 0) + r[i].amount; });   // 0368: the VAT once per rate, as the order and its invoice
    const vat = G.r2(Object.keys(by).reduce((a, v) => a + G.r2(G.r2(by[v]) * v / 100), 0));
    return { net: s('amount'), vat, gross: G.r2(s('amount') + vat) };
  }
  function stops(points, start) {
    const has = p => p.lat != null && p.lng != null, st = start && has(start) ? start : null;
    const r = G.route(points, st); if (r.length && !st) r[0].leg = 0;
    return { order: r.concat(points.filter(p => !has(p)).map(p => Object.assign({}, p, { leg: null }))), metres: r.reduce((a, p) => a + p.leg, 0), blind: points.filter(p => !has(p)).length };
  }
  // the straight-line length of an order as it stands
  function length(points, start) { let at = start && start.lat != null ? start : null, m = 0; points.forEach(p => { if (p.lat == null || p.lng == null) return; if (at) m += G.metres(at, p); at = p; }); return m; }
  function local(pack, q) {
    const vs = (pack.visits || []).map(v => Object.assign({}, v, { wait: [], bad: [] })), find = p => vs.find(v => v.id === p.visit) || vs.find(v => v.party === p.party);
    (q || []).filter(x => x.kind === 'field' && x.day === pack.day).forEach(x => {
      const p = x.p || {}; let v = find(p);
      if (x.op === 'add') { if (!v && !x.err) { v = { id: p.id, party: p.party, seq: 9999, status: 'planned', source: 'rep', orders: [], wait: [], bad: [] }; vs.push(v); } if (v && !x.err) v.wait.push(x); return; }
      if (!v) return;
      if (x.err) { v.bad.push(x); return; }
      v.wait.push(x);
      if (x.op === 'in' && v.status === 'planned') { v.status = 'in'; v.in_at = x.at; }
      if (x.op === 'out' && v.status === 'in') { v.status = 'done'; v.out_at = x.at; v.result = p.result; v.note = p.note; v.next_on = p.next_on || null; }
      if (x.op === 'skip' && v.status === 'planned') { v.status = 'skipped'; v.note = p.note; }
    });
    return vs.sort((a, b) => a.seq - b.seq);
  }
  // a trip's stops with the results still waiting on the driver's phone
  const trip = (t, q) => Object.assign({}, t, { stops: (t.stops || []).map(s => { const mine = (q || []).filter(x => x.kind === 'field' && x.op === 'stop' && x.p.stop === s.id), w = mine.find(x => !x.err), b = mine.find(x => x.err);
    return Object.assign({}, s, w && s.status === 'pending' ? { status: w.p.result, waiting: true } : {}, b ? { bad: b } : {}); }) });
  // [{seq, customer, note, lines}] the last stop first: it is loaded first and comes out last
  const load = ss => [...ss].sort((a, b) => b.seq - a.seq);
  function sum(ss) { const m = new Map(); ss.forEach(s => s.lines.forEach(l => { const k = l.item, x = m.get(k) || { code: l.code, name: l.name, unit: l.unit, qty: 0 }; x.qty = G.rnd(x.qty + +l.qty, 3); m.set(k, x); })); return [...m.values()].sort((a, b) => String(a.code).localeCompare(String(b.code))); }
  const add = (d, n) => new Date(Date.parse(d + 'T12:00:00Z') + n * 864e5).toISOString().slice(0, 10), dow = d => new Date(d + 'T12:00:00Z').getUTCDay();
  const week = d => { const s = add(d, -dow(d)); return Array.from({ length: 7 }, (_, i) => add(s, i)); };   // Sunday first
  const loc = iso => new Date(Date.parse(iso) + 3 * 36e5).toISOString(), hm = iso => loc(iso).slice(11, 16), dayOf = iso => loc(iso).slice(0, 10);   // Riyadh, no summer time
  const at = (d, t) => new Date(d + 'T' + t + ':00+03:00').toISOString(), move = (iso, d) => at(d, hm(iso));
  const mins = t => +t.slice(0, 2) * 60 + +t.slice(3, 5), tm = m => { m = Math.max(0, Math.min(1439, Math.round(m / 15) * 15)); return String(Math.floor(m / 60)).padStart(2, '0') + ':' + String(m % 60).padStart(2, '0'); };
  return { price, totals, stops, length, local, trip, load, sum, add, dow, week, hm, dayOf, at, move, mins, tm };
})();
if (typeof module !== 'undefined') module.exports = F56;
