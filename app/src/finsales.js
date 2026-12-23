/* ===== finance and sales batch (0163): cheque printing, budget scenarios, CSAT, subscriptions, booking link, sales forecast, delivery proof ===== */

/* ----- 8. cheque printing: the company's bank cheque layout in mm, amount in words (words.js) ----- */
const CHQ_DEF = { w: 180, h: 80, lang: 'ar', size: 12, date: [130, 12], payee: [20, 27, 140], words: [20, 38, 140], amount: [135, 50, 40] };
const CHQ_F = [['date', 'التاريخ'], ['payee', 'اسم المستفيد'], ['words', 'المبلغ كتابة'], ['amount', 'المبلغ رقما']];
const chqLayout = () => Object.assign({}, CHQ_DEF, (S.company || {}).cheque_layout || {});
function chequeSheet(c, payee, L) {
  const n = document.createElement('div'), d = String(c.due_date || '').replace(/-/g, '/'), words = L.lang === 'en' ? AW.enMoney(c.amount) : AW.arMoney(c.amount);
  const at = (k, txt, dir) => { const p = L[k] || CHQ_DEF[k]; return `<div style="position:absolute;left:${+p[0]}mm;top:${+p[1]}mm;${p[2] ? `width:${+p[2]}mm;` : ''}direction:${dir};text-align:${dir === 'rtl' ? 'right' : 'left'};white-space:nowrap;overflow:hidden">${esc(txt)}</div>`; };
  n.innerHTML = `<div style="position:relative;width:${+L.w}mm;height:${+L.h}mm;font-size:${+L.size}pt;font-family:inherit">${at('date', d, 'ltr')}${at('payee', payee, L.lang === 'en' ? 'ltr' : 'rtl')}${at('words', words, L.lang === 'en' ? 'ltr' : 'rtl')}${at('amount', '**' + moneyN(c.amount) + '**', 'ltr')}</div>`;
  return n.firstElementChild;
}
function chequePrintBtn(d, c, partyName) {
  if (c.direction !== 'out' || c.status === 'cancelled' || !can('purch')) return;
  const box = document.createElement('div'); box.className = 'row'; box.style.cssText = 'gap:6px;margin-top:10px;flex-wrap:wrap';
  box.innerHTML = `<button type="button" class="btn" id="cqp">🖨 ${esc(tr('طباعة الشيك'))}</button><button type="button" class="btn sm" id="cql">${esc(tr('إعداد شكل الشيك'))}</button>${c.printed_at ? `<span class="small muted">${esc(tr('طُبع'))} ${fdate(String(c.printed_at).slice(0, 10))}</span>` : ''}`;
  ($('.db', d) || d).insertBefore(box, $('#merr', d));
  $('#cqp', box).onclick = () => { const payee = c.payee_name || partyName || ''; d.close();
    modal(tr('طباعة الشيك'), `${field('اسم المستفيد كما يُكتب على الشيك', inp('p', payee, 'required maxlength="150"'))}<p class="small">${esc(tr('المبلغ'))}: <b>${money(c.amount)}</b><br>${esc(AW.arMoney(c.amount))}</p>
      <p class="muted small">${esc(tr('ضع الشيك في الطابعة بنفس اتجاه التجربة. يُطبع بالمقاس المحدد في «إعداد شكل الشيك».'))}</p>`, { ok: 'طباعة', onOk: async f => {
        await db.rpc('cheque_printed', { p_id: c.id, p_payee: f.p }); const L = chqLayout();
        printWith(chequeSheet(c, f.p, L), `@page{size:${+L.w}mm ${+L.h}mm;margin:0}`); } }); };
  $('#cql', box).onclick = () => { d.close(); chequeLayoutForm(c, partyName); };
}
function chequeLayoutForm(c, partyName) {
  const L = chqLayout(), num = (n, v, ex = '') => `<input type="number" name="${n}" value="${esc(v)}" step="0.5" min="0" max="400" style="width:80px" ${ex}>`;
  const d = modal(tr('إعداد شكل الشيك'), `<p class="muted small">${esc(tr('قِس بالمسطرة من الحافة اليسرى والعليا لشيك بنكك (بالمليمتر)، ثم اطبع تجربة على ورقة عادية وضعها فوق الشيك.'))}</p>
    <div class="fg">${field('عرض الشيك (مم)', num('w', L.w))}${field('ارتفاع الشيك (مم)', num('h', L.h))}${field('حجم الخط', num('size', L.size, 'max="20"'))}
      ${field('لغة الكتابة', `<select name="lang">${opt('ar', 'العربية', L.lang)}${opt('en', 'English', L.lang)}</select>`)}</div>
    <div class="tw"><table><thead><tr><th>${esc(tr('الحقل'))}</th><th>${esc(tr('من اليسار'))}</th><th>${esc(tr('من الأعلى'))}</th><th>${esc(tr('العرض'))}</th></tr></thead><tbody>
      ${CHQ_F.map(([k, t]) => `<tr><td>${esc(tr(t))}</td><td>${num(k + '_x', L[k][0])}</td><td>${num(k + '_y', L[k][1])}</td><td>${num(k + '_w', L[k][2] || 0)}</td></tr>`).join('')}</tbody></table></div>
    <button type="button" class="btn sm" id="cqt" style="margin-top:8px">${esc(tr('طباعة تجربة'))}</button>`, { onOk: async f => { await db.rpc('cheque_layout_set', { p_company: S.cid, p_layout: read(f) }); S.company.cheque_layout = read(f); toast(tr('تم الحفظ')); } });
  const read = f => { const o = { w: +f.w, h: +f.h, size: +f.size, lang: f.lang }; CHQ_F.forEach(([k]) => o[k] = [+f[k + '_x'], +f[k + '_y'], +f[k + '_w'] || 0]); return o; };
  $('#cqt', d).onclick = () => { const L2 = read(formData($('#mform', d))); printWith(chequeSheet(c || { due_date: today(), amount: 1250.5 }, partyName || tr('اسم المستفيد'), L2), `@page{size:${L2.w}mm ${L2.h}mm;margin:0}`); };
}

