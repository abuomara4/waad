void 'v';   // not strict, as inside the page
'use strict';
/* ===== 0329: sales group B — the screens, loaded on their first visit (build.py LAZY_VIEWS): volume discounts and yearly
   rebates (#/rebates), sales territories (#/territories), recipes (#/recipes), store channels (#/channels), audience segments
   (#/audience), marketing consent (#/consents), events and exhibitions (#/events). The parts used inside other pages are in
   salesb.js; the figures in salesbpure.js (SXB). ===== */
const sxSel = (name, rows, sel, extra = '', blankTxt = '—') => `<select name="${name}" ${extra}>${blankTxt != null ? none(sel, tr(blankTxt)) : ''}${rows.map(r => opt(r.id, uN(r.name) || r.code, sel).replace('<option ', '<option data-nt ')).join('')}</select>`;   // data-nt: the company's own names are never translated
const sxMulti = (name, rows, sel = []) => `<select name="${name}" multiple size="6" style="min-height:120px">${rows.map(r => `<option value="${esc(r.id)}"${sel.includes(r.id) ? ' selected' : ''}>${esc(uN(r.name))}</option>`).join('')}</select>`;
const sxPicked = (d, name) => [...$(`[name=${name}]`, d).selectedOptions].map(o => o.value);
const sxPrintBtn = id => `<button type="button" class="btn" id="${id}">${esc(tr('طباعة'))}</button>`;
const sxNoPerm = page => { page.innerHTML = `<div class="note">${esc(tr('غير مصرح'))}</div>`; };
const sxSave = (rows, name) => anSave(xlsxBook([{ name, rows }]), name + '.xlsx');

