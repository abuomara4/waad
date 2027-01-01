'use strict';
/* ===== 0310: screens of sales and customer service, loaded on their first visit: sales settings (credit, till, shop texts, print
   templates, pipelines, own customers), the credit log, blanket orders, targets by item / category / quarter, branch comparison with
   the busy hours, margins, lead forms, the installed base, the day's field map and route, the intercompany inbox. ===== */
const s9Deny = page => { page.innerHTML = `<div class="err">${esc(tr('غير مصرح'))}</div>`; };
const s9Tabs = (r, list, t) => `<div class="tabs" role="tablist" style="flex-wrap:wrap">${list.map(([k, l]) => `<a class="tab${k === t ? ' on' : ''}" href="${r}?t=${k}" role="tab" aria-selected="${k === t}">${esc(tr(l))}</a>`).join('')}</div>`;
const s9Kpi = (t, v, sub) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><b class="num">${v}</b>${sub ? `<div class="small muted">${sub}</div>` : ''}</div>`;
const s9XBtn = id => `<button type="button" class="btn" id="${id}">${esc(tr('تصدير وطباعة'))}</button>`;
const s9Dates = (q, days) => { const to = (q && q.get('to')) || today(), from = (q && q.get('from')) || addDays(to, -(days || 30)); return { from, to }; };
const s9DateBar = (r, d, extra) => `<div class="row" style="gap:8px;flex-wrap:wrap;margin-bottom:10px"><label class="small">${esc(tr('من'))} <input type="date" id="s9f" value="${d.from}" max="${today()}"></label><label class="small">${esc(tr('إلى'))} <input type="date" id="s9t" value="${d.to}" max="${today()}"></label>${extra || ''}</div>`;
const s9DateBind = (page, r, keep) => { const go = () => location.hash = r + '?from=' + $('#s9f', page).value + '&to=' + $('#s9t', page).value + (keep ? '&' + keep() : ''); $('#s9f', page).onchange = go; $('#s9t', page).onchange = go; };

/* ---------- sales settings ---------- */
VIEWS['#/salesset'] = async (page, arg, q) => {
  const mgr = has('owner', 'admin', 'finance'); if (!(mgr || can('sales'))) return s9Deny(page);
  const t = (q && q.get('t')) || 'general', s = await salesSet(true);
  const tabs = s9Tabs('#/salesset', [['general', 'عام والائتمان'], ['till', 'نقطة البيع'], ['shop', 'المتجر الإلكتروني'], ['tpl', 'قوالب الطباعة'], ['pipes', 'خطوط البيع']], t);
  const head = `<div class="head"><div><h1>${esc(tr('إعدادات المبيعات'))}</h1><div class="muted">${esc(tr('كلها اختيارات منشأتك؛ ما لم تختره يبقى كما كان.'))}</div></div></div>${tabs}`;
  const ck = (k, title, help, on) => `<label class="row" style="gap:8px;align-items:flex-start;margin:0 0 10px;flex-wrap:nowrap"><input type="checkbox" name="${k}" style="width:auto;margin-top:5px" ${on ? 'checked' : ''} ${mgr ? '' : 'disabled'}><span><b>${esc(tr(title))}</b><br><span class="small muted">${esc(tr(help))}</span></span></label>`;
  const save = async (p, el) => { try { await busy(el, () => db.rpc('sales_settings_set', { p_company: S.cid, p })); await salesSet(true); toast(tr('تم الحفظ')); route(); } catch (e) { toast(e.message); } };
  if (t === 'general') {
    const mem = mgr ? await db.get('members', { company_id: 'eq.' + S.cid, select: 'user_id,role,employee_id' }).catch(() => []) : [], em = mgr ? await namesMap().catch(() => ({})) : {};
    const reps = mem.filter(m => ['employee', 'manager'].includes(m.role) && m.employee_id && em[m.employee_id]);
    page.innerHTML = head + `<form id="s9g"><div class="card"><h2>${esc(tr('أسعار الوحدة'))}</h2>${field('المنازل العشرية لسعر الوحدة', `<select name="price_dec" ${mgr ? '' : 'disabled'}>${[2, 3, 4].map(n => opt(n, String(n), s.price_dec)).join('')}</select>`)}
        <p class="small muted">${esc(tr('للجملة والخامات والوقود. مبلغ البند وضريبته يبقيان بالهللة كما تشترط الفاتورة الإلكترونية.'))}</p></div>
      <div class="card"><h2>${esc(tr('حد الائتمان'))}</h2>${field('متى يُفحص', `<select name="credit_at" ${mgr ? '' : 'disabled'}>${opt('invoice', tr('عند الفاتورة فقط (كما كان)'), s.credit_at)}${opt('order', tr('عند حفظ أمر البيع وقبل التسليم والفاتورة'), s.credit_at)}</select>`)}
        ${ck('credit_strict', 'المدير يعتمد كتابة أيضا', 'دونه يتجاوز المالك والمالية الحد عند الفاتورة ويُسجَّل التجاوز تلقائيا باسمه.', s.credit_strict)}
        ${field('إيقاف البيع لعميل متأخر أكثر من (يوما)', inp('credit_hold_days', s.credit_hold_days || '', `type="number" min="1" max="365" ${mgr ? '' : 'disabled'}`))}<p class="small"><a href="#/creditlog">${esc(tr('سجل اعتمادات الائتمان'))}</a></p></div>
      <div class="card"><h2>${esc(tr('عملاء المندوب'))}</h2>${ck('rep_own', 'المندوب يرى عملاءه فقط', 'عملاؤه وفرصه وأوامره وفواتيره. المالك والمالية والمحاسب ومن تسميهم أدناه يرون الكل.', s.rep_own)}
        ${reps.length ? `<div class="small"><b>${esc(tr('مديرو المبيعات الذين يرون الكل'))}</b></div><div class="row" style="gap:10px;flex-wrap:wrap">${reps.map(m => `<label class="row small" style="gap:4px"><input type="checkbox" name="rm_${m.user_id}" style="width:auto" ${(s.rep_managers || []).includes(m.user_id) ? 'checked' : ''} ${mgr ? '' : 'disabled'}>${esc(uT(em[m.employee_id].full_name))}</label>`).join('')}</div>` : ''}</div>
      <div class="card"><h2>${esc(tr('خصم السداد المبكر'))}</h2>${field('معالجته', `<select name="early_disc_vat" ${mgr ? '' : 'disabled'}>${opt('none', tr('خصم مسموح به دون إشعار (كما كان)'), s.early_disc_vat)}${opt('note', tr('إشعار دائن على الفاتورة يخفض الضريبة'), s.early_disc_vat)}</select>`)}
        <p class="small muted">${esc(tr('للتحقق: راجع المعالجة الضريبية مع محاسبك القانوني قبل اختيارها.'))}</p></div>
      ${usesCard(['cs'])}
      <div class="card"><h2>${esc(tr('شركات المجموعة'))}</h2>${ck('ic_inbox', 'فواتير الشقيقة تصلنا للاعتماد', 'تظهر فاتورة الشركة الشقيقة في «الوارد من شركات المجموعة» وتصبح فاتورة مورد بضغطة بعد مراجعتها.', s.ic_inbox)}</div>
      ${mgr ? `<button class="btn pri" id="s9gs">${esc(tr('حفظ'))}</button>` : ''}</form>`;
    usesBind(page);
    if (mgr) $('#s9g', page).onsubmit = e => { e.preventDefault(); const f = formData(e.target);
      save({ price_dec: +f.price_dec, credit_at: f.credit_at, credit_strict: f.credit_strict, credit_hold_days: f.credit_hold_days || null, rep_own: f.rep_own, rep_managers: reps.filter(m => f['rm_' + m.user_id]).map(m => m.user_id), early_disc_vat: f.early_disc_vat, ic_inbox: f.ic_inbox }, $('#s9gs', page)); };
    return;
  }
  if (t === 'till') {
    const sup = mgr || can('void'), A = [['return', 'المرتجع والاستبدال'], ['drawer', 'فتح الدرج دون بيع']];
    // «زائدة» 2026-12-22: the switch and the kind of the till live here (they were in «إعداد المطعم»)
    const pm = (S.company || {}).pos_mode || 'retail', own = has('owner', 'admin');
    page.innerHTML = head + usesCard(['pos'], `${field('نوع نقطة البيع', `<select id="pmode" aria-label="${esc(tr('نوع نقطة البيع'))}" ${own ? '' : 'disabled'}>${opt('retail', tr('متجر (بيع مباشر)'), pm)}${opt('restaurant', tr('مطعم أو مقهى (طاولات ومطبخ)'), pm)}</select>`)}${pm === 'restaurant' ? `<p class="small"><a href="#/restsetup">${esc(tr('الطاولات والإضافات'))}</a></p>` : ''}`, 'pms') + `<div class="card"><h2>${esc(tr('ما يحتاج رمز مشرف'))}</h2><p class="small muted">${esc(tr('الكاشير الذي لا يملك صلاحية الإلغاء يحتاج الرمز للمرتجع دائما. إلغاء طلب أُرسل للمطبخ يحتاج المدير أو رمز المشرف.'))}</p>
      <form id="s9t">${A.map(([k, l]) => `<label class="row small" style="gap:6px;margin:4px 0"><input type="checkbox" name="${k}" style="width:auto" ${(s.sup_actions || []).includes(k) ? 'checked' : ''} ${mgr ? '' : 'disabled'}> ${esc(tr(l))}</label>`).join('')}${mgr ? `<button class="btn pri" id="s9ts">${esc(tr('حفظ'))}</button>` : ''}</form></div>
      ${sup ? `<div class="card"><h2>${esc(tr('رمز المشرف الخاص بي'))}</h2><p class="small muted">${esc(tr('من 4 إلى 8 أرقام، يُحفظ مشفرا ولا يراه أحد. خمس محاولات خاطئة خلال ربع ساعة توقف الكاشير.'))}</p>
        <div class="row" style="gap:8px"><input id="s9pin" type="password" inputmode="numeric" autocomplete="new-password" maxlength="8" aria-label="${esc(tr('رمز المشرف'))}" style="max-width:180px"><button type="button" class="btn" id="s9pins">${esc(tr('حفظ الرمز'))}</button></div></div>` : ''}
      ${mgr || can('void') ? `<div class="card"><h2>${esc(tr('سجل موافقات المشرف'))}</h2><div id="s9log"></div></div>` : ''}`;
    usesBind(page, () => ({ pos_mode: $('#pmode', page).value }), 'pms');
    if (mgr) $('#s9t', page).onsubmit = e => { e.preventDefault(); const f = formData(e.target); save({ sup_actions: A.map(a => a[0]).filter(k => f[k]) }, $('#s9ts', page)); };
    if ($('#s9pins', page)) $('#s9pins', page).onclick = async e => { try { await busy(e.target, () => db.rpc('pos_sup_pin_set', { p_company: S.cid, p_pin: $('#s9pin', page).value })); $('#s9pin', page).value = ''; toast(tr('حُفظ الرمز')); } catch (er) { toast(er.message); } };
    if ($('#s9log', page)) { const lg = await db.get('pos_sup_log', { company_id: 'eq.' + S.cid, order: 'at.desc', limit: 200 }).catch(() => []), us = await membersNamed(lg.flatMap(x => [x.cashier, x.supervisor]));
      const un = {}; us.forEach(m => un[m.user_id] = m.name);
      const AC = { return: 'مرتجع', cancel: 'إلغاء طلب', drawer: 'فتح الدرج', fail: 'رمز خاطئ', find: 'بحث عن إيصال فرع آخر', find_no: 'بحث لم يطابق إيصالا' };
      $('#s9log', page).innerHTML = tbl([{ t: 'الوقت', h: x => x5Time(x.at) }, { t: 'الإجراء', h: x => `<span class="badge ${/^(fail|find_no)$/.test(x.action) ? 'bad' : ''}">${esc(tr(AC[x.action]))}</span>` }, { t: 'الكاشير', h: x => esc(un[x.cashier] || '') }, { t: 'المشرف', h: x => esc(un[x.supervisor] || '—') }, { t: 'السبب', h: x => esc(uN(x.reason) || '') }], lg, { empty: 'لا يوجد شيء بعد' }); }
    return;
  }
  if (t === 'shop') {
    const tx = (k, l, rows) => field(l, `<textarea name="${k}" rows="${rows || 3}" maxlength="4000" ${mgr ? '' : 'disabled'}>${esc(s[k] || '')}</textarea>`, 'wide');
    // «زائدة» 2026-12-22: the shop's orders show in the menu once the shop is on; switching it on is here
    page.innerHTML = head + `<div class="card row" style="justify-content:space-between;align-items:center;flex-wrap:wrap;gap:8px"><span>${esc(tr((S.company || {}).shop_key ? 'المتجر الإلكتروني مفعّل.' : 'المتجر الإلكتروني غير مفعّل، وطلباته لا تظهر في القائمة حتى تفعّله.'))}</span><a class="btn" href="#/shoporders">${esc(tr((S.company || {}).shop_key ? 'طلبات المتجر وإعداده' : 'تفعيل المتجر وإعداده'))}</a></div><form id="s9s" class="card"><p class="small muted">${esc(tr('يعرض المتجر السجل التجاري والرقم الضريبي والعنوان الوطني ووسائل التواصل من ملف منشأتك، ونصوصك أدناه قبل الطلب. النصوص والمدد اختيار منشأتك وتراجعها نظاميا (للتحقق)؛ وعد لا يكتبها عنك.'))}</p>
      <div class="fg">${field('جوال التواصل في المتجر', inp('shop_contact_phone', s.shop_contact_phone || '', `dir="ltr" maxlength="30" ${mgr ? '' : 'disabled'}`))}${field('بريد التواصل في المتجر', inp('shop_contact_email', s.shop_contact_email || '', `type="email" dir="ltr" ${mgr ? '' : 'disabled'}`))}
        ${field('مدة الإرجاع بالأيام من التسليم', inp('shop_return_days', s.shop_return_days || '', `type="number" min="1" max="90" ${mgr ? '' : 'disabled'}`))}${field('مدة التسليم المتعهد بها بالأيام', inp('shop_delivery_days', s.shop_delivery_days || '', `type="number" min="1" max="90" ${mgr ? '' : 'disabled'}`))}
        ${tx('shop_terms', 'الشروط والأحكام', 4)}${tx('shop_returns', 'سياسة الإرجاع والاستبدال')}${tx('shop_delivery', 'التوصيل وتكلفته')}${tx('shop_payment', 'طرق الدفع')}${tx('shop_warranty', 'الضمان')}</div>
      ${mgr ? `<button class="btn pri" id="s9ss">${esc(tr('حفظ'))}</button>` : ''}</form>`;
    if (mgr) $('#s9s', page).onsubmit = e => { e.preventDefault(); save(formData(e.target), $('#s9ss', page)); };
    if (typeof shopPayCard === 'function') await shopPayCard(page, mgr);   // 0341: payment methods the buyer picks
    return;
  }
  if (t === 'tpl') {
    const K = [['quote', 'عرض السعر'], ['order', 'أمر البيع'], ['dn', 'إشعار التسليم'], ['invoice', 'الفاتورة'], ['credit', 'الإشعار الدائن']], k = (q && q.get('k')) || 'quote', c = (s.doc_tpl || {})[k] || {}, tax = ['invoice', 'credit'].includes(k);
    const cb = (g, n, l, on) => `<label class="row small" style="gap:6px"><input type="checkbox" name="${g}_${n}" style="width:auto" ${on ? 'checked' : ''}> ${esc(tr(l))}</label>`;
    page.innerHTML = head + `<div class="tabs" style="flex-wrap:wrap">${K.map(([x, l]) => `<a class="tab${x === k ? ' on' : ''}" href="#/salesset?t=tpl&k=${x}">${esc(tr(l))}</a>`).join('')}</div>
      <div class="grid" style="grid-template-columns:repeat(auto-fit,minmax(min(340px,100%),1fr));gap:14px;align-items:start"><form id="s9p" class="card">
        ${field('اللغة', `<select name="lang">${opt('both', tr('عربي وإنجليزي'), c.lang || 'both')}${opt('ar', tr('عربي فقط'), c.lang)}${tax ? '' : opt('en', tr('إنجليزي فقط'), c.lang)}</select>`)}
        ${tax ? `<p class="small muted">${esc(tr('الفاتورة الضريبية وإشعاراتها تبقى بعنوانها النظامي وبالعربية.'))}</p>` : `<div class="fg">${field('العنوان بالعربية', inp('title_ar', c.title_ar || '', 'maxlength="60"'))}${field('العنوان بالإنجليزية', inp('title_en', c.title_en || '', 'maxlength="60" dir="ltr"'))}</div>`}
        <div class="small"><b>${esc(tr('الأعمدة'))}</b></div><div class="row" style="gap:12px;flex-wrap:wrap">${cb('cols', 'code', 'رمز الصنف', (c.cols || {}).code)}${cb('cols', 'disc', 'عمود الخصم', (c.cols || {}).disc !== false)}${k === 'dn' ? cb('cols', 'unit', 'عمود الوحدة', (c.cols || {}).unit !== false) : ''}</div>
        <div class="small" style="margin-top:8px"><b>${esc(tr('إضافات'))}</b></div><div class="row" style="gap:12px;flex-wrap:wrap">${cb('show', 'sign', 'مكان التوقيع', (c.show || {}).sign)}${cb('show', 'stamp', 'مكان الختم', (c.show || {}).stamp)}${cb('show', 'bank', 'الآيبان', (c.show || {}).bank)}</div>
        ${field('نص أعلى المستند', `<textarea name="header" rows="2" maxlength="600">${esc(c.header || '')}</textarea>`, 'wide')}${field('نص أسفل المستند', `<textarea name="footer" rows="2" maxlength="600">${esc(c.footer || '')}</textarea>`, 'wide')}
        ${field('لون رأس الجدول', `<input type="color" name="color" value="${esc(c.color || '#0f2a4a')}">`)}<label class="row small" style="gap:6px"><input type="checkbox" name="nocolor" style="width:auto" ${c.color ? '' : 'checked'}> ${esc(tr('بلا لون خاص'))}</label>
        <div class="row" style="gap:8px;margin-top:10px"><button type="button" class="btn" id="s9pv">${esc(tr('معاينة'))}</button>${mgr || (can('sales') && can('settings')) ? `<button class="btn pri" id="s9ps">${esc(tr('حفظ'))}</button>` : ''}</div></form>
        <div class="card" id="s9pp" style="overflow:auto;background:#fff;color:#111"></div></div>`;
    const read = () => { const f = formData($('#s9p', page)); return { lang: f.lang, title_ar: f.title_ar, title_en: f.title_en, header: f.header, footer: f.footer, color: f.nocolor ? null : f.color,
      cols: { code: !!f.cols_code, disc: !!f.cols_disc, ...(k === 'dn' ? { unit: !!f.cols_unit } : {}) }, show: { sign: !!f.show_sign, stamp: !!f.show_stamp, bank: !!f.show_bank } }; };
    const preview = () => { const old = cache.salesset.doc_tpl; cache.salesset.doc_tpl = Object.assign({}, old, { [k]: read() });
      const doc = { no: k === 'quote' ? 'QT-0001' : k === 'order' ? 'SO-0001' : 'DN-0001', date: today(), valid_until: addDays(today(), 14), subtotal: 950, discount: 50, vat: 142.5, total: 1092.5, received_by: '—', terms: tr('صالح 14 يوما') };
      const im = { x: { code: 'A-100', name: tr('صنف للمعاينة'), unit: tr('حبة') } }, lines = [{ item_id: 'x', qty: 10, unit_price: 100, disc_pct: 5, amount: 950, vat_rate: 15, vat: 142.5 }];
      $('#s9pp', page).innerHTML = tax ? `<p class="small muted">${esc(tr('تظهر الإضافات على فاتورتك عند طباعتها من شاشتها.'))}</p>` : salesSheet({ kind: k, doc, lines, party: { name: tr('عميل للمعاينة') }, im });
      cache.salesset.doc_tpl = old; };
    $('#s9pv', page).onclick = preview; preview();
    if ($('#s9ps', page)) $('#s9p', page).onsubmit = async e => { e.preventDefault(); try { await busy($('#s9ps', page), () => db.rpc('doc_tpl_set', { p_company: S.cid, p_kind: k, p: read() })); await salesSet(true); toast(tr('تم الحفظ')); preview(); } catch (er) { toast(er.message); } };
    return;
  }
  // pipelines
  const [pls, sts] = await Promise.all([db.get('crm_pipelines', { company_id: 'eq.' + S.cid, order: 'is_default.desc,name' }).catch(() => []), db.get('crm_pipeline_stages', { company_id: 'eq.' + S.cid, active: 'eq.true', order: 'pos' }).catch(() => [])]);
  const can9 = has('owner', 'admin') || (can('sales') && can('settings')), KIND = { open: 'مفتوحة', won: 'كسب', lost: 'خسارة' };
  page.innerHTML = head + `<div class="card"><div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:8px"><h2 style="margin:0">${esc(tr('خطوط البيع'))}</h2>${can9 ? `<button type="button" class="btn pri" id="s9pn">${esc(tr('خط بيع جديد'))}</button>` : ''}</div>
      <p class="small muted">${esc(tr('لكل نشاط مراحله (توريد، مشاريع، عقود صيانة). الفرص القديمة تبقى على المراحل العامة. نسبة كل مرحلة تعطي احتمال الكسب.'))}</p>
      ${tbl([{ t: 'الخط', h: p => esc(uN(p.name)) + (p.is_default ? ` <span class="badge ok">${esc(tr('الافتراضي'))}</span>` : '') + (p.active ? '' : ` <span class="badge">${esc(tr('موقوف'))}</span>`) },
        { t: 'المراحل', h: p => sts.filter(x => x.pipeline_id === p.id).map(x => esc(uN(x.name)) + ` <span class="small muted num">${x.probability}%</span>`).join(' ← ') }], pls, { empty: 'لا توجد خطوط بيع بعد', onRow: can9 })}</div>`;
  const form = p => { const ss = p ? sts.filter(x => x.pipeline_id === p.id) : [{ name: tr('تواصل أول'), probability: 10, kind: 'open' }, { name: tr('عرض سعر'), probability: 50, kind: 'open' }, { name: tr('كسب'), kind: 'won', probability: 100 }, { name: tr('خسارة'), kind: 'lost', probability: 0 }];
    const row = x => `<div class="row" style="gap:6px;margin:4px 0" data-sr="${x.id || ''}"><input data-n value="${esc(x.name || '')}" maxlength="60" placeholder="${esc(tr('اسم المرحلة'))}" style="flex:2"><input data-p type="number" min="0" max="100" value="${x.probability ?? 10}" style="width:70px" aria-label="%"><select data-k style="width:auto">${Object.entries(KIND).map(([kk, l]) => opt(kk, tr(l), x.kind || 'open')).join('')}</select><button type="button" class="btn sm" data-del>×</button></div>`;
    const d = modal(p ? uN(p.name) : tr('خط بيع جديد'), `<div class="fg">${field('الاسم', inp('name', p ? p.name : '', 'required maxlength="80"'))}${field('الاسم بالإنجليزية', inp('name_en', p ? p.name_en || '' : '', 'maxlength="80" dir="ltr"'))}
        <label class="row small" style="gap:6px"><input type="checkbox" name="is_default" style="width:auto" ${p && p.is_default ? 'checked' : ''}> ${esc(tr('الخط الافتراضي في شاشة الفرص'))}</label>${p ? `<label class="row small" style="gap:6px"><input type="checkbox" name="active" style="width:auto" ${p.active ? 'checked' : ''}> ${esc(tr('مفعل'))}</label>` : ''}</div>
      <div class="small"><b>${esc(tr('المراحل بالترتيب'))}</b> <span class="muted">${esc(tr('مرحلة مفتوحة واحدة على الأقل، ومرحلة كسب واحدة، ومرحلة خسارة واحدة'))}</span></div><div id="s9sl">${ss.map(row).join('')}</div><button type="button" class="btn sm" id="s9sa">+ ${esc(tr('مرحلة'))}</button>`, {
      wide: true, onOk: async f => { const stages = $$('[data-sr]', d).map(r => ({ id: r.dataset.sr || null, name: $('[data-n]', r).value.trim(), probability: +$('[data-p]', r).value, kind: $('[data-k]', r).value })).filter(x => x.name);
        await db.rpc('crm_pipeline_save', { p_company: S.cid, p: { id: p ? p.id : null, name: f.name, name_en: f.name_en, is_default: !!f.is_default, active: p ? !!f.active : true, stages } }); toast(tr('تم الحفظ')); route(); } });
    const bind = () => $$('[data-del]', d).forEach(b => b.onclick = () => b.closest('[data-sr]').remove()); bind();
    $('#s9sa', d).onclick = () => { $('#s9sl', d).insertAdjacentHTML('beforeend', row({ probability: 30, kind: 'open' })); bind(); }; };
  if ($('#s9pn', page)) $('#s9pn', page).onclick = () => form(null);
  if (can9) bindRows(page, pls, form);
};

/* ---------- the credit log: every override, by whom and why ---------- */
VIEWS['#/creditlog'] = async page => {
  const mgr = has('owner', 'admin', 'finance'); if (!(mgr || can('sales'))) return s9Deny(page);
  const [rows, ps] = await Promise.all([db.get('credit_overrides', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 1000 }), db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.customer', select: 'id,name,credit_limit', order: 'name' })]), mem = await membersNamed(rows.map(r => r.approved_by));
  const pm = {}; ps.forEach(p => pm[p.id] = p.name); const un = {}; mem.forEach(m => un[m.user_id] = m.name);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('سجل اعتمادات الائتمان'))}</h1><div class="muted">${esc(tr('كل تجاوز لحد الائتمان أو لإيقاف العميل المتأخر: من اعتمده، ولماذا، وإلى أي حد، وأي مستند استعمله.'))}</div></div><div class="row">${s9XBtn('s9x')}${mgr ? `<button type="button" class="btn pri" id="s9cn">${esc(tr('اعتماد جديد'))}</button>` : ''}</div></div>
    <div class="card" id="s9cl">${tbl([{ t: 'التاريخ', h: r => x5Time(r.created_at) }, { t: 'العميل', h: r => esc(pm[r.party_id] || '') }, { t: 'النوع', h: r => `<span class="badge ${r.kind === 'role' ? 'wait' : 'info'}">${esc(tr(r.kind === 'role' ? 'بصلاحية الدور عند الفاتورة' : 'اعتماد مكتوب'))}</span>` },
      { t: 'الحد المعتمد', r: 1, h: r => money(r.cap) }, { t: 'التعرض وقتها', r: 1, h: r => money(r.exposure) }, { t: 'حد العميل', r: 1, h: r => money(r.credit_limit) }, { t: 'السبب', h: r => esc(uN(r.reason)) }, { t: 'اعتمده', h: r => esc(un[r.approved_by] || '') },
      { t: 'استُعمل', h: r => r.used_at ? `${esc(tr(r.doc_kind === 'invoice' ? 'فاتورة' : 'أمر بيع'))} · ${x5Time(r.used_at)}` : (r.valid_until < today() ? `<span class="muted">${esc(tr('انتهى دون استعمال'))}</span>` : `<span class="badge ok">${esc(tr('متاح حتى'))} ${fdate(r.valid_until)}</span>`) }], rows, { empty: 'لا توجد اعتمادات' })}</div>`;
  $('#s9x', page).onclick = () => exportMenu($('#s9cl', page), tr('سجل اعتمادات الائتمان'));
  if ($('#s9cn', page)) $('#s9cn', page).onclick = () => { const d = modal(tr('اعتماد تجاوز الائتمان'), field('العميل', `<select name="p">${ps.map(p => opt(p.id, uN(p.name))).join('')}</select>`) + '<div id="s9cs"></div>', { ok: 'التالي', onOk: async f => { setTimeout(() => creditApproveDlg(f.p, null, () => route()), 50); } });
    const show = () => creditPanel($('#s9cs', d), $('[name=p]', d).value, 0); $('[name=p]', d).onchange = show; show(); };
};

