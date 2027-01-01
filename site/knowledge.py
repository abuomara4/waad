"""«مركز وعد للمعرفة» — renders the website's knowledge pages from the content in site/kb/*.py:
  knowledge.html (hub) · blog.html + blog-<slug>.html (guides) · policies.html + policy-<slug>.html (policy library)
  jobs.html (job descriptions by department) · glossary.html (company glossary by department) · updates.html (what's new)
Edit the content in site/kb/, never the built pages. Legal figures are cited and checked against the official Labor Law."""
from html import escape as e
import json, os, re, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'tools'))
import siteconf
BASE = siteconf.load()['site_url']   # config/site.json
from kb.articles import ARTICLES, CATS, HR_CATS
from kb.policies import POLICIES
from kb.jobs import DEPTS
from kb.glossary import GROUPS
from kb.changelog import RELEASES
from kb.news import NEWS
from kb.dates import DATES_2027

def bi(ar, en, tag='span'):
    return '<%s class="ar">%s</%s><%s class="en">%s</%s>' % (tag, e(ar), tag, tag, e(en), tag)

def hero(ar, en, sar, sen, crumb=None):
    c = '<a class="small kn-crumb" href="%s">%s</a>' % (crumb[0], bi(*crumb[1:])) if crumb else ''
    return '<div class="phero"><div class="wrap">%s<h1>%s</h1><p>%s</p></div></div>\n' % (c, bi(ar, en), bi(sar, sen))

KD = [('hr', 'الموارد البشرية', 'Human resources'), ('fin', 'المالية والمحاسبة', 'Finance and accounting'), ('sales', 'المبيعات والعملاء', 'Sales and customers'),
      ('purch', 'المشتريات', 'Purchasing'), ('stock', 'المخزون والمستودعات', 'Inventory and warehouses'), ('proj', 'المشاريع', 'Projects'), ('it', 'التقنية والبيانات', 'IT and data'),
      ('admin', 'الشؤون الإدارية', 'Administration'), ('ops', 'السلامة والتشغيل', 'Safety and operations')]
adept = lambda a: 'hr' if a['cat'] in HR_CATS else a['cat']
def tabs(counts, labels):
    b = '<button type="button" data-kd="" aria-pressed="true">%s <span class="num">%d</span></button>' % (bi('الكل', 'All'), sum(counts.values()))
    b += ''.join('<button type="button" data-kd="%s" aria-pressed="false">%s <span class="num">%d</span></button>' % (d, bi(ar, en), counts[d]) for d, ar, en in labels if counts.get(d))
    return '<nav class="kn-tabs" aria-label="departments">%s</nav>' % b
TABS_JS = """<script>(function(){var bs=document.querySelectorAll('[data-kd]');if(!bs.length)return;function go(d){bs.forEach(function(b){b.setAttribute('aria-pressed',b.dataset.kd===d?'true':'false')});
document.querySelectorAll('[data-kd-item]').forEach(function(x){x.hidden=!!d&&x.dataset.kdItem!==d});document.querySelectorAll('[data-kd-group]').forEach(function(g){g.hidden=!g.querySelector('[data-kd-item]:not([hidden])')});}
bs.forEach(function(b){b.addEventListener('click',function(){go(b.dataset.kd);if(history.replaceState)history.replaceState(null,'',b.dataset.kd?'#'+b.dataset.kd:location.pathname)})});
function fromHash(){var h=location.hash.slice(1);if(h&&document.querySelector('[data-kd="'+h+'"]'))go(h);}fromHash();window.addEventListener('hashchange',fromHash);})();</script>"""
# one job description printed alone, with the Waad letterhead
PRINT_ONE_JS = """<script>(function(){document.querySelectorAll('[data-print-one]').forEach(function(b){b.addEventListener('click',function(e){e.preventDefault();var d=b.closest('details');d.open=true;d.classList.add('print-me');document.body.classList.add('print-one');
window.print();setTimeout(function(){d.classList.remove('print-me');document.body.classList.remove('print-one')},400)})})})();</script>"""
# the button asks what to print when the page has both a text and a calculator (layout.html, data-pr-open)
PRINT_BTN = '<div class="kn-tools"><button class="btn line" type="button" data-pr-open>%s</button></div>' % bi('طباعة أو حفظ PDF', 'Print or save as PDF')
JUMP_BTN = '<div class="kn-tools" style="gap:10px;flex-wrap:wrap"><a class="btn gold" href="#calc">%s</a><button class="btn line" type="button" data-pr-open>%s</button></div>' % (bi('الانتقال إلى الحاسبة ↓', 'Go to the calculator ↓'), bi('طباعة أو حفظ PDF', 'Print or save as PDF'))
# the references are Arabic names of laws and practices; the other languages read them in English (kb/refs_en.json)
REF_EN = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'kb', 'refs_en.json'), encoding='utf-8'))
ref = lambda t: bi(t, REF_EN.get(t, t))

