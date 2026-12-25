# الانتقال إلى نطاق وعد الخاص وبريده (دليل المالك)

كل ما يمكن تجهيزه مجانا جاهز في الكود. الباقي خطوات خارجية تحتاج حساباتك أو دفعك أو أسرارك، وهي معلَّمة بـ **(أنت فقط)**.
العناوين كلها في ملف واحد: `config/site.json`. لا تعدّلها بيدك في أي ملف آخر؛ الأمر `tools/go_live.py` يغيّرها ويعيد بناء كل شيء.

الترتيب المقترح: 1 ← 2 ← 3 (DNS) ← 4 (الأمر) ← 5 إلى 11. خطوة نقل البيانات (12) إصدار مستقل لاحق.

---

## 1. شراء النطاق (أنت فقط)

- **‎.sa أو ‎.com.sa**: السجل الرسمي هو المركز السعودي لمعلومات الشبكة (SaudiNIC) على `nic.sa`، والشراء يتم عبر أحد المسجّلين المعتمدين المذكورين فيه. الشروط (مثل السجل التجاري لـ ‎.com.sa) والأسعار تُقرأ من `nic.sa` وصفحة المسجّل نفسه، لا من هذا الدليل.
- **‎.com**: من أي مسجّل معتمد (مثل Cloudflare Registrar أو Namecheap أو GoDaddy). قارن السعر وسعر التجديد في صفحاتهم.
- اختر مسجّلا يتيح لك تعديل سجلات DNS بنفسك (A وAAAA وCNAME وTXT وMX). إن نقلت إدارة DNS إلى Cloudflare (مجانا) فاجعل سجلات GitHub «DNS only» (السحابة رمادية) حتى يصدر GitHub شهادة HTTPS.

## 2. صندوق البريد (أنت فقط)

- اختر مزوّد بريد على النطاق (مثل Google Workspace أو Microsoft 365 أو Zoho Mail). الأسعار والخطط في صفحاتهم.
- أنشئ صندوقين على الأقل: عنوان التواصل (مثلا `info@`) وعنوان الإرسال (مثلا `no-reply@` أو العنوان نفسه).
- من صفحة المساعدة لدى المزوّد خذ: **خادم SMTP** و**المنفذ** (465 أو 587) وطريقة كلمة المرور (كلمة مرور التطبيقات إن وُجدت). بعض المزوّدين يطلب تفعيل «SMTP AUTH» للصندوق أولا.
- البديل للإرسال فقط: خدمة رسائل معاملات (مثل Amazon SES أو Brevo أو Resend) بنطاقك. الشروط والأسعار في صفحاتهم.

## 3. سجلات DNS (أنت فقط، عند المسجّل أو Cloudflare)

**أ) GitHub Pages** (الموقع على `https://DOMAIN/`، النظام `/app/`، لوحة الإدارة `/admin/`):

| النوع | الاسم | القيمة |
|---|---|---|
| A | @ | 185.199.108.153 |
| A | @ | 185.199.109.153 |
| A | @ | 185.199.110.153 |
| A | @ | 185.199.111.153 |
| AAAA | @ | 2606:50c0:8000::153 |
| AAAA | @ | 2606:50c0:8001::153 |
| AAAA | @ | 2606:50c0:8002::153 |
| AAAA | @ | 2606:50c0:8003::153 |
| CNAME | www | abuomara4.github.io |
| TXT | ‎`_github-pages-challenge-abuomara4` | القيمة التي يعطيك إياها GitHub في الخطوة 6 (توثيق النطاق) |

(المصدر: توثيق GitHub «Managing a custom domain for your GitHub Pages site». راجعه إن تغيّرت القيم.)

**ب) البريد** — القيم الدقيقة يعطيك إياها مزوّد البريد في لوحة «إعداد النطاق / Domain setup»:

| السجل | الاسم | ما يكتب |
|---|---|---|
| MX | @ | خوادم البريد التي يعطيها المزوّد، بأولوياتها |
| SPF (TXT) | @ | سطر واحد فقط يبدأ بـ `v=spf1` ويضم `include:` الخاص بالمزوّد (وخدمة الإرسال إن استخدمت واحدة) وينتهي بـ `~all` |
| DKIM (TXT أو CNAME) | `اسم-المحدد._domainkey` | المفتاح الذي يولّده المزوّد (فعّله من لوحته بعد إضافة السجل) |
| DMARC (TXT) | `_dmarc` | ابدأ بـ `v=DMARC1; p=none; rua=mailto:info@DOMAIN` ثم بعد أسبوعين من التقارير السليمة غيّر `p=none` إلى `p=quarantine` |

