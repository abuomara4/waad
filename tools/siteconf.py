#!/usr/bin/env python3
"""One source of truth for Waad's public addresses and contact details: config/site.json.

Every build and script reads it through this module (app/build.py, site/build.py, site/knowledge.py, site/assistant_index.py,
.github/scripts/*.py, the workflows through `python3 tools/siteconf.py get KEY`, mobile/*). Change the addresses with
tools/go_live.py, never by hand in the built files.

config/site.json
  layout          "paths" (the system at <site>/app/, the admin site at <site>/admin/: today on github.io, and on the own domain
                  https://DOMAIN/, /app/, /admin/) or "subdomains" (www. / app. / admin.: needs a host per subdomain, see docs/GO_LIVE.md)
  site_url, app_url, admin_url   full addresses, each ending in «/»
  pages_root      what GitHub Pages publishes as the domain root: "repo" (today: the repository, so the site is under /waad/site/)
                  or "site" (the own domain: the folder site/ becomes the root, old /site/… addresses get redirect pages)
  custom_domain   the own domain once bought ("" until then)
  extra_hosts     other hosts that serve the same website (the Cloudflare Pages copy); legacy_hosts: former hosts kept allowed
  contact_email, contact_phone (9665XXXXXXXX)   the public contact details (website, e-mails, invoices, privacy contact)
  mail_from, mail_from_name   the sender of Waad's e-mails ("" = the SMTP user; secrets in .github/scripts/mailer.py)
  supabase_url, supabase_key  the database project and its publishable key (meant to be public; RLS protects the data)
  login_captcha_key  Cloudflare Turnstile's public SITE key for the sign-in screens ("" = the check is off: nothing is loaded, no CSP entry).
                  The secret goes into Supabase only, never here (docs/ops/login-protection.md, which also gives the order of switching on)
  data_in_ksa     false until the data really is inside the Kingdom; true switches the in-Kingdom wording on
                  (needs ksa_provider_*, ksa_region_*, ksa_provider_url, terms_version_ksa YYYY-MM, terms_date_ksa YYYY-MM-DD)

Markers in the sources (removed by the builds, so the built files carry no trace of them):
  HTML  <!--KSA_ON-->in-Kingdom text<!--KSA_OFF-->today's text<!--KSA_END-->
  JS    /*KSA_ON*/'in-Kingdom text'||/*KSA_OFF*/'today\\'s text'/*KSA_END*/          (valid JavaScript as written)
  JS    /*@SITE_URL*/relative expression/*@*/  → the expression with layout «paths», the fixed address with «subdomains»
  Tokens __WAAD_…__ (see tokens()) are replaced by the values below.
"""
import json, os, re, sys, datetime
from urllib.parse import urlsplit

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PATH = os.path.join(ROOT, 'config', 'site.json')
KEYS = ['layout', 'site_url', 'app_url', 'admin_url', 'pages_root', 'custom_domain', 'extra_hosts', 'legacy_hosts', 'contact_email',
        'contact_phone', 'mail_from', 'mail_from_name', 'supabase_url', 'supabase_key', 'login_captcha_key', 'data_in_ksa', 'ksa_provider_ar', 'ksa_provider_en',
        'ksa_region_ar', 'ksa_region_en', 'ksa_provider_url', 'terms_version_ksa', 'terms_date_ksa']
