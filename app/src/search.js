'use strict';
/* ===== البحث الشامل (Ctrl/⌘+K or the top-bar button): pages, employees, customers/suppliers, invoices, items, opportunities ===== */
// 0371: what the services keep: customer tickets, repairs, IT tickets and devices, legal cases, projects (quick_find_more reads as the person
// himself, so each table's own rules decide what he finds)
const QF_MORE = { ticket: ['تذاكر الدعم والصيانة', x => '#/tickets/' + x.id], rma: ['الإرجاع والإصلاح', x => '#/rma?id=' + x.id], it: ['طلبات الدعم التقني', x => (x.desk ? '#/it?id=' : '#/myit?id=') + x.id],
  device: ['الأجهزة', x => '#/it?t=assets&id=' + x.id], case: ['القضايا', x => '#/legal?t=cases&id=' + x.id], project: ['المشاريع', x => '#/projects/' + x.id], corr: ['المراسلات الصادرة والواردة', x => '#/corr?q=' + encodeURIComponent(x.no || x.t)], agr: ['العقود والاتفاقيات', x => '#/agreements?s=all&q=' + encodeURIComponent(x.no)], meet: ['اجتماعات المجلس', x => '#/gov?t=meeting&id=' + x.id] };
async function moreFinds(v) {
  const r = DEMO ? null : await db.rpc('quick_find_more', { p_company: S.cid, p_q: v }).catch(() => null); if (!r) return [];
  return Object.entries(QF_MORE).flatMap(([k, [g, h]]) => (r[k] || []).map(x => ({ g, t: x.t || x.no, s: x.no, h: h(x) })).filter(x => mayOpen(x.h)));
}
// 0389: the documents by number or by the party's or the person's name; ?find= puts the words in the search box of the list that opens (listfind.js)
const qfTo = (h, v) => h + (h.includes('?') ? '&' : '?') + 'find=' + encodeURIComponent(v);
const QF_DOCS = { so: [x => x.kind === 'quote' ? 'عروض الأسعار' : 'أوامر البيع', x => (x.kind === 'quote' ? '#/quotes/' : '#/orders/') + x.id], dn: ['إشعارات التسليم', x => '#/deliveries/' + x.id], po: ['أوامر الشراء', x => '#/porders/' + x.id], gr: ['استلام البضاعة', x => '#/receipts/' + x.id],
  pay: ['سندات القبض والصرف', x => qfTo('#/payments', x.no)], chq: ['الشيكات', x => qfTo('#/cheques?v=all', x.no)], je: ['القيود اليومية', x => '#/journal?no=' + encodeURIComponent(x.no)], cand: ['المرشحون', x => x.opening_id ? qfTo('#/recruit/' + x.opening_id, x.full_name) : '#/recruit'], asset: ['الأصول الثابتة', x => qfTo('#/assets', x.code)],
  req: ['الطلبات', x => x.emp === S.emp ? '#/requests' : x.status === 'pending' ? qfTo(has('owner', 'admin', 'hr') ? '#/approvals?t=all' : '#/approvals', uT(x.name)) : '#/docs/' + x.emp] };
