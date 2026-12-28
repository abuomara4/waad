// node app/tests/dopure_test.js: what «المساعد» reads from a sentence, who fits an opening, and the free interview times (0396)
const D = require('../src/dopure.js'), C = require('../src/cvmatch.js'), A = require('assert');
// Monday 28 December 2026
const T = '2026-12-28', H = (y, m, d) => { for (let t = Date.UTC(2026, 0, 1); t < Date.UTC(2029, 0, 1); t += 864e5) { const p = {}; new Intl.DateTimeFormat('en-u-ca-islamic-umalqura-nu-latn', { year: 'numeric', month: 'numeric', day: 'numeric', timeZone: 'UTC' }).formatToParts(new Date(t)).forEach(x => p[x.type] = parseInt(x.value, 10)); if (p.year === y && p.month === m && p.day === d) return new Date(t).toISOString().slice(0, 10); } return ''; };
const O = { today: T, hijri: H }; let n = 0, bad = 0;
const show = r => (r ? r.k + ' ' + JSON.stringify(r.f) + ' ?' + r.miss + ' !' + r.ask.map(a => a.c) : 'null'), is = (ok, name, got) => { n++; if (!ok) { bad++; console.log('FAIL ' + name + (got ? '\n     ' + got : '')); } };
// [sentence, kind, the form's fields, what is missing, what must be asked]
const CMDS = [
  // leave
  ['أبي إجازة من الأحد إلى الثلاثاء', 'leave', { from: '2027-01-03', to: '2027-01-05' }, 'sub'],
  ['أبي أطلب إجازة سنوية من الأحد القادم إلى الثلاثاء', 'leave', { sub: 'annual', from: '2027-01-03', to: '2027-01-05' }],
  ['ابغى اجازة بكرة', 'leave', { from: '2026-12-29', to: '2026-12-29' }, 'sub'],
  ['إجازة يومين من بكرة', 'leave', { from: '2026-12-29', to: '2026-12-30' }, 'sub'],
  ['ودي آخذ إجازة بعد بكرة ثلاثة أيام', 'leave', { from: '2026-12-30', to: '2027-01-01' }, 'sub'],
  ['محتاج إجازة أسبوع من يوم الأحد', 'leave', { from: '2027-01-03', to: '2027-01-09' }, 'sub'],
  ['أبي إجازة ٥ يناير', 'leave', { from: '2027-01-05', to: '2027-01-05' }, 'sub'],
  ['اجازة ٥/١', 'leave', { from: '2027-01-05', to: '2027-01-05' }, 'sub'],
  ['اجازة سنوية من 5/1 الى 12/1', 'leave', { sub: 'annual', from: '2027-01-05', to: '2027-01-12' }],
  ['أريد إجازة من 5 إلى 8 يناير', 'leave', { from: '2027-01-05', to: '2027-01-08' }, 'sub'],
  ['أبي إجازة 28 فبراير 2027', 'leave', { from: '2027-02-28', to: '2027-02-28' }, 'sub'],
  ['ابي اجازه من 2027-02-01 الى 2027-02-10', 'leave', { from: '2027-02-01', to: '2027-02-10' }, 'sub'],
  ['أحتاج إجازة مرضية اليوم وبكرة', 'leave', { sub: 'sick', from: '2026-12-28', to: '2026-12-29' }],
  ['أبي إجازة زواج من 10 يناير', 'leave', { sub: 'marriage', from: '2027-01-10' }, 'to'],
  ['أبي إجازة يوم الخميس بسبب موعد في المستشفى', 'leave', { from: '2026-12-31', to: '2026-12-31', note: 'موعد في المستشفى' }, 'sub'],
  ['ابي اجازه 3 ايام', 'leave', {}, 'sub,from'],
  ['أبي إجازة من الخميس إلى الأحد', 'leave', { from: '2026-12-31', to: '2027-01-03' }, 'sub'],
  ['بغيت اجازه من الاربعاء لين السبت', 'leave', { from: '2026-12-30', to: '2027-01-02' }, 'sub'],
  ['أبي إجازة سنوية لمصر من 1 فبراير إلى 20 فبراير', 'leave', { sub: 'annual_out', dest: 'مصر', from: '2027-02-01', to: '2027-02-20' }],
  ['ممكن إجازة بكرة؟', 'leave', { from: '2026-12-29', to: '2026-12-29' }, 'sub'],
  ['ابي اجازة 10 رمضان', 'leave', { from: H(1448, 9, 10), to: H(1448, 9, 10) }, 'sub'],
  ['أبي إجازة بدون راتب من 1/2/2027 لمدة شهر', 'leave', { sub: 'unpaid', from: '2027-02-01', to: '2027-02-28' }],
  ['I want leave from Sunday to Tuesday', 'leave', { from: '2027-01-03', to: '2027-01-05' }, 'sub'],
  ['I need annual leave tomorrow for 3 days', 'leave', { sub: 'annual', from: '2026-12-29', to: '2026-12-31' }],
  ['Sick leave today', 'leave', { sub: 'sick', from: T, to: T }],
  ['please book me leave from January 5 to January 9', 'leave', { from: '2027-01-05', to: '2027-01-09' }, 'sub'],
  ['أبي إجازة الأحد 3 يناير', 'leave', { from: '2027-01-03', to: '2027-01-03' }, 'sub'], ['ابي سلفة 3000 على شهر', 'advance', { amount: 3000, inst: 1 }], ['ابي اطلع قبل الدوام بساعة اليوم', 'permit', { from: T, hours: 1 }], ['ابي رحلة عمل للدمام يومين من الاربعاء لحضور معرض', 'trip', { tdest: 'الدمام', trfrom: '2026-12-30', trto: '2026-12-31', tpurp: 'حضور معرض' }],
  // what is not clear is asked
  ['ابي إجازة نص يوم بكرة', 'leave', null, null, 'half'], ['أبي إجازة الاثنين 5 يناير', 'leave', null, null, 'which'], ['مصروف كهرباء 300 ريال و 50 مواقف', 'expense', null, null, 'sum'],
  ['أبي إجازة الإثنين', 'leave', null, null, 'two'], ['أبي إجازة أمس', 'leave', null, null, 'past'], ['أبي إجازة من الثلاثاء إلى اليوم', 'leave', null, null, 'order'],
  ['ابي اجازة من 10 يناير الى 5 يناير', 'leave', null, null, 'order'], ['أبي إجازة 31 فبراير', 'leave', null, null, 'bad'], ['أبي إجازة من الأحد إلى الثلاثاء يومين', 'leave', null, null, 'count'],
  ['أبي إجازة الأحد أو الثلاثاء', 'leave', null, null, 'which'], ['أبي إجازة الأحد والأربعاء', 'leave', null, null, 'apart'], ['I want leave on 5/1', 'leave', null, null, 'two'], ['أبي إجازة الأسبوع الجاي', 'leave', null, null, 'week'], ['ابي اجازه 20 ديسمبر', 'leave', null, null, 'past'],
  // permission to leave
  ['إذن ساعتين بكرة الصبح', 'permit', { from: '2026-12-29', hours: 2, when: ['الصبح'] }],
  ['أبي استئذان من 10 إلى 12 يوم الأربعاء', 'permit', { from: '2026-12-30', hours: 2, when: ['10:00', '12:00'] }],
  ['ابي استاذن بكره من الساعه 1 الى 3', 'permit', { from: '2026-12-29', hours: 2, when: ['13:00', '15:00'] }],
  ['أستأذن اليوم ساعة ونص', 'permit', { from: T, hours: 1.5 }], ['محتاج أطلع بدري اليوم ساعتين عشان ولدي', 'permit', { from: T, hours: 2, note: 'ولدي' }],
  ['أبي أتأخر بكرة ساعة', 'permit', { from: '2026-12-29', hours: 1 }], ['استئذان ٣ ساعات يوم الخميس', 'permit', { from: '2026-12-31', hours: 3 }], ['ابي استئذان بكرة', 'permit', { from: '2026-12-29' }, 'hours'],
  ['ابي استئذان بكرة من 11:30 الى 1', 'permit', { from: '2026-12-29', hours: 1.5, when: ['11:30', '13:00'] }], ['I need permission tomorrow for 2 hours', 'permit', { from: '2026-12-29', hours: 2 }],
  ['ابي استئذان 6 ساعات بكرة', 'permit', null, null, 'permit'], ['ابي استئذان ساعه بكرة من 10 الى 12', 'permit', null, null, 'hours'],
  // money
  ['سلفة 3000 على 3 أشهر', 'advance', { amount: 3000, inst: 3 }], ['أبي سلفة ٣٠٠٠ ريال', 'advance', { amount: 3000 }, 'inst'], ['ابغى سلفه الفين على شهرين', 'advance', { amount: 2000, inst: 2 }], ['ابي سلفة 5 آلاف على خمس دفعات بسبب إيجار البيت', 'advance', { amount: 5000, inst: 5, note: 'إيجار البيت' }],
  ['محتاج سلفة 3,000 وأسدد 500 كل شهر', 'advance', { amount: 3000, inst: 6 }], ['ابي سلفة على 4 اقساط', 'advance', { inst: 4 }, 'amount'], ['I need a salary advance of 3000 over 3 months', 'advance', { amount: 3000, inst: 3 }], ['ابي سلفة 3000 على 36 شهر', 'advance', null, null, 'inst'], ['ابي سلفة 3000 او 4000', 'advance', null, null, 'sum'],
  ['مصروف 250 بنزين', 'expense', { amount: 250, note: 'بنزين', cat: 'بنزين' }], ['دفعت 180 ريال غداء عميل من جيبي', 'expense', { amount: 180, note: 'غداء عميل', cat: 'غداء عميل' }], ['أبي أرفع مصروف 99.50 مواقف', 'expense', { amount: 99.5, note: 'مواقف', cat: 'مواقف' }], ['I want to claim expense 120 taxi', 'expense', { amount: 120 }], ['ابي مطالبة مصروفات 400', 'expense', { amount: 400 }, 'what'],
  // trips, overtime, remote work, a forgotten punch, a visa
  ['رحلة عمل لجدة من الأحد إلى الثلاثاء', 'trip', { tdest: 'جدة', trfrom: '2027-01-03', trto: '2027-01-05' }, 'aim'], ['أبي انتداب للرياض بكرة عشان اجتماع مع العميل', 'trip', { tdest: 'الرياض', trfrom: '2026-12-29', trto: '2026-12-29', tpurp: 'اجتماع مع العميل' }],
  ['أبي رحلة عمل إلى دبي من 10 إلى 12 يناير', 'trip', { tdest: 'دبي', tabroad: true, trfrom: '2027-01-10', trto: '2027-01-12' }, 'aim'], ['I need a business trip to Jeddah tomorrow for 2 days', 'trip', { tdest: 'Jeddah', trfrom: '2026-12-29', trto: '2026-12-30' }, 'aim'],
  ['أبي عمل إضافي بكرة 3 ساعات عشان الجرد', 'overtime', { otday: '2026-12-29', othours: 3, otwhy: 'الجرد' }], ['ابي اوفرتايم اليوم ساعتين', 'overtime', { otday: T, othours: 2 }, 'why'], ['أبي أشتغل من البيت بكرة عشان السباك', 'remote', { rmfrom: '2026-12-29', rmto: '2026-12-29', home: true, rmwhy: 'السباك' }],
  ['ودي اداوم عن بعد بكرة', 'remote', { rmfrom: '2026-12-29', rmto: '2026-12-29' }, 'why'], ['عندي زواج اخوي وابغى اجازة من 5 الى 6 يناير', 'leave', { from: '2027-01-05', to: '2027-01-06' }, 'sub'],
  ['عمل عن بعد من الأحد إلى الخميس', 'remote', { rmfrom: '2027-01-03', rmto: '2027-01-07' }, 'why'], ['نسيت أبصم أمس الخروج الساعة 5 العصر', 'punch', { pday: '2026-12-27', pout: '17:00' }], ['نسيت بصمة الدخول اليوم الساعة 8', 'punch', { pday: T, pin: '08:00' }], ['نسيت البصمه امس', 'punch', { pday: '2026-12-27' }, 'ptime'], ['نسيت بصمة الانصراف امس الساعة 5', 'punch', { pday: '2026-12-27' }, 'pout'],
  ['أبي تأشيرة خروج وعودة من 1 فبراير إلى 1 مارس', 'visa', { tfrom: '2027-02-01', tto: '2027-03-01' }] ];
