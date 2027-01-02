"""Builds the public website from site/layout.html (shared head, header, footer, script) + site/pages/*.html (page bodies):
  site/index.html     home        site/modules.html   modules
  site/security.html  security + Saudi rules (trust.html redirects here)   site/contact.html   FAQ + contact
  site/pricing.html   plans + prices        site/guide.html   points subscribers to the in-app guide
The official Waad logos are inlined straight from the system's source so they stay identical."""
import re, os, sys
D = os.path.dirname(os.path.abspath(__file__))
# addresses, contact details and the «data inside the Kingdom» switch: config/site.json (tools/siteconf.py; change them with tools/go_live.py)
sys.path.insert(0, os.path.join(D, '..', 'tools'))
import siteconf
SC = siteconf.load()
BASE = SC['site_url']
KSA = siteconf.ksa_i18n(SC) if SC['data_in_ksa'] else {}
src = lambda name: siteconf.apply(open(os.path.join(D, 'pages', name), encoding='utf-8').read(), SC)   # a page body: KSA branch + tokens
core = open(os.path.join(D, '..', 'app', 'src', 'core.js'), encoding='utf-8').read()
# «I am not a robot» on the law-firm application (Cloudflare Turnstile, 0273). The SITE key is public: paste it here (from the Cloudflare
# dashboard → Turnstile → the widget). Empty = the form works as before (direct, confirmed by e-mail). The SECRET key never goes in the
# repo: it is the Supabase Edge Functions secret TURNSTILE_SECRET. Setup and the switch-on step: docs/map/platform.md.
TURNSTILE_SITE_KEY = '0x4AAAAAAGy395cwFgF_LB3B'   # public site key (Cloudflare Turnstile widget «Waad law-firm applications», 2026-12-16)
assert re.fullmatch(r'(0x[0-9A-Za-z_-]{10,90}|[0-9]x[0-9A-Za-z_-]{10,90})?', TURNSTILE_SITE_KEY), 'TURNSTILE_SITE_KEY looks wrong'
# CSP (layout.html __CSP_SCRIPT__ / __CSP_FRAME__): only the two application pages (partners, accountants) let Turnstile's script and frame in; every other page keeps
# frame-src 'none'. Its form posts to the Edge Function «lawfirm» on Waad's Supabase, already in connect-src.
TS = 'https://challenges.cloudflare.com'
logo = {n: re.search(n + r" = '(data:image/webp;base64,[^']+)'", core).group(1) for n in ('LOGO_D', 'LOGO_L')}
fav = re.search(r'<link rel="icon" type="image/png" href="(data:image/png;base64,[^"]+)"', open(os.path.join(D, '..', 'app', 'build.py'), encoding='utf-8').read()).group(1)
layout = siteconf.apply(open(os.path.join(D, 'layout.html'), encoding='utf-8').read(), SC)
layout = layout.replace('<link rel="icon" href="__LOGO_L__">', '<link rel="icon" type="image/png" href="%s">' % fav)
# the two logos as files (cached once by the browser) instead of inside every page (SEO review 2026-12-11)
import base64
for _n, _f in (('LOGO_D', 'logo-d.webp'), ('LOGO_L', 'logo-l.webp')):
    open(os.path.join(D, 'img', _f), 'wb').write(base64.b64decode(logo[_n].split(',', 1)[1]))
layout = layout.replace('__LOGO_D__', 'img/logo-d.webp').replace('__LOGO_L__', 'img/logo-l.webp')

