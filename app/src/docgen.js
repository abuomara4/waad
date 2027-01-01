'use strict';
/* ===== documents in every format (review 2026-12-21): every row of long tables, CSV, a real Word file (.docx), a PDF file made
   in the browser (no outside service, nothing leaves the device), one PDF from several documents, the export menu, and the
   private link / message template used when a document is sent to an outside party ===== */

const dgTxt = (() => { const d = document.createElement('div'); return h => { d.innerHTML = String(h == null ? '' : h); return d.textContent.replace(/\s+/g, ' ').trim(); }; })();
// the rows of one table as text: a long table drawn in pages (core.js tbl) gives every row (after its search), not only those drawn
function tableRows(tb) {
  const w = tb.closest && tb.closest('[data-tm]'), t = w && typeof TBLS !== 'undefined' && TBLS.get(w.dataset.tm);
  const nt = typeof lfNoteOf === 'function' && lfNoteOf(tb); if (nt) toast(nt);   // 0389: a list being searched: its shown rows, said
  const rowsOf = list => Array.from(list || []).filter(r => !r.classList.contains('lfx')).map(r => Array.from(r.cells).map(c => (c.innerText || c.textContent || '').replace(/\s+/g, ' ').trim()));
  if (!t) { if (w && typeof toast === 'function') toast(tr('الجدول أطول من المعروض: أعد فتح الصفحة ثم صدّره ليدخل كل صف'));   // 0342: never a silent cut
    return rowsOf(tb.rows); }
  return [...rowsOf(tb.tHead && tb.tHead.rows), ...t.idx.map(i => t.cols.map(c => dgTxt(c.h ? c.h(t.rows[i]) : t.rows[i][c.k]))), ...rowsOf(tb.tFoot && tb.tFoot.rows)];
}
// the title that stands above a table, and the headline figures of a report (G28)
function dgHead(tb, root) { let el = tb; while (el && el !== root) { for (let p = el.previousElementSibling; p; p = p.previousElementSibling) { if (p.tagName === 'TABLE' || (p.querySelector && p.querySelector('table'))) break; const h = /^H[1-4]$/.test(p.tagName) ? p : p.querySelector && p.querySelector('h1,h2,h3,h4'); if (h) return h.textContent.replace(/\s+/g, ' ').trim(); } el = el.parentElement; } return ''; }
const DG_KPI = 'الأرقام الرئيسية';
const dgKpis = root => { const t = e => e ? xClean(e.textContent).replace(/\s+/g, ' ').trim() : ''; let sec = ''; const out = [];
  root.querySelectorAll('h2,.kpi').forEach(k => { if (!k.classList.contains('kpi')) { if (!k.closest('.card')) sec = t(k); return; }
    const l = t(k.querySelector('.muted')), ve = k.querySelector('.v') || k.querySelector('b'), v = t(ve); if (l && v) out.push({ l: (sec ? sec + ' · ' : '') + l, v, d: Array.from(k.children).filter(c => c !== ve && !c.contains(ve) && c !== k.querySelector('.muted')).map(t).join(' ') }); }); return out; };
