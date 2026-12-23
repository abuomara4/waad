'use strict';
/* ===== 0342 pure functions (tested in app/tests/f6pure_test.js, no browser needed): a PDF/A-3b file of page pictures with a file
   inside it (the cleared ZATCA XML of an invoice), the sRGB colour profile it declares, and the HR reference definitions ===== */
const F6P = (() => {
  const enc = s => new TextEncoder().encode(s);

  // an ICC v2 display profile for sRGB (D50 primaries after Bradford adaptation, the sRGB tone curve in 256 steps): the colour of the
  // page pictures, declared once in the file's output intent as PDF/A asks (ISO 19005-3 §6.2.3)
  function iccSrgb() {
    const tags = [], s15 = v => Math.round(v * 65536);
    const xyz = (x, y, z) => { const b = new DataView(new ArrayBuffer(20)); b.setUint32(0, 0x58595A20); b.setInt32(8, s15(x)); b.setInt32(12, s15(y)); b.setInt32(16, s15(z)); return new Uint8Array(b.buffer); };
    const text = t => { const a = enc(t), b = new Uint8Array(8 + a.length + 1); b.set(enc('text')); b.set(a, 8); return b; };
    const desc = t => { const a = enc(t), b = new Uint8Array(12 + a.length + 1 + 4 + 4 + 2 + 1 + 67), v = new DataView(b.buffer); b.set(enc('desc')); v.setUint32(8, a.length + 1); b.set(a, 12); return b; };
    const curv = (() => { const n = 256, b = new Uint8Array(12 + n * 2), v = new DataView(b.buffer); b.set(enc('curv')); v.setUint32(8, n);
      for (let i = 0; i < n; i++) { const c = i / 255, l = c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4); v.setUint16(12 + i * 2, Math.round(l * 65535)); } return b; })();
    tags.push(['desc', desc('sRGB IEC61966-2.1 (Waad)')], ['cprt', text('No copyright, use freely')], ['wtpt', xyz(0.9642, 1, 0.8249)],
      ['rXYZ', xyz(0.4360747, 0.2225045, 0.0139322)], ['gXYZ', xyz(0.3850649, 0.7168786, 0.0971045)], ['bXYZ', xyz(0.1430804, 0.0606169, 0.7141733)],
      ['rTRC', curv], ['gTRC', curv], ['bTRC', curv]);
    const pad = n => (n + 3) & ~3, head = 128 + 4 + tags.length * 12; let off = pad(head); const at = new Map(), place = [];
    tags.forEach(([sig, d]) => { if (!at.has(d)) { at.set(d, off); place.push([off, d]); off = pad(off + d.length); } });
    const out = new Uint8Array(off), v = new DataView(out.buffer);
    v.setUint32(0, off); v.setUint32(8, 0x02100000); out.set(enc('mntrRGB XYZ '), 12);
    const now = new Date(Date.UTC(2026, 11, 23)); [now.getUTCFullYear(), now.getUTCMonth() + 1, now.getUTCDate(), 0, 0, 0].forEach((x, i) => v.setUint16(24 + i * 2, x));
    out.set(enc('acsp'), 36); v.setInt32(68, s15(0.9642)); v.setInt32(72, s15(1)); v.setInt32(76, s15(0.8249));
    v.setUint32(128, tags.length);
    tags.forEach(([sig, d], i) => { out.set(enc(sig), 132 + i * 12); v.setUint32(136 + i * 12, at.get(d)); v.setUint32(140 + i * 12, d.length); });
    place.forEach(([o, d]) => out.set(d, o));
    return out;
  }

  const ascii = s => String(s || '').replace(/[^\x20-\x7e]/g, '').replace(/[()\\]/g, '').trim();
  const xmlEsc = s => String(s == null ? '' : s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
  const pdfDate = d => 'D:' + d.toISOString().replace(/[-:T]/g, '').slice(0, 14) + 'Z';

  // pages: [{ w, h, data: Uint8Array JPEG }]; att: { name, data: Uint8Array, mime, desc, rel } (rel = Data | Source | Alternative)
  function pdfA3(pages, title, att, opts = {}) {
    const now = opts.now || new Date(), parts = [], offs = []; let len = 0;
    const put = p => { const u = typeof p === 'string' ? enc(p) : p; parts.push(u); len += u.length; };
    const obj = (id, body, stream) => { offs[id] = len; put(id + ' 0 obj\n' + body); if (stream) { put('stream\n'); put(stream); put('\nendstream'); } put('\nendobj\n'); };
    put('%PDF-1.7\n'); put(new Uint8Array([0x25, 0xE2, 0xE3, 0xCF, 0xD3, 0x0A]));   // a binary comment line (ISO 19005 §6.1.2)
    const n = pages.length, base = 3, kids = pages.map((_, i) => (base + i * 3) + ' 0 R').join(' ');
    const icc = base + n * 3, meta = icc + 1, ef = meta + 1, fs = ef + 1, last = att ? fs : meta;
    const fname = ascii(att && att.name) || 'invoice.xml', rel = ['Data', 'Source', 'Alternative', 'Supplement'].includes(att && att.rel) ? att.rel : 'Data';
    obj(1, `<< /Type /Catalog /Pages 2 0 R /Metadata ${meta} 0 R /Lang (${ascii(opts.lang) || 'ar'}) /OutputIntents [<< /Type /OutputIntent /S /GTS_PDFA1 /OutputConditionIdentifier (sRGB IEC61966-2.1) /Info (sRGB IEC61966-2.1) /DestOutputProfile ${icc} 0 R >>]`
      + (att ? ` /Names << /EmbeddedFiles << /Names [(${fname}) ${fs} 0 R] >> >> /AF [${fs} 0 R]` : '') + ' >>');
    obj(2, `<< /Type /Pages /Kids [${kids}] /Count ${n} >>`);
    pages.forEach((p, i) => { const pid = base + i * 3, cid = pid + 1, iid = pid + 2, cs = `q 595.28 0 0 841.89 0 0 cm /Im${i} Do Q`;
      obj(pid, `<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595.28 841.89] /Resources << /XObject << /Im${i} ${iid} 0 R >> >> /Contents ${cid} 0 R >>`);
      obj(cid, `<< /Length ${cs.length} >>\n`, enc(cs));
      obj(iid, `<< /Type /XObject /Subtype /Image /Width ${p.w} /Height ${p.h} /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length ${p.data.length} >>\n`, p.data); });
    const prof = iccSrgb(); obj(icc, `<< /N 3 /Length ${prof.length} >>\n`, prof);
    const iso = now.toISOString().replace(/\.\d+Z$/, 'Z');
    const xmp = enc(`<?xpacket begin="\uFEFF" id="W5M0MpCehiHzreSzNTczkc9d"?>
<x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
<rdf:Description rdf:about="" xmlns:pdfaid="http://www.aiim.org/pdfa/ns/id/" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:xmp="http://ns.adobe.com/xap/1.0/" xmlns:pdf="http://ns.adobe.com/pdf/1.3/">
<pdfaid:part>3</pdfaid:part><pdfaid:conformance>B</pdfaid:conformance>
<dc:format>application/pdf</dc:format><dc:title><rdf:Alt><rdf:li xml:lang="x-default">${xmlEsc(title || 'Waad')}</rdf:li></rdf:Alt></dc:title>
<xmp:CreateDate>${iso}</xmp:CreateDate><xmp:ModifyDate>${iso}</xmp:ModifyDate><xmp:MetadataDate>${iso}</xmp:MetadataDate><xmp:CreatorTool>Waad</xmp:CreatorTool><pdf:Producer>Waad</pdf:Producer>
</rdf:Description></rdf:RDF></x:xmpmeta>
<?xpacket end="w"?>`);
    obj(meta, `<< /Type /Metadata /Subtype /XML /Length ${xmp.length} >>\n`, xmp);
    if (att) {
      const mime = (att.mime || 'application/xml').replace('/', '#2F');
      obj(ef, `<< /Type /EmbeddedFile /Subtype /${mime} /Params << /Size ${att.data.length} /ModDate (${pdfDate(now)}) >> /Length ${att.data.length} >>\n`, att.data);
      obj(fs, `<< /Type /Filespec /F (${fname}) /UF (${fname}) /Desc (${ascii(att.desc) || fname}) /AFRelationship /${rel} /EF << /F ${ef} 0 R /UF ${ef} 0 R >> >>`);
    }
    const id = (opts.id || Array.from({ length: 16 }, () => Math.floor(Math.random() * 256)).map(b => b.toString(16).padStart(2, '0')).join('')).toUpperCase();
    const xref = len; let xr = 'xref\n0 ' + (last + 1) + '\n0000000000 65535 f \n';
    for (let i = 1; i <= last; i++) xr += String(offs[i]).padStart(10, '0') + ' 00000 n \n';
    put(xr + `trailer\n<< /Size ${last + 1} /Root 1 0 R /ID [<${id}> <${id}>] >>\nstartxref\n${xref}\n%%EOF\n`);
    const out = new Uint8Array(len); let o = 0; parts.forEach(u => { out.set(u, o); o += u.length; });
    return out;
  }

  // the HR reference (0342 hr_kpi_ref): the same turnover from the same inputs, for the screens that count on the device
  const turnover = (leavers, samples) => { const s = (samples || []).filter(x => x != null); if (!s.length) return 0; const avg = s.reduce((a, x) => a + x, 0) / s.length;
    return avg > 0 ? Math.round(leavers / avg * 1000) / 10 : 0; };
  // the sample days: the first day, each month end inside the period, the last day (ISO dates)
  function samples(from, to) {
    const out = new Set([from]); const d = new Date(from + 'T00:00:00Z');
    for (let i = 0; i < 40; i++) { const e = new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth() + 1 + i, 0)).toISOString().slice(0, 10); if (e > to) break; if (e >= from) out.add(e); }
    out.add(to); return [...out].sort();
  }
  return { iccSrgb, pdfA3, turnover, samples };
})();
if (typeof module !== 'undefined') module.exports = F6P;
