void 's';
async function itHistory(entity, id) {
const rows = await db.rpc('it_history', { p_company: S.cid, p_entity: entity, p_id: id });
modal(tr('سجل التغييرات'), rows.length ? rows.map(h => `<div class="small" style="border-bottom:1px solid var(--line);padding:6px 0"><b>${esc(h.by)}</b> · ${esc(tr({ insert: 'إضافة', update: 'تعديل', delete: 'حذف' }[h.action] || h.action))} · ${itDT(h.at)}
    ${h.fields ? `<div class="muted" dir="auto">${Object.entries(h.fields).map(([k, v]) => `${esc(k)}: ${esc(JSON.stringify(v[0]))} ← ${esc(JSON.stringify(v[1]))}`).join('<br>')}</div>` : ''}</div>`).join('') : `<p class="muted">${esc(tr('لا توجد تغييرات مسجلة'))}</p>`, { wide: true });
}
async function itAssetView(a, ctx, book) {
const hist = await db.rpc('it_asset_history', { p_asset: a.id }).catch(() => []);
const fin = typeof can === 'function' && can('je');
const B = (id, t, cls = '') => `<button type="button" class="btn sm ${cls}" data-aa="${id}">${esc(tr(t))}</button>`;
const acts = [B('edit', 'تعديل البيانات')];
if (['in_stock', 'repair'].includes(a.status)) acts.push(B('assign', 'تسليم لموظف', 'pri'));
if (a.status === 'assigned') acts.push(B('return', 'استرجاع'));
if (a.status === 'ordered') acts.push(B('received', 'استلام'));
if (['in_stock', 'assigned'].includes(a.status)) acts.push(B('repair_out', 'إرسال للصيانة'));
if (a.status === 'repair') acts.push(B('repair_in', 'عاد من الصيانة'));
if (!['disposed'].includes(a.status)) acts.push(B('maintenance', 'تسجيل صيانة وتكلفتها'));
if (['in_stock', 'assigned', 'repair'].includes(a.status)) acts.push(B('lost', 'مفقود', 'danger'));
if (a.status === 'lost') acts.push(B('found', 'وُجد'));
if (!['assigned', 'disposed'].includes(a.status)) acts.push(B('dispose', 'إتلاف أو تخلص', 'danger'));
acts.push(B('label', 'طباعة الملصق'), B('history', 'سجل التغييرات'));
if (fin && !a.fixed_asset_id && a.cost) acts.push(B('fa', 'تسجيل في الأصول الثابتة'));
const maint = hist.filter(h => h.cost).reduce((s, h) => s + +h.cost, 0);
const d = modal(a.tag + ' · ' + tr(IT_KIND[a.kind]), `<p class="small" style="margin-top:0"><span class="badge">${esc(tr(IT_AST[a.status]))}</span> ${esc([a.brand, a.model].filter(Boolean).join(' '))}${a.serial ? ' · <span dir="ltr">' + esc(a.serial) + '</span>' : ''}
      ${a.employee_id ? ' · ' + esc(ctx.en(a.employee_id)) : ''}${a.cost ? ' · ' + money(a.cost) : ''}${maint ? ' · ' + esc(tr('الصيانة')) + ' ' + money(maint) : ''}${book ? ` · ${esc(tr('الأصل الثابت'))} <span class="num">${esc(book.code)}</span> (${money(book.cost - book.depreciated)})` : ''}
      ${a.wipe_ref ? ` · ${esc(tr('شهادة مسح البيانات'))} <span class="num">${esc(a.wipe_ref)}</span>` : ''}</p>
    <div class="row" style="gap:6px;flex-wrap:wrap;margin-bottom:10px">${acts.join('')}</div>
    <h3>${esc(tr('حياة الجهاز'))}</h3>${hist.length ? hist.map(h => `<div class="small" style="border-bottom:1px solid var(--line);padding:5px 0"><b>${esc(tr(IT_EV[h.kind] || h.kind))}</b>${h.employee ? ' · ' + esc(uT(h.employee)) : ''}${h.cost ? ' · ' + money(h.cost) : ''} · ${itDT(h.at)} · ${esc(h.by || '')}
      ${h.sign ? ` <span class="badge ${h.sign === 'signed' ? 'ok' : 'wait'}">${esc(tr(h.sign === 'signed' ? 'وقّع الاستلام' : h.sign === 'pending' ? 'بانتظار التوقيع' : 'أُلغي التوقيع'))}</span>` : ''}${h.note ? `<div class="muted">${esc(uN(h.note))}</div>` : ''}</div>`).join('') : `<p class="muted small">—</p>`}
    <div id="itaf" style="margin-top:10px"></div>`, { wide: true });
fileBox($('#itaf', d), 'it_files', 'ref_id', a.id).catch(() => {});
const run = async (fn, args, msg) => { try { const r = await db.rpc(fn, args); toast(tr(msg)); route(); return r; } catch (e) { toast(e.message); } };
$$('[data-aa]', d).forEach(b => b.onclick = async () => { const k = b.dataset.aa; d.close();
if (k === 'edit') return itAssetForm(a);
if (k === 'history') return itHistory('it_assets', a.id);
if (k === 'label') { const w = document.createElement('div'); w.innerHTML = `<div style="text-align:center;width:60mm"><div style="font-size:9pt">${esc(S.company && uN(S.company.name) || '')}</div>${barcodeSvg(a.tag, { h: 30 })}<b>${esc(a.tag)}</b></div>`; return printWith(w.firstElementChild, '@page{size:70mm 40mm;margin:3mm}'); }
if (k === 'assign') return dlg(tr('تسليم لموظف'), `<div class="fg">${field('الموظف', ctx.empSel('emp', '', true), 'wide')}${field('ملاحظة', inp('note', '', 'maxlength="500"'), 'wide')}
        <label class="row wide" style="gap:8px"><input type="checkbox" name="sign" style="width:auto" checked> ${esc(tr('اطلب توقيع الموظف على الاستلام في «توقيعاتي»'))}</label>
        <p class="muted small wide">${esc(tr('يُسجَّل الجهاز عهدة على الموظف فتظهر في مخالصته عند انتهاء خدمته.'))}</p></div>`,
async f => { await db.rpc('it_asset_assign', { p_asset: a.id, p_emp: f.emp, p_note: blank(f.note), p_sign: !!f.sign }); toast(tr('سُلّم الجهاز وسُجّلت العهدة')); });
if (k === 'return') return dlg(tr('استرجاع'), `<div class="fg"><label class="row wide" style="gap:8px"><input type="checkbox" name="dmg" style="width:auto"> ${esc(tr('به تلف (يذهب للصيانة)'))}</label>${field('ملاحظة', inp('note', '', 'maxlength="500"'), 'wide')}</div>`,
async f => { await db.rpc('it_asset_return', { p_asset: a.id, p_damaged: !!f.dmg, p_note: blank(f.note) }); toast(tr('استُرجع الجهاز وأُغلقت العهدة')); });
if (['maintenance', 'repair_out', 'repair_in', 'lost', 'found', 'received'].includes(k)) return dlg(tr(IT_EV[k] || 'صيانة'), `<div class="fg">${['maintenance', 'repair_in'].includes(k) ? field('التكلفة', inp('cost', '', 'type="number" min="0" step="0.01"')) : ''}${field('ملاحظة', inp('note', '', `maxlength="1000" ${k === 'lost' ? 'required' : ''}`), 'wide')}</div>`,
async f => { await db.rpc('it_asset_event', { p_asset: a.id, p_kind: k, p_cost: f.cost ? +f.cost : null, p_note: blank(f.note) }); });
if (k === 'dispose') return dlg(tr('إتلاف أو تخلص'), `<div class="fg">${field('الطريقة', itSel('m', IT_DISP, 'recycled'))}${field('رقم شهادة مسح البيانات', inp('w', '', 'maxlength="120"'))}${field('ملاحظة', inp('note', '', 'maxlength="500"'), 'wide')}
        <p class="muted small wide">${esc(tr('الأجهزة التي تحفظ بيانات لا يُتخلص منها قبل مسح بياناتها وتسجيل رقم الشهادة. أرفق الشهادة في مرفقات الجهاز.'))}</p></div>`,
async f => { const r = await db.rpc('it_asset_dispose', { p_asset: a.id, p_method: f.m, p_wipe_ref: f.w, p_note: blank(f.note) });
toast(r && r.fixed_asset_to_dispose ? tr('أُتلف الجهاز. على المالية استبعاد الأصل الثابت') + ' ' + r.fixed_asset_to_dispose : tr('أُتلف الجهاز')); });
if (k === 'fa') return dlg(tr('تسجيل في الأصول الثابتة'), `<div class="fg">${field('العمر الإنتاجي (أشهر)', inp('life', '36', 'type="number" min="1" max="600" required'))}${field('الفئة', inp('cat', tr('تقنية المعلومات'), 'maxlength="60"'))}
        <p class="muted small wide">${esc(tr('يُضاف الجهاز لسجل الأصول الثابتة بتكلفته ليُهلك شهريا، بلا قيد شراء جديد لأن فاتورة الشراء قيدته.'))}</p></div>`,
async f => { await db.rpc('it_asset_capitalize', { p_asset: a.id, p_life_months: +f.life, p_category: blank(f.cat) }); toast(tr('سُجّل في الأصول الثابتة')); });
});
}
async function itReceivePo() {
const pos = await db.rpc('it_po_list', { p_company: S.cid }).catch(() => []);
dlg(tr('استلام من أمر شراء'), `<div class="fg">${field('أمر الشراء', `<select name="po"><option value="">${esc(tr('بدون أمر شراء'))}</option>${pos.map(p => opt(p.id, p.no + ' · ' + (uT(p.party) || '') + ' · ' + p.date)).join('')}</select>`, 'wide')}
      ${field('الأجهزة (سطر لكل جهاز: الوسم | النوع | الشركة | الطراز | الرقم التسلسلي | التكلفة)', `<textarea name="rows" rows="6" dir="ltr" placeholder="LT-101 | laptop | Dell | 7440 | SN123 | 4600" required></textarea>`, 'wide')}
      <p class="muted small wide">${esc(tr('الأنواع'))}: ${Object.keys(IT_KIND).join(', ')}</p>
      <label class="row wide" style="gap:8px"><input type="checkbox" name="ord" style="width:auto"> ${esc(tr('طُلبت ولم تصل بعد'))}</label></div>`,
async f => { const rows = f.rows.split('\n').map(l => l.trim()).filter(Boolean).map(l => { const [tag, kind, brand, model, serial, cost] = l.split('|').map(x => (x || '').trim());
return { tag, kind: IT_KIND[kind] ? kind : 'other', brand, model, serial, cost: cost && !isNaN(+cost) ? +cost : '', ordered: !!f.ord }; });
const n = await db.rpc('it_assets_receive', { p_company: S.cid, p_po: blank(f.po), p_rows: rows }); toast(tr('سُجّل') + ' ' + n + ' ' + tr('جهاز')); }, { wide: true });
}
async function itSoftwareTab(box, ctx) {
const [sw, su, ven, sam, cc] = await Promise.all([db.get('it_software', { company_id: 'eq.' + S.cid, order: 'name' }), db.get('it_software_users', { company_id: 'eq.' + S.cid }),
db.get('it_vendors', { company_id: 'eq.' + S.cid, order: 'name', select: 'id,name' }).catch(() => []), db.rpc('it_sam_report', { p_company: S.cid }).catch(() => ({ software: [], unlicensed: [] })),
db.get('cost_centers', { company_id: 'eq.' + S.cid, select: 'id,name', order: 'name' }).catch(() => [])]);
const users = id => su.filter(u => u.software_id === id);
const yearCost = s => !s.cost ? 0 : s.billing === 'monthly' ? s.cost * 12 : s.billing === 'yearly' ? s.cost : 0;
const form = s => dlg(s ? uN(s.name) : tr('برنامج أو اشتراك'), `<div class="fg">${field('الاسم', inp('name', s ? s.name : '', 'maxlength="120" required'))}${field('المزوّد', inp('vendor', s ? s.vendor || '' : '', 'maxlength="120"'))}
      ${ven.length ? field('مورد التقنية', `<select name="vid">${none(s && s.vendor_id)}${ven.map(v => opt(v.id, uN(v.name), s && s.vendor_id)).join('')}</select>`) : ''}
      ${field('النوع', `<select name="kind">${Object.entries(IT_SWK).map(([k, v]) => opt(k, tr(v), s ? s.kind : 'subscription')).join('')}</select>`)}${field('نوع الترخيص', itSel('lic', IT_LIC, s ? s.license_type : 'user'))}
      ${field('عدد التراخيص', inp('seats', s && s.seats != null ? s.seats : '', 'type="number" min="0"'))}${field('تكلفة الترخيص الواحد في السنة', inp('unit', s && s.unit_cost != null ? s.unit_cost : '', 'type="number" min="0" step="0.01"'))}
      ${field('التكلفة', inp('cost', s ? s.cost || '' : '', 'type="number" min="0" step="0.01"'))}${field('الدفع', `<select name="bill">${Object.entries(IT_BILL).map(([k, v]) => opt(k, tr(v), s ? s.billing : 'yearly')).join('')}</select>`)}
      ${field('التجديد في', `<input type="date" name="ren" value="${esc(s ? s.renews_on || '' : '')}">`)}${field('المسؤول', ctx.empSel('own', s ? s.owner_emp : ''))}
      ${cc.length ? field('مركز التكلفة', `<select name="cc">${none(s && s.cost_center_id)}${cc.map(c => opt(c.id, uN(c.name), s && s.cost_center_id)).join('')}</select>`) : ''}
      ${field('يُسترجع الترخيص بعد عدم الاستخدام (أيام)', inp('rd', s ? s.reclaim_days : 90, 'type="number" min="7" max="730"'))}
      ${field('ملاحظات', `<textarea name="notes" rows="2" maxlength="1000">${esc(s ? s.notes || '' : '')}</textarea>`, 'wide')}
      ${s ? field('المستخدمون', `<select name="users" multiple size="8" style="height:auto">${ctx.act.map(e => `<option value="${e.id}" ${users(s.id).some(u => u.employee_id === e.id) ? 'selected' : ''}>${esc(uT(e.full_name))}</option>`).join('')}</select>`, 'wide') : ''}
      ${s ? field('الحالة', `<select name="act">${opt('true', tr('نشط'), String(s.active))}${opt('false', tr('موقوف'), String(s.active))}</select>`) : ''}</div>`,
async (f, d) => { const row = { name: f.name.trim(), vendor: blank(f.vendor), vendor_id: blank(f.vid), kind: f.kind, license_type: f.lic, seats: f.seats === '' ? null : +f.seats, unit_cost: f.unit === '' ? null : +f.unit,
cost: blank(f.cost), billing: f.bill, renews_on: blank(f.ren), owner_emp: blank(f.own), cost_center_id: blank(f.cc), reclaim_days: +f.rd || 90, notes: blank(f.notes) };
if (!s) { await db.ins('it_software', Object.assign(row, { company_id: S.cid })); return; }
await db.upd('it_software', { id: 'eq.' + s.id }, Object.assign(row, { active: f.act === 'true' }));
const want = [...$('select[name=users]', d).selectedOptions].map(o => o.value), had = users(s.id).map(u => u.employee_id);
for (const e of want.filter(x => !had.includes(x))) await db.ins('it_software_users', { software_id: s.id, employee_id: e, company_id: S.cid });
for (const e of had.filter(x => !want.includes(x) && $(`select[name=users] option[value="${x}"]`, d))) await db.del('it_software_users', { software_id: 'eq.' + s.id, employee_id: 'eq.' + e }); }, { wide: true });
box.innerHTML = '';
itCard(box, { title: 'البرامج والاشتراكات', rows: sw, add: '+ برنامج', onRow: form, empty: 'لا توجد برامج مسجلة',
note: tr('التكلفة السنوية للاشتراكات النشطة') + ': ' + moneyN(sw.filter(s => s.active).reduce((a, s) => a + yearCost(s), 0)),
cols: [{ t: 'البرنامج', h: s => `<b>${esc(uN(s.name))}</b>${s.active ? '' : ` <span class="badge">${esc(tr('موقوف'))}</span>`}<div class="small muted">${esc(s.vendor || '')} · ${esc(tr(IT_SWK[s.kind]))} · ${esc(tr(IT_LIC[s.license_type] || ''))}</div>` },
{ t: 'التراخيص', r: 1, h: s => { const n = users(s.id).length; return `<span class="num ${s.seats != null && n > s.seats ? 'bad' : ''}">${n}${s.seats != null ? ' / ' + s.seats : ''}</span>`; } },
{ t: 'التكلفة', r: 1, h: s => s.cost ? money(s.cost) + ` <span class="small muted">${esc(tr(IT_BILL[s.billing]))}</span>` : '—' },
{ t: 'التجديد', h: s => fdate(s.renews_on) + (s.renews_on && s.renews_on <= addDays(today(), 30) ? ` <span class="badge wait">${esc(tr('قريب'))}</span>` : '') }] });
const c = itCard(box, { title: 'موقف التراخيص', rows: sam.software, empty: 'لا توجد برامج',
note: 'المستخدم فعلا مقابل المملوك. الترخيص لكل جهاز يُعدّ من الأجهزة المثبت عليها البرنامج (من استيراد أداة الجرد لديكم). غير المستخدم: موظف انتهت خدمته أو لم يستخدم البرنامج خلال مدة الاسترجاع.',
head: `<button class="btn" id="itimi">${esc(tr('استيراد البرامج المثبتة'))}</button><button class="btn" id="itimu">${esc(tr('استيراد آخر استخدام'))}</button>`,
cols: [{ t: 'البرنامج', h: s => `<b>${esc(uN(s.name))}</b><div class="small muted">${esc(tr(IT_LIC[s.type] || ''))}</div>` },
{ t: 'المستخدم / المملوك', r: 1, h: s => `<span class="num ${s.seats != null && s.used > s.seats ? 'bad' : ''}">${s.used}${s.seats != null ? ' / ' + s.seats : ''}</span>` },
{ t: 'أجهزة مثبت عليها', r: 1, h: s => s.devices }, { t: 'تكلفة الترخيص', r: 1, h: s => s.seat_cost ? money(s.seat_cost) : '—' },
{ t: 'غير مستخدمة', h: s => s.idle.length ? `${s.idle.map(i => esc(uN(i.name)) + (i.left ? ` <span class="badge bad">${esc(tr('انتهت خدمته'))}</span>` : '')).join('، ')}
          <div><button class="btn sm" data-rcl="${s.id}">${esc(tr('استرجاع'))} ${s.idle.length}</button>${s.seat_cost ? ` <span class="small ok">${esc(tr('توفير'))} ${money(s.seat_cost * s.idle.length)}</span>` : ''}</div>` : '—' }] });
if (sam.unlicensed.length) itCard(box, { title: 'برامج مثبتة بلا ترخيص مسجل', rows: sam.unlicensed, cols: [{ t: 'البرنامج', h: u => esc(uN(u.name)) }, { t: 'الأجهزة', r: 1, h: u => u.devices }] });
$$('[data-rcl]', c).forEach(b => b.onclick = e => { e.stopPropagation(); const s = sam.software.find(x => x.id === b.dataset.rcl);
confirmBox(tr('استرجاع التراخيص'), tr('تُسحب التراخيص غير المستخدمة من') + ' ' + s.idle.map(i => uN(i.name)).join('، '), tr('استرجاع')).then(async ok => { if (!ok) return;
const n = await db.rpc('it_sam_reclaim', { p_software: s.id, p_emps: s.idle.map(i => i.employee) }); toast(tr('استُرجع') + ' ' + n); route(); }); });
$('#itimi', c).onclick = () => itImport('استيراد البرامج المثبتة', 'من تقرير أداة جرد الأجهزة أو إدارة الأجهزة لديكم: عمود للجهاز (الوسم أو الرقم التسلسلي أو اسم الجهاز) واسم البرنامج وإصداره.',
o => { const dv = itDev(o), name = itCol(o, ['name', 'software', 'application', 'display name', 'displayname', 'product', 'البرنامج']); return name ? Object.assign(dv, { name, version: itCol(o, ['version', 'الإصدار']), publisher: itCol(o, ['publisher', 'vendor', 'الناشر']) }) : null; },
rows => db.rpc('it_installs_import', { p_company: S.cid, p_rows: rows }));
$('#itimu', c).onclick = () => dlg(tr('استيراد آخر استخدام'), `<div class="fg">${field('البرنامج', `<select name="sw" required>${sw.map(s => opt(s.id, uN(s.name))).join('')}</select>`, 'wide')}</div>`, async f => {
itImport('استيراد آخر استخدام', 'من تقرير المستخدمين في لوحة إدارة البرنامج: البريد أو الرقم الوظيفي وتاريخ آخر دخول.',
o => { const d = itDate(itCol(o, ['last used', 'lastused', 'last login', 'lastlogin', 'last sign in', 'lastsignin', 'last activity', 'lastactivity', 'آخر استخدام'])); return d ? { email: itCol(o, ['email', 'user', 'username', 'upn', 'البريد']), emp_no: itCol(o, ['emp no', 'empno', 'employee number', 'الرقم الوظيفي']), last_used: d } : null; },
rows => db.rpc('it_usage_import', { p_software: f.sw, p_rows: rows })); });
}
async function itAccessTab(box, ctx) {
const [ac, sys] = await Promise.all([db.get('it_access', { company_id: 'eq.' + S.cid, order: 'revoked_on.nullsfirst,system' }), db.get('it_systems', { company_id: 'eq.' + S.cid, order: 'name' }).catch(() => [])]);
const sm = {}; sys.forEach(s => sm[s.id] = s);
const live = ac.filter(a => !a.revoked_on), days = a => { const s = sm[a.system_id]; return a.privileged ? (s ? s.priv_review_days : 30) : (s ? s.review_days : 90); };
const due = a => !a.revoked_on && (a.reviewed_on || a.granted_on) < addDays(today(), -days(a));
const who = (S.myEmp && S.myEmp.full_name) || S.session.user.email;
const form = a => { const d = dlg(a ? a.system : tr('صلاحية جديدة'), `<div class="fg">${field('الموظف', ctx.empSel('emp', a ? a.employee_id : '', true))}
        ${field('النظام', `<select name="sid">${none(a && a.system_id, tr('نظام آخر (اكتب اسمه)'))}${sys.filter(s => !s.is_waad && s.active).map(s => opt(s.id, uN(s.name), a && a.system_id)).join('')}</select>`)}
        ${field('اسم النظام', `<input name="sys" list="itsys" maxlength="120" value="${esc(a ? a.system : '')}"><datalist id="itsys">${['البريد الإلكتروني', 'الخدمات المصرفية للشركات', 'التخزين السحابي', 'نظام المحاسبة السابق', 'الشبكة الداخلية (VPN)', 'منصة قوى', 'منصة مدد', 'التأمينات الاجتماعية', 'فاتورة (زاتكا)'].map(x => `<option value="${esc(x)}">`).join('')}</datalist>`)}
        ${field('المستوى', `<input name="lvl" list="itlvl" maxlength="80" value="${esc(a ? a.level || '' : '')}" placeholder="${esc(tr('مثال: مدير، قراءة فقط'))}"><datalist id="itlvl"></datalist>`)}
        ${field('تاريخ المنح', `<input type="date" name="on" value="${esc(a ? a.granted_on : today())}" required>`)}${field('تنتهي في (للوصول المؤقت)', `<input type="date" name="exp" value="${esc(a ? a.expires_on || '' : '')}">`)}
        <label class="row" style="gap:8px"><input type="checkbox" name="pv" style="width:auto" ${a && a.privileged ? 'checked' : ''}> ${esc(tr('صلاحية مميزة (مدير نظام)'))}</label>
        ${field('ملاحظات', inp('notes', a ? a.notes || '' : '', 'maxlength="500"'), 'wide')}</div>`,
async f => { if (!f.sid && !(f.sys || '').trim()) throw new Error(tr('اختر النظام أو اكتب اسمه'));
const row = { employee_id: f.emp, system_id: blank(f.sid), system: (f.sys || '').trim() || '-', level: blank(f.lvl), granted_on: f.on, expires_on: blank(f.exp), privileged: !!f.pv, notes: blank(f.notes) };
if (a) await db.upd('it_access', { id: 'eq.' + a.id }, row); else await db.ins('it_access', Object.assign(row, { company_id: S.cid, granted_by: who })); });
const fill = () => { const s = sm[$('select[name=sid]', d).value]; $('#itlvl', d).innerHTML = s ? (s.levels || []).map(l => `<option value="${esc(l)}">`).join('') : ''; };
$('select[name=sid]', d).onchange = fill; fill();
if (a) { const bar = $('.df', d); if (bar) { bar.insertAdjacentHTML('afterbegin', `<button type="button" class="btn" id="ithx">${esc(tr('سجل التغييرات'))}</button>`); $('#ithx', d).onclick = () => { d.close(); itHistory('it_access', a.id); }; } } };
box.innerHTML = '';
const card = itCard(box, { title: 'صلاحيات الموظفين في الأنظمة', rows: live.concat(ac.filter(a => a.revoked_on).slice(0, 100)), add: '+ صلاحية', onRow: form, empty: 'لا توجد صلاحيات مسجلة',
note: 'سجّل كل نظام عند كل موظف، وأكّد كل صلاحية في موعد مراجعتها (الصلاحية المميزة أقصر)، وأغلقها عند انتهاء خدمته. الوصول المؤقت يُغلق وحده عند انتهاء مدته.',
cols: [{ t: 'الموظف', h: a => esc(ctx.en(a.employee_id)) + (ctx.em[a.employee_id] && ctx.em[a.employee_id].end_date && !a.revoked_on ? ` <span class="badge bad">${esc(tr('انتهت خدمته'))}</span>` : '') },
{ t: 'النظام', h: a => esc(a.system) + (a.level ? `<div class="small muted">${esc(a.level)}</div>` : '') + (a.privileged ? ` <span class="badge bad">${esc(tr('مميزة'))}</span>` : '') + (a.expires_on && !a.revoked_on ? ` <span class="badge wait">${esc(tr('حتى'))} ${esc(a.expires_on)}</span>` : '') },
{ t: 'منذ', h: a => fdate(a.granted_on) },
{ t: 'آخر مراجعة', h: a => a.revoked_on ? `<span class="badge">${esc(tr('مغلقة'))} ${esc(a.revoked_on)}</span>${a.revoke_reason ? `<div class="small muted">${esc(a.revoke_reason)}</div>` : ''}` : fdate(a.reviewed_on) + (due(a) ? ` <span class="badge wait">${esc(tr('تحتاج مراجعة'))}</span>` : '') },
{ t: '', h: a => a.revoked_on ? '' : `<div class="row" style="gap:4px;flex-wrap:nowrap"><button class="btn sm" data-itrv="${a.id}">${esc(tr('تأكيد'))}</button><button class="btn sm danger" data-itrk="${a.id}">${esc(tr('إغلاق'))}</button></div>` }] });
$$('[data-itrv]', card).forEach(b => b.onclick = async e => { e.stopPropagation(); await db.upd('it_access', { id: 'eq.' + b.dataset.itrv }, { reviewed_on: today(), reviewed_by: who }); toast(tr('تم التأكيد')); route(); });
$$('[data-itrk]', card).forEach(b => b.onclick = e => { e.stopPropagation(); dlg(tr('إغلاق الصلاحية'), `<div class="fg">${field('السبب', inp('why', '', 'maxlength="500"'), 'wide')}</div>`,
async f => { await db.upd('it_access', { id: 'eq.' + b.dataset.itrk }, { revoked_on: today(), revoked_by: who, revoke_reason: blank(f.why) }); toast(tr('أُغلقت الصلاحية')); }); });
}
async function itChangesTab(box, ctx) {
const [ch, cis, links, fr] = await Promise.all([db.get('it_changes', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 300 }), db.get('it_cis', { company_id: 'eq.' + S.cid, status: 'eq.active', order: 'name', select: 'id,name' }).catch(() => []),
db.get('it_change_cis', { company_id: 'eq.' + S.cid }).catch(() => []), db.get('it_freezes', { company_id: 'eq.' + S.cid, order: 'starts_at' }).catch(() => [])]);
const projs = await db.get('projects', { company_id: 'eq.' + S.cid, select: 'id,name', order: 'name' }).catch(() => []);   
const view = c => { const ed = !c || c.status === 'draft', mine = c ? links.filter(l => l.change_id === c.id).map(l => l.ci_id) : [];
const d = dlg(c ? c.no + ' · ' + uT(c.title) : tr('طلب تغيير'), `<div class="fg">${field('التغيير', inp('title', c ? c.title : '', 'maxlength="200" required' + (ed ? '' : ' disabled')), 'wide')}
        ${field('النوع', `<select name="kind" ${ed ? '' : 'disabled'}>${Object.entries(IT_CHK).map(([k, v]) => opt(k, tr(v), c ? c.kind : 'normal')).join('')}</select>`)}
        ${field('الخطورة', `<select name="risk" ${ed ? '' : 'disabled'}>${Object.entries(IT_RISK).map(([k, v]) => opt(k, tr(v), c ? c.risk : 'medium')).join('')}</select>`)}
        ${field('من', `<input type="datetime-local" name="s" value="${esc(c && c.starts_at ? itLocal(c.starts_at) : '')}" ${ed ? '' : 'disabled'}>`)}${field('إلى', `<input type="datetime-local" name="e" value="${esc(c && c.ends_at ? itLocal(c.ends_at) : '')}" ${ed ? '' : 'disabled'}>`)}
        ${cis.length ? field('العناصر المتأثرة', `<select name="cis" multiple size="5" style="height:auto" ${ed ? '' : 'disabled'}>${cis.map(x => `<option value="${x.id}" ${mine.includes(x.id) ? 'selected' : ''}>${esc(uN(x.name))}</option>`).join('')}</select>`, 'wide') : ''}
        ${field('السبب', `<textarea name="reason" rows="2" maxlength="2000" ${ed ? '' : 'disabled'}>${esc(c ? c.reason || '' : '')}</textarea>`, 'wide')}
        ${field('خطة التنفيذ', `<textarea name="plan" rows="3" maxlength="4000" ${ed ? '' : 'disabled'}>${esc(c ? c.plan || '' : '')}</textarea>`, 'wide')}
        ${field('خطة التراجع', `<textarea name="rb" rows="2" maxlength="4000" ${ed ? '' : 'disabled'}>${esc(c ? c.rollback || '' : '')}</textarea>`, 'wide')}
        ${projs.length || (c && c.project_id) ? field('المشروع', `<select id="chpj">${none(c ? c.project_id : '')}${projs.map(p => opt(p.id, uN(p.name), c ? c.project_id : '')).join('')}</select>`) : ''}
        <div class="wide" id="chck"></div>
        ${c && !ed ? `<div class="wide small">${esc(tr('الحالة'))}: <b>${esc(tr(IT_CHS[c.status]))}</b>${c.approver_name ? ' · ' + esc(c.approver_name) : ''}${c.decision_note ? ' · ' + esc(uN(c.decision_note)) : ''}${c.result_note ? `<div>${esc(tr('النتيجة'))}: ${esc(c.result_note)}</div>` : ''}
            ${c.pir ? `<div>${esc(tr('مراجعة ما بعد التنفيذ'))}: <span class="badge ${c.pir_ok ? 'ok' : 'bad'}">${esc(tr(c.pir_ok ? 'حقق هدفه' : 'لم يحقق هدفه'))}</span> ${esc(c.pir)}</div>` : ''}</div>` + field('ملاحظة', `<textarea id="chn" rows="2" maxlength="2000"></textarea>`, 'wide')
+ `<div class="wide row" style="gap:6px;flex-wrap:wrap">${c.status === 'submitted' ? `<button type="button" class="btn pri" data-cha="approve">${esc(tr('اعتماد'))}</button><button type="button" class="btn danger" data-cha="reject">${esc(tr('رفض'))}</button>` : ''}
            ${c.status === 'approved' ? `<button type="button" class="btn pri" data-cha="done">${esc(tr('نُفّذ بنجاح'))}</button><button type="button" class="btn danger" data-cha="failed">${esc(tr('فشل التنفيذ'))}</button>` : ''}
            ${['submitted', 'approved'].includes(c.status) ? `<button type="button" class="btn" data-cha="cancelled">${esc(tr('إلغاء'))}</button>` : ''}
            ${['done', 'failed'].includes(c.status) && !c.pir ? `<button type="button" class="btn" data-chp="1">${esc(tr('حقق هدفه'))}</button><button type="button" class="btn" data-chp="0">${esc(tr('لم يحقق هدفه'))}</button>` : ''}</div>` : ''}
        ${c ? itFilesBox() : ''}</div>`,
async f => { if (!ed) return; const row = { title: f.title.trim(), kind: f.kind, risk: f.risk, starts_at: f.s ? new Date(f.s).toISOString() : null, ends_at: f.e ? new Date(f.e).toISOString() : null, reason: blank(f.reason), plan: blank(f.plan), rollback: blank(f.rb) };
let id = c && c.id; if (c) await db.upd('it_changes', { id: 'eq.' + c.id }, row); else { const [n] = await db.ins('it_changes', Object.assign(row, { company_id: S.cid })); id = n && n.id; }
const sel = $('select[name=cis]', $('#dlg')); const want = sel ? [...sel.selectedOptions].map(o => o.value) : [];
for (const x of want.filter(x => !mine.includes(x))) await db.ins('it_change_cis', { change_id: id, ci_id: x, company_id: S.cid });
for (const x of mine.filter(x => !want.includes(x) && sel && [...sel.options].some(o => o.value === x))) await db.del('it_change_cis', { change_id: 'eq.' + id, ci_id: 'eq.' + x });
const pj = $('#chpj', $('#dlg')); if (id && pj && !c && pj.value) await db.rpc('it_project_link', { p_kind: 'change', p_id: id, p_project: pj.value });
if (id) await db.rpc('it_change_step', { p_id: id, p_action: 'submit' }); }, { ok: ed ? tr('إرسال للاعتماد') : tr('إغلاق'), wide: true });

if (c && $('#chpj', d)) $('#chpj', d).onchange = async ev => { try { await db.rpc('it_project_link', { p_kind: 'change', p_id: c.id, p_project: blank(ev.target.value) }); c.project_id = blank(ev.target.value); toast(tr('تم الحفظ')); } catch (e) { toast(e.message); } };
if (c) { fileBox($('#itfx', d), 'it_files', 'ref_id', c.id).catch(() => {});
db.rpc('it_change_check', { p_id: c.id }).then(x => { const b = $('#chck', d); if (!b) return;
b.innerHTML = [x.impact.length ? `<div class="note"><b>${esc(tr('يتأثر أيضا'))}:</b> ${x.impact.map(i => esc(uN(i.name))).join('، ')}</div>` : '',
x.conflicts.length ? `<div class="note bad"><b>${esc(tr('تغييرات أخرى على نفس العناصر في نفس الوقت'))}:</b> ${x.conflicts.map(o => esc(o.no + ' ' + uT(o.title))).join('، ')}</div>` : '',
x.freezes.length ? `<div class="note bad"><b>${esc(tr('في فترة تجميد'))}:</b> ${x.freezes.map(o => esc(uT(o.title))).join('، ')}</div>` : '',
x.approvals.length ? `<div class="small"><b>${esc(tr('قرارات مجلس التغيير'))}:</b> ${x.approvals.map(a => `${esc(uN(a.name))} <span class="badge ${a.ok ? 'ok' : 'bad'}">${esc(tr(a.ok ? 'اعتمد' : 'رفض'))}</span>`).join(' · ')}</div>` : ''].join(''); }).catch(() => {}); }
$$('#dlg [data-cha]').forEach(b => b.onclick = async () => { try { await db.rpc('it_change_step', { p_id: c.id, p_action: b.dataset.cha, p_note: blank($('#chn').value.trim()) }); $('#dlg').close(); route(); } catch (e) { toast(e.message); } });
$$('#dlg [data-chp]').forEach(b => b.onclick = async () => { try { await db.rpc('it_change_pir', { p_id: c.id, p_ok: b.dataset.chp === '1', p_note: $('#chn').value.trim() }); $('#dlg').close(); route(); } catch (e) { toast(e.message); } });
return d; };
box.innerHTML = '';
itCard(box, { title: 'إدارة التغييرات', rows: ch, add: '+ طلب تغيير', onRow: view, empty: 'لا توجد طلبات تغيير',
note: 'أي تغيير على الأنظمة أو الشبكة يُعتمد قبل تنفيذه. التغيير القياسي معتمد مسبقا، والعالي الخطورة يعتمده المالك أو مدير النظام، ولا يعتمد صاحب التغيير تغييره. عدد المعتمدين (مجلس التغيير) من الإعدادات، ولا يُرسل تغيير عادي في فترة تجميد.',
cols: [{ t: 'الرقم', h: c => `<span class="num">${esc(c.no)}</span>` }, { t: 'التغيير', h: c => esc(uT(c.title)) + `<div class="small muted">${esc(tr(IT_CHK[c.kind]))} · ${esc(uT(c.requester_name) || '')}</div>` },
{ t: 'الخطورة', h: c => `<span class="badge ${c.risk === 'high' ? 'bad' : c.risk === 'medium' ? 'wait' : ''}">${esc(tr(IT_RISK[c.risk]))}</span>` }, { t: 'الموعد', h: c => itDT(c.starts_at) },
{ t: 'الحالة', h: c => `<span class="badge ${['done', 'approved'].includes(c.status) ? 'ok' : ['rejected', 'failed'].includes(c.status) ? 'bad' : 'wait'}">${esc(tr(IT_CHS[c.status]))}</span>` }] });
const up = ch.filter(c => c.starts_at && ['submitted', 'approved'].includes(c.status) && new Date(c.ends_at || c.starts_at) >= new Date()).map(c => ({ at: c.starts_at, end: c.ends_at, t: c.no + ' · ' + c.title, k: 'c' }))
.concat(fr.filter(f => new Date(f.ends_at) >= new Date()).map(f => ({ at: f.starts_at, end: f.ends_at, t: f.title, k: 'f', id: f.id }))).sort((a, b) => String(a.at).localeCompare(String(b.at)));
itCard(box, { title: 'تقويم التغييرات وفترات التجميد', rows: up, empty: 'لا توجد تغييرات قادمة', add: '+ فترة تجميد',
onRow: r => r && r.k === 'c' ? null : itEdit('it_freezes', 'فترة تجميد', [{ k: 'title', l: 'العنوان', req: 1, max: 120, w: 1 }, { k: 'starts_at', l: 'من', t: 'dt', req: 1 }, { k: 'ends_at', l: 'إلى', t: 'dt', req: 1 }, { k: 'note', l: 'ملاحظة', max: 500, w: 1 }],
r ? fr.find(f => f.id === r.id) : null, ctx, { del: true }),
cols: [{ t: 'من', h: r => itDT(r.at) }, { t: 'إلى', h: r => itDT(r.end) }, { t: '', h: r => (r.k === 'f' ? `<span class="badge bad">${esc(tr('تجميد'))}</span> ` : '') + esc(r.t) }] });
}
async function itTeamTab(box, ctx) {
const [mem, team, [st]] = await Promise.all([membersNamed(), db.get('it_team', { company_id: 'eq.' + S.cid }), db.get('it_settings', { company_id: 'eq.' + S.cid }).catch(() => [])]);
const can = has('owner', 'admin'), em = ctx.em, nm = m => m.name;
const mx = (st && st.matrix) || IT_DEF_MATRIX, rs = (st && st.res_hours) || { urgent: 4, high: 24, normal: 72, low: 120 }, rp = (st && st.resp_hours) || { urgent: 0.5, high: 2, normal: 8, low: 24 };
const vd = (st && st.vuln_days) || { critical: 15, high: 30, medium: 90, low: 180, info: 365 }, sv = (k, d) => st && st[k] != null ? st[k] : d;
const teamUsers = mem.filter(m => m.it && !m.gone), always = m => rolesOf(m).some(r => ['owner', 'admin', 'itadmin'].includes(r)) || (m.it && !team.some(t => t.user_id === m.user_id));
box.innerHTML = `<div class="card"><h2>${esc(tr('فريق تقنية المعلومات'))}</h2><p class="muted small" style="margin-top:0">${esc(tr('المالك ومدير النظام يرون كل شيء. أضف من يعمل في التقنية ليرى طلبات الدعم والأجهزة والصلاحيات.'))}</p>
      ${tbl([{ t: 'المستخدم', h: m => esc(nm(m)) + (m.role ? ` <span class="badge">${esc(tr(ROLES[m.role] || m.role))}</span>` : '') },
{ t: 'في فريق التقنية', h: m => always(m) ? `<span class="muted small">${esc(tr('دائما'))}</span>` : `<input type="checkbox" data-itt="${m.user_id}" ${team.some(t => t.user_id === m.user_id) ? 'checked' : ''} ${can ? '' : 'disabled'} aria-label="${esc(tr('في فريق التقنية'))}">` }], mem)}</div>
    <form id="itsf" class="card fg" style="margin-top:14px">
      <div class="wide"><h2>${esc(tr('ربط التقنية بالموارد البشرية'))}</h2><p class="muted small" style="margin-top:0">${esc(tr('عند إضافة موظف جديد يُفتح طلب تجهيز بخطواته، وعند تسجيل انتهاء خدمة موظف يُفتح طلب إيقاف يذكر كل صلاحياته وأجهزته المسجلة.'))}</p></div>
      <label class="row" style="gap:8px"><input type="checkbox" name="on" ${st && st.auto_onboard ? 'checked' : ''}> ${esc(tr('طلب تجهيز تلقائي للموظف الجديد'))}</label>
      <label class="row" style="gap:8px"><input type="checkbox" name="off" ${st && st.auto_offboard ? 'checked' : ''}> ${esc(tr('طلب إيقاف تلقائي عند انتهاء الخدمة'))}</label>
      ${field('خطوات التجهيز (سطر لكل خطوة)', `<textarea name="ont" rows="4">${esc(st ? st.onboard_tasks.join('\n') : 'إنشاء البريد الإلكتروني\nإنشاء حسابات الأنظمة حسب الوظيفة\nتجهيز الجهاز وتسليمه\nتعريف الموظف بسياسة استخدام الأجهزة')}</textarea>`, 'wide')}
      ${field('خطوات الإيقاف (تُضاف إليها صلاحياته وأجهزته)', `<textarea name="offt" rows="3">${esc(st ? st.offboard_tasks.join('\n') : 'إيقاف البريد الإلكتروني وتحويله\nنسخ ملفات العمل المهمة\nإيقاف كل الحسابات')}</textarea>`, 'wide')}
      <label class="row wide" style="gap:8px"><input type="checkbox" name="sh" ${sv('sign_handover', true) ? 'checked' : ''}> ${esc(tr('اطلب توقيع الموظف عند تسليم الأجهزة'))}</label>
      <p class="muted small wide">${esc(tr('القيم الافتراضية هنا اقتراحات من وعد وليست أنظمة ملزمة: للتحقق واعتمادها حسب سياسة منشأتك'))}</p>
      <div class="wide"><h2>${esc(tr('الأولوية: الأثر × الإلحاح'))}</h2><p class="muted small" style="margin-top:0">${esc(tr('يختار مقدم الطلب من المتأثر ومدى توقف العمل، وتحدد هذه المصفوفة الأولوية.'))}</p>
        <div class="tw"><table><thead><tr><th>${esc(tr('من المتأثر؟'))} \\ ${esc(tr('هل توقف العمل؟'))}</th>${['high', 'medium', 'low'].map(u => `<th>${esc(tr(IT_URG[u]))}</th>`).join('')}</tr></thead>
        <tbody>${['high', 'medium', 'low'].map(i => `<tr><th>${esc(tr(IT_IMP[i]))}</th>${['high', 'medium', 'low'].map(u => `<td><select name="mx_${i}_${u}" aria-label="${esc(tr(IT_IMP[i]) + ' · ' + tr(IT_URG[u]))}">${Object.entries(IT_PRI).map(([k, v]) => opt(k, tr(v), (mx[i] || {})[u] || IT_DEF_MATRIX[i][u])).join('')}</select></td>`).join('')}</tr>`).join('')}</tbody></table></div></div>
      <div class="wide"><h2>${esc(tr('المستهدفات بالساعات'))}</h2>
        <div class="tw"><table><thead><tr><th>${esc(tr('الأولوية'))}</th><th>${esc(tr('أول استجابة'))}</th><th>${esc(tr('الحل'))}</th></tr></thead><tbody>${['urgent', 'high', 'normal', 'low'].map(p => `<tr><th>${esc(tr(IT_PRI[p]))}</th>
          <td><input type="number" name="rp_${p}" min="0.25" max="2000" step="0.25" value="${esc(rp[p])}" aria-label="${esc(tr('أول استجابة') + ' ' + tr(IT_PRI[p]))}"></td><td><input type="number" name="rs_${p}" min="0.25" max="2000" step="0.25" value="${esc(rs[p])}" aria-label="${esc(tr('الحل') + ' ' + tr(IT_PRI[p]))}"></td></tr>`).join('')}</tbody></table></div></div>
      ${field('التصعيد عند مضي نسبة من الوقت (%)', inp('esc', sv('esc_pct', 75), 'type="number" min="50" max="95"'))}
      ${field('يُصعَّد إلى (إن لم يكن للمجموعة قائد)', `<select name="escu">${none(st && st.esc_user, tr('المالك'))}${teamUsers.map(m => opt(m.user_id, nm(m), st && st.esc_user)).join('')}</select>`)}
      ${field('أيام إعادة فتح الطلب بعد حله', inp('rod', sv('reopen_days', 7), 'type="number" min="1" max="60"'))}
      <label class="row" style="gap:8px"><input type="checkbox" name="ocu" ${sv('oncall_urgent', true) ? 'checked' : ''}> ${esc(tr('الطلب العاجل خارج الدوام يذهب للمناوب'))}</label>
      <div class="wide"><h3>${esc(tr('مستوى الخدمة بساعات العمل'))}</h3></div>
      <label class="row" style="gap:8px"><input type="checkbox" name="uh" ${st && st.use_hours ? 'checked' : ''}> ${esc(tr('احسب مواعيد الطلبات بساعات العمل لا بالساعات الفعلية'))}</label>
      ${field('بداية الدوام', `<input type="time" name="ds" value="${esc(st ? String(st.day_start).slice(0, 5) : '08:00')}">`)}${field('نهاية الدوام', `<input type="time" name="de" value="${esc(st ? String(st.day_end).slice(0, 5) : '17:00')}">`)}
      <div class="wide row" style="gap:10px;flex-wrap:wrap">${['الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت'].map((dn, i) => `<label class="small"><input type="checkbox" name="wd${i}" style="width:auto" ${(st ? st.work_days : [0, 1, 2, 3, 4]).includes(i) ? 'checked' : ''}> ${esc(tr(dn))}</label>`).join('')}</div>
      <p class="muted small wide">${esc(tr('تُستثنى العطل الرسمية المسجلة في المنشأة، ولا يُحتسب الوقت بانتظار رد المستخدم.'))}</p>
      <div class="wide"><h2>${esc(tr('التغييرات والأصول والأمن'))}</h2></div>
      ${field('عدد المعتمدين للتغيير العادي', inp('cabn', sv('cab_normal', 1), 'type="number" min="1" max="5"'))}${field('عدد المعتمدين للتغيير عالي الخطورة', inp('cabh', sv('cab_high', 1), 'type="number" min="1" max="5"'))}
      ${field('عمر استبدال الأجهزة (سنوات)', inp('ry', sv('replace_years', 4), 'type="number" min="1" max="15"'))}${field('أقصى مدة بلا تحديث أمني (أيام)', inp('pd', sv('patch_days', 30), 'type="number" min="1" max="365"'))}
      <div class="wide"><label>${esc(tr('مهلة معالجة الثغرات بالأيام حسب الخطورة'))}</label><div class="row" style="gap:8px;flex-wrap:wrap">${Object.entries(IT_VSEV).map(([k, v]) => `<label class="small">${esc(tr(v))} <input type="number" name="vd_${k}" min="1" max="3650" value="${esc(vd[k])}" style="width:90px"></label>`).join('')}</div></div>
      ${field('مهلة إبلاغ الجهة المختصة عن حادث يمس بيانات شخصية (ساعات)', inp('bh', sv('breach_hours', ''), 'type="number" min="1" max="720"'))}
      <p class="muted small wide">${esc(tr('اكتب المهلة من المصدر الرسمي (اللائحة التنفيذية لنظام حماية البيانات الشخصية وتعليمات الهيئة الوطنية للأمن السيبراني) بعد التحقق منها؛ وعد لا يضع رقما من عنده.'))}</p>
      <div class="wide"><button type="submit" class="btn pri" id="itss">${esc(tr('حفظ'))}</button></div></form>`;
$('#itsf', box).onsubmit = async ev => { ev.preventDefault(); const f = formData($('#itsf', box)), lines = v => (v || '').split('\n').map(x => x.trim()).filter(Boolean);
const wd = [0, 1, 2, 3, 4, 5, 6].filter(i => f['wd' + i]); if (!wd.length) { toast(tr('اختر يوم عمل واحدا على الأقل')); return; }
const matrix = {}, res = {}, resp = {}, vdays = {};
['high', 'medium', 'low'].forEach(i => { matrix[i] = {}; ['high', 'medium', 'low'].forEach(u => matrix[i][u] = f[`mx_${i}_${u}`]); });
['urgent', 'high', 'normal', 'low'].forEach(p => { res[p] = +f['rs_' + p] || rs[p]; resp[p] = +f['rp_' + p] || rp[p]; });
Object.keys(IT_VSEV).forEach(k => vdays[k] = +f['vd_' + k] || vd[k]);
const row = { company_id: S.cid, auto_onboard: !!f.on, auto_offboard: !!f.off, onboard_tasks: lines(f.ont), offboard_tasks: lines(f.offt), use_hours: !!f.uh, day_start: f.ds || '08:00', day_end: f.de || '17:00', work_days: wd,
matrix, res_hours: res, resp_hours: resp, esc_pct: +f.esc || 75, esc_user: blank(f.escu), reopen_days: +f.rod || 7, oncall_urgent: !!f.ocu, sign_handover: !!f.sh, cab_normal: +f.cabn || 1, cab_high: +f.cabh || 1,
replace_years: +f.ry || 4, patch_days: +f.pd || 30, vuln_days: vdays, breach_hours: f.bh ? +f.bh : null, updated_at: new Date().toISOString() };
try { if (st) await db.upd('it_settings', { company_id: 'eq.' + S.cid }, row); else await db.ins('it_settings', row); toast(tr('تم الحفظ')); route(); } catch (e) { toast(e.message); } };
$$('[data-itt]', box).forEach(c => c.onchange = async () => { try { await db.rpc('it_team_set', { p_company: S.cid, p_user: c.dataset.itt, p_on: c.checked }); toast(tr('تم الحفظ')); } catch (e) { c.checked = !c.checked; toast(e.message); } });
}
VIEWS['#/phish'] = async page => { location.hash = '#/it?t=phish'; };
VIEWS['#/ph'] = async (page, arg) => {
const tok = String(arg || '').split('?')[0];
if (!/^[0-9a-f-]{36}$/i.test(tok)) { page.innerHTML = `<div class="note">${esc(tr('الرابط غير صالح'))}</div>`; return; }
const mine = await db.rpc('phish_mine', { p_company: S.cid }).catch(() => []), x = (mine || []).find(m => m.token === tok);
const done = (r) => { page.innerHTML = `<div class="card" style="max-width:640px;margin:20px auto">
      ${r.reported ? `<h1>${esc(tr('أحسنت!'))}</h1><p>${esc(tr('كان هذا تمرين توعية من إدارة التقنية، وتصرفك هو الصحيح: الإبلاغ عن الرسالة المشبوهة دون فتح رابطها.'))}</p>`
: `<h1>${esc(tr('كان هذا تمرين توعية'))}</h1><p>${esc(tr('كان هذا تمرين توعية من إدارة التقنية، ولم يحدث أي ضرر. في المرة القادمة تحقق من الرسالة قبل فتح رابطها، وأبلغ عنها إن بدت مريبة.'))}</p>`}
      ${r.lesson ? `<div class="note" style="white-space:pre-wrap">${esc(uT(r.lesson))}</div>` : ''}<p><a class="btn" href="#/home">${esc(tr('العودة للرئيسية'))}</a></p></div>`; };
if (!x) { page.innerHTML = `<div class="note">${esc(tr('انتهى هذا الإشعار'))}</div>`; return; }   
page.innerHTML = `<div class="card" style="max-width:640px;margin:20px auto"><p style="font-size:17px" data-nt>${esc(x.lure)}</p>
    <div class="row" style="gap:8px;flex-wrap:wrap"><button class="btn pri" id="phgo">${esc(tr('فتح الرابط'))}</button><button class="btn" id="phrep">${esc(tr('إبلاغ: رسالة مشبوهة'))}</button></div></div>`;
const act = rep => async () => { try { done(await db.rpc('phish_act', { p_token: tok, p_report: rep })); } catch (e) { toast(e.message); } };
$('#phgo', page).onclick = act(false); $('#phrep', page).onclick = act(true);
};
async function sodCard(box, inIt) {
const x = await db.rpc('sod_conflicts', { p_company: S.cid });
box.innerHTML = `${inIt ? `<h2>${esc(tr('تعارض الصلاحيات داخل وعد'))}</h2>` : ''}<div class="muted small">${esc(tr('من يجمع صلاحيتين يجب فصلهما، كإعداد القيد وترحيله، أو البيع والإلغاء. أزل إحدى الصلاحيتين من صفحة الصلاحيات، أو سجّل الضابط البديل إذا قبلت المخاطرة.'))}</div>
    ${tbl([{ t: 'المستخدم', h: r => esc(uN(r.name) || r.email || '') + `<div class="small muted" dir="ltr">${esc(r.email || '')}</div>` }, { t: 'الدور', h: r => esc(tr(ROLES[r.role] || r.role)) }, { t: 'التعارض', h: r => esc(tr(r.label)) },
{ t: 'الضابط البديل', h: r => r.accepted ? `<span class="badge ok">${esc(tr('مقبول'))}</span> <span class="small">${esc(r.accepted)}</span>` : `<button class="btn sm" data-sa="${r.user}:${r.rule}">${esc(tr('قبول المخاطرة'))}</button>` }], x.rows, { empty: 'لا توجد تعارضات' })}
    <p class="small muted">${esc(tr('المالك والمدير العام يملكان كل الصلاحيات بطبيعة دورهما'))}: ${x.full.map(u => esc(u.email || '')).join('، ')}${inIt ? ` · <a href="#/permissions">${esc(tr('الصلاحيات'))}</a>` : ''}</p>`;
$$('[data-sa]', box).forEach(b => b.onclick = () => { const [u, r] = b.dataset.sa.split(':');
modal(tr('قبول المخاطرة'), field('الضابط البديل (مثلا: يراجع المالك القيود شهريا)', '<textarea name="n" rows="2" required></textarea>', 'wide'), { onOk: async f => { await db.rpc('sod_accept', { p_company: S.cid, p_user: u, p_rule: r, p_note: f.n }); route(); } }); });
}