HUB = ('knowledge.html', 'مركز وعد للمعرفة', 'Waad Knowledge Centre')
NOTE = '<p class="small kn-note">%s</p>' % bi('محتوى إرشادي عام، راجعناه على النص الرسمي لنظام العمل المنشور من وزارة الموارد البشرية (بتعديلاته حتى 2025). المرجع النهائي هو النظام ولوائحه والمنصات الرسمية، فراجع المختص قبل أي قرار.',
                                              'General guidance checked against the official Labor Law text published by the Ministry of Human Resources (amended to 2025). The final reference is the law, its regulations and the official platforms; consult a specialist before any decision.')
NOTE_BIZ = '<p class="small kn-note">%s</p>' % bi('محتوى إرشادي عام مبني على ما تنشره هيئة الزكاة والضريبة والجمارك والممارسات المحاسبية المتعارف عليها. المرجع النهائي هو الأنظمة واللوائح الرسمية، فراجع محاسبك أو مستشارك الضريبي قبل أي قرار.',
                                                  'General guidance based on what the Zakat, Tax and Customs Authority publishes and on accepted accounting practice. The final reference is the official regulations; consult your accountant or tax adviser before any decision.')
CTA = '<div class="kn-cta card">%s<a class="btn gold" href="request.html?t=trial">%s</a></div>' % (
    bi('طبق هذا تلقائيا في منشأتك: وعد يحسب الإجازات والرواتب والمكافآت وينبهك قبل كل موعد', 'Apply this automatically: Waad calculates leave, payroll and awards and alerts you before every deadline', 'p'),
    bi('اطلب تجربة وعد مجانا 14 يوما', 'Request a free 14-day trial of Waad'))
# one search for every long list of the website (0389): the box; its script is in layout.html (KN_FIND), for every page and every language
SEARCH = '<input class="kn-search" type="search" placeholder="ابحث… / Search…" aria-label="search" data-kn-search>'
SEARCH_JS = ''

