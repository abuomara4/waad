'use strict';
/* The home page and what it needs, in the first part of the page (build.py, speed review 2026-12-19): after sign-in the dashboard's
   figures show while the rest of the system (every other screen, ~1 MB) is still arriving; its widgets that live in the rest
   (announcements, kudos, the section dashboards, the activity's shortcuts, the setup steps, the policies) join when it lands.
   Everything named here is used by other files too (attendance, documents, requests). */
const AT_ST = { present: ['حاضر', 'ok'], late: ['متأخر', 'wait'], open: ['داخل الدوام', 'info'], nocheckout: ['بدون انصراف', 'bad'], absent: ['غائب', 'bad'],
  leave: ['إجازة', 'info'], trip: ['رحلة عمل', 'info'], holiday: ['عطلة رسمية', ''], off: ['راحة', ''], pending: ['لم يسجّل بعد', 'wait'], na: ['—', ''] };
const atBadge = s => `<span class="badge ${(AT_ST[s] || ['', ''])[1]}">${esc((AT_ST[s] || [s])[0])}</span>`;
const rToday = () => new Date(Date.now() + 3 * 3600e3).toISOString().slice(0, 10);          // Riyadh (UTC+3, no DST)
const hm = ts => ts ? new Date(ts).toLocaleTimeString('en-GB', { timeZone: 'Asia/Riyadh', hour: '2-digit', minute: '2-digit' }) : '—';
// expired documents and those ending within 30 days; one question shared by the home page and the menu counts when both ask together
let docAlertP = null;
async function docAlertCount() { if (docAlertP) return docAlertP; docAlertP = docAlertCount0(); docAlertP.finally(() => { docAlertP = null; }).catch(() => {}); return docAlertP; }
async function docAlertCount0() { try { return (await db.rpc('doc_alerts', { p_company: S.cid, p_within: 30 })).filter(paperDue).length; } catch (e) { return 0; } }
/* ===== home ===== */
// the public demo answers from recorded reads (demo.js), which hold the rows, not this function: it adds them up itself
// 0304: sales and purchases of this month so far before VAT, against last month up to the same day (home_month); it showed every
// posted invoice since the company started, VAT included
const homeMonthDemo = () => { const addDays = (d, n) => new Date(Date.parse(d + 'T12:00:00Z') + n * 864e5).toISOString().slice(0, 10), t = today(), a = t.slice(0, 8) + '01', pa0 = new Date(Date.UTC(+t.slice(0, 4), +t.slice(5, 7) - 2, 1)).toISOString().slice(0, 10), pb = addDays(pa0, Math.round((Date.parse(t) - Date.parse(a)) / 864e5));
  const sum = (rows, f, g) => rows.filter(x => x.date >= f && x.date <= g).reduce((s_, x) => s_ + n0(x.subtotal) + n0(x.adv_net), 0);
  return Promise.all([can('sales') ? db.get('sales_invoices', { company_id: 'eq.' + S.cid, status: 'eq.posted', is_opening: 'is.false', no_rev: 'is.false', select: 'subtotal,adv_net,date' }) : [], can('purch') ? db.get('purchase_bills', { company_id: 'eq.' + S.cid, status: 'eq.posted', is_opening: 'is.false', select: 'subtotal,date' }) : []])
    .then(([i, b]) => ({ sales: sum(i, a, t), sales_prev: sum(i, pa0, pb < a ? pb : addDays(a, -1)), purch: sum(b, a, t), purch_prev: sum(b, pa0, pb < a ? pb : addDays(a, -1)) })); };
const homeFigures = hr => DEMO ? Promise.all([hr ? db.get('employees', { company_id: 'eq.' + S.cid, end_date: 'is.null', select: 'id' }) : [], can('sales') || can('purch') ? homeMonthDemo() : {}])
    .then(([e, mth]) => Object.assign({ emps: e.length }, mth))
  : Promise.all([db.rpc('home_figures', { p_company: S.cid }).then(r => (Array.isArray(r) ? r[0] : r) || {}),
      can('sales') || can('purch') ? db.rpc('home_month', { p_company: S.cid }).then(r => (Array.isArray(r) ? r[0] : r) || {}).catch(() => ({})) : {}])
    .then(([f, mth]) => Object.assign({}, f, mth));
