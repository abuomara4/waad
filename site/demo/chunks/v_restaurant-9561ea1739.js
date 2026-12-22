void 'v';   // not strict, as inside the page
/* ===== restaurant mode (0182) =====
   #/tables   — the floor: each table free or busy (order total, minutes open), takeaway orders; open → the order screen
   #/order/<id|new?t=table> — menu grid, add-ons dialog, «إرسال للمطبخ», pay through pos_order_pay on the cashier's open shift
   #/kitchen  — kitchen screen: tickets new → preparing → ready → served, refreshes itself every 10 seconds
   #/restsetup — tables and add-on groups (owner/admin/finance), and the switch between retail and restaurant POS */
const restOn = () => (S.company || {}).pos_mode === 'restaurant';
const minsAgo = t => Math.max(0, Math.round((Date.now() - new Date(t).getTime()) / 60000));
let restTimer = null;
const restTick = (fn, ms, h) => { clearInterval(restTimer); restTimer = setInterval(() => { if (!location.hash.startsWith(h) || document.querySelector('dialog[open]')) { if (!location.hash.startsWith(h)) clearInterval(restTimer); return; } fn().catch(() => {}); }, ms); };

async function restMenu() {
  const [items, groups] = await Promise.all([db.get('items', { company_id: 'eq.' + S.cid, active: 'eq.true', order: 'category,name', select: 'id,code,name,name_en,sale_price,vat_rate,category,barcode,type,track_serial' }),
    db.get('modifier_groups', { company_id: 'eq.' + S.cid, active: 'eq.true', order: 'name' }).catch(() => [])]);
  return { items: items.filter(i => !i.track_serial && !/^PRJ-/.test(i.code || '')), groups };
}
const restLinePrice = (l, im) => n0((im[l.item] || {}).sale_price) + (l.mods || []).reduce((a, m) => a + n0(m.price), 0);
const restTotals = (lines, im) => { let net = 0, vat = 0; const vr = []; lines.forEach(l => { const a = r2(n0(l.qty) * restLinePrice(l, im)); net += a; vr.push([a, n0((im[l.item] || {}).vat_rate ?? 15)]); }); vat = vatByRate(vr); return { net: r2(net), vat: r2(vat), total: r2(net + vat) }; };

VIEWS['#/tables'] = async page => {
  if (!can('sales')) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const draw = async () => {
    const [tables, orders, menu] = await Promise.all([db.get('pos_tables', { company_id: 'eq.' + S.cid, active: 'eq.true', order: 'sort,name' }),
      db.get('pos_orders', { company_id: 'eq.' + S.cid, status: 'eq.open', order: 'opened_at' }), restMenu()]);
    const im = {}; menu.items.forEach(i => im[i.id] = i);
    const areas = [...new Set(tables.map(t => t.area || ''))];
    const card = (t, o) => `<a class="card" href="${o ? '#/order/' + o.id : '#/order/new?t=' + t.id}" style="text-align:center;padding:14px;text-decoration:none;color:inherit;border:2px solid ${o ? 'var(--wait, #C9B27B)' : 'var(--line3)'}">
      <b style="font-size:1.2em">${esc(t.name)}</b><div class="small muted">${t.seats} ${esc(tr('مقاعد'))}</div>
      ${o ? `<div class="num" style="margin-top:6px">${money(restTotals(o.lines, im).total)}</div><div class="small muted num">${minsAgo(o.opened_at)} ${esc(tr('دقيقة'))}</div>` : `<div class="small ok" style="margin-top:6px">${esc(tr('متاحة'))}</div>`}</a>`;
    const take = orders.filter(o => !o.table_id);
    page.innerHTML = `<div class="head"><div><h1>${esc(tr('الطاولات'))}</h1><div class="muted">${esc(tr('اضغط طاولة لفتح طلبها أو متابعته.'))}</div></div>
        <div class="row" style="gap:6px;flex-wrap:wrap"><a class="btn pri" href="#/order/new">${esc(tr('+ طلب سفري'))}</a><a class="btn" href="#/kitchen">${esc(tr('شاشة المطبخ'))}</a><a class="btn" href="#/pos">${esc(tr('نقطة البيع'))}</a>${has('owner', 'admin', 'finance') ? `<a class="btn" href="#/restsetup">${esc(tr('إعداد المطعم'))}</a>` : ''}</div></div>
      ${!tables.length ? `<div class="note">${esc(tr('أضف الطاولات من «إعداد المطعم».'))}</div>` : ''}
      ${areas.map(a => `${a ? `<h2>${esc(a)}</h2>` : ''}<div style="display:grid;grid-template-columns:repeat(auto-fill,minmax(130px,1fr));gap:10px;margin-bottom:14px">${tables.filter(t => (t.area || '') === a).map(t => card(t, orders.find(o => o.table_id === t.id))).join('')}</div>`).join('')}
      ${take.length ? `<h2>${esc(tr('طلبات سفري مفتوحة'))}</h2><div class="card">${tbl([{ t: 'الطلب', h: o => `<span class="num">${esc(o.no || '')}</span>` }, { t: 'منذ', h: o => `<span class="num">${minsAgo(o.opened_at)}</span> ${esc(tr('دقيقة'))}` }, { t: 'الإجمالي', r: 1, h: o => money(restTotals(o.lines, im).total) }], take, { onRow: true })}</div>` : ''}`;
    if (take.length) bindRows(page, take, o => location.hash = '#/order/' + o.id);
  };
  await draw(); restTick(draw, 20000, '#/tables');
};

