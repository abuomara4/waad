void 's';
VIEWS['#/scenarios'] = async (page, arg, q) => {
if (!(can('coa') || can('reports'))) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
const y = +((q && q.get('y')) || today().slice(0, 4)), cmp = await db.rpc('scenario_compare', { p_company: S.cid, p_year: y }), edit = can('coa');
const sc = cmp.scenarios, rows = cmp.rows, sum = (k, id) => rows.reduce((a, r) => a + (r.type === k ? n0(id ? r.sc[id] : r.budget) : 0), 0);
const prof = id => sum('rev', id) - sum('exp', id), act = t => rows.reduce((a, r) => a + (r.type === t ? n0(r.actual) : 0), 0);
page.innerHTML = `<div class="head"><div><h1>${esc(tr('سيناريوهات الموازنة'))}</h1><div class="muted">${esc(tr('بدائل للموازنة (متفائل، متحفظ…) من الموازنة نفسها أو من فعلي السنة الماضية بزيادة أو نقص، ومقارنتها بالفعلي حتى اليوم.'))}</div></div>
      <div class="row" style="gap:6px"><form id="scf" class="row" style="gap:6px"><input type="number" name="y" value="${y}" min="2000" max="2100" style="width:90px" aria-label="${esc(tr('السنة'))}"><button class="btn">${esc(tr('عرض'))}</button></form>${edit ? `<button class="btn pri" id="scn">+ ${esc(tr('سيناريو'))}</button>` : ''}</div></div>
    <div class="grid">${[['الموازنة', prof(null)], ...sc.map(s => [s.name, prof(s.id)]), ['الفعلي حتى اليوم', act('rev') - act('exp')]].map(([t, v]) => `<div class="card kpi"><div class="muted small" data-nt>${esc(tr(t))} · ${esc(tr('صافي الربح'))}</div><div class="v">${money(v)}</div></div>`).join('')}</div>
    <div class="card" id="sct">${tbl([{ t: 'الحساب', h: r => `<span class="num">${esc(r.code)}</span> ${esc(uN(r.name))}` }, { t: 'الموازنة', r: 1, h: r => money(r.budget) },
...sc.map(s => ({ t: s.name, r: 1, h: r => `<span ${edit ? `class="click" data-scl="${s.id}|${r.code}"` : ''}>${money(r.sc[s.id] || 0)}</span>` })), { t: 'الفعلي', r: 1, h: r => money(r.actual) }], rows, { empty: 'لا توجد موازنة ولا سيناريوهات لهذه السنة' })}
      ${sc.length && edit ? `<div class="row" style="gap:6px;margin-top:8px;flex-wrap:wrap"><button class="btn sm" id="sca">+ ${esc(tr('حساب في سيناريو'))}</button>${sc.map(s => `<button class="btn sm danger" data-scd="${s.id}">${esc(tr('حذف'))} ${esc(uN(s.name))}</button>`).join('')}</div>` : ''}</div>`;
$('#scf', page).onsubmit = ev => { ev.preventDefault(); location.hash = '#/scenarios?y=' + formData(ev.target).y; };
if (!edit) return;
$('#scn', page).onclick = () => modal(tr('سيناريو جديد'), `<div class="fg">${field('الاسم', inp('n', '', 'required maxlength="80" placeholder="' + esc(tr('متفائل')) + '"'))}
      ${field('يبدأ من', `<select name="f">${opt('budget', tr('موازنة السنة'))}${opt('actual', tr('فعلي السنة الماضية'))}${opt('empty', tr('فارغ'))}</select>`)}${field('زيادة أو نقص %', inp('p', 0, 'type="number" step="0.1" min="-100" max="1000"'))}</div>`,
{ onOk: async f => { await db.rpc('scenario_create', { p_company: S.cid, p_year: y, p_name: f.n, p_from: f.f, p_pct: +f.p || 0 }); route(); } });
const lineForm = (sid, code) => accounts().then(acc => { const ac = acc.filter(a => (a.type === 'rev' || a.type === 'exp') && !a.is_header);
const d = modal(tr('حساب في سيناريو'), `<div class="fg">${field('السيناريو', `<select name="s">${sc.map(s => opt(s.id, uN(s.name), sid || '')).join('')}</select>`)}${field('الحساب', `<select name="a">${ac.map(a => opt(a.code, a.code + ' · ' + uN(a.name), code || '')).join('')}</select>`)}
      ${field('المبلغ السنوي (يوزع على 12 شهرا)', inp('t', '', 'type="number" step="0.01" min="0" required'))}</div>`, { onOk: async f => { const m = Array(12).fill(Math.round(+f.t / 12 * 100) / 100); m[11] = Math.round((+f.t - m[0] * 11) * 100) / 100;
await db.rpc('scenario_line_set', { p_scenario: f.s, p_account: f.a, p_months: m }); route(); } });
if (code) { const r = rows.find(x => x.code === code); if (r && sid) $('[name=t]', d).value = r.sc[sid] || 0; } });
$('#sca', page) && ($('#sca', page).onclick = () => lineForm());
$$('[data-scl]', page).forEach(x => x.onclick = () => { const [s, c] = x.dataset.scl.split('|'); lineForm(s, c); });
$$('[data-scd]', page).forEach(b => b.onclick = async () => { if (await confirmBox(tr('حذف'), tr('حذف هذا السيناريو؟'))) { await db.rpc('scenario_delete', { p_scenario: b.dataset.scd }); route(); } });
};
const CSAT_K = { invoice: 'فاتورة', ticket: 'تذكرة دعم', delivery: 'تسليم', visit: 'زيارة', other: 'أخرى' };
const csStars = n => n ? '★'.repeat(n) + '☆'.repeat(5 - n) : '—';
VIEWS['#/csat'] = async page => {
if (!can('sales')) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
const from = addDays(today(), -90);
const [s, rows, ps] = await Promise.all([db.rpc('csat_summary', { p_company: S.cid, p_from: from, p_to: today() }), db.get('csat_requests', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 200 }),
db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.customer', order: 'name', select: 'id,name,phone' })]);
const pm = {}; ps.forEach(p => pm[p.id] = p);
page.innerHTML = `<div class="head"><div><h1>${esc(tr('رضا العملاء'))}</h1><div class="muted">${esc(tr('رابط خاص يرسله فريقك للعميل بعد الفاتورة أو التسليم أو الزيارة؛ يقيّم من 1 إلى 5 بدون تسجيل دخول.'))}</div></div><button class="btn pri" id="csn">+ ${esc(tr('طلب تقييم'))}</button></div>
    <div class="grid">${[['نسبة الرضا (4–5)', s.csat == null ? '—' : s.csat + '%'], ['متوسط التقييم', s.avg == null ? '—' : s.avg + ' / 5'], ['طلبات مرسلة', s.sent], ['ردود', s.answered]].map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num">${esc(String(v))}</div></div>`).join('')}</div>
    <div class="card"><div class="small muted">${esc(tr('آخر 90 يوما'))}</div>${[5, 4, 3, 2, 1].map(k => { const c = s.dist[k - 1], m = Math.max(1, ...s.dist); return `<div class="row small" style="gap:8px"><span class="stars" style="width:70px">${csStars(k)}</span><div style="flex:1;height:8px;background:var(--line);border-radius:4px"><div style="width:${Math.round(c / m * 100)}%;height:100%;background:var(--brand-blue,#217FE1);border-radius:4px"></div></div><span class="num">${c}</span></div>`; }).join('')}</div>
    ${tbl([{ t: 'التاريخ', h: r => fdate(saT(r.created_at).slice(0, 10)) }, { t: 'العميل', h: r => esc(uN((pm[r.party_id] || {}).name) || '—') }, { t: 'المرجع', h: r => `${esc(tr(CSAT_K[r.ref_kind]))} <span class="small" data-nt>${esc(r.ref_label || '')}</span>` },
{ t: 'التقييم', h: r => r.score ? `<span class="stars">${csStars(r.score)}</span>` : `<span class="badge wait">${esc(tr('بانتظار الرد'))}</span>` }, { t: 'التعليق', h: r => `<span class="small" data-nt>${esc(r.comment || '')}</span>` }], rows, { empty: 'لا توجد طلبات تقييم', onRow: true })}`;
const share = (t, p, label) => { const url = csatUrl(t), msg = tr('نشكركم على تعاملكم معنا') + (label ? ' (' + label + ')' : '') + '.\n' + tr('يسعدنا تقييمكم لخدمتنا في أقل من دقيقة:') + '\n' + url;
const d = modal(tr('رابط التقييم'), `<input readonly id="csu" value="${esc(url)}" dir="ltr"><div class="row" style="gap:8px;margin-top:10px;flex-wrap:wrap"><button type="button" class="btn" id="csc">${esc(tr('نسخ الرابط'))}</button>${p && p.phone ? waBtn(p.phone, msg, tr('إرسال واتساب'), 'btn wa') : ''}</div>`, { ok: 'إغلاق' });
$('#csc', d).onclick = () => { navigator.clipboard && navigator.clipboard.writeText(url).then(() => toast(tr('نُسخ الرابط'))).catch(() => $('#csu', d).select()); }; };
$('#csn', page).onclick = () => modal(tr('طلب تقييم'), `<div class="fg">${field('العميل', `<select name="p"><option value="">—</option>${ps.map(p => opt(p.id, uN(p.name))).join('')}</select>`)}
      ${field('عن', `<select name="k">${Object.entries(CSAT_K).map(([k, t]) => opt(k, tr(t))).join('')}</select>`)}${field('المرجع (رقم الفاتورة أو التذكرة)', inp('l', '', 'maxlength="120"'))}</div>`,
{ ok: 'إنشاء الرابط', onOk: async f => { const t = await db.rpc('csat_link', { p_company: S.cid, p_kind: f.k, p_ref: null, p_label: f.l || null, p_party: f.p || null }); setTimeout(() => share(t, pm[f.p], f.l), 50); } });
bindRows(page, rows, r => r.score ? null : share(r.token, pm[r.party_id], r.ref_label));
};
const SUBP_E = { 1: 'شهري', 3: 'ربع سنوي', 6: 'نصف سنوي', 12: 'سنوي' }, CSUB_S = { active: ['نشط', 'ok'], paused: ['موقوف مؤقتا', 'wait'], cancelled: ['ملغى', 'bad'] };
VIEWS['#/subscriptions'] = async page => {
if (!can('sales')) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
const [m, plans, subs, ps, items] = await Promise.all([db.rpc('csub_metrics', { p_company: S.cid }), db.get('sub_plans', { company_id: 'eq.' + S.cid, order: 'name' }), db.get('customer_subscriptions', { company_id: 'eq.' + S.cid, order: 'created_at.desc' }),
db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.customer', order: 'name', select: 'id,name' }), db.get('items', { company_id: 'eq.' + S.cid, active: 'is.true', order: 'name', select: 'id,name,sale_price' })]);
const pm = {}; ps.forEach(p => pm[p.id] = p.name); const plm = {}; plans.forEach(p => plm[p.id] = p);
page.innerHTML = `<div class="head"><div><h1>${esc(tr('الاشتراكات'))}</h1><div class="muted">${esc(tr('باقات بأسعار ثابتة تُفوتر تلقائيا كل فترة عبر «الفواتير المتكررة»، مع الإيراد الشهري المتكرر ونسبة الإلغاء.'))}</div></div>
      <div class="row" style="gap:6px"><button class="btn" id="spn">+ ${esc(tr('باقة'))}</button><button class="btn pri" id="csn">+ ${esc(tr('اشتراك'))}</button></div></div>
    <div class="grid">${[['الإيراد الشهري المتكرر (MRR)', money(m.mrr)], ['الإيراد السنوي المتكرر (ARR)', money(m.arr)], ['اشتراكات نشطة', `<span class="num">${m.active}</span>`], ['جديدة آخر 30 يوما', `<span class="num">${m.new_30}</span>`],
['ألغيت آخر 30 يوما', `<span class="num">${m.churned_30}</span>`], ['نسبة الإلغاء (Churn)', m.churn_pct == null ? '—' : `<span class="num">${m.churn_pct}%</span>`]].map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v">${v}</div></div>`).join('')}</div>
    <div class="card" id="spt"><h2>${esc(tr('الباقات'))}</h2>${tbl([{ t: 'الباقة', h: p => `<b data-nt>${esc(p.name)}</b>${p.active ? '' : ` <span class="badge">${esc(tr('موقوفة'))}</span>`}` }, { t: 'السعر', r: 1, h: p => money(p.price) }, { t: 'الفترة', h: p => esc(tr(SUBP_E[p.every_months])) },
{ t: 'المشتركون', r: 1, h: p => `<span class="num">${subs.filter(s => s.plan_id === p.id && s.status === 'active').length}</span>` }], plans, { empty: 'لا توجد باقات', onRow: true })}</div>
    <div class="card" id="cst"><h2>${esc(tr('اشتراكات العملاء'))}</h2>${tbl([{ t: 'العميل', h: s => esc(pm[s.party_id] || '') }, { t: 'الباقة', h: s => esc(uN((plm[s.plan_id] || {}).name) || '') }, { t: 'الكمية', r: 1, h: s => `<span class="num">${+s.qty}</span>` },
{ t: 'البداية', h: s => fdate(s.start_date) }, { t: 'الحالة', h: s => `<span class="badge ${CSUB_S[s.status][1]}">${esc(tr(CSUB_S[s.status][0]))}</span>${s.cancel_reason ? `<div class="small muted" data-nt>${esc(s.cancel_reason)}</div>` : ''}` }], subs, { empty: 'لا توجد اشتراكات', onRow: true })}</div>`;
const planForm = p => modal(p ? tr('تعديل الباقة') : tr('باقة جديدة'), `<div class="fg">${field('اسم الباقة', inp('n', p && p.name, 'required maxlength="80"'))}${field('الصنف أو الخدمة في الفاتورة', `<select name="i" required>${items.map(i => opt(i.id, uN(i.name), p ? p.item_id : '')).join('')}</select>`)}
      ${field('السعر قبل الضريبة', inp('pr', p ? +p.price : '', 'type="number" step="0.01" min="0" required'))}${field('الفترة', `<select name="e">${Object.entries(SUBP_E).map(([k, t]) => opt(k, tr(t), p ? p.every_months : 1)).join('')}</select>`)}
      <label class="row small" style="gap:6px"><input type="checkbox" name="a" style="width:auto" ${!p || p.active ? 'checked' : ''}> ${esc(tr('مفعّلة'))}</label></div>`,
{ onOk: async f => { await db.rpc('sub_plan_save', { p_company: S.cid, p_id: p ? p.id : null, p_name: f.n, p_item: f.i, p_price: +f.pr, p_every: +f.e, p_active: !!f.a }); route(); } });
$('#spn', page).onclick = () => items.length ? planForm(null) : toast(tr('أضف صنف خدمة أولا من «الأصناف»'));
bindRows($('#spt', page), plans, p => planForm(p));
$('#csn', page).onclick = () => { if (!plans.some(p => p.active)) return toast(tr('أضف باقة أولا'));
modal(tr('اشتراك جديد'), `<div class="fg">${field('العميل', `<select name="p" required>${ps.map(p => opt(p.id, uN(p.name))).join('')}</select>`)}${field('الباقة', `<select name="pl">${plans.filter(p => p.active).map(p => opt(p.id, uN(p.name) + ' · ' + moneyN(p.price))).join('')}</select>`)}
      ${field('الكمية', inp('q', 1, 'type="number" min="0.01" step="0.01"'))}${field('أول فاتورة بتاريخ', `<input type="date" name="d" value="${today()}" required>`)}</div>
      <p class="muted small">${esc(tr('تصدر الفواتير من «الفواتير المتكررة» في موعد كل فترة.'))}</p>`, { onOk: async f => { await db.rpc('csub_start', { p_company: S.cid, p_party: f.p, p_plan: f.pl, p_qty: +f.q || 1, p_start: f.d }); toast(tr('بدأ الاشتراك')); route(); } }); };
bindRows($('#cst', page), subs, s => { if (s.status === 'cancelled') return;
const d = modal(tr('الاشتراك') + ' · ' + (pm[s.party_id] || ''), `<p>${esc(uN((plm[s.plan_id] || {}).name) || '')} · ${money(s.price * s.qty)} · ${esc(tr(SUBP_E[(plm[s.plan_id] || {}).every_months] || ''))}</p>
      <div class="row" style="gap:6px">${s.status === 'active' ? `<button type="button" class="btn" id="csp">${esc(tr('إيقاف مؤقت'))}</button>` : `<button type="button" class="btn pri" id="csa">${esc(tr('استئناف'))}</button>`}</div>
      ${field('سبب الإلغاء', inp('r', '', 'maxlength="300"'))}`, { ok: 'إلغاء الاشتراك', onOk: async f => { await db.rpc('csub_status', { p_id: s.id, p_status: 'cancelled', p_reason: f.r }); route(); } });
const st = v => async () => { try { await db.rpc('csub_status', { p_id: s.id, p_status: v, p_reason: null }); d.close(); route(); } catch (e) { toast(e.message); } };
if ($('#csp', d)) $('#csp', d).onclick = st('paused'); if ($('#csa', d)) $('#csa', d).onclick = st('active'); });
};
const bookUrl = t => location.origin + location.pathname + '#/book/' + t;
VIEWS['#/bookings'] = async page => {
if (!can('sales')) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
const [pages, bks] = await Promise.all([db.get('booking_pages', { company_id: 'eq.' + S.cid, order: 'created_at' }), db.get('bookings', { company_id: 'eq.' + S.cid, start_at: 'gte.' + addDays(today(), -7) + 'T00:00:00+03:00', order: 'start_at', limit: 300 })]);
const pg = {}; pages.forEach(p => pg[p.id] = p);
page.innerHTML = `<div class="head"><div><h1>${esc(tr('حجز المواعيد'))}</h1><div class="muted">${esc(tr('صفحة عامة يختار منها عملاؤك وقتا متاحا (استشارة، معاينة، صيانة) بدون تسجيل دخول، وتصل الحجوزات هنا.'))}</div></div><button class="btn pri" id="bkn">+ ${esc(tr('صفحة حجز'))}</button></div>
    <div class="card" id="bkp"><h2>${esc(tr('صفحات الحجز'))}</h2>${tbl([{ t: 'الصفحة', h: p => `<b data-nt>${esc(p.title)}</b>${p.active ? '' : ` <span class="badge">${esc(tr('موقوفة'))}</span>`}` }, { t: 'المدة', h: p => `<span class="num">${p.minutes}</span> ${esc(tr('دقيقة'))}` },
{ t: 'الأيام', h: p => `<span class="small">${p.days.map(x => esc(tr(BK_DOW[x]))).join('، ')}</span>` }, { t: 'الوقت', h: p => `<span class="num">${String(p.from_time).slice(0, 5)}–${String(p.to_time).slice(0, 5)}</span>` },
{ t: '', h: p => `<button class="btn sm" data-bkc="${p.token}">${esc(tr('نسخ الرابط'))}</button>` }], pages, { empty: 'لا توجد صفحات حجز', onRow: true })}</div>
    <div class="card" id="bkl"><h2>${esc(tr('الحجوزات'))}</h2>${tbl([{ t: 'الموعد', h: b => `<span class="num">${esc(saT(b.start_at))}</span>` }, { t: 'الصفحة', h: b => esc(uT((pg[b.page_id] || {}).title) || '') },
{ t: 'الاسم', h: b => `<span data-nt>${esc(b.name)}</span>` }, { t: 'الجوال', h: b => `<span class="num">${esc(b.phone)}</span>` }, { t: 'الحالة', h: b => `<span class="badge ${BK_S[b.status][1]}">${esc(tr(BK_S[b.status][0]))}</span>` }], bks, { empty: 'لا توجد حجوزات', onRow: true })}</div>`;
const form = p => modal(p ? tr('تعديل صفحة الحجز') : tr('صفحة حجز جديدة'), `<div class="fg">${field('العنوان', inp('t', p && p.title, 'required maxlength="120" placeholder="' + esc(tr('استشارة مجانية')) + '"'), 'wide')}${field('ملاحظة للعميل', inp('n', p && p.note, 'maxlength="500"'), 'wide')}
      ${field('مدة الموعد (دقيقة)', inp('m', p ? p.minutes : 30, 'type="number" min="10" max="240"'))}${field('من الساعة', `<input type="time" name="f" value="${p ? String(p.from_time).slice(0, 5) : '09:00'}">`)}${field('إلى الساعة', `<input type="time" name="to" value="${p ? String(p.to_time).slice(0, 5) : '17:00'}">`)}
      ${field('حجوزات في نفس الوقت', inp('c', p ? p.per_slot : 1, 'type="number" min="1" max="20"'))}${field('يتاح الحجز قبل (أيام)', inp('a', p ? p.ahead_days : 30, 'type="number" min="1" max="120"'))}</div>
      <div class="row small" style="gap:10px;flex-wrap:wrap">${BK_DOW.map((x, i) => `<label class="row" style="gap:4px"><input type="checkbox" data-dw="${i}" style="width:auto" ${(p ? p.days : [0, 1, 2, 3, 4]).includes(i) ? 'checked' : ''}> ${esc(tr(x))}</label>`).join('')}</div>
      <label class="row small" style="gap:6px;margin-top:8px"><input type="checkbox" name="ac" style="width:auto" ${!p || p.active ? 'checked' : ''}> ${esc(tr('مفعّلة'))}</label>`,
{ onOk: async (f, d) => { await db.rpc('booking_page_save', { p_company: S.cid, p_id: p ? p.id : null, p: { title: f.t, note: f.n, minutes: +f.m, from: f.f, to: f.to, per_slot: +f.c, ahead: +f.a, active: !!f.ac, days: $$('[data-dw]:checked', d).map(i => +i.dataset.dw) } }); route(); } });
$('#bkn', page).onclick = () => form(null);
bindRows($('#bkp', page), pages, p => form(p));
$$('[data-bkc]', page).forEach(b => b.addEventListener('click', e => { e.stopPropagation(); const u = bookUrl(b.dataset.bkc); navigator.clipboard ? navigator.clipboard.writeText(u).then(() => toast(tr('نُسخ الرابط'))) : prompt('', u); }));
bindRows($('#bkl', page), bks, b => { const d = modal(tr('الحجز'), `<p><b data-nt>${esc(b.name)}</b> · <span class="num">${esc(b.phone)}</span>${b.email ? ' · ' + esc(b.email) : ''}</p><p class="num">${esc(saT(b.start_at))}</p>${b.note ? `<p class="small" data-nt>${esc(b.note)}</p>` : ''}
      <div class="row" style="gap:6px;flex-wrap:wrap">${Object.entries(BK_S).filter(([k]) => k !== b.status).map(([k, t]) => `<button type="button" class="btn sm" data-bs="${k}">${esc(tr(t[0]))}</button>`).join('')}${waBtn(b.phone, tr('مرحبا') + ' ' + b.name + '، ' + tr('نؤكد موعدكم') + ' ' + saT(b.start_at), tr('واتساب'), 'btn sm wa')}</div>`, { ok: 'إغلاق' });
$$('[data-bs]', d).forEach(x => x.onclick = async () => { await db.rpc('booking_status', { p_id: b.id, p_status: x.dataset.bs }); d.close(); route(); }); });
};
VIEWS['#/forecast'] = async () => { location.replace('#/predict/sales'); };
async function salesFcView(page) {
if (!can('sales')) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
const f = await db.rpc('sales_forecast', { p_company: S.cid, p_ahead: 6 }), all = f.history.map(h => +h.sales).concat(f.forecast.map(x => +x.trend + +x.pipeline)), mx = Math.max(1, ...all);
const bar = (v, c) => `<div style="height:${Math.max(2, Math.round(v / mx * 140))}px;background:${c};border-radius:4px 4px 0 0"></div>`;
page.innerHTML = `<div class="head"><div><h1>${esc(tr('توقعات المبيعات'))}</h1><div class="muted">${esc(tr('خط اتجاه لصافي مبيعات آخر 12 شهرا، مع الفرص المفتوحة في إدارة العملاء مرجحة باحتمال الفوز حسب تاريخ الإغلاق المتوقع. تقدير للتخطيط وليس رقما مضمونا.'))}</div></div></div>
    <div class="grid">${[['مبيعات هذا الشهر حتى اليوم', f.this_month], ['الشهر القادم (اتجاه + فرص)', f.forecast[0] ? +f.forecast[0].trend + +f.forecast[0].pipeline : 0], ['قيمة الفرص المفتوحة', f.pipeline_open], ['فرص تجاوزت تاريخ الإغلاق', f.pipeline_late]].map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v">${money(v)}</div></div>`).join('')}</div>
    <div class="card"><div style="display:grid;grid-template-columns:repeat(${all.length},minmax(0,1fr));gap:4px;align-items:end;height:150px">${f.history.map(h => `<div title="${esc(h.month)}">${bar(+h.sales, 'var(--brand-blue,#217FE1)')}</div>`).join('')}${f.forecast.map(x => `<div title="${esc(x.month)}">${bar(+x.pipeline, '#C9B27B')}${bar(+x.trend, 'color-mix(in srgb,var(--brand-blue,#217FE1) 40%,transparent)')}</div>`).join('')}</div>
      <div style="display:grid;grid-template-columns:repeat(${all.length},minmax(0,1fr));gap:4px" class="small muted num">${f.history.concat(f.forecast).map(h => `<div class="barlbl">${esc(h.month.slice(2))}</div>`).join('')}</div>
      <div class="row small" style="gap:12px;margin-top:6px;flex-wrap:wrap"><span><span style="display:inline-block;width:10px;height:10px;background:var(--brand-blue,#217FE1)"></span> ${esc(tr('الفعلي'))}</span><span><span style="display:inline-block;width:10px;height:10px;background:color-mix(in srgb,var(--brand-blue,#217FE1) 40%,transparent)"></span> ${esc(tr('خط الاتجاه'))}</span><span><span style="display:inline-block;width:10px;height:10px;background:#C9B27B"></span> ${esc(tr('الفرص المرجحة'))}</span></div></div>
    <div class="card" id="fct">${tbl([{ t: 'الشهر', h: x => `<span class="num">${esc(x.month)}</span>` }, { t: 'خط الاتجاه', r: 1, h: x => money(x.trend) }, { t: 'الفرص المرجحة', r: 1, h: x => money(x.pipeline) }, { t: 'المتوقع', r: 1, h: x => `<b>${money(+x.trend + +x.pipeline)}</b>` }], f.forecast, {})}</div>`;
};
async function dnDeliveryBox(n) {
const mgr = can('sales') || can('stock'), em = mgr ? await namesMap() : {};
const live = Object.values(em).filter(e => !e.end_date || e.end_date >= today());
return `<div class="card" id="dnd"><h2>${esc(tr('التوصيل'))} <span class="badge ${DST[n.dstatus][1]}">${esc(tr(DST[n.dstatus][0]))}</span></h2>
    ${mgr && n.status !== 'void' && n.dstatus !== 'delivered' ? `<div class="row" style="gap:6px;flex-wrap:wrap">${field('المندوب', `<select id="dndr"><option value="">—</option>${live.map(e => opt(e.id, uT(e.full_name), n.driver_id || '')).join('')}</select>`)}<button type="button" class="btn sm" id="dnda">${esc(tr('تعيين'))}</button><button type="button" class="btn sm pri" id="dndp">${esc(tr('تسجيل التسليم'))}</button></div>` : n.driver_id && em[n.driver_id] ? `<p>${esc(tr('المندوب'))}: ${esc(uT(em[n.driver_id].full_name))}</p>` : ''}
    ${n.dstatus === 'delivered' ? `<p>${esc(tr('المستلم'))}: <b data-nt>${esc(n.proof_name || '')}</b> · <span class="num">${esc(saT(n.delivered_at))}</span>${n.proof_lat ? ` · <a href="https://www.google.com/maps?q=${+n.proof_lat},${+n.proof_lng}" target="_blank" rel="noopener noreferrer">${esc(tr('الموقع'))}</a>` : ''}</p>
      <div class="row" style="gap:10px;flex-wrap:wrap">${n.proof_sign ? `<\u0069mg src="${esc(n.proof_sign)}" alt="${esc(tr('توقيع المستلم'))}" style="max-height:110px;border:1px solid var(--line);border-radius:8px;background:#fff">` : ''}${n.proof_photo ? `<\u0069mg src="${esc(n.proof_photo)}" alt="${esc(tr('صورة التسليم'))}" style="max-height:160px;border-radius:8px">` : ''}</div>` : ''}
    ${n.dstatus === 'failed' ? `<p class="bad small">${esc(tr('سبب التعذر'))}: <span data-nt>${esc(n.fail_reason || '')}</span></p>` : ''}</div>`;
}
VIEWS['#/mydeliveries'] = async page => {
const rows = await db.rpc('my_deliveries', { p_company: S.cid });
page.innerHTML = `<div class="head"><div><h1>${esc(tr('توصيلاتي'))}</h1><div class="muted">${esc(tr('الطلبات المسندة لك للتوصيل. عند التسليم سجّل اسم المستلم وتوقيعه أو صورة.'))}</div></div></div>
    ${rows.length ? rows.map(r => `<div class="card"><div class="row" style="justify-content:space-between;flex-wrap:wrap"><b><span class="num">${esc(r.no)}</span> · <span data-nt>${esc(r.customer)}</span></b><span class="badge ${DST[r.status][1]}">${esc(tr(DST[r.status][0]))}</span></div>
      <div class="small muted">${r.contact ? `<b>${esc(uT(r.contact))}</b> · ` : ''}${r.address ? esc(uN(r.address)) + ' · ' : ''}${r.phone ? `<a href="tel:${esc(r.phone)}" class="num">${esc(r.phone)}</a>` : ''}${r.lat != null ? mapLink(r) : ''}${r.anote ? `<div>${esc(r.anote)}</div>` : ''}</div>
      <ul class="small" style="margin:6px 0">${r.lines.map(l => `<li><span data-nt>${esc(l.item)}</span> × <span class="num">${+l.qty}</span></li>`).join('')}</ul>
      ${r.status !== 'delivered' ? `<button class="btn pri" data-pf="${r.id}">${esc(tr('تسجيل التسليم'))}</button>` : ''}${r.fail ? `<div class="small bad">${esc(r.fail)}</div>` : ''}</div>`).join('') : `<div class="note">${esc(tr('لا توجد توصيلات مسندة لك'))}</div>`}`;
$$('[data-pf]', page).forEach(b => b.onclick = () => proofForm(b.dataset.pf));
if (typeof myDelivScm === 'function') myDelivScm(page, rows).catch(() => {});   
};
