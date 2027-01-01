'use strict';
/* ===== 0324: administrative services «غير موجودة» part A — incoming mail and parcels, minutes of management meetings with actions,
   executive directives, the manager's diary kept by his assistants (with meeting requests), the manager's office dashboard, and the
   services settings (the team and the visitor rules). Screens only, loaded when opened; the menu and the bell are in admin8.js. ===== */
const A24_MK = { letter: 'خطاب', parcel: 'طرد', document: 'مستندات', other: 'أخرى' };
const A24_MS = { waiting: ['بانتظار الاستلام', 'wait'], delivered: ['سُلّم', 'ok'], returned: ['أُعيد للمرسل', ''], void: ['ملغى', 'bad'] };
const A24_DS = { open: ['جديد', 'wait'], accepted: ['قيد التنفيذ', 'info'], done: ['أُفيد بالإنجاز', 'ok'], closed: ['مغلق', ''], cancelled: ['ملغى', 'bad'] };
const A24_DA = { issue: 'أصدر التوجيه', accept: 'استلمه', progress: 'إفادة', done: 'أفاد بالإنجاز', close: 'أغلقه', return: 'أعاده للاستكمال', extend: 'مدّد المهلة', cancel: 'ألغاه' };
const A24_AS = { requested: ['بانتظار الرد', 'wait'], confirmed: ['مؤكد', 'ok'], declined: ['اعتذار', 'bad'], cancelled: ['ملغى', ''], done: ['تم', ''] };
const A24_AK = { meeting: 'اجتماع', call: 'اتصال', visit: 'زيارة', block: 'وقت محجوز' };
const A24_MN = { draft: ['مسودة', 'wait'], final: ['معتمد', 'ok'], void: ['ملغى', 'bad'] };
const a24B = (m, s) => { const x = m[s] || [s, '']; return `<span class="badge ${x[1]}">${esc(tr(x[0]))}</span>`; };
const a24Desk = () => typeof admDesk === 'function' && admDesk();
const a24T = t => saT(t);
const a24Uid = () => S.session && S.session.user && S.session.user.id;
async function a24People() { const r = await db.rpc('staff_directory', { p_company: S.cid }).catch(() => []); const m = {}; (r || []).forEach(e => m[e.id] = e); return { list: r || [], m }; }
const a24Deps = () => db.get('departments', { company_id: 'eq.' + S.cid, select: 'id,name,name_en,head_id', order: 'name' }).catch(() => []);
const a24Pick = (name, list, sel, empty) => `<select name="${name}">${empty !== false ? `<option value="">${esc(tr(empty || '—'))}</option>` : ''}${list.map(e => opt(e.id, uN(e.name) + (e.job ? ' · ' + uN(e.job) : ''), sel || '')).join('')}</select>`;
const a24Many = (name, list, sel) => `<div class="card" style="max-height:200px;overflow:auto;padding:6px">${list.map(e => `<label class="row small" style="gap:6px"><input type="checkbox" name="${name}" value="${e.id}" style="width:auto"${(sel || []).includes(e.id) ? ' checked' : ''}> <span data-nt>${esc(e.name)}</span> <span class="muted">${esc(uN(e.department) || '')}</span></label>`).join('')}</div>`;
function a24Print(title, html) {
  const doc = document.createElement('div'); doc.className = 'pdoc'; doc.setAttribute('data-nt', ''); doc.dir = 'rtl';
  doc.innerHTML = printHead(title) + html; printWith(doc, '@page{size:' + (printPrefs().paper || 'A4') + ' portrait;margin:14mm}');
}

