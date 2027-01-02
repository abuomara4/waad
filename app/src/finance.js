'use strict';
const C = () => ({ company_id: 'eq.' + S.cid });
async function accounts() { return cache.acc || (cache.acc = await db.get('accounts', Object.assign(C(), { order: 'code' }))); }
const cashAccounts = async () => (await accounts()).filter(a => a.parent_code === '1100' && !a.is_header);

/* ===== customers & suppliers ===== */
const SA_ADDR = [['bld_no', 'رقم المبنى', '4 أرقام', 'dir="auto" inputmode="numeric" maxlength="4"'], ['street', 'الشارع'], ['district', 'الحي'], ['city', 'المدينة'],
  ['postal_code', 'الرمز البريدي', '5 أرقام', 'dir="auto" inputmode="numeric" maxlength="5"'], ['add_no', 'الرقم الإضافي', '4 أرقام', 'dir="ltr" inputmode="numeric" maxlength="4"'],
  ['short_address', 'العنوان المختصر', 'RRRD2929', 'dir="ltr" maxlength="9" style="text-transform:uppercase"']];
const addrFields = (v, saudi = true) => SA_ADDR.map(([k, t, ph, at]) => field(t, inp(k, v && v[k], (at || '') + (ph && saudi ? ` placeholder="${esc(ph)}"` : '')))).join('');
const ibanBank = iban => { const i = String(iban || '').replace(/\s/g, '').toUpperCase(), b = /^SA\d{4}/.test(i) && typeof SA_BANKS !== 'undefined' && SA_BANKS[i.slice(4, 6)]; return b ? tr(b[1]) : ''; };
// national address as printed lines (ZATCA: building, street, district, city, postal code, additional no.)
const addrLine = o => o ? [o.bld_no && tr('مبنى') + ' ' + o.bld_no, o.street, o.district && (/^(حي|الحي)\s/.test(o.district.trim()) ? o.district.trim() : tr('حي') + ' ' + o.district), o.city, o.postal_code && tr('الرمز البريدي') + ' ' + o.postal_code, o.add_no && tr('الرقم الإضافي') + ' ' + o.add_no].filter(Boolean).join('، ') : '';
const PARTY_COLS = [   // key, label, the names other systems and people give the column (an exported file is read as it is)
  ['name', 'الاسم', 'name|الاسم|اسم العميل|اسم المورد|customer|supplier|company|display name|company name|customer name|supplier name|vendor|vendor name|client|client name|الاسم التجاري|اسم الشركة|اسم المنشأة|العميل|المورد|اسم الجهة|الجهة', true],
  ['name_en', 'الاسم بالإنجليزية', 'name_en|english name|name english|name (english)|الاسم الانجليزي|الاسم بالانجليزي'],
  ['vat_no', 'الرقم الضريبي', 'vat|vat no|vat number|الرقم الضريبي|trn|tax number|tax no|tax id|vat id|tax registration number|vat registration number|رقم التسجيل الضريبي|الرقم الضريبي للعميل|الرقم الضريبي للمورد'],
  ['cr_no', 'السجل التجاري', 'cr|cr no|commercial registration|السجل|cr number|commercial register|رقم السجل التجاري|السجل التجاري'],
  ['phone', 'الجوال', 'phone|mobile|الجوال|الهاتف|mobile no|mobile number|phone number|tel|telephone|work phone|رقم الجوال|رقم الهاتف|جوال|هاتف|رقم التواصل|واتساب|whatsapp'],
  ['email', 'البريد الإلكتروني', 'email|e-mail|البريد|email address|mail|الايميل|البريد الالكتروني'], ['contact_name', 'الشخص المسؤول', 'contact|contact person|المسؤول|contact name|primary contact|اسم المسؤول|المسؤول عن الحساب'],
  ['country', 'رمز الدولة', 'country|الدولة|country code|البلد'], ['city', 'المدينة', 'city|المدينة|town|المدينه'], ['district', 'الحي', 'district|الحي|neighborhood|neighbourhood'], ['street', 'الشارع', 'street|الشارع|address|العنوان|address line 1'],
  ['bld_no', 'رقم المبنى', 'building|building no|رقم المبنى|building number'], ['postal_code', 'الرمز البريدي', 'postal code|zip|الرمز البريدي|postcode|zip code|الرمز'], ['add_no', 'الرقم الإضافي', 'additional no|الرقم الإضافي|additional number'],
  ['short_address', 'العنوان المختصر', 'short address|العنوان المختصر|national address short|العنوان الوطني المختصر'], ['terms_days', 'مدة السداد (يوم)', 'terms|payment terms|مدة السداد|payment term|credit days|due days|net|ايام السداد|شروط الدفع|مدة الائتمان'],
  ['credit_limit', 'حد الائتمان', 'credit limit|حد الائتمان|credit|max credit|الحد الائتماني|سقف الائتمان'], ['iban', 'الآيبان', 'iban|الايبان|iban number|bank account|رقم الايبان|الحساب البنكي'], ['note', 'ملاحظات', 'note|notes|ملاحظات|remarks|description|الوصف|ملاحظه']];
