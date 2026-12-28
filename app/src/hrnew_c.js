'use strict';
/* ===== 0328 «غير موجودة» HR part C — the screens (loaded on first visit, build.py LAZY_VIEWS; menu and the home summary in hrnc.js) ===== */
const hncNo = page => { page.innerHTML = `<div class="err">${esc(tr('غير مصرح'))}</div>`; };
const hncHead = (t, sub, right) => `<div class="head"><div><h1>${esc(tr(t))}</h1>${sub ? `<div class="muted">${esc(tr(sub))}</div>` : ''}</div><div class="row" style="gap:6px;flex-wrap:wrap">${right || ''}</div></div>`;
const hncBtn = (id, t, cls) => `<button type="button" class="btn ${cls || ''}" id="${id}">${esc(tr(t))}</button>`;
const hncOn = (root, id, fn) => { const b = $('#' + id, root); if (b) b.onclick = () => fn(b); };
const hncKpi = (t, v, cls) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num ${cls || ''}">${v}</div></div>`;
const hncNm = r => esc((LANG === 'en' && r.full_name_en) || uT(r.full_name) || '');
const hncSafe = () => isHR() || hrCan('hr_emp') || hrCan('hr_safety');
const hncDoc = { iqama: 'الإقامة', national_id: 'الهوية الوطنية', passport: 'جواز السفر', work_permit: 'رخصة العمل', health: 'الشهادة الصحية', driving: 'رخصة القيادة', professional: 'الترخيص المهني', other: 'مستند' };
const hncFreq = { daily: 'يومي', weekly: 'أسبوعي', monthly: 'شهري', quarterly: 'كل ثلاثة أشهر', once: 'مرة واحدة' };
// the team scope switch: direct reports or the whole tree (with the departments the manager heads)
const hncAll = q => !q || q.get('s') !== 'd';
const hncScope = (route, all) => `<div class="tabs" style="margin-bottom:10px"><a href="${route}?s=d" class="${all ? '' : 'on'}">${esc(tr('المباشرون'))}</a><a href="${route}" class="${all ? 'on' : ''}">${esc(tr('كل الفريق (المباشر وغير المباشر)'))}</a></div>`;
const hncLvl = l => +l === 1 ? `<span class="badge ok">${esc(tr('مباشر'))}</span>` : `<span class="badge">${esc(tr('المستوى'))} <span class="num">${+l}</span></span>`;
const hncPrint = (page, id, box, title) => hncOn(page, id, () => exportMenu($(box, page), title, tr(title)));