/* ----- 1. volume discounts and yearly rebates ----- */
const RB_KIND = { volume: 'خصم كمية تراكمي', rebate: 'حافز سنوي بإشعار دائن' };
const RBS_ST = { proposed: ['مقترحة', 'wait'], approved: ['معتمدة', 'ok'], rejected: ['مرفوضة', 'bad'] };
const rbTiers = t => (t || []).map(x => `<span class="num">${money(x.from)}</span> → <span class="num">${+x.pct}%</span>`).join(' · ');
VIEWS['#/rebates'] = async (page, arg) => {
  if (!can('sales')) return sxNoPerm(page);
  if (arg) return rbView(page, arg);
  const rows = await db.get('rebate_programs', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 300 });
  const pricer = has('owner', 'admin', 'finance');
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('خصومات الكمية والحوافز'))}</h1><div class="muted small">${esc(tr('خصم يزيد مع مشتريات العميل في الفترة، أو حافز سنوي يُصرف بإشعار دائن بعد انتهائها.'))}</div></div>
      <div class="row">${pricer ? `<button class="btn pri" id="rbn">${esc(tr('برنامج جديد'))}</button>` : ''}</div></div>
    <div class="note small">${esc(tr('خصم الكمية التراكمي يظهر في سعر البند عند اختيار العميل في الفاتورة وعرض السعر وأمر البيع. الحافز السنوي يقترحه المبيعات ويعتمده المالك أو الإدارة أو المالية من غير من اقترحه، وضريبته على نسب مبيعات العميل (للتحقق مع محاسبكم).'))}</div>
    ${tbl([{ t: 'الرقم', h: g => `<span class="num">${esc(g.no)}</span>` }, { t: 'البرنامج', k: 'name' }, { t: 'النوع', h: g => bdg(RB_KIND[g.kind], g.kind === 'rebate' ? 'info' : '') },
      { t: 'الأساس', h: g => esc(tr(g.basis === 'qty' ? 'الكمية' : 'القيمة قبل الضريبة')) }, { t: 'الفترة', h: g => `${sxDate(g.starts)} – ${sxDate(g.ends)}` }, { t: 'الشرائح', h: g => rbTiers(g.tiers) },
      { t: 'الحالة', h: g => bdg(g.status === 'active' ? 'سار' : 'مغلق', g.status === 'active' ? 'ok' : '') }], rows, { empty: 'لا توجد برامج بعد', onRow: true })}`;
  if ($('#rbn', page)) $('#rbn', page).onclick = () => rbForm(null);
  bindRows(page, rows, g => location.hash = '#/rebates/' + g.id);
};
async function rbForm(g) {
  const [custs, items] = await Promise.all([db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.customer', select: 'id,name', order: 'name', limit: 3000 }), db.get('items', { company_id: 'eq.' + S.cid, active: 'eq.true', select: 'id,name,code,category', order: 'name', limit: 3000 })]);
  const v = g || { kind: 'rebate', basis: 'value', retro: true, starts: today().slice(0, 4) + '-01-01', ends: today().slice(0, 4) + '-12-31', parties: [], items: [], tiers: [] };
  const cats = [...new Set(items.map(i => i.category).filter(Boolean))].sort();
  const d = modal(g ? tr('تعديل البرنامج') : tr('برنامج جديد'), `<div class="fg">${field('اسم البرنامج', inp('name', v.name, 'required maxlength="120"'), 'wide')}
      ${field('النوع', `<select name="kind">${Object.entries(RB_KIND).map(([k, t]) => opt(k, tr(t), v.kind)).join('')}</select>`)}
      ${field('الأساس', `<select name="basis">${opt('value', tr('القيمة قبل الضريبة'), v.basis)}${opt('qty', tr('الكمية'), v.basis)}</select>`)}
      ${field('من تاريخ', inp('starts', v.starts, 'type="date" required'))}${field('إلى تاريخ', inp('ends', v.ends, 'type="date" required'))}
      ${field('العملاء (فارغ = الكل)', sxMulti('parties', custs, v.parties), 'wide')}${field('الأصناف (فارغ = الكل)', sxMulti('items', items.map(i => ({ id: i.id, name: i.code + ' · ' + i.name })), v.items), 'wide')}
      ${field('أو فئة أصناف', `<select name="category"><option value="">—</option>${cats.map(c => opt(c, c, v.category || '')).join('')}</select>`)}
      ${field('الشرائح: سطر لكل شريحة، بدايتها ثم نسبتها', `<textarea name="tiers" rows="4" dir="ltr" placeholder="10000 2&#10;50000 4">${esc((v.tiers || []).map(x => x.from + ' ' + x.pct).join('\n'))}</textarea>`, 'wide')}
      <label class="row small wide" style="gap:6px"><input type="checkbox" name="retro" style="width:auto" ${v.retro ? 'checked' : ''}> ${esc(tr('نسبة الشريحة التي يبلغها العميل على كل مشترياته (وإلا: كل شريحة بنسبتها)'))}</label>
      ${field('ملاحظة', inp('note', v.note || '', 'maxlength="500"'), 'wide')}
      ${field('جرّب مبلغا أو كمية', `<input id="rbtry" type="number" min="0" step="0.01" inputmode="decimal">`)}<div class="small" id="rbtr" role="status"></div></div>`, {
    wide: true, onOk: async f => { const t = SXB.parseTiers(f.tiers); const bad = t.find(x => x.bad); if (bad) throw new Error(tr('سطر غير مفهوم في الشرائح') + ': ' + bad.bad);
      await db.rpc('rebate_save', { p_company: S.cid, p: { id: g ? g.id : null, name: f.name, kind: f.kind, basis: f.basis, starts: f.starts, ends: f.ends, parties: sxPicked(d, 'parties'), items: sxPicked(d, 'items'),
        category: f.category || null, tiers: t, retro: !!f.retro, note: f.note, status: g ? g.status : 'active' } });
      toast(tr('تم الحفظ')); route(); } });
  const tryIt = () => { const t = SXB.parseTiers($('[name=tiers]', d).value).filter(x => !x.bad), b = n0($('#rbtry', d).value); if (!t.length || !b) { $('#rbtr', d).textContent = ''; return; }
    const r = SXB.rebateRate(t, b, $('[name=retro]', d).checked);
    $('#rbtr', d).innerHTML = `${esc(tr('النسبة'))} <b class="num">${r.pct}%</b>${$('[name=basis]', d).value === 'value' ? ` · ${esc(tr('المبلغ'))} <b class="num">${money(r.amount)}</b>` : ''}${r.next ? ` · ${esc(tr('الشريحة التالية بعد'))} <span class="num">${+r.next.gap}</span>` : ''}`; };
  ['#rbtry', '[name=tiers]', '[name=retro]', '[name=basis]'].forEach(s => { $(s, d).oninput = tryIt; $(s, d).onchange = tryIt; });
}
async function rbView(page, id) {
  let p; try { p = await db.rpc('rebate_progress', { p_prog: id }); } catch (e) { page.innerHTML = `<div class="note">${esc(e.message)}</div>`; return; }
  const g = p.program, mgr = has('owner', 'admin', 'finance'), reb = g.kind === 'rebate' && g.basis === 'value';
  const sets = reb ? await db.get('rebate_settlements', { program_id: 'eq.' + id, select: 'id,party_id,status,proposed_by,amount,note_id' }).catch(() => []) : [];
  const me = posUid();
  page.innerHTML = `<div class="head"><div><h1>${esc(uN(g.name))} <span class="muted num small">${esc(g.no)}</span></h1><div class="muted small">${bdg(RB_KIND[g.kind], 'info')} · ${sxDate(g.starts)} – ${sxDate(g.ends)} · ${rbTiers(g.tiers)}</div></div>
      <div class="row"><a class="btn" href="#/rebates">${esc(tr('رجوع'))}</a>${mgr ? `<button class="btn" id="rbe">${esc(tr('تعديل'))}</button>${g.status === 'active' ? `<button class="btn" id="rbc">${esc(tr('إغلاق البرنامج'))}</button>` : ''}` : ''}${sxPrintBtn('rbp')}<button class="btn" id="rbx">Excel</button></div></div>
    ${reb && !p.ended ? `<div class="note small">${esc(tr('تُقترح التسوية بعد انتهاء الفترة. المبالغ الآن تقديرية حتى اليوم.'))}</div>` : ''}
    <div id="rbt">${tbl([{ t: 'العميل', h: r => `<span data-nt>${esc(r.name)}</span>` }, { t: g.basis === 'qty' ? 'الكمية' : 'المشتريات قبل الضريبة', r: 1, h: r => g.basis === 'qty' ? `<span class="num">${+r.base}</span>` : money(r.base) },
      { t: 'النسبة المحققة', r: 1, h: r => `<span class="num">${+r.tier_pct}%</span>` }, ...(reb ? [{ t: 'الحافز', r: 1, h: r => money(r.amount) }] : []),
      { t: 'للشريحة التالية', r: 1, h: r => r.next ? `<span class="num">${g.basis === 'qty' ? +r.next.gap : moneyN(r.next.gap)}</span> <span class="small muted">→ ${+r.next.pct}%</span>` : '—' },
      ...(reb ? [{ t: 'التسوية', h: r => { const s = r.settled; if (!s) return p.ended && n0(r.amount) > 0 ? `<button class="btn sm" data-rp="${r.party}">${esc(tr('اقتراح التسوية'))}</button>` : '—';
        const x = sets.find(y => y.id === s.id) || {};
        return bdg(RBS_ST[s.status][0], RBS_ST[s.status][1]) + (s.status === 'proposed' && mgr && (x.proposed_by !== me) ? ` <button class="btn sm pri" data-ra="${s.id}">${esc(tr('اعتماد'))}</button> <button class="btn sm" data-rr="${s.id}">${esc(tr('رفض'))}</button>` : '')
          + (s.note ? ` <a class="small" href="#/sales">${esc(tr('الإشعار الدائن'))}</a>` : ''); } }] : [])], p.rows, { empty: 'لا يوجد عملاء في البرنامج بعد' })}</div>`;
  if ($('#rbe', page)) $('#rbe', page).onclick = () => rbForm(g);
  if ($('#rbc', page)) $('#rbc', page).onclick = async () => { if (!await confirmBox(tr('إغلاق البرنامج'), tr('لا يُحسب خصم الكمية بعد الإغلاق. التسويات المقترحة تبقى كما هي.'), tr('إغلاق'))) return;
    await db.rpc('rebate_save', { p_company: S.cid, p: Object.assign({}, g, { status: 'closed' }) }); route(); };
  $('#rbp', page).onclick = () => printBlock($('#rbt', page), g.name + ' · ' + g.no);
  $('#rbx', page).onclick = () => sxSave([[tr('العميل'), tr('الأساس'), tr('النسبة المحققة'), tr('الحافز')], ...p.rows.map(r => [r.name, +r.base, +r.tier_pct, r.amount == null ? '' : +r.amount])], g.no);
  $$('[data-rp]', page).forEach(b => b.onclick = () => busy(b, async () => { try { await db.rpc('rebate_propose', { p_prog: id, p_party: b.dataset.rp }); toast(tr('أُرسلت للاعتماد')); route(); } catch (e) { toast(e.message); } }));
  $$('[data-ra]', page).forEach(b => b.onclick = () => modal(tr('اعتماد الحافز'), `<p>${esc(tr('يصدر إشعار دائن للعميل بمبلغ الحافز وضريبته، ويُقيد على حساب «خصم مسموح به».'))}</p>${field('ملاحظة', inp('n', '', 'maxlength="500"'))}`,
    { ok: 'اعتماد وإصدار الإشعار', onOk: async f => { await db.rpc('rebate_decide', { p_id: b.dataset.ra, p_ok: true, p_note: f.n || null }); toast(tr('صدر الإشعار الدائن')); route(); } }));
  $$('[data-rr]', page).forEach(b => b.onclick = () => modal(tr('رفض التسوية'), field('السبب', inp('n', '', 'required maxlength="500"')),
    { ok: 'رفض', onOk: async f => { await db.rpc('rebate_decide', { p_id: b.dataset.rr, p_ok: false, p_note: f.n }); route(); } }));
}

/* ----- 2. sales territories ----- */
VIEWS['#/territories'] = async (page, arg, q) => {
  if (!can('sales')) return sxNoPerm(page);
  const from = (q && q.get('from')) || today().slice(0, 4) + '-01-01', to = (q && q.get('to')) || today();
  const [ts, emps, brs, rep, custs] = await Promise.all([db.get('sales_territories', { company_id: 'eq.' + S.cid, order: 'code' }),
    db.get('employees', { company_id: 'eq.' + S.cid, select: 'id,full_name', order: 'full_name', end_date: 'is.null' }).catch(() => []), db.get('branches', { company_id: 'eq.' + S.cid, select: 'id,name' }).catch(() => []),
    db.rpc('territory_report', { p_company: S.cid, p_from: from, p_to: to }).catch(e => { toast(e.message); return []; }),
    db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.customer', select: 'id,name,city,territory_id', order: 'name', limit: 5000 })]);
  const em = {}; emps.forEach(e => em[e.id] = e.full_name); const bm = {}; brs.forEach(b => bm[b.id] = b.name);
  const cnt = {}; custs.forEach(c => cnt[c.territory_id || ''] = (cnt[c.territory_id || ''] || 0) + 1);
  const tn = t => t ? (ts.find(x => x.id === t) || {}).name || '' : tr('بدون منطقة');
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('المناطق البيعية'))}</h1><div class="muted small">${esc(tr('مدن كل منطقة وفرعها ومديرها ومندوبوها، والعملاء موزعون عليها.'))}</div></div>
      <div class="row"><button class="btn" id="tra">${esc(tr('توزيع العملاء حسب المدينة'))}</button><button class="btn" id="trs">${esc(tr('تعيين عملاء لمنطقة'))}</button><button class="btn pri" id="trn">${esc(tr('منطقة جديدة'))}</button></div></div>
    ${tbl([{ t: 'الرمز', h: t => `<span class="num">${esc(t.code)}</span>` }, { t: 'المنطقة', k: 'name' }, { t: 'المدن', h: t => esc(t.cities.join('، ')) }, { t: 'الفرع', h: t => esc(bm[t.branch_id] || '—') },
      { t: 'المدير', h: t => esc(em[t.manager_id] || '—') }, { t: 'المندوبون', h: t => esc(t.reps.map(r => em[r] || '').filter(Boolean).join('، ') || '—') }, { t: 'العملاء', r: 1, h: t => `<span class="num">${cnt[t.id] || 0}</span>` },
      { t: 'الحالة', h: t => bdg(t.active ? 'نشطة' : 'موقوفة', t.active ? 'ok' : '') }], ts, { empty: 'لا توجد مناطق بعد', onRow: true })}
    <div class="card" id="trr"><div class="row" style="justify-content:space-between;align-items:end;flex-wrap:wrap;gap:8px"><h2>${esc(tr('المبيعات حسب المنطقة'))}</h2>
      <form class="row" id="trf" style="gap:6px;align-items:end">${field('من', inp('from', from, 'type="date"'))}${field('إلى', inp('to', to, 'type="date"'))}<button class="btn">${esc(tr('عرض'))}</button>${sxPrintBtn('trp')}</form></div>
      ${tbl([{ t: 'المنطقة', h: r => esc(tn(r.territory)) }, { t: 'العملاء', r: 1, h: r => `<span class="num">${r.customers}</span>` }, { t: 'اشتروا', r: 1, h: r => `<span class="num">${r.buyers}</span>` },
        { t: 'الفواتير', r: 1, h: r => `<span class="num">${r.invoices}</span>` }, { t: 'صافي المبيعات', r: 1, h: r => money(r.net) }, { t: 'متوسط العميل', r: 1, h: r => money(r.avg) }], rep, { empty: 'لا مبيعات في الفترة', search: false })}
      <p class="small muted">${esc(tr('صافي المبيعات = الفواتير قبل الضريبة ناقص الإشعارات الدائنة في الفترة، لفروعك وعملائك.'))}</p></div>`;
  $('#trf', page).onsubmit = e => { e.preventDefault(); const f = formData(e.target); location.hash = `#/territories?from=${f.from}&to=${f.to}`; };
  $('#trp', page).onclick = () => printBlock($('#trr', page), tr('المبيعات حسب المنطقة') + ' ' + from + ' – ' + to);
  const edit = t => { const v = t || { cities: [], reps: [], active: true };
    const d = modal(t ? tr('تعديل المنطقة') : tr('منطقة جديدة'), `<div class="fg">${field('الرمز', inp('code', v.code || '', 'required maxlength="20" dir="ltr"'))}${field('الاسم', inp('name', v.name || '', 'required maxlength="80"'))}
      ${field('المدن (افصل بينها بفاصلة)', inp('cities', v.cities.join('، '), 'maxlength="1500"'), 'wide')}${field('الفرع', sxSel('branch', brs, v.branch_id || ''))}${field('المدير', sxSel('manager', emps.map(e => ({ id: e.id, name: e.full_name })), v.manager_id || ''))}
      ${field('المندوبون', sxMulti('reps', emps.map(e => ({ id: e.id, name: e.full_name })), v.reps), 'wide')}${t ? `<label class="row small" style="gap:6px"><input type="checkbox" name="active" style="width:auto" ${v.active ? 'checked' : ''}> ${esc(tr('نشطة'))}</label>` : ''}
      ${field('ملاحظة', inp('note', v.note || '', 'maxlength="500"'), 'wide')}</div>`, { wide: true, onOk: async f => {
        await db.rpc('territory_save', { p_company: S.cid, p: { id: t ? t.id : null, code: f.code, name: f.name, cities: snSplit(f.cities), branch: f.branch || null, manager: f.manager || null, reps: sxPicked(d, 'reps'), note: f.note, active: t ? !!f.active : true } });
        toast(tr('تم الحفظ')); route(); } }); };
  $('#trn', page).onclick = () => edit(null);
  bindRows(page, ts, edit);
  $('#tra', page).onclick = () => modal(tr('توزيع العملاء حسب المدينة'), `<p>${esc(tr('العميل الذي ليس له منطقة يذهب إلى المنطقة التي فيها مدينته.'))}</p><label class="row small" style="gap:6px"><input type="checkbox" name="rep" style="width:auto"> ${esc(tr('وإن كان للمنطقة مندوب واحد يصبح مندوب العميل الذي ليس له مندوب'))}</label>`,
    { ok: 'توزيع', onOk: async f => { const r = await db.rpc('territory_auto', { p_company: S.cid, p_rep: !!f.rep }); toast(tr('وُزّع') + ' ' + r.assigned + ' · ' + tr('بقي بلا منطقة') + ' ' + r.left); route(); } });
  $('#trs', page).onclick = () => { const d = modal(tr('تعيين عملاء لمنطقة'), `<div class="fg">${field('المنطقة', sxSel('t', ts.filter(t => t.active), '', '', 'بدون منطقة'))}
      ${field('العملاء', sxMulti('c', custs.map(c => ({ id: c.id, name: c.name + (c.city ? ' · ' + c.city : '') + (c.territory_id ? ' (' + tn(c.territory_id) + ')' : '') }))), 'wide')}</div>`,
    { wide: true, onOk: async f => { const n = await db.rpc('territory_assign', { p_company: S.cid, p_territory: f.t || null, p_parties: sxPicked(d, 'c') }); toast(tr('عُيّن') + ' ' + n); route(); } }); };
};