KSA_KEYS = ['ksa_provider_ar', 'ksa_provider_en', 'ksa_region_ar', 'ksa_region_en', 'ksa_provider_url', 'terms_version_ksa', 'terms_date_ksa']
AR_MONTHS = ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر']
EN_MONTHS = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December']
XL_MONTHS = {   # the workers' languages (dates in the in-Kingdom privacy and terms headers)
    'ur': ['جنوری', 'فروری', 'مارچ', 'اپریل', 'مئی', 'جون', 'جولائی', 'اگست', 'ستمبر', 'اکتوبر', 'نومبر', 'دسمبر'],
    'hi': ['जनवरी', 'फ़रवरी', 'मार्च', 'अप्रैल', 'मई', 'जून', 'जुलाई', 'अगस्त', 'सितंबर', 'अक्टूबर', 'नवंबर', 'दिसंबर'],
    'tl': ['Enero', 'Pebrero', 'Marso', 'Abril', 'Mayo', 'Hunyo', 'Hulyo', 'Agosto', 'Setyembre', 'Oktubre', 'Nobyembre', 'Disyembre'],
    'bn': ['জানুয়ারি', 'ফেব্রুয়ারি', 'মার্চ', 'এপ্রিল', 'মে', 'জুন', 'জুলাই', 'আগস্ট', 'সেপ্টেম্বর', 'অক্টোবর', 'নভেম্বর', 'ডিসেম্বর']}


def read(path=None):
    return dict({'login_captcha_key': ''}, **json.load(open(path or os.environ.get('WAAD_SITE_CONFIG') or PATH, encoding='utf-8')))


def write(c, path=None):
    c = {k: c[k] for k in KEYS}
    open(path or PATH, 'w', encoding='utf-8').write(json.dumps(c, ensure_ascii=False, indent=2) + '\n')


def problems(c):
    """everything wrong with a configuration (an empty list = good)"""
    p = []
    miss = [k for k in KEYS if k not in c]
    if miss: return ['missing keys: ' + ', '.join(miss)]
    if c['layout'] not in ('paths', 'subdomains'): p.append('layout must be paths or subdomains')
    if c['pages_root'] not in ('repo', 'site'): p.append('pages_root must be repo or site')
    for k in ('site_url', 'app_url', 'admin_url'):
        if not re.fullmatch(r'https://[a-z0-9.-]+\.[a-z]{2,}(/[A-Za-z0-9._~/-]*)?/', c[k] or ''): p.append('%s must be https://…/ (ending in /)' % k)
    if not p and c['layout'] == 'paths' and (c['app_url'] != c['site_url'] + 'app/' or c['admin_url'] != c['site_url'] + 'admin/'):
        p.append('layout paths: app_url must be site_url + app/ and admin_url site_url + admin/')
    if not p and c['pages_root'] == 'site' and urlsplit(c['site_url']).path != '/' and c['layout'] == 'paths':
        p.append('pages_root site: the website must be at the domain root (site_url https://DOMAIN/)')
    if c['custom_domain'] and not re.fullmatch(r'[a-z0-9-]+(\.[a-z0-9-]+)+', c['custom_domain']): p.append('custom_domain looks wrong')
    for k in ('extra_hosts', 'legacy_hosts'):
        if not isinstance(c[k], list) or any(not re.fullmatch(r'[a-z0-9-]+(\.[a-z0-9-]+)+', h) for h in c[k]): p.append(k + ' must be a list of host names')
    if not re.fullmatch(r'[^@\s"<>]+@[a-z0-9.-]+\.[a-z]{2,}', c['contact_email'] or ''): p.append('contact_email looks wrong')
    if c['mail_from'] and not re.fullmatch(r'[^@\s"<>]+@[a-z0-9.-]+\.[a-z]{2,}', c['mail_from']): p.append('mail_from looks wrong')
    if not re.fullmatch(r'9665\d{8}', c['contact_phone'] or ''): p.append('contact_phone must be 9665XXXXXXXX (a Saudi mobile number)')
    if not re.fullmatch(r'https://[a-z0-9.-]+\.[a-z]{2,}', c['supabase_url'] or ''): p.append('supabase_url must be https://HOST (no slash at the end)')
    if not re.fullmatch(r'[A-Za-z0-9_.-]{10,400}', c['supabase_key'] or ''): p.append('supabase_key looks wrong')
    if not re.fullmatch(r'([0-3]x[0-9A-Za-z_-]{10,90})?', c['login_captcha_key'] if isinstance(c['login_captcha_key'], str) else '?'): p.append('login_captcha_key must be a Turnstile SITE key (0x…) or empty')
    if not isinstance(c['data_in_ksa'], bool): p.append('data_in_ksa must be true or false')
    if c['data_in_ksa']:
        empty = [k for k in KSA_KEYS if not str(c.get(k) or '').strip()]
        if empty: p.append('data_in_ksa needs: ' + ', '.join(empty))
        if c['terms_version_ksa'] and not re.fullmatch(r'\d{4}-\d{2}', c['terms_version_ksa']): p.append('terms_version_ksa must be YYYY-MM')
        if c['terms_date_ksa'] and not re.fullmatch(r'\d{4}-\d{2}-\d{2}', c['terms_date_ksa']): p.append('terms_date_ksa must be YYYY-MM-DD')
        if c['ksa_provider_url'] and not c['ksa_provider_url'].startswith('https://'): p.append('ksa_provider_url must start with https://')
        for k in KSA_KEYS:   # these go into HTML and JS strings: no markup or quotes
            if re.search(r'[<>"\'`\\]', str(c.get(k) or '')): p.append(k + ' must not contain < > quotes or backslashes')
    return p


