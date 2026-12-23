// Tests for app/src/f6pure.js (0342: the PDF/A-3 file with the cleared XML inside, its colour profile, the HR reference).
// Run: node app/tests/f6pure_test.js  (must say 0 failed)
'use strict';
const F = require('../src/f6pure.js');
let pass = 0, fail = 0;
const ok = (c, m) => { if (c) pass++; else { fail++; console.log('FAIL', m); } };
const txt = u => Buffer.from(u).toString('latin1');

// ---- the colour profile: a well-formed ICC v2 RGB display profile
const icc = F.iccSrgb(), dv = new DataView(icc.buffer);
ok(dv.getUint32(0) === icc.length, 'ICC: the size in the header is the size of the profile');
ok(txt(icc.slice(36, 40)) === 'acsp' && txt(icc.slice(12, 24)) === 'mntrRGB XYZ ', 'ICC: signature, display class, RGB data, XYZ connection space');
ok(dv.getUint32(8) === 0x02100000, 'ICC: version 2.1');
const nt = dv.getUint32(128), sigs = [];
for (let i = 0; i < nt; i++) { const sig = txt(icc.slice(132 + i * 12, 136 + i * 12)), off = dv.getUint32(136 + i * 12), sz = dv.getUint32(140 + i * 12);
  sigs.push(sig); ok(off % 4 === 0 && off + sz <= icc.length, 'ICC: tag ' + sig + ' aligned and inside the profile'); }
['desc', 'cprt', 'wtpt', 'rXYZ', 'gXYZ', 'bXYZ', 'rTRC', 'gTRC', 'bTRC'].forEach(s => ok(sigs.includes(s), 'ICC: required tag ' + s));
const red = sigs.indexOf('rXYZ'), ro = dv.getUint32(136 + red * 12);
ok(Math.abs(dv.getInt32(ro + 8) / 65536 - 0.4360747) < 1e-4, 'ICC: the red primary is sRGB adapted to D50');
const tr_ = dv.getUint32(136 + sigs.indexOf('rTRC') * 12);
ok(dv.getUint32(tr_ + 8) === 256 && dv.getUint16(tr_ + 12) === 0 && dv.getUint16(tr_ + 12 + 255 * 2) === 65535 && Math.abs(dv.getUint16(tr_ + 12 + 128 * 2) / 65535 - 0.2158605) < 1e-3, 'ICC: the sRGB tone curve (mid grey 128 → 0.216)');

// ---- the PDF/A-3 file
const jpeg = new Uint8Array([0xFF, 0xD8, 0xFF, 0xD9]), xml = new TextEncoder().encode('<Invoice>فاتورة</Invoice>');
const pdf = F.pdfA3([{ w: 10, h: 14, data: jpeg }, { w: 10, h: 14, data: jpeg }], 'فاتورة INV-1', { name: 'INV-1.xml', data: xml, mime: 'application/xml', desc: 'ZATCA cleared XML', rel: 'Data' },
  { now: new Date('2026-12-23T08:00:00Z'), id: '00112233445566778899aabbccddeeff' }), s = txt(pdf);
ok(s.startsWith('%PDF-1.7\n%') && pdf[10] > 127, 'PDF/A: version header and the binary comment line');
ok(s.includes('<pdfaid:part>3</pdfaid:part><pdfaid:conformance>B</pdfaid:conformance>'), 'PDF/A: identified as PDF/A-3b in the XMP metadata');
ok(/\/OutputIntents \[<< \/Type \/OutputIntent \/S \/GTS_PDFA1 [^\]]*\/DestOutputProfile \d+ 0 R/.test(s), 'PDF/A: output intent with the colour profile');
ok(/\/Type \/EmbeddedFile \/Subtype \/application#2Fxml \/Params << \/Size 31 \/ModDate \(D:20261223080000Z\) >>/.test(s), 'PDF/A-3: the XML embedded with its type, size and date');
ok(/\/Type \/Filespec \/F \(INV-1\.xml\) \/UF \(INV-1\.xml\) [^>]*\/AFRelationship \/Data/.test(s) && /\/AF \[\d+ 0 R\]/.test(s), 'PDF/A-3: the file is associated with the document (AF, AFRelationship)');
ok(s.includes('/EmbeddedFiles << /Names [(INV-1.xml)'), 'PDF/A-3: listed in the attachments (readers show it)');
ok(s.includes(Buffer.from(xml).toString('latin1')), 'PDF/A-3: the XML bytes unchanged inside');
ok(s.includes('/ID [<00112233445566778899AABBCCDDEEFF> <00112233445566778899AABBCCDDEEFF>]') && !s.includes('/Encrypt') && !/trailer[^]*\/Info /.test(s), 'PDF/A: file identifier, no encryption, no Info dictionary to disagree with the XMP');
// every cross-reference entry points at its own object
const sx = +s.match(/startxref\n(\d+)/)[1], xr = s.slice(sx).split('\n'), cnt = +xr[1].split(' ')[1];
let good = xr[0] === 'xref';
for (let i = 1; i < cnt; i++) { const off = +xr[2 + i].slice(0, 10); good = good && s.slice(off, off + String(i).length + 6) === i + ' 0 obj'; }
ok(good && cnt === 13, 'PDF: every cross-reference offset is exact (' + cnt + ' entries)');
// every stream length is exact
const re = /\/Length (\d+)[^]*?stream\n/g; let m, lens = true;
while ((m = re.exec(s))) { const st = m.index + m[0].length; lens = lens && s.slice(st + +m[1], st + +m[1] + 10) === '\nendstream'; }
ok(lens, 'PDF: every stream ends exactly at its length');
ok(!txt(F.pdfA3([{ w: 1, h: 1, data: jpeg }], 'x', null)).includes('/EmbeddedFiles'), 'PDF/A: without a file there is no attachment');

// ---- the HR reference: same inputs, same figure as hr_kpi_ref
const sm = F.samples('2025-01-01', '2025-12-31');
ok(sm.length === 13 && sm[0] === '2025-01-01' && sm[1] === '2025-01-31' && sm[12] === '2025-12-31', 'HR reference: the first day, each month end, the last day (13 samples a year)');
ok(F.samples('2025-01-15', '2025-03-10').join() === '2025-01-15,2025-01-31,2025-02-28,2025-03-10', 'HR reference: a period that starts and ends mid-month');
ok(F.turnover(1, Array(13).fill(3)) === 33.3, 'HR reference: one leaver over an average of three = 33.3%');
ok(F.turnover(2, [0, 0]) === 0 && F.turnover(0, []) === 0, 'HR reference: no staff, no turnover (never a division by zero)');

console.log(`${pass} passed, ${fail} failed`);
if (fail) process.exit(1);
