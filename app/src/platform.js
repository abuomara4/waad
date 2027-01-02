'use strict';
/* The admin site (site/admin/, Waad's own team only): companies and subscriptions, system numbers, website visitors,
   website texts, and announcements to every company. Metadata only: no company records are ever read here. */
const SUB_ST = { pending: ['بانتظار القبول', 'info'], trial: ['تجربة', 'wait'], active: ['مفعّلة', 'ok'], suspended: ['موقوفة', 'bad'] };
// 0351: the admin lists carry the real phase (grace keeps every department open, then read-only); the customer's own row has no phase
const subState = c => c.phase === 'grace' ? ['في فترة السماح', 'wait'] : c.phase === 'readonly' ? ['للقراءة فقط', 'bad'] : c.phase === 'live' ? SUB_ST[c.status] || [c.status, '']
  : c.status === 'trial' && subEnd(c) && subEnd(c) < today() ? ['انتهت التجربة', 'bad']
  : c.status === 'active' && c.sub_ends && c.sub_ends < today() ? ['انتهى الاشتراك', 'bad'] : SUB_ST[c.status] || [c.status, ''];
const subEnd = c => c.status === 'trial' ? c.live_until || c.trial_ends : c.status === 'active' ? c.renew_on || c.sub_ends : null;   // a yearly contract paid monthly ends with its contract
const daysLeft = d => d ? Math.round((new Date(d + 'T12:00:00Z') - new Date(today() + 'T12:00:00Z')) / 864e5) : null;
const PTABS = [['home', 'الرئيسية'], ['companies', 'المنشآت'], ['activity', 'نشاط المنشآت'], ['requests', 'طلبات العروض'], ['references', 'المنشآت المرجعية'], ['support', 'طلبات الدعم'], ['lawfirms', 'مكاتب المحاماة'], ['acctoffices', 'مكاتب المحاسبة والمراجعة'], ['billing', 'الإيرادات والباقات'], ['docs', 'مستندات وعد'], ['system', 'أرقام النظام'], ['errors', 'أخطاء النظام'], ['site', 'زوار الموقع'], ['content', 'محتوى الموقع'], ['news', 'الإعلانات'], ['status', 'الحوادث والصيانة'], ['team', 'فريق وعد'], ['log', 'سجل الفريق']];
// 0393: the menu in five groups, as large vendors order theirs; a tab in no group (a new file's own) shows in the last one
const PGRP = [['clients', 'العملاء', ['companies', 'activity', 'renewals', 'voice', 'references']], ['sales', 'المبيعات', ['requests', 'lawfirms', 'acctoffices']], ['money', 'المالية', ['billing', 'docs']],
  ['ops', 'الدعم والنظام', ['support', 'system', 'errors', 'status']], ['team', 'الموقع والفريق', ['site', 'content', 'news', 'team', 'log']]];
function pNav(nav) {
  const a = ([k, t], on) => `<a href="#/${k}"${on ? ' aria-current="page"' : ''}>${esc(tr(t))}</a>`, name = k => PTABS.find(t => t[0] === k);
  const known = PGRP.flatMap(g => g[2]).concat('home'), groups = PGRP.map(([id, t, ks], i) => [id, t, ks.concat(i === PGRP.length - 1 ? PTABS.map(x => x[0]).filter(k => !known.includes(k)) : []).filter(name)]);
  const g = groups.find(x => x[2].includes(nav));
  $('#ptabs').innerHTML = a(name('home'), nav === 'home') + groups.map(x => `<a href="#/${x[2][0]}" data-pg="${x[0]}"${x === g ? ' aria-current="true"' : ''}>${esc(tr(x[1]))}</a>`).join('');
  const sub = $('#psub'); sub.hidden = !g || g[2].length < 2; sub.innerHTML = sub.hidden ? '' : g[2].map(k => a(name(k), k === nav)).join('');
}
const PV = {};   // tab id -> async (page, arg) => void   (#/company/<id> opens one company)
const money0 = n => '\u2066\u20C1\u00A0' + Number(n || 0).toLocaleString('en-US', { maximumFractionDigits: 2 }) + '\u2069';   // with the riyal sign (core.js money)
const MONTH0 = () => today().slice(0, 8) + '01';
const PAY_M = { transfer: 'تحويل بنكي', card: 'بطاقة', cash: 'نقدا', other: 'أخرى' };
const CH_N = { email: ['إيميل'], whatsapp: ['واتساب'], call: ['اتصال'], meeting: ['مقابلة حضورية'], other: ['أخرى'] };   // plain words, no emoji (review 2026-12-09)
// quick actions on a company (list, home and company page); each re-draws the current screen
async function quickAct(c, act, days, st) {
  if (act === 'approve') { await db.rpc('platform_approve', { p_company: c.company_id, p_status: 'trial', p_days: (st && st.default_trial_days) || 14 }); toast(tr('تم القبول')); }
  else if (act === 'suspend') { if (!(await confirmBox(tr('إيقاف المنشأة'), tr('تنقفل كل الأقسام لين تعيد تفعيلها، وبياناتها ما تنحذف.') + ' ' + uN(c.name), tr('إيقاف')))) return; await db.rpc('platform_quick', { p_company: c.company_id, p_action: 'suspend' }); toast(tr('تم الإيقاف')); }
  else if (act === 'extend') return extendForm(c, days);
  else { await db.rpc('platform_quick', { p_company: c.company_id, p_action: act, p_days: days || null }); toast(tr('تم الحفظ')); }
  platformView();
}
// 0407: free days are confirmed: the new date, and why (kept in the team's log)
function extendForm(c, days) {
  const from = (c.status === 'trial' ? c.trial_ends : c.renew_on || c.sub_ends) || today(), base = from > today() ? from : today(), plus = n => new Date(new Date(base + 'T12:00:00Z').getTime() + n * 864e5).toISOString().slice(0, 10);
  const d = modal(tr('تمديد') + ': ' + uN(c.name), `<div class="fg">${field('الأيام', `<input type="number" name="days" min="1" max="3660" required value="${esc(days || 7)}">`)}
      ${field('السبب', inp('reason', '', 'required maxlength="300"'), 'wide')}</div><p class="note small">${esc(tr(c.status === 'trial' ? 'تاريخ نهاية التجربة' : 'ينتهي'))}: <span class="num">${esc(from)}</span> ← <b class="num" id="exnew"></b></p>
      <p class="muted small">${esc(tr('يُكتب التمديد وسببه باسمك في سجل الفريق.'))}</p>`, {
    ok: 'تمديد', onOk: async f => { await db.rpc('platform_quick', { p_company: c.company_id, p_action: 'extend', p_days: +f.days, p_reason: f.reason }); toast(tr('تم الحفظ')); platformView(); } });
  const show = () => { d.querySelector('#exnew').textContent = plus(+d.querySelector('[name=days]').value || 0); };
  d.querySelector('[name=days]').oninput = show; show();
}
const whyField = (show, t) => show ? field(t || 'سبب الاستثناء (لمالك المنصة)', inp('reason', '', 'maxlength="300"'), 'wide') : '';
// 0300: the companies whose current paper contract ends within 30 days (soonest first)
const pcEnding = (pk, rows) => (pk || []).filter(k => k.ends_on && k.ends_on >= today() && k.ends_on <= dayAgo(-30))
  .map(k => Object.assign({}, rows.find(c => c.company_id === k.company_id) || { company_id: k.company_id, name: '' }, { contract_no: k.contract_no, ends_on: k.ends_on }))
  .sort((a, b) => a.ends_on < b.ends_on ? -1 : 1);
const pcEndingNote = (pk, rows) => { const e = pcEnding(pk, rows); return e.length ? `<div class="note warn">${esc(tr('عقود تنتهي خلال 30 يوما'))}: <b class="num">${e.length}</b> · ${e.map(c => esc(uN(c.name)) + ' (<span class="num">' + esc(c.ends_on) + '</span>)').join('، ')}</div>` : ''; };
// what the signed-in team member may do (0104); the server checks every action again
const PPERMS = [['subs', 'قبول المنشآت والاشتراكات'], ['billing', 'الدفعات والباقات والأسعار'], ['site', 'نصوص الموقع والإعلانات'], ['support', 'الرد على طلبات الدعم'],
  ['settings', 'إعدادات اللوحة'], ['export', 'تصدير بيانات المنشآت بطلب المالك'], ['purge', 'حذف المنشآت نهائيا'], ['team', 'إدارة الفريق (إضافة وحذف وكلمات المرور)']];
const pcan = p => !!(S.pme && (S.pme.super || (S.pme.perms || []).includes(p)));
const quickBtns = c => { if (!pcan('subs')) return ''; const b = (a, t, d) => `<button type="button" class="btn sm" data-q="${a}" data-d="${d || ''}" data-c="${esc(c.company_id)}">${esc(tr(t))}</button>`;
  return c.status === 'pending' ? b('approve', 'قبول تجربة') : c.status === 'suspended' ? b('resume', 'إعادة تفعيل')
    : b('extend', '+7 أيام', 7) + ' ' + b('extend', '+30 يوم', 30); };
function bindQuick(root, rows, st) {
  $$('[data-q]', root).forEach(btn => btn.onclick = async ev => { ev.stopPropagation();
    const c = rows.find(x => x.company_id === btn.dataset.c); if (!c) return;
    try { await quickAct(c, btn.dataset.q, +btn.dataset.d || null, st); } catch (e) { toast(e.message); } });
}
const dayAgo = n => new Date(new Date(today() + 'T12:00:00Z').getTime() - n * 864e5).toISOString().slice(0, 10);
const pct = (a, b) => b ? Math.round(a * 100 / b) + '%' : '—';
const pkpi = (label, v, sub = '') => `<div class="card kpi"><div class="muted small">${esc(tr(label))}</div><div class="v num">${v}</div>${sub ? `<div class="small muted">${esc(tr(sub))}</div>` : ''}</div>`;
// a simple daily bar chart: one bar per day, the first and last dates under it
function pbars(pts, label) {
  const mx = Math.max(1, ...pts.map(p => p.v));
  if (!pts.some(p => p.v)) return `<div class="empty">${esc(tr('لا توجد بيانات في هذه الفترة بعد'))}</div>`;
  return `<div class="small muted" style="text-align:end">${esc(tr('الأعلى'))}: <span class="num">${mx.toLocaleString('en-US')}</span></div><div class="pbars" role="img" aria-label="${esc(tr(label))}">${pts.map(p => `<div class="pb" title="${esc(p.k)}: ${p.v}"><i style="height:${p.v ? Math.max(4, Math.round(p.v / mx * 100)) : 0}%"></i></div>`).join('')}</div>
    <div class="pbx small muted"><span class="num">${esc(pts[0].k)}</span><span class="num">${esc(pts[pts.length - 1].k)}</span></div>`;
}

const telTo = p => { const s = String(p || ''); return s[0] === '+' ? s : /^0/.test(s) ? '+966' + s.slice(1) : '+966' + s; };   // 0415: a request may come from another country (+971…)
const waTo = p => p ? 'https://wa.me/' + telTo(p).slice(1) : '';
const phoneBtns = p => p ? `<a class="btn sm pri" href="${esc(waTo(p))}" target="_blank" rel="noopener">${esc(tr('واتساب'))}</a> <a class="btn sm" href="tel:${esc(telTo(p))}">${esc(tr('اتصال'))}</a>` : '';
const gmailTo = (to, su) => 'https://mail.google.com/mail/?view=cm&fs=1&to=' + encodeURIComponent(to) + (su ? '&su=' + encodeURIComponent(su) : '');
const mailBtns = (to, su) => to ? `<a class="btn sm pri" href="${esc(gmailTo(to, su))}" target="_blank" rel="noopener">${esc(tr('مراسلة عبر Gmail'))}</a>
  <a class="btn sm" href="mailto:${esc(to)}${su ? '?subject=' + encodeURIComponent(su) : ''}">${esc(tr('تطبيق البريد'))}</a>
  <button type="button" class="btn sm" data-copymail="${esc(to)}">${esc(tr('نسخ الإيميل'))}</button>` : `<span class="muted small">${esc(tr('لا يوجد بريد إلكتروني للمالك'))}</span>`;
