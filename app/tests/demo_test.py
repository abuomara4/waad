"""python3 app/tests/demo_test.py (needs Playwright; run after python3 app/build.py) — the public demo without sign-up:
it opens on the recorded sample company, EVERY screen of the menu opens a page (a release with new screens
re-records the demo: site/screens.py with DEMO_OUT), saving says «نسخة تجريبية», and nothing at all is sent anywhere but the demo's own files (no database, no Supabase)."""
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
        # the dashboards: four figures, then the charts, then the other figures; large amounts in short, the ring's total inside its hole
        pg.evaluate("location.hash = '#/dash/exec'"); pg.wait_for_selector('#dsec .dc svg.chart', timeout=8000)
        ok(pg.evaluate("(() => { const s = document.querySelector('#dsec .ansec'), k = [...s.children].map(x => x.className); return s.querySelectorAll('.dk .kpi').length === 4 && k.indexOf('dc') === k.indexOf('grid dk') + 1 && k.lastIndexOf('grid') > k.indexOf('dc'); })()"), 'dashboard: four figures, the charts, then the other figures')
        ok(pg.evaluate("(() => { const c = s => s.replace(/[\\u2066-\\u2069\\u00a0\\u20c1 ]/g, ''); return [c(moneyS(12378000)), c(moneyS(729000)), c(moneyS(999900)), c(moneyS(-152100)), moneyS(99999.5) === money(99999.5), moneyS(null)].join('|'); })()") == '12.4مليون|729ألف|1.0مليون|-152ألف|true|—', 'dashboard: large amounts in short, below 100,000 in full')
        ok(pg.evaluate("""(() => { const was = document.body.style.fontFamily, bad = [];
          for (const f of [was, 'Verdana, "DejaVu Sans"', 'monospace']) for (const v of [4126e5, 126e5, 9e4, 4126e8]) { document.body.style.fontFamily = f;
            const d = document.createElement('div'); d.innerHTML = donut([{ label: 'أ', v }, { label: 'ب', v: v / 4 }], x => money(x)); document.body.append(d);
            const w = d.querySelector('svg text').getBBox().width; d.remove(); if (w > 90) bad.push([f, v, Math.round(w)]); }
          document.body.style.fontFamily = was; return bad; })()""") == [], 'dashboard: the ring\'s total stays inside the ring, also in wide fonts')
        lctx = b.new_context(viewport={'width': 1280, 'height': 860}); lctx.route('**/*', lambda r: r.continue_() if local(r.request.url) else r.abort())
        for lc, want in (('en', 'Home'), ('ur', 'ہوم'), ('zh', '首页')):
            lp = lctx.new_page(); lp.goto('http://localhost:%d/?lang=%s' % (PORT, lc)); lp.wait_for_selector('#nav', timeout=20000)
            try: lp.wait_for_function("w => document.querySelector('#nav').innerText.includes(w)", arg=want, timeout=8000); shown = True
            except Exception: shown = False
            ok(shown, 'demo: ?lang=%s opens it in that language' % lc); lp.close()
        lctx.close()
        # the recorded company's trial has a date (10 Dec 2026 + 14 days locked the whole demo on 25 Dec): a year on it must still open
        fctx = b.new_context(viewport={'width': 1280, 'height': 860}); fctx.route('**/*', lambda r: r.continue_() if local(r.request.url) else r.abort())   # its own context: the clock is the context's
        fut = fctx.new_page(); fut.clock.set_fixed_time(time.time() * 1000 + 400 * 864e5); fut.goto('http://localhost:%d/' % PORT); fut.wait_for_selector('#nav', timeout=20000); fut.evaluate("location.hash = '#/employees'")
        try: fut.wait_for_selector('#page tr[data-row]', timeout=8000); later = True
        except Exception: later = False
        ok(later, 'demo: still open 400 days from now (no trial end)'); fctx.close()
        # the months pass and the recording stays: screens of a month or a day open on a later date too
        lctx = b.new_context(viewport={'width': 1280, 'height': 860}); lctx.route('**/*', lambda r: r.continue_() if local(r.request.url) else r.abort())
        lctx.add_init_script("(() => { const O = 40 * 864e5, D = Date; window.Date = class extends D { constructor(...a) { a.length ? super(...a) : super(D.now() + O); } static now() { return D.now() + O; } }; })()")
        lt = lctx.new_page(); lt.goto('http://localhost:%d/' % PORT); lt.wait_for_selector('#nav', timeout=20000); bad = []
        for h in ('#/content', '#/calendar', '#/techboard', '#/fieldreps', '#/myvisits', '#/trips', '#/oee', '#/webmon', '#/home'):
            lt.evaluate("h => location.hash = h", h); lt.wait_for_timeout(500)
            if lt.locator('#page .err').count() or 'لا تُحفظ التغييرات' in lt.inner_text('#page') or len(lt.inner_text('#page')) < 40: bad.append(h)
        ok(not bad, 'demo: the screens of a day or a month open 40 days from now too · ' + ', '.join(bad)); lctx.close()
        pg.evaluate("location.hash = '#/changes'"); pg.wait_for_selector('#cht tbody tr', timeout=8000); tx = pg.inner_text('#cht')
        ok('{"' not in tx and 'حقل آخر' not in tx and pg.evaluate("document.querySelector('#chf input[type=date]').offsetWidth") < 300, 'change log: fields have names, no raw record text, and the filters stay on one line')
        ok(pg.evaluate("(() => { let n = 0; const a = modal('أ', '<input name=\"x\">', {}); a.addEventListener('input', () => n++); const i = a.querySelector('[name=x]'); i.dispatchEvent(new Event('input', { bubbles: true })); const one = n; a.close(); const b = modal('ب', '<input name=\"y\">', {}); b.querySelector('[name=y]').dispatchEvent(new Event('input', { bubbles: true })); b.close(); return one === 1 && n === 1; })()"), 'windows: what one window listened to stops when the next one opens')
        # a record opened from a list (its details come from the recorded rows when that exact call was not recorded)
        pg.evaluate("location.hash = '#/employees'"); pg.wait_for_selector('#page tr[data-row]'); pg.locator('#page tr[data-row]').nth(1).click(); pg.wait_for_timeout(1500)
        ok(pg.locator('#page .err').count() == 0, 'demo: opening an employee from the list shows the record')
        # every screen of the menu opens its page, not the demo's «changes are not saved» message, an error or nothing: a release that adds a
        # screen without recording the demo again (DEMO_OUT … site/screens.py) fails here with the screen's address
        menu = pg.evaluate("[...new Set(navItems().filter(x => x.h).map(x => x.h))]"); shut = []; t0 = time.time()
        for i in range(0, len(menu), 25):
            shut += pg.evaluate("""async hs => { const bad = [], wait = ms => new Promise(r => setTimeout(r, ms)), txt = () => ((document.querySelector('#page') || {}).innerText || '').trim(), loading = t => !t || /^(جار التحميل…|Loading…)$/.test(t);
              for (const h of hs) { const old = document.querySelector('#page').firstElementChild, T = Date.now(); location.hash = h; let a = '', b = null;   // the page is new, and its text the same twice
                while (Date.now() - T < 8000 && (document.querySelector('#page').firstElementChild === old && location.hash !== '' && Date.now() - T < 600 || loading(a = txt()) || a !== b)) { b = a; await wait(35); }
                const e = [...document.querySelectorAll('#page .err')].map(x => x.innerText.trim()).filter(Boolean)[0], m = tr(DEMO_MSG).slice(0, 30), t = txt();
                if (t.includes(m) || e || loading(t) || t.length < 25) bad.push(h + (t.includes(m) ? ' (demo message)' : e ? ' (' + e.slice(0, 60) + ')' : ' (empty)')); }
              return bad; }""", menu[i:i + 25])
        ok(len(menu) > 300 and not shut, 'demo: each of the %d screens of the menu opens its page (%d s) · %s' % (len(menu), time.time() - t0, ', '.join(shut)[:1500]))
        # the screens of 0358 that are reached from a button: who sees pay, both layout designers, addresses waiting for a yes
        shut = []
        for h, want in (('#/fieldprivacy', '#fpf select'), ('#/doclayout', '#page:has-text("Tax Invoice")'), ('#/doclayout/letter', '#page .a4'), ('#/mailholds', '#page .empty')):
            pg.evaluate("h => location.hash = h", h)
            try: pg.wait_for_selector(want, timeout=8000); pg.wait_for_timeout(300)
            except Exception: shut.append(h); continue
            if pg.locator('#page .err').count() or 'لا تُحفظ التغييرات' in pg.inner_text('#page'): shut.append(h)
        ok(not shut, 'demo: who sees pay, the invoice and letter designers and the waiting addresses open · ' + ', '.join(shut))
        # details opened from the lists of the field, marketing and operations screens (0355 to 0357)
        for h, row, want in [('#/trips', '#page tr[data-row]', 'المحطات'), ('#/mailings', '#page tr[data-row]', None), ('#/pr', '#page tr[data-row]', None), ('#/sanctions', '#snh tr[data-row]', 'سجل القرارات|قرارك'), ('#/oee', '#page tr[data-row]', None)]:
            pg.evaluate("h => location.hash = h", h); shown = False
            try:
                pg.wait_for_selector(row, timeout=8000); pg.locator(row).first.click(); pg.wait_for_timeout(700)
                t = pg.inner_text('#dlg') if pg.evaluate("document.getElementById('dlg').open") else pg.inner_text('#page') if pg.evaluate("location.hash") != h else ''
                shown = len(t) > 60 and 'لا تُحفظ التغييرات' not in t and pg.locator('#page .err').count() == 0 and (not want or any(w in t for w in want.split('|')))
            except Exception: pass
            ok(shown, 'demo: «%s» opens a record from its list' % h); pg.evaluate("document.getElementById('dlg').open && document.getElementById('dlg').close()")
        # saving: the demo says so and nothing is stored
        pg.evaluate("document.getElementById('dlg').open && document.getElementById('dlg').close()"); pg.evaluate("location.hash = '#/promos'"); pg.wait_for_selector('#pnew'); pg.click('#pnew'); pg.wait_for_selector('#dlg[open] input[name=name]')
        pg.fill('#dlg input[name=name]', 'عرض'); pg.fill('#dlg input[name=pct]', '10'); pg.click('#mok'); pg.wait_for_timeout(800)
        ok('نسخة تجريبية' in pg.inner_text('#dlg'), 'demo: saving shows «نسخة تجريبية»')
        pg.keyboard.press('Escape')
        # Rasheed asked for a figure this account may not see: a plain refusal, and the talk goes on (a null answer once broke it until a reload)
        talk = []
        for role in ('employee', 'hr', 'sales'):
            pg.evaluate("r => { window.__r = [S.role, S.roles, S.perms]; S.role = r; S.roles = new Set([r]); S.perms = new Set(r === 'sales' ? ['sales'] : []); AS.log = []; AS.ctx = null; assistantOpen(); }", role)
            pg.wait_for_selector('#dlg[open] #asq'); pg.wait_for_timeout(1500)
            for q in ('مين استقال هذا الشهر', 'وش ديون العملاء المتأخرة', 'كم مهلة الإشعار'):
                pg.fill('#asq', q); pg.press('#asq', 'Enter'); pg.wait_for_timeout(900)
            talk.append(pg.locator('.asm.me').count() == 3 and 'المادة 75' in pg.locator('.asm.bot').last.inner_text()); pg.keyboard.press('Escape'); pg.evaluate("[S.role, S.roles, S.perms] = window.__r; AS.log = []; 0")
        ok(all(talk), 'demo: Rasheed answers every role, also about figures it may not see, and the talk goes on')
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
