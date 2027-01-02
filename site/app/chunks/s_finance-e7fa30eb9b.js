void 's';
VIEWS['#/parties'] = async (page, kind) => {
kind = kind === 'supplier' ? 'supplier' : 'customer';
const cust = kind === 'customer', rows = await db.get('parties', Object.assign(C(), { kind: 'eq.' + kind, order: 'active.desc,name' }));
const scm = {}; if (!cust && can('purch')) (await db.rpc('supplier_scorecard', { p_company: S.cid }).catch(() => [])).forEach(x => scm[x.party_id] = x);
const reps = cust ? Object.values(await namesMap()).filter(e => !e.end_date || e.end_date >= today()) : [];   
const sis = S.company && S.company.group_id ? await db.rpc('group_sisters', { p_company: S.cid }).catch(() => []) : [];   
const PLISTS = cust && (await db.rpc('my_price_can', { p_company: S.cid }).catch(() => null)) !== false ? await db.get('price_lists', { company_id: 'eq.' + S.cid, active: 'eq.true', order: 'name', select: 'id,name' }).catch(() => []) : [];   
const T = cust ? ['العملاء', 'عميل'] : ['الموردون', 'مورد'];
page.innerHTML = `<div class="head"><div><h1>${T[0]}</h1></div><div class="row"><button class="btn" id="pim">استيراد من Excel</button><button class="btn pri" id="np">إضافة ${T[1]}</button></div></div>
    ${tbl([{ t: 'الاسم', h: p => escN(p.name, p.name_en) + (p.group_company_id ? ` <span class="badge info">${esc(tr('شركة شقيقة'))}</span>` : '') + relPartyTag(p) + (p.active === false ? ` <span class="badge">${esc(tr('موقوف'))}</span>` : '') }, { t: 'الرقم الضريبي', h: p => `<span class="num">${esc(p.vat_no || '—')}</span>` }, { t: 'الجوال', h: p => `<span class="num">${esc(p.phone || '—')}</span>` },
{ t: 'المدينة', h: p => esc(p.city || '—') + (p.country && p.country !== 'SA' ? ` <span class="muted num">${esc(p.country)}</span>` : '') }, { t: 'مدة السداد', h: p => p.terms_days ? `${esc(arCount(p.terms_days, 'يوم'))}` : '—' },
...(cust ? [{ t: 'حد الائتمان', r: 1, h: p => p.credit_limit != null ? money(p.credit_limit) : '—' }] : [{ t: 'التقييم', h: p => { const x = scm[p.id]; return x && x.ratings ? `★ <span class="num">${x.overall}</span> <span class="small muted">(${x.ratings})</span>` : '—'; } },
{ t: 'الالتزام بالمواعيد', r: 1, h: p => { const x = scm[p.id]; return x && x.on_time_pct != null ? `<span class="num">${x.on_time_pct}%</span>` : '—'; } }]),
{ t: '', h: p => `<a class="btn sm pri" href="#/${cust ? 'customer' : 'supplier'}/${p.id}" data-st>${esc(tr('الملف'))}</a> ` + `<a class="btn sm" href="#/statement/${p.id}" data-st>${esc(tr('كشف حساب'))}</a>` }], rows, { empty: 'لا يوجد ' + T[0], onRow: true })}`;
$$('[data-st]', page).forEach(a => a.addEventListener('click', e => e.stopPropagation()));
const form = p => {
const saudi = !p || !p.country || p.country === 'SA';
const d = modal(p ? 'تعديل ' + T[1] : 'إضافة ' + T[1], `<div class="fg">${field('الاسم', inp('name', p && p.name, 'required'), 'wide')}${enF('name_en', p && p.name_en, undefined, 'wide')}
      ${field('الموقع', `<select name="loc" id="ploc">${opt('SA', 'داخل المملكة', saudi ? 'SA' : 'X')}${opt('X', 'خارج المملكة', saudi ? 'SA' : 'X')}</select>`)}<div id="pcw" ${saudi ? 'hidden' : ''}>${field('رمز الدولة', inp('country', saudi ? '' : p.country, 'dir="ltr" maxlength="2" placeholder="AE" style="text-transform:uppercase"'))}</div>
      ${field('الرقم الضريبي', inp('vat_no', p && p.vat_no, 'dir="ltr" inputmode="numeric" maxlength="15"'))}${field('السجل التجاري', inp('cr_no', p && p.cr_no, 'dir="ltr" inputmode="numeric" maxlength="10"'))}${cust && typeof cpBuyerField === 'function' ? cpBuyerField(p) : ''}
      <h3 class="wide" style="margin:8px 0 0">${esc(tr('التواصل'))}</h3>${field('الشخص المسؤول', inp('contact_name', p && p.contact_name))}${field('الهاتف', inp('phone', p && p.phone, 'dir="ltr" placeholder="05XXXXXXXX"'))}${field('البريد الإلكتروني', inp('email', p && p.email, 'type="email" dir="ltr"'))}
      <h3 class="wide" style="margin:8px 0 0">${esc(tr('العنوان الوطني'))}</h3><p class="wide muted small" style="margin:0">${esc(tr(cust ? 'مطلوب في الفاتورة الضريبية للعميل المسجل في ضريبة القيمة المضافة.' : 'يظهر في أوامر الشراء.'))}</p>${addrFields(p, saudi)}
      <h3 class="wide" style="margin:8px 0 0">${esc(tr('الدفع'))}</h3>${field('مدة السداد (يوم)', inp('terms_days', p && p.terms_days, 'type="number" min="0" max="365" step="1"'))}
      ${cust ? field('حد الائتمان (ريال)', inp('credit_limit', p && p.credit_limit, 'type="number" min="0" step="0.01" placeholder="' + esc(tr('بدون حد')) + '"')) : ''}
      ${cust && PLISTS.length ? field('قائمة الأسعار', `<select name="price_list_id"><option value="">${esc(tr('الافتراضية'))}</option>${PLISTS.map(l => opt(l.id, uN(l.name), (p && p.price_list_id) || '')).join('')}</select>`) : ''}
      ${!cust && p && typeof supIbanField === 'function' ? supIbanField(p) : field('الآيبان', inp('iban', p && p.iban, 'dir="ltr" maxlength="34" id="piban"') + '<div class="small muted" id="pibk"></div>')}
      ${cust ? field('مندوب المبيعات المسؤول', `<select name="sales_rep_id"><option value="">—</option>${reps.map(e => opt(e.id, e.emp_no + ' · ' + uT(e.full_name), p && p.sales_rep_id)).join('')}</select>`) : ''}
      ${sis.length ? field('شركة شقيقة في المجموعة', `<select name="group_company_id"><option value="">${esc(tr('لا، طرف خارجي'))}</option>${sis.map(x => opt(x.id, uN(x.name), p && p.group_company_id)).join('')}</select>`, 'wide') : ''}
      ${typeof cfFields === 'function' ? cfFields('party', p && p.custom) : ''}${field('ملاحظات', inp('note', p && p.note), 'wide')}${p ? field('الحالة', `<label class="row" style="gap:6px"><input type="checkbox" name="active" ${p.active !== false ? 'checked' : ''}> ${esc(tr('نشط، يظهر في الفواتير والأوامر الجديدة'))}</label>`, 'wide') : ''}</div>`, {
wide: true, onOk: async f => {
if (f.vat_no && !/^3\d{13}3$/.test(f.vat_no)) throw new Error('الرقم الضريبي 15 رقما يبدأ وينتهي بـ 3');
if (f.cr_no && !/^\d{10}$/.test(f.cr_no)) throw new Error('السجل التجاري 10 أرقام');
const out = f.loc === 'X', country = out ? (f.country || '').trim().toUpperCase() : 'SA';
if (out && !/^[A-Z]{2}$/.test(country)) throw new Error('رمز الدولة حرفان مثل AE');
const row = { name: f.name.trim(), name_en: blank((f.name_en || '').trim()), vat_no: blank(f.vat_no), cr_no: blank(f.cr_no), phone: blank(f.phone), country, contact_name: blank(f.contact_name), email: blank(f.email),
iban: blank(f.iban), note: blank(f.note), terms_days: f.terms_days === '' ? null : +f.terms_days };
SA_ADDR.forEach(([k]) => row[k] = blank(f[k]));
if (cust) row.credit_limit = f.credit_limit === '' ? null : +f.credit_limit;
if (cust && 'buyer_type' in f) row.buyer_type = blank(f.buyer_type);   
if (cust && 'price_list_id' in f) row.price_list_id = blank(f.price_list_id);
if (sis.length) row.group_company_id = f.group_company_id || null;
if (cust) row.sales_rep_id = f.sales_rep_id || null;
if (p) row.active = !!f.active;
if (typeof cfCollect === 'function' && cfDefs('party').length) row.custom = cfCollect(f, 'party', p && p.custom);
if (p) await db.upd('parties', { id: 'eq.' + p.id }, row); else await db.ins('parties', Object.assign(row, { company_id: S.cid, kind }));
toast('تم الحفظ'); route();
}
});
$('#ploc', d).onchange = e => { $('#pcw', d).hidden = e.target.value === 'SA'; };
if (p && !cust && typeof supRecords === 'function') { const b = document.createElement('button'); b.type = 'button'; b.className = 'btn sm'; b.id = 'psf'; b.textContent = tr('سجلات المورد'); $('.db', d).insertBefore(b, $('#merr', d)); b.onclick = () => { d.close(); supRecords(p).catch(e => toast(e.message)); }; }   
if (p && typeof partyContacts === 'function') { const b = document.createElement('button'); b.type = 'button'; b.className = 'btn sm'; b.id = 'pcon'; b.textContent = tr('جهات الاتصال'); $('.db', d).insertBefore(b, $('#merr', d)); b.onclick = () => partyContacts(p).catch(e => toast(e.message)); }   
if (p && cust && typeof custGroupDlg === 'function' && has('owner', 'admin', 'finance')) { const b = document.createElement('button'); b.type = 'button'; b.className = 'btn sm'; b.id = 'pgrp'; b.textContent = tr('مجموعة العميل'); $('.db', d).insertBefore(b, $('#merr', d)); b.onclick = () => custGroupDlg(p).catch(e => toast(e.message)); }   
if (p && typeof partyAddresses === 'function') { const b = document.createElement('button'); b.type = 'button'; b.className = 'btn sm'; b.id = 'padr'; b.textContent = tr('العناوين والمواقع'); $('.db', d).insertBefore(b, $('#merr', d)); b.onclick = () => partyAddresses(p).catch(e => toast(e.message)); }   
const ib = () => { $('#pibk', d).textContent = ibanBank($('#piban', d).value); }; if ($('#piban', d)) { $('#piban', d).oninput = ib; ib(); }   
};
$('#np', page).onclick = () => form(null); bindRows(page, rows, form);
$('#pim', page).onclick = () => partyImport(kind, T);
if (!cust && typeof cycleTabs === 'function') cycleTabs(page, '#/parties/supplier');   
};
const ST_KIND = { opening_balance: 'رصيد أول المدة', opening: 'رصيد افتتاحي', invoice: 'فاتورة مبيعات', bill: 'فاتورة مشتريات', receipt: 'سند قبض', payment: 'سند صرف', credit_note: 'إشعار دائن', debit_note: 'إشعار مدين' };
VIEWS['#/statement'] = async (page, id, q) => {
const [p] = /^[0-9a-f-]{36}$/i.test(id || '') ? await db.get('parties', { id: 'eq.' + id }) : [];   
if (!p) { page.innerHTML = '<div class="note">' + esc(tr('الطرف غير موجود')) + '</div>'; return; }
const cust = p.kind === 'customer', from = q.get('from') || fyStart(), to = q.get('to') || today();
const rows = await db.rpc('party_statement', { p_party: id, p_from: from, p_to: to });
const last = rows.length ? rows[rows.length - 1].balance : 0, dr = rows.slice(1).reduce((a, r) => a + n0(r.debit), 0), cr = rows.slice(1).reduce((a, r) => a + n0(r.credit), 0);
const link = r => r.doc_id && ['invoice', 'opening'].includes(r.kind) && cust ? `#/sales/${r.doc_id}` : r.doc_id && ['bill', 'opening'].includes(r.kind) && !cust ? `#/purchases/${r.doc_id}` : '';
page.innerHTML = `<div class="head"><div><a href="#/parties/${p.kind}" class="small back">${esc(tr(cust ? 'العملاء' : 'الموردون'))}</a><h1>${esc(tr('كشف حساب'))} · ${escN(p.name, p.name_en)}</h1>
      <div class="muted">${esc(tr(cust ? 'الرصيد الموجب = مستحق لنا على العميل' : 'الرصيد الموجب = مستحق للمورد علينا'))}</div></div><div class="row">${cust && can('sales') ? `<button class="btn" id="stportal">${esc(tr('بوابة العميل'))}</button>` : ''}<button class="btn" id="stp">${esc(tr('طباعة / PDF'))}</button><button type="button" class="btn wa" id="stsend">${esc(tr('إرسال الكشف'))}</button></div></div>
    <form id="stf" class="row" style="margin-bottom:12px">${field('من', `<input type="date" name="from" value="${from}">`)}${field('إلى', `<input type="date" name="to" value="${to}">`)}<button class="btn" style="align-self:end">${esc(tr('عرض'))}</button></form>
    <div id="stb"><div class="grid" style="margin-bottom:12px"><div class="card kpi"><div class="muted small">${esc(tr('مدين'))}</div><div class="v num">${money(dr)}</div></div>
      <div class="card kpi"><div class="muted small">${esc(tr('دائن'))}</div><div class="v num">${money(cr)}</div></div>
      <div class="card kpi"><div class="muted small">${esc(tr('الرصيد في'))} <span class="num">${esc(to)}</span></div><div class="v num">${money(last)}</div></div></div>
    ${tbl([{ t: 'التاريخ', h: r => fdate(r.d) }, { t: 'البيان', h: r => esc(tr(ST_KIND[r.kind] || r.kind)) }, { t: 'الرقم', h: r => r.no ? (link(r) ? `<a href="${link(r)}" class="num">${esc(r.no)}</a>` : `<span class="num">${esc(r.no)}</span>`) : '' },
{ t: 'المرجع', h: r => esc(r.ref || '') }, { t: 'مدين', r: 1, h: r => n0(r.debit) ? money(r.debit) : '' }, { t: 'دائن', r: 1, h: r => n0(r.credit) ? money(r.credit) : '' }, { t: 'الرصيد', r: 1, h: r => '<b>' + money(r.balance) + '</b>' }], rows, { empty: 'لا توجد حركات' })}</div>`;
notesBox(page, 'party', id); if (typeof partyFile === 'function') partyFile(page, p).catch(() => {});
if (typeof custFile10 === 'function') custFile10(page, p).catch(() => {});   
if (typeof supFile === 'function') supFile(page, p).catch(() => {});   
if ($('#stportal', page)) $('#stportal', page).onclick = () => portalLinkDialog(p).catch(er => toast(er.message));
$('#stf', page).onsubmit = e => { e.preventDefault(); const f = formData(e.target); location.hash = `#/statement/${id}?from=${f.from}&to=${f.to}`; };
$('#stp', page).onclick = () => { const w = document.createElement('div');
w.innerHTML = `<p><b>${esc(tr(cust ? 'العميل' : 'المورد'))}:</b> ${escN(p.name, p.name_en)}${p.vat_no ? ' · ' + esc(tr('الرقم الضريبي')) + ' <span class="num">' + esc(p.vat_no) + '</span>' : ''}${addrLine(p) ? '<br>' + esc(addrLine(p)) : ''}<br>
      <b>${esc(tr('الفترة'))}:</b> <span class="num">${esc(from)} · ${esc(to)}</span></p>` + $('#stb', page).innerHTML;
printBlock(w, tr('كشف حساب') + ' · ' + p.name); };
if ($('#stsend', page)) $('#stsend', page).onclick = () => sendDocDialog({ kind: 'statement', title: tr('كشف حساب'), no: from + ' – ' + to, party: p, total: null, printBtn: $('#stp', page) });   
};
async function stockMap() {
if (!can('stock')) return {};
const mv = await db.get('stock_moves', Object.assign(C(), { select: 'item_id,qty,value' }));
const m = {}; mv.forEach(x => { const s = m[x.item_id] || (m[x.item_id] = { qty: 0, value: 0 }); s.qty += n0(x.qty); s.value += n0(x.value); });
Object.values(m).forEach(s => s.avg = s.qty > 0 ? s.value / s.qty : 0); return m;
}
async function paidMap(D, ids) {
if (!ids.length) return {};
const [pays, cns] = await Promise.all([db.get('payments', { [D.payKey + '_id']: 'in.(' + ids.join(',') + ')', select: 'direction,invoice_id,bill_id,amount' }), db.get('credit_notes', { doc_id: 'in.(' + ids.join(',') + ')', select: 'doc_id,total' })]);
const m = {}; pays.forEach(p => m[p[D.payKey + '_id']] = (m[p[D.payKey + '_id']] || 0) + DOCP.signed(p)); cns.forEach(c => m[c.doc_id] = (m[c.doc_id] || 0) + n0(c.total)); return m;
}
const DOC_PAGE = 300;
function docList(key) {
return async (page, arg, q) => {
const D = DOCS[key];
if (arg === 'new') return docForm(page, key, q && q.get('d'));
if (arg) return docView(page, key, arg);
q = q || new URLSearchParams();
const f = { from: q.get('from') || '', to: q.get('to') || '', party: q.get('party') || '', st: q.get('st') || '' }, filt = C();
if (f.from && f.to) filt.and = `(date.gte.${f.from},date.lte.${f.to})`; else if (f.from) filt.date = 'gte.' + f.from; else if (f.to) filt.date = 'lte.' + f.to;
if (/^[0-9a-f-]{36}$/.test(f.party)) filt.party_id = 'eq.' + f.party;
if (f.st === 'void') filt.status = 'eq.void'; else if (f.st) filt.status = 'neq.void';
const read = off => db.get(D.table, Object.assign({}, filt, { order: 'date.desc,no.desc', limit: DOC_PAGE, offset: off }));
const [docs0, parties] = await Promise.all([read(0), db.get('parties', Object.assign(C(), { kind: 'eq.' + D.party, select: 'id,name', order: 'name' }))]);
const pm = {}; parties.forEach(p => pm[p.id] = p.name);
let docs = docs0, paid = await paidMap(D, docs.filter(d => d.status === 'posted').map(d => d.id));
const st = d => d.status === 'void' ? 'void' : n0(d.total) - n0(paid[d.id]) <= 0.001 ? 'paid' : d.due_date < today() ? 'late' : 'due';
const go = o => { const u = new URLSearchParams(Object.assign({}, f, o)); [...u.keys()].forEach(k => !u.get(k) && u.delete(k)); location.hash = `#/${key}` + (u.toString() ? '?' + u : ''); };
page.innerHTML = `<div class="head"><div><h1>${D.t}</h1><div class="muted small" id="dlc"></div></div><a class="btn pri" href="#/${key}/new">${D.one} جديدة</a></div>
      <div class="row" style="gap:8px;flex-wrap:wrap;margin-bottom:10px;align-items:flex-end">
        <label class="small">${esc(tr('من'))} <input type="date" id="dlf" value="${esc(f.from)}" style="width:auto"></label><label class="small">${esc(tr('إلى'))} <input type="date" id="dlt" value="${esc(f.to)}" style="width:auto"></label>
        <select id="dlp" style="width:auto;max-width:220px" aria-label="${key === 'sales' ? 'العميل' : 'المورد'}"><option value="">${key === 'sales' ? 'كل العملاء' : 'كل الموردين'}</option>${parties.map(p => opt(p.id, uN(p.name), f.party)).join('')}</select>
        <select id="dls" style="width:auto" aria-label="${esc(tr('الحالة'))}">${opt('', tr('كل الحالات'), f.st)}${opt('due', tr('مستحقة'), f.st)}${opt('late', tr('متأخرة'), f.st)}${opt('paid', tr('مسددة'), f.st)}${opt('void', tr('ملغاة'), f.st)}</select>
        ${f.from || f.to || f.party || f.st ? `<a class="btn sm" href="#/${key}">${esc(tr('مسح التصفية'))}</a>` : ''}</div>
      <div id="dlb"></div><div id="dlm" style="margin-top:10px"></div>`;
const draw = () => {
const rows = ['due', 'late', 'paid'].includes(f.st) ? docs.filter(d => st(d) === f.st) : docs;
$('#dlc', page).textContent = tr('المعروض') + ' ' + rows.length + ' · ' + tr('الأحدث أولا');
$('#dlb', page).innerHTML = tbl([{ t: 'الرقم', h: d => `<span class="num">${esc(d.no)}</span>` }, ...(key === 'purchases' ? [{ t: 'رقم المورد', h: d => `<span class="num">${esc(d.supplier_ref || '—')}</span>` }] : []), { t: 'التاريخ', h: d => fdate(d.date) }, { t: key === 'sales' ? 'العميل' : 'المورد', h: d => esc(pm[d.party_id] || '') },
{ t: 'الإجمالي', r: 1, h: d => money(d.total) }, { t: 'المتبقي', r: 1, h: d => { if (d.status !== 'posted') return '—'; const x = r2(n0(d.total) - n0(paid[d.id])); return x < -0.001 ? `<span class="ok">رصيد دائن ${money(-x)}</span>` : money(x); } },
{ t: 'الحالة', h: d => ({ void: badge('void'), paid: '<span class="badge ok">مسددة</span>', late: '<span class="badge bad">متأخرة</span>', due: '<span class="badge wait">مستحقة</span>' })[st(d)] }],
rows, { empty: f.from || f.to || f.party || f.st ? 'لا فواتير مطابقة' : 'لا توجد فواتير', onRow: true, page: false });
bindRows(page, rows, d => location.hash = `#/${key}/${d.id}`);

$('#dlm', page).innerHTML = docs.length % DOC_PAGE === 0 && docs.length ? `<span class="small muted">${esc(tr('تعرض القائمة آخر'))} <span class="num">${docs.length}</span> ${esc(tr('فاتورة حسب التاريخ'))}</span> <button type="button" class="btn sm" id="dlmb">${esc(tr('تحميل المزيد'))}</button>` : '';
if ($('#dlmb', page)) $('#dlmb', page).onclick = () => busy($('#dlmb', page), async () => { const more = await read(docs.length), pm2 = await paidMap(D, more.filter(d => d.status === 'posted').map(d => d.id));
docs = docs.concat(more); Object.assign(paid, pm2); draw(); if (more.length < DOC_PAGE) $('#dlm', page).innerHTML = ''; });
};
draw(); docDraftsBox(page, key, pm).catch(() => {});
$('#dlf', page).onchange = e => go({ from: e.target.value }); $('#dlt', page).onchange = e => go({ to: e.target.value });
$('#dlp', page).onchange = e => go({ party: e.target.value }); $('#dls', page).onchange = e => go({ st: e.target.value });
};
}
async function docDraftsBox(page, key, pm) {
const rows = await db.get('doc_drafts', Object.assign(C(), { kind: 'eq.' + key, select: 'id,party_id,total,note,created_by,updated_at', order: 'updated_at.desc', limit: 300 })); if (!rows.length || !page.isConnected) return;
const me = ((S.session || {}).user || {}).id, box = document.createElement('details'); box.className = 'card'; box.id = 'ddbox'; box.open = rows.length <= 5; box.style.marginBottom = '12px';
box.innerHTML = `<summary><b>${esc(tr('المسودات'))}</b> <span class="badge wait num">${rows.length}</span></summary><div style="margin-top:8px">${tbl([{ t: key === 'sales' ? 'العميل' : 'المورد', h: d => `<a href="#/${key}/new?d=${d.id}">${esc(d.party_id ? pm[d.party_id] || '—' : tr('لم يُحدد'))}</a>${d.note ? `<div class="small muted" data-nt>${esc(d.note)}</div>` : ''}` },
{ t: 'الإجمالي', r: 1, h: d => d.total != null ? money(d.total) : '—' }, { t: 'آخر حفظ', h: d => `<span class="num small">${esc(saT(d.updated_at))}</span>${d.created_by !== me ? ` <span class="badge">${esc(tr('كتبها غيرك'))}</span>` : ''}` },
{ t: '', h: d => `<a class="btn sm pri" href="#/${key}/new?d=${d.id}">${esc(tr('إكمال'))}</a> <button type="button" class="btn sm danger" data-ddx="${d.id}">${esc(tr('حذف'))}</button>` }], rows)}</div>`;
$('#dlb', page).before(box);
$$('[data-ddx]', box).forEach(b => b.onclick = async () => { if (!await confirmBox(tr('حذف المسودة'), tr('تُحذف نهائيا. لم تُرحّل ولا أثر لها في الحسابات.'), tr('حذف'))) return;
try { await db.rpc('doc_draft_drop', { p_id: b.dataset.ddx }); LS.set(docDraftKey(key) + '.' + b.dataset.ddx, null); route(); } catch (e) { toast(e.message); } });
}
VIEWS['#/sales'] = docList('sales'); VIEWS['#/purchases'] = docList('purchases');
async function schedBlocked(page, kind) {
const r = (await db.rpc('schedules_blocked', { p_company: S.cid })).filter(x => x.kind === kind); if (!r.length || !page.isConnected) return;
$('.head', page).insertAdjacentHTML('afterend', `<div class="note" data-schb>${esc(tr('بدأت قبل الأرصدة الافتتاحية فلا تُرحَّل'))}: ${r.map(x => `<b data-nt>${esc(x.name)}</b> (<span class="num">${esc(String(x.start_on).slice(0, 7))}</span>)`).join('، ')}. ${esc(tr('أوقفها، ثم أدخل ما بقي من مبلغها وأشهرها ابتداء من شهر الأرصدة.'))}</div>`);
}
const payHow = p => p.method || p.ref_no ? `${p.method ? esc(tr(PAY_HOW[p.method] || p.method)) : ''}${p.ref_no ? ` <span class="num" dir="ltr" data-nt>${esc(p.ref_no)}</span>` : ''}` : '';
async function voucherDlg(p, party, nos, am) {
const live = !p.void_of && can('void') && can(p.direction === 'in' ? 'sales' : 'purch'), [vo, acs, stays] = await Promise.all([db.get('payments', { or: `(void_of.eq.${p.id}${p.void_of ? ',id.eq.' + p.void_of : ''})`, select: 'id,no,date,void_of,void_reason' }).catch(() => []), am ? null : accounts().catch(() => []), live ? db.rpc('payment_void_info', { p_id: p.id }).catch(() => []) : []]);
if (!am) { am = {}; acs.forEach(a => am[a.code] = a.name); }
const by = vo.find(x => x.void_of === p.id), of = vo.find(x => x.id === p.void_of), perm = p.direction === 'in' ? 'sales' : 'purch', chq = ['1150', '2160'].includes(p.account_code), doc = p.invoice_id || p.bill_id;
const d = modal((p.direction === 'in' ? tr('سند قبض') : tr('سند صرف')) + ' ' + p.no, `<p>${esc(party)} · ${fdate(p.date)} · <b>${money(p.amount)}</b></p>
      <p class="small">${esc(tr('الحساب'))}: ${esc(payAcc(p, am))}${doc ? ` · ${esc(tr('مقابل'))} <a class="num" href="#/${p.invoice_id ? 'sales' : 'purchases'}/${doc}">${esc((nos || {})[doc] || tr('فاتورة'))}</a>` : ''}</p>
      <p class="small" id="pvh">${esc(tr('طريقة الدفع والمرجع'))}: ${payHow(p) || '—'}${can(perm) ? ` <button type="button" class="btn sm" id="pvr">${esc(tr('تعديل'))}</button>` : ''}</p>
      ${p.note ? `<p class="small muted">${esc(uN(p.note))}</p>` : ''}
      ${by ? `<div class="note" id="pvd">${esc(tr('ملغى بالسند'))} <span class="num">${esc(by.no)}</span> ${esc(tr('بتاريخ'))} ${fdate(by.date)}${by.void_reason ? ': ' + esc(uN(by.void_reason)) : ''}</div>` : ''}${of ? `<div class="note">${esc(tr('إلغاء السند'))} <span class="num">${esc(of.no)}</span></div>` : ''}
      <div id="pyf"></div><p class="muted small">${esc(tr('المرفقات تبقى مع المستند المرحّل ولا تُحذف'))}</p>
      <div class="row" style="gap:8px;margin-top:10px"><button type="button" class="btn" id="pvp">${esc(tr('طباعة السند'))}</button>${!by && !p.void_of && chq ? `<a class="btn" href="#/cheques">${esc(tr('الشيك مرتجع أو ملغى؟ من «الشيكات»'))}</a>` : ''}${!by && !p.void_of && !chq && can('void') && can(perm) ? `<button type="button" class="btn danger" id="pvx">${esc(tr('إلغاء السند'))}</button>` : ''}</div>`);
$$('a[href^="#/"]', d).forEach(a => a.addEventListener('click', () => d.close()));
finFiles($('#pyf', d), 'payment', p.id, perm, can(perm)).catch(() => {});
$('#pvp', d).onclick = () => { const w = document.createElement('div'); w.className = 'pdoc'; w.innerHTML = voucherSheet(p, party, nos, am, by); printWith(w, '@page{size:' + (printPrefs().paper || 'A4') + ' portrait;margin:14mm}'); };
if ($('#pvr', d)) $('#pvr', d).onclick = () => { d.close(); modal(tr('طريقة الدفع والمرجع') + ' ' + p.no, `<div class="fg">${payHowF(p)}</div><p class="muted small">${esc(tr('لا يغيّر المبلغ ولا القيد.'))}</p>`, { onOk: async f => { await db.rpc('payment_ref_set', { p_ids: [p.id], p_method: f.how || null, p_ref: f.refno || null }); toast(tr('تم الحفظ')); route(); } }); };
if ($('#pvx', d)) $('#pvx', d).onclick = () => { d.close(); modal(tr('إلغاء السند') + ' ' + p.no, `<div class="fg">${field('تاريخ الإلغاء', `<input type="date" name="d" value="${today()}" min="${p.date}" max="${today()}" required>`)}${field('سبب الإلغاء', '<textarea name="r" rows="2" maxlength="300" required></textarea>', 'wide')}</div>
      <p class="muted small">${esc(tr('يُعكس قيد السند بالتاريخ الذي تختاره، ويعود المبلغ متبقيا على الفاتورة، ويبقى السند وإلغاؤه ظاهرين في كشف الحساب. وإن كان مطابقا بحركة في كشف البنك عادت الحركة مفتوحة لتطابقها بالسند الصحيح.'))}</p>${stays.length ? `<div class="note" id="pvs">${stays.map(x => `<div>${esc(tr(x))}</div>`).join('')}</div>` : ''}`, {
ok: 'إلغاء السند', onOk: async f => { if ((f.r || '').trim().length < 3) throw new Error('اكتب سبب الإلغاء'); const r = await db.rpc('payment_void', { p_id: p.id, p_date: f.d, p_reason: f.r.trim() });
toast(tr('أُلغي السند') + ' ' + r.voided.join('، ') + (r.bank_reopened ? ' · ' + tr('حركة البنك مفتوحة للمطابقة') : '')); route(); } }); };
}
function voucherSheet(p, party, nos, am, by) {
const inn = p.direction === 'in', doc = p.invoice_id || p.bill_id, a = Math.abs(n0(p.amount)), row = (ar, en, v) => `<tr><td style="width:34%">${ar}<div class="small" dir="ltr">${en}</div></td><td>${v}</td></tr>`, sg = (ar, en) => `<div style="flex:1;text-align:center">${ar}<div class="small" dir="ltr">${en}</div><div style="margin-top:14mm;border-top:1px solid #888"></div></div>`;
const words = typeof AW !== 'undefined' && AW.arMoney ? AW.arMoney(a) : '';
return `<div data-nt dir="rtl">${printHead(inn ? 'سند قبض  Receipt voucher' : 'سند صرف  Payment voucher')}${by || p.void_of ? `<p><b>${by ? 'ملغى VOID' : 'سند إلغاء Cancellation'}</b>${by && by.void_reason ? ' · ' + esc(by.void_reason) : ''}</p>` : ''}
    <table class="iv-meta" style="width:100%"><tbody>${row('رقم السند', 'Voucher No.', `<b class="num">${esc(p.no)}</b>`)}${row('التاريخ', 'Date', `<span class="num">${esc(fdate(p.date))}</span>`)}${row(inn ? 'استلمنا من' : 'صُرف إلى', inn ? 'Received from' : 'Paid to', esc(party))}
      ${row('المبلغ', 'Amount', `<b class="num">${money(a)}</b>${words ? `<div>${esc(words)}</div>` : ''}`)}${p.currency ? row('بالعملة', 'In currency', `<span class="num" dir="ltr">${moneyN(Math.abs(n0(p.fx_amount)))} ${esc(p.currency)} × ${+p.fx_rate}</span>`) : ''}
      ${row(inn ? 'في حساب' : 'من حساب', 'Account', esc(payAcc(p, am)))}${payHow(p) ? row('طريقة الدفع والمرجع', 'Method and reference', payHow(p)) : ''}${doc ? row('مقابل', 'Against', `<span class="num">${esc((nos || {})[doc] || '')}</span>`) : row('مقابل', 'Against', 'دفعة على الحساب On account')}${p.note ? row('البيان', 'Note', esc(uN(p.note))) : ''}</tbody></table>
    <div style="display:flex;gap:12mm;margin-top:14mm">${sg('المحاسب', 'Accountant')}${sg('المدير المالي', 'Finance manager')}${sg('المستلم', 'Received by')}</div></div>`;
}
VIEWS['#/payments'] = async (page, arg, q) => {
const k = (q && q.get('k')) || '', from = (q && q.get('from')) || '', to = (q && q.get('to')) || '', flt = Object.assign({ order: 'date.desc,no.desc', limit: 300 }, /^(in|out)$/.test(k) ? { direction: 'eq.' + k } : {},
from && to ? { and: `(date.gte.${from},date.lte.${to})` } : from ? { date: 'gte.' + from } : to ? { date: 'lte.' + to } : {});
const [pays, parties, acs0] = await Promise.all([db.get('payments', Object.assign(C(), flt)), db.get('parties', Object.assign(C(), { select: 'id,name' })), accounts().catch(() => [])]), am = {}; acs0.forEach(a => am[a.code] = (LANG === 'en' && a.name_en) || uN(a.name));
const pm = {}; parties.forEach(p => pm[p.id] = p.name);

const nos = {}, ids = k => [...new Set(pays.map(p => p[k]).filter(Boolean))], chunks = a => a.reduce((r, x, i) => (i % 60 ? r[r.length - 1].push(x) : r.push([x]), r), []);
await Promise.all([...chunks(ids('invoice_id')).map(c => db.get('sales_invoices', { id: 'in.(' + c.join(',') + ')', select: 'id,no' }).catch(() => [])),
...chunks(ids('bill_id')).map(c => db.get('purchase_bills', { id: 'in.(' + c.join(',') + ')', select: 'id,no' }).catch(() => []))]).then(rs => rs.flat().forEach(r => nos[r.id] = r.no));
page.innerHTML = `<div class="head"><div><h1>سندات القبض والصرف</h1></div><div class="row">${can('sales') ? '<button class="btn pri" id="pin">سند قبض</button>' : ''}${can('purch') || (can('sales') && can('void')) ? '<button class="btn" id="pout">سند صرف</button>' : ''}${can('jepost') ? `<button class="btn" id="pexp">${esc(tr('صرف مصروف عام'))}</button>` : ''}</div></div>
    <form id="pyf" class="row" style="gap:6px;flex-wrap:wrap;align-items:center;margin-bottom:10px"><select name="k" style="width:auto" aria-label="${esc(tr('النوع'))}">${opt('', tr('القبض والصرف'), k)}${opt('in', tr('القبض فقط'), k)}${opt('out', tr('الصرف فقط'), k)}</select>
      <label style="margin:0">${esc(tr('من'))}</label><input type="date" name="from" value="${esc(from)}" style="width:auto"><label style="margin:0">${esc(tr('إلى'))}</label><input type="date" name="to" value="${esc(to)}" style="width:auto"><button class="btn sm">${esc(tr('عرض'))}</button>${k || from || to ? `<a class="btn sm" href="#/payments">${esc(tr('مسح'))}</a>` : ''}
      <button type="button" class="btn sm" id="pyx">${esc(tr('تصدير وطباعة'))}</button><span class="small muted">${[['in', 'مجموع القبض'], ['out', 'مجموع الصرف']].filter(x => !k || x[0] === k).map(x => `${esc(tr(x[1]))}: <b class="num">${money(pays.filter(p => p.direction === x[0] && !p.void_of && !pays.some(v => v.void_of === p.id)).reduce((a, p) => r2(a + n0(p.amount)), 0))}</b>`).join(' · ')}${pays.length === 300 ? ' · ' + esc(tr('آخر 300 سند، حدد التاريخ لغيرها')) : ''}</span></form>
    <div id="pyl">${tbl([{ t: 'الرقم', h: p => `<span class="num">${esc(p.no)}</span> ${payState(p, pays)}` }, { t: 'النوع', h: p => p.direction === 'in' ? '<span class="badge ok">قبض</span>' : '<span class="badge info">صرف</span>' }, { t: 'التاريخ', h: p => fdate(p.date) }, { t: 'الطرف', h: p => esc(pm[p.party_id] || '') }, { t: 'الحساب', h: p => esc(payAcc(p, am)) }, { t: 'الطريقة والمرجع', h: p => `<span class="small">${payHow(p) || '—'}</span>` }, { t: 'المبلغ', r: 1, h: p => money(p.amount) }, { t: 'مقابل', h: p => p.invoice_id ? `<a class="num" href="#/sales/${p.invoice_id}" data-st>${esc(nos[p.invoice_id] || tr('فاتورة'))}</a>` : p.bill_id ? `<a class="num" href="#/purchases/${p.bill_id}" data-st>${esc(nos[p.bill_id] || tr('فاتورة'))}</a>` : '<span class="muted">دفعة على الحساب</span>' }], pays, { empty: k || from || to ? tr('لا توجد سندات بهذا الاختيار') : 'لا توجد سندات', onRow: true })}</div>`;
$('#pyf', page).onsubmit = e => { e.preventDefault(); const f = formData(e.target); location.hash = '#/payments?' + new URLSearchParams(Object.entries(f).filter(x => x[1])); }; $('#pyf select', page).onchange = () => $('#pyf', page).requestSubmit();
$('#pyx', page).onclick = () => exportMenu($('#pyl', page), 'vouchers' + (from ? '-' + from : '') + (to ? '-' + to : ''), tr('سندات القبض والصرف'));
bindRows(page, pays, p => voucherDlg(p, pm[p.party_id] || '', nos, am));
$$('[data-st]', page).forEach(a => a.addEventListener('click', e => e.stopPropagation()));
page.querySelector('.head .row').insertAdjacentHTML('beforeend', (can('sales') ? `<button class="btn" id="pain">${esc(tr('قبض على عدة فواتير'))}</button>` : '') + (can('purch') ? `<button class="btn" id="paout">${esc(tr('صرف على عدة فواتير'))}</button>` : ''));
if ($('#pain', page)) $('#pain', page).onclick = () => allocateForm('in');
if ($('#paout', page)) $('#paout', page).onclick = () => allocateForm('out');
if ($('#pin', page)) $('#pin', page).onclick = () => paymentForm({ dir: 'in' });
if ($('#pout', page)) $('#pout', page).onclick = () => paymentForm({ dir: 'out' });

if ($('#pexp', page)) $('#pexp', page).onclick = async () => {
const [acs, cash, jb] = await Promise.all([accounts(), cashAccounts(), jlBranches()]), ex = acs.filter(a => !a.is_header && a.type === 'exp');
modal(tr('صرف مصروف عام'), `<div class="fg">${field('حساب المصروف', `<select name="dr" required>${ex.map(a => opt(a.code, a.code + ' · ' + uN(a.name))).join('')}</select>`, 'wide')}
      ${field('المبلغ', inp('amt', '', 'type="number" step="0.01" min="0.01" required'))}${field('من حساب', `<select name="cr">${cash.map(a => opt(a.code, a.code + ' · ' + uN(a.name), '1120')).join('')}</select>`)}
      ${field('التاريخ', `<input type="date" name="d" value="${today()}" max="${today()}">`)}${jb.list.length ? field('الفرع', jlBrSel(jb)) : ''}${field('البيان', inp('memo', '', 'required maxlength="200" placeholder="' + esc(tr('مثل: إيجار المكتب لشهر نوفمبر')) + '"'), 'wide')}</div>
      <p class="muted small">${esc(tr('لمصروف لا يخص موردا مسجلا. لفاتورة مورد استخدم «سند صرف». ضريبة المدخلات تُسجّل من فاتورة مشتريات.'))}</p>`, {
ok: 'ترحيل', onOk: async (f, dd) => { if (!(+f.amt > 0)) throw new Error('أدخل مبلغا أكبر من صفر');
const br = jlBrRead(dd);
await db.rpc('post_manual_journal', { p_company: S.cid, p_date: f.d, p_memo: f.memo, p_lines: [{ a: f.dr, d: +f.amt, c: 0, br }, { a: f.cr, d: 0, c: +f.amt, br }] }); toast(tr('رُحّل المصروف')); route(); } }); };
};
async function paymentForm({ dir, party, doc, amount }) {
const D = dir === 'in' ? DOCS.sales : DOCS.purchases;
const [parties, cash, open] = await Promise.all([db.get('parties', Object.assign(C(), { kind: 'eq.' + D.party, order: 'name' })), cashAccounts(), db.get(D.table, Object.assign(C(), { status: 'eq.posted', order: 'date', select: 'id,no,party_id,total,date' }))]);
const paid = await paidMap(D, open.map(o => o.id));
let openDocs = open.filter(o => n0(o.total) - n0(paid[o.id]) > 0.001);

const cr = dir === 'out' && can('sales') && (can('void') || can('purch')) ? await db.rpc('customer_credits', { p_company: S.cid, p_party: null }).catch(() => null) : null, cust = new Set();
if (dir === 'out' && !can('purch')) { parties.length = 0; openDocs = []; }
if (cr) { cr.invoices.forEach(i => cust.add(i.party)); Object.keys(cr.account).forEach(i => cust.add(i)); if (party && !parties.some(p => p.id === party)) cust.add(party);
if (cust.size) { const cs = await db.get('parties', Object.assign(C(), { id: 'in.(' + [...cust].slice(0, 200).join(',') + ')', order: 'name' })); parties.push(...cs.map(c => ({ ...c, name: c.name + ' · ' + tr('عميل له رصيد') })));
cr.invoices.forEach(i => { openDocs.push({ id: i.id, no: i.no, party_id: i.party, total: i.credit }); paid[i.id] = 0; }); } }
if (!parties.length) return toast(dir === 'in' ? 'أضف عميلا أولا' : can('purch') ? 'أضف موردا أولا' : 'لا عميل له رصيد يُرد');
const d = modal(dir === 'in' ? 'سند قبض' : 'سند صرف', `<div class="fg">${field(dir === 'in' ? 'العميل' : cust.size ? 'المورد أو العميل' : 'المورد', `<select name="party" id="pp">${partyOpts(parties, party)}</select>`)}
     ${field('مقابل فاتورة', `<select name="doc" id="pdoc"></select>`)}${field('المبلغ', inp('amount', amount || '', 'type="number" step="0.01" min="0.01" id="pam"'))}${field(dir === 'in' ? 'إلى حساب' : 'من حساب', `<select name="acc">${cash.map(a => opt(a.code, uN(a.name), '1120')).join('')}</select>`)}
     ${field('التاريخ', `<input type="date" name="date" value="${today()}" max="${today()}">`)}${payHowF()}${field('ملاحظات', inp('note'))}</div><p class="note small" id="pow" hidden></p>`, {
ok: 'حفظ السند', onOk: async f => { if (!f.party) throw new Error(dir === 'in' ? 'اختر العميل' : 'اختر المورد'); if (!(+f.amount > 0)) throw new Error('أدخل مبلغا أكبر من صفر');
await db.rpc('record_payment_ref', { p_company: S.cid, p_doc: { direction: dir, party: f.party, amount: +f.amount, account: f.acc, date: f.date, note: blank(f.note), [cust.has(f.party) ? 'invoice' : D.payKey]: f.doc || '' }, p_method: f.how || null, p_ref: f.refno || null }); toast('حُفظ السند'); route(); }
});
const fill = () => { const p = $('#pp', d).value; const c = cust.has(p), acc = c ? n0(cr.account[p]) : 0; $('#pdoc', d).innerHTML = (!c ? '<option value="">— دفعة على الحساب —</option>' : acc > 0 ? `<option value="">${esc(tr('رصيد على الحساب'))} ${esc(money(acc))}</option>` : '') + openDocs.filter(o => o.party_id === p).map(o => opt(o.id, o.no + '، ' + tr(c ? 'رصيد للعميل' : 'متبقي') + ' ' + money(n0(o.total) - n0(paid[o.id])), doc)).join('');
if (c && !doc) $('#pdoc', d).dispatchEvent(new Event('change')); };

const owe = () => { const p = $('#pp', d).value, w = cr && cust.has(p) && !$('#pdoc', d).value ? n0((cr.owes || {})[p]) : 0; $('#pow', d).hidden = !w; $('#pow', d).innerHTML = w ? `${esc(tr('على هذا العميل فواتير لم تُسدد'))}: <b class="num">${money(w)}</b>. ${esc(tr('يمكن سدادها من رصيده بدل رده.'))}` : ''; };
$('#pp', d).onchange = () => { doc = null; fill(); owe(); }; fill(); setTimeout(owe);
if (typeof selFind === 'function') selFind($('#pp', d), D.party);   
payHowBind(d);
$('#pdoc', d).onchange = e => { const o = openDocs.find(x => x.id === e.target.value), p = $('#pp', d).value; if (o) $('#pam', d).value = r2(n0(o.total) - n0(paid[o.id])); else if (cust.has(p)) $('#pam', d).value = n0(cr.account[p]) || ''; owe(); };
}
VIEWS['#/journal'] = async (page, arg, q) => {

const F = {}; ['from', 'to', 'src', 'acc', 'no', 'q', 'min', 'max', 'cc', 'br'].forEach(k => { const v = q.get(k); if (v) F[k] = v; });
const PG = 100, pg = Math.max(1, +(q.get('p') || 1)), on = Object.keys(F).length > 0;
const [res, acc, ccj, brj] = await Promise.all([db.rpc('journal_search', { p_company: S.cid, p: F, p_offset: (pg - 1) * PG, p_limit: PG }), accounts(), ccList(), branchesList(), typeof dimsLoad === 'function' ? dimsLoad().catch(() => []) : null]);
const jes = res.rows, total = n0(res.total), pages = Math.max(1, Math.ceil(total / PG)), am = {}; acc.forEach(a => am[a.code] = a.name);
const jeOb = can('jepost') ? ((await db.get('opening_batches', { company_id: 'eq.' + S.cid, status: 'eq.posted', select: 'date' }).catch(() => []))[0] || {}).date : null;
const reversed = new Set(jes.filter(j => j.reversed).map(j => j.id)), to = n => '#/journal?' + qs(Object.assign({}, F, { p: n }));
const more = ['acc', 'min', 'max', 'cc', 'br'].some(k => F[k]);
page.innerHTML = `<div class="head"><div><h1>القيود اليومية</h1><div class="muted"><span class="num" id="jn">${total.toLocaleString('en')}</span> ${esc(tr('قيد'))} · ${esc(tr('القيود لا تُعدّل، تُعكس فقط'))}</div></div><div class="row">${can('ledger') || can('je') ? `<button class="btn" id="jx">${esc(tr('تصدير القيود'))}</button>` : ''}${can('jepost') ? '<button class="btn pri" id="nj">قيد يدوي</button>' : ''}</div></div>
    <form id="jfl" class="card" style="padding:10px"><div class="row" style="gap:6px;flex-wrap:wrap;align-items:center"><label style="margin:0">${esc(tr('من'))}</label><input type="date" name="from" value="${esc(F.from || '')}" style="width:auto"><label style="margin:0">${esc(tr('إلى'))}</label><input type="date" name="to" value="${esc(F.to || '')}" style="width:auto">
      <select name="src" style="width:auto" aria-label="${esc(tr('المصدر'))}"><option value="">${esc(tr('كل المصادر'))}</option>${Object.keys(SRC).map(k => opt(k, tr(SRC[k]), F.src)).join('')}</select>
      <input name="no" value="${esc(F.no || '')}" dir="ltr" placeholder="${esc(tr('رقم القيد'))}" style="width:130px"><input name="q" type="search" value="${esc(F.q || '')}" placeholder="${esc(tr('نص في البيان'))}" style="width:170px"><button class="btn sm">${esc(tr('تصفية'))}</button>${on ? `<a class="btn sm" href="#/journal">${esc(tr('إلغاء التصفية'))}</a>` : ''}</div>
      <details${more ? ' open' : ''} style="margin-top:8px"><summary class="small">${esc(tr('بحث متقدم'))}</summary><div class="row" style="gap:6px;flex-wrap:wrap;align-items:center;margin-top:6px"><select name="acc" style="width:auto;max-width:240px" aria-label="${esc(tr('الحساب'))}"><option value="">${esc(tr('كل الحسابات'))}</option>${acc.map(a => opt(a.code, a.code + ' · ' + uN(a.name), F.acc)).join('')}</select>
      <input name="min" type="number" step="0.01" min="0" value="${esc(F.min || '')}" placeholder="${esc(tr('مبلغ من'))}" style="width:120px"><input name="max" type="number" step="0.01" min="0" value="${esc(F.max || '')}" placeholder="${esc(tr('مبلغ إلى'))}" style="width:120px">
      ${ccj.length ? `<select name="cc" style="width:auto" aria-label="${esc(tr('مركز التكلفة'))}"><option value="">${esc(tr('كل مراكز التكلفة'))}</option>${ccj.map(c => opt(c.id, ccName(c), F.cc)).join('')}</select>` : ''}${brj.length ? `<select name="br" style="width:auto" aria-label="${esc(tr('الفرع'))}"><option value="">${esc(tr('كل الفروع'))}</option>${brj.map(b => opt(b.id, b.code + ' · ' + brName(b), F.br)).join('')}</select>` : ''}</div></details></form>
    ${tbl([{ t: 'الرقم', h: j => `<span class="num">${esc(j.no)}</span>` }, { t: 'التاريخ', h: j => fdate(j.date) }, { t: 'البيان', k: 'memo' }, { t: 'المبلغ', r: 1, h: j => j.amount != null ? money(j.amount) : '—' }, { t: 'المصدر', h: j => `<span class="badge">${esc(SRC[j.source] || j.source)}</span>` + (reversed.has(j.id) ? ' <span class="badge bad">معكوس</span>' : '') }], jes, { empty: 'لا توجد قيود', onRow: true })}
    ${pages > 1 ? `<div class="row" style="gap:8px;justify-content:center;margin-top:10px" id="jpg">${pg > 1 ? `<a class="btn sm" href="${to(pg - 1)}">${esc(tr('السابق'))}</a>` : ''}<span class="small muted">${esc(tr('صفحة'))} <span class="num">${pg}</span> ${esc(trOf())} <span class="num">${pages}</span></span>${pg < pages ? `<a class="btn sm" href="${to(pg + 1)}">${esc(tr('التالي'))}</a>` : ''}</div>` : ''}`;
bindRows(page, jes, async j => {
const [ls, brs] = await Promise.all([db.get('journal_lines', { entry_id: 'eq.' + j.id, order: 'id' }), branchesList()]), bm = {}; brs.forEach(b => bm[b.id] = b);
const d = modal('قيد ' + j.no, `<p>${esc(uN(j.memo))} · ${fdate(j.date)}</p>${tbl([{ t: 'الحساب', h: l => esc(l.account_code + ' · ' + (am[l.account_code] || '')) + (l.memo ? `<div class="small muted">${esc(uN(l.memo))}</div>` : '') }, { t: 'مدين', r: 1, h: l => n0(l.debit) ? money(l.debit) : '' }, { t: 'دائن', r: 1, h: l => n0(l.credit) ? money(l.credit) : '' }].concat(brs.length ? [{ t: 'الفرع', h: l => l.branch_id && bm[l.branch_id] ? esc(bm[l.branch_id].code + ' · ' + brName(bm[l.branch_id])) : `<span class="muted">${esc(tr('بلا فرع'))}</span>` }] : []), ls)}
      <div id="jef" style="margin-top:10px"></div>
      ${['manual', 'bank'].includes(j.source) && !reversed.has(j.id) && can('jepost') ? '<button type="button" class="btn danger sm" id="rv" style="margin-top:12px">عكس القيد</button>' : ''}`);
if (can('je')) finFiles($('#jef', d), 'journal', j.id, 'finance', true).catch(() => {});   
if ($('#rv', d)) $('#rv', d).onclick = async () => { try { await db.rpc('reverse_journal', { p_entry: j.id, p_date: today() }); d.close(); toast('عُكس القيد'); route(); } catch (e) { showErr($('#merr', d), e); } };
});
$('#jfl', page).onsubmit = e => { e.preventDefault(); const f = formData(e.target); location.hash = '#/journal?' + qs(Object.fromEntries(Object.entries(f).filter(([, v]) => v))); };
if ($('#jx', page)) $('#jx', page).onclick = () => journalExport();
if (can('je')) { page.insertAdjacentHTML('beforeend', '<div class="card" id="jdbox" style="margin-top:14px"></div>'); journalDrafts($('#jdbox', page), acc).catch(() => {}); }
if ($('#nj', page)) $('#nj', page).onclick = () => journalForm(acc, jeOb);
};
async function journalForm(acc, jeOb, j) {
const post = acc.filter(a => !a.is_header); const ao = '<option value="">—</option>' + post.map(a => opt(a.code, a.code + ' · ' + uN(a.name))).join('');
const ccs = (await ccList()).filter(c => c.active), co = ccs.length ? `<option value="">—</option>${ccs.map(c => opt(c.id, ccName(c))).join('')}` : '';
const jb = await jlBranches(), bo = jb.list.length > 0;   
const row = (l = {}) => `<tr><td><select data-a>${ao}</select></td><td><input data-d type="number" step="0.01" min="0" value="${l.d || ''}" style="width:120px"></td><td><input data-c type="number" step="0.01" min="0" value="${l.c || ''}" style="width:120px"></td>${co ? `<td><select data-cc style="width:150px">${co}</select></td>` : ''}${bo ? `<td>${jlBrSel(jb, l.br)}</td>` : ''}${typeof dimCells === 'function' ? dimCells(l) : ''}<td><input data-m maxlength="200" value="${esc(l.m || '')}" placeholder="${esc(tr('بيان السطر'))}" style="min-width:140px"></td><td><button type="button" class="btn sm" data-jx aria-label="${esc(tr('حذف السطر'))}">×</button></td></tr>`;
let d; const read = () => $$('#jl tr', d).map(tr => ({ a: $('[data-a]', tr).value, d: +$('[data-d]', tr).value || 0, c: +$('[data-c]', tr).value || 0, cc: $('[data-cc]', tr) ? $('[data-cc]', tr).value || null : null, br: jlBrRead(tr), m: $('[data-m]', tr).value.trim() || null, dims: typeof dimRead === 'function' ? dimRead(tr) : undefined }));
d = modal(j ? tr('إكمال مسودة القيد') : 'قيد يدوي', `<div class="fg">${field('التاريخ', `<input type="date" name="date" value="${esc(j ? j.date : today())}">`)}${field('البيان', inp('memo', j && j.memo !== tr('مسودة قيد') ? j.memo : ''))}</div><div style="height:10px"></div><div class="tw"><table class="lines"><thead><tr><th>الحساب</th><th>مدين</th><th>دائن</th>${co ? '<th>مركز التكلفة</th>' : ''}${bo ? `<th>${esc(tr('الفرع'))}</th>` : ''}${typeof dimHeads === 'function' ? dimHeads() : ''}<th>${esc(tr('البيان'))}</th><th></th></tr></thead><tbody id="jl">${(j && j.lines.length ? j.lines : [{}, {}]).map(row).join('')}</tbody><tfoot><tr><td>${esc(tr('الإجمالي'))}</td><td class="num" id="jtd">0.00</td><td class="num" id="jtc">0.00</td>${co ? '<td></td>' : ''}${bo ? '<td></td>' : ''}<td></td><td></td></tr><tr><td>الفرق</td><td colspan="${co ? 3 : 2}" class="num" id="jd">0.00</td><td></td><td></td></tr></tfoot></table></div><button type="button" class="btn sm" id="ja" style="margin-top:8px">+ سطر</button>${can('je') ? ` <button type="button" class="btn sm" id="jsv" style="margin-top:8px">${esc(tr('حفظ كمسودة'))}</button>` : ''}`, {
wide: true, ok: 'ترحيل', onOk: async f => {
const lines = read().filter(l => l.a && (l.d || l.c));

const badAt = $$('#jl tr', d).findIndex(tr => ['[data-d]', '[data-c]'].some(k => { const x = $(k, tr); return x.validity.badInput || +x.value < 0 || r2(x.value) !== +(+x.value).toFixed(6); }));
if (badAt >= 0) throw new Error(tr('مبلغ غير صحيح في السطر') + ' ' + (badAt + 1) + ': ' + tr('أرقام موجبة بهللتين على الأكثر'));
if (!f.date) throw new Error('حدد التاريخ');
if (jeOb && f.date < jeOb) throw new Error(tr('الأرصدة الافتتاحية بتاريخ') + ' ' + jeOb + '، ' + tr('وما قبلها داخل فيها: اختر تاريخا من ذلك اليوم فما بعده'));
if (f.date > today() && !confirm(tr('تاريخ القيد بعد اليوم') + ' (' + f.date + '). ' + tr('ترحيله بهذا التاريخ؟'))) throw new Error(tr('عدّل تاريخ القيد'));
if (lines.some(l => l.d && l.c)) throw new Error('السطر الواحد إما مدين أو دائن');
const dd = r2(lines.reduce((a, l) => a + l.d, 0)), cc = r2(lines.reduce((a, l) => a + l.c, 0));
if (lines.length < 2 || dd !== cc) throw new Error('القيد غير متوازن');
if (j) await db.rpc('jd_post', { p_id: j.id, p_date: f.date, p_memo: f.memo, p_lines: lines }); else await db.rpc('post_manual_journal', { p_company: S.cid, p_date: f.date, p_memo: f.memo, p_lines: lines }); toast('رُحّل القيد'); route();
}
});
if (j) { const trs = $$('#jl tr', d); j.lines.forEach((l, i) => { if (!trs[i]) return; $('[data-a]', trs[i]).value = l.a || ''; if ($('[data-cc]', trs[i])) $('[data-cc]', trs[i]).value = l.cc || ''; }); }

if ($('#jsv', d)) $('#jsv', d).onclick = () => busy($('#jsv', d), async () => { try { const f = formData($('#mform', d)), ls = read().filter(l => l.a || l.d || l.c);
if (!f.date) throw new Error(tr('حدد التاريخ')); if (!ls.length) throw new Error(tr('أدخل سطرا واحدا على الأقل'));
await db.rpc('jd_save', { p_company: S.cid, p_id: j ? j.id : null, p_doc: { date: f.date, memo: (f.memo || '').trim().length > 2 ? f.memo : tr('مسودة قيد'), lines: ls, open: true }, p_submit: false }); d.close(); toast(tr('حُفظت المسودة')); route(); } catch (e) { showErr($('#merr', d), e); } });
$('#ja', d).onclick = () => $('#jl', d).insertAdjacentHTML('beforeend', row());
$('#jl', d).addEventListener('click', ev => { const x = ev.target.closest('[data-jx]'); if (!x) return; if ($$('#jl tr', d).length > 2) { x.closest('tr').remove(); $('#jl', d).dispatchEvent(new Event('input')); } else toast(tr('القيد يحتاج سطرين على الأقل')); });
$('#jl', d).addEventListener('input', () => { let td = 0, tc = 0; $$('#jl tr', d).forEach(tr => { td += +$('[data-d]', tr).value || 0; tc += +$('[data-c]', tr).value || 0; }); $('#jtd', d).textContent = money(td); $('#jtc', d).textContent = money(tc); $('#jd', d).textContent = money(Math.abs(td - tc)); $('#jd', d).className = 'num ' + (Math.abs(td - tc) < 0.005 ? 'ok' : 'bad'); });
if (j) $('#jl', d).dispatchEvent(new Event('input'));
}
VIEWS['#/coa'] = async page => {
cache.acc = null; const acc = await accounts();
const tb = can('reports') || can('ledger') ? await db.rpc('trial_balance', { p_company: S.cid, p_as_of: today() }).catch(() => null) : null;
const bal = {}; if (tb) { tb.forEach(r => bal[r.code] = n0(r.debit) - n0(r.credit));
const kids = {}; acc.forEach(a => { if (a.parent_code) (kids[a.parent_code] = kids[a.parent_code] || []).push(a.code); });
const sum = c => (bal[c] || 0) + (kids[c] || []).reduce((t, x) => t + sum(x), 0); acc.filter(a => a.is_header).forEach(a => bal[a.code] = sum(a.code)); }

const balOf = a => bal[a.code] == null ? null : (['asset', 'exp'].includes(a.type) ? 1 : -1) * bal[a.code];
const under = {}; acc.forEach(a => { let p = a.parent_code; const up = []; while (p) { up.push(p); const x = acc.find(y => y.code === p); p = x && x.parent_code; } under[a.code] = up; });
page.innerHTML = `<div class="head"><div><h1>دليل الحسابات</h1></div>${can('coa') ? '<button class="btn pri" id="na">حساب جديد</button>' : ''}</div>
    <div class="row" style="gap:8px;margin-bottom:10px;flex-wrap:wrap"><input id="coaq" type="search" aria-label="${esc(tr('بحث'))}" placeholder="${esc(tr('ابحث برقم الحساب أو اسمه'))}" style="max-width:320px"><select id="coat" style="width:auto"><option value="">${esc(tr('كل الأنواع'))}</option>${[['asset', 'أصول'], ['liab', 'خصوم'], ['equity', 'حقوق ملكية'], ['rev', 'إيرادات'], ['exp', 'مصروفات']].map(([k, t]) => opt(k, tr(t))).join('')}</select></div>
    ${tbl([{ t: 'الرمز', h: a => `<span class="num">${esc(a.code)}</span>` }, { t: 'الحساب', h: a => a.is_header ? `<button type="button" class="btn sm" data-tg="${esc(a.code)}" aria-expanded="true" aria-label="${esc(tr('طي الفرع'))}">▾</button> <b>${esc(uN(a.name))}</b>` : '&nbsp;&nbsp;&nbsp;'.repeat(Math.max(1, under[a.code].length)) + esc(uN(a.name)) },
...(tb ? [{ t: 'الرصيد الحالي', r: 1, h: a => balOf(a) == null ? '—' : a.is_header ? `<b>${money(balOf(a))}</b>` : money(balOf(a)) }] : []), { t: 'النوع', h: a => ({ asset: 'أصول', liab: 'خصوم', equity: 'حقوق ملكية', rev: 'إيرادات', exp: 'مصروفات' })[a.type] },
{ t: 'الخصائص', h: a => [a.control && 'رقابة', a.no_manual && 'بلا قيد يدوي', a.inactive && 'موقوف'].filter(Boolean).map(t => `<span class="badge ${t === 'موقوف' ? 'bad' : ''}">${esc(tr(t))}</span>`).join(' ') + (a.currency ? ` <span class="badge info num">${esc(a.currency)}</span>` : '') + (a.fs_line ? ` <span class="badge" title="${esc(tr('بند القوائم المالية'))}" dir="ltr">${esc(a.fs_line)}</span>` : '') },
...(can('coa') ? [{ t: '', h: a => `<button type="button" class="btn sm" data-am="${esc(a.code)}">${esc(tr('إعدادات'))}</button>` }] : [])], acc, { onRow: can('ledger'), page: false })}`;
$$('[data-am]', page).forEach(b => b.onclick = ev => { ev.stopPropagation(); acctMeta(acc.find(a => a.code === b.dataset.am)); });
if (can('ledger')) bindRows(page, acc, a => { if (!a.is_header) location.hash = '#/reports?r=ledger&code=' + a.code; });
const coaF = () => { const q = $('#coaq', page).value.trim().toLowerCase(), t = $('#coat', page).value;
$$('tbody tr', page).forEach((tr, i) => { const a = acc[i]; if (!a) return; tr.style.display = arHit([a.code, a.name, a.name_en], q) && (!t || a.type === t) ? '' : 'none'; }); };
$('#coaq', page).oninput = coaF; $('#coat', page).onchange = coaF;
const folded = new Set(); $$('[data-tg]', page).forEach(b => b.onclick = ev => { ev.stopPropagation(); const c = b.dataset.tg; folded.has(c) ? folded.delete(c) : folded.add(c);
b.textContent = folded.has(c) ? '◂' : '▾'; b.setAttribute('aria-expanded', !folded.has(c));
$$('tbody tr', page).forEach((tr, i) => { const x = acc[i]; if (x) tr.hidden = under[x.code].some(p => folded.has(p)); }); });
if ($('#na', page)) $('#na', page).onclick = () => acctAdd(acc);
};
async function depNote(to) {
if (!S.cid || !modOn('finance') || !to) return '';
const on = await db.rpc('dep_month_open', { p_company: S.cid, p_to: to }).catch(() => false);
return on ? `<div class="note small" data-depnote style="margin:8px 0">${esc(tr('إهلاك هذا الشهر يُرحَّل عند إقفاله، فلا يظهر في أرقام الشهر الجاري بعد'))}</div>` : '';
}
VIEWS['#/reports'] = async (page, arg, q) => {


const brs0 = await branchesList();
{ const r0 = q.get('r'), x = new URLSearchParams(); ['from', 'to'].forEach(k => q.get(k) && x.set(k, q.get(k)));
if (r0 === 'vat' && can('vat')) { location.replace('#/tax?t=vat' + (x.toString() ? '&' + x : '')); return; }
if ((r0 === 'is' || r0 === 'bs') && !brs0.length && (can('reports') || can('coa'))) { location.replace('#/fs' + (x.toString() ? '?' + x : '')); return; } }
const tabs = [['tb', 'ميزان المراجعة', 'reports'], ...(brs0.length ? [['is', 'قائمة الدخل حسب الفرع', 'reports'], ['bs', 'المركز المالي حسب الفرع', 'reports']] : []), ['cf', 'التدفقات النقدية (الطريقة المباشرة)', 'reports'], ['ar', 'أعمار الذمم المدينة', 'sales'], ['ap', 'أعمار الذمم الدائنة', 'purch'], ['ledger', 'دفتر الأستاذ', 'ledger']].filter(t => can(t[2]));
if (!tabs.length) { page.innerHTML = can('vat') ? `<div class="note"><a href="#/tax?t=vat">${esc(tr('إقرار ضريبة القيمة المضافة في مركز الضرائب'))}</a></div>` : '<div class="note">لا تملك صلاحية التقارير.</div>'; return; }
const r = tabs.some(t => t[0] === q.get('r')) ? q.get('r') : tabs[0][0];


const denied = q.get('r') && q.get('r') !== r;
const to = q.get('to') || today(), from = q.get('from') || fyStart(to);
const [acc, brs, bsc] = await Promise.all([accounts(), branchesList(), brScope()]);
const ranged = ['tb', 'is', 'cf', 'vat', 'ledger'].includes(r), ccs = ['tb', 'ledger'].includes(r) ? ccTree(await ccList()) : [], dims = r === 'ledger' && typeof dimsLoad === 'function' ? await dimsLoad().catch(() => []) || [] : [];

const NIL = '00000000-0000-0000-0000-000000000000', brPick = ['tb', 'is', 'bs', 'ledger'].includes(r) && !bsc.limited && brs.length > 0, brq = brPick && q.get('br') || null;
const brSel = brPick ? `<select name="br" style="width:auto" aria-label="${esc(tr('الفرع'))}"><option value="">${esc(tr('كل الفروع'))}</option>${brs.map(b => opt(b.id, b.code + ' · ' + brName(b), brq)).join('')}${opt(NIL, tr('بلا فرع'), brq)}</select>` : '';
page.innerHTML = `<div class="head"><div><h1>التقارير</h1></div></div>${denied ? `<div class="note bad">${esc(tr('لا تملك صلاحية هذا التقرير. يمنحها مالك المنشأة أو المدير المالي.'))}</div>` : ''}<div class="seg" style="margin-bottom:14px;flex-wrap:wrap">${tabs.map(t => `<a href="#/reports?r=${t[0]}" class="${t[0] === r ? 'on' : ''}">${t[1]}</a>`).join('')}${can('reports') || can('coa') ? `<a href="#/fs">${esc(tr('القوائم المالية'))} ›</a>` : ''}${can('vat') ? `<a href="#/tax?t=vat">${esc(tr('إقرار الضريبة'))} ›</a>` : ''}</div>
    <form id="rf" class="row card" style="padding:12px">${r === 'ledger' ? `<select name="code" style="width:auto;max-width:260px" aria-label="${esc(tr('الحساب'))}"><option value="all"${q.get('code') === 'all' ? ' selected' : ''}>${esc(tr('كل الحسابات (أستاذ عام)'))}</option>${acc.map(a => opt(a.code, (a.is_header ? '▸ ' : '') + a.code + ' · ' + uN(a.name), q.get('code') || '1120')).join('')}</select>` : ''}
      ${ccs.length ? `<select name="cc" style="width:auto" aria-label="${esc(tr('مركز التكلفة'))}"><option value="">${esc(tr('كل مراكز التكلفة'))}</option>${ccs.map(c => opt(c.id, '— '.repeat(c._d) + ccName(c), q.get('cc'))).join('')}</select>` : ''}
      ${dims.length ? `<select name="dv" style="width:auto;max-width:200px" aria-label="${esc(tr('البعد التحليلي'))}"><option value="">${esc(tr('كل الأبعاد'))}</option>${dims.map(d => `<optgroup label="${esc(d.name)}">${(d.values || []).map(v => opt(d.slot + ':' + v.id, v.code + ' · ' + uN(v.name), q.get('dv'))).join('')}</optgroup>`).join('')}</select>` : ''}
      ${r === 'tb' ? `<select name="lv" style="width:auto" aria-label="${esc(tr('مستوى الحسابات'))}"><option value="">${esc(tr('كل الحسابات'))}</option>${[1, 2, 3, 4, 5, 6].map(n => opt(n, tr('المستوى') + ' ' + n, q.get('lv'))).join('')}</select>` : ''}
      ${r === 'ar' || r === 'ap' ? `<select name="g" style="width:auto" aria-label="${esc(tr('تجميع حسب'))}">${[['party', r === 'ar' ? 'حسب العميل' : 'حسب المورد'], ...(r === 'ar' ? [['rep', 'حسب المندوب']] : []), ['branch', 'حسب الفرع']].map(([k, t]) => opt(k, tr(t), q.get('g'))).join('')}</select>` : ''}
      ${ranged ? `<label style="margin:0">من</label><input type="date" name="from" value="${from}" style="width:auto">` : ''}<label style="margin:0">${ranged ? 'إلى' : 'حتى تاريخ'}</label><input type="date" name="to" value="${to}" style="width:auto">${brSel}<button class="btn">عرض</button><button type="button" class="btn" id="rxls">Excel</button><button type="button" class="btn" id="rprint">طباعة</button></form><div id="rb">جار التحميل…</div>`;
let ledg = null;
$('#rxls', page).onclick = async () => { if (ledg) await busy($('#rxls', page), async () => { await ledg.loadAll(); }); tablesXlsx($('#rb', page), tabs.find(t => t[0] === r)[1] + ' ' + to); };
$('#rprint', page).onclick = async () => { if (ledg) await ledg.loadAll(); printBlock($('#rb', page), tabs.find(t => t[0] === r)[1] + (ranged ? ' من ' + from + ' إلى ' + to : ' حتى ' + to) + (r === 'ledger' ? ' · ' + ($('select[name=code] option:checked', page) || {}).textContent : '') + (brq ? ' · ' + (brq === NIL ? tr('بلا فرع') : brName(brs.find(b => b.id === brq))) : '')); };
$('#rf', page).onsubmit = e => { e.preventDefault(); const f = formData(e.target); Object.keys(f).forEach(k => { if (f[k] === '') delete f[k]; }); location.hash = '#/reports?' + qs(Object.assign({ r }, f)); };
const rb = $('#rb', page);
if (bsc.limited) rb.insertAdjacentHTML('beforebegin', `<div class="note small">${esc(tr('تظهر أرقام فروعك فقط'))}</div>`);
if (r === 'tb') await rpTrial(rb, { from, to, br: brq, cc: q.get('cc'), lv: q.get('lv') });
if (r === 'is') { const ord = { revenue: 0, cogs: 1, expense: 2, net_profit: 9 }, rows = (await db.rpc('income_statement', { p_company: S.cid, p_from: from, p_to: to, p_branch: brq })).map((x, i) => [x, i]).sort((a, b) => ((ord[a[0].section] ?? 5) - (ord[b[0].section] ?? 5)) || a[1] - b[1]).map(x => x[0]); const sec = { revenue: 'الإيرادات', cogs: 'تكلفة المبيعات', expense: 'المصروفات', net_profit: '' };
rb.innerHTML = tbl([{ t: 'القسم', h: x => esc(sec[x.section]) }, { t: 'الحساب', h: x => x.section === 'net_profit' ? '<b>' + esc(uN(x.name)) + '</b>' : esc(uN(x.name)) }, { t: 'المبلغ', r: 1, h: x => x.section === 'net_profit' ? `<b class="${n0(x.amount) < 0 ? 'bad' : 'ok'}">${money(x.amount)}</b>` : money(x.amount) }], rows, { empty: 'لا توجد حركات' }); }
if (r === 'bs') { const rows = await db.rpc('balance_sheet', { p_company: S.cid, p_as_of: to, p_branch: brq }); const sec = { asset: 'الأصول', liab: 'الخصوم', equity: 'حقوق الملكية' }; const tot = k => rows.filter(x => x.section === k).reduce((a, x) => a + n0(x.amount), 0);
rb.innerHTML = tbl([{ t: 'القسم', h: x => esc(sec[x.section]) }, { t: 'الحساب', h: x => esc((x.code ? x.code + ' · ' : '') + uN(x.name)) }, { t: 'المبلغ', r: 1, h: x => money(x.amount) }], rows, { empty: 'لا توجد أرصدة' }) + `<p>الأصول <b class="num">${money(tot('asset'))}</b> · الخصوم وحقوق الملكية <b class="num">${money(tot('liab') + tot('equity'))}</b> ${Math.abs(tot('asset') - tot('liab') - tot('equity')) < 0.01 ? '<span class="badge ok">متوازن</span>' : '<span class="badge bad">غير متوازن</span>'}</p>`; }
if (['tb', 'is', 'bs'].includes(r)) rb.insertAdjacentHTML('afterbegin', await depNote(to));
if (r === 'cf') { const rows = await db.rpc('cash_flow', { p_company: S.cid, p_from: from, p_to: to }); const sec = { '1operating': 'الأنشطة التشغيلية', '2investing': 'الأنشطة الاستثمارية', '3financing': 'الأنشطة التمويلية' };
const g = k => rows.filter(x => x.section === k), tot = k => g(k).reduce((a, x) => a + n0(x.amount), 0), op = rows.find(x => x.section === '0open'), cl = rows.find(x => x.section === '9close');
const net = tot('1operating') + tot('2investing') + tot('3financing');
rb.innerHTML = `<div class="tw"><table><tbody><tr><td><b>${esc(tr('النقدية أول الفترة'))}</b></td><td class="r num"><b>${money(op ? op.amount : 0)}</b></td></tr>
      ${Object.keys(sec).map(k => `<tr><th colspan="2" style="text-align:start">${esc(tr(sec[k]))}</th></tr>${g(k).map(x => `<tr><td style="padding-inline-start:24px">${esc(tr(x.line))}</td><td class="r num">${money(x.amount)}</td></tr>`).join('') || `<tr><td class="muted" style="padding-inline-start:24px">—</td><td></td></tr>`}
        <tr><td><i>${esc(tr('صافي'))} ${esc(tr(sec[k]))}</i></td><td class="r num"><i class="${tot(k) < 0 ? 'bad' : ''}">${money(tot(k))}</i></td></tr>`).join('')}
      <tr><td><b>${esc(tr('صافي التغير في النقدية'))}</b></td><td class="r num"><b class="${net < 0 ? 'bad' : 'ok'}">${money(net)}</b></td></tr></tbody>
      <tfoot><tr><td>${esc(tr('النقدية آخر الفترة'))}</td><td class="r num">${money(cl ? cl.amount : 0)}</td></tr></tfoot></table></div>
      <p class="muted small">${esc(tr('الطريقة المباشرة: كل حركة على حسابات النقد والبنوك (1100) مصنفة حسب الحساب المقابل.'))}</p>`; }
if (r === 'vat') { const [v] = await db.rpc('vat_summary', { p_company: S.cid, p_from: from, p_to: to }); const row = (t, a, bx) => `<tr${bx ? ` data-vb="${bx}" style="cursor:pointer" title="${esc(tr('عرض المستندات'))}"` : ''}><td>${t}${bx ? ' <span class="small muted">›</span>' : ''}</td><td class="r num">${money(a)}</td></tr>`;
rb.innerHTML = `<div class="tw"><table><tbody>${row('المبيعات الخاضعة للنسبة الأساسية (صافي المرتجعات)', v.sales_taxable, 'sales')}${row('المبيعات الصفرية', v.sales_zero, 'sales_zero')}${row('ضريبة المخرجات', v.output_vat, 'sales')}${row('المشتريات الخاضعة للنسبة الأساسية', v.purchases_taxable, 'purch')}${row('المشتريات الصفرية', v.purchases_zero, 'purch_zero')}${row('ضريبة المدخلات', v.input_vat, 'purch')}</tbody><tfoot><tr><td>صافي الضريبة ${n0(v.net_vat) >= 0 ? 'المستحقة' : 'القابلة للاسترداد'}</td><td class="r num">${money(Math.abs(v.net_vat))}</td></tr></tfoot></table></div><p class="muted small">ملخص استرشادي لتعبئة الإقرار في بوابة هيئة الزكاة والضريبة والجمارك. اضغط أي رقم لعرض فواتيره.</p>`;
$$('[data-vb]', rb).forEach(t => t.onclick = () => vatDocs(from, to, t.dataset.vb));
if (typeof VR_ROWS !== 'undefined' && can('vat')) rb.insertAdjacentHTML('afterbegin', `<div class="note small"><a href="#/tax?t=vat&from=${from}&to=${to}">${esc(tr('الإقرار ببنود الهيئة كاملة في مركز الضرائب'))}</a></div>`); }   
if (r === 'ar' || r === 'ap') await rpAging(rb, r === 'ar' ? 'sales' : 'purchase', to, q.get('g') || 'party');
if (r === 'ledger') { const code = q.get('code') || '1120', dv = (q.get('dv') || '').split(':');
ledg = await rpLedger(rb, Object.assign({ from, to, codes: code === 'all' ? [] : [code], cc: q.get('cc') || null, br: brq }, dv[1] ? { slot: +dv[0], val: dv[1] } : {})); }
};
VIEWS['#/customer'] = async (page, id) => {
const r = await db.rpc('customer_360', { p_company: S.cid, p_party: id }), p = r.party, ag = r.aging;
const kpi = (t, v, cls = '', s = '') => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num ${cls}">${v}</div>${s ? `<div class="muted small">${s}</div>` : ''}</div>`;
const OST = { open: 'مفتوح', accepted: 'مقبول' };
page.innerHTML = `<div class="head"><div><a href="#/parties/customer" class="small back">${esc(tr('العملاء'))}</a><h1 data-nt>${esc((LANG === 'en' && p.name_en) || p.name)}${p.active === false ? ` <span class="badge">${esc(tr('موقوف'))}</span>` : ''}${p.sister ? ` <span class="badge info">${esc(tr('شركة شقيقة'))}</span>` : ''}</h1>
      <div class="muted small">${[p.vat_no && tr('الرقم الضريبي') + ' ' + p.vat_no, p.cr_no && tr('السجل التجاري') + ' ' + p.cr_no, p.phone, p.email, p.city].filter(Boolean).map(esc).join(' · ')}</div>
      <div class="small" style="margin-top:4px">${esc(tr('المندوب'))}: ${p.rep ? `<a href="#/rep/${p.rep.id}" data-nt>${esc(p.rep.name)}</a>` : '—'}${p.terms_days ? ` · ${esc(tr('مدة السداد'))} ${esc(arCount(p.terms_days, 'يوم'))}` : ''}${p.credit_limit != null ? ` · ${esc(tr('حد الائتمان'))} ${money(p.credit_limit)}` : ''}</div></div>
      <div class="row" style="gap:6px;flex-wrap:wrap"><a class="btn" href="#/statement/${p.id}">${esc(tr('كشف حساب'))}</a>${can('sales') ? `<a class="btn pri" href="#/sales/new">${esc(tr('فاتورة جديدة'))}</a>` : ''}</div></div>
    <div class="grid" style="margin-bottom:14px">${kpi('الرصيد المستحق', money(r.open), n0(r.open) ? '' : 'ok')}${kpi('المتأخر', money(r.overdue), n0(r.overdue) ? 'bad' : 'ok')}
      ${kpi('مبيعات هذه السنة', money(r.sales_ytd), '', `${esc(tr('كل الفترة'))} ${money(r.sales_all)}`)}${kpi('الفواتير', String(r.invoices_n), '', r.last_sale ? `${esc(tr('آخر فاتورة'))} ${fdate(r.last_sale)}` : '')}
      ${kpi('متوسط أيام السداد', r.pay_days == null ? '—' : String(r.pay_days), r.pay_days != null && p.terms_days && r.pay_days > p.terms_days ? 'bad' : '', p.terms_days ? `${esc(tr('المتفق عليه'))} <span class="num">${p.terms_days}</span>` : '')}
      ${kpi('المرتجعات', money(r.returns))}</div>
    <div class="grid" style="grid-template-columns:repeat(auto-fit,minmax(min(320px,100%),1fr))">
      <div class="card"><h2>${esc(tr('المبيعات آخر 12 شهرا'))}</h2>${barChart(r.trend.map(x => ({ label: x.month.slice(5), values: [Math.max(0, n0(x.sales))] })), [{ name: tr('المبيعات'), color: AN_C[0] }], { fmt: x => money(x) })}</div>
      <div class="card"><h2>${esc(tr('أعمار الديون'))}</h2>${hbars([[tr('غير مستحق بعد'), ag.current], [tr('متأخر حتى 30 يوما'), ag.d30], [tr('31 إلى 60 يوما'), ag.d60], [tr('61 إلى 90 يوما'), ag.d90], [tr('أكثر من 90 يوما'), ag.over90]].map(([l, v]) => ({ label: l, v: n0(v) })), x => money(x))}</div></div>
    <div class="grid" style="grid-template-columns:repeat(auto-fit,minmax(min(340px,100%),1fr))">
      <div class="card"><h2>${esc(tr('آخر الفواتير'))}</h2>${tbl([{ t: 'الرقم', h: x => `<a class="num" href="#/sales/${x.id}">${esc(x.no)}</a>${x.doc_type === 'debit' ? ` <span class="badge">${esc(tr('إشعار مدين'))}</span>` : ''}` }, { t: 'التاريخ', h: x => fdate(x.date) },
{ t: 'الإجمالي', r: 1, h: x => money(x.total) }, { t: 'المتبقي', r: 1, h: x => n0(x.rem) ? `<span class="${x.due_date < today() ? 'bad' : ''}">${money(x.rem)}</span>` : `<span class="badge ok">${esc(tr('مسدد'))}</span>` }], r.invoices, { empty: 'لا توجد فواتير' })}</div>
      <div class="card"><h2>${esc(tr('آخر سندات القبض'))}</h2>${tbl([{ t: 'الرقم', h: x => `<span class="num">${esc(x.no)}</span>` }, { t: 'التاريخ', h: x => fdate(x.date) }, { t: 'مقابل', h: x => `<span class="num">${esc(x.inv_no || '—')}</span>` },
{ t: 'المبلغ', r: 1, h: x => money(x.amount) }], r.payments, { empty: 'لا توجد سندات' })}</div></div>
    <div class="grid" style="grid-template-columns:repeat(auto-fit,minmax(min(340px,100%),1fr))">
      <div class="card"><h2>${esc(tr('عروض الأسعار وأوامر البيع المفتوحة'))}</h2>${tbl([{ t: 'الرقم', h: x => `<a class="num" href="#/${x.kind === 'quote' ? 'quotes' : 'orders'}/${x.id}">${esc(x.no)}</a>` }, { t: 'النوع', h: x => esc(tr(x.kind === 'quote' ? 'عرض سعر' : 'أمر بيع')) },
{ t: 'التاريخ', h: x => fdate(x.date) }, { t: 'الحالة', h: x => esc(tr(OST[x.status] || x.status)) }, { t: 'الإجمالي', r: 1, h: x => money(x.total) }], r.orders, { empty: 'لا يوجد' })}</div>
      <div class="card"><h2>${esc(tr('الفرص المفتوحة'))}</h2>${tbl([{ t: 'الفرصة', h: x => `<span class="num">${esc(x.no)}</span> <span data-nt>${esc(x.title)}</span>` }, { t: 'المرحلة', h: x => typeof crmBadge === 'function' ? crmBadge(x.stage) : esc(x.stage) },
{ t: 'القيمة', r: 1, h: x => x.value != null ? money(x.value) : '—' }], r.leads, { empty: 'لا توجد فرص مفتوحة' })}<p class="muted small">${esc(tr('فرص مكسوبة'))}: <b class="num">${r.won}</b></p></div></div>
    <div class="grid" style="grid-template-columns:repeat(auto-fit,minmax(min(340px,100%),1fr))">
      <div class="card"><h2>${esc(tr('العقود القائمة'))}</h2>${tbl([{ t: 'العقد', h: x => `<span class="num">${esc(x.no || '')}</span> <span data-nt>${esc(x.title)}</span>` }, { t: 'ينتهي', h: x => x.end_date ? fdate(x.end_date) : '—' },
{ t: 'القيمة', r: 1, h: x => x.value != null ? money(x.value) : '—' }], r.agreements, { empty: 'لا توجد عقود قائمة' })}</div>
      <div class="card"><h2>${esc(tr('شيكات لم تُحصّل'))}</h2>${tbl([{ t: 'رقم الشيك', h: x => `<span class="num">${esc(x.no)}</span> <span class="small muted">${esc(x.bank || '')}</span>` }, { t: 'الاستحقاق', h: x => fdate(x.due_date) },
{ t: 'المبلغ', r: 1, h: x => money(x.amount) }], r.cheques, { empty: 'لا توجد' })}</div></div>`;
if (typeof accessNote === 'function') accessNote('report', { ref: 'customer:' + p.id, label: 'ملف العميل' });
relPartyBadge($('.head h1', page), p.id);   
};
VIEWS['#/supplier'] = async (page, id) => {
const r = await db.rpc('supplier_360', { p_company: S.cid, p_party: id }), p = r.party, ag = r.aging, sc = r.score || {};
const kpi = (t, v, cls = '', s = '') => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num ${cls}">${v}</div>${s ? `<div class="muted small">${s}</div>` : ''}</div>`, G = w => `<div class="grid" style="grid-template-columns:repeat(auto-fit,minmax(min(${w}px,100%),1fr))">`;
page.innerHTML = `<div class="head"><div><a href="#/parties/supplier" class="small back">${esc(tr('الموردون'))}</a><h1 data-nt>${esc((LANG === 'en' && p.name_en) || p.name)}${p.active === false ? ` <span class="badge">${esc(tr('موقوف'))}</span>` : ''}${p.sister ? ` <span class="badge info">${esc(tr('شركة شقيقة'))}</span>` : ''}</h1>
      <div class="muted small">${[p.vat_no && tr('الرقم الضريبي') + ' ' + p.vat_no, p.cr_no && tr('السجل التجاري') + ' ' + p.cr_no, p.contact, p.phone, p.email, p.city].filter(Boolean).map(esc).join(' · ')}</div>
      ${p.terms_days ? `<div class="small" style="margin-top:4px">${esc(tr('مدة السداد'))} ${esc(arCount(p.terms_days, 'يوم'))}</div>` : ''}</div>
      <div class="row" style="gap:6px;flex-wrap:wrap"><a class="btn" href="#/statement/${p.id}">${esc(tr('كشف حساب'))}</a><button type="button" class="btn" id="spay">${esc(tr('سند صرف'))}</button><a class="btn pri" href="#/purchases/new">${esc(tr('فاتورة جديدة'))}</a></div></div>
    <div class="grid" style="margin-bottom:14px">${kpi('المستحق له', money(r.open), n0(r.open) ? '' : 'ok')}${kpi('المتأخر', money(r.overdue), n0(r.overdue) ? 'bad' : 'ok')}
      ${kpi('مشتريات هذه السنة', money(r.buy_ytd), '', `${esc(tr('كل الفترة'))} ${money(r.buy_all)}`)}${kpi('الفواتير', String(r.bills_n), '', r.last_bill ? `${esc(tr('آخر فاتورة'))} ${fdate(r.last_bill)}` : '')}
      ${kpi('متوسط أيام السداد', r.pay_days == null ? '—' : String(r.pay_days), '', p.terms_days ? `${esc(tr('المتفق عليه'))} <span class="num">${p.terms_days}</span>` : '')}${kpi('المرتجعات', money(r.returns))}
      ${kpi('التسليم في الموعد', sc.on_time == null ? '—' : sc.on_time + '%', sc.on_time != null && sc.on_time < 80 ? 'bad' : '', r.orders_late ? `${esc(tr('أوامر متأخرة الآن'))} <span class="num">${r.orders_late}</span>` : '')}${kpi('التقييم', sc.ratings ? '★ ' + sc.overall : '—', '', sc.ratings ? `${esc(tr('عدد التقييمات'))} <span class="num">${sc.ratings}</span>` : '')}</div>
    ${G(320)}<div class="card"><h2>${esc(tr('المشتريات آخر 12 شهرا'))}</h2>${barChart(r.trend.map(x => ({ label: x.month.slice(5), values: [Math.max(0, n0(x.v))] })), [{ name: tr('المشتريات'), color: AN_C[0] }], { fmt: x => money(x) })}</div>
      <div class="card"><h2>${esc(tr('أعمار المستحقات'))}</h2>${hbars([[tr('غير مستحق بعد'), ag.current], [tr('متأخر حتى 30 يوما'), ag.d30], [tr('31 إلى 60 يوما'), ag.d60], [tr('61 إلى 90 يوما'), ag.d90], [tr('أكثر من 90 يوما'), ag.over90]].map(([l, v]) => ({ label: l, v: n0(v) })), x => money(x))}</div></div>
    ${G(340)}<div class="card"><h2>${esc(tr('آخر الفواتير'))}</h2>${tbl([{ t: 'الرقم', h: x => `<a class="num" href="#/purchases/${x.id}">${esc(x.no)}</a>${x.supplier_ref ? `<div class="small muted num">${esc(x.supplier_ref)}</div>` : ''}` }, { t: 'التاريخ', h: x => fdate(x.date) },
{ t: 'الإجمالي', r: 1, h: x => money(x.total) }, { t: 'المتبقي', r: 1, h: x => n0(x.rem) ? `<span class="${x.due_date < today() ? 'bad' : ''}">${money(x.rem)}</span>` : `<span class="badge ok">${esc(tr('مسدد'))}</span>` }], r.bills, { empty: 'لا توجد فواتير' })}</div>
      <div class="card"><h2>${esc(tr('آخر سندات الصرف'))}</h2>${tbl([{ t: 'الرقم', h: x => `<span class="num">${esc(x.no)}</span>` }, { t: 'التاريخ', h: x => fdate(x.date) }, { t: 'مقابل', h: x => `<span class="num">${esc(x.bill_no || '—')}</span>` }, { t: 'المرجع', h: x => `<span class="num" dir="ltr" data-nt>${esc(x.ref_no || '—')}</span>` },
{ t: 'المبلغ', r: 1, h: x => money(x.amount) }], r.payments, { empty: 'لا توجد سندات' })}</div></div>
    ${G(340)}<div class="card"><h2>${esc(tr('أوامر الشراء المفتوحة'))}</h2>${tbl([{ t: 'الرقم', h: x => `<a class="num" href="#/porders/${x.id}">${esc(x.no)}</a>` }, { t: 'التاريخ', h: x => fdate(x.date) }, { t: 'التسليم المتوقع', h: x => x.expected_date ? `<span class="${x.expected_date < today() ? 'bad' : ''}">${fdate(x.expected_date)}</span>` : '—' },
{ t: 'الإجمالي', r: 1, h: x => money(x.total) }], r.orders, { empty: 'لا توجد أوامر مفتوحة' })}</div>
      <div class="card"><h2>${esc(tr('العقود القائمة'))}</h2>${tbl([{ t: 'العقد', h: x => `<span class="num">${esc(x.no || '')}</span> <span data-nt>${esc(x.title)}</span>` }, { t: 'ينتهي', h: x => x.end_date ? fdate(x.end_date) : '—' }, { t: 'القيمة', r: 1, h: x => x.value != null ? money(x.value) : '—' }], r.agreements, { empty: 'لا توجد عقود قائمة' })}</div>
      ${r.cheques.length ? `<div class="card"><h2>${esc(tr('شيكات لم تُصرف'))}</h2>${tbl([{ t: 'رقم الشيك', h: x => `<span class="num">${esc(x.no)}</span> <span class="small muted">${esc(x.bank || '')}</span>` }, { t: 'الاستحقاق', h: x => fdate(x.due_date) }, { t: 'المبلغ', r: 1, h: x => money(x.amount) }], r.cheques)}</div>` : ''}</div>`;
$('#spay', page).onclick = () => paymentForm({ dir: 'out', party: p.id }).catch(e => toast(e.message));
if (typeof accessNote === 'function') accessNote('report', { ref: 'supplier:' + p.id, label: 'ملف المورد' });
relPartyBadge($('.head h1', page), p.id);
const [row] = await db.get('parties', { id: 'eq.' + p.id }); if (row && page.isConnected && typeof supFile === 'function') supFile(page, row).catch(() => {});
};
const relPartyTag = p => p && p.related_party && govR() ? ` <a class="badge wait" href="#/gov?t=rpt" data-st title="${esc(p.related_relation || '')}">${esc(tr('طرف ذو علاقة'))}</a>` : '';
async function relPartyBadge(el, id) {
if (!el || !govR()) return;
const [r] = await db.get('parties', { id: 'eq.' + id, select: 'related_party,related_relation' }).catch(() => []);
if (r && r.related_party) el.insertAdjacentHTML('beforeend', relPartyTag(r));
}