// the home page's suggestions (setup, two-step verification, link to an employee record, install the app): one notice shows
// as it is; two or more become one «مهام مقترحة» card so the figures below are not pushed off a phone screen
const homeTasks = list => { const t = S.view ? [] : list.filter(Boolean); if (t.length < 2) return t.join('');
  // the most important task shows; the others wait behind «مهام أخرى» so the page's numbers stay near the top (review 2026-12-09)
  const rows = t.map(x => x.replace(/^<div class="note"/, '<div class="trow"'));
  return `<div class="card tasks"><h2 style="font-size:1rem;margin:0 0 4px">${esc(tr('مهام مقترحة'))}</h2>${rows[0]}<details class="tmore"><summary>${esc(tr('مهام أخرى'))} <span class="num">(${rows.length - 1})</span></summary>${rows.slice(1).join('')}</details></div>`; };
VIEWS['#/home'] = async page => {
  const cards = [];
  const hr = isHR(), attOn = S.emp && S.company.att_enabled && !(S.myEmp && S.myEmp.att_exempt);
  // the deemed resignations (Article 79 bis) run alongside, and say so when one applies
  if (hr) db.rpc('apply_deemed_resignations', { p_company: S.cid }).then(n => { if (n) toast(n + ' استقالة اعتُبرت مقبولة لمضي 30 يوما دون رد (م79 مكرر)'); }).catch(() => {});
  // every card's figure is asked for at once (each wait to the server is ~0.6 s; one after the other they took ~10 s)
  // the setup steps and the policies to acknowledge come from the rest of the page (help.js, hrplus.js): asked for at the same time
  // when it is here; on the first start (before it has arrived) the figures show first and these join them when it lands
  const ready = waadReadyOk, late = waadReady().then(() => Promise.all([has('owner', 'admin') && !LS.get('waad.setupdone') ? setupSteps().catch(() => []) : [], pendingPolicies().catch(() => [])]));
  const [pend, mine, attRows, bal, fig, docN, lt0] = await Promise.all([
    pendingForMe().catch(() => []),
    S.emp ? db.get('requests', { employee_id: 'eq.' + S.emp, status: 'eq.pending', select: 'id' }) : null,
    attOn ? db.rpc('att_sheet', { p_company: S.cid, p_from: rToday(), p_to: rToday(), p_emp: S.emp }).catch(() => []) : null,
    S.emp ? leaveBalance() : null,
    // staff at work, posted sales and purchases: counted and summed in the database through the reader's own row rules (0295),
    // not every row downloaded (a shop with 50,000 invoices sent each one's total on every start)
    hr || can('sales') || can('purch') ? homeFigures(hr) : {},
    hr ? docAlertCount() : null,
    ready ? late : null]);
  NAVC.approvals = pend.length; if (!waadReadyOk) NAVC.fresh = Date.now(); drawNav();   // the menu's first count (core.js refreshCounts) takes these
  if (!S.view && (!['accountant', 'storekeeper'].includes(S.role) || S.emp) && (!plainEmp() || S.hasTeam || pend.length)) cards.push(`<a class="card kpi" href="#/approvals"><div class="muted small">بانتظار اعتمادك</div><div class="v num">${pend.length}</div></a>`);
  if (S.emp) {
    cards.push(`<a class="card kpi" href="#/requests"><div class="muted small">طلباتي قيد المعالجة</div><div class="v num">${mine.length}</div></a>`);
    if (attOn) { const [t] = attRows || [];
      cards.push(`<a class="card kpi" href="#/attendance"><div class="muted small">حضور اليوم</div><div class="v">${t ? atBadge(t.status) : '—'} ${t && t.check_in ? '<span class="small">حضور <b class="num">' + hm(t.check_in) + '</b>' + (t.check_out ? ' · انصراف <b class="num">' + hm(t.check_out) + '</b>' : '') + '</span>' : ''}</div></a>`); }
    cards.push(`<a class="card kpi" href="#/requests"><div class="muted small">رصيد الإجازة السنوية</div><div class="v numt">${bal.left} <span class="small muted">يوما متراكما (${bal.ent} يوما/سنة)</span></div></a>`);
  }
  if (hr) { cards.push(`<a class="card kpi" href="#/employees"><div class="muted small">الموظفون على رأس العمل</div><div class="v num">${n0(fig.emps)}</div></a>`);
    NAVC.docs = docN; drawNav(); cards.push(`<a class="card kpi" href="#/docs"><div class="muted small">مستندات وعقود منتهية أو تنتهي خلال 30 يوما</div><div class="v num ${NAVC.docs ? 'bad' : ''}">${NAVC.docs}</div></a>`); }
  const vsLast = (c, p) => { const ch = p == null || n0(p) === 0 ? null : Math.round((n0(c) - n0(p)) / Math.abs(n0(p)) * 100); return ch == null ? '' : `<div class="small ${ch >= 0 ? 'ok' : 'bad'}">${ch >= 0 ? '▲' : '▼'} <span class="num">${Math.abs(ch)}%</span> <span class="muted">${esc(tr('عن نفس الفترة من الشهر الماضي'))}</span></div>`; };
  const mq = '?from=' + today().slice(0, 8) + '01&to=' + today();
  if (can('sales') && modOn('sales')) { cards.push(`<a class="card kpi" href="#/sales${mq}"><div class="muted small">${esc(tr('مبيعات هذا الشهر قبل الضريبة'))}</div><div class="v num">${money(n0(fig.sales))}</div>${vsLast(fig.sales, fig.sales_prev)}</a>`); }
  if (can('purch') && modOn('purch')) { cards.push(`<a class="card kpi" href="#/purchases${mq}"><div class="muted small">${esc(tr('مشتريات هذا الشهر قبل الضريبة'))}</div><div class="v num">${money(n0(fig.purch))}</div>${vsLast(fig.purch, fig.purch_prev)}</a>`); }
  // first-use guide: a dismissible banner that walks a new owner back to the setup steps
  // on a phone, suggest installing the app once (until installed or dismissed)
  const inst = !IN_APP && !isStandalone() && innerWidth < 760 && !LS.get('waad.instx') ? `<div class="note" id="instg" style="display:flex;justify-content:space-between;align-items:center;gap:10px"><span>${esc(tr('ثبّت وعد على جوالك ليفتح مثل التطبيق، مجانا وبدون متجر.'))}</span><span style="white-space:nowrap"><button class="btn sm pri" id="instb">${esc(tr('ثبّت'))}</button> <button class="btn sm" id="instx" aria-label="${esc(tr('إخفاء'))}">×</button></span></div>` : '';
  const tasks = ([ss, pp]) => {
  const sd = ss.filter(x => x.ok).length;
  const setup = ss.length && sd < ss.length
    ? `<div class="note" id="setupg" style="display:flex;justify-content:space-between;align-items:center;gap:10px"><span>${esc(tr('ابدأ هنا: جهّز منشأتك'))} · ${esc(tr('تم'))} <b class="num">${sd}</b> ${esc(tr('من'))} <b class="num">${ss.length}</b></span><span style="white-space:nowrap"><a class="btn sm pri" href="#/welcome">${esc(tr('أكمل'))}</a> <button class="btn sm" id="setupx" aria-label="${esc(tr('إخفاء'))}">×</button></span></div>` : '';
  const nudge = !S.emp && S.boardMember && plainEmp() ? `<div class="note" id="bmhome">${esc(tr('أهلا بك عضوا في المجلس: الاجتماعات ومستنداتها والتصويت والإفصاح والتقييم في مكان واحد.'))} <a class="btn sm pri" href="#/board">${esc(tr('بوابة المجلس'))}</a></div>` : !S.emp && !['accountant', 'storekeeper'].includes(S.role) ? `<div class="note">حسابك غير مربوط بسجل موظف، لذلك لا تظهر لك خدمات الإجازات والطلبات. ${isHR() ? '<a href="#/welcome">اربطه الآن</a>' : 'اطلب من الموارد البشرية ربطه.'}</div>` : '';

  // owners and finance hold the keys to payroll and money: nudge them to turn on two-step verification
  const mfaNote = has('owner', 'admin', 'finance') && S.mfa && !S.mfa.enrolled ? `<div class="note">${esc(tr('احمِ حسابك: فعّل التحقق بخطوتين حتى لا تكفي كلمة المرور وحدها للدخول.'))} <button class="btn sm" id="mfan">${esc(tr('تفعيل الآن'))}</button></div>` : '';
  const polNote = pp.length ? `<a class="note" href="#/policies" style="display:block">${esc(tr('سياسات بانتظار إقرارك'))}: <b class="num">${pp.length}</b> · ${pp.map(p => esc((LANG === 'en' && p.title_en) || uT(p.title))).join('، ')}</a>` : '';
  return homeTasks([setup, mfaNote, nudge, inst]) + polNote; };
  page.innerHTML = `<div class="head"><div><h1>أهلا${S.myEmp ? '، ' + esc(((LANG === 'en' && S.myEmp.full_name_en) || uT(S.myEmp.full_name)).split(' ')[0]) : ''}</h1><div class="muted">${esc(uN(S.company.name))}</div></div>${isHR() || has('finance') ? `<a class="btn" href="#/hrdash">${esc(tr('لوحة الموارد البشرية'))}</a>` : ''}</div><div id="htasks">${tasks(lt0 || [[], []])}</div><div class="grid">${cards.join('')}</div>`;
  const bind = () => {
    if ($('#instb', page)) $('#instb', page).onclick = installApp;
    if ($('#instx', page)) $('#instx', page).onclick = () => { LS.set('waad.instx', 1); $('#instg', page).remove(); };
    if ($('#setupx', page)) $('#setupx', page).onclick = () => { LS.set('waad.setupdone', 1); const g = $('#setupg', page); if (g) g.remove(); };
    if ($('#mfan', page)) $('#mfan', page).onclick = mfaSetup;
  };
  bind();
  if (!ready) late.then(lt => { const t = $('#htasks', page); if (!page.isConnected || !t) return; t.innerHTML = tasks(lt); msgTr(t); bind(); });
  afterRest(() => { if (!page.isConnected) return;
    if (typeof annHome === 'function') annHome(page).catch(() => {});
    if (typeof kudosHome === 'function') kudosHome(page).catch(() => {});
    if (typeof workHome === 'function') workHome(page).catch(() => {});   // 0385: my work; what waits for the manager
    if (typeof hrncHome === 'function') hrncHome(page).catch(() => {});   // 0328: my payslip, requests, papers and messages in one card
    if (S.myEmp && S.myEmp.end_date) db.rpc('exit_interview_me', { p_company: S.cid }).then(x => { if (x && x.due && page.isConnected) { const h = $('.head', page); if (h) h.insertAdjacentHTML('afterend', `<a class="note" href="#/exit" style="display:block">${esc(tr('شاركنا رأيك قبل مغادرتك: مقابلة نهاية الخدمة (دقيقتان)'))}</a>`); } }).catch(() => {});
    if (typeof branchesList === 'function') branchesList().catch(() => {});   // shows «الفروع» under the dashboard once branches exist
    if (typeof ownerDash === 'function') ownerDash(page).catch(() => {});   // each manager's own section dashboard
    if (typeof fitHome === 'function') fitHome(page).catch(() => {});   // 0293: the shortcuts of the company's activity
    if (has('admin', 'hr', 'finance') && !has('owner')) ownerPwBanner(page).catch(() => {});
  });
};
// 0217: the owner (with two-step verification) asked for a new password; HR / finance / admin issue a temporary one, useless without his phone
async function ownerPwBanner(page) {
  const rows = await db.get('owner_password_requests', { company_id: 'eq.' + S.cid, status: 'eq.open', order: 'created_at.desc', limit: 1 }); if (!rows.length || !page.isConnected || $('#opwreq', page)) return;
  const h = $('.head', page); if (!h) return;
  h.insertAdjacentHTML('afterend', `<div class="note warn" id="opwreq"><b>${esc(tr('المالك يطلب إعادة كلمة المرور'))}</b><p class="small" style="margin:4px 0">${esc(tr('أصدر له كلمة مرور مؤقتة وأرسلها له. لا تفتح حسابه إلا مع التحقق بخطوتين من جواله، ويصله بريد بأنك أصدرتها.'))}</p>
    <div class="row" style="gap:6px"><button class="btn sm pri" id="opwr">${esc(tr('إصدار كلمة مؤقتة للمالك'))}</button><button class="btn sm" id="opwd">${esc(tr('تجاهل'))}</button></div><p class="small muted" style="margin:8px 0 0">${esc(tr('تأكد أن الطلب من المالك نفسه قبل تسليمه كلمة المرور.'))}</p></div>`);
  $('#opwd', page).onclick = async () => { try { await db.rpc('owner_password_dismiss', { p_id: rows[0].id }); route(); } catch (e) { toast(e.message); } };
  $('#opwr', page).onclick = () => modal(tr('إصدار كلمة مؤقتة للمالك'), `<p>${esc(tr('تتوقف كلمة مرور المالك الحالية وتظهر لك كلمة مؤقتة يغيّرها عند الدخول.'))}</p>`, {
    ok: 'إصدار', onOk: async () => { const pw = tempPassword(); const mail = await db.rpc('owner_password_reset', { p_company: S.cid, p_password: pw }); route();
      setTimeout(() => credentialsBox({ full_name: tr('المالك'), phone: S.company.owner_phone || '', emp_no: '' }, pw, false, mail), 60); } });
}
// Art. 109: annual leave accrues daily — 21 days a year, 30 after five continuous years
async function leaveBalance() {
  if (!S.myEmp) return { ent: 0, used: 0, left: 0 };
  const [[b], ent] = await Promise.all([db.rpc('annual_leave_balance', { p_emp: S.emp }), db.rpc('my_leave_days', { p_company: S.cid }).catch(() => 21)]);   // 0352: the company's policy, else Art. 109
  return { ent: n0(ent) || 21, used: n0(b && b.taken), left: Math.floor(n0(b && b.balance)) };
}

