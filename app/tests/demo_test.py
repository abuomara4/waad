"""python3 app/tests/demo_test.py (needs Playwright; run after python3 app/build.py) — the public demo without sign-up:
it opens on the recorded sample company, every main screen shows its data, saving says «نسخة تجريبية», and nothing at all
is sent anywhere but the demo's own files (no database, no Supabase)."""
import os, shutil, subprocess, sys, time, glob, tempfile
from playwright.sync_api import sync_playwright
W = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..')); T = tempfile.mkdtemp(prefix='waad-demo-'); PORT = 8766
os.makedirs(os.path.join(T, 'chunks'))
shutil.copy(os.path.join(W, 'app/waad-demo.html'), os.path.join(T, 'index.html'))
shutil.copy(os.path.join(W, 'site/demo/demo-data.json'), T)
for f in glob.glob(os.path.join(W, 'app/chunks/*.js')): shutil.copy(f, os.path.join(T, 'chunks'))
srv = subprocess.Popen([sys.executable, '-m', 'http.server', str(PORT)], cwd=T, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL); time.sleep(1)
res = []
def ok(c, n): res.append(bool(c)); print(('PASS ' if c else 'FAIL ') + n, flush=True)
try:
    with sync_playwright() as p:
        b = p.chromium.launch(); ctx = b.new_context(viewport={'width': 1280, 'height': 860})
        local = lambda u: u.startswith('http://localhost:%d/' % PORT) or u.startswith('data:') or u.startswith('blob:')
        fonts = lambda u: u.startswith('https://fonts.googleapis.com/') or u.startswith('https://fonts.gstatic.com/')   # the system's own fonts (no data in them)
        outside = []; ctx.on('request', lambda r: (not local(r.url) and not fonts(r.url)) and outside.append(r.url))
        ctx.route('**/*', lambda r: r.continue_() if local(r.request.url) else r.abort())
        pg = ctx.new_page(); errs = []; pg.on('pageerror', lambda e: errs.append(str(e)))
        pg.goto('http://localhost:%d/' % PORT); pg.wait_for_selector('#nav', timeout=20000)
        ok('نسخة تجريبية' in pg.inner_text('.demobar') and 'اطلب تجربة' in pg.inner_text('.demobar'), 'demo: opens signed in on the sample company, with the demo bar')
        for h, want in [('#/employees', 'tr[data-row]'), ('#/sales', 'tr[data-row]'), ('#/items', 'tr[data-row]'), ('#/payroll', 'tr[data-row]'), ('#/projects', 'tr[data-row]'), ('#/requests', 'tr[data-row]')]:
            pg.evaluate("h => location.hash = h", h);
            try: pg.wait_for_selector('#page ' + want, timeout=8000); shown = True
            except Exception: shown = False
            ok(shown and pg.locator('#page .err').count() == 0, 'demo: «%s» shows the sample data' % h)
        # the recorded company's trial has a date (10 Dec 2026 + 14 days locked the whole demo on 25 Dec): a year on it must still open
        fut = ctx.new_page(); fut.clock.set_fixed_time(time.time() * 1000 + 400 * 864e5); fut.goto('http://localhost:%d/' % PORT); fut.wait_for_selector('#nav', timeout=20000); fut.evaluate("location.hash = '#/employees'")
        try: fut.wait_for_selector('#page tr[data-row]', timeout=8000); later = True
        except Exception: later = False
        ok(later, 'demo: still open 400 days from now (no trial end)'); fut.close()
        # a record opened from a list (its details come from the recorded rows when that exact call was not recorded)
        pg.evaluate("location.hash = '#/employees'"); pg.wait_for_selector('#page tr[data-row]'); pg.locator('#page tr[data-row]').nth(1).click(); pg.wait_for_timeout(1500)
        ok(pg.locator('#page .err').count() == 0, 'demo: opening an employee from the list shows the record')
        # saving: the demo says so and nothing is stored
        pg.evaluate("document.getElementById('dlg').open && document.getElementById('dlg').close()"); pg.evaluate("location.hash = '#/promos'"); pg.wait_for_selector('#pnew'); pg.click('#pnew'); pg.wait_for_selector('#dlg[open] input[name=name]')
        pg.fill('#dlg input[name=name]', 'عرض'); pg.fill('#dlg input[name=pct]', '10'); pg.click('#mok'); pg.wait_for_timeout(800)
        ok('نسخة تجريبية' in pg.inner_text('#dlg'), 'demo: saving shows «نسخة تجريبية»')
        pg.keyboard.press('Escape')
        # the visitor's real session (same website) is never read or changed
        pg.evaluate("localStorage.setItem('waad.session', JSON.stringify({ access_token: 'real' }))"); pg.reload(); pg.wait_for_selector('#nav')
        ok(pg.evaluate("localStorage.getItem('waad.session')") == '{"access_token":"real"}' and pg.evaluate("S.session.access_token") == 'demo', "demo: the visitor's own sign-in on the site is left alone")
        # English works the same
        pg.evaluate("localStorage.setItem('waad.demo.waad.lang', JSON.stringify('en'))"); pg.reload(); pg.wait_for_selector('#nav'); pg.wait_for_timeout(800)
        ok('Demo' in pg.inner_text('.demobar') or 'sample' in pg.inner_text('.demobar').lower(), 'demo: in English too')
        # clickjacking: put inside another site's frame, the page takes the whole window instead of showing in the frame
        fr = ctx.new_page(); fr.set_content('<h1>other site</h1><iframe src="http://localhost:%d/" width="800" height="600"></iframe>' % PORT)
        fr.wait_for_timeout(2500)
        broke = fr.url.startswith('http://localhost:%d/' % PORT)   # browsers that allow it: the page took the whole window
        hidden = broke or any(f != fr.main_frame and f.evaluate("getComputedStyle(document.documentElement).display") == 'none' for f in fr.frames)
        ok(hidden, 'clickjacking: inside another site\'s frame the system shows nothing to click (hidden, or it takes the whole window)'); fr.close()
        ok(not outside, 'demo: nothing is sent outside the demo files · ' + ', '.join(sorted(set(outside)))[:300])
        ok(not errs, 'demo: no page errors · ' + '; '.join(errs)[:300])
        b.close()
finally: srv.terminate()
print('%d passed, %d failed' % (sum(res), len(res) - sum(res))); sys.exit(0 if all(res) else 1)