PAGES = [  # page, output file, title, description
    ('home', 'index.html', 'وعد | حلول دقيقة.. لوعد موثوق — نظام المنشآت السعودية',
     'حلول دقيقة.. لوعد موثوق. نظام سعودي للمنشآت: الموظفون والرواتب وحماية الأجور والحسابات والفواتير الضريبية والمخزون والشؤون القانونية، بسبع لغات.'),
    ('modules', 'modules.html', 'أقسام وعد: الموارد البشرية والرواتب والمحاسبة والمخزون | وعد',
     'أقسام وعد بالتفصيل: الموارد البشرية والرواتب، المالية والمحاسبة، المبيعات والتسويق، المشتريات، المخزون، والمشاريع.'),
    ('pricing', 'pricing.html', 'باقات وعد وأسعارها: أساس ونمو وريادة ومؤسسات | وعد',
     'باقات وعد الثلاث: أساس ونمو وريادة. اشتراك سنوي يُدفع مرة واحدة بسعر 10 أشهر أو شهريا على 12 شهرا، مع تجربة مجانية 14 يوما.'),
    ('one-system', 'one-system.html', 'نظام واحد بدل ثلاثة: احسب ما توفره مع وعد | وعد',
     'احسب ما تدفعه اليوم على أنظمة الموارد البشرية والمحاسبة والمخزون المنفصلة، وقارنه بسعر وعد لعدد موظفيك: نظام سعودي واحد بلا نقل يدوي.'),
    ('request', 'request.html', 'اطلب عرضا توضيحيا أو تجربة أو عرض سعر | وعد',
     'اكتب اسمك وجوالك ومنشأتك وعدد موظفيك، ويتواصل معك فريق وعد خلال يوم عمل لعرض النظام على طريقة عمل منشأتك.'),
    ('customers', 'customers.html', 'عملاؤنا | وعد',
     'منشآت تعمل على وعد.'),
    ('founding', 'founding.html', 'برنامج المنشآت المؤسِّسة | وعد',
     'أول مسير رواتب صحيح خلال 7 أيام: ننقل بياناتك، ونشغّل أول مسير بالتوازي مع طريقتك، ودعم واتساب أيام الصرف، وسعر ثابت سنتين. لأول 20 منشأة.'),
    ('tools', 'tools.html', 'حاسبات وعد المجانية | وعد',
     'حاسبات مجانية وفق نظام العمل السعودي: نهاية الخدمة، صافي الراتب، التأمينات، العمل الإضافي، الإجازات، الإشعار، الضريبة، نطاقات، ومالية ومبيعات ومخزون ومشاريع.'),
    ('guide', 'guide.html', 'دليل الاستخدام | وعد',
     'كيف يستخدم الموظف والمدير وإدارة المنشأة نظام وعد: الدخول، الحضور، طلب الإجازة، قسيمة الراتب، الاعتمادات، بخطوات قصيرة وصور توضيحية.'),
    ('security', 'security.html', 'وثيقة الأمان وحماية البيانات | وعد',
     'كيف يحمي وعد بيانات منشأتك: مكان التخزين، عزل كل منشأة، الصلاحيات، الدخول، ما يراه فريق وعد، السجلات، النسخ الاحتياطي، وحقوقك في بياناتك، والأنظمة السعودية التي يحسبها.'),
    ('procurement', 'procurement.html', 'حزمة المشتريات وتقنية المعلومات | وعد',
     'ما تطلبه لجنة المشتريات وتقنية المعلومات قبل اعتماد وعد: مركز البيانات ومزوّده، وإجابات استبيان الأمان، والوثائق المتاحة.'),
    ('disclosure', 'disclosure.html', 'الإبلاغ عن ثغرة أمنية | وعد',
     'كيف تبلغ وعد عن ثغرة أمنية: ما يشمله الفحص، وقواعده، ومتى نرد عليك.'),
    ('status', 'status.html', 'حالة الخدمات | وعد',
     'فحص مباشر لحالة خدمات وعد الآن: الموقع والنظام وقاعدة البيانات وتسجيل الدخول.'),
    ('partners', 'partners.html', 'انضم كمكتب محاماة شريك في شبكة وعد | وعد',
     'مكاتب المحاماة المرخصة: انضموا لشبكة وعد، واستقبلوا طلبات المنشآت التي تستخدم النظام، وردوا عليها برابط خاص. وعد منصة ربط ولا يقدم رأيا قانونيا.'),
    ('accountants', 'accountants.html', 'انضم كمكتب محاسبة أو مراجعة حسابات | وعد',
     'مكاتب المحاسبة ومراجعو الحسابات المرخصون: بوابة واحدة لكل منشآتكم في وعد، دفاتر للقراءة ومستندات وقيود مقترحة. وعد منصة ربط، والعقد بينكم وبين المنشأة.'),
    ('enterprise', 'enterprise.html', 'وعد للشركات الكبرى: القانونية والحوكمة وتقنية المعلومات',
     'للشركات الكبرى ومجموعاتها: الشؤون القانونية ومكاتب المحاماة، والحوكمة ومجلس الإدارة، وتقنية المعلومات، ومسارات الاعتماد، والقوائم الموحدة.'),
    ('contact', 'contact.html', 'أسئلة شائعة عن وعد والتواصل مع فريقه | وعد',
     'أسئلة شائعة عن وعد والتجربة المجانية، وطرق التواصل معنا بالواتساب أو الإيميل.'),
]
# «من وراء وعد» (the owner's draft site/pages/about.html: vision, mission and values word for word, including «أمان البيانات محليا» and the
# value «السيادة والأمان»), Arabic + English
ABOUT = [('about', 'about.html', 'من وراء وعد | وعد', 'وعد نظام سعودي أسسه مختصان في الموارد البشرية في الرياض، ليجمع الموارد البشرية والرواتب والحسابات والفوترة في نظام واحد.')]
# pages built but kept out of the sitemap, llms.txt and search (noindex) and not linked from other pages: the founding-companies
# programme waits for a start date (owner 2026-12-22); the customers page waits for the first customer who agrees (owner 2026-12-27)
HIDDEN = {'founding.html', 'customers.html'}
PAGES += ABOUT   # published 2026-12-17 (owner); the «السيادة والأمان» value switches from the pre-launch wording to the present with data_in_ksa

# «دليل الاستخدام» is for subscribers: it lives inside the system (#/guide, by role, after signing in). The website page only
# says so and sends them there; the texts stay in app/src/guide_lib.js.
def guide_body(out):
    return ('<div class="phero"><div class="wrap"><h1><span class="ar">دليل الاستخدام</span><span class="en">User guide</span></h1><p><span class="ar">دليل مخصص لمشتركي «وعد»: ادخل برقمك الوظيفي وكلمة المرور، فيظهر لك الدليل حسب وظيفتك مع أسئلة قصيرة تتأكد بها أنك فهمت، وتصل نتيجتك لمالك المنشأة والموارد البشرية</span><span class="en">For Waad subscribers: sign in with your employee number and password to see the guide for your job, with a short quiz to check you understood; your result goes to the company owner and HR</span></p></div></div>'
            '<section><div class="wrap"><div class="card gate"><h3><span class="ar">ادخل إلى الدليل</span><span class="en">Open the guide</span></h3>'
            '<p><span class="ar">تحتاج رمز المنشأة ورقمك الوظيفي وكلمة المرور، وتأخذها من الموارد البشرية في منشأتك</span><span class="en">You need the company code, your employee number and your password, from your company\'s HR</span></p>'
            '<a class="btn gold" href="app/?start=staff#/guide"><span class="ar">دخول الموظفين إلى الدليل</span><span class="en">Employee sign-in to the guide</span></a>'
            '<p class="small"><a href="app/?start=signin#/guide"><span class="ar">مالك المنشأة أو الإدارة؟ ادخل بالبريد</span><span class="en">Company owner or admin? Sign in with e-mail</span></a></p></div></div></section>')

# «المعرفة»: articles, policy templates, job descriptions and the glossary come from site/knowledge.py
import sys; sys.path.insert(0, D)
import knowledge
KN = {out: body for _, out, _, _, body in knowledge.pages()}
PAGES += [(p, out, t, d) for p, out, t, d, _ in knowledge.pages()]
import industries   # «وعد حسب القطاع»
KN.update({out: body for _, out, _, _, body in industries.pages()})
PAGES += [(p, out, t, d) for p, out, t, d, _ in industries.pages()]

