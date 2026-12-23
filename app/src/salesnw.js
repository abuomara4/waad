'use strict';
/* ===== 0323: sales «غير موجودة» group A — the parts other screens call (the screens themselves are in salesnv.js, loaded on first visit) =====
   contacts of a customer, its group, its mail; quote lines with sections / optional lines / alternatives / configuration; revisions;
   the price-rule warnings and approval on quotes and orders; the quote's public page choices; the bell. */
const SN_ROLES = { purchasing: 'المشتريات', finance: 'المالية', management: 'الإدارة', technical: 'فني', sales: 'المبيعات', other: 'أخرى' };
const SN_ISS = { disc: 'خصم فوق الحد', cost: 'تحت التكلفة', margin: 'هامش أقل من الحد', floor: 'تحت السعر الأدنى' };   // floor: 0341
const snMgr = () => has('owner', 'admin', 'finance');
async function snPeople() {
  const [ms, em] = await Promise.all([db.get('members', { company_id: 'eq.' + S.cid, select: 'user_id,employee_id,role' }).catch(() => []), employeesMap().catch(() => ({}))]);
  return ms.map(m => ({ id: m.user_id, name: m.employee_id && em[m.employee_id] ? em[m.employee_id].full_name : (m.user_id === ((S.session || {}).user || {}).id ? tr('أنا') : '') })).filter(x => x.name);
}

/* ---------- 1. contacts of a customer / supplier ---------- */
async function partyContacts(p) {
  const rows = await db.get('party_contacts', { party_id: 'eq.' + p.id, order: 'active.desc,is_primary.desc,name' }).catch(() => []);
  const gets = c => [c.gets_quotes && 'العروض', c.gets_invoices && 'الفواتير', c.gets_statements && 'كشوف الحساب'].filter(Boolean).map(x => tr(x)).join('، ');
  const d = modal(tr('جهات الاتصال') + ' · ' + p.name, `<p class="small muted" style="margin-top:0">${esc(tr('كل شخص لدى العميل ودوره، وما يُرسل إليه: العروض للمشتريات والفواتير للمالية مثلا. يُقترح بريده عند الإرسال.'))}</p>
    ${tbl([{ t: 'الاسم', h: c => esc(c.name) + (c.is_primary ? ` <span class="badge ok">${esc(tr('الأساسي'))}</span>` : '') + (c.active ? '' : ` <span class="badge">${esc(tr('موقوف'))}</span>`) + (c.title ? `<div class="small muted">${esc(c.title)}</div>` : '') },
      { t: 'الدور', h: c => esc(tr(SN_ROLES[c.role] || c.role)) }, { t: 'الجوال', h: c => c.mobile || c.phone ? `<span class="num" dir="ltr">${esc(c.mobile || c.phone)}</span>` : '' },
      { t: 'البريد', h: c => c.email ? `<a href="mailto:${esc(c.email)}" dir="ltr">${esc(c.email)}</a>` : '' }, { t: 'يستلم', h: c => esc(gets(c)) }], rows, { empty: 'لا توجد جهات اتصال', onRow: true, search: false })}
    <div class="row" style="margin-top:10px"><button type="button" class="btn pri" id="snpcn">+ ${esc(tr('جهة اتصال'))}</button></div>`, { ok: null, wide: true });
  const form = c => { const v = c || { role: 'other', active: true };
    modal(c ? tr('تعديل جهة الاتصال') : tr('جهة اتصال جديدة'), `<div class="fg">${field('الاسم', inp('name', v.name, 'required maxlength="120"'))}${field('الدور', `<select name="role">${Object.entries(SN_ROLES).map(([k, t]) => opt(k, tr(t), v.role)).join('')}</select>`)}
      ${field('المسمى الوظيفي', inp('title', v.title, 'maxlength="120"'))}${field('الجوال', inp('mobile', v.mobile, 'dir="ltr" maxlength="30"'))}${field('الهاتف', inp('phone', v.phone, 'dir="ltr" maxlength="30"'))}
      ${field('البريد', inp('email', v.email, 'type="email" dir="ltr" maxlength="200"'))}
      <div class="wide">${['gets_quotes:يستلم عروض الأسعار', 'gets_invoices:يستلم الفواتير', 'gets_statements:يستلم كشوف الحساب', 'is_primary:جهة الاتصال الأساسية', 'active:نشط'].map(x => { const [k, t] = x.split(':'); return `<label class="row" style="gap:6px"><input type="checkbox" name="${k}" style="width:auto" ${v[k] ? 'checked' : ''}> ${esc(tr(t))}</label>`; }).join('')}</div>
      ${field('ملاحظات', inp('note', v.note, 'maxlength="300"'), 'wide')}</div>`, { onOk: async f => {
      await db.rpc('party_contact_save', { p_party: p.id, p_doc: { id: c ? c.id : null, name: f.name, role: f.role, title: f.title, mobile: f.mobile, phone: f.phone, email: f.email, gets_quotes: !!f.gets_quotes, gets_invoices: !!f.gets_invoices, gets_statements: !!f.gets_statements, is_primary: !!f.is_primary, active: !!f.active, note: f.note } });
      toast(tr('تم الحفظ')); setTimeout(() => partyContacts(p), 50); } }); };
  $('#snpcn', d).onclick = () => form(null); bindRows(d, rows, form);
}
// the addresses a document of this kind goes to: the contacts marked for it, else the primary, else the customer's own e-mail
async function snRecipients(partyId, kind) {
  const cs = await db.get('party_contacts', { party_id: 'eq.' + partyId, active: 'eq.true', select: 'name,email,mobile,phone,gets_quotes,gets_invoices,gets_statements,is_primary' }).catch(() => []);
  const k = { quote: 'gets_quotes', order: 'gets_quotes', invoice: 'gets_invoices', statement: 'gets_statements' }[kind];
  const m = cs.filter(c => c[k] && c.email); return m.length ? m : cs.filter(c => c.is_primary && c.email);
}

