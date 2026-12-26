'use strict';
/* ===== 0292 Renewal: what makes a subscriber renew (founder review 2026-12-19, section 1).
   R1 reminders in the bell before a yearly end (S.renew from my_renewal, read with the subscription in loadContext);
   R2 the grace period and read-only banner (renewBar, called by drawSubBar; core.js modOn/subRO keep the menus in read-only);
   R3 «حصاد السنة» (#/yearreview): the company's own counts and an hours-saved ESTIMATE with its method;
   R6 a short opinion of Waad every 90 days and «why not renew» after the end (dialogs opened from the bell, home screen only);
   R10 «اقترح ميزة» (#/ideas): suggestions to Waad, one vote per company. The admin side is renewal_admin.js. ===== */
const RN_MODS = { hr: 'الموارد البشرية', finance: 'المالية', sales: 'المبيعات', purch: 'المشتريات', stock: 'المخزون', proj: 'المشاريع' };
// what each count says, and the department it belongs to (a department with nothing counted is «not used yet»)
const RN_ITEMS = [['payroll_runs', 'مسيرات رواتب معتمدة', 'hr'], ['payslips', 'قسائم رواتب صدرت', 'hr'], ['wps_files', 'ملفات بنك وحماية أجور نُزّلت', 'hr'],
  ['leaves', 'إجازات اعتُمدت إلكترونيا', 'hr'], ['requests', 'طلبات بُتّ فيها إلكترونيا', 'hr'], ['attendance', 'أيام حضور سُجّلت', 'hr'],
  ['self_users', 'موظفون دخلوا بأنفسهم', 'hr'], ['docs_tracked', 'مستندات تابعناها حتى انتهائها', 'hr'], ['joined', 'موظفون انضموا', 'hr'],
  ['invoices', 'فواتير مبيعات', 'sales'], ['einvoices', 'فواتير أُبلغت لهيئة الزكاة', 'sales'], ['bills', 'فواتير مشتريات', 'purch'], ['journals', 'قيود محاسبية', 'finance']];
const RN_FACT = { payslips: 'قسيمة راتب', wps_files: 'ملف بنك', requests: 'طلب', attendance: 'يوم حضور', invoices: 'فاتورة مبيعات', einvoices: 'فاتورة إلكترونية', bills: 'فاتورة مشتريات', journals: 'قيد محاسبي' };
const RN_WHY = { price: 'السعر', not_used: 'لم نستخدمه بما يكفي', missing: 'تنقصه ميزة نحتاجها', hard: 'صعب الاستخدام', support: 'الدعم', moved: 'انتقلنا إلى نظام آخر', closed: 'أوقفنا النشاط', other: 'سبب آخر' };
const RN_IDEA = { new: ['جديد', 'info'], planned: ['في الخطة', 'wait'], doing: ['قيد التنفيذ', 'wait'], done: ['نُفّذ', 'ok'], declined: ['ليس الآن', ''] };
const rnPlus = (d, n) => new Date(new Date(d + 'T12:00:00Z').getTime() + n * 864e5).toISOString().slice(0, 10);

// «زائدة» 2026-12-22: «حصاد السنة» sits with the dashboards (core.js navItems) and «اقترح ميزة» is a tab of «دعم وعد» (supTabs);
// neither is a settings link any more. Kept so core.js knows this part of the page has arrived.
function renewNav(it) { return it; }
// the tabs above «دعم وعد» and «اقترح ميزة»
const supTabs = cur => (has('owner', 'admin', 'hr', 'finance') && supportOk()) ? `<nav class="tabs ctabs" style="margin-bottom:12px;flex-wrap:wrap">${[['#/support', 'دعم وعد'], ['#/ideas', 'اقترح ميزة']].map(([h, t]) => `<a href="${h}" class="${h === cur ? 'on' : ''}"${h === cur ? ' aria-current="page"' : ''}>${esc(tr(t))}</a>`).join('')}</nav>` : '';
// 0376: why the sections are shut, as far as the company may know: Waad's note about it stays with Waad
const stoppedText = () => { const s = S.sub || {}, end = s.sub_ends || s.trial_ends;
  return `${esc(tr('حساب المنشأة موقوف من إدارة وعد، فالأقسام مغلقة'))}${end && end < today() ? ` · ${esc(tr('انتهت مدته في'))} <span class="num">${esc(end)}</span>` : ''} · ${esc(tr('بياناتك محفوظة كاملة'))} · ${esc(tr(has('owner', 'admin') ? 'تواصل مع فريق وعد لمعرفة السبب وإعادة التفعيل' : 'تواصل مع مالك المنشأة'))}`; };
