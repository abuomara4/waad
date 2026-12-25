#!/usr/bin/env python3
"""Waad on its own domain (and its own e-mail) in one command. The owner's guide: docs/GO_LIVE.md.

  python3 tools/go_live.py --domain waad.sa --dry-run          # show what would change, touch nothing
  python3 tools/go_live.py --domain waad.sa --email info@waad.sa --phone 9665XXXXXXXX --mail-from no-reply@waad.sa
  python3 tools/go_live.py --data-in-ksa --ksa-provider-ar «…» --ksa-provider-en «…» --ksa-region-ar «…» --ksa-region-en «…» \\
                           --ksa-provider-url https://… [--supabase-url https://… --supabase-key …]   # later: the data inside the Kingdom

What it does: updates config/site.json (the one source of truth, tools/siteconf.py), rewrites the addresses in the hand-kept texts
(Supabase sign-in e-mail templates, the e-mail signature, SSO and sales notes), rebuilds the system and the website (canonical, og,
sitemap, robots, llms.txt, security.txt, CSP, the Turnstile host list), checks that no page still points to the old address, and
prints the steps only the owner can do. --layout paths (default: https://DOMAIN/, /app/, /admin/, one GitHub Pages site) or subdomains
(www. / app. / admin.: needs a host per subdomain). --check runs the website's browser check (site/tests/site_check.py) too.
Nothing is committed or pushed: review with «git diff», run the tests (CLAUDE.md), then commit and push."""
import argparse, datetime, filecmp, json, os, re, shutil, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)
TEXTS = ['docs/auth-emails/confirm-signup.html', 'docs/auth-emails/reset-password.html', 'docs/auth-emails/magic-link.html',
         'docs/auth-emails/change-email.html', 'docs/auth-emails/invite.html', 'docs/email-signature.html', 'docs/SSO.md', 'docs/SALES_KIT.md',
         'site/chat.html', 'site/shop.html', 'site/lead.html']   # the last three: standalone pages for companies' own websites (their database address and CSP)
# what a dry run copies (the builds' inputs; not git history, videos, store-app builds or private folders)
COPY = ['index.html', 'config', 'tools', 'app', 'site', 'docs', 'supabase', 'mobile', '.github']
COPY_SKIP = shutil.ignore_patterns('.git', 'node_modules', '*.mp4', '__pycache__', '*.aab', '*.apk', '*.keystore', '*.jks', '.temp')


def sc_mod(root):
    sys.path.insert(0, os.path.join(root, 'tools'))
    import importlib, siteconf
    importlib.reload(siteconf)
    sys.path.pop(0)
    return siteconf


def new_config(old, a, today):
    c = dict(old)
    if a.domain:
        d = re.sub(r'^https?://', '', a.domain.strip().lower()).strip('/')
        if d.startswith('www.'): d = d[4:]
        if not re.fullmatch(r'[a-z0-9-]+(\.[a-z0-9-]+)+', d) or d.endswith('github.io'): sys.exit('--domain: your own domain, e.g. waad.sa')
        if a.layout == 'subdomains':
            c.update(site_url='https://www.%s/' % d, app_url='https://app.%s/' % d, admin_url='https://admin.%s/' % d, custom_domain='www.' + d)
        else:
            c.update(site_url='https://%s/' % d, app_url='https://%s/app/' % d, admin_url='https://%s/admin/' % d, custom_domain=d)
        c.update(layout=a.layout, pages_root='site')
        new_hosts = {re.sub(r'^https://([^/]+)/.*$', r'\1', c[k]) for k in ('site_url', 'app_url', 'admin_url')}
        old_host = re.sub(r'^https://([^/]+)/.*$', r'\1', old['site_url'])
        c['legacy_hosts'] = [h for h in list(old['legacy_hosts']) + [old_host] if h not in new_hosts and h not in old['extra_hosts']]
        c['legacy_hosts'] = list(dict.fromkeys(c['legacy_hosts']))
    if a.email: c['contact_email'] = a.email.strip()
    if a.phone:
        p = re.sub(r'\D', '', a.phone)
        p = p[2:] if p.startswith('00966') else p
        p = '966' + p[1:] if p.startswith('05') else '966' + p if re.fullmatch(r'5\d{8}', p) else p
        c['contact_phone'] = p
    if a.mail_from is not None: c['mail_from'] = a.mail_from.strip()
    if getattr(a, 'supabase_url', None): c['supabase_url'] = a.supabase_url.strip().rstrip('/')
    if getattr(a, 'supabase_key', None): c['supabase_key'] = a.supabase_key.strip()
    if getattr(a, 'login_captcha_key', None) is not None: c['login_captcha_key'] = a.login_captcha_key.strip()   # '' = off again
    if a.data_in_ksa:
        for k in ('ksa_provider_ar', 'ksa_provider_en', 'ksa_region_ar', 'ksa_region_en', 'ksa_provider_url'):
            v = getattr(a, k)
            if v: c[k] = v.strip()
        c['data_in_ksa'] = True
        if not c['terms_version_ksa']:   # a new version of the privacy policy and terms: everyone accepts again
            y, m = today.year, today.month
            cur = '%04d-%02d' % (y, m)
            c['terms_version_ksa'] = cur if cur > '2027-02' else '2027-03'
            c['terms_date_ksa'] = today.isoformat()
    return c