VIEWS['#/order'] = async (page, arg, q) => {
  if (!can('sales')) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const [menu, tables, shifts] = await Promise.all([restMenu(), db.get('pos_tables', { company_id: 'eq.' + S.cid, active: 'eq.true', order: 'sort,name' }),
    db.get('pos_shifts', { company_id: 'eq.' + S.cid, opened_by: 'eq.' + ((S.session || {}).user || {}).id, status: 'eq.open', select: 'id,no' }).catch(() => [])]);
  const im = {}; menu.items.forEach(i => im[i.id] = i);
  let o = arg && arg !== 'new' ? (await db.get('pos_orders', { id: 'eq.' + arg }))[0] : null;
  if (arg && arg !== 'new' && !o) { page.innerHTML = '<div class="err">غير موجود</div>'; return; }
  let lines = o ? JSON.parse(JSON.stringify(o.lines)) : [], tableId = o ? o.table_id : (q && q.get('t')) || null, dirty = false;
  const cats = [...new Set(menu.items.map(i => i.category || ''))]; let cat = cats[0] || '';
  const groupsOf = id => menu.groups.filter(g => (g.item_ids || []).includes(id));
  const nm = i => (LANG === 'en' && i.name_en) || i.name;
  const save = async () => { const id = await db.rpc('pos_order_save', { p_company: S.cid, p_doc: { id: o ? o.id : null, table: tableId, lines } });
    o = (await db.get('pos_orders', { id: 'eq.' + id }))[0]; lines = JSON.parse(JSON.stringify(o.lines)); dirty = false; if (arg === 'new') history.replaceState(null, '', '#/order/' + id); return o; };
  const addItem = it => { const gs = groupsOf(it.id);
    if (!gs.length) { const l = lines.find(x => x.item === it.id && !(x.mods || []).length && !x.note && !x.sent_at); if (l) l.qty = n0(l.qty) + 1; else lines.push({ key: crypto.randomUUID(), item: it.id, qty: 1, mods: [] }); dirty = true; return draw(); }
    const d = modal(nm(it), gs.map(g => `<fieldset style="border:1px solid var(--line3);border-radius:8px;margin:0 0 8px;padding:8px"><legend class="small"><b>${esc((LANG === 'en' && g.name_en) || g.name)}</b>${g.required ? ' *' : ''} <span class="muted">(${esc(tr('حتى'))} ${g.max_pick})</span></legend>
        ${(g.options || []).map(op => `<label class="row small" style="gap:6px;margin:4px 0"><input type="${g.max_pick > 1 ? 'checkbox' : 'radio'}" name="g_${g.id}" value="${esc(op.id)}" style="width:auto">${esc((LANG === 'en' && op.name_en) || op.name)}${n0(op.price) ? ' <span class="num muted">+' + money(op.price) + '</span>' : ''}</label>`).join('')}</fieldset>`).join('')
      + field('ملاحظة للمطبخ', inp('note', '', 'maxlength="140"')), { ok: 'إضافة', onOk: async (f, dd) => {
        const mods = []; for (const g of gs) { const sel = [...dd.querySelectorAll(`[name="g_${g.id}"]:checked`)].map(x => x.value);
          if (g.required && !sel.length) throw new Error(tr('اختر') + ' «' + g.name + '»'); if (sel.length > g.max_pick) throw new Error('«' + g.name + '»: ' + tr('حتى') + ' ' + g.max_pick);
          sel.forEach(v => { const op = g.options.find(x => x.id === v); mods.push({ g: g.id, o: v, name: op.name, price: n0(op.price) }); }); }
        lines.push({ key: crypto.randomUUID(), item: it.id, qty: 1, mods, note: f.note || null }); dirty = true; draw(); } }); };
  const draw = () => {
    const t = restTotals(lines, im), tb = tables.find(x => x.id === tableId);
    page.innerHTML = `<div class="head"><div><a href="#/tables" class="small back">${esc(tr('الطاولات'))}</a><h1>${tb ? esc(tb.name) : esc(tr('سفري'))} ${o ? `<span class="muted num small">${esc(o.no || '')}</span>` : ''}</h1></div>
        <div class="row" style="gap:6px;flex-wrap:wrap">${field('', `<select id="otb" aria-label="${esc(tr('الطاولة'))}"><option value="">${esc(tr('سفري'))}</option>${tables.map(x => opt(x.id, x.name, tableId)).join('')}</select>`)}</div></div>
      <div style="display:grid;grid-template-columns:minmax(0,3fr) minmax(280px,2fr);gap:14px" class="pos">
        <div><div class="seg" style="margin-bottom:8px;flex-wrap:wrap">${cats.map(c => `<a href="#" data-cat="${esc(c)}" class="${c === cat ? 'on' : ''}">${esc(c || tr('أخرى'))}</a>`).join('')}</div>
          <div style="display:grid;grid-template-columns:repeat(auto-fill,minmax(130px,1fr));gap:8px">${menu.items.filter(i => (i.category || '') === cat).map(i => `<button type="button" class="card" data-it="${i.id}" style="text-align:start;padding:10px;cursor:pointer"><b>${esc(nm(i))}</b><div class="small muted num">${money(i.sale_price)}</div>${groupsOf(i.id).length ? `<div class="small muted">+ ${esc(tr('إضافات'))}</div>` : ''}</button>`).join('')}</div></div>
        <div class="card" style="align-self:start"><table class="lines" style="width:100%"><tbody>${lines.map((l, k) => `<tr><td>${esc(nm(im[l.item] || { name: '?' }))}${(l.mods || []).length ? `<div class="small muted">${l.mods.map(m => esc(m.name)).join('، ')}</div>` : ''}${l.note ? `<div class="small">✎ ${esc(l.note)}</div>` : ''}${l.sent_at ? ` <span class="badge ok small">${esc(tr('بالمطبخ'))}</span>` : ''}</td>
            <td class="num" style="white-space:nowrap"><button type="button" class="btn sm" data-dec="${k}" ${l.sent_at && n0(l.qty) <= n0(l.sent_qty) ? 'disabled' : ''} aria-label="−">−</button> ${+l.qty} <button type="button" class="btn sm" data-inc="${k}" aria-label="+">+</button></td><td class="num r">${money(r2(n0(l.qty) * restLinePrice(l, im)))}</td></tr>`).join('') || `<tr><td class="muted">${esc(tr('اختر الأصناف من القائمة'))}</td></tr>`}</tbody></table>
          <p class="r" style="margin:8px 0">${esc(tr('قبل الضريبة'))} ${money(t.net)} · ${esc(tr('الضريبة'))} ${money(t.vat)} · <b>${esc(tr('الإجمالي'))} ${money(t.total)}</b></p><div id="oerr"></div>
          <div class="row" style="gap:6px;flex-wrap:wrap"><button type="button" class="btn" id="osv">${esc(tr('حفظ'))}</button><button type="button" class="btn pri" id="osd">${esc(tr('إرسال للمطبخ'))}</button>
            <button type="button" class="btn ok" id="opy" style="min-height:44px">${esc(tr('الدفع وإغلاق الطلب'))}</button>${o ? `<button type="button" class="btn danger" id="ocn">${esc(tr('إلغاء الطلب'))}</button>` : ''}</div></div></div>`;
    $$('[data-cat]', page).forEach(a => a.onclick = e => { e.preventDefault(); cat = a.dataset.cat; draw(); });
    $$('[data-it]', page).forEach(b => b.onclick = () => addItem(im[b.dataset.it]));
    $$('[data-inc]', page).forEach(b => b.onclick = () => { lines[+b.dataset.inc].qty = n0(lines[+b.dataset.inc].qty) + 1; dirty = true; draw(); });
    $$('[data-dec]', page).forEach(b => b.onclick = () => { const l = lines[+b.dataset.dec]; l.qty = n0(l.qty) - 1; if (l.qty <= 0) lines.splice(+b.dataset.dec, 1); dirty = true; draw(); });
    $('#otb', page).onchange = e => { tableId = e.target.value || null; dirty = true; };
    const run = (b, fn) => busy(b, async () => { try { await fn(); } catch (e) { showErr($('#oerr', page), e); } });
    $('#osv', page).onclick = e => run(e.target, async () => { await save(); toast(tr('تم الحفظ')); draw(); });
    $('#osd', page).onclick = e => run(e.target, async () => { await save(); await db.rpc('pos_order_send', { p_order: o.id }); o = (await db.get('pos_orders', { id: 'eq.' + o.id }))[0]; lines = JSON.parse(JSON.stringify(o.lines)); toast(tr('أُرسل للمطبخ')); draw(); });
    $('#opy', page).onclick = () => { if (!shifts.length) return toast(tr('افتح ورديتك من نقطة البيع أولا'));
      modal(tr('الدفع'), `<p>${esc(tr('الإجمالي'))}: <b>${money(t.total)}</b></p><div class="fg">${field('طريقة الدفع', `<select name="pm">${opt('cash', tr('نقدا'))}${opt('card', tr('شبكة / بطاقة'))}${opt('mix', tr('أكثر من طريقة'))}</select>`)}
          ${field('نقدا', inp('cash', '', 'type="number" min="0" step="0.01"'))}${field('بطاقة', inp('card', '', 'type="number" min="0" step="0.01"'))}${field('خصم %', inp('disc', '', 'type="number" min="0" max="100" step="0.5"'))}${field('كوبون', inp('coupon', '', 'dir="ltr" maxlength="20"'))}</div>
          <p class="muted small">${esc(tr('مع «نقدا» أو «بطاقة» يُدفع المبلغ كاملا. الخصم يخضع لحد الكاشير والعروض كما في نقطة البيع.'))}</p>`, { ok: 'دفع', onOk: async f => {
          if (dirty || !o) await save();
          const disc = n0(f.disc), tot = r2(t.total * (1 - disc / 100));
          const cash = f.pm === 'cash' ? tot : f.pm === 'card' ? 0 : n0(f.cash), card = f.pm === 'card' ? tot : f.pm === 'cash' ? 0 : n0(f.card);
          const iid = await db.rpc('pos_order_pay', { p_order: o.id, p_shift: shifts[0].id, p_cash: cash, p_card: card, p_extra: { disc, coupon: f.coupon || null } });
          toast(tr('تم البيع')); location.hash = '#/tables'; if (typeof zatcaKick === 'function') zatcaKick(); return iid; } }); };
    if ($('#ocn', page)) $('#ocn', page).onclick = () => modal(tr('إلغاء الطلب'), field('سبب الإلغاء', inp('r', '', 'required')) + (has('owner', 'admin', 'finance') ? '' : field('رمز المشرف (لطلب أُرسل للمطبخ)', '<input name="pin" type="password" inputmode="numeric" autocomplete="off" maxlength="8">')), { ok: 'إلغاء الطلب', onOk: async f => {
      // 0310: food already sent to the kitchen: the cashier cancels with a supervisor's code
      if (f.pin) { const x = await db.rpc('pos_order_cancel_sup', { p_order: o.id, p_reason: f.r, p_pin: f.pin }); if (x && x.error) throw new Error(x.error); } else await db.rpc('pos_order_cancel', { p_order: o.id, p_reason: f.r }); location.hash = '#/tables'; } });
  };
  draw();
};

