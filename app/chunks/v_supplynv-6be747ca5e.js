void 'v';   // not strict, as inside the page
'use strict';
/* ===== 0321: screens of the supply chain group A, loaded on their first visit: seasons, forecast accuracy, safety stock, the master
   production schedule, sales and operations planning, distribution planning, transfer requests, purchasing for sales orders,
   shipment files and goods in transit, and the settings of this group. ===== */
const snvDeny = page => { page.innerHTML = `<div class="err">${esc(tr('غير مصرح'))}</div>`; };
const snvMon = (iso, k) => { const d = new Date((iso || today()).slice(0, 7) + '-01T12:00:00Z'); d.setUTCMonth(d.getUTCMonth() + (k || 0)); return d.toISOString().slice(0, 7); };
const snvKpi = (t, v, sub, cls) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><b class="num ${cls || ''}">${v}</b>${sub ? `<div class="small muted">${sub}</div>` : ''}</div>`;
const snvPct = v => v == null ? '—' : `<span class="num">${+v}%</span>`;
const snvXBtn = () => `<button type="button" class="btn" id="snvx">${esc(tr('تصدير وطباعة'))}</button>`;
const snvX = (page, sel, name) => { const b = $('#snvx', page); if (b) b.onclick = () => exportMenu($(sel, page), tr(name)); };
const SNV_SK = { ramadan: 'رمضان', eid_fitr: 'عيد الفطر', eid_adha: 'عيد الأضحى', school: 'العودة للمدارس', national: 'اليوم الوطني ويوم التأسيس', custom: 'موسم خاص' };
const SNV_ST = { booked: 'محجوزة', shipped: 'شُحنت', arrived: 'وصلت الميناء', docs: 'استُلمت الوثائق الأصلية', declared: 'قُدّم البيان الجمركي', inspection: 'الفحص والمعاينة', duties: 'سُددت الرسوم', released: 'فُسحت', delivered: 'استُلمت في المستودع', closed: 'مقفلة', cancelled: 'ملغاة' };
const SNV_STAGES = ['booked', 'shipped', 'arrived', 'docs', 'declared', 'inspection', 'duties', 'released', 'delivered', 'closed'];
const SNV_DK = { ci: 'الفاتورة التجارية', pl: 'قائمة التعبئة', bl: 'بوليصة الشحن', coo: 'شهادة المنشأ', saber: 'شهادة المطابقة (سابر)', ins: 'وثيقة التأمين', decl: 'البيان الجمركي', other: 'أخرى' };
const SNV_DS = { missing: ['لم يصل', 'wait'], received: ['مستلم', 'ok'], submitted: ['قُدّم', 'info'], na: ['غير مطلوب', ''] };
const SNV_MPS = { draft: ['مسودة', ''], submitted: ['بانتظار الاعتماد', 'wait'], approved: ['معتمدة', 'ok'], released: ['أُطلقت للإنتاج', 'info'], closed: ['مقفلة', ''], rejected: ['مرفوضة', 'bad'], cancelled: ['ملغاة', ''] };
const SNV_TRQ = { submitted: ['بانتظار الاعتماد', 'wait'], approved: ['اعتُمد وحُوّل', 'ok'], rejected: ['مرفوض', 'bad'], cancelled: ['ملغى', ''] };
const snvB = (m, k) => bdg((m[k] || [k])[0], (m[k] || [])[1]);
const snvSups = () => db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.supplier', select: 'id,name', order: 'name' });

/* ---------- seasons ---------- */
VIEWS['#/seasons'] = async (page, arg, q) => {
  if (!(can('stock') || can('purch'))) return snvDeny(page);
  const mo = (q && q.get('m')) || snvMon(today(), 1);
  const [ss, sf] = await Promise.all([db.get('supply_seasons', { company_id: 'eq.' + S.cid, order: 'starts.desc' }), db.rpc('season_forecast', { p_company: S.cid, p_month: mo + '-01', p_hist: 24 })]);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('مواسم الطلب'))}</h1><div class="muted">${esc(tr('رمضان والعيدان والعودة للمدارس ومواسمك الخاصة بتواريخها في كل سنة. يقارن النظام بيع كل صنف في أيام الموسم بأيامه العادية، ويحسب الشهر القادم بأيامه الموسمية بدل التوقع الخطي.'))}</div></div>
      <div class="row">${snvXBtn()}<button class="btn" id="snvhj">${esc(tr('إضافة رمضان والعيدين من تقويم أم القرى'))}</button><button class="btn pri" id="snvsn">+ ${esc(tr('موسم'))}</button></div></div>
    <div class="card"><h2>${esc(tr('المواسم'))}</h2>${tbl([{ t: 'الموسم', h: s => `<b data-nt>${esc(s.name)}</b> <span class="small muted">${esc(tr(SNV_SK[s.kind] || ''))}</span>${s.active ? '' : ' ' + bdg('موقوف')}` }, { t: 'من', h: s => fdate(s.starts) }, { t: 'إلى', h: s => fdate(s.ends) },
      { t: 'التغيير المتوقع', r: 1, h: s => s.factor == null ? '—' : snvPct(s.factor) }, { t: '', h: s => `<button type="button" class="btn sm" data-snse="${s.id}">${esc(tr('تعديل'))}</button>` }], ss, { empty: 'لا توجد مواسم بعد: أضف رمضان والعيدين من التقويم أو موسما خاصا' })}
      <p class="small muted">${esc(tr('تواريخ رمضان والعيدين محسوبة من تقويم أم القرى في جهازك، وقد تختلف يوما حسب رؤية الهلال: راجعها. «التغيير المتوقع» يُستعمل للصنف الذي ليس له تاريخ في مثل هذا الموسم.'))}</p></div>
    <div class="card" id="snvsf"><div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:8px"><h2 style="margin:0">${esc(tr('توقع الشهر بالمواسم'))}</h2>
      <form id="snvmf" class="row" style="gap:6px">${field('الشهر', `<input type="month" name="m" value="${esc(mo)}" min="${snvMon(today())}" max="${snvMon(today(), 12)}">`)}<button class="btn">${esc(tr('عرض'))}</button></form></div>
      <div class="row small" style="gap:12px;flex-wrap:wrap;margin:6px 0">${Object.entries(sf.kinds || {}).map(([k, v]) => `<span>${esc(tr(SNV_SK[k] || k))}: ${v.idx == null ? '—' : `<b class="num">×${+v.idx}</b>`} <span class="muted">(${esc(tr('أيام'))} <span class="num">${v.days}</span>)</span></span>`).join('') || `<span class="muted">${esc(tr('لا يوجد تاريخ بيع داخل المواسم بعد'))}</span>`}
        ${sf.seasons.length ? `<span>${esc(tr('مواسم هذا الشهر'))}: ${sf.seasons.map(s => `<b data-nt>${esc(s.name)}</b> ${fdate(s.starts)}–${fdate(s.ends)}`).join(' · ')}</span>` : `<span class="muted">${esc(tr('لا موسم في هذا الشهر'))}</span>`}</div>
      ${tbl([{ t: '', h: r => `<input type="checkbox" data-snsc="${r.item}" ${+r.season !== +r.flat ? 'checked' : ''} aria-label="${esc(tr('اختيار'))}">` }, { t: 'الصنف', h: r => `<span class="num">${esc(r.code)}</span> <span data-nt>${esc(r.name)}</span>` },
        { t: 'اليوم العادي', r: 1, h: r => `<span class="num">${+r.base}</span>` }, { t: 'مؤشر الموسم', h: r => r.idx ? Object.entries(r.idx).map(([k, v]) => `${esc(tr(SNV_SK[k] || k))} <b class="num">×${+v}</b>`).join(' · ') : '—' },
        { t: 'بلا مواسم', r: 1, h: r => `<span class="num">${+r.flat}</span>` }, { t: 'بالمواسم', r: 1, h: r => `<b class="num">${+r.season}</b> <span class="small muted">${esc(uN(r.unit) || '')}</span>` },
        { t: 'المعتمد للشهر', r: 1, h: r => r.plan == null ? '—' : `<span class="num">${+r.plan}</span> <span class="small muted" data-nt>${esc(r.reason || '')}</span>` }], sf.rows, { empty: 'لا توجد أصناف لها حركة بيع' })}
      ${sf.rows.length ? `<button type="button" class="btn pri" id="snvap" style="margin-top:8px">${esc(tr('اعتماد المحدد كتوقع للشهر'))}</button>` : ''}
      <p class="small muted">${esc(tr('بالمواسم = متوسط اليوم العادي × أيام الشهر، وكل يوم موسمي × مؤشر موسمه من تاريخ الصنف (7 أيام على الأقل)، وإلا التغيير المتوقع للموسم. الاعتماد يكتبه في «توقع الطلب» مع السبب.'))}</p></div>`;
  snvX(page, '#snvsf', 'توقع الشهر بالمواسم');
  $('#snvmf', page).onsubmit = ev => { ev.preventDefault(); location.hash = '#/seasons?m=' + formData(ev.target).m; };
  const form = s => modal(tr(s ? 'تعديل الموسم' : 'موسم جديد'), `<div class="fg">${field('النوع', `<select name="kind">${Object.entries(SNV_SK).map(([k, t]) => opt(k, tr(t), (s || {}).kind || 'custom')).join('')}</select>`)}${field('الاسم', inp('name', (s || {}).name || '', 'required maxlength="120"'))}
      ${field('من', `<input type="date" name="starts" value="${esc((s || {}).starts || '')}" required>`)}${field('إلى', `<input type="date" name="ends" value="${esc((s || {}).ends || '')}" required>`)}
      ${field('التغيير المتوقع % (للأصناف بلا تاريخ)', inp('factor', (s || {}).factor ?? '', 'type="number" min="-95" max="500" step="1"'))}${s ? `<label class="row small" style="gap:6px"><input type="checkbox" name="active" style="width:auto" ${s.active ? 'checked' : ''}> ${esc(tr('مستعمل'))}</label>` : ''}</div>`,
    { onOk: async f => { await db.rpc('season_save', { p_company: S.cid, p_doc: Object.assign({}, f, { id: s ? s.id : null, active: s ? !!f.active : true }) }); toast(tr('تم الحفظ')); route(); } });
  $('#snvsn', page).onclick = () => form(null);
  $$('[data-snse]', page).forEach(b => b.onclick = () => form(ss.find(s => s.id === b.dataset.snse)));
  $('#snvhj', page).onclick = async () => { const y = new Date().getUTCFullYear(), list = SCM.seasons((y - 3) + '-01-01', (y + 2) + '-12-31');
    if (!list) return toast(tr('متصفحك لا يدعم تقويم أم القرى: أضف المواسم يدويا'));
    try { const n = await db.rpc('season_bulk', { p_company: S.cid, p_rows: list }); toast(tr('أُضيفت المواسم') + ': ' + n); route(); } catch (e) { toast(e.message); } };
  const ap = $('#snvap', page); if (ap) ap.onclick = () => { const pick = sf.rows.filter(r => { const c = $(`[data-snsc="${r.item}"]`, page); return c && c.checked; });
    if (!pick.length) return toast(tr('حدد صنفا واحدا على الأقل'));
    modal(tr('اعتماد كتوقع للشهر'), `<p>${esc(tr('عدد الأصناف'))}: <b class="num">${pick.length}</b> · ${esc(tr('الشهر'))} <span class="num">${esc(mo)}</span></p>${field('السبب', inp('r', tr('موسم') + ' ' + sf.seasons.map(s => s.name).join('، '), 'required maxlength="300"'), 'wide')}`,
      { onOk: async f => { await db.rpc('season_apply', { p_company: S.cid, p_month: mo + '-01', p_rows: pick.map(r => ({ item: r.item, qty: r.season })), p_reason: f.r }); toast(tr('تم الحفظ')); route(); } }); };
};

