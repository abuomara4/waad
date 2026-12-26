void 'v';   // not strict, as inside the page
'use strict';
/* ===== 0363 (loaded when opened): «حذف حسابي» #/deleteaccount. A member's request goes to the owner / admin of the company (an admin's or a
   co-owner's to another owner), the only owner's to Waad's support. Approved, it waits 7 days, then the daily job empties the account.
   The owner and admins see the requests of their company below. Rules and sources: 0363_account_deletion.sql ===== */
const AD_LAW = 'https://dgp.sdaia.gov.sa/wps/portal/pdp/knowledgecenter/details/PDPL';
const AD_ST = { open: ['قيد المعالجة', 'wait'], approved: ['ينتظر التنفيذ', 'wait'], done: ['نُفّذ', 'ok'], rejected: ['رُفض', 'bad'] };
// what still names the person as an approver, a deputy or a responsible person, and what waits for him: handed over first. key of account_uses → words, the
// page where it is changed (shell_test.js compares the keys with the database function and the pages with the routes)
const AD_USES = {
  hr: ['مدير الموارد البشرية في مسارات الاعتماد', '#/workflows'], steps: ['خطوات في مسارات الاعتماد', '#/workflows'], forms: ['نماذج طلبات يعتمدها أو ينفذها', '#/reqforms'], rules: ['قواعد اعتماد الشراء', '#/purchmatrix/rules'],
  owners: ['ميزانيات مراكز تكلفة', '#/purchmatrix/owners'], docs: ['قواعد اعتماد المستندات المالية', '#/docappr?t=rules'], delegations: ['تفويضات سارية', '#/approvals'], deputy: ['نائب في إعداد الصلاحيات', '#/permissions'],
  depts: ['صلاحيات أقسام مفوضة إليه', '#/delegate'], team: ['موظفون هو مديرهم المباشر', '#/employees'], heads: ['أقسام يرأسها', '#/org'], branches: ['فروع يديرها', '#/branches'], projects: ['مشاريع يديرها', '#/projects'],
  signers: ['مفوض بتوقيع الخطابات', '#/corr'], chat: ['مخول بالاطلاع على المحادثات', '#/chatreview'], office: ['مكتب مدير ومساعدوه', '#/agenda'], sales: ['موافقات المبيعات ورمز المشرف', '#/salesset'], it: ['تصعيد التقنية ومجموعاتها', '#/it?t=team'],
  systems: ['أنظمة هو مالكها', '#/it?t=systems'], cs: ['تصعيد خدمة العملاء وفرقها', '#/cssetup'], face: ['مراجعة صور الحضور', '#/facecfg'], ai: ['أنظمة ذكاء اصطناعي هو المسؤول عنها', '#/grc?t=ai'], grc: ['رئاسة التدقيق أو العضو المستقل', '#/grc?t=team'],
  w_requests: ['طلبات موظفين', '#/approvals'], w_orders: ['أوامر شراء', '#/purchappr'], w_docs: ['مستندات مالية', '#/docappr'], w_it: ['طلبات وتغييرات تقنية', '#/it?t=tickets'], w_policies: ['مسودات سياسات', '#/policies'], w_reviews: ['تقييمات أداء', '#/reviews'], w_rfqs: ['لجان تقييم عروض', '#/committee'] };
const adUses = r => { const u = r.uses || {}, part = (t, l) => l.length ? `<div><b>${esc(tr(t))}</b><ul style="margin:4px 0;padding-inline-start:18px">${l.map(k => `<li><a href="${AD_USES[k][1]}">${esc(tr(AD_USES[k][0]))}</a> <span class="num">${+u[k]}</span></li>`).join('')}</ul></div>` : '', ks = Object.keys(AD_USES).filter(k => +u[k]);
  return ks.length ? `<div class="note warn small" data-uses style="margin-top:6px;white-space:normal">${part('مسند إليه الآن، فعيّن بديلا قبل التنفيذ', ks.filter(k => !k.startsWith('w_')))}${part('ينتظر اعتماده الآن، فاطلب منه إنهاءه قبل التنفيذ', ks.filter(k => k.startsWith('w_')))}</div>` : ''; };
