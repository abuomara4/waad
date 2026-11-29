"""The owner's weekly management report as dashboard PDFs (Arabic and English): a cover, an executive dashboard,
then a dashboard page per department and an attention page. Charts are drawn here as SVG (vector, sharp in print).
Input: the owner_digest jsonb (0168). Pure functions; the notify job renders the HTML with Chromium."""
import html as _h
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
def spark(vals, color=BLUE, w=84, h=28):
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
 'staff': ('الموظفون', 'Staff'), 'saudi': ('السعوديون', 'Saudis'), 'nonsaudi': ('غير السعوديين', 'Non-Saudis'), 'present': ('أيام الحضور', 'Days present'),
 'latea': ('حضور متأخر', 'Late arrivals'), 'leave': ('في إجازة', 'On leave'), 'open': ('وظائف شاغرة', 'Open positions'), 'bydept': ('الموظفون حسب القسم', 'Staff by department'),
 'mix': ('التوطين', 'Saudization'), 'attend': ('الحضور والتأخير', 'Attendance and lateness'), 'projects': ('إنجاز المشاريع (الفعلي مقابل المخطط)', 'Project progress (actual vs planned)'),
 'hours': ('ساعات العمل', 'Hours logged'), 'actual': ('الفعلي', 'Actual'), 'planned': ('المخطط', 'Planned'), 'notes': ('ملاحظات', 'Notes'),
 'nothing': ('لا يوجد ما يحتاج انتباهك هذا الأسبوع', 'Nothing needs your attention this week'), 'forecast': ('تنبيهات تنبؤية', 'Forecast alerts'),
 'disc': ('الأرقام من بيانات منشأتك في وعد. التوقعات تقديرات للتخطيط وليست أرقاما مضمونة.', 'Figures come from your company\'s data in Waad. Forecasts are planning estimates, not guaranteed figures.'),
 'nodata': ('لا توجد بيانات كافية', 'Not enough data'), 'payroll': ('مسير هذا الشهر', 'This month\'s payroll'), 'attr': ('مؤشر ترك مرتفع', 'High leaving indicator'),
 'stopped': ('عملاء توقفوا عن الشراء', 'Customers who stopped buying'), 'lowcash': ('السيولة المتوقعة تقل عن الرواتب بعد أسبوع', 'Expected cash falls below payroll in week'),
 'neg': ('رصيد الصندوق والبنك بالسالب: غالبا لم يُسجّل الرصيد الافتتاحي أو سُجّلت مدفوعات أكثر من المقبوضات.', 'Cash and bank is negative: the opening balance is probably missing, or more was paid than received.'),
}
STAGE = {'new': ('جديدة', 'New'), 'contacted': ('تم التواصل', 'Contacted'), 'qualified': ('مؤهلة', 'Qualified'), 'proposal': ('عرض مقدم', 'Proposal'), 'negotiation': ('تفاوض', 'Negotiation')}
PAY = {'draft': ('مسودة لم يُعتمد', 'draft, not approved'), 'approved': ('معتمد', 'approved'), 'paid': ('مصروف', 'paid')}


