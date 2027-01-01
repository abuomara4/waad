"""Quick check of the marketing website (used by CI when only the website changed, and locally before a push):
every built page opens without a JavaScript error, internal links point to pages that exist, and the free calculators work."""
import os, re, sys, glob
from playwright.sync_api import sync_playwright

SITE = os.path.abspath(os.path.join(os.path.dirname(__file__), '..'))
pages = sorted(p for p in glob.glob(os.path.join(SITE, '*.html')) if os.path.basename(p) != 'layout.html')   # layout.html is the template, not a page
fails = []
def ok(cond, name):
    print(('PASS ' if cond else 'FAIL ') + name)
    if not cond: fails.append(name)

# the English versions (en/): every page has one, and its local links resolve inside en/ or one level up
for p in pages:
    n = os.path.basename(p); ep = os.path.join(SITE, 'en', n)
    if 'noindex' in open(p, encoding='utf-8').read()[:4000]: continue   # the store and the visitor chat have no English page
    if not os.path.exists(ep): print('FAIL en: missing en/%s' % n); continue
    for h in re.findall(r'(?:href|src)="([^"]*)"', open(ep, encoding='utf-8').read()):
        if re.match(r'([a-z]+:|//|/|#)', h) or h in ('', './'): continue
        h = h.split('#')[0].split('?')[0]
        if not os.path.exists(os.path.normpath(os.path.join(SITE, 'en', h))) and not h.endswith('/'): print('FAIL en: %s → %s' % (n, h))
# internal links: every href to a local .html page must exist
names = {os.path.basename(p) for p in pages}
bad = set()
for p in pages:
    for h in re.findall(r'href="([^"#?:]+\.html)', open(p, encoding='utf-8').read()):
        if '/' not in h and h not in names: bad.add((os.path.basename(p), h))
ok(not bad, 'website: every internal link points to an existing page %s' % sorted(bad)[:5])
# downloads (files/…) exist, and security.txt has not expired (move SEC_EXPIRES in build.py a year on when this fails)
miss = {(os.path.basename(p), h) for p in pages for h in re.findall(r'href="(files/[^"#?]+)"', open(p, encoding='utf-8').read()) if not os.path.exists(os.path.join(SITE, h))}
ok(not miss, 'website: every download link points to a file that exists %s' % sorted(miss)[:3])
import datetime, zipfile
st = open(os.path.join(SITE, '.well-known', 'security.txt'), encoding='utf-8').read()
exp = datetime.date.fromisoformat(re.search(r'^Expires: (\d{4}-\d\d-\d\d)', st, re.M).group(1))
ok(exp > datetime.date.today() + datetime.timedelta(days=60) and 'Contact: mailto:' in st and 'disclosure.html' in st, 'security.txt: contact, policy, and at least 60 days before it expires (%s)' % exp)
for _c in ('ar', 'en', 'ur', 'hi', 'tl', 'bn', 'zh'):
    _h = open(os.path.join(SITE, '' if _c == 'ar' else _c, 'index.html'), encoding='utf-8').read(); _w = set(re.findall(r'img/hero-(\w\w)-(\d+)\.webp', _h))
    ok(_w == {(_c, '1400'), (_c, '2800')} and all(os.path.exists(os.path.join(SITE, 'img', 'hero-%s-%s.webp' % x)) for x in _w) and 'href="request.html"' in _h and 'demo/' not in _h, 'home (%s): the picture shows the system in the page\'s language, and the demo opens in it' % _c)
xl = zipfile.ZipFile(os.path.join(SITE, 'files', 'waad-security-questionnaire.xlsx')).read('xl/workbook.xml').decode()
ok(xl.count('<sheet ') == 6 and 'ضوابط الحوسبة السحابية' in xl, 'procurement: the Excel pack has the read-me, provider, questionnaire, NCA, PDPL and providers sheets')