/* ---------------- 1. safety inspections ---------------- */
VIEWS['#/safetyinsp'] = async (page, arg, q) => {
  if (!hncSafe()) return hncNo(page);
  if (arg === 'new') return hncInspForm(page, q && q.get('c'), q && q.get('b'));
  if (arg === 'lists') return hncLists(page);
  if (arg) return hncInspView(page, arg);
  const [due, rows, brs] = await Promise.all([db.rpc('safety_insp_due', { p_company: S.cid }),
    db.get('safety_inspections', { company_id: 'eq.' + S.cid, select: 'id,checklist_name,branch_id,place,done_on,inspector_name,n_items,n_fail,n_crit,score,status,action_due', order: 'done_on.desc,done_at.desc', limit: 300 }),
    db.get('branches', { company_id: 'eq.' + S.cid, select: 'id,name' }).catch(() => [])]);
  const bn = Object.fromEntries(brs.map(b => [b.id, b.name])), open = rows.filter(r => r.status === 'open'), late = due.filter(d => d.late);
  page.innerHTML = hncHead('جولات التفتيش على السلامة', 'قوائم تفتيش دورية تُعبّأ من الجوال مع الصور، وكل بند غير مطابق يبقى مفتوحا حتى يُنفّذ إجراؤه التصحيحي ويتحقق منه غير المفتش.',
      `<a class="btn" href="#/safetyinsp/lists">${esc(tr('قوائم التفتيش'))}</a>` + hncBtn('six', 'تصدير وطباعة'))
    + `<div class="grid">${hncKpi('قوائم مستحقة أو متأخرة', late.length, late.length ? 'bad' : '')}${hncKpi('مخالفات مفتوحة', open.length, open.length ? 'bad' : '')}${hncKpi('جولات آخر 30 يوما', rows.filter(r => r.done_on >= new Date(Date.now() - 30 * 864e5).toISOString().slice(0, 10)).length)}</div>
    <div class="card"><h2>${esc(tr('ابدأ جولة تفتيش'))}</h2>${tbl([{ t: 'القائمة', h: d => esc(uN(d.name)) }, { t: 'الفرع', h: d => esc(bn[d.branch_id] || (d.branch_id ? '' : tr('كل الفروع'))) },
      { t: 'التكرار', h: d => esc(tr(hncFreq[d.freq] || d.freq)) }, { t: 'آخر جولة', h: d => fdate(d.last) }, { t: 'الموعد', h: d => d.due ? `<span class="num ${d.late ? 'bad' : ''}">${esc(d.due)}</span>` : '—' },
      { t: '', h: d => `<a class="btn sm pri" href="#/safetyinsp/new?c=${d.id}${d.branch_id ? '&b=' + d.branch_id : ''}">${esc(tr('ابدأ'))}</a>` }], due, { empty: 'لا توجد قوائم تفتيش: أنشئ قائمة من «قوائم التفتيش»', search: false })}</div>
    <div class="card" id="sirows"><h2>${esc(tr('الجولات'))}</h2>${tbl([{ t: 'التاريخ', h: r => fdate(r.done_on) }, { t: 'القائمة', h: r => esc(r.checklist_name) }, { t: 'الفرع والمكان', h: r => esc([bn[r.branch_id], r.place].filter(Boolean).join(' · ')) },
      { t: 'المفتش', h: r => `<span data-nt>${esc(r.inspector_name || '')}</span>` }, { t: 'النتيجة', r: 1, h: r => r.score == null ? '—' : `<span class="num">${r.score}%</span>` },
      { t: 'غير مطابق', r: 1, h: r => `<span class="num ${r.n_fail ? 'bad' : ''}">${r.n_fail}</span>${r.n_crit ? ` <span class="badge bad">${esc(tr('حرج'))}</span>` : ''}` },
      { t: 'الحالة', h: r => r.status === 'open' ? `<span class="badge bad">${esc(tr('مفتوحة'))}</span>` : `<span class="badge ok">${esc(tr('مغلقة'))}</span>` }], rows, { onRow: true, empty: 'لا توجد جولات بعد' })}</div>`;
  bindRows($('#sirows', page), rows, r => location.hash = '#/safetyinsp/' + r.id);
  hncPrint(page, 'six', '#sirows', 'جولات التفتيش على السلامة');
};
// the checklists: questions, critical items, how often, branch
async function hncLists(page) {
  const [lists, brs] = await Promise.all([db.get('safety_checklists', { company_id: 'eq.' + S.cid, order: 'active.desc,name' }), db.get('branches', { company_id: 'eq.' + S.cid, select: 'id,name' }).catch(() => [])]);
  const bn = Object.fromEntries(brs.map(b => [b.id, b.name]));
  page.innerHTML = hncHead('قوائم التفتيش', 'اكتب بنود كل قائمة؛ البند الحرج يفتح مخالفة ولو كان وحده.', `<a class="btn" href="#/safetyinsp">${esc(tr('رجوع'))}</a>` + hncBtn('sln', '+ قائمة', 'pri'))
    + `<div class="card" id="slrows">${tbl([{ t: 'القائمة', h: c => esc(uN(c.name)) + (c.active ? '' : ` <span class="badge">${esc(tr('موقوفة'))}</span>`) }, { t: 'البنود', r: 1, h: c => `<span class="num">${(c.items || []).length}</span>` },
      { t: 'التكرار', h: c => esc(tr(hncFreq[c.freq] || c.freq)) }, { t: 'الفرع', h: c => esc(bn[c.branch_id] || tr('كل الفروع')) }, { t: 'المكان', h: c => esc(uN(c.place) || '') }], lists, { onRow: true, empty: 'لا توجد قوائم' })}</div>
    <p class="muted small">${esc(tr('أمثلة للبنود: طفايات الحريق صالحة ومفحوصة، مخارج الطوارئ خالية، صندوق الإسعافات مكتمل، معدات الوقاية مستعملة، التمديدات الكهربائية سليمة، التخزين على الرفوف آمن.'))}</p>`;
  const form = c => modal(tr(c ? 'تعديل قائمة التفتيش' : 'قائمة تفتيش جديدة'), `<div class="fg">${field('اسم القائمة', inp('name', c ? c.name : '', 'required maxlength="150"'), 'wide')}
      ${field('التكرار', `<select name="freq">${Object.entries(hncFreq).map(([k, t]) => opt(k, tr(t), c ? c.freq : 'weekly')).join('')}</select>`)}
      ${field('الفرع', `<select name="branch_id">${none(c && c.branch_id, tr('كل الفروع'))}${brs.map(b => opt(b.id, uN(b.name), c && c.branch_id)).join('')}</select>`)}
      ${field('المكان', inp('place', c ? c.place || '' : '', 'maxlength="200"'), 'wide')}
      ${field('البنود: بند في كل سطر، وضع * في أول السطر للبند الحرج', `<textarea name="items" rows="10" required>${esc(c ? (c.items || []).map(x => (x.crit ? '* ' : '') + x.q).join('\n') : '')}</textarea>`, 'wide')}</div>
      ${c ? `<label class="row" style="gap:6px"><input type="checkbox" name="active" ${c.active ? 'checked' : ''}> ${esc(tr('القائمة مفعلة'))}</label>` : ''}`,
    { wide: true, onOk: async f => {
      const items = String(f.items || '').split('\n').map(s => s.trim()).filter(Boolean).map(s => ({ q: s.replace(/^\*\s*/, ''), crit: /^\*/.test(s) }));
      await db.rpc('safety_cl_save', { p_company: S.cid, p_id: c ? c.id : null, p: { name: f.name, freq: f.freq, branch_id: f.branch_id || null, place: f.place, items } });
      if (c && !!f.active !== !!c.active) await db.rpc('safety_cl_active', { p_id: c.id, p_on: !!f.active });
      toast(tr('تم الحفظ')); route(); } });
  hncOn(page, 'sln', () => form(null));
  bindRows($('#slrows', page), lists, form);
}
// a small JPEG for the inspection (the photo stays on the phone until saved; ~300 KB at most)
async function hncShrink(file) {
  const url = URL.createObjectURL(file);
  try {
    const img = new Image(); img.src = url; await img.decode();
    let side = 1100, ql = 0.7, out = '';
    for (let k = 0; k < 6; k++) {
      const s = Math.min(1, side / Math.max(img.width, img.height)), c = document.createElement('canvas');
      c.width = Math.round(img.width * s); c.height = Math.round(img.height * s); c.getContext('2d').drawImage(img, 0, 0, c.width, c.height);
      out = c.toDataURL('image/jpeg', ql); if (out.length <= 380000) return out;
      side = Math.round(side * 0.8); ql = Math.max(0.4, ql - 0.08);
    }
    throw new Error(tr('الصورة أكبر من المسموح، صغّرها'));
  } finally { URL.revokeObjectURL(url); }
}
async function hncInspForm(page, cid, bid) {
  const [[c], brs] = await Promise.all([db.get('safety_checklists', { id: 'eq.' + cid }), db.get('branches', { company_id: 'eq.' + S.cid, select: 'id,name' }).catch(() => [])]);
  if (!c) { page.innerHTML = `<div class="err">${esc(tr('غير موجود'))}</div>`; return; }
  const photos = {}, pos = {};
  page.innerHTML = hncHead(c.name, tr('جولة تفتيش') + ' · ' + today(), `<a class="btn" href="#/safetyinsp">${esc(tr('رجوع'))}</a>`)
    + `<form id="sif" class="card" novalidate><div class="fg">${c.branch_id ? '' : field('الفرع', `<select name="branch_id"><option value="">${esc(tr('بلا فرع'))}</option>${brs.map(b => opt(b.id, uN(b.name), bid)).join('')}</select>`)}
      ${field('المكان', inp('place', c.place || '', 'maxlength="200"'))}${field('تاريخ التفتيش', `<input type="date" name="done_on" value="${today()}" max="${today()}">`)}</div>
      <button type="button" class="btn sm" id="sigeo">📍 ${esc(tr('أضف موقعي'))}</button> <span class="small muted" id="sigeot"></span>
      ${(c.items || []).map((x, i) => `<div class="card" style="margin:10px 0;padding:10px" data-it="${i}"><div><b class="num">${i + 1}.</b> ${esc(uT(x.q))}${x.crit ? ` <span class="badge bad">${esc(tr('حرج'))}</span>` : ''}</div>
        <div class="row" style="gap:12px;margin:8px 0;flex-wrap:wrap">${[['ok', 'سليم'], ['fail', 'غير مطابق'], ['na', 'لا ينطبق']].map(([v, t]) => `<label class="row" style="gap:4px"><input type="radio" name="r${i}" value="${v}"> ${esc(tr(t))}</label>`).join('')}</div>
        <textarea name="n${i}" rows="2" maxlength="500" placeholder="${esc(tr('ملاحظة'))}" style="width:100%"></textarea>
        <label class="small">${esc(tr('صورة'))} <input type="file" accept="image/*" data-ph="${i}"></label> <span class="small muted" data-pht="${i}"></span></div>`).join('')}
      <div class="fg">${field('الإجراء التصحيحي المقترح', '<textarea name="action" rows="2" maxlength="2000"></textarea>', 'wide')}${field('المسؤول عن الإجراء', inp('action_owner', '', 'maxlength="120"'))}${field('موعد التنفيذ', '<input type="date" name="action_due">')}</div>
      <div id="sierr"></div><button class="btn pri" id="sisave">${esc(tr('حفظ الجولة'))}</button></form>`;
  $$('[data-ph]', page).forEach(el => el.onchange = async () => { const i = +el.dataset.ph, f = el.files[0], t = $(`[data-pht="${i}"]`, page); if (!f) return;
    try { photos[i] = await hncShrink(f); t.textContent = tr('أُرفقت الصورة'); } catch (e) { t.textContent = e.message; } });
  hncOn(page, 'sigeo', () => navigator.geolocation && navigator.geolocation.getCurrentPosition(p => { pos.lat = p.coords.latitude.toFixed(6); pos.lng = p.coords.longitude.toFixed(6); $('#sigeot', page).textContent = pos.lat + ', ' + pos.lng; },
    () => { $('#sigeot', page).textContent = tr('تعذر تحديد الموقع'); }, { enableHighAccuracy: true, timeout: 15000 }));
  $('#sif', page).onsubmit = async ev => { ev.preventDefault(); const f = formData($('#sif', page)), b = $('#sisave', page);
    try { await busy(b, async () => {
      const answers = (c.items || []).map((x, i) => ({ r: f['r' + i] || '', note: f['n' + i] || '' }));
      const id = await db.rpc('safety_insp_submit', { p_company: S.cid, p_checklist: c.id, p: Object.assign({ answers, branch_id: f.branch_id || bid || null, place: f.place, done_on: f.done_on, action: f.action, action_owner: f.action_owner, action_due: f.action_due || null }, pos),
        p_photos: Object.entries(photos).map(([item, data]) => ({ item: +item, data })) });
      toast(tr('تم الحفظ')); location.hash = '#/safetyinsp/' + id; }); }
    catch (e) { showErr($('#sierr', page), e); } };
}
async function hncInspView(page, id) {
  const [[s], ph, brs] = await Promise.all([db.get('safety_inspections', { id: 'eq.' + id }), db.get('safety_insp_photos', { inspection_id: 'eq.' + id, select: 'id,item,data', order: 'item' }), db.get('branches', { company_id: 'eq.' + S.cid, select: 'id,name' }).catch(() => [])]);
  if (!s) { page.innerHTML = `<div class="err">${esc(tr('غير موجود'))}</div>`; return; }
  const bn = Object.fromEntries(brs.map(b => [b.id, b.name])), R = { ok: ['سليم', 'ok'], fail: ['غير مطابق', 'bad'], na: ['لا ينطبق', ''] }, open = s.status === 'open';
  page.innerHTML = hncHead(s.checklist_name, fdate(s.done_on) + ' · ' + (s.inspector_name || ''), `<a class="btn" href="#/safetyinsp">${esc(tr('رجوع'))}</a>` + hncBtn('sipr', 'طباعة')
      + (open ? hncBtn('siact', 'الإجراء التصحيحي') + hncBtn('sicl', 'إغلاق بعد التحقق', 'pri') : ''))
    + `<div id="sibody"><div class="grid">${hncKpi('النتيجة', s.score == null ? '—' : s.score + '%')}${hncKpi('غير مطابق', s.n_fail, s.n_fail ? 'bad' : '')}${hncKpi('بنود حرجة غير مطابقة', s.n_crit, s.n_crit ? 'bad' : '')}</div>
      <div class="card"><p>${esc(tr('الفرع'))}: <b>${esc(bn[s.branch_id] || '—')}</b> · ${esc(tr('المكان'))}: <b>${esc(uN(s.place) || '—')}</b>${s.lat ? ` · <a href="https://www.google.com/maps?q=${+s.lat},${+s.lng}" target="_blank" rel="noopener">${esc(tr('الموقع'))}</a>` : ''}</p>
      ${tbl([{ t: '#', h: (a, i) => `<span class="num">${(s.answers || []).indexOf(a) + 1}</span>` }, { t: 'البند', h: a => esc(uT(a.q)) + (a.crit ? ` <span class="badge bad">${esc(tr('حرج'))}</span>` : '') },
        { t: 'النتيجة', h: a => `<span class="badge ${R[a.r][1]}">${esc(tr(R[a.r][0]))}</span>` }, { t: 'ملاحظة', h: a => esc(uN(a.note) || '') }], s.answers || [], { page: false, search: false })}</div>
      ${ph.length ? `<div class="card"><h2>${esc(tr('الصور'))}</h2><div class="row" style="gap:8px;flex-wrap:wrap">${ph.filter(p => /^data:image\/(jpeg|png|webp);base64,/.test(p.data)).map(p => `<figure style="margin:0"><img src="${esc(p.data)}" alt="" style="max-width:240px;max-height:240px;border-radius:6px"><figcaption class="small muted">${esc(tr('البند'))} <span class="num">${p.item + 1}</span></figcaption></figure>`).join('')}</div></div>` : ''}
      <div class="card"><h2>${esc(tr('الإجراء التصحيحي'))}</h2><p>${esc(s.action || tr('لم يُسجّل بعد'))}</p><p class="small muted">${esc(tr('المسؤول'))}: ${esc(s.action_owner || '—')} · ${esc(tr('الموعد'))}: ${fdate(s.action_due)}</p>
        ${s.status === 'closed' && s.closed_at ? `<p>${esc(tr('أُغلقت'))}: <span class="num">${esc(saT(s.closed_at).slice(0, 10))}</span> · <span data-nt>${esc(s.closed_name || '')}</span> — ${esc(s.close_note || '')}</p>` : ''}</div></div>`;
  hncOn(page, 'sipr', () => printBlock($('#sibody', page), tr('تقرير جولة تفتيش السلامة') + ' — ' + s.checklist_name));
  hncOn(page, 'siact', async () => { const inc = await db.get('safety_incidents', { company_id: 'eq.' + S.cid, select: 'id,occurred_on,description', order: 'occurred_on.desc', limit: 50 }).catch(() => []);
    modal(tr('الإجراء التصحيحي'), `<div class="fg">${field('الإجراء', `<textarea name="action" rows="3" maxlength="2000" required>${esc(s.action || '')}</textarea>`, 'wide')}${field('المسؤول', inp('action_owner', s.action_owner || '', 'maxlength="120"'))}
      ${field('الموعد', `<input type="date" name="action_due" value="${esc(s.action_due || '')}">`)}${field('بلاغ حادث مرتبط', `<select name="incident_id"><option value=""></option>${inc.map(i => opt(i.id, i.occurred_on + ' · ' + uT(String(i.description).slice(0, 60)), s.incident_id)).join('')}</select>`, 'wide')}</div>`,
      { onOk: async f => { await db.rpc('safety_insp_action', { p_id: s.id, p: f }); toast(tr('تم الحفظ')); route(); } }); });
  hncOn(page, 'sicl', () => modal(tr('إغلاق بعد التحقق'), `<p class="muted small">${esc(tr('يغلقها غير من فتّش عليها بعد التأكد من تنفيذ الإجراء التصحيحي.'))}</p>${field('ما تم', '<textarea name="note" rows="3" maxlength="1000" required></textarea>', 'wide')}`,
    { ok: 'إغلاق', onOk: async f => { await db.rpc('safety_insp_close', { p_id: s.id, p_note: f.note }); toast(tr('تم')); route(); } }));
}