async function docFinds(v) {
  const r = DEMO ? null : await db.rpc('quick_find_docs', { p_company: S.cid, p_q: v }).catch(() => null); if (!r) return [];
  return Object.entries(QF_DOCS).flatMap(([k, [g, h]]) => (r[k] || []).map(x => ({ g: typeof g === 'function' ? g(x) : g, t: x.name ? uT(x.name) : x.full_name ? uT(x.full_name) : x.no || x.code, s: [k === 'req' ? tr(KIND[x.kind] || '') : k === 'asset' ? uT(x.name) : x.cheque_no, x.memo && uT(x.memo), x.date, x.total != null ? money(x.total) : x.amount != null ? money(x.amount) : ''].filter(Boolean).join(' · '), h: h(x) })).filter(x => mayOpen(x.h)));
}
// the parts of the company's settings, by the words written in them (settings2.js SET_TABS holds the tabs)
const SET_FIND = [['co', 'بيانات المنشأة والشعار'], ['sec', 'الأمان والدخول'], ['docs', 'الرسائل والطباعة'], ['int', 'الربط والفوترة الإلكترونية'], ['sub', 'الاشتراك'], ['data', 'البيانات والتصدير'], ['grp', 'المجموعة والقائمة']];   // their search words: words.js SET_WORDS
const setFinds = v => mayOpen('#/settings') && navItems().some(i => i.h === '#/settings') ? SET_FIND.filter(([k, t]) => arHit(tr(t) + ' ' + t + ' ' + SET_WORDS[k] + ' ' + tr('إعدادات المنشأة'), v)).slice(0, 4).map(([k, t]) => ({ g: 'الإعدادات', t: tr(t), h: '#/settings?tab=' + k })) : [];
const pageWord = (h, v) => { const k = arKey(v); return k.length > 2 && arKey(PAGE_WORDS[h] || '').split(' ').some(w => w.startsWith(k)); };   // 0376: the same word with or without its hamza finds the same pages
function searchOpen() {
  const d = modal(tr('بحث'), `<input id="gsq" type="search" autocomplete="off" aria-label="${esc(tr('بحث'))}" placeholder="${esc(tr('ابحث: موظف، عميل، رقم فاتورة أو تذكرة، صنف، مشروع، صفحة…'))}">
    <div id="gsr" class="gsr" role="listbox"></div><p class="small muted" style="margin:8px 0 0">${esc(tr('اختصار: Ctrl+K أو ⌘K · الأسهم للتنقل · Enter للفتح'))}</p>`, { wide: true });
  const q = $('#gsq', d), out = $('#gsr', d); let t = 0, sel = 0, hits = [], turn = 0;
  const run = async () => {
    const v = q.value.trim(); if (v.length < 2) { out.innerHTML = ''; hits = []; return; }
    const pages = navItems().filter(i => i.h && (arHit(tr(i.t) + ' ' + i.t, v) || pageWord(i.h, v.toLowerCase()))).slice(0, 5).map(i => ({ g: 'صفحات', t: tr(i.t), h: i.h }));
    const mine = ++turn, r = await (DEMO ? demoFind(v) : db.rpc('quick_find', { p_company: S.cid, p_q: v })).catch(() => ({})); if (mine !== turn) return;   // an older answer never covers a newer search
    const doc = (t, h) => x => ({ g: t, t: x.no, s: x.date + ' · ' + money(x.total), h: h + x.id });
    const parts = [isHR() ? (r.emp || []).map(e => ({ g: 'الموظفون', t: e.full_name, s: e.emp_no, h: '#/docs/' + e.id })) : [],
      can('sales') || can('purch') ? (r.party || []).map(p => ({ g: 'العملاء والموردون', t: p.name, s: tr(p.kind === 'customer' ? 'عميل' : 'مورد'), h: '#/statement/' + p.id })) : [],
      can('sales') ? (r.inv || []).map(doc('فواتير المبيعات', '#/sales/')) : [], can('purch') ? (r.bill || []).map(doc('فواتير المشتريات', '#/purchases/')) : [],
      isFin() ? (r.item || []).map(x => ({ g: 'الأصناف', t: x.name, s: x.code, h: '#/items?q=' + encodeURIComponent(x.code) })) : [], can('sales') || can('mkt') ? (r.lead || []).map(x => ({ g: 'الفرص', t: x.title, s: x.no, h: '#/crm/' + x.id })) : []];
    const [docs, more] = await Promise.all([docFinds(v), moreFinds(v)]); if (q.value.trim() !== v) return;
    hits = pages.concat(setFinds(v), ...parts, docs, more); sel = 0; draw();
  };
  const draw = () => { let last = '';
    out.innerHTML = hits.length ? hits.map((h, i) => (h.g !== last ? `<div class="gsg">${esc(tr((last = h.g)))}</div>` : '') + `<a class="gsi${i === sel ? ' on' : ''}" href="${esc(h.h)}" data-i="${i}" role="option"><b>${esc(h.t)}</b>${h.s ? ` <span class="small muted num">${esc(h.s)}</span>` : ''}</a>`).join('')
      : `<div class="muted small" style="padding:10px">${esc(tr('لا توجد نتائج'))}</div>`;
    $$('.gsi', out).forEach(a => a.onclick = () => d.close()); };
  q.oninput = () => { clearTimeout(t); t = setTimeout(() => { t = 0; run(); }, 250); };
  q.onkeydown = async ev => { if (ev.key === 'Escape') { ev.preventDefault(); d.close(); return; }   // a search box empties itself first: one press closes
    if (ev.key === 'Enter' && (t || !hits.length)) { ev.preventDefault(); clearTimeout(t); t = 0; await run(); if (hits.length) { location.hash = hits[0].h; d.close(); } return; }
    if (!hits.length) return;
    if (ev.key === 'ArrowDown' || ev.key === 'ArrowUp') { ev.preventDefault(); sel = (sel + (ev.key === 'ArrowDown' ? 1 : hits.length - 1)) % hits.length; draw(); }
    if (ev.key === 'Enter') { ev.preventDefault(); location.hash = hits[sel].h; d.close(); } };
  setTimeout(() => q.focus(), 30);
}
// the public demo has no server: the same search over the rows it carries
async function demoFind(v) {
  const g = (t, f, n) => db.get(t, { company_id: 'eq.' + S.cid }).then(r => r.filter(x => arHit(f(x), v)).slice(0, n)).catch(() => []);
  const [emp, party, inv, bill, item, lead] = await Promise.all([g('employees', e => [e.full_name, e.full_name_en, e.emp_no], 6), g('parties', p => [p.name, p.name_en, p.vat_no, p.phone], 6), g('sales_invoices', x => x.no, 5), g('purchase_bills', x => [x.no, x.supplier_ref], 5), g('items', x => [x.name, x.name_en, x.code, x.barcode], 5), g('crm_leads', x => [x.title, x.prospect, x.no], 5)]);
  return { emp, party, inv, bill, item, lead };
}
document.addEventListener('keydown', ev => { if ((ev.ctrlKey || ev.metaKey) && ev.key.toLowerCase() === 'k' && S.session && S.cid && !ADMIN) { ev.preventDefault(); searchOpen(); } });

