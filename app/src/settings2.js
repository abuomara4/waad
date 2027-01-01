'use strict';
/* ===== 0303: security and documents settings, my devices, bulk user actions, data subject rights =====
   - company settings in tabs (the page had grown into one long list), with two new cards: «الأمان والدخول» (password policy,
     management sign-in limited to the company's e-mail domains) and «الرسائل والطباعة» (print look, Hijri dates, classification
     label, message templates per document and language);
   - «أجهزتي وجلساتي»: every device signed in, sign out one or all others, two-step recovery codes;
   - users page: invitations from a file, staff sign-ins for many employees at once, HR / finance limited to their branches;
   - data subject rights: everything about one person in one file, anonymising a former employee. */

/* ----- company settings: tabs ----- */
const SET_TABS = [['co', 'المنشأة'], ['sec', 'الأمان والدخول'], ['docs', 'الرسائل والطباعة'], ['int', 'الربط والفوترة الإلكترونية'], ['sub', 'الاشتراك'], ['data', 'البيانات والتصدير'], ['grp', 'المجموعة والقائمة']];
const SET_ID = { logocard: 'co', secc: 'sec', msgc: 'docs', zcard: 'int', apic: 'int', whc: 'int', lyc: 'int', mystore: 'sub', refc: 'sub', myref: 'sub', myinv: 'sub', myexp: 'data', ownc: 'grp', grpc: 'grp', fitc: 'grp' };
const SET_H2 = [[/الاشتراك|فواتير اشتراك|مساحة الملفات|ادعُ منشأة/, 'sub'], [/تصدير بيانات|بيانات تجريبية/, 'data'], [/زاتكا|الفوترة الإلكترونية|الربط البرمجي|Webhook|الولاء/, 'int']];
function settingsTabs(page, q) {
  const cards = $$(':scope > .card', page); if (cards.length < 4) return;
  const tabOf = c => SET_ID[c.id] || (SET_H2.find(([re]) => re.test(((c.querySelector('h2') || {}).textContent) || '')) || [])[1] || 'co';
  const used = new Set(cards.map(tabOf)), tabs = SET_TABS.filter(([k]) => used.has(k)); if (tabs.length < 2) return; tabs.push(['all', 'الكل']);   // opens on «المنشأة»; whoever picks «الكل» (everything on one page) keeps it until picking «المنشأة»
  let cur = (q && q.get && (q.get('tab') || (q.get('exp') && 'data'))) || LS.get('waad.settab') || 'co'; if (cur !== 'all' && !used.has(cur)) cur = used.has('co') ? 'co' : 'all';
  const bar = document.createElement('div'); bar.className = 'tabs'; bar.setAttribute('role', 'tablist'); bar.style.cssText = 'flex-wrap:wrap;margin-bottom:12px';
  bar.innerHTML = tabs.map(([k, t]) => `<button type="button" class="tab${k === cur ? ' on' : ''}" role="tab" aria-selected="${k === cur}" data-stab="${k}">${esc(tr(t))}</button>`).join('');
  ($('.head', page) || page.firstElementChild).insertAdjacentElement('afterend', bar);
  const show = k => { cur = k; $$('[data-stab]', bar).forEach(b => { b.classList.toggle('on', b.dataset.stab === k); b.setAttribute('aria-selected', b.dataset.stab === k); });
    $$(':scope > .card', page).forEach(c => c.classList.toggle('stab-off', k !== 'all' && tabOf(c) !== k)); };
  $$('[data-stab]', bar).forEach(b => b.onclick = () => { const k = b.dataset.stab; if (k === 'all' || k === 'co') LS.set('waad.settab', k === 'all' ? 'all' : null); show(k); }); show(cur);
}
{ const base = VIEWS['#/settings'];
  VIEWS['#/settings'] = async (page, arg, q) => {
    await base(page, arg, q);
    if (has('owner', 'admin')) { const sec = document.createElement('div'); sec.className = 'card'; sec.id = 'secc'; page.appendChild(sec); secCard(sec); }
    if (has('owner', 'admin', 'finance')) { const m = document.createElement('div'); m.className = 'card'; m.id = 'msgc'; page.appendChild(m); msgCard(m).catch(e => { m.innerHTML = `<div class="err">${esc(e.message)}</div>`; }); }
    if (!$('.card', page)) { page.innerHTML = `<div class="note">${esc(tr('إعدادات المنشأة للمالك ومدير النظام والمالية.'))}</div>`; return; }   // 0410: a white page before
    settingsTabs(page, q);
  }; }