function bindCopy(root) {
  $$('[data-copymail]', root).forEach(b => b.onclick = async () => {
    try { await navigator.clipboard.writeText(b.dataset.copymail); toast(tr('تم النسخ')); } catch (e) { prompt('', b.dataset.copymail); } });
}
async function platformView() {
  LS.set('waad.nocount', true);   // the team's own visits to the website are not counted (same browser, same site)
  const m = location.hash.match(/^#\/(\w+)(?:\/([\w-]+))?(?:\/(\w+))?/) || [], tab = m[1], arg = m[2], cur = PV[tab] ? tab : 'home', nav = cur === 'company' ? 'companies' : cur;
  const app = $('#app');
  if (!$('#ppage')) {
    app.innerHTML = `<a class="skip" href="#" data-skip="ppage">${esc(tr('تخطَّ إلى المحتوى'))}</a><div class="plat"><header class="top"><div class="brand">${brand()}</div><div class="cname"><b>${esc(tr('لوحة إدارة وعد'))}</b></div><div class="sp"></div>
        <a class="btn sm" href="${SITE_URL}" target="_blank" rel="noopener">${esc(tr('الموقع'))}</a><a class="btn sm" href="${APP_URL}" target="_blank" rel="noopener">${esc(tr('النظام'))}</a>
        <button class="btn sm" id="pth" data-theme-btn="icon"></button>${langBtn('btn sm')}
        <div class="hmore"><button type="button" class="btn sm hmore-t" aria-expanded="false" aria-haspopup="true">${esc(tr('حسابي'))} ▾</button><div class="hmore-i"><a class="btn sm pmob" href="${SITE_URL}" target="_blank" rel="noopener">${esc(tr('الموقع'))}</a><a class="btn sm pmob" href="${APP_URL}" target="_blank" rel="noopener">${esc(tr('النظام'))}</a><button class="btn sm" id="ppw">${esc(tr('تغيير كلمة المرور'))}</button><button class="btn sm" id="pmfa">${esc(tr('التحقق بخطوتين'))}</button><button class="btn sm" id="plo">${esc(tr('تسجيل الخروج'))}</button></div></div></header>
      <nav class="ptabs" id="ptabs" aria-label="${esc(tr('أقسام اللوحة'))}"></nav><nav class="ptabs psub" id="psub" aria-label="${esc(tr('صفحات القسم'))}" hidden></nav>
      <main class="page" id="ppage"></main></div>`;
    $('#plo').onclick = async () => { await authApi.signOut(); S.platform = false; authView(); };
    $('#pmfa').onclick = () => mfaSetup();
    $('#ppw').onclick = () => changePasswordView(false);
    $('#pth').onclick = toggleTheme; applyTheme(curTheme());
    $('#lg').onclick = () => setLang(LANG === 'en' ? 'ar' : 'en');
  }
  pNav(nav);
  if (innerWidth <= 700) $$('#psub a[aria-current],#ptabs a[aria-current]').forEach(cur => cur.scrollIntoView({ block: 'nearest', inline: 'center' }));   // the open tab is in view on phones
  // a fresh page element per visit: a slow screen that finishes after the user moved on writes into the detached old one, never over the new screen
  const old = $('#ppage'), page = old.cloneNode(false); old.replaceWith(page); page.innerHTML = `<div class="muted">${esc(tr('جارٍ التحميل…'))}</div>`;
  try { await PV[cur](page, arg, m[3]); } catch (e) { if (page.isConnected) page.innerHTML = `<div class="err">${esc(e.message)}</div>`; }
}
// sign-in for the Waad team: a username and a password (internal address <username>@admin.waad.app, never mailed).
// ?setup creates the very first account; it becomes an admin only once it is activated.
function adminAuthView(msg = '') {
  capWarm();
  const setup = new URLSearchParams(location.search).has('setup');
  $('#app').innerHTML = `<div class="auth"><div class="abox">${brand()}<div class="card">
    <h2>${esc(tr(setup ? 'إنشاء حساب لفريق وعد' : 'لوحة إدارة وعد'))}</h2>
    <p class="muted small" style="margin-top:0">${esc(tr(setup ? 'لا يصبح الحساب مشرفا إلا بعد تفعيله.' : 'لفريق وعد فقط.'))}</p>
    ${msg ? `<div class="note">${esc(msg)}</div>` : ''}
    <form id="af" novalidate>${field('اسم المستخدم', '<input name="user" required dir="ltr" autocapitalize="none" autocomplete="username" spellcheck="false">')}<div style="height:10px"></div>
      ${field('كلمة المرور', pwInput('password', setup ? 'new-password' : 'current-password'))}
      ${setup ? `<div style="height:10px"></div>${field('تأكيد كلمة المرور', pwInput('password2', 'new-password'))}` : ''}
      <div id="aerr"></div><div style="height:12px"></div><button class="btn pri full" id="ab">${esc(tr(setup ? 'إنشاء الحساب' : 'دخول'))}</button>
      ${setup ? '' : `<p class="muted small" style="margin:10px 0 0;text-align:center">${esc(tr('نسيت كلمة المرور؟ يعيّنها لك أدمن ثاني من «فريق وعد».'))}</p>`}</form></div>
    <p class="muted small" style="text-align:center"><a href="#" id="theme" data-theme-btn="text"></a> · ${langBtn('linkbtn')}</p>
    <p class="muted small afoot"><a href="${SITE_URL}">${esc(tr('← الموقع الرئيسي'))}</a></p></div></div>`;
  $('#lg').onclick = () => setLang(LANG === 'en' ? 'ar' : 'en');
  $('#theme').onclick = e => { e.preventDefault(); toggleTheme(); }; applyTheme(curTheme());
  $('#af').onsubmit = async e => { e.preventDefault(); const f = formData(e.target), u = (f.user || '').trim().toLowerCase();
    try { await busy($('#ab'), async () => {
      if (setup) {
        if (!/^[a-z0-9._-]{3,30}$/.test(u)) throw new Error('اسم المستخدم من 3 إلى 30 حرفا إنجليزيا أو رقما');
        if ((f.password || '').length < 12) throw new Error('كلمة مرور فريق وعد 12 حرفا على الأقل');
        if (f.password !== f.password2) throw new Error('كلمتا المرور غير متطابقتين');
        const r = await authApi.createStaff(adminEmail(u), f.password);
        if (r.existed) throw new Error('اسم المستخدم محجوز، اختر اسما آخر');
        history.replaceState(null, '', location.pathname);
        return adminAuthView(tr('تم إنشاء الحساب') + ': ' + u + '. ' + tr('يصبح مشرفا بعد التفعيل، ثم ادخل من هنا.'));
      }
      await authApi.signIn(u.includes('@') ? u : adminEmail(u), f.password); return boot(); }); }
    catch (er) { showErr('#aerr', er); } };
}
// the admin site needs two-step verification: a team member without it sets it up here first
function adminMfaView() {
  $('#app').innerHTML = `<div class="auth"><div class="abox">${brand()}<div class="card"><h2>${esc(tr('فعّل التحقق بخطوتين'))}</h2>
    <p>${esc(tr('لوحة الإدارة تتحكم في اشتراكات كل المنشآت، فما تفتح إلا بعد تفعيل التحقق بخطوتين لحسابك.'))}</p>
    <p class="muted small">${esc(tr('تحتاج تطبيق مصادقة في جوالك مثل Google Authenticator أو Microsoft Authenticator. بعدها كل دخول يطلب رمز من التطبيق.'))}</p>
    <div class="row" style="gap:8px;flex-wrap:wrap"><button class="btn pri" id="pmfs">${esc(tr('ابدأ التفعيل'))}</button><button class="btn" id="plo">${esc(tr('تسجيل الخروج'))}</button></div></div></div></div>`;
  $('#pmfs').onclick = () => mfaSetup();
  $('#plo').onclick = async () => { await authApi.signOut(); authView(); };
}
function notAdminView() {
  $('#app').innerHTML = `<div class="auth"><div class="abox">${brand()}<div class="card"><h2>${esc(tr('هذا الحساب غير مفعّل في لوحة الإدارة'))}</h2>
    <p class="muted">${esc(tr('اللوحة لفريق وعد فقط. إذا أنشأت الحساب للتو، يُفعَّل عندما يضيفه مشرف من «فريق وعد».'))}</p>
    <div class="row" style="gap:8px"><button class="btn" id="plo">${esc(tr('تسجيل الخروج'))}</button></div></div></div></div>`;
  $('#plo').onclick = async () => { await authApi.signOut(); authView(); };
}

/* ---------- companies and subscriptions ---------- */
// long lists show the first 300 rows (thousands of companies drew slowly); search reaches every company, «عرض الكل» draws them all
const PCAP = 300; let platAll = false;
const capNote = (n, id) => n > PCAP && !platAll ? `<p class="muted small" style="margin:8px 0 0">${esc(tr('معروض'))} <span class="num">${PCAP}</span> ${esc(trOf())} <span class="num">${n}</span> · ${esc(tr('ابحث للوصول إلى أي منشأة'))} · <a href="#" id="${id}">${esc(tr('عرض الكل'))}</a></p>` : '';
const capBind = (page, id) => { const a = $('#' + id, page); if (a) a.onclick = e => { e.preventDefault(); platAll = true; platformView(); }; };
// message translation (0248/0249/0250): the month's characters against the allowance (free F0: 2,000,000) and what the
// phrasebook and the companies' earlier translations answered inside Waad (not counted by Microsoft); a warning from 80%,
// red at 95% and when the allowance is used up (then messages show as written until the next month or a paid plan)
function trUsageCard(u) {
  if (!u) return '';
  const pct = u.limit ? Math.min(100, Math.round(u.chars * 100 / u.limit)) : 0, lv = pct >= 95 ? 'bad' : pct >= 80 ? 'wait' : 'ok';
  const msg = pct >= 100 ? 'انتهى حد الترجمة لهذا الشهر: تظهر الرسائل كما كُتبت حتى بداية الشهر القادم أو ترقية الخطة في Azure'
    : pct >= 80 ? 'اقتربت من حد الترجمة لهذا الشهر: رقِّ خطة Translator في Azure قبل أن يكتمل' : '';
  return `<div class="card" style="margin-bottom:14px"><div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:6px"><b>${esc(tr('ترجمة الرسائل هذا الشهر'))}</b>
      <span class="badge ${lv}"><span class="num">${pct}%</span></span></div>
    <div style="height:8px;border-radius:4px;background:var(--line);margin:8px 0;overflow:hidden"><div style="height:100%;width:${pct}%;background:var(--${lv === 'ok' ? 'brand-blue,#217FE1' : lv === 'wait' ? 'warn,#d98c00' : 'bad,#c0392b'})"></div></div>
    <div class="small muted"><span class="num">${Number(u.chars).toLocaleString('en-US')}</span> / <span class="num">${Number(u.limit).toLocaleString('en-US')}</span> ${esc(tr('حرف'))}${u.saved ? ` · ${esc(tr('وفّر القاموس'))} <span class="num">${Number(u.saved).toLocaleString('en-US')}</span> ${esc(tr('حرف'))}` : ''} · ${esc(tr('باقي على نهاية الشهر'))} ${esc(arCount(u.days_left, 'يوم'))}
      · <a href="#" id="trlim">${esc(tr('تغيير الحد'))}</a></div>${msg ? `<div class="note ${lv === 'bad' ? 'err' : ''}" style="margin-top:8px">${esc(tr(msg))}</div>` : ''}</div>`;
}
document.addEventListener('click', e => { if (!e.target || e.target.id !== 'trlim') return; e.preventDefault();
  modal(tr('حد الترجمة الشهري'), `<p class="small muted">${esc(tr('عدد الأحرف المسموح شهريا في خطة Translator عندك في Azure. المجانية F0: 2,000,000.'))}</p>${field('الحد', inp('n', '', 'type="number" min="1000" step="1000" required'))}`,
    { onOk: async f => { await db.rpc('platform_tr_limit_set', { p_chars: +f.n }); toast(tr('تم الحفظ')); platformView(); } }); });
PV.companies = async page => {
  const [all, st, tu, pk] = await Promise.all([db.rpc('platform_companies'), db.rpc('platform_get_settings'), db.rpc('platform_tr_usage').catch(() => null), db.rpc('platform_contracts_current').catch(() => [])]);
  const rows = all.filter(c => !c.sandbox_of), copies = all.filter(c => c.sandbox_of);   // 0376: a training copy is not a company that subscribed
  const kOf = new Map(pk.map(k => [k.company_id, k]));   // 0300: the current paper contract of each company
  const live = rows.filter(c => subState(c)[1] !== 'bad'), q = (LS.get('waad.platq') || '').toLowerCase();
  const BUCKET = { all: ['الكل', () => true], pending: ['بانتظار القبول', c => c.status === 'pending'], trial: ['تجربة', c => c.status === 'trial' && subState(c)[1] !== 'bad'],
    active: ['مشتركة', c => c.status === 'active' && subState(c)[1] !== 'bad'], ended: ['منتهية', c => subState(c)[1] === 'bad' && c.status !== 'suspended'], suspended: ['موقوفة', c => c.status === 'suspended'], ...(copies.length ? { copies: ['نسخ التدريب', c => !!c.sandbox_of] } : {}) }, inB = k => (k === 'copies' ? copies : rows).filter(BUCKET[k][1]);
  const fk = BUCKET[LS.get('waad.platf')] ? LS.get('waad.platf') : 'all';
  const found = inB(fk).filter(c => arHit([c.name, c.owner_email, c.plan], q));
  const shown = platAll ? found : found.slice(0, PCAP);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('المنشآت والاشتراكات'))}</h1><div class="muted">${esc(tr('بيانات الاشتراك فقط، لا تظهر هنا بيانات المنشآت نفسها.'))}</div></div></div>
    ${trUsageCard(tu)}
    ${pcEndingNote(pk, rows)}
    ${rows.some(c => c.status === 'pending') ? `<div class="note">${esc(tr('طلبات تنتظر قبولك'))}: <b class="num">${rows.filter(c => c.status === 'pending').length}</b> · ${esc(tr('اضغط على المنشأة لقبولها كتجربة أو اشتراك.'))}</div>` : ''}
    <div class="grid" style="margin-bottom:14px">${pkpi('المنشآت', rows.length)}${pkpi('بانتظار القبول', rows.filter(c => c.status === 'pending').length)}${pkpi('مفعّلة', rows.filter(c => c.status === 'active').length)}
      ${pkpi('تجربة', rows.filter(c => c.status === 'trial' && subState(c)[1] !== 'bad').length)}${pkpi('مغلقة (موقوفة أو انتهت تجربتها)', rows.length - live.length)}
      ${pkpi('المستخدمون', rows.reduce((a, c) => a + (c.users || 0), 0))}</div>
    <div class="ptabs pfil" role="tablist">${Object.entries(BUCKET).map(([k, [t, f]]) => `<a href="#" data-f="${k}"${k === fk ? ' aria-current="page"' : ''}>${esc(tr(t))} <span class="num">${inB(k).length}</span></a>`).join('')}</div>
    <div class="row" style="margin-bottom:10px;gap:8px;flex-wrap:wrap"><input id="pq" type="search" placeholder="${esc(tr('بحث بالاسم أو البريد أو الباقة'))}" value="${esc(q)}" style="max-width:320px">
      <div class="sp"></div><button type="button" class="btn sm" id="pxlog">${esc(tr('سجل التصدير'))}</button><button type="button" class="btn sm" id="pdlog">${esc(tr('سجل المنشآت المحذوفة'))}</button><button type="button" class="btn sm" data-copymail="${esc([...new Set(shown.map(c => c.owner_email).filter(Boolean))].join(', '))}">${esc(tr('نسخ إيميلات المنشآت الظاهرة'))}</button></div>
    ${tbl([{ t: 'المنشأة', h: c => esc(uN(c.name)) + (c.group_name ? ` <span class="badge info" title="${esc(tr('مجموعة المنشآت'))}">${esc(c.group_name)}</span>` : '') + `<div class="small muted" dir="ltr">${esc(c.owner_email || '—')}${c.owner_phone ? ' · <span class="num">' + esc(c.owner_phone) + '</span>' : ''}</div>` }, { t: 'الباقة', h: c => esc(c.plan === 'trial' ? tr('تجربة') : c.plan) },
      { t: 'يستخدم', h: c => { const u = c.usage || {}; return `${esc(tr('الموظفون'))}: <span class="num">${u.employees || 0}${c.max_employees ? ' / ' + c.max_employees : ''}</span><div class="small muted">${(u.modules || []).map(m => esc(tr(MODULES[m] || m))).join('، ') || '—'}</div>`; } },
      { t: 'الحالة', h: c => { const [t, k] = subState(c), ct = kOf.get(c.company_id); return `<span class="badge ${k}">${esc(tr(t))}</span>` + (ct ? `<div class="small muted">${esc(tr('العقد'))} <span class="num" dir="auto">${esc(ct.contract_no)}</span>${ct.ends_on ? ' · <span class="num">' + esc(ct.ends_on) + '</span>' : ''}</div>` : ` <span class="badge warn">${esc(tr('لا يوجد عقد مسجل'))}</span>`); } },
      { t: 'ينتهي', h: c => { const e = subEnd(c), n = daysLeft(e); return e ? `<span class="num">${esc(e)}</span>` + (n >= 0 ? `<div class="small muted">${esc(tr('باقي'))} ${esc(arCount(n, 'يوم'))}</div>` : '') : '—'; } },
      { t: 'آخر دخول', h: c => (c.last_sign_in ? `<span class="num">${esc(saT(c.last_sign_in).slice(0, 10))}</span>` : '—') + `<div class="small muted">${esc(tr('المستخدمون'))} <span class="num">${c.users}${c.max_users ? ' / ' + c.max_users : ''}</span></div>` }, { t: '', h: c => `<div class="row" style="gap:4px;flex-wrap:nowrap">${quickBtns(c)}</div>` }], shown, { empty: 'لا توجد منشآت', cards: true, onRow: true })}${capNote(found.length, 'pall')}
    <div class="card" style="margin-top:16px"><h2>${esc(tr('إعدادات المنشآت الجديدة'))}</h2>
      <form id="psf" class="fg">${field('الأقسام المفتوحة عند التسجيل', modChecks(st.default_modules), 'wide')}
      ${field('مدة التجربة بالأيام', inp('days', st.default_trial_days || 14, 'type="number" min="1" max="365" required'))}
      <label class="row small wide" style="gap:6px"><input type="checkbox" name="approval" ${st.require_approval !== false ? 'checked' : ''} style="width:auto"> ${esc(tr('المنشآت الجديدة تنتظر قبولي قبل ما تبدأ'))}</label>
      <div class="wide"><div id="pserr"></div><button class="btn pri" id="psb">${esc(tr('حفظ'))}</button></div></form></div>`;
  $('#pq', page).oninput = e => { LS.set('waad.platq', e.target.value); clearTimeout(platformView.t); platformView.t = setTimeout(platformView, 400); };
  bindRows(page, shown, c => { location.hash = '#/company/' + c.company_id; }); bindCopy(page); bindQuick(page, shown, st);
  capBind(page, 'pall');
  $('#pdlog', page).onclick = deletionsLog; $('#pxlog', page).onclick = exportsLog;
  $$('[data-f]', page).forEach(a => a.onclick = e => { e.preventDefault(); LS.set('waad.platf', a.dataset.f); platformView(); });
  $('#psf', page).onsubmit = async e => { e.preventDefault(); const f = e.target;
    try { await busy($('#psb', page), async () => { await db.rpc('platform_set_settings', { p_modules: pickMods(f), p_trial_days: +f.days.value || 14, p_require_approval: f.approval.checked }); toast(tr('تم الحفظ')); }); }
    catch (er) { showErr($('#pserr', page), er); } };
};
const modChecks = (sel, prefix = 'm') => `<div class="row" style="gap:14px;flex-wrap:wrap">${Object.entries(MODULES).map(([k, t]) =>
  `<label class="row" style="gap:6px"><input type="checkbox" name="${prefix}_${k}" ${(sel || []).includes(k) ? 'checked' : ''} style="width:auto"> ${esc(tr(t))}</label>`).join('')}</div>`;
const pickMods = (f, prefix = 'm') => Object.keys(MODULES).filter(k => f.elements[prefix + '_' + k] && f.elements[prefix + '_' + k].checked);
const GATE_T = 'الاشتراك يُفعّل بعد الباقة والعقد والدفعة وتاريخ النهاية. سجّل العقد ثم الدفعة فيتفعّل وحده.';
function subForm(c) {
  modal(tr('اشتراك') + ': ' + uN(c.name), `<div class="fg">${field('الباقة', `<input value="${esc(c.plan === 'trial' ? tr('تجربة') : c.plan)}" disabled><div class="small muted">${esc(tr(c.status === 'active' ? 'لتغيير الباقة وسعرها استخدم زر «تغيير الباقة» في صفحة المنشأة.' : 'تُختار الباقة عند تسجيل الدفعة أو عند القبول.'))}</div>`)}
      ${field('الحالة', `<select name="status">${Object.entries(SUB_ST).map(([k, [t]]) => opt(k, tr(t), c.status)).join('')}</select>`)}
      ${field('الأقسام المفتوحة', modChecks(c.modules), 'wide')}
      ${field('المدة بالأيام من اليوم', '<input name="days" type="number" min="1" max="3660" placeholder="30">')}
      ${field('أو تاريخ النهاية (فارغ = بدون نهاية)', `<input type="date" name="ends" value="${esc((c.status === 'trial' ? c.trial_ends : c.status === 'active' ? c.sub_ends : '') || '')}">`)}
      ${field('الحد الأعلى للمستخدمين (فارغ = بدون حد)', inp('max_users', c.max_users, 'type="number" min="1"'))}
      ${field('الحد الأعلى للموظفين (فارغ = بدون حد)', inp('max_employees', c.max_employees, 'type="number" min="1"'))}
      ${field('ملاحظة داخلية', inp('note', c.note), 'wide')}${whyField(c.status !== 'active' && S.pme && S.pme.super)}</div>
    ${c.status === 'active' ? '' : `<p class="note small">${esc(tr(GATE_T))}</p>`}
    <div class="card" style="margin-top:12px;padding:10px 12px"><b>${esc(tr('التواصل مع المالك'))}</b> <span class="small muted" dir="ltr">${esc(c.owner_email || '')}</span>
      <div class="row" style="gap:8px;flex-wrap:wrap;margin-top:8px">${mailBtns(c.owner_email, 'وعد: ' + c.name)}</div></div>
    <p class="muted small">${esc(tr('التغيير يظهر في سجل التدقيق الخاص بالمنشأة. إغلاق قسم لا يحذف بياناته، تعود عند فتحه.'))}</p>`, {
    wide: true, onOk: async (f, d) => {
      const mods = pickMods($('#mform', d) || d.querySelector('form'));
      if (!mods.length) throw new Error('اختر قسما واحدا على الأقل');
      const ends = f.days ? dayAgo(-(+f.days)) : f.ends || null;
      await db.rpc('platform_set_subscription', { p_company: c.company_id, p_plan: c.plan, p_modules: mods, p_status: f.status,
        p_trial_ends: f.status === 'trial' ? ends : null, p_max_users: f.max_users ? +f.max_users : null, p_note: f.note || null, p_sub_ends: f.status === 'active' ? ends : null, p_max_employees: f.max_employees ? +f.max_employees : null, p_reason: f.reason || null });
      toast(tr('تم الحفظ')); platformView();
    } });
  bindCopy($('#dlg'));
}

// accept a company that is waiting: as a trial or a subscription, for a number of days; the paper contract (0300) can be recorded here
// or later (approval works without it)
function approveForm(c, st) {
  const d = modal(tr('قبول المنشأة') + ': ' + uN(c.name), `<p class="muted small" style="margin-top:0" dir="ltr">${esc(c.owner_email || '')} · <span class="num">${esc(saT(c.created_at).slice(0, 10))}</span></p>
    <div class="fg">${field('القبول كـ', `<select name="status">${opt('trial', tr('تجربة'), 'trial')}${opt('active', tr('اشتراك'), '')}</select>`)}
      ${field('المدة بالأيام', `<input name="days" type="number" min="1" max="3660" required value="${esc(st && st.default_trial_days || 14)}">`)}
      <div id="apl">${field('الباقة (مطلوبة للاشتراك)', `<select name="plan"><option value="">—</option></select>`)}</div>${whyField(S.pme && S.pme.super)}</div>
    <p class="note small">${esc(tr(GATE_T))}</p>
    <div class="card" style="margin-top:12px;padding:10px 12px"><b>${esc(tr('العقد الورقي'))}</b> <span class="small muted">${esc(tr('اختياري للتجربة، ولازم قبل تفعيل الاشتراك'))}</span>
      ${pcFields(null)}</div>
    <div class="card" style="margin-top:12px;padding:10px 12px"><b>${esc(tr('التواصل مع المالك'))}</b>
      <div class="row" style="gap:8px;flex-wrap:wrap;margin-top:8px">${mailBtns(c.owner_email, 'وعد: ' + c.name)}</div></div>`, {
    ok: 'قبول', wide: true, onOk: async f => {
      if (f.contract_no) await pcSave(c, null, f, d);   // the contract first: if it is refused nothing is approved yet
      if (f.status === 'active' && !f.plan) throw new Error(tr('اختر الباقة قبل قبول الاشتراك'));   // 0309: without one every department opened
      await db.rpc('platform_approve', { p_company: c.company_id, p_status: f.status, p_days: f.days ? +f.days : null, p_plan: f.plan || null, p_reason: f.reason || null });
      toast(tr('تم القبول')); platformView();
    } });
  bindCopy(d);
  d.querySelector('[name=status]').onchange = e => { d.querySelector('[name=days]').value = e.target.value === 'trial' ? (st && st.default_trial_days || 14) : 30; };
  db.rpc('platform_plans_list').then(pl => { const s = d.querySelector('[name=plan]'); if (s) s.innerHTML = `<option value="">—</option>` + (pl || []).filter(x => x.active !== false && !x.legacy).map(x => opt(x.id, uN(x.name))).join(''); }).catch(() => {});
  d.querySelector('[name=ends_on]').onchange = e => { const n = daysLeft(e.target.value); if (n > 0) d.querySelector('[name=days]').value = n + 1; };   // the subscription follows the contract
}

/* ---------- 0300 paper contracts: number, signing date, start and end (or months), the signed scan. A renewal is a new row. ---------- */
const pcFields = k => `<div class="fg" style="margin-top:8px">${field('رقم العقد', inp('contract_no', k && k.contract_no, 'maxlength="60" dir="auto"'))}
    ${field('نوع العقد', `<select name="ckind">${opt('subscription', tr('اشتراك'), k ? k.kind : 'subscription')}${opt('trial', tr('تجربة'), k && k.kind)}</select>`)}
    ${field('تاريخ التوقيع', `<input type="date" name="signed_on" max="${today()}" value="${esc(k && k.signed_on || today())}">`)}
    ${field('بداية العقد', `<input type="date" name="starts_on" value="${esc(k && k.starts_on || today())}">`)}
    ${field('نهاية العقد', `<input type="date" name="ends_on" value="${esc(k && k.ends_on || '')}">`)}
    ${field('أو المدة بالأشهر', '<input type="number" name="months" min="1" max="120" placeholder="12">')}
    ${field('صورة العقد الموقّع (PDF أو صورة، حتى 10 ميجابايت)', '<input type="file" name="scan" accept="application/pdf,image/jpeg,image/png,image/webp">', 'wide')}
    ${field('ملاحظة', inp('cnote', k && k.note, 'maxlength="500"'), 'wide')}</div>`;
async function pcSave(c, k, f, d) {
  const sc = d.querySelector('[name=scan]'), file = sc && sc.files[0];
  if (file && file.size > 10 * 1048576) throw new Error(tr('الملف أكبر من 10 ميجابايت'));
  if (file && !/^(application\/pdf|image\/(jpeg|png|webp))$/i.test(file.type)) throw new Error(tr('المرفق صورة أو PDF فقط') + ': ' + file.name);
  const id = await db.rpc('platform_contract_save', { p_id: k ? k.id : null, p_company: c.company_id, p_no: f.contract_no, p_kind: f.ckind || 'subscription', p_signed: f.signed_on || null,
    p_start: f.starts_on || null, p_end: f.ends_on || null, p_months: f.months ? +f.months : null, p_note: f.cnote || null });
  if (file) { const fid = await db.rpc('platform_contract_file_add', { p_contract: id, p_name: file.name, p_mime: file.type, p_data: await blobB64(file) }); fileMove('platform_contract_files', fid); }
  return id;
}
function contractForm(c, k, renew) {
  const d = modal((k && !renew ? tr('تعديل العقد') : renew ? tr('تجديد العقد') : tr('تسجيل عقد')) + ': ' + uN(c.name),
    (renew ? `<p class="muted small" style="margin-top:0">${esc(tr('التجديد عقد جديد، ويبقى العقد السابق في السجل.'))}</p>` : '') + pcFields(renew ? null : k), {
    wide: true, onOk: async f => { if (!f.contract_no) throw new Error(tr('اكتب رقم العقد')); await pcSave(c, renew ? null : k, f, d); toast(tr('تم الحفظ')); platformView(); } });
}
// the company page's card: every contract, newest first, with its scans
async function contractsCard(box, c) {
  const ks = await db.rpc('platform_contracts_of', { p_company: c.company_id }).catch(() => []);
  const t0 = today(), cur = ks[0];
  box.innerHTML = `<h2>${esc(tr('العقد الورقي'))} ${cur ? (cur.ends_on && cur.ends_on < t0 ? `<span class="badge bad">${esc(tr('انتهى العقد'))}</span>` : cur.ends_on && daysLeft(cur.ends_on) <= 30 ? `<span class="badge wait">${esc(tr('ينتهي خلال 30 يوما'))}</span>` : `<span class="badge ok">${esc(tr('ساري'))}</span>`) : `<span class="badge warn">${esc(tr('لا يوجد عقد مسجل'))}</span>`}</h2>
    ${tbl([{ t: 'رقم العقد', h: k => `<b class="num" dir="auto">${esc(k.contract_no)}</b>` + (k.note ? `<div class="small muted" data-nt>${esc(k.note)}</div>` : '') },
      { t: 'النوع', h: k => esc(tr(k.kind === 'trial' ? 'تجربة' : 'اشتراك')) },
      { t: 'التوقيع', h: k => k.signed_on ? `<span class="num">${esc(k.signed_on)}</span>` : '—' },
      { t: 'المدة', h: k => `<span class="num">${esc(k.starts_on)}</span> ← ${k.ends_on ? `<span class="num">${esc(k.ends_on)}</span>` : esc(tr('بدون نهاية'))}` },
      { t: 'الصورة الموقّعة', h: k => k.files.length ? k.files.map(x => `<a href="#" data-pcf="${esc(x.id)}">${esc(x.file_name)}</a>`).join('<br>') : `<span class="small muted">${esc(tr('لم تُرفع'))}</span>` },
      { t: '', h: k => pcan('subs') ? `<a href="#" data-pce="${esc(k.id)}">${esc(tr('تعديل'))}</a>` : '' }], ks, { empty: 'لا يوجد عقد مسجل' })}
    ${pcan('subs') ? `<div class="row" style="gap:6px;margin-top:8px"><button type="button" class="btn sm pri" id="pcadd">${esc(tr(cur ? 'تجديد العقد (عقد جديد)' : 'تسجيل عقد'))}</button></div>` : ''}`;
  if ($('#pcadd', box)) $('#pcadd', box).onclick = () => contractForm(c, cur, !!cur);
  $$('[data-pce]', box).forEach(a => a.onclick = ev => { ev.preventDefault(); contractForm(c, ks.find(k => k.id === a.dataset.pce), false); });
  $$('[data-pcf]', box).forEach(a => a.onclick = async ev => { ev.preventDefault();
    try { const f = await fileBytes('platform_contract_files', a.dataset.pcf); const u = URL.createObjectURL(new Blob([f.u], { type: f.mime || 'application/octet-stream' }));
      if (!window.open(u, '_blank', 'noopener')) anSave(new Blob([f.u], { type: f.mime }), f.name || 'contract'); setTimeout(() => URL.revokeObjectURL(u), 60000); } catch (e) { toast(e.message); } });
}

/* ---------- system numbers (from the same subscription metadata) ---------- */
// how many companies per value (city, size, activity, source), largest first
const CITY_AR = { riyadh: 'الرياض', jeddah: 'جدة', jedda: 'جدة', makkah: 'مكة المكرمة', mecca: 'مكة المكرمة', 'مكة': 'مكة المكرمة', madinah: 'المدينة المنورة', medina: 'المدينة المنورة', 'المدينة': 'المدينة المنورة', dammam: 'الدمام', khobar: 'الخبر', 'al khobar': 'الخبر', 'al-khobar': 'الخبر', dhahran: 'الظهران', jubail: 'الجبيل', taif: 'الطائف', tabuk: 'تبوك', abha: 'أبها', buraydah: 'بريدة', buraidah: 'بريدة', hail: 'حائل', jazan: 'جازان', najran: 'نجران', yanbu: 'ينبع', 'al ahsa': 'الأحساء', hofuf: 'الأحساء' };
function countBy(rows, key, names) {
  const m = {}; rows.forEach(c => { let k = String(c[key] || '').trim(); if (key === 'city') k = CITY_AR[k.toLowerCase()] || k; m[k] = (m[k] || 0) + 1; });
  return Object.entries(m).sort((a, b) => b[1] - a[1]).map(([k, n]) => [k ? tr(names ? names[k] || k : k) : tr('غير محدد'), n]);
}
const countCard = (title, list) => `<div class="card"><h2>${esc(tr(title))}</h2>${tbl([{ t: '', h: ([k]) => esc(k) }, { t: 'المنشآت', r: 1, h: ([, n]) => n }], list, { empty: 'لا توجد بيانات' })}</div>`;
/* each company's use in counts and dates only (0183): who may leave, who needs a call */
// reference companies (0209): the owners who agreed to a call, a story or their name on the site; counts only
PV.references = async page => {
  const rows = await db.rpc('platform_references'), IND = { realestate: 'عقار', transport: 'نقل وخدمات لوجستية', hospitality: 'ضيافة وسياحة', nonprofit: 'قطاع غير ربحي', trade: 'تجارة', contracting: 'مقاولات', services: 'خدمات', food: 'مطاعم وأغذية', industry: 'صناعة', health: 'صحة', education: 'تعليم وتدريب', tech: 'تقنية', other: 'أخرى' };
  const yes = (b, t) => b ? `<span class="badge ok">${esc(tr(t))}</span>` : '';
  page.innerHTML = `<h1>${esc(tr('المنشآت المرجعية'))}</h1><p class="muted small">${esc(tr('مالكون وافقوا من إعدادات منشآتهم على اتصال من عميل محتمل أو قصة أو ذكر الاسم. اختر لكل عميل منشأة بحجمه ونشاطه. الأعداد فقط، دون أي بيانات من المنشأة.'))}</p>
    <div class="card">${tbl([{ t: 'المنشأة', h: r => `<a href="#/company/${r.id}">${esc(uN(r.name))}</a><div class="small muted">${esc([IND[r.industry] ? tr(IND[r.industry]) : '', r.city || '', r.size ? r.size + ' ' + tr('موظف') : ''].filter(Boolean).join(' · '))}</div>` },
      { t: 'الباقة', h: r => esc(r.plan || tr(r.status === 'trial' ? 'تجربة' : '')) }, { t: 'على وعد', r: 1, h: r => `<span class="num">${r.months}</span> ${esc(tr('شهر'))}` },
      { t: 'الموظفون', r: 1, h: r => `<span class="num">${r.employees}</span>` }, { t: 'مسيرات الرواتب', r: 1, h: r => `<span class="num">${r.payrolls}</span>` },
      { t: 'وافق على', h: r => yes(r.call, 'اتصال') + ' ' + yes(r.story, 'قصة') + ' ' + yes(r.logo, 'الاسم في الموقع') },
      { t: 'للتواصل', h: r => r.contact ? `<span dir="auto">${esc(uT(r.contact))}</span>` : '—' }, { t: 'منذ', h: r => `<span class="num">${esc(r.since || '')}</span>` }], rows, { empty: 'لم توافق أي منشأة بعد' })}</div>`;
};
// 0239: partner law firms. The team approves firms and sees request COUNTS per firm (for the firm's account), never a request.
const LF_DUP = { license: 'الترخيص', phone: 'الجوال', cr: 'السجل التجاري' };
// 0380: accounting and audit offices are the same list with kind 'acct': the same applications, checks by hand, set-up link and code; the team sees counts
const LF_OFFER = { books: 'مسك الدفاتر', audit: 'مراجعة الحسابات' };
PV.acctoffices = page => PV.lawfirms(page, 'acct');
PV.lawfirms = async (page, kind) => {
  const A = kind === 'acct', offers = f => (f.offers || []).map(k => tr(LF_OFFER[k])).join('، ');
  const x = await db.rpc('platform_law_firms'); x.firms = x.firms.filter(f => (f.kind === 'acct') === A); const apps = x.applications.filter(a => a.status === 'new' && (a.kind === 'acct') === A);
  // 0273: the «I am not a robot» switch (Cloudflare Turnstile). The function «lawfirm» says whether it has its secret (never the secret)
  const capOn = pcan('subs') ? await db.rpc('platform_lawfirm_captcha').catch(() => null) : null;
  const capReady = capOn === null ? null : await fetch(CFG.url + '/functions/v1/lawfirm', { headers: { apikey: CFG.key } }).then(r => r.ok ? r.json() : {}).then(j => j.ready === true ? 1 : 0).catch(() => -1);
  const form = (f, a) => modal(tr(f ? 'تعديل مكتب' : A ? 'مكتب محاسبة ومراجعة جديد' : 'مكتب شريك جديد'), `<div class="fg">${field('اسم المكتب', inp('name', f ? f.name : a ? a.name : '', 'maxlength="200" required'))}${field('الاسم بالإنجليزي', inp('name_en', f ? f.name_en || '' : '', 'maxlength="200" dir="ltr"'))}
      ${field('رقم الترخيص', inp('license_no', f ? f.license_no : a ? a.license_no : '', 'maxlength="60" required dir="ltr"'))}${field('المدينة', inp('city', f ? f.city || '' : a ? a.city || '' : '', 'maxlength="80"'))}
      ${A ? field('يقدم', `<div class="row" style="gap:14px;flex-wrap:wrap">${Object.entries(LF_OFFER).map(([k, t]) => `<label class="row small" style="gap:6px"><input type="checkbox" name="of_${k}" value="1" style="width:auto" ${((f || a || {}).offers || []).includes(k) ? 'checked' : ''}> ${esc(tr(t))}</label>`).join('')}</div>`, 'wide') + field('ما يشمله الترخيص كما هو مكتوب فيه', inp('scope', (f || a || {}).license_scope || '', 'maxlength="400" required'), 'wide') : ''}
      ${field(A ? 'مجالات خبرة المكتب مفصولة بفواصل' : 'تخصصات المكتب مفصولة بفواصل', inp('sp', ((f || a || {}).specialties || []).join('، '), 'maxlength="400"'), 'wide')}${field('نبذة عن المكتب', `<textarea name="about" rows="3" maxlength="1500">${esc(f ? f.about || '' : a ? a.note || '' : '')}</textarea>`, 'wide')}
      ${field('بريد استقبال الطلبات', inp('email', f ? f.email : a ? a.email : '', 'type="email" maxlength="200" required dir="ltr"'))}${field('الجوال', inp('phone', f ? f.phone || '' : a ? a.phone : '', 'maxlength="30" dir="ltr"'))}
      ${field('الموقع', inp('website', f ? f.website || '' : '', 'maxlength="200" dir="ltr"'))}${field('الحالة', `<select name="active">${opt('true', tr('ظاهر للمنشآت'), String(f ? f.active : true))}${opt('false', tr('موقوف'), String(f ? f.active : true))}</select>`)}</div>
      <p class="small muted">${esc(tr(A ? 'تحقق شخص من الفريق من الترخيص في موقع الهيئة السعودية للمراجعين والمحاسبين قبل القبول.' : 'تحقق من الترخيص في الهيئة السعودية للمحامين قبل القبول.'))} ${f ? `<b>${esc(tr('تغيير البريد يوقف اطلاع المكتب على كل منشأة حتى توافق من جديد.'))}</b>` : ''} ${f ? '' : esc(tr('عند الحفظ يصل المكتب بريد برمز المكتب ورابط إعداد حساب مديره.'))}</p>`,
    { wide: true, onOk: async v => { await db.rpc('platform_law_firm_save', { p: { kind: A ? 'acct' : 'law', offers: Object.keys(LF_OFFER).filter(k => v['of_' + k]), license_scope: v.scope, id: f ? f.id : null, application_id: a ? a.id : null, name: v.name, name_en: v.name_en, license_no: v.license_no, city: v.city,
        specialties: v.sp.split(/[،,]/).map(z => z.trim()).filter(Boolean), about: v.about, email: v.email, phone: v.phone, website: v.website, active: v.active === 'true' } }); toast(tr('تم الحفظ')); platformView(); } });
  page.innerHTML = `<div class="row" style="justify-content:space-between;align-items:center"><h1>${esc(tr(A ? 'مكاتب المحاسبة والمراجعة' : 'مكاتب المحاماة الشريكة'))}</h1>${pcan('subs') ? `<button class="btn pri" id="lfnew">${esc(tr('+ مكتب شريك'))}</button>` : ''}</div>
    <p class="muted small">${esc(tr(A ? 'وعد منصة ربط: المنشأة تختار المكتب وتوافق على ما يطلع عليه. تظهر هنا أعداد فقط، ولا يعرف الفريق المنشآت ولا يطلع على بياناتها.' : 'وعد منصة ربط: المنشأة تختار المكتب وتراسله داخل النظام، والمكتب يرد برابط خاص يصله بالبريد. تظهر هنا أعداد الطلبات فقط، ولا يطّلع الفريق على محتواها.'))}</p>
    ${capOn === null || A ? '' : `<div class="card"><div class="row" style="justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap"><h2 style="margin:0">${esc(tr('التحقق من الروبوت في طلبات الانضمام'))}
        <span class="badge ${capOn ? 'ok' : ''}">${esc(tr(capOn ? 'مفعّل' : 'غير مفعّل'))}</span></h2><button class="btn sm ${capOn ? '' : 'pri'}" id="lfcap">${esc(tr(capOn ? 'إيقاف' : 'تشغيل'))}</button></div>
      <p class="small muted" style="margin:6px 0 0">${esc(tr('عند التشغيل يغلق الإرسال المباشر ولا يصل إلا طلب اجتاز التحقق'))}. ${esc(tr('شغله بعد وضع المفتاح العام في الموقع والمفتاح السري في الخادم'))}.
        <span class="badge ${capReady === 1 ? 'ok' : 'bad'}">${esc(tr(capReady === 1 ? 'الخادم جاهز' : capReady === 0 ? 'ينقص الخادم المفتاح السري' : 'تعذر الوصول إلى الخادم'))}</span></p></div>`}
    ${apps.length ? `<div class="card"><div class="row" style="justify-content:space-between;align-items:center"><h2>${esc(tr('طلبات الانضمام'))} <span class="badge wait num">${apps.length}</span></h2>${pcan('subs') && apps.some(a => !a.verified_at) ? `<button class="btn sm danger" id="lfspam">${esc(tr('رفض غير المتحقق منها كمزعج'))}</button>` : ''}</div>${tbl([{ t: 'المكتب', h: a => `<b>${esc(uN(a.name))}</b><div class="small muted">${esc(a.city || '')} · ${esc(A ? offers(a) : (a.specialties || []).join('، '))}</div>` },
      { t: 'رقم الترخيص', h: a => `<span class="num" dir="ltr">${esc(a.license_no)}</span>` }, { t: 'للتواصل', h: a => `${esc(uT(a.contact_name))}<div class="small" dir="ltr">${esc(a.email)} · ${esc(a.phone)}</div>` },
      { t: 'التاريخ', h: a => `<span class="num">${esc(saT(a.created_at).slice(0, 10))}</span>` },
      { t: 'حالة التحقق', h: a => (a.verified_at ? `<span class="badge ok">${esc(tr('تم التحقق'))}</span>` : `<span class="badge wait">${esc(tr('بانتظار التحقق'))}</span>`)
          + ((a.dups || []).length ? ` <span class="badge bad">${esc(tr('مكرر مع طلب آخر'))}: ${esc((a.dups || []).map(k => tr(LF_DUP[k] || k)).join('، '))}</span>` : '') },
      { t: '', h: a => pcan('subs') ? `<button class="btn sm pri" data-lfv="${a.id}">${esc(tr('التفاصيل والتحقق'))}</button> <button class="btn sm danger" data-lfr="${a.id}">${esc(tr('رفض'))}</button>` : '' }], apps)}</div>` : ''}
    <div class="card">${tbl([{ t: 'المكتب', h: f => `<b>${esc(uN(f.name))}</b><div class="small muted">${esc(f.city || '')} · ${esc(A ? offers(f) : (f.specialties || []).join('، '))}</div>` }, { t: 'رقم الترخيص', h: f => `<span class="num" dir="ltr">${esc(f.license_no)}</span>` },
      { t: 'رمز المكتب', h: f => `<b class="num" dir="ltr">${esc(f.code)}</b>` }, { t: 'حسابات البوابة', r: 1, h: f => f.users ? `<span class="num">${f.users}</span>` : `<span class="badge wait">${esc(tr(f.invited ? 'دُعي، لم يُنشئ حسابا' : 'لم يُدعَ'))}</span>` },
      ...(A ? [{ t: 'منشآت نشطة', r: 1, h: f => `<span class="num">${f.clients}</span>` }, { t: 'طلبات بانتظاره', r: 1, h: f => `<span class="num">${f.asked}</span>` }, { t: 'مسك الدفاتر', r: 1, h: f => `<span class="num">${f.books_n}</span>` }, { t: 'مراجعة', r: 1, h: f => `<span class="num">${f.audit_n}</span>` }] : [{ t: 'الطلبات', r: 1, h: f => `<span class="num">${f.requests}</span>` }, { t: 'هذا الشهر', r: 1, h: f => `<span class="num">${f.month}</span>` }, { t: 'قبلها المكتب', r: 1, h: f => `<span class="num">${f.accepted}</span>` },
      { t: 'التقييم', h: f => f.rating ? `★ <span class="num">${f.rating}</span>` : '—' }]), { t: 'الحالة', h: f => `<span class="badge ${f.active ? 'ok' : ''}">${esc(tr(f.active ? 'ظاهر' : 'موقوف'))}</span>` },
      { t: '', h: f => pcan('subs') && f.active ? `<button class="btn sm" data-lfi="${f.id}">${esc(tr('إرسال رابط الإعداد'))}</button>` : '' }],
      x.firms, { onRow: pcan('subs'), empty: 'لا توجد مكاتب شريكة بعد' })}</div>`;
  if ($('#lfnew', page)) $('#lfnew', page).onclick = () => form(null, null);
  if ($('#lfcap', page)) $('#lfcap', page).onclick = () => { if (!capOn && capReady !== 1) return toast(tr('ينقص الخادم المفتاح السري'));
    busy($('#lfcap', page), async () => { await db.rpc('platform_lawfirm_captcha_set', { p_on: !capOn }); toast(tr('تم الحفظ')); platformView(); }); };
  if (pcan('subs')) bindRows(page, x.firms, f => form(f, null));
  // 0243: the application in full, the verification checklist, and approval once every step is done
  const FT = A ? { individual: 'مكتب فردي', professional_company: 'شركة مهنية', foreign: 'مكتب أجنبي مرخص' } : { individual: 'مكتب محاماة فردي', professional_company: 'شركة محاماة مهنية', foreign: 'مكتب محاماة أجنبي مرخص' };
  const RL = { owner: 'مالك المكتب', partner: 'شريك في المكتب', manager: 'مدير المكتب', lawyer: 'محام في المكتب', accountant: 'محاسب في المكتب' };
  const CK = A ? [['firm_license', 'رأيت ترخيص المكتب ساريا في موقع الهيئة السعودية للمراجعين والمحاسبين'], ['scope', 'الترخيص يشمل ما يقدمه المكتب (مسك الدفاتر أو مراجعة الحسابات)'], ['cr', 'تحققت من سجل الشركة المهنية'], ['call', 'اتصلت بالمكتب وتأكدت من البيانات']] : [['applicant_license', 'تحققت من رخصة المحاماة لمقدم الطلب'], ['firm_license', 'تحققت من ترخيص المكتب'], ['cr', 'تحققت من سجل الشركة المهنية'], ['call', 'اتصلت بالمكتب وتأكدت من البيانات']];
  $$('[data-lfv]', page).forEach(b => b.onclick = () => { const a = apps.find(x => x.id === b.dataset.lfv), need = CK.filter(([k]) => k !== 'cr' || a.firm_type === 'professional_company');
    const row = (t, v) => v ? `<tr><th style="text-align:start;padding:4px 8px;white-space:nowrap">${esc(tr(t))}</th><td style="padding:4px 8px" data-nt>${v}</td></tr>` : '';
    modal(tr('طلب انضمام') + ' · ' + uN(a.name), `<h3 style="margin-top:0">${esc(tr('بيانات المكتب'))}</h3><table class="small">${row('اسم المكتب', esc(uN(a.name)))}${row('نوع المكتب', esc(tr(FT[a.firm_type] || '—')))}
        ${row('رقم ترخيص المكتب', `<span dir="ltr" class="num">${esc(a.license_no)}</span>`)}${row('رقم سجل الشركة المهنية', a.cr_no ? `<span dir="ltr" class="num">${esc(a.cr_no)}</span>` : '')}${row('المدينة', esc(a.city || ''))}${row('العنوان', esc(uN(a.address) || ''))}${row('العنوان الوطني المختصر', a.short_address ? `<span dir="ltr" class="num">${esc(a.short_address)}</span>` : '')}${row('على الخرائط', a.map_url ? `<a href="${esc(a.map_url)}" target="_blank" rel="noopener noreferrer">${esc(tr('افتح الموقع'))}</a>` : '')}
        ${A ? row('يقدم', esc(offers(a))) + row('يشمل الترخيص', esc(a.license_scope || '')) : ''}${row('سنة التأسيس', a.founded_year ? `<span class="num">${a.founded_year}</span>` : '')}${row('عدد المحامين المرخصين', a.lawyers_count ? `<span class="num">${a.lawyers_count}</span>` : '')}${row('تخصصات المكتب', esc((a.specialties || []).join('، ')))}
        ${row('لغات الخدمة', esc((a.languages || []).join('، ')))}${row('الموقع الإلكتروني', a.website ? `<a href="${esc(/^https?:/i.test(a.website) ? a.website : 'https://' + a.website)}" target="_blank" rel="noopener noreferrer" dir="ltr">${esc(a.website)}</a>` : '')}${row('نبذة عن المكتب', esc(uN(a.note) || ''))}</table>
      <h3>${esc(tr('مقدم الطلب'))}</h3><table class="small">${row('الاسم', esc(uT(a.contact_name)))}${row('الصفة', esc(tr(RL[a.applicant_role] || '—')))}${row('رقم رخصة المحاماة', a.applicant_license ? `<span dir="ltr" class="num">${esc(a.applicant_license)}</span>` : '')}
        ${row('الجوال', `<span dir="ltr" class="num">${esc(a.phone)}</span>`)}${row('البريد', `<span dir="ltr">${esc(a.email)}</span>`)}${row('أقر بالإقرارات الأربعة', a.consents && a.consents.at ? `<span class="num">${esc(saT(a.consents.at))}</span>` : '')}</table>
      <h3>${esc(tr('التحقق قبل القبول'))}</h3><p class="small muted">${esc(tr(A ? 'تحقق يدويا من ترخيص المكتب في موقع الهيئة، ثم سجّل كل بند. لا يمكن قبول المكتب قبل اكتمال البنود.' : 'تحقق يدويا من رخصة المحامي وترخيص المكتب عبر خدمات الاستعلام الرسمية، ثم سجّل كل بند. لا يمكن قبول المكتب قبل اكتمال البنود.'))}</p>
      ${need.map(([k, t]) => `<label class="row small" style="gap:8px;margin:4px 0"><input type="checkbox" data-ck="${k}" style="width:auto" ${a.checks && a.checks[k] ? 'checked' : ''}> ${esc(tr(t))}${a.checks && a.checks[k] ? ` <span class="muted">(${esc(a.checks[k].by || '')} · <span class="num">${esc(saT(a.checks[k].at).slice(0, 10))}</span>)</span>` : ''}</label>`).join('')}
      ${field('ملاحظة التحقق', `<textarea id="lfcn" rows="2" maxlength="1000">${esc(a.check_note || '')}</textarea>`)}
      <div class="row" style="gap:8px;margin-top:10px"><button type="button" class="btn" id="lfcs">${esc(tr('حفظ التحقق'))}</button><button type="button" class="btn pri" id="lfok" ${a.verified_at ? '' : 'disabled'}>${esc(tr('قبول المكتب'))}</button></div>`, { wide: true });
    $('#lfcs').onclick = () => busy($('#lfcs'), async () => { try {
      for (const x of $$('[data-ck]')) { const k = x.dataset.ck, on = !!(a.checks && a.checks[k]); if (x.checked !== on) await db.rpc('platform_law_app_check', { p_id: a.id, p_key: k, p_ok: x.checked, p_note: $('#lfcn').value }); }
      if (!$$('[data-ck]').length || $('#lfcn').value !== (a.check_note || '')) await db.rpc('platform_law_app_check', { p_id: a.id, p_key: 'call', p_ok: !!(a.checks && a.checks.call) || !!($('[data-ck="call"]') || {}).checked, p_note: $('#lfcn').value });
      toast(tr('تم الحفظ')); $('#dlg').close(); platformView(); } catch (e) { toast(e.message); } });
    $('#lfok').onclick = () => { $('#dlg').close(); form(null, a); }; });
  $$('[data-lfr]', page).forEach(b => b.onclick = () => busy(b, async () => { await db.rpc('platform_law_app_reject', { p_id: b.dataset.lfr }); platformView(); }));
  // 0270: applications reach the team only after the applicant confirms the e-mail; fake ones that still get through go in one step
  if ($('#lfspam', page)) $('#lfspam', page).onclick = () => { const ids = apps.filter(a => !a.verified_at).map(a => a.id);
    modal(tr('رفض غير المتحقق منها كمزعج'), `<p>${esc(tr('ستُرفض كل الطلبات التي لم تكتمل بنود التحقق فيها'))}: <b class="num">${ids.length}</b></p>`,
      { ok: tr('رفض'), onOk: async () => { const n = await db.rpc('platform_law_apps_spam', { p_ids: ids }); toast(tr('رُفضت') + ' ' + n); platformView(); } }); };
  $$('[data-lfi]', page).forEach(b => b.onclick = async ev => { ev.stopPropagation(); const f0 = x.firms.find(f => f.id === b.dataset.lfi);
    if (f0 && (f0.linked || f0.users) && !await confirmBox(tr('رابط لمدير جديد'), tr('أُنشئ للمكتب حساب مدير من قبل. من يستخدم هذا الرابط يصبح مديرا للمكتب، ويتوقف اطلاع المكتب على كل منشأة حتى توافق من جديد.'), tr('إرسال'))) return;
    busy(b, async () => { try { await db.rpc('platform_law_firm_invite', { p_firm: b.dataset.lfi }); toast(tr('يصل المكتب بريد برمزه ورابط الإعداد خلال دقائق')); platformView(); } catch (e) { toast(e.message); } }); });
};
PV.activity = async page => {
  const all = await db.rpc('platform_activity'), rows = all;
  const RISK = ['', 'تنبيه', 'خطر', 'خطر عال'], ST = { trial: 'تجربة', active: 'مشترك', pending: 'بانتظار القبول' };
  const days = d => d ? Math.round((new Date(d) - new Date(today())) / 864e5) : null;
  page.innerHTML = `<h1>${esc(tr('نشاط المنشآت'))}</h1><p class="muted small">${esc(tr('أعداد وتواريخ فقط، بدون أي سجل من بيانات المنشأة. الخطر: لا دخول من 14 يوما، أقل من مستخدمَين نشطين في 30 يوما، ينتهي الاشتراك أو التجربة خلال 7 أيام.'))}</p>
    <div class="grid" style="margin-bottom:14px">${[['منشآت نشطة هذا الأسبوع', all.filter(r => n0(r.active7) > 0).length], ['بلا دخول من 14 يوما', all.filter(r => !r.last_in || days(r.last_in) < -14).length], ['معرضة للخسارة', all.filter(r => r.risk >= 2).length]]
      .map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num">${v}</div></div>`).join('')}</div>
    <div class="card">${tbl([{ t: 'المنشأة', h: r => `<a href="#/company/${r.id}">${esc(uN(r.name))}</a><div class="small muted">${esc(tr(ST[r.status] || r.status))}</div>` },
      { t: 'آخر دخول', h: r => r.last_in ? `<span class="num">${esc(r.last_in)}</span>` : '—' }, { t: 'نشطون 7 / 30 يوما', r: 1, h: r => `<span class="num">${r.active7} / ${r.active30}</span> <span class="muted small num">(${r.users})</span>` },
      { t: 'الموظفون', r: 1, h: r => `<span class="num">${r.employees}</span>` }, { t: 'سجلات آخر 30 يوما', r: 1, h: r => `<span class="num">${r.records30}</span>` },
      { t: 'متبقٍ', r: 1, h: r => r.ends ? `<span class="num ${days(r.ends) <= 7 ? 'bad' : ''}">${days(r.ends)}</span>` : '—' },
      { t: 'الخطر', h: r => r.risk ? `<span class="badge ${r.risk >= 2 ? 'bad' : 'wait'}">${esc(tr(RISK[r.risk]))}</span>` : `<span class="badge ok">${esc(tr('جيد'))}</span>` }], rows, { empty: 'لا توجد منشآت', cards: true })}</div>`;
};
PV.system = async page => {
  const rows = (await db.rpc('platform_companies')).filter(c => !c.sandbox_of), t0 = today();
  const since = n => rows.filter(c => saT(c.created_at).slice(0, 10) > dayAgo(n)).length;
  const active7 = rows.filter(c => c.last_sign_in && saT(c.last_sign_in).slice(0, 10) > dayAgo(7)).length;
  const ending = rows.filter(c => c.status === 'trial' && subEnd(c) && subEnd(c) >= t0 && subEnd(c) <= dayAgo(-3)).sort((a, b) => subEnd(a) < subEnd(b) ? -1 : 1);
  const paid = rows.filter(c => c.status === 'active').length, decided = rows.filter(c => c.status !== 'pending' && (c.status !== 'trial' || subState(c)[1] === 'bad')).length;
  const quiet = rows.filter(c => subState(c)[1] !== 'bad' && (!c.last_sign_in || saT(c.last_sign_in).slice(0, 10) <= dayAgo(14)));
  const days = Array.from({ length: 30 }, (_, i) => dayAgo(29 - i));
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('أرقام النظام'))}</h1><div class="muted">${esc(tr('من بيانات الاشتراك وآخر دخول فقط.'))}</div></div></div>
    <div class="grid" style="margin-bottom:14px">${pkpi('تسجيلات آخر 7 أيام', since(7))}${pkpi('تسجيلات آخر 30 يوما', since(30))}
      ${pkpi('منشآت دخلت آخر 7 أيام', active7, rows.length ? pct(active7, rows.length) + ' ' + tr('من المنشآت') : '')}
      ${pkpi('نسبة التحويل إلى اشتراك', pct(paid, decided), 'من المنشآت التي انتهت تجربتها أو اشتركت')}${pkpi('تجارب تنتهي خلال 3 أيام', ending.length)}${pkpi('بانتظار القبول', rows.filter(c => c.status === 'pending').length)}</div>
    <div class="card" style="margin-bottom:14px"><h2>${esc(tr('التسجيلات الجديدة يوميا (آخر 30 يوما)'))}</h2>${pbars(days.map(k => ({ k, v: rows.filter(c => saT(c.created_at).slice(0, 10) === k).length })), 'التسجيلات الجديدة يوميا (آخر 30 يوما)')}</div>
    <div class="g2p">
      <div class="card"><h2>${esc(tr('تجارب تنتهي قريبا'))}</h2><p class="muted small" style="margin-top:0">${esc(tr('تواصل معهم قبل ما تنتهي التجربة.'))}</p>
        ${tbl([{ t: 'المنشأة', h: c => esc(uN(c.name)) + `<div class="small muted" dir="ltr">${esc(c.owner_email || '—')}</div>` }, { t: 'نهاية التجربة', h: c => `<span class="num">${esc(subEnd(c))}</span>` }, { t: '', h: c => c.owner_email ? `<a class="btn sm" href="${esc(gmailTo(c.owner_email, 'وعد: ' + c.name))}" target="_blank" rel="noopener">${esc(tr('مراسلة'))}</a>` : '' }], ending, { empty: 'لا توجد تجارب تنتهي خلال 3 أيام' })}</div>
      <div class="card"><h2>${esc(tr('منشآت ما دخلت من أسبوعين'))}</h2><p class="muted small" style="margin-top:0">${esc(tr('اشتراكها مفتوح وما أحد دخل منها من 14 يوما أو أكثر.'))}</p>
        ${tbl([{ t: 'المنشأة', h: c => esc(uN(c.name)) + `<div class="small muted" dir="ltr">${esc(c.owner_email || '—')}</div>` }, { t: 'آخر دخول', h: c => c.last_sign_in ? `<span class="num">${esc(saT(c.last_sign_in).slice(0, 10))}</span>` : '—' }, { t: '', h: c => c.owner_email ? `<a class="btn sm" href="${esc(gmailTo(c.owner_email, 'وعد: ' + c.name))}" target="_blank" rel="noopener">${esc(tr('مراسلة'))}</a>` : '' }], quiet, { empty: 'كل المنشآت نشطة' })}</div></div>
    <div id="pstore"></div>
    <h2 style="margin:18px 0 10px">${esc(tr('مين عملاؤك'))}</h2>
    <div class="g2p">${countCard('حسب المدينة', countBy(rows, 'city'))}${countCard('حسب عدد الموظفين', countBy(rows, 'size_band', SIZE_B))}
      ${countCard('حسب النشاط', countBy(rows, 'industry', INDUSTRY))}${countCard('من وين عرفوا عن وعد', countBy(rows, 'heard_from', HEARD))}</div>`;
  pStorage($('#pstore', page));
};
/* the database and the file store against the plan's limits, and every company's files (0205: sizes and counts only, never a file) */
async function pStorage(box) {
  const s = await db.rpc('platform_storage').catch(() => null); if (!s || !box) return;
  const mb = b => (n0(b) / 1048576).toFixed(1), pct = (a, l) => l ? Math.round(n0(a) / 1048576 / n0(l) * 100) : 0;
  const dbp = pct(s.db_bytes, s.limit_mb), stp = pct(s.stored_bytes, s.storage_limit_mb), tone = x => x >= 80 ? 'bad' : x >= 60 ? 'wait' : 'ok';
  const bar = x => `<div style="height:8px;background:var(--line);border-radius:6px;overflow:hidden;margin:6px 0 2px"><div style="height:100%;width:${Math.min(x, 100)}%;background:${x >= 80 ? 'var(--bad)' : x >= 60 ? '#d4a017' : 'var(--ok)'}"></div></div>`;
  const use = c => c.quota ? Math.round(n0(c.pool_bytes || c.bytes) / 1048576 / c.quota * 100) : null;   // 0350: a group's companies share one space
  box.innerHTML = `<div class="card" style="margin-bottom:14px"><h2>${esc(tr('المساحة: قاعدة البيانات ومخزن الملفات'))}</h2>
    <div class="grid" style="grid-template-columns:repeat(auto-fit,minmax(min(240px,100%),1fr));margin-bottom:10px">
      <div><div class="small muted">${esc(tr('قاعدة البيانات'))} <span class="badge ${tone(dbp)} num">${dbp}%</span></div>${bar(dbp)}<div class="small"><span class="num">${mb(s.db_bytes)}</span> ${esc(trOf())} <span class="num">${s.limit_mb}</span> ${esc(tr('ميجابايت'))}</div></div>
      <div><div class="small muted">${esc(tr('مخزن الملفات'))} <span class="badge ${tone(stp)} num">${stp}%</span></div>${bar(stp)}<div class="small"><span class="num">${mb(s.stored_bytes)}</span> ${esc(trOf())} <span class="num">${s.storage_limit_mb}</span> ${esc(tr('ميجابايت'))}</div></div>
      <div><div class="small muted">${esc(tr('كل الملفات'))}</div><div style="font-size:20px;font-weight:700" class="num">${n0(s.files_n).toLocaleString('en-US')}</div><div class="small">${esc(tr('ملف'))} · <span class="num">${mb(s.files_bytes)}</span> ${esc(tr('ميجابايت'))}${n0(s.waiting) ? ` · <span class="badge wait">${esc(tr('بانتظار النقل'))} <span class="num">${s.waiting}</span></span>` : ''}</div></div></div>
    <p class="muted small" style="margin-top:0">${esc(tr('أحجام وأعداد فقط، بلا أي ملف أو اسم ملف. الملفات تُنقل تلقائيا من قاعدة البيانات إلى مخزن الملفات خلال دقائق من رفعها.'))}</p>
    ${tbl([{ t: 'المنشأة', h: c => esc(uN(c.name)) }, { t: 'عدد الملفات', r: 1, h: c => `<span class="num">${c.n}</span>` }, { t: 'الحجم (ميجابايت)', r: 1, h: c => `<b class="num">${mb(c.bytes)}</b>` },
      { t: 'في المخزن', r: 1, h: c => `<span class="num">${mb(c.stored)}</span>${c.waiting ? ` <span class="small muted">(${esc(tr('بانتظار'))} <span class="num">${c.waiting}</span>)</span>` : ''}` },
      { t: 'من مساحة المخزن', r: 1, h: c => `<span class="num">${s.storage_limit_mb ? (n0(c.bytes) / 1048576 / s.storage_limit_mb * 100).toFixed(1) : 0}%</span>` },
      { t: 'الباقة + الإضافية', r: 1, h: c => c.sub_of ? `<span class="small muted">${esc(tr('ضمن مساحة'))} <span data-nt>${esc(c.sub_of)}</span></span>` : c.plan_gb || n0(c.extra_gb) ? `<span class="num">${c.plan_gb || 0}</span>${n0(c.extra_gb) ? ` + <b class="num">${c.extra_gb}</b>` : ''} ${esc(tr('جيجابايت'))}` : '—' },
      { t: 'حد المنشأة (ميجابايت)', r: 1, h: c => c.quota ? `<span class="num">${c.quota}</span> <span class="badge ${tone(use(c))} num">${use(c)}%</span>` : esc(tr('بلا حد')) },
      { t: '', h: c => pcan('subs') && !c.sub_of ? `<button class="btn sm" data-fx="${c.id}">${esc(tr('مساحة إضافية'))}</button> <button class="btn sm" data-fq="${c.id}">${esc(tr('تحديد'))}</button>` : '' }], s.companies, { empty: 'لا توجد ملفات بعد' })}</div>`;
  $$('[data-fx]', box).forEach(b => b.onclick = () => { const c = s.companies.find(x => x.id === b.dataset.fx);
    modal(tr('مساحة إضافية') + ' · ' + uN(c.name), `<p class="small muted" style="margin-top:0">${esc(tr('ما اختاره العميل عند الاشتراك أو بعده، كل 50 جيجابايت بـ 49 ريالا شهريا. يصبح حد المنشأة مساحة باقتها مع الإضافية.'))}</p>`
      + field('المساحة الإضافية (جيجابايت)', `<select name="gb">${[0, 50, 100, 150, 200, 300, 500, 1000].map(g => opt(g, g ? '+' + g : tr('بدون'), n0(c.extra_gb))).join('')}</select>`),
      { onOk: async f => { await db.rpc('platform_storage_extra_set', { p_company: c.id, p_gb: +f.gb }); toast(tr('تم الحفظ')); pStorage(box); } }); });
  $$('[data-fq]', box).forEach(b => b.onclick = () => { const c = s.companies.find(x => x.id === b.dataset.fq);
    modal(tr('حد ملفات المنشأة') + ' · ' + uN(c.name), field('الحد بالميجابايت (فارغ = بلا حد)', inp('mb', c.quota || '', 'type="number" min="1" step="1"')), { onOk: async f => { await db.rpc('platform_file_quota_set', { p_company: c.id, p_mb: f.mb ? +f.mb : null }); toast(tr('تم الحفظ')); pStorage(box); } }); });
}

