#!/usr/bin/env python3
"""Opens screens as real people in a real browser and writes down: errors, refused calls, time until usable, empty pages, odd numbers, English words in Arabic
screens, words of another company, a page wider than the phone. Also records the calls each screen makes (for load.js).
Usage: crawl.py --co c060,c008 [--roles owner,hr] [--phone] [--routes all|main|'#/a,#/b'] [--record] [--out NAME] [--admin] [--shots]"""
import argparse, base64, json, os, re, statistics, subprocess, sys, time, urllib.request
from playwright.sync_api import sync_playwright
ap = argparse.ArgumentParser(); ap.add_argument('--co', default='c060,c008'); ap.add_argument('--roles', default=''); ap.add_argument('--phone', action='store_true'); ap.add_argument('--routes', default='all'); ap.add_argument('--record', action='store_true'); ap.add_argument('--out', default='crawl'); ap.add_argument('--admin', action='store_true'); ap.add_argument('--shots', action='store_true'); ap.add_argument('--lang', default='ar'); A = ap.parse_args()
S10 = os.environ['S10']; HTTP = os.environ.get('HTTP', '54601'); BASE = f'http://127.0.0.1:{HTTP}'; PGP = os.environ.get('PGP', '55601')
def sql(q): return subprocess.run(['psql', '-X', '-q', '-At', '-h', '/tmp', '-p', PGP, '-U', 'postgres', '-c', q], capture_output=True, text=True).stdout.strip()
W = {c['k']: c for c in json.load(open(S10 + '/world.json'))['companies']}
def roles(n): return {**dict(owner=1, admin=2, hr=3, finance=4, accountant=5, sales=6), **(dict(storekeeper=7, purchasing=8, manager=9) if n >= 25 else dict(manager=7)), **(dict(hr_branch=n - 1, fin_branch=n - 2, itadmin=n - 3) if n >= 60 else {}), 'employee': 17 if n >= 25 else 8}
MAIN = {'owner': '#/home #/dash #/reports #/employees #/approvals #/analytics #/payroll #/reportto', 'admin': '#/home #/approvals #/employees #/settings #/users', 'hr': '#/home #/employees #/att #/approvals #/payroll #/leavebal #/leavecal', 'finance': '#/home #/sales #/purchases #/journal #/books #/payroll #/tax #/subledger', 'accountant': '#/home #/sales #/purchases #/journal #/payments',
        'sales': '#/home #/pos #/sales #/quotes #/crm #/parties/customer', 'storekeeper': '#/home #/warehouses #/items #/transfers', 'purchasing': '#/home #/purchases #/porders #/parties/supplier', 'manager': '#/home #/approvals #/deptwork #/chat #/myteam', 'employee': '#/home #/profile #/mywork #/chat #/payslips #/myleave'}
OKEN = re.compile(r'^(pdf|excel|xlsx?|csv|json|xml|api|zatca|iban|sar|vat|gosi|qr|url|https?|www|com|test|waad|word|png|jpe?g|wps|sso|otp|totp|gps|kpi|okr|sku|usd|eur|aed|ifrs|swot|crm|erp|pos|sms|whatsapp|email|google|microsoft|outlook|gmail|apple|android|iphone|ios|chrome|safari|id|ok|b2b|b2c|smtp|imap|ip|mrp|rfq|rfid|nfc|zoom|teams|slack|hr|it|cv|ai|bi|pdpl|iso|coso|cobit|itil|haccp|fifo|lifo|abc|raci|dcf|npv|irr|ebitda|xbrl|ubl|csid|csr|prj|inv|bil|tkt|mat|lead|cmp|trf|[a-z]{1,3})$', re.I)
def bad_number(t): return sorted({m.group(0)[:40] for m in re.finditer(r'\bNaN\b|\bundefined\b|\bnull\b|Infinity|\[object |Invalid Date|\d+\.\d{5,}', t)})
res = dict(part='crawl', pages=[], errors=[], logins=[]); calls = {}; UID = {}
def settle(p, limit=20):
    t = time.time(); quiet = .3
    while time.time() - t < limit:
        p.wait_for_timeout(40)
        if not p.open_req and time.time() - p.last_req > quiet and not p.evaluate("(document.querySelector('#page') || document.body).innerText.trim().startsWith('جاري التحميل')"): break
    return max(0, max(p.last_req, t) - t), time.time() - t >= limit
