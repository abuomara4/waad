'use strict';
/* ===== 0360: the parts of the consumer and trader rules that live inside other pages — the customer's kind (party form), an item's facts for the
   consumer (item form), the seller's contact on the invoice and the till receipt, the estimate and the warranty on a repair order, the customer's answer
   on his private link, the authority notice on a recall, and the bell. The screen is consumer60.js (#/consumer), the periods are in consumer60pure.js. ===== */
const CP_EX = { done_service: 'خدمة اكتمل تنفيذها بموافقة العميل', custom: 'صُنع بمواصفات طلبها العميل أو ذو طابع شخصي', press: 'صحف ومجلات وكتب', digital: 'محتوى رقمي', opened_media: 'تسجيلات أو برامج مغلقة فُتحت بعد التسليم', dated_service: 'سكن أو تموين أو ترفيه بموعد محدد',
  perishable: 'منتج معرض للتلف خلال مدة الفسخ', health: 'لا يُعاد بيعه لأسباب صحية', mixed: 'عناصر دُمجت ولا تعود لأصلها', ecl_travel: 'حجز فندق أو سفر أو نقل أو تأجير مركبة', auction: 'بيع في مزاد علني', volatile: 'سعره متقلب كالذهب والفضة' };
const CP_HOW = { person: 'حضوريا', phone: 'هاتفيا', whatsapp: 'واتساب', email: 'البريد الإلكتروني', signed: 'توقيع على التقدير', portal: 'من رابط العميل', letter: 'خطاب', form: 'نموذج المنشأة', hand: 'تسليم باليد' };
let CPS = { cid: null, row: {} };
// the company's settings, once per company
async function cpLoad(again) {
  if (!S.cid || (CPS.cid === S.cid && !again)) return CPS.row;
  const c = S.cid, r = await db.get('consumer_settings', { company_id: 'eq.' + c }).catch(() => null);
  if (r) CPS = { cid: c, row: r[0] || {} }; return r ? CPS.row : {};
}
const cpOn = (law, day) => CP6.on(law, day, (CPS.cid === S.cid ? CPS.row : {})[law + '_early']);
// the seller's contact for the invoice and the receipt (CPL art. 15/1-b): the shop's contact, else the company's
const cpContact = () => { const s = (cache.salesset && cache.salesset.cid === S.cid && cache.salesset) || {}, c = S.company || {}; return { phone: s.shop_contact_phone || c.phone || '', email: s.shop_contact_email || c.email || '' }; };
const cpWarrantyNote = (party, day) => { const t = CPS.cid === S.cid && CPS.row.warranty_text; return t && CP6.buyer(party) === 'consumer' && cpOn('cpl', day) ? t : ''; };

/* ---------- the customer's kind ---------- */
const cpBuyerField = p => field('صفة العميل', `<select name="buyer_type"><option value="">${esc(tr('غير محددة'))}</option>${opt('consumer', tr('مستهلك (يشتري لغير نشاطه)'), (p && p.buyer_type) || '')}${opt('business', tr('تاجر (يشتري لنشاطه أو لإعادة البيع)'), (p && p.buyer_type) || '')}</select>`
  + `<div class="small muted">${esc(tr(p && !p.buyer_type && p.vat_no ? 'له رقم ضريبي فيُعامل كتاجر ما لم تحدد غير ذلك.' : 'إن لم تحددها: من له رقم ضريبي يُعامل كتاجر، وغيره كمستهلك.'))}</div>`, 'wide');