// R2: the strip above every screen once the subscription or trial has ended (true = drawn, drawSubBar stops)
function renewBar(box) {
  const r = S.renew; if (!r || !['grace', 'readonly', 'closed', 'locked'].includes(r.phase)) return false;
  if (r.phase === 'locked') {   // 0376: stopped by Waad: said once on top of every screen, with what to do
    box.innerHTML = `<div class="subbar bad" role="status" data-stopped><span>${stoppedText()}</span>${has('owner', 'admin') ? `<a class="btn sm" href="#/settings?tab=sub">${esc(tr('الاشتراك'))}</a>${IN_APP ? '' : `<a class="btn sm pri" href="${SITE_URL}contact.html#contact" target="_blank" rel="noopener">${esc(tr('تواصل معنا'))}</a>`}` : ''}</div>`;
    return true; }
  const own = has('owner', 'admin'), trial = S.sub && S.sub.status === 'trial';
  const msg = r.phase === 'grace'
    ? (own ? `${esc(tr(trial ? 'انتهت تجربتك المجانية' : S.sub && S.sub.bill_mode === 'instalments' ? 'قسط الاشتراك الشهري متأخر' : 'انتهى اشتراكك'))} · ${esc(tr('فترة سماح بكامل الصلاحيات حتى'))} <span class="num">${esc(r.grace_until)}</span> · ${esc(tr(r.after_grace === 'closed' ? 'ثم تتوقف الأقسام وتبقى بياناتك محفوظة' : 'ثم يصبح النظام للقراءة فقط وتبقى بياناتك محفوظة'))}`
      : esc(tr('اشتراك المنشأة في فترة سماح، والعمل مستمر كالمعتاد')))
    : r.phase === 'readonly' ? esc(tr('المنشأة في وضع القراءة فقط: العرض والتصدير والطباعة متاحة، والحفظ متوقف حتى التجديد'))
    : esc(tr('انتهى الاشتراك وتوقفت الأقسام، وبياناتك محفوظة كاملة'));
  box.innerHTML = `<div class="subbar bad" role="status"><span>${msg}</span>
    ${own && !IN_APP && !r.covered_by ? `<button type="button" class="btn sm pri" id="subpay">${esc(tr(trial ? 'اشترك الآن' : 'جدّد الاشتراك'))}</button>` : ''}
    ${own && r.covered_by ? `<span class="small">${esc(tr('يُجدد من المنشأة الرئيسية'))}: <span data-nt>${esc(r.covered_by)}</span></span>` : own ? `<a class="btn sm" href="#/yearreview">${esc(tr('حصاد السنة'))}</a>` : !own && r.phase !== 'grace' ? `<span class="small">${esc(tr('تواصل مع مالك المنشأة'))}</span>` : ''}</div>`;
  const sp = $('#subpay', box); if (sp) sp.onclick = () => cardPayOpen();
  return true;
}
// R1 / R2 / R3 / R10 in the bell, for the owner and admins; R6 opens its question once per visit, on the home screen
async function renewNotifs(add) {
  const r = S.renew; if (!r || !has('owner', 'admin') || DEMO || (S.company && S.company.sandbox_of)) return;   // a training copy is reminded through its company
  // 0314: a yearly contract paid monthly: 7 days before an instalment, on its due date, and late (grace, with the days left)
  const inst = S.sub && S.sub.bill_mode === 'instalments' ? await db.rpc('my_instalments', { p_company: S.cid }).catch(() => null) : null, nx = inst && inst.next;
  if (nx && r.phase === 'grace' && nx.days < 0) add(tr('قسط الاشتراك متأخر') + ' ' + money(nx.amount) + ' · ' + tr('فترة السماح') + ': ' + tr(daysAr(Math.max(0, n0(inst.grace_days) + nx.days))) + ' · ' + tr('ثم يصبح النظام للقراءة فقط'), '#/settings?tab=sub', { hot: 1 });
  else if (r.phase === 'grace') add(tr('انتهى الاشتراك وأنت في فترة السماح حتى') + ' ' + r.grace_until, '#/yearreview', { hot: 1 });
  else if (r.phase === 'readonly') add(tr(nx ? 'المنشأة في وضع القراءة فقط حتى سداد القسط المتأخر' : 'المنشأة في وضع القراءة فقط حتى التجديد'), nx ? '#/settings?tab=sub' : '#/yearreview', { hot: 1 });
  else if (nx && nx.days === 0) add(tr('قسط الاشتراك مستحق اليوم') + ': ' + money(nx.amount), '#/settings?tab=sub', { hot: 1 });
  else if (nx && nx.days > 0 && nx.days <= 7) add(tr('قسط الاشتراك القادم') + ': ' + money(nx.amount) + ' · ' + tr('يستحق في') + ' ' + nx.due_on, '#/settings?tab=sub');
  else if (r.stage != null && r.days >= 0) add(tr('اشتراكك السنوي') + ': ' + tr(daysAr(r.days)) + ' · ' + tr('راجع حصاد سنتك وجدّد'), '#/yearreview', { hot: r.days <= 14 ? 1 : 0 });
  else if (r.value_due) add(tr('حصاد سنتك في وعد جاهز'), '#/yearreview');
  if (r.ideas_done) add(tr('نُفّذ اقتراحك، شكرا لك'), '#/ideas', { ok: true });
  if (!renewNotifs.asked && (r.feedback_due || r.churn_ask) && !IN_APP) {
    renewNotifs.asked = true;
    setTimeout(() => { const h = (location.hash || '#/home').split('?')[0], d = $('#dlg'); if (!['#/home', '#/', ''].includes(h) || (d && d.open)) return; r.churn_ask ? rnChurnAsk() : rnPulseAsk(); }, 3000);
  }
}
// R6: one question (0–10) and what to improve; closing without an answer asks again in two weeks
function rnPulseAsk() {
  let sent = false;
  const d = modal(tr('رأيك في وعد'), `<p>${esc(tr('ما مدى احتمال أن توصي بوعد لمنشأة أخرى؟'))} <span class="muted small">(${esc(tr('0 مستبعد جدا، 10 أكيد'))})</span></p>
    <div class="row" style="gap:4px;flex-wrap:wrap;direction:ltr;justify-content:center">${[...Array(11).keys()].map(n => `<label class="btn sm" style="min-width:34px"><input type="radio" name="score" value="${n}" style="display:none"> <span class="num">${n}</span></label>`).join('')}</div>
    ${field('ما الذي نحسّنه لك؟', `<textarea name="comment" rows="3" maxlength="1000"></textarea>`)}<p class="muted small">${esc(tr('يصل رأيك لفريق وعد فقط، ولا يراه أحد في منشأتك.'))}</p>`,
    { ok: tr('إرسال'), onOk: async f => { if (f.score === undefined || f.score === '') throw new Error(tr('اختر رقما من 0 إلى 10'));
      await db.rpc('waad_feedback_send', { p_company: S.cid, p_kind: 'pulse', p_score: +f.score, p_comment: f.comment || null }); sent = true; S.renew.feedback_due = false; toast(tr('شكرا لك، وصل رأيك')); } });
  $$('input[name=score]', d).forEach(x => x.onchange = () => $$('input[name=score]', d).forEach(y => y.parentElement.classList.toggle('pri', y.checked)));
  d.addEventListener('close', () => { if (!sent) db.rpc('waad_feedback_send', { p_company: S.cid, p_kind: 'skip' }).catch(() => {}); }, { once: true });
}
// R6: after the end, why the company did not renew (the answer reaches only the Waad team)
function rnChurnAsk() {
  let sent = false;
  const d = modal(tr('ساعدنا نفهم'), `<p>${esc(tr('لاحظنا أن الاشتراك لم يُجدَّد. بياناتك محفوظة كاملة. ما السبب؟'))}</p>
    <div class="grid" style="grid-template-columns:repeat(auto-fill,minmax(180px,1fr));gap:6px">${Object.entries(RN_WHY).map(([k, t]) => `<label class="row small" style="gap:6px"><input type="checkbox" name="why" value="${k}"> ${esc(tr(t))}</label>`).join('')}</div>
    ${field('أخبرنا أكثر إن أحببت', `<textarea name="comment" rows="3" maxlength="1000"></textarea>`)}`,
    { ok: tr('إرسال'), onOk: async () => { const why = $$('input[name=why]:checked', d).map(x => x.value);
      if (!why.length) throw new Error(tr('اختر سببا واحدا على الأقل'));
      await db.rpc('waad_feedback_send', { p_company: S.cid, p_kind: 'churn', p_reasons: why, p_comment: $('textarea[name=comment]', d).value || null }); sent = true; S.renew.churn_ask = false; toast(tr('شكرا لك، وصل رأيك')); } });
  d.addEventListener('close', () => { if (!sent) db.rpc('waad_feedback_send', { p_company: S.cid, p_kind: 'skip' }).catch(() => {}); }, { once: true });
}

