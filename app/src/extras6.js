/* Batch 5 of the free gaps (0191): the online store's orders, equipment rental, field service and manufacturing work centres. */

/* ----- 1. online store (no payment) ----- */
VIEWS['#/shoporders'] = async (page, arg, q) => {
  if (!can('sales')) { page.innerHTML = `<p class="muted">${esc(tr('غير مصرح'))}</p>`; return; }
  const rows = await db.get('shop_orders', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 300, select: 'id,company_id,no,name,phone,email,city,address,note,lines,est_total,status,order_id,reason,decided_by,decided_at,created_at,terms_ok_at,deliver_by,delivered_at,return_until,channel_id,ext_no,pay_method,pay_ref,paid_at' }).catch(() => db.get('shop_orders', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 300, select: 'id,company_id,no,name,phone,email,city,address,note,lines,est_total,status,order_id,reason,decided_by,decided_at,created_at,terms_ok_at,deliver_by,delivered_at,return_until,channel_id,ext_no' })).catch(() => db.get('shop_orders', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 300, select: 'id,company_id,no,name,phone,email,city,address,note,lines,est_total,status,order_id,reason,decided_by,decided_at,created_at,terms_ok_at,deliver_by,delivered_at,return_until' })).catch(() => db.get('shop_orders', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 300, select: 'id,company_id,no,name,phone,email,city,address,note,lines,est_total,status,order_id,reason,decided_by,decided_at,created_at' })), st = (q && q.get('s')) || 'new';
  const ls = rows.filter(r => st === 'all' || r.status === st), c = S.company || {};
  const SS = { new: ['جديد', 'wait'], accepted: ['قُبل', 'ok'], rejected: ['رُفض', ''] };
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('طلبات المتجر الإلكتروني'))}</h1><div class="muted">${esc(tr('متجر بسيط بلا دفع إلكتروني: يطلب الزائر الأصناف التي تعرضها، وتقبل الطلب فيصبح أمر بيع، ويُتفق على الدفع والتوصيل كالمعتاد.'))}</div></div><button type="button" class="btn" id="shset">${esc(tr('إعداد المتجر'))}</button></div>
    ${c.shop_key ? '' : `<div class="card"><p>${esc(tr('المتجر غير مفعل. فعّله من «إعداد المتجر» ثم اختر الأصناف المعروضة من شاشة الأصناف («يظهر في المتجر»).'))}</p></div>`}
    <div class="tabs" style="max-width:420px">${[['new', 'الجديدة'], ['accepted', 'المقبولة'], ['all', 'الكل']].map(([k, t]) => `<button type="button" class="${st === k ? 'on' : ''}" data-go="#/shoporders?s=${k}">${esc(tr(t))}</button>`).join('')}</div>
    ${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.no)}</span>` }, { t: 'العميل', h: r => `<b data-nt>${esc(r.name)}</b><div class="small muted" dir="ltr">${esc(r.phone)}</div>${r.ext_no ? `<div class="small"><span class="badge info">${esc(tr('قناة'))}</span> <span class="num">${esc(r.ext_no)}</span></div>` : ''}` }, { t: 'المدينة', h: r => esc(r.city || '—') },
      { t: 'الأصناف', h: r => r.lines.map(l => esc(uN(l.name)) + ' × ' + qtyTxt(l.qty)).join('، ') }, { t: 'التقدير', r: 1, h: r => money(r.est_total) }, { t: 'التاريخ', h: r => x5Time(r.created_at) },
      { t: 'الحالة', h: r => `<span class="badge ${SS[r.status][1]}">${esc(tr(SS[r.status][0]))}</span>` },
      // 0310: the promised delivery date (late in red) and, once delivered, the end of the company's return period
      { t: 'التسليم', h: r => r.delivered_at ? `<span class="badge ok">${esc(tr('سُلّم'))}</span> ${fdate(saT(r.delivered_at).slice(0, 10))}${r.return_until ? `<div class="small muted">${esc(tr('الإرجاع حتى'))} ${fdate(r.return_until)}</div>` : ''}`
        : r.deliver_by ? `<span class="${r.status === 'accepted' && r.deliver_by < today() ? 'bad' : 'muted'} small">${esc(tr('قبل'))} ${fdate(r.deliver_by)}</span>` : '—' }], ls, { empty: 'لا توجد طلبات', onRow: true })}`;
  $('#shset', page).onclick = () => { const base = siteBase(), link = c.shop_key ? base + 'shop.html?k=' + c.shop_key : '';
    const d = modal(tr('إعداد المتجر'), `<label class="row" style="gap:6px"><input type="checkbox" id="shon" style="width:auto" ${c.shop_key ? 'checked' : ''}> ${esc(tr('تفعيل المتجر'))}</label>
      ${field('ملاحظة للزوار (التوصيل، طرق الدفع)', `<textarea id="shnote" rows="2" maxlength="500">${esc(c.shop_note || '')}</textarea>`, 'wide')}
      ${link ? `<p class="small">${esc(tr('رابط متجرك:'))} <a dir="ltr" href="${esc(link)}" target="_blank" rel="noopener">${esc(link)}</a></p>` : ''}
      <p class="small muted">${esc(tr('لا يأخذ وعد أي مبلغ ولا يحفظ بيانات بطاقات. يظهر السعر شاملا الضريبة، والتوفر من رصيد المخزون.'))}</p>`,
      { onOk: async () => { await db.rpc('shop_key_set', { p_company: S.cid, p_on: $('#shon', d).checked, p_note: $('#shnote', d).value }); await loadContext(); toast(tr('تم الحفظ')); route(); } }); };
  bindRows(page, ls, r => { const d = modal(r.no + ' · ' + uN(r.name), `<p><span dir="ltr">${esc(r.phone)}</span>${r.email ? ' · <span dir="ltr">' + esc(r.email) + '</span>' : ''}</p>
      <p class="small">${esc([r.city, r.address].filter(Boolean).join(' · '))}</p>${r.note ? `<p style="white-space:pre-wrap">${esc(uN(r.note))}</p>` : ''}
      <div class="tw"><table><tbody>${r.lines.map(l => `<tr><td>${esc(uN(l.name))}</td><td class="num">${qtyTxt(l.qty)}</td><td class="num">${money(l.price)}</td></tr>`).join('')}</tbody></table></div>
      ${r.status === 'rejected' ? `<p class="small bad">${esc(tr('السبب'))}: ${esc(uN(r.reason) || '')}</p>` : ''}
      ${r.status === 'new' ? `<details><summary class="small">${esc(tr('رفض الطلب'))}</summary>${field('السبب', inp('rs', '', 'maxlength="300"'))}<button type="button" class="btn sm danger" id="shrj">${esc(tr('رفض'))}</button></details>` : ''}
      ${r.order_id ? `<p><a class="btn sm" href="#/orders/${r.order_id}">${esc(tr('أمر البيع'))}</a>${r.status === 'accepted' && !r.delivered_at && 'deliver_by' in r ? ` <button type="button" class="btn sm" id="shdl">${esc(tr('تم التسليم للعميل'))}</button> <a class="btn sm" href="#/consumer?t=del&so=${r.id}">${esc(tr('إبلاغ بتأخر'))}</a>` : ''}${r.status === 'accepted' ? ` <a class="btn sm" href="#/consumer?t=rsc&so=${r.id}">${esc(tr('تسجيل فسخ'))}</a>` : ''}</p>` : ''}
      ${r.terms_ok_at ? `<p class="small muted">${esc(tr('وافق المشتري على الشروط'))} ${x5Time(r.terms_ok_at)}</p>` : ''}${typeof shopPayInfo === 'function' ? shopPayInfo(r) : ''}`,
    { ok: r.status === 'new' ? 'قبول وإنشاء أمر بيع' : 'إغلاق', onOk: async () => { if (r.status !== 'new') return; await db.rpc('shop_order_accept', { p_id: r.id }); toast(tr('أُنشئ أمر البيع')); route(); } });
    if (typeof shopPayBind === 'function') shopPayBind(d, r);   // 0341
    if ($('#shdl', d)) $('#shdl', d).onclick = async () => { try { await db.rpc('shop_order_delivered', { p_id: r.id, p_at: null }); d.close(); toast(tr('سُجّل التسليم')); route(); } catch (e) { toast(e.message); } };
    if ($('#shrj', d)) $('#shrj', d).onclick = async () => { try { await db.rpc('shop_order_reject', { p_id: r.id, p_reason: $('[name=rs]', d).value }); d.close(); route(); } catch (e) { toast(e.message); } }; });
};

