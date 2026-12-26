'use strict';
/* 0240: the law firms' portal. A partner firm signs in on Waad's sign-in page with its firm code (L + 6 characters), then each
   lawyer with a username and password (internal address <username>.<code>@firm.waad.app, never mailed). The portal shows the
   requests companies sent the firm, the firm's team and its profile. Waad gives no legal advice; the firm does, under its own
   engagement with the company (Advocacy Law art. 26). Every opening of a request is logged (executive regulation art. 19/1-b). */
const firmEmail = (code, user) => String(user).trim().toLowerCase() + '.' + String(code).trim().toLowerCase() + '@firm.waad.app';
// 0380: an accounting office uses the same sign-in, accounts and team screens, in its own words; its clients: acctfirm.js
const LF_W = {
  law: { portal: 'بوابة مكاتب المحاماة', firm: 'مكتب المحاماة', staff: 'محامي المكتب', add: '+ حساب محام', one: 'محام جديد', made: 'أُنشئ حساب المحامي',
    send: 'أرسلها للمحامي، ويغيّر كلمة المرور عند أول دخول:',
    team: 'كل محام يدخل برمز المكتب واسم المستخدم. المحامي يرى الطلبات المكلف بها والطلبات غير المكلفة بعد، والمدير يرى كل الطلبات.',
    note: 'وعد منصة ربط ولا يقدم رأيا قانونيا. العقد والأتعاب بين مكتبكم والمنشأة مباشرة، وكل فتح لطلب يُسجّل ويراه مدير المكتب.',
    setup: 'أنشئ حساب مدير المكتب. بعدها تضيف محامي المكتب من البوابة، ويدخل كل واحد برمز المكتب واسم المستخدم.' },
  acct: { portal: 'بوابة مكاتب المحاسبة والمراجعة', firm: 'المكتب', staff: 'موظف المكتب', add: '+ حساب موظف', one: 'موظف جديد في المكتب', made: 'أُنشئ حساب الموظف',
    send: 'أرسلها للموظف، ويغيّر كلمة المرور عند أول دخول:',
    team: 'كل موظف يدخل برمز المكتب واسم المستخدم. الموظف يرى المنشآت المكلف بها فقط، والمدير يرى كل المنشآت ويكلف بها. إيقاف الحساب يوقف الاطلاع فورا ويلغي تكليفاته.',
    note: 'وعد منصة ربط. العقد والأتعاب بين مكتبكم والمنشأة مباشرة، وكل ما تفتحونه من بياناتها يُسجّل وتراه المنشأة.',
    setup: 'أنشئ حساب مدير المكتب. بعدها تضيف موظفي المكتب من البوابة وتكلفهم بالمنشآت، ويدخل كل واحد برمز المكتب واسم المستخدم.' } };
const lfW = k => LF_W[k === 'acct' ? 'acct' : 'law'];
const LFR_ST = { sent: ['جديد، بانتظار ردكم', 'wait'], accepted: ['مقبول', 'ok'], declined: ['اعتذرتم', 'bad'], closed: ['مغلق', ''] };

// a new firm account: the server's one-time code, the account made with it, then the proof with the account's own token (as 0186)
async function firmMakeAccount(prep, pw) {
  const res = await authApi.createStaff(prep.email, pw);
  if (res.existed) throw new Error(tr('أُنشئ حساب بهذا الاسم للتو من مكان آخر، أعد المحاولة'));
  if (!res.token) throw new Error(tr('تعذّر إنشاء الحساب'));
  const cr = await fetch(CFG.url + '/rest/v1/rpc/law_firm_user_claim', { method: 'POST', headers: { apikey: CFG.key, 'Content-Type': 'application/json', Authorization: 'Bearer ' + res.token }, body: JSON.stringify({ p_nonce: prep.nonce }) });
  if (!cr.ok) throw new Error(tr('تعذّر تأكيد الحساب الجديد، أعد المحاولة'));
}

/* ---------- sign-in with the firm code ---------- */
function firmAuthView(msg = '') {
  capWarm();
  const code = LS.get('waad.fcode') || '', name = LS.get('waad.fname') || '', W = lfW(code[0] === 'A' ? 'acct' : 'law');
  if (!code) { LS.set('waad.authtab', null); return authView('staff', msg); }
  if (!name) {   // the code came in a link: resolve the firm's name first
    $('#app').innerHTML = `<div class="auth"><div class="muted">${esc(tr('جاري التحميل…'))}</div></div>`;
    db.rpc('law_firm_by_code', { p_code: code }).then(n => { if (n) { LS.set('waad.fname', n); firmAuthView(msg); } else { LS.set('waad.fcode', null); LS.set('waad.authtab', null); authView('staff', tr('رمز المكتب غير صحيح')); } })
      .catch(() => authView('staff')); return;
  }
  $('#app').innerHTML = `<div class="auth"><div class="abox">${brand()}<h2 style="margin-bottom:4px">${esc(tr(W.portal))}</h2>
    ${msg ? `<div class="note">${esc(msg)}</div>` : ''}
    <div class="note" style="display:flex;justify-content:space-between;align-items:center;gap:8px"><span>${esc(tr(W.firm))}: <b data-nt>${esc(name)}</b></span><a href="#" id="fchg" class="small">${esc(tr('تغيير'))}</a></div>
    <form id="ff" novalidate>${field('اسم المستخدم', `<input name="user" required dir="ltr" autocomplete="username" autocapitalize="none" value="${esc(LS.get('waad.fuser') || '')}">`)}<div style="height:10px"></div>
      ${field('كلمة المرور', pwInput('password', 'current-password'))}${rememberBox()}<div id="ferr"></div><div style="height:12px"></div><button class="btn pri full" id="fb">${esc(tr('دخول'))}</button>
      <p class="muted small" style="margin:10px 0 0;text-align:center">${esc(tr('نسيت كلمة المرور؟ يعيّنها لك مدير مكتبك من بوابة المكاتب.'))}</p></form></div></div>`;
  $('#fchg').onclick = e => { e.preventDefault(); LS.set('waad.fcode', null); LS.set('waad.fname', null); LS.set('waad.authtab', null); authView('staff'); };
  $('#ff').onsubmit = async e => {
    e.preventDefault(); const f = formData(e.target), u = arDigits(f.user || '').trim().toLowerCase();
    if (!/^[a-z0-9_-]{2,30}$/.test(u)) return showErr('#ferr', tr('اكتب اسم المستخدم بالحروف الإنجليزية كما وصلك'));
    if (!f.password) return showErr('#ferr', tr('أدخل كلمة المرور'));
    try { await busy($('#fb'), async () => { await authApi.signIn(firmEmail(code, u), f.password); LS.set('waad.authtab', 'firm'); rememberSet(f.remember); LS.set('waad.fuser', f.remember ? u : null); return boot(); }); }
    catch (er) { showErr('#ferr', /غير صحيحة/.test(er.message) ? tr('اسم المستخدم أو كلمة المرور غير صحيحة') : er); }
  };
}