/* ---------- blanket sales orders ---------- */
VIEWS['#/blankets'] = async (page, arg) => {
  if (!can('sales')) return s9Deny(page);
  const [ps, its] = await Promise.all([db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.customer', select: 'id,name,active', order: 'name' }), db.get('items', { company_id: 'eq.' + S.cid, active: 'eq.true', select: 'id,code,name,sale_price,vat_rate', order: 'code' }), salesSet()]);
  const pm = {}; ps.forEach(p => pm[p.id] = p.name); const im = {}; its.forEach(i => im[i.id] = i);
  const ST = { open: ['سارية', 'ok'], closed: ['مقفلة', ''], cancelled: ['ملغاة', ''] };
  const form = async b => { const ls = b ? await db.rpc('blanket_left', { p_blanket: b.id }) : [{}];
    const row = l => `<tr data-bl="${l.line || ''}"><td><select data-i style="min-width:180px">${none(l.item_id)}${its.map(i => opt(i.id, i.code + ' · ' + uN(i.name), l.item_id)).join('')}</select></td><td><input data-q type="number" min="0" step="0.001" value="${l.qty || ''}" style="width:90px"></td><td><input data-p type="number" min="0" step="${priceStep()}" value="${l.price ?? ''}" style="width:100px"></td><td><select data-v style="width:70px">${opt(15, '15%', l.vat_rate ?? 15)}${opt(0, '0%', l.vat_rate)}</select></td><td class="small muted num">${l.released ? qtyTxt(l.released) : ''}</td></tr>`;
    const d = modal(b ? b.no : tr('اتفاقية بيع إطارية'), `<div class="fg">${field('العميل', `<select name="party">${ps.filter(p => p.active !== false || (b && b.party_id === p.id)).map(p => opt(p.id, uN(p.name), b && b.party_id)).join('')}</select>`)}
        ${field('من', `<input type="date" name="from" value="${b ? b.date_from : today()}" required>`)}${field('إلى', `<input type="date" name="to" value="${b ? b.date_to : addDays(today(), 364)}" required>`)}${field('ملاحظات', inp('note', b ? b.note || '' : ''), 'wide')}</div>
      <div class="tw"><table class="lines"><thead><tr><th>${esc(tr('الصنف'))}</th><th>${esc(tr('الكمية المتعاقد عليها'))}</th><th>${esc(tr('السعر'))}</th><th>${esc(tr('الضريبة'))}</th><th>${esc(tr('المسحوب'))}</th></tr></thead><tbody id="s9bl">${ls.map(row).join('')}</tbody></table></div><button type="button" class="btn sm" id="s9ba">+ ${esc(tr('بند'))}</button>`, {
      wide: true, onOk: async f => { const lines = $$('[data-bl]', d).map(r => ({ line: r.dataset.bl || null, item: $('[data-i]', r).value, qty: +$('[data-q]', r).value, price: +$('[data-p]', r).value, vat: +$('[data-v]', r).value })).filter(l => l.item);
        const id = await db.rpc('blanket_save', { p_company: S.cid, p_doc: { id: b ? b.id : null, party: f.party, from: f.from, to: f.to, note: f.note, lines } }); toast(tr('تم الحفظ')); location.hash = '#/blankets/' + id; } });
    $('#s9ba', d).onclick = () => $('#s9bl', d).insertAdjacentHTML('beforeend', row({}));
    $('#s9bl', d).addEventListener('change', e => { if (e.target.matches('[data-i]')) { const it = im[e.target.value], p = e.target.closest('tr').querySelector('[data-p]'); if (it && !p.value) p.value = it.sale_price; } }); };
  if (arg) {
    const [[b], ls, ords] = await Promise.all([db.get('sales_blankets', { id: 'eq.' + arg }), db.rpc('blanket_left', { p_blanket: arg }), db.get('sales_orders', { blanket_id: 'eq.' + arg, order: 'date.desc', select: 'id,no,date,status,total' })]);
    if (!b) throw new Error(tr('الاتفاقية غير موجودة'));
    page.innerHTML = `<div class="head"><div><a href="#/blankets" class="small back">${esc(tr('الاتفاقيات الإطارية'))}</a><h1>${esc(tr('اتفاقية بيع إطارية'))} <span class="num">${esc(b.no)}</span> <span class="badge ${ST[b.status][1]}">${esc(tr(ST[b.status][0]))}</span></h1>
        <div class="muted">${esc(pm[b.party_id] || '')} · ${fdate(b.date_from)} → ${fdate(b.date_to)}</div></div><div class="row">${b.status === 'open' ? `<button class="btn pri" id="s9br">${esc(tr('أمر سحب'))}</button><button class="btn" id="s9be">${esc(tr('تعديل'))}</button><button class="btn danger" id="s9bc">${esc(tr('إقفال'))}</button>` : ''}${s9XBtn('s9x')}</div></div>
      <div class="card" id="s9bt">${tbl([{ t: 'الصنف', h: l => esc(uN((im[l.item_id] || {}).name) || '') }, { t: 'المتعاقد عليه', r: 1, h: l => qtyTxt(l.qty) }, { t: 'السعر', r: 1, h: l => moneyP(l.price) }, { t: 'المسحوب', r: 1, h: l => qtyTxt(l.released) }, { t: 'المتبقي', r: 1, h: l => `<b>${qtyTxt(l.left_qty)}</b>` },
        { t: 'نسبة السحب', r: 1, h: l => Math.round(100 * n0(l.released) / n0(l.qty)) + '%' }], ls)}
        <h2>${esc(tr('أوامر السحب'))}</h2>${tbl([{ t: 'الرقم', h: o => `<span class="num">${esc(o.no)}</span>` }, { t: 'التاريخ', h: o => fdate(o.date) }, { t: 'الإجمالي', r: 1, h: o => money(o.total) }, { t: 'الحالة', h: o => badge(o.status) }], ords, { empty: 'لا يوجد سحب بعد', onRow: true })}</div>`;
    bindRows(page, ords, o => location.hash = '#/orders/' + o.id);
    $('#s9x', page).onclick = () => exportMenu($('#s9bt', page), b.no);
    if ($('#s9be', page)) $('#s9be', page).onclick = () => form(b);
    if ($('#s9bc', page)) $('#s9bc', page).onclick = () => modal(tr('إقفال الاتفاقية'), field('السبب', '<textarea name="r" rows="2" required></textarea>'), { ok: 'إقفال', onOk: async f => { await db.rpc('blanket_close', { p_blanket: b.id, p_reason: f.r }); route(); } });
    if ($('#s9br', page)) $('#s9br', page).onclick = async () => { const whf = await whField(null, 'يُصرف من مستودع');
      modal(tr('أمر سحب من الاتفاقية'), `<div class="tw"><table class="lines"><thead><tr><th>${esc(tr('الصنف'))}</th><th>${esc(tr('المتبقي'))}</th><th>${esc(tr('الكمية'))}</th></tr></thead><tbody>${ls.filter(l => n0(l.left_qty) > 0).map(l => `<tr><td>${esc(uN((im[l.item_id] || {}).name) || '')}</td><td class="num">${qtyTxt(l.left_qty)}</td><td><input name="q_${l.line}" type="number" min="0" step="0.001" max="${l.left_qty}" value="0" style="width:100px"></td></tr>`).join('')}</tbody></table></div>
        <div class="fg">${field('التاريخ', `<input type="date" name="date" value="${today()}" max="${today()}">`)}${whf}</div><p class="small muted">${esc(tr('بسعر الاتفاقية، ولا يتجاوز المتبقي. يُفحص حد الائتمان كأي أمر بيع.'))}</p>`, {
        wide: true, ok: 'إنشاء أمر البيع', onOk: async f => { const lines = ls.map(l => ({ line: l.line, qty: +(f['q_' + l.line] || 0) })).filter(x => x.qty > 0); const id = await db.rpc('blanket_release', { p_blanket: b.id, p_doc: { date: f.date, warehouse: blank(f.warehouse), lines } }); toast(tr('أُنشئ أمر البيع')); location.hash = '#/orders/' + id; } }); };
    return;
  }
  const rows = await db.get('sales_blankets', { company_id: 'eq.' + S.cid, order: 'date_to.desc' });
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('اتفاقيات البيع الإطارية'))}</h1><div class="muted">${esc(tr('كمية وسعر متفق عليهما لمدة، وأوامر سحب منها لا تتجاوز المتبقي.'))}</div></div><button class="btn pri" id="s9bn">${esc(tr('اتفاقية جديدة'))}</button></div>
    ${tbl([{ t: 'الرقم', h: b => `<span class="num">${esc(b.no)}</span>` }, { t: 'العميل', h: b => esc(pm[b.party_id] || '') }, { t: 'المدة', h: b => fdate(b.date_from) + ' → ' + fdate(b.date_to) }, { t: 'الحالة', h: b => `<span class="badge ${ST[b.status][1]}">${esc(tr(ST[b.status][0]))}</span>` }], rows, { empty: 'لا توجد اتفاقيات', onRow: true })}`;
  $('#s9bn', page).onclick = () => form(null);
  bindRows(page, rows, b => location.hash = '#/blankets/' + b.id);
};

/* ---------- targets per item, category, quarter or year ---------- */
VIEWS['#/salesgoals'] = async (page, arg, q) => {
  if (!can('sales') && !S.emp) return s9Deny(page);
  const per = (q && q.get('p')) || 'quarter', day = (q && q.get('d')) || today();
  const [rows, em, its] = await Promise.all([db.rpc('sales_goals_progress', { p_company: S.cid, p_period: per, p_start: day }), namesMap().catch(() => ({})), can('sales') ? db.get('items', { company_id: 'eq.' + S.cid, select: 'id,code,name,category', order: 'code' }) : []]);
  const cats = [...new Set(its.map(i => i.category).filter(Boolean))].sort(), PER = { month: 'شهر', quarter: 'ربع سنة', year: 'سنة' }, DIM = { all: 'كل المبيعات', item: 'صنف', category: 'فئة' };
  const bar = p => `<div style="background:var(--line);border-radius:6px;height:8px;min-width:80px"><div style="width:${Math.min(100, n0(p))}%;height:8px;border-radius:6px;background:${n0(p) >= 100 ? 'var(--ok,#16a34a)' : n0(p) >= 70 ? 'var(--warn,#d97706)' : 'var(--bad,#c0392b)'}"></div></div>`;
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('أهداف المبيعات بالصنف والفئة والفترة'))}</h1><div class="muted">${esc(tr('المحقق = صافي الفواتير قبل الضريبة (أو الكمية) في الفترة ناقص المرتجعات، حسب مندوب الفاتورة.'))}</div></div><div class="row">${s9XBtn('s9x')}${can('sales') ? `<button class="btn pri" id="s9gn">${esc(tr('هدف جديد'))}</button>` : ''}</div></div>
    <div class="row" style="gap:8px;flex-wrap:wrap;margin-bottom:10px"><select id="s9gp" style="width:auto">${Object.entries(PER).map(([k, l]) => opt(k, tr(l), per)).join('')}</select><input type="date" id="s9gd" value="${day}" aria-label="${esc(tr('ضمن الفترة'))}"></div>
    <div class="card" id="s9gt">${tbl([{ t: 'المندوب', h: g => esc(uN(g.name) || tr('فريق المبيعات كله')) }, { t: 'الهدف على', h: g => esc(tr(DIM[g.dim])) + (g.item ? ' · ' + esc(uT(g.item)) : g.category ? ' · ' + esc(uN(g.category)) : '') },
      { t: 'الهدف', r: 1, h: g => g.measure === 'qty' ? qtyTxt(g.target) : money(g.target) }, { t: 'المحقق', r: 1, h: g => g.measure === 'qty' ? qtyTxt(g.actual) : money(g.actual) }, { t: 'النسبة', h: g => `<span class="num">${g.pct == null ? '—' : g.pct + '%'}</span>${bar(g.pct)}` }], rows, { empty: 'لا توجد أهداف لهذه الفترة' })}</div>`;
  const go = () => location.hash = '#/salesgoals?p=' + $('#s9gp', page).value + '&d=' + $('#s9gd', page).value; $('#s9gp', page).onchange = go; $('#s9gd', page).onchange = go;
  $('#s9x', page).onclick = () => exportMenu($('#s9gt', page), tr('أهداف المبيعات'));
  if ($('#s9gn', page)) $('#s9gn', page).onclick = () => { const emps = Object.values(em).filter(e => onJob(e));
    const d = modal(tr('هدف جديد'), `<div class="fg">${field('المندوب', `<select name="employee"><option value="">${esc(tr('فريق المبيعات كله'))}</option>${emps.map(e => opt(e.id, uT(e.full_name))).join('')}</select>`)}${field('الفترة', `<select name="period">${Object.entries(PER).map(([k, l]) => opt(k, tr(l), per)).join('')}</select>`)}
        ${field('تبدأ في الفترة التي فيها', `<input type="date" name="start" value="${day}">`)}${field('الهدف على', `<select name="dim">${Object.entries(DIM).map(([k, l]) => opt(k, tr(l))).join('')}</select>`)}
        <div id="s9gi" hidden>${field('الصنف', `<select name="item">${its.map(i => opt(i.id, i.code + ' · ' + uN(i.name))).join('')}</select>`)}${field('يُقاس', `<select name="measure">${opt('amount', tr('بالقيمة'))}${opt('qty', tr('بالكمية'))}</select>`)}</div>
        <div id="s9gc" hidden>${field('الفئة', `<select name="category">${cats.map(c => opt(c, c)).join('')}</select>`)}</div>${field('الهدف', inp('target', '', 'type="number" min="0.001" step="0.001" required'))}</div>`, {
      onOk: async f => { await db.rpc('sales_goal_set', { p_company: S.cid, p: { employee: f.employee || null, period: f.period, start: f.start, dim: f.dim, item: f.dim === 'item' ? f.item : null, category: f.dim === 'category' ? f.category : null, measure: f.dim === 'item' ? f.measure : 'amount', target: +f.target } }); toast(tr('تم الحفظ')); route(); } });
    $('[name=dim]', d).onchange = e => { $('#s9gi', d).hidden = e.target.value !== 'item'; $('#s9gc', d).hidden = e.target.value !== 'category'; }; };
};

