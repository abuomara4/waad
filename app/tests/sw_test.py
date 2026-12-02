"""python3 app/tests/sw_test.py (needs Playwright; run after python3 app/build.py) — the installed app opens from its saved copy, fetches the new build alongside, and shows «تحديث الآن» when it changed.
Serves a copy of the built app on localhost; the page is pointed at a dead Supabase address so nothing goes out."""
import os, shutil, subprocess, sys, time, glob, tempfile
from playwright.sync_api import sync_playwright
W = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..')); T = tempfile.mkdtemp(prefix='waad-sw-'); PORT = 8765
os.makedirs(os.path.join(T, 'chunks'))
shutil.copy(os.path.join(W, 'app/waad-app.html'), os.path.join(T, 'index.html'))
shutil.copy(os.path.join(W, 'app/sw.js'), T)
for f in glob.glob(os.path.join(W, 'site/app/*.png')) + glob.glob(os.path.join(W, 'site/app/*.webmanifest')): shutil.copy(f, T)
for f in glob.glob(os.path.join(W, 'app/chunks/*.js')): shutil.copy(f, os.path.join(T, 'chunks'))
srv = subprocess.Popen([sys.executable, '-m', 'http.server', str(PORT)], cwd=T, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL); time.sleep(1)
res = []
def ok(c, n): res.append(c); print(('PASS ' if c else 'FAIL ') + n, flush=True)
try:
    with sync_playwright() as p:
        b = p.chromium.launch(); ctx = b.new_context()
        ctx.add_init_script("window.WAAD_CONFIG = { url: 'http://127.0.0.1:9', key: 'x' };")
        pg = ctx.new_page(); errs = []; pg.on('pageerror', lambda e: errs.append(str(e)))
        pg.goto(f'http://localhost:{PORT}/')
        pg.wait_for_timeout(3000); pg.reload(); pg.wait_for_timeout(2500)
        ok(pg.evaluate("!!navigator.serviceWorker.controller"), 'the service worker controls the page')
        old = pg.evaluate("document.querySelector('meta[name=waad-build]').content")
        # a new build on the server
        h = open(os.path.join(T, 'index.html'), encoding='utf-8').read().replace('content="%s"' % old, 'content="newbuild0001"').replace('<title>', '<title>NEWVERSION ')
        open(os.path.join(T, 'index.html'), 'w', encoding='utf-8').write(h)
        pg.reload(); pg.wait_for_timeout(500)
        ok(pg.evaluate("document.querySelector('meta[name=waad-build]').content") == old, 'the next opening is the saved copy (instant), not a fresh download')
        try: pg.wait_for_selector('#updbar', timeout=15000); bar = True
        except Exception: bar = False
        ok(bar and 'تحديث الآن' in pg.inner_text('#updbar'), 'the page is told a new version is ready («تحديث الآن»)')
        if bar: pg.click('#updbar button'); pg.wait_for_timeout(2500)
        ok(pg.evaluate("document.querySelector('meta[name=waad-build]').content") == 'newbuild0001', 'updating loads the new version')
        # the forms library chunk loads on demand and is kept for offline use
        ok(pg.evaluate("needChunk('forms').then(() => typeof FORM_LIB !== 'undefined' && FORM_LIB.length > 300)"), 'the forms library loads on demand (370 forms)')
        ok(pg.evaluate("needChunk('akb').then(() => typeof AKB !== 'undefined' && AKB.length > 100)"), "Rasheed's knowledge loads on demand")
        srv.terminate(); srv.wait(); pg.wait_for_timeout(500)
        pg.reload(); pg.wait_for_timeout(2000)
        ok('newbuild0001' == pg.evaluate("document.querySelector('meta[name=waad-build]').content"), 'with the server down the app still opens from the saved copy (offline)')
        ok(not [e for e in errs if 'Failed to fetch' not in e and 'NetworkError' not in e], 'no page errors: ' + '; '.join(errs)[:300])
        b.close()
finally:
    if srv.poll() is None: srv.terminate()
print('%d passed, %d failed' % (sum(res), len(res) - sum(res))); sys.exit(0 if all(res) else 1)
