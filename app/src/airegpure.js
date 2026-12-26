'use strict';
/* 0377: the register of AI systems — what is counted and how, no screen (node app/tests/aireg_test.js).
   The layers are those SDAIA's study names (spa.gov.sa/N2762813): six, and two that cross them. The questions are Waad's own, written to guide,
   and are never shown as the official text. */
const AIREG = (() => {
  const LAYERS = [
    ['infra', 'طبقة البنية التحتية', ['هل تعرفون أين يعمل النظام ومن يشغّله؟', 'هل يستمر العمل إذا توقف النظام يوما كاملا؟']],
    ['data', 'طبقة البيانات', ['هل تعرفون ما البيانات التي تدخل النظام؟', 'هل تُدخلون أقل قدر من البيانات الشخصية يكفي للغرض؟']],
    ['models', 'طبقة النماذج', ['هل تعرفون النموذج المستخدم ومن طوّره؟', 'هل جرّبتم نتائجه على حالات من عملكم قبل الاعتماد عليها؟']],
    ['ops', 'طبقة العمليات', ['هل يتابع شخص محدد عمل النظام وأخطاءه؟', 'هل تُسجَّل التغييرات والأعطال؟']],
    ['orch', 'طبقة التنسيق', ['هل تعرفون الأنظمة المرتبطة به وما ينتقل بينها؟', 'هل يمكن تغيير المورد دون أن يتوقف العمل؟']],
    ['apps', 'طبقة التطبيقات', ['هل يعرف المستخدمون متى يراجعون النتيجة قبل استخدامها؟', 'هل يعرف من يتعامل مع النظام أنه ذكاء اصطناعي؟']],
    ['gov', 'طبقة الحوكمة', ['هل للنظام مسؤول محدد وموعد مراجعة؟', 'هل يعرف الموظفون سياسة استخدام الذكاء الاصطناعي؟']],
    ['sec', 'طبقة السلامة والأمن', ['هل يدخل كل مستخدم بحسابه وبالصلاحية التي يحتاجها فقط؟', 'هل يعرف الموظفون كيف يبلّغون عن خطأ أو تسرب؟']]];
  const CROSS = new Set(['gov', 'sec']);   // the two layers that cross the six
  // a layer: open = a question not answered, no = a «no», partly = a «partly», na = nothing applies, yes
  const layer = (k, ans) => { const a = [1, 2].map(i => (ans.find(x => x.q === k + i) || {}).answer);
    return a.some(x => !x) ? 'open' : a.includes('no') ? 'no' : a.includes('partly') ? 'partly' : a.every(x => x === 'na') ? 'na' : 'yes'; };
  // may a trial start without a decision? Only when the three questions are all «no» and it was never refused (the database holds the same rule, 0377 ai_sensitive)
  const sensitive = s => !(s.personal_data === false && s.leaves_ksa === false && s.decides_people === false && !s.refused_on);
  // the answers the approval stands on: a change of any of them, the name too, cancels it (0377 ai_systems_guard)
  const KEYS = ['name', 'purpose', 'in_house', 'party_id', 'supplier_name', 'decides_people', 'decides_on', 'human_review', 'personal_data', 'leaves_ksa', 'data_where'];
  const keyChange = (a, b) => KEYS.filter(k => JSON.stringify(Array.isArray(a[k]) ? a[k].slice().sort() : a[k] == null ? null : a[k]) !== JSON.stringify(Array.isArray(b[k]) ? b[k].slice().sort() : b[k] == null ? null : b[k]));
  // what needs attention (gone: its owner is here no longer); the database counts the same for the report (0377 ai_counts)
  const flags = (s, today) => { const u = s.status === 'use', f = [];
    if (u && (!s.owner_user || s.gone)) f.push('owner');
    if ((u || (s.status === 'trial' && sensitive(s))) && s.decision !== 'approved') f.push('decision');
    if ((u || s.status === 'trial') && s.peer_due) f.push('peer');
    if (u && s.decides_people === true && s.human_review !== true) f.push('human');
    if (u && s.personal_data === true && !s.ropa_id) f.push('ropa');
    if ((u || s.status === 'trial') && s.review_on && s.review_on <= today) f.push('review');
    return f; };
  // what is recorded of the framework's path (spa.gov.sa/N2633725): scope, assessment, treatment, a review done and not overdue
  const stages = (s, risks, today) => { const open = risks.filter(r => r.status === 'open');
    return [!!(s.purpose && s.owner_user && s.decides_people != null && s.personal_data != null && s.leaves_ksa != null), risks.length > 0,
      risks.length > 0 && open.every(r => r.treatment === 'accept' || !!(r.action || '').trim()), !!(s.reviewed_on && s.review_on && s.review_on > today)]; };
  // what is missing before it can be approved (the database refuses the same)
  const missing = s => [!s.purpose && 'purpose', (!s.owner_user || s.gone) && 'owner', s.decides_people == null && 'decides', s.decides_people === true && s.human_review == null && 'human', s.personal_data == null && 'personal', s.leaves_ksa == null && 'leaves'].filter(Boolean);
  return { LAYERS, CROSS, sensitive, keyChange, layer, flags, stages, missing };
})();
if (typeof module !== 'undefined') module.exports = AIREG;