/* ---------- branches compared: sales, average invoice, the busy hours ---------- */
VIEWS['#/branchsales'] = async (page, arg, q) => {
  if (!(has('owner', 'admin', 'finance') || can('dash'))) return s9Deny(page);
  const dt = s9Dates(q, 30), r = await db.rpc('branch_sales_compare', { p_company: S.cid, p_from: dt.from, p_to: dt.to }), bs = r.branches, sel = (q && q.get('b')) || '';
  const DOW = ['الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت'], hs = r.hours.filter(h => !sel || String(h.branch_id) === sel || (sel === '-' && h.branch_id == null));
  const cell = {}; let mx = 0; hs.forEach(h => { const k = h.dow + ':' + h.hour; cell[k] = (cell[k] || 0) + h.n; mx = Math.max(mx, cell[k]); });
  const hours = [...new Set(hs.map(h => h.hour))].sort((a, b) => a - b), top = Object.entries(cell).sort((a, b) => b[1] - a[1])[0];
  const totN = bs.reduce((a, b) => a + n0(b.n), 0), totT = bs.reduce((a, b) => a + n0(b.total), 0);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('مقارنة الفروع'))}</h1><div class="muted">${esc(tr('المبيعات وعدد الفواتير ومتوسطها والمرتجعات لكل فرع، وساعات الذروة بتوقيت الرياض.'))}</div></div>${s9XBtn('s9x')}</div>
    ${s9DateBar('#/branchsales', dt)}
    <div class="grid" style="margin-bottom:12px">${s9Kpi('الفواتير', totN)}${s9Kpi('المبيعات شاملة الضريبة', money(totT))}${s9Kpi('متوسط الفاتورة', totN ? money(totT / totN) : '—')}${s9Kpi('ساعة الذروة', top ? esc(tr(DOW[+top[0].split(':')[0]])) + ' ' + top[0].split(':')[1] + ':00' : '—')}</div>
    <div id="s9bt"><div class="card">${tbl([{ t: 'الفرع', h: b => esc((LANG === 'en' && b.name_en) || tr(b.name)) }, { t: 'الفواتير', r: 1, h: b => b.n }, { t: 'منها نقطة البيع', r: 1, h: b => b.pos }, { t: 'قبل الضريبة', r: 1, h: b => money(b.net) }, { t: 'المرتجعات', r: 1, h: b => money(b.returns_net) }, { t: 'صافي المبيعات', r: 1, h: b => money(b.net_after) }, { t: 'شاملة الضريبة', r: 1, h: b => money(b.total) },
      { t: 'متوسط الفاتورة', r: 1, h: b => money(b.avg) }, { t: 'الحصة', r: 1, h: b => totT ? Math.round(100 * n0(b.total) / totT) + '%' : '—' }], bs, { empty: 'لا مبيعات في المدة' })}</div>
    <div class="card"><div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:8px"><h2 style="margin:0">${esc(tr('ساعات الذروة (عدد الفواتير)'))}</h2><select id="s9bb" style="width:auto"><option value="">${esc(tr('كل الفروع'))}</option>${bs.map(b => opt(b.branch_id || '-', tr(b.name), sel)).join('')}</select></div>
      ${hours.length ? `<div class="tw"><table class="heat"><thead><tr><th></th>${hours.map(h => `<th class="num">${h}</th>`).join('')}</tr></thead><tbody>${DOW.map((d, i) => `<tr><th>${esc(tr(d))}</th>${hours.map(h => { const v = cell[i + ':' + h] || 0; return `<td class="num" style="text-align:center;background:rgba(15,118,110,${mx ? (0.08 + 0.8 * v / mx).toFixed(2) : 0})${v / mx > 0.6 ? ';color:#fff' : ''}">${v || ''}</td>`; }).join('')}</tr>`).join('')}</tbody></table></div>` : `<div class="empty">${esc(tr('لا مبيعات في المدة'))}</div>`}</div></div>`;
  s9DateBind(page, '#/branchsales', () => 'b=' + sel);
  $('#s9bb', page).onchange = e => location.hash = '#/branchsales?from=' + dt.from + '&to=' + dt.to + '&b=' + e.target.value;
  $('#s9x', page).onclick = () => exportMenu($('#s9bt', page), tr('مقارنة الفروع'));
};

/* ---------- margins ---------- */
VIEWS['#/margins'] = async (page, arg, q) => {
  if (!(has('owner', 'admin', 'finance', 'accountant') || can('reports'))) return s9Deny(page);
  const dt = s9Dates(q, 30), by = (q && q.get('t')) || 'invoice', rows = await db.rpc('sales_margin', { p_company: S.cid, p_from: dt.from, p_to: dt.to, p_by: by });
  const BY = [['invoice', 'لكل فاتورة'], ['customer', 'لكل عميل'], ['item', 'لكل صنف'], ['category', 'لكل فئة'], ['rep', 'لكل مندوب'], ['branch', 'لكل فرع']];
  const rv = rows.reduce((a, r) => a + n0(r.revenue), 0), cs = rows.reduce((a, r) => a + n0(r.cost), 0);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('هامش الربح'))}</h1><div class="muted">${esc(tr('الإيراد قبل الضريبة ناقص تكلفة المبيعات المقيدة، والمرتجعات مخصومة. الخدمات بلا تكلفة مخزون.'))}</div></div>${s9XBtn('s9x')}</div>
    ${s9Tabs('#/margins', BY, by).replace(/\?t=/g, '?from=' + dt.from + '&to=' + dt.to + '&t=')}${s9DateBar('#/margins', dt)}
    <div class="grid" style="margin-bottom:12px">${s9Kpi('الإيراد', money(rv))}${s9Kpi('التكلفة', money(cs))}${s9Kpi('الهامش', money(rv - cs), rv ? Math.round(1000 * (rv - cs) / rv) / 10 + '%' : '')}</div>
    <div class="card" id="s9mt">${tbl([{ t: BY.find(b => b[0] === by)[1].replace('لكل ', ''), h: r => esc(uN(r.name) || '—') + (r.ref ? `<div class="small muted">${esc(r.ref)}</div>` : '') }, ...(by === 'item' ? [{ t: 'الكمية', r: 1, h: r => qtyTxt(r.qty) }] : []),
      { t: 'الإيراد', r: 1, h: r => money(r.revenue) }, { t: 'التكلفة', r: 1, h: r => money(r.cost) }, { t: 'الهامش', r: 1, h: r => `<b class="${n0(r.margin) < 0 ? 'bad' : ''}">${money(r.margin)}</b>` }, { t: 'النسبة', r: 1, h: r => r.pct == null ? '—' : `<span class="${n0(r.pct) < 0 ? 'bad' : ''}">${r.pct}%</span>` }], rows, { empty: 'لا مبيعات في المدة', onRow: by === 'invoice' })}</div>`;
  s9DateBind(page, '#/margins', () => 't=' + by);
  if (by === 'invoice') bindRows(page, rows, r => location.hash = '#/sales/' + r.key);
  $('#s9x', page).onclick = () => exportMenu($('#s9mt', page), tr('هامش الربح'));
};

