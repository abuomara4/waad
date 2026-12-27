"""«وعد حسب القطاع»: one page per sector + a hub (industries.html), rendered into the shared layout by site/build.py.
Every feature named here exists in the system; keep it that way (no promises of integrations Waad does not have).
pages() returns (page key, output file, title, description, body) like knowledge.pages()."""
from html import escape as E

def T(ar, en):
    return '<span class="ar">%s</span><span class="en">%s</span>' % (E(ar), E(en))

SECTORS = [
  ('contracting', 'المقاولات والمشاريع', 'Contracting and projects',
   'عمالة كبيرة في مواقع متعددة، ووثائق وإقامات تنتهي، ومشاريع تحتاج تكاليف دقيقة.',
   'Large crews across several sites, documents and iqamas that expire, and projects that need accurate costs.',
   [('إقامات وجوازات وتأشيرات تنتهي دون أن ينتبه أحد', 'Iqamas, passports and visas expiring unnoticed'),
    ('الحضور في مواقع بعيدة عن المكتب', 'Attendance at sites far from the office'),
    ('تكلفة كل مشروع غير واضحة', 'Unclear cost per project'),
    ('العهد والمعدات مع العمال', 'Custody and equipment held by workers')],
   [('تنبيهات انتهاء الإقامات والجوازات والعقود ووثائق المنشأة والسيارات', 'Expiry alerts for iqamas, passports, contracts, company documents and vehicles'),
    ('الحضور من جوال العامل بالموقع الجغرافي، وجدول الورديات', 'Attendance from the worker’s phone by location, and shift rosters'),
    ('المشاريع وجداول الوقت وتكلفة كل مشروع، ومراكز التكلفة', 'Projects, timesheets and the cost of each project, with cost centers'),
    ('جدول الكميات والمستخلصات ومحتجز الضمان والدفعة المقدمة وأوامر التغيير', 'Bills of quantities, progress claims, retention, down payments and change orders'),
    ('خطابات الضمان بغطائها وتنبيهات انتهائها، مرتبطة بالمشروع', 'Letters of guarantee with their margin and expiry alerts, linked to the project'),
    ('مقاولو الباطن ومستخلصاتهم ومحتجزهم، تُنشأ فواتيرهم على مركز تكلفة المشروع', 'Subcontractors, their claims and retention, with their bills on the project\'s cost centre'),
    ('التقرير اليومي للموقع وطلبات المواد وساعات المعدات وطلبات الاستيضاح ومحاضر الاجتماعات', 'The daily site report, material requests, equipment hours, RFIs and meeting minutes'),
    ('المسار الحرج للمهام، وقائمة الملاحظات وفترة ضمان العيوب، وقوالب المشاريع', 'The critical path of the tasks, the snag list and defects period, and project templates'),
    ('سكن العمال، وعمال اليومية بأجر أسبوعي (المادة 90)', 'Workers\' housing, and daily workers paid weekly (Art. 90)'),
    ('العهد بتوقيع إلكتروني، والعهد النقدية لكل موقع', 'Custody signed electronically, and petty cash per site'),
    ('العمل الإضافي حسب المادة 107، ولائحة المخالفات والجزاءات', 'Overtime per Art. 107, and the work rules for penalties'),
    ('نطاقات وحماية الأجور والتأمينات الاجتماعية في صفحة الامتثال', 'Nitaqat, wage protection and GOSI on the compliance page'),
    ('طلبات الشراء وأوامر الشراء والمطابقة الثلاثية، والمخزون لكل مستودع', 'Purchase requests, orders and three-way matching, and stock per warehouse'),
    ('تأجير المعدات باليوم دون تعارض الحجوزات، وفاتورة عند الإرجاع', 'Equipment rental by the day without clashing bookings, and an invoice on return'),
    ('بوابة المشروع للعميل: يتابع التقدم والمراحل والمستخلصات برابط خاص دون التكاليف', 'A project portal: the client follows progress, milestones and claims through a private link, never the costs'),
    ('كشك حضور على جهاز لوحي في الموقع برقم العامل ورمزه السري', 'An attendance kiosk on a tablet at the site, by the worker\'s number and PIN')]),
  ('retail', 'التجزئة والمتاجر', 'Retail and shops',
   'نقاط بيع وفروع ومخزون يتحرك كل يوم، وفواتير مبسطة لزاتكا، وموظفون بورديات.',
   'Points of sale, branches and stock that moves every day, simplified ZATCA invoices and staff on shifts.',
   [('المخزون لا يطابق الواقع', 'Stock that does not match reality'),
    ('نفاد الأصناف المهمة', 'Key items running out'),
    ('الفوترة الإلكترونية للمبيعات اليومية', 'E-invoicing for daily sales'),
    ('ورديات الموظفين وحضورهم', 'Staff shifts and attendance')],
   [('نقطة البيع بفاتورة مبسطة ورمز QR، والربط مع منصة «فاتورة»', 'Point of sale with simplified invoices and QR, linked with Fatoora'),
    ('العروض والكوبونات في نقطة البيع، والأصناف بمقاساتها وألوانها لكل منها باركود ومخزون', 'Promotions and coupons at the till, and items in sizes and colours, each with its own barcode and stock'),
    ('عدة مستودعات وفروع، والتحويل بينها، والجرد', 'Several warehouses and branches, transfers between them, and stock counts'),
    ('حد إعادة الطلب وتنبيه النقص، والأرقام التسلسلية والدفعات وتواريخ الانتهاء', 'Reorder points and shortage alerts, serial numbers, batches and expiry dates'),
    ('المبيعات والمرتجعات والإشعارات الدائنة، وأعمار ديون العملاء', 'Sales, returns and credit notes, and receivables ageing'),
    ('جدول الورديات والحضور من الجوال', 'Shift rosters and attendance from the phone'),
    ('القوائم المالية والإقرار الضريبي من نفس النظام', 'Financial statements and the VAT return from the same system'),
    ('متجر إلكتروني بسيط يعرض أصنافك ويستقبل الطلبات، وزر محادثة لموقعك', 'A simple online store that shows your items and takes orders, and a chat button for your website'),
    ('المنتجات المجمّعة (طقم هدايا من عدة أصناف) تُجمّع عند البيع بتكلفة مكوناتها', 'Kits (a gift set of several items) assembled when sold, at the cost of their parts'),
    ('مواقع التخزين داخل المستودع وقوائم تجهيز الطلبات', 'Bins inside the warehouse and order pick lists')]),
  ('restaurants', 'المطاعم والمقاهي', 'Restaurants and cafés',
   'ورديات طويلة، وشهادات صحية تنتهي، ومواد غذائية لها تاريخ صلاحية، ومبيعات سريعة.',
   'Long shifts, health certificates that expire, food with expiry dates and fast sales.',
   [('الشهادات الصحية للعاملين تنتهي', 'Staff health certificates expiring'),
    ('تنظيم الورديات والإجازات', 'Organising shifts and leave'),
    ('هدر المواد بسبب الصلاحية', 'Waste from expired stock'),
    ('الرواتب والعمل الإضافي بدقة', 'Accurate payroll and overtime')],
   [('الشهادة الصحية كمستند للموظف مع تنبيه قبل انتهائها', 'The health certificate as an employee document with an alert before it expires'),
    ('جدول الورديات، والحضور بالموقع، وتقويم الإجازات', 'Shift rosters, attendance by location and a leave calendar'),
    ('تواريخ انتهاء المخزون وتنبيهاتها، وإعادة الطلب', 'Stock expiry dates with alerts, and reordering'),
    ('نقطة البيع والفاتورة المبسطة لزاتكا', 'Point of sale and the simplified ZATCA invoice'),
    ('وضع المطعم: الطاولات والإضافات (الحجم، بدون بصل…) وإرسال الطلب لشاشة المطبخ ثم الدفع', 'Restaurant mode: tables, add-ons (size, no onion…), orders sent to the kitchen screen, then payment'),
    ('العروض والكوبونات على الأصناف أو التصنيف لفترة محددة', 'Promotions and coupons on items or a category for a set period'),
    ('مسير الرواتب بالعمل الإضافي والغياب والتأمينات وملف حماية الأجور', 'Payroll with overtime, absence, GOSI and the wage protection file'),
    ('المشتريات من الموردين واعتماد فواتيرهم', 'Purchasing from suppliers and approving their invoices'),
    ('كشك حضور عند المدخل للموظفين بالرقم والرمز السري', 'An attendance kiosk at the entrance for staff, by number and PIN')]),
  ('services', 'الخدمات والمكاتب المهنية', 'Services and professional firms',
   'مشاريع للعملاء، وساعات عمل تفوتر، وعقود وتوقيعات، وفريق يحتاج تقييما وتطويرا.',
   'Client projects, billable hours, contracts and signatures, and a team that needs reviews and growth.',
   [('معرفة ربحية كل عميل ومشروع', 'Knowing the profit of each client and project'),
    ('الفواتير الدورية والمتابعة', 'Recurring invoices and follow-up'),
    ('العروض والعقود والتوقيع', 'Quotes, contracts and signatures'),
    ('تقييم الأداء والتدريب', 'Performance reviews and training')],
   [('المشاريع وجداول الوقت وتكلفة كل مشروع', 'Projects, timesheets and the cost of each project'),
    ('عروض الأسعار والفواتير المتكررة وإرسالها للعميل، وبوابة العميل برابط خاص', 'Quotes and recurring invoices sent to the client, and a private client portal'),
    ('التوقيع الإلكتروني للعقود والمستندات', 'E-signature for contracts and documents'),
    ('إدارة العملاء المحتملين والفرص (CRM) والحملات', 'Leads, opportunities (CRM) and campaigns'),
    ('تقييم الأداء بالأهداف والنتائج الرئيسية (OKRs) و360 درجة، وخطة التدريب', 'Performance reviews with OKRs and 360 feedback, and a training plan'),
    ('المحاسبة الكاملة ومراكز التكلفة والموازنات', 'Full accounting, cost centers and budgets'),
    ('الخدمة الميدانية: جدولة زيارات الفنيين وإنهاؤها بتوقيع العميل من الجوال', 'Field service: schedule technicians\' visits and close them with the customer\'s signature on the phone'),
    ('بريد الدعم يحوّل رسائل العملاء إلى تذاكر بوقت رد مستهدف، ومحادثة الموقع', 'The support mailbox turns customer e-mails into tickets with a target response time, and website chat'),
    ('منشئ الطلبات للنماذج الخاصة بمكتبك', 'The request builder for your firm\'s own forms')]),
  ('trading', 'التجارة والتوزيع', 'Trading and distribution',
   'موردون وعملاء كثيرون، ومستودعات، وتوصيل، وذمم مدينة ودائنة تحتاج متابعة يومية.',
   'Many suppliers and customers, warehouses, deliveries, and receivables and payables to follow daily.',
   [('متابعة ديون العملاء والموردين', 'Following customer and supplier balances'),
    ('مطابقة المشتريات مع الاستلام والفواتير', 'Matching purchases with receipts and invoices'),
    ('حركة المخزون بين المستودعات', 'Stock moving between warehouses'),
    ('الفوترة الإلكترونية للعملاء المسجلين في الضريبة', 'E-invoicing for VAT-registered customers')],
   [('فواتير ضريبية بالعنوان الوطني والربط مع «فاتورة» (المرحلة الثانية)', 'Tax invoices with the national address, linked with Fatoora (phase two)'),
    ('أوامر البيع وإشعارات التسليم، والمرتجعات', 'Sales orders, delivery notes and returns'),
    ('أوامر الشراء والاستلام وفواتير الموردين الواردة والمطابقة الثلاثية', 'Purchase orders, receipts, incoming supplier invoices and three-way matching'),
    ('عدة مستودعات والتحويلات والجرد وحد إعادة الطلب', 'Several warehouses, transfers, counts and reorder points'),
    ('كشوف حساب العملاء والموردين وأعمار الديون والشيكات', 'Customer and supplier statements, ageing and cheques'),
    ('لوحة الإنفاق وتصدير القيود لمحاسبك', 'The spend overview and journal export for your accountant'),
    ('اتفاقيات الشراء الإطارية بأسعار متفق عليها تُعبأ في أوامر الشراء', 'Purchase framework agreements with agreed prices filled in purchase orders'),
    ('مواقع التخزين وقوائم التجهيز والتغليف لأوامر البيع', 'Warehouse bins and pick and pack lists for sales orders'),
    ('الربط البرمجي يضيف العملاء وأوامر البيع من متجرك أو نظامك الآخر', 'The API adds customers and sales orders from your shop or other system')]),
]

