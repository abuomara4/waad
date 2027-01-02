'use strict';
/* ===== 0320: finance capabilities from the «غير موجودة» list — company cards, leases for the lessor, operating segments (IFRS 8),
   earnings per share (IAS 33), the group accountant (read only). Bank statement formats: finnewpure.js (BSF), used by finance2.js. ===== */

/* ---------- company credit cards (finance) ---------- */
const CC_ST = { new: ['بانتظار الموظف', 'wait'], explained: ['بانتظار المالية', 'info'], posted: ['مرحّلة', 'ok'], excluded: ['مستبعدة', ''] };
const ccBadge = s => `<span class="badge ${(CC_ST[s] || ['', ''])[1]}">${esc(tr((CC_ST[s] || [s])[0]))}</span>`;
// a card statement from Excel / CSV: date, merchant (or description), reference, amount — or debit and credit columns
async function cardRowsFromFile(file) {
  const { hdr, body } = await readSheetFile(file), h = hdr.map(x => String(x || '').toLowerCase().trim()), fi = re => h.findIndex(x => re.test(x));
  const cD = fi(/date|تاريخ/), cM = fi(/merchant|desc|details|narr|التاجر|بيان|وصف|تفاصيل/), cR = fi(/ref|مرجع/), cA = fi(/^amount$|^المبلغ$|مبلغ/), cDr = fi(/debit|purchase|مدين|شراء|خصم/), cCr = fi(/credit|refund|دائن|استرداد/);
  if (cD < 0 || (cA < 0 && cDr < 0 && cCr < 0)) throw new Error(tr('لم نجد عمود التاريخ والمبلغ (أو مدين ودائن) في الكشف'));
  const num = v => +NUMX.num(v) || 0, dt = v => { const s = String(v || '').trim(); let m;
    if ((m = /(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})/.exec(s))) return `${m[1]}-${m[2].padStart(2, '0')}-${m[3].padStart(2, '0')}`;
    if ((m = /(\d{1,2})[-/.](\d{1,2})[-/.](\d{4})/.exec(s))) return `${m[3]}-${m[2].padStart(2, '0')}-${m[1].padStart(2, '0')}`; return null; };
  // on a card statement a purchase is a debit (+ owed to the bank), a refund or payment a credit (−)
  return body.map(({ r }, i) => ({ day: dt(r[cD]), merchant: cM >= 0 ? String(r[cM] || '') : '', ref: cR >= 0 ? String(r[cR] || '') : '', seq: i,
    amount: cA >= 0 ? num(r[cA]) : num(r[cDr]) - num(r[cCr]) })).filter(x => x.day && x.amount);
}
async function cardExplainForm(t, fin) {
  const [acc, ccs] = await Promise.all([db.get('accounts', { company_id: 'eq.' + S.cid, type: 'eq.exp', is_header: 'eq.false', select: 'code,name,name_en,inactive', order: 'code' }).catch(() => []),
    db.get('cost_centers', { company_id: 'eq.' + S.cid, select: 'id,code,name,name_en,active', order: 'code' }).catch(() => [])]);
  const d = modal(tr('بيان حركة البطاقة'), `<p class="small">${fdate(t.day)} · <b data-nt>${esc(t.merchant || '')}</b> · <b class="num">${money(t.amount)}</b></p><div class="fg">
      ${field('الغرض', inp('purpose', t.purpose || '', 'required maxlength="300"'), 'wide')}
      <label class="row small wide" style="gap:6px"><input type="checkbox" name="personal" style="width:auto"${t.personal ? ' checked' : ''}> ${esc(tr('مشتريات شخصية: تُسترد مني'))}</label>
      ${field('حساب المصروف', `<select name="account"><option value="">—</option>${acc.filter(a => !a.inactive).map(a => opt(a.code, a.code + ' · ' + ((LANG === 'en' && a.name_en) || uN(a.name)), t.exp_account)).join('')}</select>`)}
      ${field('ضريبة القيمة المضافة في الفاتورة', inp('vat', t.vat || 0, 'type="number" min="0" step="0.01"'))}
      ${field('الرقم الضريبي للبائع (من الفاتورة)', inp('vat_no', t.vat_no || '', 'dir="ltr" inputmode="numeric" maxlength="15"'))}
      ${field('مركز التكلفة', `<select name="cc">${none(t.cost_center_id)}${ccs.filter(c => c.active !== false).map(c => opt(c.id, ccName(c), t.cost_center_id)).join('')}</select>`)}
      ${field('صورة الفاتورة (صورة أو PDF)', '<input type="file" name="rf" accept="image/*,.pdf">', 'wide')}</div>
      <p class="muted small">${esc(tr('ضريبة المدخلات لا تُخصم إلا بفاتورة فيها الرقم الضريبي للبائع.'))}</p>`, {
    onOk: async f => {
      const fl = $('input[name=rf]', d).files[0], a = fl ? await readAttachment(fl) : null;   // 0369: a file that is refused stops here, before anything is saved
      await db.rpc('corp_card_explain', { p_txn: t.id, p: { purpose: f.purpose, personal: !!f.personal, account: f.account, vat: +f.vat || 0, vat_no: blank((f.vat_no || '').trim()), cc: blank(f.cc) } });
      if (a) { await db.rpc('corp_card_receipt_set', { p_txn: t.id, p: a }); }
      toast(tr('تم الحفظ')); route(); } });
}
async function cardReceiptOpen(id) {
  const [r] = await db.get('corp_card_receipts', { txn_id: 'eq.' + id }); if (!r) { toast(tr('لا توجد فاتورة مرفقة')); return; }
  const b = shellDataBlob('data:' + r.mime + ';base64,' + r.data); window.open(URL.createObjectURL(b), '_blank');
}
VIEWS['#/cards'] = async page => {
  if (!can('je')) { page.innerHTML = `<p class="muted">${esc(tr('غير مصرح'))}</p>`; return; }
  const q = new URLSearchParams((location.hash.split('?')[1] || '')), st = q.get('s') || 'open', cf = q.get('c') || '';
  const [cards, emps, txs, sets] = await Promise.all([(S.lim ? Promise.reject() : db.rpc('corp_card_summary', { p_company: S.cid })).catch(() => db.get('corp_cards', { company_id: 'eq.' + S.cid, select: 'id,name,last4,holder_emp,card_limit,active', order: 'name' }).catch(() => [])), db.get('employees', { company_id: 'eq.' + S.cid, end_date: 'is.null', select: 'id,full_name,emp_no', order: 'full_name' }).catch(() => []),
    db.get('corp_card_txns', Object.assign({ company_id: 'eq.' + S.cid, order: 'day.desc,created_at.desc', limit: 1000 }, st === 'open' ? { status: 'in.(new,explained)' } : st === 'all' ? {} : { status: 'eq.' + st }, cf ? { card_id: 'eq.' + cf } : {})),
    db.get('corp_card_settlements', { company_id: 'eq.' + S.cid, order: 'date.desc', limit: 50 }).catch(() => [])]);
  const em = {}; emps.forEach(e => em[e.id] = e.full_name); const cn = {}; cards.forEach(c => cn[c.id] = c.name + ' ••' + c.last4);
  const owed = cards.reduce((a, c) => a + n0(c.posted) - n0(c.paid), 0);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('بطاقات الشركة الائتمانية'))}</h1><div class="muted">${esc(tr('استورد كشف البطاقة، فتصل كل حركة لحامل البطاقة ليكتب غرضها ويرفق فاتورتها، ثم ترحّلها المالية وتسدد الكشف من البنك.'))}</div></div>
      <div class="row" style="gap:6px"><button type="button" class="btn pri" id="ccn">+ ${esc(tr('بطاقة'))}</button></div></div>
    <div class="g3"><div class="card kpi"><div class="muted small">${esc(tr('مستحق للبنك على البطاقات'))}</div><div class="v">${money(owed)}</div></div>
      <div class="card kpi"><div class="muted small">${esc(tr('بانتظار الموظفين'))}</div><div class="v num">${cards.reduce((a, c) => a + n0(c.new), 0)}</div></div>
      <div class="card kpi"><div class="muted small">${esc(tr('بانتظار المالية'))}</div><div class="v num">${cards.reduce((a, c) => a + n0(c.explained), 0)}</div></div></div>
    <div class="card">${tbl([{ t: 'البطاقة', h: c => `<b data-nt>${esc(c.name)}</b> <span class="num">••${esc(c.last4)}</span>${c.active ? '' : ` <span class="badge">${esc(tr('موقوفة'))}</span>`}` },
      { t: 'الحامل', h: c => `<span data-nt>${esc(c.holder_name || '—')}</span>` }, { t: 'الحد', r: 1, h: c => c.limit ? money(c.limit) : '—' }, { t: 'مرحّل', r: 1, h: c => money(c.posted) }, { t: 'مسدد', r: 1, h: c => money(c.paid) },
      { t: 'المستحق', r: 1, h: c => `<b>${money(n0(c.posted) - n0(c.paid))}</b>` }, { t: 'آخر حركة', h: c => c.last_day ? fdate(c.last_day) : '—' },
      { t: '', h: c => `<label class="btn sm" style="margin:0">${esc(tr('استيراد كشف'))}<input type="file" data-cci="${c.id}" accept=".xlsx,.csv" hidden></label> <button type="button" class="btn sm" data-ccp="${c.id}">${esc(tr('سداد'))}</button> <button type="button" class="btn sm" data-cce="${c.id}">${esc(tr('تعديل'))}</button>` }],
      cards, { empty: 'لا توجد بطاقات' })}</div>
    <div class="card"><div class="row" style="justify-content:space-between;gap:8px;flex-wrap:wrap;align-items:center"><h2 style="margin:0">${esc(tr('الحركات'))}</h2>
      <div class="row" style="gap:6px"><select id="ccs" style="width:auto" aria-label="${esc(tr('الحالة'))}">${[['open', 'المفتوحة'], ['new', 'بانتظار الموظف'], ['explained', 'بانتظار المالية'], ['posted', 'مرحّلة'], ['excluded', 'مستبعدة'], ['all', 'الكل']].map(([v, t]) => opt(v, tr(t), st)).join('')}</select>
        <select id="ccf" style="width:auto" aria-label="${esc(tr('البطاقة'))}"><option value="">${esc(tr('كل البطاقات'))}</option>${cards.map(c => opt(c.id, uN(c.name) + ' ••' + c.last4, cf)).join('')}</select>
        ${can('jepost') ? `<button type="button" class="btn pri sm" id="ccpost">${esc(tr('ترحيل المحدد'))}</button>` : ''}</div></div>
      ${tbl([{ t: '', h: t => t.status === 'explained' && can('jepost') ? `<input type="checkbox" data-cck="${t.id}" ${t.explained_by === (S.session && S.session.user && S.session.user.id) ? '' : 'checked'} aria-label="${esc(tr('ترحيل'))}" style="width:auto">` : '' },
        { t: 'التاريخ', h: t => fdate(t.day) }, { t: 'البطاقة', h: t => `<span data-nt>${esc(cn[t.card_id] || '')}</span>` }, { t: 'التاجر', h: t => `<span data-nt>${esc(t.merchant || '')}</span>` },
        { t: 'المبلغ', r: 1, h: t => `<span class="${n0(t.amount) < 0 ? 'ok' : ''}">${money(t.amount)}</span>` }, { t: 'الموظف', h: t => `<span data-nt>${esc(em[t.employee_id] || '—')}</span>` },
        { t: 'الغرض', h: t => t.personal ? `<span class="badge wait">${esc(tr('شخصية'))}</span> ` + esc(uT(t.purpose) || '') : esc(uT(t.purpose) || '') + (t.exp_account ? ` <span class="small muted num">${esc(t.exp_account)}</span>` : '') + (n0(t.vat) ? ` <span class="small muted">${esc(tr('ضريبة'))} ${money(t.vat)}</span>` : '') },
        { t: 'الحالة', h: t => ccBadge(t.status) + (t.note ? `<div class="small muted">${esc(uN(t.note))}</div>` : '') },
        { t: '', h: t => ['new', 'explained'].includes(t.status) ? `<button type="button" class="btn sm" data-ccx="${t.id}">${esc(tr('بيان'))}</button> <button type="button" class="btn sm" data-cca="${t.id}">${esc(tr('إسناد'))}</button> <button type="button" class="btn sm" data-ccd="${t.id}">${esc(tr('استبعاد'))}</button> <button type="button" class="btn sm" data-ccr="${t.id}">${esc(tr('الفاتورة'))}</button>` : `<button type="button" class="btn sm" data-ccr="${t.id}">${esc(tr('الفاتورة'))}</button>` }],
        txs, { empty: 'لا توجد حركات' })}</div>
    ${sets.length ? `<div class="card"><h2>${esc(tr('سداد البطاقات'))}</h2>${tbl([{ t: 'التاريخ', h: s => fdate(s.date) }, { t: 'البطاقة', h: s => `<span data-nt>${esc(cn[s.card_id] || '')}</span>` }, { t: 'من حساب', h: s => `<span class="num">${esc(s.bank_account)}</span>` }, { t: 'المبلغ', r: 1, h: s => money(s.amount) }], sets)}</div>` : ''}`;
  const go = () => { const p = new URLSearchParams(); p.set('s', $('#ccs', page).value); if ($('#ccf', page).value) p.set('c', $('#ccf', page).value); location.hash = '#/cards?' + p; };
  $('#ccs', page).onchange = go; $('#ccf', page).onchange = go;
  const cardForm = c => modal(c ? uN(c.name) : tr('بطاقة جديدة'), `<div class="fg">${field('اسم البطاقة', inp('name', c ? c.name : '', 'required maxlength="80" placeholder="' + esc(tr('بطاقة المشتريات')) + '"'))}
      ${field('آخر 4 أرقام', inp('last4', c ? c.last4 : '', 'required dir="ltr" inputmode="numeric" maxlength="4" pattern="[0-9]{4}"'))}
      ${field('حامل البطاقة', `<select name="holder">${none(c && c.holder)}${emps.map(e => opt(e.id, uT(e.full_name) + (e.emp_no ? ' · ' + e.emp_no : ''), c && c.holder)).join('')}</select>`)}
      ${field('حد البطاقة (اختياري)', inp('limit', c && c.limit ? c.limit : '', 'type="number" min="1" step="0.01"'))}
      ${c ? `<label class="row small wide" style="gap:6px"><input type="checkbox" name="active" style="width:auto"${c.active ? ' checked' : ''}> ${esc(tr('فعّالة'))}</label>` : ''}</div>
      <p class="muted small">${esc(tr('لا يُحفظ رقم البطاقة كاملا: آخر 4 أرقام فقط.'))}</p>`, {
    onOk: async f => { if (!/^\d{4}$/.test((f.last4 || '').trim())) throw new Error(tr('آخر 4 أرقام من البطاقة'));
      await db.rpc('corp_card_save', { p_company: S.cid, p: { id: c ? c.id : null, name: f.name, last4: f.last4.trim(), holder: blank(f.holder), limit: blank(f.limit), active: c ? !!f.active : true } }); toast(tr('تم الحفظ')); route(); } });
  $('#ccn', page).onclick = () => cardForm(null);
  $$('[data-cce]', page).forEach(b => b.onclick = () => cardForm(cards.find(c => c.id === b.dataset.cce)));
  $$('[data-cci]', page).forEach(inpEl => inpEl.onchange = async ev => { const file = ev.target.files[0]; if (!file) return;
    try { const rows = await cardRowsFromFile(file), r = await db.rpc('corp_card_import', { p_card: inpEl.dataset.cci, p_rows: rows });
      toast(tr('أُضيفت') + ' ' + r.added + (r.duplicates ? ' · ' + tr('مكررة') + ' ' + r.duplicates : '')); route(); } catch (e) { toast(e.message); } });
  $$('[data-ccp]', page).forEach(b => b.onclick = async () => { const c = cards.find(x => x.id === b.dataset.ccp), banks = (await accounts()).filter(a => a.parent_code === '1100' && !a.is_header);
    modal(tr('سداد البطاقة') + ' ' + uN(c.name), `<div class="fg">${field('المبلغ', inp('amount', Math.max(0, r2(n0(c.posted) - n0(c.paid))) || '', 'type="number" min="0.01" step="0.01" required'))}${field('التاريخ', inp('date', today(), 'type="date" required'))}
        ${field('من حساب', `<select name="bank">${banks.map(a => opt(a.code, a.code + ' · ' + ((LANG === 'en' && a.name_en) || uN(a.name)), '1120')).join('')}</select>`)}</div>`,
      { ok: 'ترحيل', onOk: async f => { await db.rpc('corp_card_settle', { p_card: c.id, p: { amount: +f.amount, date: f.date, bank: f.bank } }); toast(tr('تم الترحيل')); route(); } }); });
  $$('[data-ccx]', page).forEach(b => b.onclick = () => cardExplainForm(txs.find(t => t.id === b.dataset.ccx), true));
  $$('[data-ccr]', page).forEach(b => b.onclick = () => cardReceiptOpen(b.dataset.ccr).catch(e => toast(e.message)));
  $$('[data-cca]', page).forEach(b => b.onclick = () => { const t = txs.find(x => x.id === b.dataset.cca);
    modal(tr('إسناد الحركة لموظف'), `<div class="fg">${field('الموظف', `<select name="e">${none(t.employee_id)}${emps.map(e => opt(e.id, uT(e.full_name), t.employee_id)).join('')}</select>`)}</div>`,
      { onOk: async f => { await db.rpc('corp_card_assign', { p_txn: t.id, p_emp: blank(f.e) }); toast(tr('تم الحفظ')); route(); } }); });
  $$('[data-ccd]', page).forEach(b => b.onclick = () => modal(tr('استبعاد الحركة'), `<p class="muted small">${esc(tr('مثل سداد البطاقة نفسه أو حركة مكررة: لا تُرحّل.'))}</p><div class="fg">${field('السبب', inp('r', '', 'required maxlength="300"'), 'wide')}</div>`,
    { ok: 'استبعاد', onOk: async f => { await db.rpc('corp_card_exclude', { p_txn: b.dataset.ccd, p_reason: f.r }); toast(tr('تم')); route(); } }));
  if ($('#ccpost', page)) $('#ccpost', page).onclick = () => busy($('#ccpost', page), async () => { const ids = $$('[data-cck]:checked', page).filter(lfSeen).map(c => c.dataset.cck);
    if (!ids.length) { toast(tr('لا توجد حركات بانتظار المالية')); return; }
    const n = await db.rpc('corp_card_post', { p_txns: ids }); toast(tr('رُحّلت') + ' ' + n); route(); });
};
// the employee: the lines of the company card given to him, to explain with the invoice
VIEWS['#/mycards'] = async page => {
  if (!S.emp) { page.innerHTML = noEmpNote(); return; }
  const [txs, cards] = await Promise.all([db.get('corp_card_txns', { employee_id: 'eq.' + S.emp, order: 'day.desc', limit: 500 }), db.get('corp_cards', { company_id: 'eq.' + S.cid, select: 'id,name,last4' }).catch(() => [])]);
  const cn = {}; cards.forEach(c => cn[c.id] = c.name + ' ••' + c.last4);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('حركات بطاقة الشركة'))}</h1><div class="muted">${esc(tr('لكل حركة: اكتب غرضها وارفع صورة فاتورتها، أو حدّدها مشتريات شخصية تُسترد منك.'))}</div></div></div>
    <div class="card">${tbl([{ t: 'التاريخ', h: t => fdate(t.day) }, { t: 'البطاقة', h: t => `<span data-nt>${esc(cn[t.card_id] || '••')}</span>` }, { t: 'التاجر', h: t => `<span data-nt>${esc(t.merchant || '')}</span>` },
      { t: 'المبلغ', r: 1, h: t => money(t.amount) }, { t: 'الغرض', h: t => (t.personal ? `<span class="badge wait">${esc(tr('شخصية'))}</span> ` : '') + esc(uT(t.purpose) || '') }, { t: 'الحالة', h: t => ccBadge(t.status) },
      { t: '', h: t => ['new', 'explained'].includes(t.status) ? `<button type="button" class="btn sm ${t.status === 'new' ? 'pri' : ''}" data-mcx="${t.id}">${esc(tr(t.status === 'new' ? 'بيان' : 'تعديل'))}</button>` : '' }], txs, { empty: 'لا توجد حركات' })}</div>`;
  $$('[data-mcx]', page).forEach(b => b.onclick = () => cardExplainForm(txs.find(t => t.id === b.dataset.mcx), false));
};
function cardNavEmp(it) { if (S.myCard) it.push({ h: '#/mycards', t: 'بطاقة الشركة', pill: S.myCard > 0 ? S.myCard : null }); }

