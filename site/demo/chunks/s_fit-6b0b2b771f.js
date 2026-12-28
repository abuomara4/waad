void 's';
async function fitSteps() {
const ind = (S.company || {}).industry, cnt = async (t, q) => (await db.get(t, Object.assign({ company_id: 'eq.' + S.cid, select: 'id', limit: 3 }, q || {})).catch(() => [])).length;
const out = [];
if (['food', 'hospitality'].includes(ind) && modOn('sales') && can('sales')) out.push({ k: 'rest', t: 'جهّز المطعم بالطاولات والأصناف والمطبخ', d: 'نقطة البيع بنمط المطعم مفعّلة لنشاطك ويمكنك تغييرها من إعداد المطعم', ok: (await cnt('items')) >= 3, h: '#/restsetup' });
if (ind === 'trade' && modOn('stock') && can('items')) out.push({ k: 'items', t: 'أضف أصنافك وأسعارها', d: 'أو استوردها من ملف إكسل ثم ابدأ البيع من نقطة البيع', ok: (await cnt('items')) >= 3, h: '#/items' });
if (['contracting', 'services', 'tech', 'nonprofit'].includes(ind) && modOn('proj') && can('proj')) out.push({ k: 'proj', t: 'أضف أول مشروع', d: 'تتابع فيه التكاليف والساعات والمستخلصات', ok: (await cnt('projects')) > 0, h: '#/projects' });
if (['services', 'tech', 'realestate', 'health', 'education'].includes(ind) && modOn('sales') && can('sales')) out.push({ k: 'cust', t: 'أضف عملاءك', d: 'لتصدر لهم عروض الأسعار والفواتير والعقود', ok: (await cnt('parties', { kind: 'eq.customer' })) > 0, h: '#/parties/customer' });
if (ind === 'transport' && has('owner', 'admin', 'hr')) out.push({ k: 'cdocs', t: 'سجّل المركبات ووثائقها', d: 'لتصلك التنبيهات قبل انتهاء الاستمارات والتأمين', ok: (await cnt('vehicles')) > 0, h: '#/companydocs' });
return out;
}
async function fitCard(el) {
el.innerHTML = `<div class="row" style="justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap"><h2 style="margin:0">${esc(tr('ملاءمة وعد لمنشأتك'))}</h2>
    <a class="btn sm pri" href="#/fit">${esc(tr('فتح'))}</a></div>
    <p class="muted small">${esc(tr('القائمة حسب نشاطك وحجمك والاعتماد بخطوة واحدة للمالك والنسخة التدريبية'))}</p>`;
}
VIEWS['#/fit'] = async page => {
await fitLoad();
const own = has('owner'), adm = has('owner', 'admin'), co = S.company || {};
const niche = fitAllowed().filter(i => !i.g && NAV_NICHE[i.h]);   
const items = navMerge(fitAllowed()), sec = new Set(fitSector()), size = new Set(fitSize());
const cpin = new Set(FIT.co.pins || []), chide = new Set(FIT.co.hides || []), mine = new Set((FIT.me && FIT.me.pins) || []);
const cur = i => cpin.has(i.h) ? 'pin' : chide.has(i.h) ? 'hide' : '';
const auto = i => [i.h, ...(i.cyc || [])].some(h => NAV_SIMPLE.has(h) || sec.has(h) || size.has(h));
const [boxes, solo] = own ? await Promise.all([db.get('companies', { sandbox_of: 'eq.' + S.cid, select: 'id,name' }).catch(() => []), Promise.resolve(FIT.solo)]) : [[], FIT.solo];
page.innerHTML = `<div class="head"><div><h1>${esc(tr('ملاءمة وعد لمنشأتك'))}</h1>
      <div class="muted">${esc(tr('النشاط'))}: <b>${esc(tr(INDUSTRY[co.industry] || '—'))}</b> · ${esc(tr('عدد الموظفين'))}: <b>${esc(tr(SIZE_B[co.size_band] || '—'))}</b>${adm ? ` · <a href="#/settings">${esc(tr('تغيير'))}</a>` : ''}</div></div></div>
    <div class="card"><h2>${esc(tr('القائمة المختصرة'))}</h2>
      <p class="muted small">${esc(tr('القائمة المختصرة تعرض الصفحات اليومية وصفحات نشاطك وما تثبّته وزر عرض كل الصفحات يعرض الباقي دائما'))}</p>
      <p class="muted small">${esc(tr('صفحات تخص نشاطا معينا (سكن العمال، أجور عمال اليومية، رواتب خارج المملكة، الانتقال إلى وعد بعد الشهر الأول) لا تظهر في القائمة إلا لنشاطها أو إذا اخترت لها «تظهر دائما»، ورابطها يعمل دائما'))}</p>
      <label class="row small" style="gap:6px"><input type="checkbox" id="fitfull" style="width:auto" ${navFull() ? 'checked' : ''}> ${esc(tr('اعرض لي كل الصفحات دائما'))}</label>
      ${tbl([{ t: 'الصفحة', h: i => `${esc(tr(i.t))}${[i.h, ...(i.cyc || [])].some(h => sec.has(h)) ? ` <span class="badge info">${esc(tr('لنشاطك'))}</span>` : ''}` },
{ t: 'في قائمتي', h: i => `<input type="checkbox" data-mp="${esc(i.h)}" style="width:auto" aria-label="${esc(tr('تثبيت في قائمتي'))}" ${mine.has(i.h) ? 'checked' : ''}>` },
...(adm ? [{ t: 'للمنشأة كلها', h: i => `<select data-cp="${esc(i.h)}" style="max-width:190px" aria-label="${esc(tr('للمنشأة كلها'))}">${opt('', tr(auto(i) ? 'تظهر تلقائيا' : 'مطوية تلقائيا'), cur(i))}${opt('pin', tr('تظهر دائما'), cur(i))}${i.h === '#/home' ? '' : opt('hide', tr('مخفية من القائمة المختصرة'), cur(i))}</select>` }] : [])],
items.filter(i => !i.g), { page: false, search: false })}
      ${adm && niche.length ? `<h3>${esc(tr('صفحات حسب النشاط'))}</h3>${niche.map(i => `<label class="row small" style="gap:6px"><input type="checkbox" data-nch="${esc(i.h)}" style="width:auto" ${cpin.has(i.h) ? 'checked' : ''}> ${esc(tr(i.t))}${(NAV_NICHE[i.h] || []).includes(co.industry) ? ` <span class="badge info">${esc(tr('لنشاطك'))}</span>` : ''}</label>`).join('')}` : ''}
      <p><button type="button" class="btn pri" id="fitsave">${esc(tr('حفظ القائمة'))}</button></p></div>
    ${own ? `<div class="card"><h2>${esc(tr('الاعتماد حين تكون المسؤول الوحيد'))}</h2>
      <p class="muted small">${esc(tr('إذا لم يكن في المنشأة مسؤول غيرك يعتمد المسير والمستندات بخطوة واحدة بدل المرور بمراحل الموارد البشرية والمالية والمدير العام ويُكتب في السجل أن الاعتماد بخطوة واحدة'))}</p>
      <p class="small">${esc(tr(solo && solo.solo ? 'أنت المسؤول الوحيد في المنشأة الآن' : 'في المنشأة مسؤولون آخرون فيعتمد كل منهم مرحلته'))}</p>
      <label class="row small" style="gap:6px"><input type="radio" name="solom" value="one" style="width:auto" ${!solo || solo.mode !== 'each' ? 'checked' : ''}> ${esc(tr('اعتماد بخطوة واحدة'))}</label>
      <label class="row small" style="gap:6px"><input type="radio" name="solom" value="each" style="width:auto" ${solo && solo.mode === 'each' ? 'checked' : ''}> ${esc(tr('أعتمد كل مرحلة بنفسي'))}</label></div>` : ''}
    ${own && !co.sandbox_of && !IN_APP ? `<div class="card"><h2>${esc(tr('النسخة التدريبية'))}</h2>
      <p class="muted small">${esc(tr('منشأة منفصلة لك وحدك تُنسخ فيها إعدادات منشأتك ودليل الحسابات والأصناف والسياسات دون الموظفين والرواتب والعملاء لتتدرب وتجرب الإعدادات بأمان'))}</p>
      <p class="muted small">${esc(tr('لا تُحتسب في الاشتراك وتتبع باقة منشأتك ومدتها وتُحسب من حد العشر منشآت لكل حساب'))}</p>
      ${boxes.length ? boxes.map(b => `<p><b data-nt>${esc(b.name)}</b> <button type="button" class="btn sm" data-sbo="${esc(b.id)}">${esc(tr('فتح'))}</button></p>`).join('')
: `<button type="button" class="btn" id="sbnew">${esc(tr('إنشاء نسخة تدريبية'))}</button>`}</div>` : ''}
    <div class="card"><h2>${esc(tr('الجولات التعريفية'))}</h2>${typeof toursList === 'function' ? toursList() : ''}</div>`;
$('#fitsave', page).onclick = () => busy($('#fitsave', page), async () => {
try {
const mp = $$('[data-mp]', page).filter(x => x.checked).map(x => x.dataset.mp);
await db.rpc('nav_pref_set', { p_company: S.cid, p_full: $('#fitfull', page).checked, p_pins: mp });
LS.set('waad.navfull', $('#fitfull', page).checked);
if (adm) await db.rpc('nav_company_set', { p_company: S.cid, p_pins: [...new Set([...$$('[data-cp]', page).filter(x => x.value === 'pin').map(x => x.dataset.cp), ...$$('[data-nch]', page).filter(x => x.checked).map(x => x.dataset.nch)])],
p_hides: $$('[data-cp]', page).filter(x => x.value === 'hide').map(x => x.dataset.cp) });
await fitLoad(true); toast(tr('تم الحفظ'));
} catch (e) { toast(e.message); }
});
$$('[name=solom]', page).forEach(r => r.onchange = async () => { try { await db.rpc('solo_mode_set', { p_company: S.cid, p_mode: r.value }); await fitLoad(true); toast(tr('تم الحفظ')); } catch (e) { toast(e.message); } });
$$('[data-sbo]', page).forEach(b => b.onclick = () => switchCompany(b.dataset.sbo, '#/home'));
if ($('#sbnew', page)) $('#sbnew', page).onclick = async () => {
if (!await confirmBox('إنشاء نسخة تدريبية', 'تُنشأ منشأة منفصلة لك وحدك بإعدادات منشأتك دون أي بيانات شخصية وتنتقل إليها من قائمة المنشآت أعلى الشاشة', 'إنشاء')) return;
busy($('#sbnew', page), async () => { try { const r = await db.rpc('sandbox_create', { p_src: S.cid }); toast(tr('أُنشئت النسخة التدريبية')); route(); return r; } catch (e) { toast(e.message); } });
};
bindTours(page);
};