/* ----- 1. incoming mail and parcels ----- */
VIEWS['#/mail'] = async (page, arg, q) => {
  const desk = a24Desk(), all = q && q.get('v') === 'all';
  const [rows, pp, deps] = await Promise.all([db.get('mail_items', Object.assign({ company_id: 'eq.' + S.cid, order: 'received_at.desc', limit: 300 }, all ? { received_at: 'gte.' + addDays(today(), -90) + 'T00:00:00+03:00' } : { status: 'eq.waiting' })), a24People(), a24Deps()]);
  const dn = {}; deps.forEach(d => dn[d.id] = d.name);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr(desk ? 'البريد والطرود الواردة' : 'بريدي في الاستقبال'))}</h1><div class="muted small">${esc(tr('يُسجّل الاستقبال كل خطاب أو طرد يصل، فيصل للموظف تنبيه في الجرس والجوال، ويُسلَّم له بتوقيعه على شاشة الاستقبال.'))}</div></div>
      <div class="row">${desk ? `<button class="btn pri" id="mln">+ ${esc(tr('تسجيل وارد'))}</button>` : ''}</div></div>
    <div class="row" style="justify-content:space-between;margin-bottom:10px"><div class="seg"><a href="#/mail" class="${all ? '' : 'on'}">${esc(tr('بانتظار الاستلام'))}</a><a href="#/mail?v=all" class="${all ? 'on' : ''}">${esc(tr('آخر 90 يوما'))}</a></div><button class="btn sm" id="mlx">${esc(tr('تصدير'))}</button></div>
    <div class="card" id="mll">${tbl([{ t: 'الرقم', h: x => `<span class="num">${esc(x.no || '')}</span>` }, { t: 'النوع', h: x => esc(tr(A24_MK[x.kind] || x.kind)) }, { t: 'من', h: x => `<span data-nt>${esc(x.from_party || '')}</span>${x.carrier ? `<div class="small muted" data-nt>${esc(x.carrier)} ${esc(x.tracking || '')}</div>` : ''}` },
      { t: 'المستلم', h: x => esc(uN((pp.m[x.recipient_emp] || {}).name) || dn[x.department_id] || '—') }, { t: 'وصل', h: x => `<span class="num small">${esc(a24T(saT(x.received_at)))}</span>` }, { t: 'الرف', h: x => esc(x.shelf || '') },
      { t: 'الحالة', h: x => a24B(A24_MS, x.status) + (x.picked_by ? `<div class="small muted">${esc(x.picked_by)}</div>` : '') }], rows, { onRow: desk, empty: desk ? 'لا يوجد بريد بانتظار التسليم' : 'لا يوجد لك بريد في الاستقبال' })}</div>`;
  $('#mlx', page).onclick = () => exportMenu($('#mll', page), 'mail-register', tr('سجل البريد الوارد'));
  if ($('#mln', page)) $('#mln', page).onclick = () => modal(tr('تسجيل بريد وارد'), `<div class="fg">${field('النوع', `<select name="k">${Object.entries(A24_MK).map(([k, t]) => opt(k, tr(t), 'parcel')).join('')}</select>`)}${field('الموظف المستلم', a24Pick('r', pp.list))}
      ${field('أو الإدارة', `<select name="d"><option value="">—</option>${deps.map(d => opt(d.id, uN(d.name))).join('')}</select>`)}${field('من', inp('f', '', 'maxlength="200"'))}${field('شركة الشحن', inp('c', '', 'maxlength="80"'))}${field('رقم الشحنة', inp('t', '', 'maxlength="80" dir="ltr"'))}
      ${field('مكان الحفظ', inp('s', '', 'maxlength="40"'))}${field('ملاحظة', inp('n', '', 'maxlength="500"'), 'wide')}</div>`,
    { onOk: async f => { await db.rpc('mail_receive', { p_company: S.cid, p: { kind: f.k, recipient: f.r, department: f.d, from: f.f, carrier: f.c, tracking: f.t, shelf: f.s, note: f.n } }); toast(tr('سُجّل ووصل التنبيه للموظف')); route(); } });
  if (desk) bindRows($('#mll', page), rows, x => {
    if (x.status !== 'waiting') { if (x.sig_id) db.rpc('adm_sig', { p_id: x.sig_id }).then(g => modal(tr('توقيع المستلم'), `<p>${esc(g.signer || '')} · <span class="num">${esc(a24T(g.at))}</span></p><img src="${esc(g.png)}" alt="" style="max-width:100%;border:1px solid #ddd">`, {})).catch(e => toast(e.message)); return; }
    const d = modal(tr('تسليم') + ' · ' + (x.no || ''), `<p class="small">${esc(tr(A24_MK[x.kind]))} · <span data-nt>${esc(x.from_party || '')}</span> · ${esc(uN((pp.m[x.recipient_emp] || {}).name) || dn[x.department_id] || '')}</p>${field('اسم المستلم (إن استلمه غيره)', inp('b', '', 'maxlength="120"'), 'wide')}<div id="mlsig"></div>
      <div class="row" style="gap:6px;margin-top:8px"><button type="button" class="btn sm" id="mlr">${esc(tr('أُعيد للمرسل'))}</button><button type="button" class="btn sm" id="mlv">${esc(tr('إلغاء القيد'))}</button></div>`,
      { ok: 'سُلّم', onOk: async f => { if (pad.empty()) throw new Error(tr('توقيع المستلم مطلوب')); await db.rpc('mail_deliver', { p_id: x.id, p_sig: pad.png(), p_by: f.b || null }); toast(tr('تم التسليم')); route(); } });
    const pad = signPad($('#mlsig', d));
    const step = to => modal(tr(to === 'void' ? 'إلغاء القيد' : 'أُعيد للمرسل'), field('السبب', inp('r', '', 'required maxlength="300"'), 'wide'), { onOk: async f => { await db.rpc('mail_step', { p_id: x.id, p_to: to, p_reason: f.r }); route(); } });
    $('#mlr', d).onclick = () => step('returned'); $('#mlv', d).onclick = () => step('void');
  });
};

/* ----- 2. minutes of management meetings ----- */
VIEWS['#/minutes'] = async (page, arg, q) => {
  const id = q && q.get('id');
  if (id) return a24Minute(page, id);
  const [rows, acts, pp] = await Promise.all([db.get('mtg_minutes', { company_id: 'eq.' + S.cid, status: 'neq.void', order: 'held_at.desc', limit: 300 }), db.rpc('my_mtg_actions', { p_company: S.cid }).catch(() => []), a24People()]);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('محاضر الاجتماعات'))}</h1><div class="muted small">${esc(tr('محاضر الاجتماعات الإدارية العادية: يكتبها السكرتير أو أحد الحضور، ويعتمدها رئيس الاجتماع فتُرقّم وتُختم، وتصل التكليفات لأصحابها بمواعيدها ويُتابع إنجازها.'))}</div></div>
      <div class="row"><button class="btn pri" id="mtn">+ ${esc(tr('محضر جديد'))}</button></div></div>
    ${acts.length ? `<div class="card"><h2>${esc(tr('تكليفاتي'))}</h2>${tbl([{ t: 'التكليف', h: a => `<b data-nt>${esc(a.title)}</b>` }, { t: 'الاجتماع', h: a => `<a href="#/minutes?id=${a.minute}"><span class="num">${esc(a.no || '')}</span> <span data-nt>${esc(a.mtg)}</span></a>` },
      { t: 'الموعد', h: a => `<span class="num ${a.late ? 'bad' : ''}">${esc(a.due || '')}</span>` }, { t: '', h: a => `<button class="btn sm pri" data-mad="${a.id}">${esc(tr('تم'))}</button>` }], acts, { page: false, search: false })}</div>` : ''}
    <div class="card" id="mtl">${tbl([{ t: 'الرقم', h: x => `<span class="num">${esc(x.no || '—')}</span>` }, { t: 'الاجتماع', h: x => `<b data-nt>${esc(x.title)}</b>` }, { t: 'التاريخ', h: x => `<span class="num">${esc(a24T(x.held_at))}</span>` },
      { t: 'الرئيس', h: x => esc(uN((pp.m[x.chair_emp] || {}).name) || '') }, { t: 'الحالة', h: x => a24B(A24_MN, x.status) + (x.conf !== 'normal' ? ` <span class="badge bad">${esc(tr('سري'))}</span>` : '') }], rows, { onRow: true, empty: 'لا توجد محاضر' })}</div>`;
  bindRows($('#mtl', page), rows, x => { location.hash = '#/minutes?id=' + x.id; });
  $('#mtn', page).onclick = () => a24MinuteForm(null, pp);
  $$('[data-mad]', page).forEach(b => b.onclick = () => modal(tr('إنجاز التكليف'), field('ما تم', `<textarea name="n" rows="3" maxlength="1000" required></textarea>`, 'wide'), { onOk: async f => { await db.rpc('mtg_action_step', { p_id: b.dataset.mad, p_to: 'done', p_note: f.n }); toast(tr('تم الحفظ')); route(); } }));
};
async function a24MinuteForm(x, pp, acts) {
  const deps = await a24Deps(), lines = (acts || []).filter(a => a.status === 'open');
  const row = a => `<div class="row" data-al style="gap:6px;margin-bottom:6px"><input type="hidden" data-ai value="${esc(a.id || '')}"><input data-at value="${esc(a.title || '')}" maxlength="500" placeholder="${esc(tr('التكليف'))}" style="flex:2">${a24Pick('', pp.list, a.owner_emp, 'المسؤول').replace('<select name="">', '<select data-ao style="flex:1">')}<input type="date" data-ad value="${esc(a.due_on || '')}" style="width:auto"></div>`;
  const d = modal(tr(x ? 'تعديل المحضر' : 'محضر جديد'), `<div class="fg">${field('عنوان الاجتماع', inp('t', x ? x.title : '', 'required maxlength="200"'), 'wide')}${field('التاريخ والوقت', `<input type="datetime-local" name="h" value="${esc(x ? saT(x.held_at).replace(' ', 'T') : today() + 'T09:00')}" required>`)}
      ${field('المكان', inp('p', x ? x.place || '' : '', 'maxlength="200"'))}${field('رئيس الاجتماع', a24Pick('c', pp.list, x ? x.chair_emp : ''))}${field('الإدارة', `<select name="dp">${none(x ? x.department_id || '' : '')}${deps.map(z => opt(z.id, uN(z.name), x ? x.department_id || '' : '')).join('')}</select>`)}
      ${field('السرية', `<select name="cf">${opt('normal', tr('عادي'), x ? x.conf : 'normal')}${opt('confidential', tr('سري: للحضور فقط'), x ? x.conf : '')}</select>`)}${field('الضيوف من خارج المنشأة', inp('g', x ? x.guests || '' : '', 'maxlength="500"'))}
      ${field('الحضور', a24Many('at', pp.list, x ? x.attendees : []), 'wide')}${field('المعتذرون', a24Many('ab', pp.list, x ? x.absentees : []), 'wide')}
      ${field('جدول الأعمال', `<textarea name="ag" rows="3" maxlength="8000">${esc(x ? x.agenda || '' : '')}</textarea>`, 'wide')}${field('ما دار في الاجتماع', `<textarea name="b" rows="6" maxlength="30000">${esc(x ? x.body || '' : '')}</textarea>`, 'wide')}
      ${field('القرارات', `<textarea name="dc" rows="4" maxlength="15000">${esc(x ? x.decisions || '' : '')}</textarea>`, 'wide')}</div>
    <h3>${esc(tr('التكليفات'))}</h3><div id="mal">${(lines.length ? lines : [{}]).map(row).join('')}</div><button type="button" class="btn sm" id="maa">+ ${esc(tr('تكليف'))}</button>`,
    { wide: true, onOk: async f => {
      const actions = $$('[data-al]', d).map(r => ({ id: $('[data-ai]', r).value || undefined, title: $('[data-at]', r).value, owner: $('[data-ao]', r).value, due: $('[data-ad]', r).value })).filter(a => (a.title || '').trim());
      const v = await db.rpc('mtg_save', { p_company: S.cid, p: { id: x ? x.id : '', title: f.t, held_at: f.h, place: f.p, chair: f.c, department: f.dp, conf: f.cf, guests: f.g, agenda: f.ag, body: f.b, decisions: f.dc,
        attendees: $$('[name=at]:checked', d).map(c => c.value), absentees: $$('[name=ab]:checked', d).map(c => c.value), actions } });
      toast(tr('حُفظت المسودة')); location.hash = '#/minutes?id=' + v; route(); } });
  $('#maa', d).onclick = () => $('#mal', d).insertAdjacentHTML('beforeend', row({}));
}
async function a24Minute(page, id) {
  const [[x], acts, pp] = await Promise.all([db.get('mtg_minutes', { id: 'eq.' + id }), db.get('mtg_actions', { minute_id: 'eq.' + id, status: 'neq.cancelled', order: 'sort' }), a24People()]);
  if (!x) { page.innerHTML = `<div class="err">${esc(tr('المحضر غير موجود'))}</div>`; return; }
  const nm = e => (pp.m[e] || {}).name || '—', mine = x.created_by === a24Uid(), chair = x.chair_emp && x.chair_emp === S.emp, draft = x.status === 'draft';
  page.innerHTML = `<div class="head"><div><a href="#/minutes" class="small">← ${esc(tr('محاضر الاجتماعات'))}</a><h1 data-nt>${esc(x.title)}</h1><div class="muted small"><span class="num">${esc(x.no || '')}</span> ${a24B(A24_MN, x.status)} · <span class="num">${esc(a24T(x.held_at))}</span>${x.place ? ' · ' + esc(uN(x.place)) : ''}</div></div>
      <div class="row" style="gap:6px;flex-wrap:wrap">${draft && (mine || chair) ? `<button class="btn" id="mte">${esc(tr('تعديل'))}</button><button class="btn" id="mtv">${esc(tr('إلغاء المسودة'))}</button>` : ''}${draft && chair && (!mine || has('owner', 'admin')) ? `<button class="btn pri" id="mtf">${esc(tr('اعتماد المحضر'))}</button>` : ''}<button class="btn" id="mtp">${esc(tr('طباعة'))}</button></div></div>
    ${draft && !chair ? `<p class="small muted">${esc(tr('يعتمد المحضر رئيس الاجتماع؛ بعد اعتماده لا يُعدّل.'))}</p>` : ''}${draft && chair && mine && !has('owner', 'admin') ? `<p class="small muted">${esc(tr('لا يعتمد المحضر من كتبه: يعتمده رئيس الاجتماع وهو غير كاتبه'))}</p>` : ''}
    <div class="card"><p><b>${esc(tr('رئيس الاجتماع'))}:</b> ${esc(nm(x.chair_emp))}</p><p><b>${esc(tr('الحضور'))}:</b> ${esc((x.attendees || []).map(nm).join('، ') || '—')}</p>${(x.absentees || []).length ? `<p><b>${esc(tr('المعتذرون'))}:</b> ${esc(x.absentees.map(nm).join('، '))}</p>` : ''}${x.guests ? `<p><b>${esc(tr('الضيوف'))}:</b> <span data-nt>${esc(x.guests)}</span></p>` : ''}
      ${x.agenda ? `<h3>${esc(tr('جدول الأعمال'))}</h3><div data-nt style="white-space:pre-wrap">${esc(x.agenda)}</div>` : ''}${x.body ? `<h3>${esc(tr('ما دار في الاجتماع'))}</h3><div data-nt style="white-space:pre-wrap">${esc(x.body)}</div>` : ''}${x.decisions ? `<h3>${esc(tr('القرارات'))}</h3><div data-nt style="white-space:pre-wrap">${esc(x.decisions)}</div>` : ''}</div>
    <div class="card"><h2>${esc(tr('التكليفات'))}</h2>${tbl([{ t: 'التكليف', h: a => `<span data-nt>${esc(a.title)}</span>${a.done_note ? `<div class="small muted" data-nt>${esc(a.done_note)}</div>` : ''}` }, { t: 'المسؤول', h: a => esc(nm(a.owner_emp)) },
      { t: 'الموعد', h: a => `<span class="num ${a.status === 'open' && a.due_on && a.due_on < today() ? 'bad' : ''}">${esc(a.due_on || '')}</span>` }, { t: 'الحالة', h: a => esc(tr(a.status === 'done' ? 'تم' : a.status === 'open' ? 'مفتوح' : 'ملغى')) },
      { t: '', h: a => x.status !== 'final' ? '' : a.status === 'open' && a.owner_emp === S.emp ? `<button class="btn sm pri" data-ad="${a.id}">${esc(tr('تم'))}</button>` : a.status === 'done' && (mine || chair) ? `<button class="btn sm" data-ar="${a.id}">${esc(tr('إعادة فتح'))}</button>` : '' }], acts, { page: false, search: false, empty: 'لا توجد تكليفات' })}</div>`;
  if ($('#mte', page)) $('#mte', page).onclick = () => a24MinuteForm(x, pp, acts);
  if ($('#mtv', page)) $('#mtv', page).onclick = () => modal(tr('إلغاء المسودة'), field('السبب', inp('r', '', 'required maxlength="300"'), 'wide'), { onOk: async f => { await db.rpc('mtg_void', { p_id: x.id, p_reason: f.r }); location.hash = '#/minutes'; } });
  if ($('#mtf', page)) $('#mtf', page).onclick = async () => { try { const n = await db.rpc('mtg_finalize', { p_id: x.id }); toast(tr('اعتُمد المحضر') + ' ' + n); route(); } catch (e) { toast(e.message); } };
  $$('[data-ad]', page).forEach(b => b.onclick = () => modal(tr('إنجاز التكليف'), field('ما تم', `<textarea name="n" rows="3" maxlength="1000" required></textarea>`, 'wide'), { onOk: async f => { await db.rpc('mtg_action_step', { p_id: b.dataset.ad, p_to: 'done', p_note: f.n }); route(); } }));
  $$('[data-ar]', page).forEach(b => b.onclick = () => modal(tr('إعادة فتح'), field('السبب', inp('n', '', 'required maxlength="1000"'), 'wide'), { onOk: async f => { await db.rpc('mtg_action_step', { p_id: b.dataset.ar, p_to: 'open', p_note: f.n }); route(); } }));
  $('#mtp', page).onclick = () => a24Print('محضر اجتماع', `<h2 style="text-align:center">${esc(uT(x.title))}</h2><p>الرقم: <b class="num">${esc(x.no || 'مسودة')}</b> · التاريخ: <span class="num">${esc(a24T(x.held_at))}</span> (<span class="numt">${esc(hijriOf(saT(x.held_at).slice(0, 10)))}</span>)${x.place ? ' · المكان: ' + esc(uN(x.place)) : ''}</p>
    <p><b>رئيس الاجتماع:</b> ${esc(nm(x.chair_emp))}</p><p><b>الحضور:</b> ${esc((x.attendees || []).map(nm).join('، '))}</p>${(x.absentees || []).length ? `<p><b>المعتذرون:</b> ${esc(x.absentees.map(nm).join('، '))}</p>` : ''}${x.guests ? `<p><b>الضيوف:</b> ${esc(x.guests)}</p>` : ''}
    ${x.agenda ? `<h3>جدول الأعمال</h3><div style="white-space:pre-wrap">${esc(uT(x.agenda))}</div>` : ''}${x.body ? `<h3>ما دار في الاجتماع</h3><div style="white-space:pre-wrap">${esc(uT(x.body))}</div>` : ''}${x.decisions ? `<h3>القرارات</h3><div style="white-space:pre-wrap">${esc(x.decisions)}</div>` : ''}
    <h3>التكليفات</h3><table class="ptbl" style="width:100%;border-collapse:collapse" border="1" cellpadding="4"><tr><th>#</th><th>التكليف</th><th>المسؤول</th><th>الموعد</th><th>الحالة</th></tr>${acts.map((a, i) => `<tr><td class="num">${i + 1}</td><td>${esc(uT(a.title))}</td><td>${esc(nm(a.owner_emp))}</td><td class="num">${esc(a.due_on || '')}</td><td>${a.status === 'done' ? 'تم' : 'مفتوح'}</td></tr>`).join('')}</table>
    <p style="margin-top:10mm">${x.status === 'final' ? `اعتمده رئيس الاجتماع داخل وعد في <span class="num">${esc(a24T(x.finalized_at))}</span><div style="font-size:7.5pt;color:#666" dir="ltr">${esc(x.sha || '')}</div>` : '<span style="color:#b91c1c">مسودة غير معتمدة</span>'}</p>`);
}

