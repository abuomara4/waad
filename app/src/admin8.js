'use strict';
/* ===== 0309: administrative services — the correspondence register and general letters, administrative service requests (a request
   form with a team and a due time), stationery requests issued from stock, physical security incidents, circulars, and the menu group
   «الخدمات الإدارية». Rooms, visitors, documents and vehicles stay in their own files with their additions. ===== */

// 0324: the administrative-services team named by the owner (reception, office staff) is the desk too, with no HR right; its flags come with the bell (adm24_bell)
const adm24 = () => S.adm24 && S.adm24.cid === S.cid ? S.adm24 : {};
const admDesk = () => has('owner', 'admin', 'hr') || can('hr_cdocs') || !!adm24().team;
const CORR_CONF = { normal: 'عادي', confidential: 'سري', secret: 'سري جدا' };
const CORR_ST = { draft: ['مسودة', 'wait'], open: ['مفتوحة', 'info'], issued: ['صادر', 'ok'], closed: ['منتهية', ''], void: ['ملغاة', 'bad'] };
const SEC_K = { theft: 'سرقة', trespass: 'تعدٍّ أو دخول غير مصرح', damage: 'إتلاف', fire: 'حريق', lost: 'مفقودات', violence: 'مشاجرة أو عنف', other: 'أخرى' };
const SEC_ST = { open: ['مفتوح', 'wait'], investigating: ['قيد التحقق', 'info'], closed: ['مغلق', 'ok'] };
const SVJ_ST = { open: ['جديد', 'wait'], doing: ['قيد التنفيذ', 'info'], done: ['تم', 'ok'], cancelled: ['ملغى', 'bad'] };
const admB = (m, s) => { const x = m[s] || [s, '']; return `<span class="badge ${x[1]}">${esc(tr(x[0]))}</span>`; };

// the menu group (core.js navItems calls it): the desk sees the office tools; every employee gets the requests he makes
function admNavEmp(it) { const a = adm24(); if (S.emp) it.push({ h: '#/myservices', t: 'خدماتي الإدارية' });   // 0330: my seat, rides, fines, letters passed to me
  if (!admDesk()) it.push({ h: '#/svcjobs', t: 'طلبات الخدمات الإدارية' }, { h: '#/secinc', t: 'بلاغ أمني' }, { h: '#/circulars', t: 'التعاميم' }); if (!can('stock')) it.push({ h: '#/supplyreq', t: 'طلب قرطاسية وضيافة' });
  // 0324: my mail at reception, a meeting with a manager, my meeting actions, directives to me
  if (!admDesk() && a.mail) it.push({ h: '#/mail', t: 'بريدي في الاستقبال', pill: a.mail });
  if (!(a.office || a.assist)) it.push({ h: '#/agenda', t: 'طلب موعد مع مدير', pill: a.appt_req || undefined }, { h: '#/minutes', t: 'محاضر الاجتماعات', pill: (a.acts || 0) + (a.drafts || 0) || undefined });
  if (a.dirs && !(a.office || a.assist)) it.push({ h: '#/directives', t: 'التوجيهات الموجهة إليّ', pill: a.dirs });
  if (typeof admrNavEmp === 'function') admrNavEmp(it); }   // 0336: exit passes, suggestion box, a head's announcement, the gate for guards
// «زائدة» 2026-12-22: rooms, visitors, the company's papers and its fleet are office services, not settings: one group for everyone who runs them
function admNav(it) {
  // 0338 (f2): «الأسطول» is its own entry (core.js NAV_CYCLES: requests and trips, the vehicles, the monthly report); the papers stay «مستندات المنشأة»
  const docs = { h: '#/companydocs', t: 'مستندات المنشأة' }, cars = { h: '#/vehicles', t: 'سيارات المنشأة' };
  if (!admDesk()) { if (has('finance')) { it.push({ g: 'الخدمات الإدارية' }, docs, { h: '#/fleet', t: 'الحركة والنقل' }, cars, { h: '#/premises', t: 'المباني والمرافق' }, { h: '#/rooms', t: 'حجز القاعات' }, { h: '#/visitors', t: 'سجل الزوار' }); if (typeof admrNav === 'function') admrNav(it); } admNavOffice(it); return; }
  it.push({ g: 'الخدمات الإدارية' }, { h: '#/corr', t: 'المراسلات الصادرة والواردة' }, { h: '#/svcjobs', t: 'طلبات الخدمات الإدارية' }, { h: '#/circulars', t: 'التعاميم' }, { h: '#/rooms', t: 'حجز القاعات' }, { h: '#/visitors', t: 'سجل الزوار' },
    docs, { h: '#/fleet', t: 'الحركة والنقل' }, cars, { h: '#/premises', t: 'المباني والمرافق' }, { h: '#/secinc', t: 'بلاغات الأمن' }, { h: '#/mail', t: 'البريد والطرود' });   // 0330: fleet trips, fines, accidents; buildings, seats, utility bills; 0324: mail
  if (typeof admrNav === 'function') admrNav(it);   // 0336: the gate and security, the monthly fleet report
  if (can('stock')) it.push({ h: '#/supplyreq', t: 'طلبات القرطاسية والضيافة' });
  if (has('owner', 'admin', 'hr')) it.push({ h: '#/admset', t: 'إعدادات الخدمات الإدارية' });
  admNavOffice(it);
}
// 0324: the manager's office — top management and their assistants (the bell tells who assists whom)
function admNavOffice(it) { const a = adm24(), office = a.office || has('owner', 'admin');
  if (!(office || a.assist)) return;
  it.push({ g: 'مكتب المدير' });
  if (office) it.push({ h: '#/mgroffice', t: 'لوحة مكتب المدير' });
  it.push({ h: '#/agenda', t: 'مواعيد المدير', pill: a.appt_req || undefined }, { h: '#/directives', t: 'التوجيهات التنفيذية', pill: (a.dirs || 0) + (a.to_close || 0) || undefined }, { h: '#/minutes', t: 'محاضر الاجتماعات', pill: (a.acts || 0) + (a.drafts || 0) || undefined });
}
// the bell: my visitors arrived, documents I renew, meetings I am invited to, service requests waiting for my team, vehicles without a valid licence
async function admNotifs(add, safe) {
  // 0324: the team / assistant / office flags for the menu, and what waits for me
  const b = await safe(db.rpc('adm24_bell', { p_company: S.cid }));
  if (b && typeof b === 'object') { const was = JSON.stringify(adm24()); S.adm24 = Object.assign({ cid: S.cid }, b); if (JSON.stringify(S.adm24) !== was && typeof drawNav === 'function' && $('#nav')) drawNav();
    if (b.mail) add(b.mail + ' ' + tr('بريد أو طرد لك في الاستقبال'), '#/mail', { hot: 1 });
    if (b.dirs) add(b.dirs + ' ' + tr('توجيهات موجهة إليك') + (b.dirs_late ? ' · ' + b.dirs_late + ' ' + tr('متأخرة') : ''), '#/directives', b.dirs_late ? { hot: 1 } : undefined);
    if (b.to_close) add(b.to_close + ' ' + tr('توجيهات أُفيد بإنجازها تنتظر إغلاقك'), '#/directives?t=out');
    if (b.appt_req) add(b.appt_req + ' ' + tr('طلبات مواعيد مع المدير تنتظر الرد'), '#/agenda', { hot: 1 });
    if (b.acts) add(b.acts + ' ' + tr('تكليفات من محاضر الاجتماعات'), '#/minutes');
    if (b.drafts) add(b.drafts + ' ' + tr('محاضر اجتماعات تنتظر اعتمادك'), '#/minutes'); }
  const [vi, cd, sq, fa] = await Promise.all([safe(db.rpc('my_visitors_in', { p_company: S.cid })), safe(db.rpc('cdoc_mine', { p_company: S.cid })),
    safe(db.rpc('svc_queue', { p_company: S.cid })), admDesk() ? safe(db.rpc('fleet_alerts', { p_company: S.cid })) : null]);
  (vi || []).forEach(v => add(tr('وصل زائرك') + ': ' + v.name + (v.org ? ' · ' + v.org : ''), '#/visitors', { hot: 1 }));
  if ((cd || []).length) add((cd || []).length + ' ' + tr('مستندات للمنشأة أنت مسؤول عن تجديدها تنتهي خلال 60 يوما'), '#/companydocs');
  const mine = (sq || []).filter(j => j.team && ['open', 'doing'].includes(j.status)); if (mine.length) add(mine.length + ' ' + tr('طلبات خدمات إدارية لفريقك'), '#/svcjobs', mine.some(j => j.late) ? { hot: 1 } : undefined);
  if ((fa || []).length) add((fa || []).length + ' ' + tr('سيارات سائقها بلا رخصة سارية أو تنتهي رخصته خلال 30 يوما'), '#/vehicles', { hot: 1 });
  if (S.emp) { const h = await safe(db.get('vehicle_handovers', { employee_id: 'eq.' + S.emp, acked_at: 'is.null', in_at: 'is.null', select: 'id' })); if ((h || []).length) add(tr('سيارة سُلّمت لك بانتظار إقرارك'), '#/myvehicle', { hot: 1 }); }
  const mt = await safe(db.rpc('my_meetings', { p_company: S.cid, p_from: today(), p_to: addDays(today(), 1) })); (mt || []).forEach(x => add(tr('اجتماع') + ': ' + x.title + ' · ' + String(x.starts_at).slice(11, 16) + ' · ' + x.room, '#/rooms?d=' + String(x.starts_at).slice(0, 10)));
  if (admDesk()) { const p = await safe(db.get('room_bookings', { company_id: 'eq.' + S.cid, status: 'eq.pending', select: 'id', limit: 50 })); if ((p || []).length) add((p || []).length + ' ' + tr('حجوزات قاعات بانتظار الاعتماد'), '#/rooms'); }
  if (typeof admrNotifs === 'function') await admrNotifs(add, safe);   // 0336
}