**ج) Google Search Console**: سجل TXT ‏`google-site-verification=…` يعطيك إياه Google في الخطوة 10.

## 4. الأمر الواحد (على جهازك، في مجلد وعد)

جرّب أولا دون أن يتغير شيء:

```
python3 tools/go_live.py --domain DOMAIN --email info@DOMAIN --phone 05XXXXXXXX --mail-from no-reply@DOMAIN --dry-run
```

يعرض ما سيتغير (عدد الملفات، وتغييرات `config/site.json`) ويتحقق أن لا صفحة بقيت على العنوان القديم. إن كان «0 problems» شغّله فعلا:

```
python3 tools/go_live.py --domain DOMAIN --email info@DOMAIN --phone 05XXXXXXXX --mail-from no-reply@DOMAIN --check
```

ماذا يفعل: يكتب `config/site.json`، ويعيد بناء النظام والموقع (canonical وog وsitemap وrobots وllms.txt وsecurity.txt وCSP وقائمة نطاقات Turnstile)، ويحدّث قوالب رسائل الدخول والتوقيع (`docs/auth-emails`، `docs/email-signature.html`)، ويفحص كل الصفحات، ثم يطبع ما بقي عليك. لا يرفع شيئا.
بعده: الاختبارات المذكورة في CLAUDE.md، ثم سطر في `site/kb/changelog.py`، ثم commit وpush. النشر تلقائي، والموقع ينتقل إلى جذر النطاق، والعناوين القديمة `/site/…` تحوّل تلقائيا للجديدة (روابط الدخول في الرسائل المرسلة سابقا تبقى تعمل).

- الافتراضي «paths»: ‏`DOMAIN/` و`DOMAIN/app/` و`DOMAIN/admin/` بموقع GitHub Pages واحد مجاني. **هذا هو المقترح.**
- `--layout subdomains` ‏(`www.` و`app.` و`admin.`) مدعوم في الكود، لكنه يحتاج استضافة لكل نطاق فرعي (GitHub Pages يعطي نطاقا واحدا لكل موقع)، مثلا مشروعان إضافيان في Cloudflare Pages. لا تختره الآن إلا لسبب.
- ملاحظة: كل مستخدم سيدخل مرة واحدة من جديد على النطاق الجديد (المتصفح يحفظ الدخول لكل نطاق على حدة).

## 5. البريد في وعد (أنت فقط: أسرار، لا تغيير في الكود)

GitHub ← المستودع ← Settings ← Secrets and variables ← Actions ← New repository secret:

| السر | القيمة |
|---|---|
| `MAIL_SMTP_HOST` | خادم SMTP لدى المزوّد |
| `MAIL_SMTP_PORT` | ‏465 أو 587 |
| `MAIL_SMTP_USER` | اسم دخول الصندوق |
| `MAIL_SMTP_PASSWORD` | كلمة المرور أو كلمة مرور التطبيقات |
| `MAIL_FROM` | عنوان الإرسال (مثل `no-reply@DOMAIN`) |
| `MAIL_REPLY_TO` | اختياري: عنوان الردود (مثل `info@DOMAIN`) |
| `NOTIFY_EMAIL_TO` | (موجود) بريد الفريق لتنبيهات الطلبات الجديدة |

جرّبها: Actions ← notify new requests ← Run workflow ← test = true. إن وصلت الرسالة احذف `NOTIFY_GMAIL_USER` و`NOTIFY_GMAIL_APP_PASSWORD` القديمين.
وفي لوحة الإدارة ← «محتوى الموقع» حدّث بريد وجوال التواصل (الموقع يقرؤهما من هناك مباشرة).

## 6. GitHub Pages والنطاق (أنت فقط)

1. حسابك ← Settings ← Pages ← Add a domain ← اكتب النطاق، وأضف سجل TXT الذي يظهر (الجدول 3-أ)، ثم Verify. هذا يمنع غيرك من استعمال نطاقك.
2. المستودع ← Settings ← Pages ← Custom domain ← النطاق ← Save. (النشر من Actions لا يحتاج ملف CNAME، وGitHub يتجاهله.)
3. بعد نجاح فحص DNS وظهور الشهادة (قد يأخذ حتى 24 ساعة) فعّل **Enforce HTTPS**.