// a value as Waad keeps it: digits for VAT/CR, a Saudi mobile as 05…, «Net 30» → 30, «10,000.00 SAR» → 10000
function partyClean(k, v) {
  v = arDigits(String(v == null ? '' : v)).trim(); if (!v) return '';
  if (k === 'vat_no' || k === 'cr_no' || k === 'bld_no' || k === 'postal_code' || k === 'add_no') return v.replace(/\D/g, '');
  if (k === 'phone') { let d = v.replace(/[^\d+]/g, ''); if (/^(\+|00)?966\d{9}$/.test(d)) d = '0' + d.replace(/^(\+|00)?966/, ''); if (/^5\d{8}$/.test(d)) d = '0' + d; return d.replace(/^\+/, '00'); }
  if (k === 'email') return v.toLowerCase().replace(/\s+/g, '');
  if (k === 'terms_days') { const m = v.match(/\d+/); return m ? m[0] : v; }   // no number at all stays as it is, so the row shows its error
  if (k === 'credit_limit') { const n = v.replace(/[^\d.]/g, ''); return n || v; }
  if (k === 'iban') return v.replace(/\s+/g, '').toUpperCase();
  if (k === 'country') return /^(sa|ksa|saudi|saudi arabia|السعودية|المملكة العربية السعودية|المملكه العربيه السعوديه)$/i.test(v) ? '' : v.length === 2 ? v.toUpperCase() : v;
  return v.replace(/\s+/g, ' ');
}
VIEWS['#/parties'] = async (page, kind) => {
  kind = kind === 'supplier' ? 'supplier' : 'customer';
  const cust = kind === 'customer', rows = await db.get('parties', Object.assign(C(), { kind: 'eq.' + kind, order: 'active.desc,name' }));
  const scm = {}; if (!cust && can('purch')) (await db.rpc('supplier_scorecard', { p_company: S.cid }).catch(() => [])).forEach(x => scm[x.party_id] = x);
  const reps = cust ? Object.values(await namesMap()).filter(e => !e.end_date || e.end_date >= today()) : [];   // the customer's sales rep (0143)
  const sis = S.company && S.company.group_id ? await db.rpc('group_sisters', { p_company: S.cid }).catch(() => []) : [];   // sister companies of the group (0142)
  const PLISTS = cust && (await db.rpc('my_price_can', { p_company: S.cid }).catch(() => null)) !== false ? await db.get('price_lists', { company_id: 'eq.' + S.cid, active: 'eq.true', order: 'name', select: 'id,name' }).catch(() => []) : [];   // price lists (0153)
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
        if (cust && 'buyer_type' in f) row.buyer_type = blank(f.buyer_type);   // 0360: consumer or trader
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
    if (p && !cust && typeof supRecords === 'function') { const b = document.createElement('button'); b.type = 'button'; b.className = 'btn sm'; b.id = 'psf'; b.textContent = tr('سجلات المورد'); $('.db', d).insertBefore(b, $('#merr', d)); b.onclick = () => { d.close(); supRecords(p).catch(e => toast(e.message)); }; }   // «زائدة» 2026-12-22
    if (p && typeof partyContacts === 'function') { const b = document.createElement('button'); b.type = 'button'; b.className = 'btn sm'; b.id = 'pcon'; b.textContent = tr('جهات الاتصال'); $('.db', d).insertBefore(b, $('#merr', d)); b.onclick = () => partyContacts(p).catch(e => toast(e.message)); }   // 0323
    if (p && cust && typeof custGroupDlg === 'function' && has('owner', 'admin', 'finance')) { const b = document.createElement('button'); b.type = 'button'; b.className = 'btn sm'; b.id = 'pgrp'; b.textContent = tr('مجموعة العميل'); $('.db', d).insertBefore(b, $('#merr', d)); b.onclick = () => custGroupDlg(p).catch(e => toast(e.message)); }   // 0323
    if (p && typeof partyAddresses === 'function') { const b = document.createElement('button'); b.type = 'button'; b.className = 'btn sm'; b.id = 'padr'; b.textContent = tr('العناوين والمواقع'); $('.db', d).insertBefore(b, $('#merr', d)); b.onclick = () => partyAddresses(p).catch(e => toast(e.message)); }   // 0308
    const ib = () => { $('#pibk', d).textContent = ibanBank($('#piban', d).value); }; if ($('#piban', d)) { $('#piban', d).oninput = ib; ib(); }   // 0288: a supplier's IBAN changes by request
  };
  $('#np', page).onclick = () => form(null); bindRows(page, rows, form);
  $('#pim', page).onclick = () => partyImport(kind, T);
  if (!cust && typeof cycleTabs === 'function') cycleTabs(page, '#/parties/supplier');   // «زائدة» 2026-12-22: the suppliers' scorecard and qualification as tabs
};
/* ===== customer / supplier statement ===== */
const ST_KIND = { opening_balance: 'رصيد أول المدة', opening: 'رصيد افتتاحي', invoice: 'فاتورة مبيعات', bill: 'فاتورة مشتريات', receipt: 'سند قبض', payment: 'سند صرف', credit_note: 'إشعار دائن', debit_note: 'إشعار مدين' };
VIEWS['#/statement'] = async (page, id, q) => {
  const [p] = /^[0-9a-f-]{36}$/i.test(id || '') ? await db.get('parties', { id: 'eq.' + id }) : [];   // opened without a record: say so, no request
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
  if (typeof custFile10 === 'function') custFile10(page, p).catch(() => {});   // 0323: contacts, group, sales mail
  if (typeof supFile === 'function') supFile(page, p).catch(() => {});   // 0288: the supplier's qualification, documents, bank account history
  if ($('#stportal', page)) $('#stportal', page).onclick = () => portalLinkDialog(p).catch(er => toast(er.message));
  $('#stf', page).onsubmit = e => { e.preventDefault(); const f = formData(e.target); location.hash = `#/statement/${id}?from=${f.from}&to=${f.to}`; };
  $('#stp', page).onclick = () => { const w = document.createElement('div');
    w.innerHTML = `<p><b>${esc(tr(cust ? 'العميل' : 'المورد'))}:</b> ${escN(p.name, p.name_en)}${p.vat_no ? ' · ' + esc(tr('الرقم الضريبي')) + ' <span class="num">' + esc(p.vat_no) + '</span>' : ''}${addrLine(p) ? '<br>' + esc(addrLine(p)) : ''}<br>
      <b>${esc(tr('الفترة'))}:</b> <span class="num">${esc(from)} · ${esc(to)}</span></p>` + $('#stb', page).innerHTML;
    printBlock(w, tr('كشف حساب') + ' · ' + p.name); };
  if ($('#stsend', page)) $('#stsend', page).onclick = () => sendDocDialog({ kind: 'statement', title: tr('كشف حساب'), no: from + ' – ' + to, party: p, total: null, printBtn: $('#stp', page) });   // 0303
};
function partyImport(kind, T) {
  const d = modal(tr('استيراد') + ' ' + tr(T[0]) + ' ' + tr('من Excel'), `<ol class="small" style="padding-inline-start:18px;margin-top:0"><li>${esc(tr('ارفع ملفك كما هو من أي نظام أو من القالب: يتعرف وعد على الأعمدة بأسمائها العربية والإنجليزية، وتقدر تعدّل المطابقة قبل الاستيراد.'))}</li>
    <li>${esc(tr('يُنظَّف الرقم الضريبي والجوال والمبالغ تلقائيا، ويُطابَق الاسم الموجود أو الرقم الضريبي الموجود فتُحدَّث بياناته من الخانات المعبأة فقط، والجديد يُضاف.'))}</li><li>${esc(tr('رمز الدولة فارغ = داخل المملكة.'))}</li></ol>
    <div class="row"><button type="button" class="btn" id="ptpl">${esc(tr('تنزيل القالب'))}</button><label class="btn pri" style="margin:0;color:var(--prim-ink)">${esc(tr('اختيار الملف'))}<input type="file" id="pimf" accept=".xlsx,.csv,text/csv" hidden></label></div><div id="pimp" style="margin-top:12px"></div>`, { wide: true });
  const cols = PARTY_COLS.filter(c => kind === 'customer' || c[0] !== 'credit_limit');
  $('#ptpl', d).onclick = () => { const a = document.createElement('a'); a.href = URL.createObjectURL(templateXlsx([cols.map(c => tr(c[1]) + (c[3] ? ' *' : ''))])); a.download = kind === 'customer' ? 'waad-customers.xlsx' : 'waad-suppliers.xlsx'; a.click(); };
  let raw = [], hrow = 0, map = {}, existing = [];
  const box = $('#pimp', d);
  // the header row: the one (in the first 15) whose cells name the most Waad columns; a title or empty rows above it are skipped
  const pickHeader = () => { let best = 0, bi = 0; raw.slice(0, 15).forEach((r, i) => { const n = Object.keys(mapHeadersBy(cols, r || [])).length; if (n > best) { best = n; bi = i; } }); hrow = bi; map = mapHeadersBy(cols, raw[hrow] || []); };
  const draw = () => {
    const hdr = raw[hrow] || [], body = raw.slice(hrow + 1).map((r, i) => ({ r, no: hrow + i + 2 })).filter(x => x.r && x.r.some(v => String(v == null ? '' : v).trim()));
    const byName = new Map(existing.map(p => [String(p.name).trim(), p])), byVat = new Map(existing.filter(p => p.vat_no).map(p => [p.vat_no, p]));
    let fixed = 0; const seen = {};
    const items = body.map(({ r, no }) => { const x = { _row: no }, errs = [];
      cols.forEach(([k]) => { if (map[k] != null) { const o = String(r[map[k]] == null ? '' : r[map[k]]).trim(), v = partyClean(k, o); if (v) { x[k] = v; if (v !== arDigits(o)) fixed++; } } });
      const nm = (x.name || '').replace(/\s+/g, ' '); x.name = nm;
      let how = 'new';
      const ex = byName.get(nm) || (x.vat_no && byVat.get(x.vat_no));
      if (ex) { how = ex.name === nm ? 'name' : 'vat'; x.name = ex.name; }
      if (nm.length < 3) errs.push(tr('الاسم مطلوب')); else if (seen[x.name]) errs.push(tr('الاسم مكرر في الملف')); seen[x.name] = 1;
      if (x.vat_no && !/^3\d{13}3$/.test(x.vat_no)) errs.push(tr('الرقم الضريبي 15 رقما يبدأ وينتهي بـ 3'));
      if (x.cr_no && !/^\d{10}$/.test(x.cr_no)) errs.push(tr('السجل التجاري 10 أرقام'));
      if (x.terms_days && !/^\d{1,3}$/.test(x.terms_days)) errs.push(tr('مدة السداد أرقام فقط'));
      if (x.credit_limit && !(+x.credit_limit >= 0)) errs.push(tr('حد الائتمان أرقام فقط'));
      if (x.email && !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(x.email)) errs.push(tr('البريد الإلكتروني غير صحيح'));
      return { x, errs, how }; });
    const bad = items.filter(i => i.errs.length), add = items.filter(i => !i.errs.length && i.how === 'new').length, upd = items.length - bad.length - add, byv = items.filter(i => i.how === 'vat').length;
    const opts = c => `<option value="">${esc(tr('تجاهل هذا العمود'))}</option>` + cols.map(([k, lab]) => `<option value="${k}"${map[k] === c ? ' selected' : ''}>${esc(tr(lab))}</option>`).join('');
    box.innerHTML = `<div class="card" style="padding:10px"><b>${esc(tr('مطابقة الأعمدة'))}</b> <span class="small muted">${esc(tr('صف العناوين'))}: <span class="num">${hrow + 1}</span></span>
        <div class="grid" style="grid-template-columns:repeat(auto-fill,minmax(min(220px,100%),1fr));gap:8px;margin-top:8px">${hdr.map((h, c) => String(h == null ? '' : h).trim() ? `<label class="small">${esc(String(h))}<select data-col="${c}">${opts(c)}</select></label>` : '').join('')}</div></div>
      ${!('name' in map) ? `<div class="err">${esc(tr('اختر العمود الذي فيه الاسم من القوائم أعلاه'))}</div>` : `
      <div class="${bad.length ? 'err' : 'note'}" style="margin-top:10px">${items.length} ${esc(tr('سطر في الملف'))} · ${esc(tr('جديد'))} <b class="num">${add}</b> · ${esc(tr('تحديث موجود'))} <b class="num">${upd}</b>${byv ? ` (${esc(tr('منها بالرقم الضريبي'))} <span class="num">${byv}</span>)` : ''}${fixed ? ` · ${esc(tr('قيم نُظّفت تلقائيا'))} <span class="num">${fixed}</span>` : ''}${bad.length ? ` · ${bad.length} ${esc(tr('سطر به أخطاء، صحّحها في الملف ثم ارفعه مجددا'))}` : ''}</div>
      ${tbl([{ t: 'السطر', h: i => i.x._row }, { t: 'الاسم', h: i => esc(uN(i.x.name) || '') }, { t: 'الرقم الضريبي', h: i => `<span class="num">${esc(i.x.vat_no || '')}</span>` }, { t: 'الجوال', h: i => `<span class="num" dir="ltr">${esc(i.x.phone || '')}</span>` },
        { t: 'الإجراء', h: i => i.errs.length ? `<span class="bad">${esc(i.errs.join('، '))}</span>` : i.how === 'new' ? `<span class="ok">${esc(tr('إضافة'))}</span>` : esc(tr(i.how === 'vat' ? 'تحديث (نفس الرقم الضريبي)' : 'تحديث')) }], (bad.length ? bad : items).slice(0, 300))}
      ${bad.length ? '' : `<div class="row" style="margin-top:12px"><button type="button" class="btn pri" id="pgo">${esc(tr('استيراد'))} ${items.length} ${esc(tr('سطر'))}</button></div><div id="pier"></div>`}`}`;
    $$('select[data-col]', box).forEach(sel => sel.onchange = () => { const c = +sel.dataset.col; Object.keys(map).forEach(k => { if (map[k] === c) delete map[k]; }); if (sel.value) map[sel.value] = c; draw(); });
    if ($('#pgo', d)) $('#pgo', d).onclick = async () => { try { await busy($('#pgo', d), async () => {
      const res = await db.rpc('import_parties', { p_company: S.cid, p_kind: kind, p_rows: items.map(i => i.x) }); d.close();
      toast(tr('أُضيف') + ' ' + res.added + ' · ' + tr('حُدّث') + ' ' + res.updated); route(); }); } catch (er) { showErr($('#pier', d), er); } };
  };
  $('#pimf', d).onchange = async ev => {
    const file = ev.target.files[0]; if (!file) return;
    try {
      const buf = await file.arrayBuffer();
      raw = (/\.csv$/i.test(file.name) ? readCsv(new TextDecoder().decode(buf)) : await readXlsx(buf)).map(r => r || []);
      if (!raw.some(r => r.some(v => String(v == null ? '' : v).trim()))) throw new Error('الملف فارغ');
      if (raw.length > 3016) throw new Error('الحد الأقصى 3000 سطر في الملف الواحد');
      existing = await db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.' + kind, select: 'name,vat_no' }).catch(() => []);
      pickHeader(); draw();
    } catch (er) { showErr(box, er); }
    ev.target.value = '';
  };
}

/* ===== items & stock ===== */
async function stockMap() {
  if (!can('stock')) return {};
  const mv = await db.get('stock_moves', Object.assign(C(), { select: 'item_id,qty,value' }));
  const m = {}; mv.forEach(x => { const s = m[x.item_id] || (m[x.item_id] = { qty: 0, value: 0 }); s.qty += n0(x.qty); s.value += n0(x.value); });
  Object.values(m).forEach(s => s.avg = s.qty > 0 ? s.value / s.qty : 0); return m;
}

/* ===== sales invoices & purchase bills (shared) ===== */
const DOCS = {
  sales: { t: 'المبيعات', one: 'فاتورة مبيعات', table: 'sales_invoices', lines: 'sales_invoice_lines', fk: 'invoice_id', party: 'customer', perm: 'sales', rpc: 'post_sales_invoice_sn', void: 'void_sales_invoice', payDir: 'in', payKey: 'invoice', cnKind: 'sales', cnT: 'إشعار دائن (مرتجع مبيعات)' },
  purchases: { t: 'المشتريات', one: 'فاتورة مشتريات', table: 'purchase_bills', lines: 'purchase_bill_lines', fk: 'bill_id', party: 'supplier', perm: 'purch', rpc: 'post_purchase_bill_wh', void: 'void_purchase_bill', payDir: 'out', payKey: 'bill', cnKind: 'purchase', cnT: 'إشعار مدين (مرتجع مشتريات)' },
};
async function paidMap(D, ids) {
  if (!ids.length) return {};
  const [pays, cns] = await Promise.all([db.get('payments', { [D.payKey + '_id']: 'in.(' + ids.join(',') + ')', select: 'direction,invoice_id,bill_id,amount' }), db.get('credit_notes', { doc_id: 'in.(' + ids.join(',') + ')', select: 'doc_id,total' })]);
  const m = {}; pays.forEach(p => m[p[D.payKey + '_id']] = (m[p[D.payKey + '_id']] || 0) + DOCP.signed(p)); cns.forEach(c => m[c.doc_id] = (m[c.doc_id] || 0) + n0(c.total)); return m;
}
// the list reads 300 at a time (review 2026-12-15: it stopped at 300 without saying so): «تحميل المزيد» reads the next 300, and
// the dates, the party and the state are filtered on the server, so an older invoice is always reachable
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
      // a full page means there may be older ones: say so and offer the next 300
      $('#dlm', page).innerHTML = docs.length % DOC_PAGE === 0 && docs.length ? `<span class="small muted">${esc(tr('تعرض القائمة آخر'))} <span class="num">${docs.length}</span> ${esc(tr('فاتورة حسب التاريخ'))}</span> <button type="button" class="btn sm" id="dlmb">${esc(tr('تحميل المزيد'))}</button>` : '';
      if ($('#dlmb', page)) $('#dlmb', page).onclick = () => busy($('#dlmb', page), async () => { const more = await read(docs.length), pm2 = await paidMap(D, more.filter(d => d.status === 'posted').map(d => d.id));
        docs = docs.concat(more); Object.assign(paid, pm2); draw(); if (more.length < DOC_PAGE) $('#dlm', page).innerHTML = ''; });
    };
    draw(); docDraftsBox(page, key, pm).catch(() => {});
    $('#dlf', page).onchange = e => go({ from: e.target.value }); $('#dlt', page).onchange = e => go({ to: e.target.value });
    $('#dlp', page).onchange = e => go({ party: e.target.value }); $('#dls', page).onchange = e => go({ st: e.target.value });
  };
}
// 0421: the drafts kept in the system, above the list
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