/* ---------- leases for the lessor (IFRS 16 ¶81, ¶90, ¶97) ---------- */
const LSR_ST = { draft: ['مسودة', 'wait'], active: ['ساري', 'ok'], ended: ['منتهٍ', ''], cancelled: ['ملغى', 'bad'] };
VIEWS['#/lessor'] = async page => {
  if (!(can('sales') || can('je'))) { page.innerHTML = `<p class="muted">${esc(tr('غير مصرح'))}</p>`; return; }
  const [rows, parties, rep, brs] = await Promise.all([db.get('lessor_leases', { company_id: 'eq.' + S.cid, order: 'created_at.desc' }),
    db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.customer', select: 'id,name', order: 'name' }).catch(() => []), S.lim ? null : db.rpc('lessor_report', { p_company: S.cid, p_as_of: today() }).catch(() => null), db.get('branches', { company_id: 'eq.' + S.cid, select: 'id,name', order: 'code' }).catch(() => [])]);
  const pm = {}; parties.forEach(p => pm[p.id] = p.name); const EV = { 1: 'شهريا', 3: 'كل ربع سنة', 6: 'كل نصف سنة', 12: 'سنويا' };
  const mat = rep ? rep.maturity : [], yl = y => y >= 6 ? tr('بعد خمس سنوات') : tr('السنة') + ' ' + y;
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('عقود التأجير (المؤجر)'))}</h1><div class="muted">${esc(tr('عقارات أو معدات تؤجرها المنشأة: لكل عقد مستأجر وإيجار ودورية، ويُصدر وعد فاتورة الإيجار لكل فترة مستحقة، ويُسجل تأمين المستأجر ورده. عقد الإيجار التشغيلي يُثبت إيراده على مدى العقد (المعيار الدولي 16، الفقرة 81).'))}</div></div>
      <div class="row" style="gap:6px"><button type="button" class="btn" id="lsrp">${esc(tr('طباعة'))}</button>${can('sales') ? `<button type="button" class="btn" id="lsrb">${esc(tr('إصدار فواتير الإيجار المستحقة'))}</button><button type="button" class="btn pri" id="lsrn">+ ${esc(tr('عقد تأجير'))}</button>` : ''}</div></div>
    <div id="lsrr"><div class="g3"><div class="card kpi"><div class="muted small">${esc(tr('عقود سارية'))}</div><div class="v num">${rep ? rep.active : '—'}</div></div>
      <div class="card kpi"><div class="muted small">${esc(tr('إيراد التأجير آخر 12 شهرا'))}</div><div class="v">${rep ? money(rep.income) : '—'}</div></div>
      <div class="card kpi"><div class="muted small">${esc(tr('تأمينات المستأجرين المحتفظ بها'))}</div><div class="v">${rep ? money(rep.deposits_held) : '—'}</div></div></div>
    <div class="card"><h2>${esc(tr('الدفعات المتبقية حسب السنة (غير مخصومة)'))}</h2>${mat.length ? tbl([{ t: 'الفترة', h: m => esc(yl(+m.year)) }, { t: 'المبلغ قبل الضريبة', r: 1, h: m => money(m.amount) }], mat,
      { foot: `<td><b>${esc(tr('الإجمالي'))}</b></td><td class="r"><b>${money(mat.reduce((a, m) => a + n0(m.amount), 0))}</b></td>`, search: false }) : `<p class="muted small">${esc(tr('لا دفعات متبقية'))}</p>`}
      <p class="muted small">${esc(tr('إفصاح تحليل الاستحقاق للمؤجر: دفعات الإيجار غير المخصومة لكل سنة من السنوات الخمس القادمة ثم ما بعدها (المعيار الدولي 16، الفقرة 97).'))}</p></div>
    <div class="card">${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.no)}</span>` }, { t: 'العقار أو المعدة', h: r => esc(uT(r.subject)) + `<div class="small muted" data-nt>${esc(pm[r.party_id] || '')}</div>` },
      { t: 'من', h: r => fdate(r.start_date) }, { t: 'إلى', h: r => fdate(r.ended_on || r.end_date) }, { t: 'الإيجار', r: 1, h: r => money(r.rent) + `<div class="small muted">${esc(tr(EV[r.every]))}</div>` },
      { t: 'التأمين', r: 1, h: r => n0(r.deposit) ? money(r.deposit) + `<div class="small muted">${esc(tr({ none: 'لم يُستلم', held: 'محتفظ به', returned: 'رُدّ' }[r.deposit_status]))}</div>` : '—' },
      { t: 'الحالة', h: r => `<span class="badge ${LSR_ST[r.status][1]}">${esc(tr(LSR_ST[r.status][0]))}</span>` }], rows, { empty: 'لا توجد عقود', onRow: true })}</div></div>`;
  $('#lsrp', page).onclick = () => printBlock($('#lsrr', page), tr('عقود التأجير (المؤجر)'));
  const form = r => modal(r ? r.no : tr('عقد تأجير'), `<div class="fg">${field('العقار أو المعدة المؤجرة', inp('subject', r ? r.subject : '', 'required maxlength="200"'), 'wide')}
      ${field('المستأجر (عميل)', `<select name="party" required>${none(r && r.party_id)}${parties.map(p => opt(p.id, uN(p.name), r && r.party_id)).join('')}</select>`)}
      ${field('من', inp('start', r ? r.start_date : today(), 'type="date" required'))}${field('إلى', inp('end', r ? r.end_date : '', 'type="date" required'))}
      ${field('الإيجار لكل فترة (قبل الضريبة)', inp('rent', r ? r.rent : '', 'type="number" min="0.01" step="0.01" required'))}
      ${field('الدورية', `<select name="every">${[1, 3, 6, 12].map(v => opt(v, tr(EV[v]), r ? r.every : 1)).join('')}</select>`)}
      ${field('الفوترة', `<select name="advance">${opt('true', tr('مقدما (أول الفترة)'), String(r ? r.advance : true))}${opt('false', tr('مؤخرا (آخر الفترة)'), String(r ? r.advance : true))}</select>`)}
      ${field('نسبة ضريبة القيمة المضافة %', inp('vat', r ? r.vat_rate : 15, 'type="number" min="0" max="100" step="0.01"'))}
      ${field('تأمين مسترد', inp('deposit', r ? r.deposit : 0, 'type="number" min="0" step="0.01"'))}
      ${brs.length ? field('الفرع', `<select name="branch">${none(r && r.branch_id, tr('المنشأة كلها'))}${brs.map(b => opt(b.id, uN(b.name), r && r.branch_id)).join('')}</select>`) : ''}${field('ملاحظة', inp('note', r ? r.note || '' : '', 'maxlength="500"'), 'wide')}</div>
      <p class="muted small">${esc(tr('نسبة الضريبة يحددها محاسب المنشأة حسب نوع العقار (السكني يختلف عن التجاري)، وتُطبق فقط إذا كانت المنشأة مسجلة في ضريبة القيمة المضافة.'))}</p>`, {
    onOk: async f => { await db.rpc('lessor_lease_save', { p_company: S.cid, p: { id: r ? r.id : null, party: f.party, subject: f.subject, start: f.start, end: f.end, rent: +f.rent, every: +f.every, advance: f.advance === 'true', vat: +f.vat, deposit: +f.deposit || 0, note: f.note, ...(brs.length ? { branch: f.branch || '' } : {}) } });
      toast(tr('تم الحفظ')); route(); } });
  if ($('#lsrn', page)) $('#lsrn', page).onclick = () => form(null);
  if ($('#lsrb', page)) $('#lsrb', page).onclick = () => busy($('#lsrb', page), async () => { const n = await db.rpc('lessor_bill_due', { p_company: S.cid, p_through: today() }); toast(n ? tr('صدرت فواتير') + ': ' + n : tr('لا توجد فترات مستحقة')); route(); });
  bindRows(page, rows, async r => {
    const [bills, deps, banks] = await Promise.all([db.get('lessor_lease_bills', { lease_id: 'eq.' + r.id, order: 'period_start' }), db.get('lessor_lease_deposits', { lease_id: 'eq.' + r.id, order: 'created_at' }),
      accounts().then(a => a.filter(x => x.parent_code === '1100' && !x.is_header)).catch(() => [])]);
    const d = modal(r.no + ' · ' + uT(r.subject), `<p class="small"><span data-nt>${esc(pm[r.party_id] || '')}</span> · ${fdate(r.start_date)} – ${fdate(r.ended_on || r.end_date)} · ${money(r.rent)} ${esc(tr(EV[r.every]))} · ${esc(tr(r.advance ? 'مقدما' : 'مؤخرا'))}${r.end_reason ? ' · ' + esc(r.end_reason) : ''}</p>
      <div class="row" style="gap:6px;flex-wrap:wrap">${r.status === 'draft' && can('sales') ? `<button type="button" class="btn sm pri" id="lsa">${esc(tr('تفعيل العقد'))}</button><button type="button" class="btn sm" id="lse">${esc(tr('تعديل'))}</button><button type="button" class="btn sm danger" id="lsc">${esc(tr('إلغاء'))}</button>` : ''}
        ${r.status === 'active' && can('sales') ? `<button type="button" class="btn sm" id="lsend">${esc(tr('إنهاء العقد'))}</button>` : ''}
        ${can('jepost') && n0(r.deposit) && r.deposit_status === 'none' ? `<button type="button" class="btn sm" id="lsdi">${esc(tr('استلام التأمين'))}</button>` : ''}${can('jepost') && r.deposit_status === 'held' ? `<button type="button" class="btn sm" id="lsdo">${esc(tr('رد التأمين'))}</button>` : ''}</div>
      <h3>${esc(tr('الفواتير'))}</h3>${tbl([{ t: 'الفترة', h: b => fdate(b.period_start) + ' – ' + fdate(b.period_end) }, { t: 'المبلغ قبل الضريبة', r: 1, h: b => money(b.amount) + (n0(b.credited) ? `<div class="small muted">${esc(tr('أُعيد بإشعار دائن'))}: ${money(b.credited)}</div>` : '') }, { t: '', h: b => b.invoice_id ? `<a href="#/sales/${b.invoice_id}">${esc(tr('الفاتورة'))}</a>` : '' }], bills, { empty: 'لا توجد فواتير بعد', search: false })}
      ${deps.length ? `<h3>${esc(tr('التأمين'))}</h3>${tbl([{ t: 'التاريخ', h: x => fdate(x.date) }, { t: 'العملية', h: x => esc(tr(x.kind === 'receive' ? 'استلام' : 'رد')) }, { t: 'المبلغ', r: 1, h: x => money(x.amount) }, { t: 'المحتجز', r: 1, h: x => n0(x.kept) ? money(x.kept) : '—' }], deps, { search: false })}` : ''}`, { wide: true });
    const act = (st, ttl, extra) => modal(ttl, `<div class="fg">${extra || ''}${field('السبب', inp('r', '', st === 'active' ? 'maxlength="300"' : 'required maxlength="300"'), 'wide')}</div>`,
      { onOk: async f => { await db.rpc('lessor_lease_status', { p_id: r.id, p_status: st, p_date: f.d || null, p_reason: f.r || null }); toast(tr('تم')); route(); } });
    if ($('#lsa', d)) $('#lsa', d).onclick = async () => { await db.rpc('lessor_lease_status', { p_id: r.id, p_status: 'active', p_date: null, p_reason: null }).catch(e => toast(e.message)); route(); };
    if ($('#lse', d)) $('#lse', d).onclick = () => form(r);
    if ($('#lsc', d)) $('#lsc', d).onclick = () => act('cancelled', tr('إلغاء العقد'));
    if ($('#lsend', d)) $('#lsend', d).onclick = () => act('ended', tr('إنهاء العقد'), field('تاريخ الإنهاء', inp('d', today(), 'type="date" required'))
      + `<p class="muted small wide">${esc(tr('ما فُوتر مقدما بعد تاريخ الإنهاء يُعاد للمستأجر بإشعار دائن على فاتورته (الأيام غير المستخدمة)، ويحتاج ذلك صلاحية الإشعارات الدائنة.'))}</p>`);
    const dep = kind => modal(tr(kind === 'receive' ? 'استلام التأمين' : 'رد التأمين') + ' · ' + money(r.deposit), `<div class="fg">${field('التاريخ', inp('date', today(), 'type="date" required'))}
        ${field(kind === 'receive' ? 'إلى حساب' : 'من حساب', `<select name="account">${banks.map(a => opt(a.code, a.code + ' · ' + ((LANG === 'en' && a.name_en) || uN(a.name)), '1120')).join('')}</select>`)}
        ${kind === 'return' ? field('المحتجز (تلفيات أو إيجار غير مدفوع)', inp('kept', 0, 'type="number" min="0" step="0.01"')) + field('سبب الاحتجاز', inp('reason', '', 'maxlength="200"'), 'wide') : ''}</div>`,
      { ok: 'ترحيل', onOk: async f => { await db.rpc('lessor_deposit', { p_id: r.id, p: { kind, date: f.date, account: f.account, kept: +f.kept || 0, reason: f.reason || '' } }); toast(tr('تم الترحيل')); route(); } });
    if ($('#lsdi', d)) $('#lsdi', d).onclick = () => dep('receive');
    if ($('#lsdo', d)) $('#lsdo', d).onclick = () => dep('return');
  });
};

