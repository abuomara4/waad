'use strict';
/* ===== 0357: the plain logic of the free operations features, without the page (node tests: app/tests/ops57_test.js).
   scale*: a shop scale's barcode → item and weight, or the printed price kept to the halala (same rules as scale_parse / scale_doc in SQL);
   oee(): availability × performance × quality; csv()/xmlTree()/unList()/csvList(): reading a sanctions list file on this device. ===== */
const OP57 = (() => {
  const r3 = v => Math.round((Number(v) || 0) * 1000 + 1e-7) / 1000;
  /* ---- scale barcodes ---- */
  // EAN / GS1 check digit: weights 3 and 1 from the right
  const gs1 = s => { let t = 0; for (let i = 0; i < s.length; i++) t += +s[s.length - 1 - i] * (i % 2 ? 1 : 3); return (10 - t % 10) % 10; };
  const total = f => f.prefix.length + +f.code_len + +(f.gap || 0) + +f.value_len + (f.check_digit ? 1 : 0);
  // what a barcode says by one format: { plu, value } or null; a wrong check digit is no match
  const read = (code, f) => {
    code = String(code || '').trim(); const pl = f.prefix.length, cl = +f.code_len, g = +(f.gap || 0), vl = +f.value_len;
    if (!/^\d{6,24}$/.test(code) || code.length !== total(f) || !new RegExp('^' + f.prefix.replace(/x/g, '\\d')).test(code)) return null;
    if (f.check_digit && gs1(code.slice(0, -1)) !== +code.slice(-1)) return null;
    const plu = code.slice(pl, pl + cl).replace(/^0+/, ''), raw = +code.slice(pl + cl + g, pl + cl + g + vl);
    return plu && raw > 0 ? { plu, value: raw / 10 ** +f.decimals } : null;
  };
  const byFit = (a, b) => b.prefix.replace(/x/g, '').length - a.prefix.replace(/x/g, '').length || (a.prefix < b.prefix ? -1 : a.prefix > b.prefix ? 1 : 0) || (String(a.id) < String(b.id) ? -1 : 1);
  // the first format (the most exact prefix first) whose number is an item's PLU: { it, kind, value, vat_incl, f }
  const scaleParse = (code, formats, items) => {
    for (const f of (formats || []).filter(x => x.active !== false).sort(byFit)) { const r = read(code, f); if (!r) continue;
      const it = (items || []).find(i => i.plu && String(i.plu) === r.plu && i.active !== false); if (it) return { it, kind: f.kind, value: r.value, vat_incl: f.vat_incl !== false, f }; }
    return null;
  };
  // an example barcode of a format, for the settings screen
  const sample = (f, plu, value) => { const p = f.prefix.replace(/x/g, '0'), c = String(plu || 1).padStart(+f.code_len, '0').slice(-f.code_len) + '0'.repeat(+(f.gap || 0)) + String(Math.round(value * 10 ** +f.decimals)).padStart(+f.value_len, '0').slice(-f.value_len);
    return f.check_digit ? p + c + gs1(p + c) : p + c; };
  // net amount (halalas) and the item's price before VAT → a quantity of 3 decimals and a price of 4 whose product is exactly the net amount
  const amt = (q, p) => Math.round(q * p / 1e5);   // milli-units × 1/10000 riyal → halalas
  const scaleFit = (net, price) => {
    const N = Math.round(net * 100), P = Math.round(price * 1e4); if (!(P > 0) || !(N > 0)) return null;
    const q0 = Math.max(Math.round(N * 1e5 / P), 1);
    for (let k = 0; k <= 200; k++) for (const sg of [1, -1]) { const q = q0 + sg * k; if (q <= 0) continue;
      if (amt(q, P) === N) return { qty: q / 1000, price: P / 1e4 };
      const p = Math.round(N * 1e5 / q); if (amt(q, p) === N) return { qty: q / 1000, price: p / 1e4 }; }
    return null;
  };
  // the price labels of one bill: [{ value, rate, incl }] → [{ net, vat, total }]. The VAT inside the printed prices of one rate is rounded once,
  // cumulatively, so every line keeps its printed total and the bill's VAT is never more than a halala from net × rate
  const labels = ls => { const cum = {}; const rd = (n, d) => Math.floor((2 * n + d) / (2 * d));
    return ls.map(l => { const G = Math.round(l.value * 100), r = +l.rate || 0;
      if (!l.incl || !r) return { net: G / 100, vat: r ? rd(G * r, 100) / 100 : 0, total: (G + (r ? rd(G * r, 100) : 0)) / 100, own: !l.incl };
      const c0 = cum[r] || 0, c1 = c0 + G * r; cum[r] = c1; const v = rd(c1, 100 + r) - rd(c0, 100 + r); return { net: (G - v) / 100, vat: v / 100, total: G / 100, own: false }; }); };
  /* ---- OEE ---- */
  // x: { planned, pstop, ustop (minutes), ideal (seconds a unit), produced, rejected }
  const oee = x => { const n = v => Number(v) || 0, ppt = n(x.planned) - n(x.pstop), run = ppt - n(x.ustop), ia = n(x.ideal) * n(x.produced) / 60, ig = n(x.ideal) * (n(x.produced) - n(x.rejected)) / 60;
    const pc = (a, b) => b > 0 ? Math.round(1000 * a / b + 1e-9) / 10 : null; return { ppt, run, a: pc(run, ppt), p: pc(ia, run), q: pc(ig, ia), oee: pc(run > 0 ? ig : 0, ppt) }; };
  /* ---- sanctions list files ---- */
  const csv = text => { text = String(text || '').replace(/^\uFEFF/, ''); const l1 = text.slice(0, (text + '\n').indexOf('\n')).replace(/"[^"]*"/g, ''), cnt = c => l1.split(c).length, d = ['\t', ';', ','].sort((a, b) => cnt(b) - cnt(a))[0];
    const rows = []; let row = [], v = '', q = false;
    for (let i = 0; i < text.length; i++) { const c = text[i];
      if (q) { if (c === '"') { if (text[i + 1] === '"') { v += '"'; i++; } else q = false; } else v += c; }
      else if (c === '"' && !v.trim()) { q = true; v = ''; } else if (c === d) { row.push(v.trim()); v = ''; } else if (c === '\n' || c === '\r') { if (c === '\r' && text[i + 1] === '\n') i++; row.push(v.trim()); v = ''; if (row.some(Boolean)) rows.push(row); row = []; } else v += c; }
    row.push(v.trim()); if (row.some(Boolean)) rows.push(row); return rows; };
  const ent = s => s.replace(/&(#x[0-9a-f]+|#\d+|amp|lt|gt|quot|apos);/gi, (m, e) => { e = e.toLowerCase(); if (e[0] !== '#') return { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'" }[e]; const n = e[1] === 'x' ? parseInt(e.slice(2), 16) : +e.slice(1); return n > 0 && n < 0x110000 ? String.fromCodePoint(n) : ''; });
  // a small XML reader: elements, attributes and text; a DOCTYPE is refused (no outside entities), a broken file throws
  const xmlTree = text => { text = String(text || '').replace(/^\uFEFF/, ''); if (/<!DOCTYPE|<!ENTITY/i.test(text)) throw new Error('doctype');
    const root = { n: '', a: {}, c: [], t: '' }, st = [root], re = /<!--[\s\S]*?-->|<!\[CDATA\[([\s\S]*?)\]\]>|<\?[\s\S]*?\?>|<\/([^\s>]+)\s*>|<([^\s/>]+)((?:\s+[^\s=>]+\s*=\s*(?:"[^"]*"|'[^']*'))*)\s*(\/?)>|([^<]+)/g; let m, at = 0;
    while ((m = re.exec(text))) { if (m.index !== at) throw new Error('xml'); at = re.lastIndex; const top = st[st.length - 1];
      if (m[1] != null) top.t += m[1]; else if (m[2]) { if (top.n !== m[2]) throw new Error('xml'); st.pop(); }
      else if (m[3]) { const e = { n: m[3], a: {}, c: [], t: '' }; (m[4] || '').replace(/([^\s=]+)\s*=\s*(?:"([^"]*)"|'([^']*)')/g, (x, k, a, b) => { e.a[k] = ent(a != null ? a : b); return ''; }); top.c.push(e); if (!m[5]) st.push(e); }
      else if (m[6]) top.t += ent(m[6]); }
    if (at !== text.length || st.length !== 1 || !root.c.length) throw new Error('xml'); return root.c[0]; };
  const kids = (e, n) => e.c.filter(x => x.n === n), txt = e => e ? e.t.replace(/\s+/g, ' ').trim() : '', one = (e, n) => txt(kids(e, n)[0]), uniq = a => [...new Set(a.filter(Boolean))];
  const yearsOf = s => uniq((String(s || '').match(/(?:^|\D)((?:18|19|20)\d\d)(?!\d)/g) || []).map(x => +x.replace(/\D/g, '')));
  // the UN Security Council consolidated list (its official XML): { date, rows }
  const unList = root => { if (root.n !== 'CONSOLIDATED_LIST') return null;
    const names = e => ['FIRST_NAME', 'SECOND_NAME', 'THIRD_NAME', 'FOURTH_NAME'].map(k => one(e, k)).filter(Boolean).join(' '), vals = (e, k) => kids(e, k).flatMap(x => kids(x, 'VALUE').map(txt)).filter(Boolean);
    const row = (e, person) => { const al = kids(e, person ? 'INDIVIDUAL_ALIAS' : 'ENTITY_ALIAS').map(a => one(a, 'ALIAS_NAME')), dob = person ? kids(e, 'INDIVIDUAL_DATE_OF_BIRTH').map(b => { const f = one(b, 'FROM_YEAR'), t = one(b, 'TO_YEAR'); return { s: one(b, 'DATE').slice(0, 10) || one(b, 'YEAR') || (f || t ? f + '-' + t : ''), f: +f, t: +t }; }) : [];
      const ys = dob.flatMap(b => b.f && b.t && b.t >= b.f && b.t - b.f <= 30 ? Array.from({ length: b.t - b.f + 1 }, (_, i) => b.f + i) : yearsOf(b.s));
      const ctry = uniq([...vals(e, 'NATIONALITY'), ...kids(e, person ? 'INDIVIDUAL_ADDRESS' : 'ENTITY_ADDRESS').map(a => one(a, 'COUNTRY'))]);
      return { ref: one(e, 'REFERENCE_NUMBER'), type: person ? 'person' : 'entity', name: names(e), names: uniq([one(e, 'NAME_ORIGINAL_SCRIPT'), ...al]), birth: uniq(dob.map(b => b.s)).join('، '), years: uniq(ys), countries: ctry.join('، '), note: uniq([one(e, 'UN_LIST_TYPE'), one(e, 'COMMENTS1').slice(0, 400)]).join(' · ') }; };
    return { date: (root.a.dateGenerated || '').slice(0, 10), rows: [...kids(root, 'INDIVIDUALS').flatMap(g => kids(g, 'INDIVIDUAL').map(e => row(e, true))), ...kids(root, 'ENTITIES').flatMap(g => kids(g, 'ENTITY').map(e => row(e, false)))].filter(r => r.name) }; };
  // a CSV list: the header names the columns, in Arabic or English
  const COLS = { name: /^(name|full ?name|primary ?name|\u0627\u0644\u0627\u0633\u0645|\u0627\u0644\u0627\u0633\u0645 \u0627\u0644\u0643\u0627\u0645\u0644|\u0627\u0633\u0645)$/i, names: /^(alias(es)?|aka|also known as|other names?|\u0627\u0644\u0623\u0633\u0645\u0627\u0621 \u0627\u0644\u0623\u062e\u0631\u0649|\u0623\u0633\u0645\u0627\u0621 \u0623\u062e\u0631\u0649|\u0627\u0644\u0627\u0633\u0645 \u0627\u0644\u0645\u0633\u062a\u0639\u0627\u0631|\u0627\u0644\u0623\u0633\u0645\u0627\u0621 \u0627\u0644\u0628\u062f\u064a\u0644\u0629)$/i, type: /^(type|kind|\u0627\u0644\u0646\u0648\u0639)$/i, birth: /^(birth|dob|date of birth|birth ?date|year of birth|\u062a\u0627\u0631\u064a\u062e \u0627\u0644\u0645\u064a\u0644\u0627\u062f|\u0627\u0644\u0645\u064a\u0644\u0627\u062f|\u0633\u0646\u0629 \u0627\u0644\u0645\u064a\u0644\u0627\u062f)$/i,
    countries: /^(country|countries|nationality|\u0627\u0644\u062f\u0648\u0644\u0629|\u0627\u0644\u062c\u0646\u0633\u064a\u0629|\u0627\u0644\u0628\u0644\u062f)$/i, ref: /^(ref|reference|reference (no|number)|id|number|\u0627\u0644\u0631\u0642\u0645|\u0627\u0644\u0645\u0631\u062c\u0639|\u0627\u0644\u0631\u0642\u0645 \u0627\u0644\u0645\u0631\u062c\u0639\u064a)$/i, note: /^(note|notes|remarks|comments|program|\u0645\u0644\u0627\u062d\u0638\u0627\u062a|\u0627\u0644\u0628\u064a\u0627\u0646|\u0627\u0644\u0633\u0628\u0628)$/i };
  const csvList = rows => { const h = (rows[0] || []).map(x => String(x).trim()), ix = {}; Object.entries(COLS).forEach(([k, re]) => { const i = h.findIndex(x => re.test(x)); if (i >= 0) ix[k] = i; });
    if (ix.name == null) return null; const g = (r, k) => ix[k] == null ? '' : String(r[ix[k]] || '').trim();
    return { date: '', rows: rows.slice(1).filter(r => g(r, 'name')).map(r => ({ ref: g(r, 'ref'), type: /entity|company|organi[sz]ation|vessel|\u0643\u064a\u0627\u0646|\u0645\u0646\u0634\u0623\u0629|\u0634\u0631\u0643\u0629|\u062c\u0647\u0629/i.test(g(r, 'type')) ? 'entity' : 'person', name: g(r, 'name'), names: uniq(g(r, 'names').split(/[;؛|\n]/).map(x => x.trim())), birth: g(r, 'birth'), years: yearsOf(g(r, 'birth')), countries: g(r, 'countries'), note: g(r, 'note') })) }; };
  return { r3, gs1, total, read, scaleParse, sample, scaleFit, labels, oee, csv, xmlTree, unList, csvList, yearsOf };
})();
if (typeof module !== 'undefined') module.exports = OP57;