/* ---------- 2. customer group ---------- */
async function custGroupDlg(p) {
  const ps = await db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.customer', parent_id: 'is.null', id: 'neq.' + p.id, select: 'id,name', order: 'name' }).catch(() => []);
  modal(tr('مجموعة العميل والائتمان'), `<p class="small muted" style="margin-top:0">${esc(tr('العميل الفرع يتبع شركة أم: تُجمع أرصدة المجموعة وأوامرها المفتوحة مقابل حد ائتمان واحد على رأس المجموعة، مع بقاء حد كل عميل.'))}</p>
    <div class="fg">${field('الشركة الأم (رأس المجموعة)', `<select name="parent"><option value="">${esc(tr('— لا يتبع مجموعة —'))}</option>${ps.map(x => opt(x.id, x.name, p.parent_id)).join('')}</select>`)}
    ${field('حد ائتمان المجموعة (لرأس المجموعة)', inp('glimit', p.group_limit == null ? '' : +p.group_limit, 'type="number" min="0" step="0.01"'))}</div>`, { onOk: async f => {
    await db.rpc('customer_group_set', { p_party: p.id, p_parent: blank(f.parent), p_group_limit: f.parent ? null : (f.glimit === '' ? null : +f.glimit) }); toast(tr('تم الحفظ')); route(); } });
}