async function docForm(page, key, did) {
  const [dr] = /^[0-9a-f-]{36}$/.test(did || '') ? await db.get('doc_drafts', { id: 'eq.' + did, kind: 'eq.' + key }) : [];   // 0421: a draft kept in the system
  if (did && !dr) { toast(tr('المسودة غير موجودة: ربما رُحّلت أو حُذفت')); location.replace('#/' + key); return; }
  if (key === 'sales' && typeof salesSet === 'function') await salesSet().catch(() => null);   // 0310: the company's price decimals
  const D = DOCS[key]; if (key === 'sales') await scaleLoad();
  const [allParties, items, acc] = await Promise.all([db.get('parties', Object.assign(C(), { kind: 'eq.' + D.party, order: 'name' })), db.get('items', Object.assign(C(), { order: 'code' })), accounts()]);
  const parties = allParties.filter(p => p.active !== false), [units, stk] = await Promise.all([db.get('item_units', Object.assign(C(), { select: 'item_id,name,name_en,factor,barcode' })).catch(() => []),
    key === 'sales' && typeof stockLevels === 'function' ? stockLevels().catch(() => ({})) : {}]);
  const expAcc = acc.filter(a => !a.is_header && (a.type === 'exp' || a.type === 'asset') && !['1110', '1120', '1200', '1300', '1400'].includes(a.code) && a.parent_code !== '1100');
  if (!parties.length) { page.innerHTML = `<div class="note">أضف ${key === 'sales' ? 'عميلا' : 'موردا'} أولا. <a href="#/parties/${D.party}">${key === 'sales' ? 'العملاء' : 'الموردون'}</a></div>`; return; }
  const again = key === 'sales' && S.reissue; S.reissue = null;
  const lines = again && again.lines.length ? again.lines : [{}], whf = await whField(again ? again.warehouse : null, key === 'sales' ? 'يُصرف من مستودع' : 'يُستلم في مستودع'), ccf = await ccField(again ? again.cc : null), curs = await currencies();
  const fxf = curs.length ? field('العملة', `<select name="currency" id="dcur"><option value="">${esc(tr('ريال سعودي'))} (SAR)</option>${curs.map(c => opt(c.code, c.code + ' · ' + ((LANG === 'en' && c.name_en) || uN(c.name)))).join('')}</select>`) + `<div id="dfxw" hidden>${field('سعر الصرف (ريال للوحدة)', inp('fx_rate', '', 'type="number" step="0.000001" min="0.000001" id="dfx"'))}</div>` : '';
  page.innerHTML = `<div class="head"><div><a href="#/${key}" class="small back">${D.t}</a><h1>${D.one} جديدة</h1></div></div>${key === 'sales' ? noVatNote() : ''}<form id="df" class="card" novalidate>
    <div class="fg">${field(key === 'sales' ? 'العميل' : 'المورد', `<select name="party" id="dpt">${partyOpts(parties)}</select>`)}${field('التاريخ', `<input type="date" name="date" id="ddt" value="${today()}" max="${today()}">`)}${field('تاريخ الاستحقاق', `<input type="date" name="due" id="ddu" value="${today()}">`)}<div class="wide small muted" id="pcr"></div>${key === 'purchases' && vatReg() ? `<div class="wide" id="dft" hidden>${field('المورد من خارج المملكة: ما هذه الفاتورة؟', `<select name="treat"><option value="">${esc(tr('اختر'))}</option>${opt('rc', tr('خدمة: احتساب عكسي للضريبة'))}${opt('import', tr('بضاعة: ضريبتها في البيان الجمركي'))}${opt('domestic', tr('غير ذلك: تُعامل كفاتورة محلية'))}</select>`)}<div class="small muted">${esc(tr('خدمة من مورد غير مقيم تُحتسب ضريبتها عكسيا: مخرجات ومدخلات معا. راجع محاسبك إن لم تكن متأكدا.'))}</div></div>` : ''}
      ${key === 'purchases' ? field('رقم فاتورة المورد', inp('ref', '', 'dir="ltr"')) + field('ضريبة الفاتورة كما كتبها المورد (إن اختلفت بهللات)', inp('vt', '', 'type="number" min="0" step="0.01" id="dvt"')) : ''}${whf}${ccf}${fxf}${field('ملاحظات', inp('note'), 'wide')}</div>
    <div style="height:14px"></div><div class="tw"><table class="lines"><thead><tr><th>${key === 'purchases' ? 'صنف أو حساب مصروف' : 'الصنف'}</th><th>الكمية</th><th>السعر</th><th>الضريبة</th><th class="r">المبلغ</th><th></th></tr></thead><tbody id="lb"></tbody></table></div>
    <div class="dtot" role="group" aria-label="${esc(tr('الإجماليات'))}"><div><span>الإجمالي قبل الضريبة</span><b class="num" id="ts">0.00</b></div><div><span>ضريبة القيمة المضافة</span><b class="num" id="tv">0.00</b></div><div class="dtt"><span>الإجمالي</span><b class="num" id="tt">0.00</b></div><div id="tsr" hidden><span>${esc(tr('المعادل بالريال شاملا الضريبة'))}</span><b class="num" id="tsar"></b></div></div>
    <div class="row" style="margin-top:10px"><button type="button" class="btn sm" id="al">+ بند</button><input id="dbc" dir="ltr" autocomplete="off" placeholder="${esc(tr('امسح الباركود أو اكتب رمز الصنف ثم اضغط إدخال'))}" style="max-width:260px" aria-label="${esc(tr('باركود'))}"><span class="small muted" id="dbm"></span></div><div id="derr"></div>
    <div class="row" style="margin-top:14px"><button class="btn pri" id="ds">ترحيل الفاتورة</button><button type="button" class="btn" id="dsv">${esc(tr('حفظ كمسودة'))}</button><a class="btn" href="#/${key}">إلغاء</a></div><p class="small muted" style="margin:8px 0 0">${esc(tr('المسودة تبقى حتى ترحّلها أو تحذفها، ولا تأخذ رقما ولا تدخل الحسابات أو المخزون.'))}</p></form>`;
  if (key === 'sales' && typeof taxFormHook === 'function') taxFormHook(page);   // 0283: advances to deduct, invoice flags
  if (key === 'sales' && typeof f74Form === 'function') f74Form(page, { lines, items, party: () => parties.find(p => p.id === $('#dpt', page).value) });   // 0374: zero rate for an export
  if (typeof selFind === 'function' && $('#dpt', page)) { $('#dpt', page).sfAdd = r => parties.push(r); selFind($('#dpt', page), D.party); }   // 0341: a long list is searched, the server too
  if (key === 'sales' && typeof rbHint === 'function' && $('#dpt', page)) { const hb = document.createElement('div'); hb.className = 'wide'; $('#dpt', page).closest('div').after(hb);   // 0329: volume tiers reached
    const go = () => rbHint(hb, $('#dpt', page).value).catch(() => {}); $('#dpt', page).addEventListener('change', go); go(); }
  const itemOpts = items.filter(i => i.active !== false).map(i => opt('i:' + i.id, i.code + ' · ' + uN(i.name))).join('');
  const accOpts = key === 'purchases' ? `<optgroup label="حسابات المصروفات">${expAcc.map(a => opt('a:' + a.code, a.code + ' · ' + uN(a.name))).join('')}</optgroup>` : '';
  const vat0 = key === 'sales' ? sVat(15) : 15;   // what a line is posted with until an item says otherwise: 0% for a company not registered for VAT (the form showed 15%)
  const draw = () => {
    $('#lb', page).innerHTML = lines.map((l, i) => { const it = l.what && l.what.startsWith('i:') ? items.find(x => x.id === l.what.slice(2)) : null, us = it ? units.filter(u => u.item_id === it.id) : [];
      return `<tr data-i="${i}"><td style="min-width:220px"><select data-f="what"><option value="">—</option>${itemOpts}${accOpts}</select>${it && key === 'sales' && it.type !== 'service' ? (() => { const wh = ($('#page [name=warehouse]') || {}).value, s0 = stk[it.id] || { qty: 0, by: {} }, q = wh ? n0(s0.by[wh]) : n0(s0.qty), need = n0(l.qty == null ? 1 : l.qty) * n0(l.u || 1);
        return `<div class="small ${q < need ? 'bad' : 'muted'}" style="margin-top:4px">${esc(tr('المتوفر'))}: <span class="num">${q}</span>${q < need ? ' · ' + esc(tr('أقل من الكمية المطلوبة')) : ''}</div>`; })() : ''}${it && it.track_serial && key === 'sales' ? `<textarea data-f="sn" rows="2" dir="ltr" placeholder="${esc(tr('الأرقام التسلسلية، رقم في كل سطر'))}" style="margin-top:4px">${esc(l.sn || '')}</textarea>` : ''}</td><td><input data-f="qty" type="number" step="0.001" min="0" value="${esc(l.qty || 1)}" style="width:90px">${l.bc ? `<div class="small muted" data-lb>${esc(tr('ملصق ميزان'))} · ${money(l.value)}</div>` : ''}${us.length && !l.bc ? `<select data-f="u" style="width:110px;margin-top:4px" aria-label="${esc(tr('الوحدة'))}">${opt(1, uN(it.unit) || tr('الوحدة الأساسية'), l.u || 1)}${us.map(u => opt(+u.factor, ((LANG === 'en' && u.name_en) || uN(u.name)) + ' (' + (+u.factor) + ')', l.u || 1)).join('')}</select>` : ''}</td><td><input data-f="price" type="number" step="${key === 'sales' && typeof priceStep === 'function' ? priceStep() : '0.01'}" min="0" value="${esc(l.price || '')}" style="width:120px"></td><td><select data-f="vat" style="width:90px">${opt(15, '15%', l.vat == null ? vat0 : l.vat)}${opt(0, '0%', l.vat == null ? vat0 : l.vat)}</select></td><td class="r num" data-amt></td><td><button type="button" class="btn sm" data-rm aria-label="حذف البند">×</button></td></tr>`; }).join('');
    $$('tr', $('#lb', page)).forEach(tr => { const l = lines[+tr.dataset.i]; $('[data-f=what]', tr).value = l.what || ''; });
    calc();
  };
  // 0368: in a currency every figure is in that currency, quantity x price rounded once, and the riyals are what will be posted
  const fxNow = () => { const c = $('#dcur', page) && $('#dcur', page).value; return c ? { cur: c, rate: n0($('#dfx', page).value) } : null; };
  let sarTot = 0;
  const vt = () => { const x = $('#dvt', page); return x ? x.value : ''; };   // the VAT the supplier wrote on his invoice
  if ($('#dvt', page)) $('#dvt', page).oninput = () => calc();
  const calc = () => { const fx = fxNow(); if ($('#tsr', page)) $('#tsr', page).hidden = !fx;
    if (fx) { const x = DOCP.doc(lines.map(l => ({ qty: DOCP.rd(n0(l.qty == null ? 1 : l.qty) * n0(l.u || 1), 3), price: l.price, vat: l.vat })), { rate: fx.rate || 1, printed: vt() }), m = q => fxAmt(q, fx.cur);
      $$('tr', $('#lb', page)).forEach((tr, i) => { $('[data-amt]', tr).innerHTML = m(x.amounts[i]); }); $('#ts', page).innerHTML = m(x.net); $('#tv', page).innerHTML = m(x.vat); $('#tt', page).innerHTML = m(x.total);
      sarTot = fx.rate ? x.sar.total : 0; $('#tsar', page).textContent = fx.rate ? money(sarTot) : '—'; return; }
    let s = 0, v = 0; const vr = [], lb = key === 'sales' ? cartLabels(lines) : null; $$('tr', $('#lb', page)).forEach(tr => { const l = lines[+tr.dataset.i]; const a = r2(n0(l.qty == null ? 1 : l.qty) * n0(l.u || 1) * n0(l.price)); if (l.bc) { $('[data-amt]', tr).textContent = money(a); return; } const t = r2(a * n0(l.vat == null ? vat0 : l.vat) / 100); s += a; v += t; vr.push([a, n0(l.vat == null ? vat0 : l.vat)]); $('[data-amt]', tr).textContent = money(a); }); if (lb) { s += lb.net; v = r2(vatByRate(vr.concat(lb.vr)) + lb.vat); } else v = vt() === '' ? vatByRate(vr) : r2(vt()); $('#ts', page).textContent = money(s); $('#tv', page).textContent = money(v); $('#tt', page).textContent = money(s + v); sarTot = r2(s + v); };
  const plQty = l => n0(l.qty == null ? 1 : l.qty) * n0(l.u || 1);
  const plLine = (l, done) => { if (!l.bc && key === 'sales' && l.what && l.what.startsWith('i:') && typeof plApply === 'function') plApply(l, $('#dpt', page).value, l.what.slice(2), plQty(l), done); };
  $('#lb', page).addEventListener('input', e => { const tr = e.target.closest('tr'); if (!tr) return; const l = lines[+tr.dataset.i]; const f = e.target.dataset.f; l[f] = e.target.value;
    if (l.bc && ['what', 'qty', 'price', 'vat'].includes(f)) { delete l.bc; const nt = $('[data-lb]', tr); if (nt) nt.remove(); }   // 0357: a price label changed by hand is an ordinary line
    if (f === 'price') l.pman = true;
    if (f === 'what') { l.u = 1; l.sn = ''; l.pman = false; if (l.what.startsWith('i:')) { const it = items.find(x => x.id === l.what.slice(2)); if (it) itemDefaults(l, it); } plLine(l, draw); return draw(); }
    if (f === 'qty') plLine(l, () => { const pi = $('[data-f=price]', tr); if (pi) pi.value = l.price; calc(); });
    calc(); });
  $('#lb', page).addEventListener('change', e => { if (e.target.dataset.f === 'u') { lines[+e.target.closest('tr').dataset.i].u = +e.target.value; calc(); } });
  $('#lb', page).addEventListener('click', e => { if (e.target.matches('[data-rm]')) { lines.splice(+e.target.closest('tr').dataset.i, 1); if (!lines.length) lines.push({}); draw(); } });
  $('#al', page).onclick = () => { lines.push({}); draw(); };
  // price and VAT come from the item card: sale price on sales, purchase price on purchases
  function itemDefaults(l, it) { const pr = key === 'sales' ? it.sale_price : it.purchase_price; if (!l.price && pr != null) l.price = pr; l.vat = key === 'sales' ? sVat(n0(it.vat_rate == null ? 15 : it.vat_rate)) : n0(it.vat_rate == null ? 15 : it.vat_rate); }
  // scanner or typed barcode/code: adds the item (or one more of it) as a line
  $('#dbc', page).onkeydown = e => { if (e.key !== 'Enter') return; e.preventDefault(); const v = e.target.value.trim(); if (!v) return;
    const un = units.find(u => u.barcode === v), it = un ? items.find(i => i.id === un.item_id && i.active !== false) : items.find(i => i.active !== false && (i.barcode === v || String(i.code).toLowerCase() === v.toLowerCase()));
    const sc = !it && key === 'sales' ? scaleHit(v, items) : null;   // 0357: a shop scale's label: its weight, or its printed price kept
    if (sc) { if (sc.err || (sc.bc && $('#dcur', page) && $('#dcur', page).value)) { $('#dbm', page).textContent = sc.err || tr('ملصقات الميزان بالريال فقط'); return; }
      const ex = sc.bc ? null : lines.find(l => l.what === 'i:' + sc.it.id && !l.bc && n0(l.u || 1) === 1), l = ex || lines.find(x => !x.what) || {};
      if (ex) ex.qty = OP57.r3(n0(ex.qty) + sc.qty); else { l.what = 'i:' + sc.it.id; l.u = 1; l.qty = sc.qty; itemDefaults(l, sc.it); if (sc.bc) Object.assign(l, { bc: sc.bc, value: sc.value, incl: sc.incl, price: sc.price, sp: sc.it.sale_price }); if (!lines.includes(l)) lines.push(l); }
      $('#dbm', page).textContent = sc.it.name + ' · ' + qtyTxt(sc.qty) + ' ' + (sc.it.unit || ''); e.target.value = ''; draw(); return; }
    if (!it) { $('#dbm', page).textContent = tr('لا يوجد صنف بهذا الباركود أو الرمز'); return; } $('#dbm', page).textContent = '';
    const fu = un ? +un.factor : 1, ex = lines.find(l => l.what === 'i:' + it.id && !l.bc && n0(l.u || 1) === fu);
    if (ex) ex.qty = n0(ex.qty == null ? 1 : ex.qty) + 1; else { const blankL = lines.find(l => !l.what), l = blankL || {}; l.what = 'i:' + it.id; l.qty = 1; l.u = fu; itemDefaults(l, it); if (!blankL) lines.push(l); }
    e.target.value = ''; draw(); };
  let rateBy = '';
  if ($('#dcur', page)) { $('#dcur', page).onchange = e => { const c = curs.find(x => x.code === e.target.value); $('#dfxw', page).hidden = !c; $('#dfx', page).value = c ? +c.rate : ''; rateBy = ''; calc(); dayRate(); }; $('#dfx', page).oninput = () => { rateBy = 'user'; calc(); }; }
  // 0306: the rate entered for the invoice's own day (currency_rates), else the currency's current one
  // (a slow answer never covers a rate typed meanwhile)
  async function dayRate() { const c = $('#dcur', page) && $('#dcur', page).value, d = $('#ddt', page).value; if (!c) return; const r = await db.rpc('fx_rate_on', { p_company: S.cid, p_code: c, p_day: d }).catch(() => null);
    if (r && $('#dcur', page) && $('#dcur', page).value === c && $('#ddt', page).value === d && rateBy !== 'user') { $('#dfx', page).value = +r; calc(); } }
  // payment terms fill the due date (until the user changes it); a customer's credit limit is shown and checked
  let dueTouched = false, credit = null;
  const partyNow = () => parties.find(p => p.id === $('#dpt', page).value) || {};
  const syncParty = async () => {
    const p = partyNow(); if (!dueTouched) $('#ddu', page).value = addDays($('#ddt', page).value || today(), n0(p.terms_days));
    credit = null; $('#pcr', page).textContent = '';
    const bits = []; if (p.terms_days) bits.push(tr('مدة السداد') + ' ' + arCount(p.terms_days, 'يوم'));
    if (key === 'sales' && p.credit_limit != null) { try { [credit] = await db.rpc('party_credit', { p_party: p.id }); } catch (e) { credit = null; }
      if (credit && partyNow().id === p.id) bits.push(tr('الرصيد') + ' ' + money(credit.balance) + ' · ' + tr('حد الائتمان') + ' ' + money(credit.credit_limit)); }
    $('#pcr', page).textContent = bits.join(' · ');
    if ($('#dft', page)) $('#dft', page).hidden = !(p.country && p.country !== 'SA');   // 0368: a supplier abroad
  };
  $('#dpt', page).onchange = () => { $('#derr', page).innerHTML = ''; syncParty(); lines.forEach(l => plLine(l, draw)); }; $('#ddt', page).onchange = () => { if (!dueTouched) syncParty(); if ($('#dcur', page)) { rateBy = ''; dayRate(); } }; $('#ddu', page).oninput = () => { dueTouched = true; };
  if (again) { $('#dpt', page).value = again.party; if ($('#dcur', page) && again.currency) { $('#dcur', page).value = again.currency; $('#dfxw', page).hidden = false; $('#dfx', page).value = +again.fx; } $('[name=note]', page).value = again.note; }
  draw(); syncParty();
  docDraft(page, key, lines, again, { draw, calc, due: () => { dueTouched = true; } }, dr);
  $('#dsv', page).onclick = () => busy($('#dsv', page), async () => { const f = $('#df', page), v = docDraftVals(f, lines); $('#derr', page).innerHTML = '';
    if (!lines.some(l => l.what || l.price) && !v.party) return showErr($('#derr', page), 'اختر الطرف أو أضف بندا قبل الحفظ');
    try { await db.rpc('doc_draft_save', { p_company: S.cid, p_kind: key, p_id: dr ? dr.id : null, p: { party: v.party || null, total: sarTot, note: v.note || v.ref || null, doc: { lines: JSON.parse(JSON.stringify(lines)), f: v } } });
      f.dataset.done = '1'; LS.set(f.dataset.dk, null); toast(tr('حُفظت المسودة')); location.hash = '#/' + key; } catch (e) { showErr($('#derr', page), e); } });
  if (key === 'purchases') phBill(page, { lines, draw, calc, accs: expAcc, party: partyNow, total: () => sarTot }).catch(() => {});   // 0395: what this supplier's earlier bills suggest
  $('#df', page).onsubmit = async e => {
    e.preventDefault(); const f = formData(e.target);
    if (credit && credit.credit_limit != null) {
      const tot = sarTot, after = n0(credit.balance) + tot;
      if (after > n0(credit.credit_limit)) {
        if (!has('owner', 'admin', 'finance')) return showErr($('#derr', page), tr('تجاوز حد الائتمان للعميل') + ': ' + money(after) + ' > ' + money(credit.credit_limit) + ' · ' + tr('يعتمدها المدير المالي أو المالك'));
        if (!await confirmBox(tr('تجاوز حد الائتمان'), tr('رصيد العميل بعد هذه الفاتورة') + ' ' + money(after) + ' ' + tr('وحد الائتمان') + ' ' + money(credit.credit_limit) + '. ' + tr('ترحيل الفاتورة رغم ذلك؟'), 'ترحيل')) return;
      }
    }
    const ls = lines.filter(l => l.what).map(l => { const o = { qty: r2(+(l.qty == null ? 1 : l.qty) * n0(l.u || 1) * 1000) / 1000, price: +l.price, vat: +(l.vat == null ? (key === 'sales' ? sVat(15) : 15) : l.vat) }; if (l.bc) o.bc = l.bc; if (l.sn) o.serials = snSplit(l.sn); if (l.what.startsWith('i:')) o.item = l.what.slice(2); else o.account = l.what.slice(2); return o; });
    if (!f.party) { $('#dpt', page).focus(); return showErr($('#derr', page), key === 'sales' ? 'اختر العميل' : 'اختر المورد'); }
    if (f.currency && !(+f.fx_rate > 0)) return showErr($('#derr', page), 'أدخل سعر صرف أكبر من صفر');
    if (!ls.length) return showErr($('#derr', page), 'أضف بندا واحدا على الأقل');
    if (ls.some(l => !(l.qty > 0) || !(l.price >= 0))) return showErr($('#derr', page), 'تحقق من الكميات والأسعار');
    const treat = $('#dft', page) && !$('#dft', page).hidden ? f.treat : null;
    if (treat === '') return showErr($('#derr', page), 'حدد ما هي فاتورة المورد من خارج المملكة: خدمة أو بضاعة');
    if (treat === 'rc' && ls.some(l => l.vat > 0)) return showErr($('#derr', page), 'المورد من خارج المملكة لا يكتب ضريبة سعودية في فاتورته: اجعل ضريبة البنود 0%');
    const doc = { party: f.party, date: f.date, due: f.due || f.date, note: blank(f.note), warehouse: blank(f.warehouse), cost_center: blank(f.cost_center), currency: blank(f.currency), fx_rate: f.currency ? +f.fx_rate : null, lines: ls }; if (key === 'purchases') { doc.ref = blank(f.ref); doc.vat_total = f.vt === '' ? null : f.vt; }
    if (key === 'sales' && typeof f74Doc === 'function') { try { f74Doc(page, doc); } catch (er) { return showErr($('#derr', page), er); } }
    try { await busy($('#ds', page), async () => { const tx = key === 'sales' && typeof taxFormData === 'function' ? taxFormData(page) : null; const id = dr ? await db.rpc('doc_draft_post', { p_id: dr.id, p_doc: doc, p_tax: tx || null }) : await db.rpc(tx ? 'post_sales_invoice_tax' : D.rpc, tx ? { p_company: S.cid, p_doc: doc, p_tax: tx } : { p_company: S.cid, p_doc: doc }); $('#df', page).dataset.done = '1'; LS.set($('#df', page).dataset.dk, null); toast('رُحّلت الفاتورة');
      if (treat && treat !== 'domestic') await db.rpc('bill_tax_set', { p_company: S.cid, p_bill: id, p: { treat, lines: [] } }).catch(e => toast(tr('رُحّلت الفاتورة ولم تُسجَّل معالجتها الضريبية') + ': ' + e.message)); location.hash = `#/${key}/${id}`; }); } catch (er) { showErr($('#derr', page), er); if (key === 'sales' && typeof f74Expired === 'function') f74Expired(page, er); }
  };
}