def newpage(b, uid, email, cid, phone, app='/waad-app.html'):
    c = b.new_context(bypass_csp=True, viewport=dict(width=390, height=844) if phone else dict(width=1280, height=900), is_mobile=phone, has_touch=phone, locale='ar-SA', timezone_id='Asia/Riyadh', geolocation=dict(latitude=24.7743, longitude=46.7386), permissions=['geolocation'], service_workers='block')
    tok = 'mock.' + base64.urlsafe_b64encode(json.dumps(dict(sub=uid, email=email, role='authenticated', aal='aal1')).encode()).decode().rstrip('=') + '.sig'
    ses = dict(access_token=tok, refresh_token='x', expires_at=int(time.time() * 1000) + 6 * 3600000, user=dict(id=uid, email=email))
    c.add_init_script("window.WAAD_CONFIG={url:'%s',key:'test-publishable-key',termsGate:false};if(!localStorage.getItem('waad.session')){localStorage.setItem('waad.session',JSON.stringify(%s));localStorage.setItem('waad.act',JSON.stringify(Date.now()));localStorage.setItem('waad.navfull','true');localStorage.setItem('waad.lang',JSON.stringify('%s'));%s}" % (BASE, json.dumps(ses), A.lang, f"localStorage.setItem('waad.cid',JSON.stringify('{cid}'));" if cid else ''))
    c.route(re.compile(r'https?://(?!127\.0\.0\.1|localhost)'), lambda r: r.abort()); p = c.new_page(); p.errs = []; p.bad = []; p.reqs = []; p.open_req = set(); p.last_req = time.time()
    p.on('pageerror', lambda e: p.errs.append(str(e)[:300])); p.on('console', lambda m: m.type == 'error' and 'Failed to load resource' not in m.text and 'ERR_FAILED' not in m.text and p.errs.append(m.text[:300]))
    p.on('dialog', lambda d: d.dismiss())
    def on(r): 
        p.open_req.add(r); p.last_req = time.time()
        if '/rest/v1/' in r.url: p.reqs.append([r.method, r.url[len(BASE):], r.post_data])
    def off(r): p.open_req.discard(r); p.last_req = time.time()
    p.on('request', on); p.on('requestfinished', off); p.on('requestfailed', off); p.on('response', lambda r: r.status >= 400 and p.bad.append(f'{r.status} {r.request.method} {r.url[len(BASE):][:150]} ' + (r.text()[:160] if '/rest/' in r.url else '')))
    t = time.time(); p.goto(BASE + app); settle(p); p.boot = time.time() - t; return c, p
def look(p, who, route, others):
    p.errs.clear(); p.bad.clear(); p.reqs.clear(); p.last_req = time.time(); t = time.time()
    p.evaluate('h => { location.hash = h }', route); secs, late = settle(p)
    d = p.evaluate("""() => { const el = document.querySelector('#page') || document.body, t = el.innerText.trim(), h = location.hash; return { t: t.slice(0, 60000), n: t.length, h, wide: document.documentElement.scrollWidth - innerWidth, btn: el.querySelectorAll('button,a.btn').length, raw: /\\$\\{|<\\/?(div|span)/.test(t) } }""")
    t = d['t']; closed = bool(re.search(r'غير مصرح|لا تملك صلاحية|ليست ضمن صلاحي|غير متاح(ة)? لدورك|ليس لديك صلاحية|في باقة «|غير مشمول', t[:600])); eng = sorted({w for w in re.findall(r'[A-Za-z][A-Za-z]{2,}', re.sub(r'\S+@\S+|https?://\S+|\b[A-Z]{2,4}-?\d+\S*|Staff c\d+ \d+|[A-Za-z]+\d\S*', ' ', t)) if not OKEN.match(w)})[:12] if A.lang == 'ar' else []
    base = lambda h: h.split('?')[0].split('/')[1] if '/' in h else h
    r = dict(who=who, route=route, at=d['h'], moved=base(d['h']) != base(route), secs=round(secs, 2), late=late, n=d['n'], closed=closed, empty=d['n'] < 25, wide=d['wide'] if A.phone and d['wide'] > 2 else 0, nums=bad_number(t), eng=eng, other=[o for o in others if o in t], errs=list(p.errs)[:4], bad=[b for b in p.bad][:4], calls=len(p.reqs), raw=d['raw'])
    if os.environ.get('SHOT') or A.shots and (r['errs'] or r['empty'] or r['nums'] or r['other'] or r['late']): os.makedirs(S10 + '/shots', exist_ok=True); p.screenshot(path=f"{S10}/shots/{A.out}-{who.replace(':', '-')}-{route[2:].replace('/', '_')}.png")
    return r, list(p.reqs)
