void 's';
const CLAIM_KIND = { advance: 'دفعة مقدمة', interim: 'مستخلص جارٍ', final: 'مستخلص ختامي' };
async function projectClaimsTab(body, p) {
const [boq, claims, ct] = await Promise.all([db.get('project_boq', Object.assign(C(), { project_id: 'eq.' + p.id, order: 'sort,created_at' })),
db.get('project_claims', Object.assign(C(), { project_id: 'eq.' + p.id, order: 'date,created_at' })), db.rpc('project_contract', { p_project: p.id })]);
const claimLive = c => c.status === 'approved' && (n0(c.net) <= 0 || n0(c.credited) < n0(c.net) - 0.004);
const approved = claims.filter(claimLive), lastQty = {};
approved.filter(c => c.kind !== 'advance').forEach(c => (c.lines || []).forEach(l => { lastQty[l.boq] = Math.max(n0(lastQty[l.boq]), n0(l.qty)); }));
const hasFinal = approved.some(c => c.kind === 'final');
const boqOpen = can('sales') && !claims.some(c => c.status === 'approved' && c.kind !== 'advance');   
const kpi = (t, v) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num">${v}</div></div>`;
body.innerHTML = `<div class="grid" style="margin-bottom:14px">${kpi('قيمة البنود', money(ct.boq_total))}${kpi('المنفذ المعتمد', money(ct.certified))}
      ${kpi('الدفعة المقدمة', money(ct.advance))}${kpi('المسترد منها', money(ct.recovered))}${kpi('محتجز الضمان لدى العميل', money(ct.retention))}</div>
    <div class="card" id="boqc"><div class="row" style="justify-content:space-between;align-items:center"><h2>${esc(tr('بنود العقد (جدول الكميات)'))}</h2>${boqOpen ? `<button class="btn sm pri" id="nboq">${esc(tr('بند جديد'))}</button>` : ''}</div>
      ${tbl([{ t: 'الرمز', h: b => `<span class="num">${esc(b.code || '')}</span>` }, { t: 'البند', h: b => esc(uT(b.description)) + (b.co_id ? ` <span class="badge info small">${esc(tr('أمر تغيير'))}</span>` : '') }, { t: 'الوحدة', h: b => esc(uN(b.unit) || '') },
{ t: 'الكمية', r: 1, h: b => qtyTxt(b.qty) }, { t: 'السعر', r: 1, h: b => money(b.rate) }, { t: 'القيمة', r: 1, h: b => money(r2(n0(b.qty) * n0(b.rate))) },
{ t: 'المنفذ', r: 1, h: b => `${qtyTxt(lastQty[b.id] || 0)} <span class="small muted">${n0(b.qty) ? Math.round(100 * n0(lastQty[b.id]) / n0(b.qty)) : 0}%</span>` }], boq,
{ empty: can('sales') ? 'أضف بنود العقد بكمياتها وأسعارها' : 'لا بنود بعد. يكتب المبيعات أو المالية بنود العقد وأسعارها', onRow: true, foot: `<td colspan="5">${esc(tr('الإجمالي'))}</td><td class="r num">${money(ct.boq_total)}</td><td></td>` })}
      ${!boqOpen && approved.some(c => c.kind !== 'advance') ? `<p class="small muted">${esc(tr('بعد اعتماد مستخلص تتغير بنود العقد بأمر تغيير يوافق عليه العميل.'))}</p>` : ''}</div>
    <div class="card" id="clmc"><div class="row" style="justify-content:space-between;align-items:center;flex-wrap:wrap;gap:6px"><h2>${esc(tr('المستخلصات'))}</h2>
      ${can('sales') && !hasFinal ? `<div class="row" style="gap:6px"><button class="btn sm" id="nadv">${esc(tr('دفعة مقدمة'))}</button><button class="btn sm pri" id="nclm">${esc(tr('مستخلص جديد'))}</button></div>` : ''}</div>
      ${tbl([{ t: 'الرقم', h: c => `<span class="num">${esc(c.no)}</span>` }, { t: 'النوع', h: c => esc(tr(CLAIM_KIND[c.kind])) }, { t: 'التاريخ', h: c => fdate(c.date) },
{ t: 'أعمال الفترة', r: 1, h: c => money(c.this_gross) }, { t: 'استرداد الدفعة', r: 1, h: c => n0(c.advance_recovery) ? money(c.advance_recovery) : '' },
{ t: 'قيمة الفاتورة', r: 1, h: c => money(c.net) }, { t: 'الضريبة', r: 1, h: c => money(c.vat) }, { t: 'المحتجز', r: 1, h: c => n0(c.retention) ? money(c.retention) + (c.retention_released_on ? ` <span class="badge ok">${esc(tr('استُلم'))}</span>` : '') : '' },
{ t: 'المطلوب سداده', r: 1, h: c => `<b>${money(c.payable)}</b>` }, { t: 'الحالة', h: c => c.status !== 'approved' ? `<span class="badge">${esc(tr('مسودة'))}</span>` : !claimLive(c) ? `<span class="badge bad">${esc(tr('أُلغي بإشعار دائن'))}</span>` : `<span class="badge ok">${esc(tr('معتمد'))}</span>` + (n0(c.credited) ? ` <span class="badge wait">${esc(tr('عليه إشعار دائن'))} <span class="num">${money(c.credited)}</span></span>` : '') }],
claims, { empty: 'لا توجد مستخلصات', onRow: true })}
      <p class="small muted">${esc(tr('حسب دليل هيئة الزكاة والضريبة والجمارك لقطاع المقاولات: الدفعة المقدمة تصدر لها فاتورة ضريبية عند استلامها، وكل مستخلص يُفوتر الأعمال المنفذة حتى تاريخه مخصوما منها ما فُوتر سابقا (ومنه الدفعة المقدمة المستردة)، ومحتجز الضمان جزء من قيمة الفاتورة تُحسب عليه الضريبة ولا تصدر فاتورة عند استرداده. نسب الاحتجاز والاسترداد من عقد المشروع.'))}</p></div>`;
const boqForm = b => { const d = modal(b ? tr('تعديل البند') : tr('بند جديد'), `<div class="fg">${field('الرمز', inp('code', b && b.code, 'maxlength="30"'))}${field('الوحدة', inp('unit', b && b.unit, 'maxlength="30"'))}
      ${field('وصف البند', inp('description', b && b.description, 'required maxlength="300"'), 'wide')}${field('الكمية', inp('qty', b && b.qty, 'type="number" step="0.001" min="0" required'))}${field('سعر الوحدة', inp('rate', b && b.rate, 'type="number" step="0.01" min="0" required'))}</div>
      ${b ? `<button type="button" class="btn danger sm" id="bdel">${esc(tr('حذف البند'))}</button>` : ''}`, {
onOk: async f => { const row = { code: blank(f.code), unit: blank(f.unit), description: f.description, qty: +f.qty, rate: +f.rate };
if (b) await db.upd('project_boq', { id: 'eq.' + b.id }, row); else await db.ins('project_boq', Object.assign(row, { company_id: S.cid, project_id: p.id, sort: boq.length })); toast(tr('تم الحفظ')); route(); } });
if (b) $('#bdel', d).onclick = async () => { try { await db.del('project_boq', { id: 'eq.' + b.id }); d.close(); route(); } catch (e) { showErr($('#merr', d), e); } }; };
if ($('#nboq', body)) { $('#nboq', body).onclick = () => boqForm(null); bindRows($('#boqc', body), boq, b => boqForm(b)); }
const claimForm = (c, kind) => {
const k = c ? c.kind : kind, cur = {}; (c ? c.lines : []).forEach(l => cur[l.boq] = l.qty);
const d = modal((c ? tr('تعديل') + ' ' + c.no : tr(CLAIM_KIND[k])), `<div class="fg">${k === 'advance' ? '' : field('النوع', `<select name="kind">${opt('interim', tr('مستخلص جارٍ'), k)}${opt('final', tr('مستخلص ختامي'), k)}</select>`)}
        ${field('التاريخ', `<input type="date" name="date" value="${esc(c ? c.date : today())}" max="${today()}">`)}${k === 'advance' ? field('مبلغ الدفعة المقدمة (قبل الضريبة)', inp('advance', c ? c.this_gross : '', 'type="number" min="0.01" step="0.01" required')) : field('الأعمال حتى تاريخ', `<input type="date" name="period_to" value="${esc(c && c.period_to || today())}">`)}
        ${field('ملاحظة', inp('note', c && c.note, 'maxlength="300"'), 'wide')}</div>
      ${k === 'advance' ? '' : `<p class="small">${esc(tr('أدخل الكمية المنفذة حتى تاريخه (تراكمية) لكل بند.'))}</p>` + tbl([{ t: 'البند', h: b => esc((b.code ? b.code + ' · ' : '') + uT(b.description)) }, { t: 'كمية العقد', r: 1, h: b => qtyTxt(b.qty) },
{ t: 'السابق', r: 1, h: b => qtyTxt(lastQty[b.id] || 0) }, { t: 'حتى تاريخه', h: b => `<input type="number" data-bq="${b.id}" step="0.001" min="${n0(lastQty[b.id])}" max="${n0(b.qty)}" value="${cur[b.id] != null ? cur[b.id] : n0(lastQty[b.id])}" style="width:110px" aria-label="${esc(tr('حتى تاريخه'))}">` }], boq)}`,
{ wide: true, ok: 'حفظ كمسودة', onOk: async f => {
const lines = $$('[data-bq]', d).map(i => ({ boq: i.dataset.bq, qty: +i.value || 0 })).filter(l => l.qty > 0);
const id = await db.rpc('claim_save', { p_project: p.id, p_doc: { id: c ? c.id : null, kind: f.kind || k, date: f.date, period_to: f.period_to || null, advance: f.advance ? +f.advance : null, lines, note: f.note } });
toast(tr('حُفظ المستخلص')); route(); setTimeout(() => claimView(id), 400); } }); };
if ($('#nclm', body)) $('#nclm', body).onclick = () => { if (!boq.length) return toast(tr('أضف بنود العقد أولا')); claimForm(null, 'interim'); };
if ($('#nadv', body)) $('#nadv', body).onclick = () => claimForm(null, 'advance');
const claimView = async id => { const [c] = await db.get('project_claims', { id: 'eq.' + id }); if (!c) return;
const row = (t, v, b) => `<tr><td>${b ? '<b>' : ''}${esc(tr(t))}${b ? '</b>' : ''}</td><td class="r num">${b ? '<b>' : ''}${v}${b ? '</b>' : ''}</td></tr>`;
const d = modal(c.no + ' · ' + tr(CLAIM_KIND[c.kind]), `<div class="tw"><table><tbody>
        ${c.kind === 'advance' ? row('الدفعة المقدمة', money(c.this_gross)) : row('الأعمال المنفذة حتى تاريخه', money(c.gross_to_date)) + row('المستخلصات السابقة', '−' + money(c.previous_gross)) + row('أعمال هذه الفترة', money(c.this_gross)) + (n0(c.advance_recovery) ? row('استرداد الدفعة المقدمة', '−' + money(c.advance_recovery)) : '')}
        ${row('قيمة الفاتورة قبل الضريبة', money(c.net), 1)}${row('ضريبة القيمة المضافة 15%', money(c.vat))}${row('إجمالي الفاتورة', money(n0(c.net) + n0(c.vat)))}
        ${n0(c.retention) ? row('محتجز ضمان حسن التنفيذ', '−' + money(c.retention)) : ''}${row('المطلوب سداده الآن', money(c.payable), 1)}</tbody></table></div>
      <div class="row" style="gap:6px;margin-top:10px;flex-wrap:wrap">${c.status === 'draft' && can('sales') ? `<button type="button" class="btn pri" id="cap">${esc(tr('اعتماد وإصدار الفاتورة'))}</button><button type="button" class="btn" id="ced">${esc(tr('تعديل'))}</button><button type="button" class="btn danger" id="cdl">${esc(tr('حذف'))}</button>` : ''}
        ${c.invoice_id ? `<a class="btn" href="#/sales/${c.invoice_id}">${esc(tr('الفاتورة'))}</a>` : ''}${claimLive(c) && n0(c.retention) && !c.retention_released_on && can('sales') ? `<button type="button" class="btn" id="crr">${esc(tr('استُلم المحتجز'))}</button>` : ''}
        <button type="button" class="btn" id="cpr">${esc(tr('طباعة المستخلص'))}</button>${p.party_id && c.status !== 'draft' ? `<button type="button" class="btn wa" id="csend">${esc(tr('إرسال للعميل'))}</button>` : ''}</div>`, { wide: true });
if ($('#csend', d)) $('#csend', d).onclick = async () => { try { const pt = (await db.get('parties', { id: 'eq.' + p.party_id, select: 'id,name,name_en,phone,email' }))[0]; if (!pt) return;   
sendDocDialog({ kind: 'progress', title: tr(CLAIM_KIND[c.kind]), no: c.no, party: pt, total: n0(c.payable), printBtn: $('#cpr', d) }); } catch (e) { toast(e.message); } };
if ($('#cap', d)) $('#cap', d).onclick = () => busy($('#cap', d), async () => { try { const iid = await db.rpc('claim_approve', { p_id: c.id }); d.close(); toast(tr('اعتُمد المستخلص وصدرت فاتورته')); if (typeof zatcaKick === 'function') zatcaKick(); route(); } catch (e) { showErr($('#merr', d), e); } });
if ($('#ced', d)) $('#ced', d).onclick = () => { d.close(); claimForm(c); };
if ($('#cdl', d)) $('#cdl', d).onclick = async () => { try { await db.rpc('claim_delete', { p_id: c.id }); d.close(); route(); } catch (e) { showErr($('#merr', d), e); } };
if ($('#crr', d)) $('#crr', d).onclick = () => { const due = prjRetDue(p); d.close();
modal(tr('استُلم المحتجز'), `${due && today() >= due ? '' : `<p class="note">${esc(due ? tr('فترة ضمان العيوب تنتهي في') + ' ' + fdate(due) : tr('لم يُسجَّل تاريخ تسليم المشروع'))}. ${esc(tr('اكتب سبب الاستلام قبلها (مثل نص العقد).'))}</p>`}
        <div class="fg">${field('تاريخ الاستلام', `<input type="date" name="d" value="${today()}" max="${today()}" required>`)}${due && today() >= due ? '' : field('السبب', inp('r', '', 'required minlength="3" maxlength="300"'), 'wide')}</div>`,
{ onOk: async f => { await db.rpc('claim_retention_released', { p_id: c.id, p_date: f.d, p_reason: f.r || null }); toast(tr('تم')); route(); } }); };
$('#cpr', d).onclick = () => { const n = document.createElement('div'); n.className = 'pdoc';
const bl = c.kind === 'advance' ? '' : `<table class="pt"><thead><tr><th>${esc(tr('البند'))}</th><th>${esc(tr('الوحدة'))}</th><th>${esc(tr('كمية العقد'))}</th><th>${esc(tr('السعر'))}</th><th>${esc(tr('المنفذ حتى تاريخه'))}</th><th>${esc(tr('القيمة'))}</th></tr></thead><tbody>
        ${(c.lines || []).map(l => { const b = boq.find(x => x.id === l.boq) || {}; return `<tr><td>${esc((b.code ? b.code + ' · ' : '') + (uT(b.description) || ''))}</td><td>${esc(uN(b.unit) || '')}</td><td class="num">${qtyTxt(b.qty)}</td><td class="num">${money(b.rate)}</td><td class="num">${qtyTxt(l.qty)}</td><td class="num">${money(r2(n0(l.qty) * n0(b.rate)))}</td></tr>`; }).join('')}</tbody></table>`;
n.innerHTML = printHead(tr(CLAIM_KIND[c.kind]) + ' ' + c.no) + `<p>${esc(tr('المشروع'))}: <b>${esc(uN(p.name))}</b> <span class="num">${esc(p.no)}</span> · ${esc(tr('التاريخ'))} ${fdate(c.date)}${c.period_to ? ' · ' + esc(tr('الأعمال حتى تاريخ')) + ' ' + fdate(c.period_to) : ''}</p>` + bl + $('.tw', d).outerHTML
+ `<div style="display:flex;justify-content:space-between;margin-top:40px"><div>${esc(tr('إعداد'))}: ____________</div><div>${esc(tr('اعتماد الاستشاري / العميل'))}: ____________</div></div>`;
printWith(n, '@page{size:A4 portrait;margin:12mm}'); };
};
bindRows($('#clmc', body), claims, c => claimView(c.id));
}
const riskCls = s => s >= 15 ? 'bad' : s >= 8 ? 'wait' : 'ok';
async function projectRisksTab(body, p, em) {
const rs = await db.get('project_risks', Object.assign(C(), { project_id: 'eq.' + p.id, order: 'status,created_at' }));
const nm = e => e ? ((LANG === 'en' && e.full_name_en) || uT(e.full_name)) : '—';
body.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between;align-items:center"><h2>${esc(tr('سجل المخاطر'))}</h2><button class="btn sm pri" id="nrk">${esc(tr('خطر جديد'))}</button></div>
    ${tbl([{ t: 'الخطر', h: r => esc(uT(r.title)) + (r.mitigation ? `<div class="small muted">${esc(r.mitigation)}</div>` : '') }, { t: 'الاحتمال', r: 1, h: r => `<span class="num">${r.probability}</span>` }, { t: 'الأثر', r: 1, h: r => `<span class="num">${r.impact}</span>` },
{ t: 'الدرجة', r: 1, h: r => `<span class="badge ${riskCls(r.probability * r.impact)} num">${r.probability * r.impact}</span>` }, { t: 'المسؤول', h: r => esc(nm(em[r.owner_id])) },
{ t: 'الحالة', h: r => r.status === 'open' ? `<span class="badge wait">${esc(tr('قائم'))}</span>` : `<span class="badge ok">${esc(tr('مغلق'))}</span>` }], rs, { empty: 'لا توجد مخاطر مسجلة', onRow: true })}
    <p class="small muted">${esc(tr('الدرجة = الاحتمال × الأثر (من 1 إلى 5 لكل منهما): 15 فأكثر عالية، 8–14 متوسطة.'))}</p></div>`;
const emps = Object.values(em).filter(e => onJob(e));
const form = r => { const d = modal(r ? tr('تعديل الخطر') : tr('خطر جديد'), `<div class="fg">${field('الخطر', inp('title', r && r.title, 'required maxlength="200"'), 'wide')}
      ${field('الاحتمال (1–5)', `<select name="probability">${[1, 2, 3, 4, 5].map(v => opt(v, v, r ? r.probability : 3)).join('')}</select>`)}${field('الأثر (1–5)', `<select name="impact">${[1, 2, 3, 4, 5].map(v => opt(v, v, r ? r.impact : 3)).join('')}</select>`)}
      ${field('المسؤول', `<select name="owner_id">${none(r && r.owner_id)}${emps.map(e => opt(e.id, nm(e), r && r.owner_id)).join('')}</select>`)}${field('الحالة', `<select name="status">${opt('open', tr('قائم'), r && r.status)}${opt('closed', tr('مغلق'), r && r.status)}</select>`)}
      ${field('خطة المعالجة', `<textarea name="mitigation" rows="2" maxlength="1000">${esc(r && r.mitigation || '')}</textarea>`, 'wide')}</div>`, {
onOk: async f => { const row = { title: f.title, probability: +f.probability, impact: +f.impact, owner_id: blank(f.owner_id), status: f.status, mitigation: blank(f.mitigation) };
if (r) await db.upd('project_risks', { id: 'eq.' + r.id }, row); else await db.ins('project_risks', Object.assign(row, { company_id: S.cid, project_id: p.id })); toast(tr('تم الحفظ')); route(); } }); };
$('#nrk', body).onclick = () => form(null);
bindRows(body, rs, r => form(r));
}
VIEWS['#/resources'] = async page => {
if (!has('owner', 'admin') && !can('proj')) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
const [rows, em] = await Promise.all([db.rpc('resource_load', { p_company: S.cid, p_weeks: 8 }), prjPeople()]);
const weeks = [...Array(8)].map((_, i) => { const d = new Date(); d.setDate(d.getDate() - ((d.getDay() + 6) % 7) + i * 7); return d.toISOString().slice(0, 10); });
const emps = [...new Set(rows.map(r => r.employee_id))].map(id => em[id]).filter(Boolean);
const cell = (eid, w) => rows.find(r => r.employee_id === eid && r.week === w);
const col = a => a > 100 ? 'background:rgba(220,38,38,.18)' : a >= 80 ? 'background:rgba(217,119,6,.16)' : a > 0 ? 'background:rgba(22,163,74,.12)' : '';
page.innerHTML = `<div class="head"><div><a href="#/projects" class="small back">${esc(tr('المشاريع'))}</a><h1>${esc(tr('إشغال الفريق'))}</h1><div class="muted small">${esc(tr('نسبة تفرغ كل موظف على المشاريع الجارية أسبوعا بأسبوع، من «فريق المشروع». الأحمر فوق 100%.'))}</div></div></div>
    ${emps.length ? `<div class="tw"><table><thead><tr><th>${esc(tr('الموظف'))}</th>${weeks.map(w => `<th class="num small">${esc(w.slice(5))}</th>`).join('')}</tr></thead><tbody>
      ${emps.map(e => `<tr><td>${esc((LANG === 'en' && e.full_name_en) || uT(e.full_name))}</td>${weeks.map(w => { const c = cell(e.id, w); return `<td class="num" style="text-align:center;${col(c ? c.alloc : 0)}" title="${c ? esc(c.projects.map(x => x.no + ' ' + uN(x.name) + ' ' + x.alloc + '%').join(' · ')) : ''}">${c ? c.alloc + '%' : ''}</td>`; }).join('')}</tr>`).join('')}</tbody></table></div>`
: `<div class="note">${esc(tr('حدّد نسبة تفرغ أعضاء الفريق في كل مشروع (تبويب «الفريق») ليظهر الإشغال هنا.'))}</div>`}`;
};