/* ----- 1. the correspondence register ----- */
VIEWS['#/corr'] = async (page, arg, q) => {
  const dir = (q && q.get('d')) || '', late = q && q.get('late') === '1', s = (q && q.get('q')) || '', from = +((q && q.get('o')) || 0);
  const [r, deps, brs, people] = await Promise.all([db.rpc('corr_page', { p_company: S.cid, p_q: s || null, p_dir: dir || null, p_late: late, p_from: from }),
    db.get('departments', { company_id: 'eq.' + S.cid, select: 'id,name,name_en', order: 'name' }).catch(() => []), db.get('branches', { company_id: 'eq.' + S.cid, select: 'id,name', order: 'name' }).catch(() => []),
    db.rpc('chat_people', { p_company: S.cid }).catch(() => [])]);
  const pn = {}; people.forEach(p => pn[p.user_id] = p.name);
  const go = o => '#/corr?' + new URLSearchParams(Object.assign({ d: dir, q: s }, late ? { late: '1' } : {}, o || {})).toString();
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('المراسلات الصادرة والواردة'))}</h1><div class="muted small">${esc(tr('سجل واحد بأرقام آلية لكل سنة: الوارد يُقيد ويُحال بمهلة رد، والخطاب الصادر يحمل رقم الصادر وتوقيع المفوض داخل وعد. لا يُحذف شيء: الإلغاء بسبب ويبقى الرقم.'))}</div></div>
      <div class="row">${admDesk() ? `<button class="btn" id="crin">+ ${esc(tr('وارد'))}</button><button class="btn pri" id="crout">+ ${esc(tr('خطاب صادر'))}</button>` : ''}${admDesk() ? `<a class="btn" href="#/corrrep">${esc(tr('تقرير الإدارات'))}</a>` : ''}${has('owner') ? `<button class="btn" id="crsg">${esc(tr('المفوضون بالتوقيع'))}</button>` : ''}</div></div>
    <div class="seg" style="margin-bottom:10px">${[['', 'الكل'], ['in', 'الوارد'], ['out', 'الصادر']].map(([k, t]) => `<a class="${dir === k && !late ? 'on' : ''}" href="${go({ d: k, late: '' })}">${esc(tr(t))}</a>`).join('')}<a class="${late ? 'on' : ''}" href="${go({ late: '1' })}">${esc(tr('متأخرة الرد'))} <span class="badge ${+r.late ? 'bad' : ''} num">${+r.late}</span></a></div>
    <form id="crq" class="row" style="gap:6px;margin-bottom:10px"><input name="q" value="${esc(s)}" placeholder="${esc(tr('رقم أو جهة أو موضوع'))}" aria-label="${esc(tr('بحث'))}" style="max-width:320px"><button class="btn">${esc(tr('بحث'))}</button></form>
    <div class="card" id="crl">${tbl([{ t: 'الرقم', h: x => `<span class="num">${esc(x.no || '—')}</span>` }, { t: 'التاريخ', h: x => fdate(x.date) }, { t: 'النوع', h: x => esc(tr(x.direction === 'in' ? 'وارد' : 'صادر')) },
      { t: 'الجهة', h: x => `<span data-nt>${esc(x.party)}</span>` }, { t: 'الموضوع', h: x => `<span data-nt>${esc(x.subject)}</span>${x.conf !== 'normal' ? ` <span class="badge bad">${esc(tr(CORR_CONF[x.conf]))}</span>` : ''}` },
      { t: 'المحال إليه', h: x => esc(pn[x.assignee] || '') }, { t: 'الرد قبل', h: x => x.reply_due ? `<span class="${x.status === 'open' && x.reply_due < today() ? 'bad' : ''}">${fdate(x.reply_due)}</span>` : '' }, { t: 'الحالة', h: x => admB(CORR_ST, x.status) }],
      r.rows, { onRow: true, empty: 'لا توجد معاملات', page: false })}
      <div class="row small muted" style="justify-content:space-between;margin-top:8px"><span class="num">${from + 1}–${from + r.rows.length} / ${r.total}</span><span class="row" style="gap:6px">${from > 0 ? `<a class="btn sm" href="${go({ o: Math.max(0, from - 100) })}">${esc(tr('السابق'))}</a>` : ''}${from + 100 < r.total ? `<a class="btn sm" href="${go({ o: from + 100 })}">${esc(tr('التالي'))}</a>` : ''}<button type="button" class="btn sm" id="crx">${esc(tr('تصدير'))}</button></span></div></div>`;
  $('#crq', page).onsubmit = e => { e.preventDefault(); location.hash = go({ q: formData(e.target).q, o: 0 }); };
  $('#crx', page).onclick = () => exportMenu($('#crl', page), 'corr-register', tr('سجل المراسلات'));
  const picks = { deps, brs, people };
  if ($('#crin', page)) $('#crin', page).onclick = () => corrForm(null, 'in', picks, r.rows);
  if ($('#crout', page)) $('#crout', page).onclick = () => corrForm(null, 'out', picks, r.rows);
  if ($('#crsg', page)) $('#crsg', page).onclick = () => { const d = modal(tr('المفوضون بالتوقيع'), `<p class="small muted" style="margin-top:0">${esc(tr('المالك يوقّع دائما. اختر من يوقّع الخطابات الصادرة باسم المنشأة.'))}</p><div class="card" style="max-height:280px;overflow:auto">${people.map(p => `<label class="row small" style="gap:6px"><input type="checkbox" data-sg="${p.user_id}" style="width:auto"${((S.company || {}).corr_signers || []).includes(p.user_id) ? ' checked' : ''}> <span data-nt>${esc(p.name)}</span></label>`).join('')}</div>`,
    { onOk: async () => { const ids = $$('[data-sg]:checked', d).map(x => x.dataset.sg); await db.rpc('corr_signers_set', { p_company: S.cid, p_users: ids }); S.company.corr_signers = ids; toast(tr('تم الحفظ')); } }); };
  bindRows($('#crl', page), r.rows, x => corrOpen(x.id, picks));
};
function corrForm(x, dir, { deps, brs, people }, near) {
  const v = x || { direction: dir, conf: 'normal' }, out = v.direction === 'out';
  const d = modal(out ? tr('خطاب صادر') : tr('معاملة واردة'), `<div class="fg">
    ${field(out ? 'إلى (الجهة)' : 'من (الجهة)', inp('party', v.party, 'required maxlength="200"'), 'wide')}${field('الموضوع', inp('subject', v.subject, 'required maxlength="300"'), 'wide')}
    ${out ? field('نص الخطاب', `<textarea name="body" rows="9" maxlength="20000" required>${esc(v.body || '')}</textarea>`, 'wide') + field('ردا على', `<select name="reply_to"><option value="">—</option>${(near || []).filter(n => n.direction === 'in' && n.status === 'open').map(n => opt(n.id, (n.no || '') + ' · ' + n.subject, v.reply_to)).join('')}</select>`)
      : field('رقم خطابهم', inp('their_no', v.their_no, 'maxlength="60" dir="auto"')) + field('تاريخ خطابهم', inp('their_date', v.their_date, 'type="date"')) + field('تاريخ الورود', inp('date', v.date || today(), 'type="date"'))
        + field('يحال إلى', `<select name="assignee"><option value="">—</option>${people.map(p => opt(p.user_id, p.name, v.assignee)).join('')}</select>`) + field('الرد مطلوب قبل', inp('reply_due', v.reply_due, 'type="date"'))}
    ${field('الإدارة', `<select name="department"><option value="">—</option>${deps.map(p => opt(p.id, (LANG === 'en' && p.name_en) || p.name, v.department_id)).join('')}</select>`)}
    ${field('الفرع', `<select name="branch"><option value="">${esc(tr('المنشأة كلها'))}</option>${brs.map(p => opt(p.id, p.name, v.branch_id)).join('')}</select>`)}
    ${field('درجة السرية', `<select name="conf">${Object.entries(CORR_CONF).map(([k, t]) => opt(k, tr(t), v.conf)).join('')}</select>`)}
    <div class="wide"><b class="small">${esc(tr('يطّلع على المعاملة السرية أيضا'))}</b><div class="card" style="max-height:150px;overflow:auto;margin:4px 0 0">${people.map(p => `<label class="row small" style="gap:6px"><input type="checkbox" data-rd="${p.user_id}" style="width:auto"${(v.readers || []).includes(p.user_id) ? ' checked' : ''}> <span data-nt>${esc(p.name)}</span></label>`).join('')}</div></div>
    ${x ? '' : `<div class="wide"><label for="crf1">${esc(tr('المسح الضوئي أو صورة الخطاب (حتى 5 ميجابايت)'))}</label><input type="file" id="crf1" accept="image/*,application/pdf" capture="environment"></div>`}</div>`, {
    wide: true, ok: out ? 'حفظ المسودة' : 'قيد', onOk: async (f, dd) => {
      const p = Object.assign({ direction: v.direction, readers: $$('[data-rd]:checked', dd).map(c => c.dataset.rd) }, f); if (x) p.id = x.id;
      const id = await db.rpc('corr_save', { p_company: S.cid, p });
      const fl = $('#crf1', dd) && $('#crf1', dd).files[0]; if (fl) { if (fl.size > 5 * 1048576) throw new Error(tr('حجم الملف أكبر من 5 ميجابايت')); await db.rpc('corr_file_add', { p_item: id, p_name: fl.name.slice(0, 150), p_mime: fl.type, p_data: await blobB64(fl) }); }
      toast(tr('تم الحفظ')); route(); } });
  return d;
}
async function corrOpen(id, picks) {
  const [[x], files] = await Promise.all([db.get('corr_items', { id: 'eq.' + id }), db.get('corr_files', { item_id: 'eq.' + id, select: 'id,file_name,size,created_at', order: 'created_at' })]);
  if (!x) return;
  const pn = {}; (picks.people || []).forEach(p => pn[p.user_id] = p.name);
  const d = modal((x.no || tr('مسودة')) + ' · ' + x.subject, `<p class="small muted" style="margin-top:0">${esc(tr(x.direction === 'in' ? 'وارد من' : 'صادر إلى'))} <b data-nt>${esc(x.party)}</b> · ${fdate(x.date)} <span class="num">(${esc(hijriNum(x.date))})</span> · ${admB(CORR_ST, x.status)} ${x.conf !== 'normal' ? `<span class="badge bad">${esc(tr(CORR_CONF[x.conf]))}</span>` : ''}</p>
    ${x.their_no ? `<p class="small">${esc(tr('رقم خطابهم'))}: <span class="num">${esc(x.their_no)}</span>${x.their_date ? ' · ' + fdate(x.their_date) : ''}</p>` : ''}${x.assignee ? `<p class="small">${esc(tr('المحال إليه'))}: ${esc(pn[x.assignee] || '')}${x.reply_due ? ' · ' + esc(tr('الرد قبل')) + ' ' + fdate(x.reply_due) : ''}</p>` : ''}
    ${x.body ? `<div class="card" style="white-space:pre-wrap" data-nt>${esc(x.body)}</div>` : ''}${x.signed_name ? `<p class="small">${esc(tr('التوقيع'))}: <b data-nt>${esc(x.signed_name)}</b> · ${esc(new Date(x.signed_at).toLocaleString())} <span class="muted">${esc(tr('(توقيع داخل وعد، وليس توقيعا رقميا معتمدا)'))}</span></p>` : ''}
    ${x.void_reason ? `<p class="small bad">${esc(tr('سبب الإلغاء'))}: ${esc(x.void_reason)}</p>` : ''}
    <h3>${esc(tr('المرفقات'))}</h3>${files.length ? files.map(f => `<div class="small"><a href="#" data-cf="${f.id}">${esc(f.file_name)}</a> <span class="muted num">${Math.ceil(f.size / 1024)} KB</span></div>`).join('') : `<p class="small muted">${esc(tr('لا مرفقات'))}</p>`}
    ${x.status !== 'void' && admDesk() ? `<div class="row" style="gap:6px;margin-top:6px"><input type="file" id="crf2" accept="image/*,application/pdf" capture="environment" aria-label="${esc(tr('إرفاق مسح ضوئي'))}"><button type="button" class="btn sm" id="crfa">${esc(tr('إرفاق'))}</button></div>` : ''}
    <div class="row" style="gap:6px;flex-wrap:wrap;margin-top:12px">${x.direction === 'out' ? `<button type="button" class="btn" id="crpr">${esc(tr('طباعة الخطاب'))}</button>` : ''}
      ${x.status === 'draft' ? `<button type="button" class="btn" id="cred">${esc(tr('تعديل'))}</button><button type="button" class="btn pri" id="crsi">${esc(tr('توقيع وإصدار'))}</button>` : ''}
      ${x.status === 'open' ? `<button type="button" class="btn" id="cred">${esc(tr('تعديل'))}</button><button type="button" class="btn" id="crcl">${esc(tr('إنهاء المعاملة'))}</button>` : ''}
      ${x.status !== 'void' && admDesk() ? `<button type="button" class="btn danger" id="crvo">${esc(tr('إلغاء'))}</button>` : ''}</div>`, { wide: true });
  $$('[data-cf]', d).forEach(a => a.onclick = e => { e.preventDefault(); openAttachment(a.dataset.cf, 'corr_files'); });
  if (typeof corrRefsHook === 'function') corrRefsHook(x, picks, d).catch(() => {});   // 0330: the referral chain and «إحالة»
  const act = (sel, fn) => { const b = $(sel, d); if (b) b.onclick = () => fn().catch(e => toast(e.message)); };
  act('#crfa', async () => { const fl = $('#crf2', d).files[0]; if (!fl) return; if (fl.size > 5 * 1048576) throw new Error(tr('حجم الملف أكبر من 5 ميجابايت')); await db.rpc('corr_file_add', { p_item: x.id, p_name: fl.name.slice(0, 150), p_mime: fl.type, p_data: await blobB64(fl) }); toast(tr('أُرفق')); corrOpen(x.id, picks); });
  act('#cred', async () => { corrForm(x, x.direction, picks, []); });
  act('#crcl', async () => { await db.rpc('corr_step', { p_id: x.id, p_to: 'closed', p_note: null }); d.close(); route(); });
  act('#crvo', async () => { modal(tr('إلغاء المعاملة'), field('السبب', inp('n', '', 'required maxlength="300"'), 'wide'), { ok: 'إلغاء', onOk: async f => { await db.rpc('corr_step', { p_id: x.id, p_to: 'void', p_note: f.n }); route(); } }); });
  act('#crsi', async () => { modal(tr('توقيع وإصدار'), `<p class="small">${esc(tr('يأخذ الخطاب رقم الصادر التالي وتاريخ اليوم، ولا يتغير بعدها.'))}</p>` + field('اسمك الكامل', inp('n', '', 'required maxlength="120"'), 'wide'),
    { ok: 'إصدار', onOk: async f => { const no = await db.rpc('corr_issue', { p_id: x.id, p_name: f.n }); toast(tr('صدر برقم') + ' ' + no); route(); } }); });
  act('#crpr', async () => corrPrint(x));
}
// the letter on the company's letterhead: number and both dates, the addressee, the text and the signature block
function corrPrint(x) {
  const doc = document.createElement('div'); doc.className = 'pdoc'; doc.setAttribute('data-nt', ''); doc.dir = 'rtl';
  doc.innerHTML = printHead('') + `<div style="display:flex;justify-content:space-between;margin:6mm 0;font-size:10.5pt"><div>الرقم: <b class="num">${esc(x.no || 'مسودة')}</b></div><div>التاريخ: <span class="num">${esc(hijriOf(x.date))}</span> الموافق <span class="num">${esc(gregOf(x.date))}</span></div></div>
    <p style="font-size:12pt"><b>السادة / ${esc(x.party)}</b> المحترمين</p><p>السلام عليكم ورحمة الله وبركاته، وبعد:</p><p><b>الموضوع: ${esc(x.subject)}</b></p>
    <div style="white-space:pre-wrap;line-height:1.9;font-size:11.5pt;min-height:60mm">${esc(x.body || '')}</div>
    <div style="margin-top:12mm;text-align:left;margin-inline-start:auto;width:70mm">${x.signed_name ? `<div><b>${esc(x.signed_name)}</b></div>${x.signed_title ? `<div>${esc(x.signed_title)}</div>` : ''}<div style="font-size:8.5pt;color:#555">وُقّع داخل وعد في <span class="num">${esc(String(x.signed_at || '').slice(0, 16).replace('T', ' '))}</span></div>` : '<div style="color:#b91c1c">مسودة غير موقعة</div>'}</div>${x.status === 'issued' && typeof verifyQr === 'function' ? `<div style="margin-top:8mm">${verifyQr(x.verify_token)}</div>` : ''}`;
  printWith(doc, '@page{size:' + (printPrefs().paper || 'A4') + ' portrait;margin:14mm}');
}

/* ----- 2. administrative service requests: the team's queue ----- */
VIEWS['#/svcjobs'] = async (page, arg, q) => {
  const all = q && q.get('all') === '1', rows = await db.rpc('svc_queue', { p_company: S.cid, p_all: all });
  const mine = rows.filter(j => j.mine), team = rows.filter(j => j.team || (admDesk() && !j.mine));
  const cols = [{ t: 'الطلب', h: j => `<b>${esc(j.title)}</b><div class="small muted">${esc(Object.values(j.answers || {}).join(' · ').slice(0, 140))}</div>` }, { t: 'صاحب الطلب', h: j => esc(j.who || '') },
    { t: 'المهلة', h: j => j.due_at ? `<span class="${j.late ? 'bad' : ''} num">${esc(String(j.due_at).slice(0, 16).replace('T', ' '))}</span>` : '—' }, { t: 'المنفذ', h: j => esc(j.taken || '') }, { t: 'الحالة', h: j => admB(SVJ_ST, j.status) + (j.late ? ` <span class="badge bad">${esc(tr('متأخر'))}</span>` : '') }];
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('طلبات الخدمات الإدارية'))}</h1><div class="muted small">${esc(tr('صيانة المكتب والنظافة والضيافة ونقل الأثاث وبطاقات الدخول: يقدمها الموظف من «طلباتي»، وبعد اعتمادها تصل لفريق التنفيذ بمهلة، ويغلقها المنفذ بما تم.'))}</div></div>
      <div class="row"><a class="btn pri" href="#/requests">${esc(tr('طلب جديد'))}</a>${has('owner', 'admin', 'hr') ? `<a class="btn" href="#/reqforms">${esc(tr('نماذج الطلبات وفرق التنفيذ'))}</a>` : ''}<a class="btn" href="#/svcjobs${all ? '' : '?all=1'}">${esc(tr(all ? 'المفتوحة وآخر 30 يوما' : 'كل الطلبات'))}</a></div></div>
    ${team.length || admDesk() ? `<div class="card" id="svt"><h2>${esc(tr('لفريقي'))}</h2>${tbl(cols, team, { onRow: true, empty: 'لا توجد طلبات' })}</div>` : ''}
    <div class="card" id="svm"><h2>${esc(tr('طلباتي'))}</h2>${tbl(cols.concat([{ t: 'ما تم', h: j => esc(j.note || '') }]), mine, { empty: 'لم تقدم طلب خدمة بعد' })}</div>`;
  if ($('#svt', page)) bindRows($('#svt', page), team, j => { if (!['open', 'doing'].includes(j.status)) return;
    const d = modal(j.title, `<p class="small">${Object.entries(j.answers || {}).map(([k, v]) => esc(v)).join('<br>')}</p><p class="small muted">${esc(j.who || '')} ${j.emp_no ? '· ' + esc(j.emp_no) : ''}</p>${field('ما تم', `<textarea name="n" rows="3" maxlength="1000"></textarea>`, 'wide')}`, { ok: 'تم التنفيذ', onOk: async f => { await db.rpc('svc_step', { p_id: j.id, p_to: 'done', p_note: f.n }); toast(tr('تم الحفظ')); route(); } });
    if (j.status === 'open') { const b = document.createElement('button'); b.type = 'button'; b.className = 'btn'; b.textContent = tr('استلمته'); b.onclick = async () => { try { await db.rpc('svc_step', { p_id: j.id, p_to: 'doing', p_note: null }); d.close(); route(); } catch (e) { toast(e.message); } }; $('.df', d).prepend(b); } });
};