with sync_playwright() as pw:
    b = pw.chromium.launch(executable_path=os.environ.get('CHROME_PATH')); t0 = time.time()
    if A.admin:
        uid = sql("select md5('s10platform')::uuid"); c, p = newpage(b, uid, 'platform@s10.test', None, A.phone, '/waad-admin.html'); rs = ['#/' + k for k in p.evaluate('PTABS.map(t => t[0])')] + [f"#/company/{W[k]['id']}{t}" for k in ('c802', 'c008') for t in ('', '/money', '/care', '/log', '/data')]
        for r in rs: x, q = look(p, 'platform:admin', r, []); res['pages'].append(x)
        c.close()
    else:
        for k in A.co.split(','):
            co = W[k]; others = [c['brand'] for c in W.values() if c['k'] != k]; rl = roles(co['n'])
            for role in (A.roles.split(',') if A.roles else rl):
                if role not in rl: continue
                uid = sql(f"select u.id from auth.users u join members m on m.user_id = u.id where u.id = s10.u('{k}', {rl[role]}) limit 1"); email = sql(f"select email from auth.users where id = s10.u('{k}', {rl[role]})")
                if not uid: continue
                ok = [o for o in others if not (k in ('c802', 'c309') and o == W['g' + k[1:]]['brand'])]; c, p = newpage(b, uid, email, co['id'], A.phone); who = k + ':' + role; UID[who] = uid; res['logins'].append([who, round(p.boot, 2)])
                if A.record: calls[who] = {'boot': [list(x) for x in p.reqs]}
                if p.errs: res['errors'].append([who, 'boot', p.errs[:3]])
                rs = p.evaluate('Object.keys(VIEWS)') if A.routes == 'all' else (MAIN.get(role, '#/home').split() if A.routes == 'main' else A.routes.split(','))
                for i, r in enumerate(rs):
                    try: x, q = look(p, who, r, ok); res['pages'].append(x)
                    except Exception as e: res['errors'].append([who, r, str(e)[:300]]); c.close(); c, p = newpage(b, uid, email, co['id'], A.phone); continue
                    if A.record: calls[who][r] = q
                c.close(); mine = [x for x in res['pages'] if x['who'] == who]
                print(who, 'phone' if A.phone else 'desktop', len(mine), 'pages,', sum(x['moved'] for x in mine), 'sent elsewhere,', sum(x['closed'] for x in mine), 'closed to him,', sum(bool(x['errs']) for x in mine), 'with errors,', sum(x['empty'] for x in mine), 'empty,', sum(bool(x['nums']) for x in mine), 'odd numbers,', sum(bool(x['other']) for x in mine), 'foreign words, median', statistics.median([x['secs'] for x in mine] or [0]), 's', flush=True)
    b.close(); res['secs'] = round(time.time() - t0)
json.dump(res, open(f'{S10}/out/{A.out}.json', 'w'), ensure_ascii=False, indent=1)
if A.record:
    f = S10 + '/roles.json'; old = json.load(open(f)) if os.path.exists(f) else {}; json.dump({**old, **UID}, open(f, 'w'))
if A.record: json.dump(calls, open(f'{S10}/out/{A.out}-calls.json', 'w'), ensure_ascii=False)
P = res['pages']; s = sorted(x['secs'] for x in P) or [0]
print(json.dumps(dict(pages=len(P), really_seen=sum(not x['moved'] and not x['closed'] for x in P), sent_elsewhere=sum(x['moved'] for x in P), closed=sum(x['closed'] for x in P), errors=sum(bool(x['errs']) for x in P), refused_calls=sum(bool(x['bad']) for x in P), empty=sum(x['empty'] for x in P), odd=sum(bool(x['nums']) for x in P), english=sum(bool(x['eng']) for x in P), foreign=sum(bool(x['other']) for x in P), wide=sum(x['wide'] > 0 for x in P), p50=s[len(s) // 2], p95=s[int(len(s) * .95)], max=s[-1], secs=res['secs'])))
