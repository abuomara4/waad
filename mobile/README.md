# تطبيق وعد في المتاجر: دليل خطوة بخطوة

كل الملفات جاهزة هنا، وتنتظر **الدومين الخاص** (المخطط له في ديسمبر 2026). التطبيق نفسه هو نظام وعد على الويب داخل غلاف رسمي:
أي تحديث ننشره للنظام يظهر في التطبيقين تلقائيا، دون إعادة رفع للمتجر (إلا إذا تغيّر الغلاف نفسه).

| المجلد | ما فيه |
|---|---|
| `android/` | إعدادات تطبيق أندرويد (Trusted Web Activity عبر أداة Bubblewrap من Google) وملف إثبات الملكية |
| `ios/` | إعدادات تطبيق الآيفون (Capacitor) وصفحة «لا يوجد اتصال» |
| `store/` | الأيقونات وصورة العرض ولقطات الشاشة ونصوص المتجرين (`listing.md`) |
| `setup.py` | يملأ الملفات بالدومين بأمر واحد |

معرّف التطبيق الافتراضي `sa.waad.app` — **لا يمكن تغييره بعد أول رفع**، فقرره قبل البدء.

---

## الخطوة 0: بعد ربط الدومين
1. اربط الدومين بـ GitHub Pages (Settings → Pages → Custom domain) وتأكد أن النظام يفتح على `https://DOMAIN/site/app/`.
2. حدّث روابط الموقع والنظام للدومين (مهمة منفصلة تُذكر في ذاكرة المشروع).
3. شغّل:
   ```
   python3 mobile/setup.py --domain DOMAIN
   ```
   إذا صار النظام على `https://DOMAIN/app/` بدل `/site/app/` أضف `--app-path /app/` لكل أوامر `setup.py`.

## الخطوة 1: Google Play (أندرويد)
**المطلوب منك:** حساب مطوّر في Google Play Console (25 دولارا مرة واحدة)، و Node.js و Java 17 على جهازك.

1. ثبّت الأداة: `npm i -g @bubblewrap/cli` ثم في مجلد `mobile/android`:
   ```
   bubblewrap init --manifest https://DOMAIN/site/app/manifest.webmanifest
   ```
   عند الأسئلة استخدم القيم من `twa-manifest.json` الذي أنشأه `setup.py` (أو انسخه فوق الملف الذي تنشئه الأداة).
   الأداة تطلب إنشاء **مفتاح توقيع** (`waad-upload.keystore`): احفظه وكلمة مروره في مكان آمن خارج المستودع — **لا ترفعه إلى GitHub أبدا**، وبدونه لا تستطيع تحديث التطبيق.
2. `bubblewrap build` ← ينتج `app-release-bundle.aab`.
3. في Play Console: أنشئ تطبيقا، فعّل «Play App Signing»، وارفع الملف في «الاختبار الداخلي» أولا.
4. من Play Console → App integrity انسخ **SHA-256 certificate fingerprint** لمفتاح التوقيع الذي تستخدمه Google، ثم:
   ```
   python3 mobile/setup.py --domain DOMAIN --sha256 AB:CD:...
   ```
   هذا ينشئ `.well-known/assetlinks.json` في جذر المستودع و `.nojekyll`. ارفعهما (commit + push) وتأكد أن `https://DOMAIN/.well-known/assetlinks.json` يفتح.
   بدون هذا الملف يظهر شريط المتصفح أعلى التطبيق.
5. أكمل صفحة المتجر من `store/listing.md` والصور من `store/`، واملأ «أمان البيانات»، ثم أرسل للمراجعة.

## الخطوة 2: App Store (آيفون)
**المطلوب منك:** حساب Apple Developer (99 دولارا سنويا؛ للمنشأة يحتاج رقم D-U-N-S)، و Xcode و Node.js على جهازك الماك.

