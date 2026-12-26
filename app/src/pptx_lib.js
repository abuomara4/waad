'use strict';
/* ===== PowerPoint (.pptx) writer made inside Waad (0332, like the Excel writer in export_lib.js): a cover slide, then each table cut
   into slides of PPTX_ROWS rows with its header repeated, and text slides for blocks without a table. Pure: pptxParts(deck) returns the
   files of the package; pptxBlob zips them with export_lib's zipStore. Node test: app/tests/pptx_test.js ===== */
const PPTX_ROWS = 12;
const PPTX_NS = 'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"';
const pxX = s => String(s == null ? '' : s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c])).replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u2060]/g, '');
// a deck: { title, sub, mark, rtl, slides: [{ title, rows: [[header…], [cells…]…] } | { title, lines: [text…] }] } → slides of at most PPTX_ROWS rows
function pptxPlan(deck) {
  const out = [{ kind: 'cover', title: deck.title || 'Waad', sub: deck.sub || '', mark: deck.mark || '' }];
  (deck.slides || []).forEach(s => {
    if (s.rows && s.rows.length) {
      const head = s.rows[0], body = s.rows.slice(1), n = Math.max(1, Math.ceil(body.length / PPTX_ROWS));
      for (let i = 0; i < n; i++) out.push({ kind: 'table', title: (s.title || '') + (n > 1 ? ` (${i + 1}/${n})` : ''), rows: [head].concat(body.slice(i * PPTX_ROWS, (i + 1) * PPTX_ROWS)) });
    } else if (s.lines && s.lines.length) {
      for (let i = 0; i < s.lines.length; i += 14) out.push({ kind: 'text', title: s.title || '', lines: s.lines.slice(i, i + 14) });
    }
  });
  return out;
}
function pptxParts(deck) {
  const rtl = deck.rtl !== false, W = 12192000, H = 6858000, slides = pptxPlan(deck), lang = rtl ? 'ar-SA' : 'en-US';
  const run = (t, sz, o = {}) => `<a:r><a:rPr lang="${lang}" sz="${sz}"${o.b ? ' b="1"' : ''} dirty="0"><a:solidFill><a:srgbClr val="${o.c || '1F2A44'}"/></a:solidFill><a:latin typeface="Arial"/><a:cs typeface="Arial"/></a:rPr><a:t>${pxX(t)}</a:t></a:r>`;
  const para = (t, sz, o = {}) => `<a:p><a:pPr algn="${o.algn || (rtl ? 'r' : 'l')}"${rtl ? ' rtl="1"' : ''}/>${String(t) === '' ? '' : run(t, sz, o)}<a:endParaRPr lang="${lang}" sz="${sz}"/></a:p>`;
  const box = (id, name, x, y, cx, cy, paras) => `<p:sp><p:nvSpPr><p:cNvPr id="${id}" name="${name}"/><p:cNvSpPr txBox="1"/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x="${x}" y="${y}"/><a:ext cx="${cx}" cy="${cy}"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom><a:noFill/></p:spPr><p:txBody><a:bodyPr wrap="square" rtlCol="${rtl ? 1 : 0}" anchor="t"><a:normAutofit/></a:bodyPr><a:lstStyle/>${paras}</p:txBody></p:sp>`;
  const band = `<p:sp><p:nvSpPr><p:cNvPr id="9" name="Band"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="${W}" cy="91440"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom><a:solidFill><a:srgbClr val="1F6F78"/></a:solidFill><a:ln><a:noFill/></a:ln></p:spPr></p:sp>`;
  const foot = deck.mark ? box(8, 'Mark', 457200, H - 457200, W - 914400, 320040, para(deck.mark, 900, { c: '8A8F98' })) : '';
  const table = rows => {
    const cols = Math.max(...rows.map(r => r.length)), cw = Math.floor((W - 914400) / cols), sz = cols > 8 ? 900 : cols > 5 ? 1100 : 1300;
    const order = rtl ? (r => [...Array(cols).keys()].reverse().map(i => r[i])) : (r => [...Array(cols).keys()].map(i => r[i]));
    const cell = (v, hdr, alt) => `<a:tc><a:txBody><a:bodyPr/><a:lstStyle/>${para(v == null ? '' : v, sz, { b: hdr, c: hdr ? 'FFFFFF' : '1F2A44' })}</a:txBody><a:tcPr marL="45720" marR="45720" marT="22860" marB="22860">${hdr ? '<a:solidFill><a:srgbClr val="1F6F78"/></a:solidFill>' : alt ? '<a:solidFill><a:srgbClr val="EEF3F4"/></a:solidFill>' : '<a:noFill/>'}</a:tcPr></a:tc>`;
    return `<p:graphicFrame><p:nvGraphicFramePr><p:cNvPr id="3" name="Table"/><p:cNvGraphicFramePr><a:graphicFrameLocks noGrp="1"/></p:cNvGraphicFramePr><p:nvPr/></p:nvGraphicFramePr><p:xfrm><a:off x="457200" y="1188720"/><a:ext cx="${cw * cols}" cy="${rows.length * 370840}"/></p:xfrm><a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/table"><a:tbl><a:tblPr firstRow="1" bandRow="1"${rtl ? ' rtl="1"' : ''}/><a:tblGrid>${Array(cols).fill(`<a:gridCol w="${cw}"/>`).join('')}</a:tblGrid>${rows.map((r, i) => `<a:tr h="370840">${order(r).map(v => cell(v, i === 0, i % 2 === 0)).join('')}</a:tr>`).join('')}</a:tbl></a:graphicData></a:graphic></p:graphicFrame>`;
  };
  const slideXml = s => {
    let body;
    if (s.kind === 'cover') body = band + box(2, 'Title', 685800, 2103120, W - 1371600, 1188720, para(s.title, 4000, { b: 1, algn: 'ctr' })) + box(4, 'Sub', 685800, 3383280, W - 1371600, 914400, para(s.sub, 1800, { c: '5A6270', algn: 'ctr' }));
    else body = band + box(2, 'Title', 457200, 320040, W - 914400, 731520, para(s.title, 2400, { b: 1 })) + (s.kind === 'table' ? table(s.rows) : box(3, 'Text', 457200, 1188720, W - 914400, H - 1920240, s.lines.map(l => para(l, 1600)).join('')));
    return `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><p:sld ${PPTX_NS}><p:cSld><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/>${body}${foot}</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sld>`;
  };
  const rel = (id, type, target) => `<Relationship Id="${id}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/${type}" Target="${target}"/>`;
  const rels = xs => `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">${xs.join('')}</Relationships>`;
  const clr = (n, v) => `<a:${n}><a:srgbClr val="${v}"/></a:${n}>`, solid = '<a:solidFill><a:schemeClr val="phClr"/></a:solidFill>';
  const font = '<a:latin typeface="Arial"/><a:ea typeface=""/><a:cs typeface="Arial"/>';
  const theme = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><a:theme xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" name="Waad"><a:themeElements><a:clrScheme name="Waad"><a:dk1><a:sysClr val="windowText" lastClr="000000"/></a:dk1><a:lt1><a:sysClr val="window" lastClr="FFFFFF"/></a:lt1>${clr('dk2', '1F2A44')}${clr('lt2', 'EEF3F4')}${clr('accent1', '1F6F78')}${clr('accent2', 'C8963E')}${clr('accent3', '5A6270')}${clr('accent4', '3B82A0')}${clr('accent5', '8A8F98')}${clr('accent6', '2E7D32')}${clr('hlink', '1F6F78')}${clr('folHlink', '5A6270')}</a:clrScheme><a:fontScheme name="Waad"><a:majorFont>${font}</a:majorFont><a:minorFont>${font}</a:minorFont></a:fontScheme><a:fmtScheme name="Waad"><a:fillStyleLst>${solid}${solid}${solid}</a:fillStyleLst><a:lnStyleLst>${[1, 2, 3].map(() => `<a:ln w="6350">${solid}</a:ln>`).join('')}</a:lnStyleLst><a:effectStyleLst>${[1, 2, 3].map(() => '<a:effectStyle><a:effectLst/></a:effectStyle>').join('')}</a:effectStyleLst><a:bgFillStyleLst>${solid}${solid}${solid}</a:bgFillStyleLst></a:fmtScheme></a:themeElements></a:theme>`;
  const emptyTree = '<p:cSld><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/></p:spTree></p:cSld>';
  const ct = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/ppt/presentation.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml"/><Override PartName="/ppt/slideMasters/slideMaster1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slideMaster+xml"/><Override PartName="/ppt/slideLayouts/slideLayout1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slideLayout+xml"/><Override PartName="/ppt/theme/theme1.xml" ContentType="application/vnd.openxmlformats-officedocument.theme+xml"/>${slides.map((_, i) => `<Override PartName="/ppt/slides/slide${i + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slide+xml"/>`).join('')}</Types>`;
  return [
    ['[Content_Types].xml', ct],
    ['_rels/.rels', rels([rel('rId1', 'officeDocument', 'ppt/presentation.xml')])],
    ['ppt/presentation.xml', `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><p:presentation ${PPTX_NS}${rtl ? ' rtl="1"' : ''}><p:sldMasterIdLst><p:sldMasterId id="2147483648" r:id="rId1"/></p:sldMasterIdLst><p:sldIdLst>${slides.map((_, i) => `<p:sldId id="${256 + i}" r:id="rId${i + 3}"/>`).join('')}</p:sldIdLst><p:sldSz cx="${W}" cy="${H}"/><p:notesSz cx="6858000" cy="9144000"/></p:presentation>`],
    ['ppt/_rels/presentation.xml.rels', rels([rel('rId1', 'slideMaster', 'slideMasters/slideMaster1.xml'), rel('rId2', 'theme', 'theme/theme1.xml'), ...slides.map((_, i) => rel('rId' + (i + 3), 'slide', `slides/slide${i + 1}.xml`))])],
    ['ppt/slideMasters/slideMaster1.xml', `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><p:sldMaster ${PPTX_NS}>${emptyTree.replace('<p:cSld>', '<p:cSld><p:bg><p:bgPr><a:solidFill><a:srgbClr val="FFFFFF"/></a:solidFill><a:effectLst/></p:bgPr></p:bg>')}<p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2" accent3="accent3" accent4="accent4" accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/><p:sldLayoutIdLst><p:sldLayoutId id="2147483649" r:id="rId1"/></p:sldLayoutIdLst></p:sldMaster>`],
    ['ppt/slideMasters/_rels/slideMaster1.xml.rels', rels([rel('rId1', 'slideLayout', '../slideLayouts/slideLayout1.xml'), rel('rId2', 'theme', '../theme/theme1.xml')])],
    ['ppt/slideLayouts/slideLayout1.xml', `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><p:sldLayout ${PPTX_NS} preserve="1">${emptyTree.replace('<p:cSld>', '<p:cSld name="Blank">')}<p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sldLayout>`],
    ['ppt/slideLayouts/_rels/slideLayout1.xml.rels', rels([rel('rId1', 'slideMaster', '../slideMasters/slideMaster1.xml')])],
    ['ppt/theme/theme1.xml', theme],
    ...slides.flatMap((s, i) => [[`ppt/slides/slide${i + 1}.xml`, slideXml(s)], [`ppt/slides/_rels/slide${i + 1}.xml.rels`, rels([rel('rId1', 'slideLayout', '../slideLayouts/slideLayout1.xml')])]])];
}
function pptxBlob(deck) { return zipStore(pptxParts(deck), 'application/vnd.openxmlformats-officedocument.presentationml.presentation'); }
if (typeof module !== 'undefined') module.exports = { pptxPlan, pptxParts, PPTX_ROWS };
