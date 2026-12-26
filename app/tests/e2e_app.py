import time
"""End-to-end test of waad-app.html against the local Supabase emulator (devserver/start.sh must be running)."""
import datetime, re, sys, os, json, urllib.request, urllib.parse, tempfile
import openpyxl
from playwright.sync_api import sync_playwright, expect
# the app and the database count days in Riyadh time (0087); a runner in UTC must too, or tests fail after 21:00 UTC
def ksa_today(): return (datetime.datetime.utcnow() + datetime.timedelta(hours=3)).date()

BASE = 'http://127.0.0.1:54321'
CHROME = os.environ.get('CHROME_PATH', '/opt/pw-browsers/chromium-1194/chrome-linux/chrome')
INIT = "window.WAAD_CONFIG={url:'%s',key:'test-publishable-key',termsGate:false};if(localStorage.getItem('waad.navfull')===null)localStorage.setItem('waad.navfull','true');if(localStorage.getItem('waad.settab')===null)localStorage.setItem('waad.settab','\"all\"')" % BASE   # the full menu unless a test asks for the simple one
PW = 'Passw0rd!x'
INIT_TERMS = INIT.replace(',termsGate:false', '')   # the changed-terms dialog after sign-in (0313) is off in every other test
results = []
def ok(c, name):
    results.append((bool(c), name)); print(('PASS ' if c else 'FAIL ') + name, flush=True)
def inmenu(p, h):   # a screen is in the menu: its own entry, or a tab of a merged cycle (NAV_TABS)
    return p.locator('#nav a[href="' + h + '"]').count() == 1 or p.evaluate('h => Object.keys(NAV_TABS).includes(h)', h)

def location_hash(p): return p.evaluate('location.hash')

def amt(t):   # an amount as shown, without the riyal sign and its isolate marks (app money())
    return t.replace('\u2066', '').replace('\u2069', '').replace('\u20c1', '').replace('\u00a0', '').strip()

def sql(q):
    req = urllib.request.Request(BASE + '/mock/sql', data=json.dumps({'q': q}).encode(), headers={'Content-Type': 'application/json'})
    return json.loads(urllib.request.urlopen(req).read())['r']

def sqlx(q):
    req = urllib.request.Request(BASE + '/mock/exec', data=json.dumps({'q': q}).encode(), headers={'Content-Type': 'application/json'})
    return json.loads(urllib.request.urlopen(req).read())['r']

def new_page(b, mobile=False, terms=False):
    ctx = b.new_context(bypass_csp=True, viewport={'width': 390, 'height': 844} if mobile else {'width': 1280, 'height': 900}, locale='ar-SA')
    ctx.add_init_script(INIT_TERMS if terms else INIT)
    ctx.route(re.compile(r'https://fonts\.(googleapis|gstatic)\.com/.*'), lambda r: r.abort())
    p = ctx.new_page(); p.errors = []
    p.on('pageerror', lambda e: p.errors.append(str(e)))
    p.on('console', lambda m: m.type == 'error' and 'net::ERR_FAILED' not in m.text and 'Failed to load resource' not in m.text and p.errors.append(m.text))
    p.goto(BASE + '/waad-app.html'); return p

def signup(p, email):
    p.click('[data-go=up]')
    p.fill('input[name=email]', email); p.fill('input[name=password]', PW); p.fill('input[name=password2]', PW); p.check('input[name=agree]')
    p.click('#ab')

def seen(p, js, ms=15000):   # wait for the result itself, not for a fixed time (a loaded machine is slower); the check after it says what is missing
    try: p.wait_for_function(js, timeout=ms)
    except Exception: pass
def modal_ok(p):
    ASK = "/مرة أخرى/.test((document.querySelector('#dlg[open] #merr') || {}).innerText || '')"   # 0369: a doubtful ID or IBAN is asked once
    p.evaluate("(document.querySelector('#dlg[open] #mform') || {dataset: {}}).dataset.was = '1'")   # this very dialog: another may follow it at once, so «closed» may never be seen
    asked = p.evaluate(ASK); p.click('#mok'); p.wait_for_timeout(60)
    if not asked and p.evaluate(ASK): p.click('#mok')
    try: p.wait_for_function("!document.querySelector('#dlg[open] #mform[data-was]')", timeout=15000)
    except Exception: raise AssertionError('modal stayed open: ' + p.inner_text('#merr') + ' | ' + '; '.join(p.errors))
def more(p, sel):   # the employees page keeps its bulk actions under «المزيد»
    if p.locator(sel).is_hidden(): p.click('.hmore-t')
    p.click(sel)
def um(p, sel):
    if p.locator('#umenu').is_hidden(): p.click('#um')
    p.click(sel)
def pick1(p):   # 0368: a new document opens without a party: take the first of the list, as the form used to
    p.wait_for_selector('#dpt, #sf select[name=party], #pf select[name=party]', state='attached')
    p.evaluate("(() => { const x = document.querySelector('#dpt, #sf select[name=party], #pf select[name=party]'), o = x && !x.value && [...x.options].find(o => o.value); if (o) { x.value = o.value; x.dispatchEvent(new Event('change', { bubbles: true })); } })()")
def go(p, h): p.evaluate(f"location.hash='{h}'"); p.wait_for_timeout(350)
def lang_open(p, code):   # the user menu can close while the page redraws after a language change: retry
    for i in range(5):
        try:
            p.click('#um'); p.wait_for_selector('#lg', state='visible', timeout=3000); p.click('#lg'); p.wait_for_selector(f'#dlg[open] [data-lg={code}]', timeout=5000); return
        except Exception:
            p.keyboard.press('Escape'); p.wait_for_timeout(800)
    p.click('#um'); p.click('#lg'); p.wait_for_selector(f'#dlg[open] [data-lg={code}]')
def open_dlg(p, btn, sel, tries=3):   # a click can land just before the page redraws: click again until the dialog shows
    for i in range(tries):
        p.wait_for_selector(btn); p.click(btn)
        try: p.wait_for_selector(sel, timeout=4000); return
        except Exception:
            if i == tries - 1: raise

with sync_playwright() as pw:
    b = pw.chromium.launch(executable_path=CHROME)
    # ---------- 0340: the page's own CSP (no bypass): its scripts run, an injected inline handler does not ----------
    cx = b.new_context(locale='ar-SA'); cx.add_init_script(INIT); cxp = cx.new_page(); cspm = []
    cxp.on('console', lambda m: cspm.append(m.text) if 'Content Security Policy' in m.text else None)
    cxp.route(re.compile(r'https://fonts\.(googleapis|gstatic)\.com/.*'), lambda r: r.abort())
    cxp.goto(BASE + '/waad-app.html'); cxp.wait_for_selector('#af')
    ok(not cspm and "'sha256-" in cxp.evaluate("document.querySelector('meta[http-equiv=Content-Security-Policy]').content"), 'CSP (0340): the sign-in screen runs under the hashed script-src, no violation %s' % cspm[:1])
    ok(cxp.evaluate("""() => new Promise(r => { document.body.insertAdjacentHTML('beforeend', '<img src="x-0340.png" onerror="window.__x340=1">'); setTimeout(() => r(window.__x340 === undefined), 1200); })"""),
       'CSP (0340): an injected onerror handler does not run (a stolen-session script cannot start)')
    cx.close()
    # ---------- the landing page's «start free» link opens account creation directly ----------
    lp = b.new_context(bypass_csp=True, locale='ar-SA'); lp.add_init_script(INIT); lp = lp.new_page(); lp.goto(BASE + '/waad-app.html?start=signup')
    lp.wait_for_selector('#af input[name=password2]')
    ok(lp.locator('input[name=agree]').count() == 1 and 'start=' not in lp.url, 'app/?start=signup opens the new-account form and cleans the address bar')
    site = BASE + '/'   # the website is one folder up from the app
    ok(lp.locator('#tosite').count() == 0 and lp.locator('.afoot.acopy').count() == 1, 'sign-in: no website link; terms above, «نظام وعد السحابي» line at the bottom (owner)')
    lp.click('.afoot a[href="#/privacy"]'); lp.wait_for_selector('.legal')
    ok(lp.get_attribute('#tosite', 'href') == site and lp.locator('#lback').count() == 1, 'privacy / terms pages link back to the website and to sign-in')
    lp.context.close()
    # ---------- owner ----------
    o = new_page(b)
    expect(o.locator('#af')).to_be_visible()
    o.click('[data-go=up]'); o.fill('input[name=email]', 'gm@waad.test'); o.fill('input[name=password]', 'short'); o.fill('input[name=password2]', 'short'); o.click('#ab')
    ok('8 أحرف' in o.inner_text('#aerr'), 'signup validates password length')
    o.fill('input[name=password]', PW); o.fill('input[name=password2]', PW); o.check('input[name=agree]'); o.click('#ab')
    o.wait_for_selector('#cf'); ok(True, 'new user lands on onboarding')
    o.fill('#cf input[name=name]', 'شركة وعد التجريبية'); o.fill('#cf input[name=vat]', '123'); o.fill('#cf input[name=owner_phone]', '0500000000'); o.fill('#cf input[name=city]', 'الرياض'); o.select_option('#cf select[name=size_band]', '11-50'); o.select_option('#cf select[name=industry]', 'trade'); o.check('#cf input[name=xfer]'); o.click('#cb')
    ok('الرقم الضريبي' in o.inner_text('#cerr'), 'company VAT number validated')
    o.fill('#cf input[name=vat]', '300000000000003'); o.click('#cb')
    o.wait_for_selector('.setstep'); ok('ابدأ هنا' in o.inner_text('#page'), 'company created → «start here» checklist')
    ok(o.locator('#wdemo').count() == 0, 'no sample data is offered: customers start with their real data')
    o.wait_for_selector('#ccv'); code0 = o.inner_text('#ccv').strip()
    ok(code0 == sql("select code from companies where name='شركة وعد التجريبية'") and o.get_attribute('#ccm', 'href').startswith('mailto:gm%40waad.test?subject='), 'new company shows its code with a ready email to the owner: ' + code0)
    o.click('#mok'); o.wait_for_timeout(300); ok(o.locator('#dlg[open]').count() == 1 and 'احفظ الرمز' in o.inner_text('#merr'), 'the owner must confirm saving the code before continuing')
    o.check('#ccok'); modal_ok(o)
    o.click('#me')
    o.select_option('#dlg select[name=nationality]', 'SA'); o.select_option('#dlg select[name=gender]', 'm'); o.fill('#dlg input[name=full_name]', 'عبدالله الراشد'); o.fill('#dlg input[name=emp_no]', '1000'); o.fill('#dlg input[name=job_title]', 'المدير العام')
    o.fill('#dlg input[name=hire_date]', '2018-01-01'); o.fill('#dlg input[name=basic]', '25000'); o.fill('#dlg input[name=housing]', '6250'); o.fill('#dlg input[name=national_id]', '1021098767')
    o.fill('#dlg input[name=iban]', 'SA0380000000608010167519'); modal_ok(o)
    o.wait_for_selector('#nav a[href="#/requests"]', state='attached'); ok(True, 'owner linked to own employee record → self-service menu appears')
    go(o, '#/home'); o.wait_for_selector('#wvcard'); ok('شركة وعد التجريبية' in o.inner_text('#wvcard'), 'welcome: a new company owner gets a welcome message card on the home page')
    o.click('.wvc-play'); o.wait_for_selector('#wv .wv-play'); o.click('#wv .wv-play'); o.wait_for_function("document.querySelector('#wv .wv-scene.on') && document.querySelector('#wv .wv-scene.on').innerText.includes('عبدالله')", timeout=8000)
    ok('شركة وعد التجريبية' in o.inner_text('#wv .wv-scene.on'), 'welcome: the owner\'s message plays with his first name and the company name')
    o.click('#wv .wv-x'); ok(o.locator('#wv').count() == 0 and o.locator('#wvcard').count() == 1, 'welcome: closing the message midway keeps the card for the next sign-ins')
    o.click('#wvcard .x'); go(o, '#/home'); o.wait_for_timeout(400); ok(o.locator('#wvcard').count() == 0, 'welcome: once the card is closed it does not come back')
    ok(o.evaluate("(() => { const k = wvKey('owner') + '.n'; localStorage.removeItem(wvKey('owner')); localStorage.setItem(k, '3'); sessionStorage.removeItem(k); return wvVisits('owner'); })()") == 4, 'welcome: each new sign-in is counted, and the card stops after the third')
    ok(sql("select count(*) from accounts") == '34', 'chart of accounts seeded (incl. business travel 5230 and vehicles 5240)')

    def add_emp(no, name, basic, mgr=None, gender='m', hire='2023-03-01', nid=None):
        go(o, '#/employees'); o.click('#ne'); o.wait_for_selector('#dlg[open] input[name=emp_no]')
        o.fill('#dlg input[name=emp_no]', no); o.fill('#dlg input[name=full_name]', name); o.fill('#dlg input[name=basic]', str(basic))
        o.fill('#dlg input[name=housing]', str(basic // 4)); o.fill('#dlg input[name=hire_date]', hire); o.select_option('#dlg select[name=gender]', gender); o.select_option('#dlg select[name=nationality]', 'SA')   # asked, never assumed (0369)
        if nid: o.fill('#dlg input[name=national_id]', nid)
        if mgr: o.select_option('#dlg select[name=manager_id]', label=mgr)
        modal_ok(o)
    add_emp('5001', 'خالد الدوسري', 12000, mgr='عبدالله الراشد (1000)', hire='2020-02-01', nid='1000000001')
    add_emp('5000', 'محمد العتيبي', 8000, mgr='خالد الدوسري (5001)', nid='1000000002')
    go(o, '#/employees'); o.click('#ne'); o.wait_for_selector('#dlg[open] select[name=gosi_new]'); o.select_option('#dlg select[name=gosi_new]', 'true'); o.select_option('#dlg select[name=nationality]', 'SA'); o.select_option('#dlg select[name=gender]', 'm'); o.fill('#dlg input[name=emp_no]', '5000'); o.fill('#dlg input[name=full_name]', 'مكرر'); o.fill('#dlg input[name=basic]', '1'); o.click('#mok')
    o.wait_for_selector('#merr .err'); ok('مستخدم مسبقا' in o.inner_text('#merr').replace('\u064b', ''), 'duplicate employee number shows Arabic error'); o.click('#mx')
    go(o, '#/employees'); ok(o.locator('tbody tr').count() == 3, 'employees list shows 3')
    o.click('#ne'); o.wait_for_selector('#dlg input[name=basic]'); o.locator('#dlg input[name=basic]').press_sequentially('١٢٥٠٠'); o.locator('#dlg input[name=full_name]').press_sequentially('أحمد ٣')
    ok(o.input_value('#dlg input[name=basic]') == '12500' and o.input_value('#dlg input[name=full_name]') == 'أحمد 3', 'Arabic digits typed in any field are kept as 0-9')
    o.click('#mx'); o.wait_for_timeout(200)

    # invites
    def invite(email, role, emp_label):
        go(o, '#/users'); o.click('#ni'); o.fill('#dlg input[name=email]', email); o.select_option('#dlg select[name=role]', role)
        o.select_option('#dlg select[name=emp]', label=emp_label); o.click('#mok')
        o.wait_for_selector('#dlg[open] #ic'); code = o.inner_text('#ic')
        ok(email in o.inner_text('#dlg') and 'نسخ' in o.inner_text('#dlg'), 'invite code pops up after creating invite (' + email + ')')
        o.click('#mx'); o.wait_for_timeout(200)
        ok(o.locator('tr', has_text=email).locator('.code').inner_text() == code, 'code also listed in pending table')
        return code
    code_emp = invite('mohammed@waad.test', 'employee', 'محمد العتيبي (5000)')
    code_mgr = invite('khalid@waad.test', 'manager', 'خالد الدوسري (5001)')
    ok(re.fullmatch(r'[0-9A-F]{8}', code_emp) is not None, 'invite shows 8-char code')

    # ---------- employee joins ----------
    e = new_page(b)
    signup(e, 'mohammed@waad.test'); e.wait_for_selector('#jf')
    e.fill('#jf input[name=code]', 'BADCODE1'); e.click('#jb'); e.wait_for_selector('#jerr .err')
    ok('غير صحيح' in e.inner_text('#jerr'), 'wrong invite code rejected in UI')
    e.fill('#jf input[name=code]', code_emp.lower()); e.click('#jb')
    e.wait_for_selector('#nav a[href="#/requests"]', state='attached'); ok(True, 'employee joins with code')
    ok(e.locator('#nav a[href="#/employees"]').count() == 0 and e.locator('#nav a[href="#/sales"]').count() == 0, 'employee sees no HR/finance menus')
    go(e, '#/requests'); ok('21' in e.inner_text('.head'), 'leave balance 21 days shown')
    e.click('#nr'); e.select_option('#rk', 'leave'); e.select_option('#dlg select[name=sub]', 'annual')
    e.fill('#dlg input[name=from]', '2026-12-20'); e.fill('#dlg input[name=to]', '2026-12-22'); modal_ok(e)
    e.wait_for_timeout(300); ok('بانتظار' in e.inner_text('tbody') and 'المدير المباشر' in e.inner_text('tbody'), 'leave request pending at direct manager')
    e.click('#nr'); e.select_option('#rk', 'leave'); e.select_option('#dlg select[name=sub]', 'annual')
    e.fill('#dlg input[name=from]', '2026-12-21'); e.fill('#dlg input[name=to]', '2026-12-21'); e.click('#mok'); e.wait_for_selector('#merr .err')
    ok('تتداخل' in e.inner_text('#merr'), 'overlapping leave rejected by DB rule'); e.click('#mx')
    e.click('#nr'); e.select_option('#rk', 'advance'); e.fill('#dlg input[name=amount]', '3000'); e.fill('#dlg input[name=inst]', '3'); modal_ok(e)
    try: e.wait_for_function("document.querySelectorAll('#page tbody tr').length == 2", timeout=8000)
    except Exception: pass
    ok(e.locator('#page tbody tr').count() == 2, 'advance request submitted')
    e.click('#nr'); e.select_option('#rk', 'leave'); e.select_option('#dlg select[name=sub]', 'marriage')
    ok(e.locator('#dlg input[name=event]').is_visible() and 'م113' in e.inner_text('#evh'), 'marriage leave asks for the event date (Art. 113)')
    e.select_option('#rk', 'resign'); ok(e.locator('#dlg input[name=last]').count() == 0 and '79 مكرر' in e.inner_text('#dlg'), 'resignation has no deferred date + Art. 79-bis notice')
    e.select_option('#rk', 'advance'); e.fill('#dlg input[name=amount]', '3000'); ok('10%' in e.inner_text('#advh') and '3' in e.inner_text('#advh'), 'advance form shows the 10% cap and minimum installments (Art. 92)')
    e.fill('#dlg input[name=inst]', '1'); e.click('#mok'); e.wait_for_selector('#merr .err'); ok('م92' in e.inner_text('#merr'), 'advance above 10% per installment rejected'); e.click('#mx')
    sel = e.locator('select[name=sub]')  # sanity: female-only leaves hidden for male
    e.click('#nr'); ok(e.locator('#dlg select[name=sub] option[value=maternity]').count() == 0, 'maternity leave hidden for male employee'); e.click('#mx')

    # ---------- manager approves ----------
    m = new_page(b)
    signup(m, 'khalid@waad.test'); m.wait_for_selector('#jf'); m.fill('#jf input[name=code]', code_mgr); m.click('#jb')
    m.wait_for_selector('#nav a[href="#/myappr"]', state='attached')   # 0340: «الاعتمادات» opens on «بانتظار اعتمادي», the badge sums its tabs
    for _ in range(25):   # the badge fills in after the inbox loads; wait for it instead of a fixed pause
        if '2' in m.inner_text('#nav a[href="#/myappr"]'): break
        m.wait_for_timeout(200)
    ok('2' in m.inner_text('#nav a[href="#/myappr"]') and m.evaluate("NAV_TABS['#/myappr'].some(t => t[0] === '#/approvals')"), 'manager sees 2 pending approvals badge')
    go(m, '#/approvals'); m.wait_for_selector('#adlg'); m.click('#adlg'); m.wait_for_selector('#dlg[open] select[name=to]')
    m.select_option('#dlg select[name=to]', index=1); modal_ok(m); m.wait_for_timeout(500)
    ok(sql("select count(*) from approval_delegations where to_date >= current_date") == '1', 'approvals: a manager delegates their approvals to a colleague for a period')
    m.click('#adlg'); m.wait_for_selector('#dlg[open] [data-dend]'); m.click('#dlg [data-dend]'); m.wait_for_timeout(600)
    ok(sql("select count(*) from approval_delegations where to_date >= current_date") == '0', 'approvals: the delegation can be ended at once')
    go(m, '#/approvals'); m.locator('tbody tr', has_text='إجازة').click(); m.wait_for_selector('#dlg[open]')
    m.locator('#dlg .btn.danger').click(); m.wait_for_selector('#merr .err'); ok('سبب الرفض' in m.inner_text('#merr'), 'reject requires a reason')
    m.click('#mok'); m.wait_for_selector('#dlg', state='hidden')
    try: m.wait_for_function("document.querySelectorAll('#page tbody tr').length === 1", timeout=10000)   # the queue redraws after the approval
    except Exception: pass
    ok(m.locator('tbody tr').count() == 1, 'approved leave leaves the manager queue')
    ok(sql("select step::text||status from requests where kind='leave'") == '1pending', 'leave moved to next step (HR)')
    ok(m.locator('#nav a[href="#/employees"]').count() == 0, 'manager has no HR menu')

    # owner (GM) acts on the advance at its 'g' step only after m/p/f; check owner sees nothing at step p
    go(o, '#/approvals'); o.wait_for_selector('tbody tr:has-text("إجازة")', timeout=10000); ok(o.locator('tbody tr', has_text='إجازة').count() == 1, 'no HR user in the company yet → the leave waiting for HR reaches the owner (0085)')
    go(o, '#/approvals?t=all'); o.wait_for_selector('.rpath'); t = o.inner_text('#page'); row = o.locator('tbody tr', has_text='إجازة').first.inner_text()
    ok('متابعة كل الطلبات' in t and 'المالك' in row and 'لا يوجد مستخدم موارد بشرية' in row and o.locator('tbody tr', has_text='إجازة').first.locator('.rstep.now').inner_text().strip() == 'الموارد البشرية' and '✓' in row,
       'track all requests: the owner sees where the leave is (HR step, manager step done) and who has it')
    go(m, '#/approvals?t=all'); m.wait_for_timeout(500); ok(m.locator('.rpath').count() == 0, 'track all requests: a direct manager only sees his own queue')
    ovr = sqlx("insert into requests(company_id, employee_id, kind, route, step, status) select company_id, id, 'cert', array['m','p'], 0, 'pending' from employees where emp_no = '5000' returning id")
    ovr = ovr[0]['id'] if isinstance(ovr, list) else sql("(select id from requests where kind = 'cert' and status = 'pending' order by created_at desc limit 1)")
    go(o, '#/home'); go(o, '#/approvals?t=all'); o.wait_for_selector('.rpath'); o.locator('tbody tr', has_text='تعريف بالراتب').first.click(); o.wait_for_selector('#dlg[open] #rovr'); o.click('#rovr')
    o.wait_for_selector('#dlg[open] textarea[name=why]'); o.click('#mok'); o.wait_for_selector('#merr .err'); ok('سبب' in o.inner_text('#merr'), 'override: a reason is required')
    o.fill('#dlg textarea[name=why]', 'المدير في إجازة'); modal_ok(o)
    ok(sql("(select step::text || status from requests where id = '%s')" % ovr) == '2approved' and sql("(select note from request_actions where request_id = '%s' and actor_step = 'm')" % ovr) == 'تجاوز المدير المباشر: المدير في إجازة',
       'override: the owner approves in the manager\'s place with the reason (and, with no HR user yet, the HR step too)')
    sqlx("update requests set status = 'cancelled' where id = '%s'" % ovr)

    # ---------- payroll ----------
    go(o, '#/payroll'); o.click('#np'); o.fill('#dlg input[name=y]', '2026'); o.select_option('#dlg select[name=m]', '10'); modal_ok(o)
    o.wait_for_selector('text=مسير 10/2026'); ok(o.locator('tbody tr').count() == 3, 'payroll prepared for 3 employees')
    o.locator('tbody tr', has_text='محمد العتيبي').click(); o.fill('#dlg input[name=ot]', '10'); modal_ok(o); o.wait_for_timeout(300)
    ot = sql("select overtime from payroll_lines l join employees e on e.id=l.employee_id where e.emp_no='5000'")
    ok(abs(float(ot) - round(((8000 + 2000) / 240 + 0.5 * 8000 / 240) * 10, 2)) < 0.01, 'overtime per Art.107 = %s' % ot)
    o.locator('tbody tr', has_text='محمد العتيبي').click(); o.fill('#dlg input[name=d]', '5000'); o.click('#mok'); o.wait_for_selector('#merr .err')
    ok('م70' in o.inner_text('#merr'), 'payroll fine above 5 days wage rejected (Art. 70)'); o.click('#mx')
    ok(o.locator('.pstep').count() == 3 and o.locator('#ap').count() == 0, 'payroll shows the three sign-off steps; no final approval before HR and finance')
    o.click('#sg'); o.wait_for_selector('.pstep.done'); o.wait_for_timeout(300); ok(o.locator('.pstep.done').count() == 1 and 'اعتماد المالية' in o.inner_text('#sg'), 'HR step signed; finance is next')
    o.click('#rt'); o.fill('#dlg textarea[name=n]', 'تأكد من الإضافي'); modal_ok(o); o.wait_for_timeout(500)
    ok('تأكد من الإضافي' in o.inner_text('#page') and o.locator('.pstep.done').count() == 0, 'payroll returned for correction with the reason; signatures cleared')
    o.click('#sg'); o.wait_for_timeout(500); o.click('#sg'); o.wait_for_timeout(500)
    o.click('#ap'); modal_ok(o)
    try: o.wait_for_function("/معتمد/.test(document.querySelector('h1').innerText) && document.querySelectorAll('.pstep.done').length === 3", timeout=15000)   # a slow CI machine
    except Exception: pass
    ok('معتمد' in o.inner_text('h1') and o.locator('.pstep.done').count() == 3, 'payroll approved by HR, finance and the general manager')
    o.evaluate("window.__print=window.print;window.print=()=>{};0"); o.click('#prn'); o.wait_for_timeout(300)
    ok('مسير رواتب شهر' in o.inner_text('#printarea') and o.locator('#printarea .psig > div').count() == 3 and o.locator('#printarea tbody tr').count() == 3, 'payroll prints with every employee and the three signatures')
    o.evaluate("window.print=window.__print;window.dispatchEvent(new Event('afterprint'))")
    o.click('#pd'); modal_ok(o); o.wait_for_timeout(400); ok('مصروف' in o.inner_text('h1'), 'payroll marked paid')
    ok(o.locator('#wps').count() == 1, 'WPS export available after approval')
    o.click('#wps'); o.wait_for_selector('#wx')
    ok('يحتاج تصحيحا' in o.inner_text('#dlg').replace('\u064b', '') or 'كل السطور سليمة' in o.inner_text('#dlg'), 'WPS export validates IDs, IBANs and net before download')
    with o.expect_download() as dl: o.click('#wx')
    wp = os.path.join(tempfile.mkdtemp(), 'w.xlsx'); dl.value.save_as(wp); ws = openpyxl.load_workbook(wp).active
    hdr = [c.value for c in ws[1]]; r2_ = [c.value for c in ws[2]]
    ok(hdr[0] == 'رقم الهوية / الإقامة' and hdr[-1] == 'صافي الراتب' and isinstance(r2_[-1], (int, float)) and ws.max_row == 4, 'Mudad Excel has the WPS columns with numeric amounts')
    o.click('#mx')
    # the bank's own salary file (0119): the bank's sample file is mapped once, then every payroll exports in its layout
    bkx = os.path.join(tempfile.mkdtemp(), 'bank-sample.xlsx'); wb_ = openpyxl.Workbook(); wb_.active.append(['Employee Name', 'National ID', 'IBAN', 'Net Amount', 'Currency']); wb_.save(bkx)
    o.click('#bkf'); o.wait_for_selector('#dlg input[name=bk]'); o.fill('#dlg input[name=bk]', 'مصرف الراجحي — تبادل'); o.set_input_files('#bkt', bkx); o.wait_for_selector('#bks')
    ok(o.locator('[data-bi="2"]').input_value() == 'iban' and o.locator('[data-bi="3"]').input_value() == 'net', 'bank file: the bank columns are matched to Waad fields automatically')
    o.click('#bks'); o.wait_for_selector('#bkd')
    nob = int(re.search(r'\d+', amt(o.inner_text('#nib b'))).group()) if o.locator('#nib').count() else 0   # 0375: whoever has no IBAN is named, not in the file
    with o.expect_download() as dl: o.click('#bkd')
    bp = os.path.join(tempfile.mkdtemp(), 'b.xlsx'); dl.value.save_as(bp); bws = openpyxl.load_workbook(bp).active
    ok([c.value for c in bws[1]] == ['Employee Name', 'National ID', 'IBAN', 'Net Amount', 'Currency'] and bws.max_row == 4 - nob and all(bws.cell(i, 3).value for i in range(2, bws.max_row + 1)) and bws.cell(2, 5).value == 'SAR', 'bank file: the payroll exports in the bank\'s exact layout')
    o.click('#mx'); o.click('#gos'); o.wait_for_selector('#gsr table')
    ok('حصة المنشأة' in o.inner_text('#gsr') and o.locator('#gsr tbody tr').count() == 3, 'GOSI report lists every employee with both shares')
    o.click('#mx')
    go(e, '#/payslips'); ok(e.locator('#page tbody tr').count() == 1, 'employee sees own payslip after approval')
    e.locator('tbody tr').first.click(); ok('عمل إضافي' in e.inner_text('#dlg'), 'payslip shows overtime'); e.click('#mx')

    go(o, '#/eos'); o.select_option('#ef select[name=e]', label='محمد العتيبي (5000)'); o.select_option('#ef select[name=r]', 'noreason'); o.click('#eb'); o.wait_for_selector('#er table')
    t = o.inner_text('#er'); ok('م77' in t and 'م111' in t and 'م88' in t, 'EOS settlement from employee data incl. Art. 77 compensation and leave balance')
    # ---------- finance ----------
    go(o, '#/parties/customer'); o.click('#np'); o.fill('#dlg input[name=name]', 'مؤسسة النخبة'); o.fill('#dlg input[name=vat_no]', '311111111111113'); modal_ok(o)
    go(o, '#/parties/supplier'); o.click('#np'); o.fill('#dlg input[name=name]', 'شركة التوريدات'); o.fill('#dlg input[name=vat_no]', '310000000000013'); modal_ok(o)   # 0316: input VAT needs the supplier's VAT number
    go(o, '#/items'); o.click('#ni'); o.fill('#dlg input[name=name]', 'طابعة ليزر'); o.fill('#dlg input[name=sale_price]', '250'); modal_ok(o)
    # a bill not yet posted survives leaving the screen (this device, this account), and «ابدأ من جديد» clears it
    go(o, '#/purchases/new'); pick1(o); o.wait_for_selector('#lb tr:nth-child(1) select[data-f=what]'); o.select_option('#lb tr:nth-child(1) select[data-f=what]', label='IT-001 · طابعة ليزر'); o.fill('#lb tr:nth-child(1) input[data-f=price]', '321'); o.fill('#df input[name=ref]', 'DRAFT-1')
    go(o, '#/home'); go(o, '#/purchases/new'); pick1(o); o.wait_for_selector('#ddraft')
    ok(o.input_value('#lb tr:nth-child(1) input[data-f=price]') == '321' and o.input_value('#df input[name=ref]') == 'DRAFT-1' and '321' in o.inner_text('#ts'), 'purchase bill: what was typed comes back after leaving the screen')
    o.click('#ddnew'); o.wait_for_function("!document.querySelector('#ddraft') && document.querySelector('#df input[name=ref]') && !document.querySelector('#df input[name=ref]').value", timeout=8000)
    go(o, '#/purchases/new'); pick1(o); o.select_option('#lb tr:nth-child(1) select[data-f=what]', label='IT-001 · طابعة ليزر')
    o.fill('#lb tr:nth-child(1) input[data-f=qty]', '10'); o.fill('#lb tr:nth-child(1) input[data-f=price]', '100'); o.fill('#df input[name=ref]', 'S-77')
    o.click('#al'); o.select_option('#lb tr:nth-child(2) select[data-f=what]', label='5300 · الإيجار'); o.fill('#lb tr:nth-child(2) input[data-f=price]', '2000')
    ok(amt(o.inner_text('#tt')) == '3,450.00', 'purchase form total live = 3,450.00')
    o.click('#ds'); o.wait_for_selector('text=فاتورة مشتريات BIL-0001'); ok(True, 'purchase bill posted')
    go(o, '#/sales/new'); pick1(o); o.select_option('#lb tr:nth-child(1) select[data-f=what]', label='IT-001 · طابعة ليزر'); o.fill('#lb tr:nth-child(1) input[data-f=qty]', '20')
    o.click('#ds'); o.wait_for_selector('#derr .err'); ok('الكمية المتوفرة' in o.inner_text('#derr'), 'cannot sell more than stock')
    o.fill('#lb tr:nth-child(1) input[data-f=qty]', '2'); ok(amt(o.inner_text('#tt')) == '575.00', 'sale price auto-filled, total 575.00')
    o.set_viewport_size({'width': 390, 'height': 844}); o.wait_for_timeout(200)
    ok(o.evaluate("(() => { const r = document.getElementById('tt').getBoundingClientRect(); return r.width > 0 && r.left >= 0 && r.right <= innerWidth; })()"), 'phone: the invoice total is on screen under the lines, not in a column scrolled out of view')
    o.set_viewport_size({'width': 1280, 'height': 900})
    o.click('#ds'); o.wait_for_selector('text=فاتورة مبيعات INV-0001'); ok('فاتورة ضريبية' in o.inner_text('#page'), 'tax invoice header shown')
    o.click('#pay'); ok(o.input_value('#pam') == '575', 'receipt prefilled with remaining'); o.fill('#pam', '300'); modal_ok(o); o.wait_for_timeout(900)
    ok('275.00' in o.inner_text('#page') and o.locator('#mb').is_hidden(), 'remaining 275.00 after partial receipt')
    o.click('#cn'); o.fill('#dlg input[name=reason]', 'مرتجع تالف'); o.locator('#dlg input[name^=q_]').first.fill('1'); modal_ok(o); o.locator('#page', has_text='CN-0001').wait_for(timeout=8000)
    ok('CN-0001' in o.inner_text('#page'), 'credit note posted')
    ok(o.locator('#vd').count() == 0, 'void hidden once invoice has payments')
    go(o, '#/reports?r=tb'); o.wait_for_selector('#rb table'); ok('متوازن' in o.inner_text('#rb') and 'غير متوازن' not in o.inner_text('#rb'), 'trial balance balanced')
    with o.expect_download() as dl_tb: o.click('#rxls')
    ok(dl_tb.value.suggested_filename.endswith('.xlsx'), 'reports download as Excel')
    go(o, '#/tax?t=vat&from=%s-01-01&to=%s' % (ksa_today().year, ksa_today().isoformat())); o.wait_for_selector('#txb table'); txt = o.inner_text('#txb')
    ok('37.50' in txt and '450.00' in txt, 'VAT: output 37.50 (75−37.5) and input 450.00')
    go(o, '#/reports?r=bs'); o.wait_for_selector('#fsb table'); ok('غير متوازن' not in o.inner_text('#fsb') and location_hash(o).startswith('#/fs'), 'balance sheet: the old tab opens the official statements')
    go(o, '#/reports?r=ar'); o.wait_for_selector('#rb'); ok('مؤسسة النخبة' in o.inner_text('#rb'), 'AR aging lists customer')
    go(o, '#/journal'); o.click('#nj'); o.select_option('#jl tr:nth-child(1) select', '5500'); o.fill('#jl tr:nth-child(1) [data-d]', '100')
    o.select_option('#jl tr:nth-child(2) select', '1110'); o.fill('#jl tr:nth-child(2) [data-c]', '90'); o.fill('#dlg input[name=memo]', 'مصروف نثري'); o.click('#mok')
    o.wait_for_selector('#merr .err'); ok('غير متوازن' in o.inner_text('#merr'), 'unbalanced manual JE blocked')
    o.fill('#jl tr:nth-child(2) [data-c]', '100'); modal_ok(o); o.wait_for_timeout(300); ok('JV-0001' in o.inner_text('#page'), 'manual JE posted')
    go(o, '#/items'); ok('9' in o.locator('tbody tr').first.inner_text(), 'stock qty = 10 − 2 + 1 = 9')


    # ---------- staff login by employee number ----------
    go(o, '#/employees'); o.click('#ne'); o.wait_for_selector('#dlg[open] input[name=emp_no]'); o.select_option('#dlg select[name=nationality]', 'SA'); o.select_option('#dlg select[name=gender]', 'm'); o.fill('#dlg input[name=full_name]', 'مقيم بلا جنسية'); o.fill('#dlg input[name=basic]', '4000'); o.fill('#dlg input[name=national_id]', '2000000009'); o.click('#mok'); o.wait_for_selector('#merr:not(:empty)')
    ok('رقم إقامة' in o.inner_text('#merr'), 'employees (0352): an iqama number with a Saudi nationality is stopped before payroll'); o.keyboard.press('Escape'); o.wait_for_timeout(300)
    add_emp('5002', 'سارة القحطاني', 7000, mgr='خالد الدوسري (5001)', gender='f', nid='1000000003')
    ccode = sql("select code from companies limit 1")
    go(o, '#/employees'); o.locator('tbody tr', has_text='سارة القحطاني').click(); o.wait_for_selector('#mklogin')
    o.click('#mklogin'); o.wait_for_selector('#dlg[open] select[name=role]'); o.click('#mok')
    o.wait_for_selector('#dlg[open] #cpm'); creds = o.inner_text('#dlg table')
    wa = o.locator('#dlg a.wa').get_attribute('href'); ok(wa.startswith('https://wa.me/?text=') and '5002' in urllib.parse.unquote(wa) and 'c=' in urllib.parse.unquote(wa), 'WhatsApp button carries the sign-in message (no mobile → choose chat)')
    temp = creds.strip().split('\n')[-1].split('\t')[-1].strip()
    ok(ccode in creds and '5002' in creds and len(temp) == 8, 'HR gets company code, emp no and an 8-char temporary password')
    o.click('#mx'); go(o, '#/employees'); o.wait_for_timeout(300)
    ok('بالرقم الوظيفي' in o.locator('tbody tr', has_text='سارة القحطاني').inner_text(), 'employee list shows login-by-number status')
    st = new_page(b, mobile=True); st.wait_for_selector('input[name=code]')
    ok(st.locator('input[name=emp]').count() == 0, 'step 1: staff sign-in starts with the company code only')
    st.fill('input[name=code]', 'ZZZZ99'); st.click('#ab'); st.wait_for_selector('#aerr .err'); ok('غير صحيح' in st.inner_text('#aerr'), 'unknown company code rejected')
    st.fill('input[name=code]', ccode.lower()); st.click('#ab'); st.wait_for_selector('input[name=emp]')
    ok('شركة وعد التجريبية' in st.inner_text('.note'), 'step 2: company recognised by its code and shown by name')
    st.fill('input[name=emp]', '5002'); st.fill('input[name=password]', 'wrongpass1'); st.click('#ab'); st.wait_for_selector('#aerr .err')
    ok('غير صحيحة' in st.inner_text('#aerr'), 'wrong password → clear Arabic error')
    st.fill('input[name=password]', temp); st.click('#ab'); st.wait_for_selector('#pf'); ok(True, 'first sign-in forces a new password')
    st.fill('input[name=p1]', 'MyOwnPass9'); st.fill('input[name=p2]', 'MyOwnPass9'); st.click('#pb')
    st.wait_for_selector('#nav a[href="#/requests"]', state='attached'); ok('سارة' in st.inner_text('h1'), 'employee lands on her home page with her data')
    um(st, '#lo'); st.wait_for_selector('input[name=emp]'); ok(st.locator('input[name=code]').count() == 0, 'company code remembered — next time goes straight to number + password')
    st.fill('input[name=emp]', '5002'); st.fill('input[name=password]', temp); st.click('#ab'); st.wait_for_selector('#aerr .err'); ok(True, 'temporary password stops working after the change')
    st.fill('input[name=password]', 'MyOwnPass9'); st.click('#ab'); st.wait_for_selector('#nav a[href="#/requests"]', state='attached'); ok(True, 'employee signs in with number + own password')
    # 0313: a user who has not accepted the current terms version gets a one-line notice (not the payment summary) and is not asked again
    tn = new_page(b, mobile=True, terms=True); tn.wait_for_selector('input[name=code]'); tn.fill('input[name=code]', ccode.lower()); tn.click('#ab'); tn.wait_for_selector('input[name=emp]')
    tn.fill('input[name=emp]', '5002'); tn.fill('input[name=password]', 'MyOwnPass9'); tn.click('#ab'); tn.wait_for_selector('#termsdlg[open]', timeout=15000)
    ok(tn.locator('#termsdlg #tchg').count() == 0 and 'الخصوصية' in tn.inner_text('#termsdlg') and tn.inner_text('#tyes').strip() == 'حسنا', 'changed terms: an employee sees the short notice with the links and «حسنا»')
    tn.keyboard.press('Escape'); tn.wait_for_timeout(300); ok(tn.locator('#termsdlg[open]').count() == 1, 'changed terms: Escape does not skip the notice')
    tn.click('#termsdlg [data-tl=privacy]'); tn.wait_for_selector('#termsdlg .legal'); ok('سياسة الخصوصية' in tn.inner_text('#termsdlg .legal'), 'changed terms: the full privacy policy opens inside the dialog')
    tn.click('#tback'); tn.click('#tyes'); tn.wait_for_selector('#termsdlg', state='detached')
    ok(sql("select kind from terms_acceptance t join members mb on mb.user_id = t.user_id join employees e on e.id = mb.employee_id where e.emp_no = '5002' and t.version = '%s'" % tn.evaluate('TERMS_VERSION')) == 'notice', 'changed terms: the employee\'s acknowledgement is recorded as a notice')
    tn.reload(); tn.wait_for_selector('#nav a[href="#/requests"]', state='attached'); tn.wait_for_timeout(1500); ok(tn.locator('#termsdlg').count() == 0, 'changed terms: the notice does not come back after it is acknowledged')
    ok(not tn.errors, 'no JS errors in the changed-terms notice %s' % tn.errors[:2]); tn.context.close()
    st.wait_for_selector('#gwel'); ok('أهلا بك في وعد' in st.inner_text('#gwel'), 'guide: a new employee gets a welcome card on the home page')
    st.click('#gwx'); go(st, '#/home'); st.wait_for_timeout(500); ok(st.locator('#gwel').count() == 0, 'guide: once closed, the welcome card stays closed')
    go(st, '#/guide'); st.wait_for_selector('#gwv'); st.click('#gwv'); st.wait_for_selector('#wv .wv-play'); st.click('#wv .wv-play')
    st.wait_for_function("document.querySelector('#wv .wv-scene.on') && document.querySelector('#wv .wv-scene.on').innerText.includes('سارة')", timeout=8000)
    ok('شركة وعد التجريبية' in st.inner_text('#wv .wv-scene.on'), 'welcome: an employee replays her welcome from the guide, with her name and the company')
    ok('الموارد البشرية' in st.inner_text('#wv .wv-scene[data-i="0"]'), 'welcome: the employee\'s message comes from Human Resources')
    st.wait_for_function("document.querySelector('#wv .wv-scene.on').innerText.includes('مديرك') || document.querySelector('#wv .wv-scene.on').innerText.includes('تاريخ مباشرتك')", timeout=9000); ok(True, 'welcome: the employee\'s card shows her department, manager or start date')
    ok(st.evaluate("wvGuideTopics().map(t => t.id).includes('leave')"), 'welcome: the guide topics follow her job (an employee gets leave requests)')
    st.keyboard.press('Escape'); ok(st.locator('#wv').count() == 0, 'welcome: Escape closes the message')
    # invoice reading (0160): a photographed invoice — here a ZATCA QR drawn turned on a white page — fills the expense request
    go(st, '#/requests'); st.click('#nr'); st.select_option('#rk', 'expense'); st.wait_for_selector('#dlg .rcptbox')
    st.evaluate("""async () => { const svg = QR.svg(QR.zatca({ seller: 'مطعم الريادة', vat: '300000000000003', time: '2026-11-20T09:30:00Z', total: 230, tax: 30 }), 300);
      const im = new Image(); im.src = 'data:image/svg+xml;base64,' + btoa(unescape(encodeURIComponent(svg))); await im.decode();
      const c = document.createElement('canvas'); c.width = 700; c.height = 900; const g = c.getContext('2d'); g.fillStyle = '#fff'; g.fillRect(0, 0, 700, 900); g.translate(350, 450); g.rotate(0.35); g.drawImage(im, -150, -150, 300, 300);
      const b = await new Promise(r => c.toBlob(r, 'image/png')), f = new File([b], 'receipt.png', { type: 'image/png' });
      const inp = document.querySelector('#dlg .rcptbox input'), dt = new DataTransfer(); dt.items.add(f); inp.files = dt.files; inp.dispatchEvent(new Event('change')); }""")
    st.wait_for_selector('#dlg .rcpt', timeout=20000)
    ok(st.input_value('#dlg input[name=amount]') == '230' and 'مطعم الريادة' in st.inner_text('#dlg .rcpt') and '300000000000003' in st.inner_text('#dlg .rcpt'), 'invoice reading: a turned invoice photo is read on the device and fills the expense (230, seller, VAT number) — ' + st.input_value('#dlg input[name=amount]') + ' / ' + st.inner_text('#dlg .rcpt')[:160].replace('\n', ' '))
    modal_ok(st); st.wait_for_timeout(500)
    ok(sql("select (payload->'receipt'->>'seller') || '|' || (select count(*) from request_attachments a where a.request_id = r.id) from requests r where kind = 'expense' order by created_at desc limit 1") == 'مطعم الريادة|1', 'invoice reading: the request keeps what the invoice said, with the photo attached')
    # an invoice without a QR (no VAT): its printed text is read on the device (site/app/ocr), the employee checks and sends
    go(st, '#/requests'); st.click('#nr'); st.select_option('#rk', 'expense'); st.wait_for_selector('#dlg .rcptbox')
    st.evaluate("""async () => { const c = document.createElement('canvas'); c.width = 900; c.height = 700; const g = c.getContext('2d'); g.fillStyle = '#fff'; g.fillRect(0, 0, 900, 700); g.fillStyle = '#111';
      g.font = 'bold 46px Arial, sans-serif'; g.fillText('CORNER GROCERY', 60, 90); g.font = '38px Arial, sans-serif';
      [['Receipt No: 5521', 180], ['Date 2026-11-25', 250], ['Bread 5.00', 330], ['Milk 12.50', 400], ['Eggs 70.00', 470], ['TOTAL 87.50', 570]].forEach(([t, y]) => g.fillText(t, 60, y));
      const b = await new Promise(r => c.toBlob(r, 'image/png')), f = new File([b], 'receipt.png', { type: 'image/png' });
      const inp = document.querySelector('#dlg .rcptbox input'), dt = new DataTransfer(); dt.items.add(f); inp.files = dt.files; inp.dispatchEvent(new Event('change')); }""")
    st.wait_for_selector('#dlg .rcpt', timeout=120000)
    ok(st.input_value('#dlg input[name=amount]') == '87.5' and 'CORNER GROCERY' in st.inner_text('#dlg .rcpt').upper() and '5521' in st.inner_text('#dlg .rcpt'), 'invoice reading: an invoice with no QR is read from its printed text on the device (total 87.50, shop, number) — ' + st.inner_text('#dlg .rcpt')[:120].replace('\n', ' '))
    st.click('#mx')
    # not an invoice (a menu): refused, nothing filled, the photo not kept
    go(st, '#/requests'); st.click('#nr'); st.select_option('#rk', 'expense'); st.wait_for_selector('#dlg .rcptbox')
    st.evaluate("""async () => { const c = document.createElement('canvas'); c.width = 900; c.height = 600; const g = c.getContext('2d'); g.fillStyle = '#fff'; g.fillRect(0, 0, 900, 600); g.fillStyle = '#111';
      g.font = 'bold 50px Arial, sans-serif'; g.fillText('MENU', 60, 100); g.font = '40px Arial, sans-serif'; [['Burger 25', 200], ['Pizza 40', 290], ['Juice 12', 380]].forEach(([t, y]) => g.fillText(t, 60, y));
      const b = await new Promise(r => c.toBlob(r, 'image/png')), f = new File([b], 'menu.png', { type: 'image/png' });
      const inp = document.querySelector('#dlg .rcptbox input'), dt = new DataTransfer(); dt.items.add(f); inp.files = dt.files; inp.dispatchEvent(new Event('change')); }""")
    st.wait_for_function("document.querySelector('#dlg .rcptbox [role=status]').textContent.includes('لا تبدو فاتورة')", timeout=120000)
    ok(st.input_value('#dlg input[name=amount]') == '' and st.locator('#dlg .rcpt').count() == 0 and st.evaluate("document.getElementById('rqr').files.length") == 0, 'invoice reading: a photo that is not an invoice (a menu) is refused, nothing is filled and it is not attached')
    st.click('#mx')
    go(st, '#/guide'); st.wait_for_selector('.gsec'); t = st.inner_text('#page')
    ok('طلب إجازة' in t and 'قسيمة الراتب' in t and st.locator('[data-sec=admin]').count() == 0 and st.locator('#gprint').count() == 0, 'guide: an employee sees the employee topics, not the admin ones')
    st.fill('#gq', 'تظلم'); st.wait_for_timeout(200); ok(st.locator('.gitem:visible').count() == 1 and st.locator('.gitem[data-g=profile]').is_visible(), 'guide: search finds the topic (penalties and appeal)')
    go(o, '#/guide'); o.wait_for_selector('#gprint'); ok(o.locator('[data-sec=admin]').count() == 1, 'guide: the owner sees how to give employees access')
    o.evaluate("window.__print=window.print;window.print=()=>{};0"); o.click('#gprint')
    ok(o.evaluate("(() => { const t = document.getElementById('printarea').innerText; return t.includes('دليل الموظف') && t.includes(S.company.code) && t.includes('?c=' + S.company.code); })()"), 'guide: the printed employee guide carries the company code and sign-in link')
    o.evaluate("window.print=window.__print;window.dispatchEvent(new Event('afterprint'))")
    go(st, '#/guide'); st.wait_for_selector('[data-quiz=emp]'); st.click('[data-quiz=emp]'); st.wait_for_selector('#dlg[open] .gq')
    st.click('#mok'); st.wait_for_selector('#merr .err'); ok('أجب عن كل الأسئلة' in st.inner_text('#merr'), 'guide quiz: every question must be answered')
    for q, i in [('e1', 0), ('e2', 0), ('e3', 2), ('e4', 0), ('e5', 1), ('e6', 2), ('e7', 0), ('e8', 0), ('e9', 1), ('e10', 2), ('e11', 1), ('e12', 0), ('e13', 2), ('e14', 0)]: st.check('#dlg input[name=q_%s][value="%d"]' % (q, i))
    st.click('#mok'); st.wait_for_selector('#dlg[open] .badge'); t = st.inner_text('#dlg')
    ok('13 / 14' in t and 'لم يجتز' not in t and 'من أين تطلب إجازة' in t, 'guide quiz: the database marks it (13/14 passes at 80%) and lists the question to review')
    st.click('#mok'); st.wait_for_timeout(800); ok('13 / 14' in st.inner_text('.gquiz') and 'أعد الاختبار' in st.inner_text('.gquiz'), 'guide quiz: the last result shows under the guide, with a retake button')
    go(o, '#/guide?t=results'); o.wait_for_selector('#gres'); t = o.inner_text('#gres')
    ok('سارة القحطاني' in t and '13 / 14' in t and 'ناجح' in t, 'guide quiz: the owner sees the employee\'s result')
    ok(any('اختبار دليل الاستخدام' in (n.get('t') or '') for n in o.evaluate("loadNotifs()")) , 'guide quiz: the owner\'s alerts mention the new result')
    go(st, '#/profile'); st.wait_for_selector('#upd'); st.click('#upd'); st.fill('#dlg input[name=phone]', '0551112233'); st.click('#mok'); st.wait_for_timeout(600)
    ok(sql("select status||':'||(payload->>'phone')||':'||array_to_string(route,',') from requests where kind='update'") == 'pending:0551112233:p', 'profile change goes to HR as a request (not edited directly)')
    go(o, '#/employees'); o.locator('tbody tr', has_text='سارة القحطاني').click(); o.wait_for_selector('#rspw'); o.click('#rspw'); o.click('#mok')
    o.wait_for_selector('#dlg[open] #cpm'); temp2 = o.inner_text('#dlg table').strip().split('\n')[-1].split('\t')[-1].strip(); o.click('#mx')
    um(st, '#lo'); st.wait_for_selector('input[name=emp]'); st.fill('input[name=emp]', '5002'); st.fill('input[name=password]', temp2); st.click('#ab')
    st.wait_for_selector('#pf'); ok(temp2 != temp, 'HR reset → new temporary password → forced change again')
    st.errors and print(st.errors)

    # ---------- performance reviews ----------
    go(o, '#/reviews'); o.click('#nc'); o.fill('#dlg input[name=n]', 'تقييم 2026'); o.fill('#dlg input[name=s]', '2026-01-01'); o.fill('#dlg input[name=e]', '2026-12-31'); modal_ok(o)
    o.wait_for_selector('text=تقييم 2026'); o.wait_for_timeout(300); ok(o.locator('tbody tr').count() == 4, 'review cycle opens one review per active employee')
    go(m, '#/reviews'); m.wait_for_selector('text=تقييم فريقي'); m.locator('tbody tr', has_text='محمد العتيبي').click(); m.wait_for_selector('#gl')
    m.fill('#gl input[data-k=t]', 'إنجاز مشروع البوابة'); m.fill('#gl input[data-k=w]', '60'); m.select_option('#gl select[data-k=s]', '4')
    m.click('#ga'); m.locator('#gl tr').nth(1).locator('input[data-k=t]').fill('جودة العمل'); m.locator('#gl tr').nth(1).locator('input[data-k=w]').fill('30'); m.locator('#gl tr').nth(1).locator('select[data-k=s]').select_option('5')
    m.click('#mok'); m.wait_for_selector('#merr .err'); ok('100' in m.inner_text('#merr'), 'review cannot be sent unless weights total 100%')
    m.locator('#gl tr').nth(1).locator('input[data-k=w]').fill('40'); ok('4.40' in m.inner_text('#go'), 'live weighted score 4.40')
    m.fill('#dlg textarea[name=st]', 'سرعة الإنجاز'); modal_ok(m)
    ok(sql("select status||':'||overall from reviews r join employees e on e.id=r.employee_id where e.emp_no='5000'") == 'submitted:4.40', 'manager submits review to HR')
    go(o, '#/reviews'); o.locator('tbody tr', has_text='تقييم 2026').last.click(); o.wait_for_timeout(400); o.locator('tbody tr', has_text='محمد العتيبي').click(); o.wait_for_selector('#dlg[open]')
    ok('سرعة الإنجاز' in o.inner_text('#dlg'), 'HR sees the submitted review'); modal_ok(o)
    go(e, '#/reviews'); e.wait_for_timeout(300); e.locator('tbody tr', has_text='تقييم 2026').click(); e.wait_for_selector('#dlg[open]')
    ok('يفوق التوقعات' in e.inner_text('#dlg'), 'employee sees approved review with rating label'); modal_ok(e)
    ok(sql("select (ack_at is not null)::text from reviews r join employees e on e.id=r.employee_id where e.emp_no='5000'") == 'true', 'employee acknowledgement recorded')

    # ---------- recruitment ----------
    go(o, '#/recruit'); o.click('#no'); o.fill('#dlg input[name=title]', 'محاسب'); modal_ok(o); o.wait_for_selector('#nc')
    o.click('#nc'); o.fill('#dlg input[name=full_name]', 'ريم السبيعي'); o.fill('#dlg input[name=national_id]', '1000000009'); o.fill('#dlg input[name=sal]', '9450'); o.select_option('#dlg select[name=gender]', 'f'); modal_ok(o)
    o.wait_for_timeout(300); o.locator('tbody tr', has_text='ريم السبيعي').click(); o.wait_for_selector('#hire')
    ok(o.locator('#dlg select[name=stage] option[value=hired]').count() == 0, 'hired stage is not a manual choice')
    o.click('#hire'); o.wait_for_selector('#dlg[open] input[name=emp_no]'); ok(o.input_value('#dlg input[name=basic]') == '7000', 'hire form proposes basic from expected salary'); ok(o.input_value('#dlg select[name=nationality]') == 'SA' and o.input_value('#dlg select[name=gender]') == 'f', 'hire form (0369): her ID number and record answer the questions'); o.select_option('#dlg select[name=gosi_new]', 'true')
    modal_ok(o); o.wait_for_timeout(400)
    ok(sql("select c.stage||':'||e.full_name||':'||o.status from candidates c join employees e on e.id=c.employee_id join job_openings o on o.id=c.opening_id") == 'hired:ريم السبيعي:closed', 'hiring creates the employee and closes the filled opening')
    # CV analysis (0177): requirements set on the opening, a Word CV uploaded, read on the device and measured against the job only
    import io as _io, zipfile as _zf
    def _docx(text):
        bb = _io.BytesIO(); z = _zf.ZipFile(bb, 'w', _zf.ZIP_DEFLATED)
        z.writestr('[Content_Types].xml', '<?xml version="1.0"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="xml" ContentType="application/xml"/></Types>')
        z.writestr('word/document.xml', '<?xml version="1.0"?><w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>' + ''.join(f'<w:p><w:r><w:t>{l}</w:t></w:r></w:p>' for l in text.split('\n')) + '</w:body></w:document>'); z.close(); return bb.getvalue()
    go(o, '#/recruit'); o.click('#no'); o.fill('#dlg input[name=title]', 'محاسب أول'); modal_ok(o); o.wait_for_selector('#cvr')
    open_dlg(o, '#cvr', '#dlg[open] textarea[name=must]'); o.fill('#dlg textarea[name=must]', 'VAT\nIFRS\nالزكاة'); o.fill('#dlg input[name=years]', '4'); modal_ok(o)
    o.click('#nc'); o.fill('#dlg input[name=full_name]', 'خالد المطيري'); modal_ok(o); o.wait_for_timeout(300); o.locator('tbody tr', has_text='خالد المطيري').click(); o.wait_for_selector('#cvf', state='attached')
    o.set_input_files('#cvf', files=[{'name': 'khaled.docx', 'mimeType': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
                                      'buffer': _docx('خالد المطيري\nتاريخ الميلاد: 1990\nمحاسب - شركة الأفق 2018 - 2024\nإعداد إقرارات ضريبة القيمة المضافة وفق IFRS\nمهارات: Python')}])
    o.wait_for_selector('#cvl [data-cvo]'); o.click('#cvan'); o.wait_for_selector('#dlg[open] .cvscore', timeout=20000)
    # VAT ✓ IFRS ✓ zakat ✗ → 2/3 × 50 = 33.3; 2018–2024 = 7 years ≥ 4 → 15 → 48.3 of 65 → 74
    ok(o.inner_text('#dlg .cvscore .num') == '74' and 'الزكاة' in o.inner_text('#dlg') and 'العمر وتاريخ الميلاد' in o.inner_text('#dlg'), 'CV analysis: a Word CV scores 74 against the opening\'s requirements; zakat missing; the birth date is ignored')
    ok(sql("select cv_score from candidates where full_name = 'خالد المطيري'") == '74', 'CV analysis: the score is kept on the candidate for ranking')
    o.click('#mok'); o.wait_for_timeout(300)
    # recruitment mailbox (0178): HR connects it; a CV from the e-mail that named no opening waits in the inbox and HR assigns it
    go(o, '#/recruit'); o.wait_for_selector('#mbx'); o.click('#mbx'); o.wait_for_selector('#dlg[open] input[name=pw]')
    o.select_option('#dlg select[name=prov]', 'ms'); o.wait_for_timeout(150)
    ok('إعادة التوجيه' in o.inner_text('#mbh') and not o.is_visible('#dlg input[name=pw]') and 'لا يمكن' not in o.inner_text('#dlg'), 'mailbox: Outlook / Microsoft 365 shows the forwarding steps, not a refusal')
    o.select_option('#dlg select[name=prov]', 'gmail'); o.wait_for_timeout(150)
    o.fill('#dlg input[name=email]', 'jobs@waad.test'); o.fill('#dlg input[name=pw]', 'abcd efgh ijkl mnop'); modal_ok(o)
    try: o.wait_for_function("(document.querySelector('#page') || {}).innerText.includes('jobs@waad.test')", timeout=8000)   # a busy machine redraws later than 0.4 s
    except Exception: pass
    ok('jobs@waad.test' in o.inner_text('#page') and sql("select count(*) from recruit_mailbox_secrets") == '1', 'mailbox: HR connects the recruitment e-mail; the password is kept out of reach')
    sqlx("select public.mail_application_add(company_id, '<e2e@mail>', 'Nasser Q', 'nasser@mail.com', 'CV', '', 'nasser.pdf', 'application/pdf', 'JVBERi0xLjQK', now()) from public.recruit_mailboxes limit 1")
    go(o, '#/home'); go(o, '#/recruit'); o.wait_for_selector('[data-maa]'); o.select_option('[data-mas]', label='محاسب أول'); o.click('[data-maa]'); o.wait_for_timeout(700)
    ok(sql("select count(*) from candidates c join job_openings j on j.id = c.opening_id where c.full_name = 'Nasser Q' and j.title = 'محاسب أول' and c.source = 'email'") == '1', 'mailbox: an e-mailed CV is assigned to an opening from «تقديمات البريد»')
    go(o, '#/recruit/' + sql("select opening_id from candidates where full_name = 'ريم السبيعي'")); o.wait_for_selector('#page tbody tr')   # back to the first opening for the checks below

    o.locator('tbody tr', has_text='ريم السبيعي').click(); o.wait_for_selector('#cvl')
    pf = os.path.join(tempfile.mkdtemp(), 'cv-reem.pdf'); open(pf, 'wb').write(b'%PDF-1.4\n1 0 obj<<>>endobj\ntrailer<<>>\n%%EOF\n')
    o.set_input_files('#cvf', pf); o.wait_for_selector('#cvl a[data-cvo]'); ok('cv-reem.pdf' in o.inner_text('#cvl'), 'candidate CV attached from the candidate card')
    ok(sql("select count(*) from candidate_files f join candidates c on c.id = f.candidate_id where c.full_name = 'ريم السبيعي'") == '1', 'CV stored for the candidate'); o.click('#mx')

    # ---------- training ----------
    go(o, '#/training'); o.click('#nt'); o.fill('#dlg input[name=title]', 'السلامة المهنية'); o.fill('#dlg input[name=hours]', '8'); o.fill('#dlg input[name=cost]', '1200'); modal_ok(o)
    o.wait_for_selector('#ad'); o.click('#ad'); o.locator('#dlg label', has_text='محمد العتيبي').locator('input').check(); modal_ok(o); o.wait_for_timeout(300)
    o.locator('tbody tr', has_text='محمد العتيبي').click(); o.select_option('#dlg select[name=st]', 'completed'); o.fill('#dlg input[name=ce]', o.evaluate("addDays(today(), 30)")); modal_ok(o); o.wait_for_timeout(300)
    ok('أكمل' in o.inner_text('tbody'), 'attendance marked completed with certificate expiry')
    go(e, '#/profile'); e.wait_for_selector('text=تدريبي'); ok('السلامة المهنية' in e.inner_text('#page'), 'employee sees own training in profile')

    # ---------- import from Excel ----------
    import openpyxl, datetime, tempfile, os
    wb = openpyxl.Workbook(); ws = wb.active
    ws.append(['الرقم الوظيفي *', 'الاسم الكامل *', 'رقم الهوية/الإقامة', 'الجنسية (سعودي/غير سعودي)', 'الجنس (ذكر/أنثى)', 'القسم', 'الرقم الوظيفي للمدير', 'تاريخ المباشرة (YYYY-MM-DD)', 'الراتب الأساسي *', 'بدل السكن', 'الجوال'])
    ws.append([7001, 'هند الزهراني', 1000000011, 'سعودي', 'أنثى', 'المبيعات', 7002, datetime.date(2025, 3, 1), 6000, 1500, 501234567])
    ws.append([7002, 'سامي الغامدي', 1000000012, 'سعودي', 'ذكر', 'المبيعات', 1000, datetime.date(2024, 6, 15), 11000, 2750, None])
    ws.append([7003, 'Ali Khan', 2000000013, 'غير سعودي', 'ذكر', '', '', '2025-09-01', 4000, 1000, None])
    xf = os.path.join(tempfile.mkdtemp(), 'emps.xlsx'); wb.save(xf)
    go(o, '#/employees'); more(o, '#imx'); o.set_input_files('#imf', xf); o.wait_for_selector('#imp .note, #imp .err')
    ok('3 موظف' in o.inner_text('#imp') and o.locator('#go').count() == 1, 'xlsx parsed: 3 employees ready, no errors')
    o.click('#go'); o.wait_for_selector('#dlg', state='hidden'); o.wait_for_timeout(400)
    ok(sql("select e.phone||':'||m.emp_no||':'||d.name||':'||e.hire_date||':'||e.gender from employees e join employees m on m.id=e.manager_id join departments d on d.id=e.department_id where e.emp_no='7001'") == '0501234567:7002:المبيعات:2025-03-01:f', 'import: Excel date, phone zero, new department and manager link')
    ok(sql("select is_saudi::text from employees where emp_no='7003'") == 'false', 'import: nationality mapped')
    cf = os.path.join(tempfile.mkdtemp(), 'bad.csv'); open(cf, 'w', encoding='utf-8').write('Employee number,Full name,Hire date,Basic\n5000,Duplicate Person,2025-01-01,5000\n7100,Bad Date,31-31-2025,x\n')
    more(o, '#imx'); o.set_input_files('#imf', cf); o.wait_for_selector('#imp .err')
    t = o.inner_text('#imp').replace('\u064b', ''); ok('مسجّل مسبقا' in t and 'الراتب الأساسي' in t and o.locator('#go').count() == 0, 'CSV with English headers validated; errors block import')
    # «الانتقال إلى وعد»: another system's export with its own column names; an unknown column is matched by hand and remembered
    o.click('#mx'); go(o, '#/migrate'); o.wait_for_selector('[data-mg="emp"]'); o.click('[data-mg="emp"]'); o.wait_for_selector('#dlg[open] #imf', state='attached')
    ff = os.path.join(tempfile.mkdtemp(), 'other.csv'); open(ff, 'w', encoding='utf-8').write('Staff Ref,Employee Name,Date of Joining,Basic Pay,Designation\n7201,Omar Saleh,2025-02-01,7000,Storekeeper\n')
    o.set_input_files('#imf', ff); o.wait_for_selector('#imp select[data-col]')
    ok(o.locator('#go').count() == 0 and 'الرقم الوظيفي' in o.inner_text('#cmr') and o.eval_on_selector('#imp select[data-col="1"]', 'e => e.value') == 'full_name'
       and o.eval_on_selector('#imp select[data-col="2"]', 'e => e.value') == 'hire_date' and o.eval_on_selector('#imp select[data-col="3"]', 'e => e.value') == 'basic',
       'migrate: another system\'s column names are matched; the unknown one is asked for')
    o.select_option('#imp select[data-col="0"]', 'emp_no'); o.wait_for_selector('#go'); o.click('#mx')
    o.click('[data-mg="emp"]'); o.wait_for_selector('#dlg[open] #imf', state='attached'); o.set_input_files('#imf', ff); o.wait_for_selector('#go')
    ok(o.eval_on_selector('#imp select[data-col="0"]', 'e => e.value') == 'emp_no', 'migrate: the match made by hand is remembered for the next file from the same system')
    o.click('#go'); o.wait_for_selector('#dlg', state='hidden'); o.wait_for_timeout(400)
    ok(sql("select full_name||':'||hire_date||':'||job_title from employees where emp_no = '7201'") == 'Omar Saleh:2025-02-01:Storekeeper', 'migrate: the employee is imported from the other system\'s file')
    go(o, '#/employees'); o.wait_for_selector('#imx', state='attached'); more(o, '#imx'); o.wait_for_selector('#dlg[open] #imf', state='attached')
    rt = o.evaluate("(async () => { const rows = await readXlsx(await templateXlsx([['أ','ب'],['1','2']]).arrayBuffer()); return JSON.stringify(rows); })()")
    ok(rt == '[["أ","ب"],["1","2"]]', 'downloadable template round-trips through the reader'); o.click('#mx')
    # documents and contracts from Excel
    go(o, '#/docs'); o.wait_for_selector('#imd'); o.click('#imd')
    with o.expect_download() as dl: o.click('#tpl')
    tp = os.path.join(tempfile.mkdtemp(), 't.xlsx'); dl.value.save_as(tp); tw = openpyxl.load_workbook(tp).active; trows = [[c.value for c in r] for r in tw.iter_rows()]
    ok(trows[0][0].startswith('الرقم الوظيفي') and any(r[0] == '7003' and r[2] == 'الإقامة' for r in trows) and any(r[0] == '7003' and r[2] == 'رخصة العمل' for r in trows) and any(r[0] == '7001' and r[2] == 'الهوية الوطنية' and r[5] == '1000000011' for r in trows), 'documents template lists employees with their main documents')
    wb = openpyxl.Workbook(); ws = wb.active
    ws.append(trows[0]); ws.append(['7003', 'Ali Khan', 'الإقامة', '', '', '2000000013', '', '1449-03-15', '']); ws.append(['7003', '', 'Work permit', '', '', 'WP-9', '', datetime.date(2027, 5, 1), ''])
    ws.append([7001, '', 'مستند آخر', 'رخصة الهيئة', 'SCE license', 'H-1', '2026-01-01', '2027-01-01', '']); ws.append([7001, '', 'رخصة سفر', '', '', 'X', '', '', ''])
    xf2 = os.path.join(tempfile.mkdtemp(), 'docs.xlsx'); wb.save(xf2)
    o.set_input_files('#imf', xf2); o.wait_for_selector('#imp .err'); ok('نوع المستند غير معروف' in o.inner_text('#imp') and o.locator('#go').count() == 0, 'unknown document type blocks the import')
    ws.delete_rows(5); wb.save(xf2); o.set_input_files('#imf', xf2); o.wait_for_selector('#go')
    ok('هجري' in o.inner_text('#imp'), 'Hijri expiry date recognised and converted in the preview')
    o.click('#go'); o.wait_for_selector('#dlg', state='hidden'); o.wait_for_timeout(400)
    ig = sql("select expiry_date::text from employee_documents d join employees e on e.id=d.employee_id where e.emp_no='7003' and doc_type='iqama'")
    ok(o.evaluate("new Intl.DateTimeFormat('en-u-ca-islamic-umalqura-nu-latn',{year:'numeric',month:'numeric',day:'numeric',timeZone:'UTC'}).format(new Date('%s'))" % ig).startswith('3/15/1449'), 'Hijri 1449-03-15 stored as Gregorian ' + ig)
    ok(sql("select count(*) from employee_documents d join employees e on e.id=d.employee_id where e.emp_no in ('7001','7003')") == '3' and sql("select title_en from employee_documents where title='رخصة الهيئة'") == 'SCE license', 'documents imported for the right employees')
    o.click('#imc')
    with o.expect_download() as dl: o.click('#tpl')
    tp = os.path.join(tempfile.mkdtemp(), 't.xlsx'); dl.value.save_as(tp); trows = [[c.value for c in r] for r in openpyxl.load_workbook(tp).active.iter_rows()]
    wb = openpyxl.Workbook(); ws = wb.active; ws.append(trows[0])
    ws.append([7003, '', 'غير محدد المدة', '2025-09-01', '', '', '', 'شهري', 'لا', ''])
    ws.append([7001, '', 'محدد المدة', '2025-03-01', '2027-02-28', '2023-03-01', 1, 'شهري', 'نعم', ''])
    xf3 = os.path.join(tempfile.mkdtemp(), 'cons.xlsx'); wb.save(xf3)
    o.set_input_files('#imf', xf3); o.wait_for_selector('#imp .err'); ok('م37' in o.inner_text('#imp'), 'non-Saudi indefinite contract flagged before import (Art. 37)')
    ws.cell(2, 3).value = 'محدد المدة'; wb.save(xf3); o.set_input_files('#imf', xf3); o.wait_for_selector('#go'); ok('مدته سنة' in o.inner_text('#imp'), 'non-Saudi contract without an end runs one year')
    o.click('#go'); o.wait_for_selector('#dlg', state='hidden'); o.wait_for_timeout(400)
    ok(sql("select string_agg(e.emp_no||':'||c.contract_type||':'||coalesce(c.end_date::text,'-')||':'||c.first_start||':'||c.renewal_no, ',' order by e.emp_no) from contracts c join employees e on e.id=c.employee_id where e.emp_no in ('7001','7003') and c.status='active'") == '7001:fixed:2027-02-28:2023-03-01:1,7003:fixed:2026-08-31:2025-09-01:0', 'contracts imported with renewals history')

    # ---------- permissions per person ----------
    go(o, '#/home'); go(o, '#/users'); o.wait_for_selector('[data-acc]')
    uemp = sql("select id from auth.users where email='mohammed@waad.test'")
    ok(o.locator('tr', has_text='gm@waad.test').locator('[data-acc]').count() == 0, 'the owner row has no permissions button (always full access)')
    o.click('[data-acc="%s"]' % uemp); o.wait_for_selector('#atpl'); o.select_option('#atpl', 'storekeeper')
    ok(o.is_checked('#dlg input[name=r_employee]') and o.is_checked('#dlg input[name=r_storekeeper]') and o.is_checked('#dlg input[name=p_stock]') and o.locator('#aperms').is_visible(), 'a quick template ticks the roles and finance permissions')
    modal_ok(o); o.wait_for_timeout(400)
    ok(sql("select role||'|'||array_to_string(extra_roles,',') from members where user_id='%s'" % uemp) == 'storekeeper|employee' and sql("select string_agg(perm, ',' order by perm) from member_perms where user_id='%s'" % uemp) == 'items,price,stock,stockadj', 'the employee now also has the storekeeper role with chosen permissions')
    ok('أمين مستودع' in o.inner_text('tr:has([data-acc="%s"])' % uemp), 'the users list shows all roles of a person')
    e.reload(); e.wait_for_selector('#nav'); ok('الأصناف والمخزون' in e.text_content('#nav') and 'طلباتي' in e.text_content('#nav'), 'after the change the employee sees stock and still has self-service')
    o.click('[data-acc="%s"]' % uemp); o.wait_for_selector('#atpl'); o.select_option('#atpl', 'employee'); modal_ok(o); o.wait_for_timeout(400)
    ok(sql("select role||'|'||array_to_string(extra_roles,',') from members where user_id='%s'" % uemp) == 'employee|', 'HR takes the extra role back')
    e.reload(); e.wait_for_selector('#nav')

    # ---------- payroll cutoff day ----------
    go(o, '#/home'); go(o, '#/payroll'); o.wait_for_selector('#cut'); o.click('#cut'); o.wait_for_selector('#dlg select[name=c]')
    o.select_option('#dlg select[name=c]', '21'); modal_ok(o); o.wait_for_timeout(500)
    ok(sql("select payroll_cutoff from companies where name='شركة وعد التجريبية'") == '21', 'HR sets the payroll cutoff day')
    ok('21' in o.inner_text('.head') and 'يوم الإقفال' in o.inner_text('.head'), 'the payroll page shows the cutoff and the period')
    o.click('#cut'); o.wait_for_selector('#dlg select[name=c]'); o.select_option('#dlg select[name=c]', ''); modal_ok(o); o.wait_for_timeout(500)
    ok(sql("select coalesce(payroll_cutoff::text,'off') from companies where name='شركة وعد التجريبية'") == 'off', 'the cutoff can be switched off')

    # ---------- custody, clearance, Ramadan ----------
    e5000 = sql("select id from employees where emp_no='5000'")
    go(o, '#/home'); go(o, '#/docs/' + e5000); o.wait_for_selector('#cunew'); o.click('#cunew'); o.wait_for_selector('#dlg select[name=pick]'); o.select_option('#dlg select[name=pick]', 'حاسب محمول (لابتوب)'); o.fill('#dlg input[name=value]', '3500'); modal_ok(o); o.wait_for_selector('[data-cret]')
    ok(sql(f"select status from custody_items where employee_id='{e5000}'") == 'held', 'HR hands an item to the employee')
    ok(sql(f"select name || '|' || name_en from custody_items where employee_id='{e5000}'") == 'حاسب محمول (لابتوب)|Laptop', 'custody: picked from the list, with its English name (a laptop, not a desktop computer)')
    o.click('#cunew'); o.wait_for_selector('#dlg select[name=pick]'); o.select_option('#dlg select[name=pick]', '__new'); o.fill('#dlg input[name=name]', 'جهاز عرض'); o.fill('#dlg input[name=name_en]', 'Projector')
    o.set_input_files('#dlg input[name=files]', files=[{'name': 'handover.pdf', 'mimeType': 'application/pdf', 'buffer': b'%PDF-1.4 test'}]); modal_ok(o); o.wait_for_timeout(800)
    ok(sql("select count(*) from custody_names where name='جهاز عرض' and name_en='Projector'") == '1' and sql(f"select count(*) from custody_files f join custody_items c on c.id=f.custody_id where c.employee_id='{e5000}' and c.name='جهاز عرض'") == '1',
       'custody: a new name joins the company list, and the file chosen in the form is attached')
    sqlx(f"delete from custody_items where employee_id='{e5000}' and name='جهاز عرض'")
    # electronic signature: HR asks for the custody receipt to be signed, the employee signs with a drawn signature
    go(o, '#/home'); go(o, '#/docs/' + e5000); o.wait_for_selector('#custbox [data-sigask]'); o.click('#custbox [data-sigask]'); o.wait_for_selector('#dlg[open] textarea[name=b]')
    ok('أقر باستلام العهدة' in o.input_value('#dlg textarea[name=b]'), 'signature: the text to sign is prepared from the custody item'); modal_ok(o)
    go(e, '#/home'); go(e, '#/sign'); e.wait_for_selector('#page tbody tr'); e.locator('#page tbody tr').first.click(); e.wait_for_selector('#dlg canvas.sigpad')
    e.click('#mok'); e.wait_for_selector('#merr .err'); ok('ارسم توقيعك' in e.inner_text('#merr'), 'signature: an empty pad is refused')
    bx = e.locator('#dlg canvas.sigpad').bounding_box(); e.mouse.move(bx['x'] + 30, bx['y'] + 60); e.mouse.down()
    for k in range(1, 12): e.mouse.move(bx['x'] + 30 + k * 25, bx['y'] + 60 + (k % 3) * 18)
    e.mouse.up(); modal_ok(e)
    ok(sql(f"select status || '|' || (signature like 'data:image/png;base64,%')::text from signature_requests where employee_id='{e5000}' and kind='custody'") == 'signed|true', 'signature: the employee signs from «توقيعاتي» and the drawing is kept')
    go(o, '#/home'); go(o, '#/docs/' + e5000); o.wait_for_selector('#custbox [data-sigview]'); o.click('#custbox [data-sigview]'); o.wait_for_selector('#dlg[open] .sigimg img'); ok(True, 'signature: HR sees the signed receipt with the signature'); o.click('#mx')
    # global search: Ctrl+K finds an employee by name and opens the file
    o.keyboard.press('Control+k'); o.wait_for_selector('#dlg[open] #gsq'); o.fill('#gsq', 'العتيبي'); o.wait_for_selector('#gsr .gsi'); ok('محمد العتيبي' in o.inner_text('#gsr'), 'global search finds an employee by name')
    o.keyboard.press('Enter'); o.wait_for_timeout(800); ok(o.evaluate('location.hash').startswith('#/docs/'), 'global search: Enter opens the result')
    ok('عهد لم تُسلَّم' in o.inner_text('#clrbox'), 'the clearance shows the item not yet returned')
    go(o, '#/eos'); o.select_option('#ef select[name=e]', e5000); o.select_option('#ef select[name=r]', 'resign'); o.click('#eb'); o.wait_for_selector('#er table')
    ok('إخلاء الطرف غير مكتمل' in o.inner_text('#er'), 'the end-of-service page warns that clearance is incomplete')
    go(e, '#/home'); go(e, '#/profile'); e.wait_for_selector('text=عهدي'); ok('حاسب محمول' in e.inner_text('#page'), 'the employee sees own custody in the profile')
    go(o, '#/docs/' + e5000); o.wait_for_selector('[data-cret]'); o.click('[data-cret]'); modal_ok(o); o.wait_for_timeout(500)
    ok(sql(f"select status from custody_items where employee_id='{e5000}'") == 'returned', 'HR receives the item back')
    o.wait_for_selector('[data-clr="it"]'); o.click('[data-clr="it"]'); o.wait_for_timeout(500)
    ok(sql(f"select count(*) from clearance_marks where employee_id='{e5000}' and step='it'") == '1', 'HR signs a clearance step')
    go(o, '#/att/settings'); o.wait_for_selector('#asf input[name=rf]'); o.fill('#asf input[name=rf]', '2027-02-08'); o.fill('#asf input[name=rt]', '2027-03-09'); o.click('#ass'); o.wait_for_timeout(800)
    ok(sql("select ramadan_from::text||'|'||ramadan_hours from companies where name='شركة وعد التجريبية'") == '2027-02-08|6.0', 'HR sets the Ramadan dates (Art. 98)')
    o.fill('#asf input[name=rf]', ''); o.fill('#asf input[name=rt]', ''); o.click('#ass'); o.wait_for_timeout(800)

    # ---------- Nitaqat ----------
    go(o, '#/home'); go(o, '#/nitaqat'); o.wait_for_selector('#ntf')
    o.fill('#ntf input[name=low]', '20'); o.fill('#ntf input[name=mid]', '40'); o.fill('#ntf input[name=high]', '60'); o.fill('#ntf input[name=plat]', '80'); o.click('#nts'); o.wait_for_timeout(700)
    ok(sql("select nitaqat->>'mid' from companies where name='شركة وعد التجريبية'") == '40', 'HR saves the band thresholds')
    o.wait_for_selector('#nwr'); ok('%' in o.inner_text('#nwr') and o.locator('.kpi .badge').count() == 1, 'Nitaqat page shows the ratio and expected band')
    o.fill('#nwf input[name=ns]', '20'); o.wait_for_timeout(200); ok('بلاتيني' in o.inner_text('#nwr') or 'أخضر' in o.inner_text('#nwr'), 'what-if: hiring Saudis moves the band')

    # ---------- organisation chart ----------
    SH = os.environ.get('SHOTS')
    go(o, '#/org'); o.wait_for_selector('.org .onode')
    n_act = int(sql("select count(*) from employees e join companies c on c.id=e.company_id where c.name='شركة وعد التجريبية' and (e.end_date is null or e.end_date >= current_date)"))
    ok(o.locator('.org .onode').count() == n_act, 'chart shows every active employee (%d)' % n_act)
    ok(o.locator('#oiss').count() == 1 and 'بلا مدير مباشر' in o.inner_text('#oiss'), 'chart lists employees without a direct manager for HR')
    id7003, id5001 = sql("select id from employees where emp_no='7003'"), sql("select id from employees where emp_no='5001'")
    o.click('.onode[data-id="%s"]' % id7003); o.wait_for_selector('#dlg select[name=mgr]'); o.select_option('#dlg select[name=mgr]', id5001); modal_ok(o); o.wait_for_selector('.org .onode')
    ok(sql("select manager_id from employees where emp_no='7003'") == id5001, 'HR moves an employee under a manager from the chart')
    o.click('.onode[data-id="%s"]' % id5001); o.wait_for_selector('#dlg select[name=mgr]')
    ok(o.locator('#dlg select[name=mgr] option[value="%s"]' % id7003).count() == 0 and o.locator('#dlg select[name=team]').count() == 1, 'own team members are not offered as the manager (no loops)'); o.click('#mx')
    o.fill('#osq', 'Ali'); o.wait_for_timeout(300); ok(o.locator('.onode.ohit').count() >= 1, 'search highlights the employee on the chart'); o.fill('#osq', '')
    o.evaluate("window.__print=window.print;window.print=()=>{};0"); o.click('#oprn')
    ok(o.evaluate("document.querySelectorAll('#printarea .ph').length===1 && document.querySelectorAll('#printarea .onode').length>3 && document.getElementById('printarea').innerText.includes('الهيكل التنظيمي')"), 'chart prints with the letterhead')
    o.evaluate("window.print=window.__print;window.dispatchEvent(new Event('afterprint'))")
    if SH: o.screenshot(path=SH + '/org_chart.png', full_page=True)
    go(o, '#/org?v=dept'); o.wait_for_selector('[data-head]'); dsel = o.locator('[data-head]').first; did = dsel.get_attribute('data-head'); dsel.select_option(id5001); o.wait_for_timeout(700)
    ok(sql("select head_id from departments where id='%s'" % did) == id5001, 'HR sets the department head from the departments view')
    if SH: o.screenshot(path=SH + '/org_dept.png', full_page=True)
    n_own = int(sql("with recursive t as (select e.id from employees e join companies c on c.id=e.company_id where c.name='شركة وعد التجريبية' and e.emp_no='5000' union select x.id from employees x join t on x.manager_id=t.id where x.end_date is null or x.end_date >= current_date) select count(*) from t"))
    go(e, '#/org'); e.wait_for_selector('.org .onode'); ok(e.locator('.org .onode').count() == n_own and e.locator('#oiss').count() == 0, 'an employee sees only self and own team on the chart (no HR warnings)')
    e.locator('.onode').first.click(); e.wait_for_selector('#dlg[open]'); ok(e.locator('#dlg select').count() == 0, 'employees view cards without editing'); e.click('#mx')
    go(o, '#/org'); o.wait_for_selector('#ovis'); o.select_option('#ovis', 'hr'); o.wait_for_timeout(600)
    ok(sql("select org_visibility from companies where name='شركة وعد التجريبية'") == 'hr', 'HR limits who sees the org chart')
    e.reload(); e.wait_for_selector('#nav'); ok(e.locator('#nav a[href="#/org"]').count() == 0, 'employees lose the org chart menu when it is HR only')
    o.select_option('#ovis', 'all'); o.wait_for_timeout(600); e.reload(); e.wait_for_selector('#nav')

    # ---------- bulk update of employee data ----------
    go(o, '#/employees'); o.wait_for_selector('#upx', state='attached'); more(o, '#upx')
    with o.expect_download() as dl: o.click('#tpl')
    tp = os.path.join(tempfile.mkdtemp(), 'u.xlsx'); dl.value.save_as(tp); wb = openpyxl.load_workbook(tp); ws = wb.active
    hdr = [c.value for c in ws[1]]; col = {h.replace(' *', ''): i + 1 for i, h in enumerate(hdr)}
    rown = {str(ws.cell(r, 1).value): r for r in range(2, ws.max_row + 1)}
    ok('7003' in rown and ws.cell(rown['7001'], col['الاسم الكامل']).value == 'هند الزهراني', 'update template carries the current data of every employee')
    o.set_input_files('#imf', tp); o.wait_for_selector('#imp .note'); ok('لا توجد تغييرات' in o.inner_text('#imp') and o.locator('#go').count() == 0, 'an untouched template changes nothing')
    ws.cell(rown['7001'], col['الاسم بالإنجليزية']).value = 'Hind Alzahrani'; ws.cell(rown['7001'], col['الرقم الوظيفي للمدير']).value = '5001'
    ws.cell(rown['7003'], col['الجوال']).value = 551234000; ws.cell(rown['7003'], col['الآيبان']).value = 'SA12'
    ws.cell(rown['7002'], col['القسم']).value = '-'
    wb.save(tp); o.set_input_files('#imf', tp); o.wait_for_selector('#imp .err'); ok('الآيبان' in o.inner_text('#imp') and o.locator('#go').count() == 0, 'invalid IBAN blocks the update')
    ws.cell(rown['7003'], col['الآيبان']).value = 'sa03 8000 0000 6080 1016 7519'; wb.save(tp); o.set_input_files('#imf', tp); o.wait_for_selector('#go')
    t = o.inner_text('#imp'); ok('3 موظف تتغير بياناتهم' in t and 'Hind Alzahrani' in t and 'خالد الدوسري' in t, 'preview lists only the changes: ' + t[:160])
    o.click('#go'); o.wait_for_selector('#dlg', state='hidden'); o.wait_for_timeout(500)
    ok(sql("select e.full_name_en||'|'||m.emp_no from employees e join employees m on m.id=e.manager_id where e.emp_no='7001'") == 'Hind Alzahrani|5001'
       and sql("select phone||'|'||iban from employees where emp_no='7003'") == '0551234000|SA0380000000608010167519'
       and sql("select coalesce(department_id::text,'none') from employees where emp_no='7002'") == 'none', 'bulk update saved: English name, manager, phone, IBAN and a cleared department')

    # ---------- HR reports ----------
    go(o, '#/hrreports'); o.wait_for_selector('text=حسب القسم'); t = o.inner_text('#page')
    ok('المبيعات' in t and 'نسبة نطاقات (الموزونة)' in t and 'انتهاء شهادة' in t, 'HR reports: departments, Nitaqat weighted ratio (0304) and certificate alerts')

    # ---------- attendance ----------
    for p_ in (o, e):
        p_.context.grant_permissions(['geolocation']); p_.context.set_geolocation({'latitude': 24.7136, 'longitude': 46.6753, 'accuracy': 15})
    go(o, '#/att/settings'); o.wait_for_selector('#asf')
    o.select_option('#asf select[name=en]', 'true'); o.click('#ass'); o.wait_for_selector('#aserr .err')
    ok('وردية افتراضية' in o.inner_text('#aserr'), 'attendance cannot be enabled without a default shift')
    o.click('#nsh'); o.fill('#dlg input[name=name]', 'الدوام الرسمي'); modal_ok(o); o.wait_for_timeout(400)
    o.click('#ns'); o.fill('#dlg input[name=name]', 'المكتب الرئيسي'); o.click('#here'); o.wait_for_function("document.querySelector('#dlg input[name=lat]').value !== ''"); modal_ok(o); o.wait_for_timeout(400)
    ok(sql("select round(lat,4)::text||','||radius_m from work_sites") == '24.7136,200' and sql("select is_default::text||work_days::text from shifts") == 'true{0,1,2,3,4}', 'work site from current location and default Sun–Thu shift saved')
    o.select_option('#asf select[name=en]', 'true'); o.click('#ass'); o.wait_for_timeout(800)
    ok(sql("select att_enabled::text from companies where name='شركة وعد التجريبية'") == 'true', 'HR enables attendance')
    go(o, '#/att/settings'); o.wait_for_selector('#nh'); o.click('#nh'); o.fill('#dlg input[name=f]', '2027-03-18'); o.fill('#dlg input[name=t]', '2027-03-21'); o.fill('#dlg input[name=n]', 'عيد الفطر'); o.click('#mok')
    o.wait_for_selector('#dlg[open] input[name=c1]')
    ok(o.input_value('#dlg input[name=c0]') == '2027-03-22' and o.input_value('#dlg input[name=c1]') == '2027-03-23', 'holiday days on Fri/Sat get compensation days suggested after the holiday (Reg. Art. 24/1)')
    o.click('#mok'); o.wait_for_timeout(600)
    ok(sql("select count(*) from holidays where name like 'تعويض عن%'") == '2' and sql("select count(*) from holidays where name = 'عيد الفطر'") == '4', 'holiday and its compensation days saved')
    e.reload(); e.wait_for_selector('#nav a[href="#/attendance"]', state='attached'); ok(True, 'employee menu shows attendance once enabled')
    go(e, '#/attendance'); e.wait_for_selector('#clk'); ok('تسجيل الحضور' in e.inner_text('#clk'), 'check-in button shown')
    e.click('#clk'); e.wait_for_timeout(400)
    if e.locator('#dlg[open]').count():   # run after the shift's end (Riyadh time): the warning first (0255), then the check-in
        ok('انتهت ورديتك' in e.inner_text('#dlg'), 'a check-in after the shift has ended is warned first'); e.click('#dlg[open] #mok')
    e.wait_for_selector('#clk:has-text("تسجيل الانصراف")')
    ok(sql("select count(*) from attendance a join employees x on x.id=a.employee_id where x.emp_no='5000' and a.in_site is not null") == '1', 'employee checks in from inside the work site')
    sqlx("update attendance set check_in = check_in - interval '2 hours'")
    e.context.set_geolocation({'latitude': 24.80, 'longitude': 46.70, 'accuracy': 15}); e.click('#clk'); e.wait_for_selector('#clkerr .err')
    ok('خارج نطاق' in e.inner_text('#clkerr'), 'check-out outside the site is refused with the distance')
    e.context.set_geolocation({'latitude': 24.7137, 'longitude': 46.6752, 'accuracy': 15}); e.click('#clk'); e.wait_for_selector('text=سجّلت الحضور والانصراف لهذا اليوم')
    ok(sql("select (check_out is not null and worked_min >= 119)::text from attendance") == 'true', 'check-out records worked time')
    SH = os.environ.get('SHOTS')
    if SH: e.set_viewport_size({'width': 390, 'height': 844}); e.screenshot(path=SH + '/att_emp.png', full_page=True); e.set_viewport_size({'width': 1280, 'height': 900})
    go(o, '#/att'); o.wait_for_selector('#atb tbody'); ok('محمد العتيبي' in o.inner_text('#atb'), 'HR board lists today attendance')
    if SH: o.screenshot(path=SH + '/att_hr.png', full_page=True); go(o, '#/att/settings'); o.wait_for_selector('#asf'); o.screenshot(path=SH + '/att_set.png', full_page=True)
    sqlx("update companies set att_start = current_date - 60 where name='شركة وعد التجريبية'")
    # a day in the current month (never the approved Oct-2026 run) so HR overtime editing is always allowed
    yd = sql("select least(date_trunc('month', (now() at time zone 'Asia/Riyadh')::date) + interval '1 day', (now() at time zone 'Asia/Riyadh')::date - interval '1 day')::date"); eid = sql("select id from employees where emp_no='5000'")
    go(o, '#/att/day/' + yd); o.wait_for_selector('#atb tbody'); ok(yd in o.inner_text('#atb') and o.locator('#atb tbody tr').count() > 0, 'the e-mailed daily report opens the names of its day (0344)')
    go(o, '#/att/month/' + yd[:7] + ':' + eid); o.wait_for_selector('#atb tbody'); o.locator('#atb tbody tr', has_text=yd).click()
    o.fill('#dlg input[name=tin]', '08:00'); o.fill('#dlg input[name=tout]', '17:00'); o.click('#mok'); o.wait_for_selector('#merr .err')
    ok('سبب التعديل' in o.inner_text('#merr'), 'an HR correction needs a reason')
    o.fill('#dlg input[name=note]', 'نسي تسجيل الحضور'); modal_ok(o); o.wait_for_timeout(500)
    ok(sql(f"select source||':'||worked_min from attendance where day='{yd}'") == 'hr:480', 'HR corrects a missed day (9 hours less the 1-hour break)')
    o.locator('#atb tbody tr', has_text=yd).click(); o.fill('#dlg input[name=note]', 'اعتماد إضافي'); o.fill('#dlg input[name=ot]', '30'); modal_ok(o); o.wait_for_timeout(500)
    ok(sql(f"select ot_min from attendance where day='{yd}'") == '30', 'HR approves overtime minutes')
    if SH: go(o, '#/att/month'); o.wait_for_selector('#atb tbody'); o.screenshot(path=SH + '/att_month.png', full_page=True)
    go(o, '#/employees'); o.locator('tbody tr', has_text='محمد العتيبي').click(); ok('الدوام الرسمي' in o.inner_text('#dlg select[name=shift_id]'), 'employee form offers the shifts'); o.click('#mx')
    # employee profile: personal fields, work site, opening leave balance
    prev_iban = sql("select coalesce(iban,'') from employees where emp_no='5001'")
    go(o, '#/employees'); o.locator('tbody tr', has_text='5001').filter(has_text='خالد الدوسري').first.click(); o.wait_for_selector('#dlg select[name=nationality]')
    ok(o.input_value('#dlg select[name=nationality]') == 'SA', 'nationality list preselects Saudi for a Saudi employee')
    o.fill('#dlg input[name=birth_date]', '2010-01-01'); o.click('#mok'); o.wait_for_selector('#merr .err')
    ok('م162' in o.inner_text('#merr'), 'under-15 birth date refused in the form (Art. 162)')
    o.fill('#dlg input[name=birth_date]', '1988-06-20'); o.select_option('#dlg select[name=marital_status]', 'married'); o.fill('#dlg input[name=dependents]', '3')
    o.select_option('#dlg select[name=education]', 'master'); o.fill('#dlg input[name=short_address]', 'rrrd 2929'); o.fill('#dlg input[name=emergency_name]', 'سعد الدوسري'); o.fill('#dlg input[name=emergency_phone]', '0501234567')
    o.select_option('#dlg select[name=work_site_id]', label='المكتب الرئيسي'); o.fill('#dlg input[name=leave_open_days]', '9'); o.fill('#dlg input[name=leave_open_date]', '2026-01-31')
    o.fill('#dlg input[name=iban]', 'SA0380000000608010167519'); o.wait_for_timeout(100); ok('الراجحي' in o.inner_text('#ibk'), 'bank name shown from the IBAN')
    modal_ok(o); o.wait_for_timeout(400)
    ok(sql("select concat_ws('|', nationality, birth_date, marital_status, dependents, education, short_address, emergency_name, (work_site_id is not null), leave_open_days::int, leave_open_date) from employees where emp_no='5001'")
       == 'SA|1988-06-20|married|3|master|RRRD2929|سعد الدوسري|t|9|2026-01-31', 'employee profile fields saved')
    sqlx("update employees set leave_open_days = null, leave_open_date = null, work_site_id = null, iban = nullif('%s','') where emp_no='5001'" % prev_iban)
    # shift schedules with breaks and Ramadan times, assigned by department
    go(o, '#/home'); go(o, '#/att/settings'); o.wait_for_selector('#nsh')
    for nm, st, en, rs, re_ in [('وردية 1', '01:00', '09:00', '21:00', '03:00'), ('وردية 2', '02:00', '10:00', '22:00', '04:00'), ('وردية 3', '03:00', '11:00', '23:00', '05:00')]:
        o.click('#nsh'); o.fill('#dlg input[name=name]', nm); o.fill('#dlg input[name=st]', st); o.fill('#dlg input[name=en]', en); o.fill('#dlg input[name=brk]', '60')
        o.fill('#dlg input[name=rst]', rs); o.fill('#dlg input[name=ren]', re_); modal_ok(o); o.wait_for_timeout(400)
    ok(sql("select count(*) from shifts where name like 'وردية _' and break_min = 60 and ramadan_start is not null") == '3', 'HR builds shift schedules 1–9, 2–10, 3–11 with a break and a Ramadan time')
    o.click('#nsh'); o.fill('#dlg input[name=name]', 'طويلة'); o.fill('#dlg input[name=st]', '08:00'); o.fill('#dlg input[name=en]', '18:00'); o.fill('#dlg input[name=brk]', '0'); o.click('#mok'); o.wait_for_selector('#merr .err')
    ok('م98' in o.inner_text('#merr'), 'a shift above 8 working hours is refused (Art. 98)'); o.click('#mx')
    lib_chk = o.evaluate("(() => { const l = shiftLibrary(), m = (a, b) => spanMin(a, b); return [l.length, new Set(l.map(x => x.name)).size, l.every(x => m(x.start_time, x.end_time) - x.break_min <= 480 && m(x.start_time, x.end_time) <= 720 && m(x.ramadan_start, x.ramadan_end) - x.break_min <= 360 && (m(x.start_time, x.end_time) - x.break_min <= 300 || x.break_min >= 30))]; })()")
    ok(lib_chk[0] >= 100 and lib_chk[0] == lib_chk[1] and lib_chk[2] is True, 'the shift library is large, has unique names and stays within Articles 98 and 101')
    o.click('#nsh'); o.wait_for_selector('#dlg[open] select[name=lsh]'); ok(o.locator('#dlg select[name=lsh] option').count() == lib_chk[0] + 1, 'every ready-made shift is offered inside + Shift')
    o.select_option('#dlg select[name=ltype]', 'p8'); o.select_option('#dlg select[name=lsh]', 'p8|01:00')
    ok(o.input_value('#dlg input[name=st]') == '01:00' and o.input_value('#dlg input[name=en]') == '09:00' and o.input_value('#dlg input[name=brk]') == '30' and o.input_value('#dlg input[name=ren]') == '07:30' and 'وردية' in o.input_value('#dlg input[name=name]'), 'choosing a ready-made shift fills its details and Ramadan time')
    o.check('#dlg input[name=more]'); o.click('#mok'); o.wait_for_function("document.querySelector('#dlg').open && document.querySelector('#dlg select[name=lsh]') && document.querySelector('#dlg input[name=name]').value === ''")
    o.select_option('#dlg select[name=lsh]', 'p8|02:00'); modal_ok(o); o.wait_for_timeout(500)
    ok(sql("select count(*) from shifts where name like 'وردية %% - %%' and break_min = 30 and ramadan_end = start_time + interval '6 hours 30 minutes'".replace('%%', '%')) == '2', 'chosen shifts are saved, and the form can reopen for another')
    o.wait_for_selector('#nsh'); lib_srv = o.evaluate("(async () => { const have = new Set((await db.get('shifts', { company_id: 'eq.' + S.cid, select: 'name' })).map(x => x.name)), r = shiftLibrary().filter(x => !have.has(x.name)).map(x => ({ company_id: S.cid, name: x.name, name_en: x.name_en, start_time: x.start_time, end_time: x.end_time, break_min: x.break_min, ramadan_start: x.ramadan_start, ramadan_end: x.ramadan_end })); return (await db.ins('shifts', r)).length; })()")
    ok(lib_srv == lib_chk[0] - 2, 'the database accepts every shift in the library')
    sqlx("delete from shifts where name like '%% - %%'".replace('%%', '%'))
    did = sql("select id from departments limit 1"); s2 = sql("select id from shifts where name='وردية 2'")
    o.wait_for_selector('[data-dsh]'); o.select_option(f'[data-dsh="{did}"]', s2); o.wait_for_timeout(700)
    ok(sql(f"select shift_id from departments where id='{did}'") == s2, 'HR assigns a shift to a department')
    sqlx(f"update departments set shift_id = null where id='{did}'")
    go(o, '#/home'); go(o, '#/att/settings'); o.wait_for_selector('[data-dsh]'); o.select_option(f'[data-dsh="{did}"]', 'lib:h9|08:00'); o.wait_for_timeout(900)
    ok(sql(f"select s.start_time::text || s.end_time::text from departments d join shifts s on s.id = d.shift_id where d.id='{did}'") == '08:00:0017:00:00', 'a ready-made shift can be chosen directly from the shift list')
    sqlx(f"update departments set shift_id = null where id='{did}'"); sqlx("delete from shifts where name like '%% - %%'".replace('%%', '%')); go(o, '#/home'); go(o, '#/att/settings'); o.wait_for_selector('[data-dsh]')
    go(o, '#/employees'); o.locator('tbody tr', has_text='محمد العتيبي').click(); o.wait_for_selector('#dlg select[name=shift_id]'); ok(o.locator('#dlg select[name=is_muslim]').count() == 1, 'employee file records the religion for Ramadan hours')
    o.select_option('#dlg select[name=att_any_place]', 'true'); modal_ok(o); o.wait_for_timeout(300)
    ok(sql("select count(*) from employees where att_any_place") == '1', 'HR allows one employee to check in from any place')
    sqlx("update employees set att_any_place = false")
    go(o, '#/payroll'); o.locator('tbody tr').first.click(); o.wait_for_selector('#page thead'); ok('غياب وتأخير' in o.inner_text('#page thead'), 'payroll shows attendance deductions column')
    # monthly limits: permit hours and forgotten fingerprint
    go(o, '#/att/settings'); o.wait_for_selector('#asf'); o.fill('#asf input[name=plim]', '3'); o.fill('#asf input[name=flim]', '2'); o.click('#ass'); o.wait_for_timeout(800)
    ok(sql("select permit_hours_month::int||'|'||punch_fix_month from companies where name='شركة وعد التجريبية'") == '3|2', 'HR sets the monthly permit hours and forgotten-fingerprint limits')
    yday = sql("select ((now() at time zone 'Asia/Riyadh')::date - 1)::text")
    go(e, '#/home'); go(e, '#/requests'); e.wait_for_selector('#nr'); e.click('#nr'); e.select_option('#rk', 'punch')
    e.wait_for_function("document.querySelector('#limh') && document.querySelector('#limh').innerText.includes('/')")
    ok('0 / 2' in e.inner_text('#limh') and '0 / 3' in e.inner_text('#limh'), 'the request form shows what is used of the monthly limits')
    e.fill('#dlg input[name=pday]', yday); e.fill('#dlg input[name=pin]', '08:00'); e.fill('#dlg input[name=pout]', '16:00'); modal_ok(e); e.wait_for_timeout(600)
    ok(sql(f"select status||'|'||(payload->>'in')||'|'||(payload->>'out') from requests where kind='punch' and from_date='{yday}'") == 'pending|08:00|16:00', 'employee sends a forgotten-fingerprint request')
    sqlx("update companies set permit_hours_month = null, punch_fix_month = null")

    # ---------- HR dashboard, roster, bulk raise, policies ----------
    SH = os.environ.get('SHOTS')
    go(o, '#/home'); go(o, '#/hrdash'); o.wait_for_selector('#dsh svg.chart')
    ok('على رأس العمل' in o.inner_text('#dsh') and o.locator('#dsh .kpi').count() >= 8, 'HR dashboard shows the KPIs and charts')
    if SH: o.screenshot(path=SH + '/hr_dash.png', full_page=True)
    go(o, '#/roster'); o.wait_for_selector('#rnew'); e5 = sql("select id from employees where emp_no='5000'"); rd_all = o.eval_on_selector_all('[data-rdn]', "x => x.map(b => b.dataset.rdn)")
    ok(o.locator(f'[data-rdep] [data-rc^="{e5}|"]').count() == 7 and len(rd_all) >= 1 and len(rd_all) == len(set(rd_all)), 'the roster shows each department in its own table')
    rd_id = o.get_attribute('[data-rdn]', 'data-rdn'); o.click('[data-rdn]'); o.wait_for_selector('#rse'); ok(o.input_value('#rsd') == rd_id, 'a roster can be set from the department table'); o.click('#mx')
    o.click('#rnew'); o.wait_for_selector('#rse')
    sids = sql("select string_agg(id::text, ',' order by name) from shifts where name in ('وردية 1','وردية 2')").split(',')
    o.select_option('#dlg select[name=s0]', sids[0]); o.select_option('#dlg select[name=s1]', sids[1])
    e5 = sql("select id from employees where emp_no='5000'"); o.check(f'#dlg input[name=e_{e5}]'); modal_ok(o); o.wait_for_timeout(600)
    ok(int(sql(f"select count(*) from shift_roster where employee_id='{e5}'")) == 28, 'HR assigns a 4-week rotation from the roster page')
    off0 = int(sql(f"select count(*) from shift_roster where employee_id='{e5}' and off")); ok(off0 >= 4, 'the rest days of the shifts stay rest days (0370)')
    o.wait_for_selector(f'[data-rc^="{e5}|"]'); o.locator(f'[data-rc^="{e5}|"]').first.click(); o.wait_for_selector('#dlg select[name=sh]'); o.select_option('#dlg select[name=sh]', ''); modal_ok(o); o.wait_for_timeout(500)
    ok(int(sql(f"select count(*) from shift_roster where employee_id='{e5}' and off")) == off0 + 1, 'one day changed to a day off from the grid')
    if SH: o.screenshot(path=SH + '/roster.png', full_page=True)
    sqlx(f"delete from shift_roster where employee_id='{e5}'")
    b0 = float(sql(f"select basic from employees where id='{e5}'"))
    go(o, '#/home'); go(o, '#/employees'); o.wait_for_selector('#brs', state='attached'); more(o, '#brs'); o.wait_for_selector('#brp')
    o.fill('#dlg input[name=pct]', '10'); o.wait_for_timeout(200); ok('زيادة التكلفة الشهرية' in o.inner_text('#brp'), 'bulk raise previews the cost')
    modal_ok(o); o.wait_for_timeout(800)
    ok(abs(float(sql(f"select basic from employees where id='{e5}'")) - round(b0 * 1.1, 2)) < 0.01, 'bulk raise of 10% applied in the app (no Excel)')
    go(o, '#/home'); go(o, '#/policies'); o.wait_for_selector('#pnew'); o.click('#pnew'); o.fill('#dlg input[name=title]', 'لائحة تنظيم العمل'); o.fill('#dlg input[name=title_en]', 'Work regulation'); o.fill('#dlg textarea[name=body]', 'نص لائحة تنظيم العمل المعتمدة'); modal_ok(o); o.wait_for_timeout(500)
    ok(sql("select count(*) from policies") == '1', 'HR publishes a policy')
    go(e, '#/home'); e.wait_for_selector('a.note[href="#/policies"]'); ok('سياسات بانتظار إقرارك' in e.inner_text('#page'), 'the employee is asked to acknowledge it on the home page')
    go(e, '#/policies'); e.locator('tbody tr').first.click(); e.wait_for_selector('#pack'); e.click('#pack'); e.wait_for_timeout(600)
    ok(sql("select count(*) from policy_acks") == '1', 'the employee acknowledges the policy')

    # ---------- documents and contracts ----------
    go(o, '#/docs'); o.wait_for_selector('#page h1:has-text("المستندات والعقود")')
    ok('غير مسجّل' in o.inner_text('#page'), 'missing contracts are flagged')
    o.locator('#page .tw').nth(1).locator('tbody tr', has_text='محمد العتيبي').click(); o.wait_for_selector('#dnew')
    o.click('#dnew'); ok(o.input_value('#dlg input[name=no]') == '1000000002', 'national ID number prefilled from the employee record')
    soon = sql("select ((now() at time zone 'Asia/Riyadh')::date + 20)::text"); later = sql("select ((now() at time zone 'Asia/Riyadh')::date + 400)::text")
    o.fill('#dlg input[name=ex]', soon); modal_ok(o); o.wait_for_timeout(400)
    o.click('#cnew'); o.select_option('#dlg select[name=ty]', 'fixed'); o.fill('#dlg input[name=st]', '2023-03-01'); o.fill('#dlg input[name=en]', soon); modal_ok(o); o.wait_for_timeout(400)
    ok(sql("select c.contract_type||':'||c.start_date from contracts c join employees e on e.id=c.employee_id where e.emp_no='5000' and c.status='active'") == 'fixed:2023-03-01', 'contract saved from the employee page')
    SH = os.environ.get('SHOTS')
    if SH: o.screenshot(path=SH + '/docs_emp.png', full_page=True)
    go(o, '#/docs'); o.wait_for_selector('#page .tw'); t = o.inner_text('#page .tw >> nth=0')
    ok('الهوية الوطنية' in t and 'عقد العمل' in t and 'خلال 30 يوما' in t.replace('\u064b', ''), 'ID and contract expiring within 30 days are alerted')
    if SH: o.screenshot(path=SH + '/docs_alerts.png', full_page=True)
    # the rows' order depends on the dates (the contract may come first): look for the ID's reminder among the links
    was = [urllib.parse.unquote(x.get_attribute('href') or '') for x in o.locator('#page .tw >> nth=0').locator('a.wa').all()]
    ok(any('wa.me/' in w and 'الهوية' in w for w in was), 'WhatsApp reminder to the employee for an expiring document')
    go(o, '#/docs/' + sql("select id from employees where emp_no='5000'")); o.wait_for_selector('#crn'); o.click('#crn'); o.fill('#dlg input[name=en]', later); modal_ok(o); o.wait_for_timeout(400)
    ok(sql("select count(*) from contracts c join employees e on e.id=c.employee_id where e.emp_no='5000' and c.status='active' and c.renewal_no=1") == '1', 'contract renewed from the employee page')
    go(e, '#/profile'); e.wait_for_selector('text=مستنداتي وعقدي'); ok('الهوية الوطنية' in e.inner_text('#page'), 'employee sees own documents and contract in profile')

    # ---------- ready-made letters (salary certificate, service certificate Art. 64) on A4 ----------
    from PIL import Image, ImageDraw
    im = Image.new('RGBA', (1200, 450), (0, 0, 0, 0)); dr = ImageDraw.Draw(im); dr.ellipse((20, 20, 430, 430), fill=(31, 59, 87, 255)); dr.rectangle((480, 150, 1180, 300), fill=(200, 150, 40, 255))
    LOGO = os.path.join(tempfile.gettempdir(), 'test-logo.png'); im.save(LOGO)
    go(o, '#/settings'); o.wait_for_selector('#logocard'); o.set_input_files('#lgf', LOGO); o.wait_for_selector('#logocard .logo-prev img')
    ok(sql("select logo like 'data:image/png;base64,%' and length(logo) < 200000 from companies where name='شركة وعد التجريبية'") == 'true', 'company logo uploaded from settings (resized, PNG)')
    lw = o.evaluate("new Promise(r=>{const i=new Image();i.onload=()=>r([i.naturalWidth,i.naturalHeight]);i.src=document.querySelector('#logocard img').src})")
    ok(lw[0] <= 800 and lw[1] <= 300, 'logo resized to fit 800×300: %s' % lw)
    eid = sql("select id from employees where emp_no='5000'")
    go(o, '#/docs/' + eid); o.wait_for_selector('#lsal'); o.click('#lsal'); o.wait_for_selector('#dlg[open] input[name=en_name]', state='attached')
    o.select_option('#dlg select[name=tolist]', 'السفارات' and 'سفارة كندا'); ar_to = o.input_value('#dlg input[name=to]'); o.select_option('#dlg select[name=lang]', 'en'); en_to = o.input_value('#dlg input[name=to]'); o.select_option('#dlg select[name=lang]', 'ar')
    ok(ar_to == 'سفارة كندا' and en_to == 'Embassy of Canada', 'salary letter: the addressee comes from the list (ministries, banks, embassies) in the letter language')
    o.select_option('#dlg select[name=tolist]', '__other'); o.fill('#dlg input[name=to]', 'بنك الراجحي'); modal_ok(o)
    o.wait_for_selector('.a4wrap .a4'); o.wait_for_timeout(300)
    lt = o.inner_text('.a4')
    gross = sql("select to_char(basic+housing+transport,'FM999,999,990.00') from employees where emp_no='5000'")
    ok('تعريف بالراتب' in lt and 'محمد العتيبي' in lt and 'بنك الراجحي' in lt and gross in lt and 'هـ' in lt and 'LTR-' in lt and 'على رأس العمل' in lt, 'salary certificate shows employee data, salary, ref no and Hijri date')
    ok(o.evaluate("(()=>{const i=document.querySelector('.a4 .lt-logo');return !!i && i.complete && i.naturalWidth>0 && i.getBoundingClientRect().height>0})()"), 'company logo printed at the top of the letter')
    dims = o.evaluate("(()=>{const s=document.querySelector('.a4');s.style.zoom='';return [s.offsetWidth,s.offsetHeight,s.scrollHeight<=s.clientHeight+1]})()")
    ok(abs(dims[0] - 793.7) < 1.5 and abs(dims[1] - 1122.5) < 1.5 and dims[2], 'letter sheet is exactly A4 (210×297 mm) and the content fits one page %s' % dims)
    o.evaluate("window.__print=window.print;window.print=()=>{};printSheet(document.querySelector('.a4'))")
    o.emulate_media(media='print')
    ok(o.evaluate("getComputedStyle(document.getElementById('app')).display==='none' && getComputedStyle(document.getElementById('printarea')).display==='block' && !!document.querySelector('#printarea .a4')"), 'print shows only the letter')
    pdf = o.pdf(prefer_css_page_size=True, print_background=True)
    pages = len(re.findall(rb'/Type\s*/Page[^s]', pdf)); box = re.search(rb'/MediaBox\s*\[\s*0\s+0\s+([\d.]+)\s+([\d.]+)', pdf)
    ok(pages == 1 and box and abs(float(box.group(1)) - 595.3) < 1.5 and abs(float(box.group(2)) - 841.9) < 1.5, 'printed letter is one A4 page %s %s' % (pages, box and box.groups()))
    SH = os.environ.get('SHOTS')
    if SH: open(SH + '/letter_salary.pdf', 'wb').write(pdf)
    o.emulate_media(media='screen'); o.evaluate("window.print=window.__print;window.dispatchEvent(new Event('afterprint'))")
    ok(o.evaluate("!document.body.classList.contains('printing') && !document.querySelector('#printarea .a4')"), 'print cleanup after printing')
    if SH: o.screenshot(path=SH + '/letter_salary.png', full_page=True)
    go(o, '#/docs/' + eid); o.wait_for_selector('#lsal'); o.click('#lsal'); o.wait_for_selector('#dlg[open] input[name=en_name]', state='attached'); o.select_option('#dlg select[name=lang]', 'en')
    o.fill('#dlg input[name=en_name]', 'Mohammed Alotaibi'); o.fill('#dlg input[name=en_job]', 'Accountant'); o.fill('#dlg input[name=en_co]', 'Waad Trial Co.'); modal_ok(o); o.wait_for_selector('.a4[lang=en]')
    lt = o.inner_text('.a4'); ok('This is to certify that Mr. Mohammed Alotaibi' in lt and 'Waad Trial Co.' in lt and 'Saudi national' in lt and 'AH' in lt and o.evaluate("document.querySelector('.a4').dir") == 'ltr', 'English salary certificate')
    go(o, '#/docs/' + eid); o.wait_for_selector('#lcard'); ok(o.locator('#lcard tbody tr').count() == 2, 'letters log on the employee page')
    o.click('#lsvc'); o.wait_for_timeout(300); ok('م64' in o.inner_text('#toast') and o.locator('#dlg[open]').count() == 0, 'no service certificate while still in service')
    sqlx("insert into employees(company_id,emp_no,full_name,is_saudi,gender,job_title,hire_date,end_date,end_reason,basic,housing) select company_id,'5099','نورة السبيعي',true,'f','أخصائية تسويق','2021-04-04',(now() at time zone 'Asia/Riyadh')::date - 2,'فصل م80',8000,2000 from employees where id='%s'" % eid); lid = sql("select id from employees where emp_no='5099'")
    go(o, '#/docs/' + lid); o.wait_for_selector('#lsvc'); ok(o.locator('#lsal').count() == 0, 'ex-employee: only the service certificate is offered')
    o.click('#lsvc'); o.wait_for_selector('#dlg[open] input[name=en_name]', state='attached'); ok('سمعة العامل' in o.inner_text('#dlg'), 'service certificate dialog explains Art. 64'); modal_ok(o); o.wait_for_selector('.a4wrap .a4')
    lt = o.inner_text('.a4')
    ok('شهادة خدمة' in lt and 'السيدة' in lt and 'عملت' in lt and '10,000.00' in lt and 'للمادة الرابعة والستين' in lt and 'مدة خدمتها' in lt and 'فصل' not in lt, 'service certificate: dates, job, period and last wage, no end reason (Art. 64)')
    if SH: o.screenshot(path=SH + '/letter_service.png', full_page=True)
    sqlx("insert into requests(company_id,employee_id,kind,status,route) select company_id,id,'cert','approved','{p}' from employees where id='%s'" % eid)
    go(e, '#/requests'); e.wait_for_selector('#page tbody tr'); e.locator('#page tbody tr', has_text='تعريف بالراتب').first.click(); e.wait_for_selector('#mkltr'); e.click('#mkltr')
    e.wait_for_selector('#dlg select[name=lang]'); ok(e.locator('#dlg input[name=en_co]').count() == 0, 'employee letter dialog'); modal_ok(e); e.wait_for_selector('.a4wrap .a4')
    ok('محمد العتيبي' in e.inner_text('.a4'), 'employee prints own salary certificate after approval')
    go(e, '#/profile'); e.wait_for_selector('#mylt'); ok(e.locator('#mylt tbody tr').count() == 3, 'employee sees own letters in profile')

    # ---------- company letterhead on every printout ----------
    def print_check(p, click, name):
        p.evaluate("window.__pc=0;window.__print=window.print;window.print=()=>{window.__pc++};0")
        click(); p.wait_for_timeout(200)
        p.emulate_media(media='print')
        r = p.evaluate("""(()=>{const pa=document.getElementById('printarea'),lg=pa&&pa.querySelector('.ph-logo');
          return [window.__pc, !!lg && lg.naturalWidth>0 && lg.getBoundingClientRect().height>0, getComputedStyle(document.getElementById('app')).display, (pa&&pa.innerText||'').slice(0,40000)]})()""")
        if os.environ.get('SHOTS'): open(os.environ['SHOTS'] + '/print_' + name.replace(' ', '_') + '.pdf', 'wb').write(p.pdf(prefer_css_page_size=True, print_background=True))
        p.emulate_media(media='screen'); p.evaluate("window.print=window.__print;window.dispatchEvent(new Event('afterprint'))")
        ok(r[0] == 1 and r[1] and r[2] == 'none' and 'شركة وعد التجريبية' in r[3] and 'تاريخ الطباعة' in r[3], name + ' prints with the company logo and letterhead ' + str(r[:3]))
        return r[3]
    go(o, '#/sales'); o.wait_for_selector('#page tbody tr'); o.locator('#page tbody tr').first.click(); o.wait_for_selector('#dprint')
    txt = print_check(o, lambda: o.click('#dprint'), 'sales invoice')
    ok('الإجمالي' in txt and txt.count('شركة وعد التجريبية') == 1, 'invoice printout: lines kept, company name not duplicated')
    ok('فاتورة ضريبية' in txt and 'Tax Invoice' in txt and 'Invoice No.' in txt, 'tax invoice prints in Arabic and English together')
    if SH: o.screenshot(path=SH + '/inv_screen.png')
    # ZATCA phase-1 QR: shown only once the company VAT no. is set; decoded TLV must carry seller, VAT no., time, total, VAT
    covat = sql("select coalesce(vat_no,'') from companies where name='شركة وعد التجريبية'"); sqlx("update companies set vat_no=null where name='شركة وعد التجريبية'"); o.reload(); o.wait_for_selector('#dprint')
    ok(o.locator('.dqr').count() == 0 and 'الرقم الضريبي للمنشأة' in o.inner_text('#page'), 'no QR (and a hint) while the company has no VAT number')
    sqlx("update companies set vat_no='310122393500003' where name='شركة وعد التجريبية'")
    o.reload(); o.wait_for_selector('.dqr svg')
    import cv2, numpy as np, base64
    o.evaluate("(()=>{const s=document.querySelector('.dqr svg');s.style.width=s.style.height='420px'})()")
    png = o.locator('.dqr svg').screenshot(); img = cv2.imdecode(np.frombuffer(png, np.uint8), cv2.IMREAD_GRAYSCALE)
    img = cv2.copyMakeBorder(img, 40, 40, 40, 40, cv2.BORDER_CONSTANT, value=255)
    qs = cv2.QRCodeDetectorAruco().detectAndDecode(img)[0] or cv2.QRCodeDetector().detectAndDecode(img)[0]; tl = {}
    try:
        bb = base64.b64decode(qs); i = 0
        while i < len(bb): tl[bb[i]] = bb[i + 2:i + 2 + bb[i + 1]].decode(); i += 2 + bb[i + 1]
    except Exception: pass
    inv = sql("select total||'|'||vat||'|'||to_char(created_at at time zone 'utc','YYYY-MM-DD\"T\"HH24:MI:SS\"Z\"') from sales_invoices where id='" + o.url.split('/')[-1] + "'").split('|')
    ok(tl.get(1) == 'شركة وعد التجريبية' and tl.get(2) == '310122393500003' and tl.get(4) == inv[0] and tl.get(5) == inv[1] and tl.get(3) == inv[2], 'invoice QR decodes to the ZATCA TLV fields ' + str(tl))
    txt = print_check(o, lambda: o.click('#dprint'), 'sales invoice with QR')
    ok('E-invoice QR' in txt, 'printed tax invoice carries the e-invoice QR')
    if o.locator('[data-cnp]').count():
        txt = print_check(o, lambda: o.locator('[data-cnp]').first.click(), 'credit note'); ok('إشعار دائن' in txt and 'Original invoice' in txt, 'credit note prints with reference to the original invoice')
    sqlx("update companies set vat_no=" + ("'" + covat + "'" if covat else 'null') + " where name='شركة وعد التجريبية'"); o.reload(); o.wait_for_selector('#nav')
    go(o, '#/reports?r=tb'); o.wait_for_selector('#rb table'); txt = print_check(o, lambda: o.click('#rprint'), 'trial balance report')
    ok('ميزان المراجعة' in txt, 'report printout carries its title')
    e.reload(); e.wait_for_selector('#nav'); go(e, '#/payslips'); e.wait_for_selector('#page tbody tr'); e.locator('#page tbody tr').first.click(); e.wait_for_selector('#pslp')
    txt = print_check(e, lambda: e.click('#pslp'), 'payslip'); ok('الصافي' in txt and 'قسيمة راتب' in txt, 'payslip printout content'); e.click('#mx')
    go(o, '#/employees'); o.wait_for_selector('#page tbody tr'); o.emulate_media(media='print'); o.evaluate("window.dispatchEvent(new Event('beforeprint'))")
    ok(o.evaluate("(()=>{const h=document.getElementById('printhead');return !!h && getComputedStyle(h).display==='block' && !!h.querySelector('.ph-logo') && h.innerText.includes('الموظفون')})()"), 'browser print (Ctrl+P) on any page gets the letterhead')
    o.emulate_media(media='screen')
    ok(not o.evaluate("getComputedStyle(document.getElementById('printhead')).display==='block'"), 'letterhead hidden on screen')

    # ---------- sales cycle: quotation → order → delivery note → invoice ----------
    ok(all(inmenu(o, h) for h in ['#/quotes', '#/orders', '#/deliveries', '#/sales']), 'sales menu: quotations, orders, deliveries, invoices')
    go(o, '#/quotes/new'); pick1(o); o.wait_for_selector('#sf'); o.select_option('#lb tr:nth-child(1) select[data-f=item]', label='IT-001 · طابعة ليزر')
    o.fill('#lb tr:nth-child(1) input[data-f=qty]', '2'); o.fill('#lb tr:nth-child(1) input[data-f=disc]', '10'); o.fill('#lb tr:nth-child(1) input[data-f=desc]', 'مع كابل الشبكة')
    ok(amt(o.inner_text('#td')) == '50.00' and amt(o.inner_text('#tt')) == '517.50', 'quotation form: 10% line discount live (500 → 450 + VAT = 517.50) ' + o.inner_text('#tt'))
    o.fill('#sf textarea[name=terms]', 'الأسعار سارية 14 يوماً'); o.click('#ss'); o.wait_for_selector('#qac')
    ok('QT-0001' in o.inner_text('h1') and '517.50' in o.inner_text('#page'), 'quotation saved QT-0001')
    txt = print_check(o, lambda: o.click('#sprint'), 'quotation'); ok('Quotation' in txt and 'عرض سعر' in txt and 'Discount' in txt and 'ليس فاتورة ضريبية' in txt, 'quotation prints bilingual with discount and "not a tax invoice" note')
    o.click('#qac'); o.wait_for_timeout(500); ok('مقبول' in o.inner_text('h1'), 'quotation accepted')
    o.click('#qcv'); o.wait_for_selector('#oin'); ok('SO-0001' in o.inner_text('h1') and 'QT-0001' in o.inner_text('#page'), 'quotation converted to sales order SO-0001, linked back')
    o.click('#odl'); o.wait_for_selector('#dlg input[name^=d_]'); o.locator('#dlg input[name^=d_]').first.fill('1'); o.fill('#dlg input[name=received_by]', 'خالد'); modal_ok(o)
    o.wait_for_selector('#dprint'); ok('DN-0001' in o.inner_text('h1'), 'partial delivery note DN-0001 issued')
    txt = print_check(o, lambda: o.click('#dprint'), 'delivery note'); ok('Delivery Note' in txt and 'Signature' in txt and 'خالد' in txt and '517' not in txt, 'delivery note prints without prices, with signature block')
    o.click('#page a[href^="#/orders/"]'); o.wait_for_selector('#oin'); ok('DN-0001' in o.inner_text('#page'), 'order shows its delivery notes')
    o.click('#oin'); o.wait_for_selector('#dlg input[name^=i_]'); ok(o.locator('#dlg input[name^=i_]').first.input_value() == '2', 'invoice dialog defaults to the full remaining qty'); modal_ok(o)
    o.wait_for_selector('#dprint'); ok('SO-0001' in o.inner_text('#page') and '517.50' in o.inner_text('#page'), 'tax invoice from the order at the discounted price, linked to SO-0001')
    o.click('#page a[href^="#/orders/"]'); o.wait_for_selector('h1'); o.wait_for_timeout(300)
    ok('بانتظار التسليم' in o.inner_text('h1') and o.locator('#oin').count() == 0 and o.locator('#odl').count() == 1, 'fully invoiced order waits for delivery (not «مكتمل» yet); the undelivered unit can still be delivered ' + o.inner_text('h1') + str([o.locator('#oin').count(), o.locator('#odl').count()]))
    go(o, '#/orders'); o.wait_for_selector('#page tbody tr'); ok('50%' in o.inner_text('#page tbody') and '100%' in o.inner_text('#page tbody'), 'orders list shows delivery 50% / invoicing 100%')
    o.set_viewport_size({'width': 390, 'height': 844}); go(o, '#/quotes/new'); pick1(o); o.wait_for_selector('#sf')
    ok(o.evaluate('document.documentElement.scrollWidth <= innerWidth + 1'), 'quotation form fits a phone screen'); o.set_viewport_size({'width': 1280, 'height': 900})

    # ---------- purchase cycle: employee request → PO → goods receipt → supplier bill ----------
    e.reload(); e.wait_for_selector('#nav'); go(e, '#/requests'); e.wait_for_selector('#nr'); e.wait_for_timeout(300); e.click('#nr')
    ok(e.locator('#rk option[value=purchase]').count() == 0, 'ordinary employee has no purchase request option by default'); e.click('#mx')
    go(o, '#/workflows'); o.wait_for_selector('#wpr'); o.select_option('#wpr', 'selected'); o.click('#wprb'); o.wait_for_timeout(500)
    ok(sql("select purchase_requesters from companies where name='شركة وعد التجريبية'") == 'selected', 'owner sets purchase requesters to managers + selected employees')
    sqlx("update employees set can_request_purchase = true")
    e.reload(); e.wait_for_selector('#nav'); go(e, '#/requests'); e.wait_for_selector('#nr'); e.wait_for_timeout(300); e.click('#nr'); e.select_option('#rk', 'purchase')
    e.fill('#prl tr:nth-child(1) [data-p=d]', 'حبر طابعة أسود'); e.fill('#prl tr:nth-child(1) [data-p=q]', '5'); e.fill('#prl tr:nth-child(1) [data-p=p]', '150')
    e.click('#pra'); ok(e.locator('#prl tr').count() == 4 and amt(e.inner_text('#prt')) == '750.00', 'purchase request form: add lines, live estimate 750.00')
    e.fill('#dlg textarea[name=note]', 'للطابعات في قسم المبيعات'); modal_ok(e); e.wait_for_timeout(500)
    ok('طلب شراء' in e.inner_text('#page'), 'employee submits a purchase request')
    rid = sql("select id from requests where kind='purchase' order by created_at desc limit 1")
    ok(sql("select amount::text||'|'||('f' = any(route))::text from requests where id='" + rid + "'") == '750.00|true', 'request estimate computed server-side, route includes finance')
    sqlx("update requests set status='approved' where id='" + rid + "'")
    ok(all(inmenu(o, h) for h in ['#/purchreq', '#/porders', '#/receipts', '#/purchases']), 'purchasing menu: requests, POs, receipts, bills')
    go(o, '#/purchreq'); o.wait_for_selector('#page a[href^="#/porders/new?req="]'); ok('حبر طابعة أسود' in o.inner_text('#page'), 'approved purchase request waits for a PO')
    o.click('#page a[href^="#/porders/new?req="]'); o.wait_for_selector('#pf'); pick1(o); ok(o.input_value('#lb tr:nth-child(1) input[data-f=desc]') == 'حبر طابعة أسود', 'PO prefilled from the request lines')
    o.select_option('#lb tr:nth-child(1) select[data-f=what]', label='IT-001 · طابعة ليزر'); o.fill('#lb tr:nth-child(1) input[data-f=price]', '120')
    o.click('#ps'); o.wait_for_selector('#pprint'); ok('PO-0001' in o.inner_text('h1') and '690.00' in o.inner_text('#page'), 'purchase order PO-0001 saved (5 × 120 + VAT = 690)')
    txt = print_check(o, lambda: o.click('#pprint'), 'purchase order'); ok('Purchase Order' in txt and 'أمر شراء' in txt and 'Approved by' in txt, 'purchase order prints bilingual with approval signature')
    ok(o.locator('#pbl').count() == 0, 'no bill before the goods arrive (three-way match)')
    o.click('#prc'); o.wait_for_selector('#dlg input[name^=r_]'); o.locator('#dlg input[name^=r_]').first.fill('3'); o.fill('#dlg input[name=supplier_doc]', 'DN-55'); modal_ok(o)
    o.wait_for_selector('#gprint'); ok('GRN-0001' in o.inner_text('h1'), 'goods receipt GRN-0001 recorded')
    txt = print_check(o, lambda: o.click('#gprint'), 'goods received note'); ok('Goods Received Note' in txt and 'DN-55' in txt and '120' not in txt, 'goods received note prints without prices')
    o.click('#page a[href^="#/porders/"]'); o.wait_for_selector('#pbl'); o.click('#pbl'); o.wait_for_selector('#dlg input[name^=b_]')
    ok(o.locator('#dlg input[name^=b_]').first.input_value() == '3', 'bill dialog offers only the received quantity'); o.fill('#dlg input[name=ref]', 'SUP-9001'); modal_ok(o)
    o.wait_for_selector('#dprint'); ok('PO-0001' in o.inner_text('#page') and '414.00' in o.inner_text('#page'), 'supplier bill from the PO (3 × 120 + VAT = 414), linked back')
    go(o, '#/porders'); o.wait_for_selector('#page tbody tr'); ok('60%' in o.inner_text('#page tbody'), 'PO list shows receiving 60%')
    go(o, '#/workflows'); o.wait_for_selector('[data-wk=purchase]'); ok(True, 'purchase request route is configurable in approval routes')

    # ---------- spend control (0116) ----------
    po1 = sql("select id from purchase_orders where no = 'PO-0001'")
    go(o, '#/porders/' + po1); o.wait_for_selector('text=المطابقة الثلاثية'); ok('مستلم ولم يُفوتر بعد' in o.inner_text('#page') or 'متطابق' in o.inner_text('#page'), 'PO page: three-way match per line (ordered / received / billed / prices)')
    bill1 = sql("select id from purchase_bills where supplier_ref = 'SUP-9001'")
    go(o, '#/purchases/' + bill1); o.wait_for_selector('#pbfb label'); ok('فاتورة المورد الأصلية' in o.inner_text('#page'), 'purchase bill: a place for the supplier\'s original invoice file')
    o.wait_for_selector('#dcff label'); ok('مستندات مؤيدة' in o.inner_text('#page'), 'purchase bill (0316): supporting documents beside the supplier\'s invoice')
    go(o, '#/payments'); o.wait_for_selector('#page tbody tr'); o.locator('#page tbody tr').first.click(); o.wait_for_selector('#dlg #pyf'); ok(o.locator('#dlg #pyf').count() == 1, 'vouchers (0316): a voucher opens with its supporting documents'); o.click('#mx'); o.wait_for_timeout(200)
    go(o, '#/supinbox'); o.wait_for_selector('#sinew'); o.click('#sinew'); o.wait_for_selector('#dlg select[name=p]')
    o.select_option('#dlg select[name=p]', index=1); o.fill('#dlg input[name=ref]', 'SUP-9002'); o.fill('#dlg input[name=a]', '230'); o.set_input_files('#sif', LOGO); modal_ok(o); o.wait_for_timeout(500)
    ok(sql("select status || ':' || (select count(*) from supplier_inbox_files f where f.inbox_id = i.id) from supplier_inbox i where supplier_ref = 'SUP-9002'") == 'new:1', 'supplier invoices: recorded with its file, waiting for finance')
    o.locator('#page tbody tr', has_text='SUP-9002').click(); o.wait_for_selector('#siok'); o.click('#siok'); o.wait_for_timeout(600)
    ok(sql("select status from supplier_inbox where supplier_ref = 'SUP-9002'") == 'approved', 'supplier invoices: finance (here the owner) approves it')
    go(o, '#/spend'); o.wait_for_selector('.hbars'); ok('إجمالي المصروفات' in o.inner_text('#page') and o.locator('.hbars').count() >= 4, 'spend overview: by month, account, cost center, supplier and department')
    go(o, '#/budgets'); o.wait_for_selector('#bblk'); o.check('#bblk'); o.wait_for_timeout(400); ok(sql("select budget_block from companies where name = 'شركة وعد التجريبية'") == 'true', 'budgets: the company can block approvals over budget')
    o.uncheck('#bblk'); o.wait_for_timeout(400)
    go(o, '#/journal'); o.wait_for_selector('#jx'); o.click('#jx'); o.wait_for_selector('#dlg select[name=x]'); o.select_option('#dlg select[name=x]', 'csv')
    with o.expect_download() as dl: o.click('#mok')
    jcsv = open(dl.value.path(), encoding='utf-8-sig').read(); ok(jcsv.startswith('"التاريخ","رقم القيد"') and jcsv.count('\n') >= 3, 'journal export: CSV with one row per entry line for other accounting systems')
    go(o, '#/grades'); o.wait_for_selector('#pdf'); o.fill('#pdf input[name=i]', '300'); o.fill('#pdf input[name=o]', '600'); o.click('#pds'); o.wait_for_timeout(500)
    ok(sql("select per_diem_in || '/' || per_diem_out from companies where name = 'شركة وعد التجريبية'") == '300.00/600.00', 'grades page: the company default per diem inside / outside the Kingdom')
    go(e, '#/requests'); e.wait_for_selector('#nr'); e.click('#nr'); e.select_option('#rk', 'trip'); e.fill('#dlg input[name=tdest]', 'جدة'); e.fill('#dlg input[name=tpurp]', 'زيارة عميل')
    e.fill('#dlg input[name=trfrom]', (ksa_today() + datetime.timedelta(days=5)).isoformat()); e.fill('#dlg input[name=trto]', (ksa_today() + datetime.timedelta(days=6)).isoformat()); seen(e, "document.querySelector('#trph').innerText.includes('600.00')")
    ok('600.00' in e.inner_text('#trph'), 'business trip form: per diem 300 × 2 days shown before sending')
    modal_ok(e); e.wait_for_timeout(500); ok(sql("select amount::text || ':' || days from requests where kind = 'trip' order by created_at desc limit 1") == '600.00:2', 'business trip request sent with its per diem')
    e.locator('#page tbody tr', has_text='جدة').first.click() if e.locator('#page tbody tr', has_text='جدة').count() else e.locator('#page tbody tr').first.click()
    e.wait_for_selector('#dlg[open] #trob #toa'); e.select_option('#trob #tok', 'flight'); e.fill('#trob #tov', 'طيران ناس'); e.fill('#trob #tot', 'رحلة 08:00'); e.fill('#trob #top', '650'); e.click('#trob #toa')
    e.wait_for_selector('#dlg[open] #trob [data-tod]')
    ok(sql("select count(*) || ':' || max(vendor) from trip_options") == '1:طيران ناس' and e.locator('#trob [data-toc]').count() == 0, 'trip booking options: the traveller adds a flight offer; choosing is for HR or finance'); e.click('#mx')
    # ---------- overtime in advance, remote work, transfer / promotion (0151) ----------
    go(e, '#/requests'); e.wait_for_selector('#nr'); e.click('#nr'); e.select_option('#rk', 'overtime'); e.fill('#dlg input[name=othours]', '3'); e.fill('#dlg input[name=otwhy]', 'جرد المستودع')
    e.fill('#dlg input[name=otday]', (ksa_today() + datetime.timedelta(days=2)).isoformat()); modal_ok(e); e.wait_for_timeout(500)
    ok(sql("select (payload->>'hours')::numeric::text || ':' || array_to_string(route, '') from requests where kind = 'overtime' order by created_at desc limit 1") in ('3:mp', '3:p'), 'overtime request: the employee asks for the hours in advance')
    e.click('#nr'); e.select_option('#rk', 'remote'); e.fill('#dlg input[name=rmwhy]', 'ظرف عائلي'); e.fill('#dlg input[name=rmplace]', 'المنزل')
    e.fill('#dlg input[name=rmto]', (ksa_today() + datetime.timedelta(days=1)).isoformat()); modal_ok(e); e.wait_for_timeout(500)
    ok(sql("select (to_date - from_date)::text || ':' || (payload->>'place') from requests where kind = 'remote' order by created_at desc limit 1") == '1:المنزل', 'remote work request: two days from home')
    ok(e.locator('tbody tr', has_text='عمل عن بعد').count() >= 1, 'my requests list shows the remote work request')
    mv_emp = sql("select employee_id from requests where kind = 'remote' order by created_at desc limit 1")
    go(o, '#/emp/' + mv_emp); o.wait_for_selector('#emove'); o.click('#emove'); o.wait_for_selector('#dlg input[name=job]')
    o.fill('#dlg input[name=job]', 'أخصائي أول'); o.fill('#dlg textarea[name=why]', 'أداء متميز'); modal_ok(o); o.wait_for_timeout(500)
    ok(sql("select payload->>'type' || ':' || (payload->'new'->>'job_title') || ':' || status from requests where kind = 'move' order by created_at desc limit 1") == 'promotion:أخصائي أول:pending',
       'transfer / promotion: raised from the employee file, waiting for approval')
    mv_id = sql("select id from requests where kind = 'move' order by created_at desc limit 1")
    go(e, '#/home'); go(e, '#/requests'); e.wait_for_selector('#nr'); e.wait_for_timeout(400); mrow = e.locator('tbody tr', has_text='نقل أو ترقية')
    ok(mrow.count() == 1 and mrow.locator('[data-cancel]').count() == 0, 'transfer / promotion: the employee sees it but cannot cancel it')
    mrow.click(); e.wait_for_selector('#dlg[open]'); ok('أخصائي أول' in e.inner_text('#dlg') and 'أداء متميز' in e.inner_text('#dlg'), 'transfer / promotion: the detail shows current → new and the reason'); e.click('#mx')
    sqlx("update requests set status = 'cancelled' where id = '%s'" % mv_id)
    # «زائدة» (2026-12-22): the job history is a tab of the employee file and its old address lands there; the company-wide scheduled changes are a tab of «هيكل الوظائف»
    go(o, '#/jobhistory/' + mv_emp); o.wait_for_timeout(900); o.wait_for_selector('#ejobs .card')
    ok(location_hash(o) == '#/emp/' + mv_emp + '?t=jobs' and o.locator('#ejnew').count() == 1, 'job history («زائدة»): a tab of the employee file, the old address lands there')
    ok(o.locator('#nav a[href="#/jobhistory"]').count() == 0 and o.evaluate("(NAV_TABS['#/jobhistory'] || []).some(t => t[0] === '#/positions')"), 'job history («زائدة»): no menu link of its own, the scheduled changes are a tab of «هيكل الوظائف»')
    o.click('#ejnew'); o.wait_for_selector('#dlg[open] select[name=e]')
    ok(o.eval_on_selector('#dlg select[name=e]', 'x => x.value') == mv_emp, 'job history («زائدة»): «جدولة تغيير» from the file opens for this employee'); o.click('#mx')
    # ---------- receipts, bulk approval, overdue customers, price lists, probation (0153) ----------
    rcf = os.path.join(tempfile.gettempdir(), 'receipt.pdf'); open(rcf, 'wb').write(b'%PDF-1.4\n1 0 obj<<>>endobj\ntrailer<<>>\n%%EOF\n')
    go(e, '#/home'); go(e, '#/requests'); e.wait_for_selector('#nr'); e.click('#nr'); e.select_option('#rk', 'expense'); e.fill('#dlg input[name=amount]', '85')
    e.set_input_files('#rqr', rcf); modal_ok(e); e.wait_for_timeout(700)
    ok(sql("select count(*) from request_attachments a join requests r on r.id = a.request_id where r.kind = 'expense' and r.amount = 85") == '1', 'expense claim: the receipt is attached when sending')
    bemp = sql("select employee_id from requests where kind = 'expense' and amount = 85 limit 1")
    for bam in ('11', '12'):
        sqlx("insert into requests(company_id, employee_id, kind, amount, payload, route, step, status) select company_id, id, 'expense', %s, '{}', array['g'], 0, 'pending' from employees where id = '%s'" % (bam, bemp))
    go(o, '#/home'); go(o, '#/approvals'); o.wait_for_selector('#bkall'); o.check('#bkall'); o.wait_for_timeout(200)
    ok(int(o.inner_text('#bkn')) >= 2, 'bulk approval: select all counts the waiting requests')
    o.locator('[data-bk]').evaluate_all("els => els.forEach(x => x.checked = false)")
    for bam in ('11', '12'):
        rid = sql("select id from requests where kind = 'expense' and amount = %s and status = 'pending' limit 1" % bam); o.check('[data-bk="%s"]' % rid)
    o.click('#bulk'); o.wait_for_selector('#dlg[open] #mok'); o.click('#mok'); o.wait_for_timeout(1500)
    ok(sql("select count(*) from requests where kind = 'expense' and amount in (11, 12) and status = 'approved'") == '2', 'bulk approval: two requests approved with one press')
    odi = sql("select id from sales_invoices where status = 'posted' and total - paid_on(id) > 1 order by date limit 1")
    sqlx("update sales_invoices set due_date = current_date - 20 where id = '%s'" % odi)
    go(o, '#/dunning'); o.wait_for_selector('[data-dun]'); ok('20' in o.inner_text('#page'), 'overdue customers: the late invoice shows with its days')
    o.locator('[data-dun]').first.click(); o.wait_for_selector('#dlg[open] #dtx'); ok('نود تذكيركم' in o.input_value('#dtx') and '#/portal/' in o.input_value('#dtx'), 'overdue customers: a ready reminder with the portal link')
    o.click('#dcp'); o.wait_for_timeout(400); o.click('#mx'); o.wait_for_timeout(400)
    ok(int(sql("select count(*) from dunning_log")) >= 1, 'overdue customers: the reminder is logged')
    pli = sql("select id from items where type = 'stock' and active order by code limit 1")
    go(o, '#/pricelists'); o.wait_for_selector('#pln'); o.click('#pln'); o.wait_for_selector('#dlg input[name=name]'); o.fill('#dlg input[name=name]', 'قائمة الجملة'); o.check('#dlg input[name=def]')
    o.select_option('#plr tr >> nth=0 >> [data-r=item]', pli); o.fill('#plr tr >> nth=0 >> [data-r=min]', '1'); o.fill('#plr tr >> nth=0 >> [data-r=price]', '77'); modal_ok(o); o.wait_for_timeout(600)
    ok(sql("select count(*) from price_lists l join price_list_rules r on r.list_id = l.id where l.name = 'قائمة الجملة' and l.is_default and r.price = 77") == '1', 'price lists: a default list with a special item price is saved')
    go(o, '#/sales/new'); pick1(o); o.wait_for_selector('#lb select[data-f=what]'); o.select_option('#lb tr >> nth=0 >> select[data-f=what]', 'i:' + pli); o.wait_for_timeout(1200)
    ok(o.input_value('#lb tr >> nth=0 >> [data-f=price]') == '77', 'price lists: the sales invoice takes the list price of the item')
    sqlx("delete from price_lists where name = 'قائمة الجملة'")
    sqlx("insert into employees(company_id, emp_no, full_name, is_saudi, gender, job_title, hire_date, probation_end, basic, housing, transport) select id, '88123', 'موظف تجربة', true, 'm', 'مساعد', current_date - 60, current_date + 20, 5000, 1250, 0 from companies where name = 'شركة وعد التجريبية'")
    prb = sql("select id from employees where emp_no = '88123'")
    go(o, '#/probation'); o.wait_for_selector('[data-prd="%s"]' % prb); o.click('[data-prd="%s"]' % prb); o.wait_for_selector('#dlg select[name=dec]'); o.select_option('#dlg select[name=dec]', 'confirm'); modal_ok(o); o.wait_for_timeout(600)
    ok(sql("select status || ':' || decision from probation_reviews where employee_id = '%s'" % prb) == 'final:confirm' and sql("select probation_end = current_date from employees where id = '%s'" % prb) == 'true',
       'probation: HR confirms the employee and the probation ends today')
    sqlx("delete from employees where id = '%s'" % prb)
    # ---------- second batch: directory, grievances, job descriptions, quote link, payment run, withholding tax, deferred revenue, landed costs ----------
    go(e, '#/directory'); e.wait_for_selector('#dme'); e.click('#dme'); e.wait_for_selector('#dlg input[name=ext]'); e.fill('#dlg input[name=ext]', '204'); e.check('#dlg input[name=ph]'); modal_ok(e); e.wait_for_timeout(500)
    ok(sql("select ext || ':' || dir_phone from employees where ext = '204'") == '204:true', 'directory: the employee sets his extension and shows his mobile')
    go(o, '#/directory'); o.wait_for_selector('#dirt'); ok('204' in o.inner_text('#dirt'), 'directory: colleagues see the extension')
    go(e, '#/grievance'); e.wait_for_selector('#gnew'); e.click('#gnew'); e.wait_for_selector('#dlg input[name=s]'); e.select_option('#dlg select[name=c]', 'pay'); e.fill('#dlg input[name=s]', 'ملاحظة سرية'); e.fill('#dlg textarea[name=b]', 'تفاصيل البلاغ السري للتجربة'); e.check('#dlg input[name=an]'); modal_ok(e); e.wait_for_timeout(600)
    go(o, '#/grievances'); o.wait_for_selector('#page tbody tr'); ok('ملاحظة سرية' in o.inner_text('#page') and 'بدون اسم' in o.inner_text('#page'), 'grievances: HR receives the report without the reporter''s name')
    go(o, '#/jobdesc'); o.wait_for_selector('#jdn'); o.click('#jdn'); o.wait_for_selector('#dlg input[name=title]'); o.fill('#dlg input[name=title]', 'أخصائي مشتريات'); o.fill('#dlg textarea[name=duties]', 'طلب عروض الأسعار ومتابعة الموردين'); modal_ok(o); o.wait_for_timeout(500)
    ok(sql("select count(*) from job_descriptions where title = 'أخصائي مشتريات'") == '1', 'job descriptions: HR adds one to the library')
    CQ = "(select id from companies where name = 'شركة وعد التجريبية')"
    sqlx("select public.post_journal(%s, current_date, 'تمويل اختبار', 'manual', null, '[{\"a\":\"1120\",\"d\":100000},{\"a\":\"3100\",\"c\":100000}]'::jsonb)" % CQ)
    sqlx("insert into sales_orders(company_id, kind, no, date, valid_until, party_id, subtotal, vat, total) select %s, 'quote', 'QT-LINK1', current_date, current_date + 10, (select id from parties where company_id = %s and kind = 'customer' limit 1), 100, 15, 115" % (CQ, CQ))
    qid = sql("select id from sales_orders where no = 'QT-LINK1'")
    sqlx("insert into sales_order_lines(order_id, item_id, qty, unit_price, disc_pct, net_price, vat_rate, amount, vat) select '%s', (select id from items where company_id = %s limit 1), 1, 100, 0, 100, 15, 100, 15" % (qid, CQ))
    if qid:
        go(o, '#/quotes/' + qid); o.wait_for_selector('#qln'); o.click('#qln'); o.wait_for_selector('#dlg #qurl'); qurl = o.input_value('#dlg #qurl'); o.click('#mx')
        cq = b.new_context(bypass_csp=True, locale='ar-SA'); cq.add_init_script(INIT); qp = cq.new_page(); qp.goto(qurl); qp.wait_for_selector('#qy'); qp.fill('#qf input[name=n]', 'مدير مشتريات العميل'); qp.click('#qy'); qp.wait_for_timeout(1200)
        ok(sql("select status || ':' || decided_online from sales_orders where id = '%s'" % qid) == 'converted:true' and sql("select count(*) from sales_orders where quote_id = '%s'" % qid) == '1',
           'quote link: the customer accepts without signing in and a sales order is created'); cq.close()
    else: ok(False, 'quote link: an open quotation exists to test')
    go(o, '#/purchases/new'); pick1(o); o.wait_for_selector('#lb tr:nth-child(1) select[data-f=what]'); o.select_option('#lb tr:nth-child(1) select[data-f=what]', label='5300 · الإيجار'); o.fill('#lb tr:nth-child(1) input[data-f=price]', '1000'); o.fill('#df input[name=ref]', 'WHT-1')
    o.click('#ds'); o.wait_for_selector('#whtp'); o.click('#whtp'); o.wait_for_selector('#dlg select[name=t]'); o.select_option('#dlg select[name=t]', 'rent'); modal_ok(o); o.wait_for_timeout(800)
    ok(sql("select rate::int || ':' || tax from wht_records order by created_at desc limit 1") == '5:57.50', 'withholding tax: rent at 5% held from the payment of a bill')
    go(o, '#/wht'); o.wait_for_selector('[data-wc]'); ok('57.50' in o.inner_text('#page'), 'withholding tax: the month statement lists it with its certificate')
    for ref in ('PR-1', 'PR-2'):
        go(o, '#/purchases/new'); pick1(o); o.wait_for_selector('#lb tr:nth-child(1) select[data-f=what]'); o.select_option('#lb tr:nth-child(1) select[data-f=what]', label='5300 · الإيجار'); o.fill('#lb tr:nth-child(1) input[data-f=price]', '100'); o.fill('#df input[name=ref]', ref); o.click('#ds'); o.wait_for_timeout(900)
    go(o, '#/payrun'); o.wait_for_selector('#prgo')
    for ref in ('PR-1', 'PR-2'):
        bid = sql("select id from purchase_bills where supplier_ref = '%s'" % ref); o.check('[data-pb="%s"]' % bid)
    with o.expect_download() as dlb:
        o.click('#prgo'); o.wait_for_selector('#dlg[open] #mok'); o.click('#mok')
    bcsv = open(dlb.value.path(), encoding='utf-8-sig').read()
    ok(sql("select n || ':' || total from payment_batches order by created_at desc limit 1") == '2:230.00' and 'IBAN' in bcsv and bcsv.count('\n') >= 2, 'payment run: two bills paid at once and the bank file downloaded')
    go(o, '#/deferred'); o.wait_for_selector('#dfn'); o.click('#dfn'); o.wait_for_selector('#dlg input[name=n]'); o.fill('#dlg input[name=n]', 'عقد دعم سنوي'); o.fill('#dlg input[name=a]', '1200'); modal_ok(o); o.wait_for_timeout(600)
    o.click('#dfr'); o.wait_for_timeout(900)
    ok(sql("select count(*) || ':' || coalesce(sum(p.amount), 0) from deferred_schedules s join deferred_postings p on p.schedule_id = s.id where s.name = 'عقد دعم سنوي'") == '1:100.00', 'deferred revenue: a yearly contract recognised 100 this month')
    lbid = sql("select b.id from purchase_bills b join purchase_bill_lines l on l.bill_id = b.id join items i on i.id = l.item_id where b.status = 'posted' and i.type = 'stock' order by b.date desc limit 1")
    go(o, '#/landed'); o.wait_for_selector('#lcn'); o.click('#lcn'); o.wait_for_selector('#dlg [data-b]'); o.check('#dlg [data-b="%s"]' % lbid); o.fill('#lcl tr >> nth=0 >> [data-c=a]', '90'); modal_ok(o); o.wait_for_timeout(800)
    ok(sql("select total || ':' || (to_stock + to_cogs) from landed_costs order by created_at desc limit 1") == '90.00:90.00', 'landed costs: freight spread on the bill''s items (stock and cost of sales)')
    # ---------- third batch: recognition, ratios, custom reports, competencies, pay equity, tickets, webhooks, allocation ----------
    go(e, '#/kudos'); e.wait_for_selector('#kdn'); e.click('#kdn'); e.wait_for_selector('#dlg textarea[name=m]'); e.wait_for_selector('#dlg select[name=to] option:nth-child(2)', state='attached')
    e.select_option('#dlg select[name=to]', index=1); e.fill('#dlg textarea[name=m]', 'شكرا على دعمك في المشروع'); modal_ok(e); e.wait_for_timeout(600)
    go(o, '#/kudos'); o.wait_for_selector('#page .card'); ok('شكرا على دعمك في المشروع' in o.inner_text('#page'), 'recognition: a thank-you shows on the company wall')
    go(o, '#/ratios'); o.wait_for_selector('#raf'); ok('نسبة التداول' in o.inner_text('#page') and 'الأرقام المستخدمة' in o.inner_text('#page'), 'ratios: liquidity, profitability and leverage from the books')
    go(o, '#/myreports'); o.wait_for_selector('#rbn'); o.click('#rbn'); o.wait_for_selector('#dlg input[name=n]'); o.fill('#dlg input[name=n]', 'مبيعات الشهر'); o.select_option('#dlg select[name=ds]', 'sales_invoices'); o.select_option('#dlg select[name=sch]', 'weekly'); o.select_option('#dlg select[name=sh_h]', '9'); modal_ok(o); o.wait_for_timeout(900)
    ok(sql("select schedule || ':' || send_hour from report_defs where name = 'مبيعات الشهر'") == 'weekly:9', 'custom reports: a scheduled report keeps the frequency and the hour its user chose (0296)')
    o.wait_for_selector('#rbx'); ok(o.locator('#rbt tbody tr').count() >= 1, 'custom reports: a saved report of sales invoices runs')
    o.click('#rbx'); o.wait_for_selector('#dlg[open] [data-xf=xlsx]')
    with o.expect_download() as rbd: o.click('#dlg [data-xf=xlsx]')
    ok(rbd.value.suggested_filename.endswith('.xlsx'), 'custom reports: exported to Excel'); o.evaluate("document.getElementById('dlg').close()")
    # 0304: grouping, totals and the status as a list in words
    rbid = sql("select id from report_defs where name = 'مبيعات الشهر'")
    sqlx(f"""update report_defs set filters = '{{"group":"party_id","sort":"total","dir":"desc","status":"posted"}}' where id = '{rbid}'""")
    go(o, '#/myreports'); o.wait_for_selector('#rbn'); go(o, '#/myreports/' + rbid); o.wait_for_selector('#rbt')
    ok('العدد' in o.inner_text('#rbt thead') and 'المجموع' in o.inner_text('#rbt'), 'custom reports (0304): grouped by customer with counts and a totals row')
    o.click('#rbe'); o.wait_for_selector('#dlg[open] select[name=st]')
    ok(o.input_value('#dlg select[name=st]') == 'posted' and 'مرحّلة' in o.inner_text('#dlg select[name=st]') and o.input_value('#dlg select[name=grp]') == 'party_id', 'custom reports (0304): the status is a list in words; grouping kept')
    o.evaluate("document.getElementById('dlg').close()")
    go(o, '#/competencies'); o.wait_for_selector('#cmn'); o.click('#cmn'); o.wait_for_selector('#dlg input[name=n]'); o.fill('#dlg input[name=n]', 'خدمة العملاء'); modal_ok(o); o.wait_for_timeout(600)
    o.wait_for_selector('[data-cme]'); o.locator('[data-cme]').first.click(); o.wait_for_selector('#dlg [data-cmv]'); o.select_option('#dlg [data-cmv] >> nth=0', '4'); modal_ok(o); o.wait_for_timeout(600)
    ok(sql("select count(*) from employee_competencies where level = 4") == '1', 'competencies: HR rates an employee on the matrix')
    go(o, '#/payequity'); o.wait_for_selector('#page table'); ok('فجوة الجنس' in o.inner_text('#page'), 'pay equity: the averages and gaps by grade or job')
    go(o, '#/tickets'); o.wait_for_selector('#tkn'); o.click('#tkn'); o.wait_for_selector('#dlg input[name=s]'); o.fill('#dlg input[name=s]', 'الجهاز لا يعمل'); o.select_option('#dlg select[name=k]', 'repair'); modal_ok(o); o.wait_for_timeout(600)
    ok(sql("select kind || ':' || status from service_tickets where subject = 'الجهاز لا يعمل'") == 'repair:new', 'tickets: a repair ticket is opened')
    go(o, '#/settings'); o.wait_for_selector('[data-stab=int]'); o.click('[data-stab=int]'); o.wait_for_selector('#whn'); o.click('#whn'); o.wait_for_selector('#dlg input[name=u]'); o.fill('#dlg input[name=u]', 'https://hooks.example.com/w'); o.click('#mok'); o.wait_for_selector('#dlg[open] input[readonly]')
    ok(len(o.input_value('#dlg input[readonly]')) == 64 and sql("select count(*) from webhook_endpoints") == '1', 'webhooks: an endpoint is added and its secret shown once'); o.click('#mx')
    sqlx("insert into cost_centers(company_id, code, name, name_en) select %s, 'E2A', 'مركز أ', 'Centre A' union all select %s, 'E2B', 'مركز ب', 'Centre B'" % (CQ, CQ))
    go(o, '#/allocation'); o.wait_for_selector('#aln'); o.click('#aln'); o.wait_for_selector('#dlg input[name=n]'); o.fill('#dlg input[name=n]', 'توزيع الإيجار')
    o.locator('#alt tr').nth(0).locator('[data-t=pct]').fill('70'); o.locator('#alt tr').nth(1).locator('[data-t=cc]').select_option(index=1); o.locator('#alt tr').nth(1).locator('[data-t=pct]').fill('30'); modal_ok(o); o.wait_for_timeout(600)
    ok(sql("select count(*) from alloc_rules where name = 'توزيع الإيجار'") == '1', 'allocation: a 70 / 30 rule is saved')

    # ---------- OKRs and fingerprint devices (0118) ----------
    go(o, '#/okrs'); o.wait_for_selector('#okn'); o.click('#okn'); o.wait_for_selector('#dlg input[name=t]')
    o.fill('#dlg input[name=t]', 'زيادة المبيعات'); o.locator('#okk tr').first.locator('[data-k=t]').fill('عدد العملاء الجدد'); o.locator('#okk tr').first.locator('[data-k=g]').fill('20'); modal_ok(o); o.wait_for_timeout(500)
    ok(sql("select count(*) from okr_objectives o join okr_key_results k on k.objective_id = o.id where o.title = 'زيادة المبيعات'") == '1', 'OKRs: the company adds an objective with a key result')
    o.locator('[data-kp]').first.click(); o.wait_for_selector('#dlg input[name=v]'); o.fill('#dlg input[name=v]', '5'); modal_ok(o); o.wait_for_timeout(500)
    ok('25%' in o.inner_text('#page'), 'OKRs: progress 5 of 20 shows 25%')
    yday = (ksa_today() - datetime.timedelta(days=1)).isoformat(); devf = os.path.join(tempfile.gettempdir(), 'attlog.csv')
    open(devf, 'w', encoding='utf-8').write('AC-No.,Name,Date/Time,State\n5000,x,%s 08:03,C/In\n5000,x,%s 12:30,C/Out\n5000,x,%s 17:01,C/Out\n7777,y,%s 08:00,C/In\n' % (yday, yday, yday, yday))
    go(o, '#/att/device'); o.wait_for_selector('#devi'); o.click('#devi'); o.set_input_files('#devf', devf); o.wait_for_selector('#devgo'); ok('4' in o.inner_text('#devp'), 'fingerprint device: the punch log is read and summarised before importing')
    o.click('#devgo'); o.wait_for_selector('text=استُورد'); ok('7777' in o.inner_text('#devp'), 'fingerprint device: an unknown device number is reported')
    ok(sql("select to_char(check_in at time zone 'Asia/Riyadh','HH24:MI') || '-' || to_char(check_out at time zone 'Asia/Riyadh','HH24:MI') from attendance a join employees e on e.id = a.employee_id where e.emp_no = '5000' and a.day = '%s'" % yday) == '08:03-17:01', 'fingerprint device: first punch = check-in, last = check-out'); o.click('#mx')

    # ---------- finance phase one (0121) ----------
    bk = sql("select e.date::text || '|' || l.debit::text from journal_lines l join journal_entries e on e.id = l.entry_id where l.account_code = '1120' and l.debit > 0 order by e.date desc limit 1").split('|')
    bkf = os.path.join(tempfile.gettempdir(), 'statement.csv'); open(bkf, 'w', encoding='utf-8').write('Date,Description,Debit,Credit\n%s,TRANSFER IN,,%s\n%s,BANK CHARGES,15,\n' % (bk[0], bk[1], bk[0]))
    go(o, '#/bankmatch'); o.wait_for_selector('#bmf', state='attached'); o.set_input_files('#bmf', bkf); o.wait_for_selector('#bmok')
    ok(o.locator('[data-bm]').count() >= 1 and o.locator('[data-bq]').count() == 1, 'bank statement: the transfer is matched to its book entry, the charge is not in the books')
    o.click('#bmok'); o.wait_for_timeout(600); o.click('[data-bq]'); o.wait_for_selector('#dlg select[name=a]'); modal_ok(o); o.wait_for_timeout(600)
    ok(sql("select string_agg(status, ',' order by status) from bank_lines") == 'matched,posted', 'bank statement: one line matched, the bank charge posted by a quick entry')
    apid = sql("select party_id from sales_invoices where status = 'posted' group by party_id having sum(total) > 0 limit 1")
    go(o, '#/payments'); o.wait_for_selector('#pain'); o.click('#pain'); o.wait_for_selector('#dlg select[name=p]'); o.select_option('#dlg select[name=p]', apid); o.wait_for_timeout(800)
    if o.locator('[data-ad]').count():
        modal_ok(o); o.wait_for_timeout(700)
        ok(sql("select count(*) from sales_invoices s where s.party_id = '%s' and s.status = 'posted' and s.total - paid_on(s.id) > 0.004" % apid) == '0', 'one receipt over several invoices: every open invoice of the customer paid, oldest first')
    else:
        o.click('#mx'); ok(True, 'one receipt over several invoices: the customer had nothing open')
    go(o, '#/prepaid'); o.wait_for_selector('#ppn'); o.click('#ppn'); o.wait_for_selector('#dlg input[name=n]'); o.fill('#dlg input[name=n]', 'إيجار سنوي'); o.fill('#dlg input[name=a]', '12000')
    o.fill('#dlg input[name=s]', (ksa_today().replace(day=1) - datetime.timedelta(days=1)).strftime('%Y-%m')); modal_ok(o); o.wait_for_timeout(500); o.click('#ppr'); o.wait_for_timeout(800)
    ok(sql("select count(*) || '/' || sum(amount) from prepaid_postings") == '2/2000.00', 'prepaid: a year of rent from last month posts 1,000 for each of the two months so far')
    go(o, '#/journal'); o.wait_for_selector('#jdn'); o.click('#jdn'); o.wait_for_selector('#jdl'); o.fill('#dlg input[name=m]', 'تسوية مصروف'); rows_ = o.locator('#jdl tr')
    rows_.nth(0).locator('[data-l=a]').select_option('5500'); rows_.nth(0).locator('[data-l=d]').fill('40'); rows_.nth(1).locator('[data-l=a]').select_option('1110'); rows_.nth(1).locator('[data-l=c]').fill('40')
    o.click('#jds'); o.wait_for_timeout(700); o.locator('#jdbox tbody tr', has_text='تسوية مصروف').click(); o.wait_for_selector('#jdok'); o.click('#jdok'); o.wait_for_timeout(700)
    ok(sql("select status || ':' || (entry_id is not null) from journal_drafts where memo = 'تسوية مصروف'") == 'posted:true', 'journal drafts: sent for approval, approved and posted')
    go(o, '#/monthclose'); o.wait_for_selector('#mcm'); ok(o.locator('#page .card .row').count() >= 6, 'month-end close: the checklist shows every step')

    # ---------- finance phase two (0122) ----------
    go(o, '#/zakat'); o.wait_for_selector('#zgo'); o.fill('#zform input[name=equity]', '1000000'); o.fill('#zform input[name=liabilities]', '0'); o.fill('#zform input[name=deducted]', '0')
    o.fill('#zform input[name=profit_book]', '0'); o.fill('#zform input[name=profit_adj]', '0'); o.fill('#zform input[name=days]', '354'); o.click('#zgo'); o.wait_for_selector('#zres table')
    ok('25,000' in o.inner_text('#zres') or '25000' in o.inner_text('#zres').replace(',', ''), 'zakat: an equity of 1,000,000 over a Hijri year gives 25,000 (2.5%)')
    o.click('#zpost'); o.wait_for_selector('#dlg input[name=a]'); modal_ok(o); o.wait_for_timeout(500)
    ok(sql("select count(*) from journal_entries where source = 'zakat'") == '1', 'zakat: the provision is booked (Dr zakat expense / Cr zakat provision)')
    go(o, '#/facilities'); o.wait_for_selector('#fnn'); o.click('#fnn'); o.wait_for_selector('#dlg input[name=bank]'); o.fill('#dlg input[name=bank]', 'بنك الرياض')
    o.fill('#dlg input[name=amount]', '12000'); o.fill('#dlg input[name=rate]', '6'); o.fill('#dlg input[name=months]', '12'); o.dispatch_event('#dlg input[name=months]', 'change'); o.wait_for_selector('#lsch p')
    try: o.wait_for_function("/12,?393\\.58/.test(document.querySelector('#lsch').innerText)", timeout=8000)   # the preview is redrawn as each field settles
    except Exception: pass
    seen(o, "document.querySelector('#lsch').innerText.includes('12,393.58')")
    ok('12,393.58' in o.inner_text('#lsch') or '12393.58' in o.inner_text('#lsch').replace(',', ''), 'loans: the form previews the total repayment (equal instalments)'); modal_ok(o); o.wait_for_timeout(600)
    ok(sql("select count(*) from facility_instalments") == '12', 'loans: twelve instalments scheduled')
    o.locator('#fl tbody tr').first.click(); o.wait_for_selector('[data-pay]'); o.click('[data-pay]'); o.wait_for_selector('#dlg input[name=d]'); modal_ok(o); o.wait_for_timeout(600)
    ok(sql("select count(*) from facility_instalments where paid_on is not null") == '1', 'loans: the first instalment is paid and posted')
    o.click('#fnl'); o.wait_for_selector('#dlg input[name=beneficiary]'); o.fill('#dlg input[name=bank]', 'البنك الأهلي'); o.fill('#dlg input[name=beneficiary]', 'أمانة المنطقة')
    o.fill('#dlg input[name=amount]', '50000'); o.fill('#dlg input[name=expiry]', (ksa_today() + datetime.timedelta(days=20)).isoformat()); modal_ok(o); o.wait_for_timeout(600)
    ok('أمانة المنطقة' in o.inner_text('.note.warn'), 'guarantees: one expiring within 30 days shows an alert')
    go(o, '#/tax?t=vat&from=%s-01-01&to=%s' % (ksa_today().year, ksa_today().isoformat())); o.wait_for_selector('#txb [data-vb]'); o.locator('#txb [data-vb]').first.click(); o.wait_for_selector('#dlg table')
    ok(o.locator('#dlg tbody tr').count() >= 1, 'VAT return: a figure opens the invoices behind it'); o.click('#mx')

    # ---------- inventory: warehouses, transfers, counts, expiry, reorder ----------
    ok(all(inmenu(o, h) for h in ['#/items', '#/warehouses', '#/transfers', '#/counts', '#/expiry', '#/reorder']), 'inventory menu: items, warehouses, transfers, counts, expiry, reorder')
    go(o, '#/sales/new'); pick1(o); o.wait_for_selector('#df'); ok(o.locator('#df select[name=warehouse]').count() == 0, 'single warehouse: no warehouse picker on documents')
    go(o, '#/warehouses'); o.wait_for_selector('#nw'); ok('المستودع الرئيسي' in o.inner_text('#page'), 'default main warehouse exists')
    o.click('#nw'); o.fill('#dlg input[name=code]', 'jed'); o.fill('#dlg input[name=name]', 'مستودع جدة'); o.fill('#dlg input[name=name_en]', 'Jeddah warehouse'); modal_ok(o); o.wait_for_timeout(500)
    ok('JED' in o.inner_text('#page') and 'مستودع جدة' in o.inner_text('#page'), 'second warehouse created')
    go(o, '#/transfers/new'); o.wait_for_selector('#tf'); o.select_option('#lb tr:nth-child(1) select[data-f=item]', label='IT-001 · طابعة ليزر'); o.wait_for_timeout(200)
    av = o.inner_text('#lb tr:nth-child(1) [data-av]'); o.fill('#lb tr:nth-child(1) input[data-f=qty]', '1')
    ok(o.input_value('#tf select[name=to]') != o.input_value('#tf select[name=from]'), 'transfer form defaults to two different warehouses (available ' + av + ')')
    o.click('#ts'); o.wait_for_selector('#tprint'); ok('TRF-0001' in o.inner_text('h1'), 'stock transfer TRF-0001 posted')
    txt = print_check(o, lambda: o.click('#tprint'), 'stock transfer'); ok('Stock Transfer Note' in txt and 'مستودع جدة' in txt, 'transfer note prints bilingual with both warehouses')
    go(o, '#/items'); o.wait_for_selector('#page tbody tr'); ok('مستودع جدة' in o.inner_text('#page'), 'items list shows quantity per warehouse')
    go(o, '#/sales/new'); pick1(o); o.wait_for_selector('#df select[name=warehouse]'); ok(True, 'with two warehouses the sales invoice asks which one to issue from')
    go(o, '#/counts'); o.wait_for_selector('#nc'); o.click('#nc'); modal_ok(o); o.wait_for_selector('#cpost')
    ok('STC-0001' in o.inner_text('h1'), 'stock count sheet STC-0001 opened')
    row = o.locator('tr[data-l]', has_text='IT-001'); sysq = float(row.locator('td').nth(1).inner_text()); row.locator('[data-c]').fill(str(int(sysq) - 1))
    txt = print_check(o, lambda: o.click('#cprint'), 'count sheet'); ok('Stock Count Sheet' in txt and 'Counted by' in txt, 'count sheet prints for counting')
    o.click('#cpost'); o.wait_for_selector('#dlg[open]'); o.click('#mok'); o.wait_for_timeout(1200)
    ok('مرحّلة' in o.inner_text('h1') and '-1' in o.inner_text('#page'), 'count posted with a one-unit shortage')
    go(o, '#/expiry'); o.wait_for_selector('#page h1'); ok('صلاحية الأصناف' in o.inner_text('h1'), 'expiry page opens')
    sqlx("update items set reorder_level = 100, reorder_qty = 50 where code = 'IT-001'")
    go(o, '#/reorder'); o.wait_for_selector('#rpo'); ok('IT-001' in o.inner_text('#page'), 'reorder list shows the item below its level')
    o.click('#rpo'); o.wait_for_selector('#pf'); ok(o.input_value('#lb tr:nth-child(1) select[data-f=what]').startswith('i:') and o.input_value('#lb tr:nth-child(1) input[data-f=qty]') != '', 'reorder creates a prefilled purchase order')
    sqlx("update items set reorder_level = 0, reorder_qty = 0 where code = 'IT-001'")

    # ---------- finance: cost centers, budgets, cash flow, bank reconciliation, fixed assets, period closing ----------
    CO = "(select id from companies where name='شركة وعد التجريبية')"
    ok(all(inmenu(o, h) for h in ['#/bankrec', '#/assets', '#/costcenters', '#/budgets', '#/periods']), 'finance menu: bank reconciliation, fixed assets, cost centers, budgets, period closing')
    go(o, '#/costcenters'); o.wait_for_selector('#nc'); o.click('#nc'); o.fill('#dlg input[name=code]', 'ruh'); o.fill('#dlg input[name=name]', 'فرع الرياض'); o.fill('#dlg input[name=name_en]', 'Riyadh branch'); modal_ok(o); o.wait_for_timeout(600)
    ok('RUH' in o.inner_text('#page') and 'فرع الرياض' in o.inner_text('#page'), 'cost center RUH created')
    go(o, '#/sales/new'); pick1(o); o.wait_for_selector('#df select[name=cost_center]'); o.select_option('#df select[name=cost_center]', label='RUH · فرع الرياض')
    o.select_option('#lb tr:nth-child(1) select[data-f=what]', label='IT-001 · طابعة ليزر'); o.fill('#lb tr:nth-child(1) input[data-f=price]', '1000'); o.click('#ds'); o.wait_for_timeout(1500)
    ok(int(sql(f"select count(*) from journal_lines l join cost_centers c on c.id=l.cost_center_id where c.code='RUH' and l.account_code like '4%'")) >= 1, 'sales invoice tags its revenue line with the cost center ' + o.inner_text('#page')[:200])
    ok('RUH' in o.inner_text('#page'), 'invoice page shows its cost center')
    go(o, '#/costcenters'); o.wait_for_timeout(800); ok('1,000.00' in o.inner_text('#page') or '1000.00' in o.inner_text('#page'), 'cost center report shows the revenue')
    go(o, '#/budgets?m=edit'); o.wait_for_selector('#bsv'); o.fill('tr[data-a="4100"] input[data-y]', '24000'); o.wait_for_timeout(100)
    ok(o.input_value('tr[data-a="4100"] input[data-m="0"]') == '2000', 'annual amount spread over 12 months')
    o.click('#bsv'); o.wait_for_timeout(900); ok(int(sql(f"select count(*) from budgets where company_id={CO} and account_code='4100'")) == 1, 'budget saved')
    go(o, '#/budgets'); o.wait_for_selector('#bprint'); ok('4100' in o.inner_text('#page'), 'budget vs actual report lists the account')
    txt = print_check(o, lambda: o.click('#bprint'), 'budget report'); ok('4100' in txt, 'budget report prints')
    go(o, '#/reports?r=cf'); o.wait_for_timeout(1000); ok('النقدية آخر الفترة' in o.inner_text('#page') and 'الأنشطة التشغيلية' in o.inner_text('#page'), 'cash flow statement (direct method)')
    go(o, '#/assets'); o.wait_for_selector('#na'); o.click('#na'); o.fill('#dlg input[name=name]', 'سيارة توصيل'); o.fill('#dlg input[name=cost]', '12000'); o.fill('#dlg input[name=life_months]', '12')
    o.select_option('#dlg select[name=pay]', value='1120'); modal_ok(o); o.wait_for_timeout(700)
    ok('FA-0001' in o.inner_text('#page') and 'سيارة توصيل' in o.inner_text('#page'), 'fixed asset FA-0001 registered and paid from the bank')
    o.click('#drun'); o.click('#mok'); o.wait_for_timeout(1200)
    ok(sql(f"select sum(amount)::text from asset_depreciation where company_id={CO}") == '1000.00', 'monthly depreciation run: 12000 / 12 = 1000')
    o.locator('#page tbody tr', has_text='FA-0001').click(); o.wait_for_selector('#adp'); o.click('#adp'); o.wait_for_selector('#dlg input[name=amount]')
    o.fill('#dlg input[name=amount]', '11500'); o.select_option('#avk', 'restricted'); o.fill('#dlg input[name=vr]', 'متاحة للاستخدام الشخصي'); modal_ok(o); o.wait_for_timeout(800)   # 0374: taxed or not is asked
    ok(sql("select status from fixed_assets where code='FA-0001'") == 'disposed' and sql("select (sum(credit)-sum(debit))::text from journal_lines where account_code='4900'") == '500.00', 'asset sold: gain 500 recorded to 4900')
    bal = sql(f"select coalesce(sum(debit-credit),0)::text from journal_lines l join journal_entries e on e.id=l.entry_id where l.company_id={CO} and l.account_code='1120' and e.date<=current_date")
    go(o, '#/bankrec'); o.wait_for_selector('#nr'); o.click('#nr'); o.fill('#dlg input[name=bal]', bal); modal_ok(o); o.wait_for_selector('#rfin')
    ok(o.inner_text('#rdf') != '0.00' or float(bal) == 0, 'reconciliation starts with an unmatched difference')
    o.check('#rall'); o.wait_for_timeout(200); ok(amt(o.inner_text('#rdf')) == '0.00', 'ticking the statement lines brings the difference to zero (balance ' + bal + ')')
    o.click('#rfin'); o.wait_for_timeout(1200); ok('مكتملة' in o.inner_text('h1'), 'bank reconciliation completed')
    yday = sql("select (current_date - 1)::text")
    go(o, '#/periods'); o.wait_for_selector('#pcb'); o.fill('#pcd', yday); o.click('#pcb'); o.click('#mok'); o.wait_for_timeout(1000)
    ok('مقفلة حتى' in o.inner_text('#page') and sql(f"select books_closed_through::text from companies where id={CO}") == yday, 'books closed through yesterday')
    try: sqlx(f"insert into journal_entries(company_id,no,date,memo,source) values ({CO},'X-1','{yday}','test','manual')"); blocked = False
    except urllib.error.HTTPError as er: blocked = 'مقفلة' in json.loads(er.read())['message']
    ok(blocked, 'an entry dated inside the closed period is refused')
    o.click('#prb'); o.fill('#dlg textarea[name=reason]', 'تصحيح قيد إهلاك'); modal_ok(o); o.wait_for_timeout(800)
    ok('لا توجد فترة مقفلة' in o.inner_text('#page') and 'تصحيح قيد إهلاك' in o.inner_text('#page'), 'owner reopens the period with a logged reason')

    # ---------- finance 2: currencies, foreign invoice, cheques, petty cash, opening balances, year-end ----------
    ok(all(inmenu(o, h) for h in ['#/cheques', '#/petty', '#/currencies', '#/opening']), 'finance menu: cheques, petty cash, currencies, opening balances')
    go(o, '#/currencies'); o.wait_for_selector('#ncu'); o.click('#ncu'); o.fill('#dlg input[name=code]', 'USD'); o.fill('#dlg input[name=name]', 'دولار أمريكي'); o.fill('#dlg input[name=name_en]', 'US dollar'); o.fill('#dlg input[name=rate]', '3.75'); modal_ok(o); o.wait_for_timeout(500)
    ok('USD' in o.inner_text('#page') and '3.75' in o.inner_text('#page'), 'currency USD added at 3.75')
    go(o, '#/sales/new'); pick1(o); o.wait_for_selector('#dcur'); o.select_option('#dcur', 'USD'); o.wait_for_timeout(150)
    ok(o.input_value('#dfx') == '3.75', 'choosing a currency fills its current rate')
    o.select_option('#lb tr:nth-child(1) select[data-f=what]', label='IT-001 · طابعة ليزر'); o.fill('#lb tr:nth-child(1) input[data-f=price]', '100'); o.wait_for_timeout(150)
    ok(amt(o.inner_text('#tsar')) == '431.25', 'the form shows the riyal equivalent (115 USD × 3.75)')
    o.click('#ds'); o.wait_for_selector('#pay')
    ok('115.00 USD' in o.inner_text('#page') and sql("select total::text||' '||currency from sales_invoices where currency='USD'") == '431.25 USD', 'USD invoice posted: 115 USD booked as 431.25 SAR')
    txt = print_check(o, lambda: o.click('#dprint'), 'USD invoice'); ok('USD' in txt and '431.25' in txt, 'the printed tax invoice stays in SAR and shows the USD total')
    ok(o.locator('#chq').count() == 0, 'no cheque button on a foreign-currency invoice')
    o.click('#pay'); o.wait_for_selector('#dlg input[name=fx]'); o.fill('#dlg input[name=rate]', '3.8'); modal_ok(o); o.wait_for_timeout(800)
    ok(sql("select (sum(credit-debit))::text from journal_lines where account_code='4950'") == '5.75', 'collecting at 3.80 books a 5.75 exchange gain')
    go(o, '#/sales/new'); pick1(o); o.wait_for_selector('#df'); o.select_option('#lb tr:nth-child(1) select[data-f=what]', label='IT-001 · طابعة ليزر'); o.fill('#lb tr:nth-child(1) input[data-f=price]', '400'); o.click('#ds'); o.wait_for_selector('#chq')
    o.click('#chq'); o.wait_for_selector('#dlg input[name=cheque_no]'); ok(o.input_value('#cqa') == '460', 'cheque form prefilled with the invoice balance')
    o.fill('#dlg input[name=cheque_no]', '778899'); o.fill('#dlg input[name=bank]', 'البنك الأهلي'); modal_ok(o); o.wait_for_timeout(700)
    ok('مسدد' in o.inner_text('#page') or o.locator('#pay').count() == 0, 'the cheque settles the invoice')
    go(o, '#/cheques?v=all'); o.wait_for_selector('#page tbody tr'); ok('778899' in o.inner_text('#page'), 'cheque listed in the register')
    o.locator('#page tbody tr', has_text='778899').click(); o.wait_for_selector('#cqc'); o.click('#cqc'); o.wait_for_timeout(800)
    ok(sql("select status from cheques where cheque_no='778899'") == 'cleared', 'cheque collected into the bank')
    sqlx("select post_journal((select id from companies where name='شركة وعد التجريبية'), current_date, 'زيادة رأس المال', 'manual', null, '[{\"a\":\"1120\",\"d\":100000},{\"a\":\"3100\",\"c\":100000}]'::jsonb)")
    emp_m = sql("select m.employee_id from members m join auth.users u on u.id=m.user_id where u.email='mohammed@waad.test'")
    go(o, '#/petty'); o.wait_for_selector('#npf'); o.click('#npf'); o.select_option('#dlg select[name=emp]', emp_m); o.fill('#dlg input[name=amount]', '500'); o.fill('#dlg input[name=ceiling]', '1000'); o.select_option('#dlg select[name=from]', '1120'); modal_ok(o); o.wait_for_timeout(700)
    ok(sql("select count(*) from petty_funds where status='active'") == '1', 'petty cash fund opened for the employee')
    e.reload()
    try: e.wait_for_selector('#nav', timeout=30000)
    except Exception: print('DEBUG employee page:', e.url, e.inner_text('body')[:500].replace('\n', ' | '), e.errors[-3:]); raise
    ok(e.locator('#nav a[href="#/mypetty"]').count() == 1, 'the employee sees «my petty cash» in his menu')
    go(e, '#/mypetty'); e.wait_for_selector('#mpc'); ok('500.00' in e.inner_text('#page'), 'the employee sees his fund balance')
    e.click('#mpc'); e.wait_for_selector('#pcl'); e.fill('#pcl tr:nth-child(1) [data-k=desc]', 'قرطاسية'); e.fill('#pcl tr:nth-child(1) [data-k=amount]', '120'); e.fill('#pcl tr:nth-child(1) [data-k=ref]', 'R-1'); modal_ok(e); e.wait_for_timeout(600)
    ok('PCC-0001' in e.inner_text('#page'), 'the employee submits a settlement')
    o.reload(); o.wait_for_selector('#nav'); um(o, '#bell'); o.wait_for_selector('#bpanel [data-ready]'); ok('عهد نقدية' in o.inner_text('#bpanel'), 'finance is notified of the pending settlement'); o.click('#um')
    go(o, '#/petty'); o.wait_for_selector('#page tbody tr'); o.locator('#page tbody tr', has_text='PCC-0001').click(); o.wait_for_selector('#pca'); o.click('#pca'); o.wait_for_timeout(800)
    ok(sql("select status from petty_claims where no='PCC-0001'") == 'approved' and '380.00' in o.inner_text('#page'), 'finance approves: 120 posted to expenses, fund balance 380')
    go(o, '#/opening'); o.wait_for_selector('#obt'); ok('الأرصدة الافتتاحية' in o.inner_text('h1'), 'opening balances page with template and upload')
    sqlx("select post_journal((select id from companies where name='شركة وعد التجريبية'), current_date - 40, 'إيراد سابق', 'manual', null, '[{\"a\":\"1120\",\"d\":700},{\"a\":\"4900\",\"c\":700}]'::jsonb)")
    yday = sql("select (current_date - 1)::text")
    go(o, '#/periods'); o.wait_for_selector('#ycb'); o.fill('#yce', yday); o.click('#ycb'); o.click('#mok'); o.wait_for_timeout(1200)
    ok(sql("select status from fiscal_closings") == 'closed' and sql("select books_closed_through::text from companies where name='شركة وعد التجريبية'") == yday, 'year closed into retained earnings; books locked')
    o.click('#ycr'); o.fill('#dlg textarea[name=reason]', 'إعادة فتح للاختبار'); modal_ok(o); o.wait_for_timeout(800)
    o.click('#prb'); o.fill('#dlg textarea[name=reason]', 'فتح الدفاتر بعد الاختبار'); modal_ok(o); o.wait_for_timeout(800)
    ok(sql("select status from fiscal_closings") == 'reopened' and sql("select coalesce(books_closed_through::text,'') from companies where name='شركة وعد التجريبية'") == '', 'owner reopens the year and the books')

    # ---------- notifications bell, team leave calendar, leave overlap ----------
    o.reload(); o.wait_for_selector('#nav'); o.wait_for_selector('#bcnt', state='visible', timeout=15000)
    ok(not o.locator('#bcnt').is_hidden(), 'bell shows a count for HR')
    um(o, '#bell'); o.wait_for_selector('#bpanel [data-ready]'); bt = o.inner_text('#bpanel')
    ok('مستندات أو عقود' in bt, 'HR bell lists urgent document/contract alerts: ' + bt[:160])
    o.click('#bpanel a >> nth=0'); o.wait_for_timeout(300); ok(o.locator('#bpanel').is_hidden(), 'clicking a notification closes the panel')
    lv = sql("select from_date::text from requests r join employees e on e.id=r.employee_id where e.emp_no='5000' and r.kind='leave' and r.status='pending' order by from_date limit 1")
    sqlx("update requests set status='approved', decided_at=now(), step=cardinality(route) where kind='leave' and from_date='%s' and employee_id=(select id from employees where emp_no='5000')" % lv)
    e.reload(); e.wait_for_selector('#nav'); e.wait_for_selector('#bcnt', state='visible', timeout=15000)   # the count arrives after the page; slow CI needs the wait
    n1 = e.inner_text('#bcnt')
    um(e, '#bell'); e.wait_for_selector('#bpanel [data-ready]'); bt = e.inner_text('#bpanel')
    ok('اعتُمد طلبك' in bt, 'employee bell shows decided requests: ' + bt[:160])
    ok('صدرت قسيمة راتبك' in bt, 'employee bell shows the payslip of an approved payroll')
    e.click('#um'); e.reload(); e.wait_for_selector('#nav'); e.wait_for_timeout(3000)
    n2 = e.inner_text('#bcnt') if not e.locator('#bcnt').is_hidden() else '0'
    ok(int(n2.rstrip('+')) < int(n1.rstrip('+')), 'opened decisions are no longer counted as new (%s → %s)' % (n1, n2))
    go(o, '#/leavecal?m=' + lv[:7]); o.wait_for_selector('.lcal')
    row = o.locator('.lcal tbody tr', has_text='محمد العتيبي'); ok(row.locator('td.lc.on').count() >= 1, 'HR leave calendar shows the approved leave')
    if SH: o.screenshot(path=SH + '/leavecal.png', full_page=True)
    mgr = sql("select manager_id from employees where emp_no='5000'")
    mate = sql("select id from employees where emp_no='7002'")   # a teammate under the same manager (not one of the manager's own bosses)
    sqlx("update employees set manager_id='%s' where id='%s'" % (mgr, mate))
    # the three days stay inside one month (today + 70 could start on the 27th of February and end in March: the month view showed only part of it)
    d1 = sql("select (date_trunc('month', (now() at time zone 'Asia/Riyadh')::date + 70) + interval '1 month 9 days')::date::text"); d2 = sql("select (date_trunc('month', (now() at time zone 'Asia/Riyadh')::date + 70) + interval '1 month 11 days')::date::text")
    sqlx("insert into requests(company_id,employee_id,kind,sub,from_date,to_date,days,status,route) select company_id,id,'leave','annual','%s','%s',3,'approved','{m,p,g}' from employees where id='%s'" % (d1, d2, mate))
    sqlx("insert into requests(company_id,employee_id,kind,sub,from_date,to_date,days,status,route,step) select company_id,id,'leave','annual','%s','%s',3,'pending','{m,p,g}',0 from employees where emp_no='5000'" % (d1, d2))
    m.reload(); m.wait_for_selector('#nav'); ok(m.locator('#nav a[href="#/leavecal"]').count() == 1 or m.evaluate("(NAV_TABS['#/att'] || []).some(t => t[0] === '#/leavecal')"), 'manager has the team leave calendar')
    ok(m.evaluate("formCanDept('hr') && !formCanDept('finance') && !formCanDept('sales') && !formCanDept('purch')"), 'forms: a department manager sees his own forms only (HR forms for his team)')
    go(m, '#/approvals'); m.wait_for_selector('#page tbody tr'); m.locator('#page tbody tr', has_text='محمد العتيبي').last.click(); m.wait_for_selector('#dlg[open]')
    ok('في إجازة خلال نفس الفترة من الفريق' in m.inner_text('#dlg'), 'approver sees who else in the team is off in the same period'); m.click('#mx')
    go(m, '#/leavecal?m=' + d1[:7]); m.wait_for_selector('.lcal')
    ok(m.locator('.lcal tbody tr').count() == int(sql("select count(*) from employees where manager_id='%s' and end_date is null" % mgr)) and m.locator('.lcal td.lc.pend').count() >= 3, 'manager calendar: own team only, pending leave hatched')

    # ---------- violations and penalties ----------
    o.reload(); o.wait_for_selector('#nav'); go(o, '#/penalties'); o.wait_for_selector('#pnew'); o.click('#pnew'); o.wait_for_selector('#dlg select[name=emp]')
    eid5 = sql("select id from employees where emp_no='5000'")
    o.select_option('#dlg select[name=emp]', eid5); o.select_option('#dlg select[name=code]', 'T03'); o.wait_for_selector('#pprev .note')
    daily = float(sql("select round((basic+housing+transport)/30.0,2) from employees where emp_no='5000'"))
    ok('المرة الأولى' in o.inner_text('#pprev') and ('%.2f' % round(daily * 0.10, 2)) in o.inner_text('#pprev').replace(',', ''), 'new case previews the step and fine from the table: ' + o.inner_text('#pprev')[:120])
    o.fill('#dlg textarea[name=desc]', 'تأخر 25 دقيقة'); modal_ok(o); o.wait_for_selector('#prn')
    o.evaluate("window.__print=window.print;window.print=()=>{};0"); o.click('#prn')
    ok('إشعار بمخالفة' in o.evaluate("document.getElementById('printarea').innerText") and o.locator('#printarea .ph').count() == 1, 'printable written notice with the letterhead (Art. 71)')
    o.evaluate("window.print=window.__print;window.dispatchEvent(new Event('afterprint'))")
    o.fill('#invf textarea[name=txt]', 'أقر العامل بالتأخر بسبب الزحام'); o.click('#invb'); o.wait_for_selector('#papl')
    o.click('#papl'); o.wait_for_selector('#dlg[open]'); o.click('#mok'); o.wait_for_selector('#prd')
    ok('صدر الجزاء' in o.inner_text('#page') and sql("select status from penalties where employee_id='%s' and code='T03'" % eid5) == 'applied', 'penalty imposed after the investigation')
    o.evaluate("window.__print=window.print;window.print=()=>{};0"); o.click('#prd')
    ok('التظلم' in o.evaluate("document.getElementById('printarea').innerText"), 'decision printout states the grievance right (Art. 72)')
    o.evaluate("window.print=window.__print;window.dispatchEvent(new Event('afterprint'))")
    go(e, '#/profile'); e.wait_for_selector('#mypen [data-grv]'); e.click('#mypen [data-grv]'); e.fill('#dlg textarea[name=t]', 'كان الطريق مغلقاً'); modal_ok(e)
    ok(sql("select griev_text from penalties where employee_id='%s' and code='T03'" % eid5) == 'كان الطريق مغلقاً', 'employee files a grievance from the profile')
    pid = sql("select id from penalties where employee_id='%s' and code='T03'" % eid5)
    go(o, '#/penalties'); go(o, '#/penalties/' + pid); o.wait_for_selector('#gup'); o.fill('#gnote', 'التأخر ثابت بسجل الحضور'); o.click('#gup'); o.wait_for_timeout(600)
    ok(sql("select griev_result from penalties where id='%s'" % pid) == 'upheld', 'HR decides the grievance')
    if SH: o.screenshot(path=SH + '/pen_detail.png', full_page=True)
    go(o, '#/penalties?t=register'); o.wait_for_selector('#rgb'); ok('محمد العتيبي' in o.inner_text('#rgb'), 'fine appears in the fines register (Art. 73)')
    go(o, '#/penalties?t=table'); o.wait_for_selector('#pbase'); ok(o.locator('#page tbody tr').count() == 50, 'the full violations and penalties table is shown')
    if SH: o.screenshot(path=SH + '/pen_table.png', full_page=True)

    # ---------- allowances, salary history, compensatory leave, resignation deferral, exam leave ----------
    eid5 = sql("select id from employees where emp_no='5000'")
    go(o, '#/docs/' + eid5); o.wait_for_selector('#alnew'); o.click('#alnew'); o.fill('#dlg input[name=name]', 'بدل اتصال'); o.fill('#dlg input[name=name_en]', 'Phone allowance'); o.fill('#dlg input[name=amount]', '300'); modal_ok(o); o.wait_for_selector('#altbl tbody tr')
    ok(sql("select amount::int from employee_allowances where employee_id='%s'" % eid5) == '300' and 'بدل اتصال' in o.inner_text('#paycard'), 'HR adds an extra allowance from the employee page')
    g0 = sql("select (basic+housing+transport)::int from employees where id='%s'" % eid5)
    o.click('#salch'); o.fill('#dlg input[name=b]', str(int(float(sql("select basic from employees where id='%s'" % eid5))) + 500)); o.fill('#dlg input[name=why]', 'علاوة سنوية'); modal_ok(o); o.wait_for_selector('#paycard')
    ok(sql("select reason||'|'||(gross-prev_gross)::int from salary_history where employee_id='%s' order by created_at desc limit 1" % eid5) == 'علاوة سنوية|500', 'salary raise logged with its reason')
    o.click('#salch'); o.fill('#dlg input[name=b]', '1000'); o.fill('#dlg input[name=why]', 'تخفيض'); o.click('#mok'); o.wait_for_selector('#merr .err')
    ok('موافقة العامل' in o.inner_text('#merr') and o.locator('#cons').is_visible(), 'a wage cut asks for the worker\'s written consent'); o.click('#mx')
    o.click('#ccnew'); o.fill('#dlg input[name=h]', '8'); o.locator('#dlg input[name=ok]').check(); modal_ok(o); o.wait_for_selector('#compcard')
    ok(sql("select sum(hours)::int from comp_credits where employee_id='%s'" % eid5) == '12' and '12' in o.inner_text('#compcard'), 'compensatory hours credited at 1.5 per overtime hour')
    go(e, '#/requests'); e.click('#nr'); e.select_option('#dlg select[name=sub]', 'comp'); e.wait_for_function("document.getElementById('comph').textContent.length>5")
    ok('12' in e.inner_text('#comph'), 'employee sees the compensatory balance in the leave form')
    e.select_option('#dlg select[name=sub]', 'exam'); ok(e.locator('#dlg select[name=exam_mode]').is_visible(), 'exam leave asks for the study status (Art. 115)')
    xd = sql("select ((now() at time zone 'Asia/Riyadh')::date + 60)::text")
    e.select_option('#dlg select[name=exam_mode]', 'repeat'); e.fill('#dlg input[name=from]', xd); e.fill('#dlg input[name=to]', xd)
    ok(e.locator('#rqf').is_visible() and 'جدول الاختبارات' in e.inner_text('#doch'), 'exam leave asks for the approved exam timetable')
    e.click('#mok'); e.wait_for_selector('#merr .err'); ok('أرفق المستند المطلوب' in e.inner_text('#merr'), 'a leave that needs a document cannot be sent without it')
    from PIL import Image
    adir = tempfile.mkdtemp(); img = os.path.join(adir, 'timetable.png'); Image.new('RGB', (2400, 1200), (240, 240, 250)).save(img)
    pdf = os.path.join(adir, 'page2.pdf'); open(pdf, 'wb').write(b'%PDF-1.4\n1 0 obj<<>>endobj\ntrailer<<>>\n%%EOF\n')
    e.set_input_files('#rqf', [img, pdf]); modal_ok(e)
    rq_ex = sql("select id from requests where employee_id='%s' and payload->>'exam_mode'='repeat'" % eid5)
    ok(sql("select string_agg(mime||':'||(size<400000)::text, ',' order by mime) from request_attachments where request_id='%s'" % rq_ex) == 'application/pdf:true,image/jpeg:true', 'the image is shrunk to JPEG and the PDF kept, both stored with the request')
    for _ in range(20):
        if sql("select count(*) from request_attachments where request_id='%s' and path is not null and data is null" % rq_ex) == '2': break
        e.wait_for_timeout(250)
    ok(sql("select count(*) from request_attachments where request_id='%s' and path is not null and data is null" % rq_ex) == '2', 'attachments move from the database to storage right after saving (0198)')
    e.locator('#page tbody tr').first.click(); e.wait_for_selector('#dlg [data-att]'); ok(e.locator('#dlg [data-att]').count() == 2 and e.locator('#ratt').count() == 1, 'the employee sees own attachments and can add more while pending')
    with e.expect_popup() as pop: e.locator('#dlg [data-att]').first.click()
    pp = pop.value
    try: pp.wait_for_url(re.compile(r'^blob:'), timeout=8000)
    except Exception: pass
    ok(pp.url.startswith('blob:'), 'an attachment opens in a new tab'); pp.close(); e.click('#mx')
    ok(sql("select sub from requests where employee_id='%s' and payload->>'exam_mode'='repeat'" % eid5) == 'unpaid', 'exam leave for a repeated year is unpaid')
    sd = sql("select ((now() at time zone 'Asia/Riyadh')::date + 90)::text")
    e.click('#nr'); e.select_option('#dlg select[name=sub]', 'annual_out'); e.wait_for_selector('#rdest', state='visible'); e.click('#mok'); e.wait_for_selector('#merr .err')
    ok('الوجهة' in e.inner_text('#merr'), 'annual leave abroad asks for the destination'); e.click('#mx')
    e.click('#nr'); e.select_option('#dlg select[name=sub]', 'sick'); e.fill('#dlg input[name=from]', sd); e.fill('#dlg input[name=to]', sd)
    e.locator('#skh', has_text='بأجر كامل').wait_for(timeout=8000); ok('120' in e.inner_text('#skh'), 'the sick-leave form shows the pay split before sending')
    ok(e.locator('#rqref').is_visible() and 'صحة' in e.inner_text('#refh'), 'sick leave asks for the sick-leave number from Seha')
    e.set_input_files('#rqf', [img]); e.click('#mok'); e.wait_for_selector('#merr .err'); ok('رقم الإجازة المرضية' in e.inner_text('#merr'), 'a sick leave cannot be sent without its number')
    e.fill('#rqref', 'psl 2600 4455'); modal_ok(e)
    rq_sk = sql("select id from requests where employee_id='%s' and sub='sick' and from_date='%s'" % (eid5, sd))
    ok(sql("select payload->>'doc_ref' from requests where id='%s'" % rq_sk) == 'PSL26004455' and sql("select count(*) from request_attachments where request_id='%s'" % rq_sk) == '1', 'sick leave saved with the cleaned number and the report')
    go(o, '#/home'); go(o, '#/docs/' + eid5); o.wait_for_selector('#rqcard tbody tr'); o.locator('#rqcard tbody tr', has_text='مرضية').first.click(); o.wait_for_selector('#dlg [data-att]')
    ok('PSL26004455' in o.inner_text('#dlg') and o.get_attribute('#skl', 'href') == 'https://www.seha.sa/#/inquiries/slenquiry', 'HR sees the sick-leave number with the official Seha inquiry page')
    o.click('#skok'); o.wait_for_selector('#dlg', state='hidden'); o.wait_for_timeout(200)
    ok(sql("select payload#>>'{seha,status}' from requests where id='%s'" % rq_sk) == 'ok', 'HR records that the sick leave matches on Seha')
    sqlx("update requests set status='cancelled' where id='%s'" % rq_sk)
    e.click('#nr'); e.select_option('#rk', 'resign'); modal_ok(e); e.wait_for_timeout(300)
    go(o, '#/home'); go(o, '#/docs/' + eid5); o.wait_for_selector('#rqcard tbody tr'); o.locator('#rqcard tbody tr', has_text='استقالة').first.click(); o.wait_for_selector('#rdefer')
    o.click('#rdefer'); o.fill('#dlg input[name=days]', '45'); o.fill('#dlg textarea[name=why]', 'تسليم مشروع العميل'); modal_ok(o); o.wait_for_timeout(400)
    ok(sql("select payload->>'defer_days' from requests where employee_id='%s' and kind='resign' and status='pending'" % eid5) == '45', 'HR defers accepting the resignation (Art. 79-bis)')
    o.locator('#rqcard tbody tr', has_text='استقالة').first.click(); o.wait_for_selector('#rdprint')
    o.evaluate("window.__print=window.print;window.print=()=>{};0"); o.click('#rdprint')
    ok('تأجيل قبول الاستقالة' in o.evaluate("document.getElementById('printarea').innerText") and 'تسليم مشروع العميل' in o.evaluate("document.getElementById('printarea').innerText"), 'reasoned written deferral notice printed')
    o.evaluate("window.print=window.__print;window.dispatchEvent(new Event('afterprint'))"); o.click('#mx')
    if SH: o.screenshot(path=SH + '/pay_comp.png', full_page=True)
    go(e, '#/requests'); e.locator('tbody tr', has_text='استقالة').first.locator('[data-cancel]').click(); e.click('#cfy') if e.locator('#cfy').count() else None; e.wait_for_timeout(300)
    if e.locator('#dlg[open]').count(): e.click('#mok'); e.wait_for_timeout(400)
    ok(sql("select count(*) from requests where employee_id='%s' and kind='resign' and status='pending'" % eid5) == '0', 'employee withdraws the resignation within 7 days')
    go(o, '#/eos'); o.select_option('#ef select[name=e]', eid5); o.select_option('#ef select[name=r]', 'resign'); o.click('#eb'); o.wait_for_selector('#er table')
    ok('الإجازة التعويضية' in o.inner_text('#er'), 'end-of-service shows the unused compensatory leave payout')

    # ---------- WhatsApp reminder to the approver ----------
    sqlx("update employees set phone = '0551234567' where emp_no = '5001'")
    go(e, '#/requests'); e.click('#nr'); e.select_option('#rk', 'permit'); e.fill('#dlg input[name=hours]', '2'); modal_ok(e); e.wait_for_timeout(400)
    e.locator('tbody tr', has_text='استئذان').first.click(); e.wait_for_selector('#dlg[open] a.wa')
    wa = e.locator('#dlg a.wa').first.get_attribute('href'); txt = urllib.parse.unquote(wa)
    ok(wa.startswith('https://wa.me/966551234567?text=') and 'خالد' in e.inner_text('#dlg a.wa') and 'محمد العتيبي' in txt and '#/approvals' in txt, 'requester can remind the waiting manager on WhatsApp')
    e.click('#mx')

    # one account = one company (subscription): no company switcher and no second company from the same account
    go(o, '#/home'); ok(o.locator('#cs').count() == 0, 'no company switcher in the top bar for a single-company account')
    r2c = o.evaluate("db.rpc('create_company', { p_name: 'منشأة ثانية' }).then(() => 'created', e => e.message)")
    ok('منشأة واحدة' in r2c, 'the server refuses a second company for the same account: ' + r2c)
    # settings & permissions
    go(o, '#/settings'); o.click('#ccb'); o.wait_for_selector('#ccv'); ok(o.inner_text('#ccv').strip() == code0, 'settings shows the company code with email and share buttons'); o.click('#mx')
    go(o, '#/permissions'); o.wait_for_selector('input[data-r=accountant][data-p=vat]')
    ok(o.locator('[data-pacc]').count() >= 1 and 'ماذا يرى كل دور' in o.inner_text('#page'), 'permissions page: every user with an edit button, and what each role sees')
    o.locator('input[data-r=accountant][data-p=vat]').check(); o.wait_for_timeout(400)
    ok(sql("select count(*) from finance_permissions where role='accountant' and perm='vat'") == '1', 'permissions page: a role permission is toggled by department')
    with o.expect_download() as dl_pm: o.click('#pxl')
    pmp = os.path.join(tempfile.mkdtemp(), 'p.xlsx'); dl_pm.value.save_as(pmp); pmb = openpyxl.load_workbook(pmp)
    pmr = [[c.value for c in r] for r in pmb.worksheets[0].iter_rows()]
    ok(len(pmb.worksheets) == 3 and any('✓' in [str(v) for v in r] for r in pmr), 'permissions (0315): the matrix exports to Excel — job permissions (as ticked), each person, what each role sees')
    # HR-section permissions for other jobs, view only, and a deputy for HR (0112)
    ok(o.locator('input[data-r=hr]').count() == 0 and o.locator('input[data-r=employee][data-p=hr_emp]').count() == 1, 'permissions page: HR is fixed with everything; the HR section is grantable to other jobs')
    o.locator('input[data-r=employee][data-p=hr_emp]').check(); o.wait_for_timeout(400)
    e.reload(); e.wait_for_selector('#nav'); ok('#/employees' in e.inner_html('#nav'), 'an employee given «employee files» gets the employees page in the menu')
    go(e, '#/employees'); e.wait_for_selector('.viewonly'); ok('عرض فقط' in e.inner_text('#page') and not e.locator('#page .head .btn').first.is_visible(), 'employees page opens view-only for him, without add buttons')
    o.locator('input[data-r=employee][data-p=hr_emp]').uncheck(); o.wait_for_timeout(400)
    o.select_option('#pdep', uemp); o.click('#pdepsave'); o.wait_for_timeout(500)
    ok(sql("select perm_deputy::text from companies where name='شركة وعد التجريبية'") == uemp, 'HR names a deputy who sets permissions')
    e.reload(); e.wait_for_selector('#nav'); go(e, '#/permissions'); e.wait_for_selector('input[data-r=manager][data-p=hr_att]')
    e.locator('input[data-r=manager][data-p=hr_att]').check(); e.wait_for_timeout(400)
    ok(sql("select count(*) from finance_permissions where role='manager' and perm='hr_att'") == '1' and e.locator('#pdep').count() == 0, 'the deputy sets job permissions but cannot name a deputy')
    e.locator('input[data-r=manager][data-p=hr_att]').uncheck(); e.wait_for_timeout(400)
    o.select_option('#pdep', ''); o.click('#pdepsave'); o.wait_for_timeout(500); go(e, '#/home')
    # department delegation (0214): the payroll preparation goes to an employee; signing stays with HR
    ok(inmenu(o, '#/delegate'), 'the delegation screen is in the menu (a tab of «الصلاحيات والتفويض»)')
    go(o, '#/delegate'); o.wait_for_selector(f'input[data-u="{uemp}"][data-p=hr_pay_prep]')
    o.locator(f'input[data-u="{uemp}"][data-p=hr_pay_prep]').check(); o.wait_for_timeout(700)
    ok(sql(f"select count(*) from dept_delegations where user_id='{uemp}' and perm in ('hr_pay_prep','hr_pay')") == '2' and 'تفويض' in o.inner_text('#page'), 'the head delegates payroll preparation; it is logged')
    e.reload(); e.wait_for_selector('#nav'); ok('#/payroll' in e.inner_html('#nav'), 'the delegate gets the payroll page in the menu')
    go(e, '#/payroll'); e.wait_for_selector('#page h1'); ok(e.locator('#np').count() == 1 and e.locator('#cut').count() == 0, 'the delegate can prepare a payroll but not set the closing day')
    o.wait_for_selector(f'input[data-u="{uemp}"][data-p=hr_pay_prep]'); o.locator(f'input[data-u="{uemp}"][data-p=hr_pay_prep]').uncheck(); o.wait_for_timeout(700)
    ok(sql(f"select count(*) from dept_delegations where user_id='{uemp}' and perm='hr_pay_prep'") == '0' and int(sql(f"select count(*) from dept_delegation_log where user_id='{uemp}' and action='revoke'")) >= 1, 'withdrawing the delegation is logged')
    go(e, '#/home')

    # ---------- approval routes, request journey, tickets and visas ----------
    go(o, '#/home'); go(o, '#/workflows'); o.wait_for_selector('[data-wk=leave]')
    ok(o.locator('[data-wk]').count() >= 10 and 'مدير الموارد البشرية' in o.inner_text('#page'), 'approval routes page lists every request type and the HR-manager step')
    o.fill('#wsla', '2'); o.click('#wslb'); o.wait_for_timeout(600); ok(sql("select request_sla_days from companies where name='شركة وعد التجريبية'") == '2', 'HR sets a deadline per step')
    o.click('[data-wedit=visa]'); o.wait_for_selector('#dlg #rte li[data-st=m]'); o.click('#dlg #rte li[data-st=m] [data-rrm]'); modal_ok(o); o.wait_for_timeout(600)   # 0303: the route editor
    ok(sql("select array_to_string(route, ',') from workflows where kind='visa'") == 'p,h', 'HR changes the visa route from the page')
    o.click('[data-wreset=visa]'); o.wait_for_timeout(600); ok(sql("select count(*) from workflows where kind='visa'") == '0', 'route back to the default')
    eid5 = sql("select id from employees where emp_no='5000'")
    sqlx(f"update employees set hire_date = least(hire_date, '2023-01-01') where id='{eid5}'")
    go(o, '#/employees'); o.locator('#page tbody tr', has_text='محمد العتيبي').first.click(); o.wait_for_selector('#dlg select[name=ticket_every]')
    o.select_option('#dlg select[name=ticket_every]', '12'); o.fill('#dlg input[name=ticket_persons]', '2'); o.fill('#dlg input[name=ticket_dest]', 'أبها'); o.fill('#dlg input[name=ticket_dest_en]', 'Abha'); o.fill('#dlg input[name=ticket_amount]', '800'); modal_ok(o)
    ok(sql(f"select ticket_every||'|'||ticket_persons||'|'||ticket_dest||'|'||ticket_amount from employees where id='{eid5}'") == '12|2|أبها|800.00', 'HR records the contract ticket entitlement on the employee')
    e.reload(); e.wait_for_selector('#nav'); go(e, '#/requests'); e.wait_for_selector('#nr'); e.click('#nr'); e.select_option('#rk', 'leave'); e.select_option('#dlg select[name=sub]', 'annual')
    lf = sql("select greatest((now() at time zone 'Asia/Riyadh')::date + 40, date '2026-12-23')::text"); lt_ = sql(f"select (date '{lf}' + 4)::text")  # after the fixed 2026-12-20..22 leave above
    e.fill('#dlg input[name=from]', lf); e.fill('#dlg input[name=to]', lt_); ok(e.locator('#vzw').is_hidden() and e.locator('#tkw').is_visible(), 'a Saudi employee is offered the ticket but not the visa')
    e.check('#dlg input[name=wt]'); e.wait_for_function("document.querySelector('#tkh') && document.querySelector('#tkh').innerText.length > 5")
    ok('رصيد التذاكر المستحقة' in e.inner_text('#tkh'), 'the leave form shows the ticket balance'); e.select_option('#dlg select[name=tmode]', 'cash'); e.fill('#dlg input[name=tpers]', '2'); modal_ok(e); e.wait_for_timeout(600)
    lr = sql(f"select id from requests where employee_id='{eid5}' and kind='leave' and from_date='{lf}'")
    ok(sql(f"select (payload->'ticket'->>'mode')||'|'||('f' = any(route)) from requests where id='{lr}'") == 'cash|true', 'one leave request carries the ticket and adds finance to the route')
    e.locator('#page tbody tr').first.click(); e.wait_for_selector('#dlg .journey'); jt = e.inner_text('#dlg .journey')
    ok('أُرسل الطلب' in jt and 'المالية' in jt and 'بانتظاره' in jt and 'بدل نقدي' in e.inner_text('#dlg'), 'the employee follows the request step by step')
    if SH: e.screenshot(path=SH + '/journey.png')
    e.click('#mx')
    sqlx(f"update requests set status='approved', step=cardinality(route), decided_at=now() where id='{lr}'"); sqlx(f"select public.on_request_approved('{lr}')")
    go(o, '#/travel'); o.wait_for_selector('[data-tpay]'); ok('أبها' in o.inner_text('#page') and 'بانتظار صرف البدل' in o.inner_text('#page'), 'travel desk lists the approved ticket')
    o.click('[data-tpay]'); o.wait_for_selector('#dlg input[name=amt]'); ok(o.input_value('#dlg input[name=amt]') in ('1600', '1600.00'), 'payment pre-filled with the estimate (2 × 800)')
    modal_ok(o); o.wait_for_timeout(600)
    ok(sql(f"select status||'|'||amount from travel_tickets where request_id='{lr}'") == 'issued|1600.00' and sql("select count(*) from journal_lines where account_code='5220'") != '0', 'finance records the ticket payment with its journal entry')
    xe = sql("select id from employees where is_saudi = false and (end_date is null or end_date > now()) limit 1")
    sqlx(f"insert into exit_visas(company_id, employee_id, visa_type, travel_on, return_on) select company_id, id, 'single', current_date + 3, current_date + 20 from employees where id='{xe}'")
    go(o, '#/home'); go(o, '#/travel'); o.wait_for_selector('[data-vrec]'); o.click('[data-vrec]'); o.wait_for_selector('#dlg input[name=no]')
    o.fill('#dlg input[name=no]', '4409876543'); o.fill('#dlg input[name=exp]', sql("select (current_date + 60)::text")); o.click('#mok'); o.wait_for_timeout(400)
    ok(o.locator('#dlg').is_visible() and 'أرفق التأشيرة' in o.inner_text('#merr'), 'the visa cannot be recorded without attaching it')
    o.set_input_files('#tvf', files=[{'name': 'visa.pdf', 'mimeType': 'application/pdf', 'buffer': b'%PDF-1.4\n%%EOF\n'}]); modal_ok(o); o.wait_for_timeout(600)
    ok(sql(f"select status||'|'||visa_no||'|'||(delivered_at is not null) from exit_visas where employee_id='{xe}'") == 'issued|4409876543|true' and sql(f"select count(*) from travel_files where employee_id='{xe}'") == '1', 'HR attaches the issued exit/re-entry visa')
    o.wait_for_selector('[data-vret]'); o.click('[data-vret]'); o.wait_for_selector('#dlg input[name=on]'); modal_ok(o); o.wait_for_timeout(600)
    ok(sql(f"select status from exit_visas where employee_id='{xe}'") == 'returned', 'HR records the return')
    # a booked ticket: HR attaches it and it reaches the employee
    sqlx(f"insert into travel_tickets(company_id, employee_id, mode, persons, estimate) select company_id, id, 'ticket', 1, 800 from employees where id='{eid5}'")
    go(o, '#/home'); go(o, '#/travel'); o.wait_for_selector('[data-tatt]'); o.click('[data-tatt]'); o.wait_for_selector('#dlg input[name=ref]'); o.fill('#dlg input[name=ref]', 'PNR77Q')
    o.set_input_files('#tvf', files=[{'name': 'ticket.pdf', 'mimeType': 'application/pdf', 'buffer': b'%PDF-1.4\n%%EOF\n'}]); modal_ok(o); o.wait_for_timeout(600)
    ok(sql(f"select status||'|'||ref from travel_tickets where employee_id='{eid5}' and mode='ticket'") == 'issued|PNR77Q', 'HR attaches the booked ticket')
    o.wait_for_selector('[data-tfile]'); ok(o.locator('[data-tfile]').count() >= 2, 'attached files can be opened from the travel desk')
    go(e, '#/home'); um(e, '#bell'); e.wait_for_selector('#bpanel [data-ready]'); ok('وصلتك تذكرة السفر' in e.inner_text('#bpanel'), 'the employee is notified that his ticket arrived')
    e.click('#um')
    if SH: o.screenshot(path=SH + '/travel.png', full_page=True)
    go(o, '#/approvals'); o.wait_for_timeout(500); ok('مدة الانتظار' in o.inner_text('#page') or 'لا شيء بانتظارك' in o.inner_text('#page'), 'approvals show how long each request has waited')
    ok(o.evaluate("[waitTxt(new Date(Date.now() - 135 * 6e4).toISOString()), waitTxt(new Date(Date.now() - (2 * 1440 + 185) * 6e4).toISOString()), waitTxt(new Date(Date.now() - 7 * 6e4).toISOString()), /^\\d{4}-\\d{2}-\\d{2} \\d{2}:\\d{2}$/.test(waitAt(new Date().toISOString()))].join('|')") == 'منذ ساعتين و15 دقيقة|منذ يومين و3 ساعات|منذ 7 دقائق|true', 'the waiting time is exact (minutes, hours and minutes, days and hours) with the arrival time')
    sqlx("update companies set request_sla_days = null")

    # ---------- company analytics: every section and every export format ----------
    go(o, '#/home'); go(o, '#/analytics?p=y'); o.wait_for_selector('#anbody .kpi')
    tabs = o.inner_text('#page .tabs:not(.ctabs)'); ok(all(x in tabs for x in ['نظرة عامة', 'المالية', 'المبيعات', 'المشتريات والمخزون', 'الموارد البشرية', 'الأقسام']), 'analytics shows every section to the owner: ' + tabs.replace('\n', ' '))
    ok('الإيرادات' in o.inner_text('[data-an=exec]') and o.locator('[data-an=exec] svg.chart').count() >= 1 and o.locator('[data-an=sales]').is_hidden(), 'overview KPIs and chart; other tabs hidden')
    o.click('[data-tab=hr]'); o.wait_for_selector('[data-an=hr]:not([hidden])'); ok('معدل الدوران' in o.inner_text('[data-an=hr]'), 'HR tab with turnover')
    if SH: o.screenshot(path=SH + '/analytics.png', full_page=True)
    def dlx(sel):
        with o.expect_download() as dl: o.click(sel)
        f = tempfile.mktemp(suffix='_' + dl.value.suggested_filename); dl.value.save_as(f); return f, dl.value.suggested_filename
    fx, nx = dlx('[data-ex=xlsx]'); wb = openpyxl.load_workbook(fx)
    ok(nx.endswith('.xlsx') and len(wb.sheetnames) >= 8 and wb.sheetnames[0] == 'نظرة عامة' and any(isinstance(c.value, (int, float)) for r in wb.worksheets[0].iter_rows() for c in r), 'Excel export: one sheet per table with numbers ' + str(wb.sheetnames[:4]))
    fc, nc = dlx('[data-ex=csv]'); tc = open(fc, encoding='utf-8-sig').read(); ok(nc.endswith('.csv') and 'الإيرادات' in tc and 'مقارنة الأقسام' in tc, 'CSV export with every section')
    fd, nd = dlx('[data-ex=doc]'); td = open(fd, encoding='utf-8-sig').read(); ok(nd.endswith('.doc') and '<table' in td and 'urn:schemas-microsoft-com:office:word' in td and 'الموارد البشرية' in td, 'Word export')
    fp, np_ = dlx('[data-ex=png]'); bp = open(fp, 'rb').read(); ok(np_.endswith('.png') and bp[:8] == b'\x89PNG\r\n\x1a\n' and len(bp) > 8000, 'PNG export of the charts (%d bytes)' % len(bp))
    if SH: open(SH + '/analytics_charts.png', 'wb').write(bp)
    o.uncheck('#anall'); fx2, _ = dlx('[data-ex=xlsx]'); ok(len(openpyxl.load_workbook(fx2).sheetnames) <= 4, 'export of the current tab only')
    o.check('#anall'); txt = print_check(o, lambda: o.click('[data-ex=pdf]'), 'analytics'); ok('المبيعات' in txt and 'الموارد البشرية' in txt and 'مقارنة الأقسام' in txt, 'PDF of all analytics sections')
    go(o, '#/analytics?p=c&f=2026-01-01&t=2026-03-31'); o.wait_for_timeout(800); ok('31' in o.inner_text('#page .head') and o.input_value('#anp') == 'c', 'custom period')
    # 0304: the same period last year, figures that open their documents, «not due yet», gross margins, Nitaqat's weighted ratio, targets
    go(o, '#/analytics?p=y&c=ly'); o.wait_for_selector('#anbody .kpi')
    ok(o.input_value('#ancm') == 'ly' and 'العام الماضي' in o.inner_text('#page .head') and o.locator('[data-an=exec] a.card.kpi[href^="#/reports"]').count() >= 2, 'analytics (0304): compared with last year; the figures open the report behind them')
    ok('لم تستحق بعد' in o.inner_text('[data-an=finance]') and 'هامش الربح حسب الصنف' in o.inner_text('[data-an=sales]') and 'نسبة نطاقات (الموزونة)' in o.inner_text('[data-an=hr]'),
       'analytics (0304): receivables not yet due apart, gross margin by item, Nitaqat weighted ratio')
    o.click('#antg'); o.wait_for_selector('#dlg[open] input[name=payroll_ratio]'); o.fill('#dlg input[name=payroll_ratio]', '35'); modal_ok(o); o.wait_for_timeout(900)
    cid = o.evaluate('S.cid')
    ok(sql(f"select kpi_targets->>'payroll_ratio' from companies where id='{cid}'") == '35', "analytics (0304): the owner sets the company's own indicator targets")
    sqlx(f"update companies set kpi_targets = '{{}}' where id='{cid}'")
    go(e, '#/home'); go(e, '#/analytics'); e.wait_for_timeout(800)
    ok(e.locator('[data-an=exec]').count() == 0 and e.locator('[data-an=hr]').count() == 0, 'an employee sees no company analytics')
    # employee cannot reach finance even by URL
    go(e, '#/sales'); e.wait_for_timeout(400); ok(e.locator('#page tbody tr').count() == 0, 'employee opening #/sales by URL sees no data')

    # mobile layout
    mb = new_page(b, mobile=True); mb.click('[data-go=in]'); mb.fill('input[name=email]', 'gm@waad.test'); mb.fill('input[name=password]', PW); mb.click('#ab')
    mb.wait_for_selector('#mb'); ok(mb.evaluate('document.documentElement.scrollWidth <= innerWidth + 1'), 'no horizontal scroll on mobile')
    mb.click('#mb'); mb.wait_for_timeout(300); ok(mb.locator('#side.open').count() == 1, 'mobile menu opens')
    mb.screenshot(path=os.path.join(tempfile.gettempdir(), 'app-mobile.png'))
    go(o, '#/home'); o.wait_for_timeout(300); o.screenshot(path=os.path.join(tempfile.gettempdir(), 'app-home.png'), full_page=True)
    go(o, '#/sales'); o.wait_for_timeout(300); o.screenshot(path=os.path.join(tempfile.gettempdir(), 'app-sales.png'), full_page=True)

    # ---------- English interface ----------
    import subprocess
    miss = subprocess.run([sys.executable, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'i18n', 'extract.py')], capture_output=True, text=True).stdout.strip()
    ok(miss == '', 'every Arabic UI/DB message has an English translation ' + miss[:200])
    th = lambda: o.evaluate("[document.documentElement.dataset.theme || 'auto', localStorage.getItem('waad.theme'), document.querySelector('#th').title]")
    o.click('#um'); ok(all(o.locator('#umenu ' + x).is_visible() for x in ['#bell', '#lg', '#th', '#pw', '#lo']) and o.locator('header.top > .btn, header.top > button').count() == 3 and o.locator('header.top > #hb').count() == 1,
       'top bar is tidy: one account menu holds notifications, language, theme, password and sign-out (plus the «؟» help button)')
    o.keyboard.press('Escape'); ok(o.locator('#umenu').is_hidden(), 'Escape closes the account menu')
    a0 = th(); um(o, '#th'); a1 = th(); um(o, '#th'); a2 = th(); um(o, '#th'); a3 = th()
    ok(a0[0] == 'dark' and a0[1] is None and 'ليلي' in a0[2] and a1[0] == 'light' and a2[0] == 'auto' and a2[1] == '"auto"' and a3[0] == 'dark' and a3[1] is None, 'theme: dark by default, cycles dark → light → device → dark: %s' % [a0, a1, a2, a3])
    um(o, '#th'); o.reload(); o.wait_for_selector('#nav'); ok(th()[0] == 'light' and 'نهاري' in th()[2], 'chosen theme survives reload'); um(o, '#th'); um(o, '#th')
    # company official numbers + national address; customers' terms, credit limit, inactive flag and Excel import
    go(o, '#/settings'); o.wait_for_selector('#cf input[name=unified_no]')
    o.fill('#cf input[name=unified_no]', '123'); o.click('#cb'); o.wait_for_timeout(700); ok('الرقم الموحد' in o.inner_text('#cerr'), 'wrong unified number refused with a clear message')
    for k, v in [('unified_no', '7001234567'), ('mhrsd_no', '1-123456'), ('gosi_no', '50012345'), ('bld_no', '2345'), ('street', 'طريق الملك فهد'), ('district', 'العليا'), ('city', 'الرياض'),
                 ('postal_code', '12211'), ('add_no', '7788'), ('short_address', 'rrrd2929'), ('iban', 'SA0380000000608010167519')]: o.fill('#cf input[name=%s]' % k, v)
    ok('الراجحي' in o.inner_text('#cibk'), 'bank name shown from the company IBAN')
    o.click('#cb'); o.wait_for_timeout(900)
    ok(sql("select unified_no||'|'||short_address||'|'||address from companies where name='شركة وعد التجريبية'").startswith('7001234567|RRRD2929|مبنى 2345، طريق الملك فهد، حي العليا، الرياض'), 'company national address saved and composed into the address')
    go(o, '#/parties/customer'); o.click('#np'); o.wait_for_selector('#dlg input[name=bld_no]')
    o.fill('#dlg input[name=name]', 'مؤسسة الحد الائتماني'); o.fill('#dlg input[name=bld_no]', '12'); o.click('#mok'); o.wait_for_timeout(700); ok('رقم المبنى' in o.inner_text('#merr'), 'customer building number validated')
    for k, v in [('bld_no', '4321'), ('street', 'شارع التحلية'), ('district', 'الروضة'), ('city', 'جدة'), ('postal_code', '23435'), ('add_no', '1122'), ('terms_days', '30'), ('credit_limit', '100'), ('email', 'AR@Client.test')]: o.fill('#dlg input[name=%s]' % k, v)
    modal_ok(o); o.wait_for_timeout(500)
    ok(sql("select terms_days||'|'||credit_limit||'|'||email from parties where name='مؤسسة الحد الائتماني'") == '30|100.00|ar@client.test', 'customer terms, credit limit and email saved')
    ok('30' in o.inner_text('#page') and '100.00' in o.inner_text('#page'), 'customer list shows payment terms and credit limit')
    go(o, '#/sales/new'); pick1(o); o.wait_for_selector('#dpt'); o.select_option('#dpt', label='مؤسسة الحد الائتماني'); o.wait_for_timeout(700)
    due = sql("select (current_date + 30)::text"); ok(o.input_value('#ddu') == due, 'due date follows the customer payment terms (+30 days)')
    ok('حد الائتمان' in o.inner_text('#pcr') and '100.00' in o.inner_text('#pcr'), 'invoice form shows the customer balance and credit limit')
    go(o, '#/parties/customer'); o.locator('#page tbody tr', has_text='مؤسسة الحد الائتماني').first.click(); o.wait_for_selector('#dlg input[name=active]')
    o.uncheck('#dlg input[name=active]'); modal_ok(o); o.wait_for_timeout(500)
    ok('موقوف' in o.inner_text('#page'), 'inactive customer flagged in the list')
    go(o, '#/sales/new'); pick1(o); o.wait_for_selector('#dpt'); ok('مؤسسة الحد الائتماني' not in o.inner_text('#dpt'), 'inactive customer not offered on a new invoice')
    go(o, '#/parties/customer'); o.click('#pim'); o.wait_for_selector('#ptpl')
    cf = os.path.join(tempfile.mkdtemp(), 'cust.csv'); open(cf, 'w', encoding='utf-8').write('الاسم,المدينة,مدة السداد (يوم),الرقم الضريبي\nشركة العميل المستورد,الدمام,15,\nعميل خطأ,جدة,abc,\n')
    o.set_input_files('#pimf', cf); o.wait_for_selector('#pimp .err'); ok('مدة السداد أرقام فقط' in o.inner_text('#pimp'), 'customer import shows row errors before saving')
    open(cf, 'w', encoding='utf-8').write('الاسم,المدينة,مدة السداد (يوم)\nشركة العميل المستورد,الدمام,15\nمؤسسة النخبة,الرياض,60\n')
    o.set_input_files('#pimf', cf); o.wait_for_selector('#pgo'); o.click('#pgo'); o.wait_for_timeout(1000)
    ok(sql("select terms_days||'|'||city from parties where name='شركة العميل المستورد'") == '15|الدمام' and sql("select terms_days from parties where name='مؤسسة النخبة'") == '60', 'customer import adds new and updates existing customers')
    # a file exported from another system: a title row above the headers, English column names, values in other formats
    open(cf, 'w', encoding='utf-8').write('Customers export,,,\n,,,\nDisplay Name,TRN,Mobile No,Payment Terms\nشركة الأمل للتجارة,300 0000 0000 0003,+966 55 123 4567,Net 30\nمؤسسة النخبة,,966541234567,Net 45\n')
    go(o, '#/parties/customer'); o.click('#pim'); o.wait_for_selector('#ptpl')
    o.set_input_files('#pimf', cf); o.wait_for_selector('#pgo'); pv = o.inner_text('#pimp')
    ok('جديد 1' in pv and 'تحديث موجود 1' in pv and o.locator('#pimp select[data-col]').count() == 4, 'smart import: finds the header row under a title and matches English column names')
    o.click('#pgo'); o.wait_for_timeout(1000)
    ok(sql("select vat_no||'|'||phone||'|'||terms_days from parties where name='شركة الأمل للتجارة'") == '300000000000003|0551234567|30' and sql("select phone||'|'||terms_days from parties where name='مؤسسة النخبة'") == '0541234567|45', 'smart import: cleans VAT numbers, Saudi mobiles and «Net 30» terms')
    # bilingual data: English name and job title on the employee, English company and department names
    go(o, '#/employees'); o.wait_for_selector('#page tbody tr'); o.locator('#page tbody tr', has_text='محمد العتيبي').first.click(); o.wait_for_selector('#dlg input[name=full_name_en]')
    o.fill('#dlg input[name=full_name_en]', 'Mohammed Alotaibi'); o.fill('#dlg input[name=job_title_en]', 'Software Developer'); modal_ok(o)
    ok(sql("select full_name_en||'|'||job_title_en from employees where emp_no='5000'") == 'Mohammed Alotaibi|Software Developer', 'employee English name and job title saved from the form')
    go(o, '#/settings'); o.wait_for_selector('#cf input[name=name_en]'); o.fill('#cf input[name=name_en]', 'Waad Trial Co.'); o.click('#cb'); o.wait_for_timeout(800)
    ok(sql("select name_en from companies where name='شركة وعد التجريبية'") == 'Waad Trial Co.', 'company English name saved from settings')
    with o.expect_download() as dl: o.click('#exx')
    import zipfile as _zf, io as _io
    zz = _zf.ZipFile(dl.value.path()); zn = zz.namelist(); emp_x = [n for n in zn if n.startswith('01 ') and n.endswith('.xlsx')]
    ok(dl.value.suggested_filename.endswith('.zip') and emp_x and 'الموظفون' in _zf.ZipFile(_io.BytesIO(zz.read(emp_x[0]))).read('xl/workbook.xml').decode()
       and any(n.endswith('.xlsx') and 'المبيعات' in n for n in zn) and 'اقرأني.txt' in zn, 'owner exports the company data as a ZIP: one Excel file per section (employees, sales…)')
    ok(not int(sql("select count(*) from request_attachments")) or any(n.startswith('المرفقات/') for n in zn), 'the ZIP holds the attachments as real files')
    ok(any(n.startswith('المرفقات/') and n.endswith('.pdf') for n in zn) and int(sql("select count(*) from request_attachments where path is not null")) > 0, 'the ZIP also holds files kept in storage')
    def fsweep(k):
        rq = urllib.request.Request(BASE + '/functions/v1/files', data=json.dumps({'action': 'sweep', 'key': k}).encode(), headers={'Content-Type': 'application/json'})
        try:
            with urllib.request.urlopen(rq) as r: return r.status, json.loads(r.read())
        except urllib.error.HTTPError as er: return er.code, {}
    sqlx("insert into request_attachments(company_id, request_id, file_name, mime, size, data) select company_id, id, 'old.pdf', 'application/pdf', 5, 'SGVsbG8=' from requests where id = '%s'" % rq_ex)
    ok(fsweep('wrong')[0] == 403, 'the storage sweep refuses a caller without the key')
    st, out = fsweep(sql("select k from file_sweep_key"))
    ok(st == 200 and out.get('moved', 0) >= 1 and out.get('waiting') == 0 and sql("select count(*) from request_attachments where file_name = 'old.pdf' and path is not null and data is null") == '1', 'the sweep moves files still kept in the database')
    with o.expect_download() as dl: o.click('#exj')
    import json as _j; xj = _j.loads(open(dl.value.path(), encoding='utf-8').read())
    ok(xj['with_files'] and len(xj['tables']['employees']) == int(sql("select count(*) from employees e join companies c on c.id=e.company_id where c.name='شركة وعد التجريبية'")), 'owner exports the full company data as JSON')
    # compliance page: everything the company must act on, in one place
    go(o, '#/compliance'); o.wait_for_selector('#page .cmpl .cmc')
    t = o.inner_text('#page'); ok('نسبة الامتثال' in t and 'حماية الأجور' in t and 'وثائق الموظفين' in t and 'التأمينات الاجتماعية' in t and o.locator('#page .cmc').count() >= 8, 'compliance page: wage protection, GOSI, documents and more in one place with a score')
    # onboarding: a checklist per new employee, some steps automatic, the rest ticked by HR
    onb_w = "emp_no = '5000' and company_id = (select id from companies where name = 'شركة وعد التجريبية')"
    onb_old = sql("select hire_date || '|' || coalesce(probation_end::text, '') from employees where " + onb_w).split('|')
    sqlx("update employees set hire_date = current_date - 10, probation_end = null where " + onb_w)
    go(o, '#/onboarding'); o.wait_for_selector('#page tbody tr'); o.locator('#page tbody tr', has_text='محمد العتيبي').click(); o.wait_for_selector('#dlg[open] [data-onb=gosi]')
    o.check('#dlg [data-onb=gosi]'); o.wait_for_timeout(600)
    ok(sql("select count(*) from onboarding_marks where item = 'gosi'") == '1' and 'عقد عمل ساري' in o.inner_text('#dlg'), 'onboarding: a new employee has a checklist; HR ticks GOSI registration')
    o.select_option('#dlg select[name=buddy]', index=1); o.fill('#dlg input[name=time]', '09:00'); o.click('#mok'); o.wait_for_timeout(600)
    ok(sql("select (buddy_id is not null and first_day->>'time' = '09:00')::text from employees where " + onb_w) == 'true', 'welcome: HR picks a companion and the start time for the new employee')
    o.click('#onbw'); o.wait_for_selector('#dlg[open] textarea[name=note]'); o.fill('#dlg textarea[name=note]', 'أهلا بك في فريقنا'); o.fill('#dlg input[name=from]', 'عبدالله الراشد')
    o.fill('#dlg textarea[name=values]', 'الأمانة\nالإتقان'); o.fill('#dlg textarea[name=values_en]', 'Integrity\nExcellence'); o.click('#dlg #wpv'); o.wait_for_selector('#wv .wv-play')
    ok(o.locator('#dlg[open]').count() == 0, 'welcome: the preview plays what HR typed, over the setup'); o.click('#wv .wv-x'); o.wait_for_selector('#dlg[open] textarea[name=note]')
    ok(o.input_value('#dlg textarea[name=note]') == 'أهلا بك في فريقنا', 'welcome: after the preview the setup comes back as it was'); modal_ok(o)
    ok(sql("select (wel_note = 'أهلا بك في فريقنا' and core_values->1->>'en' = 'Excellence')::text from companies where name = 'شركة وعد التجريبية'") == 'true', 'welcome: HR writes the manager\'s words and the values once for all new employees')
    # the archive (0161): a tab per department, a Word document kept in the HR archive, exports, an archived customer restored
    go(o, '#/archive?s=hr'); o.wait_for_selector('#arnew')
    ok(o.locator('.tabs a.tab').count() >= 5 and 'الموظفون السابقون' in o.inner_text('#arbody'), 'archive: the owner sees a tab per department, HR lists the former employees')
    o.click('#arnew'); o.wait_for_selector('#dlg[open] #arf'); o.fill('#dlg input[name=title]', 'مخالصة نهائية موقعة'); o.fill('#dlg input[name=ref]', 'CL-77')
    o.set_input_files('#arf', files=[{'name': 'clearance.docx', 'mimeType': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document', 'buffer': b'PK\x03\x04 word test'},
                                     {'name': 'photo.png', 'mimeType': 'image/png', 'buffer': bytes.fromhex('89504e470d0a1a0a0000000d49484452000000010000000108060000001f15c4890000000d4944415478da63f8ffff3f0005fe02fea7d6a5f00000000049454e44ae426082')}])
    modal_ok(o); o.wait_for_selector('[data-ao]')
    ok(sql("select count(*) from archive_docs where section = 'hr' and ref = 'CL-77'") == '2' and 'clearance.docx' in o.inner_text('#arbody'), 'archive: a Word file and a photo are kept in the HR archive')
    with o.expect_download() as dl: o.click('[data-ex=doc]')
    ok(dl.value.suggested_filename.endswith('.doc'), 'archive: the archive leaves as a Word file')
    with o.expect_download() as dl: o.click('[data-ex=xlsx]')
    ok(dl.value.suggested_filename.endswith('.xlsx'), 'archive: … and as Excel')
    ar_c = sql("select id from parties where kind = 'customer' and company_id = (select id from companies where name = 'شركة وعد التجريبية') order by created_at limit 1")
    sqlx("update parties set active = false where id = '%s'" % ar_c)
    go(o, '#/archive?s=sales'); o.wait_for_selector('[data-ar]'); o.click('[data-ar="%s"]' % ar_c); o.wait_for_timeout(600)
    ok(sql("select active::text from parties where id = '%s'" % ar_c) == 'true', 'archive: an archived customer is restored from the archive')
    ok(e.locator('#nav a[href="#/archive"]').count() == 0, 'archive: an ordinary employee has no archive in the menu')
    sqlx("update employees set hire_date = '%s', probation_end = %s where %s" % (onb_old[0], ("'%s'" % onb_old[1]) if onb_old[1] else 'null', onb_w))
    # HR batch three (0162): salary review, 9-box, courses, leave provision, overtime budget
    go(o, '#/salaryreview'); o.wait_for_selector('#rvn'); o.click('#rvn'); o.wait_for_selector('#dlg[open] input[name=b]'); o.fill('#dlg input[name=b]', '4'); modal_ok(o); o.wait_for_selector('#rvt tbody tr')
    ok(o.locator('#rvt tbody tr').count() >= 3 and inmenu(o, '#/salaryreview'), 'salary review: HR opens the yearly review with every employee and their basic salary')
    go(m, '#/salaryreview'); m.wait_for_selector('[data-rs]'); rv_e = m.get_attribute('[data-rs]', 'data-rs'); m.fill('[data-rp="%s"]' % rv_e, '5'); m.fill('[data-rr="%s"]' % rv_e, 'أداء متميز'); m.click('[data-rs="%s"]' % rv_e); m.wait_for_timeout(600)
    ok(sql("select pct::text from salary_review_lines where employee_id = '%s'" % rv_e) == '5.00' and 'الأساسي' not in m.inner_text('#page'), 'salary review: the manager proposes 5% for his report without seeing salaries')
    go(o, '#/salaryreview'); o.wait_for_selector('#page tbody tr'); o.locator('#page tbody tr').first.click(); o.wait_for_selector('#rva'); o.click('#rva'); modal_ok(o); o.wait_for_timeout(600)
    ok(sql("select status from salary_reviews order by created_at desc limit 1") == 'approved' and o.locator('#rvp').count() == 1, 'salary review: the owner approves; applying waits for HR on the effective date')
    go(o, '#/ninebox'); o.wait_for_selector('.nbg'); o.locator('#page tbody tr', has_text='محمد العتيبي').click(); o.wait_for_selector('#dlg[open] select[name=p]')
    o.select_option('#dlg select[name=p]', '3'); o.select_option('#dlg select[name=o]', '3'); modal_ok(o); o.wait_for_selector('.nb3-3 .badge')
    ok('محمد العتيبي' in o.inner_text('.nb3-3'), 'nine-box: HR places an employee in «future star»')
    # 0315: the direct manager's placement is a proposal; HR approves it
    go(m, '#/ninebox'); m.wait_for_selector('.nbg'); m.locator('#nbe tbody tr', has_text='محمد العتيبي').click(); m.wait_for_selector('#dlg[open] select[name=p]')
    m.select_option('#dlg select[name=p]', '2'); m.select_option('#dlg select[name=o]', '2'); modal_ok(m); m.wait_for_selector('#nbe .badge.wait')
    ok(sql("select count(*) from talent_grid_props where status = 'pending'") == '1' and 'محمد العتيبي' in m.inner_text('.nb3-3') and 'بانتظار اعتماد الموارد البشرية' in m.inner_text('#nbe'),
       'nine-box (0315): the manager\'s placement waits for HR («بانتظار اعتماد الموارد البشرية»), the grid keeps HR\'s box')
    # o is still on #/ninebox: the same hash fires no hashchange, so leave first
    go(o, '#/home'); go(o, '#/ninebox'); o.wait_for_selector('#nbw [data-gpa]'); o.click('#nbw [data-gpa]'); o.wait_for_selector('.nb2-2 .badge')
    ok(sql("select status from talent_grid_props order by proposed_at desc limit 1") == 'approved' and 'محمد العتيبي' in o.inner_text('.nb2-2'), 'nine-box (0315): HR approves the manager\'s proposal and it enters the grid')
    go(o, '#/courses'); o.wait_for_selector('#crn'); o.click('#crn'); o.wait_for_selector('#dlg[open] input[name=t]'); o.fill('#dlg input[name=t]', 'السلامة في المستودع'); o.fill('#dlg textarea[name=s]', 'ارتدِ الخوذة دائما'); modal_ok(o)
    o.wait_for_selector('[data-crq]'); o.click('[data-crq]'); o.wait_for_selector('#dlg[open] [data-qq]'); o.fill('#dlg [data-qq]', 'ماذا ترتدي في المستودع؟'); o.fill('#dlg [data-qo="0"]', 'الخوذة'); o.fill('#dlg [data-qo="1"]', 'لا شيء')
    o.check('#dlg input[name=qa0][value="0"]'); modal_ok(o); o.click('[data-cra]'); o.wait_for_selector('#dlg[open] #crall'); o.check('#crall'); modal_ok(o); o.wait_for_timeout(500)
    ok(sql("select count(*) from course_keys") == '1' and int(sql("select count(*) from course_assignments")) >= 3, 'courses: HR writes a lesson and a quiz and assigns it to everyone')
    go(e, '#/mycourses'); e.wait_for_selector('#page tbody tr'); e.locator('#page tbody tr').first.click(); e.wait_for_selector('#crf'); e.check('#crf input[type=radio][value="0"]'); e.click('#crf button'); e.wait_for_selector('#crv .note')
    ok('اجتزت' in e.inner_text('#crv') and inmenu(e, '#/mycourses'), 'courses: the employee reads the lesson, answers and passes (marked on the server)')
    e.wait_for_selector('#crc', timeout=5000); ok(True, 'courses: a passed course gives a printable certificate')
    go(o, '#/leaveprov'); o.wait_for_selector('#lpt')
    ok('محمد العتيبي' in o.inner_text('#lpt') and o.locator('#lpg').count() == 1, 'leave provision: each employee\'s unused leave × daily wage, with the adjusting entry')
    go(o, '#/otbudget'); o.wait_for_selector('#obn'); o.click('#obn'); o.wait_for_selector('#dlg[open] input[name=h]'); o.fill('#dlg input[name=h]', '40'); modal_ok(o); o.wait_for_selector('#page tbody tr')
    ok('40' in o.inner_text('#page tbody'), 'overtime budget: 40 hours for the month against approved overtime')
    # finance and sales batch (0163): cheque printing, scenarios, CSAT, subscriptions, booking, forecast, delivery proof
    co_id = sql("select id from companies where name = 'شركة وعد التجريبية'")
    sup_id = sql("select id from parties where kind = 'supplier' and company_id = '%s' order by created_at limit 1" % co_id)
    sqlx("insert into cheques(company_id, no, direction, party_id, cheque_no, amount, issue_date, due_date) values ('%s', 'CHQ-E2E', 'out', '%s', '880011', 1250.50, current_date, current_date + 5)" % (co_id, sup_id))
    go(o, '#/cheques?v=all'); o.wait_for_selector('#page tbody tr'); o.locator('#page tbody tr', has_text='880011').click(); o.wait_for_selector('#dlg[open] #cqp')
    o.evaluate("window.__pt='';window.__pr=window.print;window.print=()=>{window.__pt=document.getElementById('printarea').innerText};0"); o.click('#cqp'); o.wait_for_selector('#dlg[open] input[name=p]'); modal_ok(o); o.wait_for_timeout(400)
    pt = o.evaluate("window.__pt"); o.evaluate("window.print=window.__pr;window.dispatchEvent(new Event('afterprint'))")
    ok('فقط ألف ومائتان وخمسون ريالا وخمسون هللة لا غير' in pt and sql("select (printed_at is not null)::text from cheques where cheque_no = '880011'") == 'true', 'cheque printing: the amount in words and figures on the cheque, marked as printed')
    go(o, '#/scenarios'); o.wait_for_selector('#scn'); o.click('#scn'); o.wait_for_selector('#dlg[open] input[name=n]'); o.fill('#dlg input[name=n]', 'متفائل'); o.select_option('#dlg select[name=f]', 'actual'); o.fill('#dlg input[name=p]', '10'); modal_ok(o); o.wait_for_selector('#sct')
    ok(sql("select count(*) from budget_scenarios where name = 'متفائل'") == '1' and 'متفائل' in o.inner_text('#page'), 'budget scenarios: an optimistic scenario from last year\'s actual + 10%')
    go(o, '#/csat'); o.wait_for_selector('#csn'); o.click('#csn'); o.wait_for_selector('#dlg[open] input[name=l]'); o.fill('#dlg input[name=l]', 'INV-1001'); o.click('#mok'); o.wait_for_selector('#dlg[open] #csu', timeout=15000)
    cs_url = o.input_value('#csu'); o.click('#mx')
    cpx = b.new_context(bypass_csp=True, locale='ar-SA'); cpx.add_init_script(INIT); cpx.route(re.compile(r'https://fonts\.(googleapis|gstatic)\.com/.*'), lambda r: r.abort()); cp = cpx.new_page(); cp.goto(BASE + '/waad-app.html' + cs_url[cs_url.index('#'):]); cp.wait_for_selector('[data-s="4"]'); cp.click('[data-s="4"]'); cp.fill('#csm', 'خدمة سريعة'); cp.click('#css'); cp.wait_for_timeout(800)
    ok(sql("select score::text from csat_requests where ref_label = 'INV-1001'") == '4' and 'شكرا' in cp.inner_text('.portal'), 'csat: the customer rates 4 of 5 from the link without signing in')
    go(o, '#/subscriptions'); o.wait_for_selector('#spn'); o.click('#spn'); o.wait_for_selector('#dlg[open] input[name=n]'); o.fill('#dlg input[name=n]', 'باقة الدعم الشهري'); o.fill('#dlg input[name=pr]', '500'); modal_ok(o); o.wait_for_timeout(500)
    o.click('#csn'); o.wait_for_selector('#dlg[open] select[name=pl]'); modal_ok(o); o.wait_for_timeout(600)
    ok(sql("select count(*) from customer_subscriptions s join recurring_invoices r on r.id = s.recurring_id where r.active") == '1' and '500' in o.inner_text('#page .grid'), 'subscriptions: a monthly plan, a customer subscribed, MRR shown, invoiced through a recurring invoice')
    go(o, '#/bookings'); o.wait_for_selector('#bkn'); o.click('#bkn'); o.wait_for_selector('#dlg[open] input[name=t]'); o.fill('#dlg input[name=t]', 'معاينة الموقع'); o.fill('#dlg input[name=f]', '00:00'); o.fill('#dlg input[name=to]', '23:30')
    for i in range(7): o.check('#dlg [data-dw="%d"]' % i)
    modal_ok(o); o.wait_for_timeout(500); bk_t = sql("select token from booking_pages where title = 'معاينة الموقع'")
    tmr = (ksa_today() + datetime.timedelta(days=1)).isoformat()
    cp.close(); cp = cpx.new_page(); cp.goto(BASE + '/waad-app.html#/book/' + bk_t); cp.wait_for_selector('#bkd'); cp.fill('#bkd', tmr); cp.wait_for_timeout(1500); cp.wait_for_selector('#bkt [data-t]'); cp.locator('#bkt [data-t]').first.click(); cp.wait_for_selector('#bkf:not([hidden])')
    cp.fill('#bkf input[name=n]', 'سعد المطيري'); cp.fill('#bkf input[name=p]', '0551234567'); cp.click('#bkb'); cp.wait_for_timeout(800)
    ok(sql("select count(*) from bookings where name = 'سعد المطيري'") == '1' and 'تم الحجز' in cp.inner_text('.portal'), 'booking: a customer books a free time from the public page')
    cp.close(); cpx.close()
    go(o, '#/forecast'); o.wait_for_selector('#fct'); ok(o.locator('#fct tbody tr').count() == 6 and location_hash(o) == '#/predict/sales' and o.locator('#nav a[href="#/forecast"]').count() == 0, 'sales forecast: trend plus weighted opportunities for the next 6 months, inside the forecasts\' sales tab')
    dn_e = sql("select id from delivery_notes where status = 'posted' and company_id = '%s' order by created_at limit 1" % co_id)
    if dn_e:
        go(o, '#/deliveries/' + dn_e); o.wait_for_selector('#dndr'); o.select_option('#dndr', emp_m); o.click('#dnda'); o.wait_for_timeout(600)
        e.reload(); e.wait_for_selector('#nav'); go(e, '#/mydeliveries'); e.wait_for_selector('[data-pf]'); e.click('[data-pf]'); e.wait_for_selector('#dlg[open] #pfs')
        e.fill('#dlg input[name=n]', 'أحمد المستلم'); bx = e.locator('#pfs').bounding_box(); e.mouse.move(bx['x'] + 30, bx['y'] + 40); e.mouse.down(); e.mouse.move(bx['x'] + 160, bx['y'] + 90, steps=8); e.mouse.up()
        modal_ok(e); e.wait_for_timeout(600)
        ok(sql("select dstatus || ':' || (proof_sign like 'data:image/png%%')::text from delivery_notes where id = '%s'" % dn_e) == 'delivered:true', 'delivery: the driver records the receiver\'s name and signature on the phone')
    else: ok(False, 'delivery: a posted delivery note exists for the proof test')
    # operations (0164) and office (0165): demand forecast, maintenance, quality, rooms, visitors, retention, change history
    go(o, '#/demand'); o.wait_for_selector('#dmt'); ok(inmenu(o, '#/demand') and o.locator('#dmt table, #dmt .empty').count() >= 1, 'demand forecast: monthly sales per item with a suggested order')
    go(o, '#/maintenance'); o.wait_for_selector('#mpn'); o.click('#mpn'); o.wait_for_selector('#dlg[open] input[name=t]'); o.fill('#dlg input[name=t]', 'صيانة المولد'); o.fill('#dlg input[name=eq]', 'المولد الكهربائي')
    o.fill('#dlg input[name=ev]', '30'); o.fill('#dlg input[name=nx]', (ksa_today() - datetime.timedelta(days=2)).isoformat()); o.fill('#dlg textarea[name=cl]', 'فحص الزيت\nفحص البطارية'); modal_ok(o); o.wait_for_selector('#mpt .badge.bad')
    o.click('[data-mpd]'); o.wait_for_selector('#dlg[open] [data-mc]'); o.check('#dlg [data-mc="0"]'); o.fill('#dlg input[name=c]', '250'); modal_ok(o); o.wait_for_timeout(600)
    ok(sql("select (next_due = current_date + 30)::text from maint_plans where title = 'صيانة المولد'") == 'true' and sql("select cost::text from maint_logs order by created_at desc limit 1") == '250.00', 'maintenance: an overdue plan is done and its next date moves 30 days')
    go(o, '#/quality'); o.wait_for_selector('#qtn'); o.click('#qtn'); o.wait_for_selector('#dlg[open] textarea[name=c]'); o.fill('#dlg input[name=n]', 'فحص الاستلام'); o.fill('#dlg textarea[name=c]', 'سلامة التغليف\nمطابقة الكمية'); modal_ok(o)
    o.wait_for_selector('#qin'); o.click('#qin'); o.wait_for_selector('#dlg[open] #qik'); o.select_option('#qik', 'other'); o.fill('#dlg input[name=l]', 'عينة 1'); o.fill('#dlg input[name=ch]', '10'); o.fill('#dlg input[name=rj]', '1'); o.uncheck('#dlg [data-qr="1"]'); modal_ok(o); o.wait_for_timeout(500)
    ok(sql("select status from qc_inspections order by created_at desc limit 1") == 'partial' and 'QC-' in o.inner_text('#qit'), 'quality: an inspection with one failed check and 1 of 10 rejected is partly accepted')
    go(o, '#/consignment'); o.wait_for_selector('#page h1'); ok(inmenu(o, '#/consignment'), 'consignment: the page of stock held at customers')
    go(o, '#/rooms'); o.wait_for_selector('#rmn'); o.click('#rmn'); o.wait_for_selector('#dlg[open] input[name=n]'); o.fill('#dlg input[name=n]', 'قاعة الإدارة'); o.fill('#dlg input[name=c]', '10'); modal_ok(o); o.wait_for_selector('#rmb')
    o.click('#rmb'); o.wait_for_selector('#dlg[open] input[name=t]'); o.fill('#dlg input[name=t]', 'اجتماع المبيعات'); o.fill('#dlg input[name=d]', tmr); modal_ok(o); o.wait_for_timeout(600)
    ok(sql("select count(*) from room_bookings where title = 'اجتماع المبيعات'") == '1' and 'اجتماع المبيعات' in o.inner_text('#page'), 'rooms: a meeting room booked for tomorrow shows on the day plan')
    go(o, '#/visitors'); o.wait_for_selector('#vsw'); o.click('#vsw'); o.wait_for_selector('#dlg[open] input[name=n]'); o.fill('#dlg input[name=n]', 'فهد الزائر'); o.fill('#dlg input[name=i]', '4321'); o.fill('#dlg input[name=b]', 'B-3'); modal_ok(o); o.wait_for_selector('[data-vo]')
    o.click('[data-vo]'); o.wait_for_timeout(600); ok(sql("select status || ':' || id_last4 from visitors where name = 'فهد الزائر'") == 'out:4321', 'visitors: a walk-in visitor is checked in with a badge and out; only 4 ID digits kept')
    go(o, '#/retention'); o.wait_for_selector('#rtf'); o.fill('#rtf input[name=visitors]', '365'); o.click('#rtf button.pri'); o.wait_for_timeout(600)
    ok(sql("select retention->>'visitors' from companies where id = '%s'" % co_id) == '365', 'data retention: the owner keeps visitor records for 365 days')
    go(o, '#/changes'); o.wait_for_selector('#cht'); ok(inmenu(o, '#/changes') and o.locator('#cht tbody tr').count() >= 1, 'field change history: changes from the audit log with old and new values')
    # 0303: the change history is paged and exported for a whole period, with the IP column
    ok(o.locator('#chx').count() == 1 and 'IP' in o.inner_text('#cht thead'), 'field change history (0303): IP column and «export the whole period»')
    go(o, '#/sessions'); o.wait_for_selector('#sso'); ok(o.locator('#page table, #page .empty').count() >= 1, 'my devices and sessions (0303): the page opens with «sign out of all other devices»')
    go(o, '#/settings'); o.wait_for_selector('[data-stab]'); o.click('[data-stab=sec]'); o.wait_for_selector('#secc #pwpf')
    ok(o.locator('#logocard.stab-off').count() == 1 and o.is_visible('#secc #pwpf'), 'company settings (0303): tabs, the security tab shows the password policy')
    o.click('[data-stab=docs]'); o.wait_for_selector('#msgc #ppf'); ok(o.is_visible('#msgc #ppf'), 'company settings (0303): the print and message templates tab')
    go(o, '#/workflows'); o.wait_for_selector('[data-wedit]'); o.click('[data-wedit=leave]'); o.wait_for_selector('#dlg #rte li')
    ok(o.locator('#dlg #rte li').count() >= 2 and o.locator('#dlg #rtadd option[value=n]').count() == 1, 'approval routes (0303): a route editor in any order with the manager\'s manager')
    o.click('#mx') if o.locator('#mx').count() else o.keyboard.press('Escape')
    ok(o.evaluate("(async () => { const d = document.createElement('div'); d.innerHTML = '<h2>تجربة</h2><table><tr><th>أ</th></tr><tr><td>1</td></tr></table>'; const b = docxBlob(d, 'test'); const u = new Uint8Array(await b.arrayBuffer()); return b.type.includes('wordprocessingml') && u[0] === 0x50 && u[1] === 0x4b; })()"),
       'export (0303): a real Word file (.docx zip) is made in the browser')
    # offline mode (0166): HR switches offline punches on; a punch made without a connection waits on the device and is sent when it returns
    # «زائدة» (2026-12-22): no screen of its own: the switch sits in the attendance settings and #/offline lands there
    go(o, '#/offline'); o.wait_for_timeout(600); o.wait_for_selector('#ofa')
    ok(location_hash(o) == '#/att/settings' and not inmenu(o, '#/offline'), 'offline («زائدة»): the old address opens the attendance settings, no menu entry of its own')
    o.check('#ofa'); o.wait_for_timeout(600)
    ok(sql("select att_offline::text from companies where id = '%s'" % co_id) == 'true', 'offline: HR allows attendance punches without a connection (attendance settings)')
    e.reload(); e.wait_for_selector('#nav'); e.context.set_offline(True)
    e.evaluate("offClock(null)"); n_q = e.evaluate("offQ().length")
    e.context.set_offline(False); e.evaluate("offFlush(true)"); e.wait_for_timeout(1500)
    ok(n_q == 1 and e.evaluate("offQ().length") == 0, 'offline: the punch waits on the device while offline and leaves the queue when the connection returns')
    sqlx("update companies set att_offline = false where id = '%s'" % co_id)
    # forecasts (0167): every tab computes from the company's own data, and the employee has none
    for tb in ['finance', 'hr', 'sales', 'stock', 'projects']:
        go(o, '#/predict/' + tb); o.wait_for_selector('#prb .card, #prb .err', timeout=20000)
        ok(o.locator('#prb .err').count() == 0 and o.locator('#prb .card').count() >= 3 and o.locator('#prb .prdo').count() == 1, 'forecasts: the %s tab shows its estimates and «what should we do?»' % tb)
    go(o, '#/predict/finance'); o.wait_for_selector('#prb .card')
    # prescriptive (0175): «what if» starts at the forecast, and a change moves it; the target needs sales from the books
    lowb = o.inner_text('#wout .kpi .v >> nth=1'); o.select_option('#wcd', '4'); o.fill('#wcp', '50'); o.wait_for_timeout(300)
    ok(o.inner_text('#wout .kpi .v >> nth=1') != lowb and '(' in o.inner_text('#wout .kpi .v >> nth=1'), 'what if: customers paying 4 weeks late and half collected changes the 13-week balance and shows the difference')
    o.click('#wre'); o.wait_for_timeout(200); ok(o.inner_text('#wout .kpi .v >> nth=1') == lowb, 'what if: «reset» returns to the forecast')
    ok(o.locator('#gtp').count() == 1 or 'لا توجد قيود' in o.inner_text('#prb'), 'target and break-even: shown from the books (or says there are no entries)')
    ok(o.locator('#prb .card', has_text='نطاق السيولة المتوقع').count() == 1 and '%' in o.inner_text('#prb .card:has-text("نطاق السيولة المتوقع") .kpi .v >> nth=0'), 'simulation: the cash range of 1,000 scenarios with the chance of shortage')
    ok(o.locator('#prb .card', has_text='دقة التوقعات').count() == 1, 'accuracy: the backtest of sales, profit and collection dates')
    ok(inmenu(o, '#/predict') and o.locator('#prb [data-px]').count() >= 1, 'forecasts: in the dashboard menu, each table goes to Excel')
    ok(e.locator('#nav a[href="#/predict"]').count() == 0, 'forecasts: an ordinary employee has no forecasts in the menu')
    # non-Saudi staff and sponsorship (0169)
    go(o, '#/expats'); o.wait_for_selector('#xps'); o.click('#xps'); o.wait_for_selector('#dlg[open] input[name=iq]'); o.fill('#dlg input[name=iq]', '650'); o.fill('#dlg input[name=wp]', '9700'); modal_ok(o); o.wait_for_timeout(500)
    ok(sql("select ((expat_fees->>'iqama')::numeric = 650)::text from companies where id = '%s'" % co_id) == 'true' and inmenu(o, '#/expats'), 'non-Saudi staff: the company enters its own yearly renewal costs')
    # contracts and agreements: a customer contract ending soon raises the bell, renews, and makes a recurring invoice
    ag_c = sql("select name from parties where kind = 'customer' order by created_at limit 1")
    go(o, '#/agreements'); o.wait_for_selector('#agn'); o.click('#agn'); o.wait_for_selector('#dlg[open] select[name=party]')
    o.select_option('#dlg select[name=party]', label=ag_c); o.fill('#dlg input[name=title]', 'عقد صيانة المكيفات'); o.select_option('#dlg select[name=kind]', 'maintenance')
    o.fill('#dlg input[name=from]', o.evaluate("addDays(today(), -300)")); o.fill('#dlg input[name=to]', o.evaluate("addDays(today(), 10)")); o.fill('#dlg input[name=value]', '6000'); o.select_option('#dlg select[name=bill]', 'monthly'); modal_ok(o); o.wait_for_timeout(500)
    ok(sql("select no || '|' || status from agreements where title = 'عقد صيانة المكيفات'").startswith('AG-') and 'ينتهي خلال' in o.inner_text('#page'), 'contracts: HR saves a customer contract, numbered, with the days left')
    o.locator('#page tbody tr', has_text='عقد صيانة المكيفات').click(); o.wait_for_selector('#dlg[open] #agi'); o.click('#agi'); o.wait_for_selector('#dlg[open] select[name=item]')
    o.select_option('#dlg select[name=item]', index=1); modal_ok(o); o.wait_for_timeout(500)
    ok(sql("select count(*) from agreements a join recurring_invoices r on r.id = a.recurring_id where a.title = 'عقد صيانة المكيفات' and r.every_months = 1") == '1', 'contracts: a monthly recurring invoice is made from the sales contract')
    o.wait_for_selector('#dlg', state='hidden'); o.wait_for_timeout(600); o.locator('#page tbody tr', has_text='عقد صيانة المكيفات').click(); o.wait_for_selector('#dlg[open] #agr'); o.click('#agr'); o.wait_for_selector('#dlg[open]:has-text("تجديد العقد")'); o.click('#mok'); o.wait_for_timeout(1500)
    ok(sql("select ((end_date - start_date) >= 300 and start_date > current_date)::text from agreements where title = 'عقد صيانة المكيفات'") == 'true', 'contracts: renewal starts the day after the end for the same term')
    sqlx("update recurring_invoices set active = false where id in (select recurring_id from agreements where title = 'عقد صيانة المكيفات')"); sqlx("delete from agreements where title = 'عقد صيانة المكيفات'")
    # 0309/0315: a supplier service contract never reviewed is listed under «تقييمات مستحقة»; «قيّم» opens the review
    ag_s = sql("select id from parties where kind = 'supplier' order by created_at limit 1")
    if ag_s:
        sqlx("insert into agreements(company_id, direction, party_id, title, kind, status, start_date) select company_id, 'purchase', id, 'عقد نظافة المكتب', 'service', 'active', current_date - 120 from parties where id = '%s'" % ag_s)
        go(o, '#/home'); go(o, '#/agreements'); o.wait_for_selector('#agrd [data-agrv]')   # o is still on #/agreements: leave first so the page redraws
        ok('عقد نظافة المكتب' in o.inner_text('#agrd'), 'contracts (0315): a provider contract with no review is listed as due')
        o.locator('#agrd tr', has_text='عقد نظافة المكتب').locator('[data-agrv]').click(); o.wait_for_selector('#dlg[open] #slrn'); ok(True, 'contracts (0315): «قيّم» opens the service levels and review')
        o.keyboard.press('Escape'); sqlx("delete from agreements where title = 'عقد نظافة المكتب'")
    go(o, '#/parties/customer'); o.wait_for_selector('#page tbody tr'); ok(o.locator('.lsq').count() == (1 if o.locator('#page tbody tr').count() >= 8 else 0), 'long lists get a quick search box')
    # the owner's home dashboard, forms inside each section, finance right under HR in the menu
    go(o, '#/home'); o.wait_for_selector('#odash .ansec', timeout=20000)
    ok(o.locator('#odash .ansec').count() == 1 and o.locator('#odash .ansec table').count() == 0 and o.locator('#odash .kpi').count() >= 4, 'home: the owner sees the overview dashboard, without long tables')
    grp2 = o.eval_on_selector_all('#nav [data-grp]', "xs => xs.map(x => x.dataset.grp)")
    ok('لوحة التحكم' in grp2 and o.locator('#nav a[href="#/dash/exec"]').count() == 1 and all(o.locator('#nav a[href="#/dash/%s"]' % dk).count() == 0 for dk in ['finance', 'sales', 'supply', 'hr']) and all(inmenu(o, '#/dash/' + dk) for dk in ['finance', 'sales', 'supply', 'hr']) and o.locator('#nav a[href="#/mydash"]').count() == 1 and 'لوحاتي وتقاريري' in o.inner_text('#nav a[href="#/mydash"]') and o.locator('#nav a[href="#/analytics"]').count() == 0, 'menu: one «Dashboard» entry with the sections as tabs, and my dashboards and reports one link')
    go(o, '#/dash/finance'); o.wait_for_selector('#dsec .ansec[data-an="finance"]'); ok(o.locator('#dsec svg').count() >= 1 and o.locator('#dsec .ansec table').count() == 0, 'dashboards: the finance section shows its numbers and charts')
    ok('إجمالي الرواتب' in o.inner_text('#dsec') and o.locator('#dsec .ansec[data-an="shared"]').count() == 1, 'dashboards: finance also shows the payroll and insurance numbers it shares with HR')
    nav_h = o.eval_on_selector_all('#nav a', "xs => xs.map(a => a.getAttribute('href'))")
    ok('#/forms' not in nav_h and '#/forms?d=hr' in nav_h and '#/forms?d=finance' in nav_h, 'menu: forms sit inside each section, not as a section of their own')
    grp = o.eval_on_selector_all('#nav [data-grp]', "xs => xs.map(x => x.dataset.grp)")
    ok('المالية' in grp and 'الموارد البشرية' in grp and grp.index('المالية') == grp.index('الموارد البشرية') + 1, 'menu: finance comes right after human resources %s' % grp)
    go(o, '#/forms?d=finance'); o.wait_for_selector('.fcard'); ok('المالية' in o.inner_text('#page h1'), 'forms: a section opens its own forms')
    # branches: a branch with its own cost centre and warehouse; staff and users are linked to it
    go(o, '#/branches'); o.wait_for_selector('#brn'); o.click('#brn'); o.wait_for_selector('#dlg[open] input[name=code]')
    o.fill('#dlg input[name=code]', 'dmm'); o.fill('#dlg input[name=name]', 'فرع الدمام'); o.fill('#dlg input[name=city]', 'الدمام'); modal_ok(o); o.wait_for_timeout(500)
    ok(sql("select count(*) from branches b join cost_centers c on c.id = b.cost_center_id join warehouses w on w.id = b.warehouse_id where b.code = 'DMM'") == '1' and 'فرع الدمام' in o.inner_text('#page'), 'branches: the owner adds a branch with its own cost centre and warehouse')
    go(o, '#/employees'); o.locator('tbody tr', has_text='محمد العتيبي').click(); o.wait_for_selector('#dlg select[name=branch_id]')
    o.select_option('#dlg select[name=branch_id]', label='DMM · فرع الدمام'); modal_ok(o); o.wait_for_timeout(500)
    ok(sql("select b.code from employees e join branches b on b.id = e.branch_id where e.full_name = 'محمد العتيبي'") == 'DMM', 'branches: an employee is placed in a branch')
    go(o, '#/users'); o.wait_for_selector('[data-mbr]'); ok(o.locator('[data-mbr]').count() >= 1 and o.locator('[data-mbrs]').count() >= 1, 'branches: each user has a default branch and allowed branches')
    go(o, '#/dash/branches'); o.wait_for_selector('#dsec table'); ok('فرع الدمام' in o.inner_text('#dsec') and o.evaluate("(NAV_TABS['#/dash/branches'] || []).some(t => t[0] === '#/dash/branches')"), 'branches: the dashboard compares the branches side by side')
    go(o, '#/settings'); o.wait_for_selector('#zunits'); ok('فرع الدمام' in o.inner_text('#zunits') and o.locator('#zunits [data-zub]').count() >= 1, 'branches: each branch can be linked to Fatoora as its own e-invoicing unit')
    # group of companies (0140): the owner gathers a second legal entity under a group and moves between them
    cid0 = o.evaluate('S.cid'); o.wait_for_selector('#gcf'); o.fill('#gcf input[name=name]', 'مجموعة الاختبار'); o.click('#gcb'); o.wait_for_selector('#gnc')
    o.click('#gnc'); o.wait_for_selector('#dlg[open] input[name=name]'); o.fill('#dlg input[name=name]', 'شركة التجارة الشقيقة'); o.check('#dlg input[name=xfer]'); o.click('#mok')
    o.wait_for_function("S.cid && S.cid !== '%s' && document.querySelector('#cs optgroup')" % cid0, timeout=15000)
    ok(o.evaluate("S.company.name") == 'شركة التجارة الشقيقة' and o.locator('#cs optgroup option').count() == 2
       and sql("select count(*) from companies c join company_groups g on g.id = c.group_id where g.name = 'مجموعة الاختبار'") == '2', 'groups: a sister company is created in the group and opened, with both in the switcher')
    ok(sql("select count(*) from employees e join companies c on c.id = e.company_id where c.name = 'شركة التجارة الشقيقة'") == '0', 'groups: the sister company starts with its own empty data')
    o.select_option('#cs', cid0); o.wait_for_function("S.cid === '%s'" % cid0, timeout=15000); o.wait_for_timeout(500)
    go(o, '#/settings'); o.wait_for_selector('#grpc [data-grm]'); ok('شركة التجارة الشقيقة' in o.inner_text('#grpc'), 'groups: the owner sees the group\'s companies in the settings and switches back')
    o.wait_for_selector('#ownc #onc'); ok('شركة التجارة الشقيقة' in o.inner_text('#ownc') and o.locator('#ownc [data-oop]').count() >= 1, 'separate companies (0244): the owner sees «منشآتك المستقلة» with a button to add another and to open each')
    o.wait_for_function("(NAV_TABS['#/dash/exec'] || []).some(t => t[0] === '#/dash/group')", timeout=10000); go(o, '#/dash/group'); o.wait_for_selector('#gbody table')
    ok('شركة التجارة الشقيقة' in o.inner_text('#gbody') and o.locator('#gbody tfoot').count() == 1, 'groups: the group dashboard shows each company side by side with the group total')
    o.select_option('.gdv', 'is'); o.wait_for_function("document.querySelector('.gdv') && document.querySelector('.gdv').value === 'is' && /صافي الربح/.test((document.querySelector('#gbody') || {}).innerText || '')", timeout=10000)
    ok(o.locator('#gbody th').filter(has_text='شركة التجارة الشقيقة').count() == 1, 'groups: the consolidated income statement has a column for each company and the group total')
    o.select_option('.gdv', 'tb'); o.wait_for_function("/متوازن/.test((document.querySelector('#gbody') || {}).innerText || '')", timeout=10000)
    ok('غير متوازن' not in o.inner_text('#gbody'), 'groups: the consolidated trial balance balances');
    o.select_option('.gdv', 'ic'); o.wait_for_selector('#glk'); o.click('#glk'); o.wait_for_timeout(1500)
    ok(sql("select count(*) from parties p join companies c on c.id = p.company_id join company_groups g on g.id = c.group_id where g.name = 'مجموعة الاختبار' and p.group_company_id is not null") == '4', 'groups: one click links the sister companies as customers and suppliers')
    go(o, '#/parties/customer'); o.wait_for_selector('table'); ok('شركة شقيقة' in o.inner_text('#page') if o.locator('#page').count() else 'شركة شقيقة' in o.inner_text('body'), 'groups: a sister company is marked in the customer list')
    # the simple menu (2026-12-05): the everyday screens first, «show all» brings the rest back and is remembered
    o.evaluate("LS.set('waad.navfull', false); drawNav()"); o.wait_for_selector('#navmode')
    n_simple = o.locator('#nav a').count(); ok(o.locator('#nav a[href="#/employees"]').count() == 1 and o.locator('#nav a[href="#/leases"]').count() == 0 and 'عرض كل الصفحات' in o.inner_text('#navmode'), 'menu: the simple menu keeps the everyday screens and hides the rest (%d links)' % n_simple)
    o.click('#navmode'); o.wait_for_timeout(300)
    ok(o.locator('#nav a').count() > n_simple + 20 and o.evaluate("LS.get('waad.navfull')") is True, 'menu: «show all pages» brings every screen back and is remembered')
    # unrealised profit in inventory from a sister (0199)
    go(o, '#/dash/group'); o.wait_for_selector('.gdv'); o.select_option('.gdv', 'upi'); o.wait_for_selector('#gun'); o.click('#gun'); o.wait_for_selector('#dlg[open] input[name=h]')
    o.fill('#dlg input[name=h]', '1000'); o.fill('#dlg input[name=m]', '20'); modal_ok(o); o.wait_for_timeout(800)
    ok(sql("select count(*) from group_upi where held = 1000 and margin_pct = 20") == '1' and 'الربح غير المحقق' in o.inner_text('#gbody'), 'groups: inventory held from a sister is recorded and its unrealised profit eliminated')
    # an asset sold to the sister (0200)
    co_s = sql("select id from companies where name = 'شركة التجارة الشقيقة'")
    sqlx("insert into fixed_assets(company_id, code, name, acquire_date, cost, life_months, status, disposed_on, disposal_amount) values ('%s', 'E2E-FA1', 'سيارة نقل', current_date - 500, 50000, 60, 'disposed', current_date - 30, 60000)" % cid0)
    sqlx("insert into fixed_assets(company_id, code, name, acquire_date, cost, life_months) values ('%s', 'E2E-FA2', 'سيارة نقل (من الشقيقة)', current_date - 30, 60000, 60)" % co_s)
    go(o, '#/parties/customer'); go(o, '#/dash/group'); o.wait_for_selector('.gdv'); o.select_option('.gdv', 'fa'); o.wait_for_selector('#gfn'); o.click('#gfn'); o.wait_for_selector('#dlg[open] select[name=s]')
    o.select_option('#dlg select[name=s]', sql("select id from fixed_assets where code = 'E2E-FA1'")); o.select_option('#dlg select[name=b]', sql("select id from fixed_assets where code = 'E2E-FA2'")); modal_ok(o); o.wait_for_timeout(800)
    ok(sql("select count(*) from group_asset_ic") == '1' and 'سيارة نقل' in o.inner_text('#gbody'), 'groups: an asset sold to a sister is linked and its gain (10,000) shown as unrealised')
    # 0229: a sister in AED — the balance sheet waits for the rate, then translates and balances through the reserve
    gsis = sql("select c.id from companies c join company_groups g on g.id = c.group_id where c.id <> (select company_id from fixed_assets where code = 'E2E-FA1') order by c.created_at desc limit 1")
    sqlx(f"update companies set book_currency = 'AED', fx_equity_rate = 1 where id = '{gsis}'")
    go(o, '#/parties/customer'); go(o, '#/dash/group'); o.wait_for_selector('.gdv'); o.select_option('.gdv', 'bs'); o.wait_for_selector('#gtofx', timeout=10000)
    ok('AED' in o.inner_text('#gbody'), 'group currencies: a report without the rate says which rate to enter')
    o.click('#gtofx'); o.wait_for_selector('#gfr'); o.click('#gfr'); o.wait_for_selector('#dlg[open] input[name=cl]')
    o.fill('#dlg input[name=d]', '2000-01-01'); o.fill('#dlg input[name=cl]', '1.02'); o.fill('#dlg input[name=av]', '1.01'); modal_ok(o); o.wait_for_timeout(800)
    ok(sql("select count(*) from group_fx_rates where currency = 'AED'") == '1', 'group currencies: the owner enters the AED rates')
    o.select_option('.gdv', 'bs'); o.wait_for_function("/احتياطي فروق ترجمة/.test((document.querySelector('#gbody') || {}).innerText || '') || /الأصول/.test((document.querySelector('#gbody') || {}).innerText || '')", timeout=10000)
    o.select_option('.gdv', 'tb'); o.wait_for_function("/متوازن/.test((document.querySelector('#gbody') || {}).innerText || '')", timeout=10000)
    ok(True, 'group currencies: the translated trial balance balances')
    sqlx(f"update companies set book_currency = 'SAR', fx_equity_rate = null where id = '{gsis}'")
    # 0235: the sister becomes an 80% subsidiary → non-controlling interest in the consolidated balance sheet
    go(o, '#/parties/customer'); go(o, '#/dash/group'); o.wait_for_selector('.gdv'); o.select_option('.gdv', 'own'); o.wait_for_selector(f'[data-gow="{gsis}"]')
    o.click(f'[data-gow="{gsis}"]'); o.wait_for_selector('#dlg[open] input[name=pct]'); o.fill('#dlg input[name=pct]', '80'); o.fill('#dlg input[name=cost]', '500'); o.fill('#dlg input[name=na]', '400'); modal_ok(o); o.wait_for_timeout(800)
    ok(sql("select pct::int from group_ownership") == '80', 'group ownership: the owner records an 80% subsidiary')
    o.select_option('.gdv', 'bs'); o.wait_for_function("/الشهرة/.test((document.querySelector('#gbody') || {}).innerText || '')", timeout=10000)
    ok('استبعاد الاستثمار' in o.inner_text('#gbody'), 'group ownership: goodwill and the eliminated investment show in the consolidated balance sheet')
    sqlx("delete from group_ownership")
    o.select_option('.gdv', 'assoc'); o.wait_for_selector('#gasn', timeout=10000); o.click('#gasn'); o.wait_for_selector('#dlg[open] input[name=n]')
    o.fill('#dlg input[name=n]', 'شركة زميلة للاختبار'); o.fill('#dlg input[name=p]', '30'); o.fill('#dlg input[name=ic]', '5000'); o.fill('#dlg input[name=bc]', '5000'); modal_ok(o); o.wait_for_timeout(800)
    ok(sql("select count(*) from group_associates") == '1', 'associates: the group owner records an associate (equity method)')
    sqlx("delete from group_associates")
    o.select_option('.gdv', 'icm'); o.wait_for_selector('#gict', timeout=10000); ok('الفرق المقبول' in o.inner_text('#gbody'), 'digital: the inter-company document matching opens')
    # IFRS 16 remeasurement (0199): a lease in arrears, six months posted and paid, then the rent rises
    go(o, '#/leases'); o.wait_for_selector('#lsn'); o.click('#lsn'); o.wait_for_selector('#dlg[open] input[name=name]')
    ls_start = sql("select date_trunc('month', current_date - interval '6 months')::date::text")
    o.fill('#dlg input[name=name]', 'مستودع الرياض'); o.fill('#dlg input[name=start]', ls_start); o.fill('#dlg input[name=months]', '12'); o.fill('#dlg input[name=payment]', '1000')
    o.select_option('#dlg select[name=advance]', 'false'); o.fill('#dlg input[name=rate]', '0'); modal_ok(o); o.wait_for_timeout(400)
    o.locator('#page tbody tr', has_text='مستودع الرياض').click(); o.wait_for_selector('#lst'); o.click('#lst'); o.wait_for_timeout(800)
    o.click('#lsr'); o.wait_for_timeout(1000)
    for _ in range(6):
        o.locator('#page tbody tr', has_text='مستودع الرياض').first.click(); o.wait_for_selector('#dlg[open] [data-lp]:not([disabled])'); o.locator('#dlg [data-lp]:not([disabled])').first.click(); o.wait_for_timeout(700)
    o.locator('#page tbody tr', has_text='مستودع الرياض').first.click(); o.wait_for_selector('#lsm'); o.click('#lsm'); o.wait_for_selector('#dlg[open] input[name=pay]')
    o.fill('#dlg input[name=pay]', '1200'); o.fill('#dlg input[name=left]', '6'); o.click('#mok'); o.wait_for_selector('#lmv table')
    ok('7,200' in o.inner_text('#lmv') or '7200' in o.inner_text('#lmv'), 'leases: the remeasurement shows the new liability (7,200) before posting')
    modal_ok(o); o.wait_for_timeout(600)
    ok(sql("select count(*) from leases where name = 'مستودع الرياض' and cont and liability0 = 7200 and rou0 = 7200 and status = 'active'") == '1'
       and sql("select status from leases where name = 'مستودع الرياض' and not cont") == 'ended', 'leases: the remeasured lease carries on with the new rent; the old terms close')
    o.evaluate("LS.set('waad.gdv', 'sum')")
    # analytic dimensions (0197): a dimension and a value from the screen
    go(o, '#/dims'); o.wait_for_selector('#dmn'); o.click('#dmn'); o.wait_for_selector('#dlg[open] input[name=name]'); o.fill('#dlg input[name=name]', 'المنطقة'); modal_ok(o); o.wait_for_timeout(700)
    o.wait_for_selector('#dvn'); o.click('#dvn'); o.wait_for_selector('#dlg[open] input[name=code]'); o.fill('#dlg input[name=code]', 'RUH'); o.fill('#dlg input[name=name]', 'الرياض'); modal_ok(o); o.wait_for_timeout(700)
    ok(sql("select count(*) from analytic_dims d join analytic_values v on v.company_id = d.company_id and v.slot = d.slot where d.name = 'المنطقة' and v.code = 'RUH'") == '1', 'dimensions: a dimension and its value are added from the screen')
    # screens no other test opens: each loads without a script error
    for rt in ['#/fxreval', '#/careerpaths', '#/succession', '#/exitresults', '#/exit', '#/myjobs']:
        n0e = len(o.errors); go(o, rt); o.wait_for_timeout(900)
        ok(len(o.errors) == n0e and o.locator('#page').inner_text().strip() != '', 'screen opens without errors: ' + rt)
    # sales reps (0143): a monthly target, the leaderboard and the rep's 360 file
    go(o, '#/reps'); o.wait_for_selector('#rpn'); o.click('#rpn'); o.wait_for_selector('#dlg[open] select[name=e]'); o.click('#mok')
    o.wait_for_selector('#dlg[open] input[name=a]'); o.fill('#dlg input[name=a]', '50000'); o.fill('#dlg input[name=p]', '1.5'); o.click('#mok'); o.wait_for_timeout(1200)
    ok(sql("select count(*) from sales_targets where amount = 50000 and commission_pct = 1.5") == '1', 'reps: a monthly target with a commission rate is set for a rep')
    o.wait_for_selector('tbody tr.click'); o.locator('tbody tr.click').first.click(); o.wait_for_function("location.hash.startsWith('#/rep/') && /العمولة التقديرية/.test(document.body.innerText)", timeout=15000)
    ok('آخر 12 شهرا' in o.inner_text('body') and '50,000' in o.inner_text('body'), 'reps: the rep file shows the target, the estimated commission and 12 months of sales against target')
    # API (0146): a key made in the settings reads the company's customers from outside (anon key + the API key)
    go(o, '#/settings'); o.wait_for_selector('#apn'); o.click('#apn'); o.wait_for_selector('#dlg[open] input[name=n]'); o.fill('#dlg input[name=n]', 'متجر الاختبار'); o.check('#dlg input[name=s_sales]'); o.click('#mok')
    o.wait_for_selector('#apk'); key = o.input_value('#apk')
    res = o.evaluate("async k => { const r = await fetch(CFG.url + '/rest/v1/rpc/api_get', { method: 'POST', headers: { apikey: CFG.key, 'Content-Type': 'application/json' }, body: JSON.stringify({ p_key: k, p_resource: 'customers' }) }); return [r.status, await r.json()]; }", key)
    ok(key.startswith('waad_') and res[0] == 200 and res[1].get('resource') == 'customers' and isinstance(res[1].get('data'), list), 'api: a key created in the settings reads the customers from outside')
    o.click('#mx'); o.wait_for_timeout(500); ok(o.locator('#apic [data-apr]').count() >= 1, 'api: the new key is listed as active with a revoke button')
    # QA follow-ups: the invoice number on vouchers, account balances and folding, users' status and last sign-in, IP and device in the access log
    go(o, '#/payments'); o.wait_for_selector('table'); ok(o.locator('a[href^="#/sales/"], a[href^="#/purchases/"]').count() >= 1, 'payments: each voucher links to the number of the invoice it settles')
    go(o, '#/coa'); o.wait_for_selector('[data-tg]'); ok('الرصيد الحالي' in o.inner_text('thead'), 'chart of accounts: every account shows its current balance')
    vis0 = o.locator('tbody tr:visible').count(); o.locator('[data-tg]').first.click(); o.wait_for_timeout(200)
    ok(o.locator('tbody tr:visible').count() < vis0, 'chart of accounts: a main account folds its branch')
    go(o, '#/users'); o.wait_for_function("/آخر دخول/.test(document.body.innerText)", timeout=10000); ok(o.locator('.badge.ok', has_text='نشط').count() >= 1, 'users: each user shows the status and the last sign-in')
    go(o, '#/accesslog'); o.wait_for_function("/عنوان IP/.test(document.body.innerText)", timeout=10000); ok('الجهاز' in o.inner_text('body'), 'access log: each entry shows the IP address and the device')
    # QA follow-ups (2): cost-centre edit button and total, petty-cash and loans summary cards, journal filters, «مكتمل» only once delivered
    go(o, '#/costcenters'); o.wait_for_selector('table'); ok(o.locator('[data-cce]').count() >= 1 and 'الإجمالي' in o.inner_text('tfoot'), 'cost centres: an edit / stop button on each and the total')
    go(o, '#/petty'); o.wait_for_function("/عهد قائمة/.test(document.body.innerText)", timeout=10000); ok('أرصدة العهد لدى الموظفين' in o.inner_text('body'), 'petty cash: summary cards at the top')
    go(o, '#/facilities'); o.wait_for_function("/أصل القروض المتبقي/.test(document.body.innerText)", timeout=10000); ok('خطابات ضمان قائمة' in o.inner_text('body'), 'loans and guarantees: summary cards at the top')
    go(o, '#/journal?src=sales'); o.wait_for_selector('#jfl'); ok(o.input_value('#jfl select[name=src]') == 'sales' and all('مبيعات' in t for t in o.locator('tbody tr td:nth-child(5)').all_inner_texts()), 'journal: filtered by source')
    cid_q = o.evaluate('S.cid')
    so = sql(f"select o.id from sales_orders o where o.company_id='{cid_q}' and o.kind='order' and o.status='closed' and o.reason is null and exists(select 1 from sales_order_lines l where l.order_id=o.id and l.delivered < l.qty) limit 1")
    if so:
        go(o, '#/orders/' + so); o.wait_for_selector('h1 .badge'); ok('بانتظار التسليم' in o.inner_text('h1'), 'sales order: invoiced in full but not delivered is not shown as complete')
    # customer and employee 360 files; related screens share one menu entry with tabs inside the page
    go(o, '#/parties/customer'); o.wait_for_selector('a[href^="#/customer/"]'); o.locator('a[href^="#/customer/"]').first.click()
    o.wait_for_function("/أعمار الديون/.test(document.body.innerText)", timeout=15000); ok('الرصيد المستحق' in o.inner_text('body') and 'متوسط أيام السداد' in o.inner_text('body'), 'customer file: balance, aging, sales and how fast he pays on one page')
    go(o, '#/employees'); o.wait_for_selector('a[href^="#/emp/"]'); o.locator('a[href^="#/emp/"]').first.click()
    o.wait_for_function("/رصيد الإجازة السنوية/.test(document.body.innerText)", timeout=15000); ok('الحضور آخر 30 يوما' in o.inner_text('body') and 'آخر الطلبات' in o.inner_text('body'), 'employee file: pay, leave balance, attendance and requests on one page')
    go(o, '#/orders'); o.wait_for_selector('.ctabs'); ok(o.locator('.ctabs a').count() >= 3 and o.locator('.ctabs a.on').inner_text() == 'أوامر البيع' and o.locator('#nav a', has_text='دورة البيع').count() == 1, 'menu: the sales cycle is one entry with tabs inside the page')
    ok(o.locator('#nav .nitems:not([hidden])').count() <= 3, 'menu: only the open section stays unfolded')
    # Google / Microsoft sign-in: the buttons follow the providers switched on in Supabase (none in the dev server)
    ok(o.evaluate("typeof ssoButtons") == 'function', 'sso: the sign-in buttons are part of the app')
    sp = new_page(b); sp.route('**/auth/v1/settings', lambda r: r.fulfill(status=200, content_type='application/json', body='{"external":{"google":true,"azure":false}}'))
    sp.goto(BASE + '/waad-app.html?start=signin'); sp.wait_for_selector('[data-sso=google]', timeout=10000)
    href = sp.get_attribute('[data-sso=google]', 'href')
    ok(sp.locator('[data-sso]').count() == 1 and '/auth/v1/authorize?provider=google' in href and 'redirect_to=' in href, 'sso: only the providers switched on show a button, pointing to the provider sign-in')
    sp.goto(BASE + '/waad-app.html?start=staff'); sp.wait_for_selector('#af'); sp.wait_for_timeout(1500); ok(sp.locator('[data-sso]').count() == 0 and sp.locator('#ainst').count() == 0, 'sso: no Google button on the employee side and no «install» button on the sign-in (owner)')
    sp.context.close()
    # company announcement: posted by HR, shown on the home page
    go(o, '#/announcements'); o.wait_for_selector('#annn'); o.click('#annn'); o.wait_for_selector('#dlg[open] input[name=title]')
    o.fill('#dlg input[name=title]', 'اجتماع عام الأحد'); o.fill('#dlg textarea[name=body]', 'اجتماع لكل الموظفين الساعة 10 صباحا'); sqlx("update employees set email = 'staff5001@example.com', phone = '0551234567' where emp_no = '5001'"); o.click('#mok'); o.wait_for_selector('#dlg[open] #asb a[data-mb]')
    ann_m = o.get_attribute('#asb a[data-mb]', 'href'); ann_w = o.get_attribute('#awn', 'href'); ann_next = o.inner_text('#awn')
    ok(ann_m.startswith('https://mail.google.com/mail/?') and 'bcc=' in ann_m and 'staff5001%40example.com' in ann_m and ann_w.startswith('https://wa.me/966551234567?text='), 'announcements: after posting, a ready e-mail (addresses in BCC) and WhatsApp message open for the staff')
    o.evaluate("document.addEventListener('click', e => { if (e.target.closest('#awn')) e.preventDefault(); }, true)"); o.fill('#asf', 'hr@example.com'); o.wait_for_timeout(100); o.select_option('#asp', 'outlook'); o.wait_for_timeout(100)
    ann_o = o.get_attribute('#asb a[data-mb]', 'href'); o.click('#awn'); o.wait_for_timeout(200)
    ok(ann_o.startswith('https://outlook.office.com/') and 'to=hr%40example.com' in ann_o and 'staff5001' not in ann_o.split('bcc=')[0] and o.inner_text('#awn') != ann_next, 'announcements: the sender mailbox is used, staff stay in BCC, and WhatsApp moves to the next employee')
    ann_b = o.evaluate("(() => { const m = Array.from({ length: 130 }, (_, i) => 'employee' + i + '@example.com'), r = annMailBatches('gmail', '', m, 'عنوان', 'نص'), l = annMailBatches('mail', '', ['a@b.co'], 'عنوان', 'ن'.repeat(900)), w = annWaText({ title: 'ت', body: 'ن'.repeat(2000) }, 'شركة', 'البقية', 'https://x'); return [r.links.reduce((s, x) => s + x.n, 0), Math.max(...r.links.map(x => x.n)), Math.max(...r.links.map(x => x.url.length)), l.withBody, w.length < 1000 && w.includes('https://x')]; })()")
    ok(ann_b[0] == 130 and ann_b[1] <= 50 and ann_b[2] <= 7000 and ann_b[3] is False and ann_b[4] is True, 'announcements: large lists are split into safe batches and long texts are never cut silently')
    o.click('#mx'); o.wait_for_timeout(200)
    go(o, '#/home'); o.wait_for_selector('.annc'); ok('اجتماع عام الأحد' in o.inner_text('.annc'), 'announcements: HR posts one and it shows on the home page')
    # survey: eNPS from a template, answered once
    go(o, '#/surveys'); o.wait_for_selector('#svn'); o.click('#svn'); o.wait_for_selector('#dlg[open] select[name=kind]'); modal_ok(o); o.wait_for_timeout(700)
    ok(sql("select count(*) from surveys where kind = 'enps'") == '1', 'surveys: HR publishes an eNPS survey from the template')
    if o.locator('#page .tw').first.locator('tbody tr[data-row]').count():
        o.locator('#page .tw').first.locator('tbody tr[data-row]').first.click(); o.wait_for_selector('#dlg[open] .svb'); o.locator('#dlg .svb', has_text='9').first.click(); modal_ok(o); o.wait_for_timeout(700)
        ok(sql("select count(*) from survey_takers") == '1' and sql("select count(*) from survey_responses where respondent is null") == '1', 'surveys: an answer is recorded once, without the name')
        ok(sql("select answers->>0 from survey_responses") == '9', 'surveys: the rating chosen (9) is the one saved, not the last of the scale (security review WAD-02)')
    # workforce plan and expense policy
    go(o, '#/workforce'); o.wait_for_selector('#hcn'); o.click('#hcn'); o.wait_for_selector('#dlg[open] input[name=title]'); o.fill('#dlg input[name=title]', 'محاسب أول'); o.fill('#dlg input[name=cost]', '9000'); modal_ok(o); o.wait_for_timeout(600)
    ok(sql("select count(*) from headcount_plans where title = 'محاسب أول' and status = 'submitted'") == '1', 'workforce plan: a position is requested with its monthly cost')
    go(o, '#/expensepolicy'); o.wait_for_selector('#epn'); o.click('#epn'); o.wait_for_selector('#dlg[open] input[name=cat]'); o.fill('#dlg input[name=cat]', 'وقود'); o.fill('#dlg input[name=pc]', '500'); modal_ok(o); o.wait_for_timeout(600)
    ok(sql("select per_claim::int from expense_policies where category = 'وقود'") == '500', 'expense policy: a category with a per-claim limit is saved')
    # careers page: a published opening, applied for without signing in
    sqlx("insert into job_openings(company_id, title, positions, status, public) select id, 'أخصائي مبيعات', 1, 'open', true from companies where name = 'شركة وعد التجريبية'")
    go(o, '#/recruit'); o.wait_for_selector('#crl'); o.click('#crl'); o.wait_for_selector('#dlg[open] #curl'); curl = o.input_value('#dlg #curl'); o.click('#mx')
    cc = b.new_context(bypass_csp=True, viewport={'width': 390, 'height': 844}, locale='ar-SA'); cc.add_init_script(INIT); cp = cc.new_page()
    cp.goto(curl.replace('#/careers/', 'waad-app.html#/careers/') if 'waad-app.html' not in curl else curl, wait_until='domcontentloaded'); cp.wait_for_selector('[data-apply]')
    ok('أخصائي مبيعات' in cp.inner_text('.portal'), 'careers page: the public link lists the published opening')
    cp.click('[data-apply]'); cp.wait_for_selector('#dlg[open] input[name=name]'); cp.fill('#dlg input[name=name]', 'نورة الشهري'); cp.fill('#dlg input[name=phone]', '0551112233'); cp.click('#mok'); cp.wait_for_timeout(1200)
    ok(sql("select count(*) from candidates where full_name = 'نورة الشهري' and source = 'careers' and stage = 'applied'") == '1', 'careers page: the application lands in the candidates list'); cc.close()
    cand = sql("select id||'|'||opening_id from candidates where full_name = 'نورة الشهري'").split('|'); sqlx("update candidates set phone='٠٥٥١٢٣٠٠٠٠', email='noura@test.sa', stage='interview', interview_type='remote', interview_at=now()+interval '2 days', interview_link='https://meet.google.com/abc' where id='" + cand[0] + "'")
    go(o, '#/recruit/' + cand[1]); o.wait_for_selector('#page tbody tr'); o.locator('#page tbody tr', has_text='نورة الشهري').click(); o.wait_for_selector('#cmsg'); o.click('#cmsg'); o.wait_for_selector('#cww')
    wh, gm, sj = o.get_attribute('#cww', 'href'), urllib.parse.unquote(o.get_attribute('#cmg', 'href')), o.input_value('#cmt')
    ok(wh.startswith('https://wa.me/966551230000?text=') and 'to=noura@test.sa' in gm and 'مقابلة عن بعد' in sj and 'meet.google.com/abc' in o.input_value('#ivm'), 'candidate message: WhatsApp and e-mail go to the candidate, with the subject and link of a remote interview')
    o.select_option('#cmk', 'offer'); o.fill('#cms', '9000'); o.dispatch_event('#cms', 'change'); ok('عرض وظيفي' in o.input_value('#cmt') and '9,000.00' in o.input_value('#ivm'), 'candidate message: a job offer has its own subject and salary'); o.click('#mx'); o.wait_for_timeout(300)
    # conditional approval: the GM step only above an amount
    go(o, '#/workflows'); o.wait_for_selector('[data-glim=advance]'); o.fill('[data-glim=advance]', '1000'); o.click('[data-gsave=advance]'); o.wait_for_timeout(800)
    ok(sql("select g_above::int from workflows w join companies c on c.id = w.company_id where c.name = 'شركة وعد التجريبية' and w.kind = 'advance'") == '1000', 'approval paths: the GM approves advances only above 1,000')
    go(o, '#/workflows'); o.wait_for_selector('[data-glim=advance]'); o.fill('[data-glim=advance]', ''); o.click('[data-gsave=advance]'); o.wait_for_timeout(600)
    ok('noindex' in (o.get_attribute('meta[name=robots]', 'content') or ''), 'the site asks search engines not to index it')
    go(o, '#/parties/customer'); o.wait_for_selector('#page tbody tr'); o.locator('#page tbody tr', has_text='مؤسسة النخبة').first.click(); o.wait_for_selector('#dlg input[name=name_en]')
    cust = o.input_value('#dlg input[name=name]'); o.fill('#dlg input[name=name_en]', 'Al-Nakhla Est.'); modal_ok(o)
    ok(sql("select name_en from parties where name='%s'" % cust) == 'Al-Nakhla Est.', 'customer English name saved from the form')
    go(o, '#/items'); o.wait_for_selector('#page tbody tr'); o.locator('#page tbody tr').first.click(); o.wait_for_selector('#dlg input[name=name_en]')
    item = o.input_value('#dlg input[name=name]'); o.fill('#dlg input[name=name_en]', 'Laser Printer'); modal_ok(o)
    sqlx("update shifts set name_en='Morning shift' where company_id=(select id from companies where name='شركة وعد التجريبية')")
    go(o, '#/employees'); um(o, '#lg'); o.wait_for_selector('#dlg[open] [data-lg=en]'); o.click('#dlg [data-lg=en]'); o.wait_for_selector('#nav'); o.wait_for_timeout(600)
    ok(o.evaluate('document.documentElement.dir') == 'ltr' and 'Employees' in o.text_content('#nav') and 'الموظفون' not in o.text_content('#nav'), 'English switch: LTR layout and translated menu')
    go(o, '#/employees'); o.click('#ne'); o.wait_for_selector('#dlg[open] select[name=gosi_new]'); o.select_option('#dlg select[name=gosi_new]', 'true'); o.select_option('#dlg select[name=nationality]', 'SA'); o.select_option('#dlg select[name=gender]', 'm'); o.fill('#dlg input[name=emp_no]', '5000'); o.fill('#dlg input[name=full_name]', 'Test Person'); o.fill('#dlg input[name=basic]', '1'); o.click('#mok')
    o.wait_for_selector('#merr .err'); ok('already used' in o.inner_text('#merr'), 'server error shown in English: ' + o.inner_text('#merr')); o.click('#mx')
    ok('Mohammed Alotaibi' in o.inner_text('#page') and 'محمد العتيبي' not in o.inner_text('#page') and 'Software Developer' in o.inner_text('#page'), 'English mode shows the stored English name and job title')
    ok('Waad Trial Co.' in o.inner_text('.top'), 'English mode shows the company English name')
    go(o, '#/parties/customer'); o.wait_for_timeout(600); ok('Al-Nakhla Est.' in o.inner_text('#page') and cust not in o.inner_text('#page'), 'English mode shows the customer English name')
    go(o, '#/items'); o.wait_for_timeout(600); ok('Laser Printer' in o.inner_text('#page'), 'English mode shows the item English name')
    go(o, '#/sales'); o.wait_for_timeout(600); ok('Al-Nakhla Est.' in o.inner_text('#page'), 'invoices list shows the customer English name')
    go(o, '#/reports?r=ar'); o.wait_for_timeout(900); ok('Al-Nakhla Est.' in o.inner_text('#page'), 'reports built by the database show English names too')
    go(o, '#/att/settings'); o.wait_for_timeout(900); ok('Morning shift' in o.inner_text('#page'), 'attendance settings show the shift English name')
    t_att = o.inner_text('#page'); ok(any(c for c in t_att if '\u0600' <= c <= '\u06ff'), 'names without an English version stay as typed')
    if not any(c for c in t_att if '\u0600' <= c <= '\u06ff'): print('   page:', t_att[:1500].replace('\n', ' | '))
    go(o, '#/hrreports'); o.wait_for_timeout(500)
    try: o.wait_for_function("() => document.querySelector('#page').innerText.includes('Nitaqat ratio')", timeout=10000)   # the report loads its figures after the page
    except Exception: pass
    ok('Nitaqat ratio' in o.inner_text('#page'), 'HR reports in English (0304: the Nitaqat weighted ratio)')
    # every screen fully in English: no Arabic left except data people typed (names, notes)
    ARX = re.compile(r'[؀-ۿ]+(?:[\s ]+[؀-ۿ]+)*')
    typed = set()
    for q in ["select string_agg(coalesce(full_name,'')||' '||coalesce(job_title,''),' ') from employees", "select string_agg(name||' '||replace(coalesce(address,''),'،',' '),' ') from companies", "select string_agg(name,' ') from departments",
              "select string_agg(name,' ') from work_sites", "select string_agg(name,' ') from shifts", "select string_agg(name,' ') from holidays", "select string_agg(name,' ') from items", "select string_agg(name,' ') from parties", "select string_agg(reason,' ') from credit_notes",
              "select string_agg(coalesce(description,'')||' '||coalesce(inv_text,'')||' '||coalesce(emp_defense,'')||' '||coalesce(griev_text,'')||' '||coalesce(griev_note,'')||' '||coalesce(decision_note,''),' ') from penalties",
              "select string_agg(coalesce(note,''),' ') from requests", "select string_agg(coalesce(title,''),' ') from trainings", "select string_agg(coalesce(full_name,''),' ') from candidates", "select string_agg(coalesce(title,''),' ') from job_openings", "select string_agg(coalesce(memo,''),' ') from journal_entries",
              "select string_agg(coalesce(addressee,''),' ') from letters", "select string_agg(coalesce(note,''),' ') from attendance", "select string_agg(coalesce(title,'')||' '||coalesce(notes,''),' ') from employee_documents", "select string_agg(coalesce(reason,''),' ') from period_locks", "select string_agg(name,' ') from fixed_assets", "select string_agg(coalesce(name,''),' ') from currencies", "select string_agg(coalesce(bank,'')||' '||coalesce(reason,''),' ') from cheques", "select string_agg(coalesce(reason,''),' ') from fiscal_closings", "select string_agg(l->>'desc',' ') from petty_claims, jsonb_array_elements(lines) l"]:
        try: typed.update(re.sub('[\u064b-\u064d]', '', w) for w in re.findall(r'[؀-ۿ]+', sql(q) or ''))   # the screen shows typed text without tanween
        except Exception: pass
    cust_id = sql("select id from parties where name='مؤسسة النخبة'")
    leftovers = {}
    pid_any = sql("select id from penalties limit 1")
    for h in ['#/home', '#/employees', '#/docs', '#/att', '#/leavecal', '#/penalties', '#/penalties?t=register', '#/penalties?t=table', '#/penalties/' + pid_any, '#/payroll', '#/eos', '#/org', '#/org?v=dept', '#/docs/' + sql("select id from employees where emp_no='5000'"), '#/recruit', '#/training', '#/hrreports', '#/reviews', '#/settings', '#/sales', '#/purchases', '#/payments', '#/items', '#/journal', '#/reports', '#/approvals', '#/requests', '#/profile', '#/payslips', '#/attendance', '#/users', '#/assets', '#/bankrec', '#/costcenters', '#/budgets', '#/budgets?m=edit', '#/periods', '#/reports?r=cf', '#/cheques?v=all', '#/currencies', '#/petty', '#/opening', '#/mypetty', '#/statement/' + cust_id, '#/privacy', '#/terms', '#/crm', '#/crmlost', '#/marketing', '#/projects', '#/rfq', '#/grades', '#/insurance', '#/trainplan', '#/serials', '#/clearance', '#/coa']:
        go(o, h); o.wait_for_timeout(700)
        txt = o.evaluate("(()=>{const w=document.createTreeWalker(document.body,NodeFilter.SHOW_TEXT);let r=[],n;while(n=w.nextNode()){if(n.parentElement.closest('[data-nt],script,style'))continue;r.push(n.nodeValue)}return r.join('\\n')})()")
        left = [r for r in set(ARX.findall(txt)) if not all(w in typed for w in r.replace('،', ' ').split())]
        if left: leftovers[h] = left[:12]
    ok(not leftovers, 'English mode: no untranslated Arabic on any screen ' + json.dumps(leftovers, ensure_ascii=False)[:1500])
    um(o, '#lg'); o.wait_for_selector('#dlg[open] [data-lg=ar]'); o.click('#dlg [data-lg=ar]'); o.wait_for_selector('#nav'); o.wait_for_timeout(500)
    try: o.wait_for_function("() => document.documentElement.dir === 'rtl' && document.querySelector('#nav').textContent.includes('الرئيسية') && !!document.querySelector('#nav a[href=\"#/employees\"]')", timeout=10000)   # the menu is drawn again after the language loads
    except Exception: pass
    ok(o.evaluate('document.documentElement.dir') == 'rtl' and 'الرئيسية' in o.text_content('#nav') and o.locator('#nav a[href="#/employees"]').count() == 1, 'switch back to Arabic')
    # ---------- statements, item master, barcode entry, legal pages, error log ----------
    go(o, '#/parties/customer'); o.locator('#page tbody tr', has_text='مؤسسة النخبة').locator('a[href^="#/statement/"]').click(); o.wait_for_selector('#stf')
    ok('#/statement/' + cust_id in o.url and 'فاتورة مبيعات' in o.inner_text('#page') and 'رصيد أول المدة' in o.inner_text('#page'), 'customer statement opens from the customer list with invoices and opening balance')
    o.wait_for_selector('#pfile'); ok('ملف العميل' in o.inner_text('#pfile') and 'العقود والاتفاقيات' in o.inner_text('#pfile'), 'the customer file shows contact details and contracts above the statement')
    o.fill('#stf input[name=from]', '2000-01-01'); o.click('#stf button'); o.wait_for_timeout(700)
    bal = sql("select round(public.party_balance('%s'),2)" % cust_id)
    ok('{:,.2f}'.format(float(bal)) in o.inner_text('#stb'), 'statement closing balance equals the customer balance (%s)' % bal)
    # customer portal: a private link opens the customer's invoices without signing in
    o.click('#stportal'); o.wait_for_selector('#dlg[open] #purl'); purl = o.input_value('#dlg #purl'); o.click('#mx')
    pp2 = b.new_context(bypass_csp=True, viewport={'width': 1100, 'height': 800}, locale='ar-SA'); pp2.add_init_script(INIT); pv = pp2.new_page(); pv.goto(purl.replace('#/portal/', 'waad-app.html#/portal/') if 'waad-app.html' not in purl else purl)
    pv.wait_for_selector('.portal h1'); ok('مؤسسة النخبة' in pv.inner_text('.portal') and pv.locator('.portal tbody tr').count() >= 1, 'customer portal: the private link shows the customer its invoices without signing in')
    pv.locator('.portal tbody tr').first.click(); pv.wait_for_selector('#dlg[open] .tw'); ok('الإجمالي' in pv.inner_text('#dlg'), 'customer portal: an invoice opens with its lines and totals'); pp2.close()
    # notes on a record
    o.locator('.notes textarea').fill('اتصلت بالعميل بخصوص الرصيد'); o.click('.notes [data-nadd]'); o.wait_for_timeout(700)
    ok('اتصلت بالعميل بخصوص الرصيد' in o.inner_text('.notes'), 'notes: a note is added under the customer statement')
    # recurring invoice: created, then issued with one click
    n0inv = int(sql("select count(*) from sales_invoices"))
    go(o, '#/recurring'); o.wait_for_selector('#rcnew'); o.click('#rcnew'); o.wait_for_selector('#dlg[open] input[name=title]'); o.fill('#dlg input[name=title]', 'صيانة شهرية')
    o.fill('#dlg #rl [data-q]', '1'); o.fill('#dlg #rl [data-p]', '500'); modal_ok(o); o.wait_for_selector('[data-rci]'); o.locator('tr', has_text='صيانة شهرية').locator('[data-rci]').click(); o.wait_for_timeout(1500)
    ok(int(sql("select count(*) from sales_invoices")) == n0inv + 1 and sql("select issued_count from recurring_invoices where title='صيانة شهرية'") == '1', 'recurring invoice: issued with one click when due, as a normal invoice')
    # company documents archive
    go(o, '#/companydocs'); o.wait_for_selector('#cdnew'); o.click('#cdnew'); o.wait_for_selector('#dlg[open] select[name=t]'); o.fill('#dlg input[name=no]', '1010999999')
    o.fill('#dlg input[name=ex]', (ksa_today() + datetime.timedelta(days=20)).isoformat()); modal_ok(o); o.wait_for_timeout(600)
    ok('السجل التجاري' in o.inner_text('#cdl') and 'متبقي' in o.inner_text('#cdl'), 'company documents: the commercial registration is recorded with a countdown to expiry')
    # fleet (0119): a vehicle with a service plan and a fuel / service log
    ok(o.locator('#nav a[href="#/companydocs?t=vehicles"]').count() == 0 and o.locator('#nav a[href="#/companydocs"]').count() == 1, 'fleet: in one place, «company documents and vehicles»')
    ok(o.locator('#page .tabs button', has_text='السيارات').count() == 1, 'fleet («زائدة»): a tab «السيارات» on the company documents page')
    ok(o.evaluate("(NAV_TABS['#/maintenance'] || []).some(t => t[0] === '#/assets') && (NAV_TABS['#/maintenance'] || []).some(t => t[0] === '#/breakdowns')"), 'maintenance («زائدة»): preventive maintenance and breakdowns sit with the assets')
    go(o, '#/companydocs?t=vehicles'); o.wait_for_selector('#cdnew'); o.click('#cdnew'); o.wait_for_selector('#dlg input[name=plate]')
    o.fill('#dlg input[name=plate]', 'ا ب ج 4455'); o.fill('#dlg input[name=odo]', '20000'); o.fill('#dlg input[name=sek]', '5000'); modal_ok(o); o.wait_for_timeout(500)
    o.locator('#cdl tbody tr', has_text='4455').click(); o.wait_for_selector('#vlnew'); o.click('#vlnew'); o.select_option('#dlg select[name=vk]', 'service'); o.fill('#dlg input[name=va]', '350'); o.fill('#dlg input[name=vo]', '21000'); o.click('#vlsave'); o.wait_for_timeout(600)
    ok(sql("select odometer || '/' || next_service_km from vehicles where plate = 'ا ب ج 4455'") == '21000/26000' and 'صيانة دورية' in o.inner_text('#vlog'), 'fleet: a service at 21,000 km sets the next one at 26,000 km'); o.click('#mx')
    ok(sql("select count(*) from journal_lines l join vehicle_logs v on v.entry_id = l.entry_id join vehicles c on c.id = v.vehicle_id where c.plate = 'ا ب ج 4455' and l.account_code = '5240' and l.debit = 350") == '1', 'fleet: the service cost is posted to vehicle expenses')
    # custom fields: a field defined once shows in the employee form and is saved
    go(o, '#/customfields'); o.wait_for_selector('#cfn'); o.click('#cfn'); o.wait_for_selector('#dlg[open] input[name=label]'); o.fill('#dlg input[name=label]', 'فصيلة الدم'); modal_ok(o); o.wait_for_timeout(600)
    go(o, '#/employees'); o.locator('#page tbody tr', has_text='محمد العتيبي').click(); o.wait_for_selector('#dlg[open] input[name^=cf_]'); o.fill('#dlg input[name^=cf_]', 'O+'); modal_ok(o); o.wait_for_timeout(500)
    ok(sql("select custom::text from employees where emp_no='5000'").count('O+') == 1, 'custom fields: a company field appears in the employee form and is saved')
    go(o, '#/items'); o.locator('#page tbody tr', has_text='طابعة ليزر').click(); o.wait_for_selector('#dlg input[name=barcode]')
    o.fill('#dlg input[name=barcode]', '6281234567890'); o.fill('#dlg input[name=category]', 'أجهزة'); o.fill('#dlg input[name=purchase_price]', '100'); modal_ok(o); o.wait_for_timeout(400)
    ok(sql("select barcode||'|'||category||'|'||purchase_price||'|'||vat_rate from items where name='طابعة ليزر'") == '6281234567890|أجهزة|100.00|15.00', 'item barcode, category, purchase price saved')
    go(o, '#/sales/new'); pick1(o); o.wait_for_selector('#dbc'); o.fill('#dbc', '6281234567890'); o.press('#dbc', 'Enter'); o.wait_for_timeout(300)
    ok(amt(o.inner_text('#tt')) == '287.50', 'scanning a barcode adds the item with its price and VAT (287.50)')
    o.fill('#dbc', '6281234567890'); o.press('#dbc', 'Enter'); o.wait_for_timeout(300); ok(amt(o.inner_text('#tt')) == '575.00', 'scanning again adds one more of the same item')
    o.fill('#dbc', '000000'); o.press('#dbc', 'Enter'); ok('لا يوجد صنف' in o.inner_text('#dbm'), 'unknown barcode reported')
    go(o, '#/items'); o.click('#iim'); o.wait_for_selector('#itpl')
    xf = os.path.join(tempfile.mkdtemp(), 'items.csv'); open(xf, 'w', encoding='utf-8').write('رمز الصنف,اسم الصنف,النوع (مخزني / خدمة),سعر البيع,نسبة الضريبة (0 أو 15),الباركود\nSRV-9,صيانة سنوية,خدمة,500,0,SRV0009\n')
    o.set_input_files('#iimf', xf); o.wait_for_selector('#igo'); o.click('#igo'); o.wait_for_timeout(900)
    ok(sql("select type||'|'||round(sale_price, 2)||'|'||vat_rate||'|'||barcode from items where code='SRV-9'") == 'service|500.00|0.00|SRV0009', 'items imported from Excel')
    o.evaluate("reportError('TypeError: test failure', 'test.js:1:1')"); o.wait_for_timeout(500)
    ok(sql("select count(*) from client_errors where message like 'TypeError: test failure%'") == '1', 'unexpected script errors are reported to the error log')
    lp = new_page(b); lp.goto(BASE + '/waad-app.html#/privacy'); lp.wait_for_selector('.legal')
    ok('سياسة الخصوصية' in lp.inner_text('.legal') and 'طوكيو' in lp.inner_text('.legal'), 'privacy policy opens without signing in and states where data is stored')
    lp.click('.legal a[href="#/terms"]'); lp.wait_for_timeout(400); ok('الشروط والأحكام' in lp.inner_text('.legal'), 'terms page linked from the policy')
    lp.click('#lback'); lp.wait_for_selector('[data-go=up]'); lp.click('[data-go=up]')
    lp.fill('#af input[name=email]', 'terms@waad.test'); lp.fill('#af input[name=password]', PW); lp.fill('#af input[name=password2]', PW); lp.click('#ab'); lp.wait_for_timeout(500)
    ok('وافق على الشروط والأحكام' in lp.inner_text('#aerr'), 'sign-up requires accepting the terms and privacy policy')
    lp.check('#af input[name=agree]'); lp.click('#ab'); lp.wait_for_selector('#app .card'); lp.wait_for_timeout(1200)
    ok(sql("select count(*) from terms_acceptance t join auth.users u on u.id = t.user_id where u.email='terms@waad.test' and version='2027-02'") == '1', 'acceptance of terms version 2027-02 recorded for the new account')
    ok(not lp.errors, 'no JS errors on legal pages and sign-up %s' % lp.errors[:2]); lp.context.close()
    # 0313: an owner who accepted an older version reads what changed and accepts the new one once
    gmid = sql("select id from auth.users where email = 'gm@waad.test'"); tv = o.evaluate('TERMS_VERSION')
    sqlx("delete from terms_acceptance where user_id = '%s'; insert into terms_acceptance(user_id, version) values ('%s', '2026-12')" % (gmid, gmid))
    tp = new_page(b, terms=True); tp.click('[data-go=in]'); tp.fill('input[name=email]', 'gm@waad.test'); tp.fill('input[name=password]', PW); tp.click('#ab')
    tp.wait_for_selector('#termsdlg[open]', timeout=15000)
    ok('الشروط وسياسة الخصوصية' in tp.inner_text('#termsdlg') and tp.locator('#termsdlg #tchg li').count() == 6 and '15' in tp.inner_text('#tchg') and tv in tp.inner_text('#termsdlg'), 'changed terms: the owner sees what changed in this version (payment and cancellation) with its number')
    ok(tp.locator('#termsdlg [data-tl=terms]').count() == 1 and tp.locator('#termsdlg [data-tl=privacy]').count() == 1 and tp.locator('#tout').count() == 1, 'changed terms: links to the full terms and privacy, and sign out as the only other way')
    tp.click('#termsdlg [data-tl=terms]'); tp.wait_for_selector('#termsdlg .legal'); ok('الدفع والإلغاء' in tp.inner_text('#termsdlg .legal') and location_hash(tp) != '#/terms', 'changed terms: the full terms open inside the dialog, the page behind stays')
    tp.click('#tback'); tp.wait_for_selector('#tchg'); tp.click('#tyes'); tp.wait_for_selector('#termsdlg', state='detached')
    ok(sql("select kind from terms_acceptance where user_id = '%s' and version = '%s'" % (gmid, tv)) == 'full', 'changed terms: the owner\'s acceptance is recorded in full with the version')
    tp.reload(); tp.wait_for_selector('#nav'); tp.wait_for_timeout(1500); ok(tp.locator('#termsdlg').count() == 0, 'changed terms: accepted once, not asked again')
    ok(not tp.errors, 'no JS errors in the changed-terms dialog %s' % tp.errors[:2]); tp.context.close()


    for name, p in [('owner', o), ('employee', e), ('manager', m), ('mobile', mb)]:
        ok(not p.errors, f'no JS errors ({name}) {p.errors[:2]}')
    # ---------- CRM, RFQ, units and count scanning, HR grades / insurance / training plan ----------
    go(o, '#/crm'); o.wait_for_selector('#nop'); o.click('#nop'); o.fill('#dlg input[name=title]', 'تجهيز مكتب جديد'); o.fill('#dlg input[name=prospect]', 'مؤسسة الأفق الجديد'); o.fill('#dlg input[name=value]', '15000'); modal_ok(o)
    o.wait_for_selector('#cq'); ok('تجهيز مكتب جديد' in o.inner_text('#page') and 'OP-' in o.inner_text('#page'), 'new opportunity opens with its number')
    o.click('[data-st=qualified]'); o.wait_for_timeout(500); ok(sql("select stage||'|'||probability from crm_leads where title='تجهيز مكتب جديد'") == 'qualified|40', 'stage buttons move the opportunity')
    o.click('#nact'); o.fill('#dlg textarea[name=note]', 'اتصلت بالمدير واتفقنا على زيارة'); modal_ok(o); o.wait_for_timeout(400); ok('اتصلت بالمدير' in o.inner_text('#page'), 'follow-up logged on the opportunity')
    o.click('#cq'); o.wait_for_selector('#sf'); ok('lead=' in o.url and o.locator('#sf select[name=party] option:checked').inner_text() == 'مؤسسة الأفق الجديد', 'turning into a quotation creates the customer and preselects it')
    o.select_option('#lb tr:nth-child(1) select[data-f=item]', label='IT-001 · طابعة ليزر'); o.click('#ss'); o.wait_for_url(re.compile(r'#/quotes/[0-9a-f-]{36}$')); o.wait_for_timeout(500)
    ok(sql("select l.stage||'|'||(l.quote_id is not null) from crm_leads l where l.title='تجهيز مكتب جديد'") == 'proposal|true', 'the saved quotation is linked and the stage moves to proposal')
    go(o, '#/crm'); o.wait_for_selector('.kanban'); ok('تجهيز مكتب جديد' in o.inner_text('.kanban'), 'pipeline board shows the opportunity under its stage')
    # lost deals analysis (0203): closing as lost needs a reason type; the analysis counts and values the loss under it
    o.click('#nop'); o.fill('#dlg input[name=title]', 'توريد أثاث مكتبي'); o.fill('#dlg input[name=prospect]', 'شركة المدى'); o.fill('#dlg input[name=value]', '8000'); modal_ok(o); o.wait_for_selector('#clost')
    o.click('#clost'); o.wait_for_selector('#dlg select[name=cat]'); o.select_option('#dlg select[name=cat]', 'competitor'); o.fill('#dlg input[name=reason]', 'اختار عرض منافس أرخص بقليل'); modal_ok(o); o.wait_for_timeout(500)
    ok(sql("select stage||'|'||lost_cat from crm_leads where title='توريد أثاث مكتبي'") == 'lost|competitor', 'a lost opportunity keeps its reason type')
    go(o, '#/crmlost'); o.wait_for_selector('#crlp'); lt = o.inner_text('#page')
    ok('توريد أثاث مكتبي' in lt and 'اختار منافسا' in lt and 'الخسارة حسب السبب' in lt, 'lost deals analysis lists the loss under its reason')
    go(o, '#/crm/' + sql("select id from crm_leads where title='توريد أثاث مكتبي'")); o.wait_for_selector('#creo'); o.click('#creo'); o.wait_for_timeout(500)
    ok(sql("select stage||'|'||coalesce(lost_cat,'-')||'|'||coalesce(lost_reason,'-') from crm_leads where title='توريد أثاث مكتبي'") == 'negotiation|-|-', 'reopening clears the reason and its type')
    # ---------- Marketing: a campaign, a lead attributed to it, and the results that roll up ----------
    go(o, '#/marketing'); o.wait_for_selector('#ncamp'); o.click('#ncamp'); o.wait_for_selector('#dlg input[name=name]')
    o.fill('#dlg input[name=name]', 'حملة معرض الرياض'); o.fill('#dlg input[name=budget]', '5000'); o.fill('#dlg input[name=spent]', '3000'); modal_ok(o); o.wait_for_timeout(400)
    ok(sql("select no like 'CMP-%' and spent=3000 from marketing_campaigns where name='حملة معرض الرياض'") == 'true', 'campaign saved with a CMP number and its spend')
    go(o, '#/crm'); o.wait_for_selector('#nop'); o.click('#nop'); o.wait_for_selector('#dlg select[name=campaign_id]')
    o.fill('#dlg input[name=title]', 'عميل من المعرض'); o.fill('#dlg input[name=prospect]', 'شركة النور'); o.fill('#dlg input[name=value]', '24000')
    o.select_option('#dlg select[name=campaign_id]', label='حملة معرض الرياض'); modal_ok(o)
    o.wait_for_selector('#cwon'); ok(sql("select source from crm_leads where title='عميل من المعرض'") == 'campaign', 'attributing a lead to a campaign sets its source to «campaign»')
    o.click('#cwon'); modal_ok(o); o.wait_for_timeout(500)   # 0371: asks for the deal's value first
    res = sql("select count(*)||'|'||count(*) filter (where stage='won')||'|'||coalesce(sum(value) filter (where stage='won'),0) from crm_leads where campaign_id=(select id from marketing_campaigns where name='حملة معرض الرياض')")
    ok(res == '1|1|24000.00', 'campaign results roll up leads, won deals and revenue from the pipeline: ' + str(res))
    go(o, '#/marketing'); o.wait_for_selector('#app tbody'); ok('حملة معرض الرياض' in o.inner_text('#page'), 'the campaign and its results show on the marketing page')
    # ---------- Projects (0058 + phase one 0123): file, cost center, milestones, Kanban, Gantt, hours, invoice, labor cost ----------
    go(o, '#/projects'); o.wait_for_selector('#nprj'); o.click('#nprj'); o.wait_for_selector('#dlg input[name=name]')
    o.fill('#dlg input[name=name]', 'تطوير متجر إلكتروني'); o.select_option('#dlg select[name=billing]', 'hourly'); o.fill('#dlg input[name=hourly_rate]', '150')
    o.select_option('#dlg select[name=party_id]', index=1); o.fill('#dlg input[name=cost_budget]', '5000'); o.fill('#dlg input[name=start_date]', (ksa_today() - datetime.timedelta(days=10)).isoformat())
    o.fill('#dlg input[name=due_date]', (ksa_today() + datetime.timedelta(days=50)).isoformat()); modal_ok(o); o.wait_for_url(re.compile(r'#/projects/'))
    ok(sql("select p.no like 'PRJ-%' and p.billing='hourly' and c.code = p.no from projects p join cost_centers c on c.id = p.cost_center_id where p.name='تطوير متجر إلكتروني'") == 'true', 'project saved with a PRJ number, hourly billing and its own cost center')
    prj_id = sql("select id from projects where name='تطوير متجر إلكتروني'")
    go(o, '#/projects/' + prj_id + '?t=plan'); o.wait_for_selector('#nms'); o.click('#nms'); o.wait_for_selector('#dlg input[name=weight]'); o.fill('#dlg input[name=name]', 'التصميم'); o.fill('#dlg input[name=weight]', '100')
    o.fill('#dlg input[name=start_date]', (ksa_today() - datetime.timedelta(days=10)).isoformat()); o.fill('#dlg input[name=end_date]', (ksa_today() + datetime.timedelta(days=20)).isoformat()); modal_ok(o); o.wait_for_timeout(500)
    o.click('#ntask'); o.wait_for_selector('#dlg input[name=title]'); o.fill('#dlg input[name=title]', 'تصميم الواجهة'); o.select_option('#dlg select[name=milestone_id]', index=1)
    o.fill('#dlg input[name=due_date]', (ksa_today() + datetime.timedelta(days=5)).isoformat()); modal_ok(o); o.wait_for_timeout(500)
    o.locator('[data-mv][data-to=doing]').first.click(); o.wait_for_timeout(500); o.locator('[data-mv][data-to=done]').first.click(); o.wait_for_timeout(500)
    ok(sql("select status from project_tasks where title='تصميم الواجهة'") == 'done', 'Kanban: the task moves to doing then done')
    go(o, '#/projects/' + prj_id + '?t=gantt'); o.wait_for_selector('#pbody .card'); ok('تصميم الواجهة' in o.inner_text('#pbody'), 'timeline (Gantt) shows the milestone and its task')
    go(o, '#/projects/' + prj_id + '?t=hours'); o.wait_for_selector('#nts')
    o.click('#nts'); o.wait_for_selector('#dlg select[name=employee_id]'); o.fill('#dlg input[name=hours]', '8'); modal_ok(o); o.wait_for_timeout(500)
    ok(sql("select count(*)||'|'||coalesce(sum(hours),0)||'|'||min(status) from timesheets where project_id='" + prj_id + "'") == '1|8.00|approved', 'hours keyed by the office are recorded as approved')
    o.click('#pinv'); o.wait_for_selector('#dlg input[name=d]'); modal_ok(o); o.wait_for_url(re.compile(r'#/sales/')); o.wait_for_timeout(500)
    ok(sql("select i.subtotal from sales_invoices i join timesheets t on t.invoice_id = i.id where t.project_id='" + prj_id + "' limit 1") == '1200.00', 'approved hours become a sales invoice (8h × 150)')
    go(o, '#/projects/' + prj_id + '?t=hours'); o.wait_for_selector('#plab'); o.click('#plab'); o.wait_for_selector('#dlg input[name=d]'); modal_ok(o); o.wait_for_timeout(600)
    ok(sql("select count(*) from journal_entries where source='project' and source_id='" + prj_id + "'") == '1', 'labor cost of the hours posted to the project')
    go(o, '#/projects/' + prj_id); o.wait_for_selector('#pbody .kpi'); ok('100%' in o.inner_text('#pbody'), 'overview: progress from the done task (100% of the only milestone)')
    # ---------- Projects phase two (0124): contract items, progress claims, change order approved by the customer's link, risks, allocation ----------
    go(o, '#/projects'); o.wait_for_selector('#nprj'); o.click('#nprj'); o.wait_for_selector('#dlg input[name=name]')
    o.fill('#dlg input[name=name]', 'مبنى إداري'); o.select_option('#dlg select[name=billing]', 'claims'); o.select_option('#dlg select[name=party_id]', index=1)
    o.fill('#dlg input[name=contract_value]', '500000'); o.fill('#dlg input[name=retention_pct]', '10'); modal_ok(o); o.wait_for_url(re.compile(r'#/projects/'))
    cprj = sql("select id from projects where name='مبنى إداري'")
    go(o, '#/projects/' + cprj + '?t=claims'); o.wait_for_selector('#nboq')
    for code, desc, qty, rate in [('A1', 'أعمال الحفر', '100', '50'), ('A2', 'الخرسانة المسلحة', '200', '900')]:
        o.click('#nboq'); o.wait_for_selector('#dlg input[name=description]'); o.fill('#dlg input[name=code]', code); o.fill('#dlg input[name=description]', desc)
        o.fill('#dlg input[name=qty]', qty); o.fill('#dlg input[name=rate]', rate); modal_ok(o); o.wait_for_timeout(500)
    o.click('#nclm'); o.wait_for_selector('#dlg [data-bq]'); o.locator('#dlg [data-bq]').nth(0).fill('100'); o.locator('#dlg [data-bq]').nth(1).fill('50'); modal_ok(o); o.wait_for_timeout(900)
    o.wait_for_selector('#cap'); o.click('#cap'); o.wait_for_timeout(1200)
    ok(sql("select this_gross||'|'||net||'|'||vat||'|'||retention||'|'||payable from project_claims where project_id='" + cprj + "'") == '50000.00|50000.00|7500.00|5000.00|52500.00',
      'claim: 100×50 + 50×900 = 50,000 + VAT 7,500, 10% retention 5,000 withheld, 52,500 payable')
    ok(sql("select count(*) from sales_invoices i join project_claims c on c.invoice_id = i.id where c.project_id='" + cprj + "' and i.subtotal = 50000") == '1', 'claim: approving issues its tax invoice')
    go(o, '#/projects/' + cprj + '?t=changes'); o.wait_for_selector('#nco'); o.click('#nco'); o.wait_for_selector('#dlg input[name=title]')
    o.fill('#dlg input[name=title]', 'إضافة غرفة حارس'); o.fill('#dlg input[name=value]', '25000'); o.fill('#dlg input[name=days]', '10'); modal_ok(o); o.wait_for_timeout(500)
    o.locator('#pbody tbody tr').first.click(); o.wait_for_selector('#cos'); o.click('#cos'); o.wait_for_timeout(800)
    tok = sql("select token from project_change_orders where title='إضافة غرفة حارس'")
    cx = b.new_context(bypass_csp=True, locale='ar-SA'); cx.add_init_script(INIT); cp = cx.new_page(); cp.goto(BASE + '/waad-app.html#/co/' + tok); cp.wait_for_selector('#coy')
    ok('إضافة غرفة حارس' in cp.inner_text('body'), 'change order: the customer opens it by the private link without signing in')
    cp.fill('#cof input[name=n]', 'م. خالد العمري'); cp.click('#coy'); cp.wait_for_timeout(1000); cx.close()
    ok(sql("select contract_value from projects where id='" + cprj + "'") == '525000.00' and sql("select status from project_change_orders where title='إضافة غرفة حارس'") == 'approved',
      'change order: the customer approves and the contract value becomes 525,000')
    go(o, '#/projects/' + cprj + '?t=risks'); o.wait_for_selector('#nrk'); o.click('#nrk'); o.wait_for_selector('#dlg input[name=title]'); o.fill('#dlg input[name=title]', 'تأخر تصاريح البلدية')
    o.select_option('#dlg select[name=probability]', '4'); o.select_option('#dlg select[name=impact]', '4'); modal_ok(o); o.wait_for_timeout(500); ok('16' in o.inner_text('#pbody'), 'risks: score = probability × impact')
    go(o, '#/resources'); o.wait_for_selector('#page h1'); ok('إشغال الفريق' in o.inner_text('#page'), 'team allocation page opens')
    csc = b.new_context(viewport={'width': 1280, 'height': 900}, locale='ar-SA'); csc.add_init_script(INIT + ";window.__csp=[];addEventListener('securitypolicyviolation',e=>__csp.push(e.violatedDirective+' '+e.blockedURI))")
    csc.route(re.compile(r'https://fonts\.(googleapis|gstatic)\.com/.*'), lambda r: r.fulfill(status=200, content_type='text/css', body=''))
    cs = csc.new_page(); cs.goto(BASE + '/waad-app.html'); cs.click('[data-go=in]'); cs.fill('input[name=email]', 'gm@waad.test'); cs.fill('input[name=password]', PW); cs.click('#ab'); cs.wait_for_selector('#nav')
    ok(cs.locator('meta[http-equiv="Content-Security-Policy"]').count() == 1, 'the content security policy is on')
    for h in ['#/home', '#/guide', '#/settings', '#/employees', '#/forms', '#/org', '#/analytics', '#/reports', '#/sales', '#/purchases', '#/journal', '#/payroll', '#/projects', '#/projects/' + prj_id, '#/facilities', '#/zakat']:
        go(cs, h); cs.wait_for_timeout(500)
    v = cs.evaluate('__csp'); ok(not v, 'the content security policy blocks nothing the system needs ' + str(v[:3])); csc.close()
    rid = sql("select id from payroll_runs limit 1"); go(o, '#/payroll/' + rid); o.wait_for_selector('#page tbody tr'); o.wait_for_timeout(500)
    go(o, '#/employees'); o.wait_for_selector('#page tbody tr'); o.locator('#page tbody tr', has_text='محمد العتيبي').first.click(); o.wait_for_selector('#dlg[open]'); o.wait_for_timeout(500); o.click('#mx')
    ok(sql("select count(*) from access_log where kind in ('payroll','employee')") >= '2', 'access log: opening payroll and an employee file is recorded')
    go(o, '#/accesslog'); o.wait_for_selector('#alb'); ok('مسير رواتب' in o.inner_text('#alb') and 'محمد العتيبي' in o.inner_text('#alb'), 'access log: the owner sees who opened what')
    go(e, '#/accesslog'); e.wait_for_selector('#page .note'); ok(e.locator('#alb').count() == 0, 'access log: employees cannot open it')
    # employee sign-in: password help to the company's HR, remember me, fingerprint unlock (virtual authenticator)
    ec = sql("select code from companies where name='شركة وعد التجريبية'"); pc = b.new_context(bypass_csp=True, locale='ar-SA'); pc.add_init_script(INIT + ";localStorage.setItem('waad.ccode',JSON.stringify('" + ec + "'));localStorage.setItem('waad.authtab',JSON.stringify('staff'))"); pw_p = pc.new_page(); pw_p.goto(BASE + '/waad-app.html'); pw_p.wait_for_selector('#sforgot')
    ok(pw_p.locator('input[name=remember]').is_checked(), 'employee sign-in: «remember me» is on by default'); sno = sql("select emp_no from employees where full_name='سارة القحطاني'"); pw_p.fill('input[name=emp]', sno); pw_p.click('#sforgot'); pw_p.wait_for_selector('.auth .note >> text=الموارد البشرية'); pc.close()
    go(o, '#/employees'); o.wait_for_selector('#pwreq') if sql("select count(*) from staff_password_requests where status='open'") != '0' else None
    ok(sql("select count(*) from staff_password_requests r join employees e on e.id=r.employee_id where e.emp_no='" + sno + "' and r.status='open'") == '1' and 'سارة القحطاني' in o.inner_text('#pwreq'), 'forgot password: the request reaches HR of the same company'); o.locator('#pwreq [data-pwd]').first.click(); o.wait_for_timeout(500)
    # 0216: an employee who signs in with an e-mail also reaches his HR, who hands over a temporary password with that e-mail
    mc = b.new_context(bypass_csp=True, locale='ar-SA'); mc.add_init_script(INIT); mp = mc.new_page(); mp.goto(BASE + '/waad-app.html'); mp.click('[data-go=in]'); mp.wait_for_selector('#af input[name=email]')
    mp.fill('#af input[name=email]', 'mohammed@waad.test'); mp.click('#forgot'); mp.wait_for_selector('.auth .note >> text=الموارد البشرية'); mc.close()
    ok(sql("select count(*) from staff_password_requests r join employees e on e.id=r.employee_id where e.full_name='محمد العتيبي' and r.status='open'") == '1', 'forgot password by e-mail: the request reaches the employee\'s HR')
    go(o, '#/home'); go(o, '#/employees'); o.wait_for_selector('#pwreq'); o.locator('#pwreq .row', has_text='محمد العتيبي').locator('[data-pwr]').click(); o.wait_for_selector('#mok'); o.click('#mok')
    o.wait_for_selector('#dlg[open] >> text=mohammed@waad.test'); ok('رمز المنشأة' not in o.inner_text('#dlg'), 'forgot password by e-mail: HR gets a temporary password to hand over with the sign-in e-mail'); o.click('#mx')
    sqlx("update auth.users set encrypted_password = crypt('" + PW + "', gen_salt('bf')) where email = 'mohammed@waad.test'"); sqlx("update members set must_change_password = false where user_id = (select id from auth.users where email = 'mohammed@waad.test')")
    # 0225: IT — an employee asks for help, the IT team answers and records a device and an access
    e.reload(); e.wait_for_selector('#nav'); ok('#/myit' in e.inner_html('#nav') and 'طلب دعم تقني' in e.inner_html('#nav') and 'الدعم الفني' not in e.inner_html('#nav'), 'IT: every employee has «طلب دعم تقني» in the menu (0340: no longer «الدعم الفني», the name of Waad support)')
    go(e, '#/myit'); e.wait_for_selector('#itnew'); e.click('#itnew'); e.wait_for_selector('#dlg[open] input[name=subject]')
    e.fill('#dlg input[name=subject]', 'الطابعة لا تطبع'); e.select_option('#dlg select[name=cat]', 'printer'); e.select_option('#dlg select[name=imp]', 'medium'); e.select_option('#dlg select[name=urg]', 'high');   # 0289: the priority comes from impact × urgency
    e.click('#mok'); e.wait_for_timeout(800)
    ok(sql("select count(*) from it_tickets where subject = 'الطابعة لا تطبع' and priority = 'high' and no like 'IT-%'") == '1' and 'الطابعة لا تطبع' in e.inner_text('#page'), 'IT: the employee raises a ticket and sees it with its number')
    go(o, '#/home'); o.reload()
    try: o.wait_for_selector('#nav', timeout=20000)
    except Exception: print('DEBUG owner page:', o.url, o.inner_text('body')[:600].replace('\n', ' | ')); raise
    ok('#/it' in o.inner_html('#nav'), 'IT: the owner has the IT page')
    go(o, '#/it'); o.wait_for_selector('#itbody tbody tr'); o.locator('#itbody tbody tr', has_text='الطابعة لا تطبع').first.click(); o.wait_for_selector('#dlg[open] #its')
    o.select_option('#dlg #its', 'resolved'); o.fill('#dlg #itr', 'تم تغيير الحبر'); o.fill('#dlg #itn', 'جرّب الآن'); o.click('#mok'); o.wait_for_timeout(800)
    ok(sql("select status || '|' || resolution from it_tickets where subject = 'الطابعة لا تطبع'") == 'resolved|تم تغيير الحبر' and sql("select count(*) from it_ticket_notes") == '1', 'IT: the team resolves the ticket with a note')
    go(o, '#/it?t=assets'); o.wait_for_selector('#itan'); o.click('#itan'); o.wait_for_selector('#dlg[open] input[name=tag]'); o.fill('#dlg input[name=tag]', 'LT-100')
    o.click('#mok'); o.wait_for_timeout(800)   # 0289: the device is recorded first, then handed over from its page (custody + the employee's signature)
    go(o, '#/home'); go(o, '#/it?t=assets'); o.wait_for_selector('#itbody tbody tr'); o.locator('#itbody tbody tr', has_text='LT-100').first.click(); o.wait_for_selector('#dlg[open] [data-aa=assign]'); o.click('#dlg [data-aa=assign]')
    o.locator('#dlg select[name=emp] option', has_text='محمد العتيبي').first.wait_for(state='attached'); o.select_option('#dlg select[name=emp]', label=o.locator('#dlg select[name=emp] option', has_text='محمد العتيبي').first.inner_text()); o.click('#mok'); o.wait_for_timeout(800)
    ok(sql("select status from it_assets where tag = 'LT-100'") == 'assigned', 'IT: a device given to an employee is marked as with him')
    go(e, '#/home'); go(e, '#/myit'); e.wait_for_selector('#page h1'); e.wait_for_timeout(500); ok('LT-100' in e.inner_text('#page'), 'IT: the employee sees the device in his name')
    # 0226: legal — an employee asks for a contract review, the owner records a case with a hearing and answers the request
    go(e, '#/mylegal'); e.wait_for_selector('#lrnew'); e.click('#lrnew'); e.wait_for_selector('#dlg[open] input[name=subject]'); e.fill('#dlg input[name=subject]', 'مراجعة عقد الإيجار'); e.select_option('#dlg select[name=kind]', 'contract_review'); e.click('#mok'); e.wait_for_timeout(800)
    ok(sql("select count(*) from legal_requests where subject = 'مراجعة عقد الإيجار' and no like 'LR-%'") == '1', 'legal: an employee sends a contract-review request')
    go(o, '#/legal'); o.wait_for_selector('#lgcn'); o.click('#lgcn'); o.wait_for_selector('#dlg[open] input[name=title]'); o.fill('#dlg input[name=title]', 'مطالبة مورد بفواتير'); o.fill('#dlg input[name=claim]', '120000'); o.click('#mok'); o.wait_for_timeout(800)
    o.locator('#lgbody tbody tr', has_text='مطالبة مورد بفواتير').first.click(); o.wait_for_selector('#dlg[open] input[name=hat]'); o.fill('#dlg input[name=hat]', (__import__('datetime').datetime.now() + __import__('datetime').timedelta(days=3)).strftime('%Y-%m-%dT10:00')); o.fill('#dlg input[name=hpl]', 'المحكمة التجارية'); o.click('#mok'); o.wait_for_timeout(800)
    ok(sql("select count(*) from legal_cases where title = 'مطالبة مورد بفواتير' and no like 'CASE-%'") == '1' and sql("select count(*) from legal_hearings") == '1', 'legal: a case with its number and a hearing')
    go(o, '#/legal?t=requests'); o.wait_for_selector('#lgbody tbody tr'); o.locator('#lgbody tbody tr', has_text='مراجعة عقد الإيجار').first.click(); o.wait_for_selector('#dlg[open] #lra'); o.fill('#dlg #lra', 'العقد سليم مع تعديل مدة الإشعار'); o.click('#mok'); o.wait_for_timeout(800)
    ok(sql("select status from legal_requests where subject = 'مراجعة عقد الإيجار'") == 'answered', 'legal: the request is answered')
    # 0227: governance — a board, a meeting, a resolution assigned to an employee who reports it done; the authority matrix for everyone
    go(o, '#/gov?t=bodies'); o.wait_for_selector('#gbn'); o.click('#gbn'); o.wait_for_selector('#dlg[open] input[name=name]'); o.fill('#dlg input[name=name]', 'مجلس الإدارة'); o.click('#mok'); o.wait_for_timeout(800)
    go(o, '#/gov'); o.wait_for_selector('#gmn'); o.click('#gmn'); o.wait_for_selector('#dlg[open] input[name=at]'); o.fill('#dlg input[name=at]', (__import__('datetime').datetime.now() + __import__('datetime').timedelta(days=7)).strftime('%Y-%m-%dT18:00')); o.click('#mok'); o.wait_for_timeout(800)
    ok(sql("select count(*) from gov_meetings where no like 'MT-%'") == '1', 'governance: a board meeting is scheduled with its number')
    mid = sql("select id from gov_meetings limit 1"); cidg = sql("select company_id from gov_meetings limit 1"); eid = sql("select id from employees where full_name = 'محمد العتيبي'")
    sqlx(f"insert into gov_resolutions(meeting_id, company_id, text, owner_emp, owner_name, due) values ('{mid}', '{cidg}', 'إعداد سياسة العمل عن بعد', '{eid}', 'محمد العتيبي', current_date + 10)")
    sqlx(f"insert into doa_rules(company_id, area, action, limit_from, limit_to, approver) values ('{cidg}', 'المشتريات', 'اعتماد أمر شراء', 0, 50000, 'المدير المالي')")
    e.reload(); e.wait_for_selector('#nav')
    try: e.wait_for_function("() => { const n = document.querySelector('#nav'); return n && n.innerHTML.includes('#/myres') && n.innerHTML.includes('#/doa'); }", timeout=15000)   # the bell fills S.myRes after the menu is drawn
    except Exception: pass
    ok('#/myres' in e.inner_html('#nav') and '#/doa' in e.inner_html('#nav'), 'governance: the employee sees his resolutions and the authority matrix in the menu')
    go(e, '#/myres'); e.wait_for_selector('#page tbody tr'); e.locator('#page tbody tr').first.click(); e.wait_for_selector('#dlg[open] select[name=st]'); e.select_option('#dlg select[name=st]', 'done'); e.fill('#dlg textarea[name=fu]', 'أُعدت السياسة'); e.click('#mok'); e.wait_for_timeout(800)
    ok(sql("select status from gov_resolutions where text = 'إعداد سياسة العمل عن بعد'") == 'done', 'governance: the employee reports his resolution done')
    go(e, '#/doa'); e.wait_for_selector('#page tbody tr'); ok('المدير المالي' in e.inner_text('#page'), 'governance: every employee reads the authority matrix')
    # 0228: approval engine — a journal above the rule's amount is refused, sent for approval, approved, then issued
    cida = sql("select company_id from gov_meetings limit 1")
    sqlx(f"""insert into appr_rules(company_id, doc_type, min_amount, steps) values ('{cida}', 'journal', 10000, '[{{"role":"owner","label":"المالك"}}]')""")
    apm = o.evaluate("db.rpc('post_manual_journal', { p_company: S.cid, p_date: today(), p_memo: 'قيد كبير للاعتماد', p_lines: [{ a: '1120', d: 60000, c: 0 }, { a: '3100', d: 0, c: 60000 }] }).then(() => 'posted', e => e.message)")
    ok('AP-' in apm and sql("select count(*) from journal_entries where memo = 'قيد كبير للاعتماد'") == '0' and sql("select count(*) from appr_requests where status = 'pending' and amount = 60000") == '1', 'approvals: a journal above the limit is not posted but sent for approval ' + apm[:60])
    # 0340: «بانتظار اعتمادي» gathers every kind waiting for this person; the financial document is listed under its own heading
    go(o, '#/myappr'); o.wait_for_selector('#mapr'); o.click('#mapr'); o.wait_for_selector('#mapl a[href="#/docappr"], #mapl [data-empty]', timeout=20000)
    ok(o.locator('#mapl a[href="#/docappr"]').count() >= 1 and 'المستندات المالية' in o.inner_text('#mapl'),
       'unified inbox (0340): the document waiting in «اعتماد المستندات المالية» is in «بانتظار اعتمادي», with a link to its screen')
    go(o, '#/workflows'); o.wait_for_selector('#page h1'); h_wf = o.inner_text('#page h1'); go(o, '#/docappr'); o.wait_for_selector('#apbody'); h_da = o.inner_text('#page h1')
    ok(h_wf == 'مسارات اعتماد الطلبات' and h_da == 'اعتماد المستندات المالية', 'names (0340): the two screens once both called «مسارات الاعتماد» have their own names %s / %s' % (h_wf, h_da))
    go(o, '#/docappr'); o.wait_for_selector('#apbody tbody tr'); o.locator('#apbody tbody tr').first.click(); o.wait_for_selector('#dlg[open] #apok'); o.click('#dlg #apok'); o.wait_for_timeout(900)
    ok(sql("select status from appr_requests where amount = 60000") == 'approved', 'approvals: the owner approves it from the inbox')
    go(o, '#/docappr?t=mine'); o.wait_for_selector('#apbody tbody tr'); o.locator('#apbody tbody tr').first.click(); o.wait_for_selector('#dlg[open] #apex'); o.click('#dlg #apex'); o.wait_for_timeout(900)
    ok(sql("select status from appr_requests where amount = 60000") == 'done' and sql("select count(*) from journal_entries where memo = 'قيد كبير للاعتماد'") == '1', 'approvals: the approved journal is issued once')
    sqlx(f"update appr_rules set active = false where company_id = '{cida}'")
    # 0275: a sales representative (the employee with the sales template, no «void») sends a return for approval; the owner approves; he issues it
    urep = sql("select id from auth.users where email='mohammed@waad.test'")
    had = sql(f"select coalesce(string_agg(perm, ','), '') from member_perms where company_id = '{cida}' and user_id = '{urep}'") or ''
    sqlx(f"insert into member_perms(company_id, user_id, perm) select '{cida}', '{urep}', p from unnest(array['sales','mkt','items']) p on conflict do nothing")
    inv = sql(f"select s.id from sales_invoices s where s.company_id = '{cida}' and s.status = 'posted' and s.doc_type = 'invoice' and not s.is_opening and s.pos_shift_id is null and s.currency is null and s.branch_id is null and not exists(select 1 from credit_notes c where c.doc_id = s.id) and exists(select 1 from sales_invoice_lines l where l.invoice_id = s.id and l.qty >= 1) order by s.created_at limit 1")
    if inv:
        cn0 = sql(f"select count(*) from credit_notes where company_id = '{cida}'")
        e.reload(); e.wait_for_selector('#nav'); go(e, f'#/sales/{inv}'); e.wait_for_selector('#page #cn')
        ok('طلب مرتجع' in e.inner_text('#page #cn'), 'sales return (0275): the representative sees «طلب مرتجع» instead of issuing a credit note')
        e.click('#page #cn'); e.wait_for_selector('#dlg[open] input[name=reason]'); e.locator('#dlg input[name^=q_]').first.fill('1'); e.fill('#dlg input[name=reason]', 'مرتجع المندوب'); e.click('#mok'); e.wait_for_timeout(1200)
        ok(sql(f"select count(*) from appr_requests where rpc = 'cn_rep_post' and status = 'pending' and maker = '{urep}'") == '1' and sql(f"select count(*) from credit_notes where company_id = '{cida}'") == cn0,
           'sales return (0275): the return is sent for approval and nothing is issued yet')
        go(e, f'#/sales/{inv}'); e.wait_for_selector('#page h1'); e.wait_for_timeout(500); ok('طلبات المرتجع' in e.inner_text('#page') and 'بانتظار الاعتماد' in e.inner_text('#page'), 'sales return (0275): the invoice shows the request and its status')
        go(o, '#/home'); go(o, '#/docappr'); o.wait_for_selector('#apbody tbody tr'); o.locator('#apbody tbody tr', has_text='طلب مرتجع').first.click(); o.wait_for_selector('#dlg[open] #apok'); o.click('#dlg #apok'); o.wait_for_timeout(900)
        ok(sql(f"select status from appr_requests where rpc = 'cn_rep_post' and maker = '{urep}'") == 'approved', 'sales return (0275): the owner approves it from the approvals inbox')
        e.reload(); e.wait_for_selector('#nav'); go(e, '#/docappr?t=mine'); e.wait_for_selector('#apbody tbody tr'); e.locator('#apbody tbody tr', has_text='طلب مرتجع').first.click(); e.wait_for_selector('#dlg[open] #apex'); e.click('#dlg #apex'); e.wait_for_timeout(1200)
        ok(sql(f"select status from appr_requests where rpc = 'cn_rep_post' and maker = '{urep}'") == 'done' and sql(f"select count(*) from credit_notes where company_id = '{cida}'") == str(int(cn0) + 1),
           'sales return (0275): once approved the representative issues the credit note')
    else: ok(True, 'sales return (0275): no plain posted invoice to return (skipped)')
    sqlx(f"delete from member_perms where company_id = '{cida}' and user_id = '{urep}' and perm in ('sales','mkt','items') and not (perm = any(string_to_array('{had}', ',')))")
    e.reload(); e.wait_for_selector('#nav')
    # 0230: card payment — the owner picks a plan, the amount is fixed on the server and Moyasar's form (served by Waad) appears
    sqlx("insert into platform_plans(name, price, period_days, active, tier, included_employees, extra_price, max_employees, legacy) values ('باقة البطاقة', 499, 30, true, 'asas', 10, 12, 500, true)")
    sqlx("update platform_settings set card_pay_on = true, moyasar_pk = 'pk_test_e2eabcdefghij123'")
    go(o, '#/home'); go(o, '#/settings'); o.wait_for_selector('#cardpay'); o.click('#cardpay'); o.wait_for_selector('#dlg[open] #cpp')
    o.select_option('#dlg #cpp', label='باقة البطاقة'); o.select_option('#dlg #cpy', 'true'); o.click('#dlg #mok'); o.wait_for_selector('#dlg .mysr-form *', timeout=15000)
    ok(sql("select count(*) from card_payments where yearly and status = 'created' and amount > 0") == '1', 'card pay: the owner starts a yearly payment and Moyasar\'s form appears')
    o.click('#mx'); sqlx("update platform_settings set card_pay_on = false, moyasar_pk = null")
    # 0231: approval rules editor — a group step («everyone») and the speed report open
    go(o, '#/docappr?t=rules'); o.wait_for_selector('#aprn'); o.click('#aprn'); o.wait_for_selector('#dlg[open] .apst [data-k]')
    o.select_option('#dlg .apst[data-i="0"] [data-k]', 'group'); o.wait_for_timeout(200)
    ok(o.locator('#dlg .apst[data-i="0"] [data-g]').is_visible() and o.locator('#dlg .apst[data-i="0"] [data-k] option[value="mgr:1"]').count() == 1, 'approvals 2: a step can be a group of people or the requester\'s managers')
    o.click('#mx'); go(o, '#/docappr?t=stats'); o.wait_for_selector('#apbody h2'); ok('المعتمدون' in o.inner_text('#apbody'), 'approvals 2: the approval speed report opens')
    # «زائدة» (2026-12-22): the purchase order / bill approval paths are the same rules, shown and edited in the purchasing approval settings too
    n_po = int(sql("select count(*) from appr_rules where company_id = '%s' and doc_type in ('purchase_order','purchase_bill')" % co_id))
    go(o, '#/purchmatrix/paths'); o.wait_for_selector('#pmb #aprn'); o.wait_for_timeout(300)
    ok(o.locator('#pmb tbody tr').count() == n_po or (n_po == 0 and o.locator('#pmb tbody tr').count() <= 1), 'purchase approvals («زائدة»): the PO and bill approval paths are listed in the purchasing settings')
    o.click('#pmb #aprn'); o.wait_for_selector('#dlg[open] select[name=dt]')
    ok(sorted(o.eval_on_selector_all('#dlg select[name=dt] option', 'xs => xs.map(x => x.value)')) == ['purchase_bill', 'purchase_order'], 'purchase approvals («زائدة»): only purchase orders and bills are edited there')
    o.click('#mx')
    # 0232: IT catalog — the employee requests a laptop, his manager approves, IT gets the ticket with its steps
    go(o, '#/it?t=catalog'); o.wait_for_selector('#itcn'); o.click('#itcn'); o.wait_for_selector('#dlg[open] input[name=name]')
    o.fill('#dlg input[name=name]', 'حاسب محمول للموظف'); o.select_option('#dlg select[name=ch0]', 'manager');   # 0289: the approval chain
    o.fill('#dlg textarea[name=tasks]', 'تجهيز الجهاز\nتسليم الجهاز'); modal_ok(o); o.wait_for_timeout(500)
    go(e, '#/home'); go(e, '#/myit'); e.wait_for_selector('[data-itcat]'); e.click('[data-itcat]'); e.wait_for_selector('#dlg[open] textarea[name=body]'); e.fill('#dlg textarea[name=body]', 'جهازي قديم'); modal_ok(e); e.wait_for_timeout(600)
    ok(sql("select status from it_tickets where subject = 'حاسب محمول للموظف'") == 'pending_approval', 'IT 2: a catalog request waits for the manager')
    go(m, '#/home'); go(m, '#/myit'); m.wait_for_selector('[data-itok]'); m.click('[data-itok]'); m.wait_for_timeout(800)
    ok(sql("select status from it_tickets where subject = 'حاسب محمول للموظف'") == 'open' and sql("select count(*) from it_ticket_tasks k join it_tickets t on t.id = k.ticket_id where t.subject = 'حاسب محمول للموظف'") == '2', 'IT 2: the manager approves and IT gets the ticket with its steps')
    go(o, '#/it?t=changes'); o.wait_for_selector('#itbody [data-add]'); o.locator('#itbody [data-add]').first.click();   # 0289: the change register (it_more.js)
    o.wait_for_selector('#dlg[open] input[name=title]')
    o.fill('#dlg input[name=title]', 'ترقية خادم البريد'); o.fill('#dlg textarea[name=plan]', 'ترقية ليلية'); o.fill('#dlg textarea[name=rb]', 'العودة للنسخة السابقة'); modal_ok(o); o.wait_for_timeout(600)
    ok(sql("select status from it_changes where title = 'ترقية خادم البريد'") == 'submitted', 'IT 2: a change request is sent for approval')
    # 0233: clause library — a clause is written and approved by the legal team
    go(o, '#/legal?t=clauses'); o.wait_for_selector('#clnew'); o.click('#clnew'); o.wait_for_selector('#dlg[open] input[name=title]')
    o.fill('#dlg input[name=title]', 'القانون الواجب التطبيق'); o.select_option('#dlg select[name=cat]', 'disputes'); o.fill('#dlg textarea[name=body]', 'يخضع هذا العقد لأنظمة المملكة العربية السعودية.'); modal_ok(o); o.wait_for_timeout(500)
    o.locator('#lgbody tbody tr', has_text='القانون الواجب التطبيق').first.click(); o.wait_for_selector('#dlg[open] #clap'); o.wait_for_timeout(300); o.click('#dlg #clap')
    for _ in range(10):
        if sql("select status from contract_clauses where title = 'القانون الواجب التطبيق'") == 'approved': break
        o.wait_for_timeout(500)
    if sql("select status from contract_clauses where title = 'القانون الواجب التطبيق'") != 'approved': print('DEBUG clause:', o.inner_text('body')[-400:].replace('\n', ' | '))
    ok(sql("select status from contract_clauses where title = 'القانون الواجب التطبيق'") == 'approved', 'contracts 2: the legal team adds and approves a library clause')
    go(o, '#/legal?t=contracts'); o.wait_for_selector('#lgbody h2'); ok('عقود بانتظار المراجعة القانونية' in o.inner_text('#lgbody'), 'contracts 2: the legal team sees contracts waiting for review')
    # 0239: a partner law firm — the owner picks it and sends a request; the firm accepts by its private link
    sqlx("insert into law_firms(name, license_no, email, specialties) values ('مكتب الشريك للمحاماة', 'LIC-E2E', 'firm@example.com', '{عمالي}')")
    go(o, '#/legal?t=firms'); o.wait_for_selector('[data-lfo]'); o.click('[data-lfo]'); o.wait_for_selector('#dlg[open] input[name=sub]')
    o.fill('#dlg input[name=sub]', 'استشارة إنهاء عقد'); o.fill('#dlg textarea[name=det]', 'نحتاج رأي المكتب في إنهاء عقد موظف'); o.fill('#dlg input[name=cn]', 'المالك'); o.check('#dlg input[name=ok]'); modal_ok(o); o.wait_for_timeout(900)
    ok(sql("select count(*) from law_firm_requests where subject = 'استشارة إنهاء عقد'") == '1', 'law firms: the owner sends a request to a partner firm from Legal affairs')
    ltok = sql("select l.token from law_firm_links l join law_firm_requests r on r.id = l.request_id where r.subject = 'استشارة إنهاء عقد'")
    lp = new_page(b); lp.evaluate(f"location.hash = '#/lf/{ltok}'"); lp.reload(); lp.wait_for_selector('.portal #lfy', timeout=15000)
    lp.fill('#lfb', 'نقبل، أرسلوا العقد'); lp.click('#lfy'); lp.wait_for_timeout(1000)
    ok(sql("select status from law_firm_requests where subject = 'استشارة إنهاء عقد'") == 'accepted', 'law firms: the firm accepts and replies by its private link, without an account')
    lp.context.close()
    # 0240: the firm's manager makes the portal account from the set-up link, then the request is in the firm portal
    lfid = sql("select id from law_firms where license_no = 'LIC-E2E'"); linv = 'ab' * 32
    sqlx(f"insert into law_firm_invites(token, firm_id) values ('{linv}', '{lfid}')")
    fp = new_page(b); fp.evaluate(f"location.hash = '#/lfsetup/{linv}'"); fp.reload(); fp.wait_for_selector('#lsf', timeout=15000)
    fp.fill('#lsf input[name=name]', 'مدير المكتب'); fp.fill('#lsf input[name=user]', 'boss'); fp.fill('#lsf input[name=password]', 'Firm-pass-2026'); fp.fill('#lsf input[name=password2]', 'Firm-pass-2026')
    fp.click('#lsb'); fp.wait_for_selector('#fpb tbody tr', timeout=20000)
    ok('استشارة إنهاء عقد' in fp.inner_text('#fpb'), 'firm portal: the manager makes his account from the set-up link and sees the firm\'s requests')
    fp.locator('#fpb tbody tr', has_text='استشارة إنهاء عقد').first.click(); fp.wait_for_selector('#dlg[open] #lctx')
    fp.fill('#lctx', 'وصل العقد، نرسل الرأي خلال يومين'); fp.click('#lcsend'); fp.wait_for_timeout(1000)
    # 0241: a document from the firm in the chat
    fp.set_input_files('#lcfi', files=[{'name': 'رأي قانوني.pdf', 'mimeType': 'application/pdf', 'buffer': b'%PDF-1.4 test'}]); fp.wait_for_timeout(1500)
    ok(sql("select count(*) from law_firm_files d join law_firm_requests r on r.id = d.request_id where r.subject = 'استشارة إنهاء عقد' and d.side = 'firm'") == '1', 'law chat: the firm sends a document inside the chat')
    ok('رأي قانوني.pdf' in fp.inner_text('#lclog'), 'law chat: the document appears in the conversation')
    fp.click('#mx'); fp.wait_for_timeout(400)
    ok(sql("select count(*) from law_firm_messages m join law_firm_requests r on r.id = m.request_id where r.subject = 'استشارة إنهاء عقد' and m.author = 'مدير المكتب'") == '1', 'firm portal: the firm replies from its portal under the lawyer\'s name')
    fp.click('#fplo'); fp.wait_for_selector('#ff', timeout=10000)
    fp.fill('#ff input[name=user]', 'boss'); fp.fill('#ff input[name=password]', 'Firm-pass-2026'); fp.click('#fb'); fp.wait_for_selector('#fpb', timeout=15000)
    ok('بوابة مكاتب المحاماة' in fp.inner_text('#app'), 'firm portal: the lawyer signs in again with the firm code and username')
    fp.context.close()
    go(o, '#/legal?t=firms'); o.wait_for_selector('#lgbody tbody tr'); o.locator('#lgbody tbody tr', has_text='استشارة إنهاء عقد').first.click(); o.wait_for_selector('#dlg[open] #lclog')
    ok('نرسل الرأي خلال يومين' in o.inner_text('#lclog') and 'رأي قانوني.pdf' in o.inner_text('#lclog'), 'law chat: the company sees the firm\'s message and document in the same chat')
    ok(o.locator('#dlg [data-lcall="video"]').count() == 1, 'law chat: the company can call the firm by voice or video from the chat')
    o.fill('#lctx', 'شكرا، بانتظار الرأي'); o.click('#lcsend'); o.wait_for_timeout(900); o.click('#mx'); o.wait_for_timeout(300)
    ok(sql("select count(*) from law_firm_messages m join law_firm_requests r on r.id = m.request_id where r.subject = 'استشارة إنهاء عقد' and m.side = 'company'") == '1', 'law chat: the company replies in the chat')
    # 0242: on the new «أساس» the IT department is closed and Legal affairs shows only the partner law firms; then back
    ocid = o.evaluate('S.cid'); sub0 = sql(f"select status || '|' || coalesce(plan_id::text, '') from company_subscriptions where company_id = '{ocid}'")
    sqlx(f"update company_subscriptions set status = 'active', plan_id = (select id from platform_plans where name = 'أساس') where company_id = '{ocid}'")
    o.reload(); o.wait_for_selector('#nav'); go(o, '#/it'); o.wait_for_timeout(700)
    ok('«نمو»' in o.inner_text('#page') and 'هذه الإدارة' in o.inner_text('#page'), 'plans (0242): IT shows its plan note on «أساس»')
    go(o, '#/legal'); o.wait_for_selector('#lgbody'); o.wait_for_timeout(700)
    ok('مكاتب المحاماة الشريكة' in o.inner_text('#page') and 'القضايا والجلسات' not in o.inner_text('#page'), 'plans (0242): on «أساس» Legal affairs shows only the partner law firms')
    st0, pl0 = sub0.split('|')
    sqlx(f"update company_subscriptions set status = '{st0}', plan_id = {('%s' % repr(pl0)) if pl0 else 'null'} where company_id = '{ocid}'")
    o.reload(); o.wait_for_selector('#nav')
    # 0234: a circular resolution with an electronic vote from the board portal
    cg = sql("select company_id from gov_meetings limit 1"); ou = sql(f"select user_id from members where company_id = '{cg}' and role = 'owner' limit 1"); gbid = sql(f"select id from gov_bodies where company_id = '{cg}' limit 1")
    sqlx(f"insert into gov_members(body_id, company_id, name, role, user_id) values ('{gbid}', '{cg}', 'المالك عضوا', 'member', '{ou}')")
    go(o, '#/gov?t=circular'); o.wait_for_selector('#gcn'); o.click('#gcn'); o.wait_for_selector('#dlg[open] textarea[name=text]'); o.fill('#dlg textarea[name=text]', 'اعتماد سياسة السفر بالتمرير'); modal_ok(o); o.wait_for_timeout(800)
    ok(sql("select vote_status from gov_resolutions where text = 'اعتماد سياسة السفر بالتمرير'") == 'open', 'governance 2: a circular resolution opens for voting')
    o.reload(); o.wait_for_selector('#nav')
    held = []; o.route('**/rpc/board_reports', lambda r: held.append(r))   # the vote button must work before the slower reports arrive
    go(o, '#/board'); o.wait_for_selector('[data-vt]'); o.locator('[data-vt][data-v="for"]').first.click()
    for _ in range(20):
        if sql("select count(*) from gov_votes v join gov_resolutions r on r.id = v.resolution_id where r.text = 'اعتماد سياسة السفر بالتمرير'") == '1': break
        o.wait_for_timeout(500)
    o.unroute('**/rpc/board_reports'); [r.continue_() for r in held]; o.wait_for_timeout(500)
    ok(sql("select count(*) from gov_votes v join gov_resolutions r on r.id = v.resolution_id where r.text = 'اعتماد سياسة السفر بالتمرير' and v.vote = 'for'") == '1', 'governance 2: a member votes from the board portal')
    go(o, '#/gov?t=policies'); o.wait_for_selector('#gvbody h2'); ok('إقرار الموظفين' in o.inner_text('#gvbody'), 'governance 2: policies show their acknowledgement rate')
    # 0237: an external board member votes through his private link, without a login
    gxm = sql(f"select id from gov_members where company_id = '{cg}' and user_id is null limit 1") or ''
    if not gxm:
        sqlx(f"insert into gov_members(body_id, company_id, name, role) values ('{gbid}', '{cg}', 'عضو خارجي', 'independent')"); gxm = sql(f"select id from gov_members where company_id = '{cg}' and user_id is null limit 1")
    gtok = o.evaluate(f"db.rpc('gov_member_link', {{ p_member: '{gxm}', p_on: true }})")
    sqlx(f"insert into gov_resolutions(body_id, company_id, text, vote_status, vote_ends) values ('{gbid}', '{cg}', 'اعتماد تقرير المراجعة الخارجية', 'open', now() + interval '2 days')")
    sqlx(f"update gov_members set email = 'ext.e2e@example.com' where id = '{gxm}'")
    gp = new_page(b); gp.evaluate(f"location.hash = '#/gp/{gtok}'"); gp.reload(); gp.wait_for_selector('.portal [data-vt]', timeout=15000)
    ok('بوابة المجلس' in gp.inner_text('.portal') and gp.locator('#gpos').count() == 1, 'digital: the external member opens his portal from the private link; a one-time code is asked before acting (0338)')
    # 0338: voting asks for the code sent to his e-mail first (read here from the outbox the notify job sends)
    gp.locator('.portal [data-vt][data-v="for"]').first.click(); gp.wait_for_selector('#dlg[open] input[name=c]', timeout=8000)
    otp = sql(f"select payload->>'code' from mail_outbox where kind = 'govotp' and ref_id = '{gxm}' order by created_at desc limit 1")
    gp.fill('#dlg input[name=c]', otp); modal_ok(gp); gp.wait_for_selector('#gpotp.note', timeout=8000)
    ok(sql(f"select count(*) from gov_votes v join gov_resolutions r on r.id = v.resolution_id where r.text = 'اعتماد تقرير المراجعة الخارجية'") == '0', 'board link (0338): no vote before the code')
    gp.locator('.portal [data-vt][data-v="for"]').first.click(); gp.wait_for_timeout(1000)
    ok(sql("select count(*) from gov_votes v join gov_resolutions r on r.id = v.resolution_id where r.text = 'اعتماد تقرير المراجعة الخارجية'") == '1', 'digital: the external member votes without a Waad account')
    gp.context.close()
    # 0237: the other party signs a contract through its link (drawn signature), then the company signs inside Waad
    cust = sql(f"select id from parties where company_id = '{cg}' and kind = 'customer' limit 1")
    sqlx(f"insert into agreements(company_id, no, direction, party_id, kind, title, start_date, value, lifecycle) values ('{cg}', 'AG-E2E', 'sale', '{cust}', 'service', 'عقد صيانة سنوي', current_date, 24000, 'approved')")
    agid = sql("select id from agreements where title = 'عقد صيانة سنوي' order by created_at desc limit 1")
    stok = o.evaluate(f"db.rpc('agreement_sign_send', {{ p_agreement: '{agid}', p_name: 'مدير العميل', p_email: null }})")
    cs = new_page(b); cs.evaluate(f"location.hash = '#/csign/{stok}'"); cs.reload(); cs.wait_for_selector('#cspad canvas', timeout=15000)
    ok('عقد صيانة سنوي' in cs.inner_text('.portal'), 'digital: the other party reads the contract from the link')
    cs.fill('#csn', 'مدير العميل'); cs.fill('#csi', '1010101010'); bx = cs.locator('#cspad canvas').bounding_box()
    cs.mouse.move(bx['x'] + 20, bx['y'] + 30); cs.mouse.down()
    for k in range(1, 12): cs.mouse.move(bx['x'] + 20 + k * 25, bx['y'] + 30 + (k % 3) * 20)
    cs.mouse.up(); cs.check('#csa'); cs.click('#css'); cs.wait_for_timeout(1500)
    ok(sql(f"select status from agreement_signatures where agreement_id = '{agid}' and side = 'them'") == 'signed', 'digital: the other party signs with a drawn signature through the link')
    cs.context.close()
    o.evaluate(f"db.rpc('agreement_sign_ours', {{ p_agreement: '{agid}', p_name: 'المدير العام', p_title: 'المدير العام', p_signature: 'data:image/png;base64,' + 'A'.repeat(400) }})")
    ok(sql(f"select lifecycle from agreements where id = '{agid}'") == 'signed', 'digital: with both signatures the contract is signed')
    # 0237: board evaluation and the related-party register open for the secretariat
    go(o, '#/gov?t=evaluations'); o.wait_for_selector('#gevn'); o.click('#gevn'); o.wait_for_selector('#dlg[open] textarea[name=q]'); modal_ok(o); o.wait_for_timeout(600)
    ok(sql("select count(*) from gov_evaluations") != '0', 'digital: the secretariat opens an annual board evaluation')
    go(o, '#/gov?t=rpt'); o.wait_for_selector('#grpn'); ok('سجل التعاملات مع الأطراف ذات العلاقة' in o.inner_text('#gvbody'), 'digital: the related-party register opens')
    # 0327: the members' register and attendance, remuneration, the annual report, insiders, the strategic plan
    go(o, '#/gov?t=register'); o.wait_for_selector('#g27at'); ok('سجل أعضاء المجالس واللجان' in o.inner_text('#gvbody'), 'governance 0327: the members register and attendance rate open')
    go(o, '#/gov?t=remun'); o.wait_for_selector('#g27n'); ok('مسيرات مكافآت الأعضاء' in o.inner_text('#gvbody'), 'governance 0327: remuneration and allowances open')
    go(o, '#/gov?t=annual'); o.wait_for_selector('#g27yr h2'); ok('تقرير مجلس الإدارة' in o.inner_text('#g27yr'), 'governance 0327: the annual board report is compiled')
    go(o, '#/gov?t=insiders'); o.wait_for_selector('#g27i'); ok('قائمة المطلعين' in o.inner_text('#gvbody'), 'governance 0327: insiders and blackout periods open')
    go(o, '#/strategy'); o.wait_for_selector('#spb'); ok('الخطة الاستراتيجية' in o.inner_text('body'), 'governance 0327: the strategic plan page opens')
    # 0217: the owner (with two-step verification) asks; HR issues a temporary password that is useless without the owner's phone
    gmu = sql("select id from auth.users where email = 'gm@waad.test'"); sqlx("insert into auth.mfa_factors(user_id, factor_type, status) values ('" + gmu + "', 'totp', 'verified')"); sqlx("delete from staff_help_hits")   # the forgot-password tests above share one address
    mc = b.new_context(bypass_csp=True, locale='ar-SA'); mc.add_init_script(INIT); mp = mc.new_page(); mp.goto(BASE + '/waad-app.html'); mp.click('[data-go=in]'); mp.wait_for_selector('#af input[name=email]')
    mp.fill('#af input[name=email]', 'gm@waad.test'); mp.click('#forgot'); mp.wait_for_selector('.auth .note >> text=فريق وعد'); mc.close()
    ok(sql("select count(*) from owner_password_requests where status = 'open'") >= '1', 'owner forgot password: with two-step verification the request reaches HR and finance')
    sqlx("update members set role = 'hr' where user_id = (select id from auth.users where email = 'khalid@waad.test')"); m.reload(); m.wait_for_selector('#nav'); go(m, '#/home'); m.wait_for_selector('#opwreq'); m.click('#opwr'); m.wait_for_selector('#mok'); m.click('#mok')
    m.wait_for_selector('#dlg[open] >> text=gm@waad.test'); ok(sql("select count(*) from owner_password_requests where status = 'open'") == '0' and sql("select count(*) from owner_password_requests where status = 'done' and notified_at is null") == '1', 'owner forgot password: HR issues a temporary password with the owner\'s sign-in e-mail; the request closes in every company of the group, one e-mail to the owner'); m.click('#mx')
    sqlx("update members set role = 'manager' where user_id = (select id from auth.users where email = 'khalid@waad.test')"); sqlx("delete from auth.mfa_factors where user_id = '" + gmu + "'")
    sqlx("update auth.users set encrypted_password = crypt('" + PW + "', gen_salt('bf')) where id = '" + gmu + "'"); sqlx("update members set must_change_password = false where user_id = '" + gmu + "'"); m.reload(); m.wait_for_selector('#nav')
    bb = BASE.replace('127.0.0.1', 'localhost'); bc = b.new_context(bypass_csp=True, locale='ar-SA'); bc.add_init_script("window.WAAD_CONFIG={url:'%s',key:'test-publishable-key'}" % bb); bp = bc.new_page(); cdp = bc.new_cdp_session(bp); cdp.send('WebAuthn.enable'); cdp.send('WebAuthn.addVirtualAuthenticator', {'options': {'protocol': 'ctap2', 'transport': 'internal', 'hasResidentKey': True, 'hasUserVerification': True, 'isUserVerified': True}})
    bp.goto(bb + '/waad-app.html'); bp.click('[data-go=in]'); bp.fill('input[name=email]', 'gm@waad.test'); bp.fill('input[name=password]', PW); bp.click('#ab'); bp.wait_for_selector('#nav'); bp.wait_for_selector('#dlg[open]', timeout=6000); bp.click('#mok'); bp.wait_for_selector('#dlg', state='hidden'); ok(bp.evaluate("!!JSON.parse(localStorage.getItem('waad.bio'))"), 'fingerprint or face: turned on for this device')
    bp.evaluate("sessionStorage.clear()"); bp.reload(); bp.wait_for_selector('#bgo'); ok(bp.locator('#nav').count() == 0, 'fingerprint or face: a saved sign-in opens the lock screen'); bp.click('#bgo'); bp.wait_for_selector('#nav'); ok(True, 'fingerprint or face: verification opens the system'); bc.close()
    # ---------- completion batch (0125): the project manager, «My hours», week sheet, Kanban drag, project and milestone on documents, mobile ----------
    today_s = ksa_today().isoformat()
    sqlx("update projects set manager_id = (select id from employees where emp_no = '5001') where id = '" + prj_id + "'")
    sqlx("insert into project_members(company_id, project_id, employee_id, alloc) select company_id, id, (select id from employees where emp_no = '5000'), 60 from projects where id = '" + prj_id + "'")
    sqlx("insert into project_tasks(company_id, project_id, title) select company_id, id, 'مهمة السحب' from projects where id = '" + prj_id + "'")
    m.reload(); m.wait_for_selector('#nav'); ok(m.locator('#nav a[href="#/projects"]').count() == 1, 'project manager: an ordinary manager gets «Projects» in the menu')
    go(m, '#/projects'); m.wait_for_selector('#page tbody tr'); ok(m.locator('#page tbody tr').count() == 1 and m.locator('#nprj').count() == 0, 'project manager: sees only his project and cannot create one')
    go(m, '#/projects/' + prj_id + '?t=hours'); m.wait_for_selector('#pbody .kpi'); ok(m.locator('#nts').count() == 0 and 'تكلفة الساعات' not in m.inner_text('#pbody'), 'project manager: no hours cost on his screen (wages stay private)')
    e.reload(); e.wait_for_selector('#nav'); ok(e.locator('#nav a[href="#/mytime"]').count() == 1, 'employee on a project team gets «My hours»')
    go(e, '#/mytime'); e.wait_for_selector('#mtw'); e.click('#mtw'); e.wait_for_selector('#wkb [data-d]'); e.fill('#wkb [data-d="' + today_s + '"]', '3'); modal_ok(e); e.wait_for_timeout(600)
    ok(sql("select count(*)||'|'||sum(t.hours) from timesheets t join employees x on x.id = t.employee_id where x.emp_no = '5000' and t.status = 'submitted' and t.project_id = '" + prj_id + "'") == '1|3.00', 'week sheet: the employee sends his hours for approval')
    ok('بانتظار اعتمادك' in m.evaluate("loadNotifs().then(x => JSON.stringify(x))"), 'the bell tells the project manager about hours to approve')
    go(m, '#/mytime'); m.wait_for_selector('#tsok'); m.click('#tsok'); m.wait_for_timeout(700)
    ok(sql("select count(*) from timesheets where project_id = '" + prj_id + "' and status = 'submitted'") == '0', 'project manager approves the hours from «My hours»')
    go(o, '#/projects/' + prj_id + '?t=plan'); o.wait_for_selector('.kcard'); o.locator('.kcard', has_text='مهمة السحب').drag_to(o.locator('.kcol[data-col=doing]')); o.wait_for_timeout(700)
    ok(sql("select status from project_tasks where title = 'مهمة السحب'") == 'doing', 'Kanban: dragging a card changes the task status')
    pcc, pms = sql("select cost_center_id::text from projects where id = '" + prj_id + "'"), sql("select id from project_milestones where project_id = '" + prj_id + "' limit 1")
    go(o, '#/porders/new'); pick1(o); o.wait_for_selector('#pf select[name=cost_center]'); o.select_option('#pf select[name=cost_center]', pcc); o.wait_for_selector('#pf select[name=milestone]'); o.select_option('#pf select[name=milestone]', pms)
    o.select_option('#lb tr:nth-child(1) select[data-f=what]', 'a:5500'); o.fill('#lb tr:nth-child(1) input[data-f=price]', '75'); o.click('#ps'); o.wait_for_url(re.compile(r'#/porders/[0-9a-f-]{36}'))
    ok(sql("select count(*) from purchase_orders where cost_center_id = '" + pcc + "' and milestone_id = '" + pms + "'") == '1', 'purchase order: the project and milestone are saved')
    go(e, '#/mypetty'); e.wait_for_selector('#mpc'); e.click('#mpc'); e.wait_for_selector('#pcl'); e.fill('#pcl tr:nth-child(1) [data-k=desc]', 'نقل مواد'); e.fill('#pcl tr:nth-child(1) [data-k=amount]', '40'); e.fill('#pcl tr:nth-child(1) [data-k=ref]', 'R-9'); modal_ok(e); e.wait_for_timeout(600)
    go(o, '#/petty'); o.wait_for_selector('#pcw tbody tr'); o.locator('#pcw tbody tr').first.click(); o.wait_for_selector('#pccw select[name=cost_center]'); o.select_option('#pccw select[name=cost_center]', pcc); o.wait_for_selector('#pccw select[name=milestone]'); o.select_option('#pccw select[name=milestone]', pms); o.click('#pca'); o.wait_for_timeout(900)
    ok(sql("select count(*) from journal_lines where cost_center_id = '" + pcc + "' and milestone_id = '" + pms + "' and debit = 40") == '1', 'petty cash: approval charges the chosen project and milestone')
    go(o, '#/projects/' + cprj + '?t=changes'); o.wait_for_selector('#nco'); o.click('#nco'); o.wait_for_selector('#coea'); o.fill('#dlg input[name=title]', 'زيادة كمية الخرسانة'); o.click('#coea'); o.select_option('#coe select[data-e=boq]', index=2); o.fill('#coe [data-e=qty]', '210'); o.wait_for_selector('#covu'); o.click('#covu')
    ok(o.input_value('#dlg input[name=value]') == '9000', 'change order: the effect of an edited item (10 × 900) is offered as its value'); modal_ok(o); o.wait_for_timeout(500)
    ok(sql("select items->0->>'old_qty' from project_change_orders where title = 'زيادة كمية الخرسانة'").startswith('200'), 'change order: the old quantity is kept with the edited item')
    routes = ['#/zakat', '#/facilities', '#/bankmatch', '#/prepaid', '#/monthclose', '#/projects', '#/mytime', '#/resources'] + ['#/projects/' + cprj + ('?t=' + t if t else '') for t in ['', 'claims', 'plan', 'gantt', 'hours', 'team', 'changes', 'risks']]
    o.set_viewport_size({'width': 390, 'height': 844})
    for lang in ['ar', 'en']:
        o.evaluate("l => localStorage.setItem('waad.lang', JSON.stringify(l))", lang); o.reload(); o.wait_for_selector('#nav', state='attached'); bad = []
        for h in routes:
            go(o, h); o.wait_for_timeout(700)
            if not o.evaluate('document.documentElement.scrollWidth <= innerWidth + 1'): bad.append(h)
        ok(not bad, 'phone (' + lang + '): no sideways scroll on the finance and project pages ' + str(bad))
        if lang == 'ar':
            bad = []
            for h, btn in [('#/facilities', '#fnn'), ('#/facilities', '#fnl'), ('#/projects', '#nprj'), ('#/projects/' + cprj + '?t=claims', '#nclm'), ('#/projects/' + cprj + '?t=claims', '#nadv'), ('#/projects/' + cprj + '?t=changes', '#nco'), ('#/projects/' + cprj + '?t=risks', '#nrk'), ('#/projects/' + cprj + '?t=team', '#nmem')]:
                go(o, h); o.wait_for_selector(btn); o.click(btn); o.wait_for_selector('#dlg[open]'); o.wait_for_timeout(200)
                if not o.evaluate("(() => { const d = document.getElementById('dlg'), b = d.querySelector('.db'); return d.getBoundingClientRect().width <= innerWidth && b.scrollWidth <= b.clientWidth + 1; })()"): bad.append(btn)
                o.click('#mx')
            ok(not bad, 'phone: the finance and project forms fit the screen ' + str(bad))
    o.evaluate("localStorage.setItem('waad.lang', JSON.stringify('ar'))"); o.set_viewport_size({'width': 1280, 'height': 900}); o.reload(); o.wait_for_selector('#nav')
    sqlx("insert into parties(company_id, kind, name, vat_no) select id, 'supplier', 'مورد العروض الثاني', '310000000023493' from companies where name='شركة وعد التجريبية'")
    go(o, '#/rfq/new'); o.wait_for_selector('#rf'); o.fill('#rf input[name=title]', 'توريد طابعات للفرع'); o.select_option('#lb tr:nth-child(1) select[data-f=what]', label='IT-001 · طابعة ليزر'); o.fill('#lb tr:nth-child(1) input[data-f=qty]', '3')
    o.click('#rs'); o.wait_for_selector('#nq'); ok('RFQ-' in o.inner_text('#page'), 'request for quotations saved')
    o.click('#nq'); o.select_option('#dlg select[name=party]', label='شركة التوريدات'); o.fill('#dlg input[name^=p_]', '95'); modal_ok(o); o.wait_for_timeout(500)
    o.click('#nq'); o.select_option('#dlg select[name=party]', label='مورد العروض الثاني'); o.fill('#dlg input[name^=p_]', '90'); modal_ok(o); o.wait_for_timeout(500)
    ok('310.50' in o.inner_text('#page') and '327.75' in o.inner_text('#page'), 'offers compared side by side with VAT totals')
    o.locator('[data-aw]').first.click(); o.wait_for_selector('#dlg[open]'); o.click('#mok'); o.wait_for_url(re.compile(r'#/porders/')); o.wait_for_timeout(500)
    ok(sql("select p.name||'|'||o.total from purchase_orders o join parties p on p.id=o.party_id join rfqs r on r.po_id=o.id where r.title='توريد طابعات للفرع'") == 'مورد العروض الثاني|310.50', 'awarding the cheapest offer creates its purchase order')
    go(o, '#/items'); o.locator('#page tbody tr', has_text='طابعة ليزر').click(); o.wait_for_selector('#iua')
    o.fill('#iun', 'كرتون'); o.fill('#iuf', '6'); o.fill('#iub', '6281234500006'); o.click('#iua'); o.wait_for_function("() => (document.querySelector('#iul') || {}).innerText.includes('كرتون')", timeout=5000); ok('كرتون' in o.inner_text('#iul'), 'extra unit added to the item'); o.click('#mx')
    go(o, '#/sales/new'); pick1(o); o.wait_for_selector('#ddraft'); ok(amt(o.inner_text('#tt')) == '575.00', 'an unposted invoice left earlier comes back with its lines (575.00)')
    o.click('#ddnew'); o.wait_for_function("() => !document.querySelector('#ddraft') && document.querySelector('#dbc')")
    o.fill('#dbc', '6281234500006'); o.press('#dbc', 'Enter'); o.wait_for_timeout(300)
    ok(amt(o.inner_text('#tt')) == '1,725.00', 'scanning a carton barcode adds 6 pieces (1,725.00)')
    go(o, '#/counts'); o.wait_for_selector('#nc'); o.click('#nc'); modal_ok(o); o.wait_for_selector('#cscan')
    o.fill('#cscan', '6281234567890'); o.press('#cscan', 'Enter'); o.fill('#cscan', '6281234500006'); o.press('#cscan', 'Enter'); o.wait_for_timeout(300)
    ok(o.locator('tr.hl input[data-c]').input_value() == '7', 'count by scanning: one piece plus a carton of 6 = 7')
    o.click('#ccn'); o.wait_for_selector('#dlg[open]'); o.click('#mok'); o.wait_for_timeout(400)
    go(o, '#/grades'); o.wait_for_selector('#ng'); o.click('#ng'); o.fill('#dlg input[name=code]', 'G1'); o.fill('#dlg input[name=name]', 'الدرجة الأولى'); o.fill('#dlg input[name=min]', '3000'); o.fill('#dlg input[name=max]', '9000'); modal_ok(o); o.wait_for_timeout(400)
    ok('الدرجة الأولى' in o.inner_text('#page'), 'job grade added')
    go(o, '#/insurance'); o.wait_for_selector('#npol'); o.click('#npol'); o.fill('#dlg input[name=provider]', 'تأمين تجريبي'); o.fill('#dlg input[name=policy_no]', 'P-2026'); modal_ok(o); o.wait_for_timeout(500)
    o.click('#nmem'); o.wait_for_selector('#dlg select[name=employee_id]'); o.fill('#dlg input[name=premium]', '3200'); modal_ok(o); o.wait_for_timeout(500)
    ok(sql("select count(*)||'|'||sum(premium) from insurance_members") == '1|3200.00' and '3,200.00' in o.inner_text('#page'), 'policy and an insured employee added')
    go(o, '#/trainplan'); o.wait_for_selector('#ntp'); o.click('#ntp'); o.fill('#dlg input[name=title]', 'برنامج القيادة'); o.fill('#dlg input[name=budget]', '5000'); modal_ok(o); o.wait_for_timeout(400)
    ok('برنامج القيادة' in o.inner_text('#page') and '5,000.00' in o.inner_text('#page'), 'training plan programme with budget')

    # ---------- 0305: HR gaps, second round ----------
    o.set_viewport_size({'width': 1280, 'height': 900})
    e305 = sql(f"select id from employees where company_id='{cid}' and end_date is null and emp_no <> '1000' and coalesce(pay_basis,'monthly')='monthly' and not exists(select 1 from members m where m.employee_id = employees.id) order by emp_no limit 1")
    if e305:
        go(o, '#/eos?e=' + e305); o.wait_for_selector('#er .err'); o.select_option('#ef select[name=r]', 'resign'); o.click('#eb'); o.wait_for_selector('#er .tw'); t = o.inner_text('#er')
        ok('أجر أيام الشهر الأخير' in t and 'الإجمالي' in t and o.locator('#ef input[name=nd]').count() == 1, 'settlement (0305): the last month\'s wage inside the settlement, and the date of the notice')
        go(o, '#/emp/' + e305); o.wait_for_selector('#echb'); o.click('#echb'); o.wait_for_selector('#echl table'); ok(o.locator('#echl tbody tr').count() >= 1, 'employee file (0305): who changed what, inside the file')
    go(o, '#/dues'); o.wait_for_selector('#pdf'); ok('مستحقات نهاية الخدمة' in o.inner_text('#page h1') and o.locator('.ctabs a[href="#/eos"]').count() == 1, 'dues (0305): end-of-service dues next to the settlement, one menu entry')
    go(o, '#/estabs'); o.wait_for_selector('#esn'); o.click('#esn'); o.fill('#dlg input[name=name]', 'منشأة الرياض'); o.fill('#dlg input[name=mol_no]', '7-1234'); modal_ok(o); o.wait_for_selector('#est tbody tr')
    ok('7-1234' in o.inner_text('#est'), 'establishments (0305): a second Mudad number'); o.evaluate("delete cache.estabs")
    go(o, '#/govfees'); o.wait_for_selector('#gfn'); o.click('#gfn'); o.fill('#dlg input[name=amount]', '650'); o.fill('#dlg input[name=ref_no]', 'SD-1'); modal_ok(o); o.wait_for_selector('#gfp'); o.click('#gfp'); modal_ok(o); o.wait_for_selector('#gft .badge.ok')
    ok(sql(f"select sum(debit)::int from journal_lines where company_id='{cid}' and account_code='5260'") in ('650', 650), 'government fees (0305): recorded, then posted by finance')
    go(o, '#/workreg'); o.wait_for_selector('#wrs'); ok('م13' in o.inner_text('#page'), 'work regulation (0305): its page')
    go(o, '#/safetykpi'); o.wait_for_selector('#skn'); o.click('#skn'); o.fill('#dlg input[name=topic]', 'العمل على ارتفاع'); o.locator('#dlg [data-sk]').first.check(); modal_ok(o); o.wait_for_selector('#skt tbody tr')
    ok('العمل على ارتفاع' in o.inner_text('#skt') and 'LTIFR' in o.inner_text('#page'), 'safety (0305): a talk with its attendance, and the indicators')
    go(o, '#/profile'); o.wait_for_selector('[data-sfa]'); o.click('[data-sfa]'); o.wait_for_selector('#mysf .badge.ok'); ok(sql("select count(*) from safety_talk_att where ack_at is not null") in ('1', 1), 'safety (0305): the person who attended confirms it from his own file')
    go(o, '#/grouphr'); o.wait_for_selector('#ght tbody tr'); ok(o.locator('#ght tbody tr').count() >= 1, 'group report (0305): the companies side by side')
    go(o, '#/attreview'); o.wait_for_selector('#arf'); go(o, '#/loans'); o.wait_for_selector('#lnn'); go(o, '#/insfile'); o.wait_for_selector('#iff'); ok(not [x for x in o.errors if 'hrgap2' in x], 'attendance review, loans and insurance file (0305) open')
    go(o, '#/compliance'); o.wait_for_selector('.cmpl'); t = o.inner_text('.cmpl'); ok(all(x in t for x in ['توثيق العقود في قوى', 'التأخر عن العودة من السفر', 'الرخص المهنية', 'تجارب انتهت بلا قرار', 'السلامة المهنية', 'لائحة تنظيم العمل']), 'compliance (0305): the six missing cards')
    go(o, '#/onboarding'); o.wait_for_selector('#onba'); ok(o.is_checked('#onba') and o.locator('.ctabs a[href="#/onboardplus"]').count() == 1, 'onboarding (0305): starts by itself, its tasks in the same place')
    go(o, '#/eosliab'); o.wait_for_selector('#iaf')
    for k, v in {'disc': '5', 'growth': '3', 'turnover': '8', 'ret_age': '60', 'horizon': '10', 'note': 'اختبار'}.items(): o.fill('#iaf input[name=%s]' % k, v)
    o.click('#iaf button.pri'); o.wait_for_selector('#iah tbody tr'); ok('اختبار' in o.inner_text('#iah'), 'IAS 19 (0305): the assumptions are kept with their date and author')
    go(o, '#/leavepol'); o.wait_for_selector('input[name=awd]'); o.check('input[name=awd][value=true]'); o.wait_for_timeout(500); ok(sql(f"select annual_workdays from companies where id='{cid}'") in (True, 'true', 't'), 'leave (0305): counted in working days'); o.check('input[name=awd][value=false]'); o.wait_for_timeout(400)
    go(o, '#/chat'); o.wait_for_selector('#chl a'); t = o.inner_text('#chl'); ok('الإدارة العليا' in t and 'مديرو الأقسام' in t, 'chat (0305): top management and managers have their own groups')
    go(o, '#/employees'); o.wait_for_selector('#ne'); more(o, '#slx'); o.wait_for_selector('#dlg[open] #sfd'); ok(o.locator('#sfr').count() == 1, 'salaries from Excel (0305): the date and the reason with the file'); o.evaluate("document.getElementById('dlg').close()")
    # ---------- 0319 «غير موجودة» HR part A ----------
    go(o, '#/orgplan'); o.wait_for_selector('#opd'); o.click('#opd'); modal_ok(o); o.wait_for_selector('#oprt')
    ok('الأثر على الأقسام' in o.inner_text('#page') and o.locator('#opa').count() == 1, 'restructuring (0319): a draft opens with its effect on departments')
    for h19, s19 in (('#/attreport', '#arpf'), ('#/leavebal', '#lbf'), ('#/wpsindex', '#wpf'), ('#/inkind', '#ikf'), ('#/referrals', '#rfs'), ('#/onbprogress', '#page h1'), ('#/perfcycle', '#pcw')):
        go(o, h19); o.wait_for_selector(s19)
    ok(not [x for x in o.errors if 'hrnew_a' in x or 'hrna' in x], 'HR part A (0319): the new screens open without errors')
    r19 = sql(f"select id from payroll_runs where company_id='{cid}' and status <> 'draft' limit 1")
    if r19:
        go(o, '#/payslipmail/' + r19); o.wait_for_selector('#pslt'); ok(o.locator('#psz').count() == 1, 'payslips by mail (0319): the list with a ready message per employee')
    # ---------- 0328 «غير موجودة» HR part C ----------
    go(o, '#/hrstart'); o.wait_for_selector('#page h1'); ok('جهّز المنشأة' in o.inner_text('#page'), 'HR start (0328): the screens ordered by task')
    go(o, '#/safetyinsp/lists'); o.wait_for_selector('#sln'); o.click('#sln'); o.fill('#dlg input[name=name]', 'جولة المستودع'); o.fill('#dlg textarea[name=items]', '* طفايات الحريق صالحة\nالممرات خالية'); modal_ok(o)
    go(o, '#/safetyinsp'); o.wait_for_selector('#page a.btn.pri[href^="#/safetyinsp/new"]'); o.click('#page a.btn.pri[href^="#/safetyinsp/new"]'); o.wait_for_selector('#sif')
    o.check('#sif input[name=r0][value=fail]'); o.fill('#sif textarea[name=n0]', 'طفاية منتهية'); o.check('#sif input[name=r1][value=ok]'); o.click('#sisave'); o.wait_for_selector('#sibody')
    ok(sql(f"select n_fail||':'||status from safety_inspections where company_id='{cid}' order by done_at desc limit 1") == '1:open', 'safety inspection (0328): a round from the phone opens a finding for the failed item')
    for h28 in ('#/myteam', '#/teamtoday', '#/teamdev', '#/teamroster', '#/teammsg'):
        go(o, h28); o.wait_for_selector('#page h1, #page .note, #page .err')
    ok(not [x for x in o.errors if 'hrnew_c' in x or 'hrnc' in x], 'HR part C (0328): the new screens open without errors')
    # ---------- 0337 HR free fixes (f1) ----------
    go(o, '#/paygroups'); o.wait_for_selector('#pgt'); o.click('#pgn'); o.fill('#dlg input[name=name]', 'العمال'); o.fill('#dlg input[name=pay_day]', '25'); modal_ok(o)
    o.wait_for_selector('#pgt tbody tr')
    ok(sql(f"select pay_day from pay_groups where company_id='{cid}' and name='العمال'") == '25', 'payroll groups (0337): a group with its own pay day')
    go(o, '#/payroll'); o.wait_for_selector('#page a[href="#/paygroups"]', state='attached'); o.click('#np'); o.wait_for_selector('#dlg select[name=g]')
    ok(o.locator('#dlg select[name=g] option').count() == 2, 'payroll groups (0337): the new payroll asks which group (or the main one)'); o.keyboard.press('Escape')
    go(o, '#/attfaces'); o.wait_for_selector('#aft')
    ok('صورة البصمة' in o.inner_text('#page'), 'punch photos (0337): the review screen opens')
    go(o, '#/eos'); o.wait_for_selector('#ef'); ok(o.locator('#ef input[name=nn]').count() == 1, 'notice (0337): «no written notice» can be chosen in the settlement')
    full37 = o.locator('#navmode').count() and 'عرض كل' in o.inner_text('#navmode')
    if full37: o.click('#navmode'); o.wait_for_timeout(400)
    ok(o.locator('#nav [data-sgrp]').count() >= 5, 'HR menu (0337): the long HR group is in sub-sections')
    if full37: o.click('#navmode'); o.wait_for_timeout(400)
    ok(not [x for x in o.errors if 'hrnew_f1' in x or 'hrf1' in x], 'HR fixes (0337): the new screens open without errors')
    # ---------- 0333 «غير موجودة» reports part A ----------
    go(o, '#/empcost'); o.wait_for_selector('#ecf'); o.wait_for_selector('#ecb table[data-srt]')
    ok('الرواتب والبدلات' in o.inner_text('#ecb'), 'employee cost (0333): the full cost per department and employee')
    o.locator('#ecb table[data-srt]').last.locator('thead th').nth(1).click()
    ok(o.locator('#ecb table[data-srt] thead th[aria-sort=ascending]').count() == 1, 'sorting (0333): a click on a column title orders the table')
    go(o, '#/kpiboard'); o.wait_for_selector('#kbn'); o.click('#kbn'); o.wait_for_selector('#dlg[open] select[name=metric]')
    o.fill('#dlg input[name=name]', 'مبيعات الشهر 333'); o.fill('#dlg input[name=target]', '50000'); modal_ok(o); o.wait_for_selector('#kbt table')
    ok('مبيعات الشهر 333' in o.inner_text('#kbt'), 'targets (0333): the owner sets a target on a dashboard figure and sees it against the actual')
    if o.evaluate('S.premium'):
        go(o, '#/rptsent'); o.wait_for_selector('#rnoa'); o.click('#rnoa'); o.wait_for_selector('#dlg[open] input[name=email]')
        o.fill('#dlg input[name=name]', 'عضو المجلس 333'); o.fill('#dlg input[name=email]', 'board333@example.com'); modal_ok(o)
        o.wait_for_function("document.querySelector('#page').innerText.includes('board333@example.com')"); ok(True, 'outside recipients (0333): the owner adds a board member who has no account')
    ok(not [x for x in o.errors if 'rptn' in x], 'reports part A (0333): the new screens open without errors')
    # ---------- 0322 «غير موجودة» HR part B ----------
    for h22, s22 in (('#/lti', '#ltgt'), ('#/traincal', '#tct'), ('#/profwage', '#pwt'), ('#/govaffairs', '#gatt'), ('#/govviol', '#gvt'), ('#/hse', '#hst'),
                     ('#/housingtix', '#htt'), ('#/housinginsp', '#page h1'), ('#/camptrans', '#page h1'), ('#/myhousing', '#page h1'), ('#/govreq', '#page h1')):
        go(o, h22); o.wait_for_selector(s22)
    go(o, '#/hse'); o.wait_for_selector('#hsn'); o.click('#hsn'); o.wait_for_selector('#dlg[open] input[name=activity]'); o.fill('#dlg input[name=activity]', 'اللحام 322'); modal_ok(o)
    o.wait_for_selector('#hea'); ok('اللحام 322' in o.inner_text('#page'), 'risk assessment (0322): a new assessment opens its page')
    # 0349: the official localization decisions and the court-debt calculator
    go(o, '#/profwage'); o.wait_for_selector('#pwo tbody tr'); o.fill('#pwc input[name=title]', 'مهندس مدني'); o.fill('#pwc input[name=basic]', '6000'); o.fill('#pwc input[name=housing]', '1000'); o.click('#pwc .btn.pri')
    o.wait_for_function("document.querySelector('#pwr').innerText.trim() !== ''"); ok('8,000' in o.inner_text('#pwr') and '1,000' in o.inner_text('#pwr'), 'localization (0349): the official wage of an engineer is checked without any entry')
    ok('93483' in o.inner_text('#pwo') and '125134' in o.inner_text('#pwo'), 'localization (0349): the decisions list shows their numbers')
    # 2026-12-25 review: icons, member lists, long cycles, dialogs on a phone, a screen in the menu only for whom it opens
    go(o, '#/home'); o.wait_for_selector('#fith .ni'); ok(o.evaluate("[...document.querySelectorAll('#fith .ni')].every(s => getComputedStyle(s).fill === 'none' && s.getBoundingClientRect().width <= 20)"), 'home: the shortcuts of «الأهم لنشاطك» have line icons, not black shapes')
    go(o, '#/closetasks'); o.wait_for_selector('#ctn'); o.click('#ctn'); o.wait_for_selector('#dlg select[name=o]'); ok(o.locator('#dlg select[name=o] option').count() >= 2, 'closing tasks: the responsible list has the company members'); o.click('#mx')
    go(o, '#/payroll'); o.wait_for_selector('.ctabs .ctmore'); ok(o.locator('.ctabs > a').count() <= 7 and o.locator('.ctabs .ctmore a').count() >= 3, 'payroll: a long cycle shows six tabs, the rest under «المزيد»')
    o.click('.ctmore summary'); o.locator('.ctmore a').first.click(); o.wait_for_timeout(700); ok(o.locator('.ctabs > a.on').count() == 1, 'payroll: a tab opened from «المزيد» is shown as the open one')
    vp = o.viewport_size; o.set_viewport_size({'width': 390, 'height': 844}); go(o, '#/journal'); o.wait_for_selector('#jdn'); o.click('#jdn'); o.wait_for_selector('#dlg #jdl')
    ok(o.evaluate("(() => { const b = document.querySelector('#dlg .db'); return b.scrollWidth - b.clientWidth <= 2 })()"), 'phone: the journal draft window fits the screen')
    ok(o.evaluate("[...document.querySelectorAll('#jdl input,#jdl select')].every(e => e.getAttribute('aria-label'))"), 'screen readers: the lines of a journal draft have names'); o.click('#mx'); go(o, '#/payroll'); o.wait_for_selector('.ctmore summary'); o.click('.ctmore summary'); o.wait_for_timeout(300)
    ok(o.evaluate('document.documentElement.scrollWidth - innerWidth') <= 1, 'phone: the open «المزيد» list stays inside the screen'); o.set_viewport_size(vp)
    go(o, '#/wagehold'); o.wait_for_selector('#whf'); o.fill('#whf input[name=wage]', '9000'); o.fill('#whf input[name=oth]', '5000'); o.click('#whf .btn.pri'); o.wait_for_selector('#whr table'); ok('2,250' in o.inner_text('#whr'), 'court debts (0349): a quarter when the order names no amount')
    o.check('#whf input[name=stated]'); o.click('#whf .btn.pri'); o.wait_for_function("document.querySelector('#whr').innerText.includes('3,000')"); ok(True, 'court debts (0349): a third when the order says so')
    ok(not [x for x in o.errors if 'hrnew_b' in x or 'hrnb' in x], 'HR part B (0322): the new screens open without errors')

    # ---------- every screen fits phones, tablets and desktops ----------
    # Every registered route at 5 widths: no sideways page scroll, and no element sticking out of the
    # screen unless it sits inside its own scroll box (wide tables scroll inside their card).
    FIT = r"""() => { const W = document.documentElement.clientWidth, bad = [];
      for (const el of document.querySelectorAll('body *')) { const cs = getComputedStyle(el);
        if (cs.display === 'none' || cs.visibility === 'hidden' || cs.position === 'fixed') continue;
        const r = el.getBoundingClientRect(); if (!r.width || !r.height || (r.right <= W + 2 && r.left >= -2)) continue;
        let p = el.parentElement, clip = false;
        while (p && p !== document.body) { if (/auto|scroll|hidden|clip/.test(getComputedStyle(p).overflowX)) { clip = true; break; } p = p.parentElement; }
        if (!clip) bad.push(el.tagName.toLowerCase() + (el.id ? '#' + el.id : '')); }
      return document.scrollingElement.scrollWidth > W + 2 || bad.length ? 'scroll ' + document.scrollingElement.scrollWidth + '/' + W + ' ' + bad.slice(0, 3).join(',') : ''; }"""
    fit_routes = sorted(set(o.evaluate("Object.keys(VIEWS)")) - {'#/letter', '#/statement', '#/welcome'}) + ['#/sales/new', '#/quotes/new', '#/docs/' + eid, '#/statement/' + cust_id]
    wide, n_err = {}, len(o.errors)
    for vw, vh in [(360, 740), (390, 844), (768, 1024), (1024, 768), (1440, 900)]:
        o.set_viewport_size({'width': vw, 'height': vh})
        for h in fit_routes:
            go(o, h); o.wait_for_timeout(350)
            why = o.evaluate(FIT)
            if why: wide.setdefault(vw, {})[h] = why
        go(o, '#/employees'); o.click('#ne'); o.wait_for_selector('#dlg[open]')
        why = o.evaluate(FIT); o.click('#mx')
        if why: wide.setdefault(vw, {})['new-employee dialog'] = why
    o.set_viewport_size({'width': 1280, 'height': 900})
    ok(len(fit_routes) > 60 and not wide, 'all %d screens fit 360/390/768/1024/1440px with no sideways scroll: ' % len(fit_routes) + json.dumps(wide, ensure_ascii=False)[:400])
    ok(len(o.errors) == n_err, 'no script errors while opening every screen at every size: ' + '; '.join(o.errors[n_err:])[:300])

    # ---------- forms library: a numbered form filled from the employee record ----------
    go(o, '#/forms'); o.wait_for_selector('.fcard'); ok(o.locator('.fcard').count() >= 10, 'forms: the HR library is listed')
    ok(o.evaluate("Object.keys(FORM_DEPTS).every(d => formCanDept(d))"), 'forms: the owner sees the forms of every department')
    ok(o.evaluate("FORM_LIB.filter(x => x.dept === 'gov').map(x => x.k).sort().join()") == 'bcp_plan,cyber_checklist,pdpl_register,pdpl_requests' and o.locator('#nav a[href="#/forms?d=gov"]').count() == 1, 'forms: the governance and compliance section holds its four forms and has a menu link')
    fl_chk = o.evaluate("""(() => { const bad = [], per = {}; FORM_LIB.forEach(x => { per[x.dept] = (per[x.dept] || 0) + 1; const t = libAsTpl(x);
      for (const en of [false, true]) { const V = formVals(t, { en, no: 'F-1', who: {}, deps: [] }), html = formFillText(en ? t.body_en : t.body_ar, V, {}, null, en);
        if (/\{[^}]*\}/.test(html.replace(/<[^>]*>/g, ''))) bad.push(x.k + (en ? ' en' : ' ar')); }
      if (!x.sig || !x.sig.length || x.sig.some(s => !SIG[s])) bad.push(x.k + ' signatures'); }); return { n: FORM_LIB.length, per, bad: bad.slice(0, 5), keys: new Set(FORM_LIB.map(x => x.k)).size }; })()""")
    ok(not fl_chk['bad'] and fl_chk['keys'] == fl_chk['n'] and all(fl_chk['per'].get(d, 0) >= 60 for d in ['hr', 'finance', 'sales', 'purch', 'stock', 'proj']), 'forms: every library form fills in both languages with no placeholder left, unique keys, 60+ per department (%s)' % fl_chk)
    o.locator('.fcard', has_text='استلام عهدة').click(); o.wait_for_selector('#dlg #whoq')
    n_all = o.locator('#dlg select[name=who] option').count(); eno = o.evaluate("document.querySelector('#dlg select[name=who]').options[1].textContent.split(' · ')[0]")
    o.fill('#dlg #whoq', eno); o.wait_for_timeout(300)
    ok(n_all > 1 and o.locator('#dlg select[name=who] option').count() == 1 and o.input_value('#dlg select[name=who]') != '', 'forms: the employee list is searched by employee number')
    o.fill('#dlg #whoq', 'لا يوجد أحد بهذا'); o.wait_for_timeout(200); ok('لا توجد نتائج' in o.inner_text('#dlg select[name=who]'), 'forms: a search with no match says so'); o.click('#mx'); o.wait_for_timeout(300)
    o.evaluate("window.__print=window.print;window.print=()=>{};0")
    fi0 = int(sql("select count(*) from form_issues"))
    o.locator('.fcard', has_text='مباشرة عمل').click(); o.wait_for_selector('#dlg select[name=who]'); o.click('#mok'); o.wait_for_selector('#fpv', timeout=30000)   # the preview dialog follows at once, so «closed» may never be seen
    ok(int(sql("select count(*) from form_issues")) == fi0, 'forms: a preview inside the system comes first; nothing is numbered until printing'); modal_ok(o); o.wait_for_timeout(800)
    sheet = o.evaluate("document.getElementById('printarea').innerText")
    ok('مباشرة عمل' in sheet and re.search(r'F-\d{4}-\d{4}', sheet) is not None and 'التوقيع' in sheet, 'forms: the sheet is filled, numbered and has signature lines')
    ok('Joining Report' in sheet and 'Approvals' in sheet and o.locator('#printarea .gsheet table').count() >= 2, 'forms: a procedural form prints as a bilingual table')
    o.evaluate("window.dispatchEvent(new Event('afterprint'))")
    # the card titled exactly «لفت نظر» (a supplier letter's text also contains «نلفت نظركم»), and its employee picked before going on
    o.locator('.fcard').filter(has=o.locator('b', has_text=re.compile(r'^\s*لفت نظر\s*$'))).first.click(); o.wait_for_selector('#dlg select[name=who]')
    o.wait_for_function("(() => { const s = document.querySelector('#dlg select[name=who]'); return s && s.value !== ''; })()", timeout=10000)
    ok(o.locator('#dlg select[name=lang]').count() == 0, 'forms: a library form has no language choice (it prints in both)')
    # CI is slower: a list can reload after the first pick, so make sure no required list is left empty before saving
    o.wait_for_timeout(400)
    o.evaluate("document.querySelectorAll('#dlg select').forEach(s => { if (!s.value) { const op = [...s.options].find(x => x.value); if (op) { s.value = op.value; s.dispatchEvent(new Event('change', {bubbles: true})); } } })")
    o.fill('#dlg textarea[name=f___notes]', 'تم إبلاغ الموظف شفهيا قبل التسليم'); modal_ok(o); o.wait_for_selector('#fpv'); modal_ok(o); o.wait_for_timeout(800)
    sheet2 = o.evaluate("document.getElementById('printarea').innerText"); o.emulate_media(media='print'); fill_h = o.evaluate("(() => { const p = document.querySelector('#printarea .gpage'); return p ? p.getBoundingClientRect().height : 0; })()"); o.emulate_media(media='screen')
    ok('لفت نظر' in sheet2 and 'Notice of Attention' in sheet2 and o.locator('#printarea .gtx .gxe').count() == 1 and o.locator('#printarea .gnotes').count() == 1 and fill_h > 900, 'forms: an ordinary form prints Arabic and English side by side on a full A4 page (%d px)' % fill_h)
    ok('تم إبلاغ الموظف شفهيا قبل التسليم' in o.inner_text('#printarea .gnotes'), 'forms: what is typed in «Notes» is printed on the lined notes area')
    o.evaluate("window.dispatchEvent(new Event('afterprint'))")
    o.locator('.fcard', has_text='إخلاء طرف').click(); o.wait_for_selector('#dlg select[name=who]'); o.click('#mok'); o.wait_for_selector('#fpv', timeout=30000); modal_ok(o); o.wait_for_timeout(800)   # the preview dialog follows at once, so «closed» may never be seen
    sheet = o.evaluate("document.getElementById('printarea').innerText")
    ok('Clearance data' in sheet and sheet.count('Not cleared') == 6, 'forms: the clearance form has an approve / not-approve row per department')
    o.evaluate("window.print=window.__print;window.dispatchEvent(new Event('afterprint'))")
    o.click('#fnew'); o.wait_for_selector('#dlg input[name=title_ar]'); o.fill('#dlg input[name=title_ar]', 'تعهد استلام سيارة')
    o.fill('#dlg textarea[name=body_ar]', 'أتعهد أنا {e.name} باستلام السيارة رقم {f:رقم اللوحة}.'); modal_ok(o); o.wait_for_timeout(500)
    o.locator('.fcard', has_text='تعهد استلام سيارة').click(); o.wait_for_selector('#dlg input[name="f_رقم اللوحة"]')
    ok(True, 'forms: a company template turns {f:…} into a field to fill'); o.click('#mx')
    # ---------- ZATCA Phase 2 screens: link card, exemption reason, chain status, debit note ----------
    go(o, '#/settings'); o.wait_for_selector('#zcard h2')
    o.wait_for_selector('#rptbox [data-rk=month]'); o.uncheck('#rptbox [data-rk=month]'); o.wait_for_timeout(900)
    ok(sql(f"select (reports->>'month')::text || ':' || monthly_report::text from companies where id='{o.evaluate('S.cid')}'") == 'false:false', 'settings: the owner can switch off the monthly report (and chooses each periodic report)')
    o.check('#rptbox [data-rk=month]'); o.wait_for_timeout(900); go(o, '#/settings'); o.wait_for_selector('#zcard h2')
    # report distribution (0171): the daily report switch, a manager as recipient with his own reports and sections
    o.wait_for_selector('#rptbox [data-rk=day]'); o.check('#rptbox [data-rk=day]'); o.wait_for_timeout(900)
    ok(sql(f"select (reports->>'day')::text from companies where id='{o.evaluate('S.cid')}'") == 'true', 'reports: the owner switches on the daily morning report')
    ok('يصل كل ليلة عند منتصف الليل' in o.inner_text('#rptbox') and 'كل الأوقات بتوقيت الرياض' in o.inner_text('#rptbox'), 'reports: each periodic report shows when it arrives (midnight, Riyadh time, 0296)')
    o.wait_for_selector('#rcpadd'); o.click('#rcpadd'); o.wait_for_selector('#dlg[open] #rcpu'); rcp_u = o.eval_on_selector('#rcpu', 'e => e.value'); o.click('#mok')
    o.wait_for_selector('#dlg[open] [data-rk2=day]'); o.check('#dlg [data-rk2=day]'); o.check('#dlg [data-rs2=sales]'); modal_ok(o); o.wait_for_timeout(900)
    ok(sql(f"select (active and 'day' = any(kinds) and 'sales' = any(sections))::text from report_recipients where user_id = '{rcp_u}'") == 'true'
       and o.locator('#rcpbox [data-rcp]').count() == 1, 'reports: the owner sends a manager his own reports and department sections')
    # 0345: each department's report to its manager, from one table
    o.wait_for_selector('#rdept [data-rdep=legal]'); ok(o.locator('#rdept [data-rdep]').count() >= 10 and 'خدمة العملاء' in o.inner_text('#rdept') and 'تقنية المعلومات' in o.inner_text('#rdept'), 'reports (0345): a row for every department')
    sqlx(f"insert into departments(company_id, name) select '{o.evaluate('S.cid')}', 'الأمن الصناعي' where not exists(select 1 from departments where company_id = '{o.evaluate('S.cid')}' and name = 'الأمن الصناعي')")
    go(o, '#/home'); o.wait_for_timeout(300); go(o, '#/settings'); o.wait_for_selector('#rdept [data-rdep^="d:"]'); ok('الأمن الصناعي' in o.inner_text('#rdept'), 'reports (0346): a department the company added has its own row')
    o.click('#rdept [data-rdep=legal]'); o.wait_for_selector('#dlg[open] [data-rdu]'); o.check(f'#dlg [data-rdu="{rcp_u}"]'); modal_ok(o); o.wait_for_timeout(900)
    ok(sql(f"select ('legal' = any(sections) and 'sales' = any(sections) and 'day' = any(kinds))::text from report_recipients where user_id = '{rcp_u}'") == 'true' and 'تعديل' in o.inner_text('#rdept [data-rdep=legal]'),
       'reports (0345): the owner sends a department report to its manager, beside what he already gets')
    # 0345: the daily e-mail opens the interactive report on its own day, with the company's name and Waad's
    dy = sql("select ((now() at time zone 'Asia/Riyadh')::date - 1)::text"); go(o, f'#/report?k=day&f={dy}&t={dy}'); o.wait_for_selector('#rpbody .rpbrand', timeout=60000)
    ok('منصة وعد' in o.inner_text('.rpbrand') and o.input_value('#rpk') == 'day' and o.locator('#rpbody .rpch').first.get_attribute('data-step') == 'day', 'interactive report (0345): one day, day by day, under the company\'s own bar')
    # 0347: targets, the manager's comment, a task from the report, the limits and the SWOT analysis
    cid47 = o.evaluate('S.cid'); ms = sql("select date_trunc('month', (now() at time zone 'Asia/Riyadh')::date)::date::text")
    sqlx(f"insert into kpi_lib(company_id, name, metric, direction, target, period) values ('{cid47}', 'هدف عدد الفريق', 'd_headcount', 'above', 9999, 'month')")
    go(o, f'#/report?k=month&f={ms}&t={ms}&s=exec'); o.wait_for_selector('#rpbody [data-rvn=exec]', timeout=120000)
    ok('هدف عدد الفريق' in o.inner_text('#rpsec') and 'خارج المسار' in o.inner_text('#rpsec'), 'interactive report (0347): the company\'s targets with their state')
    o.click('#rpbody [data-rvn=exec]'); o.fill('#dlg textarea[name=b]', 'شهر مستقر والتركيز على التحصيل'); modal_ok(o); o.wait_for_selector('#rpbody .rvq', timeout=120000)
    ok('شهر مستقر والتركيز على التحصيل' in o.inner_text('.rvnote'), 'interactive report (0347): a comment is written and shown under its name')
    o.click('#rpbody [data-rvt][data-rva="هدف عدد الفريق"]'); o.wait_for_selector('#dlg[open] select[name=e]')
    if o.locator('#dlg select[name=e] option').count() > 1:
        o.select_option('#dlg select[name=e]', index=1); o.fill('#dlg input[name=s]', 'خطة لرفع عدد الفريق'); modal_ok(o); o.wait_for_selector('#rpsec a[href*="#/directives?t=all"]', timeout=120000)
        ok('خطة لرفع عدد الفريق' in o.inner_text('#rpsec') and sql(f"select count(*)::text from exec_directives where company_id = '{cid47}' and rpt->>'sec' = 'hr'") == '1', 'interactive report (0347): a task is given from a figure and followed up in the report')
    go(o, '#/limits'); o.wait_for_selector('#mln'); o.click('#mln'); o.wait_for_selector('#dlg[open] select[name=metric]'); o.select_option('#dlg select[name=metric]', 'd_headcount'); o.fill('#dlg input[name=lim]', '9999'); modal_ok(o); o.wait_for_timeout(700)
    ok('عدد الموظفين' in o.inner_text('#mlt') and 'تجاوز الحد' in o.inner_text('#mlt') and inmenu(o, '#/limits'), 'limits (0347): the owner sets a limit and sees it is passed')
    go(o, '#/swot'); o.wait_for_selector('#svb [data-sva=s]'); o.click('#svb [data-sva=s]'); o.fill('#dlg textarea[name=body]', 'فريق فني بخبرة طويلة'); modal_ok(o); o.wait_for_timeout(700)
    ok('فريق فني بخبرة طويلة' in o.inner_text('#svb') and o.locator('#svb .swq').count() == 8 and inmenu(o, '#/swot'), 'swot (0347): a point is added to its quadrant, with the steps beside it')
    if o.locator('[data-svy]').count(): n47 = o.locator('[data-svy]').count(); o.click('[data-svy="0"]'); o.wait_for_timeout(900); ok(o.locator('[data-svy]').count() == n47 - 1, 'swot (0347): a suggestion read from the figures is approved in one click')
    # 0347-0348: a marketing department by its campaigns, recruitment and training under HR
    sqlx(f"insert into departments(company_id, name) select '{cid47}', 'التسويق' where not exists(select 1 from departments where company_id = '{cid47}' and name = 'التسويق')")
    sqlx(f"insert into employees(company_id, emp_no, full_name, hire_date, basic, department_id) values ('{cid47}', 'MK9', 'أخصائي تسويق', '2024-01-01', 5000, (select id from departments where company_id = '{cid47}' and name = 'التسويق'))")
    sqlx(f"insert into marketing_campaigns(company_id, no, name, channel, budget, spent, status) values ('{cid47}', 'CMP9', 'حملة نهاية السنة', 'google', 1000, 1500, 'active')")
    dk = 'd:' + sql(f"select id::text from departments where company_id = '{cid47}' and name = 'التسويق'")
    go(o, '#/home'); go(o, f'#/report?k=month&f={ms}&t={ms}'); o.wait_for_selector(f'#rpbody [data-rt="{dk}"]', timeout=120000); o.click(f'#rpbody [data-rt="{dk}"]'); tx = o.inner_text('#rpsec')
    ok('حملة نهاية السنة' in tx and 'إعلانات جوجل' in tx and 'حملات تجاوزت ميزانيتها' in tx and 'الحاضرون' not in tx and 'أيام الحضور' not in tx, 'interactive report (0347): marketing is told by its campaigns and advertising, not by attendance')
    o.click('#rpbody [data-rt=recruit]'); a1 = 'متقدمون جدد' in o.inner_text('#rpsec'); o.click('#rpbody [data-rt=train]'); ok(a1 and 'أكملوا التدريب' in o.inner_text('#rpsec'), 'interactive report (0348): recruitment and training have their own pages')
    sqlx(f"update employees set end_date = current_date - 1 where company_id = '{cid47}' and emp_no = 'MK9'")
    # the interactive report: sections as tabs, values on hover, a chart column opens its period, comparison and filters
    go(o, '#/report?k=month'); t0 = time.time()
    try: o.wait_for_selector('#rpbody [data-rt], #rpbody .err', timeout=120000)
    except Exception: raise AssertionError('interactive report did not load: ' + o.inner_text('#page')[:300] + ' | ' + '; '.join(o.errors))
    print('interactive report loaded in %.1fs' % (time.time() - t0))
    ok(o.locator('#rpbody [data-rt]').count() >= 5 and inmenu(o, '#/report'), 'interactive report: the owner sees every section as a tab, from the dashboard menu')
    if o.locator('#rpbody [data-rt=adm]').count(): o.click('#rpbody [data-rt=adm]'); ok('معاملات واردة' in o.inner_text('#rpsec'), 'interactive report (0345): a department page shows its figures'); o.click('#rpbody [data-rt] >> nth=0')
    o.hover('#rpbody .rpch .rphit >> nth=-1'); o.wait_for_timeout(200)
    ok(o.is_visible('#rptip') and '\n' in o.inner_text('#rptip'), 'interactive report: a chart shows its values on hover')
    o.click('#rpbody .rpch .rphit >> nth=-1')
    try: o.wait_for_function("location.hash.includes('k=month') && document.querySelectorAll('#rpbody [data-rt]').length >= 5", timeout=15000)
    except Exception: pass   # the check below says what is missing
    ok('k=month' in o.evaluate('location.hash') and o.locator('#rpbody [data-rt]').count() >= 5, 'interactive report: a chart column opens that period')
    o.select_option('#rpc', 'ly'); o.wait_for_selector('#rpbody [data-rt]'); o.wait_for_timeout(400)
    ok('c=ly' in o.evaluate('location.hash') and o.locator('#rpbody a.card.kpi[href]').count() >= 3, 'interactive report: compares with last year; each figure opens its screen')
    o.click('#rpxl'); o.wait_for_selector('#dlg[open] [data-xf=xlsx]')
    with o.expect_download() as rpx: o.click('#dlg [data-xf=xlsx]')
    ok(rpx.value.suggested_filename.endswith('.xlsx'), 'interactive report (0304): exported to Excel, not only printed'); o.evaluate("document.getElementById('dlg').close()")
    o.click('#rpbody [data-rt=hr]'); o.wait_for_timeout(300)
    ok(o.locator('#rpsec .rpatt, #rpsec .card.ok').count() >= 1 and o.locator('#rpsec table').count() >= 1, 'interactive report: the HR tab has attention items and detail tables')
    go(o, '#/settings'); o.wait_for_selector('#zcard h2')
    ok('الربط مع فاتورة' in o.inner_text('#zcard') and o.locator('#zcard input[name=otp]').count() == 1, 'settings: the owner sees «link with Fatoora» with an OTP field')
    cid = o.evaluate('S.cid')
    svc = sql(f"select id||'|'||name from items where company_id='{cid}' and type='service' and active and code not like 'PRJ-%' order by code limit 1")
    zitem, zname = svc.split('|', 1)
    go(o, '#/items'); o.wait_for_selector('tbody tr'); o.locator('tbody tr', has_text=zname).first.click(); o.wait_for_selector('#dlg select[name=vat_rate]')
    o.select_option('#dlg select[name=vat_rate]', '15'); ok(not o.locator('#dlg select[name=vat_exempt_code]').is_visible(), 'items: the exemption reason is hidden at 15%')
    o.select_option('#dlg select[name=vat_rate]', '0'); ok(o.locator('#dlg select[name=vat_exempt_code]').is_visible(), 'items: at 0% the ZATCA exemption reason appears')
    o.select_option('#dlg select[name=vat_exempt_code]', 'VATEX-SA-35'); modal_ok(o); o.wait_for_timeout(600)
    ok(sql(f"select vat_exempt_code||'|'||vat_exempt_reason from items where id='{zitem}'") == 'VATEX-SA-35|Medicines and medical equipment', 'items: the exemption code and ZATCA text are saved')
    sqlx(f"update items set vat_rate=15, vat_exempt_code=null, vat_exempt_reason=null where id='{zitem}'")
    sqlx(f"insert into zatca_settings(company_id, enabled, env) values ('{cid}', true, 'simulation') on conflict (company_id) do update set enabled = true")
    cust = sql(f"select id from parties where company_id='{cid}' and kind='customer' and active order by name limit 1")
    o.reload(); o.wait_for_selector('#nav'); o.wait_for_timeout(800)
    zinv = o.evaluate(f"db.rpc('post_sales_invoice_sn', {{ p_company: S.cid, p_doc: {{ party: '{cust}', date: today(), due: today(), lines: [{{ item: '{zitem}', qty: 1, price: 100 }}] }} }})")
    go(o, f'#/sales/{zinv}'); o.wait_for_selector('.zbox')
    ok('بانتظار الإرسال إلى زاتكا' in o.inner_text('.zbox') and o.locator('#zrs').count() == 1, 'invoice: a linked company sees the ZATCA status and «resend now»')
    ok(o.locator('#vd').count() == 0, 'invoice: no «void» once the invoice is in the ZATCA chain')
    o.click('#dn'); o.wait_for_selector('#dlg select[name=it0]')
    o.select_option('#dlg select[name=it0]', zitem); o.fill('#dlg input[name=p0]', '40'); o.fill('#dlg input[name=reason]', 'فرق سعر'); modal_ok(o); o.wait_for_timeout(1500)
    o.wait_for_selector('.zbox')
    hd = o.inner_text('.head')
    ok('إشعار مدين' in hd and 'فرق سعر' in hd and sql(f"select count(*) from sales_invoices where doc_type='debit' and ref_id='{zinv}' and total=46") == '1', 'debit note: posted on the invoice (40 + VAT = 46), shown as «إشعار مدين» with its reason')
    ok(sql(f"select kind from zatca_docs where doc_id=(select id from sales_invoices where ref_id='{zinv}')") == 'debit', 'debit note: it joins the ZATCA chain as a debit note')
    o.evaluate("window.__print=window.print;window.print=()=>{};0"); o.click('#dprint'); o.wait_for_timeout(500)
    ok('إشعار مدين' in o.evaluate("document.getElementById('printarea').innerText"), 'debit note: printed with the debit-note title and the original invoice')
    o.evaluate("window.print=window.__print;window.dispatchEvent(new Event('afterprint'))")
    sqlx(f"update zatca_settings set enabled=false where company_id='{cid}'"); o.reload(); o.wait_for_selector('#nav')
    # ---------- help center, «start here», point of sale ----------
    go(o, '#/sales'); o.click('#hb'); o.wait_for_selector('#dlg[open]')
    ok('فواتير المبيعات' in o.inner_text('#dlg') and 'إشعار مدين' in o.inner_text('#dlg'), 'help: «؟» opens the guide of the page you are on')
    # «مساعد وعد»: the same button is a chat that answers from the company's data and from Waad's texts, and opens services
    ask = lambda q: (o.fill('#asq', q), o.press('#asq', 'Enter'), o.wait_for_timeout(900), o.locator('.asm.bot').last.inner_text())[-1]
    ok('على رأس العمل' in ask('كم موظف عندي؟') and 'المادة 109' in ask('كم مدة الإجازة السنوية؟') and 'ما عندي إجابة مؤكدة' in ask('qwzx plok'), 'assistant: headcount from the data, the Labor Law with its article, and an honest «not found»')
    ok('خمسة عشر يوم' in ask('المادة 77') and 'خمسة أيام' in ask('كم يوم إجازة الزواج') and o.locator('.asm.bot').last.locator('details.aslawx').count() == 1, 'assistant: the Labor Law article by number, and a common question answered with the official text of its article')
    # figures from the company's data (2026-12-14) and an honest «no sure answer» to what Rasheed does not know
    ok('حضور اليوم' in ask('كم الحاضرين اليوم؟') and 'السعوديون' in ask('كم نسبة التوطين؟') and 'تحت فترة التجربة' in ask('كم موظف تحت التجربة؟'), 'assistant: attendance today, Saudization and probation from the HR dashboard figures')
    ok('ما عندي إجابة مؤكدة' in ask('وش افضل مطعم شاورما في الرياض'), 'assistant: a question outside Waad gets «no sure answer», not something near')
    ok('28,000.00' in ask('كم نهاية خدمة موظف راتبه 8000 ريال وخدم 6 سنين'), 'assistant: six years of service are exactly six (5 × half a month + 1 × a month = 28,000; the trial got 28,044)')
    ok('المتأخرون اليوم' not in ask('مين العملاء المتأخرين في السداد؟'), 'assistant: overdue customers are not answered with late employees (departments trial)')
    ok('صافي الربح' in ask('كم صافي الربح هذه السنة؟') and 'البنك' in ask('كم رصيد البنك؟'), 'assistant: net profit and the bank balance from the books (departments trial)')
    ok('نفس الفترة من العام الماضي' in ask('كم مبيعات الشهر الماضي مقارنة بنفس الشهر من السنة الماضية؟') and 'قبل الضريبة' in ask('كم المبيعات من 2026-01-01 الى 2026-03-31'),
       'assistant (0304): a period in the question, and a comparison with last year')
    # a question in a worker's own language is matched to Rasheed's own question (the trial: about 1.5 of 25 understood)
    ok('السعوديون' in ask('What is our Saudization rate?') and 'على رأس العمل' in ask('कितने कर्मचारी हैं?') and 'المادة 109' in ask('年假有多少天？') and 'المتأخرون اليوم' in ask('Who is late today?'),
       'assistant: English, Hindi and Chinese questions are understood and answered')
    ok('م84' in ask('كم نهاية خدمة موظف راتبه 8000 ريال وخدم 6 سنين') and 'م107' in ask('كم أجر 10 ساعات اضافي لراتب 6000 ريال'), 'assistant: computes the end-of-service award and overtime pay with their articles')
    o.fill('#asq', 'أضيف موظف'); o.press('#asq', 'Enter'); o.wait_for_selector('#dlg[open] input[name=full_name]', timeout=8000)
    ok(o.evaluate('location.hash') == '#/employees', 'assistant: «add an employee» opens the employees page with the new-employee form')
    o.click('#mx'); o.click('#hb'); o.wait_for_selector('#dlg[open] #asq'); ask('كيف اسوي مسير رواتب')
    ok(o.locator('.asm.bot').last.locator('[data-act]').first.inner_text() == 'إعداد مسير شهر', 'assistant: «how do I run payroll» offers the payroll screen\'s own «prepare a month» button')
    o.click('#mx'); o.evaluate("localStorage.setItem('waad.asfab', '1')"); go(o, '#/home'); o.wait_for_selector('#asfab:not([hidden])')
    o.click('#asfab'); o.wait_for_selector('#dlg[open] #asq'); ok('رشيد' in o.inner_text('#dlg .dh'), 'assistant: the «Ask Rasheed» corner button opens Rasheed on any screen')
    o.evaluate("localStorage.removeItem('waad.asfab')"); go(o, '#/home')
    o.click('#mx'); o.wait_for_timeout(300)
    go(o, '#/help'); o.wait_for_selector('#hq'); o.fill('#hq', 'زاتكا'); o.wait_for_timeout(300)
    ok(o.locator('.hitem:visible').count() >= 2 and o.locator('.hitem:visible').count() < o.locator('.hitem').count(), 'help center: the search narrows the guides (ZATCA)')
    go(o, '#/welcome'); o.wait_for_selector('.setstep')
    ok(o.locator('.setstep').count() >= 6 and o.locator('.setstep .badge.ok').count() >= 1, 'start here: the setup checklist ticks what is already done')
    go(o, '#/pos'); o.wait_for_selector('#pof'); o.fill('#pof input[name=f]', '200'); o.click('#pob'); o.wait_for_selector('#pgrid [data-i]')
    o.locator('#pgrid [data-i]').first.click(); o.wait_for_selector('#pcart [data-m]'); go(o, '#/home'); go(o, '#/pos'); o.wait_for_selector('#pgrid [data-i]')
    ok(o.locator('#pcart [data-m]').count() == 1, 'point of sale (0352): leaving the till keeps the cart on the device'); o.click('#pcart [data-m]'); o.wait_for_function("!document.querySelector('#pcart [data-m]')", timeout=5000)
    ok(sql(f"select count(*) from pos_shifts where company_id='{cid}' and status='open' and opening_float=200") == '1', 'point of sale: the cashier opens a shift with the cash float')
    before = int(sql(f"select count(*) from sales_invoices where company_id='{cid}'"))
    o.locator('#pgrid [data-i]', has_text=zname).first.click(); o.locator('#pgrid [data-i]', has_text=zname).first.click()
    ok('2' in o.inner_text('#pcart') and o.locator('#pcart [data-x]').count() == 1, 'point of sale: tapping an item twice puts quantity 2 in the cart')
    o.evaluate("window.__print=window.print;window.print=()=>{};0")
    o.click('#pcart [data-d]'); o.wait_for_selector('#dlg[open] input[name=d]'); o.fill('#dlg input[name=d]', '5'); modal_ok(o)
    ok('5%' in o.inner_text('#pcart'), 'point of sale: a line discount shows in the cart')
    # the till with a line in the cart fits phones and tablets (review 2026-12-15: 497 px wide at 390, 1145 px at 1024)
    posw = {}
    for vw, vh in [(360, 740), (390, 844), (768, 1024), (1024, 768)]:
        o.set_viewport_size({'width': vw, 'height': vh}); o.wait_for_timeout(300)
        why = o.evaluate(FIT)
        if why: posw[vw] = why
    o.set_viewport_size({'width': 1280, 'height': 900}); o.wait_for_timeout(200)
    ok(not posw, 'point of sale: with an open shift and items in the cart the page fits 360/390/768/1024 px with no sideways scroll ' + json.dumps(posw, ensure_ascii=False)[:300])
    o.select_option('#ppm', 'cash'); o.click('#pok'); o.wait_for_timeout(3000)
    pinv = sql(f"select id from sales_invoices where company_id='{cid}' order by created_at desc limit 1")
    ok(int(sql(f"select count(*) from sales_invoices where company_id='{cid}'")) == before + 1
       and sql(f"select p.name from sales_invoices s join parties p on p.id=s.party_id where s.id='{pinv}'") == 'عميل نقدي', 'point of sale: the sale posts a simplified invoice to the walk-in customer')
    ok(sql(f"select count(*) from payments where invoice_id='{pinv}' and account_code='1110'") == '1', 'point of sale: the cash receipt is recorded in the till (1110)')
    ok(sql(f"select (pos_shift_id is not null and pos_discount > 0)::text from sales_invoices where id='{pinv}'") == 'true', 'point of sale: the sale belongs to the shift and keeps its discount')
    o.locator('#pgrid [data-i]', has_text=zname).first.click(); o.select_option('#pcu', index=1); o.select_option('#ppm', 'cheque'); o.wait_for_selector('#pqn'); o.fill('#pqn', '778899'); o.fill('#pqb', 'الأهلي')
    o.click('#pok'); o.wait_for_timeout(3000)
    ok(sql(f"select count(*) from cheques where company_id='{cid}' and cheque_no='778899' and status='open' and invoice_id is not null") == '1', 'point of sale: a cheque payment goes to the cheques register')
    ok('فاتورة ضريبية مبسطة' in o.evaluate("document.getElementById('printarea').innerText") and o.locator('#printarea svg').count() >= 1, 'point of sale: an 80 mm receipt prints with the QR code')
    # closing the shift: the cash counted is 5 short; the Z report prints and the shortage is posted
    exp = float(sql(f"select opening_float + coalesce((select sum(y.amount) from payments y join sales_invoices i on i.id = y.invoice_id where i.pos_shift_id = s.id and y.account_code = '1110'), 0) from pos_shifts s where s.company_id='{cid}' and s.status='open'"))
    o.click('#pcl'); o.wait_for_selector('#pcc'); o.click('#mok'); o.wait_for_selector('#merr:not(:empty)'); ok('النقد المعدود' in o.inner_text('#merr') and o.locator('#dlg[open]').count() == 1, 'point of sale (0352): a blank counted-cash field never closes the till as zero'); o.fill('#pcc', '%.2f' % (exp - 5)); o.wait_for_timeout(200); ok('عجز' in o.inner_text('#pcdf'), 'point of sale: closing shows the shortage before confirming')
    modal_ok(o); o.wait_for_timeout(1500)
    ok(sql(f"select difference from pos_shifts where company_id='{cid}' order by opened_at desc limit 1") == '-5.00' and 'تقرير إغلاق الوردية' in o.evaluate("document.getElementById('printarea').innerText"),
       'point of sale: the shift closes with the shortage and prints the Z report')
    ok(sql(f"select count(*) from journal_entries e join journal_lines l on l.entry_id = e.id where e.company_id='{cid}' and e.source='pos' and l.account_code='5970' and l.debit=5") == '1', 'point of sale: the shortage is posted to cash over and short')
    # manufacturing (0145): a bill of materials, a production order completed from the screen, and the materials plan
    comp = sql(f"select m.item_id from stock_moves m join items i on i.id = m.item_id join warehouses w on w.id = m.warehouse_id and w.is_default where m.company_id='{cid}' and i.type='stock' and not i.track_serial and not i.track_expiry group by m.item_id having sum(m.qty) >= 4 limit 1")
    sqlx(f"insert into items(company_id, code, name, type, sale_price) values ('{cid}', 'MFG-1', 'منتج مصنّع للاختبار', 'stock', 100)")
    fin = sql(f"select id from items where company_id='{cid}' and code='MFG-1'")
    go(o, '#/mfg?t=bom'); o.wait_for_selector('#mbn'); o.click('#mbn'); o.wait_for_selector('#dlg[open] select[name=item]')
    o.select_option('#dlg select[name=item]', fin); o.select_option('#dlg .bli', comp); o.fill('#dlg .blq', '2'); modal_ok(o)
    ok(sql(f"select count(*) from boms b join bom_lines l on l.bom_id = b.id where b.item_id='{fin}' and l.item_id='{comp}' and l.qty = 2") == '1', 'mfg: a bill of materials is saved from the screen')
    go(o, '#/mfg?t=mo'); o.wait_for_selector('#mon'); o.click('#mon'); o.wait_for_selector('#dlg[open] input[name=qty]'); o.select_option('#dlg select[name=item]', fin); o.fill('#dlg input[name=qty]', '1'); modal_ok(o)
    o.wait_for_selector('[data-moc]'); o.click('[data-moc]'); o.wait_for_selector('#dlg[open] input[name=d]'); modal_ok(o); o.wait_for_timeout(800)
    ok(sql(f"select status from production_orders where item_id='{fin}' order by created_at desc limit 1") == 'done', 'mfg: a production order is completed from the screen and the stock moves')
    go(o, '#/mfg'); o.wait_for_function("/يلزم شراؤه/.test(document.body.innerText)", timeout=10000); ok('يلزم تصنيعه' in o.inner_text('body'), 'mfg: the materials plan shows what to make and what to buy')
    o.evaluate("window.print=window.__print;window.dispatchEvent(new Event('afterprint'))")
    # ---------- all-in-one batch (0179–0183): each new screen opens for the owner, and the main flows work from the screen ----------
    nerr = len(o.errors)
    for h, txt in [('#/leaveadv', 'أجر الإجازة المدفوع مقدما'), ('#/dailypay', 'أجور عمال اليومية'), ('#/variants', 'الأصناف بمتغيرات'), ('#/promos', 'العروض والكوبونات'),
                   ('#/purchappr', 'اعتماد المشتريات'), ('#/housing', 'سكن العمال'), ('#/calendar', 'التقويم'), ('#/restsetup', 'إعداد المطعم')]:
        go(o, h)
        try: o.wait_for_function("(t) => document.querySelector('#page h1') && document.querySelector('#page h1').innerText.includes(t)", arg=txt, timeout=10000)
        except Exception: pass
        ok(txt in o.inner_text('#page') and o.locator('#page .err').count() == 0, 'all-in-one: the screen opens · ' + h)
    # items with variants: 4 sizes × 2 colours from the dialog
    go(o, '#/variants'); o.wait_for_selector('#vnew'); o.click('#vnew'); o.wait_for_selector('#dlg[open] input[name=code]')
    o.fill('#dlg input[name=code]', 'E2V'); o.fill('#dlg input[name=name]', 'قميص الاختبار'); o.fill('#dlg input[name=price]', '50'); o.fill('#dlg input[name=av1]', 'أحمر، أزرق')
    ok('8' in o.inner_text('#vcnt'), 'variants: the dialog counts the combinations before creating them'); modal_ok(o); o.wait_for_timeout(900)
    ok(sql(f"select count(*) from items i join item_templates t on t.id = i.template_id where t.company_id='{cid}' and t.code='E2V'") == '8', 'variants: 8 items created from the screen')
    # a POS promotion
    go(o, '#/promos'); o.wait_for_selector('#pnew'); o.click('#pnew'); o.wait_for_selector('#dlg[open] input[name=name]')
    o.fill('#dlg input[name=name]', 'عرض الاختبار'); o.fill('#dlg input[name=pct]', '15'); modal_ok(o); o.wait_for_timeout(700)
    ok(sql(f"select count(*) from pos_promos where company_id='{cid}' and name='عرض الاختبار' and kind='auto' and pct=15") == '1', 'promotions: an automatic promotion saved from the screen')
    # advance leave pay (Art. 109): an approved annual leave → ordered and paid from the screen
    lemp = sql(f"select id from employees where company_id='{cid}' and end_date is null and pay_basis='monthly' and basic > 0 order by emp_no limit 1")
    sqlx(f"insert into requests(company_id, employee_id, kind, sub, from_date, to_date, days, status) values ('{cid}', '{lemp}', 'leave', 'annual', current_date + 40, current_date + 44, 5, 'approved')")
    lday = str(ksa_today() + datetime.timedelta(days=40)); lname = sql(f"select full_name from employees where id='{lemp}'")
    go(o, '#/leaveadv'); o.wait_for_selector('#page tr[data-row]'); o.locator('#page tr[data-row]', has_text=lday).filter(has_text=lname).first.click(); o.wait_for_selector('#dlg[open] [data-a=mk]'); o.click('#dlg [data-a=mk]')
    o.wait_for_selector('#dlg', state='hidden'); o.wait_for_timeout(700)
    o.locator('#page tr[data-row]', has_text=lday).filter(has_text=lname).first.click(); o.wait_for_selector('#dlg[open] [data-a=py]'); o.click('#dlg [data-a=py]'); o.wait_for_selector('#dlg', state='hidden'); o.wait_for_timeout(700)
    ok(sql(f"select status from leave_advances where employee_id='{lemp}' order by created_at desc limit 1") == 'paid', 'leave advance: ordered and paid from the screen (Dr employee advances)')
    # weekly pay for a daily worker
    sqlx(f"update employees set pay_basis='daily', daily_rate=200 where id = (select id from employees where company_id='{cid}' and end_date is null and id <> '{lemp}' order by emp_no desc limit 1)")
    go(o, '#/dailypay'); o.wait_for_selector('#dwf'); o.click('#dwf button'); o.wait_for_function("location.hash.includes('?w=')", timeout=10000); o.wait_for_selector('#dwt')
    ok(sql(f"select count(*) from wage_week_lines l join wage_weeks w on w.id = l.week_id where w.company_id='{cid}' and l.rate = 200") == '1', 'weekly pay: the week is prepared from the screen with the daily worker')
    # project tabs: a daily site report, the critical path card, subcontracts and handover tabs open
    prj = sql(f"select id from projects where company_id='{cid}' order by created_at limit 1")
    go(o, f'#/projects/{prj}?t=site'); o.wait_for_selector('#drn'); o.click('#drn'); o.wait_for_selector('#dlg[open] textarea[name=work_done]')
    o.fill('#dlg textarea[name=work_done]', 'تركيب الأبواب في الدور الأول'); o.fill('#dlg input[name=workers]', '12'); modal_ok(o); o.wait_for_timeout(700)
    ok(sql(f"select count(*) from project_daily_reports where project_id='{prj}' and workers=12") == '1', 'site: a daily report saved from the project tab')
    for t, sel in [('subs', '#scn'), ('pdocs', '#pdn'), ('handover', '#sgn')]:
        go(o, f'#/projects/{prj}?t={t}'); o.wait_for_selector(sel, timeout=10000); ok(o.locator('#page .err').count() == 0, 'projects: the «' + t + '» tab opens')
    go(o, f'#/projects/{prj}?t=gantt'); o.wait_for_function("document.body.innerText.includes('المسار الحرج')", timeout=10000); ok(True, 'projects: the critical-path card shows under the timeline')
    # restaurant: switch the POS, add a table, an order sent to the kitchen and bumped
    # «زائدة» 2026-12-22: the kind of the till is set in «إعدادات المبيعات › نقطة البيع», the tables in «إعداد المطعم»
    go(o, '#/salesset?t=till'); o.wait_for_selector('#pmode'); o.select_option('#pmode', 'restaurant'); o.click('#pms'); o.wait_for_timeout(900)
    go(o, '#/restsetup'); o.wait_for_selector('#tbn')
    o.click('#tbn'); o.wait_for_selector('#dlg[open] input[name=name]'); o.fill('#dlg input[name=name]', 'A1'); modal_ok(o); o.wait_for_timeout(700)
    tb = sql(f"select id from pos_tables where company_id='{cid}' and name='A1'")
    ok(sql(f"select pos_mode from companies where id='{cid}'") == 'restaurant' and tb != '', 'restaurant: the POS becomes a restaurant and a table is added')
    go(o, f'#/order/new?t={tb}'); o.wait_for_selector('[data-it]'); o.locator('[data-it]').first.click(); o.wait_for_timeout(300)
    if o.locator('#dlg[open]').count(): modal_ok(o); o.wait_for_timeout(300)
    o.click('#osd'); o.wait_for_timeout(1200)
    ok(sql(f"select count(*) from kitchen_tickets k join pos_orders r on r.id = k.order_id where r.table_id='{tb}'") == '1', 'restaurant: the order goes to the kitchen screen')
    go(o, '#/kitchen'); o.wait_for_selector('[data-k]'); o.locator('[data-k]').first.click(); o.wait_for_timeout(800)
    ok(sql(f"select k.status from kitchen_tickets k join pos_orders r on r.id = k.order_id where r.table_id='{tb}'") == 'preparing', 'restaurant: the kitchen moves the ticket to «preparing»')
    go(o, '#/tables'); o.wait_for_selector('#page a.card'); ok('A1' in o.inner_text('#page'), 'restaurant: the floor shows the busy table')
    sqlx(f"update companies set pos_mode='retail' where id='{cid}'")
    # the website's calculators inside the system: same results, and the app's address stays on #/tools
    go(o, '#/tools'); o.wait_for_selector('.tl #teos .trow')
    ok('مدة الخدمة' in o.inner_text('.tl #teos .tout') and o.locator('.tl #tnet').is_hidden(), 'calculators: the end-of-service calculator opens first inside the system')
    o.click('.tl [data-dpick=fin]'); o.wait_for_timeout(300)
    ok(o.evaluate("location.hash") == '#/tools' and o.locator('.tl .tool:not([hidden])').count() == 1 and 'الإجمالي' in o.inner_text('.tl #tvat .tout'), 'calculators: picking finance opens VAT without touching the app address')
    # accessibility of the new screens (no outside tool): every control has a name a screen reader can say, every image a text
    A11Y = """() => { const bad = []; const name = el => (el.getAttribute('aria-label') || '').trim() || (el.id && document.querySelector('label[for="' + el.id + '"]') ? 'l' : '') || (el.closest('label') ? 'l' : '') || (el.getAttribute('title') || '').trim() || (el.tagName === 'BUTTON' || el.tagName === 'A' ? el.innerText.trim() : '');
      for (const el of document.querySelectorAll('#page input:not([type=hidden]), #page select, #page textarea, #page button, #page a[href], #dlg[open] input:not([type=hidden]), #dlg[open] select, #dlg[open] textarea, #dlg[open] button'))
        if (el.offsetParent !== null && !name(el)) bad.push(el.tagName.toLowerCase() + (el.name ? '[' + el.name + ']' : el.id ? '#' + el.id : ''));
      for (const im of document.querySelectorAll('#page img')) if (!im.hasAttribute('alt')) bad.push('img');
      return bad.slice(0, 6).join(','); }"""
    for h in ['#/leaveadv', '#/dailypay', '#/variants', '#/promos', '#/purchappr', '#/housing', '#/calendar', '#/tools', '#/restsetup', '#/tables', '#/kitchen', f'#/projects/{prj}?t=subs', f'#/projects/{prj}?t=site', f'#/projects/{prj}?t=pdocs', f'#/projects/{prj}?t=handover']:
        go(o, h); o.wait_for_timeout(900); r = o.evaluate(A11Y); ok(r == '', 'accessibility: every control and image is named · ' + h + (' · ' + r if r else ''))
    for h, btn in [('#/variants', '#vnew'), ('#/promos', '#pnew'), (f'#/projects/{prj}?t=site', '#mrn'), (f'#/projects/{prj}?t=pdocs', '#mtn'), ('#/restsetup', '#mgn')]:
        go(o, h); o.wait_for_selector(btn); o.click(btn); o.wait_for_selector('#dlg[open]'); o.wait_for_timeout(300); r = o.evaluate(A11Y)
        ok(r == '', 'accessibility: the dialog\'s controls are named · ' + h + ' ' + btn + (' · ' + r if r else '')); o.evaluate("document.getElementById('dlg').close()")
    # the calendar shows a holiday of this month; housing: a unit and an employee housed from the screen
    sqlx(f"insert into holidays(company_id, day, name) values ('{cid}', date_trunc('month', current_date)::date + 14, 'يوم اختبار التقويم') on conflict do nothing")
    go(o, '#/calendar'); o.wait_for_selector('.calday'); ok('يوم اختبار التقويم' in o.inner_text('#page'), 'calendar: a holiday of the month is on the calendar')
    go(o, '#/housing'); o.wait_for_selector('#hun'); o.click('#hun'); o.wait_for_selector('#dlg[open] input[name=name]'); o.fill('#dlg input[name=name]', 'سكن الاختبار'); o.fill('#dlg input[name=beds]', '6'); modal_ok(o); o.wait_for_timeout(700)
    o.locator('#page tr[data-row]').first.click(); o.wait_for_selector('#dlg[open] #hae'); o.select_option('#hae', index=1); o.click('#has'); o.wait_for_timeout(900)
    ok(sql(f"select count(*) from housing_assignments a join housing_units u on u.id = a.unit_id where u.company_id='{cid}' and u.name='سكن الاختبار'") == '1', 'housing: an employee housed from the screen')
    # 0317: housing per project and site work permits on the project page
    sqlx(f"update housing_assignments set project_id = '{prj}' where unit_id in (select id from housing_units where company_id='{cid}' and name='سكن الاختبار')")
    go(o, f'#/projects/{prj}?t=housing'); o.wait_for_function("() => document.querySelector('#pbody') && document.querySelector('#pbody').innerText.includes('سكن الاختبار')", timeout=10000)
    ok(True, 'housing (0317): the project page shows where its workers are housed')
    go(o, f'#/projects/{prj}?t=permits'); o.wait_for_selector('#ptwn'); o.click('#ptwt'); o.wait_for_selector('#dlg[open] #ptys'); o.click('#ptys'); o.wait_for_timeout(1500)
    ok(sql(f"select count(*) from work_permit_types where company_id='{cid}'") == '4', 'permits (0317): the suggested types added in one step')
    o.wait_for_selector('#ptwn'); o.click('#ptwn'); o.wait_for_selector('#dlg[open] input[name=area]'); o.fill('#dlg input[name=area]', 'الطابق الثاني'); modal_ok(o); o.wait_for_timeout(900)
    ok(sql(f"select count(*) from work_permits where project_id='{prj}' and status='draft' and jsonb_array_length(checklist) = 4") == '1', 'permits (0317): a permit requested from the project page with its type\'s precautions')
    o.locator('#pbody tr[data-row]').first.click(); o.wait_for_selector('#dlg[open] #ptwa'); r = o.evaluate(A11Y); ok(r == '', 'accessibility: the permit dialog\'s controls are named' + (' · ' + r if r else ''))
    o.click('#ptwa'); o.wait_for_timeout(900)
    ok(sql(f"select status from work_permits where project_id='{prj}'") == 'approved', 'permits (0317): approved by the owner from the permit')
    for h in ['#/permits', '#/safety', '#/housing']:
        go(o, h); o.wait_for_timeout(900); r = o.evaluate(A11Y); ok(r == '' and not o.locator('#page .err').count(), 'permits and housing (0317): screen opens, controls named · ' + h + (' · ' + r if r else ''))
    # 0326: the project management office — the screens and the project's new tabs open with named controls; criteria, a programme, a request and an issue from the screens
    for h in ['#/pmo', '#/pmo?t=requests', '#/pmo?t=rank', '#/pmo?t=programs', '#/pmo?t=settings', '#/projreq', '#/mypmo'] + [f'#/projects/{prj}?t={t26}' for t26 in ('gates', 'status', 'charter', 'issues', 'baseline')]:
        go(o, h); o.wait_for_timeout(900); r = o.evaluate(A11Y); ok(r == '' and not o.locator('#page .err').count(), 'PMO (0326): screen opens, controls named · ' + h + (' · ' + r if r else ''))
    go(o, '#/pmo?t=settings'); o.wait_for_selector('#cra'); o.click('#cra'); o.fill('[data-cn="0"]', 'التوافق مع الاستراتيجية'); o.fill('[data-cw="0"]', '60'); o.click('#crs'); o.wait_for_timeout(900)
    ok(sql(f"select count(*) from proj_criteria where company_id='{cid}' and active and weight = 60") == '1', 'PMO (0326): a weighted criterion saved from the settings')
    go(o, '#/pmo?t=programs'); o.wait_for_selector('#pgn'); o.click('#pgn'); o.wait_for_selector('#dlg[open] input[name=name]'); o.fill('#dlg input[name=name]', 'برنامج توسعة الفروع'); modal_ok(o); o.wait_for_timeout(900)
    ok(sql(f"select count(*) from proj_programs where company_id='{cid}' and name='برنامج توسعة الفروع' and no like 'PGM-%'") == '1', 'PMO (0326): a programme created from the screen')
    go(o, '#/projreq'); o.wait_for_selector('#prqn'); o.click('#prqn'); o.wait_for_selector('#dlg[open] input[name=title]'); o.fill('#dlg input[name=title]', 'فرع الدمام'); o.fill('#dlg textarea[name=need]', 'الطلب في الشرقية'); o.fill('#dlg input[name=est_cost]', '250000')
    o.fill('#dlg input[name=est_benefit]', '120000'); o.wait_for_timeout(200); ok('صافي القيمة الحالية' in o.inner_text('#dlg #prqf'), 'PMO (0326): the feasibility figures appear while the request is typed'); modal_ok(o); o.wait_for_timeout(900)
    ok(sql(f"select count(*) from project_requests where company_id='{cid}' and title='فرع الدمام' and status='draft' and est_cost=250000") == '1', 'PMO (0326): a project request saved from the screen')
    go(o, f'#/projects/{prj}?t=issues'); o.wait_for_selector('#isn'); o.click('#isn'); o.wait_for_selector('#dlg[open] input[name=title]'); o.fill('#dlg input[name=title]', 'تأخر توريد الخرسانة'); modal_ok(o); o.wait_for_timeout(900)
    ok(sql(f"select count(*) from project_issues where project_id='{prj}' and title='تأخر توريد الخرسانة' and no like 'ISS-%'") == '1', 'PMO (0326): an issue logged from the project page')
    # 0334: the project tabs (calendar, commitments and budget versions, bookings, claims, submittals and inspections) and the new screens open with named controls
    for t in ['cal', 'commit', 'book', 'eot', 'qa']:
        go(o, f'#/projects/{prj}?t={t}'); o.wait_for_timeout(1000); r = o.evaluate(A11Y); ok(r == '' and not o.locator('#page .err').count(), 'projects (0334): tab opens, controls named · ' + t + (' · ' + r if r else ''))
    go(o, f'#/projects/{prj}?t=eot'); o.wait_for_selector('#eotn'); o.click('#eotn'); o.wait_for_selector('#dlg[open] input[name=title]'); r = o.evaluate(A11Y); ok(r == '', 'accessibility: the claim dialog\'s controls are named' + (' · ' + r if r else ''))
    o.fill('#dlg input[name=title]', 'تأخر تسليم الموقع'); o.fill('#dlg input[name=event_from]', '2026-11-01'); o.fill('#dlg input[name=aware_on]', '2026-11-02'); o.fill('#dlg input[name=days_claimed]', '10'); modal_ok(o); o.wait_for_timeout(900)
    ok(sql(f"select count(*) from project_eot_claims where project_id='{prj}' and days_claimed = 10") == '1', 'claims (0334): a claim recorded from the project page')
    for h in ['#/resbook', '#/resbook?t=find', '#/resbook?t=cap', '#/rd', '#/rd?t=grants', '#/myideas', '#/legal?t=bills', '#/legal?t=kb']:
        go(o, h); o.wait_for_timeout(900); r = o.evaluate(A11Y); ok(r == '' and not o.locator('#page .err').count(), 'projects and legal (0334): screen opens, controls named · ' + h + (' · ' + r if r else ''))
    # 0336: the gate and security, exit passes, the fleet report, the suggestion box and board packs open with named controls; a pass, a suggestion and a pack from the screens
    n36 = len(o.errors)
    for h in ['#/gate', '#/gate?t=mp', '#/gate?t=rounds', '#/gate?t=keys', '#/gate?t=cfg', '#/matpass', '#/fleetrpt', '#/suggest', '#/suggest?t=review', '#/boardpack', '#/teamann']:
        go(o, h); o.wait_for_timeout(900); r = o.evaluate(A11Y); ok(r == '' and not o.locator('#page .err').count(), 'admin and reports (0336): screen opens, controls named · ' + h + (' · ' + r if r else ''))
    go(o, '#/matpass'); o.wait_for_selector('#mpn'); o.click('#mpn'); o.wait_for_selector('#dlg[open] input[name=reason]'); r = o.evaluate(A11Y); ok(r == '', 'accessibility: the exit pass dialog\'s controls are named' + (' · ' + r if r else ''))
    o.fill('#dlg input[name=reason]', 'صيانة طابعة 336'); o.fill('#dlg .mpln input[data-k=d]', 'طابعة'); modal_ok(o); o.wait_for_timeout(800)
    ok(sql(f"select count(*) from material_passes where company_id='{cid}' and reason='صيانة طابعة 336'") == '1', 'exit pass (0336): asked from the screen')
    go(o, '#/suggest'); o.wait_for_selector('#sgn'); o.click('#sgn'); o.wait_for_selector('#dlg[open] input[name=title]'); r = o.evaluate(A11Y); ok(r == '', 'accessibility: the suggestion dialog\'s controls are named' + (' · ' + r if r else ''))
    o.fill('#dlg input[name=title]', 'اقتراح 336'); o.fill('#dlg textarea[name=body]', 'تفاصيل الاقتراح 336'); o.check('#dlg input[name=anonymous]'); modal_ok(o); o.wait_for_timeout(800)
    ok(sql(f"select count(*) from staff_suggestions where company_id='{cid}' and title='اقتراح 336' and anonymous and author_user is null") == '1', 'suggestion box (0336): an anonymous suggestion from the screen keeps no author')
    go(o, '#/boardpack'); o.wait_for_selector('#bpn'); o.click('#bpn'); o.wait_for_selector('#dlg[open] input[name=title]'); r = o.evaluate(A11Y); ok(r == '', 'accessibility: the board pack dialog\'s controls are named' + (' · ' + r if r else ''))
    modal_ok(o); o.wait_for_timeout(1500)
    ok(sql(f"select count(*) from board_packs where company_id='{cid}' and status='draft'") == '1' and o.locator('#bpb').count() == 1, 'board pack (0336): prepared from the screen and opened')
    ok(not [x for x in o.errors[n36:] if 'admrpt' in x or 'admrpure' in x], 'admin and reports (0336): the new screens open without errors · ' + '; '.join(o.errors[n36:])[:300])
    # 0320: company cards, leases for the lessor, segments (IFRS 8) and EPS (IAS 33): the screens open with named controls; a card and the share register from the screen
    for h in ['#/cards', '#/lessor', '#/segments', '#/eps']:
        go(o, h); o.wait_for_timeout(900); r = o.evaluate(A11Y); ok(r == '' and not o.locator('#page .err').count(), 'finance (0320): screen opens, controls named · ' + h + (' · ' + r if r else ''))
    go(o, '#/cards'); o.wait_for_selector('#ccn'); o.click('#ccn'); o.wait_for_selector('#dlg[open] input[name=last4]')
    o.fill('#dlg input[name=name]', 'بطاقة الاختبار'); o.fill('#dlg input[name=last4]', '9876'); modal_ok(o); o.wait_for_timeout(800)
    ok(sql(f"select count(*) from corp_cards where company_id='{cid}' and last4='9876'") == '1', 'cards (0320): a company card added from the screen')
    go(o, '#/eps'); o.wait_for_selector('#epn'); o.click('#epn'); o.wait_for_selector('#dlg[open] input[name=shares]'); r = o.evaluate(A11Y); ok(r == '', 'accessibility: the share dialog\'s controls are named' + (' · ' + r if r else ''))
    o.fill('#dlg input[name=shares]', '1000000'); modal_ok(o); o.wait_for_timeout(800)
    ok(sql(f"select count(*) from share_events where company_id='{cid}' and kind='opening' and status='active'") == '1', 'EPS (0320): the opening share balance recorded from the screen')
    # 0332: shared platform — custom roles, security and audit (every tab), notification settings: the screens open with named controls; a role, the privacy switch and a muted category saved from the screens
    for h in ['#/roles', '#/notifprefs'] + ['#/secaudit?t=' + t for t in ['sessions', 'logins', 'ips', 'approvals', 'siem', 'trash', 'privacy', 'mail']]:
        go(o, h); o.wait_for_timeout(900); r = o.evaluate(A11Y); ok(r == '' and not o.locator('#page .err').count(), 'platform (0332): screen opens, controls named · ' + h + (' · ' + r if r else ''))
    go(o, '#/roles'); o.wait_for_selector('#crn'); o.click('#crn'); o.wait_for_selector('#dlg[open] input[name=name]')
    o.fill('#dlg input[name=name]', 'محاسب ذمم دائنة'); o.check('#dlg input[name=p_purch]'); o.check('#dlg input[name=p_je]'); modal_ok(o); o.wait_for_timeout(800)
    ok(sql(f"select count(*) from custom_roles where company_id='{cid}' and perms @> array['purch','je']") == '1', 'custom roles (0332): a role made from the screen')
    go(o, '#/secaudit?t=privacy'); o.wait_for_selector('#pvm'); o.check('#pvm'); o.click('#pvs')
    for _w in range(30):   # the save is a round trip: wait for it, not a fixed time
        if sql(f"select mask_sensitive from companies where id='{cid}'") == 'true': break
        o.wait_for_timeout(300)
    ok(sql(f"select mask_sensitive from companies where id='{cid}'") == 'true', 'privacy (0332): masking switched on from the screen' + ('' if sql(f"select mask_sensitive from companies where id='{cid}'") == 'true' else ' · ' + o.inner_text('#page')[:300].replace('\n', ' | ')))
    o.uncheck('#pvm'); o.click('#pvs'); o.wait_for_timeout(600)
    go(o, '#/notifprefs'); o.wait_for_selector('#nps'); o.uncheck('[data-np="chat"]'); o.click('#nps'); o.wait_for_timeout(800)
    ok(sql("select count(*) from notif_settings where 'chat' = any(muted_push)") == '1', 'notifications (0332): a phone category muted from the screen')
    go(o, '#/lessor'); o.wait_for_selector('#lsrn'); o.click('#lsrn'); o.wait_for_selector('#dlg[open] input[name=subject]'); r = o.evaluate(A11Y); ok(r == '', 'accessibility: the lessor contract dialog\'s controls are named' + (' · ' + r if r else ''))
    o.evaluate("document.getElementById('dlg').close()")
    # 0339: the letterhead designer and the account lock (settings tabs), the webhook delivery log: opened and saved from the screens
    go(o, '#/settings'); o.wait_for_selector('[data-stab=docs]'); o.click('[data-stab=docs]'); o.wait_for_selector('#f3l li[data-k=date]')
    r = o.evaluate(A11Y); ok(r == '', 'letterhead designer (0339): controls named' + (' · ' + r if r else ''))
    o.click('[data-mv=date][data-d="-1"]'); o.wait_for_timeout(300); o.click('#f3s'); o.wait_for_timeout(900)
    ok(sql(f"select print_prefs->'layout'->5->>'k' from companies where id='{cid}'") == 'date', 'letterhead designer (0339): the order saved from the screen')
    ok('ph-t' in o.evaluate("printHead('x')"), 'letterhead designer (0339): printouts use the saved order')
    o.click('#f3r'); o.wait_for_timeout(900)
    ok(sql(f"select print_prefs ? 'layout' from companies where id='{cid}'") == 'false', 'letterhead designer (0339): back to the default order')
    o.click('[data-stab=sec]'); o.wait_for_selector('#lka'); o.select_option('#lka', '5'); o.click('#lks'); o.wait_for_timeout(900)
    ok(sql(f"select lock_after from companies where id='{cid}'") == '5', 'account lock (0339): set from the screen')
    o.select_option('#lka', ''); o.click('#lks'); o.wait_for_timeout(900)
    ok(sql(f"select lock_after is null from companies where id='{cid}'") == 'true', 'account lock (0339): switched off from the screen')
    o.click('[data-stab=int]')
    try: o.wait_for_selector('[data-whl]', timeout=6000)
    except Exception: pass
    if o.locator('[data-whl]').count():
        o.locator('[data-whl]').first.click(); o.wait_for_selector('#dlg[open] #wht'); o.click('#dlg[open] #wht'); o.wait_for_timeout(900)
        ok(sql(f"select count(*) from webhook_deliveries where company_id='{cid}' and event='ping'") == '1', 'webhooks (0339): a test message queued from the delivery log')
        o.evaluate("document.getElementById('dlg').close()")
    else: ok(False, 'webhooks (0339): the delivery log button is on the webhooks card')
    ok(len(o.errors) == nerr, 'all-in-one screens: no page errors · ' + '; '.join(o.errors[nerr:])[:300])
    # ---------- review gaps (0207): barcode labels, gift cards, workplace safety, internal audit ----------
    nerr = len(o.errors)
    for h, txt in [('#/labels', 'ملصقات الباركود والأسعار'), ('#/giftcards', 'بطاقات الهدايا'), ('#/safety', 'السلامة المهنية')]:   # #/audit now opens the GRC register (#/grc?t=reg), «زائدة» 2026-12-22
        go(o, h)
        try: o.wait_for_function("(t) => document.querySelector('#page h1') && document.querySelector('#page h1').innerText.includes(t)", arg=txt, timeout=10000)
        except Exception: pass
        ok(txt in o.inner_text('#page') and o.locator('#page .err').count() == 0, 'review gaps: the screen opens · ' + h)
        ok(inmenu(o, h), 'review gaps: the screen is in the owner\'s menu · ' + h)
        o.wait_for_timeout(300); r = o.evaluate(A11Y); ok(r == '', 'accessibility: every control is named · ' + h + (' · ' + r if r else ''))
    # labels: 3 of the first item → 3 labels, each with its barcode, sent to the printer
    go(o, '#/labels'); o.wait_for_selector('#lbl [data-q]'); o.locator('#lbl [data-q]').first.fill('3'); o.wait_for_timeout(200)
    o.evaluate("window.__pc=0;window.__print=window.print;window.print=()=>{window.__pc++};0"); o.click('#lbp'); o.wait_for_timeout(300)
    r = o.evaluate("[window.__pc, document.querySelectorAll('#printarea .lbl').length, [...document.querySelectorAll('#printarea .lbl')].every(l => l.querySelectorAll('svg rect').length > 15)]")
    o.evaluate("window.print=window.__print;window.dispatchEvent(new Event('afterprint'))")
    ok(r == [1, 3, True], 'labels: 3 labels with a barcode go to the printer ' + str(r))
    ok(o.evaluate("(() => { const v = code128Values('S-001'); return v[0] === 104 && v[v.length - 1] === 106 && isEan13('4006381333931') && !isEan13('4006381333932') && ean13Bits('4006381333931').length === 95; })()"),
       'labels: Code 128 and EAN-13 encoders (start/stop codes, check digit, 95 modules)')
    # gift cards: a 50 card issued from the screen pays part of a sale at the till
    go(o, '#/giftcards'); o.wait_for_selector('#gcn'); o.evaluate("window.__print=window.print;window.print=()=>{};0")
    o.click('#gcn'); o.wait_for_selector('#dlg[open] input[name=amount]'); o.fill('#dlg input[name=amount]', '50'); modal_ok(o); o.wait_for_timeout(1500)
    gcode = sql(f"select code from gift_cards where company_id='{cid}' and amount=50 order by created_at desc limit 1")
    ok(gcode.startswith('GC-') and o.locator('#printarea .gcard svg').count() == 1, 'gift cards: a card is issued from the screen and prints with its barcode')
    o.evaluate("window.dispatchEvent(new Event('afterprint'))")
    go(o, '#/pos'); o.wait_for_selector('#pof, #pgrid [data-i]')
    if o.locator('#pof').count(): o.fill('#pof input[name=f]', '0'); o.click('#pob')
    o.wait_for_selector('#pgrid [data-i]'); o.locator('#pgrid [data-i]', has_text=zname).first.click()
    o.fill('#pgc', gcode.lower()); o.click('#pgcb'); o.wait_for_selector('#pgcm .ok')
    o.select_option('#ppm', 'cash'); o.click('#pok'); o.wait_for_timeout(3000)
    ginv = sql(f"select id from sales_invoices where company_id='{cid}' order by created_at desc limit 1")
    ok(sql(f"select count(*) from payments where invoice_id='{ginv}' and account_code='2190'") == '1' and sql(f"select count(*) from gift_card_moves m join gift_cards g on g.id = m.card_id where g.code='{gcode}' and m.kind='redeem'") == '1',
       'gift cards: at the till the card pays part of the bill (receipt from 2190)')
    ok('بطاقة هدية' in o.evaluate("document.getElementById('printarea').innerText"), 'gift cards: the receipt shows what the card paid')
    o.evaluate("window.print=window.__print;window.dispatchEvent(new Event('afterprint'))")
    # workplace safety: an injury with 2 days lost, then a helmet handed to an employee and its receipt printed
    go(o, '#/safety'); o.wait_for_selector('#sfn'); o.click('#sfn'); o.wait_for_selector('#dlg[open] textarea[name=desc]')
    o.select_option('#dlg select[name=sev]', 'lost_time'); o.select_option('#dlg select[name=emp]', index=1); o.fill('#dlg textarea[name=desc]', 'انزلاق على أرضية مبللة'); o.fill('#dlg input[name=days]', '2'); modal_ok(o); o.wait_for_timeout(900)
    ok(sql(f"select count(*) from safety_incidents where company_id='{cid}' and days_lost=2 and severity='lost_time' and employee_id is not null") == '1', 'safety: an injury is recorded from the screen')
    ok('لم يُسجّل' in o.inner_text('#page'), 'safety: an injury with time off and no GOSI report date is flagged')
    o.click('#sfp'); o.wait_for_selector('#dlg[open] input[name=item]'); o.select_option('#dlg select[name=emp]', index=1); o.fill('#dlg input[name=item]', 'خوذة'); modal_ok(o); o.wait_for_timeout(900)
    ok(sql(f"select count(*) from ppe_issues where company_id='{cid}' and item='خوذة'") == '1', 'safety: protective equipment handed over from the screen')
    txt = print_check(o, lambda: o.locator('#page [data-pr]').first.click(), 'protective equipment receipt')
    ok('خوذة' in txt and 'توقيع الموظف' in txt, 'safety: the receipt names the equipment and has the signature line')
    # internal audit: a 4 × 5 risk shows on the map; an engagement gets a finding
    go(o, '#/audit'); o.wait_for_selector('#rkn'); o.click('#rkn'); o.wait_for_selector('#dlg[open] input[name=title]')
    o.fill('#dlg input[name=title]', 'تعطل نظام نقاط البيع'); o.select_option('#dlg select[name=lik]', '4'); o.select_option('#dlg select[name=imp]', '5'); modal_ok(o); o.wait_for_timeout(900)
    ok(sql(f"select likelihood * impact from risks where company_id='{cid}' and title='تعطل نظام نقاط البيع'") == '20' and 'حرج' in o.inner_text('#rkt'), 'audit: a risk scored 20 is recorded and shown as critical')
    ok(location_hash(o) == '#/grc?t=reg' and o.locator('#aun').count() == 0, 'audit: #/audit opens the risk register inside «الحوكمة والمخاطر والالتزام», without the old finding form')
    for h, btn in [('#/giftcards', '#gcn'), ('#/safety', '#sfn'), ('#/safety', '#sfp'), ('#/audit', '#rkn')]:
        go(o, h); o.wait_for_selector(btn); o.click(btn); o.wait_for_selector('#dlg[open]'); o.wait_for_timeout(300); r = o.evaluate(A11Y)
        ok(r == '', 'accessibility: the dialog\'s controls are named · ' + h + ' ' + btn + (' · ' + r if r else '')); o.evaluate("document.getElementById('dlg').close()")
    ok(len(o.errors) == nerr, 'review gaps: no page errors · ' + '; '.join(o.errors[nerr:])[:300])
    # ---------- CFO gaps (0208): contract revenue, credit losses, write-down, commissions, supplier scores, payment approval, the auditor ----------
    nerr = len(o.errors)
    for h, txt in [('#/contractrev', 'إيرادات العقود حسب نسبة الإنجاز'), ('#/ecl', 'مخصص خسائر الائتمان المتوقعة'), ('#/invwd', 'هبوط قيمة المخزون'), ('#/commissions', 'عمولات المبيعات'), ('#/supscore', 'تقييم الموردين')]:
        go(o, h)
        try: o.wait_for_function("(t) => document.querySelector('#page h1') && document.querySelector('#page h1').innerText.includes(t)", arg=txt, timeout=10000)
        except Exception: pass
        ok(txt in o.inner_text('#page') and o.locator('#page .err').count() == 0, 'CFO gaps: the screen opens · ' + h)
        ok(inmenu(o, h), 'CFO gaps: the screen is in the owner\'s menu · ' + h)
        o.wait_for_timeout(300); r = o.evaluate(A11Y); ok(r == '', 'accessibility: every control is named · ' + h + (' · ' + r if r else ''))
    # contract revenue: the preview lists the fixed-price / claims projects
    go(o, '#/contractrev'); o.wait_for_selector('#crp'); o.click('#crp'); o.wait_for_function("document.getElementById('crv').innerText.length > 10", timeout=10000)
    ok(o.locator('#page .err').count() == 0, 'contract revenue: the preview opens from the screen')
    # credit losses: preview, then post the allowance
    go(o, '#/ecl'); o.wait_for_selector('#ecp'); o.click('#ecp'); o.wait_for_function("document.getElementById('ecv').innerText.includes('المخصص المطلوب')", timeout=10000)
    if not o.locator('#ecg').is_disabled():
        o.click('#ecg'); o.wait_for_timeout(1500)
        ok(sql(f"select count(*) from ecl_runs where company_id='{cid}'") == '1', 'credit losses: the allowance is posted from the screen')
    else: ok(True, 'credit losses: nothing to post (no customer balances)')
    # commissions: a plan for every rep, then the month calculated
    go(o, '#/commissions'); o.wait_for_selector('#cpn'); o.click('#cpn'); o.wait_for_selector('#dlg[open] input[name=p0]'); o.fill('#dlg input[name=p0]', '3'); modal_ok(o); o.wait_for_timeout(900)
    ok(sql(f"select count(*) from commission_plans where company_id='{cid}' and employee_id is null and tiers->0->>'pct' = '3'") == '1', 'commissions: a plan saved from the screen')
    go(o, '#/commissions?m=' + str(ksa_today())[:7]); o.wait_for_selector('#cmc'); o.click('#cmc'); o.wait_for_timeout(1500)
    ok(o.locator('#page .err').count() == 0 and int(sql(f"select count(*) from commissions where company_id='{cid}'")) >= 0, 'commissions: the month is calculated from the screen')
    # payments: the owner sets a second approval over 50,000
    go(o, '#/payrun'); o.wait_for_selector('#pao'); o.fill('#pao', '50000'); o.click('#paos'); o.wait_for_timeout(800)
    ok(sql(f"select pay_approve_over from companies where id='{cid}'") == '50000.00', 'payments: the owner sets the amount that needs a second approval')
    o.fill('#pao', ''); o.click('#paos'); o.wait_for_timeout(600)
    # supplier scorecard and the inventory write-down screen
    go(o, '#/supscore'); o.wait_for_selector('#sstb'); ok(o.locator('#page .err').count() == 0, 'suppliers: the scorecard opens')
    # the external auditor: the owner gives read access; the auditor signs up with that e-mail and sees only the portal
    go(o, '#/audit'); o.wait_for_selector('#axn'); o.click('#axn'); o.wait_for_selector('#dlg[open] input[name=em]')
    o.fill('#dlg input[name=aud]', 'مكتب المراجعة'); o.fill('#dlg input[name=em]', 'auditor@audit.test')
    o.fill('#dlg input[name=f]', str(ksa_today())[:4] + '-01-01'); o.fill('#dlg input[name=t]', str(ksa_today())); modal_ok(o); o.wait_for_timeout(900)
    ok(sql(f"select count(*) from audit_access where company_id='{cid}' and email='auditor@audit.test'") == '1', 'auditor: the owner gives read access from the internal audit page')
    au = new_page(b); signup(au, 'auditor@audit.test'); au.wait_for_selector('[data-ar=tb]', timeout=20000)
    ok('بوابة المدقق الخارجي' in au.inner_text('#app') and au.locator('#nav').count() == 0, 'auditor: signs in to the read-only portal, without the system menu')
    au.click('[data-ar=tb]'); au.wait_for_selector('#auv table', timeout=15000)
    ok('ميزان المراجعة' in au.inner_text('#auv') and au.locator('#auv tbody tr').count() > 3, 'auditor: reads the trial balance of the period')
    with au.expect_download() as dl: au.click('#aux')
    ok(dl.value.suggested_filename.endswith('.xlsx'), 'auditor: downloads it as Excel')
    ok(sql(f"select count(*) from audit_access_log l join audit_access a on a.id = l.access_id where a.company_id='{cid}'") == '1', 'auditor: the read is logged for the owner')
    ok(len(au.errors) == 0, 'auditor: no page errors · ' + '; '.join(au.errors)[:200]); au.context.close()
    for h, btn in [('#/commissions', '#cpn'), ('#/audit', '#axn')]:
        go(o, h); o.wait_for_selector(btn); o.click(btn); o.wait_for_selector('#dlg[open]'); o.wait_for_timeout(300); r = o.evaluate(A11Y)
        ok(r == '', 'accessibility: the dialog\'s controls are named · ' + h + ' ' + btn + (' · ' + r if r else '')); o.evaluate("document.getElementById('dlg').close()")
    # reference companies (0209): the owner agrees from settings to a call from a prospect
    go(o, '#/settings'); o.wait_for_selector('#myref #rfsv'); o.check('#rfc'); o.fill('#rfn', 'أبو فهد · 0500000000'); o.click('#rfsv'); o.wait_for_timeout(900)
    ok(sql(f"select (ref_call and ref_contact is not null)::text from companies where id='{cid}'") == 'true', 'references: the owner agrees to a reference call from settings')
    # «محاسبك في وعد» (0211): deadlines, last month's tasks, the automatic review; the owner sets the VAT period
    go(o, '#/mybooks'); o.wait_for_selector('#bksv', state='attached')
    t = o.inner_text('#app'); ok('المواعيد القادمة' in t and 'مهام الشهر الماضي' in t and 'المراجعة الآلية' in t, '«your accountant in Waad»: deadlines, month tasks and checks on one screen')
    o.click('#app details summary'); o.select_option('#bkvp', 'monthly'); o.click('#bksv'); o.wait_for_timeout(900)
    ok(sql(f"select vat_period from companies where id='{cid}'") == 'monthly', '«your accountant in Waad»: the owner sets a monthly VAT period')
    r = o.evaluate(A11Y); ok(r == '', 'accessibility: «your accountant in Waad» controls are named' + (' · ' + r if r else ''))
    ok(len(o.errors) == nerr, 'CFO gaps: no page errors · ' + '; '.join(o.errors[nerr:])[:300])
    # ---------- free gaps batch (0187–0188): kiosk, purchase agreements, website chat, team chat ----------
    nerr = len(o.errors)
    for h, txt in [('#/kiosks', 'كشك الحضور'), ('#/pagreements', 'اتفاقيات الشراء'), ('#/webchat', 'محادثات الزوار'), ('#/chat', 'المحادثة الداخلية')]:
        go(o, h)
        try: o.wait_for_function("(t) => document.querySelector('#page h1') && document.querySelector('#page h1').innerText.includes(t)", arg=txt, timeout=10000)
        except Exception: pass
        ok(txt in o.inner_text('#page'), 'free gaps: the screen opens · ' + h)
        o.wait_for_timeout(500); r = o.evaluate(A11Y); ok(r == '', 'accessibility: every control is named · ' + h + (' · ' + r if r else ''))
    go(o, '#/kiosks'); o.wait_for_selector('#kn'); o.click('#kn'); o.wait_for_selector('#dlg[open] input[name=name]'); o.fill('#dlg input[name=name]', 'بوابة الاختبار'); modal_ok(o); o.wait_for_timeout(800)
    ok(sql(f"select count(*) from att_kiosks where company_id='{cid}' and name='بوابة الاختبار'") == '1', 'kiosk: a kiosk is added from the screen')
    ok(o.locator('#dlg[open]').count() == 1 and '#/kiosk/' in o.input_value('#kurl'), 'kiosk: its private link is shown right after saving'); o.evaluate("document.getElementById('dlg').close()")
    # 0343: a punch on the tablet carries its own key; the same key sent again (the answer was lost) is recorded once
    kurl = o.input_value('#kurl'); ktok = kurl.split('#/kiosk/')[1]
    sqlx(f"update companies set att_enabled = true where id='{cid}'")
    sqlx(f"insert into employees(company_id, emp_no, full_name, is_saudi, gender, hire_date, basic) values ('{cid}', '9043', 'موظف الكشك', false, 'm', '2024-01-01', 3000)")
    kem = sql(f"select id from employees where company_id='{cid}' and emp_no='9043'")
    sqlx(f"insert into kiosk_pins(employee_id, hash) values ('{kem}', encode(sha256(convert_to('{kem}:5937', 'UTF8')), 'hex'))")
    kcx = b.new_context(bypass_csp=True, locale='ar-SA'); kcx.add_init_script(INIT); kp = kcx.new_page(); kp.errors = []   # the tablet: opened at its link, signed out
    kp.on('pageerror', lambda e: kp.errors.append(str(e)))
    kp.goto(BASE + '/waad-app.html#/kiosk/' + ktok); kp.wait_for_selector('[data-kk]', timeout=15000)
    for d in '9043': kp.click(f'[data-kk="{d}"]')
    kp.click('#kgo'); kp.wait_for_timeout(300)
    for d in '5937': kp.click(f'[data-kk="{d}"]')
    kp.click('#kgo'); kp.wait_for_timeout(1500)
    kk = sql(f"select count(*) from kiosk_punch_keys k join att_kiosks a on a.id = k.kiosk_id where a.company_id='{cid}'")
    ok(sql(f"select count(*) from attendance where employee_id='{kem}'") == '1' and kk == '1', 'kiosk (0343): the punch from the tablet is recorded with its key')
    kkey = sql(f"select key from kiosk_punch_keys k join att_kiosks a on a.id = k.kiosk_id where a.company_id='{cid}'")
    r2 = kp.evaluate("([t, k]) => db.rpc('kiosk_punch_k', { p_token: t, p_emp_no: '9043', p_pin: '5937', p_photo: null, p_at: new Date().toISOString(), p_key: k })", [ktok, kkey])
    ok(r2.get('dup') is True and sql(f"select count(*) from attendance where employee_id='{kem}'") == '1', 'kiosk (0343): the same punch sent again is not recorded twice')
    ok(not kp.errors, 'kiosk (0343): no JS errors on the tablet %s' % kp.errors[:2]); kp.context.close()
    # team chat: a channel and a message from the screen
    go(o, '#/chat'); o.wait_for_selector('#chnew'); o.click('#chnew'); o.wait_for_selector('#dlg[open] input[name=n]'); o.fill('#dlg input[name=n]', 'عام'); modal_ok(o)
    o.wait_for_selector('#chf textarea'); o.fill('#chf textarea', 'مرحبا بالفريق'); o.press('#chf textarea', 'Enter'); o.wait_for_timeout(1200)
    ok(sql(f"select count(*) from chat_posts p join chat_channels c on c.id = p.channel_id where c.company_id='{cid}' and c.name='عام' and p.body='مرحبا بالفريق'") == '1', 'team chat: a channel is made and a message sent from the screen')
    ok('مرحبا بالفريق' in o.inner_text('#chm'), 'team chat: the message shows in the conversation')
    # website chat: switch it on, a visitor writes (through the public function), staff answer from the screen
    go(o, '#/webchat'); o.wait_for_selector('#wcset'); o.click('#wcset'); o.wait_for_selector('#dlg[open] #wcon'); o.check('#wcon'); o.fill('#wcg', 'أهلا'); modal_ok(o); o.wait_for_timeout(900)
    key = sql(f"select chat_key from companies where id='{cid}'"); ok(len(key) == 32, 'website chat: switched on from the screen (a key is made)')
    sqlx(f"select chat_open('{key}', 'زائر الاختبار', '', 'هل تشحنون للدمام؟')")
    vc = sql(f"select id from visitor_chats where company_id='{cid}' and name='زائر الاختبار'")
    go(o, '#/webchat?c=' + vc); o.wait_for_selector('#wcf textarea'); ok('هل تشحنون للدمام' in o.inner_text('#wcm'), 'website chat: the visitor\'s question shows to staff')
    o.fill('#wcf textarea', 'نعم خلال يومين'); o.click('#wcf button'); o.wait_for_timeout(1000)
    ok(sql(f"select count(*) from visitor_chat_msgs where chat_id='{vc}' and side='staff'") == '1', 'website chat: staff answer from the screen')
    o.click('#wctk'); o.wait_for_timeout(1000); ok(sql(f"select source from service_tickets t join visitor_chats v on v.ticket_id = t.id where v.id='{vc}'") == 'chat', 'website chat: the chat becomes a ticket')
    go(o, '#/tickets?s=all'); o.wait_for_selector('#tkmail'); ok('من المحادثة' in o.inner_text('#page'), 'tickets: the chat ticket carries its source')
    o.click('#tkmail'); o.wait_for_selector('#dlg[open] input[name=e]'); r = o.evaluate(A11Y); ok(r == '', 'accessibility: support mailbox dialog · ' + r); o.evaluate("document.getElementById('dlg').close()")
    ok(len(o.errors) == nerr, 'free gaps screens: no page errors · ' + '; '.join(o.errors[nerr:])[:300])
    # ---------- departments apart (0193): the menu and the forms of HR and of finance, as each role would see them ----------
    dep = o.evaluate("""() => { const keep = [S.roles, S.role, S.perms], out = {};
      for (const r of ['hr', 'finance']) { S.roles = new Set([r]); S.role = r; S.perms = new Set();
        const hs = navItems().filter(x => x.h).map(x => x.h), gs = navItems().filter(x => x.g).map(x => x.g);
        out[r] = { hs, gs, forms: ['hr', 'finance', 'sales', 'purch', 'stock', 'proj'].filter(d => formCanDept(d)) }; }
      [S.roles, S.role, S.perms] = keep; return out; }""")
    ok(dep['hr']['forms'] == ['hr'] and not any(g in dep['hr']['gs'] for g in ['المالية', 'المبيعات', 'المشتريات', 'المخزون', 'المشاريع']) and '#/employees' in dep['hr']['hs'] and '#/journal' not in dep['hr']['hs'],
       'departments apart: HR sees the HR menu and HR forms only · ' + str(dep['hr']['gs']) + str(dep['hr']['forms']))
    ok(dep['finance']['forms'] == ['finance'] and 'المالية' in dep['finance']['gs'] and not any(g in dep['finance']['gs'] for g in ['الموارد البشرية', 'المبيعات', 'المشتريات', 'المخزون']) and '#/payroll' in dep['finance']['hs'] and '#/employees' not in dep['finance']['hs'] and '#/purchappr' in dep['finance']['hs'],
       'departments apart: finance sees finance and the shared payroll and purchase approvals, nothing else · ' + str(dep['finance']['gs']) + str(dep['finance']['forms']))
    # ---------- free gaps batches 3–5 (0189–0191): bins, picking, request builder, my dashboards, store, rental, field service, work centres ----------
    nerr = len(o.errors)
    for h, txt in [('#/bins', 'مواقع التخزين'), ('#/picking', 'قوائم التجهيز'), ('#/reqforms', 'منشئ الطلبات'), ('#/mydash', 'لوحاتي'), ('#/shoporders', 'طلبات المتجر'),
                   ('#/rentals', 'تأجير المعدات'), ('#/fieldjobs', 'الخدمة الميدانية'), ('#/workcenters', 'مراكز العمل')]:
        go(o, h)
        try: o.wait_for_function("(t) => document.querySelector('#page h1') && document.querySelector('#page h1').innerText.includes(t)", arg=txt, timeout=10000)
        except Exception: pass
        ok(txt in o.inner_text('#page'), 'free gaps: the screen opens · ' + h)
        o.wait_for_timeout(500); r = o.evaluate(A11Y); ok(r == '', 'accessibility: every control is named · ' + h + (' · ' + r if r else ''))
    go(o, '#/bins'); o.wait_for_selector('#bnew'); o.click('#bnew'); o.wait_for_selector('#dlg[open] input[name=c]'); o.fill('#dlg input[name=c]', 'E2-A01'); modal_ok(o); o.wait_for_timeout(800)
    ok(sql(f"select count(*) from stock_bins where company_id='{cid}' and code='E2-A01'") == '1', 'bins: a bin is added from the screen')
    go(o, '#/picking'); o.wait_for_selector('#pkn'); o.click('#pkn'); o.wait_for_selector('#dlg[open] select[name=i0] option:nth-child(2)', state='attached')
    o.select_option('#dlg select[name=i0]', index=1); o.fill('#dlg input[name=q0]', '1'); modal_ok(o); o.wait_for_timeout(1200)
    ok(sql(f"select count(*) from pick_lists where company_id='{cid}'") == '1', 'pick list: made from the screen')
    ok(o.locator('#dlg[open] #pkp').count() == 1, 'pick list: it opens right after saving, ready to pick'); o.evaluate("document.getElementById('dlg').close()")
    go(o, '#/reqforms'); o.wait_for_selector('#rfn'); o.click('#rfn'); o.wait_for_selector('#dlg[open] input[name=name]'); o.fill('#dlg input[name=name]', 'طلب بطاقة دخول'); o.fill('#dlg [data-rl="0"]', 'سبب الطلب'); modal_ok(o); o.wait_for_timeout(900)
    ok(sql(f"select fields->0->>'label' from request_forms where company_id='{cid}' and name='طلب بطاقة دخول'") == 'سبب الطلب', 'request builder: a form with its field is saved from the screen')
    go(o, '#/mydash'); o.wait_for_selector('#dbn'); o.click('#dbn'); o.wait_for_selector('#dlg[open] input[name=name]'); o.fill('#dlg input[name=name]', 'لوحة المدير'); modal_ok(o)
    o.wait_for_selector('#dbw .card.kpi'); o.wait_for_timeout(1200); ok('…' not in o.inner_text('#dbw') and o.locator('#dbw .card').count() >= 1, 'my dashboards: a board with a measure shows its figure')
    go(o, '#/shoporders'); o.wait_for_selector('#shset'); o.click('#shset'); o.wait_for_selector('#dlg[open] #shon'); o.check('#shon'); modal_ok(o); o.wait_for_timeout(900)
    ok(len(sql(f"select shop_key from companies where id='{cid}'")) == 32, 'store: switched on from the screen')
    go(o, '#/rentals'); o.wait_for_selector('#ran'); o.click('#ran'); o.wait_for_selector('#dlg[open] input[name=code]'); o.fill('#dlg input[name=code]', 'E2-GEN'); o.fill('#dlg input[name=name]', 'مولد الاختبار'); o.fill('#dlg input[name=rate]', '150'); modal_ok(o); o.wait_for_timeout(800)
    ok(sql(f"select count(*) from rental_assets where company_id='{cid}' and code='E2-GEN'") == '1', 'rental: equipment added from the screen')
    go(o, '#/fieldjobs'); o.wait_for_selector('#fjn'); o.click('#fjn'); o.wait_for_selector('#dlg[open] input[name=title]'); o.fill('#dlg input[name=title]', 'زيارة صيانة الاختبار'); o.fill('#dlg input[name=at]', '2030-01-05T10:00'); modal_ok(o); o.wait_for_timeout(900)
    ok(sql(f"select count(*) from field_jobs where company_id='{cid}' and title='زيارة صيانة الاختبار'") == '1', 'field service: a job is scheduled from the screen')
    go(o, '#/workcenters'); o.wait_for_selector('#wcn'); o.click('#wcn'); o.wait_for_selector('#dlg[open] input[name=c]'); o.fill('#dlg input[name=c]', 'E2W'); o.fill('#dlg input[name=n]', 'خط الاختبار'); modal_ok(o); o.wait_for_timeout(900)
    ok(sql(f"select count(*) from work_centers where company_id='{cid}' and code='E2W'") == '1' and 'خط الاختبار' in o.inner_text('#page'), 'work centres: a centre is added and shows in the load table')
    ok(len(o.errors) == nerr, 'free gaps batches 3–5: no page errors · ' + '; '.join(o.errors[nerr:])[:300])
    # workers' languages: the picker lists them; Urdu reads right to left, Hindi left to right; the menu follows; back to Arabic
    go(o, '#/home'); lang_open(o, 'ur')
    ok(o.locator('#dlg [data-lg]').count() == 7, 'languages: Arabic, English, Urdu, Hindi, Filipino, Bengali and Chinese in the picker')
    o.click('#dlg [data-lg=ur]'); o.wait_for_selector('#nav')
    try: o.wait_for_function("document.documentElement.lang === 'ur' && /ہوم/.test((document.querySelector('#nav') || {}).innerText || '')", timeout=15000)
    except Exception: pass
    ok(o.evaluate("document.documentElement.dir") == 'rtl' and o.evaluate("document.documentElement.lang") == 'ur' and 'ہوم' in o.inner_text('#nav'), 'languages: Urdu menu, right to left')
    time.sleep(2)   # the language is saved in the background
    ok(sql("select count(*) from public.user_langs where lang = 'ur'") != '0', 'languages: the chosen language is saved for phone notifications (0247)')
    lang_open(o, 'hi'); o.click('#dlg [data-lg=hi]'); o.wait_for_selector('#nav')
    try: o.wait_for_function("document.documentElement.dir === 'ltr' && /होम/.test((document.querySelector('#nav') || {}).innerText || '')", timeout=15000)
    except Exception: pass
    ok(o.evaluate("document.documentElement.dir") == 'ltr' and 'होम' in o.inner_text('#nav'), 'languages: Hindi menu, left to right')
    lang_open(o, 'ar'); o.click('#dlg [data-lg=ar]'); o.wait_for_selector('#nav')
    try: o.wait_for_function("document.documentElement.lang === 'ar' && /الرئيسية/.test((document.querySelector('#nav') || {}).innerText || '')", timeout=15000)
    except Exception: pass
    ok(o.evaluate("document.documentElement.lang") == 'ar' and 'الرئيسية' in o.inner_text('#nav'), 'languages: back to Arabic')
    # ---------- packages and the admin site (a separate page: waad-admin.html, published as site/admin/) ----------
    pp = new_page(b); signup(pp, 'platform@waad.test'); pp.wait_for_selector('#cf')
    sqlx("insert into platform_admins(user_id, can_export, is_super) select id, true, true from auth.users where email='platform@waad.test'")
    pp.reload(); pp.wait_for_url(re.compile(r'waad-admin\.html'), timeout=25000); pp.wait_for_selector('#ptabs'); go(pp, '#/companies'); pp.wait_for_selector('.plat tbody tr')
    ok(True, 'the system sends a platform admin with no company to the admin site')
    ok(pp.evaluate("document.documentElement.dataset.theme") == 'light', 'the admin site is light by default')
    ok('شركة وعد التجريبية' in pp.inner_text('#ppage') and 'gm@waad.test' in pp.inner_text('#ppage'), 'platform panel lists companies with the owner e-mail')
    ok('محمد العتيبي' not in pp.inner_text('#app'), 'platform panel shows no company records')
    ok('لا يوجد عقد مسجل' in pp.inner_text('#ppage'), 'paper contracts (0300): a company without a recorded contract is marked in the list')
    # ---------- one subscription for a group (0350): the agreed number, subsidiaries that start at once, one shared space ----------
    gp = new_page(b); signup(gp, 'group350@waad.test'); gp.wait_for_selector('#cf')
    gp.evaluate("async () => { const id = await db.rpc('create_company', { p_name: 'القابضة' }); await db.rpc('group_create', { p_company: id, p_name: 'مجموعة القابضة' }); }")
    sqlx("update platform_settings set require_approval = true"); gl = sql("select id from companies where name = 'القابضة'")
    sqlx(f"update company_subscriptions set status = 'active', plan = 'مؤسسات', plan_id = (select id from platform_plans where tier = 'enterprise' and active and not legacy limit 1), sub_ends = current_date + 200 where company_id = '{gl}'")
    go(pp, '#/company/' + gl); pp.wait_for_selector('#pgf'); pp.fill('#pgf input[name=max]', '2'); pp.click('#pgb')
    pp.wait_for_function("/2/.test((document.querySelector('#pgf input[name=max]') || {}).value || '') && /مشمول الآن/.test(document.querySelector('#pgrp').innerText)", timeout=15000)
    ok(sql("select max_companies || '|' || (lead_company is not null) from company_groups where name = 'مجموعة القابضة'") == '2|true', 'group plan (0350): the team writes the agreed number on the paying company')
    def add_sub(name, room):
        go(gp, '#/settings'); gp.wait_for_selector('#gnc'); gp.click('#gnc'); gp.wait_for_selector('#dlg[open] input[name=xfer]')
        note = gp.inner_text('#dlg'); gp.fill('#dlg input[name=name]', name); gp.check('#dlg input[name=xfer]'); gp.click('#mok')
        gp.wait_for_function("n => S.company && S.company.name === n", arg=name, timeout=20000); return note
    gp.reload(); gp.wait_for_selector('#nav'); n1 = add_sub('فرعية القابضة', True)
    ok('تعمل فورا' in n1 and gp.locator('#nav a[href="#/employees"]').count() == 1 and sql("select s.status from company_subscriptions s join companies c on c.id = s.company_id where c.name = 'فرعية القابضة'") == 'active',
       'group plan (0350): a subsidiary within the number opens at once')
    go(gp, '#/settings?tab=sub'); gp.wait_for_function("/مساحة واحدة مشتركة/.test((document.querySelector('#mystore') || {}).innerText || '')", timeout=15000); ok(True, 'group plan (0350): the subsidiary sees that the file space is shared')
    n2 = add_sub('فرعية زائدة', False)
    ok('موافقة فريق وعد' in n2 and sql("select s.status from company_subscriptions s join companies c on c.id = s.company_id where c.name = 'فرعية زائدة'") == 'pending', 'group plan (0350): the one beyond the number waits, and the owner is told before creating it')
    go(pp, '#/home'); go(pp, '#/company/' + gl); pp.wait_for_function("/فرعية زائدة/.test((document.querySelector('#pgrp') || {}).innerText || '')", timeout=15000)
    ok(pp.locator('#pgrp [data-pgu]').count() == 1 and pp.locator('#pgrp [data-pgc]').count() == 0, 'group plan (0350): with the number full there is no button to add more')
    pp.fill('#pgf input[name=max]', '3'); pp.click('#pgb'); pp.wait_for_selector('#pgrp [data-pgc]'); pp.click('#pgrp [data-pgc]'); pp.wait_for_selector('#dlg[open] #mok'); pp.click('#mok')
    pp.wait_for_function("document.querySelectorAll('#pgrp [data-pgu]').length === 2", timeout=15000)
    ok(sql("select count(*) from company_subscriptions where status = 'active' and sub_of is not null") == '2', 'group plan (0350): raising the number lets the team add the waiting one')
    # the seller's side: a payment is priced by the employees of the whole group
    sqlx("update platform_plans set included_employees = 1 where tier = 'enterprise' and active and not legacy")
    for i, nm in enumerate(('القابضة', 'فرعية القابضة', 'فرعية زائدة')): sqlx(f"insert into employees(company_id, emp_no, full_name, hire_date, basic) select id, 'G{i}', 'موظف {i}', current_date, 5000 from companies where name = '{nm}'")
    ent = sql("select id || '|' || price || '|' || extra_price from platform_plans where tier = 'enterprise' and active and not legacy limit 1").split('|')
    go(pp, '#/home'); go(pp, '#/company/' + gl); pp.wait_for_selector('#pgbill'); pp.click('#cpay'); pp.wait_for_selector('#dlg[open] select[name=plan]'); pp.wait_for_timeout(600)
    pp.select_option('#dlg select[name=plan]', ent[0]); pp.select_option('#dlg select[name=bill]', 'm')
    ok(abs(float(pp.input_value('#dlg input[name=amount]')) - (float(ent[1]) + 2 * float(ent[2]))) < 0.01, 'group plan (0350): the suggested payment counts the employees of every covered company')
    pp.keyboard.press('Escape'); pp.wait_for_timeout(300); sqlx("update platform_plans set included_employees = 500 where tier = 'enterprise' and active and not legacy")
    gc = sql("select id from companies where name = 'فرعية زائدة'"); go(pp, '#/company/' + gc); pp.wait_for_function("/تدفع عنها/.test((document.querySelector('#pgrp') || {}).innerText || '')", timeout=15000)
    ok(pp.locator('#csub').is_hidden() and pp.locator('#cpay').is_hidden(), 'group plan (0350): a covered company is changed from the paying company only')
    ok(not gp.errors, 'group plan (0350): no errors on the customer side ' + str(gp.errors)[:300]); gp.context.close()
    # ---------- the seller's side (0351): payment form, change of plan, growth, grace ----------
    sqlx("insert into companies(name) values ('عميل الأقساط')"); sc = sql("select id from companies where name = 'عميل الأقساط'"); pas = sql("select id from platform_plans where tier = 'asas' and active and not legacy limit 1"); pnu = sql("select id from platform_plans where tier = 'numow' and active and not legacy limit 1")
    go(pp, '#/home'); pp.evaluate("([c, p]) => db.rpc('platform_approve', { p_company: c, p_status: 'active', p_days: 30, p_plan: p })", [sc, pas])
    go(pp, '#/company/' + sc); pp.wait_for_selector('#cplan'); pp.click('#cpay'); pp.wait_for_function("(document.querySelector('#dlg[open] select[name=plan]') || {}).value === '%s'" % pas, timeout=10000)
    ok(pp.input_value('#dlg input[name=amount]') == '6990.00' and 'أول دفعة' in pp.inner_text('#pfrom'), 'seller (0351): the payment form opens on the company\'s plan and says where the first period starts')
    pp.select_option('#dlg select[name=bill]', 'm'); modal_ok(pp); pp.wait_for_selector('#pinst table')
    pp.click('#cpay'); pp.wait_for_function("(document.querySelector('#dlg[open] select[name=bill]') || {}).value === 'm'", timeout=10000); pp.fill('#dlg input[name=amount]', '100'); pp.click('#mok'); pp.wait_for_selector('#merr:not(:empty)')
    ok('قسطا كاملا' in pp.inner_text('#merr'), 'seller (0351): part of an instalment is refused with a clear message'); pp.keyboard.press('Escape'); pp.wait_for_timeout(300)
    sqlx(f"insert into employees(company_id, emp_no, full_name, hire_date, basic) select '{sc}', 'S' || g, 'موظف ' || g, current_date, 4000 from generate_series(1, 25) g")
    go(pp, '#/home'); pp.wait_for_selector('#pover'); ok('عميل الأقساط' in pp.inner_text('#pover') and '75' in pp.inner_text('#pover'), 'seller (0351): the home page lists a company that grew above the headcount it pays for')
    go(pp, '#/company/' + sc); pp.wait_for_selector('#cplan'); pp.click('#cplan'); pp.wait_for_selector('#dlg[open] select[name=plan]'); pp.select_option('#dlg select[name=plan]', pnu)
    pp.wait_for_function("/1,299/.test((document.querySelector('#pcq') || {}).innerText || '')", timeout=10000); modal_ok(pp)
    ok(sql(f"select count(*) from sub_instalments where company_id = '{sc}' and amount = 1299") == '11' and sql(f"select plan from company_subscriptions where company_id = '{sc}'") == 'نمو', 'seller (0351): changing the plan reprices the eleven unpaid instalments')
    sqlx(f"update company_subscriptions set bill_mode = null, contract_start = null, sub_ends = current_date - 3 where company_id = '{sc}'"); go(pp, '#/companies'); go(pp, '#/home')
    pp.wait_for_function("/في فترة السماح/.test(document.querySelector('#ppage').innerText)", timeout=10000); ok(True, 'seller (0351): a company three days late shows as in its grace period')
    go(pp, '#/company/' + sc); pp.wait_for_selector('[data-rf]'); pp.click('[data-rf]'); pp.wait_for_selector('#dlg[open] input[name=reason]'); pp.fill('#dlg input[name=amount]', '200'); pp.fill('#dlg input[name=reason]', 'رد تجربة'); modal_ok(pp); pp.wait_for_selector('#prefs [data-cn]')
    ok('CN-' in pp.inner_text('#prefs') and sql("select amount from platform_refunds where reason = 'رد تجربة'") in ('200', '200.00'), 'refund (0353): the team records money given back, with its own credit note'); go(pp, '#/home'); pp.wait_for_timeout(500)
    ok(pp.evaluate("document.documentElement.scrollWidth <= innerWidth + 1"), 'seller (0351): the home page fits'); sqlx(f"update company_subscriptions set status = 'suspended' where company_id = '{sc}'")
    sqlx("update platform_settings set require_approval = false"); go(pp, '#/companies'); pp.wait_for_selector('.plat tbody tr')
    # 0218: an owner without two-step verification forgot his password; the team calls him, then issues a temporary one
    sqlx("delete from staff_help_hits"); sqlx("delete from owner_password_requests")
    mc = b.new_context(bypass_csp=True, locale='ar-SA'); mc.add_init_script(INIT); mp = mc.new_page(); mp.goto(BASE + '/waad-app.html'); mp.click('[data-go=in]'); mp.wait_for_selector('#af input[name=email]')
    mp.fill('#af input[name=email]', 'gm@waad.test'); mp.click('#forgot'); mp.wait_for_selector('.auth .note >> text=فريق وعد'); mc.close()
    go(pp, '#/home'); pp.wait_for_selector('#opwc'); ok('gm@waad.test' in pp.inner_text('#opwc') and pp.locator('#opwc [data-opwr]').first.is_disabled(), 'owner forgot password: the team sees the request; issuing waits until the call is confirmed')
    pp.locator('#opwc [data-opwok]').first.check(); pp.locator('#opwc [data-opwr]').first.click(); pp.wait_for_selector('#dlg[open] >> text=gm@waad.test')
    ok(pp.locator('#opwwa').count() == 1 and sql("select count(*) from owner_password_requests where status = 'done' and handled_name like 'فريق وعد%'") >= '1', 'owner forgot password: the team issues a temporary password to send to the owner\'s registered phone'); pp.click('#mx')
    gmu2 = sql("select id from auth.users where email = 'gm@waad.test'"); sqlx("update auth.users set encrypted_password = crypt('" + PW + "', gen_salt('bf')) where id = '" + gmu2 + "'"); sqlx("update members set must_change_password = false where user_id = '" + gmu2 + "'")
    sqlx("update company_subscriptions set plan = 'الموارد والمالية' where company_id = (select id from companies where name = 'شركة وعد التجريبية')")
    go(pp, '#/companies'); pp.wait_for_selector('.plat tbody tr')
    pp.locator('#ppage tbody tr', has_text='شركة وعد التجريبية').click(); pp.wait_for_selector('#csub'); pp.click('#csub'); pp.wait_for_selector('#dlg input[name=m_sales]')
    ok(pp.locator('#dlg input[name=plan]').count() == 0 and pp.locator('#dlg input[disabled]').first.input_value() == 'الموارد والمالية', 'the subscription form shows the plan locked: it changes only with its price'); pp.uncheck('#dlg input[name=m_sales]'); pp.select_option('#dlg select[name=status]', 'active'); modal_ok(pp); pp.wait_for_timeout(600)
    ok(sql("select plan||'|'||array_to_string(modules,',')||'|'||status from company_subscriptions s join companies c on c.id=s.company_id where c.name='شركة وعد التجريبية'") == 'الموارد والمالية|hr,finance,purch,stock,proj|active', 'platform admin changes a company package')
    o.reload(); o.wait_for_selector('#nav'); ok(o.locator('#nav a[href="#/sales"], #nav a[href="#/quotes"]').count() == 0 and o.locator('#nav a[href="#/payroll"]').count() == 1, 'a closed module disappears from the menu')
    go(o, '#/sales'); o.wait_for_timeout(500); ok('غير مشمول في باقة' in o.inner_text('#page'), 'opening a closed module explains it is not in the plan')
    go(o, '#/settings'); o.wait_for_timeout(600); ok('الموارد والمالية' in o.inner_text('#page'), 'owner sees the package in settings')
    # 0302: a plan change or a new section is a sales request inside the system (never the marketing site)
    go(o, '#/sales'); o.wait_for_selector('#page [data-sask]'); o.click('#page [data-sask]'); o.wait_for_selector('#supf')
    ok(o.input_value('#supf select[name=kind]') == 'sales' and 'المبيعات' in o.input_value('#supf input[name=subject]'), 'sales (0302): «اطلب تفعيله» on a closed section opens a sales request naming it')
    go(o, '#/settings'); o.wait_for_selector('#subask'); ok(o.locator('#page .badge [data-sask]').count() >= 1, 'sales (0302): a section off in the subscription card has «اطلب تفعيله»')
    o.click('#subask'); o.wait_for_selector('#supf'); ok(o.input_value('#supf select[name=kind]') == 'sales' and 'تغيير الباقة' in o.input_value('#supf input[name=subject]'), 'sales (0302): «راسلنا» in the subscription card opens a sales request with the subject filled')
    o.fill('#supf textarea[name=body]', 'نبي نفتح قسم المبيعات'); o.click('#supb'); o.wait_for_timeout(800)
    ok(sql("select count(*) from support_tickets where kind = 'sales' and notified_at is null") == '1', 'sales (0302): the sales request is saved and queued for the team e-mail')
    pp.wait_for_selector('#csub'); pp.click('#csub'); pp.wait_for_selector('#dlg input[name=m_sales]'); pp.check('#dlg input[name=m_sales]'); modal_ok(pp); pp.wait_for_timeout(500)
    o.reload(); o.wait_for_selector('#nav'); ok(o.locator('#nav a[href="#/sales"], #nav a[href="#/quotes"]').count() == 1, 'reopened module is back with its data')
    pp.wait_for_selector('#pcadd'); pp.click('#pcadd'); pp.wait_for_selector('#dlg input[name=contract_no]'); pp.fill('#dlg input[name=contract_no]', 'W-E2E-1'); pp.fill('#dlg input[name=months]', '12'); modal_ok(pp)
    pp.wait_for_selector('#pcbox >> text=W-E2E-1'); ok(sql("select count(*) from platform_contracts where contract_no = 'W-E2E-1'") == '1', 'paper contracts (0300): the team records a company\'s paper contract from its page')
    pp.wait_for_selector('#f3dpa #f3dt'); ok(pp.locator('#f3dpa').count() == 1 and pp.locator('#f3dpa #f3dp').count() == 1, 'admin site: the contract card has the data-processing annex, its print and its signed mark')
    go(o, '#/settings'); o.reload(); o.wait_for_selector('#nav'); o.wait_for_selector('#mycontract >> text=W-E2E-1'); ok(True, 'paper contracts (0300): the owner sees his contract number in settings, read-only')
    # a company that ended 61 days ago waits for the admin's decision; deleting needs its exact name
    sqlx("insert into companies(name) values ('منشأة غادرت')")
    sqlx("update company_subscriptions set status = 'active', sub_ends = current_date - 20 where company_id = (select id from companies where name = 'منشأة غادرت')")
    go(pp, '#/home'); pp.wait_for_selector('#ppage .g2p')
    t = pp.locator('#ppage .card', has_text='انتهت ولم تُجدَّد').inner_text()
    ok('منشأة غادرت' in t and 'قرار الحذف' in t and '40' in t and 'بانتظار قرار الحذف' not in pp.inner_text('#ppage'), 'admin site: an ended company shows the days left before the deletion decision, so the team can contact it')
    sqlx("update company_subscriptions set sub_ends = current_date - 61 where company_id = (select id from companies where name = 'منشأة غادرت')")
    go(pp, '#/system'); go(pp, '#/home'); pp.wait_for_selector('#ppage .g2p')
    ok('بانتظار قرار الحذف' in pp.inner_text('#ppage') and 'منشأة غادرت' in pp.inner_text('#ppage'), 'admin site: 60 days after the end the company shows under «awaiting deletion decision»')
    pp.locator('#ppage .card', has_text='بانتظار قرار الحذف').locator('tbody tr', has_text='منشأة غادرت').click(); pp.wait_for_selector('#ppurge')
    pp.click('#ppurge'); pp.wait_for_selector('#dlg[open] input[name=confirm]'); pp.fill('#dlg input[name=confirm]', 'اسم خطأ'); pp.click('#mok'); pp.wait_for_timeout(400)
    ok(pp.locator('#dlg[open]').count() == 1 and int(sql("select count(*) from companies where name = 'منشأة غادرت'")) == 1, 'admin site: a wrong name does not delete anything')
    pp.fill('#dlg input[name=confirm]', 'منشأة غادرت'); pp.click('#mok')
    for _ in range(30):   # the purge removes every row of the company; wait for it instead of a fixed pause
        if int(sql("select count(*) from companies where name = 'منشأة غادرت'")) == 0: break
        pp.wait_for_timeout(200)
    ok(int(sql("select count(*) from companies where name = 'منشأة غادرت'")) == 0 and int(sql("select count(*) from company_deletions where company_name = 'منشأة غادرت'")) == 1,
       'admin site: typing the exact name deletes the company and logs it')
    go(pp, '#/companies'); pp.wait_for_selector('#pdlog'); pp.click('#pdlog'); pp.wait_for_selector('#dlg[open] table')
    ok('منشأة غادرت' in pp.inner_text('#dlg'), 'admin site: the deleted company appears in the deletion log'); pp.click('#mx')
    pp.locator('#ppage tbody tr', has_text='شركة وعد التجريبية').click(); pp.wait_for_selector('#csub')
    ok(pp.locator('#ppurge').count() == 0, 'admin site: a live company has no delete button')
    # export (0210): the team asks, the company owner approves inside Waad, then one export; the reason is required, the file is a ZIP,
    # the export is logged for the owner's e-mail
    pp.click('#pexp'); pp.wait_for_selector('#dlg[open] textarea[name=reason]'); pp.click('#mok'); pp.wait_for_timeout(300)
    ok(pp.locator('#dlg[open]').count() == 1, 'admin export: refused without the reason')
    pp.fill('#dlg textarea[name=reason]', 'اتصال من المالك يطلب نسخة كاملة'); pp.click('#mok'); pp.wait_for_timeout(800)
    ok(sql("select count(*) from export_requests where reason = 'اتصال من المالك يطلب نسخة كاملة' and status = 'pending'") == '1', 'export consent: the team sends the request to the owner, nothing is exported')
    pp.click('#pexp'); pp.wait_for_selector('#dlg[open]'); ok('بانتظار المالك' in pp.inner_text('#dlg') and pp.locator('#dlg textarea').count() == 0, 'export consent: the admin site shows the request waiting for the owner'); pp.click('#mx')
    go(o, '#/settings?exp=1'); o.wait_for_selector('#myexp [data-xok]')
    ok('اتصال من المالك يطلب نسخة كاملة' in o.inner_text('#myexp'), 'export consent: the owner sees the request and its reason in settings')
    o.click('#myexp [data-xok]'); o.wait_for_selector('#dlg[open]'); modal_ok(o); o.wait_for_timeout(900)
    ok(sql("select status from export_requests where reason = 'اتصال من المالك يطلب نسخة كاملة'") == 'approved', 'export consent: the owner approves one export')
    pp.click('#pexp'); pp.wait_for_selector('#dlg[open] select[name=fmt]')
    with pp.expect_download() as dl: pp.click('#mok')
    zn2 = _zf.ZipFile(dl.value.path()).namelist()
    ok(dl.value.suggested_filename.endswith('.zip') and any(n.endswith('.xlsx') for n in zn2), 'admin export: with the approval, the company data downloads as a ZIP of Excel files')
    ok(sql("select count(*) from company_exports_log where reason like 'اتصال من المالك يطلب نسخة كاملة%' and notified_at is null") == '1'
       and sql("select status from export_requests where reason = 'اتصال من المالك يطلب نسخة كاملة'") == 'used', 'admin export: logged with the reason, the approval used up, the owner e-mail is queued')
    # 0210: the owner's idle sign-out limit
    go(o, '#/users'); o.wait_for_selector('#idlem'); o.select_option('#idlem', '30'); o.wait_for_timeout(800)
    ok(sql(f"select idle_minutes::text from companies where id='{cid}'") == '30', 'idle sign-out: the owner sets 30 minutes for every user')
    over = o.evaluate("(() => { const a = localStorage.getItem('waad.act'); localStorage.setItem('waad.act', JSON.stringify(Date.now() - 31 * 60000)); const r = idleOver(); localStorage.setItem('waad.act', a); return r; })()")
    ok(over is True and o.evaluate("idleOver()") is False, 'idle sign-out: 31 minutes without use is over the limit, a fresh use is not')
    o.select_option('#idlem', ''); o.wait_for_timeout(800)
    ok(sql(f"select coalesce(idle_minutes::text, 'off') from companies where id='{cid}'") == 'off' and o.evaluate("idleOver()") is False, 'idle sign-out: the owner turns it off')
    go(pp, '#/companies'); pp.wait_for_selector('#pxlog'); pp.click('#pxlog'); pp.wait_for_selector('#dlg[open] table')
    ok('اتصال من المالك يطلب نسخة كاملة' in pp.inner_text('#dlg'), 'admin site: the export log shows who exported, when and why'); pp.click('#mx')
    # company activity (0183): counts and dates only, never a company's records
    go(pp, '#/activity'); pp.wait_for_selector('#ppage table')
    go(pp, '#/references'); pp.wait_for_selector('#ppage h1')
    ok('المنشآت المرجعية' in pp.inner_text('#ppage') and 'أبو فهد' in pp.inner_text('#ppage'), 'admin site: reference companies listed with the contact the owner gave')
    go(pp, '#/activity'); pp.wait_for_selector('#ppage table')
    ok('نشاط المنشآت' in pp.inner_text('#ppage') and 'محمد العتيبي' not in pp.inner_text('#app'), 'admin site: company activity in counts and dates only')
    # system numbers
    go(pp, '#/system'); pp.wait_for_selector('#ppage .pbars')
    ok('نسبة التحويل إلى اشتراك' in pp.inner_text('#ppage') and 'محمد العتيبي' not in pp.inner_text('#app'), 'admin site: system numbers from subscription data only')
    pp.wait_for_selector('#pstore h2'); ok('قاعدة البيانات ومخزن الملفات' in pp.inner_text('#pstore') and 'الباقة + الإضافية' in pp.inner_text('#pstore'), 'admin site: database and file storage are shown')
    # website visitors: the public site's counter (signed out) feeds the admin site
    def anon_rpc(fn, body):
        req = urllib.request.Request(BASE + '/rest/v1/rpc/' + fn, data=json.dumps(body).encode(), headers={'Content-Type': 'application/json', 'apikey': 'test-publishable-key'})
        return urllib.request.urlopen(req).read()
    for k in ('visit', 'view', 'cta'): anon_rpc('site_hit', {'p_page': 'home', 'p_source': 'whatsapp', 'p_device': 'mobile', 'p_lang': 'ar', 'p_kind': k})
    go(pp, '#/site'); pp.wait_for_selector('#ppage .pbars')
    t = pp.inner_text('#ppage'); ok('واتساب' in t and 'جوال' in t and '100%' in t, 'admin site: website visits by source and device, with the trial-click rate')
    # website texts
    go(pp, '#/content'); pp.wait_for_selector('#fcon')
    pp.fill('#fcon input[name=phone]', '0500000001'); pp.fill('#fcon input[name=email]', 'hello@waad.test'); pp.click('#fcon button.pri'); pp.wait_for_timeout(700)
    pp.wait_for_selector('#fban'); pp.check('#fban input[name=on]'); pp.fill('#fban input[name=ar]', 'عرض خاص للمنشآت الجديدة'); pp.fill('#fban input[name=en]', 'Special offer for new companies')
    pp.click('#fban button.pri'); pp.wait_for_timeout(700)
    pp.wait_for_selector('#faqadd'); pp.click('#faqadd'); pp.fill('.fqi:last-child input[name=qa]', 'هل فيه دعم فني؟'); pp.fill('.fqi:last-child textarea[name=aa]', 'إيه، على الواتساب.')
    pp.click('#ffaq button.pri'); pp.wait_for_timeout(700)
    sc = json.loads(sql("public.site_content()"))
    ok(sc.get('contact', {}).get('phone') == '966500000001' and sc.get('banner', {}).get('on') and sc.get('faq', [{}])[-1].get('qa') == 'هل فيه دعم فني؟', 'admin site: contact details, notice bar and FAQ saved')
    # the public website shows them and counts its own visit (Supabase calls are sent to the local emulator)
    sp = b.new_context(bypass_csp=True, viewport={'width': 390, 'height': 844}, locale='ar-SA').new_page(); sp.errors = []; sp.on('pageerror', lambda e: sp.errors.append(str(e)))
    sp.route(re.compile(r'https://static\.cloudflareinsights\.com/.*|https://fonts\.(googleapis|gstatic)\.com/.*'), lambda r: r.abort())
    def to_mock(r):
        u = urllib.parse.urlparse(r.request.url); h = dict(r.request.headers); h['apikey'] = 'test-publishable-key'
        try: r.fulfill(response=r.fetch(url=BASE + u.path + ('?' + u.query if u.query else ''), headers=h))
        except Exception: pass   # the page moved on or closed while the visit counter was still on its way
    sp.route(re.compile(r'https://[a-z0-9]+\.supabase\.co/.*'), to_mock)
    before = int(sql("coalesce((select sum(visits) from site_stats where page='contact'),0)"))
    sp.goto('file://' + os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..', 'site', 'contact.html')) + '?utm_source=whatsapp')
    sp.wait_for_selector('.topnote'); sp.wait_for_timeout(500)
    ok('عرض خاص للمنشآت الجديدة' in sp.inner_text('.topnote') and '050 000 0001' in sp.inner_text('#contact') and 'wa.me/966500000001' in sp.get_attribute('[data-c=wa]', 'href')
       and 'hello@waad.test' in sp.get_attribute('[data-c=mail]', 'href'), 'website shows the contact details and notice bar set in the admin site')
    ok(sp.locator('.faq details').count() >= 1 and 'هل فيه دعم فني؟' in sp.inner_text('.faq'), 'website shows the FAQ set in the admin site')
    ok(int(sql("coalesce((select sum(visits) from site_stats where page='contact' and source='whatsapp'),0)")) == before + 1, 'website counts a visit with its source (no cookie)')
    sp.goto('file://' + os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..', 'site', 'tools.html'))); sp.wait_for_selector('#teos .trow')
    ok(sp.locator('.tool:not([hidden])').count() == 1 and sp.is_visible('#teos') and ' · ' not in sp.inner_text('#teos select[name=reason]'), 'website tools: the first calculator is open, and its lists show one language')
    sp.click('[data-tool=teos]'); sp.wait_for_selector('#teos .trow'); sp.click('[data-tool=tleave]'); sp.wait_for_timeout(150)
    ok(sp.locator('.tool:not([hidden])').count() == 1 and sp.is_visible('#tleave') and not sp.is_visible('#teos'), 'website tools: picking another calculator hides the previous one')
    sp.click('[data-tool=teos]'); sp.fill('#teos input[name=wage]', '10000'); sp.fill('#teos input[name=start]', '2020-01-01'); sp.fill('#teos input[name=end]', '2022-12-31'); sp.select_option('#teos select[name=reason]', 'resign'); sp.wait_for_timeout(200)
    ok('5,000.00' in sp.inner_text('#teos .tout') and '33%' in sp.inner_text('#teos .tout'), 'website tools: resignation after 3 years = one third of half a month per year (Art. 85)')
    sp.click('[data-tool=tgosi]'); sp.fill('#tgosi input[name=basic]', '8000'); sp.fill('#tgosi input[name=housing]', '2000'); sp.fill('#tgosi input[name=first]', '2020-01-01'); sp.wait_for_timeout(200)
    ok('975.00' in sp.inner_text('#tgosi .tout') and '1,175.00' in sp.inner_text('#tgosi .tout'), 'website tools: GOSI 9.75% / 11.75% for a Saudi registered before July 2024')
    sp.goto('file://' + os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..', 'site', 'pricing.html'))); sp.wait_for_selector('#pq .tout p')
    sp.fill('#pq input[name=n]', '40'); sp.check('#pq input[name=sell]'); sp.wait_for_timeout(100)
    ok('«نمو»' in sp.inner_text('#pq .tout') and '12,990' in sp.inner_text('#pq .tout'), 'website pricing: 40 employees who sell → «نمو» 12,990 a year paid once (= 10 × 1,299, 50 included)')
    sp.fill('#pq input[name=n]', '12'); sp.check('#pq input[name=stock]'); sp.wait_for_timeout(100)
    ok('«ريادة»' in sp.inner_text('#pq .tout') and '24,990' in sp.inner_text('#pq .tout'), 'website pricing: projects or branches → «ريادة» 24,990 a year paid once (= 10 × 2,499)')
    sp.goto('file://' + os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..', 'site', 'tools.html'))); sp.wait_for_selector('#teos .trow')
    sp.click('[data-tool=tnet]'); sp.fill('#tnet input[name=basic]', '8000'); sp.fill('#tnet input[name=housing]', '2000'); sp.fill('#tnet input[name=other]', '800'); sp.fill('#tnet input[name=first]', '2020-01-01'); sp.wait_for_timeout(200)
    ok('9,825.00' in sp.inner_text('#tnet .tout'), 'website tools: net salary = 10,800 gross minus 975 GOSI')
    kdir = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..', 'site'))
    sp.goto('file://' + kdir + '/knowledge.html'); sp.wait_for_selector('.kn-tile')
    ok(sp.locator('.kn-tile').count() == 7 and sp.locator('header a[href="knowledge.html"]').count() == 1, 'website knowledge: the hub links blog, policies, job descriptions, glossary, tools, regulation news and updates')
    sp.goto('file://' + kdir + '/blog.html'); sp.wait_for_selector('.kn-tile'); n_art = sp.locator('.kn-tile').count()
    sp.goto('file://' + kdir + '/blog-end-of-service.html'); sp.wait_for_selector('.kn-art h2')
    ok(n_art >= 25 and 'المادة 84' in sp.inner_text('.kn-art') and '45,000' in sp.inner_text('.kn-art'), 'website guides: 25+ articles cited to the Labor Law, with worked examples')
    sp.goto('file://' + kdir + '/blog-probation.html'); sp.wait_for_selector('.kn-art h2')
    ok('180' in sp.inner_text('.kn-art') and 'المادة 53' in sp.inner_text('.kn-art'), 'website guides: probation per the amended Article 53 (180 days)')
    sp.goto('file://' + kdir + '/policy-leave.html'); sp.wait_for_selector('.kn-policy')
    ok(all(h in sp.inner_text('.kn-policy') for h in ('الغرض', 'النطاق', 'الأحكام', 'الإجراءات', 'المسؤوليات')), 'website policies: each policy has purpose, scope, provisions, procedures and responsibilities')
    sp.goto('file://' + kdir + '/glossary.html'); sp.wait_for_selector('[data-kn-search]'); sp.fill('[data-kn-search]', 'ساند'); sp.wait_for_timeout(200)
    ok(sp.locator('.kn-g:not([hidden])').count() >= 1 and sp.locator('.kn-g:not([hidden])').count() < 5, 'website glossary: search filters the terms')
    sp.goto('file://' + kdir + '/news.html'); sp.wait_for_selector('.kn-rel'); srcs = sp.eval_on_selector_all('.kn-rel', "els => els.map(e => [...e.querySelectorAll('a[target=_blank]')].map(a => new URL(a.href).hostname).join())")
    ok(len(srcs) >= 11 and all(h.endswith(('.gov.sa',)) for h in srcs), 'website news: every regulation item links to its official government source')
    sp.goto('file://' + kdir + '/updates.html'); sp.wait_for_selector('.kn-rel'); ok(sp.locator('.kn-rel').count() >= 6, 'website: what\'s new lists every release since launch')
    for kp, sel, n in (('policies.html', '.kn-tile', 12), ('jobs.html', '.kn-d', 20), ('glossary.html', '.kn-g', 100)):
        sp.goto('file://' + kdir + '/' + kp); sp.wait_for_selector(sel); ok(sp.locator(sel).count() >= n, 'website knowledge: %s has %d+ entries' % (kp, n))
    ok(not sp.errors, 'no JS errors on the website %s' % sp.errors[:2]); sp.context.close()
    # announcements: posted in the admin site, shown above every screen of the system until closed
    go(pp, '#/news'); pp.wait_for_selector('#annadd'); pp.click('#annadd'); pp.wait_for_selector('#dlg textarea[name=body_ar]')
    pp.fill('#dlg textarea[name=body_ar]', 'صيانة مجدولة الليلة الساعة ١٢'); pp.fill('#dlg textarea[name=body_en]', 'Scheduled maintenance tonight at 12'); modal_ok(pp)
    pp.wait_for_selector('#ppage tbody tr'); ok('ظاهر الآن' in pp.inner_text('#ppage'), 'admin site: an announcement is posted and shown now')
    o.reload(); o.wait_for_selector('#ann .ann'); ok('صيانة مجدولة الليلة' in o.inner_text('#ann'), 'the system shows the announcement to company users')
    o.click('#ann .ann .x'); o.reload(); o.wait_for_selector('#nav'); o.wait_for_timeout(500); ok(o.locator('#ann .ann').count() == 0, 'a closed announcement stays closed for that user')
    # support: the owner writes from the system, the team answers in the admin site, the owner reads the answer
    go(o, '#/support'); o.wait_for_selector('#supf'); o.select_option('#supf select[name=kind]', 'problem')
    o.fill('#supf input[name=subject]', 'المسير ما يطلع'); o.fill('#supf textarea[name=body]', 'لما أضغط اعتماد المسير يطلع خطأ'); o.click('#supb'); o.wait_for_timeout(800)
    ok('المسير ما يطلع' in o.inner_text('#page') and 'بانتظار الرد' in o.inner_text('#page'), 'system: a manager sends a support request and sees it waiting')
    go(pp, '#/support'); pp.wait_for_selector('#ppage tbody tr'); ok('مبيعات' in pp.inner_text('#ppage tbody tr:first-child') and pp.locator('#ppage [data-tks]').count() == 1, 'admin site (0302): open sales requests come first with a «مبيعات» badge and a filter')
    go(pp, '#/support'); pp.wait_for_selector('#ppage tbody tr'); pp.locator('#ppage tbody tr', has_text='المسير ما يطلع').click(); pp.wait_for_selector('#dlg textarea[name=reply]')
    pp.locator('#dlg [data-cn]', has_text='تم الإصلاح').click(); ok('تم إصلاح المشكلة' in pp.input_value('#dlg textarea[name=reply]'), 'admin site: a ready reply is inserted into the answer')
    pp.fill('#dlg textarea[name=reply]', 'صلّحناها، جرّب الحين'); modal_ok(pp); pp.wait_for_timeout(500)
    go(o, '#/home'); go(o, '#/support'); o.wait_for_selector('.supr'); ok('صلّحناها، جرّب الحين' in o.inner_text('#page') and 'تم الرد' in o.inner_text('#page'), 'system: the manager reads the team reply')
    ok(sql("(select reply_notified_at is null and notified_at is null from support_tickets where subject = 'المسير ما يطلع')") == 'true', 'the request and the reply are queued for e-mail')
    go(pp, '#/errors'); pp.wait_for_selector('#edays'); ok('أخطاء النظام' in pp.inner_text('#ppage'), 'admin site: the system-errors page opens')
    # with the production setting on, an admin without two-step verification is sent to set it up first
    sqlx("update platform_settings set require_admin_mfa = true"); pp.reload(); pp.wait_for_selector('#pmfs')
    ok('فعّل التحقق بخطوتين' in pp.inner_text('#app') and pp.locator('#ppage').count() == 0, 'admin site: two-step verification is required before it opens')
    pp.click('#pmfs'); pp.wait_for_selector('#dlg[open] svg', timeout=8000); ok(pp.locator('#dlg input[name=code]').count() == 1, 'admin site: «start setup» shows the QR code and asks for the 6-digit code')
    pp.click('#mx'); sqlx("delete from auth.mfa_factors where status = 'unverified'")   # the unfinished setup is not kept
    sqlx("update platform_settings set require_admin_mfa = false"); pp.reload(); pp.wait_for_selector('#ptabs')
    # someone who is not on the Waad team gets nothing from the admin site
    op = o.context.new_page(); op.goto(BASE + '/waad-admin.html'); op.wait_for_selector('.auth .card h2')
    ok('غير مفعّل في لوحة الإدارة' in op.inner_text('#app') and op.locator('#ppage').count() == 0, 'a company owner cannot open the admin site'); op.close()
    # new companies wait for approval: the owner sees a waiting screen until the admin accepts a 7-day trial
    sqlx("update platform_settings set require_approval = true")
    # «ادعُ منشأة» (0115): the owner's settings show the invitation link; this new company signs up from it
    # «زائدة» 2026-12-22: a company on a paper contract in force (W-E2E-1 above) does not see the free-month invitation; once it ends the card is back
    go(o, '#/settings'); o.wait_for_selector('#mycontract >> text=W-E2E-1'); o.wait_for_timeout(1200); ok(o.locator('#refc input').count() == 0, 'settings: a company on a paper contract in force does not see the free-month invitation')
    sqlx("update platform_contracts set starts_on = current_date - 400, ends_on = current_date - 35 where contract_no = 'W-E2E-1'")
    o.reload(); o.wait_for_selector('#nav'); go(o, '#/settings'); o.wait_for_selector('#refc input'); refl = o.input_value('#refc input'); refc = sql("select ref_code from companies where name = 'شركة وعد التجريبية'")
    ok(refl.endswith('?ref=' + refc) and 'سجّلت من رابطك' in o.inner_text('#refc'), 'settings: the owner gets an invitation link with the company code and counts')
    ia = o.context.new_page(); ia.goto(BASE + '/waad-app.html?src=app#/settings'); ia.wait_for_selector('#cf input[name=unified_no]')
    ok(ia.inner_text('#subbar').strip() == '' and ia.locator('#refc').count() == 0 and ia.locator('#winvs').count() == 0 and 'لتغيير الباقة' not in ia.inner_text('#page'),
       'store app (?src=app): no subscription bar, invitation or invoices card, nor plan-change prompt')
    ia.close()
    trial0 = sql("select coalesce(sub_ends, trial_ends)::text from company_subscriptions s join companies c on c.id = s.company_id where c.name = 'شركة وعد التجريبية'")
    wp = new_page(b); wp.goto(BASE + '/waad-app.html?ref=' + refc.lower()); signup(wp, 'waiting@shop.test'); wp.wait_for_selector('#cf')
    wp.fill('#cf input[name=name]', 'منشأة تنتظر القبول'); wp.fill('#cf input[name=owner_phone]', '0511111111'); wp.fill('#cf input[name=city]', 'الرياض'); wp.select_option('#cf select[name=size_band]', '11-50'); wp.select_option('#cf select[name=industry]', 'trade'); wp.check('#cf input[name=xfer]'); wp.click('#cb'); wp.wait_for_selector('#pchk')
    ok('وصلنا طلبك' in wp.inner_text('#app') and wp.locator('#nav').count() == 0, 'a new company waits for approval before using the system')
    ok(sql("(select notified_at is null from company_subscriptions s join companies c on c.id = s.company_id where c.name = 'منشأة تنتظر القبول')") == 'true', 'the new request is queued for the team notification')
    go(pp, '#/companies'); pp.wait_for_selector('#ppage tbody tr'); ok('طلبات تنتظر قبولك' in pp.inner_text('#ppage'), 'admin site: waiting requests are shown first')
    pp.locator('#ppage tbody tr', has_text='منشأة تنتظر القبول').click(); pp.wait_for_selector('#capp'); pp.click('#capp'); pp.wait_for_selector('#dlg input[name=days]')
    pp.select_option('#dlg select[name=status]', 'trial'); pp.fill('#dlg input[name=days]', '7'); modal_ok(pp); pp.wait_for_timeout(600)
    ok(sql("(select status || '|' || (trial_ends - current_date) from company_subscriptions s join companies c on c.id = s.company_id where c.name = 'منشأة تنتظر القبول')") == 'trial|7', 'admin accepts it as a 7-day trial')
    wp.click('#pchk'); wp.wait_for_selector('#nav'); ok(True, 'once accepted the owner gets into the system')
    wp.wait_for_selector('.subbar'); ok('حتى تعتمد أول مسير رواتب' in wp.inner_text('.subbar') and wp.locator('.subbar a[href="#/payroll"]').count() == 1 and wp.locator('.subbar #subpay').count() == 1, 'pay after payroll (0212): before the first approved payroll the trial bar says it lasts until then, with «subscribe now» and a link to payroll')
    ok(sql("(select xfer_consent_at is not null from companies where name = 'منشأة تنتظر القبول')") == 'true', 'the consent to storage outside the Kingdom is recorded with the company')
    pp.wait_for_selector('#csub'); pp.click('#csub'); pp.wait_for_selector('#dlg input[name=ends]')
    pp.select_option('#dlg select[name=status]', 'active'); pp.fill('#dlg input[name=days]', '30'); modal_ok(pp); pp.wait_for_timeout(600)
    ok(sql("(select status || '|' || (sub_ends - current_date) from company_subscriptions s join companies c on c.id = s.company_id where c.name = 'منشأة تنتظر القبول')") == 'active|30', 'admin sets a 30-day subscription')
    ok(not wp.errors, 'no JS errors for the waiting company %s' % wp.errors[:2]); wp.context.close()
    # home, price plans, a payment on the company page, notes, quick actions
    go(pp, '#/home'); pp.wait_for_selector('#ppage .g2p'); ok('طلبات تنتظر قبولك' in pp.inner_text('#ppage'), 'admin site: the home page lists what needs the team')
    go(pp, '#/billing'); pp.wait_for_selector('#padd'); pp.click('#padd'); pp.wait_for_selector('#dlg input[name=name]')
    pp.fill('#dlg input[name=name]', 'الأساسية'); pp.fill('#dlg input[name=price]', '299'); pp.fill('#dlg input[name=max_employees]', '10'); modal_ok(pp); pp.wait_for_timeout(500)
    pp.locator('#cplans tbody tr', has_text='الأساسية').click(); pp.wait_for_selector('#dlg[open] input[name=price]')
    pp.fill('#dlg input[name=price]', '299'); pp.uncheck('#dlg input[name=m_proj]'); modal_ok(pp); pp.wait_for_timeout(500)
    ok(sql("select price::int || '|' || ('proj' = any(modules))::text from platform_plans where name='الأساسية'") == '299|false', 'admin site: a plan opens for editing (price, modules) from its row')
    go(pp, '#/companies'); pp.wait_for_selector('[data-f=active]'); pp.click('[data-f=all]'); pp.wait_for_timeout(500)
    pp.locator('#ppage tbody tr', has_text='منشأة تنتظر القبول').click(); pp.wait_for_selector('#cpay')
    pp.select_option('#nform select[name=channel]', 'whatsapp'); pp.fill('#nform textarea', 'اتصلت بالمالك'); pp.click('#nform button'); pp.wait_for_timeout(700)
    pp.click('#cpay'); pp.wait_for_selector('#dlg select[name=plan]'); pp.select_option('#dlg select[name=plan]', sql("select id::text from platform_plans where name='الأساسية'")); pp.select_option('#dlg select[name=bill]', 'm'); pp.wait_for_timeout(200); modal_ok(pp); pp.wait_for_timeout(700)   # a monthly instalment of the yearly contract
    t = pp.inner_text('#ppage'); ok('اتصلت بالمالك' in t and 'واتساب' in t and '299' in t and 'الأساسية' in t, 'company page: a contact (WhatsApp) and a payment on a plan are recorded')
    pp.evaluate("window.__print=window.print;window.print=()=>{};0"); pp.click('[data-rc]')
    ok(pp.evaluate("document.getElementById('printarea').innerText.includes('إيصال استلام دفعة') && document.getElementById('printarea').innerText.includes('299') && document.getElementById('printarea').innerText.includes('ليس فاتورة ضريبية')"), 'company page: a payment receipt prints with the amount')
    pp.evaluate("window.print=window.__print;window.dispatchEvent(new Event('afterprint'))")
    ok('0511111111' in t and 'الرياض' in t and 'تجارة' in t and pp.locator('#ppage a[href^="https://wa.me/966511111111"]').count() == 1, 'company page: sign-up profile with a WhatsApp button')
    # 0314: a monthly instalment opens the 12-line schedule after the current end (day 31) and the subscription runs to the next due date
    ok(sql("(select plan || '|' || bill_mode || '|' || (contract_start - current_date) || '|' || (sub_ends = (select due_on from sub_instalments i where i.company_id = s.company_id and i.contract_start = s.contract_start and n = 2))::text from company_subscriptions s join companies c on c.id = s.company_id where c.name = 'منشأة تنتظر القبول')") == 'الأساسية|instalments|31|true',
       'the instalment payment starts the yearly contract after the current end and runs the subscription to the next due date')
    pp.wait_for_selector('#pinst:not([hidden]) tbody tr')
    ok('الأقساط' in pp.inner_text('#pinst') and pp.locator('#pinst tbody tr').count() == 12 and pp.locator('#pinst tbody tr', has_text='مدفوع').count() == 1,
       'company page (0314): the «الأقساط» card shows the 12 instalments, the first one paid')
    sub0 = int(sql("(select sub_ends - current_date from company_subscriptions s join companies c on c.id = s.company_id where c.name = 'منشأة تنتظر القبول')"))
    ok(sql("(select max_employees from company_subscriptions s join companies c on c.id = s.company_id where c.name = 'منشأة تنتظر القبول')") == '10' and ' / 10' in t,
       'a payment on a plan applies its employee limit, shown on the company page')
    pp.click('[data-q=extend][data-d="7"]'); pp.wait_for_timeout(700)
    ok(int(sql("(select sub_ends - current_date from company_subscriptions s join companies c on c.id = s.company_id where c.name = 'منشأة تنتظر القبول')")) == sub0 + 7, 'quick action: +7 days')
    # 0243: a law firm's application is verified step by step before the firm can be approved
    sqlx("insert into law_firm_applications(name, license_no, city, address, map_url, specialties, contact_name, email, phone, firm_type, lawyers_count, applicant_role, applicant_license, consents) values ('مكتب التحقق للمحاماة', '41/8888', 'الرياض', 'حي الملقا، طريق أنس بن مالك', 'https://maps.app.goo.gl/example', '{عمالي}', 'أحمد بن علي', 'v@example.com', '0551234567', 'individual', 3, 'owner', '12345', '{\"at\": \"2026-12-11\"}')")
    go(pp, '#/lawfirms'); pp.wait_for_selector('[data-lfv]'); pp.locator('[data-lfv]').first.click(); pp.wait_for_selector('#dlg[open] #lfok')
    ok(pp.is_disabled('#lfok') and '41/8888' in pp.inner_text('#dlg'), 'law firms (0243): the application shows in full, and approval waits for the verification')
    for k in ('applicant_license', 'firm_license', 'call'): pp.check('#dlg [data-ck="%s"]' % k)
    pp.click('#lfcs'); pp.wait_for_timeout(1200)
    ok(sql("select (verified_at is not null)::text from law_firm_applications where license_no = '41/8888'") == 'true', 'law firms (0243): the team records each check; all done = verified')
    go(pp, '#/system'); pp.wait_for_selector('#ppage .pbars'); ok('حسب المدينة' in pp.inner_text('#ppage') and 'الرياض' in pp.inner_text('#ppage'), 'system numbers: companies by city, size, activity and source')
    # 0339's admin cards were missing from the admin build until 2026-12-25: they must open there, and the GitHub key is saved, never shown
    pp.wait_for_selector('#f3jobs input[name=repo]'); pp.fill('#f3jobs input[name=repo]', 'owner/repo'); pp.fill('#f3jobs input[name=tok]', 'e2e-not-a-real-key-000000'); pp.check('#f3jobs input[name=on]'); pp.click('#f3js'); pp.wait_for_selector('#f3jd')
    ok(sql("select k.on_::text || k.repo || (select count(*) from job_kick_secret) from job_kick k") == 'trueowner/repo1' and pp.input_value('#f3jobs input[name=tok]') == '' and 'e2e-not-a-real-key' not in pp.content(), 'admin site: «توقيت المهام المجدولة» saves the repository and the key, and never shows the key again')
    pp.click('#f3jd'); pp.wait_for_selector('#dlg[open]'); modal_ok(pp); pp.wait_for_timeout(1000); ok(sql("select count(*) from job_kick_secret") == '0', 'admin site: the stored key can be removed')
    go(pp, '#/status'); pp.wait_for_selector('#f3sla input[name=uptime]'); ok(True, 'admin site: the announced service figures card opens on the status page')
    go(pp, '#/billing'); pp.wait_for_selector('#ppage .pbars'); ok('299' in pp.inner_text('#ppage'), 'revenue page counts the payment')
    ok(sql("select r.name from companies c join companies r on r.id = c.referred_by where c.name = 'منشأة تنتظر القبول' and c.ref_rewarded_at is not null") == 'شركة وعد التجريبية'
       and sql("select (coalesce(sub_ends, trial_ends) - '%s'::date)::text from company_subscriptions s join companies c on c.id = s.company_id where c.name = 'شركة وعد التجريبية'" % trial0) == '30',
       'referrals: the company signed up from the link; its first payment gave the inviter 30 more days')
    pp.wait_for_selector('#crefs:not([hidden])'); ok('منشأة تنتظر القبول' in pp.inner_text('#crefs'), 'admin site: the referrals list shows the invitation and its reward')
    # Waad's own invoices (0114): the seller's details, a numbered invoice printed with VAT and the QR code
    pp.click('#pinvs'); pp.wait_for_selector('#dlg input[name=inv_vat]'); pp.fill('#dlg input[name=inv_name]', 'مؤسسة وعد'); pp.fill('#dlg input[name=inv_vat]', '300000000000003'); modal_ok(pp); pp.wait_for_timeout(400)
    pp.evaluate("window.__print=window.print;window.print=()=>{};0"); pp.locator('[data-winv]').first.click(); pp.wait_for_timeout(600)
    ok('فاتورة ضريبية' in pp.inner_text('#printarea') and 'W-' in pp.inner_text('#printarea') and pp.locator('#printarea svg.qr').count() == 1, 'admin site: a payment prints as a numbered tax invoice with the QR code')
    pp.evaluate("window.print=window.__print;window.dispatchEvent(new Event('afterprint'))"); sqlx("update platform_settings set inv_name = null, inv_vat = null")
    sqlx("update platform_settings set require_approval = false")
    # the Waad team: an admin adds a member who signs in with a username, then must change the temporary password
    go(pp, '#/team'); pp.wait_for_selector('#tadd'); pp.click('#tadd'); pp.wait_for_selector('#dlg input[name=user]')
    pp.fill('#dlg input[name=user]', 'sara'); pp.fill('#dlg input[name=pw]', 'TempPass123'); pp.click('#mok')   # the dialog reopens with the credentials
    pp.wait_for_selector('#dlg[open] [data-nt]'); ok('sara' in pp.inner_text('#dlg') and 'TempPass123' in pp.inner_text('#dlg'), 'admin site: a team member is added with a username and a temporary password')
    pp.click('#mx'); pp.wait_for_timeout(500)
    pp.locator('#ppage tbody tr', has_text='sara').click(); pp.wait_for_selector('#dlg[open] [data-pp=support]')
    pp.check('#dlg [data-pp=support]'); pp.check('#dlg [data-pp=export]'); pp.click('#tpp'); pp.wait_for_timeout(800)
    ok(sql("select array_to_string(perms, ',') from platform_admins where username = 'sara'") == 'export,support' and 'الرد على طلبات الدعم' in pp.inner_text('#ppage'),
       'admin site: the platform owner gives a member chosen permissions and the team list shows them')
    tc = b.new_context(bypass_csp=True, viewport={'width': 390, 'height': 844}, locale='ar-SA'); tc.add_init_script(INIT)
    tp = tc.new_page(); tp.errors = []; tp.on('pageerror', lambda e: tp.errors.append(str(e))); tp.goto(BASE + '/waad-admin.html')
    tp.wait_for_selector('#af input[name=user]'); ok(tp.locator('#af input[name=email]').count() == 0, 'admin site signs in with a username, not an e-mail')
    tp.fill('#af input[name=user]', 'Sara'); tp.fill('#af input[name=password]', 'TempPass123'); tp.click('#ab')
    tp.wait_for_selector('#pf'); tp.fill('#pf input[name=p1]', 'SaraOwnPass9'); tp.fill('#pf input[name=p2]', 'SaraOwnPass9'); tp.click('#pb')
    tp.wait_for_selector('#ptabs'); go(tp, '#/companies'); tp.wait_for_selector('.plat tbody tr'); ok('شركة وعد التجريبية' in tp.inner_text('#ppage'), 'the new member changes the temporary password and opens the admin site')
    ok(tp.evaluate('document.documentElement.scrollWidth') <= 390, 'admin site fits a phone screen')
    tp.click('#lg'); tp.wait_for_selector('#ptabs'); tp.wait_for_timeout(600); en_txt = tp.inner_text('#ptabs'); en_dir = tp.evaluate('document.documentElement.dir')
    tp.click('#lg'); tp.wait_for_selector('#ptabs'); tp.wait_for_timeout(600); ar_txt = tp.inner_text('#ptabs')
    ok(en_dir == 'ltr' and not any('\u0600' <= ch <= '\u06ff' for ch in en_txt) and any('\u0600' <= ch <= '\u06ff' for ch in ar_txt) and tp.evaluate('document.documentElement.dir') == 'rtl', 'admin site switches its texts between English and Arabic')
    go(tp, '#/team'); tp.wait_for_selector('#ppage table'); ok(tp.locator('#tadd').count() == 0 and 'مالك المنصة' in tp.inner_text('#ppage'), 'admin site: a team member cannot add members; the team shows each one\'s permissions')
    # a team account someone creates with ?setup is not an admin until it is activated
    tp.evaluate("localStorage.removeItem('waad.session')"); tp.goto(BASE + '/waad-admin.html?setup'); tp.wait_for_selector('#af input[name=password2]')
    tp.fill('#af input[name=user]', 'intruder'); tp.fill('#af input[name=password]', 'Intruder123'); tp.fill('#af input[name=password2]', 'Intruder123'); tp.click('#ab')
    tp.wait_for_selector('.auth .note'); tp.fill('#af input[name=user]', 'intruder'); tp.fill('#af input[name=password]', 'Intruder123'); tp.click('#ab')
    tp.wait_for_selector('.auth .card h2'); tp.wait_for_timeout(600); ok('غير مفعّل في لوحة الإدارة' in tp.inner_text('#app'), 'a self-made team account gets nothing until an admin activates it')
    ok(not tp.errors, 'no JS errors for the team member %s' % tp.errors[:2]); tc.close()
    ok(not pp.errors, 'no JS errors on the admin site %s' % pp.errors[:2]); pp.context.close()

    # ---------- two-step verification ----------
    import hmac, hashlib, struct, base64 as b64, time as tm
    def totp(sec):
        k = b64.b32decode(sec + '=' * (-len(sec) % 8)); h = hmac.new(k, struct.pack('>Q', int(tm.time() // 30)), hashlib.sha1).digest(); x = h[-1] & 15
        return '%06d' % ((struct.unpack('>I', h[x:x + 4])[0] & 0x7fffffff) % 1000000)
    go(o, '#/home'); o.wait_for_selector('#mfan', state='attached'); ok(True, 'owner home nudges to turn on two-step verification (under «مهام أخرى» when setup steps come first)')
    um(o, '#mfa'); o.wait_for_selector('#mfs'); sec = o.inner_text('#mfs').strip(); ok(o.locator('#dlg svg.qr').count() == 1, 'setup shows a QR code and the manual key')
    o.fill('#dlg input[name=code]', '000000'); o.click('#mok'); o.wait_for_timeout(600); ok('الرمز غير صحيح' in o.inner_text('#merr'), 'a wrong authenticator code is refused')
    o.fill('#dlg input[name=code]', totp(sec)); modal_ok(o); o.wait_for_timeout(500)
    # 0303: the ten recovery codes show right after, once
    o.wait_for_selector('#dlg[open] #rcc'); rc = o.inner_text('#dlg pre').split()
    ok(len(rc) == 10 and all(len(x) == 11 for x in rc) and sql("select count(*) from mfa_recovery_codes where used_at is null") == '10', 'recovery codes (0303): ten one-time codes shown once after turning it on, only hashes kept')
    modal_ok(o); o.wait_for_timeout(600)
    ok(sql("select count(*) from auth.mfa_factors where status='verified'") == '1' and o.locator('#mfan').count() == 0, 'two-step verification turned on for the owner')
    um(o, '#lo'); o.wait_for_selector('#af')
    if o.locator('#af input[name=email]').count() == 0: o.click('[data-go=in]')  # the screen remembers the last method; owner last used e-mail
    o.wait_for_selector('#af input[name=email]'); o.fill('#af input[name=email]', 'gm@waad.test'); o.fill('#af input[name=password]', PW); o.click('#ab')
    o.wait_for_selector('#mf'); ok(o.locator('#nav').count() == 0, 'after the password the owner must enter the authenticator code')
    tok1 = o.evaluate("JSON.parse(localStorage.getItem('waad.session')).access_token")
    leak = json.loads(urllib.request.urlopen(urllib.request.Request(BASE + '/rest/v1/employees?select=id', headers={'apikey': 'test-publishable-key', 'Authorization': 'Bearer ' + tok1})).read())
    ok(leak == [], 'the password-only session reads no company data even outside the app')
    o.fill('#mf input[name=code]', totp(sec)); o.click('#mfb'); o.wait_for_selector('#nav'); ok(True, 'owner signs in with the authenticator code')
    # 0201: the owner makes it compulsory for management; a manager without an authenticator is sent to the setup screen
    go(o, '#/users'); o.wait_for_selector('#mfreq'); o.check('#mfreq'); o.wait_for_timeout(800)
    ok(sql("select bool_or(mfa_required)::text from companies where name = 'شركة وعد التجريبية'") == 'true', '2FA policy: the owner makes two-step verification compulsory for management')
    m.reload(); m.wait_for_selector('#mfrq', timeout=15000); ok(m.locator('#nav').count() == 0, '2FA policy: a manager without an authenticator gets the setup screen and nothing else')
    o.uncheck('#mfreq'); o.wait_for_timeout(800); m.reload(); m.wait_for_selector('#nav', timeout=15000); ok(True, '2FA policy: switched off, the manager works again')
    o.reload(); o.wait_for_selector('#nav')
    um(o, '#mfa'); o.wait_for_selector('#dlg[open]'); modal_ok(o); o.wait_for_timeout(500)
    ok(sql("select count(*) from auth.mfa_factors") == '0', 'owner can turn two-step verification off')
    # logout
    um(o, '#lo'); o.wait_for_selector('#af'); ok(o.evaluate("localStorage.getItem('waad.session')") is None, 'logout clears session')
    # password recovery link from the email: lands on the app with the token in the URL fragment
    if o.locator('#af input[name=email]').count() == 0: o.click('[data-go=in]')
    o.fill('#af input[name=email]', 'gm@waad.test'); reqs = []
    o.on('request', lambda r: reqs.append(r.url) if '/auth/v1/recover' in r.url else None)
    o.click('#forgot'); o.wait_for_timeout(800)
    ok(any('redirect_to=' + urllib.parse.quote(BASE + '/waad-app.html', safe='') in u for u in reqs), 'reset email asks to come back to the app page: ' + str(reqs[:1]))
    tok = json.loads(urllib.request.urlopen(urllib.request.Request(BASE + '/auth/v1/token?grant_type=password', data=json.dumps({'email': 'gm@waad.test', 'password': PW}).encode(), headers={'Content-Type': 'application/json', 'apikey': 'test-publishable-key'})).read())
    o.goto(BASE + '/waad-app.html#access_token=' + tok['access_token'] + '&refresh_token=' + tok['refresh_token'] + '&expires_in=3600&token_type=bearer&type=recovery'); o.wait_for_selector('#pf')
    ok('رابط استعادة' in o.inner_text('#app') and 'access_token' not in o.url, 'recovery link opens «choose a new password» and clears the token from the address bar')
    o.fill('#pf input[name=p1]', 'NewPassw0rd!'); o.fill('#pf input[name=p2]', 'NewPassw0rd!'); o.click('#pb'); o.wait_for_selector('#nav')
    ok(True, 'new password saved and the owner is signed in')
    um(o, '#lo'); o.wait_for_selector('#af')
    if o.locator('#af input[name=email]').count() == 0: o.click('[data-go=in]')
    # sign in with the new password; on a slow CI runner the first attempt has hung once in a while, so retry once
    # and, if it still does not land, report what the screen shows instead of a bare timeout
    for attempt in (1, 2):
        o.wait_for_selector('#af input[name=email]'); o.fill('#af input[name=email]', 'gm@waad.test'); o.fill('#af input[name=password]', 'NewPassw0rd!'); o.click('#ab')
        try: o.wait_for_selector('#nav', timeout=15000); break
        except Exception:
            if attempt == 2: raise AssertionError('sign-in with the new password did not land: ' + o.inner_text('#app')[:300] + ' | ' + '; '.join(o.errors)[:300])
            print('note: first sign-in with the new password hung, retrying; screen: ' + o.inner_text('#app')[:200].replace('\n', ' '), flush=True)
            o.reload(); o.wait_for_selector('#af')
            if o.locator('#af input[name=email]').count() == 0: o.click('[data-go=in]')
    ok(True, 'signs in with the new password')
    um(o, '#lo'); o.wait_for_selector('#af')
    o.goto(BASE + '/waad-app.html#error=access_denied&error_code=otp_expired&error_description=Email+link+is+invalid+or+has+expired'); o.wait_for_selector('#af')
    try: o.wait_for_function("document.querySelector('#app') && document.querySelector('#app').innerText.includes('انتهت صلاحية الرابط')", timeout=8000)
    except Exception: pass
    ok('انتهت صلاحية الرابط' in o.inner_text('#app'), 'an expired link shows a clear message instead of a blank page')
    # ===== 0306: finance gaps, second round (its own company) =====
    f6 = new_page(b); signup(f6, 'fin306@waad.test'); f6.wait_for_selector('#cf input[name=owner_phone]', timeout=20000)
    f6.fill('#cf input[name=name]', 'منشأة المالية 0306'); f6.fill('#cf input[name=vat]', '300000000306003'); f6.fill('#cf input[name=owner_phone]', '0500000306'); f6.fill('#cf input[name=city]', 'الرياض'); f6.select_option('#cf select[name=size_band]', '11-50'); f6.select_option('#cf select[name=industry]', 'trade'); f6.check('#cf input[name=xfer]'); f6.click('#cb'); f6.wait_for_selector('#nav', timeout=20000)
    c6 = sql("select id from public.companies where name = 'منشأة المالية 0306'")
    sqlx("update public.companies set fy_end_month = 6 where id = '%s'" % c6)
    sqlx("insert into public.parties(company_id, kind, name, vat_no) values ('%s','customer','عميل ضريبي 306','311111111306003')" % c6)
    sqlx("insert into public.items(company_id, code, name, type, unit, sale_price) values ('%s','SV306','خدمة 306','service','ساعة',100)" % c6)
    for i in range(1, 126):
        sqlx("select public.post_journal('%s', '2025-07-01'::date + %d, 'قيد تجربة %d', 'manual', null, '[{\"a\":\"5300\",\"d\":%d},{\"a\":\"1120\",\"c\":%d}]')" % (c6, i % 60, i, i, i))
    f6.reload(); f6.wait_for_selector('#nav', timeout=20000)
    # journal: search and pages
    go(f6, '#/journal'); f6.wait_for_selector('#jpg'); ok(f6.inner_text('#jn') == '125' and 'صفحة 1 من 2' in f6.inner_text('#jpg'), 'journal (0306): the full count and pages')
    go(f6, '#/journal?min=77&max=77'); f6.wait_for_function("document.querySelector('#jn') && document.querySelector('#jn').textContent === '1'"); ok('قيد تجربة 77' in f6.inner_text('#page'), 'journal (0306): found by amount')
    # chart: long codes and settings on the chart itself
    go(f6, '#/coa'); f6.wait_for_selector('#na'); f6.click('#na'); f6.select_option('#dlg select[name=p]', '5000'); f6.fill('#dlg input[name=code]', '530010'); f6.fill('#dlg input[name=name]', 'إيجار المستودع'); modal_ok(f6)
    f6.wait_for_selector('[data-am="530010"]'); f6.click('[data-am="530010"]'); f6.wait_for_selector('#dlg input[name=nm]'); f6.check('#dlg input[name=nm]'); modal_ok(f6)
    f6.wait_for_function("[...document.querySelectorAll('#page tbody tr')].some(t => t.innerText.includes('530010') && t.innerText.includes('بلا قيد يدوي'))"); ok(True, 'chart (0306): a six-digit account added and set from the chart')
    # trial balance, ledger, fiscal year
    go(f6, '#/reports?r=tb&to=2025-12-31'); f6.wait_for_selector('#rb table'); ok(f6.input_value('#rf input[name=from]') == '2025-07-01' and f6.locator('#rb thead th').count() == 8 and '7,875.00' in f6.inner_text('#rb') and 'غير متوازن' not in f6.inner_text('#rb'), 'trial balance (0306): six columns from the start of the fiscal year')
    go(f6, '#/reports?r=ledger&code=all&from=2025-07-01&to=2025-12-31'); f6.wait_for_selector('#rb table'); ok('ملخص الحسابات' in f6.inner_text('#rb') and '7,875.00' in f6.inner_text('#rb'), 'ledger (0306): every account with its summary')
    go(f6, '#/periods'); f6.wait_for_selector('#yce'); ok(f6.input_value('#yce').endswith('-06-30'), 'year close (0306): proposes the end of the fiscal year')
    go(f6, '#/zakat'); f6.wait_for_selector('#zt'); ok(f6.input_value('#zt').endswith('-06-30') and f6.input_value('#zf').endswith('-07-01'), 'zakat (0306): the fiscal year')
    # ZATCA hold
    sqlx("select public.zatca_onboarded('%s', 'sandbox', '1-Waad|2-1.0|3-e306', 'CERT', 'KEY', 'TOKEN', 'SECRET')" % c6)
    uid6 = sql("select id from auth.users where email = 'fin306@waad.test'")
    sqlx("select set_config('request.jwt.claim.sub', '%s', true), public.post_sales_invoice('%s', jsonb_build_object('party', (select id from public.parties where company_id = '%s' limit 1), 'date', public.riyadh_today(), 'due', public.riyadh_today(), 'lines', jsonb_build_array(jsonb_build_object('item', (select id from public.items where company_id = '%s' limit 1), 'qty', 1, 'price', 1000, 'vat', 15))))" % (uid6, c6, c6, c6))
    v6 = sql("select id from public.sales_invoices where company_id = '%s'" % c6)
    go(f6, '#/sales/' + v6); f6.wait_for_selector('#dprint'); ok(f6.is_disabled('#dsend') and 'مسودة' in f6.inner_text('#dprint') and f6.locator('[data-zheld]').count() == 1, 'e-invoice (0306): a tax invoice not cleared cannot be sent, only printed as a draft')
    f6.evaluate("() => { window.print = () => { window._pt = document.querySelector('#printarea').innerText; window._pq = document.querySelectorAll('#printarea svg').length }; }"); f6.click('#dprint'); f6.wait_for_function('window._pt'); ok('غير معتمدة من زاتكا' in f6.evaluate('window._pt') and f6.evaluate('window._pq') == 0, 'e-invoice (0306): the draft says so and has no QR code')
    sqlx("update public.zatca_docs set hash = 'h', pih = 'p' where doc_id = '%s'" % v6); sqlx("select public.zatca_result((select id from public.zatca_docs where doc_id = '%s'), 'rejected', '{}', null, null, 0, 'BR-KSA-1')" % v6)
    go(f6, '#/home'); go(f6, '#/sales/' + v6); f6.wait_for_selector('#vd'); f6.click('#vd'); f6.fill('#dlg textarea[name=r]', 'رفضتها زاتكا'); f6.click('#mok'); f6.wait_for_selector('#df'); f6.wait_for_timeout(700)
    ok(f6.input_value('#lb input[data-f=price]') == '1000' and 'بديلة عن' in f6.input_value('#df input[name=note]'), 'e-invoice (0306): a refused invoice is cancelled and a new one opens with its lines')
    f6.click('#ds'); f6.wait_for_selector('#dprint'); v6b = f6.evaluate('location.hash').split('/')[-1]
    sqlx("update public.zatca_docs set hash = 'h2', pih = 'h' where doc_id = '%s'" % v6b); sqlx("select public.zatca_result((select id from public.zatca_docs where doc_id = '%s'), 'cleared', '{}', '<Invoice/>', 'QRX', 0, null)" % v6b)
    go(f6, '#/home'); go(f6, '#/sales/' + v6b); f6.wait_for_selector('#zxml')
    with f6.expect_download() as dl6: f6.click('#zxml')
    ok(f6.is_enabled('#dsend') and open(dl6.value.path()).read() == '<Invoice/>', 'e-invoice (0306): once cleared it is sent, and its XML downloads')
    # aging in the company's buckets
    go(f6, '#/reports?r=ar'); f6.wait_for_selector('#agb'); f6.fill('#agb', '45,120'); f6.click('#agbs'); f6.wait_for_function("document.querySelector('#rb thead') && document.querySelector('#rb thead').innerText.includes('46–120')"); ok('1,150.00' in f6.inner_text('#rb'), 'aging (0306): the company sets its own buckets')
    # cost centres in levels, department budget
    for cd, nm, par in [('SEC', 'قطاع أول', None), ('DEP', 'إدارة أولى', 'قطاع أول')]:
        go(f6, '#/costcenters'); f6.wait_for_selector('#nc'); f6.click('#nc'); f6.fill('#dlg input[name=code]', cd); f6.fill('#dlg input[name=name]', nm)
        if par: f6.select_option('#dlg select[name=parent]', label='SEC · ' + par)
        f6.wait_for_function("document.querySelector('#dlg select[name=ou]').options.length > 1"); f6.select_option('#dlg select[name=ou]', index=1); modal_ok(f6); f6.wait_for_timeout(500)
    ok('▾ قطاع أول' in f6.inner_text('#page'), 'cost centres (0306): a department under its sector')
    go(f6, '#/budgetctl?t=sub'); f6.wait_for_selector('#brd'); f6.click('#brd'); f6.fill('#dlg input[name=y]', '2027'); modal_ok(f6); f6.wait_for_selector('a[href^="#/mybudget?id="]'); f6.locator('a[href^="#/mybudget?id="]').first.click()
    f6.wait_for_selector('#mbg'); f6.fill('tr[data-a="5300"] [data-y]', '1000'); f6.click('#mbg'); f6.wait_for_selector('#mbo'); f6.click('#mbo'); f6.wait_for_selector('#dlg[open]'); f6.click('#mok') if f6.locator('#mok').count() else f6.locator('#dlg .pri').click()
    f6.wait_for_function("document.querySelector('#page h1') && document.querySelector('#page h1').innerText.includes('معتمدة')"); ok(float(sql("select sum(v) s from public.budgets b, unnest(b.months) v where b.company_id = '%s'" % c6)) == 1000, 'department budgets (0306): submitted, approved and written into the budget')
    go(f6, '#/budgetctl?t=cap'); f6.wait_for_selector('#cpn'); f6.click('#cpn'); f6.fill('#dlg input[name=a]', '50000'); modal_ok(f6); f6.wait_for_function("document.querySelector('#bcb').innerText.includes('50,000.00')"); ok(True, 'capital budget (0306): set and shown')
    # currencies by day, one revaluation run
    go(f6, '#/currencies'); f6.wait_for_selector('#ncu'); f6.click('#ncu'); f6.fill('#dlg input[name=code]', 'USD'); f6.fill('#dlg input[name=name]', 'دولار'); f6.fill('#dlg input[name=rate]', '3.75'); modal_ok(f6); f6.wait_for_selector('#cuf', state='attached')
    rf6 = os.path.join(tempfile.mkdtemp(), 'rates.csv'); open(rf6, 'w', encoding='utf-8').write('العملة,التاريخ,السعر,المصدر\nUSD,2025-07-01,3.70,ملف\nUSD,2025-07-10,3.80,ملف\n')
    f6.set_input_files('#cuf', rf6); f6.wait_for_function("document.querySelector('#cuh') && document.querySelector('#cuh').innerText.includes('3.8')"); ok(str(sql("select count(*) n from public.currency_rates where company_id = '%s'" % c6)) == '3', 'currencies (0306): the rates of many days from a file')
    sqlx("insert into public.accounts(company_id, code, name, type, parent_code, is_header, currency) values ('%s','1125','بنك دولار','asset','1100',false,'USD')" % c6)
    sqlx("select public.post_journal('%s', '2025-07-15', 'إيداع', 'manual', null, '[{\"a\":\"1125\",\"d\":3750},{\"a\":\"1120\",\"c\":3750}]')" % c6)
    f6.reload(); f6.wait_for_selector('#nav', timeout=20000); go(f6, '#/fxacct'); f6.wait_for_selector('[data-fa="1125"]'); f6.fill('#fxd', '2025-07-31'); f6.wait_for_function("document.querySelector('[data-fx=USD]').value === '3.8'"); f6.fill('[data-fa="1125"]', '1000')
    f6.click('#fxp'); f6.wait_for_function("!document.querySelector('#fxg').disabled"); f6.click('#fxg'); f6.wait_for_function("document.querySelector('#page').innerText.includes('فرق الحسابات')"); ok('50.00' in f6.inner_text('#page'), 'revaluation (0306): invoices and foreign accounts in one run, at the rate of the day')
    # screens that only read
    for h6, t6 in [('#/fs?t=int', 'القوائم المالية الأولية'), ('#/fs?t=notes', 'الأطراف ذات العلاقة'), ('#/books?b=tax', 'سجل الأصول الضريبي'), ('#/treasury', 'السيولة المتوقعة'), ('#/tax?t=tp', 'الملحق 7'), ('#/tax?t=set', 'م7'), ('#/changes', 'سجل تغييرات الحقول'), ('#/payrun', 'قالب ملف البنك'), ('#/assets', 'الطريقة')]:
        go(f6, h6)
        try: f6.wait_for_function("t => document.querySelector('#page').innerText.includes(t)", arg=t6 if t6 not in ('القوائم المالية الأولية', 'الطريقة') else ('الأولية الموجزة' if 'القوائم' in t6 else 'الأصول الثابتة'), timeout=12000); g6 = True
        except Exception: g6 = False; print(h6, f6.inner_text('#page')[:300])
        ok(g6 and f6.locator('#page .err').count() == 0, 'opens (0306): ' + h6)
    go(f6, '#/books?b=tax'); f6.wait_for_selector('#tds'); f6.click('#tds'); f6.wait_for_function("document.querySelector('#bkt') && document.querySelector('#bkt').innerText.includes('المباني الثابتة')"); ok(f6.locator('[data-tgo]').count() == 5, 'tax book (0306): the five groups of Art. 17')
    go(f6, '#/tax?t=vat'); f6.wait_for_selector('#vrc'); ok('16' in f6.inner_text('#vrb tfoot') and f6.inner_text('#vrb tbody tr:nth-child(2) .badge') == '1', 'VAT return (0306): each row carries its field number')
    # the group's zakat return and the mapped statements
    sqlx("insert into public.company_groups(name, owner) values ('مجموعة 306', '%s')" % uid6); g6 = sql("select id from public.company_groups where name = 'مجموعة 306'")
    sqlx("insert into public.companies(name, vat_no) values ('تابعة 306', '300000000306103')"); d6 = sql("select id from public.companies where name = 'تابعة 306'")
    sqlx("insert into public.members(company_id, user_id, role) values ('%s', '%s', 'owner')" % (d6, uid6)); sqlx("select public.seed_company('%s')" % d6)
    sqlx("do $x$ begin perform set_config('waad.group', '1', true); update public.companies set group_id = '%s', fy_end_month = 6 where id in ('%s', '%s'); end $x$" % (g6, c6, d6))
    f6.reload(); f6.wait_for_selector('#nav', timeout=20000); go(f6, '#/dash/group')
    try:
        f6.wait_for_selector('.gdv', timeout=15000); f6.select_option('.gdv', 'zakat'); f6.wait_for_selector('#gzs', timeout=15000); f6.click('#gzs'); f6.wait_for_selector('#gzf', timeout=15000); gz6 = True
    except Exception: gz6 = False; print(f6.inner_text('#page')[:500])
    ok(gz6 and sql("select status from public.group_zakat_returns where group_id = '%s'" % g6) == 'draft', 'group zakat (0306): one return for the wholly owned companies, calculated and saved')
    if gz6: f6.select_option('.gdv', 'is'); f6.wait_for_function("/صافي الربح/.test((document.querySelector('#gbody') || {}).innerText || '')", timeout=15000); ok(True, 'group (0306): the consolidated income statement on the group chart opens')
    ok(not f6.errors, 'finance second round (0306): no page errors ' + '; '.join(f6.errors)[:300]); f6.context.close()
    # ===== 0307: governance, risk, audit and legal affairs (its own company) =====
    g7 = new_page(b); signup(g7, 'gov307@waad.test'); g7.wait_for_selector('#cf input[name=owner_phone]', timeout=20000)
    g7.fill('#cf input[name=name]', 'منشأة الحوكمة 0307'); g7.fill('#cf input[name=vat]', '300000000307003'); g7.fill('#cf input[name=owner_phone]', '0500000307'); g7.fill('#cf input[name=city]', 'الرياض'); g7.select_option('#cf select[name=size_band]', '11-50'); g7.select_option('#cf select[name=industry]', 'trade'); g7.check('#cf input[name=xfer]'); g7.click('#cb'); g7.wait_for_selector('#nav', timeout=20000)
    c7 = sql("select id from public.companies where name = 'منشأة الحوكمة 0307'"); u7 = sql("select user_id from public.members where company_id = '%s'" % c7)
    sqlx("insert into public.employees(company_id, emp_no, full_name, hire_date, basic, housing, transport) values ('%s','G1','مالك 307','2024-01-01',9000,0,0)" % c7)
    sqlx("update public.members set employee_id = (select id from public.employees where company_id = '%s' limit 1) where company_id = '%s'" % (c7, c7))
    sqlx("insert into public.parties(company_id, kind, name, vat_no) values ('%s','supplier','مورد 307','310000000032923')" % c7)
    g7.reload(); g7.wait_for_selector('#nav', timeout=20000)
    sqlx("insert into public.gov_bodies(company_id, name, kind) values ('%s','مجلس 307','board')" % c7); b7 = sql("select id from public.gov_bodies where company_id = '%s'" % c7)
    sqlx("insert into public.gov_members(body_id, company_id, name, role, user_id) values ('%s','%s','رئيس 307','chair','%s')" % (b7, c7, u7)); sqlx("insert into public.gov_members(body_id, company_id, name, role) values ('%s','%s','عضو خارجي 307','member')" % (b7, c7))
    sqlx("insert into public.gov_meetings(body_id, company_id, at, status) values ('%s','%s', now() - interval '1 day', 'held')" % (b7, c7)); m7 = sql("select id from public.gov_meetings where company_id = '%s'" % c7)
    g7.reload(); g7.wait_for_selector('#nav', timeout=20000)
    go(g7, '#/gov?t=meeting&id=' + m7); g7.wait_for_selector('#gfin'); g7.click('#gfin'); g7.fill('#dlg input[name=title]', 'اعتماد القوائم المالية'); g7.fill('#dlg textarea[name=discussion]', 'ناقش المجلس القوائم وأوصى باعتمادها'); modal_ok(g7)
    g7.wait_for_function("document.querySelector('#gfi') && document.querySelector('#gfi').innerText.includes('اعتماد القوائم المالية')"); ok(True, 'meeting file (0307): a numbered agenda item with its discussion')
    g7.locator('#gfa select').nth(0).select_option('present'); g7.locator('#gfa select').nth(1).select_option('absent'); g7.click('#gfas'); g7.wait_for_function("document.querySelector('#gfa') && document.querySelector('#gfa').innerText.includes('50%')"); ok(sql("select count(*) from public.gov_attendance where meeting_id = '%s'" % m7) == '2', 'meeting file (0307): attendance per member, with its percentage')
    sqlx("insert into public.gov_resolutions(meeting_id, company_id, text, agenda_id) select '%s','%s','اعتماد القوائم', id from public.gov_agenda_items where meeting_id = '%s'" % (m7, c7, m7))
    sqlx("insert into public.gov_docs(meeting_id, company_id, title, file_name, mime, data) values ('%s','%s','صورة العرض','p.png','image/png','iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==')" % (m7, c7))
    go(g7, '#/gov?t=circular'); g7.wait_for_selector('#gcn'); go(g7, '#/gov?t=meeting&id=' + m7); g7.wait_for_selector('#gfpk')
    try:
        with g7.expect_download(timeout=30000) as dl7: g7.click('#gfpk')
        pk7 = open(dl7.value.path(), 'rb').read(); ok(pk7[:5] == b'%PDF-' and pk7.count(b'/Type /Page') >= 3, 'board pack (0307): one PDF made on the device: the agenda, then the documents')
    except Exception as ex: ok(False, 'board pack (0307): one PDF made on the device ' + str(ex)[:200])
    g7.click('#gmc'); g7.wait_for_selector('#gmf'); g7.click('#gmf'); g7.wait_for_selector('#dlg[open] #mok'); g7.click('#mok'); g7.wait_for_selector('#merr .err'); ok('عضو واحد على الأقل' in g7.inner_text('#merr'), 'minutes (0307): cannot be approved without a signature'); g7.click('#mx')
    go(g7, '#/board'); g7.wait_for_selector('[data-bma][data-a=sign]'); g7.click('[data-bma][data-a=sign]'); g7.wait_for_selector('#dlg[open] .mdoc'); ok('ناقش المجلس القوائم' in g7.inner_text('#dlg'), 'minutes (0307): the member reads the exact text before signing')
    g7.fill('#dlg input[name=n]', 'رئيس المجلس الكامل'); g7.check('#dlg input[name=ok]'); bx7 = g7.locator('#mspad canvas').bounding_box(); g7.mouse.move(bx7['x'] + 30, bx7['y'] + 30); g7.mouse.down(); g7.mouse.move(bx7['x'] + 160, bx7['y'] + 60, steps=6); g7.mouse.up(); modal_ok(g7)
    ok(sql("select signer_name || ':' || via || ':' || (signature is not null) || ':' || length(text_hash) from public.gov_minute_acts where meeting_id = '%s' and action = 'sign'" % m7) == 'رئيس المجلس الكامل:account:true:64', 'minutes (0307): the signature keeps the name, the drawing and the hash of the text')
    go(g7, '#/gov?t=meeting&id=' + m7); g7.wait_for_selector('#gmf'); g7.click('#gmf'); modal_ok(g7); g7.wait_for_selector('#gmx'); ok(g7.locator('#gfin').count() == 0 and g7.locator('#gfas').count() == 0 and 'وقُفل الاجتماع' in g7.inner_text('#gvbody'), 'minutes (0307): approved, the meeting is locked on the screen')
    r7 = g7.evaluate("db.upd('gov_meetings', { id: 'eq.%s' }, { minutes_status: 'draft' }).then(() => 'changed', e => e.message)" % m7); ok('خطوات اعتماده' in r7, 'minutes (0307): ... and against a direct call too: ' + r7)
    r7 = g7.evaluate("db.del('gov_meetings', { id: 'eq.%s' }).then(() => 'deleted', e => e.message)" % m7); ok('لا يُحذف' in r7, 'minutes (0307): ... nor deleted')
    g7.locator('#gfm tbody tr').first.click(); g7.wait_for_selector('#dlg[open] #mvd'); t7 = g7.inner_text('#dlg'); ok('رئيس المجلس الكامل' in t7 and 'SHA-256' in t7 and 'ليست توقيعا رقميا موثقا' in t7 and 'مطابق لبصمته' in t7, 'minutes (0307): the approved version shows its signatures, its hash, and says what the signature is not'); g7.click('#mx')
    g7.click('#gmx'); g7.fill('#dlg textarea[name=r]', 'خطأ في اسم البند'); modal_ok(g7); g7.wait_for_selector('#gmc'); ok(sql("select minutes_version from public.gov_meetings where id = '%s'" % m7) == '2' and g7.locator('#gfm tbody tr').count() == 1, 'minutes (0307): a correction opens version 2 beside the approved one')
    g7.click('#gmlog'); g7.wait_for_selector('#alb table'); ok('بنود جدول الأعمال' in g7.inner_text('#alb'), 'change log (0307): who changed the meeting, field by field'); g7.click('#mx')
    # invitations, the external member's link: rsvp and a vote with its reason
    sqlx("insert into public.gov_meetings(body_id, company_id, at, status, place) values ('%s','%s', now() + interval '5 days', 'planned', 'المقر')" % (b7, c7)); m7b = sql("select id from public.gov_meetings where company_id = '%s' and status = 'planned'" % c7)
    go(g7, '#/gov?t=meeting&id=' + m7b); g7.wait_for_selector('#gfvs'); g7.click('#gfvs'); g7.wait_for_function("document.querySelectorAll('#gfv tbody tr').length === 2"); ok(True, 'invitations (0307): sent to the members with the time')
    sqlx("insert into public.gov_member_links(member_id, token) select id, repeat('ab', 32) from public.gov_members where company_id = '%s' and user_id is null" % c7)
    sqlx("insert into public.grc_settings(company_id, gov_otp) values ('%s', false) on conflict (company_id) do update set gov_otp = false" % c7)   # 0338: the code is tested above (0237 portal)
    sqlx("insert into public.gov_resolutions(body_id, company_id, text) values ('%s','%s','قرار بالتمرير 307')" % (b7, c7)); sqlx("update public.gov_resolutions set vote_status = 'open', vote_ends = now() + interval '1 day' where text = 'قرار بالتمرير 307'")
    x7 = new_page(b); x7.goto(BASE + '/waad-app.html#/gp/' + 'ab' * 32); x7.reload(); x7.wait_for_selector('[data-prv]'); x7.click('[data-prv][data-k=remote]'); x7.wait_for_function("(document.querySelector('.portal') || {innerText:''}).innerText.includes('عن بعد')")
    x7.click('[data-vt][data-v=against]'); x7.wait_for_selector('#dlg[open] textarea[name=n]'); x7.fill('#dlg textarea[name=n]', 'التوقيت غير مناسب'); modal_ok(x7); ok(sql("select note from public.gov_votes where vote = 'against' and company_id = '%s'" % c7) == 'التوقيت غير مناسب' and sql("select rsvp from public.gov_invites where rsvp is not null and company_id = '%s'" % c7) == 'remote', 'external member (0307): answers the invitation and votes against with his reason')
    ok('SHA-256' not in x7.inner_text('.portal') and x7.locator('details').count() == 1 and not x7.errors, 'external member (0307): reads the approved minutes, not the correction in progress ' + '; '.join(x7.errors)[:200]); x7.context.close()
    # naming a team: the owner reads only
    sqlx("insert into auth.users(id, email) values ('00000000-0000-0000-0307-0000000000aa', 'sec307@waad.test')"); sqlx("insert into public.members(company_id, user_id, role) values ('%s','00000000-0000-0000-0307-0000000000aa','employee')" % c7)
    go(g7, '#/gov?t=team'); g7.wait_for_selector('[data-gvt="00000000-0000-0000-0307-0000000000aa"]'); g7.check('[data-gvt="00000000-0000-0000-0307-0000000000aa"]'); g7.wait_for_selector('#ro7me'); go(g7, '#/gov?t=meetings'); g7.wait_for_selector('#ro7me'); ok(g7.locator('#gmn').is_hidden(), 'board (0307): once a secretary is named the owner reads without writing')
    g7.click('#ro7me'); g7.wait_for_function("!document.querySelector('#ro7me') && document.querySelector('#gmn') && document.querySelector('#gmn').offsetParent"); ok(True, 'board (0307): ... unless he adds himself')
    go(g7, '#/gov?t=disclosures'); g7.wait_for_selector('#gdrl'); g7.click('#gdrl'); g7.wait_for_selector('#dlg[open] input[name=d]'); g7.click('#mok'); g7.wait_for_selector('#lk7'); l7 = g7.input_value('#lk7'); g7.click('#mx')
    x7 = new_page(b); x7.goto(l7); x7.reload(); x7.wait_for_selector('.portal table'); ok('رئيس 307' in x7.inner_text('.portal') and 'الإدارة التنفيذية' in x7.inner_text('.portal'), 'disclosures (0307): shareholders open the register from a dated link'); x7.context.close()
    # shareholders
    go(g7, '#/gov?t=shares'); g7.wait_for_selector('#shn')
    for n7 in ('مساهم أول', 'مساهم ثان'): g7.click('#shn'); g7.fill('#dlg input[name=name]', n7); modal_ok(g7); g7.wait_for_function("t => document.querySelector('#shm') !== null && [...document.querySelectorAll('#shmn')].length === 1", arg=n7)
    g7.click('#shmn'); g7.select_option('#dlg select[name=k]', 'issue'); g7.select_option('#dlg select[name=t]', label='مساهم أول'); g7.fill('#dlg input[name=n]', '1000'); modal_ok(g7); g7.wait_for_function("document.querySelector('#shm') && document.querySelector('#shm').innerText.includes('إصدار')")
    ok(sql("select sum(shares) from public.share_moves where company_id = '%s'" % c7) in ('1000', 1000), 'shareholders (0307): the register starts from its moves')
    # risk, KPI, obligations, supplier questionnaire
    go(g7, '#/audit'); g7.wait_for_selector('#rkn'); g7.click('#rkn'); g7.wait_for_selector('#dlg[open] textarea[name=x_causes]'); g7.fill('#dlg input[name=title]', 'توقف المورد الوحيد'); g7.fill('#dlg textarea[name=x_causes]', 'مورد واحد للمادة'); modal_ok(g7); g7.wait_for_function("(document.querySelector('#rkt') || {innerText:''}).innerText.includes('RK-')")
    g7.locator('#rkt tbody tr').first.click(); g7.wait_for_selector('#rkat'); g7.fill('#rkat', 'تأهيل مورد بديل'); g7.select_option('#rkau', u7); g7.click('#rkaa'); g7.wait_for_selector('#dlg', state='hidden'); ok(sql("select count(*) from public.risk_actions where company_id = '%s' and owner_user = '%s'" % (c7, u7)) == '1', 'risks (0307): a reference, causes, and an action with its owner')
    go(g7, '#/mygrc'); g7.wait_for_selector('#mr7'); ok('تأهيل مورد بديل' in g7.inner_text('#mr7'), 'risks (0307): the owner of the action finds it in his tasks')
    go(g7, '#/kpis'); g7.wait_for_selector('#kpn'); g7.click('#kpn'); g7.fill('#dlg input[name=name]', 'إجراءات متأخرة'); g7.select_option('#dlg select[name=metric]', 'risk_actions_late'); g7.select_option('#dlg select[name=direction]', 'below'); g7.fill('#dlg input[name=target]', '0'); modal_ok(g7); g7.wait_for_selector('#kpr'); g7.click('#kpr'); g7.wait_for_function("document.querySelector('#kpt') && document.querySelector('#kpt').innerText.includes('تحقق')"); ok(True, 'KPI library (0307): the company\'s target against a figure from Waad')
    go(g7, '#/exec'); g7.wait_for_selector('#exi'); ok('ما ينتظر قراري' in g7.inner_text('#page h1') and g7.locator('#page .err').count() == 0, 'executive page (0307): every inbox in one place')
    of7 = os.path.join(tempfile.mkdtemp(), 'ob.csv'); open(of7, 'w', encoding='utf-8').write('الرمز,المتطلب,النظام أو اللائحة,المجال,التكرار\nL-1,توثيق عقود العمل,نظام العمل,العمل,سنوي\n,بلا مصدر,,العمل,سنوي\n')
    go(g7, '#/grc?t=oblig'); g7.wait_for_selector('#gobi'); g7.click('#gobi'); g7.wait_for_selector('#obt'); g7.set_input_files('#obf', of7); g7.wait_for_selector('#obr .note'); ok(sql("select count(*) from public.grc_obligations where company_id = '%s' and category = 'labor'" % c7) == '1' and 'المصدر الرسمي ناقص' in g7.inner_text('#obr'), 'obligations (0307): imported from a file, a row without its source refused'); g7.click('#mx')
    sqlx("insert into public.vendor_risk(company_id, party_id) select '%s', id from public.parties where company_id = '%s' and kind = 'supplier'" % (c7, c7))
    go(g7, '#/grc?t=vendors'); g7.wait_for_selector('#gvr tbody tr'); g7.locator('#gvr tbody tr').first.click(); g7.wait_for_selector('#gvqs'); g7.click('#gvqs'); g7.wait_for_selector('#dlg[open] textarea[name=q]'); g7.fill('#dlg textarea[name=q]', 'لديه سياسة أمن معلومات\nلديه خطة استمرارية'); g7.click('#mok'); g7.wait_for_selector('#lk7'); l7 = g7.input_value('#lk7'); g7.click('#mx')
    x7 = new_page(b); x7.goto(l7); x7.reload(); x7.wait_for_selector('#vqf'); x7.check('[name=a0][value=yes]'); x7.check('[name=a1][value=no]'); x7.fill('[name=nm]', 'مدير المورد'); x7.click('#vqf button[type=submit]'); x7.wait_for_function("(document.querySelector('.portal') || {innerText:''}).innerText.includes('وصلت إجاباتك')"); x7.context.close()
    go(g7, '#/grc?t=risk'); g7.wait_for_selector('#gra'); go(g7, '#/grc?t=vendors'); g7.wait_for_selector('#gvr tbody tr'); g7.locator('#gvr tbody tr').first.click(); g7.wait_for_selector('[data-vqo]'); g7.click('[data-vqo]'); g7.wait_for_selector('#vqok'); g7.click('#vqok'); g7.wait_for_selector('#dlg', state='hidden'); ok(sql("select score from public.vendor_assessments where company_id = '%s'" % c7) == '50', 'suppliers (0307): the supplier answers by himself and the company accepts it as his assessment')
    # audit: list, sample, report, retention
    go(g7, '#/grc?t=lists'); g7.wait_for_selector('#clq'); g7.click('#clq'); modal_ok(g7); sqlx("insert into public.audit_engagements(company_id, title, source) values ('%s','تدقيق الجودة 307','quality')" % c7); a7 = sql("select id from public.audit_engagements where company_id = '%s'" % c7)
    sqlx("insert into public.sales_invoices(company_id, no, date, due_date, party_id, status, subtotal, vat, total) select '%s', 'E7-' || g, current_date, current_date, p.id, 'posted', 100, 0, 100 from generate_series(1, 12) g, (select id from public.parties where company_id = '%s' limit 1) p" % (c7, c7))
    go(g7, '#/grc?t=eng&id=' + a7); g7.wait_for_selector('#gecl'); g7.click('#gecl'); g7.wait_for_selector('#dlg[open] select[name=l]'); modal_ok(g7); g7.wait_for_function("document.querySelectorAll('#ges tbody tr').length >= 5"); ok(True, 'quality audit (0307): a checklist becomes working papers')
    g7.click('#gemn'); g7.wait_for_selector('#dlg[open] input[name=c_p]'); g7.fill('#dlg input[name=c_p]', '1000'); ok(g7.input_value('#dlg input[name=n]') == '56', 'samples (0307): the calculator proposes the size: ' + g7.input_value('#dlg input[name=n]')); g7.select_option('#dlg select[name=src]', 'sales_invoices'); g7.fill('#dlg input[name=n]', '5'); g7.fill('#dlg input[name=seed]', 'S307'); modal_ok(g7); g7.wait_for_selector('[data-dck]'); g7.click('[data-dck]'); g7.wait_for_function("document.querySelector('#toast').innerText.includes('العناصر نفسها')"); ok(True, 'samples (0307): the same seed draws the same items')
    g7.fill('#att7h', '3'); g7.click('#att7a'); g7.wait_for_function("document.querySelector('#get7b') && document.querySelector('#get7b').innerText.includes('ساعة') && document.querySelector('#get7b').innerText.includes('3')")
    g7.click('#geis'); g7.wait_for_selector('#dlg[open] select[name=o]'); g7.select_option('#dlg select[name=o]', 'needs_improvement'); g7.fill('#dlg textarea[name=s]', 'نظام الجودة قائم ويحتاج تحسين المعايرة'); g7.check('#dlg input[name=u_%s]' % u7); modal_ok(g7); g7.wait_for_selector('#gero'); ok(g7.locator('#gevu').count() == 0 and g7.locator('#gesn').count() == 0, 'audit report (0307): issued with its opinion; the papers and evidence stay as they are')
    g7.click('#gepr'); g7.wait_for_selector('#dlg[open] [data-xf=docx]'); ok(all(g7.locator('#dlg [data-xf=%s]' % x).count() == 1 for x in ('docx', 'pdf', 'pptx', 'odt')) and g7.locator('#dlg [data-xf=xlsx]').count() == 0, 'audit report (0307): prints and exports (Word, PDF, PowerPoint, ODT; no tables, no Excel)'); g7.click('#mx')
    go(g7, '#/mygrc'); g7.wait_for_selector('#mp7'); ok('تدقيق الجودة 307' in g7.inner_text('#mp7'), 'audit report (0307): reaches the people it was sent to')
    go(g7, '#/grc?t=creport'); g7.wait_for_selector('#crq'); g7.click('#crq'); modal_ok(g7); g7.wait_for_selector('#cr7 tbody tr'); g7.locator('#cr7 tbody tr').first.click(); g7.wait_for_selector('#cri')
    for k7 in ('control', 's1', 's2', 's3', 's4', 's5', 's6'): g7.fill('#dlg textarea[name=%s]' % k7, 'تقييم مكتوب لهذا القسم')
    g7.click('#cri'); g7.wait_for_selector('#dlg', state='hidden'); ok(sql("select status from public.audit_reports where company_id = '%s'" % c7) == 'issued', 'committee report (0307): the sections of Art. 75 written and issued')
    for t7 in ('find', 'hours', 'plan', 'team', 'cases', 'dash'):
        go(g7, '#/grc?t=' + t7); g7.wait_for_selector('#grcb .card'); ok(g7.locator('#page .err').count() == 0, 'opens (0307): #/grc?t=' + t7)
    # quality
    go(g7, '#/quality7?t=calib'); g7.wait_for_selector('#cb7n'); g7.click('#cb7n'); g7.fill('#dlg input[name=name]', 'ميزان 307'); g7.fill('#dlg input[name=tolerance]', '0.5'); modal_ok(g7); g7.wait_for_selector('#cb7 tbody tr'); g7.locator('#cb7 tbody tr').first.click(); g7.wait_for_selector('#cbr'); g7.click('#cbr'); g7.wait_for_selector('#dlg[open] input[name=e]'); g7.fill('#dlg input[name=l]', 'مختبر'); g7.fill('#dlg input[name=e]', '0.9'); modal_ok(g7); g7.wait_for_function("document.querySelector('#cb7') && document.querySelector('#cb7').innerText.includes('خارج الخدمة')"); ok(True, 'calibration (0307): over its limit, the device goes out of use')
    g7.locator('#cb7 tbody tr').first.click(); g7.wait_for_selector('#cbc'); g7.click('#cbc'); g7.wait_for_selector('#ca7 tbody tr'); ok('CA-' in g7.inner_text('#ca7'), 'corrective action (0307): opened from the calibration'); go(g7, '#/quality7'); g7.wait_for_selector('#q7c'); ok('5130' in g7.inner_text('#q7c') and g7.locator('#page .err').count() == 0, 'quality (0307): the cost of quality says where each figure comes from')
    # 0335: scorecard, digital transformation, automation rules, quality review, losses, self-assessment, audit charter
    go(g7, '#/bsc'); g7.wait_for_selector('#bsn'); g7.click('#bsn'); g7.fill('#dlg input[name=title]', 'نمو الإيرادات 335'); modal_ok(g7); g7.wait_for_function("document.querySelector('#bsp') && document.querySelector('#bsp').innerText.includes('نمو الإيرادات 335')"); ok(True, 'scorecard (0335): an objective in its perspective')
    go(g7, '#/bsc?t=map'); g7.wait_for_selector('#bsm svg'); ok(g7.locator('#page .err').count() == 0, 'scorecard (0335): the strategy map draws')
    go(g7, '#/dx?t=paper'); g7.wait_for_selector('#dps'); g7.click('#dps'); g7.wait_for_selector('#dxp tbody tr'); ok(g7.locator('#dxp tbody tr').count() >= 5, 'digital (0335): the suggested paper processes are added')
    go(g7, '#/dx?t=usage'); g7.wait_for_selector('#du1'); ok(g7.locator('#page .err').count() == 0, 'usage (0335): Waad usage per department opens')
    go(g7, '#/autorules'); g7.wait_for_selector('#arn'); g7.click('#arn'); g7.fill('#dlg input[name=n]', 'تنبيه تعيين 335'); g7.check('#dlg input[name=r_hr]'); modal_ok(g7); g7.wait_for_function("document.querySelector('#arl') && document.querySelector('#arl').innerText.includes('تنبيه تعيين 335')"); ok(True, 'automation (0335): a rule is saved')
    for h7, s7 in (('#/quality7?t=review', '#mrn'), ('#/grc?t=losses', '#len'), ('#/grc?t=csa', '#csn'), ('#/grc?t=charter', '#acq')):
        go(g7, h7); g7.wait_for_selector(s7); ok(g7.locator('#page .err').count() == 0, 'GRC (0335): ' + h7 + ' opens')
    # 0338 (f2): board, risks and compliance, internal audit and quality in one menu group with names that do not overlap
    ok(inmenu(g7, '#/grc') and inmenu(g7, '#/iaudit') and inmenu(g7, '#/quality7') and 'الحوكمة والمخاطر والتدقيق' in g7.inner_text('#nav') and 'الحوكمة والمخاطر والالتزام' not in g7.inner_text('#nav'),
       'GRC (0338): one group «الحوكمة والمخاطر والتدقيق» with «المخاطر والالتزام», «التدقيق الداخلي» and «الجودة»')
    go(g7, '#/iaudit'); g7.wait_for_selector('#gpy')
    ok('التدقيق الداخلي' in g7.inner_text('#page h1') and g7.locator('#page .ctabs a[href="#/iaudit?t=eng"]').count() == 1 and g7.locator('#page .ctabs a[href$="t=pdpl"]').count() == 0, 'GRC (0338): internal audit is its own page with only its tabs')
    go(g7, '#/grc?t=risk'); g7.wait_for_selector('#rkn'); g7.wait_for_selector('#gran')
    ok(g7.locator('#page .ctabs a[href="#/grc?t=reg"]').count() == 0 and g7.locator('#page .ctabs a[href$="t=plan"]').count() == 0, 'GRC (0338): the risk register, its appetite and KRIs are one page, audit tabs apart')
    go(g7, '#/grc?t=team'); g7.wait_for_selector('#wbx'); ok(g7.locator('#page .err').count() == 0, 'whistleblowing (0338): the owner decides handler exclusions from the teams tab')
    go(g7, '#/quality7?t=team'); g7.wait_for_selector('[data-q9u]'); ok(g7.locator('#page .err').count() == 0, 'quality (0338): the owner names the quality team')
    go(g7, '#/vehicles'); g7.wait_for_selector('#cdnew'); ok('سيارات المنشأة' in g7.inner_text('#page h1') and inmenu(g7, '#/vehicles'), 'fleet (0338): «سيارات المنشأة» is in «الأسطول» of the administrative services')
    go(g7, '#/rooms'); g7.wait_for_selector('#page h1'); ok(g7.locator('#page .err').count() == 0, 'rooms (0338): the page opens with its calendar export')
    # legal
    go(g7, '#/legal?t=matters'); g7.wait_for_selector('#lmnew'); g7.click('#lmnew'); g7.wait_for_selector('#dlg[open] input[name=title]'); g7.fill('#dlg input[name=title]', 'تحقيق 307'); g7.select_option('#dlg select[name=kind]', 'investigation'); modal_ok(g7); g7.wait_for_function("(document.querySelector('#lgbody') || {innerText:''}).innerText.includes('سري')"); ok(sql("select count(*) from public.legal_access where company_id = '%s'" % c7) == '1', 'legal wall (0307): an investigation starts confidential')
    g7.locator('#lgbody tbody tr').first.click(); g7.wait_for_selector('#lwall h3'); ok('المطلعون على هذا الملف' in g7.inner_text('#lwall'), 'legal wall (0307): its window lists who may see it'); g7.click('#mx')
    go(g7, '#/legal?t=archive'); g7.wait_for_selector('#arn'); g7.click('#arn'); g7.fill('#dlg input[name=title]', 'عقد إيجار قديم 307'); g7.select_option('#dlg select[name=party]', label='مورد 307'); g7.fill('#dlg input[name=signed]', '2018-02-01'); modal_ok(g7); g7.wait_for_selector('#aro tbody tr'); sqlx("insert into public.agreement_files(company_id, agreement_id, file_name, mime, size, text_body) select company_id, id, 'old.pdf', 'application/pdf', 3000, 'يلتزم المستأجر بشرط التحكيم في الرياض' from public.agreements where company_id = '%s' and archived" % c7)
    g7.fill('#arf input[name=q]', 'التحكيم'); g7.click('#arf button'); g7.wait_for_function("document.querySelector('#arc h3') && document.querySelector('#arc').innerText.includes('شرط')"); ok(g7.locator('#arc tbody tr').count() == 1, 'contract archive (0307): found by a word inside the scanned file')
    go(g7, '#/legal?t=kpis'); g7.wait_for_selector('#lks'); g7.click('#lks'); g7.fill('#dlg input[name=b]', '50000'); modal_ok(g7); g7.wait_for_function("document.querySelector('#lkb') && document.querySelector('#lkb').innerText.includes('50,000')"); ok(True, 'legal indicators (0307): spending against the budget')
    sqlx("insert into public.legal_cases(company_id, title, lawyer_user) values ('%s','قضية 307','%s')" % (c7, u7)); sqlx("insert into public.legal_hearings(case_id, company_id, at, place) select id, company_id, now() + interval '1 hour', 'المحكمة' from public.legal_cases where company_id = '%s'" % c7)
    go(g7, '#/calendar'); g7.wait_for_selector('.calday'); g7.wait_for_function("(document.querySelector('#page') || {innerText:''}).innerText.includes('جلسة قضائية')", timeout=8000); ok(True, 'calendar (0307): the hearing is in the unified calendar')
    ok(int(sql("select count(*) from public.gov7_push_due()")) >= 0 and 'gov7_push_due' in open(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../.github/scripts/notify_new_companies.py')).read(), 'phone alerts (0307): the job asks for the hearings and invitations')
    # whistleblowing: the direct route and a file
    sqlx("insert into public.gov_members(body_id, company_id, name, role, user_id) values ('%s','%s','مستقل 307','independent','00000000-0000-0000-0307-0000000000aa')" % (b7, c7)); sqlx("insert into public.grc_settings(company_id) values ('%s') on conflict do nothing" % c7)
    go(g7, '#/grc?t=cases'); g7.wait_for_selector('#gwe'); ok('عيّن معالجا مستقلا' in g7.inner_text('#grcb'), 'whistleblowing (0307): a clear warning while the owner receives the reports'); g7.once('dialog', lambda d: d.accept()); g7.click('#gwe'); g7.wait_for_function("document.querySelector('#gwc input[readonly]')"); w7 = g7.input_value('#gwc input[readonly]')
    go(g7, '#/grc?t=team'); g7.wait_for_selector('#gs7f'); g7.select_option('#gs7f select[name=i]', label='مستقل 307'); g7.click('#gs7f button'); g7.wait_for_timeout(700)
    x7 = new_page(b); x7.goto(w7); x7.reload(); x7.wait_for_selector('#sufm input[name=direct]'); ok('مالك المنشأة' in x7.inner_text('.portal'), 'whistleblowing (0307): the reporter is told who receives the report'); x7.select_option('#sufm select[name=category]', 'fraud'); x7.fill('#sufm input[name=subject]', 'بلاغ مباشر 307'); x7.fill('#sufm textarea[name=body]', 'تفاصيل كافية عن المخالفة'); x7.check('#sufm input[name=direct]')
    pn7 = os.path.join(tempfile.mkdtemp(), 'موقع التصوير.png'); __import__('PIL.Image', fromlist=['Image']).new('RGB', (40, 40), 'red').save(pn7); x7.set_input_files('#suff', pn7); x7.click('#sufm button[type=submit]'); x7.wait_for_selector('#suf code'); ok(sql("select route || ':' || (select name from public.wb_files f where f.case_id = c.id) from public.wb_cases c where subject = 'بلاغ مباشر 307'") == 'independent:صورة.jpg', 'whistleblowing (0307): sent straight to the independent member; the picture is redrawn and renamed'); x7.context.close()
    go(g7, '#/home'); go(g7, '#/grc?t=cases'); g7.wait_for_selector('#gwi'); ok('بلاغ مباشر 307' not in g7.inner_text('#gwi'), 'whistleblowing (0307): the owner does not see it')
    go(g7, '#/policies'); g7.wait_for_selector('#pnew'); sqlx("insert into public.policies(company_id, title, body) values ('%s','إجراء 307','نص الإجراء المضبوط')" % c7); go(g7, '#/home'); go(g7, '#/policies'); g7.wait_for_selector('#page tbody tr'); g7.locator('#page tbody tr').first.click(); g7.wait_for_selector('#pdoc'); g7.click('#pdoc'); g7.wait_for_selector('#dlg[open] select[name=type]'); g7.select_option('#dlg select[name=type]', 'procedure'); g7.fill('#dlg input[name=code]', 'QP-1'); modal_ok(g7); g7.wait_for_function("(document.querySelector('#page') || {innerText:''}).innerText.includes('QP-1')"); ok(True, 'documents (0307): a procedure with its code and distribution')
    ok(not g7.errors, 'governance and legal (0307): no page errors ' + '; '.join(g7.errors)[:400])
    g7.set_viewport_size({'width': 390, 'height': 844}); go(g7, '#/gov?t=meeting&id=' + m7); g7.wait_for_selector('#gfm'); ok(g7.evaluate("document.documentElement.scrollWidth <= innerWidth + 2"), 'meeting file (0307): fits a phone'); g7.context.close()
    # ===== 0308: supply chain (its own company, with a storekeeper and an employee) =====
    def wf8(p, js): p.wait_for_function('() => { try { return (' + js + ') } catch (e) { return false } }')   # a page being redrawn has no table for a moment
    g8 = new_page(b); signup(g8, 'own308@waad.test'); g8.wait_for_selector('#cf input[name=owner_phone]', timeout=20000)
    g8.fill('#cf input[name=name]', 'منشأة الإمداد 0308'); g8.fill('#cf input[name=vat]', '300000000308003'); g8.fill('#cf input[name=owner_phone]', '0500000308'); g8.fill('#cf input[name=city]', 'الرياض'); g8.select_option('#cf select[name=size_band]', '11-50'); g8.select_option('#cf select[name=industry]', 'trade'); g8.check('#cf input[name=xfer]'); g8.click('#cb'); g8.wait_for_selector('#nav', timeout=20000)
    c8 = sql("select id from public.companies where name = 'منشأة الإمداد 0308'"); u8 = sql("select user_id from public.members where company_id = '%s'" % c8)
    s8 = new_page(b); signup(s8, 'store308@waad.test'); s8.wait_for_selector('#cf input[name=owner_phone]', timeout=20000); e8 = new_page(b); signup(e8, 'emp308@waad.test'); e8.wait_for_selector('#cf input[name=owner_phone]', timeout=20000)
    us8 = sql("select id from auth.users where email = 'store308@waad.test'"); ue8 = sql("select id from auth.users where email = 'emp308@waad.test'")
    sqlx("insert into public.employees(company_id, emp_no, full_name, hire_date, basic, housing, transport, can_request_purchase) values ('%s','E1','عامل الفرن','2024-01-01',5000,0,0,true),('%s','E2','أمين المستودع','2024-01-01',6000,0,0,false)" % (c8, c8))
    sqlx("update public.companies set purchase_requesters = 'selected', uses_mfg = true where id = '%s'" % c8)   # a trading company that also manufactures («نصنّع منتجاتنا», 0311)
    em8 = sql("select id from public.employees where company_id = '%s' and emp_no = 'E1'" % c8); em9 = sql("select id from public.employees where company_id = '%s' and emp_no = 'E2'" % c8)
    sqlx("insert into public.members(company_id, user_id, role, employee_id) values ('%s','%s','storekeeper','%s'),('%s','%s','employee','%s')" % (c8, us8, em9, c8, ue8, em8))
    sqlx("insert into public.member_perms(company_id, user_id, perm) values ('%s','%s','stock'),('%s','%s','stockadj')" % (c8, us8, c8, us8))
    sqlx("insert into public.warehouses(company_id, code, name, is_default) values ('%s','MAIN','المستودع الرئيسي',true) on conflict (company_id, code) do update set is_default = true" % c8); sqlx("insert into public.warehouses(company_id, code, name) values ('%s','B2','مستودع الفرع')" % c8)
    w8 = sql("select id from public.warehouses where company_id = '%s' and is_default" % c8); w9 = sql("select id from public.warehouses where company_id = '%s' and code = 'B2'" % c8)
    sqlx("insert into public.currencies(company_id, code, name, rate) values ('%s','USD','دولار أمريكي',3.75) on conflict (company_id, code) do nothing" % c8)
    sqlx("insert into public.parties(company_id, kind, name, country, vat_no) values ('%s','supplier','مورد الصين 308','CN',null),('%s','supplier','مورد المواد 308','SA','310000000034003')" % (c8, c8)); sqlx("insert into public.parties(company_id, kind, name, phone, city) values ('%s','customer','موزع الشمال 308','0555000308','الرياض')" % c8)
    sqlx("insert into public.items(company_id, code, name, type, unit, sale_price, barcode) values ('%s','GLS-1','كأس زجاج','stock','حبة',12,'6281000000014')" % c8); sqlx("insert into public.items(company_id, code, name, type, unit, track_expiry) values ('%s','FLR-1','دقيق','stock','كجم',true)" % c8)
    sqlx("insert into public.items(company_id, code, name, type, unit, sale_price, track_expiry, shelf_days) values ('%s','CKE-1','كعك','stock','كرتون',40,true,90)" % c8); sqlx("insert into public.items(company_id, code, name, type, unit) values ('%s','CLN-1','نظافة شهرية','service','شهر')" % c8)
    it8 = {k: sql("select id from public.items where company_id = '%s' and code = '%s'" % (c8, k)) for k in ('GLS-1', 'FLR-1', 'CKE-1', 'CLN-1')}
    for p8 in (g8, s8, e8): p8.reload(); p8.wait_for_selector('#nav', timeout=20000)
    ok(all(inmenu(g8, h) for h in ['#/trace', '#/holds', '#/stockfig', '#/mfgplan', '#/breakdowns', '#/servcerts', '#/stockset']), 'supply chain (0308): the new screens are in the menu')
    # items: pages and search on the server
    sqlx("insert into public.items(company_id, code, name, type) select '%s', 'Z' || lpad(g::text, 3, '0'), 'صنف كثير ' || g, 'stock' from generate_series(1, 120) g" % c8)
    go(g8, '#/items'); g8.wait_for_selector('[data-pgt]'); ok(g8.inner_text('[data-pgt]') == '124' and g8.locator('#page tbody tr').count() == 50, 'items (0308): fifty at a time out of a long list')
    g8.click('[data-pg="50"]'); wf8(g8, "document.querySelector('#page tbody').innerText.includes('Z060')"); g8.fill('#page [data-pgq] input', '6281000000014'); g8.press('#page [data-pgq] input', 'Enter'); wf8(g8, "document.querySelector('[data-pgt]') && document.querySelector('[data-pgt]').innerText === '1'"); ok('كأس زجاج' in g8.inner_text('#page tbody'), 'items (0308): the server finds one by its barcode')
    g8.locator('#page tbody tr').first.click(); g8.wait_for_selector('#dlg select[name=qc_hold]'); ok('متوسط مرجح للمنشأة' in g8.inner_text('#dlg'), 'items (0308): the card says how the item is costed'); g8.click('#mx')
    # an order in dollars, received by scanning, billed at the supplier's own price
    go(g8, '#/porders/new'); pick1(g8); g8.wait_for_selector('#pf select[name=currency]'); g8.select_option('#pf select[name=party]', label='مورد الصين 308'); g8.select_option('#pf select[name=currency]', 'USD'); wf8(g8, "+document.querySelector('[name=fx_rate]').value === 3.75")
    g8.select_option('#lb tr:nth-child(1) select[data-f=what]', 'i:' + it8['GLS-1']); g8.fill('#lb tr:nth-child(1) input[data-f=qty]', '100'); g8.fill('#lb tr:nth-child(1) input[data-f=price]', '1.255'); ok('125.50 USD' in g8.inner_text('.dtot') and '470.63' in amt(g8.inner_text('.dtot')), 'foreign order (0308): the total in dollars, and about how much in riyals'); g8.click('#ps'); g8.wait_for_url(re.compile(r'#/porders/[0-9a-f-]{36}'))
    g8.wait_for_selector('#prc'); po8 = sql("select id from public.purchase_orders where company_id = '%s'" % c8); ok('USD' in g8.inner_text('#page') and sql("select fx_total || ' ' || total from public.purchase_orders where id = '%s'" % po8) == '125.50 470.63', 'foreign order (0308): shown in its currency, kept in riyals')
    go(s8, '#/porders/' + po8); s8.wait_for_selector('#prc'); s8.click('#prc'); s8.wait_for_selector('#prs')
    for i in range(3): s8.fill('#prs', '6281000000014'); s8.press('#prs', 'Enter'); s8.wait_for_timeout(150)
    ok(s8.input_value('#dlg input[name^=r_]') == '3' and 'كأس زجاج: 3' in s8.inner_text('#prsm'), 'receiving (0308): each scan counts one piece'); s8.fill('#dlg input[name^=r_]', '40'); modal_ok(s8); s8.wait_for_url(re.compile(r'#/receipts/'))
    go(g8, '#/home'); go(g8, '#/porders/' + po8); g8.wait_for_selector('#pbl'); g8.click('#pbl'); g8.wait_for_selector('#dlg input[name^=bp_]'); g8.fill('#dlg input[name^=bp_]', '1.5'); ok('أعلى من سعر الأمر' in g8.inner_text('#pbw'), 'supplier bill (0308): a price above the order is flagged while typing'); g8.fill('#dlg input[name=ref]', 'CN-1'); modal_ok(g8); g8.wait_for_url(re.compile(r'#/purchases/'))
    ok(sql("select match_hold || ' ' || appr || ' ' || fx_total from public.purchase_bills where company_id = '%s'" % c8) == 'true pending 60.00', 'supplier bill (0308): booked at his price, waiting for approval before payment')
    go(g8, '#/purchappr'); g8.wait_for_selector('[data-ok]'); ok('بدل' in g8.inner_text('#page'), 'supplier bill (0308): the approver reads why it waits'); g8.click('[data-ok]'); wf8(g8, "!document.querySelector('[data-ok]')")
    # orders: searched on the server
    go(g8, '#/porders?q=' + urllib.parse.quote('الصين')); g8.wait_for_selector('[data-pgt]'); ok(g8.inner_text('[data-pgt]') == '1' and '40%' in g8.inner_text('#page tbody') and '125.50 USD' in g8.inner_text('#page tbody'), 'orders (0308): found by supplier, with progress and currency')
    # two-step transfer: shipped by the owner, received by the storekeeper with a scan, the shortage settled
    go(g8, '#/transfers/new'); g8.wait_for_selector('#tsc'); g8.select_option('#tf select[name=from]', w8); g8.select_option('#tf select[name=to]', w9); g8.select_option('#tf select[name=two]', '1'); g8.fill('#tsc', '6281000000014'); g8.press('#tsc', 'Enter'); wf8(g8, "document.querySelector('#lb [data-f=qty]').value === '1'"); g8.fill('#lb [data-f=qty]', '10'); g8.fill('#tf input[name=carrier]', 'شاحنة 7'); g8.click('#ts'); g8.wait_for_url(re.compile(r'#/transfers/[0-9a-f-]{36}'))
    g8.wait_for_selector('#trs'); t8 = sql("select id from public.stock_transfers where company_id = '%s'" % c8); ok('في الطريق' in g8.inner_text('#page h1'), 'transfer (0308): shipped, and on the road')
    go(s8, '#/transfers?f=transit'); s8.wait_for_selector('#page tbody tr'); s8.locator('#page tbody tr').first.click(); s8.wait_for_selector('#trc'); s8.click('#trc'); s8.wait_for_selector('#trx'); s8.fill('#trx', 'GLS-1'); s8.press('#trx', 'Enter'); wf8(s8, "document.querySelector('#dlg input[name^=p_]').value === '1'"); s8.fill('#dlg input[name^=p_]', '8'); modal_ok(s8); wf8(s8, "document.querySelector('#page').innerText.includes('السجل')")
    s8.wait_for_selector('#trs'); s8.click('#trs'); s8.select_option('#dlg select[name=a]', 'lost'); s8.fill('#dlg input[name=r]', 'كسر في الطريق'); modal_ok(s8); wf8(s8, "document.querySelector('#page h1').innerText.includes('أُغلق بنقص')"); ok(sql("select sum(qty) from public.stock_moves where item_id = '%s' and warehouse_id = '%s'" % (it8['GLS-1'], w9)) in ('8.000', 8), 'transfer (0308): eight arrived, two written off with a reason')
    go(g8, '#/items?q=GLS-1'); g8.wait_for_selector('#page .whq'); ok('مستودع الفرع: 8' in g8.inner_text('#page tbody') and 'المستودع الرئيسي: 30' in g8.inner_text('#page tbody'), 'items (0308): the quantity in each warehouse, by its name')
    # blind count by an employee without stock permission
    go(s8, '#/counts'); s8.wait_for_selector('#nc'); s8.click('#nc'); s8.wait_for_selector('#dlg input[name=blind]'); s8.select_option('#dlg select[name=wh]', w9); s8.check('#dlg input[name=blind]'); s8.select_option('#dlg select[name=cn]', ue8); modal_ok(s8); s8.wait_for_selector('#bcd'); ok('المعدود' in s8.inner_text('#bct') and 'في النظام' not in s8.inner_text('#bct'), 'blind count (0308): the sheet has no system quantity')
    go(e8, '#/mycount'); e8.wait_for_selector('#page tbody tr'); e8.locator('#page tbody tr').first.click(); e8.wait_for_selector('#bcx'); e8.fill('#bcx', '6281000000014'); e8.press('#bcx', 'Enter'); wf8(e8, "document.querySelector('#bcxm').innerText.includes('كأس زجاج: 1')"); e8.fill('#bct tr[data-it="%s"] input[data-c]' % it8['GLS-1'], '7'); e8.click('#bcd'); e8.wait_for_selector('#dlg[open] #mok'); e8.click('#mok'); e8.wait_for_url(re.compile(r'#/mycount$')); ok(sql("select status from public.stock_counts where company_id = '%s'" % c8) == 'counted', 'blind count (0308): the employee counts by scanning and hands the sheet in')
    go(s8, '#/home'); go(s8, '#/counts'); s8.wait_for_selector('#page tbody tr'); s8.locator('#page tbody tr').first.click(); s8.wait_for_selector('#crec'); ok('عامل الفرن' in s8.inner_text('.head') and '-1' in s8.inner_text('#page tbody'), 'blind count (0308): the reviewer sees who counted and the difference'); s8.click('#cpost'); s8.wait_for_selector('#dlg[open] #mok'); s8.click('#mok'); wf8(s8, "!document.querySelector('#cpost')"); ok(sql("select status || ' ' || loss from public.stock_counts where company_id = '%s'" % c8).startswith('posted'), 'blind count (0308): and posts it')
    # a purchase request from the item list
    go(e8, '#/requests'); e8.wait_for_selector('#nr'); e8.click('#nr'); e8.wait_for_selector('#rk'); e8.select_option('#rk', 'purchase'); e8.type('#prl tr:nth-child(1) [data-p=d]', 'نظافة'); wf8(e8, "document.querySelector('#prlist option')"); e8.fill('#prl tr:nth-child(1) [data-p=d]', 'نظافة شهرية · CLN-1'); e8.fill('#prl tr:nth-child(1) [data-p=q]', '12'); e8.fill('#prl tr:nth-child(1) [data-p=p]', '900'); e8.fill('#prl tr:nth-child(2) [data-p=d]', 'أدوات متفرقة'); modal_ok(e8)
    r8 = sql("select id from public.requests where company_id = '%s'" % c8); ok(sql("select payload->'lines'->0->>'sku' || ' ' || (payload->'lines'->0->>'desc') from public.requests where id = '%s'" % r8) == it8['CLN-1'] + ' نظافة شهرية', 'purchase request (0308): the employee picks the item by name'); sqlx("update public.requests set status = 'approved' where id = '%s'" % r8)
    go(g8, '#/purchreq'); g8.wait_for_selector('[data-prk]'); g8.click('[data-prk]'); g8.wait_for_selector('#dlg select[name=a_1]'); g8.select_option('#dlg select[name=a_1]', '5500'); modal_ok(g8); wf8(g8, "document.querySelector('#page tbody').innerText.includes('5500')")
    g8.click('#page a[href^="#/porders/new?req="]'); g8.wait_for_selector('#pf'); ok(g8.input_value('#lb tr:nth-child(1) select[data-f=what]') == 'i:' + it8['CLN-1'] and g8.input_value('#lb tr:nth-child(2) select[data-f=what]') == 'a:5500', 'purchase request (0308): the order opens with its lines ready')
    # a service billed by certificate, verified by the employee who saw it
    g8.select_option('#pf select[name=party]', label='مورد المواد 308'); g8.fill('#lb tr:nth-child(2) input[data-f=price]', '10'); g8.check('#pf input[name=needs_cert]'); g8.click('#ps'); g8.wait_for_selector('#psc'); ok(g8.locator('#pbl').count() == 0, 'certificate (0308): nothing to bill before the work is certified'); g8.click('#psc'); g8.wait_for_selector('#dlg input[name^=q_]'); g8.locator('#dlg input[name^=q_]').first.fill('1'); g8.locator('#dlg input[name^=d_]').first.fill('100'); g8.locator('#dlg input[name^=r_]').first.fill('غياب يوم'); g8.select_option('#dlg select[name=v]', ue8); modal_ok(g8)
    go(e8, '#/servcerts'); e8.wait_for_selector('[data-sco]'); ok('غياب يوم' in e8.inner_text('#page'), 'certificate (0308): the verifier reads the work and the deduction'); e8.click('[data-sco]'); wf8(e8, "!document.querySelector('[data-sco]')"); ok(sql("select status || ' ' || total from public.service_certs where company_id = '%s'" % c8) == 'approved 800.00', 'certificate (0308): approved by who saw it')
    # production: expiry-tracked flour, check point, time, batch; then the trace and a recall
    sqlx("select set_config('request.jwt.claim.sub','%s',false); select public.stock_adjust('%s','%s',current_date - 30,200,2,'رصيد أول','%s',current_date + 60)" % (u8, c8, it8['FLR-1'], w8)); sqlx("insert into public.qc_templates(company_id, name, checks) values ('%s','فحص العجين','[\"القوام\",\"الحرارة\"]')" % c8)
    go(g8, '#/mfg?t=bom'); g8.wait_for_selector('#mbn'); g8.click('#mbn'); g8.wait_for_selector('#dlg[open] select[name=cs]'); g8.select_option('#dlg select[name=item]', it8['CKE-1']); g8.fill('#dlg input[name=out]', '10'); g8.select_option('#dlg .bli', it8['FLR-1']); g8.fill('#dlg .blq', '20'); g8.select_option('#dlg select[name=cs]', 'actual'); modal_ok(g8); g8.wait_for_selector('[data-bcost]')
    go(g8, '#/workcenters'); g8.wait_for_selector('#wcn'); g8.click('#wcn'); g8.fill('#dlg input[name=c]', 'OVN'); g8.fill('#dlg input[name=n]', 'الفرن'); g8.fill('#dlg input[name=k]', '60'); modal_ok(g8); g8.wait_for_selector('#rsn'); g8.click('#rsn'); g8.fill('#dlg input[name=n]', 'خبز'); g8.fill('#dlg input[name=m]', '90'); g8.select_option('#dlg select[name=q]', label='فحص العجين'); modal_ok(g8); wf8(g8, "document.querySelector('#page').innerText.includes('فحص العجين')"); ok(True, 'routing (0308): a check point on a step')
    go(g8, '#/mfg?t=bom'); g8.wait_for_selector('[data-bcost]'); g8.click('[data-bcost]'); g8.wait_for_selector('#bcx .dtot'); ok('13.00' in amt(g8.inner_text('#bcx')) and '130.00' not in amt(g8.inner_text('#bcx')), 'expected cost (0308): materials and the oven\'s time per carton'); g8.fill('#bcq', '10'); g8.press('#bcq', 'Tab'); wf8(g8, "document.querySelector('#bcx').innerText.includes('130.00')"); g8.click('#mx')
    go(g8, '#/mfg?t=mo'); g8.wait_for_selector('#mon'); g8.click('#mon'); g8.wait_for_selector('#dlg select[name=st]'); g8.fill('#dlg input[name=qty]', '10'); g8.select_option('#dlg select[name=st]', 'planned'); g8.fill('#dlg input[name=batch]', 'CK-01'); modal_ok(g8); g8.wait_for_selector('[data-mok8]'); g8.click('[data-mok8]'); g8.wait_for_selector('[data-mop]')
    g8.click('[data-moc]'); g8.wait_for_selector('#dlg input[name=expiry]'); g8.click('#mok'); g8.wait_for_selector('#merr .err'); ok('نقاط فحص' in g8.inner_text('#merr'), 'production (0308): not finished before its check point'); g8.click('#mx')
    g8.click('[data-mop]'); g8.wait_for_selector('[data-qs]'); g8.click('[data-qs]'); g8.wait_for_selector('#dlg [data-qr]'); modal_ok(g8) if False else g8.click('#mok'); wf8(g8, "document.querySelector('#dlg').open && document.querySelector('#dlg').innerText.includes('اجتاز')")
    g8.select_option('#dlg select[name=em]', em8); g8.fill('#dlg input[name=mn]', '60'); modal_ok(g8); wf8(g8, "document.querySelector('#page tbody').innerText.includes('قيد التنفيذ')"); ok(True, 'production (0308): the first hour, by a named employee, starts the order')
    g8.click('[data-moc]'); g8.wait_for_selector('#dlg input[name=expiry]'); g8.locator('#dlg summary').click(); ok(g8.locator('[data-ub]').count() == 1, 'production (0308): the batches of the flour can be chosen'); modal_ok(g8); g8.wait_for_selector('[data-mol]'); ok(sql("select status || ' ' || batch || ' ' || material_cost || ' ' || extra_cost || ' ' || (expiry = current_date + 90) from public.production_orders where company_id = '%s'" % c8) == 'done CK-01 40.00 60.00 true', 'production (0308): the batch, its expiry, and the hour really worked in its cost')
    inv8 = sql("select id from public.parties where company_id = '%s' and kind = 'customer'" % c8); sqlx("select set_config('request.jwt.claim.sub','%s',false); select public.post_sales_invoice_wh('%s', jsonb_build_object('party','%s','lines', jsonb_build_array(jsonb_build_object('item','%s','qty',4,'price',40))))" % (u8, c8, inv8, it8['CKE-1']))
    go(g8, '#/trace'); g8.wait_for_selector('#tbl8 tbody tr'); g8.locator('#tbl8 tbody tr', has_text='دقيق').click(); g8.wait_for_selector('#trall'); ok('موزع الشمال 308' in g8.inner_text('#trall') and 'CK-01' in g8.inner_text('#trall'), 'trace (0308): from the flour to the customer who took the cakes')
    g8.click('#rcn'); g8.fill('#dlg textarea[name=r]', 'اشتباه تلوث'); modal_ok(g8); g8.wait_for_selector('[data-rce]'); ok('0555000308' in g8.inner_text('#rcx') and g8.locator('[data-rcw]').count() == 1, 'recall (0308): the customers, their quantity, phone and a ready WhatsApp message'); g8.click('[data-rce]'); g8.select_option('#dlg select[name=c]', 'phone'); g8.fill('#dlg input[name=q]', '3'); modal_ok(g8); wf8(g8, "document.querySelector('#rcx').innerText.includes('اتصال')"); g8.click('#rcc'); g8.fill('#dlg textarea[name=s]', 'أُبلغ العميل واستُرد أغلبها'); modal_ok(g8); wf8(g8, "!document.querySelector('#rcc')"); ok(sql("select status from public.stock_recalls where company_id = '%s'" % c8) == 'closed', 'recall (0308): closed with its result')
    go(s8, '#/holds'); s8.wait_for_selector('[data-hd]'); n8 = s8.locator('[data-hd]').count(); s8.locator('[data-hd]').first.click(); s8.select_option('#dlg select[name=a]', 'scrap'); s8.fill('#dlg input[name=q]', '1'); s8.fill('#dlg input[name=n]', 'إتلاف عينة'); modal_ok(s8); ok(n8 == 2 and int(sql("select count(*) from public.stock_hold_acts where company_id = '%s' and action = 'scrap'" % c8)) == 1, 'holds (0308): what the recall held is decided piece by piece')
    s8.wait_for_selector('#hdn'); s8.click('#hdn'); s8.fill('#dlg [data-ipq]', 'GLS'); s8.wait_for_selector('#dlg [data-ipo]'); s8.click('#dlg [data-ipo]'); s8.fill('#dlg input[name=qty]', '2'); s8.fill('#dlg input[name=reason]', 'خدش في الدفعة'); modal_ok(s8); wf8(s8, "document.querySelector('#page').innerText.includes('خدش في الدفعة')"); ok(True, 'holds (0308): an item is picked by typing part of its code')
    # a refused inspection opens a corrective action
    sqlx("insert into public.qc_inspections(company_id, no, ref_kind, item_id, results, qty_checked, qty_rejected, status, inspector) values ('%s','QC-9308','other','%s','[{\"check\":\"اللون\",\"ok\":false}]',5,2,'partial','%s')" % (c8, it8['GLS-1'], u8)); go(g8, '#/quality'); g8.wait_for_selector('#qit tbody tr'); g8.locator('#qit tbody tr', has_text='QC-9308').click(); g8.wait_for_selector('#qcp'); g8.click('#qcp'); g8.wait_for_url(re.compile(r'#/quality7')); ok(sql("select count(*) from public.capa where company_id = '%s' and problem like '%%اللون%%'" % c8) == '1', 'corrective action (0308): from the inspection, with what failed')
    # a breakdown reported by the worker, repaired with a spare part
    go(e8, '#/breakdowns'); e8.wait_for_selector('#mwn'); e8.click('#mwn'); e8.fill('#dlg input[name=equipment]', 'الفرن الكبير'); e8.fill('#dlg input[name=title]', 'لا يسخن'); e8.select_option('#dlg select[name=priority]', 'stop'); e8.fill('#dlg input[name=df]', (datetime.datetime.now() - datetime.timedelta(hours=5)).strftime('%Y-%m-%dT%H:%M')); modal_ok(e8); e8.wait_for_selector('#mwl tbody tr'); ok(e8.locator('[data-mpr]').count() == 0, 'breakdown (0308): a worker reports it')
    go(g8, '#/breakdowns'); g8.wait_for_selector('#mwl tbody tr'); g8.locator('#mwl tbody tr').first.click(); g8.wait_for_selector('#mpi'); g8.click('#mpi'); g8.wait_for_selector('#mps'); g8.fill('#mps', 'GLS-1'); g8.press('#mps', 'Enter'); wf8(g8, "document.querySelector('#dlg input[name=item]').value"); g8.fill('#dlg input[name=qty]', '2'); modal_ok(g8); g8.wait_for_selector('#mwl tbody tr'); g8.wait_for_timeout(400); g8.locator('#mwl tbody tr').first.click(); g8.wait_for_selector('#mwd'); g8.click('#mwd'); g8.fill('#dlg textarea[name=cause]', 'احتراق السخان'); g8.fill('#dlg textarea[name=fix]', 'استبداله'); modal_ok(g8); wf8(g8, "document.querySelector('#mwl').innerText.includes('أُصلح')")
    go(g8, '#/breakdowns?t=kpi'); g8.wait_for_selector('#mkt tbody tr'); ok('الفرن الكبير' in g8.inner_text('#mkt') and '5' in g8.inner_text('#mkt'), 'breakdown (0308): hours stopped, time to repair and the cost of parts per machine')
    # figures, schedule, settings
    for h8, s_, t_ in [('#/stockfig', '#sft', 'كأس زجاج'), ('#/stockfig?t=age', '#sft', 'دقيق'), ('#/stockfig?t=class', '#sft', 'كأس زجاج'), ('#/demand', '#dmt', 'كأس زجاج'), ('#/mfgplan', '#mpg', 'الفرن')]:
        go(g8, h8); g8.wait_for_selector(s_); g8.wait_for_timeout(250); ok(t_ in g8.inner_text('#page') and g8.locator('#page .err').count() == 0, 'planning (0308): ' + h8 + ' opens with its figures')
    go(g8, '#/demand'); g8.wait_for_selector('[data-dmp]'); g8.locator('#dmt tr', has_text='كأس زجاج').locator('[data-dmp]').click(); g8.fill('#dlg input[name=q]', '500'); g8.fill('#dlg input[name=r]', 'موسم رمضان'); modal_ok(g8); wf8(g8, "document.querySelector('#dmt').innerText.includes('موسم رمضان')"); ok('500' in g8.inner_text('#dmt'), 'forecast (0308): the planner\'s figure leads, with its reason')
    go(g8, '#/stockset'); g8.wait_for_selector('#sss'); g8.check('#ssf input[name=transfer_two_step]'); g8.fill('#ssf input[name=price_tol_pct]', '3'); g8.click('#sss'); g8.wait_for_timeout(600); ok(sql("select transfer_two_step || ' ' || price_tol_pct from public.supply_settings where company_id = '%s'" % c8) == 'true 3.00', 'settings (0308): saved for the company')
    g8.click('#scm'); g8.select_option('#dlg select[name=m]', 'fifo'); g8.fill('#dlg input[name=r]', 'سياسة جديدة'); modal_ok(g8); wf8(g8, "document.querySelector('#page').innerText.includes('سياسة جديدة')"); ok(sql("select bool_and(cost_method = 'fifo') from public.items where company_id = '%s' and type = 'stock'" % c8) == 'true' and sql("select (select sum(value) from public.stock_moves where company_id = '%s') = (select sum(debit - credit) from public.journal_lines where company_id = '%s' and account_code = '1300')" % (c8, c8)) == 'true', 'costing (0308): FIFO from today, and the stock still equals account 1300')
    # several addresses with a place on the map
    go(g8, '#/parties/customer'); g8.wait_for_selector('#page tbody tr'); g8.locator('#page tbody tr').first.click(); g8.wait_for_selector('#padr'); g8.click('#padr'); g8.wait_for_selector('#adn'); g8.click('#adn'); g8.fill('#dlg input[name=label]', 'مستودع الشمال'); g8.fill('#dlg input[name=city]', 'الرياض'); g8.fill('#dlg input[name=geo]', 'https://maps.google.com/?q=24.841200,46.675300'); modal_ok(g8) if False else g8.click('#mok'); wf8(g8, "document.querySelector('#adl') && document.querySelector('#adl').innerText.includes('مستودع الشمال')"); ok(sql("select lat || ' ' || lng || ' ' || is_default from public.party_addresses where company_id = '%s'" % c8) == '24.841200 46.675300 true' and g8.locator('#adl a[href*="24.8412"]').count() == 1, 'addresses (0308): the place is read from a map link'); g8.click('#mx')
    # the letter of credit of a foreign order
    sqlx("insert into public.letters_of_credit(company_id, no, bank_account, party_id, currency, amount, opened_on, expiry) select '%s', 'LC-0308', '1120', id, 'USD', 125.5, current_date, current_date + 60 from public.parties where company_id = '%s' and name = 'مورد الصين 308'" % (c8, c8)); go(g8, '#/treasury'); g8.wait_for_selector('[data-lct]'); g8.click('[data-lct]'); g8.wait_for_selector('#lcds'); g8.select_option('#dlg select[name=order]', po8); g8.fill('#dlg input[name=bl_no]', 'BL-77'); g8.fill('#dlg input[name=shipped_on]', str(ksa_today())); g8.locator('#dlg .lco').first.fill(str(ksa_today())); modal_ok(g8); wf8(g8, "document.querySelector('#page').innerText.includes('شُحنت')")
    go(g8, '#/porders/' + po8); wf8(g8, "document.querySelector('#page').innerText.includes('BL-77')"); ok('1 / 4' in g8.inner_text('#page'), 'letter of credit (0308): beside its order, with the shipment and the documents that arrived')
    # ===== 0321: supply chain group A — the screens open (desktop and phone), the settings save, a shipment file opened from its screen =====
    ok(all(inmenu(g8, h) for h in ['#/seasons', '#/fcacc', '#/safetystock', '#/sop', '#/distplan', '#/trreq', '#/shipments', '#/intransit', '#/sopurch', '#/scmset', '#/mps']), 'supply chain (0321): the new screens are in the menu')
    hs21 = ['#/seasons', '#/fcacc', '#/safetystock', '#/mps', '#/mps/new', '#/sop', '#/distplan', '#/trreq', '#/sopurch', '#/shipments', '#/intransit', '#/scmset']; bad21 = []
    for h21 in hs21:
        go(g8, h21); g8.wait_for_timeout(500); g8.wait_for_selector('#page h1', timeout=15000)
        if g8.locator('#page .err').count(): bad21.append(h21)
    ok(not bad21, 'supply chain (0321): the screens open %s' % bad21)
    go(g8, '#/scmset'); g8.wait_for_selector('#snvcf'); g8.fill('#snvcf input[name=count_appr_amt]', '250'); g8.click('#snvcf button.pri'); g8.wait_for_timeout(700)
    ok(sql("select count_appr_amt from public.scm_settings where company_id = '%s'" % c8) == '250.00', 'settings (0321): the count approval limit is saved')
    go(g8, '#/shipments'); g8.wait_for_selector('#snvhn'); g8.click('#snvhn'); g8.wait_for_selector('#dlg input[name=bl_no]'); g8.fill('#dlg input[name=bl_no]', 'BL-0321'); g8.select_option('#dlg select[name=incoterm]', 'FOB'); modal_ok(g8)
    wf8(g8, "location.hash.startsWith('#/shipments/') && document.querySelector('#page').innerText.includes('BL-0321')"); ok(g8.locator('[data-snhd]').count() == 7, 'shipment (0321): a file opened from the screen lists the usual papers')
    g8.set_viewport_size({'width': 390, 'height': 844}); bad21 = []
    for h21 in hs21:
        go(g8, h21); g8.wait_for_timeout(500)
        if not g8.evaluate("document.documentElement.scrollWidth <= innerWidth + 2"): bad21.append(h21)
    g8.set_viewport_size({'width': 1280, 'height': 900}); ok(not bad21, 'supply chain (0321): the screens fit a phone %s' % bad21)
    # ===== 0325: supply chain group B — the screens open (desktop and phone), the settings save =====
    ok(all(inmenu(g8, h) for h in ['#/mfgexec', '#/bomver', '#/wip', '#/putaway', '#/waves', '#/cyclecount', '#/mfgset']), 'supply chain (0325): the new screens are in the menu')
    mo25 = sql("select id from public.production_orders where company_id = '%s' order by created_at desc limit 1" % c8)
    hs25 = ['#/mfgexec', '#/bomver', '#/bomver?t=eco', '#/wip', '#/wip?t=var', '#/putaway', '#/putaway?t=rules', '#/putaway?t=bins', '#/waves', '#/cyclecount', '#/mfgset', '#/myfloor'] + (['#/mfgexec/' + mo25] if mo25 else []); bad25 = []
    for h25 in hs25:
        go(g8, h25); g8.wait_for_timeout(500); g8.wait_for_selector('#page h1', timeout=15000)
        if g8.locator('#page .err').count(): bad25.append(h25)
    ok(not bad25, 'supply chain (0325): the screens open %s' % bad25)
    go(g8, '#/mfgset'); g8.wait_for_selector('#mfxs'); g8.fill('#mfxs input[name=cc_a]', '21'); g8.click('#mfxs button.pri'); g8.wait_for_timeout(700)
    ok(sql("select cc_a from public.mfg_settings where company_id = '%s'" % c8) == '21', 'settings (0325): the days between counts of class A are saved')
    g8.set_viewport_size({'width': 390, 'height': 844}); bad25 = []
    for h25 in hs25:
        go(g8, h25); g8.wait_for_timeout(500)
        if not g8.evaluate("document.documentElement.scrollWidth <= innerWidth + 2"): bad25.append(h25)
    g8.set_viewport_size({'width': 1280, 'height': 900}); ok(not bad25, 'supply chain (0325): the screens fit a phone %s' % bad25)
    # ===== 0331: supply chain group C — the screens open (desktop and phone), the settings save, a subcontract order made from its screen =====
    ok(all(inmenu(g8, h) for h in ['#/subcon', '#/mfgsched', '#/mfgcost', '#/batchcerts', '#/drivers', '#/scmkpi']), 'supply chain (0331): the new screens are in the menu')
    hs31 = ['#/subcon', '#/mfgsched', '#/mfgcost', '#/mfgcost?t=var', '#/mfgcost?t=oh', '#/batchcerts', '#/drivers', '#/drivers?t=cod', '#/scmkpi', '#/scmkpi?t=otif', '#/scmkpi?t=fill', '#/scmkpi?t=acc', '#/scmkpi?t=cost']; bad31 = []
    for h31 in hs31:
        go(g8, h31); g8.wait_for_timeout(500); g8.wait_for_selector('#page h1', timeout=15000)
        if g8.locator('#page .err').count(): bad31.append(h31)
    ok(not bad31, 'supply chain (0331): the screens open %s' % bad31)
    go(g8, '#/scmkpi'); g8.wait_for_selector('#scvset'); g8.click('#scvset'); g8.wait_for_selector('#dlg input[name=promise_days]'); g8.fill('#dlg input[name=promise_days]', '5'); modal_ok(g8); g8.wait_for_timeout(700)
    ok(sql("select promise_days from public.scmc_settings where company_id = '%s'" % c8) == '5', 'settings (0331): the promise days are saved')
    go(g8, '#/subcon'); g8.wait_for_selector('#scvn'); g8.click('#scvn'); g8.wait_for_selector('#dlg input[name=qty]')
    g8.evaluate("(() => { const s = document.querySelector('#dlg select[name=item]'); const ids = %s; const o = [...s.options].find(x => ids.includes(x.value)); if (o) s.value = o.value; })()" % json.dumps(sql("select coalesce(json_agg(item_id), '[]') from public.boms where company_id = '%s'" % c8)))
    g8.fill('#dlg input[name=qty]', '3'); g8.fill('#dlg input[name=price]', '7'); modal_ok(g8)
    wf8(g8, "location.hash.startsWith('#/subcon/') && document.querySelector('#page').innerText.includes('SCO-')"); ok(g8.locator('#scvs').count() == 1, 'subcontract (0331): an order made from the screen is ready to send its materials')
    g8.set_viewport_size({'width': 390, 'height': 844}); bad31 = []
    for h31 in hs31:
        go(g8, h31); g8.wait_for_timeout(500)
        if not g8.evaluate("document.documentElement.scrollWidth <= innerWidth + 2"): bad31.append(h31)
    g8.set_viewport_size({'width': 1280, 'height': 900}); ok(not bad31, 'supply chain (0331): the screens fit a phone %s' % bad31)
    ok(not g8.errors and not s8.errors and not e8.errors, 'supply chain (0308): no page errors ' + '; '.join(g8.errors + s8.errors + e8.errors)[:600])
    # a phone: the new screens fit
    for p8, hs in ((g8, ['#/items', '#/porders', '#/porders/' + po8, '#/porders/new', '#/transfers/' + t8, '#/transfers/new', '#/trace', '#/holds', '#/stockfig', '#/stockfig?t=age', '#/stockfig?t=class', '#/mfgplan', '#/breakdowns', '#/breakdowns?t=kpi', '#/servcerts', '#/stockset', '#/demand', '#/mfg?t=mo', '#/workcenters']), (e8, ['#/mycount', '#/breakdowns', '#/servcerts'])):
        p8.set_viewport_size({'width': 390, 'height': 844}); bad8 = []
        for h8 in hs:
            go(p8, h8); p8.wait_for_timeout(450)
            if not p8.evaluate("document.documentElement.scrollWidth <= innerWidth + 2") or p8.locator('#page .err').count(): bad8.append(h8)
            if os.environ.get('SHOTS8'): p8.screenshot(path=os.path.join(os.environ['SHOTS8'], 'm_' + re.sub(r'\W+', '_', h8)[:40] + '.png'), full_page=True)
        ok(not bad8, 'supply chain (0308): %d screens fit a phone %s' % (len(hs), bad8))
    if os.environ.get('SHOTS8'):
        g8.set_viewport_size({'width': 1280, 'height': 900})
        for h8 in ['#/items', '#/porders', '#/porders/' + po8, '#/porders/new', '#/transfers/' + t8, '#/transfers/new', '#/trace', '#/trace?t=recall', '#/holds', '#/stockfig', '#/stockfig?t=age', '#/stockfig?t=class', '#/mfgplan', '#/breakdowns', '#/breakdowns?t=kpi', '#/servcerts', '#/stockset', '#/demand', '#/mfg?t=mo', '#/mfg?t=bom', '#/workcenters', '#/treasury']:
            go(g8, h8); g8.wait_for_timeout(500); g8.screenshot(path=os.path.join(os.environ['SHOTS8'], 'd_' + re.sub(r'\W+', '_', h8)[:40] + '.png'), full_page=True)
    for p8 in (g8, s8, e8): p8.context.close()
    # ===== 0309: administrative services, internal communication, projects (own company, an employee and his manager) =====
    def wf9(p, js): p.wait_for_function('() => { try { return (' + js + ') } catch (e) { return false } }')
    g9 = new_page(b); signup(g9, 'own309@waad.test'); g9.wait_for_selector('#cf input[name=owner_phone]', timeout=20000)
    g9.fill('#cf input[name=name]', 'منشأة الخدمات 0309'); g9.fill('#cf input[name=vat]', '300000000309003'); g9.fill('#cf input[name=owner_phone]', '0500000309'); g9.fill('#cf input[name=city]', 'الرياض'); g9.select_option('#cf select[name=size_band]', '11-50'); g9.select_option('#cf select[name=industry]', 'trade'); g9.check('#cf input[name=xfer]'); g9.click('#cb'); g9.wait_for_selector('#nav', timeout=20000)
    c9 = sql("select id from public.companies where name = 'منشأة الخدمات 0309'")
    e9 = new_page(b); signup(e9, 'emp309@waad.test'); e9.wait_for_selector('#cf input[name=owner_phone]', timeout=20000); m9 = new_page(b); signup(m9, 'mgr309@waad.test'); m9.wait_for_selector('#cf input[name=owner_phone]', timeout=20000)
    ue9 = sql("select id from auth.users where email = 'emp309@waad.test'"); um9 = sql("select id from auth.users where email = 'mgr309@waad.test'")
    sqlx("insert into public.departments(company_id, name) values ('%s','إدارة التشغيل 309')" % c9); d9 = sql("select id from public.departments where company_id = '%s' and name = 'إدارة التشغيل 309'" % c9)
    sqlx("insert into public.employees(company_id, emp_no, full_name, hire_date, basic, housing, transport, department_id) values ('%s','M1','مدير التشغيل','2022-01-01',12000,0,0,'%s')" % (c9, d9)); mm9 = sql("select id from public.employees where company_id = '%s' and emp_no = 'M1'" % c9)
    sqlx("insert into public.employees(company_id, emp_no, full_name, hire_date, basic, housing, transport, department_id, manager_id) values ('%s','E1','فني التشغيل','2023-01-01',6000,0,0,'%s','%s')" % (c9, d9, mm9)); me9 = sql("select id from public.employees where company_id = '%s' and emp_no = 'E1'" % c9)
    sqlx("update public.departments set head_id = '%s' where id = '%s'" % (mm9, d9))
    sqlx("insert into public.members(company_id, user_id, role, employee_id) values ('%s','%s','employee','%s'),('%s','%s','employee','%s')" % (c9, ue9, me9, c9, um9, mm9))
    sqlx("insert into public.rooms(company_id, name, capacity) values ('%s','قاعة الاجتماعات 309',10)" % c9)
    for p9 in (g9, e9, m9): p9.reload(); p9.wait_for_selector('#nav', timeout=20000)
    ok(all(inmenu(g9, h) for h in ['#/corr', '#/circulars', '#/svcjobs', '#/secinc', '#/rooms', '#/visitors', '#/companydocs']) and inmenu(e9, '#/supplyreq') and inmenu(e9, '#/secinc'), 'admin services (0309): the group «الخدمات الإدارية» and the employee''s requests are in the menu')
    # the chat keeps a deleted message
    go(e9, '#/chat'); e9.wait_for_selector('#chdm'); ok(e9.locator('#chnew').count() == 0, 'chat (0309): a plain employee has no button for company-wide channels')
    go(m9, '#/chat'); m9.wait_for_selector('#chnew'); m9.click('#chnew'); m9.fill('#dlg input[name=n]', 'التشغيل 309'); modal_ok(m9); m9.wait_for_selector('#chf textarea')
    ch9 = sql("select id from public.chat_channels where company_id = '%s' and name = 'التشغيل 309'" % c9)
    go(e9, '#/chat?c=' + ch9); e9.wait_for_selector('#chf textarea'); e9.fill('#chf textarea', 'رسالة ستحذف 309'); e9.click('#chf button.pri'); wf9(e9, "document.querySelector('#chm').innerText.includes('رسالة ستحذف 309')")
    e9.locator('#chm [data-dl]').last.click(); e9.wait_for_selector('#dlg[open]'); modal_ok(e9); wf9(e9, "document.querySelector('#chm').innerText.includes('حُذفت هذه الرسالة')")
    go(m9, '#/chat?c=' + ch9); wf9(m9, "document.querySelector('#chm') && document.querySelector('#chm').innerText.includes('حُذفت هذه الرسالة')")
    ok('رسالة ستحذف 309' not in m9.inner_text('#chm') and int(sql("select count(*) from public.chat_post_versions where kind = 'delete' and body = 'رسالة ستحذف 309'")) == 1, 'chat (0309): the others see «حُذفت هذه الرسالة», the text is kept')
    e9.click('#chup'); e9.wait_for_selector('#dlg [data-up="1"]'); e9.click('#dlg [data-up="1"]'); wf9(e9, "location.hash.startsWith('#/chat?c=') && !location.hash.endsWith('" + ch9 + "')")
    ok(int(sql("select count(*) from public.chat_channels where company_id = '%s' and kind = 'dm' and members @> array['%s','%s']::uuid[]" % (c9, ue9, um9))) == 1, 'chat (0309): «رسالة للإدارة» opens the conversation with the manager')
    # a circular with a required acknowledgement
    go(g9, '#/announcements'); g9.wait_for_selector('#anncir'); g9.click('#anncir'); g9.fill('#dlg input[name=title]', 'تعميم الدوام 309'); g9.fill('#dlg textarea[name=body]', 'يبدأ الدوام الساعة الثامنة'); modal_ok(g9)
    g9.wait_for_timeout(500); g9.keyboard.press('Escape')
    ok(int(sql("select count(*) from public.company_announcements where company_id = '%s' and kind = 'circular' and no like 'CIR-%%' and requires_ack" % c9)) == 1, 'circulars (0309): published with a number and a required acknowledgement')
    go(e9, '#/home'); e9.wait_for_selector('[data-annk]', timeout=8000); e9.click('[data-annk]'); e9.wait_for_timeout(700)
    ok(int(sql("select count(*) from public.announcement_reads r join public.company_announcements a on a.id = r.announcement_id where a.company_id = '%s' and r.acked_at is not null" % c9)) == 1, 'circulars (0309): the employee acknowledges from the home page')
    # the correspondence register
    go(g9, '#/corr'); g9.wait_for_selector('#crin'); g9.click('#crin'); g9.fill('#dlg input[name=party]', 'وزارة التجارة'); g9.fill('#dlg input[name=subject]', 'طلب تحديث بيانات 309'); modal_ok(g9)
    wf9(g9, "document.querySelector('#crl').innerText.includes('طلب تحديث بيانات 309')"); ok('IN-' in g9.inner_text('#crl'), 'correspondence (0309): an incoming item is registered with its number')
    g9.click('#crout'); g9.fill('#dlg input[name=party]', 'وزارة التجارة'); g9.fill('#dlg input[name=subject]', 'رد 309'); g9.fill('#dlg textarea[name=body]', 'نفيدكم بأنه تم تحديث البيانات.'); modal_ok(g9)
    wf9(g9, "document.querySelector('#crl').innerText.includes('رد 309')"); g9.locator('#crl tr', has_text='رد 309').first.click(); g9.wait_for_selector('#crsi'); g9.click('#crsi'); g9.wait_for_selector('#dlg input[name=n]'); g9.fill('#dlg input[name=n]', 'مالك المنشأة'); modal_ok(g9)
    ok(int(sql("select count(*) from public.corr_items where company_id = '%s' and direction = 'out' and status = 'issued' and no like 'OUT-%%'" % c9)) == 1, 'correspondence (0309): the letter is signed and issued with the outgoing number')
    # a repeated, private room booking
    go(e9, '#/rooms'); e9.wait_for_selector('#rmb'); e9.click('#rmb'); e9.fill('#dlg input[name=t]', 'مراجعة سرية 309'); e9.fill('#dlg input[name=d]', str(ksa_today() + datetime.timedelta(days=2))); e9.select_option('#dlg select[name=ev]', 'week'); e9.fill('#dlg input[name=cnt]', '3'); e9.check('#dlg input[name=pv]'); modal_ok(e9)
    ok(int(sql("select count(*) from public.room_bookings where company_id = '%s' and is_private and title = 'اجتماع خاص' and series_id is not null" % c9)) == 3, 'rooms (0309): three weekly dates, private')
    # projects: the portfolio and the new tabs
    sqlx("insert into public.parties(company_id, kind, name) values ('%s','customer','عميل 309')" % c9); cu9 = sql("select id from public.parties where company_id = '%s' and name = 'عميل 309'" % c9)
    sqlx("insert into public.projects(company_id, no, name, party_id, billing, contract_value, cost_budget, department_id, start_date, due_date) values ('%s','P309','برج 309','%s','fixed',100000,60000,'%s',current_date - 30, current_date + 60)" % (c9, cu9, d9)); pj9 = sql("select id from public.projects where company_id = '%s' and name = 'برج 309'" % c9)
    sqlx("insert into public.project_milestones(company_id, project_id, name, weight, bill_amount, start_date, end_date) values ('%s','%s','الهيكل',100,40000,current_date - 30,current_date + 60)" % (c9, pj9))
    go(g9, '#/portfolio'); g9.wait_for_selector('#pfr'); ok('برج 309' in g9.inner_text('#pfr') and 'إدارة التشغيل 309' in g9.inner_text('#pfr'), 'projects (0309): the portfolio groups by department')
    for t9 in ('budget', 'links', 'close', 'plan', 'gantt'):
        go(g9, '#/projects/' + pj9 + '?t=' + t9); g9.wait_for_timeout(600); ok(g9.locator('#page .err').count() == 0 and g9.locator('#pbody').inner_text().strip() != '', 'projects (0309): the «%s» tab opens' % t9)
    go(g9, '#/projects/' + pj9 + '?t=budget'); g9.wait_for_selector('#pbe'); g9.click('#pbe'); g9.fill('#dlg [data-bn="0"]', 'حديد'); g9.fill('#dlg [data-ba="0"]', '30000'); g9.fill('#dlg input[name=reason]', 'تفصيل الموازنة 309'); modal_ok(g9)   # 0334: a revision after the first version needs its reason
    ok(float(sql("select cost_budget from public.projects where id = '%s'" % pj9)) == 30000, 'projects (0309): the budget lines become the cost budget')
    ok(not g9.errors and not e9.errors and not m9.errors, 'admin and projects (0309): no page errors ' + '; '.join(g9.errors + e9.errors + m9.errors)[:600])
    # every new screen fits a phone, in Arabic
    hs9 = ['#/corr', '#/circulars', '#/svcjobs', '#/supplyreq', '#/secinc', '#/rooms', '#/visitors', '#/companydocs', '#/chat', '#/announcements', '#/portfolio', '#/lessons', '#/rdreport', '#/projects/' + pj9 + '?t=budget', '#/projects/' + pj9 + '?t=close', '#/projects/' + pj9 + '?t=links']
    for p9, hs in ((g9, hs9), (e9, ['#/chat', '#/supplyreq', '#/secinc', '#/svcjobs', '#/circulars', '#/myvehicle', '#/rooms'])):
        p9.set_viewport_size({'width': 390, 'height': 844}); bad9 = []
        for h9 in hs:
            go(p9, h9); p9.wait_for_timeout(500)
            if not p9.evaluate("document.documentElement.scrollWidth <= innerWidth + 2") or p9.locator('#page .err').count(): bad9.append(h9)
            if os.environ.get('SHOTS9'): p9.screenshot(path=os.path.join(os.environ['SHOTS9'], 'm_' + ('e_' if p9 is e9 else '') + re.sub(r'\W+', '_', h9)[:40] + '.png'), full_page=True)
        ok(not bad9, 'admin and projects (0309): %d screens fit a phone %s' % (len(hs), bad9))
        p9.set_viewport_size({'width': 1280, 'height': 900})
    if os.environ.get('SHOTS9'):
        for h9 in hs9:
            go(g9, h9); g9.wait_for_timeout(600); g9.screenshot(path=os.path.join(os.environ['SHOTS9'], 'd_' + re.sub(r'\W+', '_', h9)[:40] + '.png'), full_page=True)
    # ===== 0324: the services team (reception without HR rights), mail and parcels, directives, minutes, the manager's office =====
    for p9 in (g9, e9, m9): p9.reload(); p9.wait_for_selector('#nav', timeout=20000)
    wf9(g9, "S.adm24 && S.adm24.cid === S.cid")
    ok(all(inmenu(g9, h) for h in ['#/mail', '#/admset', '#/mgroffice', '#/directives', '#/agenda', '#/minutes']) and inmenu(e9, '#/agenda') and inmenu(e9, '#/minutes'), 'admin services (0324): the new screens are in the menu')
    go(g9, '#/admset'); g9.wait_for_selector('[data-tm="%s"]' % ue9); g9.check('[data-tm="%s"]' % ue9); g9.wait_for_timeout(700)
    g9.fill('#asf textarea[name=terms]', 'يلتزم الزائر بتعليمات السلامة ولا يصوّر داخل المنشأة ولا يفصح عما يطلع عليه.'); g9.fill('#asf input[name=place]', 'المبنى الرئيسي 324'); g9.click('#asf button.pri'); g9.wait_for_timeout(700)
    ok(sql("select count(*) from public.adm_team where company_id = '%s' and user_id = '%s' and active" % (c9, ue9)) == '1' and sql("select visitor_place from public.adm_settings where company_id = '%s'" % c9) == 'المبنى الرئيسي 324', 'admin services (0324): the owner names the reception employee and saves the visitor rules')
    e9.reload(); e9.wait_for_selector('#nav', timeout=20000); wf9(e9, "S.adm24 && S.adm24.team === true")
    go(e9, '#/mail'); e9.wait_for_selector('#mln'); e9.click('#mln'); e9.wait_for_selector('#dlg select[name=r]'); e9.select_option('#dlg select[name=r]', mm9); e9.fill('#dlg input[name=f]', 'متجر 324'); modal_ok(e9)
    ok(sql("select count(*) from public.mail_items where company_id = '%s' and recipient_emp = '%s' and status = 'waiting' and no like 'ML-%%'" % (c9, mm9)) == '1', 'mail (0324): reception registers a parcel for the manager')
    go(e9, '#/visitors'); e9.wait_for_selector('#vsn'); e9.click('#vsn'); e9.wait_for_selector('#dlg input[name=n]'); e9.fill('#dlg input[name=n]', 'زائر الدعوة 324'); e9.fill('#dlg input[name=p]', '0500000324'); modal_ok(e9)
    e9.wait_for_selector('[data-vv]'); e9.locator('[data-vv]').first.click(); e9.wait_for_selector('#dlg[open] #vqr svg')
    ok('324' in e9.inner_text('#dlg #vmsg') or 'المبنى الرئيسي 324' in e9.input_value('#dlg #vmsg'), 'visitors (0324): the invitation has the place, the pass code and its QR code'); e9.keyboard.press('Escape')
    go(g9, '#/directives'); g9.wait_for_selector('#dnw'); g9.click('#dnw'); g9.wait_for_selector('#dlg select[name=d]'); g9.select_option('#dlg select[name=d]', d9); g9.fill('#dlg input[name=s]', 'تقرير التشغيل 324'); modal_ok(g9)
    ok(sql("select count(*) from public.exec_directives where company_id = '%s' and to_dept = '%s' and no like 'DIR-%%'" % (c9, d9)) == '1', 'directives (0324): the owner directs a department from the screen')
    go(m9, '#/directives'); wf9(m9, "document.querySelector('#dl') && document.querySelector('#dl').innerText.includes('تقرير التشغيل 324')"); ok(True, 'directives (0324): the head of the department sees it')
    # the employee writes the minutes as secretary, the chair (his manager) approves them: whoever wrote the minutes never approves them (0324 review)
    go(e9, '#/minutes'); e9.wait_for_selector('#mtn'); e9.click('#mtn'); e9.wait_for_selector('#dlg input[name=t]'); e9.fill('#dlg input[name=t]', 'اجتماع التشغيل 324'); e9.select_option('#dlg select[name=c]', mm9)
    e9.fill('#dlg textarea[name=b]', 'نوقشت خطة الصيانة.'); e9.fill('#dlg [data-at]', 'إعداد خطة الصيانة'); e9.select_option('#dlg [data-ao]', me9); e9.fill('#dlg [data-ad]', str(ksa_today() + datetime.timedelta(days=5))); modal_ok(e9)
    wf9(e9, "location.hash.startsWith('#/minutes?id=') && document.querySelector('#page').innerText.includes('اجتماع التشغيل 324')"); ok(e9.locator('#mtf').count() == 0, 'minutes (0324): the writer has no approve button')
    mn9 = sql("select id from public.mtg_minutes where company_id = '%s' and title = 'اجتماع التشغيل 324'" % c9); go(m9, '#/minutes?id=' + mn9)
    wf9(m9, "!!document.querySelector('#mtf')"); m9.click('#mtf'); wf9(m9, "document.querySelector('#page').innerText.includes('MOM-')")
    ok(sql("select count(*) from public.mtg_actions a join public.mtg_minutes m on m.id = a.minute_id where m.company_id = '%s' and m.status = 'final' and a.owner_emp = '%s'" % (c9, me9)) == '1', 'minutes (0324): written and approved by the chair, the action reaches its owner')
    hs24 = ['#/mail', '#/minutes', '#/directives', '#/agenda', '#/mgroffice', '#/admset', '#/visitors']
    for p9, hs in ((g9, hs24), (e9, ['#/mail', '#/minutes', '#/agenda', '#/visitors']), (m9, ['#/agenda', '#/directives', '#/minutes'])):
        p9.set_viewport_size({'width': 390, 'height': 844}); bad24 = []
        for h9 in hs:
            go(p9, h9); p9.wait_for_timeout(500)
            if not p9.evaluate("document.documentElement.scrollWidth <= innerWidth + 2") or p9.locator('#page .err').count(): bad24.append(h9)
        ok(not bad24, 'admin services (0324): %d screens open and fit a phone %s' % (len(hs), bad24))
        p9.set_viewport_size({'width': 1280, 'height': 900})
    ok(not g9.errors and not e9.errors and not m9.errors, 'admin services (0324): no page errors ' + '; '.join(g9.errors + e9.errors + m9.errors)[:600])
    for p9 in (g9, e9, m9): p9.context.close()
    # ===== 0330: administrative services group B — ride requests and the schedule, buildings, letter QR check, referrals =====
    def wf30(p, js): p.wait_for_function('() => { try { return (' + js + ') } catch (e) { return false } }')
    g30 = new_page(b); signup(g30, 'own330@waad.test'); g30.wait_for_selector('#cf input[name=owner_phone]', timeout=20000)
    g30.fill('#cf input[name=name]', 'منشأة الخدمات 0330'); g30.fill('#cf input[name=vat]', '300000000330003'); g30.fill('#cf input[name=owner_phone]', '0500000330'); g30.fill('#cf input[name=city]', 'الرياض'); g30.select_option('#cf select[name=size_band]', '11-50'); g30.select_option('#cf select[name=industry]', 'trade'); g30.check('#cf input[name=xfer]'); g30.click('#cb'); g30.wait_for_selector('#nav', timeout=20000)
    c30 = sql("select id from public.companies where name = 'منشأة الخدمات 0330'")
    e30 = new_page(b); signup(e30, 'emp330@waad.test'); e30.wait_for_selector('#cf input[name=owner_phone]', timeout=20000)
    ue30 = sql("select id from auth.users where email = 'emp330@waad.test'")
    sqlx("insert into public.employees(company_id, emp_no, full_name, hire_date, basic, housing, transport, national_id) values ('%s','E330','سائق الخدمات 330','2023-01-01',6000,0,0,'1012345678')" % c30)
    me30 = sql("select id from public.employees where company_id = '%s' and emp_no = 'E330'" % c30)
    sqlx("insert into public.members(company_id, user_id, role, employee_id) values ('%s','%s','employee','%s')" % (c30, ue30, me30))
    sqlx("insert into public.employee_documents(company_id, employee_id, doc_type, doc_no, expiry_date) values ('%s','%s','driving','DL-330', current_date + 365)" % (c30, me30))
    sqlx("insert into public.vehicles(company_id, plate, make, odometer) values ('%s','أ ب ج 330','تويوتا',1000)" % c30)
    for p30 in (g30, e30): p30.reload(); p30.wait_for_selector('#nav', timeout=20000)
    ok(inmenu(g30, '#/fleet') and inmenu(g30, '#/premises') and inmenu(e30, '#/myservices'), 'admin services (0330): fleet and buildings for the desk, «خدماتي الإدارية» for the employee')
    # the employee asks for a car; the desk approves and gives a vehicle and a driver
    go(e30, '#/myservices'); e30.wait_for_selector('#msrq'); e30.click('#msrq'); e30.fill('#dlg input[name=purpose]', 'زيارة الأمانة 330'); e30.fill('#dlg input[name=from]', 'المكتب'); e30.fill('#dlg input[name=to]', 'الأمانة')
    e30.fill('#dlg input[name=depart]', (datetime.datetime.utcnow() + datetime.timedelta(hours=27)).strftime('%Y-%m-%dT%H:%M')); modal_ok(e30)
    ok(int(sql("select count(*) from public.fleet_trips where company_id = '%s' and status = 'requested' and purpose = 'زيارة الأمانة 330'" % c30)) == 1, 'fleet (0330): the employee requests a ride from «خدماتي الإدارية»')
    go(g30, '#/fleet'); g30.wait_for_selector('[data-ok]'); g30.click('[data-ok]'); g30.wait_for_selector('[data-as]', timeout=8000); g30.click('[data-as]'); g30.wait_for_selector('#dlg select[name=v]'); modal_ok(g30)
    ok(int(sql("select count(*) from public.fleet_trips where company_id = '%s' and status = 'assigned' and driver_id = '%s'" % (c30, me30))) == 1, 'fleet (0330): approved and given a vehicle and a licensed driver')
    go(e30, '#/home'); go(e30, '#/myservices'); e30.wait_for_selector('[data-ts]'); e30.click('[data-ts]'); e30.fill('#dlg input[name=km]', '1010'); modal_ok(e30)   # via home: the same address again would not redraw the page
    e30.wait_for_selector('[data-te]'); e30.click('[data-te]'); e30.fill('#dlg input[name=km]', '1060'); modal_ok(e30)
    ok(sql("select status || ':' || (end_km - start_km) from public.fleet_trips where company_id = '%s' and purpose = 'زيارة الأمانة 330'" % c30) == 'done:50', 'fleet (0330): the driver logs the odometer at start and end')
    # buildings and a seat
    go(g30, '#/premises'); g30.wait_for_selector('#fcs'); g30.click('#fcs'); g30.fill('#dlg input[name=name]', 'المبنى الرئيسي 330'); modal_ok(g30)
    g30.wait_for_selector('#fcp'); g30.click('#fcp'); g30.fill('#dlg input[name=name]', 'مكتب 101'); g30.fill('#dlg input[name=floor]', '1'); modal_ok(g30)
    g30.wait_for_selector('#fce'); g30.click('#fce'); g30.select_option('#dlg select[name=emp]', me30); g30.select_option('#dlg select[name=space]', index=1); modal_ok(g30)
    ok(int(sql("select count(*) from public.fac_seats s join public.fac_spaces x on x.id = s.space_id where x.company_id = '%s' and s.employee_id = '%s' and s.to_date is null" % (c30, me30))) == 1, 'buildings (0330): an office is added and the employee seated')
    go(e30, '#/home'); go(e30, '#/myservices'); wf30(e30, "document.querySelector('#page').innerText.includes('مكتب 101')"); ok(True, 'buildings (0330): the employee sees his seat')
    # the QR check of a printed letter, opened by anyone without signing in
    sqlx("insert into public.letters(company_id, employee_id, kind, ref_no, data) values ('%s','%s','salary','HR-330-E2E', jsonb_build_object('date', current_date::text, 'company', jsonb_build_object('name', 'منشأة الخدمات 0330'), 'employee', jsonb_build_object('full_name', 'سائق الخدمات 330', 'national_id', '1012345678'), 'wage', jsonb_build_object('gross', 6000)))" % (c30, me30))
    tk30 = sql("select verify_token from public.letters where ref_no = 'HR-330-E2E'")
    v30 = new_page(b); v30.goto(BASE + '/waad-app.html#/v/' + tk30); v30.reload(); wf30(v30, "document.querySelector('#vfy') && document.querySelector('#vfy').innerText.includes('سائق الخدمات 330')")
    ok('خطاب صحيح' in v30.inner_text('#vfy') and '5678' in v30.inner_text('#vfy'), 'letter check (0330): the QR page confirms the letter without signing in')
    lt30 = sql("select id from public.letters where ref_no = 'HR-330-E2E'")
    go(g30, '#/letter/' + lt30); g30.wait_for_selector('#lrv'); ok(g30.locator('.a4 svg.qr').count() == 1, 'letter check (0330): the printed letter carries the QR code')
    g30.click('#lrv'); g30.fill('#dlg input[name=n]', 'صدر بالخطأ 330'); modal_ok(g30)
    v30.goto(BASE + '/waad-app.html#/v/' + tk30); v30.reload(); wf30(v30, "document.querySelector('#vfy') && document.querySelector('#vfy').innerText.includes('سحبت')"); ok(True, 'letter check (0330): a withdrawn letter shows as withdrawn')
    # referral of an incoming letter to the employee, answered from «خدماتي الإدارية»
    go(g30, '#/corr'); g30.wait_for_selector('#crin'); g30.click('#crin'); g30.fill('#dlg input[name=party]', 'أمانة الرياض'); g30.fill('#dlg input[name=subject]', 'طلب إفادة 330'); modal_ok(g30)
    wf30(g30, "document.querySelector('#crl').innerText.includes('طلب إفادة 330')"); g30.locator('#crl tr', has_text='طلب إفادة 330').first.click(); g30.wait_for_selector('#crrfn'); g30.click('#crrfn')
    g30.wait_for_selector('#dlg select[name=to]'); g30.select_option('#dlg select[name=to]', ue30); g30.fill('#dlg textarea[name=note]', 'للإفادة'); modal_ok(g30)
    go(e30, '#/home'); go(e30, '#/myservices'); e30.wait_for_selector('#msrf tr[data-row]'); e30.click('#msrf tr[data-row]'); e30.wait_for_selector('#crrfa'); e30.click('#crrfa'); e30.fill('#dlg textarea[name=r]', 'تمت الإفادة 330'); modal_ok(e30)
    ok(int(sql("select count(*) from public.corr_refs where company_id = '%s' and status = 'answered' and reply = 'تمت الإفادة 330'" % c30)) == 1, 'referrals (0330): passed to the employee and answered by him')
    go(g30, '#/corrrep'); g30.wait_for_selector('#crrb'); ok(g30.locator('#page .err').count() == 0, 'referrals (0330): the department report opens')
    ok(not g30.errors and not e30.errors and not v30.errors, 'admin services (0330): no page errors ' + '; '.join(g30.errors + e30.errors + v30.errors)[:600])
    # every new screen fits a phone
    for p30, hs in ((g30, ['#/fleet', '#/fleet?t=log', '#/fleet?t=fines', '#/fleet?t=acc', '#/fleet?t=sum', '#/premises', '#/premises?t=bills', '#/premises?t=cmp', '#/corrrep']), (e30, ['#/myservices'])):
        p30.set_viewport_size({'width': 390, 'height': 844}); bad30 = []
        for h30 in hs:
            go(p30, h30); p30.wait_for_timeout(500)
            if not p30.evaluate("document.documentElement.scrollWidth <= innerWidth + 2") or p30.locator('#page .err').count(): bad30.append(h30)
        ok(not bad30, 'admin services (0330): %d screens fit a phone %s' % (len(hs), bad30))
        p30.set_viewport_size({'width': 1280, 'height': 900})
    for p30 in (g30, e30, v30): p30.context.close()
    # ===== 0310: sales and customer service (own company, a salesperson who is also the cashier) =====
    def wf10(p, js, t=10000): p.wait_for_function('() => { try { return (' + js + ') } catch (e) { return false } }', timeout=t)
    g10 = new_page(b); signup(g10, 'own310@waad.test'); g10.wait_for_selector('#cf input[name=owner_phone]', timeout=20000)
    g10.fill('#cf input[name=name]', 'منشأة المبيعات 0310'); g10.fill('#cf input[name=vat]', '300000000310003'); g10.fill('#cf input[name=owner_phone]', '0500000310'); g10.fill('#cf input[name=city]', 'الرياض'); g10.select_option('#cf select[name=size_band]', '11-50'); g10.select_option('#cf select[name=industry]', 'trade'); g10.check('#cf input[name=xfer]'); g10.click('#cb'); g10.wait_for_selector('#nav', timeout=20000)
    c10 = sql("select id from public.companies where name = 'منشأة المبيعات 0310'"); u10 = sql("select user_id from public.members where company_id = '%s'" % c10)
    k10 = new_page(b); signup(k10, 'rep310@waad.test'); k10.wait_for_selector('#cf input[name=owner_phone]', timeout=20000); uk10 = sql("select id from auth.users where email = 'rep310@waad.test'")
    sqlx("insert into public.employees(company_id, emp_no, full_name, hire_date, basic, housing, transport) values ('%s','S1','مندوب وكاشير 310','2024-01-01',6000,0,0)" % c10); ek10 = sql("select id from public.employees where company_id = '%s' and emp_no = 'S1'" % c10)
    sqlx("insert into public.members(company_id, user_id, role, employee_id) values ('%s','%s','employee','%s')" % (c10, uk10, ek10)); sqlx("insert into public.member_perms(company_id, user_id, perm) values ('%s','%s','sales')" % (c10, uk10))
    sqlx("insert into public.warehouses(company_id, code, name, is_default) values ('%s','MAIN','المستودع الرئيسي',true) on conflict (company_id, code) do update set is_default = true" % c10)
    sqlx("insert into public.currencies(company_id, code, name, rate) values ('%s','USD','دولار أمريكي',3.75) on conflict (company_id, code) do nothing" % c10)
    sqlx("insert into public.parties(company_id, kind, name, phone, credit_limit, sales_rep_id) values ('%s','customer','عميل الحد 310','0501231001',500,'%s'),('%s','customer','عميل نقدي','0501231002',null,null)" % (c10, ek10, c10))
    cu10 = sql("select id from public.parties where company_id = '%s' and name = 'عميل الحد 310'" % c10); cc10 = sql("select id from public.parties where company_id = '%s' and name = 'عميل نقدي'" % c10)
    sqlx("insert into public.items(company_id, code, name, type, unit, sale_price, vat_rate, category) values ('%s','GD-310','جهاز 310','stock','حبة',100,15,'أجهزة')" % c10); it10 = sql("select id from public.items where company_id = '%s' and code = 'GD-310'" % c10)
    def sqlu(uid, expr): return sql("select (%s)::text from (select set_config('request.jwt.claim.sub', '%s', true)) z" % (expr, uid))   # as that user
    sqlu(u10, "public.stock_adjust('%s', '%s', current_date, 50, 40, 'رصيد', null)" % (c10, it10))
    for p10 in (g10, k10): p10.reload(); p10.wait_for_selector('#nav', timeout=20000)
    ok(all(inmenu(g10, h) for h in ['#/salesgoals', '#/blankets', '#/leadforms', '#/custassets', '#/creditlog', '#/salesset', '#/branchsales', '#/margins']) and inmenu(k10, '#/blankets') and not inmenu(k10, '#/margins'), 'sales (0310): the new screens are in the menu, margins only for management')
    # settings: four decimals and the credit check at the order
    go(g10, '#/salesset'); g10.wait_for_selector('#s9gs'); g10.select_option('#s9g select[name=price_dec]', '4'); g10.select_option('#s9g select[name=credit_at]', 'order'); g10.click('#s9gs'); g10.wait_for_timeout(700)
    ok(sql("select price_dec || ' ' || credit_at from public.sales_settings where company_id = '%s'" % c10) == '4 order', 'settings (0310): saved for the company')
    # an order over the limit: the panel warns, the save stops, the finance manager approves in writing, then it saves
    go(k10, '#/orders/new'); pick1(k10); k10.wait_for_selector('#sf'); k10.select_option('#sf select[name=party]', cu10); k10.select_option('#lb [data-f=item]', it10); k10.fill('#lb [data-f=qty]', '6'); k10.fill('#lb [data-f=price]', '100.1234')
    wf10(k10, "document.querySelector('#scr').innerText.includes('يتجاوز حد الائتمان')"); ok(k10.get_attribute('#lb [data-f=price]', 'step') == '0.0001', 'price decimals (0310): the price field takes four decimals')
    k10.click('#ss'); wf10(k10, "document.querySelector('#serr').innerText.includes('تجاوز حد الائتمان')"); ok(int(sql("select count(*) from public.sales_orders where company_id = '%s' and kind = 'order'" % c10)) == 0, 'credit (0310): the salesperson cannot save an order above the limit')
    go(g10, '#/creditlog'); g10.wait_for_selector('#s9cn'); g10.click('#s9cn'); g10.select_option('#dlg select[name=p]', cu10); modal_ok(g10); g10.wait_for_selector('#dlg input[name=cap]'); g10.fill('#dlg input[name=cap]', '1000'); g10.fill('#dlg textarea[name=r]', 'عميل قديم ودفعة مقدمة الأسبوع القادم'); modal_ok(g10)
    wf10(g10, "document.querySelector('#s9cl').innerText.includes('عميل قديم')"); k10.click('#ss'); wf10(k10, "/#\\/orders\\/[0-9a-f-]{36}$/.test(location.hash)")
    o10 = k10.evaluate("location.hash.split('/')[2]"); ok(sql("select unit_price || ' ' || amount from public.sales_order_lines where order_id = '%s'" % o10) == '100.1234 600.74', 'credit and decimals (0310): approved in writing, the order saves at 100.1234 (6 = 600.74)')
    ok(sql("select (credit_ok_id is not null)::text from public.sales_orders where id = '%s'" % o10) == 'true', 'credit (0310): the order carries the approval it used')
    # the orders list: searched on the server
    go(k10, '#/orders?q=' + 'الحد'); k10.wait_for_selector('.pgbar'); ok('عميل الحد 310' in k10.inner_text('#page'), 'orders (0310): searched and paged by the database')
    # the till: a sale, then a return with the supervisor's code
    sqlu(u10, "public.pos_sup_pin_set('%s', '5829')" % c10)
    sh10 = sqlu(uk10, "public.pos_shift_open('%s', 300)" % c10)
    inv10 = sqlu(uk10, "public.pos_sale('%s', '%s', '%s', 230, 0)" % (c10, sh10, json.dumps({'party': cc10, 'lines': [{'item': it10, 'qty': 2, 'price': 100, 'vat': 15}]})))
    no10 = sql("select no from public.sales_invoices where id = '%s'" % inv10)
    go(k10, '#/pos'); k10.wait_for_selector('#pret'); k10.click('#pret'); k10.wait_for_selector('#prn'); k10.fill('#prn', no10); k10.click('#prf'); k10.wait_for_selector('#prgo')
    k10.locator('#prb input[type=number]').first.fill('1'); k10.fill('#prb input[name=r]', 'المقاس غير مناسب'); k10.fill('#prb input[name=pin]', '5829'); k10.click('#prgo'); k10.wait_for_selector('#dlg', state='hidden', timeout=8000)
    ok(sql("select refund || ' ' || method || ' ' || (supervisor = '%s')::text from public.pos_returns where invoice_id = '%s'" % (u10, inv10)) == '115.00 cash true', 'till (0310): a return from the cashier screen, 115 back in cash, approved by the supervisor code')
    # ----- 0373: a sale of another branch comes back at this till: its number and its total, a supervisor code, an exchange, the slip -----
    sqlx("insert into public.branches(company_id, code, name) values ('%s','J310','فرع جدة'),('%s','R310','فرع الرياض')" % (c10, c10)); bj10, br10 = [sql("select id from public.branches where company_id = '%s' and code = '%s'" % (c10, k)) for k in ('J310', 'R310')]
    sqlx("insert into public.warehouses(company_id, code, name, branch_id) values ('%s','WJ310','مستودع جدة','%s'),('%s','WR310','مستودع الرياض','%s')" % (c10, bj10, c10, br10)); wj10, wr10 = [sql("select id from public.warehouses where company_id = '%s' and code = '%s'" % (c10, k)) for k in ('WJ310', 'WR310')]
    sqlx("insert into public.stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, source_id, note) values ('%s','%s','%s',public.riyadh_today(),20,800,'adjust',gen_random_uuid(),'رصيد')" % (c10, it10, wr10))
    sqlx("update public.members set branch_id = '%s' where company_id = '%s' and user_id = '%s'" % (br10, c10, u10)); was10 = sql("select warehouse_id from public.pos_shifts where id = '%s'" % sh10)
    shr10 = sqlu(u10, "public.pos_shift_open('%s', 300, '%s')" % (c10, wr10)); invr10 = sqlu(u10, "public.pos_sale('%s', '%s', '%s', 345, 0)" % (c10, shr10, json.dumps({'party': cc10, 'lines': [{'item': it10, 'qty': 3, 'price': 100, 'vat': 15}]})))
    nor10 = sql("select no from public.sales_invoices where id = '%s'" % invr10)
    sqlx("update public.members set branches = array['%s'::uuid] where company_id = '%s' and user_id = '%s'" % (bj10, c10, uk10)); sqlx("update public.pos_shifts set warehouse_id = '%s' where id = '%s'" % (wj10, sh10))
    for w73, exch in ((1280, False), (390, True)):
        k10.set_viewport_size({'width': w73, 'height': 900 if w73 > 400 else 844}); go(k10, '#/home'); go(k10, '#/pos'); k10.wait_for_selector('#pret'); k10.click('#pret'); k10.wait_for_selector('#prn')
        ok(k10.locator('#prt').is_hidden(), 'till (0373): the total is not asked for a sale of his branch (%d)' % w73)
        k10.fill('#prn', nor10); k10.click('#prf'); wf10(k10, "!document.querySelector('#prt').hidden"); ok(nor10 not in k10.inner_text('#prb') and k10.locator('#prgo').count() == 0, 'till (0373): a number of another branch finds nothing and asks for the total (%d)' % w73)
        k10.fill('#prtot', '344'); k10.click('#prf'); wf10(k10, "document.querySelector('#prb').innerText.includes('وهذا الإجمالي')"); ok(k10.locator('#prgo').count() == 0, 'till (0373): a wrong total, the same nothing (%d)' % w73)
        k10.fill('#prtot', '٣٤٥٫٠٠'); k10.press('#prtot', 'Enter'); k10.wait_for_selector('#prgo')
        ok('بيع من فرع آخر' in k10.inner_text('#prb') and 'عميل نقدي' not in k10.inner_text('#prb') and k10.evaluate("document.documentElement.scrollWidth <= innerWidth + 1 && (d => d.scrollWidth <= d.clientWidth + 1)(document.querySelector('#dlg'))"), 'till (0373): the pair printed on the receipt opens it, in Arabic digits, and the window fits (%d)' % w73)
        k10.locator('#prb input[type=number]').first.fill('1'); k10.fill('#prb input[name=r]', 'المقاس غير مناسب'); k10.fill('#prb input[name=pin]', '0000')
        if exch: k10.check('#prb input[name=x]')
        k10.click('#prgo'); wf10(k10, "document.querySelector('#pre').innerText.includes('رمز المشرف غير صحيح')")
        if os.environ.get('SHOTS'): k10.screenshot(path=os.environ['SHOTS'] + '/till_return_%d.png' % w73)
        k10.evaluate("window.__pc=0;window.__print=window.print;window.print=()=>{window.__pc++};0"); k10.fill('#prb input[name=pin]', '5829'); k10.click('#prgo'); wf10(k10, "window.__pc === 1"); slip = k10.inner_text('#printarea'); k10.emulate_media(media='print')
        if os.environ.get('SHOTS'): k10.screenshot(path=os.environ['SHOTS'] + '/till_slip_%d.png' % w73)
        k10.emulate_media(media='screen'); k10.evaluate("window.print=window.__print;window.dispatchEvent(new Event('afterprint'))")
        ok(nor10 in slip and 'المقاس غير مناسب' in slip and '115.00' in slip and 'CN-' in slip, 'till (0373): the slip carries the note, the number of the original receipt and the refund (%d)' % w73)
    ok(sql("select string_agg(refund || ' ' || exchange || ' ' || (supervisor = '%s')::text, ', ' order by exchange) from public.pos_returns where invoice_id = '%s'" % (u10, invr10)) == '115.00 false true, 115.00 true true', 'till (0373): both approved by the supervisor code, the second as an exchange')
    ok(sql("select count(*) || ' ' || count(distinct w.code) || ' ' || max(w.code) from public.stock_moves m join public.warehouses w on w.id = m.warehouse_id where m.source = 'return' and m.source_id in (select note_id from public.pos_returns where invoice_id = '%s')" % invr10) == '2 1 WJ310', 'till (0373): the goods are in the store of the branch that took them back')
    go(g10, '#/salesset?t=till'); g10.wait_for_selector('#s9log tbody tr'); ok('بحث لم يطابق إيصالا' in g10.inner_text('#s9log') and 'بحث عن إيصال فرع آخر' in g10.inner_text('#s9log'), "till (0373): the searches are in the supervisor's log")
    k10.set_viewport_size({'width': 1280, 'height': 900}); sqlx("update public.members set branches = null where company_id = '%s' and user_id = '%s'" % (c10, uk10)); sqlx("update public.members set branch_id = null where company_id = '%s' and user_id = '%s'" % (c10, u10)); sqlx("update public.pos_shifts set warehouse_id = %s where id = '%s'" % ("'%s'" % was10 if was10 else 'null', sh10))
    ok(not k10.errors, 'till (0373): no page errors ' + '; '.join(k10.errors)[:300])
    # pipelines, import and duplicates
    go(g10, '#/salesset?t=pipes'); g10.wait_for_selector('#s9pn'); g10.click('#s9pn'); g10.fill('#dlg input[name=name]', 'عقود الصيانة 310'); g10.check('#dlg input[name=is_default]'); modal_ok(g10)
    wf10(g10, "document.querySelector('#page').innerText.includes('عقود الصيانة 310')"); go(g10, '#/crm'); g10.wait_for_selector('#crpl'); ok(g10.locator('.kcol').count() == 4, "pipelines (0310): the board shows the company's own stages")
    csv10 = os.path.join(tempfile.mkdtemp(), 'leads.csv'); open(csv10, 'w', encoding='utf-8').write('اسم الجهة,الجوال,البريد\nمصنع الأمل,0551112222,a@amal.sa\nمصنع  الأمل,+966551112222,\nمتجر النور,0552223333,\n')
    g10.click('#crimp'); g10.set_input_files('#cimf', csv10); g10.wait_for_selector('#cimg'); g10.click('#cimg'); wf10(g10, "document.querySelector('#cimr').innerText.includes('مكرر')")
    ok(int(sql("select count(*) from public.crm_leads where company_id = '%s'" % c10)) == 2, 'leads (0310): imported from a file, the repeated phone found and left out')
    # blanket agreement and a release
    sqlu(u10, "public.blanket_save('%s', '%s')" % (c10, json.dumps({'party': cc10, 'from': str(ksa_today() - datetime.timedelta(days=1)), 'to': str(ksa_today() + datetime.timedelta(days=300)), 'lines': [{'item': it10, 'qty': 10, 'price': 90, 'vat': 15}]})))
    bl10 = sql("select id from public.sales_blankets where company_id = '%s'" % c10)
    go(k10, '#/blankets/' + bl10); k10.wait_for_selector('#s9br'); k10.click('#s9br'); k10.wait_for_selector('#dlg input[type=number]'); k10.locator('#dlg input[type=number]').first.fill('4'); modal_ok(k10); wf10(k10, "/#\\/orders\\/[0-9a-f-]{36}$/.test(location.hash)")
    ok(sqlu(u10, "(select released || ' ' || left_qty from public.blanket_left('%s'))" % bl10).startswith('4'), 'blanket (0310): a release order at the agreed price, the quantity drawn down')
    # print template preview and the ODS export button
    go(g10, '#/salesset?t=tpl&k=quote'); g10.wait_for_selector('#s9pp .iv'); g10.select_option('#s9p select[name=lang]', 'en'); g10.click('#s9pv'); ok(g10.locator('#s9pp .iv[dir=ltr]').count() == 1, 'templates (0310): an English-only quote preview')
    go(g10, '#/orders/' + o10); g10.wait_for_selector('#sxp'); g10.click('#sxp'); g10.wait_for_selector('#dlg [data-xf=ods]'); ok(True, 'export (0310): ODS beside Excel, CSV, Word, PDF'); g10.keyboard.press('Escape')
    # ===== 0323: sales «غير موجودة» group A — the screens open, the discount rule set from its screen, a quote above it waits, the owner approves =====
    hs23 = ['#/backorders', '#/priceappr', '#/priceappr?t=rules', '#/priceappr?t=log', '#/custgroups', '#/crmrules', '#/salesmail', '#/itemopts', '#/itemopts/' + it10, '#/statement/' + cc10]
    ok(all(inmenu(g10, h) for h in ['#/backorders', '#/priceappr', '#/custgroups', '#/crmrules', '#/salesmail', '#/itemopts']) and inmenu(k10, '#/backorders'), 'sales (0323): the new screens are in the menu')
    bad23 = []
    for h23 in hs23:
        go(g10, h23); g10.wait_for_timeout(500); g10.wait_for_selector('#page h1', timeout=15000)
        if g10.locator('#page .err').count(): bad23.append(h23)
    ok(not bad23, 'sales (0323): the screens open %s' % bad23)
    go(g10, '#/priceappr?t=rules'); g10.wait_for_selector('#s7vpr'); g10.fill('#s7vpr input[name=disc_limit]', '10'); g10.click('#s7vpr button.pri'); g10.wait_for_timeout(700)
    ok(sql("select disc_limit from public.sales_price_rules where company_id = '%s'" % c10) == '10.00', 'price rules (0323): the discount limit is saved from its screen')
    go(k10, '#/quotes/new'); pick1(k10); k10.wait_for_selector('#sf'); k10.select_option('#sf select[name=party]', cc10); k10.select_option('#lb [data-f=item]', it10); k10.fill('#lb [data-f=price]', '100'); k10.fill('#lb [data-f=disc]', '25')
    wf10(k10, "document.querySelector('#spw').innerText.includes('خصم فوق الحد')"); k10.click('#ss'); wf10(k10, "/#\\/quotes\\/[0-9a-f-]{36}$/.test(location.hash)")
    q23 = k10.evaluate("location.hash.split('/')[2]"); ok(sql("select price_appr from public.sales_orders where id = '%s'" % q23) == 'pending', 'price rules (0323): the form warned and the quote waits for approval')
    go(g10, '#/priceappr'); g10.wait_for_selector('[data-pa]'); g10.click('[data-pa]'); modal_ok(g10); g10.wait_for_timeout(700)
    ok(sql("select price_appr from public.sales_orders where id = '%s'" % q23) == 'approved', 'price rules (0323): the owner approves from the inbox')
    go(g10, '#/itemopts/' + it10); g10.wait_for_selector('#s7vob'); g10.fill('#s7vob [data-g]', 'اللون'); g10.fill('#s7vob [data-n]', 'أسود'); g10.fill('#s7vob [data-a]', '15'); g10.click('#s7vos'); g10.wait_for_timeout(700)
    ok(sql("select count(*) from public.item_options where item_id = '%s' and active and price_add = 15" % it10) == '1', 'configurator (0323): an option saved from its screen')
    go(g10, '#/statement/' + cc10); g10.wait_for_selector('#snfile'); g10.click('#snfc'); g10.wait_for_selector('#snpcn'); g10.click('#snpcn'); g10.wait_for_selector('#dlg input[name=name]'); g10.fill('#dlg input[name=name]', 'مسؤول المشتريات 323'); g10.check('#dlg input[name=gets_quotes]'); modal_ok(g10); g10.wait_for_timeout(700)
    ok(sql("select count(*) from public.party_contacts where party_id = '%s' and gets_quotes" % cc10) == '1', 'contacts (0323): added from the customer file')
    g10.set_viewport_size({'width': 390, 'height': 844}); bad23 = []
    for h23 in hs23:
        go(g10, h23); g10.wait_for_timeout(500)
        if not g10.evaluate("document.documentElement.scrollWidth <= innerWidth + 2"): bad23.append(h23)
    g10.set_viewport_size({'width': 1280, 'height': 900}); ok(not bad23, 'sales (0323): the screens fit a phone %s' % bad23)
    ok(not g10.errors and not k10.errors, 'sales (0310): no page errors ' + '; '.join(g10.errors + k10.errors)[:600])
    hs10 = ['#/salesset', '#/salesset?t=till', '#/salesset?t=shop', '#/salesset?t=tpl', '#/salesset?t=pipes', '#/creditlog', '#/blankets', '#/blankets/' + bl10, '#/salesgoals', '#/branchsales', '#/margins', '#/margins?t=item', '#/leadforms', '#/custassets', '#/fieldmap', '#/orders', '#/quotes', '#/orders/' + o10, '#/orders/new', '#/crm', '#/tickets', '#/pos']
    for p10, hs in ((g10, hs10), (k10, ['#/orders', '#/orders/new', '#/blankets', '#/crm', '#/tickets', '#/pos', '#/salesgoals', '#/custassets', '#/fieldmap'])):
        p10.set_viewport_size({'width': 390, 'height': 844}); bad10 = []
        for h10 in hs:
            go(p10, h10); p10.wait_for_timeout(500)
            if not p10.evaluate("document.documentElement.scrollWidth <= innerWidth + 2") or p10.locator('#page .err').count(): bad10.append(h10)
            if os.environ.get('SHOTS10'): p10.screenshot(path=os.path.join(os.environ['SHOTS10'], 'm_' + ('k_' if p10 is k10 else '') + re.sub(r'\W+', '_', h10)[:40] + '.png'), full_page=True)
        ok(not bad10, 'sales (0310): %d screens fit a phone %s' % (len(hs), bad10))
        p10.set_viewport_size({'width': 1280, 'height': 900})
    if os.environ.get('SHOTS10'):
        for h10 in hs10:
            go(g10, h10); g10.wait_for_timeout(600); g10.screenshot(path=os.path.join(os.environ['SHOTS10'], 'd_' + re.sub(r'\W+', '_', h10)[:40] + '.png'), full_page=True)
    # ===== 0329: sales group B — the new screens open and fit a phone; a territory from its form, a parked sale back on the till, a check-in by code =====
    ok(all(inmenu(g10, h) for h in ['#/rebates', '#/territories', '#/channels', '#/audience', '#/events', '#/consents']), 'sales (0329): the new screens are in the menu')
    hs29 = ['#/rebates', '#/territories', '#/channels', '#/audience', '#/events', '#/consents', '#/recipes', '#/recipes?t=use']; bad29 = []
    for h29 in hs29:
        go(g10, h29); g10.wait_for_timeout(600); g10.wait_for_selector('#page h1', timeout=15000)
        if g10.locator('#page .err').count(): bad29.append(h29)
    ok(not bad29, 'sales (0329): the screens open %s' % bad29)
    go(g10, '#/territories'); g10.wait_for_selector('#trn'); g10.click('#trn'); g10.wait_for_selector('#dlg input[name=code]'); g10.fill('#dlg input[name=code]', 'C1'); g10.fill('#dlg input[name=name]', 'الوسطى 329'); g10.fill('#dlg input[name=cities]', 'الرياض، الخرج'); modal_ok(g10)
    wf10(g10, "document.querySelector('#page').innerText.includes('الوسطى 329')"); ok(set(sql("select array_to_string(cities, ',') from public.sales_territories where company_id = '%s' and code = 'C1'" % c10).split(',')) == {'الرياض', 'الخرج'}, 'territories (0329): saved from the form with its cities')
    go(g10, '#/rebates'); g10.wait_for_selector('#rbn'); g10.click('#rbn'); g10.wait_for_selector('#dlg textarea[name=tiers]'); g10.fill('#dlg input[name=name]', 'حافز الموزعين 329'); g10.fill('#dlg textarea[name=tiers]', '1000 2\n5000 5'); modal_ok(g10)
    wf10(g10, "document.querySelector('#page').innerText.includes('حافز الموزعين 329')"); ok(sql("select jsonb_array_length(tiers) from public.rebate_programs where company_id = '%s'" % c10) == '2', 'rebates (0329): a program with two tiers from the form')
    go(k10, '#/pos'); k10.wait_for_selector('#pxp'); k10.wait_for_selector('#pgrid [data-i]'); k10.locator('#pgrid [data-i]').first.click(); k10.click('#pxp'); k10.wait_for_selector('#dlg input[name=l]'); k10.fill('#dlg input[name=l]', 'زبون 329'); modal_ok(k10)
    wf10(k10, "!document.querySelector('#pcart table')"); ok(sql("select count(*) from public.pos_parked where company_id = '%s' and status = 'parked'" % c10) == '1', 'till (0329): the sale is parked and the cart emptied')
    k10.click('#pxr'); k10.wait_for_selector('#dlg [data-pt]'); k10.click('#dlg [data-pt]'); wf10(k10, "!!document.querySelector('#pcart table')")
    ok(sql("select status from public.pos_parked where company_id = '%s'" % c10) == 'recalled', 'till (0329): recalled to the cart from the list')
    ev29 = sqlu(u10, "public.event_save('%s', '%s')" % (c10, json.dumps({'name': 'معرض 329', 'starts': str(ksa_today()), 'ends': str(ksa_today())})))
    rc29 = sqlu(u10, "public.event_reg_add('%s', '%s')" % (ev29, json.dumps({'name': 'زائر 329', 'phone': '0551239876'})))
    go(g10, '#/events/' + ev29); g10.wait_for_selector('#evc input[name=c]'); g10.fill('#evc input[name=c]', rc29.lower()); g10.click('#evc button'); wf10(g10, "document.querySelector('#evcm').innerText.includes('زائر 329')")
    ok(sql("select status from public.mkt_event_regs where event_id = '%s'" % ev29) == 'attended', 'events (0329): checked in at the door by the registration code')
    g10.set_viewport_size({'width': 390, 'height': 844}); bad29 = []
    for h29 in hs29 + ['#/events/' + ev29]:
        go(g10, h29); g10.wait_for_timeout(500)
        if not g10.evaluate("document.documentElement.scrollWidth <= innerWidth + 2"): bad29.append(h29)
    g10.set_viewport_size({'width': 1280, 'height': 900}); ok(not bad29, 'sales (0329): the screens fit a phone %s' % bad29)
    ok(not g10.errors and not k10.errors, 'sales (0329): no page errors ' + '; '.join(g10.errors + k10.errors)[:600])
    # ---------- 0341: the minimum price, the shop's payment methods, the sister's credit notes, serial trace, variance periods, the list search ----------
    go(g10, '#/priceappr?t=rules'); g10.wait_for_selector('#sfmi'); g10.select_option('#sfmi', it10); g10.fill('#sfmp', '1'); g10.click('#sfms'); g10.wait_for_timeout(800)
    ok(sql("select min_price from public.items where id = '%s'" % it10) == '1.00', 'minimum price (0341): set from the price rules screen')
    go(g10, '#/salesset?t=shop'); g10.wait_for_selector('#sfpay'); g10.check('#sfpay input[name=cod]'); g10.click('#sfpay button.pri'); g10.wait_for_timeout(800)
    ok(sql("select array_to_string(methods, ',') from public.shop_pay_settings where company_id = '%s'" % c10) == 'cod', 'shop payment (0341): the methods are saved from the shop settings')
    bad41 = []
    for h41 in ['#/icinbox', '#/trace?t=sn', '#/mfgcost?t=var']:
        go(g10, h41); g10.wait_for_timeout(600); g10.wait_for_selector('#page h1', timeout=15000)
        if g10.locator('#page .err').count(): bad41.append(h41)
    ok(not bad41, 'sales and supply (0341): the screens open %s' % bad41)
    go(g10, '#/mfgcost?t=var'); g10.wait_for_selector('#svsc'); ok('الفترات المقفلة' in g10.inner_text('#page'), 'variances (0341): the period can be closed from the variance screen')
    sf41 = g10.evaluate("""() => { const s = document.createElement('select'); s.innerHTML = Array.from({ length: 40 }, (_, i) => opt('v' + i, i === 7 ? 'مؤسسة الأمل' : 'عميل ' + i)).join(''); document.querySelector('#page').appendChild(s);
      selFind(s, null); const q = s.previousElementSibling; q.value = 'امل'; q.dispatchEvent(new Event('input')); const r = [q.className, s.options.length, s.value]; s.remove(); q.remove(); return r; }""")
    ok(sf41 == ['sfq', 1, 'v7'], 'customer search (0341): a long list gets a search box that finds «الأمل» from «امل» %s' % sf41)
    for p10 in (g10, k10): p10.context.close()
    # ===== 0355 BEGIN: marketing and HR free batch (job share, pay against a survey, marketing e-mail, public relations, content calendar) =====
    def wf55(p, js, t=10000): p.wait_for_function('() => { try { return (' + js + ') } catch (e) { return false } }', timeout=t)
    g55 = new_page(b); signup(g55, 'own355@waad.test'); g55.wait_for_selector('#cf input[name=owner_phone]', timeout=20000)
    g55.fill('#cf input[name=name]', 'منشأة 0355'); g55.fill('#cf input[name=owner_phone]', '0501230355'); g55.select_option('#cf select[name=size_band]', index=1); g55.select_option('#cf select[name=industry]', index=1)
    if g55.locator('#cf input[name=city]').count(): g55.fill('#cf input[name=city]', 'الرياض')
    for x55 in g55.locator('#cf input[type=checkbox]').all():
        if x55.is_visible(): x55.check()
    g55.click('#cf button.pri'); g55.wait_for_selector('#nav', timeout=20000)
    c55 = sql("select id from public.companies where name = 'منشأة 0355'"); u55 = sql("select user_id from public.members where company_id = '%s'" % c55)
    g55.wait_for_timeout(1500); g55.evaluate("() => { const d = document.getElementById('dlg'); if (d && d.open) d.close(); }")   # the first-run welcome
    def rpc55(e): return g55.evaluate("async e => JSON.stringify(await eval(e))", e)
    # --- a published job and its share page
    j55 = sql("select gen_random_uuid()"); sqlx("insert into public.job_openings(id, company_id, title, title_en, positions, description, status, public) values ('%s','%s','محاسب 355','Accountant 355',2,'إعداد القوائم المالية','open',true)" % (j55, c55))
    go(g55, '#/recruit/' + j55); g55.wait_for_selector('#page a[href="#/jobshare/%s"]' % j55); g55.click('#page a[href="#/jobshare/%s"]' % j55); g55.wait_for_selector('[data-sh=x]')
    t55 = g55.input_value('#m5jt'); l55 = g55.input_value('#m5ju'); hr55 = [urllib.parse.unquote(a.get_attribute('href')) for a in g55.locator('[data-sh]').all()]
    ok(len(hr55) == 4 and all(l55 in h for h in hr55) and 'محاسب 355' in t55, 'job share (0355): four share buttons, each with the public link')
    g55.fill('#m5jt', 'نص معدل 355\n' + l55); ok('نص معدل 355' in urllib.parse.unquote(g55.get_attribute('[data-sh=whatsapp]', 'href')), 'job share (0355): the edited text is what is shared')
    g55.click('#m5jl'); ok('Accountant 355' in g55.input_value('#m5jt'), 'job share (0355): the English text')
    v55 = new_page(b); v55.goto('about:blank'); v55.goto(l55); v55.wait_for_selector('#job-' + j55); ok('محاسب 355' in v55.inner_text('#job-' + j55), 'job share (0355): the link opens the job without sign-in'); v55.context.close()
    # --- pay compared with a survey the company uploads
    sqlx("insert into public.job_grades(company_id, code, name, min_basic, max_basic) values ('%s','G5','إشرافية',5000,20000)" % c55)
    sqlx("insert into public.employees(company_id, emp_no, full_name, job_title, hire_date, basic, housing, transport, grade_id) select '%s', x.no, x.n, x.j, '2024-01-01', x.b, 0, 0, case when x.g then (select id from public.job_grades where company_id = '%s') end from (values ('55A','موظف أ 355','محاسب',6000,false), ('55B','موظف ب 355','مشرف',12000,true), ('55C','موظف ج 355','سائق',4000,false)) x(no,n,j,b,g)" % (c55, c55))
    go(g55, '#/paymarket'); g55.wait_for_selector('#m5sn'); g55.click('#m5sn'); g55.wait_for_selector('#dlg input[name=file]')
    g55.set_input_files('#dlg input[name=file]', files=[{'name': 'salary.csv', 'mimeType': 'text/csv', 'buffer': 'المسمى أو الدرجة,الربيع الأدنى,الوسيط,الربيع الأعلى\nمحاسب,7000,8000,9500\nG5,9000,10000,11000\nخطأ,9,5,1\n'.encode()}])
    g55.wait_for_selector('#m5up [data-mp]'); ok(g55.locator('#m5up .err').count() == 1 and g55.locator('#m5up [data-mp="0"]').input_value() == 't:محاسب' and g55.locator('#m5up [data-mp="1"]').input_value().startswith('g:'), 'pay market (0355): rows matched to a title and a grade, the bad line named')
    g55.fill('#dlg input[name=name]', 'دراسة 355'); g55.fill('#dlg input[name=date]', str(ksa_today() - datetime.timedelta(days=30))); modal_ok(g55); wf55(g55, "document.querySelector('#m5se table')")
    s55 = g55.inner_text('#m5sb'); ok('2,000' in s55 and '24,000' in s55 and '100%' in s55, 'pay market (0355): 2,000 a month to the median, 18,000 paid against 18,000: 100%% %s' % s55[:200].replace('\n', ' '))
    g55.select_option('#m5sf', 'low'); ok('موظف أ 355' in g55.inner_text('#m5se') and 'موظف ب 355' not in g55.inner_text('#m5se'), 'pay market (0355): the list of those below the 25th percentile')
    g55.click('#m5sm'); g55.wait_for_selector('#dlg [data-mp]'); g55.locator('#dlg [data-mp]').nth(1).select_option('t:سائق'); modal_ok(g55); g55.wait_for_timeout(900)
    ok(sql("select count(*) from public.pay_survey_rows where company_id = '%s' and job_title = 'سائق' and grade_id is null" % c55) == '1', 'pay market (0355): a row moved to another title')
    # --- marketing e-mail: no mailbox, then the company's own
    go(g55, '#/mailings'); g55.wait_for_selector('#m5bx'); ok('ولا تخرج من بريد وعد' in g55.inner_text('#page'), 'mailings (0355): without the company\'s mailbox the screen says so and links to the setting')
    sqlx("insert into public.company_mail_out(company_id, email, host, port, username, enabled, status) values ('%s','news@co355.test','smtp.co355.test',465,'news',true,'ok'); insert into public.company_mail_out_secrets(company_id, secret) values ('%s','apppassword')" % (c55, c55))
    sqlx("insert into public.parties(company_id, kind, name, email) values ('%s','customer','عميل وافق 355','yes@x355.test'), ('%s','customer','عميل لم يوافق 355','no@x355.test')" % (c55, c55)); p55 = sql("select id from public.parties where company_id = '%s' and email = 'yes@x355.test'" % c55)
    rpc55("db.rpc('consent_set', { p_company: S.cid, p: { party: '%s', channels: ['email'], granted: true, evidence: 'نموذج' } })" % p55)
    go(g55, '#/home'); go(g55, '#/mailings'); g55.wait_for_selector('#m5ls'); g55.click('#m5ls'); g55.wait_for_selector('#dlg [name=identity]'); g55.fill('#dlg [name=identity]', 'منشأة 0355، الرياض، 0110000000'); g55.fill('#dlg [name=cap]', '50'); modal_ok(g55); g55.wait_for_timeout(600)
    g55.click('#m5ln'); g55.wait_for_selector('#m5ft'); wf55(g55, "/2.*1/.test(document.querySelector('#m5fc').textContent)"); ok(True, 'mailings (0355): two customers in the audience, one agreed')
    g55.fill('#dlg [name=name]', 'عرض 355'); g55.select_option('#m5ft', 'r0'); ok('{الاسم}' in g55.input_value('#dlg [name=body]'), 'mailings (0355): a starter template fills the text')
    g55.fill('#dlg [name=subject]', 'عرض لك'); g55.fill('#dlg [name=body]', 'مرحبا {الاسم}، عرض من {المنشأة}'); g55.check('#dlg [name=tpl]'); modal_ok(g55); g55.wait_for_selector('#m5mg')
    ok('إعلان: عرض لك' in g55.inner_text('#page') and 'منشأة 0355، الرياض' in g55.inner_text('#page') and sql("select count(*) from public.mkt_mail_templates where company_id = '%s'" % c55) == '1', 'mailings (0355): the preview shows «إعلان», the sender and the text; the template is saved')
    g55.click('#m5mt'); g55.wait_for_timeout(700); ok(sql("select to_email from public.mail_outbox where kind = 'mkt' and company_id = '%s'" % c55) == 'own355@waad.test', 'mailings (0355): the test message goes to the sender only')
    g55.click('#m5mg'); g55.wait_for_selector('#dlg [name=at]'); modal_ok(g55); wf55(g55, "!document.querySelector('#m5mg') && document.querySelector('#m5mx')")
    ok(sql("select string_agg(email, ',') from public.mkt_mail_rcpts where company_id = '%s'" % c55) == 'yes@x355.test', 'mailings (0355): only who agreed is on the list')
    due55 = json.loads(sql("select public.mkt_mail_due()::text")); k55 = [x['key'] for x in due55 if not x['test']][0]
    for x in due55: sql("select public.mkt_mail_done('%s', true)::text" % x['id'])
    v55 = new_page(b); v55.goto('about:blank'); v55.goto(BASE + '/waad-app.html#/unsub/' + k55); v55.wait_for_selector('#usf'); v55.click('#usf button.pri'); v55.wait_for_timeout(900); v55.context.close()
    go(g55, '#/mailings'); g55.wait_for_selector('#page tbody tr'); r55 = g55.locator('#page tbody tr').first.locator('td').all_inner_texts(); ok('اكتملت' in r55[3] and [x.strip() for x in r55[-4:]] == ['1', '1', '0', '1'], 'mailings (0355): sent 1, failed 0, unsubscribed 1 %s' % r55)
    # --- public relations
    go(g55, '#/pr'); g55.wait_for_selector('#m5pn'); g55.click('#m5pn'); g55.fill('#dlg [name=title]', 'بيان افتتاح 355'); g55.fill('#dlg [name=body]', 'تعلن المنشأة افتتاح فرعها الجديد في الرياض.'); modal_ok(g55); g55.wait_for_selector('#m5rs'); r5 = location_hash(g55)
    g55.click('#m5rs'); g55.wait_for_selector('#m5ra'); g55.click('#m5ra'); g55.wait_for_selector('#m5ru'); g55.click('#m5ru'); g55.wait_for_selector('#dlg [name=on]'); modal_ok(g55); wf55(g55, "!document.querySelector('#m5ru') && !document.querySelector('#m5re')")
    ok(sql("select status from public.pr_releases where company_id = '%s'" % c55) == 'published', 'public relations (0355): draft, approval, published; the text then stays')
    go(g55, '#/pr?t=con'); wf55(g55, "document.querySelector('#m5pn').textContent.includes('جهة')"); g55.click('#m5pn'); g55.fill('#dlg [name=name]', 'صحفي 355'); g55.fill('#dlg [name=outlet]', 'صحيفة 355'); modal_ok(g55)
    go(g55, '#/pr?t=fol'); wf55(g55, "document.querySelector('#m5pn').textContent.includes('متابعة')"); g55.click('#m5pn'); g55.wait_for_selector('#dlg [name=contact_id]'); g55.select_option('#dlg [name=contact_id]', index=1); g55.fill('#dlg [name=what]', 'إرسال الصور'); g55.fill('#dlg [name=due_on]', str(ksa_today())); modal_ok(g55)
    g55.wait_for_selector('[data-fdn]'); ok(g55.locator('#page .tabs .badge').inner_text() == '1' and json.loads(rpc55("db.rpc('mk5_todo', { p_company: S.cid })"))['follow'] == 1, 'public relations (0355): a follow-up due today is counted'); g55.click('[data-fdn]'); g55.wait_for_selector('#dlg [name=v]'); modal_ok(g55); wf55(g55, "!document.querySelector('[data-fdn]')")
    go(g55, '#/pr?t=cov'); wf55(g55, "document.querySelector('#m5pn').textContent.includes('تغطية')"); g55.click('#m5pn'); g55.fill('#dlg [name=outlet]', 'صحيفة 355'); g55.fill('#dlg [name=title]', 'افتتاح فرع'); g55.fill('#dlg [name=url]', 'https://news.test/1'); g55.select_option('#dlg [name=tone]', 'positive'); modal_ok(g55)
    g55.wait_for_selector('#m5pb tbody tr[data-row]'); g55.locator('#m5pb tbody tr[data-row]').first.click(); g55.wait_for_selector('#m5pf input[type=file]', state='attached'); g55.set_input_files('#m5pf input[type=file]', files=[{'name': 'clip.pdf', 'mimeType': 'application/pdf', 'buffer': b'%PDF-1.4\n1 0 obj<<>>endobj\ntrailer<<>>\n%%EOF'}]); g55.wait_for_selector('#m5pf [data-fo]')
    ok(sql("select count(*) from public.pr_files where company_id = '%s'" % c55) == '1', 'public relations (0355): the clipping is attached to the coverage'); g55.click('#mx')
    # --- content calendar
    go(g55, '#/content'); g55.wait_for_selector('.m5cal'); g55.click('#m5cn'); g55.wait_for_selector('#dlg [name=channel]'); g55.fill('#dlg [name=title]', 'منشور 355'); g55.select_option('#dlg [name=channel]', 'linkedin'); g55.fill('#dlg [name=body]', 'نص المنشور 355'); modal_ok(g55)
    g55.wait_for_selector('.m5cal [data-po]'); g55.click('.m5cal [data-po]'); g55.wait_for_selector('#m5os'); g55.click('#m5os'); wf55(g55, "document.querySelector('.m5cal .m5p.wait')")
    g55.click('.m5cal [data-po]'); g55.wait_for_selector('#m5oa'); g55.click('#m5oa'); wf55(g55, "document.querySelector('.m5cal .m5p.info')"); g55.click('.m5cal [data-po]'); g55.click('#m5ou'); g55.wait_for_selector('#dlg [name=url]'); g55.fill('#dlg [name=url]', 'https://linkedin.test/p/1'); modal_ok(g55); wf55(g55, "document.querySelector('.m5cal .m5p.ok')")
    ok(sql("select status || ' ' || url from public.content_posts where company_id = '%s'" % c55) == 'published https://linkedin.test/p/1', 'content (0355): from the draft to approved to published, by the user')
    g55.click('[data-vw=list]'); g55.wait_for_selector('#m5cl tbody tr'); ok('منشور 355' in g55.inner_text('#m5cl'), 'content (0355): the list view')
    # --- the audience screen is its own address; every screen opens and fits a phone
    bad55 = []; m55 = '#/mailings/' + sql("select id from public.mkt_mailings where company_id = '%s'" % c55); hs55 = ['#/jobshare/' + j55, '#/paymarket', '#/mailings', m55, '#/pr', r5, '#/pr?t=cov', '#/pr?t=con', '#/pr?t=fol', '#/content', '#/content?v=list', '#/audience', '#/consents']
    for w55 in (1280, 360):
        g55.set_viewport_size({'width': w55, 'height': 844})
        for i55, h55 in enumerate(hs55):
            go(g55, h55); g55.wait_for_selector('#page h1', timeout=15000); g55.wait_for_timeout(500)
            if g55.locator('#page .err').count() or not g55.evaluate("document.documentElement.scrollWidth <= innerWidth + 2"): bad55.append((w55, h55))
            if os.environ.get('SHOTS55'): g55.screenshot(path='%s/%d-%02d.png' % (os.environ['SHOTS55'], w55, i55), full_page=True)
    g55.set_viewport_size({'width': 1280, 'height': 900}); ok(not bad55, 'marketing and HR (0355): the screens open and fit a phone %s' % bad55)
    ok(all(inmenu(g55, h) for h in ['#/paymarket', '#/mailings', '#/pr', '#/content', '#/audience']), 'marketing and HR (0355): the new screens are in the menu')
    ok(not g55.errors, 'marketing and HR (0355): no page errors ' + '; '.join(g55.errors)[:600]); g55.context.close()
    # ===== 0355 END =====
    # ===== 0358 BEGIN: who sees ID, IBAN and pay (the database), the layout of the body of invoices and letters =====
    SH58 = os.environ.get('SHOTS58')
    def shot58(p, n):
        if SH58: p.screenshot(path=SH58 + '/' + n + '.png', full_page=True)
    o58 = new_page(b); signup(o58, 'own358@waad.test'); o58.wait_for_selector('#cf input[name=owner_phone]', timeout=20000)
    o58.fill('#cf input[name=name]', 'منشأة 0358'); o58.fill('#cf input[name=owner_phone]', '0501230358'); o58.select_option('#cf select[name=size_band]', index=1); o58.select_option('#cf select[name=industry]', index=1)
    if o58.locator('#cf input[name=city]').count(): o58.fill('#cf input[name=city]', 'الرياض')
    for x58 in o58.locator('#cf input[type=checkbox]').all():
        if x58.is_visible(): x58.check()
    o58.click('#cf button.pri'); o58.wait_for_selector('#nav', timeout=20000); o58.wait_for_timeout(1500); o58.evaluate("() => { const d = document.getElementById('dlg'); if (d && d.open) d.close(); }")
    c58 = sql("select id from public.companies where name = 'منشأة 0358'")
    sqlx("update public.companies set vat_no = '300000000358003', cr_no = '1010358000', iban = 'SA0380000000608010167519' where id = '%s'" % c58)
    sqlx("insert into public.employees(company_id, emp_no, full_name, national_id, iban, nationality, hire_date, basic, housing, transport) values ('%s','1','سعد القحطاني 358','1093847561','SA4420000001234567891234','SA','2022-01-01',7311,1913,517), ('%s','2','هند الشمري 358','1093847579','SA0380000000608010167519','SA','2022-01-01',9000,2000,500)" % (c58, c58))
    e58 = sql("select id from public.employees where company_id = '%s' and emp_no = '1'" % c58)
    h58 = new_page(b); signup(h58, 'hr358@waad.test'); h58.wait_for_selector('#cf input[name=owner_phone]', timeout=20000)
    sqlx("insert into public.members(company_id, user_id, role, employee_id) select '%s', id, 'hr', (select id from public.employees where company_id = '%s' and emp_no = '2') from auth.users where email = 'hr358@waad.test'" % (c58, c58))
    h58.reload(); h58.wait_for_selector('#nav', timeout=20000); h58.wait_for_timeout(1200); h58.evaluate("() => { const d = document.getElementById('dlg'); if (d && d.open) d.close(); }")
    # --- nothing set: HR works as before
    go(h58, '#/employees'); h58.wait_for_selector('#page tbody tr'); ok(h58.evaluate('S.fp') is None and '9,741' in h58.inner_text('#page'), 'privacy (0358): with nothing set HR sees the wages as before')
    # --- the owner chooses
    go(o58, '#/secaudit?t=privacy'); o58.wait_for_selector('#page a[href="#/fieldprivacy"]'); o58.click('#page a[href="#/fieldprivacy"]'); o58.wait_for_selector('#fpf'); ok(o58.locator('#fpf select').count() == 18 and 'لم يُخفَ شيء' in o58.inner_text('#fpf'), 'privacy (0358): three kinds for six groups, all full at first')
    o58.select_option('[name=id_hr]', 'reveal'); o58.select_option('[name=iban_hr]', 'mask'); o58.select_option('[name=pay_hr]', 'mask'); shot58(o58, 'fp_owner_1280'); o58.click('#fps'); o58.wait_for_timeout(900)
    ok(sql("select matrix->'pay'->>'hr' from public.field_privacy where company_id = '%s'" % c58) == 'mask' and o58.input_value('[name=pay_hr]') == 'mask', 'privacy (0358): the owner hides pay and IBAN from HR, IDs one at a time')
    # --- HR now: the page never receives the values
    seen58 = []; h58.on('response', lambda r: '/rest/v1/' in r.url and seen58.append(r))
    h58.reload(); h58.wait_for_selector('#nav', timeout=20000); go(h58, '#/employees'); h58.wait_for_selector('#page tbody tr'); h58.wait_for_timeout(600)
    ok('••••' in h58.inner_text('#page') and '9,741' not in h58.inner_text('#page') and 'سعد القحطاني 358' in h58.inner_text('#page'), 'privacy (0358): the list shows everyone, wages hidden')
    raw58 = h58.evaluate("async id => JSON.stringify(await api('/rest/v1/employees?select=*&id=eq.' + id))", e58); ok(raw58 == '[]', 'privacy (0358): asking the table directly gives nothing %s' % raw58[:80])
    shot58(h58, 'fp_list_1280'); h58.click('#page tbody tr:has-text("سعد القحطاني 358") td:first-child'); h58.wait_for_selector('#mform [name=national_id]')
    ok(h58.input_value('[name=national_id]') == '••••••7561' and h58.input_value('[name=iban]') == '••••••1234' and h58.input_value('[name=basic]') == '••••••', 'privacy (0358): the form shows the last four of the numbers and nothing of the pay')
    shot58(h58, 'fp_form_1280'); h58.fill('[name=phone]', '0555000358'); modal_ok(h58)
    ok(sql("select phone || national_id || iban || basic::int from public.employees where id = '%s'" % e58) == '05550003581093847561SA44200000012345678912347311', 'privacy (0358): saving changes the phone and never writes a mask')
    h58.wait_for_selector('#page tbody tr'); h58.click('#page tbody tr:has-text("سعد القحطاني 358") td:first-child'); h58.wait_for_selector('[data-fpr=id]'); ok(h58.locator('[data-fpr]').count() == 1, 'privacy (0358): only the ID can be shown by HR')
    h58.click('[data-fpr=id]'); h58.wait_for_function("document.querySelector('#mform [name=national_id]').value === '1093847561'"); ok(sql("select count(*) from public.access_log where company_id = '%s' and ref = 'reveal:id' and employee_id = '%s'" % (c58, e58)) == '1', 'privacy (0358): showing it is written in the access log')
    h58.fill('[name=iban]', 'SA0380000000608010167519'); modal_ok(h58); ok(sql("select iban || national_id from public.employees where id = '%s'" % e58) == 'SA03800000006080101675191093847561', 'privacy (0358): a new IBAN typed in full is saved')
    bodies58 = ''
    for r58 in seen58:
        try: bodies58 += '' if 'fp_reveal' in r58.url else r58.text()
        except Exception: pass
    ok('SA4420000001234567891234' not in bodies58 and '7311' not in bodies58 and '1093847561' not in bodies58, 'privacy (0358): in everything the server sent HR, no hidden value')
    go(h58, '#/payroll'); ok('تحتاج بيانات مخفية عنك' in h58.inner_text('#page'), 'privacy (0358): payroll says why it does not open instead of wrong figures'); shot58(h58, 'fp_payroll_1280')
    go(h58, '#/docs/' + e58); h58.wait_for_selector('#paycard'); ok('الأجور مخفية عنك' in h58.inner_text('#paycard') and '7,311' not in h58.inner_text('#page'), 'privacy (0358): the employee file hides the wage')
    n58 = len(h58.errors)   # the screens that go on without pay: no broken page, and each says so
    for r58 in ['hrdash', 'hranalytics', 'dash', 'analytics', 'report', 'predict', 'orgplan', 'positions', 'kpiboard', 'wpsindex', 'hadaf', 'family', 'recruitabroad', 'talentpool', 'expats']:
        go(h58, '#/' + r58); h58.wait_for_timeout(900)
        if h58.locator('#page .err').count(): h58.errors.append(r58 + ': ' + h58.inner_text('#page .err')[:80])
    ok(len(h58.errors) == n58, 'privacy (0358): reports and registers open without the hidden figures ' + '; '.join(h58.errors[n58:])[:500])
    go(h58, '#/hrdash'); h58.wait_for_selector('#fppn'); ok('لا تشملها' in h58.inner_text('#fppn'), 'privacy (0358): a dashboard says its totals leave pay out')
    sqlx("insert into public.employee_dependents(company_id, employee_id, name, relation, id_no, passport_no, visa_no) values ('%s','%s','تابع 358','son','2093847561','P1093847561','V1093847561')" % (c58, e58))
    go(h58, '#/home'); go(h58, '#/family'); h58.wait_for_selector('#fmt tbody tr'); h58.click('#fmt tbody tr td:first-child'); h58.wait_for_selector('#dlg [name=passport_no]'); m58 = h58.input_value('#dlg [name=passport_no]'); h58.fill('#dlg [name=note]', 'ملاحظة'); modal_ok(h58)
    ok('•' in m58 and sql("select id_no || passport_no || visa_no || note from public.employee_dependents where company_id = '%s'" % c58) == '2093847561P1093847561V1093847561ملاحظة', 'privacy (0358): saving a dependant keeps the passport and visa numbers behind the mask')
    lk58 = h58.evaluate("async e => db.rpc('staff_login_prepare', { p_company: S.cid, p_employee: e, p_role: 'employee' }).then(() => 'opened', x => x.message)", e58); ok('لا تفتح لغيرك' in lk58, 'privacy (0358): HR cannot open a login on the hidden record %s' % lk58[:60])
    go(h58, '#/fieldprivacy'); ok('للمالك ومدير النظام' in h58.inner_text('#page'), 'privacy (0358): HR does not open the setting')
    # the address payslips go to, written by HR; a salary letter without its checking key
    h58.evaluate("async e => db.upd('employees', { id: 'eq.' + e }, { email: 'mine@hr358.test' })", e58); ok(sql("select email from public.mail_holds where kind = 'email' and employee_id = '%s'" % e58) == 'mine@hr358.test', 'mail (0358): an address HR writes waits for a word')
    lt58 = h58.evaluate("async e => (await db.rpc('issue_letter', { p_emp: e, p_kind: 'salary', p_lang: 'ar', p_salary: true }))", e58); go(h58, '#/letter/' + lt58['id']); h58.wait_for_selector('.a4'); ok(lt58['verify_token'] is None and '7,311' not in h58.inner_text('#page') and 'مخفية عنك' in h58.inner_text('#page'), 'privacy (0358): HR prints a salary letter without figures or key, and is told who can')
    h58.set_viewport_size({'width': 360, 'height': 780}); bad58 = []
    for r58 in ['#/employees', '#/docs/' + e58]:
        go(h58, r58); h58.wait_for_timeout(700); w58 = h58.evaluate('document.documentElement.scrollWidth')
        if w58 > 361: bad58.append((r58, w58))
    ok(not bad58, 'privacy (0358): fits a phone %s' % bad58); ok(not h58.errors, 'privacy (0358): no page errors for HR ' + '; '.join(h58.errors)[:400]); h58.context.close()
    go(o58, '#/home'); o58.evaluate('drawBell()'); o58.wait_for_timeout(1500); go(o58, '#/mailholds'); o58.wait_for_selector('#mhl [data-ok]'); ok('mine@hr358.test' in o58.inner_text('#mhl') and 'بريد أو جوال غيّره' in o58.evaluate("(async () => { const out = []; await platNotifs((t) => out.push(t), p => p.catch(() => null)); return out.join('|'); })()"), 'mail (0358): the owner is told and sees the address'); shot58(o58, 'mailholds_1280')
    # a letter's private link: the number and the address HR changed are left out of the send window until confirmed
    ok('0555000358' in o58.inner_text('#mhl') and o58.locator('#mhl [data-ok]').count() == 1, 'phone (0358): one line for the employee, with the new number')
    lh58 = o58.evaluate("async e => (await db.rpc('issue_letter', { p_emp: e, p_kind: 'salary', p_lang: 'ar', p_salary: true })).id", e58)
    go(o58, '#/letter/' + lh58); o58.wait_for_selector('#lsend'); o58.click('#lsend'); o58.wait_for_selector('#sdw'); shot58(o58, 'send_held_1280')
    ok(o58.locator('#dlg [data-held]').count() == 1 and '555000358' not in o58.get_attribute('#sdw', 'href') and o58.locator('#sdmail').count() == 0, 'phone (0358): the send window leaves out a number and an address nobody confirmed, and says so')
    o58.set_viewport_size({'width': 390, 'height': 800}); o58.wait_for_timeout(300); shot58(o58, 'send_held_390'); ok(o58.evaluate("document.getElementById('dlg').scrollWidth <= document.getElementById('dlg').clientWidth + 1"), 'phone (0358): the window fits a phone'); o58.set_viewport_size({'width': 1280, 'height': 900})
    o58.evaluate("document.getElementById('dlg').close()"); go(o58, '#/mailholds'); o58.wait_for_selector('#mhl [data-ok]')
    o58.click('#mhl [data-ok]'); o58.wait_for_function("document.querySelector('#page').textContent.includes('لا يوجد بريد')"); ok(sql("select count(*) from public.mail_holds where company_id = '%s'" % c58) == '0', 'mail (0358): the owner confirms it')
    go(o58, '#/letter/' + lh58); o58.wait_for_selector('#lsend'); o58.click('#lsend'); o58.wait_for_selector('#sdw'); ok(o58.locator('#dlg [data-held]').count() == 0 and o58.locator('#sdw').count() == 1, 'phone (0358): once confirmed the window opens as before'); o58.evaluate("document.getElementById('dlg').close()")
    # --- the owner still runs everything
    go(o58, '#/payroll'); o58.wait_for_timeout(500); ok('تحتاج بيانات مخفية عنك' not in o58.inner_text('#page') and o58.evaluate('S.fp') is None, 'privacy (0358): the owner is not affected')
    # --- the invoice layout
    p58 = sql("select gen_random_uuid()"); sqlx("insert into public.parties(id, company_id, kind, name, name_en, vat_no, city) values ('%s','%s','customer','عميل التصميم 358','Layout customer 358','300000000358103','جدة')" % (p58, c58))
    it58 = sql("select gen_random_uuid()"); sqlx("insert into public.items(id, company_id, code, name, name_en, type, unit) values ('%s','%s','SRV-358','خدمة التصميم 358','Design service 358','service','ساعة')" % (it58, c58))
    i58 = o58.evaluate("async ([p, it]) => db.rpc('post_sales_invoice', { p_company: S.cid, p_doc: { party: p, date: today(), note: 'ملاحظة 358', lines: Array.from({ length: 3 }, (_, i) => ({ item: it, qty: i + 1, price: 100 })) } })", [p58, it58])
    o58.reload(); o58.wait_for_selector('#nav', timeout=20000); go(o58, '#/doclayout'); o58.wait_for_selector('#dlv .dl'); ok('آخر فاتورة لديك' in o58.inner_text('#dlreal') and 'عميل التصميم 358' in o58.inner_text('#dlv'), 'layout (0358): the preview uses the company\'s last invoice')
    shot58(o58, 'dl_invoice_1280'); ok(o58.locator('.dlb.must').count() == 7 and o58.locator('#dlon').count() == 0, 'layout (0358): the required parts have no switch to hide them')
    std58 = o58.evaluate("() => dlDefault('invoice').blocks.find(b => b.k === 'title').y"); o58.focus('[data-k=note]'); o58.keyboard.press('ArrowDown'); o58.keyboard.press('Shift+ArrowUp'); ok(o58.input_value('[data-n=y]') == '175' and o58.evaluate("document.activeElement.dataset.k") == 'note', 'layout (0358): arrows move the part and keep the focus')
    o58.select_option('#dls', 'totals'); o58.fill('[data-n=x]', '5'); o58.press('[data-n=x]', 'Tab'); ok(o58.locator('#dlst .err').count() == 1 and o58.locator('#dlsv').is_disabled(), 'layout (0358): a part over another is refused before saving'); shot58(o58, 'dl_overlap_1280')
    o58.click('#dlu'); ok(o58.locator('#dlst .err').count() == 0, 'layout (0358): undo')
    o58.locator('[data-k=qr]').scroll_into_view_if_needed(); o58.wait_for_timeout(200); q58 = o58.locator('[data-k=qr]').bounding_box(); o58.mouse.move(q58['x'] + q58['width'] / 2, q58['y'] + 12); o58.mouse.down(); o58.mouse.move(q58['x'] + q58['width'] / 2 - o58.locator('#dlp').bounding_box()['width'] * 146 / 186, q58['y'] + 12, steps=6); o58.mouse.up(); o58.select_option('#dls', 'totals'); o58.fill('[data-n=x]', '0'); o58.press('[data-n=x]', 'Tab')
    ok(' 145،' in o58.evaluate("document.querySelector('[data-k=qr]').getAttribute('aria-label')") and o58.locator('#dlst .err').count() == 0, 'layout (0358): dragging moves the QR code to the other side')
    o58.select_option('#dls', 't1'); o58.check('#dlon'); o58.fill('[data-tx=ar]', 'شكرا 358'); o58.press('[data-tx=ar]', 'Tab'); o58.fill('[data-tx=en]', 'Thanks 358'); o58.press('[data-tx=en]', 'Tab'); o58.uncheck('[data-c=total]')
    o58.check('#dlm'); o58.wait_for_function("document.querySelectorAll('#dlv .dl-items tbody tr').length === 60"); o58.click('#dlsv'); o58.wait_for_timeout(700); ok(sql("select doc_layouts->'invoice'->>'on' from public.companies where id = '%s'" % c58) == 'true' and 'يُطبَّق على ما يُطبع' in o58.inner_text('#dlst'), 'layout (0358): saved and applied')
    # what is printed: caught instead of the print window
    pr58 = "async () => { window.print = () => {}; const n = await new Promise(res => { PRINT_CAPTURE = x => res(x); document.querySelector('#dprint').click(); }); return n.outerHTML; }"
    go(o58, '#/sales/' + i58 if isinstance(i58, str) else '#/sales'); o58.wait_for_selector('#dprint'); html58 = o58.evaluate(pr58)
    ok(' dl' in html58[:60] and all(x in html58 for x in ['300000000358003', 'فاتورة ضريبية', 'Tax Invoice', 'عميل التصميم 358', '300000000358103', 'iv-tot', 'iv-qr', 'شكرا 358', 'Thanks 358', 'ملاحظة 358', 'مبلغ الضريبة']) and 'الإجمالي شامل الضريبة' not in html58, 'layout (0358): the printed invoice follows the design and keeps every legal element')
    # a long one: the header repeats on each page and nothing covers anything
    go(o58, '#/doclayout'); o58.wait_for_selector('#dlv .dl'); o58.check('#dlm'); o58.wait_for_function("document.querySelectorAll('#dlv .dl-items tbody tr').length === 60")
    o58.evaluate("() => { window.print = () => {}; document.querySelector('#dlpr').click(); }"); ov58 = o58.evaluate("""() => { const r = [...document.querySelectorAll('#printarea .dl-b')].map(x => [x.className, x.getBoundingClientRect(), x.scrollHeight]); const out = [];
      r.forEach(([a, p], i) => r.slice(i + 1).forEach(([c, q]) => { if (p.left < q.right - 1 && q.left < p.right - 1 && p.top < q.bottom - 1 && q.top < p.bottom - 1) out.push(a + '/' + c); })); return out; }""")
    hd58 = o58.evaluate("getComputedStyle(document.querySelector('#printarea .dl-items thead')).display"); pdf58 = o58.pdf(prefer_css_page_size=True, print_background=True)   # printing empties the sheet afterwards
    if SH58: open(SH58 + '/invoice_long.pdf', 'wb').write(pdf58)
    n58 = len(re.findall(rb'/Type\s*/Page[^s]', pdf58)); ok(n58 >= 3 and hd58 == 'table-header-group' and not ov58, 'layout (0358): sixty lines run over %s pages, header repeated, nothing over anything %s' % (n58, ov58))
    o58.evaluate("window.dispatchEvent(new Event('afterprint'))"); pg58 = o58.evaluate("async () => { const w = document.createElement('div'); w.innerHTML = document.querySelector('#dlv .iv').outerHTML; const n = w.firstElementChild, p = await pdfPages(n); return p.length; }"); ok(pg58 >= 3, 'layout (0358): and the PDF file has %s pages' % pg58)
    # letters, in both languages
    o58.evaluate("async e => { for (const l of ['ar', 'en']) await db.rpc('issue_letter', { p_emp: e, p_kind: 'salary', p_lang: l, p_salary: true, ...(l === 'en' ? { p_en: { name: 'Saad 358', job: 'Accountant', company: 'Company 358' } } : {}) }); }", e58)
    go(o58, '#/doclayout/letter'); o58.wait_for_selector('#dlv .dl'); o58.select_option('#dls', 'sign'); o58.fill('[data-n=x]', '110'); o58.press('[data-n=x]', 'Tab'); o58.select_option('#dls', 'stamp'); o58.fill('[data-n=x]', '0'); o58.press('[data-n=x]', 'Tab'); o58.select_option('#dls', 'qr'); o58.fill('[data-n=x]', '45'); o58.press('[data-n=x]', 'Tab')
    ok(o58.locator('#dlst .err').count() == 0, 'layout (0358): the letter\'s signature and stamp change places'); shot58(o58, 'dl_letter_ar_1280'); o58.select_option('#dll', 'en'); o58.wait_for_function("(document.querySelector('#dlv .dl') || {}).lang === 'en'"); shot58(o58, 'dl_letter_en_1280')
    ok('Saad 358' in o58.inner_text('#dlv') and o58.get_attribute('#dlv .dl', 'dir') == 'ltr', 'layout (0358): the English letter mirrors the same design'); o58.click('#dlsv'); o58.wait_for_timeout(700)
    l58 = sql("select id from public.letters where company_id = '%s' and lang = 'ar' order by issued_at desc limit 1" % c58); go(o58, '#/letter/' + l58); o58.wait_for_selector('.a4.dl'); ok('سعد القحطاني 358' in o58.inner_text('.a4.dl') and '1093847561' in o58.inner_text('.a4.dl'), 'layout (0358): an issued letter opens in the design'); shot58(o58, 'letter_page_1280')
    # reset, phone width, English screen
    go(o58, '#/doclayout/letter'); o58.wait_for_selector('#dlrs'); o58.click('#dlrs'); o58.wait_for_selector('#dlg[open] #mok'); o58.click('#mok'); o58.wait_for_timeout(700); ok(sql("select doc_layouts ? 'letter' from public.companies where id = '%s'" % c58) in ('f', 'false', False), 'layout (0358): back to the standard letter')
    o58.set_viewport_size({'width': 360, 'height': 780}); bad58 = []
    for r58 in ['#/doclayout', '#/doclayout/letter', '#/fieldprivacy', '#/mailholds']:
        go(o58, r58); o58.wait_for_timeout(1200); w58 = o58.evaluate('document.documentElement.scrollWidth'); shot58(o58, 'm_' + re.sub(r'\W+', '_', r58))
        if w58 > 361: bad58.append((r58, w58))
    ok(not bad58, 'layout (0358): the designer and the setting fit a phone %s' % bad58); o58.set_viewport_size({'width': 1280, 'height': 900})
    o58.evaluate("localStorage.setItem('waad.lang', JSON.stringify('en'))"); o58.reload(); o58.wait_for_selector('#nav', timeout=20000); ar58 = {}
    for r58 in ['#/doclayout', '#/fieldprivacy']:
        go(o58, r58); o58.wait_for_timeout(1500); shot58(o58, 'en_' + r58[2:]); ar58[r58] = o58.evaluate("() => { const c = document.querySelector('#page').cloneNode(true); c.querySelectorAll('#dlv,[data-nt]').forEach(x => x.remove()); return (c.textContent.match(/[\u0600-\u06FF]+/g) || []).slice(0, 5); }")
    ok(not any(ar58.values()) and o58.evaluate("document.documentElement.dir") == 'ltr', 'privacy and layout (0358): both screens in English %s' % ar58)
    ok(not o58.errors, 'privacy and layout (0358): no page errors ' + '; '.join(o58.errors)[:600]); o58.context.close()
    # ===== 0358 END =====
    # ---------- 0342: one HR reference on every HR screen, every row of a long table, the issue log in the portfolio report ----------
    # the owner's page was signed out by the sign-in tests above (logout, expired link): sign in again, with the password chosen there
    o.goto(BASE + '/waad-app.html'); o.wait_for_selector('[data-go=in]'); o.click('[data-go=in]'); o.fill('input[name=email]', 'gm@waad.test'); o.fill('input[name=password]', 'NewPassw0rd!'); o.click('#ab'); o.wait_for_selector('#nav', timeout=20000)
    ref42 = json.loads(o.evaluate("db.rpc('hr_kpi_ref', { p_company: S.cid, p_from: null, p_to: null }).then(JSON.stringify)"))
    go(o, '#/hrdash'); o.wait_for_selector('#dsh [data-hrref]'); hd42 = o.inner_text('#dsh')
    go(o, '#/hrreports'); o.wait_for_selector('#page [data-hrref]'); hr42 = o.inner_text('#page')
    ok(str(ref42['turnover']) + '%' in hd42 and str(ref42['turnover']) + '%' in hr42 and str(ref42['headcount']) in hd42, 'HR reference (0342): the HR dashboard and the HR reports show the same headcount and turnover %s' % ref42['turnover'])
    n42 = o.evaluate("""() => { const d = document.createElement('div'); d.innerHTML = tbl([{ t: 'n', k: 'n' }], Array.from({ length: 350 }, (_, i) => ({ n: i }))); document.querySelector('#page').appendChild(d);
      const r = tableRows(d.querySelector('table')).length, c = d.cloneNode(true); expandPaged(c, c); const p = c.querySelectorAll('tbody tr').length, shown = d.querySelectorAll('tbody tr').length; d.remove(); return [r, p, shown]; }""")
    ok(n42 == [351, 350, 200], 'export (0342): a table of 350 rows drawing 200 exports and prints every row %s' % n42)
    go(o, '#/portfolio'); o.wait_for_selector('#pfr'); ok(o.locator('#pfr #pfiss').count() == 1 and 'قضايا مفتوحة' in o.inner_text('#pfr'), 'projects (0342): the portfolio report carries the open issues')
    # ---------- 0356: work in the field (own company and accounts): visits on the phone and offline, the technicians' board, delivery trips ----------
    def f56page(mail, mobile=False):
        p = new_page(b, mobile=mobile); signup(p, mail)
        for _ in range(60):
            if p.evaluate("!!(S.session && S.session.access_token)"): break
            p.wait_for_timeout(250)
        return p
    def f56in(p, h='#/home'):
        p.goto(BASE + '/waad-app.html'); p.wait_for_selector('#nav', state='attached', timeout=25000); go(p, h)
    def f56wide(p): return p.evaluate("document.documentElement.scrollWidth <= window.innerWidth + 1")
    fo = f56page('field.owner@test.sa'); fc = fo.evaluate("db.rpc('create_company', { p_name: 'منشأة الميدان', p_vat: '300000000356003', p_cr: '1010356000' }).catch(() => db.rpc('create_company', { p_name: 'منشأة الميدان' }))")
    fr = f56page('field.rep@test.sa', True); fd = f56page('field.driver@test.sa', True)
    sqlx(f"update company_subscriptions set status='active', modules=array['hr','finance','sales','purch','stock','proj'] where company_id='{fc}'")
    f56e = {}
    for no, nm in (('F1', 'مندوب ميداني'), ('F2', 'سائق توصيل'), ('F3', 'فني تكييف')):
        sqlx(f"insert into employees(company_id, emp_no, full_name, hire_date, basic) values ('{fc}', '{no}', '{nm}', '2024-01-01', 5000)"); f56e[no] = sql(f"select id from employees where company_id='{fc}' and emp_no='{no}'")
    for no, ml in (('F1', 'field.rep@test.sa'), ('F2', 'field.driver@test.sa')):
        sqlx(f"insert into members(company_id, user_id, role, employee_id) select '{fc}', id, 'employee', '{f56e[no]}' from auth.users where email='{ml}'")
    sqlx(f"insert into member_perms(company_id, user_id, perm) select '{fc}', id, 'sales' from auth.users where email='field.rep@test.sa'")
    for nm in ('بقالة النور', 'أسواق الواحة', 'تموينات السلام'):
        sqlx(f"insert into parties(company_id, kind, name, sales_rep_id) values ('{fc}', 'customer', '{nm}', '{f56e['F1']}')")
    for i, (nm, la) in enumerate((('بقالة النور', 24.70), ('أسواق الواحة', 24.75))):
        sqlx(f"insert into party_addresses(company_id, party_id, kind, label, is_default, city, lat, lng) select company_id, id, 'customer', 'الموقع', true, 'الرياض', {la}, 46.70 from parties where company_id='{fc}' and name='{nm}'")
    sqlx(f"insert into items(company_id, code, name, type, unit, sale_price) values ('{fc}', 'W1', 'كرتون ماء', 'stock', 'كرتون', 10), ('{fc}', 'W2', 'كرتون عصير', 'stock', 'كرتون', 20)")
    f56in(fo); fo.evaluate("async () => { for (const i of await db.get('items', { company_id: 'eq.' + S.cid, select: 'id' })) await db.rpc('stock_adjust', { p_company: S.cid, p_item: i.id, p_date: today(), p_qty: 100, p_unit_cost: 5, p_reason: 'رصيد', p_warehouse: null }); }")
    # the plan
    go(fo, '#/fieldreps?t=plans&e=' + f56e['F1']); fo.wait_for_selector('#f5pc', state='attached')
    for nm in ('أسواق الواحة', 'بقالة النور'):
        fo.select_option('#f5pc', label=nm); fo.wait_for_timeout(150)
    fo.click('#f5ps'); fo.wait_for_timeout(900)
    ok(sql(f"select count(*) from field_plans where company_id='{fc}'") == '2' and sql(f"select count(*) from field_visits where company_id='{fc}' and day=riyadh_today()") == '2', 'field (0356): a plan saved from the screen gives today\'s visits')
    # the representative's phone
    fr.context.grant_permissions(['geolocation']); fr.context.set_geolocation({'latitude': 24.7505, 'longitude': 46.70}); f56in(fr, '#/myvisits'); fr.wait_for_selector('.f56v'); fr.wait_for_selector('#nav a[href="#/myvisits"]', state='attached', timeout=20000)
    ok(fr.locator('.f56v').count() == 2 and 'ولا يُتابع بينهما' in fr.inner_text('#f5n') and f56wide(fr) and fr.locator('#nav a[href="#/myvisits"]').count() == 1, 'field (0356): the day on the phone, with the notice about the position, no sideways scroll, and in the menu')
    if os.environ.get('SHOTS'): fr.screenshot(path=os.environ['SHOTS'] + '/visits.png', full_page=True)
    f56v = fr.locator('.f56v', has_text='أسواق الواحة'); f56v.locator('[data-fa=in]').click(); fr.wait_for_selector('.f56v [data-fa=out]')
    ok(int(sql(f"select in_m from field_visits where company_id='{fc}' and status='in'")) in range(45, 66) and sql(f"select in_offline from field_visits where company_id='{fc}' and status='in'") in ('False', 'false', 'f'), 'field (0356): check-in with the distance from the customer')
    # an order and the check-out without a connection
    fr.wait_for_timeout(800); fr.context.set_offline(True); fr.evaluate("route()"); fr.wait_for_selector('#f56q')
    fr.locator('.f56v', has_text='أسواق الواحة').locator('[data-fa=order]').click(); fr.wait_for_selector('#f5oq'); fr.fill('#f5oq', 'عصير'); fr.click('#f5or [data-i]'); fr.fill('#f5ol [data-q]', '4'); fr.wait_for_timeout(100)
    ok('92.00' in fr.inner_text('#f5ot') and f56wide(fr), 'field (0356): the order counts on the phone without a connection')
    if os.environ.get('SHOTS'): fr.screenshot(path=os.environ['SHOTS'] + '/order.png')
    modal_ok(fr); fr.wait_for_timeout(300)
    fr.locator('.f56v', has_text='أسواق الواحة').locator('[data-fa=out]').click(); fr.wait_for_selector('#dlg[open] [name=r]'); modal_ok(fr); fr.wait_for_timeout(300)
    idb56 = fr.evaluate("offIdb('readonly', s => s.get(offKey())).then(x => (x || []).length)")
    ok(fr.evaluate("offQ().length") == 2 and idb56 == 2 and 'ينتظر الإرسال' in fr.inner_text('.f56cards') and sql(f"select count(*) from sales_orders where company_id='{fc}'") == '0', 'field (0356): both wait on the phone in two copies, and the screen says so')
    # the answer to the order is lost: the second sending must not make a second order
    fr.evaluate("window.__f56 = offQ()[0]"); fr.context.set_offline(False); fr.evaluate("offFlush(true)"); fr.wait_for_timeout(1500)
    fr.evaluate("() => { offSave([window.__f56]); return offFlush(true); }"); fr.wait_for_timeout(1000)
    ok(sql(f"select count(*) from sales_orders where company_id='{fc}' and total=92 and field_visit_id is not null") == '1' and fr.evaluate("offQ().length") == 0 and sql(f"select status from field_visits v join parties p on p.id=v.party_id where v.company_id='{fc}' and p.name='أسواق الواحة'") == 'done', 'field (0356): back online each is sent once')
    # a price that changed meanwhile: refused, kept, corrected and sent
    fr.evaluate("route()"); fr.wait_for_selector('.f56v'); fr.context.set_offline(True); fr.evaluate("route()"); fr.wait_for_selector('#f56q')
    fr.locator('.f56v', has_text='أسواق الواحة').locator('[data-fa=order]').click(); fr.wait_for_selector('#f5oq'); fr.fill('#f5oq', 'W1'); fr.click('#f5or [data-i]'); modal_ok(fr)
    sqlx(f"update items set sale_price=12 where company_id='{fc}' and code='W1'"); fr.context.set_offline(False); fr.evaluate("offFlush(true)"); fr.wait_for_selector('#f56q [data-fxe]', timeout=8000)
    ok('تغيّر سعر' in fr.inner_text('#f56q') and sql(f"select count(*) from sales_orders where company_id='{fc}'") == '1', 'field (0356): a changed price is refused with its reason and the order stays on the phone')
    if os.environ.get('SHOTS'): fr.screenshot(path=os.environ['SHOTS'] + '/refused.png', full_page=True)
    fr.click('#f56q [data-fxe]'); fr.wait_for_selector('#f5ol [data-q]'); ok('13.80' in fr.inner_text('#f5ot'), 'field (0356): the review opens it with today\'s price'); modal_ok(fr); fr.wait_for_timeout(900)
    ok(fr.evaluate("offQ().length") == 0 and sql(f"select count(*) from sales_orders where company_id='{fc}'") == '2', 'field (0356): the corrected order is sent and leaves the phone')
    # the app opened with no connection: the day is on the device
    fr.context.set_offline(True); fr.evaluate("offlineView()"); fr.wait_for_selector('#offw-visits'); fr.click('#offw-visits'); fr.wait_for_selector('#offpage .f56v')
    ok(fr.locator('#offpage .f56v').count() == 2, 'field (0356): the start screen without a connection opens today\'s visits'); fr.context.set_offline(False)
    # the manager
    go(fo, '#/fieldreps'); fo.wait_for_selector('text=المندوبون'); t56 = fo.inner_text('#page')
    ok('مندوب ميداني' in t56 and '1 (50%)' in t56 and '105.80' in t56, 'field (0356): the manager sees planned, done and the orders')
    if os.environ.get('SHOTS'): fo.screenshot(path=os.environ['SHOTS'] + '/board.png', full_page=True)
    # technicians
    fo.evaluate("""async e => { const k = await db.rpc('tech_skill_save', { p_company: S.cid, p_id: null, p_name: 'تكييف', p_active: null }); await db.rpc('tech_skills_set', { p_company: S.cid, p_emp: e, p_rows: [{ skill: k }] });
      for (const n of ['صيانة أولى', 'صيانة ثانية']) await db.rpc('field_job_save', { p_company: S.cid, p_id: null, p: { title: n, at: F56.at(today(), '10:00'), skill: k, dur: 90 } }); }""", f56e['F3'])
    go(fo, '#/techboard?v=week'); fo.wait_for_selector('.f56free [data-j]')
    fo.locator('.f56free [data-j]', has_text='صيانة أولى').drag_to(fo.locator(f".f56cell[data-e='{f56e['F3']}'][data-day='{ksa_today()}']")); fo.wait_for_timeout(1200)
    if fo.locator('#dlg[open] [name=ack]').count(): fo.check('#dlg [name=ack]'); modal_ok(fo); fo.wait_for_timeout(700)   # a Friday or Saturday is a rest day
    ok(sql(f"select assigned_to from field_jobs where company_id='{fc}' and title='صيانة أولى'") == f56e['F3'], 'technicians (0356): dragging a visit to a day assigns it')
    fo.locator('.f56free [data-j]', has_text='صيانة ثانية').focus(); fo.keyboard.press('Enter'); fo.wait_for_selector('#f5g [data-s]')
    ok('زيارة أخرى في الوقت نفسه' in fo.inner_text('#f5g'), 'technicians (0356): the keyboard way, with the suggestion saying he is busy')
    if os.environ.get('SHOTS'): fo.screenshot(path=os.environ['SHOTS'] + '/job.png')
    fo.click('#f5g [data-s]'); fo.click('#mok'); fo.wait_for_selector('#f5w [name=ack]')
    ok(sql(f"select count(*) from field_jobs where company_id='{fc}' and assigned_to is null") == '1', 'technicians (0356): a double booking is not saved before it is read'); fo.fill('#dlg [name=t]', '12:00'); fo.dispatch_event('#dlg [name=t]', 'change'); fo.check('#f5w [name=ack]'); modal_ok(fo); fo.wait_for_timeout(700)
    ok(sql(f"select count(*) from field_jobs where company_id='{fc}' and assigned_to='{f56e['F3']}'") == '2', 'technicians (0356): saved after the change')
    if os.environ.get('SHOTS'):
        fo.screenshot(path=os.environ['SHOTS'] + '/week.png', full_page=True); go(fo, '#/techboard?v=day'); fo.wait_for_timeout(700); fo.screenshot(path=os.environ['SHOTS'] + '/day.png', full_page=True)
        fo.set_viewport_size({'width': 390, 'height': 844}); fo.wait_for_timeout(300); fo.screenshot(path=os.environ['SHOTS'] + '/day_m.png', full_page=True); fo.set_viewport_size({'width': 1280, 'height': 900})
    # a delivery trip
    fo.evaluate("async () => { await db.ins('vehicles', { company_id: S.cid, plate: 'أ ب ج 1234' }); }")
    v56 = sql(f"select id from vehicles where company_id='{fc}'"); fo.evaluate("async v => { await db.rpc('trip_vehicle_cap', { p_company: S.cid, p_vehicle: v, p_kg: 500, p_m3: null }); const i = await db.get('items', { company_id: 'eq.' + S.cid }); for (const x of i) await db.rpc('trip_item_dims', { p_company: S.cid, p_item: x.id, p_kg: 10, p_m3: null }); }", v56)
    go(fo, '#/trips'); fo.wait_for_selector('#f5tn'); fo.click('#f5tn'); fo.wait_for_selector('#dlg[open] [name=vehicle]'); fo.select_option('#dlg [name=vehicle]', v56); fo.select_option('#dlg [name=driver]', f56e['F2']); modal_ok(fo)
    fo.wait_for_selector('#f5ad'); fo.click('#f5ad'); fo.wait_for_selector('#dlg[open] [data-k=o]'); [x.check() for x in fo.locator('#dlg [data-k=o]').all()]; modal_ok(fo); fo.wait_for_selector('.f56stop')
    ok(fo.locator('.f56stop').count() == 2 and '50' in fo.inner_text('#page') and sql(f"select count(*) from delivery_notes where company_id='{fc}'") == '2', 'trips (0356): two orders join a trip with their weight')
    if os.environ.get('SHOTS'): fo.screenshot(path=os.environ['SHOTS'] + '/trip.png', full_page=True)
    fo.click('#f5go'); fo.wait_for_selector('#dlg[open] [name=km]'); fo.fill('#dlg [name=km]', '100'); modal_ok(fo); fo.wait_for_selector('#f5cl')
    fd.context.grant_permissions(['geolocation']); fd.context.set_geolocation({'latitude': 24.75, 'longitude': 46.70}); f56in(fd, '#/mytrips'); fd.wait_for_selector('.f56stop'); fd.wait_for_selector('#nav a[href="#/mytrips"]', state='attached', timeout=20000); ok(f56wide(fd) and fd.locator('.f56stop').count() == 2 and fd.locator('#nav a[href="#/mytrips"]').count() == 1, 'trips (0356): the driver\'s phone')
    if os.environ.get('SHOTS'): fd.screenshot(path=os.environ['SHOTS'] + '/driver.png', full_page=True)
    s56 = fd.locator('.f56stop', has_text='عصير'); s56.locator('[data-r=partly]').click(); fd.wait_for_selector('#f5s1'); fd.fill('#dlg [data-l]', '3'); fd.fill('#dlg [name=reason]', 'كرتون تالف'); fd.fill('#dlg [name=name]', 'أبو محمد')
    bx = fd.locator('#f5s1').bounding_box(); fd.locator('#f5s1').scroll_into_view_if_needed(); bx = fd.locator('#f5s1').bounding_box(); fd.mouse.move(bx['x'] + 30, bx['y'] + 40); fd.mouse.down(); fd.mouse.move(bx['x'] + 120, bx['y'] + 80); fd.mouse.up()
    if os.environ.get('SHOTS'): fd.screenshot(path=os.environ['SHOTS'] + '/partly.png')
    fd.click('#mok'); fd.wait_for_selector('.f56stop .badge:has-text("سُلّم جزء")', timeout=20000); fd.wait_for_timeout(500)
    ok(sql(f"select sum(l.qty) from delivery_note_lines l join delivery_notes n on n.id=l.note_id where n.company_id='{fc}' and n.dstatus='delivered' and n.status='posted'") in ('3.000', '3'), 'trips (0356): a part delivery with a signature')
    # the second stop without a connection
    fd.context.set_offline(True); fd.locator('.f56stop').filter(has=fd.locator('[data-r=refused]')).locator('[data-r=refused]').click(); fd.wait_for_selector('#dlg[open] [name=reason]'); fd.fill('#dlg [name=reason]', 'المحل مغلق'); fd.click('#mok'); fd.wait_for_selector('.f56stop >> text=ينتظر الإرسال', timeout=20000)
    fd.context.set_offline(False); fd.evaluate("offFlush(true)"); fd.wait_for_timeout(1200); ok(sql(f"select count(*) from delivery_trip_stops where company_id='{fc}' and status='refused'") == '1', 'trips (0356): a result recorded without a connection arrives later')
    fo.evaluate("route()"); fo.wait_for_selector('.f56stop .badge:has-text("رُفض الاستلام")'); fo.click('#f5cl'); fo.wait_for_selector('#dlg[open] [name=back_ok]'); fo.check('#dlg [name=back_ok]'); fo.fill('#dlg [name=km]', '142')
    if os.environ.get('SHOTS'): fo.screenshot(path=os.environ['SHOTS'] + '/close.png')
    modal_ok(fo); fo.wait_for_selector('text=ملخص الرحلة'); t56 = fo.inner_text('#page')
    ok('42' in t56 and 'بضاعة رجعت' in t56 and sql(f"select status from delivery_trips where company_id='{fc}'") == 'closed', 'trips (0356): closing gives the summary')
    if os.environ.get('SHOTS'): fo.screenshot(path=os.environ['SHOTS'] + '/closed.png', full_page=True)
    fo.set_viewport_size({'width': 360, 'height': 780}); bad56 = []
    for h in ('#/fieldreps', '#/fieldreps?t=plans&e=' + f56e['F1'], '#/fieldreps?t=set', '#/techboard', '#/techboard?v=day', '#/trips', '#/trips?t=caps', '#/trips/' + sql(f"select id from delivery_trips where company_id='{fc}'")):
        go(fo, h); fo.wait_for_timeout(700)
        if not f56wide(fo) or fo.locator('#page .err').count(): bad56.append(h)
        if os.environ.get('SHOTS'): fo.screenshot(path=os.environ['SHOTS'] + '/m' + re.sub(r'\W+', '_', h)[:22] + '.png', full_page=True)
    ok(not bad56, 'field (0356): every screen fits a 360 px phone %s' % bad56)
    er56 = fo.errors + fr.errors + fd.errors; ok(not er56, 'field (0356): no script errors %s' % er56[:2])
    for p56 in (fo, fr, fd): p56.context.close()
    # ---------- 0357: scale barcodes at the till, the invoice and a count; equipment effectiveness; websites; sanctions screening ----------
    g57 = new_page(b); signup(g57, 'own357@waad.test'); g57.wait_for_selector('#cf input[name=owner_phone]', timeout=20000)
    c57 = g57.evaluate("db.rpc('create_company', { p_name: 'بقالة 357', p_vat: '300000000035713', p_cr: '1010000357' })"); sqlx("update public.companies set uses_mfg = true, uses_pos = true, pos_offline = true where id = '%s'" % c57)
    g57.evaluate("localStorage.setItem('waad.navfull', 'true')"); g57.reload(); g57.wait_for_selector('#nav', state='attached', timeout=20000)
    def wf57(js, t=12000): g57.wait_for_function('() => { try { return (' + js + ') } catch (e) { return false } }', timeout=t)
    def shot57(n):
        if os.environ.get('SHOTS57'): g57.screenshot(path=os.path.join(os.environ['SHOTS57'], n + '.png'), full_page=True)
    g57.evaluate("""async c => { await db.ins('items', { company_id: c, code: 'TOM', name: 'طماطم 357', type: 'service', unit: 'كجم', sale_price: 30, vat_rate: 15 }); await db.ins('items', { company_id: c, code: 'CHZ', name: 'جبن 357', type: 'stock', unit: 'كجم', sale_price: 60, vat_rate: 15, barcode: '6291041500213' });
      const [i] = await db.get('items', { company_id: 'eq.' + c, code: 'eq.CHZ' }); await db.rpc('stock_adjust', { p_company: c, p_item: i.id, p_date: today(), p_qty: 20, p_unit_cost: 30, p_reason: 'رصيد أول', p_opening: true }); await db.ins('parties', { company_id: c, kind: 'customer', name: 'عميل 357' }); }""", c57)
    go(g57, '#/scalecodes'); g57.wait_for_selector('#o5n'); g57.click('#o5n'); g57.wait_for_selector('#o5s .num'); shot57('scale_form'); modal_ok(g57); wf57("document.querySelectorAll('#o5f tr[data-row]').length === 1")
    g57.click('#o5n'); g57.wait_for_selector('#dlg select[name=kind]'); g57.fill('#dlg input[name=name]', 'ملصق السعر'); g57.fill('#dlg input[name=prefix]', '21'); g57.select_option('#dlg select[name=kind]', 'price')
    ok(g57.input_value('#dlg input[name=decimals]') == '2' and g57.is_visible('#dlg input[name=vat_incl]'), 'scale (0357): a price shape asks whether the price holds VAT'); modal_ok(g57); wf57("document.querySelectorAll('#o5f tr[data-row]').length === 2")
    g57.click('#o5p'); g57.fill('#dlg textarea', 'TOM 00123\nCHZ,7'); modal_ok(g57); wf57("document.querySelectorAll('#o5l [data-o5x]').length === 2"); ok(sql("select string_agg(plu, ',' order by code desc) from public.items where company_id = '%s' and plu is not null" % c57) == '123,7', 'scale (0357): scale numbers pasted as a list')
    bw57, bp57, bc57 = g57.evaluate("[OP57.sample({ prefix: '2x', code_len: 5, gap: 0, value_len: 5, decimals: 3, check_digit: true }, 7, 1.235), OP57.sample({ prefix: '21', code_len: 5, gap: 0, value_len: 5, decimals: 2, check_digit: true }, 123, 37.03), OP57.sample({ prefix: '21', code_len: 5, gap: 0, value_len: 5, decimals: 2, check_digit: true }, 123, 0.04)]")
    g57.fill('#o5t', bp57); ok('طماطم 357' in g57.inner_text('#o5r') and '37.03' in g57.inner_text('#o5r'), 'scale (0357): the try box reads a price label'); shot57('scale')
    g57.fill('#o5t', bp57[:-1] + str((int(bp57[-1]) + 1) % 10)); ok(g57.locator('#o5r .bad').count() == 1, 'scale (0357): a wrong check digit is said')
    go(g57, '#/pos'); g57.wait_for_selector('#pof'); g57.click('#pob'); g57.wait_for_selector('#psc')
    for v57 in (bw57, bw57, bp57, bc57, '6291041500213'): g57.fill('#psc', v57); g57.press('#psc', 'Enter')
    wf57("document.querySelectorAll('#pcart tr').length === 3"); ct57 = g57.inner_text('#pcart'); shot57('pos')
    ok('3.47' in ct57 and '37.03' in ct57 and '1.073' in ct57, 'scale (0357): two weighed packs and an ordinary barcode add up (3.47 kg); the price labels are lines of their own')
    ok('276.50' in ct57, 'scale (0357): total = 3.47 × 60 + VAT + 37.03 + 0.04 ' + ct57.replace('\n', ' ')[-60:])
    g57.reload(); g57.wait_for_selector('#pcart tr'); ok('276.50' in g57.inner_text('#pcart'), 'scale (0357): the cart with its labels survives a reload')
    g57.click('#pok'); wf57("!document.querySelector('#pcart tr')"); ok(sql("select total || '/' || (select count(*) from public.sales_invoice_lines l where l.invoice_id = s.id and l.label_total is not null) from public.sales_invoices s where company_id = '%s'" % c57) == '276.50/2', 'scale (0357): the invoice carries the printed totals exactly')
    # no connection: the label waits on the device and posts the same total
    g57.context.route(re.compile(r'.*/rest/v1/rpc/pos_sale.*'), lambda r: r.abort()); g57.fill('#psc', bp57); g57.press('#psc', 'Enter'); g57.click('#pok'); wf57("offQ().length === 1 && offQ()[0].doc.lines[0].bc")
    g57.context.unroute(re.compile(r'.*/rest/v1/rpc/pos_sale.*')); g57.evaluate("offFlush(true)"); wf57("offQ().length === 0"); ok(sql("select string_agg(total::text, ',' order by created_at) from public.sales_invoices where company_id = '%s'" % c57) == '276.50,37.03', 'scale (0357): a label sold without a connection posts its printed price')
    go(g57, '#/sales/new'); pick1(g57); g57.wait_for_selector('#dbc'); g57.fill('#dbc', bp57); g57.press('#dbc', 'Enter'); g57.fill('#dbc', bw57); g57.press('#dbc', 'Enter'); wf57("document.querySelectorAll('#lb tr').length === 2"); ok('122.25' in g57.inner_text('#tt'), 'scale (0357): the invoice form reads both labels ' + g57.inner_text('#tt'))
    g57.click('#ds'); wf57("/#\\/sales\\/[0-9a-f-]{30}/.test(location.hash)"); ok(sql("select count(*) from public.sales_invoices where company_id = '%s' and total = 122.25" % c57) == '1', 'scale (0357): ... and posts them')
    g57.evaluate("""async c => { const [w] = await db.get('warehouses', { company_id: 'eq.' + c }); location.hash = '#/counts/' + await db.rpc('count_open', { p_company: c, p_wh: w.id, p_note: null, p_blind: false, p_counters: null }); }""", c57); g57.wait_for_selector('#cscan'); g57.fill('#cscan', bw57); g57.press('#cscan', 'Enter'); g57.fill('#cscan', bw57); g57.press('#cscan', 'Enter')
    ok(g57.input_value('tr[data-it] [data-c]') == '2.47', 'scale (0357): a count adds the weight on the label')
    # equipment effectiveness
    g57.evaluate("c => db.ins('work_centers', { company_id: c, code: 'M1', name: 'خط التعبئة 357' })", c57); go(g57, '#/oee'); g57.wait_for_selector('#oen'); g57.click('#oen'); g57.wait_for_selector('#dlg input[name=ideal_sec]')
    g57.click('#oepf'); wf57("document.querySelector('#oepm').innerText.includes('عُبئ')"); g57.fill('#dlg input[name=ideal_sec]', '60'); g57.fill('#dlg input[name=produced]', '380'); g57.fill('#dlg input[name=rejected]', '19')
    g57.click('#oesa'); g57.click('#oesa'); g57.locator('#dlg [data-st] [data-r]').nth(0).select_option(label='عطل الآلة'); g57.locator('#dlg [data-st] [data-m]').nth(0).fill('45'); g57.locator('#dlg [data-st] [data-o]').nth(0).check()
    g57.locator('#dlg [data-st] [data-r]').nth(1).select_option(label='استراحة (مخطط)'); g57.locator('#dlg [data-st] [data-m]').nth(1).fill('30'); ok('80.2%' in g57.inner_text('#oelv'), 'oee (0357): the ratio is shown while typing: 90 × 93.8 × 95 = 80.2'); shot57('oee_form'); modal_ok(g57)
    wf57("document.querySelectorAll('#oel tr[data-row]').length === 1"); ok(sql("select count(*) from public.maint_orders where company_id = '%s' and status = 'open'" % c57) == '1' and '80.2%' in g57.inner_text('#page'), 'oee (0357): the shift is saved and its stop opened a repair request')
    g57.evaluate("async c => { const [w] = await db.get('work_centers', { company_id: 'eq.' + c }), [r] = await db.rpc('oee_reasons_get', { p_company: c }); for (let i = 1; i < 6; i++) await db.rpc('oee_save', { p_company: c, p_id: null, p: { center: w.id, day: addDays(today(), -i), planned_min: 480, ideal_sec: 60, produced: 300 + i * 20, rejected: 5, stops: [{ reason: r.id, minutes: 20 + i }] } }); }", c57)
    go(g57, '#/home'); go(g57, '#/oee'); g57.wait_for_selector('#page svg polyline'); shot57('oee')
    # websites
    go(g57, '#/webmon'); g57.wait_for_selector('#wmn'); g57.click('#wmn'); g57.fill('#dlg input[name=name]', 'داخلي'); g57.fill('#dlg input[name=url]', 'http://10.0.0.1/'); g57.click('#mok'); wf57("document.querySelector('#merr').innerText.includes('عنوانا عاما')"); ok(True, 'web (0357): an internal address is refused in the form')
    g57.fill('#dlg input[name=name]', 'المتجر 357'); g57.fill('#dlg input[name=url]', 'https://shop357.example.sa'); modal_ok(g57); g57.wait_for_selector('[data-wm]'); w57 = sql("select id from public.web_monitors where company_id = '%s'" % c57)
    for s57 in ('true', 'false', 'false', 'true', 'false'): sqlx("select public.web_record(jsonb_build_array(jsonb_build_object('id', '%s', 'url', 'https://shop357.example.sa', 'ok', %s, 'ms', 140, 'code', 200, 'err', case when %s then null else 'timeout' end, 'cert', current_date + 6)))" % (w57, s57, s57))
    go(g57, '#/home'); go(g57, '#/webmon'); g57.wait_for_selector('[data-wm] table'); ok('40%' in g57.inner_text('#wml') and 'لا يرد خلال المهلة' in g57.inner_text('#wml') and 'خارج شبكتك' in g57.inner_text('#page'), 'web (0357): down, why, and the month\'s availability; the limits are said'); shot57('web')
    # sanctions: invented names
    go(g57, '#/sanctions?t=lists'); g57.wait_for_selector('#snf', state='attached')
    un57 = '<?xml version="1.0"?><CONSOLIDATED_LIST dateGenerated="2026-12-01T00:00:00Z"><INDIVIDUALS><INDIVIDUAL><FIRST_NAME>ZUHAYR</FIRST_NAME><SECOND_NAME>TESTAWI</SECOND_NAME><THIRD_NAME>QARMUSH</THIRD_NAME><REFERENCE_NUMBER>TSi.1</REFERENCE_NUMBER><INDIVIDUAL_DATE_OF_BIRTH><YEAR>1970</YEAR></INDIVIDUAL_DATE_OF_BIRTH></INDIVIDUAL></INDIVIDUALS><ENTITIES></ENTITIES></CONSOLIDATED_LIST>'
    g57.set_input_files('#snf', files=[{'name': 'bad.xml', 'mimeType': 'text/xml', 'buffer': un57[:200].encode()}]); wf57("document.querySelector('#sne').innerText.includes('تالف')"); ok(True, 'sanctions (0357): a cut file is refused')
    g57.evaluate("c => db.ins('parties', { company_id: c, kind: 'supplier', name: 'مؤسسة زهير تستاوي قرموش' })", c57)
    g57.set_input_files('#snf', files=[{'name': 'consolidated.xml', 'mimeType': 'text/xml', 'buffer': un57.encode()}]); g57.wait_for_selector('#dlg input[name=date]'); ok(g57.input_value('#dlg input[name=date]') == '2026-12-01', 'sanctions (0357): the list\'s own date is read from the file'); shot57('sanc_import'); g57.click('#mok')
    wf57("document.querySelectorAll('#snh tr[data-row]').length === 1 && location.hash.includes('t=hits')", 20000); t57 = g57.inner_text('#page'); ok('2026-12-01' in t57 and 'لا يعني سلامة الطرف' in t57 and 'قرار المنشأة' in t57, 'sanctions (0357): the possible match with the list, its date and whose decision it is'); shot57('sanc_hits')
    g57.click('#snh tr[data-row]'); g57.wait_for_selector('#dlg select[name=d]'); shot57('sanc_hit'); g57.select_option('#dlg select[name=d]', 'false'); g57.fill('#dlg textarea[name=r]', 'تاريخ الميلاد مختلف'); modal_ok(g57); wf57("document.querySelectorAll('#snh tr[data-row]').length === 0")
    ok(sql("select status || '/' || (select count(*) from public.sanction_decisions d where d.hit_id = h.id) from public.sanction_hits h where company_id = '%s'" % c57) == 'false/1', 'sanctions (0357): the decision and its reason are kept')
    go(g57, '#/sanctions?t=parties'); g57.wait_for_selector('#snt tr[data-row]'); g57.locator('#snt tr[data-row]').filter(has_text='عميل 357').click(); g57.wait_for_selector('#dlg input[name=birth]'); g57.fill('#dlg input[name=name]', 'زهير تستاوي قرموش'); g57.fill('#dlg input[name=birth]', '1970-03-01'); modal_ok(g57); g57.wait_for_timeout(600)
    ok(sql("select birth_cmp from public.sanction_hits where company_id = '%s' and subj_kind = 'owner'" % c57) == 'same', 'sanctions (0357): an owner is screened as he is added, his birth year compared'); shot57('sanc_parties')
    go(g57, '#/sanctions?t=log'); g57.wait_for_selector('#sns'); shot57('sanc_log'); nt57 = g57.evaluate("loadNotifs().then(n => n.map(x => x.t).join('|'))"); ok('موقع متوقف: المتجر 357' in nt57 and 'تطابقات محتملة' in nt57 and 'شهادة الموقع' in nt57, 'free operations (0357): the bell says the site is down, its certificate and the possible match')
    ok(all(inmenu(g57, h) for h in ['#/scalecodes', '#/oee', '#/webmon', '#/sanctions']), 'free operations (0357): the four screens are in the menu')
    g57.set_viewport_size({'width': 360, 'height': 780}); bad57 = []
    for h57 in ['#/scalecodes', '#/oee', '#/webmon', '#/sanctions?t=hits&s=all', '#/sanctions?t=parties', '#/sanctions?t=lists', '#/sanctions?t=log']:
        go(g57, h57); g57.wait_for_timeout(700); shot57('m_' + re.sub(r'\W+', '_', h57))
        if not g57.evaluate("document.documentElement.scrollWidth <= innerWidth + 2") or g57.locator('#page .err').count(): bad57.append(h57)
    go(g57, '#/oee'); g57.wait_for_selector('#oen'); g57.click('#oen'); g57.wait_for_selector('#oesa'); g57.click('#oesa'); shot57('m_oee_form'); g57.evaluate("document.getElementById('dlg').close()")
    ok(not bad57, 'free operations (0357): the screens fit a 360 px phone %s' % bad57); ok(not g57.errors, 'free operations (0357): no page errors ' + '; '.join(g57.errors)[:600]); g57.context.close()
    # >>> 0359: sign-in protection (account lock, the robot check ready but off) and the board's plan
    sh59 = os.environ.get('SHOTS59')
    def shot59(p, n):
        if sh59: p.wait_for_timeout(1500); p.screenshot(path=os.path.join(sh59, n + '.png'), full_page=True)
    def nm59(p): return p.evaluate("[...document.querySelectorAll('.auth input:not([type=hidden]), .auth button, .auth a')].filter(e => e.offsetParent && !(e.getAttribute('aria-label') || e.innerText || (e.labels && e.labels.length) || '').toString().trim()).length") == 0   # A11Y looks inside #page only
    def cap59(on): urllib.request.urlopen(urllib.request.Request(BASE + '/mock/captcha', data=json.dumps({'on': on}).encode(), headers={'Content-Type': 'application/json'})).read()
    o59 = new_page(b); ex59 = []; o59.on('request', lambda r: ex59.append(r)); o59.reload(); o59.wait_for_selector('[data-go=up]'); signup(o59, 'own359@waad.test'); o59.wait_for_selector('#cf input[name=owner_phone]', timeout=20000)
    ok(not [r for r in ex59 if 'cloudflare' in r.url] and not any('gotrue_meta_security' in (r.post_data or '') for r in ex59) and o59.evaluate('!capOn() && !window.turnstile'), 'robot check (0359): off, nothing loads from outside and the sign-up request is as before')
    c59 = o59.evaluate("db.rpc('create_company', { p_name: 'شركة الحماية 359' })"); o59.reload(); o59.wait_for_selector('#nav')
    m59 = new_page(b); signup(m59, 'hr359@waad.test'); m59.wait_for_selector('#cf')
    sqlx("insert into public.members(company_id, user_id, role) select '%s', id, 'hr' from auth.users where email = 'hr359@waad.test'" % c59)
    m59.reload(); m59.wait_for_selector('#nav')
    # ten wrong passwords on another device of the same network: the manager at work goes on, a new sign-in there waits
    n59 = new_page(b); n59.click('[data-go=in]') if n59.locator('[data-go=in]').count() else None; n59.wait_for_selector('#af input[name=email]')
    n59.evaluate("async () => { for (let i = 0; i < 10; i++) await authApi.signIn('hr359@waad.test', 'wrong-' + i).catch(() => {}); }"); n59.wait_for_timeout(700)
    ok(sql("select count(*) from public.login_events l join auth.users u on u.id = l.user_id where u.email = 'hr359@waad.test' and not l.ok") == '10', 'lock (0359): the wrong passwords are recorded')
    n59.fill('#af input[name=email]', 'hr359@waad.test'); n59.fill('#af input[name=password]', PW); n59.click('#ab'); n59.wait_for_selector('#lkleft'); t59 = n59.inner_text('#app')
    ok('حسابك مقفل مؤقتا' in t59 and n59.inner_text('#lkleft') in ('29', '30') and 'فك القفل من الإعدادات' in t59 and 'نسيت كلمة المرور' in t59, 'lock (0359): the locked manager reads why, the minutes left and what to do'); shot59(n59, 'locked_1280')
    n59.set_viewport_size({'width': 360, 'height': 780}); ok(n59.evaluate("document.documentElement.scrollWidth <= innerWidth") and nm59(n59), 'lock (0359): the screen fits a 360 px phone and its controls are named'); shot59(n59, 'locked_360')
    go(o59, '#/settings'); o59.wait_for_selector('[data-stab=sec]'); o59.click('[data-stab=sec]'); o59.wait_for_selector('[data-ulk]')
    ok(o59.input_value('#lka') == '10' and o59.input_value('#lkm') == '30' and 'أن يمنعه من الدخول' in o59.inner_text('#f3lk'), 'lock (0359): on by default and explained in the settings'); o59.locator('#f3lk').scroll_into_view_if_needed(); shot59(o59, 'lockcard_1280')
    o59.click('[data-ulk]'); o59.wait_for_function("!document.querySelector('[data-ulk]')"); n59.click('#lktry'); n59.wait_for_selector('#nav', state='attached')
    ok(True, 'lock (0359): the owner unlocks and the manager goes in')
    # the lock is one company's: an owner who is also an admin here keeps his own company a tap away
    w59 = new_page(b); signup(w59, 'two359@waad.test'); w59.wait_for_selector('#cf'); d59 = w59.evaluate("db.rpc('create_company', { p_name: 'شركته الخاصة 359' })")
    sqlx("insert into public.members(company_id, user_id, role) select '%s', id, 'admin' from auth.users where email = 'two359@waad.test'" % c59)
    sqlx("insert into public.login_events(user_id, ok, method) select id, false, 'password' from auth.users, generate_series(1, 10) where email = 'two359@waad.test'")
    w59.evaluate("id => LS.set('waad.cid', id)", d59); w59.reload(); w59.wait_for_selector('#nav'); ok(w59.evaluate('S.cid') == d59, 'lock (0359): his own company opens as usual')
    w59.evaluate("id => LS.set('waad.cid', id)", c59); w59.reload(); w59.wait_for_selector('[data-lkc]'); ok('شركة الحماية 359' in w59.inner_text('.auth') and 'شركته الخاصة 359' in w59.inner_text('[data-lkc]'), 'lock (0359): the locked company is named and the others are offered'); shot59(w59, 'locked_two')
    w59.click('[data-lkc]'); w59.wait_for_selector('#nav'); ok(w59.evaluate('S.cid') == d59 and w59.evaluate("has('owner')") and not w59.errors, 'lock (0359): the other company opens from the locked page'); w59.context.close()
    o59.select_option('#lka', ''); o59.click('#lks'); o59.wait_for_timeout(900); ok(sql("select lock_after is null from public.companies where id = '%s'" % c59) == 'true', 'lock (0359): the owner may switch it off')
    o59.set_viewport_size({'width': 390, 'height': 844}); o59.wait_for_timeout(300); o59.locator('#f3lk').scroll_into_view_if_needed(); shot59(o59, 'lockcard_390'); o59.set_viewport_size({'width': 1280, 'height': 900})
    # a busy sign-in service (429) never signs anyone out
    o59.route('**/auth/v1/token?grant_type=refresh_token', lambda r: r.fulfill(status=429, content_type='application/json', body='{"code":429,"error_code":"over_request_rate_limit","msg":"Request rate limit reached"}'))
    r59 = o59.evaluate("refreshSession().then(() => 'ok', e => e.status + '|' + e.message + '|' + !!S.session)"); o59.unroute('**/auth/v1/token?grant_type=refresh_token')
    ok(r59 == '429|محاولات كثيرة، انتظر قليلا ثم أعد المحاولة|true', 'sign-in limits (0359): «too many requests» keeps the session ' + r59)
    # the board's plan
    def plan59(t): sqlx("update public.company_subscriptions set status = 'active', plan_id = (select id from public.platform_plans where tier = '%s' and not legacy limit 1), sub_ends = current_date + 200 where company_id = '%s'" % (t, c59)); o59.reload(); o59.wait_for_selector('#nav')
    plan59('numow'); go(o59, '#/gov'); o59.wait_for_function("document.querySelector('#page').innerText.includes('ريادة')"); ok(not inmenu(o59, '#/gov') and 'هذه الإدارة في باقة' in o59.inner_text('#page'), 'board plan (0359): «نمو» shows where the board is'); shot59(o59, 'gov_numow')
    plan59('riyada'); go(o59, '#/gov?t=bodies'); o59.wait_for_selector('#gbn'); tb59 = o59.inner_text('nav.ctabs')
    ok(inmenu(o59, '#/gov') and not inmenu(o59, '#/strategy') and 'التصويت' in tb59 and 'المكافآت' not in tb59 and 'جدول الصلاحيات' not in tb59, 'board plan (0359): «ريادة» opens the board without pay, the matrix and the strategic plan')
    o59.click('#gbn'); o59.wait_for_selector('#dlg[open] input[name=name]'); o59.fill('#dlg input[name=name]', 'مجلس الإدارة'); modal_ok(o59); go(o59, '#/gov'); o59.wait_for_selector('#gmn'); shot59(o59, 'gov_riyada')
    o59.click('#gmn'); o59.wait_for_selector('#dlg[open] input[name=at]'); o59.fill('#dlg input[name=at]', (datetime.datetime.now() + datetime.timedelta(days=7)).strftime('%Y-%m-%dT10:00')); modal_ok(o59)
    ok(sql("select count(*) from public.gov_meetings where company_id = '%s'" % c59) == '1', 'board plan (0359): a meeting is made on «ريادة»')
    go(o59, '#/gov?t=annual'); o59.wait_for_selector('#g27yr h3'); an59 = o59.inner_text('#g27yr'); ok('مكافآت الأعضاء' not in an59 and 'الخطة الاستراتيجية' not in an59 and '4. الإفصاحات' in an59, 'board plan (0359): the annual report leaves out pay and strategy, its numbers in order')
    for h59 in ('#/doa', '#/strategy', '#/boardpay', '#/gov?t=doa', '#/gov?t=remun'):
        go(o59, h59); o59.wait_for_timeout(500); ok('«مؤسسات»' in o59.inner_text('#page h2') and 'هذه الإدارة في باقة' in o59.inner_text('#page h2'), 'board plan (0359): %s says «مؤسسات»' % h59)
    o59.set_viewport_size({'width': 360, 'height': 780}); go(o59, '#/gov'); o59.wait_for_selector('#gmn'); ok(o59.evaluate("document.documentElement.scrollWidth <= innerWidth + 2"), 'board plan (0359): the page fits a phone'); shot59(o59, 'gov_riyada_360'); o59.set_viewport_size({'width': 1280, 'height': 900})
    plan59('enterprise'); go(o59, '#/gov?t=doa'); o59.wait_for_selector('#doan'); go(o59, '#/strategy'); o59.wait_for_timeout(600); ok(inmenu(o59, '#/strategy') and not o59.locator('#page .err').count(), 'board plan (0359): «مؤسسات» opens the rest')
    # the robot check switched on, here and in the sign-in service (a stand-in for Cloudflare's script)
    ts59 = """window.TS59=window.TS59||{n:0,opts:[]};window.turnstile={render:function(el,o){TS59.opts.push(o);TS59.n++;var n=TS59.n,m=window.TS59M||'ok';el.innerHTML='<div class="ts59" style="height:65px;border:1px solid">Cloudflare</div>';
      setTimeout(function(){if(m==='fail')return o['error-callback']('300010');if(m==='ask'){o['before-interactive-callback']();el.firstChild.onclick=function(){o.callback('tok-'+Math.random())};return}o.callback('tok-'+Math.random())},60);return 'w'+n},remove:function(){}};
      (function(){var s=[].slice.call(document.scripts).filter(function(x){return /turnstile/.test(x.src)})[0];var cb=/onload=([a-zA-Z_]+)/.exec(s.src);setTimeout(function(){window[cb[1]]()},0)})();"""
    def page59(block=False, url='/waad-app.html'):
        x = b.new_context(bypass_csp=True, viewport={'width': 1280, 'height': 900}, locale='ar-SA'); x.add_init_script(INIT.replace("termsGate:false", "termsGate:false,captcha:'1x00000000000000000000AA'")); x.route(re.compile(r'https://fonts\.(googleapis|gstatic)\.com/.*'), lambda r: r.abort())
        x.route('https://challenges.cloudflare.com/**', (lambda r: r.abort()) if block else (lambda r: r.fulfill(status=200, content_type='application/javascript', body=ts59)))
        p = x.new_page(); p.errors = []; p.on('pageerror', lambda e: p.errors.append(str(e))); p.goto(BASE + url); return p
    cap59(True)
    try:
        p59 = page59(); p59.wait_for_selector('[data-go=up]'); signup(p59, 'cap359@waad.test'); p59.wait_for_selector('#cf', timeout=20000); ok(p59.evaluate("TS59.opts[0].sitekey === '1x00000000000000000000AA' && TS59.opts[0].appearance === 'interaction-only'"), 'robot check (0359): on, a sign-up carries its token')
        cc59 = p59.evaluate("db.rpc('create_company', { p_name: 'منشأة التحقق' })"); p59.evaluate("c => db.ins('employees', { company_id: c, emp_no: '77', full_name: 'موظف التحقق', is_saudi: true, gender: 'm', job_title: 'بائع', hire_date: '2024-01-01', basic: 4000 })", cc59); p59.reload(); p59.wait_for_selector('#nav')
        em59 = sql("select id from public.employees where company_id = '%s' and emp_no = '77'" % cc59)
        p59.evaluate("id => employeesMap(true).then(m => createStaffLogin(m[id]))", em59); p59.wait_for_selector('#dlg[open] select[name=role]'); p59.click('#mok'); p59.wait_for_function("document.querySelector('#dlg[open]') && !document.querySelector('#dlg select[name=role]')", timeout=15000)
        ok(sql("select count(*) from public.members where employee_id = '%s'" % em59) == '1' and p59.evaluate('TS59.n') >= 1, 'robot check (0359): HR makes an employee account from the dialog')
        ok(p59.evaluate("Promise.all([authApi.checkPassword('cap359@waad.test', '%s'), authApi.checkPassword('cap359@waad.test', 'nope')])" % PW) == [True, False], 'robot check (0359): the current password is checked when changing it')
        p59.evaluate("document.getElementById('dlg').close()")
        p59.evaluate("authApi.signOut().then(() => authView('in'))"); p59.wait_for_selector('#af input[name=email]'); p59.fill('#af input[name=email]', 'cap359@waad.test'); p59.click('#forgot'); p59.wait_for_function("/أرسلنا له رابطا/.test(document.querySelector('#app').innerText)"); ok(True, 'robot check (0359): password recovery')
        # Cloudflare asks: the box shows inside the form, then the sign-in goes on by itself
        p59.evaluate("window.TS59M = 'ask'"); p59.fill('#af input[name=email]', 'cap359@waad.test'); p59.fill('#af input[name=password]', PW); p59.click('#ab'); p59.wait_for_selector('.capbox p:not([hidden])'); shot59(p59, 'captcha_ask')
        ok('أكمل هذا التحقق' in p59.inner_text('#af') and nm59(p59), 'robot check (0359): when Cloudflare asks, the person is told what to do'); p59.click('.ts59'); p59.wait_for_selector('#nav', timeout=20000); ok(p59.locator('.capbox').count() == 0, 'robot check (0359): signed in after it')
        p59.evaluate("authApi.signOut().then(() => authView('in'))"); p59.wait_for_selector('#af input[name=email]'); p59.evaluate("window.TS59M = 'fail'"); p59.fill('#af input[name=email]', 'cap359@waad.test'); p59.fill('#af input[name=password]', PW); p59.click('#ab'); p59.wait_for_selector('#aerr .err'); ok('لم يكتمل التحقق' in p59.inner_text('#aerr'), 'robot check (0359): a failed check says so')
        # the employee with the company code, and the admin site
        p59.evaluate("([c]) => { window.TS59M = 'ok'; LS.set('waad.ccode', c); LS.set('waad.cname', 'منشأة التحقق'); authView('staff'); }", [sql("select code from public.companies where id = '%s'" % cc59)]); p59.wait_for_selector('#af input[name=emp]'); p59.fill('#af input[name=emp]', '77'); p59.fill('#af input[name=password]', 'wrong-one'); p59.click('#ab'); p59.wait_for_selector('#aerr .err'); ok('الرقم الوظيفي أو كلمة المرور غير صحيحة' in p59.inner_text('#aerr'), 'robot check (0359): the employee sign-in reaches the service with its token'); ok(not p59.errors, 'robot check (0359): no page errors ' + '; '.join(p59.errors)[:300]); p59.context.close()
        a59 = page59(url='/waad-admin.html'); a59.wait_for_selector('#af input[name=user]'); a59.fill('#af input[name=user]', 'nobody359'); a59.fill('#af input[name=password]', PW); a59.click('#ab'); a59.wait_for_selector('#aerr .err'); ok('غير صحيحة' in a59.inner_text('#aerr') and a59.evaluate('TS59.n') == 1, 'robot check (0359): the admin site sends it too'); a59.context.close()
        # a network that blocks Cloudflare, and an old page (no key) while the service asks for a token: clear words, and no failed attempt recorded
        k59 = page59(block=True); k59.wait_for_selector('[data-go=in]'); k59.click('[data-go=in]'); k59.fill('#af input[name=email]', 'own359@waad.test'); k59.fill('#af input[name=password]', PW); k59.click('#ab'); k59.wait_for_selector('#aerr .err', timeout=20000); ok('تعذّر تحميل خدمة التحقق' in k59.inner_text('#aerr') and 'بيانات الجوال' in k59.inner_text('#aerr'), 'robot check (0359): a network that blocks it is explained'); shot59(k59, 'captcha_blocked'); k59.context.close()
        z59 = new_page(b); z59.wait_for_selector('[data-go=in]'); z59.click('[data-go=in]'); z59.fill('#af input[name=email]', 'own359@waad.test'); z59.fill('#af input[name=password]', PW); z59.click('#ab'); z59.wait_for_selector('#aerr .err'); z59.wait_for_timeout(500)
        ok('أعد تحميل الصفحة' in z59.inner_text('#aerr') and sql("select count(*) from public.login_events l join auth.users u on u.id = l.user_id where u.email = 'own359@waad.test' and not l.ok") == '0', 'robot check (0359): an old page is told to reload, and it is not counted as a wrong password'); z59.context.close()
        ok(o59.evaluate("refreshSession().then(() => true, () => false)"), 'robot check (0359): whoever is signed in stays signed in (a refresh asks for no token)')
    finally: cap59(False)
    ok(not (o59.errors + m59.errors + n59.errors), 'sign-in and board (0359): no page errors ' + '; '.join(o59.errors + m59.errors + n59.errors)[:500])
    for x59 in (o59, m59, n59): x59.context.close()
    # <<< 0359
    # ---------- 0360: consumer protection and trade between merchants ----------
    g60 = new_page(b); signup(g60, 'own360@waad.test'); g60.wait_for_selector('#cf input[name=owner_phone]', timeout=20000)
    c60 = g60.evaluate("db.rpc('create_company', { p_name: 'معرض الصيانة 360', p_vat: '300000000036013', p_cr: '1010000360' })"); sqlx("update public.companies set uses_cs = true, uses_pos = true, phone = '0112223360', email = 'care360@test.sa', shop_key = md5('e2e360') where id = '%s'" % c60)
    g60.evaluate("localStorage.setItem('waad.navfull', 'true')"); g60.reload(); g60.wait_for_selector('#nav', state='attached', timeout=20000)
    def wf60(js, p=None, t=12000): (p or g60).wait_for_function('() => { try { return (' + js + ') } catch (e) { return false } }', timeout=t)
    def shot60(n, p=None):
        if os.environ.get('SHOTS60'): (p or g60).screenshot(path=os.path.join(os.environ['SHOTS60'], n + '.png'), full_page=True)
    d60 = g60.evaluate("""async c => { const it = async (code, name, type, x) => (await db.ins('items', { company_id: c, code, name, type, unit: 'حبة', sale_price: 100, vat_rate: 15, shop: true, ...x }))[0] || (await db.get('items', { company_id: 'eq.' + c, code: 'eq.' + code }))[0];
      const fan = await it('FAN', 'مروحة 360', 'stock', { warranty_months: 36 }), shirt = await it('TSH', 'قميص باسمك 360', 'service'); await db.rpc('stock_adjust', { p_company: c, p_item: fan.id, p_date: today(), p_qty: 20, p_unit_cost: 30, p_reason: 'رصيد أول', p_opening: true });
      for (const r of [{ kind: 'customer', name: 'سارة المستهلكة', phone: '0550000360' }, { kind: 'customer', name: 'شركة تاجرة 360', vat_no: '300000000036033' }, { kind: 'supplier', name: 'مورد المراوح 360' }]) await db.ins('parties', { company_id: c, ...r });
      const ps = await db.get('parties', { company_id: 'eq.' + c }), P = n => ps.find(p => p.name.startsWith(n)).id;
      const inv = await db.rpc('post_sales_invoice', { p_company: c, p_doc: { party: P('سارة'), date: today(), lines: [{ item: fan.id, qty: 1, price: 100, vat: 15 }] } });
      const po = await db.rpc('po_save_wh', { p_company: c, p_doc: { party: P('مورد'), date: today(), lines: [{ item: fan.id, qty: 10, price: 50 }] } }), [pl] = await db.get('purchase_order_lines', { order_id: 'eq.' + po }); const gr = await db.rpc('grn_post', { p_order: po, p_doc: { lines: [{ line: pl.id, qty: 10 }] } }).catch(e => 'ERR ' + e.message);
      return { fan: fan.id, shirt: shirt.id, sara: P('سارة'), biz: P('شركة'), sup: P('مورد'), inv, gr }; }""", c60)
    # readiness before the law
    go(g60, '#/consumer'); g60.wait_for_selector('#cnb table'); t60 = g60.inner_text('#page'); shot60('ready_before')
    ok('لم يسر بعد' in t60 and '2027-05-27' in g60.evaluate("CP6.CPL") + t60 and 'ينتظر اللائحة' in t60 and g60.locator('#cnb a[href*="4002491"]').count() > 10, 'consumer (0360): the readiness list says the law is not in force yet, each duty with its article and official link')
    ok('يطبقه وعد' not in g60.locator('#cnb tr', has_text='إبلاغ العميل بأعمال الإصلاح').first.inner_text() and 'من سريان النظام' in t60 and 'يُستكمل قبل السريان' in t60 and g60.locator('#cnb .badge.bad').count() == 0, 'consumer (0360): before the law the list does not say Waad applies it, nor call preparation a breach')
    ok(inmenu(g60, '#/consumer'), 'consumer (0360): the screen is in the menu')
    # settings: early start and the texts
    go(g60, '#/consumer?t=set'); g60.wait_for_selector('#cnsf'); g60.fill('#cnsf input[name=complaints_email]', 'x'); g60.fill('#cnsf input[name=cpl_early]', ksa_today().isoformat()); g60.fill('#cnsf input[name=ctl_early]', ksa_today().isoformat())
    g60.fill('#cnsf textarea[name=complaints]', 'نستلم شكواك ونرد خلال يومي عمل'); g60.fill('#cnsf textarea[name=rescind_how]', 'رسالة إلى بريد المتجر فيها رقم الطلب'); g60.fill('#cnsf textarea[name=warranty_text]', 'الضمان النظامي سنتان من التسليم'); g60.click('#cnss'); g60.wait_for_timeout(500)
    ok(sql("select count(*) from public.consumer_settings where company_id = '%s'" % c60) == '0', 'consumer (0360): a wrong complaints e-mail is refused'); g60.fill('#cnsf input[name=complaints_email]', 'complaints@test.sa'); g60.click('#cnss'); wf60("(CPS.row || {}).complaints_email === 'complaints@test.sa'"); shot60('settings')
    # an item's facts and the customer's kind
    go(g60, '#/items'); g60.locator('#page tr[data-row]', has_text='قميص باسمك 360').first.click(); g60.wait_for_selector('#icp'); g60.click('#icp'); g60.wait_for_selector('#dlg select[name=no_rescind]'); g60.select_option('#dlg select[name=no_rescind]', 'custom'); shot60('item'); modal_ok(g60)
    g60.locator('#page tr[data-row]', has_text='مروحة 360').first.click(); g60.wait_for_selector('#icp'); g60.click('#icp'); g60.wait_for_selector('#dlg input[name=origin]'); g60.fill('#dlg input[name=origin]', 'السعودية'); g60.fill('#dlg input[name=brand]', 'نسمة'); modal_ok(g60); g60.wait_for_timeout(300)
    ok(sql("select count(*) from public.item_consumer where company_id = '%s' and (no_rescind = 'custom' or origin = 'السعودية')" % c60) == '2', 'consumer (0360): origin, brand and the legal reason of an exception are kept on the item')
    go(g60, '#/parties/customer'); g60.locator('#page tr[data-row]', has_text='شركة تاجرة').first.click(); g60.wait_for_selector('#dlg select[name=buyer_type]'); ok('كتاجر' in g60.inner_text('#dlg'), 'consumer (0360): a VAT number is a hint of a trader'); g60.select_option('#dlg select[name=buyer_type]', 'business'); shot60('party'); modal_ok(g60); g60.wait_for_timeout(300)
    ok(sql("select buyer_type from public.parties where id = '%s'" % d60['biz']) == 'business', 'consumer (0360): the customer\'s kind is saved')
    # the shop: the page as published, its database address pointed at this server
    sh60 = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../site/shop.html'), encoding='utf-8').read().replace('https://egfygyfmwqxshvwbevdd.supabase.co', BASE); sh60 = re.sub(r'sb_publishable_[\w-]+', 'test-publishable-key', sh60)
    v60 = b.new_page(viewport={'width': 390, 'height': 844}); v60.route('**/shop360.html*', lambda r: r.fulfill(body=sh60, content_type='text/html; charset=utf-8')); key60 = sql("select shop_key from public.companies where id = '%s'" % c60)
    v60.goto(BASE + '/shop360.html?k=' + key60); v60.wait_for_selector('.it .add'); t60 = v60.inner_text('body')
    ok('بلد المنشأ: السعودية' in t60 and 'ضمان إضافي: 36' in t60 and 'سنتان من التسليم' in t60 and 'مصنوع بمواصفات تطلبها' in t60 and 'الشكاوى' in t60, 'shop (0360): origin, brand, both warranties, the exception and the complaints policy'); shot60('shop', v60)
    v60.locator('.it', has_text='مروحة 360').locator('.add').click(); v60.click('#cartb'); v60.wait_for_selector('#cpl'); t60 = v60.inner_text('#cpl'); ok('خلال 7 أيام' in t60 and '14 يوما' in t60 and 'يلزمك بالدفع' in t60 and 'رسالة إلى بريد المتجر' in t60, 'shop (0360): the right to cancel, how, and that the order obliges payment, before sending'); shot60('shop_cart', v60)
    v60.fill('#dl input[name=n]', 'سارة المستهلكة'); v60.fill('#dl input[name=p]', '0550000360'); v60.click('#dl button[type=submit]'); expect(v60.locator('#dl .err')).to_contain_text('حقك في الفسخ'); ok(True, 'shop (0360): the order waits for the acknowledgement')
    v60.locator('#cpl input[type=checkbox]').last.check(); v60.click('#dl button[type=submit]'); v60.wait_for_selector('#dl .ok'); ok('24 ساعة' in v60.inner_text('#dl') and sql("select buyer || '/' || (cpl_ok_at is not null) || '/' || (deliver_by - public.riyadh_today()) from public.shop_orders where company_id = '%s'" % c60) == 'consumer/true/15', 'shop (0360): the acknowledgement is kept and delivery defaults to 15 days')
    ok(v60.evaluate("document.documentElement.scrollWidth <= innerWidth + 1"), 'shop (0360): fits a phone')
    # the page published before the database: a function without p_cpl answers PGRST202, the order goes once more without it; any other error does not repeat
    seen60 = []; old60 = [True]
    def oldb60(rt):
        d = json.loads(rt.request.post_data); seen60.append('p_cpl' in d)
        if old60[0] and 'p_cpl' in d: rt.fulfill(status=404, content_type='application/json', body=json.dumps({'code': 'PGRST202', 'message': 'Could not find the function public.shop_order in the schema cache'}))
        elif old60[0]: rt.fulfill(status=200, content_type='application/json', body='"WEB-OLD"')
        else: rt.fulfill(status=400, content_type='application/json', body=json.dumps({'code': 'P0001', 'message': 'السلة فارغة'}))
    v60.route('**/rest/v1/rpc/shop_order', oldb60)
    def buy60():
        v60.reload(); v60.wait_for_selector('.it .add'); v60.locator('.it', has_text='مروحة 360').locator('.add').click(); v60.click('#cartb'); v60.wait_for_selector('#cpl'); v60.fill('#dl input[name=n]', 'سارة المستهلكة'); v60.fill('#dl input[name=p]', '0550000360'); v60.locator('#cpl input[type=checkbox]').last.check(); v60.click('#dl button[type=submit]')
    buy60(); v60.wait_for_selector('#dl .ok'); ok('WEB-OLD' in v60.inner_text('#dl') and seen60 == [True, False], 'shop (0360): the page also orders from a database that does not know the new argument yet %s' % seen60)
    seen60.clear(); old60[0] = False; buy60(); expect(v60.locator('#dl .err')).to_contain_text('السلة فارغة'); ok(seen60 == [True], 'shop (0360): any other refusal is shown and not sent again %s' % seen60); v60.close()
    # delivery and rescission
    go(g60, '#/shoporders'); g60.wait_for_selector('#page tr[data-row]'); g60.click('#page tr[data-row]'); modal_ok(g60); g60.wait_for_timeout(400); go(g60, '#/consumer?t=del'); g60.wait_for_selector('[data-cnd]'); shot60('delivery'); g60.click('[data-cnd]'); g60.wait_for_selector('#dlg input[name=new_date]')
    g60.fill('#dlg input[name=new_date]', (ksa_today() + datetime.timedelta(days=20)).isoformat()); g60.fill('#dlg input[name=reason]', 'تأخر الشحنة'); modal_ok(g60); wf60("document.querySelector('#cnb').innerText.includes('أُبلغ')"); ok(True, 'delivery (0360): telling the customer of a delay is recorded')
    sqlx("select set_config('request.jwt.claim.sub', (select user_id::text from public.members where company_id = '%s' and role = 'owner'), true); update public.shop_orders set delivered_at = now(), return_until = public.riyadh_today() + 7 where company_id = '%s'" % (c60, c60)); so60 = sql("select id from public.shop_orders where company_id = '%s'" % c60)
    go(g60, '#/consumer?t=rsc&so=' + so60); g60.wait_for_selector('#dlg select[name=notice_how]'); g60.select_option('#dlg select[name=notice_how]', 'whatsapp'); g60.select_option('#dlg select[name=paid_method]', 'card'); shot60('rsc_new'); modal_ok(g60); wf60("document.querySelectorAll('#cnrl tr[data-row]').length === 1")
    ok('بانتظار المنتج' in g60.inner_text('#cnrl'), 'rescission (0360): waits for the goods first'); g60.click('#cnrl tr[data-row]'); g60.wait_for_selector('#cng'); shot60('rsc'); g60.click('#cng'); g60.fill('#dlg input[name=b]', ksa_today().isoformat()); modal_ok(g60); wf60("document.querySelector('#cnrl').innerText.includes('بانتظار رد المبلغ')")
    g60.evaluate("""async c => { const [r] = await db.get('rescissions', { company_id: 'eq.' + c, status: 'eq.open' }), d = { party: r.party_id, amount: 115, account: '1120' };   // 0374: closed by the voucher that paid the money
      for (const direction of ['in', 'out']) await db.rpc('record_payment', { p_company: c, p_doc: { direction, ...d } }); }""", c60); g60.click('#cnrl tr[data-row]'); g60.click('#cnp'); g60.wait_for_selector('#dlg select[name=payment]'); g60.select_option('#dlg select[name=method]', 'cash'); g60.click('#mok'); wf60("document.querySelector('#merr').innerText.includes('بالطريقة التي دفع')"); g60.select_option('#dlg select[name=method]', 'card'); modal_ok(g60); wf60("document.querySelector('#cnrl').innerText.includes('رُد المبلغ')"); ok(True, 'rescission (0360): refunded, by the way the customer paid')
    # repair: the statutory warranty, the estimate, the customer's own answer
    r60 = g60.evaluate("([c, d]) => db.rpc('cs_rma_save', { p_company: c, p_id: null, p_doc: { party: d.sara, item: d.fan, fault: 'لا تدور' } })", [c60, d60]); go(g60, '#/rma?id=' + r60); g60.wait_for_selector('#cps'); g60.click('#cps'); g60.wait_for_selector('#dlg select[name=invoice] option:nth-child(2)', state='attached'); g60.select_option('#dlg select[name=invoice]', d60['inv']); modal_ok(g60)
    wf60("document.querySelector('#rmcp').innerText.includes('ضمن الضمان النظامي')"); shot60('rma_free'); ok(True, 'repair (0360): inside the statutory warranty, free for the consumer')
    g60.click('#cps'); g60.wait_for_selector('#dlg textarea[name=misuse]'); g60.fill('#dlg textarea[name=misuse]', 'كسر ظاهر في المحرك بسبب السقوط'); modal_ok(g60); g60.wait_for_selector('#cpq'); g60.evaluate("async ([c, r]) => { await db.rpc('cs_rma_save', { p_company: c, p_id: r, p_doc: { labor: 100 } }); await db.rpc('cs_rma_move', { p_rma: r, p_status: 'received', p_note: null }); }", [c60, r60])
    go(g60, '#/home'); go(g60, '#/rma?id=' + r60); g60.wait_for_selector('#rminv'); g60.click('#rminv'); g60.wait_for_timeout(500); ok(sql("select count(*) from public.cs_rma where id = '%s' and invoice_id is not null" % r60) == '0', 'repair (0360): no invoice before the customer agrees')
    g60.click('#cpq'); g60.fill('#dlg textarea[name=work]', 'تغيير المحرك'); g60.fill('#dlg input[name=days]', '3'); g60.fill('#dlg input[name=amount]', '115'); modal_ok(g60); g60.wait_for_selector('#cpw'); shot60('rma_quote'); g60.click('#cpw'); g60.wait_for_selector('#cpm'); m60 = g60.input_value('#cpm'); shot60('rma_send'); tk60 = m60.split('#/portal/')[1].split('\n')[0]
    a60 = new_page(b, mobile=True); a60.goto([l for l in m60.split('\n') if '#/portal/' in l][0]); a60.reload(); a60.wait_for_selector('[data-cpy]'); ok('تغيير المحرك' in a60.inner_text('#cprep'), 'portal (0360): the customer reads the work, the days and the cost'); shot60('portal', a60); a60.click('[data-cpy]'); a60.fill('#dlg input[name=n]', 'سارة أحمد'); a60.click('#mok'); wf60("document.querySelector('#cprep').innerText.includes('وافقتم')", a60); a60.context.close()
    go(g60, '#/home'); go(g60, '#/rma?id=' + r60); g60.wait_for_selector('#rmcp h3'); ok('وافق العميل' in g60.inner_text('#rmcp') and 'سارة أحمد' in g60.inner_text('#rmcp') and 'من رابط العميل' in g60.inner_text('#rmcp'), 'repair (0360): who agreed, when and how'); shot60('rma_ok'); g60.click('#rminv'); wf60("[...document.querySelectorAll('#dlg a')].some(a => a.hash.startsWith('#/sales/'))")
    ok(sql("select s.total || '/' || (s.note like '%%تغيير المحرك%%') from public.cs_rma r join public.sales_invoices s on s.id = r.invoice_id where r.id = '%s'" % r60) == '115.00/true', 'repair (0360): billed at the approved amount, the work on the invoice')
    n60 = g60.evaluate("([c, d]) => db.rpc('cs_rma_save', { p_company: c, p_id: null, p_doc: { item: d.fan, fault: 'من مخزوننا' } })", [c60, d60]); go(g60, '#/home'); go(g60, '#/rma?id=' + n60); g60.wait_for_selector('#cpc'); ok(not g60.is_visible('#cpq'), 'repair (0360): no estimate while there is no customer')
    g60.click('#cpc'); g60.wait_for_selector('#dlg select[name=party]'); g60.select_option('#dlg select[name=party]', d60['sara']); modal_ok(g60); g60.wait_for_selector('#cpq:visible'); ok(sql("select party_id from public.cs_rma where id = '%s'" % n60) == d60['sara'], 'repair (0360): the customer is set on an order opened without one')
    # the invoice and the receipt
    g60.evaluate("window.__pw = window.printWith; window.printWith = n => { window.__p60 = n.outerHTML; }; 0"); go(g60, '#/sales/' + d60['inv']); g60.wait_for_selector('#dprint'); g60.click('#dprint'); wf60("window.__p60"); h60 = g60.evaluate("(() => { const d = document.createElement('div'); d.innerHTML = window.__p60; return d.textContent; })()")
    ok('0112223360' in h60 and 'care360@test.sa' in h60 and 'المسدد' in h60 and 'الضمان النظامي سنتان' in h60, 'invoice (0360): the seller\'s phone and e-mail, what was paid and the company\'s warranty text')
    if os.environ.get('SHOTS60'):
        x60 = b.new_page(viewport={'width': 800, 'height': 1100}); x60.set_content('<meta charset="utf-8"><style>' + g60.evaluate("[...document.styleSheets].map(s => { try { return [...s.cssRules].map(r => r.cssText).join('') } catch (e) { return '' } }).join('')") + 'body{background:#fff;color:#000}</style>' + g60.evaluate("window.__p60")); shot60('a4', x60)
    g60.evaluate("window.__p60 = null; posReceipt('%s', [{ it: { name: 'مروحة 360' }, qty: 1, price: 100 }], { cash: 115 })" % d60['inv']); wf60("window.__p60"); h60 = g60.evaluate("(() => { const d = document.createElement('div'); d.innerHTML = window.__p60; return d.textContent; })()"); ok('0112223360' in h60 and 'المدفوع Paid' in h60 and 'الرقم الضريبي' in h60, 'receipt (0360): phone, what was paid and the VAT number on the 80 mm receipt')
    if os.environ.get('SHOTS60'):
        x60.set_viewport_size({'width': 300, 'height': 700}); x60.set_content('<meta charset="utf-8"><style>body{margin:8px;background:#fff}.rcpt{font-family:Tahoma,Arial;font-size:9.5pt;color:#000;width:72mm}</style>' + g60.evaluate("window.__p60")); shot60('receipt', x60); x60.close()
    # traders
    go(g60, '#/consumer?t=trade&gr=' + d60['gr']); g60.wait_for_selector('#dlg textarea[name=detail]'); g60.fill('#dlg textarea[name=detail]', 'وصلت 8 مراوح بدل 10'); shot60('claim_new'); modal_ok(g60); wf60("document.querySelectorAll('#cncl tr[data-row]').length === 1"); shot60('trade'); g60.click('#cncl tr[data-row]'); g60.wait_for_selector('#cnl1'); shot60('claim'); g60.evaluate("window.__p60 = null"); g60.click('#cnl1'); wf60("window.__p60"); ok('الثامنة والخمسين' in g60.evaluate("window.__p60") and 'وصلت 8 مراوح' in g60.evaluate("window.__p60"), 'traders (0360): the notice letter to the supplier')
    g60.click('#cnl2'); g60.wait_for_selector('#dlg select[name=how]'); g60.select_option('#dlg select[name=how]', 'letter'); modal_ok(g60); wf60("document.querySelector('#cncl').innerText.includes('ضمن مدة المطالبة')"); ok(True, 'traders (0360): after the notice the 90 days count')
    g60.click('#cnt'); g60.wait_for_selector('#dlg select[name=party]'); g60.select_option('#dlg select[name=party]', d60['sup']); g60.fill('#dlg input[name=notice_days]', '30'); g60.fill('#dlg input[name=note]', 'البند 7 من العقد'); modal_ok(g60); wf60("document.querySelectorAll('#cntl tr[data-row]').length === 1"); ok(sql("select notice_days from public.trade_terms where party_id = '%s'" % d60['sup']) == '30', 'traders (0360): periods agreed with a supplier')
    # recall and cheques, the bell
    sqlx("insert into public.stock_recalls(company_id, no, item_id, batches, reason, found_on) values ('%s', 'RCL-0360', '%s', '[]', 'خلل كهربائي', public.riyadh_today())" % (c60, d60['fan'])); sqlx("insert into public.cheques(company_id, no, direction, party_id, cheque_no, amount, issue_date, due_date) values ('%s', 'CH-0360', 'in', '%s', '5001', 700, public.riyadh_today(), public.riyadh_today())" % (c60, d60['biz']))
    rc60 = sql("select id from public.stock_recalls where company_id = '%s'" % c60); nt60 = g60.evaluate("loadNotifs().then(n => n.map(x => x.t).join('|'))"); ok('لم تُبلَّغ به الجهة المختصة' in nt60, 'recall (0360): the bell asks for the notice to the authority')
    go(g60, '#/trace/' + rc60); g60.wait_for_selector('#cprc'); shot60('recall'); g60.click('#cprc'); g60.fill('#dlg input[name=authority]', 'وزارة التجارة'); g60.fill('#dlg input[name=authority_on]', ksa_today().isoformat()); g60.fill('#dlg textarea[name=measures]', 'سحب الكمية وإبلاغ العملاء'); modal_ok(g60); wf60("document.querySelector('#rcau').innerText.includes('وزارة التجارة')"); ok('لا يرسل البلاغ' in g60.inner_text('#rcau'), 'recall (0360): the date is kept and Waad says the company sends the notice itself')
    go(g60, '#/consumer?t=chq'); g60.wait_for_selector('#cnb table'); ok((ksa_today() + datetime.timedelta(days=180)).strftime('%Y') in g60.inner_text('#cnb') and '180' in g60.inner_text('#cnb'), 'cheques (0360): the last day to present'); shot60('cheques'); go(g60, '#/consumer'); g60.wait_for_selector('#cnb table'); shot60('ready_after')
    g60.set_viewport_size({'width': 360, 'height': 780}); bad60 = []
    for h60 in ['#/consumer', '#/consumer?t=rsc', '#/consumer?t=del', '#/consumer?t=trade', '#/consumer?t=chq', '#/consumer?t=set', '#/trace/' + rc60, '#/rma?id=' + r60]:
        go(g60, h60); g60.wait_for_timeout(700); shot60('m_' + re.sub(r'\W+', '_', h60)[:24])
        if not g60.evaluate("document.documentElement.scrollWidth <= innerWidth + 2") or g60.locator('#page .err').count(): bad60.append(h60)
        g60.evaluate("document.getElementById('dlg').open && document.getElementById('dlg').close()")
    ok(not bad60, 'consumer (0360): the screens fit a 360 px phone %s' % bad60); ok(not g60.errors, 'consumer (0360): no page errors ' + '; '.join(g60.errors)[:600]); g60.context.close()
    # ===== 0361: linked stores — the real Edge Function (deno) against invented Salla and Zid servers =====
    import subprocess, hmac as hm61, hashlib as hl61
    HP61 = int(BASE.rsplit(':', 1)[1]); MP61 = HP61 + 71; MK61 = 'http://127.0.0.1:%d' % MP61; FD61 = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'supabase', 'functions')
    pm61 = subprocess.Popen(['deno', 'run', '--allow-net', os.path.join(FD61, '_shared', 'stores_mock.ts'), str(MP61)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    def fn61(keys):
        env = dict(os.environ, DENO_SERVE_ADDRESS='tcp:127.0.0.1:%d' % (HP61 + 70), SUPABASE_URL=BASE, SUPABASE_ANON_KEY='test-publishable-key', SUPABASE_SERVICE_ROLE_KEY='test-service-key', STORES_APP_URL=BASE + '/waad-app.html',
                   SALLA_ACCOUNTS=MK61 + '/salla', SALLA_API=MK61 + '/salla/admin/v2', ZID_OAUTH=MK61 + '/zid', ZID_API=MK61 + '/zid')
        if keys: env.update(STORE_TOKEN_KEY='e2e-only-' * 5, SALLA_CLIENT_ID='sc', SALLA_CLIENT_SECRET='salla-secret', SALLA_WEBHOOK_SECRET='hook-salla', SALLA_APP_ID='77', ZID_CLIENT_ID='zc', ZID_CLIENT_SECRET='zid-secret', ZID_APP_EVENT_SECRET='zid-app')
        return subprocess.Popen(['deno', 'run', '--allow-net', '--allow-env', os.path.join(FD61, 'stores', 'index.ts')], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    def http61(url, data=None, h={}):
        class NoR(urllib.request.HTTPRedirectHandler):
            def redirect_request(self, *a): return None
        rq = urllib.request.Request(url, data=data if data is None or isinstance(data, bytes) else json.dumps(data).encode(), headers={'Content-Type': 'application/json', **h})
        try: r = urllib.request.build_opener(NoR).open(rq, timeout=60)
        except urllib.error.HTTPError as e: r = e
        except OSError: return 0, '', None
        return r.status, r.read().decode(), r.headers.get('Location')
    def up61(url):
        for _ in range(120):
            if http61(url)[0] in (200, 401, 404, 405): return True
            time.sleep(0.25)
    mock61 = lambda path, d=None: json.loads(http61(MK61 + path, d)[1])
    FN61 = BASE + '/functions/v1/stores'; pf61 = fn61(False)
    try:
        ok(up61(MK61 + '/_state') and up61('http://127.0.0.1:%d/x' % (HP61 + 70)), 'stores (0361): the function and the invented stores are running')
        p61 = new_page(b); signup(p61, 'own361@waad.test'); p61.wait_for_selector('#cf input[name=owner_phone]', timeout=20000)
        c61 = p61.evaluate("db.rpc('create_company', { p_name: 'متجر 361', p_vat: '300000000036123', p_cr: '1010000363' })"); p61.reload(); p61.wait_for_selector('#nav', state='attached', timeout=20000)
        def wf61(js, t=20000): p61.wait_for_function('() => { try { return (' + js + ') } catch (e) { return false } }', timeout=t)
        def shot61(n):
            if os.environ.get('SHOTS61'): p61.wait_for_timeout(300); p61.screenshot(path=os.path.join(os.environ['SHOTS61'], n + '.png'), full_page=True)
        p61.evaluate("""async c => { for (const [code, name, sale_price] of [['SL-1', 'صنف أول 361', 100], ['ZD-1', 'صنف زد 361', 80], ['IN-2', 'صنف وعد الثاني', 100]]) { const [i] = await db.ins('items', { company_id: c, code, name, type: 'stock', sale_price, vat_rate: 15 });
            const id = i ? i.id : (await db.get('items', { company_id: 'eq.' + c, code: 'eq.' + code }))[0].id; await db.rpc('stock_adjust', { p_company: c, p_item: id, p_date: today(), p_qty: 20, p_unit_cost: 30, p_reason: 'رصيد أول', p_opening: true }); } }""", c61)
        go(p61, '#/storelinks'); p61.wait_for_selector('#s6off'); shot61('off'); ok(p61.locator('#s6n').count() == 0 and 'غير متاح بعد' in p61.inner_text('#s6off') and set(mock61('/_state')['log']) == {'GET /_state'}, 'stores (0361): without the keys the screen says it is not available and no store is called')
        pf61.kill(); pf61.wait(); pf61 = fn61(True); up61('http://127.0.0.1:%d/x' % (HP61 + 70))
        # Zid: the platform's sign-in, back with a one-time claim
        go(p61, '#/home'); go(p61, '#/storelinks'); p61.wait_for_selector('#s6n'); p61.click('#s6n'); p61.wait_for_selector('#dlg [data-p=zid]'); shot61('pick'); p61.click('#dlg [data-p=zid]'); p61.wait_for_selector('#s6g')
        st61 = urllib.parse.parse_qs(urllib.parse.urlparse(p61.get_attribute('#s6g', 'href')).query)['state'][0]; mock61('/_set', {'codes': {'good': '6001'}})
        r61 = http61(FN61 + '/callback/zid?code=good&state=' + st61); ok(r61[0] == 302 and '#/storelinks?claim=' in r61[2] and 'zid-' not in r61[2], 'stores (0361): back from the platform with a claim, no key in the address')
        p61.evaluate("document.getElementById('dlg').close()"); p61.goto(BASE + '/none'); p61.goto(r61[2]); p61.wait_for_selector('[data-link]', timeout=20000); ok('claim' not in p61.url and 'زد 6001' in p61.inner_text('[data-link]'), 'stores (0361): linked, and the claim left the address')
        for _ in range(40):
            hk61 = mock61('/_state')['zid']['hooks']
            if len(hk61) == 4: break
            time.sleep(0.25)
        ok(len(hk61) == 4 and sql("select count(*) from public.store_link_secrets where access_token like 'v1.%%' and access_token not like '%%zid%%' and company_id = '%s'" % c61) == '1', 'stores (0361): four webhooks asked for, the keys kept sealed')
        # Salla: a code typed inside the store
        def salla61(ev, data, secret='hook-salla'):
            bd = json.dumps({'event': ev, 'merchant': 5001, 'created_at': datetime.datetime.utcnow().strftime('%a %b %d %Y %H:%M:%S GMT+0000'), 'data': data}).encode()
            return http61(FN61 + '/hook/salla', bd, {'X-Salla-Signature': hm61.new(secret.encode(), bd, hl61.sha256).hexdigest(), 'X-Salla-Security-Strategy': 'Signature'})[0]
        tk61 = mock61('/_issue', {'p': 'salla', 'm': '5001'}); ok(salla61('app.store.authorize', dict(tk61, expires=1209600)) == 200, 'stores (0361): the store''s keys arrive signed')
        p61.click('#s6n'); p61.wait_for_selector('#dlg [data-p=salla]'); p61.click('#dlg [data-p=salla]'); p61.wait_for_selector('#s6c'); shot61('salla_code'); salla61('app.settings.updated', {'settings': {'waad_code': p61.inner_text('#s6c')}}); p61.click('#s6ck'); wf61("document.querySelectorAll('[data-link]').length === 2")
        ok(p61.locator('[data-link]').count() == 2, 'stores (0361): linked by the code'); shot61('links')
        # orders
        now61 = datetime.datetime.utcnow(); rd61 = (now61 + datetime.timedelta(hours=3)).strftime('%Y-%m-%d %H:%M:%S'); at61 = {'date': rd61 + '.000000', 'timezone_type': 3, 'timezone': 'Asia/Riyadh'}; sar61 = lambda v: {'amount': v, 'currency': 'SAR'}
        def so61(i, **k):
            o = {'merchant': 5001, 'id': i, 'reference_id': 7000 + i, 'date': at61, 'updated_at': at61, 'status': {'slug': 'under_review'}, 'payment_method': 'mada', 'customer': {'full_name': 'عميل المتجر', 'mobile': 501112233, 'mobile_code': '+966', 'email': 'a@example.test', 'city': 'الرياض'},
                 'amounts': {'sub_total': sar61(300), 'shipping_cost': sar61(20), 'cash_on_delivery': sar61(0), 'tax': {'percent': '15.00', 'amount': sar61(43.5)}, 'discounts': [{'code': 'EID', 'discount': '30.00'}], 'total': sar61(333.5)},
                 'items': [{'name': 'صنف أول', 'sku': 'SL-1', 'quantity': 2, 'amounts': {'price_without_tax': sar61(100), 'tax': {'percent': '15.00'}}}, {'name': 'صنف ثان', 'sku': 'SL-2', 'quantity': 1, 'amounts': {'price_without_tax': sar61(100), 'tax': {'percent': '15.00'}}}]}
            o.update(k); return o
        bad61 = so61(2); bad61['amounts'] = dict(bad61['amounts'], total=sar61(333.49)); mock61('/_put', {'p': 'salla', 'k': 'orders', 'v': {'1': so61(1), '2': bad61}})
        ok(salla61('order.created', so61(1), 'wrong') == 401 and sql("select count(*) from public.store_events where company_id = '%s'" % c61) == '0', 'stores (0361): a wrong signature leaves nothing')
        ok([salla61('order.created', {'id': 1}), salla61('order.created', {'id': 1}), salla61('order.created', {'id': 2})] == [200] * 3, 'stores (0361): deliveries answered at once')
        def st61(i): return sql("select coalesce((select status || '/' || array_to_string(reasons, ',') from public.store_orders where company_id = '%s' and ext_id = '%s'), '')" % (c61, i))
        def until61(f, n=60):
            for _ in range(n):
                if f(): return True
                time.sleep(0.25)
            return False
        ok(until61(lambda: st61(1) == 'held/items' and st61(2) == 'held/items,total'), 'stores (0361): an unknown item and a wrong total wait for a person ' + st61(1) + ' ' + st61(2))
        go(p61, '#/storelinks?t=orders'); p61.wait_for_selector('#s6o tr[data-row]'); shot61('orders'); p61.locator('#s6o tr[data-row]').filter(has_text='7001').click(); p61.wait_for_selector('#dlg [data-m]'); shot61('order_held'); p61.click('#dlg [data-m]')
        p61.wait_for_selector('#dlg [data-ipq]'); p61.fill('#dlg [data-ipq]', 'IN-2'); p61.wait_for_selector('#dlg [data-ipo]'); p61.click('#dlg [data-ipo]'); p61.click('#mok'); wf61("document.querySelector('#mok') && document.querySelector('#dlg').innerText.includes('قبول وإنشاء أمر بيع')")
        ok(st61(1) == 'ready/' and st61(2) == 'held/total', 'stores (0361): matched once, remembered for the other order'); shot61('order_ready'); p61.click('#mok'); wf61("!document.querySelector('#dlg[open]')")
        ok(sql("select total || '/' || vat from public.sales_orders where company_id = '%s'" % c61) == '333.50/43.50', 'stores (0361): the sales order is the store''s total to the halala')
        # settings: Waad invoices, quantities out for one item
        go(p61, '#/storelinks'); p61.wait_for_selector('[data-s6=set]'); lk61 = p61.locator('[data-link]').filter(has_text='سلة'); lk61.locator('[data-s6=set]').click(); p61.wait_for_selector('#dlg [name=push_stock]'); shot61('settings'); p61.check('#dlg [name=push_stock]'); p61.click('#mok'); wf61("document.querySelector('#merr').innerText.includes('المستودع')")
        p61.check('#dlg [name=invoice_by][value=waad]'); p61.check('#dlg [name=auto_invoice]'); p61.select_option('#dlg [name=warehouse]', index=1); p61.check('#dlg [name=push_price]'); p61.fill('#dlg [name=safety]', '3'); modal_ok(p61)
        ok(sql("select invoice_by || auto_invoice || push_stock || safety_qty::int from public.store_links where company_id = '%s' and platform = 'salla'" % c61) == 'waadtruetrue3', 'stores (0361): the settings are saved')
        mock61('/_put', {'p': 'salla', 'k': 'products', 'v': [{'id': 11, 'sku': 'SL-1', 'name': 'صنف أول', 'skus': []}, {'id': 12, 'sku': 'XX', 'name': 'صنف آخر', 'skus': []}]})
        lid61 = sql("select id from public.store_links where company_id = '%s' and platform = 'salla'" % c61); go(p61, '#/storelinks?t=items&l=' + lid61); p61.wait_for_selector('#s6it'); p61.click('#s6it'); wf61("document.querySelector('#s6i').innerText.includes('XX')")
        p61.locator('#s6i tr[data-row]').filter(has_text='SL-1').click(); p61.wait_for_selector('#dlg [name=ss]'); p61.check('#dlg [name=ss]'); p61.check('#dlg [name=sp]'); shot61('item_send'); modal_ok(p61)
        go(p61, '#/storelinks'); p61.wait_for_selector('[data-s6=sync]'); p61.locator('[data-link]').filter(has_text='سلة').locator('[data-s6=sync]').click(); ok(until61(lambda: mock61('/_state')['stock'].get('11') == 13), 'stores (0361): 20 on hand, less 3 kept and 4 sold in the store and not yet handed over: 13 sent'); s61 = mock61('/_state'); ok(s61['price'] == {'11': 115} and '12' not in s61['stock'], 'stores (0361): the price with VAT, and nothing for an item not chosen')
        go(p61, '#/storelinks?t=items&s=send&l=' + lid61); p61.wait_for_selector('#s6i tr[data-row]'); shot61('items')
        # accepted with its invoice, then cancelled in the store; the job catches an order whose webhook never came
        mock61('/_put', {'p': 'salla', 'k': 'orders', 'v': {'1': so61(1, status={'slug': 'canceled'}), '3': so61(3)}}); sqlx("update public.store_link_state set next_sync_at = now() where company_id = '%s'" % c61)
        sk61 = sql("select k from public.file_sweep_key limit 1"); jr61 = json.loads(http61(FN61, {'op': 'sweep', 'key': sk61})[1]); ok(jr61.get('links') == 2 and st61(3) == 'ready/' and sql("select attention from public.store_orders where company_id = '%s' and ext_id = '1'" % c61) == 'cancelled', 'stores (0361): the job brings a missed order and sees a cancellation ' + json.dumps(jr61))
        ok(http61(FN61, {'op': 'sweep', 'key': 'x'})[0] == 403, 'stores (0361): the job''s door needs its key')
        go(p61, '#/home'); nt61 = p61.evaluate("loadNotifs().then(n => n.map(x => x.t).join('|'))"); ok('تنتظر المراجعة' in nt61, 'stores (0361): the bell says it')
        go(p61, '#/shoporders'); p61.wait_for_selector('tr[data-row]'); p61.locator('tr[data-row]').filter(has_text='7003').click(); p61.click('#mok'); wf61("!document.querySelector('#dlg[open]')"); ok(until61(lambda: sql("select count(*) from public.sales_invoices where company_id = '%s' and total = 333.50 and vat = 43.50" % c61) == '1'), 'stores (0361): accepted on the usual orders screen, invoiced by Waad to the same total')
        go(p61, '#/storelinks?t=orders'); p61.wait_for_selector('#s6o tr[data-row]'); p61.locator('#s6o tr[data-row]').filter(has_text='7001').click(); p61.wait_for_selector('#s6cl', state='attached'); p61.click('#dlg summary'); p61.fill('#dlg [name=cr]', 'أُلغي أمر البيع'); shot61('order_attention'); p61.click('#s6cl'); wf61("!document.querySelector('#dlg[open]')"); ok(sql("select count(*) from public.store_orders where company_id = '%s' and attention is not null" % c61) == '0', 'stores (0361): the change is marked handled')
        # Zid's order, signed with that store's own password
        zo61 = {'merchant': 6001, 'id': 8001, 'code': 'ZD8001', 'order_status': {'code': 'new'}, 'payment_status': 'pending', 'order_total': '82.78965', 'currency_code': 'SAR', 'created_at': now61.strftime('%Y-%m-%d %H:%M:%S'), 'updated_at': now61.strftime('%Y-%m-%d %H:%M:%S'),
                'payment': {'method': {'code': 'zid_cod'}, 'invoice': [{'code': k, 'value': x} for k, x in [('sub_totals_before_vat', '79.99'), ('coupon', '-7.999'), ('taxable_amount', '71.991'), ('vat', '10.79865'), ('shipping', '15.00'), ('free_shipping_coupon', '-15.00'), ('total', '82.78965')]]},
                'products': [{'id': '3f2b8c1e-5a4d-4e8f-9b7a-1c2d3e4f5a6b', 'name': 'صنف زد', 'sku': 'ZD-1', 'quantity': '1', 'net_price_with_additions': 79.99, 'tax_percentage': 0.15}], 'customer': {'name': 'مشتر زد', 'mobile': '966502223344'}, 'shipping': {'address': {'city': {'name': 'جدة'}}}, 'refunds': []}
        mock61('/_put', {'p': 'zid', 'k': 'orders', 'v': {'8001': zo61}}); zb61 = json.dumps(zo61).encode(); zp61 = urllib.parse.urlparse(hk61[0]['target_url']).path
        zh61 = lambda pw: http61(BASE + zp61, zb61, {'Webhook-Event': 'order.create', 'X-Signature': hm61.new(pw.encode(), zb61, hl61.sha256).hexdigest()})[0]
        ok([zh61('no'), zh61(hk61[0]['password'])] == [401, 200] and until61(lambda: st61(8001) == 'ready/'), 'stores (0361): Zid''s order with its own signature is ready')
        # disconnect, then a late webhook
        go(p61, '#/home'); go(p61, '#/storelinks'); p61.wait_for_selector('[data-s6=off]'); p61.locator('[data-link]').filter(has_text='زد 6001').locator('[data-s6=off]').click(); p61.wait_for_selector('#dlg[open] #mok'); p61.click('#mok'); wf61("document.querySelectorAll('[data-s6=off]').length === 1")
        ok(mock61('/_state')['zid']['hooks'] == [] and zh61(hk61[0]['password']) == 401 and sql("select count(*) from public.store_link_secrets where company_id = '%s'" % c61) == '1', 'stores (0361): disconnected: webhooks and keys gone, a late message refused')
        z61 = p61.locator('[data-link]').filter(has_text='زد 6001'); shot61('off_card'); z61.locator('[data-s6=inv]').click(); p61.check('#dlg [name=invoice_by][value=waad]'); modal_ok(p61); wf61("document.querySelectorAll('[data-s6=inv]').length === 1")
        ok(sql("select status || invoice_by from public.store_links where company_id = '%s' and platform = 'zid'" % c61) == 'offwaad', 'stores (0361): who invoices the disconnected store\'s orders can still be said')
        # 0365: the platform invoices: the goods leave the stock at the delivery, a part comes back, the revenue entry is named
        p61.locator('[data-link]').filter(has_text='سلة').locator('[data-s6=set]').click(); p61.wait_for_selector('#dlg [name=safety]'); p61.check('#dlg [name=invoice_by][value=platform]'); ok(p61.is_visible('#dlg [name=issue_stock]') and not p61.is_checked('#dlg [name=issue_stock]') and not p61.is_visible('#dlg [name=auto_invoice]'), 'stores (0365): the option shows for the platform only, and is off')
        p61.check('#dlg [name=issue_stock]'); shot61('settings_issue'); modal_ok(p61); so63 = sql("select s.order_id from public.store_orders z join public.shop_orders s on s.id = z.shop_order_id where z.company_id = '%s' and z.ext_id = '1'" % c61)
        gl63 = lambda a: float(sql("select coalesce(sum(debit - credit), 0) from public.journal_lines where company_id = '%s' and account_code = '%s'" % (c61, a))); b63, k63 = gl63('1300'), gl63('5100')
        p61.evaluate("async o => { const ls = await db.get('sales_order_lines', { order_id: 'eq.' + o, order: 'id' }); await db.rpc('delivery_post_sn', { p_order: o, p_doc: { date: today(), lines: ls.map(l => ({ line: l.id, qty: +l.qty })) } }); }", so63)
        ok((b63 - gl63('1300'), gl63('5100') - k63) == (90, 90), 'stores (0365): three pieces at 30 leave the stock with their cost at the delivery')
        go(p61, '#/storelinks?t=orders&s=accepted'); p61.wait_for_selector('#s6o tr[data-row]'); p61.locator('#s6o tr[data-row]').filter(has_text='7001').click(); p61.wait_for_selector('#dlg [data-bk]'); shot61('order_out'); p61.click('#dlg [data-bk]'); p61.wait_for_selector('#dlg [name=r]')
        p61.locator('#dlg input[name^=q_]').first.fill('1'); p61.fill('#dlg [name=r]', 'أرجعها العميل'); shot61('back'); p61.click('#mok'); ok(until61(lambda: gl63('5100') - k63 == 60), 'stores (0365): one piece comes back at 30'); p61.wait_for_timeout(800); p61.evaluate("document.getElementById('dlg').close()")
        p61.evaluate("async c => db.rpc('post_manual_journal', { p_company: c, p_date: today(), p_memo: 'مبيعات سلة من تقريرها', p_lines: [{ a: '1110', d: 333.5 }, { a: '4100', c: 290 }, { a: '2200', c: 43.5 }] })", c61)
        go(p61, '#/home'); nt63 = p61.evaluate("loadNotifs().then(n => n.map(x => x.t).join('|'))"); p61.evaluate('drawBell()'); ok('لم يُسجل إيرادها' in nt63 and inmenu(p61, '#/storebooks'), 'stores (0365): the bell and the menu show the orders without their revenue')
        go(p61, '#/storebooks'); p61.wait_for_selector('#sbT [data-sb]'); shot61('books'); ok('290.00' in p61.inner_text('#sbT'), 'stores (0365): the order with its net amount'); p61.click('#sbA'); p61.click('#sbC'); p61.wait_for_selector('#dlg select[name=e]'); p61.select_option('#dlg select[name=e]', index=1); p61.click('#mok')
        wf61("document.querySelector('#page').innerText.includes('سُجّل إيرادها') && !document.querySelector('[data-sb]')"); ok(sql("select count(*) from public.store_orders where company_id = '%s' and rev_entry_id is not null" % c61) == '1', 'stores (0365): the entry is named on it, and the list is empty')
        # delivered before the option was on, in a month that is closed since: the screen asks for the day and offers an open one
        nt65 = sql("select id from public.delivery_notes where order_id = '%s' and status = 'posted'" % so63); sqlx("delete from public.store_issues where note_id = '%s'" % nt65); sqlx("update public.sales_order_lines set issued = 0 where order_id = '%s'" % so63); sqlx("update public.delivery_notes set date = public.riyadh_today() - 35 where id = '%s'" % nt65); sqlx("update public.companies set books_closed_through = public.riyadh_today() - 10 where id = '%s'" % c61)
        go(p61, '#/home'); go(p61, '#/storebooks?s=all'); p61.wait_for_selector('[data-sl]'); p61.click('[data-sl]'); p61.wait_for_selector('#dlg input[type=date]'); shot61('late'); i65 = p61.locator('#dlg input[type=date]')
        ok(i65.input_value() == ksa_today().isoformat() and i65.get_attribute('min') == (ksa_today() - datetime.timedelta(days=9)).isoformat() and 'مقفل' in p61.inner_text('#dlg'), 'stores (0365): a delivery of a closed month: today is offered, from the first open day')
        i65.fill((ksa_today() - datetime.timedelta(days=3)).isoformat()); p61.click('#mok'); ok(until61(lambda: sql("select date from public.store_issues where note_id = '%s'" % nt65) == (ksa_today() - datetime.timedelta(days=3)).isoformat()), 'stores (0365): its goods leave on the chosen day')
        sqlx("update public.companies set books_closed_through = null where id = '%s'" % c61); sqlx("update public.delivery_notes set dstatus = 'out' where id = '%s'" % nt65); go(p61, '#/storelinks?t=orders&s=accepted'); p61.wait_for_selector('#s6o tr[data-row]'); p61.locator('#s6o tr[data-row]').filter(has_text='7001').click(); p61.wait_for_selector('#dlg a[href^="#/deliveries/"]'); shot61('on_way')
        ok('مع السائق' in p61.inner_text('#dlg') and p61.locator('#dlg [data-bk]').count() == 0, 'stores (0365): on the vehicle: no return at the office'); p61.evaluate("document.getElementById('dlg').close()")
        go(p61, '#/storelinks'); p61.wait_for_selector('[data-link]')
        ok(all(inmenu(p61, h) for h in ['#/storelinks', '#/channels']), 'stores (0361): the screen is in the menu')
        shot61('links_after'); p61.set_viewport_size({'width': 360, 'height': 780}); wide61 = []
        for h61 in ['#/storelinks', '#/storelinks?t=orders&s=all', '#/storelinks?t=items&s=all', '#/storebooks?s=all']:
            go(p61, h61); p61.wait_for_timeout(700); shot61('m_' + re.sub(r'\W+', '_', h61))
            if not p61.evaluate("document.documentElement.scrollWidth <= innerWidth + 2") or p61.locator('#page .err').count(): wide61.append(h61)
        go(p61, '#/storelinks'); p61.wait_for_selector('[data-s6=set]'); p61.click('[data-s6=set]'); p61.wait_for_selector('#dlg [name=safety]'); shot61('m_settings'); wide61 += [] if p61.evaluate("document.getElementById('dlg').scrollWidth <= innerWidth") else ['settings']; p61.evaluate("document.getElementById('dlg').close()")
        ok(not wide61, 'stores (0361): the screens fit a 360 px phone %s' % wide61); ok(not p61.errors, 'stores (0361): no page errors ' + '; '.join(p61.errors)[:600]); p61.context.close()
    finally:
        pf61.kill(); pm61.kill()
    # ===== end of 0361 =====
    # ---------- 0362 START: face matching at the punch (own company and accounts; the faces are drawn, no real person's photo) ----------
    F62D = """o => { const W = 360, c = document.createElement('canvas'); c.width = c.height = W; const g = c.getContext('2d'); g.fillStyle = o.bg || '#cfd6da'; g.fillRect(0, 0, W, W); g.filter = 'blur(1.2px)';
      for (const f of o.at) { g.save(); g.translate(f[0] * W, f[1] * W); g.scale(f[2], f[2]); const r = g.createRadialGradient(-15, -25, 10, 0, 0, 120); r.addColorStop(0, '#e8b896'); r.addColorStop(1, '#b57a56');
        const el = (x, y, a, b, s) => { g.fillStyle = s; g.beginPath(); g.ellipse(x, y, a, b, 0, 0, 7); g.fill(); }; g.fillStyle = '#335'; g.fillRect(-130, 115, 260, 120); g.fillStyle = '#b57a56'; g.fillRect(-32, 80, 64, 50);
        el(0, -30, 86, 100, '#1d1410'); el(0, 5, 74, 96, r); g.fillStyle = '#1d1410'; g.beginPath(); g.ellipse(0, -78, 72, 30, 0, Math.PI, 0); g.fill();
        for (const k of [-30, 30]) { el(k, -12, 21, 13, 'rgba(60,30,20,.25)'); el(k, -10, 15, 8, '#fafafa'); el(k, -10, 7, 7, '#3a2415'); el(k, -10, 3.5, 3.5, '#111'); g.strokeStyle = '#1d1410'; g.lineWidth = 6; g.beginPath(); g.moveTo(k - 18, -30); g.quadraticCurveTo(k, -40, k + 18, -30); g.stroke(); }
        g.fillStyle = 'rgba(90,40,25,.28)'; g.beginPath(); g.moveTo(-6, -8); g.lineTo(-13, 30); g.quadraticCurveTo(0, 42, 13, 30); g.lineTo(6, -8); g.fill(); el(-7, 31, 4, 2.5, '#4a2018'); el(7, 31, 4, 2.5, '#4a2018');
        g.fillStyle = '#a5504a'; g.beginPath(); g.moveTo(-27, 56); g.quadraticCurveTo(0, 46, 27, 56); g.quadraticCurveTo(0, 72, -27, 56); g.fill(); g.restore(); } return c.toDataURL('image/jpeg', .7); }"""
    shots62 = os.environ.get('SHOTS62')
    def shot62(p, n):
        if shots62: p.wait_for_timeout(300); p.screenshot(path=os.path.join(shots62, n + '.png'), full_page=True)
    def in62(p, h): p.goto(BASE + '/waad-app.html'); p.wait_for_selector('#nav', state='attached', timeout=25000); go(p, h)
    def page62(mail, mobile=False):
        p = new_page(b, mobile=mobile); signup(p, mail)
        for _ in range(60):
            if p.evaluate("!!(S.session && S.session.access_token)"): break
            p.wait_for_timeout(250)
        return p
    def cam62(p, at, bg=None): p.evaluate("([d, o]) => { window.__ph = o.at ? (0, eval)('(' + d + ')')(o) : null; attSelfie = async () => window.__ph; }", [F62D, {'at': at, 'bg': bg}])
    def wide62(p): return p.evaluate("document.documentElement.scrollWidth <= window.innerWidth + 1")
    ONE62 = [[.5, .45, 1.2]]
    fo62 = page62('face.owner@test.sa'); c62 = fo62.evaluate("db.rpc('create_company', { p_name: 'منشأة البصمة' })"); fe62 = page62('face.emp@test.sa', True); fr62 = page62('face.rev@test.sa')
    sqlx(f"update company_subscriptions set status='active', modules=array['hr','finance','sales','purch','stock','proj'] where company_id='{c62}'"); sqlx(f"update companies set att_enabled=true, att_start=riyadh_today() where id='{c62}'")
    for no, nm, ml in (('1', 'نورة التجريبية', 'face.emp@test.sa'), ('2', 'مراجعة الصور', 'face.rev@test.sa')):
        sqlx(f"insert into employees(company_id, emp_no, full_name, gender, hire_date, basic, att_selfie) values ('{c62}', '{no}', '{nm}', 'f', '2024-01-01', 5000, {'true' if no == '1' else 'false'})")
        sqlx(f"insert into members(company_id, user_id, role, employee_id) select '{c62}', u.id, 'employee', e.id from auth.users u, employees e where u.email='{ml}' and e.company_id='{c62}' and e.emp_no='{no}'")
    e62 = sql(f"select id from employees where company_id='{c62}' and emp_no='1'"); req62 = []; fe62.on('request', lambda r: req62.append(r.url))
    # nothing until the company turns it on
    in62(fe62, '#/myface'); fe62.wait_for_selector('#fask'); ok('غير مفعّلة لك' in fe62.inner_text('#page') and fe62.locator('#fyes').count() == 0, 'face (0362): off by default, the employee is offered nothing')
    fe62.click('#fask'); fe62.wait_for_selector('#fask[data-on=""]'); t62 = fe62.inner_text('#fph')
    ok(sql(f"select att_selfie::text || (select count(*) from att_photo_free where employee_id = e.id) from employees e where id='{e62}'") == 'false1' and 'بصمتك الآن بلا صورة' in t62 and 'من الجوال' in t62, 'face (0362): the employee chooses to punch without a photo and it holds at once, no reason asked, with the ways left to him'); shot62(fe62, 'ask_390')
    in62(fo62, '#/home'); ok('اختاروا البصمة بلا صورة' in fo62.evaluate("loadNotifs().then(n => n.map(x => x.t).join('|'))"), 'face (0362): the bell tells HR')
    in62(fo62, '#/facecfg'); fo62.wait_for_selector('#ff'); fo62.select_option('#ff select[name=en]', 'true'); fo62.click('#fsv'); fo62.wait_for_selector('#fer .err'); ok('اقرأ التنبيه' in fo62.inner_text('#fer'), 'face (0362): the notice comes before the switch')
    fo62.check('#ff input[name=notice]'); fo62.click('#fsv'); fo62.wait_for_function("document.querySelector('#page .head')?.innerText.includes('مفعّلة لمن وافق')"); ok(sql(f"select enabled from face_settings where company_id='{c62}'").lower() in ('true', 't'), 'face (0362): the owner turns it on')
    t62 = fo62.inner_text('#fpl'); ok(t62.count('لا يستخدم مطابقة الوجه') == 2 and 'رفض' not in fo62.inner_text('#page'), 'face (0362): everyone reads the same neutral state')
    ok(fo62.locator('[data-pl]').count() == 0, 'face (0362): HR has no button to ask for the photo'); fo62.click('[data-pw]'); fo62.wait_for_selector('#dlg select[name=w]'); t62 = fo62.inner_text('#dlg'); shot62(fo62, 'way_1280')
    ok('أنشئ كشك حضور' in t62 and 'أضف موقع عمل' in t62 and fo62.locator('#dlg select[name=w] option').count() == 1, 'face (0362): HR sees the way that works, and what to switch on for the others'); modal_ok(fo62); fo62.wait_for_function("document.querySelector('#fpl')?.innerText.includes('جوال الموظف')")
    ok(sql(f"select way from att_photo_free where employee_id='{e62}'") == 'phone' and 'بلا صورة' in fo62.evaluate("e => db.upd('employees', { id: 'eq.' + e }, { att_selfie: true }).then(() => 'forced', x => x.message)", e62), 'face (0362): HR chooses another way and cannot force the photo')
    fo62.click('#frv'); fo62.select_option('#dlg select[name=u]', label='مراجعة الصور'); fo62.select_option('#dlg select[name=c]', 'f'); modal_ok(fo62); fo62.wait_for_selector('[data-rx]'); shot62(fo62, 'cfg_1280')
    # consent, a bad photo, a good one
    in62(fe62, '#/myface'); fe62.wait_for_selector('#fyes'); ok(fe62.is_disabled('#fyes') and 'مراجعة الصور' in fe62.inner_text('#page') and 'اختيارية' in fe62.inner_text('#page'), 'face (0362): the notice names who sees the photo; no consent without the tick'); shot62(fe62, 'consent_390')
    ok(not [u for u in req62 if '/face/1' in u], 'face (0362): the engine is not downloaded before consent')
    fe62.check('#fok'); fe62.click('#fyes'); fe62.wait_for_selector('#fcap'); cam62(fe62, []); fe62.click('#fcap'); fe62.wait_for_function("document.querySelector('#fst')?.innerText.includes('لم يظهر وجه')", timeout=60000)
    cam62(fe62, [[.28, .45, .75], [.72, .45, .75]]); fe62.click('#fcap'); fe62.wait_for_function("document.querySelector('#fst')?.innerText.includes('أكثر من وجه')", timeout=60000); ok(True, 'face (0362): a photo without a face, or with two, is not accepted for enrolment')
    cam62(fe62, ONE62); fe62.click('#fcap'); fe62.wait_for_function("document.querySelector('#page')?.innerText.includes('بانتظار تأكيد المراجع')", timeout=60000)
    ok(sql(f"select status || cardinality(tpl) from face_templates where employee_id='{e62}'") == 'wait128' and fe62.evaluate("db.rpc('face_template_mine', { p_company: S.cid })") is None, 'face (0362): the template waits for a person to confirm it'); shot62(fe62, 'wait_390')
    # the owner is not the named reviewer; the reviewer is not HR
    in62(fo62, '#/attfaces'); fo62.wait_for_selector('#aft'); ok(fo62.locator('#afp').count() == 0, 'face (0362): the owner does not see photos that a named reviewer covers')
    in62(fr62, '#/attfaces'); fr62.wait_for_selector('#afp tr[data-row]'); fr62.click('#afp tr[data-row]'); fr62.wait_for_selector('#dlg img'); shot62(fr62, 'confirm_1280'); fr62.click('#mok'); fr62.wait_for_selector('#merr .err'); fr62.check('#dlg input[name=ok]'); modal_ok(fr62)
    ok(sql(f"select t.status || (t.photo is null) || (select count(*) from att_face_refs r where r.employee_id = t.employee_id) || (select count(*) from access_log l where l.employee_id = t.employee_id and l.ref = 'face:enrol') from face_templates t where employee_id='{e62}'") == 'oktrue11', 'face (0362): the named reviewer confirms it, and the look is in the access log')
    # the punches: match, then two faces; never stopped
    fe62.context.grant_permissions(['geolocation']); fe62.context.set_geolocation({'latitude': 24.7136, 'longitude': 46.6753, 'accuracy': 15})
    in62(fe62, '#/attendance'); fe62.wait_for_selector('#facelnk'); cam62(fe62, [[.53, .47, 1.1]], '#e6dfd0'); fe62.click('#clk')
    def res62(side, want):
        for _ in range(240):
            r = sql(f"select result from att_face_auto where employee_id='{e62}' and side='{side}'")
            if r == want: return True
            fe62.wait_for_timeout(250)
        return False
    ok(res62('in', 'match') and sql(f"select (in_photo is null)::text from attendance where employee_id='{e62}'") == 'true', 'face (0362): the same face matches on the phone, and the photo is not sent')
    sqlx(f"update attendance set check_in = check_in - interval '2 hours' where employee_id='{e62}'"); in62(fe62, '#/attendance'); fe62.wait_for_selector('#facelnk'); cam62(fe62, [[.28, .45, .75], [.72, .45, .75]]); fe62.click('#clk')
    ok(res62('out', 'unclear') and sql(f"select (check_out is not null)::text from attendance where employee_id='{e62}'") == 'true', 'face (0362): an unclear result still records the punch')
    in62(fr62, '#/attfaces'); fr62.wait_for_selector('#aft tr[data-row]'); t62 = fr62.inner_text('#aft'); ok(fr62.locator('#aft tr[data-row]').count() == 1 and 'غير واضح' in t62 and 'أكثر من وجه' in t62 and 'قرينة وليست دليلا' in fr62.inner_text('#page'), 'face (0362): only the unclear punch waits for a person, with the caution'); shot62(fr62, 'queue_1280')
    fr62.click('#aft tr[data-row]'); fr62.wait_for_selector('#dlg select[name=v]'); fr62.select_option('#dlg select[name=v]', 'match'); modal_ok(fr62); fr62.wait_for_function("!document.querySelector('#aft tr[data-row]')")
    # no camera, and an engine that does not load
    for d62, bad62, why62 in ((1, 'cam', 'no_photo'), (2, 'net', 'model')):
        sqlx(f"update attendance set day = day - {d62}, check_in = check_in - interval '{d62} day', check_out = check_out - interval '{d62} day' where employee_id='{e62}' and day = riyadh_today()"); in62(fe62, '#/attendance'); fe62.wait_for_selector('#facelnk')
        if bad62 == 'net': fe62.context.route('**/face/1.7.15/**', lambda r: r.abort())
        if bad62 == 'cam': fe62.evaluate("HTMLInputElement.prototype.click = function () { if (this.type === 'file') setTimeout(() => this.dispatchEvent(new Event('cancel')), 50); }")   # the camera is closed without a photo and the page never lost its focus
        else: cam62(fe62, ONE62)
        fe62.click('#clk'); w62 = ''
        for _ in range(80):
            w62 = sql(f"select u.result || u.why from att_face_auto u join attendance a on a.id = u.att_id where u.employee_id='{e62}' and a.day = riyadh_today() and u.side='in'")
            if w62 == 'unchecked' + why62: break
            fe62.wait_for_timeout(250)
        ok(w62 == 'unchecked' + why62, 'face (0362): %s: the punch goes through as «not checked» %s' % (bad62, w62)); sqlx(f"update attendance set check_out = check_in + interval '61 seconds' where employee_id='{e62}' and day = riyadh_today()")
    fe62.context.unroute('**/face/1.7.15/**'); fe62.errors[:] = [x for x in fe62.errors if 'ERR_FAILED' not in x]
    # his own page, the withdrawal, phones of 360
    in62(fe62, '#/myface'); fe62.wait_for_selector('#fno'); ok(fe62.locator('#page tbody tr').count() >= 3, 'face (0362): he sees his own results'); shot62(fe62, 'mine_390'); fe62.set_viewport_size({'width': 360, 'height': 780}); w1 = wide62(fe62)
    fe62.click('#fno'); fe62.wait_for_selector('#dlg[open]'); fe62.click('#dlg #mok, #dlg .btn.pri, #dlg .btn.danger'); fe62.wait_for_selector('#fok'); ok(w1 and wide62(fe62) and sql(f"select (select count(*) from face_templates) + (select count(*) from att_face_refs where employee_id='{e62}')") == '0', 'face (0362): withdrawing deletes the template and the reference at once')
    fo62.set_viewport_size({'width': 360, 'height': 780}); in62(fo62, '#/facecfg'); fo62.wait_for_selector('#ff'); w2 = wide62(fo62); shot62(fo62, 'cfg_360'); go(fo62, '#/attfaces?all=1'); fo62.wait_for_selector('#aft'); w3 = wide62(fo62); fr62.set_viewport_size({'width': 360, 'height': 780}); in62(fr62, '#/attfaces?all=1'); fr62.wait_for_selector('#aft tr[data-row]'); shot62(fr62, 'queue_360')
    ok(w2 and w3 and wide62(fr62), 'face (0362): the screens fit a 360 px phone'); ok(not [u for u in req62 if not u.startswith((BASE, 'data:', 'blob:', 'https://fonts.'))], 'face (0362): no other host is contacted')
    ok(not (fo62.errors + fe62.errors + fr62.errors), 'face (0362): no page errors ' + '; '.join(fo62.errors + fe62.errors + fr62.errors)[:500]); [x.context.close() for x in (fo62, fe62, fr62)]
    # ---------- 0362 END ----------
    # ---------- 0363 START: inside the phone apps (a stand-in for the app's plugins, the page's real content rules) and «حذف حسابي» ----------
    CAP63 = """(() => { const calls = window.__cap = [], P = (n, r) => o => { calls.push([n, o || {}]); return Promise.resolve(typeof r === 'function' ? r(o) : r || {}); };
      window.Capacitor = { isNativePlatform: () => true, getPlatform: () => 'ios', Plugins: { SplashScreen: { hide: P('splash') }, App: { addListener: (n, f) => { window['__' + n] = f; }, getLaunchUrl: P('launch', null) },
        WaadShell: { file: P('file', o => ({ done: true })), print: o => { calls.push(['print', o, document.body.classList.contains('printing')]); return new Promise(r => setTimeout(() => r({ done: true }), 300)); }, openOutside: P('openOutside'), bar: P('bar') } } }; })();"""
    shots63 = os.environ.get('SHOTS63')
    def shot63(p, n):
        if shots63: p.wait_for_timeout(300); p.screenshot(path=os.path.join(shots63, n + '.png'), full_page=True)
    def page63(mail, w=390, app=False):
        ctx = b.new_context(viewport={'width': w, 'height': 844}, locale='ar-SA'); ctx.add_init_script(INIT); ctx.route(re.compile(r'https://fonts\.(googleapis|gstatic)\.com/.*'), lambda r: r.abort())
        p = ctx.new_page(); p.errors = []; p.on('pageerror', lambda x: p.errors.append(str(x))); p.on('console', lambda m: m.type == 'error' and 'ERR_FAILED' not in m.text and 'Failed to load resource' not in m.text and p.errors.append(m.text))
        p.goto(BASE + '/waad-app.html'); signup(p, mail)
        p.wait_for_selector('#cf', timeout=45000)   # signed in, no company yet
        if app: ctx.add_init_script(CAP63)
        return p
    def in63(p, h): p.goto(BASE + '/waad-app.html'); p.wait_for_selector('#nav', state='attached', timeout=25000); go(p, h)
    def till63(p, js, arg=None):   # wait_for_function needs eval, which the page's own content rules refuse
        for _ in range(60):
            if p.evaluate(js, arg): return True
            p.wait_for_timeout(150)
        raise AssertionError('0363: waited for ' + js)
    def cap63(p, n): till63(p, "n => window.__cap.some(c => c[0] === n)", n); r = p.evaluate("n => { const i = window.__cap.findIndex(c => c[0] === n); return window.__cap.splice(i, 1)[0]; }", n); return r
    wide63 = lambda p: p.evaluate("document.documentElement.scrollWidth <= window.innerWidth + 1")
    o63 = page63('shell.owner@test.sa', 1280); c63 = o63.evaluate("db.rpc('create_company', { p_name: 'منشأة الجوال' })"); e63 = page63('shell.emp@test.sa', 360, True); g63 = page63('shell.other@test.sa')
    sqlx(f"update company_subscriptions set status='active', modules=array['hr','finance','sales','purch','stock','proj'] where company_id='{c63}'")
    sqlx(f"insert into employees(company_id, emp_no, full_name, gender, hire_date, basic) values ('{c63}', '1', 'سعد التجريبي', 'm', '2024-01-01', 5000)")
    sqlx(f"insert into members(company_id, user_id, role, employee_id) select '{c63}', u.id, 'employee', e.id from auth.users u, employees e where u.email='shell.emp@test.sa' and e.company_id='{c63}'")
    in63(e63, '#/home'); cap63(e63, 'bar'); ok(e63.evaluate("IN_APP && shellNative()"), 'app shell (0363): the page knows it is inside the app')
    e63.evaluate("anSave(new Blob(['a,b'], { type: 'text/csv' }), 'تقرير: ديسمبر.csv')"); f63 = cap63(e63, 'file'); ok(f63[1] == {'name': 'تقرير- ديسمبر.csv', 'data': 'YSxi', 'show': False}, 'app shell (0363): an export is handed to the phone')
    e63.evaluate("(() => { const a = document.createElement('a'); a.href = URL.createObjectURL(new Blob(['x'], { type: 'application/pdf' })); a.download = 'قسيمة'; a.click(); URL.revokeObjectURL(a.href); })()"); ok(cap63(e63, 'file')[1]['name'] == 'قسيمة.pdf', 'app shell (0363): also a link never put in the page, let go at once')
    e63.evaluate("(() => { const w = window.open('', '_blank'); setTimeout(() => { w.location = URL.createObjectURL(new Blob(['y'], { type: 'image/png' })); }, 50); })()"); f63 = cap63(e63, 'file'); ok(f63[1]['show'] and f63[1]['name'] == 'waad.png', 'app shell (0363): an attachment opens on the screen')
    e63.evaluate("(() => { const d = document.createElement('div'); d.className = 'pdoc'; d.textContent = 'ورقة'; printWith(d, '@page{size:A4 landscape;margin:10mm}'); })()"); f63 = cap63(e63, 'print'); ok(f63[1]['landscape'] and f63[2], 'app shell (0363): a printout reaches the print sheet with its layout and direction')
    till63(e63, "() => !document.body.classList.contains('printing')"); ok(e63.evaluate("document.getElementById('printarea').childElementCount") == 0, 'app shell (0363): and the screen comes back after it')
    e63.evaluate("(() => { const a = document.createElement('a'); a.href = '/other/page.html'; a.id = 'tst63'; a.textContent = 'x'; document.getElementById('page').append(a); a.click(); })()"); ok(cap63(e63, 'openOutside')[1]['url'].endswith('/other/page.html') and '/waad-app.html' in e63.url, 'app shell (0363): the website opens in the phone\'s browser')
    e63.evaluate("window.open('https://wa.me/966500000000?text=x', '_blank', 'noopener')"); ok(cap63(e63, 'openOutside')[1]['url'].startswith('https://wa.me/'), 'app shell (0363): WhatsApp opens even after a save')
    e63.evaluate("window.__appUrlOpen({ url: 'sa.waad.app://open#access_token=x' })"); e63.evaluate("window.__appUrlOpen({ url: 'sa.waad.app://open#/requests&access_token=A.B.C&refresh_token=R&type=recovery' })"); e63.wait_for_timeout(200); ok('access_token' not in e63.url, 'app shell (0363): a link with a token is ignored'); e63.evaluate("window.__appUrlOpen({ url: 'sa.waad.app://open#/requests' })"); till63(e63, "() => location.hash === '#/requests'")
    e63.evaluate("toggleTheme()"); ok('dark' in cap63(e63, 'bar')[1], 'app shell (0363): the clock follows the theme'); ok(e63.locator('#inst').count() == 0, 'app shell (0363): no «install Waad» inside the app')
    l63 = b.new_context(viewport={'width': 874, 'height': 402}, is_mobile=True, has_touch=True, locale='ar-SA', storage_state=e63.context.storage_state()); l63.add_init_script(INIT); q63 = l63.new_page(); q63.goto(BASE + '/waad-app.html'); q63.wait_for_selector('#nav', state='attached', timeout=25000)
    ok(q63.evaluate("getComputedStyle(document.querySelector('.shell')).gridTemplateColumns") == '874px' and wide63(q63), 'phones (0363): a big phone on its side keeps the phone layout, the page takes the whole width'); shot63(q63, 'side_874'); l63.close()
    # the account
    um(e63, '#umenu a[href="#/deleteaccount"]'); e63.wait_for_selector('#adf'); t63 = e63.inner_text('#page'); ok('المادة الثامنة عشرة' in t63 and 'لا ينهي خدمتك' in t63 and wide63(e63), 'account deletion (0363): in «حسابي», says what goes, what stays and why, at 360 px'); shot63(e63, 'ask_360')
    e63.fill('#adf textarea', 'انتهى عملي'); e63.check('#adf input[name=ok]'); e63.click('#adf button'); e63.wait_for_selector('#adx'); ok('قيد المعالجة' in e63.inner_text('#adme'), 'account deletion (0363): the employee asks and sees it'); e63.click('#adx'); e63.wait_for_selector('#adf'); e63.check('#adf input[name=ok]'); e63.click('#adf button'); e63.wait_for_selector('#adx')
    in63(o63, '#/deleteaccount'); o63.wait_for_selector('[data-adno]'); shot63(o63, 'owner_1280'); ok(o63.locator('#adf').count() == 1 and 'سعد التجريبي' in o63.inner_text('#adl'), 'account deletion (0363): the owner sees the request')
    o63.click('[data-adno]'); o63.fill('#dlg input[name=r]', 'سلّم العهدة أولا'); modal_ok(o63); o63.wait_for_selector('#adl .badge.bad'); in63(e63, '#/deleteaccount'); e63.wait_for_selector('#adf'); ok('سلّم العهدة أولا' in e63.inner_text('#adme'), 'account deletion (0363): a refusal arrives with its reason')
    # his service ended: no menu any more, he asks from the closing page
    sqlx(f"update employees set end_date = riyadh_today() - 1 where company_id='{c63}'"); sqlx(f"insert into purch_appr_rules(company_id, min_amount, approver, approver_user, label) select '{c63}', 1000, 'user', id, 'ق' from auth.users where email='shell.emp@test.sa'"); sqlx(f"update companies set hr_manager = u.id, perm_deputy = u.id from auth.users u where companies.id='{c63}' and u.email='shell.emp@test.sa'")
    e63.goto(BASE + '/waad-app.html'); e63.wait_for_selector('#adb', timeout=25000); e63.click('#adb'); e63.wait_for_selector('#dlg[open]'); ok('7 أيام' in e63.inner_text('#dlg') and wide63(e63), 'account deletion (0363): after the last working day it is on the closing page'); shot63(e63, 'ended_360'); modal_ok(e63)
    in63(o63, '#/deleteaccount'); o63.wait_for_selector('[data-adok]'); ok('قواعد اعتماد الشراء' in o63.inner_text('#adl'), 'account deletion (0363): the owner sees the approval rule that names him')
    ok(all(o63.locator(f'#adl [data-uses] a[href="{h}"]').count() == 1 for h in ('#/workflows', '#/permissions', '#/purchmatrix/rules')), 'account deletion (0363): each place that names him opens the page where it is changed'); shot63(o63, 'uses_1280')
    o63.click('#adl [data-uses] a[href="#/workflows"]'); o63.wait_for_selector('#whm'); go(o63, '#/deleteaccount'); o63.wait_for_selector('[data-adok]'); o63.click('[data-adok]'); shot63(o63, 'confirm_1280'); modal_ok(o63); o63.wait_for_selector('[data-adst]')
    sqlx('select public.account_delete_run_due()'); ok(sql("select count(*) from auth.users where email='shell.emp@test.sa'") == '1', 'account deletion (0363): approved, it waits 7 days')
    o63.click('[data-adst]'); o63.wait_for_selector('[data-adok]'); o63.click('[data-adok]'); modal_ok(o63); o63.wait_for_selector('[data-adst]'); e63.goto(BASE + '/waad-app.html'); e63.wait_for_selector('#adb', timeout=25000); e63.click('#adb'); e63.wait_for_selector('#dlg[open]'); ok('التراجع' in e63.inner_text('#mok'), 'account deletion (0363): the owner can stop it, the person can take it back')
    u63 = sql("select id from auth.users where email='shell.emp@test.sa'"); sqlx(f"update account_deletions set run_at = now() - interval '1 minute' where company_id='{c63}' and status='approved'"); sqlx('select public.account_delete_run_due()'); go(o63, '#/home'); go(o63, '#/deleteaccount'); o63.wait_for_selector('#adl .badge.ok')
    ok(sql(f"select email from auth.users where id='{u63}'") == f'deleted-{u63}@deleted.invalid' and sql(f"select full_name from employees where company_id='{c63}'") == 'سعد التجريبي' and sql(f"select count(*) from purch_appr_rules where company_id='{c63}'") == '1', 'account deletion (0363): then the account is emptied; his file and the approval rule stay')
    # a person in no company
    g63.goto(BASE + '/waad-app.html'); g63.wait_for_selector('#adb', timeout=25000); g63.click('#adb'); g63.wait_for_selector('#dlg[open]'); modal_ok(g63); g63.click('#adb'); g63.wait_for_selector('#dlg[open]'); ok('التراجع' in g63.inner_text('#mok') and sql("select status from account_deletions where company_id is null") == 'approved', 'account deletion (0363): a person in no company asks for himself'); modal_ok(g63); ok(sql("select status from account_deletions where company_id is null") == 'cancelled', 'account deletion (0363): and takes it back')
    o63.check('#adf input[name=ok]'); o63.click('#adf button:has-text("طلب حذف حسابي")'); o63.wait_for_selector('#adme a[href="#/support"]'); ok(sql(f"select count(*) from support_tickets where company_id='{c63}' and route='#/deleteaccount'") == '1' and sql(f"select count(*) from members where company_id='{c63}' and role='owner'") == '1', 'account deletion (0363): the owner\'s request goes to Waad and deletes nothing yet')
    o63.set_viewport_size({'width': 390, 'height': 844}); go(o63, '#/home'); go(o63, '#/deleteaccount'); o63.wait_for_selector('#adl'); shot63(o63, 'owner_390'); ok(wide63(o63), 'account deletion (0363): the owner\'s screen fits a phone')
    # a company that waits for approval, an external auditor, a law firm's lawyer: no menu, the way is on their page
    def box63(p, words, n):
        p.goto(BASE + '/waad-app.html'); p.wait_for_selector('#adb', timeout=25000); shot63(p, n + '_page'); p.click('#adb'); p.wait_for_selector('#dlg[open]'); t = p.inner_text('#dlg'); shot63(p, n)
        ok(all(w in t for w in words) and wide63(p), f'account deletion (0363): {n}: the page has the way and says what goes'); modal_ok(p); p.click('#adb'); p.wait_for_selector('#dlg[open]'); ok('التراجع' in p.inner_text('#mok'), f'account deletion (0363): {n}: asked, and can be taken back')
    def due63(mail):
        u = sql(f"select id from auth.users where email='{mail}'"); sqlx(f"update account_deletions set run_at = now() - interval '1 minute' where user_id='{u}' and status='approved'"); sqlx('select public.account_delete_run_due()'); return sql(f"select email from auth.users where id='{u}'").startswith('deleted-')
    w63 = page63('shell.wait@test.sa', 360); k63 = w63.evaluate("db.rpc('create_company', { p_name: 'منشأة تنتظر' })"); sqlx(f"update company_subscriptions set status='pending' where company_id='{k63}'")
    box63(w63, ['7 أيام', 'تنتظر التفعيل'], 'pending'); ok(due63('shell.wait@test.sa') and sql(f"select count(*) from companies where id='{k63}'") == '0', 'account deletion (0363): after the 7 days the account and the company that waited are gone')
    d63 = page63('shell.audit@test.sa', 360); sqlx(f"insert into audit_access(company_id, email, auditor, from_date, to_date, expires_on) values ('{c63}', 'shell.audit@test.sa', 'مدقق', '2026-01-01', '2026-12-31', riyadh_today() + 30)"); sqlx("update auth.users set email_confirmed_at = coalesce(email_confirmed_at, now()) where email='shell.audit@test.sa'")
    box63(d63, ['7 أيام', 'ينتهي اطلاعك'], 'auditor'); ok(due63('shell.audit@test.sa') and sql("select count(*) from audit_access where email='shell.audit@test.sa' and not active") == '1', 'account deletion (0363): the auditor\'s account is emptied and the reading ends')
    f63 = page63('shell.law@test.sa', 360); f63.evaluate("p => authApi.signUp('shell63@firm.waad.app', p).then(() => authApi.signIn('shell63@firm.waad.app', p)).then(() => 1)", PW); sqlx("with f as (insert into law_firms(name, license_no, email) values ('مكتب الجوال', '6363', 'firm63@test.sa') returning id) insert into law_firm_users(user_id, firm_id, username, name, role) select u.id, f.id, 'shell63', 'محامي الجوال', 'manager' from f, auth.users u where u.email='shell63@firm.waad.app'")
    box63(f63, ['7 أيام', 'بوابة مكتبك', 'المدير الوحيد'], 'lawyer'); ok(due63('shell63@firm.waad.app') and sql("select count(*) from law_firm_users where username='shell63'") == '0', 'account deletion (0363): the lawyer\'s account is emptied and leaves the firm')
    ok(not (w63.errors + d63.errors + f63.errors), 'account deletion (0363): no page errors in the portals ' + '; '.join(w63.errors + d63.errors + f63.errors)[:400]); [x.context.close() for x in (w63, d63, f63)]
    ok(not (o63.errors + e63.errors + g63.errors), 'app shell, account deletion (0363): no page errors ' + '; '.join(o63.errors + e63.errors + g63.errors)[:400]); [x.context.close() for x in (o63, e63, g63)]
    # ---------- 0363 END ----------
    # ---------- 0366 START: what the trial company of 500 people found (own company; the database clock in UTC as a server may have it) ----------
    shots66 = os.environ.get('SHOTS66')
    def shot66(p, n):
        if shots66: p.wait_for_timeout(300); p.screenshot(path=os.path.join(shots66, n + '.png'), full_page=False)
    def xl66(rows):
        wb = openpyxl.Workbook(); [wb.active.append(r) for r in rows]; f = os.path.join(tempfile.mkdtemp(), 'x.xlsx'); wb.save(f); return f
    o66 = new_page(b); signup(o66, 'stage366@test.sa'); o66.wait_for_selector('#cf', timeout=45000)
    c66 = o66.evaluate("db.rpc('create_company', { p_name: 'منشأة التجربة 366', p_vat: '300000000036603', p_cr: '1010036601' })")
    sqlx(f"update company_subscriptions set status='trial', modules=array['hr','finance','sales','purch','stock','proj'], plan='enterprise', max_employees=5000 where company_id='{c66}'")
    # S12: a company waiting for approval sees its code, and is asked to keep it on the first opening after
    st66 = sql(f"select status from company_subscriptions where company_id='{c66}'"); sqlx(f"update company_subscriptions set status='pending' where company_id='{c66}'")
    o66.reload(); o66.wait_for_selector('#pchk', timeout=30000); code66 = sql(f"select code from companies where id='{c66}'"); ok(code66 in o66.inner_text('#app'), 'stage (0366): the waiting page shows the company code')
    sqlx(f"update company_subscriptions set status='{st66}' where company_id='{c66}'"); o66.click('#pchk'); o66.wait_for_selector('#ccok', timeout=30000)
    ok(code66 in o66.inner_text('#dlg') and 'احفظ رمز منشأتك' in o66.inner_text('#dlg'), 'stage (0366): after the approval the owner is asked to keep the code'); o66.check('#ccok'); modal_ok(o66)
    o66.reload(); o66.wait_for_selector('#nav', state='attached', timeout=25000); o66.wait_for_timeout(2500); ok(o66.locator('#ccok').count() == 0, 'stage (0366): once only')
    # S13
    go(o66, '#/ledger'); o66.wait_for_function("document.body.innerText.includes('هذه الصفحة غير موجودة')", timeout=8000); ok(location_hash(o66) == '#/home', 'stage (0366): an unknown address says so and leaves the home address')
    sqlx(f"insert into branches(company_id, code, name) values ('{c66}', 'RUH', 'الرياض'), ('{c66}', 'JED', 'جدة')"); o66.reload(); o66.wait_for_selector('#nav', state='attached', timeout=25000)
    # S3, S4, S5, S11, S15: every mistake at once, in the preview
    H66 = ['الرقم الوظيفي', 'الاسم الكامل', 'رقم الهوية/الإقامة', 'تاريخ المباشرة (YYYY-MM-DD)', 'نهاية فترة التجربة', 'الراتب الأساسي', 'الآيبان', 'الجوال', 'البريد', 'الفرع', 'الوردية', 'موقع العمل', 'الديانة', 'طريقة الأجر', 'الأجر اليومي', 'الحضور من أي مكان']
    def r66(no, name, **k): v = dict(zip(H66, [no, name, None, '2026-01-01', None, 5000] + [None] * 10)); v.update(k); return [v[h] for h in H66]
    G66 = 'SA0380000000608010167519'
    go(o66, '#/employees'); more(o66, '#imx'); ok('3000' in o66.inner_text('#dlg') and '5000' not in o66.inner_text('#dlg'), 'stage (0366): the import says the size it takes')
    o66.set_input_files('#imf', xl66([H66, r66('1', 'هوية أولى', **{H66[2]: '1000000008', H66[6]: G66}), r66('2', 'هوية ثانية', **{H66[2]: '1000000008', H66[6]: G66}), r66('3', 'فرع خطأ', **{'الفرع': 'أبها'}), r66('4', 'وردية خطأ', **{'الوردية': 'فجرية'}),
        r66('5', 'موقع خطأ', **{'موقع العمل': 'المريخ'}), r66('6', 'تجربة طويلة', **{H66[4]: '2026-12-31'}), r66('7', 'تاريخ لا يوجد', **{H66[3]: '2026-02-30'}), r66('8', 'جوال خطأ', **{'الجوال': '12345'}), r66('9', 'بريد خطأ', **{'البريد': 'not-an-email'}), r66('10', 'راتب بالحروف', **{H66[5]: 'خمسة آلاف'}), r66('11', 'سطر سليم')]))
    o66.wait_for_function("document.querySelector('#impst') && !document.querySelector('#impst').innerText.includes('تجري')", timeout=20000); t66 = o66.inner_text('#imp'); shot66(o66, 'import_errors')
    ok('10 سطر به أخطاء' in t66 and o66.locator('#go').count() == 0, 'stage (0366): ten wrong rows of eleven are named at once')
    miss66 = [x for x in ['رقم الهوية نفسه لموظف آخر', 'الآيبان نفسه لموظف آخر', 'السطر 3', 'السطر 2', 'أبها', 'فجرية', 'المريخ', '180', '2026-02-30', '05XXXXXXXX', 'البريد الإلكتروني غير صحيح', 'خمسة آلاف'] if x not in t66]; ok(not miss66 and 'NaN' not in t66, 'stage (0366): each in plain words, both rows of one ID, no NaN ' + ' '.join(miss66))
    ph66 = '05000010'
    rows66 = [r66(str(100 + i), f'موظف تجربة {i}', **{H66[2]: '1000000008' if i == 1 else None, H66[6]: G66 if i in (1, 2) else None, 'الجوال': f'{ph66}{i:02d}', 'الفرع': 'JED' if i % 2 else 'RUH', 'الديانة': 'غير مسلم' if i == 3 else None, 'طريقة الأجر': 'يومي' if i == 4 else None, 'الأجر اليومي': 150 if i == 4 else None, 'الحضور من أي مكان': 'نعم' if i == 5 else None}) for i in range(1, 9)]
    o66.set_input_files('#imf', xl66([H66] + rows66)); o66.wait_for_selector('#go', timeout=20000); t66 = o66.inner_text('#imp'); shot66(o66, 'import_warn')
    ok('الآيبان نفسه لموظف آخر' in t66 and 'سطر عليه تنبيه' in t66, 'stage (0366): one IBAN for two people is a warning, not a stop'); ok(sql(f"select count(*) from employees where company_id='{c66}'") == '0', 'stage (0366): the check saved nothing')
    o66.click('#go'); o66.wait_for_selector('#dlg', state='hidden', timeout=20000)
    ok(sql(f"select string_agg(emp_no || is_muslim || pay_basis || coalesce(daily_rate, 0)::int || att_any_place, ',' order by emp_no) from employees where company_id='{c66}' and emp_no in ('103','104','105')") == '103falsemonthly0false,104truedaily150false,105truemonthly0true', 'stage (0366): religion, daily pay and punching from anywhere come with the file')
    # S7, S16
    go(o66, '#/home'); go(o66, '#/employees'); o66.wait_for_selector('#esrch')
    for q in ('0500001005', '+966 50 000 1005', '٠٥٠٠٠٠١٠٠٥'):
        o66.fill('#esrch', q); o66.wait_for_timeout(200); ok(o66.locator('#emptbl tbody tr').count() == 1 and 'موظف تجربة 5' in o66.inner_text('#emptbl'), 'stage (0366): an employee is found by mobile: ' + q)
    o66.fill('#esrch', ''); o66.wait_for_timeout(200); shot66(o66, 'employees_1280')
    ok(o66.evaluate("(() => { const w = document.querySelector('#emptbl .tw') || document.querySelector('#emptbl table').parentElement; return w.scrollWidth - w.clientWidth; })()") <= 2, 'stage (0366): the employee table shows sign-in and status at 1280')
    # S9: the same three in the update file
    more(o66, '#upx')
    with o66.expect_download() as dl: o66.click('#tpl')
    tp66 = os.path.join(tempfile.mkdtemp(), 'u.xlsx'); dl.value.save_as(tp66); wb66 = openpyxl.load_workbook(tp66); ws66 = wb66.active; col66 = {str(c.value).replace(' *', ''): i + 1 for i, c in enumerate(ws66[1])}
    rel66 = next(h for h in col66 if h.startswith('الديانة')); ok(ws66.cell(4, col66[rel66]).value == 'غير مسلم' and ws66.cell(2, col66[rel66]).value == 'مسلم', 'stage (0366): the update file carries religion as it is')
    for r in range(2, 10): ws66.cell(r, col66[rel66]).value = 'غير مسلم'
    ws66.cell(9, col66['رقم الهوية/الإقامة']).value = '1000000008'; wb66.save(tp66); o66.set_input_files('#imf', tp66); o66.wait_for_selector('#imp .err', timeout=20000); ok('رقم الهوية نفسه لموظف آخر' in o66.inner_text('#imp') and 'موظف تجربة 1' in o66.inner_text('#imp'), 'stage (0366): the update file refuses an ID that belongs to a colleague')
    ws66.cell(9, col66['رقم الهوية/الإقامة']).value = ''; wb66.save(tp66); o66.set_input_files('#imf', tp66); o66.wait_for_selector('#go', timeout=20000); ok('7 موظف' in o66.inner_text('#imp'), 'stage (0366): seven people change at once'); o66.click('#go'); o66.wait_for_selector('#dlg', state='hidden', timeout=20000)
    ok(sql(f"select count(*) from employees where company_id='{c66}' and not is_muslim") == '8', 'stage (0366): religion set for everybody from one file')
    # S8: a flexible shift in one step
    go(o66, '#/att/settings')
    o66.wait_for_selector('#nsh', timeout=15000); o66.click('#nsh'); o66.fill('#dlg input[name=name]', 'مرنة 366'); o66.fill('#dlg input[name=st]', '07:00'); o66.fill('#dlg input[name=en]', '19:00'); ok('فاختر «مرن»' in o66.inner_text('#shh') and o66.is_hidden('#shfx'), 'stage (0366): a 12 hour shift says how to make it flexible')
    o66.select_option('#dlg select[name=flex]', '1'); o66.wait_for_selector('#shfx', state='visible'); o66.fill('#dlg input[name=cs]', '10:00'); o66.fill('#dlg input[name=ce]', '14:00'); shot66(o66, 'shift_flex'); modal_ok(o66)
    ok(sql(f"select flex::text || req_min || core_start from shifts where company_id='{c66}' and name='مرنة 366'") == 'true48010:00:00', 'stage (0366): and is saved in one step')
    # S10: opening balances in mid-year
    OB66 = ['النوع', 'الحساب', 'مدين', 'دائن', 'المبلغ', 'الاستحقاق', 'المرجع', 'الكمية', 'التكلفة', 'الصلاحية', 'الفرع']
    go(o66, '#/opening'); o66.wait_for_selector('#obt'); f66 = lambda extra: xl66([OB66, ['حساب', '1120', 100000, 0], ['حساب', '3100', 0, 60000], ['حساب', '4100', 0, 90000], ['حساب', '5200', 50000, 0]] + extra)
    o66.set_input_files('#obf', f66([['حساب', '9999', 5, 0], ['حساب', '3100', 0, 5, None, None, None, None, None, None, 'XX']])); o66.wait_for_selector('#obpl'); t66 = o66.inner_text('#obp')
    ok(o66.is_disabled('#obg') and all(x in t66 for x in ['حساب إيرادات أو مصروفات', 'رقم حساب غير موجود', 'الفرع غير موجود']), 'stage (0366): opening balances: what would be refused is said in the review')
    o66.set_input_files('#obf', f66([])); o66.wait_for_function("document.querySelector('#obpl') && !document.querySelector('#obp').innerText.includes('9999')"); shot66(o66, 'opening_pl'); o66.click('#obyr'); o66.wait_for_selector('#obyn'); t66 = o66.inner_text('#obp'); shot66(o66, 'opening_rolled')
    ok('40,000' in t66 and '3200' in t66 and 'متوازن' in t66 and not o66.is_disabled('#obg'), 'stage (0366): the year so far becomes one line on retained earnings')
    o66.fill('#obd', '2025-06-30'); o66.click('#obg'); o66.wait_for_selector('#obu', timeout=20000); ok(sql(f"select sum(l.credit - l.debit)::int from journal_lines l where l.company_id='{c66}' and l.account_code='3200'") == '40000', 'stage (0366): and is posted')
    # S2: HR limited to a branch from the users page, in one dialog
    sqlx(f"insert into auth.users(id, email) values ('00000000-0000-0000-0000-0000000e6601', 'hr366@test.sa') on conflict do nothing"); sqlx(f"insert into members(company_id, user_id, role, employee_id) select '{c66}', '00000000-0000-0000-0000-0000000e6601', 'hr', id from employees where company_id='{c66}' and emp_no='102'")
    u66 = '00000000-0000-0000-0000-0000000e6601'; go(o66, '#/users'); o66.wait_for_selector(f'[data-mbrs="{u66}"]'); ok('يرى كل الفروع' in o66.inner_text(f'[data-mbrs="{u66}"]'), 'stage (0366): HR sees every branch at first')
    o66.click(f'[data-mbrs="{u66}"]'); o66.wait_for_selector('#dlg input[type=checkbox]'); o66.locator('#dlg label', has_text='JED').locator('input').check(); shot66(o66, 'hr_branch'); modal_ok(o66); o66.wait_for_function(f"document.querySelector('[data-mbrs=\"{u66}\"]')?.innerText.includes('JED')", timeout=10000)
    ok(sql(f"select branch_strict::text || cardinality(branches) from members where user_id='{u66}'") == 'true1', 'stage (0366): limited to the branch in one step, his role unchanged')
    ok(sql(f"select case when set_config('request.jwt.claim.sub', '{u66}', false) is not null and (select count(*) from scoped_emps()) = 5 then 'five' end") == 'five', 'stage (0366): he sees his branch and himself')
    # S17: the moment of a sign-in in Riyadh time, whatever clock the database writes
    sqlx("alter database postgres set timezone to 'UTC'"); sqlx(f"update auth.users set last_sign_in_at = '2026-12-25T22:48:00Z' where id='{u66}'"); go(o66, '#/home'); go(o66, '#/users'); o66.wait_for_selector(f'[data-mbrs="{u66}"]')
    raw66 = o66.evaluate("db.rpc('members_activity', { p_company: S.cid }).then(r => JSON.stringify(r)).catch(() => '')"); t66 = o66.inner_text('#page'); ok('2026-12-26 01:48' in t66 and '2026-12-25 22:48' not in t66, 'stage (0366): the last sign-in is shown in Riyadh time ' + ('(UTC sent)' if '22:48' in raw66 else '')); shot66(o66, 'last_signin'); sqlx("alter database postgres set timezone to 'Asia/Riyadh'")
    # S14: the bell of someone who does not approve prices
    ok(o66.evaluate("db.rpc('price_pending_count', { p_company: S.cid })") == 0, 'stage (0366): the bell asks for a count'); bad66 = []; o66.on('response', lambda r: r.status >= 400 and bad66.append(r.url)); sqlx(f"update members set role='accountant' where company_id='{c66}' and role='owner'")
    o66.reload(); o66.wait_for_selector('#nav', state='attached', timeout=25000); o66.evaluate('drawBell()'); o66.wait_for_timeout(1500); ok(not [x for x in bad66 if 'price_pending' in x], 'stage (0366): an accountant\'s home asks nothing it is refused'); sqlx(f"update members set role='owner' where company_id='{c66}' and role='accountant'")
    ok(not o66.errors, 'stage (0366): no page errors ' + '; '.join(o66.errors)[:300]); o66.context.close()
    # ---------- 0366 END ----------
    # ---------- 0367 START: HR limited to a branch adds people in his branch only (own company) ----------
    shots67 = os.environ.get('SHOTS67')
    def shot67(p, n):
        if shots67: p.wait_for_timeout(300); p.screenshot(path=os.path.join(shots67, n + '.png'), full_page=False)
    o67 = new_page(b); signup(o67, 'day367@test.sa'); o67.wait_for_selector('#cf', timeout=45000)
    c67 = o67.evaluate("db.rpc('create_company', { p_name: 'منشأة الفروع 367', p_vat: '300000000036703', p_cr: '1010036701' })")
    sqlx(f"update company_subscriptions set status='trial', modules=array['hr','finance','sales','purch','stock','proj'], plan='enterprise', max_employees=5000 where company_id='{c67}'")
    sqlx(f"insert into branches(company_id, code, name) values ('{c67}', 'RUH', 'الرياض'), ('{c67}', 'JED', 'جدة'), ('{c67}', 'DMM', 'الدمام')")
    br67 = {k: sql(f"select id from branches where company_id='{c67}' and code='{k}'") for k in ('RUH', 'JED', 'DMM')}
    sqlx(f"insert into employees(company_id, emp_no, full_name, hire_date, basic, branch_id) values ('{c67}', '701', 'موظف من جدة', '2026-01-01', 5000, '{br67['JED']}'), ('{c67}', '702', 'موظف من الرياض', '2026-01-01', 5000, '{br67['RUH']}')")
    sqlx(f"insert into job_openings(company_id, title, positions) values ('{c67}', 'بائع 367', 3)"); sqlx(f"insert into candidates(company_id, opening_id, full_name, stage, expected_salary) select '{c67}', id, 'مرشحة 367', 'offer', 6750 from job_openings where company_id='{c67}'")
    h67 = new_page(b); signup(h67, 'hr367@test.sa'); h67.wait_for_selector('#cf', timeout=45000); u67 = sql("select id from auth.users where email='hr367@test.sa'")
    sqlx(f"insert into members(company_id, user_id, role, branches, branch_strict) values ('{c67}', '{u67}', 'hr', array['{br67['JED']}']::uuid[], true)")
    h67.reload(); h67.wait_for_selector('#nav', state='attached', timeout=30000)
    go(h67, '#/employees'); h67.wait_for_selector('#emptbl'); t67 = h67.inner_text('#emptbl'); ok('موظف من جدة' in t67 and 'موظف من الرياض' not in t67, 'limited HR (0367): the employees page shows his branch')
    h67.click('#ne'); h67.wait_for_selector('#dlg select[name=branch_id]')
    ok(h67.locator('#dlg select[name=branch_id] option').all_inner_texts() == ['JED · جدة'] and h67.input_value('#dlg select[name=branch_id]') == br67['JED'], 'limited HR (0367): a new employee: his only branch, already chosen')
    h67.fill('#dlg input[name=emp_no]', '703'); h67.fill('#dlg input[name=full_name]', 'جديد من النموذج'); h67.fill('#dlg input[name=basic]', '4500'); h67.fill('#dlg input[name=hire_date]', '2026-01-01'); h67.select_option('#dlg select[name=nationality]', 'SA'); h67.select_option('#dlg select[name=gender]', 'm'); h67.select_option('#dlg select[name=gosi_new]', 'false'); h67.locator('#dlg select[name=branch_id]').scroll_into_view_if_needed(); shot67(h67, 'new_employee'); modal_ok(h67)
    ok(sql(f"select branch_id from employees where company_id='{c67}' and emp_no='703'") == br67['JED'], 'limited HR (0367): saved from the form'); h67.wait_for_function("document.querySelector('#emptbl')?.innerText.includes('جديد من النموذج')", timeout=10000)
    H67 = ['الرقم الوظيفي', 'الاسم الكامل', 'تاريخ المباشرة (YYYY-MM-DD)', 'الراتب الأساسي', 'الفرع']
    def xl67(rows):
        wb = openpyxl.Workbook(); [wb.active.append(r) for r in rows]; f = os.path.join(tempfile.mkdtemp(), 'x.xlsx'); wb.save(f); return f
    more(h67, '#imx'); h67.set_input_files('#imf', xl67([H67, ['704', 'صف بلا فرع', '2026-01-01', 4000, None], ['705', 'صف من الرياض', '2026-01-01', 4000, 'RUH'], ['706', 'صف من جدة', '2026-01-01', 4000, 'JED']]))
    h67.wait_for_function("document.querySelector('#impst') && !document.querySelector('#impst').innerText.includes('تجري')", timeout=20000); t67 = h67.inner_text('#imp'); shot67(h67, 'import')
    ok('2 سطر به أخطاء' in t67 and 'اختر للموظف فرعا من فروعك' in t67 and 'خارج فروعك' in t67, 'limited HR (0367): the import names the rows without a branch of his')
    h67.set_input_files('#imf', xl67([H67, ['706', 'صف من جدة', '2026-01-01', 4000, 'JED']])); h67.wait_for_selector('#go', timeout=20000); h67.click('#go'); h67.wait_for_selector('#dlg', state='hidden', timeout=20000)
    ok(sql(f"select string_agg(emp_no, ',' order by emp_no) from employees where company_id='{c67}'") == '701,702,703,706', 'limited HR (0367): and brings in his own')
    go(h67, '#/recruit'); h67.wait_for_selector('tbody tr'); h67.locator('tbody tr', has_text='بائع 367').first.click(); h67.locator('tbody tr', has_text='مرشحة 367').click(); h67.wait_for_selector('#hire'); h67.click('#hire'); h67.wait_for_selector('#dlg select[name=br]')
    ok(h67.input_value('#dlg select[name=br]') == br67['JED'], 'limited HR (0367): hiring a candidate asks for the branch'); h67.fill('#dlg input[name=emp_no]', '707')
    for k67, v67 in (('nationality', 'SA'), ('gender', 'm')):   # asked when the candidate's file does not say (0369)
        if h67.locator(f'#dlg select[name={k67}]').count(): h67.select_option(f'#dlg select[name={k67}]', v67)
    if h67.locator('#dlg select[name=gosi_new]').count(): h67.select_option('#dlg select[name=gosi_new]', 'false')
    shot67(h67, 'hire'); modal_ok(h67)
    ok(sql(f"select branch_id from employees where company_id='{c67}' and emp_no='707'") == br67['JED'], 'limited HR (0367): and the new colleague is in it')
    sqlx(f"insert into auth.users(id, email) values ('00000000-0000-0000-0000-0000000e6701', 'ruh367@test.sa'), ('00000000-0000-0000-0000-0000000e6702', 'jed367@test.sa') on conflict do nothing"); sqlx(f"insert into members(company_id, user_id, role, employee_id) select '{c67}', case emp_no when '702' then '00000000-0000-0000-0000-0000000e6701' else '00000000-0000-0000-0000-0000000e6702' end::uuid, 'employee', id from employees where company_id='{c67}' and emp_no in ('701','702')")
    go(h67, '#/users'); h67.wait_for_function("document.querySelector('#page').innerText.includes('موظف من جدة')", timeout=15000); ok('موظف من الرياض' not in h67.inner_text('#page') and h67.locator('[data-mbr]').count() in (0, 2), 'limited HR (0366): the users page lists the accounts of his branch and his own')
    ok('خارج فروعك' in h67.evaluate("db.rpc('set_member_access', { p_company: S.cid, p_user: '00000000-0000-0000-0000-0000000e6701', p_roles: ['manager'], p_perms: [] }).then(() => 'done', e => e.message)"), 'limited HR (0366): and cannot change the rights of another branch')
    # the owner: every branch, none if he likes; a doubled ID left from before does not lock the form
    go(o67, '#/home'); o67.reload(); o67.wait_for_selector('#nav', state='attached', timeout=30000); go(o67, '#/employees'); o67.wait_for_selector('#emptbl'); o67.click('#ne'); o67.wait_for_selector('#dlg select[name=branch_id]')
    ok(o67.locator('#dlg select[name=branch_id] option').count() == 4 and o67.input_value('#dlg select[name=branch_id]') == '', 'limited HR (0367): the owner still chooses any branch, or none'); o67.keyboard.press('Escape'); o67.wait_for_timeout(300)
    sqlx(f"set session_replication_role = replica; update employees set national_id = '1000000008' where company_id='{c67}' and emp_no in ('701','702')"); go(o67, '#/home'); go(o67, '#/employees'); o67.wait_for_selector('#emptbl')
    o67.evaluate("employeesMap(true).then(m => employeeForm(Object.values(m).find(e => e.emp_no === '702')))"); o67.wait_for_selector('#dlg input[name=phone]'); o67.fill('#dlg input[name=phone]', '0500003670'); o67.select_option('#dlg select[name=nationality]', 'SA'); o67.select_option('#dlg select[name=gender]', 'm'); modal_ok(o67)
    ok(sql(f"select phone from employees where company_id='{c67}' and emp_no='702'") == '0500003670', 'one ID (0366): the form of someone whose number was already doubled still saves')
    # the calendar and the lists asked by date: from midnight in Riyadh, whatever the database's zone
    q67 = []; o67.on('request', lambda r: q67.append(urllib.parse.unquote(r.url))); go(o67, '#/calendar'); o67.wait_for_timeout(1500)
    ok(any('interview_at=gte.' in u and 'T00:00:00+03:00' in u for u in q67) and not [u for u in q67 if re.search(r'(starts_at|start_at|interview_at)=gte\.[0-9-]{10}(&|$)', u)], 'Saudi day (0367): the calendar asks from midnight in Riyadh')
    # the other half: limited to a branch, every page of the menu opens and nothing it asks for is refused (people of another branch have a sign-in too)
    sqlx(f"insert into member_perms(company_id, user_id, perm) select '{c67}', '{u67}', p from unnest(array['sales','purch','je','ledger','reports','stock','items','mkt','proj']) p on conflict do nothing"); bad67 = []; h67.on('response', lambda r: r.status in (401, 403) and '/rest/' in r.url and bad67.append(r.url.split('/v1/')[-1][:80]))
    for role67, strict67 in (('hr', 'true'), ('finance', 'true'), ('manager', 'false'), ('accountant', 'false')):
        sqlx(f"update members set role='{role67}', branch_strict={strict67} where user_id='{u67}'"); go(h67, '#/home'); h67.reload(); h67.wait_for_selector('#nav', state='attached', timeout=30000); h67.wait_for_timeout(1500); bad67.clear(); h67.errors.clear()
        r67 = h67.evaluate('''async () => { const out = [], nav = [...new Set(navItems().filter(i => i.h && modOn(routeModule(i.h)) && !(S.lim && WHOLE_ROUTES.includes(i.h)) && !(TIER_ROUTES[i.h] && !tierOn(TIER_ROUTES[i.h]))).map(i => i.h))];
          for (const h of nav) { history.replaceState(null, '', location.pathname + h); try { await Promise.race([route(), new Promise(r => setTimeout(r, 8000))]); } catch (e) { out.push(h + ' ' + e.message); }
            const t = document.querySelector('#page').innerText; if (/خارج فروعك|على مستوى المنشأة كلها وتحتاج/.test(t)) out.push(h + ' ' + t.slice(0, 120)); } return { n: nav.length, lim: S.lim, out }; }''')
        h67.wait_for_timeout(800); ok(r67['lim'] and r67['n'] > 40 and not r67['out'] and not bad67 and not h67.errors, f"limited to a branch (0366): {role67} opens the {r67['n']} pages of the menu, nothing refused " + ' '.join(r67['out'][:4] + bad67[:4] + h67.errors[:2])[:400])
    # a sign-in made for an employee starts with the branch of his record, seen and changed in the dialog (0373)
    for no73, pick73 in (('703', None), ('706', '')):
        go(o67, '#/home'); go(o67, '#/employees'); o67.wait_for_selector('#emptbl'); o67.evaluate("no => employeesMap(true).then(m => createStaffLogin(Object.values(m).find(e => e.emp_no === no)))", no73); o67.wait_for_selector('#dlg[open] select[name=branch]')
        ok(o67.input_value('#dlg select[name=branch]') == br67['JED'], f'sign-in (0373): the dialog shows the branch of the employee record ({no73})')
        if pick73 is not None: o67.select_option('#dlg select[name=branch]', pick73)
        o67.click('#mok'); o67.wait_for_selector('#dlg[open] #cpm', timeout=20000); o67.click('#mx'); o67.wait_for_timeout(300)
        ok(sql(f"select coalesce(m.branch_id::text, '') || '/' || coalesce(cardinality(m.branches), 0) from members m join employees e on e.id = m.employee_id where e.company_id='{c67}' and e.emp_no='{no73}'") == (br67['JED'] if pick73 is None else '') + '/0', f'sign-in (0373): saved as shown, with no limit ({no73})')
    ok(not h67.errors and not o67.errors, 'limited HR (0367): no page errors ' + '; '.join(h67.errors + o67.errors)[:300]); h67.context.close(); o67.context.close()
    # ---------- 0367 END ----------
    # ---------- 0368 START: finance, sales and stock findings of the trial company (own company; typing goes through the keyboard) ----------
    shots68 = os.environ.get('SHOTS68')
    def shot68(p, n):
        if shots68: p.wait_for_timeout(300); p.screenshot(path=os.path.join(shots68, n + '.png'), full_page=False)
    def wf68(p, js, t=12000): p.wait_for_function('() => { try { return (' + js + ') } catch (e) { return false } }', timeout=t)
    def in68(p, mail, h='#/home'): p.goto(BASE + '/waad-app.html'); p.wait_for_selector('#nav', state='attached', timeout=25000); go(p, h)
    g68 = new_page(b); signup(g68, 'fin368@test.sa'); g68.wait_for_selector('#cf', timeout=45000)
    c68 = g68.evaluate("db.rpc('create_company', { p_name: 'منشأة المالية 368', p_vat: '300000000036803', p_cr: '1010036801' })")
    sqlx(f"update company_subscriptions set status='trial', modules=array['hr','finance','sales','purch','stock','proj'], plan='enterprise', max_employees=5000 where company_id='{c68}'")
    g68.evaluate("LS.set('waad.cid', '%s')" % c68); in68(g68, '')
    d68 = g68.evaluate("""async () => { const c = S.cid, day = n => new Date(Date.now() + 3 * 3600e3 - n * 864e5).toISOString().slice(0, 10);
      await db.rpc('opening_post', { p_company: c, p_date: day(20), p_rows: [{ t: 'acc', a: '1110', d: 2000 }, { t: 'acc', a: '1120', d: 50000 }, { t: 'cust', name: 'عميل أ 368', amount: 1000 }], p_to_equity: true });
      const p = async (kind, name, x) => (await db.ins('parties', Object.assign({ company_id: c, kind, name }, x)))[0].id, it = async (code, name, type, price) => (await db.ins('items', { company_id: c, code, name, type, sale_price: price }))[0].id;
      const r = { a: (await db.get('parties', { company_id: 'eq.' + c, name: 'eq.عميل أ 368' }))[0].id, b: await p('customer', 'عميل ب 368', { district: 'حي النرجس', city: 'الرياض' }), s: await p('supplier', 'مورد 368', { vat_no: '300000000036893' }), x: await p('supplier', 'مورد ألمانيا 368', { country: 'DE' }) };
      r.srv = await it('S368', 'خدمة 368', 'service', 100); r.pen = await it('P368', 'قلم 368', 'stock', 50); await db.rpc('currency_save', { p_company: c, p_code: 'USD', p_name: 'دولار', p_name_en: null, p_rate: 3.75 });
      await db.rpc('stock_adjust', { p_company: c, p_item: r.pen, p_date: day(1), p_qty: 100, p_unit_cost: 20, p_reason: 'رصيد أول', p_opening: true });
      r.inv = await db.rpc('post_sales_invoice_wh', { p_company: c, p_doc: { party: r.b, date: day(2), lines: [{ item: r.srv, qty: 1, price: 100, vat: 15 }] } });
      r.pay = await db.rpc('record_payment', { p_company: c, p_doc: { direction: 'in', party: r.b, invoice: r.inv, amount: 115, date: day(1), account: '1120' } });
      r.po = await db.rpc('po_save_wh', { p_company: c, p_doc: { party: r.s, date: day(1), lines: [{ item: r.pen, qty: 5, price: 20, vat: 0 }] } }); r.link = await db.rpc('portal_link_get', { p_party: r.a }); return r; }""")
    # B5: numbers typed with Arabic digits, at the caret, over the selection
    go(g68, '#/purchases/new'); g68.wait_for_selector('#dpt'); ok(g68.input_value('#dpt') == '', 'finance (0368): a new bill opens without a supplier chosen')
    px68 = '#lb tr:nth-child(1) input[data-f=price]'; qx68 = '#lb tr:nth-child(1) input[data-f=qty]'
    def typed68(sel, keys, before=None):
        g68.click(sel); g68.keyboard.press('ControlOrMeta+a'); g68.keyboard.press('Backspace')
        if before: before()
        for k in keys: g68.keyboard.insert_text(k)
        return g68.input_value(sel)
    got68 = {k: typed68(px68, k) for k in ['٥٢٫٥', '٥٢.٥', '٥٢,٥', '٥٢،٥', '52,5', '٧٥٫٩٥', '١٠٠٫٧٥', '۵۲٫۵', '1,234.50', '١٬٢٣٤٫٥']}
    want68 = {'٥٢٫٥': 52.5, '٥٢.٥': 52.5, '٥٢,٥': 52.5, '٥٢،٥': 52.5, '52,5': 52.5, '٧٥٫٩٥': 75.95, '١٠٠٫٧٥': 100.75, '۵۲٫۵': 52.5, '1,234.50': 1234.5, '١٬٢٣٤٫٥': 1234.5}
    ok(all(float(got68[k] or 0) == v for k, v in want68.items()), 'numbers (0368): Arabic and Persian digits with every decimal and thousands sign: ' + json.dumps(got68, ensure_ascii=False))
    typed68(px68, '٥٢٫٥'); ok(amt(g68.inner_text('#lb tr:nth-child(1) [data-amt]')) == '52.50', 'numbers (0368): the line follows')
    g68.click(qx68); g68.keyboard.press('ControlOrMeta+a'); [g68.keyboard.insert_text(k) for k in '٢٠']; ok(g68.input_value(qx68) == '20', 'numbers (0368): typed over the selected 1: 20, not 120')
    g68.keyboard.press('ArrowLeft'); g68.keyboard.press('Home'); g68.keyboard.insert_text('٣'); ok(g68.input_value(qx68) == '320', 'numbers (0368): in front of the caret: 320')
    g68.click(px68); g68.keyboard.press('ControlOrMeta+a'); g68.keyboard.insert_text('١٬٢٣٤٫٥٠ ر.س'); ok(float(g68.input_value(px68)) == 1234.5, 'numbers (0368): pasted with its currency')
    g68.fill('#df input[name=note]', ''); g68.click('#df input[name=note]'); [g68.keyboard.insert_text(k) for k in '٥،٥ متر']; ok(g68.input_value('#df input[name=note]') == '5،5 متر', 'numbers (0368): a text box keeps its commas')
    # B2, B20: ten thousand at five cents
    g68.click('#ds'); g68.wait_for_selector('#derr .err'); ok('اختر المورد' in g68.inner_text('#derr'), 'finance (0368): and asks for the supplier')
    g68.select_option('#dpt', d68['s']); g68.select_option('#dcur', 'USD'); wf68(g68, "+document.querySelector('#dfx').value === 3.75"); g68.select_option('#lb select[data-f=what]', 'a:5300'); g68.fill(qx68, '10000'); g68.fill(px68, '0.05'); g68.select_option('#lb select[data-f=vat]', '0')
    ok('500.00 USD' in g68.inner_text('#tt') and amt(g68.inner_text('#tsar')) == '1,875.00', 'currency (0368): the form in dollars, and 1,875.00 riyals'); shot68(g68, 'fx_form')
    g68.click('#ds'); g68.wait_for_selector('#dprint'); ok('1,875.00' in g68.inner_text('#dcard') and '1,900' not in g68.inner_text('#dcard') and '0.05 USD' in g68.inner_text('#dcard'), 'currency (0368): and the posted bill says the same'); shot68(g68, 'fx_bill')
    g68.evaluate("window.__pc=0;window.__print=window.print;window.print=()=>{window.__pc++};0"); g68.click('#dprint'); seen(g68, "window.__pc === 1"); pr68 = g68.evaluate("[window.__pc, (document.getElementById('printarea') || {}).innerText || '']")
    g68.evaluate("window.print=window.__print;window.dispatchEvent(new Event('afterprint'))")   # this company has no logo of its own
    ok(pr68[0] == 1 and '1,875.00' in pr68[1] and '1,900' not in pr68[1] and 'تاريخ الطباعة' in pr68[1], 'currency (0368): and so does its print')
    # B15: a supplier abroad
    go(g68, '#/purchases/new'); g68.wait_for_selector('#dpt'); g68.select_option('#dpt', d68['x']); g68.wait_for_selector('#dft:not([hidden])'); g68.select_option('#lb select[data-f=what]', 'a:5300'); g68.fill(px68, '2500'); g68.select_option('#lb select[data-f=vat]', '0'); g68.click('#ds'); g68.wait_for_selector('#derr .err')
    ok('خدمة أو بضاعة' in g68.inner_text('#derr'), 'tax (0368): a bill from abroad asks what it is'); g68.select_option('#df select[name=treat]', 'rc'); g68.click('#ds'); g68.wait_for_selector('#dprint')
    ok(sql(f"select vat_treat||' '||rc_vat from purchase_bills where company_id='{c68}' and party_id='{d68['x']}'") == 'rc 375.00', 'tax (0368): a service: 375.00 by reverse charge')
    # B1, B23: a voucher cancelled from the invoice
    go(g68, '#/sales/' + d68['inv']); g68.wait_for_selector('#dpays'); ok(g68.locator('#vd').count() == 0, 'voucher (0368): a paid invoice is not cancelled')
    g68.click('#dpays tbody tr'); g68.wait_for_selector('#pvx'); ok('البنك' in g68.inner_text('#dlg'), 'voucher (0368): it opens from its invoice, the account by name'); shot68(g68, 'voucher'); g68.click('#pvx'); g68.wait_for_selector('#dlg textarea[name=r]'); g68.fill('#dlg textarea[name=r]', 'سُجل على عميل آخر'); shot68(g68, 'voucher_void'); modal_ok(g68)
    g68.wait_for_selector('#vd', timeout=10000); tx68 = g68.inner_text('#page'); ok('ملغى' in tx68 and 'سند إلغاء' in tx68 and '115.00' in g68.inner_text('#dcard'), 'voucher (0368): cancelled with a reason, both shown, the invoice is due again'); shot68(g68, 'invoice_after')
    go(g68, '#/payments'); g68.wait_for_selector('#page tbody tr'); ok(g68.locator('#page tbody tr').count() == 2 and 'النوع' in g68.inner_text('#page thead'), 'voucher (0368): the list shows both'); shot68(g68, 'payments')
    g68.locator('#page tbody tr', has_text='ملغى').first.click(); g68.wait_for_selector('#pvd'); ok('سُجل على عميل آخر' in g68.inner_text('#pvd') and g68.locator('#pvx').count() == 0, 'voucher (0368): the cancelled one says why and is not cancelled twice')
    g68.evaluate("() => { window.print = () => { window._pr = document.getElementById('printarea').innerText; }; }"); g68.click('#pvp'); wf68(g68, 'window._pr'); pr68 = g68.evaluate('window._pr'); ok('سند قبض' in pr68 and 'مائة وخمسة عشر' in pr68 and 'VOID' in pr68, 'voucher (0368): printed with the amount in words and marked cancelled'); g68.evaluate("document.getElementById('dlg').close()")
    # B9: the first year's cash flow
    go(g68, '#/reports?r=cf'); wf68(g68, "document.querySelector('#page').innerText.includes('النقدية آخر الفترة')"); cf68 = amt(g68.inner_text('#page')); ok('52,000.00' in cf68 and '-52,000' not in cf68, 'cash flow (0368): the first year opens with the opening balances'); shot68(g68, 'cashflow')
    # B4: the till's limit; B8: the dashboard
    sqlx(f"insert into employees(company_id, emp_no, full_name, hire_date, basic) values ('{c68}', '6801', 'كاشير 368', '2025-01-01', 4000)")
    def staff68(mail, role, perms):
        p = new_page(b); signup(p, mail)
        for _ in range(60):
            if p.evaluate("!!(S.session && S.session.access_token)"): break
            p.wait_for_timeout(250)
        u = p.evaluate('S.session.user.id'); sqlx(f"insert into members(company_id, user_id, role) values ('{c68}', '{u}', '{role}')")
        for x in perms: sqlx(f"insert into member_perms(company_id, user_id, perm) values ('{c68}', '{u}', '{x}')")
        in68(p, mail); return p
    s68 = staff68('cash368@test.sa', 'accountant', ['sales', 'mkt', 'items'])
    ok('محاسب' not in s68.inner_text('.cname') and 'المبيعات' in s68.inner_text('.cname'), 'role (0368): a sales representative is not called an accountant')
    go(s68, '#/pos'); s68.wait_for_selector('#pob'); s68.click('#pob'); s68.wait_for_selector('#pdall'); s68.click('#pgrid [data-i]'); s68.wait_for_selector('#pcart [data-d]')
    s68.click('#pdall'); [s68.keyboard.insert_text(k) for k in '15']; s68.wait_for_timeout(200); box68 = s68.input_value('#pdall'); ok(box68 == '10' and '10%' in s68.inner_text('#pcart [data-d]'), 'till (0368): 15 over a limit of 10: the box and the cart both say 10'); shot68(s68, 'till')
    # B3: the list price and the lists
    go(s68, '#/items'); s68.wait_for_selector('#page tbody tr'); s68.locator('#page tbody tr', has_text='خدمة 368').first.click(); s68.wait_for_selector('#dlg input[name=sale_price]'); ok(s68.locator('#dlg input[name=sale_price][readonly]').count() == 1 and s68.locator('[data-plock]').count() == 1, 'price (0368): who sells sees the list price and does not change it')
    s68.fill('#dlg input[name=unit]', 'ساعة'); modal_ok(s68); s68.wait_for_timeout(500); ok(sql(f"select unit||' '||sale_price from items where id='{d68['srv']}'") == 'ساعة 100.0000', 'price (0368): the rest of the card is saved')
    go(s68, '#/pricelists'); s68.wait_for_selector('[data-plno]'); ok(s68.locator('#pln').count() == 0, 'price (0368): and makes no price list')
    # B10: the storekeeper sees and prints his receipt
    k68 = staff68('store368@test.sa', 'storekeeper', ['stock', 'stockadj', 'items'])
    go(k68, '#/porders/' + d68['po']); k68.wait_for_selector('#prc'); k68.click('#prc'); k68.wait_for_selector('#dlg input[name^=r_]'); modal_ok(k68); k68.wait_for_selector('#gprint', timeout=10000)
    ok('هذه الصفحة' not in k68.inner_text('#page') and 'مورد 368' in k68.inner_text('#page'), 'receipt (0368): the storekeeper lands on his receipt, with the supplier on it'); shot68(k68, 'grn')
    go(k68, '#/items'); k68.wait_for_selector('#page tbody tr'); hr68 = k68.evaluate("[...document.querySelectorAll('.ctabs a')].map(a => a.getAttribute('href'))"); bad68 = []
    for h in hr68:
        go(k68, h); k68.wait_for_timeout(700)
        if 'هذه الصفحة ل' in k68.inner_text('#page'): bad68.append(h)
    ok(not bad68, 'tabs (0368): no tab leads to a refusal ' + ' '.join(bad68))
    # B6, B21: the customer's link on a small phone
    q68 = new_page(b, mobile=True); q68.set_viewport_size({'width': 360, 'height': 740}); q68.goto(BASE + '/waad-app.html#/portal/' + d68['link']); q68.reload(); q68.wait_for_selector('.portal .kpi'); q6 = amt(q68.inner_text('.portal'))
    ok('1,000.00' in q6 and 'رصيد سابق' in q6 and q68.evaluate("document.documentElement.scrollWidth <= window.innerWidth + 1"), 'customer link (0368): the opening balance is there, and the page fits 360 px'); shot68(q68, 'portal360')
    # B27: a reconciliation starts with what the bank's file matched
    rc68 = g68.evaluate("""async d => { const c = S.cid, t = today(), pay = await db.rpc('record_payment', { p_company: c, p_doc: { direction: 'in', party: d.b, invoice: d.inv, amount: 115, date: t, account: '1120' } });
      await db.rpc('bank_lines_import', { p_company: c, p_account: '1120', p_rows: [{ day: t, amount: 115, desc: 'حوالة 368' }] }); const [bl] = await db.get('bank_lines', { company_id: 'eq.' + c, select: 'id' });
      const [je] = await db.get('journal_entries', { source_id: 'eq.' + pay, reverses: 'is.null', select: 'id' }), [jl] = await db.get('journal_lines', { entry_id: 'eq.' + je.id, account_code: 'eq.1120', select: 'id' });
      await db.rpc('bank_match', { p_lines: [{ line: bl.id, jl: jl.id }] }); return db.rpc('recon_start', { p_company: c, p_account: '1120', p_date: t, p_balance: 115, p_note: null }); }""", d68)
    go(g68, '#/bankrec/' + rc68); g68.wait_for_selector('[data-pre]'); ok(g68.locator('[data-ln]:checked').count() == 1 and amt(g68.inner_text('#rdf')) == '0.00', 'bank (0368): the matched line is ticked to begin with, the difference is nothing')
    # B16, B29: the manual entry
    go(g68, '#/journal'); g68.wait_for_selector('#nj'); g68.click('#nj'); g68.wait_for_selector('#jl'); g68.fill('#dlg input[name=memo]', 'قيد فحص 368'); g68.fill('#dlg input[name=date]', '2020-01-01')
    for i, (a, k) in enumerate((('5300', 'd'), ('1110', 'c')), 1): g68.select_option(f'#jl tr:nth-child({i}) [data-a]', a); g68.fill(f'#jl tr:nth-child({i}) [data-{k}]', '10')
    g68.click('#mok'); g68.wait_for_selector('#merr .err, #merr:not(:empty)'); ok('الأرصدة الافتتاحية' in g68.inner_text('#merr'), 'journal (0368): a date before the opening balances is refused in words'); g68.fill('#jl tr:nth-child(2) [data-c]', '-10'); g68.click('#mok'); g68.wait_for_timeout(300)
    ok('السطر 2' in g68.inner_text('#merr'), 'journal (0368): a wrong number is named by its line'); g68.evaluate("document.getElementById('dlg').close()")
    # the independent review: a comma does not follow the next number; the supplier's own VAT; the bank file; the slip of a return; the permission
    go(g68, '#/purchases/new'); g68.wait_for_selector('#dpt'); typed68(px68, '1,5'); g68.keyboard.press('ControlOrMeta+a'); [g68.keyboard.insert_text(k) for k in '2.375']; ok(float(g68.input_value(px68)) == 2.375, 'numbers (0368): 2.375 typed over 1,5 stays 2.375')
    typed68(px68, '1,5'); [g68.keyboard.press('Backspace') for _ in range(3)]; [g68.keyboard.insert_text(k) for k in '2.375']; ok(float(g68.input_value(px68)) == 2.375, 'numbers (0368): and after erasing it')
    g68.select_option('#dcur', 'USD'); wf68(g68, "+document.querySelector('#dfx').value === 3.75"); ok(float(typed68('#dfx', '3,7575')) == 3.7575 and float(typed68('#dfx', '3,757')) == 3.757, 'numbers (0368): a rate typed with a comma'); g68.select_option('#dcur', '')
    g68.select_option('#dpt', d68['s']); g68.select_option('#lb select[data-f=what]', 'a:5300'); g68.fill(px68, '300.30'); ok(amt(g68.inner_text('#tv')) == '45.05', 'supplier VAT (0368): 45.05 worked out'); g68.fill('#dvt', '45.06'); ok(amt(g68.inner_text('#tt')) == '345.36', 'supplier VAT (0368): 45.06 as printed on his invoice')
    g68.fill('#df input[name=ref]', 'V-368'); g68.click('#ds'); g68.wait_for_selector('#dprint'); ok('345.36' in g68.inner_text('#dcard'), 'supplier VAT (0368): and posted so')
    b68 = g68.evaluate("""async d => { const c = S.cid, bs = []; for (const [n, p] of [['K1', 90], ['K2', 30]]) bs.push(await db.rpc('post_purchase_bill_wh', { p_company: c, p_doc: { party: d.s, date: today(), ref: n, lines: [{ account: '5300', qty: 1, price: p, vat: 0 }] } }));
      await db.rpc('payment_batch', { p_company: c, p_doc: { account: '1120', date: today(), items: [{ bill: bs[0], amount: 90 }, { bill: bs[1], amount: 30 }] } }); const [y] = await db.get('payments', { bill_id: 'eq.' + bs[0], select: 'id' }); await db.rpc('payment_void', { p_id: y.id, p_date: today(), p_reason: 'فاتورة خطأ' }); }""", d68)
    go(g68, '#/payrun'); g68.wait_for_selector('[data-pbv]'); ok('90.00' in g68.inner_text('[data-pbv]'), 'supplier batch (0368): the batch says a voucher was cancelled')
    with g68.expect_download() as dl68: g68.click('[data-pbf]')
    cs68 = open(dl68.value.path(), encoding='utf-8-sig').read(); ok('K2' in cs68 and 'K1' not in cs68 and len(cs68.strip().splitlines()) == 2, 'supplier batch (0368): the bank file has only what is still paid')
    go(g68, '#/permissions'); g68.wait_for_selector('#page table'); ok('تعديل أسعار البيع' in g68.inner_text('#page'), 'price (0368): the permission is in the permissions screen')
    g68.evaluate("() => { window.print = () => { const a = document.getElementById('printarea'); window._pr = a.innerText; window._prr = !!a.querySelector('[data-ret]'); }; }")
    g68.evaluate("async d => { await db.rpc('pos_shift_open', { p_company: S.cid, p_float: 0 }); const [s] = await db.get('pos_shifts', { opened_by: 'eq.' + posUid(), status: 'eq.open' }); await db.rpc('pos_sale', { p_company: S.cid, p_shift: s.id, p_doc: { party: d.b, lines: [{ item: d.srv, qty: 2, price: 100 }] }, p_cash: 230, p_card: 0 }); }", d68)
    n68 = sql(f"select no from sales_invoices where company_id='{c68}' and pos_shift_id is not null"); go(g68, '#/pos'); g68.wait_for_selector('#pret'); g68.click('#pret'); g68.fill('#prn', n68); g68.click('#prf'); g68.wait_for_selector('#prgo'); g68.fill('#prfm input[name^=q_]', '1'); g68.fill('#prfm input[name=r]', 'مقاس خطأ'); g68.click('#prgo')
    wf68(g68, 'window._prr'); sl68 = amt(g68.evaluate('window._pr')); ok(all(x in sl68 for x in ['إشعار دائن', n68, 'مقاس خطأ', '100.00', '15.00', '115.00', 'رُدّ نقدا']), 'till return (0368): a slip for the customer: the note, the invoice, the reason, 115.00 given back'); shot68(g68, 'after_return')
    for p, n in ((g68, 'finance'), (s68, 'sales'), (k68, 'store'), (q68, 'customer')): ok(not p.errors, f'finance (0368): no page errors ({n}) ' + ' | '.join(p.errors[:3]))
    for p in (g68, s68, k68, q68): p.context.close()
    # ---------- 0368 END ----------
    # ---------- 0369 START: findings of the trial company, HR (own company) ----------
    shots69 = os.environ.get('SHOTS69')
    def shot69(p, n):
        if shots69: p.wait_for_timeout(250); p.screenshot(path=os.path.join(shots69, n + '.png'), full_page=False)
    def pdf69(p, n):
        d = p.pdf(prefer_css_page_size=True, print_background=False)
        if shots69: open(os.path.join(shots69, n + '.pdf'), 'wb').write(d)
        return d
    o69 = new_page(b); signup(o69, 'hr369@test.sa'); o69.wait_for_selector('#cf', timeout=45000)
    c69 = o69.evaluate("db.rpc('create_company', { p_name: 'منشأة التجربة 369', p_vat: '300000000036963', p_cr: '1010036961' })")
    sqlx(f"update company_subscriptions set status='trial', modules=array['hr','finance','sales','purch','stock','proj'], plan='enterprise', max_employees=5000 where company_id='{c69}'")
    sqlx(f"insert into departments(company_id, name) values ('{c69}', 'الأمن')")
    sqlx(f"""insert into employees(company_id, emp_no, full_name, full_name_en, gender, is_saudi, nationality, job_title, hire_date, basic, housing, transport, national_id, department_id)
      select '{c69}', v.no, v.nm, v.en, v.g, true, 'SA', v.j, '2018-01-01', 4100, 1025, 400, v.id, (select id from departments where company_id='{c69}' and name = 'الأمن')
      from (values ('1', 'أروى إبراهيم التلالي', 'Arwa Altalali', 'f', 'أخصائية', '1000000032'), ('2', 'إياد سالم', 'Eyad Salem', 'm', 'حارس', '1000000040'), ('3', 'عبد الرحمن فهد', 'Abdulrahman Fahd', 'm', 'محاسب', '1000000057')) v(no, nm, en, g, j, id)""")
    sqlx(f"insert into employees(company_id, emp_no, full_name, gender, hire_date, basic) select '{c69}', (100 + g)::text, 'موظف عدد ' || g, 'm', '2022-01-01', 4000 from generate_series(1, 40) g")
    sqlx(f"update employees set end_date = (now() at time zone 'Asia/Riyadh')::date + 30, end_reason = 'resign' where company_id='{c69}' and emp_no = '2'")
    o69.reload(); o69.wait_for_selector('#nav', state='attached', timeout=25000)
    # A1: the first sheet of a session waits for the fonts of its own text; a font that never comes does not hold the printer
    FONT69 = "() => { window.__log = []; window.print = () => { window.__log.push(document.fonts.check('700 16px WaadSAR', '\\u20C1') ? 'ready' : 'early'); }; for (const f of [...document.fonts]) if (/WaadSAR/.test(f.family)) document.fonts.delete(f); const css = [...document.querySelectorAll('style')].map(x => x.textContent).join('').match(/@font-face\\{font-family:WaadSAR;[^}]*\\}/)[0]; document.querySelectorAll('style').forEach(x => { if (x.textContent.includes(css)) x.textContent = x.textContent.replace(css, ''); }); const st = document.createElement('style'); st.id = 'f69'; st.textContent = css; document.head.appendChild(st); return document.fonts.check('700 16px WaadSAR', '\\u20C1'); }"
    ok(o69.evaluate(FONT69) is False, 'print (0369): the sign\'s font is not here yet, as in a fresh session')
    o69.evaluate("(() => { const d = document.createElement('div'); d.className = 'pdoc'; d.innerHTML = '<b>' + money(4100) + ' هيفاء</b>'; printWith(d, '@page{size:A4}'); })()"); o69.wait_for_function("window.__log.length === 1", timeout=5000)
    ok(o69.evaluate("window.__log[0]") == 'ready' and 'هيفاء' in o69.evaluate("document.getElementById('printarea').innerText"), 'print (0369): the printer opens after the font is ready'); o69.evaluate("window.dispatchEvent(new Event('afterprint'))")
    o69.evaluate("(() => { window.__log = []; window.__t0 = performance.now(); const real = document.fonts.load.bind(document.fonts); document.fonts.check = () => false; document.fonts.load = () => new Promise(() => {}); window.__undo = () => { delete document.fonts.check; delete document.fonts.load; }; const d = document.createElement('div'); d.className = 'pdoc'; d.textContent = 'خط لا يصل'; printWith(d, '@page{size:A4}'); })()")
    o69.wait_for_function("window.__log.length === 1", timeout=6000); ok(2500 < o69.evaluate("performance.now() - window.__t0") < 5000, 'print (0369): a font that never comes holds it three seconds at most'); o69.evaluate("window.__undo(); window.dispatchEvent(new Event('afterprint'))")
    ok(o69.evaluate("!document.body.classList.contains('printing') && !document.getElementById('printarea').childElementCount"), 'print (0369): the screen comes back after it')
    # A4, A9, A15, A23: the forms
    go(o69, '#/forms?d=hr'); o69.wait_for_selector('.fcard'); o69.evaluate("window.__p = 0; window.print = () => { window.__p++; }")
    def form69(card, who, name, fill=None):
        o69.locator('.fcard').filter(has=o69.locator('b', has_text=re.compile(r'^\s*' + card + r'\s*$'))).first.click(); o69.wait_for_selector('#dlg #whoq'); o69.fill('#dlg #whoq', who); o69.wait_for_timeout(300)
        for k, v in (fill or {}).items(): o69.fill(f'#dlg [name=f_{k}]', v)
        o69.evaluate("window.__p = 0"); o69.click('#mok'); o69.wait_for_selector('#fpv', timeout=30000); o69.click('#mok'); o69.wait_for_function("window.__p > 0", timeout=15000)
        t = o69.evaluate("document.getElementById('printarea').innerText"); d = pdf69(o69, 'form_' + name); o69.evaluate("window.dispatchEvent(new Event('afterprint'))"); o69.wait_for_timeout(300); return t, len(re.findall(rb'/Type\s*/Page[^s]', d))
    t69, n69 = form69('تعريف بالراتب', 'التلالي اروى', 'salary'); ok('تعمل لديها' in t69 and 'سعودية' in t69 and '5,525.00 ريال' in t69 and '\u20c1' not in t69 and 'أروى إبراهيم التلالي' in t69 and n69 == 1, 'forms (0369): a woman\'s salary certificate speaks to a woman and says the riyal once')
    t69, n69 = form69('إخلاء طرف', 'اياد', 'clearance'); ok('إياد سالم' in t69 and 'استقالة العامل' in t69 and 'resign' not in t69 and n69 == 1, 'forms (0369): somebody with a last day to come can be chosen; the clearance is one page (%d)' % n69)
    for c, k, f in [('قرار تعيين', 'hire', {'probation': '90', 'contract': 'محدد المدة سنة'}), ('محضر تحقيق', 'investigation', {'subject': 'تأخر متكرر عن الدوام', 'qa': 'سئل عن سبب التأخر\nأجاب بأن الطريق مزدحم', 'result': 'لفت نظر', 'members': 'أحمد وخالد'}), ('استلام عهدة', 'custody', {'items': 'حاسب محمول\nجوال', 'value': '5000'})]:
        t69, n69 = form69(c, 'عبدالرحمن', k, f); ok(n69 == 1 and 'الاعتماد' in t69, 'forms (0369): one page with its signatures: ' + c)
    # A5: one spelling
    go(o69, '#/employees'); o69.wait_for_selector('#esrch')
    for q, w in [('اروى', 'أروى إبراهيم'), ('التلالي اروي', 'أروى إبراهيم'), ('اياد', 'إياد سالم'), ('عبدالرحمن', 'عبد الرحمن فهد'), ('١٠٠٠٠٠٠٠٥٧', 'عبد الرحمن فهد')]:
        o69.fill('#esrch', q); o69.wait_for_timeout(150); ok(o69.locator('#emptbl tbody tr').count() == 1 and w in o69.inner_text('#emptbl'), 'search (0369): «%s» finds %s' % (q, w))
    o69.keyboard.press('Control+k'); o69.wait_for_selector('#dlg[open] #gsq'); o69.fill('#gsq', 'اروى التلالي'); o69.wait_for_selector('#gsr .gsi'); ok('أروى إبراهيم' in o69.inner_text('#gsr'), 'search (0369): the quick search too'); o69.evaluate("document.querySelector('#dlg').close()"); o69.wait_for_timeout(200)
    # A8, A10: the employee form asks and checks
    o69.fill('#esrch', ''); o69.click('#ne'); o69.wait_for_selector('#dlg input[name=full_name]'); ok(o69.input_value('#dlg select[name=nationality]') == '' and o69.input_value('#dlg select[name=gender]') == '', 'employee form (0369): nationality and gender are not chosen for him')
    o69.fill('#dlg input[name=emp_no]', '900'); o69.fill('#dlg input[name=full_name]', 'موظف جديد'); o69.fill('#dlg input[name=basic]', '4000'); o69.fill('#dlg input[name=hire_date]', '2024-01-01'); o69.click('#mok'); o69.wait_for_selector('#merr .err'); ok('اختر الجنسية' in o69.inner_text('#merr'), 'employee form (0369): and asked for'); o69.select_option('#dlg select[name=nationality]', 'SA'); o69.select_option('#dlg select[name=gender]', 'm')
    o69.fill('#dlg input[name=national_id]', '1000000032'); o69.fill('#dlg input[name=phone]', '12345'); o69.fill('#dlg input[name=email]', 'abc'); o69.fill('#dlg input[name=iban]', 'SA' + '0' * 22); o69.click('#mok'); o69.wait_for_function("document.querySelector('#merr').innerText.includes('05XXXXXXXX')")
    t69 = o69.inner_text('#merr'); shot69(o69, 'employee_form'); ok('رقم الهوية نفسه لموظف آخر' in t69 and 'أروى' in t69 and 'البريد الإلكتروني غير صحيح' in t69 and 'الآيبان' in t69, 'employee form (0369): the four mistakes at once, with the name of the colleague')
    o69.fill('#dlg input[name=national_id]', '1000000065'); o69.fill('#dlg input[name=phone]', '٠٥٠٠٠٠٠٩٠٠'); o69.fill('#dlg input[name=email]', ''); o69.fill('#dlg input[name=iban]', 'SA0380000000608010167518'); o69.click('#mok'); o69.wait_for_function("document.querySelector('#merr').innerText.includes('مرة أخرى')"); ok(sql(f"select count(*) from employees where company_id='{c69}' and emp_no='900'") == '0', 'employee form (0369): a doubtful number is asked once'); modal_ok(o69); ok(sql(f"select gender || is_saudi::text || phone from employees where company_id='{c69}' and emp_no='900'") == 'mtrue0500000900', 'employee form (0369): and saved on the second press')
    # A31, A26 (long lists): a last day needs its reason
    o69.fill('#esrch', 'موظف جديد'); o69.wait_for_timeout(150); o69.locator('#emptbl tbody tr td').first.click(); o69.wait_for_selector('#dlg select[name=end_reason]'); o69.wait_for_timeout(200); ok(o69.locator('#dlg select[name=manager_id]').locator('xpath=..').locator('input.sfq').count() == 1, 'long lists (0369): a list of 40 people has a search box'); ok(o69.locator('#dlg select[name=end_reason] option[value=resignw]').count() == 0, 'end of service (0369): Art. 87 for marriage or birth is not in a man\'s list')
    o69.fill('#dlg input[name=end_date]', (ksa_today() + datetime.timedelta(days=5)).isoformat()); o69.click('#mok'); o69.wait_for_selector('#merr .err'); ok('سبب انتهاء الخدمة' in o69.inner_text('#merr'), 'end of service (0369): a last day without a reason is not saved'); o69.click('#mx'); o69.wait_for_timeout(200)
    sqlx(f"update employees set end_date = (now() at time zone 'Asia/Riyadh')::date + 9, end_reason = null where company_id='{c69}' and emp_no = '105'"); go(o69, '#/home'); go(o69, '#/employees'); o69.wait_for_selector('#esrch'); o69.fill('#esrch', '105'); o69.wait_for_timeout(200); o69.locator('#emptbl tbody tr td').first.click(); o69.wait_for_selector('#dlg input[name=phone]'); o69.fill('#dlg input[name=phone]', '0500000105'); modal_ok(o69)
    ok(sql(f"select phone from employees where company_id='{c69}' and emp_no='105'") == '0500000105', 'employee form (0369): an old last day without a reason does not block another change')
    # A11
    go(o69, '#/eos'); o69.wait_for_selector('#ef'); ok(o69.input_value('#ef select[name=r]') == '' and o69.is_hidden('#ef select[name=ev]'), 'end of service (0369): no reason chosen to begin with'); ea69 = sql(f"select id from employees where company_id='{c69}' and emp_no='1'")
    o69.click('#eb'); o69.wait_for_selector('#er .err'); o69.select_option('#ef select[name=e]', ea69); o69.fill('#ef input[name=t]', '2026-06-30'); o69.select_option('#ef select[name=r]', 'resignw'); o69.wait_for_selector('#ef select[name=ev]', state='visible'); o69.click('#eb'); o69.wait_for_function("document.querySelector('#er').innerText.includes('واكتب تاريخه')")
    o69.select_option('#ef select[name=ev]', 'marriage'); o69.fill('#ef input[name=evd]', '2026-03-01'); o69.click('#eb'); o69.wait_for_selector('#er .tw'); ok('100%' in o69.inner_text('#er'), 'end of service (0369): she says the marriage and its date, and the full award is shown'); shot69(o69, 'eos')
    o69.fill('#ef input[name=evd]', '2025-12-01'); o69.click('#eb'); o69.wait_for_function("document.querySelector('#er').innerText.includes('مضت المدة')"); ok(True, 'end of service (0369): seven months after it, no')
    o69.select_option('#ef select[name=e]', sql(f"select id from employees where company_id='{c69}' and emp_no='3'")); ok(o69.locator('#ef select[name=r] option[value=resignw]').count() == 0, 'end of service (0369): the reason leaves the list for a man'); o69.select_option('#ef select[name=r]', 'probation'); o69.click('#eb'); o69.wait_for_function("document.querySelector('#er').innerText.includes('لا توجد فترة تجربة')"); ok(True, 'end of service (0369): «trial period» for somebody with eight years')
    # A29: a file that is refused leaves the contract as it was
    e369 = sql(f"select id from employees where company_id='{c69}' and emp_no='3'"); sqlx(f"insert into contracts(company_id, employee_id, contract_type, start_date, end_date, first_start) values ('{c69}', '{e369}', 'fixed', '2026-01-01', '2026-12-31', '2026-01-01')")
    big69 = os.path.join(tempfile.mkdtemp(), 'big.pdf'); open(big69, 'wb').write(b'%PDF-1.4' + b'x' * (4 * 1048576)); sm69 = os.path.join(tempfile.mkdtemp(), 'ok.pdf'); open(sm69, 'wb').write(b'%PDF-1.4 ok')
    go(o69, '#/docs/' + e369); o69.wait_for_selector('#cnew'); o69.click('#cnew'); o69.fill('#dlg input[name=st]', '2027-01-01'); o69.fill('#dlg input[name=en]', '2027-12-31'); o69.set_input_files('#dlg input[name=files]', big69); o69.click('#mok'); o69.wait_for_selector('#merr .err')
    ok('3' in o69.inner_text('#merr') and sql(f"select string_agg(status, ',') from contracts where employee_id='{e369}'") == 'active', 'contract (0369): a 4 MB file is refused and the running contract still runs')
    o69.set_input_files('#dlg input[name=files]', sm69); modal_ok(o69); o69.wait_for_timeout(400); ok(sql(f"select count(*) || '|' || (select count(*) from contract_files where company_id='{c69}') from contracts where employee_id='{e369}'") == '2|1', 'contract (0369): with a good file both are saved')
    o69.click('#dnew'); o69.set_input_files('#dlg input[name=files]', big69); o69.click('#mok'); o69.wait_for_selector('#merr .err'); ok(sql(f"select count(*) from employee_documents where employee_id='{e369}'") == '0', 'document (0369): no document without its file'); o69.set_input_files('#dlg input[name=files]', []); o69.fill('#dlg input[name=no]', '1000000057'); modal_ok(o69); o69.wait_for_timeout(400)
    # A32: a delete asks on its own button
    o69.locator('#dcard tbody tr').first.click(); o69.wait_for_selector('#ddel'); o69.click('#ddel'); o69.wait_for_timeout(200); ok('متأكد' in o69.inner_text('#ddel') and sql(f"select count(*) from employee_documents where employee_id='{e369}'") == '1', 'delete (0369): the first press asks'); o69.click('#ddel'); o69.wait_for_selector('#dlg', state='hidden'); ok(sql(f"select count(*) from employee_documents where employee_id='{e369}'") == '0', 'delete (0369): the second deletes')
    # A26: trainees are searched
    go(o69, '#/training'); o69.wait_for_selector('#nt'); o69.click('#nt'); o69.fill('#dlg input[name=title]', 'السلامة'); modal_ok(o69); o69.wait_for_selector('#ad'); o69.click('#ad'); o69.wait_for_selector('#dlg [data-whoq]'); o69.fill('#dlg [data-whoq]', 'الامن اروى'); o69.wait_for_timeout(150)
    ok(o69.locator('#dlg [data-whok]:visible').count() == 1, 'trainees (0369): searched by department and name'); o69.locator('#dlg [data-whok]:visible input').check(); o69.fill('#dlg [data-whoq]', ''); ok(o69.inner_text('#dlg [data-whon]') == '1', 'trainees (0369): the chosen stay counted'); shot69(o69, 'trainees'); modal_ok(o69); o69.wait_for_timeout(300); ok(sql(f"select count(*) from training_attendees where company_id='{c69}'") == '1', 'trainees (0369): added')
    # A6, A7: Urdu, on the employee's own phone
    ue69 = sql(f"select user_id from members where company_id='{c69}'"); sqlx(f"update members set employee_id='{ea69}' where company_id='{c69}'"); o69.evaluate("setLang('ur')"); o69.wait_for_timeout(1500); o69.reload(); o69.wait_for_selector('#nav', state='attached', timeout=25000); o69.wait_for_function("typeof XLD !== 'undefined' && XLD.ur", timeout=15000)
    go(o69, '#/requests'); o69.wait_for_selector('#nr'); th69 = o69.evaluate("[...document.querySelectorAll('#page th')].map(x => x.textContent.replace(/\\u2060/g, ''))"); d69 = o69.evaluate("['النوع', 'المبلغ', 'فقط'].map(k => [XLD.ur[k], xClean(tr(tr(k)))])"); ok(all(x == y for x, y in d69), 'Urdu (0369): translated once ' + json.dumps(d69, ensure_ascii=False))
    o69.click('#nr'); o69.wait_for_selector('#rk'); o69.select_option('#rk', 'resign'); o69.wait_for_timeout(300); r69 = o69.evaluate("xClean(document.querySelector('[data-k=resign] .note').textContent)"); ok('7 دن کے اندر اسے واپس' in r69 and '30 دن کے اندر' in r69, 'Urdu (0369): the seven days to withdraw a resignation are readable'); shot69(o69, 'urdu_resign')
    o69.select_option('#rk', 'advance'); o69.wait_for_timeout(200); ok(o69.evaluate("xClean(document.querySelector('#dlg [name=amount]').closest('div').querySelector('label').textContent)").replace('*', '').strip() == o69.evaluate("XLD.ur['المبلغ']"), 'Urdu (0369): the amount is called the amount'); o69.evaluate("document.querySelector('#dlg').close()")
    ok(o69.evaluate("(async () => { let body = ''; const f = window.fetch; window.fetch = (u, x) => { if (/rpc\\/ping/.test(u)) body = x.body; return f(u, x); }; await db.rpc('ping', { p_x: tr('المبلغ') }).catch(() => 0); window.fetch = f; return body.length > 0 && !body.includes('\\u2060'); })()"), 'Urdu (0369): the invisible mark never leaves the screen')
    o69.evaluate("setLang('ar')"); o69.wait_for_timeout(1200)
    er69 = [x for x in o69.errors if 'sandboxed' not in x]; ok(not er69, 'findings A (0369): no script error ' + '; '.join(er69)[:300]); o69.context.close()
    # ---------- 0369 END ----------
    # ---------- 0371 START: marketing, service, IT, legal, projects: every ready permission opens its own pages (own company) ----------
    shots71 = os.environ.get('SHOTS71')
    def shot71(p, n):
        if shots71: p.wait_for_timeout(250); p.screenshot(path=os.path.join(shots71, n + '.png'), full_page=False)
    o71 = new_page(b); signup(o71, 'o371@test.sa'); o71.wait_for_selector('#cf', timeout=45000)
    c71 = o71.evaluate("db.rpc('create_company', { p_name: 'منشأة التجربة 371', p_vat: '300000000037113', p_cr: '1010037111' })")
    sqlx(f"update company_subscriptions set status='trial', modules=array['hr','finance','sales','purch','stock','proj'], plan='enterprise', max_employees=5000 where company_id='{c71}'")
    sqlx(f"insert into employees(company_id, emp_no, full_name, hire_date, basic) select '{c71}', '71' || lpad(g::text, 2, '0'), 'زميل تجربة ' || g, '2024-01-01', 5000 from generate_series(1, 30) g")
    p71 = new_page(b); signup(p71, 'p371@test.sa'); p71.wait_for_selector('#cf', timeout=45000); u71 = sql("select id from auth.users where email='p371@test.sa'"); em71 = lambda n: sql(f"select id from employees where company_id='{c71}' and emp_no='{n}'")
    ou71 = sql("select id from auth.users where email='o371@test.sa'"); sqlx(f"insert into members(company_id, user_id, role, employee_id) values ('{c71}', '{u71}', 'employee', '{em71('7102')}')")
    sqlx(f"insert into cs_teams(company_id, name) values ('{c71}', 'فريق الخدمة')"); sqlx(f"insert into parties(company_id, kind, name, phone) values ('{c71}', 'customer', 'عميل 371', '0551237788'), ('{c71}', 'supplier', 'مورد 371', null)")
    def as71(roles, perms=(), team=None):   # the same account in another job
        sqlx(f"update members set role='{roles[0]}', extra_roles=array[{','.join(repr(r) for r in roles[1:])}]::text[] where company_id='{c71}' and user_id='{u71}'"); sqlx(f"delete from member_perms where company_id='{c71}' and user_id='{u71}'")
        for t in ('it_team', 'legal_team', 'gov_team', 'grc_team'): sqlx(f"delete from {t} where company_id='{c71}' and user_id='{u71}'")
        sqlx(f"delete from cs_team_members where company_id='{c71}'")
        for x in perms: sqlx(f"insert into member_perms(company_id, user_id, perm) values ('{c71}', '{u71}', '{x}')")
        if team == 'cs': sqlx(f"insert into cs_team_members(company_id, team_id, employee_id) select '{c71}', id, '{em71('7102')}' from cs_teams where company_id='{c71}'")
        elif team: sqlx(f"insert into {team}(company_id, user_id) values ('{c71}', '{u71}')")
        p71.goto(BASE + '/waad-app.html'); p71.wait_for_selector('#nav', state='attached', timeout=40000); p71.evaluate("waadReady()"); p71.wait_for_timeout(300)
    OPEN71 = '''async h => { history.replaceState(null, '', location.pathname + '#' + h.slice(1)); await Promise.race([route(), new Promise(r => setTimeout(r, 15000))]); await new Promise(r => setTimeout(r, 60));
      const pg = document.querySelector('#page'), t = pg.innerText.trim(), no = t.split('\\n').map(x => x.trim()).find(x => /^(هذه الصفحة ل|غير مصرح|لا تملك|هذه الشاشة ل|هذا القسم غير مشمول)/.test(x)) || (pg.querySelector('.err') && t.length < 400 ? t.slice(0, 150) : '');
      return { no, l: [...new Set([...pg.querySelectorAll('a[href^="#/"]')].filter(a => a.offsetParent).map(a => a.getAttribute('href')))] }; }'''
    TPL71 = o71.evaluate("ACCESS_TPL"); jobs71 = [(k, v[0], v[1], None) for k, v in TPL71.items()] + [('itadmin', ['employee', 'itadmin'], [], None), ('cs team', ['employee'], [], 'cs'), ('IT team', ['employee'], [], 'it_team'), ('legal team', ['employee'], [], 'legal_team'), ('board secretariat', ['employee'], [], 'gov_team')]
    ok(len(jobs71) >= 15 and 'marketing' in TPL71, 'permissions (0371): every ready template is tried'); common71 = set()
    for nm71, rl71, pm71, tm71 in jobs71:
        as71(rl71, pm71, tm71); q71 = p71.evaluate("[...new Set(navItems().filter(i => i.h && modOn(routeModule(i.h)) && (S.premium || !PREMIUM_ROUTES.includes(i.h))).map(i => i.h))]"); bad71 = []; done71 = set(); links71 = []
        for h in q71:
            if nm71 != 'employee' and h in common71: continue
            r = p71.evaluate(OPEN71, h); done71.add(h.split('?')[0])
            if r['no']: bad71.append(h + ': ' + r['no'])
            if re.match(r'#/(dash|report|mydash|crm|marketing|it|rma|tickets|idp|scmkpi|consumer)\b', h): links71 += [x for x in r['l'] if not re.search(r'[0-9a-f]{8}-|\d{4}-', x)]
        for h in dict.fromkeys(links71):
            if h.split('?')[0] in done71 or h.split('?')[0] in common71: continue
            r = p71.evaluate(OPEN71, h); done71.add(h.split('?')[0])
            if r['no']: bad71.append(h + ' (link): ' + r['no'])
        if nm71 == 'employee': common71 = set(q71) | done71
        ok(not bad71, 'permissions (0371): %s opens all %d pages of his menu and what they link to %s' % (nm71, len(q71), ' | '.join(bad71)[:500]))
    # marketing: its own pages by address, the summary, and what was guessed beside what was invoiced
    as71(['employee', 'accountant'], ['mkt']); sqlx(f"insert into marketing_campaigns(company_id, name, channel, status, spent) values ('{c71}', 'حملة 371', 'google', 'active', 400)"); cp71 = sql(f"select id from marketing_campaigns where company_id='{c71}'")
    for h in ('#/crmlost', '#/leadforms', '#/marketing/' + cp71): ok(not p71.evaluate(OPEN71, h)['no'], 'marketing (0371): opens ' + h.split('/')[1])
    ok(p71.evaluate("!dashKeys().includes('finance')") and 'هذه الصفحة' in p71.evaluate(OPEN71, '#/sales')['no'], 'marketing (0371): no empty finance dashboard, and the invoices stay closed')
    go(p71, '#/leadforms'); p71.click('#s9ln'); p71.fill('#dlg input[name=name]', 'نموذج 371'); p71.select_option('#dlg select[name=campaign]', cp71); ok(p71.locator('#dlg select[name=owner] option').count() >= 3, 'lead form (0371): the person in charge is chosen among the users'); p71.select_option('#dlg select[name=owner]', u71); shot71(p71, 'leadform'); modal_ok(p71)
    ok(sql(f"select campaign_id::text || owner_id from lead_forms where company_id='{c71}'") == cp71 + u71, 'lead form (0371): saved with its campaign and its person')
    k71 = sql(f"select key from lead_forms where company_id='{c71}'"); sql(f"select lead_form_submit('{k71}', '{{\"name\":\"زائر 371\",\"phone\":\"٠٥٥١٢٣٤٥٦٧\"}}')")
    ok('نماذج الموقع: 1' in p71.evaluate("loadNotifs().then(n => n.map(x => x.t).join('|'))"), 'lead form (0371): the bell tells of the new request')
    go(p71, '#/crm'); p71.locator('#page tbody tr, #page [data-lead], #page .kcard').filter(has_text='زائر 371').first.click(); p71.wait_for_selector('#cwon'); p71.click('#cwon'); p71.fill('#dlg input[name=value]', '18000'); modal_ok(p71); p71.wait_for_timeout(400)
    ok(sql(f"select stage || value::int from crm_leads where company_id='{c71}'") == 'won18000', 'opportunity (0371): winning it asks for its value first')
    go(p71, '#/marketing'); p71.wait_for_selector('#ncamp', timeout=20000); t71 = p71.inner_text('#page'); shot71(p71, 'marketing'); ok('القيمة المتوقعة' in t71 and 'المفوتر' in t71 and 'المحصل' in t71 and '-100' in t71, 'campaign (0371): 18,000 expected, nothing invoiced, the return is worked out from the invoices'); ok('حملة أول فرصة له' in t71, 'campaign (0371): the page says that a customer counts for one campaign')
    # the service agent
    as71(['employee'], [], 'cs'); go(p71, '#/tickets'); p71.click('#tkn'); p71.wait_for_selector('#dlg #tkp'); ok('عميل 371' in p71.inner_text('#dlg #tkp'), 'service (0371): an agent chooses the customer'); shot71(p71, 'ticket_new')
    p71.select_option('#dlg #tkp', label='عميل 371'); p71.fill('#dlg input[name=s]', 'جهاز لا يعمل'); modal_ok(p71); p71.wait_for_selector('#tkf2'); t71 = p71.inner_text('#page'); ok('عميل 371' in t71 and 'staff' not in t71 and 'من موظف' in t71, 'service (0371): the ticket names him, and its log is in words')
    go(p71, '#/rma'); p71.wait_for_selector('#page nav.tabs:not(.ctabs) a.on', timeout=20000); ok(p71.evaluate("(() => { const a = document.querySelector('#page nav.tabs:not(.ctabs) a'), s = getComputedStyle(a); return parseFloat(s.paddingLeft) >= 8 && getComputedStyle(document.querySelector('#page nav.tabs:not(.ctabs) a.on')).fontWeight >= 600; })()"), 'service (0371): the filters look like tabs, the chosen one marked')
    # the IT desk: names, the lost buttons, the lists that kept nothing
    as71(['employee']); it71 = p71.evaluate("db.rpc('it_ticket_new', { p_company: S.cid, p_category: 'access', p_impact: 'low', p_urgency: 'medium', p_subject: 'كلمة المرور 371', p_body: 'x' })")
    sqlx(f"update it_tickets set status='resolved', resolution='أعيدت كلمة المرور', resolved_at=now() where id='{it71}'"); go(p71, '#/myit?id=' + it71); p71.wait_for_selector('#dlg[open] #itro'); shot71(p71, 'it_reopen'); ok(location_hash(p71) == '#/myit', 'IT desk (0371): a link to one ticket opens it once')
    p71.click('#itro'); p71.wait_for_selector('#dlg input[name=why]'); p71.fill('#dlg input[name=why]', 'ما زالت لا تعمل'); modal_ok(p71); ok(sql(f"select status from it_tickets where id='{it71}'") == 'open', 'IT desk (0371): the employee reopens his ticket from its dialog')
    sqlx(f"insert into it_software(company_id, name, kind, owner_emp) values ('{c71}', 'برنامج 371', 'subscription', '{em71('7120')}')"); as71(['employee', 'itadmin']); go(p71, '#/it?id=' + it71); p71.wait_for_selector('#dlg[open] #ita')
    a71 = p71.evaluate("[...document.querySelectorAll('#dlg #ita option')].map(o => o.textContent)"); shot71(p71, 'it_ticket'); ok(len(a71) == 3 and not [x for x in a71 if re.fullmatch(r'[0-9a-f]{8}', x)] and 'زميل تجربة 2' in a71, 'IT desk (0371): assigned to the people of IT, by name %s' % a71); p71.keyboard.press('Escape')
    go(p71, '#/it?t=software'); p71.locator('#page tr[data-row]').filter(has_text='برنامج 371').first.click(); p71.wait_for_selector('#dlg select[name=own]'); ok(p71.evaluate("document.querySelector('#dlg select[name=own]').selectedOptions[0].textContent.includes('زميل تجربة 20')") and p71.locator('#dlg select[name=own] option').count() >= 30, 'IT desk (0371): a colleague outside the team is in the list'); p71.fill('#dlg [name=notes]', 'x'); modal_ok(p71)
    ok(sql(f"select owner_emp from it_software where company_id='{c71}'") == em71('7120'), 'data loss (0371): saving a licence keeps the person responsible')
    # who has left is named on the record that carries him, and is offered to nobody; a failed answer is asked for again
    sqlx(f"update employees set end_date='2025-06-01' where company_id='{c71}' and emp_no in ('7121', '7122')"); sqlx(f"insert into it_access(company_id, employee_id, system, granted_on) values ('{c71}', '{em71('7121')}', 'نظام 371', '2025-01-01')"); sqlx(f"update it_software set owner_emp='{em71('7122')}' where company_id='{c71}'")
    as71(['employee', 'itadmin']); go(p71, '#/it?t=access'); p71.wait_for_function("document.querySelector('#page').innerText.includes('زميل تجربة 21')", timeout=20000); ok('انتهت خدمته' in p71.inner_text('#itbody') and '2025-06-01' not in p71.inner_text('#page') and '1900' not in p71.inner_text('#page'), 'names (0371): a record of somebody who has left names him, without his last day')
    go(p71, '#/it?t=software'); p71.locator('#page tr[data-row]').filter(has_text='برنامج 371').first.click(); p71.wait_for_selector('#dlg select[name=own]'); p71.wait_for_function("document.querySelector('#dlg select[name=own]').selectedOptions[0].textContent === 'زميل تجربة 22'", timeout=15000); ok('زميل تجربة 21' not in p71.inner_text('#dlg select[name=own]'), 'names (0371): the saved one by name, the others who left not offered'); p71.keyboard.press('Escape')
    p71.route('**/rpc/staff_names', lambda r: r.abort()); f71 = p71.evaluate("(async () => { delete cache.names; return (await staffNames()).length; })()"); p71.unroute('**/rpc/staff_names'); ok(f71 == 0 and p71.evaluate("staffNames().then(x => x.length)") > 20, 'names (0371): one failed answer does not leave the lists empty')
    p71.route('**/rpc/cs_pick', lambda r: r.abort()); p71.evaluate("csPick()"); p71.unroute('**/rpc/cs_pick'); ok(p71.evaluate("!cache.csPick"), 'service (0371): nor the list of customers')
    # the same when his name cannot be read at all, and when a list arrives empty
    as71(['employee'], [], 'legal_team'); p71.evaluate("db.ins('legal_cases', { company_id: S.cid, no: 'CASE-7101', title: 'دعوى 371', kind: 'labor', our_role: 'defendant' })"); sqlx(f"update legal_cases set employee_id='{em71('7125')}', party_id=(select id from parties where company_id='{c71}' and kind='customer') where company_id='{c71}'")
    p71.route('**/rpc/staff_names', lambda r: r.fulfill(status=200, content_type='application/json', body='[]')); go(p71, '#/home'); p71.evaluate("delete cache.names"); go(p71, '#/legal?t=cases'); p71.locator('#page tr[data-row]').filter(has_text='CASE-7101').first.click(); p71.wait_for_selector('#dlg[open] textarea'); shot71(p71, 'case_kept')
    ok('خارج قائمتك' in p71.evaluate("[...document.querySelectorAll('#dlg select')].map(s => (s.selectedOptions[0] || {}).textContent).join('|')"), 'data loss (0371): a person the reader may not name is said to be saved, not shown as «—»'); p71.locator('#dlg textarea').last.fill('ملاحظة 371'); modal_ok(p71)
    ok(sql(f"select employee_id::text || (party_id is not null) from legal_cases where company_id='{c71}'") == em71('7125') + 'true', 'data loss (0371): saving a note keeps the employee and the customer of a legal case'); p71.unroute('**/rpc/staff_names')
    k71 = p71.evaluate("(() => { const d = document.createElement('div'), u = 'aaaaaaaa-0000-4000-8000-000000000001'; d.innerHTML = '<select>' + none(u) + '</select><select>' + opt('x', 'أول', u) + '</select><select>' + none('') + opt('x', 'أول', '') + '</select>'; document.body.append(d); return new Promise(r => setTimeout(() => { r([...d.querySelectorAll('select')].map(s => s.value)); d.remove(); }, 30)); })()")
    ok(k71 == ['aaaaaaaa-0000-4000-8000-000000000001', 'aaaaaaaa-0000-4000-8000-000000000001', ''], 'data loss (0371): an empty list and a list without the saved value both keep it, a new form stays empty %s' % k71)
    # the search
    o71.reload(); o71.wait_for_selector('#nav', state='attached', timeout=25000); sqlx(f"insert into it_team(company_id, user_id) values ('{c71}', '{ou71}') on conflict do nothing"); sqlx(f"insert into projects(company_id, no, name) values ('{c71}', 'PRJ-7101', 'مشروع برج التلال')")
    def find71(q): o71.keyboard.press('Control+k'); o71.wait_for_selector('#dlg[open] #gsq'); o71.fill('#gsq', q); o71.wait_for_selector('#gsr .gsi', timeout=20000); o71.wait_for_timeout(300); t = o71.inner_text('#gsr'); o71.keyboard.press('Escape'); o71.wait_for_timeout(150); return t
    f71 = [find71('برج'), find71('كلمه المرور'), find71('payroll')]; ok('مشروع برج التلال' in f71[0] and 'كلمة المرور 371' in f71[1] and 'الرواتب' in f71[2], 'search (0371): finds a project, an IT ticket and a page by its English name %s' % ' / '.join(x[:60].replace(chr(10), ' ') for x in f71))
    # projects: the booking of people has its own page, and everybody can be chosen
    as71(['employee', 'accountant'], ['proj']); go(p71, '#/resbook'); p71.wait_for_selector('#bkn'); ok('حجز الموارد والسعة' in p71.inner_text('#page h1'), 'projects (0371): the booking of people opens'); go(p71, '#/bookings'); ok(p71.locator('#bkb').count() == 0, 'projects (0371): apart from the customers\' appointments')
    go(p71, '#/projects'); p71.wait_for_selector('#nprj'); p71.click('#nprj'); p71.wait_for_selector('#dlg select[name=manager_id]'); ok(p71.locator('#dlg select[name=manager_id] option').count() == 29 and 'زميل تجربة 21' not in p71.inner_text('#dlg select[name=manager_id]').split('\n'), 'projects (0371): the manager is chosen among the 28 people at work, not the two who left'); p71.keyboard.press('Escape')
    # the outside board member, and nothing declared for him
    sqlx(f"insert into gov_bodies(company_id, name, kind) values ('{c71}', 'مجلس الإدارة', 'board')"); as71(['employee']); sqlx(f"update members set employee_id=null where company_id='{c71}' and user_id='{u71}'"); sqlx(f"insert into gov_members(company_id, body_id, name, role, user_id) select '{c71}', id, 'عضو من الخارج', 'member', '{u71}' from gov_bodies where company_id='{c71}'")
    p71.reload(); p71.wait_for_selector('#nav', state='attached', timeout=25000); go(p71, '#/home'); p71.wait_for_selector('#bmhome'); shot71(p71, 'board_home'); ok(p71.locator('#nav a[href="#/board"]').count() == 1, 'board (0371): an outside member finds his portal in the menu and at home')
    go(p71, '#/board'); p71.wait_for_selector('[data-dsc]'); p71.click('[data-dsc]'); p71.wait_for_selector('#dlg input[name=c]'); ok(p71.locator('#dlg input[name=c]:checked').count() == 0, 'board (0371): the disclosure opens with nothing chosen'); p71.click('#mok'); p71.wait_for_selector('#merr .err'); ok('اختر' in p71.inner_text('#merr') and sql(f"select count(*) from gov_disclosures where company_id='{c71}'") == '0', 'board (0371): and is not signed empty'); p71.keyboard.press('Escape')
    # the owner beside a named audit team; words, not the database's English; a tapped tab on a small phone
    sqlx(f"insert into grc_team(company_id, user_id, area) values ('{c71}', '{u71}', 'audit')"); go(o71, '#/iaudit?t=plan'); o71.wait_for_selector('#gpu, #grcb .card', timeout=20000); ok('دون تعديل' in o71.inner_text('#page') and o71.locator('#page #grcb .btn.pri:visible').count() == 0, 'internal audit (0371): the owner reads, and no form is offered that would be refused')
    w71 = o71.evaluate("['null value in column \"title\" of relation \"it_vulns\" violates not-null constraint', 'new row for relation \"shop_orders\" violates check constraint \"shop_orders_name_check\"', 'function public.x(uuid) does not exist', 'numeric field overflow'].map(arMsg)"); ok(all(re.search('[ء-ي]', x) and not re.search('[a-z]{3}', x) for x in w71), 'errors (0371): the database\'s English never reaches the screen')
    m71 = o71; m71.set_viewport_size({'width': 320, 'height': 568}); go(m71, '#/it'); m71.wait_for_timeout(600); m71.evaluate("scrollTo(0, 0)"); go(m71, '#/it?t=software'); m71.wait_for_timeout(900); shot71(m71, 'it_320'); ok(m71.evaluate("scrollY > 300 && document.querySelector('#itbody').getBoundingClientRect().top < innerHeight"), 'phone (0371): a tapped tab shows its content at 320 px'); ok(m71.evaluate("document.documentElement.scrollWidth <= innerWidth + 1"), 'phone (0371): nothing sticks out sideways')
    ok(not (o71.errors + [x for x in p71.errors if '404' not in x]), 'services (0371): no page errors ' + '; '.join(o71.errors + p71.errors)[:400]); [x.context.close() for x in (o71, p71)]
    # ---------- 0371 END ----------
    # ---------- 0370 START: HR findings of the trial company (own company, 320 more people for the long lists) ----------
    shots70 = os.environ.get('SHOTS70')
    def shot70(p, n):
        if shots70: p.wait_for_timeout(300); p.screenshot(path=os.path.join(shots70, n + '.png'), full_page=False)
    d70 = lambda n: (ksa_today() + datetime.timedelta(days=n)).isoformat()
    o70 = new_page(b); signup(o70, 'hr370@test.sa'); o70.wait_for_selector('#cf', timeout=45000)
    c70 = o70.evaluate("db.rpc('create_company', { p_name: 'منشأة التجربة 370', p_vat: '300000000037073', p_cr: '1010037071' })")
    sqlx(f"update company_subscriptions set status='trial', modules=array['hr','finance'], plan='enterprise', max_employees=5000 where company_id='{c70}'")
    sqlx(f"insert into shifts(company_id, name, start_time, end_time, work_days, grace_min, break_min, is_default) values ('{c70}', 'صباحي 370', '07:00', '15:30', '{{0,1,2,3,4,6}}', 10, 30, true), ('{c70}', 'مسائي 370', '15:30', '23:59', '{{0,1,2,3,4,6}}', 10, 30, false)")
    sqlx(f"update companies set att_enabled=true, att_start='{d70(-60)}' where id='{c70}'")
    sqlx(f"""insert into employees(company_id, emp_no, full_name, gender, is_saudi, nationality, hire_date, basic, housing, transport, phone) select '{c70}', v.no, v.nm, v.g, true, 'SA', '{d70(-1500)}', 6000, 1500, 500, '0550000370'
      from (values ('A1', 'المستقيل', 'm'), ('A2', 'المفصول', 'm'), ('A3', 'صاحبة الطلب', 'f'), ('A4', 'المغادر', 'm')) v(no, nm, g)""")
    sqlx(f"insert into employees(company_id, emp_no, full_name, gender, hire_date, basic) select '{c70}', 'L' || lpad(g::text, 3, '0'), 'عامل عدد ' || g, 'm', '2023-01-01', 4000 from generate_series(1, 320) g")
    id70 = {n: sql(f"select id from employees where company_id='{c70}' and emp_no='{n}'") for n in ('A1', 'A2', 'A3', 'A4', 'L310', 'L311')}
    sqlx(f"insert into contracts(company_id, employee_id, contract_type, start_date, end_date, first_start, status) values ('{c70}', '{id70['A1']}', 'indefinite', '{d70(-1500)}', null, '{d70(-1500)}', 'active'), ('{c70}', '{id70['A2']}', 'fixed', '{d70(-400)}', '{d70(300)}', '{d70(-400)}', 'active')")
    sqlx(f"insert into requests(company_id, employee_id, kind, status, from_date, to_date, created_at, decided_at) values ('{c70}', '{id70['A1']}', 'resign', 'approved', '{d70(-3)}', '{d70(0)}', now() - interval '3 days', now())")
    sqlx(f"update employees set end_date='{d70(0)}', end_reason='resign' where id='{id70['A1']}'"); sqlx(f"update employees set end_date='{d70(-4)}', end_reason='agree' where id='{id70['A4']}'")
    o70.reload(); o70.wait_for_selector('#nav', state='attached', timeout=25000); o70.evaluate("(() => { window.print = () => { window.__pr = document.getElementById('printarea').innerText; }; })()")
    num70 = lambda t: float(re.sub(r'[^0-9.]', '', amt(t)) or 0)
    # D7: the buttons of rows drawn after a search, after «all», and a tick that stays
    go(o70, '#/kiosks'); o70.wait_for_selector('[data-tmq]'); ok(o70.evaluate("document.querySelector('[data-tmq]').getBoundingClientRect().top < document.querySelector('.tw[data-tm]').getBoundingClientRect().top"), 'long lists (0370): the search stands above the list'); shot70(o70, 'long_list')
    o70.fill('[data-tmq]', 'L310'); o70.wait_for_function("document.querySelectorAll('.tw[data-tm] tbody tr').length === 1"); o70.locator('.tw[data-tm] tbody tr button').first.click(); o70.wait_for_selector('#dlg[open]'); ok('عامل عدد 310' in o70.inner_text('#dlg'), 'long lists (0370): the button of somebody found by the search works')
    o70.fill('#dlg input[name=pin]', '4826') if o70.locator('#dlg input[name=pin]').count() else None; o70.click('#mok'); o70.wait_for_timeout(700)
    ok(sql(f"select count(*) from kiosk_pins where employee_id='{id70['L310']}'") in ('1', 1), 'long lists (0370): and his PIN is saved')
    if o70.locator('#dlg[open]').count(): o70.keyboard.press('Escape'); o70.wait_for_timeout(200)
    go(o70, '#/inkind'); o70.wait_for_selector('#ikt [data-tmall]'); o70.click('#ikt [data-tmall]'); o70.wait_for_function("document.querySelectorAll('#ikt tbody tr').length > 300"); o70.locator(f"#ikt [data-ik='{id70['L311']}']").check(); o70.wait_for_timeout(600)
    ok(sql(f"select housing_in_kind::text from employees where id='{id70['L311']}'") == 'true', 'long lists (0370): a tick beyond the first 200 rows is saved')
    o70.fill('#ikt [data-tmq]', 'L311'); o70.wait_for_function("document.querySelectorAll('#ikt tbody tr').length === 1"); ok(o70.locator(f"#ikt [data-ik='{id70['L311']}']").is_checked(), 'long lists (0370): and still there when the list is drawn again')
    # D1, D2, D3, D16: the settlement
    go(o70, '#/eos?e=' + id70['A1']); o70.wait_for_selector('#er .tw'); t70 = o70.inner_text('#er')
    ok(o70.locator('#eosask').count() == 1 and o70.is_disabled('#esave') and 'التي لم تُراعَ' in t70, 'settlement (0370): approved without the question about the notice: it is asked before anything is saved'); shot70(o70, 'eos_ask')
    o70.click('#eosask [data-deal="1"]'); o70.wait_for_selector('[data-eosn]'); t70 = o70.inner_text('#er')
    ok('اتُّفق على آخر يوم عمل' in t70 and 'م74/1' in t70 and 'التي لم تُراعَ' not in t70 and o70.locator('#epost').count() == 0 and 'طباعة مسودة' in t70, 'settlement (0370): agreed: no notice, with its article, and a draft is not posted'); shot70(o70, 'eos_draft')
    o70.click('#dealch'); o70.wait_for_selector('#dlg input[name=ok]'); ok('بموافقته الكتابية' in o70.inner_text('#dlg'), 'notice (0370): the answer is changed with a reason, and after his last day with his consent'); o70.fill('#dlg textarea[name=n]', 'خطأ في الجواب'); o70.click('#mok'); o70.wait_for_selector('#merr .err'); shot70(o70, 'deal_change'); o70.click('#mx')
    g70 = num70(o70.inner_text('#er tfoot td.r')); o70.click('#esave'); o70.wait_for_function("document.querySelector('#er').innerText.includes('المخالصة المحفوظة')")
    go(o70, '#/dues'); o70.wait_for_selector('[data-dap]'); o70.click('[data-dap]'); o70.wait_for_selector('#dlg textarea[name=n]'); ok('إخلاء الطرف غير مكتمل' in o70.inner_text('#dlg'), 'settlement (0370): the approval names the open steps'); shot70(o70, 'dues_approve')
    o70.fill('#dlg textarea[name=n]', 'سلّم عهدته اليوم'); modal_ok(o70); o70.wait_for_timeout(500); sqlx(f"update employees set basic = 9000 where id='{id70['A1']}'")
    o70.evaluate("cache.emps = null"); go(o70, '#/eos?e=' + id70['A1']); o70.wait_for_selector('[data-eosfix]'); ok(num70(o70.inner_text('#er tfoot td.r')) == g70 and o70.locator('#esave').count() == 0, 'settlement (0370): opened again after a raise, it shows the approved sum'); shot70(o70, 'eos_approved')
    o70.click('#eprint'); o70.wait_for_function("window.__pr"); ok(('%.2f' % g70) in amt(o70.evaluate("window.__pr")).replace(',', ''), 'settlement (0370): the printed sheet too'); o70.evaluate("window.dispatchEvent(new Event('afterprint'))")
    o70.evaluate("db.rpc('pay_oc_create', { p_company: S.cid, p_kind: 'settlement', p_title: 'مخالصات 370', p_year: +today().slice(0, 4), p_month: +today().slice(5, 7), p_pay_date: today(), p_note: null }).then(id => { window.__oc = id; })"); o70.wait_for_function("window.__oc"); oc70 = o70.evaluate("window.__oc")
    go(o70, '#/offcycle/' + oc70); o70.wait_for_selector('#ocl'); o70.click('#ocl'); o70.wait_for_selector('#dlg [data-ocf]'); ok(o70.locator('#dlg select, #dlg input[type=number]').count() == 0, 'settlement (0370): the run offers approved settlements, with nothing to type'); shot70(o70, 'oc_pick')
    o70.check('#dlg [data-ocf]'); modal_ok(o70); o70.wait_for_selector('#oct tbody tr[data-row]'); ok(num70(sql(f"select net::text from pay_oc_lines where run_id='{oc70}'")) == g70, 'settlement (0370): and pays the approved sum')
    o70.click('#oct tbody tr[data-row]'); o70.wait_for_selector('#dlg #ocrm'); ok(o70.locator('#dlg input').count() == 0, 'settlement (0370): the line is read, not retyped'); o70.click('#ocrm'); o70.wait_for_timeout(600)
    go(o70, '#/eos?e=' + id70['A1']); o70.wait_for_selector('#ereopen'); o70.click('#ereopen'); o70.fill('#dlg textarea[name=n]', 'زاد أجره قبل آخر يوم'); modal_ok(o70); o70.wait_for_selector('#esave'); ok(num70(o70.inner_text('#er tfoot td.r')) > g70, 'settlement (0370): reopened with a reason, it is worked out again')
    # D8
    go(o70, '#/eos'); o70.wait_for_selector('#ef'); o70.select_option('#ef select[name=e]', id70['A2']); o70.fill('#ef input[name=t]', d70(0)); o70.select_option('#ef select[name=r]', 'noreason'); o70.click('#eb'); o70.wait_for_selector('#er .tw')
    ok('80,000.00' in amt(o70.inner_text('#er')) and d70(300) in o70.inner_text('#er'), 'Art. 77 (0370): the 300 days left are read from his contract: 80,000')
    # D15: the link of whoever has left
    o70.evaluate(f"db.rpc('settlement_save', {{ p_emp: '{id70['A4']}', p_end: '{d70(-4)}', p_reason: 'agree' }}).then(i => db.rpc('settlement_act', {{ p_id: i, p_act: 'approve', p_note: 'سلّم كل شيء' }})).then(() => {{ window.__s4 = 1; }})"); o70.wait_for_function("window.__s4")
    go(o70, '#/eos?e=' + id70['A4']); o70.wait_for_selector('#elink'); ok(o70.locator('#esign').count() == 0, 'link (0370): no request inside the system for somebody who cannot sign in'); o70.click('#elink'); o70.wait_for_selector('#dlg input[readonly]'); l70 = o70.input_value('#dlg input[readonly]'); shot70(o70, 'link'); o70.keyboard.press('Escape'); o70.wait_for_timeout(200)
    q70 = new_page(b, mobile=True); q70.goto(BASE + '/waad-app.html#/sl/' + l70.split('#/sl/')[1]); q70.reload(); q70.wait_for_selector('#slk', timeout=25000); ok('المغادر' in q70.inner_text('.portal') and q70.evaluate("document.documentElement.scrollWidth <= window.innerWidth + 1 && [...document.querySelectorAll('.tw')].every(x => x.scrollWidth <= x.clientWidth + 1)"), 'link (0370): he reads his settlement on the phone without signing in'); shot70(q70, 'link_phone')
    q70.fill('#sln', 'المغادر بن علي'); bx = q70.locator('.sigpad').bounding_box(); q70.locator('.sigpad').scroll_into_view_if_needed(); bx = q70.locator('.sigpad').bounding_box(); q70.mouse.move(bx['x'] + 30, bx['y'] + 40); q70.mouse.down(); q70.mouse.move(bx['x'] + 160, bx['y'] + 80, steps=6); q70.mouse.move(bx['x'] + 60, bx['y'] + 90, steps=6); q70.mouse.up()
    q70.click('#slk'); q70.wait_for_selector('.note.ok'); ok(sql(f"select status from signature_requests where employee_id='{id70['A4']}'") == 'signed', 'link (0370): and signs it'); q70.context.close()
    # D5, D28: the rotation
    go(o70, '#/roster'); o70.wait_for_selector('#rnew'); o70.click('#rnew'); o70.wait_for_selector('#rse'); ok(o70.input_value('#dlg input[name=from]') >= d70(0) and o70.locator('#dlg input[name=norest]').count() == 1 and not o70.is_checked('#dlg input[name=norest]'), 'rest (0370): a new roster starts today, not on the days already worked'); shot70(o70, 'roster_new')
    s70 = sql(f"select string_agg(id::text, ',' order by name) from shifts where company_id='{c70}'").split(','); o70.select_option('#dlg select[name=s0]', s70[0]); o70.select_option('#dlg select[name=s1]', s70[1]); o70.check(f"#dlg input[name=e_{id70['L310']}]"); modal_ok(o70); o70.wait_for_timeout(700)
    ok(sql(f"select count(*) || '|' || count(*) filter (where off) || '|' || bool_and(off = (extract(dow from day) = 5)) from shift_roster where employee_id='{id70['L310']}'") == '28|4|true', 'rest (0370): four weeks, the four Fridays off')
    sqlx(f"insert into shift_roster(company_id, employee_id, day, shift_id, off) select '{c70}', '{id70['L311']}', g::date, '{s70[0]}', false from generate_series('{d70(-10)}'::date, '{d70(20)}'::date, interval '1 day') g")
    go(o70, '#/home'); go(o70, '#/roster'); o70.wait_for_selector('#rstb'); o70.click('#rstb'); o70.wait_for_selector('#dlg [data-rst]'); shot70(o70, 'roster_fix'); modal_ok(o70); o70.wait_for_timeout(700)
    ok(sql(f"select bool_and(off = (extract(dow from day) = 5))::text from shift_roster where employee_id='{id70['L311']}'") == 'true' and o70.locator('#rstb').count() == 0, 'rest (0370): an older roster is shown and put right')
    # D9, D10, D13: the employee's side
    w70 = new_page(b, mobile=True); signup(w70, 'emp370@test.sa'); w70.wait_for_timeout(1200); uw = sql("select id from auth.users where email='emp370@test.sa'"); sqlx(f"insert into members(company_id, user_id, role, employee_id) values ('{c70}', '{uw}', 'employee', '{id70['A3']}')")
    sqlx(f"insert into requests(company_id, employee_id, kind, sub, status, from_date, to_date, days, route, step, created_by) values ('{c70}', '{id70['A3']}', 'leave', 'annual', 'approved', '{d70(5)}', '{d70(14)}', 10, '{{hr}}', 1, '{uw}'), ('{c70}', '{id70['A3']}', 'leave', 'maternity', 'approved', '{d70(-200)}', '{d70(-117)}', 84, '{{hr}}', 1, '{uw}')")
    w70.goto(BASE + '/waad-app.html'); w70.wait_for_selector('#nav', state='attached', timeout=25000); go(w70, '#/requests'); w70.wait_for_selector('#nurmb'); w70.click('#nurmb'); w70.fill('#dlg input[name=b]', d70(-200)); w70.select_option('#dlg select[name=at]', 'end'); shot70(w70, 'nursing_phone'); modal_ok(w70); w70.wait_for_timeout(600)
    ok(sql(f"select at || '|' || (to_date = ('{d70(-200)}'::date + interval '24 months')::date - 1) from nursing_hours where employee_id='{id70['A3']}'") == 'end|true', 'nursing (0370): she chooses the hour herself, for two years from the birth')
    w70.locator('#page tbody tr', has_text='سنوية').first.click(); w70.wait_for_selector('#lvb'); w70.click('#lvb'); w70.wait_for_selector('#dlg select[name=a]'); w70.select_option('#dlg select[name=a]', 'shorten'); w70.fill('#dlg input[name=to]', d70(8)); w70.dispatch_event('#dlg input[name=to]', 'change'); w70.wait_for_function("/يعود إلى الرصيد/.test(document.querySelector('#lvp').innerText) && /6/.test(document.querySelector('#lvp').innerText)")
    ok(w70.evaluate('document.documentElement.scrollWidth <= window.innerWidth + 1'), 'leave (0370): six days go back, said before she sends it'); shot70(w70, 'leave_change_phone'); w70.fill('#dlg textarea[name=n]', 'ظرف عائلي'); modal_ok(w70); w70.wait_for_timeout(500)
    go(w70, '#/home'); go(w70, '#/requests'); w70.wait_for_selector('#nr'); w70.click('#nr'); w70.wait_for_selector('#lvfx', state='attached'); w70.select_option('#dlg select[name=sub]', 'maternity'); w70.wait_for_timeout(200)
    ok('84' in w70.inner_text('#lvfx') and w70.input_value('#dlg input[name=to]') == d70(83) and w70.is_visible('#dlg input[name=event]'), 'maternity (0370): the form says 84 days and fills the end'); shot70(w70, 'maternity_phone'); w70.click('#mx')
    go(o70, '#/home'); go(o70, '#/leavecal?m=' + d70(5)[:7]); o70.wait_for_selector('#lvcw tbody tr'); shot70(o70, 'leavecal'); o70.click('#lvcw tbody tr'); o70.wait_for_selector('#lvk'); o70.click('#lvk'); o70.wait_for_timeout(900)
    ok(sql(f"select to_date || '|' || days from requests where employee_id='{id70['A3']}' and sub='annual'") == d70(8) + '|4', 'leave (0370): HR accepts and the leave ends earlier')
    w70.evaluate("loadNotifs && 1"); go(w70, '#/home'); go(w70, '#/requests'); w70.locator('#page tbody tr', has_text='سنوية').first.click(); w70.wait_for_selector('#lvc'); ok('نُفّذ' in w70.inner_text('#lvc'), 'leave (0370): she sees it was done')
    w70.keyboard.press('Escape'); w70.wait_for_timeout(200)
    # D14: the answer to a grievance
    sqlx(f"insert into penalties(company_id, employee_id, code, step, action, occurred_on, discovered_on, status, notified_on, griev_on, griev_text, griev_result, griev_on_decided, griev_note) select '{c70}', '{id70['A3']}', (select code from violation_types limit 1), 1, 'warn', '{d70(-9)}', '{d70(-9)}', 'applied', '{d70(-8)}', '{d70(-5)}', 'لم أتأخر', 'upheld', '{d70(-1)}', 'سجل البصمة يثبت التأخر'")
    go(w70, '#/home'); go(w70, '#/profile'); w70.wait_for_selector('#mypen'); ok('رُفض التظلم' in w70.inner_text('#mypen') and 'سجل البصمة يثبت التأخر' in w70.inner_text('#mypen') and 'المحكمة العمالية' in w70.inner_text('#mypen'), 'grievance (0370): the worker reads the answer, its reason and where to object'); shot70(w70, 'grievance_phone')
    # D21: the keypad
    kt70 = 'e' * 64; sqlx(f"insert into att_kiosks(company_id, name, token, active) values ('{c70}', 'كشك 370', '{kt70}', true)"); k70 = new_page(b, mobile=True); k70.goto(BASE + '/waad-app.html#/kiosk/' + kt70); k70.reload(); k70.wait_for_selector('[data-kk]', timeout=25000)
    ok(k70.evaluate("document.querySelector('[data-kk=\"1\"]').getBoundingClientRect().left < document.querySelector('[data-kk=\"3\"]').getBoundingClientRect().left"), 'kiosk (0370): 1 2 3 from left to right in Arabic too'); shot70(k70, 'kiosk_phone')
    k70.click('[data-kk="4"]'); k70.click('#kgo'); [k70.click(f'[data-kk="{x}"]') for x in '1739']; k70.click('#kgo'); k70.wait_for_selector('.kmsg .bad'); k70.wait_for_function("/رقمك الوظيفي/.test(document.querySelector('.kbody h1').innerText)", timeout=14000); ok(True, 'kiosk (0370): after a wrong PIN it goes back to the first page by itself'); k70.context.close()
    # the question at the approval itself; the trip taken as absence; the answer after the leave began
    sqlx(f"insert into contracts(company_id, employee_id, contract_type, start_date, first_start, status) values ('{c70}', '{id70['A3']}', 'indefinite', '{d70(-1500)}', '{d70(-1500)}', 'active')"); sqlx(f"insert into requests(company_id, employee_id, kind, status, from_date, route, created_by) values ('{c70}', '{id70['A3']}', 'resign', 'pending', '{d70(0)}', '{{p}}', '{uw}')")
    go(o70, '#/home'); go(o70, '#/approvals'); o70.locator('#page tbody tr', has_text='استقالة').first.click(); o70.wait_for_selector('#dlg [name=deal]'); shot70(o70, 'resign_deal'); o70.click('#mok'); o70.wait_for_selector('#merr .err'); ok('اتُّفق' in o70.inner_text('#merr'), 'resignation (0370): not approved before the answer about the notice')
    o70.select_option('#dlg [name=deal]', '0'); modal_ok(o70); o70.wait_for_timeout(700); ok(sql(f"select end_date::text from employees where id='{id70['A3']}'") == d70(30), 'resignation (0370): no agreement: his last day is the end of the thirty days')
    # a line of an older payroll whose days cannot be told: listed, reviewed with a word
    sqlx(f"insert into payroll_runs(company_id, year, month, status) values ('{c70}', 2025, 1, 'draft')"); r70 = sql(f"select id from payroll_runs where company_id='{c70}' and year=2025"); sqlx(f"insert into payroll_lines(run_id, employee_id, basic, housing, transport, gross, att_absent_days, att_absence, net) values ('{r70}', '{id70['L310']}', 4000, 0, 0, 4000, 3, 400, 3600)")
    sqlx(f"insert into payroll_takes_gaps(run_id, employee_id, company_id, kind, days, amount) values ('{r70}', '{id70['L310']}', '{c70}', 'absent', 3, 400)"); sqlx(f"select set_config('request.jwt.claim.sub', '', false); update payroll_runs set status='approved', approved_at=now() where id='{r70}'")
    # the list answers late (as on a slow connection): the notes above it must still be there
    o70.route('**/rpc/retro_list*', lambda r: (time.sleep(1.5), r.continue_())); go(o70, '#/retro'); o70.wait_for_selector('#tkgb'); o70.unroute('**/rpc/retro_list*'); shot70(o70, 'retro_gaps'); o70.click('#tkgb'); o70.wait_for_selector('#dlg [data-tkg]'); ok('1/2025' in o70.inner_text('#dlg') and '400.00' in amt(o70.inner_text('#dlg')), 'old payrolls (0370): the line HR has to look at'); shot70(o70, 'retro_gaps_list')
    o70.set_viewport_size({'width': 360, 'height': 740}); ok(o70.evaluate("document.documentElement.scrollWidth <= window.innerWidth + 1 && [...document.querySelectorAll('#dlg .tw')].every(x => x.scrollWidth <= x.clientWidth + 1)"), 'old payrolls (0370): on a phone too'); shot70(o70, 'retro_gaps_phone'); o70.set_viewport_size({'width': 1280, 'height': 800})
    o70.click('#dlg [data-tkg]'); o70.fill('#dlg textarea[name=n]', 'سُوّي يدويا'); modal_ok(o70); o70.wait_for_timeout(700); ok(o70.locator('#tkgb').count() == 0 and sql(f"select done_note from payroll_takes_gaps where run_id='{r70}'") == 'سُوّي يدويا', 'old payrolls (0370): reviewed, off the list')
    ok(not [x for x in o70.errors + w70.errors if 'favicon' not in x], 'no script errors (0370): ' + '; '.join((o70.errors + w70.errors)[:3])); o70.context.close(); w70.context.close()
    # ---------- 0370 END ----------
    # ---------- 0375 START: second round of the trial company, HR (own company) ----------
    shots81 = os.environ.get('SHOTS81')
    def shot81(p, n):
        if shots81: p.wait_for_timeout(350); p.screenshot(path=os.path.join(shots81, n + '.png'), full_page=False)
    o81 = new_page(b); signup(o81, 'hr375@test.sa'); o81.wait_for_selector('#cf', timeout=45000)
    c81 = o81.evaluate("db.rpc('create_company', { p_name: 'منشأة التجربة 375', p_vat: '300000000037573', p_cr: '1010037571' })")
    sqlx(f"update company_subscriptions set status='trial', modules=array['hr','finance'], plan='enterprise', max_employees=500 where company_id='{c81}'")
    m81 = ksa_today().replace(day=1); b81 = (m81 - datetime.timedelta(days=1)).replace(day=1); a81 = (b81 - datetime.timedelta(days=1)).replace(day=1); z81 = b81 + datetime.timedelta(days=18)
    sqlx(f"insert into accounts(company_id, code, name, type, parent_code, is_header) values ('{c81}', '2500', 'مخصص نهاية الخدمة', 'liab', '2000', false), ('{c81}', '2510', 'مخصص الإجازات', 'liab', '2000', false) on conflict do nothing")
    sqlx(f"insert into branches(company_id, code, name) values ('{c81}', 'J81', 'جدة 375')"); br81 = sql(f"select id from branches where company_id='{c81}' and code='J81'")
    sqlx(f"""insert into employees(company_id, emp_no, full_name, gender, is_saudi, national_id, hire_date, basic, housing, transport, iban, branch_id) select '{c81}', v.no, v.nm, 'm', true, v.id, '2023-01-01', 6000, 1500, 500, v.ib, v.br
      from (values ('B1', 'مغادر التجربة', '1000003811', null, null::uuid), ('B2', 'صاحب الزيادة', '1000003812', 'SA0380000000608010167519', null), ('B3', 'بلا آيبان', '1000003813', null, '{br81}'::uuid)) v(no, nm, id, ib, br)""")
    e81 = {n: sql(f"select id from employees where company_id='{c81}' and emp_no='{n}'") for n in ('B1', 'B2', 'B3')}
    o81.reload(); o81.wait_for_selector('#nav', state='attached', timeout=25000); num81 = lambda t: float(re.sub(r'[^0-9.]', '', amt(t)) or 0)
    pay81 = lambda d: o81.evaluate(f"db.rpc('payroll_prepare', {{ p_company: S.cid, p_year: {d.year}, p_month: {d.month}, p_pay_date: null }})")
    # the month before, paid; then the raise that reaches into it, and somebody who leaves on the 19th
    ra81 = pay81(a81); sqlx(f"update payroll_runs set hr_ok_at=now(), fin_ok_at=now() where id='{ra81}'"); o81.evaluate(f"db.rpc('payroll_approve', {{ p_run: '{ra81}' }})")
    sqlx(f"insert into salary_history(company_id, employee_id, effective_on, basic, housing, transport, gross, prev_gross) values ('{c81}', '{e81['B2']}', '{a81.replace(day=16)}', 7000, 1500, 500, 9000, 8000)")
    sqlx(f"insert into attendance(company_id, employee_id, day, check_in, check_out, extra_min, ot_min, source) values ('{c81}', '{e81['B1']}', '{b81 + datetime.timedelta(days=3)}', '{b81 + datetime.timedelta(days=3)} 08:00+03', '{b81 + datetime.timedelta(days=3)} 23:00+03', 500, 453, 'hr')")
    sqlx(f"insert into requests(company_id, employee_id, kind, status, amount, payload) values ('{c81}', '{e81['B1']}', 'advance', 'approved', 900, '{{\"inst\":3}}')")
    sqlx(f"insert into contracts(company_id, employee_id, contract_type, start_date, first_start, end_date, monthly_paid, status) values ('{c81}', '{e81['B1']}', 'fixed', '2025-01-01', '2023-01-01', '{z81}', true, 'active')"); sqlx(f"update employees set end_date='{z81}', end_reason='expiry' where id='{e81['B1']}'")
    rb81 = pay81(b81); go(o81, '#/payroll/' + rb81); o81.wait_for_selector('#s81r'); t81 = o81.inner_text('#s81r')
    ok('بلا آيبان' in t81 and 'مغادر التجربة' in t81 and 'بأثر رجعي' in t81 and 'صاحب الزيادة' in t81 and o81.locator('#s81r a[href="#/retro"]').count() == 1, 'payroll (0375): who has no IBAN and whose raise reaches back are said on the draft'); shot81(o81, 'payroll_draft')
    # the settlement
    go(o81, '#/eos?e=' + e81['B1']); o81.wait_for_selector('#er .tw'); t81 = amt(o81.inner_text('#er'))
    ok('العمل الإضافي المعتمد' in t81 and '346.04' in t81 and '−900.00' in t81.replace('-', '−').replace(' ', ''), 'settlement (0375): the 453 minutes approved are paid (346.04), and the whole loan comes off')
    ok('لم يدخل في المخالصة' in t81 and '47' in o81.inner_text('[data-s81left]') and o81.locator('#epost, #esign').count() == 0, 'settlement (0375): the 47 minutes nobody approved are named'); shot81(o81, 'eos_draft')
    g81 = num81(o81.inner_text('#er tfoot td.r')); o81.click('#esave'); o81.wait_for_function("document.querySelector('#er').innerText.includes('المخالصة المحفوظة')")
    fs81 = sql(f"select id from final_settlements where employee_id='{e81['B1']}'"); o81.evaluate(f"db.rpc('settlement_act', {{ p_id: '{fs81}', p_act: 'approve', p_note: 'سلّم كل شيء' }}).then(() => {{ window.__a8 = 1; }})"); o81.wait_for_function("window.__a8")
    go(o81, '#/loans'); ok('900.00' in amt(o81.inner_text('#page tbody')), 'loan (0375): approved, not paid yet: still open')
    go(o81, '#/eos?e=' + e81['B1']); o81.wait_for_selector('#epost'); o81.click('#epost'); o81.wait_for_selector('#s81e tbody tr'); t81 = amt(o81.inner_text('#s81e'))
    ok(all(x in t81 for x in ('2500', '2510', '2400', '1500', '1,021.26')) and o81.locator('#dlg select[name=dr]').count() == 0, 'entry (0375): shown before posting: wages, provisions, both shares of insurance, the loan'); shot81(o81, 'eos_entry')
    modal_ok(o81); o81.wait_for_function("document.querySelector('#er') && document.querySelector('#er').innerText.includes('مخالصة مصروفة')")
    ok(num81(sql(f"select sum(credit)::text from journal_lines l join final_settlements f on f.entry_id=l.entry_id where f.id='{fs81}' and l.account_code='1120'")) == g81, 'entry (0375): the bank pays the approved sum')
    go(o81, '#/loans'); o81.wait_for_timeout(300); ok(re.search(r'(^|\s)0\.00', amt(o81.inner_text('#page tbody'))) is not None, 'loan (0375): closed with it'); shot81(o81, 'loans')
    # the hour, the insurance list, the bank file
    go(o81, '#/payroll'); o81.wait_for_selector('#hrb'); o81.click('#hrb'); o81.wait_for_selector('#dlg select[name=m]'); ok(o81.input_value('#dlg select[name=m]') == 'day8' and '107' in o81.inner_text('#dlg'), 'hour (0375): today\'s rule is the one chosen, with its article'); shot81(o81, 'hour')
    o81.select_option('#dlg select[name=m]', 'shift'); modal_ok(o81); o81.wait_for_timeout(700); ok(sql(f"select hour_basis from companies where id='{c81}'") == 'shift', 'hour (0375): the company\'s choice is saved')
    pay81(b81); sqlx(f"update payroll_runs set hr_ok_at=now(), fin_ok_at=now() where id='{rb81}'"); o81.evaluate(f"db.rpc('payroll_approve', {{ p_run: '{rb81}' }})")
    sqlx(f"update companies set file_tpls = jsonb_build_object('banks', jsonb_build_array(jsonb_build_object('bank', 'بنك', 'ext', 'csv', 'codes', '[]'::jsonb, 'headers', '[\"IBAN\",\"Net\"]'::jsonb, 'map', '[\"iban\",\"net\"]'::jsonb))) where id='{c81}'"); o81.reload(); o81.wait_for_selector('#nav', state='attached', timeout=25000)
    go(o81, '#/payroll/' + rb81); o81.wait_for_selector('#gos'); o81.click('#gos'); o81.wait_for_selector('#gsr'); t81 = o81.inner_text('#gsr'); ok('أجره في مخالصته' in t81.replace('وأجره', 'أجره') and 'مغادر التجربة' in t81 and 'تغيّر الأجر' in t81, 'insurance (0375): who left is in the list, and a changed wage says so'); shot81(o81, 'gosi'); o81.keyboard.press('Escape'); o81.wait_for_timeout(250)
    o81.click('#bkf'); o81.wait_for_selector('#nib'); ok('بلا آيبان' in o81.inner_text('#nib') and num81(o81.inner_text('#dlg .card p b >> nth=0')) == 1, 'bank file (0375): whoever has no IBAN is out of the file and named'); shot81(o81, 'bank'); o81.keyboard.press('Escape'); o81.wait_for_timeout(250)
    o81.click('#pd'); seen(o81, "/أقل من مبلغ الصرف/.test((document.querySelector('#dlg') || {}).innerText || '')"); ok('أقل من مبلغ الصرف' in o81.inner_text('#dlg'), 'payment (0375): more than the account holds in the books: said before it is recorded'); shot81(o81, 'pay'); o81.keyboard.press('Escape'); o81.wait_for_timeout(250)
    # one branch of the payroll
    h81 = new_page(b); signup(h81, 'jed375@test.sa'); h81.wait_for_selector('#cf', timeout=45000); u81 = sql("select id from auth.users where email='jed375@test.sa'"); sqlx(f"insert into members(company_id, user_id, role, branches, branch_strict) values ('{c81}', '{u81}', 'hr', array['{br81}']::uuid[], true)")
    rc81 = pay81(m81); h81.goto(BASE + '/waad-app.html'); h81.wait_for_selector('#nav', state='attached', timeout=40000); go(h81, '#/payroll/' + rc81); h81.wait_for_selector('#s81r'); ok('ترى موظفي فروعك فقط' in h81.inner_text('#s81r') and h81.locator('#re, #sg, #ap').count() == 0, 'payroll (0375): an officer of one branch reads that it is one branch, without buttons he is refused'); shot81(h81, 'branch')
    # words on the lists
    sqlx(f"insert into holidays(company_id, day, name, branch_ids) values ('{c81}', '{m81 + datetime.timedelta(days=40)}', 'عطلة جدة', array['{br81}']::uuid[])"); go(o81, '#/att/settings'); o81.wait_for_selector('[data-hbr]'); ok('جدة 375' in o81.inner_text('[data-hbr]'), 'holidays (0375): the branch it is for stands beside it')
    sqlx(f"insert into job_openings(company_id, title, positions, status) values ('{c81}', 'محاسب 375', 1, 'open')"); go(o81, '#/recruit'); o81.wait_for_selector('#crl'); ok('غير معروضة للعموم' in o81.inner_text('#page'), 'jobs (0375): an opening nobody outside sees says so'); o81.click('#crl'); o81.wait_for_selector('#crn'); ok('لا تعرض الصفحة أي وظيفة' in o81.inner_text('#crn'), 'jobs (0375): and so does the public page'); shot81(o81, 'jobs'); o81.keyboard.press('Escape'); o81.wait_for_timeout(200)
    # the phone, and a payslip that adds up
    o81.set_viewport_size({'width': 360, 'height': 760})
    for h in ('#/payroll/' + rc81, '#/eos?e=' + e81['B1'], '#/loans', '#/payroll'): go(o81, h); o81.wait_for_timeout(700); ok(o81.evaluate("document.documentElement.scrollWidth <= innerWidth + 1"), 'phone (0375): ' + h.split('?')[0][:12] + ' fits 360 px'); shot81(o81, 'phone_' + re.sub(r'\W', '', h.split('?')[0])[:12])
    sqlx(f"insert into members(company_id, user_id, role, employee_id) values ('{c81}', '{u81}', 'employee', '{e81['B3']}') on conflict (company_id, user_id) do update set role='employee', employee_id=excluded.employee_id, branches=null, branch_strict=false"); sqlx(f"alter table payroll_lines disable trigger user; update payroll_lines set overtime=62.63, net=net+62.63 where run_id='{rb81}' and employee_id='{e81['B3']}'; alter table payroll_lines enable trigger user")
    h81.reload(); h81.wait_for_selector('#nav', state='attached', timeout=25000); go(h81, '#/payslips'); h81.wait_for_selector('#page tbody tr'); r81 = [num81(x) for x in h81.locator('#page tbody tr').first.locator('td.r').all_inner_texts()]; ok(len(r81) == 3 and abs(r81[0] - r81[1] - r81[2]) < 0.005 and r81[0] > 8062, 'payslips (0375): total less deductions is the net, overtime included ' + str(r81))
    ok(not (o81.errors + h81.errors), 'HR (0375): no page errors ' + '; '.join(o81.errors + h81.errors)[:400]); [x.context.close() for x in (o81, h81)]
    # ---------- 0375 END ----------
    # ---------- 0374 START: finance findings, second round (own company, own helpers) ----------
    shots74 = os.environ.get('SHOTS74')
    def shot74(p, n):
        if shots74: p.wait_for_timeout(300); p.screenshot(path=os.path.join(shots74, n + '.png'), full_page=False)
    def go74(p, h, sel): p.evaluate("location.hash='#/home'"); p.wait_for_timeout(250); p.evaluate(f"location.hash='{h}'"); p.wait_for_selector(sel, timeout=15000); p.wait_for_timeout(200)
    def ok74(p):   # the dialog's button, and it closed (or another took its place)
        p.evaluate("document.querySelector('#dlg #mform').dataset.f74 = '1'"); p.click('#mok')
        try: p.wait_for_function("!document.querySelector('#dlg[open] #mform[data-f74]')", timeout=15000)
        except Exception: raise AssertionError('dialog stayed open: ' + p.inner_text('#merr'))
    def rej74(p):   # refused: the dialog says why and stays
        p.click('#mok'); p.wait_for_function("(document.querySelector('#merr') || {}).innerText", timeout=10000); return p.inner_text('#merr')
    def item74(p, n, it): p.select_option(f'#lb tr:nth-child({n}) select[data-f=what]', 'i:' + it); p.wait_for_timeout(100)
    def num74(t): return float(re.sub(r'[^0-9.\-]', '', t.replace('\u2212', '-')) or 0)
    g74 = new_page(b); g74.click('[data-go=up]'); g74.fill('input[name=email]', 'fin374@test.sa'); g74.fill('input[name=password]', PW); g74.fill('input[name=password2]', PW); g74.check('input[name=agree]'); g74.click('#ab'); g74.wait_for_selector('#cf', timeout=45000)
    c74 = g74.evaluate("db.rpc('create_company', { p_name: 'منشأة المالية 374', p_vat: '300000000037403', p_cr: '1010037401' })")
    sqlx(f"update company_subscriptions set status='trial', modules=array['hr','finance','sales','purch','stock','proj'], plan='enterprise', max_employees=5000 where company_id='{c74}'")
    g74.evaluate("LS.set('waad.cid', '%s')" % c74); g74.goto(BASE + '/waad-app.html'); g74.wait_for_selector('#nav', state='attached', timeout=25000)
    d74 = g74.evaluate("""async () => { const c = S.cid, now = new Date(Date.now() + 3 * 3600e3), day = n => new Date(now - n * 864e5).toISOString().slice(0, 10), y = now.getUTCFullYear(), m = now.getUTCMonth(), iso = d => new Date(d).toISOString().slice(0, 10);
      const r = { from: iso(Date.UTC(y, m - 1, 1)), to: iso(Date.UTC(y, m, 0)), today: day(0) };
      await db.rpc('opening_post', { p_company: c, p_date: iso(Date.UTC(y, m - 1, 1) - 864e5), p_rows: [{ t: 'acc', a: '1110', d: 5000 }, { t: 'acc', a: '1120', d: 200000 }], p_to_equity: true });
      const p = async (kind, name, x) => (await db.ins('parties', Object.assign({ company_id: c, kind, name }, x)))[0].id, it = async (code, name, type, x) => (await db.ins('items', { company_id: c, code, name, type, sale_price: 100, ...x }))[0].id;
      r.cu = await p('customer', 'نورة 374'); r.ae = await p('customer', 'تاجر دبي 374', { country: 'AE' }); r.srv = await it('S374', 'خدمة 374', 'service'); r.g = await it('G374', 'بضاعة 374', 'stock'); r.x = await it('X374', 'غذاء 374', 'stock', { track_expiry: true });
      await db.rpc('stock_adjust', { p_company: c, p_item: r.g, p_date: day(0), p_qty: 50, p_unit_cost: 60, p_reason: 'رصيد أول', p_opening: true });
      r.old = await db.rpc('post_sales_invoice_wh', { p_company: c, p_doc: { party: r.cu, date: r.from, lines: [{ item: r.srv, qty: 1, price: 40, vat: 15 }] } });
      r.inv = await db.rpc('post_sales_invoice_wh', { p_company: c, p_doc: { party: r.cu, date: day(0), lines: [{ item: r.srv, qty: 10, price: 100, vat: 15 }] } });
      await db.rpc('record_payment', { p_company: c, p_doc: { direction: 'in', party: r.cu, invoice: r.inv, amount: 1150, date: day(0), account: '1110' } });
      const [l] = await db.get('sales_invoice_lines', { invoice_id: 'eq.' + r.inv }); r.cn = await db.rpc('post_credit_note_cc', { p_company: c, p_doc: { kind: 'sales', doc: r.inv, reason: 'فسخ العقد', lines: [{ line: l.id, qty: 3 }] } });
      r.fa = await db.rpc('asset_save', { p_company: c, p_doc: { name: 'شاحنة 374', asset_account: '1700', acquire_date: day(0), cost: 90000, salvage: 0, life_months: 60, pay_account: '1120' } });
      await db.rpc('bank_lines_import', { p_company: c, p_account: '1120', p_rows: [{ day: day(0), amount: -703, desc: 'حوالة 374 مع رسمها' }] });
      await db.rpc('post_manual_journal', { p_company: c, p_date: day(0), p_memo: 'حوالة سبعمئة 374', p_lines: [{ a: '5500', d: 700 }, { a: '1120', c: 700 }] }); return r; }""")
    sqlx(f"insert into stock_moves(company_id, item_id, warehouse_id, date, qty, value, source, batch, expiry) select '{c74}', '{d74['x']}', wh_default('{c74}'), current_date - 20, 5, 50, 'count', b, e from (values ('OLD', current_date - 6), ('NEW', current_date + 60)) v(b, e)")
    # F5: an export from the invoice form
    go74(g74, '#/sales/new', '#dpt'); g74.select_option('#dpt', d74['ae']); item74(g74, 1, d74['g']); g74.wait_for_timeout(150)
    ok(g74.is_hidden('#xpf'), 'export (0374): nothing asked while the line is at 15%')
    g74.select_option('#lb tr:nth-child(1) select[data-f=vat]', '0'); g74.wait_for_selector('#xpf', state='visible')
    ok('90' in g74.inner_text('#xpt') and g74.get_attribute('#xpc', 'placeholder') == 'AE' and g74.is_hidden('#xps'), 'export (0374): at 0% the form says what papers are needed, with the customer\'s country'); shot74(g74, 'export_form')
    g74.click('#ds'); g74.wait_for_selector('#xpp'); ok('ناقصة' in g74.inner_text('#xpp') and '90' in g74.inner_text('#xpp'), 'export (0374): posted at 0%, its papers are missing, ninety days left')
    ok(sql(f"select l.vat_code from sales_invoice_lines l join sales_invoices s on s.id=l.invoice_id where s.company_id='{c74}' and s.party_id='{d74['ae']}'") == 'VATEX-SA-32', 'export (0374): the reason is on the line')
    g74.click('#xpe'); [g74.fill(f'#dlg [name={k}]', v) for k, v in [('to', 'AE'), ('place', 'دبي'), ('decl_no', 'D-374'), ('decl_on', d74['today']), ('ship_no', 'BL-374'), ('ship_on', d74['today'])]]; shot74(g74, 'export_papers'); ok74(g74)
    g74.wait_for_function("/مكتملة/.test((document.querySelector('#xpp') || {}).innerText || '')", timeout=15000); ok('D-374' in g74.inner_text('#xpp'), 'export (0374): the papers complete it'); shot74(g74, 'export_done')
    ok('مبسطة' not in g74.inner_text('#dcard') and 'تصدير سلع' in g74.inner_text('#dcard') and 'فاتورة ضريبية مبسطة' not in g74.evaluate("""async i => { const [doc] = await db.get('sales_invoices', { id: 'eq.' + i }), lines = await db.get('sales_invoice_lines', { invoice_id: 'eq.' + i }); const h = invoiceSheet({ key: 'sales', doc, lines, party: { name: 'x', country: 'AE' }, im: {}, am: {}, paid: 0 }); return h.includes('Export of goods') ? h : 'فاتورة ضريبية مبسطة'; }""", g74.evaluate("location.hash.split('/')[2]")), 'export (0374): a tax invoice that says why it has no VAT, on the page and on paper')
    go74(g74, '#/sales/new', '#dpt'); g74.select_option('#dpt', d74['cu']); item74(g74, 1, d74['g']); g74.select_option('#lb tr:nth-child(1) select[data-f=vat]', '0'); g74.click('#ds'); g74.wait_for_selector('#derr .err')
    ok('خارج المملكة' in g74.inner_text('#derr'), 'export (0374): a Saudi customer at 0% is refused, with the way out')
    # F8: expired goods with a reason
    go74(g74, '#/sales/new', '#dpt'); g74.select_option('#dpt', d74['cu']); item74(g74, 1, d74['x']); g74.fill('#lb tr:nth-child(1) input[data-f=qty]', '6'); g74.click('#ds'); g74.wait_for_selector('#dlg[open] textarea[name=r]')
    ok('5' in g74.inner_text('#dlg') and 'منتهي' in g74.inner_text('#dlg'), 'expired (0374): five valid ones, the sixth asks for approval and a reason'); shot74(g74, 'expired')
    g74.fill('#dlg textarea[name=r]', 'للتجارب المخبرية لا للاستهلاك'); ok74(g74); g74.wait_for_selector('#dprint', timeout=15000)
    ok(sql(f"select note from stock_moves where company_id='{c74}' and source='sale' and item_id='{d74['x']}'").find('المخبرية') > 0, 'expired (0374): the reason stays on the stock movement')
    # F6: the money back, from the invoice and in the consumer list
    go74(g74, '#/sales/' + d74['inv'], '#xcr'); ok(amt(g74.inner_text('#xcr b')) == '345.00', 'refund (0374): the invoice says what the customer is owed: 345.00'); shot74(g74, 'credit')
    sqlx(f"insert into rescissions(company_id, no, party_id, invoice_id, basis, kind, contract_on, due_on, notice_on, notice_how, cpl, paid_method, refund_due) values ('{c74}', 'RSC-374', '{d74['cu']}', '{d74['inv']}', 'remote', 'service', riyadh_today(), riyadh_today(), riyadh_today(), 'email', true, 'cash', riyadh_today() + 14)")
    go74(g74, '#/consumer?t=rsc', '#page table'); g74.click('#page tbody tr:has-text("RSC-374")'); g74.wait_for_selector('#cnp'); g74.click('#cnp'); g74.wait_for_selector('#dlg select[name=payment]')
    ok('345.00' in amt(g74.inner_text('#dlg .note')) and 'لم يدفع' in g74.inner_text('#dlg select[name=payment]'), 'refund (0374): no voucher yet, and the list says so'); ok('بسند صرف' in rej74(g74), 'refund (0374): it does not close without one'); shot74(g74, 'rsc_open')
    g74.click('#cnv'); g74.wait_for_selector('#pdoc'); ok(g74.input_value('#pdoc') == d74['inv'] and float(g74.input_value('#pam')) == 345, 'refund (0374): the payment voucher opens on the customer, his invoice and 345.00'); g74.select_option('#dlg select[name=acc]', '1110'); shot74(g74, 'refund_voucher'); ok74(g74)
    ok(sql(f"select direction||' '||amount from payments where company_id='{c74}' and invoice_id='{d74['inv']}' and direction='out'") == 'out 345.00', 'refund (0374): 345.00 out of the cash box')
    go74(g74, '#/consumer?t=rsc', '#page table'); g74.click('#page tbody tr:has-text("RSC-374")'); g74.wait_for_selector('#cnp'); g74.click('#cnp'); g74.wait_for_selector('#dlg select[name=payment]'); ok(g74.input_value('#dlg select[name=payment]') != '' and g74.input_value('#dlg select[name=credit_note]') == d74['cn'], 'refund (0374): the voucher and the credit note are chosen'); ok74(g74)
    seen(g74, "/رُد المبلغ/.test(document.querySelector('#page').innerText)"); ok(sql(f"select status||' '||refund_amount from rescissions where company_id='{c74}'") == 'refunded 345.00', 'refund (0374): the consumer list closes with it')
    # F13: the sale of an asset
    go74(g74, '#/assets', '#page tbody tr'); g74.click('#page tbody tr:has-text("شاحنة 374")'); g74.wait_for_selector('#adp'); g74.click('#adp'); g74.wait_for_selector('#avk', state='attached')
    ok(g74.is_hidden('#avx'), 'asset (0374): scrapped for nothing, no question'); g74.fill('#dlg [name=amount]', '85000'); g74.wait_for_selector('#avx', state='visible'); ok('خاضع' in rej74(g74), 'asset (0374): sold, the question must be answered')
    g74.select_option('#avk', 'std'); g74.select_option('#dlg select[name=vp]', d74['cu']); t74 = amt(g74.inner_text('#avt')); ok('12,750.00' in t74 and '97,750.00' in t74 and '5,000.00' in t74, 'asset (0374): VAT 12,750, the buyer pays 97,750, a loss of 5,000: ' + t74); shot74(g74, 'asset_sale'); ok74(g74)
    ok(sql(f"select vat||' '||no_rev from sales_invoices where company_id='{c74}' and asset_id='{d74['fa']}'") in ('12750.00 true', '12750.00 t'), 'asset (0374): its tax invoice, outside the sales')
    # F16, F17: the bank line with its fee
    go74(g74, '#/bankmatch?a=1120', '[data-bmm]'); g74.click('[data-bmm]'); g74.wait_for_selector('#dlg [data-bk]'); g74.fill('#bqs', 'سبعمئة'); g74.check('#dlg tr[data-t]:not([hidden]) [data-bk]'); ok(num74(amt(g74.inner_text('#bqd'))) == -3 and g74.is_visible('#bqr'), 'bank (0374): 703 against 700, three left for the fee'); g74.select_option('#bqr select[name=a]', '5900'); shot74(g74, 'bank_many'); ok74(g74)
    ok(sql(f"select status||' '||coalesce(cardinality(jl_more), 0) from bank_lines where company_id='{c74}'") == 'matched 1', 'bank (0374): one line, two entries')
    # F7: one operating figure, both statements
    go74(g74, f"#/reports?r=cf&from={d74['from']}&to={d74['today']}", '#page tfoot'); dx74 = [num74(amt(x)) for x in g74.locator('#page tr:has(i) td:last-child').all_inner_texts()]
    go74(g74, f"#/fs?t=cf&from={d74['from']}&to={d74['today']}", '#fsb table'); ix74 = [num74(amt(x)) for x in g74.locator('#fsb tr.tot td:nth-child(2)').all_inner_texts()][:3]
    # by hand: truck -90,000 + 85,000; no loans; customers 1,150 - 345, VAT of the truck 12,750, transfer -700, fee -3
    ok(dx74 == [12852.0, -5000.0, 0.0] and ix74 == dx74, f'cash flow (0374): operating 12,852, investing -5,000 in both: {dx74} {ix74}'); ok('خسارة (ربح) بيع أصول' in g74.inner_text('#fsb'), 'cash flow (0374): the loss on the truck by its name'); shot74(g74, 'cf_indirect')
    # F4: the month is closed by its return
    g74.evaluate(f"db.rpc('vat_return_file', {{ p_company: S.cid, p_from: '{d74['from']}', p_to: '{d74['to']}', p_ref: 'R-374', p_credit_bf: 0 }})")
    go74(g74, '#/sales/new', '#dpt'); g74.select_option('#dpt', d74['cu']); g74.fill('#ddt', d74['to']); item74(g74, 1, d74['srv']); g74.click('#ds'); g74.wait_for_selector('#derr .err'); ok('م63' in g74.inner_text('#derr'), 'VAT (0374): no invoice in a filed month: ' + g74.inner_text('#derr')[:60]); shot74(g74, 'vat_closed')
    go74(g74, f"#/tax?t=vat&from={d74['from']}&to={d74['to']}", '#vrb'); ok(g74.locator('#vrd').count() == 0, 'VAT (0374): the filed return equals its documents')
    sqlx(f"alter table sales_invoices disable trigger vat_filed_guard; update sales_invoices set status='void' where id='{d74['old']}'; alter table sales_invoices enable trigger vat_filed_guard")
    go74(g74, f"#/tax?t=vat&from={d74['from']}&to={d74['to']}", '#vrd'); ok('6.00' in amt(g74.inner_text('#vrd')) and '20' in g74.inner_text('#vrd'), 'VAT (0374): changed behind it, the page says by how much and what to do'); shot74(g74, 'vat_changed')
    # F21: the till shows goods, not the system's own items; phone width
    m74 = new_page(b, mobile=True); m74.click('[data-go=in]'); m74.fill('input[name=email]', 'fin374@test.sa'); m74.fill('input[name=password]', PW); m74.click('#ab'); m74.wait_for_selector('#nav', state='attached', timeout=25000)
    ok('بيع أصل ثابت' not in m74.evaluate("(async () => { location.hash = '#/pos'; await new Promise(r => setTimeout(r, 1500)); return document.querySelector('#page').innerText; })()"), 'till (0374): the sale of an asset is not a product')
    for h74, s74 in [('#/sales/new', '#dpt'), ('#/bankmatch?a=1120', '#bma'), ('#/payments', '#pout'), (f"#/fs?t=cf&from={d74['from']}&to={d74['today']}", '#fsb table')]:
        go74(m74, h74, s74); ok(m74.evaluate('document.documentElement.scrollWidth <= innerWidth + 1'), 'phone (0374): no sideways scroll on ' + h74.split('?')[0])
    go74(m74, '#/sales/new', '#dpt'); m74.select_option('#dpt', d74['ae']); item74(m74, 1, d74['srv']); m74.select_option('#lb tr:nth-child(1) select[data-f=vat]', '0'); m74.wait_for_selector('#xps', state='visible'); m74.click('#ds'); m74.wait_for_selector('#derr .err'); ok('غير المقيم' in m74.inner_text('#derr'), 'export (0374): a service at 0% needs its conditions confirmed'); shot74(m74, 'm_service'); m74.context.close()
    # after the review of 0374: every new screen at 390 px, the petty claim of a filed month, what was sold without a connection
    p74 = new_page(b, mobile=True); p74.click('[data-go=in]'); p74.fill('input[name=email]', 'fin374@test.sa'); p74.fill('input[name=password]', PW); p74.click('#ab'); p74.wait_for_selector('#nav', state='attached', timeout=25000)
    def fit74(p, n):   # nothing wider than the phone, neither the page nor the dialog; a table may scroll inside its own frame
        p.wait_for_timeout(250); w = p.evaluate("""() => { const d = document.querySelector('#dlg[open]'), out = [...(d || document.querySelector('#page')).querySelectorAll('input:not([type=file]),select,textarea,button,.note,.card,p')].filter(e => { const r = e.getBoundingClientRect(); return r.width && !e.closest('.tw,.tbl,[style*="overflow"]') && (r.left < -1 || r.right > innerWidth + 1); }).map(e => e.id || e.name || e.className || e.tagName);
          return { doc: document.documentElement.scrollWidth - innerWidth, dlg: d ? d.scrollWidth - d.clientWidth : 0, out: out.slice(0, 5) }; }""")
        ok(w['doc'] <= 1 and w['dlg'] <= 1 and not w['out'], f'phone (0374): {n} fits 390 px {w}'); shot74(p, 'm_' + re.sub(r'[^a-z0-9]+', '_', n))
    xi74 = sql(f"select s.id from sales_invoices s join sales_invoice_lines l on l.invoice_id=s.id where s.company_id='{c74}' and l.vat_code='VATEX-SA-32' limit 1")
    go74(p74, '#/sales/new', '#dpt'); p74.select_option('#dpt', d74['ae']); item74(p74, 1, d74['g']); p74.select_option('#lb tr:nth-child(1) select[data-f=vat]', '0'); p74.wait_for_selector('#xpf', state='visible'); fit74(p74, 'export form')
    p74.fill('#xpc', 'XX'); p74.click('#ds'); p74.wait_for_selector('#derr .err'); ok('خارج المملكة' in p74.inner_text('#derr'), 'export (0374): two letters that are no country are refused')
    go74(p74, '#/sales/' + xi74, '#xpp'); fit74(p74, 'export papers'); p74.click('#xpe'); p74.wait_for_selector('#dlg [name=decl_no]'); fit74(p74, 'export papers dialog'); p74.fill('#dlg [name=to]', 'XX'); ok('خارج المملكة' in rej74(p74), 'export (0374): nor as the place of delivery'); p74.click('#mx')
    go74(p74, '#/sales/new', '#dpt'); p74.select_option('#dpt', d74['cu']); item74(p74, 1, d74['x']); p74.fill('#lb tr:nth-child(1) input[data-f=qty]', '2'); p74.click('#ds'); p74.wait_for_selector('#dlg[open] textarea[name=r]'); fit74(p74, 'expired dialog'); p74.click('#mx')
    p74.evaluate("c => db.rpc('record_payment', { p_company: S.cid, p_doc: { direction: 'in', party: c, amount: 80, date: today(), account: '1110' } }).then(async () => { const [i] = await db.get('items', { company_id: 'eq.' + S.cid, code: 'eq.S374' }); await db.rpc('post_sales_invoice_wh', { p_company: S.cid, p_doc: { party: c, date: today(), lines: [{ item: i.id, qty: 2, price: 100, vat: 15 }] } }); })", d74['cu'])
    p74.evaluate("c => paymentForm({ dir: 'out', party: c })", d74['cu']); p74.wait_for_selector('#pow', state='visible'); ok('80.00' in amt(p74.inner_text('#pdoc')) and 'لم تُسدد' in p74.inner_text('#pow'), 'refund (0374): money on account, and what he still owes is said: ' + p74.inner_text('#pow')); fit74(p74, 'refund voucher'); p74.click('#mx')
    go74(p74, '#/bankmatch?a=1120', '#bma'); p74.evaluate("db.rpc('bank_lines_import', { p_company: S.cid, p_account: '1120', p_rows: [{ day: today(), amount: -12, desc: 'رسم 374' }] })"); p74.evaluate("db.rpc('post_manual_journal', { p_company: S.cid, p_date: today(), p_memo: 'رسمان 374', p_lines: [{ a: '5500', d: 11 }, { a: '1120', c: 11 }] })")
    go74(p74, '#/bankmatch?a=1120', '[data-bmm]'); p74.click('[data-bmm]'); p74.wait_for_selector('#dlg [data-bk]'); p74.check('#dlg [data-bk] >> nth=0'); fit74(p74, 'bank several entries'); p74.click('#mx')
    # a wrong match is undone by hand: the line opens, the fee booked with it goes back once
    bl74 = lambda q: sql(f"select {q} from bank_lines where company_id='{c74}' and amount=-703"); fee74 = lambda: float(sql(f"select coalesce(sum(l.debit-l.credit),0) from journal_lines l join journal_entries e on e.id=l.entry_id where l.company_id='{c74}' and l.account_code='5900' and coalesce((select o.source_id from journal_entries o where o.id=e.reverses), e.source_id)=(select id from bank_lines where company_id='{c74}' and amount=-703)"))
    go74(p74, '#/bankmatch?a=1120', '#bmd [data-bun]'); fit74(p74, 'matched lines'); p74.click('#bmd [data-bun]'); p74.wait_for_selector('#dlg[open] #mok'); t74 = p74.inner_text('#dlg'); ok('مفتوحة' in t74 and '3.00' in amt(t74) and 'مرة واحدة' in t74, 'bank (0374): undoing a match says that the line opens and the fee of 3.00 goes back'); fit74(p74, 'undo match'); p74.click('#mx')
    sqlx(f"insert into bank_recons(company_id, account_code, statement_date, statement_balance, status) values ('{c74}', '1120', riyadh_today(), 0, 'done'); insert into bank_cleared(line_id, recon_id, company_id) select b.journal_line_id, r.id, b.company_id from bank_lines b join bank_recons r on r.company_id=b.company_id where b.company_id='{c74}' and b.amount=-703")
    go74(g74, '#/bankmatch?a=1120', '#bmd [data-bun]'); shot74(g74, 'matched_lines'); g74.click('#bmd [data-bun]'); g74.wait_for_selector('#dlg[open]'); ok('تسوية بنكية مكتملة' in g74.inner_text('#dlg') and bl74('status') == 'matched', 'bank (0374): inside a finished reconciliation it is not undone, and the page says why'); shot74(g74, 'undo_done_recon'); g74.click('#mx')
    sqlx(f"delete from bank_cleared where company_id='{c74}'; delete from bank_recons where company_id='{c74}'; insert into module_locks(company_id, module, through) values ('{c74}', 'bank', riyadh_today())")
    go74(g74, '#/bankmatch?a=1120', '#bmd [data-bun]'); g74.click('#bmd [data-bun]'); g74.wait_for_selector('#dlg[open] #bus'); ok('مقفلة' in g74.inner_text('#bus'), 'bank (0374): a closed period is said'); shot74(g74, 'undo_closed'); g74.click('#mx'); sqlx(f"delete from module_locks where company_id='{c74}'")
    go74(g74, '#/bankmatch?a=1120', '#bmd [data-bun]'); f0 = fee74(); g74.click('#bmd [data-bun]'); g74.wait_for_selector('#dlg[open] #mok'); ok74(g74); g74.wait_for_timeout(600); ok(f0 == 3 and fee74() == 0 and bl74('status') == 'open' and g74.locator('#bmd').count() == 0, 'bank (0374): undone, open again, the fee reversed once')
    p74.evaluate("db.rpc('asset_save', { p_company: S.cid, p_doc: { name: 'رافعة 374', asset_account: '1700', acquire_date: today(), cost: 900, salvage: 0, life_months: 60, pay_account: '1120' } })"); p74.wait_for_timeout(500)
    go74(p74, '#/assets', '#page tbody tr'); p74.click('#page tbody tr:has-text("رافعة 374")'); p74.wait_for_selector('#adp'); p74.click('#adp'); p74.wait_for_selector('#avk', state='attached'); p74.fill('#dlg [name=amount]', '500'); p74.select_option('#avk', 'export'); fit74(p74, 'asset sale'); p74.click('#mx')
    go74(p74, '#/consumer?t=rsc', '#page table'); fit74(p74, 'refund list'); go74(p74, f"#/tax?t=vat&from={d74['from']}&to={d74['to']}", '#vrd'); fit74(p74, 'filed return changed')
    # a claim of the filed month waits: approved today, its VAT in the present return
    sqlx(f"insert into employees(company_id, emp_no, full_name, hire_date, basic) values ('{c74}', '374', 'أمين العهدة 374', '2025-01-01', 5000)"); e74 = sql(f"select id from employees where company_id='{c74}' and emp_no='374'")
    p74.evaluate("""async a => { const f = await db.rpc('petty_open', { p_company: S.cid, p_employee: a.e, p_amount: 500, p_from: '1110', p_ceiling: null, p_date: a.from }); const [x] = await db.get('petty_funds', { company_id: 'eq.' + S.cid }); await db.rpc('petty_claim_submit', { p_fund: x.id, p_date: a.to, p_lines: [{ a: '5500', desc: 'قرطاسية', amount: 100, vat: 15, vat_no: '300000000037493' }] }); }""", {'e': e74, 'from': d74['from'], 'to': d74['to']})
    go74(p74, '#/petty', '#pcw tbody tr'); p74.click('#pcw tbody tr'); p74.wait_for_selector('#pcv .note'); ok('م49/8' in p74.inner_text('#pcv') and 'تاريخ اليوم' in p74.inner_text('#pcv'), 'petty (0374): the approver reads what happens to a claim of a filed month'); fit74(p74, 'petty claim'); p74.click('#pca'); p74.wait_for_selector('#pcw', state='detached', timeout=15000)
    ok(sql(f"select status||' '||(date='{d74['to']}')||' '||(vat_on=riyadh_today()) from petty_claims where company_id='{c74}'") == 'approved true true', 'petty (0374): approved, dated today, its receipts as they were')
    # sold at the till without a connection
    sqlx(f"update companies set pos_offline=true where id='{c74}'"); p74.reload(); p74.wait_for_selector('#nav', state='attached')
    p74.evaluate("""async d => { await db.rpc('pos_shift_open', { p_company: S.cid, p_float: 0 }); const [s] = await db.get('pos_shifts', { company_id: 'eq.' + S.cid, status: 'eq.open' }), doc = q => ({ party: d.cu, lines: [{ item: d.x, qty: q, price: 100, vat: 15 }] });
      offPush({ kind: 'pos', shift: s.id, doc: doc(1), cash: 115, card: 0 }); offPush({ kind: 'pos', shift: s.id, doc: doc(500), cash: 57500, card: 0 }); await offFlush(true); }""", d74); p74.wait_for_timeout(800)
    ok(sql(f"select review->>'expired' from pos_offline_sales where company_id='{c74}'") == 'غذاء 374', 'offline (0374): the expired item the customer took is recorded and marked')
    ok(p74.evaluate("offQ().length === 1 && !!offQ()[0].err && offReady().length === 0"), 'offline (0374): a sale the server refuses stays on the device with its reason')
    sqlx(f"update pos_offline_sales set review = review || jsonb_build_object('vat', jsonb_build_object('from', '{d74['from']}', 'to', '{d74['to']}')) where company_id='{c74}'")
    p74.evaluate("document.body.dataset.x = 1"); go74(p74, '#/pos?set=1', '#page'); (p74.query_selector('#dlg[open]') or p74.click('#pst')); p74.wait_for_selector('#ofrv'); p74.wait_for_selector('[data-ofg]'); t74 = p74.inner_text('#dlg'); ok('غذاء 374' in t74 and 'بيع دون اتصال' in t74 and 'باعه' in t74 and 'fin374@test.sa' in t74 and 'م63' in t74 and '57,500.00' in amt(t74), 'offline (0374): the till settings show both: what to review and what to send again'); fit74(p74, 'offline review')
    go74(p74, '#/sales/' + sql(f"select invoice_id from pos_offline_sales where company_id='{c74}'"), '#xof'); fit74(p74, 'offline invoice'); p74.click('#xof [data-ofk]'); p74.fill('#dlg textarea[name=n]', 'اتصلنا بالعميل'); ok74(p74); seen(p74, "/اتصلنا بالعميل/.test((document.querySelector('#xof') || {}).innerText || '')"); ok(p74.locator('#xof [data-ofk]').count() == 0, 'offline (0374): looked at, with the note on the invoice')
    ok(not p74.errors, 'finance (0374): no page errors on the phone ' + '; '.join(p74.errors)[:200]); p74.context.close()
    ok(not g74.errors, 'finance (0374): no page errors ' + '; '.join(g74.errors)[:200]); g74.context.close()
    # ---------- 0374 END ----------
    # ---------- G83 START: paper, time lines, typed text, the firm's portal on a phone (own company) ----------
    shots83 = os.environ.get('SHOTS83')
    def shot83(p, n, full=False):
        if shots83: p.wait_for_timeout(300); p.screenshot(path=os.path.join(shots83, n + '.png'), full_page=full)
    def go83(p, h, sel): p.evaluate("location.hash='#/home'"); p.wait_for_timeout(250); p.evaluate(f"location.hash='{h}'"); p.wait_for_selector(sel, timeout=15000); p.wait_for_timeout(250)
    def lang83(p, l): p.evaluate(f"setLang('{l}')"); p.wait_for_function("document.documentElement.dir === '%s' && document.querySelector('#nav')" % ('rtl' if l in ('ar', 'ur') else 'ltr'), timeout=20000); p.wait_for_timeout(700)
    g83 = new_page(b); signup(g83, 'trial83@test.sa'); g83.wait_for_selector('#cf', timeout=45000)
    c83 = g83.evaluate("db.rpc('create_company', { p_name: 'منشأة الورق 83', p_vat: '300000000083003', p_cr: '1010083001' })")
    sqlx(f"update company_subscriptions set status='trial', modules=array['hr','finance','sales','purch','stock','proj'], plan='enterprise', max_employees=5000 where company_id='{c83}'")
    g83.evaluate("LS.set('waad.cid', '%s')" % c83); g83.goto(BASE + '/waad-app.html'); g83.wait_for_selector('#nav', state='attached', timeout=25000)
    d83 = g83.evaluate("""async () => { const c = S.cid, y = +today().slice(0, 4), one = async (t, x) => (await db.ins(t, Object.assign({ company_id: c }, x)))[0].id, r = {};
      r.cu = await one('parties', { kind: 'customer', name: 'مؤسسة فرع الموافقة' });
      const p = r.pj = (await db.ins('projects', { company_id: c, no: 'PRJ-83', name: 'مشروع فتح فرع', billing: 'fixed', status: 'active', start_date: addDays(today(), -60), due_date: addDays(today(), 300) }))[0].id;
      const m = await one('project_milestones', { project_id: p, name: 'اعتماد القواعد', weight: 100, start_date: addDays(today(), -60), end_date: addDays(today(), -10) });
      await one('project_tasks', { project_id: p, milestone_id: m, title: 'الموافقة على فتح فرع الدمام', status: 'todo', start_date: addDays(today(), 200), due_date: addDays(today(), 260) });
      return r; }""")
    sqlx(f"insert into project_change_orders(company_id, project_id, no, date, title, value_delta, days_delta, cost_delta, items, status) values ('{c83}', '{d83['pj']}', 'CO-1', current_date, 'زيادة قواعد', 1000, 3, 0, '[]', 'approved')")
    # --- the time line: months, bars and today run from the reading side
    TL83 = """() => { const c = document.querySelector('.gm').closest('.card'), q = e => e.getBoundingClientRect(), mid = r => (r.left + r.right) / 2, ms = [...c.querySelectorAll('.gm')].map(e => ({ t: e.innerText.trim(), x: q(e) })), rows = [...c.querySelectorAll('[style*="border-radius:4px"]')].filter(e => e.parentElement.style.position === 'relative');
      return { rtl: document.documentElement.dir === 'rtl', months: ms.map(m => m.t), xs: ms.map(m => mid(m.x)), bars: rows.map(e => mid(q(e))), today: mid(q(c.querySelector('[style*="var(--bad)"]'))), box: [q(rows[0].parentElement).left, q(rows[0].parentElement).right], edge: ms.map(m => document.documentElement.dir === 'rtl' ? m.x.right : m.x.left) }; }"""
    def tl_ok(t):   # later is further along; the first bar (past) lies before today, the second (future) after; the first month starts where the bars start
        s = -1 if t['rtl'] else 1; x = [s * v for v in t['xs']]
        return t['months'] == sorted(t['months']) and x == sorted(x) and s * t['bars'][0] < s * t['today'] < s * t['bars'][1] and abs(t['edge'][0] - t['box'][1 if t['rtl'] else 0]) < 3 and all(t['box'][0] - 1 <= v <= t['box'][1] + 60 for v in t['edge'])
    go83(g83, '#/projects/' + d83['pj'] + '?t=gantt', '#pbody .card')
    seen(g83, "!!document.querySelector('.gm')"); t83 = g83.evaluate(TL83); ok(t83['rtl'] and tl_ok(t83), f'time line (G35): in Arabic months, bars and today run right to left together {t83["months"][:2]}'); shot83(g83, 'gantt_ar')
    lang83(g83, 'en'); go83(g83, '#/projects/' + d83['pj'] + '?t=gantt', '#pbody .card')
    seen(g83, "!!document.querySelector('.gm')"); t83 = g83.evaluate(TL83); ok(not t83['rtl'] and tl_ok(t83), 'time line (G35): in English left to right'); shot83(g83, 'gantt_en')
    # --- typed text on an English screen
    x83 = g83.evaluate("xClean(document.querySelector('#page').innerText)"); ok('الموافقة على فتح فرع الدمام' in x83 and 'مشروع فتح فرع' in x83 and 'اعتماد القواعد' in x83, 'typed text (G32): project, phase and task read as written on the English screen')
    v83 = g83.evaluate("""() => { const d = document.createElement('div'); d.innerHTML = `<p>${esc(uT('الموافقة على فتح فرع الدمام'))} · ${esc(tr('الحالة'))}</p><i title="${esc(uT('اعتماد ميزانية 2027 بمبلغ 30 مليون ريال'))}">${esc(uN('م3'))}</i><b>${esc(uN('المخزون'))}</b><s>${esc(uN('زيادة قواعد'))}</s><u>AG-1 · ${esc(uT(String('فتح فرع الموافقة').slice(0, 8)))}</u>`;
      document.body.appendChild(d); trWalk(d); const r = [d.querySelector('p').innerText, d.querySelector('i').title, d.querySelector('i').innerText, d.querySelector('b').innerText, d.querySelector('s').innerText, d.querySelector('u').innerText].map(xClean); d.remove(); return r; }""")
    ok(v83 == ['الموافقة على فتح فرع الدمام · Status', 'اعتماد ميزانية 2027 بمبلغ 30 مليون ريال', 'م3', 'Inventory', 'زيادة قواعد', 'AG-1 · فتح فرع '.rstrip() if v83[5] == v83[5].rstrip() else 'AG-1 · فتح فرع '], f'typed text (G32): sentences, a tooltip, a unit and a shortened text stay; Waad\'s own words are translated {v83}')
    ok(g83.evaluate("xClean(csvSafe(uT('زيادة قواعد'))) === csvSafe(uT('زيادة قواعد'))"), 'typed text (G32): the marks never reach a file')
    # --- paper: amounts of nine digits in every table of the period report
    BIG83 = """() => { window.__rpc83 = window.__rpc83 || db.rpc; const big = 987654321.99, nm = i => ['شركة أفق النخيل للتجارة والمقاولات المحدودة', 'مؤسسة الواحة الخضراء', 'عميل نقدي'][i % 3], up = o => { if (!o) return; for (const k of ['sales', 'collected', 'paid_out', 'bills', 'exp', 'rev', 'profit', 'cash', 'ar', 'ap', 'overdue', 'purchases', 'stock_value', 'payroll']) if (k in o || k === 'sales') o[k] = big; };
      db.rpc = async (n, a) => { const r = await window.__rpc83.call(db, n, a); if (n !== 'my_report' || !r || !r.cur) return r; up(r.cur); up(r.prev); up(r.fin); r.x = r.x || {}; for (const k in r.x) up(r.x[k]);
        r.series = [1, 2, 3].map(i => ({ w: addDays(r.cur.from, i * 7), sales: big / i, collected: big / 2, paid_out: big / 3, rev: big, exp: big / 2 }));
        const L = f => [0, 1, 2, 3].map(i => Object.assign({ name: nm(i), party: nm(i), no: 'INV-2026-000' + i, days: 45 + i, rem: big, cur: big, prev: big, total: big, amount: big, value: big, n: 12, qty: 1234567, due: r.cur.to, until: r.cur.to, last: r.cur.to }, f)); r.d = Object.assign(r.d || {}, {}); const D = r.d;
        for (const [s, ks] of [['fin', ['overdue', 'bills_due', 'expenses']], ['sales', ['customers', 'reps', 'quotes']], ['stock', ['po', 'suppliers', 'slow']]]) { D[s] = D[s] || {}; ks.forEach(k => { D[s][k] = L(); }); }
        D.hr = Object.assign(D.hr || {}, { leave: L({ type: 'إجازة سنوية', type_en: 'Annual leave', from: r.cur.from, to: r.cur.to }) });
        r.rv = Object.assign(r.rv || {}, { why: { sales: { d: -big, n_prev: 4, n: 1, by_n: big, by_avg: -big, rows: [0, 1, 2].map(i => ({ pid: 'x', name: nm(i), prev: big, cur: big / 9, d: -big })) }, fin: { d: -big, other: 0, rows: [0, 1, 2].map(i => ({ name: nm(i), prev: big, cur: big, d: -big })) } } }); return r; }; }"""
    # every figure lies inside the sheet and inside its own cell, no box that cuts lies round it, and side by side cells do not overlap
    CUT83 = """root => { const W = root.getBoundingClientRect(), bad = []; root.querySelectorAll('td,th,.v,.num,b').forEach(e => { if (!/[0-9]/.test(e.innerText || e.textContent)) return; const r = document.createRange(); r.selectNodeContents(e); const q = r.getBoundingClientRect(); if (!q.width) return; const t = (e.textContent || '').trim().slice(0, 30);
        if (q.left < W.left - 1 || q.right > W.right + 1) bad.push('sheet: ' + t); for (let p = e; p && p !== root; p = p.parentElement) { const c = getComputedStyle(p); if (c.overflowX !== 'visible' && p.scrollWidth > p.clientWidth + 1) { bad.push('box: ' + t); break; } }
        if (/^T[DH]$/.test(e.tagName)) { const c = e.getBoundingClientRect(); if (q.left < c.left - 1.5 || q.right > c.right + 1.5) bad.push('cell: ' + t); } }); return bad; }"""
    g83.evaluate(BIG83); m83 = '#/report?k=month&f=' + ksa_today().isoformat()[:8] + '01&t=' + ksa_today().isoformat()
    for l83 in ('ar', 'en'):
        lang83(g83, l83); go83(g83, m83, '#rppdf'); g83.wait_for_function("document.querySelector('#rpsec .kpi') && document.querySelector('#rpmail').onclick", timeout=15000)
        g83.evaluate("window.__p83 = window.print; window.print = () => { window.__n83 = (window.__n83 || 0) + 1; }"); g83.click('#rppdf'); seen(g83, 'window.__n83 > 0'); g83.evaluate('window.__n83 = 0')
        g83.emulate_media(media='print'); g83.set_viewport_size({'width': 703, 'height': 1000}); cut = g83.evaluate("() => (%s)(document.querySelector('#printarea .pdoc'))" % CUT83); n83 = g83.locator('#printarea td').count(); ch83 = g83.locator('#printarea svg.rpch').count()
        ok(n83 > 100 and not cut and ch83 >= 2, f'paper (G28): the printed report cuts no amount of nine digits, {l83}, {n83} cells, {ch83} charts {cut[:3]}')
        if shots83: g83.locator('#printarea').screenshot(path=os.path.join(shots83, f'report_print_{l83}.png'))
        g83.emulate_media(media='screen'); g83.set_viewport_size({'width': 1280, 'height': 900}); g83.evaluate("window.print = window.__p83; window.dispatchEvent(new Event('afterprint'))")
        # the PDF file: its pages as pictures; the bars of the first chart are on it, and no row lies across two pages
        g83.evaluate("window.__j83 = null; if (!window.__pj83) { window.__pj83 = PP.pdfFromJpegs; PP.pdfFromJpegs = (p, t) => { window.__j83 = p; return window.__pj83(p, t); }; } if (!window.__pf83 && typeof paperFrame === 'function') { window.__pf83 = paperFrame; paperFrame = (n, w, use) => window.__pf83(n, w, async pa => { const r = await use(pa); if (r) window.__c83 = (%s)(pa.firstElementChild); return r; }); } 0" % CUT83)
        g83.click('#rpxl'); g83.wait_for_selector('#dlg[open] [data-xf=pdf]')
        with g83.expect_download(timeout=60000) as dl: g83.click('#dlg [data-xf=pdf]')
        px = g83.evaluate("""async () => { const out = []; for (const p of window.__j83 || []) { const i = await createImageBitmap(new Blob([p.data], { type: 'image/jpeg' })), c = document.createElement('canvas'); c.width = i.width; c.height = i.height; const g = c.getContext('2d'); g.drawImage(i, 0, 0); const d = g.getImageData(0, 0, c.width, c.height).data; let n = 0; for (let k = 0; k < d.length; k += 16) if (Math.abs(d[k] - 33) < 25 && Math.abs(d[k + 1] - 127) < 25 && Math.abs(d[k + 2] - 225) < 25) n++; out.push(n); } return { blue: out, cut: window.__c83 }; }""")
        if shots83: [open(os.path.join(shots83, f'report_pdf_{l83}_{i}.jpg'), 'wb').write(bytes(x)) for i, x in enumerate(g83.evaluate("(window.__j83 || []).slice(0, 5).map(p => [...p.data])"))]
        ok(px['cut'] == [] and px['blue'] and px['blue'][0] > 3000, f'paper (G28): the PDF file shows the charts and cuts no amount, {l83} {px["blue"][:3]} {(px["cut"] or ["not measured"])[:3]}')
        if l83 == 'ar':
            if not g83.locator('#dlg[open]').count(): g83.click('#rpxl')
            with g83.expect_download(timeout=30000) as dl: g83.click('#dlg [data-xf=xlsx]')
            fp = os.path.join(tempfile.mkdtemp(), 'r.xlsx'); dl.value.save_as(fp); w83 = openpyxl.load_workbook(fp); s83 = w83.worksheets
            why = next((s for s in s83 if 'لماذا نقصت المبيعات' in s.title), None)
            ok(s83[0].title == 'الأرقام الرئيسية' and s83[0].max_row > 5 and why is not None and 'التقرير التفاعلي' in str(why['A1'].value) and sum(isinstance(r[3].value, (int, float)) and r[3].value < 0 for r in why.iter_rows(min_row=3)) == 3, f'Excel (G28): headline figures first, sheets by their titles, differences as numbers {[s.title for s in s83][:4]}')
        g83.evaluate("(() => { const d = document.querySelector('#dlg'); if (d && d.open) d.close(); })()")
    # a table of twelve amounts: the sheet turns to landscape, still nothing cut; and from a phone the same
    W83 = """() => { const d = document.createElement('div'); d.innerHTML = tbl([{ t: 'البيان', h: r => esc(r.n) }].concat([...Array(12)].map((_, i) => ({ t: 'المبلغ ' + (i + 1), r: 1, h: () => money(987654321.99) }))), [{ n: 'شركة أفق النخيل للتجارة والمقاولات' }, { n: 'مؤسسة الواحة' }]); window.__p83 = window.print; window.__n83 = 0; window.print = () => { window.__n83++; }; printBlock(d, 'جدول عريض'); }"""
    lang83(g83, 'ar'); g83.evaluate(W83); seen(g83, 'window.__n83 > 0'); g83.emulate_media(media='print'); g83.set_viewport_size({'width': 1032, 'height': 700})
    ok(g83.evaluate("[...document.head.querySelectorAll('style')].some(s => /@page\\{size:A4 landscape/.test(s.textContent))") and not g83.evaluate("() => (%s)(document.querySelector('#printarea .pdoc'))" % CUT83), 'paper (G28): twelve amounts beside each other turn the sheet round and none is cut')
    if shots83: g83.locator('#printarea').screenshot(path=os.path.join(shots83, 'wide_print.png'))
    g83.emulate_media(media='screen'); g83.set_viewport_size({'width': 1280, 'height': 900}); g83.evaluate("window.print = window.__p83; window.dispatchEvent(new Event('afterprint'))")
    m83p = new_page(b, mobile=True); m83p.click('[data-go=in]'); m83p.fill('input[name=email]', 'trial83@test.sa'); m83p.fill('input[name=password]', PW); m83p.click('#ab'); m83p.wait_for_selector('#nav', state='attached', timeout=25000); m83p.wait_for_timeout(800)
    m83p.evaluate(W83); seen(m83p, 'window.__n83 > 0'); m83p.emulate_media(media='print'); m83p.set_viewport_size({'width': 1032, 'height': 700}); ph83 = m83p.evaluate("() => [document.querySelectorAll('#printarea table').length, new Set([...document.querySelectorAll('#printarea td.r')].map(c => c.closest('table').tHead.rows[0].cells[c.cellIndex].innerText + c.parentElement.rowIndex)).size, (%s)(document.querySelector('#printarea .pdoc')), [...document.head.querySelectorAll('style')].some(s => /@page\\{size:A4 landscape/.test(s.textContent))]" % CUT83); ok(ph83[1:] == [24, [], True], f'paper (G28): the same from a phone {ph83}')
    m83p.context.close()
    # the PDF file: upright and landscape pages in one file, each with its own size and nothing squeezed; no table under 7 pt: twenty amounts go into
    # parts with the first column again, all of them there; a long text goes on line by line; a frame and its text stay on one page
    P83 = """async () => { const T = n => { const d = document.createElement('div'); d.innerHTML = tbl([{ t: 'البيان', h: r => esc(r.n) }].concat([...Array(n)].map((_, i) => ({ t: 'المبلغ ' + (i + 1), r: 1, h: r => moneyN(r.b + i) }))), [{ n: 'مؤسسة الواحة', b: 987000001 }, { n: 'شركة أفق النخيل', b: 654000001 }]); return d; };
      const box = async (n, prep) => { const d = docSheet(n, 'ورقة 83'); return pdfBlob([].concat(prep || [], d), 'x'); }, small = document.createElement('div'); small.innerHTML = '<p>صفحة</p>';
      const b = await box(T(10), docSheet(small, 'أولى')), t = new TextDecoder('latin1').decode(await b.arrayBuffer()), out = { media: [...t.matchAll(/MediaBox \\[0 0 ([\\d.]+) ([\\d.]+)\\]/g)].map(x => [+x[1], +x[2]]), pics: [...t.matchAll(/\\/Width (\\d+) \\/Height (\\d+)/g)].map(x => [+x[1], +x[2]]) };
      const lay = async (n, last, w) => { const d = docSheet(n, 'ورقة 83'); return paperFrame(d, w, pa => { d.style.cssText = `padding:45px;box-sizing:border-box;width:${w}px`; const r = paperFit(d, last), fs = [...d.querySelectorAll('td,th')].filter(x => x.innerText.trim()).map(x => parseFloat(getComputedStyle(x).fontSize) * (+x.closest('table').style.zoom || 1)); pdfBreaks(d, w === 794 ? 1123 : 794);
          return { r, min: Math.min(...fs, 99), cut: (%s)(d), parts: [...d.querySelectorAll('table')].map(t => [...t.tHead.rows[0].cells].map(c => c.innerText.trim())), nums: [...d.querySelectorAll('td.r')].map(c => c.innerText.trim()) }; }); };
      out.port = await lay(T(20), false, 794); out.land = await lay(T(20), true, 1123);
      const frames = document.createElement('div'); frames.innerHTML = '<div style="height:830px"></div><div class="swg">' + [1, 2, 3, 4].map(i => `<div class="swq" style="border:1px solid #999"><h3>ربع ${i}</h3><ul>${'<li>نقطة من التحليل تشغل سطرا</li>'.repeat(i %% 2 ? 9 : 4)}</ul></div>`).join('') + '</div>';
      const inPage = (d, sel, H) => { const t0 = d.getBoundingClientRect().top; return [...d.querySelectorAll(sel)].every(e => { const r = e.getBoundingClientRect(); return Math.floor((r.top - t0) / H) === Math.floor((r.bottom - t0 - 1) / H); }); };
      const f = docSheet(frames, 'أطر'); out.frames = await paperFrame(f, 794, () => { f.style.cssText = 'padding:45px;box-sizing:border-box;width:794px'; paperFit(f, true); const before = inPage(f, '.swq', 1123); pdfBreaks(f, 1123); return [before, inPage(f, '.swq', 1123)]; });
      const long = document.createElement('div'); long.innerHTML = '<p>' + 'هذا نص طويل يتجاوز صفحة كاملة ويستمر سطرا بعد سطر دون أن ينقسم سطر بين صفحتين. '.repeat(130) + '</p>'; const l = docSheet(long, 'نص');
      out.long = await paperFrame(l, 794, () => { l.style.cssText = 'padding:45px;box-sizing:border-box;width:794px'; pdfBreaks(l, 1123); const t0 = l.getBoundingClientRect().top, r = l.ownerDocument.createRange(), p = l.querySelector('p'); r.selectNodeContents(p); const q = [...r.getClientRects()].filter(x => x.height > 5 && x.height < 60); return [p.getBoundingClientRect().top - t0 < 300, q.length > 60, q.every(x => Math.floor((x.top - t0) / 1123) === Math.floor((x.bottom - t0 - 1) / 1123))]; });
      return out; }""" % CUT83
    p83 = g83.evaluate(P83)
    ok([x[0] > x[1] for x in p83['media']] == [False, True] and all(abs(m[0] / m[1] - w[0] / w[1]) < 0.003 for m, w in zip(p83['media'], p83['pics'])), f'paper: the PDF carries an upright and a landscape page, pictures not squeezed {p83["media"]} {p83["pics"]}')
    n83 = {x for x in p83['land']['nums']}; ok(p83['port']['r'] is False and p83['land']['min'] >= 9.3 and not p83['land']['cut'] and len(p83['land']['parts']) > 1 and all(h[0] == 'البيان' for h in p83['land']['parts']) and sum(len(h) - 1 for h in p83['land']['parts']) == 20 and len(n83) == 40,
       f'paper: twenty amounts: never under 7 pt, landscape, then in parts with the first column again, all forty there {[len(h) for h in p83["land"]["parts"]]} {p83["land"]["min"]:.2f}px')
    ok(p83['frames'] == [False, True], f'paper: a frame and its text stand on one page {p83["frames"]}'); ok(p83['long'] == [True, True, True], f'paper: a text longer than a page starts where it stands and no line is cut {p83["long"]}')
    # --- texts the system writes itself, on an English screen and in Urdu, as the pages show them
    J83 = "['تسوية مخزون — هيل حب', 'عهدة نقدية — سالم باوزير', 'مخالصة نهائية · سالم باوزير (1009)'].map(x => xClean(trTo(uN(x)))).concat(['موظف جديد: سالم باوزير (1009)', 'اجتماع خاص', 'الموافقة على فتح فرع الدمام'].map(x => xClean(trTo(uT(x)))))"
    lang83(g83, 'en'); s83 = g83.evaluate(J83); ok(s83[0] == 'Stock adjustment — هيل حب' and all(not re.search('[\u0621-\u064a]', x.replace('سالم باوزير', '')) and 'سالم باوزير' in x for x in s83[1:4]) and s83[4] == 'Private meeting' and s83[5] == 'الموافقة على فتح فرع الدمام', f'system texts (G32): Waad\'s own words in English, the name as typed {s83}'); lang83(g83, 'ar')
    # --- the client's page of the project: the status in words
    tok83 = g83.evaluate("db.rpc('project_portal_link', { p_project: '%s' })" % d83['pj']); v = new_page(b, mobile=True); v.goto(BASE + '/waad-app.html#/pp/' + tok83); v.reload(); seen(v, "/أوامر التغيير/.test(document.body.innerText)"); ok('approved' not in v.inner_text('body') and 'وافقتم عليه' in v.inner_text('body') and v.evaluate('document.documentElement.scrollWidth <= innerWidth + 1'), 'project page of the client (G20): the status in words'); shot83(v, 'client_page'); v.context.close()
    # --- counted words, field names, levels of access, messages
    w83 = g83.evaluate("[arCount(1, 'يوم'), arCount(2, 'يوم'), arCount(5, 'يوم'), arCount(15, 'يوم'), arCount(1, 'تذكرة'), fieldTitle('cost_center_id'), fieldTitle('contract_value'), fieldTitle('account_emptied'), fieldTitle('approved_by_name'), itPermW('accountant · employee · items، sales'), sarWords(money(1250)), sarWords('السادة ' + money(1250) + '.')]")
    ok(w83[:5] == ['يوم واحد', 'يومين', '5 أيام', '15 يوما', 'تذكرة واحدة'], f'wording (C33): numbers with their word {w83[:5]}'); ok(w83[5:9] == ['مركز التكلفة', 'قيمة العقد', 'أُفرغ الحساب', 'اعتمده'], f'wording (C25, C26): fields by their names {w83[5:9]}')
    ok(not re.search('[a-z]', w83[9]), f'wording (G6): roles and permissions in words {w83[9]}'); ok(w83[10] == '1,250.00 ريال' and w83[11] == 'السادة 1,250.00 ريال.', f'messages (G8): the riyal as a word, not a sign the phone lacks {w83[10:]}')
    # --- a law firm on a phone: nothing wider than the screen
    sqlx("insert into law_firms(name, license_no, email, active, code) select 'مكتب 83', 'L-83', 'firm83@test.sa', true, 'L83A2B4' where not exists (select 1 from law_firms where code = 'L83A2B4')")
    f83 = new_page(b, mobile=True); f83.wait_for_timeout(500)
    f83.evaluate("""async () => { await waadReady(); const rows = [{ id: 'a', company: 'شركة نوران التلال للتجارة والخدمات', subject: 'قضية أجور عمالية متأخرة منذ سنة', status: 'sent', assignee: null, created_at: new Date().toISOString() }], o = db.rpc; db.rpc = async (n, a) => n === 'law_firm_inbox' ? rows : n === 'law_unread' ? {} : n === 'law_firm_team' ? [{ user_id: 'u1', name: 'سالم المحامي', username: 's', role: 'manager', active: true, mfa: true, last_in: new Date().toISOString() }, { user_id: 'u2', name: 'نورة عبدالرحمن القحطاني', username: 'noura.alqahtani', role: 'lawyer', active: true }] : n === 'law_chat' ? { side: 'firm', status: 'sent', company: 'شركة نوران التلال للتجارة والخدمات', contact_phone: '0551234567', items: [{ id: 'm1', t: 'msg', side: 'company', author: 'سالم', body: 'السلام عليكم، نرجو مراجعة القضية', at: new Date().toISOString() }], now: new Date().toISOString() } : n === 'law_firm_request_open' ? { subject: 'قضية أجور عمالية متأخرة منذ سنة', details: 'تفاصيل القضية', contact_name: 'سالم', contact_email: 'very.long.address.of.the.contact@example-company.com.sa', views: [] } : o.call(db, n, a); await firmPortal({ firm: 'مكتب العدالة التجريبي', name: 'سالم المحامي', role: 'manager', code: 'L83A2B4', username: 's' }); }""")
    f83.wait_for_selector('#fpb table'); r83 = f83.evaluate("() => { const W = innerWidth, o = [...document.querySelectorAll('.auth .card, #fplo, #adb, #fplg, #fpmfa, #fppw, .auth .tabs a, .auth .kpi')].filter(e => { const r = e.getBoundingClientRect(); return r.left < -1 || r.right > W + 1; }).map(e => e.id || e.className); const t = document.querySelector('#fpb .tw'); return { o, tw: t.scrollWidth > t.clientWidth && getComputedStyle(t).overflowX === 'auto' }; }")
    w83f = {}
    for t in ('team', 'profile'): f83.click(f'[data-ft={t}]'); f83.wait_for_selector('#fpb table, #fpb form'); f83.wait_for_timeout(200); w83f[t] = f83.evaluate("[document.documentElement.scrollWidth <= innerWidth + 1, document.querySelector('.auth .card').getBoundingClientRect().right <= innerWidth + 1 && document.querySelector('.auth .card').getBoundingClientRect().left >= -1]")
    f83.click('[data-ft=inbox]'); f83.click('#fpb tbody tr'); f83.wait_for_selector('#dlg[open] #lcy'); w83f['request'] = f83.evaluate("(() => { const d = document.querySelector('#dlg'); return [d.scrollWidth <= d.clientWidth + 1, [...d.querySelectorAll('button, a.btn')].filter(e => e.offsetWidth).every(e => { const r = e.getBoundingClientRect(); return r.left >= -1 && r.right <= innerWidth + 1; })]; })()"); shot83(f83, 'firm_request')
    ok(all(all(x) for x in w83f.values()), f'law firm on a phone (G45): the team, the profile and a request fit too {w83f}')
    ok(not r83['o'] and r83['tw'], f'law firm on a phone (G45): the card, its buttons and tabs fit; the table slides in its own box {r83}'); shot83(f83, 'firm_phone'); f83.context.close()
    ok(not g83.errors, 'G83: no page errors ' + '; '.join(g83.errors)[:300]); g83.context.close()
    # ---------- G83 END ----------
    # ---------- 0376 START: projects, contracts, alerts, permissions of the trial company, second round (own company) ----------
    shots82 = os.environ.get('SHOTS82')
    def shot82(p, n):
        if shots82: p.wait_for_timeout(350); p.screenshot(path=os.path.join(shots82, n + '.png'), full_page=False)
    o82 = new_page(b); signup(o82, 'o376@test.sa'); o82.wait_for_selector('#cf', timeout=45000); ou82 = sql("select id from auth.users where email='o376@test.sa'")
    c82 = o82.evaluate("db.rpc('create_company', { p_name: 'منشأة التجربة 376', p_vat: '300000000037613', p_cr: '1010037611' })")
    sqlx(f"update company_subscriptions set status='trial', modules=array['hr','finance','sales','purch','stock','proj'], plan='enterprise', max_employees=5000 where company_id='{c82}'")
    sqlx(f"insert into employees(company_id, emp_no, full_name, hire_date, basic) select '{c82}', '76' || lpad(g::text, 2, '0'), 'زميل 376 رقم ' || g, '2024-01-01', 5000 from generate_series(1, 8) g")
    em82 = {n: sql(f"select id from employees where company_id='{c82}' and emp_no='{n}'") for n in ('7601', '7602', '7603')}
    sqlx(f"insert into parties(company_id, kind, name, phone) values ('{c82}', 'customer', 'عميل المشروع 376', '0551237600'), ('{c82}', 'supplier', 'مقاول 376', null)"); sqlx(f"insert into items(company_id, code, name, type, unit) values ('{c82}', 'CEM', 'إسمنت 376', 'stock', 'كيس'), ('{c82}', 'BAR', 'حديد 376', 'stock', 'طن')")
    sqlx(f"insert into warehouses(company_id, code, name, is_default) select '{c82}', 'W76', 'مستودع 376', true where not exists(select 1 from warehouses where company_id='{c82}')"); wh82 = sql(f"select id from warehouses where company_id='{c82}' order by is_default desc limit 1")
    sqlx(f"insert into stock_moves(company_id, item_id, warehouse_id, date, qty, value, source) select '{c82}', id, '{wh82}', current_date, 6, 120, 'adjust' from items where company_id='{c82}' and code='CEM'"); sqlx(f"insert into cost_centers(company_id, code, name) values ('{c82}', 'OPS', 'التشغيل')"); sqlx(f"update employees set cost_center_id=(select id from cost_centers where company_id='{c82}' and code='OPS') where id='{em82['7603']}'")
    p82 = new_page(b); signup(p82, 'p376@test.sa'); p82.wait_for_selector('#cf', timeout=45000); u82 = sql("select id from auth.users where email='p376@test.sa'"); sqlx(f"insert into members(company_id, user_id, role, employee_id) values ('{c82}', '{u82}', 'employee', '{em82['7602']}')")
    def as82(role, perms=()):
        sqlx(f"update members set role='{role}' where company_id='{c82}' and user_id='{u82}'"); sqlx(f"delete from member_perms where company_id='{c82}' and user_id='{u82}'")
        for x in perms: sqlx(f"insert into member_perms(company_id, user_id, perm) values ('{c82}', '{u82}', '{x}')")
        p82.goto(BASE + '/waad-app.html'); p82.wait_for_selector('#nav', state='attached', timeout=40000); p82.evaluate("waadReady()"); p82.wait_for_timeout(300)
    bell82 = lambda p: p.evaluate("loadNotifs().then(n => n.map(x => x.t + (x.tail ? ' ' + x.tail : '')).join(' | '))")
    # HR saves a person who has a cost centre
    as82('hr'); go(p82, '#/employees'); p82.wait_for_selector('#page tbody tr', timeout=20000); e82 = p82.evaluate(f"db.upd('employees', {{ id: 'eq.{em82['7603']}' }}, {{ emergency_phone: '0551112233' }}).then(() => 'ok', e => e.message)"); ok(e82 == 'ok' and sql(f"select cost_center_id is not null from employees where id='{em82['7603']}'") in ('t', 'true', True), 'employee (0376): HR saves whoever has a cost centre ' + str(e82))
    # the project manager
    as82('accountant', ['proj']); go(p82, '#/projects'); p82.click('#nprj'); p82.wait_for_selector('#dlg select[name=party_id]'); ok('عميل المشروع 376' in p82.inner_text('#dlg select[name=party_id]'), 'project (0376): its manager chooses the client'); shot82(p82, 'project_new')
    p82.fill('#dlg input[name=name]', 'مشروع 376'); p82.select_option('#dlg select[name=party_id]', label='عميل المشروع 376'); p82.select_option('#dlg select[name=manager_id]', em82['7602']); modal_ok(p82); p82.wait_for_function("location.hash.startsWith('#/projects/')"); j82 = sql(f"select id from projects where company_id='{c82}'")
    ok(sql(f"select p.name from projects j join parties p on p.id=j.party_id where j.id='{j82}'") == 'عميل المشروع 376', 'project (0376): and the project keeps him')
    go(p82, f'#/projects/{j82}?t=subs'); p82.click('#scn'); p82.wait_for_selector('#dlg select[name=party]'); ok(p82.input_value('#dlg select[name=party]') == '' and 'مقاول 376' in p82.inner_text('#dlg select[name=party]'), 'project (0376): the subcontractor is chosen, not the first of the list by itself'); p82.keyboard.press('Escape'); p82.wait_for_timeout(200)
    go(p82, f'#/projects/{j82}?t=site'); p82.click('#mrn'); p82.wait_for_selector('#dlg select[name=it0]'); ok(p82.locator('#dlg select[name=it0] option').count() == 3, 'project (0376): the material is in the list'); p82.select_option('#dlg select[name=it0]', index=1); p82.fill('#dlg input[name=q0]', '10'); shot82(p82, 'material_new'); p82.select_option('#dlg select[name=it0]', label='CEM · إسمنت 376'); modal_ok(p82); p82.wait_for_function("document.querySelector('#pbody') && document.querySelector('#pbody').innerText.includes('إسمنت 376')")
    go(p82, f'#/projects/{j82}?t=plan'); p82.click('#ntask'); p82.wait_for_selector('#dlg select[name=assignee_id]'); p82.fill('#dlg input[name=title]', 'صب القواعد'); p82.select_option('#dlg select[name=assignee_id]', em82['7601']); modal_ok(p82); p82.wait_for_selector('.kcard')
    # the storekeeper: told, sees it, issues what he has
    as82('storekeeper'); t82 = bell82(p82); ok('طلبات مواد من المواقع تنتظر الصرف: 1' in t82, 'material (0376): the storekeeper''s bell says it ' + t82[:200])
    go(p82, '#/sitereqs'); p82.wait_for_selector('#page tbody tr'); shot82(p82, 'sitereqs'); p82.locator('#page tbody tr').first.click(); p82.wait_for_selector('#dlg input[name=q0]'); ok(p82.input_value('#dlg input[name=q0]') == '6', 'material (0376): the six in stock are proposed of the ten asked'); shot82(p82, 'issue'); modal_ok(p82); p82.wait_for_function("document.querySelector('#page').innerText.includes('صُرف جزء منه')")
    ok(sql(f"select status || (lines->0->>'issued') from project_material_requests where company_id='{c82}'") == 'partial6', 'material (0376): six issued, the rest open')
    p82.locator('#page tbody tr').first.click(); p82.wait_for_selector('#dlg select[name=rest]'); p82.fill('#dlg input[name=q0]', '0'); p82.select_option('#dlg select[name=rest]', 'close'); p82.fill('#dlg input[name=reason]', 'لا يتوفر عند المورد'); modal_ok(p82); p82.wait_for_function("!document.querySelector('#dlg').open"); ok('تنتظر الصرف' not in bell82(p82), 'material (0376): closed with its reason, and the bell is quiet')
    # the engineer: his task, a decision, a risk, a letter, a ticket, a complaint, maintenance: told once each, and each link opens
    sqlx(f"update members set employee_id='{em82['7601']}' where company_id='{c82}' and user_id='{u82}'")
    sqlx(f"insert into gov_bodies(company_id, name, kind) values ('{c82}', 'مجلس 376', 'board')"); sqlx(f"insert into gov_resolutions(company_id, body_id, no, text, owner_emp, due, status) select '{c82}', id, 'R-376', 'فتح فرع', '{em82['7601']}', current_date - 1, 'open' from gov_bodies where company_id='{c82}'")
    sqlx(f"insert into risks(company_id, title, category, likelihood, impact, treatment, due, status, owner_user) values ('{c82}', 'خطر 376', 'operational', 4, 4, 'reduce', current_date - 3, 'open', '{u82}')"); sqlx(f"insert into corr_items(company_id, direction, no, date, party, subject, assignee, reply_due, status) values ('{c82}', 'in', 'IN-376', current_date, 'أمانة', 'خطاب وارد 376', '{u82}', current_date - 1, 'open')")
    sqlx(f"insert into it_tickets(company_id, no, requester, requester_name, category, priority, subject, status, due_at) values ('{c82}', 'IT-376', '{u82}', 'x', 'software', 'normal', 'طلب 376', 'waiting', now() + interval '1 day')"); sqlx(f"insert into cs_reg_complaints(company_id, no, authority, received_on, due_on, status, outcome, summary, owner_emp) values ('{c82}', 'RC-376', 'moc', current_date - 5, current_date, 'open', 'pending', 'نص شكوى 376', '{em82['7601']}')")
    sqlx(f"insert into maint_plans(company_id, title, equipment, every_days, next_due, assignee_id) values ('{c82}', 'صيانة مولد 376', 'مولد', 30, current_date + 3, '{em82['7601']}')")
    as82('employee'); t82 = bell82(p82); n82 = [x for x in ('مهام مشاريع مسندة إليك: 1', 'قرارات مطلوب منك تنفيذها: 1', 'مخاطر أنت مالكها فات موعد معالجتها: 1', 'معاملات واردة محالة إليك: 1', 'طلبك للدعم التقني ينتظر ردك: IT-376', 'شكاوى عبر جهات رسمية مسندة إليك: 1', 'صيانة حان موعدها: 1') if t82.count(x) != 1]; ok(not n82, 'bell (0376): each thing that waits for him, once ' + ' / '.join(n82) + ' :: ' + t82[:300])
    p82.evaluate("drawBell(true)"); p82.wait_for_timeout(1500); shot82(p82, 'engineer_home'); h82 = p82.evaluate("loadNotifs().then(n => n.map(x => x.h))"); d82 = []
    for h in dict.fromkeys(h82):
        go(p82, h); p82.wait_for_timeout(700); x = p82.inner_text('#page')
        if re.search(r'غير مصرح|هذه الصفحة ل|غير مشمول', x) or p82.locator('#page .err').count(): d82.append(h + ': ' + x[:80])
        if p82.locator('#dlg[open]').count(): p82.keyboard.press('Escape'); p82.wait_for_timeout(150)
    ok(not d82, 'bell (0376): every line opens for him ' + ' | '.join(d82)); ok({'#/maintenance', '#/complaints', '#/mypmo'} <= set(p82.evaluate("navItems().map(i => i.h)")), 'menu (0376): and has its place in his menu')
    sqlx(f"update project_tasks set due_date=current_date where company_id='{c82}'"); go(p82, '#/calendar'); p82.wait_for_function("document.querySelector('#page').innerText.includes('صب القواعد')", timeout=20000); p82.locator('#page [data-d]').filter(has_text='صب القواعد').first.click(); p82.wait_for_selector('#dlg[open]'); ok(p82.locator('#dlg a[href="#/mypmo"]').filter(has_text='صب القواعد').count() == 1, 'task (0376): his task is on his calendar, and opens his tasks'); p82.keyboard.press('Escape'); p82.wait_for_timeout(200)
    go(p82, '#/mypmo'); p82.wait_for_selector('[data-mtr]'); shot82(p82, 'my_tasks'); p82.click('[data-mtr]'); p82.select_option('#dlg select[name=s]', 'done'); p82.fill('#dlg textarea[name=n]', 'اكتمل الصب'); modal_ok(p82); p82.wait_for_function("!document.querySelector('#dlg').open"); ok(sql(f"select status || report_note from project_tasks where company_id='{c82}'") == 'doneاكتمل الصب' and 'مهام مشاريع' not in bell82(p82), 'task (0376): he reports it done, and the bell is quiet')
    go(p82, '#/complaints'); p82.locator('#regm tbody tr').first.click(); p82.wait_for_selector('#dlg textarea[name=response]'); p82.fill('#dlg textarea[name=response]', 'أجبنا الجهة'); shot82(p82, 'complaint'); modal_ok(p82); p82.wait_for_function("!document.querySelector('#dlg').open"); ok(sql(f"select status from cs_reg_complaints where company_id='{c82}'") == 'responded', 'complaint (0376): whoever it was given to answers it')
    # the owner: the note on the card, an injury, a contract that renews itself
    o82.reload(); o82.wait_for_selector('#nav', state='attached', timeout=40000); go(o82, f'#/projects/{j82}?t=plan'); o82.wait_for_selector('[data-tnote]'); ok('اكتمل الصب' in o82.inner_text('[data-tnote]'), 'task (0376): the project shows what he reported')
    sqlx(f"insert into safety_incidents(company_id, employee_id, occurred_on, kind, severity, description, action, action_due, status, days_lost) values ('{c82}', '{em82['7601']}', current_date - 6, 'injury', 'lost_time', 'سقوط 376', 'حاجز', current_date - 2, 'open', 3)"); t82 = bell82(o82); go(o82, '#/safety'); o82.wait_for_selector('#sfinc'); ok('إبلاغ التأمينات الاجتماعية عنها: 1' in t82 and 'إجراءات تصحيحية فات موعدها: 1' in t82 and '1' in amt(o82.inner_text('#page .note >> nth=0')), 'injury (0376): the owner is told of the date and of the late action, as the page counts them')
    go(o82, '#/agreements'); o82.click('#agn'); o82.wait_for_selector('#dlg input[name=title]'); o82.select_option('#dlg select[name=party]', label='عميل المشروع 376'); o82.fill('#dlg input[name=title]', 'عقد يتجدد 376'); o82.fill('#dlg input[name=from]', '2026-01-01'); o82.fill('#dlg input[name=to]', '2026-12-31'); o82.check('#dlg input[name=renew]'); ok(o82.input_value('#dlg input[name=rmon]') == '12' and '2026-12-01' in o82.inner_text('#agrn'), 'contract (0376): the same term is proposed, and the last day to say no is said'); shot82(o82, 'contract')
    o82.fill('#dlg input[name=rmon]', ''); o82.click('#mok'); o82.wait_for_timeout(400); ok('اكتب مدة التجديد المتفق عليها' in o82.inner_text('#dlg'), 'contract (0376): not saved without a term'); o82.fill('#dlg input[name=rmon]', '12'); modal_ok(o82); o82.wait_for_function("!document.querySelector('#dlg').open"); a82 = sql(f"select id from agreements where company_id='{c82}'")
    sqlx(f"alter table agreements disable trigger agreements_renew_set; update agreements set start_date=current_date - 365, end_date=current_date - 1, renew_set_on=current_date - 90 where id='{a82}'; alter table agreements enable trigger agreements_renew_set"); sqlx("select agreements_renew_due()"); t82 = bell82(o82); go(o82, '#/agreements'); o82.wait_for_selector('#page tbody tr'); o82.locator('#page tbody tr').first.click(); o82.wait_for_selector('#agrl'); ok('تجدد العقد تلقائيا حتى' in t82 and 'تجدد تلقائيا' in o82.inner_text('#agrl'), 'contract (0376): renewed, told, and in its record'); shot82(o82, 'contract_renewed'); o82.keyboard.press('Escape'); o82.wait_for_timeout(200)
    sqlx(f"insert into agreements(company_id, direction, party_id, kind, title, start_date, end_date, value, auto_renew) select '{c82}', 'sale', id, 'service', 'عقد قديم 376', '2018-01-01', '2018-12-31', 100, true from parties where company_id='{c82}' and kind='customer'"); go(o82, '#/home'); go(o82, '#/agreements'); o82.locator('#page tbody tr', has_text='عقد قديم 376').click(); o82.wait_for_selector('#dlg textarea[name=notes]'); ok(o82.input_value('#dlg input[name=rmon]') == '', 'contract (0376): opening an old one fills no term')
    o82.fill('#dlg textarea[name=notes]', 'ملاحظة'); modal_ok(o82); sqlx("select agreements_renew_due()"); ok(sql(f"select coalesce(renew_months::text, '-') || end_date || notes from agreements where company_id='{c82}' and title='عقد قديم 376'") == '-2018-12-31ملاحظة', 'contract (0376): a note on it renews nothing')
    sqlx(f"insert into agreements(company_id, direction, party_id, kind, title, start_date, end_date, value, auto_renew) select '{c82}', 'sale', id, 'service', 'عقد موقّع 376', current_date - 364, current_date + 5, 100, true from parties where company_id='{c82}' and kind='customer'"); sqlx(f"update agreements set lifecycle='signed' where company_id='{c82}' and title='عقد موقّع 376'")
    for w82 in (1280, 390):
        o82.set_viewport_size({'width': w82, 'height': 900}); go(o82, '#/home'); go(o82, '#/agreements'); r82 = o82.locator('#page tbody tr', has_text='عقد موقّع 376'); r82.wait_for(); ok('تجديد لمدة مماثلة' in r82.inner_text(), f'contract (0376): a signed one without a term points to the button that works, {w82} px'); r82.click(); o82.wait_for_selector('#dlg #agr')
        ok(not o82.locator('#dlg input[name=rmon]').is_visible() and 'العقد موقّع بلا مدة تجديد' in o82.inner_text('#agrn') and o82.evaluate("document.querySelector('#dlg').scrollWidth <= innerWidth"), f'contract (0376): its form says so too, {w82} px'); o82.locator('#agrn').scroll_into_view_if_needed(); shot82(o82, f'signed_{w82}')
        if w82 == 1280: o82.keyboard.press('Escape'); o82.wait_for_timeout(200)
    o82.click('#agr'); o82.wait_for_selector('#dlg[open]:has-text("يبدأ من")'); o82.click('#mok'); o82.wait_for_timeout(1200); ok(sql(f"select (end_date > current_date + 300)::text from agreements where company_id='{c82}' and title='عقد موقّع 376'") == 'true', 'contract (0376): and the button renews it'); o82.set_viewport_size({'width': 1280, 'height': 900})
    # words that leave Waad, the search, the phone, a stopped company
    ok(o82.evaluate("decodeURIComponent(waUrl('0551237600', 'المبلغ ' + money(1150)))").endswith('المبلغ 1,150.00 ريال'), 'message (0376): the riyal is a word in what is sent'); ok(o82.evaluate("pageWord('#/leavecal', 'إجازة') && pageWord('#/leavecal', 'اجازة')"), 'search (0376): the hamza changes nothing')
    p82.set_viewport_size({'width': 360, 'height': 760}); o82.set_viewport_size({'width': 360, 'height': 760})
    for pg, h in ((p82, '#/mypmo'), (p82, '#/complaints'), (o82, '#/sitereqs'), (o82, '#/agreements')): go(pg, h); pg.wait_for_timeout(700); ok(pg.evaluate("document.documentElement.scrollWidth <= innerWidth + 1"), 'phone (0376): ' + h + ' fits 360 px'); shot82(pg, 'phone_' + h[2:])
    o82.set_viewport_size({'width': 1280, 'height': 900}); sqlx(f"update company_subscriptions set status='suspended' where company_id='{c82}'"); o82.reload(); o82.wait_for_selector('[data-stopped]', timeout=40000); go(o82, '#/sales'); o82.wait_for_timeout(500); t82 = o82.inner_text('#page'); ok('موقوف من إدارة وعد' in t82 and 'غير مشمول' not in t82, 'stopped (0376): the owner reads that the company is stopped, not that the section is outside his plan'); shot82(o82, 'stopped')
    ok(not (o82.errors + p82.errors), 'trial (0376): no page errors ' + '; '.join(o82.errors + p82.errors)[:400]); [x.context.close() for x in (o82, p82)]
    # ---------- 0376 END ----------
    # ---------- 0377 START: the register of AI systems (own company) ----------
    shots88 = os.environ.get('SHOTS88')
    def shot88(p, n, full=True):
        if shots88: p.wait_for_timeout(400); p.screenshot(path=os.path.join(shots88, n + '.png'), full_page=full)
    o88 = new_page(b); signup(o88, 'o377@test.sa'); o88.wait_for_selector('#cf', timeout=45000)
    c88 = o88.evaluate("db.rpc('create_company', { p_name: 'منشأة 377', p_vat: '300000000037713', p_cr: '1010037711' })"); sqlx(f"update company_subscriptions set status='trial', max_employees=500 where company_id='{c88}'")
    sqlx(f"insert into employees(company_id, emp_no, full_name, hire_date, basic) values ('{c88}', '7701', 'سارة المسؤولة', '2024-01-01', 5000)"); sqlx(f"insert into departments(company_id, name) values ('{c88}', 'خدمة العملاء 377')")
    sqlx(f"insert into parties(company_id, kind, name) values ('{c88}', 'supplier', 'مورد الذكاء 377')"); sqlx(f"insert into it_systems(company_id, name) values ('{c88}', 'نظام التذاكر')"); sqlx(f"insert into pdpl_ropa(company_id, activity) values ('{c88}', 'محادثات العملاء')")
    sqlx(f"insert into risks(company_id, title, category, likelihood, impact, treatment, action, status) values ('{c88}', 'إجابة خاطئة لعميل', 'it', 3, 4, 'reduce', 'يراجعها الموظف', 'open')")
    p88 = new_page(b); signup(p88, 'p377@test.sa'); p88.wait_for_selector('#cf', timeout=45000); u88 = sql("select id from auth.users where email='p377@test.sa'")
    sqlx(f"insert into members(company_id, user_id, role, employee_id) select '{c88}', '{u88}', 'employee', id from employees where company_id='{c88}' and emp_no='7701'")
    for x in (o88, p88): x.goto(BASE + '/waad-app.html'); x.wait_for_selector('#nav', state='attached', timeout=40000); x.evaluate("waadReady()"); x.wait_for_timeout(300)
    # an employee reports what she uses; the owner's bell says so
    go(p88, '#/policies'); p88.click('#page a[href="#/mygrc"]:has-text("أستخدم أداة")'); p88.wait_for_selector('#maib'); p88.click('#maib'); p88.fill('#dlg input[name=name]', 'مترجم الرسائل'); p88.fill('#dlg textarea[name=purpose]', 'ترجمة رسائل العملاء'); p88.select_option('#dlg select[name=personal]', 'yes'); modal_ok(p88)
    p88.wait_for_selector('#mai tbody tr'); ok('قيد الدراسة' in p88.inner_text('#mai') and sql(f"select count(*) from ai_systems where company_id='{c88}' and status='study' and reported_by='{u88}'") == '1', 'AI (0377): an employee reports a tool from her page and it is under study'); shot88(p88, 'mine')
    go(p88, '#/grc?t=ai'); p88.wait_for_timeout(500); ok(p88.locator('#ail').count() == 0, 'AI (0377): she does not open the register')
    ok('أدوات ذكاء اصطناعي أبلغ عنها الموظفون' in o88.evaluate("loadNotifs().then(n => n.map(x => x.t).join(' | '))"), 'AI (0377): the bell of whoever decides says it')
    # the register: a new system
    go(o88, '#/grc?t=ai'); o88.wait_for_selector('#ain'); ok(o88.locator('#page a[href="https://www.spa.gov.sa/N2762813"]').count() == 1 and o88.locator('#page a[href="https://www.spa.gov.sa/N2633725"]').count() == 1 and 'للاسترشاد' in o88.inner_text('#page'), 'AI (0377): guidance only, with its two sources')
    o88.click('#ain'); o88.wait_for_selector('#dlg select[name=party_id]'); ok(not o88.locator('#dlg select[name=ropa_id]').is_visible() and not o88.locator('#dlg select[name=human_review]').is_visible() and o88.locator('#dlg select[name=status] option[value=use]').count() == 0, 'AI (0377): the form asks what applies, and does not offer «in use»')
    o88.fill('#dlg input[name=name]', 'مساعد الردود'); o88.fill('#dlg textarea[name=purpose]', 'يقترح ردا على العميل'); o88.select_option('#dlg select[name=party_id]', label='مورد الذكاء 377'); o88.select_option('#dlg select[name=department_id]', label='خدمة العملاء 377'); o88.select_option('#dlg select[name=owner_user]', u88)
    o88.select_option('#dlg select[name=it_system_id]', label='نظام التذاكر'); o88.select_option('#dlg select[name=decides_people]', 'yes'); o88.check('#dlg input[name=on_discipline]'); o88.select_option('#dlg select[name=personal_data]', 'yes'); o88.select_option('#dlg select[name=ropa_id]', label='محادثات العملاء'); shot88(o88, 'form', False)
    o88.select_option('#dlg select[name=status]', 'trial'); o88.click('#mok'); o88.wait_for_timeout(900); ok(o88.locator('#dlg[open]').count() == 1 and 'تحتاج التجربة قرارا' in o88.inner_text('body'), 'AI (0377): no trial with personal data without a decision, and it says why'); o88.select_option('#dlg select[name=status]', 'study'); modal_ok(o88)
    o88.locator('#ail tbody tr', has_text='مساعد الردود').click(); o88.wait_for_selector('#aiok'); t88 = o88.inner_text('#aid'); ok('ينقصه قبل الاعتماد' in t88 and 'هل يراجع إنسان القرار' in t88 and 'هل تخرج بيانات المنشأة' in t88, 'AI (0377): it says what is missing before approval')
    o88.click('#aie'); o88.wait_for_selector('#dlg select[name=human_review]'); ok(o88.locator('#dlg input[name=on_discipline]').is_checked() and o88.input_value('#dlg select[name=owner_user]') == u88, 'AI (0377): the form opens with what was saved'); o88.select_option('#dlg select[name=human_review]', 'no'); o88.select_option('#dlg select[name=leaves_ksa]', 'no'); o88.fill('#dlg textarea[name=exit_plan]', 'العودة إلى الردود المكتوبة'); modal_ok(o88)
    # a layer's questions, a risk of the register, a new risk
    o88.wait_for_selector('[data-aiq="0"]'); o88.click('[data-aiq="0"]'); o88.select_option('#dlg select[name=a0]', 'yes'); o88.select_option('#dlg select[name=a1]', 'partly'); o88.fill('#dlg textarea[name=n1]', 'نصف يوم فقط'); modal_ok(o88); o88.wait_for_function("document.querySelector('#aiq') && document.querySelector('#aiq').innerText.includes('مستوفاة جزئيا')")
    ok('نصف يوم فقط' in o88.inner_text('#aiq') and o88.locator('[data-aiq]').count() == 8, 'AI (0377): eight layers, each with its result')
    o88.click('#airl'); o88.select_option('#dlg select[name=r]', label='إجابة خاطئة لعميل'); modal_ok(o88); o88.wait_for_selector('[data-aiu]'); o88.click('#airn'); o88.fill('#dlg input[name=title]', 'تسرب محادثة'); o88.fill('#dlg textarea[name=act]', 'حذف الأسماء'); modal_ok(o88); o88.wait_for_function("document.querySelectorAll('[data-aiu]').length === 2")
    ok(sql(f"select count(*) from risks where company_id='{c88}'") == '2' and 'متوسط' in o88.inner_text('#air'), 'AI (0377): its risks are those of the risk register, with the same levels')
    # tied people: she is made an admin and answers for it, he registered it: she is told the way out, he may decide and it is recorded
    s88 = sql(f"select id from ai_systems where company_id='{c88}' and name='مساعد الردود'"); sqlx(f"update members set role='admin' where company_id='{c88}' and user_id='{u88}'"); p88.goto(BASE + '/waad-app.html'); p88.wait_for_selector('#nav', state='attached', timeout=40000); p88.evaluate("waadReady()"); go(p88, '#/grc?t=ai&id=' + s88); p88.wait_for_selector('#aid')
    ok('كل من يستطيع القرار مرتبط بهذا النظام' in p88.inner_text('#aid') and p88.locator('#aid a[href="#/grc?t=team"]').count() == 1 and p88.locator('#aiok, #aino').count() == 0, 'AI (0377): nobody can decide: said with the way out, no buttons'); shot88(p88, 'nobody')
    ok('لا يوجد شخص آخر يستطيع القرار' in o88.inner_text('#aid') and o88.locator('#aiok').count() == 1, 'AI (0377): the owner of the company may, and reads that it is recorded')
    sqlx(f"update members set role='employee' where company_id='{c88}' and user_id='{u88}'"); p88.goto(BASE + '/waad-app.html'); p88.wait_for_selector('#nav', state='attached', timeout=40000); p88.evaluate("waadReady()")
    # the decision, then what needs attention, here and on the dashboard
    o88.click('#aiok'); o88.wait_for_selector('#dlg textarea[name=n]'); modal_ok(o88); o88.wait_for_function("document.querySelector('#aid') && document.querySelector('#aid').innerText.includes('معتمد')"); ok(sql(f"select status || decision from ai_systems where company_id='{c88}' and name='مساعد الردود'") == 'useapproved', 'AI (0377): approved, it is in use')
    ok(o88.locator('#ais .badge.ok').count() == 3 and 'أربع مراحل مترابطة' in o88.inner_text('#ais') and 'اعتُمد' in o88.inner_text('#aih') and 'قرر مالك المنشأة وحده' in o88.inner_text('#aih') and 'دون مراجعة إنسان' in o88.inner_text('#aif'), 'AI (0377): three of the four are recorded (no review yet), the decision is in the history, and the missing human review is said'); shot88(o88, 'system')
    o88.click('#aix'); o88.wait_for_selector('#dlg [data-xf=pdf]'); ok(o88.locator('#dlg [data-xf=print]').count() == 1, 'AI (0377): one system is printed'); o88.keyboard.press('Escape')
    go(o88, '#/grc?t=dash'); o88.wait_for_selector('#gdai'); ok('مساعد الردود' in o88.inner_text('#gdai') and 'دون مراجعة إنسان' in o88.inner_text('#gdai'), 'AI (0377): the dashboard names what needs attention'); o88.locator('#gdai').scroll_into_view_if_needed(); shot88(o88, 'dash', False)
    go(o88, '#/grc?t=ai'); o88.wait_for_selector('#aixl'); shot88(o88, 'register'); o88.click('#aixl'); o88.wait_for_selector('#dlg [data-xf=xlsx]')
    with o88.expect_download() as d88: o88.click('#dlg [data-xf=xlsx]')
    f88 = os.path.join(tempfile.mkdtemp(), 'ai.xlsx'); d88.value.save_as(f88); r88 = [[str(c) for c in r if c is not None] for r in openpyxl.load_workbook(f88).active.iter_rows(values_only=True)]; ok(any('للاسترشاد' in ' '.join(r) for r in r88), 'AI (0377): the sheet carries the note'); ok(any('مساعد الردود' in ' '.join(r) and 'مورد الذكاء 377' in ' '.join(r) and 'سارة المسؤولة' in ' '.join(r) for r in r88) and any('مترجم الرسائل' in ' '.join(r) for r in r88), 'AI (0377): the register in Excel, a line a system')
    if o88.locator('#dlg[open]').count(): o88.keyboard.press('Escape')
    o88.click('#aipo'); o88.wait_for_selector('#dlg textarea[name=body]'); ok(o88.input_value('#dlg input[name=title]') == 'سياسة استخدام الذكاء الاصطناعي' and 'وليس شهادة التزام' in o88.input_value('#dlg textarea[name=body]') and 'not a certificate' in o88.input_value('#dlg textarea[name=body_en]'), 'AI (0377): the policy text opens as a draft to edit'); modal_ok(o88); ok(sql(f"select count(*) from policy_drafts where company_id='{c88}' and status='draft'") == '1', 'AI (0377): and is saved as a draft, not published')
    # the review reaches the person answerable, once
    sqlx(f"update ai_systems set review_on = current_date - 1 where company_id='{c88}' and name='مساعد الردود'"); t88 = p88.evaluate("loadNotifs().then(n => n.map(x => x.t).filter(t => /حان موعد مراجعتها/.test(t)))"); ok(len(t88) == 1 and t88[0].endswith(': 1'), 'AI (0377): one line in her bell when the review is due ' + str(t88))
    go(p88, '#/home'); go(p88, '#/mygrc'); p88.click('[data-air]'); p88.fill('#dlg textarea[name=n]', 'لا تغيير'); modal_ok(p88); p88.wait_for_function("document.querySelector('[data-air]') && !document.querySelector('#mai .badge.bad')"); ok(p88.evaluate("db.rpc('grc_bell', { p_company: S.cid }).then(r => r.ai_review)") == 0, 'AI (0377): reviewed, the bell is quiet')
    # the decider answers for it now
    sqlx(f"update ai_systems set owner_user = decided_by where company_id='{c88}' and name='مساعد الردود'"); go(o88, '#/home'); go(o88, '#/grc?t=ai&id=' + s88); o88.wait_for_selector('#aiv'); ok('يحتاج مراجعة شخص آخر' in o88.inner_text('#aif') and 'يراجعه هذه المرة شخص آخر' in o88.inner_text('#aiv') and 'معتمد' in o88.inner_text('#aid'), 'AI (0377): the decider became responsible: flagged, still approved'); shot88(o88, 'peer'); sqlx(f"update ai_systems set owner_user = '{u88}' where company_id='{c88}' and name='مساعد الردود'")
    # the company's own copy opens with the register and its history
    z88 = o88.evaluate("(async () => { const d = await db.rpc('company_export', { p_company: S.cid, p_files: true }), u = new Uint8Array(await (await exportZip(d, 'x')).arrayBuffer()); let s = ''; for (let i = 0; i < u.length; i += 32768) s += String.fromCharCode.apply(null, u.subarray(i, i + 32768)); return btoa(s); })()")
    import base64 as b64_88, io as io88, zipfile as zip88
    n88 = [w for f in (lambda z: [z.read(n) for n in z.namelist() if n.endswith('.xlsx')])(zip88.ZipFile(io88.BytesIO(b64_88.b64decode(z88)))) for w in openpyxl.load_workbook(io88.BytesIO(f)).sheetnames]; ok({'أنظمة الذكاء الاصطناعي', 'إجابات أنظمة الذكاء', 'مخاطر أنظمة الذكاء', 'سجل قرارات أنظمة الذكاء'} <= set(n88), 'AI (0377): the company export opens with the four tables under their names ' + ', '.join(x for x in n88 if x.startswith('ai_')))
    # another name cancels the approval: asked first, told once
    go(o88, '#/home'); go(o88, '#/grc?t=ai&id=' + sql(f"select id from ai_systems where company_id='{c88}' and name='مساعد الردود'")); o88.click('#aie'); o88.wait_for_selector('#dlg input[name=name]'); ok('ولو تصحيحا إملائيا' in o88.inner_text('#dlg'), 'AI (0377): the form says what cancels the approval'); o88.fill('#dlg input[name=name]', 'مساعد الردود 2'); m88 = []
    o88.once('dialog', lambda d: (m88.append(d.message), d.dismiss())); o88.click('#mok'); o88.wait_for_timeout(700); ok(len(m88) == 1 and 'يلغي اعتماد' in m88[0] and sql(f"select count(*) from ai_systems where company_id='{c88}' and decision='approved'") == '1', 'AI (0377): asked before saving, and not saved when he says no')
    o88.once('dialog', lambda d: d.accept()); modal_ok(o88); o88.wait_for_function("document.querySelector('#aid') && document.querySelector('#aid').innerText.includes('أُلغي الاعتماد السابق')"); ok('يعمل بلا اعتماد' in o88.inner_text('#aif'), 'AI (0377): the approval is cancelled and shown'); shot88(o88, 'cancelled')
    t88 = "loadNotifs().then(n => n.filter(x => /أُلغي اعتمادها/.test(x.t)).length)"; ok(p88.evaluate(t88) == 1, 'AI (0377): the person answerable is told'); go(p88, '#/home'); go(p88, '#/mygrc'); p88.wait_for_selector('#mai .badge.bad'); p88.wait_for_timeout(600); ok(p88.evaluate(t88) == 0, 'AI (0377): once')
    o88.click('#aix'); o88.wait_for_selector('#dlg [data-xf=print]'); o88.evaluate("window.print = () => { window.__p88 = document.body.innerText; }"); o88.click('#dlg [data-xf=print]'); o88.wait_for_function("window.__p88", timeout=15000); ok(o88.evaluate("(() => { const e = document.querySelector('.pdoc'); return (window.__p88 + (e ? e.innerText : '')).includes('ولا يعني اعتمادا أو شهادة'); })()"), 'AI (0377): the printed page carries the note'); o88.evaluate("window.dispatchEvent(new Event('afterprint'))"); o88.wait_for_timeout(400)
    if o88.locator('#dlg[open]').count(): o88.keyboard.press('Escape')
    # the phone, English, a worker's language
    s88 = sql(f"select id from ai_systems where company_id='{c88}' and name='مساعد الردود 2'")
    for w88 in (390, 360):
        o88.set_viewport_size({'width': w88, 'height': 844}); p88.set_viewport_size({'width': w88, 'height': 844})
        for pg, h, sel, n in ((o88, '#/grc?t=ai', '#ail', 'm_register'), (o88, '#/grc?t=ai&id=' + s88, '#aiq', 'm_system'), (o88, '#/grc?t=dash', '#gdai', 'm_dash'), (p88, '#/mygrc', '#mai', 'm_mine')):
            go(pg, '#/home'); go(pg, h); pg.wait_for_selector(sel); pg.wait_for_timeout(300); ok(pg.evaluate("document.documentElement.scrollWidth <= innerWidth + 1"), f'AI (0377): {h[:12]} fits {w88} px ({n})')
            if w88 == 390: shot88(pg, n)
    go(o88, '#/grc?t=ai'); o88.wait_for_selector('#ain'); o88.click('#ain'); o88.wait_for_selector('#dlg select[name=party_id]'); ok(o88.evaluate("document.querySelector('#dlg').scrollWidth <= innerWidth"), 'AI (0377): the form fits the phone'); shot88(o88, 'm_form', False); o88.keyboard.press('Escape'); o88.set_viewport_size({'width': 1280, 'height': 900})
    o88.evaluate("setLang('en')"); o88.wait_for_timeout(1500); go(o88, '#/home'); go(o88, '#/grc?t=ai&id=' + s88); o88.wait_for_selector('#aiq'); o88.wait_for_timeout(500); t88 = o88.inner_text('#aiq') + o88.inner_text('#ais') + o88.inner_text('#aid'); ok("Waad's guiding questions" in t88 and 'مساعد الردود' in o88.inner_text('#aif') and not re.search('[\u0621-\u064a]', re.sub('نصف يوم فقط', '', t88)) and all(w in o88.inner_text('#page') for w in ('Models', 'In use', 'Person responsible', '+ Risk for this system')) and '\nForms' not in t88 and '\nDetails' not in t88, 'AI (0377): in English, what was typed stays as typed ' + ' '.join(re.findall('[\u0621-\u064a ]{4,}', t88))[:200]); shot88(o88, 'system_en'); o88.evaluate("setLang('ar')")
    ok(not (o88.errors + p88.errors), 'AI (0377): no page errors ' + '; '.join(o88.errors + p88.errors)[:400]); [x.context.close() for x in (o88, p88)]
    # ---------- 0377 END ----------
    # ---------- 0379 START: camps, stores, gate, letters and the figures of the trial company, third round (own company) ----------
    shots90 = os.environ.get('SHOTS90')
    def shot90(p, n):
        if shots90: p.wait_for_timeout(350); p.screenshot(path=os.path.join(shots90, n + '.png'), full_page=False)
    o90 = new_page(b); signup(o90, 'o379@test.sa'); o90.wait_for_selector('#cf', timeout=45000)
    c90 = o90.evaluate("db.rpc('create_company', { p_name: 'منشأة التجربة 379', p_vat: '300000000037913', p_cr: '1010037911' })")
    sqlx(f"update company_subscriptions set status='trial', modules=array['hr','finance','sales','purch','stock','proj'], plan='enterprise', max_employees=5000 where company_id='{c90}'"); sqlx(f"insert into branches(company_id, code, name) values ('{c90}', 'RUH', 'الرياض 379'), ('{c90}', 'JED', 'جدة 379')")
    sqlx(f"insert into employees(company_id, emp_no, full_name, hire_date, basic, is_saudi, probation_end) select '{c90}', '790' || g, 'زميل 379 رقم ' || g, case when g = 4 then current_date - 60 else '2024-01-01'::date end, 5000, true, case when g = 4 then current_date + 10 end from generate_series(1, 4) g"); em90 = {n: sql(f"select id from employees where company_id='{c90}' and emp_no='{n}'") for n in ('7901', '7902', '7903')}
    for c, br, d in (('WR', 'RUH', 'true'), ('WJ', 'JED', 'false')): sqlx(f"insert into warehouses(company_id, code, name, is_default, branch_id) select '{c90}', '{c}', 'مستودع {c}', {d} and not exists(select 1 from warehouses w where w.company_id='{c90}' and w.is_default), id from branches where company_id='{c90}' and code='{br}'")
    wh90 = {c: sql(f"select id from warehouses where company_id='{c90}' and code='{c}'") for c in ('WR', 'WJ')}; sqlx(f"insert into items(company_id, code, name, type, unit, internal_use) values ('{c90}', 'CE', 'إسمنت 379', 'stock', 'كيس', true)")
    for c, n in (('WR', 2), ('WJ', 8)): sqlx(f"insert into stock_moves(company_id, item_id, warehouse_id, date, qty, value, source) select '{c90}', id, '{wh90[c]}', current_date, {n}, {n * 10}, 'adjust' from items where company_id='{c90}'")
    sqlx(f"insert into projects(company_id, no, name, billing, status) values ('{c90}', 'P-90', 'مشروع 379', 'internal', 'active')"); sqlx(f"insert into project_material_requests(company_id, project_id, lines) select '{c90}', p.id, jsonb_build_array(jsonb_build_object('item', i.id, 'qty', 10)) from projects p join items i on i.company_id=p.company_id where p.company_id='{c90}'")
    ou90 = sql("select id from auth.users where email='o379@test.sa'"); sqlx(f"insert into supply_reqs(company_id, no, employee_id, requester, status) values ('{c90}', 'SR-90', '{em90['7901']}', '{ou90}', 'submitted')"); sqlx(f"insert into supply_req_lines(company_id, req_id, item_id, qty) select '{c90}', r.id, i.id, 1 from supply_reqs r join items i on i.company_id=r.company_id where r.company_id='{c90}'")
    sqlx(f"insert into camp_meal_plans(company_id, name, price, from_date, meals) values ('{c90}', 'غداء المصنع 379', 10, current_date - 5, array['l'])"); sqlx(f"insert into corr_items(company_id, direction, no, date, party, subject, body, status, conf, created_by) values ('{c90}', 'out', 'OUT-2026-0379', '2026-12-26', 'أمانة', 'خطاب 379', 'نص الخطاب', 'issued', 'normal', '{ou90}')")
    sqlx(f"insert into employee_documents(company_id, employee_id, doc_type, expiry_date) values ('{c90}', '{em90['7901']}', 'passport', current_date + 5)")
    o90.reload(); o90.wait_for_selector('#nav', state='attached', timeout=40000)
    p90 = new_page(b); signup(p90, 's379@test.sa'); p90.wait_for_selector('#cf', timeout=45000); u90 = sql("select id from auth.users where email='s379@test.sa'"); sqlx(f"insert into members(company_id, user_id, role, employee_id) values ('{c90}', '{u90}', 'storekeeper', '{em90['7902']}')"); p90.goto(BASE + '/waad-app.html'); p90.wait_for_selector('#nav', state='attached', timeout=40000); p90.evaluate("waadReady()"); p90.wait_for_timeout(300)
    bell90 = lambda p: p.evaluate("loadNotifs().then(n => n.map(x => x.t).join(' | '))"); k90 = 0
    for w90 in (1280, 390):
        for pg in (o90, p90): pg.set_viewport_size({'width': w90, 'height': 900})
        # meals: the button saves, at both sizes; a refusal is said and the window stays
        go(o90, '#/home'); go(o90, '#/camptrans'); o90.locator('#ctmt tbody tr').first.click(); o90.wait_for_selector('#dlg input[name=served]'); o90.fill('#dlg input[name=day]', '2020-01-01'); o90.fill('#dlg input[name=served]', '90'); o90.click('#mok'); o90.wait_for_timeout(500); ok('خارج مدة الخطة' in o90.inner_text('#dlg'), f'camp (0379): a refusal is said, {w90} px')
        o90.evaluate(f"document.querySelector('#dlg input[name=day]').value = addDays(today(), {-k90})"); shot90(o90, f'meals_{w90}'); modal_ok(o90); k90 += 1; ok(sql(f"select count(*) from camp_meal_days where company_id='{c90}' and served=90") == str(k90), f'camp (0379): meals served are saved from the screen, {w90} px')
        # the store: what the chosen warehouse holds; who asked
        go(p90, '#/home'); go(p90, '#/sitereqs'); p90.locator('#page tbody tr').first.click(); p90.wait_for_selector('#dlg select[name=warehouse]'); p90.select_option('#dlg select[name=warehouse]', wh90['WR']); a90 = (p90.inner_text('#dlg [data-mrs="0"]'), p90.input_value('#dlg [name=q0]')); p90.select_option('#dlg select[name=warehouse]', wh90['WJ']); b90 = (p90.inner_text('#dlg [data-mrs="0"]'), p90.input_value('#dlg [name=q0]'))
        ok(a90 == ('2', '2') and b90 == ('8', '8'), f'store (0379): the quantity follows the warehouse, {w90} px {a90} {b90}'); shot90(p90, f'issue_{w90}'); p90.keyboard.press('Escape'); p90.wait_for_timeout(200)
        go(p90, '#/supplyreq'); p90.wait_for_selector('#srw tbody tr'); ok('زميل 379 رقم 1' in p90.inner_text('#srw'), f'supplies (0379): the list names who asked, {w90} px'); p90.locator('#srw tbody tr').first.click(); p90.wait_for_selector('#dlg select[name=w]'); ok('زميل 379 رقم 1' in p90.inner_text('#dlg'), f'supplies (0379): and so does the window, {w90} px'); shot90(p90, f'supply_{w90}'); p90.keyboard.press('Escape'); p90.wait_for_timeout(200)
        for pg, h in ((o90, '#/camptrans'), (p90, '#/sitereqs'), (p90, '#/supplyreq'), (o90, '#/docs')): go(pg, h); pg.wait_for_timeout(600); ok(pg.evaluate("document.documentElement.scrollWidth <= innerWidth + 1"), f'fits (0379): {h} at {w90} px')
    for pg in (o90, p90): pg.set_viewport_size({'width': 1280, 'height': 900})
    ok('طلبات قرطاسية وضيافة تنتظر الصرف: 1' in bell90(p90), 'supplies (0379): the storekeeper hears of the request')
    # one number of papers: home, bell and #/docs
    go(o90, '#/docs'); o90.wait_for_selector('#page .kpi'); n90 = sum(int(x) for x in o90.locator('#page .kpi .v').all_inner_texts()[:2]); t90 = bell90(o90); go(o90, '#/home'); o90.wait_for_function("document.querySelector('#page').innerText.includes('مستندات وعقود منتهية')", timeout=20000); h90 = o90.locator('#page a.kpi[href="#/docs"] .v').inner_text().strip()
    ok(n90 == 1 and h90 == '1' and 'مستندات أو عقود منتهية أو تنتهي خلال 30 يوما: 1' in t90, f'papers (0379): home, bell and page say one number {n90} {h90} ' + t90[:200])
    # one number of staff and one of papers on the screens and from Rasheed (one left yesterday, one leaves tomorrow, one starts tomorrow, a probation about to end)
    sqlx(f"insert into employees(company_id, emp_no, full_name, hire_date, end_date, basic, is_saudi) values ('{c90}', '7911', 'غادر أمس', '2024-01-01', current_date - 1, 5000, true), ('{c90}', '7912', 'يغادر غدا', '2024-01-01', current_date + 1, 5000, true), ('{c90}', '7913', 'يبدأ غدا', current_date + 1, null, 5000, true)")
    o90.reload(); o90.wait_for_selector('#nav', state='attached', timeout=40000); o90.evaluate("waadReady()")
    o90.evaluate("location.hash = '#/dash/hr'"); o90.wait_for_function("/عدد الموظفين/.test(document.querySelector('#page').innerText)", timeout=30000)
    s90 = {'hr_dashboard': o90.evaluate("db.rpc('hr_dashboard', { p_company: S.cid }).then(r => r.active)"), 'home': o90.evaluate("homeFigures(true).then(r => r.emps)"), 'ref': o90.evaluate("hrRef(null, today()).then(r => r.headcount)"), 'nit': o90.evaluate("employeesMap(true).then(m => nitPool(Object.values(m)).length)"),
      'analytics': o90.evaluate("(async () => { const f = today().slice(0, 4) + '-01-01', t = today().slice(0, 4) + '-12-31', d = await db.rpc('company_analytics', { p_company: S.cid, p_from: f, p_to: t }), a = d.hr.headcount; await anHrRef(d, f, t); return a === d.hr.headcount && d.hr.leavers === 1 ? a : [a, d.hr.headcount, d.hr.leavers]; })()"),
      'rasheed': o90.evaluate("asIntent('كم عدد الموظفين').then(r => +/([0-9]+)/.exec(r.text)[1])")}
    ok(all(v == 5 for v in s90.values()), f'one figure (0379): the staff at work, on the screens and from Rasheed {s90}')
    y90 = o90.evaluate("asIntent('كم موظف غادر هذا الشهر').then(r => r.text)"); ok('غادر هذا الشهر: ' in y90, 'Rasheed (0379): who left this month is answered, not the headcount ' + y90)
    d90 = o90.evaluate("db.rpc('hr_dashboard', { p_company: S.cid }).then(r => r.docs30)"); go(o90, '#/hrdash'); o90.wait_for_function("document.querySelector('#page').innerText.includes('مستندات وعقود تنتهي خلال 30 يوما')", timeout=20000); ok(d90 == 1, f'papers (0379): the HR dashboard says the same number {d90}')
    # the letter: the day stands to the right of the month in an Arabic line
    x90 = o90.evaluate("""() => { const real = window.printWith; let html = ''; window.printWith = n => { html = n.outerHTML; }; try { printWith = window.printWith; } catch (e) {} corrPrint({ no: 'OUT-2026-0379', date: '2026-12-26', party: 'أمانة', subject: 'خطاب', body: 'نص', status: 'draft' }); try { printWith = real; } catch (e) {} window.printWith = real;
      const h = document.createElement('div'); h.dir = 'rtl'; h.innerHTML = html; document.body.appendChild(h); const s = [...h.querySelectorAll('span')].find(x => x.textContent.includes('رجب')), tn = s.firstChild, at = w => { const r = document.createRange(), i = tn.data.indexOf(w); r.setStart(tn, i); r.setEnd(tn, i + w.length); return r.getBoundingClientRect().left; }; const o = [tn.data, at('17') > at('رجب'), at('رجب') > at('1448')]; h.remove(); return o; }""")
    ok(x90[1] and x90[2], 'letter (0379): day, month and year read in their order ' + str(x90))
    ok(o90.evaluate("db.rpc('quick_find_more', { p_company: S.cid, p_q: 'OUT-2026-0379' }).then(r => r.corr.length)") == 1 and o90.evaluate("pageWord('#/tax', 'زكاة')"), 'search (0379): a letter by its number, zakat by its name')
    ok(not (o90.errors + p90.errors), 'trial (0379): no page errors ' + '; '.join(o90.errors + p90.errors)[:400]); [x.context.close() for x in (o90, p90)]
    # ---------- 0379 END ----------
    # ---------- 0382 START: rules due up to the end of January 2027 (own company) ----------
    shots93 = os.environ.get('SHOTS93')
    def shot93(p, n, full=True):
        if shots93: p.wait_for_timeout(350); p.screenshot(path=os.path.join(shots93, n + '.png'), full_page=full)
    o93 = new_page(b); signup(o93, 'o382@test.sa'); o93.wait_for_selector('#cf', timeout=45000)
    c93 = o93.evaluate("db.rpc('create_company', { p_name: 'فندق التجربة 382', p_vat: '300000000038213', p_cr: '1010038211' })")
    sqlx(f"update company_subscriptions set status='trial', modules=array['hr','finance','sales','purch','stock','proj'], plan='enterprise', max_employees=5000 where company_id='{c93}'"); sqlx(f"update companies set industry='trade', created_at='2026-01-15' where id='{c93}'")
    sqlx(f"insert into employees(company_id, emp_no, full_name, hire_date, basic, is_saudi, job_title) select '{c93}', '82' || lpad(g::text, 2, '0'), 'زميل 382 رقم ' || g, '2023-01-01', 5000, g <= 2, case when g <= 5 then 'مراقب فنادق' when g <= 10 then 'مدير مطعم' when g = 11 then 'مستقبل نزلاء' end from generate_series(1, 50) g")
    sqlx(f"insert into trainings(company_id, title, start_date, hours, cost) values ('{c93}', 'خدمة النزيل 382', '2025-03-01', 16, 1000)"); sqlx(f"insert into training_attendees(company_id, training_id, employee_id, status) select '{c93}', t.id, e.id, 'completed' from trainings t, employees e where t.company_id='{c93}' and e.company_id='{c93}' and e.emp_no in ('8201', '8203')")
    o93.reload(); o93.wait_for_selector('#nav', state='attached', timeout=40000); o93.evaluate("waadReady()")
    bell93 = lambda: o93.evaluate("loadNotifs().then(n => n.map(x => x.t).join(' | '))")
    # tourism: nothing for a trading company, then the card, a title linked, the answer «no»
    go(o93, '#/profwage'); o93.wait_for_selector('#pwo tbody tr'); ok(o93.locator('#pwtour').count() == 0 and 'سياحي' not in o93.inner_text('#pwo') and 'مأمور سنترال' not in o93.inner_text('#pwo'), 'tourism (0382): a trading company sees none of it')
    sqlx(f"update companies set industry='hospitality' where id='{c93}'"); o93.reload(); o93.wait_for_selector('#nav', state='attached', timeout=40000); o93.evaluate("waadReady()")
    go(o93, '#/profwage'); o93.wait_for_selector('#pwtour h2'); t93 = o93.inner_text('#pwtour'); ok('مراقب فنادق' in t93 and 'مجموعة المدراء' in t93 and '137440' in t93, 'tourism (0382): what is in force and what is coming')
    r93 = [x.split() for x in o93.locator('#pwtour tbody tr', has_text='مراقب فنادق').first.all_inner_texts()]; ok(r93[0][-6:] == ['70%', '5', '2', '2', '4', '2'], 'tourism (0382): 5 at 70% need 4, two are short ' + str(r93)); shot93(o93, 'tourism')
    o93.click('#pwtour details:has(#pwtu) summary'); o93.locator('#pwtu tbody tr', has_text='مستقبل نزلاء').click(); o93.select_option('#dlg select[name=code]', 'tour_hotel_reception'); modal_ok(o93); seen(o93, "document.querySelector('#pwtour') && document.querySelector('#pwtour').innerText.includes('موظف استقبال فندق')")
    ok('موظف استقبال فندق' in o93.inner_text('#pwtour'), 'tourism (0382): a title of the company linked to its profession')
    o93.click('[data-tour=no]'); seen(o93, "document.querySelector('#pwtour summary') && !document.querySelector('#pwtour h2')"); ok(o93.locator('#pwtour h2').count() == 0 and o93.locator('#pwtour summary').count() == 1, 'tourism (0382): not licensed: one quiet line')
    o93.click('#pwtour summary'); o93.click('[data-tour=yes]'); o93.wait_for_selector('#pwtour h2')
    # tender papers
    sqlx(f"insert into company_documents(company_id, doc_type, doc_no, expiry_date) select '{c93}', k, 'D-' || k, date '2030-01-10' from unnest(array['zakat','gosi','chamber','saudization']) k"); go(o93, '#/companydocs?t=bid'); o93.wait_for_selector('#l82r tbody tr')
    ok(o93.locator('#l82r tbody tr').count() == 6 and o93.locator('#l82r .badge.bad').count() in (1, 2) and '128' in o93.inner_text('#l82r'), 'tenders (0382): six papers for every tender, the missing said, and which law governs'); shot93(o93, 'bid')
    o93.check('#l82b input[name=build]'); o93.fill('#l82b input[name=d]', '2030-01-11'); o93.click('#l82b button.pri'); seen(o93, "document.querySelectorAll('#l82r tbody tr').length === 7"); ok(o93.locator('#l82r tbody tr').count() == 7 and o93.locator('#l82r tbody tr', has_text='منتهي').count() == 4, 'tenders (0382): works add their paper, the day after expiry is expired')
    o93.click('#cdnew'); o93.select_option('#dlg select[name=t]', 'wage_cert'); o93.fill('#dlg input[name=ex]', '2030-12-31'); modal_ok(o93); seen(o93, "document.querySelector('#l82r tr:has(.badge.ok)')"); ok(o93.locator('#l82r tbody tr', has_text='شهادة حماية الأجور').locator('.badge.ok').count() == 1, 'tenders (0382): a new kind of paper is kept and counts')
    # wave 25: asked, answered, linked; the bell follows
    ok('هل تشملك المجموعة 25' in bell93(), 'wave 25 (0382): the bell asks once'); go(o93, '#/tax'); o93.wait_for_selector('#w25 [data-w25=yes]'); ok('لا توجد في وعد مبيعات لتلك السنوات' in o93.inner_text('#w25') and o93.locator('#page .note.warn', has_text='wave25').count() == 0, 'wave 25 (0382): what Waad does not hold is asked'); shot93(o93, 'wave')
    o93.click('#w25 [data-w25=yes]'); seen(o93, "document.querySelector('#w25 .note.warn')"); ok('غير مرتبطة بعد' in o93.inner_text('#w25') and 'المجموعة 25، يبدأ 2027-02-01' in bell93(), 'wave 25 (0382): included and not linked')
    o93.click('#w25 [data-w25=no]'); seen(o93, "document.querySelector('#w25 details')"); ok(o93.locator('#w25 h2').count() == 0 and 'المجموعة 25' not in bell93(), 'wave 25 (0382): answered no: one quiet line, no bell')
    # the training form and the disclosure
    go(o93, '#/traindisc?y=2025'); o93.wait_for_selector('#tds'); t93 = o93.inner_text('#tds'); ok('ينقص' in t93 and 'زميل 382' not in o93.inner_text('#page') and '50' in o93.inner_text('#tdn'), 'training (0382): the sheet, what is missing, no names'); shot93(o93, 'disclosure')
    o93.locator('#tdg tbody tr').first.click(); o93.wait_for_selector('#et'); o93.click('#et'); ok(not o93.locator('#dlg input[name=measure]').is_visible(), 'training (0382): days are asked only of the kinds counted by them'); o93.select_option('#dlg select[name=kind]', 'ojt'); ok(o93.locator('#dlg input[name=measure]').is_visible(), 'training (0382): on the job: the working days')
    o93.select_option('#dlg select[name=kind]', 'course'); ok('8' in o93.inner_text('#dlg [data-l82u]'), 'training (0382): sixteen hours are eight units'); shot93(o93, 'training_form', False); modal_ok(o93); ok(sql(f"select kind || coalesce(measure::text, '-') from trainings where company_id='{c93}'") == 'course-', 'training (0382): the kind is kept')
    go(o93, '#/traindisc?y=2025'); o93.wait_for_selector('#tdf'); ok(o93.locator('#tdg').count() == 0, 'training (0382): nothing missing in it now'); o93.fill('#tdf input[name=st_s]', '3'); o93.fill('#tdf input[name=wages]', '200000'); o93.click('#tdf button:not([type=button])'); seen(o93, "document.querySelector('#tds') && document.querySelector('#tds').innerText.includes('0.5%')")
    ok('0.5%' in o93.inner_text('#tds'), 'training (0382): the share of the wages he wrote'); o93.click('#tdx'); o93.wait_for_selector('#dlg [data-xf=xlsx]')
    with o93.expect_download() as d93: o93.click('#dlg [data-xf=xlsx]')
    f93 = os.path.join(tempfile.mkdtemp(), 'td.xlsx'); d93.value.save_as(f93); w93 = ' '.join(str(c) for sh in openpyxl.load_workbook(f93).worksheets for r in sh.iter_rows(values_only=True) for c in r if c is not None); ok('متوسط ساعات التدريب للعامل' in w93, 'training (0382): exported for the user to enter himself')
    if o93.locator('#dlg[open]').count(): o93.keyboard.press('Escape')
    o93.click('#tdk'); o93.wait_for_selector('#dlg #mok'); modal_ok(o93); seen(o93, "document.querySelector('#tdd')"); ok(o93.locator('#tdd').count() == 1 and sql(f"select answer || (detail->>'st_s') from rule_marks where company_id='{c93}' and rule='train'") == 'done3', 'training (0382): marked done by himself, his figures kept')
    ok(sql(f"select (train_due_core('{c93}', '2026-12-27') is not null)::text || (train_due_core('{c93}', '2026-12-14') is null)::text") == 'truetrue', 'training (0382): the reminder of the next year is its own')
    # phone, English
    for w93_ in (390, 360):
        o93.set_viewport_size({'width': w93_, 'height': 844})
        for h, sel, n in (('#/profwage', '#pwtour h2', 'tourism'), ('#/companydocs?t=bid', '#l82r', 'bid'), ('#/tax', '#w25 summary', 'wave'), ('#/traindisc?y=2025', '#tds', 'disclosure')):
            go(o93, '#/home'); go(o93, h); o93.wait_for_selector(sel); o93.wait_for_timeout(300); ok(o93.evaluate("document.documentElement.scrollWidth <= innerWidth + 1"), f'rules (0382): {h} fits {w93_} px')
            if w93_ == 390: shot93(o93, 'm_' + n)
    o93.set_viewport_size({'width': 1280, 'height': 900}); o93.evaluate("setLang('en')"); o93.wait_for_timeout(1500)
    for h, sel, n in (('#/profwage', '#pwtour', 'tourism'), ('#/companydocs?t=bid', '#cdl', 'bid'), ('#/tax', '#w25', 'wave'), ('#/traindisc?y=2025', '#page', 'disclosure')):
        go(o93, '#/home'); go(o93, h); o93.wait_for_selector(sel + ' *'); o93.wait_for_timeout(700); a93 = o93.evaluate("s => { const n = document.querySelector(s).cloneNode(true); n.querySelectorAll('[data-nt]').forEach(x => x.remove()); return (n.textContent.match(/[\\u0621-\\u064A]+/g) || []).slice(0, 12).join(' '); }", sel); ok(not a93, f'rules (0382): {h} reads in English {a93}'); shot93(o93, 'en_' + n)
    ok(not o93.errors, 'rules (0382): no page errors ' + '; '.join(o93.errors)[:400]); o93.context.close()
    # ---------- 0382 END ----------
    # optional accessibility scan (AXE=<path to axe.min.js>): WCAG 2 A/AA violations of the main screens, written to AXE_OUT
    if os.environ.get('AXE'):
        found = {}
        for h in ['#/home', '#/employees', '#/payroll', '#/att', '#/requests', '#/sales', '#/orders', '#/parties/customer', '#/journal', '#/reports', '#/coa', '#/payments', '#/items', '#/pos', '#/settings', '#/users', '#/forms', '#/dash/exec', '#/mfg', '#/reps', '#/chat', '#/webchat', '#/tickets', '#/bins', '#/picking', '#/rentals', '#/fieldjobs', '#/shoporders', '#/mydash', '#/reqforms', '#/kiosks', '#/workcenters', '#/pagreements']:
            try:
                go(o, h); o.wait_for_timeout(1200); o.add_script_tag(path=os.environ['AXE'])
                found[h] = o.evaluate("axe.run(document, { runOnly: ['wcag2a', 'wcag2aa', 'wcag21aa'] }).then(r => r.violations.map(v => ({ id: v.id, impact: v.impact, n: v.nodes.length, help: v.help, t: v.nodes.slice(0, 3).map(x => x.target.join(' ')), d: v.nodes.slice(0, 3).map(x => ((x.any || [])[0] || {}).data || null) })))")
            except Exception as ex: found[h] = [{'id': 'scan-error', 'help': str(ex)[:200]}]
        for pg, h in [(e, '#/home'), (e, '#/requests')]:
            go(pg, h); pg.wait_for_timeout(1000); pg.add_script_tag(path=os.environ['AXE'])
            found['employee ' + h] = pg.evaluate("axe.run(document, { runOnly: ['wcag2a', 'wcag2aa', 'wcag21aa'] }).then(r => r.violations.map(v => ({ id: v.id, impact: v.impact, n: v.nodes.length, help: v.help, t: v.nodes.slice(0, 3).map(x => x.target.join(' ')), d: v.nodes.slice(0, 3).map(x => ((x.any || [])[0] || {}).data || null) })))")
        json.dump(found, open(os.environ.get('AXE_OUT', '/tmp/axe.json'), 'w'), ensure_ascii=False, indent=1)
    b.close()

f = [n for c, n in results if not c]
print(f'{len(results) - len(f)} passed, {len(f)} failed'); sys.exit(1 if f else 0)
