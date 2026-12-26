'use strict';
/* 0310: sales and customer service (consultant review 2026-12-21, batch b5) — the pieces other screens use:
   the company's sales settings (sales_settings), unit prices at 2–4 decimals, the credit panel and its approval, print templates for
   commercial documents, the till's return / drawer / supervisor code, server paging helpers and the ODS export.
   Screens of their own are in salesv.js (loaded when opened). */
const SALES_DEF = { price_dec: 2, credit_at: 'invoice', credit_strict: false, credit_hold_days: null, rep_own: false, rep_managers: [], early_disc_vat: 'none', sup_actions: [], ic_inbox: true, doc_tpl: {} };
async function salesSet(force) {
  if (force || !cache.salesset || cache.salesset.cid !== S.cid) cache.salesset = Object.assign({}, SALES_DEF, (await db.get('sales_settings', { company_id: 'eq.' + S.cid }).catch(() => []))[0], { cid: S.cid });
  return cache.salesset;
}
const priceDec = () => (cache.salesset && cache.salesset.cid === S.cid && +cache.salesset.price_dec) || 2;
const priceStep = () => ({ 2: '0.01', 3: '0.001', 4: '0.0001' })[priceDec()] || '0.01';
// a unit price with the company's decimals (amounts stay with two)
const moneyP = v => v == null || v === '' ? '—' : '\u2066' + curSign() + Number(v).toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: priceDec() }) + '\u2069';
const fxAmt = (v, cur) => `<span class="num" dir="ltr">${moneyN(v)} ${esc(cur)}</span>`;

/* ---------- credit: what the customer owes and has on order, and the approval of an override ---------- */
async function creditPanel(el, party, extra) {
  if (!el) return;
  el.innerHTML = ''; if (!party) return;
  const st = await db.rpc('credit_status', { p_company: S.cid, p_party: party }).catch(() => null); if (!st || !el.isConnected) return;
  const ex = n0(st.exposure) + n0(extra), lim = st.limit == null ? null : n0(st.limit), over = lim != null && ex > lim, held = !!st.held;
  const bits = [tr('الرصيد') + ' ' + money(st.balance), tr('أوامر مفتوحة') + ' ' + money(st.open_orders)];
  if (lim != null) bits.push(tr('حد الائتمان') + ' ' + money(lim));
  if (st.group && st.group.limit != null) bits.push(tr('حد المجموعة') + ' ' + money(st.group.limit) + ' · ' + tr('تعرض المجموعة') + ' ' + money(st.group.exposure));   // 0323
  if (n0(st.overdue_days)) bits.push(tr('أقدم تأخير') + ' ' + arCount(st.overdue_days, 'يوم'));
  const stop = (over && st.credit_at === 'order') || held;
  el.innerHTML = `<div class="${stop || over ? 'note' : 'small muted'}" role="status"${stop ? ' style="border-color:var(--bad,#c0392b);color:var(--bad,#c0392b)"' : ''}>${esc(bits.join(' · '))}${over ? ` · <b>${esc(tr('التعرض مع هذا المستند'))} ${money(ex)}</b>` : ''}
    ${stop ? `<div>${esc(tr(held ? 'العميل متأخر في السداد أكثر مما تسمح به المنشأة.' : 'يتجاوز حد الائتمان: لا يُحفظ أمر البيع ولا يُسلَّم إلا باعتماد مكتوب.'))}
      ${has('owner', 'admin', 'finance') ? ` <button type="button" class="btn sm" data-crap>${esc(tr('اعتماد التجاوز'))}</button>` : ` ${esc(tr('اطلب الاعتماد من المالك أو المدير المالي.'))}`}</div>` : ''}</div>`;
  const b = $('[data-crap]', el); if (b) b.onclick = () => creditApproveDlg(party, Math.ceil(ex), () => creditPanel(el, party, extra));
}
function creditApproveDlg(party, cap, done) {
  modal(tr('اعتماد تجاوز الائتمان'), `<div class="fg">${field('الحد المعتمد لهذا البيع (الرصيد مع الأوامر المفتوحة)', inp('cap', cap || '', 'type="number" min="1" step="0.01" required'))}
      ${field('صالح حتى', `<input type="date" name="until" value="${today()}" min="${today()}" max="${addDays(today(), 30)}">`)}${field('السبب', '<textarea name="r" rows="2" required minlength="5"></textarea>', 'wide')}</div>
    <p class="muted small">${esc(tr('يُسجَّل الاعتماد باسمك وسببه في سجل الائتمان، ويُستعمل لأمر بيع واحد وتسليماته وفواتيره.'))}</p>`, {
    ok: 'اعتماد', onOk: async f => { await db.rpc('credit_approve', { p_company: S.cid, p_party: party, p_cap: +f.cap, p_reason: f.r, p_until: f.until || null }); toast(tr('سُجّل الاعتماد')); if (done) done(); } });
}

