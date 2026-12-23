/* ===== 0333 reports «غير موجودة» part A — what other files and the sign-in-free link use (the screens are in rptnv.js, loaded on demand) =====
   · any table marked data-srt (the analytics and the interactive report) sorts by a click on its column title (RNP.cmp), Enter or Space too
   · the dashboards' measures a company target can follow (KPI_DM), the target form (kpiGoalForm, also from the KPI library #/kpis)
   · a kept report copy drawn for reading and printing (rnCopyHtml), the outsider's private link #/rl/<64 hex> (rlPublicView) */
function rnSortTh(th) {
  const t = th.closest('table'), body = t && t.tBodies[0]; if (!body || body.rows.length < 2) return;
  const i = [...th.parentNode.children].indexOf(th), dir = th.getAttribute('aria-sort') === 'ascending' ? 'descending' : 'ascending';
  [...th.parentNode.children].forEach(x => { if (x.hasAttribute('tabindex')) x.setAttribute('aria-sort', 'none'); });
  th.setAttribute('aria-sort', dir);
  const key = r => { const c = r.cells[i]; return !c ? '' : c.dataset.v != null ? c.dataset.v : c.textContent; };
  const rows = [...body.rows].map((r, n) => [r, key(r), n]);
  rows.sort((a, b) => RNP.cmp(a[1], b[1]) * (dir === 'ascending' ? 1 : -1) || a[2] - b[2]);
  rows.forEach(([r]) => body.appendChild(r));
}
document.addEventListener('click', e => { const th = e.target.closest && e.target.closest('table[data-srt] thead th'); if (th && !e.target.closest('a,button,input,select')) rnSortTh(th); });
document.addEventListener('keydown', e => { const th = e.target; if ((e.key === 'Enter' || e.key === ' ') && th && th.matches && th.matches('table[data-srt] thead th')) { e.preventDefault(); rnSortTh(th); } });
// the head of a sortable table: each title a keyboard stop that announces its order (WCAG 2.1.1, 4.1.2)
const rnTh = (t, cls) => `<th tabindex="0" aria-sort="none" title="${esc(tr('اضغط للترتيب'))}"${cls ? ` class="${cls}"` : ''}>${esc(tr(t))}</th>`;

/* ----- company targets on the dashboards' figures (kpi_lib d_*) ----- */
const KPI_DM = { d_sales: 'المبيعات قبل الضريبة', d_net_sales: 'صافي المبيعات بعد المرتجعات', d_profit: 'صافي الربح', d_collections: 'المحصّل من العملاء', d_expenses: 'المصروفات',
  d_purchases: 'المشتريات', d_payroll: 'تكلفة الرواتب', d_new_hires: 'الموظفون الجدد', d_headcount: 'عدد الموظفين', d_saudization: 'نسبة نطاقات (الموزونة) ٪',
  d_receivables: 'المستحق على العملاء', d_payables: 'المستحق للموردين', d_cash: 'رصيد الصندوق والبنك', d_overdue: 'فواتير العملاء المتأخرة (عدد)', d_stock_value: 'قيمة المخزون',
  d_low_stock: 'أصناف تحت حد الطلب', d_open_tickets: 'تذاكر العملاء المفتوحة', d_gross_margin: 'هامش الربح الإجمالي ٪', d_wps_on_time: 'رواتب صُرفت في موعدها ٪ (حماية الأجور)' };
