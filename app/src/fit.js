'use strict';
/* Fit of what exists (0293, renewal-and-fit review 2026-12-19):
   F3/F4 the focused menu follows the company's activity and size, the owner/admin pins or hides pages for everyone, each person's
         «show every page» choice is kept in the account; the home page shows the activity's shortcuts and «ابدأ هنا» its steps.
         Nothing is removed or locked: the plan (modOn / TIER_ROUTES), the departments and the permissions (navItems, navCan) decide
         first, these preferences only order and fold what is already allowed. «عرض كل الصفحات» is always one tap away.
   F12   a company run by its owner alone approves a payroll or a document in one step (payroll_solo_approve, appr_act_solo).
   Z3    a training copy of the company (sandbox_create): settings, chart, items, policies; never employees or personal data. */

// the pages an activity uses most (only those the plan and the person's permissions already open are ever shown)
const FIT_SECTOR = {
  food: ['#/pos', '#/tables', '#/kitchen', '#/restsetup', '#/items', '#/promos', '#/roster', '#/att', '#/payroll', '#/purchases'],
  hospitality: ['#/pos', '#/tables', '#/kitchen', '#/restsetup', '#/bookings', '#/rooms', '#/items', '#/roster', '#/att', '#/payroll'],
  trade: ['#/pos', '#/sales', '#/quotes', '#/items', '#/parties/customer', '#/parties/supplier', '#/purchases', '#/reorder', '#/warehouses', '#/payments'],
  contracting: ['#/projects', '#/porders', '#/purchases', '#/assets', '#/housing', '#/expats', '#/nitaqat', '#/att', '#/payroll', '#/safety'],
  services: ['#/quotes', '#/sales', '#/parties/customer', '#/projects', '#/tickets', '#/crm', '#/payments', '#/agreements'],
  industry: ['#/mfg', '#/workcenters', '#/items', '#/warehouses', '#/porders', '#/quality', '#/safety', '#/roster', '#/att', '#/payroll'],
  health: ['#/bookings', '#/roster', '#/att', '#/docs', '#/insurance', '#/items', '#/expiry', '#/sales', '#/tickets'],
  education: ['#/courses', '#/training', '#/bookings', '#/sales', '#/subscriptions', '#/att', '#/payroll'],
  tech: ['#/projects', '#/tickets', '#/subscriptions', '#/crm', '#/quotes', '#/sales', '#/recruit', '#/it'],
  realestate: ['#/rentals', '#/leases', '#/sales', '#/payments', '#/parties/customer', '#/maintenance', '#/agreements'],
  transport: ['#/trips', '#/deliveries', '#/fieldjobs', '#/companydocs', '#/maintenance', '#/assets', '#/expats', '#/roster', '#/att'],
  nonprofit: ['#/budgets', '#/payments', '#/reports', '#/projects', '#/policies', '#/announcements'],
  other: []
};
// a larger company sees its control screens in the focused menu too
const FIT_SIZE = {
  '51-200': ['#/hrdash', '#/workflows', '#/reviews', '#/hrreports', '#/docappr', '#/branches'],
  '200+': ['#/hrdash', '#/workflows', '#/reviews', '#/hrreports', '#/docappr', '#/branches', '#/gov', '#/doa', '#/grc', '#/sod', '#/report', '#/permissions']
};
const FIT = { cid: null, at: 0, co: { pins: [], hides: [] }, me: null, solo: null, loading: null };
const fitSector = () => FIT_SECTOR[(S.company || {}).industry] || [];
const fitSize = () => FIT_SIZE[(S.company || {}).size_band] || [];

