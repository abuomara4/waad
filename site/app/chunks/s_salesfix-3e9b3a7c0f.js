void 's';
async function icCnList(page) {
const rows = await db.get('ic_cn_docs', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 500 }).catch(() => []);
const cos = rows.length ? await db.rpc('group_sisters', { p_company: S.cid }).catch(() => []) : [], cm = {}; cos.forEach(c => cm[c.id] = c.name);
const box = document.createElement('div'); box.className = 'card'; page.appendChild(box);
box.innerHTML = `<h2 style="margin-top:0">${esc(tr('إشعارات دائنة من شركات المجموعة'))}</h2><p class="small muted">${esc(tr('إذا أصدرت الشقيقة إشعارا دائنا على فاتورتها، يصل هنا ويصبح مرتجع مشتريات على فاتورة المورد بضغطة.'))}</p>
    ${tbl([{ t: 'البائع', h: d => esc(cm[d.src_company] || '') }, { t: 'رقم الإشعار', h: d => `<span class="num">${esc(d.src_no)}</span>` }, { t: 'التاريخ', h: d => fdate(d.src_date) }, { t: 'الإجمالي', r: 1, h: d => money(d.total) },
{ t: 'الحالة', h: d => badge(d.status) }], rows, { empty: 'لا توجد إشعارات واردة', onRow: true })}`;
bindRows(box, rows, d => location.hash = '#/icinbox/cn-' + d.id);
}
async function icCnView(page, id) {
const v = await db.rpc('ic_cn_view', { p_id: id }), pend = v.status === 'pending';
page.innerHTML = `<div class="head"><div><a href="#/icinbox" class="small back">${esc(tr('الوارد من شركات المجموعة'))}</a><h1>${esc(tr('إشعار دائن'))} · ${esc(v.seller)} · <span class="num">${esc(v.src_no)}</span></h1>
      <div class="muted">${fdate(v.src_date)} · ${money(v.total)} · ${esc(tr('على فاتورتها'))} <span class="num">${esc(v.inv_no || '')}</span></div></div>
      <div class="row" style="gap:6px">${v.bill_id ? `<a class="btn" href="#/purchases/${v.bill_id}">${esc(tr('فاتورة المورد'))} <span class="num">${esc(v.bill_no || '')}</span></a>` : ''}${v.cn_id ? `<a class="btn" href="#/purchases/${v.bill_id}">${esc(tr('المرتجع'))}</a>` : ''}</div></div>
    ${v.ic_status !== 'billed' ? `<div class="note">${esc(tr('لم تُنشأ فاتورة المورد من فاتورة الشقيقة بعد: أنشئها أولا ثم سجّل الإشعار.'))} <a href="#/icinbox">${esc(tr('الوارد'))}</a></div>` : ''}
    <div class="card">${v.reason ? `<p>${esc(tr('السبب'))}: ${esc(uN(v.reason))}</p>` : ''}${tbl([{ t: 'البند', h: l => `${esc(uN(l.name) || '')}<div class="small muted num">${esc(l.code || '')}</div>` }, { t: 'الكمية', r: 1, h: l => qtyTxt(l.qty) },
{ t: 'السعر', r: 1, h: l => money(l.price) }, { t: 'الضريبة', r: 1, h: l => money(l.vat) }, { t: 'في فاتورة المورد', h: l => l.bill_line ? `<span class="badge ok">${esc(tr('مطابق'))}</span>` : `<span class="badge bad">${esc(tr('بلا مقابل'))}</span>` }], v.lines, { search: false, page: false })}
      ${pend ? `<div id="iccne"></div><div class="row" style="gap:8px;margin-top:10px"><button class="btn pri" id="iccnp">${esc(tr('تسجيل مرتجع المشتريات'))}</button><button type="button" class="btn danger" id="iccnr">${esc(tr('رفض'))}</button></div>`
: `<p>${badge(v.status)} ${esc(uN(v.note) || '')}</p>`}</div>`;
if (!pend) return;
$('#iccnp', page).onclick = e => busy(e.target, async () => { await db.rpc('ic_cn_post', { p_id: id, p_date: null }); toast(tr('سُجّل مرتجع المشتريات')); route(); }).catch(er => showErr($('#iccne', page), er));
$('#iccnr', page).onclick = () => modal(tr('رفض'), field('السبب', '<textarea name="r" rows="2" required></textarea>'), { ok: 'رفض', onOk: async f => { await db.rpc('ic_cn_reject', { p_id: id, p_reason: f.r }); route(); } });
}
async function shopPayCard(box, mgr) {
const [p] = await db.get('shop_pay_settings', { company_id: 'eq.' + S.cid }).catch(() => []), v = p || { methods: [] }, has = k => (v.methods || []).includes(k), dis = mgr ? '' : 'disabled';
const el = document.createElement('form'); el.className = 'card'; el.id = 'sfpay'; box.appendChild(el);
el.innerHTML = `<h2 style="margin-top:0">${esc(tr('طرق الدفع في المتجر'))}</h2><p class="small muted">${esc(tr('يختار المشتري إحدى الطرق التي تقبلها منشأتك. التحويل إلى حساب منشأتك، وتؤكد وصوله من كشف حسابك. لا يأخذ وعد أي مبلغ.'))}</p>
    <label class="row" style="gap:6px"><input type="checkbox" name="cod" style="width:auto" ${has('cod') ? 'checked' : ''} ${dis}> ${esc(tr('الدفع عند الاستلام'))}</label>
    <label class="row" style="gap:6px"><input type="checkbox" name="transfer" style="width:auto" ${has('transfer') ? 'checked' : ''} ${dis}> ${esc(tr('تحويل بنكي'))}</label>
    <div class="fg">${field('الآيبان', inp('iban', v.iban || '', `dir="ltr" maxlength="34" placeholder="SA00 0000 0000 0000 0000 0000" ${dis}`))}${field('البنك', inp('bank', v.bank || '', `maxlength="80" ${dis}`))}${field('اسم صاحب الحساب', inp('holder', v.holder || '', `maxlength="120" ${dis}`))}</div>
    <p class="small muted">${esc(tr('الدفع بالبطاقة غير متاح في المتجر حاليا.'))}</p><div id="sfpe"></div>${mgr ? `<button class="btn pri">${esc(tr('حفظ'))}</button>` : ''}`;
if (!mgr) return;
el.onsubmit = async e => { e.preventDefault(); const f = formData(el), m = ['cod', 'transfer'].filter(k => f[k]);
if (f.iban && !SFX.ibanNorm(f.iban)) return showErr($('#sfpe', el), new Error(tr('تحقق من الآيبان: أرقام التحقق لا تطابق')));
try { await db.rpc('shop_pay_set', { p_company: S.cid, p_methods: m, p_iban: f.iban || null, p_bank: f.bank || null, p_holder: f.holder || null }); toast(tr('تم الحفظ')); } catch (er) { showErr($('#sfpe', el), er); } };
}
async function svSnapCard(page, from, to) {
const rows = await db.get('std_var_snaps', { company_id: 'eq.' + S.cid, order: 'date_to.desc', limit: 60, select: 'id,date_from,date_to,totals,note,by_name,created_at' }).catch(() => []);
const can2 = has('owner', 'admin', 'finance') || can('je'), el = document.createElement('div'); el.className = 'card'; page.appendChild(el);
el.innerHTML = `<div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:8px"><h2 style="margin:0">${esc(tr('الفترات المقفلة'))}</h2>${can2 ? `<button type="button" class="btn" id="svsc">${esc(tr('إقفال هذه الفترة'))}</button>` : ''}</div>
    <p class="small muted">${esc(tr('الإقفال يحفظ تقرير الانحرافات كما هو في نهاية الفترة ولا يتغير بعدها. لا يُرحّل قيد للانحرافات: ترحيلها يغيّر طريقة تقييم المخزون.'))}</p>
    ${tbl([{ t: 'الفترة', h: s => `${fdate(s.date_from)} — ${fdate(s.date_to)}` }, { t: 'المعياري', r: 1, h: s => money((s.totals || {}).std) }, { t: 'الفعلي', r: 1, h: s => money((s.totals || {}).actual) },
{ t: 'الانحراف الكلي', r: 1, h: s => money((s.totals || {}).total) }, { t: 'أقفلها', h: s => `${esc(uT(s.by_name) || '')}<div class="small muted">${x5Time(s.created_at)}</div>` }, { t: '', h: s => `<button type="button" class="btn sm" data-svp="${s.id}">${esc(tr('طباعة'))}</button>` }], rows, { empty: 'لا فترات مقفلة', search: false })}`;
if ($('#svsc', el)) $('#svsc', el).onclick = () => modal(tr('إقفال هذه الفترة'), `<p>${fdate(from)} — ${fdate(to)}</p>${field('ملاحظة', inp('n', '', 'maxlength="300"'), 'wide')}`,
{ onOk: async f => { await db.rpc('std_var_close', { p_company: S.cid, p_from: from, p_to: to, p_note: f.n || null }); toast(tr('أُقفلت الفترة')); route(); } });
$$('[data-svp]', el).forEach(b => b.onclick = async () => { const [s] = await db.get('std_var_snaps', { id: 'eq.' + b.dataset.svp }); if (!s) return;
const t = s.totals || {}, n = document.createElement('div');
n.innerHTML = `<h2>${esc(uN((S.company || {}).name) || '')}</h2><h3>${esc(tr('انحرافات التكلفة المعيارية'))} · ${fdate(s.date_from)} — ${fdate(s.date_to)}</h3>
      <table class="lines"><tbody>${[['المعياري', t.std], ['الفعلي', t.actual], ['انحراف سعر المواد', t.price], ['انحراف كمية المواد', t.usage], ['انحراف كفاءة التشغيل', t.eff], ['انحراف إنفاق التشغيل', t.spend], ['الانحراف الكلي', t.total]].map(([k, x]) => `<tr><td>${esc(tr(k))}</td><td class="num">${money(x)}</td></tr>`).join('')}</tbody></table>
      <table class="lines" style="margin-top:10px"><thead><tr><th>${esc(tr('الأمر'))}</th><th>${esc(tr('الصنف'))}</th><th>${esc(tr('المعياري'))}</th><th>${esc(tr('الفعلي'))}</th><th>${esc(tr('الكلي'))}</th></tr></thead><tbody>
      ${((s.data || {}).rows || []).map(o => `<tr><td class="num">${esc(o.no)}</td><td>${esc(uN(o.name))}</td><td class="num">${money(o.std_total)}</td><td class="num">${money(o.actual)}</td><td class="num">${money(o.total_var)}</td></tr>`).join('')}</tbody></table>
      <p class="small">${esc(tr('أقفلها'))}: ${esc(uT(s.by_name) || '')} · ${x5Time(s.created_at)}${s.note ? ' · ' + esc(uN(s.note)) : ''}</p>`;
printBlock(n, tr('انحرافات التكلفة المعيارية')); });
}
async function snTraceTab(page, head, q) {
const s = (q && q.get('s')) || '', rows = s ? await db.rpc('sn_mo_trace', { p_company: S.cid, p_serial: s }).catch(e => { toast(e.message); return []; }) : [];
page.innerHTML = head + `<form id="sntq" class="row" style="gap:6px;margin-bottom:10px;flex-wrap:nowrap"><input type="search" name="s" dir="ltr" value="${esc(s)}" placeholder="${esc(tr('الرقم التسلسلي'))}" aria-label="${esc(tr('الرقم التسلسلي'))}"><button class="btn">${esc(tr('بحث'))}</button></form>
    <div class="card" id="sntt">${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.serial)}</span>` }, { t: 'المكوّن', h: r => esc(uT(r.item)) }, { t: 'الحركة', h: r => `<span class="badge ${r.dir > 0 ? 'info' : ''}">${esc(tr(r.dir > 0 ? 'صُرف للأمر' : 'أُرجع للمخزون'))}</span>` },
{ t: 'أمر الإنتاج', h: r => `<a href="#/mfgexec/${r.mo}" class="num">${esc(r.mo_no)}</a> ${badge(r.status)}` }, { t: 'المنتج', h: r => `${esc(r.product)}${r.batch ? `<div class="small muted">${esc(tr('الدفعة'))} <span class="num">${esc(r.batch)}</span></div>` : ''}` }, { t: 'التاريخ', h: r => x5Time(r.at) }],
rows, { empty: s ? 'لم يدخل هذا الرقم في أمر إنتاج' : 'اكتب الرقم التسلسلي للمكوّن', search: false })}</div>`;
$('#sntq', page).onsubmit = e => { e.preventDefault(); location.hash = '#/trace?t=sn&s=' + encodeURIComponent(formData(e.target).s.trim()); };
}
async function mfxSnPrep(rows) {
const ids = [...new Set(rows.map(r => r.item).filter(Boolean))];
if (!ids.length) return new Set();
const its = await db.get('items', { id: 'in.(' + ids.join(',') + ')', track_serial: 'is.true', select: 'id' }).catch(() => []);
return new Set(its.map(i => i.id));
}
async function posWhField() {
const ws = (await whList()).filter(w => w.active); if (ws.length < 2) return '';
const mine = await db.rpc('my_wh', { p_company: S.cid }).catch(() => null), def = mine || (ws.find(w => w.is_default) || ws[0]).id;
return field('تبيع الوردية من مستودع', `<select name="wh">${ws.map(w => opt(w.id, whName(w) + (w.is_default ? ' ★' : ''), def)).join('')}</select>`, 'wide');
}
