void 's';
async function bulkLogins() {
const [em, logins] = await Promise.all([employeesMap(true), db.get('members', { company_id: 'eq.' + S.cid, select: 'employee_id' })]);
const has_ = new Set(logins.map(m => m.employee_id).filter(Boolean));
const todo = Object.values(em).filter(e => !e.end_date && !has_.has(e.id) && /^[A-Za-z0-9_-]{1,20}$/.test(String(e.emp_no || ''))).sort((a, b) => String(a.emp_no).localeCompare(String(b.emp_no)));
const d = modal(tr('إنشاء دخول لعدة موظفين'), `<p class="small" style="margin-top:0">${esc(tr('موظفون بلا دخول'))}: <b class="num">${todo.length}</b>. ${esc(tr('يدخل كل موظف برمز المنشأة ورقمه الوظيفي وكلمة مؤقتة، ويُطلب منه تغييرها عند أول دخول.'))}</p>
    ${todo.length ? `<div class="row" style="gap:8px;align-items:center;flex-wrap:wrap">${field('كم موظفا الآن', inp('n', Math.min(todo.length, 50), `type="number" min="1" max="${Math.min(todo.length, 500)}" id="bln"`))}</div>
    <p class="muted small">${esc(tr('خدمة الدخول تحدّ عدد الحسابات الجديدة في الدقيقة؛ إذا توقفت المهمة انتظر قليلا وأكمل الباقين. احفظ ملف كلمات المرور في مكان آمن ثم احذفه بعد التوزيع.'))}</p>
    <button type="button" class="btn pri" id="blgo">${esc(tr('ابدأ'))}</button>` : ''}<div id="blout" style="margin-top:10px"></div>`, {});
if (!$('#blgo', d)) return;
$('#blgo', d).onclick = ev => busy(ev.target, async () => { const n = Math.max(1, Math.min(+$('#bln', d).value || 1, todo.length, 500)), out = $('#blout', d), ok = [], bad = [];
for (const [i, e] of todo.slice(0, n).entries()) { out.innerHTML = `<p class="small">${esc(tr('جارٍ الإنشاء'))} <span class="num">${i + 1} / ${n}</span> · ${esc(uT(e.full_name))}</p>`;
const pw = tempPassword();
try { const nonce = await db.rpc('staff_login_prepare', { p_company: S.cid, p_employee: e.id, p_role: 'employee' });
const res = await authApi.createStaff(staffEmail(S.company.code, e.emp_no), pw);
if (res.existed || !res.token) throw new Error(tr(res.existed ? 'أُنشئ حساب بهذا الرقم من مكان آخر' : 'تأكيد البريد مفعّل في إعدادات تسجيل الدخول'));
const cr = await fetch(CFG.url + '/rest/v1/rpc/staff_login_claim', { method: 'POST', headers: { apikey: CFG.key, 'Content-Type': 'application/json', Authorization: 'Bearer ' + res.token }, body: JSON.stringify({ p_nonce: nonce }) });
if (!cr.ok) throw new Error(tr('تعذّر تأكيد الحساب الجديد'));
await db.rpc('link_staff_login', { p_company: S.cid, p_employee: e.id, p_role: 'employee' }); ok.push([e, pw]);
} catch (er) { bad.push([e, er.message]); if (/rate|429|too many/i.test(er.message)) break; }
await new Promise(r => setTimeout(r, 400)); }
cache.logins = null;
const link = location.origin + location.pathname + '?c=' + S.company.code;
out.innerHTML = `<p><b class="num">${ok.length}</b> ${esc(tr('دخول جاهز'))}${bad.length ? ` · <span class="bad"><b class="num">${bad.length}</b> ${esc(tr('لم يُنشأ'))}</span>` : ''}</p>${bad.length ? tbl([{ t: 'الموظف', h: x => esc(uT(x[0].full_name)) }, { t: 'السبب', h: x => esc(x[1]) }], bad) : ''}
      ${ok.length ? `<button type="button" class="btn pri" id="blx">${esc(tr('تنزيل بيانات الدخول (Excel)'))}</button>` : ''}`;
if ($('#blx', out)) $('#blx', out).onclick = () => { anSave(xlsxBook([{ name: tr('بيانات الدخول'), rows: [[tr('الرقم الوظيفي'), tr('الاسم'), tr('رمز المنشأة'), tr('كلمة المرور المؤقتة'), tr('الرابط')],
...ok.map(([e, pw]) => [e.emp_no, e.full_name, S.company.code, pw, link])] }]), 'waad-staff-logins.xlsx');
if (typeof accessNote === 'function') accessNote('export', { ref: 'staff_logins', label: tr('بيانات دخول الموظفين') + ' (' + ok.length + ')' }); };
});
}
async function branchStrict() {
const [mem, em, brs] = await Promise.all([db.get('members', { company_id: 'eq.' + S.cid, select: 'user_id,role,extra_roles,employee_id,branches,branch_strict' }), employeesMap(), branchesList()]);
const list = mem.filter(m => m.role !== 'owner' && [m.role, ...(m.extra_roles || [])].some(r => r === 'hr' || r === 'finance'));
const d = modal(tr('تقييد الموارد البشرية والمالية بفروعهم'), `<p class="small" style="margin-top:0">${esc(tr('افتراضيا ترى الموارد البشرية والمالية كل الفروع. لمن يعمل لفرع أو منطقة اضغط «اختيار الفروع»: يرى موظفي فروعه ومستنداتها فقط.'))}</p>
    ${tbl([{ t: 'المستخدم', h: m => esc(uT((em[m.employee_id] || {}).full_name) || '—') }, { t: 'الأدوار', h: m => [m.role, ...(m.extra_roles || [])].map(r => esc(tr(ROLES[r] || r))).join('، ') },
{ t: 'فروعه', h: m => brAll(m) ? esc(tr('كل الفروع')) : m.branches.map(id => `<b class="num">${esc((brs.find(b => b.id === id) || {}).code || '?')}</b>`).join('، ') },
{ t: '', h: m => [m.role, ...(m.extra_roles || [])].includes('admin') ? `<span class="small muted">${esc(tr('مدير النظام يرى كل الفروع'))}</span>` : `<button type="button" class="btn sm" data-bst="${m.user_id}">${esc(tr('اختيار الفروع'))}</button>` }], list, { empty: 'لا يوجد مستخدمون بدور الموارد البشرية أو المالية' })}`, {});
$$('[data-bst]', d).forEach(x => x.onclick = () => strictBranches(mem.find(m => m.user_id === x.dataset.bst), brs, (em[(mem.find(m => m.user_id === x.dataset.bst) || {}).employee_id] || {}).full_name));
}
async function dsrTool(box) {
if (!has('owner', 'admin', 'hr')) return;
const em = Object.values(await employeesMap()).sort((a, b) => String(a.full_name).localeCompare(String(b.full_name), 'ar'));
const c = document.createElement('div'); c.className = 'card'; c.id = 'dsrt';
c.innerHTML = `<h2>${esc(tr('تنفيذ طلبات أصحاب البيانات'))}</h2><p class="muted small" style="margin-top:0">${esc(tr('بعد تسجيل الطلب أعلاه: صدّر كل ما يخص الشخص في ملف واحد، أو صحح بياناته من ملفه، أو أخفِ هوية موظف سابق. كل إجراء يُسجّل ولا يُحذف.'))}</p>
    <div class="row" style="gap:8px;flex-wrap:wrap;align-items:center"><select id="dsre" style="max-width:340px"><option value="">${esc(tr('اختر الموظف'))}</option>${em.map(e => opt(e.id, uT(e.full_name) + ' · ' + e.emp_no + (e.end_date ? ' (' + tr('انتهت خدمته') + ')' : ''))).join('')}</select>
      <button type="button" class="btn" id="dsrx">${esc(tr('تصدير كل بياناته'))}</button><button type="button" class="btn" id="dsrc">${esc(tr('تصحيح بياناته'))}</button>
      ${has('owner', 'admin') ? `<button type="button" class="btn danger" id="dsra">${esc(tr('إخفاء هوية موظف سابق'))}</button>` : ''}</div>
    <p class="muted small">${esc(tr('الإخفاء يستبدل الاسم بـ«موظف سابق» ويمسح الهوية والجوال والبريد والآيبان والعنوان، وتبقى المبالغ والتواريخ لتبقى الرواتب والحسابات صحيحة. تحقق من مدة الحفظ النظامية قبل الإخفاء (للتحقق).'))}</p>`;
box.appendChild(c);
const pick = () => { const v = $('#dsre', c).value; if (!v) toast(tr('اختر الموظف')); return v; };
$('#dsrx', c).onclick = ev => busy(ev.target, async () => { const id = pick(); if (!id) return;
try { const r = await db.rpc('dsr_export', { p_company: S.cid, p_emp: id }), e = em.find(x => x.id === id) || {};
const sheets = Object.entries(r.tables || {}).map(([t, rows]) => { rows = Array.isArray(rows) ? rows : [rows]; const cols = [...new Set(rows.flatMap(x => Object.keys(x || {})))];
return { name: t, rows: [cols, ...rows.map(x => cols.map(k => x[k] == null ? '' : typeof x[k] === 'object' ? JSON.stringify(x[k]) : x[k]))] }; });
const nm = 'waad-person-' + (e.emp_no || 'x');
anSave(zipStore([[LANG === 'en' ? 'README.txt' : 'اقرأني.txt', '\ufeff' + tr(r.note || '')], ['data.json', JSON.stringify(r, null, 1)], [nm + '.xlsx', new Uint8Array(await xlsxBook(sheets).arrayBuffer())]], 'application/zip'), nm + '.zip');
db.rpc('dsr_log', { p_company: S.cid, p_emp: id, p_action: 'export', p_reason: tr('تصدير بيانات بطلب صاحبها') }).catch(() => {});
} catch (e) { toast(e.message); } });
$('#dsrc', c).onclick = () => { const id = pick(); if (!id) return; db.rpc('dsr_log', { p_company: S.cid, p_emp: id, p_action: 'correct', p_reason: tr('فتح الملف لتصحيح البيانات بطلب صاحبها') }).catch(() => {}); location.hash = '#/emp/' + id; };
if ($('#dsra', c)) $('#dsra', c).onclick = () => { const id = pick(); if (!id) return; const e = em.find(x => x.id === id) || {};
modal(tr('إخفاء هوية موظف سابق'), `<p class="note warn">${esc(tr('لا يمكن التراجع عن الإخفاء. احذف دخول الموظف أولا إن وُجد.'))}</p><p><b>${esc(uT(e.full_name) || '')}</b> <span class="num">${esc(e.emp_no || '')}</span></p>
      ${field('السبب ومرجع الطلب', inp('r', '', 'required minlength="5" maxlength="500"'))}`, { ok: tr('إخفاء الهوية'), onOk: async f => { await db.rpc('dsr_anonymize', { p_company: S.cid, p_emp: id, p_reason: f.r }); cache.emps = null; toast(tr('تم')); route(); } }); };
}