// an invoice or bill not yet posted is kept on this device for this account (a week at most): leaving the screen no longer loses it.
// Posting, «إلغاء», «ابدأ من جديد» and signing out clear it
const docDraftKey = key => 'waad.docdraft.' + S.cid + '.' + ((S.session || {}).user || {}).id + '.' + key;
// the named fields of the form as they stand
const docDraftNamed = f => [...f.elements].filter(x => x.name && x.type !== 'file' && !x.closest('#lb')), docDraftVals = f => Object.fromEntries(docDraftNamed(f).map(x => [x.name, x.type === 'checkbox' ? x.checked : x.value]));
// dr (0421) = the draft opened from the system: what this device wrote after it was last saved is offered instead of it
function docDraft(page, key, lines, again, h, dr) {
  const f = $('#df', page), k = docDraftKey(key) + (dr ? '.' + dr.id : ''), named = () => docDraftNamed(f); f.dataset.dk = k;
  const save = () => { if (f.dataset.done) return; const has = lines.some(l => l.what || l.price) || ['ref', 'note'].some(n => f.elements[n] && f.elements[n].value.trim());
    LS.set(k, has ? { at: Date.now(), lines: JSON.parse(JSON.stringify(lines)), f: docDraftVals(f) } : null); };
  const mem = again ? null : LS.get(k), kept = mem && mem.lines && Date.now() - mem.at < 7 * 864e5 && (!dr || mem.at > Date.parse(dr.updated_at)) ? mem : null, d = kept || (dr ? { at: Date.parse(dr.updated_at), lines: dr.doc.lines || [{}], f: dr.doc.f || {} } : null);
  if (d) {
    named().forEach(x => { const v = (d.f || {})[x.name]; if (v == null) return; if (x.type === 'checkbox') x.checked = !!v; else if (x.tagName !== 'SELECT' || [...x.options].some(o => o.value === v)) x.value = v; });
    if ($('#dcur', page) && $('#dcur', page).value) $('#dfxw', page).hidden = false;
    lines.splice(0, lines.length, ...d.lines); h.due(); h.draw();
    const n = document.createElement('div'); n.className = 'note small'; n.id = 'ddraft';
    if (!kept) n.innerHTML = `${esc(tr('مسودة محفوظة'))} (<span class="num">${esc(saT(dr.updated_at))}</span>). ${esc(tr('راجع التاريخ والأسعار قبل الترحيل.'))}`;
    else n.innerHTML = `${esc(tr('استرجعنا ما كتبته ولم ترحّله'))} (<span class="num">${esc(new Date(d.at).toLocaleString('en-GB', { day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit' }))}</span>). <a href="#" id="ddnew">${esc(tr('ابدأ من جديد'))}</a>`;
    f.before(n); if (kept) $('#ddnew', n).onclick = e => { e.preventDefault(); f.dataset.done = '1'; LS.set(k, null); route(); };
  }
  let t; const later = () => { clearTimeout(t); t = setTimeout(save, 250); };
  f.addEventListener('input', later); f.addEventListener('change', later); f.addEventListener('click', later);
  const c = $('a.btn[href="#/' + key + '"]', f); if (c) c.addEventListener('click', () => { f.dataset.done = '1'; LS.set(k, null); });
}

