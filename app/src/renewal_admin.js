'use strict';
/* ===== 0292 Renewal in the admin site (after platform.js): R4 the health score and the renewals list, R7 the annual review call,
   R9 the onboarding follow-up, R6 the subscribers' opinion of Waad, R10 their suggestions, and the renewal settings («للتحقق»).
   Counts, dates and yes/no only: the Waad team never sees a company's records. ===== */
PTABS.splice(PTABS.findIndex(t => t[0] === 'activity') + 1, 0, ['renewals', 'التجديد وصحة العملاء'], ['voice', 'رأي المشتركين والاقتراحات']);
const RA_MODS = { hr: 'الموارد البشرية', finance: 'المالية', sales: 'المبيعات', purch: 'المشتريات', stock: 'المخزون', proj: 'المشاريع' };
const RA_TOUCH = { review: 'مراجعة سنوية', onboarding: 'متابعة البداية', renewal: 'تجديد', other: 'أخرى' };
const RA_PHASE = { live: ['ساري', 'ok'], grace: ['فترة سماح', 'wait'], readonly: ['قراءة فقط', 'bad'], closed: ['متوقف', 'bad'] };
const RA_WHY = { price: 'السعر', not_used: 'لم نستخدمه بما يكفي', missing: 'تنقصه ميزة نحتاجها', hard: 'صعب الاستخدام', support: 'الدعم', moved: 'انتقلنا إلى نظام آخر', closed: 'أوقفنا النشاط', other: 'سبب آخر' };
const RA_IDEA = { new: 'جديد', planned: 'في الخطة', doing: 'قيد التنفيذ', done: 'نُفّذ', declined: 'ليس الآن' };
const raScore = s => `<span class="badge ${s >= 70 ? 'ok' : s >= 40 ? 'wait' : 'bad'}"><span class="num">${s}</span> ${esc(tr(s >= 70 ? 'جيد' : s >= 40 ? 'يحتاج متابعة' : 'معرض للخسارة'))}</span>`;
const raMods = a => (a || []).map(m => tr(RA_MODS[m] || m)).join('، ') || '—';
// the review call's ready template: what they use, what their plan has that they do not use, the next step
const raTemplate = r => [tr('ما يستعمله') + ': ' + raMods(r.used), tr('في باقته ولم يستعمله') + ': ' + raMods((r.modules || []).filter(m => !(r.used || []).includes(m))),
  tr('آخر مسير') + ': ' + (r.last_payroll || '—') + ' · ' + tr('آخر فاتورة') + ': ' + (r.last_invoice || '—'), tr('الخطوة القادمة') + ': '].join('\n');