/* ----- 3. stationery and hospitality requests ----- */
VIEWS['#/supplyreq'] = async page => {
  const store = can('stock');
  const [cat, reqs, lines, whs, em] = await Promise.all([db.rpc('supply_catalog', { p_company: S.cid }).catch(() => []), db.get('supply_reqs', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 300 }).catch(() => []),
    db.get('supply_req_lines', { company_id: 'eq.' + S.cid, select: 'id,req_id,item_id,qty,issued,cost' }).catch(() => []), store ? db.get('warehouses', { company_id: 'eq.' + S.cid, active: 'eq.true', select: 'id,name,code' }).catch(() => []) : [], employeesMap().catch(() => ({}))]);
  const nm = {}; cat.forEach(i => nm[i.id] = (LANG === 'en' && i.name_en) || i.name);
  const ST = { submitted: ['بانتظار الصرف', 'wait'], issued: ['صُرف', 'ok'], rejected: ['مرفوض', 'bad'], cancelled: ['ملغى', ''] };
  const ls = r => lines.filter(l => l.req_id === r.id).map(l => esc(nm[l.item_id] || '—') + ' × <span class="num">' + (+l.qty) + '</span>' + (r.status === 'issued' ? ' (' + (+l.issued) + ')' : '')).join('، ');
  const mineR = reqs.filter(r => r.requester === S.session.user.id), wait = store ? reqs.filter(r => r.status === 'submitted') : [];
  page.innerHTML = `<div class="head"><div><h1>${esc(tr(store ? 'طلبات القرطاسية والضيافة' : 'طلب قرطاسية وضيافة'))}</h1><div class="muted small">${esc(tr('يختار الموظف من الأصناف المتاحة للطلب الداخلي، ويصرفها أمين المستودع بالتكلفة على حساب المستلزمات المكتبية والضيافة.'))}</div></div>
      <div class="row">${cat.length ? `<button class="btn pri" id="srn">${esc(tr('طلب جديد'))}</button>` : ''}${store && can('items') ? `<button class="btn" id="sri">${esc(tr('الأصناف المتاحة للطلب'))}</button>` : ''}</div></div>
    ${!cat.length ? `<div class="note">${esc(tr('لا توجد أصناف متاحة للطلب الداخلي بعد. يحددها أمين المستودع.'))}</div>` : ''}
    ${store ? `<div class="card" id="srw"><h2>${esc(tr('بانتظار الصرف'))}</h2>${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.no)}</span>` }, { t: 'الموظف', h: r => esc((em[r.employee_id] || {}).full_name || '—') }, { t: 'الأصناف', h: ls }, { t: 'ملاحظة', k: 'note' }], wait, { onRow: true, empty: 'لا توجد طلبات' })}</div>` : ''}
    <div class="card"><h2>${esc(tr('طلباتي'))}</h2>${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.no)}</span>` }, { t: 'التاريخ', h: r => fdate(String(r.created_at).slice(0, 10)) }, { t: 'الأصناف', h: ls }, { t: 'الحالة', h: r => admB(ST, r.status) + (r.reason ? ` <span class="small muted">${esc(r.reason)}</span>` : '') }], mineR, { empty: 'لا توجد طلبات' })}</div>`;
  if ($('#srn', page)) $('#srn', page).onclick = () => { const d = modal(tr('طلب قرطاسية وضيافة'), `<div id="srl">${cat.map(i => `<div class="row small" style="gap:6px;margin:4px 0"><input type="number" min="0" step="1" value="0" data-sq="${i.id}" style="width:80px" aria-label="${esc(tr('الكمية'))}"> <span data-nt>${esc((LANG === 'en' && i.name_en) || i.name)}</span> <span class="muted">${esc(i.unit || '')}</span></div>`).join('')}</div>${field('ملاحظة', inp('note', '', 'maxlength="300"'), 'wide')}`,
    { ok: 'إرسال', onOk: async f => { const l = $$('[data-sq]', d).filter(x => +x.value > 0).map(x => ({ item: x.dataset.sq, qty: +x.value })); if (!l.length) throw new Error(tr('اختر صنفا واحدا على الأقل')); await db.rpc('supply_req_submit', { p_company: S.cid, p: { note: f.note, lines: l } }); toast(tr('أُرسل الطلب')); route(); } }); };
  if ($('#sri', page)) $('#sri', page).onclick = async () => { const its = await db.get('items', { company_id: 'eq.' + S.cid, type: 'eq.stock', select: 'id,code,name,internal_use', order: 'code' });
    const d = modal(tr('الأصناف المتاحة للطلب'), `<div class="card" style="max-height:340px;overflow:auto">${its.map(i => `<label class="row small" style="gap:6px"><input type="checkbox" data-iu="${i.id}" style="width:auto"${i.internal_use ? ' checked' : ''}> <span class="num">${esc(i.code)}</span> <span data-nt>${esc(i.name)}</span></label>`).join('')}</div>`,
      { onOk: async () => { for (const c of $$('[data-iu]', d)) { const i = its.find(x => x.id === c.dataset.iu); if (i && !!i.internal_use !== c.checked) await db.upd('items', { id: 'eq.' + i.id }, { internal_use: c.checked }); } toast(tr('تم الحفظ')); route(); } }); };
  if ($('#srw', page)) bindRows($('#srw', page), wait, r => { const my = lines.filter(l => l.req_id === r.id);
    const d = modal(r.no, `<div class="fg">${field('يُصرف من مستودع', `<select name="w">${whs.map(w => opt(w.id, w.code + ' · ' + w.name)).join('')}</select>`)}</div>${my.map(l => `<div class="row small" style="gap:6px;margin:4px 0"><input type="number" min="0" max="${+l.qty}" step="0.001" value="${+l.qty}" data-sl="${l.id}" style="width:90px" aria-label="${esc(tr('الكمية'))}"> <span data-nt>${esc(nm[l.item_id] || '—')}</span> <span class="muted">/ ${+l.qty}</span></div>`).join('')}
      ${field('سبب الرفض (للرفض فقط)', inp('reason', '', 'maxlength="300"'), 'wide')}<p class="small muted">${esc(tr('قيد: من ح/ مستلزمات مكتبية وضيافة مصروفة (5390) إلى ح/ المخزون، بتكلفة الصنف.'))}</p>`,
      { ok: 'صرف', onOk: async f => { await db.rpc('supply_req_decide', { p_id: r.id, p_issue: true, p: { warehouse: f.w, lines: $$('[data-sl]', d).map(x => ({ line: +x.dataset.sl, qty: +x.value })) } }); toast(tr('تم الصرف')); route(); } });
    const b = document.createElement('button'); b.type = 'button'; b.className = 'btn danger'; b.textContent = tr('رفض'); b.onclick = async () => { try { await db.rpc('supply_req_decide', { p_id: r.id, p_issue: false, p: { reason: $('[name=reason]', d).value } }); d.close(); route(); } catch (e) { showErr($('#merr', d), e); } }; $('.df', d).prepend(b); });
};