/* ---------- website visitors (the site's own counter: daily totals only, no cookies) ---------- */
const SRC_N = { direct: 'مباشر', whatsapp: 'واتساب', google: 'جوجل', bing: 'بينق', x: 'إكس', linkedin: 'لينكدإن', instagram: 'إنستقرام', snapchat: 'سناب شات', tiktok: 'تيك توك', facebook: 'فيسبوك', other: 'مواقع أخرى' };
const PAGE_N = { home: 'الرئيسية', modules: 'الأقسام', trust: 'التوافق والأمان', contact: 'أسئلة وتواصل', pricing: 'الأسعار', enterprise: 'الشركات الكبرى', security: 'الأمان', knowledge: 'المعرفة', industries: 'القطاعات', industry: 'صفحات القطاعات', tools: 'الحاسبات',
  status: 'حالة الخدمة', request: 'نموذج الطلب', procurement: 'ملف المشتريات', partners: 'الشركاء', 'one-system': 'نظام واحد', guide: 'الدليل', founding: 'العملاء المؤسسون', disclosure: 'الإبلاغ عن ثغرة', customers: 'العملاء', accountants: 'مكاتب المحاسبة', about: 'عن وعد',
  updates: 'التحديثات', other: 'مباشرة أو من خارج الموقع' };
const DEV_N = { mobile: 'جوال', tablet: 'تابلت', desktop: 'كمبيوتر' };
const LANG_N = { ar: 'العربية', en: 'الإنجليزية', ur: 'الأردية', hi: 'الهندية', tl: 'الفلبينية', bn: 'البنغالية', zh: 'الصينية' };
// 0400: the request form, step by step (totals per day): how many opened it, began to fill it, sent it
const funSum = rows => ['opened', 'started', 'sent'].map(k => rows.reduce((a, r) => a + (r[k] || 0), 0));
function funCard(rows) {
  const [o, s, n] = funSum(rows), m = {};
  rows.forEach(r => { const x = m[r.page] = m[r.page] || { opened: 0, started: 0, sent: 0 }; x.opened += r.opened; x.started += r.started; x.sent += r.sent; });
  return `<div class="card" style="margin-bottom:14px"><h2>${esc(tr('نموذج طلب العرض'))}</h2>
    <div class="grid" style="margin-bottom:10px">${pkpi('فتحوا النموذج', o)}${pkpi('بدؤوا الكتابة', s, pct(s, o))}${pkpi('أرسلوا الطلب', n, pct(n, o))}</div>
    ${tbl([{ t: 'جاؤوا من صفحة', h: ([k]) => esc(tr(PAGE_N[k] || k)) }, { t: 'فتحوا', r: 1, h: ([, v]) => `<span class="num">${v.opened}</span>` }, { t: 'بدؤوا', r: 1, h: ([, v]) => `<span class="num">${v.started}</span>` }, { t: 'أرسلوا', r: 1, h: ([, v]) => `<b class="num">${v.sent}</b>` },
      { t: 'نسبة الإرسال', r: 1, h: ([, v]) => `<span class="num">${pct(v.sent, v.opened)}</span>` }], Object.entries(m).sort((a, b) => b[1].sent - a[1].sent || b[1].opened - a[1].opened), { empty: 'لم يفتح أحد النموذج في هذه الفترة' })}</div>`;
}
PV.site = async page => {
  const n = [7, 30, 90].includes(LS.get('waad.sitedays')) ? LS.get('waad.sitedays') : 30;
  const [rows, fun] = await Promise.all([db.rpc('platform_site_stats', { p_days: n }), db.rpc('platform_site_funnel', { p_days: n }).catch(() => [])]);
  const sum = (rs, k) => rs.reduce((a, r) => a + (r[k] || 0), 0);
  const visits = sum(rows, 'visits'), views = sum(rows, 'views'), cta = sum(rows, 'cta');
  const days = Array.from({ length: n }, (_, i) => dayAgo(n - 1 - i));
  const brk = (title, key, names) => {
    const m = {}; rows.forEach(r => { const x = m[r[key]] = m[r[key]] || { visits: 0, views: 0, cta: 0 }; x.visits += r.visits; x.views += r.views; x.cta += r.cta; });
    const list = Object.entries(m).sort((a, b) => b[1].visits - a[1].visits || b[1].views - a[1].views);
    return `<div class="card"><h2>${esc(tr(title))}</h2>${tbl([{ t: '', h: ([k]) => esc(tr(names[k] || k)) }, { t: 'زيارات', r: 1, h: ([, v]) => v.visits }, { t: 'صفحات', r: 1, h: ([, v]) => v.views }, { t: 'ضغطات الطلب', r: 1, h: ([, v]) => v.cta }], list, { empty: 'لا توجد زيارات في هذه الفترة' })}</div>`;
  };
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('زوار الموقع'))}</h1><div class="muted">${esc(tr('عدّاد الموقع نفسه: أرقام يومية فقط، بدون كوكيز وبدون أي بيانات شخصية. زياراتك من هذا الجهاز ما تنحسب.'))}</div></div>
      <select id="sdays" style="width:auto">${[7, 30, 90].map(d => opt(d, tr('آخر') + ' ' + d + ' ' + tr('يوم'), n)).join('')}</select></div>
    <div class="grid" style="margin-bottom:14px">${pkpi('الزيارات', visits)}${pkpi('الصفحات المفتوحة', views, visits ? (views / visits).toFixed(1) + ' ' + tr('صفحة لكل زيارة') : '')}
      ${pkpi('ضغطات «اطلب عرضا توضيحيا»', cta)}${pkpi('نسبة الضغط من الزيارات', pct(cta, visits))}</div>
    <div class="card" style="margin-bottom:14px"><h2>${esc(tr('الزيارات يوميا'))}</h2>${pbars(days.map(k => ({ k, v: rows.filter(r => r.day === k).reduce((a, r) => a + r.visits, 0) })), 'الزيارات يوميا')}</div>
    ${funCard(fun)}
    <div class="g2p">${brk('من وين جاؤوا', 'source', SRC_N)}${brk('الصفحات', 'page', PAGE_N)}${brk('الأجهزة', 'device', DEV_N)}${brk('اللغة', 'lang', LANG_N)}</div>
    <p class="muted small">${esc(tr('الدول وسرعة الصفحات في'))} <a href="https://dash.cloudflare.com/?to=/:account/web-analytics" target="_blank" rel="noopener">Cloudflare Web Analytics</a>.</p>`;
  $('#sdays', page).onchange = e => { LS.set('waad.sitedays', +e.target.value); platformView(); };
};

/* ---------- website texts: contact details, a notice bar, and the FAQ ---------- */
// the built-in texts are read from the published contact page, so the editor starts from what visitors see today
async function siteDefaults() {
  try {
    const r = await fetch(new URL('contact.html', SITE_URL)); if (!r.ok) return {};
    const doc = new DOMParser().parseFromString(await r.text(), 'text/html');
    const telA = doc.querySelector('a[href^="tel:"]'), tel = telA ? telA.getAttribute('href').replace(/\D/g, '') : '';
    const t = (el, s) => ((el && el.querySelector(s)) || {}).textContent || '';
    return { contact: { phone: tel, email: (doc.querySelector('[data-copy]') || { dataset: {} }).dataset.copy || '' },
      faq: [...doc.querySelectorAll('.faq details')].map(d => ({ qa: t(d, 'summary .ar'), qe: t(d, 'summary .en'), aa: t(d, 'p .ar'), ae: t(d, 'p .en') })) };
  } catch (e) { return {}; }
}
const localPhone = p => p && /^9665\d{8}$/.test(p) ? '0' + p.slice(3) : '';
PV.content = async page => {
  const [cur, def] = await Promise.all([db.rpc('site_content'), siteDefaults()]);
  const contact = cur.contact || def.contact || {}, banner = cur.banner || {};
  let faq = (cur.faq || def.faq || []).map(x => Object.assign({ qa: '', aa: '', qe: '', ae: '' }, x));
  const changed = k => cur[k] ? `<span class="badge info">${esc(tr('معدّل من اللوحة'))}</span>` : `<span class="badge">${esc(tr('النص الأصلي'))}</span>`;
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('محتوى الموقع'))}</h1><div class="muted">${esc(tr('التعديل يظهر في الموقع فورا، بدون نشر جديد.'))} <a href="${SITE_URL}" target="_blank" rel="noopener">${esc(tr('فتح الموقع'))}</a></div></div></div>
    <div class="g2p">
    <form class="card" id="fcon"><h2>${esc(tr('أرقام التواصل'))} ${changed('contact')}</h2><div class="fg">
      ${field('جوال الواتساب والاتصال', inp('phone', localPhone(contact.phone), 'dir="ltr" inputmode="numeric" placeholder="05XXXXXXXX" required'))}
      ${field('البريد الإلكتروني', inp('email', contact.email, 'dir="ltr" type="email" required'))}</div>
      <div id="econ"></div><div class="row" style="gap:8px;margin-top:10px"><button class="btn pri">${esc(tr('حفظ'))}</button>${cur.contact ? `<button type="button" class="btn" data-reset="contact">${esc(tr('رجوع للأصل'))}</button>` : ''}</div></form>
    <form class="card" id="fban"><h2>${esc(tr('شريط تنبيه أعلى الموقع'))} ${changed('banner')}</h2>
      <label class="row small" style="gap:6px;margin-bottom:8px"><input type="checkbox" name="on" ${banner.on ? 'checked' : ''} style="width:auto"> ${esc(tr('إظهار الشريط'))}</label><div class="fg">
      ${field('النص بالعربية', inp('ar', banner.ar, 'maxlength="160"'), 'wide')}${field('النص بالإنجليزية', inp('en', banner.en, 'maxlength="160" dir="ltr"'), 'wide')}</div>
      <div id="eban"></div><div class="row" style="gap:8px;margin-top:10px"><button class="btn pri">${esc(tr('حفظ'))}</button>${cur.banner ? `<button type="button" class="btn" data-reset="banner">${esc(tr('حذف الشريط'))}</button>` : ''}</div></form></div>
    <form class="card" id="ffaq" style="margin-top:14px"><h2>${esc(tr('الأسئلة الشائعة'))} ${changed('faq')}</h2><div id="faql"></div>
      <div id="efaq"></div><div class="row" style="gap:8px;margin-top:10px"><button type="button" class="btn" id="faqadd">${esc(tr('إضافة سؤال'))}</button><div class="sp"></div>
      <button class="btn pri">${esc(tr('حفظ الأسئلة'))}</button>${cur.faq ? `<button type="button" class="btn" data-reset="faq">${esc(tr('رجوع للأسئلة الأصلية'))}</button>` : ''}</div></form>`;
  const save = async (key, value, btn, err) => { try { await busy(btn, () => db.rpc('platform_set_site_content', { p_key: key, p_value: value })); toast(tr('تم الحفظ')); platformView(); } catch (e) { showErr(err, e); } };
  $('#fcon', page).onsubmit = e => { e.preventDefault(); const f = e.target, p = f.phone.value.replace(/\D/g, '');
    if (!/^05\d{8}$/.test(p)) return showErr($('#econ', page), tr('اكتب رقم الجوال بالشكل 05XXXXXXXX'));
    save('contact', { phone: '966' + p.slice(1), email: f.email.value.trim() }, $('button.pri', f), $('#econ', page)); };
  $('#fban', page).onsubmit = e => { e.preventDefault(); const f = e.target;
    if (f.on.checked && !f.ar.value.trim()) return showErr($('#eban', page), tr('اكتب نص الشريط بالعربية'));
    save('banner', { on: f.on.checked, ar: f.ar.value.trim(), en: f.en.value.trim() }, $('button.pri', f), $('#eban', page)); };
  $$('[data-reset]', page).forEach(b => b.onclick = () => save(b.dataset.reset, null, b, $('#e' + { contact: 'con', banner: 'ban', faq: 'faq' }[b.dataset.reset], page)));
  // FAQ editor: questions are edited in place; ↑ ↓ reorder; ✕ removes
  const list = $('#faql', page);
  const read = () => { faq = $$('.fqi', list).map(d => ({ qa: d.querySelector('[name=qa]').value, aa: d.querySelector('[name=aa]').value, qe: d.querySelector('[name=qe]').value, ae: d.querySelector('[name=ae]').value })); };
  const draw = () => {
    list.innerHTML = faq.length ? faq.map((x, i) => `<div class="fqi" data-i="${i}"><div class="row" style="gap:6px;margin-bottom:6px"><b class="num">${i + 1}</b><div class="sp"></div>
        <button type="button" class="btn sm" data-mv="-1" aria-label="${esc(tr('أعلى'))}" ${i ? '' : 'disabled'}>↑</button><button type="button" class="btn sm" data-mv="1" aria-label="${esc(tr('أسفل'))}" ${i < faq.length - 1 ? '' : 'disabled'}>↓</button>
        <button type="button" class="btn sm danger" data-rm>${esc(tr('حذف'))}</button></div>
      <div class="fg">${field('السؤال بالعربية', `<input name="qa" value="${esc(x.qa)}" maxlength="200">`)}${field('السؤال بالإنجليزية', `<input name="qe" value="${esc(x.qe)}" maxlength="200" dir="ltr">`)}
        ${field('الجواب بالعربية', `<textarea name="aa" rows="3" maxlength="800">${esc(x.aa)}</textarea>`)}${field('الجواب بالإنجليزية', `<textarea name="ae" rows="3" maxlength="800" dir="ltr">${esc(x.ae)}</textarea>`)}</div></div>`).join('')
      : `<div class="empty">${esc(tr('لا توجد أسئلة. أضف سؤالا.'))}</div>`;
    $$('.fqi', list).forEach(d => { const i = +d.dataset.i;
      $$('[data-mv]', d).forEach(b => b.onclick = () => { read(); const j = i + +b.dataset.mv; [faq[i], faq[j]] = [faq[j], faq[i]]; draw(); });
      d.querySelector('[data-rm]').onclick = () => { read(); faq.splice(i, 1); draw(); }; });
  };
  draw();
  $('#faqadd', page).onclick = () => { read(); faq.push({ qa: '', aa: '', qe: '', ae: '' }); draw(); const l = $$('.fqi', list).pop(); l.scrollIntoView({ block: 'nearest' }); l.querySelector('input').focus(); };
  $('#ffaq', page).onsubmit = e => { e.preventDefault(); read();
    const out = faq.map(x => ({ qa: x.qa.trim(), aa: x.aa.trim(), qe: x.qe.trim(), ae: x.ae.trim() })).filter(x => x.qa || x.aa);
    if (out.some(x => !x.qa || !x.aa)) return showErr($('#efaq', page), tr('كل سؤال يحتاج سؤالا وجوابا بالعربية'));
    save('faq', out, $('#ffaq button.pri', page), $('#efaq', page)); };
};

/* ---------- announcements: a notice every company sees inside the system ---------- */
const annState = a => a.starts_at > today() ? ['مجدول', 'wait'] : a.ends_at && a.ends_at < today() ? ['منتهي', ''] : ['ظاهر الآن', 'ok'];
PV.news = async page => {
  const rows = await db.rpc('platform_announcements');
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('الإعلانات'))}</h1><div class="muted">${esc(tr('رسالة قصيرة تظهر أعلى النظام لجميع المستخدمين في كل المنشآت، ويستطيع كل مستخدم إغلاقها.'))}</div></div>
      <button class="btn pri" id="annadd">${esc(tr('إعلان جديد'))}</button></div>
    ${tbl([{ t: 'النص', h: a => `<div data-nt>${esc(a.body_ar)}</div>` + (a.body_en ? `<div class="small muted" data-nt dir="ltr">${esc(a.body_en)}</div>` : '') },
      { t: 'النوع', h: a => `<span class="badge ${a.level === 'warn' ? 'bad' : 'info'}">${esc(tr(a.level === 'warn' ? 'تنبيه مهم' : 'معلومة'))}</span>` },
      { t: 'الفترة', h: a => `<span class="num">${esc(a.starts_at)}</span> ← <span class="num">${esc(a.ends_at || '…')}</span>` },
      { t: 'الحالة', h: a => { const [t, k] = annState(a); return `<span class="badge ${k}">${esc(tr(t))}</span>`; } }], rows, { empty: 'لا توجد إعلانات', onRow: true })}`;
  $('#annadd', page).onclick = () => annForm({});
  bindRows(page, rows, annForm);
};
function annForm(a) {
  const d = modal(a.id ? tr('تعديل الإعلان') : tr('إعلان جديد'), `<div class="fg">
      ${field('النص بالعربية', `<textarea name="body_ar" rows="2" maxlength="400" required>${esc(a.body_ar || '')}</textarea>`, 'wide')}
      ${field('النص بالإنجليزية (اختياري)', `<textarea name="body_en" rows="2" maxlength="400" dir="ltr">${esc(a.body_en || '')}</textarea>`, 'wide')}
      <div class="wide" style="display:grid;grid-template-columns:repeat(auto-fit,minmax(150px,1fr));gap:10px">${field('النوع', `<select name="level">${opt('info', tr('معلومة'), a.level)}${opt('warn', tr('تنبيه مهم'), a.level)}</select>`)}
      ${field('يبدأ', `<input type="date" name="starts_at" value="${esc(a.starts_at || today())}">`)}
      ${field('ينتهي (فارغ = حتى تحذفه)', `<input type="date" name="ends_at" value="${esc(a.ends_at || '')}">`)}</div></div>
    ${a.id ? `<button type="button" class="btn sm" id="anndel" style="margin-top:10px">${esc(tr('حذف الإعلان'))}</button>` : ''}`, {
    onOk: async f => {
      await db.rpc('platform_save_announcement', { p_id: a.id || null, p_body_ar: f.body_ar, p_body_en: f.body_en || null, p_level: f.level, p_starts: f.starts_at || null, p_ends: f.ends_at || null });
      toast(tr('تم الحفظ')); platformView();
    } });
  if (a.id) $('#anndel', d).onclick = async () => { await db.rpc('platform_delete_announcement', { p_id: a.id }); d.close(); toast(tr('تم الحذف')); platformView(); };
}

/* ---------- 0303: incidents and maintenance windows for the public status page (and the bell of every signed-in user) ---------- */
PV.status = async page => {
  const rows = await db.rpc('platform_status_notes_list');
  const st = n => n.kind === 'maintenance' ? (n.resolved_at || (n.ends_at && n.ends_at < new Date().toISOString()) ? ['انتهت', ''] : n.starts_at > new Date().toISOString() ? ['مجدولة', 'wait'] : ['جارية', 'bad'])
    : n.resolved_at ? ['حُلّت', 'ok'] : ['مفتوحة', 'bad'];
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('الحوادث والصيانة'))}</h1><div class="muted">${esc(tr('تظهر في صفحة الحالة العامة لآخر 90 يوما، والصيانة المجدولة تظهر في جرس كل مستخدم قبل 3 أيام من موعدها.'))}</div></div>
      <button class="btn pri" id="stn">${esc(tr('+ حادثة أو صيانة'))}</button></div>
    ${tbl([{ t: 'النوع', h: n => esc(tr(n.kind === 'incident' ? 'حادثة' : 'صيانة')) }, { t: 'العنوان', h: n => `<span data-nt>${esc(n.title_ar)}</span>` },
      { t: 'من', h: n => `<span class="num">${esc(saT(n.starts_at))}</span>` }, { t: 'إلى', h: n => `<span class="num">${esc(saT(n.ends_at))}</span>` },
      { t: 'الحالة', h: n => { const [t, k] = st(n); return `<span class="badge ${k}">${esc(tr(t))}</span>`; } }], rows, { empty: 'لا توجد حوادث أو صيانة مسجلة', onRow: true })}`;
  const loc = v => v ? saT(v).replace(' ', 'T') : '';
  const form = n => { n = n || { kind: 'maintenance' };
    modal(tr(n.id ? 'تعديل' : 'حادثة أو صيانة'), `<div class="fg">${field('النوع', `<select name="kind">${opt('maintenance', tr('صيانة مجدولة'), n.kind)}${opt('incident', tr('حادثة'), n.kind)}</select>`)}
      ${field('العنوان بالعربية', inp('title_ar', n.title_ar || '', 'required maxlength="200"'), 'wide')}${field('العنوان بالإنجليزية', inp('title_en', n.title_en || '', 'dir="ltr" maxlength="200"'), 'wide')}
      ${field('التفاصيل بالعربية', `<textarea name="body_ar" rows="3" maxlength="2000">${esc(n.body_ar || '')}</textarea>`, 'wide')}${field('التفاصيل بالإنجليزية', `<textarea name="body_en" rows="3" maxlength="2000" dir="ltr">${esc(n.body_en || '')}</textarea>`, 'wide')}
      ${field('تبدأ', `<input type="datetime-local" name="starts_at" value="${esc(loc(n.starts_at) || loc(new Date().toISOString()))}" required>`)}${field('تنتهي', `<input type="datetime-local" name="ends_at" value="${esc(loc(n.ends_at))}">`)}
      ${field('حُلّت في', `<input type="datetime-local" name="resolved_at" value="${esc(loc(n.resolved_at))}">`)}</div>`, {
      onOk: async f => { const iso = v => v ? new Date(v).toISOString() : ''; await db.rpc('platform_status_note_save', { p: { id: n.id || '', kind: f.kind, title_ar: f.title_ar, title_en: f.title_en, body_ar: f.body_ar, body_en: f.body_en,
        starts_at: iso(f.starts_at), ends_at: iso(f.ends_at), resolved_at: iso(f.resolved_at) } }); toast(tr('تم الحفظ')); platformView(); } }); };
  $('#stn', page).onclick = () => form(null); bindRows(page, rows, form);
};