/* ---------- forecast accuracy ---------- */
VIEWS['#/fcacc'] = async (page, arg, q) => {
  if (!(can('stock') || can('purch'))) return snvDeny(page);
  const k = +((q && q.get('m')) || 6), a = await db.rpc('forecast_accuracy', { p_company: S.cid, p_months: k }), t = a.total || {};
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('دقة توقع الطلب'))}</h1><div class="muted">${esc(tr('يُحفظ توقع كل شهر قبل بدايته (تلقائيا مرة في الشهر، أو بالزر)، ثم يقارَن بما خرج فعلا: الخطأ الموزون والانحياز، وهل حسّنت تعديلات المخطِّط التوقع المحسوب.'))}</div></div>
      <div class="row"><form id="snvaf" class="row" style="gap:6px">${field('الأشهر', `<select name="m">${[3, 6, 12, 24].map(n => opt(n, n, k)).join('')}</select>`)}<button class="btn">${esc(tr('عرض'))}</button></form>${snvXBtn()}<button class="btn pri" id="snvfz">${esc(tr('حفظ توقع الشهر الآن'))}</button></div></div>
    <div class="grid" style="margin-bottom:12px">${snvKpi('الخطأ الموزون', snvPct(t.wape), esc(tr('كلما قل كان أدق')))}${snvKpi('الانحياز', snvPct(t.bias), esc(tr('موجب = توقع أكثر من الفعلي')), t.bias > 10 || t.bias < -10 ? 'bad' : '')}
      ${snvKpi('خطأ التوقع المحسوب', snvPct(t.wape_calc), esc(tr('قبل تعديلات المخطِّط')))}${snvKpi('المحفوظ للشهر الحالي والقادم', `<span class="num">${(a.kept || {}).this || 0} / ${(a.kept || {}).next || 0}</span>`, (a.kept || {}).at ? fdate((a.kept || {}).at) : '')}</div>
    <div id="snvat"><div class="card"><h2>${esc(tr('حسب الشهر'))}</h2>${tbl([{ t: 'الشهر', h: m => `<span class="num">${esc(m.month)}</span>` }, { t: 'الفعلي', r: 1, h: m => `<span class="num">${+m.act}</span>` }, { t: 'المتوقع', r: 1, h: m => `<span class="num">${+m.fc}</span>` },
      { t: 'الخطأ الموزون', r: 1, h: m => snvPct(m.wape) }, { t: 'خطأ المحسوب', r: 1, h: m => snvPct(m.wape_calc) }, { t: 'الانحياز', r: 1, h: m => snvPct(m.bias) }, { t: 'الأصناف', r: 1, h: m => `<span class="num">${m.n}</span>` }], a.months, { empty: 'لا توجد أشهر محفوظة انتهت بعد', search: false })}</div>
    <div class="card"><h2>${esc(tr('حسب الصنف (الأكبر خطأ أولا)'))}</h2>${tbl([{ t: 'الصنف', h: r => `<span class="num">${esc(r.code)}</span> <span data-nt>${esc(r.name)}</span>${r.manual ? ' ' + bdg('معدّل', 'info') : ''}` }, { t: 'الفعلي', r: 1, h: r => `<span class="num">${+r.act}</span>` },
      { t: 'المتوقع', r: 1, h: r => `<span class="num">${+r.fc}</span>` }, { t: 'الخطأ الموزون', r: 1, h: r => snvPct(r.wape) }, { t: 'الانحياز', r: 1, h: r => snvPct(r.bias) }], a.items, { empty: 'لا توجد بيانات' })}</div></div>`;
  snvX(page, '#snvat', 'دقة توقع الطلب');
  $('#snvaf', page).onsubmit = ev => { ev.preventDefault(); location.hash = '#/fcacc?m=' + formData(ev.target).m; };
  $('#snvfz', page).onclick = async e => { try { const n = await busy(e.target, () => db.rpc('forecast_freeze', { p_company: S.cid })); toast(tr('حُفظ التوقع') + ': ' + n); route(); } catch (er) { toast(er.message); } };
};

/* ---------- safety stock ---------- */
VIEWS['#/safetystock'] = async (page, arg, q) => {
  if (!(can('stock') || can('purch'))) return snvDeny(page);
  const st = await db.rpc('scm_settings_get', { p_company: S.cid }), lv = { A: +((q && q.get('a')) || st.ss_a), B: +((q && q.get('b')) || st.ss_b), C: +((q && q.get('c')) || st.ss_c) };
  const r = await db.rpc('safety_calc', { p_company: S.cid, p_months: 12, p_levels: Object.assign({ N: lv.C }, lv) }), rows = r.rows;
  const LS = { supplier: 'مهلة المورد', history: 'من الاستلامات السابقة', default: 'المهلة الافتراضية' };
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('مخزون الأمان وحد إعادة الطلب'))}</h1><div class="muted">${esc(tr('مخزون الأمان من تذبذب الطلب الشهري ومهلة التوريد وتذبذبها، بمستوى خدمة لكل فئة قيمة. حد إعادة الطلب = الطلب خلال مهلة التوريد + مخزون الأمان.'))}</div></div>
      <div class="row">${snvXBtn()}</div></div>
    <form id="snvlf" class="card row" style="gap:8px;flex-wrap:wrap">${['A', 'B', 'C'].map(c => field(tr('مستوى الخدمة للفئة') + ' ' + c, `<select name="${c.toLowerCase()}">${SCM.LEVELS.map(l => opt(l, l + '%', lv[c])).join('')}</select>`)).join('')}<button class="btn">${esc(tr('احسب'))}</button></form>
    <div class="card" id="snvss">${tbl([{ t: '', h: x => `<input type="checkbox" data-snss="${x.item}" ${+x.rop !== +x.cur_rop ? 'checked' : ''} aria-label="${esc(tr('اختيار'))}">` }, { t: 'الصنف', h: x => `<span class="num">${esc(x.code)}</span> <span data-nt>${esc(x.name)}</span> <span class="badge">${esc(x.abc)}</span>` },
      { t: 'متوسط الشهر', r: 1, h: x => `<span class="num">${+x.avg}</span>` }, { t: 'التذبذب', r: 1, h: x => x.cv == null ? '—' : snvPct(x.cv) }, { t: 'مهلة التوريد (يوم)', r: 1, h: x => `<span class="num">${+x.lead}</span>${+x.lead_sd ? ` ± <span class="num">${+x.lead_sd}</span>` : ''}<div class="small muted">${esc(tr(LS[x.lead_src]))}</div>` },
      { t: 'مستوى الخدمة', r: 1, h: x => snvPct(x.level) }, { t: 'مخزون الأمان', r: 1, h: x => `<b class="num">${+x.ss}</b>${x.cur_ss != null ? `<div class="small muted">${esc(tr('الحالي'))} <span class="num">${+x.cur_ss}</span></div>` : ''}` },
      { t: 'حد إعادة الطلب', r: 1, h: x => `<b class="num">${+x.rop}</b><div class="small muted">${esc(tr('الحالي'))} <span class="num">${+(x.cur_rop || 0)}</span></div>` }], rows, { empty: 'لا توجد أصناف لها حركة بيع' })}
      ${rows.length && can('stock') ? `<button type="button" class="btn pri" id="snvsa" style="margin-top:8px">${esc(tr('اعتماد المحدد على الأصناف'))}</button>` : ''}
      <p class="small muted">${esc(tr('مخزون الأمان = z × √(مهلة التوريد × تباين الطلب اليومي + مربع الطلب اليومي × تباين المهلة). المهلة من المورد المفضل للصنف، وإلا من أوامر الشراء واستلامها في آخر 18 شهرا، وإلا الافتراضية في الإعدادات.'))}</p></div>`;
  snvX(page, '#snvss', 'مخزون الأمان');
  $('#snvlf', page).onsubmit = ev => { ev.preventDefault(); const f = formData(ev.target); location.hash = `#/safetystock?a=${f.a}&b=${f.b}&c=${f.c}`; };
  const b = $('#snvsa', page); if (b) b.onclick = () => { const pick = rows.filter(x => { const c = $(`[data-snss="${x.item}"]`, page); return c && c.checked; });
    if (!pick.length) return toast(tr('حدد صنفا واحدا على الأقل'));
    modal(tr('اعتماد مخزون الأمان'), `<p>${esc(tr('يُكتب مخزون الأمان وحد إعادة الطلب على الأصناف المحددة'))}: <b class="num">${pick.length}</b></p>${field('السبب', inp('r', tr('حساب مخزون الأمان'), 'required maxlength="300"'), 'wide')}`,
      { onOk: async f => { await db.rpc('safety_apply', { p_company: S.cid, p_rows: pick.map(x => ({ item: x.item, safety: x.ss, reorder: x.rop, lead: x.lead, level: x.level })), p_reason: f.r }); toast(tr('تم الحفظ')); route(); } }); };
};