/* «الأمان والدخول»: password policy and the e-mail domains of management accounts */
function secCard(el) {
  const co = S.company || {}, ds = (co.allowed_domains || []).join('\n');
  el.innerHTML = `<h2>${esc(tr('الأمان والدخول'))}</h2>
    <h3 style="margin:6px 0">${esc(tr('سياسة كلمة المرور'))}</h3>
    <form id="pwpf" class="fg">${field('أقل طول', inp('min', co.pw_min_len || 8, 'type="number" min="8" max="64"'))}
      ${field('عدد كلمات المرور السابقة الممنوع تكرارها', inp('hist', co.pw_history || 0, 'type="number" min="0" max="24"'))}
      <label class="row small wide" style="gap:6px"><input type="checkbox" name="cx" style="width:auto" ${co.pw_complex ? 'checked' : ''}> ${esc(tr('تتطلب حرفا كبيرا وصغيرا ورقما ورمزا'))}</label>
      <div class="wide"><button class="btn pri sm">${esc(tr('حفظ السياسة'))}</button></div></form>
    <p class="muted small">${esc(tr('تُطبّق عند اختيار كلمة مرور جديدة أو تغييرها لكل مستخدمي منشأتك. كلمات المرور المسربة والشائعة، وما يحتوي اسم البريد أو اسم المنشأة، مرفوضة دائما (قائمة داخل وعد، لا تُرسل كلمة المرور لأي جهة).'))}</p>
    <h3 style="margin:14px 0 6px">${esc(tr('نطاقات بريد الإدارة'))}</h3>
    <p class="muted small" style="margin-top:0">${esc(tr('إذا حددت نطاق بريد منشأتك (مثل company.com.sa) فلن يعمل أي حساب إداري ببريد خارجه، ولو دخل بحساب قوقل أو مايكروسوفت شخصي. دخول الموظفين برقمهم الوظيفي والمالك غير متأثرين.'))}</p>
    <div class="row" style="gap:8px;align-items:flex-start;flex-wrap:wrap"><textarea id="adom" rows="3" dir="ltr" style="flex:1;min-width:220px" placeholder="company.com.sa">${esc(ds)}</textarea><button type="button" class="btn sm" id="adoms">${esc(tr('حفظ النطاقات'))}</button></div>
    <p class="small" style="margin-top:12px">${esc(tr('إلزام الإدارة بالتحقق بخطوتين ومهلة الخروج عند الخمول في'))} <a href="#/users">${esc(tr('المستخدمون والدعوات'))}</a> · <a href="#/sessions">${esc(tr('أجهزتي وجلساتي'))}</a></p>`;
  $('#pwpf', el).onsubmit = async ev => { ev.preventDefault(); const f = formData(ev.target);
    try { await db.rpc('pw_policy_set', { p_company: S.cid, p_min: +f.min || 8, p_complex: !!f.cx, p_history: +f.hist || 0 }); Object.assign(S.company, { pw_min_len: +f.min || 8, pw_complex: !!f.cx, pw_history: +f.hist || 0 }); toast(tr('تم الحفظ')); } catch (e) { toast(e.message); } };
  $('#adoms', el).onclick = async () => { const list = $('#adom', el).value.split(/[\s,;،]+/).map(x => x.trim()).filter(Boolean);
    if (list.length && !await confirmBox(tr('نطاقات بريد الإدارة'), tr('كل حساب إداري ببريد خارج هذه النطاقات يفقد صلاحياته فورا حتى يُغيَّر بريده. متابعة؟'), tr('حفظ'))) return;
    try { const r = await db.rpc('allowed_domains_set', { p_company: S.cid, p_domains: list }); S.company.allowed_domains = r || []; $('#adom', el).value = (r || []).join('\n'); toast(tr('تم الحفظ')); } catch (e) { toast(e.message); } };
}