# search results (SEO review 2026-12-11): a short title gets the product line; a section that starts at h3 gets a hidden h2;
# a page with a «faq» block gets FAQPage data built from its own Arabic questions and answers
SHORT_TITLES = {   # guides whose title runs past 60 characters (search results cut it)
    'blog-analytic-dimensions.html': 'الأبعاد التحليلية: ربح كل منطقة وقناة ومنتج | وعد',
    'blog-article-80-81.html': 'المادتان 80 و81: الفسخ دون مكافأة وترك العمل | وعد',
    'blog-expat-documents.html': 'وثائق غير السعوديين: متابعة الإقامات والتأشيرات | وعد',
    'blog-fixed-term.html': 'العقد محدد المدة وغير محدد المدة: الفرق والتحول | وعد',
    'blog-group-unrealised-profit.html': 'الربح غير المحقق بين الشركات في القوائم الموحدة | وعد',
    'blog-recruitment-email-outlook.html': 'ربط بريد التوظيف بوعد ومنه Outlook | وعد',
    'blog-special-leave.html': 'الإجازات الخاصة: الزواج والمولود والوفاة والحج | وعد',
    'blog-two-step-verification.html': 'التحقق بخطوتين: لماذا تحتاجه منشأتك وكيف تفرضه | وعد',
}
def seo_title(page, out, title):
    if out in SHORT_TITLES: return SHORT_TITLES[out]
    if len(title) >= 30 or not title.endswith(' | وعد'): return title
    if out.startswith('policy-'): return title[:-6] + ' — نموذج للمنشآت السعودية | وعد'
    return title[:-6] + ' | نظام وعد للموارد البشرية والمالية'
def seo_headings(out, body):
    if out == 'jobs.html': body = body.replace('<h4>', '<h3 class="h4">').replace('</h4>', '</h3>')
    i = body.find('<h3'); j = body.find('<h2')
    if i >= 0 and (j < 0 or j > i):
        body = body[:i] + '<h2 class="vh"><span class="ar">المحتوى</span><span class="en">Contents</span></h2>' + body[i:]
    return body
import html as _h, json as _json
def seo_faq(body):
    if 'class="faq"' not in body or '"FAQPage"' in body: return ''
    txt = lambda x: _h.unescape(re.sub(r'<[^>]+>', '', x)).strip()
    qa = re.findall(r'<details><summary><span class="ar">(.*?)</span>.*?</summary><p><span class="ar">(.*?)</span>', body, re.S)
    if not qa: return ''
    data = {'@context': 'https://schema.org', '@type': 'FAQPage', 'inLanguage': 'ar', 'mainEntity': [
        {'@type': 'Question', 'name': txt(q), 'acceptedAnswer': {'@type': 'Answer', 'text': txt(a)}} for q, a in qa]}
    return '\n<script type="application/ld+json">' + _json.dumps(data, ensure_ascii=False) + '</script>\n'

# English pages: a title and description from the page's own English heading and lead, and every address that is not a
# page reached from the en/ folder (assets one level up; page links stay inside en/)
PAGE_NAMES = {out for _, out, _, _ in PAGES}
def _en_text(x): return _h.unescape(re.sub(r'<[^>]+>', '', x)).strip()
EN_TITLES = {   # the main pages: what people search for in English
    'index.html': 'Waad: Saudi HR, payroll, accounting and ERP system',
    'modules.html': 'Waad modules: HR, payroll, accounting, inventory and more',
    'pricing.html': 'Waad pricing: Asas, Numow, Riyada and Enterprise plans',
    'enterprise.html': 'Waad for large companies: legal, governance and IT',
    'one-system.html': 'One system instead of three: what you save with Waad',
    'contact.html': 'Waad FAQ and contact',
    'request.html': 'Request a Waad demo, trial or price quote',
    'tools.html': 'Free Saudi HR and payroll calculators | Waad',
    'customers.html': 'Our customers',
    'partners.html': 'Join Waad as a partner law firm',
    'accountants.html': 'Join Waad as an accounting or audit office',
}
def en_title(body, title, out=''):
    if out in EN_TITLES: return EN_TITLES[out]
    m = re.search(r'<h1[^>]*>.*?<span class="en">(.*?)</span>', body, re.S)
    t = _en_text(m.group(1)) if m else ''
    return (t + ' | Waad') if t else title
def en_desc(body, desc):
    m = re.search(r'class="phero".*?<p[^>]*>.*?<span class="en">(.*?)</span>', body, re.S) or re.search(r'<p[^>]*>(?:(?!</p>).)*?<span class="en">(.*?)</span>', body, re.S)
    d = _en_text(m.group(1)) if m else ''
    if not d: return desc
    return d if len(d) <= 160 else d[:157].rsplit(' ', 1)[0] + '…'
# an option that carries both languages shows its own page's one before any script runs
opt_en = lambda t: re.sub(r'(<option\b[^>]*\bdata-en="([^"]*)"[^>]*>)[^<]*(</option>)', r'\1\2\3', t)
# the home page's picture shows the system in the page's own language (img/hero-<language>-<width>.webp), and the demo opens in it
HERO_ALT = {'en': "Waad's dashboard on a laptop, with sample data", 'ur': 'لیپ ٹاپ پر وعد کا ڈیش بورڈ، نمونہ ڈیٹا کے ساتھ', 'hi': 'लैपटॉप पर Waad का डैशबोर्ड, नमूना डेटा के साथ', 'tl': 'Dashboard ng Waad sa laptop, may sample na data', 'bn': 'ল্যাপটপে Waad-এর ড্যাশবোর্ড, নমুনা ডেটাসহ', 'zh': '笔记本电脑上的 Waad 仪表板（示例数据）'}
def own_lang(t, code):
    t = t.replace('img/scr-ar-', 'img/scr-%s-' % code).replace('img/hero-ar-', 'img/hero-%s-' % code).replace('alt="لوحة التحكم في وعد على لابتوب، ببيانات تجريبية"', 'alt="%s"' % HERO_ALT[code])
    return t.replace('href="../demo/"', 'href="../demo/?lang=%s"' % code)