/* ---------- master production schedule ---------- */
VIEWS['#/mps'] = async (page, arg) => {
  if (!(can('stock') || can('purch'))) return snvDeny(page);
  if (arg === 'new') return snvMpsNew(page);
  if (arg) return snvMpsView(page, arg);
  const ps = await db.get('mps_plans', { company_id: 'eq.' + S.cid, order: 'from_month.desc,no.desc' });
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('خطة الإنتاج الرئيسية'))}</h1><div class="muted">${esc(tr('كم ننتج من كل صنف مصنّع في كل شهر، من التوقع وأوامر البيع والرصيد ومخزون الأمان. تُعتمد ثم تُطلق أوامر إنتاج مخططة تبني عليها خطة المواد.'))}</div></div>
      <div class="row">${can('stock') ? `<a class="btn pri" href="#/mps/new">+ ${esc(tr('خطة جديدة'))}</a>` : ''}</div></div>
    <div class="card">${tbl([{ t: 'الرقم', h: p => `<span class="num">${esc(p.no)}</span>` }, { t: 'العنوان', h: p => `<span data-nt>${esc(p.title)}</span>` }, { t: 'من شهر', h: p => `<span class="num">${esc(p.from_month.slice(0, 7))}</span>` }, { t: 'الأشهر', r: 1, h: p => `<span class="num">${p.months}</span>` },
      { t: 'الحالة', h: p => snvB(SNV_MPS, p.status) }, { t: 'أعدّها', h: p => `<span data-nt>${esc(p.created_by_name || '')}</span>` }], ps, { empty: 'لا توجد خطط بعد', onRow: true })}</div>`;
  bindRows(page, ps, p => location.hash = '#/mps/' + p.id);
};
async function snvMpsNew(page) {
  if (!can('stock')) return snvDeny(page);
  page.innerHTML = `<div class="head"><div><a href="#/mps" class="small back">${esc(tr('خطة الإنتاج الرئيسية'))}</a><h1>${esc(tr('خطة جديدة'))}</h1></div></div>
    <form id="snvmn" class="card"><div class="fg">${field('العنوان', inp('title', '', 'required maxlength="160"'))}${field('من شهر', `<input type="month" name="from" value="${snvMon(today(), 1)}" min="${snvMon(today())}" required>`)}${field('عدد الأشهر', `<select name="months">${[1, 2, 3, 4, 6, 12].map(n => opt(n, n, 3)).join('')}</select>`)}
      ${field('ملاحظة', inp('note', '', 'maxlength="1000"'), 'wide')}</div><button class="btn">${esc(tr('اقتراح الكميات'))}</button></form><div id="snvmg"></div>`;
  $('#snvmn', page).onsubmit = async ev => { ev.preventDefault(); const f = formData(ev.target);
    const sg = await db.rpc('mps_suggest', { p_company: S.cid, p_from: f.from + '-01', p_months: +f.months }), items = [], months = [];
    sg.forEach(x => { if (!items.find(i => i.item === x.item)) items.push(x); if (!months.includes(x.month)) months.push(x.month); });
    const g = $('#snvmg', page);
    if (!items.length) { g.innerHTML = `<div class="note">${esc(tr('لا توجد أصناف مصنّعة: عرّف مكوّنات الصنف أولا من «التصنيع وخطة المواد».'))}</div>`; return; }
    g.innerHTML = `<div class="card"><div class="tw"><table><thead><tr><th>${esc(tr('الصنف'))}</th>${months.map(m => `<th class="r num">${esc(m)}</th>`).join('')}</tr></thead><tbody>
      ${items.map(i => `<tr><td><span class="num">${esc(i.code)}</span> <span data-nt>${esc(i.name)}</span></td>${months.map(m => { const x = sg.find(z => z.item === i.item && z.month === m) || {}; return `<td class="r"><input type="number" min="0" step="0.001" value="${+x.qty || 0}" data-mi="${i.item}" data-mm="${m}" style="width:90px" aria-label="${esc(uN(i.name) + ' ' + m)}"><div class="small muted">${esc(tr('الطلب'))} <span class="num">${+x.need || 0}</span></div></td>`; }).join('')}</tr>`).join('')}</tbody></table></div>
      <p class="small muted">${esc(tr('المقترح = طلب الشهر (المعتمد للشهر وإلا المتوقع) + أوامر البيع المفتوحة في الشهر الأول − الرصيد فوق مخزون الأمان − ما هو مخطط أو قيد الإنتاج.'))}</p><button type="button" class="btn pri" id="snvms">${esc(tr('حفظ الخطة'))}</button></div>`;
    $('#snvms', g).onclick = async e => { try { const id = await busy(e.target, () => db.rpc('mps_save', { p_company: S.cid, p_doc: { title: f.title, from: f.from + '-01', months: +f.months, note: f.note,
      lines: $$('[data-mi]', g).map(x => ({ item: x.dataset.mi, month: x.dataset.mm, qty: +x.value || 0 })).filter(x => x.qty > 0) } })); toast(tr('تم الحفظ')); location.hash = '#/mps/' + id; } catch (er) { toast(er.message); } };
  };
}
async function snvMpsView(page, id) {
  const p = await db.rpc('mps_view', { p_id: id }), mine = p.created_by === (S.session && S.session.user && S.session.user.id);
  const act = (a, need) => async () => { let note = null; if (need) { note = prompt(tr('السبب')); if (note === null) return; }
    try { const r = await db.rpc('mps_act', { p_id: id, p_action: a, p_note: note }); toast(a === 'release' ? tr('أُنشئت أوامر الإنتاج المخططة') + ': ' + r.orders : tr('تم')); route(); } catch (e) { toast(e.message); } };
  const mgr = has('owner', 'admin', 'finance') || can('stockadj');
  page.innerHTML = `<div class="head"><div><a href="#/mps" class="small back">${esc(tr('خطة الإنتاج الرئيسية'))}</a><h1><span class="num">${esc(p.no)}</span> <span data-nt>${esc(p.title)}</span> ${snvB(SNV_MPS, p.status)}</h1>
      <div class="muted">${esc(tr('من شهر'))} <span class="num">${esc(p.from_month.slice(0, 7))}</span> · <span class="num">${p.months}</span> ${esc(tr('أشهر'))} · ${esc(tr('أعدّها'))} <span data-nt>${esc(p.created_by_name || '')}</span>${p.approved_by_name ? ` · ${esc(tr(p.status === 'rejected' ? 'رفضها' : 'اعتمدها'))} <span data-nt>${esc(p.approved_by_name)}</span> ${fdate(p.approved_at)}` : ''}${p.decide_note ? ` · <span data-nt>${esc(p.decide_note)}</span>` : ''}</div></div>
      <div class="row" id="snvma">${snvXBtn()}</div></div>
    <div class="card" id="snvml">${tbl([{ t: 'الشهر', h: l => `<span class="num">${esc(l.month)}</span>` }, { t: 'الصنف', h: l => `<span class="num">${esc(l.code)}</span> <span data-nt>${esc(l.name)}</span>` }, { t: 'المخطط', r: 1, h: l => `<b class="num">${+l.qty}</b> <span class="small muted">${esc(uN(l.unit) || '')}</span>` },
      { t: 'أمر الإنتاج', h: l => l.mo ? `<a class="num" href="#/mfg">${esc(l.mo_no)}</a> <span class="small muted">${esc(l.mo_status)}</span>` : '—' }, { t: 'المنتج', r: 1, h: l => `<span class="num">${+l.done}</span>` }], p.lines, { search: false })}
      ${p.note ? `<p class="small" data-nt>${esc(p.note)}</p>` : ''}</div>`;
  snvX(page, '#snvml', p.no);
  const bar = $('#snvma', page), add = (t, fn, cls) => { const b = document.createElement('button'); b.className = 'btn ' + (cls || ''); b.textContent = tr(t); b.onclick = fn; bar.appendChild(b); };
  if (can('stock')) {
    if (['draft', 'rejected'].includes(p.status)) { add('إرسال للاعتماد', act('submit'), 'pri'); add('إلغاء', act('cancel', true)); }
    if (p.status === 'submitted' && mgr && (!mine || has('owner'))) { add('اعتماد', act('approve'), 'pri'); add('رفض', act('reject', true)); }
    if (p.status === 'approved') add('إطلاق أوامر الإنتاج المخططة', act('release'), 'pri');
    if (['approved', 'released'].includes(p.status)) add('إقفال الخطة', act('close'));
  }
}

/* ---------- sales and operations planning ---------- */
VIEWS['#/sop'] = async (page, arg) => {
  if (!(can('stock') || can('purch') || can('sales') || has('owner', 'admin', 'finance'))) return snvDeny(page);
  if (arg) return snvSopView(page, arg);
  const cs = await db.get('sop_cycles', { company_id: 'eq.' + S.cid, order: 'month.desc', select: 'id,no,month,status,signs,approved_by_name,approved_at' });
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('تخطيط المبيعات والعمليات الشهري'))}</h1><div class="muted">${esc(tr('اجتماع شهري يجمع المبيعات والعمليات والمالية على نسخة واحدة: الطلب المتوقع وقيمته، وخطة الإنتاج المعتمدة، والمشتريات المستحقة، والمخزون. توقّعها الأطراف الثلاثة ويعتمدها المالك أو الإدارة.'))}</div></div>
      <div class="row">${can('stock') || can('purch') ? `<button class="btn pri" id="snvsp">+ ${esc(tr('دورة شهر'))}</button>` : ''}</div></div>
    <div class="card">${tbl([{ t: 'الرقم', h: c => `<span class="num">${esc(c.no)}</span>` }, { t: 'الشهر', h: c => `<span class="num">${esc(c.month.slice(0, 7))}</span>` },
      { t: 'التوقيعات', h: c => ['sales', 'ops', 'finance'].map(k => bdg({ sales: 'المبيعات', ops: 'العمليات', finance: 'المالية' }[k], (c.signs || {})[k] ? 'ok' : '')).join(' ') },
      { t: 'الحالة', h: c => bdg({ draft: 'مسودة', approved: 'معتمدة', cancelled: 'ملغاة' }[c.status], c.status === 'approved' ? 'ok' : '') }], cs, { empty: 'لا توجد دورات بعد', onRow: true })}</div>`;
  bindRows(page, cs, c => location.hash = '#/sop/' + c.id);
  const n = $('#snvsp', page); if (n) n.onclick = () => modal(tr('دورة شهر'), field('الشهر', `<select name="m">${[0, 1].map(k => opt(snvMon(today(), k), snvMon(today(), k), snvMon(today(), 1))).join('')}</select>`),
    { onOk: async f => { const id = await db.rpc('sop_save', { p_company: S.cid, p_doc: { month: f.m + '-01' } }); location.hash = '#/sop/' + id; } });
};
async function snvSopView(page, id) {
  const [[c]] = await Promise.all([db.get('sop_cycles', { id: 'eq.' + id })]); if (!c) throw new Error(tr('الدورة غير موجودة'));
  const fg = c.figures || {}, t = fg.total || {}, draft = c.status === 'draft', ed = draft && (can('stock') || can('purch')), sg = c.signs || {};
  const SG = { sales: ['المبيعات', can('sales')], ops: ['العمليات', can('stock') || can('purch')], finance: ['المالية', has('owner', 'admin', 'finance')] };
  page.innerHTML = `<div class="head"><div><a href="#/sop" class="small back">${esc(tr('تخطيط المبيعات والعمليات الشهري'))}</a><h1><span class="num">${esc(c.no)}</span> · <span class="num">${esc(c.month.slice(0, 7))}</span> ${c.status === 'approved' ? bdg('معتمدة', 'ok') : c.status === 'cancelled' ? bdg('ملغاة') : bdg('مسودة')}</h1>
      <div class="muted">${esc(tr('الأرقام كما كانت في'))} ${fdate(c.figures_at)}${c.approved_by_name ? ` · ${esc(tr('اعتمدها'))} <span data-nt>${esc(c.approved_by_name)}</span> ${fdate(c.approved_at)}` : ''}</div></div>
      <div class="row" id="snvsb"><button class="btn" id="snvsr">${esc(tr('طباعة'))}</button></div></div>
    <div id="snvsd"><div class="grid" style="margin-bottom:12px">${snvKpi('الطلب المتوقع (كمية)', `<span class="num">${+t.demand_qty || 0}</span>`)}${snvKpi('قيمته بسعر البيع', money(t.revenue))}${snvKpi('خطة الإنتاج المعتمدة', `<span class="num">${+t.production_qty || 0}</span>`)}
      ${snvKpi('مشتريات مستحقة حتى نهاية الشهر', money(t.purchases))}${snvKpi('قيمة المخزون الآن', money(t.stock_value))}</div>
    <div class="card"><h2>${esc(tr('حسب فئة الصنف'))}</h2>${tbl([{ t: 'الفئة', h: x => `<span data-nt>${esc(x.cat)}</span>` }, { t: 'الطلب', r: 1, h: x => `<span class="num">${+x.demand_qty}</span>` }, { t: 'قيمة الطلب', r: 1, h: x => money(x.revenue) },
      { t: 'الإنتاج المخطط', r: 1, h: x => `<span class="num">${+x.production_qty}</span>` }, { t: 'المشتريات', r: 1, h: x => money(x.purchases) }, { t: 'المخزون (كمية)', r: 1, h: x => `<span class="num">${+x.stock_qty}</span>` }, { t: 'المخزون (قيمة)', r: 1, h: x => money(x.stock_value) }], fg.cats || [], { search: false })}</div>
    <form id="snvsf2" class="card"><h2>${esc(tr('محضر الاجتماع'))}</h2><div class="fg">${field('تاريخ الاجتماع', `<input type="date" name="meeting_on" value="${esc(c.meeting_on || '')}" ${ed ? '' : 'disabled'}>`)}${field('الحاضرون', inp('attendees', c.attendees || '', `maxlength="1000" ${ed ? '' : 'disabled'}`), 'wide')}
      ${[['demand_note', 'المبيعات والطلب'], ['supply_note', 'الإنتاج والتوريد'], ['finance_note', 'المالية'], ['decisions', 'القرارات']].map(([k, l]) => field(l, `<textarea name="${k}" rows="3" maxlength="${k === 'decisions' ? 4000 : 2000}" ${ed ? '' : 'disabled'}>${esc(c[k] || '')}</textarea>`, 'wide')).join('')}</div>
      ${ed ? `<div class="row" style="gap:8px"><button class="btn">${esc(tr('حفظ المحضر'))}</button><label class="row small" style="gap:6px"><input type="checkbox" name="refresh" style="width:auto"> ${esc(tr('تحديث الأرقام (تُلغى التوقيعات)'))}</label></div>` : ''}</form>
    <div class="card"><h2>${esc(tr('التوقيعات والاعتماد'))}</h2><p class="muted small">${esc(tr('يوقّع كل جانب شخص مختلف، ويعتمد الخطة المالك أو مدير النظام ممن لم يوقّعها.'))}</p><div class="row" style="gap:10px;flex-wrap:wrap">${Object.entries(SG).map(([k, [l, ok]]) => `<span>${esc(tr(l))}: ${sg[k] ? `${bdg('وقّع', 'ok')} <span class="small" data-nt>${esc(sg[k].name || '')}</span>` : draft && ok ? `<button type="button" class="btn sm" data-snsg="${k}">${esc(tr('توقيع'))}</button>` : bdg('لم يوقّع', 'wait')}</span>`).join('')}
      ${draft && has('owner', 'admin') && sg.sales && sg.ops && sg.finance ? `<button type="button" class="btn pri" id="snvsap">${esc(tr('اعتماد الخطة'))}</button>` : ''}${draft && (has('owner', 'admin') || c.created_by === (S.session && S.session.user && S.session.user.id)) ? `<button type="button" class="btn danger sm" id="snvscn">${esc(tr('إلغاء'))}</button>` : ''}</div></div></div>`;
  $('#snvsr', page).onclick = () => printBlock($('#snvsd', page), tr('خطة المبيعات والعمليات') + ' ' + c.month.slice(0, 7));
  const f = $('#snvsf2', page); if (ed) f.onsubmit = async ev => { ev.preventDefault(); try { await db.rpc('sop_save', { p_company: S.cid, p_doc: Object.assign(formData(f), { id }) }); toast(tr('تم الحفظ')); route(); } catch (e) { toast(e.message); } };
  const act = a => async () => { try { await db.rpc('sop_act', { p_id: id, p_action: a }); toast(tr('تم')); route(); } catch (e) { toast(e.message); } };
  $$('[data-snsg]', page).forEach(b => b.onclick = act(b.dataset.snsg));
  const ap = $('#snvsap', page); if (ap) ap.onclick = act('approve');
  const cn = $('#snvscn', page); if (cn) cn.onclick = async () => { if (await confirmBox(tr('إلغاء'), tr('تُلغى هذه الدورة ويمكن فتح دورة جديدة للشهر.'))) act('cancel')(); };
}