/* ---------- lead forms for the company's own site ---------- */
VIEWS['#/leadforms'] = async page => {
  if (!can('sales') && !can('mkt')) return s9Deny(page);
  const [rows, pls, camps, us] = await Promise.all([db.get('lead_forms', { company_id: 'eq.' + S.cid, order: 'created_at.desc' }), db.get('crm_pipelines', { company_id: 'eq.' + S.cid, active: 'eq.true' }).catch(() => []),
    db.get('marketing_campaigns', { company_id: 'eq.' + S.cid, status: 'neq.cancelled', select: 'id,name', order: 'created_at.desc' }).catch(() => []), membersNamed()]), cn = {}, un = {}; camps.forEach(c => cn[c.id] = c.name); us.forEach(u => un[u.user_id] = u.name);
  const F = { name: 'الاسم', phone: 'الجوال', email: 'البريد', org: 'الشركة أو الجهة', city: 'المدينة', message: 'الرسالة' }, base = siteBase();
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('نماذج التقاط العملاء'))}</h1><div class="muted">${esc(tr('نموذج تضعه في موقع منشأتك؛ كل طلب يصبح فرصة بموافقة التواصل التي تكتبها، والجوال المكرر يضيف متابعة لا فرصة جديدة.'))}</div></div><button class="btn pri" id="s9ln">${esc(tr('نموذج جديد'))}</button></div>
    ${tbl([{ t: 'النموذج', h: f => esc(uN(f.name)) + (f.active ? '' : ` <span class="badge">${esc(tr('موقوف'))}</span>`) }, { t: 'الحقول', h: f => f.fields.map(k => esc(tr(F[k]))).join('، ') }, { t: 'الحملة', h: f => `<span data-nt>${esc(cn[f.campaign_id] || '—')}</span>` }, { t: 'المسؤول', h: f => `<span data-nt>${esc(un[f.owner_id] || '—')}</span>` }, { t: 'الرابط', h: f => `<a dir="ltr" href="${esc(base + 'lead.html?k=' + f.key)}" target="_blank" rel="noopener">${esc(tr('فتح'))}</a>` }], rows, { empty: 'لا توجد نماذج', onRow: true })}`;
  const form = f => { const v = f || { fields: ['name', 'phone', 'email', 'org', 'message'], required: ['name', 'phone'], active: true };
    const code = f ? `<iframe src="${base}lead.html?k=${f.key}" style="width:100%;max-width:480px;height:560px;border:0" title="${esc(uT(f.title) || uN(f.name))}"></iframe>` : '';
    const d = modal(f ? uN(f.name) : tr('نموذج جديد'), `<div class="fg">${field('اسم النموذج (داخلي)', inp('name', v.name || '', 'required maxlength="80"'))}${field('العنوان للزائر', inp('title', v.title || '', 'maxlength="120"'))}${field('مقدمة', `<textarea name="intro" rows="2" maxlength="1000">${esc(v.intro || '')}</textarea>`, 'wide')}
        <div class="wide small"><b>${esc(tr('الحقول'))}</b> · ${esc(tr('إلزامي'))}</div><div class="wide">${Object.entries(F).map(([k, l]) => `<div class="row small" style="gap:14px"><label class="row" style="gap:4px"><input type="checkbox" name="f_${k}" style="width:auto" ${v.fields.includes(k) ? 'checked' : ''}>${esc(tr(l))}</label><label class="row" style="gap:4px"><input type="checkbox" name="r_${k}" style="width:auto" ${v.required.includes(k) ? 'checked' : ''}>${esc(tr('إلزامي'))}</label></div>`).join('')}</div>
        ${field('نص موافقة التواصل (تكتبه منشأتك)', `<textarea name="consent" rows="2" maxlength="1000" placeholder="${esc(tr('مثال: أوافق على تواصل المنشأة معي بشأن طلبي وعروضها'))}">${esc(v.consent_text || '')}</textarea>`, 'wide')}${field('رسالة الشكر', inp('thanks', v.thanks || '', 'maxlength="500"'))}
        ${field('الحملة التي تُنسب إليها الطلبات', `<select name="campaign">${none(v.campaign_id, tr('— بلا حملة —'))}${camps.map(c => opt(c.id, uN(c.name), v.campaign_id)).join('')}</select>`)}${field('المسؤول عن الطلبات (يصله تنبيه بكل طلب)', `<select name="owner">${none(v.owner_id, tr('كل فريق المبيعات والتسويق'))}${us.filter(u => !u.gone || u.user_id === v.owner_id).map(u => opt(u.user_id, uN(u.name), v.owner_id)).join('')}</select>`)}
        ${pls.length ? field('خط البيع', `<select name="pipeline">${none(v.pipeline_id)}${pls.map(p => opt(p.id, uN(p.name), v.pipeline_id)).join('')}</select>`) : ''}${f ? `<label class="row small" style="gap:6px"><input type="checkbox" name="active" style="width:auto" ${v.active ? 'checked' : ''}> ${esc(tr('مفعل'))}</label>` : ''}</div>
      ${f ? `<p class="small"><b>${esc(tr('للتضمين في موقعك'))}</b></p><textarea readonly rows="3" dir="ltr" style="width:100%;font-family:monospace;font-size:12px">${esc(code)}</textarea>` : ''}<p class="small muted">${esc(tr('لا يُرسل النموذج أي بيانات خارج وعد. خمسة طلبات في الساعة من الجهاز الواحد.'))}</p>`, {
      wide: true, onOk: async x => { const fields = Object.keys(F).filter(k => x['f_' + k]); await db.rpc('lead_form_save', { p_company: S.cid, p: { id: f ? f.id : null, name: x.name, title: x.title, intro: x.intro, thanks: x.thanks, consent: x.consent, fields, required: fields.filter(k => x['r_' + k]), pipeline: x.pipeline || (f && f.pipeline_id && !pls.length ? f.pipeline_id : null), campaign: x.campaign || null, owner: x.owner || null, active: f ? !!x.active : true } }); toast(tr('تم الحفظ')); route(); } }); };
  $('#s9ln', page).onclick = () => form(null);
  bindRows(page, rows, form);
};

/* ---------- the installed base ---------- */
VIEWS['#/custassets'] = async (page, arg, q) => {
  if (!can('sales')) return s9Deny(page);
  const pf = (q && q.get('p')) || '', [rows, ps, its] = await Promise.all([db.get('customer_assets', Object.assign({ company_id: 'eq.' + S.cid, order: 'created_at.desc' }, pf ? { party_id: 'eq.' + pf } : {})),
    db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.customer', select: 'id,name', order: 'name' }), db.get('items', { company_id: 'eq.' + S.cid, select: 'id,code,name,warranty_months', order: 'code' })]);
  const pm = {}; ps.forEach(p => pm[p.id] = p.name); const ST = { active: ['يعمل لدى العميل', 'ok'], removed: ['أُزيل', ''], replaced: ['استُبدل', 'wait'] };
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('أجهزة العملاء المركبة'))}</h1><div class="muted">${esc(tr('كل جهاز عند عميله: الرقم التسلسلي، الموقع، تاريخ التركيب ونهاية الضمان. يُربط بالتذاكر والزيارات الميدانية.'))}</div></div><div class="row">${s9XBtn('s9x')}${pf ? `<button class="btn" id="s9as">${esc(tr('جلب الأجهزة المباعة له'))}</button>` : ''}<button class="btn pri" id="s9an">${esc(tr('جهاز جديد'))}</button></div></div>
    <div class="row" style="margin-bottom:10px"><select id="s9ap" style="width:auto"><option value="">${esc(tr('كل العملاء'))}</option>${ps.map(p => opt(p.id, uN(p.name), pf)).join('')}</select></div>
    <div class="card" id="s9at">${tbl([{ t: 'الجهاز', h: a => esc(uN(a.name)) + (a.serial ? `<div class="small num" dir="ltr">${esc(a.serial)}</div>` : '') }, { t: 'العميل', h: a => esc(pm[a.party_id] || '') }, { t: 'التركيب', h: a => fdate(a.installed_on) },
      { t: 'الضمان حتى', h: a => a.warranty_until ? `<span class="${a.warranty_until < today() ? 'muted' : 'ok'}">${fdate(a.warranty_until)}</span>` : '—' }, { t: 'الحالة', h: a => `<span class="badge ${ST[a.status][1]}">${esc(tr(ST[a.status][0]))}</span>` }], rows, { empty: 'لا توجد أجهزة', onRow: true })}</div>`;
  $('#s9ap', page).onchange = e => location.hash = '#/custassets' + (e.target.value ? '?p=' + e.target.value : '');
  $('#s9x', page).onclick = () => exportMenu($('#s9at', page), tr('أجهزة العملاء'));
  if ($('#s9as', page)) $('#s9as', page).onclick = async e => { try { const n = await busy(e.target, () => db.rpc('cust_asset_sync', { p_company: S.cid, p_party: pf })); toast(tr('أُضيف') + ' ' + n); route(); } catch (er) { toast(er.message); } };
  const form = async a => { const v = a || { party_id: pf }; const ads = v.party_id ? await db.get('party_addresses', { party_id: 'eq.' + v.party_id, active: 'eq.true', select: 'id,label,city' }).catch(() => []) : [];
    const d = modal(a ? uN(a.name) : tr('جهاز جديد'), `<div class="fg">${field('العميل', `<select name="party" required>${ps.map(p => opt(p.id, uN(p.name), v.party_id)).join('')}</select>`)}${field('الصنف', `<select name="item">${none(v.item_id)}${its.map(i => opt(i.id, i.code + ' · ' + uN(i.name), v.item_id)).join('')}</select>`)}
        ${field('الاسم', inp('name', v.name || '', 'maxlength="160"'))}${field('الرقم التسلسلي', inp('serial', v.serial || '', 'dir="ltr" maxlength="80"'))}${field('الموقع', `<select name="address">${none(v.address_id)}${ads.map(x => opt(x.id, [x.label, x.city].filter(Boolean).join(' · '), v.address_id)).join('')}</select>`)}
        ${field('تاريخ التركيب', `<input type="date" name="installed_on" value="${esc(v.installed_on || '')}">`)}${field('الضمان حتى (فارغ = من أشهر ضمان الصنف)', `<input type="date" name="warranty_until" value="${esc(v.warranty_until || '')}">`)}
        ${a ? field('الحالة', `<select name="status">${Object.entries(ST).map(([k, l]) => opt(k, tr(l[0]), v.status)).join('')}</select>`) : ''}${field('ملاحظات', inp('note', v.note || ''), 'wide')}</div>`, {
      onOk: async f => { await db.rpc('cust_asset_save', { p_company: S.cid, p: Object.assign({ id: a ? a.id : null }, f, { party: f.party }) }); toast(tr('تم الحفظ')); route(); } });
    $('[name=party]', d).onchange = async e => { const ax = await db.get('party_addresses', { party_id: 'eq.' + e.target.value, active: 'eq.true', select: 'id,label,city' }).catch(() => []); $('[name=address]', d).innerHTML = `<option value="">—</option>` + ax.map(x => opt(x.id, [x.label, x.city].filter(Boolean).join(' · '))).join(''); }; };
  $('#s9an', page).onclick = () => form(null);
  bindRows(page, rows, form);
};

