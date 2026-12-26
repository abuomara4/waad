'use strict';
/* ===== purchasing review (0288): every free gap of the purchasing department
   #/supqual      — supplier qualification: registration requests (public link), risk and block list, expiring documents, bank account changes
   #/expedite     — expediting: lines due soon or late, supplier confirmations, follow-up messages
   #/rts          — returns to suppliers (RTS) out of QC rejections, with the supplier's RMA number
   #/itemsup      — lead time, MOQ, pack and preferred supplier per item, and the reorder plan with EOQ and the order-by date
   #/pplan        — the annual purchasing plan against the budget
   #/spendx       — spend analysis by category, local content, negotiated savings, concentration
   #/purchmatrix  — the approval matrix (category / cost centre / department), spend categories, budget owners, purchasing settings
   #/catalog      — the employees' catalogue at agreement prices (and its management)
   #/committee    — tender committees: technical scoring
   #/supreg/<64h> — a supplier registers (no sign-in) · #/sup/<64h> — a supplier's private portal (no sign-in)
   Hooks used by other screens: supFile (supplier statement), supIbanField (supplier form), tenderBox (RFQ view), rfqTenderPortal (RFQ link),
   poExtra (purchase order view), purchNotifs (bell). */
const SUP_DOCS = { cr: 'السجل التجاري', vat: 'شهادة التسجيل الضريبي', iban: 'شهادة الآيبان', zakat: 'شهادة الزكاة', gosi: 'شهادة التأمينات الاجتماعية', saudization: 'شهادة السعودة', chamber: 'شهادة الغرفة التجارية', iso: 'شهادة الجودة (ISO)', lc: 'شهادة المحتوى المحلي', tender: 'العرض الفني', other: 'مستند آخر' };
const SUPQ_ST = { pending: ['بانتظار التأهيل', 'wait'], approved: ['معتمد', 'ok'], suspended: ['موقوف مؤقتا', 'wait'], blocked: ['محظور', 'bad'] };
const SUP_SIZE = { micro: 'متناهية الصغر', small: 'صغيرة', medium: 'متوسطة', large: 'كبيرة' };
const IBAN_ST = { pending: ['بانتظار الاعتماد', 'wait'], approved: ['معتمد', 'ok'], rejected: ['مرفوض', 'bad'], cancelled: ['ملغى', ''], initial: ['الحساب الأول', 'info'] };
const IBAN_SRC = { staff: 'موظف', portal: 'المورد من رابطه', import: 'استيراد', initial: 'عند الإضافة', registration: 'طلب التسجيل' };
const supBadge = s => { const m = SUPQ_ST[s] || [s, '']; return `<span class="badge ${m[1]}">${esc(tr(m[0]))}</span>`; };
const supIbanOk = v => { const s = String(v || '').replace(/\s/g, '').toUpperCase(); if (!/^[A-Z]{2}\d{2}[A-Z0-9]{11,30}$/.test(s) || (s.startsWith('SA') && !/^SA\d{22}$/.test(s))) return false;
  const r = (s.slice(4) + s.slice(0, 4)).split('').map(c => /[A-Z]/.test(c) ? String(c.charCodeAt(0) - 55) : c).join(''); let m = 0; for (const d of r) m = (m * 10 + +d) % 97; return m === 1; };
const ibanMask = v => v ? v.slice(0, 4) + '•'.repeat(Math.max(v.length - 8, 0)) + v.slice(-4) : '—';
const linkUrl = (kind, t) => location.origin + location.pathname + '#/' + kind + '/' + t;
const copyBtn = (url, d) => { navigator.clipboard && navigator.clipboard.writeText(url).then(() => toast(tr('نُسخ الرابط'))).catch(() => { const i = $('input[readonly]', d); if (i) i.select(); }); };
const pxTabs = (base, tabs, cur) => `<div class="tabs">${tabs.map(([k, t, n]) => `<a class="tab ${k === cur ? 'on' : ''}" href="${base}/${k}">${esc(tr(t))}${n ? ` <span class="pill">${n}</span>` : ''}</a>`).join('')}</div>`;
async function supFileUp(inputEl, kind) { const f = inputEl && inputEl.files && inputEl.files[0]; if (!f) return null; const a = await readAttachment(f); return { kind, name: a.name, mime: a.mime, data: a.data }; }