/* ---------------- 4. the whole team (direct and indirect) ---------------- */
VIEWS['#/myteam'] = async (page, arg, q) => {
  if (!S.emp) { page.innerHTML = noEmpNote(); return; }
  const all = hncAll(q), [rows, deps] = await Promise.all([db.rpc('team_people', { p_company: S.cid, p_all: all }), db.get('departments', { company_id: 'eq.' + S.cid, select: 'id,name,name_en' }).catch(() => [])]);
  const dn = Object.fromEntries(deps.map(d => [d.id, (LANG === 'en' && d.name_en) || uN(d.name)])), lv = [...new Set(rows.map(r => r.lvl))].sort();
  page.innerHTML = hncHead('فريقي كله', 'كل من يتبعك مباشرة أو عبر مدرائهم، ومن في القسم الذي ترأسه.', hncBtn('mtx', 'تصدير وطباعة')) + hncScope('#/myteam', all)
    + `<div class="grid">${hncKpi('العدد', rows.length)}${lv.map(l => hncKpi(+l === 1 ? 'المباشرون' : tr('المستوى') + ' ' + l, rows.filter(r => r.lvl === l).length)).join('')}${hncKpi('مدراء في فريقك', rows.filter(r => +r.reports > 0).length)}</div>
    <div class="card" id="mtrows">${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.emp_no)}</span>` }, { t: 'الموظف', h: r => `<span data-nt>${hncNm(r)}</span>` }, { t: 'المسمى', h: r => esc((LANG === 'en' && r.job_title_en) || uN(r.job_title) || '') },
      { t: 'القسم', h: r => esc(dn[r.department_id] || '') }, { t: 'المدير المباشر', h: r => `<span data-nt>${esc(r.manager_name || '')}</span>` }, { t: 'المستوى', h: r => hncLvl(r.lvl) },
      { t: 'يتبعه', r: 1, h: r => `<span class="num">${r.reports}</span>` }, { t: 'المسار الوظيفي', h: r => +r.lvl === 1 && r.manager_id === S.emp ? `<a href="#/mypath/${esc(r.id)}">${esc(tr('عرض'))}</a>` : '' }], rows, { empty: 'لا يتبعك أحد' })}</div>
    <p class="muted small">${esc(tr('لا تظهر هنا الرواتب ولا أرقام الهويات. نوع الإجازة يظهر للمرؤوس المباشر فقط.'))}</p>`;
  hncPrint(page, 'mtx', '#mtrows', 'فريقي كله');
};

/* ---------------- 5. «فريقي اليوم» ---------------- */
VIEWS['#/teamtoday'] = async (page, arg, q) => {
  if (!S.emp) { page.innerHTML = noEmpNote(); return; }
  const all = hncAll(q), d = await db.rpc('team_today', { p_company: S.cid, p_all: all }), rows = d.rows || [];
  const ST = { in: ['حاضر', 'ok'], late: ['متأخر', 'warn'], leave: ['في إجازة', 'info'], off: ['راحة أو عطلة', ''], trip: ['رحلة عمل', 'info'], none: ['لم يسجّل حضوره', 'bad'], notyet: ['لم يباشر بعد', ''], exempt: ['معفى من الحضور', ''] };
  const n = k => rows.filter(r => r.st === k).length, hm = t => t ? String(new Date(t).toTimeString()).slice(0, 5) : '';
  const al = []; rows.forEach(r => (r.alerts || []).forEach(a => al.push(Object.assign({ r }, a))));
  const oc = []; rows.forEach(r => (r.occ || []).forEach(a => oc.push(Object.assign({ r }, a))));
  const AK = { probation: 'تنتهي فترة التجربة', contract: 'ينتهي العقد', doc: 'ينتهي المستند' };
  page.innerHTML = hncHead('فريقي اليوم', fdate(d.day), hncBtn('ttx', 'تصدير وطباعة')) + hncScope('#/teamtoday', all)
    + `<div class="grid">${hncKpi('حاضر', n('in'))}${hncKpi('متأخر', n('late'), n('late') ? 'warn' : '')}${hncKpi('لم يسجّل حضوره', n('none'), n('none') ? 'bad' : '')}${hncKpi('في إجازة', n('leave'))}${hncKpi('راحة أو عطلة', n('off'))}</div>
    <div id="ttbody"><div class="card"><h2>${esc(tr('الحضور اليوم'))}</h2>${tbl([{ t: 'الموظف', h: r => `<span data-nt>${hncNm(r)}</span>` }, { t: 'المستوى', h: r => hncLvl(r.lvl) },
      { t: 'الحالة', h: r => `<span class="badge ${(ST[r.st] || ['', ''])[1]}">${esc(tr((ST[r.st] || [r.st])[0]))}</span>` },
      { t: 'الوردية', h: r => esc(uN(r.shift) || '') + (r.shift_start ? ` <span class="num small">${esc(String(r.shift_start).slice(0, 5))}</span>` : '') },
      { t: 'الحضور', h: r => r.in ? `<span class="num">${hm(r.in)}</span>${r.out ? ' ← <span class="num">' + hm(r.out) + '</span>' : ''}` : '' },
      { t: 'التأخير', r: 1, h: r => +r.late ? `<span class="num">${r.late}</span> ${esc(tr('دقيقة'))}` : '' },
      { t: 'الإجازة', h: r => r.leave ? `<span class="num">${esc(r.leave.from)}</span> ← <span class="num">${esc(r.leave.to)}</span>` : '' }], rows, { empty: 'لا يتبعك أحد' })}</div>
    <div class="card"><h2>${esc(tr('تنتهي قريبا'))}</h2>${tbl([{ t: 'الموظف', h: a => `<span data-nt>${hncNm(a.r)}</span>` }, { t: 'ماذا', h: a => esc(tr(AK[a.k] || a.k)) + (a.t ? ' · ' + esc(tr(hncDoc[a.t] || a.t)) : '') + (a.title ? ' · ' + esc(uT(a.title)) : '') },
      { t: 'التاريخ', h: a => `<span class="num ${a.d < d.day ? 'bad' : 'warn'}">${esc(a.d)}</span>` }], al.sort((x, y) => String(x.d).localeCompare(String(y.d))), { empty: 'لا شيء خلال الأيام القادمة', search: false })}
      <p class="muted small">${esc(tr('فترة التجربة خلال 30 يوما، والعقود والمستندات خلال 60 يوما، والمنتهية.'))}</p></div>
    <div class="card"><h2>${esc(tr('المناسبات هذا الأسبوع'))}</h2>${tbl([{ t: 'الموظف', h: a => `<span data-nt>${hncNm(a.r)}</span>` }, { t: 'المناسبة', h: a => a.k === 'birthday' ? esc(tr('يوم الميلاد')) : esc(tr('ذكرى الالتحاق')) + ` <span class="num">${a.years}</span> ${esc(tr('سنة'))}` },
      { t: 'اليوم', h: a => `<span class="num">${esc(a.d)}</span>` }], oc.sort((x, y) => String(x.d).localeCompare(String(y.d))), { empty: 'لا مناسبات هذا الأسبوع', search: false })}
      <p class="small"><a href="#/kudos">${esc(tr('أرسل شكرا أو تهنئة'))}</a> · <a href="#/teammsg">${esc(tr('إعلان لفريقي'))}</a></p></div></div>`;
  hncPrint(page, 'ttx', '#ttbody', 'فريقي اليوم');
};

/* ---------------- 6. the team's shifts ---------------- */
VIEWS['#/teamroster'] = async (page, arg, q) => {
  if (!S.emp) { page.innerHTML = noEmpNote(); return; }
  const all = hncAll(q), from = (q && q.get('f')) || today(), to = new Date(new Date(from + 'T12:00:00Z').getTime() + 13 * 864e5).toISOString().slice(0, 10);
  const d = await db.rpc('team_roster', { p_company: S.cid, p_all: all, p_from: from, p_to: to }), shifts = d.shifts || [], rows = d.rows || [];
  const sn = Object.fromEntries(shifts.map(s => [s.id, (LANG === 'en' && s.name_en) || uN(s.name)])), days = []; for (let t = new Date(from + 'T12:00:00Z'); t.toISOString().slice(0, 10) <= to; t = new Date(t.getTime() + 864e5)) days.push(t.toISOString().slice(0, 10));
  const cell = (r, dd) => { if ((r.leave || []).some(l => l.from <= dd && l.to >= dd)) return `<span class="badge info">${esc(tr('إجازة'))}</span>`;
    const x = (r.days || []).find(y => y.d === dd); if (x) return x.off ? `<span class="badge">${esc(tr('راحة'))}</span>` : `<b>${esc(sn[x.s] || '')}</b>`;
    const b = shifts.find(s => s.id === r.base); return b ? (b.days || []).includes(new Date(dd + 'T12:00:00Z').getUTCDay()) ? `<span class="muted">${esc(sn[b.id])}</span>` : `<span class="muted">${esc(tr('راحة'))}</span>` : '—'; };
  const shift = (n) => new Date(new Date(from + 'T12:00:00Z').getTime() + n * 864e5).toISOString().slice(0, 10);
  page.innerHTML = hncHead('ورديات فريقي', 'وزّع ورديات من يتبعك للأيام القادمة؛ الأيام الماضية تعدّلها الموارد البشرية.',
      `<a class="btn" href="#/teamroster?f=${shift(-14)}${all ? '' : '&s=d'}">‹</a><a class="btn" href="#/teamroster?f=${shift(14)}${all ? '' : '&s=d'}">›</a>` + hncBtn('trx', 'طباعة') + (d.on && rows.length ? hncBtn('trs', 'توزيع الورديات', 'pri') : ''))
    + hncScope('#/teamroster', all) + (d.on ? '' : `<div class="note">${esc(tr('توزيع الورديات في منشأتك للموارد البشرية فقط. هذا الجدول للاطلاع.'))}</div>`)
    + `<div class="card" id="trbody" style="overflow:auto">${tbl([{ t: 'الموظف', h: r => `<span data-nt>${hncNm(r)}</span>` }].concat(days.map(dd => ({ t: dd.slice(5), h: r => cell(r, dd) }))), rows, { page: false, search: false, empty: 'لا يتبعك أحد' })}</div>
    <p class="muted small">${esc(tr('الخط الباهت = الوردية المعتادة للموظف، والعريض = ما وُزّع لذلك اليوم.'))}</p>`;
  hncOn(page, 'trx', () => printBlock($('#trbody', page), tr('ورديات فريقي') + ' ' + from + ' ← ' + to));
  hncOn(page, 'trs', () => {
    const so = `<option value="">${esc(tr('راحة'))}</option>` + shifts.map(s => opt(s.id, ((LANG === 'en' && s.name_en) || uN(s.name)) + ' ' + String(s.start || '').slice(0, 5) + '-' + String(s.end || '').slice(0, 5))).join('');
    const dlg = modal(tr('توزيع الورديات'), `<div class="fg">${field('من', `<input type="date" name="from" min="${d.today}" value="${from < d.today ? d.today : from}" required>`)}${field('إلى', `<input type="date" name="to" min="${d.today}" value="${to}" required>`)}
        ${field('الوردية الأولى', `<select name="s1">${so}</select>`)}${field('ثم (اختياري)', `<select name="s2"><option value="-">—</option>${so}</select>`)}${field('ثم (اختياري)', `<select name="s3"><option value="-">—</option>${so}</select>`)}
        ${field('التبديل كل (أيام)', '<input type="number" name="every" min="1" max="31" value="7">')}${rstRestBox()}</div>
        <div class="muted small" style="margin:8px 0">${esc(tr('اختر الموظفين'))}</div><div style="max-height:240px;overflow:auto">${rows.map(r => `<label class="row" style="gap:6px"><input type="checkbox" data-te="${r.id}"> <span data-nt>${hncNm(r)}</span></label>`).join('')}</div>`,
      { wide: true, onOk: async (f, dd) => { const emps = $$('[data-te]:checked', dd).map(x => x.dataset.te); const sh = [f.s1, f.s2, f.s3].filter(x => x !== '-' && x != null).map(x => x || null);
        const n = await db.rpc('team_roster_set', { p_company: S.cid, p_emps: emps, p_from: f.from, p_to: f.to, p_shifts: sh.length ? sh : [null], p_every: +f.every || 7, p_rest: !f.norest }); toast(tr('تم') + ': ' + n); route(); } });
    return dlg; });
};

/* ---------------- 7. the team's training and documents ---------------- */
VIEWS['#/teamdev'] = async (page, arg, q) => {
  if (!S.emp) { page.innerHTML = noEmpNote(); return; }
  const all = hncAll(q), rows = await db.rpc('team_dev', { p_company: S.cid, p_all: all }), td = today();
  const late = c => !c.passed && c.due && c.due < td, ST = { enrolled: 'مسجّل', completed: 'أكمل', no_show: 'لم يحضر' };
  const docs = [], trs = [], crs = [];
  rows.forEach(r => { (r.docs || []).forEach(x => docs.push(Object.assign({ r }, x))); (r.trainings || []).forEach(x => trs.push(Object.assign({ r }, x))); (r.courses || []).forEach(x => crs.push(Object.assign({ r }, x))); });
  page.innerHTML = hncHead('تدريب فريقي ومستنداته', 'الدورات والتعلّم الإلكتروني والمستندات المنتهية أو التي تنتهي خلال 90 يوما.', hncBtn('tdx', 'تصدير وطباعة')) + hncScope('#/teamdev', all)
    + `<div class="grid">${hncKpi('مستندات منتهية', docs.filter(x => x.d < td).length, docs.some(x => x.d < td) ? 'bad' : '')}${hncKpi('تنتهي خلال 90 يوما', docs.filter(x => x.d >= td).length)}${hncKpi('دورات إلكترونية متأخرة', crs.filter(late).length, crs.some(late) ? 'bad' : '')}${hncKpi('دورات آخر سنة', trs.length)}</div>
    <div id="tdbody"><div class="card"><h2>${esc(tr('المستندات'))}</h2>${tbl([{ t: 'الموظف', h: x => `<span data-nt>${hncNm(x.r)}</span>` }, { t: 'المستند', h: x => esc(tr(hncDoc[x.t] || x.t)) + (x.title ? ' · ' + esc((LANG === 'en' && x.title_en) || uT(x.title)) : '') },
      { t: 'ينتهي', h: x => `<span class="num ${x.d < td ? 'bad' : 'warn'}">${esc(x.d)}</span>` }], docs.sort((a, b) => String(a.d).localeCompare(String(b.d))), { empty: 'لا مستندات منتهية أو قريبة الانتهاء', search: false })}
      <p class="muted small">${esc(tr('التجديد تتولاه الموارد البشرية؛ هنا للمتابعة والتذكير.'))}</p></div>
    <div class="card"><h2>${esc(tr('التعلّم الإلكتروني'))}</h2>${tbl([{ t: 'الموظف', h: x => `<span data-nt>${hncNm(x.r)}</span>` }, { t: 'الدورة', h: x => esc(uT(x.title)) }, { t: 'الموعد', h: x => fdate(x.due) },
      { t: 'الحالة', h: x => x.passed ? `<span class="badge ok">${esc(tr('اجتاز'))}</span>` : late(x) ? `<span class="badge bad">${esc(tr('متأخر'))}</span>` : `<span class="badge">${esc(tr('لم يكمل'))}</span>` }], crs, { empty: 'لا دورات مطلوبة', search: false })}</div>
    <div class="card"><h2>${esc(tr('الدورات التدريبية'))}</h2>${tbl([{ t: 'الموظف', h: x => `<span data-nt>${hncNm(x.r)}</span>` }, { t: 'الدورة', h: x => esc((LANG === 'en' && x.title_en) || uT(x.title)) }, { t: 'من', h: x => fdate(x.from) }, { t: 'إلى', h: x => fdate(x.to) },
      { t: 'الحالة', h: x => esc(tr(ST[x.status] || x.status)) }, { t: 'انتهاء الشهادة', h: x => x.cert_expiry ? `<span class="num ${x.cert_expiry < td ? 'bad' : ''}">${esc(x.cert_expiry)}</span>` : '' }], trs, { empty: 'لا دورات خلال السنة', search: false })}</div></div>`;
  hncPrint(page, 'tdx', '#tdbody', 'تدريب فريقي ومستنداته');
};

/* ---------------- 8. team announcements and messages to the manager ---------------- */
VIEWS['#/teammsg'] = async (page, arg, q) => {
  if (!S.emp) { page.innerHTML = noEmpNote(); return; }
  const d = await db.rpc('team_msg_list', { p_company: S.cid }), tab = (q && q.get('t')) || 'in', mgr = d.manager;
  const inbox = d.inbox || [], sent = d.sent || [], tm = x => `<span class="num">${esc(saT(x))}</span>`;
  page.innerHTML = hncHead(d.team ? 'رسائل فريقي ومديري' : 'رسائلي مع مديري', 'الإعلانات والرسائل هنا مسجلة بتاريخها ولا تُعدّل ولا تُحذف، ويراها طرفاها فقط.',
      (mgr ? hncBtn('tmw', 'رسالة لمديري', 'pri') : '') + (d.team ? hncBtn('tma', 'إعلان لفريقي', 'pri') : ''))
    + `<div class="tabs" style="margin-bottom:10px"><a href="#/teammsg" class="${tab === 'in' ? 'on' : ''}">${esc(tr('الوارد'))} <span class="num">(${inbox.filter(x => !x.read).length})</span></a><a href="#/teammsg?t=out" class="${tab === 'out' ? 'on' : ''}">${esc(tr('ما أرسلته'))}</a></div>
    <div class="card" id="tmrows">${tab === 'in' ? tbl([{ t: 'التاريخ', h: x => tm(x.at) }, { t: 'من', h: x => `<span data-nt>${esc(x.from_name || '')}</span>` }, { t: 'النوع', h: x => esc(tr(x.kind === 'ann' ? 'إعلان' : 'رسالة')) },
        { t: 'الموضوع', h: x => (x.read ? '' : '● ') + esc(uT(x.subject)) }, { t: 'الحالة', h: x => x.kind === 'msg' ? (x.status === 'answered' ? `<span class="badge ok">${esc(tr('تم الرد'))}</span>` : `<span class="badge warn">${esc(tr('بانتظار ردك'))}</span>`) : '' }], inbox, { onRow: true, empty: 'لا يوجد وارد' })
      : tbl([{ t: 'التاريخ', h: x => tm(x.at) }, { t: 'المرسل إليه', h: x => x.kind === 'ann' ? esc(tr(x.scope === 'all' ? 'كل الفريق' : 'المباشرون')) : `<span data-nt>${esc(x.to_name || '')}</span>` },
        { t: 'الموضوع', h: x => esc(uT(x.subject)) }, { t: 'الحالة', h: x => x.kind === 'ann' ? `${esc(tr('قرأه'))} <span class="num">${x.n_read}/${x.n}</span>` : x.status === 'answered' ? `<span class="badge ok">${esc(tr('تم الرد'))}</span>${x.seen ? '' : ' ●'}` : `<span class="badge">${esc(tr('بانتظار الرد'))}</span>` }], sent, { onRow: true, empty: 'لم ترسل شيئا' })}</div>`;
  const show = (x, mine) => {
    if (!mine && !x.read) db.rpc('team_msg_read', { p_id: x.id }).catch(() => {});
    if (mine && x.status === 'answered' && !x.seen) db.rpc('team_msg_seen', { p_id: x.id }).catch(() => {});
    const canReply = !mine && x.kind === 'msg' && x.status === 'open';
    const body = `<div id="tmone"><p class="small muted">${tm(x.at)} · ${esc(tr(x.kind === 'ann' ? 'إعلان' : 'رسالة'))}${mine ? '' : ' · <span data-nt>' + esc(uT(x.from_name) || '') + '</span>'}</p><h3 style="margin:4px 0">${esc(uT(x.subject))}</h3><div style="white-space:pre-wrap">${esc(uT(x.body))}</div>
      ${x.reply ? `<hr><p class="small muted">${esc(tr('الرد'))} · ${tm(x.reply_at)}${x.reply_name ? ' · <span data-nt>' + esc(x.reply_name) + '</span>' : ''}</p><div style="white-space:pre-wrap">${esc(uT(x.reply))}</div>` : ''}</div>
      ${canReply ? field('ردك', '<textarea name="reply" rows="4" maxlength="4000" required></textarea>', 'wide') : ''}<button type="button" class="btn sm" id="tmpr">${esc(tr('طباعة'))}</button>`;
    const dlg = modal(tr(x.kind === 'ann' ? 'إعلان' : 'رسالة'), body, canReply ? { ok: 'إرسال الرد', onOk: async f => { await db.rpc('team_msg_reply', { p_id: x.id, p_reply: f.reply }); toast(tr('تم الإرسال')); route(); } } : {});
    $('#tmpr', dlg).onclick = () => { dlg.close(); printBlock($('#tmone', dlg) || document.createElement('div'), tr(x.kind === 'ann' ? 'إعلان' : 'رسالة') + ' — ' + x.subject); };
    $('#dlg').addEventListener('close', () => { if (!mine && !x.read && page.isConnected) route(); }, { once: true });
  };
  bindRows($('#tmrows', page), tab === 'in' ? inbox : sent, x => show(x, tab !== 'in'));
  const write = ann => modal(tr(ann ? 'إعلان لفريقي' : 'رسالة لمديري'), `<div class="fg">${ann ? field('إلى', `<select name="all"><option value="0">${esc(tr('المباشرون'))}</option><option value="1">${esc(tr('كل الفريق (المباشر وغير المباشر)'))}</option></select>`, 'wide')
      : `<p class="wide">${esc(tr('إلى'))}: <b data-nt>${esc(mgr ? (LANG === 'en' && mgr.full_name_en) || mgr.full_name : '')}</b></p>`}
      ${field('الموضوع', inp('subject', '', 'required maxlength="150"'), 'wide')}${field('النص', '<textarea name="body" rows="6" maxlength="4000" required></textarea>', 'wide')}</div>
      <p class="muted small">${esc(tr('تُحفظ الرسالة بتاريخها ولا يمكن تعديلها أو حذفها بعد الإرسال.'))}</p>`,
    { ok: 'إرسال', onOk: async f => { if (ann) await db.rpc('team_ann_send', { p_company: S.cid, p_all: f.all === '1', p_subject: f.subject, p_body: f.body });
      else await db.rpc('team_msg_send', { p_company: S.cid, p_subject: f.subject, p_body: f.body }); toast(tr('تم الإرسال')); location.hash = '#/teammsg?t=out'; } });
  hncOn(page, 'tmw', () => write(false)); hncOn(page, 'tma', () => write(true));
};

/* ---------------- 9. HR «ابدأ هنا» ---------------- */
VIEWS['#/hrstart'] = async page => {
  if (!isHR()) return hncNo(page);
  const s = await db.rpc('hr_start', { p_company: S.cid }), n = k => +s[k] || 0;
  // [text, link, done?, figure shown]
  const steps = [
    ['جهّز المنشأة', [['الفروع ومواقع العمل', '#/branches', n('branches') > 0, n('branches')], ['الأقسام ورؤساؤها', '#/employees', n('departments') > 0 && n('heads') > 0, n('heads') + '/' + n('departments')],
      ['الدرجات الوظيفية وسلم الرواتب', '#/grades', n('grades') > 0, n('grades')], ['المناصب المعتمدة', '#/positions', n('positions') > 0, n('positions')],
      ['لائحة تنظيم العمل', '#/workreg', !!s.work_reg, ''], ['السياسات واللوائح', '#/policies', n('policies') > 0, n('policies')], ['مسارات اعتماد الطلبات', '#/workflows', n('workflows') > 0, n('workflows')]]],
    ['أضف الموظفين وملفاتهم', [['الموظفون', '#/employees', n('employees') > 0, n('employees')], ['المدير المباشر لكل موظف', '#/employees', n('no_manager') <= 0, n('no_manager') > 0 ? tr('ناقص') + ' ' + n('no_manager') : ''],
      ['رقم الهوية والآيبان', '#/employees', n('no_iban') + n('no_id') === 0, n('no_iban') + n('no_id') > 0 ? tr('ناقص') + ' ' + (n('no_iban') + n('no_id')) : ''],
      ['العقود', '#/docs', n('no_contract') === 0 && n('employees') > 0, n('no_contract') > 0 ? tr('بلا عقد') + ' ' + n('no_contract') : ''], ['المستندات وتواريخ انتهائها', '#/docs', n('docs') > 0, n('docs')],
      ['دخول الموظفين إلى وعد', '#/users', n('users') > 1, n('users')]]],
    ['الحضور والورديات', [['تفعيل الحضور ومواقع العمل', '#/att/settings', !!s.att && n('sites') > 0, n('sites')], ['الورديات', '#/roster', n('shifts') > 0, n('shifts')], ['العطل الرسمية لهذه السنة', '#/att/settings', n('holidays') > 0, n('holidays')]]],
    ['الإجازات', [['سياسات الإجازات', '#/leavepol', n('leave_pol') > 0, n('leave_pol')], ['تقويم إجازات الفريق', '#/leavecal', true, '']]],
    ['الرواتب والتأمينات', [['أول مسير رواتب معتمد', '#/payroll', n('runs_ok') > 0, n('runs_ok') + '/' + n('runs')], ['التأمين الطبي', '#/insurance', n('insurance') > 0, n('insurance')], ['نهاية الخدمة والمستحقات', '#/eos', true, '']]],
    ['التهيئة والأداء والتدريب والسلامة', [['قوالب التهيئة', '#/onboardplus', n('onboard') > 0, n('onboard')], ['دورة تقييم الأداء', '#/perfcycle', n('cycles') > 0, n('cycles')], ['التدريب', '#/training', n('trainings') > 0, n('trainings')],
      ['قوائم تفتيش السلامة', '#/safetyinsp/lists', n('checklists') > 0, n('checklists')]]],
    ['كل يوم', [['الاعتمادات المنتظرة', '#/approvals', n('pending') === 0, n('pending')], ['مستندات وعقود تنتهي خلال 30 يوما', '#/docs', n('docs_due') === 0, n('docs_due')], ['لوحة الموارد البشرية', '#/hrdash', true, ''], ['الامتثال', '#/compliance', true, '']]]];
  const done = steps.reduce((a, [, xs]) => a + xs.filter(x => x[2]).length, 0), total = steps.reduce((a, [, xs]) => a + xs.length, 0);
  page.innerHTML = hncHead('ابدأ هنا: مهام الموارد البشرية', 'الشاشات مرتبة حسب المهمة، من تجهيز المنشأة إلى العمل اليومي. ما اكتمل عليه علامة ✓.', `<span class="badge ${done === total ? 'ok' : 'warn'}">${esc(tr('اكتمل'))} <span class="num">${done}/${total}</span></span>`)
    + steps.map(([t, xs], i) => `<div class="card"><h2><span class="num">${i + 1}</span>. ${esc(tr(t))}</h2>${xs.map(([x, h, ok, v]) => `<a href="${h}" class="trow" style="display:flex;justify-content:space-between;gap:10px;padding:7px 0;border-bottom:1px solid var(--line)">
        <span>${ok ? '<span class="ok">✓</span>' : '<span class="muted">○</span>'} ${esc(tr(x))}</span><span class="small ${ok ? 'muted' : 'warn'}">${typeof v === 'number' ? `<span class="num">${v}</span>` : esc(String(v))}</span></a>`).join('')}</div>`).join('')
    + `<p class="muted small"><a href="#/guide">${esc(tr('دليل الاستخدام'))}</a></p>`;
};
