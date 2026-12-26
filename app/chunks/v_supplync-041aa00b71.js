void 'v';   // not strict, as inside the page
'use strict';
/* ===== 0331: screens of the supply chain group C, loaded on their first visit: production at a subcontractor, the finite
   schedule with its Gantt chart, standard costs / variances / overhead absorption, batch quality certificates, drivers and cash
   on delivery, and the supply-chain indicators board with its settings. ===== */
const scvDeny = page => { page.innerHTML = `<div class="err">${esc(tr('غير مصرح'))}</div>`; };
const scvTabs = (r, list, t, extra) => `<div class="tabs" role="tablist">${list.map(([k, l]) => `<a class="tab${k === t ? ' on' : ''}" href="${r}?t=${k}${extra || ''}" role="tab" aria-selected="${k === t}">${esc(tr(l))}</a>`).join('')}</div>`;
const scvKpi = (t, v, sub, cls) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><b class="num ${cls || ''}">${v}</b>${sub ? `<div class="small muted">${sub}</div>` : ''}</div>`;
const scvPct = v => v == null ? '—' : `<span class="num">${+v}%</span>`;
const scvNum = v => v == null ? '—' : `<span class="num">${+(+v).toFixed(3)}</span>`;
const scvXBtn = () => `<button type="button" class="btn" id="scvx">${esc(tr('تصدير وطباعة'))}</button>`;
const scvX = (page, sel, name) => { const b = $('#scvx', page); if (b) b.onclick = () => exportMenu($(sel, page), tr(name)); };
const scvB = (m, k) => bdg((m[k] || [k])[0], (m[k] || [])[1]);
const scvPeriod = q => { const to = (q && q.get('to')) || today(), from = (q && q.get('from')) || addDays(to, -89); return [from, to]; };
const scvPForm = (from, to) => `<form id="scvpf" class="row" style="gap:8px;flex-wrap:wrap;align-items:flex-end;margin-bottom:10px">${field('من', `<input type="date" name="from" value="${esc(from)}">`)}${field('إلى', `<input type="date" name="to" value="${esc(to)}">`)}<button class="btn">${esc(tr('عرض'))}</button></form>`;
const scvPBind = (page, base) => { const f = $('#scvpf', page); if (f) f.onsubmit = e => { e.preventDefault(); const d = formData(e.target); location.hash = `${base}${base.includes('?') ? '&' : '?'}from=${d.from}&to=${d.to}`; }; };
const SCV_SC = { draft: ['مسودة', ''], sent: ['المواد لدى المصنّع', 'wait'], partial: ['استُلم جزء', 'info'], received: ['استُلم كاملا', 'ok'], closed: ['مقفل', ''], cancelled: ['ملغى', ''] };
const SCV_EV = { send: 'إرسال مواد', receive: 'استلام', return: 'مرتجع مواد', bill: 'فاتورة المورد', close: 'إقفال', cancel: 'إلغاء' };
const SCV_CT = { draft: ['مسودة', ''], approved: ['معتمدة', 'ok'], void: ['ملغاة', 'bad'] };
const SCV_PM = { cash: 'نقدا', card: 'بطاقة (مدى)', transfer: 'تحويل' };
// the settings of this group (owner, admin, finance)
async function scvSettings() {
  const [s, acs] = await Promise.all([db.rpc('scmc_settings_get', { p_company: S.cid }), db.get('accounts', { company_id: 'eq.' + S.cid, type: 'eq.exp', is_header: 'is.false', select: 'code,name', order: 'code' }).catch(() => [])]);
  const multi = (name, sel) => `<select name="${name}" multiple size="6" style="height:auto">${acs.map(a => `<option value="${esc(a.code)}"${(sel || []).includes(a.code) ? ' selected' : ''}>${esc(a.code + ' · ' + uN(a.name))}</option>`).join('')}</select>`;
  const d = modal(tr('إعدادات مؤشرات سلسلة الإمداد والتوصيل'), `<div class="fg">${field('أيام التسليم إن لم يُحدَّد موعد في أمر البيع', inp('promise_days', s.promise_days, 'type="number" min="0" max="365"'))}
      ${field('سماح التأخير في «في الموعد وكاملا» (أيام)', inp('otif_grace', s.otif_grace, 'type="number" min="0" max="30"'))}${field('هامش دقة الجرد %', inp('acc_tol_pct', s.acc_tol_pct, 'type="number" min="0" max="50" step="0.1"'))}
      ${field('حسابات الأعباء الصناعية الفعلية', multi('oh', s.oh_accounts), 'wide')}${field('حسابات تكلفة التوصيل (وقود، صيانة، أجور السائقين…)', multi('dv', s.deliv_accounts), 'wide')}
      ${field('حساب عجز وزيادة تحصيل المندوبين', `<select name="cod_short_acct">${acs.map(a => opt(a.code, a.code + ' · ' + uN(a.name), s.cod_short_acct)).join('')}</select>`)}
      <label class="row small" style="gap:6px"><input type="checkbox" name="track_on" style="width:auto" ${s.track_on ? 'checked' : ''}> ${esc(tr('مشاركة موقع المندوبين أثناء التوصيل'))}</label>
      ${field('كل كم ثانية يُحفظ الموقع', inp('track_secs', s.track_secs, 'type="number" min="30" max="3600"'))}${field('مدة حفظ المواقع بالأيام', inp('track_keep_days', s.track_keep_days || 30, 'type="number" min="1" max="365"'))}</div>
    <p class="small muted">${esc(tr('الموقع يُرسل من جوال المندوب فقط بعد أن يبدأ المشاركة بنفسه، وما دامت عنده توصيلات خارجة. أبلغ المندوبين بذلك كتابيا قبل التفعيل.'))} ${esc(tr('يرى المواقع المالك والمدير ومن له صلاحية المخزون في فروعه ويرى المندوب مساره فقط'))}. ${esc(tr('تُحذف المواقع بعد مدة الحفظ'))}.</p>`,
    { wide: true, onOk: async f => { const sel = n => [...$(`[name=${n}]`, d).selectedOptions].map(o => o.value);
      await db.rpc('scmc_settings_set', { p_company: S.cid, p_doc: { promise_days: f.promise_days, otif_grace: f.otif_grace, acc_tol_pct: f.acc_tol_pct, oh_accounts: sel('oh'), deliv_accounts: sel('dv'), cod_short_acct: f.cod_short_acct, track_on: !!f.track_on, track_secs: f.track_secs, track_keep_days: f.track_keep_days } });
      toast(tr('تم الحفظ')); route(); } });
}
const scvSetBtn = () => has('owner', 'admin', 'finance') ? `<button type="button" class="btn" id="scvset">${esc(tr('الإعدادات'))}</button>` : '';
const scvSetBind = page => { const b = $('#scvset', page); if (b) b.onclick = () => scvSettings().catch(e => toast(e.message)); };

/* ---------- production at a subcontractor ---------- */
VIEWS['#/subcon'] = async (page, arg) => {
  if (!(can('stock') || can('purch'))) return scvDeny(page);
  if (arg) return scvSubconView(page, arg);
  const [rows, sups, items, whs] = await Promise.all([db.get('subcon_orders', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 300 }), db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.supplier', select: 'id,name', order: 'name' }),
    db.get('items', { company_id: 'eq.' + S.cid, type: 'eq.stock', active: 'is.true', select: 'id,code,name,unit', order: 'code' }), db.get('warehouses', { company_id: 'eq.' + S.cid, active: 'is.true', select: 'id,name,is_transit,subcon_party_id', order: 'name' })]);
  const pm = {}, im = {}; sups.forEach(p => pm[p.id] = p.name); items.forEach(i => im[i.id] = i.code + ' · ' + i.name);
  const own = whs.filter(w => !w.is_transit && !w.subcon_party_id);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('التصنيع لدى الغير'))}</h1><div class="muted">${esc(tr('ترسل المواد إلى مصنّع خارجي ويعود المنتج جاهزا: المواد تبقى في مخزونك في مستودع باسم المصنّع حتى تُستهلك، والمنتج يدخل بتكلفة المواد مع سعر الخدمة.'))}</div></div>
      <div class="row">${scvXBtn()}${can('stock') || can('purch') ? `<button class="btn pri" id="scvn">+ ${esc(tr('أمر تصنيع لدى الغير'))}</button>` : ''}</div></div>
    <div class="card" id="scvl">${tbl([{ t: 'الرقم', h: s => `<span class="num">${esc(s.no)}</span>` }, { t: 'المصنّع', h: s => `<span data-nt>${esc(pm[s.party_id] || '')}</span>` }, { t: 'الصنف', h: s => `<span data-nt>${esc(im[s.item_id] || '')}</span>` },
      { t: 'الكمية', r: 1, h: s => scvNum(s.qty) }, { t: 'المستلم', r: 1, h: s => `${scvNum(s.received)}${+s.rejected ? ` <span class="small bad">(${esc(tr('مرفوض'))} <span class="num">${+s.rejected}</span>)</span>` : ''}` },
      { t: 'الموعد', h: s => s.due_on ? fdate(s.due_on) + (s.due_on < today() && ['sent', 'partial'].includes(s.status) ? ' ' + bdg('متأخر', 'bad') : '') : '—' }, { t: 'الحالة', h: s => scvB(SCV_SC, s.status) }], rows, { empty: 'لا توجد أوامر تصنيع لدى الغير', onRow: true })}</div>`;
  scvX(page, '#scvl', 'التصنيع لدى الغير');
  bindRows($('#scvl', page), rows, s => location.hash = '#/subcon/' + s.id);
  const n = $('#scvn', page); if (n) n.onclick = () => {
    if (!sups.length) return toast(tr('أضف المورد (المصنّع) أولا'));
    modal(tr('أمر تصنيع لدى الغير'), `<div class="fg">${field('المصنّع', `<select name="party" required>${sups.map(p => opt(p.id, uN(p.name))).join('')}</select>`)}${field('الصنف المصنوع', `<select name="item" required>${items.map(i => opt(i.id, im[i.id])).join('')}</select>`)}
        ${field('الكمية', inp('qty', '', 'type="number" min="0.001" step="any" required'))}${field('سعر الخدمة للوحدة (بلا ضريبة)', inp('price', 0, 'type="number" min="0" step="0.0001"'))}${field('الضريبة %', `<select name="vat">${opt(15, '15', 15)}${opt(0, '0')}</select>`)}
        ${field('صرف المواد من', `<select name="from">${own.map(w => opt(w.id, uN(w.name))).join('')}</select>`)}${field('استلام المنتج في', `<select name="to">${own.map(w => opt(w.id, uN(w.name))).join('')}</select>`)}${field('الموعد', '<input type="date" name="due">')}
        ${field('ملاحظة', inp('note', '', 'maxlength="500"'), 'wide')}</div><p class="small muted">${esc(tr('المواد تؤخذ من قائمة مكوّنات الصنف بكميتها لكل وحدة، ويمكن تعديلها في الأمر قبل الإرسال.'))}</p>`,
      { onOk: async f => { const id = await db.rpc('subcon_save', { p_company: S.cid, p_doc: f }); location.hash = '#/subcon/' + id; } }); };
};
async function scvSubconView(page, id) {
  const s = await db.rpc('subcon_view', { p_id: id }), st = can('stock'), live = ['sent', 'partial'].includes(s.status);
  page.innerHTML = `<div class="head"><div><a href="#/subcon" class="small back">${esc(tr('التصنيع لدى الغير'))}</a><h1>${esc(tr('أمر تصنيع لدى الغير'))} <span class="num">${esc(s.no)}</span> ${scvB(SCV_SC, s.status)}</h1>
      <div class="muted"><span data-nt>${esc(s.supplier)}</span> · <span data-nt>${esc(s.item.code + ' · ' + s.item.name)}</span> · <span class="num">${+s.qty}</span> ${esc(uN(s.item.unit) || '')}</div></div>
      <div class="row" style="gap:6px;flex-wrap:wrap"><button class="btn" id="scvp">${esc(tr('طباعة'))}</button>
        ${st && s.status === 'draft' ? `<button class="btn" id="scve">${esc(tr('تعديل المواد'))}</button>` : ''}${st && ['draft', 'sent', 'partial'].includes(s.status) ? `<button class="btn pri" id="scvs">${esc(tr('إرسال مواد'))}</button>` : ''}
        ${st && live ? `<button class="btn pri" id="scvr">${esc(tr('استلام ما صُنع'))}</button>` : ''}${st && s.sub_wh && !['draft', 'closed', 'cancelled'].includes(s.status) && s.lines.some(l => +l.there > 0) ? `<button class="btn" id="scvb">${esc(tr('مرتجع مواد'))}</button>` : ''}
        ${can('purch') && +s.received > +s.billed && +s.price > 0 ? `<button class="btn" id="scvi">${esc(tr('فاتورة المورد'))}</button>` : ''}${st && !['closed', 'cancelled'].includes(s.status) ? `<button class="btn danger" id="scvc">${esc(tr(s.lines.some(l => +l.sent > 0) ? 'إقفال' : 'إلغاء'))}</button>` : ''}</div></div>
    <div id="scvdoc"><div class="card"><dl class="kv"><dt>${esc(tr('سعر الخدمة للوحدة'))}</dt><dd>${money(s.price)} · ${esc(tr('الضريبة'))} <span class="num">${+s.vat_rate}%</span></dd><dt>${esc(tr('صرف المواد من'))}</dt><dd data-nt>${esc(s.from_name || '')}</dd>
      <dt>${esc(tr('مستودع المصنّع'))}</dt><dd data-nt>${esc(s.sub_name || tr('يُنشأ عند أول إرسال'))}</dd><dt>${esc(tr('استلام المنتج في'))}</dt><dd data-nt>${esc(s.to_name || '')}</dd>
      <dt>${esc(tr('المستلم / المرفوض / المفوتر'))}</dt><dd><span class="num">${+s.received} / ${+s.rejected} / ${+s.billed}</span></dd>${s.due_on ? `<dt>${esc(tr('الموعد'))}</dt><dd>${fdate(s.due_on)}</dd>` : ''}${s.note ? `<dt>${esc(tr('ملاحظة'))}</dt><dd data-nt>${esc(s.note)}</dd>` : ''}</dl></div>
    <div class="card"><h2>${esc(tr('المواد'))}</h2>${tbl([{ t: 'المادة', h: l => `<span class="num">${esc(l.code)}</span> <span data-nt>${esc(l.name)}</span>` }, { t: 'لكل وحدة', r: 1, h: l => scvNum(l.per_unit) }, { t: 'المخطط', r: 1, h: l => scvNum(l.plan) },
      { t: 'أُرسل', r: 1, h: l => scvNum(l.sent) }, { t: 'استُهلك', r: 1, h: l => scvNum(l.used) }, { t: 'أُعيد', r: 1, h: l => scvNum(l.back) }, { t: 'لدى المصنّع', r: 1, h: l => `<b class="num">${+l.there}</b>` }, { t: 'المتاح في المستودع', r: 1, h: l => scvNum(l.avail) }], s.lines, { search: false })}</div>
    <div class="card"><h2>${esc(tr('السجل'))}</h2>${tbl([{ t: 'التاريخ', h: e => fdate(e.date) }, { t: 'الحركة', h: e => esc(tr(SCV_EV[e.kind] || e.kind)) }, { t: 'الكمية', r: 1, h: e => e.qty == null ? '—' : scvNum(e.qty) }, { t: 'القيمة', r: 1, h: e => e.value == null ? '—' : money(e.value) },
      { t: 'بواسطة', h: e => `<span data-nt>${esc(e.by_name || '')}</span>` }], s.events, { empty: 'لا حركات بعد', search: false })}</div></div>`;
  $('#scvp', page).onclick = () => printBlock($('#scvdoc', page), tr('أمر تصنيع لدى الغير') + ' ' + s.no);
  const qtyDlg = (title, key, def, fn) => modal(tr(title), `<div class="tw"><table><thead><tr><th>${esc(tr('المادة'))}</th><th class="r">${esc(tr('الكمية'))}</th></tr></thead><tbody>${s.lines.map(l => `<tr><td data-nt>${esc(l.code + ' · ' + l.name)}</td><td class="r"><input type="number" min="0" step="any" value="${+def(l)}" data-scvq="${l.item}" style="width:110px" aria-label="${esc(tr('الكمية'))}"></td></tr>`).join('')}</tbody></table></div>${field('التاريخ', `<input type="date" name="d" value="${today()}" max="${today()}">`)}`,
    { onOk: async (f, d) => { const lines = $$('[data-scvq]', $('#dlg')).map(x => ({ item: x.dataset.scvq, qty: +x.value || 0 })).filter(x => x.qty > 0); await fn(lines, f.d); toast(tr('تم الحفظ')); route(); } });
  const on = (sel, fn) => { const b = $(sel, page); if (b) b.onclick = fn; };
  on('#scvs', () => qtyDlg('إرسال مواد', 'send', l => Math.max(+l.plan - +l.sent, 0), (lines, d) => db.rpc('subcon_send', { p_id: id, p_lines: lines, p_date: d })));
  on('#scvb', () => qtyDlg('مرتجع مواد', 'back', l => +l.there, (lines, d) => db.rpc('subcon_return', { p_id: id, p_lines: lines, p_date: d })));
  on('#scve', () => modal(tr('تعديل المواد'), `<div class="tw"><table><thead><tr><th>${esc(tr('المادة'))}</th><th class="r">${esc(tr('لكل وحدة'))}</th></tr></thead><tbody>${s.lines.map(l => `<tr><td data-nt>${esc(l.code + ' · ' + l.name)}</td><td class="r"><input type="number" min="0.000001" step="any" value="${+l.per_unit}" data-scvu="${l.item}" style="width:110px" aria-label="${esc(tr('لكل وحدة'))}"></td></tr>`).join('')}</tbody></table></div>`,
    { onOk: async () => { await db.rpc('subcon_save', { p_company: S.cid, p_doc: { id, party: s.party_id, item: s.item_id, qty: s.qty, price: s.price, vat: s.vat_rate, from: s.from_wh, to: s.to_wh, due: s.due_on || '', note: s.note || '', lines: $$('[data-scvu]', $('#dlg')).map(x => ({ item: x.dataset.scvu, per_unit: +x.value })) } }); route(); } }));
  on('#scvr', () => modal(tr('استلام ما صُنع'), `<div class="fg">${field('الكمية السليمة', inp('good', Math.max(+s.qty - +s.received - +s.rejected, 0), 'type="number" min="0" step="any"'))}${field('المرفوضة', inp('rejected', 0, 'type="number" min="0" step="any"'))}
      ${field('التاريخ', `<input type="date" name="date" value="${today()}" max="${today()}">`)}${field('الدفعة', inp('batch', '', 'maxlength="60"'))}${s.item.track_expiry ? field('تاريخ الانتهاء', '<input type="date" name="expiry">') : ''}</div>
    <p class="small muted">${esc(tr('تُستهلك المواد لكل وحدة مصنوعة (السليمة والمرفوضة) من مستودع المصنّع، وتُحمّل تكلفة المرفوض على السليم.'))}</p>`,
    { onOk: async f => { const r = await db.rpc('subcon_receive', { p_id: id, p_doc: f }); toast(tr('تكلفة الوحدة') + ': ' + (r.unit_cost == null ? '—' : r.unit_cost)); route(); } }));
  on('#scvi', () => modal(tr('فاتورة المورد'), `${field('رقم فاتورة المورد', inp('ref', '', 'maxlength="60"'))}${field('التاريخ', `<input type="date" name="d" value="${today()}" max="${today()}">`)}<p class="small muted">${esc(tr('الكمية المستلمة غير المفوترة'))}: <b class="num">${+s.received - +s.billed}</b> × ${money(s.price)}</p>`,
    { onOk: async f => { const b = await db.rpc('subcon_bill', { p_id: id, p_ref: f.ref, p_date: f.d }); toast(tr('سُجّلت فاتورة المورد')); location.hash = '#/purchases/' + b; } }));
  on('#scvc', () => modal(tr('إقفال أو إلغاء الأمر'), field('السبب', inp('r', '', 'required maxlength="300"'), 'wide'), { onOk: async f => { await db.rpc('subcon_close', { p_id: id, p_cancel: !s.lines.some(l => +l.sent > 0), p_reason: f.r }); route(); } }));
}