def en_page(t):
    def fix(m):
        attr, v = m.group(1), m.group(2)
        if re.match(r'(https?:|//|#|mailto:|tel:|data:|javascript:|/)', v) or v == '': return m.group(0)
        if v.split('#')[0].split('?')[0] in PAGE_NAMES or v.startswith('./'): return m.group(0)
        return '%s="../%s"' % (attr, v)
    t = re.sub(r'\b(href|src)="([^"]*)"', fix, t)
    t = re.sub(r'srcset="([^"]*)"', lambda m: 'srcset="%s"' % re.sub(r'(^|, )(?=img/)', r'\1../', m.group(1)), t)
    t = own_lang(t, 'en')
    return opt_en(t.replace('url(img/', 'url(../img/')).replace('placeholder="ابحث… / Search…"', 'placeholder="Search…"')

# the main pages also in the workers' and investors' languages (owner 2026-12-13: «في السعودية مستثمرين ممكن يكون واحد من
# هالجنسيات»): /ur/ /hi/ /tl/ /bn/ /zh/. Each Arabic/English pair shows the translation of its Arabic half (site/i18n/site_xl.json,
# translated then reviewed independently); a text without one shows its English.
import json as _json
XL_LANGS = [('ur', 'اردو', 'rtl'), ('hi', 'हिन्दी', 'ltr'), ('tl', 'Filipino', 'ltr'), ('bn', 'বাংলা', 'ltr'), ('zh', '中文', 'ltr')]
_xlp = os.path.join(D, 'i18n', 'site_xl.json')
XL_SITE = _json.load(open(_xlp, encoding='utf-8')) if os.path.exists(_xlp) else {}
for _c, _m in KSA.get('site_xl', {}).items(): XL_SITE.setdefault(_c, {}).update(_m)   # the in-Kingdom texts, only with the switch on
# the public «what's new» leaves the database's step numbers out (knowledge.NO_STEP): its texts find their translation without them too
for _c in XL_SITE:
    for _k, _v in list(XL_SITE[_c].items()):
        if '(0' in _k and knowledge.NO_STEP.search(_k): XL_SITE[_c].setdefault(knowledge.NO_STEP.sub('', _k), re.sub(r'\s*[(（][0০][0-9০-৯]{3}[^)）]*[)）]', '', _v))
XL_PAGES = {out for _, out, _, _ in PAGES}   # every page (owner 2026-12-27: «تكمل ترجمة جميع الموقع»)
# the subdomain layout (www. / app. / admin.): the site's links to the system become its full address
SEARCH_W_ALL = {'ur': 'تلاش کریں…', 'hi': 'खोजें…', 'tl': 'Maghanap…', 'bn': 'খুঁজুন…', 'zh': '搜索…'}
# a box whose hint is written in both languages («ابحث… / Search…») shows its own page's one
PH2 = {'ابحث… / Search…': ('ابحث…', 'Search…', SEARCH_W_ALL), 'ابحث عن حاسبة… / Find a calculator…': ('ابحث عن حاسبة…', 'Find a calculator…', {'ur': 'کیلکولیٹر تلاش کریں…', 'hi': 'कैलकुलेटर खोजें…', 'tl': 'Maghanap ng calculator…', 'bn': 'ক্যালকুলেটর খুঁজুন…', 'zh': '搜索计算器…'})}
def one_hint(t, cur):
    for both, (a, e_, x) in PH2.items():
        v = a if cur == 'ar' else x.get(cur, e_); t = t.replace('placeholder="%s"' % both, 'placeholder="%s"' % v).replace('aria-label="ابحث عن حاسبة · Find a calculator"', 'aria-label="%s"' % PH2['ابحث عن حاسبة… / Find a calculator…'][0 if cur == 'ar' else 1].rstrip('…') if cur in ('ar', 'en') else 'aria-label="%s"' % PH2['ابحث عن حاسبة… / Find a calculator…'][2][cur].rstrip('…'))
    return t
def abs_app(t):
    if SC['layout'] != 'subdomains': return t
    t = re.sub(r'((?:href|src)=")(?:\.\./)?app/', lambda m: m.group(1) + SC['app_url'], t)
    return re.sub(r'((?:href|src)=")(?:\.\./)?admin/', lambda m: m.group(1) + SC['admin_url'], t)
def lang_urls(out):
    u = {'ar': BASE if out == 'index.html' else BASE + out, 'en': BASE + 'en/' + ('' if out == 'index.html' else out)}
    for c, _, _ in XL_LANGS: u[c] = BASE + c + '/' + ('' if out == 'index.html' or out not in XL_PAGES else out)
    return u
def lang_opts(out, cur):
    u, names = lang_urls(out), [('ar', 'العربية'), ('en', 'English')] + [(c, n) for c, n, _ in XL_LANGS]
    return ''.join('<option value="%s" data-l="%s"%s>%s</option>' % (u[c], c, ' selected' if c == cur else '', n) for c, n in names)
def xl_alts(out):
    if out not in XL_PAGES: return ''
    u = lang_urls(out)
    return ''.join('<link rel="alternate" hreflang="%s" href="%s">\n' % ('fil' if c == 'tl' else c, u[c]) for c, _, _ in XL_LANGS)
SEARCH_W = SEARCH_W_ALL
_PAIR = re.compile(r'(<(span|p|div) class="ar"(?: [^>]*)?>(.*?)</\2>(\s*)<\2 class="en"(?: [^>]*)?)>(.*?)</\2>', re.S)
def xl_text(t, code):
    d = XL_SITE.get(code, {})
    t = _PAIR.sub(lambda m: '%s lang="%s">%s</%s>' % (m.group(1), code, d.get(m.group(3).strip(), m.group(5)), m.group(2)), t)
    # pickers whose options carry both languages (data-ar / data-en): the English side becomes the translation
    t = re.sub(r'data-ar="([^"]*)" data-en="([^"]*)"', lambda m: 'data-ar="%s" data-en="%s"' % (m.group(1), _h.escape(_h.unescape(d.get(_h.unescape(m.group(1)).strip(), _h.unescape(m.group(2)))), quote=True)), t)
    return t
