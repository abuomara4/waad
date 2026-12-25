'use strict';
/* ===== HR (0297) and payroll & attendance (0298) gaps: the menu entries and the candidate's private link =====
   The screens themselves load on their first visit (hrx.js, payx.js: build.py LAZY_VIEWS); only what the menu and a signed-out
   candidate need stays in the page. */

// the menu (core.js calls it in the HR group, the HR delegates' group, «خدماتي» and «فريقي»)
function hrxNav(it, who) {
  const push = (...xs) => xs.forEach(x => { if (!it.some(y => y.h === x.h)) it.push(x); });
  const p = k => !!(S.perms && S.perms.has(k));
  // «زائدة» 2026-12-22: «مهامي في التهيئة» only with an open task or a training to rate (NAVC.onb / NAVC.tev, core.js loadNotifs); the self-review is a tab of «تقييم الأداء»
  if (who === 'emp') { if (NAVC.onb || NAVC.tev) push({ h: '#/mytasks', t: 'مهامي في التهيئة', pill: (NAVC.onb || 0) + (NAVC.tev || 0) }); push({ h: '#/myperf', t: 'تقييمي الذاتي' });
    if (S.myEmp && S.myEmp.hire_date && S.myEmp.hire_date > today()) push({ h: '#/preboard', t: 'قبل المباشرة' }); return; }
  if (who === 'mgr') { push({ h: '#/pip', t: 'خطط تحسين الأداء' }, { h: '#/interviews', t: 'مقابلاتي' }); return; }
  if (who === 'del') {
    if (p('hr_emp')) push({ h: '#/safetykpi', t: 'مؤشرات السلامة والتوعية' }, { h: '#/govfees', t: 'الرسوم الحكومية' }, { h: '#/positions', t: 'المناصب والشواغر' }, { h: '#/family', t: 'سجل المرافقين والعائلة' }, { h: '#/licenses', t: 'الرخص المهنية' });
    if (p('hr_recruit')) push({ h: '#/candhub', t: 'ملفات المرشحين' }, { h: '#/offers', t: 'العروض الوظيفية' }, { h: '#/talentpool', t: 'مخزون المرشحين' }, { h: '#/interviews', t: 'مواعيد المقابلات' }, { h: '#/recruitabroad', t: 'الاستقدام من الخارج' });
    if (p('hr_train')) push({ h: '#/idp', t: 'خطط التطوير وأثر التدريب' });
    if (p('hr_ann')) push({ h: '#/pulse', t: 'الاستبيانات المتكررة (النبض)' });
    if (p('hr_pay')) push({ h: '#/hadaf', t: 'برامج دعم التوطين' });
    return;
  }
  if (!isHR()) { if (has('finance')) push({ h: '#/govfees', t: 'الرسوم الحكومية' }, { h: '#/hadaf', t: 'برامج دعم التوطين' }); return; }
  push({ h: '#/positions', t: 'المناصب والشواغر' }, { h: '#/jobhistory', t: 'تغييرات مجدولة' },   // «زائدة»: a tab of «هيكل الوظائف»; one employee's history is in his file
   
    { h: '#/perfsetup', t: 'نموذج التقييم والمعايرة' }, { h: '#/merit', t: 'الزيادات والمكافأة السنوية' }, { h: '#/pip', t: 'خطط تحسين الأداء' },
    { h: '#/idp', t: 'خطط التطوير وأثر التدريب' }, { h: '#/candhub', t: 'ملفات المرشحين' }, { h: '#/offers', t: 'العروض الوظيفية' }, { h: '#/talentpool', t: 'مخزون المرشحين' },
    { h: '#/interviews', t: 'مواعيد المقابلات' }, { h: '#/onboardplus', t: 'مهام التهيئة الموزعة' }, { h: '#/family', t: 'سجل المرافقين والعائلة' },
    { h: '#/recruitabroad', t: 'الاستقدام من الخارج' }, { h: '#/hadaf', t: 'برامج دعم التوطين' },
    { h: '#/licenses', t: 'الرخص المهنية' }, { h: '#/formeremps', t: 'الموظفون السابقون وإعادة التوظيف' }, { h: '#/hranalytics', t: 'تحليلات الموارد البشرية المتقدمة' },
    { h: '#/pulse', t: 'الاستبيانات المتكررة (النبض)' }, { h: '#/workreg', t: 'لائحة تنظيم العمل' }, { h: '#/safetykpi', t: 'مؤشرات السلامة والتوعية' }, { h: '#/insfile', t: 'ملف التأمين والفئات' }, { h: '#/govfees', t: 'الرسوم الحكومية' });
  if (S.companies && S.companies.some(c => c.company_id === S.cid && c.group_name)) push({ h: '#/grouphr', t: 'تقرير شركات المجموعة' });
  if (has('owner', 'admin') && S.companies && S.companies.some(c => c.company_id === S.cid && c.group_name)) push({ h: '#/grouptransfer', t: 'النقل بين شركات المجموعة' });
}

