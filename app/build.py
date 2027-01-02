#!/usr/bin/env python3
"""Inline src/* into one self-contained waad-app.html (open it directly in a browser, or host it anywhere static)."""
import os
import re
import json
D = os.path.dirname(os.path.abspath(__file__))
# the browser's look-ahead scanner reads «<img src="${…}">» inside the page's script as a real tag and asks the server for
# «${esc(c.logo)}» (the 2026-12-14 trial: 11 failed requests on every load): in the code the tag name is written \u0069mg /
# \u0073cript, which a JS string, template or regex reads as the same letter, and the scanner does not see as a tag
_NOPRE = lambda s: s.replace('<img ', '<\\u0069mg ').replace('<script src=', '<\\u0073cript src=')
# the public addresses, contact details and the «data inside the Kingdom» switch come from config/site.json (tools/siteconf.py):
# every source file goes through siteconf.apply (KSA_ON/OFF branches, /*@SITE_URL*/ markers, __WAAD_…__ tokens)
import sys
sys.path.insert(0, os.path.join(os.path.dirname(D), 'tools'))
import siteconf
SC = siteconf.load()
KSA = siteconf.ksa_i18n(SC) if SC['data_in_ksa'] else {}   # the in-Kingdom texts' translations join only when the switch is on
r = lambda f: (_NOPRE if f.endswith('.js') else (lambda s: s))(siteconf.apply(open(os.path.join(D, 'src', f), encoding='utf-8').read(), SC, js=f.endswith('.js')))
EN = {}
for ln in open(os.path.join(D, 'i18n', 'en.tsv'), encoding='utf-8'):
    ln = ln.rstrip('\n')
    if ln and not ln.startswith('#'): a, _, b = ln.partition('\t'); EN[a] = b
EN.update(KSA.get('en', {}))
if SC['data_in_ksa']:   # the move inside the Kingdom changes the privacy policy and the terms: a new TERMS_VERSION, so everyone accepts again
    _tv = re.search(r"const TERMS_VERSION = /\*KSA_ON\*/'[^']*'\|\|/\*KSA_OFF\*/'(\d{4}-\d{2})'", open(os.path.join(D, 'src', 'legal.js'), encoding='utf-8').read())
    if not _tv or SC['terms_version_ksa'] <= _tv.group(1): raise SystemExit('config/site.json: terms_version_ksa must be later than the current %s' % (_tv and _tv.group(1)))
EN_JS = 'const EN = ' + json.dumps(EN, ensure_ascii=False, separators=(',', ':')) + ';'
# the system and the demo start with an empty dictionary and load it as the part «en» (12,000 phrases, about a fifth of the page):
# Arabic users get the screen without waiting for it (boot() starts it right after), English users wait for it in boot().
# The admin site does the same (2026-12-27: it was three quarters of that page); CI copies the part to site/admin/chunks/.
EN_LAZY = 'const EN = {}; let EN_OK = false;'
EN_CHUNK = 'Object.assign(EN, ' + json.dumps(EN, ensure_ascii=False, separators=(',', ':')) + '); EN_OK = true;'
# the website's calculators (site/pages/tools.html) inside the system at #/tools: the same markup and the same code, taken at build time
# so the two never drift apart; the page's script runs with window.WAAD_TOOLS_EMBED (no address-bar links inside the app)
_tp = open(os.path.join(D, '..', 'site', 'pages', 'tools.html'), encoding='utf-8').read()
_tm = re.search(r'(<nav class="tdepts".*?)<p style="text-align:center"><a class="btn gold"', _tp, re.S)
_ts = re.search(r'<script>\s*(.*?)\s*</script>', _tp, re.S)
if not _tm or not _ts: raise SystemExit('site/pages/tools.html: calculators or their script not found')
# parts of the system loaded only when their screen opens (written next to the page as chunks/<name>-<content hash>.js, so a new
# version never meets an old cached copy): the forms library (#/forms), Rasheed's knowledge (when Rasheed opens) and the workers'
# languages (only when someone picks Urdu, Hindi, Filipino or Bengali; boot() waits for it).
import hashlib, glob
CH = os.path.join(D, 'chunks'); os.makedirs(CH, exist_ok=True)
for _old in glob.glob(os.path.join(CH, '*.js')): os.remove(_old)
_fl = r('forms_lib.js'); _cut = _fl.index('const FORM_LIB = [')
FORMS_HEAD = _fl[:_cut]   # FORM_DEPTS and SIG stay in the page (the menu and the signatures need them at once)
CHUNKS = {}
# the calculators (82 KB) load when «الحاسبات» opens (speed review 2026-12-11)
# inside the system a worker's language (html.xl) reads the English side, through WAAD_XT (core.js xT: its own translation of the Arabic)
_tjs = _ts.group(1).replace("var ar = function () { return document.documentElement.lang !== 'en'; };",
    "var ar = function () { return document.documentElement.lang !== 'en' && !document.documentElement.classList.contains('xl'); };\n  var WX = function (a, e) { return window.WAAD_XT ? window.WAAD_XT(a, e) : e; };")
