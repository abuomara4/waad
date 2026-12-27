"""The Saudi Labor Law, article by article, for «رشيد» (owner's request: Rasheed answers from the law itself).
Source: the official consolidated text published by the Bureau of Experts at the Council of Ministers
(laws.boe.gov.sa), which shows each article's original text and every amending decree. Run by hand when the law changes:
    python3 site/labor_law.py --fetch        # downloads the page, writes site/kb/labor_law.json
Nothing is merged by guesswork: an article replaced by a decree shows the decree's text; a repealed one says so; an
article changed in part (a word, an added paragraph) shows its original text followed by the amendment as published."""
import html, json, os, re, sys, urllib.request
D = os.path.dirname(os.path.abspath(__file__))
URL = 'https://laws.boe.gov.sa/BoeLaws/Laws/LawDetails/08381293-6388-48e2-8ad2-a9a700f2aa94/1'
OUT = os.path.join(D, 'kb', 'labor_law.json')

ONES = {'الأولى': 1, 'الحادية': 1, 'الثانية': 2, 'الثالثة': 3, 'الرابعة': 4, 'الخامسة': 5, 'السادسة': 6, 'السابعة': 7,
        'الثامنة': 8, 'التاسعة': 9, 'العاشرة': 10}
TENS = {'عشرة': 10, 'العشرون': 20, 'الثلاثون': 30, 'الأربعون': 40, 'الخمسون': 50, 'الستون': 60, 'السبعون': 70,
        'الثمانون': 80, 'التسعون': 90}
def number(title):
    """'المادة الثالثة والخمسون بعد المائة' → 153"""
    t = title.replace('المادة', '').strip()
    n = 0
    if 'بعد المائتين' in t: n, t = 200, t.replace('بعد المائتين', '')
    elif 'بعد المائة' in t: n, t = 100, t.replace('بعد المائة', '')
    elif t.strip() in ('المائة', 'المائتين', 'المائتان'): return 100 if 'المائة' in t else 200
    t = t.strip()
    if t == 'العاشرة': return n + 10
    parts = [p.strip() for p in t.replace(' و', ' ').split()]
    one = next((ONES[p] for p in parts if p in ONES), 0); ten = sum(TENS[p.lstrip('و')] for p in parts if p.lstrip('و') in TENS)
    if not one and not ten:
        ten = sum(TENS[p] for p in parts if p in TENS)
    return n + one + ten

def clean(t):
    t = re.sub(r'<br\s*/?>', '\n', t); t = re.sub(r'</p>|</li>', '\n', t); t = re.sub(r'<[^>]+>', '', t)
    t = html.unescape(t).replace('\xa0', ' ')
    t = re.sub(r'[ \t]+', ' ', t); t = re.sub(r' *\n *', '\n', t); t = re.sub(r'\n+', '\n', t)
    return t.strip()

DECREE = re.compile(r'\(\s*م\s*/\s*\d+\s*\)\s*و?تاريخ\s*[\d /]+\s*هـ?')
def decree(note):
    m = DECREE.search(note); return re.sub(r'\s+', ' ', m.group(0)).replace('( ', '(').replace(' )', ')') if m else ''

def norm_title(t):
    return re.sub(r'\s+', ' ', t.replace('ـ', '').replace('المائتان', 'المائتين')).strip(' :')

def segment(note, title):
    """a decree that rewrote several articles at once: the part of its text for this article"""
    heads = list(re.finditer(r'(?:^|["\n])\s*(المادة [^:\n"]{3,60}?)\s*:', note))
    for i, h in enumerate(heads):
        if norm_title(h.group(1)) == norm_title(title):
            end = heads[i + 1].start() if i + 1 < len(heads) else len(note)
            return note[h.end():end].strip().strip('"').strip()
    return ''

REPEAL = re.compile(r'(أُلغيت|ألغيت|حُذفت|حذفت) هذه المادة|إلغاء الباب')
FULL = re.compile(r'(?:هذه المادة|نص هذه المادة)[^"]{0,120}?(?:لتكون|ليكون|لتصبح|ليصبح|وإحلال النص الآتي محله)[^"]{0,40}?"(.+)"\s*\.?$', re.S)
# «وعدلت الفقرة (1) من هذه المادة لتكون بالنص الآتي: "…"»: only that paragraph changes (security review WAD-19: Art. 107's paragraph 1
# amendment replaced the whole article and dropped paragraphs 2 and 3, the weekly standard and work on holidays)
PARA = re.compile(r'(?:عدلت|عُدلت|تعديل)\s+الفقرة\s*\((\d+)\)\s+من (?:هذه )?المادة[^"]{0,320}?(?:لتكون|ليكون|لتصبح)[^"]{0,40}?"(.+)"\s*\.?$', re.S)
def para_replace(text, n, new):
    """the article's text with its numbered paragraph n («2 - …») replaced; None when the paragraphs cannot be told apart"""
    parts = re.split(r'(?m)^\s*(\d+)\s*-\s*', text.strip())
    if len(parts) < 3: return None
    head = parts[0].strip() + '\n' if parts[0].strip() else ''   # «ينتهي عقد العمل في أي من الأحوال الآتية:» stays above its paragraphs (Art. 74: the retirement age of M/134)
    nums, bodies = parts[1::2], parts[2::2]
    if str(n) not in nums: return None
    return head + '\n'.join('%s- %s' % (k, (new.strip() if k == str(n) else b.strip())) for k, b in zip(nums, bodies))