/* ---------- the customer's file (statement page): contacts, group, sales mail ---------- */
async function custFile10(page, p) {
  if (p.kind !== 'customer' || !can('sales')) return;
  const [cs, mails, st] = await Promise.all([db.get('party_contacts', { party_id: 'eq.' + p.id, active: 'eq.true', order: 'is_primary.desc,name' }).catch(() => []),
    db.get('sales_mails', { party_id: 'eq.' + p.id, order: 'at.desc', limit: 20 }).catch(() => []), db.rpc('credit_status', { p_company: S.cid, p_party: p.id }).catch(() => null)]);
  const box = document.createElement('div'); box.className = 'card'; box.id = 'snfile';
  const g = st && st.group;
  box.innerHTML = `<div class="row" style="justify-content:space-between"><h2 style="margin:0">${esc(tr('جهات الاتصال والمراسلات'))}</h2><div class="row" style="gap:6px"><button type="button" class="btn sm" id="snfc">${esc(tr('جهات الاتصال'))}</button>${snMgr() ? `<button type="button" class="btn sm" id="snfg">${esc(tr('مجموعة العميل'))}</button>` : ''}</div></div>
    ${g ? `<p class="small">${esc(tr('ضمن مجموعة'))} <b>${esc(g.head_name)}</b> · ${esc(tr('عدد العملاء'))} <span class="num">${g.members}</span>${g.limit != null ? ` · ${esc(tr('حد المجموعة'))} ${money(g.limit)} · ${esc(tr('تعرض المجموعة'))} ${money(g.exposure)}` : ''}</p>` : ''}
    ${cs.length ? `<p class="small">${cs.map(c => `<span class="badge">${esc(c.name)} · ${esc(tr(SN_ROLES[c.role] || ''))}</span>${c.email ? ` <a href="mailto:${esc(c.email)}" dir="ltr" class="small">${esc(c.email)}</a>` : ''}`).join(' &nbsp; ')}</p>` : ''}
    ${mails.length ? `<h3 style="margin:10px 0 6px">${esc(tr('بريد المبيعات'))}</h3>` + tbl([{ t: 'التاريخ', h: m => fdate(String(m.at).slice(0, 10)) }, { t: 'الاتجاه', h: m => `<span class="badge ${m.direction === 'in' ? 'info' : ''}">${esc(tr(m.direction === 'in' ? 'وارد' : 'صادر'))}</span>` },
      { t: 'من', h: m => esc(m.from_name || m.from_email || '') }, { t: 'الموضوع', h: m => esc(m.subject || '') + (m.body ? `<div class="small muted" style="white-space:pre-wrap">${esc(String(m.body).slice(0, 240))}</div>` : '') }], mails, { search: false }) : ''}`;
  const after = $('#pfile', page) || $('.head', page); if (after) after.after(box);
  $('#snfc', box).onclick = () => partyContacts(p).catch(e => toast(e.message));
  if ($('#snfg', box)) $('#snfg', box).onclick = () => custGroupDlg(p).catch(e => toast(e.message));
}

/* ---------- 5–7. quote lines: section, optional, alternative, configuration ---------- */
let SN_OPTS = null;   // item id → its active options (loaded once per company visit)
async function snOptsLoad() {
  if (SN_OPTS && SN_OPTS.cid === S.cid) return SN_OPTS.m;
  const rows = await db.get('item_options', { company_id: 'eq.' + S.cid, active: 'eq.true', order: 'item_id,pos' }).catch(() => []), m = {};
  rows.forEach(o => (m[o.item_id] = m[o.item_id] || []).push(o)); SN_OPTS = { cid: S.cid, m }; return m;
}
const snLineTags = l => [l.section && `<span class="badge">${esc(l.section)}</span>`, l.opt && `<span class="badge info">${esc(tr('اختياري'))}${l.picked ? ' ✓' : ''}</span>`,
  l.alt && `<span class="badge info">${esc(tr('بديل'))} ${esc(l.alt)}${l.picked ? ' ✓' : ''}</span>`, l.config && l.config.length && `<span class="badge ok">${esc(SNP.cfgText(l.config))}</span>`].filter(Boolean).join(' ');