def xl_page(t, code):
    def fix(m):
        attr, v = m.group(1), m.group(2)
        if re.match(r'(https?:|//|#|mailto:|tel:|data:|javascript:|/)', v) or v == '': return m.group(0)
        f = v.split('#')[0].split('?')[0]
        if f in XL_PAGES or v.startswith('./'): return m.group(0)
        if f in PAGE_NAMES: return '%s="../en/%s"' % (attr, v)   # a knowledge article: its English version
        return '%s="../%s"' % (attr, v)
    t = re.sub(r'\b(href|src)="([^"]*)"', fix, t)
    t = re.sub(r'srcset="([^"]*)"', lambda m: 'srcset="%s"' % re.sub(r'(^|, )(?=img/)', r'\1../', m.group(1)), t)
    t = own_lang(t, code)
    t = opt_en(t.replace('url(img/', 'url(../img/'))
    # the calculators page: its results in this language too (the same switch as inside the system, build.py of the app)
    a = "var ar = function () { return document.documentElement.lang !== 'en'; };"
    if a in t:
        d = {k: v for k, v in XL_SITE.get(code, {}).items() if len(k) < 200}
        t = t.replace(a, "var ar = function () { return false; };\n  var WX = function (a, e) { var d = window.WAAD_SITE_XL || {}, k = String(a).trim(); return d[k] ? String(a).match(/^\\s*/)[0] + d[k] + String(a).match(/\\s*$/)[0] : e; };")
        t = t.replace("(ar() ? a : e)", "(ar() ? a : WX(a, e))")
        t = re.sub(r"ar\(\) \? ('(?:[^'\\]|\\.)*') : ('(?:[^'\\]|\\.)*')", lambda m: "ar() ? %s : WX(%s, %s)" % (m.group(1), m.group(1), m.group(2)), t)
        t = t.replace('</head>', '<script>window.WAAD_SITE_XL = %s;</script>\n</head>' % _json.dumps(d, ensure_ascii=False), 1)
    elif 'window.WAAD_SITE_XL||{}' in t:
        # a page whose script picks its messages from WAAD_SITE_XL (partners.html): only the texts it holds
        d = {k: v for k, v in XL_SITE.get(code, {}).items() if "'" + k + "'" in t}
        t = t.replace('</head>', '<script>window.WAAD_SITE_XL = %s;</script>\n</head>' % _json.dumps(d, ensure_ascii=False), 1)
    return t

# Hindi and Bengali letters are not in the site's fonts, and not every device has them: those two pages load their own (Google Fonts, allowed)
XL_FONT = {'hi': 'Noto Sans Devanagari', 'bn': 'Noto Sans Bengali'}
OG_LOC = {'ar': 'ar_SA', 'en': 'en_US', 'ur': 'ur_PK', 'hi': 'hi_IN', 'tl': 'fil_PH', 'bn': 'bn_BD', 'zh': 'zh_CN'}
def head_of(cur):
    n = XL_FONT.get(cur)
    return {'__FONTS_XL__': '&family=%s:wght@400;600;700' % n.replace(' ', '+') if n else '', '__FONTS_CSS__': ',"%s"' % n if n else '',
            '__OG_ALT__': 'وعد: منشأتك كاملة في نظام واحد' if cur == 'ar' else 'Waad: your whole company in one system',
            '__OG_LOCALE__': '<meta property="og:locale" content="%s"><meta property="og:locale:alternate" content="%s">' % (OG_LOC[cur], 'en_US' if cur == 'ar' else 'ar_SA')}
def head_fill(t, cur):
    for k, v in head_of(cur).items(): t = t.replace(k, v)
    return t
ROOT_OF = lambda cur: '' if cur == 'ar' else '../'
open(os.path.join(D, 'num.js'), 'w', encoding='utf-8').write(open(os.path.join(D, '..', 'app', 'src', 'numpure.js'), encoding='utf-8').read() + 'NUMX.bind(document);\n')
# 0380: the accounting offices' form is the law firms' form with other questions: the shared fields and the script live in partners.html once
APPLY = ('partners', 'accountants')
def apply_parts(body):
    p = src('partners.html'); one = lambda rx: re.search(rx, p, re.S).group(0)
    row = lambda n: one(r'      <label>(?:(?!</label>).)*name="%s".*?</label>' % n)
    return (body.replace('__APPLY_CITY__', row('city')).replace('__APPLY_PLACE__', '\n'.join(row(n) for n in ('sa', 'map', 'web')))
            .replace('__APPLY_END__', one(r'      <label style="display:none".*?<p id="lfmsg".*?</p>')).replace('__APPLY_JS__', one(r'<script>\n\(function\(\)\{\n  var f=.*?</script>')))