// the classification line chosen in the print settings (e.g. «سري»), shown on exports and printouts
let EXPORT_MARK = '';   // 0332: «صدّره: name — time» while a file is being made
const printLabel = () => [((S.company && S.company.print_prefs) || {}).label || '', EXPORT_MARK].filter(Boolean).join(' · ');
function tablesCsv(root, name) {
  const tbs = Array.from(root.querySelectorAll('table')); if (!tbs.length) return toast(tr('لا توجد بيانات للتصدير'));
  const cell = v => { const s = String(typeof csvSafe === 'function' ? csvSafe(v) : v); return /[",\n\r]/.test(s) ? '"' + s.replace(/"/g, '""') + '"' : s; };
  const lab = printLabel(), out = (lab ? [[tr('التصنيف') + ': ' + lab]] : []).concat(...tbs.map((tb, i) => (i ? [[]] : []).concat(tableRows(tb))));
  anSave(new Blob(['\ufeff' + out.map(r => r.map(cell).join(',')).join('\r\n')], { type: 'text/csv;charset=utf-8' }), (name || 'waad') + '.csv');
}

/* ----- Word (.docx): headings, paragraphs and tables of a block, right-to-left in Arabic ----- */
function docxBlob(node, title) {
  const x = s => String(s == null ? '' : s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c])).replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u2060]/g, '');
  const rtl = LANG !== 'en', ar = s => /[\u0600-\u06FF]/.test(s);
  const run = (t, o = {}) => `<w:r><w:rPr>${o.b ? '<w:b/><w:bCs/>' : ''}${o.sz ? `<w:sz w:val="${o.sz}"/><w:szCs w:val="${o.sz}"/>` : ''}${o.color ? `<w:color w:val="${o.color}"/>` : ''}${ar(t) || rtl ? '<w:rtl/>' : ''}</w:rPr><w:t xml:space="preserve">${x(t)}</w:t></w:r>`;
  const par = (t, o = {}) => `<w:p><w:pPr>${rtl ? '<w:bidi/>' : ''}${o.center ? '<w:jc w:val="center"/>' : ''}<w:spacing w:after="${o.after == null ? 80 : o.after}"/></w:pPr>${run(t, o)}</w:p>`;
  const cellXml = (t, head) => `<w:tc><w:tcPr><w:tcBorders>${['top', 'bottom', 'start', 'end'].map(s => `<w:${s} w:val="single" w:sz="4" w:color="CBD5E1"/>`).join('')}</w:tcBorders>${head ? '<w:shd w:val="clear" w:fill="EEF2F7"/>' : ''}</w:tcPr><w:p><w:pPr>${rtl ? '<w:bidi/>' : ''}<w:spacing w:after="0"/></w:pPr>${run(t, { b: head, sz: 18 })}</w:p></w:tc>`;
  const tblXml = rows => rows.length ? `<w:tbl><w:tblPr>${rtl ? '<w:bidiVisual/>' : ''}<w:tblW w:w="5000" w:type="pct"/><w:tblLayout w:type="autofit"/></w:tblPr>${rows.map((r, i) => `<w:tr>${r.map(c => cellXml(c, i === 0)).join('')}</w:tr>`).join('')}</w:tbl>${par('', { after: 120 })}` : '';
  const BLOCK = /^(DIV|P|H1|H2|H3|H4|TABLE|UL|OL|LI|SECTION|ARTICLE|HEADER|FOOTER|FORM|DETAILS|BLOCKQUOTE|PRE)$/;
  const out = [];
  const walk = el => {
    if (el.nodeType === 3) { const t = el.textContent.replace(/\s+/g, ' ').trim(); if (t) out.push(par(t)); return; }
    if (el.nodeType !== 1 || el.hidden || /^(SCRIPT|STYLE|BUTTON|INPUT|SELECT|TEXTAREA|SVG|CANVAS|IMG)$/i.test(el.tagName) || el.classList.contains('tmbar')) return;
    if (el.tagName === 'TABLE') { out.push(tblXml(tableRows(el))); return; }
    const hasBlock = Array.from(el.children).some(c => BLOCK.test(c.tagName));
    if (!hasBlock) { const t = (el.textContent || '').replace(/\s+/g, ' ').trim(); if (!t) return;
      const h = /^H[1-4]$/.test(el.tagName) || el.classList.contains('ph-co') || el.classList.contains('ph-t');
      out.push(par((el.tagName === 'LI' ? '• ' : '') + t, h ? { b: true, sz: el.tagName === 'H1' ? 32 : 26, color: '1E3A8A' } : {})); return; }
    Array.from(el.childNodes).forEach(walk);
  };
  const cp = node.cloneNode(true); typeof expandPaged === 'function' && expandPaged(node, cp);
  const lab = printLabel();
  if (lab) out.push(par(tr('التصنيف') + ': ' + lab, { b: true, color: 'B91C1C', center: true }));
  if (title) out.push(par(title, { b: true, sz: 32, color: '1E3A8A' }));
  walk(cp);
  const docXml = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>${out.join('')}<w:sectPr><w:pgSz w:w="11906" w:h="16838"/><w:pgMar w:top="1134" w:right="1134" w:bottom="1134" w:left="1134" w:header="567" w:footer="567" w:gutter="0"/>${rtl ? '<w:bidi/>' : ''}</w:sectPr></w:body></w:document>`;
  const styles = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii="Arial" w:hAnsi="Arial" w:cs="Arial"/><w:sz w:val="21"/><w:szCs w:val="21"/><w:lang w:val="${rtl ? 'ar-SA' : 'en-US'}" w:bidi="ar-SA"/></w:rPr></w:rPrDefault></w:docDefaults></w:styles>`;
  return zipStore([
    ['[Content_Types].xml', '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/><Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/></Types>'],
    ['_rels/.rels', '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>'],
    ['word/_rels/document.xml.rels', '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>'],
    ['word/document.xml', docXml], ['word/styles.xml', styles]], 'application/vnd.openxmlformats-officedocument.wordprocessingml.document');
}

