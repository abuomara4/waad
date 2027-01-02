'use strict';
/* ===== «مركز المساعدة»: a short explanation of each main page, in Arabic and English (the sheet picks the user's language
   itself, so this file is skipped by i18n/extract.py like forms_lib.js). Key = the page's route; the «؟» button in the top bar
   opens the entry of the page you are on, and #/help lists them all. Each entry: t = [ar, en] title, s = steps [[ar, en], …]. ===== */
const HELP = {
  '#/home': { t: ['الرئيسية', 'Home'], s: [
    ['تعرض لك ما ينتظرك: طلبات بانتظار اعتمادك، طلباتك، رصيد إجازتك، وأرقام منشأتك حسب صلاحيتك.', 'Shows what waits for you: approvals, your requests, your leave balance and your company\'s figures, by your role.'],
    ['إذا كانت منشأتك جديدة، اتبع «ابدأ هنا» لتجهيزها خطوة بخطوة.', 'If your company is new, follow «Start here» to set it up step by step.']] },
  '#/welcome': { t: ['ابدأ هنا', 'Start here'], s: [
    ['قائمة بخطوات تجهيز المنشأة، وكل خطوة تنتهي تتعلّم تلقائيا.', 'The setup steps of your company; each one is ticked by itself once done.'],
    ['ابدأ ببيانات المنشأة (الرقم الضريبي والعنوان الوطني)، ثم الموظفين، ثم دخول الفريق.', 'Start with the company data (VAT number and national address), then employees, then your team\'s access.']] },
  '#/employees': { t: ['الموظفون', 'Employees'], s: [
    ['أضف كل موظف براتبه الأساسي والبدلات ومديره المباشر وتاريخ مباشرته؛ منها تُحسب الرواتب والإجازات ونهاية الخدمة.', 'Add each employee with basic pay, allowances, direct manager and start date; payroll, leave and end-of-service are calculated from them.'],
    ['لإعطاء الموظف دخولا: افتح سجله واضغط «إنشاء دخول للموظف»، ويدخل برمز المنشأة.', 'To give an employee access: open the record and press «Create employee login»; they sign in with the company code.'],
    ['تقدر تستورد الموظفين من ملف Excel بدل إدخالهم واحدا واحدا.', 'You can import employees from an Excel file instead of one by one.']] },
  '#/payroll': { t: ['مسير الرواتب', 'Payroll'], s: [
    ['جهّز مسير الشهر: يُحسب الراتب والإضافي والغياب والخصومات والسلف والتأمينات لكل موظف.', 'Prepare the month\'s run: pay, overtime, absence, deductions, advances and GOSI are calculated for each employee.'],
    ['راجع الأسطر وعدّل ما يلزم، ثم يعتمده مدير الموارد البشرية، ثم المالية، ثم مالك المنشأة (المدير العام) اعتمادا نهائيا فيُنشأ قيده في الحسابات تلقائيا. يمكن إرجاعه للتعديل في أي مرحلة، وأي تعديل يلغي الاعتمادات السابقة.', 'Review and adjust the lines; then the HR manager approves it, then finance, then the company owner (general manager) gives the final approval and its journal entry is posted by itself. It can be returned for correction at any step, and any change clears earlier approvals.'],
    ['«طباعة المسير» تطبع كشف الموظفين بالإجماليات وأسماء المعتمدين وتواريخهم وخانات التوقيع.', '«Print payroll» prints the employee sheet with totals, the approvers\' names and dates, and signature lines.'],
    ['بعد الاعتماد: نزّل ملف حماية الأجور لرفعه في مدد، وتظهر قسائم الراتب للموظفين.', 'After approval: download the wage protection file for Mudad; payslips appear for employees.']] },
  '#/requests': { t: ['طلباتي', 'My requests'], s: [
    ['قدّم طلب إجازة أو استئذان أو سلفة أو شهادة أو استقالة، ويمشي على مسار الاعتماد في منشأتك.', 'Request leave, a permission, an advance, a certificate or a resignation; it follows your company\'s approval route.'],
    ['النموذج يعرض رصيدك والحدود النظامية قبل الإرسال، وتتابع حالة كل طلب هنا.', 'The form shows your balance and the legal limits before you send, and you follow each request here.'],
    ['لإلغاء إجازة معتمدة أو إنهائها قبل موعدها افتحها من القائمة واطلب ذلك، فتقرر الموارد البشرية وتعود الأيام إلى رصيدك.', 'To cancel an approved leave or end it early, open it from the list and ask; HR decides and the days go back to your balance.']] },
  '#/att': { t: ['الحضور والانصراف', 'Attendance'], s: [
    ['يسجّل الموظف حضوره من جواله أو من الموقع دون جهاز بصمة، ويظهر هنا الحاضر والمتأخر والغائب لكل يوم.', 'Employees check in from their phone or the website with no fingerprint device; this page shows who is present, late or absent each day.'],
    ['جدول الورديات يعرض كل قسم في جدول مستقل، ومن زر «تعيين جدول للقسم» تعيّن ورديات موظفيه.', 'The shift roster shows each department in its own table; «Set department roster» assigns its employees.'],
    ['من «الإعدادات» ← «الورديات» ← «+ وردية» اختر وردية جاهزة فتظهر تفاصيلها وأوقات رمضان، ثم احفظ.', 'From «Settings» → «Shifts» → «+ Shift» choose a ready-made shift; its details and Ramadan times appear, then save.'],
    ['لموظفي المكاتب أو العمل عن بعد: اختر في ملف الموظف «من أي مكان بدون تحديد الموقع»، ويبقى التحقق من الموقع لغيرهم.', 'For desk or remote staff: choose «From any place, without location» in the employee file; the location check stays on for everyone else.'],
    ['حدّد الورديات وموقع العمل من الإعدادات، والغياب والتأخير يُحسبان في المسير.', 'Set shifts and the work location in settings; absence and lateness flow into payroll.']] },
  '#/docs': { t: ['المستندات والعقود', 'Documents & contracts'], s: [
    ['احفظ الإقامات والهويات والجوازات والعقود مع تواريخ انتهائها.', 'Keep iqamas, IDs, passports and contracts with their expiry dates.'],
    ['يُنبّهك النظام قبل الانتهاء بـ 30 يوما، ويظهر العدد في الرئيسية والملخص الشهري.', 'You are warned 30 days before expiry; the count shows on the home page and in the monthly summary.']] },
  '#/clearance': { t: ['إخلاء الطرف', 'Clearance'], s: [
    ['عند انتهاء خدمة موظف: كل إدارة تؤكد إخلاء طرفه أو تذكر ما عليه من متعلقات.', 'When an employee leaves, each department confirms clearance or lists what is pending.'],
    ['بعد اكتمال الإخلاء تُصرف مستحقاته، وتقدر تطبع نموذج إخلاء الطرف من «النماذج».', 'Once cleared, final dues are paid; print the clearance form from «Forms».']] },
  '#/eos': { t: ['مكافأة نهاية الخدمة', 'End of service'], s: [
    ['تُحسب حسب نظام العمل من الأجر الأخير ومدة الخدمة وسبب انتهاء العقد.', 'Calculated under the Labour Law from the last wage, length of service and reason for leaving.'],
    ['احفظ المخالصة ثم يعتمدها زميل آخر من «مستحقات نهاية الخدمة». بعد الاعتماد يُطبع ويُصرف مبلغها كما هو، ولا يتغير إلا بإعادة فتحها بسبب.', 'Save the settlement, then a colleague approves it from «End-of-service dues». After approval its amount is printed and paid as it is, and changes only by reopening it with a reason.']] },
  '#/nitaqat': { t: ['نطاقات والتوطين', 'Nitaqat'], s: [
    ['يحسب نسبة التوطين ويقدّر نطاق منشأتك، ويقول كم سعوديا تحتاج لتنتقل للنطاق الأعلى.', 'Works out your Saudization rate and estimated band, and how many Saudis you need to move up.'],
    ['هو تقدير للمساعدة؛ المرجع الرسمي هو منصة قوى.', 'It is an estimate to help you; the official figure is on Qiwa.']] },
  '#/penalties': { t: ['المخالفات والجزاءات', 'Penalties'], s: [
    ['يمشي على لائحة تنظيم العمل خطوة بخطوة: المخالفة، التحقيق، الجزاء، وحق الموظف في التظلم.', 'Follows the work regulations step by step: violation, investigation, penalty and the employee\'s right to appeal.']] },
  '#/forms': { t: ['النماذج', 'Forms'], s: [
    ['اختر القسم ثم النموذج، واختر الموظف أو العميل أو المورد؛ تتعبّى بياناته تلقائيا وتقدر تعدّلها.', 'Pick a department and a form, then the employee, customer or supplier; their data fills in and you can edit it.'],
    ['كل نموذج يُطبع على ترويسة منشأتك برقم مسلسل، والنماذج الإجرائية جدول بالعربي والإنجليزي.', 'Each form prints on your letterhead with a serial number; procedural forms are an Arabic + English table.'],
    ['«نموذج جديد» لإضافة نماذجك الخاصة: أي كلمة بين {f: و } تصير خانة تُعبّأ وقت الطباعة.', '«New form» adds your own: any word between {f: and } becomes a field to fill when printing.']] },
  '#/sales': { t: ['فواتير المبيعات', 'Sales invoices'], s: [
    ['أنشئ الفاتورة واختر العميل والأصناف؛ تُحسب الضريبة ويُنشأ القيد وينقص المخزون عند الترحيل.', 'Create the invoice, pick the customer and items; VAT, the journal entry and stock are handled on posting.'],
    ['العميل الذي له رقم ضريبي تصدر له فاتورة ضريبية، وغيره فاتورة مبسطة.', 'A customer with a VAT number gets a tax invoice; others get a simplified one.'],
    ['من صفحة الفاتورة: «تسجيل قبض» للتحصيل، «إشعار دائن» للمرتجع أو الخصم، «إشعار مدين» لمبلغ إضافي.', 'From the invoice: «Record receipt» to collect, «Credit note» for a return or discount, «Debit note» for an extra amount.'],
    ['إذا كانت منشأتك مربوطة بـ «فاتورة»، تُرسل الفاتورة لزاتكا تلقائيا وتظهر حالتها أعلاها.', 'If your company is linked to Fatoora, the invoice is sent to ZATCA automatically and its status shows at the top.']] },
  '#/pos': { t: ['نقطة البيع', 'Point of sale'], s: [
    ['اختر الأصناف بالضغط عليها، أو امسح الباركود بالقارئ أو بكاميرا الجوال، أو اكتب الاسم أو الرمز.', 'Pick items by tapping them, scan the barcode with a reader or the phone camera, or type the name or code.'],
    ['اختر طريقة الدفع (نقدا أو شبكة أو آجل) واضغط «إتمام البيع»: تُرحّل فاتورة مبسطة ويُسجّل القبض وينقص المخزون.', 'Choose the payment (cash, card or credit) and press «Complete sale»: a simplified invoice is posted, the receipt recorded and stock taken out.'],
    ['يُطبع إيصال صغير (80 مم) فيه رمز QR؛ وإذا كانت منشأتك مربوطة بـ «فاتورة» يُرسل لزاتكا تلقائيا.', 'A small 80 mm receipt prints with the QR code; if your company is linked to Fatoora it is sent to ZATCA automatically.'],
    ['الأصناف ذات الأرقام التسلسلية تُباع من «فواتير المبيعات» لا من نقطة البيع.', 'Serial-tracked items are sold from «Sales invoices», not from the point of sale.']] },
  '#/purchases': { t: ['فواتير المشتريات', 'Purchase bills'], s: [
    ['سجّل فاتورة المورد بالأصناف أو الحسابات؛ تُضاف الكميات للمخزون ويُنشأ القيد.', 'Record the supplier\'s bill by items or accounts; stock goes up and the journal entry is posted.'],
    ['سجّل السداد من «سندات القبض والصرف» أو من صفحة الفاتورة.', 'Record payment from «Receipts & payments» or from the bill.']] },
  '#/payments': { t: ['سندات القبض والصرف', 'Receipts & payments'], s: [
    ['سند قبض لما تستلمه من العملاء، وسند صرف لما تدفعه للموردين أو للمصروفات.', 'A receipt for what customers pay you, a payment for suppliers or expenses.']] },
  '#/items': { t: ['الأصناف والمخزون', 'Items & stock'], s: [
    ['أضف الأصناف بالسعر ونسبة الضريبة؛ الصنف المخزني تُتابَع كميته وتكلفته، والخدمة لا.', 'Add items with price and VAT rate; stock items track quantity and cost, services do not.'],
    ['الصنف بضريبة 0% يحتاج سبب الصفر أو الإعفاء (زاتكا تطلبه).', 'A 0% item needs its zero-rate or exemption reason (ZATCA requires it).']] },
  '#/counts': { t: ['الجرد', 'Stock counts'], s: [
    ['ابدأ جردا، وامسح الباركود بكاميرا الجوال أو أدخل الكميات؛ تظهر الفروقات وتُسوّى بقيد.', 'Start a count, scan barcodes with the phone camera or type quantities; differences show and are posted as an adjustment.']] },
  '#/reports': { t: ['التقارير', 'Reports'], s: [
    ['ميزان المراجعة، وقائمة الدخل، والمركز المالي، والتدفقات النقدية، وملخص ضريبة القيمة المضافة.', 'Trial balance, income statement, balance sheet, cash flow and the VAT summary.'],
    ['اختر الفترة، وتقدر تطبع أو تصدّر إلى Excel.', 'Pick the period; you can print or export to Excel.']] },
  '#/journal': { t: ['القيود اليومية', 'Journal'], s: [
    ['أغلب القيود تُنشأ تلقائيا من الفواتير والسندات والمسير؛ هنا تراها، وتضيف قيدا يدويا عند الحاجة.', 'Most entries are posted by invoices, vouchers and payroll; see them here and add a manual entry when needed.']] },
  '#/projects': { t: ['المشاريع', 'Projects'], s: [
    ['أنشئ المشروع بقيمة عقده وموازنته ومديره؛ يُنشأ له مركز تكلفة تلقائيا.', 'Create the project with its contract value, budget and manager; it gets a cost center automatically.'],
    ['التبويبات: المراحل والمهام، والجدول الزمني، والساعات، والفريق، وأوامر التغيير، والمخاطر، والمستخلصات لعقود المقاولات.', 'Tabs: milestones and tasks, timeline, hours, team, change orders, risks, and claims for contracting jobs.'],
    ['الربحية تأتي من القيود على مركز تكلفة المشروع، والهامش المتوقع = قيمة العقد − التكلفة ÷ نسبة الإنجاز.', 'Profitability comes from entries on the project\'s cost center; expected margin = contract value − cost ÷ % complete.']] },
  '#/accesslog': { t: ['سجل الوصول', 'Access log'], s: [
    ['يعرض من فتح ملفات الموظفين والرواتب وملفات البنك والتقارير والمرفقات، ومتى. لا يمكن تعديله أو حذفه.', 'Shows who opened employee files, payroll, bank files, reports and attachments, and when. It cannot be edited or deleted.'],
    ['يراه مالك المنشأة ومدير النظام، ويدخل في تصدير بيانات المنشأة.', 'The owner and administrators can see it, and it is part of the company data export.']] },
  '#/mytime': { t: ['ساعات عملي', 'My hours'], s: [
    ['سجّل ساعاتك ليوم أو لأسبوع كامل، وتذهب لمدير المشروع للاعتماد.', 'Log your hours for a day or a whole week; they go to the project manager for approval.'],
    ['إذا كنت مدير مشروع تظهر هنا ساعات فريقك بانتظار اعتمادك.', 'If you manage a project, your team\'s hours waiting for approval appear here.']] },
  '#/resources': { t: ['إشغال الفريق', 'Team allocation'], s: [
    ['يعرض نسبة تفرغ كل موظف على المشاريع الجارية أسبوعا بأسبوع، من نسب «الفريق» في كل مشروع. الأحمر يعني أكثر من 100%.', 'Shows each employee\'s allocation on active projects week by week, from each project\'s «Team» tab. Red means over 100%.']] },
  '#/acctfirm': { t: ['مكتب المحاسبة والمراجعة', 'Accounting and audit office'], s: [
    ['اختر مكتبا من المكاتب المعتمدة، أو اكتب رمز مكتبك الحالي، ثم حدد العمل والسنة المالية وتاريخ انتهاء الاطلاع. يصل الطلب إلى المكتب بعد موافقة المالك.', 'Choose one of the approved offices, or type your present office\'s code, then set the job, the financial year and the day access ends. The request reaches the office once the owner agrees.'],
    ['يقرأ المكتب الدفاتر ولا يعدلها. يطلب منك مستندات ويقترح قيودا، وأنت ترسل وترحل أو ترفض. وترى في «سجل الاطلاع» من فتح ماذا ومتى.', 'The office reads the books and changes nothing. It asks you for documents and proposes entries; you send, post or refuse. The access log shows who opened what and when.'],
    ['«هل يلزم منشأتك مراجع حسابات؟» يجيب من أرقام دفاترك مع رقم المادة، ويجهز مسودة الإفادة إذا لم يلزم. الجواب للاسترشاد وتحقق منه مع مستشارك.', '«Does your company need an auditor?» answers from your books\' figures with the article number, and prepares the draft statement when none is needed. It is guidance; check it with your adviser.'],
    ['«إنهاء» يوقف اطلاع المكتب فورا، ويبقى السجل والمستندات عندك.', '«End» stops the office\'s access at once; the record and documents stay with you.']] },
  '#/zakat': { t: ['الزكاة التقديرية', 'Zakat estimate'], s: [
    ['الأرقام من دفاترك ويمكن تعديلها، وكل خانة مكتوب بجانبها مادتها في اللائحة.', 'The figures come from your books and can be changed; each one shows its article in the regulation.'],
    ['النتيجة استرشادية؛ راجعها مع محاسبك، والإقرار الرسمي في بوابة الهيئة.', 'The result is a guide; review it with your accountant. The official return is filed on the ZATCA portal.']] },
  '#/facilities': { t: ['القروض وخطابات الضمان', 'Loans and guarantees'], s: [
    ['سجّل القرض فيظهر جدول أقساطه، وكل قسط يُقيَّد عند سداده بأصله وربحه.', 'Record a loan to get its schedule; each instalment is posted when paid, split into principal and profit.'],
    ['خطاب الضمان يُسجَّل بغطائه وعمولته، ويمكن ربطه بمشروع، وتمديده أو الإفراج عنه.', 'A guarantee is recorded with its margin and fee, can be linked to a project, and can be extended or released.']] },
  '#/users': { t: ['المستخدمون والدعوات', 'Users & invitations'], s: [
    ['ادعُ المدراء والمحاسبين بأدوارهم؛ كل دور يرى ما يخصه فقط.', 'Invite managers and accountants with their roles; each role sees only what it needs.'],
    ['الموظف العادي يُعطى الدخول من سجله في «الموظفون».', 'An ordinary employee gets access from their record in «Employees».']] },
  '#/settings': { t: ['إعدادات المنشأة', 'Company settings'], s: [
    ['أكمل الرقم الضريبي والسجل التجاري والعنوان الوطني؛ تظهر في الفواتير والخطابات.', 'Fill in the VAT number, CR and national address; they appear on invoices and letters.'],
    ['ارفع الشعار، واضبط صلاحيات المحاسب وأمين المستودع، والملخص الشهري بالإيميل.', 'Upload your logo, set the accountant\'s and storekeeper\'s permissions and the monthly e-mail summary.'],
    ['«الربط مع فاتورة»: الصق رمز OTP من بوابة فاتورة لترسل فواتيرك لزاتكا تلقائيا (المرحلة الثانية).', '«Link with Fatoora»: paste the OTP from the Fatoora portal to send your invoices to ZATCA automatically (Phase 2).']] },
  '#/compliance': { t: ['الامتثال', 'Compliance'], s: [
    ['تجمع ما يلزم منشأتك نظاما في بطاقات: حماية الأجور، والتأمينات، والوثائق، والعقود وفترات التجربة، والآيبان، ونطاقات، ومستندات المنشأة، والتأمين الطبي.', 'Gathers what your company must do by law in cards: wage protection, GOSI, documents, contracts and probation, IBANs, Nitaqat, company documents and medical insurance.'],
    ['الأحمر عاجل، والأصفر يحتاج متابعة. اضغط البطاقة لتفتح الصفحة التي تعالجها.', 'Red is urgent and amber needs follow-up. Click a card to open the page that fixes it.'],
    ['«مواعيد نظامية قادمة» أسفل الصفحة: مهلة رخص العمل ونسب التوطين ونطاقات والتأمينات، محسوبة على موظفيك، مع المصدر الرسمي وطباعة في صفحة. ويذكرك وعد قبل كل موعد يخصك بـ90 و30 و7 أيام.', '«Statutory dates ahead» at the foot of the page: the work permit deadline, localization percentages, Nitaqat and GOSI, worked out on your staff, with the official source and a one-page print. Waad reminds you 90, 30 and 7 days before each date that concerns you.'],
    ['وعد لا يتصل بمنصات مدد أو التأمينات أو قوى؛ يجهّز الملفات والتنبيهات وأنت ترفعها.', 'Waad does not connect to Mudad, GOSI or Qiwa; it prepares the files and alerts and you upload them.']] },
  '#/duties': { t: ['الالتزامات النظامية', 'Legal duties'], s: [
    ['48 التزاما على المنشأة، لكل واحد حالته اليوم: يحتاج معالجة، أو ينتظر إجابتك، أو قريب، أو مكتمل، أو لا ينطبق.', '48 duties of the company, each with its state today: needs action, waiting for your answer, close, done or not applicable.'],
    ['اضغط الالتزام لترى المطلوب والأرقام التي حسبها وعد من بياناتك، ثم أجب عن الأسئلة أو سجّل السطور مثل تصاريح أجير وفحوص اللياقة وتجارب الإخلاء.', 'Open a duty to see what is asked and the figures Waad counted from your data, then answer the questions or record lines such as Ajeer permits, fitness examinations and evacuation drills.'],
    ['«طباعة النموذج» تطبع مسودة سياسة أو إشعار باسم منشأتك. يراجعها محاميك قبل اعتمادها.', '«Print the form» prints a draft policy or notice in your company\'s name. Have your lawyer read it before you approve it.'],
    ['كل مدير يرى قسمه فقط. وعد يحسب ويذكّر، ولا يرسل شيئا إلى أي جهة حكومية.', 'Each manager sees only their own part. Waad counts and reminds, and sends nothing to any authority.']] },
  '#/onboarding': { t: ['التهيئة والترحيب', 'Onboarding'], s: [
    ['قائمة مهام لكل موظف باشر خلال آخر 120 يوما، مع نسبة الإنجاز.', 'A checklist for each employee who started in the last 120 days, with progress.'],
    ['بنود مثل العقد والآيبان والإقامة والتأمين الطبي تكتمل تلقائيا عند إدخالها، والباقي كالتسجيل في التأمينات وتوثيق العقد في قوى تعلّمه أنت.', 'Items such as the contract, IBAN, iqama and medical insurance complete themselves when entered; you tick the rest, like GOSI registration and documenting the contract in Qiwa.'],
    ['أضف بنود منشأتك الخاصة من «بنود المنشأة الخاصة».', 'Add your own steps from «Company\'s own steps».']] },
  '#/approvals': { t: ['الاعتمادات', 'Approvals'], s: [
    ['كل ما ينتظر قرارك: طلبات الموظفين، طلبات الشراء، والمسيرات.', 'Everything waiting for your decision: employee requests, purchase requests and payroll runs.'],
    ['افتح الطلب، راجع التفاصيل، ثم اعتمد أو ارفض مع ذكر السبب.', 'Open it, check the details, then approve or reject with a reason.'],
    ['هنا الطلبات التي تنتظر قرارك. عند غيابك اضغط «تفويض الاعتمادات» واختر زميلا ومدة، فيعتمد بدلا منك ويُسجَّل باسمه.', 'Requests waiting for your decision. Before an absence press «Delegate approvals», choose a colleague and a period; they approve in your place and the trail shows their name.']] },
  '#/agreements': { t: ['العقود والاتفاقيات', 'Contracts and agreements'], s: [
    ['سجّل عقود الخدمات والصيانة والإيجار والتوريد مع العملاء والموردين: المدة والقيمة والفوترة والمسؤول، وأرفق النسخة الموقعة.', 'Record service, maintenance, lease and supply contracts with customers and suppliers: term, value, billing and owner, and attach the signed copy.'],
    ['يصلك تنبيه في الجرس قبل انتهاء العقد بالمدة التي تحددها، وتجدده بضغطة لمدة مماثلة.', 'The bell warns you before a contract ends by the period you set, and you renew it with one click for the same term.'],
    ['من عقد البيع أنشئ فاتورة متكررة بقيمة كل فترة، وتصدرها من «الفواتير المتكررة» عند موعدها.', 'From a sales contract create a recurring invoice for each period, and issue it from «Recurring invoices» when due.']] },
  '#/announcements': { t: ['الإعلانات الداخلية', 'Company announcements'], s: [
    ['انشر إعلانا لكل الموظفين أو لقسم واحد، فيظهر في الصفحة الرئيسية لكل منهم ويصل على أجهزتهم.', 'Post to all staff or one department; it shows on each home page and reaches their devices.'],
    ['ثبّت المهم أعلى الرئيسية، وحدد تاريخا يختفي بعده إن أردت.', 'Pin the important ones to the top of home, and set a date to hide them if you like.'],
    ['بعد النشر، أو من زر «بريد وواتساب»، تُفتح الرسالة جاهزة من بريدك وواتساب جهازك للموظفين المعنيين، وتضغط أنت «إرسال».', 'After posting, or from «E-mail & WhatsApp», the message opens ready in your own mailbox and WhatsApp for the staff concerned, and you press send.'],
    ['عمود «اطّلع عليه» يبين كم موظفا ضغط «تم الاطلاع».', 'The «Read by» column shows how many pressed «Got it».']] },
  '#/surveys': { t: ['الاستبيانات', 'Surveys'], s: [
    ['الموظف يرى هنا الاستبيانات التي تنتظر رأيه، ويجيب مرة واحدة.', 'Employees see the surveys waiting for them here and answer once.'],
    ['الموارد البشرية تنشئ استبيانا من قالب جاهز: رضا الموظفين (eNPS)، أو الانضمام، أو المغادرة، أو أسئلة خاصة.', 'HR creates a survey from a template: eNPS, onboarding, exit, or custom questions.'],
    ['الاستبيان المجهول لا يحفظ اسم من أجاب، ولا تظهر نتائجه قبل 3 إجابات.', 'An anonymous survey keeps no names and shows no results before 3 answers.']] },
  '#/workforce': { t: ['خطة القوى العاملة', 'Workforce plan'], s: [
    ['مدير القسم يطلب وظيفة بعددها وتكلفتها الشهرية وشهر بدايتها.', 'A department manager requests a position with headcount, monthly cost and start month.'],
    ['تعتمدها الموارد البشرية ثم المالية (أو المالك إن لم يوجد مسؤول مالي).', 'HR approves it, then finance (or the owner when there is no finance user).'],
    ['بعد الاعتماد تفتحها الموارد البشرية وظيفة شاغرة في «التوظيف» بضغطة.', 'Once approved, HR turns it into a job opening in «Recruitment» with one click.']] },
  '#/expensepolicy': { t: ['سياسات المصروفات', 'Expense policies'], s: [
    ['أضف فئات المصروفات (وقود، ضيافة، تنقلات…) مع حد للمطالبة الواحدة وحد شهري للموظف.', 'Add expense categories (fuel, hospitality, transport…) with a per-claim limit and a monthly limit per employee.'],
    ['اختر لكل فئة: منع المطالبة إذا تجاوزت الحد، أو تنبيه المعتمد فقط.', 'For each category choose: block claims over the limit, or just warn the approver.'],
    ['يرى المعتمد تنبيها إذا تكررت المطالبة بنفس المبلغ أو أُرفق الإيصال نفسه في مطالبة أخرى.', 'The approver is warned of a repeated amount or the same receipt on another claim.']] },
  '#/sign': { t: ['توقيعاتي', 'My signatures'], s: [
    ['المستندات التي تنتظر توقيعك: العقد، والعهدة، والجزاء، والمخالصة.', 'Documents waiting for your signature: contract, custody, penalty and settlement.'],
    ['اقرأ النص ثم وقّع بإصبعك أو بالفأرة، فيُحفظ التوقيع مع وقته.', 'Read the text, then sign with your finger or mouse; the signature is saved with its time.']] },
  '#/companydocs': { t: ['مستندات المنشأة والسيارات', 'Company documents and vehicles'], s: [
    ['سجّل السجل التجاري والرخص والشهادات والسيارات بتواريخ انتهائها، وأرفق صورها.', 'Record the CR, licences, certificates and vehicles with their expiry dates and attach copies.'],
    ['تظهر التنبيهات في الجرس وصفحة الامتثال قبل الانتهاء بثلاثين يوما.', 'Alerts appear in the bell and on the compliance page 30 days before expiry.']] },
  '#/recurring': { t: ['الفواتير المتكررة', 'Recurring invoices'], s: [
    ['فاتورة تتكرر لعميل كل شهر أو أكثر، كالإيجار أو الصيانة.', 'An invoice that repeats for a customer every month or more, like rent or maintenance.'],
    ['عند موعدها تصدرها بضغطة وتُرحّل كأي فاتورة.', 'When due, issue it with one click and it posts like any invoice.']] },
  '#/customfields': { t: ['الحقول المخصصة', 'Custom fields'], s: [
    ['أضف حقولا خاصة بمنشأتك لملف الموظف أو بطاقة العميل والمورد أو الصنف.', 'Add your own fields to the employee file, the customer/supplier card or the item.'],
    ['تظهر الحقول في النماذج وتُحفظ مع السجل.', 'They appear in the forms and are saved with the record.']] },
  '#/reviews': { t: ['تقييم الأداء', 'Performance reviews'], s: [
    ['تفتح الموارد البشرية دورة تقييم، فيقيّم كل مدير فريقه على أهداف بأوزان مجموعها 100%.', 'HR opens a review cycle; each manager rates the team on goals weighted to 100%.'],
    ['من نافذة التقييم اطلب «تقييم 360» ليقيّم الموظف نفسه ويقيّمه زملاء تختارهم، وتظهر المتوسطات بدون أسماء.', 'From the review, request «360 feedback» so the employee rates themselves and chosen colleagues give views; averages show without names.'],
    ['إذا طُلب رأيك في تقييم 360 تجده أعلى هذه الصفحة.', 'If your opinion is requested for 360 feedback, it is at the top of this page.']] },
  '#/recruit': { t: ['التوظيف', 'Recruitment'], s: [
    ['أضف الوظيفة الشاغرة، وفعّل «تظهر في صفحة الوظائف» لتقبل التقديم عليها من الرابط العام.', 'Add the opening and turn on «Shows on the careers page» to accept applications through the public link.'],
    ['من «صفحة الوظائف» انسخ رابط منشأتك وانشره، فيصل المتقدمون بسيرهم الذاتية إلى قائمة المرشحين.', 'Copy your company\'s link from «Careers page» and share it; applicants arrive with their CVs in the candidates list.'],
    ['حدد موعد المقابلة ورابطها أو مكانها، ثم أرسل «رسالة دعوة المقابلة» بالواتساب أو البريد.', 'Set the interview time and link or place, then send the «interview invitation» by WhatsApp or e-mail.']] },
  '#/permissions': { t: ['الصلاحيات', 'Permissions'], s: [
    ['كل صلاحيات المنشأة في صفحة واحدة: صلاحيات كل شخص، وصلاحيات الأدوار في كل قسم، وجدول بما يراه كل دور.', 'Every permission in one page: each person\'s permissions, role permissions per department, and a map of what each role sees.'],
    ['«تعديل الصلاحيات» يحدد أدوار الشخص وصلاحياته الخاصة، والخاصة تحل محل صلاحيات دوره في المالية والمخزون.', '«Edit permissions» sets a person\'s roles and personal permissions; personal ones replace the role\'s finance and inventory permissions.'],
    ['المالك ومدير النظام لهما كل الصلاحيات. كل قسم يرى أقسامه ونماذجه فقط: الموارد البشرية قسمها، والمالية قسمها والرواتب التي تشترك فيها مع الموارد البشرية. وكل تغيير يُحفظ في سجل التدقيق.', 'The owner and the system admin have every permission. Each department sees its own sections and forms only: HR its own, finance its own plus the payroll it shares with HR. Every change is kept in the audit log.']] },
  '#/support': { t: ['دعم وعد', 'Waad support'], s: [
    ['اكتب سؤالك أو المشكلة، ويصلك رد فريق وعد هنا وعلى بريدك.', 'Write your question or problem; the Waad team replies here and by e-mail.']] },
  '#/kiosks': { t: ['كشك الحضور', 'Attendance kiosk'], s: [
    ['أضف كشكا لكل مدخل واربطه بموقع العمل، ثم افتح رابطه على جهاز لوحي واتركه مفتوحا. من يملك الرابط يفتح الكشك، فلا تنشره.', 'Add a kiosk per entrance tied to its work site, then open its link on a tablet and leave it open. Whoever has the link opens the kiosk, so keep it private.'],
    ['يسجل الموظف برقمه الوظيفي ورمز سري يضعه من «حضوري»، أو تضعه له هنا. خمس محاولات خاطئة خلال ربع ساعة توقف رقمه مؤقتا.', 'Employees clock in with their number and a PIN they set in «My attendance», or you set it here. Five wrong tries in a quarter of an hour pause the number.']] },
  '#/pagreements': { t: ['اتفاقيات الشراء الإطارية', 'Purchase framework agreements'], s: [
    ['سعر متفق عليه مع مورد لفترة، لكل صنف وكمية اختيارية.', 'A price agreed with a supplier for a period, per item, with an optional quantity.'],
    ['عند اختيار الصنف في أمر شراء لهذا المورد يُعبأ السعر المتفق عليه، وترى هنا ما طُلب مقابل الكمية.', 'Picking the item in a purchase order to that supplier fills the agreed price, and here you see what was ordered against the quantity.']] },
  '#/webchat': { t: ['محادثات الزوار', 'Visitor chats'], s: [
    ['فعّل زر المحادثة وضع سطر الشيفرة في موقعك أو شارك الرابط. الزائر يكتب اسمه وسؤاله فيظهر هنا.', 'Switch the chat button on and put the code line in your site or share the link. Visitors write their name and question and it shows here.'],
    ['ردّ من الخانة أسفل المحادثة، وأنهها عند الانتهاء، أو حوّلها إلى تذكرة دعم لمتابعتها.', 'Reply in the box under the chat, end it when done, or turn it into a support ticket to follow up.']] },
  '#/chat': { t: ['المحادثة الداخلية', 'Team chat'], s: [
    ['قنوات للمنشأة كلها، ومحادثات خاصة بين شخصين لا يراها غيرهما.', 'Channels for the whole company and private chats between two people that nobody else sees.'],
    ['الرسائل غير المقروءة تظهر بجانب الاسم وفي التنبيهات. Enter يرسل، وShift+Enter سطر جديد.', 'Unread messages show beside the name and in the alerts. Enter sends, Shift+Enter makes a new line.'],
    ['مدير القسم من «أعضاء محادثة القسم» يُخرج من يشاء أو يجعله يقرأ فقط، ويضيف ضيفا من قسم آخر يقرأ من وقت إضافته. وكل ذلك يظهر لأعضاء المحادثة.', 'From «Members of the department chat» the head takes somebody out or makes them read only, and adds a guest from another department who reads from the time they were added. All of it is shown to the chat\'s members.'],
    ['«محادثة القسم» يراها موظفو القسم ومديره ومن يضيفه المدير، ويطّلع عليها مالك المنشأة. ومن يُضاف أو يُزال يظهر اسمه لأعضائها.', 'The department chat is seen by its employees, its head and whoever the head adds, and the company\'s owner can read it. Whoever is added or removed is shown to its members.'],
    ['«محادثة جديدة» تعرض لك: مديرك، أو قسمك كاملا، أو زميلا تبحث عنه بالاسم. والمحادثات الخاصة والمجموعات لا يراها إلا أعضاؤها.', '«New chat» offers your manager, your whole department, or a colleague you search for by name. Private chats and groups are seen only by their members.']] },
  '#/reportto': { t: ['من تصله التقارير', 'Who gets the reports'], s: [
    ['اضغط «أضف شخصا» وابحث عنه بالاسم، ثم اختر الإدارات التي يصله تقريرها أو «الكل»، ومواعيد وصولها: يومي أو أسبوعي أو شهري وغيرها. المجموعات الجاهزة تختار عنك، مثل المدير المالي: المالية والمبيعات والمشتريات والمخزون.', 'Press «Add a person», find them by name, then choose the departments whose reports they get, or everything, and when: daily, weekly, monthly and so on. The ready sets choose for you, such as the finance manager: finance, sales, purchasing and inventory.'],
    ['«موعد مختلف لكل إدارة» يجعل المالية تصل يوميا مثلا والمخزون شهريا.', '«Different times for each department» sends finance daily, for example, and inventory monthly.'],
    ['إذا كانت الإدارة خارج عمل الشخص المعتاد ينبهك وعد قبل الحفظ، والقرار لك. و«أرسل له الآن» يرسل نسخة تجربة لبريده.', 'If a department is outside the person\'s usual work Waad tells you before saving; the decision is yours. «Send now» e-mails them a trial copy.']] },
  '#/bins': { t: ['مواقع التخزين', 'Warehouse bins'], s: [
    ['أضف رفوف المستودع ثم «تخزين أو نقل» لكل صنف: من غير مخزّن إلى موقع، أو من موقع لآخر.', 'Add the warehouse shelves, then «Put away or move» each item: from unplaced to a bin, or between bins.'],
    ['مكان الصنف سجل مستقل لا يغيّر كمية المخزون ولا قيمته، وما لم يُخزّن في موقع يظهر في عموده.', 'Where an item sits is a separate record that never changes the stock quantity or value; what is not placed shows in its own column.']] },
  '#/picking': { t: ['قوائم التجهيز والتغليف', 'Pick and pack lists'], s: [
    ['أنشئ قائمة من أمر بيع مفتوح (ما لم يُسلّم بعد) أو أصناف يدويا؛ يُقترح لكل صنف الموقع الذي فيه أكثره، وتُرتب حسب الموقع.', 'Make a list from an open sales order (what is not delivered yet) or items by hand; each item gets the bin holding most of it, sorted by bin.'],
    ['أكّد الكميات المجهّزة، ثم التغليف بعدد الصناديق والوزن، ثم «سُلّمت للشحن». إذن التسليم أو الفاتورة يخصم المخزون كالمعتاد.', 'Confirm the picked quantities, then packing with boxes and weight, then «Handed to shipping». The delivery note or invoice takes the stock out as usual.']] },
  '#/reqforms': { t: ['منشئ الطلبات', 'Request builder'], s: [
    ['صمّم طلبا خاصا بمنشأتك: اسمه، وحقوله (نص، رقم، تاريخ، قائمة، نعم/لا)، وما هو إلزامي منها، ومسار اعتماده.', "Design your company's own request: its name, fields (text, number, date, list, yes/no), which are required, and its approval route."],
    ['يظهر للموظفين في «طلباتي» ← «طلبات أخرى»، ويمر بالاعتمادات المعتادة. أوقف النموذج لإخفائه دون حذف طلباته.', 'Employees find it in «My requests» → «Other requests», and it goes through the usual approvals. Make a form inactive to hide it without deleting its requests.']] },
  '#/mydash': { t: ['لوحاتي', 'My dashboards'], s: [
    ['أنشئ لوحة واختر مقاييسها وفترة كل مقياس، ورتّبها بالأسهم.', 'Create a board, choose its measures and each one\'s period, and order them with the arrows.'],
    ['المالك والإدارة والموارد البشرية والمالية يشاركون لوحاتهم مع المنشأة. كل شخص يرى من المقاييس ما تسمح به صلاحياته فقط.', 'The owner, admins, HR and finance can share their boards with the company. Each person sees only the measures their permissions allow.']] },
  '#/storelinks': { t: ['ربط المتاجر', 'Store links'], s: [
    ['إن كان الربط المباشر مع سلة أو زد متاحا يربط المالك أو مدير النظام المتجر من هنا. وإن قالت الشاشة إنه غير متاح بعد فاستخدم «ملفات المتجر».', 'When the direct link with Salla or Zid is available, the owner or system admin links the store here. If the screen says it is not available yet, use «Store files».'],
    ['حدد أولا من يصدر فاتورة العميل: منصة المتجر أو وعد. لا يصدر وعد فاتورة لطلبات المتجر حتى تختار، كي لا تصدر فاتورتان لطلب واحد.', 'First say who issues the customer\'s invoice: the store\'s platform or Waad. Waad issues none until you choose, so one order never gets two invoices.'],
    ['الطلب الجاهز تقبله فيصبح أمر بيع بمجموع المتجر نفسه. والذي ينتظر المراجعة يذكر السبب: صنف غير معروف تختار مقابله مرة واحدة، أو بيانات ناقصة، أو مجموع لا يطابق.', 'Accept a ready order and it becomes a sales order with the store\'s own total. One waiting for review says why: an unknown item you match once, missing details, or a total that does not add up.'],
    ['إرسال الكميات والأسعار إلى المتجر متوقف حتى تفعّله من الإعداد وتختار الأصناف. ابدأ بصنف واحد وتأكد من النتيجة.', 'Sending quantities and prices to the store is off until you turn it on in the settings and choose the items. Start with one item and check the result.']] },
  '#/storebooks': { t: ['مبيعات المتاجر في الدفاتر', 'Store sales in the books'], s: [
    ['تظهر هنا الطلبات التي سُلّمت وتصدر فواتيرها منصة المتجر، لأن وعد لا يسجل إيرادها بنفسه.', 'Orders handed over whose invoices come from the store\'s platform are listed here, because Waad does not record their revenue itself.'],
    ['سجّل قيد يومية من تقرير المنصة، ثم حدد طلباته هنا واضغط «ربط بقيد الإيراد». يذكر وعد الفرق بين القيد ومجموع الطلبات إن وُجد.', 'Record a journal entry from the platform\'s report, then choose its orders here and press «Name the revenue entry». Waad states any difference between the entry and the orders\' sum.'],
    ['خروج البضاعة من المخزون بقيد تكلفة خيار في إعداد المتجر، ويعمل عند إصدار سند التسليم. راجع محاسبك قبل تفعيله.', 'Taking the goods out of stock with a cost entry is an option in the store\'s settings, done when the delivery note is issued. Ask your accountant before turning it on.']] },
  '#/shoporders': { t: ['طلبات المتجر الإلكتروني', 'Online store orders'], s: [
    ['فعّل المتجر من «إعداد المتجر»، واختر الأصناف المعروضة من شاشة الأصناف («يظهر في المتجر الإلكتروني»). السعر يظهر شاملا الضريبة.', 'Switch the store on in «Store settings» and choose the items to show from the items screen («Shown in the online store»). Prices show including VAT.'],
    ['افتح الطلب واقبله فيُنشأ العميل (أو يُعرف من جواله) وأمر البيع بسعر اليوم، أو ارفضه بسبب. لا دفع إلكتروني: تتفق مع العميل على الدفع والتوصيل.', "Open an order and accept it to create the customer (or find them by phone) and the sales order at today's price, or reject it with a reason. No online payment: agree payment and delivery with the customer."]] },
  '#/rentals': { t: ['تأجير المعدات', 'Equipment rental'], s: [
    ['أضف المعدة بأجرة يومها والتأمين، ثم عقد التأجير للعميل بتاريخيه؛ لا يُقبل حجز يتعارض مع آخر.', 'Add the equipment with its daily rate and deposit, then the rental contract for the customer with its dates; clashing bookings are refused.'],
    ['عند الإرجاع تُحسب الأيام من البداية حتى الإرجاع، ويظهر التأخير، ثم «إنشاء الفاتورة». التأمين مسجل على العقد فقط.', 'On return the days from start to return are counted and any delay shown, then «Create the invoice». The deposit is recorded on the contract only.']] },
  '#/fieldjobs': { t: ['الخدمة الميدانية', 'Field service'], s: [
    ['جدول زيارة بالعنوان والموقع على الخريطة والموعد والفني وقائمة الفحص، من تذكرة دعم أو بدونها.', 'Schedule a visit with the address, map location, time, technician and checklist, from a support ticket or not.'],
    ['الفني يحدّثها من «مهامي الميدانية» وينهيها بتقرير وتوقيع العميل أو صورة؛ إنجاز زيارة من تذكرة يحل التذكرة.', "The technician updates it from «My field jobs» and closes it with a report and the customer's signature or a photo; finishing a visit from a ticket resolves the ticket."]] },
  '#/fieldreps': { t: ['الزيارات الميدانية للمندوبين', "Representatives' field visits"], s: [
    ['من «خطط الزيارات» اختر المندوب وأضف عملاءه وأيام كل عميل وترتيبهم، ثم احفظ.', 'In «Visit plans» choose the representative, add their customers with the days and the order, then save.'],
    ['«المتابعة» تبين المخطط وما تم والطلبات التي أُخذت أثناء الزيارة، ومنها تنقل زيارة أو تلغيها.', 'The follow-up tab shows what was planned, what was done and the orders taken during visits; move or cancel a visit from it.']] },
  '#/myvisits': { t: ['زيارات اليوم', "Today's visits"], s: [
    ['اضغط «وصلت» عند العميل، وسجّل «طلب بيع» إن طلب، ثم «تسجيل الخروج» بنتيجة الزيارة وموعد القادمة.', 'Press «Arrived» at the customer, record a sales order if there is one, then check out with the result and the next visit.'],
    ['تعمل الشاشة دون اتصال إن فتحتها مرة وأنت متصل: ما تسجله ينتظر على جوالك ويُرسل وحده، وما يُرفض يبقى بسببه لتصححه.', 'The screen works without a connection once opened online: entries wait on your phone and go by themselves, and a refused one stays with its reason so you can correct it.']] },
  '#/techboard': { t: ['جدول الفنيين', "Technicians' schedule"], s: [
    ['سجّل المهارات وأصحابها من «مهارات الفنيين»، ثم اسحب الزيارة إلى الفني واليوم أو اضغطها واختر من المقترحين.', 'Record the skills and who has them, then drag a visit to a technician and a day, or press it and pick from the suggestions.'],
    ['ينبهك الجدول إن كان الفني مشغولا أو غير متاح أو بلا المهارة المطلوبة قبل أن يحفظ.', 'The board warns before saving if the technician is busy, not available or lacks the required skill.']] },
  '#/trips': { t: ['رحلات التوصيل', 'Delivery trips'], s: [
    ['أنشئ رحلة بمركبة وسائق، وأضف إشعارات التسليم أو أوامر البيع الجاهزة، ورتّب المحطات، ثم اطبع الورقة وأخرج الرحلة.', 'Create a trip with a vehicle and a driver, add the ready delivery notes or sales orders, order the stops, print the sheet and send the trip out.'],
    ['عند العودة أقفلها: تستلم الراجع، وتقرر ما رُفض هل يعاد توصيله أو يُلغى إشعاره، ويُحفظ الملخص.', 'On return close it: receive what came back, decide whether a refused delivery is tried again or its note cancelled, and the summary is kept.']] },
  '#/mytrips': { t: ['رحلاتي', 'My trips'], s: [
    ['محطاتك بالترتيب: سجّل «سُلّمت» أو «سُلّم جزء» أو «رُفض الاستلام» بتوقيع المستلم أو صورة، وتعمل دون اتصال.', 'Your stops in order: record delivered, partly delivered or refused with the signature or a photo; it also works without a connection.']] },
  '#/myjobs': { t: ['مهامي الميدانية', 'My field jobs'], s: [
    ['زياراتك المفتوحة بموعدها وعنوانها وجوال العميل. اضغط «في الطريق» ثم «بدء العمل».', "Your open visits with time, address and the customer's phone. Press «On the way», then «Start work»."],
    ['«إنهاء»: علّم قائمة الفحص واكتب ما تم ودع العميل يوقّع أو التقط صورة. تعذرت؟ اكتب السبب و«تسجيل التعذر».', '«Finish»: tick the checklist, write what was done and let the customer sign or take a photo. Could not finish? Write the reason and «Record failure».']] },
  '#/workcenters': { t: ['مراكز العمل ومسارات التصنيع', 'Work centres and routings'], s: [
    ['أضف مراكز العمل بساعاتها اليومية وتكلفة ساعتها، ثم مراحل تصنيع كل صنف له قائمة مواد ودقائق كل دفعة.', 'Add work centres with their daily hours and hourly cost, then the manufacturing steps of each item with a bill of materials and the minutes per batch.'],
    ['ترى حمل كل مركز من أوامر الإنتاج المفتوحة خلال 14 يوما، وتسجل الدقائق الفعلية لكل موظف من الأمر. تُحمّل تكلفة المراحل على المنتج إذا اخترت ذلك في قائمة مكوّناته (بالزمن المخطط أو الفعلي)، ويمكن جعل مرحلة نقطة فحص لا يُنهى الأمر قبلها.', "See each centre's load from open production orders over 14 days, and record each employee's actual minutes from the order. The cost of the steps is charged to the product when its bill of materials says so (planned or actual time), and a step can be a check point the order cannot finish before."]] },
  '#/mfgplan': { t: ['جدول الإنتاج وحمل المراكز', 'Production schedule and centre load'], s: [
    ['كل أمر مخطط أو مؤكد أو قيد التنفيذ يبدأ من تاريخه، مرحلة بعد مرحلة، ولا يأخذ من مركز في اليوم أكثر من ساعاته. أيام العمل من «إعدادات المخزون والمشتريات».', 'Each planned, confirmed or running order starts on its date, step after step, taking no more than a centre\'s hours a day. Working days come from the stock and purchasing settings.'],
    ['الخانة الحمراء يوم حمله فوق طاقة المركز: اضغطها لترى أوامره، ثم «نقل الموعد» لأحدها.', 'A red cell is a day above the centre\'s capacity: press it to see its orders, then «Move the date» on one of them.']] },
  '#/trace': { t: ['تتبع الدفعات والاستدعاء', 'Batch trace and recall'], s: [
    ['ابحث برقم الدفعة أو الصنف: ترى من أين جاءت (المورد أو أمر الإنتاج)، وما دخلت فيه، ومن اشتراها بعد المرتجع، وما بقي منها.', 'Search by batch number or item: see where it came from (supplier or production order), what it went into, who bought it after returns, and what is left.'],
    ['«فتح استدعاء» يكتب قائمة العملاء والكميات ويحجز الباقي في كل المستودعات. سجّل تبليغ كل عميل وما استُرد، ثم أغلقه بنتيجته.', '«Open a recall» writes the list of customers and quantities and holds what is left in every warehouse. Record each customer\'s notice and what came back, then close it with its result.']] },
  '#/holds': { t: ['المحجوز للجودة', 'Quality holds'], s: [
    ['الكمية المحجوزة تبقى في الرصيد ولا تُباع ولا تُصرف ولا تُحوّل. تأتي من فحص مرفوض أو استدعاء أو صنف ينتظر فحصه أو حجز يدوي.', 'A held quantity stays in the balance and is not sold, issued or transferred. It comes from a refused inspection, a recall, an item waiting for its inspection, or a manual hold.'],
    ['«القرار»: إفراج، أو إفراج بعد إعادة التشغيل، أو إرجاع للمورد، أو إتلاف بتكلفته. لا يفرج عنها وحده من رفضها في الفحص.', '«Decision»: release, release after rework, return to the supplier, or scrap at its cost. Whoever refused it at inspection does not release it alone.']] },
  '#/stockfig': { t: ['مؤشرات المخزون', 'Stock indicators'], s: [
    ['الدوران = تكلفة ما بيع أو استُهلك ÷ متوسط قيمة المخزون، وأيام البقاء والتغطية لكل صنف.', 'Turnover = cost of what was sold or used ÷ average stock value, with days held and cover per item.'],
    ['أعمار المخزون بالشرائح التي تختارها، وتصنيف الأصناف بالقيمة (أ، ب، ج) وبتذبذب الطلب.', 'Stock ages in the groups you choose, and items classed by value (A, B, C) and by how their demand varies.']] },
  '#/breakdowns': { t: ['الأعطال والإصلاح', 'Breakdowns and repairs'], s: [
    ['أي موظف يبلّغ عن آلة توقفت. فريق الصيانة يسند الأمر ويصرف قطع الغيار من المخزون ويغلقه بسبب العطل ووقت عودة الآلة.', 'Any employee reports a machine that stopped. Maintenance assigns the order, issues spare parts from stock and closes it with the cause and the time the machine was back.'],
    ['«التوقفات والتكلفة»: ساعات التوقف ومتوسط الإصلاح والمدة بين عطلين وتكلفة القطع لكل آلة.', '«Downtime and cost»: hours stopped, average repair, time between breakdowns and the cost of parts per machine.']] },
  '#/servcerts': { t: ['شهادات إنجاز الخدمات', 'Service completion certificates'], s: [
    ['في أمر شراء خدمات فُعّل فيه «يُفوتر بشهادة إنجاز»: «شهادة إنجاز» بالكمية المنجزة والحسم وسببه، ويتحقق منها من رأى العمل.', 'On a service order with «billed by completion certificate»: «Completion certificate» with the quantity done and any deduction with its reason, checked by someone who saw the work.'],
    ['لا تُفوتر الخدمة إلا بقدر ما اعتُمد، ولا يعتمد الشهادة من أعدّها.', 'A service is billed only up to what was approved, and whoever prepared the certificate does not approve it.']] },
  '#/stockset': { t: ['إعدادات المخزون والمشتريات', 'Stock and purchasing settings'], s: [
    ['التحويل على خطوتين، والجرد الأعمى، ومنع بيع المنتهي، وحجز المرفوض، وهامش سعر فاتورة المورد، وتكلفة ساعة العمل.', 'Two-step transfers, blind counts, blocking expired stock, holding rejects, the supplier bill price tolerance and the hourly labour cost.'],
    ['طريقة التكلفة: متوسط المنشأة، أو متوسط لكل مستودع، أو الوارد أولا، أو تكلفة معيارية. يبدأ التغيير من اليوم ويبقى المخزون مطابقا للدفاتر.', 'Cost method: company average, average per warehouse, first in first out, or standard cost. The change starts today and the stock keeps agreeing with the books.']] },
};
// the entry for a route: exact, else the longest key it starts with (#/sales/123 → #/sales)
const helpFor = h => { h = (h || '#/home').split('?')[0]; if (HELP[h]) return [h, HELP[h]]; const k = Object.keys(HELP).filter(x => h.startsWith(x + '/')).sort((a, b) => b.length - a.length)[0]; return k ? [k, HELP[k]] : null; };
const hT = p => LANG === 'en' ? (typeof asXL === 'function' && asXL(p[0])) || p[1] || p[0] : p[0];   // a worker's language first (AKX), then English