/* ----- 2. equipment rental ----- */
VIEWS['#/rentals'] = async (page, arg, q) => {
  if (!can('sales')) { page.innerHTML = `<p class="muted">${esc(tr('غير مصرح'))}</p>`; return; }
  const [assets, rents, parties] = await Promise.all([db.get('rental_assets', { company_id: 'eq.' + S.cid, order: 'code' }), db.get('rentals', { company_id: 'eq.' + S.cid, order: 'start_date.desc', limit: 400 }),
    db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.customer', select: 'id,name', order: 'name' }).catch(() => [])]);
  const am = {}; assets.forEach(a => am[a.id] = a); const pm = {}; parties.forEach(p => pm[p.id] = p.name), td = today();
  const RS = { booked: ['محجوز', 'info'], out: ['لدى العميل', 'wait'], returned: ['أُرجع', 'ok'], cancelled: ['ملغى', ''] };
  const cur = a => rents.find(r => r.asset_id === a.id && ['out', 'booked'].includes(r.status) && r.start_date <= td);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('تأجير المعدات'))}</h1><div class="muted">${esc(tr('معدات تؤجرها باليوم: حجز بلا تعارض، إرجاع يحسب الأيام، وفاتورة مبيعات عادية.'))}</div></div>
      <div class="row" style="gap:6px"><button type="button" class="btn" id="ran">+ ${esc(tr('معدة'))}</button><button type="button" class="btn pri" id="rnn">+ ${esc(tr('عقد تأجير'))}</button></div></div>
    <div class="card"><h2>${esc(tr('المعدات'))}</h2>${tbl([{ t: 'الرمز', h: a => `<span class="num">${esc(a.code)}</span>` }, { t: 'المعدة', h: a => esc(uN(a.name)) }, { t: 'أجرة اليوم', r: 1, h: a => money(a.daily_rate) }, { t: 'التأمين', r: 1, h: a => money(a.deposit) },
      { t: 'الآن', h: a => cur(a) ? `<span class="badge wait">${esc(tr('لدى'))} ${esc(pm[cur(a).party_id] || '')}</span>` : a.active ? `<span class="badge ok">${esc(tr('متاحة'))}</span>` : `<span class="badge">${esc(tr('موقوفة'))}</span>` }], assets, { empty: 'لا توجد معدات' })}</div>
    <div class="card"><h2>${esc(tr('العقود'))}</h2><div id="rnl"></div></div>`;
  const rl = $('#rnl', page);
  rl.innerHTML = tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.no)}</span>` }, { t: 'المعدة', h: r => esc(uN((am[r.asset_id] || {}).name) || '') }, { t: 'العميل', h: r => esc(pm[r.party_id] || '') },
    { t: 'من', h: r => fdate(r.start_date) }, { t: 'إلى', h: r => fdate(r.end_date) + (r.status === 'out' && r.end_date < td ? ` <span class="badge bad">${esc(tr('متأخر'))}</span>` : '') },
    { t: 'المبلغ', r: 1, h: r => r.amount != null ? money(r.amount) : '—' }, { t: 'الحالة', h: r => `<span class="badge ${RS[r.status][1]}">${esc(tr(RS[r.status][0]))}</span>${r.invoice_id ? ' <span class="badge ok">' + esc(tr('فُوتر')) + '</span>' : ''}` }], rents, { empty: 'لا توجد عقود', onRow: true });
  $('#ran', page).onclick = () => modal(tr('معدة جديدة'), `<div class="fg">${field('الرمز', inp('code', '', 'required maxlength="30" dir="ltr"'))}${field('الاسم', inp('name', '', 'required maxlength="120"'))}
      ${field('الرقم التسلسلي', inp('serial', '', 'dir="ltr"'))}${field('أجرة اليوم', inp('rate', '', 'type="number" min="0" step="0.01" required'))}${field('التأمين', inp('dep', '0', 'type="number" min="0" step="0.01"'))}</div>`,
    { onOk: async f => { await db.ins('rental_assets', { company_id: S.cid, code: f.code.trim(), name: f.name.trim(), serial: f.serial || null, daily_rate: +f.rate, deposit: +f.dep || 0 }); route(); } });
  $('#rnn', page).onclick = () => { const live = assets.filter(a => a.active); if (!live.length) return toast(tr('أضف معدة أولا'));
    modal(tr('عقد تأجير'), `<div class="fg">${field('المعدة', `<select name="a">${live.map(a => opt(a.id, a.code + ' · ' + uN(a.name))).join('')}</select>`)}${field('العميل', `<select name="p" required>${parties.map(p => opt(p.id, uN(p.name))).join('')}</select>`)}
      ${field('من', inp('from', td, 'type="date" required'))}${field('إلى', inp('to', td, 'type="date" required'))}${field('أجرة اليوم (فارغ = أجرة المعدة)', inp('rate', '', 'type="number" min="0" step="0.01"'))}</div>`,
      { onOk: async f => { await db.rpc('rental_out', { p_asset: f.a, p_party: f.p, p_from: f.from, p_to: f.to, p_rate: f.rate === '' ? null : +f.rate, p_deposit: null }); toast(tr('تم الحفظ')); route(); } }); };
  bindRows(rl, rents, r => { const a = am[r.asset_id] || {};
    const d = modal(r.no + ' · ' + (uN(a.name) || ''), `<p>${esc(pm[r.party_id] || '')} · ${fdate(r.start_date)} ← ${fdate(r.end_date)} · ${esc(tr('أجرة اليوم'))} ${money(r.daily_rate)} · ${esc(tr('التأمين'))} ${money(r.deposit)}</p>
      ${r.status === 'returned' ? `<p>${esc(tr('أُرجع'))} ${fdate(r.returned_on)} · ${esc(arCount(r.days, 'يوم'))} · ${money(r.amount)}${r.condition ? ' · ' + esc(r.condition) : ''}</p>` : ''}
      ${['out', 'booked'].includes(r.status) ? `<div class="fg">${field('تاريخ الإرجاع', inp('rd', td, 'type="date"'))}${field('حالة المعدة', inp('cond', '', 'maxlength="300"'))}</div>` : ''}
      <p class="small muted">${esc(tr('التأمين مسجل على العقد فقط؛ قبضه وردّه يتمان كالمعتاد في المالية.'))}</p>
      <div class="row" style="gap:6px">${r.status === 'booked' ? `<button type="button" class="btn sm danger" id="rcx">${esc(tr('إلغاء الحجز'))}</button>` : ''}${r.status === 'returned' && !r.invoice_id ? `<button type="button" class="btn sm pri" id="rinv">${esc(tr('إنشاء الفاتورة'))}</button>` : ''}</div>`,
      { ok: ['out', 'booked'].includes(r.status) ? 'تسجيل الإرجاع' : 'إغلاق', onOk: async f => { if (!['out', 'booked'].includes(r.status)) return; const x = await db.rpc('rental_return', { p_id: r.id, p_date: f.rd, p_condition: f.cond });
        toast(tr('سُجّل الإرجاع') + ' · ' + arCount(x.days, 'يوم') + (x.late_days ? ' · ' + tr('تأخير') + ' ' + x.late_days : '')); route(); } });
    if ($('#rcx', d)) $('#rcx', d).onclick = async () => { await db.rpc('rental_cancel', { p_id: r.id }); d.close(); route(); };
    if ($('#rinv', d)) $('#rinv', d).onclick = async () => { try { await db.rpc('rental_invoice', { p_id: r.id }); d.close(); toast(tr('أُنشئت الفاتورة')); route(); } catch (e) { toast(e.message); } }; });
};

