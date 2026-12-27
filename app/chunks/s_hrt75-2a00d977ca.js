void 's';
async function rstCheck(page) {
if (!isHR()) return; const rows = await db.rpc('roster_rest_check', { p_company: S.cid }).catch(() => []); if (!rows.length || !page.isConnected) return;
const n = document.createElement('div'); n.className = 'note'; n.id = 'rstn';
n.innerHTML = `<b>${esc(tr('جداول بلا راحة أسبوعية'))}</b>: <span class="num">${rows.length}</span> ${esc(tr('موظف'))} · <span class="num">${rows.reduce((a, r) => a + r.days, 0)}</span> ${esc(tr('يوم'))}. ${esc(tr('كُتبت وردياتهم في يوم راحتها أيضا، فتُحسب غيابا إن لم يعملوا.'))} <button type="button" class="btn sm" id="rstb">${esc(tr('مراجعة وتصحيح'))}</button>`;
$('.head', page).insertAdjacentElement('afterend', n);
$('#rstb', n).onclick = () => modal(tr('إعادة يوم الراحة إلى الجداول'), `<p class="small">${esc(tr('يصبح يوم راحة الوردية راحة في الجدول. من عمل فيه تظهر ساعاته إضافية تنتظر اعتمادك، والأيام الداخلة في مسير معتمد لا تتغير.'))}</p>
      ${tbl([{ t: '', h: r => `<input type="checkbox" data-rst="${esc(r.emp)}" checked aria-label="${esc(uN(r.name))}">` }, { t: 'الموظف', h: r => `<span data-nt>${esc((LANG === 'en' && r.name_en) || r.name)}</span> <span class="num muted small">${esc(r.emp_no)}</span>` }, { t: 'أيام', r: 1, h: r => `<span class="num">${r.days}</span>` },
{ t: 'منها حُسبت غيابا', r: 1, h: r => `<span class="num ${r.past ? 'bad' : ''}">${r.past}</span>` }, { t: 'عمل فيها', r: 1, h: r => `<span class="num">${r.worked}</span>` }, { t: 'الفترة', h: r => `<span class="num">${fdate(r.from)} – ${fdate(r.to)}</span>` }], rows, { page: false })}`,
{ wide: true, ok: 'تصحيح المحددين', onOk: async (f, d) => { const e = $$('[data-rst]:checked', d).map(x => x.dataset.rst); if (!e.length) throw new Error(tr('اختر موظفا واحدا على الأقل')); let k = 0; for (let i = 0; i < e.length; i += 500) k += await db.rpc('roster_rest_fix', { p_company: S.cid, p_emps: e.slice(i, i + 500) }); toast(tr('صُححت أيام الراحة') + ': ' + k); route(); } });
}
const LVC_A = { cancel: 'إلغاء الإجازة كلها', shorten: 'إنهاؤها قبل موعدها', sick: 'توقفت للمرض' }, LVC_S = { pending: ['بانتظار الموارد البشرية', 'wait'], applied: ['نُفّذ', 'ok'], rejected: ['رُفض', 'bad'], withdrawn: ['سُحب', ''] };
const lvcLine = k => `<div class="small" style="margin-top:6px"><b>${esc(tr(LVC_A[k.act]))}</b>${k.act !== 'cancel' && k.new_to ? ` · ${esc(tr('آخر يوم'))} <span class="num">${fdate(k.new_to)}</span>` : ''} <span class="badge ${LVC_S[k.status][1]}">${esc(tr(LVC_S[k.status][0]))}</span> · <span data-nt>${esc(k.reason)}</span>${k.decide_note ? ' · <span data-nt>' + esc(uN(k.decide_note)) + '</span>' : ''}${k.act === 'sick' && (k.effect || {}).rest_from ? ` · ${esc(tr('بقيتها'))} <span class="num">${fdate(k.effect.rest_from)} – ${fdate(k.effect.rest_to)}</span>` : ''}</div>`;
async function lvcBox(d, r) {
if (r.kind !== 'leave' || !r.id) return; const mine = r.employee_id === S.emp && !has('owner'), hr = isHR() && !mine; if (!mine && !hr) return;
const ks = await db.get('leave_changes', { request_id: 'eq.' + r.id, order: 'created_at.desc' }).catch(() => []), wait = ks.find(k => k.status === 'pending'), live = r.status === 'approved' && (hr || r.to_date >= today());
if (!ks.length && !live) return; const host = $('#mform', d) || d.querySelector('form') || d; if (!host.isConnected) return;
const c = document.createElement('div'); c.className = 'card'; c.id = 'lvc'; c.style.cssText = 'margin:12px 0 0;padding:12px';
c.innerHTML = `<b>${esc(tr('تغيير الإجازة بعد اعتمادها'))}</b>${ks.map(lvcLine).join('')}<div class="row" style="gap:6px;margin-top:8px;flex-wrap:wrap">${wait ? (hr ? `<button type="button" class="btn sm pri" id="lvk">${esc(tr('قبول التعديل'))}</button><button type="button" class="btn sm" id="lvn">${esc(tr('رفض'))}</button>` : `<button type="button" class="btn sm" id="lvw">${esc(tr('سحب طلب التعديل'))}</button>`) : live ? `<button type="button" class="btn sm" id="lvb">${esc(tr(hr ? 'إنهاء الإجازة أو إلغاؤها' : 'اطلب إلغاءها أو إنهاءها مبكرا'))}</button>` : ''}</div>`;
const at = host.querySelector('.df'); if (at) at.before(c); else host.appendChild(c);
const on = (id, fn) => { const b = $('#' + id, c); if (b) b.onclick = () => fn(b); }, run = (b, fn, m) => busy(b, async () => { try { await fn(); d.close(); toast(tr(m)); route(); refreshCounts(); } catch (e) { toast(e.message); } });

on('lvk', b => busy(b, async () => { let x; try { x = await db.rpc('leave_change_view', { p_change: wait.id }); } catch (e) { toast(e.message); return; }
if (x.act === x.asked && !(x.warn || []).length) return run(b, () => db.rpc('leave_change_decide', { p_change: wait.id, p_ok: true, p_note: null }), 'نُفّذ التعديل');
d.close(); modal(tr('قبول التعديل'), `${x.act !== x.asked ? `<div class="note">${esc(tr('بدأت الإجازة قبل الرد: تبقى الأيام التي أخذها، وتنتهي في'))} <b class="num">${fdate(x.new_to)}</b></div>` : ''}${(x.warn || []).map(w => `<div class="note">${esc(tr(w))}</div>`).join('')}`,
{ ok: 'تنفيذ', onOk: async () => { await db.rpc('leave_change_decide', { p_change: wait.id, p_ok: true, p_note: null }); toast(tr('نُفّذ التعديل')); route(); refreshCounts(); } }); })); on('lvw', b => run(b, () => db.rpc('leave_change_withdraw', { p_change: wait.id }), 'سُحب الطلب'));
on('lvn', () => { d.close(); modal(tr('رفض تعديل الإجازة'), field('السبب', '<textarea name="n" rows="2" required maxlength="500"></textarea>', 'wide'), { ok: 'رفض', onOk: async f => { await db.rpc('leave_change_decide', { p_change: wait.id, p_ok: false, p_note: f.n || '' }); route(); refreshCounts(); } }); });
on('lvb', () => { d.close(); lvcDialog(r, hr); });
}
function lvcDialog(r, hr) {
const td = today(), begun = r.from_date <= td, last = begun ? (td < r.to_date ? td : r.from_date) : r.from_date, can = r.to_date > r.from_date;
const d = modal(tr(hr ? 'إنهاء الإجازة أو إلغاؤها' : 'اطلب إلغاءها أو إنهاءها مبكرا'), `<p class="small">${esc(tr('الإجازة'))} <span class="num">${fdate(r.from_date)} – ${fdate(r.to_date)}</span></p><div class="fg">
      ${field('التعديل', `<select name="a">${can ? opt('shorten', tr(LVC_A.shorten), begun ? 'shorten' : 'cancel') : ''}${!begun || hr ? opt('cancel', tr(LVC_A.cancel), begun ? 'shorten' : 'cancel') : ''}</select>`)}<div data-lvt>${field('آخر يوم في الإجازة بعد التعديل', `<input type="date" name="to" min="${r.from_date}" max="${HT75.add(r.to_date, -1)}" value="${last}">`)}</div>
      ${field('السبب', '<textarea name="n" rows="2" required maxlength="500"></textarea>', 'wide')}${hr ? `<label class="row small wide" style="gap:6px"><input type="checkbox" name="ok" style="width:auto"> ${esc(tr('التعديل بطلب الموظف أو بموافقته'))}</label>` : ''}</div><div id="lvp" class="small" role="status" style="margin-top:10px"></div>`,
{ ok: hr ? 'تنفيذ' : 'إرسال الطلب', onOk: async f => { const x = await db.rpc('leave_change', { p_id: r.id, p_act: f.a, p_to: f.a === 'cancel' ? null : f.to, p_reason: f.n || '', p_agreed: !!f.ok }); toast(tr(x.status === 'applied' ? 'نُفّذ التعديل' : 'أُرسل الطلب للموارد البشرية')); route(); refreshCounts(); } });
const a = $('[name=a]', d), to = $('[name=to]', d); let k = 0;
const pre = async () => { $('[data-lvt]', d).hidden = a.value === 'cancel'; const n = ++k, p = $('#lvp', d); try { const x = await db.rpc('leave_change_preview', { p_id: r.id, p_act: a.value, p_to: a.value === 'cancel' ? null : to.value || null }); if (n !== k) return;
p.innerHTML = `<div class="note info">${x.balance ? esc(tr('يعود إلى الرصيد')) + ': <b class="num">' + x.back + '</b> ' + esc(tr('يوم')) : esc(tr('أيام الإجازة بعد التعديل')) + ': <b class="num">' + x.new_days + '</b>'}</div>${(x.warn || []).map(w => `<div class="note">${esc(tr(w))}</div>`).join('')}`; } catch (e) { if (n === k) p.innerHTML = `<div class="note">${esc(e.message)}</div>`; } };
a.onchange = pre; to.onchange = pre; pre();
}
async function lvcPage(page, reqs, em, ltn) {
if (!isHR()) return; const [ks, nu] = await Promise.all([db.get('leave_changes', { company_id: 'eq.' + S.cid, status: 'eq.pending', order: 'created_at' }).catch(() => []), db.get('nursing_hours', { company_id: 'eq.' + S.cid, to_date: 'gte.' + today(), order: 'to_date' }).catch(() => [])]);
const kr = ks.length ? await db.get('requests', { id: 'in.(' + ks.map(k => k.request_id).join(',') + ')' }).catch(() => []) : [], ls = reqs.filter(r => r.status === 'approved').sort((a, b) => a.from_date.localeCompare(b.from_date)), nm = id => (em[id] || {}).full_name || '', T = r => `<span data-nt>${esc(nm(r.employee_id))}</span>`, open = r => requestDetail(Object.assign({ _emp: em[r.employee_id] }, r));
if (!page.isConnected) return; const w = document.createElement('div');
w.innerHTML = (ks.length ? `<div class="card" id="lvcw"><h2>${esc(tr('طلبات تعديل إجازات معتمدة'))}</h2>${tbl([{ t: 'الموظف', h: T }, { t: 'التعديل', h: lvcLine }], ks, { onRow: true })}</div>` : '')
+ `<div class="card" id="lvcl"><h2>${esc(tr('الإجازات المعتمدة هذا الشهر'))}</h2><p class="small muted">${esc(tr('افتح الإجازة لإنهائها قبل موعدها أو إلغائها.'))}</p>${tbl([{ t: 'الموظف', h: T }, { t: 'النوع', h: r => esc(ltn[r.sub] || r.sub || '') }, { t: 'من', h: r => fdate(r.from_date) }, { t: 'إلى', h: r => fdate(r.to_date) }, { t: 'أيام', r: 1, h: r => `<span class="num">${r.days || ''}</span>` }], ls, { onRow: true, empty: 'لا أحد في إجازة خلال هذا الشهر.' })}</div>
    <div class="card" id="nurh"><div class="row" style="justify-content:space-between"><h2>${esc(tr('ساعة الرضاعة'))}</h2><button type="button" class="btn sm" id="nurn">${esc(tr('تسجيل'))}</button></div>${tbl([{ t: 'الموظفة', h: T }, { t: 'الوقت', h: n => esc(tr(NUR_AT[n.at])) }, { t: 'من', h: n => fdate(n.from_date) }, { t: 'حتى', h: n => fdate(n.to_date) }], nu, { onRow: true, empty: 'لا توجد' })}</div>`;
page.appendChild(w);
if (ks.length) bindRows($('#lvcw', w), ks, k => { const r = kr.find(x => x.id === k.request_id); if (r) open(r); });
bindRows($('#lvcl', w), ls, open); bindRows($('#nurh', w), nu, n => nurDialog(n, em)); $('#nurn', w).onclick = () => nurDialog(null, em);
}
const NUR_AT = { start: 'أول الدوام: تحضر بعد بدايته بساعة', end: 'آخر الدوام: تنصرف قبل نهايته بساعة', inside: 'خلال الدوام، في حضانة المنشأة' };
function nurDialog(n, em) {
const hr = !!em, ladies = hr ? Object.values(em).filter(e => e.gender === 'f' && (!e.end_date || e.end_date >= today())) : [];
const d = modal(tr('ساعة الرضاعة'), `<p class="small">${esc(tr('ساعة مدفوعة في اليوم لمدة 24 شهرا من تاريخ الوضع، فوق فترات الراحة، وتُحسب من ساعات العمل (م154 من النظام، م31 من اللائحة التنفيذية). بدون حضانة في المنشأة تختار الموظفة أول الدوام أو آخره بما يناسب العمل.'))}</p><div class="fg">
      ${hr ? field('الموظفة', `<select name="e" required>${n ? '' : '<option value="">—</option>'}${ladies.filter(e => !n || e.id === n.employee_id).map(e => opt(e.id, e.emp_no + ' · ' + uT(e.full_name), n && n.employee_id)).join('')}</select>`, 'wide') : ''}${field('تاريخ الوضع', `<input type="date" name="b" value="${esc(n ? n.birth_on : '')}" max="${today()}" required>`)}${field('من', `<input type="date" name="f" value="${today()}"${hr ? '' : ` min="${today()}"`} required>`)}
      ${field('الوقت', `<select name="at">${Object.entries(NUR_AT).map(([k, t]) => opt(k, tr(t), n && n.at)).join('')}</select>`, 'wide')}</div>${n ? `<button type="button" class="btn sm" id="nurx" style="margin-top:8px">${esc(tr('إيقافها'))}</button>` : ''}`,
{ onOk: async f => { await db.rpc('nursing_set', { p_company: S.cid, p_emp: hr ? f.e || null : null, p_birth: blank(f.b), p_from: blank(f.f), p_at: f.at }); toast(tr('تم الحفظ')); route(); } });
if (n) $('#nurx', d).onclick = b => busy($('#nurx', d), async () => { try { await db.rpc('nursing_end', { p_id: n.id }); d.close(); route(); } catch (e) { toast(e.message); } });
}
async function nurMine(page, rs) {
if (!S.myEmp || S.myEmp.gender !== 'f') return; const [n] = await db.get('nursing_hours', { employee_id: 'eq.' + S.emp, to_date: 'gte.' + today(), order: 'from_date.desc', limit: 1 }).catch(() => []);
const two = HT75.addM(today(), -24); if (!n && !rs.some(r => r.kind === 'leave' && r.sub === 'maternity' && r.status === 'approved' && r.to_date >= two)) return; if (!page.isConnected) return;
const c = document.createElement('div'); c.className = 'card'; c.id = 'nurm'; c.innerHTML = `<h2>${esc(tr('ساعة الرضاعة'))}</h2><p class="small">${n ? `<b>${esc(tr(NUR_AT[n.at]))}</b> · ${esc(tr('حتى'))} <span class="num">${fdate(n.to_date)}</span>` : esc(tr('لك ساعة مدفوعة كل يوم عمل لمدة 24 شهرا من تاريخ الوضع. اختاري وقتها فلا يُحسب عليك تأخير أو خروج مبكر.'))}</p><button type="button" class="btn sm" id="nurmb">${esc(tr(n ? 'تعديل الوقت' : 'اختيار الوقت'))}</button>`;
page.appendChild(c); $('#nurmb', c).onclick = () => nurDialog(n || null, null);
}
const LV_FIX = { maternity: '12 أسبوعا (84 يوما) بأجر كامل، منها ستة أسابيع بعد الوضع إلزامية، وتبدأ من أربعة أسابيع قبل التاريخ المرجح (م151). ولك التمديد شهرا بدون أجر. وإذا تأخر الوضع فنقص ما بعده عن ستة أسابيع فالباقي إجازة بدون أجر.', iddah: 'أربعة أشهر وعشرة أيام من تاريخ الوفاة بأجر كامل، والتمديد للحامل حتى الوضع بدون أجر (م160).' };
function lvForm(D) {
const g = n => D.querySelector(`[name=${n}]`), sub = g('sub'); if (!sub || !g('event')) return;
const fill = ev => { if (!g('kind') || g('kind').value !== 'leave') return; const s = sub.value, mat = s === 'maternity', b = $('#lvfx', D);
const eb = g('event').closest('[data-k]'); if (mat) eb.hidden = false; const lab = eb.querySelector('label'); if (lab) lab.textContent = tr(mat ? 'تاريخ الوضع أو تاريخه المرجح في التقرير الطبي' : 'تاريخ الواقعة (الزواج/الوفاة/الولادة)');
b.textContent = LV_FIX[s] ? tr(LV_FIX[s]) : ''; b.hidden = !LV_FIX[s];
if (ev && ['sub', 'from', 'event', 'kind'].includes(ev.target.name)) { if (['iddah', 'iddahn'].includes(s)) g('from').value = g('event').value; const to = HT75.leaveEnd(s, g('from').value, mat ? null : g('event').value); if (to) { g('to').value = to; } } };
g('event').closest('[data-k]').insertAdjacentHTML('afterend', '<div class="wide"><p class="small" id="lvfx" style="margin:0" hidden></p></div>');
D.addEventListener('change', fill); fill();
}
async function resignDeal(r) {
if (r.kind !== 'resign' || !isHR()) return ''; const [c] = await db.get('contracts', { employee_id: 'eq.' + r.employee_id, status: 'eq.active', order: 'start_date.desc', limit: 1 }).catch(() => []), was = ((r.payload || {}).notice_deal || {}).agreed;
if (c && c.contract_type === 'fixed') return `<p class="small muted">${esc(tr('عقد محدد المدة: ينتهي بقبول الاستقالة ولا مهلة إشعار لها (م2، م79 مكرر).'))}</p>`;
if (!c || c.contract_type !== 'indefinite') return '';
return `<div class="card" style="margin:10px 0;padding:10px 12px" data-dealbox>${field('تم الاتفاق على آخر يوم عمل بلا مهلة إشعار', `<select name="deal"><option value="">${esc(tr('اختر'))}</option>${opt('1', tr('نعم: تنتهي خدمته يوم الاعتماد ولا مقابل عن المهلة (م74/1)'), was === true ? '1' : '')}${opt('0', tr('لا: يعمل حتى تمام 30 يوما من طلبه (م75)'), was === false ? '0' : '')}</select>`)}
    <p class="small muted" style="margin:4px 0 0">${esc(tr('للعقد غير محدد المدة. يُحفظ اختيارك باسمك وتتبعه المخالصة.'))}</p></div>`;
}
async function resignDealSave(r, f, d) { if (!$('[data-dealbox]', d)) return; if (!f.deal) throw new Error(tr('اختر: هل اتُّفق على آخر يوم عمل بلا مهلة إشعار؟')); await db.rpc('resign_notice_set', { p_request: r.id, p_agreed: f.deal === '1' }); }
async function tripsTaken(page) {
if (!isHR()) return; await takesGaps(page); const xs = await db.rpc('trips_taken', { p_company: S.cid }).catch(() => []); if (!xs.length || !page.isConnected) return;
const n = document.createElement('div'); n.className = 'note'; n.id = 'tkn'; n.innerHTML = `<b>${esc(tr('أيام رحلات عمل وإجازات معتمدة حُسمت غيابا في مسيرات معتمدة'))}</b>: <span class="num">${xs.length}</span> ${esc(tr('موظف'))} · ${money(xs.reduce((a, x) => a + n0(x.amount), 0))} <button type="button" class="btn sm" id="tkb">${esc(tr('ردّها في المسير القادم'))}</button>`;
$('.head', page).insertAdjacentElement('afterend', n);
$('#tkb', n).onclick = () => modal(tr('رد حسم أيام رحلات العمل والإجازات'), tbl([{ t: 'الموظف', h: x => `<span data-nt>${esc(x.name)}</span> <span class="num muted small">${esc(x.emp_no)}</span>` }, { t: 'أيام', r: 1, h: x => `<span class="num">${x.days}</span>` }, { t: 'المبلغ', r: 1, h: x => money(x.amount) }], xs, { page: false }), { ok: 'رد المبالغ', onOk: async () => { await db.rpc('trips_taken', { p_company: S.cid, p_apply: true }); toast(tr('تُصرف في المسير القادم')); route(); } });
}
const TKG = { unpaid: 'إجازة بدون أجر', sick: 'إجازة مرضية', absent: 'غياب' };
async function takesGaps(page) {
const xs = await db.rpc('payroll_gaps', { p_company: S.cid }).catch(() => []); if (!xs.length || !page.isConnected) return;
const n = document.createElement('div'); n.className = 'note'; n.id = 'tkg'; const hot = xs.filter(x => x.touched).length;
n.innerHTML = `<b>${esc(tr('حسميات أيام لا يُعرف يومها بدقة'))}</b>: <span class="num">${xs.length}</span> ${esc(tr('موظف'))}${hot ? ` · <span class="badge bad">${esc(tr('تغيّرت أيامها بعد الصرف'))}: <span class="num">${hot}</span></span>` : ''}. ${esc(tr('لا يرد وعد مبالغها تلقائيا: راجعها وسوِّ الفرق إن وُجد بمسير خارج الدورة.'))} <button type="button" class="btn sm" id="tkgb">${esc(tr('مراجعة'))}</button>`;
$('.head', page).insertAdjacentElement('afterend', n);
$('#tkgb', n).onclick = () => { const d = modal(tr('حسميات أيام لا يُعرف يومها بدقة'), `<p class="small">${esc(tr('أُقفلت هذه المسيرات قبل أن يحفظ وعد أيام الحسم، وتغيّر الحضور أو الإجازات بعدها فلم تعد الأيام تطابق المبلغ.'))}</p><div class="wrapcells">${tbl([{ t: 'الموظف', h: x => `<span data-nt>${esc(x.name)}</span> <span class="num muted small">${esc(x.emp_no)}</span>${x.touched ? ` <span class="badge bad">${esc(tr('تغيّرت أيامها بعد الصرف'))}</span>` : ''}` },
{ t: 'الحسم', h: x => x.lines.map(l => `<div class="small"><span class="num">${l.month}/${l.year}</span> · ${esc(tr(TKG[l.kind]))} · <span class="num">${r2(l.days)}</span> ${esc(tr('يوم'))} · ${money(l.amount)}</div>`).join('') + `<button type="button" class="btn sm" style="margin-top:6px" data-tkg="${esc(x.emp)}">${esc(tr('تمت المراجعة'))}</button>` }], xs, { page: 20 })}</div>`, { wide: true, ok: 'إغلاق' });
$('.db', d).onclick = e => { const b = e.target.closest('[data-tkg]'); if (!b) return; d.close(); modal(tr('تمت المراجعة'), field('نتيجة المراجعة', '<textarea name="n" rows="3" required minlength="5" maxlength="500"></textarea>', 'wide'), { ok: 'حفظ', onOk: async f => { await db.rpc('payroll_gaps', { p_company: S.cid, p_emp: b.dataset.tkg, p_note: f.n || '' }); toast(tr('حُفظ')); route(); } }); }; };
}