def cta():
    return ('<section><div class="wrap"><div class="band"><div><h2>' + T('شاهد «وعد» قبل أن تقرر', 'See Waad before you decide') + '</h2><p>' +
            T('نعرض لك النظام مباشرة على ما تحتاجه منشأتك، ثم تجربه مجانا ببياناتك الفعلية دون بطاقة دفع.', 'We show you the system live for what your company needs, then you try it free with your own data, no payment card.') + '</p></div>'
            '<div class="cta"><a class="btn gold" href="request.html">' + T('اطلب عرضا توضيحيا', 'Request a demo') + '</a>'
            '<a class="btn ghost" href="pricing.html#which">' + T('أي باقة تناسبني؟', 'Which plan fits me?') + '</a>'
            '<p class="rvnote">' + T('نراجع طلبك ونتواصل خلال يوم عمل', 'We review your request and contact you within one business day') + '</p></div></div></div></section>')

def lil(ar):   # «لـ» + «ال» = «لل»: للمقاولات
    return 'ل' + ar[1:] if ar.startswith('ال') else 'ل' + ar

def page(s):
    k, ar, en, iar, ien, pains, feats = s
    return ('<div class="phero"><div class="wrap"><a class="small kn-crumb" href="industries.html">' + T('وعد حسب القطاع', 'Waad by sector') + '</a><h1>' + T('وعد ' + lil(ar), 'Waad for ' + en.lower()) + '</h1><p>' + T(iar, ien) + '</p></div></div>'
            '<section><div class="wrap"><div class="grid g2">'
            '<div class="card"><h3>' + T('التحديات المعتادة', 'Usual challenges') + '</h3><ul>' + ''.join('<li>' + T(a, b) + '</li>' for a, b in pains) + '</ul></div>'
            '<div class="card"><h3>' + T('كيف يساعدك وعد', 'How Waad helps') + '</h3><ul>' + ''.join('<li>' + T(a, b) + '</li>' for a, b in feats) + '</ul></div>'
            '</div><p class="small" style="margin-top:14px">' + T('كل ما سبق في نظام واحد بالعربي والإنجليزي، على الجوال والكمبيوتر، ووفق نظام العمل السعودي.', 'All of it in one system, in Arabic and English, on phone and computer, following the Saudi Labor Law.') +
            ' <a href="modules.html">' + T('تفاصيل الأقسام', 'Module details') + '</a></p></div></section>' + cta())