const KPI_PER = { month: 'الشهر الحالي', quarter: 'الربع الحالي من السنة المالية', year: 'السنة المالية الحالية' };
async function kpiGoalForm(k, done) {
  const [brs, deps, krs] = await Promise.all([db.get('branches', { company_id: 'eq.' + S.cid, order: 'code', select: 'id,code,name,name_en' }).catch(() => []),
    db.get('departments', { company_id: 'eq.' + S.cid, order: 'name', select: 'id,name,name_en' }).catch(() => []),
    db.get('okr_key_results', { company_id: 'eq.' + S.cid, select: 'id,title,objective_id', order: 'title' }).catch(() => [])]);
  const nm = x => (LANG === 'en' && x.name_en) || x.name;
  modal(tr(k ? 'تعديل الهدف' : 'هدف جديد على مؤشر'), `<div class="fg">${field('اسم الهدف', inp('name', k ? k.name : '', 'required maxlength="150" minlength="3"'), 'wide')}
    ${field('المؤشر', `<select name="metric" required>${Object.entries(KPI_DM).map(([m, t]) => opt(m, tr(t), k ? k.metric : 'd_sales')).join('')}</select>`)}
    ${field('الفترة', `<select name="period">${Object.entries(KPI_PER).map(([m, t]) => opt(m, tr(t), (k && k.period) || 'month')).join('')}</select>`)}
    ${field('المستهدف', inp('target', k ? k.target : '', 'type="number" step="any" required'))}
    ${field('يتحقق عندما تكون القيمة', `<select name="direction">${opt('above', tr('المستهدف أو أعلى'), k ? k.direction : 'above')}${opt('below', tr('المستهدف أو أقل'), k ? k.direction : 'above')}</select>`)}
    ${field('خط التنبيه (اختياري)', inp('warn', k && k.warn != null ? k.warn : '', 'type="number" step="any"'))}
    ${brs.length ? field('الفرع', `<select name="branch_id"><option value="">${esc(tr('كل الفروع'))}</option>${brs.map(b => opt(b.id, b.code + ' · ' + nm(b), k && k.branch_id)).join('')}</select>`) : ''}
    ${field('القسم (لمؤشرات الموظفين)', `<select name="dept_id"><option value="">${esc(tr('كل الأقسام'))}</option>${deps.map(d => opt(d.id, nm(d), k && k.dept_id)).join('')}</select>`)}
    ${field('النتيجة الرئيسية المرتبطة (OKR)', `<select name="kr_id"><option value="">—</option>${krs.map(r => opt(r.id, r.title, k && k.kr_id)).join('')}</select>`, 'wide')}
    ${field('المسؤول', inp('owner_name', k ? k.owner_name || '' : '', 'maxlength="150"'))}
    ${k ? `<label class="row small" style="gap:6px"><input type="checkbox" name="active" style="width:auto"${k.active === false ? '' : ' checked'}> ${esc(tr('نشط'))}</label>` : ''}</div>
    <p class="small muted">${esc(tr('الرقم الفعلي يُحسب من لوحات وعد نفسها للفترة الجارية. كل مستخدم يرى من الأهداف ما تعرضه له لوحاته فقط. النتيجة الرئيسية المرتبطة تأخذ الرقم الفعلي عند «تحديث من بيانات وعد».'))}</p>`,
  { ok: 'حفظ', wide: true, onOk: async f => {
    await db.rpc('kpi_goal_save', { p_company: S.cid, p_id: k ? k.id : null, p: { name: f.name, metric: f.metric, period: f.period, target: f.target, direction: f.direction, warn: f.warn,
      branch_id: f.branch_id || '', dept_id: f.dept_id || '', kr_id: f.kr_id || '', owner_name: f.owner_name, active: k ? !!f.active : true, perspective: k ? k.perspective : null } });
    toast(tr('تم الحفظ')); if (done) done(); else route(); } });
}