/* ---------- an item's facts for the consumer ---------- */
async function cpItemDlg(it) {
  await cpLoad(); const [x] = await db.get('item_consumer', { item_id: 'eq.' + it.id }), v = x || {}, cpl = cpOn('cpl', today()), keys = CP6.EX_CPL.concat(cpl ? [] : CP6.EX_ECL).filter(k => cpl || k !== 'done_service');
  modal(tr('بيانات المستهلك') + ' · ' + it.name, `<div class="fg">${it.type === 'stock' ? field('بلد المنشأ', inp('origin', v.origin || '', 'maxlength="60"')) : ''}${field('العلامة التجارية', inp('brand', v.brand || '', 'maxlength="80"'))}
      ${field('حق الفسخ خلال 7 أيام في البيع عن بعد', `<select name="no_rescind"><option value="">${esc(tr('ينطبق'))}</option>${keys.concat(v.no_rescind && !keys.includes(v.no_rescind) ? [v.no_rescind] : []).map(k => opt(k, tr('لا ينطبق') + ': ' + tr(CP_EX[k]), v.no_rescind || '')).join('')}</select>`, 'wide')}
      ${field('الضمان النظامي', `<select name="no_warranty"><option value="">${esc(tr('ينطبق'))}</option>${[['court_sale', 'لا ينطبق: بيع بالتنفيذ الجبري'], ['used_auction', 'لا ينطبق: مستعمل بيع بمزاد علني'], ['live_animal', 'لا ينطبق: حيوان حي']].map(([k, t]) => opt(k, tr(t), v.no_warranty || '')).join('')}</select>`, 'wide')}
      ${it.type === 'stock' ? `<label class="row small wide" style="gap:6px"><input type="checkbox" name="used_year" style="width:auto"${v.used_year ? ' checked' : ''}> ${esc(tr('منتج مستعمل، واتُّفق مع المشتري على ضمان نظامي مدته سنة بدل سنتين'))}</label>` : ''}</div>
    <p class="small muted">${esc(tr('تظهر في متجرك الإلكتروني. الاستثناء يحتاج سببا نظاميا من المادة 38، وما تضيفه اللائحة ينتظر صدورها.'))}</p>`,
  { onOk: async f => { await db.rpc('item_consumer_set', { p_item: it.id, p: { origin: f.origin, brand: f.brand, no_rescind: f.no_rescind, no_warranty: f.no_warranty, used_year: !!f.used_year } }); toast(tr('تم الحفظ')); } });
}