async function docView(page, key, id) {
  const D = DOCS[key];
  if (key === 'sales' && typeof salesSet === 'function') await salesSet().catch(() => null);   // 0310: price decimals and the print template
  if (key === 'sales' && typeof cpLoad === 'function') await cpLoad().catch(() => null);   // 0360: the statutory warranty text
  const [[doc], lines, items, acc] = await Promise.all([db.get(D.table, { id: 'eq.' + id }), db.get(D.lines, { [D.fk]: 'eq.' + id, order: 'id' }), db.get('items', Object.assign(C(), { select: 'id,code,name,name_en' })), accounts()]);
  if (!doc) throw new Error('الفاتورة غير موجودة');
  const [[party], pays, cns] = await Promise.all([db.get('parties', { id: 'eq.' + doc.party_id }), db.get('payments', { [D.payKey + '_id']: 'eq.' + id, order: 'date' }), db.get('credit_notes', { doc_id: 'eq.' + id, order: 'date' })]);
  const im = {}; items.forEach(i => im[i.id] = i); const am = {}; acc.forEach(a => am[a.code] = a.name);
  // ZATCA Phase 2: the document's place in the Fatoora chain (status, QR) and, for a debit note, the invoice it adds to
  const zm = {}; if (key === 'sales') (await db.get('zatca_docs', { doc_id: 'in.(' + [id, ...cns.map(c => c.id)].join(',') + ')', select: 'doc_id,icv,status,last_error,qr,sent_at,inv_type' }).catch(() => [])).forEach(z => { zm[z.doc_id] = z; });
  doc._zqr = zm[id] && zm[id].qr; cns.forEach(c => { c._zqr = zm[c.id] && zm[c.id].qr; });
  // 0306: a tax invoice waits for ZATCA's clearance before it is printed as final or sent; one it refused is replaced
  const held = zatcaHeld(zm[id]), refused = held && ['rejected', 'failed'].includes(zm[id].status) && doc.status === 'posted';
  const [ref] = doc.ref_id ? await db.get('sales_invoices', { id: 'eq.' + doc.ref_id, select: 'id,no' }).catch(() => []) : [], isDn = doc.doc_type === 'debit';
  const paid = DOCP.paid(pays) + cns.reduce((a, c) => a + n0(c.total), 0), rem = r2(n0(doc.total) - paid);
  const wmm = await whMap(), whTxt = Object.keys(wmm).length > 1 && doc.warehouse_id ? ' · ' + esc(whName(wmm[doc.warehouse_id])) : '';
  const fxRem = doc.currency ? r2(n0(doc.fx_total) * rem / n0(doc.total)) : 0, fxTxt = doc.currency ? `<p>${esc(tr('العملة'))} <b>${esc(doc.currency)}</b> · ${esc(tr('سعر الصرف'))} <span class="num">${+doc.fx_rate}</span> · ${esc(tr('الإجمالي'))} <b class="num">${moneyN(doc.fx_total)} ${esc(doc.currency)}</b> · ${esc(tr('المتبقي'))} <b class="num">${moneyN(fxRem)} ${esc(doc.currency)}</b></p>` : '';
  const ccTxt = doc.cost_center_id ? ' · ' + esc(ccName((await ccList()).find(c => c.id === doc.cost_center_id))) : '';
  // 0275: a sales representative without «void» raises a return that a manager approves before it is issued
  const cnRep = key === 'sales' && doc.status === 'posted' && !doc.is_opening && !can('void') && can('sales');
  const cnReqs = key === 'sales' ? (await db.get('appr_requests', { company_id: 'eq.' + S.cid, rpc: 'eq.cn_rep_post', order: 'created_at.desc', limit: 200 }).catch(() => [])).filter(r => r.args && r.args.p_doc && r.args.p_doc.doc === id) : [];
  const co = S.company, [so] = doc.order_id ? await db.get(key === 'sales' ? 'sales_orders' : 'purchase_orders', { id: 'eq.' + doc.order_id, select: 'id,no' }) : [];
  page.innerHTML = `<div class="head"><div><a href="#/${key}" class="small back">${D.t}</a><h1>${isDn ? esc(tr('إشعار مدين')) : D.one} <span class="num">${esc(doc.no)}</span> ${badge(doc.status)}</h1><div class="muted">${esc(party ? uN(party.name) : '')} · ${fdate(doc.date)}${ref ? ` · ${esc(tr('على الفاتورة'))} <a href="#/sales/${ref.id}" class="num">${esc(ref.no)}</a>` : ''}${doc.reason ? ' · ' + esc(uN(doc.reason)) : ''}${doc.supplier_ref ? ' · رقم المورد ' + esc(doc.supplier_ref) : ''}${whTxt}${ccTxt}${so ? ` · ${key === 'sales' ? 'أمر البيع' : 'أمر الشراء'} <a href="#/${key === 'sales' ? 'orders' : 'porders'}/${so.id}" class="num">${esc(so.no)}</a>` : ''}</div></div>
    <div class="row">${doc.status === 'posted' && rem > 0.001 ? `<button class="btn pri" id="pay">${key === 'sales' ? 'تسجيل قبض' : 'تسجيل صرف'}</button>` : ''}${doc.status === 'posted' && rem > 0.001 && !doc.currency ? '<button class="btn" id="chq">شيك</button>' : ''}${key === 'purchases' && doc.status === 'posted' && rem > 0.001 && !doc.currency && can('purch') ? `<button class="btn" id="whtp">${esc(tr('سداد مع ضريبة الاستقطاع'))}</button>` : ''}${doc.status === 'posted' && can('void') && !doc.is_opening ? `<button class="btn" id="cn">${key === 'sales' ? 'إشعار دائن' : 'مرتجع'}</button>` : ''}${cnRep ? `<button class="btn" id="cn">${esc(tr('طلب مرتجع'))}</button>` : ''}${key === 'sales' && doc.status === 'posted' && !doc.is_opening && !isDn && can('sales') ? `<button class="btn" id="dn">${esc(tr('إشعار مدين'))}</button>` : ''}${doc.status === 'posted' && can('void') && paid === 0 && !doc.is_opening && (!zm[id] || refused) ? `<button class="btn danger" id="vd">${esc(tr(refused ? 'إلغاء وإصدار بديلة' : 'إلغاء الفاتورة'))}</button>` : ''}${doc.status === 'posted' && can('void') && paid > 0 && !doc.is_opening && !zm[id] ? `<button class="btn" type="button" disabled title="${esc(tr('عليها دفعة: ألغِ سندها أولا من «السندات» في هذه الصفحة، أو أصدر إشعارا دائنا'))}">${esc(tr('إلغاء الفاتورة'))}</button><span class="muted small" style="align-self:center">${esc(tr('عليها دفعة: ألغِ سندها أولا من «السندات» في هذه الصفحة، أو أصدر إشعارا دائنا'))}</span>` : ''}${key === 'sales' && doc.status === 'posted' && !doc.is_opening ? `<button class="btn" id="dsend"${held ? ` disabled title="${esc(zatcaHoldText(zm[id]))}"` : ''}>${esc(tr('إرسال للعميل'))}</button>` : ''}${doc.is_opening ? '' : `<button class="btn" id="dprint">${esc(tr(held ? 'طباعة مسودة' : 'طباعة'))}</button>`}</div></div>
    ${zm[id] ? zatcaBox(zm[id]) : ''}
    <div class="card" id="dcard">${doc.is_opening ? `<p><span class="badge info">${esc(tr('رصيد افتتاحي'))}</span></p>` : ''}${key === 'sales' && !doc.is_opening ? `<div class="row" style="justify-content:space-between;align-items:flex-start"><div class="ph-dup"><b>${esc(uN(co.name))}</b><div class="small muted">${co.vat_no ? 'الرقم الضريبي ' + esc(co.vat_no) : 'لا يوجد رقم ضريبي مسجّل'}</div></div><div style="text-align:end"><b>${co.vat_no ? 'فاتورة ضريبية' + (party && party.vat_no || F74.std(lines) ? '' : ' مبسطة') : 'فاتورة'}</b><div class="small muted">${esc(party ? uN(party.name) : '')}${party && party.vat_no ? ' · ' + esc(party.vat_no) : ''}</div></div>${co.vat_no ? `<div class="dqr" title="رمز الفاتورة الإلكترونية (زاتكا)">${zatcaQr(doc, 96)}</div>` : ''}</div>${co.vat_no ? '' : '<p class="small" style="color:var(--gold)">لن يظهر رمز QR للفاتورة الإلكترونية حتى يُسجّل الرقم الضريبي للمنشأة في الإعدادات.</p>'}<div style="height:12px"></div>` : ''}
    ${tbl([{ t: 'البند', h: l => esc(l.item_id ? uN((im[l.item_id] || {}).name) : l.account_code + ' · ' + (am[l.account_code] || '')) + (f74Why(l) ? `<div class="small muted">${esc(tr('ضريبة 0%'))}: ${esc(tr(f74Why(l)[1]))}</div>` : '') }, { t: 'الكمية', r: 1, h: l => +l.qty }, { t: 'السعر', r: 1, h: l => unitPx(l, doc, key === 'sales') }, { t: 'الضريبة', r: 1, h: l => l.vat_rate + '%' }, { t: 'المبلغ', r: 1, h: l => money(l.amount) }], lines,
      { foot: `<td colspan="4">الإجمالي قبل الضريبة / الضريبة / الإجمالي</td><td class="r num">${money(doc.subtotal)} / ${money(doc.vat)} / <b>${money(doc.total)}</b></td>` })}
    ${fxTxt}<p>المسدد والمرتجع: <b class="num">${money(paid)}</b> · ${rem < -0.001 ? 'رصيد دائن للطرف: <b class="num ok">' + money(-rem) + '</b>' : 'المتبقي: <b class="num">' + money(rem) + '</b>'} · الاستحقاق ${fdate(doc.due_date)}</p>${doc.note ? `<p class="muted">${esc(uN(doc.note))}</p>` : ''}</div>
    ${pays.length ? '<div id="dpays"><h2>السندات</h2>' + tbl([{ t: 'الرقم', h: p => `<span class="num">${esc(p.no)}</span> ${payState(p, pays)}` }, { t: 'التاريخ', h: p => fdate(p.date) }, { t: 'الحساب', h: p => esc(payAcc(p, am)) }, { t: 'المبلغ', r: 1, h: p => money(DOCP.signed(p)) }], pays, { onRow: true }) + '</div>' : ''}
    ${cns.length ? '<div style="height:12px"></div><h2>الإشعارات</h2>' + tbl([{ t: 'الرقم', h: c => `<span class="num">${esc(c.no)}</span>` }, { t: 'التاريخ', h: c => fdate(c.date) }, { t: 'السبب', k: 'reason' }, { t: 'المبلغ', r: 1, h: c => money(c.total) }, ...(Object.keys(zm).length ? [{ t: 'زاتكا', h: c => zm[c.id] ? zatcaBadge(zm[c.id].status) : '—' }] : []), ...(key === 'sales' ? [{ t: '', h: c => `<button class="btn sm" data-cnp="${c.id}">طباعة</button>${zm[c.id] && ['cleared', 'reported', 'warning'].includes(zm[c.id].status) ? ` <button class="btn sm" data-cnx="${c.id}">XML</button>` : ''}` }] : [])], cns) : ''}`;
  if (cnReqs.length) $('#dcard', page).insertAdjacentHTML('afterend', `<div class="card" style="margin-top:12px"><h2>${esc(tr('طلبات المرتجع'))}</h2>${tbl([{ t: 'الرقم', h: r => `<a href="#/docappr?t=${r.maker === S.session.user.id ? 'mine' : 'log'}" class="num">${esc(r.no)}</a>` }, { t: 'التاريخ', h: r => `<span class="num">${esc(saT(r.created_at).slice(0, 10))}</span>` },
    { t: 'طلبه', h: r => esc(uT(r.maker_name) || '') }, { t: 'المبلغ', r: 1, h: r => money(r.amount) }, { t: 'الحالة', h: r => typeof apBadge === 'function' ? apBadge(r) : esc(r.status) }], cnReqs, {})}
    <p class="muted small">${esc(tr('بعد اعتماد الطلب يصدر الإشعار الدائن من «اعتماد المستندات المالية» ← «طلباتي».'))}</p></div>`);
  if (key === 'sales' && doc.status === 'posted' && !doc.is_opening && !isDn && can('sales') && CP6.buyer(party) === 'consumer') $('#dcard', page).insertAdjacentHTML('beforeend', `<p class="small"><a href="#/consumer?t=rsc&inv=${id}">${esc(tr('تسجيل فسخ العميل للعقد'))}</a></p>`);   // 0360
  if ($('#dpays', page)) bindRows($('#dpays', page), pays, p => voucherDlg(p, party ? party.name : '', { [id]: doc.no }));   // 0368
  notesBox(page, key === 'sales' ? 'sales' : 'purchase', id);
  if ($('#dsend', page)) $('#dsend', page).onclick = () => sendDocDialog({ title: tr(isDn ? 'إشعار مدين' : 'فاتورة'), no: doc.no, party, total: n0(doc.total), rem, due: doc.due_date, printBtn: $('#dprint', page) });
  if ($('#whtp', page)) $('#whtp', page).onclick = () => whtDialog(doc, party || {}, r2(rem), acc);
  if ($('#dprint', page)) $('#dprint', page).onclick = () => { const w = document.createElement('div'); w.innerHTML = invoiceSheet({ key, doc, lines, party, im, am, paid, ref, held }); printWith(w.firstElementChild, '@page{size:A4 portrait;margin:12mm}'); };
  $$('[data-cnp]', page).forEach(bt => bt.onclick = async e => { e.stopPropagation(); const cn = cns.find(c => c.id === bt.dataset.cnp), cl = await db.get('credit_note_lines', { note_id: 'eq.' + cn.id, order: 'id' }); cl.forEach(x => { if (key === 'sales' && !x.vat_code && !n0(x.vat_rate)) x.vat_code = (lines.find(l => l.id === x.src_line) || {}).vat_code; });   // 0374: an older note reads its reason from the invoice
    const w = document.createElement('div'); w.innerHTML = invoiceSheet({ key, doc, lines: cl, party, im, am, cn, held: zatcaHeld(zm[cn.id]) }); printWith(w.firstElementChild, '@page{size:A4 portrait;margin:12mm}'); });
  if ($('#zrs', page)) $('#zrs', page).onclick = () => { zatcaKick(); toast(tr('جار الإرسال إلى زاتكا…')); setTimeout(route, 6000); };
  $$('[data-cnx]', page).forEach(bt => bt.onclick = e => { e.stopPropagation(); const cn = cns.find(c => c.id === bt.dataset.cnx); busy(bt, () => zatcaXmlSave(cn.id, cn.no).catch(er => toast(er.message))); });   // 0320: the credit note's cleared or reported XML
  if ($('#zxml', page)) $('#zxml', page).onclick = () => busy($('#zxml', page), () => zatcaXmlSave(id, doc.no).catch(e => toast(e.message)));
  if ($('#zpa3', page)) $('#zpa3', page).onclick = () => busy($('#zpa3', page), () => zatcaPdfA3(id, doc.no, $('#dprint', page)).catch(e => toast(e.message)));   // 0342
  if ($('#dn', page)) $('#dn', page).onclick = () => debitNoteForm(doc, items);
  if (typeof f74DocHook === 'function') f74DocHook(page, key, doc, lines, r2(-rem), party);   // 0374: the customer's credit, the papers of an export
  if (typeof taxDocHook === 'function') taxDocHook(page, key, doc, lines, !!zm[id]);   // 0283: tax treatment, advances, bad-debt relief
  if ($('#pay', page)) $('#pay', page).onclick = () => doc.currency ? fxPaymentForm({ key, doc, rem }) : paymentForm({ dir: D.payDir, party: doc.party_id, doc: id, amount: rem });
  if ($('#chq', page)) $('#chq', page).onclick = () => chequeForm({ dir: D.payDir, party: doc.party_id, doc: id, amount: rem });
  if ($('#vd', page)) $('#vd', page).onclick = () => modal('إلغاء الفاتورة', field('سبب الإلغاء', '<textarea name="r" rows="2" required></textarea>') + '<p class="muted small">يُعكس القيد وحركة المخزون، وتبقى الفاتورة ظاهرة بحالة ملغاة.</p>', { ok: 'إلغاء الفاتورة', onOk: async f => { await db.rpc(D.void, { p_id: id, p_reason: f.r }); toast('أُلغيت الفاتورة'); if (refused) { S.reissue = { party: doc.party_id, currency: doc.currency, fx: doc.fx_rate, warehouse: doc.warehouse_id, cc: doc.cost_center_id, note: tr('بديلة عن') + ' ' + doc.no, lines: lines.filter(l => l.item_id).map(l => ({ what: 'i:' + l.item_id, qty: +l.qty, u: 1, price: doc.currency ? (l.fx_price != null ? +l.fx_price : DOCP.rd(n0(l.unit_price) / n0(doc.fx_rate), 4)) : +l.unit_price, vat: +l.vat_rate, pman: true })) }; location.hash = '#/sales/new'; } else route(); } });
  if ($('#cn', page)) $('#cn', page).onclick = async () => {
    const used = {}; if (cns.length) (await db.get('credit_note_lines', { note_id: 'in.(' + cns.map(c => c.id).join(',') + ')', select: 'src_line,qty' })).forEach(x => used[x.src_line] = (used[x.src_line] || 0) + n0(x.qty));
    // an advance partly used by invoices: only what is left of it can be returned, as post_credit_note counts it (H6)
    if (key === 'sales' && doc.doc_type === 'prepay' && lines.length === 1 && n0(doc.total) > 0) { const ap = await db.get('prepay_applications', { prepay_id: 'eq.' + doc.id, select: 'amount' }).catch(() => []), lf = n0(doc.total) - ap.reduce((a, x) => a + n0(x.amount), 0) - cns.reduce((a, c) => a + n0(c.total), 0);
      if (ap.length) used[lines[0].id] = Math.max(n0(used[lines[0].id]), n0(lines[0].qty) - Math.ceil(r2(Math.max(0, lf)) / n0(doc.total) * n0(lines[0].qty) * 1000) / 1000); }
    modal(cnRep ? tr('طلب مرتجع') : D.cnT, `${cnRep ? `<p class="note small">${esc(tr('يُرسل الطلب لمديرك للاعتماد، ولا يصدر الإشعار الدائن ولا يتحرك المخزون حتى يُعتمد.'))}</p>` : ''}<div class="tw"><table class="lines"><thead><tr><th>البند</th><th>المتاح</th><th>كمية المرتجع</th></tr></thead><tbody>${lines.map(l => `<tr><td>${esc(l.item_id ? uN((im[l.item_id] || {}).name) : am[l.account_code] || l.account_code)}</td><td class="num">${+(n0(l.qty) - n0(used[l.id])).toFixed(3)}</td><td><input name="q_${l.id}" type="number" min="0" step="0.001" max="${n0(l.qty) - n0(used[l.id])}" value="0" style="width:110px"></td></tr>`).join('')}</tbody></table></div><div style="height:10px"></div>${field('السبب', '<input name="reason" required>')}${field('التاريخ', `<input type="date" name="d" value="${today()}">`)}`, {
      wide: true, ok: cnRep ? 'إرسال للاعتماد' : 'ترحيل الإشعار', onOk: async f => { const ls = lines.map(l => ({ line: l.id, qty: +f['q_' + l.id] })).filter(x => x.qty > 0); if (!ls.length) throw new Error('أدخل كمية مرتجع لبند واحد على الأقل');
        if (cnRep) { const r = await db.rpc('cn_request', { p_company: S.cid, p_doc: { kind: 'sales', doc: id, date: f.d, reason: f.reason, lines: ls } });
          toast(tr('أُرسل طلب المرتجع للاعتماد برقم') + ' ' + r.no + ' (' + money(r.amount) + '). ' + tr('يصدر الإشعار الدائن بعد اعتماده.')); route(); return; }
        await db.rpc('post_credit_note_cc', { p_company: S.cid, p_doc: { kind: D.cnKind, doc: id, date: f.d, reason: f.reason, lines: ls } }); toast('رُحّل الإشعار'); route(); }
    });
  };
  if (key === 'purchases' && can('purch') && typeof fileBox === 'function') {   // the supplier's own invoice (PDF / photo), 0116
    page.insertAdjacentHTML('beforeend', `<div class="card" style="margin-top:14px"><h2>${esc(tr('فاتورة المورد الأصلية'))}</h2><div id="pbfb"></div></div>`);
    fileBox($('#pbfb', page), 'purchase_bill_files', 'bill_id', id, true).catch(() => {});   // kept with the bill (0316)
  }
  // 0316: supporting documents of the invoice (contract, delivery proof, correspondence), kept with it once posted
  if (can(D.perm) || can('je')) {
    page.insertAdjacentHTML('beforeend', `<div class="card" style="margin-top:14px"><h2>${esc(tr('مستندات مؤيدة'))}</h2><div id="dcff"></div><p class="muted small">${esc(tr('المرفقات تبقى مع المستند المرحّل ولا تُحذف'))}</p></div>`);
    finFiles($('#dcff', page), key === 'sales' ? 'sales_inv' : 'purch_bill', id, key === 'sales' ? 'sales' : 'purch', can(D.perm)).catch(() => {});
  }
}