// the menu preferences and the approval mode, read once per company (the menu redraws when they arrive)
function fitLoad(force) {
  if (!S.cid || ADMIN || DEMO) return Promise.resolve();
  if (!force && FIT.cid === S.cid) return FIT.loading || Promise.resolve();
  FIT.cid = S.cid; FIT.co = { pins: [], hides: [] }; FIT.me = null; FIT.solo = null;
  const cid = S.cid, pre = !force && S.fitPre && S.fitPre.cid === cid ? S.fitPre : null; S.fitPre = null;   // core.js loadContext read them in its round
  FIT.loading = (pre ? Promise.resolve([pre.rows, pre.solo]) : Promise.all([db.get('nav_prefs', { company_id: 'eq.' + cid }).catch(() => []), db.rpc('solo_info', { p_company: cid }).catch(() => null)])).then(([rows, solo]) => {
    if (S.cid !== cid) return;
    const me = S.session && S.session.user && S.session.user.id;
    (rows || []).forEach(r => { if (!r.user_id) FIT.co = { pins: r.pins || [], hides: r.hides || [] }; else if (r.user_id === me) FIT.me = r; });
    FIT.solo = solo; FIT.loading = null; FIT.at = Date.now();
    if ($('#nav')) drawNav();
  });
  return FIT.loading;
}
// «show every page»: the account's choice when saved, else the device's (the older setting)
function navFull() { fitLoad(); return FIT.me && FIT.me.full_menu != null ? FIT.me.full_menu : LS.get('waad.navfull') === true; }
function navFullSave(full) {
  LS.set('waad.navfull', full);
  FIT.me = Object.assign(FIT.me || { pins: [] }, { full_menu: full });
  db.rpc('nav_pref_set', { p_company: S.cid, p_full: full, p_pins: null }).catch(() => {});
}
const fitPins = () => [...(FIT.co.pins || []), ...((FIT.me && FIT.me.pins) || [])];
// a menu entry kept in the focused menu: the everyday screens, the activity's and size's, the pinned ones; never a page the owner hid
function navFocus(i) {
  const hs = [i.h, ...(i.cyc || [])], pins = fitPins(), want = new Set([...fitSector(), ...fitSize(), ...pins]);
  if (hs.some(h => pins.includes(h))) return true;
  if (hs.every(h => (FIT.co.hides || []).includes(h))) return false;
  return hs.some(h => NAV_SIMPLE.has(h) || want.has(h)) || i.h.startsWith('#/forms');
}
// the focused menu puts the activity's pages (and the pinned ones) in a first section «الأهم لنشاطك»
function fitOrder(items) {
  const top = new Set([...fitSector(), ...fitPins()]); if (!top.size) return items;
  const hit = i => !i.g && i.h !== '#/home' && [i.h, ...(i.cyc || [])].some(h => top.has(h));
  const picked = items.filter(hit); if (picked.length < 2) return items;
  const rest = items.filter(i => !hit(i)), k = rest.findIndex(i => i.g);
  const at = k < 0 ? rest.length : k;
  return [...rest.slice(0, at), { g: tr('الأهم لنشاطك') }, ...picked, ...rest.slice(at)];
}
// every page this person may open (the same filters as the menu), for the settings page and the tours
// a page the owner/admin set to «تظهر دائما» for the whole company (core.js navNiche: the activity screens show then)
function fitPinned(h) { try { return (FIT.co.pins || []).includes(h); } catch (e) { return false; } }
function fitAllowed() {
  NAV_ALL = true; let all; try { all = navItems(); } finally { NAV_ALL = false; }   // the activity screens too, so they can be pinned
  return all.filter(i => !i.g && modOn(routeModule(i.h)) && (S.premium || !PREMIUM_ROUTES.includes(i.h)) && !(S.lim && WHOLE_ROUTES.includes(i.h))
    && !(TIER_ROUTES[i.h] && !tierOn(TIER_ROUTES[i.h])));
}