/* ----- 4. physical security incidents ----- */
VIEWS['#/secinc'] = async page => {
  const [rows, brs] = await Promise.all([db.get('sec_incidents', { company_id: 'eq.' + S.cid, order: 'occurred_at.desc', limit: 500 }), db.get('branches', { company_id: 'eq.' + S.cid, select: 'id,name' }).catch(() => [])]);
  const bn = {}; brs.forEach(b => bn[b.id] = b.name);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr(admDesk() ? 'بلاغات الأمن' : 'بلاغ أمني'))}</h1><div class="muted small">${esc(tr('سرقة أو تعدٍّ أو إتلاف أو حريق في مباني المنشأة: يبلّغ أي موظف، وتتابعه الخدمات الإدارية في فرعه حتى الإغلاق بالإجراء المتخذ.'))}</div></div>
      <div class="row"><button class="btn pri" id="sin">${esc(tr('بلاغ جديد'))}</button>${admDesk() ? `<button class="btn" id="six">${esc(tr('تصدير'))}</button>` : ''}</div></div>
    <div class="card" id="sil">${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.no)}</span>` }, { t: 'الوقت', h: r => `<span class="num">${esc(String(r.occurred_at).slice(0, 16).replace('T', ' '))}</span>` }, { t: 'النوع', h: r => esc(tr(SEC_K[r.kind] || r.kind)) },
      { t: 'الفرع', h: r => esc(bn[r.branch_id] || '') }, { t: 'الوصف', h: r => `<span data-nt>${esc(String(r.description).slice(0, 120))}</span>` }, { t: 'الخسارة', r: 1, h: r => r.loss != null ? money(r.loss) : '' }, { t: 'الحالة', h: r => admB(SEC_ST, r.status) }], rows, { onRow: true, empty: 'لا توجد بلاغات' })}</div>`;
  $('#sin', page).onclick = () => modal(tr('بلاغ أمني'), `<div class="fg">${field('النوع', `<select name="kind">${Object.entries(SEC_K).map(([k, t]) => opt(k, tr(t))).join('')}</select>`)}${field('وقت الحادث', `<input type="datetime-local" name="at" required value="${new Date(Date.now() - new Date().getTimezoneOffset() * 6e4).toISOString().slice(0, 16)}">`)}
      ${field('الفرع', `<select name="branch"><option value="">${esc(tr('فرعي'))}</option>${brs.map(b => opt(b.id, b.name)).join('')}</select>`)}${field('المكان', inp('place', '', 'maxlength="200"'))}
      ${field('ماذا حدث', `<textarea name="description" rows="4" required maxlength="4000"></textarea>`, 'wide')}${field('الأشخاص المعنيون أو الشهود', inp('persons', '', 'maxlength="1000"'), 'wide')}
      ${field('قيمة الخسارة التقديرية', inp('loss', '', 'type="number" min="0" step="0.01"'))}${field('رقم بلاغ الشرطة إن وجد', inp('police_no', '', 'maxlength="60" dir="auto"'))}</div>`,
    { ok: 'إرسال', onOk: async f => { f.at = new Date(f.at).toISOString(); await db.rpc('sec_report', { p_company: S.cid, p: f }); toast(tr('أُرسل البلاغ')); route(); } });
  if ($('#six', page)) $('#six', page).onclick = () => exportMenu($('#sil', page), 'security-incidents', tr('بلاغات الأمن'));
  bindRows($('#sil', page), rows, r => { if (!admDesk() || r.status === 'closed') { modal(r.no, `<p data-nt style="white-space:pre-wrap">${esc(r.description)}</p>${r.action ? `<p class="small"><b>${esc(tr('الإجراء'))}:</b> ${esc(r.action)}</p>` : ''}`, {}); return; }
    modal(r.no + ' · ' + tr(SEC_K[r.kind] || r.kind), `<p data-nt style="white-space:pre-wrap">${esc(r.description)}</p>${r.persons ? `<p class="small" data-nt>${esc(r.persons)}</p>` : ''}<div class="fg">${field('الحالة', `<select name="status">${Object.entries(SEC_ST).map(([k, [t]]) => opt(k, tr(t), r.status)).join('')}</select>`)}
      ${field('رقم بلاغ الشرطة', inp('police_no', r.police_no || '', 'maxlength="60" dir="auto"'))}${field('قيمة الخسارة', inp('loss', r.loss ?? '', 'type="number" min="0" step="0.01"'))}${field('الإجراء المتخذ', `<textarea name="action" rows="3" maxlength="2000">${esc(r.action || '')}</textarea>`, 'wide')}</div>`,
      { onOk: async f => { await db.rpc('sec_step', { p_id: r.id, p: f }); toast(tr('تم الحفظ')); route(); } }); });
};