def rewrite_texts(root, old, new):
    """the hand-kept texts that carry the addresses (pasted into Supabase or mail apps): old values → new values"""
    pairs = [(old['app_url'], new['app_url']), (old['admin_url'], new['admin_url']), (old['site_url'], new['site_url']),
             (old['site_hostpath'], new['site_hostpath']), (old['contact_email'], new['contact_email']),
             (old['phone_intl'], new['phone_intl']), (old['phone_local'], new['phone_local']), (old['contact_phone'], new['contact_phone']),
             (old['phone0'], new['phone0']), (old['supabase_url'], new['supabase_url']), (old['supabase_key'], new['supabase_key'])]
    pairs = [(o, n) for o, n in pairs if o != n]
    changed = []
    for rel in TEXTS:
        p = os.path.join(root, rel)
        if not os.path.exists(p): continue
        t = s = open(p, encoding='utf-8').read()
        for o, n in pairs: t = t.replace(o, n)
        if t != s: open(p, 'w', encoding='utf-8').write(t); changed.append(rel)
    return changed


def run(root, *cmd):
    r = subprocess.run([sys.executable] + list(cmd), cwd=root, capture_output=True, text=True)
    if r.returncode: sys.exit('failed: %s\n%s%s' % (' '.join(cmd), r.stdout[-2000:], r.stderr[-2000:]))
    return r.stdout


BUILT = ['app/waad-app.html', 'app/waad-admin.html', 'app/waad-demo.html']


def built_pages(root):
    s = os.path.join(root, 'site')
    out = [os.path.join(s, f) for f in os.listdir(s) if f.endswith(('.html', '.xml', '.txt'))]
    for sub in ('en', 'ur', 'hi', 'tl', 'bn', 'zh', '.well-known'):   # site/app, site/admin, site/demo: copies of app/waad-*.html made by CI
        d = os.path.join(s, sub)
        if os.path.isdir(d): out += [os.path.join(d, f) for f in os.listdir(d) if f.endswith(('.html', '.txt'))]
    out += [os.path.join(s, 'assistant.js'), os.path.join(s, 'assistant-kb.js')]
    return [p for p in out if os.path.basename(p) != 'layout.html' and os.path.exists(p)]


def check_addresses(root, old, new):
    """every built page and file uses the new addresses; the old ones remain only where intended (none expected in the build)"""
    bad, n = [], 0
    olds = [o for o in {old['site_url'], old['site_hostpath'] + '/', 'abuomara4.github.io/waad'} if o and old['site_url'] != new['site_url']]
    if old['contact_email'] != new['contact_email']: olds.append(old['contact_email'])
    if old['contact_phone'] != new['contact_phone']: olds += [old['contact_phone'], old['phone_local'], old['phone_intl']]
    if old['supabase_url'] != new['supabase_url']: olds.append(old['supabase_host'])
    for p in built_pages(root) + [os.path.join(root, f) for f in BUILT] + [os.path.join(root, 'supabase/functions/_shared/site_hosts.ts')]:
        if not os.path.exists(p): continue
        t = open(p, encoding='utf-8', errors='replace').read(); n += 1
        for o in olds:
            if o in t: bad.append('%s: %s' % (os.path.relpath(p, root), o))
        if p.endswith('.html') and new['site_url'] != old['site_url']:
            for href in re.findall(r'<link rel="canonical" href="([^"]+)"', t):
                if not href.startswith(new['site_url']): bad.append('%s: canonical %s' % (os.path.relpath(p, root), href))
    sm = open(os.path.join(root, 'site', 'sitemap.xml'), encoding='utf-8').read()
    locs = re.findall(r'<loc>([^<]+)</loc>', sm)
    if any(not u.startswith(new['site_url']) for u in locs): bad.append('sitemap.xml: an address outside %s' % new['site_url'])
    rb = open(os.path.join(root, 'site', 'robots.txt'), encoding='utf-8').read()
    if 'Sitemap: %ssitemap.xml' % new['site_url'] not in rb: bad.append('robots.txt: the sitemap address')
    app = open(os.path.join(root, 'app', 'waad-app.html'), encoding='utf-8').read()
    if "url: '%s'" % new['supabase_url'] not in app or 'connect-src \'self\' https://%s' % new['supabase_host'] not in app: bad.append('app: database address or CSP')
    hosts = open(os.path.join(root, 'supabase/functions/_shared/site_hosts.ts'), encoding='utf-8').read()
    if any('"%s"' % h not in hosts for h in new['hosts']): bad.append('site_hosts.ts: the Turnstile host list')
    return n, len(locs), bad