ROOT_OF = lambda cur: '' if cur == 'ar' else '../'
for page, out, title, desc in PAGES:
    body = siteconf.apply(KN[out], SC) if out in KN else guide_body(out) if page == 'guide' else src(page + '.html')
    if page == 'accountants': body = apply_parts(body)
    if page == 'tools': body += '\n<script>window.WAAD_GUIDES = %s;</script>' % _json.dumps({v[0]: k for k, v in knowledge.TOOL_FOR.items()})   # the guide of each calculator (printing it with its text)
    if out.startswith('industry-'): body = body.replace('<section><div class="wrap">', '<section><div class="wrap">' + knowledge.PRINT_BTN, 1) if '<section><div class="wrap">' in body else body.replace('<div class="grid g2">', knowledge.PRINT_BTN + '<div class="grid g2">', 1)
    body = body.replace('__LOGO_D__', 'img/logo-d.webp')   # a page may show the logo too («من وراء وعد»)
    if 'type="number"' in body or 'NUMX' in body: body = '<script src="num.js"></script>\n' + body   # 0368: Arabic digits, ٫ and ٬ in the calculators, as in the system
    title = seo_title(page, out, title)
    body = seo_headings(out, body) + seo_faq(body)
    url = BASE if out == 'index.html' else BASE + out
    en_url = BASE + 'en/' + ('' if out == 'index.html' else out)
    fill = lambda x, ti, de, u, alt, cur='ar': (head_fill(x, cur).replace('__BODY__', body).replace('__TITLE__', ti).replace('__DESC__', de).replace('__URL__', u).replace('__ALT__', alt)
               .replace('__ROOT__app/', SC['app_url'] if SC['layout'] == 'subdomains' else ROOT_OF(cur) + 'app/').replace('__ROOT__', ROOT_OF(cur))   # addresses inside scripts: a language folder is one level down
               .replace('__AR_URL__', url).replace('__EN_URL__', en_url).replace('__PAGE__', page).replace('__SB_URL__', SC['supabase_url']).replace('__SB_KEY__', SC['supabase_key'])
               .replace('__TS_KEY__', TURNSTILE_SITE_KEY).replace('__CSP_SCRIPT__', ' ' + TS if page in APPLY else '').replace('__CSP_FRAME__', TS if page in APPLY else "'none'")
               .replace('__XL_ALTS__', xl_alts(out)).replace('__LANG_OPTS__', lang_opts(out, cur)))
    t = fill(layout, title, desc, url, en_url)
    hide = lambda x: x.replace('<meta charset="utf-8">', '<meta charset="utf-8">\n<meta name="robots" content="noindex">', 1) if out in HIDDEN else x
    t = hide(t)
    assert not re.search(r'__[A-Z]+__', t), out   # every placeholder filled
    open(os.path.join(D, out), 'w', encoding='utf-8').write(abs_app(one_hint(t, 'ar')))
    # the English version (SEO 2026-12-11): the same page in English under /en/, its own title and description, linked both ways
    te = hide(en_page(fill(layout, en_title(body, title, out), en_desc(body, desc), en_url, url, 'en').replace('<html lang="ar" dir="rtl" data-pl="ar"', '<html lang="en" dir="ltr" data-pl="en"')))
    os.makedirs(os.path.join(D, 'en'), exist_ok=True)
    open(os.path.join(D, 'en', out), 'w', encoding='utf-8').write(abs_app(one_hint(te, 'en')))
    print('built site/%s + en/%s' % (out, out), len(t.encode()), 'bytes')
    if out in XL_PAGES:
        for code, _, dr in XL_LANGS:
            xu = lang_urls(out)[code]
            tx = fill(layout, en_title(body, title, out), en_desc(body, desc), xu, en_url, code)
            tx = tx.replace('<html lang="ar" dir="rtl" data-pl="ar"', '<html lang="%s" dir="%s" data-pl="%s" data-xl="%s"' % (code, dr, code, code))
            tx = xl_text(tx, code)
            # its own title and description: the translated heading and lead of the page
            h = re.search(r'<h1[^>]*>.*?<span class="en" lang="%s">(.*?)</span>' % code, tx, re.S)
            if h: tx = re.sub(r'<title>.*?</title>', lambda m: '<title>%s | Waad</title>' % _h.escape(_en_text(h.group(1))), tx, 1, re.S)
            # and its description: the translated lead under the heading
            ds = re.search(r'class="phero".*?<p[^>]*>.*?<span class="en" lang="%s">(.*?)</span>' % code, tx, re.S)
            if ds:
                dt = _en_text(ds.group(1)); dt = dt if len(dt) <= 160 else dt[:157].rsplit(' ', 1)[0] + '…'
                tx = re.sub(r'(<meta (?:name="description"|property="og:description"|name="twitter:description") content=")[^"]*"', lambda m: m.group(1) + _h.escape(dt, quote=True) + '"', tx)
            tx = hide(xl_page(tx, code)).replace('placeholder="ابحث… / Search…" aria-label="search"', 'placeholder="%s" aria-label="%s"' % ((SEARCH_W[code],) * 2))
            assert not re.search(r'__[A-Z_]+__', tx), (code, out)
            os.makedirs(os.path.join(D, code), exist_ok=True)
            open(os.path.join(D, code, out), 'w', encoding='utf-8').write(abs_app(one_hint(tx, code)))

# «الأمان» (owner 2026-12-22): the short compliance-and-security page (trust.html) became the full security document; its «Saudi rules»
# section moved there. The old address (and its en/ and five-language copies) redirects, keeping the #section; not in the sitemap.
REDIRECTS = {'trust.html': 'security.html'}
def redirect_page(old, new, prefix=''):
    canon = BASE + prefix + new
    return ('<!doctype html>\n<html lang="ar" dir="rtl">\n<head>\n<meta charset="utf-8">\n<meta name="robots" content="noindex">\n'
            '<title>وثيقة الأمان وحماية البيانات | وعد · Waad</title>\n<link rel="canonical" href="%s">\n'
            '<meta http-equiv="refresh" content="0; url=%s">\n<script>location.replace(%r + location.search + location.hash);</script>\n</head>\n'
            '<body><h1><a href="%s">وثيقة الأمان وحماية البيانات · Security and data protection</a></h1></body>\n</html>\n') % (canon, new, new, new)
for _old, _new in REDIRECTS.items():
    for _dir in [''] + ['en'] + [c for c, _, _ in XL_LANGS]:
        os.makedirs(os.path.join(D, _dir or '.'), exist_ok=True)
        open(os.path.join(D, _dir, _old), 'w', encoding='utf-8').write(redirect_page(_old, _new, _dir + '/' if _dir else ''))
print('built redirects', sorted(REDIRECTS))

