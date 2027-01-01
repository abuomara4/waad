void 's';
const AS_EXTRA = [
{ r: '#/parties/customer', t: ['العملاء', 'Customers'], d: ['بيانات العملاء وأرصدتهم ومندوب كل عميل.', 'Customer records, balances and each customer\'s rep.'], b: [['np', 'إضافة عميل', 'Add customer'], ['pim', 'استيراد من Excel', 'Import from Excel']] },
{ r: '#/parties/supplier', t: ['الموردون', 'Suppliers'], d: ['بيانات الموردين وأرصدتهم.', 'Supplier records and balances.'], b: [['np', 'إضافة مورد', 'Add supplier'], ['pim', 'استيراد من Excel', 'Import from Excel']] },
{ r: '#/quotes', t: ['عروض الأسعار', 'Quotations'], d: ['عرض سعر للعميل يتحول إلى أمر بيع ثم فاتورة.', 'A quote for the customer that becomes a sales order and then an invoice.'], b: [['=#/quotes/new', 'عرض سعر جديد', 'New quotation']] },
{ r: '#/orders', t: ['أوامر البيع', 'Sales orders'], d: ['أوامر البيع وما سُلّم منها وما فُوتر.', 'Sales orders, what was delivered and what was invoiced.'], b: [['=#/orders/new', 'أمر بيع جديد', 'New sales order']] },
{ r: '#/sales', t: ['فواتير المبيعات', 'Sales invoices'], d: ['', ''], b: [['=#/sales/new', 'فاتورة مبيعات جديدة', 'New sales invoice']] },
{ r: '#/purchases', t: ['فواتير المشتريات', 'Purchase bills'], d: ['', ''], b: [['=#/purchases/new', 'فاتورة مشتريات جديدة', 'New purchase bill']] }];
const asAKP = () => (typeof AKP !== 'undefined' ? AKP : []).concat(AS_EXTRA);
function asDocs() {
const docs = [], nav = navItems().filter(i => i.h), open = new Set(nav.flatMap(i => [i.h, i.h.split('?')[0]]));
const okRoute = h => !h || ((open.has(h) || open.has(h.split('?')[0])) && (typeof mayOpen !== 'function' || mayOpen(h)));

const scr = asAKP().filter(x => okRoute(x.r)), hasScr = new Set(scr.map(x => x.r));
scr.forEach(x => docs.push({ c: 's', t: x.t, x: [x.d[0] + ' ' + x.b.map(b => b[1]).join(' '), x.d[1] + ' ' + x.b.map(b => b[2]).join(' ')], k: x.b.map(b => b[1] + ' ' + b[2]).join(' '), go: x.r }));
asAKP().filter(x => !okRoute(x.r)).forEach(x => docs.push({ c: 'x', t: x.t, x: x.d, k: x.b.map(b => b[1] + ' ' + b[2]).join(' '), go: x.r }));
nav.forEach(i => { if (!hasScr.has(i.h)) docs.push({ c: 'n', t: [i.t, tr(i.t)], k: i.t + ' ' + tr(i.t), x: ['', ''], go: i.h }); });
if (typeof HELP !== 'undefined') Object.entries(HELP).forEach(([h, v]) => { if (okRoute(h)) docs.push({ c: 'h', t: v.t, steps: v.s, x: [v.s.map(s => s[0]).join(' '), v.s.map(s => s[1]).join(' ')], go: h }); });
const secs = typeof guideSections === 'function' ? guideSections() : Object.keys(typeof GUIDE !== 'undefined' ? GUIDE : {});
if (typeof GUIDE !== 'undefined') Object.entries(GUIDE).filter(([k]) => secs.includes(k)).map(([, g]) => g).forEach(g => (g.items || []).forEach(it => {
let show = true; try { show = !it.when || it.when(); } catch (e) { show = false; }
if (show) docs.push({ c: 'u', t: it.t, steps: it.s, x: [it.s.map(s => s[0]).join(' '), it.s.map(s => s[1]).join(' ')], go: okRoute(it.go) ? it.go : '' }); }));
if (typeof AKB !== 'undefined') AKB.forEach(d => docs.push(d));

return docs.map(d => { const x = AE.docText(d); return Object.assign({}, d, { t: (d.t[0] || '') + ' ' + (d.t[1] || '') + ' ' + asXL(d.t[0]), k: d.k || '', x: (x[0] || '') + ' ' + (x[1] || '') + ' ' + asXL(x[0]), tt: d.t, xx: x }); });
}
const asScreen = h => (h ? asAKP().find(x => x.r === h.split('?')[0]) : null);
function asActs(h, q) {
const sc = asScreen(h); if (!sc || !sc.b.length) return [];
const qt = AE.expand(AE.tokens(q));
return sc.b.map(b => ({ act: b[0][0] === '=' ? 'go:' + b[0].slice(1) : 'click:' + sc.r + ':#' + b[0], label: aT([b[1], b[2] || b[1]]), m: AE.tokens(b[1] + ' ' + (b[2] || '')).reduce((a, t) => a + (qt.get(t) || 0), 0) }))
.sort((a, b) => b.m - a.m);
}
function asIndex() { const key = S.cid + '|' + S.role + '|' + [...(S.roles || [])].join(','); if (!AS.ix || AS.key !== key) { AS.ix = AE.index(asDocs()); AS.key = key; } return AS.ix; }
const AS_KINDS = [['leave', /اجاز|leave|vacation/], ['permit', /استيذان|استاذان|استاذن|(^| )اذن( |$)|permission/], ['punch', /بصمه|ابصم|بصمت|punch/], ['advance', /سلف|advance|loan/],
['expense', /من جيبي|مصاريف|مصروف|مطالب|expense|claim/], ['trip', /رحله عمل|انتداب|business trip/], ['overtime', /اضافي|overtime/], ['remote', /عن بعد|remote/],
['cert', /تعريف|شهاده راتب|certificate/], ['visa', /تاشير|خروج وعود|exit/], ['ticket', /تذكر|ticket/], ['resign', /استقال|resign/], ['purchase', /طلب شراء|purchase request/]];
const AS_WANT = /(نسيت ابصم|نسيت البصمه|محتاج|احتاج|طالب مني|طالبين مني|من جيبي|(?:^| )(?:ابي|ابغي|ابغا|ابا|ودي|بدي|عايز|نفسي)(?: |$)|اريد|اطلب|ارفع|قدم|اسوي|ابدا|كيف اطلب|طلب جديد|want|need|request|apply|submit)/;
async function asIntent(q) {
const n = AE.norm(q), emp = !!S.emp;
if (/^(السلام|سلام|مرحب|هلا|اهلا|صباح|مساء|hi|hello|hey|good (morning|evening))/.test(n) && n.split(' ').length <= 4)
return asCard({ text: aW('أهلا بك. أنا رشيد مساعد وعد، اسألني عن أي شيء في النظام أو في نظام العمل، أو اطلب مني خدمة مثل «أبي أطلب إجازة».', 'Hello. I am Rasheed, the Waad assistant: ask me about anything in the system or the Labor Law, or ask for a service such as «I want to request leave».') });
if (/(شكرا|يعطيك|مشكور|جزاك|thanks|thank you)/.test(n) && n.split(' ').length <= 6) return asCard({ text: aW('العفو، في الخدمة دائما.', 'You are welcome.') });



const who = n.match(/(?:^| )(?:راتب|معاش|رصيد (?:ال)?اجاز(?:ه|ات)|رصيد) ([\u0621-\u064a]{3,})(?: |$)/);
if (who && /(^| )(كم|وش|ايش|عطني|ورني|ابي اعرف)( |$)/.test(n) && !/^(ال|هال|هذا|هذه|هالشهر|شهر|شهري|اخر|سنه|اجاز|بنك|حساب|صندوق|مورد|عميل|حقي|حقتي|عندي|لي$|باقي|متبقي|كامل|اساسي|صافي|رمضان|ساند|تقاعد|وعد|سنوي|مرضي|استاذ|الحين|يوم|كم|وش|متي|حتي|لين|من$|في$|بعد|قبل|لو$|اذا)/.test(who[1]) && !/\d/.test(n)) return isHR() || has('finance') ? asScreenCard('#/employees', '') : asNo();
const mine = /(رصيد|باقي|متبقي|اجازتي|عندي|(^| )لي |balance|left|my |how many)/.test(n + ' ') && !/(يوافق|يعتمد|موظف|موظفين|فريق)/.test(n);
if (emp && !/(قيم|بيع|ابيع|فلوس|راتبي|استقل|يروح|عادي|اشتغل|يحق|يجوز|\d)/.test(n) && ((mine && /(اجاز|leave|vacation)/.test(n)) || /^(كم )?رصيدي( كم)?$/.test(n)) && !/(مرض|وضع|زواج|حج|sick|maternity|hajj)/.test(n)) {
const b = await leaveBalance();   
return asCard({ text: aF("رصيد إجازتك السنوية المتبقي: {0} يوم، واستحقاقك في السنة: {1} يوم.", "Your remaining annual leave is {0} days; you earn {1} days a year.", b.left, b.ent), go: '#/requests', goLabel: aW('اطلب إجازة', 'Request leave'), act: 'req:leave' });
}

if (emp && AS_WANT.test(n) && (!AS_ASK.test(n) || /^نسيت ابصم/.test(n))) { const k = AS_KINDS.find(([, re]) => re.test(n)); if (k && !(k[0] === 'purchase' && !S.canPR)) {
const sub = k[0] === 'leave' ? (/مرض|sick/.test(n) ? 'sick' : /سنوي|annual/.test(n) ? 'annual' : '') : '';
return asCard({ text: aF("أفتح لك نموذج «{0}» الآن، أكمل البيانات واضغط إرسال، ويذهب للاعتماد حسب مسار منشأتك.", "Opening the «{0}» form: fill it in and press Send; it goes for approval along your company's route.", KIND[k[0]] || k[0]), act: 'req:' + k[0] + (sub ? ':' + sub : ''), auto: true });
} }

if (emp && /((^| )(طلبي|طلباتي)( |$)|وين وصل|حاله طلب|my request|request status)/.test(n)) {
const rs = await db.get('requests', { employee_id: 'eq.' + S.emp, select: 'kind,status,route,step,created_at', order: 'created_at.desc', limit: 3 });
if (!rs.length) return asCard({ text: aW('ليس لديك طلبات بعد.', 'You have no requests yet.'), go: '#/requests', goLabel: aW('طلباتي', 'My requests') });
return asCard({ text: aW('آخر طلباتك:', 'Your latest requests:'), list: rs.map(r => `${tr(KIND[r.kind] || r.kind)} · ${tr((STATUS[r.status] || [r.status])[0])}${r.status === 'pending' && r.route ? ' · ' + aW('عند', 'with') + ' ' + tr(STEP[r.route[r.step]] || '') : ''} · ${saT(r.created_at).slice(0, 10)}`), go: '#/requests', goLabel: aW('طلباتي', 'My requests') });
}

if (/(اعتماد|اعتمادات|موافق|approv)/.test(n) && /(كم|عندي|بانتظار|عالق|معلق|pending|waiting|how many)/.test(n) && navItems().some(i => i.h === '#/approvals')) {
const c = NAVC.approvals || 0;
return asCard({ text: c ? aF("عدد الطلبات بانتظار اعتمادك: {0}.", "{0} requests are waiting for your approval.", c) : aW('لا توجد طلبات بانتظار اعتمادك الآن.', 'Nothing is waiting for your approval now.'), go: '#/approvals', goLabel: aW('الاعتمادات', 'Approvals') });
}

const dd = await asData(q, n); if (dd) return dd;

if ((isHR() || has('finance')) && /(غادر|طلع من|طلعو|مشي من|ترك العمل|تركو العمل|انتهت خدمت|استقالو|استقال (هالسنه|هالشهر|هذه السنه|هذا الشهر)|leavers|(employees|staff|people|many) left|resigned)/.test(n) && /(كم|عدد|how many)/.test(n)) {
const yr = /(السنه|العام|سنه|year)/.test(n), r = await hrRef(today().slice(0, yr ? 4 : 7) + (yr ? '-01-01' : '-01'), today());
if (r) return asCard({ text: yr ? aF('غادر هذه السنة: {0}، والتحق: {1}.', 'Left this year: {0}; joined: {1}.', r.leavers, r.joiners) : aF('غادر هذا الشهر: {0}، والتحق: {1}.', 'Left this month: {0}; joined: {1}.', r.leavers, r.joiners), go: '#/hrdash', goLabel: aW('لوحة الموارد البشرية', 'HR dashboard') });
}
if ((isHR() || has('finance')) && /((كم|عدد) (ال)?(موظف|عامل|عمال)|how many (employees|staff|people)|headcount)/.test(n)) {
const ref = await hrRef(null, today()); if (!ref) return asNo();
return asCard({ text: aF("عدد الموظفين على رأس العمل: {0}، منهم {1} سعوديون.", "{0} employees in service, {1} of them Saudi.", ref.headcount, ref.saudi), go: '#/employees', goLabel: aW('الموظفون', 'Employees') });
}
if (!(isHR() || has('finance')) && /((كم|عدد) (ال)?(موظف|عامل|عمال)|how many (employees|staff)|headcount)/.test(n))
return asCard({ text: aW('أعداد الموظفين وبياناتهم عند الموارد البشرية والإدارة، وليست ضمن صلاحيات حسابك.', 'Headcount and staff records are for HR and management; they are not within your account\'s permissions.') });

if (isHR() && /(اضيف|اضافه|ادخل|اسجل|ابي اسجل|add|new) (an? )?(new )?(موظف|employee)/.test(n))
return asCard({ text: aW('أفتح لك نموذج إضافة موظف: الاسم والرقم الوظيفي والراتب الأساسي تكفي للبداية، والباقي تكمله لاحقا.', 'Opening the add-employee form: the name, employee number and basic salary are enough to start.'), act: 'click:#/employees:#ne', auto: true });

if (can('sales') && /(متاخر|مستحق|غير مسدد|ما دفع|ما سدد|لم يسدد|ديون|تحصيل|overdue|unpaid|owed)/.test(n) && /(فاتور|فواتير|عميل|عملاء|تحصيل|ديون|invoice|customer|collect)/.test(n)) {
const rows = await db.rpc('overdue_customers', { p_company: S.cid }), tot = rows.reduce((a, c) => a + n0(c.overdue), 0);
return asCard({ text: rows.length ? aF("عدد العملاء الذين تجاوزت فواتيرهم موعد السداد: {0}، بمجموع {1} ريال.", "{0} customers have invoices past due, {1} SAR in total.", rows.length, moneyN(tot)) : aW('لا توجد فواتير متأخرة السداد.', 'No invoices are past due.'),
list: rows.slice(0, 3).map(c => `${c.name || c.party_name || ''} · ${moneyN(n0(c.overdue))}`), go: '#/dunning', goLabel: aW('تحصيل المتأخرات', 'Collections') });
}

if (/^(افتح|روح|ودني|وديني|اعرض|ابي اروح|open|go to|show)(\s|$)/.test(n)) {
const r = AE.search(asIndex(), q.replace(/^\s*(go to|ابي اروح|\S+)\s*/i, ''), 8).filter(x => x.d.c === 'n' || x.d.c === 'h').find(x => x.d.go);
if (r) return asCard({ text: aW('تفضل:', 'Here it is:'), title: r.d.tt, go: r.d.go, goLabel: aW('افتح', 'Open'), auto: true });
}
return null;
}
const AS_GOT = { sub: ['النوع', 'Type'], from: ['من', 'From'], to: ['إلى', 'To'], days: ['عدد الأيام', 'Days'], day: ['اليوم', 'Day'], hours: ['عدد الساعات', 'Hours'], time: ['الوقت', 'Time'], part: ['الوقت', 'Time'], why: ['السبب', 'Reason'], what: ['البيان', 'What for'], aim: ['الغرض', 'Purpose'],
dest: ['الوجهة', 'Destination'], amount: ['المبلغ', 'Amount'], inst: ['عدد الأقساط', 'Instalments'], pin: ['وقت الحضور', 'Clock-in time'], pout: ['وقت الانصراف', 'Clock-out time'], ptime: ['وقت الحضور أو الانصراف، صباحا أو مساء', 'The clock-in or clock-out time, morning or evening'] };
const AS_DOW = [['الأحد', 'Sunday'], ['الاثنين', 'Monday'], ['الثلاثاء', 'Tuesday'], ['الأربعاء', 'Wednesday'], ['الخميس', 'Thursday'], ['الجمعة', 'Friday'], ['السبت', 'Saturday']];
const asDay = d => aW(...AS_DOW[new Date(d + 'T00:00:00Z').getUTCDay()]) + ' ' + d;
const asSub = s => { if (s === 'annual_out') return aW('إجازة سنوية خارجية', 'Annual leave abroad'); const l = (cache.lt || []).find(x => x.code === s) || {}; return l.name_ar ? aW(l.name_ar, l.name_en || tr(l.name_ar)) : s; };
const asAsk = x => ({ two: () => aF('اليوم الذي ذكرته يحتمل تاريخين. أيهما تقصد؟', 'The day you named may be either of two dates. Which one do you mean?'), which: () => aF('ذكرت أكثر من يوم: {0} و{1}. اكتب اليوم الذي تريده، أو من يوم إلى يوم.', 'You named more than one day: {0} and {1}. Write the day you want, or from one day to another.', new String(asDay(x.a)), new String(asDay(x.b))),
apart: () => aF('هل تريد يومين منفصلين ({0} و{1}) أم كل ما بينهما؟ اليومان المنفصلان طلبان. اكتب «من يوم إلى يوم» أو يوما واحدا.', 'Two separate days ({0} and {1}), or everything between them? Two separate days are two requests. Write «from … to …» or one day.', new String(asDay(x.a)), new String(asDay(x.b))),
past: () => aF('{0} تاريخ مضى. اكتب التاريخ الصحيح.', '{0} is in the past. Write the right date.', new String(asDay(x.a))), future: () => aF('{0} لم يأت بعد. اكتب يوم البصمة المنسية.', '{0} has not come yet. Write the day of the forgotten punch.', new String(asDay(x.a))),
order: () => aF('النهاية {1} قبل البداية {0}. اكتب التاريخين من جديد: من يوم إلى يوم.', 'The end {1} comes before the start {0}. Write both dates again: from one day to another.', new String(asDay(x.a)), new String(asDay(x.b))), bad: () => aW('هذا التاريخ غير موجود في التقويم. اكتبه من جديد.', 'This date is not in the calendar. Write it again.'),
count: () => aF('كتبت {0} يوم، وبين التاريخين {1} يوم. اكتب التاريخين الصحيحين.', 'You wrote {0} days, but the two dates make {1} days. Write the right dates.', x.n, x.m), week: () => aW('أي أيام بالضبط؟ اكتب من يوم إلى يوم.', 'Which days exactly? Write from one day to another.'),
half: () => aW('الإجازة بالأيام الكاملة. لجزء من اليوم اطلب استئذانا واكتب عدد الساعات.', 'Leave is taken in full days. For part of a day ask for a permission and write the hours.'), hours: () => aF('كتبت {0} ساعة، والوقت الذي ذكرته {1} ساعة. كم ساعة تريد؟', 'You wrote {0} hours, but the time you gave is {1} hours. How many hours do you want?', x.n, x.m),
permit: () => aW('الاستئذان من نصف ساعة إلى 4 ساعات. كم ساعة تريد؟ لأكثر من ذلك اطلب إجازة.', 'A permission is half an hour to 4 hours. How many hours do you want? For more, ask for leave.'), ot: () => aW('ساعات العمل الإضافي في الطلب حتى 12 ساعة. كم ساعة تريد؟', 'Overtime in one request is up to 12 hours. How many hours do you want?'),
inst: () => aW('الأقساط من 1 إلى 24. على كم قسط تريدها؟', 'Instalments are 1 to 24. Over how many do you want it?'), sum: () => aF('ذكرت مبلغين: {0} و{1}. اكتب مبلغ هذا الطلب وحده.', 'You gave two amounts: {0} and {1}. Write the amount of this request only.', moneyN(x.a), moneyN(x.b)) }[x.c] || (() => ''))();
const asGotV = (c, v) => (['from', 'to', 'day'].includes(c) ? asDay(v) : c === 'sub' ? asSub(v) : c === 'amount' ? moneyN(v) + ' ' + aW('ريال', 'SAR') : c === 'time' ? v.join(' - ') : String(v));
async function asPrep(q) {
const cm = DOP.cmd(q); if (cm) { AS.prep = null; return asCmd(cm); }
const o = { today: today(), hijri: typeof hijriToG === 'function' ? hijriToG : null }, pv = AS.prep; AS.prep = null; if (!S.emp) return null;
const r = (pv && pv.co === S.cid && DOP.read(q, o, pv.r)) || DOP.read(q, o); if (!r || !r.has) return null;
if ((r.k === 'punch' && !(S.company && S.company.att_enabled)) || (r.k === 'visa' && !(S.myEmp && S.myEmp.is_saudi === false)) || !mayOpen('#/requests')) return null;
if (r.k === 'leave') await LEAVE_TYPES().catch(() => []);
AS.prep = { co: S.cid, r }; const list = r.got.map(([c, v]) => aW(...AS_GOT[c]) + ': ' + asGotV(c, v)), kind = new String(aW(KIND[r.k], tr(KIND[r.k])));
if (r.ask.length) { const x = r.ask[0]; return asCard({ text: aF('فهمت أنك تريد «{0}».', 'You want «{0}».', kind) + ' ' + asAsk(x), opts: (x.opts || []).map(([d, t]) => ({ t: asDay(d), say: t })), go: '#/requests', goLabel: aW('طلباتي', 'My requests') }); }
const id = (AS.forms = AS.forms || []).push(r) - 1;
return asCard({ text: aF('هذا ما فهمته لطلب «{0}»:', 'This is what I understood for «{0}»:', kind), list, tail: (r.miss.length ? aW('ينقص', 'Missing') + ': ' + r.miss.map(c => aW(...AS_GOT[c])).join(aEn() ? ', ' : '، ') + '. ' + aW('اكتبه هنا أو أكمله في النموذج.', 'Write it here or complete it in the form.') + ' ' : '') + aW('أعبئ النموذج، وأنت تراجعه وترسله.', 'I fill in the form; you review it and send it.'), act: 'prep:' + id, go: '#/requests', goLabel: aW('جهّز الطلب', 'Prepare the request') });
}
async function asCmd(c) {
if (c.c === 'pay') { if (!(isHR() || has('finance') || hrCan('hr_pay_prep') || hrCan('hr_pay'))) return asNo(); const h = VIEWS['#/payhelp'] ? '#/payhelp' : '#/payroll'; if (!mayOpen(h)) return asClosed(h, (asScreen('#/payroll') || { t: '' }).t);
return asCard({ text: h === '#/payhelp' ? aW('أفتح لك مراجعة المسير: كل ملاحظة ومعها سببها، والقرار لك.', 'Opening the payroll review: every remark with its reason, and the decision is yours.') : aW('أفتح لك مسير الرواتب.', 'Opening the payroll.'), go: h, goLabel: aW('افتح', 'Open'), auto: true }); }
if (!(isHR() || hrCan('hr_recruit'))) return asNo(); if (!mayOpen('#/hirehelp')) return asClosed('#/recruit', (asScreen('#/recruit') || { t: '' }).t);
const ops = await db.get('job_openings', { company_id: 'eq.' + S.cid, status: 'eq.open', select: 'id,title,title_en', order: 'created_at.desc' }), key = s => DOP.norm(s).t.split(' ').map(w => w.replace(/^(?:وال|لل|ال)/, '')).filter(Boolean), w = key(c.job);
if (!ops.length) return asCard({ text: aW('لا توجد وظيفة شاغرة مفتوحة الآن.', 'There is no open job opening now.'), go: '#/recruit', goLabel: aW('التوظيف', 'Recruitment') });
const nm = x => (aEn() && x.title_en) || x.title, all = x => { const t = key(x.title + ' ' + (x.title_en || '')); return w.every(y => t.includes(y)); }, hit = w.length ? ops.filter(all) : ops, same = w.length ? hit.filter(x => key(x.title).join(' ') === w.join(' ') || key(x.title_en || '').join(' ') === w.join(' ')) : [], one = same.length === 1 ? same : hit;
if (one.length === 1) return asCard({ text: c.c === 'sort' ? aF('أفتح لك فرز المتقدمين على «{0}». أرتبهم حسب متطلبات الوظيفة، والقرار لك.', 'Opening the applicants for «{0}», sorted by the job\'s requirements. The decision is yours.', new String(nm(one[0]))) : aF('أفتح لك ترتيب مقابلات «{0}». أقترح الأوقات المتاحة، وأنت تعتمدها.', 'Opening the interviews for «{0}». I propose the free times and you approve them.', new String(nm(one[0]))), go: `#/hirehelp?o=${one[0].id}&do=${c.c}`, goLabel: aW('افتح', 'Open'), auto: true });
return asCard({ text: one.length ? aW('على أي وظيفة؟', 'Which job opening?') : aW('لم أجد وظيفة مفتوحة بهذا الاسم. اختر من المفتوحة:', 'I found no open job with this name. Choose from the open ones:'), opts: (one.length ? one : ops).slice(0, 12).map(x => ({ t: nm(x), href: `#/hirehelp?o=${x.id}&do=${c.c}` })) });
}
const asNav = h => navItems().some(i => i.h === h);
const asHRD = async () => (AS_HRD && Date.now() - AS_HRD.t < 60000 ? AS_HRD.d : (AS_HRD = { t: Date.now(), d: await db.rpc('hr_dashboard', { p_company: S.cid }) }).d);
const asDT = k => { const a = (typeof DOC_T !== 'undefined' && DOC_T[k]) || k || ''; return aW(a, tr(a)); };
const asNo = () => asCard({ text: aW('هذه المعلومة ليست ضمن صلاحيات حسابك. إن كنت تحتاجها فاطلبها من الموارد البشرية أو مالك المنشأة.', 'This is not within your account\'s permissions. If you need it, ask HR or the company owner.') });
const asNums = q => [...String(q).replace(/[\u0660-\u0669]/g, d => d.charCodeAt(0) - 0x0660).replace(/[\u06F0-\u06F9]/g, d => d.charCodeAt(0) - 0x06F0).replace(/(\d),(?=\d{3})/g, '$1')
.matchAll(/(\d+(?:\.\d+)?)\s*([^\d\s]*)/g)].map(m => ({ v: +m[1], w: AE.norm(m[2] || '') }));
async function asData(q, n) {
const today_ = /(اليوم|الحين|الان|هلحين|today|now)/.test(n), hrd = isHR() || has('finance');
const hrQ = re => re.test(n);

if (S.emp && /(اقامتي|جوازي|رخصتي|هويتي|وثايقي|مستنداتي|my iqama|my passport|my documents?)/.test(n)) {
const ds = await db.get('employee_documents', { employee_id: 'eq.' + S.emp, select: 'doc_type,expiry_date', order: 'expiry_date.asc' });
return asCard({ text: ds.length ? aW('وثائقك المسجلة وتواريخ انتهائها:', 'Your documents on file and when they expire:') : aW('لا توجد وثائق مسجلة لك. يسجلها قسم الموارد البشرية.', 'No documents are on file for you; HR records them.'),
list: ds.map(d => `${asDT(d.doc_type)} · ${d.expiry_date ? fdate(d.expiry_date) : aW('بلا تاريخ', 'no date')}`), go: '#/emp', goLabel: aW('ملفي', 'My file') });
}
if (S.emp && /(عقدي|my contract)/.test(n) && !/(استقيل|استقال|اترك|فصل|طرد|انهو|انهي|تعويض|اشعار|يحق|يجوز|يقدر|اذا|لو |وش علي|ايش علي|resign|quit|fire|terminat|compensat|notice|can )/.test(n)) {
const [c] = await db.get('contracts', { employee_id: 'eq.' + S.emp, select: 'contract_type,start_date,end_date', order: 'start_date.desc', limit: 1 });
return asCard({ text: !c ? aW('لا يوجد عقد مسجل لك. يسجله قسم الموارد البشرية.', 'No contract is on file for you; HR records it.') : c.end_date ? aF('عقدك محدد المدة، بدأ في {0} وينتهي في {1}.', 'Your contract is fixed-term: it started on {0} and ends on {1}.', fdate(c.start_date), fdate(c.end_date)) : aF('عقدك غير محدد المدة، بدأ في {0}.', 'Your contract is open-ended; it started on {0}.', fdate(c.start_date)), go: '#/emp', goLabel: aW('ملفي', 'My file') });
}

if (hrQ(/(مين|من|اسماء|who|names)/) && hrQ(/(غايب|غايبين|غياب|ما داوم|ما حضر|absent)/)) {
if (!hrd) return asNo();
const [rows, em] = await Promise.all([db.rpc('att_sheet', { p_company: S.cid, p_from: today(), p_to: today() }), employeesMap(true)]);

const ab = rows.filter(r => r.status === 'absent' || r.status === 'pending'), nm = id => { const e = em[id]; return e ? ((LANG === 'en' && e.full_name_en) || e.full_name) : ''; };
return asCard({ text: ab.length ? aF('لم يسجّل حضورا اليوم حتى الآن: {0}.', 'Not clocked in today so far: {0}.', ab.length) : aW('سجّل الجميع حضورهم اليوم، أو لا يوجد دوام.', 'Everyone has clocked in today, or it is not a working day.'), list: ab.slice(0, 10).map(r => nm(r.employee_id)), go: '#/att', goLabel: aW('الحضور', 'Attendance') });
}

if (hrQ(/(حاضر|حضور|غايب|غايبين|غياب|داوم( |$)|present|absent|attendance)/) && (today_ || /(كم|مين|من|who|how many)/.test(n)) && !/(سياسه|نظام|ماده|كيف|how to)/.test(n)) {
if (!hrd) return asNo();
const t = (await asHRD()).today || {}, ab = Math.max(0, n0(t.expected) - n0(t.present));   
return asCard({ text: aF("حضور اليوم: {0} من {1}، متأخرون {2}، في إجازة {3}، ولم يسجّل حضورا بعد {4}.", "Today: {0} of {1} present, {2} late, {3} on leave, {4} not clocked in yet.", n0(t.present), n0(t.expected), n0(t.late), n0(t.leave), ab), go: '#/att', goLabel: aW('الحضور', 'Attendance') });
}
if (hrQ(/(متاخر|تاخير|تاخر|late)/) && !/(^| )(تاخرت|تاخيري|تاخيراتي)( |$)|my late|was i late/.test(n) && (today_ || /(كم|مين|من|who|how many)/.test(n)) && !/(خصم|ماده|نظام|سياسه|deduct|عميل|عملاء|فاتور|فواتير|سداد|تحصيل|مورد|customer|invoice|payment|supplier|overdue)/.test(n)) {
if (!hrd) return asNo();

const [rows, em] = await Promise.all([db.rpc('att_sheet', { p_company: S.cid, p_from: today(), p_to: today() }), employeesMap(true)]);
const lt = rows.filter(r => n0(r.late_min) > 0).sort((a, b) => n0(b.late_min) - n0(a.late_min)), nm = id => { const e = em[id]; return e ? ((LANG === 'en' && e.full_name_en) || e.full_name) : ''; };
return asCard({ text: aF("المتأخرون اليوم: {0}.", "Late today: {0}.", lt.length), list: lt.slice(0, 10).map(r => `${nm(r.employee_id)} · ${aF("{0} دقيقة", "{0} min", n0(r.late_min))}`), go: '#/att', goLabel: aW('الحضور', 'Attendance') });
}
if (hrQ(/(اجاز|مجاز|leave|vacation)/) && today_ && /(مين|من|كم|who|how many)/.test(n) && !/(رصيد|رصيدي|اجازتي|balance)/.test(n)) {
if (!hrd) return asNo();
const t = (await asHRD()).today || {};
return asCard({ text: aF("في إجازة اليوم: {0}.", "On leave today: {0}.", n0(t.leave)), go: '#/leavecal', goLabel: aW('تقويم الإجازات', 'Leave calendar') });
}

if (hrQ(/(توطين|نطاقات|نسبه السعود|كم (واحد |موظف )?سعودي|السعوديين|saudization|nitaqat)/) && !/(ماده|كيف|how)/.test(n)) {
if (!hrd) return asNo();

const ref = await hrRef(null, today()), d = ref ? { active: ref.headcount, saudi: ref.saudi } : await asHRD(), nt = await db.rpc('nit_now', { p_company: S.cid }).catch(() => null), p = nt && nt.pct != null ? r2(nt.pct) : (d.active ? r2(d.saudi / d.active * 100) : 0);
return asCard({ text: aF("السعوديون {0} من {1} على رأس العمل، ونسبة نطاقات الموزونة {2}%. التقدير التفصيلي للنطاق في صفحة نطاقات.", "{0} of {1} employees are Saudi; the Nitaqat weighted ratio is {2}%. The band estimate is on the Nitaqat page.", d.saudi, d.active, p), go: '#/nitaqat', goLabel: aW('نطاقات والتوطين', 'Nitaqat') });
}
if (hrQ(/(تحت التجربه|فتره التجربه|في التجربه|بالتجربه|probation)/) && /(كم|مين|من|who|how many)/.test(n) && !/(مده|ماده|كم يوم|how long)/.test(n)) {
if (!hrd) return asNo();
const d = await asHRD();
return asCard({ text: aF("تحت فترة التجربة الآن: {0}.", "On probation now: {0}.", n0(d.probation)), go: '#/docs', goLabel: aW('المستندات والعقود', 'Documents and contracts') });
}
if (hrQ(/(دوران|turnover)/)) {
if (!hrd) return asNo();
const d = await hrRef(null, today()) || await asHRD();
return asCard({ text: aF("معدل دوران الموظفين في آخر 12 شهرا: {0}%.", "Staff turnover over the last 12 months: {0}%.", d.turnover), go: '#/hrdash', goLabel: aW('لوحة الموارد البشرية', 'HR dashboard') });
}
if (hrQ(/(اخلاء طرف|اخلاءات|clearance)/) && /(كم|مين|ناقص|مفتوح|open|how many)/.test(n)) {
if (!hrd) return asNo();
const d = await asHRD();
return asCard({ text: aF("إخلاءات طرف غير مكتملة: {0}.", "Open clearances: {0}.", n0(d.clearance_open)), go: '#/clearance', goLabel: aW('إخلاء الطرف', 'Clearance') });
}
if (hrQ(/(عدد|كم|توزيع|حسب|how many|employees)/) && hrQ(/((حسب|كل) (ال)?(قسم|اداره)|بالاقسام|في كل قسم|by department|per department)/)) {
if (!hrd) return asNo();
const d = await asHRD(), nm = x => (LANG === 'en' && x.name_en) || x.name;
return asCard({ text: aW('الموظفون حسب القسم:', 'Employees by department:'), list: (d.by_dept || []).map(x => `${x.name === '—' ? aW('بلا قسم', 'No department') : nm(x)}: ${x.n}`), go: '#/hrdash', goLabel: aW('لوحة الموارد البشرية', 'HR dashboard') });
}
if (hrQ(/(مسير|الرواتب|رواتب الموظفين|payroll)/) && /(كم|تكلفه|اجمالي|اخر|total|cost|last)/.test(n) && !/(راتبي|قسيمتي|مدد|ملف|ارفع|نزل لي|اخر راتب|my )/.test(n)) {
if (!hrd) return asNo();
const last = ((await asHRD()).payroll || []).slice(-1)[0];
if (!last) return asCard({ text: aW('لم يُعتمد مسير رواتب بعد.', 'No payroll has been approved yet.'), go: '#/payroll', goLabel: aW('مسير الرواتب', 'Payroll') });
return asCard({ text: aF("آخر مسير ({0}): الإجمالي {1} ريال، والصافي {2} ريال، وحصة المنشأة في التأمينات {3} ريال.", "Last payroll ({0}): gross {1} SAR, net {2} SAR, employer GOSI {3} SAR.", last.p, moneyN(n0(last.gross)), moneyN(n0(last.net)), moneyN(n0(last.employer_gosi))), go: '#/payroll', goLabel: aW('مسير الرواتب', 'Payroll') });
}

if (hrQ(/(اقام|جواز|رخص|وثيق|وثائق|مستند|عقود|عقد|iqama|passport|permit|document|contract)/) && hrQ(/(تنتهي|ينتهي|منتهي|انتهت|قربت|قريب|تخلص|expir|ending|due)/) && !/(اقامتي|جوازي|عقدي|سجل تجاري|السجل التجاري|بلديه|المنشاه|my )/.test(n)) {
if (!isHR()) return asNo();
const days = /(60|ستين|شهرين)/.test(n) ? 60 : /(90|تسعين|ثلاث شهور|3 شهور)/.test(n) ? 90 : 30;
const [al, em] = await Promise.all([db.rpc('doc_alerts', { p_company: S.cid, p_within: days }), employeesMap(true)]);

const wantC = /(عقود|عقد|contract)/.test(n), wantD = /(اقام|جواز|رخص|وثيق|وثائق|مستند|iqama|passport|permit|document)/.test(n), wantI = /(اقام|iqama)/.test(n) && !/(جواز|رخص|وثيق|وثائق|مستند|passport|permit|document)/.test(n);
const list = al.filter(a => a.level !== 'missing' && a.kind !== 'missing' && (wantC && wantD ? (a.kind === 'doc' || a.kind === 'contract') : wantC ? a.kind === 'contract' : a.kind === 'doc' && (!wantI || a.label === 'iqama'))), exp = list.filter(a => a.level === 'expired').length;
const nm = id => { const e = em[id]; return e ? ((LANG === 'en' && e.full_name_en) || e.full_name) : ''; };
return asCard({ text: list.length ? (wantC && wantD ? aF("مستندات وعقود منتهية أو تنتهي خلال {0} يوما: {1} (منها {2} منتهية).", "{1} documents and contracts expired or ending within {0} days ({2} already expired).", days, list.length, exp)
: wantC ? aF('عقود منتهية أو تنتهي خلال {0} يوما: {1} (منها {2} منتهية).', '{1} contracts expired or ending within {0} days ({2} already expired).', days, list.length, exp) : aF('مستندات منتهية أو تنتهي خلال {0} يوما: {1} (منها {2} منتهية)، دون العقود.', '{1} documents expired or ending within {0} days ({2} already expired), contracts not counted.', days, list.length, exp)) : aF("لا مستندات ولا عقود تنتهي خلال {0} يوما.", "Nothing ends within {0} days.", days),
list: list.slice(0, 6).map(a => `${nm(a.employee_id)} · ${asDT(a.label || a.kind)} · ${a.level === 'expired' ? aW('منتهية', 'expired') : aF("بعد {0} يوما", "in {0} days", a.days_left)}`), go: '#/docs', goLabel: aW('المستندات والعقود', 'Documents and contracts') });
}
if (/(ورني|وريني|عطني|كم|ابي اشوف|show me) راتب (زميلي|زميلتي|صاحبي|مديري|المدير|فلان)/.test(n) && !isHR()) return asNo();
if (/(اعدل|اغير|ازيد|ارفع|زود|change|raise) (راتبي|my (salary|pay))/.test(n) && !isHR()) return asNo();

if (/(راتب|رواتب|معاش) (ال)?(مدير|موظف|زميل|محاسب|سالم|احمد|محمد)/.test(n) && /(كم|وش|ايش|زميل)/.test(n) && !/\d/.test(n)) return isHR() || has('finance') ? asScreenCard('#/employees', q) : asNo();

if (S.emp && /(راتبي|نزل لي|اخر راتب|راتب (هذا )?الشهر|قسيمتي|قسيمه راتبي|معاشي|صافي راتبي|my salary|my pay|payslip)/.test(n)) {
const lines = await db.get('payroll_lines', { employee_id: 'eq.' + S.emp, select: 'run_id,net,gross' });
const runs = lines.length ? await db.get('payroll_runs', { id: 'in.(' + lines.map(l => l.run_id).join(',') + ')', select: 'id,year,month,status' }) : [];
const rm = {}; runs.forEach(r => rm[r.id] = r);
const last = lines.map(l => Object.assign({}, l, { r: rm[l.run_id] })).filter(l => l.r && l.r.status !== 'draft').sort((a, b) => (b.r.year * 12 + b.r.month) - (a.r.year * 12 + a.r.month))[0];
return asCard({ text: last ? aF("صافي راتبك لشهر {0}/{1}: {2} ريال.", "Your net pay for {0}/{1}: {2} SAR.", last.r.month, last.r.year, moneyN(n0(last.net))) : aW('لا توجد قسيمة راتب معتمدة لك بعد.', 'There is no approved payslip for you yet.'), go: '#/payslips', goLabel: aW('قسائم الراتب', 'Payslips') });
}

if (/(ضريب|القيمه المضافه|vat)/.test(n) && /(كم|مستحق|علينا|الاقرار|this|due|payable|how much)/.test(n) && !/(ماده|نسبه|كيف|how)/.test(n)) {
if (!(can('vat') || can('reports'))) return asNo();
const d = new Date(today() + 'T12:00:00Z'), qs = new Date(Date.UTC(d.getUTCFullYear(), Math.floor(d.getUTCMonth() / 3) * 3, 1)).toISOString().slice(0, 10);
const [v] = await db.rpc('vat_summary', { p_company: S.cid, p_from: qs, p_to: today() });
return asCard({ text: aF("ضريبة القيمة المضافة من {0} حتى اليوم: المحصلة {1} ريال، والمدفوعة {2} ريال، والصافي {3} ريال.", "VAT from {0} to today: output {1} SAR, input {2} SAR, net {3} SAR.", qs, moneyN(n0(v && v.output_vat)), moneyN(n0(v && v.input_vat)), moneyN(n0(v && v.net_vat))), go: '#/reports?r=vat', goLabel: aW('إقرار الضريبة', 'VAT return') });
}



const mk = /(مبيعات|المبيعات|بعنا|sales|did we sell|we sold)/.test(n) ? 'sales' : /(مشتريات|المشتريات|اشترينا|purchases?)/.test(n) ? 'purch' : /(تحصيل|التحصيل|حصلنا|المقبوضات|collections?|collected)/.test(n) ? 'coll'
: /(مصروفات|المصروفات|مصاريف|المصاريف|صرفنا|expenses?)/.test(n) ? 'exp' : /(صافي الربح|صافي ربح|الارباح|الربح|ربحنا|خسرنا|ارباح|خسار|net profit|profit|loss)/.test(n) && !/(هامش|نسبه|حاسب|كيف|margin|how (to|do i|is|can))/.test(n) ? 'profit' : null;
if (mk && (mk === 'profit' || /(كم|اجمالي|مجموع|قارن|مقارنه|مقابل|الشهر|اليوم|السنه|الربع|الاسبوع|total|how much|compare|vs|month|today|year|quarter|week)/.test(n)) && !/(ضريب|vat|ماده|كيف|how to)/.test(n)) {
if ((mk === 'sales' && !can('sales')) || (mk === 'purch' && !can('purch')) || (mk === 'coll' && !(can('sales') || can('reports'))) || (['exp', 'profit'].includes(mk) && !can('reports'))) return asNo();
const fe = n0((S.company || {}).fy_end_month) || 12, td = today();
let P = RPX.askPeriod(n, td, fe);
if (!P.explicit && mk === 'profit') P = Object.assign({}, P, { from: RPX.fyBounds(td, fe)[0] });   
const [brs, pts] = await Promise.all([db.get('branches', { company_id: 'eq.' + S.cid, select: 'id,code,name,name_en' }).catch(() => []),
['sales', 'coll', 'purch'].includes(mk) ? db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.' + (mk === 'purch' ? 'supplier' : 'customer'), select: 'id,name,name_en', limit: 5000 }).catch(() => []) : []]);
const br = RPX.findNamed(n, brs, AE.norm), pt = RPX.findNamed(n, pts, AE.norm), nm = x => x ? ((LANG === 'en' && x.name_en) || x.name) : '';
const sum = async (f, t) => {
if (mk === 'exp' || mk === 'profit') { const rows = await db.rpc('income_statement', { p_company: S.cid, p_from: f, p_to: t, p_branch: br ? br.id : null });
const rev = rows.filter(r => r.section === 'revenue').reduce((a, r) => a + n0(r.amount), 0), np = n0((rows.find(r => r.section === 'net_profit') || {}).amount);
return { v: mk === 'profit' ? np : r2(rev - np), n: null }; }

const x = await db.rpc('ask_money_sum', { p_company: S.cid, p_kind: mk, p_from: f, p_to: t, p_party: pt ? pt.id : null, p_branch: br ? br.id : null });
return { v: n0(x.v), n: x.n, ret: n0(x.returns), net: n0(x.net) };
};
const cur = await sum(P.from, P.to), what = { sales: ['المبيعات قبل الضريبة', 'Sales before VAT'], purch: ['المشتريات قبل الضريبة', 'Purchases before VAT'], coll: ['المحصّل من العملاء', 'Collected from customers'],
exp: ['المصروفات', 'Expenses'], profit: ['صافي الربح', 'Net profit'] }[mk];
const who = [pt && aF('للعميل أو المورد «{0}»', 'for «{0}»', nm(pt)), br && aF('في فرع «{0}»', 'at branch «{0}»', nm(br))].filter(Boolean).join(' ');
let text = aF('{0} {1} من {2} إلى {3}: {4} ريال{5}.', '{0} {1} from {2} to {3}: SAR {4}{5}.', aW(what[0], what[1]), who, P.from, P.to, moneyN(r2(cur.v)), cur.n != null ? aF(' في {0} مستند', ' in {0} documents', cur.n) : '');
if (cur.ret) text += ' ' + aF('وبعد المرتجعات ({0} ريال) الصافي {1} ريال، وهو رقم لوحة التحكم.', 'After returns (SAR {0}) the net is SAR {1}, the dashboard figure.', moneyN(r2(cur.ret)), moneyN(r2(cur.net)));
if (P.cmp) { const [pf, ptt] = RPX.prevRange(P.from, P.to, P.cmp), prv = await sum(pf, ptt), ch = RPX.chg(cur.v, prv.v);
text += ' ' + aF('وفي {0} ({1} إلى {2}): {3} ريال، {4}.', 'In {0} ({1} to {2}): SAR {3}, {4}.', aW(P.cmp === 'ly' ? 'نفس الفترة من العام الماضي' : 'الفترة السابقة', P.cmp === 'ly' ? 'the same period last year' : 'the period before'), pf, ptt, moneyN(r2(prv.v)),
ch == null ? aW('لا مقارنة لأن السابقة صفر', 'no change figure as it was zero') : ch >= 0 ? aF('بزيادة {0}%', 'up {0}%', ch) : aF('بانخفاض {0}%', 'down {0}%', Math.abs(ch))); }
const go = mk === 'sales' ? '#/sales?from=' + P.from + '&to=' + P.to + (pt ? '&party=' + pt.id : '') : mk === 'purch' ? '#/purchases?from=' + P.from + '&to=' + P.to + (pt ? '&party=' + pt.id : '') : mk === 'coll' ? '#/payments' : '#/reports?r=is&from=' + P.from + '&to=' + P.to;
return asCard({ text, go, goLabel: aW('افتح المستندات', 'Open the documents') });
}

if (/(بالبنك|حساب الشركه|رصيد البنك|رصيد الصندوق|رصيدنا|النقد|السيوله|كم في البنك|كم عندنا فلوس|bank balance|cash balance|cash)/.test(n) && !/(تدفق|كيف|حاسب|flow|how)/.test(n)) {
if (!can('reports')) return asNo();   
const tb = await db.rpc('trial_balance', { p_company: S.cid, p_as_of: today() }), bal = re => tb.filter(r => re.test(r.code)).reduce((a, r) => a + n0(r.debit) - n0(r.credit), 0);
return asCard({ text: aF('الرصيد اليوم: البنك {0} ريال، والصندوق {1} ريال، والمجموع {2} ريال.', 'Balance today: bank SAR {0}, cash box SAR {1}, total SAR {2}.', moneyN(bal(/^112/)), moneyN(bal(/^111/)), moneyN(bal(/^11[12]/))), go: '#/reports?r=tb', goLabel: aW('ميزان المراجعة', 'Trial balance') });
}
if (/(موردين|الموردين|للموردين|مورد|suppliers?|payables?)/.test(n) && /(كم|علينا|مستحق|ندين|ديون|رصيد|owe|due|how much|balance)/.test(n)) {
if (!(can('reports') || can('purch'))) return asNo();   
const rows = await db.rpc('aging', { p_company: S.cid, p_kind: 'purchase', p_as_of: today() }), tot = rows.reduce((a, r) => a + n0(r.net), 0), od = rows.reduce((a, r) => a + n0(r.d1_30) + n0(r.d31_60) + n0(r.d61_90) + n0(r.d90_plus), 0);
return asCard({ text: aF('المستحق للموردين: {0} ريال، منها {1} ريال تجاوزت موعد السداد.', 'Owed to suppliers: SAR {0}, of which SAR {1} is past due.', moneyN(tot), moneyN(od)), list: rows.filter(r => n0(r.net) > 0).sort((a, b) => n0(b.net) - n0(a.net)).slice(0, 5).map(r => `${r.party} · ${moneyN(n0(r.net))}`), go: '#/reports?r=ap', goLabel: aW('أعمار الموردين', 'Payables aging') });
}
if (/(المشاريع|مشاريع|مشروع|projects?)/.test(n) && /(حاله|وضع|كم|متاخر|نسبه|انجاز|status|how many|progress)/.test(n) && !/(كيف|اضيف|how to|add)/.test(n)) {
if (!asNav('#/projects')) return asNo();
const ps = (await db.rpc('project_summary', { p_company: S.cid })).filter(p => p.status !== 'closed' && p.status !== 'cancelled');
return asCard({ text: ps.length ? aF('المشاريع القائمة: {0}.', 'Running projects: {0}.', ps.length) : aW('لا توجد مشاريع قائمة.', 'There are no running projects.'),
list: ps.slice(0, 6).map(p => `${p.name} · ${aF('المهام المنجزة {0} من {1}', 'tasks done {0} of {1}', n0(p.tasks_done), n0(p.tasks))}${n0(p.budget) ? ' · ' + aF('الميزانية {0} ريال', 'budget SAR {0}', moneyN(n0(p.budget))) : ''}`), go: '#/projects', goLabel: aW('المشاريع', 'Projects') });
}

if (!/(صلاحي|تنتهي)/.test(n) && /(حد الطلب|اعاده الطلب|نقص|ناقص|خلص|قرب يخلص|reorder|low stock|running out)/.test(n) && /(مخزون|اصناف|صنف|بضاعه|stock|items?)/.test(n)) {
if (!(can('stock') || can('purch'))) return asNo();
const ro = await db.rpc('reorder_list', { p_company: S.cid });
const its = ro.length ? await db.get('items', { id: 'in.(' + ro.slice(0, 5).map(r => r.item_id).join(',') + ')', select: 'id,name,name_en' }).catch(() => []) : [];
const inm = id => { const i = its.find(x => x.id === id); return i ? ((LANG === 'en' && i.name_en) || i.name) : ''; };
return asCard({ text: ro.length ? aF("أصناف وصلت حد إعادة الطلب: {0}.", "{0} items have reached their reorder level.", ro.length) : aW('لا أصناف وصلت حد إعادة الطلب.', 'No item has reached its reorder level.'), list: ro.slice(0, 5).map(r => `${inm(r.item_id)} · ${aW('المتوفر', 'on hand')} ${n0(r.on_hand)}`), go: '#/reorder', goLabel: aW('إعادة الطلب', 'Reorder') });
}
if (/(مشاريع|المشاريع|مشروع|projects?)/.test(n) && /(كم|جاريه|قائمه|مفتوح|شغاله|نشط|active|how many|open|running)/.test(n)) {
if (!asNav('#/projects')) return asNo();
const ps = await db.get('projects', { company_id: 'eq.' + S.cid, select: 'status' });
const c = st => ps.filter(p => p.status === st).length;
return asCard({ text: aF("المشاريع: {0} جارية، و{1} متوقفة، و{2} مكتملة.", "Projects: {0} active, {1} on hold, {2} done.", c('active'), c('on_hold'), c('done')), go: '#/projects', goLabel: aW('المشاريع', 'Projects') });
}

if (/((^| )(ال|ل)?شعار|logo)/.test(n) && /(اغير|غير|ابدل|ارفع|اضيف|احط|تغيير|change|upload|add|set)/.test(n)) {
if (!has('owner', 'admin')) return asCard({ text: aW('شعار المنشأة يغيره المالك أو مدير النظام من إعدادات المنشأة.', 'The company logo is changed by the owner or the system admin in the company settings.') });
return asCard({ text: aW('افتح إعدادات المنشأة، ثم «شعار المنشأة»، واختر الصورة واحفظ. يظهر في الخطابات والفواتير.', 'Open the company settings, then the company logo, choose the picture and save. It appears on letters and invoices.'), go: '#/settings', goLabel: aW('الإعدادات', 'Settings') }); }
if (/(حسابي|my account)/.test(n) && /(احذف|حذف|الغي|امسح|delete|remove|close)/.test(n))
return asCard({ text: aW('تطلب حذف حسابك من قائمة حسابك أعلى الصفحة: «حذف حسابي». تجد هناك ما يُحذف وما يبقى بحكم النظام، وتقدر تتراجع قبل التنفيذ.', 'Ask for it from your account menu at the top: «Delete my account». The page says what is deleted, what the law keeps, and how to withdraw the request.'), go: '#/deleteaccount', goLabel: aW('حذف حسابي', 'Delete my account') });
if (/(قضيه|قضايا|القضايا|دعوي|دعاوي|lawsuits?|cases?)/.test(n) && /(كم|عدد|عندي|عندنا|مفتوح|قايم|قائم|how many|open)/.test(n) && !/(نظام العمل|ماده|article)/.test(n)) {
if (!asNav('#/legal')) return asNo();
const cs = await db.get('legal_cases', { company_id: 'eq.' + S.cid, select: 'status' }), op = cs.filter(c => !['settled', 'closed'].includes(c.status)).length;
return asCard({ text: aF('القضايا القائمة: {0} من {1} مسجلة.', 'Open legal cases: {0} of {1} on record.', op, cs.length), go: '#/legal?t=cases', goLabel: aW('القضايا', 'Legal cases') }); }
if (/(تقنيه|تقني|\bit\b)/.test(n) && /(تذاكر|تذكره|طلبات|طلب|tickets?|requests?)/.test(n) && /(كم|عدد|مفتوح|how many|open)/.test(n)) {
const desk = !!asNav('#/it'), ts = await db.get('it_tickets', Object.assign({ company_id: 'eq.' + S.cid, status: 'in.(open,in_progress,waiting)', select: 'status', limit: 5000 }, desk ? {} : { requester: 'eq.' + S.session.user.id }));
return asCard({ text: desk ? aF('طلبات الدعم التقني المفتوحة: {0}، منها {1} بانتظار صاحب الطلب.', 'Open IT requests: {0}, of which {1} wait for the requester.', ts.length, ts.filter(t => t.status === 'waiting').length) : aF('طلباتك المفتوحة لدى التقنية: {0}.', 'Your open IT requests: {0}.', ts.length), go: desk ? '#/it' : '#/myit', goLabel: aW(desk ? 'تقنية المعلومات' : 'طلب دعم تقني', desk ? 'IT desk' : 'IT request') }); }
if (/(تذاكر|تذكره|شكاوي العملاء|tickets?)/.test(n) && /(كم|مفتوح|مفتوحه|معلق|جديد|open|how many|pending)/.test(n) && !/(تقنيه|it )/.test(n)) {
if (!asNav('#/tickets')) return asNo();
const ts = await db.get('service_tickets', { company_id: 'eq.' + S.cid, status: 'in.(new,open,waiting)', select: 'status', limit: 5000 });
const c = st => ts.filter(t => t.status === st).length;
return asCard({ text: aF("تذاكر العملاء المفتوحة: {0} (جديدة {1}، قيد العمل {2}، بانتظار العميل {3}).", "Open customer tickets: {0} (new {1}, open {2}, waiting {3}).", ts.length, c('new'), c('open'), c('waiting')), go: '#/tickets', goLabel: aW('تذاكر العملاء', 'Customer tickets') });
}
return null;
}
const asSite = u => (/^https?:/.test(u) ? u : (typeof SITE_URL !== 'undefined' ? SITE_URL : '../') + u);
function asOwn(c) {
if (!c) return c;
if (c.link && /^tools\.html/.test(c.link)) { c.go = '#/tools'; c.goLabel = c.linkLabel || aW('الحاسبات', 'Calculators'); delete c.link; }
else if (c.go && !asOkRoute(c.go)) { c.go = ''; if (!c.link) delete c.link; } else if (c.go) c.goLabel = c.goLabel || aW('افتح الصفحة', 'Open the page');
if (c.link) c.link = asSite(c.link);
if (c.out) Object.assign(c, asSupport());
return asCard(c);
}
const AS_ACC = h => (h === '#/support' ? !S.view && has('owner', 'admin', 'hr', 'finance', 'accountant') : ['#/deleteaccount', '#/guide', '#/help', '#/tools'].includes(h));
const asSupport = () => { const h = AS_ACC('#/support') ? '#/support' : '#/guide'; return { go: h, goLabel: h === '#/support' ? aW('دعم وعد', 'Waad support') : aW('دليل الاستخدام', 'User guide'), sugg: true }; };
const asOkRoute = h => AS_ACC(h) || ((typeof NAV_NICHE !== 'undefined' && NAV_NICHE[h] && isHR()) || navItems().some(i => i.h && (i.h === h || i.h.split('?')[0] === h.split('?')[0])) && (typeof mayOpen !== 'function' || mayOpen(h)));
function asClosed(r, title, rel) {
const mod = typeof routeModule === 'function' ? routeModule(r) : null, key = r.split('/').slice(0, 2).join('/'), tk = typeof TIER_ROUTES !== 'undefined' && TIER_ROUTES[key];
const PN = { numow: ['نمو', 'Numow'], riyada: ['ريادة', 'Riyada'], enterprise: ['مؤسسات', 'Enterprise'] }, MP = { sales: 'numow', purch: 'numow', stock: 'numow', proj: 'riyada' };
const need = tk && typeof tierOn === 'function' && !tierOn(tk) ? tk : mod && typeof modOn === 'function' && !modOn(mod) ? MP[mod] || '' : typeof PREMIUM_ROUTES !== 'undefined' && PREMIUM_ROUTES.some(p => r.startsWith(p)) && !S.premium && !IN_APP ? 'riyada' : null;
const why = need ? aF('هذه الخدمة ضمن باقة «{0}» وما فوقها. يستطيع مالك المنشأة ترقية الباقة.', 'This is part of the {0} plan and above; the company owner can upgrade.', new String(aW(PN[need][0], PN[need][1])))
: need === '' ? aW('هذا القسم غير مشمول في باقة منشأتك.', 'This module is not part of your company\'s plan.')
: /^#\/att/.test(r) && !(S.company && S.company.att_enabled) ? aW('تسجيل الحضور غير مفعّل في منشأتك، ويفعّله مسؤول الموارد البشرية من إعدادات الحضور.', 'Attendance is not switched on for your company; HR turns it on in the attendance settings.')
: has('owner') ? aW('هذه الصفحة غير متاحة لحسابك.', 'This page is not available to your account.')
: aW('هذه الخدمة ليست ضمن صلاحيات حسابك. إن كنت تحتاجها فاطلبها من الموارد البشرية أو مالك المنشأة.', 'This is not within your account\'s permissions. If you need it, ask HR or the company owner.');
return asCard({ title, text: why, rel });
}
function asScreenCard(h, q, rel) {
const sc = asScreen(h), nv = navItems().find(i => i.h === h) || navItems().find(i => i.h && i.h.split('?')[0] === h), hp = typeof helpFor === 'function' ? helpFor(h) : null, acts = asActs(h, q);
const title = sc ? sc.t : nv ? [nv.t, tr(nv.t)] : hp ? hp[1].t : null; if (!title) return null;
const c = { title, acts, go: h, goLabel: aW('افتح الصفحة', 'Open the page'), rel: rel || [] };
if (hp && hp[0] === h) return asCard(Object.assign(c, { steps: hp[1].s, sub: acts.length ? aW('ابدأ مباشرة:', 'Start right away:') : '' }));
const first = acts.find(x => x.m && !/^(إلغاء|حذف|إغلاق|رفض|Cancel|Delete|Close|Reject)/.test(String(x.label))), press = first && AS_HOW.test(AE.norm(q)) ? aF('افتح «{0}» من القائمة، ثم اضغط «{1}» وأكمل البيانات واحفظ.', 'Open «{0}» from the menu, press «{1}», fill it in and save.', new String(aT(title)), new String(first.label.replace(/^\+ /, ''))) : '';
return asCard(Object.assign(c, { text: [aT((sc || { d: ['', ''] }).d), press].filter(Boolean).join(' ') || aF('تجدها في القائمة باسم «{0}».', 'You will find it in the menu as «{0}».', new String(aT(title))), sub: acts.length ? aW('تقدر تنفذ من هنا مباشرة:', 'You can do it from here:') : '' }));
}
function asRoute(q) {
const n = AE.norm(q); if (typeof AKR === 'undefined') return null;
const all = AKR.filter(([p]) => AE.fits(p, n)).map(x => x[1]); if (!all.length) return null;
const h = asOkRoute(all[0]) ? all[0] : all.find(asOkRoute);
const mark = (c, r) => { if (c) c.rt = 'route:' + r.split('?')[0]; return c; };   
if (!h) return mark(asClosed(all[0], (asScreen(all[0]) || { t: '' }).t || ''), all[0]);
const g = AE.search(asIndex(), q, 8).find(x => x.d.c === 'u' && x.d.go === h && x.cov >= 0.75);
if (g) return mark(asCard({ title: g.d.tt, steps: g.d.steps, acts: asActs(h, q), go: h, goLabel: aW('افتح الصفحة', 'Open the page') }), h);
return mark(asScreenCard(h, q), h);
}
const AS_HOW = /((?:^| )و?كيف|(?:^| )و?وين|اغير|احدد|اضيف|اضافه|اسوي|اسجل|تسجيل|انشئ|اطبع|طباعه|اصدر|اصدار|استورد|استيراد|اضبط|اعدل|احذف|اعتمد|اجهز|افتح|اربط|ربط|جديد|جديده|في النظام|في وعد|how (do|to|can)|add|create|make|print|import|set up|edit|where (do|can|is the))/, AS_SUM = /(نحسب|اعترض|احسب|تحسب|تنحسب|يحسب|ينحسب|(?:^| )حساب |calculat|اتظلم|يجوز|يحق|هل )/;
function asSearch(q) {
const n = AE.norm(q), how = AS_HOW.test(n), law = /(نظام العمل|ماده|يحق|استحق|مده|حق العامل|قانون|law|article|entitled|legal)/.test(n);
const W8 = { x: how ? 1.2 : 0.8, s: how ? 1.7 : 1, h: how ? 1.5 : 1, u: how ? 1.4 : 1, n: how ? 1.3 : 1, a: law ? 1.5 : how ? 0.75 : 1, g: law ? 1.2 : how ? 0.7 : 1, p: how ? 0.8 : 1, l: law ? 1.7 : how ? 0.5 : 0.9, k: how ? 0.8 : 1.15 };
const hits = AE.search(asIndex(), q, 14).map(h => ({ d: h.d, s: h.s * (W8[h.d.c] || 1), cov: h.cov })).sort((a, b) => b.s - a.s).slice(0, 6);


if (!hits.length || hits[0].s < 1.2 || hits[0].cov < AE.SURE(AE.tokens(q).length)) return null;

if (hits[0].d.c === 'x') { const ok = hits.find(h => 'shun'.includes(h.d.c) && h.s >= hits[0].s * 0.8); if (ok) hits.unshift(hits.splice(hits.indexOf(ok), 1)[0]); }
const d = hits[0].d, rel = hits.slice(1).filter(h => h.s > hits[0].s * 0.45 && aT(h.d.tt) !== aT(d.tt)).slice(0, 3).map(h => aT(h.d.tt));
if (d.c === 'l') { const c = AE.lawCard(d, aW); if (!c.rel) c.rel = rel; return asCard(c); }
if (d.c === 'k') return asOwn(Object.assign(AE.factCard(asIndex().docs, d, asE()), { rel }));
if (d.c === 'a' || d.c === 'g' || d.c === 'p') return asCard({ title: d.tt, text: aT(d.xx), ref: d.r || '', lawx: AE.lawCited(asIndex().docs, d), link: asSite(d.u), linkLabel: d.c === 'p' ? aW('افتح السياسة', 'Open the policy') : aW('اقرأ المزيد', 'Read more'), rel });
if (d.c === 'x') return asClosed(d.go, d.tt, rel);
if (d.c === 'n' || d.c === 's') return asScreenCard(d.go, q, rel);
const acts = asActs(d.go, q);
return asCard({ title: d.tt, steps: d.steps, sub: acts.length ? aW('ابدأ مباشرة:', 'Start right away:') : '', acts, go: d.go, goLabel: aW('افتح الصفحة', 'Open the page'), rel });
}
function asMiss(q) { if (S.cid) db.rpc('assistant_miss_add', { p_company: S.cid, p_q: String(q).slice(0, 300) }).catch(() => {}); return null; }
async function asMisses() {
const rows = await db.rpc('assistant_misses', { p_company: S.cid }).catch(() => []);
modal(aW('أسئلة لم يعرفها رشيد', 'Questions Rasheed did not know'), `<p class="small muted">${esc(aW('آخر 90 يوما، دون أسماء من سألوا. أرسل ما يتكرر إلى فريق وعد ليضاف إلى رشيد.', 'The last 90 days, without who asked. Send what repeats to the Waad team so it is added to Rasheed.'))}</p>
    ${rows.length ? tbl([{ t: aW('السؤال', 'Question'), h: x => esc(x.q) }, { t: aW('مرات', 'Times'), r: 1, h: x => `<b class="num">${x.n}</b>` }, { t: aW('آخر مرة', 'Last'), h: x => fdate(saT(x.last_at).slice(0, 10)) }], rows) : `<p class="muted">${esc(aW('لا توجد أسئلة بعد.', 'No questions yet.'))}</p>`}`, { wide: true });
}
const asQN = s => String(s || '').toLowerCase().replace(/[ً-ْٰ]/g, '').replace(/[یىې]/g, 'ي').replace(/[ہۃةھ]/g, 'ه').replace(/ک/g, 'ك').replace(/ے/g, 'ي').replace(/[أإآ]/g, 'ا');
const asQG = ws => { const lat = ws.filter(w => /^[a-z]/.test(w)), oth = ws.filter(w => !/^[a-z]/.test(w)).map(asQN);
const re = [lat.length ? new RegExp('(^|[^a-z])(' + lat.join('|') + ')') : null, oth.length ? new RegExp('(' + oth.join('|') + ')') : null].filter(Boolean);
return s => re.some(r => r.test(s)); };
const AQ_MY = ['my', 'mine', 'net', 'میرا', 'میری', 'میرے', 'نیٹ', 'मेरा', 'मेरी', 'मेरे', 'नेट', 'ko', 'aking', 'akin', 'আমার', 'নেট', '我'];
const AQ_LEAVE = ['leave', 'vacation', 'holiday', 'bakasyon', 'liban', 'day off', 'چھٹی', 'چھٹیاں', 'چھٹیوں', 'رخصت', 'छुट्टी', 'छुट्टियां', 'छुट्टियाँ', 'अवकाश', 'ছুটি', '假'];
const AQ_HOW = ['how do', 'how to', 'how can', 'apply', 'request', 'file', 'paano', 'mag-apply', 'magapply', 'humingi', 'mag-file', 'magfile', 'کیسے', 'كيسي', 'درخواست', 'اپلائی', 'कैसे', 'आवेदन', 'अप्लाई', 'अनुरोध', 'কিভাবে', 'কীভাবে', 'আবেদন', '怎么', '如何', '申请', '请假'];
const AQ_COUNT = ['how many', 'how much', 'number', 'ilan', 'gaano', 'کتنے', 'کتنی', 'کتنا', 'कितने', 'कितनी', 'कितना', 'কত', 'কতজন', '多少', '几'];
const AQ_TODAY = ['today', 'now', 'ngayon', 'آج', 'आज', 'আজ', '今天', '今日'];
const AQ = [

['كم الإجازة المرضية؟', [['sick', 'medical', 'sakit', 'بیماری', 'بیمار', 'میڈیکل', 'बीमारी', 'बीमार', 'मेडिकल', 'অসুস্থ', 'অসুস্থতা', '病假', '生病'], AQ_LEAVE.concat(['病假'])]],
['كم مهلة الإشعار عند الاستقالة؟', [['notice', 'نوٹس', 'नोटिस', 'নোটিশ', 'abiso', 'pasabi', '提前通知', '通知期', '提前几', '提前多']]],
['كم إجازة الوضع للمرأة؟', [['maternity', 'panganganak', 'زچگی', 'मातृत्व', 'प्रसूति', 'মাতৃত্ব', 'প্রসূতি', '产假']]],
['كم إجازة الحج؟', [['hajj', 'حج', 'हज', 'হজ', '朝觐']]],
['كم ساعات العمل في رمضان؟', [['ramadan', 'رمضان', 'रमज़ान', 'रमजान', 'রমজান', 'রমযান', '斋月']]],
['كم مدة فترة التجربة؟', [['probation', 'پروبیشن', 'آزمائشی', 'परिवीक्षा', 'प्रोबेशन', 'প্রবেশন', 'শিক্ষানবিশ', '试用期']]],
['كيف تحسب مكافأة نهاية الخدمة؟', [['end of service', 'gratuity', 'eos', 'katapusan ng serbisyo', 'گریجویٹی', 'اختتام خدمت', 'سروس کے اختتام', 'اینڈ آف سروس', 'ग्रेच्युटी', 'सेवा समाप्ति', 'सेवांत', 'গ্র্যাচুইটি', 'চাকরি শেষ', 'সার্ভিস শেষ', '服务终止', '离职金', '服务结束', '终了金']]],
['كيف يحسب أجر العمل الإضافي؟', [['overtime', 'over time', 'اوور ٹائم', 'اوورٹائم', 'ओवरटाइम', 'ওভারটাইম', '加班']]],

['أبي أطلب سلفة', [['advance', 'loan', 'utang', 'bale', 'ایڈوانس', 'قرض', 'एडवांस', 'अग्रिम', 'उधार', 'অগ্রিম', 'এডভান্স', '预支', '借支', '借钱']]],
['أبي أطلب تأشيرة خروج وعودة', [['exit', 're-entry', 'reentry', 'ایگزٹ', 'ری انٹری', 'एग्जिट', 'री-एंट्री', 'रीएंट्री', 'এক্সিট', 'রি-এন্ট্রি', '出入境', '再入境', '出境']]],
['أبي شهادة تعريف بالراتب', [['certificate', 'sertipiko', 'سرٹیفکیٹ', 'تصدیق نامه', 'प्रमाणपत्र', 'सर्टिफिकेट', 'সার্টিফিকেট', 'সনদ', '证明']]],
['كيف أقدم استقالتي؟', [['resign', 'magbitiw', 'mag-resign', 'نوکری چھوڑ', 'नौकरी छोड़', 'চাকরি ছাড়', '离职', 'pagbibitiw', 'استعفی', 'استعفيٰ', 'استعفا', 'इस्तीफा', 'इस्तीफ़ा', 'त्यागपत्र', 'পদত্যাগ', '辞职']]],
['كيف اسجل حضوري؟', [['time in', 'time-in', 'clock in', 'clock-in', 'check in', 'mag-in', 'حاضری', 'हाज़िरी', 'हाजिरी', 'উপস্থিতি', 'হাজিরা', '打卡', '签到'], AQ_HOW.concat(['cellphone', 'mobile', 'phone', 'موبائل', 'मोबाइल', 'মোবাইল', '手机'])]],
['أبي أطلب إجازة', [AQ_LEAVE, AQ_HOW]],
['كم مدة الإجازة السنوية؟', [AQ_LEAVE, ['a year', 'per year', 'in a year', 'every year', 'سال', 'साल', 'বছর', 'taon', '一年', '每年']]],
['كم رصيد إجازتي؟', [AQ_LEAVE, AQ_MY.concat(['balance', 'left', 'remaining', 'natitira', 'balanse', 'باقی', 'بیلنس', 'बाकी', 'शेष', 'बैलेंस', 'বাকি', 'ব্যালেন্স', '剩', '余额', '还有'])]],
['كم مدة الإجازة السنوية؟', [['annual', 'taunang', 'taunan', 'سالانه', 'सालाना', 'वार्षिक', 'বার্ষিক', '年假', '年休']]],

['متى تنتهي إقامتي؟', [['iqama', 'iqamah', 'residency', 'resident permit', 'اقامه', 'اقامت', 'ریزیڈنسی', 'इकामा', 'इक़ामा', 'रेजिडेंसी', 'ইকামা', 'আকামা', 'রেসিডেন্সি', '居留', '伊卡玛', '居住证'], AQ_MY]],
['متى ينتهي عقدي؟', [['contract', 'kontrata', 'معاهده', 'کنٹریکٹ', 'كنٹریكٹ', 'अनुबंध', 'कॉन्ट्रैक्ट', 'करार', 'চুক্তি', 'কন্ট্রাক্ট', '合同', '合约'], AQ_MY]],
['وش مستنداتي؟', [['documents', 'document', 'dokumento', 'دستاویزات', 'کاغذات', 'دستاويزات', 'दस्तावेज़', 'दस्तावेज', 'कागजात', 'নথি', 'কাগজপত্র', 'ডকুমেন্ট', '证件', '文件'], AQ_MY]],
['كم صافي راتبي؟', [['salary', 'pay', 'payslip', 'wage', 'sahod', 'sweldo', 'suweldo', 'تنخواه', 'سیلری', 'वेतन', 'तनख्वाह', 'तनख़्वाह', 'सैलरी', 'पगार', 'বেতন', 'স্যালারি', '工资', '薪水', '薪资', '工錢'], AQ_MY]],
['وين وصل طلبي؟', [['request', 'application', 'status', 'درخواست', 'अनुरोध', 'आवेदन', 'আবেদন', '申请'], AQ_MY.concat(['status', 'where', 'nasaan', 'کہاں', 'स्थिति', 'कहां', 'कहाँ', 'অবস্থা', 'কোথায়', '状态', '哪'])]],

['وش الإقامات اللي تنتهي؟', [['iqama', 'iqamah', 'residency', 'resident permit', 'اقامه', 'اقامت', 'ریزیڈنسی', 'इकामा', 'इक़ामा', 'रेजिडेंसी', 'ইকামা', 'আকামা', 'রেসিডেন্সি', '居留', '伊卡玛', '居住证']]],
['وش العقود اللي تنتهي قريب؟', [['contract', 'kontrata', 'معاهده', 'کنٹریکٹ', 'كنٹریكٹ', 'अनुबंध', 'कॉन्ट्रैक्ट', 'करार', 'চুক্তি', 'কন্ট্রাক্ট', '合同', '合约']]],
['مين غايب اليوم؟', [['absent', 'lumiban', 'غیر حاضر', 'غائب', 'غير حاضر', 'अनुपस्थित', 'गैरहाजिर', 'ग़ैरहाज़िर', 'অনুপস্থিত', '缺勤', '缺席', '没来']]],
['مين متأخر اليوم؟', [['late', 'huli', 'دیر', 'لیٹ', 'देर', 'लेट', 'দেরি', 'লেট', '迟到'], AQ_TODAY.concat(['who', 'sino', 'کون', 'कौन', 'কে', '谁'])]],
['كم نسبة التوطين؟', [['saudization', 'saudisation', 'nitaqat', 'سعودائزیشن', 'سعودیائزیشن', 'سعودائزيشن', 'نطاقات', 'सऊदीकरण', 'सउदीकरण', 'निताकात', 'সৌদিকরণ', 'নিতাকাত', '沙特化', '尼塔卡特']]],
['كم موظف عندي؟', [['employees', 'staff', 'empleyado', 'manggagawa', 'ملازمین', 'ملازم', 'कर्मचारी', 'কর্মী', 'কর্মচারী', '员工', '职员'], AQ_COUNT]],
['كم مبيعات هذا الشهر؟', [['sales', 'benta', 'سیلز', 'فروخت', 'बिक्री', 'सेल्स', 'বিক্রি', 'বিক্রয়', '销售']]],
['كم ساعات العمل؟', [['working hours', 'work hours', 'oras ng trabaho', 'کام کے گھنٹے', 'اوقات کار', 'काम के घंटे', 'कार्य समय', 'কাজের সময়', 'কর্মঘণ্টা', '工作时间', '工时']]]
].map(([ar, gs]) => ({ ar, gs: gs.map(asQG) }));
function asBridge(q) {
if (/[؀-ۿ]/.test(q) && XL !== 'ur' && !/[ٹڈڑںہھےیکگپچ]/.test(q)) return '';
const s = asQN(q); const m = AQ.find(x => x.gs.every(g => g(s)));
if (!m) return '';

const ns = asNums(q).map(x => x.v).filter(v => v > 0);
if (ns.length >= 2 && /نهاية الخدمة|الإضافي/.test(m.ar)) { const w = Math.max(...ns), o = ns.find(v => v !== w) || ns[1];
return /نهاية/.test(m.ar) ? `كم نهاية خدمة موظف راتبه ${w} ريال وخدم ${o} سنة` : `كم أجر ${o} ساعات اضافي لراتب ${w} ريال`; }
return m.ar;
}
function asOtherCo(q) {
const n = AE.norm(q), cur = (S.companies || []).find(c => c.company_id === S.cid);
const o = (S.companies || []).find(c => c.company_id !== S.cid && c.name && AE.norm(c.name).length > 3 && n.includes(AE.norm(c.name)));
return o ? asCard({ text: aF('أجيب عن المنشأة المفتوحة الآن «{0}» فقط. لأرقام «{1}» انتقل إليها من قائمة المنشآت ثم اسألني.', 'I answer for the company open now, «{0}», only. For «{1}»\'s figures, switch to it from the company list and ask me there.', new String(cur ? cur.name : ''), new String(o.name)) }) : null;   
}
const AS_OWN = /(رصيد|باقي لي|باقي من|كم باقي|وين وصل|عندي كم|كم عندي|هالشهر|هذا الشهر|هالربع|هذا الربع|هالسنه|هذه السنه|today|this month|this quarter|our |we owe|do (we|i) have|كم (عدد |واحد )?(ال)?(موظف|عامل|عمال|شخص|فاتوره|مشروع|قضيه|تذكره))/;
const AS_NEAR = /((?:غايب|غاب|غياب|حاضر|حضور|متاخر|تاخر|مجاز|اجازه|مبيعات|بعنا|مصروف|داوم).*(?:اليوم|الحين|الان)|عندنا|لدينا|علينا|شركتنا)/, AS_ASK = /(مين|تقويم|اشوف|يوافق|يعتمد|اعرف|كم|مده|(?:^| )متي|هل|ليش|شروط|نظام|ماده|حساب|احسب|ايش|وش|what|how long|how much|rules?)/;
const asFact = id => asIndex().docs.find(d => d.c === 'k' && 'fact:' + d.i === id);
function asTitle(id) {
if (AKM.a && AKM.a[id]) return aT(AKM.a[id]);
if (id.startsWith('route:')) { const h = id.slice(6), N = AS.ix && AS.ix.names || (asIndex().names = new Map(navItems().filter(i => i.h).map(i => [i.h.split('?')[0], i.t]).reverse())), sc = asScreen(h); return sc ? aT(sc.t) : N.has(h) ? tr(N.get(h)) : ''; }
const d = asFact(id); if (!d) return id === 'price:all' ? aW('أسعار وعد وباقاته', 'Waad\'s prices and plans') : AKM.q[id] || '';
const t = aT(d.tt).split(' · '); return t.length < 2 ? t[0] : t[0].split(':')[0] + ': ' + t[1];
}
async function asTopic(id) {
if (AKM.a && AKM.a[id]) { AS.ctx = { q: asTitle(id), n: AE.norm(asTitle(id)), slots: {} }; return asOwn(AE.lawTopic(asIndex().docs, AKM, id, asE())); }
const t = asTitle(id), keep = o => { AS.ctx = Object.assign({ q: t, n: AE.norm(t), slots: {} }, o); };
if (id.startsWith('route:')) { const h = id.slice(6); keep({ how: '' }); return asOkRoute(h) ? asScreenCard(h, t) : asClosed(h, (asScreen(h) || { t }).t); }
const d = asFact(id); if (d) { keep({ fam: AE.norm(d.f || ''), id: d.i }); return asOwn(AE.factCard(asIndex().docs, d, asE())); }

return AKM.q[id] ? await asAnswer1(AKM.q[id]) || (id.startsWith('data:') ? asNo() : null) : null;
}
async function asAnswer(q0, id) {
AS_EN = LANG !== 'en' && (id ? AS.lastEn : AE.english(asIndex().docs, q0)); AS.lastEn = AS_EN;
try { const a = await asAnswer3(q0, id); if (AS_EN) a.en = true; return a; } finally { AS_EN = false; }
}
async function asAnswer3(q0, id) {
const a = await asAnswer2(q0, id) || asOwn(AE.outCard(asE())); if (id || !a || typeof AKM === 'undefined' || !(a.calc || a.price || a.id)) return a;
const q = AE.arz(asIndex().docs, XL !== 'ur' ? AE.say(q0) : q0); return AE.frame(asIndex().docs, AKM, q, a, AE.topics(AKM, q, asCanTopic), asE(), asTitle);
}
const asCanTopic = t => /^out/.test(t) || !(t.startsWith('route:') && !asTitle(t));
async function asAnswer2(q0, id) {
try {
if (!id) { const c = await asPrep(q0); if (c) return c; }
if (id && typeof AKM !== 'undefined' && (id.startsWith('route:') || asFact(id) || AKM.q[id] || AKM.a[id])) { const c = await asTopic(id); if (c) return c; }
if (XL !== 'ur') q0 = AE.say(q0);
const nm = AE.norm(q0), scr = nm.length > 2 && !AE.fact(asIndex().docs, q0) && navItems().find(i => i.h && (AE.norm(i.t) === nm || AE.norm(tr(i.t)) === nm)); if (scr) { const c = await asTopic('route:' + scr.h.split('?')[0]); if (c) return c; }   
let a = await asAnswer1(q0); const E = asE(), out = () => { asMiss(q0); const nr = typeof AKM !== 'undefined' && AE.near(AKM, AE.norm(q0), AE.topics(AKM, q0, t => asCanTopic(t) && !(t.startsWith('route:') && !asOkRoute(t.slice(6)))), asTitle, E); return nr ? asCard(nr) : asOwn(AE.outCard(E)); };
if (AE.isOut(AE.norm(q0))) return out();
if (!a) { const x = AE.arz(asIndex().docs, q0); if (x !== q0) { q0 = x; a = await asAnswer1(x); } }   
if (!a) { const x = AE.fix(asIndex().docs, q0); if (x !== q0) a = await asAnswer1(x); }
const mine = a && a.data && !a.turn;   
if ((a && !mine && (a.turn || !(a.id || a.rt))) || typeof AKM === 'undefined') return a || asSearch(q0) || out();   
const r = mine ? 'data:' : a ? a.rt || 'fact:' + a.id : '', h = AE.topics(AKM, q0, t => /^out/.test(t) || !(t.startsWith('route:') && !asTitle(t)) && !(/^(svc:(?!addemp)|data:my)/.test(t) && (!S.emp || /(^| )(مين|who) /.test(AE.norm(q0))))), k = AE.decide(AKM, r, h, q0);
if (mine && (!k || k.id) && (/(^| )(كم|مين|عدد|رصيدي|how many|how much|who|our)( |$)/.test(AE.norm(q0)) || (!k && h[0].s < 0.12))) return a;   
if (k && k.id) return (a && k.id === r ? a : await asTopic(k.id) || a) || out();
const ask = k ? k.ask.filter(asTitle) : [];
if (mine && k && k.ask) { const f = k.ask[0], s = h[0].s; return s >= 0.07 && /^(fact|route|law)/.test(f) && !/(^| )(كم|مين|عدد|رصيدي|اللي|وش|how|who|which)( |$)/.test(AE.norm(q0)) ? await asTopic(f) || a : a; }
if (ask.length > 1) return asCard({ ask: 'which', text: aW('تقصد أي واحد؟', 'Which one do you mean?'), opts: ask.map(t => ({ t: asTitle(t), id: t })) });
if (ask.length) return (a && ask[0] === r ? a : await asTopic(ask[0])) || a || out();
return (a ? null : asSearch(q0)) || out();
} catch (e) { return asCard({ text: aW('تعذر جلب البيانات الآن: ', 'Could not fetch the data now: ') + (e.message || e) }); }
}
async function asAnswer1(q0) {
const oc = asOtherCo(q0); if (oc) return oc;
const ix = asIndex(), docs = ix.docs, E = asE(), C = AS.ctx || (AS.ctx = {});
const ld = typeof AKM !== 'undefined' && !AE.sumKind(AE.norm(q0), AE.slots(q0)) && AE.lead(AKM, AE.norm(q0)); if (ld && AE.say(AKM.q[ld] || '') === q0) {   } else if (/^ask:/.test(ld)) { const o = ld.slice(4).split(',').filter(asTitle); if (o.length > 1) return asCard({ ask: 'which', text: aW('تقصد أي واحد؟', 'Which one do you mean?'), opts: o.map(t => ({ t: asTitle(t), id: t })) }); } else if (ld) { const c = await asTopic(ld); if (c) { c.turn = true; return c; } }

const own = /[a-z]/i.test(q0) && !/[^\x00-\x7f]/.test(q0) && (AE.fact(docs, q0) || AE.sumKind(AE.norm(q0), AE.slots(q0)) || AE.lawFind(docs, q0));
const br = own ? '' : asBridge(q0), own1 = !br && !/(اعطيه|اعطيها|(^| )لها?)( |$)/.test(AE.norm(q0)) && AE.norm(q0).split(' ').length >= 5 && !AE.fact(docs, q0) && asRoute(q0), f = br ? { q: br } : own1 ? { q: q0 } : AE.follow(docs, q0, C, E), q = f.q, n = AE.norm(q), keep = o => { AS.ctx = Object.assign({ q, n, slots: {} }, o); };

const rule = () => { const d = AE.fact(docs, q); return d && AKM.l && AKM.l.includes(d.i) && (AKM.u.includes(d.i) && !/(عندنا|عندي|لدينا|علينا|شركتنا|اليوم|الحين|هالشهر|هذا الشهر|هالربع|رصيدي|طلبي|عقدي|اقامتي|جوازي|راتبي|كم موظف|كم عدد|مين |من اللي|(^| )our )/.test(n) || /(^| )(بالنظام|نظاما|بالقانون|قانونا|نظام العمل)( |$)/.test(n) || /((^| )(اذا|لو|if|does|must)( |$)|(وش|ايش|كم) علي( |$)|تعويض|ابي استقيل|بلغ )/.test(n) || AE.asRule(n) && !/(عندنا|عندي|لدينا|شركتنا|اليوم|الحين|هالشهر|هذا الشهر|رصيدي|طلبي|عقدي|اقامتي|جوازي|راتبي|كم موظف|كم عدد|مين |من اللي|(^| )our )/.test(n)); };
const data = async () => { const r = typeof AKM !== 'undefined' && rule() ? null : await asIntent(q); if (r) r.data = true; if (r) keep({ metric: (m => m ? 'كم ' + m[0] : '')(n.match(/(المبيعات|مبيعات|المشتريات|مشتريات|المصروفات|مصروفات|صافي الربح|الربح|التحصيل|sales|purchases|expenses|profit)/)) }); return r; };
if (f.calc) return asOwn(AE.brain(docs, q, E, C, f));
const kind = AE.sumKind(n, AE.slots(q)), ft = AE.fact(docs, q), how = AS_HOW.test(n) && !(ft && !/((?:^| )و?(?:كيف|وين)|اضيف|اسوي|انشئ|اطبع|طباعه|how|where|add|create)/.test(n.replace(/(ايش|وش|شو|شنو) (اسوي|نسوي|اعمل|نعمل)/g, ''))) && (!AS_SUM.test(n) || /(في النظام|في وعد|اطبع|طباعه)/.test(n));

const svc = (S.emp && AS_WANT.test(n) && !/(^| )(مين|who) /.test(n) && !/(موظف|(^| )(له|لهم)( |$))/.test(n) && !AS_ASK.test(n) && !(/(كيف|طريقه)/.test(n) && !br)) || /(اضيف|اضافه|ادخل|اسجل|add|new) (an? )?(new )?(موظف|employee)( جديد)?$/.test(n) || /((^| )(ال|ل)?شعار|logo)/.test(n) || (/حسابي|my account/.test(n) && /(حذف|احذف|delete)/.test(n)) || /^(افتح|روح|ودني|وديني|open|go to) /.test(n);
if (/(^| )(مين|who) /.test(n) && /(اجازه|اجازات|مجاز|on leave)/.test(n) && /(الجاي|القادم|بكره|بكرا|الاسبوع|next|week)/.test(n)) { const r = asRoute(q); if (r) return r; }   
if (!kind && !AE.isOut(n) && !AE.lawFind(docs, q) && !AE.price(q, E) && (svc || ((AS_OWN.test(n) || (!ft && AS_NEAR.test(n))) && !how) || (!ft && !how))) { const r = await data(); if (r) return r; }
if (how && !kind) { const r = asRoute(q); if (r) { keep({ how: AE.howOf(n) }); r.turn = q !== q0 && !br; return r; } }
const b = AE.brain(docs, q, E, C, f);
if (b) { if (b.out) return null; const c = asOwn(b); c.turn = q !== q0 && !br; return c; }
const r = await data() || asRoute(q); if (r) { if (!AS.ctx || AS.ctx.q !== q) keep({ how: AE.howOf(n) }); if (r.rt) r.turn = q !== q0 && !br; return r; }
for (const a of f.alt || []) { const n2 = AE.norm(a), x = AS_HOW.test(n2) ? asRoute(a) || AE.brain(docs, a, E, C, null) : AE.brain(docs, a, E, C, null) || asRoute(a); if (x && !x.out) { AS.ctx = Object.assign({}, C, { q: a, n: n2 }); const c = x.rt ? x : asOwn(x); c.turn = true; return c; } }
return null;
}