/* ----- R3: «حصاد السنة» ----- */
VIEWS['#/yearreview'] = async (page, arg, q) => {
  if (!has('owner', 'admin')) { page.innerHTML = `<div class="note">${esc(tr('هذه الصفحة لمالك المنشأة والمدير'))}</div>`; return; }
  const to = (q && q.get('to')) || today(), from = (q && q.get('from')) || rnPlus(to, -365);
  const r = await db.rpc('year_review', { p_company: S.cid, p_from: from, p_to: to });
  const fx = r.factors || {}, rn = S.renew || {}, mods = r.modules || [];
  const shown = RN_ITEMS.filter(([k, , m]) => mods.includes(m) && n0(r[k]) > 0);
  const unused = mods.filter(m => RN_MODS[m] && !RN_ITEMS.some(([k, , mm]) => mm === m && n0(r[k]) > 0) && !(m === 'stock' || m === 'proj'));
  const facts = Object.keys(fx).filter(k => RN_FACT[k]);
  const renewBtn = !IN_APP && !(S.company && S.company.sandbox_of) && (rn.phase && rn.phase !== 'live' || (rn.days != null && rn.days <= 60));
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('حصاد السنة'))}</h1><div class="muted">${esc(tr('ما أنجزته منشأتك في وعد، من بياناتها فقط'))}</div></div>
      <div class="row" style="gap:6px;flex-wrap:wrap"><button type="button" class="btn" id="yrp">${esc(tr('طباعة'))}</button>${renewBtn ? `<button type="button" class="btn pri" id="yrpay">${esc(tr(S.sub && S.sub.status === 'trial' ? 'اشترك الآن' : 'جدّد الاشتراك'))}</button>` : ''}</div></div>
    <form class="row card" id="yrf" style="gap:8px;flex-wrap:wrap;align-items:end">${field('من', `<input type="date" name="from" value="${esc(from)}">`)}${field('إلى', `<input type="date" name="to" value="${esc(to)}">`)}<button class="btn">${esc(tr('عرض'))}</button></form>
    <div id="yrbody"><h2>${esc(r.company || '')} · <span class="num">${esc(from)}</span> — <span class="num">${esc(to)}</span></h2>
    <div class="card" style="border-inline-start:4px solid var(--acc,#0b6)"><div class="muted small">${esc(tr('وقت تقديري وفّره وعد'))} <span class="badge wait">${esc(tr('تقدير'))}</span></div>
      <div class="v numt" style="font-size:30px;font-weight:700">${esc(Number(r.hours || 0).toLocaleString('en-US'))} ${esc(tr('ساعة'))}</div>
      <p class="small muted">${esc(tr('طريقة الحساب: عدد كل عملية × دقائق تقديرية للعملية الواحدة ÷ 60. الدقائق افتراضية من وعد ويغيّرها المالك، وليست قياسا لوقت منشأتك.'))}</p>
      <div class="tw"><table><thead><tr><th>${esc(tr('العملية'))}</th><th class="r">${esc(tr('العدد'))}</th><th class="r">${esc(tr('دقائق للعملية'))}</th><th class="r">${esc(tr('الساعات'))}</th></tr></thead><tbody>
      ${facts.map(k => `<tr><td>${esc(tr(RN_FACT[k]))}</td><td class="r num">${n0(r[k]).toLocaleString('en-US')}</td><td class="r">${has('owner') ? `<input type="number" min="0" max="240" step="0.5" data-fx="${k}" value="${esc(fx[k])}" style="width:80px">` : `<span class="num">${esc(fx[k])}</span>`}</td><td class="r num">${(Math.round(n0(r[k]) * n0(fx[k]) / 6) / 10).toLocaleString('en-US')}</td></tr>`).join('')}</tbody></table></div>
      ${has('owner') ? `<button type="button" class="btn sm" id="yrfx">${esc(tr('احفظ الدقائق'))}</button>` : ''}</div>
    ${shown.length ? `<div class="grid" style="margin-top:12px">${shown.map(([k, t]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num">${n0(r[k]).toLocaleString('en-US')}</div></div>`).join('')}
      <div class="card kpi"><div class="muted small">${esc(tr('الموظفون اليوم'))}</div><div class="v num">${n0(r.employees).toLocaleString('en-US')}</div></div></div>`
      : `<div class="empty">${esc(tr('لا توجد عمليات مسجلة في هذه الفترة بعد'))}</div>`}
    ${unused.length ? `<div class="note warn" style="margin-top:12px"><b>${esc(tr('في باقتك ولم تستعمله بعد'))}:</b> ${unused.map(m => esc(tr(RN_MODS[m]))).join('، ')} · <a href="#/guide">${esc(tr('دليل الاستخدام'))}</a> · <a href="#/support">${esc(tr('اطلب جلسة تعريف'))}</a></div>` : ''}
    <p class="muted small">${esc(tr('الأرقام من سجلات منشأتك فقط. لا نذكر مبالغ مخالفات أو رسوم تجنبتها لأن ذلك يحتاج مصدرا رسميا لكل حالة.'))}</p></div>`;
  $('#yrf', page).onsubmit = ev => { ev.preventDefault(); const f = formData(ev.target); location.hash = '#/yearreview?from=' + (f.from || from) + '&to=' + (f.to || to); };
  $('#yrp', page).onclick = () => printBlock($('#yrbody', page), tr('حصاد السنة'));
  if ($('#yrpay', page)) $('#yrpay', page).onclick = () => cardPayOpen();
  if ($('#yrfx', page)) $('#yrfx', page).onclick = ev => busy(ev.target, async () => { const v = {};
    $$('[data-fx]', page).forEach(x => { if (x.value !== '') v[x.dataset.fx] = +x.value; });
    try { await db.rpc('renewal_factors_set', { p_company: S.cid, p_factors: v }); toast(tr('تم الحفظ')); route(); } catch (e) { toast(e.message); } });
};

