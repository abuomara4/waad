#!/usr/bin/env python3
"""The folder GitHub Pages publishes (deploy.yml «pages» job): python3 .github/scripts/pages_dir.py OUT

config/site.json pages_root
  "repo"  today: the redirect page index.html + site/ (without the page sources and the tests), as at abuomara4.github.io/waad/site/
  "site"  the own domain: the contents of site/ become the domain root (https://DOMAIN/, /app/, /admin/). Every former address keeps
          working: OUT/site/**.html are small pages that forward to the new address with the query and the #… part (sign-in and
          password links in e-mails already sent), the e-mail images stay at /site/img/, and an old company link to the root
          (…/waad/?c=CODE, …/#/route) still opens the system.
With a custom GitHub Actions workflow GitHub ignores any CNAME file: the domain is set in Settings → Pages → Custom domain."""
import html, json, os, shutil, sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, 'tools'))
import siteconf

SKIP = shutil.ignore_patterns('pages', 'tests', '__pycache__', 'layout.html', '*.py', 'i18n', '*.tsv', 'rasheed_model.json', 'refs_en.json')   # the sources: the template was open to visitors, with its unfilled marks


def stub(url):
    u = html.escape(url, quote=True)
    return ('<!doctype html>\n<html lang="ar" dir="rtl"><head><meta charset="utf-8"><meta name="robots" content="noindex">'
            '<link rel="canonical" href="%s"><title>وعد</title>\n<script>location.replace(%s + location.search + location.hash);</script>\n'
            '<meta http-equiv="refresh" content="0;url=%s"></head><body><a href="%s">وعد · Waad</a></body></html>\n') % (u, json.dumps(url), u, u)


def build(out, root=ROOT, sc=None):
    sc = sc or siteconf.load()
    site = os.path.join(root, 'site')
    if os.path.exists(out): shutil.rmtree(out)
    if sc['pages_root'] == 'repo':
        os.makedirs(out)
        shutil.copy(os.path.join(root, 'index.html'), out)
        shutil.copytree(site, os.path.join(out, 'site'), ignore=SKIP)
        shutil.copy(os.path.join(site, '404.html'), out)   # GitHub shows the root's 404.html for every wrong address
    else:
        shutil.copytree(site, out, ignore=SKIP)
        n = 0
        for d, dirs, files in os.walk(out):
            if os.path.relpath(d, out).split(os.sep)[0] == 'site': continue
            for f in files:
                if not f.endswith('.html'): continue
                rel = os.path.relpath(os.path.join(d, f), out).replace(os.sep, '/')
                new = sc['site_url'] + (rel[:-len('index.html')] if rel.endswith('index.html') else rel)
                if rel.startswith('app/'): new = sc['app_url'] + rel[4:].replace('index.html', '')
                elif rel.startswith('admin/'): new = sc['admin_url'] + rel[6:].replace('index.html', '')
                p = os.path.join(out, 'site', rel); os.makedirs(os.path.dirname(p), exist_ok=True)
                open(p, 'w', encoding='utf-8').write(stub(new)); n += 1
        os.makedirs(os.path.join(out, 'site', 'img'), exist_ok=True)
        for f in os.listdir(os.path.join(site, 'img')):   # the logos and riyal signs inside e-mails already sent
            if f.endswith('.png'): shutil.copy(os.path.join(site, 'img', f), os.path.join(out, 'site', 'img', f))
        # the old root page sent everything to the system; the home page now does it for system links only (company code, law firm, route)
        home = os.path.join(out, 'index.html'); t = open(home, encoding='utf-8').read()
        fwd = ("<script>if(/[?&](c|f|start)=/.test(location.search)||/^#\\/[a-z]/.test(location.hash)||/access_token=|error_code=/.test(location.hash))"
               "location.replace(%s+location.search+location.hash);</script>\n" % json.dumps(sc['app_url']))
        assert '</head>' in t
        open(home, 'w', encoding='utf-8').write(t.replace('</head>', fwd + '</head>', 1))
        print('pages: redirect pages for the former addresses:', n)
    open(os.path.join(out, '.nojekyll'), 'w').close()
    return out


if __name__ == '__main__':
    if len(sys.argv) != 2: sys.exit('usage: pages_dir.py OUT')
    build(sys.argv[1])
    print('pages: folder ready (pages_root=%s)' % siteconf.load()['pages_root'])
