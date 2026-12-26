'use strict';
/* ===== 0303 pure functions (tested in app/tests/platform_test.js, no browser needed): message templates, the PDF writer,
   Umm al-Qura dates for the two Eid holidays ===== */
const PP = (() => {
  // {name} {no} {amount} {due} {link} {company} {title} {remaining} filled; anything else is left as written; empty lines squeezed
  const msgFill = (tpl, v) => String(tpl || '').replace(/\{(name|no|amount|due|link|company|title|remaining)\}/g, (m, k) => v[k] == null || v[k] === '' ? '' : String(v[k]))
    .replace(/[ \t]+\n/g, '\n').replace(/\n{3,}/g, '\n\n').trim();

  // JPEG pages → one PDF file (A4, one full-page picture per page; a page wider than tall is a landscape page). pages: [{ w, h, data: Uint8Array (JPEG) }]
  // the page a picture belongs to: A4 upright or turned round; a picture of another shape keeps its own height, so nothing is squeezed
  const pageBox = p => { const land = p.w > p.h, W = land ? 841.89 : 595.28, a4 = land ? 595.28 : 841.89, h = W * p.h / p.w; return [W, Math.abs(h - a4) < 2 ? a4 : Math.round(h * 100) / 100]; };
  function pdfFromJpegs(pages, title) {
    const enc = new TextEncoder(), parts = [], offs = []; let len = 0;
    const put = p => { const u = typeof p === 'string' ? enc.encode(p) : p; parts.push(u); len += u.length; };
    const obj = (id, body, stream) => { offs[id] = len; put(id + ' 0 obj\n' + body); if (stream) { put('stream\n'); put(stream); put('\nendstream'); } put('\nendobj\n'); };
    put('%PDF-1.4\n');
    const n = pages.length, kids = pages.map((_, i) => (3 + i * 3) + ' 0 R').join(' ');
    obj(1, '<< /Type /Catalog /Pages 2 0 R >>');
    obj(2, `<< /Type /Pages /Kids [${kids}] /Count ${n} >>`);
    pages.forEach((p, i) => { const pid = 3 + i * 3, cid = pid + 1, iid = pid + 2, [W, H] = pageBox(p), cs = `q ${W} 0 0 ${H} 0 0 cm /Im${i} Do Q`;
      obj(pid, `<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${W} ${H}] /Resources << /XObject << /Im${i} ${iid} 0 R >> >> /Contents ${cid} 0 R >>`);
      obj(cid, `<< /Length ${cs.length} >>\n`, enc.encode(cs));
      obj(iid, `<< /Type /XObject /Subtype /Image /Width ${p.w} /Height ${p.h} /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length ${p.data.length} >>\n`, p.data); });
    const info = 3 + n * 3, t = String(title || 'Waad').replace(/[^\x20-\x7e]/g, '').replace(/[()\\]/g, '').trim() || 'Waad';
    obj(info, `<< /Title (${t}) /Producer (Waad) >>`);
    const xref = len; let xr = 'xref\n0 ' + (info + 1) + '\n0000000000 65535 f \n';
    for (let i = 1; i <= info; i++) xr += String(offs[i]).padStart(10, '0') + ' 00000 n \n';
    put(xr + `trailer\n<< /Size ${info + 1} /Root 1 0 R /Info ${info} 0 R >>\nstartxref\n${xref}\n%%EOF`);
    return new Blob(parts, { type: 'application/pdf' });
  }

  // the Umm al-Qura (Hijri) date of a Gregorian day, from the calendar the browser carries: { y, m, d }
  const UMQ = (() => { try { return new Intl.DateTimeFormat('en-u-ca-islamic-umalqura-nu-latn', { timeZone: 'UTC', year: 'numeric', month: 'numeric', day: 'numeric' }); } catch (e) { return null; } })();
  function hijri(iso) {
    if (!UMQ) return null; const p = {}; UMQ.formatToParts(new Date(iso + 'T12:00:00Z')).forEach(x => { p[x.type] = x.value; });
    const y = parseInt(String(p.year || '').replace(/\D/g, ''), 10), m = parseInt(p.month, 10), d = parseInt(p.day, 10);
    return y && m && d ? { y, m, d } : null;
  }
  const addDay = (iso, n) => new Date(Date.parse(iso + 'T12:00:00Z') + n * 864e5).toISOString().slice(0, 10);
  // the first days of the two Eid holidays in a Gregorian year, as the implementing regulations put them (art. 24, quoted in the
  // holidays screen): Eid al-Fitr from the day after 29 Ramadan, Eid al-Adha from the day of Arafat (9 Dhu al-Hijjah). Umm al-Qura
  // is a computed calendar: the official announcement (moon sighting) may differ by a day, so the dates are offered, never forced.
  function eidStarts(gYear) {
    const out = []; let day = gYear + '-01-01';
    for (let i = 0; i < 366 && day.slice(0, 4) === String(gYear); i++, day = addDay(day, 1)) {
      const h = hijri(day); if (!h) return [];
      if (h.m === 9 && h.d === 29) out.push({ kind: 'fitr', start: addDay(day, 1), hijri_year: h.y });
      if (h.m === 12 && h.d === 9) out.push({ kind: 'adha', start: day, hijri_year: h.y });
    }
    return out;
  }
  return { msgFill, pageBox, pdfFromJpegs, hijri, eidStarts, addDay };
})();
const msgFill = PP.msgFill;
if (typeof module !== 'undefined') module.exports = PP;
