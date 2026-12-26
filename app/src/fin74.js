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
function f74DocHook(page, key, doc, lines, credit) {
  if (key !== 'sales' || doc.status !== 'posted') return;
  const at = $('#dcard', page); if (!at) return;
  if (credit > 0.004 && can('sales') && (can('void') || can('purch'))) {
    at.insertAdjacentHTML('beforebegin', `<div class="note" id="xcr"><div class="row" style="justify-content:space-between;gap:8px;flex-wrap:wrap"><span>${esc(tr('للعميل على هذه الفاتورة رصيد'))} <b class="num">${money(credit)}</b></span><button type="button" class="btn sm pri" id="xcb">${esc(tr('رد المبلغ للعميل'))}</button></div></div>`);
    $('#xcb', page).onclick = () => paymentForm({ dir: 'out', party: doc.party_id, doc: doc.id, amount: credit }); }
  if (doc.asset_id) at.insertAdjacentHTML('beforebegin', `<div class="note small">${esc(tr('فاتورة بيع أصل ثابت: لا تُحسب من المبيعات، وربح البيع أو خسارته في قيد الاستبعاد.'))} <a href="#/assets">${esc(tr('الأصول الثابتة'))}</a></div>`);
  if (!lines.some(l => l.vat_code === 'VATEX-SA-32')) return;
  const x = doc.export_doc || {}, p = F74.proof(x, doc.date, today());
  at.insertAdjacentHTML('beforebegin', `<div class="card" id="xpp"><div class="row" style="justify-content:space-between;gap:8px;flex-wrap:wrap"><b>${esc(tr('مستندات التصدير'))} ${p.ok ? bdg('مكتملة', 'ok') : p.left < 0 ? bdg('فاتت مهلة 90 يوما', 'bad') : bdg('ناقصة', 'wait')}</b>${can('sales') || can('vat') ? `<button type="button" class="btn sm" id="xpe">${esc(tr('تسجيل المستندات'))}</button>` : ''}</div>
      <div class="small">${esc(tr('بلد الوصول'))}: <b class="num">${esc(x.to || '')}</b>${Object.keys(F74_XP).filter(k => x[k]).map(k => ` · ${esc(tr(F74_XP[k]))}: <span${k === 'place' ? ' data-nt' : ' class="num"'}>${esc(/_on$/.test(k) ? fdate(x[k]) : x[k])}</span>`).join('')}</div>
      ${p.ok ? '' : `<p class="small ${p.left < 0 ? 'bad' : 'muted'}">${p.left < 0 ? esc(tr('لا دليل على خروج البضاعة خلال 90 يوما: عاملها كبيع محلي بنسبة 15%، وأدخل ضريبتها تصحيحا من مركز الضرائب، حتى تحصل على الدليل (اللائحة التنفيذية، م32).')) : `${esc(tr('الأيام المتبقية لاكتمالها'))}: <b class="num">${p.left}</b>`}</p>`}</div>`);
  if ($('#xpe', page)) $('#xpe', page).onclick = () => modal(tr('مستندات التصدير') + ' ' + doc.no, `<div class="fg">${field('بلد الوصول (حرفان مثل AE)', inp('to', x.to || '', 'dir="ltr" maxlength="2" required'))}${field('مكان التسليم', inp('place', x.place || '', 'maxlength="200"'))}
      ${field('رقم البيان الجمركي', inp('decl_no', x.decl_no || '', 'dir="ltr" maxlength="80"'))}${field('تاريخ البيان', `<input type="date" name="decl_on" value="${esc(x.decl_on || '')}" max="${today()}">`)}
      ${field('رقم وثيقة الشحن', inp('ship_no', x.ship_no || '', 'dir="ltr" maxlength="80"'))}${field('تاريخ الشحن', `<input type="date" name="ship_on" value="${esc(x.ship_on || '')}" max="${today()}">`)}</div><p class="small muted">${esc(tr('أرفق صور المستندات في مرفقات الفاتورة.'))}</p>`,
    { onOk: async f => { await db.rpc('export_proof_save', { p_invoice: doc.id, p: f }); toast(tr('تم الحفظ')); route(); } });
}
/* ---------- the sale of a fixed asset: is it taxed? only the company knows ---------- */
const F74_AV = { std: 'خاضع بنسبة 15%: أجهزة وأثاث ومعدات، وسيارة للعمل فقط', restricted: 'سيارة متاحة للاستخدام الشخصي لم تُخصم ضريبة شرائها: خارج الضريبة', estate: 'عقار: معفى من ضريبة القيمة المضافة', export: 'يُشحن للمشتري خارج المملكة: تصدير بنسبة صفر' };
async function f74AssetBox() {
  const ps = vatReg() ? await db.get('parties', Object.assign(C(), { kind: 'eq.customer', active: 'is.true', order: 'name', select: 'id,name,country', limit: 1000 })) : [];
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
      return db.rpc('asset_sell', { p_id: id, p_date: date, p_pct: pct, p: { amount, account: acc, vat: f.vk || null, party: f.vp || null, export_to: blank(f.vc), reason: blank(f.vr) } }); } };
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