for (const [q, k, f, miss, ask] of CMDS) { const r = D.read(q, O); let ok = r && r.k === k;
  if (ok && f) { const g = Object.fromEntries(Object.entries(r.f).filter(([x, v]) => v != null && !(x === 'cat' && !f.cat) && !(x === 'note' && !f.note && k === 'expense'))); try { A.deepStrictEqual(g, f); } catch (e) { ok = false; } }
  if (ok && !ask) ok = !r.ask.length && r.miss.join(',') === (miss || ''); if (ok && ask) ok = r.ask.some(a => a.c === ask); is(ok, q, show(r)); }
// questions, other people's requests and requests already made never open a form
const NOTS = ['كم يوم إجازة الزواج', 'كيف أطلب إجازة', 'كم رصيد إجازتي', 'أبي أعرف كم باقي من إجازتي', 'متى إجازة العيد', 'هل الإجازة السنوية 21 يوم', 'وش شروط السلفة', 'كم حد السلفة', 'سلفة 3000 كم القسط', 'إجازة الزواج 5 أيام', 'إجازة الوضع كم يوم', 'مين في إجازة بكرة', 'أبي أعتمد إجازة سالم بكرة', 'ارفض إجازة أحمد من الأحد',
  'أبي ألغي إجازتي يوم الأحد', 'أبي أعدل إجازتي من الأحد إلى الثلاثاء', 'وين وصل طلب إجازتي', 'إجازة سالم من الأحد إلى الثلاثاء', 'الموظف يبي إجازة بكرة', 'طلبت سلفة 3000 ولا وصلت', 'لو أخذت إجازة من الأحد إلى الخميس ينخصم الجمعة', 'هل يحق لي إجازة بدون راتب', 'أبي أشوف إجازات القسم بكرة', 'كم ساعة الاستئذان في الشهر', 'الاستئذان 3 ساعات مسموح', 'كيف أحسب العمل الإضافي ساعتين',
  'أجر ساعتين إضافي لراتب 5000', 'كم مصروفات هذا الشهر', 'المصروفات اليوم كم', 'وش بدل الانتداب لجدة', 'متى ينتهي عقدي', 'مدة الإجازة السنوية في نظام العمل', 'هل يخصم من راتبي إذا نسيت أبصم', 'نسيت كلمة المرور', 'رفضوا إجازتي من الأحد', 'أخذت إجازة مرضية 3 أيام الأسبوع الماضي', 'How many days is marriage leave', 'How do I request leave', 'Can my manager refuse leave from Sunday', 'What is my leave balance', 'who is on leave tomorrow', 'approve leave for Salem tomorrow', 'is overtime allowed on Friday',
  'أضيف موظف', 'راتب 5000 كم التأمينات', 'فاتورة 250 بنزين', 'أبي أسوي عرض سعر', 'مبيعات اليوم', 'الإجازة', 'سلفة', 'تقويم الإجازات من الأحد', 'شرح نموذج السلفة', 'أبي أضيف رصيد إجازة لموظف 5 أيام', 'من في إجازة اليوم', 'ابغى اجر الساعات الاضافية ٤ ساعات ونص', 'ابي اغير ايام الاجازه السنويه عندنا الى ٢٥ يوم'];