/* ----- 5. circulars: the archive (kind = circular), searchable, with my acknowledgement ----- */
VIEWS['#/circulars'] = async (page, arg, q) => {
  const s = ((q && q.get('q')) || '').trim();
  const [rows, reads] = await Promise.all([db.get('company_announcements', { company_id: 'eq.' + S.cid, kind: 'eq.circular', order: 'created_at.desc', limit: 1000 }), db.get('announcement_reads', { user_id: 'eq.' + S.session.user.id, select: 'announcement_id,acked_at' }).catch(() => [])]);
  const rs = s ? rows.filter(r => (r.no + ' ' + r.title + ' ' + r.body).includes(s)) : rows, ack = id => (reads.find(x => x.announcement_id === id) || {}).acked_at;
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('التعاميم'))}</h1><div class="muted small">${esc(tr('كل تعميم برقم وتاريخ سريان وإقرار بالاطلاع، ويبقى في الأرشيف بنصوصه السابقة.'))}</div></div>${has('owner', 'admin', 'hr') || can('hr_ann') || (S.company && (S.company.exec_members || []).includes(S.emp)) ? `<a class="btn pri" href="#/announcements?new=circular">${esc(tr('تعميم جديد'))}</a>` : ''}</div>
    <form id="ciq" class="row" style="gap:6px;margin-bottom:10px"><input name="q" value="${esc(s)}" placeholder="${esc(tr('رقم أو كلمة'))}" aria-label="${esc(tr('بحث'))}" style="max-width:300px"><button class="btn">${esc(tr('بحث'))}</button></form>
    <div class="card" id="cil">${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.no || '')}</span>` }, { t: 'التعميم', h: r => `<b data-nt>${esc(r.title)}</b>${r.archived_at ? ` <span class="badge">${esc(tr('موقوف'))}</span>` : ''}` }, { t: 'يسري من', h: r => fdate(r.effective_on) },
      { t: 'إقراري', h: r => ack(r.id) ? `<span class="badge ok">${esc(tr('أقررت'))}</span>` : r.archived_at ? '' : `<button type="button" class="btn sm" data-ack="${r.id}">${esc(tr('أقر بالاطلاع'))}</button>` }], rs, { onRow: true, empty: 'لا توجد تعاميم' })}</div>`;
  $('#ciq', page).onsubmit = e => { e.preventDefault(); location.hash = '#/circulars?q=' + encodeURIComponent(formData(e.target).q); };
  $$('[data-ack]', page).forEach(b => b.onclick = async e => { e.stopPropagation(); try { await db.rpc('ann_ack', { p_id: b.dataset.ack, p_ack: true }); toast(tr('تم الإقرار')); route(); } catch (x) { toast(x.message); } });
  bindRows($('#cil', page), rs, r => annShow(r));
};
async function annShow(a) {
  const files = await db.get('announcement_files', { announcement_id: 'eq.' + a.id, select: 'id,file_name,size' }).catch(() => []);
  const d = modal((a.no ? a.no + ' · ' : '') + a.title, `${a.effective_on ? `<p class="small muted" style="margin-top:0">${esc(tr('يسري من'))} ${fdate(a.effective_on)}${a.version > 1 ? ' · ' + esc(tr('الإصدار')) + ' <span class="num">' + a.version + '</span>' : ''}</p>` : ''}<div data-nt style="white-space:pre-wrap">${esc(a.body)}</div>
    ${files.length ? `<h3>${esc(tr('المرفقات'))}</h3>` + files.map(f => `<div class="small"><a href="#" data-af="${f.id}">${esc(f.file_name)}</a></div>`).join('') : ''}<div class="row" style="margin-top:12px"><button type="button" class="btn" id="anp">${esc(tr('طباعة'))}</button></div>`, {});
  $$('[data-af]', d).forEach(x => x.onclick = e => { e.preventDefault(); openAttachment(x.dataset.af, 'announcement_files'); });
  $('#anp', d).onclick = () => { const n = document.createElement('div'); n.innerHTML = `<h2 data-nt>${esc((a.no ? a.no + ' — ' : '') + a.title)}</h2>${a.effective_on ? `<p>${esc(tr('يسري من'))} ${fdate(a.effective_on)}</p>` : ''}<div data-nt style="white-space:pre-wrap">${esc(a.body)}</div>`; printBlock(n, tr(a.kind === 'circular' ? 'تعميم' : 'إعلان')); };
}