/* ---------- distribution planning ---------- */
VIEWS['#/distplan'] = async (page, arg, q) => {
  if (!(can('stock') || can('purch'))) return snvDeny(page);
  const [ws, st] = await Promise.all([whList(), db.rpc('scm_settings_get', { p_company: S.cid })]), act = ws.filter(w => w.active && !w.is_transit);
  const cw = (q && q.get('w')) || (act.find(w => w.is_default) || act[0] || {}).id, cv = +((q && q.get('c')) || st.dist_cover_days), hd = +((q && q.get('h')) || 90);
  const rows = cw ? await db.rpc('dist_plan', { p_company: S.cid, p_central: cw, p_cover: cv, p_hist: hd }) : [];
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('تخطيط التوزيع على الفروع'))}</h1><div class="muted">${esc(tr('ما يحتاجه كل مستودع فرع لأيام التغطية من طلبه اليومي، بعد رصيده وما في الطريق إليه وما طلبه، مقابل ما يستطيع المستودع المركزي توفيره فوق مخزون الأمان. إذا لم يكفِ وُزّع بالتناسب.'))}</div></div><div class="row">${snvXBtn()}</div></div>
    <form id="snvdf" class="card row" style="gap:8px;flex-wrap:wrap">${field('المستودع المركزي', `<select name="w">${act.map(w => opt(w.id, w.code + ' · ' + whName(w), cw)).join('')}</select>`)}${field('أيام التغطية', inp('c', cv, 'type="number" min="1" max="365"'))}${field('أيام الطلب السابقة', `<select name="h">${[30, 60, 90, 180].map(n => opt(n, n, hd)).join('')}</select>`)}<button class="btn">${esc(tr('احسب'))}</button></form>
    <div class="card" id="snvdt">${tbl([{ t: 'المستودع', h: r => `<span class="num">${esc(r.wh_code)}</span> <span data-nt>${esc(r.wh_name)}</span>` }, { t: 'الصنف', h: r => `<span class="num">${esc(r.code)}</span> <span data-nt>${esc(r.name)}</span>` },
      { t: 'الطلب اليومي', r: 1, h: r => `<span class="num">${+r.per_day}</span>` }, { t: 'الرصيد', r: 1, h: r => `<span class="num">${+r.on_hand}</span>` }, { t: 'في الطريق والمطلوب', r: 1, h: r => `<span class="num">${+r.transit + +r.requested}</span>` },
      { t: 'الاحتياج', r: 1, h: r => `<span class="num">${+r.need}</span>` }, { t: 'المتاح في المركزي', r: 1, h: r => `<span class="num">${+r.central}</span>` },
      { t: 'يُحوّل', r: 1, h: (r, i) => `<input type="number" min="0" step="0.001" value="${+r.suggest}" data-snd="${rows.indexOf(r)}" style="width:90px" aria-label="${esc(tr('يُحوّل'))}">` }], rows, { empty: 'لا يحتاج أي فرع تحويلا الآن' })}
      ${rows.length && can('stock') ? `<button type="button" class="btn pri" id="snvdm" style="margin-top:8px">${esc(tr('إنشاء طلبات التحويل'))}</button>` : ''}
      <p class="small muted">${esc(tr('تُنشأ طلبات تحويل بانتظار اعتماد المستودع المركزي، ثم يُشحن كل طلب بتحويل.'))} <a href="#/trreq">${esc(tr('طلبات التحويل'))}</a></p></div>`;
  snvX(page, '#snvdt', 'تخطيط التوزيع');
  $('#snvdf', page).onsubmit = ev => { ev.preventDefault(); const f = formData(ev.target); location.hash = `#/distplan?w=${f.w}&c=${f.c}&h=${f.h}`; };
  const m = $('#snvdm', page); if (m) m.onclick = async e => { const ls = rows.map((r, i) => ({ to: r.wh, item: r.item, qty: +($(`[data-snd="${i}"]`, page) || {}).value || 0 })).filter(x => x.qty > 0);
    try { const n = await busy(e.target, () => db.rpc('dist_make', { p_company: S.cid, p_central: cw, p_rows: ls })); toast(tr('أُنشئت طلبات التحويل') + ': ' + n); location.hash = '#/trreq'; } catch (er) { toast(er.message); } };
};