/* ----- 3. recipes: the dish's ingredients leave the stock with each sale ----- */
VIEWS['#/recipes'] = async (page, arg, q) => {
  if (!can('sales') && !can('stock')) return sxNoPerm(page);
  const tab = (q && q.get('t')) || 'cost', from = (q && q.get('from')) || addDays(today(), -30), to = (q && q.get('to')) || today();
  const ed = can('stock');
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('وصفات الأطباق'))}</h1><div class="muted small">${esc(tr('مكونات كل طبق تُخصم من المخزون مع كل بيع، وتكلفته ونسبة تكلفة الطعام من سعره.'))}</div></div>
      <div class="row">${ed ? `<button class="btn pri" id="rcn">${esc(tr('وصفة جديدة'))}</button>` : ''}${sxPrintBtn('rcp')}</div></div>
    <div class="tabs" style="max-width:480px">${[['cost', 'التكلفة والهامش'], ['use', 'الاستهلاك والفروقات']].map(([k, t]) => `<button type="button" class="${tab === k ? 'on' : ''}" data-go="#/recipes?t=${k}">${esc(tr(t))}</button>`).join('')}</div><div id="rcb"></div>`;
  const box = $('#rcb', page);
  $('#rcp', page).onclick = () => printBlock(box, tr('وصفات الأطباق'));
  if ($('#rcn', page)) $('#rcn', page).onclick = () => rcpForm(null);
  if (tab === 'use') {
    const rows = await db.rpc('recipe_usage', { p_company: S.cid, p_from: from, p_to: to }).catch(e => { toast(e.message); return []; });
    box.innerHTML = `<form class="row" id="rcf" style="gap:6px;align-items:end">${field('من', inp('from', from, 'type="date"'))}${field('إلى', inp('to', to, 'type="date"'))}<button class="btn">${esc(tr('عرض'))}</button></form>
      ${tbl([{ t: 'المكوّن', h: r => `<span class="num">${esc(r.code)}</span> ${esc(uN(r.name))}` }, { t: 'الاستهلاك النظري', r: 1, h: r => `<span class="num">${+r.theory}</span> ${esc(uN(r.unit) || '')}` },
        { t: 'فروقات الجرد', r: 1, h: r => `<span class="num ${n0(r.counted) < 0 ? 'bad' : ''}">${+r.counted}</span>` }, { t: 'التسويات', r: 1, h: r => `<span class="num">${+r.adjusted}</span>` },
        { t: 'قيمة الفرق', r: 1, h: r => `<span class="${n0(r.var_value) < 0 ? 'bad' : ''}">${money(r.var_value)}</span>` }, { t: 'الفرق من النظري', r: 1, h: r => r.var_pct == null ? '—' : `<span class="num">${r.var_pct}%</span>` }], rows, { empty: 'لا استهلاك في الفترة' })}
      <p class="small muted">${esc(tr('النظري = ما أخذته الأطباق المبيعة حسب وصفاتها. الفرق السالب في الجرد يعني استهلاكا أكثر من الوصفات (هدر أو حصص أكبر).'))}</p>`;
    $('#rcf', box).onsubmit = e => { e.preventDefault(); const f = formData(e.target); location.hash = `#/recipes?t=use&from=${f.from}&to=${f.to}`; };
    return;
  }
  const r = await db.rpc('recipe_costing', { p_company: S.cid }).catch(e => { toast(e.message); return { rows: [] }; });
  box.innerHTML = `${r.target ? `<div class="note small">${esc(tr('هدف نسبة تكلفة الطعام'))} <b class="num">${+r.target}%</b></div>` : ''}
    ${tbl([{ t: 'الطبق', h: x => `<span class="num">${esc(x.code)}</span> ${esc(uN(x.name))}` }, { t: 'المكونات', r: 1, h: x => `<span class="num">${x.lines}</span>` }, { t: 'السعر', r: 1, h: x => money(x.price) },
      { t: 'التكلفة', r: 1, h: x => money(x.cost) + (x.missing ? ` <span class="badge warn">${esc(tr('بلا تكلفة'))}</span>` : '') }, { t: 'تكلفة الطعام', r: 1, h: x => x.food_pct == null ? '—' : `<span class="num ${x.over ? 'bad' : ''}">${x.food_pct}%</span>` },
      { t: 'الهامش', r: 1, h: x => money(x.margin) }, { t: 'الخصم مع البيع', h: x => bdg(x.auto ? 'يعمل' : 'متوقف', x.auto ? 'ok' : '') }], r.rows, { empty: 'لا توجد وصفات بعد', onRow: ed })}
    <p class="small muted">${esc(tr('التكلفة بمتوسط تكلفة المكونات، وإن لم يوجد فبآخر سعر شراء. البيع يتوقف إن لم تكفِ المكونات في المستودع.'))}</p>`;
  if (ed) bindRows(box, r.rows, x => rcpForm(x));
};
async function rcpForm(x) {
  const items = await db.get('items', { company_id: 'eq.' + S.cid, active: 'eq.true', type: 'eq.stock', select: 'id,code,name,unit,track_serial,track_expiry', order: 'name', limit: 5000 });
  let lines = [{ item: '', qty: '', scrap: 0 }], outQ = 1;
  if (x) { const [b] = await db.get('boms', { company_id: 'eq.' + S.cid, item_id: 'eq.' + x.item, select: 'id,output_qty' }); if (b) { outQ = +b.output_qty;
    lines = (await db.get('bom_lines', { bom_id: 'eq.' + b.id, select: 'item_id,qty,scrap_pct', order: 'id' })).map(l => ({ item: l.item_id, qty: +l.qty, scrap: +l.scrap_pct })); } }
  const ing = items.filter(i => !i.track_serial && !i.track_expiry), iopt = sel => `${none(sel)}${ing.map(i => opt(i.id, i.code + ' · ' + uN(i.name) + (i.unit ? ' (' + uN(i.unit) + ')' : ''), sel)).join('')}`;
  const d = modal(x ? tr('وصفة') + ' ' + uN(x.name) : tr('وصفة جديدة'), `<div class="fg">${field('الطبق', `<select name="dish" ${x ? 'disabled' : 'required'}>${iopt(x ? x.item : '')}</select>`, 'wide')}${field('عدد الحصص من هذه المقادير', inp('out', outQ, 'type="number" min="0.001" step="0.001" required'))}</div>
    <div class="tw"><table><thead><tr><th>${esc(tr('المكوّن'))}</th><th>${esc(tr('الكمية'))}</th><th>${esc(tr('الهدر %'))}</th><th></th></tr></thead><tbody id="rcl"></tbody></table></div>
    <button type="button" class="btn sm" id="rca">+ ${esc(tr('مكوّن'))}</button>${x ? ` <button type="button" class="btn sm" id="rco">${esc(tr(x.auto ? 'إيقاف الخصم مع البيع' : 'تشغيل الخصم مع البيع'))}</button>` : ''}
    <p class="small muted">${esc(tr('الطبق صنف مخزني. لا يُحفظ منه رصيد: يُجمّع من مكوناته لحظة البيع. المكونات بتواريخ صلاحية أو أرقام تسلسلية لا تدخل هنا بعد.'))}</p>`, {
    wide: true, onOk: async f => { const dish = x ? x.item : f.dish; if (!dish) throw new Error(tr('اختر الطبق'));
      const ls = $$('#rcl tr', d).map(tr2 => ({ item: $('[data-i]', tr2).value, qty: +$('[data-q]', tr2).value || 0, scrap: +$('[data-s]', tr2).value || 0 })).filter(l => l.item && l.qty > 0);
      if (!ls.length) throw new Error(tr('أضف مكوّنا واحدا على الأقل'));
      await db.rpc('bom_save', { p_company: S.cid, p_item: dish, p: { output_qty: +f.out || 1, lines: ls } });
      if (!x || !x.auto) await db.rpc('recipe_flag', { p_company: S.cid, p_item: dish, p_on: true });
      toast(tr('حُفظت الوصفة')); route(); } });
  const draw = () => { $('#rcl', d).innerHTML = lines.map((l, i) => `<tr><td><select data-i="${i}" aria-label="${esc(tr('المكوّن'))}">${iopt(l.item)}</select></td><td><input data-q="${i}" type="number" min="0" step="0.0001" value="${l.qty}" style="width:90px" aria-label="${esc(tr('الكمية'))}"></td>
      <td><input data-s="${i}" type="number" min="0" max="90" step="0.5" value="${l.scrap}" style="width:70px" aria-label="${esc(tr('الهدر %'))}"></td><td><button type="button" class="btn sm" data-x="${i}" aria-label="${esc(tr('حذف'))}">×</button></td></tr>`).join('');
    $$('[data-x]', d).forEach(b => b.onclick = () => { sync(); lines.splice(+b.dataset.x, 1); draw(); }); };
  const sync = () => { lines = $$('#rcl tr', d).map(tr2 => ({ item: $('[data-i]', tr2).value, qty: $('[data-q]', tr2).value, scrap: $('[data-s]', tr2).value })); };
  draw(); $('#rca', d).onclick = () => { sync(); lines.push({ item: '', qty: '', scrap: 0 }); draw(); };
  if ($('#rco', d)) $('#rco', d).onclick = async () => { try { await db.rpc('recipe_flag', { p_company: S.cid, p_item: x.item, p_on: !x.auto }); d.close(); toast(tr('تم الحفظ')); route(); } catch (e) { toast(e.message); } };
}