/* ---------- the repair order: statutory warranty, estimate, explicit approval ---------- */
const CP_QS = { sent: ['بانتظار موافقة العميل', 'wait'], approved: ['وافق العميل', 'ok'], declined: ['رفض العميل', 'bad'], replaced: ['حل محله تقدير أحدث', ''] };
async function cpRmaBox(d, r, party, back) {
  const el = $('#rmcp', d); if (!el) return;
  const [q, x] = await Promise.all([db.get('cs_rma_quotes', { rma_id: 'eq.' + r.id, order: 'sent_at.desc' }).catch(() => null), db.rpc('cs_rma_consumer', { p_rma: r.id }).catch(() => null)]);
  if (!q || !x) return; const cur = q.find(k => k.status !== 'replaced'), live = !r.invoice_id;   // a finished repair may still be billable: it needs an estimate too
  el.innerHTML = `<h3>${esc(tr('التقدير وموافقة العميل'))}</h3>
    ${x.free ? `<div class="note ok">${esc(tr('ضمن الضمان النظامي حتى'))} ${fdate(x.statutory_until)}. ${esc(tr('الإصلاح أو الاستبدال أو رد القيمة دون تكلفة على المستهلك.'))}</div>` : x.statutory_until ? `<div class="small muted">${esc(tr('الضمان النظامي حتى'))} ${fdate(x.statutory_until)}${r.misuse ? ' · ' + esc(tr('سوء استخدام مثبت')) + ': <span data-nt>' + esc(r.misuse) + '</span>' : ''}</div>`
      : x.needs_ok && !r.delivered_on ? `<div class="note">${esc(tr('حدد فاتورة البيع أو تاريخ التسليم ليُعرف هل الجهاز ضمن الضمان النظامي.'))}</div>` : ''}
    ${cur ? `<div class="card" style="margin:8px 0"><span class="badge ${CP_QS[cur.status][1]}">${esc(tr(CP_QS[cur.status][0]))}</span> <b>${money(cur.amount)}</b> <span class="small muted">${esc(tr('شامل الضريبة'))}</span> · ${cur.days} ${esc(tr('يوما'))}<div data-nt style="white-space:pre-wrap">${esc(cur.work)}</div>
      ${cur.decided_at ? `<div class="small muted"><span data-nt>${esc(cur.person || '')}</span> · <span class="num">${esc(saT(cur.decided_at))}</span> · ${esc(tr(CP_HOW[cur.how] || ''))}${cur.note ? ' · <span data-nt>' + esc(cur.note) + '</span>' : ''}</div>` : ''}</div>`
      : `<p class="small ${x.needs_ok && !x.free ? '' : 'muted'}">${esc(tr(x.needs_ok && !x.free ? 'لا يبدأ الإصلاح ولا تصدر فاتورته قبل إبلاغ العميل بالأعمال والمدة والتكلفة وتسجيل موافقته الصريحة.' : 'أرسل للعميل الأعمال والمدة والتكلفة وسجّل موافقته.'))}</p>`}
    ${live ? `<div class="row" style="gap:6px;flex-wrap:wrap">${!r.party_id ? `<button type="button" class="btn sm" id="cpc">${esc(tr('تحديد العميل'))}</button>` : ''}<button type="button" class="btn sm" id="cpq" ${r.party_id ? '' : 'hidden'}>${esc(tr(cur ? 'تقدير جديد' : 'إعداد تقدير'))}</button>${cur && cur.status === 'sent' ? `<button type="button" class="btn sm" id="cpd">${esc(tr('تسجيل رد العميل'))}</button>${party ? `<button type="button" class="btn sm wa" id="cpw">${esc(tr('إرسال للعميل'))}</button>` : ''}` : ''}<button type="button" class="btn sm" id="cps">${esc(tr('بيانات البيع والضمان'))}</button></div>` : ''}`;
  const redo = () => setTimeout(back, 60);
  if ($('#cpc', el)) $('#cpc', el).onclick = async () => { const ps = await db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.customer', active: 'neq.false', select: 'id,name', order: 'name' }).catch(() => []);
    const w = modal(tr('تحديد العميل') + ' · ' + r.no, field('العميل', `<select name="party"><option value="">${esc(tr('اختر'))}</option>${ps.map(p => opt(p.id, p.name)).join('')}</select>`), { onOk: async f => { if (!f.party) throw new Error(tr('اختر العميل')); await db.rpc('cs_rma_save', { p_company: S.cid, p_id: r.id, p_doc: { party: f.party } }); redo(); } });
    if (typeof selFind === 'function') selFind($('[name=party]', w), 'customer'); };
  if ($('#cpq', el)) $('#cpq', el).onclick = () => modal(tr('تقدير الإصلاح') + ' · ' + r.no, `<div class="fg">${field('أعمال الإصلاح اللازمة', `<textarea name="work" rows="3" required maxlength="2000">${esc((cur && cur.work) || r.diagnosis || '')}</textarea>`, 'wide')}${field('المدة بالأيام', inp('days', cur ? cur.days : '', 'type="number" min="0" max="365" step="1" required'))}${field('التكلفة شاملة الضريبة', inp('amount', cur ? cur.amount : '', 'type="number" min="0" step="0.01" required'))}</div>
      <p class="small muted">${esc(tr('التقدير الجديد يحتاج موافقة جديدة. لا تتجاوز الفاتورة آخر مبلغ وافق عليه العميل.'))}</p>`, { ok: 'حفظ التقدير', onOk: async f => { await db.rpc('cs_rma_quote_send', { p_rma: r.id, p: f }); redo(); } });
  if ($('#cpd', el)) $('#cpd', el).onclick = () => modal(tr('رد العميل على التقدير'), `<div class="fg">${field('الرد', `<select name="ok"><option value="">${esc(tr('اختر'))}</option>${opt('1', tr('وافق صراحة'))}${opt('0', tr('رفض'))}</select>`)}${field('كيف وصل الرد', `<select name="how"><option value="">${esc(tr('اختر'))}</option>${['person', 'phone', 'whatsapp', 'email', 'signed'].map(k => opt(k, tr(CP_HOW[k]))).join('')}</select>`)}
      ${field('اسم من رد', inp('person', party ? party.contact_name || party.name : '', 'required maxlength="120"'))}${field('ملاحظة', inp('note', '', 'maxlength="500"'), 'wide')}</div><p class="small muted">${esc(tr('يُحفظ الرد باسمك ووقته، ولا يُعدّل بعد ذلك.'))}</p>`,
    { onOk: async f => { await db.rpc('cs_rma_quote_decide', { p_quote: cur.id, p_ok: f.ok === '' ? null : f.ok === '1', p_how: f.how, p_person: f.person, p_note: f.note }); redo(); } });
  if ($('#cpw', el)) $('#cpw', el).onclick = async () => { try { const url = can('sales') ? location.origin + location.pathname + '#/portal/' + await db.rpc('portal_link_get', { p_party: party.id }) : '';   // 0376: the customer's own page shows his invoices too, so a service agent sends the words and records the answer
    const m = `${tr('السادة')} ${party.name}\n${tr('تقدير إصلاح')} ${r.no}: ${cur.work}\n${tr('المدة')}: ${cur.days} ${tr('يوما')} · ${tr('التكلفة شاملة الضريبة')}: ${moneyN(cur.amount)} ${tr('ريال')}\n${url ? tr('للموافقة أو الرفض افتح الرابط:') + '\n' + url : tr('للموافقة أو الرفض نرجو الرد على هذه الرسالة.')}\n${(S.company || {}).name || ''}`;
    const w = modal(tr('إرسال التقدير للعميل'), `<textarea id="cpm" rows="8" readonly>${esc(m)}</textarea><div class="row" style="gap:8px;margin-top:8px;flex-wrap:wrap">${party.phone || !url ? waBtn(party.phone || '', m, tr('إرسال واتساب')) : ''}<button type="button" class="btn" id="cpcp">${esc(tr('نسخ النص'))}</button><button type="button" class="btn" id="cpbk">${esc(tr('رجوع'))}</button></div><p class="small muted">${esc(tr('الرسالة تُرسل من جوالك أو بريدك أنت.'))}${url ? ' ' + esc(tr('يرى العميل التقدير في رابطه الخاص ويوافق أو يرفض منه.')) : ''}${url ? '' : ' ' + esc(tr('اختر محادثة العميل في واتساب، ثم سجّل رده هنا.'))}</p>`);
    $('#cpcp', w).onclick = () => { $('#cpm', w).select(); if (navigator.clipboard) navigator.clipboard.writeText(m).then(() => toast(tr('نُسخ النص'))).catch(() => {}); }; $('#cpbk', w).onclick = back;
  } catch (e) { toast(e.message); } };
  if ($('#cps', el)) $('#cps', el).onclick = async () => {
    const ls = r.party_id && r.item_id && can('sales') ? await db.get('sales_invoice_lines', { item_id: 'eq.' + r.item_id, select: 'invoice_id', limit: 1000 }).catch(() => []) : [], ids = [...new Set(ls.map(l => l.invoice_id))];
    const inv = ids.length ? (await db.get('sales_invoices', { party_id: 'eq.' + r.party_id, status: 'eq.posted', order: 'date.desc', select: 'id,no,date', limit: 300 }).catch(() => [])).filter(i => ids.includes(i.id)) : [];
    modal(tr('بيانات البيع والضمان'), `<div class="fg">${field('فاتورة البيع', `<select name="invoice"><option value="">${esc(tr('غير محددة'))}</option>${inv.map(i => opt(i.id, i.no + ' · ' + i.date, r.sale_invoice_id || '')).join('')}</select>`)}${field('تاريخ التسليم للعميل', `<input type="date" name="delivered_on" max="${today()}" value="${esc(r.delivered_on || '')}">`)}
        ${field('متى علم العميل بالعيب', `<input type="date" name="known_on" max="${today()}" value="${esc(r.known_on || '')}">`)}${field('سوء استخدام مثبت (إن وجد)', `<textarea name="misuse" rows="2" maxlength="1000" placeholder="${esc(tr('ما الذي يثبته: صور، تقرير فحص'))}">${esc(r.misuse || '')}</textarea>`, 'wide')}</div>
      <p class="small muted">${esc(tr('الضمان النظامي للمستهلك: سنتان من تسليم المنتج وسنة من تقديم الخدمة، ويبلّغ بالعيب خلال 60 يوما من علمه. إثبات سوء الاستخدام على المنشأة.'))}</p>`, { onOk: async f => { await db.rpc('cs_rma_sale_set', { p_rma: r.id, p: f }); redo(); } });
  };
}
// the customer's own page: the estimate, and his answer
async function cpPortalBox(box, token) {
  const rs = await db.rpc('portal_repairs', { p_token: token }).catch(() => null); if (!rs || !rs.length) return;
  const old = $('#cprep', box); if (old) old.remove(); const el = document.createElement('div'); el.className = 'card'; el.id = 'cprep';
  el.innerHTML = `<h2>${esc(tr('تقديرات الإصلاح'))}</h2>${rs.map((r, i) => `<div style="margin:8px 0;border-bottom:1px solid var(--line);padding-bottom:8px"><b class="num">${esc(r.no)}</b> <span data-nt>${esc(r.item || '')}</span> <span class="badge ${CP_QS[r.state][1]}">${esc(tr({ sent: 'بانتظار موافقتكم', approved: 'وافقتم', declined: 'رفضتم' }[r.state]))}</span>
      <div data-nt style="white-space:pre-wrap">${esc(r.work)}</div><div>${esc(tr('المدة'))}: <span class="num">${r.days}</span> ${esc(tr('يوما'))} · ${esc(tr('التكلفة شاملة الضريبة'))}: <b>${money(r.amount)}</b></div>
      ${r.state === 'sent' ? `<div class="row" style="gap:6px;flex-wrap:wrap;margin-top:6px"><button type="button" class="btn sm pri" data-cpy="${i}">${esc(tr('أوافق على الإصلاح والتكلفة'))}</button><button type="button" class="btn sm" data-cpn="${i}">${esc(tr('لا أوافق'))}</button></div>` : r.decided_at ? `<div class="small muted">${x5Time(r.decided_at)}</div>` : ''}</div>`).join('')}`;
  box.insertBefore(el, box.children[2] || null);
  const go = (r, yes) => modal(tr(yes ? 'الموافقة على الإصلاح' : 'رفض الإصلاح') + ' · ' + r.no, `<p>${esc(tr(yes ? 'بموافقتك يبدأ الإصلاح ويلزمك دفع تكلفته.' : 'لن يبدأ الإصلاح.'))} <b>${money(r.amount)}</b></p>${field('اسمك', inp('n', '', 'required maxlength="120"'))}`, { ok: yes ? 'أوافق' : 'أرفض', onOk: async f => { await db.rpc('portal_repair_decide', { p_token: token, p_quote: r.quote, p_ok: yes, p_name: f.n }); toast(tr('سُجّل ردك')); await cpPortalBox(box, token); } });
  $$('[data-cpy]', el).forEach(b => b.onclick = () => go(rs[+b.dataset.cpy], true)); $$('[data-cpn]', el).forEach(b => b.onclick = () => go(rs[+b.dataset.cpn], false));
}