def hub():
    cards = ''.join('<a class="card mini" href="industry-%s.html" style="text-decoration:none;color:inherit"><h3>%s</h3><p class="small">%s</p></a>' % (s[0], T(s[1], s[2]), T(s[3], s[4])) for s in SECTORS)
    return ('<div class="phero"><div class="wrap"><h1>' + T('وعد حسب القطاع', 'Waad by sector') + '</h1><p>' + T('كيف يخدم وعد منشأتك حسب نشاطها: نفس النظام، بما يهم قطاعك أولا.', 'How Waad serves your company by its activity: the same system, with what matters to your sector first.') + '</p></div></div>'
            '<section><div class="wrap"><div class="grid g3">' + cards + '<a class="card mini" href="contact.html" style="text-decoration:none;color:inherit"><h3>' + T('قطاع آخر؟', 'Another sector?') + '</h3><p class="small">' + T('اطلب تهيئة وعد لنشاطك، ونوضح لك ما يناسبه من أقسام النظام.', 'Ask us to set Waad up for your activity, and we will show you which parts fit it.') + '</p></a></div></div></section>' + cta())

def pages():
    out = [('industries', 'industries.html', 'وعد حسب القطاع | وعد', 'كيف يخدم وعد المقاولات والتجزئة والمطاعم والخدمات والتجارة: الموارد البشرية والمحاسبة والمخزون في نظام واحد.', hub())]
    for s in SECTORS:
        out.append(('industry', 'industry-%s.html' % s[0], 'وعد %s | وعد' % lil(s[1]), s[3] + ' ' + 'وعد يجمع الموارد البشرية والمحاسبة والمخزون في نظام واحد.', page(s)))
    return out
