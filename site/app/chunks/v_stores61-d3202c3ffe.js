void 'v';   // not strict, as inside the page
'use strict';
/* ===== 0361 — #/storelinks: the company's own store on Salla or Zid (loaded on its first visit; words and plain logic in stores61pure.js)
   t=links   link, status, errors with their fix, settings, pause, disconnect (owner / admin)
   t=orders  the store's orders: accept, complete what is missing, match an item, close with a reason (sales)
   t=items   the store's products and their items here; quantity and price out per item (owner / admin)
   The Edge Function «stores» talks to the platforms; while their keys are not set there this screen says so and nothing is called. */
const s61Bdg = ([t, c]) => `<span class="badge ${c || ''}" style="white-space:nowrap">${esc(tr(t))}</span>`;
const s61At = t => t ? x5Time(t) : '—';
const s61Chk = (n, on, t, x = '') => `<label class="row small wide" style="gap:6px;align-items:flex-start"><input type="checkbox" name="${n}" style="width:auto;margin-top:3px"${on ? ' checked' : ''}> <span>${esc(tr(t))}${x ? `<br><span class="muted">${esc(tr(x))}</span>` : ''}</span></label>`;
const s61Tbl = (cols, rows, o) => tbl(cols.map(c => ({ ...c, h: x => `<div style="min-width:0;${c.r ? 'white-space:nowrap' : 'white-space:normal;overflow-wrap:anywhere'}">${c.h(x)}</div>` })), rows, { ...o, cards: 1 });
VIEWS['#/storelinks'] = async (page, arg, q) => {
  if (!can('sales')) { page.innerHTML = `<div class="err">${esc(tr('غير مصرح'))}</div>`; return; }
  const t = ['orders', 'items'].includes(q.get('t')) ? q.get('t') : 'links', back = { claim: q.get('claim'), start: q.get('start'), err: q.get('err') };
  if (back.claim || back.start || back.err) history.replaceState(null, '', '#/storelinks');   // a one-time value never stays in the address
  const [v, cfg] = await Promise.all([db.rpc('store_links_view', { p_company: S.cid }), t === 'links' && !DEMO ? fnCall('stores', { op: 'cfg' }).catch(() => ({})) : {}]);
  const live = v.links.filter(l => l.status !== 'off'), sum = k => live.reduce((a, l) => a + (+l.n[k] || 0), 0), todo = sum('held') + sum('attention'), un = live.reduce((a, l) => a + (+l.unmatched || 0), 0);
  const tabs = [['links', 'المتاجر', 0], ['orders', 'الطلبات', todo + sum('ready')], ['items', 'الأصناف', un]];
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('ربط المتاجر'))}</h1><div class="muted small">${esc(tr('متجرك في سلة أو زد: تصل طلباته إلى وعد وحدها، وترسل إليه الكميات والأسعار إن أردت.'))}</div></div>
      <div class="row" style="gap:6px;flex-wrap:wrap"><a class="btn" href="#/channels">${esc(tr('ملفات المتجر'))}</a>${v.admin && (cfg.salla || cfg.zid) ? `<button type="button" class="btn pri" id="s6n">+ ${esc(tr('ربط متجر'))}</button>` : ''}</div></div>
    ${v.links.length ? `<div class="tabs" role="tablist">${tabs.map(([k, l, n]) => `<a class="tab${k === t ? ' on' : ''}" href="#/storelinks?t=${k}" role="tab" aria-selected="${k === t}">${esc(tr(l))}${n ? ` <span class="badge num">${n}</span>` : ''}</a>`).join('')}</div>` : ''}<div id="s6b"></div>`;
  const box = $('#s6b', page), go = () => route();
  if (t === 'orders') return s61Orders(box, v, q);
  if (t === 'items') return s61Items(box, v, q);

  const on = p => !!cfg[p], none = !on('salla') && !on('zid');
  box.innerHTML = `${back.err ? `<div class="err" role="alert">${esc(tr(STP.BACK[back.err] || STP.BACK.exchange))}</div>` : ''}<div id="s6m" role="status"></div>
    ${none ? `<div class="card" id="s6off"><h2>${esc(tr('الربط المباشر غير متاح بعد'))}</h2><p>${esc(tr('الربط المباشر مع سلة وزد لم يُفعّل في وعد إلى الآن. حتى يُفعّل استخدم ملفات المتجر: تنزّل ملف الطلبات من متجرك وترفعه هنا، وتنزّل ملف الكميات والأسعار من هنا وترفعه في متجرك.'))}</p><a class="btn" href="#/channels">${esc(tr('ملفات المتجر'))}</a></div>`
      : !live.length ? `<div class="card"><h2>${esc(tr('اربط متجرك'))}</h2><p>${esc(tr('تصل الطلبات الجديدة من لحظة الربط، وكل طلب ينتظر قبولك قبل أن يصبح أمر بيع. لا يخرج شيء من وعد إلى المتجر حتى تفعّل إرسال الكميات أو الأسعار.'))}</p>${v.admin ? '' : `<p class="small muted">${esc(tr('ربط المتجر لمالك المنشأة أو مدير النظام'))}</p>`}</div>` : ''}
    <div id="s6l" style="display:grid;grid-template-columns:repeat(auto-fill,minmax(min(100%,320px),1fr));gap:12px;margin:12px 0">${v.links.map(l => s61Card(l, v.admin)).join('')}</div>
    <div class="note small">${esc(tr('ينتقل بين وعد ومتجرك هذا فقط: طلبات المتجر وأصنافه إلى وعد، والكميات والأسعار التي تختارها إلى المتجر. مفاتيح الربط مشفرة ولا تظهر لأحد، وتُحذف عند الفصل.'))}</div>`;
  if ($('#s6n', page)) $('#s6n', page).onclick = () => s61Pick(cfg);
  if (back.claim) { const m = $('#s6m', box); m.innerHTML = `<div class="note">${esc(tr('جار إكمال الربط…'))}</div>`;
    try { await fnCall('stores', { op: 'confirm', company: LS.get('waad.stl') || S.cid, claim: back.claim }); toast(tr('رُبط المتجر')); return go(); } catch (e) { m.innerHTML = `<div class="err" role="alert">${esc(errWords(e.message))}</div>`; } }
  else if (back.start && v.admin && on(back.start)) s61Start(back.start);
  const by = id => v.links.find(l => l.id === id);
  $$('[data-s6]', box).forEach(b => b.onclick = async () => { const l = by(b.dataset.l), a = b.dataset.s6;
    if (a === 'set') return s61Set(l);
    if (a === 'inv') return void modal(tr('من يصدر فاتورة العميل؟') + ' · ' + uN(l.name), `<div class="fg">${s61Inv(l)}</div>`, { onOk: async (f, d) => { const x = $('[name=invoice_by]:checked', d); if (!x) throw new Error(tr('اختر من يصدر الفاتورة')); await db.rpc('store_link_invoicer', { p_link: l.id, p_by: x.value }); toast(tr('تم الحفظ')); route(); } });
    if (a === 'again') return s61Start(l.platform);
    try {
      if (a === 'off' && !await confirmBox(tr('فصل المتجر'), tr('تُحذف مفاتيح الربط فورا ولا يصل طلب جديد. الطلبات الموجودة تبقى. احذف تطبيق وعد من لوحة متجرك أيضا.'), tr('فصل'))) return;
      await busy(b, async () => {
        if (a === 'off') { await fnCall('stores', { op: 'off', link: l.id }); toast(tr('فُصل المتجر')); }
        else if (a === 'sync') { const r = await fnCall('stores', { op: 'sync', link: l.id }); toast(r.err ? tr(STP.ERR[r.err] || STP.ERR.other) : tr('تمت المزامنة') + ' · ' + r.orders + ' ' + tr('طلب')); }
        else { await db.rpc('store_link_pause', { p_link: l.id, p_on: a === 'resume' }); toast(tr('تم الحفظ')); } }); go();
    } catch (e) { toast(errWords(e.message)); } });
};
function s61Card(l, admin) {
  const b = (a, t, c = '') => `<button type="button" class="btn sm ${c}" data-s6="${a}" data-l="${l.id}">${esc(tr(t))}</button>`, off = l.status === 'off';
  return `<div class="card" data-link="${l.id}" style="min-width:0"><div class="row" style="justify-content:space-between;gap:6px;flex-wrap:wrap"><h2 style="margin:0;overflow-wrap:anywhere"><span data-nt>${esc(l.name)}</span> <span class="small muted">${esc(tr(STP.PLAT[l.platform]))}</span></h2>${s61Bdg(STP.LINK[l.status])}</div>
    ${off ? `<p class="small muted">${esc(tr('فُصل'))} ${s61At(l.off_at)} · ${esc(tr('الطلبات السابقة باقية'))}</p>${+l.n.accepted || +l.n.ready ? `<p class="small"><span class="muted">${esc(tr('الفواتير'))}</span> ${esc(tr(l.invoice_by === 'waad' ? 'يصدرها وعد من أمر البيع' : l.invoice_by === 'platform' ? 'تصدرها منصة المتجر' : 'لم يُحدد'))}</p>${admin ? b('inv', 'من يصدر فاتورة العميل؟') : ''}` : ''}` : `
    ${l.err ? `<div class="${l.err === 'auth' || l.err === 'scope' ? 'err' : 'note'} small" role="alert">${esc(tr(STP.ERR[l.err] || STP.ERR.other))}</div>` : ''}
    ${!l.invoice_by ? `<div class="note small">${esc(tr('حدد من يصدر فواتير هذا المتجر: المنصة أو وعد. لا تصدر من وعد فاتورة لطلباته حتى تختار.'))}</div>` : ''}
    <div class="small" style="display:grid;grid-template-columns:auto 1fr;gap:4px 12px;margin:8px 0">
      <span class="muted">${esc(tr('آخر مزامنة'))}</span><span>${s61At(l.last_sync_at)}</span><span class="muted">${esc(tr('آخر تنبيه من المتجر'))}</span><span>${s61At(l.last_event_at)}</span>
      <span class="muted">${esc(tr('الفواتير'))}</span><span>${esc(tr(l.invoice_by === 'waad' ? (l.auto_invoice ? 'يصدرها وعد عند قبول الطلب' : 'يصدرها وعد من أمر البيع') : l.invoice_by === 'platform' ? 'تصدرها منصة المتجر' : 'لم يُحدد'))}</span>
      <span class="muted">${esc(tr('يُرسل للمتجر'))}</span><span>${esc([l.push_stock && tr('الكميات'), l.push_price && tr('الأسعار')].filter(Boolean).join('، ') || tr('لا شيء'))}</span></div>
    <div class="row" style="gap:6px;flex-wrap:wrap">${[['held', 'ينتظر المراجعة', 'bad'], ['attention', 'تغيّر بعد القبول', 'bad'], ['ready', 'جاهز للقبول', 'info'], ['unpaid', 'ينتظر الدفع', 'wait']].filter(x => +l.n[x[0]]).map(x => `<a class="badge ${x[2]}" href="#/storelinks?t=orders&s=${x[0]}"><span class="num">${l.n[x[0]]}</span> ${esc(tr(x[1]))}</a>`).join('')}
      ${+l.unmatched ? `<a class="badge wait" href="#/storelinks?t=items&s=un"><span class="num">${l.unmatched}</span> ${esc(tr('صنف بلا مقابل'))}</a>` : ''}${+l.push_err ? `<a class="badge bad" href="#/storelinks?t=items&s=err"><span class="num">${l.push_err}</span> ${esc(tr('صنف لم يُرسل'))}</a>` : ''}</div>
    <div class="row" style="gap:6px;flex-wrap:wrap;margin-top:10px">${l.status === 'on' ? b('sync', 'مزامنة الآن') : ''}${admin ? (l.status === 'reconnect' ? b('again', 'إعادة الربط', 'pri') : '') + b('set', 'الإعداد', l.invoice_by ? '' : 'pri') + (l.status === 'on' ? b('pause', 'إيقاف مؤقت') : l.status === 'paused' ? b('resume', 'استئناف', 'pri') : '') + b('off', 'فصل', 'danger') : ''}</div>`}</div>`;
}
function s61Pick(cfg) {
  const d = modal(tr('ربط متجر'), `<p>${esc(tr('أين متجرك؟'))}</p><div class="row" style="gap:8px;flex-wrap:wrap">${Object.entries(STP.PLAT).map(([k, t]) => `<button type="button" class="btn${cfg[k] ? ' pri' : ''}" data-p="${k}" ${cfg[k] ? '' : 'disabled'}>${esc(tr(t))}${cfg[k] ? '' : ' · ' + esc(tr('غير متاح بعد'))}</button>`).join('')}</div>`);
  $$('[data-p]', d).forEach(b => b.onclick = () => { d.close(); s61Start(b.dataset.p); });
}
async function s61Start(p) {
  let r; try { r = await fnCall('stores', { op: 'start', platform: p, company: S.cid }); } catch (e) { return toast(errWords(e.message)); }
  LS.set('waad.stl', S.cid);
  if (r.mode === 'oauth') { modal(tr('ربط متجر') + ' · ' + tr(STP.PLAT[p]), `<p>${esc(tr('تنتقل الآن إلى متجرك لتوافق على الربط بحسابك فيه، ثم تعود إلى هنا. أكمل خلال 10 دقائق من هذا المتصفح نفسه.'))}</p><a class="btn pri" id="s6g" href="${esc(r.url)}">${esc(tr('المتابعة إلى المتجر'))}</a>`); return; }
  const d = modal(tr('ربط متجر') + ' · ' + tr(STP.PLAT[p]), `<ol style="padding-inline-start:20px;margin:0">${['ثبّت تطبيق وعد في متجرك من الزر أدناه ووافق على صلاحياته.', 'في لوحة متجرك افتح إعدادات تطبيق وعد، والصق رمز الربط في خانته واحفظ.', 'عد إلى هنا واضغط «تحقق من الربط».'].map(x => `<li style="margin-bottom:6px">${esc(tr(x))}</li>`).join('')}</ol>
      <div class="note" style="text-align:center"><div class="small muted">${esc(tr('رمز الربط، صالح 30 دقيقة ولمرة واحدة'))}</div><b class="num" dir="ltr" id="s6c" style="font-size:22px;letter-spacing:1px">${esc(r.code)}</b></div>
      <div class="row" style="gap:6px;flex-wrap:wrap"><a class="btn pri" href="${esc(r.install)}" target="_blank" rel="noopener">${esc(tr('تثبيت التطبيق في المتجر'))}</a><button type="button" class="btn" id="s6cp">${esc(tr('نسخ الرمز'))}</button><button type="button" class="btn" id="s6ck">${esc(tr('تحقق من الربط'))}</button></div>`);
  $('#s6cp', d).onclick = () => navigator.clipboard.writeText(r.code).then(() => toast(tr('نُسخ'))).catch(() => toast(r.code));
  $('#s6ck', d).onclick = async () => { const n = await db.rpc('store_links_view', { p_company: S.cid }); if (n.links.some(l => l.platform === p && l.status === 'on')) { d.close(); toast(tr('رُبط المتجر')); route(); } else toast(tr('لم يصل الربط بعد: تأكد من لصق الرمز وحفظه في إعدادات التطبيق')); };
}
const s61Inv = l => [['platform', 'منصة المتجر', 'لا يصدر وعد فاتورة لطلبات هذا المتجر. سجّل إيراده في القيود من تقرير المنصة، وتجد ما لم يُسجل في «مبيعات المتاجر في الدفاتر».'],
  ['waad', 'وعد', 'أوقف إصدار الفواتير في المنصة أولا، وإلا صدرت للطلب الواحد فاتورتان وتكرر الإبلاغ عن البيع.']].map(([v, t, x]) => `<label class="row small wide" style="gap:6px;align-items:flex-start"><input type="radio" name="invoice_by" value="${v}" style="width:auto;margin-top:3px"${l.invoice_by === v ? ' checked' : ''}> <span><b>${esc(tr(t))}</b><br><span class="muted">${esc(tr(x))}</span></span></label>`).join('');
async function s61Set(l) {
  const [whs, pls] = await Promise.all([db.get('warehouses', { company_id: 'eq.' + S.cid, active: 'eq.true', select: 'id,name', order: 'name' }).catch(() => []), db.get('price_lists', { company_id: 'eq.' + S.cid, select: 'id,name', order: 'name' }).catch(() => [])]);
  const d = modal(tr('إعداد المتجر') + ' · ' + uN(l.name), `<h3>${esc(tr('من يصدر فاتورة العميل؟'))}</h3><div class="fg">
      ${s61Inv(l)}
      <div class="wide" id="s6is">${s61Chk('issue_stock', l.issue_stock, 'أخرج بضاعة الطلب من المخزون بقيد عند تسليمه', 'القيد: من تكلفة البضاعة المباعة إلى المخزون، بتكلفة الصنف. إلغاء التسليم أو المرتجع يعكسه. بدونه يبقى رصيد المخزون في الدفاتر كما هو. راجع محاسبك.')}</div>
      <div class="wide" id="s6ai">${s61Chk('auto_invoice', l.auto_invoice, 'رحّل الفاتورة عند قبول الطلب', 'بدونه تصدرها أنت من أمر البيع')}</div></div>
    <p class="small muted">${esc(tr('راجع محاسبك في اختيار من يصدر الفاتورة. تأكد من إعداد الفوترة في لوحة متجرك.'))}</p>
    <h3>${esc(tr('الطلبات'))}</h3><div class="fg">${s61Chk('only_paid', l.only_paid, 'لا تعرض الطلب للقبول حتى يُدفع', 'الدفع عند الاستلام يظهر مباشرة')}</div>
    <h3>${esc(tr('ما يُرسل إلى المتجر'))}</h3><div class="note small">${esc(tr('الإرسال يستبدل الكمية والسعر في متجرك. فعّله لصنف واحد أولا من «الأصناف» وتأكد من النتيجة في المتجر.'))}</div>
    <div class="fg">${s61Chk('push_stock', l.push_stock, 'أرسل الكميات للأصناف المختارة')}${field('المستودع', `<select name="warehouse">${opt('', tr('اختر'))}${whs.map(w => opt(w.id, uN(w.name), l.warehouse)).join('')}</select>`)}${field('كمية أمان لا تُعرض', inp('safety', +l.safety, 'type="number" min="0" step="1"'))}
      ${s61Chk('push_price', l.push_price, 'أرسل الأسعار للأصناف المختارة')}${field('قائمة الأسعار', `<select name="price_list">${opt('', tr('سعر بيع الصنف'))}${pls.map(p => opt(p.id, uN(p.name), l.price_list)).join('')}</select>`)}${field('زيادة على السعر %', inp('markup', +l.markup, 'type="number" min="-50" max="300" step="0.01"'))}${s61Chk('incl', l.incl, 'أسعار المتجر شاملة الضريبة')}</div>`,
    { wide: 1, onOk: async f => { const by = ($('[name=invoice_by]:checked', d) || {}).value || '', p = { invoice_by: by, auto_invoice: !!f.auto_invoice, issue_stock: by === 'platform' && !!f.issue_stock, only_paid: !!f.only_paid, push_stock: !!f.push_stock, push_price: !!f.push_price, warehouse: f.warehouse || null, price_list: f.price_list || null, safety: f.safety || '0', markup: f.markup || '0', incl: !!f.incl };
      const e = STP.setErr(p); if (e) throw new Error(tr(e)); await db.rpc('store_link_set', { p_link: l.id, p }); toast(tr('تم الحفظ')); route(); } });
  const upd = () => { const by = ($('[name=invoice_by]:checked', d) || {}).value; $('#s6ai', d).hidden = by !== 'waad'; $('#s6is', d).hidden = by !== 'platform'; }; $('#mform', d).addEventListener('change', upd); upd();
}

/* ---------------- orders ---------------- */
async function s61Orders(box, v, q) {
  const st = q.get('s') || 'todo', F = { todo: 'تحتاجك', ready: 'جاهزة للقبول', unpaid: 'تنتظر الدفع', accepted: 'مقبولة', all: 'الكل' }, w = { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 300, select: 'id,link_id,ext_no,total,pay,status,reasons,attention,shop_order_id,ext_at,created_at,invoice_note,close_note' };
  if (st === 'todo') w.or = '(status.eq.held,attention.not.is.null)'; else if (st === 'attention') w.attention = 'not.is.null'; else if (st !== 'all') w.status = 'eq.' + st;
  const rows = await db.get('store_orders', w), nm = Object.fromEntries(v.links.map(l => [l.id, l])), ready = rows.filter(STP.canAccept);
  box.innerHTML = `<div class="tabs" style="flex-wrap:wrap">${Object.entries(F).map(([k, t]) => `<a class="tab${st === k ? ' on' : ''}" href="#/storelinks?t=orders&s=${k}"${st === k ? ' aria-current="true"' : ''}>${esc(tr(t))}</a>`).join('')}</div>
    <div class="card">${st === 'ready' && ready.length > 1 ? `<div class="row" style="margin-bottom:8px"><button type="button" class="btn pri" id="s6all">${esc(tr('قبول الكل'))} (<span class="num">${ready.length}</span>)</button></div>` : ''}<div id="s6r" role="status"></div><div id="s6o">${s61Tbl([
      { t: 'الطلب', h: o => `<b class="num">${esc(o.ext_no)}</b><div class="small muted" data-nt>${esc((nm[o.link_id] || {}).name || '')}</div>` }, { t: 'المجموع', r: 1, h: o => money(o.total) }, { t: 'الدفع', h: o => esc(tr(STP.PAY[o.pay])) },
      { t: 'الحالة', h: o => s61Bdg(STP.ORD[o.status]) + (o.attention ? ` ${s61Bdg(['تغيّر بعد القبول', 'bad'])}` : '') }, { t: 'المطلوب', h: o => `<span class="small">${esc(o.attention ? tr(STP.ATT[o.attention]) : o.status === 'held' ? STP.why(o.reasons).map(tr).join('، ') : o.invoice_note ? tr('لم تُرحّل الفاتورة') + ': ' + tr(o.invoice_note) : o.close_note || '—')}</span>` },
      { t: 'التاريخ', h: o => s61At(o.ext_at || o.created_at) }], rows, { onRow: true, empty: st === 'todo' ? 'لا شيء ينتظر المراجعة' : 'لا توجد طلبات' })}</div></div>`;
  bindRows($('#s6o', box), rows, o => s61Order(o.id));
  if ($('#s6all', box)) $('#s6all', box).onclick = async e => { if (!await confirmBox(tr('قبول الكل'), tr('يصبح كل طلب جاهز أمر بيع.'), tr('قبول'))) return; let n = 0; const bad = [];
    await busy(e.target, async () => { for (const o of ready) { try { await db.rpc('shop_order_accept', { p_id: o.shop_order_id }); n++; } catch (x) { bad.push(o.ext_no + ': ' + tr(errWords(x.message))); } } });
    if (!bad.length) { toast(tr('قُبل') + ' ' + n); return route(); }
    $('#s6r', box).innerHTML = `<div class="err">${esc(tr('قُبل'))} <span class="num">${n}</span> · ${esc(tr('لم يُقبل'))}: <ul style="margin:4px 0">${bad.slice(0, 20).map(x => `<li>${esc(x)}</li>`).join('')}</ul></div>`; };
}
async function s61Order(id) {
  let o, out = []; try { o = await db.rpc('store_order_view', { p_id: id }); if (o.order_id) out = await db.rpc('store_order_issues', { p_id: id }).catch(() => []); } catch (e) { return toast(errWords(e.message)); }
  const c = o.customer || {}, s = STP.sums(o), fix = STP.canFix(o), acc = STP.canAccept(o), line = (t, x) => `<div class="row" style="justify-content:space-between"><span class="muted">${esc(tr(t))}</span><b>${x}</b></div>`;
  const d = modal(tr('طلب المتجر') + ' ' + o.ext_no, `<div class="row" style="gap:6px;flex-wrap:wrap">${s61Bdg(STP.ORD[o.status])}<span class="badge">${esc(tr(STP.PAY[o.pay]))}</span>${o.attention ? s61Bdg(['تغيّر بعد القبول', 'bad']) : ''}</div>
      ${o.attention ? `<div class="err small">${esc(tr(STP.ATT[o.attention]))}${o.attention === 'refund' && +o.refunded ? ` · ${money(o.refunded)}` : ''}</div>` : ''}${o.status === 'held' ? `<div class="err small"><ul style="margin:0;padding-inline-start:18px">${STP.why(o.reasons).map(x => `<li>${esc(tr(x))}</li>`).join('')}</ul></div>` : ''}
      ${o.invoice_note ? `<div class="note small">${esc(tr('لم تُرحّل الفاتورة'))}: ${esc(tr(o.invoice_note))}</div>` : ''}
      <p style="overflow-wrap:anywhere"><b data-nt>${esc((o.fix || {}).name || c.name || '—')}</b> · <span dir="ltr">${esc((o.fix || {}).phone || c.phone || '—')}</span>${c.city || c.address ? `<br><span class="small muted" data-nt>${esc([c.city, c.address].filter(Boolean).join(' · '))}</span>` : ''}</p>
      ${s61Tbl([{ t: 'في المتجر', h: l => `<span data-nt>${esc(l.name || '—')}</span>${l.sku ? `<div class="small muted num"><bdi>${esc(l.sku)}</bdi></div>` : ''}` }, { t: 'الكمية', r: 1, h: l => qtyTxt(l.qty) }, { t: 'قبل الضريبة', r: 1, h: l => money(l.net) },
        { t: 'في وعد', h: l => l.kind !== 'item' ? `<span class="muted">${esc(tr(l.kind === 'cod' ? 'رسوم الدفع عند الاستلام' : 'توصيل'))}</span>` : l.item ? `<span class="num">${esc(l.item_code)}</span> <span data-nt>${esc(l.item_name)}</span>` : l.sid ? `<button type="button" class="btn sm pri" data-m="${l.sid}">${esc(tr('اختر الصنف'))}</button>` : '—' }], o.lines, { search: false })}
      <div class="note" style="max-width:360px;margin-inline-start:auto">${line('الأصناف بعد الخصم', money(s.goods))}${+o.discount ? line('الخصم المطروح', money(o.discount)) : ''}${s.ship ? line('توصيل', money(s.ship)) : ''}${s.cod ? line('رسوم الدفع عند الاستلام', money(s.cod)) : ''}${line('الضريبة', money(s.vat))}${line('مجموع المتجر', money(s.total))}${s.diff ? `<div class="bad small">${esc(tr('الفرق'))} ${money(s.diff)}</div>` : ''}${o.coupons ? `<div class="small muted">${esc(tr('القسائم'))}: <span data-nt>${esc(o.coupons)}</span></div>` : ''}</div>
      ${fix && (o.reasons || []).some(r => r === 'phone' || r === 'name') ? `<div class="fg">${field('اسم العميل', inp('cn', (o.fix || {}).name || c.name || '', 'maxlength="80"'))}${field('جوال العميل', inp('cp', (o.fix || {}).phone || c.phone || '', 'dir="ltr" inputmode="tel" maxlength="20"'))}</div><button type="button" class="btn" id="s6fx">${esc(tr('حفظ بيانات العميل'))}</button>` : ''}
      <div class="row" style="gap:6px;flex-wrap:wrap">${o.order_id ? `<a class="btn sm" href="#/orders/${o.order_id}">${esc(tr('أمر البيع'))}</a>` : ''}</div>
      ${out.length ? `<h3>${esc(tr('التسليم'))}</h3>${out.map(n => `<div class="row" style="justify-content:space-between;gap:6px;flex-wrap:wrap;margin-bottom:6px"><span><a class="num" href="#/deliveries/${n.note}">${esc(n.no)}</a> · ${fdate(n.date)} ${n.void ? bdg('ملغى') : n.out ? bdg('خرج من المخزون', 'ok') : ''}${n.lines.some(l => +l.back) ? ' ' + bdg('فيه مرتجع', 'wait') : ''}${n.way && !n.void ? ' ' + bdg('مع السائق', 'wait') : ''}</span>${!n.void && n.out && !n.way && n.lines.some(l => +l.qty > +l.back) ? `<button type="button" class="btn sm" data-bk="${n.note}">${esc(tr('مرتجع'))}</button>` : n.can ? `<button type="button" class="btn sm" data-lt="${n.note}">${esc(tr('إخراج من المخزون'))}</button>` : ''}</div>`).join('')}` : ''}
      ${fix || o.attention ? `<details style="margin-top:8px"><summary class="small">${esc(tr(o.attention ? 'عالجت التغيير' : 'إغلاق بلا قبول'))}</summary>${field(o.attention ? 'ماذا فعلت؟' : 'السبب', inp('cr', '', 'maxlength="300"'))}<button type="button" class="btn sm" id="s6cl">${esc(tr(o.attention ? 'تم' : 'إغلاق الطلب'))}</button></details>` : ''}`,
    { ok: acc ? 'قبول وإنشاء أمر بيع' : 'إغلاق', wide: 1, onOk: async () => { if (!acc) return; await db.rpc('shop_order_accept', { p_id: o.shop_order_id }); toast(tr('أُنشئ أمر البيع')); route(); } });
  const run = async (b, f) => { try { await busy(b, f); } catch (e) { showErr($('#merr', d), e); } };
  if ($('#s6fx', d)) $('#s6fx', d).onclick = e => run(e.target, async () => { await db.rpc('store_order_fix', { p_id: o.id, p_name: $('[name=cn]', d).value, p_phone: $('[name=cp]', d).value }); d.close(); route(); s61Order(o.id); });
  if ($('#s6cl', d)) $('#s6cl', d).onclick = e => run(e.target, async () => { await db.rpc('store_order_close', { p_id: o.id, p_note: $('[name=cr]', d).value }); d.close(); toast(tr('تم الحفظ')); route(); });
  $$('[data-bk]', d).forEach(b => b.onclick = () => { d.close(); s61Back(out.find(n => n.note === b.dataset.bk), () => s61Order(o.id)); });
  $$('[data-lt]', d).forEach(b => b.onclick = () => { d.close(); s61Late([out.find(n => n.note === b.dataset.lt)], () => s61Order(o.id)); });
  $$('[data-m]', d).forEach(b => b.onclick = () => { const l = o.lines.find(x => x.sid === b.dataset.m); d.close(); s61Match({ id: l.sid, name: l.name, sku: l.sku }, () => s61Order(o.id)); });
}

// an earlier delivery leaves the stock on a chosen day (0365): its own date, or today when that month is closed. n.from = the first open day
function s61Late(ns, then) {
  const done = new Set(), shut = ns.some(n => n.from > n.date);
  modal(tr('إخراج من المخزون'), `<p>${esc(tr('اختر تاريخ قيد الإخراج لكل تسليم.'))}</p>${shut ? `<div class="note small">${esc(tr('شهر التسليم مقفل في الدفاتر، فيُسجل القيد في تاريخ مفتوح بعده.'))}</div>` : ''}<div class="fg">${ns.map((n, i) => field(tr('التسليم') + ' ' + n.no + ' · ' + String(n.date).slice(0, 10), `<input type="date" name="d${i}" required min="${esc(n.from)}" max="${today()}" value="${esc(STP.lateDay(n, today()))}">`)).join('')}</div>`,
    { ok: 'إخراج من المخزون', onOk: async f => { ns.forEach((n, i) => { if (!f['d' + i]) throw new Error(tr('اختر التاريخ')); });
      for (const [i, n] of ns.entries()) if (!done.has(n.note)) { await db.rpc('store_issue_late', { p_note: n.note, p_date: f['d' + i] }); done.add(n.note); }   // one refused: the ones before it are not sent again
      toast(tr('خرجت البضاعة من المخزون')); if (then) then(); } });
}
// pieces the customer brought back after the hand over (0365)
function s61Back(n, then) {
  const ls = n.lines.filter(l => +l.qty > +l.back);
  modal(tr('مرتجع من التسليم') + ' ' + n.no, `<div class="fg">${ls.map(l => field(l.name, inp('q_' + l.line, '0', `type="number" min="0" max="${+l.qty - +l.back}" step="any"`)) + (l.serial ? field(tr('الأرقام التسلسلية') + ' · ' + l.name, `<textarea name="s_${l.line}" rows="2" dir="ltr"></textarea>`) : '')).join('')}${field('السبب', inp('r', '', 'required maxlength="300"'), 'wide')}</div><p class="small muted">${esc(tr('تعود الكمية إلى المخزون بالتكلفة التي خرجت بها. رد المبلغ للعميل يتم في المتجر.'))}</p>`,
    { ok: 'تسجيل المرتجع', onOk: async f => { const p = ls.map(l => ({ line: l.line, qty: +f['q_' + l.line] || 0, serials: String(f['s_' + l.line] || '').split(/[\s,،]+/).filter(Boolean) })).filter(x => x.qty > 0); if (!p.length) throw new Error(tr('اختر ما رجع'));
      await db.rpc('store_issue_return', { p_note: n.note, p_lines: p, p_reason: f.r }); toast(tr('سُجّل المرتجع')); if (then) then(); } });
}

/* ---------------- #/storebooks: what the platform invoiced, in the company's own books (0365) ---------------- */
VIEWS['#/storebooks'] = async (page, arg, q) => {
  if (!can('je')) { page.innerHTML = `<div class="err">${esc(tr('غير مصرح'))}</div>`; return; }
  const all = q.get('s') === 'all', v = await db.rpc('store_books_view', { p_company: S.cid, p_show: all ? 'all' : 'open' }), rows = v.rows, st = STP.STOCK;
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('مبيعات المتاجر في الدفاتر'))}</h1><div class="muted small">${esc(tr('طلبات سُلّمت وفاتورتها من منصة المتجر. سجّل إيرادها بقيد يومية من تقرير المنصة، ثم اربط القيد بطلباته هنا كي لا يُنسى طلب ولا يُسجل مرتين.'))}</div></div><a class="btn" href="#/journal">${esc(tr('القيود اليومية'))}</a></div>
    <div class="tabs" style="max-width:420px">${[['', 'بلا قيد إيراد'], ['all', 'الكل']].map(([k, t]) => `<a class="tab${(k === 'all') === all ? ' on' : ''}" href="#/storebooks${k ? '?s=all' : ''}"${(k === 'all') === all ? ' aria-current="true"' : ''}>${esc(tr(t))}</a>`).join('')}</div>
    <div class="card"><div class="row" style="gap:16px;flex-wrap:wrap;margin-bottom:8px"><span>${esc(tr('قبل الضريبة'))} <b>${money(v.net)}</b></span><span>${esc(tr('الضريبة'))} <b>${money(v.vat)}</b></span><span>${esc(tr('الإجمالي'))} <b>${money(v.total)}</b></span></div>${+v.n > rows.length ? `<div class="note small">${esc(tr('المجموع لكل الطلبات والقائمة تعرض أقدم'))} <span class="num">${rows.length}</span></div>` : ''}
      ${!all && rows.length ? `<div class="row" style="gap:6px;flex-wrap:wrap;margin-bottom:8px"><button type="button" class="btn" id="sbA">${esc(tr('تحديد الكل'))}</button><button type="button" class="btn pri" id="sbC">${esc(tr('ربط بقيد الإيراد'))}</button><span id="sbS" class="small muted" role="status"></span></div>` : ''}
      <div id="sbT">${s61Tbl([...(all ? [] : [{ t: 'تحديد', h: r => `<input type="checkbox" data-sb="${r.id}" style="width:auto" aria-label="${esc(tr('تحديد'))} ${esc(r.ext_no)}">` }]), { t: 'الطلب', h: r => `<b class="num">${esc(r.ext_no)}</b> · <a class="num" href="#/orders/${r.order}">${esc(r.no)}</a><div class="small muted" data-nt>${esc(r.store)}</div>` }, { t: 'التسليم', h: r => fdate(r.day) },
        { t: 'قبل الضريبة', r: 1, h: r => money(r.net) }, { t: 'الضريبة', r: 1, h: r => money(r.vat) }, { t: 'الإجمالي', r: 1, h: r => money(r.total) },
        { t: 'المخزون', h: r => `${s61Bdg(st[r.stock])}${r.cost != null ? `<div class="small muted">${esc(tr('التكلفة'))} ${money(r.cost)}</div>` : ''}${r.can && (r.late || []).length ? ` <button type="button" class="btn sm" data-sl="${r.id}">${esc(tr('إخراج من المخزون'))}</button>` : ''}` },
        { t: 'قيد الإيراد', h: r => (r.entry ? `<span class="num">${esc(r.entry_no)}</span> <button type="button" class="btn sm" data-sx="${r.id}" aria-label="${esc(tr('فك الربط'))} ${esc(r.ext_no)}">×</button>` : s61Bdg(['لم يُسجل', 'wait'])) + (r.state !== 'open' ? `<div class="small bad">${esc(tr(r.state === 'cancelled' ? 'أُلغي في المتجر' : 'رُدّ مبلغه في المتجر'))}</div>` : '') }], rows, { empty: all ? 'لا توجد طلبات مسلّمة' : 'كل الطلبات المسلّمة سُجّل إيرادها', page: false })}</div></div>`;
  const sel = () => $$('[data-sb]:checked', page).map(c => c.dataset.sb), pick = () => rows.filter(r => sel().includes(r.id)), upd = () => { const t = STP.total(pick()); $('#sbS', page).textContent = t.n ? tr('المحدد') + ' ' + t.n + ' · ' + tr('قبل الضريبة') + ' ' + moneyN(t.net) + ' · ' + tr('الضريبة') + ' ' + moneyN(t.vat) : ''; };
  const go = async (b, f) => { try { await busy(b, f); route(); } catch (e) { toast(errWords(e.message)); } };
  $$('[data-sb]', page).forEach(c => c.onchange = upd);
  if ($('#sbA', page)) $('#sbA', page).onclick = () => { const b = $$('[data-sb]', page), on = b.some(c => !c.checked); b.forEach(c => c.checked = on); upd(); };
  $$('[data-sl]', page).forEach(b => b.onclick = () => s61Late(rows.find(r => r.id === b.dataset.sl).late, route));
  $$('[data-sx]', page).forEach(b => b.onclick = async () => { if (await confirmBox(tr('فك الربط'), tr('يعود الطلب إلى قائمة ما لم يُسجل إيراده. القيد نفسه لا يتغير.'), tr('فك الربط'))) go(b, () => db.rpc('store_books_cover', { p_company: S.cid, p_ids: [b.dataset.sx], p_entry: null })); });
  if ($('#sbC', page)) $('#sbC', page).onclick = async () => { const ids = sel(), t = STP.total(pick()); if (!ids.length) return toast(tr('حدد الطلبات أولا'));
    const es = await db.get('journal_entries', { company_id: 'eq.' + S.cid, source: 'eq.manual', order: 'date.desc,no.desc', limit: 200, select: 'id,no,date,memo' });
    modal(tr('ربط بقيد الإيراد'), `<p>${esc(tr('الطلبات المحددة'))}: <b class="num">${t.n}</b> · ${esc(tr('قبل الضريبة'))} <b>${money(t.net)}</b> · ${esc(tr('الضريبة'))} <b>${money(t.vat)}</b></p>${field('القيد', `<select name="e" required>${opt('', tr('اختر'))}${es.map(e => opt(e.id, e.no + ' · ' + fdate(e.date) + ' · ' + (uN(e.memo) || ''))).join('')}</select>`, 'wide')}<p class="small muted">${esc(tr('سجّل القيد أولا من «القيود اليومية» إن لم يكن هنا. يقارن وعد إيراد القيد بمجموع طلباته قبل الضريبة ويذكر الفرق.'))}</p>`,
      { ok: 'ربط', onOk: async f => { if (!f.e) throw new Error(tr('اختر القيد')); const r = await db.rpc('store_books_cover', { p_company: S.cid, p_ids: ids, p_entry: f.e }); route();
        if (+r.diff) setTimeout(() => modal(tr('فرق بين القيد وطلباته'), `<p>${esc(tr('إيراد القيد'))} <b>${money(r.entry_net)}</b> · ${esc(tr('مجموع طلباته قبل الضريبة'))} <b>${money(r.orders_net)}</b> · ${esc(tr('الفرق'))} <b class="bad">${money(r.diff)}</b></p><p class="small muted">${esc(tr('قد يكون سببه طلبات أخرى في التقرير أو مبالغ مردودة. راجعه مع محاسبك.'))}</p>`), 80); else toast(tr('رُبط القيد بطلباته، والمجموعان متساويان')); } }); };
};