/* ===== «إرسال للطرف الآخر»: a document (invoice, quote, order, purchase order, statement, progress bill, letter) by WhatsApp or
   e-mail in the company's own template (0303 msg_templates), with a PDF file made on the device (shared from the phone's share
   sheet where possible) or a private link that expires (0303 doc_shares). Nothing is sent automatically: the user presses send. ===== */
// 0358: which of an employee's (or a candidate's) phone and e-mail must not be used yet: changed by someone from whom pay is hidden and not confirmed, or not what the file says now
async function contactHeld(id, phone, email) { return DEMO || !id || !(phone || email) ? {} : await db.rpc('contact_check', { p_company: S.cid, p_emp: id, p_phone: phone || null, p_email: email || null }) || {}; }
const heldNote = h => !(h.phone || h.email) ? '' : `<div class="note warn small" data-held style="margin:10px 0 0">${esc(tr(h.phone && h.email ? 'الجوال والبريد غير مؤكدين أو يختلفان عن ملف الموظف، فلم نضعهما هنا.' : h.phone ? 'رقم الجوال غير مؤكد أو يختلف عن ملف الموظف، فلم نضعه هنا.' : 'البريد غير مؤكد أو يختلف عن ملف الموظف، فلم نضعه هنا.'))} ${esc(tr('تأكد من صاحبه قبل الإرسال.'))} <a href="#/mailholds">${esc(tr('ما ينتظر التأكيد'))}</a></div>`;
async function sendDocDialog({ title, no, party, total, rem, due, printBtn, kind }) {
  let held = {}; if (party.emp) { try { const n = party.now || {}; held = await contactHeld(party.emp, party.phone || n.phone, party.email || n.email);   // a letter keeps no number: the note then speaks of the one in the file
    } catch (e) { toast(e.message); return; }
    party = { ...party, phone: held.phone ? '' : party.phone, email: held.email ? '' : party.email }; }
  // a print button inside the dialog this one replaces: take its sheet first (the dialog's content is gone afterwards)
  const pre = printBtn && printBtn.closest && printBtn.closest('#dlg') && typeof docCapture === 'function' ? await docCapture(printBtn).catch(() => null) : null;
  const getNode = () => pre ? Promise.resolve(pre.cloneNode(true)) : docCapture(printBtn);
  const co = (S.company || {}).name || '', type = kind || 'invoice', tpl = typeof msgTemplate === 'function' ? await msgTemplate(type).catch(() => null) : null;
  const facts = { name: party.name || '', no: no || '', amount: total != null ? money(total) : '', remaining: rem != null && rem > 0.001 && rem !== total ? money(rem) : '', due: due || '', company: co, title: title || '', link: '' };
  const deflt = `${tr('السادة')} ${party.name}${tr('،')}\n${tr('تحية طيبة،')}\n${title} ${tr('رقم')} ${no}${total != null ? ` ${tr('بمبلغ')} ${money(total)}` : ''}${facts.remaining ? ` (${tr('المتبقي')} ${facts.remaining})` : ''}${due ? `${tr('، تاريخ الاستحقاق')} ${due}` : ''}.\n{link}\n${co}`;
  const body = () => sarWords(msgFill(tpl ? tpl.body : deflt, facts)), subj = () => tpl && tpl.subject ? msgFill(tpl.subject, facts) : title + ' ' + no + ' · ' + co;
  const mail = () => party.email ? `mailto:${encodeURIComponent(party.email)}?subject=${encodeURIComponent(subj())}&body=${encodeURIComponent($('#sdm', d).value)}` : '';
  const d = modal(tr('إرسال للطرف الآخر') + ' · ' + no, `<p class="small muted" style="margin-top:0">${esc(tr('واتساب والبريد لا يحملان مرفقا من المتصفح: أرسل رابطا آمنا ينتهي بعد مدة، أو أنشئ ملف PDF وشاركه من جوالك.'))}</p>
    <textarea id="sdm" rows="7" data-nt>${esc(body())}</textarea>
    <div class="row" style="gap:8px;margin-top:10px;flex-wrap:wrap;align-items:center">
      <button type="button" class="btn" id="sdl">${esc(tr('إضافة رابط آمن'))}</button><select id="sdd" style="width:auto" aria-label="${esc(tr('مدة الرابط'))}">${[3, 7, 14, 30].map(n => opt(n, n + ' ' + tr('يوم'), 7)).join('')}</select>
      <button type="button" class="btn" id="sdf">${esc(tr('ملف PDF'))}</button><button type="button" class="btn" id="sdp">${esc(tr('طباعة'))}</button></div>
    <div class="row" style="gap:8px;margin-top:10px;flex-wrap:wrap">
      <a class="btn wa" id="sdw" target="_blank" rel="noopener" href="#">${esc(tr('واتساب'))}${party.phone ? '' : ' (' + esc(tr('اختر المحادثة')) + ')'}</a>
      ${party.email ? `<a class="btn" id="sdmail" href="#">${esc(tr('البريد الإلكتروني'))}</a>` : `<span class="small muted">${esc(tr(held.email ? 'البريد ينتظر التأكيد' : 'لا يوجد بريد إلكتروني مسجّل'))}</span>`}</div>${heldNote(held)}
    ${tpl ? '' : `<p class="small muted">${esc(tr('تعدّل نص الرسالة لكل نوع مستند ولغة من «إعدادات المنشأة» ← «الرسائل والطباعة».'))}</p>`}`, {});
  const upd = () => { $('#sdw', d).href = waUrl(party.phone, $('#sdm', d).value); if ($('#sdmail', d)) $('#sdmail', d).href = mail(); };
  $('#sdm', d).oninput = upd; upd();
  $('#sdp', d).onclick = () => { d.close(); setTimeout(() => pre ? printWith(pre.cloneNode(true), '@page{size:A4 portrait;margin:12mm}') : printBtn && printBtn.click(), 80); };
  $('#sdl', d).onclick = ev => busy(ev.target, async () => { try {
    const node = await getNode(), r = await docShareCreate(node, type, title + ' ' + no, +$('#sdd', d).value);
    facts.link = tr('رابط المستند') + ': ' + r.url; const ta = $('#sdm', d);
    const pre = ta.value.replace(/\n?.*https?:\/\/\S+#\/s\/[0-9a-f-]{36}.*$/m, '').trim(); ta.value = pre + '\n' + facts.link;
    upd(); toast(tr('أُضيف رابط آمن ينتهي بعد') + ' ' + $('#sdd', d).value + ' ' + tr('يوم'));
  } catch (e) { toast(e.message); } });
  $('#sdf', d).onclick = ev => busy(ev.target, async () => { try {
    const node = await getNode(), b = await pdfBlob(node, title + ' ' + no), fname = (title + ' ' + no).replace(/[\\/:*?"<>|]/g, ' ') + '.pdf';
    const file = typeof File === 'function' ? new File([b], fname, { type: 'application/pdf' }) : null;
    if (file && navigator.canShare && navigator.canShare({ files: [file] })) await navigator.share({ files: [file], text: $('#sdm', d).value }).catch(() => {});
    else anSave(b, fname);
  } catch (e) { toast(e.message && /طويل/.test(e.message) ? e.message : tr('تعذر إنشاء PDF في هذا المتصفح، استخدم «طباعة» ثم «حفظ بصيغة PDF»')); } });
}