def load(path=None):
    c = read(path)
    bad = problems(c)
    if bad: raise SystemExit('config/site.json: ' + '; '.join(bad))
    return derive(c)


def derive(c):
    d = dict(c)
    s, a, m = urlsplit(c['site_url']), urlsplit(c['app_url']), urlsplit(c['admin_url'])
    ph = c['contact_phone']
    d.update(site_host=s.hostname, site_path=s.path, site_hostpath=(s.hostname + s.path).rstrip('/'), app_host=a.hostname, app_path=a.path,
             admin_host=m.hostname, admin_path=m.path, supabase_host=urlsplit(c['supabase_url']).hostname,
             phone0='0' + ph[3:], phone_local='0%s %s %s' % (ph[3:5], ph[5:8], ph[8:]), phone_intl='+966 %s %s %s' % (ph[3:5], ph[5:8], ph[8:]),
             mail_sender=c['mail_from'] or '')
    seen = []
    for h in [s.hostname, a.hostname, m.hostname] + list(c['extra_hosts']) + list(c['legacy_hosts']):
        if h and h not in seen: seen.append(h)
    d['hosts'] = seen
    if c.get('terms_date_ksa'):
        y, mo, dd = (int(x) for x in c['terms_date_ksa'].split('-'))
        d['terms_date_ar'], d['terms_date_en'] = '%d %s %d' % (dd, AR_MONTHS[mo - 1], y), '%d %s %d' % (dd, EN_MONTHS[mo - 1], y)
        for l, ms in XL_MONTHS.items(): d['terms_date_' + l] = '%d %s %d' % (dd, ms[mo - 1], y)
        d['terms_date_zh'] = '%d年%d月%d日' % (y, mo, dd)
    else:
        for l in ('ar', 'en', 'ur', 'hi', 'tl', 'bn', 'zh'): d['terms_date_' + l] = ''
    return d


