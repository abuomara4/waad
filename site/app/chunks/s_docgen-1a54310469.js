void 's';
async function pdfFont() {   
if (pdfFont.done) return; pdfFont.done = true;
try {
const css = await (await fetch('https://fonts.googleapis.com/css2?family=IBM+Plex+Sans+Arabic:wght@400;600;700&display=swap', { signal: AbortSignal.timeout(6000) })).text(), out = [];
await Promise.all([...css.matchAll(/\/\*\s*(arabic|latin)\s*\*\/\s*(@font-face\s*\{[^}]*\})/g)].map(async ([, , f]) => { const u = /url\((https:\/\/fonts\.gstatic\.com\/[^)]+)\)/.exec(f); if (!u) return;
const b = await (await fetch(u[1], { signal: AbortSignal.timeout(6000) })).blob(), d = await new Promise((ok, no) => { const r = new FileReader(); r.onload = () => ok(r.result); r.onerror = no; r.readAsDataURL(b); }); out.push(f.replace(u[1], d)); }));
PDF_CSS = out.join('\n') + '\n' + pdfCss();
} catch (e) { pdfFont.done = false; }
}
function pdfBreaks(doc, H) {
const M = 45, top0 = doc.getBoundingClientRect().top, full = H - 2 * M, D = doc.ownerDocument, done = new Set(), yOf = e => e.getBoundingClientRect().top - top0, hOf = e => e.getBoundingClientRect().height;
const el = [...doc.querySelectorAll('tr,svg,img,h1,h2,h3,p,li,.kpi,.rvc,.rpai,.hb,.note,.row')].filter(e => !(e.closest('tr') && e.tagName !== 'TR') && !(e.tagName !== 'TR' && e.querySelector('table,svg.chart')) && !(e.parentElement.closest('.kpi,.rvc,.rpai,.hb,svg,p,li')));

const framed = e => { let b = null; for (let p = e.parentElement; p && p !== doc; p = p.parentElement) { if (p.closest('table,.tw')) return null; const c = getComputedStyle(p); if (['Top', 'Bottom', 'Left', 'Right'].some(s => parseFloat(c['border' + s + 'Width']) > 0 && c['border' + s + 'Style'] !== 'none') && hOf(p) <= full && !p.querySelector('table')) b = p; } return b; };
const mates = e => { const p = e.parentElement; if (!p || !/grid|flex/.test(getComputedStyle(p).display)) return [e]; const y = yOf(e); return [...p.children].filter(x => Math.abs(yOf(x) - y) < 3); };
const down = (e, gap) => mates(e).map(x => [x, (parseFloat(getComputedStyle(x).marginTop) || 0) + gap]).forEach(([x, m]) => { x.style.marginTop = m + 'px'; });
for (const e of el) {
const h0 = hOf(e); if (!h0) continue; const head = e.closest('thead'), b1 = head && head.parentElement.tBodies[0] && head.parentElement.tBodies[0].rows[0];
const h = /^H[123]$/.test(e.tagName) ? h0 + 110 : h0 + (b1 ? hOf(b1) + 4 : 0);   
if (h > full) { breakLines(e, H, M, top0); continue; }   
const y = yOf(e), p = Math.floor(y / H), lim = (p + 1) * H - M, first = p * H + M, to = y + h > lim ? (p + 1) * H + M : p > 0 && y < first - 1 ? first : 0; if (!to) continue;
const gap = Math.ceil(to - y), fr = e.tagName === 'TR' ? null : framed(e);
if (fr && yOf(fr) < to) { down(fr, Math.ceil(to - yOf(fr))); continue; }
if (head) { const w = e.closest('.tw') || e.closest('table'), g = D.createElement('div'); g.style.height = gap + 'px'; w.before(g); }
else if (e.tagName === 'TR') { const tb = e.closest('table'), hd = tb.tHead && tb.tHead.rows[0], z = +tb.style.zoom || 1, g = D.createElement('tr'); g.innerHTML = `<td colspan="${[...e.cells].reduce((a, x) => a + x.colSpan, 0)}" style="border:0;padding:0;height:${gap / z}px;background:#fff"></td>`; e.before(g);
if (hd && e.closest('tbody') && !done.has(e)) { const c = hd.cloneNode(true); g.after(c); } }
else if (e.tagName.toLowerCase() === 'svg' || e.tagName === 'IMG') { const g = D.createElement('div'); g.style.height = gap + 'px'; e.before(g); }
else down(e, gap);
done.add(e); } }
function breakLines(e, H, M, top0) {
const D = e.ownerDocument, w = D.createTreeWalker(e, 4), nodes = []; while (w.nextNode()) if (w.currentNode.data.trim()) nodes.push(w.currentNode);
for (let nd of nodes) for (let from = 0, turn = 0; turn < 400; turn++) {
const r = D.createRange(), box = k => { r.setStart(nd, k); r.setEnd(nd, k + 1); return r.getBoundingClientRect(); }, len = nd.data.length; let hit = -1, to = 0;
for (let k = from; k < len; k += 12) { const q = box(k); if (!q.height) continue; const p = Math.floor((q.top - top0) / H), lim = (p + 1) * H - M; if (q.bottom - top0 > lim) { hit = k; to = (p + 1) * H + M; break; } }
if (hit < 0) break;
const y = box(hit).top; let k = hit; while (k > from && box(k - 1).top > y - 2) k--;   
const g = D.createElement('span'); g.style.cssText = `display:block;height:${Math.max(0, Math.ceil(to - (y - top0)))}px`; const rest = nd.splitText(k); rest.parentNode.insertBefore(g, rest); nd = rest; from = 1; } }
async function pdfPages(node) {

const doc = node.cloneNode(true); if (LANG === 'en') trWalk(doc);   
let W = PDF_W, H = PDF_H;
const lay = (w, h) => { W = w; H = h; return paperFrame(doc, w, pa => {
doc.style.padding = '45px'; doc.style.boxSizing = 'border-box'; doc.style.width = w + 'px'; if (!paperFit(doc, w !== PDF_W || doc.classList.contains('dl') || !!doc.querySelector('.dl,.a4'))) return null;
if (typeof dlPages === 'function') dlPages(doc);   
if (!doc.classList.contains('dl')) pdfBreaks(doc, h);
const n = Math.max(1, Math.ceil((doc.getBoundingClientRect().height - 46) / h));   
if (n > 80) throw new Error(tr('المستند طويل جدا لملف PDF، صدّره Excel أو اطبعه'));
return { n, html: new XMLSerializer().serializeToString(pa) }; }); };
let r = doc.dataset && doc.dataset.land ? null : await lay(PDF_W, PDF_H); if (!r) { paperReset(doc); r = await lay(PDF_H, PDF_W); }   
const n = r.n, html = r.html;
const dir = document.documentElement.dir || 'rtl', lang = document.documentElement.lang || 'ar';
const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="${W}" height="${n * H}"><foreignObject x="0" y="0" width="100%" height="100%"><body xmlns="http://www.w3.org/1999/xhtml" class="printing" dir="${dir}" lang="${lang}" style="margin:0;background:#fff;color:#111"><style><![CDATA[${pdfCss().replace(/<\/style/gi, '').replace(/]]>/g, '')}]]></style>${html}</body></foreignObject></svg>`;
const img = new Image(); img.src = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(svg);
await img.decode();
const k = 2, out = [];
for (let i = 0; i < n; i++) {
const c = document.createElement('canvas'); c.width = W * k; c.height = H * k; const g = c.getContext('2d');
g.fillStyle = '#fff'; g.fillRect(0, 0, c.width, c.height); g.drawImage(img, 0, i * H, W, H, 0, 0, c.width, c.height);
const pp = typeof printPrefs === 'function' ? printPrefs() : {};   
if (pp.wm && pp.label) { g.save(); g.translate(c.width / 2, c.height / 2); g.rotate(-Math.PI / 6); g.fillStyle = 'rgba(185,28,28,0.12)'; g.font = `bold ${Math.round(c.width / 7)}px Arial, sans-serif`; g.textAlign = 'center'; g.textBaseline = 'middle'; g.fillText(pp.label, 0, 0); g.restore(); }
const b64 = c.toDataURL('image/jpeg', 0.86).split(',')[1];   
out.push({ w: c.width, h: c.height, data: Uint8Array.from(atob(b64), ch => ch.charCodeAt(0)) });
}
return out;
}
async function pdfBlob(nodes, title) {
if (typeof ADMIN_SITE !== 'undefined') await pdfFont();
const all = []; for (const nd of [].concat(nodes)) all.push(...await pdfPages(nd));
return PP.pdfFromJpegs(all, title);
}
async function pdfSave(nodes, name) {
try { const b = await pdfBlob(nodes, name); anSave(b, (name || 'waad') + '.pdf'); return b; }
catch (e) { if (/طويل جدا/.test(e.message)) { toast(e.message); return null; }
toast(tr('تعذر إنشاء PDF في هذا المتصفح، تفتح نافذة الطباعة: اختر «حفظ بصيغة PDF»'));
const n = [].concat(nodes); if (n.length === 1) printWith(n[0], '@page{size:A4 portrait;margin:12mm}'); return null; }
}
function docShareHtml(node) {
const cp = node.cloneNode(true); cp.querySelectorAll('script,button,input,select,textarea,.btn').forEach(x => x.remove());
cp.querySelectorAll('*').forEach(el => Array.from(el.attributes).forEach(a => { if (/^on/i.test(a.name) || /^\s*javascript:/i.test(a.value)) el.removeAttribute(a.name); }));
return `<!DOCTYPE html><html lang="${esc(document.documentElement.lang || 'ar')}" dir="${esc(document.documentElement.dir || 'rtl')}"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><style>${pdfCss().replace(/<\/style/gi, '')}body{background:#fff;margin:0;padding:16px}#printarea{display:block!important}</style></head><body class="printing"><div id="printarea">${cp.outerHTML}</div></body></html>`;
}
const docShareUrl = token => location.origin + location.pathname + '#/s/' + token;
async function docShareCreate(node, kind, title, days) {
const r = await db.rpc('doc_share_create', { p_company: S.cid, p_kind: kind || 'doc', p_title: title, p_html: docShareHtml(node), p_days: days || 7 });
return Object.assign(r, { url: docShareUrl(r.token) });
}
async function msgTemplate(type) {
if (!MSG_TPL || MSG_TPL.cid !== S.cid) MSG_TPL = { cid: S.cid, rows: await db.get('msg_templates', { company_id: 'eq.' + S.cid }).catch(() => []) };
const lang = LANG === 'en' ? 'en' : 'ar';
return MSG_TPL.rows.find(x => x.doc_type === type && x.lang === lang) || MSG_TPL.rows.find(x => x.doc_type === type) || null;
}
