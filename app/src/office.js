/* ===== office and system batch (0165): meeting rooms, visitor log, data retention, field-level change history ===== */

/* ----- 19. meeting rooms ----- */
VIEWS['#/rooms'] = async (page, arg, q) => {
  const day = (q && q.get('d')) || today(), mgr = has('owner', 'admin', 'hr') || can('hr_cdocs') || !!(S.adm24 && S.adm24.cid === S.cid && S.adm24.team);   // 0324: the services team
  const [rooms, bks0, em, priv, pend, brs] = await Promise.all([db.get('rooms', { company_id: 'eq.' + S.cid, order: 'name' }), db.get('room_bookings', { company_id: 'eq.' + S.cid, status: 'in.(booked,pending)', starts_at: 'gte.' + day + 'T00:00:00+03:00', order: 'starts_at', limit: 300 }), employeesMap(),
    db.get('room_booking_private', { company_id: 'eq.' + S.cid }).catch(() => []), mgr ? db.get('room_bookings', { company_id: 'eq.' + S.cid, status: 'eq.pending', order: 'starts_at', limit: 200 }).catch(() => []) : [], mgr ? db.get('branches', { company_id: 'eq.' + S.cid, select: 'id,name' }).catch(() => []) : []]);
  const pt = {}; priv.forEach(x => pt[x.booking_id] = x.title);   // 0309: the real title of a private meeting, for the people in it
  bks0.forEach(b => { if (pt[b.id]) b.title = '🔒 ' + pt[b.id]; else if (b.is_private) b.title = '🔒 ' + tr('اجتماع خاص'); });
  const bks = bks0.filter(b => saT(b.starts_at).slice(0, 10) === day);
  const live = rooms.filter(r => r.active), H0 = 7, H1 = 22, pct = t => { const d = new Date(t); return Math.max(0, Math.min(100, ((d.getHours() + d.getMinutes() / 60) - H0) / (H1 - H0) * 100)); };
  const hm = t => saT(t).slice(11);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('حجز القاعات'))}</h1><div class="muted">${esc(tr('قاعات الاجتماعات والتدريب: يحجز كل موظف وقتا فارغا، ولا يتداخل حجزان في نفس القاعة.'))}</div></div>
      <div class="row" style="gap:6px"><form id="rmf" class="row" style="gap:6px"><input type="date" name="d" value="${day}" aria-label="${esc(tr('اليوم'))}"><button class="btn">${esc(tr('عرض'))}</button></form>${bks0.length ? `<button class="btn" id="rmics" title="${esc(tr('ملف تقويم يفتحه أوتلوك وتقويم جوجل وآبل'))}">${esc(tr('حجوزاتي في التقويم (.ics)'))}</button>` : ''}${live.length ? `<button class="btn pri" id="rmb">+ ${esc(tr('حجز'))}</button>` : ''}${mgr ? `<button class="btn" id="rmn">+ ${esc(tr('قاعة'))}</button>` : ''}</div></div>
    ${live.length ? `<div class="card"><div class="small muted row" style="justify-content:space-between;direction:ltr"><span class="num">${H0}:00</span><span class="num">12:00</span><span class="num">17:00</span><span class="num">${H1}:00</span></div>
      ${live.map(r => `<div style="margin:10px 0"><div class="small"><b data-nt>${esc(r.name)}</b>${r.capacity ? ` <span class="muted">· ${r.capacity} ${esc(tr('شخص'))}</span>` : ''}${r.location ? ` <span class="muted" data-nt>· ${esc(r.location)}</span>` : ''}</div>
        <div style="position:relative;height:30px;background:var(--line);border-radius:8px;direction:ltr;overflow:hidden">${bks.filter(b => b.room_id === r.id).map(b => `<div class="click" data-rk="${b.id}" title="${esc(uT(b.title))} ${hm(b.starts_at)}–${hm(b.ends_at)}" style="position:absolute;top:0;bottom:0;left:${pct(b.starts_at)}%;width:${Math.max(1.5, pct(b.ends_at) - pct(b.starts_at))}%;background:${b.status === 'pending' ? 'var(--gold,#C9B27B)' : 'var(--brand-blue,#217FE1)'};color:#fff;font-size:11px;padding:2px 4px;overflow:hidden;white-space:nowrap;border-radius:6px">${esc(hm(b.starts_at))} ${esc(uT(b.title))}</div>`).join('')}</div></div>`).join('')}</div>
      ${tbl([{ t: 'الوقت', h: b => `<span class="num">${hm(b.starts_at)}–${hm(b.ends_at)}</span>` }, { t: 'القاعة', h: b => esc(uN((rooms.find(r => r.id === b.room_id) || {}).name) || '') }, { t: 'الاجتماع', h: b => `<span data-nt>${esc(b.title)}</span>` }, { t: 'حجز باسم', h: b => esc(uT((em[b.employee_id] || {}).full_name) || '—') + (b.status === 'pending' ? ` <span class="badge wait">${esc(tr('بانتظار الاعتماد'))}</span>` : '') + (b.series_id ? ` <span class="badge">${esc(tr('متكرر'))}</span>` : '') }], bks, { empty: 'لا توجد حجوزات في هذا اليوم' })}
      ${pend.length ? `<div class="card" id="rmp"><h2>${esc(tr('بانتظار الاعتماد'))}</h2>${tbl([{ t: 'اليوم', h: b => fdate(saT(b.starts_at).slice(0, 10)) }, { t: 'الوقت', h: b => `<span class="num">${hm(b.starts_at)}–${hm(b.ends_at)}</span>` }, { t: 'القاعة', h: b => esc(uN((rooms.find(r => r.id === b.room_id) || {}).name) || '') }, { t: 'الاجتماع', h: b => `<span data-nt>${esc(b.title)}</span>` }, { t: 'حجز باسم', h: b => esc(uT((em[b.employee_id] || {}).full_name) || '—') }], pend, { onRow: true })}</div>` : ''}`
      : `<div class="note">${esc(tr(mgr ? 'أضف قاعات المنشأة أولا.' : 'لم تُضف قاعات بعد.'))}</div>`}
    ${mgr && rooms.length ? `<div class="card" id="rml"><h2>${esc(tr('القاعات'))}</h2>${tbl([{ t: 'القاعة', h: r => `<b data-nt>${esc(r.name)}</b>${r.active ? '' : ` <span class="badge">${esc(tr('موقوفة'))}</span>`}` }, { t: 'السعة', r: 1, h: r => r.capacity ? `<span class="num">${r.capacity}</span>` : '—' }, { t: 'المكان', h: r => esc(uN(r.location) || '') }, { t: 'التجهيزات', h: r => `<span class="small" data-nt>${esc(r.features || '')}</span>` }, { t: 'الاعتماد', h: r => r.needs_approval ? `<span class="badge wait">${esc(tr('يحتاج اعتماد'))}</span>` : '' }], rooms, { onRow: true })}</div>` : ''}`;
  // 0338: the booking in Outlook / Google / Apple calendars — a file the person opens; the same booking keeps its UID, so a newer file updates it
  const rmIcs = b => ({ uid: ICS.uid('room', b.id), title: b.title, start: b.starts_at, end: b.ends_at, place: (rooms.find(r => r.id === b.room_id) || {}).name || '', note: b.status === 'pending' ? tr('بانتظار الاعتماد') : '' });
  if ($('#rmics', page)) $('#rmics', page).onclick = () => { const mine = bks0.filter(b => !S.emp || b.employee_id === S.emp || (b.people || []).includes(S.emp));
    if (!mine.length) return toast(tr('لا توجد حجوزات لك من هذا اليوم')); icsSave('waad-rooms-' + day, mine.map(rmIcs), { name: 'Rooms', title: tr('حجز القاعات') }); };
  $('#rmf', page).onsubmit = ev => { ev.preventDefault(); location.hash = '#/rooms?d=' + formData(ev.target).d; };
  const roomForm = r => modal(r ? tr('تعديل القاعة') : tr('قاعة جديدة'), `<div class="fg">${field('الاسم', inp('n', r && r.name, 'required maxlength="80"'))}${field('السعة', inp('c', r && r.capacity, 'type="number" min="1" max="500"'))}${field('المكان', inp('l', r && r.location, 'maxlength="120"'))}
      ${field('التجهيزات', inp('f', r && r.features, 'maxlength="300" placeholder="' + esc(tr('شاشة، سبورة، اتصال مرئي')) + '"'), 'wide')}<label class="row small" style="gap:6px"><input type="checkbox" name="a" style="width:auto" ${!r || r.active ? 'checked' : ''}> ${esc(tr('مفعّلة'))}</label>
      ${field('الفرع', `<select name="br">${none(r && r.branch_id)}${brs.map(b => opt(b.id, uN(b.name), r && r.branch_id)).join('')}</select>`)}<label class="row small" style="gap:6px"><input type="checkbox" name="na" style="width:auto" ${r && r.needs_approval ? 'checked' : ''}> ${esc(tr('قاعة خاصة: الحجز يحتاج اعتماد الخدمات الإدارية'))}</label></div>`,
    { onOk: async f => { const id = await db.rpc('room_save', { p_company: S.cid, p_id: r ? r.id : null, p: { name: f.n, capacity: f.c, location: f.l, features: f.f, active: !!f.a } }); await db.rpc('room_opts_set', { p_room: id || r.id, p_needs: !!f.na, p_branch: f.br || null }); route(); } });
  if ($('#rmn', page)) $('#rmn', page).onclick = () => roomForm(null);
  if ($('#rml', page)) bindRows($('#rml', page), rooms, r => roomForm(r));
  if ($('#rmb', page)) $('#rmb', page).onclick = () => modal(tr('حجز قاعة'), `<div class="fg">${field('القاعة', `<select name="r">${live.map(r => opt(r.id, uN(r.name) + (r.capacity ? ' (' + r.capacity + ')' : ''))).join('')}</select>`)}${field('عنوان الاجتماع', inp('t', '', 'required maxlength="120"'))}
      ${field('اليوم', `<input type="date" name="d" value="${day < today() ? today() : day}" min="${today()}" required>`)}${field('من', `<input type="time" name="f" value="10:00" required>`)}${field('إلى', `<input type="time" name="to" value="11:00" required>`)}${field('عدد الحضور', inp('n', '', 'type="number" min="1" max="500"'))}
      ${field('التكرار', `<select name="ev">${opt('', tr('مرة واحدة'))}${opt('day', tr('يوميا'))}${opt('week', tr('أسبوعيا'))}</select>`)}${field('عدد المرات', inp('cnt', '1', 'type="number" min="1" max="52"'))}
      <div class="wide"><b class="small">${esc(tr('المدعوون (يصلهم في تقويمهم)'))}</b><div class="card" style="max-height:150px;overflow:auto;margin:4px 0 0">${Object.values(em).filter(e => onJob(e) && e.id !== S.emp).map(e => `<label class="row small" style="gap:6px"><input type="checkbox" data-rp="${e.id}" style="width:auto"> <span data-nt>${esc(e.full_name)}</span></label>`).join('')}</div></div>
      <label class="row small wide" style="gap:6px"><input type="checkbox" name="pv" style="width:auto"> ${esc(tr('اجتماع خاص: يرى الآخرون الوقت محجوزا دون العنوان'))}</label></div>`,
    { ok: 'حجز', onOk: async (f, d) => { const r = await db.rpc('room_book_x', { p_room: f.r, p: { title: f.t, from: f.d + 'T' + f.f, to: f.d + 'T' + f.to, attendees: f.n || null, every: f.ev || null, count: +f.cnt || 1, private: !!f.pv, people: $$('[data-rp]:checked', d).map(x => x.dataset.rp) } });
      toast(tr(r.status === 'pending' ? 'أُرسل الحجز للاعتماد' : 'تم الحجز')); location.hash = '#/rooms?d=' + f.d; route(); } });
  $$('[data-rk]', page).forEach(x => x.onclick = () => { const b = bks.find(y => y.id === x.dataset.rk);
    const d = modal(uT(b.title), `<p class="num">${hm(b.starts_at)}–${hm(b.ends_at)}</p><p>${esc(uT((em[b.employee_id] || {}).full_name) || '')}${b.attendees ? ' · ' + b.attendees + ' ' + esc(tr('شخص')) : ''}</p>${(b.people || []).length ? `<p class="small">${esc(tr('المدعوون'))}: ${(b.people || []).map(p => esc(uT((em[p] || {}).full_name) || '')).join('، ')}</p>` : ''}`, { ok: 'إلغاء الحجز', onOk: async () => { await db.rpc('room_cancel_x', { p_id: b.id, p_series: false }); toast(tr('أُلغي الحجز')); route(); } });
    { const ic = document.createElement('button'); ic.type = 'button'; ic.className = 'btn'; ic.textContent = tr('أضف إلى تقويمي (.ics)'); ic.onclick = () => icsSave('waad-room-' + saT(b.starts_at).slice(0, 10), [rmIcs(b)]); $('.df', d).prepend(ic); }   // 0338
    if (b.series_id) { const s = document.createElement('button'); s.type = 'button'; s.className = 'btn'; s.textContent = tr('إلغاء ما تبقى من السلسلة'); s.onclick = async () => { try { await db.rpc('room_cancel_x', { p_id: b.id, p_series: true }); d.close(); toast(tr('أُلغي الحجز')); route(); } catch (e) { toast(e.message); } }; $('.df', d).prepend(s); } });
  if ($('#rmp', page)) bindRows($('#rmp', page), pend, b => { const d = modal(tr('اعتماد الحجز'), `<p><b data-nt>${esc(b.title)}</b> · ${fdate(saT(b.starts_at).slice(0, 10))} <span class="num">${hm(b.starts_at)}–${hm(b.ends_at)}</span></p>${b.series_id ? `<p class="small muted">${esc(tr('يُعتمد أو يُرفض الحجز المتكرر كله'))}</p>` : ''}${field('سبب الرفض (للرفض فقط)', inp('n', '', 'maxlength="300"'), 'wide')}`,
    { ok: 'اعتماد', onOk: async () => { await db.rpc('room_decide', { p_id: b.id, p_ok: true, p_note: null }); toast(tr('اعتُمد')); route(); } });
    const x = document.createElement('button'); x.type = 'button'; x.className = 'btn danger'; x.textContent = tr('رفض'); x.onclick = async () => { try { await db.rpc('room_decide', { p_id: b.id, p_ok: false, p_note: $('[name=n]', d).value }); d.close(); route(); } catch (e) { showErr($('#merr', d), e); } }; $('.df', d).prepend(x); });
};

/* ----- 20. visitor log ----- */
const VIS_S = { expected: ['متوقع', 'wait'], in: ['داخل المنشأة', 'ok'], out: ['غادر', ''], cancelled: ['ملغى', ''] };
VIEWS['#/visitors'] = async (page, arg, q) => {
  const desk = has('owner', 'admin', 'hr') || (typeof hrCan === 'function' && hrCan('hr_cdocs')) || !!(S.adm24 && S.adm24.cid === S.cid && S.adm24.team), v = (q && q.get('v')) || 'today', off = +((q && q.get('o')) || 0), qs9 = (q && q.get('q')) || '';
  const from = v === 'all' ? addDays(today(), -90) : addDays(today(), -1);
  // 0309: paged on the server (the list stopped at 300), each branch's desk sees its branch
  const [pg, em, brs, ast] = await Promise.all([db.rpc('visitor_page', { p_company: S.cid, p_from: from, p_to: today(), p_q: qs9 || null, p_offset: off }), employeesMap(), db.get('branches', { company_id: 'eq.' + S.cid, select: 'id,name' }).catch(() => []),
    db.get('adm_settings', { company_id: 'eq.' + S.cid }).catch(() => [])]);
  const vset = ast[0] || {}, uid = S.session && S.session.user && S.session.user.id, mineV = r => desk || r.host_id === S.emp || r.created_by === uid;   // 0324
  const rows = pg.rows, bn = {}; brs.forEach(b => bn[b.id] = b.name);
  const VK = { business: 'زيارة عمل', contractor: 'مقاول بتصريح', delivery: 'توصيل', other: 'أخرى' };
  const pick = v === 'today' ? rows.filter(r => r.status === 'in' || (r.status === 'out' && r.checked_out_at && saT(r.checked_out_at).slice(0, 10) === today()) || (r.status === 'expected' && (!r.expected_at || saT(r.expected_at).slice(0, 10) <= addDays(today(), 1)))) : rows;
  const tm = t => t ? saT(t) : '';
  page.innerHTML = `<div class="head"><div><h1>${esc(tr(desk ? 'سجل الزوار' : 'زواري'))}</h1><div class="muted">${esc(tr('سجّل زائرك قبل وصوله ليجده الاستقبال، ويُسجَّل وقت دخوله وخروجه. من الهوية تُحفظ آخر 4 أرقام فقط.'))}</div></div>
      <div class="row" style="gap:6px">${S.emp || desk ? `<button class="btn pri" id="vsn">+ ${esc(tr('زائر متوقع'))}</button>` : ''}${desk ? `<button class="btn" id="vsw">+ ${esc(tr('زائر حاضر الآن'))}</button>` : ''}</div></div>
    <div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:6px;margin-bottom:12px"><div class="seg">${[['today', 'اليوم'], ['all', 'آخر 90 يوما']].map(t => `<a href="#/visitors?v=${t[0]}" class="${t[0] === v ? 'on' : ''}">${esc(tr(t[1]))}</a>`).join('')}</div>
      <form id="vsq" class="row" style="gap:6px"><input name="q" value="${esc(qs9)}" placeholder="${esc(tr('اسم أو جهة أو بطاقة'))}" aria-label="${esc(tr('بحث'))}" style="max-width:220px"><button class="btn sm">${esc(tr('بحث'))}</button>${desk ? `<button type="button" class="btn sm" id="vsr">${esc(tr('التقرير الشهري'))}</button><button type="button" class="btn sm" id="vsk">${esc(tr('زيارات المقاولين'))}</button><button type="button" class="btn sm pri" id="vsc">${esc(tr('قراءة رمز الدخول'))}</button>` : ''}</form></div>
    ${v === 'all' && pg.total > rows.length ? `<p class="small muted"><span class="num">${off + 1}–${off + rows.length} / ${pg.total}</span> ${off > 0 ? `<a href="#/visitors?v=all&o=${Math.max(0, off - 200)}&q=${encodeURIComponent(qs9)}">${esc(tr('السابق'))}</a>` : ''} ${off + 200 < pg.total ? `<a href="#/visitors?v=all&o=${off + 200}&q=${encodeURIComponent(qs9)}">${esc(tr('التالي'))}</a>` : ''}</p>` : ''}
    ${tbl([{ t: 'الزائر', h: r => `<b data-nt>${esc(r.name)}</b>${r.from_org ? `<div class="small muted" data-nt>${esc(r.from_org)}</div>` : ''}` }, { t: 'المضيف', h: r => esc(uT((em[r.host_id] || {}).full_name) || '—') + (r.branch_id && brs.length > 1 ? `<div class="small muted">${esc(bn[r.branch_id] || '')}</div>` : '') + (r.kind && r.kind !== 'business' ? ` <span class="badge">${esc(tr(VK[r.kind]))}</span>` : '') }, { t: 'الغرض', h: r => `<span class="small" data-nt>${esc(r.purpose || '')}</span>` },
      { t: 'الموعد', h: r => `<span class="num small">${esc(tm(r.expected_at))}</span>` }, { t: 'دخول / خروج', h: r => `<span class="num small">${esc(tm(r.checked_in_at && saT(r.checked_in_at)))}${r.checked_out_at ? ' ← ' + esc(tm(saT(r.checked_out_at))) : ''}</span>` },
      { t: 'الحالة', h: r => `<span class="badge ${VIS_S[r.status][1]}">${esc(tr(VIS_S[r.status][0]))}</span>${r.badge ? ` <span class="small num">#${esc(r.badge)}</span>` : ''}${r.ack_at ? ` <span class="badge ok">${esc(tr('وقّع الإقرار'))}</span>` : ''}${r.kind === 'contractor' ? ` <span class="badge ${r.permit_until && r.permit_until >= today() ? (r.permit_ok_at ? 'ok' : 'wait') : 'bad'}">${esc(tr('تصريح'))} ${esc(r.permit_no || '—')}</span>${r.permit_no && !r.permit_ok_at ? ` <span class="small muted">${esc(tr('بانتظار تحقق الاستقبال'))}</span>` : ''}` : ''}` },
      { t: '', h: r => `<span class="row" style="gap:4px;flex-wrap:wrap">${desk && r.status === 'expected' ? `<button class="btn sm pri" data-vi="${r.id}">${esc(tr('دخول'))}</button><button class="btn sm" data-vx="${r.id}">${esc(tr('إلغاء'))}</button>` : desk && r.status === 'in' ? `<button class="btn sm" data-vo="${r.id}">${esc(tr('خروج'))}</button><button class="btn sm" data-vb="${r.id}">${esc(tr('بطاقة زائر'))}</button>` : r.status === 'expected' ? `<button class="btn sm" data-vx="${r.id}">${esc(tr('إلغاء'))}</button>` : ''}
        ${r.status === 'expected' && mineV(r) ? `<button class="btn sm" data-ve="${r.id}">${esc(tr('تعديل'))}</button><button class="btn sm" data-vv="${r.id}">${esc(tr('دعوة'))}</button>` : ''}${desk && !r.ack_at && ['expected', 'in'].includes(r.status) ? `<button class="btn sm" data-va="${r.id}">${esc(tr('إقرار'))}</button>` : ''}${r.kind === 'contractor' && ['expected', 'in'].includes(r.status) && mineV(r) ? `<button class="btn sm" data-vp="${r.id}">${esc(tr('تصريح'))}</button>` : ''}${desk && r.kind === 'contractor' && r.permit_no && !r.permit_ok_at && ['expected', 'in'].includes(r.status) && (has('owner') || (r.host_id !== S.emp && r.created_by !== uid && r.permit_by !== uid)) ? `<button class="btn sm" data-vpk="${r.id}">${esc(tr('تحقق من التصريح'))}</button>` : ''}</span>` }], pick, { empty: 'لا يوجد زوار' })}`;
  const live = Object.values(em).filter(e => !e.end_date || e.end_date >= today());
  const form = (walk, v) => modal(tr(v ? 'تعديل الزيارة' : walk ? 'زائر حاضر الآن' : 'زائر متوقع'), `<div class="fg">${field('اسم الزائر', inp('n', v && v.name, 'required maxlength="120"'))}${field('الجوال', inp('p', v && v.phone, 'dir="ltr" inputmode="tel"'))}${field('الجهة', inp('o', v && v.from_org, 'maxlength="120"'))}
      ${field('آخر 4 أرقام من الهوية', inp('i', v && v.id_last4, 'dir="ltr" inputmode="numeric" maxlength="4" pattern="[0-9]{4}"'))}${field('الغرض', inp('u', v && v.purpose, 'maxlength="300"'), 'wide')}
      ${desk ? field('المضيف', `<select name="h">${none(v ? v.host_id || '' : S.emp || '')}${live.map(e => opt(e.id, uT(e.full_name), v ? v.host_id || '' : S.emp || '')).join('')}</select>`) : ''}${walk ? field('رقم البطاقة', inp('b', '', 'maxlength="20"')) : field('موعد الوصول', `<input type="datetime-local" name="e" value="${esc(v ? (v.expected_at ? saT(v.expected_at).slice(0, 16).replace(' ', 'T') : '') : today() + 'T10:00')}">`)}
      ${field('نوع الزيارة', `<select name="k">${Object.entries(VK).map(([k, t]) => opt(k, tr(t), v ? v.kind : 'business')).join('')}</select>`)}${brs.length > 1 ? field('الفرع', `<select name="br"><option value="">${esc(tr('فرع المضيف'))}</option>${brs.map(b => opt(b.id, uN(b.name), v ? v.branch_id || '' : '')).join('')}</select>`) : ''}</div>`,
    { onOk: async f => { const p = { name: f.n, phone: f.p, org: f.o, id_last4: f.i, purpose: f.u, host: desk ? f.h || '' : '', expected: f.e || '', kind: f.k }; if (!v || 'br' in f) p.branch = f.br || '';
      if (v) await db.rpc('visitor_edit', { p_id: v.id, p }); else await db.rpc('visitor_register', { p_company: S.cid, p: Object.assign(p, { walk_in: walk, badge: f.b || '' }) }); toast(tr('تم الحفظ')); route(); } });
  $('#vsq', page).onsubmit = e => { e.preventDefault(); location.hash = '#/visitors?v=all&q=' + encodeURIComponent(formData(e.target).q); };
  if ($('#vsr', page)) $('#vsr', page).onclick = () => modal(tr('التقرير الشهري'), field('الشهر', `<input type="month" name="m" value="${today().slice(0, 7)}">`), { ok: 'عرض', onOk: async f => { const r = await db.rpc('visitor_report', { p_company: S.cid, p_month: f.m + '-01' });
    setTimeout(() => { const d = modal(tr('تقرير الزوار') + ' ' + r.month, `<div id="vrp"><div class="grid">${[['الزيارات', r.total], ['حضروا', r.came], ['لم يحضروا', r.no_show], ['متوسط البقاء بالدقائق', r.avg_minutes ?? '—']].map(([t, x]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num">${x}</div></div>`).join('')}</div>
      <h3>${esc(tr('حسب النوع'))}</h3>${tbl([{ t: 'النوع', h: x => esc(tr(VK[x[0]] || x[0])) }, { t: 'العدد', r: 1, h: x => `<span class="num">${x[1]}</span>` }], Object.entries(r.by_kind || {}), { page: false, search: false })}
      <h3>${esc(tr('حسب الفرع'))}</h3>${tbl([{ t: 'الفرع', h: x => esc(uN(x.branch)) }, { t: 'العدد', r: 1, h: x => `<span class="num">${x.n}</span>` }], r.by_branch || [], { page: false, search: false })}
      <h3>${esc(tr('حسب إدارة المضيف'))}</h3>${tbl([{ t: 'الإدارة', h: x => esc(uN(x.dept)) }, { t: 'العدد', r: 1, h: x => `<span class="num">${x.n}</span>` }], r.by_dept || [], { page: false, search: false })}</div>
      <div class="row" style="margin-top:8px"><button type="button" class="btn sm" id="vrpx">${esc(tr('تصدير'))}</button></div>`, { wide: true }); $('#vrpx', d).onclick = () => exportMenu($('#vrp', d), 'visitors-' + r.month, tr('تقرير الزوار') + ' ' + r.month); }, 50); } });
  if ($('#vsn', page)) $('#vsn', page).onclick = () => form(false);
  if ($('#vsw', page)) $('#vsw', page).onclick = () => form(true);
  $$('[data-vi]', page).forEach(b => b.onclick = () => modal(tr('تسجيل الدخول'), field('رقم البطاقة', inp('b', '', 'maxlength="20"')), { ok: 'دخول', onOk: async f => { await db.rpc('visitor_move', { p_id: b.dataset.vi, p_to: 'in', p_badge: f.b || null }); route(); } }));
  $$('[data-vo]', page).forEach(b => b.onclick = async () => { try { await db.rpc('visitor_move', { p_id: b.dataset.vo, p_to: 'out', p_badge: null }); route(); } catch (e) { toast(e.message); } });
  $$('[data-ve]', page).forEach(b => b.onclick = () => form(false, rows.find(r => r.id === b.dataset.ve)));   // 0421
  $$('[data-vx]', page).forEach(b => b.onclick = async () => { if (!await confirmBox(tr('إلغاء الزيارة'), tr('تبقى في السجل ملغاة، ولا يصلح رمز دخولها.'), tr('إلغاء الزيارة'))) return; try { await db.rpc('visitor_move', { p_id: b.dataset.vx, p_to: 'cancelled', p_badge: null }); route(); } catch (e) { toast(e.message); } });
  // 0324: invitation with a pass code, the acknowledgement signed at reception, contractor permits, the badge, reading a pass
  const byId = id => rows.find(r => r.id === id) || {};
  $$('[data-vv]', page).forEach(b => b.onclick = async () => { try { visInvite(await db.rpc('visitor_invite', { p_id: b.dataset.vv })); } catch (e) { toast(e.message); } });
  $$('[data-va]', page).forEach(b => b.onclick = () => visAck(byId(b.dataset.va), vset));
  $$('[data-vp]', page).forEach(b => b.onclick = () => { const r = byId(b.dataset.vp); modal(tr('تصريح عامل المقاول') + ' · ' + uN(r.name), `<div class="fg">${field('رقم التصريح', inp('n', r.permit_no || '', 'maxlength="60" dir="ltr"'))}${field('ساري حتى', `<input type="date" name="u" value="${esc(r.permit_until || '')}" min="${today()}">`)}${field('موقع العمل', inp('a', r.work_area || '', 'maxlength="200"'), 'wide')}</div>`,
    { onOk: async f => { await db.rpc('visitor_permit', { p_id: r.id, p: { no: f.n, until: f.u, area: f.a } }); route(); } }); });
  $$('[data-vpk]', page).forEach(b => b.onclick = async () => { try { await db.rpc('visitor_permit_ok', { p_id: b.dataset.vpk }); toast(tr('تُحقّق من التصريح')); route(); } catch (e) { toast(e.message); } });
  $$('[data-vb]', page).forEach(b => b.onclick = () => visBadge(byId(b.dataset.vb), (em[byId(b.dataset.vb).host_id] || {}).full_name || ''));
  if ($('#vsc', page)) $('#vsc', page).onclick = () => visScan();
  if ($('#vsk', page)) $('#vsk', page).onclick = () => modal(tr('زيارات المقاولين'), `<div class="fg">${field('من', `<input type="date" name="f" value="${firstOfMonth()}">`)}${field('إلى', `<input type="date" name="t" value="${today()}">`)}</div>`, { ok: 'عرض', onOk: async f => {
    const rs = await db.rpc('visitor_contractors', { p_company: S.cid, p_from: f.f, p_to: f.t });
    setTimeout(() => { const d = modal(tr('زيارات المقاولين') + ' ' + f.f + ' — ' + f.t, `<div id="vkr">${tbl([{ t: 'العامل', h: x => `<b data-nt>${esc(x.name)}</b>` }, { t: 'المقاول', h: x => `<span data-nt>${esc(x.org || '')}</span>` }, { t: 'موقع العمل', h: x => `<span data-nt>${esc(x.area || '')}</span>` },
      { t: 'التصريح', h: x => `<span class="num">${esc(x.permit || '—')}</span> ${x.until ? `<span class="small num">${esc(x.until)}</span>` : ''} <span class="badge ${x.valid ? 'ok' : 'bad'}">${esc(tr(x.valid ? 'ساري' : 'غير ساري'))}</span>` },
      { t: 'المضيف', h: x => esc(x.host || '') }, { t: 'دخول / خروج', h: x => `<span class="num small">${esc(saT(x.in))} ${x.out ? '← ' + esc(saT(x.out).slice(11)) : ''}</span>` }, { t: 'الساعات', r: 1, h: x => `<span class="num">${x.hours ?? '—'}</span>` },
      { t: 'الإقرار', h: x => x.acked ? '✓' : '—' }], rs, { page: false, empty: 'لا توجد زيارات مقاولين' })}</div><div class="row" style="margin-top:8px"><button type="button" class="btn sm" id="vkx">${esc(tr('تصدير'))}</button></div>`, { wide: true });
      $('#vkx', d).onclick = () => exportMenu($('#vkr', d), 'contractor-visits', tr('زيارات المقاولين')); }, 50); } });
};
// the invitation: a ready message for WhatsApp (the host's own phone opens it, nothing is sent by Waad), the pass code and its QR code
function visInvite(v) {
  const when = saT(v.expected), msg = [tr('مرحبا') + ' ' + v.name + '،', tr('يسعدنا استقبالك في') + ' ' + (v.company || '') + (when ? ' ' + tr('يوم') + ' ' + when : '') + '.',
    v.place ? tr('المكان') + ': ' + v.place : '', v.map ? tr('الموقع على الخريطة') + ': ' + v.map : '', v.host ? tr('المضيف') + ': ' + v.host : '', tr('رمز الدخول') + ': ' + v.code + ' — ' + tr('أظهره لموظف الاستقبال.')].filter(Boolean).join('\n');
  const d = modal(tr('دعوة الزائر') + ' · ' + uN(v.name), `<div class="row" style="gap:16px;align-items:flex-start;flex-wrap:wrap"><div id="vqr" data-nt style="text-align:center">${QR.svg(v.code, 170)}<div class="num" dir="ltr" style="font-size:18px;letter-spacing:2px">${esc(v.code)}</div></div>
      <div style="flex:1;min-width:220px"><textarea id="vmsg" rows="8" readonly data-nt>${esc(msg)}</textarea><div class="row" style="gap:6px;margin-top:8px;flex-wrap:wrap">${v.phone ? `<a class="btn wa" target="_blank" rel="noopener" href="${esc(waUrl(v.phone, msg))}">${esc(tr('إرسال واتساب'))}</a>` : ''}
        <button type="button" class="btn" id="vcp">${esc(tr('نسخ الرسالة'))}</button><button type="button" class="btn" id="vpng">${esc(tr('تنزيل رمز QR'))}</button></div>
        <p class="small muted">${esc(tr('يُفتح واتساب من جوالك برسالة جاهزة، ولا يرسل وعد شيئا. أرفق صورة الرمز في المحادثة إن شئت؛ يكفي الرقم أيضا.'))}</p></div></div>`, {});
  $('#vcp', d).onclick = () => { navigator.clipboard && navigator.clipboard.writeText(msg).then(() => toast(tr('نُسخت'))); };
  $('#vpng', d).onclick = () => { const svg = $('#vqr svg', d), img = new Image(); img.onload = () => { const c = document.createElement('canvas'); c.width = c.height = 400; const g = c.getContext('2d'); g.fillStyle = '#fff'; g.fillRect(0, 0, 400, 400); g.drawImage(img, 0, 0, 400, 400);
    const a = document.createElement('a'); a.href = c.toDataURL('image/png'); a.download = 'visitor-' + v.code + '.png'; a.click(); }; img.src = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(svg.outerHTML); };
}
// the visitor reads the company's instructions and signs on the reception screen
function visAck(r, vset) {
  if (!vset.visitor_terms) { toast(tr('اكتب نص تعليمات السلامة والسرية في إعدادات الخدمات الإدارية أولا')); return; }
  const d = modal(tr('إقرار الزائر') + ' · ' + uN(r.name), `<div class="card" data-nt style="white-space:pre-wrap;max-height:220px;overflow:auto;line-height:1.8">${esc(vset.visitor_terms)}</div>${field('اسم الزائر', inp('n', r.name, 'maxlength="120"'), 'wide')}<div id="vsig"></div>`,
    { ok: 'حفظ الإقرار', onOk: async f => { if (pad.empty()) throw new Error(tr('التوقيع مطلوب')); await db.rpc('visitor_ack', { p_id: r.id, p_sig: pad.png(), p_name: f.n }); toast(tr('حُفظ الإقرار')); route(); } });
  const pad = signPad($('#vsig', d));
}
// the badge for the reception's ordinary printer: name, company, host, date, badge number, pass code
function visBadge(r, host) {
  const c = S.company || {}, doc = document.createElement('div'); doc.className = 'pdoc'; doc.setAttribute('data-nt', ''); doc.dir = 'rtl';
  doc.innerHTML = `<div style="width:86mm;height:54mm;border:0.8pt solid #142039;border-radius:3mm;padding:3mm 4mm;box-sizing:border-box;display:flex;flex-direction:column;justify-content:space-between;font-family:inherit">
    <div style="display:flex;justify-content:space-between;align-items:center"><b style="font-size:10pt">${esc(uN(c.name) || '')}</b><span style="background:#142039;color:#fff;padding:0.6mm 3mm;border-radius:2mm;font-size:10pt">زائر · VISITOR</span></div>
    <div style="display:flex;justify-content:space-between;align-items:center;gap:3mm"><div><div style="font-size:14pt;font-weight:700">${esc(uN(r.name))}</div>${r.from_org ? `<div style="font-size:9pt">${esc(r.from_org)}</div>` : ''}
      <div style="font-size:8.5pt;margin-top:1.5mm">المضيف: ${esc(host || '—')}</div><div style="font-size:8.5pt">التاريخ: <span class="num">${esc(today())}</span>${r.badge ? ` · البطاقة <span class="num">${esc(r.badge)}</span>` : ''}</div>
      ${r.kind === 'contractor' && r.permit_no ? `<div style="font-size:8pt">تصريح <span class="num">${esc(r.permit_no)}</span>${r.work_area ? ' · ' + esc(r.work_area) : ''}</div>` : ''}</div>${r.pass_code ? QR.svg(r.pass_code, 70) : ''}</div>
    <div style="font-size:7pt;color:#555">تُعاد البطاقة إلى الاستقبال عند المغادرة</div></div>`;
  printWith(doc, '@page{size:A4 portrait;margin:12mm}');
}
// reading a pass at reception: typed, or a photo of the QR code (read on the device, nothing leaves it)
async function visQrText(file) {
  const url = URL.createObjectURL(file);
  try {
    const im = new Image(); await new Promise((ok, no) => { im.onload = ok; im.onerror = () => no(new Error('img')); im.src = url; });
    const k = Math.min(1, 1600 / Math.max(im.naturalWidth, im.naturalHeight)), w = Math.round(im.naturalWidth * k), h = Math.round(im.naturalHeight * k);
    const cv = document.createElement('canvas'); cv.width = w; cv.height = h; const g = cv.getContext('2d', { willReadFrequently: true }); g.drawImage(im, 0, 0, w, h);
    if ('BarcodeDetector' in window) { try { const r = await new BarcodeDetector({ formats: ['qr_code'] }).detect(cv); if (r[0] && r[0].rawValue) return r[0].rawValue; } catch (e) { /* ours below */ } }
    const b = QRREAD.decode(g.getImageData(0, 0, w, h)); return b ? new TextDecoder().decode(new Uint8Array(b)) : '';
  } finally { URL.revokeObjectURL(url); }
}
function visScan() {
  const d = modal(tr('قراءة رمز الدخول'), `<div class="fg">${field('رمز الدخول', inp('c', '', 'dir="ltr" maxlength="12" autocomplete="off" style="text-transform:uppercase;letter-spacing:2px"'))}${field('أو صورة رمز QR', '<input type="file" name="img" accept="image/*" capture="environment">')}</div><button type="button" class="btn pri" id="vsl">${esc(tr('بحث'))}</button><div id="vso" style="margin-top:8px"></div>`, {});
  const out = $('#vso', d);
  $('#vsl', d).onclick = async () => { try { await look($('[name=c]', d).value); } catch (e) { toast(e.message); } };
  $('[name=c]', d).onkeydown = e => { if (e.key === 'Enter') { e.preventDefault(); $('#vsl', d).click(); } };
  async function look(code) {
    const v = await db.rpc('visitor_by_code', { p_company: S.cid, p_code: String(code || '').trim() });
    out.innerHTML = `<div class="card"><b data-nt>${esc(v.name)}</b>${v.org ? ` · <span data-nt>${esc(v.org)}</span>` : ''}<div class="small">${esc(tr('المضيف'))}: ${esc(v.host || '—')} · <span class="num">${esc(saT(v.expected))}</span></div>
      <div class="small">${esc(tr(VIS_S[v.status][0]))}${v.acked ? ' · ' + esc(tr('وقّع الإقرار')) : ''}${v.kind === 'contractor' ? ' · ' + esc(tr('تصريح')) + ' ' + esc(v.permit_no || '—') + ' ' + esc(v.permit_until || '') + (v.permit_no && !v.permit_ok ? ' · ' + esc(tr('بانتظار تحقق الاستقبال')) : '') : ''}</div>
      ${v.status === 'expected' ? `<div class="row" style="gap:6px;margin-top:8px">${field('رقم البطاقة', inp('bn', '', 'maxlength="20"'))}<button type="button" class="btn pri" id="vsi">${esc(tr('دخول'))}</button></div>` : ''}</div>`;
    if ($('#vsi', out)) $('#vsi', out).onclick = async () => { try { await db.rpc('visitor_move', { p_id: v.id, p_to: 'in', p_badge: $('[name=bn]', out).value || null }); d.close(); toast(tr('سُجّل الدخول')); route(); } catch (e) { toast(e.message); } };
  }
  $('[name=img]', d).onchange = async e => { const fl = e.target.files[0]; if (!fl) return; try { const t = await visQrText(fl); if (!t) { toast(tr('لم يُقرأ رمز QR، اكتب الرقم')); return; } $('[name=c]', d).value = t; await look(t); } catch (er) { toast(er.message || tr('لم يُقرأ رمز QR، اكتب الرقم')); } };
}

/* ----- 22. data retention ----- */
const RET_K = [['visitors', 'سجل الزوار'], ['room_bookings', 'حجوزات القاعات'], ['bookings', 'مواعيد العملاء'], ['csat', 'تقييمات رضا العملاء'], ['candidates', 'المتقدمون غير المقبولين'], ['candidates_idle', 'متقدمون في مرحلة مبكرة بعد إغلاق وظيفتهم'], ['mail_apps', 'سير بريد التوظيف غير الموزعة'], ['att_photos', 'صور البصمة (تُحذف الصورة ويبقى وقت الحضور)'], ['work_logs', 'سجلات العمل اليومية وملفاتها، والمهام التي مضى موعدها']];
VIEWS['#/retention'] = async page => {
  if (!has('owner', 'admin')) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const [[c], pv] = await Promise.all([db.get('companies', { id: 'eq.' + S.cid, select: 'retention' }), db.rpc('retention_preview', { p_company: S.cid })]);
  const r = (c && c.retention) || {};
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('مدة حفظ البيانات'))}</h1><div class="muted">${esc(tr('حدد كم يوما تُحفظ البيانات الشخصية التشغيلية، وما يزيد عليها يُحذف تلقائيا كل يوم. نظام حماية البيانات الشخصية يطلب ألا تُحفظ البيانات الشخصية أكثر من الحاجة إليها.'))}</div></div></div>
    <form class="card" id="rtf"><div class="tw"><table><thead><tr><th>${esc(tr('البيانات'))}</th><th>${esc(tr('مدة الحفظ (أيام)'))}</th><th class="r">${esc(tr('سيُحذف الآن'))}</th></tr></thead><tbody>
      ${RET_K.map(([k, t]) => `<tr><td>${esc(tr(t))}</td><td><input type="number" name="${k}" min="30" max="3650" value="${r[k] || ''}" placeholder="${esc(tr('بدون حذف'))}" style="width:120px" aria-label="${esc(tr(t))}"></td><td class="r num">${pv[k] == null ? '—' : pv[k]}</td></tr>`).join('')}</tbody></table></div>
      <div class="row" style="gap:6px;margin-top:10px"><button class="btn pri">${esc(tr('حفظ'))}</button><button type="button" class="btn danger" id="rtr">${esc(tr('الحذف الآن'))}</button></div></form>
    <div class="note small">${esc(tr('لا تشمل هذه القواعد السجلات النظامية والمالية (الفواتير والقيود والرواتب وملفات الموظفين وسجل التدقيق)، فهذه تبقى كما هي. الحذف نهائي.'))}</div>`;
  $('#rtf', page).onsubmit = ev => { ev.preventDefault(); const f = formData(ev.target); busy($('button', ev.target), async () => { try { await db.rpc('retention_set', { p_company: S.cid, p: f }); toast(tr('تم الحفظ')); route(); } catch (e) { toast(e.message); } }); };
  $('#rtr', page).onclick = async () => { if (!(await confirmBox(tr('الحذف الآن'), tr('يُحذف نهائيا ما تجاوز مدة الحفظ المحفوظة. لا يمكن التراجع.'), tr('حذف')))) return;
    try { const n = await db.rpc('retention_run', { p_company: S.cid }); toast(tr('حُذف') + ' ' + Object.values(n).reduce((a, x) => a + x, 0)); route(); } catch (e) { toast(e.message); } };
};

/* ----- 23. field-level change history (from the audit log) ----- */
const CHG_E = { employees: 'الموظفون', parties: 'العملاء والموردون', items: 'الأصناف', accounts: 'دليل الحسابات', members: 'المستخدمون', companies: 'إعدادات المنشأة', payments: 'السندات', sales_invoices: 'فواتير المبيعات', purchase_bills: 'فواتير المشتريات',
  requests: 'الطلبات', payroll_runs: 'مسيرات الرواتب', payroll_line_words: 'بنود رواتب اعتُمدت كما هي بسبب', pay_help_marks: 'ملاحظات المساعد على المسير', attendance: 'الحضور', shifts: 'الورديات', reviews: 'التقييمات', custody: 'العهد', rooms: 'القاعات' };
// every other audited table, shown by its Arabic name in the log (the 2026-12-14 trial: «إضافة work_sites»); not offered in the filter
const CHG_E2 = { work_tasks: 'مهام الأقسام', agreements: 'الاتفاقيات', approval_delegations: 'تفويض الاعتماد', archive_docs: 'الأرشيف', bank_recons: 'التسويات البنكية', bills: 'فواتير المشتريات', branches: 'الفروع',
  candidates: 'المرشحون', cheques: 'الشيكات', clearance: 'إخلاء الطرف', comp_credits: 'أرصدة التعويض', company_subscriptions: 'الاشتراك', contracts: 'العقود', cost_centers: 'مراكز التكلفة',
  credit_notes: 'الإشعارات الدائنة', crm_leads: 'العملاء المحتملون', currencies: 'العملات', delivery_notes: 'إشعارات التسليم', documents: 'المستندات', employee_documents: 'مستندات الموظفين',
  employee_allowances: 'بدلات الموظفين', exit_visas: 'تأشيرات الخروج والعودة', fiscal_closings: 'إقفال السنة المالية', fixed_assets: 'الأصول الثابتة', goods_receipts: 'استلام البضاعة',
  invites: 'الدعوات', je: 'القيود اليومية', journal_entries: 'القيود اليومية', letters: 'الخطابات', marketing_campaigns: 'الحملات التسويقية', member_perms: 'صلاحيات المستخدمين',
  opening_batches: 'الأرصدة الافتتاحية', penalties: 'الجزاءات', period_locks: 'إقفال الفترات', petty_claims: 'مطالبات العهدة النقدية', petty_funds: 'العهد النقدية', policies: 'السياسات',
  purchase_orders: 'أوامر الشراء', rfqs: 'طلبات عروض الأسعار', roster: 'جدول المناوبات', sales: 'المبيعات', sales_orders: 'أوامر البيع', stock_counts: 'الجرد', stock_transfers: 'التحويلات المخزنية',
  supplier_ratings: 'تقييم الموردين', trainings: 'التدريب', travel_tickets: 'تذاكر السفر', warehouses: 'المستودعات', work_sites: 'مواقع العمل', departments: 'الأقسام', holidays: 'العطل الرسمية',
  projects: 'المشاريع', project_tasks: 'مهام المشاريع', project_costs: 'تكاليف المشاريع', project_claims: 'مستخلصات المشاريع', project_members: 'فريق المشروع', timesheets: 'ساعات العمل على المشاريع',
  quotes: 'عروض الأسعار', vehicles: 'المركبات', tickets: 'تذاكر العملاء', loans: 'السلف' };
// the fields people change most, in Arabic; any other shows as it is stored
const CHG_F = { idle_minutes: 'مدة الخروج التلقائي بالدقائق', idle_scope: 'يشمله الخروج التلقائي', edit_reason: 'سبب التعديل', status: 'الحالة', name: 'الاسم', name_en: 'الاسم بالإنجليزية', full_name: 'الاسم الكامل', full_name_en: 'الاسم بالإنجليزية', no: 'الرقم', code: 'الرمز', date: 'التاريخ', due_date: 'تاريخ الاستحقاق',
  note: 'ملاحظة', notes: 'ملاحظات', description: 'الوصف', title: 'العنوان', kind: 'النوع', type: 'النوع', sub: 'التفصيل', amount: 'المبلغ', total: 'الإجمالي', subtotal: 'المبلغ قبل الضريبة', vat: 'الضريبة',
  discount: 'الخصم', paid: 'المدفوع', balance: 'الرصيد', qty: 'الكمية', price: 'السعر', unit: 'الوحدة', sale_price: 'سعر البيع', purchase_price: 'سعر الشراء', reorder_level: 'حد إعادة الطلب',
  emp_no: 'الرقم الوظيفي', job_title: 'المسمى الوظيفي', department_id: 'القسم', branch_id: 'الفرع', manager_id: 'المدير المباشر', employee_id: 'الموظف', party_id: 'الطرف', supplier_id: 'المورد', customer_id: 'العميل',
  item_id: 'الصنف', warehouse_id: 'المستودع', project_id: 'المشروع', shift_id: 'الوردية', work_site_id: 'موقع العمل', account_code: 'الحساب', cost_center_id: 'مركز التكلفة',
  basic: 'الراتب الأساسي', housing: 'بدل السكن', transport: 'بدل النقل', other_allowances: 'بدلات أخرى', iban: 'رقم الآيبان', bank: 'البنك', hire_date: 'تاريخ المباشرة', end_date: 'تاريخ الانتهاء',
  start_date: 'تاريخ البداية', from_date: 'من تاريخ', to_date: 'إلى تاريخ', days: 'الأيام', hours: 'الساعات', is_saudi: 'سعودي', gender: 'الجنس', nationality: 'الجنسية', national_id: 'رقم الهوية',
  phone: 'الجوال', mobile: 'الجوال', email: 'البريد', city: 'المدينة', address: 'العنوان', vat_no: 'الرقم الضريبي', cr_no: 'السجل التجاري', credit_limit: 'حد الائتمان', terms_days: 'مدة السداد',
  role: 'الدور', roles: 'الأدوار', perms: 'الصلاحيات', step: 'مرحلة الاعتماد', route: 'مسار الاعتماد', reason: 'السبب', payload: 'تفاصيل الطلب', decided_by: 'صاحب القرار', decided_at: 'وقت القرار',
  approved_by: 'اعتمده', approved_at: 'وقت الاعتماد', prepared_by: 'أعدّه', prepared_at: 'وقت الإعداد', prepared_name: 'اسم من أعدّه', reviewed_by: 'راجعه', reviewed_at: 'وقت المراجعة',
  posted_by: 'رحّله', posted_at: 'وقت الترحيل', created_by: 'أنشأه', updated_by: 'عدّله', paid_at: 'وقت الدفع', closed_at: 'وقت الإغلاق', cancelled_at: 'وقت الإلغاء',
  year: 'السنة', month: 'الشهر', check_in: 'الحضور', check_out: 'الانصراف', late_min: 'دقائق التأخير', early_min: 'دقائق الخروج المبكر', worked_min: 'دقائق العمل', extra_min: 'الدقائق الإضافية',
  ot_min: 'الإضافي المعتمد', permit_min: 'دقائق الاستئذان', start_time: 'وقت البداية', end_time: 'وقت النهاية', grace_min: 'مهلة التأخير', break_min: 'الاستراحة', work_days: 'أيام العمل',
  is_default: 'افتراضية', lat: 'خط العرض', lng: 'خط الطول', radius_m: 'نطاق الموقع (م)', progress: 'نسبة الإنجاز', assignee_id: 'المسؤول', priority: 'الأولوية', due: 'الموعد',
  att_enabled: 'تفعيل الحضور', att_start: 'بداية الحضور', modules: 'الأقسام المفعّلة', plan: 'الباقة', logo: 'الشعار', contract_type: 'نوع العقد', renewal_no: 'رقم التجديد',
  doc_type: 'نوع المستند', doc_no: 'رقم المستند', expiry_date: 'تاريخ الانتهاء', issue_date: 'تاريخ الإصدار', score: 'الدرجة', rating: 'التقييم', direction: 'النوع', method: 'طريقة الدفع' }; window.WAAD_FN = CHG_F;
// stored values people read in words (status-like fields and yes/no)
const CHG_V = { mgmt: 'حسابات الإدارة فقط', pending: 'بانتظار الاعتماد', approved: 'معتمد', rejected: 'مرفوض', draft: 'مسودة', posted: 'مرحّل', paid: 'مدفوع', unpaid: 'غير مدفوع', partial: 'مدفوع جزئيا',
  cancelled: 'ملغى', canceled: 'ملغى', void: 'ملغى', active: 'نشط', inactive: 'موقوف', closed: 'مغلق', open: 'مفتوح', done: 'منجز', new: 'جديد', in_progress: 'قيد التنفيذ', issued: 'صادر',
  sent: 'مرسل', returned: 'مرتجع', expired: 'منتهي', received: 'مستلم', delivered: 'مسلّم', prepared: 'مُعدّ', reviewed: 'تمت مراجعته', withdrawn: 'مسحوب', true: 'نعم', false: 'لا' };
const CHG_UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const CHG_A = { insert: ['إضافة', 'ok'], update: ['تعديل', 'wait'], delete: ['حذف', 'bad'], export: ['تصدير', 'wait'], export_part: ['قراءة جزء من التصدير', 'wait'] };
VIEWS['#/changes'] = async (page, arg, q) => {
  if (!has('owner', 'admin', 'finance')) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }   // 0306: the finance manager reads the finance records only (the server decides)
  const from = (q && q.get('from')) || addDays(today(), -7), to = (q && q.get('to')) || today(), en = (q && q.get('e')) || '', id = (q && q.get('id')) || '';
  // 0303: read a page at a time, newest first, for any period up to a year (the auditor's «one record for a whole year»)
  const PG = 500, args = cur => ({ p_company: S.cid, p_from: from, p_to: to, p_entity: en || null, p_entity_id: id || null, p_before_at: cur ? cur.at : null, p_before_id: cur ? cur.id : null, p_limit: PG });
  const whyOf = async r => { const ids = [...new Set(r.map(x => x.id))]; if (!ids.length || DEMO) return; const w = new Map((await db.rpc('change_reasons', { p_company: S.cid, p_ids: ids }).catch(() => [])).map(x => [x.id, x.reason])); if (w.size) r.forEach(x => { x.reason = w.get(x.id) || ''; }); };   // 0426
  const next = async cur => { const r = await db.rpc('field_changes_page', args(cur)); const last = r[r.length - 1]; await whyOf(r); return { rows: r, cur: r.length ? { at: last.at, id: last.id } : null, more: r.length >= PG }; };
  const [first, em, ms] = await Promise.all([next(null),
    db.get('employees', { company_id: 'eq.' + S.cid, select: 'id,full_name,full_name_en' }).then(r => { const m = {}; r.forEach(e => m[e.id] = e); return m; }).catch(() => ({})),
    db.get('members', { company_id: 'eq.' + S.cid, select: 'user_id,employee_id' }).catch(() => [])]);
  let rows = first.rows, cur = first.cur, more = first.more;
  const who = {}, nm = e => (e ? ((LANG === 'en' && e.full_name_en) || uT(e.full_name)) : '');
  const learn = list => { const ids = new Set(); list.forEach(r => [r.old_value, r.new_value].forEach(v => { const x = String(v || '').replace(/^"|"$/g, ''); if (CHG_UUID.test(x) && !(x in who)) ids.add(x); }));
    if (ids.size) { Object.keys(em).forEach(k => { if (ids.has(k)) who[k] = nm(em[k]); }); ms.forEach(m => { if (ids.has(m.user_id) && em[m.employee_id]) who[m.user_id] = nm(em[m.employee_id]); }); } };
  learn(rows);
  const show = (v, f) => { if (v == null) return '<span class="muted">—</span>';
    const x = String(v).replace(/^"|"$/g, '');
    if (CHG_UUID.test(x)) return who[x] ? `<span class="small" data-nt>${esc(who[x])}</span>` : `<span class="muted small">${esc(tr('سجل مرتبط'))}</span>`;
    if (/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}/.test(x)) return `<span class="num small">${esc(saT(x))}</span>`;
    if (CHG_V[x] && (x === 'true' || x === 'false' || /(status|state)$/.test(f || ''))) return `<span class="small">${esc(tr(CHG_V[x]))}</span>`;
    // a stored list or group of values: the parts people can read, never the raw text of the record
    if (/^[\[{]/.test(x)) { let j = null; try { j = JSON.parse(x); } catch (e) { if (/^(\{"|\[[{"])/.test(x)) j = { cut: 1 }; }   // the server sends the first part of a long one: not readable, so it is said in words
      if (j && typeof j === 'object') { const ok = z => z != null && z !== '' && typeof z !== 'object' && !CHG_UUID.test(z), val = z => CHG_V[z] && typeof z === 'boolean' ? tr(CHG_V[z]) : /^\d{4}-\d{2}-\d{2}T/.test(z) ? saT(z) : String(z);
        const ps = Array.isArray(j) ? j.filter(ok).map(val) : Object.entries(j).filter(([k, z]) => ok(z) && (CHG_F[k] || fieldKnown(k))).map(([k, z]) => (CHG_F[k] ? tr(CHG_F[k]) : fieldTitle(k)) + ': ' + val(z));
        if (ps.length) return `<span class="small" dir="auto" data-nt>${esc(ps.join(LANG === 'en' ? ', ' : '، ').slice(0, 160))}</span>`;
        return Object.keys(j).length ? `<span class="muted small">${esc(tr('بيانات مفصلة في السجل'))}</span>` : '<span class="muted">—</span>'; } }
    return `<span class="small" dir="auto" data-nt>${esc(x.slice(0, 120))}</span>`; };
  const entT = r => CHG_E[r.entity] || CHG_E2[r.entity] ? tr(CHG_E[r.entity] || CHG_E2[r.entity]) : tblTitle(r.entity);
  const cols = [{ t: 'الوقت', h: r => `<span class="num small">${esc(saT(r.at))}</span>` },
    { t: 'بواسطة', h: r => `<span data-nt>${esc(r.actor)}</span>${r.via === 'server' ? ` <span class="badge wait small">${esc(tr('مباشر'))}</span>` : ''}` },
    { t: 'السجل', h: r => `<span class="badge ${CHG_A[r.action] ? CHG_A[r.action][1] : ''}">${esc(tr((CHG_A[r.action] || [r.action])[0]))}</span> <span${CHG_E[r.entity] || CHG_E2[r.entity] ? '' : ' data-nt'}>${esc(entT(r))}</span> <span class="small" data-nt>${esc(r.label || '')}</span>` },
    { t: 'الحقل', h: r => r.field ? (CHG_F[r.field] ? `<span class="small">${esc(tr(CHG_F[r.field]))}</span>` : `<span class="small" data-nt>${esc(fieldTitle(r.field))}</span>`) : '' }, { t: 'قبل التغيير', h: r => r.field ? show(r.old_value, r.field) : '' }, { t: 'بعد التغيير', h: r => r.field ? show(r.new_value, r.field) : '' },
    { t: 'السبب', h: r => r.reason ? `<span class="small" dir="auto" data-nt>${esc(r.reason)}</span>` : '' }, { t: 'عنوان IP', h: r => r.ip ? `<span class="num small" dir="ltr">${esc(r.ip)}</span>` : '' }];
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('سجل تغييرات الحقول'))}</h1><div class="muted">${esc(tr('كل حقل تغيّر في السجلات المهمة: القيمة السابقة والجديدة، ومن غيّرها ومتى ومن أي عنوان. يراه المالك ومدير النظام، ويرى المدير المالي سجلات المالية وحدها. «مباشر» = تغيير من خادم وعد أو قاعدة البيانات دون شاشة.'))}</div></div>
      <form id="chf" class="row" style="gap:6px;flex-wrap:wrap"><input type="date" name="from" value="${from}" aria-label="${esc(tr('من'))}"><input type="date" name="to" value="${to}" aria-label="${esc(tr('إلى'))}">
        <select name="e" aria-label="${esc(tr('السجل'))}"><option value="">${esc(tr('كل السجلات'))}</option>${Object.entries(CHG_E).map(([k, t]) => opt(k, tr(t), en)).join('')}</select><button class="btn">${esc(tr('عرض'))}</button><button type="button" class="btn" id="chx">${esc(tr('تصدير الفترة كاملة'))}</button></form></div>
    <div class="card" id="cht"></div><p class="row" style="gap:8px;align-items:center"><span class="small muted" id="chn"></span><button type="button" class="btn sm" id="chm">${esc(tr('عرض المزيد'))}</button></p>`;
  const draw = () => { $('#cht', page).innerHTML = tbl(cols, rows, { empty: 'لا توجد تغييرات في هذه الفترة' }); $('#chn', page).textContent = tr('المعروض') + ' ' + rows.length.toLocaleString('en'); $('#chm', page).hidden = !more; };
  draw();
  $('#chm', page).onclick = ev => busy(ev.target, async () => { const r = await next(cur); learn(r.rows); rows = rows.concat(r.rows); cur = r.cur; more = r.more; draw(); });
  $('#chf', page).onsubmit = ev => { ev.preventDefault(); const f = formData(ev.target); if (f.to < f.from) return toast(tr('تحقق من التواريخ')); location.hash = `#/changes?from=${f.from}&to=${f.to}&e=${f.e}`; };
  // every change of the period, page after page, into one Excel file (and the access log notes the export)
  $('#chx', page).onclick = ev => busy(ev.target, async () => { try {
    let all = rows.slice(), c = cur, m = more; while (m && all.length < 400000) { const r = await next(c); learn(r.rows); all = all.concat(r.rows); c = r.cur; m = r.more; }
    const txt = (r, k) => dgTxt(cols[k].h(r));
    anSave(xlsxBook([{ name: tr('سجل تغييرات الحقول'), rows: [[...(printLabel() ? [printLabel()] : [])], [tr('الفترة'), from + ' – ' + to], cols.map(c2 => tr(c2.t)), ...all.map(r => cols.map((_, k) => txt(r, k)))] }]), 'waad-changes-' + from + '_' + to + '.xlsx');
    if (typeof accessNote === 'function') accessNote('export', { ref: 'changes', label: tr('سجل تغييرات الحقول') + ' ' + from + ' – ' + to });
  } catch (e) { toast(e.message); } });
};
