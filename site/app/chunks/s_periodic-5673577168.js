void 's';
const RPT_MOD = { hr: 'hr', recruit: 'hr', train: 'hr', fin: 'finance', sales: 'sales', cs: 'sales', purch: 'purch', stock: 'stock', mfg: 'stock', proj: 'proj' };
const RPT_KS = [['day', 'يومي'], ['week', 'أسبوعي'], ['month', 'شهري'], ['quarter', 'ربعي'], ['half', 'نصف سنوي'], ['year', 'سنوي']];
const rptSecFor = role => ({ hr: ['hr'], finance: ['fin', 'sales', 'purch', 'stock'], accountant: ['fin'], storekeeper: ['stock', 'purch'], admin: ['exec'], itadmin: ['it'] })[role] || [];
async function recipientsBox(box) {
if (!box) return;
let list = [];
let sug = [], own = [];
try { [list, sug, own] = await Promise.all([db.rpc('report_recipients_list', { p_company: S.cid }), db.rpc('report_managers_suggest', { p_company: S.cid }).catch(() => []), db.rpc('report_own_depts', { p_company: S.cid }).catch(() => [])]); } catch (e) { box.innerHTML = `<div class="err">${esc(e.message)}</div>`; return; }
const [deps, brs] = await Promise.all([db.get('departments', { company_id: 'eq.' + S.cid, order: 'name', select: 'id,name,name_en' }).catch(() => []), db.get('branches', { company_id: 'eq.' + S.cid, order: 'code', select: 'id,code,name,name_en' }).catch(() => [])]);
const dnm = id => { const x = deps.find(z => z.id === id) || brs.find(z => z.id === id); return x ? ((LANG === 'en' && x.name_en) || uN(x.name)) : ''; };
const on = list.filter(r => r.active), lab = (arr, src) => (arr || []).map(k => tr((src.find(x => x[0] === k) || [k, k])[1])).join(xT('، ', ', '));

own = own || []; const SEC = [...RPT_SEC, ...own.map(o => [o.k, (LANG === 'en' && o.name_en) || uN(o.name)])]; sug = [...(sug || []), ...own.filter(o => o.head).map(o => ({ section: o.k, user_id: o.head }))];



const UND = { purch: 'fin', stock: 'fin', recruit: 'hr', train: 'hr' }, under = k => !!UND[k], ORD = ['hr', 'recruit', 'train', 'fin', 'purch', 'stock'], ordOf = k => (ORD.indexOf(k) + 1) || 9;
const dps = [...SEC].sort((a, b) => ordOf(a[0]) - ordOf(b[0])).filter(([k]) => k !== 'exec' && k !== 'forecast' && (!RPT_MOD[k] || modOn(RPT_MOD[k]))), whoGets = k => on.filter(r => (r.sections || []).includes(k)), whoSug = k => { const g = sug.find(x => x.section === k); return g && list.find(r => r.user_id === g.user_id); };
const free = dps.filter(([k]) => !whoGets(k).length && whoSug(k));
box.innerHTML = `<b>${esc(tr('تقرير كل إدارة لمديرها'))}</b>
    <div class="small muted" style="margin:2px 0 8px">${esc(tr('حدد من يصله تقرير كل إدارة: تقرير المالية للمدير المالي، والموارد البشرية لمديرها، وهكذا. يصل كل مدير تقرير إدارته فقط بأرقامها وما يحتاج متابعته فيها. ومن يدير أكثر من إدارة يصله تقرير مستقل لكل واحدة.'))}</div>
    <div class="tablewrap"><table id="rdept"><thead><tr><th>${esc(tr('الإدارة'))}</th><th>${esc(tr('يصل تقريرها إلى'))}</th><th></th></tr></thead><tbody>${dps.map(([k, t]) => { const g = whoGets(k), s = whoSug(k); return `<tr><td${under(k) ? ' style="padding-inline-start:28px"' : ''}>${under(k) ? '↳ ' : ''}<b>${esc(tr(t))}</b></td>
      <td class="small">${g.length ? g.map(r => `<span data-nt>${esc(r.name)}</span>${r.email ? '' : ' <span class="bad">(' + esc(tr('لا يوجد بريد')) + ')</span>'}`).join(xT('، ', ', ')) : under(k) && whoGets(UND[k]).length ? `<span class="muted">${esc(tr(UND[k] === 'fin' ? 'ضمن تقرير المالية' : 'ضمن تقرير الموارد البشرية'))}</span>` : s ? `<span class="muted">${esc(tr('المقترح'))}: <span data-nt>${esc(s.name)}</span></span>` : `<span class="muted">${esc(tr('لم يُحدد'))}</span>`}</td>
      <td><button type="button" class="btn sm" data-rdep="${k}">${esc(tr(g.length ? 'تعديل' : 'تعيين'))}</button></td></tr>`; }).join('')}</tbody></table></div>
    ${free.length ? `<button type="button" class="btn sm pri" id="rdsug" style="margin-top:8px">${esc(tr('تعيين المقترحين'))} (${free.length})</button>` : ''}
    <hr style="border:0;border-top:1px dashed var(--line);margin:14px 0"><b>${esc(tr('إرسال التقارير للمديرين'))}</b>
    <div class="small muted" style="margin:2px 0 8px">${esc(tr('اختر لكل مدير التقارير التي تصله والأقسام التي تظهر فيها. يصله ملف PDF بأقسامه فقط على بريده.'))}</div>
    ${on.length ? `<div class="tablewrap"><table><thead><tr><th>${esc(tr('المستلم'))}</th><th>${esc(tr('التقارير'))}</th><th>${esc(tr('الأقسام'))}</th><th></th></tr></thead><tbody>${on.map(r => `<tr>
      <td><b>${esc(uN(r.name))}</b><div class="small muted">${esc(tr(ROLES[r.role] || r.role))}${r.email ? '' : ' · <span style="color:var(--bad)">' + esc(tr('لا يوجد بريد')) + '</span>'}</div></td>
      <td class="small">${esc(lab(r.kinds, RPT_KS))}</td><td class="small">${esc(lab(r.sections, SEC))}${r.dept_id || r.branch_id ? `<div class="muted">${esc([r.dept_id && tr('القسم') + ': ' + dnm(r.dept_id), r.branch_id && tr('الفرع') + ': ' + dnm(r.branch_id)].filter(Boolean).join(' · '))}</div>` : ''}</td>
      <td><button type="button" class="btn sm" data-rcp="${r.user_id}">${esc(tr('تعديل'))}</button></td></tr>`).join('')}</tbody></table></div>`
: `<p class="small muted">${esc(tr('لا يوجد مستلمون بعد: التقارير تصل للمالك فقط.'))}</p>`}
    <button type="button" class="btn sm" id="rcpadd" ${list.some(r => !r.active) ? '' : 'disabled'}>${esc(tr('+ إضافة مستلم'))}</button>`;
const edit = r => {
const d = modal(tr('تقارير') + ' · ' + uN(r.name), `${r.email ? '' : `<div class="err">${esc(tr('لا يوجد بريد لهذا المستخدم: أضف بريده في ملف الموظف ليصله التقرير.'))}</div>`}
      <div class="small muted">${esc(tr(ROLES[r.role] || r.role))}${r.email ? ' · ' + esc(r.email) : ''}</div>
      <h4 style="margin:12px 0 6px">${esc(tr('التقارير التي تصله'))}</h4><div class="row" style="flex-wrap:wrap;gap:6px 14px">${RPT_KS.map(([k, t]) => `<label class="row small" style="gap:5px"><input type="checkbox" data-rk2="${k}" style="width:auto" ${r.kinds.includes(k) ? 'checked' : ''}> ${esc(tr(t))}</label>`).join('')}</div>
      <h4 style="margin:12px 0 6px">${esc(tr('الأقسام التي تظهر في تقريره'))}</h4><div class="row" style="flex-wrap:wrap;gap:6px 14px">${SEC.map(([k, t]) => `<label class="row small" style="gap:5px"><input type="checkbox" data-rs2="${k}" style="width:auto" ${r.sections.includes(k) ? 'checked' : ''}> ${esc(tr(t))}</label>`).join('')}</div>
      <p class="small muted" style="margin-top:10px">${esc(tr('«لوحة الإدارة التنفيذية» تعني التقرير كاملا بكل الأقسام. اختر ما يخص عمله فقط: الأرقام التي تصله تخرج من النظام إلى بريده.'))}</p>
      <div class="fg">${deps.length ? field('قسمه (أرقام الموظفين والحضور لقسمه فقط)', `<select id="rcpd"><option value="">${esc(tr('كل الأقسام'))}</option>${deps.map(x => opt(x.id, (LANG === 'en' && x.name_en) || uN(x.name), r.dept_id || (r.active ? '' : r.heads || ''))).join('')}</select>`) : ''}
        ${brs.length ? field('فرعه', `<select id="rcpb">${(r.branches || []).length ? '' : `<option value="">${esc(tr('كل الفروع'))}</option>`}${brs.filter(x => !(r.branches || []).length || r.branches.includes(x.id)).map(x => opt(x.id, x.code + ' · ' + ((LANG === 'en' && x.name_en) || uN(x.name)), r.branch_id || '')).join('')}</select>`) : ''}</div>
      ${(r.branches || []).length ? `<p class="small muted">${esc(tr('هذا المستخدم مقيد بفروعه: يصله تقرير فرعه فقط.'))}</p>` : ''}
      ${r.active ? `<label class="row small" style="gap:6px;margin-top:8px"><input type="checkbox" id="rcpoff" style="width:auto"> ${esc(tr('إيقاف إرسال التقارير له'))}</label>` : ''}`, { ok: 'حفظ', onOk: async () => {
const ks = $$('[data-rk2]', d).filter(x => x.checked).map(x => x.dataset.rk2), ss = $$('[data-rs2]', d).filter(x => x.checked).map(x => x.dataset.rs2), off = !!($('#rcpoff', d) && $('#rcpoff', d).checked);
await db.rpc('report_recipient_save', { p_company: S.cid, p_user: r.user_id, p_sections: ss, p_kinds: ks, p_active: !off, p_dept: ($('#rcpd', d) || {}).value || null, p_branch: ($('#rcpb', d) || {}).value || null });
toast(tr('تم الحفظ')); recipientsBox(box); } });
};
const kbox = ks => `<h4 style="margin:12px 0 6px">${esc(tr('التقارير التي تصله'))}</h4><div class="row" style="flex-wrap:wrap;gap:6px 14px">${RPT_KS.map(([k, t]) => `<label class="row small" style="gap:5px"><input type="checkbox" data-rdk="${k}" style="width:auto" ${ks.includes(k) ? 'checked' : ''}> ${esc(tr(t))}</label>`).join('')}</div>
      <p class="small muted">${esc(tr('من يصله تقرير آخر من قبل يبقى على مواعيده، وتعدّلها من القائمة التي تحت.'))}</p>`, RDK = ['day', 'week', 'month'], kval = d => $$('[data-rdk]', d).filter(x => x.checked).map(x => x.dataset.rdk);
$$('[data-rdep]', box).forEach(b => b.onclick = () => {
const k = b.dataset.rdep, cur = whoGets(k).map(r => r.user_id), s = whoSug(k), pick = new Set(cur.length ? cur : s ? [s.user_id] : []);
const ord = [...list].sort((x, y) => pick.has(y.user_id) - pick.has(x.user_id) || (x.role === 'employee') - (y.role === 'employee') || String(x.name).localeCompare(String(y.name)));
const d = modal(tr('تقرير') + ' ' + tr(SEC.find(x => x[0] === k)[1]), `<input type="search" id="rdq" placeholder="${esc(tr('ابحث بالاسم'))}" aria-label="${esc(tr('ابحث بالاسم'))}"><div id="rdl" style="max-height:260px;overflow:auto;margin-top:8px"></div>
      ${k === 'legal' || k === 'grc' || k === 'it' ? `<p class="small muted">${esc(tr('أعداد فقط: لا تظهر القضايا السرية ولا البلاغات.'))}</p>` : ''}${kbox(RDK)}`, { onOk: async () => {
await db.rpc('report_section_assign', { p_company: S.cid, p_section: k, p_users: [...pick], p_kinds: kval(d) }); toast(tr('تم الحفظ')); recipientsBox(box); } });
const draw = () => { const q = $('#rdq', d).value, hit = ord.filter(r => arHit(r.name, q));
$('#rdl', d).innerHTML = hit.slice(0, 60).map(r => `<label class="row small" style="gap:8px;padding:5px 0"><input type="checkbox" data-rdu="${r.user_id}" style="width:auto" ${pick.has(r.user_id) ? 'checked' : ''}> <span><b data-nt>${esc(r.name)}</b> <span class="muted">${esc(tr(ROLES[r.role] || r.role))}${r.email ? '' : ' · <span class="bad">' + esc(tr('لا يوجد بريد')) + '</span>'}</span></span></label>`).join('')
|| `<p class="small muted">${esc(tr('لا توجد نتائج'))}</p>`; $$('[data-rdu]', d).forEach(c => c.onchange = () => { if (c.checked) pick.add(c.dataset.rdu); else pick.delete(c.dataset.rdu); }); };
$('#rdq', d).oninput = draw; draw(); });
if ($('#rdsug', box)) $('#rdsug', box).onclick = () => {
const d = modal(tr('تعيين المقترحين'), `<p class="small muted" style="margin-top:0">${esc(tr('اقترحهم وعد من رؤساء الأقسام والأدوار وفرق العمل. راجعهم قبل الحفظ.'))}</p>${free.map(([k, t]) => { const s = whoSug(k); return `<label class="row small" style="gap:8px;padding:5px 0"><input type="checkbox" data-rds="${k}" style="width:auto" checked> <span><b>${esc(tr(t))}</b> ← <span data-nt>${esc(s.name)}</span>${s.email ? '' : ' <span class="bad">(' + esc(tr('لا يوجد بريد')) + ')</span>'}</span></label>`; }).join('')}${kbox(RDK)}`, { onOk: async () => {
const ks = kval(d); for (const c of $$('[data-rds]', d).filter(x => x.checked)) await db.rpc('report_section_assign', { p_company: S.cid, p_section: c.dataset.rds, p_users: [whoSug(c.dataset.rds).user_id], p_kinds: ks });
toast(tr('تم الحفظ')); recipientsBox(box); } }); };
$$('[data-rcp]', box).forEach(b => b.onclick = () => edit(on.find(r => r.user_id === b.dataset.rcp)));
$('#rcpadd', box).onclick = () => {
const rest = list.filter(r => !r.active).sort((a, b) => (a.role === 'employee') - (b.role === 'employee') || String(a.name).localeCompare(String(b.name)));
const d = modal(tr('إضافة مستلم للتقارير'), field('المستخدم', `<select id="rcpu">${rest.map(r => `<option value="${r.user_id}">${esc(uN(r.name))} · ${esc(tr(ROLES[r.role] || r.role))}</option>`).join('')}</select>`), { ok: 'التالي', onOk: () => {
const r = rest.find(x => x.user_id === $('#rcpu', d).value); if (!r) return;
setTimeout(() => edit(Object.assign({}, r, { kinds: r.kinds.length ? r.kinds : ['week', 'month'], sections: r.sections.length ? r.sections : rptSecFor(r.role) })), 0); } });
};
}
