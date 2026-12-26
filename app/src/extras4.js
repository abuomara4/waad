/* ===== free gaps against Odoo / Zoho / SAP, batch 1 (0187) =====
   #/kiosks          — HR: attendance kiosks (a tablet at the entrance) and the employees' PINs
   #/kiosk/<64-hex>  — the tablet itself, no sign-in: number → PIN → (selfie when HR asked) → in / out
   #/pagreements     — purchase framework agreements: agreed price and quantity per supplier, and what was ordered against them
   #/pp/<64-hex>     — the customer's project page: progress, milestones, claims, change orders (no costs)
   projectPortalBtn  — «رابط للعميل» on the project's overview */

/* ---------- kiosks (HR) ---------- */
VIEWS['#/kiosks'] = async page => {
  if (!(has('owner', 'admin', 'hr') || (typeof hrCan === 'function' && hrCan('hr_att')))) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const [ks, sites, em, pins] = await Promise.all([db.get('att_kiosks', { company_id: 'eq.' + S.cid, order: 'created_at', select: 'id,company_id,name,site_id,active,created_at' }), db.get('work_sites', { company_id: 'eq.' + S.cid, order: 'name' }).catch(() => []),
    employeesMap(), db.rpc('kiosk_pins_set', { p_company: S.cid }).catch(() => [])]);
  const has_pin = new Set(pins), live = Object.values(em).filter(e => !e.end_date || e.end_date >= today()).sort((a, b) => String(a.emp_no).localeCompare(String(b.emp_no)));
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('كشك الحضور'))}</h1><div class="muted">${esc(tr('جهاز لوحي عند المدخل: يكتب الموظف رقمه ورمزه السري (ويلتقط صورة إن طلبتها له) فيُسجَّل حضوره أو انصرافه. مفيد لمن لا يحمل جوالا أو لا يملك حساب دخول.'))}</div></div>
      <button class="btn pri" id="kn">${esc(tr('+ كشك'))}</button></div>
    ${(S.company || {}).att_enabled ? '' : `<div class="note">${esc(tr('فعّل تسجيل الحضور من إعدادات الحضور أولا.'))}</div>`}
    <div class="card">${tbl([{ t: 'الكشك', k: 'name' }, { t: 'موقع العمل', h: k => esc(uN((sites.find(s => s.id === k.site_id) || {}).name) || '—') }, { t: 'الحالة', h: k => k.active ? `<span class="badge ok">${esc(tr('يعمل'))}</span>` : `<span class="badge">${esc(tr('موقوف'))}</span>` },
      { t: '', h: k => `<button type="button" class="btn sm" data-kl="${k.id}">${esc(tr('الرابط'))}</button>` }], ks, { onRow: true, empty: 'لا توجد أكشاك' })}</div>
    <div class="card"><h2>${esc(tr('الرموز السرية للموظفين'))}</h2><p class="muted small">${esc(tr('من 4 إلى 6 أرقام. لا يرى الرمز أحد بعد حفظه، ويستطيع الموظف تغييره من «حضوري».'))}</p>
      ${tbl([{ t: 'الرقم', h: e => `<span class="num">${esc(e.emp_no)}</span>` }, { t: 'الموظف', k: 'full_name' }, { t: 'الرمز', h: e => has_pin.has(e.id) ? `<span class="badge ok">${esc(tr('محدد'))}</span>` : `<span class="badge wait">${esc(tr('غير محدد'))}</span>` },
        { t: '', h: e => `<button type="button" class="btn sm" data-kp="${e.id}">${esc(tr('تعيين الرمز'))}</button>` }], live, { empty: 'لا يوجد موظفون' })}</div>`;
  const form = k => modal(k ? uN(k.name) : tr('كشك'), `<div class="fg">${field('اسم الكشك (مثل البوابة الرئيسية)', inp('name', k ? k.name : '', 'required maxlength="60"'))}
      ${field('موقع العمل', `<select name="site"><option value="">—</option>${sites.map(s => opt(s.id, uN(s.name), k && k.site_id)).join('')}</select>`)}
      ${k ? field('الحالة', `<select name="active">${opt('true', tr('يعمل'), String(k.active))}${opt('false', tr('موقوف'), String(k.active))}</select>`) : ''}</div>`,
    { onOk: async f => { const id = await db.rpc('kiosk_save', { p_company: S.cid, p_name: f.name, p_site: f.site || null, p_id: k ? k.id : null, p_active: k ? f.active === 'true' : true }); route(); if (!k) setTimeout(() => kioskLinkDialog(id), 80); } });
  $('#kn', page).onclick = () => form(null);
  bindRows($$('.card', page)[0], ks, k => form(k));
  $$('[data-kl]', page).forEach(b => b.onclick = ev => { ev.stopPropagation(); kioskLinkDialog(b.dataset.kl); });
  $$('[data-kp]', page).forEach(b => b.onclick = () => { const e = em[b.dataset.kp];
    modal(tr('تعيين الرمز') + ': ' + uT(e.full_name), field('الرمز السري (4 إلى 6 أرقام)', inp('pin', '', 'required inputmode="numeric" pattern="[0-9]{4,6}" maxlength="6" autocomplete="off"')),
      { onOk: async f => { await db.rpc('kiosk_pin_set', { p_emp: e.id, p_pin: f.pin }); toast(tr('حُفظ الرمز')); route(); } }); });
};
async function kioskLinkDialog(id, fresh) {
  const t = await db.rpc('kiosk_link', { p_kiosk: id, p_new: !!fresh }), url = location.origin + location.pathname + '#/kiosk/' + t;
  const d = modal(tr('رابط الكشك'), `<p class="small">${esc(tr('افتح هذا الرابط على الجهاز اللوحي عند المدخل واتركه مفتوحا. من يملك الرابط يستطيع فتح الكشك، فلا تنشره.'))}</p>
    <input id="kurl" readonly dir="ltr" value="${esc(url)}" style="width:100%" aria-label="${esc(tr('الرابط'))}">
    <div class="row" style="gap:8px;margin-top:8px;flex-wrap:wrap"><button type="button" class="btn" id="kcp">${esc(tr('نسخ الرابط'))}</button><a class="btn" href="${esc(url)}" target="_blank" rel="noopener">${esc(tr('فتح'))}</a><button type="button" class="btn danger" id="krn">${esc(tr('رابط جديد (يُلغي القديم)'))}</button></div>`);
  $('#kcp', d).onclick = () => navigator.clipboard && navigator.clipboard.writeText(url).then(() => toast(tr('نُسخ الرابط'))).catch(() => $('#kurl', d).select());
  $('#krn', d).onclick = () => { d.close(); kioskLinkDialog(id, true); };
}

/* ---------- the kiosk on the tablet (no sign-in) ---------- */
const kioskToken = () => (location.hash.match(/^#\/kiosk\/([0-9a-f]{64})/) || [])[1] || null;
// no connection at the entrance: the punch is kept on the tablet with its time and sent when the network is back (0194, kiosk_punch_at)
const kNet = e => netErr(e) || !navigator.onLine || e instanceof TypeError || /Failed to fetch|NetworkError|Load failed|network/i.test(String(e && e.message));
const kqKey = t => 'waad.kq.' + t.slice(0, 16), kqGet = t => { try { return JSON.parse(localStorage.getItem(kqKey(t)) || '[]'); } catch (e) { return []; } },
  kqSet = (t, q) => { try { q.length ? localStorage.setItem(kqKey(t), JSON.stringify(q)) : localStorage.removeItem(kqKey(t)); } catch (e) {} };
async function kqFlush(t) { let q = kqGet(t); if (!q.length || !navigator.onLine) return; const left = [];
  for (const x of q) { try { await db.rpc('kiosk_punch_k', { p_token: t, p_emp_no: x.no, p_pin: x.pin, p_photo: x.photo || null, p_at: x.at, p_key: x.key || null }); } catch (e) { if (kNet(e)) left.push(x); } }   // 0343: the punch's key, so a resend after a lost answer is recorded once
  kqSet(t, left); const n = $('#kqn'); if (n) n.textContent = left.length ? tr('بانتظار الإرسال') + ': ' + left.length : ''; }
async function kioskView(token) {
  document.title = tr('كشك الحضور') + ' · ' + tr('وعد');
  let k = null; try { k = await db.rpc('kiosk_view', { p_token: token }); } catch (e) { k = null; }
  const app = $('#app');
  if (!k) { app.innerHTML = `<div class="portal"><div class="card"><h2>${esc(tr('الكشك غير متاح'))}</h2></div></div>`; return; }
  let no = '', pin = '', step = 'no', msg = '', timer = null;
  // 0370: whoever walked away leaves the next person the first page, not his own (twenty seconds to type a PIN, ten after a wrong one)
  const idle = ms => { clearTimeout(timer); timer = setTimeout(() => { no = ''; pin = ''; msg = ''; step = 'no'; draw(); }, ms); };
  const draw = () => {
    const val = step === 'no' ? no : '•'.repeat(pin.length);
    app.innerHTML = `<div class="kiosk"><div class="khead">${k.logo ? `<img src="${esc(k.logo)}" alt="">` : ''}<div><b>${esc((LANG === 'en' && k.company_en) || k.company)}</b><div class="small muted">${esc(k.kiosk)}</div></div>
        <div class="small" id="kqn" role="status">${kqGet(token).length ? esc(tr('بانتظار الإرسال')) + ': ' + kqGet(token).length : ''}</div><div class="kclock num" id="kclk"></div><button type="button" class="btn sm" id="klg">${LANG === 'en' ? 'عربي' : 'English'}</button></div>
      ${k.att ? `<div class="kbody"><h1>${esc(tr(step === 'no' ? 'اكتب رقمك الوظيفي' : 'اكتب رمزك السري'))}</h1><div class="kval num" aria-live="polite">${esc(val) || '&nbsp;'}</div>
        <div class="kmsg" role="status">${msg}</div>
        <div class="kpad" dir="ltr">${['1', '2', '3', '4', '5', '6', '7', '8', '9', 'C', '0', '⌫'].map(x => `<button type="button" data-kk="${x}" aria-label="${x === 'C' ? esc(tr('مسح')) : x === '⌫' ? esc(tr('حذف')) : x}">${x}</button>`).join('')}</div>
        <button type="button" class="btn pri kgo" id="kgo">${esc(tr(step === 'no' ? 'التالي' : 'تسجيل'))}</button></div>` : `<div class="note">${esc(tr('تسجيل الحضور غير مفعّل في المنشأة'))}</div>`}</div>`;
    const clk = () => { const c = $('#kclk'); if (c) c.textContent = new Date().toLocaleTimeString(dLoc('ar-SA-u-nu-latn'), { hour: '2-digit', minute: '2-digit' }); };
    clk(); clearInterval(window.__kclk); window.__kclk = setInterval(clk, 15000);
    $('#klg').onclick = () => { setLang(LANG === 'en' ? 'ar' : 'en'); kioskView(token); };
    $$('[data-kk]').forEach(b => b.onclick = () => { const x = b.dataset.kk; msg = '';
      if (x === 'C') { if (step === 'no') no = ''; else pin = ''; } else if (x === '⌫') { if (step === 'no') no = no.slice(0, -1); else pin = pin.slice(0, -1); }
      if (step === 'pin') idle(20000);
      if (x === 'C' || x === '⌫') { /* done above */ } else if (step === 'no' && no.length < 20) no += x; else if (step === 'pin' && pin.length < 6) pin += x; draw(); });
    if ($('#kgo')) $('#kgo').onclick = () => go(null);
  };
  const go = async photo => {
    if (step === 'no') { if (!no) return; step = 'pin'; msg = ''; draw(); return idle(20000); }
    if (pin.length < 4) return;
    const key = punchKey();   // 0343: one key per punch, kept with it if the connection drops
    try {
      const r = await db.rpc('kiosk_punch_k', { p_token: token, p_emp_no: no, p_pin: pin, p_photo: photo || null, p_at: null, p_key: key });
      if (!r.ok) { msg = `<span class="bad">${esc(tr(r.msg || 'الرقم أو الرمز غير صحيح'))}</span>`; pin = ''; draw(); return idle(10000); }
      msg = `<span class="ok">${esc(uN(r.name))} · ${esc(tr(r.action === 'in' ? 'سُجّل حضورك' : 'سُجّل انصرافك'))} <span class="num">${new Date(r.at).toLocaleTimeString(dLoc('ar-SA-u-nu-latn'), { timeZone: 'Asia/Riyadh', hour: '2-digit', minute: '2-digit' })}</span></span>`;
      no = ''; pin = ''; step = 'no'; draw(); clearTimeout(timer); timer = setTimeout(() => { msg = ''; draw(); }, 6000);
    } catch (e) {
      if (kNet(e)) {   // kept with its time; sent (and checked) when the connection is back
        kqSet(token, [...kqGet(token), { no, pin, photo: photo || null, at: new Date().toISOString(), key }]);
        msg = `<span class="wait">${esc(tr('لا يوجد اتصال: حُفظ تسجيلك وسيُرسل عند عودة الاتصال'))}</span>`; no = ''; pin = ''; step = 'no'; draw(); return;
      }
      if (/\u0635\u0648\u0631\u062a/.test(e.message) && !photo) { const ph = await attSelfie(); if (ph) return go(ph); }
      msg = `<span class="bad">${esc(e.message)}</span>`; pin = ''; draw(); idle(10000);
    }
  };
  draw();
  if (!window.__kqon) { window.__kqon = 1; window.addEventListener('online', () => kqFlush(token)); setInterval(() => kqFlush(token), 60000); }
  kqFlush(token);
}

/* ---------- purchase framework agreements ---------- */
VIEWS['#/pagreements'] = async page => {
  if (!can('purch')) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const [st, sups, items] = await Promise.all([db.rpc('pa_status', { p_company: S.cid }), db.get('parties', Object.assign(C(), { kind: 'eq.supplier', order: 'name', select: 'id,name,active' })),
    db.get('items', Object.assign(C(), { active: 'neq.false', order: 'name', select: 'id,code,name,unit' }))]);
  const pn = {}; sups.forEach(p => pn[p.id] = p.name); const im = {}; items.forEach(i => im[i.id] = i);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('اتفاقيات الشراء الإطارية'))}</h1><div class="muted">${esc(tr('أسعار وكميات متفق عليها مع المورد لفترة، ويظهر ما طُلب منها في أوامر الشراء وما بقي.'))}</div></div>
      <button class="btn pri" id="pan">${esc(tr('+ اتفاقية'))}</button></div>
    ${st.map(a => `<div class="card"><div class="row" style="justify-content:space-between;align-items:center;flex-wrap:wrap"><h2>${esc(uT(a.title))} <span class="muted small num">${esc(a.no || '')}</span></h2>
        <span class="small">${esc(pn[a.party] || '')} · <span class="num">${fdate(a.start)} – ${fdate(a.end)}</span> ${a.live ? `<span class="badge ok">${esc(tr('سارية'))}</span>` : `<span class="badge">${esc(tr('منتهية'))}</span>`}</span></div>
      <p class="small">${esc(tr('المطلوب حتى الآن'))} ${money(a.value)}${a.max_value != null ? ` ${esc(tr('من'))} ${money(a.max_value)} <span class="badge ${n0(a.value) / n0(a.max_value) * 100 >= n0(a.alert_pct) ? 'wait' : 'ok'}"><span class="num">${Math.round(n0(a.value) / n0(a.max_value) * 100)}%</span></span>` : ''}
        · ${esc(tr(a.enforce ? 'يُمنع تجاوز السعر والكمية والقيمة' : 'للمتابعة فقط، دون منع'))}${a.live && a.days_left <= 30 ? ` · <span class="badge wait">${esc(tr('تنتهي بعد'))} ${esc(arCount(a.days_left, 'يوم'))}</span>` : ''}
        <button class="btn sm" data-pat="${a.agreement}">${esc(tr('الشروط'))}</button>${a.live ? ` <a class="btn sm pri" href="#/porders/new?sup=${a.party}&pa=${a.agreement}&items=${a.lines.map(l => l.item + ':' + Math.max(l.qty == null ? 1 : r2(+l.qty - +l.ordered), 1) + ':' + l.price).join(',')}">${esc(tr('أمر إطلاق'))}</a>` : ''}</p>
      ${tbl([{ t: 'الصنف', h: l => esc(uN((im[l.item] || {}).name) || '') }, { t: 'السعر المتفق عليه', r: 1, h: l => money(l.price) }, { t: 'الكمية المتفق عليها', r: 1, h: l => l.qty == null ? '—' : `<span class="num">${+l.qty}</span>` },
        { t: 'المطلوب حتى الآن', r: 1, h: l => `<span class="num">${+l.ordered}</span>` }, { t: 'المتبقي', r: 1, h: l => l.qty == null ? '—' : `<span class="num ${l.ordered > l.qty ? 'bad' : ''}">${r2(+l.qty - +l.ordered)}</span>` }], a.lines)}</div>`).join('') || `<div class="note">${esc(tr('لا توجد اتفاقيات'))}</div>`}`;
  $$('[data-pat]', page).forEach(b => b.onclick = () => { const a = st.find(x => x.agreement === b.dataset.pat);   // 0288: value cap, enforcement, alert share
    modal(tr('شروط الاتفاقية'), `<div class="fg">${field('القيمة القصوى (ريال، فارغ = بلا حد)', inp('max', a.max_value ?? '', 'type="number" min="0" step="0.01"'))}${field('التنبيه عند استهلاك %', inp('al', a.alert_pct ?? '', 'type="number" min="1" max="100"'))}
      ${field('', `<label class="row" style="gap:6px"><input type="checkbox" name="en" ${a.enforce ? 'checked' : ''}> ${esc(tr('منع أي أمر شراء يتجاوز السعر أو الكمية أو القيمة المتفق عليها'))}</label>`, 'wide')}</div>`,
      { onOk: async f => { await db.rpc('pa_terms_set', { p_agreement: a.agreement, p_max: f.max === '' ? null : +f.max, p_enforce: !!f.en, p_alert: f.al === '' ? null : +f.al }); cache.pas = null; toast(tr('تم الحفظ')); route(); } }); });
  $('#pan', page).onclick = () => modal(tr('اتفاقية شراء'), `<div class="fg">${field('المورد', `<select name="party">${sups.filter(p => p.active !== false).map(p => opt(p.id, uN(p.name))).join('')}</select>`)}${field('العنوان', inp('title', '', 'required maxlength="120"'))}
      ${field('من', inp('start', today(), 'type="date" required'))}${field('إلى', inp('end', '', 'type="date" required'))}</div>
    <div class="tw"><table class="lines"><thead><tr><th>${esc(tr('الصنف'))}</th><th>${esc(tr('السعر'))}</th><th>${esc(tr('الكمية (اختياري)'))}</th></tr></thead><tbody>${[0, 1, 2, 3, 4].map(i => `<tr><td><select name="it${i}" aria-label="${esc(tr('الصنف'))} ${i + 1}"><option value="">—</option>${items.map(x => opt(x.id, x.code + ' · ' + uN(x.name))).join('')}</select></td><td><input name="pr${i}" type="number" min="0" step="0.01" style="width:110px" aria-label="${esc(tr('السعر'))} ${i + 1}"></td><td><input name="q${i}" type="number" min="0" step="0.001" style="width:110px" aria-label="${esc(tr('الكمية'))} ${i + 1}"></td></tr>`).join('')}</tbody></table></div>`,
    { wide: true, onOk: async f => { const lines = [0, 1, 2, 3, 4].filter(i => f['it' + i] && f['pr' + i] !== '').map(i => ({ item_id: f['it' + i], price: +f['pr' + i], qty: f['q' + i] === '' ? null : +f['q' + i] }));
      if (!lines.length) throw new Error(tr('أضف صنفا وسعره')); if (!f.end || f.end < f.start) throw new Error(tr('تاريخ النهاية بعد البداية'));
      const [a] = await db.ins('purchase_agreements', { company_id: S.cid, party_id: f.party, title: f.title, start_date: f.start, end_date: f.end });
      await db.ins('purchase_agreement_lines', lines.map(l => Object.assign(l, { agreement_id: a.id, company_id: S.cid }))); route(); } });
};
// the agreed price of an item from a supplier today (purchase order form), or null
async function agreedPrice(party, item) {
  if (!party || !item) return null;
  const st = cache.pas || (cache.pas = await db.rpc('pa_status', { p_company: S.cid }).catch(() => []));
  const a = st.find(x => x.live && x.party === party && x.lines.some(l => l.item === item));
  return a ? +a.lines.find(l => l.item === item).price : null;
}