/* ---------- the recall: telling the authority within 7 days ---------- */
function cpRecallBox(el, r) {
  if (!el || !('needs_notice' in r)) return; const found = r.found_on || CP6.riyadh(r.created_at), on = cpOn('cpl', found), x = CP6.recall(found, r.authority_on, today()), edit = can('stockadj');
  el.innerHTML = `<div class="card"><h2>${esc(tr('إبلاغ الجهة المختصة'))}</h2>${!r.needs_notice ? `<p>${bdg('لا يلزم')} <span data-nt>${esc(r.no_notice_why || '')}</span></p>`
      : `<p>${esc(tr('اكتُشف في'))} ${fdate(found)} · ${esc(tr('آخر يوم للإبلاغ'))} <b>${fdate(x.due)}</b> ${r.authority_on ? bdg(x.late ? 'أُبلغت متأخرة' : 'أُبلغت', x.late ? 'bad' : 'ok') + ` <span data-nt>${esc(r.authority || '')}</span> ${fdate(r.authority_on)}${r.authority_ref ? ` · <span class="num">${esc(r.authority_ref)}</span>` : ''}` : on ? bdg(x.late ? 'متأخر' : 'لم تُبلَّغ بعد', x.late ? 'bad' : 'wait') : bdg('يلزم من سريان النظام')}</p>${r.measures ? `<p class="small" data-nt>${esc(r.measures)}</p>` : ''}`}
    <p class="small muted">${esc(tr('عند عدم تطابق جوهري في السلامة أو الصحة أو البيئة تبلّغ المنشأة الجهة المختصة بنفسها خلال 7 أيام من اكتشافه، مع التدابير التصحيحية (المادة 43 من نظام حماية المستهلك). وعد يحفظ التواريخ وينبهك ولا يرسل البلاغ. إجراءات الاستدعاء تنتظر اللائحة.'))}</p>${edit ? `<button type="button" class="btn sm" id="cprc">${esc(tr('تسجيل الإبلاغ'))}</button>` : ''}</div>`;
  if (edit) $('#cprc', el).onclick = () => modal(tr('إبلاغ الجهة المختصة'), `<div class="fg">${field('هل يلزم الإبلاغ؟', `<select name="need">${opt('1', tr('نعم، عدم تطابق جوهري'), r.needs_notice ? '1' : '0')}${opt('0', tr('لا'), r.needs_notice ? '1' : '0')}</select>`)}${field('تاريخ الاكتشاف', `<input type="date" name="found_on" max="${today()}" value="${esc(found)}">`)}
      ${field('الجهة', inp('authority', r.authority || '', 'maxlength="120"'))}${field('تاريخ الإبلاغ', `<input type="date" name="authority_on" max="${today()}" value="${esc(r.authority_on || '')}">`)}${field('رقم البلاغ', inp('authority_ref', r.authority_ref || '', 'maxlength="100"'))}
      ${field('التدابير التصحيحية المتخذة أو المزمعة', `<textarea name="measures" rows="3" maxlength="2000">${esc(r.measures || '')}</textarea>`, 'wide')}${field('إن لم يلزم الإبلاغ فما السبب؟', inp('why', r.no_notice_why || '', 'maxlength="500"'), 'wide')}</div>`,
    { onOk: async f => { await db.rpc('recall_authority_set', { p_recall: r.id, p: { needs_notice: f.need === '1', found_on: f.found_on, authority: f.authority, authority_on: f.authority_on, authority_ref: f.authority_ref, measures: f.measures, no_notice_why: f.why } }); toast(tr('تم الحفظ')); route(); } });
}