/* ---------- the day's field visits on a plain map, with a suggested route ---------- */
VIEWS['#/fieldmap'] = async (page, arg, q) => {
  if (!can('sales')) return s9Deny(page);
  const day = (q && q.get('d')) || today(), tf = (q && q.get('t')) || '', all = await db.rpc('field_map', { p_company: S.cid, p_day: day });
  const techs = [...new Map(all.filter(j => j.tech_id).map(j => [j.tech_id, j.tech])).entries()], js = all.filter(j => !tf || j.tech_id === tf);
  const pts = SLP.box(js), rt = SLP.route(js), noPlace = js.filter(j => j.lat == null);
  const COL = { scheduled: '#64748b', on_way: '#d97706', started: '#2563eb', done: '#16a34a', failed: '#c0392b', cancelled: '#94a3b8' };
  const link = j => `https://www.google.com/maps/search/?api=1&query=${j.lat},${j.lng}`;
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('خريطة الزيارات الميدانية'))}</h1><div class="muted">${esc(tr('مواقع زيارات اليوم من عناوين العملاء، ومسار مقترح من الأقرب فالأقرب. الرسم داخل وعد بلا خرائط خارجية؛ «فتح في الخرائط» يفتح الموقع في تطبيق الخرائط عندك.'))}</div></div><a class="btn" href="#/fieldjobs">${esc(tr('الخدمة الميدانية'))}</a></div>
    <div class="row" style="gap:8px;flex-wrap:wrap;margin-bottom:10px"><input type="date" id="s9md" value="${day}" aria-label="${esc(tr('اليوم'))}"><select id="s9mt" style="width:auto"><option value="">${esc(tr('كل الفنيين'))}</option>${techs.map(([id, n]) => opt(id, n, tf)).join('')}</select></div>
    <div class="grid" style="grid-template-columns:repeat(auto-fit,minmax(min(320px,100%),1fr));gap:14px;align-items:start">
      <div class="card"><svg viewBox="0 0 400 300" role="img" aria-label="${esc(tr('مواقع الزيارات'))}" style="width:100%;height:auto;background:var(--bg2,#f1f5f9);border-radius:10px">
        ${rt.length > 1 ? `<polyline fill="none" stroke="#0f766e" stroke-width="2" stroke-dasharray="5 4" points="${rt.map(j => { const p = pts.find(x => x.id === j.id); return (p.x * 400).toFixed(1) + ',' + (p.y * 300).toFixed(1); }).join(' ')}"/>` : ''}
        ${pts.map(p => `<g><circle cx="${(p.x * 400).toFixed(1)}" cy="${(p.y * 300).toFixed(1)}" r="9" fill="${COL[p.status] || '#64748b'}"/><text x="${(p.x * 400).toFixed(1)}" y="${(p.y * 300 + 4).toFixed(1)}" text-anchor="middle" font-size="10" fill="#fff">${rt.findIndex(r => r.id === p.id) + 1}</text></g>`).join('')}
        ${pts.length ? '' : `<text x="200" y="150" text-anchor="middle" font-size="13" fill="#64748b">${esc(tr('لا توجد زيارات بمواقع في هذا اليوم'))}</text>`}</svg>
        <div class="small muted">${Object.entries(COL).slice(0, 5).map(([k, c]) => `<span style="color:${c}">●</span> ${esc(tr({ scheduled: 'مجدولة', on_way: 'في الطريق', started: 'بدأت', done: 'منجزة', failed: 'متعذرة' }[k]))}`).join(' · ')}</div></div>
      <div class="card" id="s9ml">${tbl([{ t: '#', h: j => rt.findIndex(r => r.id === j.id) + 1 || '—' }, { t: 'الزيارة', h: j => `<span class="num">${esc(j.no)}</span> ${esc(uT(j.title))}<div class="small muted">${esc(uT(j.party) || '')}${j.asset ? ' · ' + esc(j.asset) + (j.serial ? ' ' + esc(j.serial) : '') : ''}</div>` },
        { t: 'الفني', h: j => esc(j.tech || '—') }, { t: 'الموعد', h: j => x5Time(j.at) }, { t: 'من السابقة', r: 1, h: j => { const r = rt.find(x => x.id === j.id); return r && r.leg ? (r.leg / 1000).toFixed(1) + ' ' + esc(tr('كم')) : '—'; } },
        { t: 'الوصول', h: j => j.checkin_at ? `${x5Time(j.checkin_at)}${j.checkin_m != null ? `<div class="small ${j.checkin_m > 500 ? 'bad' : 'muted'}">${j.checkin_m} ${esc(tr('متر'))}</div>` : ''}` : '—' },
        { t: '', h: j => j.lat != null ? `<a href="${link(j)}" target="_blank" rel="noopener noreferrer">${esc(tr('فتح في الخرائط'))}</a>` : `<span class="small muted">${esc(tr('بلا موقع'))}</span>` }], rt.concat(noPlace), { empty: 'لا توجد زيارات في هذا اليوم', page: false })}</div></div>`;
  const go = () => location.hash = '#/fieldmap?d=' + $('#s9md', page).value + ($('#s9mt', page).value ? '&t=' + $('#s9mt', page).value : ''); $('#s9md', page).onchange = go; $('#s9mt', page).onchange = go;
};

/* ---------- the intercompany inbox ---------- */
VIEWS['#/icinbox'] = async (page, arg) => {
  if (!can('purch')) return s9Deny(page);
  if (arg && arg.startsWith('cn-') && typeof icCnView === 'function') return icCnView(page, arg.slice(3));   // 0341: the sister's credit notes
  if (arg) {
    const v = await db.rpc('ic_view', { p_id: arg }), [its, acc] = await Promise.all([db.get('items', { company_id: 'eq.' + S.cid, active: 'eq.true', select: 'id,code,name', order: 'code' }), db.get('accounts', { company_id: 'eq.' + S.cid, is_header: 'eq.false', type: 'eq.exp', select: 'code,name', order: 'code' }).catch(() => [])]);
    const whf = await whField(null, 'يُستلم في مستودع'), pend = v.status === 'pending';
    page.innerHTML = `<div class="head"><div><a href="#/icinbox" class="small back">${esc(tr('الوارد من شركات المجموعة'))}</a><h1>${esc(v.seller)} · <span class="num">${esc(v.src_no)}</span></h1><div class="muted">${fdate(v.src_date)} · ${money(v.total)}${v.src_void ? ` · <b class="bad">${esc(tr('ألغتها الشركة البائعة: اعكس فاتورتك يدويا'))}</b>` : ''}</div></div>
        ${v.bill_id ? `<a class="btn" href="#/purchases/${v.bill_id}">${esc(tr('فاتورة المورد'))}</a>` : ''}</div>
      ${!v.supplier ? `<div class="err">${esc(tr('عرّف المنشأة البائعة موردا مرتبطا بها (شركات المجموعة) أولا'))}</div>` : ''}
      <form id="s9if" class="card"><div class="tw"><table class="lines"><thead><tr><th>${esc(tr('بند البائع'))}</th><th>${esc(tr('الكمية'))}</th><th>${esc(tr('السعر'))}</th><th>${esc(tr('الضريبة'))}</th><th>${esc(tr('عندنا'))}</th></tr></thead><tbody>
        ${v.lines.map(l => `<tr><td>${esc(uN(l.name) || '')}<div class="small muted num">${esc(l.code || '')}</div></td><td class="num">${qtyTxt(l.qty)}</td><td class="num">${moneyP(l.price)}</td><td class="num">${n0(l.rate)}%</td>
          <td>${pend ? `<select name="m_${l.line}"><option value="">—</option><optgroup label="${esc(tr('الأصناف'))}">${its.map(i => opt('i:' + i.id, i.code + ' · ' + uN(i.name), l.match ? 'i:' + l.match : '')).join('')}</optgroup><optgroup label="${esc(tr('حسابات المصروفات'))}">${acc.map(a => opt('a:' + a.code, a.code + ' · ' + uN(a.name))).join('')}</optgroup></select>` : ''}</td></tr>`).join('')}</tbody></table></div>
        ${pend ? `<div class="fg">${whf}${field('تاريخ فاتورة المورد', `<input type="date" name="date" value="${v.src_date}" min="${v.src_date}" max="${today()}">`)}</div><div id="s9ie"></div>
          <div class="row" style="gap:8px"><button class="btn pri" id="s9ib">${esc(tr('إنشاء فاتورة المورد'))}</button><button type="button" class="btn danger" id="s9ir">${esc(tr('رفض'))}</button></div>` : `<p>${badge(v.status)} ${esc(uN(v.reason) || '')}</p>`}</form>`;
    if (!pend) return;
    $('#s9if', page).onsubmit = async e => { e.preventDefault(); const f = formData(e.target), map = {};
      v.lines.forEach(l => { const x = f['m_' + l.line]; if (x) map[l.line] = x.startsWith('i:') ? { item: x.slice(2) } : { account: x.slice(2) }; });
      try { await busy($('#s9ib', page), async () => { const id = await db.rpc('ic_bill_make', { p_id: arg, p: { map, warehouse: blank(f.warehouse), date: f.date } }); toast(tr('رُحّلت فاتورة المورد')); location.hash = '#/purchases/' + id; }); } catch (er) { showErr($('#s9ie', page), er); } };
    $('#s9ir', page).onclick = () => modal(tr('رفض'), field('السبب', '<textarea name="r" rows="2" required></textarea>'), { ok: 'رفض', onOk: async f => { await db.rpc('ic_reject', { p_id: arg, p_reason: f.r }); route(); } });
    return;
  }
  const rows = await db.get('ic_docs', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 500 }), cos = await db.rpc('group_sisters', { p_company: S.cid }).catch(() => []);
  const cm = {}; cos.forEach(c => cm[c.id] = c.name);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('الوارد من شركات المجموعة'))}</h1><div class="muted">${esc(tr('فاتورة الشقيقة تصل هنا، فتطابق أصنافها وتصبح فاتورة مورد بسعرها وضريبتها بضغطة.'))}</div></div></div>
    ${tbl([{ t: 'البائع', h: d => esc(cm[d.src_company] || '') }, { t: 'رقم فاتورته', h: d => `<span class="num">${esc(d.src_no)}</span>` }, { t: 'التاريخ', h: d => fdate(d.src_date) }, { t: 'الإجمالي', r: 1, h: d => money(d.total) },
      { t: 'الحالة', h: d => `${badge(d.status)}${d.src_void ? ` <span class="badge bad">${esc(tr('ألغاها البائع'))}</span>` : ''}` }], rows, { empty: 'لا يوجد وارد', onRow: true })}`;
  bindRows(page, rows, d => location.hash = '#/icinbox/' + d.id);
  if (typeof icCnList === 'function') await icCnList(page);
};
