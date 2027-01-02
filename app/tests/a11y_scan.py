"""Accessibility of the system's screens (WCAG 2.1 A and AA, what a machine can tell): python3 app/tests/a11y_scan.py <e-mail> [part/parts] [light|dark] [width]
Needs the dev server with a company. Prints each rule with the screens it stands on; exit 1 when anything is found."""
import sys, os, json, collections
from playwright.sync_api import sync_playwright
BASE, D = 'http://127.0.0.1:54321', os.path.dirname(os.path.abspath(__file__))
mail = sys.argv[1]; k, n = map(int, (sys.argv[2] if len(sys.argv) > 2 else '1/1').split('/')); theme = sys.argv[3] if len(sys.argv) > 3 else 'light'; width = int(sys.argv[4]) if len(sys.argv) > 4 else 1280
INIT = "window.WAAD_CONFIG={url:'%s',key:'test-publishable-key',termsGate:false};localStorage.setItem('waad.navfull','true');localStorage.setItem('waad.theme','%s');" % (BASE, theme)
found, where = collections.Counter(), collections.defaultdict(dict)
with sync_playwright() as pw:
    b = pw.chromium.launch(executable_path=os.environ['CHROME_PATH']); cx = b.new_context(locale='ar-SA', viewport={'width': width, 'height': 900}, bypass_csp=True, color_scheme=theme); cx.add_init_script(INIT); p = cx.new_page(); p.set_default_timeout(30000)
    p.route(__import__('re').compile(r'https://fonts'), lambda r: r.abort())
    p.goto(BASE + '/waad-app.html'); p.wait_for_selector('.auth input'); js = open(os.path.join(D, 'a11y.js'), encoding='utf-8').read(); p.evaluate(js + ';0')
    def scan(at):
        for r in p.evaluate('a11yScan()'): found[r['rule']] += r['n']; where[r['rule']][at] = r
    if k == 1: p.wait_for_timeout(900); scan('sign-in')
    p.get_by_text('ادخل بالبريد').click(); p.fill('input[name=email]', mail); p.fill('input[name=password]', 'Passw0rd!x'); p.click('#ab'); p.wait_for_selector('#nav', state='attached', timeout=60000); p.evaluate('waadReady()')
    hs = [h for h in p.evaluate("[...new Set([...document.querySelectorAll('#nav a[href^=\"#/\"]')].map(a => a.getAttribute('href')).concat(typeof NAV_TABS === 'object' ? Object.keys(NAV_TABS) : []))]")]
    hs = [h for i, h in enumerate(hs) if i % n == k - 1]; print(len(hs), 'screens', theme, width, flush=True)
    for h in hs:
        p.evaluate('h => { location.hash = h; }', h)
        try: p.wait_for_function("!document.querySelector('#page .spin, #page .loading') && document.querySelector('#page').children.length > 0", timeout=6000)
        except Exception: pass
        p.wait_for_timeout(700); scan(h)
    b.close()
out = {r: {'n': c, 'pages': len(where[r]), 'ex': [[at, x] for at, v in list(where[r].items())[:200] for x in v['ex'][:2]]} for r, c in found.most_common()}
json.dump(out, open('/tmp/a11y_%s_%d_%d.json' % (theme, width, k), 'w'), ensure_ascii=False)
for r, v in out.items(): print(r, v['n'], 'on', v['pages'], 'screens', json.dumps(v['ex'][:3], ensure_ascii=False)[:300])
sys.exit(1 if set(out) - {'heading-order'} else 0)   # the order of headings is advice, not a WCAG failure
