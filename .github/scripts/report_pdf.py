"""The owner's weekly management report as dashboard PDFs (Arabic and English): a cover, an executive dashboard,
then a dashboard page per department and an attention page. Charts are drawn here as SVG (vector, sharp in print).
Input: the owner_digest jsonb (0168). Pure functions; the notify job renders the HTML with Chromium."""
import html as _h, re
import math

NAVY, GOLD, BLUE, SAGE, RED, GREEN, GREY, LINE = '#142039', '#C9B27B', '#217FE1', '#81988C', '#C62828', '#2E7D32', '#6B7280', '#E6E8EC'
PAL = [BLUE, GOLD, SAGE, NAVY, '#9AA7B8', '#D9C9A0', '#B5C4BA']
AR_M = ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر']
EN_M = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']
EN_MF = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December']


def e(t): return _h.escape(str(t), quote=True)
def n(x):
    try: return float(x or 0)
    except (TypeError, ValueError): return 0.0
def money(x): return '{:,.2f}'.format(n(x))
def M(x, cls=''): return '<span class="m %s">⃁ %s</span>' % (cls, money(x))   # the riyal sign (WaadSAR font) left of the number
def num(x): v = n(x); return '{:,.0f}'.format(v) if v == int(v) else '{:,.1f}'.format(v)
def short(x):
    v = n(x); a = abs(v)
    return ('%s%.1fM' % ('-' if v < 0 else '', a / 1e6)).replace('.0M', 'M') if a >= 1e6 else ('%s%.0fK' % ('-' if v < 0 else '', a / 1e3)) if a >= 1e4 else ('%s%.1fK' % ('-' if v < 0 else '', a / 1e3)).replace('.0K', 'K') if a >= 1e3 else '{:,.0f}'.format(v)
def chg(c, p):
    c, p = n(c), n(p)
    return None if p == 0 else round((c - p) / abs(p) * 100)
def day(s, L):
    y, m, d = map(int, s.split('-')); return '%d %s' % (d, (AR_M if L == 0 else EN_M)[m - 1])
def span(a, b, L):
    y1, m1, d1 = map(int, a.split('-')); y2, m2, d2 = map(int, b.split('-')); mm = AR_M if L == 0 else EN_MF
    return ('%d–%d %s %d' % (d1, d2, mm[m1 - 1], y1)) if (y1, m1) == (y2, m2) else ('%d %s – %d %s %d' % (d1, mm[m1 - 1], d2, mm[m2 - 1], y2))

# ---------------- charts (SVG) ----------------
def spark(vals, color=BLUE, w=80, h=22):
    v = [n(x) for x in vals]
    if len(v) < 2 or max(v) == min(v) == 0: return ''
    lo, hi = min(v), max(v); rng = (hi - lo) or 1
    pts = ['%.1f,%.1f' % (i * (w - 4) / (len(v) - 1) + 2, h - 3 - (x - lo) / rng * (h - 6)) for i, x in enumerate(v)]
    return ('<svg width="%d" height="%d" viewBox="0 0 %d %d"><polyline points="%s" fill="none" stroke="%s" stroke-width="2" stroke-linejoin="round" stroke-linecap="round"/>'
            '<circle cx="%s" cy="%s" r="2.6" fill="%s"/></svg>') % (w, h, w, h, ' '.join(pts), color, pts[-1].split(',')[0], pts[-1].split(',')[1], color)

def _ticks(lo, hi, k=4):
    if hi == lo: hi = lo + 1
    raw = (hi - lo) / k; mag = 10 ** math.floor(math.log10(raw)); step = min([s * mag for s in (1, 2, 2.5, 5, 10)], key=lambda s: abs(s - raw))
    a = math.floor(lo / step) * step; out = [a]
    while out[-1] < hi - step * 0.001: out.append(out[-1] + step)
    return out

def line_chart(xlabels, series, w=600, h=230, area_first=True):
    """series: [(label, values, color)]"""
    allv = [n(x) for _, vs, _ in series for x in vs] or [0]
    lo, hi = min(0, min(allv)), max(allv) or 1; tk = _ticks(lo, hi); lo, hi = tk[0], tk[-1]
    L, R, T, B = 52, 26, 14, 30; pw, ph = w - L - R, h - T - B; nx = max(len(xlabels) - 1, 1)
    X = lambda i: L + i * pw / nx; Y = lambda v: T + ph - (n(v) - lo) / ((hi - lo) or 1) * ph
    g = ''.join('<line x1="%d" x2="%d" y1="%.1f" y2="%.1f" stroke="%s" stroke-dasharray="%s"/><text x="%d" y="%.1f" text-anchor="end" class="ax">%s</text>'
                % (L, w - R, Y(t), Y(t), LINE, '0' if t == 0 else '3 3', L - 6, Y(t) + 3.5, short(t)) for t in tk)
    g += ''.join('<text x="%.1f" y="%d" text-anchor="middle" class="ax">%s</text>' % (X(i), h - 8, e(l)) for i, l in enumerate(xlabels))
    for k, (lab, vs, col) in enumerate(series):
        pts = ' '.join('%.1f,%.1f' % (X(i), Y(v)) for i, v in enumerate(vs))
        if k == 0 and area_first: g += '<polygon points="%.1f,%.1f %s %.1f,%.1f" fill="%s" fill-opacity=".10"/>' % (X(0), Y(lo), pts, X(len(vs) - 1), Y(lo), col)
        g += '<polyline points="%s" fill="none" stroke="%s" stroke-width="2.4" stroke-linejoin="round"/>' % (pts, col)
        g += ''.join('<circle cx="%.1f" cy="%.1f" r="%s" fill="%s" stroke="#fff" stroke-width="1.2"/>' % (X(i), Y(v), 3.6 if i == len(vs) - 1 else 2.4, col) for i, v in enumerate(vs))
    return '<svg viewBox="0 0 %d %d" width="100%%" preserveAspectRatio="xMidYMid meet" direction="ltr">%s</svg>' % (w, h, g)

def bar_chart(xlabels, series, w=600, h=230, line=None):
    """grouped bars; series: [(label, values, color)]; line: optional (label, values, color) drawn over the bars"""
    allv = [n(x) for _, vs, _ in series for x in vs] + ([n(x) for x in line[1]] if line else []) or [0]
    lo, hi = min(0, min(allv)), max(allv) or 1; tk = _ticks(lo, hi); lo, hi = tk[0], tk[-1]
    L, R, T, B = 52, 12, 14, 30; pw, ph = w - L - R, h - T - B; nx = len(xlabels) or 1; gw = pw / nx; bw = min(gw * 0.7 / max(len(series), 1), 26)
    Y = lambda v: T + ph - (n(v) - lo) / ((hi - lo) or 1) * ph
    g = ''.join('<line x1="%d" x2="%d" y1="%.1f" y2="%.1f" stroke="%s" stroke-dasharray="%s"/><text x="%d" y="%.1f" text-anchor="end" class="ax">%s</text>'
                % (L, w - R, Y(t), Y(t), LINE, '0' if t == 0 else '3 3', L - 6, Y(t) + 3.5, short(t)) for t in tk)
    for i, lab in enumerate(xlabels):
        cx = L + gw * i + gw / 2; x0 = cx - bw * len(series) / 2
        for k, (_, vs, col) in enumerate(series):
            v = n(vs[i]); y = Y(max(v, 0)); hh = abs(Y(v) - Y(0))
            g += '<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="3" fill="%s"%s/>' % (x0 + k * bw + 1, y if v >= 0 else Y(0), bw - 2, max(hh, 0.8), col, '' if i == nx - 1 else ' fill-opacity=".78"')
        g += '<text x="%.1f" y="%d" text-anchor="middle" class="ax">%s</text>' % (cx, h - 8, e(lab))
    if line:
        pts = ' '.join('%.1f,%.1f' % (L + gw * i + gw / 2, Y(v)) for i, v in enumerate(line[1]))
        g += '<polyline points="%s" fill="none" stroke="%s" stroke-width="2.4"/>' % (pts, line[2]) + ''.join('<circle cx="%.1f" cy="%.1f" r="2.8" fill="%s"/>' % (L + gw * i + gw / 2, Y(v), line[2]) for i, v in enumerate(line[1]))
    return '<svg viewBox="0 0 %d %d" width="100%%" preserveAspectRatio="xMidYMid meet" direction="ltr">%s</svg>' % (w, h, g)

def donut(parts, center='', sub='', size=140):
    tot = sum(max(n(v), 0) for _, v, _ in parts)
    r, cx, cy, sw = size / 2 - 14, size / 2, size / 2, 22
    g = '<circle cx="%d" cy="%d" r="%.1f" fill="none" stroke="%s" stroke-width="%d"/>' % (cx, cy, r, LINE, sw)
    if tot > 0:
        a0 = -math.pi / 2
        for _, v, col in parts:
            v = max(n(v), 0)
            if v <= 0: continue
            a1 = a0 + v / tot * 2 * math.pi - (0.0001 if v == tot else 0)
            large = 1 if a1 - a0 > math.pi else 0
            g += '<path d="M %.2f %.2f A %.1f %.1f 0 %d 1 %.2f %.2f" fill="none" stroke="%s" stroke-width="%d"/>' % (cx + r * math.cos(a0), cy + r * math.sin(a0), r, r, large, cx + r * math.cos(a1), cy + r * math.sin(a1), col, sw)
            a0 = a1
    g += '<text x="%d" y="%d" text-anchor="middle" class="dc">%s</text><text x="%d" y="%d" text-anchor="middle" class="ds">%s</text>' % (cx, cy + 4, e(center), cx, cy + 20, e(sub))
    return '<svg viewBox="0 0 %d %d" width="%d" height="%d">%s</svg>' % (size, size, size, size, g)

def legend(parts, money_vals=False, total=None):
    tot = total if total is not None else sum(max(n(v), 0) for _, v, _ in parts)
    return '<div class="lgd">%s</div>' % ''.join('<div><i style="background:%s"></i><span>%s</span><b>%s</b>%s</div>' % (
        col, e(lab), M(v) if money_vals else num(v), '<em>%d%%</em>' % round(100 * n(v) / tot) if tot else '') for lab, v, col in parts)

def stackbar(parts):
    """one segmented bar with a compact legend (share of each part)"""
    tot = sum(max(n(v), 0) for _, v, _ in parts) or 1
    return ('<div class="sb">%s</div><div class="sbl">%s</div>' % (
        ''.join('<i style="width:%.2f%%;background:%s"></i>' % (max(n(v), 0) / tot * 100, col) for _, v, col in parts if n(v) > 0),
        ''.join('<span><i style="background:%s"></i>%s <b>%s</b> <em>%d%%</em></span>' % (col, e(lab), M(v), round(100 * max(n(v), 0) / tot)) for lab, v, col in parts)))

def dtable(cols, rows, empty='—'):
    """a compact detail table; cols: [(header, fn(row) -> html, 'r' for numbers)]"""
    if not rows: return '<p class="mut">%s</p>' % e(empty)
    return '<table class="dt"><thead><tr>%s</tr></thead><tbody>%s</tbody></table>' % (
        ''.join('<th class="%s">%s</th>' % (al, e(h)) for h, _, al in cols), ''.join('<tr>%s</tr>' % ''.join('<td class="%s">%s</td>' % (al, ('<a class="rl" href="%s">%s</a>' % (e(r['_u']), f(r)) if i == 0 and r.get('_u') else f(r))) for i, (_, f, al) in enumerate(cols)) for r in rows))

def hbars(items, color=BLUE, money_vals=True, maxv=None):
    """items: [(label, value)] → horizontal bars with the value"""
    mx = maxv or max([abs(n(v)) for _, v in items] or [1]) or 1
    return '<div class="hb">%s</div>' % ''.join('<div class="r"><span class="l">%s</span><span class="t"><i style="width:%.1f%%;background:%s"></i></span><b>%s</b></div>' % (
        e(l), max(2, abs(n(v)) / mx * 100), color, M(v) if money_vals else num(v)) for l, v in items)

# ---------------- the report ----------------
T = {  # (Arabic, English)
 'title': ('التقرير الأسبوعي للإدارة', 'Weekly Management Report'), 'exec': ('لوحة الإدارة التنفيذية', 'Executive dashboard'),
 'fin': ('المالية', 'Finance'), 'sales': ('المبيعات والعملاء', 'Sales and customers'), 'stock': ('المشتريات والمخزون', 'Purchasing and inventory'),
 'hr': ('الموارد البشرية', 'Human resources'), 'proj': ('المشاريع', 'Projects'), 'att': ('يحتاج انتباهك', 'Needs your attention'),
 'sum': ('الخلاصة', 'In short'), 'contents': ('محتويات التقرير', 'Contents'), 'week': ('الأسبوع', 'Week'), 'gen': ('أُعد في', 'Prepared on'),
 'vs': ('مقارنة بالأسبوع الماضي', 'vs last week'), 'w8': ('آخر 8 أسابيع', 'Last 8 weeks'),
 'sales_v': ('المبيعات', 'Sales'), 'collected': ('المحصّل', 'Collected'), 'paid': ('المدفوع', 'Paid out'), 'rev': ('الإيرادات', 'Revenue'), 'exp': ('المصروفات', 'Expenses'),
 'profit': ('صافي الربح', 'Net profit'), 'cash': ('الصندوق والبنك', 'Cash and bank'), 'recv': ('مستحق على العملاء', 'Owed by customers'), 'overdue': ('متأخرات العملاء', 'Overdue receivables'),
 'pay7': ('للموردين خلال 7 أيام', 'Due to suppliers in 7 days'), 'aging': ('أعمار ديون العملاء', 'Receivables by age'), 'expmix': ('توزيع مصروفات الأسبوع', 'This week\'s expenses'),
 'not_due': ('لم يستحق', 'Not due'), 'd30': ('1–30 يوما', '1–30 days'), 'd60': ('31–60', '31–60'), 'd90': ('61–90', '61–90'), 'o90': ('أكثر من 90', 'Over 90'),
 'invoices': ('الفواتير', 'Invoices'), 'avg': ('متوسط الفاتورة', 'Average invoice'), 'newc': ('عملاء جدد', 'New customers'), 'quotes': ('عروض مقبولة', 'Quotes accepted'),
 'pipe': ('الفرص المفتوحة', 'Open pipeline'), 'topc': ('أكبر العملاء هذا الأسبوع', 'Top customers this week'), 'topi': ('الأصناف الأعلى مبيعا', 'Best-selling items'),
 'stages': ('الفرص حسب المرحلة', 'Opportunities by stage'), 'purch': ('المشتريات', 'Purchases'), 'stockv': ('قيمة المخزون', 'Stock value'), 'slow': ('راكد', 'Slow-moving'),
 'active': ('نشط', 'Moving'), 'runout': ('أصناف تنفد قريبا (أيام متبقية)', 'Items running out (days left)'), 'latepo': ('أوامر شراء متأخرة', 'Late purchase orders'),
 'staff': ('الموظفون', 'Staff'), 'saudi': ('السعوديون', 'Saudis'), 'nitw': ('نسبة نطاقات (الموزونة)', 'Nitaqat weighted ratio'), 'nonsaudi': ('غير السعوديين', 'Non-Saudis'), 'present': ('أيام الحضور', 'Days present'),
 'latea': ('حضور متأخر', 'Late arrivals'), 'leave': ('في إجازة', 'On leave'), 'open': ('وظائف شاغرة', 'Open positions'), 'bydept': ('الموظفون حسب القسم', 'Staff by department'),
 'mix': ('التوطين', 'Saudization'), 'attend': ('الحضور والتأخير', 'Attendance and lateness'), 'projects': ('إنجاز المشاريع (الفعلي مقابل المخطط)', 'Project progress (actual vs planned)'),
 'hours': ('ساعات العمل', 'Hours logged'), 'actual': ('الفعلي', 'Actual'), 'planned': ('المخطط', 'Planned'), 'notes': ('ملاحظات', 'Notes'),
 'nothing': ('لا يوجد ما يحتاج انتباهك هذا الأسبوع', 'Nothing needs your attention this week'), 'forecast': ('تنبيهات تنبؤية', 'Forecast alerts'),
 'disc': ('الأرقام مأخوذة من بيانات منشأتك في نظام وعد، والتوقعات تقديرات للتخطيط وليست أرقاما مضمونة.', 'The figures are taken from your company\'s data in Waad; forecasts are planning estimates, not guaranteed figures.'),
 'nodata': ('لا توجد بيانات كافية', 'Not enough data'), 'payroll': ('مسير هذا الشهر', 'This month\'s payroll'), 'attr': ('مؤشر ترك مرتفع', 'High leaving indicator'),
 'stopped': ('عملاء توقفوا عن الشراء', 'Customers who stopped buying'), 'lowcash': ('السيولة المتوقعة تقل عن الرواتب بعد أسبوع', 'Expected cash falls below payroll in week'),
 'neg': ('رصيد الصندوق والبنك بالسالب: غالبا لم يُسجّل الرصيد الافتتاحي أو سُجّلت مدفوعات أكثر من المقبوضات.', 'Cash and bank is negative: the opening balance is probably missing, or more was paid than received.'),
}
STAGE = {'new': ('جديدة', 'New'), 'contacted': ('تم التواصل', 'Contacted'), 'qualified': ('مؤهلة', 'Qualified'), 'proposal': ('عرض مقدم', 'Proposal'), 'negotiation': ('تفاوض', 'Negotiation')}
REQ = {'leave': ('إجازة', 'leave'), 'permit': ('استئذان', 'permission'), 'cert': ('تعريف', 'certificate'), 'advance': ('سلفة', 'advance'), 'expense': ('مصروف', 'expense'), 'purchase': ('شراء', 'purchase'),
       'trip': ('رحلة عمل', 'trip'), 'ticket': ('تذكرة', 'ticket'), 'visa': ('تأشيرة', 'visa'), 'resign': ('استقالة', 'resignation'), 'update': ('تحديث بيانات', 'update'), 'punch': ('بصمة', 'punch'),
       'overtime': ('عمل إضافي', 'overtime'), 'remote': ('عن بعد', 'remote'), 'move': ('نقل/ترقية', 'transfer'), 'settle': ('تسوية', 'settlement')}