/* ---------- supplier qualification ---------- */
VIEWS['#/supqual'] = async (page, arg) => {
  if (!can('purch') && !has('owner', 'admin', 'finance')) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const al = await db.rpc('purch_alerts', { p_company: S.cid }).catch(() => ({}));
  const tabs = [['apps', 'طلبات التسجيل', al.apps], ['risk', 'المخاطر وقائمة الحظر'], ['docs', 'مستندات تنتهي', al.docs], ['iban', 'تغييرات الحساب البنكي', al.iban]].filter(t => can('purch') || t[0] === 'iban');
  const tab = tabs.some(t => t[0] === arg) ? arg : tabs[0][0];
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('تأهيل الموردين'))}</h1><div class="muted">${esc(tr('تسجيل الموردين ومستنداتهم، واعتمادهم قبل التعامل، والمخاطر وقائمة الحظر، وضبط تغيير الحساب البنكي.'))}</div></div></div>
    ${pxTabs('#/supqual', tabs, tab)}<div id="sqb"><div class="muted">${esc(tr('جاري التحميل…'))}</div></div>`;
  const box = $('#sqb', page);
  try { await ({ apps: sqApps, risk: sqRisk, docs: sqDocs, iban: sqIban })[tab](box); } catch (e) { box.innerHTML = `<div class="err">${esc(e.message)}</div>`; }
};
async function sqApps(box) {
  const rows = await db.get('supplier_applications', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 300 });
  const st = { submitted: ['جديد', 'wait'], review: ['قيد المراجعة', 'info'], approved: ['معتمد', 'ok'], rejected: ['مرفوض', 'bad'] };
  box.innerHTML = `<div class="row" style="margin-bottom:10px"><button class="btn pri" id="sqlnk">${esc(tr('رابط تسجيل الموردين'))}</button></div>
    ${tbl([{ t: 'الرقم', h: a => `<span class="num">${esc(a.no || '')}</span>` }, { t: 'التاريخ', h: a => fdate(a.created_at) }, { t: 'المنشأة', h: a => `<span data-nt>${esc(a.name)}</span>` + (a.cr_no ? `<div class="small muted num">${esc(a.cr_no)}</div>` : '') },
      { t: 'التواصل', h: a => `<span class="num small">${esc(a.phone || '')}</span><div class="small" dir="ltr">${esc(a.email || '')}</div>` }, { t: 'الحالة', h: a => `<span class="badge ${(st[a.status] || [])[1]}">${esc(tr((st[a.status] || [a.status])[0]))}</span>` },
      { t: 'الدرجة', r: 1, h: a => a.score == null ? '—' : `<span class="num">${a.score}</span>` }], rows, { empty: 'لا توجد طلبات تسجيل', onRow: true })}`;
  bindRows(box, rows, sqAppOpen);
  $('#sqlnk', box).onclick = () => supRegLinkDialog();
}
async function supRegLinkDialog(again) {
  const t = await db.rpc('supplier_reg_link', { p_company: S.cid, p_new: !!again }), url = linkUrl('supreg', t);
  const s = await db.get('purch_settings', { company_id: 'eq.' + S.cid }).then(r => r[0] || {}).catch(() => ({})), need = s.reg_docs || ['cr', 'vat', 'iban'];
  const d = modal(tr('رابط تسجيل الموردين'), `<p class="small" style="margin-top:0">${esc(tr('رابط عام لمنشأتك يسجّل منه المورد بياناته ومستنداته. يصل الطلب هنا للمراجعة، ولا يُتعامل مع المورد قبل اعتماده.'))}</p>
    <input readonly dir="ltr" value="${esc(url)}" style="width:100%" aria-label="${esc(tr('الرابط'))}"><div class="row" style="gap:8px;margin-top:8px;flex-wrap:wrap"><button type="button" class="btn" id="rgc">${esc(tr('نسخ الرابط'))}</button>
    <a class="btn" href="${esc(url)}" target="_blank" rel="noopener">${esc(tr('معاينة'))}</a><button type="button" class="btn sm" id="rgn">${esc(tr('رابط جديد (يلغي القديم)'))}</button><button type="button" class="btn sm danger" id="rgo">${esc(tr('إيقاف الرابط'))}</button></div>
    <h3>${esc(tr('المستندات المطلوبة عند التسجيل'))}</h3><div class="row" style="flex-wrap:wrap;gap:10px">${['cr', 'vat', 'iban', 'zakat', 'gosi', 'saudization', 'chamber', 'iso', 'lc'].map(k => `<label class="row" style="gap:4px"><input type="checkbox" data-rd="${k}" ${need.includes(k) ? 'checked' : ''}> ${esc(tr(SUP_DOCS[k]))}</label>`).join('')}</div>`,
    { ok: 'حفظ', onOk: async () => { await db.rpc('purch_settings_set', { p_company: S.cid, p_doc: { reg_docs: $$('[data-rd]', d).filter(x => x.checked).map(x => x.dataset.rd) } }); toast(tr('تم الحفظ')); } });
  $('#rgc', d).onclick = () => copyBtn(url, d);
  $('#rgn', d).onclick = async () => { $('#dlg').close(); supRegLinkDialog(true); };
  $('#rgo', d).onclick = () => busy($('#rgo', d), async () => { await db.rpc('supplier_reg_link', { p_company: S.cid, p_active: false }); toast(tr('أُوقف الرابط')); $('#dlg').close(); });
}
async function sqAppOpen(a) {
  const [files, s] = await Promise.all([db.get('supplier_files', { application_id: 'eq.' + a.id, select: 'id,kind,doc_no,expiry,file_name,mime', order: 'created_at' }), db.get('purch_settings', { company_id: 'eq.' + S.cid }).then(r => r[0] || {}).catch(() => ({}))]);
  const need = s.reg_docs || ['cr', 'vat', 'iban'], open = ['submitted', 'review'].includes(a.status), ck = a.checklist || {};
  const facts = [['السجل التجاري', a.cr_no], ['الرقم الضريبي', a.vat_no], ['الدولة', a.country], ['المدينة', a.city], ['العنوان', a.address], ['الشخص المسؤول', a.contact_name], ['الجوال', a.phone], ['البريد الإلكتروني', a.email],
    ['الآيبان', a.iban ? a.iban + (supIbanOk(a.iban) ? '' : ' ⚠') : null], ['البنك', a.bank_name], ['النشاط', a.activity], ['حجم المنشأة', a.size_class && tr(SUP_SIZE[a.size_class])], ['نسبة المحتوى المحلي', a.local_content_pct != null ? a.local_content_pct + '%' : null]].filter(x => x[1]);
  const d = modal(tr('طلب تسجيل مورد') + ' ' + (a.no || ''), `<h3 style="margin-top:0" data-nt>${esc(a.name)}${a.name_en ? ' · ' + esc(a.name_en) : ''}</h3>
    <dl class="kv">${facts.map(([k, v]) => `<dt>${esc(tr(k))}</dt><dd>${esc(v)}</dd>`).join('')}</dl>
    <h3>${esc(tr('المستندات'))}</h3>${files.length ? `<ul>${files.map(f => `<li><a href="#" data-sf="${f.id}">${esc(tr(SUP_DOCS[f.kind] || f.kind))}</a>${f.doc_no ? ` <span class="num small">${esc(f.doc_no)}</span>` : ''}${f.expiry ? ` <span class="small muted">${esc(tr('ينتهي'))} ${fdate(f.expiry)}</span>` : ''}</li>`).join('')}</ul>` : `<p class="muted">${esc(tr('لا توجد مستندات'))}</p>`}
    <h3>${esc(tr('قائمة التحقق'))}</h3><div class="row" style="flex-wrap:wrap;gap:10px">${[...new Set(need.concat(['cr', 'iban']))].map(k => `<label class="row" style="gap:4px"><input type="checkbox" data-ck="${k}" ${ck[k] ? 'checked' : ''} ${open ? '' : 'disabled'}> ${esc(tr(SUP_DOCS[k]))}</label>`).join('')}
      <label class="row" style="gap:4px"><input type="checkbox" data-ck="verified" ${ck.verified ? 'checked' : ''} ${open ? '' : 'disabled'}> ${esc(tr('تحققنا من البيانات مع الجهات الرسمية'))}</label></div>
    <div class="fg">${field('درجة التأهيل (0–100)', inp('score', a.score ?? '', `type="number" min="0" max="100" ${open ? '' : 'disabled'}`))}${field('ملاحظة المراجعة أو سبب الرفض', inp('note', a.review_note || '', open ? '' : 'disabled'), 'wide')}</div>
    ${open ? `<div class="row" style="gap:8px;flex-wrap:wrap">${a.status === 'submitted' ? `<button type="button" class="btn" data-dc="review">${esc(tr('بدء المراجعة'))}</button>` : ''}<button type="button" class="btn pri" data-dc="approved">${esc(tr('اعتماد وإضافة المورد'))}</button><button type="button" class="btn danger" data-dc="rejected">${esc(tr('رفض'))}</button></div>` : a.party_id ? `<p><a href="#/statement/${a.party_id}">${esc(tr('ملف المورد'))}</a></p>` : ''}`, { ok: 'إغلاق', wide: true, onOk: async () => {} });
  $$('[data-sf]', d).forEach(x => x.onclick = e => { e.preventDefault(); openAttachment(x.dataset.sf, 'supplier_files'); });
  $$('[data-dc]', d).forEach(b => b.onclick = () => busy(b, async () => {
    const chk = {}; $$('[data-ck]', d).forEach(x => chk[x.dataset.ck] = x.checked);
    if (b.dataset.dc === 'approved' && !await confirmBox(tr('اعتماد المورد'), tr('يُضاف المورد إلى قائمة الموردين معتمدا، ويُبلَّغ بالنتيجة على بريده. متابعة؟'), 'اعتماد')) return;
    try { await db.rpc('supplier_app_decide', { p_app: a.id, p_decision: b.dataset.dc, p_note: blank($('[name=note]', d).value), p_checklist: chk, p_score: $('[name=score]', d).value === '' ? null : +$('[name=score]', d).value });
      toast(tr('تم الحفظ')); if ($('#dlg').open) $('#dlg').close(); route(); } catch (e) { toast(e.message); } }));
}
async function sqRisk(box) {
  const rows = await db.rpc('supplier_risk', { p_company: S.cid });
  const lvl = s => s >= 50 ? ['مرتفع', 'bad'] : s >= 25 ? ['متوسط', 'wait'] : ['منخفض', 'ok'];
  box.innerHTML = `<p class="muted small">${esc(tr('مؤشر داخلي من بياناتك خلال 12 شهرا: الحالة، المستندات المنتهية أو القريبة، التأخر في التوريد، نسبة الرفض في فحص الجودة، حصة المورد من الإنفاق، والأصناف التي لا مورد لها غيره، وتغيير الحساب البنكي المعلّق.'))}</p>
    ${tbl([{ t: 'المورد', h: x => `<a href="#/statement/${x.party}" data-nt>${esc(x.name)}</a> ${supBadge(x.status)}` + (x.reason ? `<div class="small muted">${esc(uN(x.reason))}${x.until ? ' · ' + esc(tr('حتى')) + ' ' + fdate(x.until) : ''}</div>` : '') },
      { t: 'المخاطر', h: x => { const l = lvl(x.score); return `<span class="badge ${l[1]}">${esc(tr(l[0]))}</span> <span class="num small">${x.score}</span>`; } },
      { t: 'مستندات منتهية / تنتهي', r: 1, h: x => `<span class="num ${x.expired ? 'bad' : ''}">${x.expired}</span> / <span class="num">${x.expiring}</span>` }, { t: 'تأخر التوريد', r: 1, h: x => `<span class="num">${x.late}</span>` },
      { t: 'الرفض في الجودة', r: 1, h: x => x.rejected_pct == null ? '—' : `<span class="num">${x.rejected_pct}%</span>` }, { t: 'حصة الإنفاق', r: 1, h: x => `<span class="num">${x.share}%</span>` },
      { t: 'أصناف بمورد وحيد', r: 1, h: x => `<span class="num">${x.single}</span>` },
      { t: '', h: x => (x.iban_pending ? `<span class="badge wait">${esc(tr('تغيير آيبان معلّق'))}</span> ` : '') + (x.no_iban ? `<span class="badge">${esc(tr('بدون آيبان'))}</span> ` : '') + `<button class="btn sm" data-ss="${x.party}">${esc(tr('الحالة'))}</button>` }],
      rows, { empty: 'لا يوجد موردون' })}`;
  $$('[data-ss]', box).forEach(b => b.onclick = () => supStatusDialog(rows.find(x => x.party === b.dataset.ss)));
}
function supStatusDialog(x) {
  modal(tr('حالة المورد') + ' · ' + uN(x.name), `<div class="fg">${field('الحالة', `<select name="st">${Object.entries(SUPQ_ST).map(([k, v]) => opt(k, tr(v[0]), x.status)).join('')}</select>`)}
      ${field('حتى تاريخ (للإيقاف المؤقت)', `<input type="date" name="until" value="${esc(x.until || '')}">`)}${field('السبب', inp('reason', x.reason || ''), 'wide')}</div>
    <p class="muted small">${esc(tr('المورد المحظور أو الموقوف لا يُصدر له أمر شراء ولا رابط طلب عروض أسعار. رفع الحظر للمالك أو الإدارة أو المالية. كل تغيير يُسجَّل.'))}</p>`,
    { onOk: async f => { await db.rpc('supplier_status_set', { p_party: x.party, p_status: f.st, p_reason: blank(f.reason), p_until: blank(f.until) }); toast(tr('تم الحفظ')); route(); } });
}
async function sqDocs(box) {
  const rows = await db.rpc('supplier_docs_due', { p_company: S.cid }), td = today();
  box.innerHTML = tbl([{ t: 'المورد', h: x => `<a href="#/statement/${x.party}" data-nt>${esc(x.name)}</a>` }, { t: 'المستند', h: x => esc(tr(SUP_DOCS[x.kind] || x.kind)) + (x.no ? ` <span class="num small">${esc(x.no)}</span>` : '') },
    { t: 'ينتهي', h: x => `<span class="num">${fdate(x.expiry)}</span> ${x.expiry < td ? `<span class="badge bad">${esc(tr('منتهٍ'))}</span>` : ''}` }], rows, { empty: 'لا توجد مستندات تنتهي قريبا' });
}
async function sqIban(box) {
  const [rows, sups] = await Promise.all([db.get('party_iban_changes', { company_id: 'eq.' + S.cid, order: 'requested_at.desc', limit: 200 }), db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.supplier', select: 'id,name' }).catch(() => [])]);
  const pn = {}; sups.forEach(p => pn[p.id] = p.name); const me = S.session.user.id, mgr = has('owner', 'admin', 'finance');
  const pend = rows.filter(r => r.status === 'pending'), hist = rows.filter(r => r.status !== 'pending');
  const cols = [{ t: 'المورد', h: r => `<a href="#/statement/${r.party_id}" data-nt>${esc(pn[r.party_id] || '')}</a>` }, { t: 'من', h: r => `<span class="num" dir="ltr">${esc(ibanMask(r.old_iban))}</span>` },
    { t: 'إلى', h: r => `<span class="num" dir="ltr">${esc(r.new_iban || '—')}</span>${r.bank_name ? `<div class="small muted">${esc(r.bank_name)}</div>` : ''}` }, { t: 'المصدر', h: r => esc(tr(IBAN_SRC[r.source] || r.source)) + (r.reason ? `<div class="small muted">${esc(uN(r.reason))}</div>` : '') },
    { t: 'التاريخ', h: r => fdate(r.requested_at) }];
  box.innerHTML = `<div class="note">${esc(tr('تغيير الحساب البنكي للمورد لا يسري حتى يعتمده شخص ثانٍ من المالك أو الإدارة أو المالية غير من طلبه، ولا تُصرف للمورد دفعات حتى يُبت فيه. يُبلَّغ المورد على بريده المسجّل قبل التغيير. تحقق هاتفيا من المورد على رقم معروف لديك قبل الاعتماد.'))}</div>
    <div class="card"><h2>${esc(tr('بانتظار الاعتماد'))}</h2>${tbl(cols.concat([{ t: '', h: r => (r.file_id ? `<button class="btn sm" data-sf="${r.file_id}">${esc(tr('المرفق'))}</button> ` : '')
      + (mgr && (r.requested_by !== me || has('owner')) ? `<button class="btn sm pri" data-ok="${r.id}">${esc(tr('اعتماد'))}</button> <button class="btn sm danger" data-no="${r.id}">${esc(tr('رفض'))}</button> ` : r.requested_by === me ? `<span class="small muted">${esc(tr('طلبته أنت'))}</span> ` : '')
      + `<button class="btn sm" data-cx="${r.id}">${esc(tr('إلغاء'))}</button>` }]), pend, { empty: 'لا توجد تغييرات معلّقة' })}</div>
    <div class="card"><h2>${esc(tr('السجل'))}</h2>${tbl(cols.concat([{ t: 'النتيجة', h: r => `<span class="badge ${(IBAN_ST[r.status] || [])[1]}">${esc(tr((IBAN_ST[r.status] || [r.status])[0]))}</span>${r.decide_note ? `<div class="small muted">${esc(uN(r.decide_note))}</div>` : ''}` }, { t: 'في', h: r => fdate(r.decided_at) }]), hist, { empty: 'لا يوجد سجل' })}</div>`;
  $$('[data-sf]', box).forEach(b => b.onclick = () => openAttachment(b.dataset.sf, 'supplier_files'));
  $$('[data-ok]', box).forEach(b => b.onclick = () => modal(tr('اعتماد تغيير الحساب البنكي'), `<p>${esc(tr('اعتمد فقط بعد التحقق من المورد على رقم معروف لديك (لا الرقم الوارد في طلب التغيير).'))}</p>${field('ملاحظة التحقق', inp('n', '', 'required'))}`,
    { ok: 'اعتماد', onOk: async f => { await db.rpc('iban_change_decide', { p_change: b.dataset.ok, p_ok: true, p_note: blank(f.n) }); toast(tr('تم الاعتماد')); route(); } }));
  $$('[data-no]', box).forEach(b => b.onclick = () => modal(tr('رفض'), field('سبب الرفض', '<textarea name="n" rows="3" required></textarea>'),
    { ok: 'رفض', onOk: async f => { await db.rpc('iban_change_decide', { p_change: b.dataset.no, p_ok: false, p_note: f.n || '' }); toast(tr('رُفض')); route(); } }));
  $$('[data-cx]', box).forEach(b => b.onclick = () => busy(b, async () => { try { await db.rpc('iban_change_cancel', { p_change: b.dataset.cx }); route(); } catch (e) { toast(e.message); } }));
}

/* ---------- the supplier's file (on its statement) and the IBAN field of the supplier form ---------- */
function supIbanField(p) {
  return field('الآيبان', `<div class="row" style="gap:8px;align-items:center"><span class="num" dir="ltr">${esc(ibanMask(p.iban))}</span><button type="button" class="btn sm" data-ibreq="${p.id}">${esc(tr('طلب تغيير'))}</button></div>
    <input type="hidden" name="iban" value="${esc(p.iban || '')}"><div class="small muted">${esc(tr('التغيير يحتاج اعتماد شخص ثانٍ، وتتوقف دفعات المورد حتى يُعتمد'))}</div>`);
}
document.addEventListener('click', e => { const b = e.target.closest && e.target.closest('[data-ibreq]'); if (b) { e.preventDefault(); supIbanRequest(b.dataset.ibreq); } });
function supIbanRequest(pid) {
  const d = modal(tr('طلب تغيير الحساب البنكي'), `<div class="fg">${field('الآيبان الجديد', inp('iban', '', 'dir="ltr" maxlength="34" required id="nib"') + '<div class="small" id="nibk"></div>')}${field('البنك', inp('bank', '', 'maxlength="120"'))}
      ${field('السبب ومصدر الطلب', inp('reason', '', 'required'), 'wide')}<div class="wide"><label>${esc(tr('خطاب البنك أو شهادة الآيبان (PDF أو صورة)'))}</label><input type="file" id="nibf" accept=".pdf,image/*"></div></div>
    <p class="muted small">${esc(tr('يبقى الحساب الحالي ساريا حتى يعتمد التغيير شخص ثانٍ، ويُبلَّغ المورد على بريده المسجل.'))}</p>`, {
    ok: 'إرسال للاعتماد', onOk: async f => { const v = (f.iban || '').replace(/\s/g, '').toUpperCase(); if (!supIbanOk(v)) throw new Error(tr('الآيبان غير صحيح (تحقق من الأرقام)'));
      let fid = null; const up = await supFileUp($('#nibf', d), 'iban'); if (up) { const [x] = await db.ins('supplier_files', { company_id: S.cid, party_id: pid, kind: 'iban', file_name: up.name, mime: up.mime, data: up.data }); fid = x.id; }
      await db.rpc('iban_change_request', { p_party: pid, p_iban: v, p_reason: f.reason, p_bank: blank(f.bank), p_file: fid }); toast(tr('أُرسل للاعتماد')); route(); } });
  $('#nib', d).oninput = e => { const v = e.target.value.replace(/\s/g, ''); $('#nibk', d).textContent = v.length >= 15 ? (supIbanOk(v) ? '✓ ' + (typeof ibanBank === 'function' ? ibanBank(v) : '') : tr('الآيبان غير صحيح (تحقق من الأرقام)')) : ''; };
}
async function supFile(page, p) {
  if (p.kind !== 'supplier' || !can('purch')) return;
  const [files, hist, isup, items, cats] = await Promise.all([db.get('supplier_files', { party_id: 'eq.' + p.id, quote_id: 'is.null', select: 'id,kind,doc_no,expiry,file_name,source,created_at', order: 'created_at.desc' }),
    db.get('party_iban_changes', { party_id: 'eq.' + p.id, order: 'requested_at.desc', limit: 20 }), db.get('item_suppliers', { party_id: 'eq.' + p.id }),
    db.get('items', Object.assign(C(), { select: 'id,code,name' })), db.get('spend_categories', Object.assign(C(), { order: 'name' })).catch(() => [])]);
  const im = {}; items.forEach(i => im[i.id] = i); const td = today();
  const card = document.createElement('div'); card.className = 'card';
  card.innerHTML = `<div class="row" style="justify-content:space-between;align-items:center;flex-wrap:wrap"><h2>${esc(tr('ملف المورد'))} ${supBadge(p.sup_status)}</h2>
      <div class="row" style="gap:6px;flex-wrap:wrap"><button class="btn sm" id="sfrec">${esc(tr('التقييم والمخاطر والتقنية'))}</button><button class="btn sm" id="sfcl">${esc(tr('التصنيف والمحتوى المحلي'))}</button><button class="btn sm" id="sfst">${esc(tr('الحالة'))}</button><button class="btn sm" id="sfpl">${esc(tr('رابط بوابة المورد'))}</button></div></div>
    ${p.sup_status_reason ? `<p class="small">${esc(p.sup_status_reason)}</p>` : ''}
    <dl class="kv"><dt>${esc(tr('حجم المنشأة'))}</dt><dd>${esc(p.size_class ? tr(SUP_SIZE[p.size_class]) : '—')}</dd><dt>${esc(tr('محلي أو أجنبي'))}</dt><dd>${esc(tr(!p.country || p.country === 'SA' ? 'محلي' : 'أجنبي'))}</dd>
      <dt>${esc(tr('نسبة المحتوى المحلي'))}</dt><dd>${p.local_content_pct != null ? `<span class="num">${p.local_content_pct}%</span>` : '—'}${p.lc_cert_expiry ? ` <span class="small muted">${esc(tr('الشهادة حتى'))} ${fdate(p.lc_cert_expiry)}</span>` : ''}</dd>
      <dt>${esc(tr('فئة الإنفاق'))}</dt><dd>${esc(uN((cats.find(c => c.id === p.spend_cat_id) || {}).name) || '—')}</dd>
      <dt>${esc(tr('الحساب البنكي'))}</dt><dd><span class="num" dir="ltr">${esc(ibanMask(p.iban))}</span>${p.bank_name ? ' · ' + esc(p.bank_name) : ''} <button class="btn sm" data-ibreq="${p.id}">${esc(tr('طلب تغيير'))}</button>${hist.some(h => h.status === 'pending') ? ` <span class="badge wait">${esc(tr('تغيير بانتظار الاعتماد'))}</span>` : ''}</dd></dl>
    <h3>${esc(tr('المستندات والشهادات'))}</h3>${tbl([{ t: 'المستند', h: f => `<a href="#" data-sf="${f.id}">${esc(tr(SUP_DOCS[f.kind] || f.kind))}</a>` + (f.source === 'portal' ? ` <span class="badge info">${esc(tr('من المورد'))}</span>` : '') },
      { t: 'الرقم', h: f => `<span class="num">${esc(f.doc_no || '—')}</span>` }, { t: 'ينتهي', h: f => f.expiry ? `<span class="num">${fdate(f.expiry)}</span>${f.expiry < td ? ` <span class="badge bad">${esc(tr('منتهٍ'))}</span>` : ''}` : '—' },
      { t: '', h: f => `<button class="btn sm danger" data-sfd="${f.id}" aria-label="${esc(tr('حذف'))}">×</button>` }], files, { empty: 'لا توجد مستندات', search: false })}
    <div class="row" style="margin-top:8px"><button class="btn sm" id="sfadd">+ ${esc(tr('مستند'))}</button></div>
    <h3>${esc(tr('الأصناف ومهل التوريد'))}</h3>${tbl([{ t: 'الصنف', h: x => esc(uN((im[x.item_id] || {}).name) || '') + (x.preferred ? ` <span class="badge ok">${esc(tr('المفضّل'))}</span>` : '') }, { t: 'مهلة التوريد (يوم)', r: 1, h: x => x.lead_days ?? '—' },
      { t: 'الحد الأدنى للطلب', r: 1, h: x => x.moq ?? '—' }, { t: 'العبوة', r: 1, h: x => x.pack_qty ?? '—' }, { t: 'السعر', r: 1, h: x => money(x.price) }], isup, { empty: 'لا توجد أصناف', search: false })}
    <p class="small"><a href="#/itemsup">${esc(tr('موردو الأصناف ومهل التوريد'))}</a></p>
    <h3>${esc(tr('سجل الحساب البنكي'))}</h3>${tbl([{ t: 'التاريخ', h: h => fdate(h.requested_at) }, { t: 'إلى', h: h => `<span class="num" dir="ltr">${esc(ibanMask(h.new_iban))}</span>` }, { t: 'المصدر', h: h => esc(tr(IBAN_SRC[h.source] || h.source)) },
      { t: 'الحالة', h: h => `<span class="badge ${(IBAN_ST[h.status] || [])[1]}">${esc(tr((IBAN_ST[h.status] || [h.status])[0]))}</span>` }], hist, { empty: 'لا يوجد سجل', search: false })}`;
  page.appendChild(card);
  $('#sfrec', card).onclick = () => supRecords(p).catch(e => toast(e.message));   // «زائدة» 2026-12-22
  $$('[data-sf]', card).forEach(a => a.onclick = e => { e.preventDefault(); openAttachment(a.dataset.sf, 'supplier_files'); });
  $$('[data-sfd]', card).forEach(b => b.onclick = async () => { if (!await confirmBox(tr('حذف المستند'), tr('يُحذف المستند من ملف المورد. متابعة؟'), 'حذف')) return; await db.del('supplier_files', { id: 'eq.' + b.dataset.sfd }); route(); });
  $('#sfadd', card).onclick = () => { const d = modal(tr('مستند المورد'), `<div class="fg">${field('النوع', `<select name="kind">${Object.entries(SUP_DOCS).filter(([k]) => k !== 'tender').map(([k, v]) => opt(k, tr(v))).join('')}</select>`)}${field('الرقم', inp('no', '', 'maxlength="60"'))}
      ${field('تاريخ الانتهاء', '<input type="date" name="expiry">')}<div class="wide"><label>${esc(tr('الملف (PDF أو صورة)'))}</label><input type="file" id="sff" accept=".pdf,image/*"></div></div>`, {
    onOk: async f => { const up = await supFileUp($('#sff', d), f.kind); if (!up && !f.no) throw new Error(tr('أرفق الملف أو اكتب رقمه'));
      await db.ins('supplier_files', Object.assign({ company_id: S.cid, party_id: p.id, kind: f.kind, doc_no: blank(f.no), expiry: blank(f.expiry) }, up ? { file_name: up.name, mime: up.mime, data: up.data } : { file_name: tr(SUP_DOCS[f.kind]) })); toast(tr('تم الحفظ')); route(); } }); };
  $('#sfst', card).onclick = () => supStatusDialog({ party: p.id, name: p.name, status: p.sup_status, reason: p.sup_status_reason, until: p.sup_status_until });
  $('#sfcl', card).onclick = () => modal(tr('التصنيف والمحتوى المحلي'), `<div class="fg">${field('حجم المنشأة', `<select name="size"><option value="">—</option>${Object.entries(SUP_SIZE).map(([k, v]) => opt(k, tr(v), p.size_class)).join('')}</select>`)}
      ${field('نسبة المحتوى المحلي %', inp('lc', p.local_content_pct ?? '', 'type="number" min="0" max="100" step="0.01"'))}${field('انتهاء شهادة المحتوى المحلي', `<input type="date" name="lce" value="${esc(p.lc_cert_expiry || '')}">`)}
      ${field('فئة الإنفاق', `<select name="cat">${none(p.spend_cat_id)}${cats.map(c => opt(c.id, uN(c.name), p.spend_cat_id)).join('')}</select>`)}${field('البنك', inp('bank', p.bank_name || ''))}</div>
    <p class="muted small">${esc(tr('التصنيف ونسبة المحتوى المحلي لتقارير الإنفاق المحلي الداخلية؛ متطلبات هيئة المحتوى المحلي والمشتريات الحكومية للتحقق.'))}</p>`,
    { onOk: async f => { await db.rpc('supplier_class_set', { p_party: p.id, p_doc: { size_class: f.size, lc_pct: f.lc, lc_expiry: f.lce, spend_cat: f.cat, bank: f.bank } }); toast(tr('تم الحفظ')); route(); } });
  $('#sfpl', card).onclick = () => supPortalDialog(p);
}
async function supPortalDialog(p, again) {
  const t = await db.rpc('supplier_portal_link', { p_party: p.id, p_new: !!again }), url = linkUrl('sup', t);
  const msg = tr('السادة') + ' ' + p.name + tr('،') + '\n' + tr('هذا رابطكم الخاص لتحديث مستنداتكم وتأكيد أوامر الشراء لدينا') + ':\n' + url;
  const d = modal(tr('رابط بوابة المورد'), `<p class="small" style="margin-top:0">${esc(tr('يفتح المورد برابطه الخاص دون حساب: يرفع مستنداته وشهاداته، ويطلب تغيير حسابه البنكي (يبقى معلّقا حتى تعتمدوه)، ويؤكد أوامر الشراء المفتوحة بمواعيد توريد.'))}</p>
    <input readonly dir="ltr" value="${esc(url)}" style="width:100%" aria-label="${esc(tr('الرابط'))}"><div class="row" style="gap:8px;margin-top:8px;flex-wrap:wrap"><button type="button" class="btn" id="spc">${esc(tr('نسخ الرابط'))}</button>
    ${p.phone ? waBtn(p.phone, msg, tr('إرسال واتساب'), 'btn wa') : ''}${p.email ? `<button type="button" class="btn" id="spm">${esc(tr('إرسال بالبريد من وعد'))}</button>` : ''}<button type="button" class="btn sm" id="spn">${esc(tr('رابط جديد (يلغي القديم)'))}</button></div>`, { ok: 'تم', onOk: async () => {} });
  $('#spc', d).onclick = () => copyBtn(url, d);
  if ($('#spm', d)) $('#spm', d).onclick = () => busy($('#spm', d), async () => { await db.rpc('supplier_portal_link', { p_party: p.id, p_mail: true }); toast(tr('سيُرسل البريد خلال دقائق')); });
  $('#spn', d).onclick = () => { $('#dlg').close(); supPortalDialog(p, true); };
}

/* ---------- tenders (inside the RFQ screen) ---------- */
const T_STAGE = { open: 'استقبال العروض', technical: 'التقييم الفني', financial: 'فتح المظاريف المالية', done: 'تمت الترسية' };
async function tenderBox(page, r, rl, qs, L) {
  const tender = r.mode === 'tender', open = r.status === 'open';
  const [crit, com, people, mins] = await Promise.all([tender ? db.get('rfq_criteria', { rfq_id: 'eq.' + r.id, order: 'sort' }) : [], tender ? db.get('rfq_committee', { rfq_id: 'eq.' + r.id }) : [],
    open && !qs.length ? db.rpc('tender_people', { p_company: S.cid }).catch(() => []) : [], db.get('rfq_minutes', { rfq_id: 'eq.' + r.id }).catch(() => [])]);
  if (tender) {   // the comparison shows no prices before the opening, and the one-quote award is not used
    $$('[data-aw],[data-eq]', page).forEach(b => b.remove());
    const t = $('.card table', page);   // the comparison: the line rows and the total row carry prices
    if (!r.fin_opened_at && t) [...t.tBodies[0].rows].slice(0, rl.length + 1).forEach(tr0 => [...tr0.cells].slice(tr0.cells.length - qs.length).forEach(td => { td.textContent = tr('مختوم'); }));
  }
  const card = document.createElement('div'); card.className = 'card';
  const sheet = tender && r.t_stage !== 'open' ? await db.rpc('tender_sheet', { p_rfq: r.id }).catch(() => null) : null;
  const pn = q => (L.pm[q.party_id] || {}).name || '';
  card.innerHTML = `<div class="row" style="justify-content:space-between;align-items:center;flex-wrap:wrap"><h2>${esc(tr(tender ? 'المناقصة' : 'الترسية'))}${tender ? ` <span class="badge info">${esc(tr(T_STAGE[r.t_stage] || r.t_stage))}</span>` : ''}</h2>
      <div class="row" style="gap:6px;flex-wrap:wrap">${open && r.t_stage === 'open' && !qs.length ? `<button class="btn sm" id="tdset">${esc(tr(tender ? 'إعداد المناقصة' : 'تحويل إلى مناقصة بظرفين'))}</button>` : ''}
        ${tender && open && r.t_stage === 'open' && qs.length ? `<button class="btn sm pri" id="tdcl">${esc(tr('إغلاق استقبال العروض وبدء التقييم الفني'))}</button>` : ''}
        ${tender && r.t_stage === 'technical' ? `<button class="btn sm" id="tdct">${esc(tr('إغلاق التقييم الفني'))}</button>` : ''}
        ${tender && r.t_stage === 'technical' && r.tech_closed_at ? `<button class="btn sm pri" id="tdof">${esc(tr('فتح المظاريف المالية'))}</button>` : ''}
        ${open && qs.length && (!tender || r.t_stage === 'financial') ? `<button class="btn sm pri" id="tdaw">${esc(tr('ترسية حسب البند (مورد أو أكثر)'))}</button>` : ''}
        ${mins.length ? `<button class="btn sm" id="tdmn">${esc(tr('محضر الترسية'))}</button>` : ''}</div></div>
    ${tender ? `<p class="small muted">${esc(tr('الأسعار مختومة داخل النظام حتى يُغلق التقييم الفني وتُفتح المظاريف المالية للعروض المجتازة فقط. الوزن الفني'))} <b class="num">${r.tech_weight}%</b> · ${esc(tr('الحد الأدنى الفني'))} <b class="num">${r.tech_pass}</b></p>
      <dl class="kv"><dt>${esc(tr('المعايير'))}</dt><dd>${crit.map(c => esc(uN(c.name)) + ' <span class="num">' + +c.weight + '%</span>').join(' · ') || '—'}</dd><dt>${esc(tr('لجنة التقييم'))}</dt><dd>${(sheet ? sheet.committee : com).map(m => esc(uN(m.name) || '') + (m.role === 'chair' ? ' (' + esc(tr('رئيس')) + ')' : '') + (m.done != null ? ` <span class="small muted num">${m.done}</span>` : '')).join(' · ') || com.length}</dd></dl>
      ${sheet ? tbl([{ t: 'المورد', k: 'supplier' }, { t: 'الدرجة الفنية', r: 1, h: q => q.tech_score == null ? '—' : `<span class="num">${q.tech_score}</span> ${q.tech_ok ? `<span class="badge ok">${esc(tr('مجتاز'))}</span>` : `<span class="badge bad">${esc(tr('غير مجتاز'))}</span>`}` },
        { t: 'الدرجة المالية', r: 1, h: q => q.fin_score == null ? '—' : `<span class="num">${q.fin_score}</span>` }, { t: 'الدرجة النهائية', r: 1, h: q => q.final_score == null ? '—' : `<b class="num">${q.final_score}</b>` },
        { t: 'الإجمالي', r: 1, h: q => q.total == null ? esc(tr('مختوم')) : money(q.total) }], sheet.quotes.slice().sort((a, b) => n0(b.final_score) - n0(a.final_score)), { search: false }) : ''}`
      : `<p class="small muted">${esc(tr('رسِّ كل بند على العرض الأنسب له؛ ينشأ أمر شراء لكل مورد فائز، ويُحفظ محضر الترسية.'))}</p>`}`;
  page.appendChild(card);
  const on = (s, fn) => { const b = $(s, card); if (b) b.onclick = fn; };
  on('#tdset', () => tenderSetup(r, crit, com, people));
  on('#tdcl', () => busy($('#tdcl', card), async () => { try { await db.rpc('tender_close', { p_rfq: r.id }); toast(tr('بدأ التقييم الفني؛ أُبلغ أعضاء اللجنة')); route(); } catch (e) { toast(e.message); } }));
  on('#tdct', () => busy($('#tdct', card), async () => { try { await db.rpc('tender_close_tech', { p_rfq: r.id }); toast(tr('أُغلق التقييم الفني')); route(); } catch (e) { toast(e.message); } }));
  on('#tdof', async () => { if (!await confirmBox(tr('فتح المظاريف المالية'), tr('تُفتح أسعار العروض المجتازة فنيا فقط، وتبقى مظاريف غير المجتازين مختومة. لا يمكن التراجع. متابعة؟'), 'فتح')) return;
    try { await db.rpc('tender_open_fin', { p_rfq: r.id }); toast(tr('فُتحت المظاريف المالية')); route(); } catch (e) { toast(e.message); } });
  on('#tdaw', () => tenderAward(r, rl, qs, L, sheet));
  on('#tdmn', () => tenderMinutesPrint(r, mins[0]));
}
function tenderSetup(r, crit, com, people) {
  const cr = crit.length ? crit.map(c => ({ name: c.name, weight: +c.weight })) : [{ name: tr('المطابقة الفنية للمواصفات'), weight: 50 }, { name: tr('الخبرة والأعمال السابقة'), weight: 30 }, { name: tr('مدة التوريد والضمان'), weight: 20 }];
  const cm = {}; com.forEach(m => cm[m.user_id] = m.role);
  const d = modal(tr('إعداد المناقصة'), `<div class="fg">${field('الوزن الفني %', inp('tw', r.tech_weight ?? 70, 'type="number" min="0" max="100"'))}${field('الحد الأدنى للدرجة الفنية', inp('tp', r.tech_pass ?? 60, 'type="number" min="0" max="100"'))}</div>
    <p class="small muted">${esc(tr('الدرجة النهائية = الفنية × الوزن الفني + المالية × الباقي. الدرجة المالية = أقل إجمالي ÷ إجمالي العرض × 100.'))}</p>
    <h3>${esc(tr('معايير التقييم الفني (مجموع الأوزان 100)'))}</h3><div class="tw"><table class="lines"><tbody id="tcr">${[0, 1, 2, 3, 4, 5].map(i => `<tr><td><input name="cn${i}" value="${esc((cr[i] || {}).name || '')}" aria-label="${esc(tr('المعيار'))} ${i + 1}"></td><td><input name="cw${i}" type="number" min="0" max="100" value="${esc((cr[i] || {}).weight ?? '')}" style="width:90px" aria-label="${esc(tr('الوزن'))} ${i + 1}"></td></tr>`).join('')}</tbody></table></div>
    <h3>${esc(tr('لجنة التقييم'))}</h3><div class="tw"><table><tbody>${people.map(p => `<tr><td>${esc(uN(p.name) || '')}</td><td><select data-cm="${p.user}" aria-label="${esc(tr('الدور'))}"><option value="">—</option>${opt('member', tr('عضو'), cm[p.user])}${opt('chair', tr('رئيس'), cm[p.user])}</select></td></tr>`).join('')}</tbody></table></div>
    <p class="small muted">${esc(tr('يمكن أن يكون أعضاء اللجنة من أي قسم؛ يرون الجانب الفني فقط ويقيّمون من «لجان المناقصات».'))}</p>
    ${r.mode === 'tender' ? `<label class="row" style="gap:6px"><input type="checkbox" name="simple"> ${esc(tr('إلغاء المناقصة والعودة إلى طلب عروض عادي'))}</label>` : ''}`, {
    wide: true, onOk: async f => {
      if (f.simple) { await db.rpc('tender_setup', { p_rfq: r.id, p_doc: { mode: 'simple' } }); route(); return; }
      const criteria = [0, 1, 2, 3, 4, 5].filter(i => (f['cn' + i] || '').trim() && +f['cw' + i] > 0).map(i => ({ name: f['cn' + i].trim(), weight: +f['cw' + i] }));
      const committee = $$('[data-cm]', d).filter(s => s.value).map(s => ({ user: s.dataset.cm, role: s.value }));
      await db.rpc('tender_setup', { p_rfq: r.id, p_doc: { mode: 'tender', tech_weight: +f.tw, tech_pass: +f.tp, criteria, committee } }); toast(tr('تم الحفظ')); route(); } });
}
function tenderAward(r, rl, qs, L, sheet) {
  const ok = q => r.mode !== 'tender' || (sheet && (sheet.quotes.find(x => x.id === q.id) || {}).tech_ok);
  const pool = qs.filter(ok), pn = q => (L.pm[q.party_id] || {}).name || '';
  const nm = l => l.item_id ? ((L.im[l.item_id] || {}).name || '') : l.account_code + ' · ' + ((L.am[l.account_code] || {}).name || '');
  modal(tr('الترسية حسب البند'), `<p class="small">${esc(tr('اختر لكل بند العرض الفائز، أو «لا ترسية» لبند يُستبعد. ينشأ أمر شراء لكل مورد.'))}</p>
    <div class="tw"><table class="lines"><thead><tr><th>${esc(tr('البند'))}</th><th>${esc(tr('الكمية'))}</th><th>${esc(tr('العرض الفائز'))}</th></tr></thead><tbody>${rl.map(l => `<tr><td>${esc(nm(l))}</td><td><input name="q_${l.id}" type="number" min="0" step="0.001" value="${+l.qty}" style="width:90px" aria-label="${esc(tr('الكمية'))}"></td>
      <td><select name="w_${l.id}" aria-label="${esc(tr('العرض الفائز'))}"><option value="">${esc(tr('لا ترسية'))}</option>${pool.map(q => opt(q.id, pn(q))).join('')}</select></td></tr>`).join('')}</tbody></table></div>
    ${field(r.mode === 'tender' ? 'مبررات الترسية (تُكتب في المحضر)' : 'ملاحظة المحضر', '<textarea name="note" rows="3"></textarea>', 'wide')}`, {
    wide: true, ok: 'ترسية', onOk: async f => { const awards = rl.filter(l => f['w_' + l.id]).map(l => ({ line: l.id, quote: f['w_' + l.id], qty: +f['q_' + l.id] }));
      const pos = await db.rpc('rfq_award_split', { p_rfq: r.id, p_awards: awards, p_note: blank(f.note) });
      toast(tr('أُنشئت أوامر الشراء') + ': ' + pos.map(p => p.no).join('، ')); location.hash = '#/porders/' + pos[0].po; } });
}
function tenderMinutesPrint(r, m) {
  const b = m.body || {}, w = document.createElement('div');
  w.innerHTML = `<div class="sheet" style="padding:10mm"><h1 style="text-align:center">${esc(tr(b.mode === 'tender' ? 'محضر ترسية مناقصة' : 'محضر ترسية'))}</h1>
    <p><b>${esc(tr('الرقم'))}:</b> <span class="num">${esc(b.no || '')}</span> · <b>${esc(tr('الموضوع'))}:</b> ${esc(uT(b.title) || '')} · <b>${esc(tr('التاريخ'))}:</b> ${fdate(b.date)}</p>
    ${b.mode === 'tender' ? `<p><b>${esc(tr('الوزن الفني'))}:</b> <span class="num">${b.tech_weight}%</span> · <b>${esc(tr('الحد الأدنى الفني'))}:</b> <span class="num">${b.tech_pass}</span> · <b>${esc(tr('المعايير'))}:</b> ${(b.criteria || []).map(c => esc(uN(c.name)) + ' ' + c.weight + '%').join('، ')}</p>` : ''}
    <h3>${esc(tr('العروض'))}</h3><table class="tbl"><thead><tr><th>${esc(tr('المورد'))}</th><th>${esc(tr('الفنية'))}</th><th>${esc(tr('المالية'))}</th><th>${esc(tr('النهائية'))}</th><th>${esc(tr('الإجمالي'))}</th><th>${esc(tr('مدة التوريد'))}</th></tr></thead>
      <tbody>${(b.quotes || []).map(q => `<tr><td>${esc(uT(q.supplier))}</td><td class="num">${q.tech ?? '—'}${q.tech_ok === false ? ' ✗' : ''}</td><td class="num">${q.fin ?? '—'}</td><td class="num">${q.final ?? '—'}</td><td class="num">${q.total == null ? esc(tr('مختوم')) : money(q.total)}</td><td class="num">${q.delivery_days ?? '—'}</td></tr>`).join('')}</tbody></table>
    <h3>${esc(tr('الترسية'))}</h3><table class="tbl"><thead><tr><th>${esc(tr('البند'))}</th><th>${esc(tr('الكمية'))}</th><th>${esc(tr('المورد'))}</th><th>${esc(tr('السعر'))}</th><th>${esc(tr('متوسط الأسعار المقدمة'))}</th></tr></thead>
      <tbody>${(b.awards || []).map(a => `<tr><td>${esc(a.line)}</td><td class="num">${+a.qty}</td><td>${esc(uT(a.supplier))}</td><td class="num">${money(a.price)}</td><td class="num">${money(a.avg)}</td></tr>`).join('')}</tbody></table>
    ${m.note ? `<p><b>${esc(tr('مبررات الترسية'))}:</b> ${esc(uN(m.note))}</p>` : ''}<p><b>${esc(tr('أوامر الشراء'))}:</b> ${(b.orders || []).map(o => esc(o.no) + ' — ' + esc(uT(o.supplier))).join('، ')}</p>
    <h3>${esc(tr('اللجنة'))}</h3><table class="tbl"><tbody>${(b.committee || []).map(c => `<tr><td>${esc(uN(c.name) || '')}${c.role === 'chair' ? ' (' + esc(tr('رئيس')) + ')' : ''}</td><td style="width:45%">${esc(tr('التوقيع'))}:</td></tr>`).join('') || `<tr><td>${esc(tr('المعتمد'))}</td><td>${esc(tr('التوقيع'))}:</td></tr>`}</tbody></table></div>`;
  printWith(w.firstElementChild, '@page{size:A4 portrait;margin:12mm}');
}
// the supplier's RFQ link page, for a tender: the criteria and its technical proposal (after its prices)
function rfqTenderPortal(token, o) {
  const box = $('.portal .card'); if (!box) return;
  const q = o.quote || {}, el = document.createElement('div');
  el.innerHTML = `<h3>${esc(tr('العرض الفني'))}</h3><p class="small">${esc(tr('هذا الطلب مناقصة بظرفين: تبقى أسعاركم مختومة حتى ينتهي التقييم الفني. معايير التقييم'))}: ${(o.criteria || []).map(c => esc(uN(c.name)) + ' ' + c.weight + '%').join('، ')}</p>
    ${o.answered_at ? `<form id="rtf">${field('عرضكم الفني (المواصفات، الخبرة، الضمان، مدة التنفيذ)', `<textarea name="p" rows="5" maxlength="5000" ${o.open ? '' : 'disabled'}>${esc(q.proposal || '')}</textarea>`, 'wide')}
      ${o.open ? `<label>${esc(tr('ملفات العرض الفني (PDF أو صورة، حتى 5)'))}</label><input type="file" id="rtff" multiple accept=".pdf,image/*">` : ''}<p class="small muted">${esc(tr('الملفات المرفقة'))}: <span class="num">${q.files || 0}</span></p>
      <div id="rte"></div>${o.open ? `<button class="btn pri" id="rts">${esc(tr('حفظ العرض الفني'))}</button>` : ''}</form>` : `<p class="note">${esc(tr('أرسلوا أسعاركم أولا ثم أرفقوا العرض الفني.'))}</p>`}`;
  box.appendChild(el);
  if ($('#rts')) $('#rtf').onsubmit = async e => { e.preventDefault();
    try { await busy($('#rts'), async () => { const files = await Promise.all([...($('#rtff').files || [])].slice(0, 5).map(readAttachment));
      await db.rpc('rfq_portal_tech', { p_token: token, p_doc: { proposal: $('[name=p]', el).value, files } }); toast(tr('شكرا لكم، وصل عرضكم الفني')); rfqPublicView(token); }); } catch (er) { showErr($('#rte'), er); } };
}

/* ---------- tender committees (any user who sits on one) ---------- */
VIEWS['#/committee'] = async (page, arg) => {
  if (arg) return committeeSheet(page, arg);
  const mine = await db.get('rfq_committee', { user_id: 'eq.' + S.session.user.id, company_id: 'eq.' + S.cid, select: 'rfq_id,role' });
  const sheets = (await Promise.all(mine.map(m => db.rpc('tender_sheet', { p_rfq: m.rfq_id }).catch(() => null)))).filter(Boolean);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('لجان المناقصات'))}</h1><div class="muted">${esc(tr('المناقصات التي أنت عضو في لجنة تقييمها. تقيّم الجانب الفني لكل عرض دون رؤية الأسعار.'))}</div></div></div>
    ${tbl([{ t: 'الرقم', h: s => `<span class="num">${esc(s.no)}</span>` }, { t: 'الموضوع', k: 'title' }, { t: 'المرحلة', h: s => `<span class="badge ${s.stage === 'technical' ? 'wait' : ''}">${esc(tr(T_STAGE[s.stage] || s.stage))}</span>` },
      { t: 'دورك', h: s => esc(tr(s.my_role === 'chair' ? 'رئيس' : 'عضو')) }], sheets, { empty: 'لست عضوا في أي لجنة', onRow: true })}`;
  bindRows(page, sheets, s => location.hash = '#/committee/' + s.id);
};
async function committeeSheet(page, id) {
  const s = await db.rpc('tender_sheet', { p_rfq: id }), live = s.stage === 'technical';
  page.innerHTML = `<div class="head"><div><a href="#/committee" class="small back">${esc(tr('لجان المناقصات'))}</a><h1>${esc(uT(s.title))} <span class="badge info">${esc(tr(T_STAGE[s.stage] || s.stage))}</span></h1>
      <div class="muted"><span class="num">${esc(s.no)}</span> · ${esc(tr('الحد الأدنى الفني'))} <span class="num">${s.tech_pass}</span></div></div>${live && s.my_role === 'chair' ? `<button class="btn pri" id="cmct">${esc(tr('إغلاق التقييم الفني'))}</button>` : ''}</div>
    <div class="card"><h2>${esc(tr('البنود المطلوبة'))}</h2>${tbl([{ t: 'البند', k: 'desc' }, { t: 'الكمية', r: 1, h: l => `<span class="num">${+l.qty}</span>` }], s.lines, { search: false })}</div>
    <div class="card"><h2>${esc(tr('تقدم اللجنة'))}</h2><p>${s.committee.map(m => esc(uN(m.name) || '') + (m.role === 'chair' ? ' (' + esc(tr('رئيس')) + ')' : '') + ` <span class="num small">${m.done}/${s.quotes.length * s.criteria.length}</span>`).join(' · ')}</p></div>
    ${s.quotes.map(q => `<div class="card"><h2 data-nt>${esc(q.supplier)}</h2><p class="small">${esc(tr('مدة التوريد'))}: <span class="num">${q.delivery_days ?? '—'}</span> · ${esc(tr('صالح حتى'))}: ${fdate(q.valid_until)}${q.terms ? ' · ' + esc(uT(q.terms)) : ''}</p>
      ${q.proposal ? `<p style="white-space:pre-wrap">${esc(q.proposal)}</p>` : `<p class="muted">${esc(tr('لا يوجد عرض فني مكتوب'))}</p>`}
      ${q.files.length ? `<p>${q.files.map(f => `<a href="#" data-sf="${f.id}">${esc(uN(f.name) || tr('ملف'))}</a>`).join(' · ')}</p>` : ''}
      <form data-q="${q.id}"><div class="fg">${s.criteria.map(c => field(c.name + ' (' + c.weight + '%)', inp('c_' + c.id, (q.mine || {})[c.id] ?? '', `type="number" min="0" max="100" step="0.5" ${live ? 'required' : 'disabled'}`))).join('')}</div>
      ${q.tech_score != null ? `<p>${esc(tr('الدرجة الفنية'))}: <b class="num">${q.tech_score}</b></p>` : ''}${live ? `<button class="btn sm pri">${esc(tr('حفظ تقييمي'))}</button>` : ''}</form></div>`).join('')}`;
  $$('[data-sf]', page).forEach(a => a.onclick = e => { e.preventDefault(); openAttachment(a.dataset.sf, 'supplier_files'); });
  $$('form[data-q]', page).forEach(f => f.onsubmit = async e => { e.preventDefault(); const v = formData(f);
    try { await busy($('button', f), () => db.rpc('tender_score', { p_quote: f.dataset.q, p_scores: s.criteria.map(c => ({ criterion: c.id, score: v['c_' + c.id] === '' ? null : +v['c_' + c.id] })) })); toast(tr('تم الحفظ')); } catch (er) { toast(er.message); } });
  if ($('#cmct', page)) $('#cmct', page).onclick = () => busy($('#cmct', page), async () => { try { await db.rpc('tender_close_tech', { p_rfq: id }); toast(tr('أُغلق التقييم الفني')); route(); } catch (e) { toast(e.message); } });
}