# a wrong address: GitHub Pages shows 404.html of the published root for every address under it, so its links are full addresses and it needs
# no other file. Arabic first, English under it (.github/scripts/pages_dir.py puts it at the root).
_wa = 'https://wa.me/' + SC['contact_phone']
open(os.path.join(D, '404.html'), 'w', encoding='utf-8').write('''<!doctype html>
<html lang="ar" dir="rtl"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="robots" content="noindex">
<title>الصفحة غير موجودة | وعد</title>
<style>*{box-sizing:border-box}body{margin:0;min-height:100vh;display:flex;align-items:center;justify-content:center;padding:24px 16px;background:#142039;color:#fff;font-family:"IBM Plex Sans Arabic",system-ui,Tahoma,Arial,sans-serif;line-height:1.7;text-align:center}
main{max-width:560px}img{height:72px;width:auto;margin-bottom:24px}h1{font-size:32px;margin:0 0 8px}p{margin:0 0 24px;color:#c9d2e3;font-size:18px}a{display:inline-flex;align-items:center;min-height:48px;padding:0 24px;border-radius:8px;margin:0 4px 12px;text-decoration:none;font-weight:600;background:#C9B27B;color:#142039}
a.l{background:none;color:#fff;border:1px solid rgba(255,255,255,.4)}a.t{display:inline;min-height:0;padding:0;margin:0;background:none;color:#fff;text-decoration:underline}a:focus-visible{outline:3px solid #fff;outline-offset:2px}.en{border-top:1px solid rgba(255,255,255,.15);padding-top:20px;margin:16px 0 0;font-size:16px}</style></head>
<body><main><img src="%(b)simg/logo-d.webp" alt="وعد · Waad"><h1>الصفحة غير موجودة</h1><p>الرابط قديم أو فيه خطأ. ارجع إلى الصفحة الرئيسية، أو راسلنا ونساعدك.</p>
<div><a href="%(b)s">الصفحة الرئيسية</a><a class="l" href="%(w)s" rel="noopener">واتساب</a></div>
<p class="en" lang="en" dir="ltr">This page does not exist. Go back to the <a class="t" href="%(b)sen/">home page</a> or write to us on <a class="t" href="%(w)s" rel="noopener">WhatsApp</a>.</p></main></body></html>
''' % {'b': BASE, 'w': _wa})
print('built site/404.html')

# search engines: one sitemap of the public pages (canonical GitHub Pages URLs). robots.txt only takes effect where
# site/ is the domain root (Cloudflare Pages); on github.io the root belongs to another repo, so submit the sitemap
# in Google Search Console instead. The system (app/) carries its own noindex.
import datetime as _dt
sys.path.insert(0, os.path.join(D, 'kb')); import changelog as _cl
LASTMOD = _dt.datetime.strptime(_cl.RELEASES[0][1], '%d %B %Y').date().isoformat()   # the latest release: fixed per release, same on every machine
urls = ''.join('  <url><loc>%s</loc><lastmod>%s</lastmod></url>\n  <url><loc>%s</loc><lastmod>%s</lastmod></url>\n' % (BASE if out == 'index.html' else BASE + out, LASTMOD, BASE + 'en/' + ('' if out == 'index.html' else out), LASTMOD) for _, out, _, _ in PAGES if out not in HIDDEN)
urls += ''.join('  <url><loc>%s</loc><lastmod>%s</lastmod></url>\n' % (lang_urls(out)[c], LASTMOD) for _, out, _, _ in PAGES if out in XL_PAGES and out not in HIDDEN for c, _, _ in XL_LANGS)   # the five more languages
open(os.path.join(D, 'sitemap.xml'), 'w', encoding='utf-8').write('<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n' + urls + '</urlset>\n')
open(os.path.join(D, 'robots.txt'), 'w', encoding='utf-8').write('User-agent: *\nDisallow: /app/\nDisallow: /admin/\nSitemap: %ssitemap.xml\n' % BASE)
print('built site/sitemap.xml + site/robots.txt')

# llms.txt (llmstxt.org): a plain summary of the site and its main pages for AI assistants and answer engines. Like robots.txt
# it is read at the domain root (the own domain later); built from PAGES so it never drifts.
_main = ['index.html', 'modules.html', 'enterprise.html', 'pricing.html', 'one-system.html', 'security.html', 'procurement.html', 'partners.html', 'accountants.html', 'contact.html']
_by = {out: (t, d) for _, out, t, d in PAGES}
_guides = [out for _, out, _, _ in PAGES if out.startswith('blog-')]
llms = ['# وعد · Waad', '',
        '> نظام سعودي سحابي للموارد البشرية والرواتب والمحاسبة والفواتير الإلكترونية (زاتكا) والمبيعات والمشتريات والمخزون والمشاريع، ومعها الشؤون القانونية والحوكمة وتقنية المعلومات للشركات الكبرى، بالعربي والإنجليزي، ويطبق نظام العمل السعودي.',
        '', 'A Saudi cloud system for HR, payroll, accounting, ZATCA e-invoicing, sales, purchasing, inventory and projects, plus legal affairs, governance and IT for large companies; in seven languages; built on the Saudi Labor Law.',
        '', '## الصفحات الرئيسية']
llms += ['- [%s](%s): %s' % (_by[o][0], BASE if o == 'index.html' else BASE + o, _by[o][1]) for o in _main if o in _by]
llms += ['', '## أدلة نظام العمل والحاسبات']
llms += ['- [%s](%s)' % (_by[o][0], BASE + o) for o in _guides]
llms += ['', '## أخرى', '- [حاسبات وعد المجانية](%stools.html)' % BASE, '- [مكتبة السياسات](%spolicies.html)' % BASE, '- [دليل الوظائف](%sjobs.html)' % BASE, '- [قاموس المنشأة](%sglossary.html)' % BASE, '- [ما الجديد](%supdates.html)' % BASE, '']
open(os.path.join(D, 'llms.txt'), 'w', encoding='utf-8').write('\n'.join(llms))
print('built site/llms.txt', len(llms), 'lines')

# «مساعد وعد»: what it knows (the site's FAQ, pages and the knowledge centre) + its engine → site/assistant*.js and app/src/assistant_kb.js
import assistant_index
print('built site/assistant.js + site/assistant-kb.js + app/src/assistant_kb.js', assistant_index.build(), 'entries')

