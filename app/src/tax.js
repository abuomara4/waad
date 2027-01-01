'use strict';
/* ===== «مركز الضرائب» #/tax (0283, tax and zakat department review 2026-12-18): the VAT return by ZATCA's rows, imports and reverse
   charge, advance payments, bad-debt relief, reconciliation with the books, zakat return and income tax, transfer pricing, withholding
   tax per year and treaties, assessments, real estate transaction tax, excise tax, Fatoora certificates and invoice flags, VAT group.
   Waad prepares the figures; the returns are filed by the company on ZATCA's portal. ===== */
const VR_ROWS = [['s_std', 'المبيعات الخاضعة للنسبة الأساسية'], ['s_citizen', 'مبيعات للمواطنين: الخدمات الصحية الخاصة والتعليم الأهلي'], ['s_zero', 'المبيعات المحلية الخاضعة لنسبة الصفر'],
  ['s_export', 'الصادرات'], ['s_exempt', 'المبيعات المعفاة'], ['p_std', 'المشتريات الخاضعة للنسبة الأساسية'], ['p_import', 'الاستيرادات الخاضعة للضريبة المدفوعة في الجمارك'],
  ['p_rc', 'الاستيرادات الخاضعة للضريبة بآلية الاحتساب العكسي'], ['p_zero', 'المشتريات الخاضعة لنسبة الصفر'], ['p_exempt', 'المشتريات المعفاة']];
// 0306: the form's field numbers, ZATCA «Guideline for the Retail Sector under VAT Provisions», issue 3, table «VAT Return Form Fields»
const VR_BOX = { s_std: 1, s_citizen: 2, s_zero: 3, s_export: 4, s_exempt: 5, p_std: 7, p_import: 8, p_rc: 9, p_zero: 10, p_exempt: 11 };
const vrBox = n => n ? `<span class="badge num" title="${esc(tr('رقم الخانة في نموذج الإقرار'))}">${n}</span> ` : '';
const VR_KIND = { invoice: 'فاتورة', debit: 'إشعار مدين', prepay: 'فاتورة دفعة مقدمة', credit: 'إشعار دائن', baddebt: 'تسوية دين معدوم', prepay_use: 'خصم دفعة مقدمة', bill: 'فاتورة شراء',
  customs: 'بيان جمركي', petty: 'عهدة', correction: 'تصحيح فترة سابقة', apport_annual: 'التسوية السنوية للتوزيع', other: 'تسوية' };
const TAX_SRC = 'الأرقام من مستندات وعد؛ ترتيب البنود وفق نموذج إقرار ضريبة القيمة المضافة في بوابة الهيئة، وأرقام الخانات من جدول نموذج الإقرار في «الدليل الإرشادي لقطاع التجزئة» الصادر عن الهيئة (الإصدار الثالث). يُقدَّم الإقرار في بوابة هيئة الزكاة والضريبة والجمارك.';
const TAX_AL = { csid: 'شهادة الربط مع فاتورة تنتهي', assess: 'آخر موعد للاعتراض على ربط', whtcert: 'شهادة إقامة ضريبية لمورد تنتهي', zakatcert: 'الشهادة الزكوية تنتهي', export: 'مستندات تصدير ناقصة على الفاتورة' };
const TAX_TABS = [['vat', 'إقرار القيمة المضافة', () => can('vat')], ['imp', 'الاستيراد والاحتساب العكسي', () => can('vat') || can('purch')], ['pre', 'الدفعات المقدمة', () => can('sales')],
  ['bd', 'الديون المعدومة', () => can('vat')], ['rec', 'مطابقة الحسابات', () => can('vat')], ['zk', 'الزكاة وضريبة الدخل', () => can('reports')],
  ['wht', 'ضريبة الاستقطاع', () => can('purch') || can('je')], ['tp', 'أسعار التحويل', () => can('reports') || can('vat')], ['as', 'الربوط والاعتراضات', () => can('vat') || can('reports')],
  ['rt', 'التصرفات العقارية', () => can('vat') || can('je')], ['ex', 'الضريبة الانتقائية', () => can('vat')], ['cs', 'الفوترة الإلكترونية', () => can('sales') || can('vat')],
  ['grp', 'المجموعة الضريبية', () => !!S.group && has('owner')], ['set', 'الإعدادات', () => has('owner', 'admin', 'finance')]];
// the zakat path's steps (tax.js zk and fingaps.js #/books show it)
const zkSteps = cur => `<nav class="seg" aria-label="${esc(tr('خطوات الزكاة'))}" style="margin-bottom:12px;flex-wrap:wrap">${[['est', '1. التقدير', '#/tax?t=zk&s=est'], ['book', '2. فروق الدفتر الزكوي', '#/books?b=zakat'], ['ret', '3. الجداول والإقرار والترحيل', '#/tax?t=zk']]
  .map(([k, t, h]) => `<a href="${h}" class="${k === cur ? 'on' : ''}"${k === cur ? ' aria-current="step"' : ''}>${esc(tr(t))}</a>`).join('')}</nav>`;
const taxNum = v => n0(v) ? money(v) : '<span class="muted">—</span>';
// the last ended VAT period (quarterly by default, monthly by the company's setting 0211)
function taxPeriod() {
  const d = new Date(today()), m = (S.company || {}).vat_period === 'monthly' ? 1 : 3;
  const start = new Date(d.getFullYear(), Math.floor(d.getMonth() / m) * m - m, 1), end = new Date(start.getFullYear(), start.getMonth() + m, 0);
  const f = x => x.getFullYear() + '-' + String(x.getMonth() + 1).padStart(2, '0') + '-' + String(x.getDate()).padStart(2, '0');
  return [f(start), f(end)];
}
const taxCash = acc => acc.filter(a => a.parent_code === '1100' && !a.is_header);