DOC = {'iqama': ('إقامة', 'Iqama'), 'passport': ('جواز', 'Passport'), 'work_permit': ('رخصة عمل', 'Work permit'), 'national_id': ('هوية', 'ID'), 'health': ('شهادة صحية', 'Health card'), 'driving': ('رخصة قيادة', 'Driving licence'), 'other': ('أخرى', 'Other')}
PAY = {'draft': ('مسودة لم يُعتمد', 'draft, not approved'), 'approved': ('معتمد', 'approved'), 'paid': ('مصروف', 'paid')}


KT = {'week': ('التقرير الأسبوعي للإدارة', 'Weekly Management Report'), 'month': ('التقرير الشهري للإدارة', 'Monthly Management Report'),
      'quarter': ('التقرير الربعي للإدارة', 'Quarterly Management Report'), 'half': ('التقرير النصف سنوي للإدارة', 'Half-year Management Report'),
      'year': ('التقرير السنوي للإدارة', 'Annual Management Report'), 'custom': ('تقرير الفترة للإدارة', 'Period Management Report')}
SPAN = {'week': ('آخر 8 أسابيع', 'Last 8 weeks'), 'month': ('آخر 12 شهرا', 'Last 12 months'), 'quarter': ('آخر 8 أرباع', 'Last 8 quarters'), 'half': ('آخر 6 أنصاف سنوية', 'Last 6 half-years'), 'year': ('آخر 5 سنوات', 'Last 5 years')}
VS = {'week': ('الأسبوع الماضي', 'last week'), 'month': ('الشهر السابق', 'the previous month'), 'quarter': ('الربع السابق', 'the previous quarter'), 'half': ('النصف السابق', 'the previous half-year'),
      'year': ('السنة السابقة', 'the previous year'), 'custom': ('الفترة السابقة', 'the previous period')}
def plabel(s, step, L):
    y, m, d = map(int, s.split('-'))
    if step == 'week': return day(s, L)
    if step == 'month': return '%s %02d' % ((AR_M if L == 0 else EN_M)[m - 1], y % 100)
    if step == 'quarter': return 'Q%d %02d' % ((m - 1) // 3 + 1, y % 100)
    if step == 'half': return 'H%d %02d' % (1 if m <= 6 else 2, y % 100)
    return str(y)
SUBS = {'purch': 'fin', 'stock': 'fin', 'recruit': 'hr', 'train': 'hr'}   # departments that stand under another: in its manager's report, or sent on their own
OTHER_DEPTS = [('recruit', 'التوظيف', 'Recruitment', '#/recruit'), ('train', 'التدريب', 'Training', '#/training'), ('mfg', 'التصنيع والجودة', 'Manufacturing and quality', '#/mfg'), ('cs', 'خدمة العملاء', 'Customer service', '#/csdash'), ('it', 'تقنية المعلومات', 'IT', '#/it'),
               ('legal', 'الشؤون القانونية', 'Legal', '#/legal'), ('grc', 'الحوكمة والمخاطر', 'Governance and risk', '#/grc'), ('adm', 'الشؤون الإدارية', 'Administration', '#/mgroffice')]
DAY_NAMES = [('sales', 'المبيعات', 'Sales'), ('fin', 'المالية', 'Finance'), ('purch', 'المشتريات', 'Purchasing'), ('stock', 'المخزون', 'Inventory'), ('hr', 'الموارد البشرية', 'Human resources'), ('recruit', 'التوظيف', 'Recruitment'), ('train', 'التدريب', 'Training'), ('mfg', 'التصنيع والجودة', 'Manufacturing and quality'),
             ('proj', 'المشاريع', 'Projects'), ('cs', 'خدمة العملاء', 'Customer service'), ('it', 'تقنية المعلومات', 'IT'), ('legal', 'الشؤون القانونية', 'Legal'), ('grc', 'الحوكمة والمخاطر', 'Governance and risk'), ('adm', 'الشؤون الإدارية', 'Administration')]
class Z(dict):
    """a figures dict where a figure left out of a manager's report reads as 0"""
    def __missing__(self, k): return 0

_WM = None
def waad_mark():   # Waad's white mark for the dark bar
    global _WM
    if _WM is None:
        try: import base64, os; _WM = 'data:image/png;base64,' + base64.b64encode(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'site', 'img', 'logo-mail-w.png'), 'rb').read()).decode()
        except Exception: _WM = ''
    return _WM
def rep_title(kind, names, L):
    """the title on the cover, on every page, in the e-mail and its subject: the management's report, or a department's («التقرير اليومي لقسم المشتريات»)"""
    if not names: return ('التقرير اليومي للإدارة', 'Daily Management Report')[L] if kind == 'day' else KT.get(kind, KT['week'])[L]
    base = (('التقرير اليومي', 'Daily report') if kind == 'day' else (KT.get(kind, KT['week'])[0].replace(' للإدارة', ''), KT.get(kind, KT['week'])[1].replace(' Management Report', ' report')))[L]
    if L: return '%s: %s' % (base, ', '.join(x[1] for x in names[:-1]) + (' and ' if len(names) > 1 else '') + names[-1][1])
    ns = [re.sub(r'^(قسم|إدارة|ادارة)\s+', '', x[0]) for x in names]
    return '%s %s %s' % (base, 'لقسم' if len(ns) == 1 else 'لقسمي' if len(ns) == 2 else 'لأقسام', ' و'.join(ns))
def sec_names(secs, df):   # the departments a recipient chose, in the order of the report; None = the whole report
    if not secs or 'exec' in secs: return None
    return [(a, b) for k, a, b in DAY_NAMES if k in secs and not (k in SUBS and SUBS[k] in secs)] + [(v.get('ar') or '', v.get('en') or v.get('ar') or '') for k, v in sorted((df or {}).items(), key=lambda x: str(x[1].get('ar'))) if k in secs and k.startswith('d:')] or None
ABS_T = ('الغياب والمادة 80', 'Absence and article 80')
def absence_body(rows, L, app_url):   # whoever nears or passes the absence limits of art. 80(7): by name, inside the report only
    A = lambda ar, en: (ar, en)[L]
    return ('<div class="card"><h3>%s</h3>%s</div>' % (A('موظفون يحتاج غيابهم إجراء', 'Staff whose absence needs action'), dtable([(A('الموظف', 'Employee'), lambda x: e(x['name'] if L == 0 else x.get('name_en') or x['name']), ''), (A('القسم', 'Department'), lambda x: e(x.get('dept') or '—'), ''),
            (A('انقطاع متصل (أيام عمل)', 'In a row (working days)'), lambda x: '<b>%s</b>' % num(x['streak']) if n(x['streak']) and x['level'] != 'never' else '—', 'r'), (A('مجموع السنة العقدية', 'Contract year total'), lambda x: num(x['total']) if x['level'] != 'never' else '—', 'r'),
            (A('المطلوب', 'What to do'), lambda x: '<span style="color:%s">%s</span>' % (RED if x['lv'] == 2 else '#8A6D1F', e(x[('ar', 'en')[L]])), '')], [dict(x, _u=app_url + '#/absence/' + x['id'] if app_url else '') for x in rows]))
            + '<div class="nbar"><b>%s</b><span>%s</span></div>' % (A('المادة 80 (الفقرة 7)', 'Article 80(7)'), A('يجوز الفصل إذا زاد الغياب دون سبب مشروع على 30 يوما متفرقة في السنة العقدية أو 15 يوما متتالية، بعد إنذار كتابي عند 20 يوما في الحالة الأولى أو 10 أيام في الثانية، ومع إتاحة الفرصة للموظف ليبدي أسبابه. تأكد من عدم وجود عذر قبل أي إجراء.',
                'Dismissal is allowed when absence without a lawful reason passes 30 separate days in the contract year or 15 days in a row, after a written warning at 20 days in the first case or 10 in the second, and once the employee has been given the chance to object. Check for an excuse before any step.')))

CAMP_T = ('الحملات والإعلانات', 'Campaigns and advertising')
def camps_card(rows, L, app_url=''):   # 0347: a marketing department's own table: every campaign and advertisement, what it cost and what it brought
    A = lambda ar, en: (ar, en)[L]; dash = '<span class="mut">%s</span>' % A('لم يُحدد', 'Not set')
    sp = lambda r: '<b style="color:%s">%s</b>' % (RED if n(r.get('budget')) and n(r['spent']) > n(r['budget']) else '#142039', M(r['spent']))
    return '<div class="card"><h3>%s</h3>%s</div>' % (CAMP_T[L], dtable([(A('الحملة أو الإعلان', 'Campaign or advertisement'), lambda r: e(r['name']), ''), (A('القناة', 'Channel'), lambda r: e(r[('ar', 'en')[L]]), ''), (A('الميزانية', 'Budget'), lambda r: M(r['budget']) if r.get('budget') is not None else dash, 'r'), (A('صُرف', 'Spent'), sp, 'r'),
        (A('عملاء محتملون', 'Leads'), lambda r: num(r['leads']), 'r'), (A('صاروا عملاء', 'Customers won'), lambda r: num(r['won']), 'r'), (A('تكلفة العميل المحتمل', 'Cost per lead'), lambda r: M(r['cpl']) if r.get('cpl') is not None else '<span class="mut">%s</span>' % A('لا يوجد بعد', 'None yet'), 'r'), (A('الإيراد', 'Revenue'), lambda r: M(r['rev']), 'r')],
        [dict(r, _u=app_url + '#/marketing/' + r['id'] if app_url else '') for r in rows[:12]]))
