void 's';
const OKR_SCOPE = { company: 'المنشأة', department: 'القسم', employee: 'الموظف' };
const okrPct = k => { const span = n0(k.target) - n0(k.start_value); return span ? Math.max(0, Math.min(1, (n0(k.current) - n0(k.start_value)) / span)) : 0; };
const okrPeriods = () => { const y = +today().slice(0, 4), q = Math.ceil(+today().slice(5, 7) / 3), out = [];
for (const yy of [y - 1, y, y + 1]) out.push(String(yy), yy + '-H1', yy + '-H2', yy + '-Q1', yy + '-Q2', yy + '-Q3', yy + '-Q4');
return { list: out, cur: y + '-Q' + q }; };
const okrPeriodName = p => { const m = /^(\d{4})(?:-(Q|H)(\d))?$/.exec(p) || []; return !m[2] ? tr('سنة') + ' ' + m[1] : (m[2] === 'Q' ? tr('الربع') + ' ' + m[3] : tr('النصف') + ' ' + m[3]) + ' · ' + m[1]; };
VIEWS['#/okrs'] = async (page, arg, q) => {
const P = okrPeriods(), period = q.get('p') || LS.get('waad.okrp') || P.cur; LS.set('waad.okrp', period);
const [objs, krs, em, deps] = await Promise.all([db.get('okr_objectives', { company_id: 'eq.' + S.cid, period: 'eq.' + period, order: 'scope,created_at' }),
db.get('okr_key_results', { company_id: 'eq.' + S.cid, order: 'updated_at' }), employeesMap(true), db.get('departments', { company_id: 'eq.' + S.cid, select: 'id,name', order: 'name' }).catch(() => [])]);
const km = {}; krs.forEach(k => (km[k.objective_id] = km[k.objective_id] || []).push(k));
const dm = {}; deps.forEach(d => dm[d.id] = d.name);
const team = Object.values(em).filter(e => (!e.end_date || e.end_date >= today()) && (isHR() || e.manager_id === S.emp));
const canAdd = isHR() || team.length > 0;
const mine = o => o.employee_id && o.employee_id === S.emp;
const manage = o => isHR() || (o.employee_id && em[o.employee_id] && em[o.employee_id].manager_id === S.emp);
const prog = o => { const ks = km[o.id] || []; return ks.length ? ks.reduce((a, k) => a + okrPct(k), 0) / ks.length : 0; };
const owner = o => o.scope === 'company' ? (S.company || {}).name || '' : o.scope === 'department' ? dm[o.department_id] || '' : (em[o.employee_id] || {}).full_name || '';
const bar = p => `<div style="height:8px;background:var(--line);border-radius:4px;overflow:hidden"><i style="display:block;height:100%;width:${Math.round(p * 100)}%;background:${p >= .7 ? 'var(--ok)' : p >= .4 ? 'var(--brand-blue,#217FE1)' : 'var(--wait)'}"></i></div>`;
const card = o => { const p = prog(o);
return `<div class="card" style="margin-bottom:12px"><div class="row" style="justify-content:space-between;gap:8px;align-items:flex-start"><div><span class="badge">${esc(tr(OKR_SCOPE[o.scope]))}: ${esc(owner(o))}</span><h3 style="margin:6px 0">${esc(uT(o.title))}</h3></div>
      <div style="min-width:120px;text-align:end"><b class="num">${Math.round(p * 100)}%</b>${manage(o) ? ` <button class="btn sm" data-oe="${o.id}">${esc(tr('تعديل'))}</button>` : ''}</div></div>${bar(p)}
      <div style="margin-top:10px">${(km[o.id] || []).map(k => `<div class="row" style="gap:8px;align-items:center;margin:6px 0;flex-wrap:wrap"><span style="flex:1;min-width:160px">${esc(uT(k.title))}</span>
        <span class="small num">${r2(n0(k.current))} / ${r2(n0(k.target))}${k.unit ? ' ' + esc(uN(k.unit)) : ''}</span><span class="num small" style="width:42px">${Math.round(okrPct(k) * 100)}%</span>
        ${manage(o) || mine(o) ? `<button class="btn sm" data-kp="${k.id}">${esc(tr('تحديث'))}</button>` : ''}</div>`).join('') || `<p class="muted small">${esc(tr('لا توجد نتائج رئيسية'))}</p>`}</div></div>`; };

const tv = q.get('v') === 'team' && !isHR(), inTree = o => !!(o.employee_id && o.employee_id !== S.emp && em[o.employee_id]);
const groups = [['company', objs.filter(o => o.scope === 'company')], ['department', objs.filter(o => o.scope === 'department')], ['employee', objs.filter(o => o.scope === 'employee' && (!tv || inTree(o)))]];
page.innerHTML = `<div class="head"><div><h1>${esc(tr('الأهداف والنتائج الرئيسية (OKRs)'))}</h1><div class="muted">${esc(tr('هدف واضح وثلاث إلى خمس نتائج قابلة للقياس لكل فترة، ويرى الجميع تقدم أهداف المنشأة والأقسام.'))}</div></div>
      <div class="row" style="gap:6px"><select id="okp" style="width:auto">${P.list.map(p => opt(p, okrPeriodName(p), period)).join('')}</select>${canAdd ? `<button class="btn pri" id="okn">${esc(tr('هدف جديد'))}</button>` : ''}</div></div>
    ${objs.length ? groups.filter(g => g[1].length).map(([k, xs]) => `<h2>${esc(tr({ company: 'أهداف المنشأة', department: 'أهداف الأقسام', employee: 'أهداف الموظفين' }[k]))}</h2>` + xs.map(card).join('')).join('')
: `<div class="card"><p class="muted">${esc(tr('لا توجد أهداف لهذه الفترة بعد.'))}</p></div>`}`;
$('#okp', page).onchange = e => { location.hash = '#/okrs?p=' + e.target.value; };
const form = o => { const ks = o ? (km[o.id] || []) : [];
const krRow = (k, i) => `<tr><td><input data-k="t" value="${esc(k ? k.title : '')}" maxlength="200" aria-label="${esc(tr('النتيجة'))} ${i + 1}" style="min-width:180px"></td><td><input data-k="s" type="number" step="0.01" value="${k ? n0(k.start_value) : 0}" style="width:80px"></td>
      <td><input data-k="g" type="number" step="0.01" value="${k ? n0(k.target) : ''}" style="width:90px"></td><td><input data-k="u" value="${esc(k ? k.unit || '' : '')}" maxlength="20" style="width:70px"></td><td><input type="hidden" data-k="id" value="${k ? k.id : ''}"></td></tr>`;
const d = modal(o ? tr('تعديل الهدف') : tr('هدف جديد'), `<div class="fg">${field('الهدف', inp('t', o && o.title, 'maxlength="200" required'), 'wide')}
        ${field('الفترة', `<select name="p">${P.list.map(p => opt(p, okrPeriodName(p), o ? o.period : period)).join('')}</select>`)}
        ${field('لمن', `<select name="sc">${(isHR() ? ['company', 'department', 'employee'] : ['employee']).map(s => opt(s, tr(OKR_SCOPE[s]), o ? o.scope : (isHR() ? 'company' : 'employee'))).join('')}</select>`)}
        <div data-s="department">${field('القسم', `<select name="dep">${deps.map(x => opt(x.id, uN(x.name), o && o.department_id)).join('')}</select>`)}</div>
        <div data-s="employee">${field('الموظف', `<select name="emp">${team.map(e => opt(e.id, uT(e.full_name), o && o.employee_id)).join('')}</select>`)}</div>
        <div class="wide"><label>${esc(tr('النتائج الرئيسية (من 1 إلى 5)'))}</label><div class="tw"><table class="lines"><thead><tr><th>${esc(tr('النتيجة'))}</th><th>${esc(tr('من'))}</th><th>${esc(tr('المستهدف'))}</th><th>${esc(tr('الوحدة'))}</th><th></th></tr></thead>
          <tbody id="okk">${[0, 1, 2, 3, 4].map(i => krRow(ks[i], i)).join('')}</tbody></table></div></div>
        ${o ? `<div class="wide"><button type="button" class="btn danger sm" id="okdel">${esc(tr('حذف الهدف'))}</button></div>` : ''}</div>`, {
wide: true, onOk: async f => {
const rows = $$('#okk tr').map(tr => ({ id: $('[data-k=id]', tr).value, title: $('[data-k=t]', tr).value.trim(), start_value: +$('[data-k=s]', tr).value || 0, target: $('[data-k=g]', tr).value, unit: $('[data-k=u]', tr).value.trim() || null }));
const use = rows.filter(r => r.title); if (!use.length) throw new Error(tr('أضف نتيجة رئيسية واحدة على الأقل'));
if (use.some(r => r.target === '' || +r.target === r.start_value)) throw new Error(tr('المستهدف مطلوب ويختلف عن نقطة البداية'));
const row = { title: f.t.trim(), period: f.p, scope: f.sc, department_id: f.sc === 'department' ? f.dep : null, employee_id: f.sc === 'employee' ? f.emp : null };
let oid = o && o.id;
if (oid) await db.upd('okr_objectives', { id: 'eq.' + oid }, row); else { const [n] = await db.ins('okr_objectives', Object.assign(row, { company_id: S.cid })); oid = n.id; }
for (const r of rows) { const v = { title: r.title, start_value: r.start_value, target: +r.target, unit: r.unit };
if (r.id && !r.title) await db.del('okr_key_results', { id: 'eq.' + r.id });
else if (r.id) await db.upd('okr_key_results', { id: 'eq.' + r.id }, v);
else if (r.title) await db.ins('okr_key_results', Object.assign(v, { company_id: S.cid, objective_id: oid, current: r.start_value })); }
toast(tr('تم الحفظ')); route(); } });
const sync = () => { const sc = d.querySelector('[name=sc]').value; $$('[data-s]', d).forEach(x => x.hidden = x.dataset.s !== sc); };
d.querySelector('[name=sc]').onchange = sync; sync();
if ($('#okdel', d)) $('#okdel', d).onclick = async () => { if (!await confirmBox(tr('حذف الهدف'), tr('يُحذف الهدف ونتائجه الرئيسية.'), tr('حذف'))) return; await db.del('okr_objectives', { id: 'eq.' + o.id }); toast(tr('حُذف')); route(); };
};
if ($('#okn', page)) $('#okn', page).onclick = () => form(null);
$$('[data-oe]', page).forEach(b => b.onclick = () => form(objs.find(o => o.id === b.dataset.oe)));
$$('[data-kp]', page).forEach(b => b.onclick = () => { const k = krs.find(x => x.id === b.dataset.kp);
modal(tr('تحديث التقدم'), `<p>${esc(uT(k.title))}</p>${field('القيمة الحالية', inp('v', n0(k.current), 'type="number" step="0.01" required'))}<p class="muted small">${esc(tr('من'))} <span class="num">${r2(n0(k.start_value))}</span> ${esc(tr('إلى'))} <span class="num">${r2(n0(k.target))}</span>${k.unit ? ' ' + esc(uN(k.unit)) : ''}</p>`,
{ onOk: async f => { await db.rpc('okr_progress', { p_kr: k.id, p_value: +f.v }); toast(tr('تم الحفظ')); route(); } }); });
};