/* ----- 3. field service ----- */
const FJ_S = { scheduled: ['مجدولة', 'info'], on_way: ['في الطريق', 'wait'], started: ['بدأت', 'wait'], done: ['أُنجزت', 'ok'], failed: ['تعذرت', 'bad'], cancelled: ['ملغاة', ''] };
const fjBadge = s => `<span class="badge ${FJ_S[s][1]}">${esc(tr(FJ_S[s][0]))}</span>`;
// a technician without signal: the job's moves wait on the phone and are sent in order when the network is back (0194)
const fjqGet = () => { try { return JSON.parse(localStorage.getItem('waad.fjq') || '[]'); } catch (e) { return []; } },
  fjqSet = q => { try { q.length ? localStorage.setItem('waad.fjq', JSON.stringify(q)) : localStorage.removeItem('waad.fjq'); } catch (e) { toast(tr('مساحة الجهاز لا تكفي لحفظ الصورة')); } };
const fjNet = e => netErr(e) || !navigator.onLine || e instanceof TypeError || /Failed to fetch|NetworkError|Load failed|network/i.test(String(e && e.message));
async function fjMove(id, status, p) { try { await db.rpc('field_job_move', { p_id: id, p_status: status, p }); return true; }
  catch (e) { if (!fjNet(e)) throw e; fjqSet([...fjqGet(), { id, status, p }]); toast(tr('لا يوجد اتصال: حُفظ وسيُرسل عند عودة الاتصال')); return false; } }