/* ---------- F4: the home page shortcuts and the activity's setup steps ---------- */
async function fitHome(page) {
  if (!has('owner', 'admin', 'hr', 'finance', 'manager', 'accountant', 'storekeeper')) return;
  const ok = new Map(fitAllowed().map(i => [i.h, i.t])), list = fitSector().filter(h => ok.has(h)).slice(0, 6);
  if (!list.length || !page.isConnected || $('#fith', page)) return;
  const h = $('.head', page); if (!h) return;
  h.insertAdjacentHTML('afterend', `<div class="card" id="fith"><div class="row" style="justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap">
    <h2 style="margin:0">${esc(tr('الأهم لنشاطك'))}</h2><a class="small" href="#/fit">${esc(tr('تخصيص القائمة'))}</a></div>
    <div class="row" style="gap:8px;flex-wrap:wrap;margin-top:8px">${list.map(r => `<a class="btn sm" href="${esc(r)}">${navIcon(r)} ${esc(tr(ok.get(r)))}</a>`).join('')}</div></div>`);
}
async function fitSteps() {
  const ind = (S.company || {}).industry, cnt = async (t, q) => (await db.get(t, Object.assign({ company_id: 'eq.' + S.cid, select: 'id', limit: 3 }, q || {})).catch(() => [])).length;
  const out = [];
  if (['food', 'hospitality'].includes(ind) && modOn('sales') && can('sales')) out.push({ k: 'rest', t: 'جهّز المطعم بالطاولات والأصناف والمطبخ', d: 'نقطة البيع بنمط المطعم مفعّلة لنشاطك ويمكنك تغييرها من إعداد المطعم', ok: (await cnt('items')) >= 3, h: '#/restsetup' });
  if (ind === 'trade' && modOn('stock') && can('items')) out.push({ k: 'items', t: 'أضف أصنافك وأسعارها', d: 'أو استوردها من ملف إكسل ثم ابدأ البيع من نقطة البيع', ok: (await cnt('items')) >= 3, h: '#/items' });
  if (['contracting', 'services', 'tech', 'nonprofit'].includes(ind) && modOn('proj') && can('proj')) out.push({ k: 'proj', t: 'أضف أول مشروع', d: 'تتابع فيه التكاليف والساعات والمستخلصات', ok: (await cnt('projects')) > 0, h: '#/projects' });
  if (['services', 'tech', 'realestate', 'health', 'education'].includes(ind) && modOn('sales') && can('sales')) out.push({ k: 'cust', t: 'أضف عملاءك', d: 'لتصدر لهم عروض الأسعار والفواتير والعقود', ok: (await cnt('parties', { kind: 'eq.customer' })) > 0, h: '#/parties/customer' });
  if (ind === 'transport' && has('owner', 'admin', 'hr')) out.push({ k: 'cdocs', t: 'سجّل المركبات ووثائقها', d: 'لتصلك التنبيهات قبل انتهاء الاستمارات والتأمين', ok: (await cnt('vehicles')) > 0, h: '#/companydocs' });
  return out;
}

/* ---------- F12: one-step approval for the sole owner ---------- */
const soloOne = () => !!(FIT.solo && FIT.solo.solo && FIT.solo.mode === 'one' && has('owner'));
function soloPayBtn(page, run, em) {
  if (!run || run.status !== 'draft' || !soloOne()) return;
  const anchor = $('#ap', page) || $('#sg', page); if (!anchor || $('#solop', page)) return;
  anchor.insertAdjacentHTML('beforebegin', `<button type="button" class="btn pri" id="solop">${esc(tr('اعتماد المسير بخطوة واحدة'))}</button>`);
  $('#solop', page).onclick = async () => {
    if (!await s81Approve(run, em || {}, 'اعتماد المسير بخطوة واحدة', 'أنت المسؤول الوحيد في المنشأة فيُسجَّل اعتمادك عن الموارد البشرية والمالية والإدارة معا مع ملاحظة في السجل ثم يُرحّل قيد الاستحقاق')) return;
    busy($('#solop', page), async () => { try { await db.rpc('payroll_solo_approve', { p_run: run.id }); toast(tr('تم الاعتماد')); route(); } catch (e) { toast(e.message); } });
  };
}

