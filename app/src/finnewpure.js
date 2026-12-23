'use strict';
/* ===== 0320: bank statements in the banks' own formats (pure, tested by app/tests/finnew_test.js) =====
   SWIFT MT940 (customer statement: :25: account, :60F: opening, :61: each line, :86: its details, :62F: closing) and
   ISO 20022 CAMT.053 (BkToCstmrStmt/Stmt: Acct, Bal OPBD/CLBD, each Ntry with Amt, CdtDbtInd, BookgDt, refs and remittance text).
   Both give the rows bank_lines_import takes: {day, desc, ref, amount (+ money in, − money out), seq} and a check that
   opening + lines = closing. */
const BSF = {
  num(s) { return +String(s || '').trim().replace(',', '.') || 0; },
  // MT940 :61: value date YYMMDD, optional entry date MMDD, mark C / D / RC / RD, optional funds code, amount with a comma, the rest
  mt940(text) {
    const src = String(text || '').replace(/\r/g, ''), out = { format: 'MT940', account: '', currency: '', opening: null, closing: null, rows: [] };
    if (!/:20:/.test(src) || !/:61:/.test(src)) throw new Error('not-mt940');
    const tags = []; let cur = null;
    src.split('\n').forEach(line => {
      const m = /^:(\d{2}[A-Z]?):(.*)$/.exec(line);
      if (m) { cur = { tag: m[1], val: m[2] }; tags.push(cur); }
      else if (cur && line.trim() && !/^-\}?$/.test(line.trim())) cur.val += '\n' + line;
    });
    const bal = v => { const m = /^([CD])(\d{6})([A-Z]{3})([\d,]+)/.exec(v.trim()); if (!m) return null; out.currency = out.currency || m[3]; return (m[1] === 'D' ? -1 : 1) * BSF.num(m[4]); };
    let last = null;
    tags.forEach(t => {
      if (t.tag === '25') out.account = t.val.trim();
      else if (t.tag === '60F' || t.tag === '60M') { if (out.opening == null) out.opening = bal(t.val); }
      else if (t.tag === '62F' || t.tag === '62M') out.closing = bal(t.val);
      else if (t.tag === '61') {
        const v = t.val.split('\n')[0], m = /^(\d{2})(\d{2})(\d{2})(\d{4})?(R?[CD])([A-Z])?([\d,]+)(.*)$/.exec(v.trim());
        if (!m) return;
        const yy = +m[1], day = `${yy < 80 ? 2000 + yy : 1900 + yy}-${m[2]}-${m[3]}`, sign = m[5] === 'C' || m[5] === 'RD' ? 1 : -1;
        const rest = m[8] || '', rm = /^[A-Z]\w{3}(.*?)(?:\/\/(.*))?$/.exec(rest);
        last = { day, amount: Math.round(sign * BSF.num(m[7]) * 100) / 100, ref: ((rm ? rm[1] : rest) || '').replace(/^NONREF$/, '').trim().slice(0, 80),
          desc: ((rm && rm[2]) || '').trim(), seq: out.rows.length };
        const extra = t.val.split('\n').slice(1).join(' ').trim(); if (extra) last.desc = (last.desc + ' ' + extra).trim();
        out.rows.push(last);
      } else if (t.tag === '86' && last) {
        const d = t.val.replace(/\n/g, '').replace(/\?\d{2}/g, ' ').replace(/\s+/g, ' ').trim();
        last.desc = (d + (last.desc ? ' · ' + last.desc : '')).slice(0, 300); last = null;
      }
    });
    out.rows.forEach(r => { r.desc = (r.desc || '').slice(0, 300); });
    return out;
  },
  // CAMT.053: namespace prefixes ignored; one or more statements, every entry booked (Sts BOOK or missing)
  camt053(text) {
    const src = String(text || ''), out = { format: 'CAMT.053', account: '', currency: '', opening: null, closing: null, rows: [] };
    if (!/BkToCstmrStmt/.test(src)) throw new Error('not-camt');
    const strip = s => s.replace(/<(\/?)[\w.-]+:/g, '<$1');
    const x = strip(src), all = (s, t) => { const re = new RegExp(`<${t}(?:\\s[^>]*)?>([\\s\\S]*?)</${t}>`, 'g'), r = []; let m; while ((m = re.exec(s))) r.push(m[1]); return r; };
    const one = (s, t) => all(s, t)[0];
    const txt = s => s == null ? '' : s.replace(/<[^>]+>/g, ' ').replace(/&amp;/g, '&').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/\s+/g, ' ').trim();
    const amtOf = s => { const m = /<Amt(?:\s+Ccy="([A-Z]{3})")?[^>]*>([\d.]+)<\/Amt>/.exec(s); if (m && m[1]) out.currency = out.currency || m[1]; return m ? +m[2] : 0; };
    all(x, 'Stmt').forEach(st => {
      const acct = one(st, 'Acct') || ''; out.account = out.account || txt(one(acct, 'IBAN') || one(acct, 'Id') || '');
      all(st, 'Bal').forEach(b => { const cd = txt(one(b, 'Cd')), v = amtOf(b) * (txt(one(b, 'CdtDbtInd')) === 'DBIT' ? -1 : 1);
        if (cd === 'OPBD' || cd === 'PRCD') { if (out.opening == null) out.opening = v; } else if (cd === 'CLBD') out.closing = v; });
      all(st, 'Ntry').forEach(n => {
        const sts = txt(one(n, 'Sts')); if (sts && !/BOOK/.test(sts)) return;
        const amt = amtOf(n) * (txt(one(n, 'CdtDbtInd')) === 'DBIT' ? -1 : 1), bd = one(n, 'BookgDt') || one(n, 'ValDt') || '';
        const dm = /(\d{4}-\d{2}-\d{2})/.exec(bd); if (!dm || !amt) return;
        const refs = one(n, 'Refs') || '', ref = txt(one(n, 'AcctSvcrRef')) || txt(one(refs, 'EndToEndId')) || txt(one(n, 'NtryRef')) || '';
        const desc = [txt(one(n, 'AddtlNtryInf')), all(n, 'Ustrd').map(txt).join(' '), txt(one(one(n, 'RltdPties') || '', 'Nm'))].filter(Boolean).join(' · ');
        out.rows.push({ day: dm[1], amount: Math.round(amt * 100) / 100, ref: ref.replace(/^NOTPROVIDED$/, '').slice(0, 80), desc: desc.slice(0, 300), seq: out.rows.length });
      });
    });
    return out;
  },
  // which format a file is in (by its content, not its name); null = a spreadsheet for the column reader
  detect(text) { const s = String(text || '').slice(0, 4000); return /BkToCstmrStmt|camt\.053/.test(s) ? 'camt' : /:20:[\s\S]*:(25|60F|61):/.test(s) ? 'mt940' : null; },
  parse(text) { const f = BSF.detect(text); if (!f) throw new Error('unknown-format'); const r = f === 'camt' ? BSF.camt053(text) : BSF.mt940(text);
    const sum = r.rows.reduce((a, x) => a + x.amount, 0);
    r.balanced = r.opening == null || r.closing == null ? null : Math.abs(r.opening + sum - r.closing) < 0.005; return r; }
};