/* ----- 4. store channels: order files in, stock and price files out ----- */
const CHN_KIND = { salla: 'سلة', zid: 'زد', shopify: 'Shopify', other: 'متجر آخر' };
const CH_OUT = { sku: 'رمز الصنف (SKU)', barcode: 'الباركود', name: 'اسم الصنف', qty: 'الكمية المتاحة', price: 'السعر' };
const CH_IN = { ext_no: 'رقم الطلب', name: 'اسم العميل', phone: 'جوال العميل', email: 'بريد العميل', city: 'المدينة', address: 'العنوان', sku: 'رمز الصنف (SKU)', qty: 'الكمية', price: 'سعر الوحدة', note: 'ملاحظة' };
VIEWS['#/channels'] = async page => {
  if (!can('sales')) return sxNoPerm(page);
  const [chs, whs, pls] = await Promise.all([db.get('sales_channels', { company_id: 'eq.' + S.cid, order: 'created_at' }), db.get('warehouses', { company_id: 'eq.' + S.cid, select: 'id,name', order: 'name' }).catch(() => []),
    db.get('price_lists', { company_id: 'eq.' + S.cid, select: 'id,name', order: 'name' }).catch(() => [])]);
  const mgr = has('owner', 'admin', 'finance'), wm = {}; whs.forEach(w => wm[w.id] = w.name);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('قنوات البيع الإلكترونية'))}</h1><div class="muted small">${esc(tr('ملف المخزون والأسعار ترفعه لمتجرك، وملف الطلبات تنزّله من متجرك فتصبح طلبات في وعد.'))}</div></div>
      <div class="row"><a class="btn" href="#/storelinks">${esc(tr('ربط المتاجر'))}</a><a class="btn" href="#/shoporders">${esc(tr('الطلبات المستوردة'))}</a>${mgr ? `<button class="btn pri" id="chn">${esc(tr('قناة جديدة'))}</button>` : ''}</div></div>
    <div class="note small">${esc(tr('هذه الملفات لا تتصل بالمتجر ولا ترسل له بيانات: أنت تنزّل الملف من هنا وترفعه في لوحة متجرك، وتنزّل ملف الطلبات من متجرك وترفعه هنا. أسماء الأعمدة تكتبها كما في قالب متجرك (للتحقق من قالب المنصة).'))}</div>
    <div class="grid">${chs.map(c => `<div class="card"><h2>${esc(uN(c.name))} <span class="small muted">${esc(tr(CHN_KIND[c.kind]))}</span> ${c.active ? '' : bdg('موقوفة')}</h2>
      <p class="small muted">${esc(tr('المستودع'))}: ${esc(c.warehouse_id ? wm[c.warehouse_id] || '' : tr('كل المستودعات'))} · ${esc(tr(c.price_incl_vat ? 'الأسعار شاملة الضريبة' : 'الأسعار قبل الضريبة'))}${n0(c.markup_pct) ? ' · ' + esc(tr('زيادة')) + ' <span class="num">' + +c.markup_pct + '%</span>' : ''}<br>${esc(tr('آخر ملف رُفع'))}: ${c.last_export_at ? x5Time(c.last_export_at) : '—'}</p>
      <div class="row" style="gap:6px;flex-wrap:wrap"><button class="btn sm pri" data-cf="${c.id}">${esc(tr('ملف المخزون والأسعار'))}</button><button class="btn sm" data-ci="${c.id}">${esc(tr('استيراد ملف الطلبات'))}</button>${mgr ? `<button class="btn sm" data-ce="${c.id}">${esc(tr('إعداد'))}</button>` : ''}</div></div>`).join('') || `<p class="muted">${esc(tr('لا توجد قنوات بعد'))}</p>`}</div>`;
  const byId = id => chs.find(c => c.id === id);
  if ($('#chn', page)) $('#chn', page).onclick = () => chForm(null, whs, pls);
  $$('[data-ce]', page).forEach(b => b.onclick = () => chForm(byId(b.dataset.ce), whs, pls));
  $$('[data-cf]', page).forEach(b => b.onclick = () => chExport(byId(b.dataset.cf)));
  $$('[data-ci]', page).forEach(b => b.onclick = () => chImport(byId(b.dataset.ci)));
};
function chForm(c, whs, pls) {
  const v = c || { kind: 'salla', price_incl_vat: true, markup_pct: 0, map: {}, active: true }, m = v.map || {};
  const mapF = (grp, defs) => Object.entries(defs).map(([k, t]) => field(t, `<input data-m="${grp}.${k}" value="${esc((m[grp] || {})[k] || '')}" dir="ltr" maxlength="60" placeholder="${k}">`)).join('');
  const d = modal(c ? tr('إعداد القناة') : tr('قناة جديدة'), `<div class="fg">${field('المنصة', `<select name="kind">${Object.entries(CHN_KIND).map(([k, t]) => opt(k, tr(t), v.kind)).join('')}</select>`)}${field('اسم القناة', inp('name', v.name || '', 'required maxlength="60"'))}
      ${field('المستودع الذي يعرضه المتجر', sxSel('wh', whs, v.warehouse_id || '', '', 'كل المستودعات'))}${field('قائمة الأسعار', sxSel('pl', pls, v.price_list_id || '', '', 'سعر بيع الصنف'))}
      ${field('زيادة على السعر %', inp('markup', v.markup_pct, 'type="number" min="-50" max="300" step="0.5"'))}<label class="row small" style="gap:6px"><input type="checkbox" name="incl" style="width:auto" ${v.price_incl_vat ? 'checked' : ''}> ${esc(tr('أسعار المتجر شاملة الضريبة'))}</label>
      ${c ? `<label class="row small" style="gap:6px"><input type="checkbox" name="active" style="width:auto" ${v.active ? 'checked' : ''}> ${esc(tr('نشطة'))}</label>` : ''}</div>
    <details><summary>${esc(tr('أسماء الأعمدة في ملف المخزون والأسعار'))}</summary><p class="small muted">${esc(tr('اكتب «-» لإخفاء عمود.'))}</p><div class="fg">${mapF('out', CH_OUT)}</div></details>
    <details><summary>${esc(tr('أسماء الأعمدة في ملف الطلبات'))}</summary><div class="fg">${mapF('in', CH_IN)}</div></details>
    <button type="button" class="btn sm" id="chps">${esc(tr('أسماء الأعمدة المعروفة في') + ' Shopify')}</button> <span class="small muted">${esc(tr('للتحقق من ملف متجرك'))}</span>`, {
    wide: true, onOk: async f => { const map = { out: {}, in: {} }; $$('[data-m]', d).forEach(i => { const [g, k] = i.dataset.m.split('.'); if (i.value.trim()) map[g][k] = i.value.trim(); });
      await db.rpc('chan_save', { p_company: S.cid, p: { id: c ? c.id : null, kind: f.kind, name: f.name, warehouse: f.wh || null, price_list: f.pl || null, markup: f.markup || 0, incl: !!f.incl, map, active: c ? !!f.active : true } });
      toast(tr('تم الحفظ')); route(); } });
  $('#chps', d).onclick = () => { const p = SXB.PRESETS.shopify; $$('[data-m]', d).forEach(i => { const [g, k] = i.dataset.m.split('.'); if (p[g] && p[g][k]) i.value = p[g][k]; }); $$('details', d).forEach(x => x.open = true); };
}
async function chExport(c) {
  const d = modal(tr('ملف المخزون والأسعار') + ' · ' + uN(c.name), `<label class="row small" style="gap:6px"><input type="checkbox" id="chco" style="width:auto" ${c.last_export_at ? 'checked' : ''}> ${esc(tr('ما تغيّر فقط منذ آخر ملف رُفع'))}</label><div id="chcx" style="margin-top:8px"></div>`, { ok: null });
  const load = async () => { const box = $('#chcx', d); box.innerHTML = `<p class="muted">${esc(tr('جاري التحميل…'))}</p>`;
    try { const r = await db.rpc('chan_stock_file', { p_channel: c.id, p_changed_only: $('#chco', d).checked, p_mark: false });
      box.innerHTML = `<p><b class="num">${r.count}</b> ${esc(tr('صنف'))}${r.since ? ' · ' + esc(tr('منذ')) + ' ' + x5Time(r.since) : ''}</p>${tbl([{ t: 'الرمز', h: x => `<span class="num">${esc(x.sku)}</span>` }, { t: 'الصنف', k: 'name' }, { t: 'الكمية', r: 1, h: x => `<span class="num">${x.qty}</span>` }, { t: 'السعر', r: 1, h: x => money(x.price) }], r.rows.slice(0, 50), { search: false, page: false })}
        <div class="row" style="gap:6px;margin-top:8px"><button type="button" class="btn pri" id="chdl" ${r.count ? '' : 'disabled'}>${esc(tr('تنزيل CSV'))}</button><button type="button" class="btn" id="chdx" ${r.count ? '' : 'disabled'}>Excel</button></div>
        <p class="small muted">${esc(tr('التنزيل يحفظ هذا الملف على أنه آخر ملف رُفع، فيعرض «ما تغيّر فقط» الفروق بعده.'))}</p>`;
      const go = async kind => { const r2_ = await db.rpc('chan_stock_file', { p_channel: c.id, p_changed_only: $('#chco', d).checked, p_mark: true }); const rows = SXB.stockRows(r2_.rows, (c.map || {}).out);
        if (kind === 'csv') anSave(new Blob([SXB.toCsv(rows)], { type: 'text/csv;charset=utf-8' }), 'stock-' + c.kind + '-' + today() + '.csv'); else sxSave(rows, 'stock-' + c.kind + '-' + today());
        toast(tr('نُزّل الملف، ارفعه في لوحة متجرك')); };
      $('#chdl', box).onclick = () => go('csv'); $('#chdx', box).onclick = () => go('xlsx');
    } catch (e) { showErr(box, e); } };
  $('#chco', d).onchange = load; load();
}
function chImport(c) {
  const d = modal(tr('استيراد ملف الطلبات') + ' · ' + uN(c.name), `<p class="small muted" style="margin-top:0">${esc(tr('نزّل ملف الطلبات من لوحة متجرك (Excel أو CSV)، سطر لكل بند. يُقرأ بأسماء الأعمدة في إعداد القناة. الطلب المستورد من قبل لا يتكرر.'))}</p>
    <label class="btn pri" style="margin:0;color:var(--prim-ink)">${esc(tr('اختيار الملف'))}<input type="file" id="chif" accept=".xlsx,.csv" hidden></label><div id="chib" style="margin-top:10px"></div>`, { wide: true, ok: null });
  $('#chif', d).onchange = async ev => { const file = ev.target.files[0], box = $('#chib', d); if (!file) return;
    let sh; try { sh = await readSheetFile(file); } catch (e) { return showErr(box, e); }
    const o = SXB.orderRows(sh.hdr, sh.body.map(x => x.r), (c.map || {}).in);
    if (o.missing.length) { box.innerHTML = `<div class="err">${esc(tr('لم أجد أعمدة'))}: ${o.missing.map(k => esc(tr(CH_IN[k]))).join('، ')}. ${esc(tr('اكتب أسماءها في إعداد القناة.'))}</div><p class="small muted" dir="ltr">${sh.hdr.map(h => esc(h)).join(' · ')}</p>`; return; }
    box.innerHTML = `<div class="note"><b class="num">${o.orders}</b> ${esc(tr('طلب'))} · <b class="num">${o.rows.length}</b> ${esc(tr('سطر'))}</div><button type="button" class="btn pri" id="chig">${esc(tr('استيراد'))}</button><div id="chir"></div>`;
    $('#chig', box).onclick = e => busy(e.target, async () => { try { const r = await db.rpc('chan_import', { p_channel: c.id, p_rows: o.rows });
      $('#chir', box).innerHTML = `<div class="note">${esc(tr('أُضيف'))} <b class="num">${r.added}</b> · ${esc(tr('مستورد من قبل'))} <b class="num">${r.skipped}</b>${r.errors.length ? ' · ' + esc(tr('أخطاء')) + ' <b class="num">' + r.errors.length + '</b>' : ''} · <a href="#/shoporders">${esc(tr('الطلبات المستوردة'))}</a></div>
        ${r.errors.length ? tbl([{ t: 'رقم الطلب', h: x => `<span class="num">${esc(x.ext)}</span>` }, { t: 'السبب', h: x => esc(tr(x.why.split(':')[0])) + esc(x.why.includes(':') ? ':' + x.why.split(':').slice(1).join(':') : '') }], r.errors, { search: false, page: false }) : ''}`; } catch (er) { showErr($('#chir', box), er); } });
  };
}

/* ----- 5. audience segments and marketing consent ----- */
const SEG_RFM = { champions: 'الأفضل', loyal: 'الأوفياء', promising: 'واعدون', new: 'جدد', at_risk: 'معرضون للفقد', lost: 'منقطعون' };
const conIcons = c => Object.keys(MK_CH).filter(k => (c || {})[k] === true).map(k => bdg(MK_CH[k], 'ok')).join(' ') || '<span class="muted small">—</span>';
VIEWS['#/audience'] = async (page, arg, q) => {
  if (!can('sales') && !can('mkt')) return sxNoPerm(page);
  const [segs, ts, camps, items] = await Promise.all([db.get('mkt_segments', { company_id: 'eq.' + S.cid, order: 'name' }), db.get('sales_territories', { company_id: 'eq.' + S.cid, select: 'id,name', order: 'name' }).catch(() => []),
    db.get('marketing_campaigns', { company_id: 'eq.' + S.cid, select: 'id,name', order: 'created_at.desc', limit: 200 }).catch(() => []), db.get('items', { company_id: 'eq.' + S.cid, active: 'eq.true', select: 'id,name,category', order: 'name', limit: 3000 }).catch(() => [])]);
  const cur = segs.find(s => s.id === (q && q.get('s'))) || null, rl = cur ? cur.rules : { days: 365 };
  const cats = [...new Set(items.map(i => i.category).filter(Boolean))].sort();
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('شرائح الجمهور'))}</h1><div class="muted small">${esc(tr('عملاء حسب المدينة والمنطقة والمشتريات وقيمتها وتكرارها وآخر شراء والموافقة على التواصل.'))}</div></div>
      <div class="row">${segs.length ? `<select id="sgs" aria-label="${esc(tr('الشرائح المحفوظة'))}"><option value="">${esc(tr('شريحة جديدة'))}</option>${segs.map(s => opt(s.id, uN(s.name), cur ? cur.id : '')).join('')}</select>` : ''}</div></div>
    <form class="card fg" id="sgf">${field('المدن (افصل بفاصلة)', inp('cities', (rl.cities || []).join('، ')))}${field('المناطق البيعية', sxMulti('terrs', ts, rl.territories || []))}
      ${field('خلال آخر (يوم)', inp('days', rl.days || 365, 'type="number" min="1" max="3660"'))}${field('عدد الفواتير من', inp('min_orders', rl.min_orders ?? '', 'type="number" min="0"'))}${field('إلى', inp('max_orders', rl.max_orders ?? '', 'type="number" min="0"'))}
      ${field('قيمة المشتريات من', inp('min_value', rl.min_value ?? '', 'type="number" min="0" step="0.01"'))}${field('إلى', inp('max_value', rl.max_value ?? '', 'type="number" min="0" step="0.01"'))}
      ${field('اشترى خلال آخر (يوم)', inp('active_within', rl.active_within ?? '', 'type="number" min="1"'))}${field('لم يشترِ منذ (يوم)', inp('lapsed_over', rl.lapsed_over ?? '', 'type="number" min="1"'))}
      ${field('اشترى الصنف', sxSel('item', items, rl.item || ''))}${field('أو من الفئة', `<select name="category"><option value="">—</option>${cats.map(c => opt(c, c, rl.category || '')).join('')}</select>`)}
      ${field('وافق على التواصل عبر', `<select name="consent"><option value="">${esc(tr('لا يشترط'))}</option>${Object.entries(MK_CH).map(([k, t]) => opt(k, tr(t), rl.consent || '')).join('')}</select>`)}
      <div class="wide"><span class="small">${esc(tr('فئة العميل'))}:</span> ${Object.entries(SEG_RFM).map(([k, t]) => `<label class="small" style="margin-inline-end:10px"><input type="checkbox" name="rfm_${k}" style="width:auto" ${(rl.rfm || []).includes(k) ? 'checked' : ''}> ${esc(tr(t))}</label>`).join('')}</div>
      <div class="wide row" style="gap:6px"><button class="btn pri">${esc(tr('عرض العملاء'))}</button><button type="button" class="btn" id="sgv">${esc(tr(cur ? 'حفظ التعديل' : 'حفظ الشريحة'))}</button></div></form>
    <div id="sgr"></div>
    <p class="small muted">${esc(tr('الفئات من حداثة الشراء وتكراره وقيمته مقارنة ببقية عملائك. التواصل التسويقي لمن وافق فقط: البريد من شاشة الرسائل التسويقية ويخرج من بريد منشأتك، والواتساب من جوالك.'))}</p>`;
  const rules = () => { const f = formData($('#sgf', page)), r = {};
    const cs = snSplit(f.cities); if (cs.length) r.cities = cs; const tt = sxPicked(page, 'terrs'); if (tt.length) r.territories = tt;
    ['days', 'min_orders', 'max_orders', 'min_value', 'max_value', 'active_within', 'lapsed_over'].forEach(k => { if (f[k] !== '' && f[k] != null) r[k] = +f[k]; });
    if (f.item) r.item = f.item; if (f.category) r.category = f.category; if (f.consent) r.consent = f.consent;
    const rf = Object.keys(SEG_RFM).filter(k => f['rfm_' + k]); if (rf.length) r.rfm = rf; return r; };
  if ($('#sgs', page)) $('#sgs', page).onchange = e => location.hash = '#/audience' + (e.target.value ? '?s=' + e.target.value : '');
  let last = null;
  const show = async () => { const box = $('#sgr', page); box.innerHTML = `<p class="muted">${esc(tr('جاري التحميل…'))}</p>`;
    try { const r = await db.rpc('seg_members', { p_company: S.cid, p_rules: rules() }); last = r;
      box.innerHTML = `<div class="grid" style="margin:10px 0"><div class="card kpi"><div class="muted small">${esc(tr('العملاء'))}</div><div class="v num">${r.count}</div></div><div class="card kpi"><div class="muted small">${esc(tr('مشترياتهم في المدة'))}</div><div class="v num">${money(r.value)}</div></div></div>
        <div class="row" style="gap:6px;margin-bottom:6px"><button type="button" class="btn sm" id="sgx">Excel</button>${sxPrintBtn('sgp')}</div><div id="sgt">${tbl([{ t: 'العميل', h: x => `<span data-nt>${esc(x.name)}</span>` }, { t: 'المدينة', h: x => esc(x.city || '—') },
          { t: 'الفواتير', r: 1, h: x => `<span class="num">${x.orders}</span>` }, { t: 'القيمة', r: 1, h: x => money(x.value) }, { t: 'آخر شراء', h: x => sxDate(x.last) }, { t: 'الفئة', h: x => x.rfm ? esc(tr(SEG_RFM[x.rfm])) : '—' },
          { t: 'الموافقة', h: x => conIcons(x.consent) }, { t: '', h: x => x.consent && x.consent.whatsapp === true && SXB.waNo(x.phone) ? `<a class="btn sm" target="_blank" rel="noopener" href="https://wa.me/${SXB.waNo(x.phone)}">${esc(tr('واتساب'))}</a>` : '' }], r.rows, { empty: 'لا يوجد عملاء بهذه الشروط' })}</div>`;
      $('#sgx', box).onclick = () => sxSave([[tr('العميل'), tr('الجوال'), tr('البريد'), tr('المدينة'), tr('الفواتير'), tr('القيمة'), tr('آخر شراء'), tr('الفئة'), tr('الموافقة')],
        ...r.rows.map(x => [x.name, x.phone || '', x.email || '', x.city || '', x.orders, +x.value, x.last || '', x.rfm ? tr(SEG_RFM[x.rfm]) : '', Object.keys(MK_CH).filter(k => (x.consent || {})[k] === true).map(k => tr(MK_CH[k])).join('، ')])], 'segment-' + today());
      $('#sgp', box).onclick = () => printBlock($('#sgt', box), tr('شرائح الجمهور') + (cur ? ' · ' + cur.name : ''));
    } catch (e) { showErr(box, e); } };
  $('#sgf', page).onsubmit = e => { e.preventDefault(); show(); };
  $('#sgv', page).onclick = () => modal(tr(cur ? 'حفظ التعديل' : 'حفظ الشريحة'), `<div class="fg">${field('اسم الشريحة', inp('n', cur ? cur.name : '', 'required maxlength="80"'))}${field('الحملة', sxSel('c', camps, cur ? cur.campaign_id || '' : ''))}${field('ملاحظة', inp('note', cur ? cur.note || '' : '', 'maxlength="500"'), 'wide')}</div>`,
    { onOk: async f => { const id = await db.rpc('seg_save', { p_company: S.cid, p: { id: cur ? cur.id : null, name: f.n, rules: rules(), campaign: f.c || null, note: f.note } }); toast(tr('تم الحفظ')); if (location.hash === '#/audience?s=' + id) route(); else location.hash = '#/audience?s=' + id; } });
  if (cur) show();
};
VIEWS['#/consents'] = async (page, arg) => {
  if (!can('sales') && !can('mkt')) return sxNoPerm(page);
  const custs = await db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.customer', select: 'id,name,phone,email', order: 'name', limit: 5000 });
  const recent = await db.get('mkt_consents', { company_id: 'eq.' + S.cid, party_id: 'not.is.null', order: 'at.desc', limit: 100 }).catch(() => []);
  const pm = {}; custs.forEach(c => pm[c.id] = c.name);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('الموافقة على التسويق'))}</h1><div class="muted small">${esc(tr('موافقة كل عميل على التواصل التسويقي لكل قناة، وسجلها، ورابط خاص يسحب منه موافقته.'))}</div></div></div>
    <div class="note small">${esc(tr('السجل لا يُعدّل ولا يُحذف: السحب سطر جديد. واجبات حماية البيانات الشخصية على منشأتكم (للتحقق من النظام ولوائحه)، ووعد يحفظ الدليل وينفذ السحب.'))}</div>
    <div class="card fg">${field('العميل', `<select id="cnp">${none(arg || '')}${custs.map(c => opt(c.id, uN(c.name) + (c.phone ? ' · ' + c.phone : ''), arg || '')).join('')}</select>`, 'wide')}</div><div id="cnb"></div>
    <div class="card"><h2>${esc(tr('آخر التغييرات'))}</h2>${tbl([{ t: 'العميل', h: x => `<a href="#/consents/${x.party_id}" data-nt>${esc(pm[x.party_id] || '')}</a>` }, { t: 'القناة', h: x => esc(tr(MK_CH[x.channel])) },
      { t: 'الحالة', h: x => bdg(x.granted ? 'موافق' : 'سُحبت الموافقة', x.granted ? 'ok' : 'bad') }, { t: 'المصدر', h: x => esc(tr(CN_SRC[x.source] || x.source)) }, { t: 'الوقت', h: x => x5Time(x.at) }], recent, { empty: 'لا توجد سجلات بعد' })}</div>`;
  const one = async id => { const box = $('#cnb', page); if (!id) { box.innerHTML = ''; return; }
    const v = await db.rpc('consent_view', { p_company: S.cid, p_party: id });
    box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:6px"><h2 data-nt>${esc(pm[id] || '')}</h2><div class="row" style="gap:6px"><button class="btn sm pri" id="cng">${esc(tr('تسجيل موافقة'))}</button><button class="btn sm" id="cnw">${esc(tr('سحب موافقة'))}</button><button class="btn sm" id="cnl">${esc(tr('رابط إلغاء الاشتراك'))}</button></div></div>
      <p>${Object.entries(MK_CH).map(([k, t]) => `${esc(tr(t))}: ${v.now[k] === true ? bdg('موافق', 'ok') : v.now[k] === false ? bdg('سُحبت الموافقة', 'bad') : bdg('لم يُسأل')}`).join(' · ')}</p>
      ${tbl([{ t: 'القناة', h: x => esc(tr(MK_CH[x.channel])) }, { t: 'الحالة', h: x => bdg(x.granted ? 'موافق' : 'سُحبت الموافقة', x.granted ? 'ok' : 'bad') }, { t: 'المصدر', h: x => esc(tr(CN_SRC[x.source] || x.source)) },
        { t: 'الدليل', h: x => `<span data-nt>${esc(x.evidence || '')}</span>` }, { t: 'الوقت', h: x => x5Time(x.at) }], v.log, { empty: 'لا يوجد سجل', search: false })}<div id="cnlk"></div></div>`;
    const dlg = g => modal(tr(g ? 'تسجيل موافقة' : 'سحب موافقة'), `<div class="fg"><div class="wide">${Object.entries(MK_CH).map(([k, t]) => `<label class="small" style="margin-inline-end:10px"><input type="checkbox" name="c_${k}" style="width:auto"> ${esc(tr(t))}</label>`).join('')}</div>
      ${field(g ? 'كيف وافق؟ (نموذج موقع، رسالة منه بتاريخ…)' : 'ملاحظة', inp('ev', '', (g ? 'required ' : '') + 'maxlength="500"'), 'wide')}</div>`, { onOk: async f => {
        const ch = Object.keys(MK_CH).filter(k => f['c_' + k]); if (!ch.length) throw new Error(tr('اختر قناة واحدة على الأقل'));
        await db.rpc('consent_set', { p_company: S.cid, p: { party: id, channels: ch, granted: g, evidence: f.ev } }); toast(tr('تم الحفظ')); one(id); } });
    $('#cng', box).onclick = () => dlg(true); $('#cnw', box).onclick = () => dlg(false);
    $('#cnl', box).onclick = async () => { const k = await db.rpc('unsub_link', { p_company: S.cid, p_party: id }), url = location.origin + location.pathname + '#/unsub/' + k;
      $('#cnlk', box).innerHTML = `<p class="small">${esc(tr('ضع هذا الرابط في رسائلك التسويقية لهذا العميل:'))} <a dir="ltr" href="${esc(url)}" target="_blank" rel="noopener">${esc(url)}</a></p>`;
      try { await navigator.clipboard.writeText(url); toast(tr('نُسخ الرابط')); } catch (e) {} };
  };
  $('#cnp', page).onchange = e => one(e.target.value);
  if (arg) one(arg);
};
const CN_SRC = { staff: 'الموظف', form: 'نموذج الموقع', link: 'رابط العميل', event: 'تسجيل فعالية', import: 'استيراد' };

