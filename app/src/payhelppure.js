'use strict';
/* ===== pure texts and sums of «المساعد» (0395): what each finding of a payroll says, and what a supplier's earlier bills suggest: node app/tests/payhelp_test.js ===== */
const PH95 = (() => {
  const n = v => +(v || 0), r2 = v => Math.round((v + Number.EPSILON) * 100) / 100;
  // code: [short name for the filter, what was found, why it matters, how it is fixed]. fix: calc = work him out again · all = the whole payroll again ·
  // line = his line in the payroll · emp = his data (the form of his file) · anything else is a screen (RUN and EMP are filled in)
  const C = {
    missing: ['غير موجود في المسير', 'على رأس العمل وليس في المسير', 'لن يُصرف له أجر هذا الشهر إن اعتُمد المسير كما هو.', 'all'],
    after_end: ['مغادر في المسير', 'في المسير بعد آخر يوم عمل له', 'سيُصرف له أجر شهر لم يعمل فيه.', 'calc'],
    part_full: ['جزء من الشهر', 'باشر أو غادر خلال الشهر وأيامه المدفوعة أكثر من أيام عمله', 'سيُصرف له أجر أيام لم يعمل فيها.', 'calc'],
    changed: ['بيانات تغيّرت', 'تغيّرت بياناته بعد إعداد المسير', 'بنده محسوب على البيانات القديمة.', 'calc'],
    stale: ['حُسب مرتين', 'في بنده ما دخل في مسير معتمد آخر', 'لا يُعتمد المسير قبل إعادة الاحتساب أو كتابة سبب اعتماد البند.', 'calc'],
    loan_over: ['سلفة سُددت', 'قسط سلفة يزيد على ما بقي منها', 'سيُحسم منه ما سبق سداده.', 'calc'],
    kept: ['مبالغ لم تدخل', 'مبالغ أو ساعات كُتبت له ولم تدخل بنده', 'قرر إضافتها أو تركها من صفحة المسير.', '#/payroll/RUN'],
    basis: ['تحول إلى اليومي', 'تحوّل إلى الأجر اليومي وأيام قبل التحول ليست في أي مسير', 'راجع أولا هل صُرفت له بطريقة أخرى.', '#/offcycle'],
    settle: ['مخالصة تنتظر المسير', 'مخالصته تعتمد على هذا المسير وهو ليس فيه', 'أجر الشهر السابق لن يصله من المخالصة ولا من المسير.', '#/eos?e=EMP'],
    gap: ['شهر سابق بلا مسير', 'لم يدخل مسير الشهر السابق وهو على رأس العمل', 'راجع أولا هل صُرف له بطريقة أخرى.', '#/retro'],
    wage: ['تغيّر الأجر', 'تغيّر أجره بلا سبب مكتوب', 'من عدّل الأجر لم يكتب السبب. تأكد من القرار قبل الصرف.', '#/emp/EMP'],
    iban_dup: ['آيبان مكرر', 'الآيبان نفسه مسجل لموظف آخر', 'يذهب راتبان إلى حساب واحد.', 'emp'],
    iban_none: ['بلا آيبان', 'لا آيبان في ملفه', 'لن يدخل ملف البنك ولا ملف حماية الأجور.', 'emp'],
    iban_bad: ['آيبان غير صحيح', 'رقم التحقق في الآيبان لا يطابق', 'قد يرفض البنك التحويل.', 'emp'],
    id_dup: ['هوية مكررة', 'رقم الهوية نفسه مسجل لموظف آخر', 'قد يكون شخص واحد مسجلا مرتين.', 'emp'],
    net: ['صافي صفر أو سالب', 'لا يبقى له صافي يُصرف', 'استغرقت الحسميات والغياب أجره كله. راجع البنود قبل الاعتماد.', 'line'],
    half: ['حسميات فوق النصف', 'الحسميات تزيد على نصف أجره', 'لا تزيد المبالغ المحسومة على نصف الأجر المستحق (المادة 93).', 'line'],
    ot_typed: ['إضافي بلا طلب', 'ساعات إضافي مكتوبة باليد بلا طلب معتمد', 'لا يوجد في وعد ما يثبت هذه الساعات.', 'line'],
    ot_high: ['إضافي غير معتاد', 'ساعاته الإضافية أعلى كثيرا من المعتاد', 'قارنها بالحضور والطلبات قبل الصرف.', 'line'],
    no_att: ['شهر بلا بصمة', 'لا بصمة له طوال الفترة وأجره كامل', 'زملاؤه يبصمون، ولا إجازة معتمدة تفسر غيابه.', 'emp'],
    paper: ['وثيقة منتهية', 'وثيقة منتهية لموظف يُصرف له', 'جدّدها أو سجّل تجديدها في ملفه.', '#/docs/EMP'],
    gosi: ['فرق في التأمينات', 'حصة التأمينات لا تطابق أجره', 'المحسوم منه غير ما يعطيه أجره الخاضع للاشتراك.', 'calc'],
    allow: ['بدل مكرر', 'بدل مسجل له مرتين', 'سيُصرف البدل مرتين كل شهر.', '#/docs/EMP'],
    loan: ['قسط سلفة ناقص', 'قسط سلفة مستحق لم يُحسم كاملا', 'اعتُمدت السلفة ولم يدخل قسطها في المسير.', 'all'],
    retro: ['أثر رجعي لم يُحسب', 'له زيادة أو بدل بتاريخ سابق ولم تُحسب فروقاته', 'قد يبقى له مبلغ عن أشهر مضت.', '#/retro'],
    jump: ['تغيّر الصافي', 'تغيّر صافيه كثيرا عن الشهر السابق', 'لا يفسره غياب ولا إضافي ولا سلفة ولا زيادة مكتوبة السبب.', '#/payvar?run=RUN'],
  };
  const PAPER = { iqama: 'إقامته منتهية', work_permit: 'رخصة عمله منتهية', contract: 'عقده المسجل منتهٍ' };
  // the same finding read another way
  const say = r => { const f = r.facts || {}, x = C[r.code] || [r.code, r.code, '', 'emp'], o = { t: x[1], why: x[2], fix: x[3] };
    if (r.code === 'wage' && r.ref === 'nolog') Object.assign(o, { t: 'أجره في المسير غير أجر الشهر السابق', why: 'لا يوجد في سجل الأجور تعديل يفسر الفرق.' });
    if (r.code === 'paper' && PAPER[f.doc]) o.t = PAPER[f.doc];
    if (r.code === 'net' && r.level === 'info') Object.assign(o, { t: 'لا صافي له هذا الشهر', why: 'أجره صُرف مقدما، أو كان في إجازة بدون أجر.' });
    if (r.code === 'allow' && f.twin !== 'allow') o.t = f.twin === 'housing' ? 'بدل سكن إضافي وفي ملفه بدل سكن' : 'بدل نقل إضافي وفي ملفه بدل نقل';
    if (r.code === 'loan' && r.level === 'info') Object.assign(o, { t: 'حُسم جزء من قسط السلفة فقط', why: 'القسط حتى 10% من الأجر ما لم يوافق على أكثر (المادة 92)، وكل الحسميات حتى نصفه (المادة 93). والباقي للشهر القادم.', fix: '#/loans' });
    if (r.code === 'no_att' && f.shift === false) o.why = 'لا وردية له، فلا يحسب وعد غيابه. حدد ورديته ثم أعد الاحتساب.';
    return o; };
  // the figures behind it: [label, kind, value]; kind m money · n number · d day · p per cent · t a text of ours · x typed by people · w words of HS81.WHY
  const JUMP = [['wage', 'الأجر'], ['bonus', 'مكافأة'], ['gosi', 'التأمينات'], ['ded', 'حسميات مكتوبة باليد']];
  const figs = r => { const f = r.facts || {}, o = [], add = (t, k, v) => { if (v !== null && v !== undefined && v !== '' && !(k === 'm' && !n(v)) && !(k === 'n' && !n(v))) o.push([t, k, v]); };
    switch (r.code) {
      case 'missing': add('تاريخ المباشرة', 'd', f.hire); add('أجره الشهري', 'm', r.amount); break;
      case 'after_end': add('آخر يوم عمل', 'd', f.end); add('الصافي', 'm', r.amount); break;
      case 'part_full': add('أيام مدفوعة', 'n', f.paid); o.push(['أيام عمله', 'n', n(f.days)]); add('تاريخ المباشرة', 'd', f.hire); add('آخر يوم عمل', 'd', f.end); break;
      case 'changed': add('ما تغيّر', 'w', f.why); break;
      case 'stale': case 'loan_over': add('البند', 'w', [f.why]); add('المبلغ', 'm', r.amount); add('في مسير', 't', f.month); break;
      case 'kept': add('مكافأة', 'm', f.bonus); add('ساعات العمل الإضافي', 'n', f.ot); add('حسميات', 'm', f.ded); break;
      case 'basis': add('من', 'd', f.from); add('إلى', 'd', f.to); add('الأيام', 'n', f.days); add('المبلغ', 'm', r.amount); break;
      case 'wage': add('كان', 'm', f.from); add('صار', 'm', f.to); add('من تاريخ', 'd', f.on); break;
      case 'iban_dup': case 'id_dup': add('آخر أربعة أرقام', 't', f.last); (f.with || []).slice(0, 3).forEach(w => add('الموظف الآخر', 'x', w.name + ' · ' + w.no)); if (!(f.with || []).length) add('موظفون في فرع آخر', 'n', f.n); break;
      case 'iban_none': add('الصافي', 'm', r.amount); break;
      case 'iban_bad': add('آخر أربعة أرقام', 't', f.last); add('الصافي', 'm', r.amount); break;
      case 'net': add('المستحق', 'm', f.due); add('مجموع الحسميات', 'm', f.ded); add('غياب وتأخير ومرضية', 'm', f.off); add('صُرف مقدما', 'm', f.pre); add('يُرحّل إلى الشهر القادم', 'm', f.carry); break;
      case 'half': add('مجموع الحسميات', 'm', f.ded); add('نصف الأجر', 'm', f.half); break;
      case 'ot_typed': add('ساعات مكتوبة', 'n', f.typed); o.push(['ساعات بطلب معتمد', 'n', n(f.approved)]); add('ساعات من الحضور', 'n', f.att); break;
      case 'ot_high': add('ساعات هذا الشهر', 'n', f.hours); o.push(['معدله في الأشهر السابقة', 'n', n(f.usual)]); break;
      case 'no_att': add('من', 'd', f.from); add('إلى', 'd', f.to); add('الصافي', 'm', r.amount); break;
      case 'paper': add('تاريخ الانتهاء', 'd', f.due); break;
      case 'gosi': o.push(['في المسير', 'm', n(f.line)], ['المحسوب من أجره', 'm', n(f.calc)]); if (Math.abs(n(f.er_line) - n(f.er_calc)) > 0.05) o.push(['حصة المنشأة في المسير', 'm', n(f.er_line)], ['والمحسوب', 'm', n(f.er_calc)]); break;
      case 'allow': add('البدل', 'x', f.name); add('المبلغ', 'm', f.amount); break;
      case 'loan': add('القسط', 'm', f.want); o.push(['المحسوم', 'm', n(f.here)]); add('الباقي من السلفة', 'm', f.rest); break;
      case 'jump': { add('كان', 'm', f.was); add('صار', 'm', f.now); add('نسبة التغير', 'p', f.pct);
        const big = JUMP.map(([k, t]) => [t, n(f[k])]).filter(x => x[1]).sort((a, b) => Math.abs(b[1]) - Math.abs(a[1])).slice(0, 2); big.forEach(([t, v]) => o.push([t, '+', v])); break; }
    }
    return o; };
  const LV = { error: ['خطأ', 'bad'], check: ['للتأكد', 'wait'], info: ['معلومة', 'info'] };
  const key = r => [r.emp, r.code, r.ref || ''].join('|');
  // what is still open, and what HR has looked into
  const count = rows => (rows || []).reduce((a, r) => { a[r.mark ? 'done' : r.level]++; return a; }, { error: 0, check: 0, info: 0, done: 0 });
  // approval itself says the first three in its own words (s81Approve): the helper's part of that window leaves them out
  const SAID = ['changed', 'stale', 'loan_over', 'missing', 'after_end'];
  const open = (rows, skip = []) => (rows || []).filter(r => r.level === 'error' && !r.mark && !skip.includes(r.code));
  // [{code, name, rows}] most first
  const group = rows => { const m = {}; (rows || []).forEach(r => (m[r.code] = m[r.code] || []).push(r)); return Object.keys(m).map(c => ({ code: c, name: (C[c] || [c])[0], rows: m[c] })).sort((a, b) => b.rows.length - a.rows.length || (a.code < b.code ? -1 : 1)); };
  const pick = (rows, { lv = 'open', code = '' } = {}) => (rows || []).filter(r => (!code || r.code === code) && (lv === 'done' ? !!r.mark : lv === 'all' ? true : !r.mark && (lv === 'open' ? true : r.level === lv)));
  const canMark = r => !['stale', 'loan_over'].includes(r.code);
  const href = (r, run) => { const x = say(r).fix; return x === 'emp' ? '#/emp/' + r.emp : x === 'line' ? '#/payroll/' + run + '?e=' + r.emp : x[0] === '#' ? x.replace('RUN', run).replace('EMP', r.emp) : ''; };

  /* ---- a supplier's next bill, from bill_hint ---- */
  // the account is offered only while it is still one the form can take
  const account = (h, codes) => h && h.account && codes.includes(h.account.code) ? h.account : null;
  // far from his usual: more than twice the middle of at least four bills
  const far = (total, u) => !!u && n(u.of) >= 4 && n(u.median) > 0 && n(total) > n(u.median) * 2 ? r2(n(total) / n(u.median)) : 0;
  // a unit price more than 20% above the last one: the per cent, or 0. In a currency the same currency is compared, otherwise both in riyals
  const dearer = (price, last, cur, rate) => { if (!last || !(n(price) > 0)) return 0; const same = cur && last.cur === cur && n(last.fx) > 0, was = same ? n(last.fx) : n(last.price), now = same ? n(price) : n(price) * (cur ? n(rate) : 1);
    return was > 0 && now > was * 1.2 + 1e-9 ? Math.round((now / was - 1) * 100) : 0; };
  return { C, LV, SAID, say, figs, key, count, open, group, pick, canMark, href, account, far, dearer };
})();
if (typeof module !== 'undefined') module.exports = PH95;