# security.txt (RFC 9116): where to report a vulnerability. It takes effect where site/ is the domain root (Cloudflare Pages
# now, the own domain later). Expires must stay in the future: site_check.py fails 60 days before it, then move it a year on.
SEC_EXPIRES = '2027-12-01T00:00:00.000Z'
os.makedirs(os.path.join(D, '.well-known'), exist_ok=True)
open(os.path.join(D, '.well-known', 'security.txt'), 'w', encoding='utf-8').write(
    'Contact: mailto:' + SC['contact_email'] + '\nExpires: %s\nPreferred-Languages: ar, en\nPolicy: %sdisclosure.html\n' % (SEC_EXPIRES, BASE))

# the procurement pack as an Excel file: every <table data-xlsx> of pages/procurement.html becomes a sheet (Arabic columns,
# then English, then an empty notes column for the buyer's committee). Built here so it never drifts from the page.
# Stored (not deflated) with a fixed date, so the bytes are the same on every machine and CI can compare them.
import zipfile, html as _html
def _cells(tr):
    out = []
    for cell in re.findall(r'<t[hd]>(.*?)</t[hd]>', tr, re.S):
        ar = re.search(r'<span class="ar">(.*?)</span><span class="en">', cell, re.S); en = re.search(r'<span class="en">(.*?)</span>$', cell, re.S)
        clean = lambda m: _html.unescape(re.sub(r'<[^>]+>', '', m.group(1))).strip() if m else ''
        out.append((clean(ar), clean(en)))
    return out
def _xl(v): return v.replace('&', '&amp;').replace('<', '&lt;').replace('>', '&gt;').replace('"', '&quot;')
def _sheet(rows):
    col = lambda i: chr(65 + i)
    x = ''.join('<row r="%d">%s</row>' % (ri + 1, ''.join('<c r="%s%d" t="inlineStr"%s><is><t xml:space="preserve">%s</t></is></c>' % (col(ci), ri + 1, ' s="1"' if ri == 0 else ' s="2"', _xl(v)) for ci, v in enumerate(r))) for ri, r in enumerate(rows))
    n = max(len(r) for r in rows)
    cols = ''.join('<col min="%d" max="%d" width="%d" customWidth="1"/>' % (i + 1, i + 1, 22 if i == 0 else 48) for i in range(n))
    return ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
            '<sheetViews><sheetView workbookViewId="0" rightToLeft="1"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>'
            '<cols>%s</cols><sheetData>%s</sheetData></worksheet>' % (cols, x))
def procurement_xlsx():
    src_ = src('procurement.html')
    names = {'provider': 'المزود والمنطقة', 'questionnaire': 'استبيان الأمان', 'nca-ccc': 'ضوابط الحوسبة السحابية', 'pdpl': 'حماية البيانات الشخصية', 'vendors': 'المزودون'}
    sheets = []
    for key, body in re.findall(r'<table data-xlsx="([^"]+)">(.*?)</table>', src_, re.S):
        rows = [_cells(tr) for tr in re.findall(r'<tr>(.*?)</tr>', body, re.S)]
        if '<td>' not in body.split('</tr>')[0]:   # the first row is all headers
            head, rows = rows[0], rows[1:]
        else:
            head = [('البند', 'Item'), ('الوصف', 'Detail')]
        out = [[a for a, _ in head] + [e for _, e in head] + ['ملاحظات اللجنة / Committee notes']]
        out += [[a for a, _ in r] + [e for _, e in r] + [''] for r in rows]
        sheets.append((names[key], out))
    sheets.insert(0, ('اقرأني', [['حزمة المشتريات وتقنية المعلومات · وعد', 'Waad procurement and IT pack'],
                                 ['المصدر: ' + BASE + 'procurement.html', 'Source: ' + BASE + 'procurement.html'],
                                 ['تقييم ذاتي، وليس شهادة أو اعتمادا من أي جهة.', 'A self-assessment, not a certificate or an approval from any body.'],
                                 ['اكتبوا ملاحظاتكم في العمود الأخير من كل ورقة.', 'Write your notes in the last column of each sheet.']]))
    parts = [('[Content_Types].xml', '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>%s<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/></Types>' % ''.join('<Override PartName="/xl/worksheets/sheet%d.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>' % (i + 1) for i in range(len(sheets)))),
             ('_rels/.rels', '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>'),
             ('xl/workbook.xml', '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>%s</sheets></workbook>' % ''.join('<sheet name="%s" sheetId="%d" r:id="rId%d"/>' % (_xl(n), i + 1, i + 1) for i, (n, _) in enumerate(sheets))),
             ('xl/_rels/workbook.xml.rels', '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">%s<Relationship Id="rId%d" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>' % (''.join('<Relationship Id="rId%d" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet%d.xml"/>' % (i + 1, i + 1) for i in range(len(sheets))), len(sheets) + 1)),
             ('xl/styles.xml', '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><fonts count="2"><font><sz val="11"/><name val="Arial"/></font><font><b/><sz val="11"/><name val="Arial"/></font></fonts><fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills><borders count="1"><border/></borders><cellStyleXfs count="1"><xf/></cellStyleXfs><cellXfs count="3"><xf/><xf fontId="1" applyFont="1"><alignment vertical="top" wrapText="1"/></xf><xf applyAlignment="1"><alignment vertical="top" wrapText="1"/></xf></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>')]
    parts += [('xl/worksheets/sheet%d.xml' % (i + 1), _sheet(rows)) for i, (_, rows) in enumerate(sheets)]
    os.makedirs(os.path.join(D, 'files'), exist_ok=True)
    with zipfile.ZipFile(os.path.join(D, 'files', 'waad-security-questionnaire.xlsx'), 'w', zipfile.ZIP_STORED) as z:
        for name, data in parts:
            zi = zipfile.ZipInfo(name, date_time=(2026, 12, 1, 0, 0, 0)); zi.external_attr = 0o644 << 16
            z.writestr(zi, data.encode('utf-8'))
    return len(sheets)
print('built site/.well-known/security.txt + site/files/waad-security-questionnaire.xlsx', procurement_xlsx(), 'sheets')