/* ----- 3. executive directives ----- */
VIEWS['#/directives'] = async (page, arg, q) => {
  const t = (q && q.get('t')) || 'in', oid = q && q.get('id');
  const [rows, deps, pp, mg] = await Promise.all([db.get('exec_directives', { company_id: 'eq.' + S.cid, order: 'due_on', limit: 500 }), a24Deps(), a24People(), db.rpc('appt_managers', { p_company: S.cid }).catch(() => [])]);
  const heads = new Set(deps.filter(d => d.head_id && d.head_id === S.emp).map(d => d.id)), dn = {}; deps.forEach(d => dn[d.id] = d.name);
  const rcv = x => x.to_emp ? x.to_emp === S.emp : heads.has(x.to_dept), uid = a24Uid(), office = !!(S.adm24 && S.adm24.office);
  const mineIss = x => x.written_by === uid || x.issuer_emp === S.emp || (mg.find(m => m.id === x.issuer_emp) || {}).mine;
  const pick = t === 'in' ? rows.filter(rcv) : t === 'out' ? rows.filter(mineIss) : rows;
  const to = x => (x.to_emp ? (pp.m[x.to_emp] || {}).name : dn[x.to_dept]) || '—', late = x => ['open', 'accepted'].includes(x.status) && x.due_on < today();
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('التوجيهات التنفيذية'))}</h1><div class="muted small">${esc(tr('يوجّه عضو الإدارة العليا (أو مساعده نيابة عنه) إدارة أو موظفا بمهلة، فيستلمه المنفذ ويفيد بما تم، ويغلقه المُصدر بعد التحقق. كل خطوة مسجلة.'))}</div></div>
      <div class="row">${office ? `<button class="btn pri" id="dnw">+ ${esc(tr('توجيه جديد'))}</button>` : ''}</div></div>
    <div class="seg" style="margin-bottom:10px">${[['in', 'الموجهة إليّ'], ['out', 'الصادرة مني أو من مديري'], ['all', 'الكل']].map(([k, l]) => `<a href="#/directives?t=${k}" class="${t === k ? 'on' : ''}">${esc(tr(l))}</a>`).join('')}</div>
    <div class="card" id="dl">${tbl([{ t: 'الرقم', h: x => `<span class="num">${esc(x.no || '')}</span>` }, { t: 'الموضوع', h: x => `<b data-nt>${esc(x.subject)}</b>${x.priority === 'urgent' ? ` <span class="badge bad">${esc(tr('عاجل'))}</span>` : ''}` },
      { t: 'من', h: x => esc(uN((pp.m[x.issuer_emp] || {}).name) || tr('الإدارة العليا')) }, { t: 'إلى', h: x => esc(to(x)) }, { t: 'المهلة', h: x => `<span class="num ${late(x) ? 'bad' : ''}">${esc(x.due_on)}</span>` }, { t: 'الحالة', h: x => a24B(A24_DS, x.status) + (late(x) ? ` <span class="badge bad">${esc(tr('متأخر'))}</span>` : '') }],
      pick, { onRow: true, empty: 'لا توجد توجيهات' })}</div>`;
  bindRows($('#dl', page), pick, x => a24DirOpen(x, { rcv: rcv(x), iss: mineIss(x), pp, to: to(x) }));
  if (oid) { const x = rows.find(r => r.id === oid); if (x) a24DirOpen(x, { rcv: rcv(x), iss: mineIss(x), pp, to: to(x) }); }
  if ($('#dnw', page)) $('#dnw', page).onclick = () => { const iss = mg.filter(m => m.mine);
    modal(tr('توجيه جديد'), `<div class="fg">${iss.length > 1 || (iss.length === 1 && iss[0].id !== S.emp) ? field('باسم', `<select name="i">${iss.map(m => opt(m.id, uN(m.name), S.emp || '')).join('')}</select>`) : ''}
      ${field('إلى الإدارة', `<select name="d"><option value="">—</option>${deps.map(z => opt(z.id, uN(z.name))).join('')}</select>`)}${field('أو إلى الموظف', a24Pick('e', pp.list))}${field('الموضوع', inp('s', '', 'required maxlength="300"'), 'wide')}
      ${field('التفاصيل', `<textarea name="b" rows="5" maxlength="10000"></textarea>`, 'wide')}${field('المهلة', `<input type="date" name="u" min="${today()}" value="${addDays(today(), 7)}" required>`)}
      ${field('الأولوية', `<select name="p">${opt('normal', tr('عادي'))}${opt('urgent', tr('عاجل'))}</select>`)}${field('السرية', `<select name="c">${opt('normal', tr('عادي'))}${opt('confidential', tr('سري: للمُصدر والمنفذ فقط'))}</select>`)}</div>`,
      { onOk: async f => { await db.rpc('dir_issue', { p_company: S.cid, p: { issuer: f.i || '', to_dept: f.e ? '' : f.d, to_emp: f.e, subject: f.s, body: f.b, due: f.u, priority: f.p, conf: f.c } }); toast(tr('صدر التوجيه')); location.hash = '#/directives?t=out'; route(); } }); };
};
async function a24DirOpen(x, o) {
  const log = await db.get('exec_directive_log', { directive_id: 'eq.' + x.id, order: 'at' }).catch(() => []);
  const ppl = await db.rpc('chat_people', { p_company: S.cid }).catch(() => []), un = {}; ppl.forEach(p => un[p.user_id] = p.name);
  const open = ['open', 'accepted'].includes(x.status), btn = (k, l, c) => `<button type="button" class="btn sm ${c || ''}" data-da="${k}">${esc(tr(l))}</button>`;
  const d = modal((x.no || '') + ' · ' + uT(x.subject), `<p class="small"><b>${esc(tr('من'))}:</b> ${esc(uN((o.pp.m[x.issuer_emp] || {}).name) || tr('الإدارة العليا'))} · <b>${esc(tr('إلى'))}:</b> ${esc(o.to)} · <b>${esc(tr('المهلة'))}:</b> <span class="num">${esc(x.due_on)}</span> ${a24B(A24_DS, x.status)}</p>
      ${x.body ? `<div class="card" data-nt style="white-space:pre-wrap">${esc(x.body)}</div>` : ''}${x.done_note ? `<p><b>${esc(tr('إفادة المنفذ'))}:</b> <span data-nt>${esc(x.done_note)}</span></p>` : ''}
      <h3>${esc(tr('سجل التوجيه'))}</h3>${tbl([{ t: 'الوقت', h: l => `<span class="num small">${esc(a24T(saT(l.at)))}</span>` }, { t: 'الإجراء', h: l => esc(tr(A24_DA[l.action] || l.action)) + (l.due_on && l.action === 'extend' ? ' <span class="num">' + esc(l.due_on) + '</span>' : '') }, { t: 'بواسطة', h: l => esc(un[l.by_user] || '') }, { t: 'ملاحظة', h: l => `<span data-nt>${esc(l.note || '')}</span>` }], log, { page: false, search: false })}
      <div class="row" style="gap:6px;flex-wrap:wrap;margin-top:8px">${o.rcv && x.status === 'open' ? btn('accept', 'استلمته', 'pri') : ''}${o.rcv && open ? btn('progress', 'إفادة') + btn('done', 'تم التنفيذ', 'pri') : ''}
        ${o.iss && x.status === 'done' ? btn('close', 'إغلاق بعد التحقق', 'pri') + btn('return', 'إعادة للاستكمال') : ''}${o.iss && open ? btn('extend', 'تمديد المهلة') + btn('cancel', 'إلغاء') : ''}<button type="button" class="btn sm" id="dpr">${esc(tr('طباعة'))}</button></div>`, { wide: true });
  $$('[data-da]', d).forEach(b => b.onclick = () => { const k = b.dataset.da;
    if (k === 'accept' || k === 'close') return busy(b, async () => { try { await db.rpc('dir_act', { p_id: x.id, p_action: k, p_note: null, p_due: null }); d.close(); route(); } catch (e) { toast(e.message); } });
    modal(tr(A24_DA[k]), k === 'extend' ? field('المهلة الجديدة', `<input type="date" name="u" min="${today()}" required>`) + field('السبب', inp('n', '', 'maxlength="2000"'), 'wide') : field(k === 'cancel' ? 'السبب' : k === 'return' ? 'ما ينقص' : 'ما تم', `<textarea name="n" rows="3" maxlength="2000" required></textarea>`, 'wide'),
      { onOk: async f => { await db.rpc('dir_act', { p_id: x.id, p_action: k, p_note: f.n || null, p_due: f.u || null }); route(); } }); });
  $('#dpr', d).onclick = () => a24Print('توجيه تنفيذي', `<p>الرقم: <b class="num">${esc(x.no || '')}</b> · التاريخ: <span class="num">${esc(saT(x.created_at).slice(0, 10))}</span> · المهلة: <span class="num">${esc(x.due_on)}</span>${x.priority === 'urgent' ? ' · <b>عاجل</b>' : ''}</p>
    <p><b>من:</b> ${esc(uN((o.pp.m[x.issuer_emp] || {}).name) || 'الإدارة العليا')} · <b>إلى:</b> ${esc(o.to)}</p><h3>${esc(uT(x.subject))}</h3><div style="white-space:pre-wrap;line-height:1.9">${esc(uT(x.body) || '')}</div>
    <h3>سجل التوجيه</h3><table border="1" cellpadding="4" style="width:100%;border-collapse:collapse">${log.map(l => `<tr><td class="num">${esc(a24T(saT(l.at)))}</td><td>${esc(A24_DA[l.action] || l.action)}</td><td>${esc(un[l.by_user] || '')}</td><td>${esc(uN(l.note) || '')}</td></tr>`).join('')}</table>`);
}

/* ----- 4. the manager's diary: kept by the manager and his assistants; employees ask for a meeting ----- */
VIEWS['#/agenda'] = async (page, arg, q) => {
  const mg = await db.rpc('appt_managers', { p_company: S.cid }).catch(() => []), canKeep = mg.filter(m => m.mine);
  const who = (q && q.get('m')) || (canKeep[0] || {}).id || '', from = (q && q.get('d')) || today(), to = addDays(from, 13);
  const [rows, mine, st] = await Promise.all([who ? db.get('exec_appts', { manager_emp: 'eq.' + who, starts_at: 'gte.' + from + 'T00:00:00+03:00', and: `(starts_at.lt.${addDays(to, 1)}T00:00:00+03:00)`, status: 'in.(requested,confirmed,done)', order: 'starts_at' }).catch(() => []) : [],
    db.get('exec_appts', { requested_by: 'eq.' + a24Uid(), order: 'starts_at.desc', limit: 30 }).catch(() => []), db.get('adm_settings', { company_id: 'eq.' + S.cid }).catch(() => [])]);
  const reqs = rows.filter(r => r.status === 'requested'), cal = rows.filter(r => r.status !== 'requested'), mn = {}; mg.forEach(m => mn[m.id] = m.name);
  const others = mg.filter(m => m.id !== S.emp);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr(canKeep.length ? 'مواعيد المدير' : 'طلب موعد مع مدير'))}</h1><div class="muted small">${esc(tr('يدير المدير أو مساعده مواعيده ويرد على طلبات المقابلة؛ ويطلب الموظف موعدا فيرى أوقات الانشغال فقط دون تفاصيلها.'))}</div></div>
      <div class="row" style="gap:6px;flex-wrap:wrap">${others.length ? `<button class="btn" id="agq">${esc(tr('طلب موعد'))}</button>` : ''}${who ? `<button class="btn pri" id="agn">+ ${esc(tr('موعد'))}</button><button class="btn" id="agi">${esc(tr('تصدير .ics'))}</button>` : ''}${S.emp && mg.some(m => m.id === S.emp) || has('owner', 'admin') ? `<button class="btn" id="ags">${esc(tr('مساعدو المكتب'))}</button>` : ''}</div></div>
    ${canKeep.length ? `<div class="row" style="gap:6px;margin-bottom:10px;flex-wrap:wrap"><select id="agm" style="width:auto">${canKeep.map(m => opt(m.id, m.id === S.emp ? tr('مواعيدي') : uN(m.name), who)).join('')}</select><input type="date" id="agd" value="${from}" style="width:auto"></div>
    ${reqs.length ? `<div class="card"><h2>${esc(tr('طلبات بانتظار الرد'))} <span class="badge wait num">${reqs.length}</span></h2>${tbl([{ t: 'الموعد المطلوب', h: r => `<span class="num">${esc(a24T(r.starts_at))}</span>` }, { t: 'من', h: r => esc(r.with_whom || '') }, { t: 'الموضوع', h: r => `<b data-nt>${esc(r.title)}</b>${r.request_note ? `<div class="small muted" data-nt>${esc(r.request_note)}</div>` : ''}` },
      { t: '', h: r => r.requested_by === a24Uid() ? '' : `<button class="btn sm pri" data-ok="${r.id}">${esc(tr('تأكيد'))}</button> <button class="btn sm" data-no="${r.id}">${esc(tr('اعتذار'))}</button>` }], reqs, { page: false, search: false })}</div>` : ''}
    <div class="card" id="agl"><h2>${esc(tr('الأسبوعان القادمان'))}</h2>${tbl([{ t: 'الوقت', h: r => `<span class="num">${esc(a24T(r.starts_at))} – ${esc(saT(r.ends_at).slice(11))}</span>` }, { t: 'النوع', h: r => esc(tr(A24_AK[r.kind] || '')) }, { t: 'الموضوع', h: r => `<b data-nt>${esc(r.title)}</b>${r.private ? ` <span class="badge">${esc(tr('خاص'))}</span>` : ''}` },
      { t: 'مع', h: r => `<span data-nt>${esc(r.with_whom || '')}</span>` }, { t: 'المكان', h: r => `<span data-nt>${esc(r.place || '')}</span>` }, { t: 'الحالة', h: r => a24B(A24_AS, r.status) }], cal, { onRow: true, page: false, empty: 'لا توجد مواعيد' })}</div>` : ''}
    ${mine.length ? `<div class="card"><h2>${esc(tr('طلباتي'))}</h2>${tbl([{ t: 'المدير', h: r => esc(mn[r.manager_emp] || '') }, { t: 'الوقت', h: r => `<span class="num">${esc(a24T(r.starts_at))}</span>` }, { t: 'الموضوع', h: r => `<span data-nt>${esc(r.title)}</span>` },
      { t: 'الحالة', h: r => a24B(A24_AS, r.status) + (r.decided_note ? `<div class="small muted" data-nt>${esc(r.decided_note)}</div>` : '') }, { t: '', h: r => ['requested', 'confirmed'].includes(r.status) ? `<button class="btn sm" data-cx="${r.id}">${esc(tr('إلغاء'))}</button>` : '' }], mine, { page: false, search: false })}</div>` : canKeep.length ? '' : `<div class="card empty">${esc(tr(others.length ? 'لم تطلب موعدا بعد. اضغط «طلب موعد» واختر المدير والوقت.' : has('owner', 'admin') ? 'لا يوجد مديرون في سجل الموظفين بعد: عيّن المدير المباشر في ملفات الموظفين، ثم حدد مساعده هنا.' : 'لا يوجد مدير تُطلب مواعيده هنا بعد.'))}</div>`}`;
  const go = (m, d) => { location.hash = '#/agenda?m=' + m + '&d=' + d; };
  if ($('#agm', page)) { $('#agm', page).onchange = e => go(e.target.value, from); $('#agd', page).onchange = e => go(who, e.target.value); }
  const form = r => modal(tr(r ? 'تعديل الموعد' : 'موعد جديد'), `<div class="fg">${field('الموضوع', inp('t', r ? r.title : '', 'required maxlength="200"'), 'wide')}${field('من', `<input type="datetime-local" name="f" value="${esc(r ? saT(r.starts_at).replace(' ', 'T') : from + 'T10:00')}" required>`)}${field('إلى', `<input type="datetime-local" name="u" value="${esc(r ? saT(r.ends_at).replace(' ', 'T') : from + 'T10:30')}" required>`)}
      ${field('النوع', `<select name="k">${Object.entries(A24_AK).map(([k, l]) => opt(k, tr(l), r ? r.kind : 'meeting')).join('')}</select>`)}${field('مع', inp('w', r ? r.with_whom || '' : '', 'maxlength="200"'))}${field('المكان', inp('p', r ? r.place || '' : '', 'maxlength="200"'))}
      <label class="row small" style="gap:6px"><input type="checkbox" name="pv" style="width:auto"${r && r.private ? ' checked' : ''}> ${esc(tr('خاص'))}</label></div>`,
    { onOk: async f => { await db.rpc('appt_save', { p_company: S.cid, p_manager: who, p: { id: r ? r.id : '', title: f.t, from: f.f, to: f.u, kind: f.k, with: f.w, place: f.p, private: !!f.pv } }); route(); } });
  if ($('#agn', page)) $('#agn', page).onclick = () => form(null);
  if ($('#agl', page)) bindRows($('#agl', page), cal, r => { if (r.status !== 'confirmed') return; const d = form(r); const b = document.createElement('div'); b.className = 'row'; b.style.gap = '6px';
    b.innerHTML = `<button type="button" class="btn sm" data-s="done">${esc(tr('تم'))}</button><button type="button" class="btn sm" data-s="cancelled">${esc(tr('إلغاء الموعد'))}</button>`; $('.db', d).appendChild(b);
    $$('[data-s]', b).forEach(x => x.onclick = async () => { try { await db.rpc('appt_step', { p_id: r.id, p_to: x.dataset.s, p_note: null }); d.close(); route(); } catch (e) { toast(e.message); } }); });
  $$('[data-ok]', page).forEach(b => b.onclick = () => { const r = reqs.find(x => x.id === b.dataset.ok);
    modal(tr('تأكيد الموعد'), `${field('الوقت', `<input type="datetime-local" name="f" value="${esc(saT(r.starts_at).replace(' ', 'T'))}" required>`)}${field('ملاحظة للطالب', inp('n', '', 'maxlength="500"'), 'wide')}`, { onOk: async f => { await db.rpc('appt_decide', { p_id: r.id, p_ok: true, p_note: f.n || null, p_from: f.f }); route(); } }); });
  $$('[data-no]', page).forEach(b => b.onclick = () => modal(tr('اعتذار'), field('السبب أو وقت مقترح', inp('n', '', 'required maxlength="500"'), 'wide'), { onOk: async f => { await db.rpc('appt_decide', { p_id: b.dataset.no, p_ok: false, p_note: f.n, p_from: null }); route(); } }));
  $$('[data-cx]', page).forEach(b => b.onclick = async () => { try { await db.rpc('appt_step', { p_id: b.dataset.cx, p_to: 'cancelled', p_note: null }); route(); } catch (e) { toast(e.message); } });
  if ($('#agi', page)) $('#agi', page).onclick = () => { const z = s => String(s).replace(/[-:]/g, '').slice(0, 15), e = s => String(s || '').replace(/[\\,;]/g, m => '\\' + m).replace(/\n/g, '\\n');
    const ev = cal.filter(r => r.status === 'confirmed').map(r => ['BEGIN:VEVENT', 'UID:' + r.id + '@waad', 'DTSTAMP:' + new Date().toISOString().replace(/[-:]/g, '').slice(0, 15) + 'Z', 'DTSTART;TZID=Asia/Riyadh:' + z(r.starts_at), 'DTEND;TZID=Asia/Riyadh:' + z(r.ends_at),
      'SUMMARY:' + e(r.private ? tr('موعد خاص') : r.title), r.place ? 'LOCATION:' + e(r.place) : '', 'END:VEVENT'].filter(Boolean).join('\r\n'));
    const ics = ['BEGIN:VCALENDAR', 'VERSION:2.0', 'PRODID:-//Waad//Agenda//AR', 'CALSCALE:GREGORIAN', ...ev, 'END:VCALENDAR'].join('\r\n');
    const a = document.createElement('a'); a.href = URL.createObjectURL(new Blob([ics], { type: 'text/calendar' })); a.download = 'waad-agenda-' + from + '.ics'; a.click(); setTimeout(() => URL.revokeObjectURL(a.href), 3000); };
  if ($('#agq', page)) $('#agq', page).onclick = () => { const d = modal(tr('طلب موعد'), `<div class="fg">${field('المدير', `<select name="m" required>${others.map(m => opt(m.id, uN(m.name) + (m.title ? ' · ' + uT(m.title) : ''))).join('')}</select>`)}${field('اليوم', `<input type="date" name="dd" value="${addDays(today(), 1)}" min="${today()}">`)}
      ${field('الوقت', `<input type="time" name="tm" value="10:00" required>`)}${field('المدة بالدقائق', `<input type="number" name="mi" min="10" max="240" step="5" value="${(st[0] || {}).appt_minutes || 30}">`)}${field('الموضوع', inp('t', '', 'required maxlength="200"'), 'wide')}${field('تفاصيل', inp('n', '', 'maxlength="1000"'), 'wide')}</div>
      <div class="small muted">${esc(tr('أوقات الانشغال في هذا اليوم'))}: <span id="agb" class="num">—</span></div>`,
    { onOk: async f => { await db.rpc('appt_request', { p_company: S.cid, p_manager: f.m, p: { from: f.dd + 'T' + f.tm, minutes: f.mi, title: f.t, note: f.n } }); toast(tr('أُرسل الطلب لمكتب المدير')); route(); } });
    const busyShow = async () => { const m = $('[name=m]', d).value, dd = $('[name=dd]', d).value; if (!m || !dd) return; const b = await db.rpc('appt_busy', { p_company: S.cid, p_manager: m, p_from: dd, p_to: dd }).catch(() => []);
      $('#agb', d).textContent = b.length ? b.map(x => saT(x.from).slice(11) + '–' + saT(x.to).slice(11)).join('، ') : tr('لا يوجد'); };
    $('[name=m]', d).onchange = busyShow; $('[name=dd]', d).onchange = busyShow; busyShow(); };
  if ($('#ags', page)) $('#ags', page).onclick = async () => { const own = mg.filter(m => m.id === S.emp), all = has('owner', 'admin') ? mg : own; if (!all.length) return toast(tr('حدد مدير قسم أولا من الأقسام')); const ppl = await db.rpc('chat_people', { p_company: S.cid }).catch(() => []);
    const d = modal(tr('مساعدو المكتب'), `<p class="small muted" style="margin-top:0">${esc(tr('يدير المساعد مواعيد المدير ويرد على طلبات المقابلة، ويرى لوحة مكتبه ويكتب التوجيهات باسمه إن كان من الإدارة العليا. يعيّنه المدير نفسه أو المالك.'))}</p>
      ${field('المدير', `<select id="asm">${all.map(m => opt(m.id, uN(m.name), S.emp || '')).join('')}</select>`, 'wide')}<div id="asl"></div>${field('إضافة مساعد', `<select id="asu"><option value="">—</option>${ppl.map(p => opt(p.user_id, uN(p.name))).join('')}</select>`, 'wide')}`, {});
    const load = async () => { const m = $('#asm', d).value; if (!m) return; const l = await db.rpc('assistant_list', { p_company: S.cid, p_manager: m }).catch(e => { toast(e.message); return []; });
      $('#asl', d).innerHTML = l.length ? l.map(a => `<div class="row small" style="justify-content:space-between"><span>${esc(uN(a.name))}</span><button type="button" class="btn sm" data-rm="${a.user}">${esc(tr('إزالة'))}</button></div>`).join('') : `<p class="small muted">${esc(tr('لا يوجد مساعدون'))}</p>`;
      $$('[data-rm]', d).forEach(b => b.onclick = async () => { try { await db.rpc('assistant_set', { p_company: S.cid, p_manager: m, p_user: b.dataset.rm, p_on: false }); load(); } catch (e) { toast(e.message); } }); };
    $('#asm', d).onchange = load; $('#asu', d).onchange = async e => { if (!e.target.value) return; try { await db.rpc('assistant_set', { p_company: S.cid, p_manager: $('#asm', d).value, p_user: e.target.value, p_on: true }); e.target.value = ''; load(); } catch (er) { toast(er.message); } }; load(); };
};