## 7. Supabase: عناوين الدخول وبريده (أنت فقط)

1. Authentication ← URL Configuration: ‏**Site URL** = `https://DOMAIN/app/`، وأضف إلى Redirect URLs: ‏`https://DOMAIN/app/**` و`https://DOMAIN/admin/**`. اترك عناوين github.io القديمة أسبوعين ثم احذفها.
2. Authentication ← Emails ← SMTP Settings: فعّل Custom SMTP بالقيم نفسها في الخطوة 5 (اسم المرسِل: وعد). بدونها تبقى رسائل الدخول من بريد Supabase الافتراضي بحدوده المنخفضة.
3. Authentication ← Email Templates: الصق القوالب من `docs/auth-emails` من جديد (README هناك)؛ الأمر حدّث روابطها.

## 8. الدخول بحساب Google (أنت فقط، مشروع waad-515801)

Google Cloud Console ← APIs & Services ← OAuth consent screen (Branding):
- Authorized domains: أضف `DOMAIN` (اترك `abuomara4.github.io` حتى يستقر الانتقال).
- Application home page: ‏`https://DOMAIN/` · Privacy policy: ‏`https://DOMAIN/app/#/privacy` · Terms: ‏`https://DOMAIN/app/#/terms`.
- عنوان الرجوع (Redirect URI) يبقى عنوان Supabase كما هو. إن طلب Google مراجعة أو تحققا فاتبع شاشته.

## 9. Cloudflare Turnstile (أنت فقط)

Cloudflare ← Turnstile ← الأداة «Waad law firms» ← Hostname management ← أضف `DOMAIN`.
وإن كنت شغّلت التحقق في صفحة الدخول (`docs/ops/login-protection.md`) فأضف `DOMAIN` إلى الأداة «Waad sign-in» **قبل** نقل النطاق، وإلا تعذر الدخول من العنوان الجديد.
قائمة النطاقات المسموحة في الكود تحدّثت تلقائيا (`supabase/functions/_shared/site_hosts.ts`) وتنشر مع الإصدار، فسر `TURNSTILE_HOSTNAMES` في Supabase لم يعد لازما (لا يضر بقاؤه).

## 10. Google Search Console (أنت فقط)

Add property ← **Domain** ← `DOMAIN` ← أضف سجل TXT في DNS ← Verify. ثم Sitemaps ← أرسل `https://DOMAIN/sitemap.xml`.
(robots.txt وsecurity.txt وllms.txt صارت في جذر النطاق فتعمل الآن.)

## 11. المراقبة والتطبيقات

- **المراقبة والفحص الأمني والتنبيهات**: `uptime.yml` و`notify.yml` و`security-scan.yml` تقرأ العناوين من `config/site.json`، فلا شيء عليك. إن كانت عندك مهمة في cron-job.org تستدعي GitHub فلا تتغير ما دام اسم المستودع كما هو.
- **نسخة Cloudflare Pages** ‏(`waad-4k1.pages.dev`): يمكن إبقاؤها (صفحاتها تشير إلى النطاق كعنوان أصلي) أو حذفها من لوحة Cloudflare.
- **تطبيقات المتاجر**: ‏`python3 mobile/setup.py` (يأخذ النطاق من الإعدادات)، ثم اتبع `mobile/README.md`. بعد رفع تطبيق Android إلى Play: ‏`python3 mobile/setup.py --sha256 AB:CD:…` ينشئ `site/.well-known/assetlinks.json`؛ ارفعه.
- حدّث قسم «Live» في `CLAUDE.md` بالعناوين الجديدة.

---

## 12. نقل البيانات إلى داخل المملكة (إصدار مستقل لاحقا)

النصوص جاهزة ومطفأة بمفتاح واحد `data_in_ksa` في `config/site.json`: سياسة الخصوصية والشروط (`app/src/legal.js`)، موافقة التسجيل (`core.js` و`branches.js`)، السؤال الشائع، صفحات الأمان والتوافق والمشتريات وملف Excel، وصفحة «من وراء وعد» (`site/pages/about.html`: الرؤية والرسالة بما فيها «أمان البيانات محلياً» وقيمة «السيادة والأمان») ورابطها في التذييل. كلها بالعربية والإنجليزية ولغات العمال الخمس (`config/ksa_i18n.json`). ما دام المفتاح مطفأ لا يظهر منها شيء.