/* ---------- the Waad team: who can open this site ---------- */
const tempPw = () => { const c = 'abcdefghjkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789', v = crypto.getRandomValues(new Uint32Array(14)); return [...v].map(x => c[x % c.length]).join(''); };
const credsBox = (u, pw) => `<p>${esc(tr('أرسل له بيانات الدخول، وسيطلب منه النظام تغيير كلمة المرور عند أول دخول.'))}</p>
  <div class="card" style="padding:10px 12px" dir="ltr" data-nt><div>${esc(tr('اسم المستخدم'))}: <b>${esc(u)}</b></div><div>${esc(tr('كلمة المرور المؤقتة'))}: <b>${esc(pw)}</b></div></div>
  <p class="small muted">${esc(tr('رابط اللوحة'))}: <span dir="ltr">${esc(location.href.split('#')[0].split('?')[0])}</span></p>`;
PV.team = async page => {
  const rows = await db.rpc('platform_team');
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('فريق وعد'))}</h1><div class="muted">${esc(tr('يدخل كل عضو اللوحة باسم مستخدم وكلمة مرور. تضيفه بكلمة مرور مؤقتة، ويغيّرها عند أول دخول.'))}</div></div>
      ${pcan('team') ? `<button class="btn pri" id="tadd">${esc(tr('إضافة عضو'))}</button>` : ''}</div>
    ${tbl([{ t: 'اسم المستخدم', h: a => `<b dir="ltr">${esc(a.username || a.email)}</b>` + (a.is_me ? ` <span class="badge info">${esc(tr('أنت'))}</span>` : '') },
      { t: 'آخر دخول', h: a => a.last_sign_in ? `<span class="num">${esc(saT(a.last_sign_in).slice(0, 10))}</span>` : '—' },
      { t: 'الصلاحيات', h: a => a.is_super ? `<span class="badge info">${esc(tr('مالك المنصة: كل الصلاحيات'))}</span>`
          : (a.perms || []).length ? `<div class="row" style="gap:4px;flex-wrap:wrap;max-width:420px">${PPERMS.filter(([k]) => a.perms.includes(k)).map(([, t]) => `<span class="badge" style="white-space:normal">${esc(tr(t))}</span>`).join('')}</div>` : `<span class="muted small">${esc(tr('عرض فقط'))}</span>` },
      { t: 'التحقق بخطوتين', h: a => `<span class="badge ${a.mfa ? 'ok' : 'wait'}">${esc(tr(a.mfa ? 'مفعّل' : 'غير مفعّل'))}</span>` },
      { t: 'كلمة المرور', h: a => a.must_change ? `<span class="badge wait">${esc(tr('مؤقتة'))}</span>` : `<span class="muted small">${esc(tr('خاصة به'))}</span>` }], rows, { empty: 'لا يوجد أعضاء', onRow: true })}
    <p class="muted small">${esc(tr((S.pme || {}).super ? 'اضغط على عضو لتحديد صلاحياته أو إعادة تعيين كلمة مروره أو حذفه من الفريق.' : pcan('team') ? 'اضغط على عضو لإعادة تعيين كلمة مروره أو حذفه من الفريق. الصلاحيات يحددها مالك المنصة.' : 'إدارة الفريق وصلاحياته لمالك المنصة.'))}</p>`;
  if ($('#tadd', page)) $('#tadd', page).onclick = () => {
    const pw = tempPw();
    modal(tr('إضافة عضو لفريق وعد'), `<div class="fg">${field('اسم المستخدم (إنجليزي، بدون مسافات)', '<input name="user" required dir="ltr" autocapitalize="none" spellcheck="false" placeholder="sara">')}
        ${field('كلمة المرور المؤقتة', `<input name="pw" required dir="ltr" value="${esc(pw)}">`)}</div>
        ${(S.pme || {}).super ? `<h3 style="margin:12px 0 6px">${esc(tr('الصلاحيات'))}</h3><div style="display:grid;gap:6px">${PPERMS.map(([k, t]) => `<label class="row" style="gap:8px"><input type="checkbox" name="pp_${k}" style="width:auto"> ${esc(tr(t))}</label>`).join('')}</div><p class="muted small">${esc(tr('بدون صلاحيات يرى اللوحة فقط.'))}</p>` : ''}`, {
      ok: 'إضافة', onOk: async f => {
        const u = (f.user || '').trim().toLowerCase();
        if (!/^[a-z0-9._-]{3,30}$/.test(u)) throw new Error('اسم المستخدم من 3 إلى 30 حرفا إنجليزيا أو رقما');
        if ((f.pw || '').length < 8) throw new Error('كلمة المرور 8 أحرف على الأقل');
        const r = await authApi.createStaff(adminEmail(u), f.pw);
        if (r.existed) throw new Error('اسم المستخدم محجوز، اختر اسما آخر');
        await db.rpc('platform_add_admin', { p_username: u });
        const pp = PPERMS.map(([k]) => k).filter(k => f['pp_' + k]); if (pp.length && (S.pme || {}).super) await db.rpc('platform_set_perms', { p_username: u, p_perms: pp });
        setTimeout(() => { modal(tr('تمت إضافة العضو'), credsBox(u, f.pw)); platformView(); }, 0);
      } });
  };
  bindRows(page, rows, a => {
    if (a.is_me) return changePasswordView(false);
    if (!pcan('team') && !(S.pme || {}).super) return toast(tr('إدارة الفريق لمالك المنصة فقط'));
    if (a.is_super) return toast(tr('حساب مالك المنصة لا يُعدّل إلا منه'));
    if (!a.username) return toast(tr('هذا الحساب يدخل بالبريد'));
    const pw = tempPw();
    const d = modal(tr('عضو الفريق') + ': ' + a.username, `<div class="fg">${field('كلمة مرور مؤقتة جديدة', `<input name="pw" required dir="ltr" value="${esc(pw)}">`)}</div>
      ${(S.pme || {}).super ? `<h3 style="margin:14px 0 6px">${esc(tr('الصلاحيات'))}</h3><div class="muted small" style="margin-bottom:6px">${esc(tr('كل الأعضاء يرون المنشآت ويسجلون التواصل معها. اختر ما يُسمح له بتعديله.'))}</div>
        <div style="display:grid;gap:6px">${PPERMS.map(([k, t]) => `<label class="row" style="gap:8px"><input type="checkbox" data-pp="${k}"${(a.perms || []).includes(k) ? ' checked' : ''}> ${esc(tr(t))}</label>`).join('')}</div>
        <button type="button" class="btn sm pri" id="tpp" style="margin-top:8px">${esc(tr('حفظ الصلاحيات'))}</button>` : ''}
      <div class="row" style="gap:6px;margin-top:12px;flex-wrap:wrap"><button type="button" class="btn sm danger" id="trm">${esc(tr('حذف من الفريق'))}</button></div>`, {
      ok: 'إعادة تعيين كلمة المرور', onOk: async f => {
        await db.rpc('platform_reset_admin_password', { p_username: a.username, p_password: f.pw });
        setTimeout(() => { modal(tr('تم تعيين كلمة مرور مؤقتة'), credsBox(a.username, f.pw)); platformView(); }, 0);
      } });
    if ($('#tpp', d)) $('#tpp', d).onclick = async () => { try { await db.rpc('platform_set_perms', { p_username: a.username, p_perms: $$('[data-pp]', d).filter(x => x.checked).map(x => x.dataset.pp) }); $('#dlg').close(); toast(tr('تم الحفظ')); } catch (e) { toast(e.message); } platformView(); };
    $('#trm', d).onclick = async () => {
      if (!(await confirmBox(tr('حذف من الفريق'), tr('لن يستطيع دخول اللوحة بعد الحذف.') + ' ' + a.username, tr('حذف')))) return;
      try { await db.rpc('platform_remove_admin', { p_username: a.username }); toast(tr('تم الحذف')); } catch (e) { toast(e.message); } platformView();
    };
  });
};

/* ---------- deleting a company that left (0101): never automatic; 60 days after the end it waits for the admin ---------- */
function purgeCard(c, q) {
  if (!(q || c.status === 'suspended' || c.status === 'pending')) return `<div class="card" style="margin-top:14px"><h2>${esc(tr('حذف بيانات المنشأة'))}</h2><p class="small" style="margin:0">${esc(tr('اشتراك المنشأة ساري فلا موعد لحذفها. إن انتهى ولم يُجدَّد يظهر هنا موعد قرار الحذف بعد 60 يوما، وللحذف بطلب المالك أوقف المنشأة أولا.'))}</p></div>`;
  const warned = q && q.warned ? (q.warned === 2 ? tr('أُرسل للمالك التنبيهان: قبل 30 يوما وقبل 7 أيام.') : tr('أُرسل للمالك التنبيه الأول قبل 30 يوما.')) : '';
  return `<div class="card" id="purgecard" style="margin-top:14px"><h2>${esc(tr('حذف بيانات المنشأة'))}</h2>
    <p class="muted small" style="margin-top:0">${q ? `${esc(tr('انتهت في'))} <span class="num">${esc(q.ended_on)}</span> · ${esc(tr(q.due ? 'حان موعد قرار الحذف منذ' : 'موعد قرار الحذف'))} <span class="num">${esc(q.purge_on)}</span>. ${esc(warned)}`
      : esc(tr('المنشأة موقوفة أو لم تُقبل بعد، فيمكن حذفها عند طلب المالك.'))}</p>
    <p class="small" style="margin-top:0">${esc(tr('الحذف نهائي: تُحذف كل بيانات المنشأة وحسابات دخول موظفيها، ويبقى في وعد سجل مختصر بالحذف ودفعات الاشتراك فقط. النسخ الاحتياطية المشفّرة تُمسح تلقائيا خلال 30 يوما.'))}</p>
    <div class="row" style="gap:6px;flex-wrap:wrap">${q && pcan('subs') ? `<button class="btn" id="pext">${esc(tr('تمديد المهلة 30 يوما'))}</button>` : ''}${pcan('purge') ? `<button class="btn danger" id="ppurge">${esc(tr('حذف المنشأة نهائيا…'))}</button>` : `<span class="muted small">${esc(tr('الحذف النهائي لمالك المنصة فقط.'))}</span>`}</div></div>`;
}
function bindPurge(page, c) {
  if ($('#pext', page)) $('#pext', page).onclick = async () => { const d = await db.rpc('platform_purge_extend', { p_company: c.company_id, p_days: 30 }); toast(tr('موعد قرار الحذف الجديد') + ' ' + d); platformView(); };
  if ($('#ppurge', page)) $('#ppurge', page).onclick = () => modal(tr('حذف المنشأة نهائيا'), `
    <div class="err" style="margin-bottom:10px">${esc(tr('لا يمكن التراجع عن هذا الحذف. تأكد أن المالك نزّل نسخة من بياناته قبل الحذف.'))}</div>
    <p>${esc(tr('للتأكيد اكتب اسم المنشأة كما هو:'))} <b>${esc(uN(c.name))}</b></p>
    <div class="fg">${field('اسم المنشأة', inp('confirm', '', 'autocomplete="off"'), 'wide')}${field('السبب', `<select name="reason">${['انتهت ولم تُجدَّد', 'طلب المالك', 'طلب لم يُقبل'].map(x => opt(x, tr(x), '')).join('')}</select>`, 'wide')}</div>`,
    { ok: tr('حذف نهائي'), onOk: async f => {
      if ((f.confirm || '').trim() !== c.name.trim()) throw new Error('اكتب اسم المنشأة كما هو للتأكيد');
      await db.rpc('platform_company_purge', { p_company: c.company_id, p_confirm: f.confirm, p_reason: f.reason });
      toast(tr('حُذفت المنشأة نهائيا')); location.hash = '#/companies'; } });
}
// the export's attachments kept in Storage (0198): the files function signs them for the team member who made this export, with the
// export's own key (0270, WAD-27: they were listed as «not included»). Links are asked 100 rows at a time and table by table.
function adminExportFiles(d) {
  const key = d.file_key, links = {}, asked = {};
  if (!key) return null;
  return async (t, r) => {   // links last 5 minutes: each group of 100 is asked when its first file is reached
    const ids = ((d.tables || {})[t] || []).filter(x => x && x.path && !x.data).map(x => x.id), k = t + ':' + Math.floor(ids.indexOf(r.id) / 100);
    if (!asked[k]) { asked[k] = true; const i = Math.floor(ids.indexOf(r.id) / 100) * 100;
      const res = await fnCall('files', { action: 'export_files', key, table: t, ids: ids.slice(i, i + 100) }).catch(() => ({}));
      (res.files || []).forEach(x => { links[t + ':' + x.id] = x.url; }); }
    const u = links[t + ':' + r.id]; if (!u) throw new Error(tr('المرفق غير موجود'));
    const res = await fetch(u).catch(() => null); if (!res || !res.ok) throw new Error(tr('تعذّر تحميل المرفق، حاول مرة أخرى'));
    return new Uint8Array(await res.arrayBuffer());
  };
}
// the complete JSON carries the stored files as base64 like the owner's own export; a file that cannot be read is named
async function adminExportJsonFiles(d, getFile) {
  if (!getFile) return;
  for (const [t, rows] of Object.entries(d.tables || {})) if (Array.isArray(rows)) for (const r of rows) if (r && r.path && !r.data && 'file_name' in r) {
    try { const u = await getFile(t, r); let b = ''; for (let i = 0; i < u.length; i += 0x8000) b += String.fromCharCode.apply(null, u.subarray(i, i + 0x8000)); r.data = btoa(b); }
    catch (e) { r.data_missing = true; } }
}
// export of a company's data: the company owner approves inside Waad first (0210), the approval allows one export within 48
// hours, everything is logged and the owner is e-mailed (0102)
async function adminExport(c) {
  const rq = await db.rpc('platform_export_requests', { p_company: c.company_id }).catch(() => []);
  const live = rq.find(r => r.status === 'approved' && Date.now() - new Date(r.decided_at) < 48 * 36e5), pend = rq.find(r => r.status === 'pending');
  const ST = { pending: 'بانتظار رد المالك', approved: 'وافق المالك', refused: 'رفض المالك', used: 'صُدّرت', withdrawn: 'سُحب' };
  const hist = rq.length ? `<details class="small" style="margin-top:8px"><summary>${esc(tr('الطلبات السابقة'))}</summary>${rq.map(r => `<div>${esc(tr(ST[r.status] || r.status))} · <span class="num">${esc(saT(r.requested_at).slice(0, 10))}</span> · ${esc(uN(r.reason))}</div>`).join('')}</details>` : '';
  if (live) return modal(tr('تصدير بيانات المنشأة بموافقة المالك'), `<p class="small" style="margin-top:0"><b>${esc(uN(c.name))}</b> · ${esc(tr('وافق'))} ${esc(uT(live.decided_name) || '')} <span class="num">${esc(saT(live.decided_at))}</span></p>
    <p class="small">${esc(uN(live.reason))}</p><p class="small muted">${esc(tr('الموافقة لتصدير واحد خلال 48 ساعة. سلّم الملف للمالك وحده.'))}</p>
    <div class="fg">${field('الصيغة', `<select name="fmt">${opt('zip', tr('ملفات Excel لكل قسم مع المرفقات (ZIP)'), 'zip')}${opt('json', tr('ملف JSON كامل'), 'zip')}</select>`, 'wide')}</div><div id="exprog" hidden></div>${hist}`,
    { ok: tr('تصدير'), onOk: async f => {
      const say = expSay($('#exprog')), d = await exportFetch('waad:' + c.company_id + S.session.user.id, () => db.rpc('platform_export_start', { p_company: c.company_id, p_reason: '', p_files: true }), say.rows).catch(e => { say.stop('waad:' + c.company_id + S.session.user.id); throw e; }), base = 'waad-' + (d.company_code || 'company') + '-' + today();
      const getFile = adminExportFiles(d); delete d.file_key; say.pack();   // the key fetches this export's stored files only; it is not written into the file
      if (f.fmt === 'json') { await adminExportJsonFiles(d, getFile); anSave(exportJson(d), base + '.json'); }
      else anSave(await exportZip(d, c.name, getFile), base + '.zip');
      toast(tr('تم التصدير، وسيصل المالك إيميل بذلك')); } });
  if (pend) return modal(tr('طلب تصدير بانتظار المالك'), `<p class="small" style="margin-top:0"><b>${esc(uN(c.name))}</b> · <span class="num">${esc(saT(pend.requested_at))}</span></p>
    <p class="small">${esc(uN(pend.reason))}</p><p class="small muted">${esc(tr('يرى المالك الطلب في إعدادات المنشأة وتنبيهاته، ويصله إيميل. لا يمكن التصدير قبل موافقته.'))}</p>${hist}`,
    { ok: tr('سحب الطلب'), onOk: async () => { await db.rpc('platform_export_withdraw', { p_id: pend.id }); toast(tr('سُحب الطلب')); } });
  modal(tr('طلب موافقة المالك على تصدير بياناته'), `<p class="small" style="margin-top:0">${esc(tr('لا يُصدَّر شيء إلا بموافقة مالك المنشأة من داخل وعد. اكتب السبب كما سيقرؤه.'))} <b>${esc(uN(c.name))}</b></p>
    <div class="fg">${field('السبب', `<textarea name="reason" rows="2" maxlength="300" required placeholder="${esc(tr('مثلا: طلبتَ اليوم بالهاتف نسخة كاملة من بياناتك'))}"></textarea>`, 'wide')}</div>${hist}`,
    { ok: tr('أرسل الطلب للمالك'), onOk: async f => {
      if ((f.reason || '').trim().length < 5) throw new Error('اكتب سبب التصدير كما سيقرؤه المالك');
      await db.rpc('platform_export_request', { p_company: c.company_id, p_reason: f.reason }); toast(tr('أُرسل الطلب، وتقدر تصدّر بعد موافقة المالك')); } });
}
async function exportsLog() {
  const rows = await db.rpc('platform_exports_log');
  modal(tr('سجل التصدير'), `<p class="muted small" style="margin-top:0">${esc(tr('كل تصدير لبيانات منشأة من لوحة الإدارة، ولا يمكن حذفه أو تعديله.'))}</p>
    ${tbl([{ t: 'المنشأة', h: r => esc(r.company_name) }, { t: 'التاريخ', h: r => `<span class="num">${esc(saT(r.at))}</span>` },
      { t: 'بواسطة', h: r => `<span dir="ltr">${esc(r.by_email || '')}</span>` }, { t: 'السبب', h: r => esc(uN(r.reason)) },
      { t: 'إيميل المالك', h: r => r.notified_at ? `<span class="badge ok">${esc(tr('أُرسل'))}</span>` : `<span class="badge wait">${esc(tr('بالانتظار'))}</span>` }], rows, { empty: 'لا يوجد أي تصدير' })}`, { wide: true });
}
async function deletionsLog() {
  const rows = await db.rpc('platform_deletions');
  modal(tr('سجل المنشآت المحذوفة'), `<p class="muted small" style="margin-top:0">${esc(tr('يثبت أن البيانات حُذفت ومتى، دون أي بيانات من داخل المنشأة.'))}</p>
    ${tbl([{ t: 'المنشأة', h: r => esc(r.company_name) }, { t: 'انتهت', h: r => `<span class="num">${esc(r.ended_on || '—')}</span>` },
      { t: 'حُذفت', h: r => `<span class="num">${esc(saT(r.deleted_at))}</span><div class="small muted" dir="ltr">${esc(r.deleted_by_email || '')}</div>` },
      { t: 'السبب', h: r => esc(tr(r.reason || '—')) }, { t: 'حسابات الدخول', r: 1, h: r => r.users_removed }], rows, { empty: 'لم تُحذف أي منشأة' })}`, { wide: true });
}

/* ---------- home: what needs the team today ---------- */
PV.home = async page => {
  const [cosAll, st, visits, pays, tks, pq, opw, pk, ka, sra] = await Promise.all([db.rpc('platform_companies'), db.rpc('platform_get_settings'),
    db.rpc('platform_site_stats', { p_days: 7 }).catch(() => []), db.rpc('platform_payments_list', { p_from: MONTH0(), p_to: today() }).catch(() => []), db.rpc('platform_tickets', { p_status: 'open' }).catch(() => []),
    db.rpc('platform_purge_queue').catch(() => []), db.rpc('platform_owner_pw_requests').catch(() => []), db.rpc('platform_contracts_current').catch(() => []), db.rpc('platform_contracts_archived').catch(() => []), db.rpc('platform_site_requests', { p_status: null }).catch(() => [])]);   // 0218, 0300, 0301: owners who forgot their password (support permission)
  const rows = cosAll.filter(c => !c.sandbox_of), srq = sra.filter(r => r.status === 'new'), srd = srDue(sra);
  const purgeDue = pq.filter(x => x.due).map(x => Object.assign({}, cosAll.find(c => c.company_id === x.company_id) || { company_id: x.company_id, name: x.name }, { ended_on: x.ended_on, purge_on: x.purge_on }));
  const t0 = today(), pending = rows.filter(c => c.status === 'pending');
  const trialEnd = rows.filter(c => c.status === 'trial' && subEnd(c) && subEnd(c) >= t0 && subEnd(c) <= dayAgo(-3));   // 0407: the day it really stops, with the extension
  const subEnd7 = rows.filter(c => c.status === 'active' && subEnd(c) && subEnd(c) >= t0 && subEnd(c) <= dayAgo(-7));
  const inGrace = rows.filter(c => c.phase === 'grace');   // 0351: past the end, everything still open
  const ended = rows.filter(c => subState(c)[1] === 'bad' && c.status !== 'suspended');
  const kEnd = pcEnding(pk, rows);   // 0300: paper contracts ending within 30 days
  const sum = (a, k) => a.reduce((x, r) => x + (+r[k] || 0), 0);
  const list = (title, sub, items, cols) => `<div class="card"><h2>${esc(tr(title))} <span class="badge${items.length ? ' info' : ''} num">${items.length}</span></h2>
    ${items.length ? (sub ? `<p class="muted small" style="margin-top:0">${esc(tr(sub))}</p>` : '') + tbl(cols, items, { onRow: true, cards: true }) : `<p class="muted small" style="margin:0">${esc(tr('لا يوجد شيء'))}</p>`}</div>`;   // an empty list is one quiet line
  const nameCol = { t: 'المنشأة', h: c => esc(uN(c.name)) + `<div class="small muted" dir="ltr">${esc(c.owner_email || '—')}</div>` };
  const endCol = { t: 'ينتهي', h: c => `<span class="num">${esc(subEnd(c) || '')}</span>` }, actCol = { t: '', h: c => `<div class="row" style="gap:4px">${quickBtns(c)}</div>` };
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('الرئيسية'))}</h1><div class="muted">${esc(tr('ما يحتاج متابعتك اليوم، وأهم الأرقام.'))}</div></div></div>
    ${opwCard(opw)}
    <div class="grid" style="margin-bottom:14px">${pkpi('بانتظار القبول', pending.length)}${pkpi('طلبات العروض الجديدة', srq.length).replace('<div class="card kpi">', `<a class="card kpi" href="#/requests" style="color:inherit;text-decoration:none${srq.length ? ';border-color:var(--accent)' : ''}">`).replace(/<\/div>$/, '</a>')}${pkpi('طلبات دعم مفتوحة', tks.length).replace('<div class="card kpi">', `<a class="card kpi" href="#/support" style="color:inherit;text-decoration:none${tks.length ? ';border-color:var(--accent)' : ''}">`).replace(/<\/div>$/, '</a>')}${pkpi('طلبات مبيعات مفتوحة', tks.filter(t => t.kind === 'sales').length).replace('<div class="card kpi">', `<a class="card kpi" href="#/support" data-tksales style="color:inherit;text-decoration:none${tks.some(t => t.kind === 'sales') ? ';border-color:var(--accent)' : ''}">`).replace(/<\/div>$/, '</a>')}${pkpi('منشآت مشتركة', rows.filter(c => c.status === 'active' && subState(c)[1] !== 'bad').length)}
      ${pkpi('تجارب شغّالة', rows.filter(c => c.status === 'trial' && subState(c)[1] !== 'bad').length)}${pkpi('إيرادات هذا الشهر', money0(sum(pays, 'amount')))}
      ${pkpi('زيارات الموقع (7 أيام)', sum(visits, 'visits'))}${pkpi('ضغطات طلب العرض (7 أيام)', sum(visits, 'cta'))}</div>
    <div class="g2p">
      ${list('طلبات تنتظر قبولك', 'اقبلها كتجربة بضغطة، أو افتح المنشأة لتختار اشتراك ومدة.', pending, [nameCol, { t: 'التسجيل', h: c => `<span class="num">${esc(saT(c.created_at).slice(0, 10))}</span>` }, actCol])}
      ${list('تجارب تنتهي خلال 3 أيام', 'تواصل معهم قبل ما تنتهي.', trialEnd, [nameCol, endCol, actCol])}
      ${list('اشتراكات تنتهي خلال 7 أيام', 'ذكّرهم بالتجديد.', subEnd7, [nameCol, endCol, actCol])}
      ${list('في فترة السماح', 'انتهت مدتها أو تأخر قسطها، وما زالت تعمل بكامل الصلاحيات حتى نهاية المهلة. تواصل معها الآن.', inGrace, [nameCol, { t: 'نهاية المهلة', h: c => `<span class="num">${esc(c.grace_until || '')}</span>` },
        { t: 'التواصل', h: c => `<div class="row" style="gap:4px;flex-wrap:wrap">${phoneBtns(c.owner_phone)}</div>` }, actCol])}
      ${list('انتهت ولم تُجدَّد', 'انتهت مهلتها وصارت للقراءة فقط، وبياناتها محفوظة. تواصل معهم قبل موعد قرار الحذف (60 يوما بعد الانتهاء).', ended, [nameCol, endCol,
        { t: 'قرار الحذف', h: c => { const q = pq.find(x => x.company_id === c.company_id); if (!q) return '—'; const n = daysLeft(q.purge_on);
          return `<span class="num">${esc(q.purge_on)}</span><div class="small ${n <= 7 ? 'bad' : 'muted'}">${n > 0 ? `<span class="num">${n}</span> ` + esc(tr('يوم متبقي')) : esc(tr('حان موعده'))}</div>`; } },
        { t: 'التواصل', h: c => `<div class="row" style="gap:4px;flex-wrap:wrap">${phoneBtns(c.owner_phone)}${c.owner_email ? `<a class="btn sm" href="${esc(gmailTo(c.owner_email, 'وعد: ' + c.name))}" target="_blank" rel="noopener">${esc(tr('إيميل'))}</a>` : ''}</div>` }, actCol])}
      ${purgeDue.length ? list('بانتظار قرار الحذف', 'مرّ 60 يوما على انتهائها دون تجديد، ونبّهنا المالك قبلها بالإيميل. لا يُحذف شيء إلا بقرارك: افتح المنشأة واحذفها أو مدّد المهلة.', purgeDue,
        [nameCol, { t: 'انتهت', h: c => `<span class="num">${esc(c.ended_on)}</span>` }]) : ''}
      ${list('عقود تنتهي خلال 30 يوما', 'جهّز عقد التجديد الورقي وتواصل مع العميل لتوقيعه.', kEnd, [nameCol, { t: 'رقم العقد', h: c => `<span class="num" dir="auto">${esc(c.contract_no)}</span>` },
        { t: 'ينتهي', h: c => `<span class="num">${esc(c.ends_on)}</span><div class="small muted">${esc(tr('باقي'))} ${esc(arCount(daysLeft(c.ends_on), 'يوم'))}</div>` }])}
      ${ka.length ? `<div class="card"><h2>${esc(tr('عقود منشآت محذوفة'))} <span class="badge num">${ka.length}</span></h2><p class="muted small">${esc(tr('تبقى العقود الموقّعة وصورها بعد حذف المنشأة نهائيا، للاطلاع فقط.'))}</p>
        ${tbl([{ t: 'المنشأة', h: k => `<b data-nt>${esc(k.name || '—')}</b>` }, { t: 'رقم العقد', h: k => `<span class="num" dir="auto">${esc(k.contract_no)}</span>` },
          { t: 'المدة', h: k => `<span class="num">${esc(k.starts_on)}</span> ← ${k.ends_on ? `<span class="num">${esc(k.ends_on)}</span>` : esc(tr('بدون نهاية'))}` },
          { t: 'الصورة الموقّعة', h: k => k.files.length ? k.files.map(x => `<a href="#" data-pcf="${esc(x.id)}">${esc(x.file_name)}</a>`).join('<br>') : '—' }], ka)}</div>` : ''}</div>`;
  const all = [...pending, ...trialEnd, ...subEnd7, ...inGrace, ...ended];
  $$('.g2p .card', page).forEach((card, i) => bindRows(card, [pending, trialEnd, subEnd7, inGrace, ended, ...(purgeDue.length ? [purgeDue] : []), kEnd][i] || [], c => { location.hash = '#/company/' + c.company_id + (purgeDue.includes(c) ? '/data' : ''); }));
  bindQuick(page, all, st);
  bindOwnerPw(page, opw);
  $$('[data-pcf]', page).forEach(a => a.onclick = async ev => { ev.preventDefault(); ev.stopPropagation();   // 0301: scans of deleted companies' contracts
    try { const f = await fileBytes('platform_contract_files', a.dataset.pcf); const u = URL.createObjectURL(new Blob([f.u], { type: f.mime || 'application/octet-stream' }));
      if (!window.open(u, '_blank', 'noopener')) anSave(new Blob([f.u], { type: f.mime }), f.name || 'contract'); setTimeout(() => URL.revokeObjectURL(u), 60000); } catch (e) { toast(e.message); } });
  if (srd.length) { const el = document.createElement('div'); el.className = 'card'; el.id = 'psrd';   // 0393: today's sales follow-ups, first on the page
    el.innerHTML = `<h2>${esc(tr('متابعات المبيعات اليوم'))} <span class="badge info num">${srd.length}</span></h2>` + tbl([0, 3, 6].map(k => srCols()[k]), srd, { onRow: true, search: false });
    bindRows(el, srd, r => srForm(r).catch(e => toast(e.message))); $('.g2p', page).prepend(el); }
  $$('.g2p a.btn', page).forEach(a => a.addEventListener('click', ev => ev.stopPropagation()));
  { const a = $('[data-tksales]', page); if (a) a.onclick = () => { LS.set('waad.tkf', 'open'); LS.set('waad.tks', 'sales'); }; }   // 0302: the sales-requests card opens the support list filtered   // contact links do not open the company
};

/* ---------- 0218: an owner forgot his password. Call him on the phone registered for the company; only after confirming it is him,
   issue a temporary password and send it to the same phone. He must change it at sign-in, is e-mailed, and his access log shows it. ---------- */