def owner_steps(old, new):
    d = new['custom_domain']
    s = ['', '=== ما بقي عليك (خطوات خارجية، التفاصيل في docs/GO_LIVE.md) ===']
    if new['site_url'] != old['site_url']:
        s += ['1) راجع التغييرات (git diff)، ثم شغّل الاختبارات وارفع (commit + push). النشر يتم تلقائيا.',
              '2) GitHub ← Settings ← Pages ← Custom domain: %s ثم Save، وبعد ظهور الشهادة فعّل Enforce HTTPS.' % d,
              '   (قبلها في حسابك: Settings ← Pages ← Add a verified domain، وسجل TXT الذي يعطيك إياه GitHub).',
              '3) DNS عند مسجّل النطاق: سجلات A وAAAA لـ GitHub Pages، وCNAME للـ www (القيم في docs/GO_LIVE.md).',
              '4) Supabase ← Authentication ← URL Configuration: Site URL = %s ، وأضف للقائمة %s** و%s**' % (new['app_url'], new['app_url'], new['admin_url']),
              '   ثم الصق قوالب docs/auth-emails من جديد (تغيّرت روابط الشعار والتواصل).',
              '5) Google Cloud (waad-515801) ← OAuth consent/Branding: أضف %s للنطاقات المعتمدة وحدّث روابط الموقع والخصوصية والشروط:' % re.sub(r'^www\.', '', d),
              '   %s ، %s#/privacy ، %s#/terms' % (new['site_url'], new['app_url'], new['app_url']),
              '6) Cloudflare ← Turnstile ← الأداة «Waad law firms» ← Hostnames: أضف %s (القائمة في الكود تحدّثت؛ سر TURNSTILE_HOSTNAMES لم يعد لازما).' % ', '.join(h for h in new['hosts'] if h not in old['hosts']),
              '7) Google Search Console: خاصية Domain لـ %s بالتحقق عبر DNS، ثم أرسل %ssitemap.xml' % (re.sub(r'^www\.', '', d), new['site_url']),
              '8) تطبيقات المتاجر: python3 mobile/setup.py ثم اتبع mobile/README.md.',
              '9) حدّث قسم «Live» في CLAUDE.md بالعناوين الجديدة.']
        if new['layout'] == 'subdomains':
            s += ['!) التقسيم بالنطاقات الفرعية يحتاج استضافة لكل من app. وadmin. (مثلا مشروعان في Cloudflare Pages) — راجع docs/GO_LIVE.md.']
    if new['contact_email'] != old['contact_email'] or new['mail_from'] != old['mail_from']:
        s += ['- البريد: أضف أسرار MAIL_SMTP_HOST وMAIL_SMTP_PORT وMAIL_SMTP_USER وMAIL_SMTP_PASSWORD وMAIL_FROM في GitHub ← Settings ← Secrets ← Actions،',
              '  وأعد ضبط SMTP في Supabase ← Authentication ← SMTP Settings بالقيم نفسها، وحدّث «محتوى الموقع» في لوحة الإدارة (بريد وجوال التواصل).']
    if new['data_in_ksa'] and not old['data_in_ksa']:
        s += ['- البيانات داخل المملكة: هذا الإصدار يغيّر سياسة الخصوصية والشروط (الإصدار %s)، فسيُطلب القبول من جديد.' % new['terms_version_ksa'],
              '  تأكد قبل الرفع أن قاعدة البيانات وتسجيل الدخول والملفات والنسخ الاحتياطية كلها داخل المملكة، وراجع صفحة المشتريات، وارفع site/pages/about.html معه.']
    return s