/* ---------- finite schedule and Gantt chart ---------- */
VIEWS['#/mfgsched'] = async (page, arg, q) => {
  if (!can('stock')) return scvDeny(page);
  const nd = +((q && q.get('d')) || 30), run = q && q.get('run');
  const [r0, runs] = await Promise.all([run ? db.get('mfg_sched_runs', { id: 'eq.' + run }).then(x => x[0] && x[0].data) : db.rpc('mfg_finite', { p_company: S.cid, p_days: nd }), db.get('mfg_sched_runs', { company_id: 'eq.' + S.cid, select: 'id,created_at,by_name,note,late,days', order: 'created_at.desc', limit: 20 }).catch(() => [])]);
  const r = r0 || { orders: [], ops: [], load: [], centers: [], from: today(), days: nd, late: 0 };
  const days = Array.from({ length: +r.days + 1 }, (_, i) => addDays(r.from, i)), used = new Set(r.ops.map(o => o.day));
  const shown = days.filter(d => used.has(d)).length ? days.slice(0, Math.max(...days.map((d, i) => used.has(d) ? i : 0)) + 1) : days.slice(0, 7);
  const cell = {}; r.ops.forEach(o => { const k = o.mo + '|' + o.day; cell[k] = (cell[k] || 0) + +o.h; });
  const ld = {}; r.load.forEach(x => ld[x.center + '|' + x.day] = +x.h);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('جدولة الطاقة المحدودة'))}</h1><div class="muted">${esc(tr('كل أمر مفتوح بأولويته ثم موعده، مرحلة بعد مرحلة، على ساعات الآلات والعمال المتاحة فعلا في كل مركز كل يوم. لا يتجاوز يوم طاقة مركزه، فيتأخر ما لا يتسع.'))}</div></div>
      <div class="row" style="gap:6px;flex-wrap:wrap">${run ? `<a class="btn" href="#/mfgsched">${esc(tr('الجدول الحالي'))}</a>` : `<select id="scvd" style="width:auto" aria-label="${esc(tr('الفترة'))}">${[14, 30, 60, 90, 180].map(n => opt(n, arCount(n, 'يوم'), nd)).join('')}</select><button class="btn" id="scvsv">${esc(tr('حفظ نسخة من الجدول'))}</button>`}${scvXBtn()}<a class="btn" href="#/workcenters">${esc(tr('مراكز العمل'))}</a><button class="btn" id="scvcap">${esc(tr('الطاقة والأعباء'))}</button></div></div>
    ${run ? `<div class="note">${esc(tr('نسخة محفوظة'))} · ${fdate(saT((runs.find(x => x.id === run) || {}).created_at).slice(0, 10))}</div>` : ''}${+r.late ? `<div class="note bad">${esc(tr('أوامر تنتهي بعد موعدها'))}: <b class="num">${r.late}</b></div>` : ''}
    <div id="scvg"><div class="card"><h2>${esc(tr('مخطط جانت للأوامر'))}</h2>${r.orders.length ? `<div class="tw"><table class="mpgrid"><thead><tr><th>${esc(tr('الأمر'))}</th>${shown.map(d => `<th class="r"><span class="num">${d.slice(5)}</span></th>`).join('')}</tr></thead><tbody>
      ${r.orders.map(o => `<tr><td><b class="num">${esc(o.no)}</b> <span class="small" data-nt>${esc(o.item)}</span>${o.late ? ' ' + bdg('متأخر', 'bad') : ''}${o.beyond ? ' ' + bdg('خارج الفترة', 'wait') : ''}${+o.prio ? ` <span class="small muted">${esc(tr('أولوية'))} <span class="num">${o.prio}</span></span>` : ''}</td>
        ${shown.map(d => { const h = cell[o.id + '|' + d]; return `<td class="r">${h ? `<span class="mpc ${o.late ? 'over' : 'full'}" title="${esc(d)}: ${r2(h)}"><span class="num">${r2(h)}</span></span>` : o.due === d ? '<span class="bad" title="' + esc(tr('الموعد')) + '">◆</span>' : '<span class="muted">·</span>'}</td>`; }).join('')}</tr>`).join('')}</tbody></table></div>` : `<div class="note">${esc(tr('لا أوامر إنتاج مفتوحة لها مسار تصنيع'))}</div>`}
      <p class="small muted">${esc(tr('الرقم في الخانة = ساعات العمل على الأمر ذلك اليوم، و◆ = موعد التسليم.'))}</p></div>
    <div class="card"><h2>${esc(tr('حمل المراكز (ساعات مستخدمة من الطاقة)'))}</h2>${r.centers.length ? `<div class="tw"><table class="mpgrid"><thead><tr><th>${esc(tr('المركز'))}</th>${shown.map(d => `<th class="r"><span class="num">${d.slice(5)}</span></th>`).join('')}</tr></thead><tbody>
      ${r.centers.map(c => `<tr><td><b>${esc(uN(c.name))}</b><div class="small muted"><span class="num">${+c.hd}</span> ${esc(tr('ساعة'))}${c.crew ? ` · <span class="num">${+c.crew}</span> ${esc(tr('عامل'))}` : ''}</div></td>${shown.map(d => { const h = ld[c.id + '|' + d] || 0; return `<td class="r">${h ? `<span class="mpc ${h >= +c.hd - 0.01 ? 'full' : ''}"><span class="num">${r2(h)}</span></span>` : '<span class="muted">·</span>'}</td>`; }).join('')}</tr>`).join('')}</tbody></table></div>` : `<div class="note">${esc(tr('لا مراكز عمل'))}</div>`}</div>
    <div class="card"><h2>${esc(tr('الأوامر'))}</h2>${tbl([{ t: 'الأمر', h: o => `<span class="num">${esc(o.no)}</span>` }, { t: 'الصنف', h: o => `<span data-nt>${esc(o.item)}</span>` }, { t: 'الكمية', r: 1, h: o => scvNum(o.qty) }, { t: 'الأولوية', r: 1, h: o => `<span class="num">${o.prio}</span>` },
      { t: 'الموعد', h: o => o.due ? fdate(o.due) : '—' }, { t: 'يبدأ', h: o => o.start ? fdate(o.start) : '—' }, { t: 'ينتهي', h: o => o.end ? fdate(o.end) : '—' }, { t: '', h: o => run ? '' : `<button type="button" class="btn sm" data-scvm="${o.id}">${esc(tr('الموعد والأولوية'))}</button>` }], r.orders, { empty: 'لا أوامر' })}</div></div>
    ${runs.length ? `<div class="card"><h2>${esc(tr('النسخ المحفوظة'))}</h2>${tbl([{ t: 'التاريخ', h: x => `<a href="#/mfgsched?run=${x.id}">${fdate(saT(x.created_at).slice(0, 10))}</a>` }, { t: 'الأيام', r: 1, h: x => `<span class="num">${x.days}</span>` }, { t: 'المتأخر', r: 1, h: x => `<span class="num">${x.late}</span>` },
      { t: 'بواسطة', h: x => `<span data-nt>${esc(x.by_name || '')}</span>` }, { t: 'ملاحظة', h: x => `<span data-nt>${esc(x.note || '')}</span>` }], runs, { search: false })}</div>` : ''}`;
  scvX(page, '#scvg', 'جدولة الطاقة المحدودة');
  const dd = $('#scvd', page); if (dd) dd.onchange = e => location.hash = '#/mfgsched?d=' + e.target.value;
  const sv = $('#scvsv', page); if (sv) sv.onclick = () => modal(tr('حفظ نسخة من الجدول'), field('ملاحظة', inp('n', '', 'maxlength="300"'), 'wide'), { onOk: async f => { await db.rpc('mfg_sched_save', { p_company: S.cid, p_days: nd, p_note: f.n }); toast(tr('تم الحفظ')); route(); } });
  $$('[data-scvm]', page).forEach(b => b.onclick = async () => { const [o] = await db.get('production_orders', { id: 'eq.' + b.dataset.scvm, select: 'id,no,due_on,sched_prio,planned_date' });
    modal(tr('الموعد والأولوية') + ' · ' + o.no, `<div class="fg">${field('موعد التسليم', `<input type="date" name="d" value="${esc(o.due_on || '')}" min="${esc(o.planned_date)}">`)}${field('الأولوية (0 عادي، 9 الأعلى)', inp('p', o.sched_prio, 'type="number" min="0" max="9"'))}</div>`,
      { onOk: async f => { await db.rpc('mo_sched_set', { p_mo: o.id, p_due: f.d || null, p_prio: +f.p || 0 }); route(); } }); });
  $('#scvcap', page).onclick = () => scvCapacity().catch(e => toast(e.message));
};
// workers at each centre, overhead rates, and the crew / machines of each routing step
async function scvCapacity() {
  const [wcs, steps] = await Promise.all([db.get('work_centers', { company_id: 'eq.' + S.cid, order: 'code' }), db.get('routing_steps', { company_id: 'eq.' + S.cid, order: 'seq', select: 'id,name,seq,work_center_id,crew,machines,minutes,bom_id' })]);
  const wn = {}; wcs.forEach(w => wn[w.id] = w.name);
  modal(tr('الطاقة والأعباء'), `<h3>${esc(tr('المراكز'))}</h3><div class="tw"><table><thead><tr><th>${esc(tr('المركز'))}</th><th class="r">${esc(tr('ساعات اليوم'))}</th><th class="r">${esc(tr('العمال المتاحون'))}</th><th class="r">${esc(tr('عبء ساعة الآلة'))}</th><th class="r">${esc(tr('عبء ساعة العمل'))}</th></tr></thead><tbody>
      ${wcs.map(w => `<tr><td data-nt>${esc(w.name)}</td><td class="r num">${+w.hours_per_day}</td><td class="r"><input type="number" min="0" step="0.5" value="${w.crew_avail ?? ''}" data-scvw="${w.id}" data-k="crew_avail" style="width:80px" aria-label="${esc(tr('العمال المتاحون'))}"></td>
        <td class="r"><input type="number" min="0" step="0.01" value="${+w.oh_mach}" data-scvw="${w.id}" data-k="oh_mach" style="width:90px" aria-label="${esc(tr('عبء ساعة الآلة'))}"></td><td class="r"><input type="number" min="0" step="0.01" value="${+w.oh_lab}" data-scvw="${w.id}" data-k="oh_lab" style="width:90px" aria-label="${esc(tr('عبء ساعة العمل'))}"></td></tr>`).join('')}</tbody></table></div>
    <h3>${esc(tr('مراحل المسارات'))}</h3><div class="tw"><table><thead><tr><th>${esc(tr('المرحلة'))}</th><th>${esc(tr('المركز'))}</th><th class="r">${esc(tr('عمال المرحلة'))}</th><th class="r">${esc(tr('الآلات'))}</th></tr></thead><tbody>
      ${steps.map(s => `<tr><td data-nt>${esc(s.name)}</td><td data-nt>${esc(wn[s.work_center_id] || '')}</td><td class="r"><input type="number" min="0.5" step="0.5" value="${+s.crew}" data-scvs="${s.id}" data-k="crew" style="width:80px" aria-label="${esc(tr('عمال المرحلة'))}"></td><td class="r"><input type="number" min="0" step="0.5" value="${+s.machines}" data-scvs="${s.id}" data-k="machines" style="width:80px" aria-label="${esc(tr('الآلات'))}"></td></tr>`).join('')}</tbody></table></div>
    <p class="small muted">${esc(tr('العمال المتاحون فارغ = غير محدود. العبء يُحمَّل على الأمر حسب ساعات الآلة وساعات العمل في المرحلة عندما تكون تكلفة المسار «المخطط» أو «الفعلي». المعدلات تحددها المنشأة من موازنة أعبائها.'))}</p>`,
    { wide: true, onOk: async () => { const dl = $('#dlg'), wp = {}, sp = {};
      $$('[data-scvw]', dl).forEach(x => { (wp[x.dataset.scvw] = wp[x.dataset.scvw] || {})[x.dataset.k] = x.value === '' ? null : +x.value; });
      $$('[data-scvs]', dl).forEach(x => { (sp[x.dataset.scvs] = sp[x.dataset.scvs] || {})[x.dataset.k] = +x.value; });
      for (const [id, p] of Object.entries(wp)) await db.upd('work_centers', { id: 'eq.' + id }, p);
      for (const [id, p] of Object.entries(sp)) await db.upd('routing_steps', { id: 'eq.' + id }, p);
      toast(tr('تم الحفظ')); route(); } });
}

/* ---------- standard costs, variances and overhead absorption ---------- */
VIEWS['#/mfgcost'] = async (page, arg, q) => {
  if (!(has('owner', 'admin', 'finance') || can('je') || can('reports'))) return scvDeny(page);
  const t = (q && q.get('t')) || 'cards', [from, to] = scvPeriod(q);
  const head = `<div class="head"><div><h1>${esc(tr('تكاليف التصنيع المعيارية'))}</h1><div class="muted">${esc(tr('بطاقة تكلفة معيارية لكل صنف مصنّع بتاريخ سريانها، وانحرافات كل أمر عنها، وتحميل الأعباء بمعدل ساعة الآلة وساعة العمل مقابل الأعباء الفعلية في الدفاتر.'))}</div></div><div class="row">${scvXBtn()}${scvSetBtn()}</div></div>
    ${scvTabs('#/mfgcost', [['cards', 'البطاقات المعيارية'], ['var', 'الانحرافات'], ['oh', 'تحميل الأعباء']], t)}`;
  if (t === 'cards') {
    const rows = await db.rpc('std_cards', { p_company: S.cid });
    page.innerHTML = head + `<div class="card" id="scvt"><div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:8px"><h2 style="margin:0">${esc(tr('البطاقات'))}</h2><button class="btn pri" id="scvcs">${esc(tr('اعتماد بطاقات للمحدد'))}</button></div>
      ${tbl([{ t: '', h: r => `<input type="checkbox" data-scvi="${r.item}" aria-label="${esc(tr('اختيار'))}" ${r.card ? '' : 'checked'}>` }, { t: 'الصنف', h: r => `<span class="num">${esc(r.code)}</span> <span data-nt>${esc(r.name)}</span>` },
        { t: 'المعيارية السارية', r: 1, h: r => r.card ? `${money(r.card.total)}<div class="small muted">${esc(tr('من'))} ${fdate(r.card.valid_from)}</div>` : bdg('بلا بطاقة', 'wait') },
        { t: 'مواد', r: 1, h: r => r.card ? money(r.card.material) : '—' }, { t: 'تشغيل', r: 1, h: r => r.card ? money(r.card.conversion) : '—' }, { t: 'إضافي', r: 1, h: r => r.card ? money(r.card.extra) : '—' },
        { t: 'المحسوبة اليوم', r: 1, h: r => r.now ? `${money(r.now.total)}${r.card && Math.abs(+r.now.total - +r.card.total) > 0.005 ? ' ' + bdg('تغيّرت', 'info') : ''}` : '—' }], rows, { empty: 'لا أصناف مصنّعة لها قائمة مواد' })}
      <p class="small muted">${esc(tr('المواد بسعر بطاقتها المعيارية إن وُجدت، وإلا التكلفة المعيارية في بطاقة الصنف، وإلا سعر الشراء. التشغيل = دقائق المسار × (أجر ساعة المركز + الأعباء) لكل وحدة. البطاقة الجديدة تحل محل السابقة من تاريخ سريانها، والسابقة تبقى في السجل.'))}</p></div>`;
    $('#scvcs', page).onclick = () => { const ids = $$('[data-scvi]', page).filter(x => x.checked).map(x => x.dataset.scvi); if (!ids.length) return toast(tr('حدد صنفا واحدا على الأقل'));
      modal(tr('اعتماد بطاقات معيارية'), `<div class="fg">${field('تسري من', `<input type="date" name="d" value="${today()}" required>`)}${field('ملاحظة', inp('n', '', 'maxlength="300"'), 'wide')}</div><p>${esc(tr('عدد الأصناف'))}: <b class="num">${ids.length}</b></p>`,
        { onOk: async f => { const n = await db.rpc('std_card_set', { p_company: S.cid, p_items: ids, p_from: f.d, p_note: f.n }); toast(tr('اعتُمدت البطاقات') + ': ' + n); route(); } }); };
    return scvX(page, '#scvt', 'البطاقات المعيارية');
  }
  if (t === 'var') {
    const r = await db.rpc('std_variance', { p_company: S.cid, p_from: from, p_to: to }), x = r.totals;
    const vc = v => `<span class="num ${+v > 0.005 ? 'bad' : +v < -0.005 ? 'ok' : ''}">${money(v)}</span>`;
    page.innerHTML = head + scvPForm(from, to) + `<div class="grid" style="margin-bottom:12px">${scvKpi('المعياري', money(x.std))}${scvKpi('الفعلي', money(x.actual))}${scvKpi('الانحراف الكلي', vc(x.total), esc(tr('موجب = غير ملائم')))}
        ${scvKpi('انحراف سعر المواد', vc(x.price))}${scvKpi('انحراف كمية المواد', vc(x.usage))}${scvKpi('انحراف كفاءة التشغيل', vc(x.eff))}${scvKpi('انحراف إنفاق التشغيل', vc(x.spend))}</div>
      ${+r.no_card ? `<div class="note">${esc(tr('أوامر بلا بطاقة معيارية في تاريخها'))}: <b class="num">${r.no_card}</b></div>` : ''}
      <div class="card" id="scvt">${tbl([{ t: 'الأمر', h: o => `<span class="num">${esc(o.no)}</span><div class="small muted">${fdate(o.done_on)}</div>` }, { t: 'الصنف', h: o => `<span data-nt>${esc(o.name)}</span>` }, { t: 'السليم', r: 1, h: o => scvNum(o.good) },
        { t: 'المعياري', r: 1, h: o => money(o.std_total) }, { t: 'الفعلي', r: 1, h: o => money(o.actual) }, { t: 'السعر', r: 1, h: o => vc(o.price_var) }, { t: 'الكمية', r: 1, h: o => vc(o.usage_var) }, { t: 'الكفاءة', r: 1, h: o => vc(o.eff_var) }, { t: 'الإنفاق', r: 1, h: o => vc(o.spend_var) }, { t: 'الكلي', r: 1, h: o => `<b>${vc(o.total_var)}</b>` }],
        r.rows, { empty: 'لا أوامر منتهية في الفترة', onRow: true })}
      <p class="small muted">${esc(tr('السعر = القيمة الفعلية للمواد − الكمية الفعلية × السعر المعياري. الكمية = (الفعلية − المعيارية للسليم) × السعر المعياري. الكفاءة = (الساعات الفعلية − المعيارية) × المعدل المعياري. الإنفاق = تكلفة التشغيل المحمّلة − الساعات الفعلية × المعدل المعياري. تقرير للإدارة، ولا يُرحَّل قيد.'))}</p></div>`;
    scvPBind(page, '#/mfgcost?t=var');
    if (typeof svSnapCard === 'function') await svSnapCard(page, from, to).catch(() => {});   // 0341: a period kept as it stood
    bindRows($('#scvt', page), r.rows, o => modal(o.no + ' · ' + uN(o.name), tbl([{ t: 'المادة', h: l => `<span data-nt>${esc(l.code + ' · ' + l.name)}</span>` }, { t: 'المعيارية', r: 1, h: l => scvNum(l.std_qty) }, { t: 'الفعلية', r: 1, h: l => scvNum(l.act_qty) },
      { t: 'السعر المعياري', r: 1, h: l => money(l.std_price) }, { t: 'القيمة الفعلية', r: 1, h: l => money(l.act_value) }, { t: 'انحراف السعر', r: 1, h: l => vc(l.price_var) }, { t: 'انحراف الكمية', r: 1, h: l => vc(l.usage_var) }], o.lines, { search: false }), { wide: true }));
    return scvX(page, '#scvt', 'انحرافات التكلفة المعيارية');
  }
  const r = await db.rpc('mfg_oh_report', { p_company: S.cid, p_from: from, p_to: to });
  page.innerHTML = head + scvPForm(from, to) + `<div class="grid" style="margin-bottom:12px">${scvKpi('ساعات الآلات', `<span class="num">${+r.mach_h}</span>`)}${scvKpi('ساعات العمل', `<span class="num">${+r.lab_h}</span>`)}${scvKpi('الأعباء المحمّلة', money(r.absorbed))}
      ${scvKpi('الأعباء الفعلية في الدفاتر', r.actual == null ? `<span class="small">${esc(tr('اختر حساباتها في الإعدادات'))}</span>` : money(r.actual))}${scvKpi('أعباء غير محمّلة (+) / محمّلة بالزيادة (−)', r.under == null ? '—' : money(r.under), '', r.under > 0 ? 'bad' : '')}</div>
    <div class="card" id="scvt">${tbl([{ t: 'المركز', h: x => `<b data-nt>${esc(x.name)}</b>` }, { t: 'عبء ساعة الآلة', r: 1, h: x => money(x.oh_mach) }, { t: 'عبء ساعة العمل', r: 1, h: x => money(x.oh_lab) }, { t: 'ساعات الآلات', r: 1, h: x => `<span class="num">${+x.mach_h}</span>` },
      { t: 'ساعات العمل', r: 1, h: x => `<span class="num">${+x.lab_h}</span>` }, { t: 'المحمّل', r: 1, h: x => money(x.absorbed) }], r.rows, { empty: 'لا مراكز عمل' })}
      <p class="small muted">${esc(tr('المحمّل من الأوقات المسجلة على مراحل الأوامر في الفترة. الفرق مع الدفاتر يعالجه المحاسب عند الإقفال (للتحقق مع المحاسب).'))}</p></div>`;
  scvPBind(page, '#/mfgcost?t=oh'); scvSetBind(page);
  return scvX(page, '#scvt', 'تحميل الأعباء');
};

/* ---------- batch quality certificates ---------- */
VIEWS['#/batchcerts'] = async (page, arg) => {
  if (!(can('stock') || can('sales'))) return scvDeny(page);
  const [rows, items, custs, mos] = await Promise.all([db.get('batch_certs', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 300 }), db.get('items', { company_id: 'eq.' + S.cid, select: 'id,code,name,unit', order: 'code' }),
    db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.customer', select: 'id,name', order: 'name' }).catch(() => []), can('stock') ? db.get('production_orders', { company_id: 'eq.' + S.cid, status: 'in.(done,closed)', select: 'id,no,item_id,batch', order: 'done_on.desc', limit: 200 }).catch(() => []) : []]);
  const im = {}, cm = {}; items.forEach(i => im[i.id] = i); custs.forEach(c => cm[c.id] = c.name);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('شهادات جودة الدفعات'))}</h1><div class="muted">${esc(tr('شهادة تحليل لكل دفعة منتجة: الخصائص المفحوصة ومواصفتها ونتيجتها، يعدّها موظف الجودة ويعتمدها شخص آخر، وتُطبع للعميل.'))}</div></div>
      <div class="row">${scvXBtn()}${can('stock') ? `<button class="btn pri" id="scvcn">+ ${esc(tr('شهادة من أمر إنتاج'))}</button>` : ''}</div></div>
    <div class="card" id="scvt">${tbl([{ t: 'الرقم', h: c => `<span class="num">${esc(c.no)}</span>` }, { t: 'الصنف', h: c => `<span data-nt>${esc(im[c.item_id] ? im[c.item_id].code + ' · ' + im[c.item_id].name : '')}</span>` }, { t: 'الدفعة', h: c => `<span class="num">${esc(c.batch || '—')}</span>` },
      { t: 'الإنتاج', h: c => c.made_on ? fdate(c.made_on) : '—' }, { t: 'العميل', h: c => `<span data-nt>${esc(cm[c.party_id] || '')}</span>` }, { t: 'الحالة', h: c => scvB(SCV_CT, c.status) }], rows, { empty: 'لا توجد شهادات', onRow: true })}</div>`;
  scvX(page, '#scvt', 'شهادات جودة الدفعات');
  const edit = (c, d0) => { const v = c || d0, ls = v.lines || [];
    const dlg = modal(tr(c ? 'تعديل الشهادة' : 'شهادة جودة دفعة'), `<div class="fg">${field('الدفعة', inp('batch', v.batch || '', 'maxlength="60"'))}${field('تاريخ الإنتاج', `<input type="date" name="made_on" value="${esc(v.made_on || '')}">`)}${field('تاريخ الانتهاء', `<input type="date" name="expiry" value="${esc(v.expiry || '')}">`)}
        ${field('الكمية', inp('qty', v.qty ?? '', 'type="number" min="0" step="any"'))}${field('العميل (اختياري)', `<select name="party">${none(v.party_id || '')}${custs.map(p => opt(p.id, uN(p.name), v.party_id || '')).join('')}</select>`)}</div>
      <div class="tw"><table><thead><tr><th>${esc(tr('الخاصية'))}</th><th>${esc(tr('المواصفة'))}</th><th>${esc(tr('طريقة الفحص'))}</th><th>${esc(tr('النتيجة'))}</th><th>${esc(tr('مطابق'))}</th></tr></thead><tbody id="scvls">
        ${[...ls, {}, {}].map((l, i) => `<tr data-scvl="${i}"><td><input name="lp${i}" value="${esc(l.p || '')}" maxlength="200" aria-label="${esc(tr('الخاصية'))}"></td><td><input name="ls${i}" value="${esc(l.spec || '')}" maxlength="200" aria-label="${esc(tr('المواصفة'))}"></td>
          <td><input name="lm${i}" value="${esc(l.method || '')}" maxlength="200" aria-label="${esc(tr('طريقة الفحص'))}"></td><td><input name="lr${i}" value="${esc(l.result || '')}" maxlength="200" aria-label="${esc(tr('النتيجة'))}"></td><td><input type="checkbox" name="lo${i}" style="width:auto" ${l.ok ? 'checked' : ''} aria-label="${esc(tr('مطابق'))}"></td></tr>`).join('')}</tbody></table></div>
      ${field('الخلاصة', inp('conclusion', v.conclusion || '', 'maxlength="500"'), 'wide')}`,
      { wide: true, onOk: async f => { const lines = $$('[data-scvl]', $('#dlg')).map(tr0 => { const i = tr0.dataset.scvl; return { p: f['lp' + i], spec: f['ls' + i], method: f['lm' + i], result: f['lr' + i], ok: !!f['lo' + i] }; }).filter(l => (l.p || '').trim());
        await db.rpc('coa_save', { p_company: S.cid, p_doc: { id: c ? c.id : null, mo: c ? '' : d0.mo, item: v.item_id || v.item, batch: f.batch, made_on: f.made_on, expiry: f.expiry, qty: f.qty, party: f.party, conclusion: f.conclusion, lines } }); toast(tr('تم الحفظ')); route(); } });
    return dlg; };
  const nb = $('#scvcn', page); if (nb) nb.onclick = () => { if (!mos.length) return toast(tr('لا أوامر إنتاج منتهية'));
    modal(tr('شهادة من أمر إنتاج'), field('أمر الإنتاج', `<select name="mo">${mos.map(m => opt(m.id, m.no + ' · ' + (im[m.item_id] ? uN(im[m.item_id].name) : '') + (m.batch ? ' · ' + m.batch : ''))).join('')}</select>`),
      { ok: 'متابعة', onOk: async f => { const d0 = await db.rpc('coa_from_mo', { p_mo: f.mo }); if (+d0.fails) toast(tr('في فحوصات هذه الدفعة نتيجة غير مطابقة')); setTimeout(() => edit(null, d0), 0); } }); };
  bindRows($('#scvt', page), rows, c => { const it = im[c.item_id] || {};
    const d = modal(c.no, `<div id="scvcd"><h2 style="text-align:center">${esc(tr('شهادة جودة الدفعة'))}<div class="small muted">Certificate of Analysis</div></h2><dl class="kv"><dt>${esc(tr('رقم الشهادة'))}</dt><dd class="num">${esc(c.no)}</dd><dt>${esc(tr('الصنف'))}</dt><dd data-nt>${esc((it.code || '') + ' · ' + (it.name || ''))}</dd>
        <dt>${esc(tr('الدفعة'))}</dt><dd class="num">${esc(c.batch || '—')}</dd><dt>${esc(tr('تاريخ الإنتاج'))}</dt><dd>${c.made_on ? fdate(c.made_on) : '—'}</dd><dt>${esc(tr('تاريخ الانتهاء'))}</dt><dd>${c.expiry ? fdate(c.expiry) : '—'}</dd>
        <dt>${esc(tr('الكمية'))}</dt><dd>${c.qty == null ? '—' : scvNum(c.qty) + ' ' + esc(uN(it.unit) || '')}</dd>${c.party_id ? `<dt>${esc(tr('العميل'))}</dt><dd data-nt>${esc(cm[c.party_id] || '')}</dd>` : ''}</dl>
      <div class="tw"><table><thead><tr><th>${esc(tr('الخاصية'))}</th><th>${esc(tr('المواصفة'))}</th><th>${esc(tr('طريقة الفحص'))}</th><th>${esc(tr('النتيجة'))}</th><th>${esc(tr('الحكم'))}</th></tr></thead><tbody>${c.lines.map(l => `<tr><td data-nt>${esc(l.p)}</td><td data-nt>${esc(l.spec)}</td><td data-nt>${esc(l.method)}</td><td data-nt>${esc(l.result)}</td><td>${l.ok ? bdg('مطابق', 'ok') : bdg('غير مطابق', 'bad')}</td></tr>`).join('')}</tbody></table></div>
      ${c.conclusion ? `<p><b>${esc(tr('الخلاصة'))}:</b> <span data-nt>${esc(c.conclusion)}</span></p>` : ''}<div class="row" style="justify-content:space-between;gap:16px;margin-top:12px;flex-wrap:wrap"><div>${esc(tr('أعدّها'))}: <b data-nt>${esc(c.prepared_name || '')}</b></div>
      <div>${esc(tr('اعتمدها'))}: <b data-nt>${esc(c.approved_name || '—')}</b>${c.approved_at ? ' · ' + fdate(saT(c.approved_at).slice(0, 10)) : ''}</div></div>${c.status === 'void' ? `<p class="bad">${esc(tr('ملغاة'))}: <span data-nt>${esc(c.void_reason || '')}</span></p>` : ''}</div>
      <div class="row" style="gap:6px;flex-wrap:wrap;margin-top:10px"><button type="button" class="btn" id="scvcp">${esc(tr('طباعة'))}</button>${c.status === 'draft' && can('stock') ? `<button type="button" class="btn" id="scvce">${esc(tr('تعديل'))}</button>` : ''}
        ${c.status === 'draft' && (has('owner', 'admin') || can('stockadj')) ? `<button type="button" class="btn pri" id="scvca">${esc(tr('اعتماد'))}</button>` : ''}${c.status !== 'void' && (has('owner', 'admin') || can('stockadj')) ? `<button type="button" class="btn danger" id="scvcv">${esc(tr('إلغاء الشهادة'))}</button>` : ''}</div>`, { wide: true, ok: 'إغلاق' });
    $('#scvcp', d).onclick = () => printBlock($('#scvcd', d), tr('شهادة جودة الدفعة') + ' ' + c.no);
    const e = $('#scvce', d); if (e) e.onclick = () => { d.close(); setTimeout(() => edit(c, null), 0); };
    const a = $('#scvca', d); if (a) a.onclick = async () => { try { await db.rpc('coa_approve', { p_id: c.id }); d.close(); toast(tr('اعتُمدت الشهادة')); route(); } catch (er) { toast(er.message); } };
    const v = $('#scvcv', d); if (v) v.onclick = () => { d.close(); setTimeout(() => modal(tr('إلغاء الشهادة'), field('السبب', inp('r', '', 'required maxlength="300"'), 'wide'), { onOk: async f => { await db.rpc('coa_void', { p_id: c.id, p_reason: f.r }); route(); } }), 0); }; });
};