/* ---------- operating segments (IFRS 8) ---------- */
VIEWS['#/segments'] = async page => {
  if (!(can('reports') || can('coa'))) { page.innerHTML = `<p class="muted">${esc(tr('غير مصرح'))}</p>`; return; }
  const q = new URLSearchParams((location.hash.split('?')[1] || '')), to = q.get('to') || today(), from = q.get('from') || fyStart(to);
  const [segs, brs, ccs, dims, vals, rep] = await Promise.all([db.get('fin_segments', { company_id: 'eq.' + S.cid, order: 'code' }),
    db.get('branches', { company_id: 'eq.' + S.cid, select: 'id,code,name', order: 'code' }).catch(() => []), db.get('cost_centers', { company_id: 'eq.' + S.cid, select: 'id,code,name,name_en', order: 'code' }).catch(() => []),
    db.get('analytic_dims', { company_id: 'eq.' + S.cid, order: 'slot' }).catch(() => []), db.get('analytic_values', { company_id: 'eq.' + S.cid, order: 'slot,code' }).catch(() => []),
    can('reports') ? db.rpc('segment_report', { p_company: S.cid, p_from: from, p_to: to }).catch(e => ({ err: e.message })) : null]);
  const BAS = { branch: 'الفروع', cc: 'مراكز التكلفة', dim: 'بُعد تحليلي' };
  const memName = (b, id) => { const x = b === 'branch' ? brs.find(v => v.id === id) : b === 'cc' ? ccs.find(v => v.id === id) : vals.find(v => v.id === id); return x ? x.code + ' · ' + x.name : '—'; };
  const rows = rep && rep.rows ? rep.rows : [], tot = rep && rep.total ? rep.total : {}, nm = r => r.unallocated ? tr('غير موزع') : (LANG === 'en' && r.name_en) || uN(r.name);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('التقارير القطاعية (المعيار الدولي 8)'))}</h1><div class="muted">${esc(tr('القطاع جزء من المنشأة تراجع الإدارة نتائجه منفصلة. حدّد القطاعات على أساس واحد (الفروع أو مراكز التكلفة أو قيم بُعد تحليلي)، ويجمع وعد إيرادات كل قطاع ومصروفاته وأصوله والتزاماته من القيود، مع مطابقة المجموع لأرقام المنشأة.'))}</div></div>
      <div class="row" style="gap:6px;align-items:end;flex-wrap:wrap">${field('من', `<input type="date" id="sgf" value="${esc(from)}">`)}${field('إلى', `<input type="date" id="sgt" value="${esc(to)}">`)}
        <button type="button" class="btn" id="sgx">Excel</button><button type="button" class="btn" id="sgp">${esc(tr('طباعة'))}</button>${can('coa') ? `<button type="button" class="btn pri" id="sgn">+ ${esc(tr('قطاع'))}</button>` : ''}</div></div>
    <div id="sgr">${rep && rep.err ? `<div class="note">${esc(rep.err)}</div>` : ''}${rep && !rep.err ? `<div class="card"><h2>${esc(tr('نتائج القطاعات'))} <span class="small muted">${fdate(from)} – ${fdate(to)}</span></h2>
      ${tbl([{ t: 'القطاع', h: r => `<b data-nt>${esc(nm(r))}</b>${r.code ? ` <span class="small muted num">${esc(r.code)}</span>` : ''}` }, { t: 'الإيرادات', r: 1, h: r => money(r.revenue) }, { t: 'المصروفات', r: 1, h: r => money(r.expense) },
        { t: 'الربح أو الخسارة', r: 1, h: r => `<b class="${n0(r.profit) < 0 ? 'bad' : ''}">${money(r.profit)}</b>` }, { t: 'الأصول', r: 1, h: r => money(r.assets) }, { t: 'الالتزامات', r: 1, h: r => money(r.liabilities) }], rows,
        { foot: `<td><b>${esc(tr('إجمالي المنشأة'))}</b></td>${['revenue', 'expense', 'profit', 'assets', 'liabilities'].map(k => `<td class="r"><b>${money(tot[k])}</b></td>`).join('')}`, search: false })}
      <p class="muted small">${esc(tr('«غير موزع» قيود بلا فرع أو مركز أو بُعد من قطاع، ومجموع الصفوف يساوي أرقام المنشأة (الفقرة 28). الأصول والالتزامات أرصدة حتى نهاية الفترة. الإيرادات بين القطاعات لا تُفصل.'))}</p></div>
    <div class="card"><h2>${esc(tr('العملاء الرئيسيون (10% أو أكثر من الإيرادات)'))}</h2>${tbl([{ t: 'العميل', h: c => `<span data-nt>${esc(c.name)}</span>` }, { t: 'المبيعات قبل الضريبة', r: 1, h: c => money(c.revenue) }, { t: 'النسبة', r: 1, h: c => `<span class="num">${c.pct}%</span>` }],
      rep.major_customers || [], { empty: 'لا يوجد عميل يبلغ 10% من الإيرادات', search: false })}<p class="muted small">${esc(tr('المعيار الدولي 8، الفقرة 34.'))}</p></div>` : ''}</div>
    <div class="card"><h2>${esc(tr('القطاعات'))}</h2>${tbl([{ t: 'الرمز', h: s => `<span class="num">${esc(s.code)}</span>` }, { t: 'القطاع', h: s => `<span data-nt>${esc((LANG === 'en' && s.name_en) || s.name)}</span>` }, { t: 'الأساس', h: s => esc(tr(BAS[s.basis])) },
      { t: 'يشمل', h: s => `<span class="small" data-nt>${s.members.map(m => esc(memName(s.basis, m))).join('، ')}</span>` }, { t: 'الحالة', h: s => `<span class="badge ${s.active ? 'ok' : ''}">${esc(tr(s.active ? 'فعّال' : 'موقوف'))}</span>` }], segs, { empty: 'لا توجد قطاعات بعد', onRow: can('coa') })}</div>`;
  const go = () => { location.hash = '#/segments?from=' + $('#sgf', page).value + '&to=' + $('#sgt', page).value; };
  $('#sgf', page).onchange = go; $('#sgt', page).onchange = go;
  $('#sgp', page).onclick = () => printBlock($('#sgr', page), tr('التقارير القطاعية (المعيار الدولي 8)') + ' · ' + from + ' – ' + to);
  $('#sgx', page).onclick = () => anSave(xlsxBook([{ name: tr('القطاعات'), rows: [[tr('التقارير القطاعية (المعيار الدولي 8)'), from + ' – ' + to], ['القطاع', 'الإيرادات', 'المصروفات', 'الربح أو الخسارة', 'الأصول', 'الالتزامات'].map(t => tr(t)),
    ...rows.map(r => [nm(r), n0(r.revenue), n0(r.expense), n0(r.profit), n0(r.assets), n0(r.liabilities)]), [tr('إجمالي المنشأة'), n0(tot.revenue), n0(tot.expense), n0(tot.profit), n0(tot.assets), n0(tot.liabilities)]] }]), 'segments-' + to + '.xlsx');
  const form = s => { const b0 = s ? s.basis : (segs.find(x => x.active) || {}).basis || 'branch';
    const opts = b => b === 'branch' ? brs.map(x => [x.id, x.code + ' · ' + x.name]) : b === 'cc' ? ccs.map(x => [x.id, ccName(x)]) : vals.map(x => [x.id, ((dims.find(d0 => d0.slot === x.slot) || {}).name || '') + ' · ' + x.code + ' · ' + x.name]);
    const d = modal(s ? uN(s.name) : tr('قطاع جديد'), `<div class="fg">${field('الرمز', inp('code', s ? s.code : '', 'required maxlength="20"'))}${field('الاسم', inp('name', s ? s.name : '', 'required maxlength="80"'))}${enF('name_en', s ? s.name_en || '' : '')}
        ${field('الأساس', `<select name="basis" id="sgb">${Object.keys(BAS).map(k => opt(k, tr(BAS[k]), b0)).join('')}</select>`)}
        ${field('يشمل', `<div id="sgm" class="small" style="max-height:220px;overflow:auto"></div>`, 'wide')}
        ${s ? `<label class="row small wide" style="gap:6px"><input type="checkbox" name="active" style="width:auto"${s.active ? ' checked' : ''}> ${esc(tr('فعّال'))}</label>` : ''}</div>`, {
      onOk: async f => { const ms = $$('[data-sgm]:checked', d).map(c => c.dataset.sgm);
        await db.rpc('segment_save', { p_company: S.cid, p: { id: s ? s.id : null, code: f.code, name: f.name, name_en: f.name_en, basis: f.basis, members: ms, active: s ? !!f.active : true } }); toast(tr('تم الحفظ')); route(); } });
    const fill = () => { const b = $('#sgb', d).value, os = opts(b); $('#sgm', d).innerHTML = os.length ? os.map(([id, t]) => `<label class="row" style="gap:6px"><input type="checkbox" data-sgm="${id}" style="width:auto"${s && s.basis === b && s.members.includes(id) ? ' checked' : ''}> <span data-nt>${esc(t)}</span></label>`).join('') : `<span class="muted">${esc(tr('لا يوجد شيء على هذا الأساس بعد'))}</span>`; };
    $('#sgb', d).onchange = fill; fill(); };
  if ($('#sgn', page)) $('#sgn', page).onclick = () => form(null);
  if (can('coa')) bindRows($$('.card', page).slice(-1)[0], segs, s => form(s));
};

/* ---------- earnings per share (IAS 33) ---------- */
VIEWS['#/eps'] = async page => {
  if (!(can('reports') || can('coa'))) { page.innerHTML = `<p class="muted">${esc(tr('غير مصرح'))}</p>`; return; }
  const q = new URLSearchParams((location.hash.split('?')[1] || '')), to = q.get('to') || fyPrevEnd(), from = q.get('from') || fyStart(to);
  const pref = q.get('pref') || '', dsh = q.get('ds') || '', dpr = q.get('dp') || '';
  const [evs, x] = await Promise.all([db.get('share_events', { company_id: 'eq.' + S.cid, status: 'eq.active', order: 'date,created_at' }),
    can('reports') ? db.rpc('eps_calc', { p_company: S.cid, p_from: from, p_to: to, p: { pref: +pref || 0, dil_shares: +dsh || 0, dil_profit: +dpr || 0 } }).catch(e => ({ err: e.message })) : null]);
  const K = { opening: 'رصيد افتتاحي', issue: 'إصدار أسهم', buyback: 'شراء أسهم خزينة', split: 'تجزئة أو أسهم منحة' }, f4 = v => v == null ? '—' : Number(v).toLocaleString(LANG === 'en' ? 'en' : 'ar-SA-u-nu-latn', { minimumFractionDigits: 4, maximumFractionDigits: 4 });
  const nf = v => Number(v || 0).toLocaleString('en', { maximumFractionDigits: 4 });
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('ربحية السهم (معيار المحاسبة الدولي 33)'))}</h1><div class="muted">${esc(tr('ربحية السهم الأساسية = صافي الربح العائد لحملة الأسهم العادية ÷ المتوسط المرجح لعدد الأسهم العادية القائمة خلال الفترة. التجزئة وأسهم المنحة تُعدّل الفترات كلها كأنها كانت من البداية.'))}</div></div>
      <div class="row" style="gap:6px"><button type="button" class="btn" id="epp">${esc(tr('طباعة'))}</button>${can('coa') ? `<button type="button" class="btn pri" id="epn">+ ${esc(tr('حركة أسهم'))}</button>` : ''}</div></div>
    <div class="card"><div class="row" style="gap:8px;align-items:end;flex-wrap:wrap">${field('من', `<input type="date" id="epf" value="${esc(from)}">`)}${field('إلى', `<input type="date" id="ept" value="${esc(to)}">`)}
      ${field('توزيعات الأسهم الممتازة للفترة', `<input type="number" id="eppr" min="0" step="0.01" value="${esc(pref)}" style="width:150px">`)}
      ${field('الأسهم العادية المحتملة (مرجحة)', `<input type="number" id="epds" min="0" step="1" value="${esc(dsh)}" style="width:150px">`)}
      ${field('أثرها على الربح', `<input type="number" id="epdp" step="0.01" value="${esc(dpr)}" style="width:130px">`)}<button type="button" class="btn" id="epgo">${esc(tr('احسب'))}</button></div>
      <p class="muted small">${esc(tr('الأسهم المحتملة (خيارات، سندات قابلة للتحويل) وأثرها على الربح يحسبها المحاسب ويدخلها هنا. السهم المحتمل الذي يرفع ربحية السهم يُستبعد (الفقرة 41).'))}</p></div>
    <div id="epr">${x && x.err ? `<div class="note">${esc(x.err)}</div>` : x ? `<div class="card"><h2>${esc(tr('ربحية السهم'))} <span class="small muted">${fdate(from)} – ${fdate(to)}</span></h2><div class="tw"><table><tbody>
      <tr><th scope="row" style="font-weight:inherit;text-align:start">${esc(tr('صافي ربح الفترة من الدفاتر'))}</th><td class="r">${money(x.profit)}</td></tr><tr><td>${esc(tr('ناقصا: توزيعات الأسهم الممتازة'))}</td><td class="r">${money(x.pref)}</td></tr>
      <tr><td><b>${esc(tr('الربح العائد لحملة الأسهم العادية'))}</b></td><td class="r"><b>${money(x.earnings)}</b></td></tr>
      <tr><td>${esc(tr('المتوسط المرجح لعدد الأسهم العادية'))}</td><td class="r num">${nf(x.wavg)}</td></tr><tr><td>${esc(tr('الأسهم القائمة في نهاية الفترة'))}</td><td class="r num">${nf(x.shares_end)}</td></tr>
      <tr><td><b>${esc(tr('ربحية السهم الأساسية'))}</b></td><td class="r num"><b>${f4(x.basic)}</b></td></tr>
      <tr><td><b>${esc(tr('ربحية السهم المخفضة'))}</b>${x.antidilutive ? ` <span class="badge">${esc(tr('الأسهم المحتملة مستبعدة لأنها ترفع الربحية'))}</span>` : ''}</td><td class="r num"><b>${f4(x.diluted)}</b></td></tr></tbody></table></div>
      ${n0(x.wavg) ? '' : `<p class="note small">${esc(tr('سجّل الرصيد الافتتاحي للأسهم أولا.'))}</p>`}</div>` : ''}</div>
    <div class="card"><h2>${esc(tr('سجل الأسهم العادية'))}</h2>${tbl([{ t: 'التاريخ', h: e => fdate(e.date) }, { t: 'الحركة', h: e => esc(tr(K[e.kind])) }, { t: 'العدد أو المعامل', r: 1, h: e => `<span class="num">${e.kind === 'split' ? '× ' + nf(e.shares) : nf(e.shares)}</span>` },
      { t: 'ملاحظة', h: e => esc(uN(e.note) || '') }, { t: '', h: e => can('coa') ? `<button type="button" class="btn sm" data-epv="${e.id}">${esc(tr('إلغاء'))}</button>` : '' }], evs, { empty: 'لا توجد حركات', search: false })}</div>`;
  const go = () => { const p = new URLSearchParams({ from: $('#epf', page).value, to: $('#ept', page).value }); if ($('#eppr', page).value) p.set('pref', $('#eppr', page).value);
    if ($('#epds', page).value) p.set('ds', $('#epds', page).value); if ($('#epdp', page).value) p.set('dp', $('#epdp', page).value); location.hash = '#/eps?' + p; };
  $('#epgo', page).onclick = go;
  $('#epp', page).onclick = () => printBlock($('#epr', page), tr('ربحية السهم (معيار المحاسبة الدولي 33)'));
  if ($('#epn', page)) $('#epn', page).onclick = () => modal(tr('حركة أسهم'), `<div class="fg">${field('التاريخ', inp('date', today(), 'type="date" required'))}
      ${field('الحركة', `<select name="kind">${Object.keys(K).map(k => opt(k, tr(K[k]), evs.length ? 'issue' : 'opening')).join('')}</select>`)}
      ${field('عدد الأسهم (أو معامل التجزئة: 2 = سهمان مقابل سهم، 1.1 = سهم منحة لكل عشرة)', inp('shares', '', 'type="number" min="0.000001" step="any" required'), 'wide')}${field('ملاحظة', inp('note', '', 'maxlength="300"'), 'wide')}</div>`,
    { onOk: async f => { await db.rpc('share_event_save', { p_company: S.cid, p: { date: f.date, kind: f.kind, shares: +f.shares, note: f.note } }); toast(tr('تم الحفظ')); route(); } });
  $$('[data-epv]', page).forEach(b => b.onclick = () => modal(tr('إلغاء الحركة'), `<p>${esc(tr('تُلغى الحركة وتبقى في السجل.'))}</p>`,
    { ok: 'إلغاء', onOk: async () => { await db.rpc('share_event_void', { p_id: b.dataset.epv }); route(); } }));
};