// the extra cell of a line in the quote / order form
const snLineCell = l => `<button type="button" class="btn sm" data-snl aria-label="${esc(tr('خيارات البند'))}">⋯</button><div class="small">${snLineTags(l)}</div>`;
// the configuration dialog: one option per group; price = the customer's price + additions (the price stays editable)
async function snCfgDlg(l, it, base, done) {
  const os = (await snOptsLoad())[it.id] || []; if (!os.length) return done && done(false);
  const grps = [...new Set(os.map(o => o.grp))], cur = {}; (l.config || []).forEach(c => cur[c.grp] = c.name);
  modal(tr('إعداد الصنف') + ' · ' + it.name, `<div class="fg">${grps.map((g, i) => { const req = os.some(o => o.grp === g && o.required);
      return field(g + (req ? ' *' : ''), `<select name="g${i}">${req ? '' : `<option value="">—</option>`}${os.filter(o => o.grp === g).map(o => opt(o.name, o.name + (n0(o.price_add) ? ' (+' + moneyN(o.price_add) + ')' : ''), cur[g])).join('')}</select>`); }).join('')}</div>
    <p class="small muted">${esc(tr('السعر المقترح = سعر الصنف للعميل + إضافات الخيارات، ويبقى قابلا للتعديل ويخضع لقواعد الخصم.'))}</p>`, { onOk: async f => {
    l.config = grps.map((g, i) => f['g' + i] ? { grp: g, name: f['g' + i], add: n0((os.find(o => o.grp === g && o.name === f['g' + i]) || {}).price_add) } : null).filter(Boolean);
    const errs = SNP.cfgCheck(os, l.config); if (errs.length) throw new Error(tr('اختر') + ' «' + errs[0][1] + '»');
    l.price = SNP.cfgPrice(base, l.config, typeof priceDec === 'function' ? priceDec() : 2); l.desc = SNP.cfgText(l.config); l.pman = true; done && done(true); } });
}
async function snLineDlg(l, kind, im, done) {
  const it = im[l.item] || null, os = it ? (await snOptsLoad())[it.id] || [] : [];
  const d = modal(tr('خيارات البند'), `<div class="fg">${field('القسم في العرض (عنوان يجمع البنود)', inp('section', l.section || '', 'maxlength="120"'))}
    ${kind === 'quote' ? field('نوع البند', `<select name="t">${opt('', tr('بند عادي'), l.opt ? 'o' : l.alt ? 'a' : '')}${opt('o', tr('اختياري (لا يُحسب إلا إذا اختاره العميل)'), l.opt ? 'o' : l.alt ? 'a' : '')}${opt('a', tr('بديل (يُحسب واحد من مجموعته)'), l.opt ? 'o' : l.alt ? 'a' : '')}</select>`)
      + field('مجموعة البدائل', inp('alt', l.alt || '', 'maxlength="40" placeholder="' + esc(tr('مثل: أ')) + '"')) + `<label class="row wide" style="gap:6px"><input type="checkbox" name="picked" style="width:auto" ${l.picked ? 'checked' : ''}> ${esc(tr('مختار (يُحسب في الإجمالي)'))}</label>` : ''}</div>
    ${os.length ? `<button type="button" class="btn sm" id="sncf">${esc(tr('إعداد الصنف وخياراته'))}</button> <span class="small">${esc(SNP.cfgText(l.config))}</span>` : ''}`, { onOk: async f => {
    l.section = (f.section || '').trim() || null;
    if (kind === 'quote') { l.opt = f.t === 'o'; l.alt = f.t === 'a' ? ((f.alt || '').trim() || 'أ') : null; l.picked = !!f.picked; }
    done && done(); } });
  if ($('#sncf', d)) $('#sncf', d).onclick = () => { d.close(); snCfgDlg(l, it, n0(l.price) - SNP.cfgAdd(l.config), () => done && done()); };
}
// a new item picked: an item with options opens its configuration at once
async function snItemPicked(l, it, done) { if (!it) return; const os = (await snOptsLoad())[it.id] || []; l.config = null; if (os.length) snCfgDlg(l, it, n0(l.price), done); }

/* ---------- 9. price rules in the form: warnings before saving ---------- */
async function snPriceWarn(el, party, lines) {
  if (!el) return;
  const ls = lines.filter(l => l.item).map(l => ({ item: l.item, qty: n0(l.qty == null ? 1 : l.qty), net: SNP.rnd(n0(l.price) * (1 - n0(l.disc) / 100), 4), add: SNP.cfgAdd(l.config) }));
  if (!ls.length) { el.innerHTML = ''; return; }
  const iss = await db.rpc('price_check', { p_company: S.cid, p_party: party || null, p_lines: ls }).catch(() => []);
  if (!el.isConnected) return;
  el.innerHTML = (iss || []).length ? `<div class="note" role="status">${(iss || []).map(x => `<div>${esc(x.code + ' · ' + x.name)}: <b>${esc(tr(SN_ISS[x.kind]))}</b>${x.v != null ? ' <span class="num">' + x.v + '%</span>' : ''}${x.lim != null ? ' (' + esc(tr('الحد')) + ' <span class="num">' + x.lim + '%</span>)' : ''} · ${esc(tr(x.act === 'approve' ? 'يحتاج اعتماد المدير' : 'تنبيه'))}</div>`).join('')}</div>` : '';
}