if 'var WX' not in _tjs: raise SystemExit('site/pages/tools.html: the ar() helper changed; update build.py')
_tjs = _tjs.replace("(ar() ? a : e)", "(ar() ? a : WX(a, e))")
_tjs = _tjs.replace("'Saving against supplier ' + x[1]", "WX('التوفير مقابل المورد', 'Saving against supplier') + ' ' + x[1]")   # a label joined to a supplier letter
_tjs = re.sub(r"ar\(\) \? ('(?:[^'\\]|\\.)*') : ('(?:[^'\\]|\\.)*')", lambda m: "ar() ? %s : WX(%s, %s)" % (m.group(1), m.group(1), m.group(2)), _tjs)
TOOLS_JS = 'var TOOLS_HTML = ' + json.dumps(_tm.group(1).strip().replace(' onsubmit="return false"', ' data-nosub'), ensure_ascii=False) + ';\nfunction toolsMount() {\n  window.WAAD_TOOLS_EMBED = true;\n' + _tjs + '\n}'
# workers' languages: one part per language (a worker downloads only theirs, ~1.3 MB instead of 5 MB): the screens (xl_ur…) and Rasheed, help and guide (akx_ur…)
def _per_lang(src, var):
    _o = json.JSONDecoder().raw_decode(src[src.index('const %s = ' % var) + len('const %s = ' % var):])[0]
    for _l, _m in KSA.get('xl' if var == 'XLD' else 'akx', {}).items(): _o[_l].update(_m)
    return [('%s_%s' % ('xl' if var == 'XLD' else 'akx', _l), 'var %s = window.%s || {};\n%s.%s = %s;\n' % (var, var, var, _l, json.dumps(_v, ensure_ascii=False, separators=(',', ':')))) for _l, _v in _o.items()]
_XL_PARTS = _per_lang(r('i18n_xl.js'), 'XLD') + _per_lang(r('assistant_xl.js'), 'AKX')
for _name, _src in [('forms', "'use strict';\n" + _fl[_cut:]), ('akb', r('assistant_kb.js')), ('en', EN_CHUNK), ('tools', TOOLS_JS)] + _XL_PARTS:
    _h = hashlib.sha256(_src.encode()).hexdigest()[:10]
    open(os.path.join(CH, '%s-%s.js' % (_name, _h)), 'w', encoding='utf-8').write(_src)
    CHUNKS[_name] = 'chunks/%s-%s.js' % (_name, _h)
# screens loaded on their first visit (mobile speed 2026-12-19): a file listed here becomes the part v_<name>, and the page keeps a
# stand-in for each of its screens (core.js lazyView). Only a file that is nothing but screens qualifies, and the build checks it:
# no name it declares is used by any other file (core, the page, the other parts), its top level holds only declarations and
# VIEWS['#/…'] = …, and nothing else assigns VIEWS. A file that fails stays in the page; fix the reference or leave it out.
LAZY_VIEWS = ['fingaps.js', 'report.js', 'office.js', 'adm24.js', 'restaurant.js', 'payx.js', 'hrx.js', 'hrgap2.js', 'hrnew_a.js', 'hrnew_b.js', 'hrnew_c.js', 'hrnew_f1.js', 'supplyv.js', 'salesv.js', 'supplynv.js', 'salesnv.js', 'rptnv.js', 'rptval.js', 'supplync.js', 'salesbv.js', 'mfgnv.js', 'mkt55.js', 'priv58.js', 'field56.js', 'ops57.js', 'consumer60.js', 'stores61.js', 'face62.js', 'acctdel.js', 'acctfirm.js', 'aireg.js', 'law82v.js', 'deptwork.js', 'career.js', 'hirehelp.js']
_page_files = re.findall(r"\{r\('([\w]+\.js)'\)\}", open(__file__, encoding='utf-8').read().split("html = f\'\'\'", 1)[1].split("waadReadyNow();", 1)[0])
_declre = re.compile(r'^(?:const|let|var|class|(?:async )?function\*?) ([A-Za-z_$][\w$]*)', re.M)
_others = {f: r(f) for f in _page_files + ['support_lib.js', 'renewal_admin.js', 'assistant_kb.js', 'quote_doc.js', 'waad_docs.js', 'paper_text.js']}   # the admin site's own files too
_others['forms_lib.js'] = _fl
LAZY_STUB = {}
import split as _split
for _f in LAZY_VIEWS:
    if _f not in _page_files: raise SystemExit('build.py LAZY_VIEWS: %s is not in the page' % _f)
    _src = _others[_f]; _nm = 'v_' + _f[:-3]
    _names = set(_declre.findall(_src))
    _words = set(re.findall(r'[A-Za-z_$][\w$]*', ''.join(v for k, v in _others.items() if k != _f) + TOOLS_JS))
    if _names & _words: raise SystemExit('build.py LAZY_VIEWS: %s declares names used elsewhere: %s' % (_f, ', '.join(sorted(_names & _words))))
    _keys = re.findall(r"^VIEWS\['(#/[\w-]+)'\] = ", _src, re.M)
    if not _keys or len(re.findall(r'VIEWS\[[^\]]*\]\s*=(?!=)', _src)) != len(_keys): raise SystemExit('build.py LAZY_VIEWS: %s assigns VIEWS other than at its top level' % _f)
    _depth = 0
    for _ln in _src.split('\n'):   # top-level lines (outside any template text) must be declarations, screens, comments or 'use strict'
        if _depth == 0 and _ln and _ln[0] not in ' \t}/)]*' and not re.match(r"(const|let|var|class|async function|function)\b|VIEWS\[|'use strict';", _ln):
            raise SystemExit('build.py LAZY_VIEWS: %s runs code at its top level: %s' % (_f, _ln[:80]))
        _depth = (_depth + len(re.findall(r'(?<!\\)`', _ln))) % 2
    _part = "void 'v';\n" + _split.slim(_src)   # a statement first: not strict, as inside the page
    _h = hashlib.sha256(_part.encode()).hexdigest()[:10]
    open(os.path.join(CH, '%s-%s.js' % (_nm, _h)), 'w', encoding='utf-8').write(_part)
    CHUNKS[_nm] = 'chunks/%s-%s.js' % (_nm, _h)
    LAZY_STUB[_f] = '\n'.join("VIEWS['%s'] = lazyView('%s', '%s');" % (k, _nm, k) for k in _keys) + '\n'