/* «الرسائل والطباعة»: the print look and the message templates */
async function msgCard(el) {
  const pp = Object.assign({}, (S.company || {}).print_prefs), rows = await db.get('msg_templates', { company_id: 'eq.' + S.cid, order: 'doc_type,lang' }).catch(() => []);
  el.innerHTML = `<h2>${esc(tr('الرسائل والطباعة'))}</h2>
    <h3 style="margin:6px 0">${esc(tr('شكل المطبوعات'))}</h3>
    <form id="ppf" class="fg">${field('لون العنوان', `<input type="color" name="color" value="${esc(pp.color || '#1f3b57')}" style="height:38px">`)}
      ${field('مكان الشعار', `<select name="logo">${[['start', 'بداية السطر'], ['center', 'في الوسط'], ['end', 'نهاية السطر'], ['none', 'بدون شعار']].map(([k, t]) => opt(k, tr(t), pp.logo || 'start')).join('')}</select>`)}
      ${field('حجم الورق', `<select name="paper">${['A4', 'A5', 'Letter'].map(k => opt(k, k, pp.paper || 'A4')).join('')}</select>`)}
      ${field('تصنيف المطبوعات والملفات (مثل: سري، داخلي)', inp('label', pp.label || '', 'maxlength="40"'))}
      ${field('سطر التذييل', inp('footer', pp.footer || '', 'maxlength="300"'), 'wide')}
      <label class="row small" style="gap:6px"><input type="checkbox" name="ids" style="width:auto" ${pp.ids === false ? '' : 'checked'}> ${esc(tr('السجل التجاري والرقم الضريبي في الترويسة'))}</label>
      <label class="row small" style="gap:6px"><input type="checkbox" name="hijri" style="width:auto" ${pp.hijri ? 'checked' : ''}> ${esc(tr('التاريخ الهجري بجانب الميلادي في كل الشاشات والتقارير'))}</label>
      <label class="row small" style="gap:6px"><input type="checkbox" name="wm" style="width:auto" ${pp.wm ? 'checked' : ''}> ${esc(tr('التصنيف علامة مائية مائلة على كل صفحة مطبوعة وفي ملفات PDF'))}</label>
      <div class="wide"><button class="btn pri sm">${esc(tr('حفظ'))}</button></div></form>
    <p class="muted small">${esc(tr('التاريخ الهجري محسوب بتقويم أم القرى، وقد يختلف يوما عن الإعلان الرسمي. التصنيف يظهر أعلى المطبوعات وفي ملفات Excel وCSV وWord وPDF.'))}</p>
    <p><a class="btn sm" href="#/doclayout">${esc(tr('تصميم متن الفاتورة والخطابات'))}</a></p>
    <h3 style="margin:14px 0 6px">${esc(tr('قوالب الرسائل للأطراف الخارجية'))}</h3>
    <p class="muted small" style="margin-top:0">${esc(tr('النص الذي يُكتب تلقائيا عند إرسال مستند بالواتساب أو البريد. المتغيرات: {name} الاسم، {no} الرقم، {amount} المبلغ، {remaining} المتبقي، {due} الاستحقاق، {link} الرابط الآمن، {company} منشأتك، {title} نوع المستند.'))}</p>
    ${tbl([{ t: 'المستند', h: r => esc(tr(MSG_TYPES[r.doc_type] || r.doc_type)) }, { t: 'اللغة', h: r => r.lang === 'en' ? 'English' : 'العربية' }, { t: 'النص', h: r => `<span class="small" data-nt>${esc(String(r.body).slice(0, 90))}</span>` }], rows, { empty: 'لا توجد قوالب: يُستخدم النص الافتراضي', onRow: true })}
    <button type="button" class="btn sm" id="mtn" style="margin-top:8px">${esc(tr('+ قالب'))}</button>`;
  $('#ppf', el).onsubmit = async ev => { ev.preventDefault(); const f = formData(ev.target);
    try { const r = await db.rpc('print_prefs_set', { p_company: S.cid, p_prefs: { color: f.color, logo: f.logo, paper: f.paper, label: f.label, footer: f.footer, ids: !!f.ids, hijri: !!f.hijri, wm: !!f.wm, layout: (S.company.print_prefs || {}).layout, align: (S.company.print_prefs || {}).align } });   // 0339: keep the letterhead designer's order
      S.company.print_prefs = r || {}; toast(tr('تم الحفظ')); } catch (e) { toast(e.message); } };
  const form = r => { const v = r || { doc_type: 'invoice', lang: LANG === 'en' ? 'en' : 'ar', subject: '', body: '' };
    const d = modal(tr(r ? 'تعديل قالب' : 'قالب جديد'), `<div class="fg">${field('المستند', `<select name="dt" ${r ? 'disabled' : ''}>${Object.entries(MSG_TYPES).map(([k, t]) => opt(k, tr(t), v.doc_type)).join('')}</select>`)}
      ${field('اللغة', `<select name="lang" ${r ? 'disabled' : ''}>${opt('ar', 'العربية', v.lang)}${opt('en', 'English', v.lang)}</select>`)}
      ${field('عنوان البريد', inp('subject', v.subject || '', 'maxlength="200"'), 'wide')}
      ${field('نص الرسالة', `<textarea name="body" rows="7" required maxlength="2000" data-nt>${esc(v.body || '')}</textarea>`, 'wide')}</div>
      ${r ? `<button type="button" class="btn sm danger" id="mtd">${esc(tr('حذف والعودة للنص الافتراضي'))}</button>` : ''}`, {
      onOk: async f => { if (String(f.body || '').trim().length < 5) throw new Error(tr('اكتب نص الرسالة'));
        const row = { subject: blank((f.subject || '').trim()), body: f.body.trim(), updated_by_name: (S.myEmp && S.myEmp.full_name) || null, updated_at: new Date().toISOString() };
        if (r) await db.upd('msg_templates', { id: 'eq.' + r.id }, row);
        else { if (rows.some(x => x.doc_type === f.dt && x.lang === f.lang)) throw new Error(tr('يوجد قالب لهذا المستند وهذه اللغة، عدّله'));
          await db.ins('msg_templates', Object.assign(row, { company_id: S.cid, doc_type: f.dt, lang: f.lang })); }
        MSG_TPL = null; toast(tr('تم الحفظ')); msgCard(el); } });
    if ($('#mtd', d)) $('#mtd', d).onclick = async () => { try { await db.del('msg_templates', { id: 'eq.' + r.id }); MSG_TPL = null; d.close(); msgCard(el); } catch (e) { toast(e.message); } }; };
  bindRows(el, rows, form); $('#mtn', el).onclick = () => form(null);
}