for (const q of NOTS) { const r = D.read(q, O); is(!r, 'not a request: ' + q, show(r)); }
// the bare request keeps its old way: the form opens empty
for (const q of ['أبي أطلب إجازة', 'ابي سلفه', 'I want to request leave']) { const r = D.read(q, O); is(!r || !r.has, 'nothing said but the kind: ' + q, show(r)); }
// one tap answers «which Monday?», and a short answer completes what was missing
{ const r = D.read('أبي إجازة الإثنين بسبب سفر', O), o = r.ask[0].opts; is(o.length === 2 && o[0][0] === T && o[1][0] === '2027-01-04', 'the two Mondays are offered'); const r2 = D.read(o[1][1], O); is(r2 && !r2.ask.length && r2.f.from === '2027-01-04' && r2.f.note === 'سفر', 'and the chosen one is read', show(r2)); }
{ let r = D.read('ابي سلفة 3000', O); r = D.read('على 3 اشهر', O, r); is(r && r.f.amount === 3000 && r.f.inst === 3 && !r.miss.length, 'the instalments said afterwards', show(r));
  r = D.read('4', O, D.read('ابي سلفة 3000', O)); is(r && r.f.amount === 3000 && r.f.inst === 4, 'as a bare number too', show(r));
  r = D.read('الثلاثاء', O, D.read('أبي إجازة سنوية من الأحد', O)); is(r && r.f.from === '2027-01-03' && r.f.to === '2027-01-05' && r.f.sub === 'annual', 'the last day said afterwards', show(r));
  r = D.read('ساعتين', O, D.read('ابي استئذان بكرة', O)); is(r && r.f.hours === 2 && r.f.from === '2026-12-29', 'the hours said afterwards', show(r));
  r = D.read('بكرة', O, D.read('أبي إجازة أمس', O)); is(r && !r.ask.length && r.f.from === '2026-12-29' && r.f.to === '2026-12-29', 'a right day after a wrong one', show(r));
  is(!D.read('كم رصيد إجازتي', O, D.read('ابي استئذان بكرة', O)), 'another question is not an answer'); }