def hub():
    n_art, n_pol, n_job, n_term = len(ARTICLES), len(POLICIES), sum(len(d[3]) for d in DEPTS), sum(len(g[3]) for g in GROUPS)
    tiles = [('blog.html', 'الأدلة والمقالات', 'Guides and articles', '%d دليلا ومقالا لكل قسم: الموارد البشرية والمالية والمبيعات والمشتريات والمخزون والمشاريع والتقنية' % n_art, '%d practical guides on hiring, pay, leave, ending employment, tax and operations, with the articles of law' % n_art),
             ('policies.html', 'مكتبة السياسات', 'Policy library', '%d سياسة لكل الأقسام: الغرض والنطاق والأحكام والإجراءات والمسؤوليات، جاهزة للطباعة أو حفظ PDF' % n_pol, '%d detailed policies: purpose, scope, rules, procedures and responsibilities, ready to print and adapt' % n_pol),
             ('jobs.html', 'دليل الوظائف', 'Job guide', '%d وصفا وظيفيا احترافيا في 13 إدارة: الغرض والمهام والمتطلبات ومؤشرات الأداء، ولكل وظيفة طباعة أو PDF' % n_job, '%d job descriptions across all departments: tasks, requirements and KPIs' % n_job),
             ('glossary.html', 'قاموس المنشأة', 'Company glossary', '%d مصطلح في الموارد البشرية والامتثال والمالية والمبيعات والمشتريات والمخزون والمشاريع' % n_term, '%d terms across HR, compliance, finance, sales, purchasing, inventory and projects' % n_term),
             ('tools.html', 'حاسبات وعد', 'Waad calculators', 'حاسبات لكل قسم: الموارد البشرية والمالية والمبيعات والمخزون والمشاريع', 'Calculators for every department: HR, finance, sales, inventory and projects'),
             ('news.html', 'أخبار الأنظمة', 'Regulation news', 'قرارات وأنظمة رسمية تهم المنشآت، بمصادرها', 'Official decisions and laws that matter to companies, with sources'),
             (DATES_PAGE[0], DATES_PAGE[1], DATES_PAGE[2], 'مواعيد التوطين ونطاقات والتأمينات ورخص العمل، بمصادرها الرسمية', 'Dates for localization, Nitaqat, GOSI and work permits, with official sources'),
             ('updates.html', 'ما الجديد في وعد', 'What\'s new in Waad', 'كل تحديثات النظام بتواريخها منذ إطلاقه', 'Every update to the system, dated, since launch')]
    cards = ''.join('<a class="card kn-tile" href="%s"><h3>%s</h3><p>%s</p></a>' % (h, bi(a, b), bi(c, d)) for h, a, b, c, d in tiles)
    latest = ''.join('<li><a href="blog-%s.html">%s</a></li>' % (x['slug'], bi(x['ar'], x['en'])) for x in ARTICLES[:6])
    return (hero('مركز وعد للمعرفة', 'Waad Knowledge Centre', 'دليلك العملي لإدارة منشأتك في السعودية: نظام العمل والرواتب والمالية والمبيعات والمشتريات والمخزون، بمراجع نظامية محدثة وحاسبات مجانية',
                 'Your practical guide to running a company in Saudi Arabia: the Labor Law, payroll, finance, sales, purchasing and inventory, with up-to-date legal references and free calculators')
            + '<section><div class="wrap"><div class="grid g3">%s</div><div class="card" style="margin-top:18px"><h3>%s</h3><ul class="kn-list">%s</ul></div>%s</div></section>' % (cards, bi('أدلة مختارة', 'Selected guides'), latest, NOTE))

def blog():
    groups = ''
    for k_, ar, en in CATS:
        d = 'hr' if k_ in HR_CATS else k_
        items = ''.join('<a class="card kn-tile" data-kn-item data-kd-item="%s" href="blog-%s.html"><h3>%s</h3><p>%s</p></a>' % (d, a['slug'], bi(a['ar'], a['en']), bi(a['sar'], a['sen'])) for a in ARTICLES if a['cat'] == k_)
        if items: groups += '<div data-kn-group data-kd-group><h2 class="kn-h">%s</h2><div class="grid g2">%s</div></div>' % (bi(ar, en), items)
    counts = {}
    for a in ARTICLES: counts[adept(a)] = counts.get(adept(a), 0) + 1
    return (hero('الأدلة والمقالات', 'Guides and articles', 'أدلة عملية لكل قسم في منشأتك: الموارد البشرية والمالية والمبيعات والمشتريات والمخزون والمشاريع والتقنية، بمراجعها', 'Practical guides for every department: HR, finance, sales, purchasing, inventory, projects and IT, with their references')
            + '<section><div class="wrap">%s%s%s%s</div></section>%s%s' % (tabs(counts, KD), SEARCH, groups, NOTE, SEARCH_JS, TABS_JS))

def ld(obj):
    return '<script type="application/ld+json">%s</script>' % json.dumps(obj, ensure_ascii=False).replace('</', '<\\/')

def crumbs(*items):
    return {'@type': 'BreadcrumbList', 'itemListElement': [{'@type': 'ListItem', 'position': i + 1, 'name': n, 'item': BASE + u} for i, (n, u) in enumerate(items)]}

# guides that carry their calculator (SEO, 2026-12-11): one page that explains and computes, with the forms and the script
# taken from pages/tools.html so they never drift; the title names the calculator
TOOL_FOR = {'end-of-service': ('teos', 'حاسبة مكافأة نهاية الخدمة وطريقة حسابها'), 'annual-leave': ('tleave', 'حاسبة الإجازة السنوية: 21 يوما أو 30'),
            'gosi': ('tgosi', 'حاسبة التأمينات الاجتماعية: حصة المنشأة والموظف'), 'overtime': ('tot', 'حاسبة أجر العمل الإضافي في نظام العمل'),
            'notice-period': ('tnot', 'حاسبة مهلة الإشعار عند إنهاء العقد'), 'sick-leave': ('tsick', 'حاسبة أجر الإجازة المرضية وحدودها'),
            'nitaqat': ('tnit', 'حاسبة نطاقات: نسبة التوطين في منشأتك'), 'vat': ('tvat', 'حاسبة ضريبة القيمة المضافة للمنشآت'),
            'probation': ('tprob', 'حاسبة فترة التجربة بعد تعديلات نظام العمل')}
