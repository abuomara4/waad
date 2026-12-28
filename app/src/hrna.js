'use strict';
/* ===== 0319 «غير موجودة» HR part A: the menu entries and the punch's in-device signs =====
   The screens load on their first visit (hrnew_a.js: build.py LAZY_VIEWS); the figures are pure (hrnapure.js). */

// the menu (core.js calls it in the HR group, the HR delegates' group, «خدماتي» and finance's shared group)
function hrnaNav(it, who) {
  const push = (...xs) => xs.forEach(x => { if (!it.some(y => y.h === x.h)) it.push(x); });
  const p = k => !!(S.perms && S.perms.has(k));
  if (who === 'emp') { if (S.emp && NAVC.jin) push({ h: '#/jobsin', t: 'الوظائف الداخلية', pill: NAVC.jnew });   // 0394: only while the company offers one, or he has applied
    if (S.emp && (((S.company || {}).referral_cfg) || {}).on) push({ h: '#/refer', t: 'رشّح معارفك' }); return; }
  if (who === 'del') {
    if (p('hr_att')) push({ h: '#/attreport', t: 'تقرير الحضور الشهري' }, { h: '#/leavebal', t: 'أرصدة الإجازات في تاريخ' });
    if (p('hr_pay')) push({ h: '#/wpsindex', t: 'مؤشر حماية الأجور' }, { h: '#/inkind', t: 'السكن العيني والتأمينات' });
    if (p('hr_recruit')) push({ h: '#/referrals', t: 'ترشيحات الموظفين' });
    if (p('hr_emp')) push({ h: '#/onbprogress', t: 'تقدم التهيئة' });
    if (p('hr_disc')) push({ h: '#/perfcycle', t: 'دورة الأداء خطوة بخطوة' });
    return;
  }
  if (!isHR()) { if (has('finance')) push({ h: '#/wpsindex', t: 'مؤشر حماية الأجور' }, { h: '#/inkind', t: 'السكن العيني والتأمينات' }, { h: '#/leavebal', t: 'أرصدة الإجازات في تاريخ' }, { h: '#/attreport', t: 'تقرير الحضور الشهري' }); return; }
  push({ h: '#/orgplan', t: 'نسخ الهيكل وإعادة الهيكلة' }, { h: '#/attreport', t: 'تقرير الحضور الشهري' }, { h: '#/leavebal', t: 'أرصدة الإجازات في تاريخ' },
    { h: '#/wpsindex', t: 'مؤشر حماية الأجور' }, { h: '#/inkind', t: 'السكن العيني والتأمينات' }, { h: '#/referrals', t: 'ترشيحات الموظفين' },
    { h: '#/onbprogress', t: 'تقدم التهيئة' }, { h: '#/perfcycle', t: 'دورة الأداء خطوة بخطوة' });
}

// internal vacancies (0394): the menu entry appears while one is open or he has applied before; the count is what is new to him
async function jobsInNotifs(add, safe) {
  if (!S.emp) return;
  const n = await safe(db.rpc('internal_jobs_count', { p_company: S.cid })), on = !!(n && (+n.open || +n.mine)), fresh = n ? +n.fresh || 0 : 0;
  if (on !== !!NAVC.jin || fresh !== (NAVC.jnew || 0)) { NAVC.jin = on; NAVC.jnew = fresh; NAVC.redraw = 1; }
  if (fresh) add(fresh + ' ' + tr('وظائف داخلية يمكنك التقدم لها'), '#/jobsin');
}

// what the device saw at the punch: the location fix and, with a selfie, the browser's own face detector (nothing leaves the device but the signs)
async function attDevFlags(pos, photo) {
  const c = pos && pos.coords ? { lat: pos.coords.latitude, lng: pos.coords.longitude, acc: pos.coords.accuracy, speed: pos.coords.speed, ts: pos.timestamp } : null;
  let f = HNA.geoFlags(c, Date.now());
  if (photo && typeof window.FaceDetector === 'function') {
    try { const img = new Image(); img.src = photo; await img.decode(); const faces = await new window.FaceDetector({ fastMode: true, maxDetectedFaces: 3 }).detect(img); f = f.concat(HNA.faceFlags(faces.length)); }
    catch (e) { /* no detector on this device: no sign */ }
  }
  return f;
}
function attDevReport(pos, photo) {
  attDevFlags(pos, photo).then(f => f.length ? db.rpc('att_flags_put', { p_company: S.cid, p_flags: f }) : null).catch(() => {});
}
