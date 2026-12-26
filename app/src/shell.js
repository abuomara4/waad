'use strict';
/* ===== inside the iPhone / Android app (mobile/): what a web view cannot do alone =====
   A web view ignores a file link (blob:), window.print() and window.open('') without a word, so every export, payslip and printout
   did nothing there. The app's own plugin WaadShell (mobile/ios/native, mobile/android/native) saves, shows and prints; here the
   page's ordinary calls are led to it, so no screen has to know about the app. In a browser nothing below changes anything. */
// pure (tested: app/tests/shell_test.js). What a link does in the app: 'file' (save it), 'show' (open the file on the screen),
// 'outside' (the phone's browser: another folder of our own host, e.g. the website), 'in' (a screen of the system) or '' (leave it alone)
function shellPlan(href, o) {
  const h = String(href || '');
  if (/^(blob|data):/i.test(h)) return o.download ? 'file' : 'show';
  let u; try { u = new URL(h, o.page); } catch (e) { return ''; }
  const p = new URL(o.page), dir = x => x.replace(/[^/]*$/, '');
  if (u.origin !== p.origin || !/^https?:$/.test(u.protocol)) return '';   // another host, tel:, mailto:, WhatsApp: the app opens them itself
  if (o.download) return 'file';
  return u.pathname === p.pathname || u.pathname === dir(p.pathname) ? 'in' : 'outside';
}
// a file name every phone takes: no path, no control characters, an ending the phone knows
function shellName(name, mime) {
  const EXT = { 'application/pdf': 'pdf', 'image/png': 'png', 'image/jpeg': 'jpg', 'image/webp': 'webp', 'image/gif': 'gif', 'text/csv': 'csv', 'text/calendar': 'ics', 'application/json': 'json', 'application/zip': 'zip', 'application/xml': 'xml', 'text/xml': 'xml',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet': 'xlsx', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document': 'docx' };
  let n = String(name || '').replace(/[\u0000-\u001f\u200e\u200f\u202a-\u202e\u2066-\u2069]/g, '').replace(/[\\/:*?"<>|]+/g, '-').replace(/^[.\s]+|[.\s]+$/g, '') || 'waad';
  const ext = EXT[String(mime || '').split(';')[0].trim().toLowerCase()];
  if (!/\.[a-z0-9]{1,5}$/i.test(n) && ext) n += '.' + ext;
  const m = /^(.*?)(\.[a-z0-9]{1,5})?$/i.exec(n); return m[1].slice(0, 80) + (m[2] || '');
}
// a link that opened the app (sa.waad.app://open#/requests, or the system's own address once the domain is linked): a screen's route and
// a company code are taken, everything else is dropped. A link of our own address that carries a token (a password e-mail, a private
// link) belongs in the browser, as without the app: { outside }. Returns { hash, search }, { outside } or null
function shellDeep(url, page, scheme) {
  let u; try { u = new URL(String(url)); } catch (e) { return null; }
  const p = new URL(page), own = u.protocol === scheme + ':', web = u.origin === p.origin && u.pathname.replace(/[^/]*$/, '') === p.pathname.replace(/[^/]*$/, '');
  if (!own && !(web && u.protocol === 'https:')) return null;
  if (/(token|error|error_code|code|type)=/i.test(u.hash) || /&/.test(u.hash) || /\/[0-9a-f]{32,}(\/|\?|$)/i.test(u.hash)) return web ? { outside: u.href } : null;
  const hash = (/^#\/[\w-]+(\/[\w-]+)*(?=\?|$)/.exec(u.hash) || [''])[0], c = u.searchParams.get('c'), search = c && /^[A-Za-z0-9]{4,10}$/.test(c) ? '?src=app&c=' + c.toUpperCase() : '';
  return hash || search ? { hash, search } : null;
}
const shellNative = () => { try { return !!(window.Capacitor && typeof Capacitor.isNativePlatform === 'function' && Capacitor.isNativePlatform()); } catch (e) { return false; } };
const shellPlugin = () => (shellNative() && Capacitor.Plugins && Capacitor.Plugins.WaadShell) || null;
async function shellFile(src, name, show) {
  const sp = shellPlugin();
  try {
    const blob = src instanceof Blob ? src : /^data:/i.test(src) ? shellDataBlob(src) : await (await fetch(src)).blob();
    const file = shellName(name, blob.type);
    if (!sp) {   // an app from before the plugin: the phone's share sheet, else say so
      const f = new File([blob], file, { type: blob.type || 'application/octet-stream' });
      if (navigator.canShare && navigator.canShare({ files: [f] })) return await navigator.share({ files: [f] }).catch(() => {});
      return toast(tr('حدّث تطبيق وعد من المتجر لحفظ الملفات على جوالك'));
    }
    const r = await sp.file({ name: file, data: await blobB64(blob), show: !!show });
    if (r && r.saved === 'downloads') toast(tr('حُفظ الملف في «التنزيلات»') + ': ' + file);
  } catch (e) { toast(tr('تعذّر فتح الملف على هذا الجوال')); }
}
function shellDataBlob(u) {
  const [, type, b64, body] = /^data:([^,]*?)(;base64)?,([\s\S]*)$/i.exec(u), s = b64 ? atob(body) : unescape(encodeURIComponent(decodeURIComponent(body)));
  return new Blob([Uint8Array.from(s, c => c.charCodeAt(0))], { type: type || 'text/plain' });
}
function shellStart() {
  if (!shellNative() || shellStart.on) return; shellStart.on = true;
  const sp = shellPlugin(), scheme = 'sa.waad.app', page = () => location.href.split('#')[0];
  // the page's content rules do not let it fetch a blob: address, so the blobs it makes are remembered until it lets them go
  const blobs = new Map(), mk = URL.createObjectURL.bind(URL), rm = URL.revokeObjectURL.bind(URL);
  URL.createObjectURL = b => { const u = mk(b); if (b instanceof Blob) blobs.set(u, b); return u; };
  URL.revokeObjectURL = u => { rm(u); blobs.delete(u); };
  const take = (href, name, show) => shellFile(blobs.get(href) || href, name, show);
  const outside = url => { if (sp) sp.openOutside({ url }).catch(() => toast(tr('تعذّر فتح الصفحة'))); else realOpen(url, '_blank'); };
  // true = handled here, the web view must not see it
  const link = a => {
    const raw = a.getAttribute('href'); if (!raw || raw === '#') return false;
    const plan = shellPlan(a.href, { page: page(), download: a.hasAttribute('download') });
    if (plan === 'file' || plan === 'show') { take(a.href, a.getAttribute('download'), plan === 'show'); return true; }
    // a new tab on another site: sent straight to the phone, since a web view drops one that no finger has just pressed for (after a save, say)
    if (plan === 'outside' || (!plan && a.target === '_blank' && /^https:/i.test(a.href))) { outside(a.href); return true; }
    if (plan === 'in' && a.target === '_blank') { location.hash = new URL(a.href).hash; return true; }
    return false;
  };
  const realClick = HTMLAnchorElement.prototype.click;
  HTMLAnchorElement.prototype.click = function () { if (this.isConnected && !this.hasAttribute('download')) return realClick.call(this); if (!link(this)) realClick.call(this); };
  // after the page's own handlers (they may stop the click or fill the address)
  window.addEventListener('click', e => { const a = e.target && e.target.closest && e.target.closest('a[href]'); if (a && !e.defaultPrevented && link(a)) e.preventDefault(); });
  // window.open: a file is shown, a screen opens here, the rest goes out; window.open('') gets a stand-in that takes the address later
  const realOpen = window.open.bind(window);
  const go = url => { const plan = shellPlan(url, { page: page() });
    if (plan === 'show') take(url, '', true); else if (plan === 'in') location.hash = new URL(url, page()).hash; else if (plan === 'outside' || /^https:/i.test(url)) outside(new URL(url, page()).href); else realOpen(url, '_blank'); };
  window.open = url => { const w = { closed: false, opener: null, focus() {}, close() { this.closed = true; } };
    Object.defineProperty(w, 'location', { get: () => ({ get href() { return ''; }, set href(u) { go(String(u)); }, replace: u => go(String(u)), assign: u => go(String(u)) }), set: u => go(String(u)) });
    if (url && String(url) !== 'about:blank') go(String(url)); return w; };
  // window.print: the phone's print sheet (also «save as PDF»); the page keeps its print layout until the sheet closes
  // the web view says «afterprint» as soon as it has drawn the first preview; changing the paper size or direction in the sheet draws
  // again, and by then the page would have been back to the screen: only our own end counts
  let job = false; for (const n of ['beforeprint', 'afterprint']) window.addEventListener(n, e => { if (job && e.isTrusted) e.stopImmediatePropagation(); }, true);
  window.print = () => {
    const css = [...document.querySelectorAll('style')].map(s => /@page[^{]*\{[^}]*\}/.exec(s.textContent)).filter(Boolean).pop(), end = () => { job = false; window.dispatchEvent(new Event('afterprint')); };
    if (!sp) { end(); return toast(tr('حدّث تطبيق وعد من المتجر للطباعة من جوالك')); }
    window.dispatchEvent(new Event('beforeprint')); job = true;
    sp.print({ name: document.title || 'وعد', landscape: !!css && /landscape/.test(css[0]) }).catch(() => toast(tr('الطباعة غير متاحة على هذا الجوال'))).then(end);
  };
  // the clock and battery stay readable on both themes
  const dark = () => { const t = document.documentElement.dataset.theme; return t ? t === 'dark' : matchMedia('(prefers-color-scheme:dark)').matches; };
  const bar = () => { if (sp && sp.bar) sp.bar({ dark: dark() }).catch(() => {}); };
  bar(); new MutationObserver(bar).observe(document.documentElement, { attributes: true, attributeFilter: ['data-theme'] });
  matchMedia('(prefers-color-scheme:dark)').addEventListener('change', bar);
  // links that open the app
  const app = Capacitor.Plugins && Capacitor.Plugins.App, deep = url => { const d = shellDeep(url, location.href, scheme); if (!d) return; if (d.outside) return outside(d.outside);
    if (d.search) location.replace(page().split('?')[0] + d.search + (d.hash || location.hash)); else location.hash = d.hash; };
  if (app && app.addListener) { app.addListener('appUrlOpen', e => deep(e && e.url));
    let first = true; try { first = !sessionStorage.getItem('waad.launch'); sessionStorage.setItem('waad.launch', '1'); } catch (e) { /* no storage */ }
    if (first && app.getLaunchUrl) app.getLaunchUrl().then(r => r && r.url && deep(r.url)).catch(() => {}); }
}
shellStart();