SUB_ST = ' style="padding-inline-start:6mm"'   # a department under another in the contents
def cover_html(title, name, when, L, logo, co, toc, url):
    """the same cover for every report: the company's logo, «Prepared in Waad», the title, the company, the period, the contents"""
    A = lambda ar, en: (ar, en)[L]
    return ('<section class="pg cover"><a id="p1"></a><div class="cv">%s<div class="brand">%s</div><h1%s>%s</h1><h2>%s</h2><div class="cw">%s</div><div class="toc"><b>%s</b><div class="tocg" style="%s">%s</div></div>%s<div class="gen">%s</div></div></section>') % (
        '<span class="cvl"><img src="%s" alt=""></span>' % e(co) if co else '<img src="%s" alt="">' % logo, A('أُعدّ في منصة وعد', 'Prepared in Waad'), ' style="font-size:24pt"' if len(title) > 34 else '', e(title), e(name), when, A('محتويات التقرير', 'Contents'), 'grid-template-columns:repeat(%d,minmax(0,%dmm));grid-template-rows:repeat(%d,auto)' % ((lambda c_: (c_, 72 if c_ < 3 else 58 if c_ == 3 else 48, max(1, -(-len(toc) // c_))))(1 if len(toc) <= 3 else 2 if len(toc) <= 12 else 3 if len(toc) <= 24 else 4)), ''.join(toc),
        '<a class="ho cvi" href="%s">%s ↗</a>' % (e(url), A('افتح التقرير التفاعلي في وعد', 'Open the interactive report in Waad')) if url else '', A('التحليل بالرسوم والأرقام من بيانات المنشأة', 'Charts and figures from the company\'s own data'))
def brand_head(sec, name, sub, L, logo, co, pg='', left=''):
    """the bar of every page: the company's logo (its initial without one) and name on one side, the page and Waad's mark on the other"""
    mark = '<span class="col"><img src="%s" alt=""></span>' % e(co) if co else '<span class="col"><b>%s</b></span>' % e(str(name).strip()[:1])
    return '<header class="hd"><div class="hl">%s<div><b>%s</b><span>%s</span></div></div><div class="hs">%s</div>%s<div class="wd">%s</div>%s</header>' % (mark, e(name), sub, e(sec), left, '<img src="%s" alt="وعد Waad">' % waad_mark() if waad_mark() else '<span>%s</span>' % ('منصة وعد', 'Waad')[L], '<div class="hp">%s</div>' % pg if pg else '')

def report_html(name, dg, L, insights, logo='', sar_font='', today='', app_url='', co=''):
    kind, step = dg.get('kind') or 'week', dg.get('step') or 'week'
    ttl = rep_title(kind, sec_names(dg.get('sections'), dg.get('df')), L)
    t = lambda k: (ttl if k == 'title' else SPAN[step][L] if k == 'w8' else T[k][L])
    secs = dg.get('sections')   # a report for one manager carries only his sections (report_pick); None = the owner's full report
    sec_ok = lambda s_: secs is None or 'exec' in secs or s_ in secs
    c, p = Z(dg['cur']), Z(dg['prev']); ser = [Z(x_) for x_ in dg.get('series') or []]
    if dg.get('ly'): dg = dict(dg, ly=Z(dg['ly']))
    # every record in the detail tables opens in Waad: employees, customers, projects
    if app_url:
        for sec_, tabs_ in (dg.get('d') or {}).items():
            for k_, rows_ in (tabs_ or {}).items():
                for r_ in rows_ if isinstance(rows_, list) else []:
                    if isinstance(r_, dict):
                        if r_.get('pid'): r_['_u'] = app_url + '#/customer/' + r_['pid']
                        elif r_.get('id'): r_['_u'] = app_url + ('#/projects/' if sec_ == 'proj' else '#/emp/') + r_['id']
    wl = [plabel(x['w'], step, L) for x in ser]
    S = lambda k: [n(x.get(k)) for x in ser]
    when = span(c['from'], c['to'], L)
    def chip(cur, prev, good=True):
        ch = chg(cur, prev)
        if ch is None: return '<span class="chip">—</span>'
        col = GREY if ch == 0 else (GREEN if (ch > 0) == good else RED)
        return '<span class="chip" style="color:%s;background:%s14">%s %d%%</span>' % (col, col, '▲' if ch > 0 else '▼' if ch < 0 else '■', abs(ch))
    def kpi(label, value, cur=None, prev=None, good=True, sp=None, spc=BLUE, neg=False):
        return ('<div class="kpi"><div class="kl">%s</div><div class="kv%s">%s</div><div class="kf">%s<span class="sp">%s</span></div></div>'
                % (e(label), ' neg' if neg else '', value, chip(cur, prev, good) + '<small>%s</small>' % t('vs') if prev is not None else '', spark(sp, spc) if sp else ''))
    def head(sec, pg, route=''):   # an anchor per page (the contents links here), a heading for the PDF bookmarks, back to contents, open in Waad
        return '<a id="p%d"></a><h2 class="ol">%s</h2>' % (pg, e(sec)) + brand_head(sec, name, '%s · %s · %s' % (t('title'), when, ('▲▼ النسب مقارنة ب' + VS[kind][0], '▲▼ changes vs ' + VS[kind][1])[L]), L, logo, co, pg,
                   ('<a class="ho" href="%s%s">%s ↗</a>' % (e(app_url), route, ('افتح في وعد', 'Open in Waad')[L]) if app_url and route else '') + '<a class="bk" href="#p1">↑ %s</a>' % ('المحتويات', 'Contents')[L])
    KROUTE = {t('overdue'): '#/dunning', t('cash'): '#/bankmatch', t('staff'): '#/employees', t('present'): '#/att', t('latea'): '#/att', t('leave'): '#/approvals',
              t('open'): '#/recruit', t('collected'): '#/payments', t('sales_v'): '#/sales', t('invoices'): '#/sales', t('quotes'): '#/quotes', t('pipe'): '#/crm', t('purch'): '#/purchases'}
    def klink(k_, route):   # a KPI card opens its own screen (or the department's)
        m_ = re.search(r'<div class="kl">(.*?)</div>', k_); u_ = KROUTE.get(_h.unescape(m_.group(1)) if m_ else '', route)
        return '<a class="kpi" href="%s%s">%s</a>' % (e(app_url), u_, k_[len('<div class="kpi">'):-len('</div>')]) if app_url and u_ and k_.startswith('<div class="kpi">') else k_
    def hlink(title, route):
        return '<a class="hl2" href="%s%s">%s ↗</a>' % (e(app_url), route, e(title)) if app_url and route else e(title)
    def card(title, body, cls=''):
        return '<div class="card %s"><h3>%s</h3>%s</div>' % (cls, e(title), body)
    def notes(lst):
        return card(t('notes'), ''.join('<p>%s</p>' % x for x in lst), 'notes') if lst else ''
    mods = dg.get('modules') or []; X = dg.get('x') or {}; ly = dg.get('ly')
    nodata = lambda: '<p class="mut">%s</p>' % t('nodata')
    A = lambda ar, en: (ar, en)[L]   # one sentence in the page language
    def vsly(cur, lyv):   # «same period last year» sentence, when there is one
        if not ly: return None
        ch = chg(cur, lyv); return None if ch is None else A('مقارنة بنفس الفترة من العام الماضي: %s %d%%' % ('أعلى' if ch >= 0 else 'أقل', abs(ch)), 'Against the same period last year: %d%% %s' % (abs(ch), 'higher' if ch >= 0 else 'lower'))
    def names(lst, k=5):
        lst = lst or []; return '، '.join(e(x) for x in lst[:k]) + (A(' و%d غيرهم', ' and %d more') % (len(lst) - k) if len(lst) > k else '') if L == 0 else ', '.join(e(x) for x in lst[:k]) + (' and %d more' % (len(lst) - k) if len(lst) > k else '')
    def follow(title, att, nts, extra=''):   # the «needs your attention and notes» page of a department
        a_html = ''.join('<p><span class="dot"></span>%s</p>' % x for x in att) or '<p class="mut">%s</p>' % t('nothing')
        n_html = ''.join('<p>• %s</p>' % x for x in nts) or '<p class="mut">—</p>'
        return '<div class="g2c">%s%s</div>%s' % (card(t('att'), a_html, 'attn'), card(t('notes'), n_html, 'notes'), extra)
    # each department: KPIs, «needs your attention» tiles, a main chart with a side card, a bottom row with the notes;
    # a continuation page only when there is more than fits well on one page
    TROUTE = {'منقطعون عن الحضور': '#/att', 'إقامات ورخص عمل تنتهي (60 يوما)': '#/expats', 'جوازات تنتهي (60 يوما)': '#/docs', 'هويات ورخص وشهادات صحية تنتهي': '#/docs',
      'عقود عمل تنتهي (60 يوما)': '#/employees', 'فترات تجربة تنتهي (30 يوما)': '#/probation', 'تأخروا عن العودة من السفر': '#/travel', 'خارج المملكة الآن': '#/expats', 'نقل كفالة جارٍ': '#/expats',
      'طلبات بانتظار الاعتماد': '#/approvals', 'مخالفات لم يُبت فيها': '#/penalties', 'دورات إلزامية متأخرة': '#/courses', 'مؤشر ترك العمل مرتفع': '#/predict/hr',
      'فواتير عملاء متأخرة': '#/dunning', 'فواتير موردين متأخرة': '#/purchases', 'للموردين خلال 7 أيام': '#/payrun', 'شيكات تستحق خلال 7 أيام': '#/cheques', 'أقساط قروض خلال 15 يوما': '#/facilities',
      'حركات بنكية لم تُطابق': '#/bankmatch', 'قيود بانتظار الاعتماد': '#/journal', 'السيولة تقل عن الرواتب': '#/predict/finance',
      'عروض أسعار تنتهي خلال 7 أيام': '#/quotes', 'عملاء توقفوا عن الشراء': '#/predict/sales', 'تذاكر دعم مفتوحة': '#/tickets', 'عقود عملاء تنتهي': '#/agreements', 'متأخرات العملاء': '#/dunning',
      'أوامر شراء تأخر وصولها': '#/porders', 'طلبات شراء بانتظار الاعتماد': '#/approvals', 'يتأخر في توريداته': '#/predict/stock', 'فواتير موردين متأخرة السداد': '#/purchases',
      'أصناف تنفد خلال أسبوعين': '#/demand', 'دفعات قد تنتهي صلاحيتها': '#/expiry', 'جرد مفتوح لم يُرحّل': '#/counts', 'مخزون راكد': '#/predict/stock',
      'تأخر متوقع': '#/predict/projects', 'تجاوز متوقع للميزانية': '#/predict/projects', 'ساعات بانتظار الاعتماد': '#/projects', 'مراحل تنتهي هذا الأسبوع': '#/projects', 'موظفون فوق طاقتهم': '#/resources'}
    DROUTE = {t('hr'): '#/hrdash', t('fin'): '#/dash/finance', t('sales'): '#/dash/sales', A('المشتريات', 'Purchasing'): '#/porders', A('المخزون', 'Inventory'): '#/items', t('proj'): '#/projects', t('exec'): '#/home', t('forecast'): '#/predict'}
    D = []   # dict(title, kpis, tiles[(big, label, sub, sev, route)], main(title, html), side, row[cards], notes[], extra[cards])
    def T_(big, ar, en, sub='', sev='warn'): return (big, A(ar, en), sub, sev, TROUTE.get(ar, ''))
    # ---- human resources ----
    if 'hr' in dg:
        x = dg['hr']; xx = X.get('hr') or {}; xp = x.get('expat') or {}; sa, tot = n(x['saudi']), n(x['staff']); dp = dg.get('depts') or []
        mixp = [(t('saudi'), sa, SAGE), (t('nonsaudi'), tot - sa, BLUE)]
        tl = []; ab = xx.get('absent') or []
        if ab: tl.append(T_(len(ab), 'منقطعون عن الحضور', 'Not showing up', names(ab, 3), 'bad'))
        if xx.get('iqama_60'): tl.append(T_(xx['iqama_60'], 'إقامات ورخص عمل تنتهي (60 يوما)', 'Iqamas / permits expiring (60 days)', '', 'bad'))
        if xx.get('passport_60'): tl.append(T_(xx['passport_60'], 'جوازات تنتهي (60 يوما)', 'Passports expiring (60 days)'))
        if xx.get('id_60'): tl.append(T_(xx['id_60'], 'هويات ورخص وشهادات صحية تنتهي', 'IDs, licences, health cards expiring'))
        if xx.get('contracts_60'): tl.append(T_(xx['contracts_60'], 'عقود عمل تنتهي (60 يوما)', 'Contracts ending (60 days)'))
        if x.get('probation_ending'): tl.append(T_(x['probation_ending'], 'فترات تجربة تنتهي (30 يوما)', 'Probation ending (30 days)'))
        if xx.get('late_return'): tl.append(T_(xx['late_return'], 'تأخروا عن العودة من السفر', 'Late returning from abroad', '', 'bad'))
        if xp.get('abroad'): tl.append(T_(xp['abroad'], 'خارج المملكة الآن', 'Abroad now'))
        if xp.get('transfers'): tl.append(T_(xp['transfers'], 'نقل كفالة جارٍ', 'Sponsorship transfers'))
        pk_ = xx.get('pending_by_kind') or {}
        if pk_: tl.append(T_(sum(pk_.values()), 'طلبات بانتظار الاعتماد', 'Requests awaiting approval', '، '.join('%s %d' % (REQ.get(k_, (k_, k_))[L], v) for k_, v in pk_.items()) if L == 0 else ', '.join('%s %d' % (REQ.get(k_, (k_, k_))[L], v) for k_, v in pk_.items())))
        if xx.get('penalties_open'): tl.append(T_(xx['penalties_open'], 'مخالفات لم يُبت فيها', 'Violations not decided'))
        if xx.get('courses_late'): tl.append(T_(xx['courses_late'], 'دورات إلزامية متأخرة', 'Required courses overdue'))
        if x.get('attrition_high'): tl.append(T_(x['attrition_high'], 'مؤشر ترك العمل مرتفع', 'High leaving indicator'))
        nts = []; ol = xx.get('on_leave') or []
        if ol: nts.append(A('في إجازة الآن: %s', 'On leave now: %s') % names(ol))
        if xx.get('back_7'): nts.append(A('يعودون من الإجازة خلال 7 أيام: %d', 'Back from leave within 7 days: %d') % xx['back_7'])
        py = xx.get('payroll')
        if py: nts.append(A('آخر مسير %s (%s): صافي %s · حصة المنشأة في التأمينات %s', 'Last payroll %s (%s): net %s · employer GOSI %s') % (py['month'], PAY.get(py['status'], ('', ''))[L], M(py['net']), M(py['gosi'])))
        if xx.get('turnover_12m') is not None: nts.append(A('دوران الموظفين آخر 12 شهرا: %s%%', 'Turnover in the last 12 months: %s%%') % xx['turnover_12m'])
        if c['present_days']: nts.append(A('الحضور المتأخر: %d%% من أيام الحضور', 'Late arrivals: %d%% of attendance') % round(100 * c['late'] / c['present_days']))
        if xx.get('candidates'): nts.append(A('مرشحون في التوظيف: %d لـ%d وظيفة شاغرة', 'Candidates: %d for %d open positions') % (xx['candidates'], x['openings']))
        if n(xp.get('renewals_12m')): nts.append(A('تجديد الإقامات ورخص العمل خلال 12 شهرا: %s', 'Iqama and permit renewals in 12 months: %s') % M(xp['renewals_12m']))
        D.append(dict(title=t('hr'), kpis=[kpi(t('staff'), num(tot)), kpi(t('nitw'), ('%s%%' % x['nit_pct']) if x.get('nit_pct') is not None else ('%d%%' % round(100 * sa / tot) if tot else '—')), kpi(t('present'), num(c['present_days']), c['present_days'], p['present_days'], True, S('present')),
                kpi(t('latea'), num(c['late']), c['late'], p['late'], False, S('late'), RED), kpi(t('leave'), num(c['on_leave'])), kpi(t('open'), num(x['openings']))],
            tiles=tl, main=(t('bydept'), _dept_bars(dp, L) if dp else nodata()),
            side=card(t('mix'), '<div class="dn">%s%s</div>' % (donut(mixp, '%d%%' % round(100 * sa / tot) if tot else '—', t('saudi'), 120), legend(mixp)) if tot else nodata()),
            row=[card(t('attend') + ' · ' + t('w8'), line_chart(wl, [(t('present'), S('present'), SAGE), (t('latea'), S('late'), RED)], w=760, h=130) if ser else nodata(), 'wide2')], notes=nts, extra=[]))
    # ---- finance ----
    if 'fin' in dg:
        f = dg['fin']; xx = X.get('fin') or {}; pr, pp = n(f['rev']) - n(f['exp']), n(f['rev_prev']) - n(f['exp_prev'])
        ex = dg.get('expenses') or []; exp_parts = [(x_['name'], x_['amount'], PAL[i % len(PAL)]) for i, x_ in enumerate(ex)]
        ag = dg.get('aging') or {}
        agp = [(t('not_due'), ag.get('current', 0), SAGE), (t('d30'), ag.get('d30', 0), BLUE), (t('d60'), ag.get('d60', 0), GOLD), (t('d90'), ag.get('d90', 0), '#E0A458'), (t('o90'), ag.get('over90', 0), RED)]
        agt = sum(n(v) for _, v, _ in agp)
        tl = []
        if n(c['overdue']): tl.append(T_(M(c['overdue']), 'فواتير عملاء متأخرة', 'Overdue customer invoices', A('%d فاتورة', '%d invoices') % c['overdue_n'], 'bad'))
        bo = xx.get('bills_overdue') or {}
        if bo.get('n'): tl.append(T_(M(bo['amount']), 'فواتير موردين متأخرة', 'Overdue supplier bills', A('%d فاتورة', '%d bills') % bo['n'], 'bad'))
        if n(f['payable_7']): tl.append(T_(M(f['payable_7']), 'للموردين خلال 7 أيام', 'Due to suppliers in 7 days'))
        if xx.get('cheques_7'): tl.append(T_(xx['cheques_7'], 'شيكات تستحق خلال 7 أيام', 'Cheques due in 7 days'))
        if xx.get('loans_15'): tl.append(T_(xx['loans_15'], 'أقساط قروض خلال 15 يوما', 'Loan instalments in 15 days'))
        if xx.get('bank_open'): tl.append(T_(xx['bank_open'], 'حركات بنكية لم تُطابق', 'Bank lines not matched'))
        if xx.get('drafts'): tl.append(T_(xx['drafts'], 'قيود بانتظار الاعتماد', 'Journal drafts pending'))
        if f.get('low_week'): tl.append(T_(A('أسبوع %s', 'week %s') % f['low_week'], 'السيولة تقل عن الرواتب', 'Cash below payroll', '', 'bad'))
        nts = []
        if ly: nts.append(vsly(c['sales'], ly['sales']) or '')
        if n(c['sales']): nts.append(A('التحصيل يعادل %d%% من المبيعات', 'Collections equal %d%% of sales') % round(100 * n(c['collected']) / n(c['sales'])))
        if f.get('top_expense'): nts.append(A('أكبر بند مصروف: %s (%s)', 'Largest expense: %s (%s)') % (e(f['top_expense']['name']), M(f['top_expense']['amount'])))
        vt = xx.get('vat') or {}
        if vt.get('due_by'): nts.append(A('ضريبة القيمة المضافة المتوقعة للربع %s، تُسدد قبل %s', 'Expected quarter VAT %s, due before %s') % (M(vt.get('expected')), vt['due_by']))
        if n(c['cash']) < 0: nts.append(t('neg'))
        ca = xx.get('cash_accounts') or []
        D.append(dict(title=t('fin'), kpis=[kpi(t('rev'), M(f['rev']), f['rev'], f['rev_prev'], True, S('rev')), kpi(t('exp'), M(f['exp']), f['exp'], f['exp_prev'], False, S('exp'), GOLD),
                kpi(t('profit'), M(pr, 'neg' if pr < 0 else ''), pr, pp, True), kpi(t('cash'), M(c['cash']), neg=n(c['cash']) < 0), kpi(t('recv'), M(f['receivable'])), kpi(t('pay7'), M(f['payable_7']))],
            tiles=tl, main=(t('rev') + ' / ' + t('exp') + ' / ' + t('profit') + ' · ' + t('w8'), (bar_chart(wl, [(t('rev'), S('rev'), BLUE), (t('exp'), S('exp'), GOLD)], line=(t('profit'), [a - b for a, b in zip(S('rev'), S('exp'))], NAVY), h=190) if ser else '')
                + '<div class="lg2">%s</div>' % ''.join('<span><i style="background:%s"></i>%s</span>' % (col, lab) for lab, col in [(t('rev'), BLUE), (t('exp'), GOLD), (t('profit'), NAVY)])),
            side=card(t('expmix'), '<div class="dn">%s%s</div>' % (donut(exp_parts, short(sum(n(x_['amount']) for x_ in ex)), t('exp'), 120), legend(exp_parts, True)) if ex else nodata()),
            row=[card(t('aging'), stackbar(agp) if agt else nodata()), card(A('أرصدة الصندوق والبنوك', 'Cash and bank balances'), hbars([(x_['name'], x_['balance']) for x_ in ca][:4], NAVY) if ca else nodata())],
            notes=[x_ for x_ in nts if x_], extra=[]))
    # ---- sales ----
    if 'sales' in dg:
        x = dg['sales']; xx = X.get('sales') or {}; avg = n(c['sales']) / c['sales_n'] if c['sales_n'] else 0; avgp = n(p['sales']) / p['sales_n'] if p['sales_n'] else 0
        st = dg.get('pipeline_stages') or []; order = ['new', 'contacted', 'qualified', 'proposal', 'negotiation']
        st = sorted(st, key=lambda r: order.index(r['stage']) if r['stage'] in order else 9)
        tl = []; q7 = xx.get('quotes_7') or {}
        if q7.get('n'): tl.append(T_(q7['n'], 'عروض أسعار تنتهي خلال 7 أيام', 'Quotes expiring in 7 days', M(q7['amount'])))
        if x.get('stopped'): tl.append(T_(x['stopped'], 'عملاء توقفوا عن الشراء', 'Customers who stopped buying', '', 'bad'))
        if xx.get('tickets'): tl.append(T_(xx['tickets'], 'تذاكر دعم مفتوحة', 'Open support tickets'))
        if xx.get('contracts_due'): tl.append(T_(xx['contracts_due'], 'عقود عملاء تنتهي', 'Customer contracts ending'))
        if n(c['overdue']): tl.append(T_(M(c['overdue']), 'متأخرات العملاء', 'Overdue from customers', '', 'bad'))
        nts = [y for y in [vsly(c['sales'], ly['sales']) if ly else None] if y]
        if n(xx.get('returns')): nts.append(A('مرتجعات المبيعات: %s', 'Sales returns: %s') % M(xx['returns']))
        if n(xx.get('pos')) and n(c['sales']): nts.append(A('نقطة البيع: %s (%d%% من المبيعات)', 'Point of sale: %s (%d%% of sales)') % (M(xx['pos']), round(100 * n(xx['pos']) / n(c['sales']))))
        if n(xx.get('quotes_open')): nts.append(A('عروض أسعار مفتوحة: %s', 'Open quotations: %s') % M(xx['quotes_open']))
        if x.get('leads_new'): nts.append(A('فرص جديدة: %d', 'New leads: %d') % x['leads_new'])
        D.append(dict(title=t('sales'), kpis=[kpi(t('sales_v'), M(c['sales']), c['sales'], p['sales'], True, S('sales')), kpi(t('invoices'), num(c['sales_n']), c['sales_n'], p['sales_n']),
                kpi(t('avg'), M(avg), avg, avgp), kpi(t('newc'), num(x['new_customers'])), kpi(t('quotes'), '%d / %d' % (x['quotes_won'], x['quotes'])), kpi(t('pipe'), M(x['pipeline']))],
            tiles=tl, main=(t('sales_v') + ' · ' + t('w8'), bar_chart(wl, [(t('sales_v'), S('sales'), BLUE)], h=190) if ser else ''),
            side=card(t('topc'), hbars([(r['name'], r['amount']) for r in dg.get('top_customers') or []]) if dg.get('top_customers') else nodata()),
            row=[card(t('topi'), hbars([(r['name'], r['amount']) for r in dg.get('top_items') or []], SAGE) if dg.get('top_items') else nodata()),
                 card(t('stages'), hbars([(STAGE.get(r['stage'], (r['stage'],) * 2)[L] + ' (%d)' % r['n'], r['amount']) for r in st], GOLD) if st else nodata())], notes=nts, extra=[]))
    # ---- purchasing ----
    if 'stock' in dg and ('purch' in mods or not mods) and sec_ok('purch'):
        x = dg['stock']; xx = X.get('purch') or {}; po = xx.get('po_open') or {}
        tl = []
        if x.get('late_po'): tl.append(T_(x['late_po'], 'أوامر شراء تأخر وصولها', 'Purchase orders late', '', 'bad'))
        if xx.get('requests'): tl.append(T_(xx['requests'], 'طلبات شراء بانتظار الاعتماد', 'Purchase requests pending'))
        for s_ in (xx.get('suppliers_late') or [])[:2]: tl.append(T_('%s%%' % s_['pct'], 'يتأخر في توريداته', 'late on deliveries', e(s_['name'])))
        bo = (X.get('fin') or {}).get('bills_overdue') or {}
        if bo.get('n'): tl.append(T_(bo['n'], 'فواتير موردين متأخرة السداد', 'Overdue supplier bills', M(bo['amount'])))
        nts = []; ch = chg(x['purchases'], x['purchases_prev'])
        if ch is not None: nts.append(A('المشتريات %s %d%% عن %s', 'Purchases %s %d%% on %s') % (A('ارتفعت', 'rose') if ch >= 0 else A('انخفضت', 'fell'), abs(ch), VS[kind][L]))
        if po.get('n'): nts.append(A('أوامر شراء مفتوحة: %d بقيمة %s', 'Open purchase orders: %d worth %s') % (po['n'], M(po.get('amount') or 0)))
        ts = xx.get('top_suppliers') or []
        if ts and n(x['purchases']): nts.append(A('أكبر مورد: %s (%d%% من المشتريات)', 'Largest supplier: %s (%d%% of purchases)') % (e(ts[0]['name']), round(100 * n(ts[0]['amount']) / n(x['purchases']))))
        if not x.get('late_po') and po.get('n'): nts.append(A('لا توجد أوامر شراء متأخرة', 'No purchase orders are late'))
        D.append(dict(title=A('المشتريات', 'Purchasing'), kpis=[kpi(t('purch'), M(x['purchases']), x['purchases'], x['purchases_prev'], False, S('purchases'), GOLD), kpi(A('أوامر شراء مفتوحة', 'Open purchase orders'), '%d' % (po.get('n') or 0)),
                kpi(A('قيمتها', 'Their value'), M(po.get('amount') or 0)), kpi(t('latepo'), num(x['late_po']), neg=x['late_po'] > 0)],
            tiles=tl, main=(t('purch') + ' · ' + t('w8'), bar_chart(wl, [(t('purch'), S('purchases'), GOLD)], h=190) if ser else ''),
            side=card(A('أكبر الموردين في الفترة', 'Top suppliers in the period'), hbars([(r['name'], r['amount']) for r in xx.get('top_suppliers') or []], GOLD) if xx.get('top_suppliers') else nodata()),
            row=[], notes=nts, extra=[]))
    # ---- inventory ----
    if 'stock' in dg and ('stock' in mods or not mods) and sec_ok('stock'):
        x = dg['stock']; xx = X.get('stock') or {}; sv, sl = n(x['stock_value']), n(x['slow_value'])
        tl = []
        if x.get('running_out_n'): tl.append(T_(x['running_out_n'], 'أصناف تنفد خلال أسبوعين', 'Items running out (2 weeks)', names([r['name'] for r in x.get('running_out') or []], 3), 'bad'))
        if xx.get('expiring'): tl.append(T_(xx['expiring'], 'دفعات قد تنتهي صلاحيتها', 'Batches at expiry risk', '', 'bad'))
        if xx.get('counts_open'): tl.append(T_(xx['counts_open'], 'جرد مفتوح لم يُرحّل', 'Stock counts not posted'))
        if sl: tl.append(T_(M(sl), 'مخزون راكد', 'Slow-moving stock'))
        bw = xx.get('by_wh') or []
        nts = []
        if sv: nts.append(A('قيمة المخزون: %s، منها راكد %d%%', 'Stock value: %s, of which %d%% slow-moving') % (M(sv), round(100 * sl / sv)))
        if bw: nts.append(A('أكبر مستودع: %s (%s)', 'Largest warehouse: %s (%s)') % (e(bw[0]['name']), M(bw[0]['value'])))
        if x.get('running_out_n'): nts.append(A('أقرب صنف للنفاد: %s بعد %s يوما', 'Next to run out: %s in %s days') % (e(x['running_out'][0]['name']), x['running_out'][0]['days']))
        if xx.get('expiring'): nts.append(A('دفعات تحتاج تصريفا قبل انتهاء صلاحيتها: %d', 'Batches to clear before expiry: %d') % xx['expiring'])
        if not x.get('running_out_n') and sv: nts.append(A('لا يوجد صنف متوقع نفاده خلال أسبوعين', 'No item is expected to run out within two weeks'))
        D.append(dict(title=A('المخزون', 'Inventory'), kpis=[kpi(t('stockv'), M(sv)), kpi(t('slow'), M(sl), neg=sl > 0), kpi(A('تنفد خلال أسبوعين', 'Running out in 2 weeks'), num(x['running_out_n']), neg=x['running_out_n'] > 0),
                kpi(A('دفعات قد تنتهي صلاحيتها', 'Batches at expiry risk'), num(xx.get('expiring') or 0))],
            tiles=tl, main=(t('runout'), hbars([(r['name'], r['days']) for r in x.get('running_out') or []], RED, False, 30) if x.get('running_out') else nodata()),
            side=card(t('stockv'), '<div class="dn">%s%s</div>' % (donut([(t('active'), sv - sl, SAGE), (t('slow'), sl, RED)], short(sv), t('stockv'), 120), legend([(t('active'), sv - sl, SAGE), (t('slow'), sl, RED)], True)) if sv else nodata()),
            row=[card(A('قيمة المخزون حسب المستودع', 'Stock value by warehouse'), hbars([(r['name'], r['value']) for r in bw], NAVY))] if bw else [], notes=nts, extra=[]))
    # ---- projects ----
    if 'proj' in dg:
        x = dg['proj']; xx = X.get('proj') or {}; pj = dg.get('projects') or []
        tl = []
        for r in (xx.get('late') or [])[:3]: tl.append(T_(A('%s يوما', '%s days') % r['days'], 'تأخر متوقع', 'Likely late', e(r['name']), 'bad'))
        for r in (xx.get('over') or [])[:3]: tl.append(T_('%s%%' % r['pct'], 'تجاوز متوقع للميزانية', 'Likely over budget', e(r['name']), 'bad'))
        if xx.get('timesheets'): tl.append(T_(xx['timesheets'], 'ساعات بانتظار الاعتماد', 'Timesheets pending'))
        if xx.get('milestones_7'): tl.append(T_(xx['milestones_7'], 'مراحل تنتهي هذا الأسبوع', 'Milestones due this week'))
        if xx.get('overload'): tl.append(T_(xx['overload'], 'موظفون فوق طاقتهم', 'People overloaded'))
        nts = []; ch = chg(x['hours'], x['hours_prev'])
        if ch is not None: nts.append(A('ساعات العمل المسجلة %s %d%% عن %s', 'Hours logged %s %d%% on %s') % (A('ارتفعت', 'rose') if ch >= 0 else A('انخفضت', 'fell'), abs(ch), VS[kind][L]))
        acts = [n(r.get('actual')) for r in pj if r.get('actual') is not None]
        if acts: nts.append(A('متوسط إنجاز المشاريع النشطة: %d%%', 'Average progress of active projects: %d%%') % round(sum(acts) / len(acts)))
        if x['active'] and not x['late'] and not x['over']: nts.append(A('كل المشاريع النشطة في موعدها وضمن ميزانيتها', 'All active projects are on time and within budget'))
        elif x['late'] or x['over']: nts.append(A('مشاريع تحتاج متابعة: %d متأخرة و%d فوق الميزانية', 'Projects to follow up: %d late and %d over budget') % (x['late'], x['over']))
        D.append(dict(title=t('proj'), kpis=[kpi(t('active'), num(x['active'])), kpi(t('hours'), num(x['hours']), x['hours'], x['hours_prev'], True, S('hours')),
                kpi(A('متوقع تأخرها', 'Likely late'), num(x['late']), neg=x['late'] > 0), kpi(A('تجاوز الميزانية', 'Over budget'), num(x['over']), neg=x['over'] > 0)],
            tiles=tl, main=(t('projects'), ''.join('<div class="pj"><span class="l">%s</span><span class="t"><i class="pl" style="width:%s%%"></i><i class="ac" style="width:%s%%"></i></span><b>%s%%</b></div>' % (
                e(r['name']), n(r.get('planned')), n(r.get('actual')), num(r.get('actual'))) for r in pj) + '<div class="lg2"><span><i style="background:%s"></i>%s</span><span><i style="background:%s"></i>%s</span></div>' % (BLUE, t('actual'), LINE, t('planned')) if pj else nodata()),
            side=card(t('hours') + ' · ' + t('w8'), bar_chart(wl, [(t('hours'), S('hours'), SAGE)], h=200) if ser else nodata()), row=[], notes=nts, extra=[]))
    # 0385: the department's tasks and work logs, one line among the notes of its page (counts, never names; only when the department uses them)
    for k_, ti_ in (('hr', t('hr')), ('fin', t('fin')), ('sales', t('sales')), ('purch', A('المشتريات', 'Purchasing')), ('stock', A('المخزون', 'Inventory')), ('proj', t('proj'))):
        wl_ = [i for i in ((dg.get('df') or {}).get(k_) or {}).get('k') or [] if i.get('url') == '#/deptwork']
        for d_ in D:
            if wl_ and d_['title'] == ti_: d_['notes'] = [' · '.join('%s: %s' % (i[('ar', 'en')[L]], num(i['v'])) for i in wl_)] + list(d_.get('notes') or [])
    # ---- the other departments (0345): one page each, its figures against the previous period and what waits in it now ----
    for dk, dar, den, droute in OTHER_DEPTS + [(k_, v_.get('ar') or '', v_.get('en') or v_.get('ar') or '', '#/dash/departments') for k_, v_ in sorted((dg.get('df') or {}).items(), key=lambda z: str(z[1].get('ar'))) if k_.startswith('d:')]:
        fg = (dg.get('df') or {}).get(dk)
        if not fg or not sec_ok(dk): continue
        grey = lambda i: (lambda ch: '' if ch is None else '<span style="color:%s">%s %d%%</span>' % (GREY, '▲' if ch > 0 else '▼' if ch < 0 else '■', abs(ch)))(chg(i['v'], i['p']))   # neither good nor bad
        dt_ = A(dar, den); DROUTE[dt_] = droute; lb = ('ar', 'en')[L]; val = lambda v, m: M(v) if m else num(v)
        rows_ = [dict(_u=(app_url + i['url']) if app_url else '', z=(e(i[lb]), val(i['v'], i.get('m')), val(i['p'], i.get('m')) if i.get('p') is not None else '—', (chip(i['v'], i['p'], i['g']) if i.get('g') is not None else grey(i)) or '—' if i.get('p') is not None else '—')) for i in fg.get('k') or []]
        D.append(dict(title=dt_, one=True, after=camps_card(fg['camps'], L, app_url) if fg.get('camps') else '', cmp=not fg.get('camps') and any(i.get('p') is not None for i in fg.get('k') or []), kpis=[kpi(i[lb], val(i['v'], i.get('m')), i['v'], i['p'], i['g']) if i.get('p') is not None and i.get('g') is not None else kpi(i[lb], val(i['v'], i.get('m'))) for i in fg.get('k') or []],
            tiles=[(int(i['n']), i[lb], (A('أقدمها منذ %d يوما', 'oldest %d days') % i['old']) if i.get('old') else '', 'bad' if i['lv'] == 2 else 'warn', i['url']) for i in fg.get('t') or []],
            main=(A('أرقام الفترة', 'Figures of the period'), dtable([(A('المؤشر', 'Figure'), lambda x_: x_['z'][0], ''), (A('الفترة', 'Period'), lambda x_: x_['z'][1], 'r'), (A('الفترة السابقة', 'Previous period'), lambda x_: x_['z'][2], 'r'), (A('التغير', 'Change'), lambda x_: x_['z'][3], 'r')], rows_)), side='', row=[], notes=[], extra=[]))
    # ---- the detail tables behind each department (from owner_report_d) ----
    DD = dg.get('d') or {}
    def dd(r_, k_): return (DD.get(r_) or {}).get(k_) or []
    dte = lambda v: e(v) if v else '—'
    chgc = lambda cu, pv: (lambda ch: '' if ch is None else '<span style="color:%s">%s%d%%</span>' % (GREEN if ch >= 0 else RED, '▲' if ch >= 0 else '▼', abs(ch)))(chg(cu, pv))
    hs = lambda k_: ((DD.get('hr') or {}).get('sum') or {}).get(k_) or []
    DET = {}
    DET[t('hr')] = [x_ for x_ in [
        # 0344: totals, never staff names
        hs('leave') and card(A('في إجازة الآن أو خلال أسبوعين', 'On leave now or within two weeks'), dtable([(A('النوع', 'Type'), lambda r: e(r['type'] if L == 0 else r['type_en']), ''), (A('الآن', 'Now'), lambda r: num(r['now']), 'r'), (A('خلال أسبوعين', 'Within two weeks'), lambda r: num(r['soon']), 'r')], hs('leave'))),
        hs('docs') and card(A('مستندات تنتهي خلال 60 يوما', 'Documents expiring within 60 days'), dtable([(A('المستند', 'Document'), lambda r: DOC.get(r['type'], (r['type'],) * 2)[L], ''), (A('منتهي', 'Expired'), lambda r: '<b style="color:%s">%s</b>' % (RED if n(r['expired']) else GREY, num(r['expired'])), 'r'), (A('أقل من 15 يوما', 'Under 15 days'), lambda r: num(r['d15']), 'r'), (A('15 إلى 60 يوما', '15 to 60 days'), lambda r: num(r['d60']), 'r')], hs('docs'))),
        hs('moves') and card(A('انضموا وغادروا في الفترة', 'Joined and left in the period'), dtable([(A('القسم', 'Department'), lambda r: e(r.get('dept') or A('بدون قسم', 'No department')), ''), (A('انضم', 'Joined'), lambda r: num(r['joined']), 'r'), (A('غادر', 'Left'), lambda r: num(r['left']), 'r')], hs('moves'))),
        hs('pending') and card(A('طلبات بانتظار الاعتماد', 'Requests awaiting approval'), dtable([(A('الطلب', 'Request'), lambda r: REQ.get(r['kind'], (r['kind'],) * 2)[L], ''), (A('العدد', 'Count'), lambda r: num(r['n']), 'r'), (A('الأقدم منذ', 'Oldest'), lambda r: A('%d يوما', '%d days') % r['oldest'], 'r')], hs('pending')))] if x_]
    DET[t('fin')] = [x_ for x_ in [
        dd('fin', 'overdue') and card(A('فواتير العملاء المتأخرة', 'Overdue customer invoices'), dtable([(A('العميل', 'Customer'), lambda r: e(r['party']), ''), (A('الفاتورة', 'Invoice'), lambda r: e(r['no']), ''), (A('متأخرة', 'Late'), lambda r: A('%d يوما', '%d days') % r['days'], 'r'), (A('المتبقي', 'Due'), lambda r: M(r['rem']), 'r')], dd('fin', 'overdue'))),
        dd('fin', 'bills_due') and card(A('فواتير الموردين خلال 14 يوما', 'Supplier bills due within 14 days'), dtable([(A('المورد', 'Supplier'), lambda r: e(r['party']), ''), (A('الفاتورة', 'Bill'), lambda r: e(r['no']), ''), (A('الاستحقاق', 'Due'), lambda r: dte(r['due']), ''), (A('المتبقي', 'Amount'), lambda r: M(r['rem']), 'r')], dd('fin', 'bills_due'))),
        dd('fin', 'expenses') and card(A('أكبر المصروفات مقارنة بالفترة السابقة', 'Largest expenses vs the previous period'), dtable([(A('الحساب', 'Account'), lambda r: e(r['name']), ''), (A('هذه الفترة', 'This period'), lambda r: M(r['cur']), 'r'), (A('السابقة', 'Previous'), lambda r: M(r.get('prev') or 0), 'r'), (A('التغير', 'Change'), lambda r: chgc(r['cur'], r.get('prev')), 'r')], dd('fin', 'expenses')))] if x_]
    DET[t('sales')] = [x_ for x_ in [
        dd('sales', 'customers') and card(A('أكبر العملاء مقارنة بالفترة السابقة', 'Top customers vs the previous period'), dtable([(A('العميل', 'Customer'), lambda r: e(r['name']), ''), (A('الفواتير', 'Invoices'), lambda r: num(r['n']), 'r'), (A('هذه الفترة', 'This period'), lambda r: M(r['cur']), 'r'), (A('السابقة', 'Previous'), lambda r: M(r['prev']), 'r'), (A('التغير', 'Change'), lambda r: chgc(r['cur'], r['prev']), 'r')], dd('sales', 'customers'))),
        dd('sales', 'items') and card(A('الأصناف الأعلى مبيعا', 'Best-selling items'), dtable([(A('الصنف', 'Item'), lambda r: e(r['name']), ''), (A('الكمية', 'Qty'), lambda r: num(r['qty']), 'r'), (A('القيمة', 'Value'), lambda r: M(r['amount']), 'r')], dd('sales', 'items'))),
        dd('sales', 'reps') and card(A('مبيعات المندوبين (قبل الضريبة)', 'Sales by rep (before VAT)'), dtable([(A('المندوب', 'Rep'), lambda r: e(r['name']), ''), (A('الفواتير', 'Invoices'), lambda r: num(r['n']), 'r'), (A('المبيعات', 'Sales'), lambda r: M(r['amount']), 'r')], dd('sales', 'reps'))),
        dd('sales', 'quotes') and card(A('عروض أسعار تنتهي خلال 14 يوما', 'Quotes expiring within 14 days'), dtable([(A('العميل', 'Customer'), lambda r: e(r['party']), ''), (A('العرض', 'Quote'), lambda r: e(r['no']), ''), (A('صالح حتى', 'Valid until'), lambda r: dte(r['until']), ''), (A('القيمة', 'Value'), lambda r: M(r['total']), 'r')], dd('sales', 'quotes')))] if x_]
    DET[A('المشتريات', 'Purchasing')] = [x_ for x_ in [
        dd('purch', 'po') and card(A('أوامر الشراء المفتوحة', 'Open purchase orders'), dtable([(A('الأمر', 'Order'), lambda r: e(r['no']), ''), (A('المورد', 'Supplier'), lambda r: e(r['party']), ''), (A('الوصول المتوقع', 'Expected'), lambda r: ('<b style="color:%s">%s</b>' % (RED, dte(r['expected'])) if r.get('late') else dte(r['expected'])), ''), (A('القيمة', 'Value'), lambda r: M(r['total']), 'r')], dd('purch', 'po'))),
        dd('purch', 'suppliers') and card(A('أكبر الموردين مقارنة بالفترة السابقة', 'Top suppliers vs the previous period'), dtable([(A('المورد', 'Supplier'), lambda r: e(r['name']), ''), (A('هذه الفترة', 'This period'), lambda r: M(r['cur']), 'r'), (A('السابقة', 'Previous'), lambda r: M(r['prev']), 'r'), (A('التغير', 'Change'), lambda r: chgc(r['cur'], r['prev']), 'r')], dd('purch', 'suppliers')))] if x_]
    DET[A('المخزون', 'Inventory')] = [x_ for x_ in [
        dd('stock', 'running') and card(A('أصناف تنفد خلال 30 يوما', 'Items running out within 30 days'), dtable([(A('الصنف', 'Item'), lambda r: e(r['name']), ''), (A('الرصيد', 'On hand'), lambda r: num(r['qty']), 'r'), (A('يوميا', 'Per day'), lambda r: num(r['per_day']), 'r'), (A('باقي', 'Days left'), lambda r: '<b style="color:%s">%s</b>' % (RED if r['days'] <= 14 else GOLD, r['days']), 'r')], dd('stock', 'running'))),
        dd('stock', 'slow') and card(A('أصناف راكدة', 'Slow-moving items'), dtable([(A('الصنف', 'Item'), lambda r: e(r['name']), ''), (A('الرصيد', 'On hand'), lambda r: num(r['qty']), 'r'), (A('القيمة', 'Value'), lambda r: M(r['value']), 'r'), (A('آخر بيع', 'Last sale'), lambda r: dte(r.get('last')), '')], dd('stock', 'slow'))),
        dd('stock', 'expiring') and card(A('دفعات قد تنتهي قبل بيعها', 'Batches that may expire unsold'), dtable([(A('الصنف', 'Item'), lambda r: e(r['name']), ''), (A('الدفعة', 'Batch'), lambda r: dte(r.get('batch')), ''), (A('الانتهاء', 'Expiry'), lambda r: dte(r['expiry']), ''), (A('لن يُباع', 'Unsold'), lambda r: num(r['unsold']), 'r')], dd('stock', 'expiring')))] if x_]
    DET[t('proj')] = [x_ for x_ in [
        dd('proj', 'list') and card(A('المشاريع النشطة', 'Active projects'), dtable([(A('المشروع', 'Project'), lambda r: e(r['name']), ''), (A('الإنجاز', 'Progress'), lambda r: '%s%%' % num(r.get('actual')) if r.get('actual') is not None else '—', 'r'), (A('الموعد', 'Due'), lambda r: dte(r.get('due')), ''), (A('الانتهاء المتوقع', 'Expected finish'), lambda r: ('<b style="color:%s">%s</b>' % (RED, dte(r.get('finish'))) if r.get('late') else dte(r.get('finish'))), ''),
            (A('الميزانية', 'Budget'), lambda r: M(r['budget']) if r.get('budget') is not None else '—', 'r'), (A('التكلفة المتوقعة', 'Expected cost'), lambda r: M(r['eac']) if r.get('eac') is not None else '—', 'r')], dd('proj', 'list')), 'wide2')] if x_]
    def tiles_html(tl):
        if not tl: return '<div class="okbar">✓ %s</div>' % A('لا يوجد ما يحتاج انتباهك في هذا القسم', 'Nothing needs your attention in this department')
        return '<div class="tiles%s"><div class="tl-h">%s</div>%s</div>' % (' many' if len(tl) > 6 else '', t('att'), ''.join('<div class="tile %s"><b>%s</b><span>%s</span>%s</div>' % (
            sev, big if isinstance(big, str) else num(big), e(lab), '<small>%s</small>' % sub if sub else '') if not (app_url and u) else
            '<a class="tile %s" href="%s%s"><b>%s</b><span>%s ↗</span>%s</a>' % (sev, e(app_url), u, big if isinstance(big, str) else num(big), e(lab), '<small>%s</small>' % sub if sub else '') for big, lab, sub, sev, u in tl))
    def notes_card(nts): return card(t('notes'), '<ul class="nl">%s</ul>' % ''.join('<li>%s</li>' % x_ for x_ in nts), 'notes') if nts else ''
    def notes_bar(nts): return '<div class="nbar"><b>%s</b><ul>%s</ul></div>' % (t('notes'), ''.join('<li>%s</li>' % x_ for x_ in nts) if nts else '<li>%s</li>' % A('لا توجد ملاحظات لهذه الفترة', 'No notes for this period'))
    TILE_MAX, NOTE_MAX = 12, 8
    under = [A('المشتريات', 'Purchasing'), A('المخزون', 'Inventory')]; ft = next((x for x in D if x['title'] == t('fin')), None)
    if ft: kids = [x for x in D if x['title'] in under]; D = [x for x in D if x['title'] not in under]; i_ = D.index(ft) + 1; D[i_:i_] = kids
    hsub = [A('التوظيف', 'Recruitment'), A('التدريب', 'Training')]; hh = next((x for x in D if x['title'] == t('hr')), None)
    if hh: kids = [x for x in D if x['title'] in hsub]; D = [x for x in D if x['title'] not in hsub]; i_ = D.index(hh) + 1; D[i_:i_] = kids
    # ---- pages: cover, executive dashboard, then each department (dashboard + follow-up), then the forecasts ----
    show_ex = secs is None or 'exec' in secs; pg = 3 if show_ex else 2
    pages = ['']   # the cover, made last when the contents are known
    k = []
    if 'sales' in dg or n(c['sales']): k.append(kpi(t('sales_v'), M(c['sales']), c['sales'], p['sales'], True, S('sales')))
    k.append(kpi(t('collected'), M(c['collected']), c['collected'], p['collected'], True, S('collected'), SAGE))
    if 'fin' in dg:
        f = dg['fin']; pr, pp = n(f['rev']) - n(f['exp']), n(f['rev_prev']) - n(f['exp_prev'])
        k.append(kpi(t('profit'), M(pr, 'neg' if pr < 0 else ''), pr, pp, True, [a - b for a, b in zip(S('rev'), S('exp'))], GOLD))
        k.append(kpi(t('cash'), M(c['cash']), neg=n(c['cash']) < 0))
    k.append(kpi(t('overdue'), M(c['overdue'])))
    if 'hr' in dg: k.append(kpi(t('staff'), num(dg['hr']['staff'])))
    trend = line_chart(wl, [(t('sales_v'), S('sales'), BLUE), (t('collected'), S('collected'), SAGE), (t('paid'), S('paid_out'), GOLD)]) if ser else nodata()
    # the executive notes: one line per department, the most telling figure of each
    en_ = []
    if 'fin' in dg:
        f = dg['fin']; xf = X.get('fin') or {}
        en_.append(A('المالية: صافي الربح %s، ومستحق على العملاء %s', 'Finance: net profit %s, owed by customers %s') % (M(n(f['rev']) - n(f['exp'])), M(f['receivable'])))
    if 'hr' in dg:
        h_ = dg['hr']; en_.append(A('الموارد البشرية: %d موظف، والتأخر %d%% من أيام الحضور', 'HR: %d staff, lateness %d%% of attendance') % (h_['staff'], round(100 * c['late'] / c['present_days']) if c['present_days'] else 0))
    if 'sales' in dg:
        en_.append(A('المبيعات: %d فاتورة بمتوسط %s', 'Sales: %d invoices, average %s') % (c['sales_n'], M(n(c['sales']) / c['sales_n'] if c['sales_n'] else 0)))
    if 'stock' in dg:
        st_ = dg['stock']; en_.append(A('المشتريات %s · المخزون %s منه راكد %s', 'Purchases %s · stock %s, slow-moving %s') % (M(st_['purchases']), M(st_['stock_value']), M(st_['slow_value'])))
    if 'proj' in dg:
        pj_ = dg['proj']; en_.append(A('المشاريع: %d نشطة، %d متوقع تأخرها', 'Projects: %d active, %d likely late') % (pj_['active'], pj_['late']))
    if show_ex: pages.append('<section class="pg">%s<div class="kpis k%d">%s</div><div class="g2"><div class="card wide"><h3>%s · %s</h3>%s<div class="lg2">%s</div></div>%s</div><div class="g2b">%s</div>%s</section>' % (
        head(t('exec'), 2, DROUTE[t('exec')]), min(len(k), 6), ''.join(klink(x_, '#/home') for x_ in k[:6]), t('sales_v') + ' / ' + t('collected') + ' / ' + t('paid'), t('w8'), trend,
        ''.join('<span><i style="background:%s"></i>%s</span>' % (col, lab) for lab, col in [(t('sales_v'), BLUE), (t('collected'), SAGE), (t('paid'), GOLD)]),
        card(t('sum'), ''.join('<p>• %s</p>' % x_ for x_ in insights) or '<p>—</p>', 'sum'), card(t('att'), '<div class="c2">%s</div>' % (_att_list(dg, L, 8) or '<p class="mut">%s</p>' % t('nothing')), 'attn wide2'), notes_bar(en_)))
    tocl = ['<a href="#p2"><span>02</span>%s</a>' % t('exec')] if show_ex else []
    # 0347: targets and costs, follow-up, SWOT
    own_n = {k: (v.get('ar') or '', v.get('en') or v.get('ar') or '') for k, v in (dg.get('df') or {}).items() if k.startswith('d:')}; seen_ = set()
    for t_, b_ in value_pages(dg.get('rv'), L, app_url, own_n):
        pages.append('<section class="pg">%s%s</section>' % (head(t_, pg, '#/swot' if t_ == RV_T[2][L] else '#/report'), b_))
        if t_ not in seen_: seen_.add(t_); tocl.append('<a href="#p%d"><span>%02d</span>%s</a>' % (pg, pg, t_))
        pg += 1
    for d_ in D:
        tl, nts = d_['tiles'], d_['notes']
        row = d_['row']
        if d_.get('one'):
            rt_ = DROUTE.get(d_['title'], '')
            pages.append('<section class="pg">%s<div class="kpis k%d">%s</div>%s%s</section>' % (head(d_['title'], pg, rt_), min(6, max(3, len(d_['kpis']))), ''.join(klink(x_, rt_) for x_ in d_['kpis']), '<div class="card"><h3>%s</h3>%s</div>' % d_['main'] if d_.get('cmp') else '', (d_.get('after') or '') + tiles_html(tl)))   # figures with nothing to compare are in the cards already
            tocl.append('<a href="#p%d"%s><span>%02d</span>%s</a>' % (pg, SUB_ST if (ft and d_['title'] in under) or (hh and d_['title'] in hsub) else '', pg, d_['title'])); pg += 1; continue
        pages.append('<section class="pg">%s<div class="kpis k%d">%s</div><div class="g2">%s%s</div>%s</section>' % (
            head(d_['title'], pg, DROUTE.get(d_['title'], '')), min(len(d_['kpis']), 6), ''.join(klink(x_, DROUTE.get(d_['title'], '')) for x_ in d_['kpis']),
            '<div class="card wide"><h3>%s</h3>%s</div>' % (hlink(d_['main'][0], DROUTE.get(d_['title'], '')), d_['main'][1]), d_['side'], '<div class="g2b">%s</div>' % ''.join(row) if row else ''))
        tocl.append('<a href="#p%d"%s><span>%02d</span>%s</a>' % (pg, SUB_ST if (ft and d_['title'] in under) or (hh and d_['title'] in hsub) else '', pg, d_['title'])); pg += 1
        det = DET.get(d_['title']) or []
        # the department's second page: the detail tables, then «needs your attention», then the notes — always last
        pages.append('<section class="pg">%s%s%s%s</section>' % (head(d_['title'] + ' · ' + A('التفاصيل ويحتاج انتباهك', 'Details and attention'), pg, DROUTE.get(d_['title'], '')),
            '<div class="dg">%s</div>' % ''.join(det) if det else '', tiles_html(tl), notes_bar(nts))); pg += 1
    ab_ = dg.get('absence') or []
    for i in range(0, len(ab_), 18):
        pages.append('<section class="pg">%s%s</section>' % (head(ABS_T[L], pg, '#/absence'), absence_body(ab_[i:i + 18], L, app_url)))
        if i == 0: tocl.append('<a href="#p%d"><span>%02d</span>%s</a>' % (pg, pg, ABS_T[L]))
        pg += 1
    if 'alerts' in dg:
        pages.append('<section class="pg last">%s<div class="g2c">%s%s</div><p class="disc">%s</p></section>' % (
            head(t('forecast'), pg, DROUTE[t('forecast')]), card(t('forecast'), ''.join('<p>🔮 %s</p>' % e(a[('ar', 'en')[L]]) for a in dg.get('alerts') or []) or '<p class="mut">%s</p>' % t('nothing'), 'fc'),
            card(t('sum'), ''.join('<p>• %s</p>' % x_ for x_ in insights) or '<p>—</p>', 'notes'), t('disc')))
        tocl.append('<a href="#p%d"><span>%02d</span>%s</a>' % (pg, pg, t('forecast')))
    elif len(pages) > 1:   # no forecasts page: the disclaimer closes the last page
        pages[-1] = pages[-1].replace('<section class="pg">', '<section class="pg last">', 1)[:-len('</section>')] + '<p class="disc">%s</p></section>' % t('disc')
    pages[0] = cover_html(ttl, name, '%s %s' % (('الفترة', 'Period')[L], when), L, logo, co, tocl, '%s#/report?k=%s&f=%s&t=%s' % (app_url, kind, c['from'], c['to']) if app_url else '')
    return _doc(''.join(pages), L, sar_font)


def _att_list(dg, L, k, alerts=True):
    c = dg['cur']; items = []
    if n(c['overdue']): items.append(('فواتير متأخرة على العملاء: %d بمبلغ %s' % (c['overdue_n'], M(c['overdue'])), 'Overdue customer invoices: %d, %s' % (c['overdue_n'], M(c['overdue']))))
    if c['pending']: items.append(('طلبات بانتظار اعتمادك: %d' % c['pending'], 'Requests waiting for your approval: %d' % c['pending']))
    if c['contracts_due']: items.append(('عقود تنتهي قريبا أو انتهت ولم تجدد: %d' % c['contracts_due'], 'Contracts ending soon or not renewed: %d' % c['contracts_due']))
    if c['expiring']: items.append(('مستندات موظفين تنتهي خلال 30 يوما: %d' % c['expiring'], 'Employee documents expiring within 30 days: %d' % c['expiring']))
    if 'stock' in dg and dg['stock'].get('late_po'): items.append(('أوامر شراء تأخر وصولها: %d' % dg['stock']['late_po'], 'Purchase orders arriving late: %d' % dg['stock']['late_po']))
    if 'hr' in dg and dg['hr'].get('probation_ending'): items.append(('فترات تجربة تنتهي خلال 30 يوما: %d' % dg['hr']['probation_ending'], 'Probation periods ending within 30 days: %d' % dg['hr']['probation_ending']))
    if alerts: items += [('🔮 ' + e(a['ar']), '🔮 ' + e(a['en'])) for a in dg.get('alerts') or []]
    return ''.join('<p><span class="dot"></span>%s</p>' % x[L] for x in items[:k])


def _dept_bars(dp, L):
    mx = max(n(d['n']) for d in dp) or 1
    return '<div class="hb">%s</div><div class="lg2"><span><i style="background:%s"></i>%s</span><span><i style="background:%s"></i>%s</span></div>' % (''.join(
        '<div class="r"><span class="l">%s</span><span class="t"><i style="width:%.1f%%;background:%s"></i><i style="width:%.1f%%;background:%s"></i></span><b>%s</b></div>' % (
            e(d['name'] if L == 0 or d['name'] != 'بدون قسم' else 'No department'), n(d['saudi']) / mx * 100, SAGE, (n(d['n']) - n(d['saudi'])) / mx * 100, BLUE, num(d['n'])) for d in dp),
        SAGE, T['saudi'][L], BLUE, T['nonsaudi'][L])


def _doc(body, L, sar_font):
    rtl = L == 0
    css = """@font-face{font-family:WaadSAR;src:url(%(sar)s);unicode-range:U+20C1}
@page{size:A4 landscape;margin:0}
*{box-sizing:border-box}html,body{margin:0;padding:0}
body{font-family:WaadSAR,%(body)s;color:#1F2937;font-size:10.5pt;background:#fff;-webkit-print-color-adjust:exact;print-color-adjust:exact}
h1,h2,h3,.hd b,.kv,.brand{font-family:WaadSAR,%(head)s}
.pg{width:297mm;height:210mm;padding:9mm 12mm 10mm;page-break-after:always;position:relative;overflow:hidden;display:flex;flex-direction:column;gap:4mm}.pg.last{page-break-after:auto}
.hd{display:flex;align-items:center;gap:12px;background:#142039;color:#fff;border-radius:14px;padding:9px 16px;border-bottom:3px solid #C9B27B}
.hl{display:flex;align-items:center;gap:10px}.hl img{width:32px;height:32px;border-radius:8px}.hl b{display:block;font-size:12.5pt}.hl span{font-size:8.5pt;color:#cbd2dc}
.col{display:flex;align-items:center;justify-content:center;background:#fff;border-radius:9px;height:38px;min-width:38px;padding:3px}.hl .col img{width:auto;height:auto;max-width:110px;max-height:32px;border-radius:0}.hl .col b{color:#142039;font-size:14pt}.wd{display:flex;align-items:center;gap:6px;border-inline-start:1px solid rgba(255,255,255,.25);padding-inline-start:12px}.wd img{height:30px;width:auto}.wd span{font-weight:700;font-size:9.5pt;white-space:nowrap}
.cv .cvl{display:inline-flex;align-self:flex-start;background:#fff;border-radius:5mm;padding:4mm;margin-bottom:6mm}.cv .cvl img{width:auto;height:auto;max-width:60mm;max-height:17mm;margin:0;border-radius:0}
.st{display:flex;gap:12px;align-items:center;border-radius:12px;padding:8px 14px;font-size:10.5pt}.st b{white-space:nowrap}
.hs{margin-inline-start:auto;color:#C9B27B;font-weight:700;font-size:14pt}.hp{background:#C9B27B;color:#142039;border-radius:8px;padding:2px 9px;font-weight:700;font-size:10pt}
.kpis{display:grid;gap:4mm}.k6{grid-template-columns:repeat(6,minmax(0,1fr))}.k5{grid-template-columns:repeat(5,minmax(0,1fr))}.k4{grid-template-columns:repeat(4,minmax(0,1fr))}.k3{grid-template-columns:repeat(3,minmax(0,1fr))}.k2{grid-template-columns:repeat(2,minmax(0,1fr))}.k1{grid-template-columns:1fr}
.kpi{border:1px solid #E6E8EC;border-radius:12px;padding:6px 11px;background:#fff;border-top:3px solid #217FE1}
.kl{color:#6B7280;font-size:8.8pt}.kv{font-size:13pt;font-weight:700;color:#142039;margin:1px 0;white-space:nowrap}.kv.neg,.kv .neg{color:#C62828}
.kf{display:flex;align-items:center;justify-content:space-between;gap:6px;min-height:22px}.kf small{display:none}.kf .sp{flex:none}
.chip{font-size:8.5pt;font-weight:700;border-radius:6px;padding:1px 6px;white-space:nowrap}
.g2{display:grid;grid-template-columns:minmax(0,2fr) minmax(0,1fr);gap:4mm;flex:1.35;min-height:0}.g2b{display:grid;grid-template-columns:repeat(auto-fit,minmax(0,1fr));gap:4mm;flex:1;min-height:0}.g2c{display:grid;grid-template-columns:1fr 1fr;gap:5mm;flex:1}
.card{border:1px solid #E6E8EC;border-radius:12px;padding:10px 14px;background:#fff;overflow:hidden;min-height:0;display:flex;flex-direction:column}.card>svg{flex:1;min-height:0;width:100%%;height:100%%}.card .dn svg{flex:none}.card h3{font-size:10.5pt;margin:0 0 4px;color:#142039}
.card.sum{background:#142039;color:#fff;border-color:#142039}.card.sum h3{color:#C9B27B}.card.sum p{margin:5px 0;font-size:10pt;line-height:1.55}
.card.attn{background:#FBF8F1;border-color:#EADFC3}.card.attn h3{color:#8A6D1F}.card.attn p,.card.fc p,.notes p{margin:5px 0;font-size:9.8pt}
.notes{background:#F7F9FC}.dot{display:inline-block;width:7px;height:7px;border-radius:50%%;background:#C9B27B;margin-inline-end:7px}
.ax{font:10px Inter,'IBM Plex Sans Arabic',Arial,sans-serif;fill:#8B93A1}.dc{font:700 15px Inter,Arial,sans-serif;fill:#142039}.ds{font:9px 'IBM Plex Sans Arabic',Arial,sans-serif;fill:#6B7280}
.lg2{display:flex;gap:14px;font-size:8.5pt;color:#6B7280;margin-top:2px}.lg2 i{display:inline-block;width:10px;height:10px;border-radius:3px;margin-inline-end:5px;vertical-align:-1px}
.dn{display:flex;align-items:center;gap:10px}.lgd{flex:1;min-width:0;font-size:8.3pt}.lgd div{display:flex;align-items:center;gap:6px;margin:2px 0}.lgd i{width:9px;height:9px;border-radius:3px;flex:none}.lgd span{flex:1;min-width:0;color:#374151;overflow:hidden;white-space:nowrap;text-overflow:ellipsis}.lgd em{color:#9CA3AF;font-style:normal;font-size:8pt}
.hb .r,.pj{display:grid;grid-template-columns:34%% 1fr auto;align-items:center;gap:8px;margin:3px 0;font-size:8.6pt}.hb .l,.pj .l{overflow:hidden;white-space:nowrap;text-overflow:ellipsis;color:#374151}
.hb .t,.pj .t{height:10px;background:#F1F3F6;border-radius:5px;overflow:hidden;display:flex;position:relative}.hb .t i{height:100%%;display:block}.hb b,.pj b{font-size:8.8pt;color:#142039;white-space:nowrap}
.pj .t i{position:absolute;inset-inline-start:0;top:0;height:100%%;border-radius:5px}.pj .pl{background:#E6E8EC}.pj .ac{background:#217FE1}
.m{white-space:nowrap;unicode-bidi:isolate;direction:ltr;display:inline-block}.mut{color:#9CA3AF}.disc{color:#9CA3AF;font-size:8.5pt;margin:0;position:absolute;bottom:7mm;inset-inline:12mm;text-align:center}
.cover{background:#142039;color:#fff;padding:0}.cv{height:100%%;display:flex;flex-direction:column;justify-content:center;padding:0 22mm;background:linear-gradient(135deg,#142039 0%%,#1d2d4f 100%%);position:relative}
.cv:before{content:'';position:absolute;inset-inline-end:-40mm;top:-40mm;width:150mm;height:150mm;border-radius:50%%;border:18mm solid rgba(201,178,123,.10)}
.cv img{width:22mm;height:22mm;border-radius:5mm;margin-bottom:6mm}.brand{color:#C9B27B;font-weight:700;letter-spacing:.5px}
.cv h1{font-size:30pt;margin:3mm 0 2mm;color:#fff}.cv h2{font-size:18pt;margin:0;color:#C9B27B}.cw{margin-top:3mm;color:#cbd2dc;font-size:12pt}
.toc{margin-top:6mm;font-size:10.5pt}.toc b{display:block;color:#C9B27B;margin-bottom:3mm}.tocg{display:grid;grid-template-columns:repeat(2,minmax(0,72mm));grid-auto-flow:column;gap:2mm 12mm}.toc span{color:#C9B27B;margin-inline-end:8px;font-family:Inter,Arial,sans-serif}
.gen{position:absolute;bottom:12mm;color:#8a95a8;font-size:9pt}
.tiles{display:grid;grid-template-columns:auto repeat(6,minmax(0,1fr));gap:2.5mm;align-items:stretch}.tl-h{writing-mode:vertical-rl;transform:rotate(180deg);color:#8A6D1F;font-weight:700;font-size:9pt;text-align:center;padding:2px}
.tile{border-radius:10px;padding:6px 9px;background:#FFF8EA;border:1px solid #EFD9A6;min-width:0}.tile.bad{background:#FDEDED;border-color:#F1B8B8}
.tile b{display:block;font-size:14pt;color:#142039;white-space:nowrap}.tile.bad b{color:#C62828}.tile span{display:block;font-size:8.3pt;color:#374151;line-height:1.35}
.tile small{display:block;font-size:7.6pt;color:#6B7280;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;margin-top:2px}
.tiles.many{grid-template-rows:auto auto}.tiles.many .tl-h{grid-row:1/3}.tiles.many .tile{padding:3px 8px;display:flex;flex-wrap:wrap;align-items:baseline;column-gap:6px}.tiles.many .tile small{flex-basis:100%%}.tiles.many .tile b{font-size:11pt}.tiles.many .tile span{font-size:7.6pt;line-height:1.25}.tiles.many .tile small{font-size:7pt;margin-top:1px}
.nbar{display:flex;gap:10px;align-items:flex-start;background:#F7F9FC;border:1px solid #E6E8EC;border-radius:10px;padding:6px 12px;font-size:8.2pt;line-height:1.45;flex:none}
.nbar b{color:#142039;white-space:nowrap;font-size:8.6pt}.nbar ul{margin:0;padding-inline-start:14px;columns:3;column-gap:7mm;flex:1}.nbar li{break-inside:avoid;margin:0 0 2px;color:#374151}
.sb{display:flex;height:14px;border-radius:7px;overflow:hidden;background:#F1F3F6;margin:6px 0 8px}.sb i{display:block;height:100%%}
.sbl{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:3px 10px;font-size:8pt;color:#374151}.sbl span{white-space:nowrap}.sbl i{display:inline-block;width:8px;height:8px;border-radius:2px;margin-inline-end:4px}.sbl em{color:#9CA3AF;font-style:normal}
.dg{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:4mm;align-content:start;flex:1;min-height:0}.dg .card{display:block}.dg .wide2{grid-column:1/-1}
.dt{width:100%%;border-collapse:collapse;font-size:8.6pt}.dt th{color:#8B93A1;font-weight:600;text-align:start;padding:3px 6px;border-bottom:1px solid #E6E8EC;white-space:nowrap}.dt td{padding:4px 6px;border-bottom:1px solid #F1F3F6;color:#1F2937}.dt .r{text-align:end;white-space:nowrap}.dt tr:nth-child(even) td{background:#FAFBFC}
.pg>.card{flex:none}.g2,.g2b,.g2c,.dg{align-items:start;flex:none !important}.g2b{grid-template-columns:repeat(3,minmax(0,1fr))}.g2b .wide2{grid-column:span 2}
.card>svg{flex:none;height:auto;max-height:60mm}.g2>.card:not(.wide)>svg{max-height:44mm}
.nbar{align-self:flex-start;max-width:100%%}.nbar ul{columns:auto;display:flex;flex-wrap:wrap;gap:2px 22px;list-style:none;padding:0}.nbar li{margin:0}.nbar li:before{content:'• ';color:#C9B27B}
.okbar{align-self:flex-start}
a{color:inherit;text-decoration:none}.ol{position:absolute;width:1px;height:1px;overflow:hidden;margin:0;font-size:1px;color:transparent}
.bk,.ho{font-size:8pt;border:1px solid rgba(201,178,123,.55);color:#C9B27B;border-radius:7px;padding:2px 8px;white-space:nowrap}.ho{background:#C9B27B;color:#142039;font-weight:700}
a.tile{display:block}.cvi{display:inline-block;width:max-content;align-self:flex-start;margin:4mm 0 0;font-size:10pt;padding:5px 14px}a.kpi{display:block;color:inherit;text-decoration:none}a.rl{color:#1B6CC9;text-decoration:none}a.hl2{color:inherit;text-decoration:none}a.tile span{color:#1B6CC9}.tocg a{display:block;color:#fff}.c2{columns:2;column-gap:8mm}.c2 p{break-inside:avoid;margin:3px 0}
.okbar{background:#EEF6F0;border:1px solid #C8DECD;color:#2E7D32;border-radius:10px;padding:7px 12px;font-size:9.5pt}
.nl{margin:0;padding-inline-start:16px;columns:2;column-gap:8mm;font-size:9.4pt}.nl li{margin:0 0 4px;break-inside:avoid}""" % {
        'sar': sar_font, 'body': "'IBM Plex Sans Arabic','Inter',Tahoma,sans-serif" if rtl else "'Inter','IBM Plex Sans Arabic',Arial,sans-serif",
        'head': "'Noto Kufi Arabic','IBM Plex Sans Arabic',sans-serif" if rtl else "'Plus Jakarta Sans','Inter','Noto Kufi Arabic',sans-serif"}
    return ('<!doctype html><html lang="%s" dir="%s"><head><meta charset="utf-8">'
            '<link href="https://fonts.googleapis.com/css2?family=IBM+Plex+Sans+Arabic:wght@400;600;700&family=Noto+Kufi+Arabic:wght@600;700&family=Inter:wght@400;600;700&family=Plus+Jakarta+Sans:wght@700&display=block" rel="stylesheet">'
            '<style>%s</style></head><body>%s</body></html>') % ('ar' if rtl else 'en', 'rtl' if rtl else 'ltr', css, body)


# ---------------- 0347: the part of a report that leads to a decision (targets, reasons, costs, tasks, comments, the data, SWOT) ----------------
RV_T = [('الأهداف وأثر المشاكل', 'Targets and what problems cost'), ('المهام والتعليقات', 'Tasks and comments'), ('تحليل سوات', 'SWOT analysis'), ('لماذا تغيّرت الأرقام؟', 'Why the figures changed')]
SWOT_Q = [('s', 'نقاط القوة', 'Strengths', '#2E7D32'), ('w', 'نقاط الضعف', 'Weaknesses', '#C62828'), ('o', 'الفرص', 'Opportunities', '#1B6CC9'), ('t', 'التهديدات', 'Threats', '#8A6D1F')]
SWOT_X = [('so', 'نستثمر القوة في الفرص', 'Use strengths to take opportunities'), ('wo', 'نعالج الضعف لنلحق بالفرص', 'Fix weaknesses to reach opportunities'), ('st', 'نواجه التهديد بالقوة', 'Use strengths against threats'), ('wt', 'نقلل الضعف ونتقي التهديد', 'Reduce weaknesses, avoid threats')]
def value_pages(rv, L, app_url='', names=None):
    """[(title, html)]: only the pages that have something in them. names: section key -> (ar, en)"""
    if not rv: return []
    A = lambda ar, en: (ar, en)[L]; lab = ('ar', 'en')[L]; names = names or {}; al = ('right', 'left')[L]
    nm = lambda k: e((names.get(k) or dict((a, (b, c)) for a, b, c in DAY_NAMES).get(k) or {'exec': ('الإدارة', 'Management'), 'forecast': ('التوقعات', 'Forecasts')}.get(k) or ('', ''))[L])
    card = lambda t_, b, cls='': '<div class="card %s"><h3>%s</h3>%s</div>' % (cls, e(t_), b)
    u = lambda r: dict(_u=app_url + r['url'] if app_url and r.get('url') else '', **{k: v for k, v in r.items() if k != '_u'})
    more = lambda rows, k: '<p class="mut" style="font-size:8pt;margin:4px 0 0">%s</p>' % A('و%d غيرها في التقرير التفاعلي' % (len(rows) - k), 'and %d more in the interactive report' % (len(rows) - k)) if len(rows) > k else ''
    sg = lambda v: '<b style="color:%s;white-space:nowrap">%s%s</b>' % (GREEN if n(v) >= 0 else RED, '+' if n(v) >= 0 else '−', M(abs(n(v))))
    out = []; c1 = []; cw = []
    # targets
    go = rv.get('goals') or []
    if go:
        val = lambda g, v: M(v) if g.get('m') else num(round(n(v), 1)) + ('%' if g.get('p') else ' ' + e(g['unit']) if g.get('unit') else '')
        ST = {'ok': (GREEN, A('على المسار', 'On track')), 'near': ('#8A6D1F', A('قريب', 'Close')), 'off': (RED, A('خارج المسار', 'Off track'))}
        go = sorted(go, key=lambda g: {'off': 0, 'near': 1, 'ok': 2}[g['st']])
        bar = lambda g: '<span style="display:inline-block;width:22mm;height:6px;border-radius:3px;background:#E6E8EC;overflow:hidden;vertical-align:middle"><i style="display:block;height:100%%;width:%d%%;background:%s"></i></span> <small>%s%%</small>' % (max(0, min(100, n(g['pct']))), ST[g['st']][0], num(g['pct'])) if g.get('pct') is not None else ''
        c1.append(card(A('الأهداف', 'Targets'), dtable([(A('الهدف', 'Target'), lambda g: e(g['name']) + (' <small class="mut">%s</small>' % e(g.get('branch') or g.get('dept'))  if g.get('branch') or g.get('dept') else ''), ''),
            (A('الفعلي', 'Actual'), lambda g: '<b>%s</b>' % val(g, g['actual']), 'r'), (A('المستهدف', 'Goal'), lambda g: ('≤ ' if g['dir'] == 'below' else '') + val(g, g['target']), 'r'), (A('التحقق', 'Reached'), bar, ''),
            (A('الحالة', 'State'), lambda g: '<b style="color:%s">%s</b>' % ST[g['st']] + ('<br><small class="mut">%s</small>' % (A('مضى %d%% من المدة', '%d%% of the time gone') % n(g['elapsed'])) if g.get('elapsed') is not None and n(g['elapsed']) < 100 else ''), '')],
            [dict(g, _u=app_url + '#/kpiboard' if app_url else '') for g in go[:9]]) + more(go, 9), 'wide2' if len(go) > 3 else ''))
    # why
    wf = (rv.get('why') or {}).get('fin'); ws = (rv.get('why') or {}).get('sales')
    if wf:
        d_ = n(wf['d'])
        cw.append(card(A('لماذا %s الربح؟' % ('زاد' if d_ >= 0 else 'نقص'), 'Why did profit %s?' % ('rise' if d_ >= 0 else 'fall')), '<p style="margin:0 0 4px;font-size:9pt">%s</p>' % (A('الأثر على الربح مقارنة بالفترة السابقة: %s', 'Effect on profit against the previous period: %s') % sg(d_))
            + dtable([(A('البند', 'Account'), lambda r: e(r['name']), ''), (A('السابقة', 'Before'), lambda r: M(r['prev']), 'r'), (A('الفترة', 'Now'), lambda r: M(r['cur']), 'r'), (A('الأثر', 'Effect'), lambda r: sg(r['d']), 'r')], wf['rows'][:6])
            + ('<p class="mut" style="font-size:8pt;margin:4px 0 0">%s %s</p>' % (A('بنود أخرى', 'Other accounts'), sg(wf['other'])) if abs(n(wf.get('other'))) >= 1 else '')))
    if ws:
        d_ = n(ws['d'])
        cw.append(card(A('لماذا %s المبيعات؟' % ('زادت' if d_ >= 0 else 'نقصت'), 'Why did sales %s?' % ('rise' if d_ >= 0 else 'fall')), '<p style="margin:0 0 4px;font-size:9pt">%s</p>' % (A('الفرق %s: من عدد الفواتير (%s بدل %s) %s، ومن متوسط الفاتورة %s', 'Difference %s: from the number of invoices (%s, was %s) %s, from the average invoice %s') % (sg(d_), num(ws['n']), num(ws['n_prev']), sg(ws['by_n']), sg(ws['by_avg'])))
            + dtable([(A('العميل', 'Customer'), lambda r: e(r['name']), ''), (A('السابقة', 'Before'), lambda r: M(r['prev']), 'r'), (A('الفترة', 'Now'), lambda r: M(r['cur']), 'r'), (A('الفرق', 'Change'), lambda r: sg(r['d']), 'r')], [dict(r, _u=app_url + '#/customer/' + r['pid'] if app_url and r.get('pid') else '') for r in ws['rows'][:5]])))
    co = rv.get('cost') or []
    if co:
        c1.append(card(A('أثر المشاكل بالريال', 'What the problems cost'), dtable([(A('المشكلة', 'Problem'), lambda r: ('&nbsp;&nbsp;↳ ' if r.get('sub') else '') + e(r[lab]) + '<br><small class="mut">%s</small>' % e(r['h' + lab]), ''), (A('العدد', 'Count'), lambda r: '%s %s' % (num(round(n(r['n']), 1)), e(r['n' + lab])) if r.get('n') is not None else '', 'r'),
            (A('المبلغ', 'Amount'), lambda r: '<b style="color:%s">%s</b>' % (RED, M(r['v'])), 'r')], [u(r) for r in co[:8]]) + '<p class="mut" style="font-size:8pt;margin:4px 0 0">%s</p>' % A('مبالغ تقديرية من بيانات المنشأة، ولا تُجمع مع بعضها لأن طبيعتها مختلفة.', 'Estimates from the company\'s data; they are of different kinds and are not added up.'), 'wide2'))
    if go and co and len(go) + len(co) > 13: out += [(RV_T[0][L], '<div class="dg">%s</div>' % x) for x in c1]
    elif c1: out.append((RV_T[0][L], '<div class="dg">%s</div>' % ''.join(c1)))
    if cw: out.append((RV_T[3][L], '<div class="dg">%s</div>' % ''.join(cw)))
    # follow-up
    c2 = []; no = rv.get('notes') or []; ta = rv.get('tasks') or []; fi = rv.get('fill') or []
    if no: c2.append(card(A('تعليق مديري الأقسام', 'The managers\' comments'), ''.join('<div style="border-inline-start:3px solid #C9B27B;padding:2px 9px;margin:6px 0;font-size:9.2pt;line-height:1.55"><b>%s</b> <small class="mut">%s</small><br>%s</div>' % (nm(x['sec']), e(x.get('by') or ''), e(x['body'][:420] + ('…' if len(x['body']) > 420 else ''))) for x in no[:5]) + more(no, 5), 'wide2'))
    if ta:
        TS = {'open': ('#8A6D1F', A('لم تُستلم', 'Not taken yet')), 'accepted': ('#1B6CC9', A('قيد التنفيذ', 'In progress')), 'done': (GREEN, A('تمت', 'Done')), 'closed': (GREEN, A('تمت وأُغلقت', 'Done and closed'))}
        late = sum(1 for x in ta if x.get('late')); dn = sum(1 for x in ta if x['status'] in ('done', 'closed'))
        c2.append(card(A('مهام كُلّف بها من التقرير: %d، منها %d متأخرة و%d تمت', 'Tasks given from the report: %d, %d late, %d done') % (len(ta), late, dn), dtable([(A('المهمة', 'Task'), lambda x: e(x['subject']), ''), (A('المسؤول', 'Owner'), lambda x: e(x.get('to') or '—'), ''), (A('الموعد', 'Due'), lambda x: '<span style="white-space:nowrap">%s</span>' % e(x['due']), ''),
            (A('الحالة', 'State'), lambda x: '<b style="color:%s">%s</b>' % ((RED, A('متأخرة', 'Late')) if x.get('late') else TS[x['status']]), '')], [dict(x, _u=app_url + '#/directives?t=all&id=' + x['id'] if app_url else '') for x in ta[:12]]) + more(ta, 12), 'wide2' if len(ta) > 6 else ''))
    if fi:
        okn = sum(1 for x in fi if x['ok']); pc = round(100 * okn / len(fi)); bad = [x for x in fi if not x['ok']]
        say = lambda x: (A('آخر تسجيل قبل %d يوما', 'last recorded %d days ago') % x['days']) if x['k'] == 'last' else (A('%s من %s ناقصة', '%s of %s incomplete') % (num(x['n']), num(x['of']))) if x.get('of') else num(x['n'])
        c2.append(card(A('اكتمال البيانات %d%%', 'Data completeness %d%%') % pc, '<div style="height:8px;border-radius:4px;background:#E6E8EC;overflow:hidden;margin:2px 0 8px"><i style="display:block;height:100%%;width:%d%%;background:%s"></i></div>' % (pc, GREEN if pc >= 90 else '#D9A441' if pc >= 60 else RED)
            + (dtable([(A('ينقصها تسجيل', 'Missing records'), lambda x: '%s · %s' % (nm(x['sec']), e(x[lab])), ''), ('', lambda x: '<span style="color:%s">%s</span>' % (RED, say(x)), 'r')], [u(x) for x in bad[:8]]) + '<p class="mut" style="font-size:8pt;margin:4px 0 0">%s</p>' % A('أرقام هذه الأقسام قد تكون أقل من الواقع حتى تُستكمل.', 'The figures of these departments may be lower than the truth until this is completed.')
               if bad else '<div class="okbar">✓ %s</div>' % A('كل الأقسام سجّلت بياناتها كالمعتاد', 'Every department recorded its data as usual'))))
    if c2: out.append((RV_T[1][L], '<div class="dg">%s</div>' % ''.join(c2)))
    sw = rv.get('swot') or []
    if sw:
        def quad(q, ar, en_, col):
            rows = [x for x in sw if x['quad'] == q]
            li = ''.join('<li style="margin:0 0 3.5px"><span style="color:%s;font-weight:700">%s</span> %s%s</li>' % (col, '●' * int(x.get('w') or 1), e(x[lab]), ' <small class="mut">(%s)</small>' % A('مقترح من الأرقام', 'suggested by the figures') if x.get('auto') else '') for x in rows[:6])
            return '<div class="card" style="border-top:4px solid %s;min-height:44mm"><h3 style="color:%s">%s</h3><ul style="list-style:none;margin:0;padding:0;font-size:9.2pt;line-height:1.5">%s</ul>%s</div>' % (col, col, A(ar, en_), li or '<li class="mut">—</li>', more(rows, 6))
        st = [(ar if L == 0 else en_, [x for x in sw if x['quad'] == q]) for q, ar, en_ in SWOT_X]; st = [x for x in st if x[1]]
        out.append((RV_T[2][L], '<div class="dg">%s</div>' % ''.join(quad(*q) for q in SWOT_Q) + ('<div class="card"><h3>%s</h3><div style="display:grid;grid-template-columns:1fr 1fr;gap:2mm 8mm;font-size:9pt">%s</div></div>' % (A('ماذا نفعل؟', 'What we will do'), ''.join('<div><b style="color:#8A6D1F">%s</b>%s</div>' % (t_, ''.join('<div>• %s</div>' % e(x[lab]) for x in r_[:3])) for t_, r_ in st)) if st else '')
            + '<p class="mut" style="font-size:8pt;margin:0">%s</p>' % A('النقاط من إعداد المنشأة. المقترحة تُقرأ من أرقامها، وعوامل السوق والمنافسين تضيفها الإدارة.', 'Points written by the company. Suggested ones are read from its figures; market and competitor factors are added by management.')))
    return out

# ---------------- the analysis of one day (0345): the file attached to the daily brief ----------------
def day_report_html(o, d, L, logo='', co='', sar_font='', app_url='', title=''):
    """o: day_brief()'s data, d: day_report's (trend, df). Charts first; the lists after them; no staff names"""
    A = lambda ar, en: (ar, en)[L]; lab = ('ar', 'en')[L]
    tr = d.get('trend') or {}; days = [str(x) for x in tr.get('days') or []]; xl = [str(int(x[8:10])) + '/' + str(int(x[5:7])) for x in days]
    COL = [BLUE, SAGE, GOLD]; ser = lambda k: [(x[lab], [n(v) for v in x['v']], bool(x.get('m'))) for x in tr.get(k) or []]
    live = lambda k: any(any(v) for _, v, _ in ser(k)); val = lambda v, m: M(v) if m else num(v)
    own_ = [(k, v.get('ar') or '', v.get('en') or v.get('ar') or '') for k, v in sorted((d.get('df') or {}).items(), key=lambda x: str(x[1].get('ar'))) if k.startswith('d:')]
    names = {k: (a, e_) for k, a, e_ in DAY_NAMES + own_}; secs = [k for k, _, _ in DAY_NAMES + own_ if k in (d.get('df') or {}) or k in tr]
    whole = not o.get('title') and not o['groups']
    def card(t_, body, cls=''): return '<div class="card %s"><h3>%s</h3>%s</div>' % (cls, e(t_), body)
    def lg(ss): return '<div class="lg2">%s</div>' % ''.join('<span><i style="background:%s"></i>%s</span>' % (COL[i], e(x[0])) for i, x in enumerate(ss)) if len(ss) > 1 else ''
    xs = [x if i % 2 else '' for i, x in enumerate(xl)]   # the small charts: every second day
    def lines(ss, h=200, w=600): return line_chart(xl if w > 500 else xs, [(a, v, COL[i]) for i, (a, v, _) in enumerate(ss)], w=w, h=h) + lg(ss)
    def bars(ss, h=200, w=600): return bar_chart(xl if w > 500 else xs, [(a, v, COL[i]) for i, (a, v, _) in enumerate(ss)], w=w, h=h) + lg(ss)
    def chip(k):
        if k['ch'] is None: return ''
        col = GREY if k['good'] is None or k['ch'] == 0 else GREEN if (k['ch'] > 0) == k['good'] else RED
        return '<span class="chip" style="color:%s;background:%s14">%s %d%%</span>' % (col, col, '▲' if k['ch'] > 0 else '▼' if k['ch'] < 0 else '■', abs(k['ch']))
    def kpi(k, sp=None):
        sub = A('من أول الشهر ', 'Month to date ') + M(k['mtd'][0]) if k.get('mtd') and k['mtd'][0] else ''
        return '<div class="kpi"><div class="kl">%s</div><div class="kv%s">%s</div><div class="kf">%s<span class="sp">%s</span></div>%s</div>' % (e(k[lab]), ' neg' if k['v'] < 0 else '', val(k['v'], k.get('money', True)), chip(k), spark(sp) if sp else '', '<div class="kl" style="font-size:7.8pt">%s</div>' % sub if sub else '')
    pages = []; day_ = '%s %s' % (o['wd'][L], o['date'][L])
    def page(sec, body, route=''):
        pages.append((sec, body, route))
    rate_ = lambda a, b: ('%.1f' % (100.0 * a / b)).rstrip('0').rstrip('.') + '%' if b else '0%'
    ST = [(GREEN, A('الوضع مستقر', 'On track')), ('#8A6D1F', A('يحتاج متابعة', 'Needs follow-up')), (RED, A('يحتاج تدخلك', 'Needs action'))][o['state']]
    status = '<div class="st" style="background:%s12;border:1px solid %s40"><b style="color:%s">%s</b><span>%s</span></div>' % (ST[0], ST[0], ST[0], ST[1], e(' '.join(x[L] for x in o['say'])))
    at = o['att'] if o['att'] and not o['att']['off'] else None; td = o['todo']
    def att_donut():
        ps = [(A('حضروا في الوقت', 'On time'), at['pr'] - at['lt'], '#2F7D5B'), (A('متأخرون', 'Late'), at['lt'], '#D9A441'), (A('في إجازة', 'On leave'), at['lv'], '#9DB2C9'), (A('لم يسجلوا حضورا', 'Did not clock in'), at['ms'], '#B3261E')]
        return '<div class="dn">%s%s</div>' % (donut(ps, rate_(at['pr'], at['ex']), A('الحضور', 'attendance'), 125), legend(ps))
    def absent(): return hbars([('%s · %d' % (x.get('name') or A('بدون قسم', 'No department'), x['missing']), round(100.0 * x['missing'] / max(1, x['expected']), 1)) for x in at['depts']], RED, False)
    def waiting(items, k_=8):   # what waits, by count: red urgent, gold follow up
        rows = [(x[1 if L == 0 else 3], x[0]) for x in items[:k_]]
        return ''.join('<p style="margin:4px 0;font-size:9.4pt"><span class="dot" style="background:%s"></span>%s</p>' % (RED if lv == 2 else GOLD, e(t_)) for t_, lv in rows) or '<div class="okbar">✓ %s</div>' % A('لا يوجد ما ينتظر قرارا', 'Nothing waits for a decision')
    def detail(x):
        b = x[2 if L == 0 else 4]
        return e(b) if isinstance(b, str) else ' · '.join(M(v[1]) if isinstance(v, tuple) else e(v) for v in b)
    # ---- the first page
    sp = {'sales': ser('sales')[0][1] if ser('sales') else None, 'collected': ser('fin')[0][1] if ser('fin') else None, 'paid_out': ser('fin')[1][1] if len(ser('fin')) > 1 else None}
    ks = [kpi(k, sp.get(k['key'])) for k in o['kpis']] + [kpi(k) for g in o['groups'] if not o.get('sub') for k in g[2]]
    if at and at['pr']: ks.append('<div class="kpi"><div class="kl">%s</div><div class="kv">%s</div><div class="kf"><span class="kl">%s</span></div></div>' % (A('نسبة الحضور', 'Attendance rate'), rate_(at['pr'], at['ex']), A('غياب %d من %d', '%d absent of %d') % (at['ms'], at['ex'])))
    if at and at['pr'] and len(ks) < 3:   # the HR manager's own row
        ks += ['<div class="kpi"><div class="kl">%s</div><div class="kv">%s</div><div class="kf"><span class="kl">%s</span></div></div>' % (l_, num(v_), x_) for l_, v_, x_ in ((A('لم يسجلوا حضورا', 'Did not clock in'), at['ms'], ''), (A('متأخرون', 'Late'), at['lt'], ''), (A('في إجازة', 'On leave'), at['lv'], ''))]
    ks = ks[:6]; body = status + ('<div class="kpis k%d">%s</div>' % (max(3, len(ks)), ''.join(ks)) if ks else '')
    money_ = ([x for x in ser('sales')] if live('sales') else []) + (ser('fin') if live('fin') else [])
    charts = []   # (title, html) in order; the first is wide
    span14 = A('آخر 14 يوما', 'last 14 days')
    if money_ and (whole or 'sales' in secs or 'fin' in secs): charts.append((' / '.join(x[0] for x in money_) + ' · ' + span14, lambda big: lines(money_, 150 if big else 165, 600 if big else 360)))
    for k in secs:
        if k in ('sales', 'fin') or not live(k) or (o.get('sub') and k in SUBS): continue
        charts.append((names[k][L] + ' · ' + ' / '.join(x[0] for x in ser(k)), (lambda k_: lambda big: (bars if k_ in ('hr', 'purch', 'mfg', 'proj') or k_.startswith('d:') or len(ser(k_)) == 1 else lines)(ser(k_), 150 if big else 165, 600 if big else 360))(k)))
    side = card(A('الحضور', 'Attendance'), att_donut()) if at and at['pr'] else card(A('الأهم الآن', 'Most pressing'), waiting(td), 'attn')
    if charts: body += '<div class="g2">%s%s</div>' % (card(charts[0][0] + ('' if span14 in charts[0][0] else ' · ' + span14), charts[0][1](True), 'wide'), side)
    else: body += '<div class="g2b">%s</div>' % side
    low = []
    if at and at['pr']: low.append(card(A('الأهم الآن', 'Most pressing'), waiting(td, 5), 'attn'))
    if at and at['pr'] and at['ms'] and any(x.get('name') for x in at['depts']): low.append(card(A('الأقسام الأكثر غيابا (نسبة الغياب %)', 'Most absent departments (absence rate %)'), absent()))
    m, mp = d.get('mtd') or {}, d.get('mtd_prev') or {}
    mk = [(k, a_) for k, a_ in (('sales', A('المبيعات', 'Sales')), ('collected', A('المحصّل', 'Collected')), ('paid_out', A('المدفوع', 'Paid out'))) if k in m and (n(m.get(k)) or n(mp.get(k)))]
    if mk: low.append(card(A('من أول الشهر مقابل الشهر السابق', 'Month to date against last month'), bar_chart([a_ for _, a_ in mk], [(A('الشهر السابق', 'Last month'), [n(mp.get(k)) for k, _ in mk], '#C6CEDA'), (A('هذا الشهر', 'This month'), [n(m.get(k)) for k, _ in mk], BLUE)], w=360, h=135)
                           + '<div class="lg2"><span><i style="background:#C6CEDA"></i>%s</span><span><i style="background:%s"></i>%s</span></div>' % (A('الشهر السابق', 'Last month'), BLUE, A('هذا الشهر', 'This month'))))
    def follow(rows, cls='', more=''): return card(A('ما يحتاج متابعة', 'What needs follow-up'), dtable([(A('البند', 'Item'), lambda z: e(z['x'][1 if L == 0 else 3]), ''), (A('الأهمية', 'Priority'), lambda z: '<b style="color:%s">%s</b>' % ((RED, A('عاجل', 'Urgent')) if z['x'][0] == 2 else ('#8A6D1F', A('متابعة', 'Follow up'))), ''),
        (A('الإدارة', 'Department'), lambda z: e(names.get(z['x'][6], ('', ''))[L]), ''), (A('التفاصيل', 'Details'), lambda z: detail(z['x']), '')], rows) + more, cls) if rows else ''
    ahead = card(A('الفترة القادمة', 'The days ahead'), ''.join('<p style="margin:3px 0;font-size:9.4pt">• %s</p>' % (e(x[L]) if isinstance(x[L], str) else ' · '.join(M(v[1]) if isinstance(v, tuple) else e(v) for v in x[L])) for x in o['ahead'])) if o['ahead'] else ''
    done = not o['table'] and len(low) == 1 and 0 < len(td) <= 5   # a manager's short list fits beside his only chart
    if done: low.append(follow([dict(_u=app_url + x[5] if app_url else '', x=x) for x in td], 'wide2', ''.join('<p style="margin:5px 0 0;font-size:9pt">• %s</p>' % (e(x[L]) if isinstance(x[L], str) else ' · '.join(M(v[1]) if isinstance(v, tuple) else e(v) for v in x[L])) for x in o['ahead'])))
    if low: body += '<div class="g2b">%s</div>' % ''.join(low[:3])
    page(A('لوحة اليوم', 'The day at a glance'), body, '#/report?k=day&f=%s&t=%s' % (o['day'], o['day']))
    # ---- the departments: one line each, then their charts
    if o['table']:
        rows = [dict(_u=app_url + x['url'] if app_url else '', x=x) for x in o['table']]
        hv = lambda h: '' if not h else (h[2] if isinstance(h[2], str) else M(h[2]) if h[3] else num(h[2]))
        fg = lambda z: next((i for i in ((d.get('df') or {}).get(z['x']['k']) or {}).get('k') or [] if i.get('p') is not None), None)
        none_ = '<span class="mut">%s</span>' % A('لا يوجد', 'None')
        ch_ = lambda z: (lambda i: '<span class="mut">%s</span>' % A('بلا مقارنة', 'Not compared') if not i or chg(i['v'], i['p']) is None else '%s %s' % (e(i[lab]), chip(dict(ch=chg(i['v'], i['p']), good=i.get('g')))))(fg(z))
        big_ = len(rows) > 13; tb_ = lambda rs: card(A('كل إدارة في سطر', 'Each department in a line'), dtable([(A('الإدارة', 'Department'), lambda z: ('&nbsp;&nbsp;↳ ' if z['x'].get('sub') else '') + e(z['x'][lab]), ''), (A('أبرز رقم', 'Leading figure'), lambda z: '<b>%s</b> %s' % (hv(z['x']['head']), e(z['x']['head'][L]) if z['x']['head'] else ''), ''),
            (A('التغير عن الأسبوع الماضي', 'Change on last week'), ch_, ''), (A('عاجل', 'Urgent'), lambda z: '<b style="color:%s">%d</b>' % (RED, z['x']['urgent']) if z['x']['urgent'] else none_, 'r'), (A('متابعة', 'Follow up'), lambda z: str(z['x']['follow']) if z['x']['follow'] else none_, 'r')], rs))
        for i in range(0, len(rows), 22): page(A('الإدارات', 'Departments'), tb_(rows[i:i + 22]) + ('<div class="g2b">%s</div>' % ''.join(card(a_, b_(False)) for a_, b_ in charts[1:4]) if len(charts) > 1 and not big_ else ''))
        rest = charts[1:] if big_ else charts[4:]
    else: rest = charts[1:]
    if not o['table'] and at and at['pr'] and low: pass
    for i in range(0, len(rest), 6): page(A('اتجاه الإدارات', 'Department trends') if o['table'] else A('اتجاه آخر 14 يوما', 'The last 14 days'), ''.join('<div class="g2b">%s</div>' % ''.join(card(a_, b_(False)) for a_, b_ in rest[j:j + 3]) for j in range(i, min(i + 6, len(rest)), 3)))
    # ---- everything that waits, and the days ahead
    rows = [dict(_u=app_url + x[5] if app_url else '', x=x) for x in td]
    if done: pass
    elif not o['table'] and not low and len(rows) + 2 * len(o['ahead']) <= 8: pages[0] = (pages[0][0], pages[0][1] + follow(rows) + ahead, pages[0][2])
    else:
        while rows or ahead:
            k_ = 20 if len(rows) > 20 else 14 if ahead and len(rows) > 14 else len(rows); last = k_ == len(rows)
            page(A('المتابعة', 'Follow-up'), follow(rows[:k_]) + (ahead if last else '')); rows = rows[k_:]
            if last: break
    ab = o.get('absence') or []
    if o.get('sub'):
        for a_, e_, g_, k_ in o['groups']:
            if k_ not in SUBS: continue
            t_ = [x for x in td if x[6] == k_]
            page(A(a_, e_), '<div class="kpis k%d">%s</div>' % (max(3, len(g_)), ''.join(kpi(z) for z in g_)) + ('<div class="g2">%s%s</div>' % (card(' / '.join(x[0] for x in ser(k_)) + ' · ' + span14, (bars if k_ == 'purch' else lines)(ser(k_), 165), 'wide'), card(A('يحتاج متابعة', 'Needs follow-up'), waiting(t_), 'attn')) if live(k_) else card(A('يحتاج متابعة', 'Needs follow-up'), waiting(t_), 'attn')))
    for v_ in (d.get('df') or {}).values():
        if v_.get('camps'): page(CAMP_T[L], camps_card(v_['camps'], L, app_url))
    first_ = len(pages)
    for i in range(0, len(ab), 18):
        page(ABS_T[L], absence_body(ab[i:i + 18], L, app_url))
    pages[1:] = pages[first_:] + pages[1:first_]   # right after the day's page
    pages[1:1] = [(t_, b_, '') for t_, b_ in value_pages(d.get('rv'), L, app_url, names)]   # 0347
    N = len(pages); out = ''
    for i, (sec, b, route) in enumerate(pages):
        left = '<a class="ho" href="%s%s">%s ↗</a>' % (e(app_url), e(route), A('افتح التقرير التفاعلي', 'Open the interactive report')) if route and app_url else ''
        out += '<section class="pg%s"><a id="p%d"></a><h2 class="ol">%s</h2>%s%s<p class="disc">%s</p></section>' % (' last' if i == N - 1 else '', i + 2, e(sec), brand_head(sec, o['name'], '%s · %s' % (e(title), day_), L, logo, co, str(i + 2), left + '<a class="bk" href="#p1">↑ %s</a>' % A('المحتويات', 'Contents')), b,
            A('أُعدّ في منصة وعد من بيانات المنشأة حتى وقت الإرسال. المقارنة بنفس اليوم من الأسبوع الماضي.', 'Prepared in Waad from the company\'s data at the time of sending. Changes are on the same day last week.'))
    toc, seen = [], set()
    for i, (sec, _, _) in enumerate(pages):   # a list that runs over several pages has one line
        if sec not in seen: seen.add(sec); toc.append('<a href="#p%d"%s><span>%02d</span>%s</a>' % (i + 2, SUB_ST if o.get('sub') and sec in [g[L] for g in o['groups'] if g[3] in SUBS] else '', i + 2, e(sec)))
    return _doc(cover_html(title, o['name'], day_, L, logo, co, toc, '%s#/report?k=day&f=%s&t=%s' % (app_url, o['day'], o['day']) if app_url else '') + out, L, sar_font)