VIEWS['#/tax'] = async (page, arg, q) => {
  q = q || new URLSearchParams();
  const tabs = TAX_TABS.filter(t => t[2]());
  if (!tabs.length) { page.innerHTML = `<div class="note">${esc(tr('هذه الصفحة للمالية.'))}</div>`; return; }
  const t = tabs.some(x => x[0] === q.get('t')) ? q.get('t') : tabs[0][0], [p0, p1] = taxPeriod();
  const from = q.get('from') || p0, to = q.get('to') || p1;
  const al = (await db.rpc('tax_alerts', { p_company: S.cid }).catch(() => [])).filter(a => a.kind !== 'wave25');   // 0382: wave 25 has its own card
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('مركز الضرائب'))}</h1><div class="muted">${esc(tr('ضريبة القيمة المضافة والزكاة وضريبة الدخل والاستقطاع والتصرفات العقارية والانتقائية في مكان واحد. وعد يُعد الأرقام، وأنت تقدّم الإقرار في بوابة الهيئة.'))}</div></div></div>
    ${al.length ? `<div class="note warn"><ul style="margin:0;padding-inline-start:18px">${al.map(a => `<li>${esc(tr(TAX_AL[a.kind] || a.kind))}: ${esc(uN(a.name) || '')} · <span class="num">${fdate(a.due)}</span> (${esc(arCount(a.days, 'يوم'))})</li>`).join('')}</ul></div>` : ''}
    <div class="seg" style="margin-bottom:14px;flex-wrap:wrap">${tabs.map(x => `<a href="#/tax?t=${x[0]}${q.get('from') && q.get('to') ? '&from=' + esc(from) + '&to=' + esc(to) : ''}" class="${x[0] === t ? 'on' : ''}">${esc(tr(x[1]))}</a>`).join('')}</div><div id="w25"></div><div id="txb"></div>`;
  if (t === 'vat') law82Wave($('#w25', page));
  const box = $('#txb', page), go = o => { location.hash = '#/tax?' + qs(Object.assign({ t, from, to }, o)); };
  const periodForm = (extra = '') => `<form id="txp" class="row card" style="padding:12px;gap:8px;flex-wrap:wrap;align-items:flex-end"><label class="small">${esc(tr('من'))} <input type="date" name="from" value="${esc(from)}" style="width:auto"></label>
    <label class="small">${esc(tr('إلى'))} <input type="date" name="to" value="${esc(to)}" style="width:auto"></label><button class="btn">${esc(tr('عرض'))}</button>${extra}</form>`;
  const bindPeriod = () => { $('#txp', box).onsubmit = e => { e.preventDefault(); go(formData(e.target)); }; };
  await (TAX_VIEWS[t] || (() => {}))(box, { from, to, q, go, periodForm, bindPeriod });
};

const TAX_VIEWS = {
  /* ---------- the VAT return ---------- */
  async vat(box, { from, to, periodForm, bindPeriod }) {
    const r = await db.rpc('vat_return', { p_company: S.cid, p_from: from, p_to: to }), adjs = await db.get('vat_adjustments', Object.assign(C(), { date: 'gte.' + from, and: `(date.lte.${to})`, order: 'date' })).catch(() => []);
    const rows = Object.fromEntries(r.rows.map(x => [x.box, x])), fl = r.filed, cbf = fl ? n0(fl.credit_bf) : n0(r.credit_bf_suggest);
    const tr_ = (k, t) => { const x = rows[k]; return `<tr data-vb="${k}" style="cursor:pointer" title="${esc(tr('عرض المستندات'))}"><td>${vrBox(VR_BOX[k])}${esc(tr(t))} <span class="small muted">›</span></td><td class="r num">${taxNum(x.amount)}</td><td class="r num">${taxNum(x.adj)}</td><td class="r num">${taxNum(x.vat)}</td></tr>`; };
    const tot = (t, o, b, bx) => `<tr><td>${vrBox(bx)}${b ? '<b>' : ''}${esc(tr(t))}${b ? '</b>' : ''}</td><td class="r num">${money(o.amount)}</td><td class="r num">${money(o.adj)}</td><td class="r num">${b ? '<b>' : ''}${money(o.vat)}${b ? '</b>' : ''}</td></tr>`;
    const line = (t, v, b, bx, cls = '') => `<tr><td colspan="3">${vrBox(bx)}${b ? '<b>' : ''}${esc(tr(t))}${b ? '</b>' : ''}</td><td class="r num ${cls}">${b ? '<b>' : ''}${money(v)}${b ? '</b>' : ''}</td></tr>`;
    const net = r2(n0(r.net) - cbf), W = { corr_limit: 'تصحيحات الفترات السابقة تبلغ 15,000 ريال أو تزيد: الخطأ الذي يبلغ أثره هذا الحد يُصحَّح بتعديل إقرار الفترة الأصلية خلال 20 يوما من العلم به، لا في هذا الإقرار (اللائحة التنفيذية لضريبة القيمة المضافة، م63).',
      no_vat_no: 'المنشأة بلا رقم ضريبي في الإعدادات.', citizen: 'مبيعات للمواطنين بنسبة الصفر (الخدمات الصحية الخاصة والتعليم الأهلي): تحقق من شروطها ومن طريقة عرضها في نموذج الإقرار.' };
    box.innerHTML = periodForm(`<button type="button" class="btn" id="vrc">${esc(tr('نسخ الخانات للبوابة'))}</button><button type="button" class="btn" id="vrx">Excel</button><button type="button" class="btn" id="vrp">${esc(tr('طباعة'))}</button>`) + `
      ${r.scoped ? `<div class="note small">${esc(tr('تظهر أرقام فروعك فقط'))}</div>` : ''}${(r.warnings || []).map(w => `<div class="note warn small">${esc(tr(W[w] || w))}</div>`).join('')}
      ${fl ? `<div class="note ok small">${esc(tr('قُدِّم إقرار هذه الفترة'))} ${fdate(fl.at)}${fl.ref ? ' · ' + esc(tr('المرجع')) + ' <span class="num">' + esc(fl.ref) + '</span>' : ''} · ${esc(tr('صافي الإقرار المقدم'))} ${money(fl.net)}</div>${fl.now_net != null && Math.abs(n0(fl.now_net) - n0(fl.net)) > 0.004 ? `<div class="note bad small" id="vrd">${esc(tr('تغيرت مستندات هذه الفترة بعد تقديم إقرارها. صافيها الآن'))} ${money(fl.now_net)} ${esc(tr('والفرق'))} ${money(r2(n0(fl.now_net) - n0(fl.net)))}. ${esc(tr('أدخل الفرق تصحيحا في إقرار الفترة الحالية إن كان أقل من 15,000 ريال أو كان لصالحك، وإلا صحّح الإقرار لدى الهيئة خلال 20 يوما (اللائحة التنفيذية، م63).'))}</div>` : ''}` : ''}
      <div id="vrb"><div class="tw"><table><thead><tr><th>${esc(tr('البند'))}</th><th class="r">${esc(tr('المبلغ'))}</th><th class="r">${esc(tr('التعديلات'))}</th><th class="r">${esc(tr('ضريبة القيمة المضافة'))}</th></tr></thead><tbody>
        <tr><th colspan="4" style="text-align:start">${esc(tr('ضريبة القيمة المضافة على المبيعات'))}</th></tr>${VR_ROWS.slice(0, 5).map(([k, t]) => tr_(k, t)).join('')}${tot('إجمالي المبيعات', r.sales, 1, 6)}
        <tr><th colspan="4" style="text-align:start">${esc(tr('ضريبة القيمة المضافة على المشتريات'))}</th></tr>${VR_ROWS.slice(5).map(([k, t]) => tr_(k, t)).join('')}${tot('إجمالي المشتريات', r.purchases, 1, 12)}
        ${n0(r.rc_output) ? line('ضريبة الاحتساب العكسي (مخرجات تقابل المدخلات أعلاه)', r.rc_output) : ''}
        ${line('إجمالي ضريبة القيمة المضافة المستحقة عن الفترة الحالية', r.due, 1, 13)}${line('تصحيحات الفترات السابقة', r.corr, 0, 14)}${line('الرصيد الدائن المرحل من الفترات السابقة', -cbf, 0, 15)}
        </tbody><tfoot><tr><td colspan="3">${vrBox(16)}${esc(tr(net >= 0 ? 'صافي الضريبة المستحقة' : 'صافي الضريبة القابلة للاسترداد أو الترحيل'))}</td><td class="r num">${money(Math.abs(net))}</td></tr></tfoot></table></div>
      ${n0(r.nonrec) ? `<p class="small">${esc(tr('ضريبة مدخلات غير قابلة للخصم (التوزيع النسبي) مخصومة من المشتريات الخاضعة للنسبة الأساسية'))}: ${money(r.nonrec)} · ${esc(tr('النسبة المطبقة'))} <span class="num">${r.apport.pct}%</span></p>` : ''}
      ${n0(r.oos_sales) || n0(r.oos_purch) ? `<p class="small muted">${esc(tr('خارج نطاق الضريبة ولا يدخل الإقرار'))}: ${esc(tr('مبيعات'))} ${money(r.oos_sales)} · ${esc(tr('مشتريات'))} ${money(r.oos_purch)}</p>` : ''}</div>
      <p class="muted small">${esc(tr(TAX_SRC))} ${esc(tr('مشتريات العهد بلا ضريبة لا تدخل الإقرار، ومشتريات العهد بضريبة تدخل المشتريات الخاضعة للنسبة الأساسية.'))}</p>
      <div class="row" style="gap:8px;flex-wrap:wrap;margin:10px 0">${fl ? (has('owner', 'admin') ? `<button class="btn" id="vru">${esc(tr('إعادة فتح الإقرار'))}</button>` : '') : `<button class="btn" id="vra">${esc(tr('تسجيل تصحيح أو تسوية'))}</button>${to < today() ? `<button class="btn pri" id="vrf">${esc(tr('تسجيل تقديم الإقرار'))}</button>` : ''}`}</div>
      ${adjs.length ? `<div class="card"><h2>${esc(tr('التصحيحات والتسويات في الفترة'))}</h2>${tbl([{ t: 'التاريخ', h: a => fdate(a.date) }, { t: 'البند', h: a => esc(tr(a.box === 'corr' ? 'تصحيحات الفترات السابقة' : (VR_ROWS.find(x => x[0] === a.box) || [, a.box])[1])) },
        { t: 'النوع', h: a => esc(tr(VR_KIND[a.kind] || a.kind)) + (a.orig_from ? ` <span class="small muted num">${a.orig_from} → ${a.orig_to}</span>` : '') }, { t: 'السبب', k: 'reason' }, { t: 'المبلغ', r: 1, h: a => money(a.amount) }, { t: 'الضريبة', r: 1, h: a => money(a.vat) },
        { t: '', h: a => fl || a.kind === 'apport_annual' ? '' : `<button class="btn sm" data-ad="${a.id}">${esc(tr('حذف'))}</button>` }], adjs, { page: false, search: false })}</div>` : ''}
      ${r.apport ? `<div class="card"><h2>${esc(tr('التوزيع النسبي لضريبة المدخلات'))}</h2><p class="small">${esc(tr('نسبة التوريدات الخاضعة إلى كل التوريدات في الفترة'))} <b class="num">${r.apport.ratio}%</b>${r.apport.fixed ? ' · ' + esc(tr('النسبة المؤقتة المحددة')) + ' <b class="num">' + r.apport.pct + '%</b>' : ''}
        · ${esc(tr('ضريبة مدخلات لاستخدام معفى'))} ${money(r.apport.exempt_vat)} · ${esc(tr('ضريبة مدخلات مشتركة'))} ${money(r.apport.common_vat)} · ${esc(tr('غير القابلة للخصم'))} <b>${money(r.apport.nonrec)}</b></p>
        <div class="row" style="gap:8px;flex-wrap:wrap"><button class="btn" id="vap">${esc(tr('ترحيل الضريبة غير القابلة للخصم'))}</button><button class="btn" id="vay">${esc(tr('التسوية السنوية'))}</button></div>
        <p class="small muted">${esc(tr('حدّد استخدام كل بند شراء (خاضع، معفى، مشترك) من «المعالجة الضريبية» في فاتورة الشراء. مادة التوزيع وطريقة تقريب النسبة: للتحقق من اللائحة التنفيذية.'))}</p></div>` : ''}`;
    bindPeriod();
    $$('[data-vb]', box).forEach(x => x.onclick = () => taxDocs(from, to, x.dataset.vb));
    // 0306: every field with its number, amount, adjustment and VAT, in the form's order, ready to paste beside the portal
    $('#vrc', box).onclick = async () => { const v = x => n0(x).toFixed(2), L = [[tr('الخانة'), tr('البند'), tr('المبلغ'), tr('التعديلات'), tr('ضريبة القيمة المضافة')].join('\t')];
      const row = (n, t, o) => L.push([n, tr(t), v(o.amount), v(o.adj), v(o.vat)].join('\t')); VR_ROWS.slice(0, 5).forEach(([k, t]) => row(VR_BOX[k], t, rows[k])); row(6, 'إجمالي المبيعات', r.sales); VR_ROWS.slice(5).forEach(([k, t]) => row(VR_BOX[k], t, rows[k])); row(12, 'إجمالي المشتريات', r.purchases);
      [[13, 'إجمالي ضريبة القيمة المضافة المستحقة عن الفترة الحالية', r.due], [14, 'تصحيحات الفترات السابقة', r.corr], [15, 'الرصيد الدائن المرحل من الفترات السابقة', -cbf], [16, 'صافي الضريبة', net]].forEach(([n, t, x]) => L.push([n, tr(t), '', '', v(x)].join('\t')));
      try { await navigator.clipboard.writeText(L.join('\n')); toast(tr('نُسخت الخانات بأرقامها')); } catch (e) { toast(tr('تعذّر النسخ')); } };
    $('#vrx', box).onclick = () => tablesXlsx($('#vrb', box), tr('إقرار ضريبة القيمة المضافة') + ' ' + from + ' ' + to);
    $('#vrp', box).onclick = () => printBlock($('#vrb', box), tr('إقرار ضريبة القيمة المضافة') + ' ' + tr('من') + ' ' + from + ' ' + tr('إلى') + ' ' + to);
    $$('[data-ad]', box).forEach(b => b.onclick = async () => { if (!await confirmBox(tr('حذف التسوية'), tr('تُحذف التسوية من الإقرار.'), 'حذف')) return; await db.rpc('vat_adj_delete', { p_company: S.cid, p_id: b.dataset.ad }); route(); });
    if ($('#vra', box)) $('#vra', box).onclick = () => modal(tr('تصحيح أو تسوية في الإقرار'), `<div class="fg">${field('النوع', `<select name="kind" id="vak">${opt('correction', tr('تصحيح خطأ في فترة سابقة'))}${opt('other', tr('تسوية على بند'))}</select>`)}
        ${field('التاريخ (داخل هذه الفترة)', `<input type="date" name="date" value="${esc(to)}" min="${esc(from)}" max="${esc(to)}">`)}<div id="vab" hidden>${field('البند', `<select name="box">${VR_ROWS.map(([k, t]) => opt(k, tr(t))).join('')}</select>`)}${field('المبلغ (سالب للتخفيض)', inp('amount', '', 'type="number" step="0.01"'))}</div>
        <div id="vao" class="row" style="gap:8px">${field('الفترة الأصلية من', '<input type="date" name="orig_from">')}${field('إلى', '<input type="date" name="orig_to">')}</div>
        ${field('الضريبة (سالب للتخفيض)', inp('vat', '', 'type="number" step="0.01"'))}${field('السبب', inp('reason', '', 'maxlength="300"'), 'wide')}</div>
        <p class="small muted">${esc(tr('الخطأ الذي يقل صافي أثره عن 15,000 ريال يُصحَّح في الإقرار التالي، وما بلغها أو زاد يُصحَّح بتعديل إقرار فترته خلال 20 يوما من العلم به (اللائحة التنفيذية لضريبة القيمة المضافة، م63).'))}</p>`,
      { ok: 'حفظ', onOk: async f => { await db.rpc('vat_adj_save', { p_company: S.cid, p: { kind: f.kind, date: f.date, box: f.box, amount: n0(f.amount), vat: n0(f.vat), orig_from: blank(f.orig_from), orig_to: blank(f.orig_to), reason: f.reason } }); toast(tr('تم الحفظ')); route(); } })
      && ((dk => { if (dk) dk.onchange = () => { $('#vab').hidden = dk.value !== 'other'; $('#vao').hidden = dk.value === 'other'; }; })($('#vak')));
    if ($('#vrf', box)) $('#vrf', box).onclick = async () => { const wait = await db.get('petty_claims', Object.assign(C(), { status: 'eq.pending', and: `(date.gte.${from},date.lte.${to})`, vat: 'gt.0', select: 'id,vat' })).catch(() => []); modal(tr('تسجيل تقديم الإقرار'), `${wait.length ? `<div class="note" id="vrpc">${esc(tr('مطالبات عهدة بضريبة من هذه الفترة لم تُعتمد'))}: <b class="num">${wait.length}</b> · <b class="num">${money(wait.reduce((a, x) => a + n0(x.vat), 0))}</b>. ${esc(tr('إن اعتُمدت بعد التقديم دخلت ضريبتها في إقرار الفترة التي تُعتمد فيها.'))} <a href="#/petty">${esc(tr('العهد النقدية'))}</a></div>` : ''}<p class="small">${esc(tr('بعد تقديم الإقرار في بوابة الهيئة سجّله هنا: تُحفظ أرقامه كما قُدمت، ولا يغيّرها بعدها أي مستند أو تسوية في الفترة.'))}</p>
        <div class="fg">${field('رقم المرجع في البوابة', inp('ref', '', 'dir="ltr" maxlength="80"'))}${field('الرصيد الدائن المرحل المستخدم', inp('cbf', r.credit_bf_suggest || 0, 'type="number" min="0" step="0.01"'))}</div>`,
      { ok: 'تسجيل', onOk: async f => { await db.rpc('vat_return_file', { p_company: S.cid, p_from: from, p_to: to, p_ref: blank(f.ref), p_credit_bf: n0(f.cbf) }); toast(tr('سُجّل تقديم الإقرار')); route(); } }); };
    if ($('#vru', box)) $('#vru', box).onclick = () => modal(tr('إعادة فتح الإقرار'), field('السبب', inp('why', '', 'maxlength="200"')),
      { ok: 'إعادة الفتح', onOk: async f => { await db.rpc('vat_return_unfile', { p_company: S.cid, p_id: fl.id, p_reason: f.why }); route(); } });
    if ($('#vap', box)) $('#vap', box).onclick = () => busy($('#vap', box), async () => { try { await db.rpc('vat_apport_post', { p_company: S.cid, p_from: from, p_to: to }); toast(tr('تم الترحيل')); route(); } catch (e) { toast(errWords(e.message)); } });
    if ($('#vay', box)) $('#vay', box).onclick = () => modal(tr('التسوية السنوية للتوزيع'), `<div class="fg">${field('بداية السنة', `<input type="date" name="f" value="${from.slice(0, 4)}-01-01">`)}${field('نهاية السنة', `<input type="date" name="t" value="${from.slice(0, 4)}-12-31">`)}
        ${field('تُسجل في الإقرار بتاريخ', `<input type="date" name="d" value="${esc(to)}">`)}</div><div id="vyr"></div>`, { ok: 'ترحيل', onOk: async f => { await db.rpc('vat_apport_year_post', { p_company: S.cid, p_from: f.f, p_to: f.t, p_date: f.d }); toast(tr('تم الترحيل')); route(); } });
  },
  /* ---------- imports: customs and reverse charge ---------- */
  async imp(box, { from, to, periodForm, bindPeriod }) {
    const [cv, acc, rc, bills] = await Promise.all([db.get('customs_vat', Object.assign(C(), { order: 'decl_date.desc', limit: 200 })), accounts(),
      db.get('purchase_bills', Object.assign(C(), { vat_treat: 'eq.rc', status: 'eq.posted', order: 'date.desc', limit: 200, select: 'id,no,supplier_ref,date,party_id,total,rc_vat' })),
      db.get('purchase_bills', Object.assign(C(), { status: 'eq.posted', order: 'date.desc', limit: 300, select: 'id,no,supplier_ref,date,total,vat_treat' }))]);
    const cash = taxCash(acc), canW = can('vat') || can('purch');
    box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between;flex-wrap:wrap"><h2 style="margin:0">${esc(tr('ضريبة الاستيراد المدفوعة في الجمارك'))}</h2>${canW ? `<button class="btn pri" id="cvn">${esc(tr('+ بيان جمركي'))}</button>` : ''}</div>
      <p class="small muted">${esc(tr('الضريبة المدفوعة على البيان الجمركي ضريبة مدخلات قابلة للخصم. تُسجل برقم البيان، وتُربط بفاتورة المورد الأجنبي فلا تدخل فاتورته المشتريات الصفرية.'))}</p>
      ${tbl([{ t: 'الرقم', h: x => `<span class="num">${esc(x.no)}</span>` }, { t: 'رقم البيان الجمركي', h: x => `<span class="num">${esc(x.decl_no)}</span>` }, { t: 'التاريخ', h: x => fdate(x.decl_date) },
        { t: 'القيمة الجمركية', r: 1, h: x => money(x.customs_value) }, { t: 'الرسوم الجمركية', r: 1, h: x => money(x.duty) }, { t: 'الضريبة', r: 1, h: x => `<b>${money(x.vat)}</b>` },
        { t: '', h: x => canW ? `<button class="btn sm" data-cd="${x.id}">${esc(tr('حذف'))}</button>` : '' }], cv, { empty: 'لا توجد بيانات جمركية', page: false })}</div>
      <div class="card"><h2>${esc(tr('الخدمات المستوردة بالاحتساب العكسي'))}</h2><p class="small muted">${esc(tr('عند شراء خدمة من مورد غير مقيم يحتسب المشتري ضريبة المخرجات والمدخلات معا. افتح فاتورة الشراء واختر «المعالجة الضريبية» ثم «احتساب عكسي».'))}</p>
      ${tbl([{ t: 'الفاتورة', h: x => `<a href="#/purchases/${x.id}" class="num">${esc(x.supplier_ref || x.no)}</a>` }, { t: 'التاريخ', h: x => fdate(x.date) }, { t: 'الإجمالي', r: 1, h: x => money(x.total) }, { t: 'الضريبة المحتسبة', r: 1, h: x => money(x.rc_vat) }], rc, { empty: 'لا توجد فواتير بالاحتساب العكسي', page: false })}</div>`;
    $$('[data-cd]', box).forEach(b => b.onclick = async () => { if (!await confirmBox(tr('حذف البيان'), tr('يُعكس قيد ضريبة الاستيراد.'), 'حذف')) return; try { await db.rpc('customs_vat_delete', { p_company: S.cid, p_id: b.dataset.cd }); route(); } catch (e) { toast(errWords(e.message)); } });
    if ($('#cvn', box)) $('#cvn', box).onclick = () => modal(tr('بيان جمركي'), `<div class="fg">${field('رقم البيان الجمركي', inp('decl_no', '', 'dir="ltr" maxlength="40"'))}${field('التاريخ', `<input type="date" name="date" value="${today()}" max="${today()}">`)}
        ${field('فاتورة المورد (البضاعة المستوردة)', `<select name="bill"><option value="">—</option>${bills.filter(b => b.vat_treat !== 'rc').map(b => opt(b.id, (b.supplier_ref || b.no) + ' · ' + b.date + ' · ' + moneyN(b.total))).join('')}</select>`, 'wide')}
        ${field('القيمة الجمركية (وعاء الضريبة)', inp('value', '', 'type="number" min="0" step="0.01"'))}${field('الرسوم الجمركية', inp('duty', 0, 'type="number" min="0" step="0.01"'))}${field('ضريبة القيمة المضافة المدفوعة', inp('vat', '', 'type="number" min="0.01" step="0.01"'))}
        ${field('دُفعت من', `<select name="account">${cash.map(a => opt(a.code, a.code + ' · ' + uN(a.name), '1120')).join('')}${opt('2100', '2100 · ' + tr('مستحقة للمخلص الجمركي'))}</select>`)}${field('ملاحظات', inp('note'), 'wide')}</div>
        <p class="small muted">${esc(tr('القيد: من ح/ ضريبة المدخلات (1400) إلى ح/ الصندوق أو البنك. الرسوم الجمركية تُحمّل على المخزون من «تكاليف الاستيراد».'))}</p>`,
      { ok: 'حفظ', onOk: async f => { await db.rpc('customs_vat_save', { p_company: S.cid, p: { decl_no: f.decl_no, date: f.date, bill: blank(f.bill), value: n0(f.value), duty: n0(f.duty), vat: n0(f.vat), account: f.account, note: blank(f.note) } }); toast(tr('تم الحفظ')); route(); } });
  },
  /* ---------- advance payments ---------- */
  async pre(box) {
    const [rows, parties, acc] = await Promise.all([db.get('sales_invoices', Object.assign(C(), { doc_type: 'eq.prepay', order: 'date.desc', limit: 300 })), db.get('parties', Object.assign(C(), { kind: 'eq.customer', select: 'id,name', order: 'name' })), accounts()]);
    const apps = rows.length ? await db.get('prepay_applications', { prepay_id: 'in.(' + rows.map(r => r.id).join(',') + ')' }).catch(() => []) : [];
    const pm = {}; parties.forEach(p => pm[p.id] = p.name);
    const used = id => apps.filter(a => a.prepay_id === id).reduce((s, a) => s + n0(a.amount), 0);
    box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between;flex-wrap:wrap"><h2 style="margin:0">${esc(tr('فواتير الدفعات المقدمة'))}</h2><button class="btn pri" id="ppn">${esc(tr('+ فاتورة دفعة مقدمة'))}</button></div>
      <p class="small muted">${esc(tr('الضريبة تستحق عند استلام الدفعة المقدمة، فتصدر لها فاتورة ضريبية (نوع 386 في الفوترة الإلكترونية). عند إصدار الفاتورة النهائية اختر الدفعة من «خصم دفعة مقدمة» في نموذج الفاتورة، فتُخصم منها ولا تُحتسب ضريبتها مرتين.'))}</p>
      ${tbl([{ t: 'الرقم', h: x => `<a href="#/sales/${x.id}" class="num">${esc(x.no)}</a>` }, { t: 'التاريخ', h: x => fdate(x.date) }, { t: 'العميل', h: x => esc(pm[x.party_id] || '') }, { t: 'الإجمالي', r: 1, h: x => money(x.total) },
        { t: 'المخصوم', r: 1, h: x => money(used(x.id)) }, { t: 'المتبقي', r: 1, h: x => x.status === 'void' ? badge('void') : `<b>${money(r2(n0(x.total) - used(x.id)))}</b>` }], rows, { empty: 'لا توجد دفعات مقدمة', page: false })}</div>`;
    $('#ppn', box).onclick = () => modal(tr('فاتورة دفعة مقدمة'), `<div class="fg">${field('العميل', `<select name="party">${parties.map(p => opt(p.id, uN(p.name))).join('')}</select>`)}${field('التاريخ', `<input type="date" name="date" value="${today()}" max="${today()}">`)}
        ${field('المبلغ قبل الضريبة', inp('amount', '', 'type="number" min="0.01" step="0.01"'))}${field('نسبة الضريبة', `<select name="rate">${vatReg() ? opt(15, '15%') : ''}${opt(0, '0%')}</select>`)}
        ${field('استُلمت في', `<select name="account"><option value="">${esc(tr('لم تُستلم بعد'))}</option>${taxCash(acc).map(a => opt(a.code, a.code + ' · ' + uN(a.name), '1120')).join('')}</select>`)}${field('ملاحظات', inp('note'), 'wide')}</div>
        <p class="small muted">${esc(tr('القيد: من ح/ العملاء إلى ح/ دفعات مقدمة من العملاء (2175) وح/ ضريبة المخرجات.'))}</p>`,
      { ok: 'إصدار', onOk: async f => { const id = await db.rpc('prepay_invoice_post', { p_company: S.cid, p: { party: f.party, date: f.date, amount: n0(f.amount), rate: n0(f.rate), account: blank(f.account), note: blank(f.note) } }); if (typeof zatcaKick === 'function' && S.zatcaOn) zatcaKick(); toast(tr('صدرت الفاتورة')); location.hash = '#/sales/' + id; } });
  },
  /* ---------- bad debts ---------- */
  async bd(box) {
    const [wo, done] = await Promise.all([db.get('payments', Object.assign(C(), { account_code: 'eq.1290', direction: 'eq.in', order: 'date.desc', limit: 200, select: 'invoice_id,date,amount' })), db.get('vat_bad_debts', Object.assign(C(), { order: 'date.desc' }))]);
    const ids = [...new Set(wo.map(w => w.invoice_id).filter(Boolean))].filter(i => !done.some(d => d.invoice_id === i));
    const checks = await Promise.all(ids.map(i => db.rpc('vat_bd_check', { p_company: S.cid, p_invoice: i }).then(c => Object.assign(c, { id: i })).catch(() => null)));
    const invs = done.length ? await db.get('sales_invoices', { id: 'in.(' + done.map(d => d.invoice_id).join(',') + ')', select: 'id,no' }) : [], im = {}; invs.forEach(i => im[i.id] = i.no);
    box.innerHTML = `<div class="card"><h2>${esc(tr('تسوية ضريبة الديون المعدومة'))}</h2><p class="small muted">${esc(tr('اللائحة التنفيذية لنظام ضريبة القيمة المضافة م40(7): تُخفض ضريبة المخرجات عن دين شُطب في الدفاتر إذا تحققت الشروط. وعد يتحقق من الشطب وعمر الدين (حد أدنى في الإعدادات)، وتتأكد أنت من بقية الشروط (جهود التحصيل وإشعار العميل) قبل الترحيل.'))}</p>
      ${tbl([{ t: 'الفاتورة', h: c => `<a href="#/sales/${c.id}" class="num">${esc(c.invoice)}</a>` }, { t: 'التاريخ', h: c => fdate(c.date) }, { t: 'المشطوب', r: 1, h: c => money(c.written_off) }, { t: 'العمر بالأشهر', r: 1, h: c => `<span class="num">${c.months}</span>` },
        { t: 'الضريبة المستردة', r: 1, h: c => money(c.relief) }, { t: '', h: c => c.ok ? `<button class="btn sm pri" data-bp="${c.id}">${esc(tr('ترحيل التسوية'))}</button>` : `<span class="small muted">${esc(c.why.map(tr).join('، '))}</span>` }],
        checks.filter(Boolean), { empty: 'لا توجد ديون مشطوبة بانتظار التسوية', page: false })}</div>
      <div class="card"><h2>${esc(tr('التسويات المرحلة'))}</h2>${tbl([{ t: 'الفاتورة', h: d => `<a href="#/sales/${d.invoice_id}" class="num">${esc(im[d.invoice_id] || '')}</a>` }, { t: 'التاريخ', h: d => fdate(d.date) }, { t: 'المبلغ', r: 1, h: d => money(d.base) },
        { t: 'الضريبة', r: 1, h: d => money(d.vat) }, { t: '', h: d => `<button class="btn sm" data-bx="${d.id}">${esc(tr('إلغاء'))}</button>` }], done, { empty: 'لا توجد تسويات', page: false })}</div>`;
    $$('[data-bp]', box).forEach(b => b.onclick = () => modal(tr('ترحيل تسوية ضريبة الدين المعدوم'), `<label class="row small" style="gap:6px"><input type="checkbox" name="ok" style="width:auto" required> ${esc(tr('تأكدت من جهود التحصيل ومن إشعار العميل وفق شروط المادة'))}</label>
        <div class="fg">${field('التاريخ', `<input type="date" name="d" value="${today()}" max="${today()}">`)}${field('ملاحظات', inp('note'))}</div><p class="small muted">${esc(tr('القيد: من ح/ ضريبة المخرجات (2200) إلى ح/ مصروف خسائر الائتمان (5961).'))}</p>`,
      { ok: 'ترحيل', onOk: async f => { if (!f.ok) throw new Error(tr('أكّد الشروط أولا')); await db.rpc('vat_bd_post', { p_company: S.cid, p_invoice: b.dataset.bp, p_date: f.d, p_note: blank(f.note) }); toast(tr('تم الترحيل')); route(); } }));
    $$('[data-bx]', box).forEach(b => b.onclick = async () => { if (!await confirmBox(tr('إلغاء التسوية'), tr('يُعكس قيد التسوية.'), 'إلغاء التسوية')) return; try { await db.rpc('vat_bd_delete', { p_company: S.cid, p_id: b.dataset.bx }); route(); } catch (e) { toast(errWords(e.message)); } });
  },
  /* ---------- the VAT accounts against the return ---------- */
  async rec(box, { from, to, periodForm, bindPeriod }) {
    const r = await db.rpc('vat_gl_recon', { p_company: S.cid, p_from: from, p_to: to });
    const st = d => Math.abs(n0(d)) < 0.01 ? `<span class="badge ok">${esc(tr('مطابق'))}</span>` : `<span class="badge bad">${money(d)}</span>`;
    const SRC = { sales: 'فواتير المبيعات', purchase: 'فواتير المشتريات', sales_return: 'مرتجعات المبيعات', purchase_return: 'مرتجعات المشتريات', receipt: 'سندات القبض وخصم الدفعات', petty: 'العهد', tax: 'قيود الضرائب', manual: 'قيود يدوية', reversal: 'قيود عكسية', pos: 'نقاط البيع', expense: 'مطالبات المصروفات' };
    box.innerHTML = periodForm() + `<div class="tw"><table><thead><tr><th></th><th class="r">${esc(tr('الدفاتر'))}</th><th class="r">${esc(tr('الإقرار'))}</th><th class="r">${esc(tr('الفرق'))}</th></tr></thead><tbody>
      <tr><td>${esc(tr('ضريبة المخرجات (2200)'))}</td><td class="r num">${money(r.gl_out)}</td><td class="r num">${money(r.ret_out)}</td><td class="r">${st(r.diff_out)}</td></tr>
      <tr><td>${esc(tr('ضريبة المدخلات (1400)'))}</td><td class="r num">${money(r.gl_in)}</td><td class="r num">${money(r.ret_in)}</td><td class="r">${st(r.diff_in)}</td></tr></tbody></table></div>
      <p class="small muted">${esc(tr('الفرق المعتاد: قيد سداد الضريبة للهيئة أو استرداها، والقيود اليدوية على حسابي الضريبة، وتصحيحات الفترات السابقة التي لم تُقيد. راجع كل فرق قبل التقديم.'))}</p>
      <div class="card"><h2>${esc(tr('الحركة حسب المصدر'))}</h2>${tbl([{ t: 'المصدر', h: x => esc(tr(SRC[x.source] || x.source)) }, { t: 'المخرجات', r: 1, h: x => taxNum(x.out) }, { t: 'المدخلات', r: 1, h: x => taxNum(x.in) }], r.by_source, { page: false, search: false })}</div>
      <div class="card"><h2>${esc(tr('القيود اليدوية على حسابي الضريبة'))}</h2>${tbl([{ t: 'القيد', h: x => `<span class="num">${esc(x.no)}</span>` }, { t: 'التاريخ', h: x => fdate(x.date) }, { t: 'البيان', k: 'memo' }, { t: 'الحساب', h: x => `<span class="num">${esc(uN(x.account))}</span>` },
        { t: 'مدين', r: 1, h: x => taxNum(x.debit) }, { t: 'دائن', r: 1, h: x => taxNum(x.credit) }], r.manual, { empty: 'لا توجد قيود يدوية على الضريبة في الفترة', page: false })}</div>`;
    bindPeriod();
  },
  /* ---------- zakat return and income tax ---------- */
  // «زائدة» 2026-12-22: one zakat path: the estimate, the zakat book's differences, the return with its schedules, then posting
  async zk(box, ctx) {
    const st = ctx.q.get('s') === 'est' ? 'est' : 'ret';
    box.innerHTML = `${zkSteps(st)}<div id="zkb"></div>`;
    const sub = $('#zkb', box);
    return st === 'est' ? zakatEstView(sub, ctx.q) : TAX_VIEWS.zkR(sub, ctx);
  },
  async zkR(box, { q, go }) {
    const fm = n0((S.company || {}).fy_end_month) || 12, cy = +today().slice(0, 4);
    const ye0 = (() => { let y = cy; const e = y => new Date(y, fm, 0); if (e(y) >= new Date(today())) y--; const d = e(y); return d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' + String(d.getDate()).padStart(2, '0'); })();
    const ye = q.get('ye') || ye0, yf = (() => { const d = new Date(ye); d.setFullYear(d.getFullYear() - 1); d.setDate(d.getDate() + 1); return d.toISOString().slice(0, 10); })();
    const [saved, set] = await Promise.all([db.get('zakat_returns', Object.assign(C(), { year_end: 'eq.' + ye })).then(r => r[0]).catch(() => null), db.rpc('tax_settings', { p_company: S.cid })]);
    const books = saved ? null : await db.rpc('zakat_inputs', { p_company: S.cid, p_from: yf, p_to: ye }).catch(() => ({}));
    const inp0 = saved ? saved.inputs : books, sch = saved ? saved.schedules : {}, locked = saved && saved.status !== 'draft', mixed = n0(set.saudi_share_pct) < 100;
    const ST = { draft: 'مسودة', filed: 'مقدَّم', assessed: 'صدر الربط', objected: 'معترض عليه', final: 'نهائي' };
    const Z = [['equity', 'حقوق الملكية'], ['liabilities', 'الالتزامات غير المتداولة'], ['deducted', 'الأصول المحسومة (الثابتة)'], ['assets', 'إجمالي الأصول'], ['profit_book', 'صافي الربح الدفتري']];
    const grid = (k, cols, rows) => `<div class="card"><h2>${esc(tr({ provisions: 'جدول المخصصات', dep: 'فرق الإهلاك المحاسبي والزكوي', investments: 'الاستثمارات', other: 'تعديلات أخرى على الربح' }[k]))}</h2>
      <div class="tw"><table class="lines" data-g="${k}"><thead><tr>${cols.map(c => `<th>${esc(tr(c[1]))}</th>`).join('')}<th></th></tr></thead><tbody>${(rows.length ? rows : [{}]).map(r => `<tr>${cols.map(c => `<td><input data-k="${c[0]}" ${c[2] === 'b' ? `type="checkbox" style="width:auto"${r[c[0]] !== false ? ' checked' : ''}` : c[2] === 'n' ? `type="number" step="0.01" value="${esc(r[c[0]] ?? '')}"` : `value="${esc(r[c[0]] || '')}"`}${locked ? ' disabled' : ''}></td>`).join('')}<td>${locked ? '' : `<button type="button" class="btn sm" data-rm>×</button>`}</td></tr>`).join('')}</tbody></table></div>
      ${locked ? '' : `<button type="button" class="btn sm" data-add="${k}">+ ${esc(tr('سطر'))}</button>`}</div>`;
    const G = { provisions: [['name', 'المخصص'], ['opening', 'رصيد أول المدة', 'n'], ['additions', 'المكوّن خلال السنة', 'n'], ['used', 'المستخدم خلال السنة', 'n']], dep: [['name', 'فئة الأصل'], ['book', 'الإهلاك المحاسبي', 'n'], ['zakat', 'الإهلاك الزكوي', 'n']],
      investments: [['name', 'الاستثمار'], ['amount', 'المبلغ', 'n'], ['deduct', 'يُحسم من الوعاء', 'b']], other: [['name', 'البيان'], ['amount', 'المبلغ (+ يضاف للربح)', 'n']] };
    const res = saved ? saved : null;
    box.innerHTML = `<form id="zky" class="row card" style="padding:12px;gap:8px;align-items:flex-end;flex-wrap:wrap"><label class="small">${esc(tr('نهاية السنة المالية'))} <input type="date" name="ye" value="${esc(ye)}" style="width:auto"></label><button class="btn">${esc(tr('عرض'))}</button>
        ${saved ? `<span class="badge ${locked ? 'ok' : 'wait'}">${esc(tr(ST[saved.status]))}</span>` : ''}</form>
      <div class="card"><h2>${esc(tr('عناصر الوعاء'))}</h2><div class="fg" id="zki">${Z.map(([k, t]) => field(t, inp(k, inp0[k] ?? 0, `type="number" step="0.01"${locked ? ' disabled' : ''}`))).join('')}${field('عدد أيام السنة المالية', inp('days', inp0.days || 354, `type="number" min="1" max="800"${locked ? ' disabled' : ''}`))}</div>
        <p class="small muted">${esc(tr('من الدفاتر، وعدّل ما يلزم. المواد: اللائحة التنفيذية لجباية الزكاة 1445هـ (15، 23، 26، 27، 28). معالجة كل مخصص وفق اللائحة: للتحقق.'))}</p></div>
      ${Object.entries(G).map(([k, c]) => grid(k, c, sch[k] || [])).join('')}
      ${mixed ? `<div class="card"><h2>${esc(tr('ضريبة الدخل على حصة الشريك الأجنبي'))}</h2><p class="small">${esc(tr('حصة السعوديين والخليجيين'))} <b class="num">${+set.saudi_share_pct}%</b> · ${esc(tr('نسبة ضريبة الدخل'))} <b class="num">${+set.income_tax_rate}%</b> (${esc(tr('نظام ضريبة الدخل م7'))})</p>
        <div class="fg" id="zkm">${field('الربح الخاضع لضريبة الدخل (يُترك فارغا = الربح المعدل)', inp('profit_tax', saved && saved.mixed ? '' : '', 'type="number" step="0.01"'))}${field('الفروق المؤقتة الخاضعة للضريبة آخر السنة', inp('temp_diff', '', 'type="number" step="0.01"'))}${field('رصيد الضريبة المؤجلة أول السنة (+ التزام)', inp('deferred_prior', '', 'type="number" step="0.01"'))}</div>${locked ? '' : `<button type="button" class="btn sm" id="zkd">${esc(tr('احسب الفروق المؤقتة من الدفاتر'))}</button>`}<div id="zkdr"></div></div>` : ''}
      ${field('ملاحظات', `<textarea id="zkn" rows="2"${locked ? ' disabled' : ''}>${esc(saved && saved.note || '')}</textarea>`)}
      <div class="row" style="gap:8px;margin:10px 0;flex-wrap:wrap">${locked ? '' : `<button class="btn pri" id="zks">${esc(tr('احسب واحفظ'))}</button>`}${saved ? `<button class="btn" id="zkt">${esc(tr('الحالة والشهادة'))}</button><button class="btn" id="zkx">Excel</button><button class="btn" id="zkp">${esc(tr('طباعة'))}</button>` : ''}</div>
      <div id="zkr">${res ? taxZakatRes(res) : ''}</div>`;
    $('#zky', box).onsubmit = e => { e.preventDefault(); go({ ye: formData(e.target).ye }); };
    box.addEventListener('click', e => { const a = e.target.closest('[data-add]'); if (a) { const tb = $(`[data-g="${a.dataset.add}"] tbody`, box), r = tb.rows[0].cloneNode(true); $$('input', r).forEach(i => { if (i.type === 'checkbox') i.checked = true; else i.value = ''; }); tb.appendChild(r); }
      if (e.target.matches('[data-rm]')) { const tb = e.target.closest('tbody'); if (tb.rows.length > 1) e.target.closest('tr').remove(); else $$('input', e.target.closest('tr')).forEach(i => { if (i.type !== 'checkbox') i.value = ''; }); } });
    const readG = k => $$(`[data-g="${k}"] tbody tr`, box).map(tr_ => { const o = {}; $$('input', tr_).forEach(i => o[i.dataset.k] = i.type === 'checkbox' ? i.checked : i.type === 'number' ? (i.value === '' ? null : +i.value) : i.value.trim()); return o; })
      .filter(o => Object.entries(o).some(([k, v]) => k !== 'deduct' && v !== null && v !== ''));
    // 0306, IAS 12: carrying amount against tax base, line by line; a line the books do not know is added by hand below
    if ($('#zkd', box)) $('#zkd', box).onclick = () => busy($('#zkd', box), async () => { try { const x = await db.rpc('deferred_tax_calc', { p_company: S.cid, p_year_end: ye }), more = [];
      const draw = () => { const all = x.rows.concat(more), t = r2(all.reduce((a, r) => a + n0(r.diff), 0));
        $('#zkdr', box).innerHTML = tbl([{ t: 'البند', h: r => esc(uN(r.name)) }, { t: 'القيمة الدفترية', r: 1, h: r => money(r.carrying) }, { t: 'الأساس الضريبي', r: 1, h: r => money(r.base) }, { t: 'الفرق المؤقت', r: 1, h: r => money(r.diff) }], all, { empty: 'لا توجد فروق', page: false, foot: `<td colspan="3">${esc(tr('الإجمالي (+ خاضع، − قابل للخصم)'))}</td><td class="r num"><b>${money(t)}</b></td>` })
          + `<p class="small">${esc(tr('الضريبة المؤجلة آخر السنة'))} = ${money(t)} × ${+x.foreign_pct}% × ${+x.rate}% = <b class="num">${money(r2(t * x.foreign_pct / 100 * x.rate / 100))}</b></p><div class="row small" style="gap:6px;flex-wrap:wrap"><input id="zkn1" placeholder="${esc(tr('بند آخر'))}" style="max-width:220px"><input id="zkc1" type="number" step="0.01" placeholder="${esc(tr('القيمة الدفترية'))}" style="max-width:140px"><input id="zkb1" type="number" step="0.01" placeholder="${esc(tr('الأساس الضريبي'))}" style="max-width:140px"><button type="button" class="btn sm" id="zka1">+</button></div>
          <p class="small muted">${esc(tr('معيار المحاسبة الدولي 12. الأصول من مجموعات الإهلاك الضريبي (م17)، والمخصصات لا تُحسم إلا عند صرفها (م15). الأصل الضريبي المؤجل يُثبت بقدر توقع ربح خاضع يقابله، وهذا حكم محاسبك.'))}</p>`;
        $('#zkm [name=temp_diff]', box).value = t; $('#zkm [name=deferred_prior]', box).value = x.deferred_prior;
        $('#zka1', box).onclick = () => { const n = $('#zkn1', box).value.trim(); if (!n) return; const c = n0($('#zkc1', box).value), b = n0($('#zkb1', box).value); more.push({ name: n, carrying: c, base: b, diff: r2(c - b) }); draw(); }; };
      draw(); } catch (e) { toast(errWords(e.message)); } });
    if ($('#zks', box)) $('#zks', box).onclick = () => busy($('#zks', box), async () => { try {
      const inputs = {}; $$('#zki input', box).forEach(i => inputs[i.name] = n0(i.value)); const m = {}; $$('#zkm input', box).forEach(i => { if (i.value !== '') m[i.name] = +i.value; });
      const r = await db.rpc('zakat_return_save', { p_company: S.cid, p: { year_end: ye, from: yf, inputs, schedules: Object.fromEntries(Object.keys(G).map(k => [k, readG(k)])), mixed: m, note: $('#zkn', box).value } });
      toast(tr('تم الحفظ')); $('#zkr', box).innerHTML = taxZakatRes(r); bindZkPost(r); } catch (e) { toast(errWords(e.message)); } });
    const bindZkPost = r => {
      if ($('#zkzp', box)) $('#zkzp', box).onclick = () => modal(tr('مخصص الزكاة'), `<div class="fg">${field('التاريخ', `<input type="date" name="d" value="${esc(ye)}">`)}${field('المبلغ', inp('a', r.mixed ? r.mixed.zakat : r.result.zakat, 'type="number" min="0.01" step="0.01"'))}</div>`,
        { ok: 'ترحيل', onOk: async f => { await db.rpc('zakat_post', { p_company: S.cid, p_date: f.d, p_amount: +f.a, p_memo: tr('مخصص الزكاة') + ' ' + ye.slice(0, 4) }); toast(tr('تم الترحيل')); } });
      if ($('#zkip', box)) $('#zkip', box).onclick = () => modal(tr('ضريبة الدخل'), `<div class="fg">${field('التاريخ', `<input type="date" name="d" value="${esc(ye)}">`)}${field('الضريبة الجارية', inp('c', r.mixed.income_tax, 'type="number" min="0" step="0.01"'))}${field('حركة الضريبة المؤجلة', inp('m', r.mixed.deferred_move, 'type="number" step="0.01"'))}</div>
        <p class="small muted">${esc(tr('القيد: من ح/ مصروف ضريبة الدخل (5966) إلى ح/ ضريبة الدخل المستحقة (2355)، والمؤجلة إلى الالتزام الضريبي المؤجل (2365) أو من الأصل الضريبي المؤجل (1830).'))}</p>`,
        { ok: 'ترحيل', onOk: async f => { await db.rpc('income_tax_post', { p_company: S.cid, p_date: f.d, p_current: n0(f.c), p_deferred: n0(f.m), p_memo: tr('ضريبة الدخل على حصة الشريك الأجنبي') + ' ' + ye.slice(0, 4) }); toast(tr('تم الترحيل')); } });
    };
    if (res) bindZkPost(res);
    if ($('#zkt', box)) $('#zkt', box).onclick = () => modal(tr('الحالة والشهادة'), `<div class="fg">${field('الحالة', `<select name="status">${Object.entries(ST).filter(([k]) => k !== 'draft' || has('owner', 'admin')).map(([k, t]) => opt(k, tr(t), saved.status)).join('')}</select>`)}
        ${field('تاريخ التقديم', `<input type="date" name="filed_on" value="${esc(saved.filed_on || today())}">`)}${field('رقم المرجع', inp('filed_ref', saved.filed_ref, 'dir="ltr"'))}${field('رقم الشهادة الزكوية', inp('cert_no', saved.cert_no, 'dir="ltr"'))}
        ${field('تنتهي الشهادة في', `<input type="date" name="cert_expiry" value="${esc(saved.cert_expiry || '')}">`)}${field('ملاحظات', inp('note', saved.note), 'wide')}</div><p class="small muted">${esc(tr('الربط والاعتراض عليه يُتابعان من «الربوط والاعتراضات».'))}</p>`,
      { ok: 'حفظ', onOk: async f => { await db.rpc('zakat_return_status', { p_company: S.cid, p_id: saved.id, p: f }); route(); } });
    if ($('#zkx', box)) $('#zkx', box).onclick = () => tablesXlsx(box, tr('الإقرار الزكوي') + ' ' + ye);
    if ($('#zkp', box)) $('#zkp', box).onclick = () => printBlock($('#zkr', box), tr('الإقرار الزكوي') + ' ' + ye);
  },
  /* ---------- withholding tax: the year, treaties ---------- */
  // «زائدة» 2026-12-22: withholding in one tab: the month (what was withheld and its remittance, extras2.js whtMonthView, was #/wht) and the year
  async wht(box, ctx) {
    const v = ctx.q.get('v') === 'y' || ctx.q.get('y') ? 'y' : 'm';
    box.innerHTML = `<div class="seg" style="margin-bottom:12px"><a href="#/tax?t=wht" class="${v === 'm' ? 'on' : ''}">${esc(tr('الشهري'))}</a><a href="#/tax?t=wht&v=y" class="${v === 'y' ? 'on' : ''}">${esc(tr('السنوي والاتفاقيات'))}</a></div><div id="whtb"></div>`;
    const sub = $('#whtb', box);
    return v === 'm' ? whtMonthView(sub, ctx.q) : TAX_VIEWS.whtY(sub, ctx);
  },
  async whtY(box, { q, go }) {
    const y = +(q.get('y') || today().slice(0, 4)), [rows, sup] = await Promise.all([db.rpc('wht_annual', { p_company: S.cid, p_year: y }), db.get('parties', Object.assign(C(), { kind: 'eq.supplier', order: 'name', select: 'id,name,country,wht_treaty_rate,wht_treaty_country,wht_cert_no,wht_cert_expiry' }))]);
    const foreign = sup.filter(p => p.country && p.country !== 'SA' || p.wht_treaty_rate != null);
    box.innerHTML = `<form id="wy" class="row card" style="padding:12px;gap:8px"><label class="small">${esc(tr('السنة'))} <input type="number" name="y" value="${y}" min="2018" max="2100" style="width:110px"></label><button class="btn">${esc(tr('عرض'))}</button><button type="button" class="btn" id="wyx">Excel</button></form>
      <div class="card" id="wyb"><h2>${esc(tr('كشف المستفيدين السنوي'))}</h2>${tbl([{ t: 'المستفيد', h: x => `<span data-nt>${esc(x.party)}</span>` }, { t: 'الدولة', h: x => `<span class="num">${esc(x.country || '')}</span>` }, { t: 'عدد الدفعات', r: 1, h: x => `<span class="num">${x.n}</span>` },
        { t: 'المبالغ المدفوعة', r: 1, h: x => money(x.gross) }, { t: 'الضريبة المستقطعة', r: 1, h: x => `<b>${money(x.tax)}</b>` }, { t: 'المورد للهيئة', r: 1, h: x => money(x.remitted) }, { t: '', h: x => `<button class="btn sm" data-wc="${x.party_id}">${esc(tr('شهادة الخصم'))}</button>` }], rows, { empty: 'لا توجد ضريبة استقطاع في هذه السنة', page: false })}
        <p class="small muted">${esc(tr('متطلب الإقرار السنوي ونموذجه: للتحقق من الهيئة. الشهادة تبيّن للمستفيد المبالغ المستقطعة منه خلال السنة.'))}</p></div>
      <div class="card"><h2>${esc(tr('اتفاقيات منع الازدواج الضريبي'))}</h2><p class="small muted">${esc(tr('النسبة المخفضة تُطبق عند السداد ما دامت شهادة الإقامة الضريبية للمستفيد سارية، وإلا تُطبق النسبة النظامية.'))}</p>
        ${tbl([{ t: 'المورد', h: p => esc(uN(p.name)) }, { t: 'الدولة', h: p => `<span class="num">${esc(p.wht_treaty_country || p.country || '')}</span>` }, { t: 'النسبة المخفضة', r: 1, h: p => p.wht_treaty_rate == null ? '—' : `<span class="num">${+p.wht_treaty_rate}%</span>` },
          { t: 'شهادة الإقامة', h: p => p.wht_cert_no ? `<span class="num">${esc(p.wht_cert_no)}</span> · ${fdate(p.wht_cert_expiry)}${p.wht_cert_expiry < today() ? ` <span class="badge bad">${esc(tr('منتهية'))}</span>` : ''}` : '—' },
          { t: '', h: p => can('purch') || can('vat') ? `<button class="btn sm" data-wt="${p.id}">${esc(tr('تعديل'))}</button>` : '' }], foreign, { empty: 'لا يوجد موردون من خارج المملكة', page: false })}</div>`;
    $('#wy', box).onsubmit = e => { e.preventDefault(); go({ y: formData(e.target).y }); };
    $('#wyx', box).onclick = () => tablesXlsx($('#wyb', box), tr('ضريبة الاستقطاع') + ' ' + y);
    $$('[data-wt]', box).forEach(b => b.onclick = () => { const p = sup.find(x => x.id === b.dataset.wt); modal(uN(p.name), `<div class="fg">${field('دولة الإقامة (حرفان)', inp('country', p.wht_treaty_country || p.country || '', 'dir="ltr" maxlength="2"'))}${field('النسبة المخفضة % (فارغ = بلا اتفاقية)', inp('rate', p.wht_treaty_rate ?? '', 'type="number" min="0" max="100" step="0.01"'))}
        ${field('رقم شهادة الإقامة الضريبية', inp('cert_no', p.wht_cert_no || '', 'dir="ltr"'))}${field('تنتهي في', `<input type="date" name="cert_expiry" value="${esc(p.wht_cert_expiry || '')}">`)}</div>`,
      { ok: 'حفظ', onOk: async f => { await db.rpc('party_wht_set', { p_company: S.cid, p_party: p.id, p: f }); route(); } }); });
    $$('[data-wc]', box).forEach(b => b.onclick = async () => { const x = rows.find(r => r.party_id === b.dataset.wc), recs = await db.get('wht_records', Object.assign(C(), { void_on: 'is.null', party_id: 'eq.' + x.party_id, date: 'gte.' + y + '-01-01', and: `(date.lte.${y}-12-31)`, order: 'date' }));
      const n = document.createElement('div'); n.className = 'pdoc';
      n.innerHTML = printHead(tr('شهادة ضريبة الاستقطاع السنوية') + ' ' + y) + `<p>${esc(tr('المستفيد'))}: <b>${esc(uT(x.party))}</b>${x.country ? ' · ' + esc(x.country) : ''}${x.cert_no ? ' · ' + esc(tr('شهادة الإقامة')) + ' ' + esc(x.cert_no) : ''}</p>
        <table class="kv"><thead><tr><th>${esc(tr('التاريخ'))}</th><th>${esc(tr('نوع الدفعة'))}</th><th>${esc(tr('المبلغ'))}</th><th>${esc(tr('النسبة'))}</th><th>${esc(tr('الضريبة'))}</th></tr></thead><tbody>${recs.map(r => `<tr><td>${fdate(r.date)}</td><td>${esc(tr((typeof WHT_T !== 'undefined' && WHT_T[r.wht_type]) || r.wht_type))}${r.treaty ? ' · ' + esc(tr('اتفاقية')) : ''}</td><td>${money(r.gross)}</td><td>${+r.rate}%</td><td>${money(r.tax)}</td></tr>`).join('')}</tbody>
        <tfoot><tr><td colspan="2">${esc(tr('الإجمالي'))}</td><td>${money(x.gross)}</td><td></td><td><b>${money(x.tax)}</b></td></tr></tfoot></table>
        <p class="small">${esc(tr('نشهد بأننا استقطعنا الضريبة المبينة أعلاه من المبالغ المدفوعة لكم خلال السنة، وتُورَّد لهيئة الزكاة والضريبة والجمارك.'))}</p><div style="margin-top:40px">${esc(tr('الختم والتوقيع'))}: ____________</div>`;
      printWith(n, '@page{size:A4 portrait;margin:14mm}'); });
  },
  /* ---------- transfer pricing ---------- */
  async tp(box, { q, go }) {
    const y = +(q.get('y') || today().slice(0, 4)), [d, ps, rows] = await Promise.all([db.rpc('tp_disclosure', { p_company: S.cid, p_year: y }), db.get('parties', Object.assign(C(), { related_party: 'is.true', select: 'id,name', order: 'name' })),
      db.get('tp_transactions', Object.assign(C(), { year: 'eq.' + y, order: 'created_at' }))]);
    const K = { loan: 'قروض وتمويل', service: 'خدمات', royalty: 'إتاوات', guarantee: 'ضمانات', asset: 'بيع أو شراء أصول', cost_share: 'تقاسم تكاليف', other: 'أخرى' }, pm = {}; ps.forEach(p => pm[p.id] = p.name);
    box.innerHTML = `<form id="tpy" class="row card" style="padding:12px;gap:8px"><label class="small">${esc(tr('السنة'))} <input type="number" name="y" value="${y}" min="2018" max="2100" style="width:110px"></label><button class="btn">${esc(tr('عرض'))}</button><button type="button" class="btn" id="tpx">Excel</button></form>
      <div class="note ${d.rules.files === 'required' ? 'bad' : d.disclosure_required ? 'warn' : ''} small">${esc(tr('إجمالي المعاملات مع الأطراف ذات العلاقة'))} <b>${money(d.total)}</b> · ${esc(tr(d.disclosure_required ? 'نموذج الإفصاح يُقدَّم مع الإقرار أيا كان المبلغ' : 'لا معاملات تستوجب نموذج الإفصاح'))}<br>
        ${esc(tr(d.rules.files === 'required' ? 'الملف الرئيسي والملف المحلي إلزاميان' : d.rules.files === 'optional' ? 'الملف الرئيسي والملف المحلي اختياريان لهذه السنة، ويصبحان إلزاميين للسنوات التي تبدأ من 2027' : 'لا يلزم الملف الرئيسي ولا الملف المحلي'))}
        <div class="muted">${esc(tr(d.rules.zakat_only ? 'مكلف زكوي: لا ملفات حتى 48 مليون ريال في 12 شهرا، وإلزامية من 100 مليون، وبينهما اختيارية حتى مرور ثلاث سنوات من 2024.' : 'مكلف ضريبة دخل أو مختلط: الملفات عند تجاوز 6 ملايين ريال في 12 شهرا.'))} ${esc(tr('المصدر: الدليل الإرشادي الخاص بتسعير المعاملات، هيئة الزكاة والضريبة والجمارك، الإصدار الثالث 2024، الملحق 7.'))}</div></div>
      <div class="card" id="tpb"><h2>${esc(tr('نموذج الإفصاح'))} <span class="small muted num">${d.from} → ${d.to}</span></h2>${tbl([{ t: 'الطرف', h: x => esc(uN(x.name)) }, { t: 'العلاقة', h: x => esc(x.relation || '') }, { t: 'المبيعات له', r: 1, h: x => taxNum(x.sales) }, { t: 'المشتريات منه', r: 1, h: x => taxNum(x.purchases) },
        { t: 'معاملات أخرى', h: x => Object.entries(x.other || {}).map(([k, v]) => esc(tr(K[k] || k)) + ' ' + money(v)).join('<br>') || '—' }], d.rows, { empty: 'لا يوجد أطراف ذات علاقة: حدّدهم من سجل الأطراف ذات العلاقة', page: false })}</div>
      <div class="card"><div class="row" style="justify-content:space-between"><h2 style="margin:0">${esc(tr('معاملات خارج الفواتير'))}</h2><button class="btn" id="tpn">${esc(tr('+ معاملة'))}</button></div>
        ${tbl([{ t: 'الطرف', h: x => esc(pm[x.party_id] || '') }, { t: 'النوع', h: x => esc(tr(K[x.kind])) }, { t: 'الطريقة', h: x => esc(x.method || '—') }, { t: 'المبلغ', r: 1, h: x => money(x.amount) }, { t: 'ملاحظات', k: 'note' }, { t: '', h: x => `<button class="btn sm" data-td="${x.id}">${esc(tr('حذف'))}</button>` }], rows, { empty: 'لا توجد', page: false })}</div>`;
    $('#tpy', box).onsubmit = e => { e.preventDefault(); go({ y: formData(e.target).y }); };
    $('#tpx', box).onclick = () => tablesXlsx($('#tpb', box), tr('أسعار التحويل') + ' ' + y);
    $$('[data-td]', box).forEach(b => b.onclick = async () => { await db.rpc('tp_delete', { p_company: S.cid, p_id: b.dataset.td }); route(); });
    $('#tpn', box).onclick = () => modal(tr('معاملة مع طرف ذي علاقة'), `<div class="fg">${field('الطرف', `<select name="party">${ps.map(p => opt(p.id, uN(p.name))).join('')}</select>`)}${field('النوع', `<select name="kind">${Object.entries(K).map(([k, t]) => opt(k, tr(t))).join('')}</select>`)}
        ${field('المبلغ', inp('amount', '', 'type="number" min="0" step="0.01"'))}${field('طريقة التسعير', `<select name="method"><option value="">—</option>${['CUP', 'RPM', 'CPM', 'TNMM', 'PSM', 'other'].map(m => opt(m, m)).join('')}</select>`)}${field('ملاحظات', inp('note'), 'wide')}</div>`,
      { ok: 'حفظ', onOk: async f => { await db.rpc('tp_save', { p_company: S.cid, p: Object.assign(f, { year: y }) }); route(); } });
  },
  /* ---------- assessments and objections ---------- */
  async as(box) {
    const rows = await db.get('tax_assessments', Object.assign(C(), { order: 'notice_date.desc' })), cases = await db.get('legal_cases', Object.assign(C(), { select: 'id,no,title', order: 'no' })).catch(() => []);
    const TX = { vat: 'ضريبة القيمة المضافة', zakat: 'الزكاة', income: 'ضريبة الدخل', wht: 'ضريبة الاستقطاع', rett: 'ضريبة التصرفات العقارية', excise: 'الضريبة الانتقائية' };
    const ST = { received: 'وصل الإشعار', objected: 'معترض عليه', committee: 'لدى لجنة الفصل', appeal: 'لدى لجنة الاستئناف', accepted: 'مقبول', closed: 'منتهٍ' };
    box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2 style="margin:0">${esc(tr('الربوط والاعتراضات'))}</h2>${can('vat') ? `<button class="btn pri" id="asn">${esc(tr('+ ربط'))}</button>` : ''}</div>
      <p class="small muted">${esc(tr('كل ربط من الهيئة بسنته ونوع الضريبة ومبلغه وغراماته وموعد الاعتراض. يُعترض أمام الهيئة خلال 60 يوما من اليوم التالي لتاريخ الإبلاغ (قواعد عمل اللجان الزكوية والضريبية والجمركية، دليل الأمانة العامة للجان gstc.gov.sa).'))}</p>
      ${tbl([{ t: 'الرقم', h: x => `<span class="num">${esc(x.no)}</span>` }, { t: 'الضريبة', h: x => esc(tr(TX[x.tax])) }, { t: 'الفترة', k: 'period_label' }, { t: 'الإشعار', h: x => fdate(x.notice_date) }, { t: 'المبلغ', r: 1, h: x => money(x.amount) }, { t: 'الغرامات', r: 1, h: x => taxNum(x.penalties) },
        { t: 'آخر موعد للاعتراض', h: x => `${fdate(x.deadline)}${x.status === 'received' && x.deadline < today() ? ` <span class="badge bad">${esc(tr('فات'))}</span>` : ''}` }, { t: 'الحالة', h: x => esc(tr(ST[x.status])) + (x.entry_id ? ` <span class="badge ok">${esc(tr('مرحّل'))}</span>` : '') },
        { t: '', h: x => (can('vat') ? `<button class="btn sm" data-ae="${x.id}">${esc(tr('تعديل'))}</button>` : '') + (['accepted', 'closed'].includes(x.status) && !x.entry_id && can('jepost') ? ` <button class="btn sm" data-ap="${x.id}">${esc(tr('ترحيل'))}</button>` : '') }], rows, { empty: 'لا توجد ربوط', page: false })}</div>`;
    const form = x => modal(tr(x ? 'تعديل الربط' : 'ربط جديد'), `<div class="fg">${field('الضريبة', `<select name="tax">${Object.entries(TX).map(([k, t]) => opt(k, tr(t), x && x.tax)).join('')}</select>`)}${field('الفترة أو السنة', inp('period_label', x && x.period_label))}
        ${field('تاريخ الإشعار', `<input type="date" name="notice_date" value="${esc(x ? x.notice_date : today())}">`)}${field('رقم الإشعار', inp('notice_ref', x && x.notice_ref, 'dir="ltr"'))}${field('مبلغ الربط (الفرق)', inp('amount', x ? x.amount : '', 'type="number" min="0" step="0.01"'))}
        ${field('الغرامات', inp('penalties', x ? x.penalties : 0, 'type="number" min="0" step="0.01"'))}${field('آخر موعد للاعتراض (فارغ = من الإعدادات)', `<input type="date" name="deadline" value="${esc(x ? x.deadline : '')}">`)}
        ${field('الحالة', `<select name="status">${Object.entries(ST).map(([k, t]) => opt(k, tr(t), x ? x.status : 'received')).join('')}</select>`)}${field('تاريخ الاعتراض', `<input type="date" name="objection_date" value="${esc(x && x.objection_date || '')}">`)}
        ${field('اللجنة', inp('committee', x && x.committee))}${field('القضية في الشؤون القانونية', `<select name="legal_case"><option value="">—</option>${cases.map(c => opt(c.id, c.no + ' · ' + uT(c.title), x && x.legal_case_id)).join('')}</select>`)}
        ${field('القرار', inp('decision', x && x.decision), 'wide')}${field('ملاحظات', inp('note', x && x.note), 'wide')}</div>`,
      { ok: 'حفظ', onOk: async f => { await db.rpc('tax_assess_save', { p_company: S.cid, p: Object.assign(f, { id: x ? x.id : null }) }); route(); } });
    if ($('#asn', box)) $('#asn', box).onclick = () => form(null);
    $$('[data-ae]', box).forEach(b => b.onclick = () => form(rows.find(r => r.id === b.dataset.ae)));
    $$('[data-ap]', box).forEach(b => b.onclick = () => modal(tr('ترحيل الربط'), `${field('التاريخ', `<input type="date" name="d" value="${today()}">`)}<p class="small muted">${esc(tr('القيد: مبلغ الربط والغرامات مصروفات، إلى حساب الضريبة المستحقة.'))}</p>`,
      { ok: 'ترحيل', onOk: async f => { await db.rpc('tax_assess_post', { p_company: S.cid, p_id: b.dataset.ap, p_date: f.d }); route(); } }));
  },
  /* ---------- real estate transaction tax ---------- */
  async rt(box) {
    const [rows, fa, acc, set] = await Promise.all([db.get('rett_records', Object.assign(C(), { order: 'date.desc' })), db.get('fixed_assets', Object.assign(C(), { select: 'id,code,name', order: 'code' })).catch(() => []), accounts(), db.rpc('tax_settings', { p_company: S.cid })]);
    box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2 style="margin:0">${esc(tr('ضريبة التصرفات العقارية'))}</h2><button class="btn pri" id="rtn">${esc(tr('+ تصرف عقاري'))}</button></div>
      <p class="small muted">${esc(tr('بيع الأرض أو المبنى يخضع لضريبة التصرفات العقارية بدل ضريبة القيمة المضافة. النسبة من الإعدادات'))} (<span class="num">${set && set.rett_rate != null ? +set.rett_rate + '%' : '—'}</span>)${esc(tr('، والإعفاءات تُسجل بسببها. للتحقق من اللائحة لكل حالة.'))}</p>
      ${tbl([{ t: 'الرقم', h: x => `<span class="num">${esc(x.no)}</span>` }, { t: 'التاريخ', h: x => fdate(x.date) }, { t: 'العقار', k: 'property' }, { t: 'رقم الصك', h: x => `<span class="num">${esc(x.deed_no || '')}</span>` }, { t: 'القيمة', r: 1, h: x => money(x.value) },
        { t: 'الضريبة', r: 1, h: x => x.exempt_reason ? `<span class="small">${esc(tr('معفى'))}: ${esc(x.exempt_reason)}</span>` : `<b>${money(x.tax)}</b>` },
        { t: '', h: x => x.paid_on ? `<span class="badge ok">${esc(tr('سُددت'))} ${fdate(x.paid_on)}</span>` : (n0(x.tax) ? `<button class="btn sm" data-rp="${x.id}">${esc(tr('سداد'))}</button> ` : '') + `<button class="btn sm" data-rd="${x.id}">${esc(tr('حذف'))}</button>` }], rows, { empty: 'لا توجد تصرفات عقارية', page: false })}</div>`;
    $('#rtn', box).onclick = () => modal(tr('تصرف عقاري'), `<div class="fg">${field('العقار', inp('property'), 'wide')}${field('الأصل في السجل', `<select name="asset"><option value="">—</option>${fa.map(a => opt(a.id, a.code + ' · ' + uN(a.name))).join('')}</select>`)}${field('رقم الصك', inp('deed_no', '', 'dir="ltr"'))}
        ${field('المشتري', inp('buyer'))}${field('التاريخ', `<input type="date" name="date" value="${today()}" max="${today()}">`)}${field('قيمة التصرف', inp('value', '', 'type="number" min="0.01" step="0.01"'))}${field('النسبة %', inp('rate', set ? set.rett_rate : '', 'type="number" min="0" max="100" step="0.01"'))}
        ${field('سبب الإعفاء (إن وُجد)', inp('exempt_reason'), 'wide')}</div><p class="small muted">${esc(tr('القيد: من ح/ ضريبة التصرفات العقارية (5969) إلى ح/ ضريبة التصرفات العقارية المستحقة (2357). استبعاد الأصل نفسه من «الأصول الثابتة».'))}</p>`,
      { ok: 'حفظ', onOk: async f => { await db.rpc('rett_save', { p_company: S.cid, p: f }); route(); } });
    $$('[data-rp]', box).forEach(b => b.onclick = () => modal(tr('سداد الضريبة'), `<div class="fg">${field('من', `<select name="a">${taxCash(acc).map(a => opt(a.code, a.code + ' · ' + uN(a.name), '1120')).join('')}</select>`)}${field('التاريخ', `<input type="date" name="d" value="${today()}" max="${today()}">`)}</div>`,
      { ok: 'سداد', onOk: async f => { await db.rpc('rett_pay', { p_company: S.cid, p_id: b.dataset.rp, p_account: f.a, p_date: f.d }); route(); } }));
    $$('[data-rd]', box).forEach(b => b.onclick = async () => { if (!await confirmBox(tr('حذف'), tr('يُعكس قيد الضريبة.'), 'حذف')) return; await db.rpc('rett_delete', { p_company: S.cid, p_id: b.dataset.rd }); route(); });
  },
  /* ---------- excise tax ---------- */
  async ex(box, { from, to, periodForm, bindPeriod }) {
    const set = await db.rpc('tax_settings', { p_company: S.cid });
    if (!set.excise_on) { box.innerHTML = `<div class="note">${esc(tr('الضريبة الانتقائية لمنتجي ومستوردي التبغ ومشروبات الطاقة والمشروبات المحلاة. فعّلها من «الإعدادات» إن كانت منشأتك منهم.'))}</div>`; return; }
    const [r, items, ex] = await Promise.all([db.rpc('excise_return', { p_company: S.cid, p_from: from, p_to: to }), db.get('items', Object.assign(C(), { select: 'id,code,name', order: 'code' })), db.get('excise_items', C())]);
    const CAT = { tobacco: 'التبغ ومشتقاته', energy: 'مشروبات الطاقة', soft: 'المشروبات الغازية', sweetened: 'المشروبات المحلاة', ecig: 'السجائر الإلكترونية وسوائلها', other: 'أخرى' }, im = {}; items.forEach(i => im[i.id] = i);
    box.innerHTML = periodForm() + `<div class="card"><h2>${esc(tr('إقرار الفترة'))}</h2>${tbl([{ t: 'الصنف', h: x => esc(x.code + ' · ' + uN(x.name)) }, { t: 'الفئة', h: x => esc(tr(CAT[x.category])) }, { t: 'الكمية المطروحة', r: 1, h: x => `<span class="num">${+x.qty}</span>` },
        { t: 'السعر المرجعي', r: 1, h: x => money(x.ref_price) }, { t: 'النسبة', r: 1, h: x => `<span class="num">${+x.rate}%</span>` }, { t: 'الضريبة', r: 1, h: x => `<b>${money(x.due)}</b>` }], r.rows, { empty: 'لا أصناف خاضعة', page: false, foot: `<td colspan="5">${esc(tr('الإجمالي'))}</td><td class="r num">${money(r.total)}</td>` })}
      ${r.posted ? `<p class="small">${esc(tr('رُحّلت هذه الفترة'))}: ${money(r.posted.total)}</p>` : n0(r.total) ? `<button class="btn pri" id="exp">${esc(tr('ترحيل الضريبة'))}</button>` : ''}
      <p class="small muted">${esc(tr('الكمية المطروحة = المبيع في الفترة ناقص المرتجع. الفئات والنسب والسعر المرجعي أرقام منشأتك: للتحقق من نظام الضريبة الانتقائية ولائحته وقوائم الهيئة.'))}</p></div>
      <div class="card"><div class="row" style="justify-content:space-between"><h2 style="margin:0">${esc(tr('الأصناف الخاضعة'))}</h2><button class="btn" id="exn">${esc(tr('+ صنف'))}</button></div>
        ${tbl([{ t: 'الصنف', h: x => esc(im[x.item_id] ? im[x.item_id].code + ' · ' + uN(im[x.item_id].name) : '') }, { t: 'الفئة', h: x => esc(tr(CAT[x.category])) }, { t: 'النسبة', r: 1, h: x => `<span class="num">${+x.rate}%</span>` }, { t: 'السعر المرجعي', r: 1, h: x => money(x.ref_price) },
          { t: '', h: x => `<button class="btn sm" data-xd="${x.item_id}">${esc(tr('إزالة'))}</button>` }], ex, { empty: 'لا أصناف', page: false })}</div>`;
    bindPeriod();
    if ($('#exp', box)) $('#exp', box).onclick = () => busy($('#exp', box), async () => { await db.rpc('excise_post', { p_company: S.cid, p_from: from, p_to: to }); toast(tr('تم الترحيل')); route(); });
    $$('[data-xd]', box).forEach(b => b.onclick = async () => { await db.rpc('excise_item_set', { p_company: S.cid, p_item: b.dataset.xd, p: {} }); route(); });
    $('#exn', box).onclick = () => modal(tr('صنف خاضع للضريبة الانتقائية'), `<div class="fg">${field('الصنف', `<select name="item">${items.map(i => opt(i.id, i.code + ' · ' + uN(i.name))).join('')}</select>`, 'wide')}${field('الفئة', `<select name="category">${Object.entries(CAT).map(([k, t]) => opt(k, tr(t))).join('')}</select>`)}
        ${field('النسبة %', inp('rate', '', 'type="number" min="0" max="300" step="0.01"'))}${field('السعر المرجعي للوحدة', inp('ref_price', '', 'type="number" min="0" step="0.0001"'))}</div>`,
      { ok: 'حفظ', onOk: async f => { await db.rpc('excise_item_set', { p_company: S.cid, p_item: f.item, p: { category: f.category, rate: n0(f.rate), ref_price: n0(f.ref_price) } }); route(); } });
  },
  /* ---------- e-invoicing: certificates, customers' invoice flags ---------- */
  async cs(box) {
    const [certs, cust] = await Promise.all([db.rpc('zatca_certs', { p_company: S.cid }).catch(() => []), db.get('parties', Object.assign(C(), { kind: 'eq.customer', select: 'id,name,country,zatca_flags', order: 'name' }))]);
    const FL = { P: 'فوترة عن طرف ثالث', N: 'توريد اسمي', E: 'تصدير', S: 'فاتورة ملخصة', B: 'فوترة ذاتية' };
    box.innerHTML = `<div class="card"><h2>${esc(tr('شهادات الربط مع فاتورة'))}</h2>${tbl([{ t: 'الوحدة', h: c => esc(uN(c.name)) }, { t: 'البيئة', h: c => esc(c.env || '') }, { t: 'تاريخ الربط', h: c => fdate(c.onboarded_at) },
        { t: 'تنتهي في', h: c => c.expires ? `${fdate(c.expires)} <span class="badge ${c.days <= 30 ? 'bad' : 'ok'}">${esc(arCount(c.days, 'يوم'))}</span>` : '—' }], certs, { empty: 'المنشأة غير مربوطة بفاتورة', page: false })}
        <p class="small muted">${esc(tr('تاريخ الانتهاء مقروء من الشهادة نفسها. جدّد الربط من «إعدادات المنشأة» قبل انتهائها حتى لا يتوقف الإرسال.'))}</p></div>
      <div class="card"><h2>${esc(tr('أنواع الفواتير الخاصة للعملاء'))}</h2><p class="small muted">${esc(tr('علامات نوع الفاتورة في الفوترة الإلكترونية. عميل التصدير تصدر فواتيره ضريبية بعلامة التصدير وبدولته. علامة «ملخصة» ونحوها لفاتورة واحدة تُختار في نموذج الفاتورة. متطلبات كل نوع: للتحقق على بوابة المحاكاة قبل أول استخدام.'))}</p>
        ${tbl([{ t: 'العميل', h: p => esc(uN(p.name)) }, { t: 'الدولة', h: p => `<span class="num">${esc(p.country || '')}</span>` }, { t: 'العلامات', h: p => (p.zatca_flags || '').split('').map(c => `<span class="badge info">${esc(tr(FL[c]))}</span>`).join(' ') || '—' },
          { t: '', h: p => can('sales') ? `<button class="btn sm" data-zf="${p.id}">${esc(tr('تعديل'))}</button>` : '' }], cust, { page: true })}</div>`;
    $$('[data-zf]', box).forEach(b => b.onclick = () => { const p = cust.find(x => x.id === b.dataset.zf); modal(uN(p.name), Object.entries(FL).map(([k, t]) => `<label class="row small" style="gap:6px"><input type="checkbox" name="f${k}" style="width:auto"${(p.zatca_flags || '').includes(k) ? ' checked' : ''}> ${esc(tr(t))}</label>`).join(''),
      { ok: 'حفظ', onOk: async f => { await db.rpc('party_zatca_flags_set', { p_company: S.cid, p_party: p.id, p_flags: Object.keys(FL).filter(k => f['f' + k]).join('') }); route(); } }); });
  },
  /* ---------- VAT group ---------- */
  async grp(box, { from, to, periodForm, bindPeriod }) {
    const g = S.group, [r, cos] = await Promise.all([db.rpc('group_vat_return', { p_group: g.id, p_from: from, p_to: to }).catch(e => ({ err: e.message })), Promise.resolve(g.companies || [])]);
    if (r.err) { box.innerHTML = `<div class="note">${esc(errWords(r.err))}</div>`; return; }
    const rows = Object.fromEntries(r.rows.map(x => [x.box, x]));
    box.innerHTML = `<div class="card row" style="gap:8px;align-items:flex-end;flex-wrap:wrap"><label class="row small" style="gap:6px"><input type="checkbox" id="gvo" style="width:auto"${r.vat_group ? ' checked' : ''}> ${esc(tr('شركات المجموعة مسجلة مجموعة ضريبية واحدة'))}</label>
        ${field('العضو الممثل', `<select id="gvr">${cos.map(c => opt(c.id, uN(c.name), r.rep)).join('')}</select>`)}<button class="btn" id="gvs">${esc(tr('حفظ'))}</button></div>` + periodForm() + `
      <div class="tw"><table><thead><tr><th>${esc(tr('البند'))}</th><th class="r">${esc(tr('المبلغ'))}</th><th class="r">${esc(tr('التعديلات'))}</th><th class="r">${esc(tr('الضريبة'))}</th></tr></thead><tbody>
        ${VR_ROWS.map(([k, t]) => `<tr><td>${esc(tr(t))}</td><td class="r num">${taxNum(rows[k].amount)}</td><td class="r num">${taxNum(rows[k].adj)}</td><td class="r num">${taxNum(rows[k].vat)}</td></tr>`).join('')}
        <tr><td colspan="3">${esc(tr('ضريبة الاحتساب العكسي (مخرجات تقابل المدخلات أعلاه)'))}</td><td class="r num">${money(r.rc_output)}</td></tr><tr><td colspan="3">${esc(tr('تصحيحات الفترات السابقة'))}</td><td class="r num">${money(r.corr)}</td></tr></tbody>
        <tfoot><tr><td colspan="3">${esc(tr('صافي الضريبة للمجموعة'))}</td><td class="r num">${money(r.net)}</td></tr></tfoot></table></div>
      <p class="small muted">${esc(tr('مجموع إقرارات شركات المجموعة بعد استبعاد التوريدات بين الشركات الشقيقة. يقدّمه العضو الممثل.'))}</p>
      ${tbl([{ t: 'الشركة', h: x => esc(uN(x.name)) }, { t: 'صافي الضريبة', r: 1, h: x => money(x.return.net) }], r.companies, { page: false, search: false })}`;
    bindPeriod();
    $('#gvs', box).onclick = () => busy($('#gvs', box), async () => { try { await db.rpc('group_vat_set', { p_group: g.id, p_on: $('#gvo', box).checked, p_rep: $('#gvr', box).value || null }); toast(tr('تم الحفظ')); } catch (e) { toast(errWords(e.message)); } });
  },
  /* ---------- settings ---------- */
  async set(box) {
    const s = await db.rpc('tax_settings', { p_company: S.cid });
    const F = [['vat_rc_rate', 'نسبة الاحتساب العكسي %', 'number'], ['vat_bd_months', 'الحد الأدنى لعمر الدين لتسوية ضريبته (أشهر، للتحقق)', 'number'], ['vat_apport_pct', 'نسبة الخصم المؤقتة للتوزيع % (فارغ = نسبة الفترة)', 'number'],
      ['saudi_share_pct', 'حصة الملاك السعوديين والخليجيين %', 'number'], ['income_tax_rate', 'نسبة ضريبة الدخل % (م7: 20%)', 'number'],
      ['rett_rate', 'نسبة ضريبة التصرفات العقارية % (للتحقق)', 'number'], ['objection_days', 'مدة الاعتراض على الربط بالأيام (60 من اليوم التالي للتبليغ)', 'number']];
    box.innerHTML = `<form id="txs" class="card" novalidate><div class="fg">${F.map(([k, t]) => field(t, inp(k, s[k] ?? '', 'type="number" step="0.01" min="0"'))).join('')}
      <label class="row small" style="gap:6px"><input type="checkbox" name="vat_apport" style="width:auto"${s.vat_apport ? ' checked' : ''}> ${esc(tr('للمنشأة توريدات معفاة: توزيع ضريبة المدخلات المشتركة'))}</label>
      <label class="row small" style="gap:6px"><input type="checkbox" name="excise_on" style="width:auto"${s.excise_on ? ' checked' : ''}> ${esc(tr('المنشأة تنتج أو تستورد سلعا انتقائية'))}</label></div>
      <p class="small muted">${esc(tr('الأرقام المعلّمة «للتحقق» قيم افتراضية من النصوص المنشورة؛ راجعها مع النص الرسمي الساري ومع محاسبك.'))}</p><button class="btn pri">${esc(tr('حفظ'))}</button></form>`;
    $('#txs', box).onsubmit = async e => { e.preventDefault(); const f = formData(e.target), p = {}; F.forEach(([k]) => p[k] = f[k] === '' ? (k === 'vat_apport_pct' ? '' : null) : +f[k]); Object.keys(p).forEach(k => p[k] === null && delete p[k]);
      p.vat_apport = !!f.vat_apport; p.excise_on = !!f.excise_on; try { await db.rpc('tax_settings_set', { p_company: S.cid, p }); toast(tr('تم الحفظ')); } catch (er) { toast(errWords(er.message)); } };
  },
};

function taxZakatRes(r) {
  const x = r.result || {}, i = r.inputs || {}, m = r.mixed, row = (t, v, b) => `<tr><td>${b ? '<b>' : ''}${esc(tr(t))}${b ? '</b>' : ''}</td><td class="r num">${b ? '<b>' : ''}${v}${b ? '</b>' : ''}</td></tr>`;
  return `<div class="card"><h2>${esc(tr('النتيجة'))}</h2><div class="tw"><table><tbody>${row('صافي الربح الدفتري', money(i.profit_book))}${row('تعديلات المخصصات', money(i.adj_provisions))}${row('فرق الإهلاك', money(i.adj_dep))}${row('تعديلات أخرى', money(i.adj_other))}
    ${row('صافي الربح المعدل', money(i.profit_adj), 1)}${row('الاستثمارات المحسومة', money(i.inv_deducted))}${row('الوعاء الزكوي', money(x.base), 1)}${row('الزكاة على كامل الوعاء', money(x.zakat), 1)}
    ${m ? row('الزكاة على حصة السعوديين والخليجيين', money(m.zakat), 1) + row('وعاء ضريبة الدخل (حصة الأجنبي)', money(m.tax_base)) + row('ضريبة الدخل', money(m.income_tax), 1) + row('حركة الضريبة المؤجلة', money(m.deferred_move)) : ''}</tbody></table></div>
    <div class="row" style="gap:8px;flex-wrap:wrap">${can('jepost') && n0(m ? m.zakat : x.zakat) > 0 ? `<button class="btn" id="zkzp">${esc(tr('تسجيل مخصص الزكاة في الدفاتر'))}</button>` : ''}${can('jepost') && m && (n0(m.income_tax) || n0(m.deferred_move)) ? `<button class="btn" id="zkip">${esc(tr('ترحيل ضريبة الدخل'))}</button>` : ''}</div></div>`;
}

// the documents behind a row of the return
async function taxDocs(from, to, box_) {
  const rows = await db.rpc('vat_return_docs', { p_company: S.cid, p_from: from, p_to: to, p_box: box_ }), t = (VR_ROWS.find(x => x[0] === box_) || [, box_])[1];
  const link = x => ['invoice', 'debit', 'prepay', 'baddebt', 'prepay_use'].includes(x.kind) || (x.kind === 'credit' && box_.startsWith('s')) ? '#/sales/' + x.doc_id : ['bill'].includes(x.kind) || (x.kind === 'credit' && box_.startsWith('p')) ? '#/purchases/' + x.doc_id : x.kind === 'customs' ? '#/tax?t=imp' : x.kind === 'petty' ? '#/petty' : '';
  modal(tr(t), tbl([{ t: 'النوع', h: x => esc(tr(VR_KIND[x.kind] || x.kind)) }, { t: 'الرقم', h: x => link(x) ? `<a href="${link(x)}" class="num" data-ia="dlgx">${esc(x.no || '')}</a>` : `<span class="num">${esc(x.no || '')}</span>` }, { t: 'التاريخ', h: x => fdate(x.date) },
    { t: 'الطرف', h: x => esc(uT(x.party) || '') }, { t: 'المبلغ', r: 1, h: x => taxNum(x.amount) }, { t: 'التعديلات', r: 1, h: x => taxNum(x.adj) }, { t: 'الضريبة', r: 1, h: x => money(x.vat) }], rows, { empty: 'لا توجد مستندات', page: false }), { wide: true });
}

/* ---------- hooks in the invoice and bill screens (finance.js) ---------- */
// buttons on a document's page: a bill's tax treatment; a sales invoice: deduct an advance (outside the e-invoicing chain), bad-debt relief
function taxDocHook(page, key, doc, lines, inChain) {
  const row = $('.head .row', page); if (!row || doc.status !== 'posted' || doc.is_opening) return;
  const add = (id, t) => { const b = document.createElement('button'); b.className = 'btn'; b.id = id; b.type = 'button'; b.textContent = tr(t); row.appendChild(b); return b; };
  if (key === 'purchases' && (can('vat') || can('purch'))) {
    const T = { domestic: 'محلية', import: 'استيراد سلع (الضريبة في الجمارك)', rc: 'احتساب عكسي (خدمة من مورد غير مقيم)' }, CAT = { '': 'تلقائي حسب النسبة', S: 'خاضع للنسبة الأساسية', Z: 'نسبة الصفر', E: 'معفى', O: 'خارج النطاق' }, USE = { t: 'لتوريدات خاضعة', x: 'لتوريدات معفاة', c: 'مشترك' };
    if (doc.vat_treat && doc.vat_treat !== 'domestic') row.insertAdjacentHTML('afterbegin', `<span class="badge info" style="align-self:center">${esc(tr(T[doc.vat_treat]))}${n0(doc.rc_vat) ? ' · ' + money(doc.rc_vat) : ''}</span>`);
    add('txb', 'المعالجة الضريبية').onclick = () => modal(tr('المعالجة الضريبية للفاتورة'), `${field('المعالجة', `<select name="treat">${Object.entries(T).map(([k, t]) => opt(k, tr(t), doc.vat_treat || 'domestic')).join('')}</select>`)}
      <div class="tw"><table><thead><tr><th>${esc(tr('البند'))}</th><th class="r">${esc(tr('المبلغ'))}</th><th>${esc(tr('فئة الضريبة'))}</th><th>${esc(tr('الاستخدام'))}</th></tr></thead><tbody>${lines.map(l => `<tr><td><span class="num">${esc(l.account_code || '')}</span> ${+l.qty} × ${moneyN(l.unit_price)} · ${+l.vat_rate}%</td><td class="r num">${money(l.amount)}</td>
        <td><select name="c${l.id}">${Object.entries(CAT).map(([k, t]) => opt(k, tr(t), l.vat_cat || '')).join('')}</select></td><td><select name="u${l.id}">${Object.entries(USE).map(([k, t]) => opt(k, tr(t), l.input_use || 't')).join('')}</select></td></tr>`).join('')}</tbody></table></div>
      <p class="small muted">${esc(tr('الاحتساب العكسي: ضريبة مخرجات ومدخلات بنسبة الإعدادات على البنود الخاضعة (قيد من 1400 إلى 2200). الاستيراد: تُسجل ضريبة البيان الجمركي من «مركز الضرائب». الاستخدام يهم المنشأة ذات التوريدات المعفاة فقط.'))}</p>`,
      { ok: 'حفظ', wide: true, onOk: async f => { const r = await db.rpc('bill_tax_set', { p_company: S.cid, p_bill: doc.id, p: { treat: f.treat, lines: lines.map(l => ({ id: l.id, cat: f['c' + l.id] || null, use: f['u' + l.id] })) } }); toast(r.rc_vat ? tr('احتُسبت الضريبة عكسيا') + ' ' + money(r.rc_vat) : tr('تم الحفظ')); route(); } });
  }
  if (key === 'sales' && doc.doc_type === 'invoice' && !inChain && can('sales')) {
    db.rpc('prepay_open', { p_company: S.cid, p_party: doc.party_id }).then(pp => { if (!pp.length) return;
      add('txp', 'خصم دفعة مقدمة').onclick = () => modal(tr('خصم دفعة مقدمة'), `${field('الدفعة المقدمة', `<select name="p">${pp.map(p => opt(p.id, p.no + ' · ' + tr('المتبقي') + ' ' + moneyN(p.left))).join('')}</select>`)}${field('المبلغ شامل الضريبة', inp('a', pp[0].left, 'type="number" min="0.01" step="0.01"'))}`,
        { ok: 'خصم', onOk: async f => { await db.rpc('prepay_apply', { p_company: S.cid, p_invoice: doc.id, p_prepay: f.p, p_amount: n0(f.a) }); toast(tr('خُصمت الدفعة المقدمة')); route(); } }); }).catch(() => {});
  }
  if (key === 'sales' && can('vat')) db.get('payments', { invoice_id: 'eq.' + doc.id, account_code: 'eq.1290', select: 'id' }).then(w => { if (w.length) add('txd', 'تسوية ضريبة الدين المعدوم').onclick = () => { location.hash = '#/tax?t=bd'; }; }).catch(() => {});
}

// the sales invoice form: advances to deduct and the invoice's own flags (sent in one call with the invoice: post_sales_invoice_tax)
function taxFormHook(page) {
  const at = $('#derr', page); if (!at) return;
  at.insertAdjacentHTML('beforebegin', `<div id="txf" class="card" style="margin-top:10px;padding:10px" hidden><b class="small">${esc(tr('خصم دفعة مقدمة'))}</b><div id="txfl"></div></div>
    <details class="small" style="margin-top:8px"><summary>${esc(tr('نوع الفاتورة في الفوترة الإلكترونية'))}</summary><div class="row" style="gap:12px;flex-wrap:wrap;margin-top:6px">${[['S', 'فاتورة ملخصة'], ['P', 'فوترة عن طرف ثالث'], ['N', 'توريد اسمي'], ['B', 'فوترة ذاتية']].map(([k, t]) => `<label class="row" style="gap:6px"><input type="checkbox" data-zf="${k}" style="width:auto"> ${esc(tr(t))}</label>`).join('')}</div></details>`);
  const load = async () => { const pid = ($('#dpt', page) || {}).value, w = $('#txf', page); if (!pid) return; const pp = await db.rpc('prepay_open', { p_company: S.cid, p_party: pid }).catch(() => []);
    w.hidden = !pp.length; $('#txfl', page).innerHTML = pp.map(p => `<label class="row small" style="gap:6px;margin-top:4px"><input type="checkbox" data-pp="${p.id}" style="width:auto"> <span class="num">${esc(p.no)}</span> · ${fdate(p.date)} · ${esc(tr('المتبقي'))} ${money(p.left)}
      <input type="number" data-pa="${p.id}" value="${p.left}" min="0.01" max="${p.left}" step="0.01" style="width:130px"></label>`).join(''); };
  if ($('#dpt', page)) $('#dpt', page).addEventListener('change', load);
  load();
}
function taxFormData(page) {
  const prepays = $$('[data-pp]', page).filter(c => c.checked).map(c => ({ id: c.dataset.pp, amount: n0(($(`[data-pa="${c.dataset.pp}"]`, page) || {}).value) })).filter(x => x.amount > 0);
  const flags = $$('[data-zf]', page).filter(c => c.checked).map(c => c.dataset.zf).join('');
  return prepays.length || flags ? { prepays, flags } : null;
}