function raTouch(r, kind) {
  modal(tr('سجّل مكالمة') + ' — ' + uN(r.name), field('النوع', `<select name="kind">${Object.entries(RA_TOUCH).map(([k, t]) => opt(k, tr(t), kind)).join('')}</select>`)
    + field('ملاحظات المكالمة', `<textarea name="note" rows="6" maxlength="2000">${esc(kind === 'review' ? raTemplate(r) : '')}</textarea>`)
    + field('الخطوة القادمة', inp('next', '', 'maxlength="300"')) + field('موعدها', '<input type="date" name="next_on">'),
    { ok: tr('حفظ'), onOk: async f => { await db.rpc('platform_touch_add', { p_company: r.id, p_kind: f.kind, p_note: f.note || null, p_next: f.next || null, p_next_on: f.next_on || null }); toast(tr('تم الحفظ')); platformView(); } });
}
async function raLog(r) {
  const rows = await db.rpc('platform_touches_of', { p_company: r.id });
  modal(tr('سجل المكالمات') + ' — ' + uN(r.name), tbl([{ t: 'التاريخ', h: x => `<span class="num">${esc(x.done_on)}</span>` }, { t: 'النوع', h: x => esc(tr(RA_TOUCH[x.kind] || x.kind)) },
    { t: 'ملاحظات', h: x => `<div style="white-space:pre-wrap" data-nt>${esc(x.note || '')}</div>${x.next_step ? `<div class="small muted">${esc(tr('الخطوة القادمة'))}: <span data-nt>${esc(x.next_step)}</span> ${x.next_on ? `<span class="num">${esc(x.next_on)}</span>` : ''}</div>` : ''}` },
    { t: 'بواسطة', h: x => esc(x.by) }], rows, { empty: 'لا توجد مكالمات مسجلة' }), { wide: true });
}
function raSettings(st) {
  const fx = st.value_factors || {}, F = { payslips: 'قسيمة راتب', wps_files: 'ملف بنك', requests: 'طلب', attendance: 'يوم حضور', invoices: 'فاتورة مبيعات', einvoices: 'فاتورة إلكترونية', bills: 'فاتورة مشتريات', journals: 'قيد محاسبي' };
  return `<details class="card"><summary><b>${esc(tr('إعدادات التجديد'))}</b> <span class="badge wait">${esc(tr('للتحقق'))}</span></summary>
    <p class="small muted">${esc(tr('كل رقم هنا قرار تجاري لمالك المنصة وليس قاعدة نظامية. القيم الحالية افتراضية حتى يقرها المالك.'))}</p>
    <form id="rasf" class="grid">${field('أيام التذكير قبل نهاية الاشتراك السنوي', inp('renew_days', (st.renew_days || []).join(', '), 'dir="ltr"'))}
      ${field('فترة السماح بعد الانتهاء (أيام)', `<input type="number" name="grace_days" min="0" max="60" value="${esc(st.grace_days)}">`)}
      ${field('بعد فترة السماح', `<select name="after_grace">${opt('readonly', tr('قراءة فقط (العرض والتصدير والطباعة)'), st.after_grace)}${opt('closed', tr('إيقاف الأقسام'), st.after_grace)}</select>`)}
      ${field('حصاد السنة قبل التجديد (أيام)', `<input type="number" name="value_report_days" min="0" max="120" value="${esc(st.value_report_days)}">`)}
      ${field('سؤال الرأي كل (أيام)', `<input type="number" name="feedback_days" min="30" max="365" value="${esc(st.feedback_days)}">`)}
      ${field('متابعة البداية بعد (أيام)', `<input type="number" name="onboarding_days" min="3" max="60" value="${esc(st.onboarding_days)}">`)}
      ${field('المراجعة السنوية قبل التجديد (أيام)', `<input type="number" name="review_days" min="14" max="120" value="${esc(st.review_days)}">`)}
      ${Object.entries(F).map(([k, t]) => field(tr('دقائق تقديرية') + ': ' + tr(t), `<input type="number" step="0.5" min="0" max="240" data-rfx="${k}" value="${esc(fx[k] == null ? '' : fx[k])}">`)).join('')}</form>
    ${pcan('settings') ? `<button type="button" class="btn pri" id="rass">${esc(tr('حفظ'))}</button>` : ''}</details>`;
}
PV.renewals = async page => {
  const [all, st] = await Promise.all([db.rpc('platform_health'), db.rpc('platform_renewal_settings')]);
  const due90 = all.filter(r => (r.days != null && r.days >= 0 && r.days <= 90 && r.status === 'active') || ['grace', 'readonly', 'closed'].includes(r.phase)).sort((a, b) => a.score - b.score);
  const onb = all.filter(r => r.onboarding_due), rows = platAll ? all : all.slice(0, PCAP);
  const acts = r => `<a href="#/company/${esc(r.id)}" class="btn sm">${esc(tr('المنشأة'))}</a>${pcan('subs') ? ` <button type="button" class="btn sm" data-rt="${esc(r.id)}" data-k="${r.review_due ? 'review' : r.onboarding_due ? 'onboarding' : 'renewal'}">${esc(tr('سجّل مكالمة'))}</button>` : ''} <button type="button" class="btn sm" data-rl="${esc(r.id)}">${esc(tr('السجل'))}</button>`;
  const cols = [{ t: 'المنشأة', h: r => `<b>${esc(uN(r.name))}</b><div class="small muted">${esc(r.plan || '')} · <span class="badge ${(RA_PHASE[r.phase] || [])[1] || ''}">${esc(tr((RA_PHASE[r.phase] || [r.phase])[0]))}</span>${r.yearly ? ' · ' + esc(tr('سنوي')) : ''}</div>` },
    { t: 'الصحة', h: r => raScore(r.score) + (r.drop ? ` <span class="badge bad">${esc(tr('هبوط'))} <span class="num">${r.prev_score}→${r.score}</span></span>` : '') },
    { t: 'متبقٍ', r: 1, h: r => r.ends ? `<span class="num ${r.days <= 14 ? 'bad' : ''}">${r.days}</span><div class="small muted num">${esc(r.ends)}</div>` : '—' },
    { t: 'نشطون 7 / 30 يوما', r: 1, h: r => `<span class="num">${r.active7} / ${r.active30}</span> <span class="muted small num">(${r.users})</span>` },
    { t: 'الأقسام المستعملة', h: r => `<span class="num">${(r.used || []).filter(m => (r.modules || []).includes(m)).length}/${(r.modules || []).length}</span> <span class="small muted">${esc(raMods(r.used))}</span>` },
    { t: 'آخر مسير / فاتورة', h: r => `<span class="num small">${esc(r.last_payroll || '—')}</span> / <span class="num small">${esc(r.last_invoice || '—')}</span>` },
    { t: 'تذاكر مفتوحة', r: 1, h: r => `<span class="num">${r.open_tickets}</span>` },
    { t: 'المراجعة', h: r => r.review_due ? `<span class="badge wait">${esc(tr('مستحقة'))}</span>` : r.last_review ? `<span class="num small">${esc(r.last_review)}</span>` : '—' },
    { t: '', h: acts }];
  page.innerHTML = `<h1>${esc(tr('التجديد وصحة العملاء'))}</h1>
    <p class="muted small">${esc(tr('أعداد وتواريخ فقط، بدون أي سجل من بيانات المنشأة.'))}</p>
    <div class="grid" style="margin-bottom:14px">${[['تجديدات خلال 90 يوما', due90.length], ['معرضة للخسارة', all.filter(r => r.score < 40).length], ['مراجعات سنوية مستحقة', all.filter(r => r.review_due).length],
      ['متابعة بداية مستحقة', onb.length], ['هبوط في الاستعمال', all.filter(r => r.drop).length], ['في فترة السماح أو القراءة فقط', all.filter(r => ['grace', 'readonly'].includes(r.phase)).length]]
      .map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num">${v}</div></div>`).join('')}</div>
    ${raSettings(st || {})}
    <h2>${esc(tr('تجديدات خلال 90 يوما'))}</h2><div class="card">${tbl(cols, due90, { empty: 'لا توجد تجديدات قريبة' })}</div>
    <h2>${esc(tr('متابعة البداية'))}</h2><p class="small muted">${esc(tr('منشآت مضى عليها'))} <span class="num">${esc(st.onboarding_days)}</span> ${esc(tr('يوما ولم تكمل الخطوات الأساسية: الموظفون والآيبان وأول مسير معتمد. اتصل بها وسجّل المكالمة.'))}</p>
    <div class="card">${tbl([cols[0], { t: 'الخطوات', h: r => ['employees', 'iban', 'payroll'].map(k => `<span class="badge ${r.setup[k] ? 'ok' : 'bad'}">${esc(tr({ employees: 'الموظفون', iban: 'الآيبان', payroll: 'أول مسير' }[k]))}</span>`).join(' ') },
      { t: 'التسجيل', h: r => `<span class="num">${esc(r.created)}</span>` }, cols[8]], onb, { empty: 'لا توجد متابعات مستحقة' })}</div>
    <h2>${esc(tr('كل المنشآت'))}</h2><div class="card">${tbl(cols, rows, { empty: 'لا توجد منشآت' })}${capNote(all.length, 'rall')}</div>
    <details class="card"><summary>${esc(tr('طريقة حساب الصحة'))} <span class="badge wait">${esc(tr('للتحقق'))}</span></summary><p class="small">${esc(tr('من 100: النشاط 40 (نسبة من دخلوا هذا الأسبوع 25، وآخر دخول 15)، والأقسام المستعملة من أقسام الباقة في 30 يوما 30، والعادة الشهرية 20 (مسير معتمد خلال 45 يوما، وفاتورة إذا كانت المبيعات في الباقة)، والبداية والدعم 10 (اكتمال الخطوات الأساسية 5، ولا تذاكر مفتوحة 5). جيد من 70، ويحتاج متابعة من 40. الهبوط: نقص 20 نقطة عن لقطة الأسبوع الماضي.'))}</p></details>`;
  capBind(page, 'rall');
  $$('[data-rt]', page).forEach(b => b.onclick = () => { const r = all.find(x => x.id === b.dataset.rt); if (r) raTouch(r, b.dataset.k); });
  $$('[data-rl]', page).forEach(b => b.onclick = () => { const r = all.find(x => x.id === b.dataset.rl); if (r) raLog(r).catch(e => toast(e.message)); });
  if ($('#rass', page)) $('#rass', page).onclick = ev => busy(ev.target, async () => {
    const f = formData($('#rasf', page)), fx = {};
    $$('[data-rfx]', page).forEach(x => { if (x.value !== '') fx[x.dataset.rfx] = +x.value; });
    const days = String(f.renew_days || '').split(/[\s,،]+/).filter(Boolean).map(Number);
    if (!days.length || days.some(d => !Number.isInteger(d) || d < 1 || d > 365)) return toast(tr('أيام التذكير أرقام من 1 إلى 365'));
    try { await db.rpc('platform_renewal_settings_set', { p: { renew_days: days, grace_days: +f.grace_days, after_grace: f.after_grace, value_report_days: +f.value_report_days,
      feedback_days: +f.feedback_days, onboarding_days: +f.onboarding_days, review_days: +f.review_days, value_factors: fx } }); toast(tr('تم الحفظ')); platformView(); } catch (e) { toast(e.message); } });
};
PV.voice = async page => {
  const [fb, ideas] = await Promise.all([db.rpc('platform_feedback'), db.rpc('platform_ideas')]);
  const pulse = fb.filter(f => f.kind === 'pulse' && f.score != null), churn = fb.filter(f => f.kind === 'churn');
  const pro = pulse.filter(f => f.score >= 9).length, det = pulse.filter(f => f.score <= 6).length, nps = pulse.length ? Math.round((pro - det) * 100 / pulse.length) : null;
  const why = {}; churn.forEach(f => (f.reasons || []).forEach(k => why[k] = (why[k] || 0) + 1));
  page.innerHTML = `<h1>${esc(tr('رأي المشتركين والاقتراحات'))}</h1>
    <div class="grid" style="margin-bottom:14px">${[['صافي نقاط الترويج', nps == null ? '—' : nps], ['إجابات الرأي', pulse.length], ['أسباب عدم التجديد', churn.length], ['اقتراحات جديدة', ideas.filter(i => i.status === 'new').length]]
      .map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num">${v}</div></div>`).join('')}</div>
    ${churn.length ? `<div class="card"><b>${esc(tr('لماذا لم يجددوا'))}</b> ${Object.entries(why).sort((a, b) => b[1] - a[1]).map(([k, n]) => `<span class="badge">${esc(tr(RA_WHY[k] || k))} <span class="num">${n}</span></span>`).join(' ')}</div>` : ''}
    <h2>${esc(tr('آراء المشتركين'))}</h2><div class="card">${tbl([{ t: 'المنشأة', h: f => `<a href="#/company/${esc(f.company_id)}">${esc(f.company)}</a><div class="small muted">${esc(tr({ owner: 'المالك', admin: 'المدير' }[f.role] || f.role || ''))}</div>` },
      { t: 'النوع', h: f => esc(tr(f.kind === 'churn' ? 'سبب عدم التجديد' : 'رأي دوري')) },
      { t: 'الدرجة', r: 1, h: f => f.score == null ? '—' : `<span class="badge ${f.score >= 9 ? 'ok' : f.score >= 7 ? 'wait' : 'bad'} num">${f.score}</span>` },
      { t: 'التفاصيل', h: f => `${(f.reasons || []).map(k => `<span class="badge">${esc(tr(RA_WHY[k] || k))}</span>`).join(' ')}${f.comment ? `<div data-nt>${esc(f.comment)}</div>` : ''}` },
      { t: 'التاريخ', h: f => `<span class="num small">${esc(saT(f.at).slice(0, 10))}</span>` }], fb, { empty: 'لا توجد آراء بعد' })}</div>
    <h2>${esc(tr('اقتراحات المشتركين'))}</h2><p class="small muted">${esc(tr('لا يظهر اقتراح للمنشآت الأخرى إلا إذا نشرته، وبالعنوان العام الذي تكتبه دون تفاصيل المنشأة.'))}</p>
    <div class="card">${tbl([{ t: 'الاقتراح', h: i => `<b data-nt>${esc(i.title)}</b><div class="small muted">${esc(i.company)} · <span class="num">${esc(saT(i.created_at).slice(0, 10))}</span></div>${i.body ? `<div class="small" data-nt>${esc(i.body)}</div>` : ''}` },
      { t: 'الأصوات', r: 1, h: i => `<span class="num">${i.votes}</span>` },
      { t: 'الحالة', h: i => `<span class="badge">${esc(tr(RA_IDEA[i.status] || i.status))}</span>${i.shown ? ` <span class="badge ok">${esc(tr('منشور'))}</span>` : ''}` },
      { t: '', h: i => pcan('support') ? `<button type="button" class="btn sm" data-ie="${esc(i.id)}">${esc(tr('تعديل'))}</button>` : '' }], ideas, { empty: 'لا توجد اقتراحات بعد' })}</div>`;
  $$('[data-ie]', page).forEach(b => b.onclick = () => { const i = ideas.find(x => x.id === b.dataset.ie); if (!i) return;
    modal(tr('اقتراح') + ' — ' + i.company, `<p data-nt><b>${esc(uT(i.title))}</b></p>${field('الحالة', `<select name="status">${Object.entries(RA_IDEA).map(([k, t]) => opt(k, tr(t), i.status)).join('')}</select>`)}
      <label class="row small" style="gap:6px"><input type="checkbox" name="shown"${i.shown ? ' checked' : ''}> ${esc(tr('انشره لكل المشتركين ليصوتوا عليه'))}</label>
      ${field('العنوان العام (دون تفاصيل المنشأة)', inp('public_title', i.public_title || '', 'maxlength="120"'))}${field('رد فريق وعد', `<textarea name="reply" rows="3" maxlength="1000">${esc(i.reply || '')}</textarea>`)}
      <p class="small muted">${esc(tr('عند اختيار «نُفّذ» يصل صاحب الاقتراح بريد وتنبيه.'))}</p>`,
      { ok: tr('حفظ'), onOk: async f => { if (f.shown && !String(f.public_title || '').trim()) throw new Error(tr('اكتب العنوان العام قبل النشر'));
        await db.rpc('platform_idea_set', { p_id: i.id, p_status: f.status, p_shown: !!f.shown, p_public_title: f.public_title || null, p_reply: f.reply || null }); toast(tr('تم الحفظ')); platformView(); } }); });
};

/* ---------- 0314: instalments of the yearly contract. A company paying monthly has a 12-line schedule; the company page shows it
   and the home page lists the late instalments of every company (name, due date, amount, days late: no company record). ---------- */
const RA_INST = { paid: ['مدفوع', 'ok'], upcoming: ['قادم', ''], due: ['مستحق', 'info'], grace: ['فترة سماح', 'wait'], late: ['متأخر', 'bad'] };
const raInstBadge = x => `<span class="badge ${(RA_INST[x.state] || [])[1] || ''}">${esc(tr((RA_INST[x.state] || [x.state])[0]))}</span>`
  + (x.days_late ? ` <span class="small muted"><span class="num">${x.days_late}</span> ${esc(tr('يوم تأخير'))}</span>` : '');
async function instAdminCard(box, id) {
  if (!box) return;
  if (!pcan('billing')) { box.remove(); return; }
  let d; try { d = await db.rpc('platform_instalments', { p_company: id }); } catch (e) { box.remove(); return; }
  if (!d || d.mode !== 'instalments' || !(d.rows || []).length) { box.remove(); return; }
  box.hidden = false;
  box.innerHTML = `<h2>${esc(tr('الأقساط'))}</h2>
    <p class="muted small" style="margin-top:0">${esc(tr('عقد سنوي يُدفع بأقساط شهرية'))}: <span class="num">${esc(d.contract_start)}</span> ← <span class="num">${esc(d.contract_end)}</span> · ${esc(tr('القسط'))} ${money0(d.monthly)}
      · ${esc(tr('بعد تاريخ الاستحقاق فترة سماح'))} <span class="num">${d.grace_days}</span> ${esc(tr('يوما ثم قراءة فقط'))}</p>
    ${tbl([{ t: 'القسط', h: x => `<span class="num">${x.n}</span>` }, { t: 'تاريخ الاستحقاق', h: x => `<span class="num">${esc(x.due_on)}</span>` }, { t: 'المبلغ', r: 1, h: x => money0(x.amount) },
      { t: 'تاريخ الدفع', h: x => x.paid_on ? `<span class="num">${esc(x.paid_on)}</span>` : '—' }, { t: 'الحالة', h: raInstBadge }], d.rows, { search: false, page: false })}
    <p class="small" style="margin-bottom:0">${esc(tr('المدفوع'))}: <b>${money0(d.paid)}</b> · ${esc(tr('المتبقي من السنة'))}: <b>${money0(d.remaining)}</b>${d.next ? ` · ${esc(tr('القسط القادم'))}: <span class="num">${esc(d.next.due_on)}</span>` : ''}</p>`;
}
// the home page: late instalments across companies, for the team members with the billing permission
{ const base = PV.home;
  PV.home = async page => {
    await base(page);
    if (!pcan('billing')) return;
    const rows = await db.rpc('platform_instalments_late').catch(() => null), g = $('.g2p', page);
    if (!rows || !g) return;
    const el = document.createElement('div'); el.className = 'card'; el.id = 'plate';
    el.innerHTML = `<h2>${esc(tr('أقساط متأخرة'))} <span class="badge${rows.length ? ' bad' : ''} num">${rows.length}</span></h2>
      ${rows.length ? `<p class="muted small" style="margin-top:0">${esc(tr('اشتراكات سنوية بأقساط شهرية لم يُدفع قسطها. بعد فترة السماح تصبح المنشأة للقراءة فقط حتى السداد.'))}</p>`
        + tbl([{ t: 'المنشأة', h: x => `<a href="#/company/${esc(x.company_id)}">${esc(uN(x.name))}</a>` }, { t: 'تاريخ الاستحقاق', h: x => `<span class="num">${esc(x.due_on)}</span>` },
          { t: 'المبلغ', r: 1, h: x => money0(x.amount) }, { t: 'الحالة', h: raInstBadge }], rows, { search: false })
        : `<p class="muted small" style="margin:0">${esc(tr('لا يوجد شيء'))}</p>`}`;
    g.appendChild(el);
    // 0351: companies that grew above the headcount their price was set for
    const ov = await db.rpc('platform_headcount_over').catch(() => []); if (!ov.length || !g.isConnected) return;
    const o = document.createElement('div'); o.className = 'card'; o.id = 'pover';
    o.innerHTML = `<h2>${esc(tr('موظفون أكثر من المدفوع'))} <span class="badge wait num">${ov.length}</span></h2><p class="muted small" style="margin-top:0">${esc(tr('زاد عدد موظفيها بعد آخر تسعير. افتح المنشأة ثم «تغيير الباقة» لتحديث السعر.'))}</p>`
      + tbl([{ t: 'المنشأة', h: x => `<a href="#/company/${esc(x.company_id)}">${esc(uN(x.name))}</a>` }, { t: 'المسعّر', r: 1, h: x => `<span class="num">${x.billed}</span>` }, { t: 'الآن', r: 1, h: x => `<b class="num">${x.now}</b>` },
        { t: 'الفرق شهريا', r: 1, h: x => money0(x.month) }], ov, { search: false });
    g.appendChild(o);
  };
}
