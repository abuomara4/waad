'use strict';
/* ===== 0336: pure helpers (no screen, no database) — tested in app/tests/admr_test.js =====
   achieve / state: a KPI's achievement against its target (board packs); pivot: the custom report builder's cross table; fleetTotals; pptxParts: a PowerPoint file (.pptx, Office Open XML) from simple
   slides; odtContent: an OpenDocument text (.odt) body from headings, paragraphs and tables. Labels come from the caller. */
const ADMR = (() => {
  const n0 = v => { const x = +v; return isFinite(x) ? x : 0; };
  const r2 = v => Math.round(n0(v) * 100) / 100;
  // achievement of one KPI in %: «above» = value ÷ target, «below» = target ÷ value; capped at 150; null without a value
  function achieve(k) {
    if (k == null || k.value == null || k.value === '' || !isFinite(+k.value)) return null;
    const v = +k.value, t = n0(k.target);
    let p;
    if (k.direction === 'below') p = v <= 0 ? 100 : t <= 0 ? 0 : t / v * 100;
    else p = t === 0 ? (v >= 0 ? 100 : 0) : t < 0 ? (v >= t ? 100 : 0) : v / t * 100;
    return Math.max(0, Math.min(150, r2(p)));
  }
  function state(k) {
    const p = achieve(k); if (p == null) return 'none';
    if (p >= 100) return 'met';
    if (k.warn != null && k.warn !== '' && isFinite(+k.warn)) { const v = +k.value, w = +k.warn; if (k.direction === 'below' ? v <= w : v >= w) return 'near'; }
    return p >= 90 ? 'near' : 'miss';
  }
  // cross table: one line per value of rowKey, one column per value of colKey; cells = sum of valKey (or the count)
  function pivot(rows, rowKey, colKey, valKey, label, maxCols) {
    const lab = label || ((k, v) => v == null ? '' : String(v)), cols = [], seen = new Map(), out = new Map();
    (rows || []).forEach(r => { const c = lab(colKey, r[colKey]) || '—'; if (!seen.has(c)) { seen.set(c, 0); cols.push(c); } seen.set(c, seen.get(c) + n0(valKey ? r[valKey] : 1)); });
    cols.sort((a, b) => seen.get(b) - seen.get(a));
    const lim = maxCols || 12, keep = new Set(cols.slice(0, lim)), other = cols.length > lim;
    const colsOut = cols.slice(0, lim).concat(other ? ['…'] : []);
    (rows || []).forEach(r => { const k = lab(rowKey, r[rowKey]) || '—', c0 = lab(colKey, r[colKey]) || '—', c = keep.has(c0) ? c0 : '…', v = n0(valKey ? r[valKey] : 1);
      if (!out.has(k)) out.set(k, { key: k, cells: {}, total: 0 }); const o = out.get(k); o.cells[c] = r2(n0(o.cells[c]) + v); o.total = r2(o.total + v); });
    const list = [...out.values()].sort((a, b) => b.total - a.total), colTotals = {};
    colsOut.forEach(c => colTotals[c] = r2(list.reduce((a, o) => a + n0(o.cells[c]), 0)));
    return { cols: colsOut, rows: list, colTotals, grand: r2(list.reduce((a, o) => a + o.total, 0)) };
  }
  function fleetTotals(rows) {
    const t = { km: 0, fuel: 0, maint: 0, other: 0, total: 0, liters: 0 };
    (rows || []).forEach(r => Object.keys(t).forEach(k => t[k] = r2(t[k] + n0(r[k]))));
    t.per_km = t.km > 0 ? Math.round(t.total / t.km * 1000) / 1000 : null; t.l100 = t.km > 0 && t.liters > 0 ? r2(t.liters * 100 / t.km) : null;
    return t;
  }

  /* ---------- PowerPoint (.pptx): one title slide and content slides; 16:9; right to left when rtl ---------- */
  const X = s => String(s == null ? '' : s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c])).replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u2060]/g, '');
  const NS = 'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"';
  const HEAD = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';
  const W = 12192000, H = 6858000, EMU = 914400;
  function pptxParts(slides, opt) {
    const o = Object.assign({ rtl: true, title: 'Waad', color: '142039', accent: 'C9B27B', font: 'Arial' }, opt || {});
    const al = o.rtl ? 'r' : 'l', rtl = o.rtl ? ' rtl="1"' : '';
    const run = (t, sz, b, col) => `<a:r><a:rPr lang="${o.rtl ? 'ar-SA' : 'en-US'}" sz="${sz}"${b ? ' b="1"' : ''} dirty="0"><a:solidFill><a:srgbClr val="${col || '1F2937'}"/></a:solidFill><a:latin typeface="${X(o.font)}"/><a:cs typeface="${X(o.font)}"/></a:rPr><a:t>${X(t)}</a:t></a:r>`;
    const para = (t, sz, b, col, algn) => `<a:p><a:pPr algn="${algn || al}"${rtl}/>${run(t, sz, b, col)}</a:p>`;
    let sid = 2;
    const box = (name, x, y, w, h, paras, fill) => `<p:sp><p:nvSpPr><p:cNvPr id="${sid++}" name="${X(name)}"/><p:cNvSpPr txBox="1"/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x="${x}" y="${y}"/><a:ext cx="${w}" cy="${h}"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom>${fill ? `<a:solidFill><a:srgbClr val="${fill}"/></a:solidFill>` : '<a:noFill/>'}</p:spPr><p:txBody><a:bodyPr wrap="square" lIns="91440" rIns="91440" tIns="45720" bIns="45720"><a:normAutofit/></a:bodyPr><a:lstStyle/>${paras || '<a:p><a:endParaRPr lang="en-US"/></a:p>'}</p:txBody></p:sp>`;
    const table = (head, rows, y) => {
      const cols = Math.max(1, head.length || (rows[0] || []).length), tw = W - 2 * 457200, cw = Math.floor(tw / cols), rh = 370840;
      const order = a => o.rtl ? a.slice().reverse() : a;   // a right-to-left deck reads its columns from the right
      const cell = (t, hd) => `<a:tc><a:txBody><a:bodyPr/><a:lstStyle/><a:p><a:pPr algn="${al}"${rtl}/>${run(t, 1200, hd, hd ? 'FFFFFF' : '1F2937')}</a:p></a:txBody><a:tcPr marL="45720" marR="45720" marT="22860" marB="22860">${hd ? `<a:solidFill><a:srgbClr val="${o.color}"/></a:solidFill>` : ''}</a:tcPr></a:tc>`;
      const tr = (r, hd) => `<a:tr h="${rh}">${order(Array.from({ length: cols }, (_, i) => r[i] == null ? '' : r[i])).map(c => cell(c, hd)).join('')}</a:tr>`;
      return `<p:graphicFrame><p:nvGraphicFramePr><p:cNvPr id="${sid++}" name="Table"/><p:cNvGraphicFramePr><a:graphicFrameLocks noGrp="1"/></p:cNvGraphicFramePr><p:nvPr/></p:nvGraphicFramePr><p:xfrm><a:off x="457200" y="${y}"/><a:ext cx="${cw * cols}" cy="${rh * (rows.length + (head.length ? 1 : 0))}"/></p:xfrm><a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/table"><a:tbl><a:tblPr firstRow="${head.length ? 1 : 0}" bandRow="1"${o.rtl ? ' rtl="1"' : ''}/><a:tblGrid>${Array.from({ length: cols }, () => `<a:gridCol w="${cw}"/>`).join('')}</a:tblGrid>${head.length ? tr(head, true) : ''}${rows.map(r => tr(r, false)).join('')}</a:tbl></a:graphicData></a:graphic></p:graphicFrame>`;
    };
    const kpiRow = (ks, y) => { const n = Math.min(4, ks.length), gap = 182880, w = Math.floor((W - 2 * 457200 - gap * (n - 1)) / Math.max(1, n));
      return ks.slice(0, 4).map((k, i) => { const x = o.rtl ? W - 457200 - (i + 1) * w - i * gap : 457200 + i * (w + gap);
        return box('KPI ' + (i + 1), x, y, w, 1005840, para(k.l, 1200, false, '6B7280', 'ctr') + para(k.v, 2400, true, o.color, 'ctr') + (k.s ? para(k.s, 1100, false, k.sc || '6B7280', 'ctr') : ''), 'F3F4F6'); }).join(''); };
    const slideXml = (s, i) => {
      sid = 2;
      let body = '';
      if (i === 0 && s.cover) {
        body = box('Band', 0, 0, W, H, '', o.color) + box('Title', 457200, 2286000, W - 914400, 1143000, para(s.title, 4000, true, 'FFFFFF'), null)
          + box('Subtitle', 457200, 3474720, W - 914400, 914400, (s.sub ? para(s.sub, 2000, false, o.accent) : '') + (s.note ? para(s.note, 1400, false, 'FFFFFF') : ''), null);
      } else {
        let y = 1234440;
        body = box('Bar', 0, 0, W, 91440, '', o.accent) + box('Title', 457200, 274320, W - 914400, 822960, para(s.title, 2800, true, o.color) + (s.sub ? para(s.sub, 1400, false, '6B7280') : ''));
        if (s.kpis && s.kpis.length) { body += kpiRow(s.kpis, y); y += 1188720; }
        if (s.table && (s.table.rows || []).length) { body += table(s.table.head || [], s.table.rows.slice(0, 12), y); y += 370840 * (Math.min(12, s.table.rows.length) + 1) + 182880; }
        if (s.bullets && s.bullets.length) body += box('Text', 457200, y, W - 914400, Math.max(914400, H - y - 365760), s.bullets.slice(0, 14).map(b => para('• ' + b, 1500, false, '1F2937')).join(''));
        body += box('Footer', 457200, H - 365760, W - 914400, 320040, para((o.footer ? o.footer + ' · ' : '') + (i + 1), 900, false, '9CA3AF'));
      }
      return `${HEAD}<p:sld ${NS}><p:cSld><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>${body}</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sld>`;
    };
    const list = (slides || []).length ? slides : [{ cover: true, title: o.title }];
    const rel = (id, type, target) => `<Relationship Id="${id}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/${type}" Target="${target}"/>`;
    const rels = inner => `${HEAD}<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">${inner}</Relationships>`;
    const theme = `${HEAD}<a:theme xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" name="Waad"><a:themeElements><a:clrScheme name="Waad"><a:dk1><a:srgbClr val="000000"/></a:dk1><a:lt1><a:srgbClr val="FFFFFF"/></a:lt1><a:dk2><a:srgbClr val="${o.color}"/></a:dk2><a:lt2><a:srgbClr val="F3F4F6"/></a:lt2><a:accent1><a:srgbClr val="217FE1"/></a:accent1><a:accent2><a:srgbClr val="${o.accent}"/></a:accent2><a:accent3><a:srgbClr val="81988C"/></a:accent3><a:accent4><a:srgbClr val="1B6CC9"/></a:accent4><a:accent5><a:srgbClr val="B91C1C"/></a:accent5><a:accent6><a:srgbClr val="15803D"/></a:accent6><a:hlink><a:srgbClr val="1B6CC9"/></a:hlink><a:folHlink><a:srgbClr val="6B7280"/></a:folHlink></a:clrScheme><a:fontScheme name="Waad"><a:majorFont><a:latin typeface="${X(o.font)}"/><a:ea typeface=""/><a:cs typeface="${X(o.font)}"/></a:majorFont><a:minorFont><a:latin typeface="${X(o.font)}"/><a:ea typeface=""/><a:cs typeface="${X(o.font)}"/></a:minorFont></a:fontScheme><a:fmtScheme name="Waad"><a:fillStyleLst><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:fillStyleLst><a:lnStyleLst><a:ln w="6350"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln><a:ln w="12700"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln><a:ln w="19050"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln></a:lnStyleLst><a:effectStyleLst><a:effectStyle><a:effectLst/></a:effectStyle><a:effectStyle><a:effectLst/></a:effectStyle><a:effectStyle><a:effectLst/></a:effectStyle></a:effectStyleLst><a:bgFillStyleLst><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:bgFillStyleLst></a:fmtScheme></a:themeElements></a:theme>`;
    const emptyTree = '<p:cSld><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/></p:spTree></p:cSld>';
    const master = `${HEAD}<p:sldMaster ${NS}>${emptyTree}<p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2" accent3="accent3" accent4="accent4" accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/><p:sldLayoutIdLst><p:sldLayoutId id="2147483649" r:id="rId1"/></p:sldLayoutIdLst></p:sldMaster>`;
    const layout = `${HEAD}<p:sldLayout ${NS} type="blank" preserve="1">${emptyTree.replace('<p:cSld>', '<p:cSld name="Blank">')}<p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sldLayout>`;
    const pres = `${HEAD}<p:presentation ${NS} saveSubsetFonts="1"${o.rtl ? ' rtl="1"' : ''}><p:sldMasterIdLst><p:sldMasterId id="2147483648" r:id="rId1"/></p:sldMasterIdLst><p:sldIdLst>${list.map((_, i) => `<p:sldId id="${256 + i}" r:id="rId${i + 2}"/>`).join('')}</p:sldIdLst><p:sldSz cx="${W}" cy="${H}"/><p:notesSz cx="${H}" cy="${W}"/></p:presentation>`;
    const files = [
      ['[Content_Types].xml', `${HEAD}<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/ppt/presentation.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml"/><Override PartName="/ppt/slideMasters/slideMaster1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slideMaster+xml"/><Override PartName="/ppt/slideLayouts/slideLayout1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slideLayout+xml"/><Override PartName="/ppt/theme/theme1.xml" ContentType="application/vnd.openxmlformats-officedocument.theme+xml"/>${list.map((_, i) => `<Override PartName="/ppt/slides/slide${i + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slide+xml"/>`).join('')}<Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/></Types>`],
      ['_rels/.rels', rels(rel('rId1', 'officeDocument', 'ppt/presentation.xml') + '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>')],
      ['docProps/core.xml', `${HEAD}<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"><dc:title>${X(o.title)}</dc:title><dc:creator>Waad</dc:creator></cp:coreProperties>`],
      ['ppt/presentation.xml', pres],
      ['ppt/_rels/presentation.xml.rels', rels(rel('rId1', 'slideMaster', 'slideMasters/slideMaster1.xml') + list.map((_, i) => rel('rId' + (i + 2), 'slide', `slides/slide${i + 1}.xml`)).join('') + rel('rId' + (list.length + 2), 'theme', 'theme/theme1.xml'))],
      ['ppt/slideMasters/slideMaster1.xml', master],
      ['ppt/slideMasters/_rels/slideMaster1.xml.rels', rels(rel('rId1', 'slideLayout', '../slideLayouts/slideLayout1.xml') + rel('rId2', 'theme', '../theme/theme1.xml'))],
      ['ppt/slideLayouts/slideLayout1.xml', layout],
      ['ppt/slideLayouts/_rels/slideLayout1.xml.rels', rels(rel('rId1', 'slideMaster', '../slideMasters/slideMaster1.xml'))],
      ['ppt/theme/theme1.xml', theme],
      ...list.flatMap((s, i) => [[`ppt/slides/slide${i + 1}.xml`, slideXml(s, i)], [`ppt/slides/_rels/slide${i + 1}.xml.rels`, rels(rel('rId1', 'slideLayout', '../slideLayouts/slideLayout1.xml'))]])];
    return files;
  }
  // a long table cut into slides of 12 rows (the heading repeated)
  function tableSlides(title, head, rows, per) {
    const n = per || 12, out = [];
    for (let i = 0; i < Math.max(1, rows.length); i += n) out.push({ title: title + (rows.length > n ? ` (${Math.floor(i / n) + 1}/${Math.ceil(rows.length / n)})` : ''), table: { head, rows: rows.slice(i, i + n) } });
    return out;
  }

  /* ---------- OpenDocument text (.odt): content.xml from blocks {t:'h'|'p'|'table', text, rows} ---------- */
  function odtContent(blocks, opt) {
    const o = Object.assign({ rtl: true }, opt || {}), dir = o.rtl ? 'rl-tb' : 'lr-tb', al = o.rtl ? 'end' : 'start';
    const body = (blocks || []).map(b => {
      if (b.t === 'h') return `<text:h text:style-name="H" text:outline-level="1">${X(b.text)}</text:h>`;
      if (b.t === 'table') { const cols = Math.max(1, ...(b.rows || []).map(r => r.length));
        return `<table:table table:style-name="T"><table:table-column table:number-columns-repeated="${cols}"/>${(b.rows || []).map((r, i) => `<table:table-row>${Array.from({ length: cols }, (_, k) => `<table:table-cell table:style-name="C" office:value-type="string"><text:p text:style-name="${i === 0 ? 'TH' : 'P'}">${X(r[k] == null ? '' : r[k])}</text:p></table:table-cell>`).join('')}</table:table-row>`).join('')}</table:table>`; }
      return `<text:p text:style-name="P">${X(b.text)}</text:p>`;
    }).join('');
    return `<?xml version="1.0" encoding="UTF-8"?><office:document-content xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" xmlns:style="urn:oasis:names:tc:opendocument:xmlns:style:1.0" xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" xmlns:table="urn:oasis:names:tc:opendocument:xmlns:table:1.0" xmlns:fo="urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0" office:version="1.2"><office:automatic-styles>`
      + `<style:style style:name="P" style:family="paragraph"><style:paragraph-properties fo:text-align="${al}" style:writing-mode="${dir}"/><style:text-properties fo:font-size="10.5pt"/></style:style>`
      + `<style:style style:name="H" style:family="paragraph"><style:paragraph-properties fo:text-align="${al}" style:writing-mode="${dir}" fo:margin-top="0.3cm" fo:margin-bottom="0.15cm"/><style:text-properties fo:font-size="15pt" fo:font-weight="bold" fo:color="#142039" style:font-weight-complex="bold"/></style:style>`
      + `<style:style style:name="TH" style:family="paragraph"><style:paragraph-properties fo:text-align="${al}" style:writing-mode="${dir}"/><style:text-properties fo:font-size="10pt" fo:font-weight="bold" style:font-weight-complex="bold"/></style:style>`
      + `<style:style style:name="T" style:family="table"><style:table-properties style:width="17cm" table:align="margins" style:writing-mode="${dir}"/></style:style>`
      + `<style:style style:name="C" style:family="table-cell"><style:table-cell-properties fo:padding="0.08cm" fo:border="0.5pt solid #cbd5e1"/></style:style>`
      + `</office:automatic-styles><office:body><office:text>${body}</office:text></office:body></office:document-content>`;
  }
  return { achieve, state, pivot, fleetTotals, pptxParts, tableSlides, odtContent, xmlEsc: X };
})();
if (typeof module !== 'undefined') module.exports = ADMR;