# the other files, cut by app/split.py: what only their own screens use leaves the page for the part s_<name>. PAGE_STAYS = needed in the
# first seconds, or without a connection (the till), or read by other builds as a whole
PAGE_STAYS = {'core.js', 'numpure.js', 'sys_texts.js', 'arkey.js', 'listfind.js', 'captcha.js', 'home.js', 'shell.js', 'pos.js', 'demo.js'}
_all = dict(_others); _all['tools'] = TOOLS_JS
STAND = set()
CUT = _split.split(_all, [f for f in _page_files if f not in PAGE_STAYS and f not in LAZY_VIEWS], ['core.js', 'home.js', 'shell.js'])
for _f, (_stay, _moved, _screens, _stand) in CUT.items():
    STAND |= set(_stand); _nm = 's_' + _f[:-3]; _part = "void 's';\n" + _split.slim(_moved)   # a statement first: not strict, as inside the page
    _h = hashlib.sha256(_part.encode()).hexdigest()[:10]
    open(os.path.join(CH, '%s-%s.js' % (_nm, _h)), 'w', encoding='utf-8').write(_part)
    CHUNKS[_nm] = 'chunks/%s-%s.js' % (_nm, _h)
    LAZY_STUB[_f] = (_stay.rstrip('\n') + '\n' + ''.join("VIEWS['%s'] = lazyView('%s', '%s');\n" % (k, _nm, k) for k in _screens)
        + ''.join("async function %s(...a) { await needChunk('%s'); return %s(...a); }\n" % (n, _nm, n) for n in _stand))
_r0 = r
_whole = {}
def _slim(f):   # sent without comments and indentation (split.slim; the parser reads the same program)
    if f not in _whole: _whole[f] = _split.slim(LAZY_STUB.get(f) or _r0(f)) if f.endswith('.js') else _r0(f)
    return _whole[f]
r = _slim   # inside the page: the stand-ins in place of the file
CHUNKS_JS = 'const WAAD_CHUNKS = ' + json.dumps(CHUNKS) + ';'
# the CSP allows Waad's own Supabase project only (security review round 2: *.supabase.co let an injected script send data to any
# project); the project is config/site.json supabase_url (core.js CFG.url gets the same value). The dev server and the browser tests are same-origin ('self').
if "url: '%s'" % SC['supabase_url'] not in r('core.js'): raise SystemExit('core.js: the Supabase project URL (CFG.url) was not found')
SB_HOST = SC['supabase_host']
# 0359: Cloudflare's robot check on the sign-in screens: its address enters the CSP only with a site key (config/site.json login_captcha_key)
TS_CSP = ' https://challenges.cloudflare.com' if SC['login_captcha_key'] else ''
# the Edge Functions' list of Waad's own website hosts (Cloudflare Turnstile, lawfirm): generated from the same file
_hosts_ts = os.path.join(os.path.dirname(D), 'supabase', 'functions', '_shared', 'site_hosts.ts')
_hosts_src = ('// GENERATED by app/build.py from config/site.json (tools/go_live.py changes it): the hosts that serve Waad\'s website.\n'
              'export const SITE_HOSTS: string[] = %s;\nexport const APP_URL = %s;\n' % (json.dumps(SC['hosts']), json.dumps(SC['app_url'])))   # APP_URL: «stores» (0361)
