void 's';
async function quickAct(c, act, days, st) {
if (act === 'approve') { await db.rpc('platform_approve', { p_company: c.company_id, p_status: 'trial', p_days: (st && st.default_trial_days) || 14 }); toast(tr('تم القبول')); }
else if (act === 'suspend') { if (!(await confirmBox(tr('إيقاف المنشأة'), tr('تنقفل كل الأقسام لين تعيد تفعيلها، وبياناتها ما تنحذف.') + ' ' + uN(c.name), tr('إيقاف')))) return; await db.rpc('platform_quick', { p_company: c.company_id, p_action: 'suspend' }); toast(tr('تم الإيقاف')); }
else if (act === 'extend') return extendForm(c, days);
else { await db.rpc('platform_quick', { p_company: c.company_id, p_action: act, p_days: days || null }); toast(tr('تم الحفظ')); }
platformView();
}
function extendForm(c, days) {
const from = (c.status === 'trial' ? c.trial_ends : c.renew_on || c.sub_ends) || today(), base = from > today() ? from : today(), plus = n => new Date(new Date(base + 'T12:00:00Z').getTime() + n * 864e5).toISOString().slice(0, 10);
const d = modal(tr('تمديد') + ': ' + uN(c.name), `<div class="fg">${field('الأيام', `<input type="number" name="days" min="1" max="3660" required value="${esc(days || 7)}">`)}
      ${field('السبب', inp('reason', '', 'required maxlength="300"'), 'wide')}</div><p class="note small">${esc(tr(c.status === 'trial' ? 'تاريخ نهاية التجربة' : 'ينتهي'))}: <span class="num">${esc(from)}</span> ← <b class="num" id="exnew"></b></p>
      <p class="muted small">${esc(tr('يُكتب التمديد وسببه باسمك في سجل الفريق.'))}</p>`, {
ok: 'تمديد', onOk: async f => { await db.rpc('platform_quick', { p_company: c.company_id, p_action: 'extend', p_days: +f.days, p_reason: f.reason }); toast(tr('تم الحفظ')); platformView(); } });
const show = () => { d.querySelector('#exnew').textContent = plus(+d.querySelector('[name=days]').value || 0); };
d.querySelector('[name=days]').oninput = show; show();
}
async function pcSave(c, k, f, d) {
const sc = d.querySelector('[name=scan]'), file = sc && sc.files[0];
if (file && file.size > 10 * 1048576) throw new Error(tr('الملف أكبر من 10 ميجابايت'));
if (file && !/^(application\/pdf|image\/(jpeg|png|webp))$/i.test(file.type)) throw new Error(tr('المرفق صورة أو PDF فقط') + ': ' + file.name);
const id = await db.rpc('platform_contract_save', { p_id: k ? k.id : null, p_company: c.company_id, p_no: f.contract_no, p_kind: f.ckind || 'subscription', p_signed: f.signed_on || null,
p_start: f.starts_on || null, p_end: f.ends_on || null, p_months: f.months ? +f.months : null, p_note: f.cnote || null });
if (file) { const fid = await db.rpc('platform_contract_file_add', { p_contract: id, p_name: file.name, p_mime: file.type, p_data: await blobB64(file) }); fileMove('platform_contract_files', fid); }
return id;
}
async function pStorage(box) {
const s = await db.rpc('platform_storage').catch(() => null); if (!s || !box) return;
const mb = b => (n0(b) / 1048576).toFixed(1), pct = (a, l) => l ? Math.round(n0(a) / 1048576 / n0(l) * 100) : 0;
const dbp = pct(s.db_bytes, s.limit_mb), stp = pct(s.stored_bytes, s.storage_limit_mb), tone = x => x >= 80 ? 'bad' : x >= 60 ? 'wait' : 'ok';
const bar = x => `<div style="height:8px;background:var(--line);border-radius:6px;overflow:hidden;margin:6px 0 2px"><div style="height:100%;width:${Math.min(x, 100)}%;background:${x >= 80 ? 'var(--bad)' : x >= 60 ? '#d4a017' : 'var(--ok)'}"></div></div>`;
const use = c => c.quota ? Math.round(n0(c.pool_bytes || c.bytes) / 1048576 / c.quota * 100) : null;   
box.innerHTML = `<div class="card" style="margin-bottom:14px"><h2>${esc(tr('المساحة: قاعدة البيانات ومخزن الملفات'))}</h2>
    <div class="grid" style="grid-template-columns:repeat(auto-fit,minmax(min(240px,100%),1fr));margin-bottom:10px">
      <div><div class="small muted">${esc(tr('قاعدة البيانات'))} <span class="badge ${tone(dbp)} num">${dbp}%</span></div>${bar(dbp)}<div class="small"><span class="num">${mb(s.db_bytes)}</span> ${esc(trOf())} <span class="num">${s.limit_mb}</span> ${esc(tr('ميجابايت'))}</div></div>
      <div><div class="small muted">${esc(tr('مخزن الملفات'))} <span class="badge ${tone(stp)} num">${stp}%</span></div>${bar(stp)}<div class="small"><span class="num">${mb(s.stored_bytes)}</span> ${esc(trOf())} <span class="num">${s.storage_limit_mb}</span> ${esc(tr('ميجابايت'))}</div></div>
      <div><div class="small muted">${esc(tr('كل الملفات'))}</div><div style="font-size:20px;font-weight:700" class="num">${n0(s.files_n).toLocaleString('en-US')}</div><div class="small">${esc(tr('ملف'))} · <span class="num">${mb(s.files_bytes)}</span> ${esc(tr('ميجابايت'))}${n0(s.waiting) ? ` · <span class="badge wait">${esc(tr('بانتظار النقل'))} <span class="num">${s.waiting}</span></span>` : ''}</div></div></div>
    <p class="muted small" style="margin-top:0">${esc(tr('أحجام وأعداد فقط، بلا أي ملف أو اسم ملف. الملفات تُنقل تلقائيا من قاعدة البيانات إلى مخزن الملفات خلال دقائق من رفعها.'))}</p>
    ${tbl([{ t: 'المنشأة', h: c => esc(uN(c.name)) }, { t: 'عدد الملفات', r: 1, h: c => `<span class="num">${c.n}</span>` }, { t: 'الحجم (ميجابايت)', r: 1, h: c => `<b class="num">${mb(c.bytes)}</b>` },
{ t: 'في المخزن', r: 1, h: c => `<span class="num">${mb(c.stored)}</span>${c.waiting ? ` <span class="small muted">(${esc(tr('بانتظار'))} <span class="num">${c.waiting}</span>)</span>` : ''}` },
{ t: 'من مساحة المخزن', r: 1, h: c => `<span class="num">${s.storage_limit_mb ? (n0(c.bytes) / 1048576 / s.storage_limit_mb * 100).toFixed(1) : 0}%</span>` },
{ t: 'الباقة + الإضافية', r: 1, h: c => c.sub_of ? `<span class="small muted">${esc(tr('ضمن مساحة'))} <span data-nt>${esc(c.sub_of)}</span></span>` : c.plan_gb || n0(c.extra_gb) ? `<span class="num">${c.plan_gb || 0}</span>${n0(c.extra_gb) ? ` + <b class="num">${c.extra_gb}</b>` : ''} ${esc(tr('جيجابايت'))}` : '—' },
{ t: 'حد المنشأة (ميجابايت)', r: 1, h: c => c.quota ? `<span class="num">${c.quota}</span> <span class="badge ${tone(use(c))} num">${use(c)}%</span>` : esc(tr('بلا حد')) },
{ t: '', h: c => pcan('subs') && !c.sub_of ? `<button class="btn sm" data-fx="${c.id}">${esc(tr('مساحة إضافية'))}</button> <button class="btn sm" data-fq="${c.id}">${esc(tr('تحديد'))}</button>` : '' }], s.companies, { empty: 'لا توجد ملفات بعد' })}</div>`;
$$('[data-fx]', box).forEach(b => b.onclick = () => { const c = s.companies.find(x => x.id === b.dataset.fx);
modal(tr('مساحة إضافية') + ' · ' + uN(c.name), `<p class="small muted" style="margin-top:0">${esc(tr('ما اختاره العميل عند الاشتراك أو بعده، كل 50 جيجابايت بـ 49 ريالا شهريا. يصبح حد المنشأة مساحة باقتها مع الإضافية.'))}</p>`
+ field('المساحة الإضافية (جيجابايت)', `<select name="gb">${[0, 50, 100, 150, 200, 300, 500, 1000].map(g => opt(g, g ? '+' + g : tr('بدون'), n0(c.extra_gb))).join('')}</select>`),
{ onOk: async f => { await db.rpc('platform_storage_extra_set', { p_company: c.id, p_gb: +f.gb }); toast(tr('تم الحفظ')); pStorage(box); } }); });
$$('[data-fq]', box).forEach(b => b.onclick = () => { const c = s.companies.find(x => x.id === b.dataset.fq);
modal(tr('حد ملفات المنشأة') + ' · ' + uN(c.name), field('الحد بالميجابايت (فارغ = بلا حد)', inp('mb', c.quota || '', 'type="number" min="1" step="1"')), { onOk: async f => { await db.rpc('platform_file_quota_set', { p_company: c.id, p_mb: f.mb ? +f.mb : null }); toast(tr('تم الحفظ')); pStorage(box); } }); });
}
async function siteDefaults() {
try {
const r = await fetch(new URL('contact.html', SITE_URL)); if (!r.ok) return {};
const doc = new DOMParser().parseFromString(await r.text(), 'text/html');
const telA = doc.querySelector('a[href^="tel:"]'), tel = telA ? telA.getAttribute('href').replace(/\D/g, '') : '';
const t = (el, s) => ((el && el.querySelector(s)) || {}).textContent || '';
return { contact: { phone: tel, email: (doc.querySelector('[data-copy]') || { dataset: {} }).dataset.copy || '' },
faq: [...doc.querySelectorAll('.faq details')].map(d => ({ qa: t(d, 'summary .ar'), qe: t(d, 'summary .en'), aa: t(d, 'p .ar'), ae: t(d, 'p .en') })) };
} catch (e) { return {}; }
}
function adminExportFiles(d) {
const key = d.file_key, links = {}, asked = {};
if (!key) return null;
return async (t, r) => {   
const ids = ((d.tables || {})[t] || []).filter(x => x && x.path && !x.data).map(x => x.id), k = t + ':' + Math.floor(ids.indexOf(r.id) / 100);
if (!asked[k]) { asked[k] = true; const i = Math.floor(ids.indexOf(r.id) / 100) * 100;
const res = await fnCall('files', { action: 'export_files', key, table: t, ids: ids.slice(i, i + 100) }).catch(() => ({}));
(res.files || []).forEach(x => { links[t + ':' + x.id] = x.url; }); }
const u = links[t + ':' + r.id]; if (!u) throw new Error(tr('المرفق غير موجود'));
const res = await fetch(u).catch(() => null); if (!res || !res.ok) throw new Error(tr('تعذّر تحميل المرفق، حاول مرة أخرى'));
return new Uint8Array(await res.arrayBuffer());
};
}
async function adminExportJsonFiles(d, getFile) {
if (!getFile) return;
for (const [t, rows] of Object.entries(d.tables || {})) if (Array.isArray(rows)) for (const r of rows) if (r && r.path && !r.data && 'file_name' in r) {
try { const u = await getFile(t, r); let b = ''; for (let i = 0; i < u.length; i += 0x8000) b += String.fromCharCode.apply(null, u.subarray(i, i + 0x8000)); r.data = btoa(b); }
catch (e) { r.data_missing = true; } }
}
async function adminExport(c) {
const rq = await db.rpc('platform_export_requests', { p_company: c.company_id }).catch(() => []);
const live = rq.find(r => r.status === 'approved' && Date.now() - new Date(r.decided_at) < 48 * 36e5), pend = rq.find(r => r.status === 'pending');
const ST = { pending: 'بانتظار رد المالك', approved: 'وافق المالك', refused: 'رفض المالك', used: 'صُدّرت', withdrawn: 'سُحب' };
const hist = rq.length ? `<details class="small" style="margin-top:8px"><summary>${esc(tr('الطلبات السابقة'))}</summary>${rq.map(r => `<div>${esc(tr(ST[r.status] || r.status))} · <span class="num">${esc(saT(r.requested_at).slice(0, 10))}</span> · ${esc(uN(r.reason))}</div>`).join('')}</details>` : '';
if (live) return modal(tr('تصدير بيانات المنشأة بموافقة المالك'), `<p class="small" style="margin-top:0"><b>${esc(uN(c.name))}</b> · ${esc(tr('وافق'))} ${esc(uT(live.decided_name) || '')} <span class="num">${esc(saT(live.decided_at))}</span></p>
    <p class="small">${esc(uN(live.reason))}</p><p class="small muted">${esc(tr('الموافقة لتصدير واحد خلال 48 ساعة. سلّم الملف للمالك وحده.'))}</p>
    <div class="fg">${field('الصيغة', `<select name="fmt">${opt('zip', tr('ملفات Excel لكل قسم مع المرفقات (ZIP)'), 'zip')}${opt('json', tr('ملف JSON كامل'), 'zip')}</select>`, 'wide')}</div><div id="exprog" hidden></div>${hist}`,
{ ok: tr('تصدير'), onOk: async f => {
const say = expSay($('#exprog')), d = await exportFetch('waad:' + c.company_id + S.session.user.id, () => db.rpc('platform_export_start', { p_company: c.company_id, p_reason: '', p_files: true }), say.rows).catch(e => { say.stop('waad:' + c.company_id + S.session.user.id); throw e; }), base = 'waad-' + (d.company_code || 'company') + '-' + today();
const getFile = adminExportFiles(d); delete d.file_key; say.pack();   
if (f.fmt === 'json') { await adminExportJsonFiles(d, getFile); anSave(exportJson(d), base + '.json'); }
else anSave(await exportZip(d, c.name, getFile), base + '.zip');
toast(tr('تم التصدير، وسيصل المالك إيميل بذلك')); } });
if (pend) return modal(tr('طلب تصدير بانتظار المالك'), `<p class="small" style="margin-top:0"><b>${esc(uN(c.name))}</b> · <span class="num">${esc(saT(pend.requested_at))}</span></p>
    <p class="small">${esc(uN(pend.reason))}</p><p class="small muted">${esc(tr('يرى المالك الطلب في إعدادات المنشأة وتنبيهاته، ويصله إيميل. لا يمكن التصدير قبل موافقته.'))}</p>${hist}`,
{ ok: tr('سحب الطلب'), onOk: async () => { await db.rpc('platform_export_withdraw', { p_id: pend.id }); toast(tr('سُحب الطلب')); } });
modal(tr('طلب موافقة المالك على تصدير بياناته'), `<p class="small" style="margin-top:0">${esc(tr('لا يُصدَّر شيء إلا بموافقة مالك المنشأة من داخل وعد. اكتب السبب كما سيقرؤه.'))} <b>${esc(uN(c.name))}</b></p>
    <div class="fg">${field('السبب', `<textarea name="reason" rows="2" maxlength="300" required placeholder="${esc(tr('مثلا: طلبتَ اليوم بالهاتف نسخة كاملة من بياناتك'))}"></textarea>`, 'wide')}</div>${hist}`,
{ ok: tr('أرسل الطلب للمالك'), onOk: async f => {
if ((f.reason || '').trim().length < 5) throw new Error('اكتب سبب التصدير كما سيقرؤه المالك');
await db.rpc('platform_export_request', { p_company: c.company_id, p_reason: f.reason }); toast(tr('أُرسل الطلب، وتقدر تصدّر بعد موافقة المالك')); } });
}
async function platGroupCard(box, page, c) {
const g = await db.rpc('platform_group_of', { p_company: c.company_id }).catch(() => null); if (!g || !box) return;
const me = g.companies.find(x => x.id === c.company_id) || {}, full = g.max == null || g.covered >= g.max, ed = pcan('subs');
const lead = g.lead === c.company_id, others = g.lead && !lead && g.covered > 1;
box.hidden = false;
box.innerHTML = `<h2>${esc(tr('اشتراك المجموعة'))}: <span data-nt>${esc(g.name)}</span></h2>
    <p class="muted small" style="margin-top:0">${esc(tr('اكتب عدد المنشآت المتفق عليه في العقد، ومعها المنشأة التي تدفع. الفرعية التي يضيفها المالك ضمن العدد تعمل فورا بباقة المجموعة وتاريخ نهايتها، والزائدة تنتظر قبولك. مساحة الملفات وحد الموظفين مشتركة بينها كلها، ولا تزيد بإضافة فرعية.'))}</p>
    ${me.covered ? `<p><span class="badge ok">${esc(tr('ضمن اشتراك المجموعة'))}</span> ${esc(tr('تدفع عنها'))} <a href="#/company/${esc(g.lead)}" data-nt>${esc(g.lead_name || '')}</a></p>`
: others ? `<p>${esc(tr('تدفع عن المجموعة'))} <a href="#/company/${esc(g.lead)}" data-nt>${esc(g.lead_name || '')}</a></p>`
: !ed ? '' : g.can_lead ? `<form id="pgf" class="row" style="gap:8px;flex-wrap:wrap;align-items:flex-end">${field('عدد المنشآت المتفق عليه (فارغ = كل فرعية تنتظر قبولك)', inp('max', g.max ?? '', 'type="number" min="1" max="100"'))}<button class="btn pri" id="pgb">${esc(tr('حفظ'))}</button></form><div id="pge"></div>`
: `<p class="note small">${esc(tr('فعّل اشتراك المنشأة التي تدفع بباقة «مؤسسات»، ثم حدد العدد من صفحتها.'))}</p>`}
    ${g.max ? `<p class="small">${esc(tr('مشمول الآن'))} <b class="num">${g.covered}</b> ${esc(tr('من أصل'))} <b class="num">${g.max}</b></p>
      <dl class="pdl" id="pgbill" style="margin-bottom:12px"><dt>${esc(tr('موظفو المنشآت المشمولة'))}</dt><dd><b class="num">${g.employees}</b>${g.included ? ` · ${esc(tr('المشمول في الباقة'))} <span class="num">${g.included}</span>` : ''}</dd>
        ${g.month != null ? `<dt>${esc(tr('السعر الشهري حسب عدد الموظفين'))}</dt><dd><b class="num">${money0(g.month)}</b>${g.included && g.employees > g.included ? ` · <span class="badge warn">${esc(tr('موظفون إضافيون'))} <span class="num">${g.employees - g.included}</span> × <span class="num">${money0(g.extra)}</span></span>` : ''}</dd>` : ''}
        <dt>${esc(tr('مساحة الملفات المشتركة'))}</dt><dd><span class="num">${(n0(g.bytes) / 1073741824).toFixed(2)}</span>${g.limit_mb ? ` ${esc(tr('من أصل'))} <span class="num">${+(g.limit_mb / 1024).toFixed(1)}</span>` : ''} ${esc(tr('جيجابايت'))}</dd></dl>` : ''}
    ${tbl([{ t: 'المنشأة', h: x => `<a href="#/company/${esc(x.id)}" data-nt>${esc(x.name)}</a>${x.lead ? ` <span class="badge info">${esc(tr('تدفع عن المجموعة'))}</span>` : ''}` },
{ t: 'الحالة', h: x => { const [t, k] = SUB_ST[x.status] || [x.status || '—', '']; return `<span class="badge ${k}">${esc(tr(t))}</span>${x.covered ? ` <span class="small muted">${esc(tr('ضمن اشتراك المجموعة'))}</span>` : ''}`; } },
{ t: '', h: x => !ed || x.lead || !g.lead ? '' : x.covered ? `<button type="button" class="btn sm" data-pgu="${esc(x.id)}">${esc(tr('فصل باشتراك مستقل'))}</button>` : full ? '' : `<button type="button" class="btn sm pri" data-pgc="${esc(x.id)}">${esc(tr('ضم لاشتراك المجموعة'))}</button>` }], g.companies, {})}`;
if (me.covered) ['#csub', '#cplan', '#cpay', '[data-q=extend]'].forEach(s => $$(s, page).forEach(b => b.hidden = true));   
if ($('#pgf', box)) $('#pgf', box).onsubmit = async e => { e.preventDefault(); const f = formData(e.target);
try { await busy($('#pgb', box), () => db.rpc('platform_group_set', { p_company: c.company_id, p_max: f.max ? +f.max : null })); toast(tr('تم الحفظ')); platformView(); } catch (er) { showErr($('#pge', box), er); } };
const nm = i => (g.companies.find(x => x.id === i) || {}).name || '';
$$('[data-pgc]', box).forEach(b => b.onclick = async () => { if (!(await confirmBox(tr('ضم لاشتراك المجموعة'), nm(b.dataset.pgc) + ': ' + tr('تأخذ باقة المجموعة وتاريخ نهايتها بدل اشتراكها الحالي، وتُحسب من العدد المتفق عليه.'), tr('ضم')))) return;
try { await db.rpc('platform_group_cover', { p_company: b.dataset.pgc }); toast(tr('تم الحفظ')); platformView(); } catch (e) { toast(e.message); } });
$$('[data-pgu]', box).forEach(b => b.onclick = async () => { if (!(await confirmBox(tr('فصل باشتراك مستقل'), nm(b.dataset.pgu) + ': ' + tr('تبقى تعمل بالباقة والتاريخ نفسهما باشتراك مستقل ومساحة خاصة بها، ثم تعدّله أنت.'), tr('فصل')))) return;
try { await db.rpc('platform_group_uncover', { p_company: b.dataset.pgu }); toast(tr('تم الحفظ')); platformView(); } catch (e) { toast(e.message); } });
}
const QT_ST = { queued: ['بانتظار الإرسال', 'wait'], sent: ['أُرسل', 'ok'], failed: ['فشل الإرسال', 'bad'], shared: ['سُلّم ملفا', 'ok'], ready: ['لم يُرسل بعد', 'wait'] };
async function signImg(file) {
const url = URL.createObjectURL(file);
try {
const im = new Image(); await new Promise((ok, no) => { im.onload = ok; im.onerror = () => no(new Error(tr('تعذّر قراءة الصورة'))); im.src = url; });
const k = Math.min(1, 640 / (im.naturalWidth || 640), 360 / (im.naturalHeight || 360)), w = Math.max(1, Math.round((im.naturalWidth || 640) * k)), h = Math.max(1, Math.round((im.naturalHeight || 360) * k));
const c = document.createElement('canvas'); c.width = w; c.height = h; const g = c.getContext('2d'); g.drawImage(im, 0, 0, w, h);
const px = g.getImageData(0, 0, w, h), a = px.data, at = (x, y) => (y * w + x) * 4, cs = [at(0, 0), at(w - 1, 0), at(0, h - 1), at(w - 1, h - 1)], low = o => Math.min(a[o], a[o + 1], a[o + 2]);
if (cs.every(o => a[o + 3] > 250)) { const pb = Math.min(...cs.map(low));   
if (pb > 120) for (let o = 0; o < a.length; o += 4) a[o + 3] = Math.round(255 * Math.max(0, Math.min(1, (pb - 12 - low(o)) / 50))); }
g.putImageData(px, 0, 0); const d = c.toDataURL('image/png'); if (d.length > 400000) throw new Error(tr('الصورة غير صالحة أو كبيرة: ارفع صورة PNG أو JPG')); return d;
} finally { URL.revokeObjectURL(url); }
}
async function quoteShare(no) {
const q = Object.assign(await db.rpc('platform_quote_doc', { p_no: no }), { logo: LOGO_L, contact: await wdContact() });
return paperShare({ title: tr('عرض سعر') + ' ' + no, html: quoteDoc(q), lang: q.lang, kind: 'quote', send: ['quote', no], c: { who: q.company_name, no, until: q.expires_on, to: q.to_name }, email: q.to_email, phone: q.to_phone, done: () => db.rpc('platform_quote_handed', { p_no: no }).then(() => platformView()).catch(() => {}) });
}
const WD_LANG = { ar: 'عربي', en: 'إنجليزي', both: 'عربي وإنجليزي' };
async function paperShare({ title, html, lang, langs, draw, land, kind, send, c = {}, email, phone, done }) {   
const of = send ? await db.rpc('platform_offer_get').catch(() => ({})) : {}, sup = !!(S.pme && S.pme.super), own = {}; let way = LS.get('waad.sendby') === 'wa' ? 'wa' : 'mail', T = null, blob = null, turn = 0;
const node = () => { const n = document.createElement('div'); n.innerHTML = html; if (n.firstElementChild.classList.contains('winv')) return n.firstElementChild; n.className = 'pdoc'; if (land) n.dataset.land = '1'; return n; };
const d = modal(title, `<div class="qed"><div>${langs ? field('لغة المستند', `<select id="qlg">${langs.map(k => opt(k, tr(WD_LANG[k]), lang)).join('')}</select>`) : ''}
      ${field('اسم الملف', `<input id="qfn" dir="auto" maxlength="160">`)}
      ${send ? `<div class="ptabs pfil" style="margin:12px 0 6px" role="group" aria-label="${esc(tr('طريقة الإرسال'))}"><button type="button" class="btn sm" data-way="mail">${esc(tr('إيميل'))}</button> <button type="button" class="btn sm" data-way="wa">${esc(tr('واتساب'))}</button></div>
      <div data-box="mail">${field('إيميل المستلم', `<input id="qto" type="email" dir="ltr" maxlength="200">`)}${field('عنوان الرسالة', `<input id="qsj" maxlength="200">`)}${field('نص الرسالة', `<textarea id="qbd" rows="10" maxlength="4000"></textarea>`)}
        <div class="row" style="margin-top:10px"><button type="button" class="btn pri" id="qml">${esc(tr('أرسل بالإيميل والملف مرفق'))}</button></div><p class="muted small">${esc(tr('يخرج من بريد وعد، والرد يصل إليه.'))}</p></div>
      <div data-box="wa">${field('جوال المستلم', `<input id="qph" type="tel" dir="ltr" maxlength="20">`)}${field('نص الرسالة', `<textarea id="qmsg" rows="10" maxlength="4000"></textarea>`)}
        <div class="row" style="margin-top:10px"><button type="button" class="btn pri" id="qfs" hidden>${esc(tr('شارك الملف والنص'))}</button><a class="btn wa" id="qfw" target="_blank" rel="noopener">${esc(tr('افتح واتساب بالنص'))}</a></div><p class="muted small" id="qhow">${esc(tr('حمّل الملف، ثم افتح واتساب وأرفقه في المحادثة.'))}</p></div>
      ${sup ? `<button type="button" class="btn sm" id="qkeep">${esc(tr('احفظ النص لهذا النوع من المستندات'))}</button>` : ''}<div id="qlog"></div>` : ''}
      <p id="qst1" role="status" style="margin-top:12px"></p><div class="row"><button type="button" class="btn" id="qfd" disabled>${esc(tr('حمّل الملف'))}</button><button type="button" class="btn" id="qfp">${esc(tr('طباعة'))}</button></div></div><div class="qpv"><div id="qsh">${html}</div></div></div>`, { wide: true });
const q = k => d.querySelector(k), fn = q('#qfn'), file = () => (paperClean(fn.value) || 'Waad') + '.pdf', tl = () => lang === 'en' ? 'en' : 'ar', key = () => 'm_' + kind + '_' + tl(), digits = () => { const p = q('#qph').value.trim(); return p ? telTo(p).replace(/\D/g, '') : ''; };
const link = () => { q('#qfw').href = 'https://wa.me/' + digits() + '?text=' + encodeURIComponent(q('#qmsg').value); };

const words = () => { if (!own.fn) fn.value = kind ? paperName(kind, lang, c.who, c.no) : title; if (!send) return; T = paperText(kind, tl(), c, (of.txt || {})[key()]); if (!own.sj) q('#qsj').value = T.subject; if (!own.bd) q('#qbd').value = T.mail; if (!own.ms) q('#qmsg').value = T.wa; ['#qsj', '#qbd', '#qmsg'].forEach(k => { q(k).dir = tl() === 'en' ? 'ltr' : 'rtl'; }); link(); };
const show = () => { d.querySelectorAll('[data-box]').forEach(b => b.hidden = b.dataset.box !== way); d.querySelectorAll('[data-way]').forEach(b => { b.classList.toggle('pri', b.dataset.way === way); b.setAttribute('aria-pressed', b.dataset.way === way); }); };
const st = q('#qst1'), save = q('#qfd'), gone = () => { if (done) { const f = done; done = null; f(); } };
const print = () => { const n = node(); d.close(); printWith(n, land ? '@page{size:A4 landscape;margin:8mm}' : '@page{size:A4 portrait;margin:12mm}'); }; q('#qfp').onclick = print;
save.onclick = () => { if (blob) { anSave(blob, file()); gone(); } }; fn.oninput = () => { own.fn = 1; };
const make = async () => { const me = ++turn; blob = null; save.disabled = true; if (send) q('#qfs').hidden = true; st.textContent = tr('نجهّز ملف PDF…');
try { const b = await pdfBlob(node(), fn.value); if (me !== turn) return; blob = b; save.disabled = false; st.textContent = tr('الملف جاهز.');
if (send && typeof File === 'function' && navigator.canShare && navigator.canShare({ files: [new File([b], 'a.pdf', { type: 'application/pdf' })] })) { q('#qfs').hidden = false; q('#qhow').textContent = tr('«شارك الملف والنص» يفتح قائمة المشاركة: اختر واتساب ثم العميل. أو حمّل الملف وأرفقه بنفسك.'); }
} catch (e) { if (me === turn) st.textContent = tr('تعذر إنشاء PDF في هذا المتصفح، استخدم «طباعة» ثم «حفظ بصيغة PDF»'); } };
if (send) {
q('#qto').value = email || ''; q('#qph').value = phone || ''; q('#qph').oninput = link; q('#qsj').oninput = () => { own.sj = 1; }; q('#qbd').oninput = () => { own.bd = 1; }; q('#qmsg').oninput = () => { own.ms = 1; link(); };
d.querySelectorAll('[data-way]').forEach(b => b.onclick = () => { way = b.dataset.way; LS.set('waad.sendby', way); show(); }); show();
q('#qfw').addEventListener('click', gone); q('#qfs').onclick = () => navigator.share({ files: [new File([blob], file(), { type: 'application/pdf' })], text: q('#qmsg').value }).then(gone).catch(() => {});
const log = async () => { const v = await db.rpc('platform_paper_log', { p_kind: send[0], p_ref: send[1] }).catch(() => []), el = q('#qlog'); if (!el) return; el.innerHTML = v.length ? `<h3 style="margin:12px 0 4px">${esc(tr('أُرسل بالإيميل إلى'))}</h3>` + v.map(m => `<div class="small"><span dir="ltr" data-nt>${esc(m.email)}</span> · <span class="num">${esc(saT(m.at).slice(0, 16))}</span> <span class="badge ${QT_ST[m.status][1]}">${esc(tr(QT_ST[m.status][0]))}</span>${m.status === 'failed' ? ` <button type="button" class="btn sm" data-pr="${esc(m.id)}">${esc(tr('إعادة الإرسال'))}</button>` : ''}</div>`).join('') : '';
el.querySelectorAll('[data-pr]').forEach(b => b.onclick = () => busy(b, () => db.rpc('platform_paper_retry', { p_id: b.dataset.pr }).then(log).catch(e => toast(e.message)))); };
q('#qml').onclick = ev => busy(ev.target, async () => { try { await db.rpc('platform_paper_send', { p: { kind: send[0], ref: send[1], lang, email: q('#qto').value, subject: q('#qsj').value, body: q('#qbd').value, file: fn.value } }); toast(tr('الرسالة في طريقها إلى') + ' ' + q('#qto').value.trim()); await log(); } catch (e) { showErr($('#merr', d), e); } });
if (q('#qkeep')) q('#qkeep').onclick = ev => busy(ev.target, async () => { const old = (of.txt || {})[key()] || {}, sj = [['who', c.who], ['no', c.no], ['until', c.until]].reduce((t, [k, v]) => v && String(v).length > 2 ? t.split(v).join('{' + k + '}') : t, q('#qsj').value), keep = Object.assign({}, old, way === 'mail' ? { subject: sj, mail: paperKeep(q('#qbd').value, lang, c) } : { wa: paperKeep(q('#qmsg').value, lang, c) });
try { await db.rpc('platform_offer_set', { p: { txt: { [key()]: keep } } }); of.txt = Object.assign({}, of.txt, { [key()]: keep }); toast(tr('تم الحفظ')); } catch (e) { toast(e.message); } });
log();
}
if (langs) q('#qlg').onchange = ev => { lang = ev.target.value; html = draw(lang); q('#qsh').innerHTML = html; wdFit(d); words(); make(); };
words(); wdFit(d); await make();
}
const paperClean = s => xClean(String(s || '')).replace(/[\\/:*?"<>|]+/g, ' ').replace(/(\.pdf)+$/i, '').replace(/\s+/g, ' ').trim();
const wdFit = d => d.querySelectorAll('#qsh>.wd,#qsh>.wd2,#qsh>.winv').forEach(e => { const w = parseFloat(e.style.width) || 704, r = e.closest('.qpv').clientWidth; if (w && r) e.style.zoom = Math.min(1, (r - 2) / w).toFixed(3); });
async function quotesBox(box, arg, all) {
if (!box || !qtCan()) return; const v = await db.rpc('platform_quotes_of', arg).catch(() => []); if (!v.length) return;
box.innerHTML = `<h3 style="margin:14px 0 6px">${esc(tr('عروض الأسعار'))}</h3>` + tbl([{ t: 'الرقم', h: q => `<span class="num">${esc(q.no)}</span><div class="small muted num">${esc(saT(q.at).slice(0, 10))}</div>` }, ...(all ? [{ t: 'المنشأة', h: q => `<span data-nt>${esc(uN(q.company))}</span>` }] : []), { t: 'الباقة', h: q => `${esc(uN(q.plan))}<div class="small muted"><span class="num">${q.employees}</span> ${esc(tr('موظف'))}</div>` },
{ t: 'الإجمالي للسنة', r: 1, h: q => money0(q.total) }, { t: 'ساري حتى', h: q => `<span class="num">${esc(q.expires)}</span>` }, { t: 'الحالة', h: q => `<span class="badge ${QT_ST[q.status][1]}">${esc(tr(QT_ST[q.status][0]))}</span>${q.status === 'failed' ? ` <button type="button" class="btn sm" data-qr="${esc(q.id)}">${esc(tr('إعادة الإرسال'))}</button>` : ''}` },
{ t: 'الملف', h: q => `<button type="button" class="btn sm" data-qo="${esc(q.no)}">${esc(tr('افتح العرض'))}</button>` }], v, all ? { cards: true } : { search: false });
$$('[data-qr]', box).forEach(b => b.onclick = async () => { try { await db.rpc('platform_quote_retry', { p_id: b.dataset.qr }); box.innerHTML = ''; quotesBox(box, arg, all); } catch (e) { toast(e.message); } });
box.onclick = ev => { const b = ev.target.closest('[data-qo]'); if (b) busy(b, () => quoteShare(b.dataset.qo).catch(e => toast(e.message))); };
}
async function srForm(r) {
const [team, cos] = await Promise.all([db.rpc('platform_team').catch(() => []), db.rpc('platform_companies').catch(() => [])]), dt = (n, v, t) => `<input type="${t}" name="${n}" value="${esc(v || '')}">`;
const mine = cos.filter(c => !c.sandbox_of), same = r.became_company || (mine.find(c => (c.owner_email || '').toLowerCase() === r.email) || {}).company_id || '';
const d = modal(uT(r.company), `<p class="small muted" style="margin-top:0"><span data-nt>${esc(r.name)}${r.job ? ' · ' + esc(r.job) : ''}</span> · <span class="num" dir="ltr">${esc(r.phone)}</span> · <span dir="ltr">${esc(r.email)}</span></p>
    <p>${esc(tr(SR_KIND[r.kind]))} · <span class="num" dir="ltr">${esc(r.size)}</span> ${esc(tr('موظف'))}${(r.needs || []).length ? '<br>' + esc(tr('يحتاج')) + ': ' + r.needs.map(k => esc(tr(SR_NEED[k] || k))).join('، ') : ''}</p>
    ${r.note ? `<div class="card" style="padding:10px 12px" data-nt>${esc(r.note)}</div>` : ''}
    <div class="row" style="gap:8px;flex-wrap:wrap;margin:8px 0">${qtCan() && !['won', 'lost'].includes(r.status) ? `<button type="button" class="btn sm pri" id="srq">${esc(tr('إرسال عرض السعر'))}</button>` : ''} ${phoneBtns(r.phone)} ${mailBtns(r.email, r.lang && r.lang !== 'ar' ? 'Waad: your request' : 'وعد: ' + SR_KIND[r.kind])}</div><div id="srqs"></div>
    <div class="fg">${field('الحالة', `<select name="status">${Object.entries(SR_ST).map(([k, v]) => opt(k, tr(v[0]), r.status)).join('')}</select>`)}
      ${field('المسؤول', `<select name="assigned"><option value="">—</option>${team.filter(m => m.username).map(m => opt(m.username, m.username, r.assigned)).join('')}</select>`)}
      <div data-on="demo quoted won">${field('موعد العرض', dt('demo_at', r.demo_at ? saT(r.demo_at).slice(0, 16).replace(' ', 'T') : '', 'datetime-local'))}</div>
      <div data-on="quoted won">${field('قيمة العرض في السنة، شاملة الضريبة', `<input type="number" name="quote_amount" min="1" step="0.01" value="${esc(r.quote_amount || '')}">`)}</div>
      <div data-on="quoted won">${field('تاريخ إرسال العرض', dt('quote_on', r.quote_on, 'date') + `<div class="small muted">${esc(tr('زر «إرسال عرض السعر» يعبئها وحده. اكتبها هنا فقط لعرض أرسلته من خارج وعد.'))}</div>`)}</div>
      <div data-on="lost">${field('سبب عدم الاتفاق', `<select name="lost_why"><option value="">${esc(tr('اختر…'))}</option>${Object.entries(SR_LOST).map(([k, t]) => opt(k, tr(t), r.lost_why)).join('')}</select>`)}</div>
      <div data-on="won">${field('منشأته في وعد', `<select name="became"><option value="">${esc(tr('لم يسجّل بعد'))}</option>${mine.map(c => opt(c.company_id, uN(c.name), same)).join('')}</select>`)}</div>
      <div data-on="new contacted demo quoted">${field('الخطوة القادمة', inp('next_step', r.next_step, 'maxlength="300"'))}</div>
      <div data-on="new contacted demo quoted">${field('موعدها', dt('next_on', r.next_on, 'date'))}</div>
      ${field('ملاحظة للفريق', `<textarea name="note" rows="3" maxlength="1000">${esc(r.staff_note || '')}</textarea>`, 'wide')}</div><div id="srsteps"></div>`, {
wide: true, ok: 'حفظ', onOk: async f => {
await db.rpc('platform_site_request_save', { p_id: r.id, p: { status: f.status, assigned: f.assigned || null, demo_at: f.demo_at || null, quote_amount: f.quote_amount || null, quote_on: f.quote_on || null, next_step: f.next_step || null, next_on: f.next_on || null,
lost_why: f.lost_why || null, became: f.became || null, note: f.note || null } }); toast(tr('تم الحفظ')); platformView(); } });
bindCopy(d); quotesBox(d.querySelector('#srqs'), { p_request: r.id });
if (d.querySelector('#srq')) d.querySelector('#srq').onclick = () => { const n = /(\d+)\D*$/.exec(r.size || ''); d.close(); quoteForm({ request: r.id, name: r.name, company_name: r.company, email: r.email, phone: r.phone, lang: r.lang, employees: n ? +n[1] : '' }).catch(e => toast(e.message)); };
const sel = d.querySelector('[name=status]'), on = () => d.querySelectorAll('[data-on]').forEach(x => { x.hidden = !x.dataset.on.split(' ').includes(sel.value); });
sel.onchange = on; on();
db.rpc('platform_site_request_steps', { p_id: r.id }).then(v => { const el = d.querySelector('#srsteps'); if (el && v.length) el.innerHTML = `<h3 style="margin:14px 0 6px">${esc(tr('خطوات الطلب'))}</h3>`
+ v.map(x => `<div class="pnote"><div class="small muted"><span class="num">${esc(saT(x.at))}</span> · <span dir="ltr">${esc(x.by || '')}</span></div><div>${plChanges({ area: 'site_requests', act: 'edit', ch: x.ch })}</div></div>`).join(''); }).catch(() => {});
}
const SRV_JOB_N = { notify: 'الإشعارات والبريد (كل 10 دقائق)', backup: 'النسخ الاحتياطي (كل 6 ساعات)' }, SRV_SRC_N = { rpc: 'دالة', edge: 'دالة طرفية', cron: 'المؤقت', job: 'مهمة' };
async function srvErrBox(page, n) {
const x = await db.rpc('platform_server_errors', { p_days: n }), el = document.createElement('div'), ago = t => t ? Math.round((Date.now() - new Date(t)) / 60000) : null;
el.innerHTML = `<h2 style="margin-top:22px">${esc(tr('أخطاء الخادم'))}</h2><p class="muted small">${esc(tr('اسم الدالة ورمز الخطأ فقط، بلا بيانات المنشآت. التنبيه يصل للفريق عند ارتفاعها.'))}</p>
    ${tbl([{ t: 'المصدر', h: r => esc(tr(SRV_SRC_N[r.src] || r.src)) }, { t: 'الدالة', h: r => `<span dir="ltr" class="small">${esc(r.fn)}</span>` }, { t: 'الرمز', h: r => `<span dir="ltr" class="num">${esc(r.code)}</span>` },
{ t: 'عدد المرات', r: 1, h: r => r.times }, { t: 'مستخدمين', r: 1, h: r => r.users }, { t: 'منشآت', r: 1, h: r => r.companies },
{ t: 'آخر مرة', h: r => `<span class="num">${esc(saT(r.last_at))}</span>` }], x.errors || [], { empty: 'لا توجد أخطاء في هذه الفترة 👌' })}
    <h2 style="margin-top:22px">${esc(tr('آخر تشغيل للمهام'))}</h2>
    ${tbl([{ t: 'المهمة', h: b => esc(tr(SRV_JOB_N[b.job] || b.job)) }, { t: 'آخر تشغيل', h: b => { const m = ago(b.last_at); return `<span class="badge ${m > (b.job === 'backup' ? 420 : 30) ? 'bad' : 'ok'} num">${m}</span> ${esc(tr('دقيقة'))}`; } },
{ t: 'النتيجة', h: b => `<span class="badge ${b.status === 'success' ? 'ok' : 'bad'}">${esc(tr(b.status === 'success' ? 'نجح' : 'فشل'))}</span>` }, { t: 'مرات التشغيل', r: 1, h: b => b.runs }], x.beats || [], { empty: 'لم تُسجّل أي مهمة بعد' })}`;
page.appendChild(el);
}
async function invSettings() { const v = await db.rpc('platform_invoice_settings') || {};
modal(tr('بيانات فواتير وعد'), `<div class="fg">${field('اسم البائع (كما في السجل التجاري)', inp('inv_name', v.inv_name, 'maxlength="120"'))}${field('اسم الشركة بالإنجليزية', inp('inv_name_en', v.inv_name_en, 'maxlength="120" dir="ltr"'))}${field('الرقم الضريبي (فارغ = غير مسجل في الضريبة)', inp('inv_vat', v.inv_vat, 'inputmode="numeric" maxlength="15"'))}
      ${field('السجل التجاري', inp('inv_cr', v.inv_cr, 'maxlength="30"'))}${field('نسبة الضريبة %', inp('inv_vat_rate', v.inv_vat_rate == null ? 15 : v.inv_vat_rate, 'type="number" min="0" max="100" step="0.01"'))}
      ${field('العنوان', inp('inv_address', v.inv_address, 'maxlength="200"'), 'wide')}</div>
      <p class="muted small">${esc(tr('مع الرقم الضريبي تصبح كل فاتورة فاتورة ضريبية: المبلغ المدفوع شامل الضريبة، وعليها رمز QR. بدونه تصدر فاتورة عادية بلا ضريبة. كل دفعة تُسجَّل تأخذ رقما متسلسلا W-السنة-الرقم، ويراها مالك المنشأة في إعداداته.'))}</p>`,
{ onOk: async f => { await db.rpc('platform_invoice_settings_set', { p: f }); toast(tr('تم الحفظ')); } });
}
async function wdForm(kind, x = {}) {   
const [of, iv, ct] = await Promise.all([db.rpc('platform_offer_get'), db.rpc('platform_invoice_settings'), wdContact()]), sg = of.sign || {}, has = !!(sg.sign_img || sg.stamp_img), sup = !!(S.pme && S.pme.super), v0 = x.data || {}, money_ = kind === 'receipt' || kind === 'payment', i2 = iv || {};
const T = (n, l, ex = '') => field(l, inp(n, v0[n] || '', 'maxlength="200" ' + ex)), lock = x.payment ? 'readonly' : '';
const own = kind === 'agreement' ? T('start', 'بداية الاشتراك', 'type="date"') + T('term', 'المدة') + T('plan', 'الباقة') + T('employees', 'عدد الموظفين', 'inputmode="numeric"') + T('quote', 'رقم عرض السعر', 'dir="ltr"') + T('cr', 'السجل التجاري للعميل', 'dir="ltr"') + T('city', 'المدينة') + T('rep', 'اسم ممثل العميل') + T('rep_title', 'صفته') + T('phone', 'جوال العميل (واتساب)', 'type="tel" dir="ltr"')
: kind === 'thanks' ? field('سبب الشكر', `<textarea name="being" rows="2" maxlength="160">${esc(v0.being || '')}</textarea>`, 'wide') + T('ar_for', 'عبارة التقدير') + T('en_for', 'عبارة التقدير بالإنجليزية', 'dir="ltr"')
: field('المبلغ (ريال)', inp('amount', x.amount || '', `type="number" min="0.01" step="0.01" required ${lock}`)) + field('وذلك مقابل', inp('being', v0.being || '', 'maxlength="200"'), 'wide') + field('طريقة الدفع', `<select name="method">${[['transfer', 'تحويل بنكي'], ['cash', 'نقدا'], ['check', 'شيك'], ['card', 'بطاقة']].map(([k, t]) => opt(k, tr(t), v0.method || 'transfer')).join('')}</select>`) + T('ref', 'رقم الحوالة أو الشيك', 'dir="ltr"') + T('bank', 'البنك');
const d = modal(tr(WD_K[kind]), `<div class="qed"><div><div class="fg">${field(kind === 'receipt' ? 'استلمنا من' : kind === 'payment' ? 'صُرف إلى' : kind === 'thanks' ? 'اسم المكرّم' : 'اسم العميل', inp('party', x.party || '', 'maxlength="200" required'), 'wide')}
      ${field('لغة المستند', `<select name="lang">${Object.entries(WD_LANG).map(([k, t]) => opt(k, tr(t), 'both')).join('')}</select>`)}${field('التاريخ', `<input type="date" name="doc_on" value="${esc(x.on || today())}"${money_ ? ` max="${today()}"` : ''}>`)}${own}</div>
      ${sup ? `<label class="row" style="margin-top:12px"><input type="checkbox" name="signed"${has ? ' checked' : ' disabled'}> <span>${esc(tr('ضع الختم والتوقيع على هذا المستند'))}</span></label>${has ? '' : `<p class="muted small">${esc(tr('ارفع الختم والتوقيع مرة واحدة من «عرض سعر جديد»، ثم يظهران هنا.'))}</p>`}` : ''}
      <p class="muted small">${esc(tr('اللغة تغير العناوين الثابتة. اكتب الأسماء والبيانات باللغة التي تريدها.'))}</p><p class="muted small">${esc(tr('يأخذ المستند رقما متسلسلا عند حفظه، ولا يتغير بعدها. إن أخطأت ألغه وأصدر غيره.'))}</p></div><div class="qpv"><div class="small muted">${esc(tr('هذا شكل المستند'))}</div><div id="qsh"></div></div></div>`, { wide: true, ok: 'حفظ وتجهيز الملف', onOk: async () => {
const r = read(), no = await db.rpc('platform_doc_save', { p: Object.assign(r, { kind, payment: x.payment || null }) }); platformView(); setTimeout(() => wdOpen(no).catch(e => toast(e.message)), 0); } });
const val = k => { const e = d.querySelector(`[name=${k}]`); return e ? (e.type === 'checkbox' ? e.checked : e.value.trim()) : ''; }, KEYS = ['lang', 'being', 'method', 'ref', 'bank', 'ar_for', 'en_for', 'start', 'term', 'plan', 'employees', 'quote', 'cr', 'city', 'rep', 'rep_title', 'phone'];
const read = () => ({ party: val('party'), doc_on: val('doc_on'), amount: val('amount') || null, signed: !!val('signed'), data: Object.fromEntries(KEYS.filter(k => val(k)).map(k => [k, val(k)])) });
const draw = () => { const r = read(); d.querySelector('#qsh').innerHTML = waadDoc({ kind, no: '', on: r.doc_on, party: r.party, amount: r.amount, data: r.data, seller: { name: i2.inv_name, name_en: i2.inv_name_en, cr: i2.inv_cr, address: i2.inv_address }, sign: r.signed ? sg : null }, LOGO_L, ct); wdFit(d); };
d.querySelectorAll('.qed input,.qed select,.qed textarea').forEach(e => e.addEventListener('input', draw)); draw();
}
async function wdOpen(no) {
const [v, ct] = await Promise.all([db.rpc('platform_doc_get', { p_no: no }), wdContact()]), t = WD_K[v.kind];
const lang = (v.data || {}).lang || 'both', draw = l => waadDoc(Object.assign({}, v, { lang: l }), LOGO_L, ct);
return paperShare({ title: tr(t) + ' ' + no, html: draw(lang), langs: ['ar', 'en', 'both'], lang, draw, land: v.kind === 'thanks', kind: v.kind, send: v.void ? null : ['doc', no], c: { who: v.party, no }, phone: (v.data || {}).phone || '' });
}
async function wdSample(tax) {
const [iv, ct] = await Promise.all([db.rpc('platform_invoice_settings'), wdContact()]), i2 = iv || {}, rate = +i2.inv_vat_rate || 15, total = 12990, net = tax ? Math.round(total / (1 + rate / 100) * 100) / 100 : total;
const v = { tax, rate, no: 'W-0000-0000', date: today(), at: new Date().toISOString(), plan: 'نمو', days: 365, net, vat: total - net, total, method: 'transfer', sample: true, seller: { name: i2.inv_name, name_en: i2.inv_name_en, cr: i2.inv_cr, address: i2.inv_address, vat: tax ? i2.inv_vat || '300000000000003' : null }, buyer: { name: 'شركة نموذجية للتجارة', vat: tax ? '310000000000003' : null, city: 'الرياض' } };
return invShare(v, ct, tr('نموذج فاتورة'));
}
const invShare = (v, ct, title, o = {}) => { const draw = l => waadInvoiceNode(v, ct, l).outerHTML; return paperShare(Object.assign({ title, html: draw('ar'), langs: ['ar', 'both'], lang: 'ar', draw }, o)); };
async function invOpen(id, credit) { const [v, ct] = await waadInvoiceGet(id, credit), kind = credit ? 'credit' : 'invoice'; return invShare(v, ct, tr(credit ? 'إشعار دائن' : 'فاتورة') + ' ' + v.no, { kind, send: [kind, id], c: { who: uN((v.buyer || {}).name || ''), no: v.no } }); }