/* ---------- the set-up link: the firm's manager makes the first account ---------- */
const lfSetupToken = () => (location.hash.match(/^#\/lfsetup\/([0-9a-f]{64})/) || [])[1] || null;
async function lfSetupView(token) {
  document.title = tr('إعداد بوابة المكتب') + ' · ' + tr('وعد');
  $('#app').innerHTML = `<div class="auth"><div class="muted">${esc(tr('جاري التحميل…'))}</div></div>`;
  const o = await db.rpc('law_firm_setup_view', { p_token: token }).catch(() => null);
  if (!o) { $('#app').innerHTML = `<div class="auth"><div class="abox">${brand()}<div class="card"><h2>${esc(tr('رابط الإعداد غير صالح أو انتهى'))}</h2><p class="small muted">${esc(tr('اطلب رابطا جديدا من فريق وعد.'))}</p></div></div></div>`; return; }
  $('#app').innerHTML = `<div class="auth"><div class="abox">${brand()}<h2 style="margin-bottom:4px">${esc(tr('إعداد بوابة المكتب'))}</h2>
    <p class="muted small" style="margin-top:0"><b data-nt>${esc(o.firm)}</b> · ${esc(tr('رمز المكتب'))} <b class="num" dir="ltr">${esc(o.code)}</b></p>
    <p class="small">${esc(tr(lfW(o.kind).setup))}</p>
    <form id="lsf" novalidate>${field('اسمك', '<input name="name" maxlength="150" required>')}<div style="height:8px"></div>
      ${field('اسم المستخدم (حروف إنجليزية صغيرة وأرقام)', '<input name="user" required dir="ltr" autocapitalize="none" maxlength="30">')}<div style="height:8px"></div>
      ${field('كلمة المرور (8 أحرف على الأقل)', pwInput('password', 'new-password'))}<div style="height:8px"></div>${field('تأكيد كلمة المرور', pwInput('password2', 'new-password'))}
      <div id="lse"></div><div style="height:12px"></div><button class="btn pri full" id="lsb">${esc(tr('إنشاء الحساب والدخول'))}</button></form></div></div>`;
  $('#lsf').onsubmit = async e => {
    e.preventDefault(); const f = formData(e.target), u = (f.user || '').trim().toLowerCase();
    if (!(f.name || '').trim()) return showErr('#lse', tr('اكتب الاسم'));
    if (!/^[a-z0-9_-]{2,30}$/.test(u)) return showErr('#lse', tr('اسم المستخدم بحروف إنجليزية صغيرة وأرقام (2 إلى 30)'));
    if ((f.password || '').length < 8) return showErr('#lse', tr('كلمة المرور 8 أحرف على الأقل'));
    if (f.password !== f.password2) return showErr('#lse', tr('كلمتا المرور غير متطابقتين'));
    try { await busy($('#lsb'), async () => {
      const prep = await db.rpc('law_firm_setup_prepare', { p_token: token, p_username: u, p_name: f.name.trim() });
      await firmMakeAccount(prep, f.password);
      await authApi.signIn(prep.email, f.password);
      LS.set('waad.fcode', prep.code); LS.set('waad.fname', o.firm); LS.set('waad.authtab', 'firm'); LS.set('waad.fuser', u); rememberSet(true);
      history.replaceState(null, '', location.pathname + location.search + '#/'); return boot(); }); }
    catch (er) { showErr('#lse', er); }
  };
}

/* ---------- the portal ---------- */
async function firmPortal(me, tab = 'inbox') {
  const W = lfW(me.kind), acct = me.kind === 'acct';
  document.title = tr(W.portal) + ' · ' + tr('وعد');
  const T = [['inbox', acct ? 'المنشآت' : 'الطلبات']].concat(me.role === 'manager' ? [['team', 'فريق المكتب'], ['profile', 'ملف المكتب']] : []);
  $('#app').innerHTML = `<div class="auth" style="align-items:flex-start"><div class="abox" style="max-width:1100px;width:100%">${brand()}<div class="card">
      <div class="row" style="justify-content:space-between;align-items:center;flex-wrap:wrap;gap:8px"><div><h2 style="margin:0" data-nt>${esc(me.firm)}</h2>
        <div class="small muted">${esc(tr(W.portal))} · <span data-nt>${esc(me.name)}</span> (${esc(tr(me.role === 'manager' ? 'مدير المكتب' : W.staff))}) · ${esc(tr('رمز المكتب'))} <span class="num" dir="ltr">${esc(me.code)}</span></div></div>
        <div class="row" style="gap:6px;flex-wrap:wrap"><button class="btn sm" id="fplg">${LANG === 'en' ? 'عربي' : 'English'}</button><button class="btn sm" id="fpmfa">${esc(tr('التحقق بخطوتين'))}</button>
          <button class="btn sm" id="fppw">${esc(tr('تغيير كلمة المرور'))}</button><button type="button" class="btn sm" id="adb">${esc(tr('حذف حسابي'))}</button><button class="btn sm" id="fplo">${esc(tr('تسجيل الخروج'))}</button></div></div>
      <p class="small muted">${esc(tr(W.note))}</p>
      <nav class="tabs ctabs" style="margin-bottom:12px">${T.map(([k, t]) => `<a href="#" data-ft="${k}" class="${k === tab ? 'on' : ''}">${esc(tr(t))}</a>`).join('')}</nav><div id="fpb"></div></div></div></div>`;
  $('#fplo').onclick = async () => { await authApi.signOut(); authView('firm'); };
  $('#adb').onclick = () => accountDeleteBox(null);   // 0363
  $('#fppw').onclick = () => changePasswordView(false);
  $('#fpmfa').onclick = () => mfaSetup(() => firmPortal(me, tab));
  $('#fplg').onclick = () => { setLang(LANG === 'en' ? 'ar' : 'en'); firmPortal(me, tab); };
  $$('[data-ft]').forEach(a => a.onclick = e => { e.preventDefault(); firmPortal(me, a.dataset.ft); });
  const box = $('#fpb');
  try {
    if (tab === 'inbox') await (acct ? VIEWS['#/acctportal'](box, me) : firmInbox(box, me));
    else if (tab === 'team') await firmTeam(box, me);
    else await firmProfile(box, me);
  } catch (e) { box.innerHTML = `<div class="err">${esc(e.message)}</div>`; }
}

async function firmInbox(box, me) {
  const [rs, unr, held] = await Promise.all([db.rpc('law_firm_inbox'), db.rpc('law_unread').catch(() => ({})), db.rpc('law_firm_held').catch(() => [])]);
  const open = rs.filter(r => ['sent', 'accepted'].includes(r.status));
  box.innerHTML = `${held.length ? `<div class="note" id="lfheld" style="margin-bottom:12px"><b>${esc(tr('توقف اطلاعكم مؤقتا'))}</b><p class="small">${esc(tr('تغيّر بريد مكتبكم أو أُنشئ له مدير جديد برابط إعداد جديد، فتنتظر هذه الطلبات حتى توافق المنشأة من جديد. تواصلوا معها لتوافق من صفحة مكاتب المحاماة في حسابها.'))}</p>${held.map(h => `<div class="small"><b data-nt>${esc(h.company)}</b> · <span data-nt>${esc(h.subject)}</span></div>`).join('')}</div>` : me.relinked ? `<p class="note small">${esc(tr('أُنشئ لمكتبكم أكثر من مدير برابط إعداد. الطلبات السابقة لا تظهر لمن انضم بعد ذلك حتى توافق كل منشأة من جديد.'))}</p>` : ''}<div class="grid" style="margin-bottom:12px">${[['طلبات جديدة', rs.filter(r => r.status === 'sent').length], ['طلبات جارية', rs.filter(r => r.status === 'accepted').length], ['بانتظار ردكم', open.filter(r => r.waiting).length]]
      .map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num">${v}</div></div>`).join('')}</div>
    ${tbl([{ t: 'المنشأة', h: r => `<b data-nt>${esc(r.company)}</b>` }, { t: 'الموضوع', h: r => `<span data-nt>${esc(r.subject)}</span>${unr[r.id] ? ` <span class="badge wait"><span class="num">${unr[r.id]}</span> ${esc(tr('جديد'))}</span>` : r.waiting && r.status !== 'closed' ? ` <span class="badge wait">${esc(tr('بانتظار ردكم'))}</span>` : ''}` },
      { t: 'المحامي المكلف', h: r => r.assignee ? `<span data-nt>${esc(r.assignee)}</span>` : '—' }, { t: 'الحالة', h: r => `<span class="badge ${LFR_ST[r.status][1]}">${esc(tr(LFR_ST[r.status][0]))}</span>` },
      { t: 'التاريخ', h: r => `<span class="num">${esc(saT(r.created_at).slice(0, 10))}</span>` }], rs, { onRow: true, empty: 'لا توجد طلبات بعد' })}`;
  bindRows(box, rs, r => lawChat(r.id, me, () => firmPortal(me, 'inbox')));
}

async function firmTeam(box, me) {
  const W = lfW(me.kind);
  const us = await db.rpc('law_firm_team');
  box.innerHTML = `<div class="row" style="justify-content:space-between;align-items:center"><h3 style="margin:0">${esc(tr('فريق المكتب'))}</h3><button class="btn pri" id="fun">${esc(tr(W.add))}</button></div>
    <p class="small muted">${esc(tr(W.team))}</p>
    ${tbl([{ t: 'الاسم', h: u => `<b data-nt>${esc(u.name)}</b>` }, { t: 'اسم المستخدم', h: u => `<span dir="ltr">${esc(u.username)}</span>` }, { t: 'الدور', h: u => esc(tr(u.role === 'manager' ? 'مدير المكتب' : W.staff)) },
      { t: 'التحقق بخطوتين', h: u => u.mfa ? `<span class="badge ok">${esc(tr('مفعّل'))}</span>` : '—' }, { t: 'آخر دخول', h: u => u.last_in ? `<span class="num">${esc(saT(u.last_in).slice(0, 10))}</span>` : '—' },
      { t: 'الحالة', h: u => `<span class="badge ${u.active ? 'ok' : ''}">${esc(tr(u.active ? 'نشط' : 'موقوف'))}</span>` },
      { t: '', h: u => u.username === me.username ? '' : `<button class="btn sm" data-fpw="${u.user_id}">${esc(tr('كلمة مرور مؤقتة'))}</button> <button class="btn sm" data-fac="${u.user_id}" data-on="${u.active ? 0 : 1}">${esc(tr(u.active ? 'إيقاف' : 'تفعيل'))}</button>` }], us)}`;
  const shown = (title, user, pw) => modal(title, `<p>${esc(tr(W.send))}</p>
      <div class="card"><div>${esc(tr('رمز المكتب'))}: <b class="num" dir="ltr">${esc(me.code)}</b></div><div>${esc(tr('اسم المستخدم'))}: <b dir="ltr">${esc(user)}</b></div><div>${esc(tr('كلمة المرور المؤقتة'))}: <b class="num" dir="ltr">${esc(pw)}</b></div>
      <div class="small muted" dir="ltr">${esc(APP_URL.startsWith('http') ? APP_URL : new URL(APP_URL, location.href).href)}?f=${esc(me.code)}</div></div>`, { ok: tr('تم'), onOk: async () => {} });
  $('#fun').onclick = () => modal(tr(W.one), `<div class="fg">${field('الاسم', inp('name', '', 'maxlength="150" required'))}${field('اسم المستخدم (حروف إنجليزية صغيرة وأرقام)', inp('user', '', 'maxlength="30" required dir="ltr" autocapitalize="none"'))}
      ${field('الدور', `<select name="role">${opt('lawyer', tr(W.staff), 'lawyer')}${opt('manager', tr('مدير المكتب'), 'lawyer')}</select>`)}</div>`,
    { onOk: async f => { const u = f.user.trim().toLowerCase(), pw = tempPassword();
      const prep = await db.rpc('law_firm_user_prepare', { p_username: u, p_name: f.name.trim(), p_role: f.role });
      await firmMakeAccount(prep, pw); setTimeout(() => { firmPortal(me, 'team'); setTimeout(() => shown(tr(W.made), u, pw), 100); }, 50); } });
  $$('[data-fpw]', box).forEach(b => b.onclick = () => busy(b, async () => { try { const pw = tempPassword(), u = us.find(x => x.user_id === b.dataset.fpw);
    await db.rpc('law_firm_user_set', { p_user: u.user_id, p_password: pw }); shown(tr('كلمة مرور مؤقتة'), u.username, pw); } catch (e) { toast(e.message); } }));
  $$('[data-fac]', box).forEach(b => b.onclick = () => busy(b, async () => { try { await db.rpc('law_firm_user_set', { p_user: b.dataset.fac, p_active: b.dataset.on === '1' }); firmPortal(me, 'team'); } catch (e) { toast(e.message); } }));
}

async function firmProfile(box, me) {
  box.innerHTML = `<p class="small muted">${esc(tr('هذا ما تراه المنشآت عن مكتبكم. الاسم ورقم الترخيص يعدّلهما فريق وعد بعد التحقق.'))}</p>
    <form id="fpf" class="fg"><div>${esc(tr('رقم الترخيص'))}: <b class="num" dir="ltr">${esc(me.license_no)}</b>${me.city ? ' · ' + esc(me.city) : ''}${me.kind === 'acct' ? ` · ${esc(tr('يشمل الترخيص'))}: <span data-nt>${esc(me.license_scope || '')}</span>` : ''}</div>
      ${field('نبذة عن المكتب', `<textarea name="about" rows="4" maxlength="1500">${esc(me.about || '')}</textarea>`, 'wide')}
      ${field(me.kind === 'acct' ? 'مجالات خبرة المكتب مفصولة بفواصل' : 'تخصصات المكتب مفصولة بفواصل', inp('sp', (me.specialties || []).join('، '), 'maxlength="400"'), 'wide')}
      ${field('الجوال', inp('phone', me.phone || '', 'maxlength="30" dir="ltr"'))}${field('الموقع', inp('web', me.website || '', 'maxlength="200" dir="ltr"'))}
      <div class="wide"><button class="btn pri" id="fps">${esc(tr('حفظ'))}</button></div></form>`;
  $('#fpf').onsubmit = async e => { e.preventDefault(); const f = formData(e.target);
    try { await busy($('#fps'), async () => { await db.rpc('law_firm_profile_set', { p_about: f.about, p_specialties: f.sp.split(/[،,]/).map(z => z.trim()).filter(Boolean), p_phone: f.phone, p_website: f.web });
      toast(tr('تم الحفظ')); firmPortal(Object.assign(me, await db.rpc('law_firm_me')), 'profile'); }); } catch (er) { toast(er.message); } };
}

/* ---------- 0241: the chat between a company and its law firm (both sides), documents and calls ---------- */
const LAW_STUN = [{ urls: ['stun:stun.l.google.com:19302', 'stun:stun.cloudflare.com:3478'] }];   // free public STUN: finds the route only, carries no sound
const lawFmtSize = n => n > 1048576 ? (n / 1048576).toFixed(1) + ' MB' : Math.max(1, Math.round((n || 0) / 1024)) + ' KB';
const lawTime = at => saT(at);
const LAW_CALL = { missed: 'مكالمة فائتة', declined: 'مكالمة مرفوضة', failed: 'تعذّر الاتصال المباشر' };
function lawItem(x, mine) {
  const who = `<div class="small muted"><b data-nt>${esc(x.author || '')}</b> · <span class="num">${esc(lawTime(x.at))}</span></div>`;
  const st = `max-width:82%;padding:8px 12px;border-radius:12px;margin:6px 0;${mine ? 'margin-inline-start:auto;background:color-mix(in srgb,var(--pri) 16%,transparent)' : 'background:var(--card2,rgba(127,127,127,.12))'}`;
  if (x.t === 'msg') return `<div style="${st}">${who}<div style="white-space:pre-wrap" data-nt>${esc(x.body)}</div></div>`;
  if (x.t === 'file') return `<div style="${st}">${who}<a href="#" data-lcf="${x.id}" data-n="${esc(x.name)}">📎 <span data-nt>${esc(x.name)}</span></a> <span class="small muted num">${lawFmtSize(x.size)}</span></div>`;
  const len = x.secs ? ` · <span class="num">${Math.floor(x.secs / 60)}:${String(x.secs % 60).padStart(2, '0')}</span>` : '';
  return `<div class="small muted" style="text-align:center;margin:8px 0">${esc(tr(x.kind === 'video' ? 'مكالمة فيديو' : 'مكالمة صوتية'))}${LAW_CALL[x.status] ? ' · ' + esc(tr(LAW_CALL[x.status])) : ''}${len} · <span data-nt>${esc(x.author || '')}</span> · <span class="num">${esc(lawTime(x.at))}</span></div>`;
}
// opens the chat of one request; me = the firm user (firm portal) or null (company side); after = redraw the list behind it
async function lawChat(id, me, after) {
  const x = await db.rpc('law_chat', { p_request: id }), side = x.side, live = ['sent', 'accepted'].includes(x.status) && !x.held;
  const phone = side === 'company' ? x.firm_phone : x.contact_phone, wa = p => 'https://wa.me/' + String(p).replace(/[^0-9]/g, '').replace(/^0/, '966');
  const other = side === 'company' ? x.firm : x.company;
  const team = me && me.role === 'manager' && live ? await db.rpc('law_firm_team').catch(() => []) : [];
  const req = me ? await db.rpc('law_firm_request_open', { p_request: id }).catch(() => null) : null;
  const canDecide = me && x.status === 'sent' && (me.role === 'manager' || !req || !req.assigned_to || req.assigned_to === (S.session.user || {}).id);
  const d = modal(other, `${x.held && side === 'company' ? `<div class="note" style="margin-bottom:8px">${esc(tr('تغيّر بريد المكتب أو أُنشئ له مدير جديد برابط إعداد جديد، فتوقف اطلاعه على هذا الطلب ومحادثته ومستنداته حتى توافقوا من جديد. تأكدوا من المكتب أولا.'))}<div style="margin-top:6px"><button type="button" class="btn sm pri" id="lcres">${esc(tr('أوافق على اطلاع المكتب من جديد'))}</button></div></div>` : ''}<div class="row" style="gap:6px;flex-wrap:wrap;align-items:center;margin-bottom:6px">
        <span class="badge ${LFR_ST[x.status][1]}">${esc(tr(side === 'firm' ? LFR_ST[x.status][0] : { sent: 'بانتظار رد المكتب', accepted: 'قبل المكتب', declined: 'اعتذر المكتب', closed: 'مغلق' }[x.status]))}</span>
        ${live ? `<button type="button" class="btn sm pri" data-lcall="audio">📞 ${esc(tr('مكالمة صوتية'))}</button><button type="button" class="btn sm pri" data-lcall="video">🎥 ${esc(tr('مكالمة فيديو'))}</button>` : ''}
        ${phone ? `<a class="btn sm" href="tel:${esc(String(phone).replace(/[^0-9+]/g, ''))}">${esc(tr('اتصال بالهاتف'))}</a><a class="btn sm" href="${esc(wa(phone))}" target="_blank" rel="noopener">${esc(tr('واتساب'))}</a>` : ''}</div>
      ${req ? `<details class="small" style="margin-bottom:6px"><summary><b data-nt>${esc(req.subject)}</b></summary><div style="white-space:pre-wrap" data-nt>${esc(req.details)}</div>
        ${req.case ? `<div>${esc(tr('ملخص القضية'))}: <span class="num">${esc(req.case.no || '')}</span> <span data-nt>${esc(req.case.title || '')}</span>${req.case.court ? ' · ' + esc(req.case.court) : ''}${req.case.claim_amount ? ' · ' + money(req.case.claim_amount) : ''}</div>` : ''}
        <div>${esc(tr('للتواصل'))}: <span data-nt>${esc(req.contact_name)}</span>${req.contact_email ? ` · <span dir="ltr">${esc(req.contact_email)}</span>` : ''}</div>
        ${req.views ? `<div style="margin-top:6px"><b>${esc(tr('سجل الاطلاع'))}</b>${req.views.slice(0, 10).map(v => `<div><span data-nt>${esc(v.name)}</span> · <span class="num">${esc(lawTime(v.at))}</span></div>`).join('')}</div>` : ''}</details>` : ''}
      ${team.length ? `<div class="row small" style="gap:6px;align-items:center;margin-bottom:6px">${esc(tr('المحامي المكلف'))}: <select id="lcasg" style="width:auto"><option value="">—</option>${team.filter(u => u.active).map(u => opt(u.user_id, uN(u.name), (req && req.assigned_to) || '')).join('')}</select></div>` : ''}
      ${canDecide ? `<div class="row" style="gap:6px;margin-bottom:6px"><button type="button" class="btn sm pri" id="lcy">${esc(tr('قبول الطلب'))}</button><button type="button" class="btn sm danger" id="lcn">${esc(tr('الاعتذار عن الطلب'))}</button></div>` : ''}
      <div id="lclog" style="height:min(46vh,420px);overflow-y:auto;border:1px solid var(--line);border-radius:10px;padding:8px">${x.items.map(i => lawItem(i, i.side === side)).join('') || `<p class="muted small" style="text-align:center">${esc(tr('ابدأ المحادثة'))}</p>`}</div>
      ${live ? `<div class="row" style="gap:6px;margin-top:8px;align-items:flex-end"><textarea id="lctx" rows="2" maxlength="5000" style="flex:1" placeholder="${esc(tr('اكتب رسالة…'))}"></textarea>
        <label class="btn" title="${esc(tr('إرفاق مستند'))}" style="cursor:pointer">📎<input type="file" id="lcfi" style="display:none" accept=".pdf,.doc,.docx,.xls,.xlsx,.png,.jpg,.jpeg,.heic,.txt,.zip"></label>
        <button type="button" class="btn pri" id="lcsend">${esc(tr('إرسال'))}</button></div>
        <p class="small muted" style="margin:4px 0 0">${esc(tr('المستند حتى 15 ميجابايت، ويُحفظ في وعد ويراه طرفا الطلب فقط.'))}</p>` : ''}
      ${!me && live ? `<details class="small" style="margin-top:8px"><summary>${esc(tr('إغلاق الطلب وتقييم المكتب'))}</summary><div class="row" style="gap:6px;margin-top:6px"><select id="lcrate" style="width:auto">${[5, 4, 3, 2, 1].map(n => opt(n, '★'.repeat(n), '')).join('')}</select><button type="button" class="btn sm" id="lcclose">${esc(tr('إغلاق الطلب'))}</button></div></details>` : ''}`,
    { wide: true });
  if ($('#lcres', d)) $('#lcres', d).onclick = () => busy($('#lcres', d), async () => { try { await db.rpc('law_request_resume', { p_request: id, p_consent: true }); d.close(); toast(tr('تم الحفظ')); } catch (e) { toast(e.message); } });
  const log = $('#lclog', d); log.scrollTop = log.scrollHeight;
  let last = x.now, stop = false;
  const pull = async () => { if (stop || !d.open) return; try { const y = await db.rpc('law_chat', { p_request: id, p_after: last }); last = y.now;
      if (y.items.length) { const near = log.scrollHeight - log.scrollTop - log.clientHeight < 80; if (/ابدأ المحادثة|Start/.test(log.textContent) && log.children.length === 1) log.innerHTML = '';
        log.insertAdjacentHTML('beforeend', y.items.map(i => lawItem(i, i.side === side)).join('')); bindFiles(); if (near) log.scrollTop = log.scrollHeight; } } catch (e) {} };
  const timer = setInterval(pull, 5000);
  d.addEventListener('close', () => { stop = true; clearInterval(timer); if (after) after(); }, { once: true });
  const bindFiles = () => $$('[data-lcf]', log).forEach(a => a.onclick = async ev => { ev.preventDefault(); try { await db.rpc('law_file_opened', { p_file: a.dataset.lcf });
      const f = await fileBytes('law_firm_files', a.dataset.lcf); anSave(new Blob([f.u], { type: f.mime || 'application/octet-stream' }), f.name || a.dataset.n); } catch (e) { toast(e.message); } });
  bindFiles();
  const send = async () => { const tx = $('#lctx', d), v = tx.value.trim(); if (!v) return;
    await busy($('#lcsend', d), async () => { try { await db.rpc(side === 'firm' ? 'law_firm_reply' : 'law_request_message', side === 'firm' ? { p_request: id, p_body: v } : { p_request: id, p_body: v }); tx.value = ''; await pull(); } catch (e) { toast(e.message); } }); };
  if ($('#lcsend', d)) { $('#lcsend', d).onclick = send; $('#lctx', d).onkeydown = e => { if (e.key === 'Enter' && (e.ctrlKey || e.metaKey)) { e.preventDefault(); send(); } }; }
  if ($('#lcfi', d)) $('#lcfi', d).onchange = async e => { const fl = e.target.files[0]; e.target.value = ''; if (!fl) return;
    if (fl.size > 15 * 1048576) return toast(tr('المستند أكبر من 15 ميجابايت'));
    try { toast(tr('جاري رفع المستند…')); await db.ins('law_firm_files', { request_id: id, company_id: S.cid || '00000000-0000-0000-0000-000000000000', side, file_name: fl.name.slice(0, 200), mime: fl.type || null, data: await blobB64(fl) }); await pull(); toast(tr('أُرسل المستند')); }
    catch (er) { toast(er.message); } };
  $$('[data-lcall]', d).forEach(b => b.onclick = () => lawCallStart(id, b.dataset.lcall, other));
  if ($('#lcasg', d)) $('#lcasg', d).onchange = async e => { try { await db.rpc('law_firm_assign', { p_request: id, p_user: e.target.value || null }); toast(tr('تم الحفظ')); } catch (er) { toast(er.message); } };
  const decide = v => async () => { try { await db.rpc('law_firm_reply', { p_request: id, p_decision: v }); d.close(); } catch (e) { toast(e.message); } };
  if ($('#lcy', d)) { $('#lcy', d).onclick = decide('accepted'); $('#lcn', d).onclick = decide('declined'); }
  if ($('#lcclose', d)) $('#lcclose', d).onclick = async () => { try { await db.rpc('law_request_close', { p_request: id, p_rating: +$('#lcrate', d).value }); d.close(); } catch (e) { toast(e.message); } };
  return d;
}

/* ---------- calls: WebRTC between the two devices; the server carries the set-up only ---------- */
const LCALL = { pc: null, stream: null, id: null, poll: null, ring: null, t0: 0, clock: null };
function lawCallUi(title, kind, state) {
  let o = $('#lcallo');
  if (!o) { o = document.createElement('div'); o.id = 'lcallo'; document.body.appendChild(o); }
  o.setAttribute('role', 'dialog'); o.setAttribute('aria-label', title);
  o.style.cssText = 'position:fixed;inset:0;z-index:9999;background:rgba(10,16,28,.94);color:#fff;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:14px;padding:16px';
  o.innerHTML = `<div style="font-size:20px;font-weight:700" data-nt>${esc(title)}</div><div id="lcst" class="small">${esc(state)}</div>
    <div style="position:relative;width:min(900px,96vw);${kind === 'video' ? 'aspect-ratio:16/9;background:#000;border-radius:14px;overflow:hidden' : ''}">
      <video id="lcrv" autoplay playsinline style="${kind === 'video' ? 'width:100%;height:100%;object-fit:cover' : 'display:none'}"></video>
      <video id="lclv" autoplay playsinline muted style="${kind === 'video' ? 'position:absolute;bottom:10px;inset-inline-end:10px;width:26%;border-radius:10px;border:2px solid #fff;background:#222' : 'display:none'}"></video></div>
    <div class="row" style="gap:10px"><button type="button" class="btn" id="lcmu">${esc(tr('كتم الصوت'))}</button>${kind === 'video' ? `<button type="button" class="btn" id="lccam">${esc(tr('إيقاف الكاميرا'))}</button>` : ''}
      <button type="button" class="btn danger" id="lchu">${esc(tr('إنهاء'))}</button></div>`;
  $('#lchu').onclick = () => lawCallHang('ended');
  $('#lcmu').onclick = e => { const t = LCALL.stream && LCALL.stream.getAudioTracks()[0]; if (!t) return; t.enabled = !t.enabled; e.target.textContent = tr(t.enabled ? 'كتم الصوت' : 'إلغاء الكتم'); };
  if ($('#lccam')) $('#lccam').onclick = e => { const t = LCALL.stream && LCALL.stream.getVideoTracks()[0]; if (!t) return; t.enabled = !t.enabled; e.target.textContent = tr(t.enabled ? 'إيقاف الكاميرا' : 'تشغيل الكاميرا'); };
}
const lawCallState = s => { const e = $('#lcst'); if (e) e.textContent = s; };
async function lawMedia(kind) {
  if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) throw new Error(tr('هذا المتصفح لا يدعم المكالمات'));
  try { return await navigator.mediaDevices.getUserMedia({ audio: true, video: kind === 'video' ? { width: { ideal: 1280 }, height: { ideal: 720 } } : false }); }
  catch (e) { throw new Error(tr('اسمح للمتصفح باستخدام الميكروفون') + (kind === 'video' ? ' ' + tr('والكاميرا') : '')); }
}
// the whole offer / answer with its routes (no trickle: one message each way)
function lawGathered(pc) { return new Promise(res => { if (pc.iceGatheringState === 'complete') return res(); const t = setTimeout(res, 3000);
  pc.addEventListener('icegatheringstatechange', () => { if (pc.iceGatheringState === 'complete') { clearTimeout(t); res(); } }); }); }
function lawPeer(kind) {
  const pc = new RTCPeerConnection({ iceServers: LAW_STUN });
  LCALL.stream.getTracks().forEach(t => pc.addTrack(t, LCALL.stream));
  pc.ontrack = e => { const v = $('#lcrv'); if (v && v.srcObject !== e.streams[0]) { v.srcObject = e.streams[0]; if (kind !== 'video') { v.style.display = 'none'; v.play().catch(() => {}); } } };
  pc.oniceconnectionstatechange = () => {
    if (['connected', 'completed'].includes(pc.iceConnectionState)) { if (!LCALL.t0) { LCALL.t0 = Date.now(); LCALL.clock = setInterval(() => { const s = Math.floor((Date.now() - LCALL.t0) / 1000); lawCallState(Math.floor(s / 60) + ':' + String(s % 60).padStart(2, '0')); }, 1000); } }
    if (pc.iceConnectionState === 'failed') { lawCallState(tr('تعذّر الاتصال المباشر بسبب الشبكة. استخدم الاتصال بالهاتف أو الواتساب.')); setTimeout(() => lawCallHang('failed'), 4000); } };
  const lv = $('#lclv'); if (lv) lv.srcObject = LCALL.stream;
  return pc;
}
function lawCallClean() {
  clearInterval(LCALL.poll); clearInterval(LCALL.clock); lawRingStop();
  if (LCALL.pc) try { LCALL.pc.close(); } catch (e) {}
  if (LCALL.stream) LCALL.stream.getTracks().forEach(t => t.stop());
  // each hang-up starts a new attempt number: a setup still waiting for the camera or the server sees it is stale and stops (WAD-28)
  Object.assign(LCALL, { pc: null, stream: null, id: null, poll: null, t0: 0, clock: null, seq: (LCALL.seq || 0) + 1 });
  const o = $('#lcallo'); if (o) o.remove();
}
async function lawCallHang(status) { const id = LCALL.id; lawCallClean(); if (id) await db.rpc('law_call_end', { p_call: id, p_status: status }).catch(() => {}); }
// watch the call: the other side answered, declined or hung up
function lawCallWatch(onAnswer) {
  LCALL.poll = setInterval(async () => { if (!LCALL.id) return; const c = await db.rpc('law_call_get', { p_call: LCALL.id }).catch(() => null); if (!c) return;
    if (c.status === 'answered' && onAnswer) { const f = onAnswer; onAnswer = null; f(c); }
    if (['ended', 'missed', 'declined', 'failed'].includes(c.status)) { const m = { missed: 'لم يرد أحد', declined: 'رُفضت المكالمة', failed: 'تعذّر الاتصال', ended: 'انتهت المكالمة' }[c.status]; lawCallClean(); toast(tr(m)); } }, 1500);
}
async function lawCallStart(requestId, kind, title) {
  if (LCALL.id) return toast(tr('لديك مكالمة جارية'));
  try {
    lawCallUi(title, kind, tr('جاري الاتصال…'));
    const tok = LCALL.seq = (LCALL.seq || 0) + 1, gone = () => LCALL.seq !== tok;
    const st = await lawMedia(kind); if (gone()) { st.getTracks().forEach(t => t.stop()); return; }   // hung up while the camera was opening
    LCALL.stream = st; LCALL.pc = lawPeer(kind);
    await LCALL.pc.setLocalDescription(await LCALL.pc.createOffer()); await lawGathered(LCALL.pc); if (gone()) return;
    const id = await db.rpc('law_call_start', { p_request: requestId, p_kind: kind, p_offer: LCALL.pc.localDescription.sdp });
    if (gone()) { db.rpc('law_call_end', { p_call: id, p_status: 'ended' }).catch(() => {}); return; }   // the call started after the hang-up: closed at once
    LCALL.id = id;
    lawCallState(tr('يرن… ينتظر الرد'));
    lawCallWatch(async c => { try { await LCALL.pc.setRemoteDescription({ type: 'answer', sdp: c.answer }); lawCallState(tr('جاري الربط…') + (c.answered_by ? ' · ' + c.answered_by : '')); } catch (e) { lawCallHang('failed'); } });
  } catch (e) { lawCallClean(); toast(e.message); }
}
async function lawCallAccept(c) {
  try {
    lawRingStop(); lawCallUi(c.who, c.kind, tr('جاري الربط…'));
    const g = await db.rpc('law_call_get', { p_call: c.id }); if (g.status !== 'ringing') { lawCallClean(); return toast(tr('انتهت المكالمة')); }
    LCALL.id = c.id; const tok = LCALL.seq = (LCALL.seq || 0) + 1, gone = () => LCALL.seq !== tok;
    const st = await lawMedia(c.kind); if (gone()) { st.getTracks().forEach(t => t.stop()); return; }
    LCALL.stream = st; LCALL.pc = lawPeer(c.kind);
    await LCALL.pc.setRemoteDescription({ type: 'offer', sdp: g.offer }); await LCALL.pc.setLocalDescription(await LCALL.pc.createAnswer()); await lawGathered(LCALL.pc);
    if (gone()) return;
    await db.rpc('law_call_answer', { p_call: c.id, p_answer: LCALL.pc.localDescription.sdp });
    lawCallWatch(null);
  } catch (e) { const id = c.id; lawCallClean(); db.rpc('law_call_end', { p_call: id, p_status: 'failed' }).catch(() => {}); toast(e.message); }
}
// a soft ring (no sound file): two short tones every two seconds
function lawRingStart() { lawRingStop(); try { const ac = new (window.AudioContext || window.webkitAudioContext)(); const beep = () => { [0, 0.25].forEach(t0 => { const o = ac.createOscillator(), g = ac.createGain(); o.frequency.value = 660; g.gain.value = 0.08; o.connect(g); g.connect(ac.destination); o.start(ac.currentTime + t0); o.stop(ac.currentTime + t0 + 0.18); }); };
  beep(); LCALL.ring = { ac, t: setInterval(beep, 2000) }; } catch (e) {} }
function lawRingStop() { if (LCALL.ring) { clearInterval(LCALL.ring.t); try { LCALL.ring.ac.close(); } catch (e) {} LCALL.ring = null; } }
// someone is calling: shown wherever the user is in Waad (legal team / firm portal)
const LSEEN = new Set();
async function lawCallCheck() {
  if (!S.session || LCALL.id || document.visibilityState !== 'visible' || S.officeKind === 'acct') return;
  const firm = /@firm\.waad\.app$/i.test((S.session.user || {}).email || '');
  if (!firm && !(S.cid && typeof legalTeam === 'function' && legalTeam())) return;
  const xs = await db.rpc('law_call_incoming').catch(() => []); const c = (xs || []).find(z => !LSEEN.has(z.id)); if (!c) return;
  LSEEN.add(c.id); lawRingStart();
  let o = $('#lcring'); if (!o) { o = document.createElement('div'); o.id = 'lcring'; document.body.appendChild(o); }
  o.setAttribute('role', 'alertdialog');
  o.style.cssText = 'position:fixed;top:16px;inset-inline:0;margin:auto;width:min(420px,94vw);z-index:9998;background:var(--card,#fff);color:inherit;border:1px solid var(--line);border-radius:14px;padding:14px;box-shadow:0 12px 40px rgba(0,0,0,.35)';
  o.innerHTML = `<b>${esc(tr(c.kind === 'video' ? 'مكالمة فيديو واردة' : 'مكالمة صوتية واردة'))}</b><div><span data-nt>${esc(c.who)}</span> · <span data-nt>${esc(c.from_name || '')}</span></div><div class="small muted" data-nt>${esc(c.subject)}</div>
    <div class="row" style="gap:8px;margin-top:10px"><button type="button" class="btn pri" id="lcra">${esc(tr('الرد على المكالمة'))}</button><button type="button" class="btn danger" id="lcrd">${esc(tr('رفض'))}</button></div>`;
  const gone = () => { lawRingStop(); o.remove(); clearTimeout(tm); }, tm = setTimeout(gone, 45000);
  $('#lcra', o).onclick = () => { gone(); lawCallAccept(c); };
  $('#lcrd', o).onclick = () => { gone(); db.rpc('law_call_end', { p_call: c.id, p_status: 'declined' }).catch(() => {}); };
}
if (!ADMIN) setInterval(() => { lawCallCheck().catch(() => {}); }, 6000);
