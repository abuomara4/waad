/* ===== 0321: supply planning figures — pure, no screen code (tests: node app/tests/supplypure_test.js) =====
   safety() / rop(): safety stock = z × √(L × σd² ÷ 30.4 + (d ÷ 30.4)² × σL²), reorder level = d ÷ 30.4 × L + safety stock,
     d and σd per month, L and σL in days — the same as ss_calc in 0321_supply_new_a.sql.
   wape(): the weighted error Σ|actual − forecast| ÷ Σ actual and the bias Σ(forecast − actual) ÷ Σ actual, in %.
   share(): the central warehouse's free stock shared over the branches' needs in proportion when it is short (rounded down).
   seasons(): Ramadan, Eid al-Fitr (1–4 Shawwal) and Eid al-Adha (9–13 Dhu al-Hijjah) between two dates by the Umm al-Qura
     calendar the browser knows (Intl); the sighting can move a day, so the planner checks and adjusts them.
   INCOTERMS: the eleven rules of Incoterms 2020 (ICC); the default moment the goods become the company's is a company's
     choice on each shipment (the rules set costs and risk, the contract sets ownership). */
const SCM = (() => {
  const Z = { 80: 0.8416, 85: 1.0364, 90: 1.2816, 95: 1.6449, 97.5: 1.96, 98: 2.0537, 99: 2.3263, 99.5: 2.5758, 99.9: 3.0902 };
  const LEVELS = Object.keys(Z).map(Number).sort((a, b) => a - b);
  const r6 = x => Math.round(x * 1e6) / 1e6;
  const safety = (z, avgM, sdM, lead, leadSd) => Math.ceil(r6(z * Math.sqrt(Math.max(+lead || 0, 0) * Math.pow(+sdM || 0, 2) / 30.4 + Math.pow((+avgM || 0) / 30.4, 2) * Math.pow(+leadSd || 0, 2))));
  const rop = (avgM, lead, ss) => Math.ceil(r6((+avgM || 0) / 30.4 * (+lead || 0) + (+ss || 0)));
  const r1 = x => Math.round(x * 10) / 10;
  function wape(rows) {
    let a = 0, e = 0, b = 0;
    rows.forEach(r => { a += +r.a || 0; e += Math.abs((+r.a || 0) - (+r.f || 0)); b += (+r.f || 0) - (+r.a || 0); });
    return a > 0 ? { wape: r1(100 * e / a), bias: r1(100 * b / a) } : { wape: null, bias: null };
  }
  function share(needs, free) {
    const tot = needs.reduce((s, n) => s + n, 0);
    return tot <= free ? needs.slice() : needs.map(n => tot > 0 ? Math.floor(n * free / tot) : 0);
  }
  const INCOTERMS = [['EXW', 'تسليم أرض المصنع'], ['FCA', 'التسليم للناقل'], ['FAS', 'التسليم بجانب السفينة'], ['FOB', 'التسليم على ظهر السفينة'],
    ['CFR', 'الكلفة والشحن'], ['CIF', 'الكلفة والتأمين والشحن'], ['CPT', 'أجرة النقل مدفوعة إلى'], ['CIP', 'أجرة النقل والتأمين مدفوعة إلى'],
    ['DAP', 'التسليم في المكان'], ['DPU', 'التسليم في المكان بعد التفريغ'], ['DDP', 'التسليم مع دفع الرسوم']];
  const ownAt = code => /^D/.test(code || '') ? 'delivery' : 'ship';
  const iso = d => d.toISOString().slice(0, 10);
  let FMT = null;
  function hijri(d) {   // {y, m, d} of a UTC date, or null when the browser has no Umm al-Qura calendar
    try { FMT = FMT || new Intl.DateTimeFormat('en-u-ca-islamic-umalqura-nu-latn', { timeZone: 'UTC', day: 'numeric', month: 'numeric', year: 'numeric' });
      if (!/umalqura/.test(FMT.resolvedOptions().calendar)) return null;
      const p = {}; FMT.formatToParts(d).forEach(x => { p[x.type] = x.value; }); return { y: +p.year, m: +p.month, d: +p.day }; } catch (e) { return null; }
  }
  function seasons(fromIso, toIso) {
    const out = [], a = new Date(fromIso + 'T12:00:00Z'), b = new Date(toIso + 'T12:00:00Z'), open = {};
    const kindOf = h => h.m === 9 ? 'ramadan' : h.m === 10 && h.d <= 4 ? 'eid_fitr' : h.m === 12 && h.d >= 9 && h.d <= 13 ? 'eid_adha' : null;
    const NAME = { ramadan: 'رمضان', eid_fitr: 'عيد الفطر', eid_adha: 'عيد الأضحى' };
    for (let d = new Date(a), n = 0; d <= b && n < 4000; d.setUTCDate(d.getUTCDate() + 1), n++) {
      const h = hijri(d); if (!h) return null;
      const k = kindOf(h);
      Object.keys(open).forEach(x => { if (x !== k) { out.push(open[x]); delete open[x]; } });
      if (k) { if (open[k]) open[k].ends = iso(d); else open[k] = { kind: k, name: NAME[k] + ' ' + h.y, starts: iso(d), ends: iso(d) }; }
    }
    Object.keys(open).forEach(x => out.push(open[x]));
    return out;
  }
  return { Z, LEVELS, safety, rop, wape, share, INCOTERMS, ownAt, hijri, seasons };
})();
if (typeof module !== 'undefined') module.exports = SCM;