/* ---------- print templates: the company's choices applied to the bilingual sheets (quote, order, delivery note, invoice) ---------- */
function docTpl(kind, html) {
  const t = ((cache.salesset && cache.salesset.cid === S.cid && cache.salesset.doc_tpl) || {})[kind]; if (!t) return html;
  const w = document.createElement('div'); w.innerHTML = html; const iv = w.querySelector('.iv'); if (!iv) return html;
  const tax = kind === 'invoice' || kind === 'credit', lang = tax && t.lang === 'en' ? 'both' : t.lang || 'both', c = S.company || {};
  if (!tax && (t.title_ar || t.title_en)) { const ti = iv.querySelector('.iv-title'); if (ti) ti.innerHTML = `<div>${esc(t.title_ar || '')}</div>${t.title_en ? `<div class="iv-en" dir="ltr">${esc(t.title_en)}</div>` : ''}`; }
  const cols = t.cols || {}, drop = [];
  if (cols.disc === false) drop.push(/Discount/); if (cols.unit === false) drop.push(/^Unit$/);
  iv.querySelectorAll('table.iv-lines').forEach(tb => { const hs = Array.from(tb.querySelectorAll('thead th')), ix = hs.map((h, i) => drop.some(re => re.test((h.querySelector('.iv-en') || h).textContent.trim())) ? i : -1).filter(i => i >= 0).reverse();
    ix.forEach(i => tb.querySelectorAll('tr').forEach(r => { if (r.children[i]) r.children[i].remove(); })); });
  if (cols.code) iv.querySelectorAll('table.iv-lines tbody tr').forEach(r => { const code = r.getAttribute('data-code'); if (code && r.firstElementChild) r.firstElementChild.insertAdjacentHTML('afterbegin', `<div class="small num" dir="ltr">${esc(code)}</div>`); });
  const L = (ar, en) => `<div>${esc(ar)}</div><div class="iv-en" dir="ltr">${esc(en)}</div>`;
  if (t.header) iv.querySelector('.iv-head').insertAdjacentHTML('afterend', `<p class="small" style="white-space:pre-wrap">${esc(t.header)}</p>`);
  const sh = t.show || {}, extra = [];
  if (sh.bank && c.iban) extra.push(`<tr><td>${L('الحساب البنكي (آيبان)', 'Bank account (IBAN)')}</td><td class="num" dir="ltr">${esc(c.iban)}</td></tr>`);
  if (sh.sign || sh.stamp) extra.push(`<tr>${sh.sign ? `<td>${L('التوقيع', 'Signature')}</td><td style="height:18mm"></td>` : ''}${sh.stamp ? `<td>${L('الختم', 'Stamp')}</td><td style="height:18mm;width:35mm"></td>` : ''}</tr>`);
  const foot = iv.querySelector('.iv-foot');
  if (extra.length) (foot || iv.lastElementChild).insertAdjacentHTML('beforebegin', `<table class="iv-meta"><tbody>${extra.join('')}</tbody></table>`);
  if (t.footer) (foot || iv.lastElementChild).insertAdjacentHTML('beforebegin', `<p class="small" style="white-space:pre-wrap">${esc(t.footer)}</p>`);
  if (lang === 'ar') iv.querySelectorAll('.iv-en').forEach(e => e.remove());
  if (lang === 'en') { iv.querySelectorAll('.iv-en').forEach(e => { const p = e.previousElementSibling; if (p && p.parentNode === e.parentNode && !p.classList.contains('iv-en')) p.remove(); e.classList.remove('iv-en'); e.removeAttribute('dir'); }); iv.setAttribute('dir', 'ltr'); }
  if (t.color) { iv.classList.add('iv-x'); iv.insertAdjacentHTML('afterbegin', `<style>.iv-x thead th{background:${t.color}!important;color:#fff!important}.iv-x .iv-title{color:${t.color}}</style>`); }
  return w.innerHTML;
}

