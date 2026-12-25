void 'v';   // not strict, as inside the page
'use strict';
/* ===== 0363 (loaded when opened): «حذف حسابي» #/deleteaccount. A member's request goes to the owner / admin of the company, the
   owner's to Waad's support; the owner and admins see the requests of their company below. Rules and sources: 0363_account_deletion.sql ===== */
const AD_LAW = 'https://dgp.sdaia.gov.sa/wps/portal/pdp/knowledgecenter/details/PDPL';
const AD_ST = { open: ['قيد المعالجة', 'wait'], done: ['نُفّذ', 'ok'], rejected: ['رُفض', 'bad'] };
VIEWS['#/deleteaccount'] = async page => {
  const boss = has('owner', 'admin'), [me, list] = await Promise.all([db.rpc('account_delete_mine', { p_company: S.cid }), boss ? db.rpc('account_delete_list', { p_company: S.cid }) : []]);
  const own = !!(me && me.owner), rq = me && me.req, tk = me && me.ticket, open = own ? tk && tk.status === 'open' : rq && rq.status === 'open', li = (...a) => a.map(x => `<li>${esc(tr(x))}</li>`).join('');
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('حذف حسابي'))}</h1><div class="muted">${esc(tr(own ? 'حسابك وبيانات منشأتك تُحذف معا، وينفذ الطلب فريق وعد.' : 'تطلب حذف حسابك من هنا، وينفذه مالك منشأتك أو مدير النظام فيها.'))}</div></div></div>
    <div class="card" id="adme">${open ? `<div class="note" role="status"><b>${esc(tr('وصل طلبك وهو قيد المعالجة'))}</b><br>${esc(tr('تاريخ الطلب'))}: ${fdate((own ? tk : rq).at)}${own ? '' : ` · ${esc(tr('يُنفّذ قبل'))}: ${fdate(rq.due)}`}</div>
        ${own ? `<p class="small"><a href="#/support">${esc(tr('تابع الرد في دعم وعد'))}</a></p>` : `<p style="margin-bottom:0"><button type="button" class="btn" id="adx">${esc(tr('التراجع عن الطلب'))}</button></p>`}`
    : `${!own && rq && rq.status === 'rejected' ? `<div class="note warn"><b>${esc(tr('لم يُنفّذ طلبك السابق'))}</b><br>${esc(rq.response || '')}</div>` : own && tk && tk.reply ? `<div class="note"><b>${esc(tr('رد وعد على طلبك السابق'))}</b><br>${esc(tk.reply)}</div>` : ''}
      <h2 style="margin-top:0">${esc(tr('ما الذي يُحذف'))}</h2><ul class="small" style="line-height:1.9">${own
        ? li('حساب دخولك وكلمة مرورك.', 'بيانات منشأتك كلها وحسابات موظفيها في وعد، بعد أن نتحقق من هويتك. نزّل نسختك أولا من «إعدادات المنشأة».')
        : li('حساب دخولك وكلمة مرورك وجلساتك المفتوحة. ولا تستطيع الدخول بعدها إلى طلباتك وقسائمك، فنزّل ما تحتاجه أولا.', 'إذا كنت تدخل بالحساب نفسه إلى منشأة أخرى، يُلغى دخولك إلى هذه المنشأة وحدها.')}</ul>
      <h2>${esc(tr('ما الذي يبقى'))}</h2><ul class="small" style="line-height:1.9">${own
        ? li('فواتير اشتراكك ودفعاته، لأن الأنظمة تلزمنا بحفظها.', 'النسخ الاحتياطية المشفّرة، وتُمسح تلقائيا خلال 30 يوما من الحذف.')
        : li('سجلات عملك عند منشأتك، مثل العقد والأجور والحضور، ما دام النظام يلزمها بحفظها. حذف الحساب لا ينهي خدمتك ولا يسقط حقوقك.', 'إذا انتهت مدة الحفظ النظامية فمن حقك أن تطلب من منشأتك إتلاف بقية بياناتك.')}</ul>
      <p class="small muted">${esc(tr('المرجع'))}: <a href="${AD_LAW}" target="_blank" rel="noopener">${esc(tr('نظام حماية البيانات الشخصية'))}</a>، ${esc(tr('المادة الرابعة (حق طلب الإتلاف) والمادة الثامنة عشرة (ما يوجب النظام حفظه مدة محددة)'))}.</p>
      <p class="small"><b>${esc(tr('المدة'))}:</b> ${esc(tr('يُنفّذ الطلب خلال 30 يوما.'))}</p>
      <form id="adf">${field('ملاحظة (اختياري)', `<textarea name="note" rows="2" maxlength="1000"></textarea>`)}
        <label class="row small" style="gap:8px;align-items:flex-start;margin:10px 0"><input type="checkbox" name="ok" required style="width:auto;margin-top:4px"> <span>${esc(tr(own ? 'أفهم أن بيانات المنشأة تُحذف نهائيا ولا تُسترجع' : 'أفهم أني لن أستطيع الدخول بعد التنفيذ'))}</span></label>
        <div id="ade"></div><button class="btn danger">${esc(tr('طلب حذف حسابي'))}</button></form>`}</div>
    ${boss ? `<div class="card" id="adl"><h2>${esc(tr('طلبات حذف الحسابات في منشأتك'))}</h2><p class="muted small">${esc(tr('التنفيذ يلغي دخول الشخص ويحذف حسابه. ملفه الوظيفي وسجلاته تبقى عندك، ولإخفاء هويته بعد انتهاء خدمته ومدة الحفظ استخدم «حماية البيانات».'))}</p>
      ${tbl([{ t: 'المستخدم', h: r => `<b data-nt>${esc(r.who)}</b><div class="muted small">${esc(tr(ROLES[r.role] || r.role))}</div>${r.note ? `<div class="small" data-nt>${esc(r.note)}</div>` : ''}` }, { t: 'الطلب', h: r => fdate(r.created_at) }, { t: 'ينفذ قبل', h: r => r.status === 'open' ? `<span class="${r.due_on < today() ? 'bad' : ''}">${fdate(r.due_on)}</span>` : '' },
        { t: 'الحالة', h: r => `<span class="badge ${AD_ST[r.status][1]}">${esc(tr(AD_ST[r.status][0]))}</span>${r.response ? `<div class="small muted" data-nt>${esc(r.response)}</div>` : ''}` },
        { t: '', h: r => r.status === 'open' && !r.mine ? `<span class="row" style="gap:6px"><button type="button" class="btn sm danger" data-adok="${r.id}">${esc(tr('تنفيذ الحذف'))}</button><button type="button" class="btn sm" data-adno="${r.id}">${esc(tr('رفض'))}</button></span>` : '' }], list, { empty: 'لا توجد طلبات', search: false })}</div>` : ''}`;
  if ($('#adf', page)) $('#adf', page).onsubmit = ev => { ev.preventDefault(); const f = formData(ev.target); busy($('#adf button', page), async () => {
    try { await db.rpc('account_delete_request', { p_company: S.cid, p_note: blank((f.note || '').trim()) }); toast(tr('أُرسل طلبك')); route(); } catch (e) { showErr($('#ade', page), e); } }); };
  if ($('#adx', page)) $('#adx', page).onclick = async () => { try { await db.rpc('account_delete_cancel', { p_company: S.cid }); toast(tr('أُلغي الطلب')); route(); } catch (e) { toast(e.message); } };
  const nm = id => (list.find(r => r.id === id) || {}).who || '';
  page.addEventListener('click', e => { const ok = e.target.closest('[data-adok]'), no = e.target.closest('[data-adno]'); if (!ok && !no) return; const id = (ok || no).dataset.adok || (ok || no).dataset.adno;
    if (ok) modal(tr('تنفيذ الحذف'), `<p><b data-nt>${esc(nm(id))}</b></p><p class="note warn">${esc(tr('يتوقف دخوله فورا ويُحذف حسابه ولا يُسترجع. ملفه الوظيفي يبقى عندك.'))}</p>${field('ملاحظة (اختياري)', inp('r', '', 'maxlength="1000"'))}`, { ok: 'تنفيذ الحذف', onOk: async f => {
      const r = await db.rpc('account_delete_decide', { p_id: id, p_ok: true, p_response: blank((f.r || '').trim()) }); toast(tr(r === 'login' ? 'حُذف الحساب' : 'أُلغي دخوله إلى منشأتك، وبقي حسابه لأنه يدخل به إلى جهة أخرى')); route(); } });
    else modal(tr('رفض طلب الحذف'), `<p><b data-nt>${esc(nm(id))}</b></p>${field('السبب (يقرؤه صاحب الطلب)', inp('r', '', 'required minlength="3" maxlength="1000"'))}`, { ok: 'رفض', onOk: async f => { await db.rpc('account_delete_decide', { p_id: id, p_ok: false, p_response: f.r }); toast(tr('أُرسل الرد')); route(); } });
  });
};