**لا تشغّل المفتاح إلا إذا كانت قاعدة البيانات وتسجيل الدخول والملفات والنسخ الاحتياطية كلها فعلا داخل المملكة.**

1. **(أنت فقط)** اختر المزوّد داخل المملكة. وعد يعتمد على Supabase (قاعدة البيانات، الدخول، الملفات، الدوال). إما منطقة داخل المملكة إن كانت Supabase تقدمها (تحقق من قائمة المناطق عندهم)، أو Supabase المفتوح المصدر مستضافا ذاتيا على خوادم مزوّد سحابي داخل المملكة.
2. **(أنت فقط)** النسخ الاحتياطية: اليوم تحفظ في GitHub Actions (خارج المملكة). قرّر مكانها داخل المملكة قبل تشغيل المفتاح، لأن النص يقول إنها داخلها.
3. نافذة صيانة: أبلغ المشتركين (اليوم كل المنشآت تجارب لك).
4. خذ نسخة: Actions ← backup every 6 hours ← Run workflow، ثم نزّلها وفك تشفيرها (`docs/BACKUP.md`).
5. استعدها في المشروع الجديد بخطوات `docs/BACKUP.md`: ‏`pg_restore` ثم `acl_restore.sql` (الصلاحيات) ثم رفع الملفات إلى حاوية `files` ثم الحسابات (`auth_users` ← `auth_identities` ← `auth_mfa_factors`). تجربة الاستعادة الشهرية (`restore_drill.sh`) تثبت أن النسخة تعود كاملة.
6. **(أنت فقط)** في المشروع الجديد: أسرار الدوال (`TURNSTILE_SECRET` وأسرار ميسّر وغيرها)، Site URL وRedirect URLs وSMTP والقوالب (الخطوة 7)، ومزود Google. وأضف عنوان الرجوع الجديد `https://المشروع-الجديد/auth/v1/callback` إلى عميل OAuth في Google Cloud.
7. **(أنت فقط)** في GitHub: حدّث `SUPABASE_DB_URL` (و`SUPABASE_ACCESS_TOKEN` إن تغيّر الحساب).
8. الأمر الواحد:
   ```
   python3 tools/go_live.py --data-in-ksa --ksa-provider-ar "اسم المزود" --ksa-provider-en "Provider name" \
     --ksa-region-ar "المدينة" --ksa-region-en "City" --ksa-provider-url https://صفحة-الأمان-لدى-المزود \
     --supabase-url https://عنوان-المشروع-الجديد --supabase-key المفتاح-العام --dry-run
   ```
   ثم دون `--dry-run`. يرفع إصدار الشروط (`TERMS_VERSION`) فيُطلب القبول من جديد، ويغيّر عنوان قاعدة البيانات في النظام وCSP والمراقبة.
9. راجع قبل الرفع: صفحة المشتريات (المزوّد والتشفير والشهادات كما ينشرها المزوّد)، و`site/pages/about.html` (أضفه إلى git مع الإصدار)، ورسالة الخادم الاحتياطية «يلزم الموافقة على تخزين البيانات خارج المملكة» في دالتي إنشاء المنشأة (0140، 0244): لا تظهر إلا لمن يتجاوز الشاشة، لكن غيّرها بترحيل جديد في الإصدار نفسه.
10. الاختبارات، سطر في `site/kb/changelog.py`، ثم الرفع. جرّب: الدخول بالبريد وGoogle، رفع ملف وفتحه، وصول رسالة.
11. **(أنت فقط)** أبقِ المشروع القديم للقراءة أياما ثم احذفه من لوحة Supabase.

## ملاحظة: خطة Supabase المدفوعة

قرارك المسجّل (5 ديسمبر 2026): الانتقال إلى خطة Supabase Pro عند شراء النطاق وقبل البيع للعملاء، لأن الباقات تعد بمساحة ملفات (30 إلى 500 جيجابايت حسب الباقة، 0242) والخطة المجانية فيها 1 جيجابايت. ما تشمله Pro وسعرها في `supabase.com/pricing`. بعد الترقية اضبط في `platform_settings` ‏`storage_limit_mb` على مساحة الخطة (102400 لـ 100 جيجابايت) و`db_limit_mb` على حجم قاعدة بياناتها (المراقبة تنبّه عند 80%).
