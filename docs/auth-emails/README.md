# قوالب رسائل الدخول (Supabase Auth)

هذه الرسائل يرسلها Supabase نفسه (تأكيد البريد، استعادة كلمة المرور...)، وقوالبها في لوحة Supabase لا في الكود. تُلصق مرة واحدة:

1. افتح لوحة Supabase ← مشروع وعد ← Authentication ← Email Templates (أو Emails).
2. لكل نوع أدناه: الصق «الموضوع» في Subject، وافتح الملف المذكور وانسخ محتواه كاملا والصقه في Message body (HTML)، ثم Save.
3. المتغيرات بين {{ }} يملؤها Supabase تلقائيا، فلا تعدّلها.

| النوع في Supabase | الموضوع | الملف |
|---|---|---|
| Confirm signup | أكّد بريدك لتفعيل حسابك في وعد | `confirm-signup.html` |
| Reset password | إعادة تعيين كلمة المرور في وعد | `reset-password.html` |
| Magic link | رابط الدخول إلى وعد | `magic-link.html` |
| Change email address | تأكيد تغيير بريدك في وعد | `change-email.html` |
| Invite user | دعوة للانضمام إلى وعد | `invite.html` |

ملاحظة: البريد المرسِل يبقى بريد Supabase الافتراضي ما لم يُضبط SMTP خاص (يُفضّل بعد شراء النطاق، الخطوة 7 في `docs/GO_LIVE.md`).
الروابط في هذه القوالب يحدّثها `tools/go_live.py` عند تغيير النطاق أو البريد؛ الصقها بعده من جديد.