/* ----- my devices and sessions, two-step recovery codes ----- */
const uaShort = u => { u = u || ''; if (!u) return '—'; const os = /iPhone|iPad/.test(u) ? 'iPhone/iPad' : /Android/.test(u) ? 'Android' : /Windows/.test(u) ? 'Windows' : /Mac OS X/.test(u) ? 'Mac' : /Linux/.test(u) ? 'Linux' : '';
  const br = /Edg\//.test(u) ? 'Edge' : /OPR\//.test(u) ? 'Opera' : /Chrome\//.test(u) ? 'Chrome' : /Firefox\//.test(u) ? 'Firefox' : /Safari\//.test(u) ? 'Safari' : /Dart|okhttp|CFNetwork/.test(u) ? tr('التطبيق') : '';
  return [os, br].filter(Boolean).join(' · ') || u.slice(0, 40); };
VIEWS['#/sessions'] = async page => {
  const [ss, left] = await Promise.all([db.rpc('my_sessions').catch(() => []), db.rpc('mfa_recovery_left').catch(() => 0)]);
  const enrolled = !!(S.mfa && S.mfa.enrolled);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('أجهزتي وجلساتي'))}</h1><div class="muted">${esc(tr('كل جهاز دخل بحسابك ولم يخرج. أنهِ أي جلسة لا تعرفها، أو اخرج من كل الأجهزة الأخرى دفعة واحدة.'))}</div></div>
      <button type="button" class="btn danger" id="sso">${esc(tr('خروج من كل الأجهزة الأخرى'))}</button></div>
    <div class="card">${tbl([{ t: 'الجهاز', h: x => esc(uaShort(x.ua)) + (x.current ? ` <span class="badge ok">${esc(tr('هذا الجهاز'))}</span>` : '') },
      { t: 'عنوان IP', h: x => `<span class="num" dir="ltr">${esc(x.ip || '—')}</span>` }, { t: 'بدأت', h: x => `<span class="num small">${esc(saT(x.created_at))}</span>` },
      { t: 'آخر نشاط', h: x => `<span class="num small">${esc(saT(x.last))}</span>` },
      { t: '', h: x => x.current ? '' : `<button type="button" class="btn sm" data-send="${esc(x.id)}">${esc(tr('إنهاء'))}</button>` }], ss || [], { empty: 'لا توجد جلسات' })}
      <p class="muted small">${esc(tr('إذا حددت منشأتك مهلة خمول، تنتهي الجلسة المتروكة على الخادم أيضا، ولو بقي المتصفح محفوظا على جهاز مفقود.'))}</p></div>
    <div class="card"><h2>${esc(tr('رموز استرداد التحقق بخطوتين'))}</h2>
      ${enrolled ? `<p class="small">${esc(tr('الرموز المتبقية'))}: <b class="num">${left}</b> ${esc(tr('من 10'))}</p><p class="muted small">${esc(tr('احفظها في مكان آمن خارج الجوال. إن فقدت الجوال تدخل بأحدها مرة واحدة ثم تضيف تطبيقا جديدا. إنشاء رموز جديدة يُلغي القديمة.'))}</p>
        <button type="button" class="btn" id="rcn">${esc(tr('إنشاء رموز جديدة'))}</button>`
        : `<p class="muted small">${esc(tr('فعّل التحقق بخطوتين أولا من قائمة اسمك، وتظهر لك رموز الاسترداد بعده مباشرة.'))}</p>`}
      <p class="muted small">${esc(tr('مفاتيح الأمان (FIDO2) غير متاحة بعد؛ المتاح تطبيق المصادقة مع رموز الاسترداد.'))}</p></div>`;
  $$('[data-send]', page).forEach(b => b.onclick = async () => { try { await db.rpc('my_session_end', { p_id: b.dataset.send }); toast(tr('أُنهيت الجلسة')); route(); } catch (e) { toast(e.message); } });
  $('#sso', page).onclick = async () => { if (!await confirmBox(tr('خروج من كل الأجهزة الأخرى'), tr('تُنهى كل جلسات حسابك ما عدا هذا الجهاز.'), tr('تأكيد'))) return;
    try { const n = await db.rpc('my_session_end', { p_id: null }); toast(tr('أُنهيت الجلسات') + ': ' + (n || 0)); route(); } catch (e) { toast(e.message); } };
  if ($('#rcn', page)) $('#rcn', page).onclick = () => recoveryCodesBox(() => route());
};
async function recoveryCodesBox(after) {
  let codes; try { codes = await db.rpc('mfa_recovery_make'); } catch (e) { toast(e.message); if (after) after(); return; }
  const txt = codes.join('\n'), d = modal(tr('رموز الاسترداد'), `<p class="small" style="margin-top:0">${esc(tr('احفظ هذه الرموز العشرة الآن؛ لن تظهر مرة أخرى. كل رمز يُستخدم مرة واحدة إذا فقدت جوالك.'))}</p>
    <pre dir="ltr" class="num" style="font-size:16px;line-height:1.8;text-align:center;background:var(--line);color:var(--ink);padding:10px;border-radius:8px">${esc(txt)}</pre>
    <div class="row" style="gap:8px"><button type="button" class="btn" id="rcc">${esc(tr('نسخ'))}</button><button type="button" class="btn" id="rcd">${esc(tr('تنزيل ملف'))}</button></div>`, { ok: tr('حفظتها'), onOk: async () => {} });
  $('#rcc', d).onclick = () => { navigator.clipboard && navigator.clipboard.writeText(txt); toast(tr('نُسخ')); };
  $('#rcd', d).onclick = () => anSave(new Blob([txt + '\n'], { type: 'text/plain' }), 'waad-recovery-codes.txt');
  d.addEventListener('close', () => { if (after) after(); }, { once: true });
}
// the bell: planned maintenance, and a management account outside the company's e-mail domains
async function secNotifs(add, safe) {
  const [mt, ds] = await Promise.all([safe(db.rpc('my_maintenance')), safe(db.rpc('domain_state'))]);
  (mt || []).forEach(m => add(tr('صيانة مجدولة') + ': ' + ((LANG === 'en' && m.title_en) || m.title_ar) + ' — ' + saT(m.starts_at), '#/home', { hot: 1 }));
  if (ds && ds.blocked) add(tr('بريد حسابك خارج نطاقات منشأتك، فصلاحياتك الإدارية موقوفة. اطلب من المالك تغيير بريدك.'), '#/sessions', { hot: 1 });
}

/* ----- users page: invitations from a file, staff sign-ins in bulk, HR / finance limited to their branches ----- */
{ const base = VIEWS['#/users'];
  VIEWS['#/users'] = async (page, arg, q) => {
    await base(page, arg, q);
    if (!has('owner', 'admin', 'hr')) return;
    const c = document.createElement('div'); c.className = 'card'; c.id = 'bulkc';
    c.innerHTML = `<h2>${esc(tr('إجراءات جماعية'))}</h2><p class="muted small" style="margin-top:0">${esc(tr('للمنشآت الكبيرة: ادعُ المسؤولين من ملف، وأنشئ دخول الموظفين دفعة واحدة بدل موظف موظف.'))}</p>
      <div class="row" style="gap:8px;flex-wrap:wrap"><button type="button" class="btn" id="binv">${esc(tr('دعوات من ملف Excel أو CSV'))}</button><button type="button" class="btn" id="blog">${esc(tr('إنشاء دخول لعدة موظفين'))}</button>
      ${has('owner', 'admin') ? `<button type="button" class="btn" id="bstr">${esc(tr('تقييد الموارد البشرية والمالية بفروعهم'))}</button>` : ''}</div>`;
    const head = $('.head', page); head ? head.insertAdjacentElement('afterend', c) : page.prepend(c);
    $('#binv', c).onclick = bulkInvite; $('#blog', c).onclick = () => bulkLogins().catch(e => toast(e.message));
    if ($('#bstr', c)) $('#bstr', c).onclick = () => branchStrict().catch(e => toast(e.message));
  }; }
async function bulkInvite() {
  const roles = INVITABLE().filter(r => r !== 'employee');
  const d = modal(tr('دعوات من ملف'), `<p class="small" style="margin-top:0">${esc(tr('ملف فيه الأعمدة: البريد الإلكتروني، الصلاحية، الرقم الوظيفي (اختياري). الصلاحيات المقبولة'))}: <span class="small">${roles.map(r => esc(r) + ' = ' + esc(tr(ROLES[r]))).join('، ')}</span></p>
    <div class="row" style="gap:8px"><button type="button" class="btn sm" id="bitpl">${esc(tr('تنزيل القالب'))}</button><input type="file" id="bif" accept=".xlsx,.csv"></div><div id="biout" style="margin-top:10px"></div>`, {});
  $('#bitpl', d).onclick = () => anSave(xlsxBook([{ name: tr('الدعوات'), rows: [[tr('البريد الإلكتروني'), tr('الصلاحية'), tr('الرقم الوظيفي')], ['name@company.com.sa', 'manager', '1001']] }]), 'waad-invites.xlsx');
  $('#bif', d).onchange = async ev => { const file = ev.target.files[0]; if (!file) return; const out = $('#biout', d);
    try { const buf = await file.arrayBuffer(), raw = (/\.csv$/i.test(file.name) ? readCsv(new TextDecoder().decode(buf)) : await readXlsx(buf)).filter(r => r && r.some(x => String(x || '').trim()));
      const rows = raw.filter(r => /@/.test(String(r[0] || ''))).map(r => ({ email: String(r[0]).trim().toLowerCase(), role: String(r[1] || '').trim().toLowerCase(), emp: String(r[2] || '').trim() })).slice(0, 500);
      if (!rows.length) throw new Error(tr('لم نجد بريدا إلكترونيا في العمود الأول'));
      const em = await employeesMap(), byNo = {}; Object.values(em).forEach(e => { byNo[String(e.emp_no)] = e.id; });
      const done = [], bad = [];
      for (const [i, r] of rows.entries()) { out.innerHTML = `<p class="small">${esc(tr('جارٍ الإرسال'))} <span class="num">${i + 1} / ${rows.length}</span></p>`;
        if (!roles.includes(r.role)) { bad.push([r.email, tr('صلاحية غير مقبولة') + ': ' + r.role]); continue; }
        try { const id = await db.rpc('invite_member', { p_company: S.cid, p_email: r.email, p_role: r.role, p_employee: r.emp && byNo[r.emp] ? byNo[r.emp] : null }); const [iv] = await db.get('invites', { id: 'eq.' + id, select: 'email,code,role' }); done.push(iv); }
        catch (e) { bad.push([r.email, e.message]); } }
      const link = location.origin + location.pathname;
      out.innerHTML = `<p><b class="num">${done.length}</b> ${esc(tr('دعوة جاهزة'))}${bad.length ? ` · <span class="bad"><b class="num">${bad.length}</b> ${esc(tr('لم تُنشأ'))}</span>` : ''}</p>${bad.length ? tbl([{ t: 'البريد', h: x => `<span dir="ltr">${esc(x[0])}</span>` }, { t: 'السبب', h: x => esc(x[1]) }], bad) : ''}
        ${done.length ? `<button type="button" class="btn pri" id="bix">${esc(tr('تنزيل الرموز والرسائل (Excel)'))}</button>` : ''}`;
      if ($('#bix', out)) $('#bix', out).onclick = () => anSave(xlsxBook([{ name: tr('الدعوات'), rows: [[tr('البريد الإلكتروني'), tr('الصلاحية'), tr('رمز الدعوة'), tr('الرسالة')],
        ...done.map(iv => [iv.email, tr(ROLES[iv.role] || iv.role), iv.code, tr('دعوة للانضمام إلى') + ' ' + S.company.name + ': ' + link + ' — ' + tr('سجّل بهذا البريد ثم أدخل الرمز') + ' ' + iv.code])] }]), 'waad-invites-codes.xlsx');
    } catch (e) { out.innerHTML = `<div class="err">${esc(e.message)}</div>`; } };
}
// staff sign-ins for many employees: the same safe steps as one (staff_login_prepare → account → claim → link), one after another
async function bulkLogins() {
  const [em, logins] = await Promise.all([employeesMap(true), db.get('members', { company_id: 'eq.' + S.cid, select: 'employee_id' })]);
  const has_ = new Set(logins.map(m => m.employee_id).filter(Boolean));
  const todo = Object.values(em).filter(e => !e.end_date && !has_.has(e.id) && /^[A-Za-z0-9_-]{1,20}$/.test(String(e.emp_no || ''))).sort((a, b) => String(a.emp_no).localeCompare(String(b.emp_no)));
  const d = modal(tr('إنشاء دخول لعدة موظفين'), `<p class="small" style="margin-top:0">${esc(tr('موظفون بلا دخول'))}: <b class="num">${todo.length}</b>. ${esc(tr('يدخل كل موظف برمز المنشأة ورقمه الوظيفي وكلمة مؤقتة، ويُطلب منه تغييرها عند أول دخول.'))}</p>
    ${todo.length ? `<div class="row" style="gap:8px;align-items:center;flex-wrap:wrap">${field('كم موظفا الآن', inp('n', Math.min(todo.length, 50), `type="number" min="1" max="${Math.min(todo.length, 500)}" id="bln"`))}</div>
    <p class="muted small">${esc(tr('خدمة الدخول تحدّ عدد الحسابات الجديدة في الدقيقة؛ إذا توقفت المهمة انتظر قليلا وأكمل الباقين. احفظ ملف كلمات المرور في مكان آمن ثم احذفه بعد التوزيع.'))}</p>
    <button type="button" class="btn pri" id="blgo">${esc(tr('ابدأ'))}</button>` : ''}<div id="blout" style="margin-top:10px"></div>`, {});
  if (!$('#blgo', d)) return;
  $('#blgo', d).onclick = ev => busy(ev.target, async () => { const n = Math.max(1, Math.min(+$('#bln', d).value || 1, todo.length, 500)), out = $('#blout', d), ok = [], bad = [];
    for (const [i, e] of todo.slice(0, n).entries()) { out.innerHTML = `<p class="small">${esc(tr('جارٍ الإنشاء'))} <span class="num">${i + 1} / ${n}</span> · ${esc(uT(e.full_name))}</p>`;
      const pw = tempPassword();
      try { const nonce = await db.rpc('staff_login_prepare', { p_company: S.cid, p_employee: e.id, p_role: 'employee' });
        const res = await authApi.createStaff(staffEmail(S.company.code, e.emp_no), pw);
        if (res.existed || !res.token) throw new Error(tr(res.existed ? 'أُنشئ حساب بهذا الرقم من مكان آخر' : 'تأكيد البريد مفعّل في إعدادات تسجيل الدخول'));
        const cr = await fetch(CFG.url + '/rest/v1/rpc/staff_login_claim', { method: 'POST', headers: { apikey: CFG.key, 'Content-Type': 'application/json', Authorization: 'Bearer ' + res.token }, body: JSON.stringify({ p_nonce: nonce }) });
        if (!cr.ok) throw new Error(tr('تعذّر تأكيد الحساب الجديد'));
        await db.rpc('link_staff_login', { p_company: S.cid, p_employee: e.id, p_role: 'employee' }); ok.push([e, pw]);
      } catch (er) { bad.push([e, er.message]); if (/rate|429|too many/i.test(er.message)) break; }
      await new Promise(r => setTimeout(r, 400)); }
    cache.logins = null;
    const link = location.origin + location.pathname + '?c=' + S.company.code;
    out.innerHTML = `<p><b class="num">${ok.length}</b> ${esc(tr('دخول جاهز'))}${bad.length ? ` · <span class="bad"><b class="num">${bad.length}</b> ${esc(tr('لم يُنشأ'))}</span>` : ''}</p>${bad.length ? tbl([{ t: 'الموظف', h: x => esc(uT(x[0].full_name)) }, { t: 'السبب', h: x => esc(x[1]) }], bad) : ''}
      ${ok.length ? `<button type="button" class="btn pri" id="blx">${esc(tr('تنزيل بيانات الدخول (Excel)'))}</button>` : ''}`;
    if ($('#blx', out)) $('#blx', out).onclick = () => { anSave(xlsxBook([{ name: tr('بيانات الدخول'), rows: [[tr('الرقم الوظيفي'), tr('الاسم'), tr('رمز المنشأة'), tr('كلمة المرور المؤقتة'), tr('الرابط')],
      ...ok.map(([e, pw]) => [e.emp_no, e.full_name, S.company.code, pw, link])] }]), 'waad-staff-logins.xlsx');
      if (typeof accessNote === 'function') accessNote('export', { ref: 'staff_logins', label: tr('بيانات دخول الموظفين') + ' (' + ok.length + ')' }); };
  });
}
async function branchStrict() {
  const [mem, em, brs] = await Promise.all([db.get('members', { company_id: 'eq.' + S.cid, select: 'user_id,role,extra_roles,employee_id,branches,branch_strict' }), employeesMap(), branchesList()]);
  const list = mem.filter(m => m.role !== 'owner' && [m.role, ...(m.extra_roles || [])].some(r => r === 'hr' || r === 'finance'));
  const d = modal(tr('تقييد الموارد البشرية والمالية بفروعهم'), `<p class="small" style="margin-top:0">${esc(tr('افتراضيا ترى الموارد البشرية والمالية كل الفروع. لمن يعمل لفرع أو منطقة اضغط «اختيار الفروع»: يرى موظفي فروعه ومستنداتها فقط.'))}</p>
    ${tbl([{ t: 'المستخدم', h: m => esc(uT((em[m.employee_id] || {}).full_name) || '—') }, { t: 'الأدوار', h: m => [m.role, ...(m.extra_roles || [])].map(r => esc(tr(ROLES[r] || r))).join('، ') },
      { t: 'فروعه', h: m => brAll(m) ? esc(tr('كل الفروع')) : m.branches.map(id => `<b class="num">${esc((brs.find(b => b.id === id) || {}).code || '?')}</b>`).join('، ') },
      { t: '', h: m => [m.role, ...(m.extra_roles || [])].includes('admin') ? `<span class="small muted">${esc(tr('مدير النظام يرى كل الفروع'))}</span>` : `<button type="button" class="btn sm" data-bst="${m.user_id}">${esc(tr('اختيار الفروع'))}</button>` }], list, { empty: 'لا يوجد مستخدمون بدور الموارد البشرية أو المالية' })}`, {});
  $$('[data-bst]', d).forEach(x => x.onclick = () => strictBranches(mem.find(m => m.user_id === x.dataset.bst), brs, (em[(mem.find(m => m.user_id === x.dataset.bst) || {}).employee_id] || {}).full_name));
}
// owner and admin always see every branch; HR and finance do until the owner picks theirs (0303 branch_scope says the same)
const brAll = m => { const r = [m.role, ...(m.extra_roles || [])]; return r.includes('owner') || r.includes('admin') || !(m.branches || []).length || ((r.includes('hr') || r.includes('finance')) && !m.branch_strict); };
function strictBranches(m, brs, name) {
  const cur = new Set(brAll(m) ? [] : m.branches || []);
  modal(tr('الفروع المسموحة') + (name ? ' · ' + name : ''), `<p class="muted small" style="margin-top:0">${esc(tr('اترك الكل بلا تحديد ليرى كل الفروع. عند التحديد يرى موظفي هذه الفروع ومستنداتها فقط، وسجله هو دائما.'))}</p>
    ${brs.map(b => `<label class="row small" style="gap:6px;margin:6px 0"><input type="checkbox" name="b_${b.id}" style="width:auto"${cur.has(b.id) ? ' checked' : ''}> <b class="num">${esc(b.code)}</b> ${esc(brName(b))}</label>`).join('')}`, {
    onOk: async f => { const ids = brs.filter(b => f['b_' + b.id]).map(b => b.id), at = { p_company: S.cid, p_user: m.user_id };
      // two saves, the narrower state first
      if (ids.length) { await db.rpc('member_branches_set', Object.assign({ p_branches: ids }, at)); await db.rpc('member_branch_strict_set', Object.assign({ p_on: true }, at)); }
      else { await db.rpc('member_branch_strict_set', Object.assign({ p_on: false }, at)); await db.rpc('member_branches_set', Object.assign({ p_branches: [] }, at)); }
      toast(tr('تم الحفظ')); route(); } });
}

/* ----- data subject rights (in «حماية البيانات»): export a person's data, correct it, anonymise a former employee ----- */
async function dsrTool(box) {
  if (!has('owner', 'admin', 'hr')) return;
  const em = Object.values(await employeesMap()).sort((a, b) => String(a.full_name).localeCompare(String(b.full_name), 'ar'));
  const c = document.createElement('div'); c.className = 'card'; c.id = 'dsrt';
  c.innerHTML = `<h2>${esc(tr('تنفيذ طلبات أصحاب البيانات'))}</h2><p class="muted small" style="margin-top:0">${esc(tr('بعد تسجيل الطلب أعلاه: صدّر كل ما يخص الشخص في ملف واحد، أو صحح بياناته من ملفه، أو أخفِ هوية موظف سابق. كل إجراء يُسجّل ولا يُحذف.'))}</p>
    <div class="row" style="gap:8px;flex-wrap:wrap;align-items:center"><select id="dsre" style="max-width:340px"><option value="">${esc(tr('اختر الموظف'))}</option>${em.map(e => opt(e.id, uT(e.full_name) + ' · ' + e.emp_no + (e.end_date ? ' (' + tr('انتهت خدمته') + ')' : ''))).join('')}</select>
      <button type="button" class="btn" id="dsrx">${esc(tr('تصدير كل بياناته'))}</button><button type="button" class="btn" id="dsrc">${esc(tr('تصحيح بياناته'))}</button>
      ${has('owner', 'admin') ? `<button type="button" class="btn danger" id="dsra">${esc(tr('إخفاء هوية موظف سابق'))}</button>` : ''}</div>
    <p class="muted small">${esc(tr('الإخفاء يستبدل الاسم بـ«موظف سابق» ويمسح الهوية والجوال والبريد والآيبان والعنوان، وتبقى المبالغ والتواريخ لتبقى الرواتب والحسابات صحيحة. تحقق من مدة الحفظ النظامية قبل الإخفاء (للتحقق).'))}</p>`;
  box.appendChild(c);
  const pick = () => { const v = $('#dsre', c).value; if (!v) toast(tr('اختر الموظف')); return v; };
  $('#dsrx', c).onclick = ev => busy(ev.target, async () => { const id = pick(); if (!id) return;
    try { const r = await db.rpc('dsr_export', { p_company: S.cid, p_emp: id }), e = em.find(x => x.id === id) || {};
      const sheets = Object.entries(r.tables || {}).map(([t, rows]) => { rows = Array.isArray(rows) ? rows : [rows]; const cols = [...new Set(rows.flatMap(x => Object.keys(x || {})))];
        return { name: t, rows: [cols, ...rows.map(x => cols.map(k => x[k] == null ? '' : typeof x[k] === 'object' ? JSON.stringify(x[k]) : x[k]))] }; });
      const nm = 'waad-person-' + (e.emp_no || 'x');
      anSave(zipStore([[LANG === 'en' ? 'README.txt' : 'اقرأني.txt', '\ufeff' + tr(r.note || '')], ['data.json', JSON.stringify(r, null, 1)], [nm + '.xlsx', new Uint8Array(await xlsxBook(sheets).arrayBuffer())]], 'application/zip'), nm + '.zip');
      db.rpc('dsr_log', { p_company: S.cid, p_emp: id, p_action: 'export', p_reason: tr('تصدير بيانات بطلب صاحبها') }).catch(() => {});
    } catch (e) { toast(e.message); } });
  $('#dsrc', c).onclick = () => { const id = pick(); if (!id) return; db.rpc('dsr_log', { p_company: S.cid, p_emp: id, p_action: 'correct', p_reason: tr('فتح الملف لتصحيح البيانات بطلب صاحبها') }).catch(() => {}); location.hash = '#/emp/' + id; };
  if ($('#dsra', c)) $('#dsra', c).onclick = () => { const id = pick(); if (!id) return; const e = em.find(x => x.id === id) || {};
    modal(tr('إخفاء هوية موظف سابق'), `<p class="note warn">${esc(tr('لا يمكن التراجع عن الإخفاء. احذف دخول الموظف أولا إن وُجد.'))}</p><p><b>${esc(uT(e.full_name) || '')}</b> <span class="num">${esc(e.emp_no || '')}</span></p>
      ${field('السبب ومرجع الطلب', inp('r', '', 'required minlength="5" maxlength="500"'))}`, { ok: tr('إخفاء الهوية'), onOk: async f => { await db.rpc('dsr_anonymize', { p_company: S.cid, p_emp: id, p_reason: f.r }); cache.emps = null; toast(tr('تم')); route(); } }); };
}