_TOOLS = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'pages', 'tools.html'), encoding='utf-8').read()
_TOOLS_JS = _TOOLS[_TOOLS.index('<script>\n(function () {\n  var emb'):]
_TOOLS_JS = _TOOLS_JS[:_TOOLS_JS.index('</script>') + 9]
def tool_block(slug):
    if slug not in TOOL_FOR: return ''
    tid = TOOL_FOR[slug][0]
    m = re.search(r'<form class="card tool" hidden id="%s".*?</form>' % tid, _TOOLS, re.S)
    form = m.group(0).replace(' hidden id=', ' id=', 1)
    return ('<section style="padding-top:0;padding-bottom:0" id="calc"><div class="wrap kn-tool" style="max-width:860px"><div class="tools tone">%s</div>'
            '<p class="small kn-est">%s <a href="tools.html#%s">%s</a></p></div></section>' % (form, bi('نتائج تقديرية للاسترشاد، والتفاصيل والاستثناءات في نص الدليل.', 'Estimates for guidance; the details and exceptions are in the text of the guide.'), tid, bi('كل حاسبات وعد ←', 'All Waad calculators →')))

def article(a):
    cat = next(c for c in CATS if c[0] == a['cat'])
    schema = ld({'@context': 'https://schema.org', '@graph': [
        {'@type': 'Article', 'headline': a['ar'], 'alternativeHeadline': a['en'], 'description': a['sar'], 'inLanguage': ['ar', 'en'],
         'articleSection': cat[1], 'url': BASE + 'blog-%s.html' % a['slug'], 'citation': a['refs'],
         'publisher': {'@type': 'Organization', 'name': 'وعد Waad', 'url': BASE}, 'author': {'@type': 'Organization', 'name': 'وعد Waad'}},
        crumbs(('مركز وعد للمعرفة', 'knowledge.html'), ('الأدلة والمقالات', 'blog.html'), (a['ar'], 'blog-%s.html' % a['slug']))]})
    body = ''.join('<h2>%s</h2><p>%s</p>' % (bi(h1, h2), bi(p1, p2)) for h1, h2, p1, p2 in a['body'])
    rel = [x for x in ARTICLES if x['cat'] == a['cat'] and x is not a] + [x for x in ARTICLES if x['cat'] != a['cat']]
    more = ''.join('<li><a href="blog-%s.html">%s</a></li>' % (x['slug'], bi(x['ar'], x['en'])) for x in rel[:5])
    return (hero(a['ar'], a['en'], a['sar'], a['sen'], ('blog.html', 'الأدلة والمقالات', 'Guides and articles'))
            + '<section><div class="wrap kn-art"><article class="card kn-policy">%s<div class="kn-cat">%s</div>%s<p class="kn-ref"><b>%s</b> %s</p>%s</article></div></section>%s<section><div class="wrap kn-art">%s<div class="card kn-more"><h3>%s</h3><ul class="kn-list">%s</ul></div></div></section>' % (
                JUMP_BTN if a['slug'] in TOOL_FOR else PRINT_BTN, bi(cat[1], cat[2]), body, bi('المرجع:', 'Reference:'), ref(a['refs']), NOTE if a['cat'] in HR_CATS else NOTE_BIZ, tool_block(a['slug']), CTA, bi('أدلة ذات صلة', 'Related guides'), more) + schema
            + (_TOOLS_JS if a['slug'] in TOOL_FOR else ''))