if not os.path.exists(_hosts_ts) or open(_hosts_ts, encoding='utf-8').read() != _hosts_src: open(_hosts_ts, 'w', encoding='utf-8').write(_hosts_src)
html = f'''<!doctype html>
<html lang="ar" dir="rtl">
<head>
<meta charset="utf-8">
<style id="nofrm">html{{display:none!important}}</style>
<script>/* never shown inside another site's frame (clickjacking): GitHub Pages cannot send frame-ancestors, so the page hides itself and takes the whole window */
if(self===top){{var nf=document.getElementById('nofrm');if(nf)nf.remove();}}else{{try{{top.location=self.location.href;}}catch(e){{}}}}</script>
<meta http-equiv="Content-Security-Policy" content="default-src 'self'; script-src 'self' 'unsafe-inline' 'wasm-unsafe-eval'{TS_CSP}; style-src 'self' 'unsafe-inline' https://fonts.googleapis.com; font-src 'self' data: https://fonts.gstatic.com; img-src 'self' data: blob:; connect-src 'self' https://{SB_HOST} wss://{SB_HOST} https://api.moyasar.com; frame-src 'self' blob: data:{TS_CSP}; worker-src 'self' blob:; object-src 'none'; base-uri 'self'; form-action 'self'">
<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
<meta name="theme-color" content="#131b29">
<meta name="color-scheme" content="dark light">
<meta name="apple-mobile-web-app-capable" content="yes">
<meta name="apple-mobile-web-app-title" content="وعد">
<meta name="mobile-web-app-capable" content="yes">
<link rel="icon" type="image/png" href="data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAACgAAAAnCAMAAABKdvqKAAAAwFBMVEVcZmaioGybl2omULAjT54oXNBoem+PiWR4i3qidWeWj2UTcfMpWcNqjXAsaHRtiHxojIP///8NG3OcnJwnVbtgnp5wjIIAAP+EfFg1PK9qOw1jY/9vhnlrhYH//wAAKytiWiqaZBfDrmcsXMYA/wBmZplff4NVqv9//3+ClIL/AAD/fwAAAACPlnN0lYcqZed8fnywpGmmm2VqjYKEmYQqYtp0jXuRk29ti4NTWFZUZ2tne3WqmF11g3RVVap8kXtBj4qOAAAAQHRSTlMUEtxdI+JOV8QWmgOcGAet4gEIBZoEqwFICggCa1oBBg4I/38BBUADAt8BAgD6+/0G/vf3/vf2zMkIEDP3SAP76+CavQAAApNJREFUeNptlImWojAQRcOOoKK2S3dPL9M9+0wRksgiuP3/X01VCLaNxHM4oJdXVe8lMhhYJ1iMPc8bu3jXLTbAxeAUGa3C+SDZkF7HZVlHzgfAzWbqZV5WFAWS3kO80NwA+AAOEc7UQTpbwheAEbDoFnRhnFHNGFwPy7ubBXK2ugW/EFi4p0UMS5Qcwwpq+10NKS614kO8cQt6BfXk4TAEuh72+Bq7cdvEV+Rsmw3ZSFM7+qUic96IO9wP+6jNdl3HXY4fkZPy/sYeMbLECUtidx7KLh4r5FQAVg8U7eBuGw32h5xS9+Rkj9tHUfAKep4sW74ZzuolI+AplVLaDAN2nW8O1lVSjYj7BKJemeKSEdzR8z/ipDUKqKPPoM+JlPYU4Mcv1nKWDLBFA4rJ/Lf4PiWQyEpATXmkSgWWeg+6HoVRnAKbbZG0I/yqriS+4gOKRgZcAXta79bPDO/8Ged5Je5epoYT6tCBAtiO09rt8YklyVMDL3VEU+EUDMG2tICfnG+3nJec703L87qykTviEIHsQPC3HD8JXYmcrsSc2XarB0wpdajhL4LPM9Rbo4Uz4vcg8NewrWuBdihqDSeO+zChTrH6BOYszHVdw6Vs/kIg/q5rrqAJeZnzySJJDSdMgqI9140hJ3iXn/MyTM/ki9ZLpbJ0YQRPLbllRM7y8px3HA6EyXRxMArLaKJ6SGR+pHlp8NS6xIbG1ab6hCYKsfozbp5Gc/6F0w73NI/IsarHtVHUl4kENHRhOplrzmRWQ33RRD1RtU5ecd3G1ZqlSaYJb7nLDhcmmSPeDnEfRwG3akJkkpTkZJ+7OjOC+ix5nqPe+Xjzz8Cuz1az5vyMhv/x+3r9UwjHXVnO1qw9rp/Wf2y18Td/DYv0AAAAAElFTkSuQmCC">
<script>try{{var t=JSON.parse(localStorage.getItem('waad.theme'));if(t!=='auto')document.documentElement.dataset.theme=t==='light'?'light':'dark'}}catch(e){{document.documentElement.dataset.theme='dark'}}</script>
<script>/* the saved language before the first paint (review 2026-12-15: a Hindi user saw Arabic right-to-left «جارٍ التحميل…» first); core.js applyLang() does the same later */
try{{if(JSON.parse(localStorage.getItem('waad.lang'))==='en'){{var wx=JSON.parse(localStorage.getItem('waad.xl')),de=document.documentElement;wx={{ur:1,hi:1,tl:1,bn:1,zh:1}}[wx]?wx:'';de.lang=wx||'en';de.dir=wx==='ur'?'rtl':'ltr';if(wx)de.className+=' xl'}}}}catch(e){{}}</script>
<meta name="referrer" content="no-referrer">
<meta name="robots" content="noindex, nofollow">
<link rel="manifest" href="manifest.webmanifest">
<link rel="apple-touch-icon" href="icon-192.png">
<link rel="apple-touch-icon" sizes="180x180" href="icon-180.png">
<title>وعد — الموارد البشرية والمالية</title>
<link rel="preconnect" href="https://fonts.googleapis.com"><link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
<!-- the fonts never hold the first screen back (mobile speed 2026-12-19): the page paints in the system font and takes them when they arrive -->
<link href="https://fonts.googleapis.com/css2?family=IBM+Plex+Sans+Arabic:wght@400;600;700&family=Noto+Kufi+Arabic:wght@700&family=Plus+Jakarta+Sans:wght@700&family=Inter:wght@400;600&display=swap" rel="stylesheet" media="print" id="gfont">
<script>(function(){{var l=document.getElementById('gfont');function on(){{l.media='all'}}if(l.sheet)on();else l.addEventListener('load',on)}})();</script>
<style>
{r('style.css')}
</style>
</head>
<body>
<div id="app"><div class="auth"><div class="muted">جارٍ التحميل…</div></div></div>
<script>(function(){{var l=document.documentElement.lang,t={{en:'Loading…',ur:'\\u0644\\u0648\\u0688 \\u06c1\\u0648 \\u0631\\u06c1\\u0627 \\u06c1\\u06d2\\u2026',hi:'लोड हो रहा है…',tl:'Naglo-load…',bn:'লোড হচ্ছে…',zh:'加载中…'}}[l];if(t)document.querySelector('#app .muted').textContent=t}})();</script>
<div id="toast" role="status" aria-live="polite" hidden></div>
<dialog id="dlg"></dialog>
<script>
const WAAD_SPLIT = true;
{EN_LAZY}
{CHUNKS_JS}
{r('numpure.js')}
{r('sys_texts.js')}
{r('arkey.js')}
{r('core.js')}
{r('waad_inv.js')}
{r('listfind.js')}
{r('captcha.js')}
{r('home.js')}
applyLang();
boot();
</script>
<script>
var WAAD_PART2 = true;   // a statement first: a file's own 'use strict' further down never turns this part strict
{r('shell.js')}
{r('export_lib.js')}
{r('platpure.js')}
{r('rptpure.js')}
{r('docgen.js')}
{r('imp66pure.js')}
{r('hr.js')}
{r('talent.js')}
{r('cvmatch.js')}
{r('cvats.js')}
{r('attendance.js')}
{r('penalties.js')}
{r('qr.js')}
{r('qrread.js')}
{r('receipt_text.js')}
{r('receipts.js')}
{r('letters.js')}
{r('docs.js')}
{r('org.js')}
{r('hrplus.js')}
{r('analytics.js')}
{r('flow.js')}
{r('docpure.js')}
{r('finance.js')}
{r('sales.js')}
{r('purchase.js')}
{r('inventory.js')}
{r('financeplus.js')}
{r('financemore.js')}
{r('legal.js')}
{r('platform.js')}
{r('modules.js')}
{r('marketing.js')}
{r('projects.js')}
{r('projects2.js')}
{r('support.js')}
{FORMS_HEAD}
{r('forms.js')}
{r('help_lib.js')}
{r('help.js')}
{r('pos.js')}
{r('guide_lib.js')}
{r('guide.js')}
{r('welcome.js')}
{r('sign.js')}
{r('search.js')}
{r('settings2.js')}
{r('assistant_engine.js')}
{r('dopure.js')}
{r('assistant.js')}
{r('archive.js')}
{r('recarchive.js')}
{r('notes.js')}
{r('portal.js')}
{r('agreements.js')}
{r('branches.js')}
{r('custom.js')}
{r('compliance.js')}
{r('onboarding.js')}
{r('engage.js')}
{r('permissions.js')}
{r('spend.js')}
{r('okr.js')}
{r('extras.js')}
{r('extras2.js')}
{r('extras3.js')}
{r('hr3.js')}
{r('paylaw.js')}
{r('salesplus.js')}
{r('cpm.js')}
{r('projpure.js')}
{r('proj8.js')}
{r('contracting.js')}
{r('sitepure.js')}
{r('sitework.js')}
{r('pmopure.js')}
{r('schedx.js')}
{r('pmo.js')}
{r('restaurant.js')}
{r('calendar.js')}
{r('demo.js')}
{r('extras4.js')}
{r('extras5.js')}
{r('extras6.js')}
{r('extras7.js')}
{r('it.js')}
{r('cs.js')}
{r('it_more.js')}
{r('legalx.js')}
{r('lawfirm.js')}
{r('acctpure.js')}
{r('acctfirm.js')}
{r('legaldiff.js')}
{r('legal2.js')}
{r('renewal.js')}
{r('gov.js')}
{r('grc.js')}
{r('gov7.js')}
{r('barread.js')}
{r('supply8.js')}
{r('supplyv.js')}
{r('supplypure.js')}
{r('supplynw.js')}
{r('supplynv.js')}
{r('mfgnw.js')}
{r('mfgnv.js')}
{r('supplyncw.js')}
{r('supplync.js')}
{r('salespure.js')}
{r('sales9.js')}
{r('salesv.js')}
{r('salesbpure.js')}
{r('salesb.js')}
{r('salesbv.js')}
{r('salesnpure.js')}
{r('salesnw.js')}
{r('salesnv.js')}
{r('ops57pure.js')}
{r('ops57w.js')}
{r('ops57.js')}
{r('consumer60pure.js')}
{r('consumer60w.js')}
{r('consumer60.js')}
{r('stores61pure.js')}
{r('stores61.js')}
{r('salesfixpure.js')}
{r('fin74pure.js')}
{r('fin74.js')}
{r('field56pure.js')}
{r('field56.js')}
{r('salesfix.js')}
{r('mkt55pure.js')}
{r('mkt55.js')}
{r('priv58pure.js')}
{r('priv58.js')}
{r('grc7.js')}
{r('legal7.js')}
{r('gov27.js')}
{r('pl22pure.js')}
{r('pl22.js')}
{r('grc8.js')}
{r('grc9.js')}
{r('airegpure.js')}
{r('aipol.js')}
{r('aireg.js')}
{r('law82pure.js')}
{r('law82w.js')}
{r('law82v.js')}
{r('deptworkpure.js')}
{r('deptworkw.js')}
{r('deptwork.js')}
{r('careerpure.js')}
{r('career.js')}
{r('statdates.js')}
{r('duties_lib.js')}
{r('duties_docs.js')}
{r('duties.js')}
{r('ics.js')}
{r('approvals.js')}
{r('myappr.js')}
{r('fit.js')}
{r('tours.js')}
{r('pay.js')}
{r('extras8.js')}
{r('finance4.js')}
{r('migrate.js')}
{r('tools.js')}
{r('words.js')}
{r('finsales.js')}
{r('ops.js')}
{r('office.js')}
{r('admin8.js')}
{r('admin30pure.js')}
{r('admin30.js')}
{r('adm24.js')}
{r('offline.js')}
{r('whatif.js')}
{r('predict.js')}
{r('expats.js')}
{r('periodic.js')}
{r('comms96pure.js')}
{r('comms96.js')}
{r('report.js')}
{r('finance2.js')}
{r('finance3.js')}
{r('fingap2.js')}
{r('fingaps.js')}
{r('finnewpure.js')}
{r('finnew.js')}
{r('gview.js')}
{r('tax.js')}
{r('purchx.js')}
{r('hrcalc.js')}
{r('hrpay.js')}
{r('payx.js')}
{r('hrx.js')}
{r('hrgap2.js')}
{r('hrnapure.js')}
{r('hrna.js')}
{r('hrnew_a.js')}
{r('hrnc.js')}
{r('hrnew_c.js')}
{r('hrf1pure.js')}
{r('hrf1.js')}
{r('hrnew_f1.js')}
{r('hirehelp.js')}
{r('hrt75pure.js')}
{r('hrt75.js')}
{r('hrs81pure.js')}
{r('hrs81.js')}
{r('payhelppure.js')}
{r('payhelp.js')}
{r('face62pure.js')}
{r('face62w.js')}
{r('face62.js')}
{r('acctdel.js')}
{r('rptnpure.js')}
{r('rptnw.js')}
{r('rptnv.js')}
{r('rptval.js')}
{r('pptx_lib.js')}
{r('plata_pure.js')}
{r('plat_a.js')}
{r('hrnbpure.js')}
{r('hrnb.js')}
{r('hrnew_b.js')}
{r('bio.js')}
{r('admrpure.js')}
{r('admrpt.js')}
{r('platf3pure.js')}
{r('dpa_text.js')}
{r('platf3.js')}
{r('platf3admin.js')}
{r('f6pure.js')}
{r('f6.js')}
{r('r1pure.js')}
{r('r1.js')}
waadReadyNow();
</script>
<script>if('serviceWorker'in navigator&&location.pathname.indexOf('waad-app.html')<0){{window.addEventListener('load',function(){{navigator.serviceWorker.register('sw.js').catch(function(){{}});}});}}</script>
</body>
</html>
'''
# the build's own id: the service worker compares it to tell an open page that a newer version is ready
html = html.replace('<meta charset="utf-8">', '<meta charset="utf-8">\n<meta name="waad-build" content="%s">' % hashlib.sha256(html.encode()).hexdigest()[:12], 1)
# 0340 (session token in localStorage + 'unsafe-inline', pen-test finding): the CSP names each inline script of the page by its SHA-256,
# so an injected <script> or onclick="…" does not run (browsers ignore 'unsafe-inline' once a hash is listed; it stays only for very old ones).
# The page itself has no inline handler (core.js data-go / data-ia / data-stop / data-rmerr / data-nosub); the build refuses one.
import base64
_INLINE_ON = re.compile(r'<[a-zA-Z][^<>]*\son(?:click|change|input|load|error|submit|keydown|keyup|focus|blur|mouse\w+)\s*=', re.I)
def no_inline_handlers(src, label):
    bad = [m.group(0)[:60] for m in _INLINE_ON.finditer(src)]
    if bad: raise SystemExit('%s: inline event handlers are blocked by the CSP, use data-go / data-ia / addEventListener: %s' % (label, bad[:3]))