VIEWS['#/kitchen'] = async page => {
  if (!can('sales')) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const NEXT = { new: ['preparing', 'بدء التحضير'], preparing: ['ready', 'جاهز'], ready: ['served', 'قُدّم'] };
  const COL = [['new', 'جديدة'], ['preparing', 'قيد التحضير'], ['ready', 'جاهزة']];
  const draw = async () => {
    const ks = await db.get('kitchen_tickets', { company_id: 'eq.' + S.cid, status: 'neq.served', order: 'created_at' });
    page.innerHTML = `<div class="head"><div><h1>${esc(tr('شاشة المطبخ'))}</h1><div class="muted small">${esc(tr('تتحدث تلقائيا كل 10 ثوان.'))}</div></div><a class="btn" href="#/tables">${esc(tr('الطاولات'))}</a></div>
      <div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(240px,1fr));gap:12px">${COL.map(([s, t]) => `<div><h2>${esc(tr(t))} <span class="badge num">${ks.filter(k => k.status === s).length}</span></h2>
        ${ks.filter(k => k.status === s).map(k => `<div class="card" style="border-inline-start:4px solid ${minsAgo(k.created_at) > 20 ? 'var(--bad)' : 'var(--line3)'}"><div class="row" style="justify-content:space-between"><b>${esc(k.label)}</b><span class="num small ${minsAgo(k.created_at) > 20 ? 'bad' : 'muted'}">${minsAgo(k.created_at)} ${esc(tr('دقيقة'))}</span></div>
          <ul style="margin:6px 0;padding-inline-start:18px">${(k.lines || []).map(l => `<li><b class="num">${+l.qty}×</b> ${esc((LANG === 'en' && l.name_en) || l.name)}${(l.mods || []).length ? `<div class="small muted">${l.mods.map(esc).join('، ')}</div>` : ''}${l.note ? `<div class="small">✎ ${esc(l.note)}</div>` : ''}</li>`).join('')}</ul>
          <button type="button" class="btn pri sm" data-k="${k.id}" data-s="${NEXT[k.status][0]}" style="width:100%;min-height:40px">${esc(tr(NEXT[k.status][1]))}</button></div>`).join('')}</div>`).join('')}</div>`;
    $$('[data-k]', page).forEach(b => b.onclick = () => busy(b, async () => { try { await db.rpc('kitchen_bump', { p_ticket: b.dataset.k, p_status: b.dataset.s }); draw(); } catch (e) { toast(e.message); } }));
  };
  await draw(); restTick(draw, 10000, '#/kitchen');
};