/* ----- 6. service contracts: agreed service levels and periodic reviews of the provider (from the contract's screen) ----- */
const AG_CRIT = { quality: 'جودة العمل', time: 'الالتزام بالمواعيد', staff: 'كفاءة العمالة وانضباطها', response: 'سرعة الاستجابة للبلاغات', safety: 'السلامة والنظافة' };
const AG_DEC = { continue: 'الاستمرار', warn: 'إنذار المورد', penalty: 'تطبيق غرامة العقد', end: 'عدم التجديد أو الإنهاء' };
async function agSla(a) {
  const [slas, revs] = await Promise.all([db.get('agreement_slas', { agreement_id: 'eq.' + a.id, order: 'sort' }), db.get('agreement_reviews', { agreement_id: 'eq.' + a.id, order: 'period_to.desc' })]);
  const d = modal(tr('مستوى الخدمة وتقييم المورد') + ' · ' + a.title, `<h3 style="margin-top:0">${esc(tr('مستويات الخدمة المتفق عليها'))}</h3><div id="sll"></div><button type="button" class="btn sm" id="slaadd">+ ${esc(tr('مستوى'))}</button> <button type="button" class="btn sm pri" id="slas">${esc(tr('حفظ المستويات'))}</button>
    <h3>${esc(tr('التقييمات الدورية'))}</h3><div id="slr">${tbl([{ t: 'الفترة', h: r => fdate(r.period_from) + ' – ' + fdate(r.period_to) }, { t: 'الدرجة من 5', r: 1, h: r => `<span class="num ${r.score < 3 ? 'bad' : ''}">${(+r.score).toFixed(2)}</span>` }, { t: 'المستويات المحققة', h: r => { const v = Object.values(r.sla_met || {}); return v.length ? `<span class="num">${v.filter(Boolean).length}/${v.length}</span>` : '—'; } }, { t: 'القرار', h: r => esc(tr(AG_DEC[r.decision])) }, { t: 'المقيّم', h: r => esc(r.by_name || '') }], revs, { empty: 'لم يُقيَّم المورد بعد', page: false, search: false })}</div>
    <div class="row" style="gap:6px;margin-top:6px"><button type="button" class="btn sm pri" id="slrn">${esc(tr('تقييم جديد'))}</button><button type="button" class="btn sm" id="slrx">${esc(tr('تصدير'))}</button></div>`, { wide: true });
  const rows = slas.map(s => ({ id: s.id, metric: s.metric, target: s.target, penalty: s.penalty || '' }));
  const draw = () => { $('#sll', d).innerHTML = rows.map((r, i) => `<div class="fg card" style="padding:6px;margin:4px 0">${field('المعيار', `<input data-sm="${i}" value="${esc(r.metric)}" maxlength="150">`)}${field('المستهدف', `<input data-st="${i}" value="${esc(r.target)}" maxlength="100">`)}${field('الغرامة في العقد', `<input data-sp="${i}" value="${esc(r.penalty)}" maxlength="300">`)}</div>`).join('') || `<p class="small muted">${esc(tr('مثل: زمن الاستجابة للبلاغ 4 ساعات، أو تنظيف دورات المياه 3 مرات يوميا.'))}</p>`;
    $$('[data-sm]', d).forEach(x => x.oninput = () => rows[+x.dataset.sm].metric = x.value); $$('[data-st]', d).forEach(x => x.oninput = () => rows[+x.dataset.st].target = x.value); $$('[data-sp]', d).forEach(x => x.oninput = () => rows[+x.dataset.sp].penalty = x.value); };
  draw();
  $('#slaadd', d).onclick = () => { rows.push({ metric: '', target: '', penalty: '' }); draw(); };
  $('#slas', d).onclick = async () => { try { await db.rpc('agreement_sla_set', { p_agreement: a.id, p_rows: rows.filter(r => r.metric.trim()) }); toast(tr('تم الحفظ')); agSla(a); } catch (e) { toast(e.message); } };
  $('#slrx', d).onclick = () => exportMenu($('#slr', d), 'provider-reviews', tr('تقييم المورد') + ' · ' + a.title);
  $('#slrn', d).onclick = () => { modal(tr('تقييم المورد'), `<div class="fg">${field('من', `<input type="date" name="from" required value="${addDays(today(), -90)}">`)}${field('إلى', `<input type="date" name="to" required value="${addDays(today(), -1)}" max="${addDays(today(), -1)}">`)}
      ${Object.entries(AG_CRIT).map(([k, t]) => field(t, `<select name="c_${k}"><option value="">—</option>${[5, 4, 3, 2, 1].map(n => opt(String(n), String(n))).join('')}</select>`)).join('')}
      ${slas.length ? `<div class="wide"><b class="small">${esc(tr('ما تحقق من مستويات الخدمة'))}</b>${slas.map(s => `<label class="row small" style="gap:6px"><input type="checkbox" data-sx="${s.id}" style="width:auto" checked> <span data-nt>${esc(s.metric)} · ${esc(s.target)}</span></label>`).join('')}</div>` : ''}
      ${field('القرار', `<select name="decision">${Object.entries(AG_DEC).map(([k, t]) => opt(k, tr(t))).join('')}</select>`)}${field('ملاحظات', `<textarea name="notes" rows="2" maxlength="2000"></textarea>`, 'wide')}</div>`,
    { onOk: async (f, dd) => { const sc = {}; Object.keys(AG_CRIT).forEach(k => { if (f['c_' + k]) sc[k] = +f['c_' + k]; }); const sm = {}; $$('[data-sx]', dd).forEach(x => sm[x.dataset.sx] = x.checked);
      await db.rpc('agreement_review_add', { p_agreement: a.id, p: { from: f.from, to: f.to, scores: sc, sla_met: sm, decision: f.decision, notes: f.notes } }); toast(tr('تم الحفظ')); setTimeout(() => agSla(a), 30); } }); };
}

