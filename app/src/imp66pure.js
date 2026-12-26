'use strict';
/* ===== 0366: the plain checks of the file imports, without the page (node test: app/tests/imp66_test.js) ===== */
const IMP66 = (() => {
  // a day that exists: «2026-02-30» is written like a date, and Date rolls it over to March
  const dateOk = s => { const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(s || '')); if (!m || +m[1] < 1900 || +m[1] > 2200) return false;
    const d = new Date(Date.UTC(+m[1], +m[2] - 1, +m[3])); return d.getUTCMonth() === +m[2] - 1 && d.getUTCDate() === +m[3]; };
  const days = (a, b) => Math.round((Date.parse(b + 'T00:00:00Z') - Date.parse(a + 'T00:00:00Z')) / 864e5);
  // a Saudi mobile as people write it → 05XXXXXXXX or +9665XXXXXXXX (the two forms the database takes); anything else comes back as written
  const phone = v => { let s = String(v || '').replace(/[\s()-]/g, '').replace(/\.0+$/, ''); if (/^00966/.test(s)) s = '+' + s.slice(2); if (/^\+?96605\d{8}$/.test(s)) s = '+966' + s.slice(-9);
    if (/^5\d{8}$/.test(s)) s = '0' + s; if (/^9665\d{8}$/.test(s)) s = '+' + s; return s; };
  const phoneOk = s => /^(05\d{8}|\+9665\d{8})$/.test(s), mailOk = s => /^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(s);
  // a mobile found by any way of writing it: the last nine digits
  const phoneKey = v => { const d = String(v || '').replace(/\D/g, ''); return d.length >= 9 ? d.slice(-9) : d; };
  const overlap = (a, b) => (!a.end_date || !b.hire_date || a.end_date >= b.hire_date) && (!b.end_date || !a.hire_date || b.end_date >= a.hire_date);
  /* The same ID number or IBAN twice, in the file or with someone registered. rows: [{ row, emp_no, name, national_id, iban, hire_date, end_date }],
     staff: the registered people the same way without «row». → Map(row → { errs, warns }). Two people with one ID at the same time = one person
     paid twice: an error on both rows. A former employee's ID (hired again), or one IBAN for two people, may be right: a warning. */
  function twice(rows, staff, tr) {
    const out = new Map(), at = r => { if (!out.has(r.row)) out.set(r.row, { errs: [], warns: [] }); return out.get(r.row); }, T = tr || (x => x);
    const who = r => (r.row ? T('السطر') + ' ' + r.row + ' ' : '') + (r.name || '') + ' (' + r.emp_no + ')';
    for (const k of ['national_id', 'iban']) {
      const m = new Map(), add = r => { const v = String(r[k] || '').trim(); if (!v || v.includes('•')) return; if (!m.has(v)) m.set(v, []); m.get(v).push(r); };
      rows.forEach(add); const inFile = new Set(rows.map(r => String(r.emp_no))); staff.filter(s => !inFile.has(String(s.emp_no))).forEach(add);
      for (const g of m.values()) for (const r of g) { if (!r.row) continue;
        const others = g.filter(o => o !== r), hard = k === 'national_id' ? others.filter(o => overlap(r, o)) : [], soft = others.filter(o => !hard.includes(o));
        const txt = l => l.slice(0, 3).map(who).join('، ') + (l.length > 3 ? ' +' + (l.length - 3) : '');
        if (hard.length) at(r).errs.push(T('رقم الهوية نفسه لموظف آخر') + ': ' + txt(hard));
        if (soft.length) at(r).warns.push(T(k === 'iban' ? 'الآيبان نفسه لموظف آخر، تأكد أنه لا يُصرف له مرتين' : 'رقم الهوية نفسه لموظف سابق') + ': ' + txt(soft)); }
    }
    return out;
  }
  // check digits: a national or residence number (the Luhn rule its ten digits follow) and an IBAN (ISO 13616)
  const nidOk = s => { let t = 0; for (let i = 0; i < 10; i++) { let d = +s[i]; if (i % 2 === 0) { d *= 2; if (d > 9) d -= 9; } t += d; } return t % 10 === 0; };
  const ibanOk = s => { let m = 0; for (const c of (s.slice(4) + s.slice(0, 4)).replace(/[A-Z]/g, x => String(x.charCodeAt(0) - 55))) m = (m * 10 + +c) % 97; return m === 1; };
  /* The employee's own form (0369): the import's checks on what was typed. row: { emp_no, full_name, national_id, iban, phone, email, hire_date, end_date },
     staff: the others, old: the row as it was (an old value left alone is not questioned). → { errs, warns }: errs stop, warns are shown and asked once */
  function person(row, staff, old, tr) {
    const errs = [], warns = [], T = tr || (x => x), o = old || {}, nw = k => row[k] && !String(row[k]).includes('•') && row[k] !== o[k];
    if (nw('phone') && !phoneOk(row.phone)) errs.push(T('رقم الجوال بصيغة 05XXXXXXXX'));
    if (nw('email') && !mailOk(row.email)) errs.push(T('البريد الإلكتروني غير صحيح'));
    if (nw('national_id') && /^[12]\d{9}$/.test(row.national_id) && !nidOk(row.national_id)) warns.push(T('رقم الهوية لا يطابق رقم التحقق، راجعه'));
    if (nw('iban') && /^SA\d{22}$/.test(row.iban) && !ibanOk(row.iban)) (/^SA0+$/.test(row.iban) ? errs : warns).push(T('الآيبان لا يطابق رقم التحقق، راجعه'));
    const m = twice([{ row: 1, emp_no: row.emp_no, name: row.full_name, national_id: nw('national_id') ? row.national_id : '', iban: nw('iban') ? row.iban : '', hire_date: row.hire_date, end_date: row.end_date }], staff.map(e => Object.assign({ name: e.full_name }, e)), T).get(1);
    if (m) { errs.push(...m.errs); warns.push(...m.warns); }
    return { errs, warns };
  }
  /* Opening balances: what the database would refuse, for every row at once. accs: { code: { type, is_header } }, items: Set of stock item codes,
     branches: Set of codes in capitals (null = not checked). → [{ i, code, why }] with why: pl | header | detail | missing | item | branch | amount | name */
  function opening(rows, accs, items, branches) {
    const out = [];
    rows.forEach((r, i) => { const add = (why, code) => out.push({ i, why, code: String(code == null ? '' : code) });
      if (r.branch && branches && !branches.has(String(r.branch).trim().toUpperCase())) add('branch', r.branch);
      if (r.t === 'acc') { const c = String(r.a || '').trim(), a = accs[c]; if (!a) add('missing', c); else if (a.is_header) add('header', c); else if (['1200', '2100', '1300'].includes(c)) add('detail', c);
        else if (a.type === 'rev' || a.type === 'exp') add('pl', c); if (r.d < 0 || r.c < 0) add('amount', c); }
      else if (r.t === 'item') { if (items && !items.has(String(r.code || '').trim())) add('item', r.code); if (!(r.qty > 0) || !(r.cost >= 0)) add('amount', r.code); }
      else { if (String(r.name || '').trim().length < 2) add('name', r.name); if (!(r.amount > 0)) add('amount', r.name); } });
    return out;
  }
  const r2 = x => Math.round((x + Number.EPSILON) * 100) / 100;
  // a company that moves in mid-year: its income and expenses so far as one line, the year's result, on retained earnings (one line per branch)
  function yearResult(rows, accs, to = '3200') {
    const pl = r => r.t === 'acc' && accs[String(r.a).trim()] && ['rev', 'exp'].includes(accs[String(r.a).trim()].type), by = new Map(), out = rows.filter(r => !pl(r));
    rows.filter(pl).forEach(r => { const b = r.branch || ''; by.set(b, (by.get(b) || 0) + (r.c || 0) - (r.d || 0)); });
    for (const [b, v0] of by) { const v = r2(v0); if (v) out.push(Object.assign({ t: 'acc', a: to, d: v < 0 ? -v : 0, c: v > 0 ? v : 0 }, b ? { branch: b } : {})); }
    return { rows: out, result: r2([...by.values()].reduce((s, x) => s + x, 0)) };
  }
  // the punches of a device's file in calls the server finishes in time (0369): about `max` punches a call, a person never cut in two (his night would be)
  function punchCalls(people, max = 1000) { const out = []; let n = 0; for (const p of people) { if (!out.length || n + p.at.length > max && n) { out.push([]); n = 0; } out[out.length - 1].push(p); n += p.at.length; } return out; }
  return { punchCalls, nidOk, ibanOk, person, dateOk, days, phone, phoneOk, mailOk, phoneKey, overlap, twice, opening, yearResult };
})();
if (typeof module !== 'undefined') module.exports = IMP66;
