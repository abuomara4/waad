# حماية الدخول: خطوات التشغيل

ثلاث طبقات، وكلها مجانية:

| الطبقة | أين | حالها بعد هذا الإصدار |
|---|---|---|
| قفل الحساب بعد 10 محاولات خاطئة لمدة 30 دقيقة | داخل وعد، لكل الحسابات | يعمل تلقائيا، ولا يحتاج منك شيئا |
| التحقق من أن الزائر ليس روبوتا (Cloudflare Turnstile) | Cloudflare ثم وعد ثم Supabase | جاهز ومطفأ، ينتظر خطواتك أدناه |
| حدود عدد الطلبات في خدمة الدخول | لوحة Supabase | تعمل بقيمها الأصلية، وترفعها بعد تشغيل التحقق |

القفل داخل وعد يوقف من يخمّن من صفحة الدخول نفسها. البرنامج الذي يكلّم خدمة الدخول مباشرة لا يمر بصفحتنا ولا يبلّغ عن محاولاته، وهذا توقفه الطبقتان الثانية والثالثة. لذلك شغّلها قبل أول عميل.

## الترتيب مهم

**التطبيق أولا، ومفتاح Supabase آخرا.** لو شغّلت مفتاح Supabase قبل أن ينشر وعد بالمفتاح العام، فلن يستطيع أحد تسجيل دخول جديد. من هو داخل النظام يبقى داخله، لأن تجديد الجلسة لا يطلب التحقق.

### 1. انشر هذا الإصدار
لا يتغير شيء على المستخدمين.

### 2. أنشئ الأداة في Cloudflare
1. افتح لوحة Cloudflare، ثم Turnstile، ثم Add widget.
2. الاسم: `Waad sign-in`. اجعلها أداة مستقلة عن أداة مكاتب المحاماة.
3. النطاقات: `abuomara4.github.io` و`waad-4k1.pages.dev`، وأضف نطاقك الخاص عند شرائه.
4. النوع: Managed. واترك Pre-clearance مطفأ.
5. ستظهر لك قيمتان: **Site Key** وهو عام، و**Secret Key** وهو سري. لا ترسل السري في محادثة ولا تضعه في المستودع.

### 3. ضع المفتاح العام في وعد وانشر
أعطني Site Key، أو شغّل:

```
python3 tools/go_live.py --login-captcha-key 0xالمفتاح_العام
```

ثم الاختبارات والنشر كالمعتاد. من هنا ترسل شاشات الدخول التحقق مع كل طلب، وSupabase يتجاهله لأنه لم يُشغَّل بعد. فهذه مرحلة تجربة آمنة، وتظهر معها فقرة في سياسة الخصوصية تلقائيا.

جرّب الدخول من المكتب ومن بيانات الجوال، ومن تطبيقي الآيفون والأندرويد إن كانا منشورين. ثم **انتظر ثلاثة أيام**، حتى تصل النسخة الجديدة إلى الأجهزة التي تحفظ النسخة القديمة.

### 4. شغّل المفتاح في Supabase (الخطوة الأخيرة)
1. افتح مشروع وعد في Supabase، ثم Authentication، ثم Bot and Abuse Protection (قد تجدها داخل Settings).
2. شغّل Enable CAPTCHA protection، واختر Turnstile، والصق **Secret Key** بنفسك، ثم Save.
3. جرّب فورا، ولا تخرج من حسابك المفتوح قبل نجاح التجربة في نافذة خاصة:
   - دخول مالك بالبريد
   - دخول موظف برمز المنشأة
   - دخول موقع الإدارة
   - «نسيت كلمة المرور؟»
   - إنشاء دخول لموظف من ملفه

### 5. ارفع حدود الطلبات
من Authentication ثم Rate Limits، بالقيم التي في الجدول أدناه.

## الإيقاف السريع

إذا تعذر الدخول على الناس: Supabase، ثم Authentication، ثم Bot and Abuse Protection، ثم أطفئ Enable CAPTCHA protection، ثم Save. لا يحتاج نشرا.

**لا تحذف المفتاح العام من وعد وهو مشغّل في Supabase.** أطفئ Supabase أولا، ثم إن أردت: `python3 tools/go_live.py --login-captcha-key ""` وانشر.

## القيم الموصى بها