/* ---------- transfer requests ---------- */
VIEWS['#/trreq'] = async (page, arg) => {
  if (!can('stock')) return snvDeny(page);
  if (arg) return snvTrqView(page, arg);
  const [rs, wm] = await Promise.all([db.get('transfer_requests', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 300 }), whMap()]);
  const wn = w => wm[w] ? wm[w].code + ' · ' + whName(wm[w]) : '—';
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('طلبات التحويل بين المستودعات'))}</h1><div class="muted">${esc(tr('يطلب الفرع ما يحتاجه من مستودع آخر، ويعتمده المستودع المرسِل (لا يعتمده من طلبه)، فيُنشأ التحويل مباشرة.'))}</div></div>
      <div class="row"><a class="btn" href="#/transfers">${esc(tr('تحويلات المخزون'))}</a><button class="btn pri" id="snvtn">+ ${esc(tr('طلب تحويل'))}</button></div></div>
    <div class="card">${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.no)}</span>${r.source === 'plan' ? ' ' + bdg('من خطة التوزيع', 'info') : ''}` }, { t: 'من', h: r => esc(wn(r.from_wh)) }, { t: 'إلى', h: r => esc(wn(r.to_wh)) }, { t: 'مطلوب قبل', h: r => r.need_by ? fdate(r.need_by) : '—' },
      { t: 'طلبه', h: r => `<span data-nt>${esc(r.requested_by_name || '')}</span>` }, { t: 'الحالة', h: r => snvB(SNV_TRQ, r.status) }], rs, { empty: 'لا توجد طلبات', onRow: true })}</div>`;
  bindRows(page, rs, r => location.hash = '#/trreq/' + r.id);
  $('#snvtn', page).onclick = async () => { const ws = (await whList()).filter(w => w.active && !w.is_transit);
    const row = i => `<div class="row" style="gap:6px;align-items:end" data-snl>${field(i ? '' : 'الصنف', itemPick('it' + i, { src: 'stock' }))}${field(i ? '' : 'الكمية', inp('q' + i, '', 'type="number" min="0.001" step="0.001" style="width:100px"'))}</div>`;
    const d = modal(tr('طلب تحويل'), `<div class="fg">${field('من مستودع', `<select name="from">${ws.map(w => opt(w.id, w.code + ' · ' + whName(w), (ws.find(x => x.is_default) || {}).id)).join('')}</select>`)}${field('إلى مستودع (مستودعك)', `<select name="to">${ws.map(w => opt(w.id, w.code + ' · ' + whName(w), '')).join('')}</select>`)}
      ${field('مطلوب قبل', `<input type="date" name="need_by" min="${today()}">`)}${field('ملاحظة', inp('note', '', 'maxlength="500"'), 'wide')}</div><div id="snvtl">${[0, 1, 2].map(row).join('')}</div><button type="button" class="btn sm" id="snvta">+ ${esc(tr('بند'))}</button>`, {
      ok: 'إرسال الطلب', onOk: async f => { const ls = $$('[data-snl]', d).map((x, i) => ({ item: f['it' + i], qty: +f['q' + i] || 0 })).filter(x => x.item && x.qty > 0); if (!ls.length) throw new Error(tr('أضف بنداً واحداً على الأقل'));
        const id = await db.rpc('trq_save', { p_company: S.cid, p_doc: { from: f.from, to: f.to, need_by: f.need_by || null, note: f.note, lines: ls } }); toast(tr('أُرسل الطلب')); location.hash = '#/trreq/' + id; } });
    $('#snvta', d).onclick = () => $('#snvtl', d).insertAdjacentHTML('beforeend', row($$('[data-snl]', d).length)); };
};
async function snvTrqView(page, id) {
  const [[r], ls, wm] = await Promise.all([db.get('transfer_requests', { id: 'eq.' + id }), db.get('transfer_request_lines', { request_id: 'eq.' + id, order: 'id' }), whMap()]);
  if (!r) throw new Error(tr('الطلب غير موجود'));
  const its = ls.length ? await db.get('items', { id: 'in.(' + ls.map(l => l.item_id).join(',') + ')', select: 'id,code,name,unit' }) : [], im = {}; its.forEach(i => im[i.id] = i);
  const wn = w => wm[w] ? wm[w].code + ' · ' + whName(wm[w]) : '—', open = r.status === 'submitted';
  page.innerHTML = `<div class="head"><div><a href="#/trreq" class="small back">${esc(tr('طلبات التحويل بين المستودعات'))}</a><h1>${esc(tr('طلب تحويل'))} <span class="num">${esc(r.no)}</span> ${snvB(SNV_TRQ, r.status)}</h1>
      <div class="muted">${esc(wn(r.from_wh))} ← ${esc(wn(r.to_wh))} · ${esc(tr('طلبه'))} <span data-nt>${esc(r.requested_by_name || '')}</span> ${fdate(r.created_at)}${r.need_by ? ' · ' + esc(tr('مطلوب قبل')) + ' ' + fdate(r.need_by) : ''}${r.decided_by_name ? ` · ${esc(tr('قرّر'))} <span data-nt>${esc(r.decided_by_name)}</span> ${fdate(r.decided_at)}` : ''}</div></div>
      <div class="row" id="snvtb"><button class="btn" id="snvtp">${esc(tr('طباعة'))}</button>${r.transfer_id ? `<a class="btn" href="#/transfers/${r.transfer_id}">${esc(tr('التحويل'))}</a>` : ''}</div></div>
    <div class="card" id="snvtd">${tbl([{ t: 'الصنف', h: l => `<span class="num">${esc((im[l.item_id] || {}).code || '')}</span> <span data-nt>${esc((im[l.item_id] || {}).name || '')}</span>` }, { t: 'المطلوب', r: 1, h: l => `<span class="num">${+l.qty}</span> <span class="small muted">${esc(uN((im[l.item_id] || {}).unit) || '')}</span>` },
      { t: 'المعتمد', r: 1, h: l => open ? `<input type="number" min="0" max="${+l.qty}" step="0.001" value="${+l.qty}" data-snq="${l.id}" style="width:90px" aria-label="${esc(tr('المعتمد'))}">` : l.approved_qty == null ? '—' : `<span class="num">${+l.approved_qty}</span>` }], ls, { search: false })}
      ${r.note ? `<p class="small" data-nt>${esc(r.note)}</p>` : ''}${r.decide_note ? `<p class="small"><b>${esc(tr('ملاحظة القرار'))}:</b> <span data-nt>${esc(r.decide_note)}</span></p>` : ''}</div>`;
  $('#snvtp', page).onclick = () => printBlock($('#snvtd', page), tr('طلب تحويل') + ' ' + r.no + ' · ' + wn(r.from_wh) + ' ← ' + wn(r.to_wh));
  if (!open) return;
  const bar = $('#snvtb', page), add = (t, fn, cls) => { const b = document.createElement('button'); b.className = 'btn ' + (cls || ''); b.textContent = tr(t); b.onclick = fn; bar.appendChild(b); };
  if (r.requested_by !== (S.session && S.session.user && S.session.user.id) || has('owner')) {
    add('اعتماد وتحويل', () => modal(tr('اعتماد وتحويل'), `<div class="fg">${field('الناقل', inp('carrier', '', 'maxlength="200"'))}${field('ملاحظة', inp('note', '', 'maxlength="500"'), 'wide')}</div>`, { ok: 'اعتماد', onOk: async f => {
      const tid = await db.rpc('trq_decide', { p_id: id, p_action: 'approve', p_doc: { carrier: f.carrier, note: f.note, lines: ls.map(l => ({ line: l.id, qty: +$(`[data-snq="${l.id}"]`, page).value || 0 })) } }); toast(tr('اعتُمد الطلب وأُنشئ التحويل')); location.hash = '#/transfers/' + tid; } }), 'pri');
    add('رفض', () => modal(tr('رفض الطلب'), field('السبب', inp('note', '', 'required maxlength="500"'), 'wide'), { ok: 'رفض', onOk: async f => { await db.rpc('trq_decide', { p_id: id, p_action: 'reject', p_doc: { note: f.note } }); toast(tr('تم')); route(); } }));
  }
  if (r.requested_by === (S.session && S.session.user && S.session.user.id) || has('owner', 'admin')) add('إلغاء الطلب', async () => { if (!await confirmBox(tr('إلغاء الطلب'), tr('يُلغى الطلب بلا أثر على المخزون.'))) return; try { await db.rpc('trq_cancel', { p_id: id, p_reason: null }); route(); } catch (e) { toast(e.message); } }, 'danger');
}