def policies():
    groups, counts = '', {}
    for p in POLICIES: counts[p['dept']] = counts.get(p['dept'], 0) + 1
    for d, ar, en in KD:
        items = ''.join('<a class="card kn-tile" data-kn-item data-kd-item="%s" href="policy-%s.html"><h3>%s</h3><p>%s</p></a>' % (d, p['slug'], bi(p['ar'], p['en']), bi(*p['purpose'])) for p in POLICIES if p['dept'] == d)
        if items: groups += '<div data-kn-group data-kd-group><h2 class="kn-h">%s</h2><div class="grid g2">%s</div></div>' % (bi(ar, en), items)
    return (hero('مكتبة السياسات', 'Policy library', 'سياسات جاهزة لكل قسم: الغرض والنطاق والأحكام والإجراءات والمسؤوليات والمرجع، للطباعة أو حفظ PDF', 'Ready policies for every department: purpose, scope, provisions, procedures, responsibilities and references, to print or save as PDF')
            + '<section><div class="wrap">%s%s%s%s</div></section>%s%s' % (tabs(counts, KD), SEARCH, groups, NOTE, SEARCH_JS, TABS_JS))

def policy(p):
    ol = lambda xs: '<ol>%s</ol>' % ''.join('<li>%s</li>' % bi(a, b) for a, b in xs)
    sec = lambda ar, en, inner: '<h2>%s</h2>%s' % (bi(ar, en), inner)
    body = (sec('الغرض', 'Purpose', '<p>%s</p>' % bi(*p['purpose'])) + sec('النطاق', 'Scope', '<p>%s</p>' % bi(*p['scope']))
            + sec('الأحكام', 'Provisions', ol(p['prov'])) + sec('الإجراءات', 'Procedures', ol(p['proc'])) + sec('المسؤوليات', 'Responsibilities', ol(p['resp']))
            + sec('الاعتماد والمراجعة', 'Approval and review', '<p>%s</p>' % bi('تعتمد هذه السياسة من الإدارة العليا، وتراجع سنويا أو عند تعديل الأنظمة، وتربط بلائحة تنظيم العمل المعتمدة في المنشأة.', 'Approved by senior management, reviewed yearly or when the law changes, and linked to the company\'s approved work regulations.')))
    schema = ld({'@context': 'https://schema.org', '@graph': [{'@type': 'Article', 'headline': p['ar'], 'alternativeHeadline': p['en'], 'description': p['purpose'][0], 'inLanguage': ['ar', 'en'],
        'url': BASE + 'policy-%s.html' % p['slug'], 'publisher': {'@type': 'Organization', 'name': 'وعد Waad', 'url': BASE}},
        crumbs(('مركز وعد للمعرفة', 'knowledge.html'), ('مكتبة السياسات', 'policies.html'), (p['ar'], 'policy-%s.html' % p['slug']))]})
    return schema + (hero(p['ar'], p['en'], 'نموذج سياسة قابل للتعديل', 'An adaptable policy template', ('policies.html', 'مكتبة السياسات', 'Policy library'))
            + '<section><div class="wrap kn-art"><article class="card kn-policy"><div class="kn-tools"><button class="btn line" type="button" data-pr-open>%s</button></div>%s<p class="kn-ref"><b>%s</b> %s</p>%s</article>%s</div></section>' % (
                bi('طباعة أو حفظ PDF', 'Print or save as PDF'), body, bi('المرجع:', 'Reference:'), ref(p['refs']), NOTE, CTA))

def jobs():
    groups, counts = '', {}
    for k_, ar, en, js in DEPTS:
        counts[k_] = len(js)
        items = ''.join(('<details class="card kn-d" data-kn-item data-kd-item="%s" id="job-%s"><summary><b>%s</b></summary><div class="kn-tools"><button class="btn line" type="button" data-print-one>%s</button></div>'
            '<div class="kn-cat">%s</div><p>%s</p><h4>%s</h4><ul>%s</ul><h4>%s</h4><ul>%s</ul><h4>%s</h4><ul>%s</ul></details>') % (
            k_, j['en'].lower().replace(' ', '-').replace('(', '').replace(')', '').replace(',', ''), bi(j['ar'], j['en']), bi('طباعة أو حفظ PDF', 'Print or save as PDF'), bi(ar, en),
            bi(j['par'], j['pen']), bi('المهام والمسؤوليات', 'Tasks and responsibilities'), ''.join('<li>%s</li>' % bi(*t) for t in j['tasks']),
            bi('المتطلبات', 'Requirements'), ''.join('<li>%s</li>' % bi(*t) for t in j['req']), bi('مؤشرات الأداء', 'KPIs'), ''.join('<li>%s</li>' % bi(*t) for t in j['kpi'])) for j in js)
        groups += '<div data-kn-group data-kd-group><h2 class="kn-h">%s</h2>%s</div>' % (bi(ar, en), items)
    labels = [(k_, ar, en) for k_, ar, en, _ in DEPTS]
    return (hero('دليل الوظائف', 'Job guide', '%d وصفا وظيفيا احترافيا في %d إدارة: الغرض والمهام والمتطلبات ومؤشرات الأداء، ولكل وظيفة طباعة أو PDF' % (sum(counts.values()), len(DEPTS)),
                 '%d professional job descriptions in %d departments: purpose, tasks, requirements and KPIs, each printable or as a PDF' % (sum(counts.values()), len(DEPTS)))
            + '<section><div class="wrap kn-art">%s%s%s%s</div></section>%s%s%s' % (tabs(counts, labels), SEARCH, groups, CTA, SEARCH_JS, TABS_JS, PRINT_ONE_JS))