async function fjqFlush() { const q = fjqGet(); if (!q.length || !navigator.onLine || !S.session) return; const left = [];
  for (const x of q) { try { await db.rpc('field_job_move', { p_id: x.id, p_status: x.status, p: x.p }); } catch (e) { if (fjNet(e)) left.push(x); } } fjqSet(left); }
window.addEventListener('online', () => fjqFlush()); setInterval(() => fjqFlush(), 60000);
const fjMap = j => j.lat != null ? ` <a href="https://www.google.com/maps?q=${+j.lat},${+j.lng}" target="_blank" rel="noopener noreferrer">${esc(tr('الخريطة'))}</a>` : '';
VIEWS['#/fieldjobs'] = async (page, arg, q) => {
  if (!can('sales')) { page.innerHTML = `<p class="muted">${esc(tr('غير مصرح'))}</p>`; return; }
  const [rows, em, parties, tickets] = await Promise.all([db.get('field_jobs', { company_id: 'eq.' + S.cid, order: 'scheduled_at.desc', limit: 400 }), namesMap().catch(() => ({})),
    db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.customer', select: 'id,name,phone', order: 'name' }).catch(() => []),
    db.get('service_tickets', { company_id: 'eq.' + S.cid, status: 'in.(new,open,waiting)', select: 'id,no,subject,party_id', order: 'created_at.desc' }).catch(() => [])]);
  const sks = await db.get('tech_skills', { company_id: 'eq.' + S.cid, active: 'is.true', select: 'id,name', order: 'name' }).catch(() => []);   // 0356
  const pm = {}; parties.forEach(p => pm[p.id] = p); const st = (q && q.get('s')) || 'active';
  const ls = rows.filter(r => st === 'all' || (st === 'active' ? ['scheduled', 'on_way', 'started'].includes(r.status) : r.status === st));
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('الخدمة الميدانية'))}</h1><div class="muted">${esc(tr('زيارات الفنيين عند العملاء: جدولة، تتبع الحالة من جوال الفني، وإثبات الإنجاز بتوقيع العميل أو صورة.'))}</div></div><button class="btn pri" id="fjn">+ ${esc(tr('مهمة'))}</button></div>
    <div class="tabs" style="max-width:420px">${[['active', 'الجارية'], ['done', 'المنجزة'], ['all', 'الكل']].map(([k, t]) => `<button type="button" class="${st === k ? 'on' : ''}" data-go="#/fieldjobs?s=${k}">${esc(tr(t))}</button>`).join('')}</div>
    ${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.no)}</span>` }, { t: 'المهمة', h: r => esc(uT(r.title)) + `<div class="small muted">${esc(uN((pm[r.party_id] || {}).name) || uT(r.contact) || '')}${r.address ? ' · ' + esc(uT(r.address)) : ''}</div>` },
      { t: 'الموعد', h: r => x5Time(r.scheduled_at) }, { t: 'الفني', h: r => esc(uT((em[r.assigned_to] || {}).full_name) || '—') }, { t: 'الحالة', h: r => fjBadge(r.status) }], ls, { empty: 'لا توجد مهام', onRow: true })}`;
  const emps = Object.values(em).filter(e => onJob(e));
  const form = j => { const d = modal(j ? j.no : tr('مهمة ميدانية'), `<div class="fg">${field('المهمة', inp('title', j ? j.title : '', 'required maxlength="200"'), 'wide')}
      ${field('العميل', `<select name="party">${none(j && j.party_id)}${parties.map(p => opt(p.id, uN(p.name), j && j.party_id)).join('')}</select>`)}${field('من تذكرة', `<select name="ticket">${none(j && j.ticket_id)}${tickets.map(t => opt(t.id, t.no + ' · ' + uT(t.subject), j && j.ticket_id)).join('')}</select>`)}
      ${field('جهة التواصل', inp('contact', j ? j.contact || '' : ''))}${field('الجوال', inp('phone', j ? j.phone || '' : '', 'dir="ltr"'))}${field('العنوان', inp('address', j ? j.address || '' : '', 'maxlength="300"'), 'wide')}
      ${field('خط العرض', inp('lat', j && j.lat != null ? j.lat : '', 'type="number" step="0.000001" dir="ltr"'))}${field('خط الطول', inp('lng', j && j.lng != null ? j.lng : '', 'type="number" step="0.000001" dir="ltr"'))}
      ${field('الموعد', inp('at', j ? F56.dayOf(j.scheduled_at) + 'T' + F56.hm(j.scheduled_at) : '', 'type="datetime-local" required'))}${field('الفني', `<select name="assigned">${none(j && j.assigned_to)}${emps.map(e => opt(e.id, uT(e.full_name), j && j.assigned_to)).join('')}</select>`)}
      ${field('المهارة المطلوبة', `<select name="skill">${none(j && j.skill_id)}${sks.map(s => opt(s.id, uN(s.name), j && j.skill_id)).join('')}</select>`)}${field('مدة الزيارة (دقيقة)', inp('dur', j && j.dur_min ? j.dur_min : 60, 'type="number" min="15" max="1440" step="15"'))}
      ${field('قائمة الفحص (سطر لكل بند)', `<textarea name="cl" rows="3">${esc(j ? j.checklist.map(c => c.t).join('\n') : '')}</textarea>`, 'wide')}
      ${j ? `<label class="row small" style="gap:6px"><input type="checkbox" name="cancel" style="width:auto"> ${esc(tr('إلغاء المهمة'))}</label><div class="wide"><button type="button" class="btn sm" id="fjpl">${esc(tr('عنوان العميل المحفوظ وجهازه'))}</button></div>` : ''}</div>`,
    { onOk: async f => { await db.rpc('field_job_save', { p_company: S.cid, p_id: j ? j.id : null, p: { title: f.title, party: f.party, ticket: f.ticket, contact: f.contact, phone: f.phone, address: f.address, lat: f.lat, lng: f.lng,
        at: f.at ? F56.at(saT(f.at).slice(0, 10), f.at.slice(11, 16)) : '', skill: f.skill, dur: f.dur, assigned: f.assigned, checklist: (f.cl || '').split('\n').map(t => ({ t: t.trim() })).filter(c => c.t), status: f.cancel ? 'cancelled' : '' } }); toast(tr('تم الحفظ')); route(); } });
    $('[name=party]', d).onchange = e => { const p = pm[e.target.value]; if (p && !$('[name=phone]', d).value) $('[name=phone]', d).value = p.phone || ''; };
    if ($('#fjpl', d)) $('#fjpl', d).onclick = () => { if (!j.party_id) return toast(tr('اختر العميل واحفظ أولا')); fjPlace(j); }; };
  $('#fjn', page).onclick = () => form(null);
  { const h = $('.head', page), b = document.createElement('a'); b.className = 'btn'; b.href = '#/fieldmap'; b.textContent = tr('خريطة اليوم والمسار'); if (h && h.lastElementChild) h.lastElementChild.before(b); if (h) { const t = document.createElement('a'); t.className = 'btn'; t.href = '#/techboard'; t.textContent = tr('جدول الفنيين'); b.before(t); } }   // 0310
  bindRows(page, ls, j => ['done', 'failed', 'cancelled'].includes(j.status) ? fjView(j, em) : form(j));
};
function fjView(j, em) {
  modal(j.no + ' · ' + uT(j.title), `<p>${fjBadge(j.status)} ${esc(uT((em[j.assigned_to] || {}).full_name) || '')} · ${x5Time(j.done_at || j.scheduled_at)}${fjMap(j)}</p>
    ${j.checklist.length ? `<ul>${j.checklist.map(c => `<li>${c.done ? '✓' : '✗'} ${esc(c.t)}</li>`).join('')}</ul>` : ''}${j.report ? `<p style="white-space:pre-wrap">${esc(j.report)}</p>` : ''}
    ${j.proof_name ? `<p class="small">${esc(tr('اسم العميل'))}: ${esc(j.proof_name)}</p>` : ''}<div class="row" style="gap:10px;flex-wrap:wrap">${j.proof_sign ? `<img src="${esc(j.proof_sign)}" alt="${esc(tr('توقيع العميل'))}" style="max-height:110px;border:1px solid var(--line);border-radius:8px;background:#fff">` : ''}${j.proof_photo ? `<img src="${esc(j.proof_photo)}" alt="${esc(tr('صورة الإنجاز'))}" style="max-height:160px;border-radius:8px">` : ''}</div>`, { ok: 'إغلاق' });
}
// 0310: the job's place from the customer's saved addresses (with coordinates) and the device from his installed base
async function fjPlace(j) {
  const [ads, assets] = await Promise.all([db.get('party_addresses', { party_id: 'eq.' + j.party_id, active: 'eq.true', select: 'id,label,city,district,street,lat,lng' }).catch(() => []), db.get('customer_assets', { party_id: 'eq.' + j.party_id, status: 'eq.active', select: 'id,name,serial' }).catch(() => [])]);
  modal(tr('مكان الزيارة والجهاز'), `<div class="fg">${field('العنوان', `<select name="a">${none(j.address_id)}${ads.map(a => opt(a.id, [a.label, a.city, a.district, a.lat != null ? '📍' : ''].filter(Boolean).join(' · '), j.address_id)).join('')}</select>`)}
      ${field('الجهاز', `<select name="s">${none(j.asset_id)}${assets.map(a => opt(a.id, uN(a.name) + (a.serial ? ' · ' + a.serial : ''), j.asset_id)).join('')}</select>`)}</div>`, {
    onOk: async f => { await db.rpc('field_job_place', { p_job: j.id, p_address: f.a || null, p_asset: f.s || null }); toast(tr('تم الحفظ')); route(); } });
}
// the technician's own jobs, from the phone
VIEWS['#/myjobs'] = async page => {
  if (!S.emp) { page.innerHTML = noEmpNote(); return; }
  const rows = await db.get('field_jobs', { assigned_to: 'eq.' + S.emp, order: 'scheduled_at', limit: 200 });
  const open = rows.filter(r => ['scheduled', 'on_way', 'started'].includes(r.status)), done = rows.filter(r => !open.includes(r)).slice(-20).reverse();
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('مهامي الميدانية'))}</h1><div class="muted">${esc(tr('حدّث حالة الزيارة من موقع العمل، وأنهِها بتوقيع العميل أو صورة.'))}</div></div></div>
    ${open.map(j => `<div class="card"><div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:6px"><b>${esc(j.no)} · ${esc(uT(j.title))}</b>${fjBadge(j.status)}</div>
      <p class="small">${x5Time(j.scheduled_at)}${j.contact ? ' · ' + esc(uT(j.contact)) : ''}${j.phone ? ` · <a dir="ltr" href="tel:${esc(j.phone)}">${esc(j.phone)}</a>` : ''}${j.address ? '<br>' + esc(uT(j.address)) : ''}${fjMap(j)}</p>
      <div class="row" style="gap:6px;flex-wrap:wrap">${j.status === 'scheduled' ? `<button type="button" class="btn sm" data-fm="${j.id}:on_way">${esc(tr('في الطريق'))}</button>` : ''}${j.status !== 'started' ? `<button type="button" class="btn sm" data-fm="${j.id}:started">${esc(tr('بدء العمل'))}</button>` : ''}
        <button type="button" class="btn sm" data-fci="${j.id}">${esc(tr('تسجيل الوصول بالموقع'))}</button><button type="button" class="btn sm pri" data-fd="${j.id}">${esc(tr('إنهاء'))}</button></div>${j.checkin_at ? `<div class="small muted">${esc(tr('سُجّل الوصول'))} ${x5Time(j.checkin_at)}${j.checkin_m != null ? ' · ' + j.checkin_m + ' ' + esc(tr('متر من موقع العميل')) : ''}</div>` : ''}</div>`).join('') || `<div class="card"><p class="muted">${esc(tr('لا مهام مفتوحة'))}</p></div>`}
    ${done.length ? `<div class="card"><h2>${esc(tr('آخر المهام'))}</h2>${done.map(j => `<div class="small">${esc(j.no)} · ${esc(uT(j.title))} ${fjBadge(j.status)}</div>`).join('')}</div>` : ''}`;
  if (fjqGet().length) { const n = document.createElement('div'); n.className = 'card'; n.textContent = tr('بانتظار الإرسال') + ': ' + fjqGet().length; $('.head', page).after(n); fjqFlush(); }
  $$('[data-fm]', page).forEach(b => b.onclick = async () => { const [id, s] = b.dataset.fm.split(':'); try { if (await fjMove(id, s, {})) route(); } catch (e) { toast(e.message); } });
  $$('[data-fd]', page).forEach(b => b.onclick = () => fjFinish(open.find(j => j.id === b.dataset.fd)));
  // 0310: arrival with the phone's position (asked each time; stays inside Waad)
  $$('[data-fci]', page).forEach(b => b.onclick = () => { if (!navigator.geolocation) return toast(tr('الجهاز لا يعطي الموقع'));
    b.disabled = true; navigator.geolocation.getCurrentPosition(async pos => { try { const m = await db.rpc('field_job_checkin', { p_job: b.dataset.fci, p_lat: +pos.coords.latitude.toFixed(6), p_lng: +pos.coords.longitude.toFixed(6) });
      toast(tr('سُجّل الوصول') + (m != null ? ' · ' + m + ' ' + tr('متر من موقع العميل') : '')); route(); } catch (e) { b.disabled = false; toast(e.message); } }, () => { b.disabled = false; toast(tr('لم يُسمح بالموقع')); }, { enableHighAccuracy: true, timeout: 15000 }); });
};
function fjFinish(j) {
  const d = modal(tr('إنهاء المهمة') + ' · ' + j.no, `${j.checklist.length ? `<div>${j.checklist.map((c, i) => `<label class="row small" style="gap:6px;margin:3px 0"><input type="checkbox" data-fc="${i}" style="width:auto" ${c.done ? 'checked' : ''}> ${esc(c.t)}</label>`).join('')}</div>` : ''}
    ${field('ما تم', '<textarea name="rep" rows="3" maxlength="2000" required></textarea>', 'wide')}${field('اسم العميل', inp('n', j.contact || '', 'maxlength="120"'))}
    <label>${esc(tr('توقيع العميل'))}</label><canvas id="fjs" width="600" height="220" style="width:100%;height:160px;border:1px dashed var(--line);border-radius:8px;background:#fff;touch-action:none" aria-label="${esc(tr('توقيع العميل'))}"></canvas>
    <div class="row" style="gap:6px;margin:4px 0 8px"><button type="button" class="btn sm" id="fjc">${esc(tr('مسح التوقيع'))}</button></div>${field('صورة (اختياري)', '<input type="file" id="fjp" accept="image/*" capture="environment">')}
    <details><summary class="small">${esc(tr('تعذر إنجازها؟'))}</summary><button type="button" class="btn sm danger" id="fjf">${esc(tr('تسجيل التعذر (اكتب السبب أعلاه)'))}</button></details>`,
    { ok: 'تم الإنجاز', onOk: async f => { if (!(f.rep || '').trim()) throw new Error(tr('اكتب ما تم')); if (!drawn && !$('#fjp', d).files[0]) throw new Error(tr('أضف توقيع العميل أو صورة'));
      if (await fjMove(j.id, 'done', { report: f.rep, name: f.n, sign: drawn ? cv.toDataURL('image/png') : '', photo: await photo(), checklist: ticks() })) toast(tr('تم الحفظ')); route(); } });
  const cv = $('#fjs', d), cx = cv.getContext('2d'); let drawn = false, down = false; cx.lineWidth = 3; cx.lineCap = 'round'; cx.strokeStyle = '#142039';
  const pt = e => { const r = cv.getBoundingClientRect(); return [(e.clientX - r.left) * cv.width / r.width, (e.clientY - r.top) * cv.height / r.height]; };
  cv.onpointerdown = e => { down = true; cv.setPointerCapture(e.pointerId); const [x, y] = pt(e); cx.beginPath(); cx.moveTo(x, y); };
  cv.onpointermove = e => { if (!down) return; const [x, y] = pt(e); cx.lineTo(x, y); cx.stroke(); drawn = true; };
  cv.onpointerup = cv.onpointercancel = () => { down = false; };
  $('#fjc', d).onclick = () => { cx.clearRect(0, 0, cv.width, cv.height); drawn = false; };
  const ticks = () => $$('[data-fc]', d).map(c => c.checked);
  const photo = async () => { const fl = $('#fjp', d).files[0]; if (!fl) return ''; const img = await new Promise((res, rej) => { const i = new Image(); i.onload = () => res(i); i.onerror = rej; i.src = URL.createObjectURL(fl); });
    const s = Math.min(1, 1100 / Math.max(img.width, img.height)), c = document.createElement('canvas'); c.width = Math.round(img.width * s); c.height = Math.round(img.height * s); c.getContext('2d').drawImage(img, 0, 0, c.width, c.height); return c.toDataURL('image/jpeg', 0.7); };
  $('#fjf', d).onclick = async () => { try { await fjMove(j.id, 'failed', { report: $('[name=rep]', d).value, checklist: ticks() }); d.close(); route(); } catch (e) { showErr($('#merr', d), e); } };
}

/* ----- 4. manufacturing work centres and routings ----- */
VIEWS['#/workcenters'] = async (page, arg, q) => {
  if (!can('stock')) { page.innerHTML = `<p class="muted">${esc(tr('غير مصرح'))}</p>`; return; }
  const [wcs, boms, load, mos] = await Promise.all([db.get('work_centers', { company_id: 'eq.' + S.cid, order: 'code' }), db.get('boms', { company_id: 'eq.' + S.cid, select: 'id,item_id,output_qty' }),
    db.rpc('wc_load', { p_company: S.cid, p_days: 14 }).catch(() => []), db.get('production_orders', { company_id: 'eq.' + S.cid, status: LIVE_MO, order: 'planned_date' }).catch(() => [])]);
  const items = boms.length || mos.length ? await db.get('items', { id: 'in.(' + [...new Set([...boms.map(b => b.item_id), ...mos.map(m => m.item_id)])].join(',') + ')', select: 'id,code,name' }) : []; const im = {}; items.forEach(i => im[i.id] = i); const tpl = await db.get('qc_templates', { company_id: 'eq.' + S.cid, active: 'is.true', select: 'id,name', order: 'name' }).catch(() => []);
  const bsel = (q && q.get('b')) || (boms[0] || {}).id, steps = bsel ? await db.get('routing_steps', { bom_id: 'eq.' + bsel, order: 'seq' }) : [], wm = {}; wcs.forEach(w => wm[w.id] = w);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('مراكز العمل ومسارات التصنيع'))}</h1><div class="muted">${esc(tr('مراحل تصنيع كل صنف على مراكز العمل، وحمل كل مركز من أوامر الإنتاج المفتوحة. هل تُحمّل تكلفة المراحل على المنتج؟ يُحدد في قائمة مكوّناته.'))}</div></div><div class="row"><a class="btn" href="#/mfgplan">${esc(tr('جدول الإنتاج'))}</a><a class="btn" href="#/maintenance">${esc(tr('صيانة الآلات'))}</a><button type="button" class="btn" id="wcn">+ ${esc(tr('مركز عمل'))}</button></div></div>
    <div class="card"><h2>${esc(tr('حمل المراكز خلال 14 يوما'))}</h2>${tbl([{ t: 'المركز', h: x => `<span class="num">${esc(x.code)}</span> ${esc(uN(x.name))}` }, { t: 'الساعات المخططة', r: 1, h: x => String(x.planned_h) }, { t: 'الطاقة', r: 1, h: x => String(x.capacity_h) },
      { t: 'الحمل', h: x => `<div class="hbt" style="min-width:120px"><i style="width:${Math.min(100, n0(x.load_pct))}%;${n0(x.load_pct) > 100 ? 'background:var(--bad,#c0392b)' : ''}"></i></div> <span class="num small">${n0(x.load_pct)}%</span>` }, { t: 'أوامر', r: 1, h: x => String(x.orders) }], load, { empty: 'أضف مراكز العمل أولا' })}</div>
    <div class="card"><div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:6px"><h2 style="margin:0">${esc(tr('مسار التصنيع'))}</h2>${boms.length ? `<div class="row" style="gap:6px"><select id="rsb" aria-label="${esc(tr('الصنف'))}">${boms.map(b => opt(b.id, ((im[b.item_id] || {}).code || '') + ' · ' + (uN((im[b.item_id] || {}).name) || ''), bsel)).join('')}</select><button type="button" class="btn sm pri" id="rsn">+ ${esc(tr('مرحلة'))}</button></div>` : ''}</div>
      ${boms.length ? tbl([{ t: '#', h: s => String(s.seq) }, { t: 'المرحلة', h: s => esc(uN(s.name)) }, { t: 'المركز', h: s => esc(uN((wm[s.work_center_id] || {}).name) || '') }, { t: 'دقائق لكل دفعة', r: 1, h: s => String(+s.minutes) }, { t: 'نقطة فحص', h: s => s.qc_template_id ? `<span class="badge info">${esc(uN((tpl.find(t => t.id === s.qc_template_id) || {}).name) || tr('فحص'))}</span>` : '—' },
        { t: '', h: s => `<button type="button" class="btn sm danger" data-rsx="${s.id}">${esc(tr('حذف'))}</button>` }], steps, { empty: 'لا مراحل بعد' }) : `<p class="muted">${esc(tr('أنشئ قائمة مواد أولا من «التصنيع وخطة المواد».'))}</p>`}</div>
    <div class="card"><h2>${esc(tr('أوامر الإنتاج المفتوحة'))}</h2>${tbl([{ t: 'الأمر', h: m => `<span class="num">${esc(m.no)}</span>` }, { t: 'الصنف', h: m => esc(uN((im[m.item_id] || {}).name) || '') }, { t: 'الكمية', r: 1, h: m => qtyTxt(m.qty) }, { t: 'التاريخ', h: m => fdate(m.planned_date) }], mos, { empty: 'لا أوامر مفتوحة', onRow: true })}</div>`;
  $('#wcn', page).onclick = () => modal(tr('مركز عمل'), `<div class="fg">${field('الرمز', inp('c', '', 'required maxlength="20" dir="ltr"'))}${field('الاسم', inp('n', '', 'required maxlength="80"'))}
      ${field('ساعات العمل في اليوم', inp('h', '8', 'type="number" min="0.5" max="24" step="0.5"'))}${field('تكلفة الساعة', inp('k', '0', 'type="number" min="0" step="0.01"'))}</div>`,
    { onOk: async f => { await db.ins('work_centers', { company_id: S.cid, code: f.c.trim(), name: f.n.trim(), hours_per_day: +f.h, cost_per_hour: +f.k || 0 }); route(); } });
  if ($('#rsb', page)) $('#rsb', page).onchange = e => location.hash = '#/workcenters?b=' + e.target.value;
  if ($('#rsn', page)) $('#rsn', page).onclick = () => { if (!wcs.length) return toast(tr('أضف مركز عمل أولا'));
    modal(tr('مرحلة'), `<div class="fg">${field('الترتيب', inp('s', (steps.length ? Math.max(...steps.map(s => s.seq)) : 0) + 1, 'type="number" min="1" max="99"'))}${field('اسم المرحلة', inp('n', '', 'required maxlength="80"'))}
      ${field('المركز', `<select name="w">${wcs.filter(w => w.active).map(w => opt(w.id, w.code + ' · ' + uN(w.name))).join('')}</select>`)}${field('دقائق لكل دفعة', inp('m', '', 'type="number" min="0.1" step="0.1" required'))}${field('نقطة فحص قبل إنهاء الأمر', `<select name="q"><option value="">${esc(tr('بلا فحص'))}</option>${tpl.map(t => opt(t.id, uN(t.name))).join('')}</select>`)}</div>`,
      { onOk: async f => { await db.ins('routing_steps', { company_id: S.cid, bom_id: bsel, seq: +f.s, name: f.n.trim(), work_center_id: f.w, minutes: +f.m, qc_template_id: f.q || null }); route(); } }); };
  $$('[data-rsx]', page).forEach(b => b.onclick = async () => { await db.del('routing_steps', { id: 'eq.' + b.dataset.rsx }); route(); });
  bindRows(page.querySelectorAll('.card')[2], mos, m => moOps(m, (im[m.item_id] || {}).name || '').catch(e => toast(e.message)));   // 0308: time per employee, check points
};