def apply(root, a, today, quiet=False):
    sc = sc_mod(root)
    old_raw = sc.read(os.path.join(root, 'config', 'site.json'))
    old = sc.derive(old_raw)
    new_raw = new_config(old_raw, a, today)
    bad = sc.problems(new_raw)
    if bad: sys.exit('the new settings are not valid: ' + '; '.join(bad))
    new = sc.derive(new_raw)
    print('config/site.json:')
    for k in sc.KEYS:
        if old_raw[k] != new_raw[k]: print('  %-17s %s  →  %s' % (k, json.dumps(old_raw[k], ensure_ascii=False), json.dumps(new_raw[k], ensure_ascii=False)))
    sc.write(new_raw, os.path.join(root, 'config', 'site.json'))
    for rel in rewrite_texts(root, old, new): print('  texts:', rel)
    print(run(root, 'app/build.py').strip().split('\n')[0])
    run(root, 'site/build.py'); print('built the website')
    if new['data_in_ksa']:
        out = subprocess.run([sys.executable, 'app/i18n/extract.py'], cwd=root, capture_output=True, text=True).stderr.strip()
        print('i18n:', out)
    n, nloc, problems = check_addresses(root, old, new)
    print('address check: %d files, %d sitemap addresses, %d problems' % (n, nloc, len(problems)))
    for p in problems[:20]: print('  PROBLEM', p)
    if a.check:
        r = subprocess.run([sys.executable, 'site/tests/site_check.py'], cwd=root, capture_output=True, text=True)
        print('site check:', (r.stdout.strip().split('\n') or [''])[-1])
        if r.returncode: problems.append('site_check failed')
    if not quiet and not (old_raw['login_captcha_key'] != new_raw['login_captcha_key'] and not (a.domain or a.data_in_ksa)): print('\n'.join(owner_steps(old, new)))
    return problems


def dry_run(a, today):
    tmp = tempfile.mkdtemp(prefix='waad-golive-')
    try:
        for f in COPY:
            src, dst = os.path.join(REPO, f), os.path.join(tmp, f)
            if os.path.isdir(src): shutil.copytree(src, dst, ignore=COPY_SKIP, symlinks=True)
            else: shutil.copy(src, dst)
        print('dry run in a temporary copy (%s); the real tree is not touched' % tmp)
        problems = apply(tmp, a, today)
        # what would change in the real tree
        changed = []
        for d, _, files in os.walk(tmp):
            for f in files:
                p = os.path.join(d, f); rel = os.path.relpath(p, tmp); real = os.path.join(REPO, rel)
                if '__pycache__' in rel: continue
                if not os.path.exists(real) or not filecmp.cmp(p, real, shallow=False): changed.append(rel)
        groups = {}
        for rel in changed:
            g = rel.split('/')[0] + ('/' + rel.split('/')[1] if rel.startswith(('site/', 'app/')) and rel.count('/') > 1 else '')
            groups[g] = groups.get(g, 0) + 1
        print('\nwould change %d files:' % len(changed))
        for g in sorted(groups): print('  %-28s %d' % (g, groups[g]))
        for rel in ('config/site.json',):
            if rel in changed: print(subprocess.run(['diff', '-u', os.path.join(REPO, rel), os.path.join(tmp, rel)], capture_output=True, text=True).stdout)
        return problems, changed, tmp
    finally:
        if not a.keep: shutil.rmtree(tmp, ignore_errors=True)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--domain'); ap.add_argument('--layout', choices=['paths', 'subdomains'], default='paths')
    ap.add_argument('--email', help='the public contact e-mail'); ap.add_argument('--phone', help='the public WhatsApp/phone, 05XXXXXXXX or 9665XXXXXXXX')
    ap.add_argument('--mail-from', help="the sender address of Waad's e-mails ('' = the SMTP login)")
    ap.add_argument('--supabase-url', help='the database project after the move (https://HOST)'); ap.add_argument('--supabase-key', help='its publishable key')
    ap.add_argument('--login-captcha-key', help="Turnstile's public SITE key for the sign-in screens ('' = off); read docs/ops/login-protection.md first")
    ap.add_argument('--data-in-ksa', action='store_true', help='switch the in-Kingdom wording on (only once the data really is inside)')
    for k in ('ksa-provider-ar', 'ksa-provider-en', 'ksa-region-ar', 'ksa-region-en', 'ksa-provider-url'): ap.add_argument('--' + k)
    ap.add_argument('--dry-run', action='store_true'); ap.add_argument('--check', action='store_true', help='also run site/tests/site_check.py')
    ap.add_argument('--keep', action='store_true', help=argparse.SUPPRESS)   # keep the dry run's copy (tests)
    ap.add_argument('--today', help=argparse.SUPPRESS)
    a = ap.parse_args(argv)
    if not (a.domain or a.email or a.phone or a.mail_from is not None or a.data_in_ksa or a.supabase_url or a.supabase_key or a.login_captcha_key is not None):
        ap.error('nothing to change: give --domain, --email, --phone, --mail-from, --supabase-url/--supabase-key, --login-captcha-key or --data-in-ksa')
    today = datetime.date.fromisoformat(a.today) if a.today else datetime.date.today()
    if a.dry_run:
        problems, _, _ = dry_run(a, today)
    else:
        problems = apply(REPO, a, today)
        print('\nnothing was committed: review «git diff», run the tests in CLAUDE.md, then commit and push.')
    sys.exit(1 if problems else 0)


if __name__ == '__main__':
    main()