def glossary():
    groups = ''
    for k, ar, en, terms in GROUPS:
        rows = ''.join('<div class="kn-g" data-kn-item><h3>%s <span>%s</span></h3><p>%s</p></div>' % (e(a), e(b), bi(c, d)) for a, b, c, d in terms)
        groups += '<div class="card" data-kn-group><h2 class="kn-h">%s</h2>%s</div>' % (bi(ar, en), rows)
    terms = [{'@type': 'DefinedTerm', 'name': a, 'alternateName': b, 'description': c} for _, _, _, ts in GROUPS for a, b, c, d in ts]
    schema = ld({'@context': 'https://schema.org', '@type': 'DefinedTermSet', 'name': 'قاموس المنشأة — وعد', 'url': BASE + 'glossary.html', 'hasDefinedTerm': terms})
    return schema + (hero('قاموس المنشأة', 'Company glossary', 'معاني المصطلحات التي تحتاجها في الموارد البشرية والامتثال والمالية والمبيعات والمشتريات والمخزون والمشاريع', 'The terms you need across HR, compliance, finance, sales, purchasing, inventory and projects', (HUB[0],) + HUB[1:])
            + '<section><div class="wrap kn-art">%s%s%s%s</div></section>%s' % (PRINT_BTN, SEARCH, groups, NOTE, SEARCH_JS))

# the database's step numbers, «(0398، 0399)», belong to the team: the public page leaves them out (the record in kb/changelog.py keeps them)
NO_STEP = re.compile(r'\s*[(（]0\d{3}(?:\s*(?:[،,、–-]|and|و|to|إلى)?\s*0\d{3})*[)）]')
def updates():
    blocks = ''.join('<div class="card kn-rel" data-kn-item><div class="ud">%s</div><ul>%s</ul></div>' % (bi(d1, d2), ''.join('<li>%s</li>' % bi(NO_STEP.sub('', a), NO_STEP.sub('', b)) for a, b in items)) for d1, d2, items in RELEASES)
    return (hero('ما الجديد في وعد', 'What\'s new in Waad', 'كل تحديثات وعد منذ إطلاقه، وتصل لكل المشتركين تلقائيا وبدون رسوم', 'Every Waad update since launch; all reach every subscriber automatically at no cost', (HUB[0],) + HUB[1:])
            + '<section><div class="wrap kn-art">%s</div></section>' % (PRINT_BTN + SEARCH + blocks + CTA))

# a date gone by says so by itself, on the day, without a new build
PAST = '<span class="badge">%s</span>' % bi('انتهى الموعد', 'This date has passed')
PAST_JS = "<script>[].forEach.call(document.querySelectorAll('[data-past]'),function(x){x.hidden=!(new Date(x.getAttribute('data-past')+'T23:59:59+03:00')<new Date())})</script>"
MONTHS = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December']
def news_day(n):
    if not n['date']: return (0, 0, 0)
    dd, mm, yy = n['date'][1].split(); return (int(yy), MONTHS.index(mm) + 1, int(dd))