تُحسب هذه الحدود لكل عنوان إنترنت، وموظفو المكتب الواحد يشتركون عادة في عنوان واحد. فالقيمة الصغيرة جدا توقف المكتب كله صباحا. ولكل حد رصيد فوري يصل إلى 30 طلبا، ثم يتجدد بالمعدل المكتوب.

| الحد في Supabase | الأصل | الموصى به | السبب |
|---|---|---|---|
| الدخول وتجديد الجلسة (`rate_limit_token_refresh`) | 150 كل 5 دقائق | 150 قبل تشغيل التحقق، و**600** بعده | عند فتح الأجهزة صباحا يرسل كل جهاز طلبا. الأصل يكفي نحو 330 جهازا في 10 دقائق، و600 تكفي نحو 1,230. لا ترفعه قبل التحقق، لأنه حينها الحد الوحيد أمام برامج التخمين |
| إنشاء الحسابات والاستعادة وتغيير كلمة المرور (`rate_limit_otp`) | 30 كل 5 دقائق | **100** | إنشاء دخول لموظفين كثيرين، ثم تغيير كلماتهم المؤقتة في أول يوم من المكتب نفسه. ليوم تهيئة شركة كبيرة ارفعه إلى 300 ثم أعده |
| فتح روابط البريد (`rate_limit_verify`) | 30 كل 5 دقائق | 30 | روابط التأكيد والاستعادة قليلة |
| رسائل البريد (`rate_limit_email_sent`) | رسالتان في الساعة | **100** بعد ربط بريدك | الأصل للتجربة فقط، ولا يتغير قبل ربط SMTP خاص. قبل ذلك قد لا تصل رسالة الاستعادة |
| الدخول المجهول (`rate_limit_anonymous_users`) | 30 في الساعة | 30، والميزة نفسها مطفأة | وعد لا يستخدمه |
| التحقق بخطوتين | 15 في الدقيقة | لا يتغير | ثابت من Supabase. كل دخول به طلبان، فيكفي نحو 15 شخصا دفعة واحدة، ثم نحو 7 في الدقيقة |

إن كان لديك موقع واحد فيه أكثر من 1,200 موظف على عنوان واحد، فارفع حد الدخول بالنسبة نفسها: ضعف العدد يحتاج ضعف القيمة.

إذا بلغ مكتب الحد فعلا، يرى الموظف «محاولات كثيرة، انتظر قليلا ثم أعد المحاولة»، ولا يُخرج النظام من كان داخلا.

طلبات الإجازة والشراء والحضور لا تمر بهذه الحدود، فهي لخدمة الدخول وحدها.

المصادر الرسمية (روجعت في 26 ديسمبر 2026):
- القيم الأصلية وطريقة العد: https://supabase.com/docs/guides/auth/rate-limits
- مكان تغييرها: https://supabase.com/docs/guides/auth/rate-limits/change
- تشغيل التحقق: https://supabase.com/docs/guides/auth/auth-captcha
- الطلبات التي تطلب التحقق: https://github.com/supabase/auth/blob/master/internal/api/middleware.go
- إعداد Turnstile وCSP: https://developers.cloudflare.com/turnstile/reference/content-security-policy/

القيم الموصى بها حسابنا نحن من هذه المعدلات، وليست توصية من Supabase.

## For developers: every call to the sign-in service

| Call | Where | Asks for a token once the switch is on |
|---|---|---|
| `token?grant_type=password` | owner, staff number, law firm (`lawfirm.js`), admin site (`platform.js`), current password on a change | yes: `authApi.post` |
| `signup` | new account; `createStaff`: one employee (`hr.js`), many (`settings2.js`), firm users, Waad team, admin `?setup` | yes: `authApi.post`, one token per account |
| `recover` | «نسيت كلمة المرور؟» | yes: `authApi.post` |
| `token?grant_type=refresh_token` | `refreshSession` | no (exempt in GoTrue) |
| `authorize` (Google), `user`, `factors/*`, `logout`, `settings` | core.js | no |
| kiosk, guest portals, private links, chat, shop, careers | anon database functions | no sign-in call at all |
| Edge Functions, workflows, scripts | `msmail` reads `user`; `uptime.py` reads `health` | no |

`otp`, `magiclink` and `resend` would ask for one; Waad does not call them. A new call must go through `authApi.post`.
The iPhone shell uses `limitsNavigationsToAppBoundDomains`: the check inside it is untested, try it before step 4.