/* ---------- purchase order: change order, versions, supplier confirmation, approval steps, return to supplier ---------- */
async function poExtra(page, doc, lines, L) {
  if (!can('purch') && !can('stock')) return;
  const [steps, vers] = await Promise.all([db.get('po_appr_steps', { order_id: 'eq.' + doc.id, order: 'step' }).catch(() => []), db.get('po_versions', { order_id: 'eq.' + doc.id, order: 'revision.desc' }).catch(() => [])]);
  const open = doc.status === 'open', bar = $('.head .row', page);
  const add = (id, t, cls = 'btn') => { if (!bar) return null; const b = document.createElement('button'); b.className = cls; b.id = id; b.textContent = tr(t); bar.insertBefore(b, bar.lastElementChild); return b; };
  const card = document.createElement('div'); card.className = 'card';
  card.innerHTML = `<h2>${esc(tr('المتابعة والإصدارات'))}${doc.revision ? ` <span class="badge info">${esc(tr('الإصدار'))} <span class="num">${doc.revision}</span></span>` : ''}</h2>
    <dl class="kv"><dt>${esc(tr('تأكيد المورد'))}</dt><dd>${doc.sup_confirmed_at ? `<span class="badge ok">${esc(tr('مؤكد'))}</span> ${fdate(doc.sup_confirmed_at)}${doc.sup_confirm_ref ? ' · <span class="num">' + esc(doc.sup_confirm_ref) + '</span>' : ''}${doc.sup_confirm_src === 'portal' ? ' · ' + esc(tr('من بوابة المورد')) : ''}` : `<span class="badge wait">${esc(tr('لم يؤكد بعد'))}</span>`}</dd>
      ${lines.some(l => l.promised_date) ? `<dt>${esc(tr('مواعيد التوريد'))}</dt><dd>${lines.filter(l => l.promised_date).map(l => esc(poLineName(L, l)) + ': ' + fdate(l.promised_date)).join(' · ')}</dd>` : ''}
      ${steps.length ? `<dt>${esc(tr('خطوات الاعتماد'))}</dt><dd>${steps.map(s => `${esc(uN(s.label))} ${s.done_at ? `<span class="badge ${s.ok ? 'ok' : 'bad'}">${esc(tr(s.ok ? 'اعتُمد' : 'رُفض'))}</span>` : `<span class="badge wait">${esc(tr('بانتظار'))}</span>`}`).join(' ← ')}</dd>` : ''}</dl>
    ${vers.length ? tbl([{ t: 'الإصدار', h: v => `<span class="num">${v.revision}</span>` }, { t: 'التاريخ', h: v => fdate(v.made_at) }, { t: 'السبب', k: 'reason' }, { t: 'قبل', r: 1, h: v => money(v.total_before) }, { t: 'بعد', r: 1, h: v => money(v.total_after) },
      { t: '', h: v => `<button class="btn sm" data-vv="${v.id}">${esc(tr('عرض'))}</button>` }], vers, { search: false }) : ''}`;
  page.appendChild(card);
  // 0308: the letters of credit of this order, with their shipment, and its completion certificates
  db.rpc('lc_list', { p_company: S.cid, p_order: doc.id }).then(ls => { if (!ls.length || !card.isConnected) return; const e = document.createElement('div'); e.className = 'card'; e.innerHTML = `<h2>${esc(tr('الاعتمادات المستندية'))}</h2>` + tbl([{ t: 'الرقم', h: l => `<span class="num">${esc(l.no)}</span>` }, { t: 'المبلغ', r: 1, h: l => curAmt(l.amount, l.currency) }, { t: 'آخر موعد للشحن', h: l => fdate(l.latest_ship) }, { t: 'الشحن', h: l => l.shipped_on ? `${fdate(l.shipped_on)}${l.bl_no ? ' · <span class="num">' + esc(l.bl_no) + '</span>' : ''}${l.eta ? `<div class="small muted">${esc(tr('الوصول المتوقع'))} ${fdate(l.eta)}</div>` : ''}` : bdg('لم يُشحن', 'wait') }, { t: 'المستندات', h: l => { const n = (l.docs || []).filter(d => d.on).length; return `<span class="num">${n} / ${(l.docs || []).length}</span>`; } }, { t: 'ينتهي', h: l => fdate(l.expiry) }, { t: '', h: l => l.status === 'open' ? `<button type="button" class="btn sm" data-lct="${l.id}">${esc(tr('متابعة'))}</button>` : '' }], ls); card.after(e); $$('[data-lct]', e).forEach(b => b.onclick = () => lcTrack(ls.find(l => l.id === b.dataset.lct))); }).catch(() => {});
  if (doc.needs_cert) db.rpc('certs_list', { p_company: S.cid, p_order: doc.id }).then(cs => { if (!cs.length || !card.isConnected) return; const e = document.createElement('div'); e.className = 'card'; e.innerHTML = `<h2>${esc(tr('شهادات الإنجاز'))}</h2>` + tbl([{ t: 'الرقم', h: c => `<a class="num" href="#/servcerts">${esc(c.no)}</a>` }, { t: 'التاريخ', h: c => fdate(c.date) }, { t: 'القيمة', r: 1, h: c => money(c.total) }, { t: 'الحالة', h: c => bdg({ pending: 'بانتظار التحقق', approved: 'معتمدة', rejected: 'مرفوضة', void: 'ملغاة' }[c.status], { pending: 'wait', approved: 'ok', rejected: 'bad' }[c.status]) }], cs); card.after(e); }).catch(() => {});
  $$('[data-vv]', card).forEach(b => b.onclick = () => { const v = vers.find(x => x.id === b.dataset.vv), s = v.snapshot || {};
    modal(tr('الإصدار') + ' ' + v.revision, `<p>${fdate(s.date)} · ${esc(tr('التوريد المتوقع'))} ${fdate(s.expected_date)} · ${money(s.total)}</p>${tbl([{ t: 'البند', h: l => esc(poLineName(L, l)) }, { t: 'الكمية', r: 1, h: l => qtyTxt(l.qty) }, { t: 'السعر', r: 1, h: l => money(l.unit_price) }, { t: 'المبلغ', r: 1, h: l => money(l.amount) }], s.lines || [], { search: false })}`, { ok: 'إغلاق', onOk: async () => {} }); });
  if (!open) return;
  const touched = lines.some(l => n0(l.received) || n0(l.billed));
  if (can('purch') && (doc.appr === 'approved' || touched || doc.sup_confirmed_at)) { const b = add('pxch', 'أمر تغيير'); if (b) b.onclick = () => poChangeDialog(doc, lines, L); }
  if (can('purch')) { const b = add('pxcf', 'تأكيد المورد'); if (b) b.onclick = () => modal(tr('تأكيد المورد'), `<div class="fg">${field('مرجع التأكيد (رقم أمر المورد أو رسالته)', inp('ref', doc.sup_confirm_ref || ''), 'wide')}</div>
    <div class="tw"><table class="lines"><thead><tr><th>${esc(tr('البند'))}</th><th>${esc(tr('موعد التوريد المؤكد'))}</th></tr></thead><tbody>${lines.map(l => `<tr><td>${esc(poLineName(L, l))}</td><td><input type="date" name="d_${l.id}" value="${esc(l.promised_date || doc.expected_date || '')}" aria-label="${esc(tr('موعد التوريد'))}"></td></tr>`).join('')}</tbody></table></div>`,
    { onOk: async f => { await db.rpc('po_confirm', { p_order: doc.id, p_ref: blank(f.ref), p_lines: lines.map(l => ({ line: l.id, promised: blank(f['d_' + l.id]) })) }); toast(tr('تم الحفظ')); route(); } }); }
  if (lines.some(l => n0(l.received) > 0 && l.item_id)) { const b = add('pxrt', 'إرجاع للمورد'); if (b) b.onclick = () => rtsForm({ order: doc, lines, L }); }
}
function poChangeDialog(doc, lines, L) {
  const d = modal(tr('أمر تغيير') + ' · ' + doc.no, `<p class="small muted">${esc(tr('يُحفظ الإصدار الحالي ويُرفع رقم الإصدار. لا تقل الكمية عن المستلم أو المفوتر، ولا يتغير سعر بند فُوتر. الكمية صفر تحذف بندا لم يُستلم. زيادة القيمة تعيد الأمر للاعتماد.'))}</p>
    <div class="tw"><table class="lines"><thead><tr><th>${esc(tr('البند'))}</th><th>${esc(tr('المستلم'))}</th><th>${esc(tr('الكمية'))}</th><th>${esc(tr('السعر'))}${doc.currency ? ' ' + esc(doc.currency) : ''}</th><th>${esc(tr('موعد التوريد'))}</th></tr></thead><tbody>
      ${lines.map(l => `<tr><td>${esc(poLineName(L, l))}</td><td class="num">${qtyTxt(l.received)}</td><td><input name="q_${l.id}" type="number" min="0" step="0.001" value="${+l.qty}" style="width:90px" aria-label="${esc(tr('الكمية'))}"></td>
        <td><input name="p_${l.id}" type="number" min="0" step="any" value="${+(l.fx_price == null ? l.unit_price : l.fx_price)}" style="width:110px" ${n0(l.billed) ? 'disabled' : ''} aria-label="${esc(tr('السعر'))}"></td><td><input type="date" name="d_${l.id}" value="${esc(l.promised_date || '')}" aria-label="${esc(tr('موعد التوريد'))}"></td></tr>`).join('')}
      <tr><td><select name="ni" aria-label="${esc(tr('بند جديد'))}"><option value="">+ ${esc(tr('بند جديد'))}</option>${L.items.filter(i => i.active !== false).map(i => opt(i.id, i.code + ' · ' + uN(i.name))).join('')}</select></td><td></td><td><input name="nq" type="number" min="0" step="0.001" style="width:90px" aria-label="${esc(tr('الكمية'))}"></td><td><input name="np" type="number" min="0" step="0.01" style="width:110px" aria-label="${esc(tr('السعر'))}"></td><td></td></tr></tbody></table></div>
    <div class="fg">${field('التوريد المتوقع', `<input type="date" name="ex" value="${esc(doc.expected_date || '')}">`)}${field('سبب التعديل', inp('reason', '', 'required'), 'wide')}</div>`, {
    wide: true, onOk: async f => { const ls = lines.map(l => ({ id: l.id, qty: +f['q_' + l.id], price: f['p_' + l.id] == null ? undefined : +f['p_' + l.id], promised: blank(f['d_' + l.id]) }));
      if (f.ni) { if (!(+f.nq > 0)) throw new Error(tr('الكمية أكبر من صفر')); const it = L.im[f.ni]; ls.push({ item: f.ni, qty: +f.nq, price: +f.np, vat: n0(it && it.vat_rate == null ? 15 : it.vat_rate) }); }
      const rv = await db.rpc('po_change', { p_order: doc.id, p_doc: { reason: f.reason, expected: blank(f.ex), lines: ls } }); toast(tr('حُفظ الإصدار') + ' ' + rv); route(); } });
}