def tokens(d):
    return {'__WAAD_SITE_URL__': d['site_url'], '__WAAD_APP_URL__': d['app_url'], '__WAAD_ADMIN_URL__': d['admin_url'],
            '__WAAD_SITE_HOSTPATH__': d['site_hostpath'], '__WAAD_EMAIL__': d['contact_email'], '__WAAD_PHONE__': d['contact_phone'],
            '__WAAD_PHONE0__': d['phone0'], '__WAAD_PHONE_LOCAL__': d['phone_local'], '__WAAD_PHONE_INTL__': d['phone_intl'],
            '__WAAD_SUPABASE_URL__': d['supabase_url'], '__WAAD_SUPABASE_KEY__': d['supabase_key'], '__WAAD_LOGIN_CAPTCHA_KEY__': d['login_captcha_key'],
            '__WAAD_TERMS_VERSION_KSA__': d['terms_version_ksa'], '__WAAD_TERMS_DATE_AR__': d['terms_date_ar'], '__WAAD_TERMS_DATE_EN__': d['terms_date_en'],
            '__WAAD_TERMS_DATE_UR__': d['terms_date_ur'], '__WAAD_TERMS_DATE_HI__': d['terms_date_hi'], '__WAAD_TERMS_DATE_TL__': d['terms_date_tl'],
            '__WAAD_TERMS_DATE_BN__': d['terms_date_bn'], '__WAAD_TERMS_DATE_ZH__': d['terms_date_zh'],
            '__WAAD_KSA_PROVIDER_AR__': d['ksa_provider_ar'], '__WAAD_KSA_PROVIDER_EN__': d['ksa_provider_en'],
            '__WAAD_KSA_REGION_AR__': d['ksa_region_ar'], '__WAAD_KSA_REGION_EN__': d['ksa_region_en'], '__WAAD_KSA_PROVIDER_URL__': d['ksa_provider_url']}


_KSA_HTML = re.compile(r'<!--KSA_ON-->(.*?)<!--KSA_OFF-->(.*?)<!--KSA_END-->', re.S)
_KSA_JS = re.compile(r'/\*KSA_ON\*/(.*?)\|\|/\*KSA_OFF\*/(.*?)/\*KSA_END\*/', re.S)
_URL_JS = re.compile(r'/\*@(SITE_URL|APP_URL|ADMIN_URL)\*/(.*?)/\*@\*/', re.S)


def ksa_pick(text, on):
    """keep the in-Kingdom branch (on) or today's branch (off) of every KSA marker; the markers themselves go"""
    pick = lambda m: m.group(1) if on else m.group(2)
    text = _KSA_JS.sub(pick, _KSA_HTML.sub(pick, text))
    if re.search(r'KSA_(ON|OFF|END)', text): raise SystemExit('a KSA marker is not closed or is written wrongly (see tools/siteconf.py)')
    return text


def fill(text, d):
    for k, v in tokens(d).items(): text = text.replace(k, v)
    left = re.findall(r'__WAAD_[A-Z0-9_]+__', text)
    if left: raise SystemExit('unknown address tokens: ' + ', '.join(sorted(set(left))))
    return text


def apply(text, d, js=False):
    """a source text as it goes into a build: KSA branch, address markers (JS), tokens"""
    text = ksa_pick(text, d['data_in_ksa'])
    if js:
        text = _URL_JS.sub(lambda m: m.group(2) if d['layout'] == 'paths' else json.dumps(d[m.group(1).lower()]), text)
        if '/*@' in text: raise SystemExit('an address marker /*@…*/ is not closed')
    return fill(text, d)


def ksa_i18n(d):
    """the in-Kingdom texts' translations (config/ksa_i18n.json), tokens filled; used only when data_in_ksa is on"""
    t = json.load(open(os.path.join(ROOT, 'config', 'ksa_i18n.json'), encoding='utf-8'))
    f = lambda x: fill(x, d)
    out = {}
    for part, v in t.items():
        if part.startswith('_'): continue
        if part == 'en': out[part] = {f(a): f(b) for a, b in v.items()}
        else: out[part] = {lang: {f(a): f(b) for a, b in m.items()} for lang, m in v.items()}
    return out


if __name__ == '__main__':
    a = sys.argv[1:]
    if a[:1] == ['get'] and len(a) == 2:
        v = load()[a[1]]
        print(' '.join(v) if isinstance(v, list) else ('true' if v is True else 'false' if v is False else v))
    elif a[:1] == ['check']:
        bad = problems(read()); print('\n'.join(bad) or 'config/site.json: ok'); sys.exit(1 if bad else 0)
    elif a[:1] == ['json']:
        print(json.dumps(load(), ensure_ascii=False, indent=2))
    else:
        sys.exit('usage: python3 tools/siteconf.py get KEY | check | json')
