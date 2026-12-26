'use strict';
/* ===== 0374: second round of finance findings: exports on the invoice, money back to a customer, VAT on the sale of an asset,
   a bank line against several entries, the sale of expired goods with a reason ===== */
/* ---------- exports: the destination on a new invoice ---------- */
function f74Form(page, { lines, items, party }) {
  const at = $('#derr', page); if (!at) return;
  at.insertAdjacentHTML('beforebegin', `<div id="xpf" class="card" style="margin-top:10px;padding:10px" hidden><b class="small">${esc(tr('بيع بنسبة صفر: تصدير'))}</b><p class="small muted" id="xpt"></p>
    <div class="fg" id="xpg">${field('بلد وصول البضاعة (حرفان مثل AE)', inp('export_to', '', 'dir="ltr" maxlength="2" id="xpc" autocapitalize="characters"'))}</div>
    <label class="row small" style="gap:6px;flex-wrap:nowrap;align-items:flex-start" id="xps"><input type="checkbox" id="xpk" style="width:auto;margin-top:3px"> <span>${esc(tr('العميل غير مقيم في المملكة، ولا يستفيد من الخدمة أحد داخلها، وليست على بضاعة أو عقار فيها'))}</span></label></div>`);
  const sync = () => { const x = vatReg() ? F74.exports(lines, items) : [], g = x.some(l => l.what === 'goods'), s = x.some(l => l.what === 'service'), c = F74.abroad((party() || {}).country);
    $('#xpf', page).hidden = !x.length; $('#xpg', page).hidden = !g; $('#xps', page).hidden = !s; if (c && !$('#xpc', page).value) $('#xpc', page).placeholder = c;
    $('#xpt', page).textContent = g ? tr('احتفظ خلال 90 يوما ببيان التصدير الجمركي ووثيقة الشحن وما يثبت التسليم خارج المملكة، وإلا عوملت كبيع محلي بنسبة 15% (اللائحة التنفيذية لضريبة القيمة المضافة، م32).') : tr('الخدمة لغير المقيم بنسبة صفر بشروط المادة 33 من اللائحة التنفيذية.'); };
  $('#df', page).addEventListener('input', () => setTimeout(sync)); $('#df', page).addEventListener('change', () => setTimeout(sync)); $('#df', page).addEventListener('click', () => setTimeout(sync)); sync();
}
// what the form adds to the invoice, or the reason it cannot be posted
function f74Doc(page, doc) {
  const box = $('#xpf', page); if (!box) return;
  if (S.f74exp) { doc.expired_reason = S.f74exp; S.f74exp = null; }
  if (box.hidden) return;
  const to = $('#xpc', page).value.trim();
  if (!$('#xpg', page).hidden && to) { if (!F74.abroad(to)) throw new Error('بلد وصول التصدير حرفان لدولة خارج المملكة مثل AE'); doc.export_to = to.toUpperCase(); }
  if (!$('#xps', page).hidden && !$('#xpk', page).checked) throw new Error('أكّد شروط الخدمة لغير المقيم، أو اجعل الضريبة 15%');
}
// expired goods: whoever may adjust stock gives the reason and the invoice goes on
function f74Expired(page, er) {
  if (!/لا يُباع إلا باعتماد من يملك تسوية المخزون/.test((er && er.message) || '') || !can('stockadj')) return false;
  modal(tr('بيع منتهي الصلاحية'), `<p>${esc(er.message)}</p>${field('سبب البيع', '<textarea name="r" rows="2" maxlength="300" required></textarea>')}<p class="small muted">${esc(tr('يبقى السبب واسمك على حركة المخزون.'))}</p>`,
    { ok: 'اعتماد البيع', onOk: async f => { if ((f.r || '').trim().length < 5) throw new Error('اكتب سبب بيع المنتهي'); S.f74exp = f.r.trim(); setTimeout(() => $('#ds', page) && $('#ds', page).click(), 50); } });
  return true;
}
// why a posted line has no VAT, for the page and the print: the tax invoice explains it (VAT IR 53(5)(k))
const f74Why = l => l && l.vat_code && !n0(l.vat_rate) ? VATEX.find(x => x[0] === l.vat_code) : null;
/* ---------- on a posted invoice: the export's papers, the customer's credit ---------- */
const F74_XP = { decl_no: 'رقم البيان الجمركي', decl_on: 'تاريخ البيان', ship_no: 'رقم وثيقة الشحن', ship_on: 'تاريخ الشحن', place: 'مكان التسليم' };
function f74DocHook(page, key, doc, lines, credit, party) {
  if (key !== 'sales' || doc.status !== 'posted') return;
  const at = $('#dcard', page); if (!at) return;
  if (credit > 0.004 && can('sales') && (can('void') || can('purch'))) {
    at.insertAdjacentHTML('beforebegin', `<div class="note" id="xcr"><div class="row" style="justify-content:space-between;gap:8px;flex-wrap:wrap"><span>${esc(tr('للعميل على هذه الفاتورة رصيد'))} <b class="num">${money(credit)}</b></span><button type="button" class="btn sm pri" id="xcb">${esc(tr('رد المبلغ للعميل'))}</button></div></div>`);
    $('#xcb', page).onclick = () => paymentForm({ dir: 'out', party: doc.party_id, doc: doc.id, amount: credit }); }
  if (doc.pos_shift_id && (S.company || {}).pos_offline && f74OffCan()) db.rpc('pos_offline_review', { p_company: S.cid, p_invoice: doc.id }).then(xs => { if (!xs.length || !at.isConnected) return;
    at.insertAdjacentHTML('beforebegin', `<div class="note" id="xof">${f74OffRow(xs[0])}</div>`); f74OffBind($('#xof', page)); }).catch(() => {});
  if (doc.asset_id) at.insertAdjacentHTML('beforebegin', `<div class="note small">${esc(tr('فاتورة بيع أصل ثابت: لا تُحسب من المبيعات، وربح البيع أو خسارته في قيد الاستبعاد.'))} <a href="#/assets">${esc(tr('الأصول الثابتة'))}</a></div>`);
  if (!lines.some(l => l.vat_code === 'VATEX-SA-32')) return;
  const x = doc.export_doc || {}, p = F74.proof(x, doc.date, today());
  at.insertAdjacentHTML('beforebegin', `<div class="card" id="xpp"><div class="row" style="justify-content:space-between;gap:8px;flex-wrap:wrap"><b>${esc(tr('مستندات التصدير'))} ${p.ok ? bdg('مكتملة', 'ok') : p.left < 0 ? bdg('فاتت مهلة 90 يوما', 'bad') : bdg('ناقصة', 'wait')}</b>${can('sales') || can('vat') ? `<button type="button" class="btn sm" id="xpe">${esc(tr('تسجيل المستندات'))}</button>` : ''}</div>
      <div class="small">${esc(tr('بلد الوصول'))}: <b class="num">${esc(x.to || (party && party.country && party.country !== 'SA' ? party.country : '') || '—')}</b>${Object.keys(F74_XP).filter(k => x[k]).map(k => ` · ${esc(tr(F74_XP[k]))}: <span${k === 'place' ? ' data-nt' : ' class="num"'}>${esc(/_on$/.test(k) ? fdate(x[k]) : x[k])}</span>`).join('')}</div>
      ${p.ok ? '' : `<p class="small ${p.left < 0 ? 'bad' : 'muted'}">${p.left < 0 ? esc(tr('لا دليل على خروج البضاعة خلال 90 يوما: عاملها كبيع محلي بنسبة 15%، وأدخل ضريبتها تصحيحا من مركز الضرائب، حتى تحصل على الدليل (اللائحة التنفيذية، م32).')) : `${esc(tr('الأيام المتبقية لاكتمالها'))}: <b class="num">${p.left}</b>`}</p>`}</div>`);
  if ($('#xpe', page)) $('#xpe', page).onclick = () => modal(tr('مستندات التصدير') + ' ' + doc.no, `<div class="fg">${field('بلد الوصول (حرفان مثل AE)', inp('to', x.to || '', 'dir="ltr" maxlength="2" required'))}${field('مكان التسليم', inp('place', x.place || '', 'maxlength="200"'))}
      ${field('رقم البيان الجمركي', inp('decl_no', x.decl_no || '', 'dir="ltr" maxlength="80"'))}${field('تاريخ البيان', `<input type="date" name="decl_on" value="${esc(x.decl_on || '')}" max="${today()}">`)}
      ${field('رقم وثيقة الشحن', inp('ship_no', x.ship_no || '', 'dir="ltr" maxlength="80"'))}${field('تاريخ الشحن', `<input type="date" name="ship_on" value="${esc(x.ship_on || '')}" max="${today()}">`)}</div><p class="small muted">${esc(tr('أرفق صور المستندات في مرفقات الفاتورة.'))}</p>`,
    { onOk: async f => { if (!F74.abroad(f.to)) throw new Error('بلد وصول التصدير حرفان لدولة خارج المملكة مثل AE'); await db.rpc('export_proof_save', { p_invoice: doc.id, p: f }); toast(tr('تم الحفظ')); route(); } });
}
/* ---------- a sale made at the till without a connection, recorded although today's rules would refuse it: what to look at ---------- */
const f74OffWhy = x => { const r = x.review || {}, o = [];
  if (r.expired) o.push(`${esc(tr('بيع صنف منتهي الصلاحية دون اتصال'))}: <b data-nt>${esc(r.expired)}</b>`);
  if (r.vat) { const big = F74.late(x.late);
    o.push(`${esc(tr('يوم البيع في فترة قُدّم إقرارها الضريبي، فسُجّلت الفاتورة بتاريخ إرسالها ودخلت الإقرار الحالي.'))} ${esc(tr('ضريبة ما تأخر من تلك الفترة'))}: <b class="num">${money(x.late)}</b>. ${esc(tr(big ? 'المبلغ 15,000 ريال أو أكثر: صحّح إقرار تلك الفترة لدى الهيئة خلال 20 يوما من العلم بالخطأ، ثم أدخل المبلغ نفسه بالسالب في تسويات الإقرار الحالي حتى لا يُحسب مرتين (اللائحة التنفيذية، م63).' : 'المبلغ أقل من 15,000 ريال: يكفيه الإقرار الحالي (اللائحة التنفيذية، م63).'))}`); }
  if (r.books) o.push(esc(tr('يوم البيع مقفل في الدفاتر، فسُجّلت الفاتورة بتاريخ إرسالها.')));
  return o.map(t => `<div class="small" style="margin-top:4px">${t}</div>`).join(''); };