/* ---------- expediting ---------- */
VIEWS['#/expedite'] = async (page, arg, q) => {
  if (!can('purch') && !can('stock')) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const days = +(q && q.get('d')) || 14, rows = await db.rpc('po_expedite', { p_company: S.cid, p_days: days });
  const msg = x => tr('السادة') + ' ' + x.supplier + tr('،') + '\n' + tr('نتابع معكم توريد') + ' «' + x.desc + '» ' + tr('من أمر الشراء') + ' ' + x.no + ' (' + tr('المتبقي') + ' ' + qtyTxt(n0(x.qty) - n0(x.received)) + ') ' + tr('والمستحق في') + ' ' + x.due + '. ' + tr('نرجو تأكيد موعد التوريد.');
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('متابعة التوريد'))}</h1><div class="muted">${esc(tr('البنود غير المستلمة المستحقة خلال الأيام القادمة أو المتأخرة، بالموعد المؤكد من المورد وإلا بالتاريخ المتوقع للأمر.'))}</div></div>
      <div class="row">${[7, 14, 30].map(n => `<a class="btn sm ${n === days ? 'pri' : ''}" href="#/expedite?d=${n}">${esc(arCount(n, 'يوم'))}</a>`).join('')}</div></div>
    ${tbl([{ t: 'الأمر', h: x => `<a href="#/porders/${x.order}" class="num">${esc(x.no)}</a>` }, { t: 'المورد', h: x => `<span data-nt>${esc(x.supplier)}</span>` }, { t: 'البند', k: 'desc' },
      { t: 'المتبقي', r: 1, h: x => qtyTxt(n0(x.qty) - n0(x.received)) }, { t: 'الموعد', h: x => `<span class="num">${fdate(x.due)}</span> ${x.late ? `<span class="badge bad">${esc(tr('متأخر'))} ${esc(arCount(-x.days, 'يوم'))}</span>` : `<span class="badge wait">${esc(tr('بعد'))} <span class="num">${x.days}</span></span>`}` },
      { t: 'التأكيد', h: x => x.confirmed ? `<span class="badge ok">${esc(tr(x.promised ? 'موعد مؤكد' : 'مؤكد'))}</span>` : `<span class="badge">${esc(tr('غير مؤكد'))}</span>` },
      { t: '', h: x => x.phone ? waBtn(x.phone, msg(x), tr('متابعة'), 'btn sm wa') : '' }], rows, { empty: 'لا توجد بنود مستحقة' })}`;
};

/* ---------- returns to suppliers ---------- */
const RTS_ST = { draft: ['مسودة', 'wait'], shipped: ['شُحن للمورد', 'info'], closed: ['مغلق', 'ok'], cancelled: ['ملغى', ''] };
const RTS_OC = { replace: 'استبدال', credit: 'إشعار دائن (خصم من المورد)', repair: 'إصلاح وإعادة' };
VIEWS['#/rts'] = async page => {
  if (!can('purch') && !can('stock')) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const [rows, qcs, sups] = await Promise.all([db.get('supplier_returns', Object.assign(C(), { order: 'date.desc,no.desc', limit: 300 })),
    db.get('qc_inspections', Object.assign(C(), { ref_kind: 'eq.receipt', qty_rejected: 'gt.0', order: 'created_at.desc', limit: 50 })).catch(() => []), db.get('parties', Object.assign(C(), { kind: 'eq.supplier', select: 'id,name' })).catch(() => [])]);
  const pn = {}; sups.forEach(p => pn[p.id] = p.name); const done = new Set(rows.filter(r => r.status !== 'cancelled').map(r => r.qc_id));
  const waiting = qcs.filter(q => !done.has(q.id));
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('المرتجعات للموردين'))}</h1><div class="muted">${esc(tr('مستند إرجاع يخرج البضاعة المرفوضة من المخزون برقم موافقة المورد، ويتابع الاستبدال أو الإشعار الدائن.'))}</div></div></div>
    ${waiting.length ? `<div class="card"><h2>${esc(tr('مرفوضات الجودة بلا مرتجع'))}</h2>${tbl([{ t: 'الفحص', h: x => `<span class="num">${esc(x.no || '')}</span>` }, { t: 'الاستلام', k: 'ref_label' }, { t: 'المورد', h: x => esc(pn[x.party_id] || '') },
      { t: 'المرفوض', r: 1, h: x => qtyTxt(x.qty_rejected) }, { t: '', h: x => `<button class="btn sm pri" data-fq="${x.id}">${esc(tr('إرجاع للمورد'))}</button>` }], waiting, { search: false })}</div>` : ''}
    <div class="card">${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.no)}</span>` }, { t: 'التاريخ', h: r => fdate(r.date) }, { t: 'المورد', h: r => esc(pn[r.party_id] || '') }, { t: 'المعالجة', h: r => esc(tr(RTS_OC[r.outcome])) },
      { t: 'رقم موافقة المورد', h: r => `<span class="num">${esc(r.rma_no || '—')}</span>` }, { t: 'القيمة', r: 1, h: r => money(r.value) }, { t: 'الحالة', h: r => `<span class="badge ${RTS_ST[r.status][1]}">${esc(tr(RTS_ST[r.status][0]))}</span>` }], rows, { empty: 'لا توجد مرتجعات', onRow: true })}</div>`;
  bindRows(page, rows, rtsOpen);
  $$('[data-fq]', page).forEach(b => b.onclick = async () => { const qc = waiting.find(x => x.id === b.dataset.fq); const [g] = await db.get('goods_receipts', { id: 'eq.' + qc.ref_id });
    if (!g) return toast(tr('الاستلام غير موجود')); const [[o], ls, L] = await Promise.all([db.get('purchase_orders', { id: 'eq.' + g.order_id }), db.get('purchase_order_lines', { order_id: 'eq.' + g.order_id, order: 'id' }), poLookups()]);
    rtsForm({ order: o, lines: ls, L, receipt: g.id, qc }); });
};
function rtsForm({ order, lines, L, receipt, qc }) {
  const ls = lines.filter(l => l.item_id && n0(l.received) > 0);
  const d = modal(tr('إرجاع للمورد') + ' · ' + order.no, `<div class="fg">${field('المعالجة', `<select name="oc">${Object.entries(RTS_OC).map(([k, v]) => opt(k, tr(v), 'replace')).join('')}</select>`)}${field('رقم موافقة المورد (RMA)', inp('rma', ''))}
      ${field('السبب', inp('reason', qc ? tr('رفض فحص الجودة') + ' ' + (qc.no || '') : '', 'required'), 'wide')}</div>
    <div class="tw"><table class="lines"><thead><tr><th>${esc(tr('البند'))}</th><th>${esc(tr('المستلم'))}</th><th>${esc(tr('كمية الإرجاع'))}</th></tr></thead><tbody>${ls.map(l => `<tr><td>${esc(poLineName(L, l))}</td><td class="num">${qtyTxt(l.received)}</td>
      <td><input name="q_${l.id}" type="number" min="0" max="${+l.received}" step="0.001" value="${qc && qc.item_id === l.item_id ? +qc.qty_rejected : ''}" style="width:90px" aria-label="${esc(tr('الكمية'))}"></td></tr>`).join('')}</tbody></table></div>`, {
    wide: true, onOk: async f => { const id = await db.rpc('rts_save', { p_company: S.cid, p_doc: { order: order.id, receipt: receipt || null, qc: qc ? qc.id : null, outcome: f.oc, rma: blank(f.rma), reason: f.reason,
      lines: ls.map(l => ({ line: l.id, qty: f['q_' + l.id] === '' ? 0 : +f['q_' + l.id] })) } }); toast(tr('حُفظ المرتجع')); location.hash = '#/rts'; route(); } });
  return d;
}
async function rtsOpen(r) {
  const [ls, L, bills, [sup]] = await Promise.all([db.get('supplier_return_lines', { return_id: 'eq.' + r.id }), poLookups(), db.get('purchase_bills', { order_id: 'eq.' + r.order_id, status: 'eq.posted', select: 'id,no,date' }).catch(() => []), db.get('parties', { id: 'eq.' + r.party_id })]);
  const nm = l => (L.im[l.item_id] || {}).name || '';
  const d = modal(tr('مرتجع للمورد') + ' ' + r.no, `<dl class="kv"><dt>${esc(tr('المورد'))}</dt><dd>${esc(uN((sup || {}).name) || '')}</dd><dt>${esc(tr('المعالجة'))}</dt><dd>${esc(tr(RTS_OC[r.outcome]))}</dd><dt>${esc(tr('السبب'))}</dt><dd>${esc(uN(r.reason))}</dd>
      <dt>${esc(tr('رقم موافقة المورد'))}</dt><dd class="num">${esc(r.rma_no || '—')}</dd><dt>${esc(tr('الحالة'))}</dt><dd>${esc(tr(RTS_ST[r.status][0]))}${r.credit_note_id ? ' · ' + esc(tr('صدر إشعار دائن')) : ''}</dd></dl>
    ${tbl([{ t: 'البند', h: nm }, { t: 'الكمية', r: 1, h: l => qtyTxt(l.qty) }, { t: 'التكلفة', r: 1, h: l => money(r2(n0(l.qty) * n0(l.unit_cost))) }], ls, { search: false })}
    ${r.status === 'draft' ? `<div class="fg">${field('رقم موافقة المورد (RMA)', inp('rma', r.rma_no || ''))}${r.outcome === 'credit' && bills.length ? field('فاتورة المورد (لإشعار دائن)', `<select name="bill"><option value="">${esc(tr('لم تُفوتر بعد'))}</option>${bills.map(b => opt(b.id, b.no + ' · ' + b.date)).join('')}</select>`) : ''}</div>
      <div class="row" style="gap:8px"><button type="button" class="btn pri" id="rtsh">${esc(tr('شحن للمورد'))}</button><button type="button" class="btn danger" id="rtcx">${esc(tr('إلغاء'))}</button></div>`
      : r.status === 'shipped' ? `<div class="fg">${field('ملاحظة الإغلاق (وصل البديل، الإشعار…)', inp('cn', ''), 'wide')}</div><button type="button" class="btn pri" id="rtcl">${esc(tr('إغلاق المرتجع'))}</button>` : ''}
    <div class="row" style="margin-top:10px"><button type="button" class="btn" id="rtpr">${esc(tr('طباعة'))}</button></div>`, { ok: 'إغلاق', wide: true, onOk: async () => {} });
  const on = (s, fn) => { const b = $(s, d); if (b) b.onclick = () => busy(b, async () => { try { await fn(); $('#dlg').close(); route(); } catch (e) { toast(e.message); } }); };
  on('#rtsh', async () => { await db.rpc('rts_ship', { p_id: r.id, p_rma: blank($('[name=rma]', d).value), p_bill: $('[name=bill]', d) ? blank($('[name=bill]', d).value) : null }); toast(tr('شُحن المرتجع')); });
  on('#rtcx', () => db.rpc('rts_close', { p_id: r.id, p_status: 'cancelled' }));
  on('#rtcl', () => db.rpc('rts_close', { p_id: r.id, p_status: 'closed', p_note: blank($('[name=cn]', d).value) }));
  $('#rtpr', d).onclick = () => { const w = document.createElement('div');
    w.innerHTML = invSheet(['مرتجع للمورد', 'Return to Supplier'], [[['الرقم', 'No.'], r.no], [['التاريخ', 'Date'], fdate(r.date)], [['المورد', 'Supplier'], (sup || {}).name || ''], [['رقم الموافقة', 'RMA'], r.rma_no || ''], [['السبب', 'Reason'], r.reason]],
      [['البند', 'Item'], ['الكمية', 'Qty'], ['التكلفة', 'Cost']], ls.map(l => [esc(nm(l)), qtyTxt(l.qty), money(r2(n0(l.qty) * n0(l.unit_cost)))]), [['أمين المستودع', 'Storekeeper'], ['مستلم المورد', 'Supplier\'s receiver']], tr(RTS_OC[r.outcome]));
    printWith(w.firstElementChild, '@page{size:A4 portrait;margin:12mm}'); };
}

/* ---------- item suppliers, lead times and the reorder plan ---------- */
VIEWS['#/itemsup'] = async (page, arg) => {
  if (!can('purch') && !can('stock')) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  // «زائدة» 2026-12-22: the reorder plan (one suggested quantity with its method) is «إعادة الطلب» (#/reorder); this page keeps the item's suppliers
  if (arg === 'plan') { location.replace('#/reorder'); return; }
  const tab = 'list';
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('موردو الأصناف ومهل التوريد'))}</h1><div class="muted">${esc(tr('لكل صنف مورده المفضّل ومهلة توريده وحده الأدنى للطلب وعبوته؛ ومنها تحسب «إعادة الطلب» نقطة الطلب وتاريخه والكمية المقترحة.'))}</div></div><a class="btn" href="#/reorder">${esc(tr('إعادة الطلب'))}</a></div><div id="isb"></div>`;
  const box = $('#isb', page);
  const [items, sups] = await Promise.all([db.get('items', Object.assign(C(), { type: 'eq.stock', order: 'code', select: 'id,code,name,unit,active,purchase_price' })), db.get('parties', Object.assign(C(), { kind: 'eq.supplier', order: 'name', select: 'id,name,active' })).catch(() => [])]);
  const im = {}, pm = {}; items.forEach(i => im[i.id] = i); sups.forEach(p => pm[p.id] = p);
  const rows = await db.get('item_suppliers', Object.assign(C(), { order: 'item_id' }));
  box.innerHTML = `${can('purch') ? `<div class="row" style="margin-bottom:10px"><button class="btn pri" id="isn">+ ${esc(tr('مورد لصنف'))}</button></div>` : ''}
    ${tbl([{ t: 'الصنف', h: x => esc(((im[x.item_id] || {}).code || '') + ' · ' + (uN((im[x.item_id] || {}).name) || '')) + (x.preferred ? ` <span class="badge ok">${esc(tr('المفضّل'))}</span>` : '') }, { t: 'المورد', h: x => esc(uN((pm[x.party_id] || {}).name) || '') },
      { t: 'رمز المورد', h: x => `<span class="num">${esc(x.supplier_code || '—')}</span>` }, { t: 'مهلة التوريد (يوم)', r: 1, h: x => x.lead_days ?? '—' }, { t: 'الحد الأدنى للطلب', r: 1, h: x => x.moq == null ? '—' : qtyTxt(x.moq) },
      { t: 'العبوة', r: 1, h: x => x.pack_qty == null ? '—' : qtyTxt(x.pack_qty) }, { t: 'السعر', r: 1, h: x => money(x.price) }], rows, { empty: 'لا توجد بيانات', onRow: can('purch') })}`;
  const form = x => modal(tr('مورد الصنف'), `<div class="fg">${field('الصنف', `<select name="item" ${x ? 'disabled' : ''}>${items.filter(i => i.active !== false || (x && x.item_id === i.id)).map(i => opt(i.id, i.code + ' · ' + uN(i.name), x && x.item_id)).join('')}</select>`)}
      ${field('المورد', `<select name="party" ${x ? 'disabled' : ''}>${sups.filter(p => p.active !== false || (x && x.party_id === p.id)).map(p => opt(p.id, uN(p.name), x && x.party_id)).join('')}</select>`)}
      ${field('مهلة التوريد (يوم)', inp('lead', x && x.lead_days, 'type="number" min="0" max="365"'))}${field('الحد الأدنى للطلب', inp('moq', x && x.moq, 'type="number" min="0" step="0.001"'))}${field('العبوة (مضاعفات الطلب)', inp('pack', x && x.pack_qty, 'type="number" min="0" step="0.001"'))}
      ${field('السعر', inp('price', x && x.price, 'type="number" min="0" step="0.01"'))}${field('رمز الصنف عند المورد', inp('code', x && x.supplier_code, 'maxlength="60"'))}
      ${field('', `<label class="row" style="gap:6px"><input type="checkbox" name="pref" ${x && x.preferred ? 'checked' : ''}> ${esc(tr('المورد المفضّل لهذا الصنف'))}</label>`)}</div>`, {
    onOk: async f => { const row = { lead_days: f.lead === '' ? null : +f.lead, moq: f.moq === '' ? null : +f.moq, pack_qty: f.pack === '' ? null : +f.pack, price: f.price === '' ? null : +f.price, supplier_code: blank(f.code), preferred: !!f.pref };
      if (x) await db.upd('item_suppliers', { id: 'eq.' + x.id }, row); else await db.ins('item_suppliers', Object.assign(row, { company_id: S.cid, item_id: f.item, party_id: f.party })); toast(tr('تم الحفظ')); route(); } });
  if ($('#isn', box)) $('#isn', box).onclick = () => form(null);
  if (can('purch')) bindRows(box, rows, form);
};