def report_html(name, dg, L, insights, logo='', sar_font='', today=''):
    t = lambda k: T[k][L]
    c, p = dg['cur'], dg['prev']; ser = dg.get('series') or []
    wl = [day(x['w'], L) for x in ser]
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
    def head(sec, pg):
        return ('<header class="hd"><div class="hl"><img src="%s" alt=""><div><b>%s</b><span>%s · %s · %s</span></div></div><div class="hs">%s</div><div class="hp">%s</div></header>'
                % (logo, e(name), t('title'), when, ('▲▼ النسب مقارنة بالأسبوع الماضي', '▲▼ changes vs last week')[L], e(sec), pg))
    def card(title, body, cls=''):
        return '<div class="card %s"><h3>%s</h3>%s</div>' % (cls, e(title), body)
    def notes(lst):
        return card(t('notes'), ''.join('<p>%s</p>' % x for x in lst), 'notes') if lst else ''
    mods = dg.get('modules') or []
    secs = [k for k in ('fin', 'sales', 'stock', 'hr', 'proj') if k in dg]
    pages = []
    # 1. cover
    pages.append(('<section class="pg cover"><div class="cv"><img src="%s" alt=""><div class="brand">وعد · Waad</div><h1>%s</h1><h2>%s</h2><div class="cw">%s %s</div>'
                  '<div class="toc"><b>%s</b>%s</div><div class="gen">%s %s</div></div></section>') % (
        logo, t('title'), e(name), t('week'), when, t('contents'),
        ''.join('<div><span>%02d</span>%s</div>' % (i + 2, x) for i, x in enumerate([t('exec')] + [t(k) for k in secs] + [t('att')])), t('gen'), e(today)))
    pg = 2
    # 2. executive dashboard
    k = []
    if 'sales' in dg or n(c['sales']): k.append(kpi(t('sales_v'), M(c['sales']), c['sales'], p['sales'], True, S('sales')))
    k.append(kpi(t('collected'), M(c['collected']), c['collected'], p['collected'], True, S('collected'), SAGE))
    if 'fin' in dg:
        f = dg['fin']; pr, pp = n(f['rev']) - n(f['exp']), n(f['rev_prev']) - n(f['exp_prev'])
        k.append(kpi(t('profit'), M(pr, 'neg' if pr < 0 else ''), pr, pp, True, [a - b for a, b in zip(S('rev'), S('exp'))], GOLD))
        k.append(kpi(t('cash'), M(c['cash']), neg=n(c['cash']) < 0))
    k.append(kpi(t('overdue'), M(c['overdue']), sp=None))
    if 'hr' in dg: k.append(kpi(t('staff'), num(dg['hr']['staff'])))
    trend = line_chart(wl, [(t('sales_v'), S('sales'), BLUE), (t('collected'), S('collected'), SAGE), (t('paid'), S('paid_out'), GOLD)]) if ser else '<p class="mut">%s</p>' % t('nodata')
    ag = dg.get('aging') or {}
    agp = [(t('not_due'), ag.get('current', 0), SAGE), (t('d30'), ag.get('d30', 0), BLUE), (t('d60'), ag.get('d60', 0), GOLD), (t('d90'), ag.get('d90', 0), '#E0A458'), (t('o90'), ag.get('over90', 0), RED)]
    agt = sum(n(v) for _, v, _ in agp)
    pages.append('<section class="pg">%s<div class="kpis k%d">%s</div><div class="g2"><div class="card wide"><h3>%s · %s</h3>%s<div class="lg2">%s</div></div>%s</div>'
                 '<div class="g2b">%s%s</div></section>' % (
        head(t('exec'), pg), min(len(k), 6), ''.join(k[:6]), t('sales_v') + ' / ' + t('collected') + ' / ' + t('paid'), t('w8'), trend,
        ''.join('<span><i style="background:%s"></i>%s</span>' % (col, lab) for lab, col in [(t('sales_v'), BLUE), (t('collected'), SAGE), (t('paid'), GOLD)]),
        card(t('sum'), ''.join('<p>• %s</p>' % x for x in insights) or '<p>—</p>', 'sum'),
        card(t('aging'), '<div class="dn">%s%s</div>' % (donut(agp, short(agt), t('recv')), legend(agp, True)) if agt else '<p class="mut">%s</p>' % t('nodata')),
        card(t('att'), _att_list(dg, L, 5) or '<p class="mut">%s</p>' % t('nothing'), 'attn')))
    # 3. finance
    if 'fin' in dg:
        pg += 1; f = dg['fin']; pr, pp = n(f['rev']) - n(f['exp']), n(f['rev_prev']) - n(f['exp_prev'])
        ex = dg.get('expenses') or []; exp_parts = [(x['name'], x['amount'], PAL[i % len(PAL)]) for i, x in enumerate(ex)]
        nts = []
        if f.get('low_week'): nts.append('⚠ %s %s' % (t('lowcash'), f['low_week']))
        if n(c['cash']) < 0: nts.append(t('neg'))
        pages.append('<section class="pg">%s<div class="kpis k6">%s</div><div class="g2"><div class="card wide"><h3>%s · %s</h3>%s<div class="lg2">%s</div></div>%s</div><div class="g2b">%s%s%s</div></section>' % (
            head(t('fin'), pg), ''.join([kpi(t('rev'), M(f['rev']), f['rev'], f['rev_prev'], True, S('rev')), kpi(t('exp'), M(f['exp']), f['exp'], f['exp_prev'], False, S('exp'), GOLD),
                kpi(t('profit'), M(pr, 'neg' if pr < 0 else ''), pr, pp, True), kpi(t('cash'), M(c['cash']), neg=n(c['cash']) < 0), kpi(t('recv'), M(f['receivable'])), kpi(t('pay7'), M(f['payable_7']))]),
            t('rev') + ' / ' + t('exp') + ' / ' + t('profit'), t('w8'),
            bar_chart(wl, [(t('rev'), S('rev'), BLUE), (t('exp'), S('exp'), GOLD)], line=(t('profit'), [a - b for a, b in zip(S('rev'), S('exp'))], NAVY)) if ser else '',
            ''.join('<span><i style="background:%s"></i>%s</span>' % (col, lab) for lab, col in [(t('rev'), BLUE), (t('exp'), GOLD), (t('profit'), NAVY)]),
            card(t('expmix'), '<div class="dn">%s%s</div>' % (donut(exp_parts, short(sum(n(x['amount']) for x in ex)), t('exp')), legend(exp_parts, True)) if ex else '<p class="mut">%s</p>' % t('nodata')),
            card(t('aging'), hbars([(lab, v) for lab, v, _ in agp]) if agt else '<p class="mut">%s</p>' % t('nodata')),
            card(t('collected') + ' / ' + t('paid'), bar_chart(wl, [(t('collected'), S('collected'), SAGE), (t('paid'), S('paid_out'), GOLD)], h=200) if ser else ''),
            notes(nts)))
    # 4. sales
    if 'sales' in dg:
        pg += 1; x = dg['sales']; avg = n(c['sales']) / c['sales_n'] if c['sales_n'] else 0; avgp = n(p['sales']) / p['sales_n'] if p['sales_n'] else 0
        st = dg.get('pipeline_stages') or []; order = ['new', 'contacted', 'qualified', 'proposal', 'negotiation']
        st = sorted(st, key=lambda r: order.index(r['stage']) if r['stage'] in order else 9)
        nts = ['%s: %d' % (t('stopped'), x['stopped'])] if x.get('stopped') else []
        pages.append('<section class="pg">%s<div class="kpis k6">%s</div><div class="g2"><div class="card wide"><h3>%s · %s</h3>%s</div>%s</div><div class="g2b">%s%s%s</div></section>' % (
            head(t('sales'), pg), ''.join([kpi(t('sales_v'), M(c['sales']), c['sales'], p['sales'], True, S('sales')), kpi(t('invoices'), num(c['sales_n']), c['sales_n'], p['sales_n']),
                kpi(t('avg'), M(avg), avg, avgp), kpi(t('newc'), num(x['new_customers'])), kpi(t('quotes'), '%d / %d' % (x['quotes_won'], x['quotes'])), kpi(t('pipe'), M(x['pipeline']))]),
            t('sales_v'), t('w8'), bar_chart(wl, [(t('sales_v'), S('sales'), BLUE)]) if ser else '',
            card(t('topc'), hbars([(r['name'], r['amount']) for r in dg.get('top_customers') or []]) if dg.get('top_customers') else '<p class="mut">%s</p>' % t('nodata')),
            card(t('topi'), hbars([(r['name'], r['amount']) for r in dg.get('top_items') or []], SAGE) if dg.get('top_items') else '<p class="mut">%s</p>' % t('nodata')),
            card(t('stages'), hbars([(STAGE.get(r['stage'], (r['stage'],) * 2)[L] + ' (%d)' % r['n'], r['amount']) for r in st], GOLD) if st else '<p class="mut">%s</p>' % t('nodata')),
            notes(nts)))
    # 5. purchasing and inventory
    if 'stock' in dg:
        pg += 1; x = dg['stock']; sv, sl = n(x['stock_value']), n(x['slow_value'])
        pages.append('<section class="pg">%s<div class="kpis k5">%s</div><div class="g2"><div class="card wide"><h3>%s · %s</h3>%s</div>%s</div><div class="g2b">%s</div></section>' % (
            head(t('stock'), pg), ''.join([kpi(t('purch'), M(x['purchases']), x['purchases'], x['purchases_prev'], False, S('purchases'), GOLD), kpi(t('stockv'), M(sv)),
                kpi(t('slow'), M(sl)), kpi(t('runout'), num(x['running_out_n'])), kpi(t('latepo'), num(x['late_po']))]),
            t('purch'), t('w8'), bar_chart(wl, [(t('purch'), S('purchases'), GOLD)]) if ser else '',
            card(t('stockv'), '<div class="dn">%s%s</div>' % (donut([(t('active'), sv - sl, SAGE), (t('slow'), sl, RED)], short(sv), t('stockv')), legend([(t('active'), sv - sl, SAGE), (t('slow'), sl, RED)], True)) if sv else '<p class="mut">%s</p>' % t('nodata')),
            card(t('runout'), hbars([(r['name'], r['days']) for r in x.get('running_out') or []], RED, False, 30) if x.get('running_out') else '<p class="mut">%s</p>' % t('nodata'))))
    # 6. human resources
    if 'hr' in dg:
        pg += 1; x = dg['hr']; sa, tot = n(x['saudi']), n(x['staff']); dp = dg.get('depts') or []
        nts = []
        if x.get('payroll'): nts.append('%s: %s — %s' % (t('payroll'), PAY.get(x['payroll']['status'], ('', ''))[L], M(x['payroll']['net'] or 0)))
        if x.get('attrition_high'): nts.append('%s: %d' % (t('attr'), x['attrition_high']))
        xp = x.get('expat') or {}
        if xp.get('non_saudi'): nts.append(('غير السعوديين %d · إقامات ورخص تنتهي خلال 30 يوما %d · خارج المملكة %d · نقل كفالة جارٍ %d', 'Non-Saudis %d · iqamas / permits expiring in 30 days %d · abroad %d · transfers open %d')[L] % (xp['non_saudi'], xp.get('iqama_30') or 0, xp.get('abroad') or 0, xp.get('transfers') or 0))
        if n(xp.get('renewals_12m')): nts.append('%s: %s' % (('تجديد الإقامات ورخص العمل خلال 12 شهرا', 'Iqama and permit renewals in 12 months')[L], M(xp['renewals_12m'])))
        mixp = [(t('saudi'), sa, SAGE), (t('nonsaudi'), tot - sa, BLUE)]
        pages.append('<section class="pg">%s<div class="kpis k6">%s</div><div class="g2"><div class="card wide"><h3>%s</h3>%s</div>%s</div><div class="g2b">%s%s</div></section>' % (
            head(t('hr'), pg), ''.join([kpi(t('staff'), num(tot)), kpi(t('saudi'), '%d%%' % round(100 * sa / tot) if tot else '—'), kpi(t('present'), num(c['present_days']), c['present_days'], p['present_days'], True, S('present')),
                kpi(t('latea'), num(c['late']), c['late'], p['late'], False, S('late'), RED), kpi(t('leave'), num(c['on_leave'])), kpi(t('open'), num(x['openings']))]),
            t('bydept'), _dept_bars(dp, L) if dp else '<p class="mut">%s</p>' % t('nodata'),
            card(t('mix'), '<div class="dn">%s%s</div>' % (donut(mixp, '%d%%' % round(100 * sa / tot) if tot else '—', t('saudi')), legend(mixp)) if tot else '<p class="mut">%s</p>' % t('nodata')),
            card(t('attend') + ' · ' + t('w8'), line_chart(wl, [(t('present'), S('present'), SAGE), (t('latea'), S('late'), RED)], h=200) if ser else ''),
            notes(nts)))
    # 7. projects
    if 'proj' in dg:
        pg += 1; x = dg['proj']; pj = dg.get('projects') or []
        pages.append('<section class="pg">%s<div class="kpis k4">%s</div><div class="g2"><div class="card wide"><h3>%s</h3>%s</div>%s</div></section>' % (
            head(t('proj'), pg), ''.join([kpi(t('active'), num(x['active'])), kpi(t('hours'), num(x['hours']), x['hours'], x['hours_prev'], True, S('hours')),
                kpi(('متوقع تأخرها', 'Likely late')[L], num(x['late']), neg=x['late'] > 0), kpi(('تجاوز الميزانية', 'Over budget')[L], num(x['over']), neg=x['over'] > 0)]),
            t('projects'), ''.join('<div class="pj"><span class="l">%s</span><span class="t"><i class="pl" style="width:%s%%"></i><i class="ac" style="width:%s%%"></i></span><b>%s%%</b></div>' % (
                e(r['name']), n(r.get('planned')), n(r.get('actual')), num(r.get('actual'))) for r in pj) + '<div class="lg2"><span><i style="background:%s"></i>%s</span><span><i style="background:%s"></i>%s</span></div>' % (BLUE, t('actual'), LINE, t('planned')) if pj else '<p class="mut">%s</p>' % t('nodata'),
            card(t('hours') + ' · ' + t('w8'), bar_chart(wl, [(t('hours'), S('hours'), SAGE)], h=220) if ser else '')))
    # 8. attention and forecasts
    pg += 1
    pages.append('<section class="pg last">%s<div class="g2c">%s%s</div><p class="disc">%s</p></section>' % (
        head(t('att'), pg), card(t('att'), _att_list(dg, L, 20, alerts=False) or '<p class="mut">%s</p>' % t('nothing'), 'attn'),
        card(t('forecast'), ''.join('<p>🔮 %s</p>' % e(a[('ar', 'en')[L]]) for a in dg.get('alerts') or []) or '<p class="mut">%s</p>' % t('nothing'), 'fc'), t('disc')))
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
.pg{width:297mm;height:210mm;padding:10mm 12mm 12mm;page-break-after:always;position:relative;overflow:hidden;display:flex;flex-direction:column;gap:5mm}.pg.last{page-break-after:auto}
.hd{display:flex;align-items:center;gap:12px;background:#142039;color:#fff;border-radius:14px;padding:9px 16px;border-bottom:3px solid #C9B27B}
.hl{display:flex;align-items:center;gap:10px}.hl img{width:32px;height:32px;border-radius:8px}.hl b{display:block;font-size:12.5pt}.hl span{font-size:8.5pt;color:#cbd2dc}
.hs{margin-inline-start:auto;color:#C9B27B;font-weight:700;font-size:14pt}.hp{background:#C9B27B;color:#142039;border-radius:8px;padding:2px 9px;font-weight:700;font-size:10pt}
.kpis{display:grid;gap:4mm}.k6{grid-template-columns:repeat(6,minmax(0,1fr))}.k5{grid-template-columns:repeat(5,minmax(0,1fr))}.k4{grid-template-columns:repeat(4,minmax(0,1fr))}.k3{grid-template-columns:repeat(3,minmax(0,1fr))}.k2{grid-template-columns:repeat(2,minmax(0,1fr))}.k1{grid-template-columns:1fr}
.kpi{border:1px solid #E6E8EC;border-radius:12px;padding:9px 12px;background:#fff;border-top:3px solid #217FE1}
.kl{color:#6B7280;font-size:8.8pt}.kv{font-size:13.5pt;font-weight:700;color:#142039;margin:3px 0 2px;white-space:nowrap}.kv.neg,.kv .neg{color:#C62828}
.kf{display:flex;align-items:center;justify-content:space-between;gap:6px;min-height:30px}.kf small{display:none}.kf .sp{flex:none}
.chip{font-size:8.5pt;font-weight:700;border-radius:6px;padding:1px 6px;white-space:nowrap}
.g2{display:grid;grid-template-columns:minmax(0,2fr) minmax(0,1fr);gap:4mm;flex:1.15;min-height:0}.g2b{display:grid;grid-template-columns:repeat(auto-fit,minmax(0,1fr));gap:4mm;flex:1;min-height:0}.g2c{display:grid;grid-template-columns:1fr 1fr;gap:5mm;flex:1}
.card{border:1px solid #E6E8EC;border-radius:12px;padding:10px 14px;background:#fff;overflow:hidden;min-height:0;display:flex;flex-direction:column}.card>svg{flex:1;min-height:0;width:100%%;height:100%%}.card .dn svg{flex:none}.card h3{font-size:10.5pt;margin:0 0 6px;color:#142039}
.card.sum{background:#142039;color:#fff;border-color:#142039}.card.sum h3{color:#C9B27B}.card.sum p{margin:5px 0;font-size:10pt;line-height:1.55}
.card.attn{background:#FBF8F1;border-color:#EADFC3}.card.attn h3{color:#8A6D1F}.card.attn p,.card.fc p,.notes p{margin:5px 0;font-size:9.8pt}
.notes{background:#F7F9FC}.dot{display:inline-block;width:7px;height:7px;border-radius:50%%;background:#C9B27B;margin-inline-end:7px}
.ax{font:10px Inter,'IBM Plex Sans Arabic',Arial,sans-serif;fill:#8B93A1}.dc{font:700 15px Inter,Arial,sans-serif;fill:#142039}.ds{font:9px 'IBM Plex Sans Arabic',Arial,sans-serif;fill:#6B7280}
.lg2{display:flex;gap:14px;font-size:8.5pt;color:#6B7280;margin-top:2px}.lg2 i{display:inline-block;width:10px;height:10px;border-radius:3px;margin-inline-end:5px;vertical-align:-1px}
.dn{display:flex;align-items:center;gap:10px}.lgd{flex:1;min-width:0;font-size:8.3pt}.lgd div{display:flex;align-items:center;gap:6px;margin:4px 0}.lgd i{width:9px;height:9px;border-radius:3px;flex:none}.lgd span{flex:1;min-width:0;color:#374151;overflow:hidden;white-space:nowrap;text-overflow:ellipsis}.lgd em{color:#9CA3AF;font-style:normal;font-size:8pt}
.hb .r,.pj{display:grid;grid-template-columns:34%% 1fr auto;align-items:center;gap:8px;margin:5px 0;font-size:9pt}.hb .l,.pj .l{overflow:hidden;white-space:nowrap;text-overflow:ellipsis;color:#374151}
.hb .t,.pj .t{height:10px;background:#F1F3F6;border-radius:5px;overflow:hidden;display:flex;position:relative}.hb .t i{height:100%%;display:block}.hb b,.pj b{font-size:8.8pt;color:#142039;white-space:nowrap}
.pj .t i{position:absolute;inset-inline-start:0;top:0;height:100%%;border-radius:5px}.pj .pl{background:#E6E8EC}.pj .ac{background:#217FE1}
.m{white-space:nowrap;unicode-bidi:isolate;direction:ltr;display:inline-block}.mut{color:#9CA3AF}.disc{color:#9CA3AF;font-size:8.5pt;margin:0}
.cover{background:#142039;color:#fff;padding:0}.cv{height:100%%;display:flex;flex-direction:column;justify-content:center;padding:0 22mm;background:linear-gradient(135deg,#142039 0%%,#1d2d4f 100%%);position:relative}
.cv:before{content:'';position:absolute;inset-inline-end:-40mm;top:-40mm;width:150mm;height:150mm;border-radius:50%%;border:18mm solid rgba(201,178,123,.10)}
.cv img{width:22mm;height:22mm;border-radius:5mm;margin-bottom:6mm}.brand{color:#C9B27B;font-weight:700;letter-spacing:.5px}
.cv h1{font-size:30pt;margin:3mm 0 2mm;color:#fff}.cv h2{font-size:18pt;margin:0;color:#C9B27B}.cw{margin-top:3mm;color:#cbd2dc;font-size:12pt}
.toc{margin-top:12mm;display:grid;grid-template-columns:repeat(2,minmax(0,70mm));gap:2mm 10mm;font-size:10.5pt}.toc b{grid-column:1/-1;color:#C9B27B;margin-bottom:2mm}.toc span{color:#C9B27B;margin-inline-end:8px;font-family:Inter,Arial,sans-serif}
.gen{position:absolute;bottom:12mm;color:#8a95a8;font-size:9pt}""" % {
        'sar': sar_font, 'body': "'IBM Plex Sans Arabic','Inter',Tahoma,sans-serif" if rtl else "'Inter','IBM Plex Sans Arabic',Arial,sans-serif",
        'head': "'Noto Kufi Arabic','IBM Plex Sans Arabic',sans-serif" if rtl else "'Plus Jakarta Sans','Inter','Noto Kufi Arabic',sans-serif"}
    return ('<!doctype html><html lang="%s" dir="%s"><head><meta charset="utf-8">'
            '<link href="https://fonts.googleapis.com/css2?family=IBM+Plex+Sans+Arabic:wght@400;600;700&family=Noto+Kufi+Arabic:wght@600;700&family=Inter:wght@400;600;700&family=Plus+Jakarta+Sans:wght@700&display=block" rel="stylesheet">'
            '<style>%s</style></head><body>%s</body></html>') % ('ar' if rtl else 'en', 'rtl' if rtl else 'ltr', css, body)
