/* ===== 0339: the data-processing annex (DPA) of the paper contract, printed from the admin site's company page.
   Text = the owner's private trust drafts, §1 (keep both in step). A DRAFT: every printed page says it needs the lawyer's review before signing.
   Arabic and English kept here (this file is outside app/i18n/extract.py, like legal.js). ===== */
const DPA_TXT = {
  ar: { t: 'ملحق: اتفاقية معالجة البيانات', draft: 'مسودة — تحتاج مراجعة محامٍ قبل التوقيع', parties: 'الأطراف', ctl: 'جهة التحكم (المنشأة المشتركة)', proc: 'جهة المعالجة: وعد', contract: 'رقم العقد',
    ref: 'المرجع: نظام حماية البيانات الشخصية ولائحته التنفيذية. يراجع المحامي أرقام المواد ونصوصها الرسمية قبل التوقيع.',
    items: [
      ['موضوع المعالجة', 'بيانات موظفي المنشأة وعملائها ومورديها التي تدخلها المنشأة في وعد، لغرض تشغيل الخدمة فقط.'],
      ['التعليمات', 'تعالج وعد البيانات بتعليمات المنشأة المكتوبة في النظام وشروط الاستخدام، ولا تستخدمها لغرض آخر، ولا ترسلها إلى أي خدمة ذكاء اصطناعي خارجية.'],
      ['مكان التخزين', 'لدى مزود قاعدة البيانات (Supabase) على خوادم خارج المملكة حاليا، بموافقة مالك المنشأة المسجلة وقت إنشائها، ويُنقل التخزين إلى داخل المملكة عند توفره.'],
      ['المعالجون من الباطن', 'Supabase (قاعدة البيانات وتسجيل الدخول)، GitHub (الاستضافة والنسخ الاحتياطية المشفرة)، Cloudflare (إحصاءات الموقع العامة فقط)، Google (بريد التنبيهات وتسجيل الدخول لمن يختاره). [يراجع المالك القائمة]'],
      ['الإفصاح بتعليمات المنشأة', 'عندما تختار المنشأة مكتب محاسبة أو مراجع حسابات أو مكتب محاماة داخل النظام وتوافق على ذلك، يتيح لها وعد مشاركة ما وافقت عليه معه، وهو جهة مستقلة وليس معالجا من الباطن لدى وعد. [يراجع المحامي الصياغة]'],
      ['السرية والصلاحيات', 'كل جدول محمي بسياسات أمان على مستوى الصف فلا ترى منشأة بيانات غيرها؛ فريق وعد يرى بيانات الاشتراك فقط؛ لا يُصدّر الفريق بيانات منشأة إلا بموافقة مالكها من داخل النظام، ويُسجَّل كل طلب وقرار.'],
      ['الأمان', 'التحقق بخطوتين إلزامي لفريق وعد، وسجل وصول في النظام، ونسخة احتياطية مشفرة مجدولة كل 6 ساعات تُحفظ 30 يوما مع تجربة استعادة شهرية، ومراقبة الخدمات كل 10 دقائق.'],
      ['حقوق أصحاب البيانات', 'تساعد وعد المنشأة على الاستجابة (التصدير والتعديل والحذف حسب الصلاحيات). المنشأة هي جهة التحكم وتتلقى الطلبات.'],
      ['الإخطار بالحوادث', 'تُخطر وعد المنشأة خلال 24 ساعة من تأكدها من حادثة تمس بياناتها، لتتمكن المنشأة من إبلاغ الجهة المختصة في المدة النظامية. [يراجع المحامي الصياغة والمدة]'],
      ['انتهاء الخدمة', 'لا تُحذف بيانات المنشأة تلقائيا؛ يُراسَل المالك قبل الحذف بـ 30 يوما ثم بـ 7 أيام، ويستطيع تصدير كل بياناته قبله، ويبقى سجل الحذف والتصدير.'],
      ['التدقيق', '[قرار المالك]']],
    sign: ['عن جهة التحكم', 'عن جهة المعالجة', 'الاسم', 'الصفة', 'التوقيع', 'التاريخ'] },
  en: { t: 'Annex: Data Processing Agreement', draft: 'DRAFT — needs a lawyer\'s review before signing', parties: 'Parties', ctl: 'Controller (the subscribing company)', proc: 'Processor: Waad', contract: 'Contract no.',
    ref: 'Reference: the Personal Data Protection Law and its Implementing Regulation. The lawyer checks the article numbers and their official text before signing.',
    items: [
      ['Subject', 'The data of the company\'s employees, customers and suppliers that the company enters in Waad, only to run the service.'],
      ['Instructions', 'Waad processes the data on the company\'s instructions given in the system and the terms of use, for no other purpose, and never sends it to an outside AI service.'],
      ['Storage location', 'With the database provider (Supabase), currently on servers outside the Kingdom, with the owner\'s consent recorded when the company was created; storage moves inside the Kingdom when available.'],
      ['Sub-processors', 'Supabase (database and sign-in), GitHub (hosting and encrypted backups), Cloudflare (public website statistics only), Google (alert e-mail, and Google sign-in for those who choose it). [owner to review]'],
      ['Disclosure on the company\'s instruction', 'When the company chooses an accounting office, an auditor or a law firm inside the system and agrees to it, Waad shares with it what the company agreed to; it is an independent party, not a sub-processor of Waad. [lawyer to review]'],
      ['Confidentiality and access', 'Row-level security on every table so no company sees another\'s data; the Waad team sees subscription data only; the team exports a company\'s data only with its owner\'s approval inside the system, every request and decision logged.'],
      ['Security', 'Two-step verification required for the Waad team, an access log in the system, an encrypted backup scheduled every 6 hours and kept 30 days with a monthly restore test, and service monitoring every 10 minutes.'],
      ['Data subject rights', 'Waad helps the company answer requests (export, correction, deletion by permission). The company is the controller and receives the requests.'],
      ['Incident notice', 'Waad notifies the company within 24 hours of confirming an incident affecting its data, so the company can notify the authority within the legal period. [lawyer to review]'],
      ['End of service', 'The company\'s data is never deleted automatically; the owner is written to 30 days and 7 days before deletion and can export everything first; the deletion and export logs remain.'],
      ['Audit', '[owner\'s decision]']],
    sign: ['For the controller', 'For the processor', 'Name', 'Title', 'Signature', 'Date'] }
};
function dpaPrint(company, contractNo) {
  const L = LANG === 'en' ? DPA_TXT.en : DPA_TXT.ar, doc = document.createElement('div'); doc.className = 'pdoc';
  doc.innerHTML = `<div style="text-align:center;font-weight:700;color:#b91c1c;margin-bottom:3mm">${esc(L.draft)}</div>
    <h2 style="text-align:center;margin:0 0 3mm">${esc(L.t)}</h2>
    <p><b>${esc(L.parties)}:</b> ${esc(L.ctl)}: <b>${esc(company)}</b> — ${esc(L.proc)}${contractNo ? ` — ${esc(L.contract)}: <span class="num" dir="auto">${esc(contractNo)}</span>` : ''}</p>
    <p class="small" style="color:#444">${esc(L.ref)}</p>
    <ol>${L.items.map(([h, b]) => `<li style="margin-bottom:2mm"><b>${esc(h)}:</b> ${esc(b)}</li>`).join('')}</ol>
    <table style="width:100%;border-collapse:collapse;margin-top:8mm" border="1" cellpadding="6"><tr><th></th><th>${esc(L.sign[0])}</th><th>${esc(L.sign[1])}</th></tr>
      ${L.sign.slice(2).map(r => `<tr><td style="width:20%">${esc(r)}</td><td style="height:9mm"></td><td></td></tr>`).join('')}</table>`;
  printWith(doc, '@page{size:A4 portrait;margin:16mm}');
}