/* ---------- the settings page: menu, approval mode, training copy ---------- */
async function fitCard(el) {
  el.innerHTML = `<div class="row" style="justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap"><h2 style="margin:0">${esc(tr('ملاءمة وعد لمنشأتك'))}</h2>
    <a class="btn sm pri" href="#/fit">${esc(tr('فتح'))}</a></div>
    <p class="muted small">${esc(tr('القائمة حسب نشاطك وحجمك والاعتماد بخطوة واحدة للمالك والنسخة التدريبية'))}</p>`;
}
VIEWS['#/fit'] = async page => {
  await fitLoad();
  const own = has('owner'), adm = has('owner', 'admin'), co = S.company || {};
  const niche = fitAllowed().filter(i => !i.g && NAV_NICHE[i.h]);   // «زائدة» 2026-12-22: the activity screens, switched on here
  const items = navMerge(fitAllowed()), sec = new Set(fitSector()), size = new Set(fitSize());
  const cpin = new Set(FIT.co.pins || []), chide = new Set(FIT.co.hides || []), mine = new Set((FIT.me && FIT.me.pins) || []);
  const cur = i => cpin.has(i.h) ? 'pin' : chide.has(i.h) ? 'hide' : '';
  const auto = i => [i.h, ...(i.cyc || [])].some(h => NAV_SIMPLE.has(h) || sec.has(h) || size.has(h));
  const [boxes, solo] = own ? await Promise.all([db.get('companies', { sandbox_of: 'eq.' + S.cid, select: 'id,name' }).catch(() => []), Promise.resolve(FIT.solo)]) : [[], FIT.solo];
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('ملاءمة وعد لمنشأتك'))}</h1>
      <div class="muted">${esc(tr('النشاط'))}: <b>${esc(tr(INDUSTRY[co.industry] || '—'))}</b> · ${esc(tr('عدد الموظفين'))}: <b>${esc(tr(SIZE_B[co.size_band] || '—'))}</b>${adm ? ` · <a href="#/settings">${esc(tr('تغيير'))}</a>` : ''}</div></div></div>
    <div class="card"><h2>${esc(tr('القائمة المختصرة'))}</h2>
      <p class="muted small">${esc(tr('القائمة المختصرة تعرض الصفحات اليومية وصفحات نشاطك وما تثبّته وزر عرض كل الصفحات يعرض الباقي دائما'))}</p>
      <p class="muted small">${esc(tr('صفحات تخص نشاطا معينا (سكن العمال، أجور عمال اليومية، رواتب خارج المملكة، الانتقال إلى وعد بعد الشهر الأول) لا تظهر في القائمة إلا لنشاطها أو إذا اخترت لها «تظهر دائما»، ورابطها يعمل دائما'))}</p>
      <label class="row small" style="gap:6px"><input type="checkbox" id="fitfull" style="width:auto" ${navFull() ? 'checked' : ''}> ${esc(tr('اعرض لي كل الصفحات دائما'))}</label>
      ${tbl([{ t: 'الصفحة', h: i => `${esc(tr(i.t))}${[i.h, ...(i.cyc || [])].some(h => sec.has(h)) ? ` <span class="badge info">${esc(tr('لنشاطك'))}</span>` : ''}` },
        { t: 'في قائمتي', h: i => `<input type="checkbox" data-mp="${esc(i.h)}" style="width:auto" aria-label="${esc(tr('تثبيت في قائمتي'))}" ${mine.has(i.h) ? 'checked' : ''}>` },
        ...(adm ? [{ t: 'للمنشأة كلها', h: i => `<select data-cp="${esc(i.h)}" style="max-width:190px" aria-label="${esc(tr('للمنشأة كلها'))}">${opt('', tr(auto(i) ? 'تظهر تلقائيا' : 'مطوية تلقائيا'), cur(i))}${opt('pin', tr('تظهر دائما'), cur(i))}${i.h === '#/home' ? '' : opt('hide', tr('مخفية من القائمة المختصرة'), cur(i))}</select>` }] : [])],
        items.filter(i => !i.g), { page: false, search: false })}
      ${adm && niche.length ? `<h3>${esc(tr('صفحات حسب النشاط'))}</h3>${niche.map(i => `<label class="row small" style="gap:6px"><input type="checkbox" data-nch="${esc(i.h)}" style="width:auto" ${cpin.has(i.h) ? 'checked' : ''}> ${esc(tr(i.t))}${(NAV_NICHE[i.h] || []).includes(co.industry) ? ` <span class="badge info">${esc(tr('لنشاطك'))}</span>` : ''}</label>`).join('')}` : ''}
      <p><button type="button" class="btn pri" id="fitsave">${esc(tr('حفظ القائمة'))}</button></p></div>
    ${own ? `<div class="card"><h2>${esc(tr('الاعتماد حين تكون المسؤول الوحيد'))}</h2>
      <p class="muted small">${esc(tr('إذا لم يكن في المنشأة مسؤول غيرك يعتمد المسير والمستندات بخطوة واحدة بدل المرور بمراحل الموارد البشرية والمالية والمدير العام ويُكتب في السجل أن الاعتماد بخطوة واحدة'))}</p>
      <p class="small">${esc(tr(solo && solo.solo ? 'أنت المسؤول الوحيد في المنشأة الآن' : 'في المنشأة مسؤولون آخرون فيعتمد كل منهم مرحلته'))}</p>
      <label class="row small" style="gap:6px"><input type="radio" name="solom" value="one" style="width:auto" ${!solo || solo.mode !== 'each' ? 'checked' : ''}> ${esc(tr('اعتماد بخطوة واحدة'))}</label>
      <label class="row small" style="gap:6px"><input type="radio" name="solom" value="each" style="width:auto" ${solo && solo.mode === 'each' ? 'checked' : ''}> ${esc(tr('أعتمد كل مرحلة بنفسي'))}</label></div>` : ''}
    ${own && !co.sandbox_of && !IN_APP ? `<div class="card"><h2>${esc(tr('النسخة التدريبية'))}</h2>
      <p class="muted small">${esc(tr('منشأة منفصلة لك وحدك تُنسخ فيها إعدادات منشأتك ودليل الحسابات والأصناف والسياسات دون الموظفين والرواتب والعملاء لتتدرب وتجرب الإعدادات بأمان'))}</p>
      <p class="muted small">${esc(tr('لا تُحتسب في الاشتراك وتتبع باقة منشأتك ومدتها وتُحسب من حد العشر منشآت لكل حساب'))}</p>
      ${boxes.length ? boxes.map(b => `<p><b data-nt>${esc(b.name)}</b> <button type="button" class="btn sm" data-sbo="${esc(b.id)}">${esc(tr('فتح'))}</button></p>`).join('')
        : `<button type="button" class="btn" id="sbnew">${esc(tr('إنشاء نسخة تدريبية'))}</button>`}</div>` : ''}
    <div class="card"><h2>${esc(tr('الجولات التعريفية'))}</h2>${typeof toursList === 'function' ? toursList() : ''}</div>`;
  $('#fitsave', page).onclick = () => busy($('#fitsave', page), async () => {
    try {
      const mp = $$('[data-mp]', page).filter(x => x.checked).map(x => x.dataset.mp);
      await db.rpc('nav_pref_set', { p_company: S.cid, p_full: $('#fitfull', page).checked, p_pins: mp });
      LS.set('waad.navfull', $('#fitfull', page).checked);
      if (adm) await db.rpc('nav_company_set', { p_company: S.cid, p_pins: [...new Set([...$$('[data-cp]', page).filter(x => x.value === 'pin').map(x => x.dataset.cp), ...$$('[data-nch]', page).filter(x => x.checked).map(x => x.dataset.nch)])],
        p_hides: $$('[data-cp]', page).filter(x => x.value === 'hide').map(x => x.dataset.cp) });
      await fitLoad(true); toast(tr('تم الحفظ'));
    } catch (e) { toast(e.message); }
  });
  $$('[name=solom]', page).forEach(r => r.onchange = async () => { try { await db.rpc('solo_mode_set', { p_company: S.cid, p_mode: r.value }); await fitLoad(true); toast(tr('تم الحفظ')); } catch (e) { toast(e.message); } });
  $$('[data-sbo]', page).forEach(b => b.onclick = () => switchCompany(b.dataset.sbo, '#/home'));
  if ($('#sbnew', page)) $('#sbnew', page).onclick = async () => {
    if (!await confirmBox('إنشاء نسخة تدريبية', 'تُنشأ منشأة منفصلة لك وحدك بإعدادات منشأتك دون أي بيانات شخصية وتنتقل إليها من قائمة المنشآت أعلى الشاشة', 'إنشاء')) return;
    busy($('#sbnew', page), async () => { try { const r = await db.rpc('sandbox_create', { p_src: S.cid }); toast(tr('أُنشئت النسخة التدريبية')); route(); return r; } catch (e) { toast(e.message); } });
  };
  bindTours(page);
};
// shown above every screen of a training copy (drawSubBar in core.js)
function sandboxBar(box) {
  box.innerHTML = `<div class="subbar warn" role="status"><span><b>${esc(tr('نسخة تدريبية'))}</b> · ${esc(tr('للتدريب وتجربة الإعدادات فقط ولا تُحتسب في الاشتراك'))}</span>
    <button type="button" class="btn sm" id="sbback">${esc(tr('العودة إلى المنشأة الأصلية'))}</button></div>`;
  $('#sbback', box).onclick = () => switchCompany(S.company.sandbox_of, '#/home');
}