/* ---------- annual purchasing plan ---------- */
VIEWS['#/pplan'] = async (page, arg) => {
  if (!can('purch') && !has('owner', 'admin', 'finance')) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  if (arg) return pplanView(page, arg);
  const rows = await db.get('purch_plans', Object.assign(C(), { order: 'year.desc,created_at.desc' }));
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('خطة المشتريات السنوية'))}</h1><div class="muted">${esc(tr('ما تحتاجه المنشأة خلال السنة بالربع ومركز التكلفة، مقارنة بالميزانية وما طُلب فعلا.'))}</div></div>${can('purch') ? `<a class="btn pri" href="#/pplan/new">${esc(tr('خطة جديدة'))}</a>` : ''}</div>
    ${tbl([{ t: 'السنة', h: p => `<span class="num">${p.year}</span>` }, { t: 'العنوان', k: 'title' }, { t: 'الحالة', h: p => `<span class="badge ${p.status === 'approved' ? 'ok' : 'wait'}">${esc(tr(p.status === 'approved' ? 'معتمدة' : 'مسودة'))}</span>` }], rows, { empty: 'لا توجد خطط', onRow: true })}`;
  bindRows(page, rows, p => location.hash = '#/pplan/' + p.id);
};
async function pplanView(page, id) {
  const isNew = id === 'new', [plans, lines, L, ccs, cats, deps] = await Promise.all([isNew ? [] : db.get('purch_plans', { id: 'eq.' + id }), isNew ? [] : db.get('purch_plan_lines', { plan_id: 'eq.' + id, order: 'quarter' }), poLookups(),
    db.get('cost_centers', Object.assign(C(), { order: 'code', select: 'id,code,name' })).catch(() => []), db.get('spend_categories', Object.assign(C(), { order: 'name' })).catch(() => []), db.get('departments', Object.assign(C(), { order: 'name', select: 'id,name' })).catch(() => [])]);
  const p = plans[0] || { year: +today().slice(0, 4) + (today().slice(5, 7) >= '10' ? 1 : 0), title: '', status: 'draft' }, edit = can('purch') && p.status === 'draft';
  let ls = lines.map(l => ({ what: l.item_id ? 'i:' + l.item_id : 'a:' + l.account_code, desc: l.description || '', cat: l.spend_cat_id || '', cc: l.cost_center_id || '', dep: l.department_id || '', quarter: l.quarter, qty: +l.qty, price: +l.unit_price }));
  if (!ls.length) ls = [{ quarter: 1 }];
  const vs = isNew ? [] : await db.rpc('purch_plan_vs', { p_plan: id }).catch(() => []);
  const opts = L.items.filter(i => i.active !== false).map(i => opt('i:' + i.id, i.code + ' · ' + uN(i.name))).join('') + `<optgroup label="${esc(tr('حسابات المصروفات'))}">${L.expAcc.map(a => opt('a:' + a.code, a.code + ' · ' + uN(a.name))).join('')}</optgroup>`;
  const ccn = {}; ccs.forEach(c => ccn[c.id] = c.code + ' · ' + c.name);
  page.innerHTML = `<div class="head"><div><a href="#/pplan" class="small back">${esc(tr('خطة المشتريات السنوية'))}</a><h1>${esc(uT(p.title) || tr('خطة جديدة'))} ${p.status === 'approved' ? `<span class="badge ok">${esc(tr('معتمدة'))}</span>` : ''}</h1></div>
      <div class="row">${!isNew && has('owner', 'admin', 'finance') ? `<button class="btn ${p.status === 'approved' ? '' : 'pri'}" id="ppd">${esc(tr(p.status === 'approved' ? 'إعادتها مسودة' : 'اعتماد الخطة'))}</button>` : ''}</div></div>
    <form id="ppf" class="card"><div class="fg">${field('السنة', inp('year', p.year, `type="number" min="2000" max="2100" ${edit || isNew ? '' : 'disabled'}`))}${field('العنوان', inp('title', p.title, `required ${edit || isNew ? '' : 'disabled'}`), 'wide')}</div>
      <div class="tw"><table class="lines"><thead><tr><th>${esc(tr('صنف أو حساب'))}</th><th>${esc(tr('الوصف'))}</th><th>${esc(tr('الفئة'))}</th><th>${esc(tr('مركز التكلفة'))}</th><th>${esc(tr('القسم'))}</th><th>${esc(tr('الربع'))}</th><th>${esc(tr('الكمية'))}</th><th>${esc(tr('السعر التقديري'))}</th><th class="r">${esc(tr('المبلغ'))}</th><th></th></tr></thead><tbody id="ppl"></tbody></table></div>
      ${edit || isNew ? `<div class="row" style="margin-top:8px"><button type="button" class="btn sm" id="ppa">+ ${esc(tr('بند'))}</button></div><div id="ppe"></div><div class="row" style="margin-top:12px"><button class="btn pri" id="pps">${esc(tr('حفظ'))}</button></div>` : ''}</form>
    ${vs.length ? `<div class="card"><h2>${esc(tr('مقابل الميزانية'))}</h2>${tbl([{ t: 'الحساب', h: x => `<span class="num">${esc(uN(x.account))}</span> ${esc(uN((L.am[x.account] || {}).name) || '')}` }, { t: 'مركز التكلفة', h: x => esc(ccn[x.cost_center] || '—') },
      { t: 'المخطط', r: 1, h: x => money(x.planned) }, { t: 'الميزانية', r: 1, h: x => x.budget == null ? '—' : money(x.budget) }, { t: 'المطلوب فعلا', r: 1, h: x => money(x.ordered) },
      { t: '', h: x => x.budget != null && n0(x.planned) > n0(x.budget) ? `<span class="badge bad">${esc(tr('يتجاوز الميزانية'))}</span>` : x.budget == null ? `<span class="badge">${esc(tr('بلا ميزانية'))}</span>` : '' }], vs, { search: false })}</div>` : ''}`;
  const sel = (m, v, list) => `<select data-f="${m}" ${edit || isNew ? '' : 'disabled'}>${none(v)}${list.map(x => opt(x.id, x.code ? x.code + ' · ' + uN(x.name) : uN(x.name), v)).join('')}</select>`;
  const draw = () => { $('#ppl', page).innerHTML = ls.map((l, i) => `<tr data-i="${i}"><td style="min-width:180px"><select data-f="what" ${edit || isNew ? '' : 'disabled'}><option value="">—</option>${opts}</select></td><td><input data-f="desc" value="${esc(l.desc || '')}" ${edit || isNew ? '' : 'disabled'}></td>
      <td>${sel('cat', l.cat, cats)}</td><td>${sel('cc', l.cc, ccs)}</td><td>${sel('dep', l.dep, deps)}</td><td><select data-f="quarter" ${edit || isNew ? '' : 'disabled'}>${[1, 2, 3, 4].map(n => opt(n, 'Q' + n, l.quarter)).join('')}</select></td>
      <td><input data-f="qty" type="number" min="0" step="0.001" value="${esc(l.qty ?? '')}" style="width:80px" ${edit || isNew ? '' : 'disabled'}></td><td><input data-f="price" type="number" min="0" step="0.01" value="${esc(l.price ?? '')}" style="width:100px" ${edit || isNew ? '' : 'disabled'}></td>
      <td class="r num">${money(r2(n0(l.qty) * n0(l.price)))}</td><td>${edit || isNew ? `<button type="button" class="btn sm" data-rm aria-label="${esc(tr('حذف البند'))}">×</button>` : ''}</td></tr>`).join('');
    $$('tr', $('#ppl', page)).forEach(t => { $('[data-f=what]', t).value = ls[+t.dataset.i].what || ''; }); };
  draw();
  $('#ppl', page).addEventListener('change', e => { const t = e.target.closest('tr'); if (!t || !e.target.dataset.f) return; ls[+t.dataset.i][e.target.dataset.f] = e.target.value; if (['qty', 'price'].includes(e.target.dataset.f)) draw(); });
  $('#ppl', page).addEventListener('click', e => { if (e.target.matches('[data-rm]')) { ls.splice(+e.target.closest('tr').dataset.i, 1); if (!ls.length) ls.push({ quarter: 1 }); draw(); } });
  if ($('#ppa', page)) $('#ppa', page).onclick = () => { ls.push({ quarter: 1 }); draw(); };
  if ($('#pps', page)) $('#ppf', page).onsubmit = async e => { e.preventDefault(); const f = formData(e.target);
    const lines = ls.filter(l => l.what).map(l => Object.assign(l.what.startsWith('i:') ? { item: l.what.slice(2) } : { account: l.what.slice(2) }, { desc: blank(l.desc), spend_cat: blank(l.cat), cost_center: blank(l.cc), department: blank(l.dep), quarter: +l.quarter || 1, qty: +l.qty, price: +l.price || 0 }));
    if (lines.some(l => !(l.qty > 0))) return showErr($('#ppe', page), tr('الكمية أكبر من صفر'));
    try { await busy($('#pps', page), async () => { const nid = await db.rpc('purch_plan_save', { p_company: S.cid, p_doc: Object.assign({ year: +f.year, title: f.title, lines }, isNew ? {} : { id }) }); toast(tr('تم الحفظ')); location.hash = '#/pplan/' + nid; route(); }); } catch (er) { showErr($('#ppe', page), er); } };
  if ($('#ppd', page)) $('#ppd', page).onclick = () => p.status === 'approved' ? busy($('#ppd', page), async () => { await db.rpc('purch_plan_decide', { p_plan: id, p_approve: false }); route(); })
    : modal(tr('اعتماد الخطة'), field('ملاحظة (مطلوبة إذا تجاوزت بنود الميزانية)', inp('n', '')), { ok: 'اعتماد', onOk: async f => { await db.rpc('purch_plan_decide', { p_plan: id, p_approve: true, p_note: blank(f.n) }); toast(tr('اعتُمدت الخطة')); route(); } });
}

/* ---------- spend analysis ---------- */
VIEWS['#/spendx'] = async (page, arg, q) => {
  if (!can('purch') && !has('owner', 'admin', 'finance')) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const y = today().slice(0, 4), from = (q && q.get('from')) || y + '-01-01', to = (q && q.get('to')) || today();
  const a = await db.rpc('spend_analysis', { p_company: S.cid, p_from: from, p_to: to }), tot = n0(a.total), pct = v => tot > 0 ? (Math.round(n0(v) / tot * 1000) / 10) + '%' : '—';
  const hhiTxt = a.hhi >= 2500 ? ['تركّز مرتفع', 'bad'] : a.hhi >= 1500 ? ['تركّز متوسط', 'wait'] : ['تركّز منخفض', 'ok'];
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('تحليل الإنفاق والوفر'))}</h1><div class="muted">${esc(tr('فواتير الموردين المرحّلة قبل الضريبة، حسب الفئة والمورد، مع الإنفاق المحلي والوفر المحقق.'))}</div></div></div>
    <form id="spf" class="row" style="margin-bottom:12px">${field('من', `<input type="date" name="from" value="${from}">`)}${field('إلى', `<input type="date" name="to" value="${to}">`)}<button class="btn" style="align-self:end">${esc(tr('عرض'))}</button></form>
    <div class="grid" style="margin-bottom:12px">${[['إجمالي الإنفاق', money(tot)], ['عدد الموردين', a.suppliers], ['الإنفاق المحلي', money(a.local) + ' · ' + pct(a.local)], ['مع المنشآت الصغيرة والمتوسطة', money(a.sme) + ' · ' + pct(a.sme)],
      ['المحتوى المحلي المرجّح', a.lc_weighted == null ? '—' : a.lc_weighted + '%'], ['وفر الترسية', money(a.rfq_savings)], ['أثر تغير الأسعار', money(a.price_change)], ['مؤشر التركّز (HHI)', `<span class="num">${a.hhi}</span> <span class="badge ${hhiTxt[1]}">${esc(tr(hhiTxt[0]))}</span>`]]
      .map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num">${v}</div></div>`).join('')}</div>
    <p class="small muted">${esc(tr('وفر الترسية = (متوسط الأسعار المقدمة − السعر المُرسى) × الكمية. أثر تغير الأسعار = (سعر آخر أمر سابق للصنف − السعر الحالي) × الكمية؛ السالب زيادة.'))} ${esc(tr('المحتوى المحلي المرجّح من نسب الموردين المسجلة فقط، وتغطي من الإنفاق'))} ${money(a.lc_known)}${esc(tr('، وهو تقدير داخلي وليس منهجية هيئة المحتوى المحلي والمشتريات الحكومية.'))}</p>
    <div class="card"><h2>${esc(tr('حسب الفئة'))}</h2>${tbl([{ t: 'الفئة', h: x => esc(x.name ? ((LANG === 'en' && x.name_en) || uN(x.name)) : tr('بلا فئة')) + (x.unspsc ? ` <span class="small muted num">UNSPSC ${esc(x.unspsc)}</span>` : '') },
      { t: 'الإنفاق', r: 1, h: x => money(x.amount) }, { t: 'النسبة', r: 1, h: x => x.pct == null ? '—' : x.pct + '%' }, { t: 'الموردون', r: 1, h: x => x.suppliers }], a.by_cat, { search: false })}</div>
    <div class="card"><h2>${esc(tr('أكبر الموردين'))}</h2>${tbl([{ t: 'المورد', h: x => `<a href="#/statement/${x.party}" data-nt>${esc(x.name)}</a>` }, { t: 'الإنفاق', r: 1, h: x => money(x.amount) }, { t: 'الحصة', r: 1, h: x => x.pct == null ? '—' : x.pct + '%' }], a.top, { search: false })}</div>`;
  $('#spf', page).onsubmit = e => { e.preventDefault(); const f = formData(e.target); location.hash = `#/spendx?from=${f.from}&to=${f.to}`; };
};