/* ---------- the group accountant: the owner names who reads the group's reports (branches.js groupCard) ---------- */
async function grpReadersCard(el, g) {
  const box = document.createElement('div'); box.style.marginTop = '12px'; el.appendChild(box);
  const draw = async () => { const rs = await db.rpc('group_readers_list', { p_group: g.id }).catch(() => []);
    box.innerHTML = `<div class="row" style="justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap"><h3 style="margin:0">${esc(tr('محاسبو المجموعة (قراءة فقط)'))}</h3><button type="button" class="btn sm" id="grdn">+ ${esc(tr('محاسب للمجموعة'))}</button></div>
      <p class="muted small">${esc(tr('يقرأ القوائم الموحدة وتقارير المجموعة دون دور في كل شركة، ولا يغيّر شيئا في إعدادات المجموعة. يكون مستخدما في إحدى شركات المجموعة.'))}</p>
      ${tbl([{ t: 'البريد', h: r => `<span dir="ltr" data-nt>${esc(r.email || '')}</span>` }, { t: 'منذ', h: r => fdate(saT(r.added_at).slice(0, 10)) }, { t: 'الحالة', h: r => `<span class="badge ${r.active ? 'ok' : ''}">${esc(tr(r.active ? 'فعّال' : 'أُزيل'))}</span>` },
        { t: '', h: r => r.active ? `<button type="button" class="btn sm" data-grdx="${r.user_id}">${esc(tr('إزالة'))}</button>` : '' }], rs, { empty: 'لا يوجد', search: false })}`;
    $('#grdn', box).onclick = () => modal(tr('محاسب للمجموعة'), `<div class="fg">${field('بريد المستخدم', inp('e', '', 'type="email" dir="ltr" required'), 'wide')}</div>`,
      { onOk: async f => { await db.rpc('group_reader_add', { p_group: g.id, p_email: f.e }); toast(tr('تم الحفظ')); draw(); } });
    $$('[data-grdx]', box).forEach(b => b.onclick = () => busy(b, async () => { await db.rpc('group_reader_remove', { p_group: g.id, p_user: b.dataset.grdx }); draw(); })); };
  await draw().catch(() => box.remove());
}