def csp_lock(doc, label):
    no_inline_handlers(re.sub(r'<script>.*?</script>', '', doc, flags=re.S), label + ' (markup)')
    for _f in _page_files + ['support_lib.js', 'renewal_admin.js', 'platform.js', 'export_lib.js', 'qr.js', 'legal.js']:
        if os.path.exists(os.path.join(D, 'src', _f)): no_inline_handlers(_r0(_f), _f)
    no_inline_handlers(TOOLS_JS, 'tools')
    hs = ["'sha256-%s'" % base64.b64encode(hashlib.sha256(x.encode('utf-8')).digest()).decode() for x in re.findall(r'<script>(.*?)</script>', doc, flags=re.S)]
    old = "script-src 'self' 'unsafe-inline' 'wasm-unsafe-eval'"
    if doc.count(old) != 1 or not hs: raise SystemExit('%s: CSP script-src not found' % label)
    return doc.replace(old, "script-src 'self' %s 'unsafe-inline' 'wasm-unsafe-eval'" % ' '.join(sorted(set(hs))), 1)
open(os.path.join(D, 'waad-app.html'), 'w', encoding='utf-8').write(csp_lock(html, 'app'))
# the public demo (site/demo/ by CI): the same page on recorded sample data — no database address, no service worker, a banner
demo = html.replace('<script>\nconst WAAD_SPLIT', '<script>window.WAAD_CONFIG = { url: \'https://demo.invalid\', key: \'demo\', demo: \'demo-data.json\' };</script>\n<script>\nconst WAAD_SPLIT', 1)
demo = re.sub(r"<script>if\('serviceWorker'.*?</script>\n", '', demo, flags=re.S)
# demo.js moves into the first part, so the home page opens before the rest of the 5 MB page has arrived (slow phone: 11.5 s before)
demo_js = r('demo.js'); assert demo.count(demo_js) == 1
demo = demo.replace(demo_js, '', 1).replace('applyLang();\nboot();\n</script>', demo_js + '\ndemoStart();\n</script>', 1).replace('<title>وعد — الموارد البشرية والمالية</title>', '<title>وعد — نسخة تجريبية</title>', 1)
if TS_CSP: demo = demo.replace(TS_CSP, '')   # the demo signs nobody in
demo = re.sub(r'<link rel="manifest"[^>]*>\n?', '<link rel="preload" href="demo-data.json" as="fetch" crossorigin>\n', demo, count=1)
assert '\napplyLang();\nboot();\n</script>' not in demo and '\ndemoStart();\n</script>' in demo and 'waadReadyNow();\n</script>' in demo and "demo: 'demo-data.json'" in demo and 'serviceWorker.register' not in demo
open(os.path.join(D, 'waad-demo.html'), 'w', encoding='utf-8').write(csp_lock(demo, 'demo'))
print('built', len(html), 'bytes')

