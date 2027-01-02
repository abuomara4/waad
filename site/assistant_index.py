"""Builds what «مساعد وعد» knows, from Waad's own published texts only (no outside source, nothing invented):
  - the knowledge centre guides (site/kb/articles.py, one entry per paragraph, legal figures with their article numbers),
    the policy library (kb/policies.py), the glossary (kb/glossary.py);
  - for the website also every FAQ on the pages (<details><summary>) and the site's pages themselves.
Writes app/src/assistant_kb.js (const AKB, built into the system) and site/assistant-kb.js (window.AKB for the website),
and copies the engine app/src/assistant_engine.js + site/assistant_site.js into site/assistant.js.
Run by site/build.py; app/build.py only reads the generated file."""
import json, os, re, html, sys
D = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, D)
from kb.articles import ARTICLES
from kb.policies import POLICIES
from kb.glossary import GROUPS
from kb.rasheed import FACTS, ROUTES, DATA, SAME, TEXTS, SURE, FOLLOW, LAWQ, LEAD
sys.path.insert(0, os.path.join(D, '..', 'tools'))
import siteconf   # config/site.json: addresses and the «data inside the Kingdom» switch
SC = siteconf.load()

def pair(a, b): return [a, b]

# a pattern in the letters AE.norm leaves (ئ→ي, ؤ→و, ة→ه…)
PAT = lambda ps: [p.translate(str.maketrans('ئؤةىأإآ', 'يوهيااا')) for p in ps]
NUM = lambda n: str(int(n)) + (' bis' if n != int(n) else '')
def law_docs():
    """the Labor Law itself (site/kb/labor_law.json, from the Bureau of Experts' official text): one document per article"""
    src = json.load(open(os.path.join(D, 'kb', 'labor_law.json'), encoding='utf-8'))
    docs = []
    for a in src['articles']:
        d = dict(c='l', n=a['n'], t=pair(a['t'], 'Labor Law, Article ' + NUM(a['n'])), x=None,   # the search text is built in the browser from tx + nt
                 k='%s %s %s نظام العمل' % (a['t'], NUM(a['n']), a.get('part', '').split(':')[-1]), st=a['st'], tx=a.get('x', ''), u=src['source'])
        del d['x']
        if a['st'] != 'orig': d['nt'] = a.get('notes', [])
        if a.get('into'): d['into'] = a['into']
        docs.append(d)
    return docs

def kb_docs():
    docs = []
    for a in ARTICLES:
        for h in a['body']:
            har, hen, tar, ten = h
            docs.append(dict(c='a', t=pair(a['ar'] + ' · ' + har, a['en'] + ' · ' + hen), k=har + ' ' + hen, x=pair(tar, ten), u='blog-%s.html' % a['slug'], r=a.get('refs', '')))
    for p in POLICIES:
        pur = p['purpose']
        docs.append(dict(c='p', t=pair(p['ar'], p['en']), x=pair(pur[0], pur[1]) if isinstance(pur, (list, tuple)) else pair(pur, pur), u='policy-%s.html' % p['slug'], r=p.get('refs', '')))
    for g in GROUPS:
        for ar, en, dar, den in g[3]:
            docs.append(dict(c='g', t=pair(ar, en), x=pair(dar, den), u='knowledge.html'))
    return docs

TAG = re.compile(r'<[^>]+>')
def spans(s):   # '<span class="ar">…</span><span class="en">…</span>' → [ar, en]
    ar = re.search(r'<span class="ar">(.*?)</span>', s, re.S); en = re.search(r'<span class="en">(.*?)</span>', s, re.S)
    clean = lambda m: html.unescape(TAG.sub('', m.group(1))).strip() if m else ''
    a, e = clean(ar), clean(en)
    if not a and not e: a = e = html.unescape(TAG.sub('', s)).strip()
    return [a or e, e or a]