/* ----- R10: «اقترح ميزة» ----- */
VIEWS['#/ideas'] = async page => {
  if (!has('owner', 'admin', 'hr', 'finance')) { page.innerHTML = `<div class="note">${esc(tr('هذه الصفحة لمالك المنشأة والمدير'))}</div>`; return; }
  const rows = await db.rpc('waad_ideas_list', { p_company: S.cid });
  page.innerHTML = `${supTabs('#/ideas')}<div class="head"><div><h1>${esc(tr('اقترح ميزة'))}</h1><div class="muted">${esc(tr('اقتراحك يصل لفريق وعد، وصوّت لما تحتاجه منشأتك. نُبلغك عند التنفيذ.'))}</div></div>
      <button type="button" class="btn pri" id="idnew">${esc(tr('اقتراح جديد'))}</button></div>
    <div class="card">${tbl([{ t: 'الاقتراح', h: x => `<b>${esc(uT(x.title))}</b>${x.mine ? ` <span class="badge info">${esc(tr('اقتراح منشأتك'))}</span>` : ''}${x.body ? `<div class="small muted" data-nt>${esc(x.body)}</div>` : ''}${x.reply ? `<div class="small">${esc(tr('رد فريق وعد'))}: <span data-nt>${esc(x.reply)}</span></div>` : ''}` },
      { t: 'الحالة', h: x => `<span class="badge ${(RN_IDEA[x.status] || [])[1] || ''}">${esc(tr((RN_IDEA[x.status] || [x.status])[0]))}</span>` },
      { t: 'الأصوات', r: 1, h: x => `<span class="num">${x.votes}</span>` },
      { t: '', h: x => ['done', 'declined'].includes(x.status) ? '' : `<button type="button" class="btn sm${x.voted ? ' pri' : ''}" data-vote="${esc(x.id)}" data-on="${x.voted ? '0' : '1'}">${esc(tr(x.voted ? 'صوّتّ ✓' : 'أؤيد'))}</button>` }],
      rows, { empty: 'لا توجد اقتراحات بعد، كن أول من يقترح' })}</div>
    <p class="muted small">${esc(tr('يظهر للمنشآت الأخرى ما ينشره فريق وعد فقط، بصياغته ودون تفاصيل منشأتك.'))}</p>`;
  $('#idnew', page).onclick = () => modal(tr('اقتراح جديد'), field('العنوان', inp('title', '', 'required maxlength="120" minlength="5"')) + field('التفاصيل', `<textarea name="body" rows="4" maxlength="2000"></textarea>`),
    { ok: tr('إرسال'), onOk: async f => { if (String(f.title || '').trim().length < 5) throw new Error(tr('اكتب عنوانا أوضح'));
      await db.rpc('waad_idea_add', { p_company: S.cid, p_title: f.title, p_body: f.body || null }); toast(tr('شكرا لك، وصل اقتراحك')); route(); } });
  $$('[data-vote]', page).forEach(b => b.onclick = () => busy(b, async () => { try { await db.rpc('waad_idea_vote', { p_company: S.cid, p_idea: b.dataset.vote, p_on: b.dataset.on === '1' }); route(); } catch (e) { toast(e.message); } }));
};