const f74OffRow = x => `<div data-ofr="${esc(x.client)}"><b><a class="num" href="#/sales/${x.invoice}">${esc(x.no)}</a></b> · ${esc(tr('بيع دون اتصال'))}${x.by ? ` · ${esc(tr('باعه'))} <b data-nt>${esc(x.by)}</b>` : ''} · ${esc(tr('تاريخ البيع'))} ${fdate(x.sold)} · <span class="num">${money(x.total)}</span>${f74OffWhy(x)}
    ${x.done ? `<div class="small muted">${esc(tr('روجع'))} ${fdate(String(x.done).slice(0, 10))}${x.note ? ` · <span data-nt>${esc(x.note)}</span>` : ''}</div>` : x.mine ? `<button type="button" class="btn sm" style="margin-top:6px" data-ofk="${esc(x.client)}">${esc(tr('تمت المراجعة'))}</button>` : ''}</div>`;
const f74OffBind = el => $$('[data-ofk]', el).forEach(b => b.onclick = () => modal(tr('مراجعة بيع دون اتصال'), field('ملاحظة (ما الذي فعلته)', '<textarea name="n" rows="2" maxlength="300"></textarea>'),
  { ok: 'تمت المراجعة', onOk: async f => { await db.rpc('pos_offline_done', { p_company: S.cid, p_client: b.dataset.ofk, p_note: blank(f.n) }); toast(tr('تم الحفظ')); route(); } }));