PAGES = [  # file, [ar, en] title, [ar, en] what it is, words people use for it
    ('index.html', ['الصفحة الرئيسية', 'Home'], ['نظرة عامة على وعد: نظام سعودي للمنشآت يجمع الموارد البشرية والرواتب والمالية والمبيعات والمشتريات والمخزون والمشاريع، بالعربي والإنجليزي.', 'An overview of Waad: a Saudi system that brings HR and payroll, finance, sales, purchasing, inventory and projects together, in Arabic and English.'], 'وعد نظام مميزات'),
    ('modules.html', ['الأقسام', 'Modules'], ['تفاصيل أقسام وعد: الموارد البشرية والرواتب، المالية والمحاسبة، المبيعات والتسويق، المشتريات، المخزون، والمشاريع.', 'The details of each module: HR and payroll, finance and accounting, sales and marketing, purchasing, inventory and projects.'], 'اقسام مميزات خدمات modules features'),
    ('pricing.html', ['الباقات والأسعار', 'Plans and prices'], ['أسعار باقات أساس ونمو وريادة، وحاسبة السعر حسب عدد الموظفين، والدفع الشهري أو السنوي.', 'The prices of the Asas, Numow and Riyada plans, a calculator by number of employees, and monthly or yearly payment.'], 'سعر اسعار باقه اشتراك تكلفه كم price cost plan'),
    ('tools.html', ['الحاسبات المجانية', 'Free calculators'], ['حاسبات مجانية: نهاية الخدمة، صافي الراتب، التأمينات، العمل الإضافي، رصيد الإجازة، الإجازة المرضية، الإشعار، الضريبة، نطاقات، وحاسبات مالية.', 'Free calculators: end of service, net salary, GOSI, overtime, leave balance, sick leave, notice, VAT, Nitaqat, and finance calculators.'], 'حاسبه احسب حساب calculator calculate'),
    ('knowledge.html', ['مركز وعد للمعرفة', 'Waad knowledge centre'], ['أدلة نظام العمل والمالية، ومكتبة السياسات، والأوصاف الوظيفية، ومسرد المصطلحات.', 'Guides to the Labor Law and finance, a policy library, job descriptions and a glossary.'], 'مقالات ادله معرفه وصف وظيفي articles guides job description'),
    ('security.html', ['وثيقة الأمان وحماية البيانات', 'Security and data protection'], ['أين تُحفظ البيانات، وعزل كل منشأة، والصلاحيات، والدخول، وما يراه فريق وعد، والسجلات، والنسخ الاحتياطي، وحقوقك في بياناتك، وكيف يطبق وعد نظام العمل والتأمينات والضريبة ونطاقات.', 'Where data is stored, company isolation, permissions, sign-in, what the Waad team sees, logs, backups, your rights over your data, and how Waad applies the Labor Law, GOSI, VAT and Nitaqat.'], 'امان حمايه خصوصيه بيانات تشفير نسخ احتياطي توافق انظمه security privacy data backup encryption compliance'),
    ('contact.html', ['تواصل معنا والأسئلة الشائعة', 'Contact and FAQ'], ['الأسئلة الشائعة وطرق التواصل مع فريق وعد بالواتساب أو الإيميل.', 'Common questions and how to reach the Waad team by WhatsApp or e-mail.'], 'تواصل اتصال رقم واتساب ايميل جوال دعم contact whatsapp email phone'),
    ('industries.html', ['وعد حسب القطاع', 'Waad by industry'], ['كيف يخدم وعد كل قطاع: التجارة، المقاولات، الخدمات، المطاعم وغيرها.', 'How Waad serves each industry: trade, contracting, services, restaurants and more.'], 'قطاع نشاط industry'),
    ('updates.html', ['ما الجديد', 'What\'s new'], ['آخر الإضافات والتحسينات في وعد.', 'The latest additions and improvements to Waad.'], 'جديد تحديث اصدار new update'),
]

def site_docs():
    docs = []
    for f, t, x, k in PAGES:
        docs.append(dict(c='s', t=t, x=x, k=k, u=f))
    for name in sorted(os.listdir(os.path.join(D, 'pages'))):
        if not name.endswith('.html'): continue
        src = siteconf.apply(open(os.path.join(D, 'pages', name), encoding='utf-8').read(), SC)
        page = 'index.html' if name == 'home.html' else name
        for m in re.finditer(r'<details[^>]*>\s*<summary>(.*?)</summary>(.*?)</details>', src, re.S):
            docs.append(dict(c='f', t=spans(m.group(1)), x=spans(m.group(2)), u=page + ('#faq' if name == 'contact.html' else '')))
    return docs

def sec_points():
    """the security page's sections: {section number: [[ar, en] of each point]}"""
    src = siteconf.apply(open(os.path.join(D, 'pages', 'security.html'), encoding='utf-8').read(), SC)
    out = {}
    for h in re.split(r'<h2[^>]*>', src)[1:]:
        n = re.search(r'(\d+)\.', h)
        if not n: continue
        body = h[h.index('</h2>'):]
        pts = re.findall(r'<(?:p|li|article)[^>]*>(.*?)</(?:p|li|article)>', re.sub(r'<h3>.*?</h3>', '', body, flags=re.S), re.S)
        out[int(n.group(1))] = [all_spans(x) for x in pts if '<span class="ar">' in x]
    return out