/* ---------- the till: return or exchange, the drawer, a supervisor's code ---------- */
const posRetBtns = () => `<button type="button" class="btn" id="pret">${esc(tr('مرتجع أو استبدال'))}</button><button type="button" class="btn" id="pdrw">${esc(tr('فتح الدرج'))}</button>`;
function posRetBind(page, shift) {
  const r = $('#pret', page), d = $('#pdrw', page);
  if (r) r.onclick = () => posReturnDlg(shift);
  if (d) d.onclick = async () => { const s = await salesSet(); const need = (s.sup_actions || []).includes('drawer');
    modal(tr('فتح الدرج دون بيع'), `<div class="fg">${field('السبب', inp('r', '', 'required minlength="3"'), 'wide')}${need ? field('رمز المشرف', '<input name="pin" type="password" inputmode="numeric" autocomplete="off" maxlength="8" required>') : ''}</div>
      <p class="muted small">${esc(tr('يُسجَّل فتح الدرج باسمك وسببه. وعد لا يفتح الدرج آليا.'))}</p>`, {
      ok: 'تسجيل', onOk: async f => { const x = await db.rpc('pos_drawer_open', { p_company: S.cid, p_shift: shift.id, p_reason: f.r, p_pin: f.pin || null }); if (x && x.error) throw new Error(x.error); toast(tr('سُجّل فتح الدرج')); } }); };
}
async function posReturnDlg(shift) {
  const s = await salesSet(), need = (s.sup_actions || []).includes('return') || !can('void');
  const d = modal(tr('مرتجع أو استبدال'), `<div class="row" style="gap:6px"><input id="prn" dir="ltr" placeholder="${esc(tr('رقم الإيصال أو الفاتورة'))}" aria-label="${esc(tr('رقم الإيصال أو الفاتورة'))}" style="flex:1;min-width:0"><button type="button" class="btn" id="prf">${esc(tr('بحث'))}</button></div><div id="prt" hidden style="margin-top:8px"><label class="small" for="prtot">${esc(tr('إجمالي الإيصال كما هو مطبوع، لبيع من فرع آخر'))}</label><input id="prtot" dir="ltr" inputmode="decimal" autocomplete="off" maxlength="20" style="width:100%"></div><div id="prb" style="margin-top:10px"></div>`, { ok: null });
  const find = async () => {
    const no = $('#prn', d).value.trim(); if (!no) return;
    const box = $('#prb', d), tot = $('#prt', d).hidden ? '' : $('#prtot', d).value.trim(); let err = '';
    const v = await db.rpc('pos_receipt_find', { p_company: S.cid, p_no: no, p_total: tot || null }).catch(e => { err = e.message; return null; });
    if (!v) { box.innerHTML = `<div class="note">${esc(err || tr(tot ? 'لا يوجد إيصال بهذا الرقم وهذا الإجمالي' : 'لا توجد فاتورة بهذا الرقم في فروعك. إن كان البيع من فرع آخر فاكتب إجمالي الإيصال ثم ابحث'))}</div>`;
      if (!tot && !err) { $('#prt', d).hidden = false; $('#prtot', d).focus(); } return; }
    box.innerHTML = `<div class="small muted">${esc(v.other ? tr('بيع من فرع آخر') : uT(v.party) || '')} · ${fdate(v.date)} · ${money(v.total)}</div><fieldset id="prfm" style="border:0;padding:0;margin:0"><div class="tw"><table class="lines"><thead><tr><th>${esc(tr('الصنف'))}</th><th>${esc(tr('المتاح للإرجاع'))}</th><th>${esc(tr('الكمية'))}</th></tr></thead><tbody>
      ${(v.lines || []).filter(l => n0(l.left) > 0).map(l => `<tr><td>${esc(uT(l.item) || '')}<div class="small muted num">${moneyP(l.price)}</div></td><td class="num">${qtyTxt(l.left)}</td><td><input name="q_${l.line}" type="number" min="0" step="0.001" max="${l.left}" value="0" style="width:90px"></td></tr>`).join('')}</tbody></table></div>
      <div class="fg">${field('السبب', inp('r', '', 'required minlength="3"'), 'wide')}${field('الرد للعميل', `<select name="m">${opt('cash', tr('نقدا من الدرج'))}${opt('card', tr('إلى البطاقة'))}${opt('none', tr('بلا رد (يبقى رصيدا للعميل)'))}</select>`)}
      <label class="row" style="gap:6px"><input type="checkbox" name="x"> ${esc(tr('استبدال: أبيعه صنفا آخر بعد الرد'))}</label>${need ? field('رمز المشرف', '<input name="pin" type="password" inputmode="numeric" autocomplete="off" maxlength="8" required>') : ''}</div>
      <div id="pre"></div><button type="button" class="btn pri" id="prgo">${esc(tr('تسجيل المرتجع'))}</button></fieldset>`;
    $('#prgo', d).onclick = async () => { const f = formData($('#prfm', d)), ls = (v.lines || []).map(l => ({ line: l.line, qty: +(f['q_' + l.line] || 0) })).filter(x => x.qty > 0);
      if (!ls.length) return showErr($('#pre', d), tr('أدخل كمية لبند واحد على الأقل'));
      try { await busy($('#prgo', d), async () => { const x = await db.rpc('pos_return', { p_company: S.cid, p_shift: shift.id, p_invoice: v.id, p_lines: ls, p_refund: f.m, p_reason: f.r, p_pin: f.pin || null, p_exchange: !!f.x, p_no: v.no, p_total: v.other ? tot : null });
        if (x && x.error) throw new Error(x.error);
        d.close(); toast(tr('سُجّل المرتجع') + ' ' + (x.no || '') + (n0(x.refund) ? ' · ' + tr('الرد') + ' ' + money(x.refund) : ''));
        if (f.x && n0(x.refund)) toast(tr('اقبض المبلغ في البيع الجديد'));
        await posReturnSlip(x.note, n0(x.refund), f.m, v.no).catch(e => toast(e.message));   // 0368
        route(); }); } catch (er) { showErr($('#pre', d), er); } };
  };
  $('#prf', d).onclick = find; [$('#prn', d), $('#prtot', d)].forEach(x => x.onkeydown = e => { if (e.key === 'Enter') { e.preventDefault(); find(); } }); $('#prn', d).focus();
}