/* ---------- attachments on a books document (archive_docs linked by doc_kind / doc_id, 0286; moved here from fingaps.js in 0316
   so the journal, invoices and vouchers use it too). A posted journal entry, invoice or voucher keeps its files (0316). ---------- */
async function finFiles(box, kind, id, section = 'finance', canAdd = true) {
  if (!box || !id) return;
  const rows = await db.get('archive_docs', { company_id: 'eq.' + S.cid, doc_kind: 'eq.' + kind, doc_id: 'eq.' + id, select: 'id,file_name,size,created_at', order: 'created_at' }).catch(() => []);
  box.innerHTML = `<div class="small"><b>${esc(tr('المرفقات'))}</b> ${rows.map(r => `<button type="button" class="btn sm" data-ff="${r.id}">📎 ${esc(r.file_name)}</button>`).join(' ') || `<span class="muted">${esc(tr('لا توجد مرفقات'))}</span>`}
    ${canAdd ? `<label class="btn sm" style="margin:0">${esc(tr('+ إرفاق مستند'))}<input type="file" hidden accept="${typeof ARCH_ACCEPT === 'string' ? ARCH_ACCEPT : ''}"></label>` : ''}</div>`;
  $$('[data-ff]', box).forEach(b => b.onclick = () => archOpen(b.dataset.ff));
  const fi = $('input[type=file]', box);
  if (fi) fi.onchange = async () => { const file = fi.files[0]; if (!file) return;
    try { const ext = (file.name.split('.').pop() || '').toLowerCase(), mime = ARCH_MIME[ext]; if (!mime) throw new Error(tr('صيغة غير مدعومة') + ': ' + file.name);
      let data, m = mime;
      if (/^image\//.test(mime) && file.size > 5 * 1048576) { const a = await readAttachment(file); data = a.data; m = a.mime; }
      else { if (file.size > 5 * 1048576) throw new Error(tr('حجم الملف أكبر من 5 ميجابايت')); data = await blobB64(file); }
      await db.ins('archive_docs', { company_id: S.cid, section, title: file.name.slice(0, 150), file_name: file.name.slice(0, 200), mime: m, size: Math.round(data.length * 3 / 4), data, doc_kind: kind, doc_id: id });
      toast(tr('أُرفق المستند')); finFiles(box, kind, id, section, canAdd);
    } catch (e) { toast(e.message); } };
}

/* ===== ZATCA Phase 2 on a sales document: status in the Fatoora chain, resend, debit note ===== */
const ZST = { pending: ['بانتظار الإرسال إلى زاتكا', 'wait'], reported: ['أُبلغت زاتكا', 'ok'], cleared: ['اعتمدتها زاتكا', 'ok'], warning: ['قبلتها زاتكا مع ملاحظات', 'wait'],
  rejected: ['رفضتها زاتكا', 'bad'], error: ['تعذّر الإرسال، ستُعاد المحاولة', 'wait'], failed: ['تعذّر بناؤها لزاتكا، لن يُعاد إرسالها', 'bad'] };
const zatcaBadge = st => `<span class="badge ${(ZST[st] || ['', ''])[1]}">${esc(tr((ZST[st] || [st])[0]))}</span>`;
function zatcaBox(z) {
  const again = ['pending', 'error'].includes(z.status);
  return `<div class="card zbox" style="margin-bottom:12px"><div class="row" style="justify-content:space-between;gap:8px;flex-wrap:wrap">
      <div>${esc(tr('فاتورة (زاتكا)'))}: ${zatcaBadge(z.status)} <span class="small muted">${esc(tr(z.inv_type === 'standard' ? 'ضريبية، تُعتمد قبل تسليمها للعميل' : 'مبسطة، تُبلَّغ خلال 24 ساعة'))} · ${esc(tr('التسلسل'))} <span class="num">${z.icv}</span>${z.sent_at ? ' · ' + fdate(saT(z.sent_at).slice(0, 10)) : ''}</span></div>
      <div class="row" style="gap:6px">${again ? `<button class="btn sm" id="zrs">${esc(tr('إعادة الإرسال الآن'))}</button>` : ''}${['cleared', 'reported', 'warning'].includes(z.status) ? `<button class="btn sm" id="zxml">${esc(tr('تنزيل ملف XML'))}</button>` : ''}${['cleared', 'reported', 'warning'].includes(z.status) && !zatcaHeld(z) && typeof zatcaPdfA3 === 'function' ? `<button class="btn sm" id="zpa3" title="${esc(tr('ملف PDF/A-3 فيه ملف XML المعتمد مرفقا، لعملاء الشركات'))}">${esc(tr('PDF/A-3 مع ملف XML'))}</button>` : ''}</div></div>
    ${z.last_error ? `<p class="small" style="margin:6px 0 0;color:var(${['rejected', 'failed'].includes(z.status) ? '--bad' : '--gold'})" data-nt>${esc(z.last_error)}</p>` : ''}
    ${['rejected', 'failed'].includes(z.status) && z.inv_type !== 'standard' ? `<p class="small muted" style="margin:6px 0 0">${esc(tr('المستند المرفوض لا يُعدّل: أصدر إشعارا دائنا عليه ثم فاتورة صحيحة جديدة.'))}</p>` : ''}
    ${zatcaHeld(z) ? `<p class="small" style="margin:6px 0 0;color:var(--gold)" data-zheld>${esc(zatcaHoldText(z))}</p>` : ''}</div>`;
}
// a debit note: an extra amount on this invoice (price difference, extra service…) — posted as its own document, chained to ZATCA
function debitNoteForm(doc, items) {
  const its = items.filter(i => i.active !== false), row = i => `<tr><td><select name="it${i}"><option value="">—</option>${its.map(x => opt(x.id, (x.code ? x.code + ' · ' : '') + uN(x.name))).join('')}</select></td>
    <td><input name="q${i}" type="number" min="0" step="0.001" value="${i ? '' : 1}"></td><td><input name="p${i}" type="number" min="0" step="0.01"></td></tr>`;
  modal(tr('إشعار مدين على الفاتورة') + ' ' + doc.no, `<div class="fg">${field('التاريخ', `<input type="date" name="d" value="${today()}" min="${doc.date}" max="${today()}">`)}
      ${field('السبب', '<input name="reason" required maxlength="300" placeholder="' + esc(tr('مثل: فرق سعر، خدمة إضافية')) + '">', 'wide')}</div>
    <div class="tw"><table class="lines"><thead><tr><th>${esc(tr('البند'))}</th><th>${esc(tr('الكمية'))}</th><th>${esc(tr('السعر'))}</th></tr></thead><tbody>${[0, 1, 2].map(row).join('')}</tbody></table></div>
    <p class="muted small">${esc(tr('يُرحّل كمستند مستقل على نفس العميل ويُضاف لرصيده، ويُرسل إلى زاتكا مرتبطا بالفاتورة الأصلية.'))}</p>`, {
    wide: true, ok: 'ترحيل الإشعار', onOk: async f => {
      const lines = [0, 1, 2].map(i => ({ item: f['it' + i], qty: +f['q' + i], price: +f['p' + i] })).filter(l => l.item && l.qty > 0 && l.price > 0);
      if (!lines.length) throw new Error('أدخل بندا واحدا على الأقل بكمية وسعر');
      if ((f.reason || '').trim().length < 3) throw new Error('اكتب سبب الإشعار');
      const nid = await db.rpc('post_debit_note', { p_company: S.cid, p_doc: { ref: doc.id, date: f.d, reason: f.reason.trim(), lines } });
      toast(tr('رُحّل الإشعار المدين')); location.hash = '#/sales/' + nid;
    } });
}

// 0368: a schedule that began before the opening balances and still has a month there is left out of the run: named, with the way out
async function schedBlocked(page, kind) {
  const r = (await db.rpc('schedules_blocked', { p_company: S.cid })).filter(x => x.kind === kind); if (!r.length || !page.isConnected) return;
  $('.head', page).insertAdjacentHTML('afterend', `<div class="note" data-schb>${esc(tr('بدأت قبل الأرصدة الافتتاحية فلا تُرحَّل'))}: ${r.map(x => `<b data-nt>${esc(x.name)}</b> (<span class="num">${esc(String(x.start_on).slice(0, 7))}</span>)`).join('، ')}. ${esc(tr('أوقفها، ثم أدخل ما بقي من مبلغها وأشهرها ابتداء من شهر الأرصدة.'))}</div>`);
}

/* ===== payments ===== */
// the choice of a party starts empty when there is more than one: a document used to open on the first name in the list (0368)
const partyOpts = (ps, cur) => (ps.length > 1 && !cur ? `<option value="">${esc(tr('اختر من القائمة'))}</option>` : '') + ps.map(p => opt(p.id, uN(p.name), cur)).join('');
// a unit price: in a currency the riyal price to four decimals and the price agreed on, so that price x quantity is seen to agree
const unitPx = (l, doc, sale) => !doc.currency ? (sale && typeof moneyP === 'function' ? moneyP(l.unit_price) : money(l.unit_price))
  : '\u2066' + curSign() + n0(l.unit_price).toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 4 }) + '\u2069' + (l.fx_price != null ? `<div class="small muted num" dir="ltr">${+l.fx_price} ${esc(doc.currency)}</div>` : '');