/* ---------- purchasing for sales orders ---------- */
VIEWS['#/sopurch'] = async page => {
  if (!can('purch')) return snvDeny(page);
  const rows = await db.rpc('so_buy_list', { p_company: S.cid }), ords = [];
  rows.forEach(r => { let o = ords.find(x => x.order === r.order); if (!o) ords.push(o = { order: r.order, no: r.no, date: r.date, customer: r.customer, lines: [] }); o.lines.push(r); });
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('الشراء لأوامر البيع'))}</h1><div class="muted">${esc(tr('بنود أوامر البيع المفتوحة التي لم يغطها شراء مرتبط بها. يُربط كل بند شراء ببند البيع الذي اشتُري له، ويمكن أن يشحن المورد مباشرة إلى العميل.'))}</div></div><div class="row">${snvXBtn()}</div></div>
    <div class="card" id="snvpt">${tbl([{ t: 'أمر البيع', h: o => `<a class="num" href="#/orders/${o.order}">${esc(o.no)}</a> <span class="small muted">${fdate(o.date)}</span>` }, { t: 'العميل', h: o => `<span data-nt>${esc(o.customer || '')}</span>` },
      { t: 'البنود', h: o => o.lines.map(l => `<span class="num">${esc(l.code)}</span> <span data-nt>${esc(l.name)}</span>: <b class="num">${+l.open - +l.pegged}</b>${l.free != null ? ` <span class="small muted">(${esc(tr('المتوفر'))} <span class="num">${+l.free}</span>)</span>` : ''}`).join('<br>') },
      { t: '', h: o => `<button type="button" class="btn sm pri" data-snpb="${o.order}">${esc(tr('شراء'))}</button>` }], ords, { empty: 'كل بنود أوامر البيع المفتوحة مغطاة' })}</div>`;
  snvX(page, '#snvpt', 'الشراء لأوامر البيع');
  $$('[data-snpb]', page).forEach(b => b.onclick = () => snBuyDlg(b.dataset.snpb));
};

/* ---------- shipment files ---------- */
VIEWS['#/shipments'] = async (page, arg) => {
  if (!(can('purch') || can('stock'))) return snvDeny(page);
  if (arg) return snvShipView(page, arg);
  const [ss, sups] = await Promise.all([db.get('shipments', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 300 }), snvSups()]), pm = {}; sups.forEach(p => pm[p.id] = p.name);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('ملفات الشحن والتخليص'))}</h1><div class="muted">${esc(tr('ملف لكل شحنة: الحاوية والبوليصة والموانئ ومواعيد الشحن والوصول، وأوامر الشراء التي فيها، ومراحل التخليص ووثائقه. وعد يحفظ الوثائق والمواعيد ولا يرتبط بالجمارك أو سابر: تقدّمها أنت.'))}</div></div>
      <div class="row"><a class="btn" href="#/intransit">${esc(tr('البضاعة في الطريق'))}</a>${can('purch') ? `<button class="btn pri" id="snvhn">+ ${esc(tr('ملف شحنة'))}</button>` : ''}</div></div>
    <div class="card">${tbl([{ t: 'الرقم', h: s => `<span class="num">${esc(s.no)}</span>` }, { t: 'المورد', h: s => `<span data-nt>${esc(pm[s.party_id] || '—')}</span>` }, { t: 'البوليصة', h: s => `<span class="num">${esc(s.bl_no || '—')}</span>` },
      { t: 'الحاويات', h: s => `<span class="num small">${esc(s.containers || '—')}</span>` }, { t: 'الوصول المتوقع', h: s => s.eta ? fdate(s.eta) : '—' }, { t: 'المرحلة', h: s => bdg(SNV_ST[s.status], s.status === 'delivered' || s.status === 'closed' ? 'ok' : s.status === 'cancelled' ? '' : 'wait') }], ss, { empty: 'لا توجد ملفات شحن', onRow: true })}</div>`;
  bindRows(page, ss, s => location.hash = '#/shipments/' + s.id);
  const n = $('#snvhn', page); if (n) n.onclick = () => snvShipForm(null, sups);
};
function snvShipForm(s, sups) {
  s = s || {}; const ic = s.incoterm || '';
  const d = modal(tr(s.id ? 'تعديل ملف الشحنة' : 'ملف شحنة جديد'), `<div class="fg">${field('المورد', `<select name="party">${none(s.party_id || '')}${sups.map(p => opt(p.id, uN(p.name), s.party_id || '')).join('')}</select>`)}${field('النقل', `<select name="mode">${[['sea', 'بحري'], ['air', 'جوي'], ['land', 'بري']].map(([k, t]) => opt(k, tr(t), s.mode || 'sea')).join('')}</select>`)}
    ${field('شرط التسليم الدولي', `<select name="incoterm"><option value="">—</option>${SN_INC().map(([c, t]) => opt(c, t, ic)).join('')}</select>`)}${field('المكان المسمى', inp('incoterm_place', s.incoterm_place || '', 'maxlength="120"'))}
    ${field('تصبح البضاعة ملك المنشأة عند', `<select name="own_at">${[['ship', 'الشحن من بلد المورد'], ['arrival', 'الوصول للميناء'], ['delivery', 'الاستلام في المستودع']].map(([k, t]) => opt(k, tr(t), s.own_at || SCM.ownAt(ic))).join('')}</select>`)}
    ${field('رقم البوليصة', inp('bl_no', s.bl_no || '', 'maxlength="80" dir="ltr"'))}${field('أرقام الحاويات', inp('containers', s.containers || '', 'maxlength="500" dir="ltr"'), 'wide')}${field('الناقل', inp('carrier', s.carrier || '', 'maxlength="160"'))}${field('السفينة أو الرحلة', inp('vessel', s.vessel || '', 'maxlength="160"'))}
    ${field('ميناء الشحن', inp('port_from', s.port_from || '', 'maxlength="120"'))}${field('ميناء الوصول', inp('port_to', s.port_to || '', 'maxlength="120"'))}${field('الشحن المتوقع', `<input type="date" name="etd" value="${esc(s.etd || '')}">`)}${field('الوصول المتوقع', `<input type="date" name="eta" value="${esc(s.eta || '')}">`)}
    ${field('وكيل الشحن', inp('forwarder', s.forwarder || '', 'maxlength="160"'))}${field('المخلص الجمركي', inp('broker', s.broker || '', 'maxlength="160"'))}${field('رقم البيان الجمركي', inp('decl_no', s.decl_no || '', 'maxlength="60" dir="ltr"'))}${field('ملاحظة', inp('note', s.note || '', 'maxlength="1000"'), 'wide')}</div>
    <p class="small muted">${esc(tr('قواعد Incoterms تحدد التكاليف والمخاطر؛ متى تصبح البضاعة ملك المنشأة يحدده عقدكم: راجعه مع محاسبكم.'))}</p>`, { wide: true,
    onOk: async f => { const id = await db.rpc('shipment_save', { p_company: S.cid, p_doc: Object.assign({}, f, { id: s.id || null }) }); toast(tr('تم الحفظ')); location.hash = '#/shipments/' + id; if (s.id) route(); } });
  const sel = $('[name=incoterm]', d), own = $('[name=own_at]', d); if (sel && !s.id) sel.onchange = () => { own.value = SCM.ownAt(sel.value); };
}
async function snvShipView(page, id) {
  const [s, sups] = await Promise.all([db.rpc('shipment_view', { p_id: id }), snvSups()]), ed = can('purch') && !['closed', 'cancelled'].includes(s.status), n = SNV_STAGES.indexOf(s.status);
  page.innerHTML = `<div class="head"><div><a href="#/shipments" class="small back">${esc(tr('ملفات الشحن والتخليص'))}</a><h1>${esc(tr('ملف شحنة'))} <span class="num">${esc(s.no)}</span> ${bdg(SNV_ST[s.status], 'info')}</h1>
      <div class="muted"><span data-nt>${esc(s.supplier || '')}</span>${s.incoterm ? ` · <b class="num">${esc(s.incoterm)}</b> <span data-nt>${esc(s.incoterm_place || '')}</span>` : ''}</div></div>
      <div class="row" id="snvhb"><button class="btn" id="snvhp">${esc(tr('طباعة'))}</button>${ed ? `<button class="btn" id="snvhe">${esc(tr('تعديل'))}</button>` : ''}</div></div>
    <div id="snvhd"><div class="card"><dl class="kv"><dt>${esc(tr('البوليصة'))}</dt><dd class="num">${esc(s.bl_no || '—')}</dd><dt>${esc(tr('الحاويات'))}</dt><dd class="num">${esc(s.containers || '—')}</dd><dt>${esc(tr('الناقل والسفينة'))}</dt><dd data-nt>${esc([s.carrier, s.vessel].filter(Boolean).join(' · ') || '—')}</dd>
      <dt>${esc(tr('من ← إلى'))}</dt><dd data-nt>${esc((s.port_from || '—') + ' ← ' + (s.port_to || '—'))}</dd><dt>${esc(tr('الشحن'))}</dt><dd>${esc(tr('متوقع'))} ${s.etd ? fdate(s.etd) : '—'} · ${esc(tr('فعلي'))} ${s.atd ? fdate(s.atd) : '—'}</dd>
      <dt>${esc(tr('الوصول'))}</dt><dd>${esc(tr('متوقع'))} ${s.eta ? fdate(s.eta) : '—'} · ${esc(tr('فعلي'))} ${s.ata ? fdate(s.ata) : '—'}</dd><dt>${esc(tr('وكيل الشحن والمخلص'))}</dt><dd data-nt>${esc([s.forwarder, s.broker].filter(Boolean).join(' · ') || '—')}</dd>
      <dt>${esc(tr('رقم البيان الجمركي'))}</dt><dd class="num">${esc(s.decl_no || '—')}</dd></dl></div>
    <div class="card"><h2>${esc(tr('مراحل الشحن والتخليص'))}</h2><div class="row small" style="gap:6px;flex-wrap:wrap">${SNV_STAGES.map((k, i) => `<span class="badge ${i <= n ? 'ok' : ''}">${esc(tr(SNV_ST[k]))}</span>`).join(' ← ')}</div>
      ${tbl([{ t: 'المرحلة', h: e => esc(tr(SNV_ST[e.stage] || e.stage)) }, { t: 'التاريخ', h: e => fdate(e.date) }, { t: 'ملاحظة', h: e => `<span data-nt>${esc(e.note || '')}</span>` }, { t: 'سجّلها', h: e => `<span data-nt>${esc(e.by_name || '')}</span>` }], s.events, { search: false, empty: 'لا توجد مراحل مسجلة' })}
      ${ed && n < SNV_STAGES.length - 1 ? `<button type="button" class="btn pri" id="snvhs" style="margin-top:8px">${esc(tr('تسجيل مرحلة'))}</button>` : ''}${ed && s.status === 'booked' ? ` <button type="button" class="btn danger" id="snvhc" style="margin-top:8px">${esc(tr('إلغاء الشحنة'))}</button>` : ''}</div>
    <div class="card"><h2>${esc(tr('أوامر الشراء في الشحنة'))}</h2>${tbl([{ t: 'أمر الشراء', h: l => `<a class="num" href="#/porders/${l.po}">${esc(l.po_no)}</a>` }, { t: 'الصنف', h: l => `<span class="num">${esc(l.code)}</span> <span data-nt>${esc(l.name)}</span>` },
      { t: 'في الشحنة', r: 1, h: l => `<b class="num">${+l.qty}</b> <span class="small muted">${esc(uN(l.unit) || '')}</span>` }, { t: 'المطلوب', r: 1, h: l => `<span class="num">${+l.ordered}</span>` }, { t: 'المستلم', r: 1, h: l => `<span class="num">${+l.received}</span>` }, { t: 'القيمة', r: 1, h: l => l.value == null ? '—' : money(l.value) }], s.lines, { search: false, empty: 'لم تُضف أوامر شراء بعد' })}
      ${ed && ['booked', 'shipped'].includes(s.status) && s.party_id ? `<button type="button" class="btn" id="snvhl" style="margin-top:8px">${esc(tr('اختيار البنود من أوامر المورد'))}</button>` : ''}${s.lines.some(l => +l.received < +l.ordered) && ['arrived', 'docs', 'declared', 'inspection', 'duties', 'released'].includes(s.status) ? ` <a class="btn" href="#/receipts" style="margin-top:8px">${esc(tr('استلام البضاعة'))}</a>` : ''}</div>
    <div class="card"><h2>${esc(tr('وثائق الشحنة'))}</h2>${tbl([{ t: 'المستند', h: x => `${esc(uN(x.label) || tr(SNV_DK[x.kind]))}${x.required ? '' : ' <span class="small muted">' + esc(tr('اختياري')) + '</span>'}` }, { t: 'الحالة', h: x => snvB(SNV_DS, x.state) },
      { t: 'الرقم', h: x => `<span class="num">${esc(x.ref_no || '')}</span>` }, { t: 'الإصدار', h: x => x.issued_on ? fdate(x.issued_on) : '' }, { t: 'الانتهاء', h: x => x.expiry ? fdate(x.expiry) : '' }, { t: '', h: x => ed ? `<button type="button" class="btn sm" data-snhd="${x.id}">${esc(tr('تحديث'))}</button>` : '' }], s.docs, { search: false })}
      ${ed ? `<button type="button" class="btn sm" id="snvhda">+ ${esc(tr('مستند آخر'))}</button>` : ''}<div id="snvhf" style="margin-top:10px"></div>
      <p class="small muted">${esc(tr('القائمة هي الوثائق المعتادة للاستيراد: علّم غير المطلوب لشحنتك. شهادة المطابقة تخص السلع الخاضعة لها، وتُستخرج من منصة سابر.'))}</p></div></div>`;
  if (typeof finFiles === 'function') finFiles($('#snvhf', page), 'shipment', id, 'purch', ed);
  $('#snvhp', page).onclick = () => printBlock($('#snvhd', page), tr('ملف شحنة') + ' ' + s.no);
  const on = (sel, fn) => { const b = $(sel, page); if (b) b.onclick = fn; };
  on('#snvhe', () => snvShipForm(s, sups));
  on('#snvhs', () => modal(tr('تسجيل مرحلة'), `<div class="fg">${field('المرحلة', `<select name="st">${SNV_STAGES.slice(n + 1).map(k => opt(k, tr(SNV_ST[k]), SNV_STAGES[n + 1])).join('')}</select>`)}${field('التاريخ', `<input type="date" name="d" value="${today()}" max="${today()}">`)}${field('ملاحظة', inp('note', '', 'maxlength="500"'), 'wide')}</div>`,
    { onOk: async f => { await db.rpc('shipment_step', { p_id: id, p_stage: f.st, p_date: f.d, p_note: f.note }); toast(tr('تم')); route(); } }));
  on('#snvhc', async () => { if (!await confirmBox(tr('إلغاء الشحنة'), tr('يُلغى ملف الشحنة ولا يتأثر أمر الشراء.'))) return; try { await db.rpc('shipment_step', { p_id: id, p_stage: 'cancel', p_date: null, p_note: null }); route(); } catch (e) { toast(e.message); } });
  on('#snvhda', () => modal(tr('مستند آخر'), field('اسم المستند', inp('l', '', 'required maxlength="120"'), 'wide'), { onOk: async f => { await db.rpc('shipment_doc_add', { p_ship: id, p_label: f.l }); route(); } }));
  $$('[data-snhd]', page).forEach(b => b.onclick = () => { const x = s.docs.find(z => String(z.id) === b.dataset.snhd);
    modal(uN(x.label) || tr(SNV_DK[x.kind]), `<div class="fg">${field('الحالة', `<select name="state">${Object.entries(SNV_DS).map(([k, [t]]) => opt(k, tr(t), x.state)).join('')}</select>`)}${field('الرقم', inp('ref_no', x.ref_no || '', 'maxlength="80" dir="ltr"'))}
      ${field('تاريخ الإصدار', `<input type="date" name="issued_on" value="${esc(x.issued_on || '')}">`)}${field('تاريخ الانتهاء', `<input type="date" name="expiry" value="${esc(x.expiry || '')}">`)}${field('ملاحظة', inp('note', x.note || '', 'maxlength="300"'), 'wide')}</div>`,
      { onOk: async f => { await db.rpc('shipment_doc_set', { p_doc_id: x.id, p_doc: Object.assign(f, { required: f.state !== 'na' }) }); route(); } }); });
  on('#snvhl', async () => {
    const pos = await db.get('purchase_orders', { company_id: 'eq.' + S.cid, party_id: 'eq.' + s.party_id, status: 'eq.open', select: 'id,no', order: 'date' });
    const pls = pos.length ? await db.get('purchase_order_lines', { order_id: 'in.(' + pos.map(p => p.id).join(',') + ')', item_id: 'not.is.null', order: 'id' }) : [];
    const open = pls.filter(l => +l.qty > +l.received), pn = {}; pos.forEach(p => pn[p.id] = p.no);
    const its = open.length ? await db.get('items', { id: 'in.(' + [...new Set(open.map(l => l.item_id))].join(',') + ')', select: 'id,code,name' }) : [], im = {}; its.forEach(i => im[i.id] = i);
    if (!open.length) return toast(tr('لا توجد أوامر شراء مفتوحة لهذا المورد'));
    const cur = {}; s.lines.forEach(l => cur[l.line] = +l.qty);
    const d = modal(tr('بنود الشحنة'), `<div class="tw"><table><thead><tr><th>${esc(tr('أمر الشراء'))}</th><th>${esc(tr('الصنف'))}</th><th class="r">${esc(tr('المتبقي'))}</th><th class="r">${esc(tr('في الشحنة'))}</th></tr></thead><tbody>
      ${open.map(l => `<tr><td class="num">${esc(pn[l.order_id])}</td><td><span class="num">${esc((im[l.item_id] || {}).code || '')}</span> <span data-nt>${esc((im[l.item_id] || {}).name || '')}</span></td><td class="r num">${+l.qty - +l.received}</td>
        <td class="r"><input type="number" min="0" max="${+l.qty - +l.received}" step="0.001" value="${cur[l.id] ?? 0}" data-snhq="${l.id}" style="width:90px" aria-label="${esc(tr('في الشحنة'))}"></td></tr>`).join('')}</tbody></table></div>`, {
      wide: true, onOk: async () => { await db.rpc('shipment_save', { p_company: S.cid, p_doc: Object.assign({}, s, { id, party: s.party_id, lines: open.map(l => ({ line: l.id, qty: +$(`[data-snhq="${l.id}"]`, d).value || 0 })).filter(x => x.qty > 0) }) }); toast(tr('تم الحفظ')); route(); } });
  });
}