/* ----- a kept copy, for reading and printing ----- */
const RN_K = { day: 'التقرير اليومي', week: 'التقرير الأسبوعي', month: 'التقرير الشهري', quarter: 'التقرير الربعي', half: 'التقرير النصف سنوي', year: 'التقرير السنوي', custom: 'تقرير لفترة محددة' };
function rnDayHtml(c) {
  const d = c.data || {}, y = d.y || {}, a = d.att, row = (l, v) => `<tr><td>${esc(tr(l))}</td><td class="r num">${v}</td></tr>`;
  const has = k => y[k] != null;
  return `<div class="tw"><table><tbody>${has('sales') ? row('مبيعات اليوم', money(y.sales)) + row('عدد الفواتير', esc(String(n0(y.sales_n)))) : ''}${has('collected') ? row('المحصّل في اليوم', money(y.collected)) : ''}
    ${has('paid_out') ? row('المدفوع في اليوم', money(y.paid_out)) : ''}${has('cash') ? row('رصيد الصندوق والبنك', money(y.cash)) : ''}${has('overdue') ? row('فواتير عملاء متأخرة', esc(String(n0(y.overdue_n))) + ' · ' + money(y.overdue)) : ''}
    ${a ? row('الحضور', esc(n0(a.present) + ' / ' + n0(a.expected))) + row('المتأخرون', esc(String(n0(a.late)))) + row('في إجازة', esc(String(n0(a.on_leave)))) + row('لم يسجلوا حضورا', esc(String(n0(a.missing)))) : ''}
    ${d.pending != null ? row('طلبات بانتظار الاعتماد', esc(String(n0(d.pending)))) : ''}</tbody></table></div>`;
}
function rnCopyHtml(c) {
  const body = c.kind === 'day' ? rnDayHtml(c) : boardReportHtml({ data: c.data, to: c.to });
  return `<div class="small muted" style="margin-bottom:8px">${esc(tr(RN_K[c.kind] || c.kind))} · <span class="num">${esc(c.from)}${c.to !== c.from ? ' → ' + esc(c.to) : ''}</span>${c.name ? ' · ' + esc(tr('أُرسل إلى')) + ' ' + escN(c.name) : ''}${c.sent_at ? ' · <span class="num">' + esc(String(c.sent_at).slice(0, 16).replace('T', ' ')) + '</span>' : ''}</div>${body}`;
}

/* ----- the outsider's private link: no sign-in ----- */
const rlToken = () => (location.hash.match(/^#\/rl\/([0-9a-f]{64})/) || [])[1] || null;
async function rlPublicView(token) {
  document.title = tr('تقرير الإدارة') + ' · ' + tr('وعد');
  $('#app').innerHTML = `<div class="portal"><div class="muted">${esc(tr('جاري التحميل…'))}</div></div>`; const box = $('.portal'); let o;
  try { o = await db.rpc('report_link_view', { p_token: token }); } catch (e) { box.innerHTML = `<div class="card"><h2>${esc(tr('الرابط غير صالح'))}</h2><p class="muted">${esc(e.message)}</p></div>`; return; }
  box.innerHTML = `<div class="phead"><div><h1>${escN(o.company, o.company_en)}</h1><div class="small muted">${esc(tr(RN_K[o.kind] || o.kind))} · <span class="num">${esc(o.from)} → ${esc(o.to)}</span> · ${escN(o.name)}</div></div>
      <div class="row" style="gap:6px"><button type="button" class="btn sm" id="rlp">${esc(tr('طباعة أو حفظ PDF'))}</button><button class="btn sm" id="plg">${LANG === 'en' ? 'العربية' : 'English'}</button></div></div>
    <div class="card" id="rlb">${rnCopyHtml(Object.assign({}, o, { name: '' }))}</div>
    <p class="small muted" style="text-align:center">${esc(tr('رابطك خاص بك، لا تشاركه مع أحد.'))} ${esc(tr('صلاحية الرابط حتى'))} <span class="num">${esc(String(o.expires_at).slice(0, 10))}</span> · ${esc(tr('نظام وعد'))}</p>`;
  $('#plg').onclick = () => { setLang(LANG === 'en' ? 'ar' : 'en'); rlPublicView(token); };
  $('#rlp').onclick = () => printBlock($('#rlb'), (o.company || '') + ' · ' + tr(RN_K[o.kind] || '') + ' ' + o.from + ' → ' + o.to);
}