def until(p, js, arg=None, ms=30000):   # wait_for_function polls with eval, which the page's own policy refuses: ask from outside instead
    for _ in range(ms // 100):
        if p.evaluate(js, arg=arg) if arg is not None else p.evaluate(js): return
        p.wait_for_timeout(100)
    raise AssertionError('never came true: ' + js[:160])

with sync_playwright() as pw:
    b = pw.chromium.launch(executable_path=os.environ.get('CHROME_PATH') or None)
    c = b.new_context(locale='ar-SA')
    c.route(re.compile(r'^https?://'), lambda r: r.abort())   # offline: fonts, analytics and the counter are not needed here
    g = c.new_page(); errs = []
    g.on('pageerror', lambda e: errs.append(str(e)[:200]))
    broken = []
    for p in pages:
        errs.clear(); g.goto('file://' + p, wait_until='domcontentloaded'); g.wait_for_timeout(80)
        if errs: broken.append((os.path.basename(p), errs[0]))
        if not g.locator('h1').count(): broken.append((os.path.basename(p), 'no heading'))
    ok(not broken, 'website: %d pages open without JavaScript errors %s' % (len(pages), broken[:3]))
    t = 'file://' + os.path.join(SITE, 'tools.html')
    g.goto(t); g.wait_for_selector('#teos .trow'); ok(' · ' not in g.inner_text('#teos select[name=reason]'), 'tools: the first calculator opens with one-language lists')
    g.fill('#teos input[name=wage]', '10000'); g.fill('#teos input[name=start]', '2020-01-01'); g.fill('#teos input[name=end]', '2022-12-31'); g.select_option('#teos select[name=reason]', 'resign'); g.wait_for_timeout(100)
    ok('5,000.00' in g.inner_text('#teos .tout'), 'tools: end of service after resignation (Art. 85): three full Gregorian years (0267) = a third of 15,000')
    g.goto(t + '#twin'); g.wait_for_selector('#twin .trow'); wt = g.inner_text('#twin .tout')
    ok('30.0%' in wt and '80' in wt and '2,000,000.00' in wt, 'tools: win rate 12 of 40 = 30%, 24 deals to win → 80 opportunities worth 2,000,000')
    for tid, want, msg in [('tclaim', '126,000.00', 'progress claim: 150,000 work − 30,000 recovery + 15% VAT − 10% retention = 126,000 due'),
                           ('tded', '800.00', 'wage deductions: employer loan capped at 10% of the wage (Art. 92)'), ('twht', '20,000.00', 'withholding tax: management fees 20%'),
                           ('tland', '58.20', 'landed cost per unit'), ('tabc', 'طابعة، حبر، ورق', 'ABC: the items making 80% of the value are class A'), ('thour', '49.90', 'employee hour cost: (wage + employer GOSI) ÷ 240')]:
        g.goto(t + '#' + tid); g.wait_for_selector('#' + tid + ' .trow'); ok(want in g.inner_text('#' + tid + ' .tout'), 'tools: ' + msg)
    g.goto(t + '#tnit'); g.wait_for_timeout(200); g.fill('#tnit input[name=total]', '0'); ok('واحد على الأقل' in g.inner_text('#tnit .tout'), 'tools: Nitaqat refuses zero employees')
    g.goto(t + '#tgosi'); g.wait_for_timeout(200); g.fill('#tgosi input[name=basic]', '8000'); g.fill('#tgosi input[name=housing]', '2000'); g.fill('#tgosi input[name=first]', '2020-01-01'); g.wait_for_timeout(100)
    ok('975.00' in g.inner_text('#tgosi .tout'), 'tools: GOSI 9.75% for a Saudi registered before July 2024')
    g.goto(t + '#tcheck'); g.wait_for_selector('#tcheck .tchk'); ct = g.inner_text('#tcheck .tout')
    ok('9,525.00' in ct and '975.00' in ct and 'الآيبان مكرر' in ct and 'غير صحيح' in ct and '93' in ct and '⚠ 2' in ct, 'tools: payroll check (Ahmed net 9,525 after 975 GOSI; bad IBAN, duplicate IBAN and Art. 93 flagged)')
    g.goto('file://' + os.path.join(SITE, 'pricing.html')); g.wait_for_selector('#pq .tout p'); g.fill('#pq input[name=n]', '40'); g.check('#pq input[name=sell]'); g.wait_for_timeout(100)
    po = g.inner_text('#pq .tout'); ok('12,990' in po and '24,990' in po and g.get_attribute('[data-bill="y"]', 'aria-pressed') == 'true' and '6,990' in g.inner_text('#plans .price >> nth=0') and '699' in g.inner_text('#plans .pyear >> nth=0') and '12' in g.inner_text('#plans .pyear >> nth=0'),
       'pricing: yearly subscription, «pay once» is the default (40 who sell = Numow 12,990 once; the Asas card shows 6,990, or 699 a month for 12 months)')
    g.click('[data-bill="m"]'); g.wait_for_timeout(100)
    ok('1,299' in g.inner_text('#pq .tout') and '2,499' in g.inner_text('#pq .tout') and '12' in g.inner_text('#pq .tout') and '6,990' in g.inner_text('#plans .pyear >> nth=0'), 'pricing: «pay monthly» stays selectable; the price calculator works (40 employees who sell = Numow 1,299, Riyada 2,499 a month for 12 months)')
    # the advice is the cheapest plan that holds what was asked (0371): from 401 employees «مؤسسات» costs less than «ريادة»
    g.click('[data-bill="y"]')
    def advice(n, box=None):
        for x in ('sell', 'stock', 'ent'):
            if g.locator('#pq input[name=%s]' % x).count(): g.set_checked('#pq input[name=%s]' % x, x == box)
        g.fill('#pq input[name=n]', str(n)); g.wait_for_timeout(60); return g.inner_text('#pq .tout')
    ad = {n: advice(n, 'stock') for n in (399, 400, 401, 450, 500)}
    ok(all('«ريادة»' in ad[n].split('\n')[0] and 'بعرض سعر' in ad[n] for n in ad) and 'قد تناسبك «مؤسسات»' not in ad[400] and all('قد تناسبك «مؤسسات»' in ad[n] for n in (401, 450, 500)), 'pricing: up to 500 employees with projects = Riyada; above 400 he is told of Enterprise, by quote')
    ok('«مؤسسات»' in advice(900).split('\n')[0] and g.locator('#pq .tout a[href="request.html?t=quote"]').count() == 1 and not [f for f in ('index', 'pricing', 'one-system', 'enterprise') if re.search('4,?999|49,?990', open(os.path.join(SITE, f + '.html'), encoding='utf8').read())], 'pricing: above 500 employees = a quote, and no page shows a price for Enterprise')
    a3 = advice(30, 'ent'); ok('«مؤسسات»' in a3.split('\n')[0] and 'لا تكلفك' not in a3 and 'تحصل على «ريادة»' not in a3, 'pricing: a group of companies is advised Enterprise, and not Riyada, which has no groups')
    ok('«أساس»' in advice(30).split('\n')[0] and 'تحصل على «ريادة»' in advice(30), 'pricing: a small company still sees what more would buy')
    # «مساعد وعد» on the website: loads on demand, prices from the published plans, answers from the knowledge centre
    g.goto('file://' + os.path.join(SITE, 'index.html')); g.click('#asbtn'); g.wait_for_selector('#aspanel.on #asq')
    sa = lambda q: (g.fill('#asq', q), g.press('#asq', 'Enter'), g.wait_for_timeout(150), g.locator('#aspanel .asm.bot').last.inner_text())[-1]
    r = sa('عندي 40 موظف كم ادفع'); ok('1,299' in r and 'أساس: \u2066\u20c1 9,990' in r and '\u2066\u20c1 999\u2069 شهريا لمدة 12 شهرا' in r, 'website assistant: works out the yearly price from the headcount (40 = Asas 699 + 20 × 15 = 999 a month for 12 months, or 9,990 once; Numow 1,299)')
    ok('المادة 75' in sa('كم مدة الإشعار'), 'website assistant: answers the Labor Law with its article (notice, Art. 75)')
    sa('النسخة التجريبية'); ok('request.html' in g.locator('#aspanel .asm.bot').last.inner_html() and 'demo/' not in g.locator('#aspanel .asm.bot').last.inner_html(), 'website assistant: the demo is asked for, not opened')
    sa('ابي اجرب'); ok('request.html?t=trial' in g.locator('#aspanel .asm.bot').last.inner_html(), 'website assistant: «I want to try» links to the free trial')
    # the Labor Law itself (site/kb/labor_law.json, official text from the Bureau of Experts)
    r = sa('المادة 53'); ok('مائة وثمانين' in r and 'م/44' in r, 'website assistant: an article by number shows the text in force after M/44 (probation 180 days)')
    ok('السابعة والسبعون' in sa('المادة السابعة والسبعين'), 'website assistant: an article by its name in words')
    ok('أُلغيت' in sa('المادة 156'), 'website assistant: a repealed article says so, with its decree')
    r = sa('كم مدة فترة التجربة'); ok('180' in r and 'التجربة المجانية' not in r and g.locator('#aspanel .asm.bot').last.locator('details.aslawx').count() == 1, 'website assistant: «probation period» is the Labor Law (not the free trial), with the article\'s official text')
    # the law-firm application and Cloudflare Turnstile (0273). Without a site key: no widget, the direct path, no CSP error
    import json as _json
    csp = []
    g.on('console', lambda m: csp.append(m.text) if 'Content Security Policy' in m.text else None)
    def lf_fill(pg):
        pg.fill('#lfap [name=name]', 'مكتب الاختبار'); pg.select_option('#lfap [name=ft]', 'individual'); pg.fill('#lfap [name=lic]', 'L-12345')
        pg.select_option('#lfap [name=city]', 'الرياض'); pg.fill('#lfap [name=addr]', 'حي العليا شارع 5'); pg.fill('#lfap [name=cnt]', '2'); pg.check('#lfap [name=sp] >> nth=0')
        pg.click('#lfnext'); pg.fill('#lfap [name=contact]', 'محام الاختبار'); pg.select_option('#lfap [name=role]', 'owner'); pg.fill('#lfap [name=plic]', 'AL-123')
        pg.fill('#lfap [name=phone]', '0551234567'); pg.fill('#lfap [name=email]', 'firm@example.com'); pg.click('#lfnext')
        for c in ('c1', 'c2', 'c3', 'c4'): pg.check('#lfap [name=%s]' % c)
    part_real = open(os.path.join(SITE, 'partners.html'), encoding='utf-8').read()
    part = re.sub(r"var TSK='[^']*'", "var TSK=''", part_real)   # the page as it behaves with no site key (whatever key is configured)
    sb = re.search(r"fetch\('(https://[^/']+)/rest/v1/rpc/law_firm_apply'", part).group(1)
    ok(re.search(r"var TSK='(0x[0-9A-Za-z_-]{10,90})?'", part_real) and 'frame-src https://challenges.cloudflare.com;' in part and "frame-src 'none';" in open(os.path.join(SITE, 'index.html'), encoding='utf-8').read(),
       'partners (0273): the site key is empty or a real public key; only the partners page lets Cloudflare Turnstile in (script and frame)')
    sent = []
    def lf_route(r):
        if r.request.method == 'OPTIONS': return r.fulfill(status=204, headers={'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': '*', 'Access-Control-Allow-Methods': 'GET, POST, OPTIONS'})
        sent.append((r.request.url, r.request.post_data or ''))
        if r.request.url.endswith('/functions/v1/lawfirm') and len([1 for u, _ in sent if u.endswith('/functions/v1/lawfirm')]) == 1:
            return r.fulfill(status=400, headers={'Access-Control-Allow-Origin': '*', 'Content-Type': 'application/json'}, body=_json.dumps({'code': 'robot', 'message': 'x'}))
        r.fulfill(status=200 if 'functions' in r.request.url else 204, headers={'Access-Control-Allow-Origin': '*', 'Content-Type': 'application/json'}, body='{"ok":true}' if 'functions' in r.request.url else '')
    page_on = part.replace("var TSK=''", "var TSK='1x00000000000000000000AA'")   # Cloudflare's public always-passes test key
    c.route('https://waad.test/partners.html', lambda r: r.fulfill(status=200, content_type='text/html; charset=utf-8', body=page_on))
    c.route('https://waad.test/p0.html', lambda r: r.fulfill(status=200, content_type='text/html; charset=utf-8', body=part))
    c.route(sb + '/**', lf_route)
    # a stand-in for Cloudflare's script (offline): renders a box, hands out a token, counts resets
    ts_js = """window.TS={renders:[],resets:0};window.turnstile={render:function(el,o){var e=document.querySelector(el);e.innerHTML='<div class=ts-box>ok</div>';TS.renders.push(o);
      setTimeout(function(){o.callback('tok-'+(TS.resets+1))},10);return 'w1'},reset:function(){TS.resets++;var o=TS.renders[TS.renders.length-1];setTimeout(function(){o.callback('tok-'+(TS.resets+1))},10)}};
      (function(){var s=[].slice.call(document.scripts).filter(function(x){return /turnstile/.test(x.src)})[0];var cb=s&&/onload=([a-zA-Z_]+)/.exec(s.src);if(cb)setTimeout(function(){window[cb[1]]()},0)})();"""
    c.route('https://challenges.cloudflare.com/**', lambda r: r.fulfill(status=200, content_type='application/javascript', body=ts_js))
    g.goto('https://waad.test/p0.html'); g.wait_for_selector('#lfap'); lf_fill(g)
    ok(g.locator('#lfts').is_hidden(), 'partners (0273): without a site key the robot check is not shown')
    g.click('#lfsend'); g.locator('#lfmsg', has_text='بقيت خطوة').wait_for(timeout=5000)
    ok(any(u.endswith('/rest/v1/rpc/law_firm_apply') for u, _ in sent) and not any('functions' in u for u, _ in sent), 'partners (0273): without a site key the form sends as before (direct, confirmed by e-mail)')
    # with a site key: the widget (explicit render, Arabic, the form's action), its token to the Edge Function, a new check after a failure
    sent.clear(); csp_before = len(csp)
    g.goto('https://waad.test/partners.html'); g.wait_for_selector('#lfap'); lf_fill(g); g.wait_for_selector('#lftsw .ts-box', timeout=5000)
    o = g.evaluate('TS.renders[0]')
    ok(g.locator('#lfts').is_visible() and o['sitekey'] == '1x00000000000000000000AA' and o['action'] == 'lawfirm_apply' and o['language'] == 'ar',
       'partners (0273): with a site key the robot check shows on the last step (explicit render, Arabic, action lawfirm_apply)')
    g.wait_for_timeout(50); g.click('#lfsend'); g.locator('#lfmsg', has_text='لست روبوتا').wait_for(timeout=5000)
    ok(g.evaluate('TS.resets') == 1, 'partners (0273): a refused application shows the reason and asks for a new check')
    g.wait_for_timeout(50); g.click('#lfsend'); g.locator('#lfmsg', has_text='بقيت خطوة').wait_for(timeout=5000)
    fn = [_json.loads(b) for u, b in sent if u.endswith('/functions/v1/lawfirm')]
    ok(len(fn) == 2 and fn[0]['token'] == 'tok-1' and fn[1]['token'] == 'tok-2' and fn[1]['p']['email'] == 'firm@example.com' and fn[1]['p']['consents']['verify'] is True
       and not any(u.endswith('/rest/v1/rpc/law_firm_apply') for u, _ in sent), 'partners (0273): the application and a fresh token go to the Edge Function only, never the direct path')
    ok(not csp, 'partners (0273): no Content-Security-Policy error with the robot check off or on %s' % csp[:2])
    # 0380: the accounting offices' page runs the same script with its own questions
    ac = re.sub(r"var TSK='[^']*'", "var TSK=''", open(os.path.join(SITE, 'accountants.html'), encoding='utf-8').read()); sent.clear()
    ok('frame-src https://challenges.cloudflare.com;' in ac and 'محام' not in re.search(r'<form.*?</form>', ac, re.S).group(0) and '__' not in re.search(r'<form.*?</form>', ac, re.S).group(0), 'accountants (0380): the robot check may load there too, and the form asks an accounting office only')
    c.route('https://waad.test/accountants.html', lambda r: r.fulfill(status=200, content_type='text/html; charset=utf-8', body=ac)); g.goto('https://waad.test/accountants.html'); g.wait_for_selector('#lfap')
    g.fill('#lfap [name=name]', 'مكتب الميزان'); g.select_option('#lfap [name=ft]', 'individual'); g.fill('#lfap [name=lic]', 'A-1234'); g.fill('#lfap [name=scope]', 'مراجعة الحسابات'); g.select_option('#lfap [name=city]', 'الرياض'); g.fill('#lfap [name=addr]', 'حي العليا شارع 5'); g.click('#lfnext')
    ok('اختر ما يقدمه المكتب' in g.inner_text('#lfmsg'), 'accountants (0380): what the office offers is asked'); g.check('#lfap [name=of][value=audit]'); g.click('#lfnext')
    g.fill('#lfap [name=contact]', 'محاسب الاختبار'); g.select_option('#lfap [name=role]', 'accountant'); g.fill('#lfap [name=phone]', '0551234567'); g.fill('#lfap [name=email]', 'office@example.com'); g.click('#lfnext')
    for x in ('c1', 'c2', 'c3', 'c4'): g.check('#lfap [name=%s]' % x)
    g.click('#lfsend'); g.locator('#lfmsg', has_text='بقيت خطوة').wait_for(timeout=5000); ap = [_json.loads(b)['p'] for u, b in sent if u.endswith('/rest/v1/rpc/law_firm_apply')]
    ok(len(ap) == 1 and ap[0]['kind'] == 'acct' and ap[0]['offers'] == ['audit'] and ap[0]['license_scope'] == 'مراجعة الحسابات' and ap[0]['consents']['verify'] is True, 'accountants (0380): the application goes with its kind, its offers and what the licence covers')
    # every language folder served as on the live site (/en/, /ur/ …): a script's own address that forgets the folder answers 404 (C13)
    import mimetypes
    LANGS = ['', 'en', 'ur', 'hi', 'tl', 'bn', 'zh']; gone = []
    def disk(r):
        path = r.request.url.split('?')[0].split('#')[0][len('https://site.test/'):] or 'index.html'
        f = os.path.join(SITE, path + 'index.html' if path.endswith('/') else path)
        if not os.path.isfile(f):
            gone.append(path); return r.fulfill(status=404, body='')
        r.fulfill(status=200, content_type=(mimetypes.guess_type(f)[0] or 'application/octet-stream'), body=b'' if r.request.method == 'HEAD' else open(f, 'rb').read())
    c2 = b.new_context(locale='ar-SA')
    c2.route(re.compile(r'^https?://'), lambda r: r.abort())
    c2.route(sb + '/**', lambda r: r.fulfill(status=200, headers={'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': '*', 'Content-Type': 'application/json'}, body='[]'))
    c2.route('https://site.test/**', disk)
    h = c2.new_page(); wrong = []; lost = []
    word = {'': 'كل الخدمات تعمل', 'en': 'All services are operational'}
    xl = _json.load(open(os.path.join(SITE, 'i18n', 'site_xl.json'), encoding='utf-8'))
    for l in LANGS:
        base = 'https://site.test/' + (l + '/' if l else '')
        gone.clear(); h.goto(base + 'status.html', wait_until='domcontentloaded')
        until(h, "document.querySelectorAll('#sttab .badge').length === 3")
        t = h.inner_text('#stall').strip(); clock = h.inner_text('#stat')
        if h.locator('#sttab .badge.bad').count() or t != (word.get(l) or xl[l]['كل الخدمات تعمل']) or not re.fullmatch(r'\d\d:\d\d:\d\d', clock) or re.search('[٠-٩]', clock) or gone: wrong.append((l or 'ar', t, clock, gone[:2]))
        # «Ask Rasheed» on the same page: it opens, answers in the page's language (English in the five more), and its links exist
        h.click('#asbtn')
        try: h.wait_for_selector('#aspanel.on #asq', timeout=5000)
        except Exception: lost.append((l or 'ar', 'does not open', gone[:2])); continue
        for q in ('sign in', 'price', 'annual leave', 'try'): h.fill('#asq', q); h.press('#asq', 'Enter'); h.wait_for_timeout(60)
        if l and re.search('[ء-ي]', h.locator('#aspanel .aschips').inner_text()): lost.append((l, 'Arabic words'))
        for u in h.eval_on_selector_all('#aspanel .asm.bot a.btn', 'e => e.map(x => x.href)'):
            pth = u.split('?')[0].split('#')[0]
            if pth.startswith('https://site.test/') and not os.path.isfile(os.path.join(SITE, pth[len('https://site.test/'):] + ('index.html' if pth.endswith('/') else ''))): lost.append((l or 'ar', pth))
    ok(not wrong, 'status page: says the services work, in the page\'s own language and digits, in all seven languages %s' % wrong[:3])
    ok(not lost, 'Ask Rasheed: opens and its links lead somewhere in all seven languages %s' % lost[:3])
    # 0389: a search on every long list (guides, policies, jobs, glossary, news, updates, questions, calculators), in all seven languages
    LONG = [('blog', '[data-kn-item]', 'مكافأه نهايه'), ('policies', '[data-kn-item]', 'الاجازات'), ('jobs', '[data-kn-item]', 'محاسب'), ('glossary', '[data-kn-item]', 'zakat'), ('news', '[data-kn-item]', 'ضريبه'), ('updates', '[data-kn-item]', 'الرواتب'), ('contact', '.faq details', 'التجربه المجانيه'), ('pricing', '.faq details', 'اشتراك'), ('tools', '[data-tool]', 'الاجازه')]; nofind = []
    for l in LANGS:
        for p, it, q in LONG:
            h.goto('https://site.test/%s%s.html' % (l + '/' if l else '', p), wait_until='domcontentloaded'); h.wait_for_timeout(40)
            if h.locator('.kn-search').count() != 1: nofind.append((l or 'ar', p, 'boxes: %d' % h.locator('.kn-search').count())); continue
            shown = lambda: h.evaluate("s => [...document.querySelectorAll(s)].filter(x => getComputedStyle(x).display !== 'none' && !x.closest('.kn-x')).length", it)
            n0 = shown(); word = q if not l else h.evaluate("s => { const e = [...document.querySelectorAll(s)].filter(x => x.offsetParent)[1]; return (e.innerText.match(/[^\\s\\d.,،():·?؟«»\\/]{3,}/) || [''])[0]; }", it)
            h.fill('.kn-search', word); a = shown(); h.fill('.kn-search', 'qqzzqq'); z = shown(); h.fill('.kn-search', ''); e0 = shown()
            if not (word and a >= 1 and z == 0 and e0 == n0): nofind.append((l or 'ar', p, word, n0, a, z, e0))
            if l and l != 'ur' and p != 'tools' and re.search('[ء-ي]', h.get_attribute('.kn-search', 'placeholder')): nofind.append((l, p, 'Arabic placeholder'))
    ok(not nofind, 'website search (0389): every long list has one box that finds, empties and comes back, in all seven languages %s' % nofind[:6])
    h.goto('https://site.test/jobs.html'); h.wait_for_timeout(50); h.keyboard.press('/'); ok(h.evaluate("document.activeElement.className") == 'kn-search', 'website search (0389): «/» goes to the box')
    h.fill('.kn-search', 'مدير المحاسبه'); ok(h.locator('[data-kn-item]:visible').count() >= 1, 'website search (0389): words in any order and spelling')
    miss = {}
    for l in LANGS[1:]:
        for p in sorted(glob.glob(os.path.join(SITE, l, '*.html'))):
            gone.clear(); h.goto('https://site.test/%s/%s' % (l, os.path.basename(p)), wait_until='domcontentloaded'); h.wait_for_timeout(40)
            for x in gone: miss.setdefault(x, l + '/' + os.path.basename(p))
    ok(not miss, 'website: no page of the language folders asks for a file that does not exist %s' % sorted(miss.items())[:4])
    # the company's shop and lead form (0371): Arabic digits typed by a visitor become 0-9, and a technical refusal is never shown to him
    key = 'a' * 32; heard = []
    def pub(r):
        n = r.request.url.split('/rpc/')[-1]; cors = {'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': '*', 'Content-Type': 'application/json'}
        if r.request.method == 'OPTIONS': return r.fulfill(status=204, headers=cors)
        if n == 'lead_form_view': return r.fulfill(status=200, headers=cors, body='{"company":"منشأة","fields":["name","phone"],"required":["phone"]}')
        heard.append(r.request.post_data or ''); r.fulfill(status=400, headers=cors, body=_json.dumps({'code': '23514', 'message': 'new row for relation "shop_orders" violates check constraint "x"' if len(heard) == 1 else 'رقم الجوال غير صحيح'}))
    c3 = b.new_context(locale='ar-SA'); c3.route(re.compile(r'^https?://'), lambda r: r.abort()); c3.route(re.compile(r'https://[^/]*supabase\.co/'), pub)
    v = c3.new_page(); v.goto('file://' + os.path.join(SITE, 'lead.html') + '?k=' + key); v.wait_for_selector('#f input[name=phone]'); v.press_sequentially('#f input[name=phone]', '٠٥٥١٢٣٤٥٦٧') if hasattr(v, 'press_sequentially') else v.type('#f input[name=phone]', '٠٥٥١٢٣٤٥٦٧')
    ok(v.input_value('#f input[name=phone]') == '0551234567', 'lead form: Arabic digits become 0-9 while typing')
    v.click('#f button'); until(v, "document.querySelector('#f .err').textContent"); t1 = v.inner_text('#f .err'); v.click('#f button'); until(v, "t => document.querySelector('#f .err').textContent && document.querySelector('#f .err').textContent !== t", arg=t1); t2 = v.inner_text('#f .err')
    ok('تعذر الإرسال' in t1 and 'relation' not in t1 and t2 == 'رقم الجوال غير صحيح', 'lead form: a technical refusal is said in plain words, the form\'s own words stay %s' % [t1, t2])
    ok(all('var say = function' in open(os.path.join(SITE, x), encoding='utf-8').read() and 'textContent = x.message' not in open(os.path.join(SITE, x), encoding='utf-8').read() for x in ('shop.html', 'lead.html', 'chat.html')), 'shop, lead form and chat: every refusal goes through the same words')
    # every language folder served as on the live site (/en/, /ur/ …): a script's own address that forgets the folder answers 404 (C13)
    import mimetypes
    LANGS = ['', 'en', 'ur', 'hi', 'tl', 'bn', 'zh']; gone = []
    def disk(r):
        path = r.request.url.split('?')[0].split('#')[0][len('https://site.test/'):] or 'index.html'
        f = os.path.join(SITE, path + 'index.html' if path.endswith('/') else path)
        if not os.path.isfile(f):
            gone.append(path); return r.fulfill(status=404, body='')
        r.fulfill(status=200, content_type=(mimetypes.guess_type(f)[0] or 'application/octet-stream'), body=b'' if r.request.method == 'HEAD' else open(f, 'rb').read())
    c2 = b.new_context(locale='ar-SA')
    c2.route(re.compile(r'^https?://'), lambda r: r.abort())
    c2.route(sb + '/**', lambda r: r.fulfill(status=200, headers={'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': '*', 'Content-Type': 'application/json'}, body='[]'))
    c2.route('https://site.test/**', disk)
    h = c2.new_page(); wrong = []; lost = []
    word = {'': 'كل الخدمات تعمل', 'en': 'All services are operational'}
    xl = _json.load(open(os.path.join(SITE, 'i18n', 'site_xl.json'), encoding='utf-8'))
    for l in LANGS:
        base = 'https://site.test/' + (l + '/' if l else '')
        gone.clear(); h.goto(base + 'status.html', wait_until='domcontentloaded')
        until(h, "document.querySelectorAll('#sttab .badge').length === 3")
        t = h.inner_text('#stall').strip(); clock = h.inner_text('#stat')
        if h.locator('#sttab .badge.bad').count() or t != (word.get(l) or xl[l]['كل الخدمات تعمل']) or not re.fullmatch(r'\d\d:\d\d:\d\d', clock) or re.search('[٠-٩]', clock) or gone: wrong.append((l or 'ar', t, clock, gone[:2]))
        # «Ask Rasheed» on the same page: it opens, answers in the page's language (English in the five more), and its links exist
        h.click('#asbtn')
        try: h.wait_for_selector('#aspanel.on #asq', timeout=5000)
        except Exception: lost.append((l or 'ar', 'does not open', gone[:2])); continue
        for q in ('sign in', 'price', 'annual leave', 'try'): h.fill('#asq', q); h.press('#asq', 'Enter'); h.wait_for_timeout(60)
        if l and re.search('[ء-ي]', h.locator('#aspanel .aschips').inner_text()): lost.append((l, 'Arabic words'))
        for u in h.eval_on_selector_all('#aspanel .asm.bot a.btn', 'e => e.map(x => x.href)'):
            pth = u.split('?')[0].split('#')[0]
            if pth.startswith('https://site.test/') and not os.path.isfile(os.path.join(SITE, pth[len('https://site.test/'):] + ('index.html' if pth.endswith('/') else ''))): lost.append((l or 'ar', pth))
    ok(not wrong, 'status page: says the services work, in the page\'s own language and digits, in all seven languages %s' % wrong[:3])
    ok(not lost, 'Ask Rasheed: opens and its links lead somewhere in all seven languages %s' % lost[:3])
    miss = {}
    for l in LANGS[1:]:
        for p in sorted(glob.glob(os.path.join(SITE, l, '*.html'))):
            gone.clear(); h.goto('https://site.test/%s/%s' % (l, os.path.basename(p)), wait_until='domcontentloaded'); h.wait_for_timeout(40)
            for x in gone: miss.setdefault(x, l + '/' + os.path.basename(p))
    ok(not miss, 'website: no page of the language folders asks for a file that does not exist %s' % sorted(miss.items())[:4])
    # G36: the bar at the top fits in every language and width (the Filipino one was wider than a laptop); G43, G44: the partner form
    wide = []; g2 = c2.new_page()
    for w in (360, 390, 1001, 1100, 1280, 1366, 1440):
        g2.set_viewport_size({'width': w, 'height': 800})
        for l in LANGS:
            for p in ('index.html', 'partners.html', 'accountants.html', 'pricing.html'):
                g2.goto('https://site.test/' + (l + '/' if l else '') + p, wait_until='load'); g2.evaluate('document.fonts.ready')
                o = g2.evaluate("""() => { const W = document.documentElement.clientWidth, b = [...document.querySelectorAll('header .bar > *, header nav a')].filter(x => x.offsetWidth).map(x => x.getBoundingClientRect());
                  return Math.round(Math.max(document.documentElement.scrollWidth - W, Math.max(...b.map(r => r.right)) - W, -Math.min(...b.map(r => r.left)))); }""")
                if o > 0: wide.append((w, l or 'ar', p, o))
    ok(not wide, 'website: no page is wider than the screen and every button of the bar is on it, seven languages, 360 to 1440 %s' % wide[:4])
    g2.set_viewport_size({'width': 1280, 'height': 800}); g2.goto('https://site.test/tl/index.html', wait_until='load')
    if g2.locator('#mn').is_visible(): g2.click('#mn')
    ok(g2.locator('#nl a[data-page=pricing]').is_visible() and g2.evaluate("document.querySelector('#nl a[data-page=pricing]').getBoundingClientRect().right <= innerWidth"), 'website: the menu of the Filipino page opens on a laptop')
    # an application form has no print button (the owner, 27 Dec 2026), its two buttons stand apart, and a mobile the browser filled in without its zero is taken
    for p in ('partners.html', 'accountants.html'):
        g2.goto('https://site.test/' + p, wait_until='load'); pr = g2.locator('[data-pr-open]').count()
        r = g2.evaluate("""() => { document.querySelectorAll('#lfap [data-step]').forEach(x => { x.hidden = x.dataset.step !== '2'; }); lfback.hidden = false; const a = lfback.getBoundingClientRect(), b = lfnext.getBoundingClientRect(), f = lfap.elements.phone;
          return [Math.max(a.left - b.right, b.left - a.right) >= 8, ...['551234567', '+966 55 123 4567', '00966551234567', '٠٥٥١٢٣٤٥٦٧', '0551234567', '12345'].map(v => { f.value = v; f.dispatchEvent(new Event('change')); return f.value; })]; }""")
        ok(pr == 0 and r == [True] + ['0551234567'] * 5 + ['12345'], 'website %s: no print button in the application, its buttons stand apart, a mobile is taken however it is filled in %s' % (p, r))
    g2.goto('https://site.test/tools.html', wait_until='load'); ok(g2.locator('form.tool [data-pr-open]').count() > 30, 'website tools: every calculator still prints')
    vis = lambda: [i for i in ('lfback', 'lfnext', 'lfsend') if g2.locator('#' + i).is_visible()]
    arab = []
    for l in LANGS:
        g2.goto('https://site.test/' + (l + '/' if l else '') + 'partners.html', wait_until='load')
        t = ' '.join(g2.locator('#lfap option').all_inner_texts())
        if l not in ('', 'ur') and re.search('[\u0621-\u064a]', t): arab.append(l)
        if l == 'ur' and 'مكتب محاماة' in t: arab.append(l)
    ok(not arab, 'partners (G37): office types and cities in the language of the page %s' % arab)
    g2.goto('https://site.test/partners.html', wait_until='load'); s1 = vis()
    g2.fill('#lfap [name=name]', 'مكتب'); g2.select_option('#lfap [name=ft]', 'individual'); g2.fill('#lfap [name=lic]', 'L-1'); g2.select_option('#lfap [name=city]', 'الرياض'); g2.fill('#lfap [name=addr]', 'حي العليا'); g2.fill('#lfap [name=cnt]', '2'); g2.check('#lfap [name=sp] >> nth=0'); g2.click('#lfnext'); s2 = vis()
    g2.fill('#lfap [name=contact]', 'محام'); g2.select_option('#lfap [name=role]', 'owner'); g2.fill('#lfap [name=plic]', '٤٤١'); g2.fill('#lfap [name=email]', 'f@example.com')
    g2.evaluate("document.querySelector('#lfap [name=phone]').value = '٠٥٥١١١٠٠٠٠'"); g2.click('#lfnext'); s3 = vis()   # set without typing, as an autofill does
    ok(s1 == ['lfnext'] and s2 == ['lfback', 'lfnext'], 'partners (G43): «next» alone on the first step, «back» and «next» on the second %s' % [s1, s2])
    ok(s3 == ['lfback', 'lfsend'], 'partners (G44): a mobile in Arabic digits passes, and «send» shows on the last step only %s %s' % (s3, g2.inner_text('#lfmsg')))
    # printing (owner 2026-12-27): the page asks what to print, the text comes before the calculator, related guides never print
    c3 = b.new_context(viewport={'width': 1200, 'height': 900}); c3.route(re.compile(r'^https?://'), lambda r: r.abort()); c3.route('https://site.test/**', disk); g3 = c3.new_page()
    g3.add_init_script("window.__n = 0; window.print = () => { window.__n++; }")
    SEE = "() => { const v = s => { const e = document.querySelector(s); return !!e && e.getClientRects().length > 0; }; return [v('article.kn-policy'), v('form.tool:not([hidden])'), v('.kn-more'), v('.kn-cta'), v('.pbrand'), v('header')]; }"
    def printed(mode, opener='article [data-pr-open]'):
        g3.click(opener)
        if mode is not None: g3.wait_for_selector('#prd[open]'); g3.click('[data-pr=%s]' % mode)
        g3.emulate_media(media='print'); r = g3.evaluate(SEE); g3.emulate_media(media='screen'); g3.evaluate("window.dispatchEvent(new Event('afterprint'))"); return r
    badp = []
    for l in ('', 'en', 'ur'):
        g3.goto('https://site.test/' + (l + '/' if l else '') + 'blog-end-of-service.html', wait_until='load')
        if not g3.evaluate("document.querySelector('article.kn-policy').getBoundingClientRect().bottom < document.querySelector('form.tool').getBoundingClientRect().top"): badp.append((l, 'the calculator is before the text'))
        for m, want in (('both', [True, True]), ('text', [True, False]), ('tool', [False, True])):
            r = printed(m)
            if r != want + [False, False, True, False]: badp.append((l, m, r))
        g3.goto('https://site.test/' + (l + '/' if l else '') + 'blog-article-80-81.html', wait_until='load'); r = printed(None)
        if r != [True, False, False, False, True, False] or g3.evaluate('window.__n') != 1: badp.append((l, 'guide without a calculator', r))
    ok(not badp, 'print: the text, the calculator or both, without the related guides, in the order text then calculator %s' % badp[:3])
    g3.goto('https://site.test/tools.html#teos', wait_until='load'); g3.fill('#teos [name=wage]', '12345'); r = printed('tool', '#teos [data-pr-open]')
    g3.click('#teos [data-pr-open]'); g3.click('[data-pr=both]'); g3.wait_for_url('**/blog-end-of-service.html'); until(g3, 'window.__n === 1')
    ok(r[1] and not r[2] and g3.input_value('#teos [name=wage]') == '12345', 'print: a calculator prints alone, or with its guide and the same figures')
    # the request form (0392): required fields, Arabic digits typed once, what is sent, and the thank-you; nothing leaves this machine
    import json
    rc = b.new_context(locale='ar-SA', viewport={'width': 1280, 'height': 900}); sent = []
    def rq(r):
        h = {'access-control-allow-origin': '*', 'access-control-allow-headers': '*'}
        if 'rpc/site_request' not in r.request.url: return r.abort()
        if r.request.method == 'POST': sent.append(json.loads(r.request.post_data)['p'])
        r.fulfill(status=204, headers=h)
    rc.route(re.compile(r'^https?://'), rq); g = rc.new_page()
    for lc, word in (('', 'وصلنا طلبك'), ('en/', 'We received your request')):
        g.goto('file://' + os.path.join(SITE, lc, 'request.html') + '?t=trial'); g.click('#rqs'); g.wait_for_timeout(100); ok(g.inner_text('#rqm') != '' and len(sent) == (1 if lc else 0), 'request form (%s): an empty form is not sent' % (lc or 'ar'))
        g.fill('#rq [name=name]', 'سعد التجربة'); g.click('#rq [name=phone]'); g.keyboard.type('٠٥٠١١١٢٣٩٢'); g.fill('#rq [name=email]', 'a@b.example'); g.fill('#rq [name=company]', 'شركة'); g.select_option('#rq [name=size]', '151-500'); g.check('#rq [value=hr]'); g.click('#rqs')
        until(g, "() => !document.getElementById('rqd').hidden", ms=5000)
        ok(sent[-1]['phone'] == '0501112392' and sent[-1]['kind'] == 'trial' and sent[-1]['needs'] == ['hr'] and word in g.inner_text('#rqd') and g.is_visible('#rqt'), 'request form (%s): sent once with the mobile as 05XXXXXXXX, then the thank-you' % (lc or 'ar'))
    # the review of 1 January 2027: what is wrong is said under each box; landlines and other countries are taken; a name of digits is not; and when the
    # connection is down he keeps his details and sends them himself
    for lc, w1, w2 in (('', 'اكتب اسمك الكامل', 'تعذر الاتصال بالإنترنت'), ('hi/', 'अपना पूरा नाम', 'इंटरनेट')):
        g.goto('file://' + os.path.join(SITE, lc, 'request.html')); g.fill('#rq [name=name]', '12345'); g.click('#rqs'); g.wait_for_timeout(80)
        ok(w1 in g.inner_text('#fe-name') and g.locator('#rq .fe').count() == 5, 'request form (%s): each box says what is wrong with it, a name of digits too' % (lc or 'ar'))
        g.fill('#rq [name=name]', 'سعد'); ok(g.locator('#fe-name').count() == 0, 'request form (%s): and stops when it is put right' % (lc or 'ar'))
        seen = g.evaluate("v => { const f = document.querySelector('#rq [name=phone]'); return v.map(x => { f.value = x; f.dispatchEvent(new Event('change')); return f.value }) }", ['+966 11 222 3333', '0112223333', '920012345', '+971 50 123 4567', '00971501234567', '٠٥٥١٢٣٤٥٦٧'])
        ok(seen == ['0112223333', '0112223333', '920012345', '+971501234567', '+971501234567', '0551234567'], 'request form (%s): landline, unified and foreign numbers as the database keeps them %s' % (lc or 'ar', seen))
        g.fill('#rq [name=phone]', '+971501234567'); g.fill('#rq [name=email]', 'a@b.example'); g.fill('#rq [name=company]', 'شركة'); g.select_option('#rq [name=size]', '151-500')
        n9 = len(sent); rc.set_offline(True); rc.unroute(re.compile(r'^https?://')); rc.route(re.compile(r'^https?://'), lambda r: r.abort()); g.click('#rqs'); until(g, "() => !document.getElementById('rqx').hidden", ms=5000)
        ok(len(sent) == n9 and w2 in g.inner_text('#rqm') and 'fetch' not in g.inner_text('#rqm') and '%2B971501234567' in g.get_attribute('#rqw', 'href') and g.get_attribute('#rqe', 'href').startswith('mailto:') and g.is_visible('#rq'), 'request form (%s): with no connection he is told so and sends it by WhatsApp or e-mail' % (lc or 'ar'))
        rc.set_offline(False); rc.unroute(re.compile(r'^https?://')); rc.route(re.compile(r'^https?://'), rq)
    # no sum from a number that cannot be, in every calculator and every language; the options too are in the page's language
    for lc, neg, zero, one in (('', 'القيمة السالبة', 'أكبر من صفر', 'من 1 فأكثر'), ('en/', 'Negative', 'above zero', '1 or more'), ('zh/', '不接受负数', '大于零', '至少为 1')):
        g.goto('file://' + os.path.join(SITE, lc, 'tools.html')); g.wait_for_timeout(200)
        r = g.evaluate("""() => { const o = { first: [], neg: [], zero: [], bad: [] }; document.querySelectorAll('form.tool').forEach(f => { const t = () => f.querySelector('.tout').innerText, fire = () => f.dispatchEvent(new Event('input')), n = [...f.querySelectorAll('input[type=number]')]; if (!n.length) return;
            fire(); if (f.querySelector('.terr') || /NaN|Invalid|Infinity|undefined/.test(t())) o.first.push(f.id); const k = n[0].value; n[0].value = '-5'; fire(); if (!f.querySelector('.terr')) o.neg.push(f.id); else o.negText = t();
            n[0].value = '0'; fire(); if (/NaN|Invalid|Infinity|undefined|(^|[^\\d])-\\d/.test(t())) o.bad.push(f.id + ':' + t().slice(0, 60)); n[0].value = '9999999999999999'; fire(); if (/NaN|Invalid|Infinity/.test(t())) o.bad.push(f.id + ' big'); n[0].value = k; fire(); });
          const p = document.getElementById('tnet'); p.basic.value = '0'; p.dispatchEvent(new Event('input')); o.zero = p.querySelector('.tout').innerText; const q = document.getElementById('tprob'); q.ex.value = '99999999'; q.dispatchEvent(new Event('input')); o.prob = q.querySelector('.tout').innerText; o.opt = document.querySelector('#teos option').text; return o }""")
        ok(not r['first'] and not r['neg'] and not r['bad'] and neg in r['negText'] and zero in r['zero'] and 'Invalid' not in r['prob'], 'calculators (%s): zero, negative and huge numbers are refused in plain words %s' % (lc or 'ar', r))
        ok(lc == 'en/' or 'Employer' not in r['opt'], 'calculators (%s): the options are in the language of the page (%s)' % (lc or 'ar', r['opt']))
        g.goto('file://' + os.path.join(SITE, lc, 'pricing.html')); g.fill('#pq [name=n]', '0'); ok(one in g.inner_text('#pq .tout') and '699' not in g.inner_text('#pq .tout'), 'price calculator (%s): zero employees has no price' % (lc or 'ar')); g.fill('#pq [name=n]', '30')
        ok(('Best fit' in g.inner_text('#pq .tout')) == (lc == 'en/'), 'price calculator (%s): its sentence is in the language of the page' % (lc or 'ar'))
        g.goto('file://' + os.path.join(SITE, lc, 'one-system.html')); g.fill('#osf [name=emp]', '-3'); ok(one in g.inner_text('#osr'), 'one system (%s): nor a number below one' % (lc or 'ar'))
    # the terms open in the language of the page he came from
    g.goto('file://' + os.path.join(SITE, 'hi', 'request.html')); g.evaluate("document.addEventListener('click', e => e.preventDefault())"); g.click('a[href*="#/privacy"] >> nth=0'); ok(g.evaluate("localStorage.getItem('waad.lang') + localStorage.getItem('waad.xl')") == '"en""hi"', 'the privacy policy opens in the language of the page')
    g.evaluate('localStorage.clear()')
    # the regulation news is newest first, a date gone by says so, and the public updates carry no step numbers of the database
    g.goto('file://' + os.path.join(SITE, 'news.html')); yy = g.eval_on_selector_all('.kn-rel .ud > .ar', "x => x.map(e => e.textContent)"); MO = ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر']
    dd = [(int(m.group(3)), MO.index(m.group(2)), int(m.group(1))) for m in (re.search(r'(\d+) (\S+) (\d{4})', y) for y in yy) if m]; ok(len(dd) > 5 and dd == sorted(dd, reverse=True), 'news: newest first'); ok(g.locator('[data-past="2026-12-31"]').first.is_visible(), 'news: a deadline gone by says so')
    for lc in ('', 'en', 'zh', 'bn'): ok(not re.search(r'[(（]0[0-4]\d\d', g.goto('file://' + os.path.join(SITE, lc, 'updates.html')) and g.inner_text('main')), "what's new (%s): no internal step numbers" % (lc or 'ar'))
    # the published folder: the page for a wrong address at its root, and none of the sources
    import tempfile, subprocess
    pd = os.path.join(tempfile.mkdtemp(), 'out'); subprocess.run([sys.executable, os.path.join(SITE, '..', '.github', 'scripts', 'pages_dir.py'), pd], check=True, stdout=subprocess.DEVNULL)
    n404 = open(os.path.join(pd, '404.html'), encoding='utf-8').read(); left = [f for dr, _, fs in os.walk(pd) for f in fs if f == 'layout.html' or f.endswith(('.py', '.tsv'))]
    ok('الصفحة غير موجودة' in n404 and not re.search(r'(?:href|src)="(?!https://)', n404) and not left and os.path.exists(os.path.join(pd, 'site', 'kb', 'labor_law.json')) == os.path.exists(os.path.join(SITE, 'kb', 'labor_law.json')), 'published folder: a wrong address shows our own page, and the sources stay out %s' % left[:3])
    # its steps are counted once a visit, with the page it was opened from, and nothing of what was typed goes with them (0400)
    fc = b.new_context(locale='ar-SA', viewport={'width': 1280, 'height': 900}); steps = []
    def fq(r):
        u = r.request.url
        if u.startswith('https://site.test/'):
            f = os.path.join(SITE, u.split('site.test/')[1].split('?')[0].split('#')[0] or 'index.html'); return r.fulfill(path=f) if os.path.isfile(f) else r.fulfill(status=404, body='')
        if 'rpc/site_' not in u: return r.abort()
        if r.request.method == 'POST' and 'site_funnel_hit' in u: steps.append(json.loads(r.request.post_data))
        r.fulfill(status=204, headers={'access-control-allow-origin': '*', 'access-control-allow-headers': '*'})
    fc.route(re.compile(r'^https?://'), fq); g4 = fc.new_page(); g4.goto('https://site.test/pricing.html'); n0 = len(steps); g4.locator('main a[href="request.html?t=trial"]:visible').first.click(); g4.wait_for_url('**/request.html?t=trial'); until(g4, "() => !!window.WAAD_STEP")
    g4.fill('#rq [name=name]', 'سعد التجربة'); g4.fill('#rq [name=phone]', '0501112392'); g4.fill('#rq [name=email]', 'a@b.example'); g4.fill('#rq [name=company]', 'شركة'); g4.select_option('#rq [name=size]', '151-500')
    g4.reload(); until(g4, "() => !!window.WAAD_STEP"); g4.fill('#rq [name=name]', 'سعد التجربة'); g4.fill('#rq [name=phone]', '0501112392'); g4.fill('#rq [name=email]', 'a@b.example'); g4.fill('#rq [name=company]', 'شركة'); g4.select_option('#rq [name=size]', '151-500'); g4.click('#rqs')
    until(g4, "() => !document.getElementById('rqd').hidden", ms=5000); g4.wait_for_timeout(200)
    ok(n0 == 0 and steps == [{'p_step': k, 'p_page': 'pricing', 'p_source': 'direct'} for k in ('opened', 'started', 'sent')], 'request form: opened, begun and sent are counted once a visit with the page they came from, and nothing typed goes along %s' % steps[:4])
    g.goto('file://' + os.path.join(SITE, 'tools.html')); g.fill('#teos input[name=wage]', ''); g.click('#teos input[name=wage]'); g.keyboard.type('٥٢٠٠'); ok(g.input_value('#teos input[name=wage]') == '5200', 'website: Arabic digits typed in a calculator are written once')
    # the greeting (0392): Rasheed's chat opens by itself, he writes the welcome, never over the headline; a question goes to him; closed, it stays away
    gc = b.new_context(locale='ar-SA', viewport={'width': 1440, 'height': 800}); gc.route(re.compile(r'^https?://'), lambda r: r.abort()); g = gc.new_page()
    g.goto('file://' + os.path.join(SITE, 'index.html') + '?greet=1'); until(g, "() => document.getElementById('greet').classList.contains('told')", ms=9000)
    ok(g.evaluate("() => { const a = document.getElementById('greet').getBoundingClientRect(), h = document.querySelector('.hph h1').getBoundingClientRect(), r = document.getElementById('asbtn').getBoundingClientRect(); return a.top >= h.bottom && a.bottom <= r.top && Math.abs(a.right - r.right) < 2; }") and 'أهلا بك في وعد' in g.inner_text('#greet'), 'greeting: Rasheed opens above his button, writes the welcome, and leaves the headline in view')
    ok(g.is_visible('#greet a[href="request.html"]') and not g.evaluate('!!window.waadAssistant'), 'greeting: it offers the demo itself, and his files are not loaded yet')
    g.fill('#grq', 'كم السعر؟'); g.press('#grq', 'Enter'); until(g, "() => document.querySelectorAll('#aspanel.on .asm').length >= 3", ms=15000)
    ok(not g.is_visible('#greet') and g.locator('#aspanel .asm.me').inner_text() == 'كم السعر؟', 'greeting: a question written there is answered by Rasheed')
    g.evaluate("localStorage.removeItem('waad.greet')"); g.reload(); until(g, "() => !document.getElementById('greet').hidden", ms=5000); g.click('#grx'); g.reload(); g.wait_for_timeout(900); ok(not g.is_visible('#greet'), 'greeting: closed, it stays away')
    g.evaluate("localStorage.setItem('waad.greet', Date.now() - 31 * 6e4)"); g.reload(); g.wait_for_timeout(900); ok(g.is_visible('#greet'), 'greeting: back on the next visit, half an hour later')
    g.evaluate("localStorage.setItem('waad.greet', 'done')"); g.reload(); g.wait_for_timeout(900); ok(not g.is_visible('#greet'), 'greeting: never again after a request')
    ok(all('اطلب عرضا<' not in open(os.path.join(SITE, f), encoding='utf8').read() for f in ('index.html', 'modules.html', 'about.html', 'one-system.html')) and g.locator('.hph a[href="request.html"]:has-text("اطلب عرضا توضيحيا")').count() == 1 and g.locator('header a[href="request.html"]:visible').count() == 1 and g.locator('header a[href="request.html"]:has-text("اطلب عرضا توضيحيا")').count() == 2 and g.locator('.band').count() == 0, 'website: one wording for the demo button, in the top bar too')
    b.close()
print('%d failed' % len(fails))
sys.exit(1 if fails else 0)