DATES_PAGE = ('dates-2027.html', 'تواريخ مهمة للموارد البشرية 2027', 'Important HR dates in 2027')
# the statutory dates of the year (kb/dates.py) as one timeline that prints on its own
DATES_CSS = """<style>.dt{list-style:none;margin:0;padding:0}.dt>li{padding:0 0 22px;margin:0;border:0}.dt>li:before{display:none!important}.dt .dtin{border-inline-start:3px solid var(--gold);padding-inline-start:16px}.dt time{display:block;font-weight:700;color:var(--gold);font-size:15px}
.dt h2{font-size:1.15rem;margin:.2em 0 .3em}.dt p{margin:0 0 6px}.dt .dtwho{background:#f6f8fb;border-radius:8px;padding:8px 12px}.dt .dtsrc a{display:inline-block;margin-inline-end:14px}@media print{.dt>li{break-inside:avoid;padding-bottom:9px}.dt h2{font-size:12pt}.dt p{font-size:9.5pt;margin-bottom:2px}.dt .dtwho{padding:3px 8px}}</style>"""
def dates():
    rows = ''.join('<li id="d%s"><div class="dtin"><time datetime="%s">%s</time><span data-past="%s" hidden>%s</span><h2>%s</h2><p>%s</p><p class="dtwho"><b>%s</b> %s</p><p class="small dtsrc">%s</p></div></li>' % (
        d['iso'], d['iso'], bi(*d['date']), d['iso'], PAST, bi(*d['title']), bi(*d['text']), bi('هل يخصك؟', 'Does it concern you?'), bi(*d['who']),
        ''.join('<a href="%s" target="_blank" rel="noopener">%s</a>' % (e(u), bi(*l)) for l, u in d['src'])) for d in DATES_2027)
    note = '<p class="small">%s</p>' % bi('راجعنا كل موعد على مصدره الرسمي في 27 ديسمبر 2026. المرجع هو نص المصدر، وقد تتغير المواعيد بقرار لاحق. الإجراءات تتم في المنصات الرسمية، ووعد نظام تقني خاص لا يمثل أي جهة حكومية.',
                                          'We checked every date on its official source on 27 December 2026. The text of the source prevails, and a later decision may change a date. The procedures are done on the official platforms; Waad is a private software system and represents no government body.')
    schema = ld({'@context': 'https://schema.org', '@graph': [
        {'@type': 'Article', 'headline': DATES_PAGE[1], 'alternativeHeadline': DATES_PAGE[2], 'inLanguage': ['ar', 'en'], 'url': BASE + DATES_PAGE[0],
         'publisher': {'@type': 'Organization', 'name': 'وعد Waad', 'url': BASE}, 'author': {'@type': 'Organization', 'name': 'وعد Waad'}},
        crumbs(('مركز وعد للمعرفة', 'knowledge.html'), (DATES_PAGE[1], DATES_PAGE[0]))]})
    return (hero(DATES_PAGE[1], DATES_PAGE[2], 'ثمانية مواعيد نظامية من نهاية 2026 حتى أكتوبر 2027: كل موعد بمصدره الرسمي وسطر يوضح هل يخص منشأتك',
                 'Eight statutory dates from the end of 2026 to October 2027: each with its official source and a line saying whether it concerns your company', (HUB[0],) + HUB[1:])
            + DATES_CSS + '<section><div class="wrap kn-art"><article class="card kn-policy">%s<ol class="dt">%s</ol>%s</article>%s</div></section>' % (PRINT_BTN, rows, note, CTA) + PAST_JS + schema)

def news():
    def line(k, ke, v): return '<p class="small"><b>%s:</b> %s</p>' % (bi(k, ke), bi(*v)) if v else ''
    blocks = ''.join('<div class="card kn-rel" data-kn-item><div class="ud">%s%s</div><h2 style="font-size:1.15rem;margin:.2em 0">%s</h2><p>%s</p>%s%s%s<p class="small"><a href="%s" target="_blank" rel="noopener">%s</a></p></div>' % (
        bi(n['kind'][0] + (' · ' + n['date'][0] if n['date'] else ''), n['kind'][1] + (' · ' + n['date'][1] if n['date'] else '')), ' <span data-past="%s" hidden>%s</span>' % (n['until'], PAST) if n.get('until') else '', bi(*n['title']), bi(*n['text']),
        line('السريان', 'In force', n['effective']), line('يخص', 'Concerns', n['who']), line('في وعد', 'In Waad', n['waad']), n['url'], bi('المصدر الرسمي: ' + n['source'][0], 'Official source: ' + n['source'][1])) for n in sorted(NEWS, key=news_day, reverse=True))
    note = '<p class="small">%s</p>' % bi('ملخصات للتعريف، والمرجع هو النص في المصدر الرسمي. وعد نظام تقني خاص ولا يمثل أي جهة حكومية.', 'Summaries for information; the text at the official source prevails. Waad is a private software system and represents no government body.')
    return (hero('أخبار الأنظمة', 'Regulation news', 'قرارات وأنظمة رسمية تهم المنشآت في السعودية، وكل خبر برابط مصدره الرسمي', 'Official decisions and laws that matter to companies in Saudi Arabia, each with a link to its official source', (HUB[0],) + HUB[1:])
            + '<section><div class="wrap kn-art">%s</div></section>' % (PRINT_BTN + note + '<p><a href="%s">%s</a></p>' % (DATES_PAGE[0], bi(DATES_PAGE[1] + ' ←', DATES_PAGE[2] + ' →')) + SEARCH + blocks + CTA) + PAST_JS)