/* ----- 9. budget scenarios ----- */
VIEWS['#/scenarios'] = async (page, arg, q) => {
  if (!(can('coa') || can('reports'))) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const y = +((q && q.get('y')) || today().slice(0, 4)), cmp = await db.rpc('scenario_compare', { p_company: S.cid, p_year: y }), edit = can('coa');
  const sc = cmp.scenarios, rows = cmp.rows, sum = (k, id) => rows.reduce((a, r) => a + (r.type === k ? n0(id ? r.sc[id] : r.budget) : 0), 0);
  const prof = id => sum('rev', id) - sum('exp', id), act = t => rows.reduce((a, r) => a + (r.type === t ? n0(r.actual) : 0), 0);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('سيناريوهات الموازنة'))}</h1><div class="muted">${esc(tr('بدائل للموازنة (متفائل، متحفظ…) من الموازنة نفسها أو من فعلي السنة الماضية بزيادة أو نقص، ومقارنتها بالفعلي حتى اليوم.'))}</div></div>
      <div class="row" style="gap:6px"><form id="scf" class="row" style="gap:6px"><input type="number" name="y" value="${y}" min="2000" max="2100" style="width:90px" aria-label="${esc(tr('السنة'))}"><button class="btn">${esc(tr('عرض'))}</button></form>${edit ? `<button class="btn pri" id="scn">+ ${esc(tr('سيناريو'))}</button>` : ''}</div></div>
    <div class="grid">${[['الموازنة', prof(null)], ...sc.map(s => [s.name, prof(s.id)]), ['الفعلي حتى اليوم', act('rev') - act('exp')]].map(([t, v]) => `<div class="card kpi"><div class="muted small" data-nt>${esc(tr(t))} · ${esc(tr('صافي الربح'))}</div><div class="v">${money(v)}</div></div>`).join('')}</div>
    <div class="card" id="sct">${tbl([{ t: 'الحساب', h: r => `<span class="num">${esc(r.code)}</span> ${esc(r.name)}` }, { t: 'الموازنة', r: 1, h: r => money(r.budget) },
      ...sc.map(s => ({ t: s.name, r: 1, h: r => `<span ${edit ? `class="click" data-scl="${s.id}|${r.code}"` : ''}>${money(r.sc[s.id] || 0)}</span>` })), { t: 'الفعلي', r: 1, h: r => money(r.actual) }], rows, { empty: 'لا توجد موازنة ولا سيناريوهات لهذه السنة' })}
      ${sc.length && edit ? `<div class="row" style="gap:6px;margin-top:8px;flex-wrap:wrap"><button class="btn sm" id="sca">+ ${esc(tr('حساب في سيناريو'))}</button>${sc.map(s => `<button class="btn sm danger" data-scd="${s.id}">${esc(tr('حذف'))} ${esc(s.name)}</button>`).join('')}</div>` : ''}</div>`;
  $('#scf', page).onsubmit = ev => { ev.preventDefault(); location.hash = '#/scenarios?y=' + formData(ev.target).y; };
  if (!edit) return;
  $('#scn', page).onclick = () => modal(tr('سيناريو جديد'), `<div class="fg">${field('الاسم', inp('n', '', 'required maxlength="80" placeholder="' + esc(tr('متفائل')) + '"'))}
      ${field('يبدأ من', `<select name="f">${opt('budget', tr('موازنة السنة'))}${opt('actual', tr('فعلي السنة الماضية'))}${opt('empty', tr('فارغ'))}</select>`)}${field('زيادة أو نقص %', inp('p', 0, 'type="number" step="0.1" min="-100" max="1000"'))}</div>`,
    { onOk: async f => { await db.rpc('scenario_create', { p_company: S.cid, p_year: y, p_name: f.n, p_from: f.f, p_pct: +f.p || 0 }); route(); } });
  const lineForm = (sid, code) => accounts().then(acc => { const ac = acc.filter(a => (a.type === 'rev' || a.type === 'exp') && !a.is_header);
    const d = modal(tr('حساب في سيناريو'), `<div class="fg">${field('السيناريو', `<select name="s">${sc.map(s => opt(s.id, s.name, sid || '')).join('')}</select>`)}${field('الحساب', `<select name="a">${ac.map(a => opt(a.code, a.code + ' · ' + a.name, code || '')).join('')}</select>`)}
      ${field('المبلغ السنوي (يوزع على 12 شهرا)', inp('t', '', 'type="number" step="0.01" min="0" required'))}</div>`, { onOk: async f => { const m = Array(12).fill(Math.round(+f.t / 12 * 100) / 100); m[11] = Math.round((+f.t - m[0] * 11) * 100) / 100;
        await db.rpc('scenario_line_set', { p_scenario: f.s, p_account: f.a, p_months: m }); route(); } });
    if (code) { const r = rows.find(x => x.code === code); if (r && sid) $('[name=t]', d).value = r.sc[sid] || 0; } });
  $('#sca', page) && ($('#sca', page).onclick = () => lineForm());
  $$('[data-scl]', page).forEach(x => x.onclick = () => { const [s, c] = x.dataset.scl.split('|'); lineForm(s, c); });
  $$('[data-scd]', page).forEach(b => b.onclick = async () => { if (await confirmBox(tr('حذف'), tr('حذف هذا السيناريو؟'))) { await db.rpc('scenario_delete', { p_scenario: b.dataset.scd }); route(); } });
};

/* ----- 10. customer satisfaction ----- */
const CSAT_K = { invoice: 'فاتورة', ticket: 'تذكرة دعم', delivery: 'تسليم', visit: 'زيارة', other: 'أخرى' };
const csStars = n => n ? '★'.repeat(n) + '☆'.repeat(5 - n) : '—';
const csatUrl = t => location.origin + location.pathname + '#/csat/' + t;
VIEWS['#/csat'] = async page => {
  if (!can('sales')) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const from = addDays(today(), -90);
  const [s, rows, ps] = await Promise.all([db.rpc('csat_summary', { p_company: S.cid, p_from: from, p_to: today() }), db.get('csat_requests', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 200 }),
    db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.customer', order: 'name', select: 'id,name,phone' })]);
  const pm = {}; ps.forEach(p => pm[p.id] = p);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('رضا العملاء'))}</h1><div class="muted">${esc(tr('رابط خاص يرسله فريقك للعميل بعد الفاتورة أو التسليم أو الزيارة؛ يقيّم من 1 إلى 5 بدون تسجيل دخول.'))}</div></div><button class="btn pri" id="csn">+ ${esc(tr('طلب تقييم'))}</button></div>
    <div class="grid">${[['نسبة الرضا (4–5)', s.csat == null ? '—' : s.csat + '%'], ['متوسط التقييم', s.avg == null ? '—' : s.avg + ' / 5'], ['طلبات مرسلة', s.sent], ['ردود', s.answered]].map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num">${esc(String(v))}</div></div>`).join('')}</div>
    <div class="card"><div class="small muted">${esc(tr('آخر 90 يوما'))}</div>${[5, 4, 3, 2, 1].map(k => { const c = s.dist[k - 1], m = Math.max(1, ...s.dist); return `<div class="row small" style="gap:8px"><span style="width:70px;color:#C9B27B">${csStars(k)}</span><div style="flex:1;height:8px;background:var(--line);border-radius:4px"><div style="width:${Math.round(c / m * 100)}%;height:100%;background:var(--brand-blue,#217FE1);border-radius:4px"></div></div><span class="num">${c}</span></div>`; }).join('')}</div>
    ${tbl([{ t: 'التاريخ', h: r => fdate(String(r.created_at).slice(0, 10)) }, { t: 'العميل', h: r => esc((pm[r.party_id] || {}).name || '—') }, { t: 'المرجع', h: r => `${esc(tr(CSAT_K[r.ref_kind]))} <span class="small" data-nt>${esc(r.ref_label || '')}</span>` },
      { t: 'التقييم', h: r => r.score ? `<span style="color:#C9B27B">${csStars(r.score)}</span>` : `<span class="badge wait">${esc(tr('بانتظار الرد'))}</span>` }, { t: 'التعليق', h: r => `<span class="small" data-nt>${esc(r.comment || '')}</span>` }], rows, { empty: 'لا توجد طلبات تقييم', onRow: true })}`;
  const share = (t, p, label) => { const url = csatUrl(t), msg = tr('نشكركم على تعاملكم معنا') + (label ? ' (' + label + ')' : '') + '.\n' + tr('يسعدنا تقييمكم لخدمتنا في أقل من دقيقة:') + '\n' + url;
    const d = modal(tr('رابط التقييم'), `<input readonly id="csu" value="${esc(url)}" dir="ltr"><div class="row" style="gap:8px;margin-top:10px;flex-wrap:wrap"><button type="button" class="btn" id="csc">${esc(tr('نسخ الرابط'))}</button>${p && p.phone ? waBtn(p.phone, msg, tr('إرسال واتساب'), 'btn wa') : ''}</div>`, { ok: 'إغلاق' });
    $('#csc', d).onclick = () => { navigator.clipboard && navigator.clipboard.writeText(url).then(() => toast(tr('نُسخ الرابط'))).catch(() => $('#csu', d).select()); }; };
  $('#csn', page).onclick = () => modal(tr('طلب تقييم'), `<div class="fg">${field('العميل', `<select name="p"><option value="">—</option>${ps.map(p => opt(p.id, p.name)).join('')}</select>`)}
      ${field('عن', `<select name="k">${Object.entries(CSAT_K).map(([k, t]) => opt(k, tr(t))).join('')}</select>`)}${field('المرجع (رقم الفاتورة أو التذكرة)', inp('l', '', 'maxlength="120"'))}</div>`,
    { ok: 'إنشاء الرابط', onOk: async f => { const t = await db.rpc('csat_link', { p_company: S.cid, p_kind: f.k, p_ref: null, p_label: f.l || null, p_party: f.p || null }); setTimeout(() => share(t, pm[f.p], f.l), 50); } });
  bindRows(page, rows, r => r.score ? null : share(r.token, pm[r.party_id], r.ref_label));
};
const csatToken = () => (location.hash.match(/^#\/csat\/([0-9a-f]{64})/) || [])[1] || null;
async function csatPublicView(token) {
  document.title = tr('تقييم الخدمة') + ' · ' + tr('وعد');
  $('#app').innerHTML = `<div class="portal"><div class="muted">${esc(tr('جاري التحميل…'))}</div></div>`;
  let o = null; try { o = await db.rpc('csat_view', { p_token: token }); } catch (e) { o = null; }
  const box = $('.portal');
  if (!o) { box.innerHTML = `<div class="card"><h2>${esc(tr('الرابط غير صالح'))}</h2></div>`; return; }
  box.innerHTML = `<div class="phead"><div>${o.logo ? `<img src="${esc(o.logo)}" alt="" style="max-height:48px">` : ''}<h1>${esc(o.company)}</h1>${o.ref ? `<div class="small muted" data-nt>${esc(o.ref)}</div>` : ''}</div><button class="btn sm" id="plg">${LANG === 'en' ? 'العربية' : 'English'}</button></div>
    <div class="card" style="text-align:center">${o.answered ? `<h2>${esc(tr('شكرا، وصلنا تقييمك'))}</h2>${o.nps && !o.nps_done && !o.expired ? `<p>${esc(tr('ما احتمال أن توصي بنا لصديق أو زميل؟'))}</p>
      <div class="row" id="csn" style="justify-content:center;gap:4px;flex-wrap:wrap" role="group" aria-label="${esc(tr('من 0 إلى 10'))}">${[0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10].map(k => `<button type="button" class="btn sm" data-n="${k}">${k}</button>`).join('')}</div>
      <div class="small muted">0 ${esc(tr('مستبعد تماما'))} · 10 ${esc(tr('بالتأكيد'))}</div>` : ''}` : o.expired ? `<h2>${esc(tr('انتهت صلاحية الرابط'))}</h2>` : `<h2>${esc(tr('ما مدى رضاك عن خدمتنا؟'))}</h2>
      <div class="row" id="csr" style="justify-content:center;gap:6px;margin:14px 0" role="radiogroup" aria-label="${esc(tr('التقييم'))}">${[1, 2, 3, 4, 5].map(k => `<button type="button" class="btn" data-s="${k}" role="radio" aria-checked="false" aria-label="${k}" style="font-size:24px;color:#C9B27B">☆</button>`).join('')}</div>
      ${field('تعليقك (اختياري)', '<textarea id="csm" rows="3" maxlength="1000"></textarea>')}<button class="btn pri" id="css" style="margin-top:10px" disabled>${esc(tr('إرسال التقييم'))}</button>`}</div>
    <p class="small muted" style="text-align:center">${esc(tr('نظام وعد'))}</p>`;
  $('#plg').onclick = () => { setLang(LANG === 'en' ? 'ar' : 'en'); csatPublicView(token); };
  let sc = 0; $$('[data-s]', box).forEach(b => b.onclick = () => { sc = +b.dataset.s; $$('[data-s]', box).forEach(x => { const on = +x.dataset.s <= sc; x.textContent = on ? '★' : '☆'; x.setAttribute('aria-checked', String(+x.dataset.s === sc)); }); $('#css').disabled = false; });
  if ($('#css')) $('#css').onclick = () => busy($('#css'), async () => { try { await db.rpc('csat_answer', { p_token: token, p_score: sc, p_comment: $('#csm').value || null }); csatPublicView(token); } catch (e) { toast(e.message); } });
  $$('[data-n]', box).forEach(b => b.onclick = () => busy(b, async () => { try { await db.rpc('csat_nps', { p_token: token, p_nps: +b.dataset.n }); $('#csn').outerHTML = `<p>${esc(tr('شكرا لرأيك'))}</p>`; } catch (e) { toast(e.message); } }));   // 0290 NPS
}

/* ----- 11. subscription billing ----- */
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
    <div class="card" id="cst"><h2>${esc(tr('اشتراكات العملاء'))}</h2>${tbl([{ t: 'العميل', h: s => esc(pm[s.party_id] || '') }, { t: 'الباقة', h: s => esc((plm[s.plan_id] || {}).name || '') }, { t: 'الكمية', r: 1, h: s => `<span class="num">${+s.qty}</span>` },
      { t: 'البداية', h: s => fdate(s.start_date) }, { t: 'الحالة', h: s => `<span class="badge ${CSUB_S[s.status][1]}">${esc(tr(CSUB_S[s.status][0]))}</span>${s.cancel_reason ? `<div class="small muted" data-nt>${esc(s.cancel_reason)}</div>` : ''}` }], subs, { empty: 'لا توجد اشتراكات', onRow: true })}</div>`;
  const planForm = p => modal(p ? tr('تعديل الباقة') : tr('باقة جديدة'), `<div class="fg">${field('اسم الباقة', inp('n', p && p.name, 'required maxlength="80"'))}${field('الصنف أو الخدمة في الفاتورة', `<select name="i" required>${items.map(i => opt(i.id, i.name, p ? p.item_id : '')).join('')}</select>`)}
      ${field('السعر قبل الضريبة', inp('pr', p ? +p.price : '', 'type="number" step="0.01" min="0" required'))}${field('الفترة', `<select name="e">${Object.entries(SUBP_E).map(([k, t]) => opt(k, tr(t), p ? p.every_months : 1)).join('')}</select>`)}
      <label class="row small" style="gap:6px"><input type="checkbox" name="a" style="width:auto" ${!p || p.active ? 'checked' : ''}> ${esc(tr('مفعّلة'))}</label></div>`,
    { onOk: async f => { await db.rpc('sub_plan_save', { p_company: S.cid, p_id: p ? p.id : null, p_name: f.n, p_item: f.i, p_price: +f.pr, p_every: +f.e, p_active: !!f.a }); route(); } });
  $('#spn', page).onclick = () => items.length ? planForm(null) : toast(tr('أضف صنف خدمة أولا من «الأصناف»'));
  bindRows($('#spt', page), plans, p => planForm(p));
  $('#csn', page).onclick = () => { if (!plans.some(p => p.active)) return toast(tr('أضف باقة أولا'));
    modal(tr('اشتراك جديد'), `<div class="fg">${field('العميل', `<select name="p" required>${ps.map(p => opt(p.id, p.name)).join('')}</select>`)}${field('الباقة', `<select name="pl">${plans.filter(p => p.active).map(p => opt(p.id, p.name + ' · ' + moneyN(p.price))).join('')}</select>`)}
      ${field('الكمية', inp('q', 1, 'type="number" min="0.01" step="0.01"'))}${field('أول فاتورة بتاريخ', `<input type="date" name="d" value="${today()}" required>`)}</div>
      <p class="muted small">${esc(tr('تصدر الفواتير من «الفواتير المتكررة» في موعد كل فترة.'))}</p>`, { onOk: async f => { await db.rpc('csub_start', { p_company: S.cid, p_party: f.p, p_plan: f.pl, p_qty: +f.q || 1, p_start: f.d }); toast(tr('بدأ الاشتراك')); route(); } }); };
  bindRows($('#cst', page), subs, s => { if (s.status === 'cancelled') return;
    const d = modal(tr('الاشتراك') + ' · ' + (pm[s.party_id] || ''), `<p>${esc((plm[s.plan_id] || {}).name || '')} · ${money(s.price * s.qty)} · ${esc(tr(SUBP_E[(plm[s.plan_id] || {}).every_months] || ''))}</p>
      <div class="row" style="gap:6px">${s.status === 'active' ? `<button type="button" class="btn" id="csp">${esc(tr('إيقاف مؤقت'))}</button>` : `<button type="button" class="btn pri" id="csa">${esc(tr('استئناف'))}</button>`}</div>
      ${field('سبب الإلغاء', inp('r', '', 'maxlength="300"'))}`, { ok: 'إلغاء الاشتراك', onOk: async f => { await db.rpc('csub_status', { p_id: s.id, p_status: 'cancelled', p_reason: f.r }); route(); } });
    const st = v => async () => { try { await db.rpc('csub_status', { p_id: s.id, p_status: v, p_reason: null }); d.close(); route(); } catch (e) { toast(e.message); } };
    if ($('#csp', d)) $('#csp', d).onclick = st('paused'); if ($('#csa', d)) $('#csa', d).onclick = st('active'); });
};

