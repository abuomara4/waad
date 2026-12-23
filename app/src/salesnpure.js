/* ===== 0323: sales — pure helpers, no screen code (tests: node app/tests/salesnpure_test.js) =====
   chosen(): which quote lines count (plain lines, the chosen optional lines, one alternative per group: the chosen one, else the first),
     as so_alt_fix / so_totals do on the server.
   totals(): the quote's totals from its chosen lines (same rounding as so_fill_lines: amount and VAT in halalas).
   cfgPrice(): the configured price = the customer's price + the options' additions; cfgText() the line's description of the options.
   cfgCheck(): one option per group, the required groups chosen (the server's cfg_check says the same).
   revDiff(): what changed between two revisions of a quote (lines added, removed, changed qty / price / discount; totals).
   score(): the lead's points under the company's rules (crm_score_calc).
   allocate(): backorders served oldest order first from the free stock (backorder_list). ===== */
const SNP = (() => {
  const rnd = (n, d) => { const f = Math.pow(10, d), a = Math.abs(n), c = Number((Number(a.toPrecision(12)) * f).toPrecision(12)); return Math.sign(n) * Math.round(c) / f || 0; };
  const r2 = n => rnd(n, 2);
  function chosen(lines) {
    const ls = (lines || []).map(l => Object.assign({}, l)), seen = {};
    ls.forEach(l => { if (l.alt) { seen[l.alt] = seen[l.alt] || []; seen[l.alt].push(l); } });
    Object.values(seen).forEach(g => { if (!g.some(l => l.picked)) g[0].picked = true; else { let one = false; g.forEach(l => { if (l.picked && !one) one = true; else l.picked = false; }); } });
    return ls.map(l => !(l.opt || l.alt) ? true : !!l.picked);
  }
  function totals(lines, dec) {
    const d = Math.min(4, Math.max(2, +(dec || 2))), on = chosen(lines); let sub = 0, disc = 0, vat = 0;
    (lines || []).forEach((l, i) => { if (!on[i]) return; const q = +l.qty || 0, pr = rnd(+l.price || 0, d), np = rnd(pr * (1 - (+l.disc || 0) / 100), d), a = r2(q * np), v = r2(a * (l.vat == null ? 15 : +l.vat) / 100);
      sub = r2(sub + a); disc = r2(disc + r2(q * pr) - a); vat = r2(vat + v); });
    return { subtotal: sub, discount: disc, vat, total: r2(sub + vat) };
  }
  const cfgAdd = cfg => r2((cfg || []).reduce((a, o) => a + (+o.add || 0), 0));
  const cfgPrice = (base, cfg, dec) => rnd((+base || 0) + (cfg || []).reduce((a, o) => a + (+o.add || 0), 0), Math.min(4, Math.max(2, +(dec || 2))));
  const cfgText = cfg => (cfg || []).map(o => o.grp + ': ' + o.name).join('، ');
  function cfgCheck(opts, cfg) {
    const live = (opts || []).filter(o => o.active !== false), groups = {}, errs = [];
    (cfg || []).forEach(c => { if (!live.some(o => o.grp === c.grp && o.name === c.name)) errs.push(['na', c.name]); else { if (groups[c.grp]) errs.push(['two', c.grp]); groups[c.grp] = true; } });
    [...new Set(live.filter(o => o.required).map(o => o.grp))].forEach(g => { if (!groups[g]) errs.push(['req', g]); });
    return errs;
  }
  function revDiff(a, b) {
    const key = l => l.item_id + '|' + (l.description || '') + '|' + (l.section || ''), am = {}, bm = {}, out = { added: [], removed: [], changed: [] };
    (a || []).forEach(l => { (am[key(l)] = am[key(l)] || []).push(l); }); (b || []).forEach(l => { (bm[key(l)] = bm[key(l)] || []).push(l); });
    Object.keys(bm).forEach(k => bm[k].forEach((l, i) => { const o = (am[k] || [])[i]; if (!o) out.added.push(l);
      else if (+o.qty !== +l.qty || +o.unit_price !== +l.unit_price || +(o.disc_pct || 0) !== +(l.disc_pct || 0) || !!o.picked !== !!l.picked) out.changed.push({ from: o, to: l }); }));
    Object.keys(am).forEach(k => am[k].forEach((l, i) => { if (!(bm[k] || [])[i]) out.removed.push(l); }));
    return out;
  }
  function score(lead, rules) {
    const city = String(lead.city || '').trim().toLowerCase(); let s = 0; const parts = [];
    (rules || []).forEach(r => { const v = r.v; const hit = { source: lead.source === v, city: !!city && city === String(v || '').trim().toLowerCase(), value_min: lead.value != null && +lead.value >= +(v || 0),
      has_email: !!lead.email, has_phone: !!lead.phone, customer: !!lead.party_id, form: !!lead.form_id, campaign: !!lead.campaign_id }[r.f];
      if (hit) { s += +r.pts || 0; parts.push(r); } });
    return { score: Math.max(0, s), parts };
  }
  function allocate(rows, free) {
    const left = Object.assign({}, free);
    return rows.map(r => { const k = r.item + ':' + (r.wh || ''), a = Math.max(0, left[k] || 0), need = (+r.qty || 0) - (+r.delivered || 0), sh = Math.max(0, Math.min(a, need));
      left[k] = a - sh; return Object.assign({}, r, { left: need, ship_now: sh, status: sh >= need ? 'ready' : sh > 0 ? 'partial' : 'waiting' }); });
  }
  return { rnd, r2, chosen, totals, cfgAdd, cfgPrice, cfgText, cfgCheck, revDiff, score, allocate };
})();
if (typeof module !== 'undefined') module.exports = SNP;