/* ---------- ODS (OpenDocument spreadsheet) from the tables of a block ---------- */
function tablesOds(root, name) {
  const tbs = Array.from(root.querySelectorAll('table')); if (!tbs.length) return toast(tr('لا توجد بيانات للتصدير'));
  const x = s => String(s == null ? '' : s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c])).replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u2060]/g, '');
  const num = t => { const v = String(t).replace(/[,\s\u2066\u2069\u20C1\u00A0]/g, ''); return /^-?\d+(\.\d+)?$/.test(v) ? v : null; };
  const cell = t => { const n = num(t); return n != null ? `<table:table-cell office:value-type="float" office:value="${n}"><text:p>${x(t)}</text:p></table:table-cell>` : `<table:table-cell office:value-type="string"><text:p>${x(t)}</text:p></table:table-cell>`; };
  const sheets = tbs.map((tb, i) => `<table:table table:name="${x(tr('جدول')) + ' ' + (i + 1)}">${tableRows(tb).map(r => `<table:table-row>${r.map(cell).join('')}</table:table-row>`).join('')}</table:table>`).join('');
  const content = `<?xml version="1.0" encoding="UTF-8"?><office:document-content xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" xmlns:table="urn:oasis:names:tc:opendocument:xmlns:table:1.0" xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" office:version="1.2"><office:body><office:spreadsheet>${sheets}</office:spreadsheet></office:body></office:document-content>`;
  const manifest = `<?xml version="1.0" encoding="UTF-8"?><manifest:manifest xmlns:manifest="urn:oasis:names:tc:opendocument:xmlns:manifest:1.0" manifest:version="1.2"><manifest:file-entry manifest:full-path="/" manifest:media-type="application/vnd.oasis.opendocument.spreadsheet"/><manifest:file-entry manifest:full-path="content.xml" manifest:media-type="text/xml"/></manifest:manifest>`;
  anSave(zipStore([['mimetype', 'application/vnd.oasis.opendocument.spreadsheet'], ['META-INF/manifest.xml', manifest], ['content.xml', content]], 'application/vnd.oasis.opendocument.spreadsheet'), (name || 'waad') + '.ods');
}
// a whole paged list (up to 5,000 rows) for export: the page function asked again without a page
async function pagedExport(rpc, args, cols, name) {
  const r = await db.rpc(rpc, Object.assign({}, args, { p_off: 0, p_lim: 500 })); let rows = r.rows || [];
  for (let o = 500; o < Math.min(r.total, 5000); o += 500) rows = rows.concat((await db.rpc(rpc, Object.assign({}, args, { p_off: o, p_lim: 500 }))).rows || []);
  const w = document.createElement('div'); w.innerHTML = tbl(cols, rows, { page: false }); exportMenu(w, name, name);
}