/* ---------- drivers: where they are, and cash on delivery ---------- */
VIEWS['#/drivers'] = async (page, arg, q) => {
  if (!(can('sales') || can('stock') || has('owner', 'admin', 'finance'))) return scvDeny(page);
  const disp = has('owner', 'admin') || can('stock');   // who dispatches: sees the drivers' positions (driver_where / driver_track)
  const t = (q && q.get('t')) === 'cod' || !disp ? 'cod' : 'now';
  const head = `<div class="head"><div><h1>${esc(tr('المندوبون والتحصيل عند التسليم'))}</h1><div class="muted">${esc(tr('آخر موقع لكل مندوب أثناء التوصيل، وما معه من تحصيل، وتسوية النقد عند تسليمه.'))}</div></div><div class="row">${scvXBtn()}${scvSetBtn()}</div></div>
    ${scvTabs('#/drivers', [...(disp ? [['now', 'المندوبون الآن']] : []), ...(can('sales') || has('owner', 'admin', 'finance') ? [['cod', 'التحصيل والتسوية']] : [])], t)}`;
  if (t === 'now') {
    const [rows, cfg] = await Promise.all([db.rpc('driver_where', { p_company: S.cid }), db.rpc('scmc_settings_get', { p_company: S.cid })]);
    const ago = at => { const m = Math.round((Date.now() - new Date(at)) / 6e4); return m < 60 ? m + ' ' + tr('دقيقة') : Math.round(m / 60) + ' ' + tr('ساعة'); };
    page.innerHTML = head + `${cfg.track_on ? '' : `<div class="note">${esc(tr('مشاركة موقع المندوبين غير مفعّلة. فعّلها من الإعدادات إن أردت.'))}</div>`}
      <div class="card" id="scvt">${tbl([{ t: 'المندوب', h: x => `<b data-nt>${esc(x.name)}</b>${x.phone ? ` <a href="tel:${esc(x.phone)}" class="small num">${esc(x.phone)}</a>` : ''}` }, { t: 'خارجة', r: 1, h: x => `<span class="num">${x.out}</span>` },
        { t: 'سُلّمت اليوم', r: 1, h: x => `<span class="num">${x.done_today}</span>` }, { t: 'تعذرت', r: 1, h: x => `<span class="num ${+x.failed_today ? 'bad' : ''}">${x.failed_today}</span>` }, { t: 'تحصيل معه', r: 1, h: x => money(x.cod_held) },
        { t: 'آخر موقع', h: x => x.last ? `<a href="https://www.google.com/maps?q=${+x.last.lat},${+x.last.lng}" target="_blank" rel="noopener noreferrer">${esc(tr('الخريطة'))}</a> <span class="small muted">${esc(tr('قبل'))} ${esc(ago(x.last.at))}</span>` : '—' },
        { t: '', h: x => `<button type="button" class="btn sm" data-scvtr="${x.emp}">${esc(tr('مسار اليوم'))}</button>` }], rows, { empty: 'لا مندوبين لديهم توصيلات اليوم' })}</div>`;
    $$('[data-scvtr]', page).forEach(b => b.onclick = async () => { const p = await db.rpc('driver_track', { p_company: S.cid, p_emp: b.dataset.scvtr, p_day: today() });
      modal(tr('مسار اليوم'), tbl([{ t: 'الوقت', h: x => `<span class="num">${esc(new Date(x.at).toLocaleTimeString('en-GB', { timeZone: 'Asia/Riyadh', hour: '2-digit', minute: '2-digit' }))}</span>` }, { t: 'الموقع', h: x => `<a href="https://www.google.com/maps?q=${+x.lat},${+x.lng}" target="_blank" rel="noopener noreferrer" class="num">${+x.lat}, ${+x.lng}</a>` }, { t: 'الدقة (م)', r: 1, h: x => x.acc == null ? '—' : `<span class="num">${+x.acc}</span>` }], p, { empty: 'لا مواقع اليوم', search: false })); });
    scvSetBind(page); return scvX(page, '#scvt', 'المندوبون الآن');
  }
  const [rows, accs, sets] = await Promise.all([db.rpc('cod_open', { p_company: S.cid }), db.get('accounts', { company_id: 'eq.' + S.cid, parent_code: 'eq.1100', is_header: 'is.false', select: 'code,name', order: 'code' }),
    db.get('cod_settlements', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 100 }).catch(() => [])]);
  const em = await namesMap().catch(() => ({})), drv = [...new Set(rows.filter(r => r.collected != null).map(r => r.driver))];
  page.innerHTML = head + `<div class="card" id="scvt"><h2>${esc(tr('التحصيل غير المسوّى'))}</h2>${tbl([{ t: 'الإذن', h: r => `<a href="#/deliveries/${r.id}" class="num">${esc(r.no)}</a>` }, { t: 'المندوب', h: r => `<span data-nt>${esc(r.driver_name || '—')}</span>` }, { t: 'العميل', h: r => `<span data-nt>${esc(r.customer)}</span>` },
      { t: 'المطلوب', r: 1, h: r => money(r.amount) }, { t: 'المحصّل', r: 1, h: r => r.collected == null ? bdg('لم يُحصّل', 'wait') : money(r.collected) }, { t: 'الطريقة', h: r => esc(tr(SCV_PM[r.method] || '—')) }], rows, { empty: 'لا تحصيل مفتوح' })}
      ${drv.length && can('sales') ? `<div class="row" style="gap:6px;flex-wrap:wrap;margin-top:8px">${drv.map(d => `<button type="button" class="btn pri" data-scvst="${d}">${esc(tr('تسوية'))} · ${esc(uT((em[d] || {}).full_name) || (rows.find(r => r.driver === d) || {}).driver_name || '')}</button>`).join('')}</div>` : ''}</div>
    <div class="card"><h2>${esc(tr('التسويات'))}</h2>${tbl([{ t: 'الرقم', h: s => `<span class="num">${esc(s.no)}</span>` }, { t: 'التاريخ', h: s => fdate(s.date) }, { t: 'المندوب', h: s => `<span data-nt>${esc((em[s.driver_id] || {}).full_name || '')}</span>` },
      { t: 'النقد المتوقع', r: 1, h: s => money(s.cash_expected) }, { t: 'المستلم', r: 1, h: s => money(s.cash_counted) }, { t: 'بطاقات وتحويلات', r: 1, h: s => money(s.card_total) }, { t: 'الفرق', r: 1, h: s => `<span class="num ${+s.diff < 0 ? 'bad' : ''}">${money(s.diff)}</span>` }, { t: 'بواسطة', h: s => `<span data-nt>${esc(s.by_name || '')}</span>` }], sets, { empty: 'لا تسويات بعد' })}</div>`;
  $$('[data-scvst]', page).forEach(b => b.onclick = () => { const mine = rows.filter(r => r.driver === b.dataset.scvst && r.collected != null), cash = mine.filter(r => r.method === 'cash').reduce((a, r) => a + +r.collected, 0);
    modal(tr('تسوية تحصيل المندوب'), `<div class="tw"><table><thead><tr><th></th><th>${esc(tr('الإذن'))}</th><th class="r">${esc(tr('المحصّل'))}</th><th>${esc(tr('الطريقة'))}</th></tr></thead><tbody>${mine.map(r => `<tr><td><input type="checkbox" data-scvn="${r.id}" checked style="width:auto" aria-label="${esc(tr('اختيار'))}"></td><td class="num">${esc(r.no)}</td><td class="r">${money(r.collected)}</td><td>${esc(tr(SCV_PM[r.method] || ''))}</td></tr>`).join('')}</tbody></table></div>
      <div class="fg">${field('النقد المستلم من المندوب', inp('c', r2(cash), 'type="number" min="0" step="0.01" required'))}${field('الصندوق', `<select name="cash">${accs.map(a => opt(a.code, a.code + ' · ' + uN(a.name), '1110')).join('')}</select>`)}${field('البنك للبطاقات والتحويلات', `<select name="card">${accs.map(a => opt(a.code, a.code + ' · ' + uN(a.name), '1120')).join('')}</select>`)}
        ${field('التاريخ', `<input type="date" name="d" value="${today()}" max="${today()}">`)}${field('ملاحظة', inp('n', '', 'maxlength="300"'), 'wide')}</div>
      <p class="small muted">${esc(tr('يُسجَّل سند قبض لكل إذن على العميل (على فاتورة أمره إن كانت مفتوحة)، ويُقيد فرق النقد في حساب العجز والزيادة. لا يُخصم شيء من راتب المندوب تلقائيا.'))}</p>`,
      { wide: true, onOk: async f => { const ids = $$('[data-scvn]', $('#dlg')).filter(x => x.checked).map(x => x.dataset.scvn); if (!ids.length) throw new Error(tr('اختر أذونات التسليم'));
        await db.rpc('cod_settle', { p_company: S.cid, p_driver: b.dataset.scvst, p_notes: ids, p_counted: +f.c, p_cash: f.cash, p_card: f.card, p_date: f.d, p_note: f.n }); toast(tr('تمت التسوية')); route(); } }); });
  scvSetBind(page); return scvX(page, '#scvt', 'التحصيل عند التسليم');
};