def current(a):
    """apply the decrees in order: status, the text in force, and the partial amendments still to read with it"""
    st, x, notes = 'orig', a['orig'], []
    for note in a['am']:
        pm = PARA.search(note)
        if pm and x and para_replace(x, pm.group(1), pm.group(2)):
            x, st = para_replace(x, pm.group(1), pm.group(2)), 'replaced'; notes.append(note[:pm.start(2)].rstrip(' "')); continue
        m = FULL.search(note)
        if REPEAL.search(note) and 'وإحلال' not in note: st, x, notes = 'repealed', '', [note]
        elif m and 'بإضافة' not in note[:m.start(1)] and 'إحلال كلمة' not in note: st, x, notes = 'replaced', m.group(1).strip(), [note[:m.start(1)].rstrip(' "')]
        elif segment(note, a['t']): st, x, notes = 'replaced', segment(note, a['t']), [note[:note.find('"') if '"' in note else 200].strip()]
        elif re.search(r'(وإعادة صياغت\w+|لتكون) في (مادتين|مادة واحدة|\w+ مواد)', note):   # folded into other articles
            into = [norm_title(h) for h in re.findall(r'(?:^|["\n])\s*(المادة [^:\n"]{3,60}?)\s*:', note)]
            st, x, notes = 'merged', '', [note[:note.find('"') if '"' in note else 400].strip()]; a['into'] = into
        else: notes.append(note); st = 'partial' if st != 'repealed' else st
    return st, x, notes

def parse(src):
    s = src[src.find('<h1 class="system_title">'):]
    part, out = '', []
    for it in re.split(r'<div class="article_item[ "]', s):
        hs = re.findall(r'<h3 class="center">\s*([^<]+?)\s*:?\s*</h3>', it)
        t = next((h for h in hs if h.startswith('المادة')), None)
        # an article added between two others («( التاسعة والسبعين مكرر )», the resignation article of M/44): number n + 0.1
        bis = next((re.sub(r'[()]', '', h).replace('مكرر', '').replace('المائتين', '@').replace('ين', 'ون').replace('@', 'المائتين').strip() for h in hs if 'مكرر' in h), None) if not t else None
        if bis: t = 'المادة ' + bis + ' مكرر'
        if t:
            am = [clean(p) for p in re.findall(r'<div class="article_item_popup">.*?<div class="HTMLContainer">(.*?)</div>\s*(?:<a [^>]*></a>\s*)?</div>', it, re.S)]
            rest = re.sub(r'<div style="display: none;".*?popup-list">.*?(?=<p><div class="HTMLContainer">)', '', it, flags=re.S)
            main = re.findall(r'<p><div class="HTMLContainer">(.*?)</div></p>', rest, re.S)
            a = dict(n=number(t.replace(' مكرر', '')) + (0.1 if bis else 0), t=t.strip(' :'), part=part, orig=clean(main[-1]) if main else '', am=am)
            a['st'], a['x'], a['notes'] = current(a)
            a['by'] = [decree(x) for x in am]
            if not a['n'] and 'المئتان' in t: a['n'] = 200
            m = re.match(r'-?\s*(?:[أا]\u064f?ضيفت هذه المادة|إضافة مادة)[^"]*"(.+)"', a['orig'], re.S)
            if m and a['st'] == 'orig':   # an article added later by a decree: its own text, the decree (and any note after) kept
                a['st'], a['x'] = 'added', m.group(1).strip()
                a['notes'] = [a['orig'][:m.start(1)].rstrip(' "\n')] + ([a['orig'][m.end():].strip(' .\n')] if a['orig'][m.end():].strip(' .\n') else [])
            out.append(a)
        for h in hs:
            if h.startswith('الباب'): part = h.strip(' :')
    return out

if __name__ == '__main__':
    if '--fetch' in sys.argv:
        req = urllib.request.Request(URL, headers={'User-Agent': 'Mozilla/5.0'})
        src = urllib.request.urlopen(req, timeout=60).read().decode('utf-8')
    else:
        src = open(sys.argv[1], encoding='utf-8').read()
    arts = parse(src)
    # a number used again by a later decree (233–235): the later article is the one in force
    seen = {}
    for i, x in enumerate(arts): seen[x['n']] = i
    arts = [x for i, x in enumerate(arts) if seen[x['n']] == i]
    keep = ('n', 't', 'part', 'st', 'x', 'notes', 'into', 'by')
    arts = [{k: x[k] for k in keep if x.get(k)} for x in arts]
    json.dump(dict(source=URL, issued='(م/51) وتاريخ 1426/8/23هـ', articles=arts), open(OUT, 'w', encoding='utf-8'), ensure_ascii=False, separators=(',', ':'))
    from collections import Counter
    print(len(arts), 'articles', dict(Counter(a['st'] for a in arts)), os.path.getsize(OUT) // 1024, 'KB')