/* ---------- bell: shop orders past their promised date, intercompany invoices waiting ---------- */
async function salesNotifs(add, safe) {
  if (!S.cid || !S.session) return;
  if (can('sales')) { const late = await safe(db.get('shop_orders', { company_id: 'eq.' + S.cid, status: 'eq.accepted', delivered_at: 'is.null', deliver_by: 'lt.' + today(), select: 'id' })) || [];
    if (late.length) add(late.length + ' ' + tr('طلبات متجر تجاوزت موعد التسليم'), '#/shoporders', { hot: 1 }); }
  if (can('purch')) { const ic = await safe(db.get('ic_docs', { company_id: 'eq.' + S.cid, status: 'eq.pending', select: 'id' })) || [];
    if (ic.length) add(ic.length + ' ' + tr('فواتير واردة من شركات المجموعة'), '#/icinbox');
    const cn = await safe(db.get('ic_cn_docs', { company_id: 'eq.' + S.cid, status: 'eq.pending', select: 'id' })) || [];   // 0341
    if (cn.length) add(cn.length + ' ' + tr('إشعارات دائنة واردة من شركات المجموعة'), '#/icinbox'); }
}

/* ---------- leads from Excel or CSV, with duplicates found by the database ---------- */
const CRM_IMP_COLS = [['prospect', 'اسم الجهة', 'organisation|company|الشركة|المنشأة|الجهة'], ['contact_name', 'الشخص المسؤول', 'contact|name|الاسم|اسم المسؤول'], ['phone', 'الجوال', 'phone|mobile|الهاتف|رقم الجوال'],
  ['email', 'البريد', 'email|e-mail|البريد الإلكتروني'], ['title', 'عنوان الفرصة', 'title|opportunity|الفرصة'], ['value', 'القيمة المتوقعة', 'value|amount|القيمة'], ['expected_close', 'تاريخ الإغلاق المتوقع', 'close date|expected close'],
  ['source', 'المصدر', 'source'], ['note', 'ملاحظات', 'note|notes']];