/* ---------- the quote / order page: price approval, revisions, choices ---------- */
async function soView10(page, doc, lines, kind, L) {
  const box = document.createElement('div'); const parts = [];
  const iss = doc.price_issues || [];
  if (doc.price_appr || iss.length) {
    const st = { pending: ['بانتظار اعتماد الخصم أو السعر', 'wait'], approved: ['اعتُمد الخصم أو السعر', 'ok'], rejected: ['رُفض الخصم أو السعر', 'bad'] }[doc.price_appr] || ['تنبيهات الأسعار', ''];
    const canDec = doc.price_appr === 'pending' && (snMgr() || ((await salesSet().catch(() => ({}))).rep_managers || []).includes(((S.session || {}).user || {}).id));
    parts.push(`<div class="note"><b><span class="badge ${st[1]}">${esc(tr(st[0]))}</span></b> ${iss.map(x => `<span class="small">${esc(x.code)}: ${esc(tr(SN_ISS[x.kind]))}${x.v != null ? ' ' + x.v + '%' : ''}</span>`).join(' · ')}${doc.price_note ? `<div class="small">${esc(doc.price_note)}</div>` : ''}
      ${canDec ? `<div class="row" style="gap:6px;margin-top:6px"><button type="button" class="btn sm pri" id="snpa">${esc(tr('اعتماد'))}</button><button type="button" class="btn sm danger" id="snpr">${esc(tr('رفض'))}</button></div>` : ''}</div>`);
  }
  if (kind === 'quote') {
    const choice = lines.filter(l => l.opt || l.alt), edit = ['open', 'accepted'].includes(doc.status) && can('sales');
    if (choice.length) parts.push(`<div class="card"><h3 style="margin-top:0">${esc(tr('البنود الاختيارية والبدائل'))}</h3>${choice.map(l => `<label class="row" style="gap:6px"><input type="${l.alt ? 'radio' : 'checkbox'}" name="snp_${esc(l.alt || l.id)}" data-snpick="${l.id}" style="width:auto" ${l.picked ? 'checked' : ''} ${edit ? '' : 'disabled'}>
      ${esc((L.im[l.item_id] || {}).name || '')}${l.description ? ' · ' + esc(l.description) : ''} · ${money(l.amount)} ${l.alt ? `<span class="badge info">${esc(tr('بديل'))} ${esc(l.alt)}</span>` : `<span class="badge">${esc(tr('اختياري'))}</span>`}</label>`).join('')}</div>`);
    if (doc.rev || doc.status === 'rejected') parts.push(`<div class="row" style="gap:6px">${doc.rev ? `<button type="button" class="btn sm" id="snrv">${esc(tr('المراجعات'))} (R${doc.rev})</button>` : ''}${doc.status === 'rejected' && can('sales') ? `<button type="button" class="btn sm" id="snro">${esc(tr('مراجعة جديدة للعرض'))}</button>` : ''}</div>`);
  }
  if (kind === 'order' && doc.status === 'open' && lines.some(l => n0(l.qty) > n0(l.delivered)) && n0(lines.reduce((a, l) => a + n0(l.delivered), 0)) > 0) parts.push(`<p class="small"><a href="#/backorders">${esc(tr('الطلبات المؤجلة: المتبقي من هذا الأمر بانتظار البضاعة'))}</a></p>`);
  if (!parts.length) return;
  box.innerHTML = parts.join(''); $('.head', page).after(box);
  const on = (s, fn) => { const b = $(s, box); if (b) b.onclick = fn; };
  on('#snpa', () => modal(tr('اعتماد الخصم أو السعر'), field('ملاحظة (اختيارية)', inp('n', '', 'maxlength="500"')), { ok: tr('اعتماد'), onOk: async f => { await db.rpc('so_price_decide', { p_id: doc.id, p_ok: true, p_note: blank(f.n) }); toast(tr('اعتُمد')); route(); } }));
  on('#snpr', () => modal(tr('رفض الخصم أو السعر'), field('السبب', inp('n', '', 'required maxlength="500"')), { ok: tr('رفض'), onOk: async f => { await db.rpc('so_price_decide', { p_id: doc.id, p_ok: false, p_note: f.n }); toast(tr('تم')); route(); } }));
  on('#snrv', () => snRevs(doc, lines, L).catch(e => toast(e.message)));
  on('#snro', () => modal(tr('مراجعة جديدة للعرض'), field('سبب المراجعة', inp('n', '', 'required maxlength="300"')) + `<p class="small muted">${esc(tr('يُحفظ العرض المرفوض في سجل المراجعات ويُفتح برقم مراجعة جديد لتعديله وإرساله.'))}</p>`, { ok: tr('فتح المراجعة'), onOk: async f => { await db.rpc('quote_reopen', { p_id: doc.id, p_note: f.n }); location.hash = '#/quotes/' + doc.id + '/edit'; } }));
  $$('[data-snpick]', box).forEach(b => b.onchange = async () => { try { await db.rpc('quote_pick', { p_id: doc.id, p_line: +b.dataset.snpick, p_on: b.checked }); route(); } catch (e) { toast(e.message); route(); } });
}
async function snRevs(doc, lines, L) {
  const revs = await db.get('sales_quote_revs', { order_id: 'eq.' + doc.id, order: 'rev.desc' });
  const nm = l => esc((L.im[l.item_id] || {}).name || '') + (l.description ? ' · ' + esc(l.description) : '');
  const d = modal(tr('مراجعات العرض') + ' ' + doc.no, tbl([{ t: 'المراجعة', h: r => `<b class="num">R${r.rev}</b>` }, { t: 'حُفظت', h: r => fdate(String(r.at).slice(0, 10)) }, { t: 'الإجمالي', r: 1, h: r => money((r.snap.doc || {}).total) },
    { t: 'الحالة', h: r => esc(tr(((r.snap.doc || {}).status) === 'rejected' ? 'مرفوض' : 'مفتوح')) }, { t: 'سبب التعديل', h: r => esc(r.note || '') }, { t: '', h: r => `<button type="button" class="btn sm" data-snrd="${r.rev}">${esc(tr('الفرق عن الحالية'))}</button>` }], revs, { search: false }) + '<div id="snrdb"></div>', { ok: null, wide: true });
  $$('[data-snrd]', d).forEach(b => b.onclick = () => { const r = revs.find(x => String(x.rev) === b.dataset.snrd), df = SNP.revDiff(r.snap.lines || [], lines);
    $('#snrdb', d).innerHTML = `<h3>R${r.rev} → R${doc.rev}</h3><p class="small">${esc(tr('الإجمالي'))} ${money((r.snap.doc || {}).total)} → ${money(doc.total)}</p>
      ${df.added.map(l => `<div class="small">+ ${nm(l)} · <span class="num">${+l.qty}</span> × ${moneyN(l.unit_price)}</div>`).join('')}${df.removed.map(l => `<div class="small">− ${nm(l)} · <span class="num">${+l.qty}</span> × ${moneyN(l.unit_price)}</div>`).join('')}
      ${df.changed.map(c => `<div class="small">~ ${nm(c.to)}: <span class="num">${+c.from.qty}</span> × ${moneyN(c.from.unit_price)}${n0(c.from.disc_pct) ? ' −' + c.from.disc_pct + '%' : ''} → <span class="num">${+c.to.qty}</span> × ${moneyN(c.to.unit_price)}${n0(c.to.disc_pct) ? ' −' + c.to.disc_pct + '%' : ''}</div>`).join('')}
      ${!df.added.length && !df.removed.length && !df.changed.length ? `<p class="small muted">${esc(tr('لا فرق في البنود'))}</p>` : ''}`; });
}
// the printed quote: section headings, optional and alternative lines marked (not counted unless chosen)
function snSheetRows(lines, rowFn, cols) {
  let sec = null; const L2 = (ar, en) => `<div>${esc(ar)}</div><div class="iv-en" dir="ltr">${esc(en)}</div>`;
  return lines.map(l => { let h = '';
    if ((l.section || null) !== sec) { sec = l.section || null; if (sec) h += `<tr class="iv-sec"><td colspan="${cols}"><b>${esc(sec)}</b></td></tr>`; }
    h += rowFn(l);
    if (l.opt || l.alt) h += `<tr><td colspan="${cols}" class="small">${l.opt ? L2(l.picked ? 'بند اختياري — مختار' : 'بند اختياري — غير محسوب في الإجمالي', l.picked ? 'Optional item — selected' : 'Optional item — not included in the total')
      : L2((l.picked ? 'بديل مختار' : 'بديل غير محسوب') + ' (' + l.alt + ')', (l.picked ? 'Selected alternative' : 'Alternative, not included') + ' (' + l.alt + ')')}</td></tr>`;
    return h; }).join('');
}

