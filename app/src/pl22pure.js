/* ===== 0334: projects and legal — pure rules, no screen code (tests: node app/tests/pl22pure_test.js) =====
   PLC: the project's calendar (working days between two dates) and the notice of a claim against the contract's period.
   PLB: two budget versions compared line by line.
   LGF: an outside-counsel invoice checked against the approved fee terms (same rules as lg_inv_check in 0334). ===== */
const PLC = (() => {
  const addD = (s, n) => { const d = new Date(s + 'T12:00:00Z'); d.setUTCDate(d.getUTCDate() + n); return d.toISOString().slice(0, 10); };
  // a day is worked when it is an extra working day of the project, or a project weekday that is not a holiday or a day off
  function isWork(d, cal) {
    if (!cal || !(cal.days || []).length) return true;
    if ((cal.on || []).includes(d)) return true;
    return cal.days.includes(new Date(d + 'T12:00:00Z').getUTCDay()) && !(cal.off || []).includes(d);
  }
  function workdays(from, to, cal) {
    if (!from || !to || to < from) return 0;
    let n = 0; for (let d = from, i = 0; d <= to && i < 4000; d = addD(d, 1), i++) if (isWork(d, cal)) n++;
    return n;
  }
  // a notice later than the contract's period (days counted from awareness, calendar days as most contracts write it; the period is the company's entry)
  function noticeLate(c, todayS) {
    if (!c || !c.notice_days || !c.aware_on) return null;
    const sent = c.notice_on || todayS, days = Math.round((new Date(sent + 'T12:00:00Z') - new Date(c.aware_on + 'T12:00:00Z')) / 864e5);
    return { days, late: days > +c.notice_days, sent: !!c.notice_on, due: addD(c.aware_on, +c.notice_days) };
  }
  return { isWork, workdays, noticeLate, addD };
})();

const PLB = (() => {
  // lines matched by cost type + name; added, removed and changed lines with the difference
  function diff(a, b) {
    const key = l => (l.type || '') + '|' + String(l.name || '').trim();
    const A = {}, B = {}; (a || []).forEach(l => A[key(l)] = l); (b || []).forEach(l => B[key(l)] = l);
    const out = [];
    Object.keys(Object.assign({}, A, B)).forEach(k => {
      const x = A[k], y = B[k], va = x ? +x.amount || 0 : 0, vb = y ? +y.amount || 0 : 0;
      if (Math.abs(va - vb) < 0.005) return;
      out.push({ type: (x || y).type, name: (x || y).name, from: va, to: vb, delta: Math.round((vb - va) * 100) / 100, kind: !x ? 'added' : !y ? 'removed' : 'changed' });
    });
    return out.sort((p, q) => Math.abs(q.delta) - Math.abs(p.delta));
  }
  const total = ls => Math.round((ls || []).reduce((s, l) => s + (+l.amount || 0), 0) * 100) / 100;
  return { diff, total };
})();

const LGF = (() => {
  const r2 = x => Math.round(x * 100) / 100;
  const norm = s => String(s || '').trim().toLowerCase();
  // terms: {basis: hourly|fixed|capped, rates: [{role, rate}], fixed_amount, cap_amount, valid_from, valid_to, status}; prior = approved before on the same terms
  function check(lines, terms, prior, earlier) {
    prior = +prior || 0; const t = terms || null, keyOf = (l, a) => [l.worked_on || '', norm(l.person), +a, norm(l.description)].join('|');
    const amt = l => l.amount != null && l.amount !== '' ? +l.amount : (l.hours != null && l.rate != null ? r2(+l.hours * +l.rate) : 0);
    // a line billed twice (in this invoice or an earlier one of the firm): both copies are flagged, as in the database
    const cnt = {}; (earlier || []).forEach(l => { const k = keyOf(l, amt(l)); cnt[k] = (cnt[k] || 0) + 1; }); (lines || []).forEach(l => { const k = keyOf(l, amt(l)); cnt[k] = (cnt[k] || 0) + 1; });
    const out = (lines || []).map(l => {
      const amount = amt(l);
      const fl = []; let agreed = null, expected = amount; const kind = l.kind || 'time';
      if (l.hours != null && l.rate != null && Math.abs(r2(+l.hours * +l.rate) - amount) > 0.01) fl.push('math');
      if (t && kind === 'time') {
        const r = (t.rates || []).find(x => norm(x.role) === norm(l.role));
        agreed = r ? +r.rate : null;
        if (t.basis === 'fixed') { fl.push('fixed_basis'); expected = 0; }
        else if (agreed == null) { fl.push('no_rate'); expected = 0; }
        else { expected = r2((+l.hours || 0) * agreed); if ((+l.rate || 0) > agreed) fl.push('rate_above'); if (l.hours == null) fl.push('no_hours'); }
      }
      if (t && l.worked_on && ((t.valid_from && l.worked_on < t.valid_from) || (t.valid_to && l.worked_on > t.valid_to))) fl.push('out_of_period');
      if (cnt[keyOf(l, amount)] > 1) fl.push('duplicate');
      return { amount, agreed, expected, flags: fl };
    });
    const claimed = r2(out.reduce((s, x) => s + x.amount, 0)), exps = r2((lines || []).reduce((s, l, i) => s + ((l.kind === 'expense') ? out[i].amount : 0), 0));
    let expected = r2(out.reduce((s, x) => s + x.expected, 0)); const flags = [];
    if (!t) flags.push('no_terms');
    else {
      if (t.basis === 'fixed') { const left = Math.max(+t.fixed_amount - prior, 0); expected = r2(left + exps); if (claimed - exps > left + 0.005) flags.push('over_fixed'); }
      if (t.basis === 'capped' && prior + claimed > +t.cap_amount + 0.005) { flags.push('over_cap'); expected = Math.min(expected, Math.max(+t.cap_amount - prior, 0)); }
      if (t.status && t.status !== 'approved') flags.push('terms_not_approved');
    }
    if (out.some(x => x.flags.length)) flags.push('line_flags');
    return { lines: out, claimed, expected: r2(expected), flags };
  }
  return { check };
})();
if (typeof module !== 'undefined') module.exports = { PLC, PLB, LGF };