function crmImportDlg(pipelines) {
  const norm = s => String(s == null ? '' : s).trim().toLowerCase().replace(/\s+/g, ' ');
  const d = modal(tr('استيراد عملاء محتملين من Excel'), `<p class="small muted" style="margin-top:0">${esc(tr('صف العناوين أولا. يُكشف المكرر بالجوال (بأي صيغة) والبريد واسم الجهة، مقابل الفرص المفتوحة والعملاء وصفوف الملف نفسه.'))}</p>
    <div class="row" style="gap:8px;flex-wrap:wrap"><button type="button" class="btn" id="cimt">${esc(tr('تنزيل القالب'))}</button><label class="btn pri" style="margin:0;color:var(--prim-ink)">${esc(tr('اختيار الملف'))}<input type="file" id="cimf" accept=".xlsx,.csv" hidden></label></div><div id="cimb" style="margin-top:10px"></div>`, { wide: true, ok: null });
  $('#cimt', d).onclick = () => anSave(templateXlsx([CRM_IMP_COLS.map(c => tr(c[1]))]), 'leads.xlsx');
  $('#cimf', d).onchange = async ev => { const file = ev.target.files[0]; if (!file) return;
    let sh; try { sh = await readSheetFile(file); } catch (e) { return showErr($('#cimb', d), e); }
    const idx = {}; sh.hdr.forEach((h, i) => { const n = norm(h); for (const [k, ar, alt] of CRM_IMP_COLS) if (!(k in idx) && [ar, trTo(ar), ...alt.split('|')].some(a => norm(a) === n)) { idx[k] = i; break; } });
    const rows = sh.body.map(({ r }) => { const x = {}; Object.entries(idx).forEach(([k, i]) => { const v = String(r[i] == null ? '' : r[i]).trim(); if (v) x[k] = v; }); return x; }).filter(x => Object.keys(x).length);
    const box = $('#cimb', d);
    if (!('prospect' in idx) && !('contact_name' in idx)) { box.innerHTML = `<div class="err">${esc(tr('لم أجد عمود اسم الجهة أو الشخص المسؤول'))}</div>`; return; }
    box.innerHTML = `<div class="note">${rows.length} ${esc(tr('سطر'))} · ${esc(tr('الأعمدة المعروفة'))}: ${Object.keys(idx).map(k => esc(tr(CRM_IMP_COLS.find(c => c[0] === k)[1]))).join('، ')}</div>
      <div class="fg">${field('المكرر', `<select id="cimm">${opt('skip', tr('لا تضفه، واعرضه في القائمة'))}${opt('add', tr('أضفه، واعرضه في القائمة'))}</select>`)}${pipelines && pipelines.length ? field('خط البيع', `<select id="cimp"><option value="">—</option>${pipelines.map(p => opt(p.id, uN(p.name))).join('')}</select>`) : ''}</div>
      <button type="button" class="btn pri" id="cimg">${esc(tr('استيراد'))} ${rows.length}</button><div id="cimr"></div>`;
    $('#cimg', d).onclick = async e => { try { await busy(e.target, async () => {
      const r = await db.rpc('crm_import', { p_company: S.cid, p_rows: rows, p_mode: $('#cimm', d).value, p_pipeline: ($('#cimp', d) || {}).value || null });
      $('#cimr', d).innerHTML = `<div class="note">${esc(tr('أُضيف'))} <b class="num">${r.added}</b> · ${esc(tr('مكرر لم يُضف'))} <b class="num">${r.skipped}</b>${r.errors.length ? ' · ' + esc(tr('أخطاء')) + ' <b class="num">' + r.errors.length + '</b>' : ''}</div>
        ${r.dups.length || r.errors.length ? tbl([{ t: 'السطر', h: x => `<span class="num">${x.row + 1}</span>` }, { t: 'الاسم', h: x => esc(uN(x.name) || '') }, { t: 'السبب', h: x => esc(x.why || x.msg || '') }], r.dups.concat(r.errors), { page: false }) : ''}`; }); } catch (er) { showErr($('#cimr', d), er); } };
  };
}
// open leads that look like one, merged into the oldest (the other is closed as a duplicate, never deleted)
async function crmDupesDlg() {
  const g = await db.rpc('crm_dupes', { p_company: S.cid });
  const BY = { phone: 'الجوال', email: 'البريد', name: 'اسم الجهة' };
  const d = modal(tr('فرص مكررة'), g.length ? g.map((x, i) => `<div class="card" style="padding:10px"><b>${esc(tr(BY[x.by]))}</b>: <span class="num" dir="ltr">${esc(x.key)}</span>
      ${x.leads.map((l, j) => `<div class="row" style="justify-content:space-between;gap:6px;margin-top:4px"><a href="#/crm/${l.id}"><span class="num">${esc(l.no)}</span> ${esc(uT(l.title))}</a>${j ? `<button type="button" class="btn sm" data-mg="${i}:${j}">${esc(tr('دمج في الأقدم'))}</button>` : `<span class="badge ok">${esc(tr('الأقدم'))}</span>`}</div>`).join('')}</div>`).join('')
    : `<div class="empty">${esc(tr('لا توجد فرص مكررة'))}</div>`, { ok: null, wide: true });
  $$('[data-mg]', d).forEach(b => b.onclick = async () => { const [i, j] = b.dataset.mg.split(':').map(Number); try { await busy(b, () => db.rpc('crm_merge', { p_keep: g[i].leads[0].id, p_dup: g[i].leads[j].id })); toast(tr('دُمجت')); d.close(); route(); } catch (e) { toast(e.message); } });
}