/* ----- 5. the manager's office dashboard ----- */
VIEWS['#/mgroffice'] = async (page, arg, q) => {
  const days = +((q && q.get('n')) || 3);
  let r; try { r = await db.rpc('mgr_office', { p_company: S.cid, p_days: days }); } catch (e) { page.innerHTML = `<div class="err">${esc(e.message)}</div>`; return; }
  const sum = k => r.rows.reduce((a, x) => a + (+x[k] || 0), 0);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('لوحة مكتب المدير'))}</h1><div class="muted small">${esc(tr('ما تأخر في كل إدارة: المعاملات الواردة بعد موعد ردها، والتوجيهات بعد مهلتها، وتكليفات الاجتماعات بعد موعدها، والطلبات والاعتمادات المنتظرة أكثر من المدة المختارة.'))}</div></div>
      <div class="row" style="gap:6px"><label class="small">${esc(tr('انتظار أكثر من'))} <select id="mon" style="width:auto">${[1, 3, 7, 14].map(n => opt(n, n, days)).join('')}</select> ${esc(tr('أيام'))}</label><button class="btn" id="mox">${esc(tr('تصدير'))}</button></div></div>
    <div class="grid">${[['معاملات متأخرة الرد', sum('corr'), '#/corr?late=1'], ['توجيهات متأخرة', sum('dirs_late'), '#/directives?t=all'], ['توجيهات مفتوحة', sum('dirs_open'), '#/directives?t=all'], ['تكليفات اجتماعات متأخرة', sum('acts'), '#/minutes'], ['طلبات موظفين تنتظر', sum('reqs'), '#/approvals'], ['اعتمادات مالية تنتظر', sum('appr'), '#/docappr']]
      .map(([t, n, h]) => `<a class="card kpi" href="${h}"><div class="muted small">${esc(tr(t))}</div><div class="v num ${n ? 'bad' : ''}">${n}</div></a>`).join('')}</div>
    <div id="mor"><div class="card"><h2>${esc(tr('حسب الإدارة'))}</h2>${tbl([{ t: 'الإدارة', h: x => esc(x.name === '—' ? tr('بلا إدارة') : uN(x.name)) }, { t: 'معاملات متأخرة', r: 1, h: x => `<span class="num">${x.corr}</span>` }, { t: 'توجيهات متأخرة', r: 1, h: x => `<span class="num ${x.dirs_late ? 'bad' : ''}">${x.dirs_late}</span>` },
      { t: 'توجيهات مفتوحة', r: 1, h: x => `<span class="num">${x.dirs_open}</span>` }, { t: 'تكليفات متأخرة', r: 1, h: x => `<span class="num">${x.acts}</span>` }, { t: 'طلبات تنتظر', r: 1, h: x => `<span class="num">${x.reqs}</span>` }, { t: 'اعتمادات تنتظر', r: 1, h: x => `<span class="num">${x.appr}</span>` }], r.rows, { page: false, empty: 'لا يوجد متأخر' })}</div>
    <div class="card"><h2>${esc(tr('التوجيهات المتأخرة'))}</h2>${tbl([{ t: 'الرقم', h: x => `<a class="num" href="#/directives?t=all&id=${x.id}">${esc(x.no)}</a>` }, { t: 'الموضوع', h: x => `<span data-nt>${esc(uT(x.subject))}</span>` }, { t: 'إلى', h: x => esc(x.to || '') }, { t: 'المهلة', h: x => `<span class="num bad">${esc(x.due)}</span>` }], r.late_dirs, { page: false, search: false, empty: 'لا يوجد' })}</div>
    <div class="card"><h2>${esc(tr('المعاملات الواردة المتأخرة'))}</h2>${tbl([{ t: 'الرقم', h: x => `<span class="num">${esc(x.no || '')}</span>` }, { t: 'الجهة', h: x => `<span data-nt>${esc(x.party || '')}</span>` }, { t: 'الموضوع', h: x => `<span data-nt>${esc(uT(x.subject))}</span>` }, { t: 'الرد قبل', h: x => `<span class="num bad">${esc(x.due)}</span>` }], r.late_corr, { page: false, search: false, empty: 'لا يوجد' })}</div>
    <div class="card"><h2>${esc(tr('تكليفات الاجتماعات المتأخرة'))}</h2>${tbl([{ t: 'التكليف', h: x => `<span data-nt>${esc(uT(x.title))}</span>` }, { t: 'المسؤول', h: x => esc(x.owner || '') }, { t: 'المحضر', h: x => `<span class="num">${esc(x.mtg || '')}</span>` }, { t: 'الموعد', h: x => `<span class="num bad">${esc(x.due)}</span>` }], r.late_acts, { page: false, search: false, empty: 'لا يوجد' })}</div></div>`;
  $('#mon', page).onchange = e => { location.hash = '#/mgroffice?n=' + e.target.value; };
  $('#mox', page).onclick = () => exportMenu($('#mor', page), 'manager-office', tr('لوحة مكتب المدير'));
};

/* ----- 6. the services settings: the team, the visitor rules ----- */
VIEWS['#/admset'] = async page => {
  if (!has('owner', 'admin', 'hr')) { page.innerHTML = `<div class="err">${esc(tr('غير مصرح'))}</div>`; return; }
  const [team, st] = await Promise.all([db.rpc('adm_team_list', { p_company: S.cid }).catch(() => []), db.get('adm_settings', { company_id: 'eq.' + S.cid }).catch(() => [])]), s = st[0] || {}, own = has('owner', 'admin');
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('إعدادات الخدمات الإدارية'))}</h1><div class="muted small">${esc(tr('فريق الخدمات الإدارية (الاستقبال والسكرتارية والخدمات) يدير الزوار والبريد والقاعات والمراسلات وبلاغات الأمن وطلبات الخدمات، دون أي صلاحية على بيانات الموارد البشرية.'))}</div></div></div>
    <div class="card"><h2>${esc(tr('فريق الخدمات الإدارية'))}</h2>${own ? '' : `<p class="small muted">${esc(tr('يعيّن الفريق المالك أو مدير النظام.'))}</p>`}
      <div style="max-height:320px;overflow:auto">${team.filter(m => !['owner', 'admin', 'hr'].includes(m.role)).map(m => `<label class="row small" style="gap:6px"><input type="checkbox" data-tm="${m.user}" style="width:auto"${m.on ? ' checked' : ''}${own ? '' : ' disabled'}> ${esc(uN(m.name) || '')}</label>`).join('') || `<p class="small muted">${esc(tr('لا يوجد مستخدمون آخرون'))}</p>`}</div></div>
    <form class="card" id="asf"><h2>${esc(tr('الزوار'))}</h2><div class="fg">${field('تعليمات السلامة والسرية التي يقرّ بها الزائر', `<textarea name="terms" rows="6" maxlength="4000">${esc(s.visitor_terms || '')}</textarea>`, 'wide')}
      ${field('المكان في رسالة الدعوة', inp('place', s.visitor_place || '', 'maxlength="300"'))}${field('رابط الموقع على الخريطة', inp('map', s.visitor_map || '', 'maxlength="500" dir="ltr" placeholder="https://"'))}
      ${field('مدة الموعد مع المدير بالدقائق', `<input type="number" name="am" min="10" max="240" value="${s.appt_minutes || 30}">`)}
      <label class="row small" style="gap:6px"><input type="checkbox" name="ra" style="width:auto"${s.require_ack ? ' checked' : ''}> ${esc(tr('لا يدخل الزائر قبل توقيع الإقرار'))}</label>
      <label class="row small" style="gap:6px"><input type="checkbox" name="cp" style="width:auto"${s.contractor_permit ? ' checked' : ''}> ${esc(tr('لا يدخل عامل المقاول دون تصريح عمل ساري'))}</label></div>
      <p class="small muted">${esc(tr('نص التعليمات من المنشأة نفسها؛ راجعه مع مسؤول السلامة لديك.'))}</p><button class="btn pri">${esc(tr('حفظ'))}</button></form>`;
  $$('[data-tm]', page).forEach(c => c.onchange = async () => { try { await db.rpc('adm_team_set', { p_company: S.cid, p_user: c.dataset.tm, p_on: c.checked }); toast(tr('تم الحفظ')); } catch (e) { c.checked = !c.checked; toast(e.message); } });
  $('#asf', page).onsubmit = e => { e.preventDefault(); const f = formData(e.target); busy($('button', e.target), async () => { try { await db.rpc('adm_settings_set', { p_company: S.cid, p: { terms: f.terms, place: f.place, map: f.map, appt_minutes: f.am, require_ack: !!f.ra, contractor_permit: !!f.cp } }); toast(tr('تم الحفظ')); } catch (er) { toast(er.message); } }); };
};