/* ---------- goods in transit ---------- */
VIEWS['#/intransit'] = async page => {
  if (!(can('purch') || can('stock') || can('je'))) return snvDeny(page);
  const rows = await db.rpc('transit_goods', { p_company: S.cid }), ours = rows.filter(r => r.ours), tot = ours.reduce((s, r) => s + +r.value, 0);
  const fin = has('owner', 'admin', 'finance') || can('je');
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('البضاعة في الطريق'))}</h1><div class="muted">${esc(tr('بضاعة شُحنت ولم تُستلم بعد في المستودع. ما صار ملك المنشأة (حسب ما حُدد في ملف الشحنة) يظهر هنا ولا يدخل رصيد المستودع حتى يُستلم.'))}</div></div>
      <div class="row">${snvXBtn()}${fin && tot > 0 ? `<button class="btn" id="snvip">${esc(tr('قيد نهاية الشهر'))}</button>` : ''}</div></div>
    <div class="grid" style="margin-bottom:12px">${snvKpi('في الطريق وملك المنشأة', money(tot))}${snvKpi('شحنات', `<span class="num">${new Set(rows.map(r => r.shipment)).size}</span>`)}</div>
    <div class="card" id="snvit">${tbl([{ t: 'الشحنة', h: r => `<a class="num" href="#/shipments/${r.shipment}">${esc(r.no)}</a> <span class="small muted">${esc(tr(SNV_ST[r.status]))}</span>` }, { t: 'المورد', h: r => `<span data-nt>${esc(r.supplier || '')}</span>` }, { t: 'أمر الشراء', h: r => `<a class="num" href="#/porders/${r.po_id}">${esc(r.po)}</a>` },
      { t: 'الصنف', h: r => `<span class="num">${esc(r.code)}</span> <span data-nt>${esc(r.name)}</span>` }, { t: 'الكمية', r: 1, h: r => `<span class="num">${+r.qty}</span>` }, { t: 'القيمة', r: 1, h: r => money(r.value) }, { t: 'الوصول المتوقع', h: r => r.eta ? fdate(r.eta) : '—' },
      { t: 'الملكية', h: r => r.ours ? bdg('ملك المنشأة', 'ok') : bdg('ما زالت للمورد') }], rows, { empty: 'لا توجد بضاعة في الطريق' })}</div>
    <p class="small muted">${esc(tr('قيد نهاية الشهر اختياري: مدين 1305 بضاعة في الطريق، دائن 2150 بضاعة مستلمة لم تُفوتر، ويُعكس تلقائيا في اليوم التالي. راجعه مع محاسبكم.'))}</p>`;
  snvX(page, '#snvit', 'البضاعة في الطريق');
  const p = $('#snvip', page); if (p) p.onclick = () => modal(tr('قيد نهاية الشهر'), `<p>${esc(tr('القيمة'))}: <b>${money(tot)}</b></p>${field('تاريخ القيد', `<input type="date" name="d" value="${today()}" max="${today()}">`)}`,
    { ok: 'ترحيل', onOk: async f => { await db.rpc('transit_post', { p_company: S.cid, p_date: f.d }); toast(tr('رُحّل القيد وعكسه')); route(); } });
};

/* ---------- settings of this group ---------- */
VIEWS['#/scmset'] = async page => {
  if (!(can('stock') || can('purch') || has('owner', 'admin', 'finance'))) return snvDeny(page);
  const s = await db.rpc('scm_settings_get', { p_company: S.cid }), mgr = has('owner', 'admin', 'finance'), dis = mgr ? '' : 'disabled';
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('إعدادات التخطيط والاعتمادات'))}</h1><div class="muted">${esc(tr('حدود اعتماد فروقات الجرد، وطلبات التحويل، ومستويات الخدمة لمخزون الأمان. يغيّرها المالك أو الإدارة أو المالية.'))}</div></div></div>
    <form id="snvcf" class="card"><div class="fg">
      ${field('فروقات الجرد تحتاج اعتمادا إذا زاد مجموعها على (ريال، 0 = بلا حد)', inp('count_appr_amt', +s.count_appr_amt, `type="number" min="0" step="0.01" ${dis}`))}${field('أو زاد فرق صنف واحد على (ريال، 0 = بلا حد)', inp('count_appr_line', +s.count_appr_line, `type="number" min="0" step="0.01" ${dis}`))}
      <label class="row small wide" style="gap:6px"><input type="checkbox" name="trq_required" style="width:auto" ${s.trq_required ? 'checked' : ''} ${dis}> ${esc(tr('التحويل بين المستودعات بطلب تحويل معتمد فقط (المالك والإدارة مستثنيان)'))}</label>
      ${['a', 'b', 'c'].map(c => field(tr('مستوى الخدمة للفئة') + ' ' + c.toUpperCase(), `<select name="ss_${c}" ${dis}>${SCM.LEVELS.map(l => opt(l, l + '%', +s['ss_' + c])).join('')}</select>`)).join('')}
      ${field('مهلة التوريد الافتراضية (يوم)', inp('ss_lead_days', s.ss_lead_days, `type="number" min="1" max="365" ${dis}`))}${field('أيام التغطية للتوزيع', inp('dist_cover_days', s.dist_cover_days, `type="number" min="1" max="365" ${dis}`))}</div>
      ${mgr ? `<button class="btn pri">${esc(tr('حفظ'))}</button>` : ''}</form>`;
  if (mgr) $('#snvcf', page).onsubmit = async ev => { ev.preventDefault(); const f = formData(ev.target); try { await db.rpc('scm_settings_set', { p_company: S.cid, p_doc: Object.assign(f, { trq_required: !!f.trq_required }) }); toast(tr('تم الحفظ')); } catch (e) { toast(e.message); } };
};