const f74OffCan = () => can('vat') || can('stockadj');
async function f74OffList(el) {
  if (!f74OffCan()) return;
  const xs = await db.rpc('pos_offline_review', { p_company: S.cid }); if (!xs.length || !el.isConnected) return;
  el.insertAdjacentHTML('beforeend', `<div class="card" id="ofrv"><h2>${esc(tr('مبيعات دون اتصال تنتظر المراجعة'))} <span class="badge wait num">${xs.length}</span></h2>${xs.map(f74OffRow).join('<hr>')}</div>`); f74OffBind($('#ofrv', el));
}
async function f74Notifs(add, safe) {
  if (!(S.company || {}).pos_offline || !f74OffCan()) return;
  const xs = await safe(db.rpc('pos_offline_review', { p_company: S.cid })); if (xs && xs.length) add(xs.length + ' ' + tr('مبيعات دون اتصال تنتظر المراجعة'), '#/offline', { hot: 1 });
}
/* ---------- a petty cash claim whose month is filed or closed ---------- */
async function f74Petty(d, c) {
  const vr = n0(c.vat) ? await db.get('vat_returns', Object.assign(C(), { period_from: 'lte.' + c.date, period_to: 'gte.' + c.date, select: 'id', limit: 1 })).catch(() => []) : [], bk = (S.company || {}).books_closed_through;
  if (!$('#pcv', d) || !(vr.length || (bk && c.date <= bk))) return;
  $('#pcv', d).innerHTML = `<div class="note small">${esc(tr(vr.length ? 'قُدّم الإقرار الضريبي لشهر هذه التسوية: عند الاعتماد يُسجّل قيدها بتاريخ اليوم وتُخصم ضريبتها في الإقرار الحالي (اللائحة التنفيذية، م49/8). ويبقى تاريخ المستندات كما هو.' : 'شهر هذه التسوية مقفل في الدفاتر: عند الاعتماد يُسجّل قيدها بتاريخ اليوم. ويبقى تاريخ المستندات كما هو.'))}</div>`;
}
const f74PettyOn = c => c.vat_on ? `<div class="small muted">${esc(tr('قُيّدت في'))} ${fdate(c.vat_on)}</div>` : '';
/* ---------- the sale of a fixed asset: is it taxed? only the company knows ---------- */
const F74_AV = { std: 'خاضع بنسبة 15%: أجهزة وأثاث ومعدات، وسيارة للعمل فقط', restricted: 'سيارة متاحة للاستخدام الشخصي لم تُخصم ضريبة شرائها: خارج الضريبة', estate: 'عقار: معفى من ضريبة القيمة المضافة', export: 'يُشحن للمشتري خارج المملكة: تصدير بنسبة صفر' };
async function f74AssetBox() {
  const ps = vatReg() ? await db.get('parties', Object.assign(C(), { kind: 'eq.customer', active: 'is.true', order: 'name', select: 'id,name,country' })) : [];
  return { html: !vatReg() ? '' : `<div id="avx" class="wide" hidden><div class="fg">${field('هل البيع خاضع لضريبة القيمة المضافة؟', `<select name="vk" id="avk"><option value="">${esc(tr('اختر'))}</option>${Object.keys(F74_AV).map(k => opt(k, tr(F74_AV[k]))).join('')}</select>`, 'wide')}
      <div id="avp" hidden>${field('المشتري (تصدر له فاتورة ضريبية)', `<select name="vp">${partyOpts(ps)}</select>`)}</div><div id="avc" hidden>${field('بلد الوصول (حرفان مثل AE)', inp('vc', '', 'dir="ltr" maxlength="2"'))}</div><div id="avr" hidden class="wide">${field('ما يثبت أنها متاحة للاستخدام الشخصي ولم تُخصم ضريبتها', inp('vr', '', 'maxlength="300"'))}</div></div>
      <p class="small" id="avt"></p><p class="muted small">${esc(tr('بيع أصل استُعمل في النشاط توريد خاضع للضريبة ولو اشتُري دون ضريبة. والسيارة المقيدة وحدها لا ضريبة على بيعها (دليل الأصول الرأسمالية، واللائحة التنفيذية م50). إن لم تكن متأكدا فاسأل محاسبك.'))}</p></div>`,
    bind: (d, amt, book) => { if (!$('#avk', d)) return; const a = $(`[name=${amt}]`, d), sync = () => { const v = n0(a.value), k = $('#avk', d).value; $('#avx', d).hidden = !(v > 0); $('#avp', d).hidden = !['std', 'estate', 'export'].includes(k); $('#avc', d).hidden = k !== 'export'; $('#avr', d).hidden = k !== 'restricted';
        const x = F74.asset(k, v, book); $('#avt', d).innerHTML = k ? `${esc(tr('الضريبة'))} <b class="num">${money(x.vat)}</b> · ${esc(tr('المبلغ مع الضريبة'))} <b class="num">${money(x.total)}</b>${book == null ? '' : ` · ${esc(tr(x.gain < 0 ? 'خسارة' : 'ربح'))} <b class="num">${money(Math.abs(x.gain))}</b>`}` : ''; };
      a.addEventListener('input', sync); $('#avk', d).onchange = sync; sync(); },
    // the call: scrapped or given up for nothing as before, sold with the answer
    save: async (id, date, pct, amount, acc, f) => { if (!(amount > 0)) return pct >= 100 ? db.rpc('asset_dispose', { p_id: id, p_date: date, p_amount: 0, p_account: acc }) : db.rpc('asset_partial_dispose', { p_id: id, p_date: date, p_pct: pct, p_amount: 0, p_account: acc });
      if (vatReg() && !f.vk) throw new Error('حدّد هل بيع هذا الأصل خاضع لضريبة القيمة المضافة');
      if (vatReg() && f.vk !== 'restricted' && !f.vp) throw new Error('اختر المشتري من العملاء: للبيع فاتورة باسمه');
      if (f.vk === 'export' && blank(f.vc) && !F74.abroad(f.vc)) throw new Error('بلد وصول التصدير حرفان لدولة خارج المملكة مثل AE');
      return db.rpc('asset_sell', { p_id: id, p_date: date, p_pct: pct, p: { amount, account: acc, vat: f.vk || null, party: f.vp || null, export_to: blank(f.vc), reason: blank(f.vr) } }); } };
}
/* ---------- the matched bank lines, and the way back from a wrong match ---------- */
async function f74Matched(page, code, m) {
  const mon = /^\d{4}-\d{2}$/.test(m || '') ? m : '', flt = Object.assign(C(), { account_code: 'eq.' + code, status: 'eq.matched', order: 'day.desc,id', limit: 50 });
  if (mon) { const n = new Date(Date.UTC(+mon.slice(0, 4), +mon.slice(5, 7), 0)).toISOString().slice(0, 10); flt.and = `(day.gte.${mon}-01,day.lte.${n})`; }
  const xs = await db.get('bank_lines', flt); if (!page.isConnected || (!xs.length && !mon)) return;
  const jl = x => [x.journal_line_id].concat(x.jl_more || []).filter(Boolean), ids = xs.flatMap(jl);
  const ls = ids.length ? await db.get('journal_lines', { id: 'in.(' + ids.join(',') + ')', select: 'id,entry_id,debit,credit' }) : [], lm = {}; ls.forEach(l => lm[l.id] = l);
  const eids = [...new Set(ls.map(l => l.entry_id))], es = eids.length ? await db.get('journal_entries', { id: 'in.(' + eids.join(',') + ')', select: 'id,no,date,memo,source,source_id' }) : [], em = {}; es.forEach(e => em[e.id] = e);
  const ent = x => [...new Set(jl(x).map(i => (lm[i] || {}).entry_id))].map(i => em[i]).filter(Boolean);
  if (!page.isConnected) return;
  page.insertAdjacentHTML('beforeend', `<div class="card" id="bmd"><div class="row" style="justify-content:space-between;gap:8px;flex-wrap:wrap"><h2 style="margin:0">${esc(tr('حركات مطابقة'))} <span class="num">${xs.length}</span></h2><label class="row small" style="gap:6px;margin:0">${esc(tr('الشهر'))} <input type="month" id="bmo" value="${esc(mon)}" style="width:auto"></label></div>
      ${tbl([{ t: 'تاريخ البنك', h: r => fdate(r.day) }, { t: 'وصف البنك', h: r => esc(uT(r.description) || r.ref || '') }, { t: 'المبلغ', r: 1, h: r => `<span class="${n0(r.amount) < 0 ? 'bad' : ''}">${money(r.amount)}</span>` },
        { t: 'القيد في الدفاتر', h: r => ent(r).map(e => `<div><span class="num">${esc(e.no)}</span> · ${esc(uN(e.memo) || '')}</div>`).join('') }, { t: '', h: r => `<button type="button" class="btn sm" data-bun="${r.id}">${esc(tr('التراجع عن المطابقة'))}</button>` }], xs, { empty: 'لا حركات مطابقة في هذا الشهر' })}
      ${xs.length === 50 ? `<p class="small muted">${esc(tr('تظهر أحدث 50 حركة: اختر الشهر لترى غيرها.'))}</p>` : ''}</div>`);
  $('#bmo', page).onchange = e => location.hash = '#/bankmatch?a=' + code + (e.target.value ? '&m=' + e.target.value : '');
  $$('[data-bun]', page).forEach(b => b.onclick = () => busy(b, async () => { try {
    const x = xs.find(r => r.id === b.dataset.bun), stop = t => { modal(tr('لا يمكن التراجع عن المطابقة'), `<p>${esc(tr(t))}</p>`); };
    // inside a finished reconciliation the bank's balance was agreed with these entries
    const cl = await db.get('bank_cleared', { company_id: 'eq.' + S.cid, line_id: 'in.(' + jl(x).join(',') + ')', select: 'recon_id' });
    if (cl.length && (await db.get('bank_recons', { id: 'in.(' + [...new Set(cl.map(c => c.recon_id))].join(',') + ')', status: 'eq.done', select: 'id', limit: 1 })).length)
      return stop('هذه الحركة داخل تسوية بنكية مكتملة. إن كان القيد نفسه خطأ فاعكسه من القيود اليومية، ويظهر القيد وعكسه في التسوية التالية.');
    const fee = ent(x).find(e => e.source === 'bank' && e.source_id === x.id), fl = fee && ls.find(l => l.entry_id === fee.id && jl(x).includes(l.id));
    if (fee && !can('jepost')) return stop('سُجّل مع هذه المطابقة قيد للفرق، ويعكسه من يملك صلاحية ترحيل القيود.');
    const bk = (S.company || {}).books_closed_through, lk = fee ? await db.get('module_locks', { company_id: 'eq.' + S.cid, module: 'eq.bank', through: 'gte.' + x.day, select: 'module', limit: 1 }).catch(() => []) : [];
    const shut = (bk && x.day <= bk) || lk.length;
    modal(tr('التراجع عن المطابقة'), `<p>${fdate(x.day)} · ${esc(uT(x.description) || x.ref || '')} · <b class="num">${money(x.amount)}</b></p><p>${esc(tr('تعود الحركة مفتوحة لتطابقها بالقيد الصحيح، ولا تتغير القيود التي طوبقت بها.'))}</p>
        ${fee ? `<p>${esc(tr('ويُعكس قيد الفرق الذي سُجّل مع المطابقة'))} <span class="num">${esc(fee.no)}</span>${fl ? ` (<b class="num">${money(Math.abs(n0(fl.debit) - n0(fl.credit)))}</b>)` : ''} ${esc(tr('مرة واحدة.'))}</p>` : ''}
        ${fee && shut ? `<p class="note small" id="bus">${esc(tr('فترة هذه الحركة مقفلة، فيُسجّل قيد العكس بتاريخ اليوم.'))}</p>` : ''}`,
      { ok: 'التراجع عن المطابقة', onOk: async () => { await db.rpc('bank_unmatch', { p_line: x.id }); toast(tr('عادت الحركة مفتوحة')); route(); } });
  } catch (e) { toast(e.message); } }));
}
/* ---------- a bank line that stands for several entries, or carries the bank's fee ---------- */
async function f74Many(r, acc) {
  const bk = await db.rpc('bank_open_book', { p_line: r.line_id });
  if (!bk.length) return toast(tr('لا قيود غير مطابقة على هذا الحساب خلال 30 يوما'));
  const d = modal(tr('مطابقة بأكثر من قيد'), `<p>${fdate(r.day)} · ${esc(uT(r.description) || '')} · <b class="num">${money(r.amount)}</b></p><input type="search" id="bqs" placeholder="${esc(tr('ابحث برقم القيد أو البيان أو المبلغ'))}" aria-label="${esc(tr('بحث'))}">
      <div class="tw" style="max-height:300px;overflow:auto;margin-top:8px"><table><thead><tr><th></th><th>${esc(tr('التاريخ'))}</th><th>${esc(tr('القيد'))}</th><th class="r">${esc(tr('المبلغ'))}</th></tr></thead><tbody>${bk.map(b => `<tr data-t="${esc((b.no + ' ' + (b.memo || '') + ' ' + b.amount).toLowerCase())}"><td><input type="checkbox" data-bk="${b.jl}" data-v="${b.amount}" style="width:auto" aria-label="${esc(b.no)}"></td><td>${fdate(b.date)}</td><td><span class="num">${esc(b.no)}</span><div class="small muted" data-nt>${esc(b.memo || '')}</div></td><td class="r num">${money(b.amount)}</td></tr>`).join('')}</tbody></table></div>
      <p>${esc(tr('الفرق'))}: <b class="num" id="bqd"></b></p><div class="fg" id="bqr">${field('حساب الفرق (مثل عمولة البنك)', `<select name="a"><option value="">${esc(tr('اختر'))}</option>${accOpts(acc, a => a.type === 'exp' || a.type === 'rev')}</select>`)}${field('البيان', inp('m', tr('عمولة بنكية'), 'maxlength="200"'))}</div>`,
    { wide: true, ok: 'مطابقة', onOk: async f => { const ids = $$('[data-bk]:checked', d).map(c => +c.dataset.bk); if (!ids.length) throw new Error('اختر قيدا واحدا على الأقل');
      await db.rpc('bank_match_many', { p_line: r.line_id, p_jls: ids, p_rest: diff() ? blank(f.a) : null, p_memo: blank(f.m) }); toast(tr('طوبقت')); route(); } });
  const diff = () => F74.rest(r.amount, $$('[data-bk]:checked', d).map(c => c.dataset.v)), sync = () => { const x = diff(); $('#bqd', d).textContent = money(x); $('#bqr', d).hidden = !x || !can('jepost'); };
  d.addEventListener('change', e => { if (e.target.matches('[data-bk]')) sync(); }); sync();
  $('#bqs', d).oninput = e => { const q = e.target.value.trim().toLowerCase(); $$('tr[data-t]', d).forEach(t => { t.hidden = !!q && !t.dataset.t.includes(q); }); };
}