// commands of HR and finance
for (const [q, c, job] of [['افرز المتقدمين على وظيفة المحاسب', 'sort', 'المحاسب'], ['ابي افرز المرشحين لوظيفة مدير مبيعات', 'sort', 'مدير مبيعات'], ['افرز المتقدمين', 'sort', ''], ['رتب المتقدمين على وظيفة سائق', 'sort', 'سائق'], ['رتب مقابلات وظيفة المحاسب', 'meet', 'المحاسب'], ['جدول المقابلات لوظيفة أخصائي موارد بشرية', 'meet', 'أخصائي موارد بشرية'], ['رتب المقابلات', 'meet', ''], ['راجع مسير هذا الشهر', 'pay'], ['دقق الرواتب', 'pay'], ['راجع مسير الرواتب هذا الشهر', 'pay'],
  ['sort the applicants for the accountant job', 'sort', 'accountant'], ['arrange interviews for the driver position', 'meet', 'driver'], ["review this month's payroll", 'pay'], ['review payroll', 'pay']]) { const r = D.cmd(q); is(r && r.c === c && (job == null || r.job === job), 'command: ' + q, JSON.stringify(r)); }
for (const q of ['كيف أفرز المتقدمين', 'كم متقدم على وظيفة المحاسب', 'كيف أرتب مقابلات', 'متى المقابلات', 'هل راجعت المسير', 'رتب الموظفين حسب الراتب', 'راجع عقد الموظف', 'how do I sort the applicants', 'المقابلات', 'مسير هذا الشهر كم']) is(!D.cmd(q), 'not a command: ' + q, JSON.stringify(D.cmd(q)));