const PAY_HOW = { transfer: 'تحويل بنكي', cash: 'نقدا', card: 'بطاقة', cheque: 'شيك', sadad: 'سداد', other: 'أخرى' };   // 0421
const payHow = p => p.method || p.ref_no ? `${p.method ? esc(tr(PAY_HOW[p.method] || p.method)) : ''}${p.ref_no ? ` <span class="num" dir="ltr" data-nt>${esc(p.ref_no)}</span>` : ''}` : '';
const payHowF = (p = {}) => field('طريقة الدفع', `<select name="how">${opt('', '—', p.method || '')}${Object.entries(PAY_HOW).map(([k, t]) => opt(k, tr(t), p.method || '')).join('')}</select>`) + field('رقم الحوالة أو المرجع', inp('refno', p.ref_no || '', 'maxlength="80" dir="ltr"'));
// the cash box means cash and a bank account a transfer, until the user says otherwise
function payHowBind(d) { const a = d.querySelector('[name=acc]'), h = d.querySelector('[name=how]'); let own = false; if (!a || !h) return; h.addEventListener('change', () => { own = true; }); const go = () => { if (!own) h.value = a.value === '1110' ? 'cash' : 'transfer'; }; a.addEventListener('change', go); go(); }
const payAcc = (p, am) => p.account_code === '1110' ? tr('الصندوق') : p.account_code === '1120' ? tr('البنك') : (am && am[p.account_code]) || p.account_code;
const payState = (p, all) => p.void_of ? `<span class="badge">${esc(tr('سند إلغاء'))}</span>` : (all || []).some(x => x.void_of === p.id) ? `<span class="badge bad">${esc(tr('ملغى'))}</span>` : '';
// 0316 / 0368: a voucher with its supporting documents, its printout and its cancellation: a reversing entry with a date and a reason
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
// the voucher on paper, Arabic with English beside it, amount in words, signatures (B23)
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
  // the number of the invoice / bill each voucher settles (fetched in small batches of ids)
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
  // an expense paid directly (rent, utilities, fees…) with no supplier: a posted entry, expense account against cash/bank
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
  // 0374: a payment voucher also gives a customer his money back: only customers in credit, never more than it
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
  // 0374: money on account goes back in full only knowingly, when he still owes on his invoices
  const owe = () => { const p = $('#pp', d).value, w = cr && cust.has(p) && !$('#pdoc', d).value ? n0((cr.owes || {})[p]) : 0; $('#pow', d).hidden = !w; $('#pow', d).innerHTML = w ? `${esc(tr('على هذا العميل فواتير لم تُسدد'))}: <b class="num">${money(w)}</b>. ${esc(tr('يمكن سدادها من رصيده بدل رده.'))}` : ''; };
  $('#pp', d).onchange = () => { doc = null; fill(); owe(); }; fill(); setTimeout(owe);
  if (typeof selFind === 'function') selFind($('#pp', d), D.party);   // 0341
  payHowBind(d);
  $('#pdoc', d).onchange = e => { const o = openDocs.find(x => x.id === e.target.value), p = $('#pp', d).value; if (o) $('#pam', d).value = r2(n0(o.total) - n0(paid[o.id])); else if (cust.has(p)) $('#pam', d).value = n0(cr.account[p]) || ''; owe(); };
}

/* ===== journal ===== */
const SRC = { manual: 'يدوي', reversal: 'عكس', sales: 'مبيعات', purchase: 'مشتريات', receipt: 'قبض', payment: 'صرف', stock: 'مخزون', payroll: 'رواتب', payroll_pay: 'صرف رواتب', advance: 'سلفة', expense: 'مصروفات', opening: 'افتتاحي', sales_return: 'مرتجع مبيعات', purchase_return: 'مرتجع مشتريات', asset: 'أصول ثابتة', depreciation: 'إهلاك', trip: 'بدل انتداب', cheque: 'شيكات', closing: 'إقفال السنة', petty: 'عهدة نقدية', vehicle: 'سيارات', prepaid: 'مصروف مقدم', bank: 'كشف البنك', loan: 'قرض', guarantee: 'خطاب ضمان', zakat: 'زكاة',
  // every other source the books allow (0233 journal_entries_source_check): the trial found «landed» and «project» in English
  project: 'مشاريع', pos: 'نقاط البيع', production: 'تصنيع', landed: 'تكاليف محمّلة', deferred: 'إيراد مؤجل', wht: 'ضريبة استقطاع', fx: 'فروق عملة', allocation: 'توزيع تكاليف',
  loyalty: 'برنامج الولاء', leave_prov: 'مخصص الإجازات', gov_fee: 'رسوم حكومية للموظفين', lease: 'عقود الإيجار', giftcard: 'بطاقات الهدايا', contract: 'العقود', ecl: 'مخصص خسائر ائتمانية', inv_wd: 'شطب مخزون', legal: 'الشؤون القانونية',
  tax: 'ضريبة', eos_prov: 'مخصص نهاية الخدمة', treasury: 'خزينة', netting: 'مقاصة' };