/* ----- 0314: the instalment schedule of a yearly contract paid monthly (owner and admins, in the settings' subscription area) ----- */
const RN_INST = { paid: ['مدفوع', 'ok'], upcoming: ['قادم', ''], due: ['مستحق', 'info'], grace: ['فترة سماح', 'wait'], late: ['متأخر', 'bad'] };
async function instCard(el) {
  let d; try { d = await db.rpc('my_instalments', { p_company: S.cid }); } catch (e) { el.remove(); return; }
  if (!el.isConnected) return;
  if (!d || d.mode !== 'instalments' || !(d.rows || []).length) { el.remove(); return; }
  const nx = d.next;
  el.innerHTML = `<h2>${esc(tr('أقساط الاشتراك'))}</h2>
    <p class="muted small" style="margin-top:0">${esc(tr('اشتراك سنوي يُدفع بأقساط شهرية حسب الاتفاقية الموقعة'))}: <span class="num">${esc(d.contract_start)}</span> ← <span class="num">${esc(d.contract_end)}</span>.
      ${esc(tr('إذا تأخر قسط تبدأ فترة سماح'))} <span class="num">${d.grace_days}</span> ${esc(tr('يوما بكامل الصلاحيات، ثم يصبح النظام للقراءة فقط حتى السداد، وتبقى أقساط السنة المتبقية مستحقة.'))}</p>
    ${nx ? `<p><b>${esc(tr('القسط القادم'))}</b>: ${money(nx.amount)} · <span class="num">${esc(nx.due_on)}</span> <span class="badge ${(RN_INST[nx.state] || [])[1] || ''}">${esc(tr((RN_INST[nx.state] || [nx.state])[0]))}</span></p>` : `<p class="ok">${esc(tr('دُفعت كل أقساط هذه السنة'))}</p>`}
    ${tbl([{ t: 'القسط', h: x => `<span class="num">${x.n}</span>` }, { t: 'تاريخ الاستحقاق', h: x => `<span class="num">${esc(x.due_on)}</span>` }, { t: 'المبلغ', r: 1, h: x => money(x.amount) },
      { t: 'تاريخ الدفع', h: x => x.paid_on ? `<span class="num">${esc(x.paid_on)}</span>` : '—' },
      { t: 'الحالة', h: x => `<span class="badge ${(RN_INST[x.state] || [])[1] || ''}">${esc(tr((RN_INST[x.state] || [x.state])[0]))}</span>` }], d.rows, { search: false, page: false })}
    <p class="small" style="margin-bottom:0">${esc(tr('المدفوع'))}: <b>${money(d.paid)}</b> · ${esc(tr('المتبقي من السنة'))}: <b>${money(d.remaining)}</b></p>`;
}