/* ----- 12. appointment booking ----- */
const BK_S = { booked: ['محجوز', 'wait'], done: ['تم', 'ok'], cancelled: ['ملغى', ''], noshow: ['لم يحضر', 'bad'] }, BK_DOW = ['الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت'];
const bookUrl = t => location.origin + location.pathname + '#/book/' + t;
VIEWS['#/bookings'] = async page => {
  if (!can('sales')) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const [pages, bks] = await Promise.all([db.get('booking_pages', { company_id: 'eq.' + S.cid, order: 'created_at' }), db.get('bookings', { company_id: 'eq.' + S.cid, start_at: 'gte.' + addDays(today(), -7), order: 'start_at', limit: 300 })]);
  const pg = {}; pages.forEach(p => pg[p.id] = p);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('حجز المواعيد'))}</h1><div class="muted">${esc(tr('صفحة عامة يختار منها عملاؤك وقتا متاحا (استشارة، معاينة، صيانة) بدون تسجيل دخول، وتصل الحجوزات هنا.'))}</div></div><button class="btn pri" id="bkn">+ ${esc(tr('صفحة حجز'))}</button></div>
    <div class="card" id="bkp"><h2>${esc(tr('صفحات الحجز'))}</h2>${tbl([{ t: 'الصفحة', h: p => `<b data-nt>${esc(p.title)}</b>${p.active ? '' : ` <span class="badge">${esc(tr('موقوفة'))}</span>`}` }, { t: 'المدة', h: p => `<span class="num">${p.minutes}</span> ${esc(tr('دقيقة'))}` },
      { t: 'الأيام', h: p => `<span class="small">${p.days.map(x => esc(tr(BK_DOW[x]))).join('، ')}</span>` }, { t: 'الوقت', h: p => `<span class="num">${String(p.from_time).slice(0, 5)}–${String(p.to_time).slice(0, 5)}</span>` },
      { t: '', h: p => `<button class="btn sm" data-bkc="${p.token}">${esc(tr('نسخ الرابط'))}</button>` }], pages, { empty: 'لا توجد صفحات حجز', onRow: true })}</div>
    <div class="card" id="bkl"><h2>${esc(tr('الحجوزات'))}</h2>${tbl([{ t: 'الموعد', h: b => `<span class="num">${esc(String(b.start_at).slice(0, 16).replace('T', ' '))}</span>` }, { t: 'الصفحة', h: b => esc((pg[b.page_id] || {}).title || '') },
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
  bindRows($('#bkl', page), bks, b => { const d = modal(tr('الحجز'), `<p><b data-nt>${esc(b.name)}</b> · <span class="num">${esc(b.phone)}</span>${b.email ? ' · ' + esc(b.email) : ''}</p><p class="num">${esc(String(b.start_at).slice(0, 16).replace('T', ' '))}</p>${b.note ? `<p class="small" data-nt>${esc(b.note)}</p>` : ''}
      <div class="row" style="gap:6px;flex-wrap:wrap">${Object.entries(BK_S).filter(([k]) => k !== b.status).map(([k, t]) => `<button type="button" class="btn sm" data-bs="${k}">${esc(tr(t[0]))}</button>`).join('')}${waBtn(b.phone, tr('مرحبا') + ' ' + b.name + '، ' + tr('نؤكد موعدكم') + ' ' + String(b.start_at).slice(0, 16).replace('T', ' '), tr('واتساب'), 'btn sm wa')}</div>`, { ok: 'إغلاق' });
    $$('[data-bs]', d).forEach(x => x.onclick = async () => { await db.rpc('booking_status', { p_id: b.id, p_status: x.dataset.bs }); d.close(); route(); }); });
};
const bookToken = () => (location.hash.match(/^#\/book\/([0-9a-f]{32})/) || [])[1] || null;
async function bookPublicView(token, day) {
  document.title = tr('حجز موعد') + ' · ' + tr('وعد');
  if (!$('.portal')) $('#app').innerHTML = `<div class="portal"><div class="muted">${esc(tr('جاري التحميل…'))}</div></div>`;
  let o = null; try { o = await db.rpc('booking_view', { p_token: token, p_day: day || null }); } catch (e) { o = null; }
  const box = $('.portal');
  if (!o) { box.innerHTML = `<div class="card"><h2>${esc(tr('الرابط غير صالح'))}</h2></div>`; return; }
  const d0 = day || o.today, mx = addDays(o.today, o.ahead);
  box.innerHTML = `<div class="phead"><div>${o.logo ? `<img src="${esc(o.logo)}" alt="" style="max-height:48px">` : ''}<h1>${esc(o.company)}</h1><div class="small muted" data-nt>${esc(o.title)} · <span class="num">${o.minutes}</span> ${esc(tr('دقيقة'))}</div></div><button class="btn sm" id="plg">${LANG === 'en' ? 'العربية' : 'English'}</button></div>
    <div class="card">${o.note ? `<p data-nt>${esc(o.note)}</p>` : ''}${field('اختر اليوم', `<input type="date" id="bkd" value="${d0}" min="${o.today}" max="${mx}">`)}
      <div class="small muted" style="margin:6px 0">${esc(tr('أيام العمل'))}: ${o.days.map(x => esc(tr(BK_DOW[x]))).join('، ')}</div>
      <div class="row" id="bkt" style="gap:6px;flex-wrap:wrap;margin:8px 0">${o.free.length ? o.free.map(t => `<button type="button" class="btn sm" data-t="${t}"><span class="num">${t}</span></button>`).join('') : `<span class="muted">${esc(tr('لا توجد أوقات متاحة في هذا اليوم'))}</span>`}</div>
      <form id="bkf" class="fg" hidden novalidate>${field('الاسم', inp('n', '', 'required maxlength="120" autocomplete="name"'))}${field('الجوال', inp('p', '', 'required dir="ltr" inputmode="tel" autocomplete="tel"'))}${field('البريد (اختياري)', inp('e', '', 'type="email" dir="ltr" autocomplete="email"'))}${field('ملاحظة', inp('m', '', 'maxlength="500"'), 'wide')}
        <div class="wide"><button class="btn pri" id="bkb">${esc(tr('تأكيد الحجز'))}</button> <span id="bks" class="num small"></span></div></form></div>
    <p class="small muted" style="text-align:center">${esc(tr('نظام وعد'))}</p>`;
  $('#plg').onclick = () => { setLang(LANG === 'en' ? 'ar' : 'en'); bookPublicView(token, d0); };
  $('#bkd').onchange = e => bookPublicView(token, e.target.value);
  let tm = null; $$('[data-t]', box).forEach(b => b.onclick = () => { tm = b.dataset.t; $$('[data-t]', box).forEach(x => x.classList.toggle('pri', x === b)); $('#bkf').hidden = false; $('#bks').textContent = d0 + ' ' + tm; });
  $('#bkf').onsubmit = ev => { ev.preventDefault(); const f = formData(ev.target);
    busy($('#bkb'), async () => { try { const r = await db.rpc('booking_make', { p_token: token, p_day: d0, p_time: tm, p_name: f.n, p_phone: f.p, p_email: f.e || null, p_note: f.m || null });
      box.querySelector('.card').innerHTML = `<h2>${esc(tr('تم الحجز'))}</h2><p class="num">${esc(r)}</p><p class="muted">${esc(tr('سيتواصل معك فريق'))} ${esc(o.company)}.</p>`; } catch (e) { toast(e.message); } }); };
}

/* ----- 13. sales forecast ----- */
// «زائدة» 2026-12-22: one place: the sales tab of «التحليلات التنبؤية» (predict.js prSales) draws it; #/forecast opens that tab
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

/* ----- 14. delivery: driver and proof of delivery ----- */
const DST = { pending: ['لم يخرج', ''], out: ['مع المندوب', 'wait'], delivered: ['سُلّم', 'ok'], failed: ['تعذر التسليم', 'bad'] };
async function dnDeliveryBox(n) {
  const mgr = can('sales') || can('stock'), em = mgr ? await employeesMap() : {};
  const live = Object.values(em).filter(e => !e.end_date || e.end_date >= today());
  return `<div class="card" id="dnd"><h2>${esc(tr('التوصيل'))} <span class="badge ${DST[n.dstatus][1]}">${esc(tr(DST[n.dstatus][0]))}</span></h2>
    ${mgr && n.status !== 'void' && n.dstatus !== 'delivered' ? `<div class="row" style="gap:6px;flex-wrap:wrap">${field('المندوب', `<select id="dndr"><option value="">—</option>${live.map(e => opt(e.id, e.full_name, n.driver_id || '')).join('')}</select>`)}<button type="button" class="btn sm" id="dnda">${esc(tr('تعيين'))}</button><button type="button" class="btn sm pri" id="dndp">${esc(tr('تسجيل التسليم'))}</button></div>` : n.driver_id && em[n.driver_id] ? `<p>${esc(tr('المندوب'))}: ${esc(em[n.driver_id].full_name)}</p>` : ''}
    ${n.dstatus === 'delivered' ? `<p>${esc(tr('المستلم'))}: <b data-nt>${esc(n.proof_name || '')}</b> · <span class="num">${esc(String(n.delivered_at || '').slice(0, 16).replace('T', ' '))}</span>${n.proof_lat ? ` · <a href="https://www.google.com/maps?q=${+n.proof_lat},${+n.proof_lng}" target="_blank" rel="noopener noreferrer">${esc(tr('الموقع'))}</a>` : ''}</p>
      <div class="row" style="gap:10px;flex-wrap:wrap">${n.proof_sign ? `<img src="${esc(n.proof_sign)}" alt="${esc(tr('توقيع المستلم'))}" style="max-height:110px;border:1px solid var(--line);border-radius:8px;background:#fff">` : ''}${n.proof_photo ? `<img src="${esc(n.proof_photo)}" alt="${esc(tr('صورة التسليم'))}" style="max-height:160px;border-radius:8px">` : ''}</div>` : ''}
    ${n.dstatus === 'failed' ? `<p class="bad small">${esc(tr('سبب التعذر'))}: <span data-nt>${esc(n.fail_reason || '')}</span></p>` : ''}</div>`;
}
function bindDnDelivery(page, n) {
  if ($('#dnda', page)) $('#dnda', page).onclick = async () => { try { await db.rpc('delivery_assign', { p_note: n.id, p_driver: $('#dndr', page).value || null }); toast(tr('تم التعيين')); route(); } catch (e) { toast(e.message); } };
  if ($('#dndp', page)) $('#dndp', page).onclick = () => proofForm(n.id);
}
// signature pad on a canvas (finger or mouse) + camera photo + the phone's location
function proofForm(id) {
  const d = modal(tr('تسجيل التسليم'), `${field('اسم المستلم', inp('n', '', 'required maxlength="120"'))}<label>${esc(tr('توقيع المستلم'))}</label>
    <canvas id="pfs" width="600" height="220" style="width:100%;height:160px;border:1px dashed var(--line);border-radius:8px;background:#fff;touch-action:none" aria-label="${esc(tr('توقيع المستلم'))}"></canvas>
    <div class="row" style="gap:6px;margin:4px 0 8px"><button type="button" class="btn sm" id="pfc">${esc(tr('مسح التوقيع'))}</button></div>
    ${field('صورة التسليم (اختياري)', '<input type="file" id="pfp" accept="image/*" capture="environment">')}<p class="small muted" id="pfg">${esc(tr('يُحفظ موقع الجوال عند التسجيل إن سمحت بذلك.'))}</p>
    <details style="margin-top:8px"><summary class="small">${esc(tr('تعذر التسليم؟'))}</summary>${field('السبب', inp('r', '', 'maxlength="300"'))}<button type="button" class="btn sm danger" id="pff">${esc(tr('تسجيل تعذر التسليم'))}</button></details>`,
    { ok: 'تم التسليم', onOk: async f => { const p = Object.assign({ name: f.n, sign: drawn ? cv.toDataURL('image/png') : '', photo: await photo() }, await geo()); await db.rpc('delivery_proof', { p_note: id, p_ok: true, p }); toast(tr('سُجّل التسليم')); route(); } });
  const cv = $('#pfs', d), cx = cv.getContext('2d'); let drawn = false, down = false;
  cx.lineWidth = 3; cx.lineCap = 'round'; cx.strokeStyle = '#142039';
  const pt = e => { const r = cv.getBoundingClientRect(); return [(e.clientX - r.left) * cv.width / r.width, (e.clientY - r.top) * cv.height / r.height]; };
  cv.onpointerdown = e => { down = true; cv.setPointerCapture(e.pointerId); const [x, y] = pt(e); cx.beginPath(); cx.moveTo(x, y); };
  cv.onpointermove = e => { if (!down) return; const [x, y] = pt(e); cx.lineTo(x, y); cx.stroke(); drawn = true; };
  cv.onpointerup = cv.onpointercancel = () => { down = false; };
  $('#pfc', d).onclick = () => { cx.clearRect(0, 0, cv.width, cv.height); drawn = false; };
  const photo = async () => { const fl = $('#pfp', d).files[0]; if (!fl) return ''; const img = await new Promise((res, rej) => { const i = new Image(); i.onload = () => res(i); i.onerror = rej; i.src = URL.createObjectURL(fl); });
    const s = Math.min(1, 1280 / Math.max(img.width, img.height)), c = document.createElement('canvas'); c.width = Math.round(img.width * s); c.height = Math.round(img.height * s); c.getContext('2d').drawImage(img, 0, 0, c.width, c.height); return c.toDataURL('image/jpeg', 0.7); };
  const geo = () => new Promise(res => { if (!navigator.geolocation) return res({}); navigator.geolocation.getCurrentPosition(p => res({ lat: p.coords.latitude.toFixed(6), lng: p.coords.longitude.toFixed(6) }), () => res({}), { timeout: 6000, maximumAge: 60000 }); });
  $('#pff', d).onclick = async () => { try { await db.rpc('delivery_proof', { p_note: id, p_ok: false, p: Object.assign({ reason: $('[name=r]', d).value }, await geo()) }); d.close(); toast(tr('سُجّل تعذر التسليم')); route(); } catch (e) { showErr($('#merr', d), e); } };
}
VIEWS['#/mydeliveries'] = async page => {
  const rows = await db.rpc('my_deliveries', { p_company: S.cid });
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('توصيلاتي'))}</h1><div class="muted">${esc(tr('الطلبات المسندة لك للتوصيل. عند التسليم سجّل اسم المستلم وتوقيعه أو صورة.'))}</div></div></div>
    ${rows.length ? rows.map(r => `<div class="card"><div class="row" style="justify-content:space-between;flex-wrap:wrap"><b><span class="num">${esc(r.no)}</span> · <span data-nt>${esc(r.customer)}</span></b><span class="badge ${DST[r.status][1]}">${esc(tr(DST[r.status][0]))}</span></div>
      <div class="small muted">${r.contact ? `<b>${esc(r.contact)}</b> · ` : ''}${r.address ? esc(r.address) + ' · ' : ''}${r.phone ? `<a href="tel:${esc(r.phone)}" class="num">${esc(r.phone)}</a>` : ''}${r.lat != null ? mapLink(r) : ''}${r.anote ? `<div>${esc(r.anote)}</div>` : ''}</div>
      <ul class="small" style="margin:6px 0">${r.lines.map(l => `<li><span data-nt>${esc(l.item)}</span> × <span class="num">${+l.qty}</span></li>`).join('')}</ul>
      ${r.status !== 'delivered' ? `<button class="btn pri" data-pf="${r.id}">${esc(tr('تسجيل التسليم'))}</button>` : ''}${r.fail ? `<div class="small bad">${esc(r.fail)}</div>` : ''}</div>`).join('') : `<div class="note">${esc(tr('لا توجد توصيلات مسندة لك'))}</div>`}`;
  $$('[data-pf]', page).forEach(b => b.onclick = () => proofForm(b.dataset.pf));
  if (typeof myDelivScm === 'function') myDelivScm(page, rows).catch(() => {});   // 0331: cash on delivery, location sharing
};