VIEWS['#/restsetup'] = async page => {
  if (!has('owner', 'admin', 'finance')) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const [tables, groups, items] = await Promise.all([db.get('pos_tables', { company_id: 'eq.' + S.cid, order: 'sort,name' }), db.get('modifier_groups', { company_id: 'eq.' + S.cid, order: 'name' }),
    db.get('items', { company_id: 'eq.' + S.cid, active: 'eq.true', order: 'name', select: 'id,code,name,type' })]);
  page.innerHTML = `<div class="head"><div><a href="#/tables" class="small back">${esc(tr('الطاولات'))}</a><h1>${esc(tr('إعداد المطعم'))}</h1></div></div>
    <div class="card"><h2>${esc(tr('نوع نقطة البيع'))}</h2><div class="row" style="gap:8px;align-items:center;flex-wrap:wrap"><select id="pmode" aria-label="${esc(tr('نوع نقطة البيع'))}">${opt('retail', tr('متجر (بيع مباشر)'), (S.company || {}).pos_mode || 'retail')}${opt('restaurant', tr('مطعم أو مقهى (طاولات ومطبخ)'), (S.company || {}).pos_mode || 'retail')}</select><button class="btn" id="pms">${esc(tr('حفظ'))}</button></div></div>
    <div class="card"><div class="row" style="justify-content:space-between;align-items:center"><h2>${esc(tr('الطاولات'))}</h2><div class="row" style="gap:6px"><button class="btn" id="tbm">${esc(tr('+ عدة طاولات'))}</button><button class="btn pri" id="tbn">${esc(tr('+ طاولة'))}</button></div></div>
      ${tbl([{ t: 'الطاولة', k: 'name' }, { t: 'المنطقة', h: t => esc(t.area || '') }, { t: 'المقاعد', r: 1, h: t => `<span class="num">${t.seats}</span>` }, { t: 'الحالة', h: t => t.active ? '' : `<span class="badge">${esc(tr('موقوفة'))}</span>` }], tables, { onRow: true, empty: 'لا توجد طاولات' })}</div>
    <div class="card"><div class="row" style="justify-content:space-between;align-items:center"><h2>${esc(tr('الإضافات والخيارات'))}</h2><button class="btn pri" id="mgn">${esc(tr('+ مجموعة إضافات'))}</button></div>
      ${tbl([{ t: 'المجموعة', h: g => esc(g.name) + (g.required ? ` <span class="badge">${esc(tr('إلزامي'))}</span>` : '') }, { t: 'الخيارات', h: g => (g.options || []).map(o => esc(o.name) + (n0(o.price) ? ' +' + money(o.price) : '')).join('، ') },
        { t: 'الأصناف', r: 1, h: g => `<span class="num">${(g.item_ids || []).length}</span>` }], groups, { onRow: true, empty: 'لا توجد إضافات' })}
      <p class="muted small">${esc(tr('مثال: «الحجم» إلزامي (صغير، وسط +3، كبير +5)، و«إضافات» حتى 3 (جبن +2، بدون بصل). الإضافة المرتبطة بصنف مخزني تُخرج من المخزون وتظهر سطرا في الفاتورة.'))}</p></div>`;
  $('#pms', page).onclick = () => busy($('#pms', page), async () => { await db.upd('companies', { id: 'eq.' + S.cid }, { pos_mode: $('#pmode', page).value }); await loadContext(); toast(tr('تم الحفظ')); });
  const tForm = t => modal(t ? t.name : tr('طاولة'), `<div class="fg">${field('الاسم أو الرقم', inp('name', t ? t.name : '', 'required maxlength="30"'))}${field('المنطقة (داخلي، خارجي، عائلات…)', inp('area', t ? t.area || '' : '', 'maxlength="40"'))}
      ${field('المقاعد', inp('seats', t ? t.seats : 4, 'type="number" min="1" max="100"'))}${t ? field('الحالة', `<select name="active">${opt('true', tr('مستخدمة'), String(t.active))}${opt('false', tr('موقوفة'), String(t.active))}</select>`) : ''}</div>`,
    { onOk: async f => { const row = { name: f.name, area: blank(f.area), seats: +f.seats || 4 }; if (t) await db.upd('pos_tables', { id: 'eq.' + t.id }, Object.assign(row, { active: f.active === 'true' })); else await db.ins('pos_tables', Object.assign(row, { company_id: S.cid, sort: tables.length })); route(); } });
  $('#tbn', page).onclick = () => tForm(null);
  $('#tbm', page).onclick = () => modal(tr('عدة طاولات'), `<div class="fg">${field('من رقم', inp('a', tables.length + 1, 'type="number" min="1"'))}${field('إلى رقم', inp('b', tables.length + 10, 'type="number" min="1"'))}${field('المنطقة', inp('area', '', 'maxlength="40"'))}${field('المقاعد', inp('seats', 4, 'type="number" min="1"'))}</div>`,
    { onOk: async f => { const a = +f.a, b = +f.b; if (!(a >= 1 && b >= a && b - a < 100)) throw new Error(tr('تحقق من الأرقام')); const rows = [];
      for (let n = a; n <= b; n++) if (!tables.some(t => t.name === String(n))) rows.push({ company_id: S.cid, name: String(n), area: blank(f.area), seats: +f.seats || 4, sort: n });
      if (rows.length) await db.ins('pos_tables', rows); route(); } });
  const gForm = g => { const ops = (g && g.options) || [];
    modal(g ? g.name : tr('مجموعة إضافات'), `<div class="fg">${field('اسم المجموعة', inp('name', g ? g.name : '', 'required maxlength="60"'))}${field('الاسم بالإنجليزية', inp('name_en', g ? g.name_en || '' : '', 'dir="ltr" maxlength="60"'))}
        ${field('الاختيار', `<select name="req">${opt('false', tr('اختياري'), String(g ? g.required : false))}${opt('true', tr('إلزامي'), String(g ? g.required : false))}</select>`)}${field('أقصى عدد يُختار', inp('max', g ? g.max_pick : 1, 'type="number" min="1" max="20"'))}
        ${g ? field('الحالة', `<select name="active">${opt('true', tr('مفعّلة'), String(g.active))}${opt('false', tr('موقوفة'), String(g.active))}</select>`) : ''}</div>
      <h3>${esc(tr('الخيارات'))}</h3><div class="tw"><table class="lines"><tbody>${[...ops, {}, {}, {}].slice(0, Math.max(ops.length + 2, 4)).map((o, i) => `<tr><td><input name="on${i}" value="${esc(o.name || '')}" placeholder="${esc(tr('الخيار'))}" aria-label="${esc(tr('الخيار'))} ${i + 1}"></td><td><input name="oe${i}" value="${esc(o.name_en || '')}" dir="ltr" placeholder="English" aria-label="English ${i + 1}" style="width:110px"></td><td><input name="op${i}" type="number" step="0.01" min="0" value="${esc(o.price ?? '')}" placeholder="${esc(tr('السعر الإضافي'))}" aria-label="${esc(tr('السعر الإضافي'))} ${i + 1}" style="width:100px"></td>
        <td><select name="oi${i}" style="width:150px" aria-label="${esc(tr('صنف المخزون'))} ${i + 1}"><option value="">${esc(tr('— بلا صنف —'))}</option>${items.filter(x => x.type === 'stock').map(x => opt(x.id, x.name, o.item || '')).join('')}</select><input type="hidden" name="ok${i}" value="${esc(o.id || '')}"></td></tr>`).join('')}</tbody></table></div>
      ${field('تنطبق على الأصناف', `<select name="its" multiple size="8">${items.map(x => `<option value="${x.id}" ${g && (g.item_ids || []).includes(x.id) ? 'selected' : ''}>${esc(x.code + ' · ' + x.name)}</option>`).join('')}</select>`, 'wide')}`, {
      wide: true, onOk: async (f, d) => { const options = Object.keys(f).filter(k => /^on\d+$/.test(k) && f[k]).map(k => { const i = k.slice(2); return { id: f['ok' + i] || crypto.randomUUID(), name: f[k], name_en: f['oe' + i] || null, price: n0(f['op' + i]), item: f['oi' + i] || null }; });
        if (!options.length) throw new Error(tr('أضف خيارا واحدا على الأقل'));
        const row = { name: f.name, name_en: blank(f.name_en), required: f.req === 'true', max_pick: +f.max || 1, options, item_ids: [...d.querySelector('[name=its]').selectedOptions].map(o => o.value) };
        if (g) await db.upd('modifier_groups', { id: 'eq.' + g.id }, Object.assign(row, { active: f.active === 'true' })); else await db.ins('modifier_groups', Object.assign(row, { company_id: S.cid })); route(); } }); };
  $('#mgn', page).onclick = () => gForm(null);
  const cards = $$('.card', page);
  bindRows(cards[1], tables, t => tForm(t));
  bindRows(cards[2], groups, g => gForm(g));
};