/* ----- 6. events and exhibitions ----- */
const EV_ST = { planned: ['مخططة', 'info'], open: ['التسجيل مفتوح', 'ok'], done: ['انتهت', ''], cancelled: ['ملغاة', 'bad'] };
const RG_ST = { registered: ['مسجل', 'info'], attended: ['حضر', 'ok'], no_show: ['لم يحضر', 'wait'], cancelled: ['ألغى', 'bad'] };
VIEWS['#/events'] = async (page, arg) => {
  if (!can('sales') && !can('mkt')) return sxNoPerm(page);
  if (arg) return evView(page, arg);
  const rows = await db.rpc('event_summary', { p_company: S.cid });
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('الفعاليات والمعارض'))}</h1><div class="muted small">${esc(tr('التسجيل والحضور والمتابعة، والفرص التي جاءت من كل فعالية وتكلفة الحاضر.'))}</div></div><div class="row"><button class="btn pri" id="evn">${esc(tr('فعالية جديدة'))}</button></div></div>
    ${tbl([{ t: 'الرقم', h: e => `<span class="num">${esc(e.no)}</span>` }, { t: 'الفعالية', k: 'name' }, { t: 'النوع', h: e => esc(tr(EV_KIND[e.kind])) }, { t: 'التاريخ', h: e => sxDate(e.starts) + (e.ends !== e.starts ? ' – ' + sxDate(e.ends) : '') },
      { t: 'المدينة', h: e => esc(e.city || '—') }, { t: 'الحالة', h: e => bdg(EV_ST[e.status][0], EV_ST[e.status][1]) }, { t: 'المسجلون', r: 1, h: e => `<span class="num">${e.reg}${e.capacity ? ' / ' + e.capacity : ''}</span>` },
      { t: 'الحضور', r: 1, h: e => `<span class="num">${e.att}</span>` }, { t: 'فرص', r: 1, h: e => `<span class="num">${e.leads}</span>` }, { t: 'مكسوبة', r: 1, h: e => `<span class="num">${e.won}</span>` }, { t: 'القيمة المتوقعة', r: 1, h: e => money(e.revenue) },
      { t: 'تكلفة الحاضر', r: 1, h: e => money(e.per_att) }], rows, { empty: 'لا توجد فعاليات بعد', onRow: true })}`;
  $('#evn', page).onclick = () => evForm(null);
  bindRows(page, rows, e => location.hash = '#/events/' + e.id);
};
async function evForm(e) {
  const camps = await db.get('marketing_campaigns', { company_id: 'eq.' + S.cid, select: 'id,name', order: 'created_at.desc', limit: 200 }).catch(() => []);
  const v = e || { kind: 'exhibition', status: 'planned', starts: today(), ends: today(), spent: 0 };
  modal(e ? tr('تعديل الفعالية') : tr('فعالية جديدة'), `<div class="fg">${field('اسم الفعالية', inp('name', v.name || '', 'required maxlength="120"'), 'wide')}${field('النوع', `<select name="kind">${Object.entries(EV_KIND).map(([k, t]) => opt(k, tr(t), v.kind)).join('')}</select>`)}
      ${field('الحالة', `<select name="status">${Object.entries(EV_ST).map(([k, t]) => opt(k, tr(t[0]), v.status)).join('')}</select>`)}${field('من', inp('starts', v.starts, 'type="date" required'))}${field('إلى', inp('ends', v.ends, 'type="date" required'))}${field('الوقت', inp('at_time', v.at_time || '', 'type="time"'))}
      ${field('المكان', inp('venue', v.venue || '', 'maxlength="200"'))}${field('المدينة', inp('city', v.city || '', 'maxlength="60"'))}${field('السعة', inp('capacity', v.capacity || '', 'type="number" min="1"'))}
      ${field('الميزانية', inp('budget', v.budget ?? '', 'type="number" min="0" step="0.01"'))}${field('المصروف الفعلي', inp('spent', v.spent || 0, 'type="number" min="0" step="0.01"'))}${field('الحملة', sxSel('campaign', camps, v.campaign_id || ''))}
      <label class="row small wide" style="gap:6px"><input type="checkbox" name="reg_public" style="width:auto" ${v.reg_public ? 'checked' : ''}> ${esc(tr('رابط تسجيل عام يرسله الفريق أو يُنشر'))}</label>
      ${field('نبذة للمسجلين', `<textarea name="intro" rows="2" maxlength="1000">${esc(v.intro || '')}</textarea>`, 'wide')}${field('نص الموافقة على التواصل (اختياري)', `<textarea name="consent" rows="2" maxlength="1000">${esc(v.consent_text || '')}</textarea>`, 'wide')}</div>`, {
    wide: true, onOk: async f => { const id = await db.rpc('event_save', { p_company: S.cid, p: Object.assign({}, f, { id: e ? e.id : null, campaign: f.campaign || null, reg_public: !!f.reg_public }) }); toast(tr('تم الحفظ')); if (location.hash === '#/events/' + id) route(); else location.hash = '#/events/' + id; } });
}
async function evView(page, id) {
  const [[e], regs] = await Promise.all([db.get('mkt_events', { id: 'eq.' + id }), db.get('mkt_event_regs', { event_id: 'eq.' + id, order: 'created_at' })]);
  if (!e) { page.innerHTML = `<div class="note">${esc(tr('الفعالية غير موجودة'))}</div>`; return; }
  const url = location.origin + location.pathname + '#/evreg/' + e.key, live = regs.filter(r => r.status !== 'cancelled');
  page.innerHTML = `<div class="head"><div><h1>${esc(uN(e.name))} <span class="muted num small">${esc(e.no)}</span></h1><div class="muted small">${esc(tr(EV_KIND[e.kind]))} · ${sxDate(e.starts)}${e.ends !== e.starts ? ' – ' + sxDate(e.ends) : ''}${e.at_time ? ' · <span class="num">' + esc(e.at_time) + '</span>' : ''}${e.venue || e.city ? ' · ' + esc([e.venue, e.city].filter(Boolean).join('، ')) : ''} · ${bdg(EV_ST[e.status][0], EV_ST[e.status][1])}</div></div>
      <div class="row" style="flex-wrap:wrap"><a class="btn" href="#/events">${esc(tr('رجوع'))}</a><button class="btn" id="eve">${esc(tr('تعديل'))}</button><button class="btn" id="eva">+ ${esc(tr('تسجيل'))}</button><button class="btn" id="evi">${esc(tr('استيراد من Excel'))}</button>
        <button class="btn" id="evf">${esc(tr('فرص للحاضرين'))}</button>${sxPrintBtn('evp')}<button class="btn" id="evb">${esc(tr('طباعة البطاقات'))}</button></div></div>
    ${e.reg_public ? `<div class="note small">${esc(tr('رابط التسجيل العام'))}: <a dir="ltr" href="${esc(url)}" target="_blank" rel="noopener">${esc(url)}</a></div>` : ''}
    <div class="grid" style="margin-bottom:12px"><div class="card kpi"><div class="muted small">${esc(tr('المسجلون'))}</div><div class="v num">${live.length}${e.capacity ? ' / ' + e.capacity : ''}</div></div>
      <div class="card kpi"><div class="muted small">${esc(tr('الحضور'))}</div><div class="v num">${regs.filter(r => r.status === 'attended').length}</div></div><div class="card kpi"><div class="muted small">${esc(tr('فرص'))}</div><div class="v num">${regs.filter(r => r.lead_id).length}</div></div></div>
    <form class="card row" id="evc" style="gap:6px;align-items:end">${field('تسجيل الحضور: رمز التسجيل أو الجوال', inp('c', '', 'required maxlength="20" dir="ltr" autocomplete="off"'))}<button class="btn pri">${esc(tr('تسجيل الحضور'))}</button><span id="evcm" class="small" role="status"></span></form>
    <div id="evt">${tbl([{ t: 'الرمز', h: r => `<b class="num">${esc(r.code)}</b>` }, { t: 'الاسم', h: r => `<span data-nt>${esc(r.name)}</span>` }, { t: 'الجهة', h: r => `<span data-nt>${esc(r.org || '')}</span>` },
      { t: 'الجوال', h: r => `<span class="num" dir="ltr">${esc(r.phone || '')}</span>` }, { t: 'الحالة', h: r => `<select data-rs="${r.id}" aria-label="${esc(tr('الحالة'))}">${Object.entries(RG_ST).map(([k, t]) => opt(k, tr(t[0]), r.status)).join('')}</select>` },
      { t: 'موافقة التواصل', h: r => r.consent_at ? bdg('موافق', 'ok') : '—' }, { t: 'الفرصة', h: r => r.lead_id ? `<a href="#/crm/${r.lead_id}">${esc(tr('فتح'))}</a>` : '—' }], regs, { empty: 'لا يوجد مسجلون بعد' })}</div>`;
  $('#eve', page).onclick = () => evForm(e);
  $('#evc', page).onsubmit = async ev => { ev.preventDefault(); const i = $('[name=c]', page), m = $('#evcm', page);
    try { const r = await db.rpc('event_checkin', { p_event: id, p_code: i.value }); m.innerHTML = `<span class="ok">${esc(uN(r.name))}${r.org ? ' · ' + esc(r.org) : ''} ${esc(tr(r.again ? '(سُجل حضوره من قبل)' : 'حضر'))}</span>`; i.value = ''; i.focus(); if (!r.again) setTimeout(() => route(), 1500); }
    catch (er) { m.innerHTML = `<span class="bad">${esc(er.message)}</span>`; } };
  $$('[data-rs]', page).forEach(s => s.onchange = async () => { try { await db.rpc('event_reg_set', { p_reg: s.dataset.rs, p_status: s.value }); toast(tr('تم الحفظ')); } catch (er) { toast(er.message); } });
  $('#eva', page).onclick = () => modal(tr('تسجيل'), `<div class="fg">${field('الاسم', inp('name', '', 'required maxlength="120"'))}${field('الجوال', inp('phone', '', 'dir="ltr" inputmode="tel"'))}${field('البريد', inp('email', '', 'type="email" dir="ltr"'))}
      ${field('الجهة', inp('org', '', 'maxlength="120"'))}${field('المسمى', inp('job_title', '', 'maxlength="80"'))}${field('المدينة', inp('city', '', 'maxlength="60"'))}${field('الاهتمام', inp('interest', '', 'maxlength="500"'), 'wide')}</div>`,
    { onOk: async f => { const c = await db.rpc('event_reg_add', { p_event: id, p: f }); toast(tr('رمز التسجيل') + ' ' + c); route(); } });
  $('#evi', page).onclick = () => { const d = modal(tr('استيراد من Excel'), `<p class="small muted">${esc(tr('الأعمدة: الاسم، الجوال، البريد، الجهة، المسمى، المدينة.'))}</p><label class="btn pri" style="margin:0;color:var(--prim-ink)">${esc(tr('اختيار الملف'))}<input type="file" id="evif" accept=".xlsx,.csv" hidden></label><div id="evir"></div>`, { ok: null });
    $('#evif', d).onchange = async ev => { const file = ev.target.files[0]; if (!file) return; let sh; try { sh = await readSheetFile(file); } catch (er) { return showErr($('#evir', d), er); }
      const cols = [['name', 'الاسم', 'name|full name'], ['phone', 'الجوال', 'phone|mobile'], ['email', 'البريد', 'email|e-mail'], ['org', 'الجهة', 'company|organisation|organization'], ['job_title', 'المسمى', 'title|job title'], ['city', 'المدينة', 'city']];
      const idx = mapHeadersBy(cols, sh.hdr); let ok = 0; const bad = [];
      if (!('name' in idx)) return showErr($('#evir', d), new Error(tr('لم أجد عمود الاسم')));
      for (const { r, no } of sh.body.slice(0, 1000)) { const p = {}; Object.entries(idx).forEach(([k, i]) => { if (r[i] != null && String(r[i]).trim()) p[k] = String(r[i]).trim(); }); p.source = 'import';
        try { await db.rpc('event_reg_add', { p_event: id, p }); ok++; } catch (er) { bad.push(no + ': ' + er.message); } }
      $('#evir', d).innerHTML = `<div class="note">${esc(tr('أُضيف'))} <b class="num">${ok}</b>${bad.length ? ' · ' + esc(tr('أخطاء')) + ' <b class="num">' + bad.length + '</b>' : ''}</div>${bad.slice(0, 30).map(x => `<div class="small bad">${esc(x)}</div>`).join('')}`; d.addEventListener('close', () => route(), { once: true }); }; };
  $('#evf', page).onclick = async () => { if (!await confirmBox(tr('فرص للحاضرين'), tr('تُنشأ فرصة متابعة لكل من حضر ولم تُنشأ له فرصة، مربوطة بحملة الفعالية.'), tr('إنشاء'))) return;
    const n = await db.rpc('event_followup', { p_event: id }); toast(tr('أُنشئت') + ' ' + n); route(); };
  $('#evp', page).onclick = () => printBlock($('#evt', page), e.name + ' · ' + tr('قائمة المسجلين'));
  $('#evb', page).onclick = () => { const w = document.createElement('div'); w.className = 'pdoc';
    w.innerHTML = `<div style="display:grid;grid-template-columns:1fr 1fr;gap:6mm">${live.map(r => `<div style="border:0.6pt solid #999;border-radius:3mm;padding:5mm;text-align:center;break-inside:avoid;min-height:42mm">
      <div style="font-size:9pt;color:#555">${esc(uN(e.name))}</div><div style="font-size:16pt;font-weight:700;margin:3mm 0" data-nt>${esc(r.name)}</div><div data-nt>${esc(r.org || '')}</div><div class="num" style="font-size:14pt;letter-spacing:2px;margin-top:3mm">${esc(r.code)}</div></div>`).join('')}</div>`;
    printWith(w, '@page{size:A4 portrait;margin:10mm}'); };
}

