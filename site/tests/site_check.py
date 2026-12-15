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
xl = zipfile.ZipFile(os.path.join(SITE, 'files', 'waad-security-questionnaire.xlsx')).read('xl/workbook.xml').decode()
ok(xl.count('<sheet ') == 6 and 'ضوابط الحوسبة السحابية' in xl, 'procurement: the Excel pack has the read-me, provider, questionnaire, NCA, PDPL and providers sheets')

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
    ok('1,299' in g.inner_text('#pq .tout') and '2,499' in g.inner_text('#pq .tout'), 'pricing: the price calculator works (40 employees who sell = Numow 1,299, Riyada 2,499)')
    # «مساعد وعد» on the website: loads on demand, prices from the published plans, answers from the knowledge centre
    g.goto('file://' + os.path.join(SITE, 'index.html')); g.click('#asbtn'); g.wait_for_selector('#aspanel.on #asq')
    sa = lambda q: (g.fill('#asq', q), g.press('#asq', 'Enter'), g.wait_for_timeout(150), g.locator('#aspanel .asm.bot').last.inner_text())[-1]
    ok('1,299' in sa('عندي 40 موظف كم ادفع') and 'أساس: \u2066\u20c1 999' in sa('عندي 40 موظف كم ادفع'), 'website assistant: works out the price from the headcount (40 = Asas 699 + 20 × 15 = 999, Numow 1,299)')
    ok('المادة 75' in sa('كم مدة الإشعار'), 'website assistant: answers the Labor Law with its article (notice, Art. 75)')
    sa('ابي اجرب'); ok('start=signup' in g.locator('#aspanel .asm.bot').last.inner_html(), 'website assistant: «I want to try» links to the free trial')
    # the Labor Law itself (site/kb/labor_law.json, official text from the Bureau of Experts)
    r = sa('المادة 53'); ok('مائة وثمانين' in r and 'م/44' in r, 'website assistant: an article by number shows the text in force after M/44 (probation 180 days)')
    ok('السابعة والسبعون' in sa('المادة السابعة والسبعين'), 'website assistant: an article by its name in words')
    ok('أُلغيت' in sa('المادة 156'), 'website assistant: a repealed article says so, with its decree')
    r = sa('كم مدة فترة التجربة'); ok('180' in r and 'التجربة المجانية' not in r and g.locator('#aspanel .asm.bot').last.locator('details.aslawx').count() == 1, 'website assistant: «probation period» is the Labor Law (not the free trial), with the article\'s official text')
    b.close()
print('%d failed' % len(fails))
sys.exit(1 if fails else 0)
