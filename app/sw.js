// Waad service worker — makes the system installable and fast on repeat visits.
// It ONLY ever touches same-origin static assets and the app shell. It never caches API
// calls (Supabase is cross-origin in production; and we also skip /rest, /auth, /mock).
const V = 'waad-v9';
const SHELL = ['./', './index.html', './manifest.webmanifest', './icon-192.png', './icon-512.png', './icon-maskable-512.png', './icon-180.png'];
self.addEventListener('install', e => { e.waitUntil(caches.open(V).then(c => c.addAll(SHELL)).then(() => self.skipWaiting())); });
// the parts (chunks/<name>-<hash>.js) of builds no longer in use are deleted: a build's page names its own in WAAD_CHUNKS, so every
// saved chunks/ file it does not name is from an older build (review 2026-12-15: they piled up in the one cache until V changed)
const chunksOf = html => { const m = String(html).match(/const WAAD_CHUNKS = (\{[^}]*\});/); try { return m ? Object.values(JSON.parse(m[1])) : null; } catch (_) { return null; } };
const prune = html => { const keep = chunksOf(html); if (!keep) return Promise.resolve();
  const want = new Set(keep.map(u => new URL(u, self.registration.scope).href));
  return caches.open(V).then(c => c.keys().then(rs => Promise.all(rs.filter(r => /\/chunks\/[^/]+\.js$/.test(new URL(r.url).pathname) && !want.has(r.url.split('?')[0])).map(r => c.delete(r))))); };
self.addEventListener('activate', e => { e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k !== V).map(k => caches.delete(k))))
  .then(() => caches.match('./index.html')).then(c => c ? c.text().then(prune) : null).catch(() => {}).then(() => self.clients.claim())); });
self.addEventListener('fetch', e => {
  const req = e.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);
  if (url.origin !== location.origin) return;              // Supabase and any cross-origin: untouched
  if (/\/(rest|auth|mock|rpc)(\/|$)/.test(url.pathname)) return;   // same-origin API (test env): never cache data
  // only the app itself is the shell: opening a PDF, a picture or another page here goes to the network untouched (security review
  // WAD-22: a PDF opened in the window was saved as the app's home page)
  const scope = new URL(self.registration.scope).pathname, shell = url.pathname === scope || url.pathname === scope + 'index.html';
  if (req.mode === 'navigate' && !shell) return;
  if (req.mode === 'navigate') {
    // the app HTML: the saved copy opens at once (no 3 MB download before the first screen); the new copy is fetched alongside
    // and saved for the next opening, and when its build differs from the one on screen the page is told (bar «تحديث الآن»)
    const cached = caches.match('./index.html');
    const net = fetch(req).then(r => ({ r, keep: r.ok ? r.clone() : null, peek: r.ok ? r.clone() : null }));
    e.respondWith(cached.then(c => c ? c.clone() : net.then(x => x.r)).catch(() => caches.match('./index.html')));   // a copy: the saved one is read again below
    e.waitUntil(net.then(x => { if (!x.keep) return;
      const id = s => (String(s).match(/name="waad-build" content="(\w+)"/) || [])[1];
      // kept only when it is the app's own page (an HTML answer carrying the build id), never an error page or another file
      const html = /text\/html/.test(x.keep.headers.get('content-type') || '');
      return Promise.all([cached.then(c => c ? c.text() : '').catch(() => ''), x.peek.text()]).then(([o, n]) => {
        if (!html || !id(n)) return;
        return caches.open(V).then(c => c.put('./index.html', x.keep)).then(() => prune(n)).catch(() => {}).then(() => {
        if (o && id(o) && id(n) && id(o) !== id(n)) return new Promise(r => setTimeout(r, 1500))   // the page that just opened is listening by then
          .then(() => self.clients.matchAll({ type: 'window', includeUncontrolled: true })).then(cs => cs.forEach(c => c.postMessage({ t: 'waad-update' })));
        });
      });
    }).catch(() => {}));
    return;
  }
  if (/\.(png|jpg|jpeg|webp|svg|ico|js|css|webmanifest|woff2?)$/.test(url.pathname) || /\/face\/[\d.]+\/[^/]+$/.test(url.pathname)) {   // static assets: cache-first; 0362: the face models (a new version = a new folder)
    e.respondWith(caches.match(req).then(c => c || fetch(req).then(r => { if (r.ok) { const cp = r.clone(); caches.open(V).then(cc => cc.put(req, cp)); } return r; })));
  }
});
// notifications sent by the notify job (0106): show them, and open the right page when tapped
self.addEventListener('push', e => {
  let d = {}; try { d = e.data ? e.data.json() : {}; } catch (_) { d = { title: 'وعد', body: e.data ? e.data.text() : '' }; }
  // 0339: a financial document waiting for approval gets an «اعتماد» button: it opens the document with the approve button ready
  // (the decision itself is taken inside Waad, signed in, so two-step verification and the company's rules still apply)
  const appr = /^#\/docappr\?appr=/.test(d.url || '');
  e.waitUntil(self.registration.showNotification(d.title || 'وعد', { body: d.body || '', tag: d.tag, icon: './icon-192.png', badge: './icon-192.png', dir: 'rtl', lang: 'ar', data: { url: d.url || '#/home' },
    actions: appr ? [{ action: 'ok', title: 'اعتماد' }, { action: 'open', title: 'عرض' }] : [] }));
});
self.addEventListener('notificationclick', e => {
  e.notification.close();
  const u0 = (e.notification.data && e.notification.data.url) || '', url = new URL('./' + u0 + (e.action === 'ok' && /^#\/docappr\?appr=/.test(u0) ? '&do=ok' : ''), self.registration.scope).href;
  e.waitUntil(self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then(cs => {
    for (const c of cs) if (c.url.startsWith(self.registration.scope)) { c.navigate(url).catch(() => {}); return c.focus(); }
    return self.clients.openWindow(url);
  }));
});