/* ---------------- items ---------------- */
function s61Match(r, then) {
  modal(tr('صنف المتجر وما يقابله'), `<p style="overflow-wrap:anywhere"><b data-nt>${esc(r.name || '—')}</b>${r.sku ? ` · <span class="num" dir="ltr">${esc(r.sku)}</span>` : ''}</p><div class="fg">${field('الصنف في وعد', itemPick('item', { id: r.item_id || '', text: r.item ? r.item.code + ' · ' + r.item.name : '' }), 'wide')}</div><p class="small muted">${esc(tr('يتذكره وعد لكل طلب قادم من هذا المتجر.'))}</p>`,
    { onOk: async f => { if (!f.item) throw new Error(tr('اختر الصنف من القائمة')); const n = await db.rpc('store_item_match', { p_id: r.id, p_item: f.item }); toast(tr('تم الحفظ') + (n ? ' · ' + tr('طلبات أصبحت جاهزة') + ' ' + n : '')); await route(); if (then) then(); } });
}
async function s61Items(box, v, q) {
  const st = q.get('s') || 'all', live = v.links.filter(l => l.status !== 'off'), lk = live.find(l => l.id === q.get('l')) || live[0], F = { all: 'الكل', un: 'بلا مقابل', send: 'تُرسل للمتجر', err: 'لم تُرسل' };
  if (!lk) { box.innerHTML = `<div class="card"><p class="muted">${esc(tr('اربط متجرا أولا'))}</p></div>`; return; }
  const w = { link_id: 'eq.' + lk.id, order: 'name', limit: 1000, select: 'id,sku,name,item_id,by_user,send_stock,send_price,last_qty,last_price,pushed_at,err,ext_product' };
  if (st === 'un') w.item_id = 'is.null'; else if (st === 'send') w.or = '(send_stock.eq.true,send_price.eq.true)'; else if (st === 'err') w.err = 'not.is.null';
  const rows = await db.get('store_items', w), ids = [...new Set(rows.map(r => r.item_id).filter(Boolean))], im = {};
  for (let i = 0; i < ids.length; i += 100) (await db.get('items', { id: 'in.(' + ids.slice(i, i + 100).join(',') + ')', select: 'id,code,name' })).forEach(x => im[x.id] = x);
  rows.forEach(r => r.item = im[r.item_id]); const href = (s, l) => `#/storelinks?t=items&s=${s}&l=${l}`;
  box.innerHTML = `${live.length > 1 ? `<div class="row" style="margin:8px 0">${field('المتجر', `<select id="s6lk">${live.map(l => opt(l.id, uN(l.name), lk.id)).join('')}</select>`)}</div>` : ''}<div class="tabs" style="flex-wrap:wrap">${Object.entries(F).map(([k, t]) => `<a class="tab${st === k ? ' on' : ''}" href="${href(k, lk.id)}"${st === k ? ' aria-current="true"' : ''}>${esc(tr(t))}</a>`).join('')}</div>
    <div class="card"><div class="row" style="justify-content:space-between;gap:6px;flex-wrap:wrap;margin-bottom:8px"><span class="small muted">${esc(tr('آخر تحديث للأصناف'))}: ${s61At(lk.items_at)}</span>${lk.status === 'on' ? `<button type="button" class="btn sm" id="s6it">${esc(tr('تحديث الأصناف من المتجر'))}</button>` : ''}</div>
      ${!(lk.push_stock || lk.push_price) ? `<div class="note small">${esc(tr('إرسال الكميات والأسعار متوقف لهذا المتجر. فعّله من إعداد المتجر ثم اختر الأصناف هنا.'))}</div>` : ''}<div id="s6i">${s61Tbl([
      { t: 'في المتجر', h: r => `<span data-nt>${esc(r.name || '—')}</span>${r.sku ? `<div class="small muted num"><bdi>${esc(r.sku)}</bdi></div>` : ''}` }, { t: 'في وعد', h: r => r.item ? `<span class="num">${esc(r.item.code)}</span> <span data-nt>${esc(r.item.name)}</span>${r.by_user ? '' : ` <span class="small muted">${esc(tr('بالرمز'))}</span>`}` : `<span class="badge wait">${esc(tr('بلا مقابل'))}</span>` },
      { t: 'يُرسل', h: r => [r.send_stock && tr('الكمية') + (r.last_qty != null ? ' ' + qtyTxt(r.last_qty) : ''), r.send_price && tr('السعر') + (r.last_price != null ? ' ' + money(r.last_price) : '')].filter(Boolean).map(esc).join('<br>') || '—' }, { t: 'آخر إرسال', h: r => r.err ? `<span class="bad small">${esc(tr(STP.PERR[r.err] || STP.PERR.refused))}</span>` : s61At(r.pushed_at) }], rows, { onRow: true, empty: 'لا توجد أصناف: حدّث الأصناف من المتجر' })}</div></div>`;
  if ($('#s6lk', box)) $('#s6lk', box).onchange = e => { location.hash = href(st, e.target.value); };
  if ($('#s6it', box)) $('#s6it', box).onclick = async e => { try { await busy(e.target, async () => { const r = await fnCall('stores', { op: 'items', link: lk.id }); toast(r.err ? tr(STP.ERR[r.err] || STP.ERR.other) : tr('أصناف المتجر') + ' ' + r.n); }); route(); } catch (x) { toast(errWords(x.message)); } };
  bindRows($('#s6i', box), rows, r => { if (!v.admin || !r.item || !r.ext_product) return s61Match(r);
    const d = modal(uN(r.name) || tr('صنف المتجر'), `<p>${esc(tr('في وعد'))}: <b><span class="num">${esc(r.item.code)}</span> <span data-nt>${esc(r.item.name)}</span></b> <button type="button" class="btn sm" id="s6mt">${esc(tr('تغيير'))}</button></p><div class="fg">${s61Chk('ss', r.send_stock, 'أرسل كميته إلى المتجر')}${s61Chk('sp', r.send_price, 'أرسل سعره إلى المتجر')}</div><p class="small muted">${esc(tr('الكمية هي المتاح في مستودع المتجر بعد كمية الأمان، وتُرسل مع المزامنة التالية بعد تغيّرها.'))}</p>`,
      { onOk: async f => { await db.rpc('store_item_send', { p_ids: [r.id], p_stock: !!f.ss, p_price: !!f.sp }); toast(tr('تم الحفظ')); route(); } });
    $('#s6mt', d).onclick = () => { d.close(); s61Match(r); }; });
}
