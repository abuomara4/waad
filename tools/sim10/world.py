"""The ten invented companies (and two subsidiaries): sizes, activity, plan, shifts, people, money. No real name, number or person."""
PW = 'Sim10-Trial-27'   # every account of this throwaway world
R = dict(name='الرياض', city='الرياض', lat=24.7743, lng=46.7386); J = dict(name='جدة', city='جدة', lat=21.5433, lng=39.1728); D = dict(name='الدمام', city='الدمام', lat=26.4207, lng=50.0888)
M = dict(name='المدينة', city='المدينة المنورة', lat=24.4686, lng=39.6142); Q = dict(name='بريدة', city='بريدة', lat=26.3260, lng=43.9750)
def dep(*a): return [dict(n=n, en=en, w=w, t=t) for n, en, w, t in a]
ADM, HR, FIN = ('الإدارة العامة', 'Administration', 3, 'adm'), ('الموارد البشرية', 'Human Resources', 4, 'hr'), ('المالية', 'Finance', 4, 'fin')
SAL, STO, PUR = ('المبيعات', 'Sales', 8, 'sales'), ('المستودعات', 'Warehouses', 6, 'store'), ('المشتريات', 'Purchasing', 3, 'purch')
def sh(**w): return [dict(s=k, w=v) for k, v in w.items()]
def fin(items, cust, supp, bills, inv, gs, cost, svc, svq, goods, services, zero=0, zc=None): return dict(**({'zc': zc} if zc else {}), items=items, cust=cust, supp=supp, bills=bills, inv=inv, gs=gs, cost=cost, svc=svc, svq=svq, zero=zero, goods=goods, services=services)
C = [
 dict(k='c802', n=802, brand='رواسيان', name='شركة رواسيان للمقاولات', name_en='Rawasian Contracting', tier='enterprise', industry='contracting', saudi=.28, women=.06, branches=[R, J, D, M],
      depts=dep(ADM, HR, FIN, SAL, STO, PUR, ('المشاريع', 'Projects', 45, 'ops'), ('التنفيذ والمواقع', 'Site works', 70, 'ops'), ('المعدات والحركة', 'Equipment', 16, 'ops'), ('السلامة', 'Safety', 6, 'ops'), ('الحراسات', 'Security', 10, 'ops')),
      shifts=sh(off=30, mor=45, eve=5, nig=5, rot=12, rem=3), jobs=['مهندس موقع', 'عامل بناء', 'نجار مسلح', 'حداد', 'سائق معدات', 'مشرف موقع', 'مساح', 'حارس'], projects=28, cars=40, mfg=False,
      f=fin(150, 40, 45, 70, 60, .3, 180, 9000, 14, ['أسمنت', 'حديد تسليح', 'بلوك', 'دهان', 'كابل', 'ماسورة'], ['أعمال حفر', 'أعمال خرسانة', 'تشطيب', 'تمديدات', 'صيانة مبنى'])),
 dict(k='c400', n=400, brand='نخلانيا', name='شركة نخلانيا للتجزئة', name_en='Nakhlania Retail', tier='riyada', industry='trade', saudi=.45, women=.38, branches=[R, J, D], pos=True,
      depts=dep(ADM, HR, FIN, ('المبيعات', 'Sales', 12, 'sales'), STO, PUR, ('المعارض', 'Shops', 70, 'ops'), ('التوصيل', 'Delivery', 10, 'ops')),
      shifts=sh(off=15, mor=38, eve=35, par=10, rem=2), jobs=['بائع', 'كاشير', 'مشرف معرض', 'منسق بضاعة', 'سائق توصيل'], cars=12,
      f=fin(300, 80, 40, 60, 260, .95, 140, 300, 2, ['قميص', 'حذاء', 'حقيبة', 'ساعة', 'عطر', 'لعبة'], ['تغليف هدايا', 'توصيل', 'تعديل مقاس'])),
 dict(k='c309', n=309, brand='طهوانا', name='شركة طهوانا للمطاعم', name_en='Tahwana Restaurants', tier='enterprise', industry='food', saudi=.3, women=.2, branches=[R, J, D], pos=True,
      depts=dep(ADM, HR, FIN, SAL, STO, PUR, ('المطابخ', 'Kitchens', 50, 'ops'), ('الصالات', 'Halls', 45, 'ops')),
      shifts=sh(off=8, mor=34, eve=40, nig=12, par=6), jobs=['طاهي', 'مساعد طاهي', 'نادل', 'كاشير', 'عامل نظافة', 'مشرف فرع'], cars=6,
      f=fin(120, 40, 30, 55, 220, .85, 45, 500, 3, ['أرز', 'دجاج', 'زيت', 'خضار', 'عصير', 'خبز'], ['ضيافة مناسبة', 'توصيل طلب', 'حجز قاعة'])),
 dict(k='c293', n=293, brand='شفائين', name='مجمع شفائين الطبي', name_en='Shifaeen Clinics', tier='riyada', industry='health', saudi=.42, women=.55, branches=[R, M],
      depts=dep(ADM, HR, FIN, ('الاستقبال والمبيعات', 'Reception', 14, 'sales'), STO, PUR, ('العيادات', 'Clinics', 45, 'ops'), ('التمريض', 'Nursing', 45, 'ops'), ('المختبر', 'Laboratory', 12, 'ops')),
      shifts=sh(off=35, mor=22, eve=20, nig=13, rot=8, par=2), jobs=['طبيب عام', 'ممرض', 'فني مختبر', 'موظف استقبال', 'صيدلي'], projects=2, cars=3,
      f=fin(140, 60, 25, 45, 170, .3, 90, 900, 2, ['قفاز', 'محلول', 'شاش', 'كمامة', 'أنبوب عينة'], ['كشف عام', 'تحليل دم', 'أشعة', 'جلسة علاج', 'تنظيف أسنان'], .35, 'VATEX-SA-HEA')),
 dict(k='c210', n=210, brand='صناعيان', name='مصنع صناعيان للبلاستيك', name_en='Sinaian Plastics Factory', tier='riyada', industry='industry', saudi=.35, women=.08, branches=[R, D], mfg=True,
      depts=dep(ADM, HR, FIN, SAL, STO, PUR, ('الإنتاج', 'Production', 70, 'ops'), ('الجودة', 'Quality', 10, 'ops'), ('الصيانة', 'Maintenance', 10, 'ops')),
      shifts=sh(off=20, mor=30, eve=18, nig=7, rot=25), jobs=['مشغل آلة', 'فني جودة', 'عامل إنتاج', 'فني صيانة'], projects=2, cars=8,
      f=fin(90, 35, 20, 45, 70, .9, 260, 900, 4, ['حبيبات', 'عبوة', 'غطاء', 'كرتون', 'ملصق'], ['تشكيل قالب', 'نقل', 'طباعة'])),
 dict(k='c150', n=150, brand='قوافلان', name='شركة قوافلان للنقل', name_en='Qawaflan Logistics', tier='numow', industry='transport', saudi=.38, women=.05, branches=[R, J, D],
      depts=dep(ADM, HR, FIN, SAL, STO, PUR, ('النقل', 'Transport', 70, 'ops'), ('الفرز', 'Sorting', 20, 'ops')),
      shifts=sh(off=22, mor=40, eve=15, nig=15, par=8), jobs=['سائق شاحنة', 'عامل فرز', 'منسق رحلات', 'مشرف حركة'], cars=60,
      f=fin(40, 45, 20, 40, 90, .1, 80, 2500, 5, ['قطعة غيار', 'إطار', 'زيت محرك'], ['رحلة نقل', 'تخزين شهري', 'مناولة', 'نقل مبرد'])),
 dict(k='c100', n=100, brand='معارفيا', name='مدارس معارفيا الأهلية', name_en='Maarifia Schools', tier='numow', industry='education', saudi=.7, women=.6, branches=[R],
      depts=dep(ADM, HR, FIN, SAL, STO, PUR, ('المعلمون', 'Teachers', 70, 'ops'), ('الإشراف', 'Supervision', 10, 'ops')),
      shifts=sh(sch=80, off=15, par=5), jobs=['معلم', 'مشرف تربوي', 'مرشد طلابي', 'مراقب'], cars=8,
      f=fin(25, 70, 10, 18, 70, .1, 60, 3500, 1.5, ['كتاب', 'دفتر', 'زي مدرسي'], ['رسوم فصل', 'رسوم نقل', 'نشاط'], .5, 'VATEX-SA-EDU')),
 dict(k='c060', n=60, brand='عدلانيا', name='شركة عدلانيا للمحاماة', name_en='Adlania Law', tier='riyada', industry='services', saudi=.8, women=.4, branches=[R, J],
      depts=dep(ADM, HR, FIN, SAL, STO, PUR, ('المحامون', 'Lawyers', 55, 'ops')), shifts=sh(off=75, rem=20, par=5), jobs=['محام', 'محام متدرب', 'باحث قانوني', 'سكرتير قانوني'], projects=12, cars=1,
      f=fin(10, 40, 8, 14, 45, .02, 50, 6000, 3, ['قرطاسية', 'حبر'], ['استشارة', 'ترافع', 'صياغة عقد', 'مراجعة لائحة'])),
 dict(k='c025', n=25, brand='دقتانيا', name='مكتب دقتانيا للمحاسبة', name_en='Diqtania Accounting', tier='asas', industry='services', saudi=.7, women=.35, branches=[R],
      depts=dep(ADM, HR, FIN, SAL, ('المراجعة', 'Audit', 40, 'ops')), shifts=sh(off=85, rem=15), jobs=['محاسب', 'مراجع حسابات', 'مساعد مراجع'],
      f=fin(0, 20, 6, 10, 0, 0, 0, 3000, 2, [], ['مسك دفاتر'])),
 dict(k='c008', n=8, brand='خدمتانا', name='مؤسسة خدمتانا للخدمات', name_en='Khidmatana Services', tier='asas', industry='services', saudi=.6, women=.3, branches=[R], late=False,
      depts=dep(ADM, HR, FIN, SAL, ('الخدمات', 'Services', 10, 'ops')), shifts=sh(off=100), jobs=['فني خدمات'], f=fin(0, 8, 4, 6, 0, 0, 0, 900, 2, [], ['زيارة صيانة'])),
 dict(k='g802', n=14, group_of='c802', brand='كثيبانا', name='شركة كثيبانا للمعدات', name_en='Kathibana Equipment', tier='enterprise', industry='contracting', saudi=.4, women=.1, branches=[R],
      depts=dep(ADM, HR, FIN, SAL, ('المعدات', 'Equipment', 30, 'ops')), shifts=sh(off=60, mor=40), jobs=['سائق معدات'], f=fin(20, 10, 5, 8, 15, .4, 200, 3000, 4, ['فلتر', 'زيت'], ['تأجير معدة'])),
 dict(k='g309', n=12, group_of='c309', brand='مخبوزانا', name='شركة مخبوزانا للمخابز', name_en='Makhbozana Bakery', tier='enterprise', industry='food', saudi=.4, women=.2, branches=[R],
      depts=dep(ADM, HR, FIN, SAL, ('المخبز', 'Bakery', 30, 'ops')), shifts=sh(mor=60, eve=40), jobs=['خباز'], f=fin(20, 10, 5, 8, 15, .8, 20, 300, 4, ['دقيق', 'سكر'], ['توصيل'])),
]
for i, c in enumerate(C): c['ix'] = i + 1; c['pw'] = PW
BY = {c['k']: c for c in C}
TEN = [c['k'] for c in C if 'group_of' not in c]