// ---- the groups: only the requirements count ----
const bare = x => JSON.stringify([x.g, x.ok.map(y => [y.k, y.t, y.has]), x.no]), Q = { must: ['إعداد الرواتب', 'Excel'], nice: ['SAP'], years: 3, edu: 'bachelor', langs: ['en'], certs: [] };
const CV = 'محمد علي\nخبرة 5 سنوات في الرواتب\nExcel\nبكالوريوس محاسبة\nالإنجليزية: جيد', an = t => ({ m: C.analyse(t, Q, { today: T }), cv: true, fresh: true }), g = t => D.group(an(t), Q);
is(D.mustOf(Q) === 5 && D.mustOf({ must: [], nice: ['x'] }) === 0, 'the requirements counted');
is(g(CV).g === 'fit' && g(CV).ok.length === 5 && /الرواتب/.test(g(CV).ok[0].ev), 'everything asked for is there', JSON.stringify(g(CV)));
is(g(CV.replace('Excel', '')).g === 'look' && g(CV.replace('Excel', '')).no[0].t === 'Excel', 'one thing missing: a second look, and it says which');
is(g(CV.replace('Excel', '').replace('5 سنوات', 'سنتين')).g === 'not', 'two missing: does not cover the requirements');
is(['العمر 24\nأنثى\nعزباء\nالجنسية: هندي', 'العمر 58\nذكر\nمتزوج\nالجنسية: سعودي'].every(x => bare(g(CV + '\n' + x)) === bare(g(CV))), 'age, gender, marital status and nationality change nothing');
is(D.group({ cv: false }, Q).why === 'nocv' && D.group({ cv: true, err: 'x' }, Q).g === 'look' && D.group({ cv: true, m: null }, Q).g === 'todo' && D.group(Object.assign(an(CV), { fresh: false }), Q).g === 'todo', 'no CV or an unreadable one: a person looks; an old analysis is done again');