def all_spans(s):   # a point broken by a link: its Arabic halves joined, its English halves joined
    c = lambda k: re.sub(r'\s+', ' ', ' '.join(html.unescape(TAG.sub('', x)) for x in re.findall(r'<span class="%s">(.*?)</span>' % k, s, re.S))).strip()
    return [c('ar'), c('en')]

def fact_docs(app):
    """kb/rasheed.py: the questions people ask, each with the text of its source (written once, taken from there)"""
    art = {a['slug']: a for a in ARTICLES}; faq = {d['t'][0]: d for d in site_docs() if d['c'] == 'f'}; sec = sec_points()
    glo = {ar: (ar, en, dar, den) for g in GROUPS for ar, en, dar, den in g[3]}
    out = []
    for f in FACTS:
        fid, pats, content, o = f
        if o.get('only') == ('site' if app else 'app'): continue
        t = x = None; ref = o.get('r', ''); u = o.get('u', '')
        if isinstance(content, tuple): x = list(content)
        else:
            parts = []
            for c in [content] if isinstance(content, str) else content:
                k, _, v = c.partition(':')
                if k == 'a': sl, _, i = v.rpartition('/'); a = art[sl]; h = a['body'][int(i)]; parts.append((h[2], h[3])); t = t or [a['ar'] + ' · ' + h[0], a['en'] + ' · ' + h[1]]; ref = ref or a.get('refs', ''); u = u or 'blog-%s.html' % sl
                elif k == 'g': g = glo[v]; parts.append((g[2], g[3])); t = t or [g[0], g[1]]; u = u or 'knowledge.html'
                elif k == 'f': d = faq[v]; parts.append(tuple(d['x'])); t = t or d['t']; u = u or d['u']
                elif k == 's': n, i = v.split('/'); parts.append(tuple(sec[int(n)][int(i)])); u = u or 'security.html'
                else: raise SystemExit('kb/rasheed.py %s: %s' % (fid, c))
            x = [' '.join(p[0] for p in parts), ' '.join(p[1] for p in parts)]
        if fid in TEXTS: x = list(TEXTS[fid])
        if o.get('t'): t = list(o['t'])
        if not t or not all(x): raise SystemExit('kb/rasheed.py %s: no title or text' % fid)
        d = dict(c='k', i=fid, m=PAT(pats), t=t, x=x, u=u, r=ref)
        for a_, b_ in (('law', 'n'), ('fam', 'f'), ('go', 'go')):
            if o.get(a_): d[b_] = o[a_]
        out.append(d)
    return out

def model(app):   # kb/rasheed_model.json (node site/assistant_model.js): the website keeps only the topics it can answer
    m = json.load(open(os.path.join(D, 'kb', 'rasheed_model.json'), encoding='utf-8'))
    facts = fact_docs(app); ids = {d['i'] for d in facts}
    keep = lambda i: i[5:] in ids if i.startswith('fact:') else app or i.startswith(('price:', 'calc:', 'out', 'law:'))
    return dict(c=[x for x in m['c'] if keep(x[0])], q={k: v for k, v in DATA.items() if app or k.startswith(('price:', 'calc:'))}, g=[x.split() for x in SAME], a={'law:%d' % n: list(t) for n, t in LAWQ.items()}, w=[[PAT(p), i] for p, i in LEAD if i.startswith('law:') or (app and i.startswith(('route:', 'data:', 'svc:'))) or i.startswith(('price:', 'ask:')) or i[5:] in ids],
                u=[i for i in SURE if i in ids], n={k: [list(t) for t in v] for k, v in FOLLOW.items()},
                k={f[0]: (f[2] if isinstance(f[2], str) else f[2][0] if isinstance(f[2], list) else '').rpartition('/')[0] or ('m%s' % f[3]['law'] if f[3].get('law') else '') for f in FACTS if f[0] in ids},
                l=[d['i'] for d in facts if d.get('n') or 'نظام' in (d.get('r') or '') or 'هيئة' in (d.get('r') or '') or 'وزار' in (d.get('r') or '')])

def dump(docs): return json.dumps(docs, ensure_ascii=False, separators=(',', ':'))