// «زائدة» 2026-12-22 (0311): the parts the company uses, so the menu hides the others (owner/admin; the pages still open by address)
const USES_T = { pos: ['نستخدم نقطة البيع', 'الكاشير والعروض والكوبونات وبطاقات الهدايا وشاشات المطعم. دونها تختفي من القائمة ولا تُحذف بياناتها.'],
  cs: ['نستخدم خدمة العملاء', 'التذاكر والخدمة الميدانية وقاعدة المعرفة والإرجاع والشكاوى ورضا العملاء. دونها تختفي من القائمة إلا لفريق الدعم.'],
  mfg: ['نصنّع منتجاتنا', 'قوائم المكونات وأوامر الإنتاج وجدول الإنتاج ومراكز العمل. دونها تختفي من قائمة المخزون.'] };
function usesCard(ks, extra, bid = 'usess') {
  const own = has('owner', 'admin');
  return `<div class="card" id="usesc"><h2>${esc(tr('ما تستخدمه منشأتك'))}</h2>${ks.map(k => `<label class="row" style="gap:8px;align-items:flex-start;margin:0 0 10px;flex-wrap:nowrap"><input type="checkbox" data-uses="${k}" style="width:auto;margin-top:5px" ${usesOn(k) ? 'checked' : ''} ${own ? '' : 'disabled'}><span><b>${esc(tr(USES_T[k][0]))}</b><br><span class="small muted">${esc(tr(USES_T[k][1]))}</span></span></label>`).join('')}
    ${extra || ''}${own ? `<button type="button" class="btn" id="${bid}">${esc(tr('حفظ'))}</button>` : `<p class="small muted">${esc(tr('يغيّرها المالك أو الإدارة.'))}</p>`}</div>`;
}
function usesBind(page, more, bid = 'usess') {
  const b = $('#' + bid, page); if (!b) return;
  b.onclick = () => busy(b, async () => { try { const row = {}; $$('[data-uses]', page).forEach(c => row['uses_' + c.dataset.uses] = c.checked); Object.assign(row, more ? more() : {});
    await db.upd('companies', { id: 'eq.' + S.cid }, row); await loadContext(); toast(tr('تم الحفظ')); route(); } catch (e) { toast(e.message); } });
}