/* ----- 7. my vehicle: the handover record waiting for my acknowledgement ----- */
VIEWS['#/myvehicle'] = async page => {
  const hs = await db.get('vehicle_handovers', { employee_id: 'eq.' + S.emp, order: 'out_at.desc' }).catch(() => []);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('السيارة المسلّمة لي'))}</h1><div class="muted small">${esc(tr('محضر تسليم السيارة كعهدة: راجع القراءة والحالة ثم أقر بالاستلام.'))}</div></div></div>
    ${tbl([{ t: 'التسليم', h: h => `<span class="num">${esc(String(h.out_at).slice(0, 16).replace('T', ' '))}</span>` }, { t: 'العداد', r: 1, h: h => h.out_km != null ? `<span class="num">${h.out_km}</span>` : '—' }, { t: 'الحالة', h: h => esc(h.out_note || '') },
      { t: '', h: h => h.in_at ? `<span class="badge">${esc(tr('أُعيدت'))}</span>` : h.acked_at ? `<span class="badge ok">${esc(tr('أقررت'))}</span>` : `<button type="button" class="btn sm pri" data-vak="${h.id}">${esc(tr('أقر بالاستلام'))}</button>` }], hs, { empty: 'لا توجد سيارة مسلّمة لك' })}`;
  $$('[data-vak]', page).forEach(b => b.onclick = async () => { try { await db.rpc('vehicle_ack', { p_handover: b.dataset.vak }); toast(tr('تم الإقرار')); route(); } catch (e) { toast(e.message); } });
};