1. ابنِ التطبيق بأمر واحد (يبني في `~/waad-ios` خارج سطح المكتب، لأن ملفات iCloud تعطل Xcode):
   ```
   bash mobile/ios/build.sh                                   # النظام الحالي على GitHub Pages
   bash mobile/ios/build.sh --domain waad.sa --app-path /app/ # بعد الدومين الخاص
   bash mobile/ios/build.sh --sim                             # ويبنيه للمحاكي أيضا
   ```
   يضبط كل مرة: رابط النظام واسم التطبيق (`ios/capacitor.config.template.json`)، وأقل إصدار iOS 15، ونصوص الصلاحيات
   (`ios/permissions.json`: الكاميرا والميكروفون والموقع وبصمة الوجه والصور)، والأيقونة، وشاشة البداية بالشعار (`ios/resources/`).
   لا تعدّل هذه الأشياء يدويا في Xcode: Capacitor يعيد توليد المشروع وتضيع.
2. افتحه في Xcode: `cd ~/waad-ios && npx cap open ios`، واختر فريقك (Signing & Capabilities).
3. Product → Archive ← Distribute → App Store Connect، ثم أكمل الصفحة من `store/listing.md` ولقطات `store/iphone/`.

**مزايا الجوال الأصلية (جاهزة):** Apple قد ترفض تطبيقا يعرض موقعا فقط (الإرشاد 4.2)، لذلك التطبيق يستخدم مزايا الجوال نفسه:
- **الكاميرا** (`@capacitor/camera`): صورة الحضور بكاميرا الجوال الأمامية، بلا شرط «ضغطة مباشرة» الذي يمنع فتح الكاميرا من المتصفح.
- **بصمة الوجه / الإصبع** (`@capgo/capacitor-native-biometric`): قفل محلي لجلسة محفوظة (bio.js)، لا تصل البصمة لوعد.
- **إشعارات الجوال** (`@capacitor/push-notifications`): التطبيق يسجّل رقم جهازه (`push_device_register`، 0174)، ووظيفة التنبيهات ترسل له نفس تنبيهات المتصفح.
  تعمل بعد إضافة المفاتيح في أسرار GitHub (Settings → Secrets → Actions):
  - آيفون: `APNS_KEY_P8` (محتوى ملف .p8 من Apple Developer → Keys → Apple Push Notifications service)، `APNS_KEY_ID`، `APNS_TEAM_ID`، و`APNS_ENV=sandbox` أثناء التجربة فقط.
    وفي Xcode: Signing & Capabilities → «+ Capability» → Push Notifications.
  - أندرويد: `FCM_SERVICE_ACCOUNT` (ملف JSON لحساب خدمة من مشروع Firebase)، وملف `google-services.json` في `android/app/`.
- **حفظ النظام على الجوال:** نطاق النظام معرّف كنطاق التطبيق (`WKAppBoundDomains`)، فيحفظ النظام بعد أول فتح ويفتح أسرع.

## ملاحظات
- **الأيقونة:** مولّدة من شعار وعد الموجود في النظام (عرضه 280 بكسل)، فتكبيرها لـ 1024 يفقدها بعض الحدة. للمتاجر يُفضّل أن ترسل لي الشعار بجودة عالية (SVG أو PNG بعرض 2000 بكسل) وأعيد توليد الصور.
- **حذف الحساب:** المتجران يشترطان طريقة لطلب حذف الحساب من داخل التطبيق أو برابط؛ المتاح حاليا عبر «الدعم الفني» للمالك والموارد البشرية للموظف (مذكور في `store/listing.md`).
- **الأسعار:** على الآيفون لا يُعرض داخل التطبيق رابط شراء أو سعر حتى لا يُرفض؛ شريط «اشترك الآن» في النظام يجب إخفاؤه داخل غلاف الآيفون (ضمن مهمة مزايا الجوال أعلاه).

## المكالمات مع مكاتب المحاماة داخل التطبيق (2026-12-11)
- **آيفون:** يحتاج نص صلاحية الميكروفون والكاميرا (`ios/permissions.json`، مضاف)، ويطلبهما iOS أول مكالمة. المكالمة تعمل في WKWebView من iOS 14.3، والحد الأدنى للتطبيق iOS 15.
- **أندرويد:** التطبيق يعمل عبر Chrome (Trusted Web Activity)، فيطلب Chrome الكاميرا والميكروفون بنفسه أول مكالمة، ولا يحتاج الغلاف أي تعديل.
- لا تحتاج المكالمات إعادة رفع للمتجر بعد الرفع الأول: الشاشة نفسها من النظام على الويب.