function payxNav(it, who) {
  const push = (...xs) => xs.forEach(x => { if (!it.some(y => y.h === x.h)) it.push(x); });
  const pr = has('owner', 'admin', 'hr', 'finance') || hrCan('hr_pay');
  if (who === 'emp') { push({ h: '#/myleave', t: 'خطتي ورصيدي' }); return; }   // a tab of «طلباتي» (NAV_CYCLES)
  if (pr || payPrep()) push({ h: '#/offcycle', t: 'مسيرات خارج الدورة' }, { h: '#/retro', t: 'الأثر الرجعي للرواتب' }, { h: '#/payvar', t: 'فروقات المسير' });
  if (has('owner', 'admin', 'hr', 'finance')) push({ h: '#/eosliab', t: 'التزام نهاية الخدمة' }, { h: '#/dues', t: 'مستحقات نهاية الخدمة' }, { h: '#/loans', t: 'السلف والقروض' }, { h: '#/estabs', t: 'منشآت مدد' });
  if (pr) push({ h: '#/paybudget', t: 'ميزانية الرواتب' }, { h: '#/paymarket', t: 'الأجور مقارنة بالسوق' }, { h: '#/gosirecon', t: 'مطابقة فاتورة التأمينات' }, { h: '#/housingadv', t: 'بدل السكن المقدم' });
  if (has('owner', 'admin', 'hr', 'finance')) push({ h: '#/costsplit', t: 'توزيع تكلفة الموظفين' }, ...(navNiche('#/abroad') ? [{ h: '#/abroad', t: 'رواتب خارج المملكة' }] : []));
  if (has('owner', 'admin', 'finance') || can('je')) push({ h: '#/ticketprov', t: 'مخصص تذاكر السفر' });
  if (isHR() || hrCan('hr_att')) push({ h: '#/attreview', t: 'بصمات تحتاج مراجعة' });
  if (isHR()) push({ h: '#/autoroster', t: 'الجدولة التلقائية' }, { h: '#/flexshifts', t: 'الدوام المرن' }, { h: '#/attdevices', t: 'ربط أجهزة البصمة' },
    { h: '#/leavepol', t: 'سياسات الإجازات' }, { h: '#/leaveplan', t: 'خطة الإجازات والترحيل' }, { h: '#/absence', t: 'عداد الغياب (م80)' });
  else if (hrCan('hr_att')) push({ h: '#/leaveplan', t: 'خطة الإجازات والترحيل' }, { h: '#/absence', t: 'عداد الغياب (م80)' });
}