# the search-result description: a short summary gets the article's title before it (search engines show about 160 characters)
def meta_desc(a, tail='دليل عملي مجاني من مركز وعد للمعرفة.'):
    d = a['sar'].strip()
    if len(d) < 90: d = a['ar'].strip() + ': ' + d
    if len(d) < 110: d += ' ' + tail
    return d if len(d) <= 165 else d[:162].rsplit(' ', 1)[0] + '…'

def pages():
    """(page, out, title, description, body) for site/build.py"""
    K = 'knowledge'
    out = [(K, 'knowledge.html', 'مركز وعد للمعرفة | وعد', 'دليل عملي مجاني لإدارة المنشآت في السعودية: أدلة نظام العمل، ومكتبة السياسات، ودليل الوظائف، وقاموس المنشأة، وحاسبات مجانية.', hub()),
           (K, 'blog.html', 'الأدلة والمقالات | وعد', 'أدلة نظام العمل السعودي للقطاع الخاص: العقود والتجربة والأجور والإجازات والإشعار ونهاية الخدمة والجزاءات والضريبة والفوترة.', blog())]
    out += [(K, 'blog-%s.html' % a['slug'], (TOOL_FOR[a['slug']][1] if a['slug'] in TOOL_FOR else a['ar']) + ' | وعد', meta_desc(a), article(a)) for a in ARTICLES]
    out += [(K, 'policies.html', 'مكتبة السياسات | وعد', 'نماذج سياسات موارد بشرية مفصلة: الدوام والإجازات والعمل الإضافي والعهد والسلوك والمصروفات والسفر والبيانات والتوظيف والأداء وإنهاء الخدمة.', policies())]
    out += [(K, 'policy-%s.html' % p['slug'], p['ar'] + ' | وعد', meta_desc({'ar': p['ar'], 'sar': p['purpose'][0]}, 'نموذج سياسة جاهز من مكتبة وعد، قابل للطباعة.'), policy(p)) for p in POLICIES]
    out += [(K, 'jobs.html', 'دليل الوظائف | وعد', 'أوصاف وظيفية جاهزة لكل الإدارات: الموارد البشرية والمالية والمبيعات والتسويق والمشتريات والمستودعات والإدارة والتقنية.', jobs()),
            (K, 'glossary.html', 'قاموس المنشأة | وعد', 'مصطلحات الموارد البشرية ونظام العمل والمنصات الحكومية والمالية والضريبة والمبيعات والمشتريات والمخزون والمشاريع.', glossary()),
            (K, 'news.html', 'أخبار الأنظمة للمنشآت | وعد', 'أخبار الأنظمة والقرارات الرسمية التي تهم المنشآت في السعودية: الأجور والتوطين ونطاقات والضريبة وحماية المستهلك، وكل خبر برابط مصدره الرسمي.', news()),
            (K, DATES_PAGE[0], DATES_PAGE[1] + ' | وعد', 'مواعيد الموارد البشرية في السعودية 2027 بمصادرها الرسمية: مهلة تصحيح رخص العمل، ونسب التوطين الجديدة، وأجر الاحتساب في نطاقات، وزيادة اشتراك التأمينات.', dates()),
            (K, 'updates.html', 'ما الجديد في وعد | وعد', 'سجل تحديثات نظام وعد منذ إطلاقه: كل ميزة جديدة وتحسين في الموارد البشرية والمالية والمبيعات والمخزون والمشاريع، بتاريخها.', updates())]
    return out