function opwCard(rows) {
  if (!rows.length) return '';
  return `<div class="card" id="opwc"><h2>${esc(tr('مالك نسي كلمة المرور'))} <span class="badge info num">${rows.length}</span></h2>
    <p class="muted small" style="margin-top:0">${esc(tr('اتصل بالمالك على جواله المسجّل في المنشأة وتأكد أنه هو قبل إصدار كلمة مؤقتة، وأرسلها لنفس الجوال. الطلب صالح 24 ساعة.'))}</p>
    ${rows.map(r => `<div class="card" style="margin:8px 0;padding:12px" data-opw="${esc(r.id)}"><div class="row" style="justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap">
      <div><b>${esc(uN(r.name))}</b>${r.companies > 1 ? ` <span class="small muted">+<span class="num">${r.companies - 1}</span> ${esc(tr('منشأة أخرى'))}</span>` : ''}<div class="small muted" dir="ltr">${esc(r.owner_email || '')}</div>
        <div class="small"><span class="num">${esc(saT(r.created_at))}</span> · ${r.mfa ? `<span class="badge ok">${esc(tr('مفعّل التحقق بخطوتين'))}</span>` : `<span class="badge warn">${esc(tr('غير مفعّل التحقق بخطوتين'))}</span>`}</div></div>
      <div class="row" style="gap:4px">${r.owner_phone ? phoneBtns(r.owner_phone) : `<span class="bad small">${esc(tr('لا يوجد جوال مسجّل: لا تُصدر كلمة'))}</span>`}</div></div>
      <label class="small" style="display:flex;gap:6px;align-items:center;margin-top:8px"><input type="checkbox" data-opwok> ${esc(tr('اتصلت بالمالك على جواله المسجّل وتأكدت أنه هو'))}</label>
      <div class="row" style="gap:6px;margin-top:6px"><button class="btn sm pri" data-opwr disabled>${esc(tr('إصدار كلمة مؤقتة'))}</button><button class="btn sm" data-opwd>${esc(tr('تجاهل'))}</button></div></div>`).join('')}</div>`;
}
function pTempPw() { const A = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789', r = crypto.getRandomValues(new Uint32Array(8)); let p = ''; for (const x of r) p += A[x % A.length]; return p; }
function bindOwnerPw(page, rows) {
  $$('[data-opw]', page).forEach(box => {
    const r = rows.find(x => x.id === box.dataset.opw), ok = $('[data-opwok]', box), go = $('[data-opwr]', box);
    ok.onchange = () => { go.disabled = !ok.checked || !r.owner_phone; };
    $('[data-opwd]', box).onclick = async () => { try { await db.rpc('platform_owner_pw_dismiss', { p_id: r.id }); platformView(); } catch (e) { toast(e.message); } };
    go.onclick = async () => {
      const pw = pTempPw(); let mail;
      try { mail = await db.rpc('platform_owner_pw_reset', { p_id: r.id, p_password: pw }); } catch (e) { return toast(e.message); }
      const msg = tr('بيانات دخولك لنظام وعد') + ' (' + r.name + '):\n' + tr('الرابط') + ': ' + APP_URL + '\n' + tr('البريد الإلكتروني للدخول') + ': ' + mail + '\n' + tr('كلمة المرور المؤقتة') + ': ' + pw + '\n' + tr('سيُطلب منك تغييرها عند أول دخول.');
      await platformView();
      setTimeout(() => modal(tr('كلمة مؤقتة للمالك'), `<div class="tw"><table><tbody><tr><td class="muted">${esc(tr('البريد الإلكتروني للدخول'))}</td><td dir="ltr"><b>${esc(mail)}</b></td></tr>
        <tr><td class="muted">${esc(tr('كلمة المرور المؤقتة'))}</td><td class="num" style="font-weight:700;font-size:17px">${esc(pw)}</td></tr></tbody></table></div>
        <p class="muted small">${esc(tr('لن تظهر مجددا. أرسلها لجوال المالك المسجّل فقط.'))}</p>
        <div class="row" style="justify-content:center"><a class="btn pri" id="opwwa" target="_blank" rel="noopener" href="${esc(waTo(r.owner_phone) + '?text=' + encodeURIComponent(msg))}">${esc(tr('إرسال واتساب للمالك'))}</a></div>`, { ok: 'تم' }), 80);
    };
  });
}

/* ---------- one company: subscription, quick actions, payments, notes, history ---------- */
// 0350: one subscription for a group: how many companies the contract covers, and which ones it covers now
async function platGroupCard(box, page, c) {
  const g = await db.rpc('platform_group_of', { p_company: c.company_id }).catch(() => null); if (!g || !box) return;
  const me = g.companies.find(x => x.id === c.company_id) || {}, full = g.max == null || g.covered >= g.max, ed = pcan('subs');
  const lead = g.lead === c.company_id, others = g.lead && !lead && g.covered > 1;
  box.hidden = false;
  box.innerHTML = `<h2>${esc(tr('اشتراك المجموعة'))}: <span data-nt>${esc(g.name)}</span></h2>
    <p class="muted small" style="margin-top:0">${esc(tr('اكتب عدد المنشآت المتفق عليه في العقد، ومعها المنشأة التي تدفع. الفرعية التي يضيفها المالك ضمن العدد تعمل فورا بباقة المجموعة وتاريخ نهايتها، والزائدة تنتظر قبولك. مساحة الملفات وحد الموظفين مشتركة بينها كلها، ولا تزيد بإضافة فرعية.'))}</p>
    ${me.covered ? `<p><span class="badge ok">${esc(tr('ضمن اشتراك المجموعة'))}</span> ${esc(tr('تدفع عنها'))} <a href="#/company/${esc(g.lead)}" data-nt>${esc(g.lead_name || '')}</a></p>`
      : others ? `<p>${esc(tr('تدفع عن المجموعة'))} <a href="#/company/${esc(g.lead)}" data-nt>${esc(g.lead_name || '')}</a></p>`
      : !ed ? '' : g.can_lead ? `<form id="pgf" class="row" style="gap:8px;flex-wrap:wrap;align-items:flex-end">${field('عدد المنشآت المتفق عليه (فارغ = كل فرعية تنتظر قبولك)', inp('max', g.max ?? '', 'type="number" min="1" max="100"'))}<button class="btn pri" id="pgb">${esc(tr('حفظ'))}</button></form><div id="pge"></div>`
      : `<p class="note small">${esc(tr('فعّل اشتراك المنشأة التي تدفع بباقة «مؤسسات»، ثم حدد العدد من صفحتها.'))}</p>`}
    ${g.max ? `<p class="small">${esc(tr('مشمول الآن'))} <b class="num">${g.covered}</b> ${esc(tr('من أصل'))} <b class="num">${g.max}</b></p>
      <dl class="pdl" id="pgbill" style="margin-bottom:12px"><dt>${esc(tr('موظفو المنشآت المشمولة'))}</dt><dd><b class="num">${g.employees}</b>${g.included ? ` · ${esc(tr('المشمول في الباقة'))} <span class="num">${g.included}</span>` : ''}</dd>
        ${g.month != null ? `<dt>${esc(tr('السعر الشهري حسب عدد الموظفين'))}</dt><dd><b class="num">${money0(g.month)}</b>${g.included && g.employees > g.included ? ` · <span class="badge warn">${esc(tr('موظفون إضافيون'))} <span class="num">${g.employees - g.included}</span> × <span class="num">${money0(g.extra)}</span></span>` : ''}</dd>` : ''}
        <dt>${esc(tr('مساحة الملفات المشتركة'))}</dt><dd><span class="num">${(n0(g.bytes) / 1073741824).toFixed(2)}</span>${g.limit_mb ? ` ${esc(tr('من أصل'))} <span class="num">${+(g.limit_mb / 1024).toFixed(1)}</span>` : ''} ${esc(tr('جيجابايت'))}</dd></dl>` : ''}
    ${tbl([{ t: 'المنشأة', h: x => `<a href="#/company/${esc(x.id)}" data-nt>${esc(x.name)}</a>${x.lead ? ` <span class="badge info">${esc(tr('تدفع عن المجموعة'))}</span>` : ''}` },
      { t: 'الحالة', h: x => { const [t, k] = SUB_ST[x.status] || [x.status || '—', '']; return `<span class="badge ${k}">${esc(tr(t))}</span>${x.covered ? ` <span class="small muted">${esc(tr('ضمن اشتراك المجموعة'))}</span>` : ''}`; } },
      { t: '', h: x => !ed || x.lead || !g.lead ? '' : x.covered ? `<button type="button" class="btn sm" data-pgu="${esc(x.id)}">${esc(tr('فصل باشتراك مستقل'))}</button>` : full ? '' : `<button type="button" class="btn sm pri" data-pgc="${esc(x.id)}">${esc(tr('ضم لاشتراك المجموعة'))}</button>` }], g.companies, {})}`;
  if (me.covered) ['#csub', '#cplan', '#cpay', '[data-q=extend]'].forEach(s => $$(s, page).forEach(b => b.hidden = true));   // changed on the paying company
  if ($('#pgf', box)) $('#pgf', box).onsubmit = async e => { e.preventDefault(); const f = formData(e.target);
    try { await busy($('#pgb', box), () => db.rpc('platform_group_set', { p_company: c.company_id, p_max: f.max ? +f.max : null })); toast(tr('تم الحفظ')); platformView(); } catch (er) { showErr($('#pge', box), er); } };
  const nm = i => (g.companies.find(x => x.id === i) || {}).name || '';
  $$('[data-pgc]', box).forEach(b => b.onclick = async () => { if (!(await confirmBox(tr('ضم لاشتراك المجموعة'), nm(b.dataset.pgc) + ': ' + tr('تأخذ باقة المجموعة وتاريخ نهايتها بدل اشتراكها الحالي، وتُحسب من العدد المتفق عليه.'), tr('ضم')))) return;
    try { await db.rpc('platform_group_cover', { p_company: b.dataset.pgc }); toast(tr('تم الحفظ')); platformView(); } catch (e) { toast(e.message); } });
  $$('[data-pgu]', box).forEach(b => b.onclick = async () => { if (!(await confirmBox(tr('فصل باشتراك مستقل'), nm(b.dataset.pgu) + ': ' + tr('تبقى تعمل بالباقة والتاريخ نفسهما باشتراك مستقل ومساحة خاصة بها، ثم تعدّله أنت.'), tr('فصل')))) return;
    try { await db.rpc('platform_group_uncover', { p_company: b.dataset.pgu }); toast(tr('تم الحفظ')); platformView(); } catch (e) { toast(e.message); } });
}
// 0393: one page for a client: the summary, the money and contracts, support and calls, the log, and its data (#/company/<id>/<tab>)
const CTABS = [['sum', 'نظرة عامة'], ['money', 'المالية والعقود'], ['care', 'الدعم والتواصل'], ['log', 'السجل'], ['data', 'البيانات والحذف']];
PV.company = async (page, id, at) => {
  const [d, st, plans, pq, canX, x] = await Promise.all([db.rpc('platform_company', { p_company: id }), db.rpc('platform_get_settings'), db.rpc('platform_plans_list'), db.rpc('platform_purge_queue').catch(() => []),
    db.rpc('platform_can_export').catch(() => false), db.rpc('platform_client', { p_company: id }).catch(() => ({}))]);
  const c = d.company; if (!c) { page.innerHTML = `<div class="err">${esc(tr('المنشأة غير موجودة'))}</div>`; return; }
  const [stt, stk] = subState(c), e = subEnd(c), n = daysLeft(e), paid = d.payments.reduce((a, p) => a + (+p.amount || 0), 0);
  const plan = plans.find(p => p.id === d.plan_id), more = c.status === 'trial' && c.trial_ends && c.live_until && c.live_until > c.trial_ends;   // 0376: the trial's own end, and the day it stays open to while no payroll was approved (0212)
  const histTxt = h => [h.status && tr((SUB_ST[h.status] || [h.status])[0]), h.plan && h.plan !== 'trial' ? h.plan : '', h.trial_ends && tr('التجربة حتى') + ' ' + h.trial_ends, h.sub_ends && tr('الاشتراك حتى') + ' ' + h.sub_ends].filter(Boolean).join(' · ');
  const open = (x.tickets || []).filter(t => t.status === 'open').length, nx = (x.touches || []).filter(t => t.next_step || t.next_on)[0], purge = purgeCard(c, pq.find(q => q.company_id === id));
  const ct = CTABS.filter(([k]) => k !== 'data' || canX || pcan('subs') || pcan('purge')), cur = ct.some(([k]) => k === at) ? at : 'sum', hid = k => k === cur ? '' : ' hidden';
  page.innerHTML = `<div class="head"><div><a href="#/companies" class="small back">${esc(tr('المنشآت'))}</a><h1>${esc(uN(c.name))} <span class="badge ${stk}">${esc(tr(stt))}</span></h1>
      <div class="muted small" dir="ltr">${esc(c.owner_email || '')}</div></div></div>
    <div class="row" style="gap:6px;flex-wrap:wrap;margin-bottom:14px">
      ${c.status === 'pending' && pcan('subs') ? `<button class="btn pri" id="capp">${esc(tr('قبول…'))}</button>` : ''}
      ${pcan('billing') ? `<button class="btn pri" id="cpay">${esc(tr('تسجيل دفعة'))}</button>` : ''}${pcan('subs') && c.status === 'active' ? `<button class="btn" id="cplan">${esc(tr('تغيير الباقة'))}</button>` : ''}${qtCan() ? `<button class="btn" id="cquote">${esc(tr('إرسال عرض السعر'))}</button>` : ''}${pcan('subs') ? `<button class="btn" id="csub">${esc(tr('تعديل الاشتراك'))}</button>` : ''}
      ${(c.status === 'trial' || c.status === 'active') && pcan('subs') ? `<button class="btn" data-q="extend" data-d="7" data-c="${esc(id)}">${esc(tr('+7 أيام'))}</button><button class="btn" data-q="extend" data-d="30" data-c="${esc(id)}">${esc(tr('+30 يوم'))}</button>` : ''}
      ${!pcan('subs') ? '' : c.status === 'suspended' ? `<button class="btn" data-q="resume" data-c="${esc(id)}">${esc(tr('إعادة تفعيل'))}</button>` : c.status !== 'pending' ? `<button class="btn" data-q="suspend" data-c="${esc(id)}">${esc(tr('إيقاف'))}</button>` : ''}</div>
    <div class="ptabs pfil" id="ctabs" role="tablist" aria-label="${esc(tr('صفحة العميل'))}">${ct.map(([k, t]) => `<a href="#/company/${esc(id)}/${k}" role="tab" data-ct="${k}" aria-selected="${k === cur}"${k === cur ? ' aria-current="page"' : ''}>${esc(tr(t))}${k === 'care' && open ? ` <span class="badge wait num">${open}</span>` : ''}</a>`).join('')}</div>
    <section data-cs="sum"${hid('sum')}>
    <div class="grid" style="margin-bottom:14px">${[pkpi('ينتهي', e ? esc(e) : '—', '').replace('</div></div>', `</div>${e ? `<div class="small ${n < 15 ? 'bad' : 'muted'}">${n >= 0 ? esc(tr('باقي')) + ` <span class="num">${n}</span> ` + esc(tr('يوم')) : esc(tr('انتهى'))}</div>` : ''}</div>`),
      x.health && typeof raScore === 'function' ? `<div class="card kpi"><div class="muted small">${esc(tr('صحة العميل'))}</div><div class="v">${raScore(x.health.score)}</div>${x.health.drop ? `<div class="small bad">${esc(tr('هبوط'))} <span class="num" dir="ltr">${x.health.prev_score} → ${x.health.score}</span></div>` : ''}</div>` : '',
      x.health ? pkpi('نشطون خلال 7 أيام', `${x.health.active7} / ${x.health.users}`) : '', pcan('billing') ? pkpi('مجموع المدفوع', money0(paid)) : '', x.tickets ? pkpi('طلبات دعم مفتوحة', open) : '',
      nx ? `<div class="card kpi"><div class="muted small">${esc(tr('الخطوة القادمة'))}</div><div data-nt style="font-weight:600;margin-top:4px">${esc(nx.next_step || '—')}</div>${nx.next_on ? `<div class="small ${nx.next_on < today() ? 'bad' : 'muted'} num">${esc(nx.next_on)}</div>` : ''}</div>` : ''].join('')}</div>
    <div class="g2p">
      <div class="card"><h2>${esc(tr('الاشتراك'))}</h2><dl class="pdl">
        <dt>${esc(tr('الباقة'))}</dt><dd>${esc(plan ? uN(plan.name) : c.plan === 'trial' ? tr('تجربة') : c.plan)}${plan ? ` · <span class="num">${money0(plan.price)}</span> / ${esc(arCount(plan.period_days, 'يوم'))}` : ''}</dd>
        <dt>${esc(tr('ينتهي'))}</dt><dd>${e ? `<span class="num">${esc(e)}</span>` + (n >= 0 ? ` · ${esc(tr('باقي'))} ${esc(arCount(n, 'يوم'))}` : ` · ${esc(tr('انتهى'))}`) + (more ? `<div class="small muted">${esc(tr('نهاية التجربة'))} <span class="num">${esc(c.trial_ends)}</span>، ${esc(tr('وتبقى مفتوحة حتى يُعتمد أول مسير أو يحل هذا التاريخ'))}</div>` : '') : esc(tr('بدون نهاية'))}</dd>
        <dt>${esc(tr('الأقسام'))}</dt><dd>${(c.modules || []).map(m => `<span class="badge">${esc(tr(MODULES[m] || m))}</span>`).join(' ')}</dd>
        <dt>${esc(tr('المستخدمون'))}</dt><dd class="num">${c.users}${c.max_users ? ' / ' + c.max_users : ''}</dd>
        <dt>${esc(tr('آخر دخول'))}</dt><dd class="num">${c.last_sign_in ? esc(saT(c.last_sign_in).slice(0, 10)) : '—'}</dd>
        <dt>${esc(tr('التسجيل'))}</dt><dd class="num">${esc(saT(c.created_at).slice(0, 10))}</dd>
        ${pcan('billing') ? `<dt>${esc(tr('مجموع المدفوع'))}</dt><dd><span class="num">${money0(paid)}</span></dd>` : ''}
        ${n0(c.extra_storage_gb) ? `<dt>${esc(tr('مساحة إضافية'))}</dt><dd><span class="num">+${c.extra_storage_gb}</span> ${esc(tr('جيجابايت'))}</dd>` : ''}</dl>
        </div><div class="card"><h2>${esc(tr('عن المنشأة'))}</h2><dl class="pdl">
        <dt>${esc(tr('جوال المالك'))}</dt><dd>${c.owner_phone ? `<span class="num" dir="ltr">${esc(c.owner_phone)}</span>` : '—'}</dd>
        <dt>${esc(tr('المدينة'))}</dt><dd>${esc(c.city || '—')}</dd>
        <dt>${esc(tr('عدد الموظفين'))}</dt><dd>${esc(c.size_band ? tr(SIZE_B[c.size_band] || c.size_band) : '—')}</dd>
        <dt>${esc(tr('النشاط'))}</dt><dd>${esc(c.industry ? tr(INDUSTRY[c.industry] || c.industry) : '—')}</dd>
        <dt>${esc(tr('عرف عن وعد من'))}</dt><dd>${esc(c.heard_from ? tr(HEARD[c.heard_from] || c.heard_from) : '—')}</dd>
        ${x.request ? `<dt>${esc(tr('بدأ بطلب من الموقع'))}</dt><dd>${esc(tr(SR_KIND[x.request.kind]))} · <span class="num">${esc(saT(x.request.at).slice(0, 10))}</span> · <span data-nt>${esc(x.request.name)}</span>${x.request.quote ? ' · ' + money0(x.request.quote) : ''}${x.request.linked ? '' : ` <span class="small muted">${esc(tr('(بنفس إيميل المالك)'))}</span>`}</dd>` : ''}</dl>
        <h2 style="margin-top:18px">${esc(tr('الاستخدام'))}</h2><p class="muted small" style="margin-top:0">${esc(tr('أعداد وتواريخ فقط، بدون أي بيانات من داخل المنشأة.'))}</p><dl class="pdl">
        <dt>${esc(tr('الموظفون المسجّلون'))}</dt><dd><span class="num">${(c.usage || {}).employees || 0}${c.max_employees ? ' / ' + c.max_employees : ''}</span>${c.included_employees ? ` · ${esc(tr('المشمول في الباقة'))} <span class="num">${c.included_employees}</span>` : ''}</dd>
        <dt>${esc(tr('أقسام فيها بيانات'))}</dt><dd>${((c.usage || {}).modules || []).map(m => `<span class="badge ok">${esc(tr(MODULES[m] || m))}</span>`).join(' ') || '—'}</dd>
        <dt>${esc(tr('آخر نشاط'))}</dt><dd class="num">${(c.usage || {}).last_activity ? esc(saT(c.usage.last_activity)) : '—'}</dd></dl></div></div></section>
    <section data-cs="care"${hid('care')}><div class="g2p">
      <div class="card"><h2>${esc(tr('التواصل مع المالك'))}</h2><div class="row" style="gap:8px;flex-wrap:wrap">${phoneBtns(c.owner_phone)}${mailBtns(c.owner_email, 'وعد: ' + c.name)}</div>
        <h2 style="margin-top:18px">${esc(tr('سجل التواصل'))}</h2>
        <form id="nform"><div class="row" style="gap:8px;flex-wrap:wrap;margin-bottom:8px">
            <select name="channel" style="width:auto">${Object.entries(CH_N).map(([k, [t]]) => opt(k, tr(t), 'call')).join('')}</select>
            <input type="date" name="on" value="${today()}" max="${today()}" style="width:auto" aria-label="${esc(tr('تاريخ التواصل'))}"></div>
          <div class="row" style="gap:8px;align-items:flex-start"><textarea name="body" rows="2" maxlength="1000" placeholder="${esc(tr('مثلا: تواصلت مع المالك ويرغب في باقة أكبر'))}" style="flex:1"></textarea><button class="btn pri">${esc(tr('إضافة'))}</button></div></form>
        <div id="nerr"></div>
        ${d.notes.length ? d.notes.map(x => { const [t] = CH_N[x.channel] || CH_N.other; return `<div class="pnote"><div><span class="badge">${esc(tr(t))}</span> <span class="num small">${esc(x.on || saT(x.at).slice(0, 10))}</span></div>
          <div data-nt style="margin-top:4px">${esc(x.body)}</div><div class="small muted"><span dir="ltr">${esc(x.by || '')}</span> · <a href="#" data-dn="${esc(x.id)}">${esc(tr('حذف'))}</a></div></div>`; }).join('')
          : `<p class="muted small">${esc(tr('لا يوجد تواصل مسجّل.'))}</p>`}</div>
      <div>${x.tickets ? `<div class="card" id="ctk" style="margin-bottom:14px"><h2>${esc(tr('طلبات الدعم'))}</h2>${tbl([{ t: 'الطلب', h: t => `<b data-nt>${esc(t.subject)}</b><div class="small muted">${esc(tr(TK_KIND[t.kind] || t.kind))}</div>` },
          { t: 'الحالة', h: t => `<span class="badge ${TK_ST[t.status][1]}">${esc(tr(TK_ST[t.status][0]))}</span>` }, { t: 'التاريخ', h: t => `<span class="num">${esc(saT(t.created_at).slice(0, 10))}</span>` }], x.tickets, { empty: 'لا توجد طلبات من هذه المنشأة', onRow: true })}</div>` : ''}
        <div class="card" id="ccalls"><div class="row" style="justify-content:space-between;gap:8px"><h2 style="margin:0">${esc(tr('مكالمات المتابعة'))}</h2>${pcan('subs') && typeof raTouch === 'function' ? `<button type="button" class="btn sm" id="ctouch">${esc(tr('سجّل مكالمة'))}</button>` : ''}</div>
          ${tbl([{ t: 'التاريخ', h: t => `<span class="num">${esc(t.done_on)}</span><div class="small muted" dir="ltr">${esc(uT(t.who) || '')}</div>` }, { t: 'النوع', h: t => esc(tr((typeof RA_TOUCH === 'object' && RA_TOUCH[t.kind]) || t.kind)) }, { t: 'ملاحظات المكالمة', h: t => `<div data-nt style="white-space:pre-line">${esc(t.note || '—')}</div>${t.next_step ? `<div class="small muted">${esc(tr('الخطوة القادمة'))}: <span data-nt>${esc(t.next_step)}</span>${t.next_on ? ` <span class="num">${esc(t.next_on)}</span>` : ''}</div>` : ''}` }], x.touches || [], { empty: 'لا توجد مكالمات مسجلة', search: false })}</div></div></div></section>
    <section data-cs="money"${hid('money')}>${pcan('billing') ? `<div class="card" style="margin-bottom:14px"><h2>${esc(tr('الدفعات'))}</h2>
      ${tbl([{ t: 'التاريخ', h: p => `<span class="num">${esc(p.paid_on)}</span>` }, { t: 'المبلغ', r: 1, h: p => money0(p.amount) }, { t: 'الطريقة', h: p => esc(tr(PAY_M[p.method] || p.method)) + (p.ref ? `<div class="small muted" dir="ltr" data-nt>${esc(p.ref)}</div>` : '') },
        { t: 'المدة', h: p => p.days ? `${esc(arCount(p.days, 'يوم'))}` : '—' }, { t: 'ملاحظة', h: p => `<span data-nt>${esc(p.note || '')}</span>${p.reason ? `<div class="small muted">${esc(tr('السبب'))}: <span data-nt>${esc(p.reason)}</span></div>` : ''}` },
        { t: 'المرفقات', h: p => `<span data-pf="${esc(p.id)}" class="small"></span>` }, { t: '', h: p => `<a href="#" data-rc="${esc(p.id)}">${esc(tr('إيصال'))}</a> · <a href="#" data-rf="${esc(p.id)}">${esc(tr('رد مبلغ'))}</a> · <a href="#" data-dp="${esc(p.id)}">${esc(tr('حذف'))}</a>` }], d.payments, { empty: 'لا توجد دفعات' })}
      <div id="prefs" style="margin-top:10px" hidden></div>
      <details id="pvoid" style="margin-top:8px" hidden></details></div>` : ''}
    <div class="card" id="pinst" style="margin-bottom:14px" hidden></div>
    <div class="card" id="pgrp" style="margin-bottom:14px" hidden></div>
    <div class="card" id="pcbox"></div><div id="pqts"></div></section>
    <section data-cs="log"${hid('log')}><div class="card"><h2>${esc(tr('سجل الاشتراك'))}</h2>
      ${tbl([{ t: 'التاريخ', h: h => `<span class="num">${esc(saT(h.at))}</span>` }, { t: 'الحالة بعد التغيير', h: h => esc(histTxt(h)) }], d.history.filter((h, i, a) => !a[i + 1] || histTxt(h) !== histTxt(a[i + 1])), { empty: 'لا يوجد أي تغيير' })}</div>
      ${x.log ? `<div class="card" style="margin-top:14px"><h2>${esc(tr('ما فعله فريق وعد في هذه المنشأة'))}</h2>${tbl(plCols(true), x.log, { empty: 'لا توجد إجراءات بعد' })}</div>` : ''}</section>
    <section data-cs="data"${hid('data')}>${canX ? `<div class="card"><h2>${esc(tr('تصدير بيانات المنشأة بطلب المالك'))}</h2>
      <p class="muted small" style="margin-top:0">${esc(tr('نسخة كاملة من بيانات المنشأة لتسلّمها لمالكها عند طلبه. يُسجَّل كل تصدير مع سببه، ويصل المالك إيميل فوري بأن بياناته صُدّرت.'))}</p>
      <button class="btn" id="pexp">${esc(tr('تصدير بيانات المنشأة…'))}</button></div>` : ''}
    ${purge}</section>`;
  $$('#ctabs [data-ct]', page).forEach(a => a.onclick = ev => { ev.preventDefault(); const k = a.dataset.ct;   // shown at once, nothing is loaded again; the address keeps the tab
    $$('#ctabs [data-ct]', page).forEach(b => { b.setAttribute('aria-selected', b === a); b === a ? b.setAttribute('aria-current', 'page') : b.removeAttribute('aria-current'); });
    $$('[data-cs]', page).forEach(q => { q.hidden = q.dataset.cs !== k; }); history.replaceState(null, '', '#/company/' + id + '/' + k); });
  if ($('#ctk', page)) bindRows($('#ctk', page), x.tickets, async t => { const f = (await db.rpc('platform_tickets', { p_status: null })).find(k => k.id === t.id); if (f) ticketForm(f); else { LS.set('waad.tkf', 'all'); location.hash = '#/support'; } });
  if ($('#ctouch', page)) $('#ctouch', page).onclick = () => raTouch(x.health || { id, name: c.name, used: [], modules: [] }, 'other');
  bindCopy(page); bindQuick(page, [c], st); bindPurge(page, Object.assign({ company_id: id }, c));
  if ($('#pexp', page)) $('#pexp', page).onclick = () => adminExport(Object.assign({ company_id: id }, c));
  contractsCard($('#pcbox', page), Object.assign({ company_id: id }, c));
  if (typeof instAdminCard === 'function') instAdminCard($('#pinst', page), id);   // 0314: the instalment schedule (renewal_admin.js)
  platGroupCard($('#pgrp', page), page, Object.assign({ company_id: id }, c));   // 0350
  if ($('#capp', page)) $('#capp', page).onclick = () => approveForm(c, st);
  if ($('#csub', page)) $('#csub', page).onclick = () => subForm(c);
  if ($('#cquote', page)) $('#cquote', page).onclick = () => quoteForm({ company: id, company_name: c.name, email: c.owner_email, employees: +((c.usage || {}).employees || 0) || '' }).catch(e => toast(e.message));
  quotesBox($('#pqts', page), { p_company: id });
  $$('[data-rf]', page).forEach(a => a.onclick = ev => { ev.preventDefault(); refundForm(c, d.payments.find(x => x.id === a.dataset.rf)); });
  if ($('#prefs', page)) db.rpc('platform_refunds_of', { p_company: id }).then(v => { const el = $('#prefs', page); if (!el || !v.length) return; el.hidden = false;
    el.innerHTML = `<h3 style="margin:0 0 6px">${esc(tr('مبالغ مردودة للعميل'))}</h3>` + tbl([{ t: 'رقم الإشعار', h: x => `<button class="btn sm" data-cn="${esc(x.id)}"><span class="num">${esc(x.no)}</span></button>` }, { t: 'التاريخ', h: x => `<span class="num">${esc(x.paid_on)}</span>` },
      { t: 'المبلغ', r: 1, h: x => money0(x.amount) }, { t: 'الطريقة', h: x => esc(tr(PAY_M[x.method] || x.method)) }, { t: 'السبب', h: x => `<span data-nt>${esc(x.reason)}</span>` }], v, { search: false });
    $$('[data-cn]', el).forEach(b => b.onclick = () => invOpen(b.dataset.cn, 1).catch(e => toast(e.message))); }).catch(() => {});
  payFiles(page, id);
  if ($('#cplan', page)) $('#cplan', page).onclick = () => planChangeForm(c, plans, d.plan_id);
  if ($('#cpay', page)) $('#cpay', page).onclick = () => platPayForm(c, plans);
  if ($('#pvoid', page)) db.rpc('platform_payments_voided', { p_company: id }).then(v => { const el = $('#pvoid', page); if (!el || !v.length) return; el.hidden = false;
    el.innerHTML = `<summary class="small">${esc(tr('دفعات محذوفة'))} <span class="num">${v.length}</span></summary>` + tbl([{ t: 'رقم الفاتورة', h: x => `<span class="num">${esc(x.inv_no || '')}</span>` }, { t: 'المبلغ', r: 1, h: x => money0(x.amount) },
      { t: 'تاريخ الدفع', h: x => `<span class="num">${esc(x.paid_on || '')}</span>` }, { t: 'حُذفت', h: x => `<span class="num">${esc(saT(x.at).slice(0, 10))}</span> <span class="small muted" dir="ltr">${esc(x.by || '')}</span>` }], v, { search: false }); }).catch(() => {});
  $('#nform', page).onsubmit = async ev => { ev.preventDefault();
    const f = ev.target; try { await db.rpc('platform_add_note', { p_company: id, p_body: f.body.value, p_channel: f.channel.value, p_on: f.on.value || null }); platformView(); } catch (er) { showErr($('#nerr', page), er); } };
  $$('[data-dn]', page).forEach(a => a.onclick = async ev => { ev.preventDefault(); await db.rpc('platform_delete_note', { p_id: a.dataset.dn }); platformView(); });
  $$('[data-rc]', page).forEach(a => a.onclick = ev => { ev.preventDefault(); const p = d.payments.find(x => x.id === a.dataset.rc); if (p) printReceipt(c, p, plans.find(x => x.id === p.plan_id)); });
  $$('[data-dp]', page).forEach(a => a.onclick = async ev => { ev.preventDefault();
    if (!(await confirmBox(tr('حذف الدفعة'), tr('تنحذف من السجل والإيرادات، وترجع المدة التي أضافتها. إن كانت قسطا شهريا يرجع القسط غير مدفوع.'), tr('حذف')))) return;
    await db.rpc('platform_delete_payment', { p_id: a.dataset.dp }); platformView(); });
};
// 0421: what proves each payment (the transfer's picture or its PDF), beside it in the list
async function payFiles(page, co) {
  const cells = $$('[data-pf]', page); if (!cells.length) return; const fs = await db.rpc('platform_payment_files_of', { p_company: co }).catch(() => []);
  cells.forEach(el => { const mine = fs.filter(f => f.payment === el.dataset.pf);
    el.innerHTML = mine.map(f => `<a href="#" data-pfo="${f.id}" data-nt>${esc(f.name)}</a> <a href="#" data-pfx="${f.id}" aria-label="${esc(tr('حذف المرفق'))}">×</a>`).join('<br>') + (mine.length < 5 ? ` <label class="btn sm" style="margin:0">${esc(tr('إرفاق'))}<input type="file" hidden accept="application/pdf,image/*"></label>` : ''); });
  $$('[data-pfo]', page).forEach(a => a.onclick = async ev => { ev.preventDefault(); const w = window.open('', '_blank');
    try { const f = await db.rpc('platform_payment_file_get', { p_id: a.dataset.pfo }), u = URL.createObjectURL(new Blob([Uint8Array.from(atob(f.data), c => c.charCodeAt(0))], { type: f.mime })); if (w) w.location = u; else location.href = u; } catch (e) { if (w) w.close(); toast(e.message); } });
  $$('[data-pfx]', page).forEach(a => a.onclick = async ev => { ev.preventDefault(); if (!await confirmBox(tr('حذف المرفق'), tr('يُحذف الملف نهائيا، وتبقى الدفعة كما هي.'), tr('حذف'))) return; try { await db.rpc('platform_payment_file_drop', { p_id: a.dataset.pfx }); payFiles(page, co); } catch (e) { toast(e.message); } });
  cells.forEach(el => { const i = el.querySelector('input[type=file]'); if (i) i.onchange = async () => { if (!i.files[0]) return; try { const up = await readAttachment(i.files[0]); await db.rpc('platform_payment_file_add', { p_payment: el.dataset.pf, p_company: co, p_name: up.name, p_mime: up.mime, p_data: up.data }); toast(tr('أُرفق المستند')); payFiles(page, co); } catch (e) { toast(e.message); } }; });
}
// 0353: money given back: a credit note against the payment's invoice; the share of the days left is only a suggestion
function refundForm(c, p) {
  const e = c.sub_ends, left = e ? Math.max(0, daysLeft(e) + 1) : 0, sug = p.days ? Math.round(+p.amount * Math.min(left, p.days) / p.days * 100) / 100 : 0;
  modal(tr('رد مبلغ للعميل') + ': ' + uN(c.name), `<p class="muted small" style="margin-top:0">${esc(tr('الدفعة'))} <b class="num">${esc(p.inv_no || '')}</b> · ${money0(p.amount)} · <span class="num">${esc(p.paid_on)}</span>. ${esc(tr('يصدر إشعار دائن برقم مستقل، وتبقى الفاتورة كما هي.'))}</p>
    <div class="fg">${field('المبلغ المردود (ريال)', inp('amount', sug > 0 ? sug.toFixed(2) : '', `type="number" min="0.01" max="${+p.amount}" step="0.01" required`) + (sug > 0 ? `<div class="small muted">${esc(tr('المقترح حصة الأيام المتبقية'))}: <span class="num">${Math.min(left, p.days)}</span> / <span class="num">${p.days}</span></div>` : ''))}
      ${field('تاريخ الرد', `<input type="date" name="on" value="${today()}" min="${esc(p.paid_on)}" max="${today()}">`)}
      ${field('الطريقة', `<select name="method">${Object.entries(PAY_M).map(([k, t]) => opt(k, tr(t), p.method)).join('')}</select>`)}
      ${pcan('subs') && c.status === 'active' ? field('ينتهي الاشتراك في (فارغ = بلا تغيير)', `<input type="date" name="end" min="${today()}">`) : ''}
      ${field('السبب', inp('reason', '', 'required maxlength="300"'), 'wide')}</div>
    <p class="muted small">${esc(tr('سجّل الرد بعد تحويل المبلغ فعلا: النظام يسجّل ولا يحوّل.'))}</p>`, {
    ok: 'تسجيل الرد', onOk: async f => { const no = await db.rpc('platform_refund_add', { p_payment: p.id, p_amount: +f.amount, p_on: f.on || null, p_method: f.method, p_reason: f.reason, p_end: f.end || null });
      toast(tr('سُجّل الرد') + ' ' + no); platformView(); } });
}
// record a payment; choosing a plan fills the amount and its period, and the subscription is extended by it
// 0351: the plan (or the headcount) changes mid-term: departments, limits, unpaid instalments and the difference to collect, in one step
function planChangeForm(c, plans, cur) {
  const act = plans.filter(p => p.active && !p.legacy || p.id === cur), sel = act.some(p => p.id === cur) ? cur : (act[0] || {}).id; let q = null;
  const d = modal(tr('تغيير الباقة') + ': ' + uN(c.name), `<p class="muted small" style="margin-top:0">${esc(tr('اختر باقة أخرى، أو أبقِ الباقة نفسها لتحديث السعر على عدد الموظفين الآن. تاريخ النهاية لا يتغير.'))}</p>
    ${field('الباقة', `<select name="plan">${act.map(p => opt(p.id, planLabel(p), sel)).join('')}</select>`)}<div id="pcq" class="note small" style="margin-top:10px"></div>`, {
    ok: 'تغيير', onOk: async f => {
      const r = await db.rpc('platform_change_plan', { p_company: c.company_id, p_plan: f.plan, p_apply: true }); toast(tr('تم الحفظ')); platformView();
      if (+r.difference > 0 && pcan('billing')) setTimeout(() => platPayForm(c, plans, { amount: r.difference, note: tr('فرق تغيير الباقة') }), 300);
    } });
  const show = async () => { const b = d.querySelector('#pcq'), id = d.querySelector('[name=plan]').value; b.textContent = tr('جارٍ التحميل…');
    try { q = await db.rpc('platform_change_plan', { p_company: c.company_id, p_plan: id, p_apply: false }); } catch (e) { b.textContent = e.message; return; }
    if (id !== d.querySelector('[name=plan]').value) return;
    b.innerHTML = `${esc(tr('الموظفون الآن'))}: <b class="num">${q.employees}</b> · ${esc(tr('السعر الشهري الجديد'))}: <b>${money0(q.new_month)}</b>${q.old_month != null ? ` (${esc(tr('الحالي'))} ${money0(q.old_month)})` : ''}<br>`
      + (q.mode === 'instalments' ? `${esc(tr('تتغير الأقساط القادمة غير المدفوعة'))}: <b class="num">${q.lines}</b>`
        : q.difference != null ? `${esc(tr('الفرق عن الأيام المتبقية'))} (<span class="num">${q.days_left}</span>): <b>${money0(q.difference)}</b>${+q.difference > 0 ? '. ' + esc(tr('بعد الحفظ تُفتح نافذة تسجيله كدفعة بلا تمديد')) : ''}` : esc(tr('لا توجد دفعة سنوية سابقة لحساب الفرق'))); };
  d.querySelector('[name=plan]').onchange = show; show();
}
// a plan priced by the year already holds the two free months: a tenth of it is the month (0407)
const planMonth = p => { const k = p.price_per === 'year' ? 10 : 1; return { price: +p.price / k, extra: +(p.extra_price || 0) / k }; };
const planLabel = p => uN(p.name) + ' · ' + money0(p.price) + ' ' + tr(p.price_per === 'year' ? 'في السنة' : 'في الشهر') + (p.legacy ? ' · ' + tr('الإصدار الأول') : '');
function platPayForm(c, plans, pre) {
  const act = plans.filter(p => p.active);
  const d = modal(tr('تسجيل دفعة') + ': ' + uN(c.name), `<div class="fg">
      ${field('الباقة', `<select name="plan"><option value="">${esc(tr('بدون باقة'))}</option>${act.map(p => opt(p.id, planLabel(p), '')).join('')}</select>`)}
      ${field('الدفع', `<select name="bill">${opt('y', tr('مرة واحدة للسنة (10 أشهر)'), 'y')}${opt('m', tr('قسط شهري من الاشتراك السنوي'), 'y')}</select>`)}
      ${field('المبلغ (ريال)', '<input name="amount" type="number" min="0.01" step="0.01" required>')}
      <p class="small muted wide" id="pqx"></p>
      ${field('تاريخ الدفع', `<input name="paid_on" type="date" value="${today()}" max="${today()}">`)}
      ${field('الطريقة', `<select name="method">${Object.entries(PAY_M).map(([k, t]) => opt(k, tr(t), 'transfer')).join('')}</select>`)}
      ${field('رقم الحوالة أو مرجعها (لازم للتحويل)', '<input name="ref" maxlength="80" dir="ltr">')}
      ${field('صورة الحوالة أو الإيصال (اختياري)', '<input type="file" id="pyfl" accept="application/pdf,image/*">')}
      ${field('يمدّد الاشتراك بالأيام (فارغ = بلا تمديد)', '<input name="days" type="number" min="1" max="3660">')}
      ${pre ? '' : `<p class="small muted wide" id="pfrom" hidden></p>`}
      ${field('ملاحظة', '<input name="note" maxlength="300">', 'wide')}${whyField(!pre && S.pme && S.pme.super, 'سبب الخصم أو الاستثناء (لمالك المنصة)')}</div>
    <p class="muted small">${esc(tr('إذا حددت مدة أو باقة، يصبح الاشتراك «مفعّلا» وتُضاف المدة بعد تاريخ نهايته الحالي.'))}</p>`, {
    onOk: async f => {
      if (f.method === 'transfer' && !(f.ref || '').trim()) throw new Error('اكتب رقم الحوالة أو مرجعها');
      const pick = d.querySelector('#pyfl'), up = pick && pick.files[0] ? await readAttachment(pick.files[0]) : null;   // 0421: read first: a bad file stops before anything is recorded
      const q = { p_company: c.company_id, p_amount: +f.amount, p_paid_on: f.paid_on || null, p_method: f.method,
        p_plan: f.plan || null, p_days: f.days ? +f.days : 0, p_note: f.note || null, p_bill: pre ? null : f.bill || null, p_ref: f.ref || null, p_reason: f.reason || null };
      try { await db.rpc('platform_add_payment', q); } catch (e) {   // the same amount on the same day: asked once, then recorded as another payment
        if (!/مسجلة من قبل/.test(e.message) || !window.confirm(tr('دفعة بالمبلغ نفسه واليوم نفسه مسجلة من قبل. هل هذه دفعة أخرى؟'))) throw e; await db.rpc('platform_add_payment', Object.assign(q, { p_again: true })); }   // 0314: 'm' = an instalment of the yearly contract
      let miss = ''; if (up) try { await db.rpc('platform_payment_file_add', { p_payment: null, p_company: c.company_id, p_name: up.name, p_mime: up.mime, p_data: up.data }); } catch (e) { miss = e.message; }
      toast(miss ? tr('سُجلت الدفعة ولم يُحفظ المرفق، أرفقه من جدول الدفعات') + ': ' + miss : tr('تم تسجيل الدفعة')); platformView();
    } });
  // the price by employees (0172): plan price + employees above the included ones × the extra price; a year paid once = 10 months,
  // or one monthly instalment of the yearly subscription (owner's decision 2026-12-22: every subscription is yearly, paid once or monthly)
  let emps = +((c.usage || {}).employees || 0), due = null;
  const calc = () => { const p = act.find(x => x.id === d.querySelector('[name=plan]').value), y = d.querySelector('[name=bill]').value === 'y', box = d.querySelector('#pqx');
    if (!p) { box.textContent = ''; return; }
    const ex = p.included_employees ? Math.max(0, emps - p.included_employees) : 0, stor = due ? +due.storage_month : 0, inst = !y && due && due.next != null, pm = planMonth(p), month = inst ? +due.next : Math.round((pm.price + ex * pm.extra + stor) * 100) / 100;   // a running contract: its next instalment as agreed
    d.querySelector('[name=amount]').value = (month * (y ? 10 : 1)).toFixed(2); d.querySelector('[name=days]').value = y ? 365 : p.price_per === 'year' ? 30 : p.period_days;
    if (inst) { box.textContent = tr('القسط المستحق حسب العقد') + ': ' + money0(month); return; }
    box.textContent = p.included_employees || p.price_per === 'year' ? tr('الموظفون الآن') + ': ' + emps + ' · ' + money0(pm.price) + (ex ? ' + ' + ex + ' × ' + money0(pm.extra) : '') + (stor ? ' + ' + tr('مساحة إضافية') + ' ' + money0(stor) : '') + ' = ' + money0(month) + ' ' + tr('شهريا') + (y ? ' × 10' : '') + (p.max_employees && emps > p.max_employees ? ' · ' + tr('تجاوز حد الباقة') + ' (' + p.max_employees + ')' : '') : ''; };
  d.querySelector('[name=plan]').onchange = calc; d.querySelector('[name=bill]').onchange = calc;
  if (pre) { d.querySelector('[name=amount]').value = (+pre.amount).toFixed(2); d.querySelector('[name=note]').value = pre.note || ''; return; }
  // 0350/0351: the employees of every company it covers, its extra space, its present plan and the instalment due
  db.rpc('platform_due', { p_company: c.company_id }).then(x => { if (!x) return; due = x; emps = +x.employees; const s = d.querySelector('[name=plan]');
    if (x.mode === 'instalments' && x.next != null) d.querySelector('[name=bill]').value = 'm';
    if (!s.value && x.plan_id && act.some(p => p.id === x.plan_id)) s.value = x.plan_id;
    if (x.unpaid_from) { const el = d.querySelector('#pfrom'); el.hidden = false; el.textContent = tr('أول دفعة: تبدأ المدة من') + ' ' + x.unpaid_from + ' ' + tr('ولا تُضاف فوق مدة القبول'); }
    calc(); }).catch(() => {});
}

/* ---------- revenue and price plans ---------- */
PV.billing = async page => {
  const y0 = today().slice(0, 4) + '-01-01', from = dayAgo(365).slice(0, 8) + '01';
  const [plans, pays, rows] = await Promise.all([db.rpc('platform_plans_list'), db.rpc('platform_payments_list', { p_from: from, p_to: today() }), db.rpc('platform_companies')]);
  const m0 = MONTH0(), lm = new Date(new Date(m0 + 'T12:00:00Z').getTime() - 20 * 864e5).toISOString().slice(0, 8) + '01';
  const sumIf = f => pays.filter(f).reduce((a, p) => a + (+p.amount || 0), 0);
  const months = Array.from({ length: 12 }, (_, i) => { const d = new Date(m0 + 'T12:00:00Z'); d.setUTCMonth(d.getUTCMonth() - 11 + i); return d.toISOString().slice(0, 7); });
  const paying = rows.filter(c => !c.sandbox_of && c.status === 'active' && subState(c)[1] !== 'bad').length;
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('الإيرادات والباقات'))}</h1><div class="muted">${esc(tr('سجّل كل دفعة من صفحة المنشأة، وتنحسب هنا.'))}</div></div>
      <div class="row">${pcan('billing') ? `<button class="btn" id="pcard">${esc(tr('الدفع بالبطاقة (ميسّر)'))}</button>` : ''}${pcan('billing') ? `<button class="btn" id="pinvs">${esc(tr('بيانات فواتير وعد'))}</button>` : ''}<button class="btn pri" id="padd">${esc(tr('باقة جديدة'))}</button></div></div>
    <div class="grid" style="margin-bottom:14px">${pkpi('هذا الشهر', money0(sumIf(p => p.paid_on >= m0)))}${pkpi('الشهر الماضي', money0(sumIf(p => p.paid_on >= lm && p.paid_on < m0)))}
      ${pkpi('هذه السنة', money0(sumIf(p => p.paid_on >= y0)))}${pkpi('منشآت مشتركة', paying)}</div>
    <div class="card" style="margin-bottom:14px"><h2>${esc(tr('الإيرادات شهريا (آخر 12 شهرا)'))}</h2>${pbars(months.map(k => ({ k, v: Math.round(sumIf(p => p.paid_on.slice(0, 7) === k)) })), 'الإيرادات شهريا (آخر 12 شهرا)')}</div>
    <div class="card" id="cplans" style="margin-bottom:14px"><h2>${esc(tr('الباقات والأسعار'))}</h2><p class="muted small" style="margin-top:-4px">${esc(tr('اضغط أي باقة لتعديل اسمها أو سعرها أو مدتها أو أقسامها أو حد الموظفين.'))}</p>
      ${tbl([{ t: 'الباقة', h: p => `<b>${esc(uN(p.name))}</b>` + (p.active ? '' : ` <span class="badge">${esc(tr('موقوفة'))}</span>`) }, { t: 'السعر', r: 1, h: p => n0(p.price) ? money0(p.price) : esc(tr('بعرض سعر')) },
        { t: 'المدة', h: p => n0(p.price) ? `${esc(arCount(p.period_days, 'يوم'))}` : '—' }, { t: 'الأقسام', h: p => p.modules.map(m => `<span class="badge">${esc(tr(MODULES[m] || m))}</span>`).join(' ') },
        { t: 'المستخدمون', r: 1, h: p => p.max_users || '—' }, { t: 'الموظفون', r: 1, h: p => (p.included_employees ? p.included_employees + ' + ' + (p.extra_price != null ? money0(p.extra_price) + '/' + tr('موظف') : '') + ' · ' : '') + (p.max_employees || '—') }, { t: '', h: () => `<span class="btn sm">${esc(tr('تعديل'))}</span>` }], plans, { empty: 'لا توجد باقات. أضف أول باقة.', cards: true, onRow: true })}</div>
    <div class="card" id="crefs" style="margin-bottom:14px" hidden></div>
    <div class="card" id="cpays"><h2>${esc(tr('آخر الدفعات'))}</h2>
      ${tbl([{ t: 'التاريخ', h: p => `<span class="num">${esc(p.paid_on)}</span>` }, { t: 'المنشأة', h: p => esc(p.company) }, { t: 'المبلغ', r: 1, h: p => money0(p.amount) },
        { t: 'الباقة', h: p => esc(p.plan || '—') }, { t: 'الطريقة', h: p => esc(tr(PAY_M[p.method] || p.method)) }, { t: 'الفاتورة', h: p => p.inv_no ? `<button class="btn sm" data-winv="${p.id}"${+p.amount < 0 ? ' data-cr="1"' : ''}><span class="num">${esc(p.inv_no)}</span></button>${+p.amount > 0 ? ` <button class="btn sm" data-wrv="${p.id}">${esc(tr('سند قبض'))}</button>` : ''}` : '' }], pays, { empty: 'لا توجد دفعات', cards: true, onRow: true })}</div>`;
  $('#padd', page).onclick = () => planForm({});
  const cards = $$('.card', page);
  bindRows($('#cplans', page), plans, planForm);
  bindRows($('#cpays', page), pays, p => { location.hash = '#/company/' + p.company_id + '/money'; });
  db.rpc('platform_referrals').catch(() => []).then(rs => { const el = $('#crefs', page); if (!el || !rs.length) return; el.hidden = false;
    el.innerHTML = `<h2>${esc(tr('الإحالات (ادعُ منشأة)'))}</h2><p class="muted small" style="margin-top:-4px">${esc(tr('عند أول دفعة للمنشأة المدعوة يُضاف للمنشأة الداعية 30 يوما تلقائيا؛ وإن لم يكن لها اشتراك قائم تبقى الأيام «بانتظار التفعيل» حتى تضيفها يدويا.'))}</p>` +
      tbl([{ t: 'المنشأة الداعية', h: x => esc(x.referrer_name) }, { t: 'المنشأة المدعوة', h: x => esc(x.invited_name) }, { t: 'سجّلت', h: x => `<span class="num">${esc(x.joined_on)}</span>` },
        { t: 'المكافأة', h: x => x.rewarded_at ? `<span class="badge ok">${esc(tr('أُضيف شهر'))}</span>` : `<span class="badge">${esc(tr('لم تشترك بعد'))}</span>` },
        { t: 'بانتظار التفعيل', h: x => x.waiting_days ? `${esc(arCount(x.waiting_days, 'يوم'))} ${pcan('billing') ? `<button class="btn sm" data-rclr="${x.referrer}">${esc(tr('أضفتها'))}</button>` : ''}` : '—' }], rs);
    $$('[data-rclr]', el).forEach(b => b.onclick = async () => { await db.rpc('platform_referral_credit_clear', { p_company: b.dataset.rclr }); toast(tr('تم الحفظ')); platformView(); }); });
  $$('[data-wrv]', page).forEach(b => b.onclick = ev => { ev.stopPropagation(); const p = pays.find(y => y.id === b.dataset.wrv); wdForm('receipt', { party: uN(p.company), amount: p.amount, on: p.paid_on, payment: p.id, data: { being: 'اشتراك نظام وعد' + (p.plan ? '، باقة ' + uN(p.plan) : '') + (p.inv_no ? '، الفاتورة ' + p.inv_no : ''), method: p.method === 'other' ? 'transfer' : p.method } }).catch(e => toast(e.message)); });
  $$('[data-winv]', page).forEach(b => b.onclick = ev => { ev.stopPropagation(); invOpen(b.dataset.winv, b.dataset.cr).catch(e => toast(e.message)); });
  if ($('#pcard', page)) $('#pcard', page).onclick = async () => { const v = await db.rpc('platform_card_settings') || {};   // 0230
    const st = { created: 'لم يكتمل', paid: 'مدفوع', failed: 'فشل' };
    modal(tr('الدفع بالبطاقة (ميسّر)'), `<div class="fg">${field('المفتاح العام (pk_test_ أو pk_live_)', inp('pk', v.pk || '', 'maxlength="100" dir="ltr" autocomplete="off"'), 'wide')}
        ${field('الحالة', `<select name="on">${opt('false', tr('متوقف'), String(!!v.on))}${opt('true', tr('مفعّل للمنشآت'), String(!!v.on))}</select>`)}</div>
      <div class="note small">${esc(tr('المفتاح السري لا يوضع هنا أبدا. يُحفظ في Supabase ← Edge Functions ← Secrets باسم MOYASAR_SECRET_KEY. وفي لوحة ميسّر أضف الإشعار (Webhook) إلى رابط الدالة pay لأحداث payment_paid و payment_failed.'))}</div>
      <h3>${esc(tr('آخر عمليات الدفع'))}</h3>${tbl([{ t: 'المنشأة', h: r => `<span data-nt>${esc(r.company)}</span>` }, { t: 'المبلغ', r: 1, h: r => money(r.amount) }, { t: 'المدة', h: r => esc(tr(r.yearly ? 'سنة' : 'شهر')) },
        { t: 'الحالة', h: r => `<span class="badge ${r.status === 'paid' ? 'ok' : r.status === 'failed' ? 'bad' : ''}">${esc(tr(st[r.status]))}</span>` }, { t: 'التاريخ', h: r => `<span class="num">${esc(saT(r.at))}</span>` }], v.recent || [], { empty: 'لا توجد عمليات' })}`,
      { wide: true, onOk: async f => { await db.rpc('platform_card_settings_set', { p_on: f.on === 'true', p_pk: f.pk.trim() || null }); toast(tr('تم الحفظ')); } }); };
  if ($('#pinvs', page)) $('#pinvs', page).onclick = () => invSettings().catch(e => toast(e.message));
};
function planForm(p) {
  modal(p.id ? tr('تعديل الباقة') : tr('باقة جديدة'), `<div class="fg">${field('اسم الباقة', inp('name', p.name, 'maxlength="40" required'))}
      ${field('السعر (ريال)', inp('price', p.price, 'type="number" min="0" step="0.01" required'))}${field('السعر عن', `<select name="price_per">${opt('month', tr('شهر'), p.price_per || 'month')}${opt('year', tr('سنة كاملة (بعد خصم الشهرين)'), p.price_per || 'month')}</select>`)}${field('المدة بالأيام', inp('period_days', p.period_days || 30, 'type="number" min="1" max="3660"'))}
      ${field('الحد الأعلى للمستخدمين (فارغ = بدون حد)', inp('max_users', p.max_users, 'type="number" min="1"'))}
      ${field('الحد الأعلى للموظفين (فارغ = بدون حد)', inp('max_employees', p.max_employees, 'type="number" min="1"'))}
      ${field('مستوى الباقة', `<select name="tier"${p.id && !p.tier ? '' : ' required'}>${[...(p.id && !p.tier ? [['', '— بدون']] : p.id ? [] : [['', 'اختر…']]), ['asas', 'أساس'], ['numow', 'نمو'], ['riyada', 'ريادة (التقارير والتنبؤات والفروع والربط)'], ['enterprise', 'مؤسسات']].map(([k, t]) => `<option value="${k}" ${(p.tier || '') === k ? 'selected' : ''}>${esc(tr(t))}</option>`).join('')}</select>`)}
      ${field('الموظفون المشمولون بالسعر', inp('included_employees', p.included_employees, 'type="number" min="1"'))}
      ${field('سعر كل موظف إضافي (ريال)', inp('extra_price', p.extra_price, 'type="number" min="0" step="0.01"'))}
      ${field('الأقسام', modChecks(p.modules || Object.keys(MODULES)), 'wide')}
      <label class="row small wide" style="gap:6px"><input type="checkbox" name="active" ${p.active === false ? '' : 'checked'} style="width:auto"> ${esc(tr('متاحة للاختيار'))}</label></div>`, {
    wide: true, onOk: async (f, d) => {
      const mods = pickMods($('#mform', d)); if (!mods.length) throw new Error('اختر قسما واحدا على الأقل');
      await db.rpc('platform_save_plan', { p: { id: p.id || null, name: f.name, price: f.price, period_days: f.period_days, max_users: f.max_users || '', max_employees: f.max_employees || '', modules: mods, active: f.active, tier: f.tier || '', price_per: f.price_per, included_employees: f.included_employees || '', extra_price: f.extra_price === '' || f.extra_price == null ? '' : f.extra_price } });
      toast(tr('تم الحفظ')); platformView();
    } });
}

// a receipt for a payment received (print or «Save as PDF»); Arabic and English on one sheet. Not a tax invoice.
function printReceipt(c, p, plan) {
  const no = 'R-' + String(p.id).replace(/-/g, '').slice(0, 8).toUpperCase(), M = PAY_M[p.method] || p.method;
  const M_EN = { transfer: 'Bank transfer', card: 'Card', cash: 'Cash', other: 'Other' }[p.method] || p.method;
  const row = (ar, en, v) => `<tr><th>${esc(ar)}<div class="en">${esc(en)}</div></th><td>${v}</td></tr>`;
  const w = document.createElement('div'); w.className = 'rcpt'; w.setAttribute('data-nt', '');
  w.innerHTML = `<div class="rh"><div>${brand()}</div><div class="rt"><b>إيصال استلام دفعة</b><div class="en">Payment receipt</div><div class="num">${esc(no)}</div></div></div>
    <table>${row('التاريخ', 'Date', `<span class="num">${esc(p.paid_on)}</span>`)}${row('استلمنا من', 'Received from', esc(uN(c.name)))}
      ${row('المبلغ', 'Amount', `<b class="num">${money0(p.amount)}</b>`)}${row('طريقة الدفع', 'Method', esc(M) + ' · ' + esc(M_EN))}
      ${plan ? row('الباقة', 'Plan', esc(uN(plan.name))) : ''}${p.days ? row('مدة الاشتراك', 'Period', `<span class="num">${p.days}</span> يوم · days`) : ''}
      ${p.note ? row('ملاحظة', 'Note', esc(uN(p.note))) : ''}</table>
    <p class="rf">هذا إيصال استلام وليس فاتورة ضريبية.<br><span class="en">This is a receipt of payment, not a tax invoice.</span></p>
    <p class="rf">وعد · Waad — ${esc(SITE_URL)}</p>`;
  printWith(w, `@page{size:A5 portrait;margin:12mm}
    .rcpt{font-family:inherit;color:#111;direction:rtl}.rcpt .en{direction:ltr;font-size:11px;color:#555}
    .rcpt .rh{display:flex;justify-content:space-between;align-items:center;border-bottom:2px solid #946a24;padding-bottom:10px;margin-bottom:14px}
    .rcpt .rh .brand{justify-content:flex-start;margin:0}.rcpt .wlogo{height:40px}.rcpt .wl-d{display:none!important}.rcpt .wl-l{display:block!important}
    .rcpt .rt{text-align:left}.rcpt .rt b{font-size:18px}
    .rcpt table{width:100%;border-collapse:collapse;font-size:14px}.rcpt th,.rcpt td{border-bottom:1px solid #ddd;padding:8px 6px;text-align:start;vertical-align:top}
    .rcpt th{width:38%;color:#444;font-weight:600}.rcpt .rf{font-size:11px;color:#666;margin-top:14px;text-align:center}`);
}

/* ---------- support requests from customers ---------- */
const TK_KIND = { question: 'سؤال', problem: 'مشكلة', suggestion: 'اقتراح', sales: 'طلب مبيعات أو اشتراك' };   // sales (0302): change of plan or a new section → a paper contract
const TK_ST = { open: ['بانتظار الرد', 'wait'], answered: ['تم الرد', 'ok'], closed: ['مغلق', ''] };
// 0392: who asked for a demo, a trial or a quote on the website (request.html): call them, then mark how it went.
// 0393: the whole path to a client: called, demo appointment, price sent, agreed or not, with who follows it and the next step
const SR_KIND = { demo: 'عرض توضيحي', trial: 'تجربة', quote: 'عرض سعر' },
  SR_ST = { new: ['جديد', 'wait'], contacted: ['تم التواصل', 'info'], demo: ['موعد عرض', 'info'], quoted: ['أُرسل عرض السعر', 'info'], won: ['صار عميلا', 'ok'], lost: ['لم يكتمل', ''] },
  SR_NEED = { hr: 'الموارد البشرية والرواتب', finance: 'المالية والمحاسبة', sales: 'المبيعات', stock: 'المشتريات والمخزون', projects: 'المشاريع', governance: 'الحوكمة ومجلس الإدارة', group: 'مجموعة شركات' },
  SR_LOST = { price: 'السعر', missing: 'تنقصه ميزة يحتاجها', competitor: 'اختار نظاما آخر', timing: 'الوقت غير مناسب', no_reply: 'لم يرد', not_fit: 'لا يناسب نشاطه', other: 'سبب آخر' };
const QT_ST = { queued: ['بانتظار الإرسال', 'wait'], sent: ['أُرسل', 'ok'], failed: ['فشل الإرسال', 'bad'], shared: ['سُلّم ملفا', 'ok'], ready: ['لم يُرسل بعد', 'wait'] };
const qtCan = () => pcan('support') || pcan('billing');
// the signature or the stamp from a photo or a scan: made smaller, and the paper behind the ink taken out
async function signImg(file) {
  const url = URL.createObjectURL(file);
  try {
    const im = new Image(); await new Promise((ok, no) => { im.onload = ok; im.onerror = () => no(new Error(tr('تعذّر قراءة الصورة'))); im.src = url; });
    const k = Math.min(1, 640 / (im.naturalWidth || 640), 360 / (im.naturalHeight || 360)), w = Math.max(1, Math.round((im.naturalWidth || 640) * k)), h = Math.max(1, Math.round((im.naturalHeight || 360) * k));
    const c = document.createElement('canvas'); c.width = w; c.height = h; const g = c.getContext('2d'); g.drawImage(im, 0, 0, w, h);
    const px = g.getImageData(0, 0, w, h), a = px.data, at = (x, y) => (y * w + x) * 4, cs = [at(0, 0), at(w - 1, 0), at(0, h - 1), at(w - 1, h - 1)], low = o => Math.min(a[o], a[o + 1], a[o + 2]);
    if (cs.every(o => a[o + 3] > 250)) { const pb = Math.min(...cs.map(low));   // a picture already without a background stays as it is
      if (pb > 120) for (let o = 0; o < a.length; o += 4) a[o + 3] = Math.round(255 * Math.max(0, Math.min(1, (pb - 12 - low(o)) / 50))); }
    g.putImageData(px, 0, 0); const d = c.toDataURL('image/png'); if (d.length > 400000) throw new Error(tr('الصورة غير صالحة أو كبيرة: ارفع صورة PNG أو JPG')); return d;
  } finally { URL.revokeObjectURL(url); }
}
// 0416: the ready quotation: a written letter; the company, the plan, the price and the text are edited beside the sheet itself
async function quoteForm(x) {   // x: { request | company, name, company_name, email, phone, employees, lang }
  const [pl, of, ct] = await Promise.all([db.rpc('platform_plans_list'), db.rpc('platform_offer_get'), wdContact()]), plans = pl.filter(p => p.active && !p.legacy), sup = !!(S.pme && S.pme.super), sg = of.sign || {}, signed = () => !!(sg.sign_img || sg.stamp_img); let q = null, seq = 0, own = {};
  const area = (n, l, r) => field(l, `<textarea name="${n}" rows="${r}" maxlength="3000"></textarea>`, 'wide');
  const d = modal(tr('عرض سعر') + (x.company_name ? ': ' + uN(x.company_name) : ''), `<div class="qed"><div>
    <div class="fg">${field('اسم المنشأة', inp('company_name', uN(x.company_name || ''), 'maxlength="200" required'), 'wide')}
      ${field('الباقة', `<select name="plan" required>${plans.map(p => opt(p.id, +p.price > 0 ? planLabel(p) : uN(p.name) + ' · ' + tr('بعرض سعر'), '')).join('')}</select>`)}
      ${field('عدد الموظفين', inp('employees', x.employees || '', 'type="number" min="1" max="100000" required'))}
      ${field('الدفع', `<select name="bill">${opt('b', tr('اعرض الطريقتين والعميل يختار'), 'b')}${opt('y', tr('سنوي دفعة واحدة: 12 شهرا بقيمة 10'), 'b')}${opt('m', tr('12 قسطا شهريا بدون الخصم'), 'b')}</select>`)}
      ${sup ? field('السعر الشهري (ريال)', inp('month', '', 'type="number" min="1" step="0.01"') + `<div class="small muted">${esc(tr('اتركه فارغا لسعر الباقة، أو اكتب السعر المتفق عليه'))}</div>`) + field('الخصم من إجمالي السنة (ريال)', inp('discount', '', 'type="number" min="0" step="0.01"')) + field('سبب الخصم', inp('reason', '', 'maxlength="300"') + `<div class="small muted">${esc(tr('لا يظهر في العرض'))}</div>`) : ''}
      ${field('ينتهي العرض في', `<input type="date" name="expires" value="${dayAgo(-30)}" min="${dayAgo(-1)}" max="${dayAgo(-180)}">`)}
      ${field('لغة العرض', `<select name="lang">${opt('ar', 'العربية', x.lang || 'ar')}${opt('en', 'English', x.lang && x.lang !== 'ar' ? 'en' : 'ar')}</select>`)}
      ${field('اسم المستلم', inp('name', x.name || '', 'maxlength="120"'))}${field('بريد العميل', inp('email', x.email || '', 'type="email" dir="ltr"'))}${field('جوال العميل (واتساب)', inp('phone', x.phone || '', 'type="tel" dir="ltr" maxlength="20"'))}</div>
    <details style="margin-top:12px"><summary>${esc(tr('نص العرض'))}</summary><div class="fg" style="margin-top:8px">${area('intro', 'المقدمة', 4)}${area('items', 'ما يشمله العرض (بند في كل سطر)', 6)}${area('terms', 'الشروط (شرط في كل سطر)', 4)}${area('closing', 'الخاتمة', 2)}</div>
      <p class="muted small">${esc(tr('يأخذ {المنشأة} في النص اسم المنشأة المكتوب أعلاه.'))}</p>${sup ? `<button type="button" class="btn sm" id="qdef">${esc(tr('احفظ النص لكل العروض القادمة'))}</button>` : ''}</details>
    ${sup ? `<details style="margin-top:12px"${signed() ? '' : ' open'}><summary>${esc(tr('الختم والتوقيع'))}</summary><div class="fg" style="margin-top:8px">
      ${field('صورة التوقيع', '<input type="file" id="qsg" accept="image/png,image/jpeg,image/webp">')}${field('صورة الختم', '<input type="file" id="qst" accept="image/png,image/jpeg,image/webp">')}
      ${field('اسم الموقّع', inp('sign_name', sg.name || '', 'maxlength="120"'))}${field('صفته', inp('sign_title', sg.title || '', 'maxlength="120"'))}</div>
      <div class="row" style="margin-top:8px"><button type="button" class="btn sm" id="qsx" hidden>${esc(tr('إزالة الختم والتوقيع'))}</button></div>
      <p class="muted small">${esc(tr('ترفعها مرة واحدة وتبقى محفوظة لك. صوّر التوقيع أو الختم على ورقة بيضاء، ويزيل وعد الخلفية.'))}</p></details>
      <label class="row" style="margin-top:10px"><input type="checkbox" name="signed"${signed() ? ' checked' : ''}> <span>${esc(tr('ضع الختم والتوقيع على هذا العرض'))}</span></label>` : ''}
    <p class="muted small">${esc(tr('بعد الحفظ تختار الإيميل أو الواتساب وتعدل نص الرسالة. ولكل عرض رقم محفوظ لا يتغير.'))}</p></div>
    <div class="qpv" aria-live="polite"><div class="small muted" id="qtp"></div><div id="qsh"></div></div></div>`, { wide: true, ok: 'احفظ واختر طريقة الإرسال', onOk: async () => {
      const no = await send('ready'); platformView(); setTimeout(() => quoteShare(no).catch(e => toast(e.message)), 0); } });
  const el = k => d.querySelector(`[name=${k}]`), v = k => { const e = el(k); return e ? (e.type === 'checkbox' ? e.checked : e.value.trim()) : ''; }, TX = ['intro', 'items', 'terms', 'closing'], mods = () => (plans.find(p => p.id === v('plan')) || {}).modules || [];
  const body = () => Object.assign(Object.fromEntries(TX.map(k => [k, v(k)])), v('bill') === 'b' ? { both: true } : {}), bill = () => v('bill') === 'm' ? 'm' : 'y';
  // the wording follows the plan and the language until it is edited by hand
  const words = () => { const t = Object.assign(quoteText(v('lang'), mods()), (of.txt || {})[v('lang')] || {}); TX.forEach(k => { if (!own[k]) el(k).value = t[k]; }); };
  const arg = via => ({ via, request: x.request || null, company: x.company || null, company_name: v('company_name'), plan: v('plan'), employees: v('employees'), bill: bill(), month: v('month') || null, discount: v('discount') || 0, reason: v('reason') || null, expires: v('expires'), name: v('name'), email: v('email'), phone: v('phone') ? telTo(v('phone')) : null, lang: v('lang'), body: body(), signed: !!v('signed') });
  const keepName = () => sup && (v('sign_name') !== (sg.name || '') || v('sign_title') !== (sg.title || '')) ? db.rpc('platform_offer_set', { p: { name: v('sign_name'), title: v('sign_title') } }).then(() => { sg.name = v('sign_name'); sg.title = v('sign_title'); }) : null;
  const send = async via => { await keepName(); return db.rpc('platform_quote_send', { p: arg(via) }); };
  const draw = () => { const sh = d.querySelector('#qsh'); if (!sh) return; if (!q) { sh.innerHTML = ''; return; }
    sh.innerHTML = quoteDoc({ lang: v('lang'), logo: LOGO_L, no: '', today: today(), expires_on: v('expires'), company_name: v('company_name') || '…', to_name: v('name'), plan_name: q.plan, employees: v('employees'), bill: bill(), month: q.month, contact: ct, year: q.year, discount: q.discount, total: q.total, rate: q.rate, seller: q.seller, body: body(), sign: v('signed') ? { sign_img: sg.sign_img, stamp_img: sg.stamp_img, name: v('sign_name'), title: v('sign_title') } : null }); };
  const show = async () => { const box = d.querySelector('#qtp'), n = ++seq; if (!box) return;
    if (!v('plan') || !+v('employees')) { q = null; box.textContent = tr('اكتب عدد الموظفين ليظهر العرض'); return draw(); }
    try { const r = await db.rpc('platform_quote_price', { p_plan: v('plan'), p_employees: +v('employees'), p_bill: bill(), p_discount: +v('discount') || 0, p_month: +v('month') || null }); if (n !== seq) return; q = r; box.textContent = tr('هذا ما يصل إلى العميل'); } catch (e) { if (n !== seq) return; q = null; box.textContent = tr(e.message); }
    draw(); };
  TX.forEach(k => { el(k).oninput = () => { own[k] = true; draw(); }; });
  ['company_name', 'name', 'expires', 'sign_name', 'sign_title', 'signed'].forEach(k => { if (el(k)) el(k).addEventListener('input', draw); });
  ['plan', 'lang'].forEach(k => el(k).addEventListener('change', words)); ['plan', 'employees', 'bill', 'month', 'discount', 'lang'].forEach(k => { if (el(k)) el(k).addEventListener('input', show); });
  if (d.querySelector('#qdef')) d.querySelector('#qdef').onclick = ev => busy(ev.target, async () => { const b = body(); delete b.items; delete b.both; try { await db.rpc('platform_offer_set', { p: { txt: { [v('lang')]: b } } }); of.txt = Object.assign({}, of.txt, { [v('lang')]: b }); toast(tr('تم الحفظ')); } catch (e) { toast(e.message); } });
  const rm = d.querySelector('#qsx'), signUi = () => { if (rm) rm.hidden = !signed(); };
  [['#qsg', 'sign_img'], ['#qst', 'stamp_img']].forEach(([id, k]) => { const f = d.querySelector(id); if (f) f.onchange = async () => { if (!f.files[0]) return; try { const img = await signImg(f.files[0]); await db.rpc('platform_offer_set', { p: { [k]: img } }); sg[k] = img; el('signed').checked = true; signUi(); draw(); toast(tr('تم الحفظ')); } catch (e) { toast(e.message); } }; });
  if (rm) rm.onclick = ev => busy(ev.target, async () => { try { await db.rpc('platform_offer_set', { p: { sign_img: '', stamp_img: '' } }); sg.sign_img = sg.stamp_img = null; el('signed').checked = false; signUi(); draw(); } catch (e) { toast(e.message); } });
  words(); signUi(); show();
}
// the finished sheet: shared as a file from the phone, or saved and attached to the chat by hand (a WhatsApp link cannot carry a file)
async function quoteShare(no) {
  const q = Object.assign(await db.rpc('platform_quote_doc', { p_no: no }), { logo: LOGO_L, contact: await wdContact() });
  return paperShare({ title: tr('عرض سعر') + ' ' + no, html: quoteDoc(q), lang: q.lang, kind: 'quote', send: ['quote', no], c: { who: q.company_name, no, until: q.expires_on, to: q.to_name }, email: q.to_email, phone: q.to_phone, done: () => db.rpc('platform_quote_handed', { p_no: no }).then(() => platformView()).catch(() => {}) });
}
const WD_LANG = { ar: 'عربي', en: 'إنجليزي', both: 'عربي وإنجليزي' };
// every paper leaves from here: by e-mail with the file attached, or by WhatsApp; the one who sends chooses, and edits the text and the file's name
async function paperShare({ title, html, lang, langs, draw, land, kind, send, c = {}, email, phone, done }) {   // langs + draw(lang): the same paper in another language; send: [kind, reference] on the server (none = a sample)
  const of = send ? await db.rpc('platform_offer_get').catch(() => ({})) : {}, sup = !!(S.pme && S.pme.super), own = {}; let way = LS.get('waad.sendby') === 'wa' ? 'wa' : 'mail', T = null, blob = null, turn = 0;
  const node = () => { const n = document.createElement('div'); n.innerHTML = html; if (n.firstElementChild.classList.contains('winv')) return n.firstElementChild; n.className = 'pdoc'; if (land) n.dataset.land = '1'; return n; };
  const d = modal(title, `<div class="qed"><div>${langs ? field('لغة المستند', `<select id="qlg">${langs.map(k => opt(k, tr(WD_LANG[k]), lang)).join('')}</select>`) : ''}
      ${field('اسم الملف', `<input id="qfn" dir="auto" maxlength="160">`)}
      ${send ? `<div class="ptabs pfil" style="margin:12px 0 6px" role="group" aria-label="${esc(tr('طريقة الإرسال'))}"><button type="button" class="btn sm" data-way="mail">${esc(tr('إيميل'))}</button> <button type="button" class="btn sm" data-way="wa">${esc(tr('واتساب'))}</button></div>
      <div data-box="mail">${field('إيميل المستلم', `<input id="qto" type="email" dir="ltr" maxlength="200">`)}${field('عنوان الرسالة', `<input id="qsj" maxlength="200">`)}${field('نص الرسالة', `<textarea id="qbd" rows="10" maxlength="4000"></textarea>`)}
        <div class="row" style="margin-top:10px"><button type="button" class="btn pri" id="qml">${esc(tr('أرسل بالإيميل والملف مرفق'))}</button></div><p class="muted small">${esc(tr('يخرج من بريد وعد، والرد يصل إليه.'))}</p></div>
      <div data-box="wa">${field('جوال المستلم', `<input id="qph" type="tel" dir="ltr" maxlength="20">`)}${field('نص الرسالة', `<textarea id="qmsg" rows="10" maxlength="4000"></textarea>`)}
        <div class="row" style="margin-top:10px"><button type="button" class="btn pri" id="qfs" hidden>${esc(tr('شارك الملف والنص'))}</button><a class="btn wa" id="qfw" target="_blank" rel="noopener">${esc(tr('افتح واتساب بالنص'))}</a></div><p class="muted small" id="qhow">${esc(tr('حمّل الملف، ثم افتح واتساب وأرفقه في المحادثة.'))}</p></div>
      ${sup ? `<button type="button" class="btn sm" id="qkeep">${esc(tr('احفظ النص لهذا النوع من المستندات'))}</button>` : ''}<div id="qlog"></div>` : ''}
      <p id="qst1" role="status" style="margin-top:12px"></p><div class="row"><button type="button" class="btn" id="qfd" disabled>${esc(tr('حمّل الملف'))}</button><button type="button" class="btn" id="qfp">${esc(tr('طباعة'))}</button></div></div><div class="qpv"><div id="qsh">${html}</div></div></div>`, { wide: true });
  const q = k => d.querySelector(k), fn = q('#qfn'), file = () => (paperClean(fn.value) || 'Waad') + '.pdf', tl = () => lang === 'en' ? 'en' : 'ar', key = () => 'm_' + kind + '_' + tl(), digits = () => { const p = q('#qph').value.trim(); return p ? telTo(p).replace(/\D/g, '') : ''; };
  const link = () => { q('#qfw').href = 'https://wa.me/' + digits() + '?text=' + encodeURIComponent(q('#qmsg').value); };
  // the name and the words follow the kind and the language until they are edited by hand
  const words = () => { if (!own.fn) fn.value = kind ? paperName(kind, lang, c.who, c.no) : title; if (!send) return; T = paperText(kind, tl(), c, (of.txt || {})[key()]); if (!own.sj) q('#qsj').value = T.subject; if (!own.bd) q('#qbd').value = T.mail; if (!own.ms) q('#qmsg').value = T.wa; ['#qsj', '#qbd', '#qmsg'].forEach(k => { q(k).dir = tl() === 'en' ? 'ltr' : 'rtl'; }); link(); };
  const show = () => { d.querySelectorAll('[data-box]').forEach(b => b.hidden = b.dataset.box !== way); d.querySelectorAll('[data-way]').forEach(b => { b.classList.toggle('pri', b.dataset.way === way); b.setAttribute('aria-pressed', b.dataset.way === way); }); };
  const st = q('#qst1'), save = q('#qfd'), gone = () => { if (done) { const f = done; done = null; f(); } };
  const print = () => { const n = node(); d.close(); printWith(n, land ? '@page{size:A4 landscape;margin:8mm}' : '@page{size:A4 portrait;margin:12mm}'); }; q('#qfp').onclick = print;
  save.onclick = () => { if (blob) { anSave(blob, file()); gone(); } }; fn.oninput = () => { own.fn = 1; };
  const make = async () => { const me = ++turn; blob = null; save.disabled = true; if (send) q('#qfs').hidden = true; st.textContent = tr('نجهّز ملف PDF…');
    try { const b = await pdfBlob(node(), fn.value); if (me !== turn) return; blob = b; save.disabled = false; st.textContent = tr('الملف جاهز.');
      if (send && typeof File === 'function' && navigator.canShare && navigator.canShare({ files: [new File([b], 'a.pdf', { type: 'application/pdf' })] })) { q('#qfs').hidden = false; q('#qhow').textContent = tr('«شارك الملف والنص» يفتح قائمة المشاركة: اختر واتساب ثم العميل. أو حمّل الملف وأرفقه بنفسك.'); }
    } catch (e) { if (me === turn) st.textContent = tr('تعذر إنشاء PDF في هذا المتصفح، استخدم «طباعة» ثم «حفظ بصيغة PDF»'); } };
  if (send) {
    q('#qto').value = email || ''; q('#qph').value = phone || ''; q('#qph').oninput = link; q('#qsj').oninput = () => { own.sj = 1; }; q('#qbd').oninput = () => { own.bd = 1; }; q('#qmsg').oninput = () => { own.ms = 1; link(); };
    d.querySelectorAll('[data-way]').forEach(b => b.onclick = () => { way = b.dataset.way; LS.set('waad.sendby', way); show(); }); show();
    q('#qfw').addEventListener('click', gone); q('#qfs').onclick = () => navigator.share({ files: [new File([blob], file(), { type: 'application/pdf' })], text: q('#qmsg').value }).then(gone).catch(() => {});
    const log = async () => { const v = await db.rpc('platform_paper_log', { p_kind: send[0], p_ref: send[1] }).catch(() => []), el = q('#qlog'); if (!el) return; el.innerHTML = v.length ? `<h3 style="margin:12px 0 4px">${esc(tr('أُرسل بالإيميل إلى'))}</h3>` + v.map(m => `<div class="small"><span dir="ltr" data-nt>${esc(m.email)}</span> · <span class="num">${esc(saT(m.at).slice(0, 16))}</span> <span class="badge ${QT_ST[m.status][1]}">${esc(tr(QT_ST[m.status][0]))}</span>${m.status === 'failed' ? ` <button type="button" class="btn sm" data-pr="${esc(m.id)}">${esc(tr('إعادة الإرسال'))}</button>` : ''}</div>`).join('') : '';
      el.querySelectorAll('[data-pr]').forEach(b => b.onclick = () => busy(b, () => db.rpc('platform_paper_retry', { p_id: b.dataset.pr }).then(log).catch(e => toast(e.message)))); };
    q('#qml').onclick = ev => busy(ev.target, async () => { try { await db.rpc('platform_paper_send', { p: { kind: send[0], ref: send[1], lang, email: q('#qto').value, subject: q('#qsj').value, body: q('#qbd').value, file: fn.value } }); toast(tr('الرسالة في طريقها إلى') + ' ' + q('#qto').value.trim()); await log(); } catch (e) { showErr($('#merr', d), e); } });
    if (q('#qkeep')) q('#qkeep').onclick = ev => busy(ev.target, async () => { const old = (of.txt || {})[key()] || {}, sj = [['who', c.who], ['no', c.no], ['until', c.until]].reduce((t, [k, v]) => v && String(v).length > 2 ? t.split(v).join('{' + k + '}') : t, q('#qsj').value), keep = Object.assign({}, old, way === 'mail' ? { subject: sj, mail: paperKeep(q('#qbd').value, lang, c) } : { wa: paperKeep(q('#qmsg').value, lang, c) });
      try { await db.rpc('platform_offer_set', { p: { txt: { [key()]: keep } } }); of.txt = Object.assign({}, of.txt, { [key()]: keep }); toast(tr('تم الحفظ')); } catch (e) { toast(e.message); } });
    log();
  }
  if (langs) q('#qlg').onchange = ev => { lang = ev.target.value; html = draw(lang); q('#qsh').innerHTML = html; wdFit(d); words(); make(); };
  words(); wdFit(d); await make();
}
const paperClean = s => xClean(String(s || '')).replace(/[\\/:*?"<>|]+/g, ' ').replace(/(\.pdf)+$/i, '').replace(/\s+/g, ' ').trim();
// a paper of a fixed width is made small enough for the room beside the fields
const wdFit = d => d.querySelectorAll('#qsh>.wd,#qsh>.wd2,#qsh>.winv').forEach(e => { const w = parseFloat(e.style.width) || 704, r = e.closest('.qpv').clientWidth; if (w && r) e.style.zoom = Math.min(1, (r - 2) / w).toFixed(3); });
async function quotesBox(box, arg, all) {
  if (!box || !qtCan()) return; const v = await db.rpc('platform_quotes_of', arg).catch(() => []); if (!v.length) return;
  box.innerHTML = `<h3 style="margin:14px 0 6px">${esc(tr('عروض الأسعار'))}</h3>` + tbl([{ t: 'الرقم', h: q => `<span class="num">${esc(q.no)}</span><div class="small muted num">${esc(saT(q.at).slice(0, 10))}</div>` }, ...(all ? [{ t: 'المنشأة', h: q => `<span data-nt>${esc(uN(q.company))}</span>` }] : []), { t: 'الباقة', h: q => `${esc(uN(q.plan))}<div class="small muted"><span class="num">${q.employees}</span> ${esc(tr('موظف'))}</div>` },
    { t: 'الإجمالي للسنة', r: 1, h: q => money0(q.total) }, { t: 'ساري حتى', h: q => `<span class="num">${esc(q.expires)}</span>` }, { t: 'الحالة', h: q => `<span class="badge ${QT_ST[q.status][1]}">${esc(tr(QT_ST[q.status][0]))}</span>${q.status === 'failed' ? ` <button type="button" class="btn sm" data-qr="${esc(q.id)}">${esc(tr('إعادة الإرسال'))}</button>` : ''}` },
    { t: 'الملف', h: q => `<button type="button" class="btn sm" data-qo="${esc(q.no)}">${esc(tr('افتح العرض'))}</button>` }], v, all ? { cards: true } : { search: false });
  $$('[data-qr]', box).forEach(b => b.onclick = async () => { try { await db.rpc('platform_quote_retry', { p_id: b.dataset.qr }); box.innerHTML = ''; quotesBox(box, arg, all); } catch (e) { toast(e.message); } });
  box.onclick = ev => { const b = ev.target.closest('[data-qo]'); if (b) busy(b, () => quoteShare(b.dataset.qo).catch(e => toast(e.message))); };
}
const srOpen = r => !['won', 'lost'].includes(r.status), srDay = r => r.demo_at ? saT(r.demo_at).slice(0, 10) : '';
// what waits for the team today: a new request, a step whose day came, an appointment today
const srDue = rows => rows.filter(r => srOpen(r) && (r.status === 'new' || (r.next_on && r.next_on <= today()) || srDay(r) === today()));
const srNext = r => [r.demo_at && srDay(r) >= today() ? `${esc(tr('العرض'))} <span class="num">${esc(saT(r.demo_at))}</span>` : '',
  r.next_step || r.next_on ? `<span data-nt>${esc(r.next_step || '')}</span>${r.next_on ? ` <span class="num ${r.next_on < today() ? 'bad' : 'muted'}">${esc(r.next_on)}</span>` : ''}` : ''].filter(Boolean).join('<br>') || '—';
const srCols = () => [{ t: 'المنشأة', h: r => `<b data-nt>${esc(r.company)}</b><div class="small muted"><span class="num" dir="ltr">${esc(r.size)}</span> ${esc(tr('موظف'))}${r.city ? ' · <span data-nt>' + esc(r.city) + '</span>' : ''}</div>` },
  { t: 'الاسم', h: r => `<span data-nt>${esc(r.name)}</span>${r.job ? `<div class="small muted" data-nt>${esc(r.job)}</div>` : ''}` },
  { t: 'الطلب', h: r => `${esc(tr(SR_KIND[r.kind]))}<div class="small muted num">${esc(saT(r.created_at).slice(0, 10))}</div>` },
  { t: 'الحالة', h: r => `<span class="badge ${SR_ST[r.status][1]}">${esc(tr(SR_ST[r.status][0]))}</span>${r.lost_why ? `<div class="small muted">${esc(tr(SR_LOST[r.lost_why]))}</div>` : ''}${r.became_name ? `<div class="small"><a href="#/company/${esc(r.became_company)}" data-nt>${esc(r.became_name)}</a></div>` : ''}` },
  { t: 'قيمة العرض', r: 1, h: r => r.quote_amount ? money0(r.quote_amount) : '—' }, { t: 'المسؤول', h: r => r.assigned ? `<span dir="ltr">${esc(r.assigned)}</span>` : '—' }, { t: 'القادم', h: srNext },
  { t: 'التواصل', h: r => `<div class="row" style="gap:4px;flex-wrap:wrap">${phoneBtns(r.phone)}</div>` }];
async function srForm(r) {
  const [team, cos] = await Promise.all([db.rpc('platform_team').catch(() => []), db.rpc('platform_companies').catch(() => [])]), dt = (n, v, t) => `<input type="${t}" name="${n}" value="${esc(v || '')}">`;
  const mine = cos.filter(c => !c.sandbox_of), same = r.became_company || (mine.find(c => (c.owner_email || '').toLowerCase() === r.email) || {}).company_id || '';
  const d = modal(uT(r.company), `<p class="small muted" style="margin-top:0"><span data-nt>${esc(r.name)}${r.job ? ' · ' + esc(r.job) : ''}</span> · <span class="num" dir="ltr">${esc(r.phone)}</span> · <span dir="ltr">${esc(r.email)}</span></p>
    <p>${esc(tr(SR_KIND[r.kind]))} · <span class="num" dir="ltr">${esc(r.size)}</span> ${esc(tr('موظف'))}${(r.needs || []).length ? '<br>' + esc(tr('يحتاج')) + ': ' + r.needs.map(k => esc(tr(SR_NEED[k] || k))).join('، ') : ''}</p>
    ${r.note ? `<div class="card" style="padding:10px 12px" data-nt>${esc(r.note)}</div>` : ''}
    <div class="row" style="gap:8px;flex-wrap:wrap;margin:8px 0">${qtCan() && !['won', 'lost'].includes(r.status) ? `<button type="button" class="btn sm pri" id="srq">${esc(tr('إرسال عرض السعر'))}</button>` : ''} ${phoneBtns(r.phone)} ${mailBtns(r.email, r.lang && r.lang !== 'ar' ? 'Waad: your request' : 'وعد: ' + SR_KIND[r.kind])}</div><div id="srqs"></div>
    <div class="fg">${field('الحالة', `<select name="status">${Object.entries(SR_ST).map(([k, v]) => opt(k, tr(v[0]), r.status)).join('')}</select>`)}
      ${field('المسؤول', `<select name="assigned"><option value="">—</option>${team.filter(m => m.username).map(m => opt(m.username, m.username, r.assigned)).join('')}</select>`)}
      <div data-on="demo quoted won">${field('موعد العرض', dt('demo_at', r.demo_at ? saT(r.demo_at).slice(0, 16).replace(' ', 'T') : '', 'datetime-local'))}</div>
      <div data-on="quoted won">${field('قيمة العرض في السنة، شاملة الضريبة', `<input type="number" name="quote_amount" min="1" step="0.01" value="${esc(r.quote_amount || '')}">`)}</div>
      <div data-on="quoted won">${field('تاريخ إرسال العرض', dt('quote_on', r.quote_on, 'date') + `<div class="small muted">${esc(tr('زر «إرسال عرض السعر» يعبئها وحده. اكتبها هنا فقط لعرض أرسلته من خارج وعد.'))}</div>`)}</div>
      <div data-on="lost">${field('سبب عدم الاتفاق', `<select name="lost_why"><option value="">${esc(tr('اختر…'))}</option>${Object.entries(SR_LOST).map(([k, t]) => opt(k, tr(t), r.lost_why)).join('')}</select>`)}</div>
      <div data-on="won">${field('منشأته في وعد', `<select name="became"><option value="">${esc(tr('لم يسجّل بعد'))}</option>${mine.map(c => opt(c.company_id, uN(c.name), same)).join('')}</select>`)}</div>
      <div data-on="new contacted demo quoted">${field('الخطوة القادمة', inp('next_step', r.next_step, 'maxlength="300"'))}</div>
      <div data-on="new contacted demo quoted">${field('موعدها', dt('next_on', r.next_on, 'date'))}</div>
      ${field('ملاحظة للفريق', `<textarea name="note" rows="3" maxlength="1000">${esc(r.staff_note || '')}</textarea>`, 'wide')}</div><div id="srsteps"></div>`, {
    wide: true, ok: 'حفظ', onOk: async f => {
      await db.rpc('platform_site_request_save', { p_id: r.id, p: { status: f.status, assigned: f.assigned || null, demo_at: f.demo_at || null, quote_amount: f.quote_amount || null, quote_on: f.quote_on || null, next_step: f.next_step || null, next_on: f.next_on || null,
        lost_why: f.lost_why || null, became: f.became || null, note: f.note || null } }); toast(tr('تم الحفظ')); platformView(); } });
  bindCopy(d); quotesBox(d.querySelector('#srqs'), { p_request: r.id });
  if (d.querySelector('#srq')) d.querySelector('#srq').onclick = () => { const n = /(\d+)\D*$/.exec(r.size || ''); d.close(); quoteForm({ request: r.id, name: r.name, company_name: r.company, email: r.email, phone: r.phone, lang: r.lang, employees: n ? +n[1] : '' }).catch(e => toast(e.message)); };
  const sel = d.querySelector('[name=status]'), on = () => d.querySelectorAll('[data-on]').forEach(x => { x.hidden = !x.dataset.on.split(' ').includes(sel.value); });
  sel.onchange = on; on();
  db.rpc('platform_site_request_steps', { p_id: r.id }).then(v => { const el = d.querySelector('#srsteps'); if (el && v.length) el.innerHTML = `<h3 style="margin:14px 0 6px">${esc(tr('خطوات الطلب'))}</h3>`
    + v.map(x => `<div class="pnote"><div class="small muted"><span class="num">${esc(saT(x.at))}</span> · <span dir="ltr">${esc(x.by || '')}</span></div><div>${plChanges({ area: 'site_requests', act: 'edit', ch: x.ch })}</div></div>`).join(''); }).catch(() => {});
}
PV.requests = async page => {
  const f0 = LS.get('waad.srf'), fk = SR_ST[f0] || f0 === 'all' ? f0 : 'open', [all, fun] = await Promise.all([db.rpc('platform_site_requests', { p_status: null }), db.rpc('platform_site_funnel', { p_days: 30 }).catch(() => [])]), [fo, , fs] = funSum(fun), inF = k => k === 'all' ? all : k === 'open' ? all.filter(srOpen) : all.filter(r => r.status === k), rows = inF(fk);
  const quoted = inF('quoted'), won = inF('won').length, done = won + inF('lost').length, demos = all.filter(r => srOpen(r) && srDay(r) >= today()).length;
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('طلبات العروض'))}</h1><div class="muted">${esc(tr('من طلب عرضا أو تجربة أو عرض سعر من الموقع. وعدناهم بالتواصل خلال يوم عمل.'))}</div>
      ${fo ? `<div class="small muted">${esc(tr('آخر 30 يوما'))}: ${esc(tr('فتحوا النموذج'))} <b class="num">${fo}</b>، ${esc(tr('أرسلوا الطلب'))} <b class="num">${fs}</b> · <a href="#/site">${esc(tr('التفصيل'))}</a></div>` : ''}</div>${qtCan() ? `<button class="btn pri" id="qnew">${esc(tr('عرض سعر جديد'))}</button>` : ''}</div>
    <div class="grid" style="margin-bottom:14px">${pkpi('تنتظر متابعتك اليوم', srDue(all).length)}${pkpi('مواعيد عرض قادمة', demos)}${pkpi('عروض أسعار تنتظر الرد', quoted.length ? money0(quoted.reduce((a, r) => a + (+r.quote_amount || 0), 0)) : 0, quoted.length ? 'في السنة' : '')}${pkpi('نسبة من صار عميلا', pct(won, done))}</div>
    <div class="ptabs pfil">${[['open', 'المفتوحة'], ...Object.entries(SR_ST).map(([k, v]) => [k, v[0]]), ['all', 'الكل']].map(([k, t]) => `<a href="#" data-srf="${k}"${k === fk ? ' aria-current="page"' : ''}>${esc(tr(t))} <span class="num">${inF(k).length}</span></a>`).join('')}</div>
    ${tbl(srCols(), rows, { empty: 'لا توجد طلبات هنا', cards: true, onRow: true })}<div class="card" id="qall" style="margin-top:14px" hidden></div>`;
  if ($('#qnew', page)) $('#qnew', page).onclick = () => quoteForm({}).catch(e => toast(e.message));
  { const qa = $('#qall', page); quotesBox(qa, {}, true).then(() => { qa.hidden = !qa.innerHTML; }); }
  $$('[data-srf]', page).forEach(a => a.onclick = e => { e.preventDefault(); LS.set('waad.srf', a.dataset.srf); platformView(); });
  bindRows(page, rows, r => srForm(r).catch(e => toast(e.message)));
};

/* ---------- 0393: what the Waad team did: who, when, where and what changed. Written by the database itself; nobody edits it ---------- */
const PL_AREA = { platform_seat_bills: 'مطالبات زيادة الموظفين', company_subscriptions: 'الاشتراكات', platform_payments: 'الدفعات', platform_refunds: 'المبالغ المردودة', platform_plans: 'الباقات والأسعار', platform_contracts: 'العقود', platform_admins: 'فريق وعد وصلاحياته', platform_settings: 'إعدادات اللوحة',
  platform_sla: 'أرقام مستوى الخدمة', platform_announcements: 'الإعلانات', platform_status_notes: 'الحوادث والصيانة', site_content: 'محتوى الموقع', law_firms: 'المكاتب المهنية', law_firm_applications: 'طلبات المكاتب المهنية', company_deletions: 'حذف المنشآت',
  company_exports_log: 'تصدير بيانات المنشآت', waad_ideas: 'اقتراحات المشتركين', support_tickets: 'طلبات الدعم', site_requests: 'طلبات العروض', platform_quotes: 'عروض الأسعار', platform_offer: 'الختم والتوقيع', platform_docs: 'مستندات وعد', platform_paper_mails: 'إرسال المستندات' };
const PL_ACT = { add: ['إضافة', 'ok'], edit: ['تعديل', 'info'], delete: ['حذف', 'bad'] };
const PL_F = { why: 'السبب', ref: 'رقم الحوالة', price_per: 'السعر عن', status: 'الحالة', plan: 'الباقة', plan_id: 'الباقة', modules: 'الأقسام', max_users: 'حد المستخدمين', max_employees: 'حد الموظفين', trial_ends: 'التجربة حتى', sub_ends: 'الاشتراك حتى', note: 'ملاحظة', extra_storage_gb: 'مساحة إضافية', max_file_mb: 'حد حجم الملف',
  billed_employees: 'الموظفون المسعّرون', bill_mode: 'طريقة الدفع', contract_start: 'بداية العقد', contract_end: 'نهاية العقد', monthly_amount: 'القسط الشهري', purge_hold_until: 'مهلة قرار الحذف', unpaid_from: 'غير مدفوع من', amount: 'المبلغ', paid_on: 'تاريخ الدفع', method: 'الطريقة',
  days: 'المدة بالأيام', inv_no: 'رقم الفاتورة', note_no: 'رقم الإشعار', reason: 'السبب', name: 'الاسم', price: 'السعر', period_days: 'المدة بالأيام', active: 'مفعّل', included_employees: 'المشمول في الباقة', extra_price: 'سعر الموظف الإضافي', storage_gb: 'المساحة', tier: 'الفئة',
  contract_no: 'رقم العقد', kind: 'النوع', signed_on: 'تاريخ التوقيع', starts_on: 'البداية', ends_on: 'النهاية', starts_at: 'البداية', ends_at: 'النهاية', resolved_at: 'وقت الحل', username: 'اسم المستخدم', perms: 'الصلاحيات', is_super: 'مالك المنصة', can_export: 'صلاحية التصدير',
  default_trial_days: 'مدة التجربة', default_modules: 'أقسام التجربة', require_approval: 'قبول المنشآت قبل البدء', require_admin_mfa: 'التحقق بخطوتين للفريق', grace_days: 'أيام السماح', renew_days: 'أيام التذكير بالتجديد', body_ar: 'النص', title_ar: 'العنوان', value: 'النص', key: 'الموضع',
  company_name: 'المنشأة', reply: 'الرد', assigned_to: 'المسؤول', demo_at: 'موعد العرض', quote_amount: 'قيمة العرض', quote_on: 'تاريخ إرسال العرض', next_step: 'الخطوة القادمة', next_on: 'موعد الخطوة', lost_why: 'سبب عدم الاتفاق', staff_note: 'ملاحظة للفريق', became_company: 'منشأته في وعد',
  checks: 'خطوات التحقق', with_files: 'مع الملفات', by_email: 'من صدّرها', deleted_by_email: 'من حذفها', users_removed: 'حسابات حُذفت' };
const PL_UID = /^[0-9a-f]{8}-[0-9a-f]{4}-/i;
function plVal(area, k, v) {
  if (v == null || v === '') return esc(tr('فارغ'));
  if (typeof v === 'boolean') return esc(tr(v ? 'نعم' : 'لا'));
  if (Array.isArray(v)) return v.map(m => esc(tr(k === 'perms' ? (PPERMS.find(p => p[0] === m) || [m, m])[1] : MODULES[m] || String(m)))).join('، ') || esc(tr('فارغ'));
  if (typeof v === 'object') return '…';
  const st = { company_subscriptions: SUB_ST, site_requests: SR_ST, support_tickets: TK_ST }[area];
  if (k === 'status' && st && st[v]) return esc(tr(st[v][0]));
  if (k === 'kind' && (SR_KIND[v] || v === 'subscription')) return esc(tr(SR_KIND[v] || 'اشتراك'));
  if (k === 'lost_why') return esc(tr(SR_LOST[v] || v)); if (k === 'method') return esc(tr(PAY_M[v] || v));
  if (/amount|price$/.test(k)) return money0(v);
  if (/^\d{4}-\d\d-\d\dT/.test(v)) return `<span class="num">${esc(saT(v))}</span>`;
  return typeof v === 'number' || /^[\d\s.:-]+$/.test(v) ? `<span class="num">${esc(v)}</span>` : `<span data-nt>${esc(String(v).slice(0, 160))}</span>`;
}
// one line per field: before ← after. An internal reference (a plan's or a person's number) says only that it changed
const plChanges = l => Object.entries(l.ch || {}).filter(([k]) => PL_F[k] && !(k === 'plan_id' && l.ch.plan)).map(([k, v]) => { const n = `<span class="muted">${esc(tr(PL_F[k]))}:</span> `, id = x => typeof x === 'string' && PL_UID.test(x);
  if (l.act === 'edit' && Array.isArray(v)) return `<div class="small">${n}${id(v[0]) || id(v[1]) || (v[0] && typeof v[0] === 'object' && !Array.isArray(v[0])) ? esc(tr('تغيّر')) : `${plVal(l.area, k, v[0])} ← <b>${plVal(l.area, k, v[1])}</b>`}</div>`;
  return id(v) ? '' : v === true && k === 'reply' ? `<div class="small">${esc(tr('كُتب الرد أو تغيّر'))}</div>` : `<div class="small">${n}${plVal(l.area, k, v)}</div>`; }).join('') || `<span class="small muted">${esc(tr('إعداد داخلي'))}</span>`;
const plCols = one => [{ t: 'الوقت', h: l => `<span class="num">${esc(saT(l.at))}</span>` }, { t: 'من', h: l => `<span dir="ltr">${esc(uT(l.by_name) || '—')}</span>` },
  { t: 'أين', h: l => `${esc(tr(PL_AREA[l.area] || l.area))} ${(a => `<span class="badge ${a[1]}">${esc(tr(a[0]))}</span>`)(l.area === 'company_deletions' ? PL_ACT.delete : PL_ACT[l.act])}${!one && l.co_name ? `<div class="small">${l.co && l.area !== 'company_deletions' ? `<a href="#/company/${esc(l.co)}" data-nt>${esc(l.co_name)}</a>` : `<span data-nt>${esc(l.co_name)}</span>`}</div>` : ''}` },
  { t: 'ما تغيّر', h: plChanges }];
PV.log = async page => {
  if (!pcan('team')) { page.innerHTML = `<h1>${esc(tr('سجل الفريق'))}</h1><div class="note">${esc(tr('هذه الصفحة لمن له صلاحية إدارة الفريق.'))}</div>`; return; }
  const f = Object.assign({ from: dayAgo(30), to: today(), by: '', area: '', q: '' }, S.plf || {}), ask = b => db.rpc('platform_log_list', { p: Object.assign({}, f, b ? { before: b } : {}) });
  const [team, first] = await Promise.all([db.rpc('platform_team').catch(() => []), ask()]); let rows = first, more = first.length === 200;
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('سجل الفريق'))}</h1><div class="muted">${esc(tr('كل ما غيّره فريق وعد من هذه اللوحة: من، ومتى، وماذا كان قبله. يُكتب وحده، ولا يستطيع أحد تعديله أو حذفه.'))}</div></div></div>
    <form id="plf" class="row" style="gap:8px;flex-wrap:wrap;margin-bottom:12px"><input type="search" name="q" value="${esc(f.q)}" placeholder="${esc(tr('ابحث في السجل'))}" aria-label="${esc(tr('ابحث في السجل'))}" style="width:auto;flex:1;min-width:180px">
      <select name="by" aria-label="${esc(tr('من'))}" style="width:auto"><option value="">${esc(tr('كل الفريق'))}</option>${team.filter(m => m.username).map(m => opt(m.username, m.username, f.by)).join('')}</select>
      <select name="area" aria-label="${esc(tr('أين'))}" style="width:auto"><option value="">${esc(tr('كل الأماكن'))}</option>${Object.entries(PL_AREA).map(([k, t]) => opt(k, tr(t), f.area)).join('')}</select>
      <input type="date" name="from" value="${esc(f.from)}" aria-label="${esc(tr('من تاريخ'))}" style="width:auto"><input type="date" name="to" value="${esc(f.to)}" aria-label="${esc(tr('إلى تاريخ'))}" style="width:auto"><button class="btn pri">${esc(tr('عرض'))}</button></form><div id="plb"></div>`;
  const draw = () => { const b = $('#plb', page); b.innerHTML = tbl(plCols(), rows, { empty: 'لا توجد إجراءات في هذه المدة', search: false }) + (more ? `<button type="button" class="btn" id="plm" style="margin-top:10px">${esc(tr('عرض الأقدم'))}</button>` : '');
    if ($('#plm', b)) $('#plm', b).onclick = ev => busy(ev.target, async () => { const v = await ask(rows[rows.length - 1].id); rows = rows.concat(v); more = v.length === 200; draw(); }); };
  draw();
  $('#plf', page).onsubmit = ev => { ev.preventDefault(); S.plf = formData(ev.target); platformView(); };
};
PV.support = async page => {
  const fk = ['open', 'answered', 'closed', 'all'].includes(LS.get('waad.tkf')) ? LS.get('waad.tkf') : 'open';
  const sk = LS.get('waad.tks') === 'sales', all = await db.rpc('platform_tickets', { p_status: fk === 'all' ? null : fk }), rows = sk ? all.filter(r => r.kind === 'sales') : all;   // the server lists sales requests first
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('طلبات الدعم'))}</h1><div class="muted">${esc(tr('أسئلة ومشاكل واقتراحات من مدراء المنشآت. ردّك يظهر لهم في النظام ويوصلهم على الإيميل.'))}</div></div></div>
    <div class="ptabs pfil">${[['open', 'بانتظار الرد'], ['answered', 'تم الرد'], ['closed', 'مغلق'], ['all', 'الكل']].map(([k, t]) => `<a href="#" data-tf="${k}"${k === fk ? ' aria-current="page"' : ''}>${esc(tr(t))}</a>`).join('')}
      <a href="#" data-tks${sk ? ' aria-current="page"' : ''}>${esc(tr('المبيعات فقط'))} <span class="num">${all.filter(r => r.kind === 'sales').length}</span></a></div>
    ${tbl([{ t: 'الطلب', h: r => `${r.kind === 'sales' ? `<span class="badge wait">${esc(tr('مبيعات'))}</span> ` : ''}<b data-nt>${esc(r.subject)}</b><div class="small muted">${esc(tr(TK_KIND[r.kind] || r.kind))}${r.route ? ' · <span dir="ltr">' + esc(r.route) + '</span>' : ''}</div>` },
      { t: 'المنشأة', h: r => esc(r.company) + `<div class="small muted" dir="ltr">${esc(r.author || '')}</div>` },
      { t: 'الحالة', h: r => `<span class="badge ${TK_ST[r.status][1]}">${esc(tr(TK_ST[r.status][0]))}</span>` },
      { t: 'التاريخ', h: r => `<span class="num">${esc(saT(r.created_at))}</span>` }], rows, { empty: 'لا توجد طلبات هنا', cards: true, onRow: true })}`;
  $$('[data-tf]', page).forEach(a => a.onclick = e => { e.preventDefault(); LS.set('waad.tkf', a.dataset.tf); LS.set('waad.tks', ''); platformView(); });
  $('[data-tks]', page).onclick = e => { e.preventDefault(); LS.set('waad.tks', sk ? '' : 'sales'); platformView(); };
  bindRows(page, rows, ticketForm);
};
function ticketForm(r) {
  const d = modal(uT(r.subject), `<p class="small muted" style="margin-top:0">${esc(r.company)} · <span dir="ltr">${esc(r.author || '')}</span> · <span class="num">${esc(saT(r.created_at))}</span>${r.route ? ' · <span dir="ltr">' + esc(r.route) + '</span>' : ''}</p>
    <div class="supb card" style="padding:10px 12px" data-nt>${esc(r.body)}</div><div id="tkth"></div>
    <div class="row" style="gap:6px;flex-wrap:wrap;margin-top:12px" data-nt>${esc(tr('ردود جاهزة'))}: ${cannedList().map((c, i) => `<button type="button" class="btn sm" data-cn="${i}">${esc(c[0])}</button>`).join('')}
      <button type="button" class="btn sm" id="cnsave">${esc(tr('احفظ الرد كرد جاهز'))}</button></div>
    <div class="fg" style="margin-top:8px">${field(r.reply ? 'رد جديد' : 'ردّك', `<textarea name="reply" rows="6" maxlength="3000"></textarea>`, 'wide')}
      ${field('الحالة', `<select name="status">${opt('answered', tr('تم الرد'), r.status === 'open' ? 'answered' : r.status)}${opt('open', tr('بانتظار الرد'), r.status === 'open' ? '' : r.status)}${opt('closed', tr('مغلق'), r.status)}</select>`)}</div>
    <div class="row" style="gap:8px;flex-wrap:wrap;margin-top:8px">${mailBtns(r.author, 'وعد: ' + r.subject)}</div>`, {
    wide: true, ok: 'حفظ وإرسال', onOk: async f => {
      if (f.status === 'answered' && !(f.reply || '').trim() && !r.reply) throw new Error('اكتب الرد');
      await db.rpc('platform_reply_ticket', { p_id: r.id, p_reply: f.reply || null, p_status: f.status });
      toast(tr('تم الحفظ، يوصل الرد للعميل على الإيميل خلال دقائق')); platformView();
    } });
  bindCopy(d);
  if (r.reply) db.rpc('platform_ticket_thread', { p_id: r.id }).then(v => { const el = d.querySelector('#tkth'); if (el) el.innerHTML = `<h3 style="margin:12px 0 6px">${esc(tr('الردود السابقة'))}</h3>`
    + v.map(x => `<div class="pnote"><div class="small muted"><span class="num">${esc(x.at ? saT(x.at) : '')}</span> <span dir="ltr">${esc(x.by || '')}</span></div><div data-nt style="white-space:pre-line">${esc(x.body)}</div></div>`).join(''); }).catch(() => {});
  const ta = d.querySelector('[name=reply]');
  d.querySelectorAll('[data-cn]').forEach(bt => bt.onclick = () => { const t = cannedList()[+bt.dataset.cn][1], at = ta.selectionStart ?? ta.value.length;
    ta.value = ta.value.slice(0, at) + t + ta.value.slice(ta.selectionEnd ?? at); ta.focus(); });
  d.querySelector('#cnsave').onclick = () => { const t = ta.value.trim(); if (t.length < 10) return toast(tr('اكتب الرد أولا'));
    const name = prompt(tr('اسم مختصر للرد الجاهز')); if (!name) return;
    const mine = LS.get('waad.canned') || []; mine.push([name.slice(0, 30), t]); LS.set('waad.canned', mine.slice(-20)); toast(tr('حُفظ الرد الجاهز على هذا الجهاز')); d.close(); ticketForm(r); };
}
// the built-in replies (support_lib.js) plus the ones this team member saved on this device
const cannedList = () => [...CANNED, ...(LS.get('waad.canned') || [])];

/* ---------- script errors users ran into (message, place, screen; no record contents) ---------- */
PV.errors = async page => {
  const n = [1, 7, 30].includes(LS.get('waad.errdays')) ? LS.get('waad.errdays') : 7;
  const rows = await db.rpc('platform_errors', { p_days: n });
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('أخطاء النظام'))}</h1><div class="muted">${esc(tr('أخطاء حدثت في متصفحات المستخدمين، مجمّعة حسب الرسالة، ولا تتضمن أي بيانات من داخل المنشآت.'))}</div></div>
      <select id="edays" style="width:auto">${[1, 7, 30].map(d => opt(d, d === 1 ? tr('آخر يوم') : tr('آخر') + ' ' + arCount(d, 'يوم'), n)).join('')}</select></div>
    <div class="grid" style="margin-bottom:14px">${pkpi('أخطاء مختلفة', rows.length)}${pkpi('مرات الحدوث', rows.reduce((a, r) => a + r.times, 0))}${pkpi('منشآت تأثرت', rows.length ? Math.max(...rows.map(r => r.companies)) : 0, 'أعلى عدد لخطأ واحد')}</div>
    ${tbl([{ t: 'الخطأ', h: r => `<span dir="ltr" class="small" style="word-break:break-word">${esc(r.message)}</span>` }, { t: 'الشاشة', h: r => `<span dir="ltr" class="small">${esc(r.route || '—')}</span>` },
      { t: 'عدد المرات', r: 1, h: r => r.times }, { t: 'مستخدمين', r: 1, h: r => r.users }, { t: 'منشآت', r: 1, h: r => r.companies },
      { t: 'آخر مرة', h: r => `<span class="num">${esc(saT(r.last_at))}</span>` }], rows, { empty: 'لا توجد أخطاء في هذه الفترة 👌', onRow: true })}
    <p class="muted small">${esc(tr('اضغط على خطأ لتشوف مكانه في الكود والمتصفح. أرسل الصورة للمطوّر.'))}</p>`;
  $('#edays', page).onchange = e => { LS.set('waad.errdays', +e.target.value); platformView(); };
  bindRows(page, rows, r => modal(tr('تفاصيل الخطأ'), `<div dir="ltr" class="small" style="white-space:pre-wrap;word-break:break-word" data-nt><b>${esc(r.message)}</b>
source: ${esc(r.source || '—')}
screen: ${esc(r.route || '—')}
browser: ${esc(uT(r.agent) || '—')}
times: ${r.times} · users: ${r.users} · companies: ${r.companies} · last: ${esc(String(r.last_at))}</div>`));
  srvErrBox(page, n).catch(() => {});
};
// 0343: errors on the server side (a failed call's code, the Edge Functions, the database's own timer) and when each job last ran
const SRV_JOB_N = { notify: 'الإشعارات والبريد (كل 10 دقائق)', backup: 'النسخ الاحتياطي (كل 6 ساعات)' }, SRV_SRC_N = { rpc: 'دالة', edge: 'دالة طرفية', cron: 'المؤقت', job: 'مهمة' };
async function srvErrBox(page, n) {
  const x = await db.rpc('platform_server_errors', { p_days: n }), el = document.createElement('div'), ago = t => t ? Math.round((Date.now() - new Date(t)) / 60000) : null;
  el.innerHTML = `<h2 style="margin-top:22px">${esc(tr('أخطاء الخادم'))}</h2><p class="muted small">${esc(tr('اسم الدالة ورمز الخطأ فقط، بلا بيانات المنشآت. التنبيه يصل للفريق عند ارتفاعها.'))}</p>
    ${tbl([{ t: 'المصدر', h: r => esc(tr(SRV_SRC_N[r.src] || r.src)) }, { t: 'الدالة', h: r => `<span dir="ltr" class="small">${esc(r.fn)}</span>` }, { t: 'الرمز', h: r => `<span dir="ltr" class="num">${esc(r.code)}</span>` },
      { t: 'عدد المرات', r: 1, h: r => r.times }, { t: 'مستخدمين', r: 1, h: r => r.users }, { t: 'منشآت', r: 1, h: r => r.companies },
      { t: 'آخر مرة', h: r => `<span class="num">${esc(saT(r.last_at))}</span>` }], x.errors || [], { empty: 'لا توجد أخطاء في هذه الفترة 👌' })}
    <h2 style="margin-top:22px">${esc(tr('آخر تشغيل للمهام'))}</h2>
    ${tbl([{ t: 'المهمة', h: b => esc(tr(SRV_JOB_N[b.job] || b.job)) }, { t: 'آخر تشغيل', h: b => { const m = ago(b.last_at); return `<span class="badge ${m > (b.job === 'backup' ? 420 : 30) ? 'bad' : 'ok'} num">${m}</span> ${esc(tr('دقيقة'))}`; } },
      { t: 'النتيجة', h: b => `<span class="badge ${b.status === 'success' ? 'ok' : 'bad'}">${esc(tr(b.status === 'success' ? 'نجح' : 'فشل'))}</span>` }, { t: 'مرات التشغيل', r: 1, h: b => b.runs }], x.beats || [], { empty: 'لم تُسجّل أي مهمة بعد' })}`;
  page.appendChild(el);
}

/* ---------- 0417: Waad's own papers ---------- */
async function invSettings() { const v = await db.rpc('platform_invoice_settings') || {};
    modal(tr('بيانات فواتير وعد'), `<div class="fg">${field('اسم البائع (كما في السجل التجاري)', inp('inv_name', v.inv_name, 'maxlength="120"'))}${field('اسم الشركة بالإنجليزية', inp('inv_name_en', v.inv_name_en, 'maxlength="120" dir="ltr"'))}${field('الرقم الضريبي (فارغ = غير مسجل في الضريبة)', inp('inv_vat', v.inv_vat, 'inputmode="numeric" maxlength="15"'))}
      ${field('السجل التجاري', inp('inv_cr', v.inv_cr, 'maxlength="30"'))}${field('نسبة الضريبة %', inp('inv_vat_rate', v.inv_vat_rate == null ? 15 : v.inv_vat_rate, 'type="number" min="0" max="100" step="0.01"'))}
      ${field('العنوان', inp('inv_address', v.inv_address, 'maxlength="200"'), 'wide')}</div>
      <p class="muted small">${esc(tr('مع الرقم الضريبي تصبح كل فاتورة فاتورة ضريبية: المبلغ المدفوع شامل الضريبة، وعليها رمز QR. بدونه تصدر فاتورة عادية بلا ضريبة. كل دفعة تُسجَّل تأخذ رقما متسلسلا W-السنة-الرقم، ويراها مالك المنشأة في إعداداته.'))}</p>`,
      { onOk: async f => { await db.rpc('platform_invoice_settings_set', { p: f }); toast(tr('تم الحفظ')); } });
}
const WD_K = { receipt: 'سند قبض', payment: 'سند صرف', thanks: 'شهادة شكر وتقدير', agreement: 'غلاف اتفاقية' };
const wdContact = async () => { const c = ((await db.rpc('site_content').catch(() => ({}))) || {}).contact || {}, p = String(c.phone || ''); return { phone: /^9665\d{8}$/.test(p) ? '+966 ' + p.slice(3, 5) + ' ' + p.slice(5, 8) + ' ' + p.slice(8) : '__WAAD_PHONE_INTL__', email: c.email || '__WAAD_EMAIL__', site: '__WAAD_SITE_HOSTPATH__' }; };
async function wdForm(kind, x = {}) {   // x: { party, amount, payment, data } from a recorded payment
  const [of, iv, ct] = await Promise.all([db.rpc('platform_offer_get'), db.rpc('platform_invoice_settings'), wdContact()]), sg = of.sign || {}, has = !!(sg.sign_img || sg.stamp_img), sup = !!(S.pme && S.pme.super), v0 = x.data || {}, money_ = kind === 'receipt' || kind === 'payment', i2 = iv || {};
  const T = (n, l, ex = '') => field(l, inp(n, v0[n] || '', 'maxlength="200" ' + ex)), lock = x.payment ? 'readonly' : '';
  const own = kind === 'agreement' ? T('start', 'بداية الاشتراك', 'type="date"') + T('term', 'المدة') + T('plan', 'الباقة') + T('employees', 'عدد الموظفين', 'inputmode="numeric"') + T('quote', 'رقم عرض السعر', 'dir="ltr"') + T('cr', 'السجل التجاري للعميل', 'dir="ltr"') + T('city', 'المدينة') + T('rep', 'اسم ممثل العميل') + T('rep_title', 'صفته') + T('phone', 'جوال العميل (واتساب)', 'type="tel" dir="ltr"')
    : kind === 'thanks' ? field('سبب الشكر', `<textarea name="being" rows="2" maxlength="160">${esc(v0.being || '')}</textarea>`, 'wide') + T('ar_for', 'عبارة التقدير') + T('en_for', 'عبارة التقدير بالإنجليزية', 'dir="ltr"')
    : field('المبلغ (ريال)', inp('amount', x.amount || '', `type="number" min="0.01" step="0.01" required ${lock}`)) + field('وذلك مقابل', inp('being', v0.being || '', 'maxlength="200"'), 'wide') + field('طريقة الدفع', `<select name="method">${[['transfer', 'تحويل بنكي'], ['cash', 'نقدا'], ['check', 'شيك'], ['card', 'بطاقة']].map(([k, t]) => opt(k, tr(t), v0.method || 'transfer')).join('')}</select>`) + T('ref', 'رقم الحوالة أو الشيك', 'dir="ltr"') + T('bank', 'البنك');
  const d = modal(tr(WD_K[kind]), `<div class="qed"><div><div class="fg">${field(kind === 'receipt' ? 'استلمنا من' : kind === 'payment' ? 'صُرف إلى' : kind === 'thanks' ? 'اسم المكرّم' : 'اسم العميل', inp('party', x.party || '', 'maxlength="200" required'), 'wide')}
      ${field('لغة المستند', `<select name="lang">${Object.entries(WD_LANG).map(([k, t]) => opt(k, tr(t), 'both')).join('')}</select>`)}${field('التاريخ', `<input type="date" name="doc_on" value="${esc(x.on || today())}"${money_ ? ` max="${today()}"` : ''}>`)}${own}</div>
      ${sup ? `<label class="row" style="margin-top:12px"><input type="checkbox" name="signed"${has ? ' checked' : ' disabled'}> <span>${esc(tr('ضع الختم والتوقيع على هذا المستند'))}</span></label>${has ? '' : `<p class="muted small">${esc(tr('ارفع الختم والتوقيع مرة واحدة من «عرض سعر جديد»، ثم يظهران هنا.'))}</p>`}` : ''}
      <p class="muted small">${esc(tr('اللغة تغير العناوين الثابتة. اكتب الأسماء والبيانات باللغة التي تريدها.'))}</p><p class="muted small">${esc(tr('يأخذ المستند رقما متسلسلا عند حفظه، ولا يتغير بعدها. إن أخطأت ألغه وأصدر غيره.'))}</p></div><div class="qpv"><div class="small muted">${esc(tr('هذا شكل المستند'))}</div><div id="qsh"></div></div></div>`, { wide: true, ok: 'حفظ وتجهيز الملف', onOk: async () => {
        const r = read(), no = await db.rpc('platform_doc_save', { p: Object.assign(r, { kind, payment: x.payment || null }) }); platformView(); setTimeout(() => wdOpen(no).catch(e => toast(e.message)), 0); } });
  const val = k => { const e = d.querySelector(`[name=${k}]`); return e ? (e.type === 'checkbox' ? e.checked : e.value.trim()) : ''; }, KEYS = ['lang', 'being', 'method', 'ref', 'bank', 'ar_for', 'en_for', 'start', 'term', 'plan', 'employees', 'quote', 'cr', 'city', 'rep', 'rep_title', 'phone'];
  const read = () => ({ party: val('party'), doc_on: val('doc_on'), amount: val('amount') || null, signed: !!val('signed'), data: Object.fromEntries(KEYS.filter(k => val(k)).map(k => [k, val(k)])) });
  const draw = () => { const r = read(); d.querySelector('#qsh').innerHTML = waadDoc({ kind, no: '', on: r.doc_on, party: r.party, amount: r.amount, data: r.data, seller: { name: i2.inv_name, name_en: i2.inv_name_en, cr: i2.inv_cr, address: i2.inv_address }, sign: r.signed ? sg : null }, LOGO_L, ct); wdFit(d); };
  d.querySelectorAll('.qed input,.qed select,.qed textarea').forEach(e => e.addEventListener('input', draw)); draw();
}
async function wdOpen(no) {
  const [v, ct] = await Promise.all([db.rpc('platform_doc_get', { p_no: no }), wdContact()]), t = WD_K[v.kind];
  const lang = (v.data || {}).lang || 'both', draw = l => waadDoc(Object.assign({}, v, { lang: l }), LOGO_L, ct);
  return paperShare({ title: tr(t) + ' ' + no, html: draw(lang), langs: ['ar', 'en', 'both'], lang, draw, land: v.kind === 'thanks', kind: v.kind, send: v.void ? null : ['doc', no], c: { who: v.party, no }, phone: (v.data || {}).phone || '' });
}
PV.docs = async page => {
  if (!pcan('billing')) { page.innerHTML = `<div class="card">${esc(tr('ليست لديك هذه الصلاحية في لوحة الإدارة — اطلبها من مالك المنصة'))}</div>`; return; }
  const rows = await db.rpc('platform_docs_list'), I = { receipt: 'إثبات استلام مبلغ من عميل', payment: 'إثبات مبلغ دفعته شركة وعد', thanks: 'لموظف أو شريك أو عميل', agreement: 'الصفحة الأولى من عقد العميل' };
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('مستندات وعد'))}</h1><div class="muted">${esc(tr('مستندات شركتك أنت. لا يراها المشتركون.'))}</div></div><div class="row"><button class="btn" id="wdco">${esc(tr('بيانات الشركة على المستندات'))}</button></div></div>
    <div class="grid" style="margin-bottom:14px;grid-template-columns:repeat(auto-fit,minmax(min(100%,290px),1fr))">${Object.entries(WD_K).map(([k, t]) => `<div class="card"><h2 style="margin-top:0">${esc(tr(t))}</h2><p class="muted small">${esc(tr(I[k]))}</p><button class="btn pri" data-wdn="${k}">${esc(tr('إنشاء'))}</button></div>`).join('')}
      <div class="card"><h2 style="margin-top:0">${esc(tr('فاتورة'))}</h2><p class="muted small">${esc(tr('تصدر وحدها مع كل دفعة تسجلها. هذا نموذج لشكلها.'))}</p><div class="row"><button class="btn" data-wdi="">${esc(tr('نموذج فاتورة عادية'))}</button><button class="btn" data-wdi="1">${esc(tr('نموذج فاتورة ضريبية'))}</button></div></div>
      <div class="card"><h2 style="margin-top:0">${esc(tr('عرض سعر'))}</h2><p class="muted small">${esc(tr('عرض مكتوب جاهز تعدل فيه المنشأة والسعر.'))}</p><button class="btn" id="wdq">${esc(tr('عرض سعر جديد'))}</button></div></div>
    <div class="card"><h2>${esc(tr('المستندات الصادرة'))}</h2>${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.no)}</span>` }, { t: 'النوع', h: r => esc(tr(WD_K[r.kind])) + (r.void ? ` <span class="badge bad">${esc(tr('ملغى'))}</span><div class="small muted" data-nt>${esc(r.void)}</div>` : '') }, { t: 'الاسم', h: r => `<span data-nt>${esc(r.party)}</span>` }, { t: 'المبلغ', r: 1, h: r => r.amount ? money0(r.amount) : '—' },
      { t: 'التاريخ', h: r => `<span class="num">${esc(r.on)}</span>` }, { t: 'الملف', h: r => `<button class="btn sm" data-wdo="${esc(r.no)}">${esc(tr('فتح'))}</button>${r.void ? '' : ` <button class="btn sm" data-wdv="${esc(r.no)}">${esc(tr('إلغاء المستند'))}</button>`}` }], rows, { empty: 'لم تصدر أي مستند بعد', cards: true })}</div>`;
  const on = (q, f) => page.querySelectorAll(q).forEach(b => b.onclick = () => busy(b, () => f(b).catch(e => toast(e.message))));
  on('[data-wdn]', b => wdForm(b.dataset.wdn)); on('#wdco', () => invSettings()); on('#wdq', () => quoteForm({})); on('[data-wdi]', b => wdSample(!!b.dataset.wdi));
  page.onclick = ev => { const o = ev.target.closest('[data-wdo]'), v = ev.target.closest('[data-wdv]'); if (o) busy(o, () => wdOpen(o.dataset.wdo).catch(e => toast(e.message)));
    if (v) modal(tr('إلغاء المستند') + ' ' + v.dataset.wdv, `${field('سبب الإلغاء', inp('reason', '', 'required maxlength="300"'))}<p class="muted small">${esc(tr('يبقى المستند في القائمة بعلامة «ملغى»، ولا يُعاد استخدام رقمه.'))}</p>`, { ok: 'إلغاء المستند', onOk: async f => { await db.rpc('platform_doc_void', { p_no: v.dataset.wdv, p_reason: f.reason }); platformView(); } }); };
};
// the invoice as it will look, with made-up figures and a mark that says so
async function wdSample(tax) {
  const [iv, ct] = await Promise.all([db.rpc('platform_invoice_settings'), wdContact()]), i2 = iv || {}, rate = +i2.inv_vat_rate || 15, total = 12990, net = tax ? Math.round(total / (1 + rate / 100) * 100) / 100 : total;
  const v = { tax, rate, no: 'W-0000-0000', date: today(), at: new Date().toISOString(), plan: 'نمو', days: 365, net, vat: total - net, total, method: 'transfer', sample: true, seller: { name: i2.inv_name, name_en: i2.inv_name_en, cr: i2.inv_cr, address: i2.inv_address, vat: tax ? i2.inv_vat || '300000000000003' : null }, buyer: { name: 'شركة نموذجية للتجارة', vat: tax ? '310000000000003' : null, city: 'الرياض' } };
  return invShare(v, ct, tr('نموذج فاتورة'));
}
// an invoice is in Arabic, or in Arabic with English beside it
const invShare = (v, ct, title, o = {}) => { const draw = l => waadInvoiceNode(v, ct, l).outerHTML; return paperShare(Object.assign({ title, html: draw('ar'), langs: ['ar', 'both'], lang: 'ar', draw }, o)); };
async function invOpen(id, credit) { const [v, ct] = await waadInvoiceGet(id, credit), kind = credit ? 'credit' : 'invoice'; return invShare(v, ct, tr(credit ? 'إشعار دائن' : 'فاتورة') + ' ' + v.no, { kind, send: [kind, id], c: { who: uN((v.buyer || {}).name || ''), no: v.no } }); }