// ---- the free times ----
const dy = (d, w, emps, room) => ({ d, dow: w, emps: emps.map((e, i) => Object.assign({ id: 'e' + i, busy: [] }, e)), room: room || [] }), S = { f: 480, t: 960 };
const DS = [dy('2027-01-03', 0, [{ ...S, busy: [[540, 600, 'meeting']] }, { ...S, busy: [[660, 705, 'interview']] }]), dy('2027-01-04', 1, [S, { off: 'leave' }]), dy('2027-01-05', 2, [S, { f: 720, t: 1200 }], [[780, 840, 'room']]), dy('2027-01-08', 5, [S, S])];
const o = { from: 540, to: 900, wd: [0, 1, 2, 3, 4], mins: 45, gap: 15, n: 20 }, s = D.slots(DS, o), of = d => s.slots.filter(x => x.d === d).map(x => D.hm(x.m)).join(' ');
is(of('2027-01-03') === '10:00 12:00 13:00 14:00', 'free for both, with the break kept from another interview', of('2027-01-03'));
is(of('2027-01-05') === '12:00 14:00', 'inside both shifts, and the room free', of('2027-01-05')); is(!of('2027-01-04') && s.why.leave[0] === '2027-01-04' && s.why.day[0] === '2027-01-08', 'a day on leave and a day not chosen are closed, and it says why');
is(s.slots.every(x => DS.find(d => d.d === x.d).emps.every(e => e.busy.every(b => b[1] <= x.m || b[0] >= x.m + 45))) && s.slots.every((x, i) => !i || s.slots[i - 1].d !== x.d || x.m - s.slots[i - 1].m >= 60), 'never over anything, and always a break between two');
is(D.slots(DS, { ...o, n: 3 }).slots.length === 3, 'no more than asked for'); is(D.slots([DS[0]], { ...o, now: { d: '2027-01-03', m: 600 } }).slots[0].m === 720, 'not sooner than two hours from now');
is(D.clash(DS, '2027-01-03', 570, 45) === 'meeting' && D.clash(DS, '2027-01-04', 600, 45) === 'leave' && D.clash(DS, '2027-01-05', 600, 45) === 'shift' && D.clash(DS, '2027-01-05', 800, 45) === 'room' && D.clash(DS, '2027-01-03', 720, 45) === '' && D.clash(DS, '2028-01-01', 720, 45) === 'range', 'a time written by hand says what it runs into');
{ const big = Array.from({ length: 31 }, (x, i) => dy('2027-01-' + String(i + 1).padStart(2, '0'), i % 7, Array.from({ length: 10 }, () => ({ ...S, busy: Array.from({ length: 8 }, (y, j) => [480 + j * 60, 500 + j * 60, 'meeting']) })))), t0 = Date.now(); D.slots(big, { ...o, n: 60 }); is(Date.now() - t0 < 200, 'ten interviewers over a month at once'); }
console.log(`dopure: ${n} checked (${CMDS.length} requests, ${NOTS.length} near misses), ${bad} failed`); process.exit(bad ? 1 : 0);
