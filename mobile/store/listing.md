# نصوص المتاجر: Google Play و App Store

## الاسم (30 حرفا كحد أقصى)
- عربي: وعد: الموارد البشرية والمالية
- English: Waad: HR & Finance

## الوصف القصير (Google Play، 80 حرفا)
- عربي: الموارد البشرية والرواتب والمالية لمنشأتك وفق الأنظمة السعودية، بالعربي والإنجليزي.
- English: HR, payroll and finance for Saudi companies, in Arabic and English.

## العنوان الفرعي (App Store، 30 حرفا)
- عربي: منشأتك كاملة في نظام واحد
- English: Your company in one system

## الوصف الكامل
### عربي
وعد نظام سعودي يجمع إدارة منشأتك في مكان واحد، من التوظيف إلى الحسابات، ومحسوب وفق نظام العمل والأنظمة السعودية.

للموظف:
• الإجازات والاستئذان والسلف والطلبات من جواله، ومتابعة اعتمادها
• تسجيل الحضور والانصراف داخل موقع العمل، ويعمل بدون إنترنت ويُرسل عند عودته
• صورة عند الحضور أو جوال مسجّل واحد أو التحقق من الوجه، إذا اختارت ذلك منشأتك
• الزيارات الميدانية بالموقع والصور
• قسائم الراتب والمستندات والتوقيع الإلكتروني، وحفظها أو طباعتها من الجوال
• تنبيهات فورية بقرارات طلباته

للمدير والموارد البشرية:
• ملفات الموظفين والعقود والوثائق مع تنبيهات انتهائها
• مسير الرواتب مع التأمينات وملف حماية الأجور، يعتمده الموارد البشرية ثم المالية ثم المدير العام
• الاعتمادات حسب مسارات المنشأة
• صفحة الامتثال: حماية الأجور والتأمينات والوثائق ونطاقات في مكان واحد
• تقارير الإدارة بالإيميل من اليومي إلى السنوي، والتقرير التفاعلي، والتنبؤات بالسيولة وترك العمل والمخزون

للمالية والمبيعات:
• فواتير ضريبية بالعنوان الوطني ورمز QR، والربط مع منصة «فاتورة»
• المحاسبة والقوائم المالية والمخزون والمشتريات والمشاريع

يتطلب حسابا في وعد: ينشئه مالك المنشأة من موقعنا، ويدخل الموظفون برمز المنشأة.

### English
Waad is a Saudi system that brings your company together in one place, from hiring to accounts, built around the Saudi Labor Law and regulations.

For employees: leave, permissions, advances and requests from the phone with approval tracking; attendance inside the work site, also offline (sent when the connection returns), with a selfie, a single registered phone or a face check when the company chooses it; field visits with location and photos; payslips to save or print from the phone, documents and e-signature; instant notifications.
For managers and HR: employee files, contracts and documents with expiry alerts; payroll with GOSI and the wage protection file, approved by HR, finance and the general manager; approval routes; a compliance page; management reports by e-mail from daily to yearly, an interactive report and forecasts for cash, staff turnover and stock.
For finance and sales: tax invoices with the national address and QR code, linked with ZATCA's Fatoora; accounting, financial statements, stock, purchasing and projects.

A Waad account is required: the company owner creates it on our website, and employees sign in with the company code.

## الكلمات المفتاحية (App Store، 100 حرف)
موارد بشرية,رواتب,حضور,إجازات,موظفين,فواتير,محاسبة,مسير,HR,payroll

## التصنيف
- Google Play: Business (الأعمال)
- App Store: Business (الأعمال)، والثانوي: Finance

## روابط مطلوبة (بعد الدومين، استبدل DOMAIN)
- سياسة الخصوصية: https://DOMAIN/site/app/#/privacy
- الدعم: https://DOMAIN/site/contact.html
- الموقع: https://DOMAIN/site/

## الصور (جاهزة في هذا المجلد، من منشأة وهمية)
- أيقونة Google Play: `play-icon-512.png`
- صورة العرض في Google Play: `play-feature-1024x500.png`
- أيقونة App Store: `ios-icon-1024.png`
- لقطات الجوال لـ Google Play: `phone/ar-1..6.png` (1080×1920)، ولقطات الآيفون لـ App Store: `iphone/ar-1..6.png` (1290×2796)، من شاشات 26 ديسمبر 2026.
- لإعادة توليدها بعد أي تغيير في الشاشات: `python3 mobile/store/make_assets.py` على خادم تطوير جديد.

## «أمان البيانات» في Google Play و«خصوصية التطبيق» في Apple (مسودة، راجعها مع سياسة الخصوصية)
- البيانات المجموعة: الاسم والبريد ورقم الجوال والعنوان، وبيانات التوظيف والراتب ورقم الهوية، والصور والملفات التي يرفعها المستخدم، ورسائل الدعم، وسجل أعطال التقنية.
- الموقع الدقيق: أثناء فتح التطبيق فقط، عند تسجيل الحضور أو الزيارة الميدانية أو التسليم إذا فعّلته المنشأة. لا يُقرأ في الخلفية.
- صورة الوجه وقالبه الرقمي: فقط لمن وافق على التحقق من الوجه وفي المنشأة التي اختارته، ويُحذف القالب عند سحب الموافقة أو انتهاء الخدمة. صرّح به في المتجرين بيانات حساسة.
- معرّف الجهاز: رقم عشوائي يُحفظ أثره المشفّر لربط الحضور بجوال واحد، ورقم الجهاز للتنبيهات إذا فُعّلت.
- بصمة الجوال (Face ID وغيرها): يتحقق منها الجوال نفسه ولا تصل إلى وعد، فلا تُذكر بيانات مجموعة.
- الغرض: تشغيل الخدمة فقط. لا إعلانات ولا تتبّع ولا بيع ولا مشاركة لأغراض تسويقية. الاتصال مشفّر.
- يجب أن تطابق إجابات آبل ملف `ios/native/PrivacyInfo.xcprivacy`.

## حذف الحساب (شرط المتجرين)
- داخل التطبيق: «حسابي» ← «حذف حسابي». طلب الموظف يصل إلى مالك منشأته أو مدير النظام فيها، وطلب أحد المالكين يصل إلى مالك آخر، وطلب المالك الوحيد يصل إلى وعد. ترد المنشأة خلال 23 يوما، ثم تبقى 7 أيام للتراجع قبل التنفيذ. والشاشة تشرح ما يُحذف وما يبقى. ومن لا قائمة لديه يجد «حذف حسابي» في صفحته: منشأة تنتظر التفعيل، أو من لا منشأة له، أو المدقق الخارجي، أو محامي المكتب، ويُنفّذ بعد 7 أيام بلا موافقة أحد.
- الرابط الذي تطلبه قوقل خارج التطبيق: صفحة سياسة الخصوصية، بند «إغلاق الحساب»، وفيه البريد لمن لا يستطيع الدخول.
- المصادر: [آبل 5.1.1(v)](https://developer.apple.com/support/offering-account-deletion-in-your-app/)، [قوقل](https://support.google.com/googleplay/android-developer/answer/13327111).

## ملاحظات للمراجع (App Review)
- أعطه رمز منشأة تجريبية وحساب موظف وحساب مدير فيها بيانات وهمية. لا تكتب كلمات المرور في هذا الملف.
- Features that use the phone itself: camera (attendance photo, receipts, barcodes), Face ID unlock, saving and printing files, location while in use, offline attendance.
- The app has no sign-up and no purchase. Accounts are created by the employer. Account deletion: My account → Delete my account.