/* ---------- the customer's quote page: sections and choices ---------- */
function snQuotePublicLines(o) {
  const choose = o.status === 'open' && !o.expired && !o.review; let sec = null;
  return `<div class="tw"><table><thead><tr><th>${esc(tr('البند'))}</th><th class="r">${esc(tr('الكمية'))}</th><th class="r">${esc(tr('السعر'))}</th><th class="r">${esc(tr('الخصم'))}</th><th class="r">${esc(tr('المبلغ'))}</th></tr></thead><tbody>${(o.lines || []).map(x => {
    let h = ''; if ((x.section || null) !== sec) { sec = x.section || null; if (sec) h += `<tr><td colspan="5"><b>${esc(sec)}</b></td></tr>`; }
    const pick = x.opt || x.alt ? `<label class="row" style="gap:6px"><input type="${x.alt ? 'radio' : 'checkbox'}" name="qp_${esc(x.alt || x.line)}" data-qpick="${x.line}" style="width:auto" ${x.picked ? 'checked' : ''} ${choose ? '' : 'disabled'}> ${esc(tr(x.alt ? 'بديل' : 'اختياري'))}</label>` : '';
    return h + `<tr${x.picked === false ? ' class="muted"' : ''}><td>${esc(x.item)}${pick}</td><td class="r num">${+x.qty}</td><td class="r">${money(x.price)}</td><td class="r">${n0(x.disc) ? `<span class="num">${+x.disc}%</span>` : '—'}</td><td class="r">${money(x.amount)}</td></tr>`; }).join('')}</tbody></table></div>`
    + (o.review ? `<div class="note">${esc(tr('العرض قيد المراجعة لدى الشركة — تواصل معها'))}</div>` : '') + (o.rev ? `<p class="small muted">${esc(tr('المراجعة'))} R${o.rev}</p>` : '');
}
function snQuotePublicBind(token, again) {
  $$('[data-qpick]').forEach(b => b.onchange = async () => { try { await db.rpc('quote_pick_public', { p_token: token, p_line: +b.dataset.qpick, p_on: b.checked }); } catch (e) { toast(e.message); } again(); });
}