def build():
    kb = kb_docs() + law_docs()
    head = '/* generated by site/assistant_index.py from Waad\'s own published texts — do not edit */\n'
    open(os.path.join(D, '..', 'app', 'src', 'assistant_kb.js'), 'w', encoding='utf-8').write("'use strict';\n" + head + 'const AKB = ' + dump(fact_docs(True) + kb) + ';\n')
    open(os.path.join(D, 'assistant-kb.js'), 'w', encoding='utf-8').write(head + 'window.AKB = ' + dump(fact_docs(False) + site_docs() + kb) + ';\nwindow.AKM = ' + dump(model(False)) + ';\n')
    eng = open(os.path.join(D, '..', 'app', 'src', 'assistant_engine.js'), encoding='utf-8').read()
    ui = siteconf.apply(open(os.path.join(D, 'assistant_site.js'), encoding='utf-8').read(), SC, js=True)
    if SC['layout'] == 'subdomains': ui = ui.replace("'app/?", "'" + SC['app_url'] + '?')   # the system on its own subdomain
    open(os.path.join(D, 'assistant.js'), 'w', encoding='utf-8').write(head + eng + '\n' + ui)
    write_app_screens()
    return len(kb)

if __name__ == '__main__':
    print('assistant docs:', build())

# ---------- the system's own screens, read from the code: title, what it is for, and the buttons on it ----------
APP = os.path.join(D, '..', 'app')
def _en_map():
    m = {}
    for ln in open(os.path.join(APP, 'i18n', 'en.tsv'), encoding='utf-8'):
        if '\t' in ln: a, b = ln.rstrip('\n').split('\t', 1); m[a] = b
    return m
def _clean(s):
    s = re.sub(r"\$\{esc\(tr\('([^']*)'\)\)\}|\$\{tr\('([^']*)'\)\}|\$\{esc\('([^']*)'\)\}", lambda m: m.group(1) or m.group(2) or m.group(3) or '', s)
    s = re.sub(r'\$\{[^{}]*(\{[^{}]*\}[^{}]*)*\}', '', s)
    s = html.unescape(TAG.sub('', s))
    return re.sub(r'\s+', ' ', s).strip(' ·:،')
def _en(ar, em):
    if not ar: return ''
    if ar in em: return em[ar]
    # tr() translates each Arabic run; do the same for runs separated by punctuation
    out = re.sub(r'[؀-ۿ][؀-ۿ\s]*[؀-ۿ]|[؀-ۿ]', lambda m: em.get(m.group(0).strip(), m.group(0)), ar)
    return out if not re.search(r'[؀-ۿ]', out) else ''
def app_screens():
    em, out = _en_map(), []
    for name in sorted(os.listdir(os.path.join(APP, 'src'))):
        if not name.endswith('.js') or name.startswith('assistant'): continue
        src = open(os.path.join(APP, 'src', name), encoding='utf-8').read()
        for m in re.finditer(r"^VIEWS\['(#/[a-z0-9/_-]+)'\]\s*=", src, re.M):
            route, body = m.group(1), src[m.end(): m.end() + 9000]
            nxt = re.search(r"^(VIEWS\[|function |async function |const [A-Z])", body, re.M)
            if nxt: body = body[:nxt.start()]
            h1 = re.search(r'<h1>(.*?)</h1>', body, re.S)
            if not h1: continue
            title = _clean(h1.group(1))
            if not title or len(title) > 60: continue
            after = body[h1.end(): h1.end() + 2500]
            desc = re.search(r'<div class="muted[^"]*">(.*?)</div>', after, re.S)
            d = _clean(desc.group(1)) if desc else ''
            d = re.sub(r'^[–·→\s]+', '', d)
            if len(d.split()) < 3 or re.search(r'[–:]$|: ·|^قيد ·|التحميل', d): d = ''   # what is left of a line made of figures is no description
            btns, seen = [], set()
            for b in re.finditer(r'<button[^>]*class="btn[^"]*"[^>]*id="([a-z0-9_-]+)"[^>]*>(.*?)</button>', after, re.S):
                lab = _clean(b.group(2))
                if lab in ('حفظ', 'عرض', 'تطبيق', 'بحث', 'إلغاء', 'إغلاق', 'تحديث', '×'): continue   # generic form buttons are not tasks
                if lab and len(lab) <= 40 and b.group(1) not in seen: seen.add(b.group(1)); btns.append([b.group(1), lab, _en(lab, em)])
            out.append(dict(r=route, t=[title, _en(title, em)], d=[d[:300], _en(d, em)[:300]], b=btns[:6]))
    return out

def write_app_screens():
    sc = app_screens()
    p = os.path.join(APP, 'src', 'assistant_kb.js'); s = open(p, encoding='utf-8').read()
    s = re.sub(r'\nconst AKP = .*', '', s, flags=re.S)
    open(p, 'w', encoding='utf-8').write(s.rstrip('\n') + '\nconst AKP = ' + dump(sc) + ';\nconst AKR = ' + dump([[PAT(a), b] for a, b in ROUTES]) + ';\nconst AKM = ' + dump(model(True)) + ';\n')
    return len(sc)