/* ---------- approval matrix, spend categories, budget owners, settings ---------- */
const PX_CATS = [['تقنية المعلومات', 'Information technology', '43', false], ['الأثاث والتجهيزات المكتبية', 'Office furniture and equipment', '56', true], ['القرطاسية واللوازم المكتبية', 'Office supplies', '44', false],
  ['الصيانة والتشغيل', 'Maintenance and repair', '72', false], ['الخدمات الاستشارية والمهنية', 'Professional services', '80', false], ['النقل والشحن', 'Transport and freight', '78', false],
  ['المواد الخام', 'Raw materials', '', false], ['الأصول الرأسمالية', 'Capital assets', '', true]];
VIEWS['#/purchmatrix'] = async (page, arg) => {
  if (!can('purch') && !has('owner', 'admin', 'finance')) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const tab = ['limits', 'rules', 'paths', 'cats', 'owners', 'settings'].includes(arg) ? arg : 'limits', mgr = has('owner', 'admin', 'finance');
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('مصفوفة اعتماد المشتريات والإعدادات'))}</h1><div class="muted">${esc(tr('اعتماد أوامر الشراء حسب فئة الإنفاق ومركز التكلفة والقسم والمبلغ، فوق حد الاعتماد بالمبلغ.'))}</div></div></div>
    ${pxTabs('#/purchmatrix', [['limits', 'حدود الاعتماد بالمبلغ'], ['rules', 'قواعد الاعتماد'], ['paths', 'مسارات اعتماد المستندات'], ['cats', 'فئات الإنفاق'], ['owners', 'ملاك ميزانيات مراكز التكلفة'], ['settings', 'إعدادات المشتريات']], tab)}<div id="pmb"></div>`;
  const box = $('#pmb', page);
  // «زائدة» 2026-12-22: one place for every purchase approval setting: the amount limits (were a dialog in «اعتماد المشتريات») come first here
  if (tab === 'limits') { const c = S.company || {}, own = has('owner', 'admin'), dis = own ? '' : 'disabled';
    box.innerHTML = `<form id="plf" class="card"><div class="fg">${field('أمر الشراء يحتاج اعتمادا إذا تجاوز (فارغ = لا يحتاج)', inp('po', c.po_approve_above ?? '', `type="number" min="0" step="0.01" ${dis}`))}
        ${field('فاتورة المورد تحتاج اعتمادا إذا تجاوزت (فارغ = لا تحتاج)', inp('bill', c.bill_approve_above ?? '', `type="number" min="0" step="0.01" ${dis}`))}
        ${field('اجمع أوامر المورد الواحد خلال (أيام، فارغ = لا تجميع)', inp('split', c.po_split_days ?? '', `type="number" min="1" max="31" step="1" ${dis}`))}</div>
      <p class="muted small">${esc(tr('مع التجميع: إذا تجاوز مجموع أوامر المورد نفسه غير المعتمدة خلال هذه الأيام الحد، احتاج الأمر الجديد اعتمادا، حتى لا يُجزّأ الشراء تحت الحد.'))}</p>
      <p class="muted small">${esc(tr('الفاتورة الناتجة عن أمر شراء معتمد لا تحتاج اعتمادا جديدا ما دامت في حدود قيمته. لا يعتمد أحد مستندا أنشأه بنفسه إلا المالك. فوق الحد تنطبق «قواعد الاعتماد» بالفئة ومركز التكلفة والقسم، وكل ما ينتظر يظهر في صندوق واحد: «اعتماد المشتريات».'))}</p>
      ${own ? `<button class="btn pri" id="plfs">${esc(tr('حفظ'))}</button>` : `<p class="small muted">${esc(tr('يغيّرها المالك أو الإدارة.'))}</p>`}</form>`;
    if (own) $('#plf', box).onsubmit = e => { e.preventDefault(); const f = formData(e.target); busy($('#plfs', box), async () => { try {
      await db.rpc('purchase_limits_set', { p_company: S.cid, p_po: f.po === '' ? null : +f.po, p_bill: f.bill === '' ? null : +f.bill, p_split_days: f.split === '' ? 0 : +f.split }); await loadContext(); toast(tr('تم الحفظ')); route(); } catch (er) { toast(er.message); } }); };
    return; }
  // «زائدة» 2026-12-22: the steps of «مسارات الاعتماد» for purchase orders and supplier bills, the same rules (appr_rules) as #/docappr, shown and
  // edited here so purchasing needs one settings page; #/docappr keeps the other departments' documents
  if (tab === 'paths') return apRules(box, await apMembers().catch(() => []), ['purchase_order', 'purchase_bill'], has('owner', 'admin'));
  const [cats, ccs, deps, people, rules, cfg] = await Promise.all([db.get('spend_categories', Object.assign(C(), { order: 'name' })).catch(() => []), db.get('cost_centers', Object.assign(C(), { order: 'code' })).catch(() => []),
    db.get('departments', Object.assign(C(), { order: 'name', select: 'id,name' })).catch(() => []), can('purch') ? db.rpc('tender_people', { p_company: S.cid }).catch(() => []) : [],
    db.get('purch_appr_rules', Object.assign(C(), { order: 'min_amount' })).catch(() => []), db.get('purch_settings', C()).then(r => r[0] || {}).catch(() => ({}))]);
  const cn = {}, ccn = {}, dn = {}, un = {}; cats.forEach(c => cn[c.id] = c.name); ccs.forEach(c => ccn[c.id] = c.code + ' · ' + c.name); deps.forEach(d => dn[d.id] = d.name); people.forEach(p => un[p.user] = p.name);
  const AP = { user: 'مستخدم محدد', role: 'دور', cc_owner: 'مالك ميزانية مركز التكلفة', dept_head: 'مدير القسم' }, RL = { owner: 'المالك', admin: 'الإدارة', finance: 'المالية' };
  if (tab === 'rules') {
    box.innerHTML = `<p class="muted small">${esc(tr('ينتظر أمر الشراء اعتماد كل قاعدة تنطبق عليه بالترتيب (بعد حد الاعتماد بالمبلغ إن تجاوزه)، ولا يعتمد الشخص الواحد خطوتين، ولا يعتمد أحد أمرا أنشأه. فئة الأمر من أصنافه أو من فئة المورد. قسم الأمر قسم الموظف صاحب طلب الشراء.'))}</p>
      ${mgr ? `<div class="row" style="margin-bottom:10px"><button class="btn pri" id="pmn">+ ${esc(tr('قاعدة'))}</button></div>` : ''}
      ${tbl([{ t: 'الفئة', h: r => esc(cn[r.spend_cat_id] || '—') }, { t: 'مركز التكلفة', h: r => esc(ccn[r.cost_center_id] || '—') }, { t: 'القسم', h: r => esc(dn[r.department_id] || '—') }, { t: 'من مبلغ', r: 1, h: r => money(r.min_amount) },
        { t: 'المعتمد', h: r => esc(tr(AP[r.approver])) + (r.approver === 'user' ? ': ' + esc(un[r.approver_user] || '') : r.approver === 'role' ? ': ' + esc(tr(RL[r.approver_role])) : '') + (r.label ? ` <span class="small muted">(${esc(uN(r.label))})</span>` : '') },
        { t: 'الحالة', h: r => r.active ? `<span class="badge ok">${esc(tr('مفعّلة'))}</span>` : `<span class="badge">${esc(tr('موقوفة'))}</span>` }], rules, { empty: 'لا توجد قواعد؛ الاعتماد بالمبلغ فقط', onRow: mgr })}`;
    const form = r => { const d = modal(tr('قاعدة اعتماد'), `<div class="fg">${field('فئة الإنفاق', `<select name="cat">${none(r && r.spend_cat_id, tr('أي فئة'))}${cats.map(c => opt(c.id, uN(c.name), r && r.spend_cat_id)).join('')}</select>`)}
        ${field('مركز التكلفة', `<select name="cc">${none(r && r.cost_center_id, tr('أي مركز'))}${ccs.map(c => opt(c.id, c.code + ' · ' + uN(c.name), r && r.cost_center_id)).join('')}</select>`)}
        ${field('القسم', `<select name="dep">${none(r && r.department_id, tr('أي قسم'))}${deps.map(x => opt(x.id, uN(x.name), r && r.department_id)).join('')}</select>`)}${field('إذا بلغ الأمر (شامل الضريبة)', inp('min', r ? r.min_amount : 0, 'type="number" min="0" step="0.01"'))}
        ${field('المعتمد', `<select name="ap" id="pmap">${Object.entries(AP).map(([k, v]) => opt(k, tr(v), r ? r.approver : 'cc_owner')).join('')}</select>`)}
        <div id="pmu">${field('المستخدم', `<select name="user">${people.map(p => opt(p.user, uN(p.name), r && r.approver_user)).join('')}</select>`)}</div><div id="pmr">${field('الدور', `<select name="role">${Object.entries(RL).map(([k, v]) => opt(k, tr(v), r && r.approver_role)).join('')}</select>`)}</div>
        ${field('اسم الخطوة', inp('label', r && r.label, 'maxlength="80"'))}${r ? field('', `<label class="row" style="gap:6px"><input type="checkbox" name="active" ${r.active ? 'checked' : ''}> ${esc(tr('مفعّلة'))}</label>`) : ''}</div>
        ${r ? `<button type="button" class="btn danger sm" id="pmdl">${esc(tr('حذف القاعدة'))}</button>` : ''}<p class="muted small">${esc(tr('إذا لم يُسجَّل مالك لميزانية المركز أو مدير للقسم تعتمدها المالية.'))}</p>`, {
        onOk: async f => { await db.rpc('purch_appr_rule_save', { p_company: S.cid, p_doc: { id: r ? r.id : null, spend_cat: f.cat, cost_center: f.cc, department: f.dep, min: f.min, approver: f.ap, user: f.user, role: f.role, label: f.label, active: r ? !!f.active : true } }); toast(tr('تم الحفظ')); route(); } });
      const sy = () => { $('#pmu', d).hidden = $('#pmap', d).value !== 'user'; $('#pmr', d).hidden = $('#pmap', d).value !== 'role'; }; $('#pmap', d).onchange = sy; sy();
      if ($('#pmdl', d)) $('#pmdl', d).onclick = async () => { await db.rpc('purch_appr_rule_del', { p_rule: r.id }); $('#dlg').close(); route(); }; };
    if ($('#pmn', box)) $('#pmn', box).onclick = () => form(null);
    if (mgr) bindRows(box, rules, form);
  } else if (tab === 'cats') {
    box.innerHTML = `${can('purch') ? `<div class="row" style="margin-bottom:10px;gap:8px"><button class="btn pri" id="pcn">+ ${esc(tr('فئة'))}</button>${cats.length ? '' : `<button class="btn" id="pcd">${esc(tr('إضافة الفئات الشائعة'))}</button>`}</div>` : ''}
      <p class="muted small">${esc(tr('رمز التصنيف الدولي للمنتجات والخدمات (UNSPSC) اختياري، برقمين للقطاع أو أكثر للمستوى الأدق. تُربط الفئة بالأصناف من بطاقة الصنف هنا، وبالمورد من ملفه.'))}</p>
      ${tbl([{ t: 'الفئة', h: c => esc(uN(c.name)) + (c.name_en ? ` <span class="small muted">${esc(c.name_en)}</span>` : '') }, { t: 'UNSPSC', h: c => `<span class="num">${esc(c.unspsc || '—')}</span>` }, { t: 'رأسمالية', h: c => c.capex ? '✓' : '' },
        { t: 'الحالة', h: c => c.active ? '' : `<span class="badge">${esc(tr('موقوفة'))}</span>` }], cats, { empty: 'لا توجد فئات', onRow: can('purch') })}
      ${cats.length && can('purch') ? `<div class="card"><h2>${esc(tr('ربط الأصناف بالفئات'))}</h2><div id="pcit"></div></div>` : ''}`;
    const form = c => modal(tr('فئة إنفاق'), `<div class="fg">${field('الاسم', inp('name', c && c.name, 'required maxlength="80"'))}${field('الاسم بالإنجليزية', inp('name_en', c && c.name_en, 'maxlength="80"'))}${field('رمز UNSPSC', inp('unspsc', c && c.unspsc, 'dir="ltr" maxlength="8" inputmode="numeric"'))}
      ${field('', `<label class="row" style="gap:6px"><input type="checkbox" name="capex" ${c && c.capex ? 'checked' : ''}> ${esc(tr('إنفاق رأسمالي'))}</label>`)}${c ? field('', `<label class="row" style="gap:6px"><input type="checkbox" name="active" ${c.active ? 'checked' : ''}> ${esc(tr('مفعّلة'))}</label>`) : ''}</div>`,
      { onOk: async f => { if (f.unspsc && !/^\d{2}(\d{2}){0,3}$/.test(f.unspsc)) throw new Error(tr('رمز UNSPSC رقمان أو 4 أو 6 أو 8 أرقام')); const row = { name: f.name.trim(), name_en: blank(f.name_en), unspsc: blank(f.unspsc), capex: !!f.capex };
        if (c) { row.active = !!f.active; await db.upd('spend_categories', { id: 'eq.' + c.id }, row); } else await db.ins('spend_categories', Object.assign(row, { company_id: S.cid })); toast(tr('تم الحفظ')); route(); } });
    if ($('#pcn', box)) $('#pcn', box).onclick = () => form(null);
    if ($('#pcd', box)) $('#pcd', box).onclick = () => busy($('#pcd', box), async () => { await db.ins('spend_categories', PX_CATS.map(([n, e, u, cx]) => ({ company_id: S.cid, name: n, name_en: e, unspsc: u || null, capex: cx }))); route(); });
    if (can('purch')) bindRows(box, cats, form);
    if ($('#pcit', box)) { const items = await db.get('items', Object.assign(C(), { order: 'code', select: 'id,code,name,spend_cat_id,active' }));
      $('#pcit', box).innerHTML = tbl([{ t: 'الصنف', h: i => esc(i.code + ' · ' + uN(i.name)) }, { t: 'الفئة', h: i => `<select data-ic="${i.id}" aria-label="${esc(tr('الفئة'))}">${none(i.spend_cat_id)}${cats.map(c => opt(c.id, uN(c.name), i.spend_cat_id)).join('')}</select>` }], items.filter(i => i.active !== false), { search: true });
      $('#pcit', box).addEventListener('change', async e => { const s = e.target.closest('[data-ic]'); if (!s) return; try { await db.upd('items', { id: 'eq.' + s.dataset.ic }, { spend_cat_id: s.value || null }); toast(tr('تم الحفظ')); } catch (er) { toast(er.message); } }); }
  } else if (tab === 'owners') {
    box.innerHTML = `<p class="muted small">${esc(tr('مالك الميزانية يعتمد أوامر الشراء على مركزه حين تنص قاعدة على «مالك ميزانية مركز التكلفة».'))}</p>
      ${tbl([{ t: 'مركز التكلفة', h: c => esc(c.code + ' · ' + uN(c.name)) }, { t: 'مالك الميزانية', h: c => mgr ? `<select data-co="${c.id}" aria-label="${esc(tr('مالك الميزانية'))}">${none(c.owner_user)}${people.map(p => opt(p.user, uN(p.name), c.owner_user)).join('')}</select>` : esc(un[c.owner_user] || '—') }], ccs, { empty: 'لا توجد مراكز تكلفة' })}`;
    box.addEventListener('change', async e => { const s = e.target.closest('[data-co]'); if (!s) return; try { await db.rpc('cc_owner_set', { p_cc: s.dataset.co, p_user: s.value || null }); toast(tr('تم الحفظ')); } catch (er) { toast(er.message); } });
  } else {
    const c = Object.assign({ qual_required: false, iban_hold_days: 0, catalog_auto_po: true, pa_alert_pct: 80, pa_alert_days: 30, eoq_hold_pct: 20, expedite_days: 3, doc_alert_days: 30, risk_late_n: 3 }, cfg);
    box.innerHTML = `<form id="psf" class="card"><div class="fg">
      ${field('', `<label class="row" style="gap:6px"><input type="checkbox" name="qual_required" ${c.qual_required ? 'checked' : ''} ${mgr ? '' : 'disabled'}> ${esc(tr('المورد الجديد لا يُصدر له أمر شراء حتى يُؤهَّل'))}</label>`, 'wide')}
      ${field('أيام إيقاف الدفع بعد اعتماد تغيير الآيبان', inp('iban_hold_days', c.iban_hold_days, `type="number" min="0" max="30" ${mgr ? '' : 'disabled'}`))}
      ${field('', `<label class="row" style="gap:6px"><input type="checkbox" name="catalog_auto_po" ${c.catalog_auto_po ? 'checked' : ''}> ${esc(tr('طلب الكتالوج المعتمد يصبح أمر شراء تلقائيا'))}</label>`, 'wide')}
      ${field('تنبيه الاتفاقية الإطارية عند استهلاك %', inp('pa_alert_pct', c.pa_alert_pct, 'type="number" min="1" max="100"'))}${field('وقبل انتهائها بأيام', inp('pa_alert_days', c.pa_alert_days, 'type="number" min="0" max="365"'))}
      ${field('تكلفة إصدار الطلبية (ريال، للكمية الاقتصادية)', inp('eoq_order_cost', c.eoq_order_cost ?? '', 'type="number" min="0" step="0.01"'))}${field('تكلفة الاحتفاظ السنوية % من السعر', inp('eoq_hold_pct', c.eoq_hold_pct, 'type="number" min="0.01" max="100" step="0.01"'))}
      ${field('متابعة التوريد قبل الموعد بأيام', inp('expedite_days', c.expedite_days, 'type="number" min="0" max="60"'))}${field('تنبيه مستندات الموردين قبل انتهائها بأيام', inp('doc_alert_days', c.doc_alert_days, 'type="number" min="0" max="365"'))}
      ${field('عدد مرات التأخر التي ترفع مخاطر المورد', inp('risk_late_n', c.risk_late_n, 'type="number" min="1" max="50"'))}</div>
      <p class="muted small">${esc(tr('التأهيل وإيقاف الدفع للمالك أو الإدارة أو المالية. الأرقام الافتراضية اقتراحات قابلة للتعديل وليست معايير رسمية.'))}</p><div id="pse"></div><button class="btn pri" id="pss">${esc(tr('حفظ'))}</button></form>`;
    $('#psf', box).onsubmit = async e => { e.preventDefault(); const f = formData(e.target), doc = { catalog_auto_po: !!f.catalog_auto_po, pa_alert_pct: f.pa_alert_pct, pa_alert_days: f.pa_alert_days, eoq_order_cost: f.eoq_order_cost, eoq_hold_pct: f.eoq_hold_pct,
        expedite_days: f.expedite_days, doc_alert_days: f.doc_alert_days, risk_late_n: f.risk_late_n };
      if (mgr) Object.assign(doc, { qual_required: !!f.qual_required, iban_hold_days: f.iban_hold_days });
      try { await busy($('#pss', box), () => db.rpc('purch_settings_set', { p_company: S.cid, p_doc: doc })); toast(tr('تم الحفظ')); } catch (er) { showErr($('#pse', box), er); } };
  }
};

/* ---------- employees' catalogue ---------- */
VIEWS['#/catalog'] = async (page, arg) => {
  const manage = arg === 'manage' && can('purch');
  if (manage) {
    const [items, cat] = await Promise.all([db.get('items', Object.assign(C(), { order: 'code', select: 'id,code,name,catalog,active,type' })), db.rpc('catalog_items', { p_company: S.cid }).catch(() => [])]);
    const live = new Set(cat.map(c => c.item));
    page.innerHTML = `<div class="head"><div><a href="#/catalog" class="small back">${esc(tr('كتالوج الشراء'))}</a><h1>${esc(tr('إدارة الكتالوج'))}</h1><div class="muted">${esc(tr('يظهر الصنف للموظفين إذا كان في الكتالوج وله اتفاقية إطارية سارية مع مورد غير محظور، بأقل سعر متفق عليه.'))}</div></div><a class="btn" href="#/pagreements">${esc(tr('اتفاقيات الشراء الإطارية'))}</a></div>
      ${tbl([{ t: 'الصنف', h: i => esc(i.code + ' · ' + uN(i.name)) }, { t: 'في الكتالوج', h: i => `<input type="checkbox" data-ct="${i.id}" ${i.catalog ? 'checked' : ''} aria-label="${esc(tr('في الكتالوج'))}">` },
        { t: 'الاتفاقية', h: i => i.catalog ? (live.has(i.id) ? `<span class="badge ok">${esc(tr('سعر متفق عليه'))}</span>` : `<span class="badge wait">${esc(tr('لا توجد اتفاقية سارية'))}</span>`) : '' }], items.filter(i => i.active !== false), { empty: 'لا توجد أصناف' })}`;
    page.addEventListener('change', async e => { const c = e.target.closest('[data-ct]'); if (!c) return; try { await db.rpc('catalog_set', { p_item: c.dataset.ct, p_on: c.checked }); toast(tr('تم الحفظ')); } catch (er) { toast(er.message); } });
    return;
  }
  let rows = []; try { rows = await db.rpc('catalog_items', { p_company: S.cid }); } catch (e) { page.innerHTML = `<div class="note">${esc(tr('كتالوج الشراء متاح لمن تسمح لهم المنشأة بطلبات الشراء.'))}</div>`; return; }
  const cart = {};
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('كتالوج الشراء'))}</h1><div class="muted">${esc(tr('أصناف معتمدة بأسعار الاتفاقيات: اختر الكميات وأرسل الطلب، وبعد اعتماده يصدر أمر الشراء للمورد مباشرة دون طلب عروض أسعار.'))}</div></div>${can('purch') ? `<a class="btn" href="#/catalog/manage">${esc(tr('إدارة الكتالوج'))}</a>` : ''}</div>
    ${rows.length ? `<input id="ctq" type="search" placeholder="${esc(tr('بحث'))}" style="margin-bottom:10px;max-width:320px" aria-label="${esc(tr('بحث'))}">
    <div class="grid" id="ctg">${rows.map(x => `<div class="card" data-cn="${esc((x.name + ' ' + (x.name_en || '') + ' ' + x.code + ' ' + (x.cat || '')).toLowerCase())}"><div class="small muted">${esc(uN(x.cat) || '')}</div><h3 style="margin:4px 0">${escN(x.name, x.name_en)}</h3>
      <div class="small"><span class="num">${esc(x.code)}</span> · ${esc(uN(x.unit) || '')}</div><div class="v num" style="margin:6px 0">${money(x.price)}</div><div class="small muted">${esc(uT(x.supplier) || '')}</div>
      <input type="number" min="0" step="1" data-cq="${x.item}" placeholder="${esc(tr('الكمية'))}" style="width:100px;margin-top:6px" aria-label="${esc(tr('الكمية'))}"></div>`).join('')}</div>
    <div class="card" style="position:sticky;bottom:0"><div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:8px"><b id="ctt">${money(0)}</b>
      <div class="row" style="gap:8px;flex-wrap:wrap">${field('مطلوب بتاريخ', `<input type="date" id="ctd" min="${today()}">`)}${field('ملاحظة', '<input id="ctn" maxlength="300">')}<button class="btn pri" id="cts" style="align-self:end">${esc(tr('إرسال طلب الشراء'))}</button></div></div><div id="cte"></div></div>`
    : `<div class="note">${esc(tr('لا توجد أصناف في الكتالوج بعد.'))}</div>`}`;
  if (!rows.length) return;
  const sum = () => { let t = 0; Object.entries(cart).forEach(([k, q]) => { const x = rows.find(r => r.item === k); if (x) t += r2(q * n0(x.price) * (1 + n0(x.vat) / 100)); }); $('#ctt', page).textContent = money(r2(t)) + ' ' + tr('شامل الضريبة'); };
  $('#ctg', page).addEventListener('input', e => { const i = e.target.closest('[data-cq]'); if (!i) return; const q = +i.value; if (q > 0) cart[i.dataset.cq] = q; else delete cart[i.dataset.cq]; sum(); });
  $('#ctq', page).oninput = e => { const v = arWords(e.target.value); $$('[data-cn]', page).forEach(c => c.hidden = !arHit(c.dataset.cn, v)); };
  $('#cts', page).onclick = () => busy($('#cts', page), async () => {
    const lines = Object.entries(cart).map(([item, qty]) => ({ item, qty }));
    if (!lines.length) return showErr($('#cte', page), tr('اختر صنفا واحدا على الأقل'));
    try { await db.rpc('submit_request', { p_company: S.cid, p_kind: 'purchase', p_sub: null, p_from: blank($('#ctd', page).value), p_to: null, p_amount: null, p_payload: { lines }, p_note: blank($('#ctn', page).value) });
      toast(tr('أُرسل الطلب')); location.hash = '#/requests'; } catch (er) { showErr($('#cte', page), er); } });
};