/* ---------- the candidate's private link: a job offer, a test, an interview booking, the talent-pool consent (no sign-in) ---------- */
const hrlToken = () => (location.hash.match(/^#\/hl\/([0-9a-f]{64})/) || [])[1] || null;
async function hrlView(token) {
  document.title = tr('وعد');
  $('#app').innerHTML = `<div class="portal"><div class="muted">${esc(tr('جاري التحميل…'))}</div></div>`;
  let o = null; try { o = await db.rpc('hr_link_view', { p_token: token }); } catch (e) { o = null; }
  const box = $('.portal');
  if (!o) { box.innerHTML = `<div class="card"><h2>${esc(tr('الرابط غير صالح'))}</h2></div>`; return; }
  const act = async (b, action, data) => busy(b, async () => { try { await db.rpc('hr_link_act', { p_token: token, p_action: action, p_data: data || {} }); hrlView(token); } catch (e) { toast(e.message); } });
  const head = `<div class="phead"><div>${o.logo ? `<img src="${esc(o.logo)}" alt="" style="max-height:48px">` : ''}<h1>${esc(LANG === 'en' && o.company_en ? o.company_en : o.company)}</h1>
    <div class="small muted" data-nt>${esc(o.candidate || '')}</div></div><button class="btn sm" id="plg">${LANG === 'en' ? 'العربية' : 'English'}</button></div>`;
  let body = '';
  if (o.kind === 'offer') {
    const f = o.offer || {}, done = f.status !== 'sent';
    const row = (t, v) => v == null || v === '' ? '' : `<tr><td>${esc(tr(t))}</td><td class="r">${v}</td></tr>`;
    body = `<div class="card"><h2>${esc(tr('العرض الوظيفي'))}: <span data-nt>${esc(f.job || '')}</span></h2>
      <div class="tw"><table><tbody>${row('القسم', f.dept ? `<span data-nt>${esc(f.dept)}</span>` : '')}${row('الراتب الأساسي', money(f.basic))}${row('بدل السكن', money(f.housing))}${row('بدل النقل', money(f.transport))}
        ${n0(f.other) ? row('بدلات أخرى', money(f.other)) : ''}${row('إجمالي الراتب الشهري', '<b>' + money(f.total) + '</b>')}${row('تاريخ المباشرة', fdate(f.start_on))}
        ${f.probation_days ? row('فترة التجربة', `<span class="num">${f.probation_days}</span> ${esc(tr('يوما'))}`) : ''}${row('نوع العقد', esc(tr(f.contract_type === 'indefinite' ? 'غير محدد المدة' : 'محدد المدة')) + (f.contract_months ? ` <span class="num">(${f.contract_months})</span> ${esc(tr('شهرا'))}` : ''))}
        ${row('ينتهي العرض في', fdate(f.expires_on))}</tbody></table></div>${f.benefits ? `<p class="small" data-nt>${esc(f.benefits)}</p>` : ''}
      ${done ? `<div class="note">${esc(tr(f.status === 'accepted' ? 'قبلتَ العرض، شكرا لك. ستتواصل معك الموارد البشرية.' : f.status === 'declined' ? 'سُجّل اعتذارك عن العرض.' : 'العرض لم يعد متاحا.'))}</div>`
        : o.expired ? `<div class="note">${esc(tr('انتهت صلاحية الرابط'))}</div>`
        : `<div class="fg">${field('اكتب اسمك الكامل للتوقيع', '<input id="hln" maxlength="150" autocomplete="name">', 'wide')}${field('ملاحظة (اختياري)', '<textarea id="hlm" rows="2" maxlength="1000"></textarea>', 'wide')}</div>
          <label class="row small" style="gap:6px"><input type="checkbox" id="hla"> ${esc(tr('قرأت العرض وأوافق عليه'))}</label>
          <div class="row" style="margin-top:10px;gap:8px"><button class="btn pri" id="hlok">${esc(tr('قبول العرض'))}</button><button class="btn" id="hlno">${esc(tr('الاعتذار عن العرض'))}</button></div>`}</div>`;
  } else if (o.kind === 'test') {
    const t = o.test || {};
    body = `<div class="card"><h2 data-nt>${esc(t.title || tr('اختبار'))}</h2>${t.done ? `<div class="note">${esc(tr('أُرسلت إجاباتك، شكرا لك.'))}</div>`
      : o.expired ? `<div class="note">${esc(tr('انتهت صلاحية الرابط'))}</div>` : `<p class="small muted">${esc(tr('أجب عن كل الأسئلة ثم أرسل؛ تُرسل الإجابات مرة واحدة.'))}</p>
      ${(t.questions || []).map((q, i) => `<fieldset class="card" style="margin:8px 0"><legend data-nt><span class="num">${i + 1}.</span> ${esc(q.q)}</legend>
        ${(q.options || []).map((x, k) => `<label class="row small" style="gap:6px"><input type="radio" name="q_${esc(q.id)}" value="${k}"> <span data-nt>${esc(x)}</span></label>`).join('')}</fieldset>`).join('')}
      <button class="btn pri" id="hlts">${esc(tr('إرسال الإجابات'))}</button>`}</div>`;
  } else if (o.kind === 'slot') {
    const b = o.booked;
    body = `<div class="card"><h2>${esc(tr('اختر موعد المقابلة'))}${o.job ? ': <span data-nt>' + esc(o.job) + '</span>' : ''}</h2>
      ${b ? `<div class="note">${esc(tr('موعدك'))}: <span class="num">${esc(new Date(b.starts_at).toLocaleString(LANG === 'en' ? 'en-GB' : 'ar-SA-u-nu-latn', { timeZone: 'Asia/Riyadh', dateStyle: 'full', timeStyle: 'short' }))}</span>
          · ${esc(tr(HRX_MODE[b.mode] || b.mode))}${b.place ? ' · <span data-nt>' + esc(b.place) + '</span>' : ''}${/^https:\/\//i.test(b.link || '') ? ` · <a href="${esc(b.link)}" target="_blank" rel="noopener">${esc(tr('رابط المقابلة'))}</a>` : ''}</div>
          <button class="btn sm" id="hlics">${esc(tr('إضافة إلى التقويم'))}</button>` : ''}
      ${o.expired ? `<div class="note">${esc(tr('انتهت صلاحية الرابط'))}</div>` : (o.slots || []).length ? `<div class="row" style="gap:6px;flex-wrap:wrap;margin-top:10px">${o.slots.map(s => `<button type="button" class="btn" data-slot="${esc(s.id)}"><span class="num">${esc(new Date(s.starts_at).toLocaleString(LANG === 'en' ? 'en-GB' : 'ar-SA-u-nu-latn', { timeZone: 'Asia/Riyadh', weekday: 'short', day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' }))}</span> · ${esc(tr(HRX_MODE[s.mode] || s.mode))}</button>`).join('')}</div>`
        : b ? '' : `<p class="muted">${esc(tr('لا توجد مواعيد متاحة الآن، ستتواصل معك الموارد البشرية.'))}</p>`}</div>`;
  } else {
    body = `<div class="card"><h2>${esc(tr('الاحتفاظ ببياناتك للفرص القادمة'))}</h2>
      <p>${esc(tr('تطلب المنشأة موافقتك على الاحتفاظ بسيرتك الذاتية وبيانات تقديمك لترشيحك لوظائف قادمة، حتى'))} <span class="num">${fdate(o.until)}</span>. ${esc(tr('تستطيع سحب الموافقة في أي وقت بطلب للمنشأة، وتُحذف بياناتك بعد انتهاء المدة.'))}</p>
      ${o.consent ? `<div class="note">${esc(tr('سجّلنا موافقتك، شكرا لك.'))}</div>` : !o.in_pool ? `<div class="note">${esc(tr('سُجّل عدم موافقتك، ولن تُحفظ بياناتك للفرص القادمة.'))}</div>` : o.expired ? `<div class="note">${esc(tr('انتهت صلاحية الرابط'))}</div>`
        : `<div class="row" style="gap:8px"><button class="btn pri" id="hlca">${esc(tr('أوافق'))}</button><button class="btn" id="hlcd">${esc(tr('لا أوافق'))}</button></div>`}</div>`;
  }
  box.innerHTML = head + body + `<p class="small muted" style="text-align:center">${esc(tr('نظام وعد'))}</p>`;
  msgTr(box);
  $('#plg').onclick = () => { setLang(LANG === 'en' ? 'ar' : 'en'); hrlView(token); };
  const on = (id, fn) => { const b = $('#' + id); if (b) b.onclick = () => fn(b); };
  on('hlok', b => { const n = $('#hln').value.trim(); if (n.length < 3 || !$('#hla').checked) return toast(tr('اكتب اسمك الكامل ووافق على العرض')); act(b, 'accept', { name: n, agree: true, note: $('#hlm').value || null }); });
  on('hlno', async b => { if (await confirmBox(tr('الاعتذار عن العرض'), tr('هل تريد الاعتذار عن هذا العرض؟'), tr('اعتذار'))) act(b, 'decline', { note: $('#hlm') ? $('#hlm').value || null : null }); });
  on('hlts', b => { const ans = {}; let miss = 0; ((o.test || {}).questions || []).forEach(q => { const c = $(`input[name="q_${q.id}"]:checked`); if (c) ans[q.id] = c.value; else miss++; });
    if (miss) return toast(tr('أجب عن كل الأسئلة')); act(b, 'submit', { answers: ans }); });
  box.querySelectorAll('[data-slot]').forEach(x => x.onclick = () => act(x, 'book', { slot: x.dataset.slot }));
  on('hlics', () => { const b = o.booked; hrxIcs(b.starts_at, b.minutes, tr('مقابلة') + ' · ' + (o.company || ''), b.place || b.link || ''); });
  on('hlca', b => act(b, 'accept')); on('hlcd', b => act(b, 'decline'));
}
const HRX_MODE = { onsite: 'حضوري', remote: 'عن بعد', phone: 'هاتفي' };
// a calendar file (.ics) for an interview: Riyadh time written as UTC
function hrxIcs(startIso, minutes, title, where) {
  const st = new Date(startIso), en = new Date(st.getTime() + (+minutes || 30) * 60000), f = d => d.toISOString().replace(/[-:]/g, '').replace(/\.\d{3}/, '');
  const clean = s => String(s || '').replace(/[\r\n]+/g, ' ').replace(/([,;\\])/g, '\\$1');
  const ics = ['BEGIN:VCALENDAR', 'VERSION:2.0', 'PRODID:-//Waad//HR//AR', 'BEGIN:VEVENT', 'UID:' + f(st) + '-' + Math.random().toString(36).slice(2) + '@waad', 'DTSTAMP:' + f(new Date()),
    'DTSTART:' + f(st), 'DTEND:' + f(en), 'SUMMARY:' + clean(title), 'LOCATION:' + clean(where), 'BEGIN:VALARM', 'TRIGGER:-PT1H', 'ACTION:DISPLAY', 'DESCRIPTION:' + clean(title), 'END:VALARM', 'END:VEVENT', 'END:VCALENDAR'].join('\r\n');
  const a = document.createElement('a'); a.href = URL.createObjectURL(new Blob([ics], { type: 'text/calendar' })); a.download = 'interview.ics'; a.click();
}
// the private link of a candidate (the page's own address + #/hl/<token>)
const hrxLink = t => location.href.split('#')[0] + '#/hl/' + t;