# the admin site (site/admin/): the same page shell with only the sign-in, the shared helpers and the admin screens.
# It is not installable (no manifest / service worker) and never indexed.
# every file shares one scope: a name declared twice stops the whole system, so the build refuses it
def no_duplicate_names(src, label):
    seen, dup = set(), set()
    for m in re.finditer(r'^(?:const|let|class|(?:async )?function) ([A-Za-z_$][\w$]*)', src, re.M):
        (dup if m.group(1) in seen else seen).add(m.group(1))
    if dup: raise SystemExit('%s: names declared twice: %s' % (label, ', '.join(sorted(dup))))
# read from the files as written (the page itself is sent without indentation, so its first columns say nothing)
no_duplicate_names('\n'.join(_others[f] for f in _page_files) + '\n' + _others['forms_lib.js'][len(FORMS_HEAD):] + '\n' + TOOLS_JS, 'app')
# a call to a database function that no migration makes failed silently behind a catch (company_members, 2026-12-25): the build refuses it
import glob as _g
_mig = ''.join(open(f, encoding='utf-8').read() for f in _g.glob(os.path.join(D, '..', 'supabase', 'migrations', '*.sql')))
_have = set(re.findall(r'function\s+(?:public\.)?([a-z0-9_]+)\s*\(', _mig, re.I))
_no = sorted({n for f in _g.glob(os.path.join(D, 'src', '*.js')) for n in re.findall(r"db\.rpc\(\s*'([a-z0-9_]+)'", open(f, encoding='utf-8').read())} - _have)
if _no: raise SystemExit('database functions that do not exist: ' + ', '.join(_no))
# (the admin site is one part: no WAAD_SPLIT, so core.js waadReady() is already resolved)
start, end = html.index('<script>\nconst WAAD_SPLIT'), html.index('waadReadyNow();\n</script>') + len('waadReadyNow();\n')
r = lambda f: _split.slim(_r0(f)) if f.endswith('.js') else _r0(f)   # the admin site takes its files whole
admin = html[:start] + '<script>\nconst ADMIN_SITE = true;\n' + EN_LAZY + '\nconst WAAD_CHUNKS = ' + json.dumps({'en': CHUNKS['en']}) + ';\n' + r('numpure.js') + '\n' + r('sys_texts.js') + '\n' + r('arkey.js') + '\n' + r('core.js') + '\n' + r('waad_inv.js') + '\n' + r('listfind.js') + '\n' + r('captcha.js') + '\n' + r('export_lib.js') + '\n' + r('qr.js') + '\n' + r('legal.js') + '\n' + r('support_lib.js') + '\n' + r('platpure.js') + '\n' + r('docgen.js') + '\n' + r('quote_doc.js') + '\n' + r('words.js') + '\n' + r('waad_docs.js') + '\n' + r('paper_text.js') + '\n' + r('platform.js') + '\n' + r('renewal_admin.js') + '\n' + r('dpa_text.js') + '\n' + r('platf3admin.js') + '\napplyLang();\nboot();\n' + html[end:]
# its own manifest and icons (site/admin/manifest.webmanifest, a gold band under the logo): installed on a phone it is a second app,
# told apart from the system; no service worker: the admin site is never kept on the device
admin = admin.replace('<meta name="apple-mobile-web-app-title" content="وعد">', '<meta name="apple-mobile-web-app-title" content="إدارة وعد">')
admin = re.sub(r"<script>if\('serviceWorker'.*?</script>\n", '', admin, flags=re.S)
admin = admin.replace('<title>وعد — الموارد البشرية والمالية</title>', '<title>وعد — لوحة الإدارة</title>')
# the admin site keeps its own look setting, light by default (the system stays dark by default)
admin = admin.replace("localStorage.getItem('waad.theme')", "localStorage.getItem('waad.atheme')").replace("t==='light'?'light':'dark'}catch(e){document.documentElement.dataset.theme='dark'}", "t==='dark'?'dark':'light'}catch(e){document.documentElement.dataset.theme='light'}").replace('<meta name="theme-color" content="#131b29">', '<meta name="theme-color" content="#f5f7fb">')
# 0418: the admin site puts the brand font inside the PDF files it makes (docgen.js pdfFont)
assert admin.count("connect-src 'self' ") == 1; admin = admin.replace("connect-src 'self' ", "connect-src 'self' https://fonts.googleapis.com https://fonts.gstatic.com ", 1)
assert "waad.atheme" in admin and "dataset.theme='light'" in admin
assert 'serviceWorker.register' not in admin and 'ADMIN_SITE' in admin and 'content="إدارة وعد"' in admin
open(os.path.join(D, 'waad-admin.html'), 'w', encoding='utf-8').write(csp_lock(admin, 'admin'))
print('built admin', len(admin), 'bytes')

# the generated code map for sessions (docs/map/app.md, db.md): rewritten only when something changed
import runpy
runpy.run_path(os.path.join(os.path.dirname(D), 'docs', 'map', 'make.py'), run_name='__main__')