/* ---------- the bell ---------- */
async function cpNotifs(add, safe) {
  if (!S.cid || !S.session || !(can('sales') || can('purch') || can('stock'))) return;
  const a = await safe(db.rpc('consumer_alerts', { p_company: S.cid })); if (!a) return;
  if (a.refund_late) add(a.refund_late + ' ' + tr('مبالغ فسخ تجاوزت موعد ردها للمستهلك'), '#/consumer?t=rsc', { hot: 1 });
  if (a.refund_soon) add(a.refund_soon + ' ' + tr('مبالغ فسخ يحل موعد ردها خلال 5 أيام'), '#/consumer?t=rsc');
  if (a.recall) add(a.recall + ' ' + tr('استدعاء لم تُبلَّغ به الجهة المختصة، المهلة 7 أيام'), '#/trace?t=recall', { hot: 1 });
  if (a.notify) add(a.notify + ' ' + tr('ملاحظات نقص أو عيب لم يُخطر بها الطرف الآخر والمهلة تنتهي'), '#/consumer?t=trade', { hot: 1 });
  if (a.suit) add(a.suit + ' ' + tr('مطالبات تجارية تقترب مدة سماع دعواها من نهايتها'), '#/consumer?t=trade', { hot: 1 });
  if (a.cheques) add(a.cheques + ' ' + tr('شيكات واردة تقترب من نهاية مهلة تقديمها للبنك'), '#/consumer?t=chq', { hot: 1 });
}