VIEWS['#/deleteaccount'] = async page => {
  const boss = has('owner', 'admin'), [me, list] = await Promise.all([db.rpc('account_delete_mine', { p_company: S.cid }), boss ? db.rpc('account_delete_list', { p_company: S.cid }) : []]);
  const own = !!(me && me.owner), rq = me && me.req, tk = me && me.ticket, open = own ? tk && tk.status === 'open' : rq && ['open', 'approved'].includes(rq.status), top = me && me.co_owner ? 'مالك آخر' : S.role === 'admin' ? 'المالك' : 'مالك منشأتك أو مدير النظام', li = (...a) => a.map(x => `<li>${esc(tr(x))}</li>`).join('');
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('حذف حسابي'))}</h1><div class="muted">${esc(own ? tr('أنت المالك الوحيد: حسابك وبيانات منشأتك تُحذف معا، وينفذ الطلب فريق وعد.') : tr('الطلب يخص حسابك وحدك.') + ' ' + tr('يوافق عليه') + ' ' + tr(top) + '.')}</div></div></div>
    <div class="card" id="adme">${open ? `<div class="note" role="status"><b>${esc(tr(!own && rq.status === 'approved' ? 'وافقت منشأتك على طلبك' : 'وصل طلبك وهو قيد المعالجة'))}</b><br>${esc(tr('تاريخ الطلب'))}: ${fdate((own ? tk : rq).at)}${own ? '' : rq.status === 'approved' ? ` · ${esc(tr('يُحذف في'))}: ${fdate(rq.run)}` : ` · ${esc(tr('ترد منشأتك قبل'))}: ${fdate(rq.due)}`}</div>
        ${own ? `<p class="small"><a href="#/support">${esc(tr('تابع الرد في دعم وعد'))}</a></p>` : `<p style="margin-bottom:0"><button type="button" class="btn" id="adx">${esc(tr('التراجع عن الطلب'))}</button></p>`}`
    : `${!own && rq && rq.status === 'rejected' ? `<div class="note warn"><b>${esc(tr('لم يُنفّذ طلبك السابق'))}</b><br>${esc(uT(rq.response) || '')}</div>` : own && tk && tk.reply ? `<div class="note"><b>${esc(tr('رد وعد على طلبك السابق'))}</b><br>${esc(uT(tk.reply))}</div>` : ''}
      <h2 style="margin-top:0">${esc(tr('ما الذي يُحذف'))}</h2><ul class="small" style="line-height:1.9">${own
        ? li('حساب دخولك وكلمة مرورك.', 'بيانات منشأتك كلها وحسابات موظفيها في وعد، بعد أن نتحقق من هويتك. نزّل نسختك أولا من «إعدادات المنشأة».')
        : li('بريدك وجوالك واسمك وكلمة مرورك في حساب الدخول، وجلساتك وأجهزتك المسجّلة. ولا تستطيع الدخول بعدها إلى طلباتك وقسائمك، فنزّل ما تحتاجه أولا.', 'إذا كنت تدخل بالحساب نفسه إلى منشأة أخرى، يُلغى دخولك إلى هذه المنشأة وحدها.')}</ul>
      <h2>${esc(tr('ما الذي يبقى'))}</h2><ul class="small" style="line-height:1.9">${own
        ? li('فواتير اشتراكك ودفعاته، لأن الأنظمة تلزمنا بحفظها.', 'النسخ الاحتياطية المشفّرة، وتُمسح تلقائيا خلال 30 يوما من الحذف.')
        : li('سجلات عملك عند منشأتك، مثل العقد والأجور والحضور، ما دام النظام يلزمها بحفظها. حذف الحساب لا ينهي خدمتك ولا يسقط حقوقك.', 'اسمك في سجلات المنشأة أمام ما اعتمدته أو عدّلته، لأنها دليل على من فعل ماذا. وإذا لم يكن لك ملف موظف يبقى بريدك بدل الاسم.', 'إذا انتهت مدة الحفظ النظامية فمن حقك أن تطلب من منشأتك إتلاف بقية بياناتك.')}</ul>
      <p class="small muted">${esc(tr('المرجع'))}: <a href="${AD_LAW}" target="_blank" rel="noopener">${esc(tr('نظام حماية البيانات الشخصية'))}</a>، ${esc(tr('المادة الرابعة (حق طلب الإتلاف) والمادة الثامنة عشرة (ما يوجب النظام حفظه مدة محددة)'))}.</p>
      <p class="small"><b>${esc(tr('المدة'))}:</b> ${own ? esc(tr('يُنفّذ الطلب خلال 30 يوما.')) : esc(tr('ترد منشأتك خلال 23 يوما. وبعد موافقتها تبقى 7 أيام تستطيع فيها التراجع، ثم يُحذف الحساب.'))}</p>
      <form id="adf">${field('ملاحظة (اختياري)', `<textarea name="note" rows="2" maxlength="1000"></textarea>`)}
        <label class="row small" style="gap:8px;align-items:flex-start;margin:10px 0"><input type="checkbox" name="ok" required style="width:auto;margin-top:4px"> <span>${esc(tr(own ? 'أفهم أن بيانات المنشأة تُحذف نهائيا ولا تُسترجع' : 'أفهم أني لن أستطيع الدخول بعد التنفيذ'))}</span></label>
        <div id="ade"></div><button class="btn danger">${esc(tr('طلب حذف حسابي'))}</button></form>`}</div>
    ${boss ? `<div class="card" id="adl"><h2>${esc(tr('طلبات حذف الحسابات في منشأتك'))}</h2><p class="muted small">${esc(tr('بعد موافقتك تبقى 7 أيام، ثم يُلغى دخول الشخص إلى منشأتك ويُفرَّغ حسابه إذا لم تستخدمه جهة أخرى. ملفه الوظيفي وسجلاته واسمه في سجل التعديلات تبقى عندك.'))}</p>
      ${tbl([{ t: 'المستخدم', h: r => `<b data-nt>${esc(r.who)}</b><div class="muted small">${esc(tr(ROLES[r.role] || r.role))}</div>${r.note ? `<div class="small" data-nt>${esc(r.note)}</div>` : ''}${adUses(r)}` }, { t: 'الطلب', h: r => fdate(r.created_at) },
        { t: 'الموعد', h: r => r.status === 'open' ? `<span class="${r.due_on < today() ? 'bad' : ''}">${esc(tr('الرد قبل'))} ${fdate(r.due_on)}</span>` : r.status === 'approved' ? `${esc(tr('يُحذف في'))} ${fdate(r.run_on)}` : '' },
        { t: 'الحالة', h: r => `<span class="badge ${AD_ST[r.status][1]}">${esc(tr(AD_ST[r.status][0]))}</span>${r.response ? `<div class="small muted" data-nt>${esc(r.response)}</div>` : ''}` },
        { t: '', h: r => !r.may ? '' : r.status === 'open' ? `<span class="row" style="gap:6px"><button type="button" class="btn sm danger" data-adok="${r.id}">${esc(tr('موافقة'))}</button><button type="button" class="btn sm" data-adno="${r.id}">${esc(tr('رفض'))}</button></span>` : `<button type="button" class="btn sm" data-adst="${r.id}">${esc(tr('إيقاف الحذف'))}</button>` }], list, { empty: 'لا توجد طلبات', search: false })}</div>` : ''}`;
  if ($('#adf', page)) $('#adf', page).onsubmit = ev => { ev.preventDefault(); const f = formData(ev.target); busy($('#adf button', page), async () => {
    try { await db.rpc('account_delete_request', { p_company: S.cid, p_note: blank((f.note || '').trim()) }); toast(tr('أُرسل طلبك')); route(); } catch (e) { showErr($('#ade', page), e); } }); };
  if ($('#adx', page)) $('#adx', page).onclick = async () => { try { await db.rpc('account_delete_cancel', { p_company: S.cid }); toast(tr('أُلغي الطلب')); route(); } catch (e) { toast(e.message); } };
  const at = id => list.find(r => r.id === id) || {};
  page.addEventListener('click', async e => { const b = e.target.closest('[data-adok],[data-adno],[data-adst]'); if (!b) return; const id = b.dataset.adok || b.dataset.adno || b.dataset.adst, r = at(id), who = `<p><b data-nt>${esc(r.who || '')}</b></p>`;
    if (b.dataset.adst) { try { await db.rpc('account_delete_stop', { p_id: id }); toast(tr('أُوقف الحذف وعاد الطلب مفتوحا')); route(); } catch (er) { toast(er.message); } }
    else if (b.dataset.adok) modal(tr('الموافقة على حذف الحساب'), `${who}<p class="note warn">${esc(tr('يتوقف دخوله بعد 7 أيام، ولا يُسترجع الحساب بعدها. تستطيع أنت أو هو إيقاف الحذف قبل ذلك.'))}</p>${adUses(r)}${field('ملاحظة (اختياري)', inp('r', '', 'maxlength="1000"'))}`, { ok: 'موافقة', onOk: async f => {
      await db.rpc('account_delete_decide', { p_id: id, p_ok: true, p_response: blank((f.r || '').trim()) }); toast(tr('تمت الموافقة')); route(); } });
    else modal(tr('رفض طلب الحذف'), `${who}${field('السبب (يقرؤه صاحب الطلب)', inp('r', '', 'required minlength="3" maxlength="1000"'))}`, { ok: 'رفض', onOk: async f => { await db.rpc('account_delete_decide', { p_id: id, p_ok: false, p_response: f.r }); toast(tr('أُرسل الرد')); route(); } });
  });
};