/* ----- PDF made in the browser: each document is drawn as A4 pages (the page's own styles, print rules included) and the
   pages are written into one PDF file. Where the browser refuses to draw a page (some Safari versions), the print window opens. ----- */
const PDF_W = 794, PDF_H = 1123;   // A4 at 96 dpi
let PDF_CSS = null;
async function pdfFont() {   // the font the page already uses, from the same place; without it the device's own font is used
  if (pdfFont.done) return; pdfFont.done = true;
  try {
    const css = await (await fetch('https://fonts.googleapis.com/css2?family=IBM+Plex+Sans+Arabic:wght@400;600;700&display=swap', { signal: AbortSignal.timeout(6000) })).text(), out = [];
    await Promise.all([...css.matchAll(/\/\*\s*(arabic|latin)\s*\*\/\s*(@font-face\s*\{[^}]*\})/g)].map(async ([, , f]) => { const u = /url\((https:\/\/fonts\.gstatic\.com\/[^)]+)\)/.exec(f); if (!u) return;
      const b = await (await fetch(u[1], { signal: AbortSignal.timeout(6000) })).blob(), d = await new Promise((ok, no) => { const r = new FileReader(); r.onload = () => ok(r.result); r.onerror = no; r.readAsDataURL(b); }); out.push(f.replace(u[1], d)); }));
    PDF_CSS = out.join('\n') + '\n' + pdfCss();
  } catch (e) { pdfFont.done = false; }
}
const pdfCss = () => PDF_CSS || (PDF_CSS = Array.from(document.querySelectorAll('style')).map(s => s.textContent).join('\n').replace(/@media\s+print\s*\{/g, '@media all{'));
// a row, a chart or a line never lies across two pages of the PDF: what would be cut starts the next page, a table with its header again
function pdfBreaks(doc, H) {
  const M = 45, top0 = doc.getBoundingClientRect().top, full = H - 2 * M, D = doc.ownerDocument, done = new Set(), yOf = e => e.getBoundingClientRect().top - top0, hOf = e => e.getBoundingClientRect().height;
  const el = [...doc.querySelectorAll('tr,svg,img,h1,h2,h3,p,li,.kpi,.rvc,.rpai,.hb,.note,.row')].filter(e => !(e.closest('tr') && e.tagName !== 'TR') && !(e.tagName !== 'TR' && e.querySelector('table,svg.chart')) && !(e.parentElement.closest('.kpi,.rvc,.rpai,.hb,svg,p,li')));
  // a frame moves whole, with what stands beside it: never an empty border at the foot of a page and its text on the next (S6)
  const framed = e => { let b = null; for (let p = e.parentElement; p && p !== doc; p = p.parentElement) { if (p.closest('table,.tw')) return null; const c = getComputedStyle(p); if (['Top', 'Bottom', 'Left', 'Right'].some(s => parseFloat(c['border' + s + 'Width']) > 0 && c['border' + s + 'Style'] !== 'none') && hOf(p) <= full && !p.querySelector('table')) b = p; } return b; };
  const mates = e => { const p = e.parentElement; if (!p || !/grid|flex/.test(getComputedStyle(p).display)) return [e]; const y = yOf(e); return [...p.children].filter(x => Math.abs(yOf(x) - y) < 3); };
  const down = (e, gap) => mates(e).map(x => [x, (parseFloat(getComputedStyle(x).marginTop) || 0) + gap]).forEach(([x, m]) => { x.style.marginTop = m + 'px'; });
  for (const e of el) {
    const h0 = hOf(e); if (!h0) continue; const head = e.closest('thead'), b1 = head && head.parentElement.tBodies[0] && head.parentElement.tBodies[0].rows[0];
    const h = /^H[123]$/.test(e.tagName) ? h0 + 110 : h0 + (b1 ? hOf(b1) + 4 : 0);   // a title or a header row never stays behind alone
    if (h > full) { breakLines(e, H, M, top0); continue; }   // taller than a page: it goes on, line by line
    const y = yOf(e), p = Math.floor(y / H), lim = (p + 1) * H - M, first = p * H + M, to = y + h > lim ? (p + 1) * H + M : p > 0 && y < first - 1 ? first : 0; if (!to) continue;
    const gap = Math.ceil(to - y), fr = e.tagName === 'TR' ? null : framed(e);
    if (fr && yOf(fr) < to) { down(fr, Math.ceil(to - yOf(fr))); continue; }
    if (head) { const w = e.closest('.tw') || e.closest('table'), g = D.createElement('div'); g.style.height = gap + 'px'; w.before(g); }
    else if (e.tagName === 'TR') { const tb = e.closest('table'), hd = tb.tHead && tb.tHead.rows[0], z = +tb.style.zoom || 1, g = D.createElement('tr'); g.innerHTML = `<td colspan="${[...e.cells].reduce((a, x) => a + x.colSpan, 0)}" style="border:0;padding:0;height:${gap / z}px;background:#fff"></td>`; e.before(g);
      if (hd && e.closest('tbody') && !done.has(e)) { const c = hd.cloneNode(true); g.after(c); } }
    else if (e.tagName.toLowerCase() === 'svg' || e.tagName === 'IMG') { const g = D.createElement('div'); g.style.height = gap + 'px'; e.before(g); }
    else down(e, gap);
    done.add(e); } }
// a text taller than a page: a line that would lie across two pages starts the next one
function breakLines(e, H, M, top0) {
  const D = e.ownerDocument, w = D.createTreeWalker(e, 4), nodes = []; while (w.nextNode()) if (w.currentNode.data.trim()) nodes.push(w.currentNode);
  for (let nd of nodes) for (let from = 0, turn = 0; turn < 400; turn++) {
    const r = D.createRange(), box = k => { r.setStart(nd, k); r.setEnd(nd, k + 1); return r.getBoundingClientRect(); }, len = nd.data.length; let hit = -1, to = 0;
    for (let k = from; k < len; k += 12) { const q = box(k); if (!q.height) continue; const p = Math.floor((q.top - top0) / H), lim = (p + 1) * H - M; if (q.bottom - top0 > lim) { hit = k; to = (p + 1) * H + M; break; } }
    if (hit < 0) break;
    const y = box(hit).top; let k = hit; while (k > from && box(k - 1).top > y - 2) k--;   // the beginning of that line
    const g = D.createElement('span'); g.style.cssText = `display:block;height:${Math.max(0, Math.ceil(to - (y - top0)))}px`; const rest = nd.splitText(k); rest.parentNode.insertBefore(g, rest); nd = rest; from = 1; } }
async function pdfPages(node) {
  // laid out in a hidden page as wide as the paper, with the print rules on (core.js paperFrame), so what is measured is what is drawn (G28)
  const doc = node.cloneNode(true); if (LANG === 'en') trWalk(doc);   // a sheet that was never on the screen has not met the translator yet (its letterhead stayed Arabic)
  let W = PDF_W, H = PDF_H;
  const lay = (w, h) => { W = w; H = h; return paperFrame(doc, w, pa => {
    doc.style.padding = '45px'; doc.style.boxSizing = 'border-box'; doc.style.width = w + 'px'; if (!paperFit(doc, w !== PDF_W || doc.classList.contains('dl') || !!doc.querySelector('.dl,.a4'))) return null;
    if (typeof dlPages === 'function') dlPages(doc);   // 0358: a designed sheet breaks between rows and repeats the table's header
    if (!doc.classList.contains('dl')) pdfBreaks(doc, h);
    const n = Math.max(1, Math.ceil((doc.getBoundingClientRect().height - 46) / h));   // the sheet's own bottom margin alone makes no page
    if (n > 80) throw new Error(tr('المستند طويل جدا لملف PDF، صدّره Excel أو اطبعه'));
    return { n, html: new XMLSerializer().serializeToString(pa) }; }); };
  let r = doc.dataset && doc.dataset.land ? null : await lay(PDF_W, PDF_H); if (!r) { paperReset(doc); r = await lay(PDF_H, PDF_W); }   // a table too wide for the upright page: the page turned round
  const n = r.n, html = r.html;
  const dir = document.documentElement.dir || 'rtl', lang = document.documentElement.lang || 'ar';
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="${W}" height="${n * H}"><foreignObject x="0" y="0" width="100%" height="100%"><body xmlns="http://www.w3.org/1999/xhtml" class="printing" dir="${dir}" lang="${lang}" style="margin:0;background:#fff;color:#111"><style><![CDATA[${pdfCss().replace(/<\/style/gi, '').replace(/]]>/g, '')}]]></style>${html}</body></foreignObject></svg>`;
  const img = new Image(); img.src = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(svg);
  await img.decode();
  const k = 2, out = [];
  for (let i = 0; i < n; i++) {
    const c = document.createElement('canvas'); c.width = W * k; c.height = H * k; const g = c.getContext('2d');
    g.fillStyle = '#fff'; g.fillRect(0, 0, c.width, c.height); g.drawImage(img, 0, i * H, W, H, 0, 0, c.width, c.height);
    const pp = typeof printPrefs === 'function' ? printPrefs() : {};   // 0336: the watermark on every page of the PDF
    if (pp.wm && pp.label) { g.save(); g.translate(c.width / 2, c.height / 2); g.rotate(-Math.PI / 6); g.fillStyle = 'rgba(185,28,28,0.12)'; g.font = `bold ${Math.round(c.width / 7)}px Arial, sans-serif`; g.textAlign = 'center'; g.textBaseline = 'middle'; g.fillText(pp.label, 0, 0); g.restore(); }
    const b64 = c.toDataURL('image/jpeg', 0.86).split(',')[1];   // throws on a browser that marks the drawing unsafe
    out.push({ w: c.width, h: c.height, data: Uint8Array.from(atob(b64), ch => ch.charCodeAt(0)) });
  }
  return out;
}
// several documents → one PDF (each starts on a new page)
async function pdfBlob(nodes, title) {
  if (typeof ADMIN_SITE !== 'undefined') await pdfFont();
  const all = []; for (const nd of [].concat(nodes)) all.push(...await pdfPages(nd));
  return PP.pdfFromJpegs(all, title);
}
// a printable sheet like printBlock makes (letterhead + the block), for the PDF and Word files
function docSheet(node, title) {
  const d = document.createElement('div'); d.className = 'pdoc'; d.innerHTML = printHead(title);
  const cp = node.cloneNode(true); cp.removeAttribute('id'); typeof expandPaged === 'function' && expandPaged(node, cp);
  cp.querySelectorAll('.btn,button,input[type=file],.wa,.tmbar').forEach(x => x.remove()); d.appendChild(cp);
  const ft = printFoot(); if (ft) d.insertAdjacentHTML('beforeend', ft);
  return d;
}
async function pdfSave(nodes, name) {
  try { const b = await pdfBlob(nodes, name); anSave(b, (name || 'waad') + '.pdf'); return b; }
  catch (e) { if (/طويل جدا/.test(e.message)) { toast(e.message); return null; }
    toast(tr('تعذر إنشاء PDF في هذا المتصفح، تفتح نافذة الطباعة: اختر «حفظ بصيغة PDF»'));
    const n = [].concat(nodes); if (n.length === 1) printWith(n[0], '@page{size:A4 portrait;margin:12mm}'); return null; }
}

/* ----- the export menu: every format for a block of the page ----- */
// 0389: which rows the file takes: those of the search when a table is being searched, or every row
function lfFileNote(root) { const ns = [...root.querySelectorAll('table')].map(t => { const w = t.closest('[data-tm]'), p = w && TBLS.get(w.dataset.tm); return p ? (p.idx.length < p.rows.length ? `${tr('الصفوف المطابقة للبحث فقط')} «${p.q || ''}»: ${p.idx.length} ${trOf()} ${p.rows.length}` : null) : lfNoteOf(t); }).filter(Boolean);
  return ns.length ? ns.join(' · ') + '. ' + tr('امسح البحث ليدخل الكل.') : tr('كل الصفوف تدخل في الملف، لا المعروض فقط.'); }
async function exportMenu(root, name, title) {
  name = String(name || 'waad').replace(/[\\/:*?"<>|]/g, ' ').trim() || 'waad';
  if (typeof exportGate === 'function' && !await exportGate()) return;   // 0332: the company may keep exports to people with the right
  const hasT = !!root.querySelector('table');
  // nothing but «no data»: an empty file is not made
  if (root.querySelector('.empty') && !root.querySelector('tbody tr, .kpi, svg.chart, canvas, .pdoc, .a4')) return toast(tr('لا توجد بيانات للتصدير أو الطباعة'));
  const d = modal(tr('تصدير وطباعة'), `<p class="muted small" style="margin-top:0">${esc(lfFileNote(root))}${printLabel() ? ' ' + esc(tr('التصنيف')) + ': <b>' + esc(printLabel()) + '</b>' : ''}</p>
    <div class="row" style="gap:8px;flex-wrap:wrap">${hasT ? `<button type="button" class="btn" data-xf="xlsx">Excel</button><button type="button" class="btn" data-xf="csv">CSV</button>${typeof tablesOds === 'function' ? '<button type="button" class="btn" data-xf="ods">ODS</button>' : ''}` : ''}
      <button type="button" class="btn" data-xf="docx">Word</button>${typeof blockPptx === 'function' || typeof pptxSave === 'function' ? '<button type="button" class="btn" data-xf="pptx">PowerPoint</button>' : ''}<button type="button" class="btn" data-xf="pdf">PDF</button>${typeof odtSave === 'function' ? '<button type="button" class="btn" data-xf="odt">ODT</button>' : ''}<button type="button" class="btn pri" data-xf="print">${esc(tr('طباعة'))}</button></div>`, {});
  $$('[data-xf]', d).forEach(b => b.onclick = async () => { const k = b.dataset.xf;
    EXPORT_MARK = typeof exportMark === 'function' ? exportMark() : '';
    try { await busy(b, async () => {
      if (k === 'xlsx') tablesXlsx(root, name, title);
      else if (k === 'pptx') { if (typeof blockPptx === 'function') blockPptx(root, name, title); else pptxSave(blockSlides(root, title || name), name); }   // 0332 (pptx_lib.js); 0336 (admrpt.js) when the first is absent
      else if (k === 'csv') tablesCsv(root, name);
      else if (k === 'ods') tablesOds(root, name);
      else if (k === 'docx') anSave(docxBlob(docSheet(root, title || name), title || name), name + '.docx');
      else if (k === 'pdf') await pdfSave(docSheet(root, title || name), name);
      else if (k === 'odt') odtSave(root, name, title || name);
      else { d.close(); printBlock(root, title || name); }
      if (typeof accessNote === 'function') accessNote('export', { ref: name.slice(0, 100), label: k.toUpperCase() + ' · ' + name.slice(0, 80) }); }); }
    catch (e) { toast(e.message); } finally { if (k !== 'print') EXPORT_MARK = ''; else window.addEventListener('afterprint', () => { EXPORT_MARK = ''; }, { once: true }); } });
}
// every long table (drawn in pages) gets the export button in its bar
document.addEventListener('click', e => { const b = e.target.closest && e.target.closest('[data-tmx]'); if (!b) return;
  const w = document.querySelector(`.tw[data-tm="${b.dataset.tmx}"]`); if (w) exportMenu(w, (document.querySelector('.head h1') || {}).textContent || 'waad'); });

/* ----- a document captured from its own print button (no print window): for the PDF file and the private link ----- */
function docCapture(printBtn) {
  return new Promise((res, rej) => {
    if (!printBtn) return rej(new Error(tr('لا يوجد زر طباعة لهذا المستند')));
    let done = false; PRINT_CAPTURE = node => { done = true; res(node); };
    try { printBtn.click(); } catch (e) { PRINT_CAPTURE = null; return rej(e); }
    setTimeout(() => { if (!done) { PRINT_CAPTURE = null; rej(new Error(tr('تعذر تجهيز المستند، استخدم «حفظ PDF» من نافذة الطباعة'))); } }, 4000);
  });
}
// the copy kept for a private link: the document's own HTML with the page styles it needs (no scripts; shown in a sandboxed frame)
function docShareHtml(node) {
  const cp = node.cloneNode(true); cp.querySelectorAll('script,button,input,select,textarea,.btn').forEach(x => x.remove());
  cp.querySelectorAll('*').forEach(el => Array.from(el.attributes).forEach(a => { if (/^on/i.test(a.name) || /^\s*javascript:/i.test(a.value)) el.removeAttribute(a.name); }));
  return `<!DOCTYPE html><html lang="${esc(document.documentElement.lang || 'ar')}" dir="${esc(document.documentElement.dir || 'rtl')}"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><style>${pdfCss().replace(/<\/style/gi, '')}body{background:#fff;margin:0;padding:16px}#printarea{display:block!important}</style></head><body class="printing"><div id="printarea">${cp.outerHTML}</div></body></html>`;
}
const docShareToken = () => (location.hash.match(/^#\/s\/([0-9a-f-]{36})$/i) || [])[1];
const docShareUrl = token => location.origin + location.pathname + '#/s/' + token;
async function docShareCreate(node, kind, title, days) {
  const r = await db.rpc('doc_share_create', { p_company: S.cid, p_kind: kind || 'doc', p_title: title, p_html: docShareHtml(node), p_days: days || 7 });
  return Object.assign(r, { url: docShareUrl(r.token) });
}
// the outside party's view of a private link (no sign-in needed)
async function docShareView(token) {
  const app = $('#app') || document.body;
  app.innerHTML = `<div class="auth"><div class="card" style="max-width:980px;margin:16px auto"><div id="dsv" class="muted">${esc(tr('جارٍ التحميل…'))}</div></div></div>`;
  let r = null; try { r = await db.rpc('doc_share_get', { p_token: token }); } catch (e) { r = null; }
  const box = $('#dsv');
  if (!r || !r.ok) { box.innerHTML = `<h2>${esc(tr('الرابط غير صالح أو انتهت مدته'))}</h2><p class="muted">${esc(tr('اطلب من المرسل رابطا جديدا.'))}</p>`; return; }
  box.className = ''; box.innerHTML = `<div class="row" style="justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap"><div><b data-nt>${esc(r.title)}</b> <span class="small muted" data-nt>${esc(r.company || '')}</span></div>
    <span class="small muted">${esc(tr('متاح حتى'))} <span class="num">${esc(saT(r.expires_at))}</span></span></div>
    <iframe id="dsf" sandbox="" title="${esc(uT(r.title))}" style="width:100%;height:78vh;border:1px solid #ddd;border-radius:8px;margin-top:10px;background:#fff"></iframe>
    <p class="row" style="gap:8px;margin-top:10px"><button class="btn pri" id="dsp">${esc(tr('طباعة أو حفظ PDF'))}</button></p>`;
  // shown in a frame that runs no scripts; printed from a cleaned copy (no scripts, frames, handlers or javascript: links)
  const f = $('#dsf'); f.srcdoc = r.html;
  $('#dsp').onclick = () => { const n = dgSanitize(r.html); if (n) printWith(n, '@page{size:A4 portrait;margin:12mm}'); };
}
// pure-ish (tested in the browser tests): the printable part of a stored copy, without anything that could run
function dgSanitize(html) {
  const doc = new DOMParser().parseFromString(String(html || ''), 'text/html');
  doc.querySelectorAll('script,iframe,frame,object,embed,link,meta,base,form,style,template').forEach(x => x.remove());
  doc.querySelectorAll('*').forEach(el => Array.from(el.attributes).forEach(a => {
    if (/^on/i.test(a.name) || /^\s*(javascript|vbscript|data:text\/html)/i.test(a.value) || a.name === 'srcdoc') el.removeAttribute(a.name); }));
  const pa = doc.getElementById('printarea'), src = pa || doc.body; if (!src) return null;
  const n = document.createElement('div'); n.className = 'pdoc'; Array.from(src.childNodes).forEach(c => n.appendChild(document.importNode(c, true)));
  return n;
}

/* ----- message templates per document type and language: the company's words, filled with the document's facts ----- */
const MSG_TYPES = { invoice: 'فاتورة', quote: 'عرض سعر', order: 'أمر بيع', po: 'أمر شراء', statement: 'كشف حساب', progress: 'مستخلص', letter: 'خطاب', receipt: 'سند', reminder: 'تذكير بالسداد', general: 'رسالة عامة' };
let MSG_TPL = null;
async function msgTemplate(type) {
  if (!MSG_TPL || MSG_TPL.cid !== S.cid) MSG_TPL = { cid: S.cid, rows: await db.get('msg_templates', { company_id: 'eq.' + S.cid }).catch(() => []) };
  const lang = LANG === 'en' ? 'en' : 'ar';
  return MSG_TPL.rows.find(x => x.doc_type === type && x.lang === lang) || MSG_TPL.rows.find(x => x.doc_type === type) || null;
}
