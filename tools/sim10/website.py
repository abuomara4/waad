#!/usr/bin/env python3
"""The marketing website under parallel visitors: every page fetched by 100, 400 and 1,000 visitors at once, then the main pages opened in a real browser, phone and
desktop. On the live service these files come from GitHub Pages / Cloudflare: here it is their size, the number of requests and their errors that count."""
import concurrent.futures as cf, glob, http.client, json, os, re, time
from playwright.sync_api import sync_playwright
S10 = os.environ['S10']; H = int(os.environ.get('HTTP', '54601')); ROOT = os.environ['ROOT'] + '/site'; res = dict(part='site', visitors=[], pages=[])
P = sorted('/site/' + os.path.relpath(f, ROOT) for f in glob.glob(ROOT + '/*.html') + glob.glob(ROOT + '/en/*.html'))
def one(u):
    t = time.time()
    try: c = http.client.HTTPConnection('127.0.0.1', H, timeout=30); c.request('GET', u); r = c.getresponse(); n = len(r.read()); c.close(); return r.status, (time.time() - t) * 1000, n, u
    except Exception as e: return 0, (time.time() - t) * 1000, 0, u
for V in (100, 400, 1000):
    with cf.ThreadPoolExecutor(min(V, 300)) as ex: t = time.time(); R = list(ex.map(one, [P[i % len(P)] for i in range(V * 4)])); s = sorted(r[1] for r in R)
    res['visitors'].append(dict(visitors=V, requests=len(R), secs=round(time.time() - t, 1), p50=round(s[len(s) // 2]), p95=round(s[int(len(s) * .95)]), bad=sorted({f'{r[0]} {r[3]}' for r in R if r[0] != 200})[:10])); print(res['visitors'][-1], flush=True)
big = sorted({(r[2], r[3]) for r in R}, reverse=True)[:5]; res['largest_pages_gzip_kb'] = [[round(a / 1024), b] for a, b in big]
with sync_playwright() as pw:
    b = pw.chromium.launch(executable_path=os.environ.get('CHROME_PATH'))
    for ph in (False, True):
        c = b.new_context(viewport=dict(width=390, height=844) if ph else dict(width=1280, height=900), is_mobile=ph, locale='ar-SA', service_workers='block'); c.route(re.compile(r'https?://(?!127\.0\.0\.1|localhost)'), lambda r: r.abort())
        for u in P[:int(os.environ.get('SITE_PAGES', '40'))]:
            p = c.new_page(); errs = []; bad = []; p.on('pageerror', lambda e: errs.append(str(e)[:200])); p.on('response', lambda r: r.status >= 400 and bad.append(f'{r.status} {r.url[-80:]}')); t = time.time(); p.goto(f'http://127.0.0.1:{H}{u}', wait_until='load'); d = p.evaluate('({w: document.documentElement.scrollWidth - innerWidth, n: document.body.innerText.length})')
            res['pages'].append(dict(url=u, phone=ph, ms=round((time.time() - t) * 1000), errs=errs, bad=bad, wide=d['w'], text=d['n'])); p.close()
        c.close()
    b.close()
json.dump(res, open(S10 + '/out/site.json', 'w'), ensure_ascii=False, indent=1); X = res['pages']; print(len(X), 'pages opened,', sum(bool(x['errs']) for x in X), 'with errors,', sum(bool(x['bad']) for x in X), 'with missing files,', sum(x['wide'] > 2 for x in X), 'too wide')