/* ---------- leads: score badge ---------- */
const leadScoreBadge = l => l.score == null ? '' : ` <span class="badge ${l.score >= 60 ? 'ok' : 'info'}" title="${esc((l.score_parts || []).map(p => p.f + (p.v ? ' ' + p.v : '') + ' ' + p.pts).join(' · '))}">${esc(tr('التقييم'))} <span class="num">${l.score}</span></span>`;

/* ---------- the bell ---------- */
async function salesNNotifs(add, safe) {
  if (!S.cid || !S.session) return;
  const me = (S.session.user || {}).id;
  if (can('sales') || snMgr()) {
    const pend = await safe(db.rpc('price_pending', { p_company: S.cid }));
    const n = (pend || []).filter(x => !x.mine).length; if (n) add(n + ' ' + tr('خصومات أو أسعار بانتظار اعتمادك'), '#/priceappr', { hot: 1 });
  }
  if (can('sales')) {
    const lds = await safe(db.get('crm_leads', { company_id: 'eq.' + S.cid, owner_id: 'eq.' + me, stage: 'eq.new', assigned_at: 'gt.' + new Date(Date.now() - 3 * 864e5).toISOString(), select: 'id' })) || [];
    if (lds.length) add(lds.length + ' ' + tr('عملاء محتملون جدد أُسندوا إليك'), '#/crm');
    const um = await safe(db.get('sales_mails', { company_id: 'eq.' + S.cid, party_id: 'is.null', lead_id: 'is.null', ignored: 'eq.false', select: 'id', limit: 100 })) || [];
    if (um.length) add(um.length + ' ' + tr('رسائل في بريد المبيعات لم تُربط بعميل'), '#/salesmail');
  }
  if ((can('sales') || can('stock')) && (!cache.snbo || cache.snbo.cid !== S.cid || Date.now() - cache.snbo.at > 6e5)) {
    const bo = await safe(db.rpc('backorder_list', { p_company: S.cid })); cache.snbo = { cid: S.cid, at: Date.now(), n: (bo || []).filter(b => b.status === 'ready').length };
  }
  if (cache.snbo && cache.snbo.cid === S.cid && cache.snbo.n) add(cache.snbo.n + ' ' + tr('طلبات مؤجلة صارت جاهزة للتسليم'), '#/backorders');
}
