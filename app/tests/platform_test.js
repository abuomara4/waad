// Tests for app/src/platpure.js (0303: message templates, the PDF writer, the two Eid holidays from Umm al-Qura).
// Run: node app/tests/platform_test.js   (must end with "0 failed")
const PP = require('../src/platpure.js');
let pass = 0, fail = 0;
const ok = (c, name) => { if (c) pass++; else fail++; console.log((c ? 'PASS ' : 'FAIL ') + name); };

// ---- message templates ----
const v = { name: 'شركة الأمل', no: 'INV-0007', amount: '⃁ 1,150.00', due: '2026-12-31', link: '', company: 'وعد', title: 'فاتورة' };
ok(PP.msgFill('السادة {name}، {title} رقم {no} بمبلغ {amount} تستحق {due}.\n{link}\n{company}', v) === 'السادة شركة الأمل، فاتورة رقم INV-0007 بمبلغ ⃁ 1,150.00 تستحق 2026-12-31.\n\nوعد',
  'template: every known key filled; an empty link leaves one blank line, not three');
ok(PP.msgFill('Dear {name} {unknown}', v) === 'Dear شركة الأمل {unknown}', 'template: an unknown key is left as written');
ok(PP.msgFill('{remaining}', v) === '', 'template: a missing value becomes empty');

// ---- PDF writer: structure and byte offsets ----
(async () => {
  const jpg = new Uint8Array([0xFF, 0xD8, 0xFF, 0xD9]);   // the smallest JPEG markers: the writer only wraps the bytes
  const b = PP.pdfFromJpegs([{ w: 2, h: 3, data: jpg }, { w: 4, h: 5, data: jpg }], 'Statement (Q4)');
  const u = new Uint8Array(await b.arrayBuffer()), t = Buffer.from(u).toString('latin1');
  ok(t.startsWith('%PDF-1.4') && t.trimEnd().endsWith('%%EOF'), 'pdf: header and end marker');
  ok(/\/Count 2/.test(t) && (t.match(/\/Type \/Page /g) || []).length === 2, 'pdf: two pages for two pictures');
  ok(/\/Width 2 \/Height 3/.test(t) && /\/Width 4 \/Height 5/.test(t) && /\/Filter \/DCTDecode/.test(t), 'pdf: each picture keeps its size and is a JPEG');
  const mb = Buffer.from(await PP.pdfFromJpegs([{ w: 1588, h: 2246, data: jpg }, { w: 2246, h: 1588, data: jpg }, { w: 1240, h: 1754, data: jpg }]).arrayBuffer()).toString('latin1'), boxes = [...mb.matchAll(/MediaBox \[0 0 ([\d.]+) ([\d.]+)\]/g)].map(x => x[1] + 'x' + x[2]), cms = [...mb.matchAll(/q ([\d.]+) 0 0 ([\d.]+) 0 0 cm/g)].map(x => x[1] + 'x' + x[2]);
  ok(boxes.join() === '595.28x841.89,841.89x595.28,595.28x841.89' && cms.join() === boxes.join(), 'pdf: mixed pages: upright, landscape, upright, each picture fills its own page ' + boxes);
  ok(/\/Title \(Statement Q4\)/.test(t), 'pdf: the title loses brackets that would break the PDF string');
  // every offset in the cross-reference table points at «N 0 obj»
  const sx = +t.match(/startxref\n(\d+)/)[1], xr = t.slice(sx).split('\n').slice(3).filter(l => /^\d{10} 00000 n/.test(l)).map(l => +l.slice(0, 10));
  ok(t.slice(sx, sx + 4) === 'xref' && xr.length === 9 && xr.every((o, i) => t.slice(o).startsWith((i + 1) + ' 0 obj')), 'pdf: the cross-reference offsets are exact (9 objects)');

  // ---- Eid holidays from the Umm al-Qura calendar (Node carries the same calendar data as the browsers) ----
  const h = PP.hijri('2026-03-20');
  if (!h) { ok(true, 'eid: this Node build has no Umm al-Qura calendar (skipped)'); }
  else {
    // Umm al-Qura: 1 Ramadan 1447 = 2026-02-18 → 29 Ramadan = 2026-03-18 → Eid al-Fitr from 2026-03-19;
    // 9 Dhu al-Hijjah 1447 (Arafat) = 2026-05-26
    const e = PP.eidStarts(2026);
    ok(e.length === 2 && e[0].kind === 'fitr' && e[1].kind === 'adha', 'eid: one Eid al-Fitr and one Eid al-Adha start in 2026');
    ok(e[0].start === '2026-03-19' && e[0].hijri_year === 1447, 'eid: Eid al-Fitr 1447 starts the day after 29 Ramadan (2026-03-19)');
    ok(e[1].start === '2026-05-26' && e[1].hijri_year === 1447, 'eid: Eid al-Adha 1447 starts on the day of Arafat (2026-05-26)');
    ok(PP.addDay('2026-12-31', 1) === '2027-01-01' && PP.addDay('2024-02-28', 1) === '2024-02-29', 'eid: day arithmetic across a year end and a leap day');
  }
  console.log(`${pass} passed, ${fail} failed`); if (fail) process.exit(1);
})();