/* ---------- the customer's project page ---------- */
async function projectPortalBtn(p) {
  const t = await db.rpc('project_portal_link', { p_project: p.id }), url = location.origin + location.pathname + '#/pp/' + t;
  const d = modal(tr('رابط المشروع للعميل'), `<p class="small">${esc(tr('يفتح العميل صفحة المشروع بدون تسجيل دخول: نسبة الإنجاز والمراحل والمستخلصات وأوامر التغيير المعتمدة. لا تظهر له التكاليف ولا الساعات ولا الفريق.'))}</p>
    <input id="ppu" readonly dir="ltr" value="${esc(url)}" style="width:100%" aria-label="${esc(tr('الرابط'))}">
    <div class="row" style="gap:8px;margin-top:8px;flex-wrap:wrap"><button type="button" class="btn" id="ppc">${esc(tr('نسخ الرابط'))}</button><a class="btn" href="${esc(url)}" target="_blank" rel="noopener">${esc(tr('فتح'))}</a><button type="button" class="btn danger" id="ppo">${esc(tr('إيقاف الرابط'))}</button></div>`);
  $('#ppc', d).onclick = () => navigator.clipboard && navigator.clipboard.writeText(url).then(() => toast(tr('نُسخ الرابط'))).catch(() => $('#ppu', d).select());
  $('#ppo', d).onclick = () => busy($('#ppo', d), async () => { await db.rpc('project_portal_off', { p_project: p.id }); toast(tr('أُوقف الرابط')); d.close(); });
}
const ppToken = () => (location.hash.match(/^#\/pp\/([0-9a-f]{64})/) || [])[1] || null;
async function projectPortalView(token) {
  document.title = tr('المشروع') + ' · ' + tr('وعد');
  $('#app').innerHTML = `<div class="portal"><div class="muted">${esc(tr('جاري التحميل…'))}</div></div>`;
  let o = null; try { o = await db.rpc('project_portal_view', { p_token: token }); } catch (e) { o = null; }
  const box = $('.portal');
  if (!o) { box.innerHTML = `<div class="card"><h2>${esc(tr('الرابط غير صالح'))}</h2></div>`; return; }
  const pg = o.progress || {}, bar = (v, c) => `<div style="height:10px;background:var(--line3);border-radius:6px"><div style="height:10px;width:${Math.min(100, n0(v))}%;background:${c};border-radius:6px"></div></div>`;
  box.innerHTML = `<div class="phead"><div>${o.logo ? `<img src="${esc(o.logo)}" alt="" style="max-height:48px">` : ''}<h1>${esc(uT(o.project))}</h1><div class="small muted"><span class="num">${esc(o.no || '')}</span> · ${esc((LANG === 'en' && o.company_en) || o.company)}</div></div><button type="button" class="btn sm" id="plg">${LANG === 'en' ? 'عربي' : 'English'}</button></div>
    <div class="card"><h2>${esc(tr('الإنجاز'))}</h2><p class="small">${esc(tr('الفعلي'))} <b class="num">${pg.actual ?? 0}%</b>${pg.planned != null ? ` · ${esc(tr('المخطط'))} <span class="num">${pg.planned}%</span>` : ''}</p>${bar(pg.actual, '#2e8b57')}${pg.planned != null ? `<div style="margin-top:4px">${bar(pg.planned, '#9aa4b2')}</div>` : ''}
      <p class="small muted">${esc(tr('البداية'))} ${fdate(o.start)} · ${esc(tr('التسليم'))} ${fdate(o.due)}${o.handover ? ' · ' + esc(tr('سُلّم')) + ' ' + fdate(o.handover) : ''}</p></div>
    ${o.milestones.length ? `<div class="card"><h2>${esc(tr('المراحل'))}</h2>${tbl([{ t: 'المرحلة', k: 'name' }, { t: 'الوزن', r: 1, h: m => `<span class="num">${+m.weight}%</span>` }, { t: 'من', h: m => fdate(m.start) }, { t: 'إلى', h: m => fdate(m.end) }, { t: 'الإنجاز', r: 1, h: m => `<span class="num">${m.progress}%</span>` }], o.milestones)}</div>` : ''}
    ${o.claims.length ? `<div class="card"><h2>${esc(tr('المستخلصات'))}</h2>${tbl([{ t: 'الرقم', h: x => `<span class="num">${esc(x.no || '')}</span>` }, { t: 'حتى', h: x => fdate(x.to) }, { t: 'المنجز حتى تاريخه', r: 1, h: x => money(x.gross_to_date) }, { t: 'هذا المستخلص', r: 1, h: x => money(x.this) }, { t: 'المحتجز', r: 1, h: x => money(x.retention) }, { t: 'المستحق', r: 1, h: x => money(x.payable) }], o.claims)}</div>` : ''}
    ${o.changes.length ? `<div class="card"><h2>${esc(tr('أوامر التغيير'))}</h2>${tbl([{ t: 'الرقم', h: x => `<span class="num">${esc(x.no || '')}</span>` }, { t: 'التاريخ', h: x => fdate(x.date) }, { t: 'الموضوع', k: 'title' }, { t: 'القيمة', r: 1, h: x => money(x.value) }, { t: 'الأيام', r: 1, h: x => `<span class="num">${x.days || 0}</span>` }, { t: 'الحالة', h: x => esc(tr({ draft: 'مسودة', sent: 'بانتظار ردكم', approved: 'وافقتم عليه', rejected: 'رفضتموه' }[x.status] || x.status)) }], o.changes)}</div>` : ''}
    <p class="small muted" style="text-align:center">${esc(tr('هذه الصفحة خاصة بكم؛ لا تشاركوا رابطها.'))} · ${esc(tr('نظام وعد'))}</p>`;
  $('#plg').onclick = () => { setLang(LANG === 'en' ? 'ar' : 'en'); projectPortalView(token); };
}
