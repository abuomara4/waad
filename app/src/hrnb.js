'use strict';
/* ===== 0322 «غير موجودة» HR part B: the menu entries, the bell and the profession-wage warning =====
   The screens load on their first visit (hrnew_b.js: build.py LAZY_VIEWS); the figures are pure (hrnbpure.js). */

// the menu (core.js calls it in the HR group, the HR delegates' group and «خدماتي»)
function hrnbNav(it, who) {
  const push = (...xs) => xs.forEach(x => { if (!it.some(y => y.h === x.h)) it.push(x); });
  const p = k => !!(S.perms && S.perms.has(k)), f = S.hnb || {}, camp = typeof navNiche === 'function' && navNiche('#/housing');
  if (who === 'emp') {
    push({ h: '#/traincal', t: 'تقويم الدورات' }, { h: '#/govreq', t: 'طلباتي من الشؤون الحكومية' });
    if (f.agent) push({ h: '#/mygov', t: 'مهامي في الشؤون الحكومية', pill: NAVC.ga });
    if (f.house) push({ h: '#/myhousing', t: 'سكني' });
    if (f.lti) push({ h: '#/mylti', t: 'حوافزي طويلة الأجل' });
    return;
  }
  if (who === 'del') {
    if (p('hr_train')) push({ h: '#/traincal', t: 'تقويم الدورات' });
    if (p('hr_pay')) push({ h: '#/lti', t: 'الحوافز طويلة الأجل والأسهم' }, { h: '#/profwage', t: 'أجر المهنة في قرارات التوطين' }, { h: '#/wagehold', t: 'الحجز على الراتب للديون' });
    if (p('hr_emp')) { push({ h: '#/govaffairs', t: 'الشؤون الحكومية' }, { h: '#/govviol', t: 'المخالفات الحكومية' }, { h: '#/hse', t: 'تقييم المخاطر لكل نشاط' });
      if (camp) push({ h: '#/housingtix', t: 'بلاغات صيانة السكن' }, { h: '#/housinginsp', t: 'جولات تفتيش السكن' }, { h: '#/camptrans', t: 'النقل والإعاشة' }); }
    return;
  }
  if (!isHR()) return;
  push({ h: '#/traincal', t: 'تقويم الدورات' }, { h: '#/lti', t: 'الحوافز طويلة الأجل والأسهم' }, { h: '#/profwage', t: 'أجر المهنة في قرارات التوطين' }, { h: '#/wagehold', t: 'الحجز على الراتب للديون' },
    { h: '#/govaffairs', t: 'الشؤون الحكومية' }, { h: '#/govviol', t: 'المخالفات الحكومية' }, { h: '#/hse', t: 'تقييم المخاطر لكل نشاط' });
  if (camp) push({ h: '#/housingtix', t: 'بلاغات صيانة السكن' }, { h: '#/housinginsp', t: 'جولات تفتيش السكن' }, { h: '#/camptrans', t: 'النقل والإعاشة' });
}

// the bell: the agent's tasks, requests waiting for the team, violations to object to, my repaired housing reports, assessments due for review
async function hrnbNotifs(add, safe) {
  const f = {}, me = S.myEmp && S.myEmp.id;
  if (me) {
    const [ag, gr, mh] = await Promise.all([safe(db.get('ga_agents', { company_id: 'eq.' + S.cid, employee_id: 'eq.' + me, active: 'is.true', select: 'employee_id' })),
      safe(db.get('lti_grants', { company_id: 'eq.' + S.cid, employee_id: 'eq.' + me, status: 'in.(approved,ended)', select: 'id', limit: 1 })), safe(db.rpc('my_housing', { p_company: S.cid }))]);
    f.agent = !!(ag && ag.length); f.lti = !!(gr && gr.length); f.house = !!(mh && mh.unit);
    if (f.agent) { const t = (await safe(db.rpc('my_ga_tasks', { p_company: S.cid }))) || [], late = t.filter(x => x.due_on && x.due_on < today()).length;
      if (t.length !== (NAVC.ga || 0)) { NAVC.ga = t.length; NAVC.redraw = 1; }
      if (t.length) add(t.length + ' ' + tr('معاملات حكومية مسندة إليك') + (late ? ' · ' + late + ' ' + tr('متأخرة') : ''), '#/mygov', { hot: !!late }); }
    if (f.house) { const d = (await safe(db.get('housing_tickets', { company_id: 'eq.' + S.cid, employee_id: 'eq.' + me, status: 'eq.done', select: 'id' }))) || [];
      if (d.length) add(d.length + ' ' + tr('بلاغات صيانة أُصلحت، أكّد الإصلاح أو أعد فتحها'), '#/myhousing', { hot: 1 }); }
  }
  const old = S.hnb || {}; if (old.agent !== f.agent || old.lti !== f.lti || old.house !== f.house) { S.hnb = f; NAVC.redraw = 1; }
  if (hrCan('hr_emp')) {
    const b = await safe(db.rpc('ga_board', { p_company: S.cid }));
    if (b && b.unassigned) add(b.unassigned + ' ' + tr('طلبات للشؤون الحكومية بانتظار التكليف'), '#/govaffairs', { hot: 1 });
    if (b && b.late) add(b.late + ' ' + tr('معاملات حكومية تجاوزت موعدها'), '#/govaffairs', { hot: 1 });
    if (b && b.viol_deadline) add(b.viol_deadline + ' ' + tr('مخالفات حكومية تنتهي مهلة الاعتراض عليها خلال أسبوع'), '#/govviol', { hot: 1 });
    const rv = await safe(db.get('hse_assess', { company_id: 'eq.' + S.cid, status: 'eq.approved', review_on: 'lte.' + new Date(Date.now() + 14 * 864e5).toISOString().slice(0, 10), select: 'id' }));
    if (rv && rv.length) add(rv.length + ' ' + tr('تقييمات مخاطر حان موعد مراجعتها'), '#/hse');
    if (typeof navNiche === 'function' && navNiche('#/housing')) { const o = await safe(db.get('housing_tickets', { company_id: 'eq.' + S.cid, status: 'eq.open', select: 'id' }));
      if (o && o.length) add(o.length + ' ' + tr('بلاغات صيانة سكن جديدة'), '#/housingtix', { hot: 1 }); }
  }
}

// on hiring, an offer or a salary change: warn (never block) when the wage is under the figure the profession needs to count for localization
async function profWageWarn(title, basic, housing, total, saudi) {
  if (!title || !(hrCan('hr_emp') || hrCan('hr_recruit') || hrCan('hr_pay'))) return;
  try {
    const r = await db.rpc('prof_wage_check', { p_company: S.cid, p_title: title, p_basic: +basic || 0, p_housing: +housing || 0, p_total: +total || 0, p_saudi: saudi == null ? true : !!saudi });
    if (r && r.found && r.below) toast(tr(saudi == null ? 'إن كان سعوديا: أجره أقل من الأجر الذي تحتاجه مهنة' : 'الأجر أقل من الأجر الذي تحتاجه مهنة') + ' «' + (LANG === 'en' && r.profession_en || uN(r.profession)) + '» ' + tr('ليُحتسب في نسبة التوطين')
      + ': ' + money(r.floor) + (r.floor_lo ? ' ' + tr('ولحملة الدبلوم') + ' ' + money(r.floor_lo) : '') + ' (' + tr('قرار') + ' ' + r.decision_no + (r.verified ? '' : ' · ' + tr('للتحقق')) + ')');
  } catch (e) { /* no rule or no permission: nothing to say */ }
}