VIEWS['#/journal'] = async (page, arg, q) => {
  // 0306: searched and paged on the server (number, text, account, amount, centre, branch), under the caller's own row rules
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
    if (can('je')) finFiles($('#jef', d), 'journal', j.id, 'finance', true).catch(() => {});   // 0316: supporting documents of the entry
    if ($('#rv', d)) $('#rv', d).onclick = async () => { try { await db.rpc('reverse_journal', { p_entry: j.id, p_date: today() }); d.close(); toast('عُكس القيد'); route(); } catch (e) { showErr($('#merr', d), e); } };
  });
  $('#jfl', page).onsubmit = e => { e.preventDefault(); const f = formData(e.target); location.hash = '#/journal?' + qs(Object.fromEntries(Object.entries(f).filter(([, v]) => v))); };
  if ($('#jx', page)) $('#jx', page).onclick = () => journalExport();
  if (can('je')) { page.insertAdjacentHTML('beforeend', '<div class="card" id="jdbox" style="margin-top:14px"></div>'); journalDrafts($('#jdbox', page), acc).catch(() => {}); }
  if ($('#nj', page)) $('#nj', page).onclick = () => journalForm(acc, jeOb);
};
// a manual entry; j (0421) = the writer's own draft, finished and posted here
async function journalForm(acc, jeOb, j) {
  const post = acc.filter(a => !a.is_header); const ao = '<option value="">—</option>' + post.map(a => opt(a.code, a.code + ' · ' + uN(a.name))).join('');
  const ccs = (await ccList()).filter(c => c.active), co = ccs.length ? `<option value="">—</option>${ccs.map(c => opt(c.id, ccName(c))).join('')}` : '';
  const jb = await jlBranches(), bo = jb.list.length > 0;   // a branch per line (0272); a member limited to branches must pick one of his
  const row = (l = {}) => `<tr><td><select data-a>${ao}</select></td><td><input data-d type="number" step="0.01" min="0" value="${l.d || ''}" style="width:120px"></td><td><input data-c type="number" step="0.01" min="0" value="${l.c || ''}" style="width:120px"></td>${co ? `<td><select data-cc style="width:150px">${co}</select></td>` : ''}${bo ? `<td>${jlBrSel(jb, l.br)}</td>` : ''}${typeof dimCells === 'function' ? dimCells(l) : ''}<td><input data-m maxlength="200" value="${esc(l.m || '')}" placeholder="${esc(tr('بيان السطر'))}" style="min-width:140px"></td><td><button type="button" class="btn sm" data-jx aria-label="${esc(tr('حذف السطر'))}">×</button></td></tr>`;
  let d; const read = () => $$('#jl tr', d).map(tr => ({ a: $('[data-a]', tr).value, d: +$('[data-d]', tr).value || 0, c: +$('[data-c]', tr).value || 0, cc: $('[data-cc]', tr) ? $('[data-cc]', tr).value || null : null, br: jlBrRead(tr), m: $('[data-m]', tr).value.trim() || null, dims: typeof dimRead === 'function' ? dimRead(tr) : undefined }));
  d = modal(j ? tr('إكمال مسودة القيد') : 'قيد يدوي', `<div class="fg">${field('التاريخ', `<input type="date" name="date" value="${esc(j ? j.date : today())}">`)}${field('البيان', inp('memo', j && j.memo !== tr('مسودة قيد') ? j.memo : ''))}</div><div style="height:10px"></div><div class="tw"><table class="lines"><thead><tr><th>الحساب</th><th>مدين</th><th>دائن</th>${co ? '<th>مركز التكلفة</th>' : ''}${bo ? `<th>${esc(tr('الفرع'))}</th>` : ''}${typeof dimHeads === 'function' ? dimHeads() : ''}<th>${esc(tr('البيان'))}</th><th></th></tr></thead><tbody id="jl">${(j && j.lines.length ? j.lines : [{}, {}]).map(row).join('')}</tbody><tfoot><tr><td>${esc(tr('الإجمالي'))}</td><td class="num" id="jtd">0.00</td><td class="num" id="jtc">0.00</td>${co ? '<td></td>' : ''}${bo ? '<td></td>' : ''}<td></td><td></td></tr><tr><td>الفرق</td><td colspan="${co ? 3 : 2}" class="num" id="jd">0.00</td><td></td><td></td></tr></tfoot></table></div><button type="button" class="btn sm" id="ja" style="margin-top:8px">+ سطر</button>${can('je') ? ` <button type="button" class="btn sm" id="jsv" style="margin-top:8px">${esc(tr('حفظ كمسودة'))}</button>` : ''}`, {
    wide: true, ok: 'ترحيل', onOk: async f => {
        const lines = read().filter(l => l.a && (l.d || l.c));
        // 0368: a wrong number is named by its line; a date before the opening balances or ahead of today is asked about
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
  // 0421: kept unfinished, in or out of balance; the same checks wait for it at posting
  if ($('#jsv', d)) $('#jsv', d).onclick = () => busy($('#jsv', d), async () => { try { const f = formData($('#mform', d)), ls = read().filter(l => l.a || l.d || l.c);
    if (!f.date) throw new Error(tr('حدد التاريخ')); if (!ls.length) throw new Error(tr('أدخل سطرا واحدا على الأقل'));
    await db.rpc('jd_save', { p_company: S.cid, p_id: j ? j.id : null, p_doc: { date: f.date, memo: (f.memo || '').trim().length > 2 ? f.memo : tr('مسودة قيد'), lines: ls, open: true }, p_submit: false }); d.close(); toast(tr('حُفظت المسودة')); route(); } catch (e) { showErr($('#merr', d), e); } });
  $('#ja', d).onclick = () => $('#jl', d).insertAdjacentHTML('beforeend', row());
  $('#jl', d).addEventListener('click', ev => { const x = ev.target.closest('[data-jx]'); if (!x) return; if ($$('#jl tr', d).length > 2) { x.closest('tr').remove(); $('#jl', d).dispatchEvent(new Event('input')); } else toast(tr('القيد يحتاج سطرين على الأقل')); });
  $('#jl', d).addEventListener('input', () => { let td = 0, tc = 0; $$('#jl tr', d).forEach(tr => { td += +$('[data-d]', tr).value || 0; tc += +$('[data-c]', tr).value || 0; }); $('#jtd', d).textContent = money(td); $('#jtc', d).textContent = money(tc); $('#jd', d).textContent = money(Math.abs(td - tc)); $('#jd', d).className = 'num ' + (Math.abs(td - tc) < 0.005 ? 'ok' : 'bad'); });
  if (j) $('#jl', d).dispatchEvent(new Event('input'));
}

/* ===== chart of accounts ===== */
VIEWS['#/coa'] = async page => {
  cache.acc = null; const acc = await accounts();
  const tb = can('reports') || can('ledger') ? await db.rpc('trial_balance', { p_company: S.cid, p_as_of: today() }).catch(() => null) : null;
  const bal = {}; if (tb) { tb.forEach(r => bal[r.code] = n0(r.debit) - n0(r.credit));
    const kids = {}; acc.forEach(a => { if (a.parent_code) (kids[a.parent_code] = kids[a.parent_code] || []).push(a.code); });
    const sum = c => (bal[c] || 0) + (kids[c] || []).reduce((t, x) => t + sum(x), 0); acc.filter(a => a.is_header).forEach(a => bal[a.code] = sum(a.code)); }
  // the natural side: assets and expenses debit, the rest credit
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

/* ===== reports ===== */
// 0275 (owner's decision): depreciation is posted once a month at month end, as part of the close — a period ending in the current
// month says so while this month's run is still to come (dep_month_open: depreciable assets and no run for this month yet)
async function depNote(to) {
  if (!S.cid || !modOn('finance') || !to) return '';
  const on = await db.rpc('dep_month_open', { p_company: S.cid, p_to: to }).catch(() => false);
  return on ? `<div class="note small" data-depnote style="margin:8px 0">${esc(tr('إهلاك هذا الشهر يُرحَّل عند إقفاله، فلا يظهر في أرقام الشهر الجاري بعد'))}</div>` : '';
}
VIEWS['#/reports'] = async (page, arg, q) => {
  // «زائدة» 2026-12-22: the income statement and the balance sheet are the official ones in «القوائم المالية» (#/fs: comparison, fiscal year);
  // here they stay only by branch, which #/fs does not do. The VAT summary is the full return in «مركز الضرائب». Old links are carried there.
  const brs0 = await branchesList();
  { const r0 = q.get('r'), x = new URLSearchParams(); ['from', 'to'].forEach(k => q.get(k) && x.set(k, q.get(k)));
    if (r0 === 'vat' && can('vat')) { location.replace('#/tax?t=vat' + (x.toString() ? '&' + x : '')); return; }
    if ((r0 === 'is' || r0 === 'bs') && !brs0.length && (can('reports') || can('coa'))) { location.replace('#/fs' + (x.toString() ? '?' + x : '')); return; } }
  const tabs = [['tb', 'ميزان المراجعة', 'reports'], ...(brs0.length ? [['is', 'قائمة الدخل حسب الفرع', 'reports'], ['bs', 'المركز المالي حسب الفرع', 'reports']] : []), ['cf', 'التدفقات النقدية (الطريقة المباشرة)', 'reports'], ['ar', 'أعمار الذمم المدينة', 'sales'], ['ap', 'أعمار الذمم الدائنة', 'purch'], ['ledger', 'دفتر الأستاذ', 'ledger']].filter(t => can(t[2]));
  if (!tabs.length) { page.innerHTML = can('vat') ? `<div class="note"><a href="#/tax?t=vat">${esc(tr('إقرار ضريبة القيمة المضافة في مركز الضرائب'))}</a></div>` : '<div class="note">لا تملك صلاحية التقارير.</div>'; return; }
  const r = tabs.some(t => t[0] === q.get('r')) ? q.get('r') : tabs[0][0];
  // a report asked for by address that this account may not open: said, not silently swapped for another one (the trial: an
  // accountant without «financial statements» opening the trial balance got the aging report)
  const denied = q.get('r') && q.get('r') !== r;
  const to = q.get('to') || today(), from = q.get('from') || fyStart(to);
  const [acc, brs, bsc] = await Promise.all([accounts(), branchesList(), brScope()]);
  const ranged = ['tb', 'is', 'cf', 'vat', 'ledger'].includes(r), ccs = ['tb', 'ledger'].includes(r) ? ccTree(await ccList()) : [], dims = r === 'ledger' && typeof dimsLoad === 'function' ? await dimsLoad().catch(() => []) || [] : [];
  // 0272: the statements by branch: a member who sees every branch picks one (or the company-level lines); a limited one sees only his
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
    if (typeof VR_ROWS !== 'undefined' && can('vat')) rb.insertAdjacentHTML('afterbegin', `<div class="note small"><a href="#/tax?t=vat&from=${from}&to=${to}">${esc(tr('الإقرار ببنود الهيئة كاملة في مركز الضرائب'))}</a></div>`); }   // 0283
  if (r === 'ar' || r === 'ap') await rpAging(rb, r === 'ar' ? 'sales' : 'purchase', to, q.get('g') || 'party');
  if (r === 'ledger') { const code = q.get('code') || '1120', dv = (q.get('dv') || '').split(':');
    ledg = await rpLedger(rb, Object.assign({ from, to, codes: code === 'all' ? [] : [code], cc: q.get('cc') || null, br: brq }, dv[1] ? { slot: +dv[0], val: dv[1] } : {})); }
};

/* ===== ملف العميل الشامل (#/customer/<id>, 0148): balance, overdue and aging, sales and how fast he pays, open quotations and
   orders, latest invoices and receipts, opportunities, contracts, cheques and his sales rep — on one page ===== */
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
  relPartyBadge($('.head h1', page), p.id);   // 0316
};
// 0421: the supplier's file: what we owe him, what we buy, how we pay, his open orders; below it his documents, status and bank account (supFile)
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
// 0316: «طرف ذو علاقة» on a customer or supplier marked in governance (#/gov?t=rpt), for whoever may see governance
const relPartyTag = p => p && p.related_party && govR() ? ` <a class="badge wait" href="#/gov?t=rpt" data-st title="${esc(p.related_relation || '')}">${esc(tr('طرف ذو علاقة'))}</a>` : '';
async function relPartyBadge(el, id) {
  if (!el || !govR()) return;
  const [r] = await db.get('parties', { id: 'eq.' + id, select: 'related_party,related_relation' }).catch(() => []);
  if (r && r.related_party) el.insertAdjacentHTML('beforeend', relPartyTag(r));
}