/* ---------- supply-chain indicators: the board and each indicator ---------- */
VIEWS['#/scmkpi'] = async (page, arg, q) => {
  if (!(can('stock') || can('sales') || can('purch') || has('owner', 'admin', 'finance') || can('je') || can('reports'))) return scvDeny(page);
  const t = (q && q.get('t')) || 'board', [from, to] = scvPeriod(q), ext = `&from=${from}&to=${to}`;
  const head = `<div class="head"><div><h1>${esc(tr('مؤشرات سلسلة الإمداد'))}</h1><div class="muted">${esc(tr('التسليم للعملاء في الموعد وكاملا، ونسبة التلبية والنفاد، ودقة الجرد، وتكلفة الوحدة المنتجة والتوصيل، في لوحة واحدة.'))}</div></div><div class="row">${scvXBtn()}${scvSetBtn()}</div></div>
    ${scvTabs('#/scmkpi', [['board', 'اللوحة'], ['otif', 'في الموعد وكاملا'], ['fill', 'التلبية والنفاد'], ...(can('stock') || has('owner', 'admin', 'finance') || can('je') || can('reports') ? [['acc', 'دقة الجرد'], ['cost', 'التكلفة']] : [])], t, ext)}${scvPForm(from, to)}`;
  const done = (sel, name) => { scvPBind(page, '#/scmkpi?t=' + t); scvSetBind(page); scvX(page, sel, name); };
  if (t === 'board') {
    const r = await db.rpc('scm_dashboard', { p_company: S.cid, p_from: from, p_to: to }), o = r.otif || {}, f = r.fill || {}, s = r.stockout || {}, a = r.accuracy || {}, dv = r.delivery || {}, st = r.stock || {}, m = r.mfg || {}, pu = r.purch || {}, sp = r.suppliers || {}, dr = r.drivers || {}, mk = r.made || {}, sc = r.subcon || {};
    const lk = (h, inner) => `<a href="${h}" style="text-decoration:none;color:inherit">${inner}</a>`;
    page.innerHTML = head + `<div id="scvt"><h2>${esc(tr('العملاء'))}</h2><div class="grid" style="margin-bottom:12px">${r.otif ? lk('#/scmkpi?t=otif' + ext, scvKpi('في الموعد وكاملا', scvPct(o.otif_pct), `<span class="num">${o.otif || 0} / ${o.orders || 0}</span> ${esc(tr('أمر'))}`, o.otif_pct != null && o.otif_pct < 90 ? 'bad' : 'ok')) : ''}
        ${r.otif ? scvKpi('في الموعد', scvPct(o.on_time_pct)) + scvKpi('كاملا', scvPct(o.in_full_pct)) : ''}${r.fill ? lk('#/scmkpi?t=fill' + ext, scvKpi('نسبة تلبية البنود', scvPct(f.line_pct), esc(tr('من أول تسليم')))) + scvKpi('نسبة تلبية الكميات', scvPct(f.qty_pct)) : ''}</div>
      <h2>${esc(tr('المخزون'))}</h2><div class="grid" style="margin-bottom:12px">${r.stockout ? lk('#/scmkpi?t=fill' + ext, scvKpi('أيام النفاد', scvPct(s.out_pct), `${esc(tr('أصناف نافدة الآن'))}: <span class="num">${s.out_now || 0}</span>`, +s.out_now ? 'bad' : '')) : ''}
        ${r.accuracy ? lk('#/scmkpi?t=acc' + ext, scvKpi('دقة الجرد', scvPct(a.exact_pct), `${esc(tr('ضمن الهامش'))}: ${scvPct(a.within_pct)}`)) : ''}${r.stock ? scvKpi('دوران المخزون (سنويا)', st.turns == null ? '—' : `<span class="num">${st.turns}</span>`, `${esc(tr('أيام التغطية'))}: <span class="num">${st.days ?? '—'}</span>`) + scvKpi('قيمة المخزون', money(st.value)) : ''}</div>
      <h2>${esc(tr('الإنتاج والتكلفة'))}</h2><div class="grid" style="margin-bottom:12px">${r.mfg ? scvKpi('أوامر إنتاج في موعدها', scvPct(m.pct), `<span class="num">${m.on_time || 0} / ${m.done || 0}</span> · ${esc(tr('متأخرة مفتوحة'))} <span class="num">${m.open_late || 0}</span>`) : ''}
        ${r.made ? lk('#/scmkpi?t=cost' + ext, scvKpi('المنتَج في الفترة', money(mk.value), `<span class="num">${mk.items}</span> ${esc(tr('صنف'))}`)) : ''}${r.subcon ? lk('#/subcon', scvKpi('لدى المصنّعين', `<span class="num">${sc.open}</span>`, `${esc(tr('متأخر'))}: <span class="num">${sc.late}</span>`, +sc.late ? 'bad' : '')) : ''}
        ${r.delivery ? scvKpi('تكلفة التوصيل لكل أمر', dv.per_order == null ? `<span class="small">${esc(tr(dv.ledger ? 'اختر حساباتها في الإعدادات' : 'للمالية'))}</span>` : money(dv.per_order), `<span class="num">${dv.orders}</span> ${esc(tr('أمر'))} · <span class="num">${dv.notes}</span> ${esc(tr('إذن'))}`) : ''}</div>
      <h2>${esc(tr('الموردون والتوصيل'))}</h2><div class="grid" style="margin-bottom:12px">${r.purch ? scvKpi('أوامر شراء متأخرة', `<span class="num">${pu.late}</span>`, `${esc(tr('من المفتوحة'))} <span class="num">${pu.open}</span>`, +pu.late ? 'bad' : '') : ''}${r.suppliers ? lk('#/supscore', scvKpi('التزام الموردين بالموعد', scvPct(sp.on_time), `<span class="num">${sp.n}</span> ${esc(tr('مورد'))}`)) : ''}
        ${r.drivers ? lk('#/drivers', scvKpi('توصيلات خارجة الآن', `<span class="num">${dr.out}</span>`, `${esc(tr('تعذرت في الفترة'))}: <span class="num">${dr.failed}</span>`)) + scvKpi('تحصيل مع المندوبين', money(dr.cod_held)) : ''}</div></div>`;
    return done('#scvt', 'لوحة سلسلة الإمداد');
  }
  if (t === 'otif') {
    const r = await db.rpc('scm_otif', { p_company: S.cid, p_from: from, p_to: to });
    page.innerHTML = head + `<div class="grid" style="margin-bottom:12px">${scvKpi('في الموعد وكاملا', scvPct(r.otif_pct), `<span class="num">${r.otif} / ${r.orders}</span>`)}${scvKpi('في الموعد', scvPct(r.on_time_pct))}${scvKpi('كاملا', scvPct(r.in_full_pct))}</div>
      <div class="card" id="scvt"><h2>${esc(tr('الأوامر التي لم تُسلَّم في الموعد كاملة'))}</h2>${tbl([{ t: 'الأمر', h: x => `<a href="#/orders/${x.id}" class="num">${esc(x.no)}</a>` }, { t: 'العميل', h: x => `<span data-nt>${esc(x.customer || '')}</span>` }, { t: 'الموعد', h: x => fdate(x.due) },
        { t: 'أول تسليم', h: x => x.first ? fdate(x.first) : bdg('لم يُسلَّم', 'bad') }, { t: 'سُلّم في الموعد', r: 1, h: x => scvPct(x.pct) }, { t: 'السبب', h: x => [x.late ? bdg('متأخر', 'bad') : '', x.short ? bdg('ناقص', 'wait') : ''].join(' ') }], r.misses, { empty: 'كل الأوامر سُلّمت في موعدها كاملة' })}
      <p class="small muted">${esc(tr('الأوامر التي يقع موعدها في الفترة ومضى. الموعد من أمر البيع، وإلا تاريخ الأمر + أيام التسليم في الإعدادات'))} (<span class="num">${r.promise_days}</span>)${+r.grace ? ` · ${esc(tr('السماح'))} <span class="num">${r.grace}</span>` : ''}. ${esc(tr('الأصناف الخدمية لا تُحسب.'))}</p></div>`;
    return done('#scvt', 'في الموعد وكاملا');
  }
  if (t === 'fill') {
    const r = await db.rpc('scm_fill', { p_company: S.cid, p_from: from, p_to: to }), f = r.fill, s = r.stockout;
    page.innerHTML = head + `<div class="grid" style="margin-bottom:12px">${scvKpi('نسبة تلبية البنود', scvPct(f.line_pct), `<span class="num">${f.lines_full} / ${f.lines}</span>`)}${scvKpi('نسبة تلبية الكميات', scvPct(f.qty_pct))}${scvKpi('بنود لم تُسلَّم بعد', `<span class="num">${f.waiting}</span>`)}
        ${scvKpi('أيام النفاد', scvPct(s.out_pct), `<span class="num">${s.out_days} / ${s.item_days}</span> ${esc(tr('يوم صنف'))}`)}${scvKpi('نافدة الآن', `<span class="num">${s.out_now}</span>`, '', +s.out_now ? 'bad' : '')}</div>
      <div class="card" id="scvt"><h2>${esc(tr('أصناف نفدت في الفترة'))}</h2>${tbl([{ t: 'الصنف', h: x => `<span class="num">${esc(x.code)}</span> <span data-nt>${esc(x.name)}</span>` }, { t: 'أيام النفاد', r: 1, h: x => `<span class="num">${x.out_days} / ${x.days}</span>` },
        { t: 'الرصيد الآن', r: 1, h: x => scvNum(x.now) }, { t: 'متوسط البيع اليومي', r: 1, h: x => scvNum(x.daily) }], s.list, { empty: 'لم ينفد صنف عليه طلب' })}
      <p class="small muted">${esc(tr('التلبية = ما غطّاه أول تسليم لكل بند من أوامر الفترة. النفاد = الأيام التي كان فيها رصيد الصنف صفرا أو أقل في مستودعاتك، للأصناف التي بيعت في الفترة.'))}</p></div>`;
    return done('#scvt', 'التلبية والنفاد');
  }
  if (t === 'acc') {
    const r = await db.rpc('scm_accuracy', { p_company: S.cid, p_from: from, p_to: to });
    page.innerHTML = head + `<div class="grid" style="margin-bottom:12px">${scvKpi('بنود مطابقة تماما', scvPct(r.exact_pct), `<span class="num">${r.exact} / ${r.lines}</span>`)}${scvKpi('ضمن الهامش', scvPct(r.within_pct), `${esc(tr('الهامش'))} <span class="num">${+r.tol}%</span>`)}
        ${scvKpi('قيمة الفروقات (مطلقة)', money(r.gross))}${scvKpi('صافي الفروقات', money(r.net))}${scvKpi('عمليات الجرد', `<span class="num">${r.counts}</span>`)}</div>
      <div id="scvt"><div class="card"><h2>${esc(tr('حسب الشهر'))}</h2>${tbl([{ t: 'الشهر', h: x => `<span class="num">${esc(x.month)}</span>` }, { t: 'البنود', r: 1, h: x => `<span class="num">${x.lines}</span>` }, { t: 'مطابقة', r: 1, h: x => scvPct(x.exact_pct) }, { t: 'ضمن الهامش', r: 1, h: x => scvPct(x.within_pct) }, { t: 'قيمة الفروقات', r: 1, h: x => money(x.gross) }], r.months, { empty: 'لا جرد مرحّل في الفترة', search: false })}</div>
      <div class="card"><h2>${esc(tr('حسب المستودع'))}</h2>${tbl([{ t: 'المستودع', h: x => `<span data-nt>${esc(x.name || '')}</span>` }, { t: 'البنود', r: 1, h: x => `<span class="num">${x.lines}</span>` }, { t: 'مطابقة', r: 1, h: x => scvPct(x.exact_pct) }, { t: 'ضمن الهامش', r: 1, h: x => scvPct(x.within_pct) }, { t: 'قيمة الفروقات', r: 1, h: x => money(x.gross) }], r.warehouses, { empty: 'لا بيانات', search: false })}</div></div>`;
    return done('#scvt', 'دقة الجرد');
  }
  const r = await db.rpc('scm_costs', { p_company: S.cid, p_from: from, p_to: to }), dv = r.delivery;
  page.innerHTML = head + `<div class="grid" style="margin-bottom:12px">${scvKpi('أذونات التسليم', `<span class="num">${dv.notes}</span>`)}${scvKpi('أوامر سُلّمت', `<span class="num">${dv.orders}</span>`)}
      ${scvKpi('تكلفة التوصيل', dv.cost == null ? `<span class="small">${esc(tr(dv.ledger ? 'اختر حساباتها في الإعدادات (وتحتاج كل الفروع)' : 'للمالية'))}</span>` : money(dv.cost))}${scvKpi('لكل أمر', dv.per_order == null ? '—' : money(dv.per_order))}${scvKpi('لكل إذن', dv.per_note == null ? '—' : money(dv.per_note))}</div>
    <div class="card" id="scvt"><h2>${esc(tr('تكلفة الوحدة المنتجة'))}</h2>${tbl([{ t: 'الصنف', h: x => `<span class="num">${esc(x.code)}</span> <span data-nt>${esc(x.name)}</span>${x.sub ? ' ' + bdg('لدى الغير', 'info') : ''}` }, { t: 'الكمية', r: 1, h: x => scvNum(x.qty) + ' ' + esc(uN(x.unit) || '') },
      { t: 'التكلفة', r: 1, h: x => money(x.value) }, { t: 'تكلفة الوحدة', r: 1, h: x => `<b>${money(x.unit_cost)}</b>` }, { t: 'الأدنى – الأعلى', r: 1, h: x => `${money(x.min)} – ${money(x.max)}` }, { t: 'الأوامر', r: 1, h: x => `<span class="num">${x.orders}</span>` }], r.units, { empty: 'لا إنتاج في الفترة' })}
      <p class="small muted">${esc(tr('من استلام الإنتاج في المخزون (داخل المصنع ولدى الغير). تكلفة التوصيل = حركة حسابات التوصيل المختارة في الإعدادات خلال الفترة ÷ عدد الأذونات أو الأوامر.'))}</p></div>`;
  return done('#scvt', 'التكلفة');
};
