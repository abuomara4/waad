void 's';
const LABEL_SIZES = { roll50: ['50 × 30 ملم (لفة)', 50, 30], roll38: ['38 × 25 ملم (لفة)', 38, 25], a4: ['ورقة A4 · 24 ملصقا', 66, 35] };
VIEWS['#/labels'] = async page => {
if (!(can('stock') || can('items') || can('sales'))) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
const items = await db.get('items', { company_id: 'eq.' + S.cid, active: 'eq.true', order: 'name', select: 'id,code,name,name_en,barcode,sale_price,vat_rate,unit,category' });
const cats = [...new Set(items.map(i => i.category).filter(Boolean))].sort();
const pin = i => r2(n0(i.sale_price) * (1 + n0(i.vat_rate == null ? 15 : i.vat_rate) / 100)), bc = i => i.barcode || i.code;
const qty = {};
page.innerHTML = `<div class="head"><div><h1>${esc(tr('ملصقات الباركود والأسعار'))}</h1><div class="muted">${esc(tr('اختر الأصناف وعدد ملصقات كل صنف، ثم اطبعها على لفة ملصقات أو ورقة A4. السعر على الملصق شامل الضريبة.'))}</div></div>
      <button class="btn pri" id="lbp">${esc(tr('طباعة'))}</button></div>
    <div class="card" style="margin-bottom:12px"><div class="fg">
      ${field('حجم الملصق', `<select id="lbs">${Object.entries(LABEL_SIZES).map(([k, v]) => opt(k, tr(v[0]))).join('')}</select>`)}
      <div><label>${esc(tr('يظهر على الملصق'))}</label><div class="row" style="gap:12px;flex-wrap:wrap">
        <label class="small"><input type="checkbox" id="lbn" checked> ${esc(tr('اسم الصنف'))}</label><label class="small"><input type="checkbox" id="lbe"> ${esc(tr('الاسم بالإنجليزية'))}</label>
        <label class="small"><input type="checkbox" id="lbr" checked> ${esc(tr('السعر'))}</label><label class="small"><input type="checkbox" id="lbc" checked> ${esc(tr('اسم المنشأة'))}</label></div></div>
      ${field('بحث', `<input id="lbf" placeholder="${esc(tr('اسم الصنف أو رمزه أو الباركود'))}">`)}
      ${cats.length ? field('التصنيف', `<select id="lbk"><option value="">${esc(tr('الكل'))}</option>${cats.map(c => opt(c, c)).join('')}</select>`) : ''}
      ${field('عدد لكل صنف ظاهر', `<div class="row" style="gap:6px"><input id="lba" type="number" min="0" max="500" value="1" style="max-width:90px"><button type="button" class="btn" id="lbaa">${esc(tr('تطبيق'))}</button></div>`)}
    </div><div class="small muted" id="lbt" role="status"></div></div>
    <div class="card" id="lbl"></div>`;
const shown = () => { const q = arWords($('#lbf', page).value), k = $('#lbk', page) ? $('#lbk', page).value : '';
return items.filter(i => (!k || i.category === k) && arHit([i.name, i.name_en, i.code, i.barcode], q)); };
const total = () => { const n = Object.values(qty).reduce((a, b) => a + b, 0); $('#lbt', page).textContent = n ? tr('عدد الملصقات') + ': ' + n : ''; };
const draw = () => { const rows = shown().slice(0, 300);
$('#lbl', page).innerHTML = tbl([{ t: 'الصنف', h: i => esc(uN(i.name)) + `<div class="small muted num" dir="ltr">${esc(bc(i))}${isEan13(bc(i)) ? ' · EAN-13' : ''}</div>` },
{ t: 'السعر شامل الضريبة', r: 1, h: i => money(pin(i)) },
{ t: 'العدد', h: i => `<input type="number" min="0" max="500" data-q="${i.id}" value="${qty[i.id] || ''}" placeholder="0" style="max-width:80px" aria-label="${esc(tr('العدد'))}">` }], rows, { empty: 'لا توجد أصناف' });
$$('[data-q]', page).forEach(x => x.oninput = () => { const v = Math.max(0, Math.min(500, Math.floor(n0(x.value)))); if (v) qty[x.dataset.q] = v; else delete qty[x.dataset.q]; total(); }); };
$('#lbf', page).oninput = draw; if ($('#lbk', page)) $('#lbk', page).onchange = draw;
$('#lbaa', page).onclick = () => { const v = Math.max(0, Math.min(500, Math.floor(n0($('#lba', page).value)))); shown().forEach(i => { if (v) qty[i.id] = v; else delete qty[i.id]; }); draw(); total(); };
draw();
$('#lbp', page).onclick = () => {
const list = items.filter(i => qty[i.id]); if (!list.length) return toast(tr('أدخل عدد الملصقات لصنف واحد على الأقل'));
const [, w, h] = LABEL_SIZES[$('#lbs', page).value], a4 = $('#lbs', page).value === 'a4', o = { n: $('#lbn', page).checked, e: $('#lbe', page).checked, p: $('#lbr', page).checked, c: $('#lbc', page).checked };
const node = document.createElement('div'); node.className = 'lblsheet' + (a4 ? ' a4' : ''); node.dir = 'rtl';
const one = i => `<div class="lbl" style="width:${w}mm;height:${h}mm">${o.c ? `<div class="lbc">${esc(uN((S.company || {}).name) || '')}</div>` : ''}${o.n ? `<div class="lbn">${esc(uN(i.name))}</div>` : ''}${o.e && i.name_en ? `<div class="lbn" dir="ltr">${esc(i.name_en)}</div>` : ''}
      ${o.p ? `<div class="lbp num">${money(pin(i))}</div>` : ''}<div class="lbb">${barcodeSvg(bc(i))}</div><div class="lbv num" dir="ltr">${esc(bc(i))}</div></div>`;
node.innerHTML = list.map(i => Array(qty[i.id]).fill(0).map(() => one(i)).join('')).join('');
printWith(node, a4 ? '@page{size:A4;margin:10mm 6mm}' : `@page{size:${w}mm ${h}mm;margin:0}`);
};
};
const GC_SRC = { '1110': 'نقدا في الصندوق', '1120': 'تحويل أو شبكة إلى البنك', '5976': 'مجانا (تسويق أو تعويض)' };
function giftCardPrint(g) {
const c = S.company || {}, node = document.createElement('div'); node.dir = 'rtl'; node.className = 'gcard';
node.innerHTML = `<div class="gch">${c.logo ? `<\u0069mg src="${esc(c.logo)}" alt="">` : ''}<b>${esc(uN(c.name) || '')}</b></div>
    <div class="gct">${esc(g.kind === 'credit' ? 'رصيد عميل · Store credit' : 'بطاقة هدية · Gift card')}</div>
    <div class="gca num">${money(g.amount)}</div><div class="gcb">${barcodeSvg(g.code, { h: 30 })}</div><div class="gcc num" dir="ltr">${esc(g.code)}</div>
    ${g.expires_on ? `<div class="gce">صالحة حتى · Valid until <span class="num">${esc(g.expires_on)}</span></div>` : ''}`;
printWith(node, '@page{size:86mm 54mm;margin:0}');
}
VIEWS['#/giftcards'] = async page => {
if (!can('sales')) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
const [cards, moves, custs] = await Promise.all([db.get('gift_cards', { company_id: 'eq.' + S.cid, order: 'created_at.desc' }),
db.get('gift_card_moves', { company_id: 'eq.' + S.cid, select: 'card_id,amount,kind,at,invoice_id', order: 'at.desc' }),
db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.customer', select: 'id,name', order: 'name' })]);
const left = {}; moves.forEach(m => left[m.card_id] = r2(n0(left[m.card_id]) + n0(m.amount)));
const pn = id => (custs.find(c => c.id === id) || {}).name || '', now = today();
const live = g => g.active && (!g.expires_on || g.expires_on >= now);
page.innerHTML = `<div class="head"><div><h1>${esc(tr('بطاقات الهدايا وأرصدة العملاء'))}</h1><div class="muted">${esc(tr('بطاقة مسبقة الدفع أو رصيد لعميل يُستخدم في نقطة البيع. بيع البطاقة ليس بيعا: لا فاتورة ولا ضريبة عند إصدارها، والضريبة على فاتورة البضاعة عند استخدامها. الرصيد التزام في حساب 2190 حتى يُستخدم.'))}</div></div>
      <button class="btn pri" id="gcn">${esc(tr('+ بطاقة'))}</button></div>
    <div class="grid" style="margin-bottom:14px">${[['بطاقات سارية', cards.filter(live).length], ['الرصيد القائم', money(cards.reduce((a, g) => a + n0(left[g.id]), 0))],
['أُصدر', money(cards.reduce((a, g) => a + n0(g.amount), 0))], ['استُخدم', money(-moves.filter(m => m.kind === 'redeem').reduce((a, m) => a + n0(m.amount), 0))]]
.map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num">${v}</div></div>`).join('')}</div>
    <div class="card">${tbl([{ t: 'الرمز', h: g => `<span class="num" dir="ltr">${esc(g.code)}</span>` }, { t: 'النوع', h: g => esc(tr(g.kind === 'credit' ? 'رصيد عميل' : 'بطاقة هدية')) },
{ t: 'العميل', h: g => esc(pn(g.party_id)) }, { t: 'المبلغ', r: 1, h: g => money(g.amount) }, { t: 'الرصيد', r: 1, h: g => `<b>${money(left[g.id] || 0)}</b>` },
{ t: 'تنتهي', h: g => fdate(g.expires_on) }, { t: 'الحالة', h: g => !g.active ? `<span class="badge">${esc(tr('موقوفة'))}</span>` : g.expires_on && g.expires_on < now ? `<span class="badge bad">${esc(tr('منتهية'))}</span>` : `<span class="badge ok">${esc(tr('سارية'))}</span>` }],
cards, { onRow: true, empty: 'لا توجد بطاقات بعد' })}</div>`;
$('#gcn', page).onclick = () => modal(tr('بطاقة جديدة'), `<div class="fg">
      ${field('النوع', `<select name="kind">${opt('gift', tr('بطاقة هدية'))}${opt('credit', tr('رصيد عميل'))}</select>`)}${field('المبلغ', inp('amount', '', 'type="number" min="1" step="0.01" required'))}
      ${field('طريقة الدفع', `<select name="src">${Object.entries(GC_SRC).map(([k, v]) => opt(k, tr(v))).join('')}</select>`)}
      ${field('العميل (اختياري)', `<select name="party"><option value="">—</option>${custs.map(c => opt(c.id, uN(c.name))).join('')}</select>`)}
      ${field('تنتهي في (اختياري)', `<input name="exp" type="date" min="${now}">`)}${field('ملاحظة', inp('note', '', 'maxlength="300"'), 'wide')}</div>
      <p class="small muted">${esc(tr('يُقيد المبلغ على الصندوق أو البنك أو مصروف البطاقات المجانية، مقابل التزام بطاقات الهدايا.'))}</p>`,
{ ok: 'إصدار', onOk: async f => { const r = await db.rpc('gift_card_issue', { p_company: S.cid, p_kind: f.kind, p_amount: +f.amount, p_source: f.src, p_party: f.party || null, p_expires: f.exp || null, p_note: f.note || null });
toast(tr('صدرت البطاقة') + ' ' + r.code); route(); setTimeout(() => giftCardPrint({ code: r.code, amount: r.amount, kind: f.kind, expires_on: f.exp || null }), 400); } });
bindRows(page, cards, g => {
const mv = moves.filter(m => m.card_id === g.id);
const d = modal(g.code, `<p class="small">${esc(tr(g.kind === 'credit' ? 'رصيد عميل' : 'بطاقة هدية'))}${g.party_id ? ' · ' + esc(pn(g.party_id)) : ''} · ${esc(tr(GC_SRC[g.source] || ''))}${g.note ? ' · ' + esc(uN(g.note)) : ''}</p>
      <p>${esc(tr('الرصيد'))} <b class="num">${money(left[g.id] || 0)}</b> ${esc(tr('من أصل'))} <span class="num">${money(g.amount)}</span></p>
      ${tbl([{ t: 'التاريخ', h: m => fdate(saT(m.at).slice(0, 10)) }, { t: 'الحركة', h: m => esc(tr(m.kind === 'issue' ? 'إصدار' : 'استخدام في فاتورة')) }, { t: 'المبلغ', r: 1, h: m => money(m.amount) }], mv)}
      <div class="row" style="gap:6px;margin-top:8px"><button type="button" class="btn" id="gcpr">${esc(tr('طباعة البطاقة'))}</button>
        <button type="button" class="btn" id="gcon">${esc(tr(g.active ? 'إيقاف البطاقة' : 'تفعيل البطاقة'))}</button></div>`, { wide: true });
$('#gcpr', d).onclick = () => { d.close(); giftCardPrint(g); };
$('#gcon', d).onclick = () => busy($('#gcon', d), async () => { try { await db.rpc('gift_card_active', { p_card: g.id, p_on: !g.active }); d.close(); route(); } catch (er) { toast(er.message); } });
});
};
const SAFE_KIND = { injury: 'إصابة عمل', near_miss: 'حادث وشيك دون إصابة', illness: 'مرض مهني', damage: 'ضرر في الممتلكات' };
const SAFE_SEV = { first_aid: 'إسعافات أولية', medical: 'علاج طبي', lost_time: 'انقطاع عن العمل', serious: 'إصابة جسيمة' };
VIEWS['#/safety'] = async page => {
if (!(isHR() || (typeof hrCan === 'function' && (hrCan('hr_emp') || hrCan('hr_safety'))))) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
const [inc, ppe, em, pj9] = await Promise.all([db.get('safety_incidents', { company_id: 'eq.' + S.cid, order: 'occurred_on.desc' }), db.get('ppe_issues', { company_id: 'eq.' + S.cid, order: 'issued_on.desc' }), isHR() || hrCan('hr_emp') ? employeesMap() : safetyPeople(), db.rpc('proj_pick', { p_company: S.cid }).catch(() => [])]);
const now = today(), y = now.slice(0, 4), en = id => (em[id] || {}).full_name || '';
const hurt = inc.filter(i => i.kind === 'injury' || i.kind === 'illness'), lastHurt = hurt[0] && hurt[0].occurred_on;
const free = lastHurt ? Math.round((new Date(now) - new Date(lastHurt)) / 864e5) : null;
const needGosi = i => (i.kind === 'injury' || i.kind === 'illness') && i.severity !== 'first_aid' && !i.gosi_reported_on;
const staff = Object.values(em).filter(e => !e.end_date || e.end_date >= now).sort((a, b) => String(a.emp_no).localeCompare(String(b.emp_no)));
page.innerHTML = `<div class="head"><div><h1>${esc(tr('السلامة المهنية'))}</h1><div class="muted">${esc(tr('الحوادث وإصابات العمل والإجراء التصحيحي لكل منها، ومعدات الوقاية المسلّمة للموظفين.'))}</div></div>
      <div class="row"><a class="btn" href="#/permits">${esc(tr('تصاريح العمل في الموقع'))}</a><button class="btn" id="sfp">${esc(tr('+ تسليم معدات وقاية'))}</button><button class="btn pri" id="sfn">${esc(tr('+ حادث أو إصابة'))}</button></div></div>
    <div class="grid" style="margin-bottom:14px">${[['أيام دون إصابة', free == null ? '—' : free], ['حوادث هذه السنة', inc.filter(i => i.occurred_on.startsWith(y)).length],
['أيام العمل الضائعة هذه السنة', inc.filter(i => i.occurred_on.startsWith(y)).reduce((a, i) => a + n0(i.days_lost), 0)], ['إجراءات مفتوحة', inc.filter(i => i.status === 'open').length]]
.map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num">${v}</div></div>`).join('')}</div>
    ${inc.some(needGosi) ? `<div class="note">${esc(tr('إصابات لم يُسجّل تاريخ إبلاغ التأمينات الاجتماعية عنها'))}: <b class="num">${inc.filter(needGosi).length}</b> · ${esc(tr('الإبلاغ يتم من موقع التأمينات الاجتماعية وفي المدد التي يحددها نظامها ولوائحه، ثم سجّل تاريخه هنا.'))}</div>` : ''}
    <div class="card" id="sfinc" style="margin-bottom:14px"><h2>${esc(tr('الحوادث والإصابات'))}</h2>${tbl([{ t: 'التاريخ', h: i => fdate(i.occurred_on) }, { t: 'النوع', h: i => esc(tr(SAFE_KIND[i.kind])) },
{ t: 'الموظف', h: i => esc(en(i.employee_id) || '—') }, { t: 'الشدة', h: i => `<span class="badge ${i.severity === 'serious' || i.severity === 'lost_time' ? 'bad' : ''}">${esc(tr(SAFE_SEV[i.severity]))}</span>` },
{ t: 'أيام ضائعة', r: 1, h: i => n0(i.days_lost) }, { t: 'إبلاغ التأمينات', h: i => i.gosi_reported_on ? fdate(i.gosi_reported_on) : needGosi(i) ? `<span class="badge wait">${esc(tr('لم يُسجّل'))}</span>` : '—' },
{ t: 'الحالة', h: i => i.status === 'closed' ? `<span class="badge ok">${esc(tr('مغلق'))}</span>` : `<span class="badge wait">${esc(tr('مفتوح'))}</span>` + (i.action_due && i.action_due < now ? ` <span class="badge bad">${esc(tr('متأخر'))}</span>` : '') }],
inc, { onRow: true, empty: 'لا توجد حوادث مسجلة' })}</div>
    <div class="card" id="sfppe"><h2>${esc(tr('معدات الوقاية الشخصية'))}</h2>${tbl([{ t: 'الموظف', h: p => esc(en(p.employee_id)) }, { t: 'المعدة', h: p => esc(uT(p.item)) + (p.size ? ` <span class="muted small">${esc(p.size)}</span>` : '') },
{ t: 'العدد', r: 1, h: p => p.qty }, { t: 'سُلّمت', h: p => fdate(p.issued_on) }, { t: 'الاستبدال', h: p => fdate(p.replace_on) + (!p.returned_on && p.replace_on && p.replace_on <= now ? ` <span class="badge wait">${esc(tr('حان'))}</span>` : '') },
{ t: 'أُعيدت', h: p => fdate(p.returned_on) }, { t: '', h: p => `<button type="button" class="btn sm" data-pr="${p.id}">${esc(tr('سند استلام'))}</button>` }], ppe, { empty: 'لا توجد معدات مسلّمة' })}</div>`;
const incForm = i => dlg(i ? tr(SAFE_KIND[i.kind]) + ' · ' + fdate(i.occurred_on) : tr('حادث أو إصابة'), `<div class="fg">
      ${field('النوع', `<select name="kind">${Object.entries(SAFE_KIND).map(([k, v]) => opt(k, tr(v), i ? i.kind : 'injury')).join('')}</select>`)}
      ${field('الشدة', `<select name="sev">${Object.entries(SAFE_SEV).map(([k, v]) => opt(k, tr(v), i ? i.severity : 'first_aid')).join('')}</select>`)}
      ${field('التاريخ', `<input name="on" type="date" max="${now}" value="${i ? i.occurred_on : now}" required>`)}${field('المكان', inp('place', i ? i.place || '' : '', 'maxlength="200"'))}
      ${field('الموظف المصاب', `<select name="emp">${none(i ? i.employee_id : '', tr('لا أحد'))}${staff.concat(i && i.employee_id && !staff.find(e => e.id === i.employee_id) && em[i.employee_id] ? [em[i.employee_id]] : []).map(e => opt(e.id, uT(e.full_name) + ' (' + e.emp_no + ')', i ? i.employee_id : '')).join('')}</select>`)}
      ${field('أيام العمل الضائعة', inp('days', i ? i.days_lost : 0, 'type="number" min="0"'))}${pj9.length ? field('المشروع (موقع العمل)', `<select name="pj">${none(i ? i.project_id || '' : '')}${pj9.map(x => opt(x.id, x.no + ' · ' + uN(x.name), i ? i.project_id || '' : '')).join('')}</select>`) : ''}
      ${field('ماذا حدث', `<textarea name="desc" maxlength="2000" required rows="3">${esc(i ? i.description : '')}</textarea>`, 'wide')}
      ${field('السبب', `<textarea name="cause" maxlength="1000" rows="2">${esc(i ? i.cause || '' : '')}</textarea>`, 'wide')}
      ${field('الإجراء التصحيحي', `<textarea name="act" maxlength="1000" rows="2">${esc(i ? i.action || '' : '')}</textarea>`, 'wide')}
      ${field('مسؤول الإجراء', inp('own', i ? i.action_owner || '' : '', 'maxlength="100"'))}${field('موعد الإجراء', `<input name="due" type="date" value="${i ? i.action_due || '' : ''}">`)}
      ${field('أبلغ الموظف صاحب العمل في', `<input name="told" type="date" max="${now}" value="${i ? i.told_employer_on || '' : ''}">`)}
      ${field('أُبلغت التأمينات الاجتماعية في', `<input name="gosi" type="date" max="${now}" value="${i ? i.gosi_reported_on || '' : ''}">`)}
      ${field('أُبلغت المنصة الوطنية للسلامة في', `<input name="nat" type="date" max="${now}" value="${i ? i.authority_on || '' : ''}">`)}${field('رقم البلاغ', inp('natr', i ? i.authority_ref || '' : '', 'maxlength="100"'))}${field('المحقق في الحادث', inp('inv', i ? i.investigator || '' : '', 'maxlength="150"'))}
      ${i && i.employee_id && (i.kind === 'injury' || i.kind === 'illness') ? `<div class="wide"><b class="small">${esc(tr('العلاج والتعويض (م133 إلى م138)'))}</b></div>${field('بداية العلاج أو الانقطاع', `<input name="tf" type="date" max="${now}" value="${i.treat_from || ''}">`)}${field('نهاية العلاج', `<input name="tt" type="date" max="${now}" value="${i.treat_to || ''}">`)}${field('جهة العلاج', inp('tp', i.treat_place || '', 'maxlength="200"'))}${field('نفقات العلاج', inp('tc', i.treat_cost == null ? '' : i.treat_cost, 'type="number" step="0.01" min="0"'))}
        ${field('النتيجة', `<select name="oc"><option value="">—</option>${Object.entries({ treating: 'تحت العلاج', recovered: 'شُفي', partial: 'عجز دائم جزئي', total: 'عجز دائم كلي', death: 'وفاة' }).map(([k, t]) => opt(k, tr(t), i.outcome)).join('')}</select>`)}${field('نسبة العجز % (من التقرير الطبي)', inp('dp', i.disability_pct == null ? '' : i.disability_pct, 'type="number" step="0.1" min="0" max="100"'))}
        ${field('من يتحمل التعويض', `<select name="cb"><option value="">—</option>${opt('gosi', tr('التأمينات الاجتماعية'), i.comp_by)}${opt('employer', tr('المنشأة'), i.comp_by)}</select>`)}${field('تعويض مدفوع', inp('cp', i.comp_paid == null ? '' : i.comp_paid, 'type="number" step="0.01" min="0"'))}${field('تاريخ دفعه', `<input name="co" type="date" max="${now}" value="${i.comp_paid_on || ''}">`)}<div class="wide small" id="injc"></div>` : ''}
      ${i ? field('الحالة', `<select name="st">${opt('open', tr('مفتوح'), i.status)}${opt('closed', tr('مغلق'), i.status)}</select>`) : ''}</div>`,
async f => { if ((f.desc || '').length < 3) throw new Error(tr('اكتب ماذا حدث'));
const row = { kind: f.kind, severity: f.sev, occurred_on: f.on, place: blank(f.place), employee_id: f.emp || null, days_lost: Math.max(0, Math.floor(n0(f.days))), description: f.desc,
cause: blank(f.cause), action: blank(f.act), action_owner: blank(f.own), action_due: blank(f.due), told_employer_on: blank(f.told), gosi_reported_on: blank(f.gosi), authority_on: blank(f.nat), authority_ref: blank(f.natr), investigator: blank(f.inv) };
if (f.pj !== undefined) row.project_id = blank(f.pj);   
if (i && f.oc !== undefined) Object.assign(row, { treat_from: blank(f.tf), treat_to: blank(f.tt), treat_place: blank(f.tp), treat_cost: f.tc === '' ? null : +f.tc, outcome: blank(f.oc), disability_pct: f.dp === '' ? null : +f.dp, comp_by: blank(f.cb), comp_paid: f.cp === '' ? null : +f.cp, comp_paid_on: blank(f.co) });
if (i) { row.status = f.st; row.closed_on = f.st === 'closed' ? (i.closed_on || now) : null; await db.upd('safety_incidents', { id: 'eq.' + i.id }, row); }
else await db.ins('safety_incidents', Object.assign(row, { company_id: S.cid })); }, { wide: true });
$('#sfn', page).onclick = () => incForm(null);
bindRows($('#sfinc', page), inc, i => { incForm(i); const b = $('#dlg #injc'); if (b) db.rpc('injury_calc', { p_id: i.id }).then(x => { b.innerHTML = `<div class="note">${esc(tr('التقدير من البيانات المحفوظة'))}: ${esc(tr('معونة العجز المؤقت'))} <b class="num">${money(x.allowance)}</b> (<span class="num">${x.days_full}</span> ${esc(tr('يوما بأجر كامل'))}${x.days_75 ? ` + <span class="num">${x.days_75}</span> ${esc(tr('يوما بـ75%'))}` : ''}، م137)${n0(x.compensation) ? ` · ${esc(tr('التعويض'))} <b class="num">${money(x.compensation)}</b> (م138)` : ''}${x.over_year ? ` · <span class="bad">${esc(tr('بلغ العلاج سنة: تُعد الإصابة عجزا كليا (م137)'))}</span>` : ''}
      <div class="small muted">${esc(tr('إذا كان المصاب مشتركا في فرع الأخطار المهنية فالتعويض على التأمينات الاجتماعية حسب نظامها، فراجعها قبل الصرف (للتحقق). ولا يلزم صاحب العمل إذا ثبت التعمد أو سوء السلوك المقصود أو رفض العلاج دون سبب (م139).'))}</div></div>`; }).catch(() => {}); });
$('#sfp', page).onclick = () => dlg(tr('تسليم معدات وقاية'), `<div class="fg">
      ${field('الموظف', `<select name="emp" required><option value="">—</option>${staff.map(e => opt(e.id, uT(e.full_name) + ' (' + e.emp_no + ')')).join('')}</select>`)}
      ${field('المعدة', `<input name="item" list="ppel" maxlength="100" required><datalist id="ppel">${['خوذة', 'حذاء سلامة', 'سترة عاكسة', 'نظارة واقية', 'قفازات', 'كمامة', 'سدادات أذن', 'حزام أمان للعمل على ارتفاع'].map(x => `<option value="${esc(tr(x))}">`).join('')}</datalist>`)}
      ${field('العدد', inp('qty', 1, 'type="number" min="1" required'))}${field('المقاس', inp('size', '', 'maxlength="20"'))}
      ${field('تاريخ التسليم', `<input name="on" type="date" value="${now}" required>`)}${field('موعد الاستبدال', '<input name="rep" type="date">')}${field('ملاحظة', inp('note', '', 'maxlength="300"'), 'wide')}</div>`,
async f => { if (!f.emp) throw new Error(tr('اختر الموظف'));
await db.ins('ppe_issues', { company_id: S.cid, employee_id: f.emp, item: f.item, qty: Math.max(1, Math.floor(n0(f.qty))), size: blank(f.size), issued_on: f.on, replace_on: blank(f.rep), note: blank(f.note) }); });

$$('[data-pr]', page).forEach(b => b.onclick = () => { const p = ppe.find(x => x.id === b.dataset.pr), e = em[p.employee_id] || {};
const n = document.createElement('div'); n.innerHTML = `<h2 style="text-align:center">${esc(tr('سند استلام معدات وقاية شخصية'))}</h2>
      <p>${esc(tr('أقر أنا'))} <b>${esc(uT(e.full_name) || '')}</b> (${esc(tr('الرقم الوظيفي'))} <span class="num">${esc(e.emp_no || '')}</span>) ${esc(tr('بأنني استلمت معدات الوقاية التالية، وأتعهد باستعمالها أثناء العمل والمحافظة عليها.'))}</p>
      ${tbl([{ t: 'المعدة', k: 'item' }, { t: 'المقاس', h: x => esc(x.size || '') }, { t: 'العدد', r: 1, h: x => x.qty }, { t: 'تاريخ التسليم', h: x => fdate(x.issued_on) }], [p])}
      <div style="display:flex;justify-content:space-between;margin-top:40px"><div>${esc(tr('توقيع الموظف'))}: ____________</div><div>${esc(tr('المسلّم'))}: ____________</div></div>`;
printBlock(n, tr('سند استلام معدات وقاية')); });
};
const FIND_RT = { high: 'عالية', medium: 'متوسطة', low: 'منخفضة' };
VIEWS['#/audit'] = async () => { location.replace('#/grc?t=reg'); };
async function auditRiskReg(box) {
const page = box, risks = await db.get('risks', { company_id: 'eq.' + S.cid, order: 'created_at.desc' });
const now = today(), sc = r => r.likelihood * r.impact, open = risks.filter(r => r.status === 'open').sort((a, b) => sc(b) - sc(a));

const cell = (l, i) => { const n = open.filter(r => r.likelihood === l && r.impact === i).length, s = l * i, c = s >= 15 ? '#c0392b' : s >= 10 ? '#e67e22' : s >= 5 ? '#d4a017' : '#27ae60';
return `<td style="background:${c};color:#fff;text-align:center;width:40px;height:32px;opacity:${n ? 1 : .35}" class="num" title="${l} × ${i}">${n || ''}</td>`; };
page.innerHTML = `<div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:8px;margin-bottom:12px"><div class="muted">${esc(tr('سجل مخاطر المنشأة بالاحتمال والأثر وخريطتها. مهام التدقيق وملاحظاتها في «ملف عمل التدقيق» و«كل الملاحظات».'))}</div>
      <div class="row"><button class="btn pri" id="rkn">${esc(tr('+ خطر'))}</button></div></div>
    <div class="grid" style="margin-bottom:14px">${[['مخاطر مفتوحة', open.length], ['مخاطر حرجة وعالية', open.filter(r => sc(r) >= 10).length]]
.map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num">${v}</div></div>`).join('')}</div>
    <div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,300px),1fr));gap:14px;align-items:start;margin-bottom:14px">
      <div class="card"><h2>${esc(tr('خريطة المخاطر'))}</h2><table style="border-collapse:separate;border-spacing:3px;margin-inline:auto" dir="ltr"><tbody>
        ${[5, 4, 3, 2, 1].map(l => `<tr><th class="small muted num" style="padding:0 6px">${l}</th>${[1, 2, 3, 4, 5].map(i => cell(l, i)).join('')}</tr>`).join('')}
        <tr><th></th>${[1, 2, 3, 4, 5].map(i => `<th class="small muted num">${i}</th>`).join('')}</tr></tbody></table>
        <div class="small muted" style="margin-top:6px">${esc(tr('عمودي: الاحتمال · أفقي: الأثر'))}</div></div>
      <div class="card" id="rkt"><h2>${esc(tr('سجل المخاطر'))}</h2>${tbl([{ t: 'الخطر', h: r => `<span class="num small muted">${esc(r.no || '')}</span> ${esc(uT(r.title))}<div class="small muted">${esc(tr(RISK_CAT[r.category]))}${r.owner ? ' · ' + esc(r.owner) : ''}</div>` },
{ t: 'الدرجة', r: 1, h: r => { const [t, c] = riskLevel(sc(r)); return `<span class="num">${sc(r)}</span> <span class="badge ${c}">${esc(tr(t))}</span>`; } },
{ t: 'المعالجة', h: r => esc(tr(RISK_TRT[r.treatment])) }, { t: 'المراجعة', h: r => fdate(r.review_on) + (r.status === 'open' && r.review_on && r.review_on < now ? ` <span class="badge wait">${esc(tr('حان'))}</span>` : '') },
{ t: 'الحالة', h: r => r.status === 'closed' ? `<span class="badge">${esc(tr('مغلق'))}</span>` : `<span class="badge ok">${esc(tr('مفتوح'))}</span>` }],
open.concat(risks.filter(r => r.status !== 'open')), { onRow: true, empty: 'لا توجد مخاطر مسجلة' })}</div></div>
    <div class="card" id="auext" style="margin-bottom:14px"></div>`;
const lv = (n, v) => `<select name="${n}" required>${[1, 2, 3, 4, 5].map(x => opt(x, x + ' · ' + tr(['نادر', 'غير مرجح', 'ممكن', 'مرجح', 'شبه مؤكد'][x - 1]), v)).join('')}</select>`;
const lvI = (n, v) => `<select name="${n}" required>${[1, 2, 3, 4, 5].map(x => opt(x, x + ' · ' + tr(['ضئيل', 'محدود', 'متوسط', 'كبير', 'جسيم'][x - 1]), v)).join('')}</select>`;
const riskForm = r => { const d = dlg(r ? uT(r.title) : tr('خطر جديد'), `<div class="fg">${field('الخطر', inp('title', r ? r.title : '', 'maxlength="200" required'), 'wide')}
      ${field('التصنيف', `<select name="cat">${Object.entries(RISK_CAT).map(([k, v]) => opt(k, tr(v), r ? r.category : 'operational')).join('')}</select>`)}${field('المسؤول', inp('owner', r ? r.owner || '' : '', 'maxlength="100"'))}
      ${field('مالك الخطر (مستخدم يُنبَّه)', `<select name="ou">${none(r ? r.owner_user || '' : '')}${GRC_US.map(u => opt(u.user_id, uN(u.name), r ? r.owner_user || '' : '')).join('')}</select>`)}
      ${field('الاحتمال', lv('lik', r ? r.likelihood : 3))}${field('الأثر', lvI('imp', r ? r.impact : 3))}
      ${field('الوصف', `<textarea name="desc" rows="2" maxlength="2000">${esc(r ? r.description || '' : '')}</textarea>`, 'wide')}
      ${field('الضوابط الحالية', `<textarea name="ctl" rows="2" maxlength="2000">${esc(r ? r.controls || '' : '')}</textarea>`, 'wide')}
      ${field('الاحتمال بعد الضوابط', `<select name="rl"><option value="">—</option>${[1, 2, 3, 4, 5].map(x => opt(x, x, r ? r.res_likelihood || '' : '')).join('')}</select>`)}${field('الأثر بعد الضوابط', `<select name="ri"><option value="">—</option>${[1, 2, 3, 4, 5].map(x => opt(x, x, r ? r.res_impact || '' : '')).join('')}</select>`)}
      ${field('فاعلية الضوابط', `<select name="ce"><option value="">—</option>${Object.entries(CEFF).map(([k, v]) => opt(k, tr(v), r ? r.control_eff || '' : '')).join('')}</select>`)}
      ${field('المعالجة', `<select name="trt">${Object.entries(RISK_TRT).map(([k, v]) => opt(k, tr(v), r ? r.treatment : 'reduce')).join('')}</select>`)}${field('موعد الإجراء', `<input name="due" type="date" value="${r ? r.due || '' : ''}">`)}
      ${field('الإجراء المطلوب', `<textarea name="act" rows="2" maxlength="2000">${esc(r ? r.action || '' : '')}</textarea>`, 'wide')}
      ${field('موعد المراجعة القادمة', `<input name="rev" type="date" value="${r ? r.review_on || '' : ''}">`)}
      ${r ? field('الحالة', `<select name="st">${opt('open', tr('مفتوح'), r.status)}${opt('closed', tr('مغلق'), r.status)}</select>`) : ''}</div>`,
async f => { const row = { title: f.title, category: f.cat, owner: blank(f.owner), likelihood: +f.lik, impact: +f.imp, description: blank(f.desc), controls: blank(f.ctl), treatment: f.trt, due: blank(f.due), action: blank(f.act), review_on: blank(f.rev),
owner_user: blank(f.ou), res_likelihood: f.rl ? +f.rl : null, res_impact: f.ri ? +f.ri : null, control_eff: blank(f.ce), ...riskRow7(f) };
if (r) await db.upd('risks', { id: 'eq.' + r.id }, Object.assign(row, { status: f.st })); else await db.ins('risks', Object.assign(row, { company_id: S.cid })); }, { wide: true }); riskExtras(d, r); return d; };   
if (typeof auditorAccessCard === 'function') auditorAccessCard($('#auext', page));
if ($('#rkn', page)) $('#rkn', page).onclick = () => riskForm(null);
bindRows($('#rkt', page), open.concat(risks.filter(r => r.status !== 'open')), riskForm);
}