/* ---------- public pages: a supplier registers; a supplier's private portal ---------- */
const supRegToken = () => (location.hash.match(/^#\/supreg\/([0-9a-f]{64})/) || [])[1] || null;
const supPortalToken = () => (location.hash.match(/^#\/sup\/([0-9a-f]{64})/) || [])[1] || null;
const pxPortalHead = (o, sub) => `<div class="phead"><div>${o.logo ? `<img src="${esc(o.logo)}" alt="" style="max-height:48px">` : ''}<h1>${esc((LANG === 'en' && o.company_en) || o.company)}</h1><div class="small muted">${esc(sub)}</div></div>
  <button type="button" class="btn sm" id="plg">${LANG === 'en' ? 'عربي' : 'English'}</button></div>`;
async function supRegView(token) {
  document.title = tr('تسجيل مورد') + ' · ' + tr('وعد');
  $('#app').innerHTML = `<div class="portal"><div class="muted">${esc(tr('جاري التحميل…'))}</div></div>`;
  let o = null; try { o = await db.rpc('supplier_reg_view', { p_token: token }); } catch (e) { o = null; }
  const box = $('.portal');
  if (!o) { box.innerHTML = `<div class="card"><h2>${esc(tr('الرابط غير صالح'))}</h2></div>`; return; }
  const need = o.docs || [], kinds = [...new Set(need.concat(['cr', 'vat', 'iban', 'zakat', 'gosi', 'saudization', 'chamber', 'iso', 'lc']))];
  box.innerHTML = pxPortalHead(o, tr('تسجيل مورد جديد')) + `<div class="card"><p>${esc(tr('سجّلوا بيانات منشأتكم ومستنداتها، وتصل إلى فريق المشتريات للمراجعة. يصلكم القرار على بريدكم.'))}</p>
    <form id="srf" novalidate><div class="fg">${field('اسم المنشأة', inp('name', '', 'required maxlength="160"'), 'wide')}${field('الاسم بالإنجليزية', inp('name_en', '', 'maxlength="160" dir="ltr"'), 'wide')}
      ${field('الدولة', `<select name="country">${opt('SA', tr('المملكة العربية السعودية'), 'SA')}${opt('XX', tr('خارج المملكة'), 'SA')}</select>`)}<div id="srcw" hidden>${field('رمز الدولة', inp('cc', '', 'dir="ltr" maxlength="2" placeholder="AE"'))}</div>
      ${field('السجل التجاري', inp('cr_no', '', 'dir="ltr" inputmode="numeric" maxlength="10"'))}${field('الرقم الضريبي', inp('vat_no', '', 'dir="ltr" inputmode="numeric" maxlength="15"'))}
      ${field('المدينة', inp('city', '', 'maxlength="80"'))}${field('العنوان الوطني', inp('address', '', 'maxlength="300"'), 'wide')}${field('الشخص المسؤول', inp('contact', '', 'maxlength="120"'))}
      ${field('الجوال', inp('phone', '', 'required dir="ltr" placeholder="05XXXXXXXX"'))}${field('البريد الإلكتروني', inp('email', '', 'required type="email" dir="ltr"'))}
      ${field('الآيبان', inp('iban', '', 'dir="ltr" maxlength="34" id="sri"') + '<div class="small" id="srik"></div>')}${field('البنك', inp('bank', '', 'maxlength="120"'))}
      ${field('حجم المنشأة', `<select name="size_class"><option value="">—</option>${Object.entries(SUP_SIZE).map(([k, v]) => opt(k, tr(v))).join('')}</select>`)}${field('نسبة المحتوى المحلي % (إن وُجدت شهادة)', inp('lc_pct', '', 'type="number" min="0" max="100" step="0.01"'))}
      ${field('النشاط والمنتجات والخدمات', '<textarea name="activity" rows="3" maxlength="500"></textarea>', 'wide')}</div>
      <h3>${esc(tr('المستندات (PDF أو صورة، حتى 3 ميجابايت لكل ملف)'))}</h3><div class="tw"><table class="lines"><tbody>${kinds.map(k => `<tr><td>${esc(tr(SUP_DOCS[k]))}${need.includes(k) ? ' <b class="bad">*</b>' : ''}</td><td><input type="file" data-dk="${k}" accept=".pdf,image/*" aria-label="${esc(tr(SUP_DOCS[k]))}"></td>
        <td><input data-dn="${k}" placeholder="${esc(tr('الرقم'))}" maxlength="60" style="width:120px" aria-label="${esc(tr('الرقم'))}"></td><td><input type="date" data-de="${k}" aria-label="${esc(tr('تاريخ الانتهاء'))}"></td></tr>`).join('')}</tbody></table></div>
      <p class="small muted">${esc(tr('تُستخدم بياناتكم لتقييم التعامل معكم فقط، وتبقى لدى المنشأة.'))}</p><div id="sre"></div><button class="btn pri" id="srs">${esc(tr('إرسال طلب التسجيل'))}</button></form></div>
    <p class="small muted" style="text-align:center">${esc(tr('نظام وعد'))}</p>`;
  $('#plg').onclick = () => { setLang(LANG === 'en' ? 'ar' : 'en'); supRegView(token); };
  $('[name=country]').onchange = e => { $('#srcw').hidden = e.target.value === 'SA'; };
  $('#sri').oninput = e => { const v = e.target.value.replace(/\s/g, ''); $('#srik').textContent = v.length >= 15 ? (supIbanOk(v) ? '✓' : tr('الآيبان غير صحيح (تحقق من الأرقام)')) : ''; };
  $('#srf').onsubmit = async e => { e.preventDefault(); const f = formData(e.target);
    try { await busy($('#srs'), async () => {
      const files = []; for (const k of kinds) { const el = $(`[data-dk="${k}"]`), fl = el.files[0]; if (!fl) continue; const a = await readAttachment(fl); files.push({ kind: k, name: a.name, mime: a.mime, data: a.data, no: $(`[data-dn="${k}"]`).value || null, expiry: $(`[data-de="${k}"]`).value || null }); }
      const no = await db.rpc('supplier_reg_submit', { p_token: token, p_doc: { name: f.name, name_en: f.name_en, country: f.country === 'SA' ? 'SA' : (f.cc || '').toUpperCase(), cr_no: f.cr_no, vat_no: blank(f.vat_no), city: f.city, address: f.address, contact: f.contact,
        phone: f.phone, email: f.email, iban: blank((f.iban || '').replace(/\s/g, '').toUpperCase()), bank: f.bank, size_class: blank(f.size_class), lc_pct: blank(f.lc_pct), activity: f.activity, files } });
      $('.portal').innerHTML = pxPortalHead(o, tr('تسجيل مورد جديد')) + `<div class="card"><h2>${esc(tr('وصل طلبكم'))}</h2><p>${esc(tr('رقم طلبكم'))} <b class="num">${esc(no)}</b>. ${esc(tr('يراجع فريق المشتريات بياناتكم ومستنداتكم، ويصلكم القرار على بريدكم.'))}</p></div>`; }); }
    catch (er) { showErr($('#sre'), er); } };
}
async function supPortalView(token) {
  document.title = tr('بوابة المورد') + ' · ' + tr('وعد');
  $('#app').innerHTML = `<div class="portal"><div class="muted">${esc(tr('جاري التحميل…'))}</div></div>`;
  let o = null; try { o = await db.rpc('supplier_portal_view', { p_token: token }); } catch (e) { o = null; }
  const box = $('.portal');
  if (!o) { box.innerHTML = `<div class="card"><h2>${esc(tr('الرابط غير صالح'))}</h2></div>`; return; }
  const s = o.supplier, act = (a, d) => db.rpc('supplier_portal_act', { p_token: token, p_action: a, p_doc: d });
  box.innerHTML = pxPortalHead(o, tr('بوابة المورد') + ' · ' + s.name) + `
    <div class="card"><h2>${esc(tr('بياناتنا لديكم'))}</h2><dl class="kv"><dt>${esc(tr('السجل التجاري'))}</dt><dd class="num">${esc(s.cr || '—')}</dd><dt>${esc(tr('الرقم الضريبي'))}</dt><dd class="num">${esc(s.vat || '—')}</dd>
      <dt>${esc(tr('الحساب البنكي'))}</dt><dd><span class="num" dir="ltr">${esc(s.iban || '—')}</span>${s.bank ? ' · ' + esc(s.bank) : ''}${o.iban_pending ? ` <span class="badge wait">${esc(tr('طلب التغيير إلى'))} <span dir="ltr">${esc(o.iban_pending.new || '')}</span> ${esc(tr('بانتظار اعتماد المنشأة'))}</span>` : ''}</dd></dl>
      <button class="btn sm" id="spib">${esc(tr('طلب تغيير الحساب البنكي'))}</button></div>
    <div class="card"><h2>${esc(tr('أوامر الشراء المفتوحة'))}</h2>${o.orders.length ? o.orders.map(x => `<div class="card" style="box-shadow:none;border:1px solid var(--line)"><div class="row" style="justify-content:space-between;flex-wrap:wrap"><b class="num">${esc(x.no)}</b><span>${fdate(x.date)} · ${curAmt(x.total, x.currency)}${x.revision ? ' · ' + esc(tr('الإصدار')) + ' ' + x.revision : ''}</span></div>
        <form data-po="${x.id}"><div class="tw"><table class="lines"><thead><tr><th>${esc(tr('البند'))}</th><th>${esc(tr('الكمية'))}</th><th>${esc(tr('المستلم'))}</th><th>${esc(tr('موعد التوريد'))}</th></tr></thead><tbody>${x.lines.map(l => `<tr><td>${esc(uT(l.desc) || '')}</td><td class="num">${qtyTxt(l.qty)}</td><td class="num">${qtyTxt(l.received)}</td>
          <td><input type="date" name="d_${l.id}" value="${esc(l.promised || x.expected || '')}" aria-label="${esc(tr('موعد التوريد'))}"></td></tr>`).join('')}</tbody></table></div>
        <div class="row" style="gap:8px;flex-wrap:wrap;align-items:end">${field('رقم تأكيدكم (اختياري)', inp('ref', x.ref || '', 'maxlength="120"'))}<button class="btn sm pri">${esc(tr(x.confirmed ? 'تحديث التأكيد' : 'تأكيد الأمر والمواعيد'))}</button>${x.confirmed ? `<span class="badge ok">${esc(tr('مؤكد'))} ${fdate(x.confirmed)}</span>` : ''}</div></form></div>`).join('') : `<p class="muted">${esc(tr('لا توجد أوامر مفتوحة'))}</p>`}</div>
    <div class="card"><h2>${esc(tr('مستنداتنا وشهاداتنا'))}</h2>${o.docs.length ? `<ul>${o.docs.map(d => `<li>${esc(tr(SUP_DOCS[d.kind] || d.kind))}${d.no ? ' <span class="num">' + esc(d.no) + '</span>' : ''}${d.expiry ? ' · ' + esc(tr('ينتهي')) + ' ' + fdate(d.expiry) : ''}</li>`).join('')}</ul>` : `<p class="muted">${esc(tr('لا توجد مستندات'))}</p>`}
      <form id="spdf"><div class="fg">${field('النوع', `<select name="kind">${Object.entries(SUP_DOCS).filter(([k]) => !['tender', 'iban'].includes(k)).map(([k, v]) => opt(k, tr(v))).join('')}</select>`)}${field('الرقم', inp('no', '', 'maxlength="60"'))}${field('تاريخ الانتهاء', '<input type="date" name="expiry">')}
        <div class="wide"><input type="file" id="spdff" accept=".pdf,image/*" aria-label="${esc(tr('الملف'))}"></div></div><div id="spde"></div><button class="btn sm pri" id="spds">${esc(tr('رفع المستند'))}</button></form></div>
    <p class="small muted" style="text-align:center">${esc(tr('هذه الصفحة خاصة بكم؛ لا تشاركوا رابطها.'))} · ${esc(tr('نظام وعد'))}</p>`;
  $('#plg').onclick = () => { setLang(LANG === 'en' ? 'ar' : 'en'); supPortalView(token); };
  $$('form[data-po]').forEach(f => f.onsubmit = async e => { e.preventDefault(); const v = formData(f), x = o.orders.find(y => y.id === f.dataset.po);
    try { await busy($('button', f), () => act('confirm', { order: x.id, ref: v.ref || null, lines: x.lines.map(l => ({ line: l.id, promised: v['d_' + l.id] || null })) })); toast(tr('شكرا لكم، وصل التأكيد')); supPortalView(token); } catch (er) { toast(er.message); } });
  $('#spdf').onsubmit = async e => { e.preventDefault(); const v = formData(e.target), fl = $('#spdff').files[0];
    try { if (!fl) throw new Error(tr('أرفق الملف')); await busy($('#spds'), async () => { const a = await readAttachment(fl); await act('doc', { kind: v.kind, no: v.no || null, expiry: v.expiry || null, name: a.name, mime: a.mime, data: a.data }); }); toast(tr('وصل المستند')); supPortalView(token); } catch (er) { showErr($('#spde'), er); } };
  $('#spib').onclick = () => { const d = modal(tr('طلب تغيير الحساب البنكي'), `<div class="fg">${field('الآيبان الجديد', inp('iban', '', 'dir="ltr" maxlength="34" required'))}${field('البنك', inp('bank', ''))}${field('سبب التغيير', inp('reason', '', 'required'), 'wide')}
      <div class="wide"><label>${esc(tr('شهادة الآيبان أو خطاب البنك باسم المنشأة'))}</label><input type="file" id="spibf" accept=".pdf,image/*"></div></div>
    <p class="small muted">${esc(tr('لا يسري التغيير حتى تتحقق منه المنشأة وتعتمده، ويبقى الحساب الحالي معتمدا حتى ذلك الحين.'))}</p>`, {
    ok: 'إرسال', onOk: async f => { const v = (f.iban || '').replace(/\s/g, '').toUpperCase(); if (!supIbanOk(v)) throw new Error(tr('الآيبان غير صحيح (تحقق من الأرقام)'));
      const fl = $('#spibf', d).files[0]; if (!fl) throw new Error(tr('أرفق شهادة الآيبان أو خطاب البنك باسم المنشأة')); const a = await readAttachment(fl);
      await act('iban', { iban: v, bank: f.bank || null, reason: f.reason, file: { name: a.name, mime: a.mime, data: a.data } }); toast(tr('وصل طلبكم، ويُعتمد بعد التحقق')); setTimeout(() => supPortalView(token), 300); } }); };
}

/* ---------- the bell ---------- */
async function purchNotifs(add, safe) {
  if (!modOn('purch')) return;
  const a = await safe(db.rpc('purch_alerts', { p_company: S.cid })); if (!a) return;
  S.tenderN = a.tender || 0;
  if (a.iban) add(a.iban + ' ' + tr('تغييرات حساب بنكي لموردين بانتظار الاعتماد'), '#/supqual/iban', { hot: 1 });
  if (a.apps) add(a.apps + ' ' + tr('طلبات تسجيل موردين بانتظار المراجعة'), '#/supqual/apps', { hot: 1 });
  if (a.docs) add(a.docs + ' ' + tr('مستندات موردين تنتهي أو انتهت'), '#/supqual/docs');
  if (a.pa) add(a.pa + ' ' + tr('اتفاقيات إطارية قاربت حدها أو نهايتها'), '#/pagreements');
  if (a.late) add(a.late + ' ' + tr('بنود توريد متأخرة عن موعدها'), '#/expedite', { hot: 1 });
  if (a.tender) add(a.tender + ' ' + tr('مناقصات بانتظار تقييمك الفني'), '#/committee', { hot: 1 });
  if (a.steps) { NAVC.pappr = a.steps; add(a.steps + ' ' + tr('مستندات شراء بانتظار اعتمادك'), '#/purchappr', { hot: 1 }); }
}

/* ---------- «زائدة» 2026-12-22: one supplier file ---------- */
// The supplier's four records (qualification and status, the scorecard, the governance risk assessment, the IT vendor record) as tabs
// on the supplier's card (and from its file on the statement page); each tab shows what is on file and opens its full screen. Nothing moves: the screens stay and keep their data.
const SUPR_ST = { pending: ['بانتظار التأهيل', 'wait'], approved: ['معتمد', 'ok'], suspended: ['موقوف', 'wait'], blocked: ['محظور', 'bad'] };
async function supRecords(p) {
  const nil = () => null, yr = new Date(Date.now() - 365 * 864e5).toISOString().slice(0, 10), pc = v => v == null ? '—' : `<span class="num">${v}%</span>`;
  const [sc, files, vr, iv] = await Promise.all([can('purch') ? db.rpc('supplier_scores', { p_company: S.cid, p_from: yr, p_to: today() }).then(r => (r || []).find(x => x.party === p.id)).catch(nil) : null,
    db.get('supplier_files', { party_id: 'eq.' + p.id, select: 'kind,doc_no,expiry', order: 'expiry.asc.nullslast' }).catch(() => []),
    db.get('vendor_risk', { party_id: 'eq.' + p.id, select: 'tier,status,score,next_review' }).then(r => r[0]).catch(nil),
    db.get('it_vendors', { party_id: 'eq.' + p.id, select: 'name,category,sla_response_hours,active' }).catch(() => [])]);
  const st = SUPR_ST[p.sup_status || 'approved'] || SUPR_ST.approved, ended = files.filter(f => f.expiry && f.expiry <= today()).length;
  const row = (l, v) => `<div class="row small" style="justify-content:space-between;border-bottom:1px solid var(--line);padding:5px 0"><span class="muted">${esc(tr(l))}</span><b>${v}</b></div>`;
  const T = [['qual', 'التأهيل والحالة', `${row('الحالة', `<span class="badge ${st[1]}">${esc(tr(st[0]))}</span>`)}${p.sup_status_reason ? row('السبب', esc(p.sup_status_reason)) : ''}${row('المستندات', `<span class="num">${files.length}</span>`)}
      ${ended ? row('منتهية', `<span class="num bad">${ended}</span>`) : ''}<p><a class="btn sm" href="#/supqual">${esc(tr('تأهيل الموردين'))}</a></p>`],
    ['score', 'التقييم', sc ? `${row('أوامر الشراء خلال سنة', `<span class="num">${sc.pos}</span>`)}${row('في الموعد', pc(sc.on_time))}${row('الجودة', pc(sc.quality))}${row('الدرجة', sc.score == null ? '—' : `<span class="num">${sc.score}</span>`)}<p><a class="btn sm" href="#/supscore">${esc(tr('تقييم الموردين'))}</a></p>`
      : `<p class="muted small">${esc(tr('لا توجد أوامر شراء خلال سنة.'))}</p>`],
    ['risk', 'المخاطر', vr ? `${row('الأهمية', esc(tr({ critical: 'حرج', high: 'عالٍ', medium: 'متوسط', low: 'منخفض' }[vr.tier] || vr.tier)))}${row('نتيجة التقييم', esc(tr({ pending: 'لم يُقيّم', approved: 'مقبول', conditional: 'مقبول بشروط', rejected: 'مرفوض' }[vr.status] || vr.status)))}${vr.score != null ? row('الدرجة', `<span class="num">${vr.score}</span>`) : ''}${vr.next_review ? row('المراجعة القادمة', `<span class="num">${fdate(vr.next_review)}</span>`) : ''}<p><a class="btn sm" href="#/grc">${esc(tr('الحوكمة والمخاطر'))}</a></p>`
      : `<p class="muted small">${esc(tr('لا يوجد تقييم مخاطر لهذا المورد، أو ليس لك الاطلاع عليه.'))}</p>`],
    ['it', 'التقنية', iv.length ? iv.map(v => row(v.name, esc(tr(v.active ? 'نشط' : 'موقوف')) + (v.sla_response_hours ? ` · <span class="num">${+v.sla_response_hours}</span> ${esc(tr('ساعة'))}` : ''))).join('') + `<p><a class="btn sm" href="#/it">${esc(tr('التقنية'))}</a></p>`
      : `<p class="muted small">${esc(tr('ليس مسجلا موردا للتقنية، أو ليس لك الاطلاع عليه.'))}</p>`]];
  const d = modal(tr('سجلات المورد') + ' · ' + uN(p.name), `<nav class="tabs" style="margin-bottom:10px;flex-wrap:wrap">${T.map(([k, t], i) => `<a href="#" data-sft="${k}" class="${i ? '' : 'on'}">${esc(tr(t))}</a>`).join('')}</nav>${T.map(([k, , h], i) => `<div data-sfb="${k}" ${i ? 'hidden' : ''}>${h}</div>`).join('')}`, { ok: null, wide: true });
  $$('[data-sft]', d).forEach(a => a.onclick = e => { e.preventDefault(); $$('[data-sft]', d).forEach(x => x.classList.toggle('on', x === a)); $$('[data-sfb]', d).forEach(x => x.hidden = x.dataset.sfb !== a.dataset.sft); });
  $$('[data-sfb] a', d).forEach(a => a.addEventListener('click', () => d.close()));
}
