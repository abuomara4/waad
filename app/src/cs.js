'use strict';
/* ===== «خدمة العملاء» (0290, after comparing with Zendesk / Freshdesk / Dynamics 365 Customer Service / Odoo Helpdesk):
   #/tickets          the tickets (SLA targets, teams, routing, macros, merge, parent/child, problems) and #/tickets/<id> one ticket
   #/kb               the knowledge base (internal and public articles) and the company's public help page #/hc/<key>[/<article>]
   #/rma              returns and repairs (parts from stock, replacement, supplier claim, repair invoice)
   #/cscontracts      service contracts and their entitlements (tickets / hours / visits)
   #/complaints       complaints received through an authority (the company's own response periods; Waad states no legal deadline)
   #/csdash           the customer service dashboard (+ poor ratings to follow up)
   #/cssetup          working hours, SLA policies, escalation, teams, categories and fields, root causes, canned replies
   The customer's portal box (portalTicketsBox) suggests public articles, takes replies and shows the rating link. ===== */
const TK_K = { support: 'دعم', repair: 'إصلاح', maintenance: 'صيانة', complaint: 'شكوى', question: 'استفسار' }, TK_P = { low: ['منخفضة', ''], normal: ['عادية', ''], high: ['عالية', 'wait'], urgent: ['عاجلة', 'bad'] };
const TK_S = { new: ['جديدة', 'wait'], open: ['قيد العمل', 'info'], waiting: ['بانتظار العميل', ''], resolved: ['حُلّت', 'ok'], closed: ['مغلقة', ''] };
const tkBadge = s => `<span class="badge ${TK_S[s][1]}">${esc(tr(TK_S[s][0]))}</span>`;
const CS_LANG = { ar: 'العربية', en: 'الإنجليزية', ur: 'الأردية', hi: 'الهندية', tl: 'الفلبينية', bn: 'البنغالية', zh: 'الصينية' };
const CS_MODE = { round_robin: 'بالتناوب', load: 'حسب الحمل (الأقل تذاكر مفتوحة)', manual: 'يدوي (بلا توزيع آلي)' };
const CS_FT = { text: 'نص', number: 'رقم', date: 'تاريخ', select: 'قائمة اختيار', yesno: 'نعم / لا' };
const CS_EV = { created: 'أُنشئت', assigned: 'أُسندت', team: 'نُقلت إلى فريق', status: 'تغيّرت الحالة', priority: 'تغيّرت الأولوية', reopened: 'أُعيد فتحها', escalated: 'صُعّدت',
  auto_closed: 'أُغلقت تلقائيا', merged: 'دمج', linked: 'ربط بتذكرة أم', problem: 'ربط بمشكلة', macro: 'رد جاهز', article: 'ربط مقال', rma: 'إرجاع وإصلاح', time: 'وقت مسجّل', csat: 'أُرسل رابط التقييم' };
const RMA_S = { requested: ['مطلوب', 'wait'], received: ['مستلم', 'info'], in_repair: ['قيد الإصلاح', 'info'], repaired: ['أُصلح', 'ok'], replaced: ['استُبدل', 'ok'], returned: ['أُعيد للعميل', 'ok'], rejected: ['مرفوض', 'bad'], closed: ['مغلق', ''] };
const RMA_K = { repair: 'إصلاح', replace: 'استبدال', refund: 'استرداد', inspect: 'فحص' };
const RMA_NEXT = { requested: ['received', 'rejected'], received: ['in_repair', 'returned', 'rejected'], in_repair: ['repaired', 'rejected'], repaired: ['returned'], replaced: ['returned', 'closed'], returned: ['closed'] };
const RMA_VC = { none: 'لا توجد', draft: 'مسودة', sent: 'أُرسلت للمورد', accepted: 'قبلها المورد', rejected: 'رفضها المورد', credited: 'أُشعرنا دائنا' };
const REG_A = { moc: 'وزارة التجارة', sama: 'البنك المركزي السعودي', cst: 'هيئة الاتصالات والفضاء والتقنية', sfda: 'الهيئة العامة للغذاء والدواء', tga: 'الهيئة العامة للنقل', other: 'جهة أخرى' };
const REG_S = { open: ['مفتوحة', 'wait'], responded: ['رُد عليها', 'info'], closed: ['مغلقة', 'ok'] };
const REG_O = { pending: 'لم تُحسم', accepted: 'لصالح العميل', rejected: 'لصالح المنشأة', settled: 'تسوية', withdrawn: 'سُحبت' };
const CS_DAYS = ['الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت'];
let CS_ME = null, CS_ME_AT = 0, CS_ME_CO = null;
async function csMe() { if (!CS_ME || CS_ME_CO !== S.cid || Date.now() - CS_ME_AT > 60000) { CS_ME = await db.rpc('cs_me', { p_company: S.cid }).catch(() => null); CS_ME_AT = Date.now(); CS_ME_CO = S.cid; } return CS_ME; }
const csDeny = page => { page.innerHTML = `<div class="note">${esc(tr('هذه الصفحة لفريق خدمة العملاء.'))}</div>`; };
const csNm = (o, ar = 'name', en = 'name_en') => o ? escN(o[ar], o[en]) : '—';
const csDur = ms => { const a = Math.abs(ms), m = Math.round(a / 6e4); return m < 60 ? m + ' ' + tr('دقيقة') : m < 2880 ? Math.round(m / 60) + ' ' + tr('ساعة') : Math.round(m / 1440) + ' ' + tr('يوم'); };
const csTime = t => t ? saT(t) : '—';
// the next target of a ticket: the reply while no one has answered, then the resolution; stopped while it waits for the customer
function csSla(t) {
  if (['resolved', 'closed'].includes(t.status)) { const late = t.resolve_due && t.resolved_at > t.resolve_due; return t.resolve_due ? `<span class="badge ${late ? 'bad' : 'ok'}">${esc(tr(late ? 'تجاوزت الهدف' : 'ضمن الهدف'))}</span>` : '—'; }
  if (t.status === 'waiting') return `<span class="badge">${esc(tr('الساعة متوقفة'))}</span>`;
  const [due, what] = !t.first_reply_at && t.response_due ? [t.response_due, 'الرد'] : t.resolve_due ? [t.resolve_due, 'الحل'] : [null, ''];
  if (!due) return '—';
  const left = new Date(due) - Date.now();
  return `<span class="badge ${left < 0 ? 'bad' : left < 36e5 ? 'wait' : ''}" title="${esc(csTime(due))}">${esc(tr(what))} · ${esc(left < 0 ? tr('متأخرة') + ' ' + csDur(left) : tr('خلال') + ' ' + csDur(left))}</span>`;
}
const csLate = t => !['resolved', 'closed', 'waiting'].includes(t.status) && ((!t.first_reply_at && t.response_due && new Date(t.response_due) < new Date()) || (t.resolve_due && new Date(t.resolve_due) < new Date()));
// a category's own fields + its parent's
const csFields = (cats, id) => { const c = cats.find(x => x.id === id); if (!c) return []; const p = cats.find(x => x.id === c.parent_id); return [...(p ? p.fields : []), ...c.fields]; };
function csFieldsHtml(fs, vals = {}) {
  return fs.map(f => { const v = vals[f.key] == null ? '' : vals[f.key], n = 'cf_' + f.key, rq = f.required ? ' required' : '';
    const input = f.type === 'select' ? `<select name="${n}"${rq}><option value="">—</option>${(f.options || []).map(o => opt(o, o, v)).join('')}</select>`
      : f.type === 'yesno' ? `<select name="${n}"${rq}><option value="">—</option>${opt('true', tr('نعم'), String(v))}${opt('false', tr('لا'), String(v))}</select>`
      : inp(n, v, (f.type === 'number' ? 'type="number" step="any"' : f.type === 'date' ? 'type="date"' : 'maxlength="500"') + rq);
    return field(f.label, input); }).join('');
}
// fields kept in a <div> inside a dialog (a <form> cannot sit inside the dialog's own form: the browser drops it)
const csData = el => formData({ elements: el.querySelectorAll('[name]') });
const csCustom = f => { const o = {}; Object.entries(f).forEach(([k, v]) => { if (k.startsWith('cf_') && v !== '') o[k.slice(3)] = v; }); return o; };
const catName = (cats, id) => { const c = cats.find(x => x.id === id); if (!c) return ''; const p = cats.find(x => x.id === c.parent_id); return (p ? (LANG === 'en' && p.name_en || uN(p.name)) + ' › ' : '') + (LANG === 'en' && c.name_en || uN(c.name)); };
const catOpts = (cats, v) => cats.filter(c => !c.parent_id && c.active).map(c => opt(c.id, LANG === 'en' && c.name_en || uN(c.name), v) + cats.filter(s => s.parent_id === c.id && s.active).map(s => opt(s.id, '— ' + (LANG === 'en' && s.name_en || uN(s.name)), v)).join('')).join('');
// what happened, in words: the log kept «staff», «new→open» and the same name twice (0371)
const CS_SRC = { staff: 'من موظف', portal: 'من بوابة العميل', email: 'بالبريد', mail: 'بالبريد', chat: 'من محادثة الموقع', api: 'من نظام مربوط' };
function csEvTxt(e, b) {
  const st = k => TK_S[k] ? tr(TK_S[k][0]) : TK_P[k] ? tr(TK_P[k][0]) : k;
  if (e.kind === 'assigned') return e.target_emp || e.detail ? ` — <span data-nt>${esc((b.em[e.target_emp] || {}).name || e.detail || '')}</span>` : ` — ${esc(tr('بلا مسؤول'))}`;
  const d = e.kind === 'created' ? (CS_SRC[e.detail] ? tr(CS_SRC[e.detail]) : '') : e.kind === 'csat' ? '' : ['status', 'reopened', 'priority'].includes(e.kind) && /→/.test(e.detail || '') ? e.detail.split('→').map(st).join(LANG === 'en' ? ' → ' : ' ← ') : e.detail || '';
  return (d ? ` — <span data-nt>${esc(d)}</span>` : '') + (e.target_emp ? ` · ${csNm(b.em[e.target_emp])}` : '');
}
// the service team first, then everybody else (0371: 500 names with the team lost among them)
const pplOpts = (ppl, v) => { const f = l => l.map(e => opt(e.id, LANG === 'en' && e.name_en || uN(e.name), v)).join(''), t = ppl.filter(e => e.cs), r = ppl.filter(e => !e.cs);
  return !t.length || !r.length ? f(ppl) : `<optgroup label="${esc(tr('فريق خدمة العملاء'))}">${f(t)}</optgroup><optgroup label="${esc(tr('بقية الموظفين'))}">${f(r)}</optgroup>`; };
// 0371: customers, items and suppliers by name for an agent without the sales, purchasing or stock permission (cs_pick)
async function csPick() { if (!cache.csPick) { const r = await db.rpc('cs_pick', { p_company: S.cid }).catch(() => null); if (!r) return { customers: [], items: [], suppliers: [] }; cache.csPick = r; } return cache.csPick; }
const csCust = l => { const n = {}; l.forEach(p => n[p.name] = (n[p.name] || 0) + 1); return l.filter(p => p.name !== 'عميل نقدي').map(p => Object.assign({}, p, { name: n[p.name] > 1 && p.tail ? p.name + ' · …' + p.tail : p.name })); };
async function csBase() {
  // the team's lists go out with «who am I» (speed review 2026-12-19: they waited for it); only the customers depend on it
  const meP = csMe(), [me, ppl, teams, cats, ps] = await Promise.all([meP, db.rpc('cs_people', { p_company: S.cid }).catch(() => []), db.get('cs_teams', { company_id: 'eq.' + S.cid, order: 'sort,name' }).catch(() => []),
    db.get('cs_categories', { company_id: 'eq.' + S.cid, order: 'sort,name' }).catch(() => []),
    meP.then(me => !me ? [] : me.admin ? db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.customer', select: 'id,name,phone,email', order: 'name' }).catch(() => []) : db.rpc('cs_ticket_parties', { p_company: S.cid }).catch(() => []))]);
  if (!me) return null;
  const pm = {}, pk = me.admin ? null : await csPick(); if (pk) pk.customers.forEach(p => pm[p.id] = { id: p.id, name: p.name }); (ps || []).forEach(p => pm[p.id] = p); const em = {}; (ppl || []).forEach(e => em[e.id] = e); const tmm = {}; teams.forEach(t => tmm[t.id] = t);
  return { me, ppl: ppl || [], em, teams, tmm, cats, ps: pk ? csCust(pk.customers) : ps || [], pm };
}

/* ---------- the tickets ---------- */
VIEWS['#/tickets'] = async (page, arg, q) => {
  if (arg) return csTicketPage(page, arg);
  const st = (q && q.get('s')) || 'active', tf = (q && q.get('tm')) || '', cq = (q && q.get('q')) || '', co = +((q && q.get('o')) || 0);
  // due escalations and auto-closing for this company first, then the list; alongside the team's lists (one round fewer)
  const [b, rows] = await Promise.all([csBase(), db.rpc('cs_run', { p_company: S.cid }).catch(() => null)
    // 0310: searched and paged by the database (no 1,000-ticket ceiling); the demo keeps the plain read
    .then(() => st === 'problems' ? [] : db.rpc('tickets_page', { p_company: S.cid, p_tab: st, p_team: tf || null, p_q: cq || null, p_off: co, p_lim: 50 }).then(r => { if (!r || !r.rows) throw new Error('demo'); return r; })
      .catch(() => db.get('service_tickets', Object.assign({ company_id: 'eq.' + S.cid, merged_into: 'is.null', order: 'created_at.desc' }, tf ? { team_id: 'eq.' + tf } : {})).catch(e => ({ err: e }))))]);
  if (!b) return csDeny(page);
  if (st === 'problems') return csProblems(page, b);
  if (rows.err) throw rows.err;
  const paged = !Array.isArray(rows), all = paged ? rows.rows : rows;
  const ls = paged ? all : all.filter(t => st === 'all' || (st === 'active' ? !['resolved', 'closed'].includes(t.status) : st === 'mine' ? t.assigned_to && t.assigned_to === b.me.emp && !['resolved', 'closed'].includes(t.status)
    : st === 'late' ? csLate(t) : st === 'resolved' ? ['resolved', 'closed'].includes(t.status) : t.status === st));
  const pg = paged ? rows : { total: ls.length, off: 0, lim: ls.length || 1 };
  const TABS = [['active', 'المفتوحة'], ['mine', 'المسندة إليّ'], ['late', 'المتأخرة'], ['waiting', 'بانتظار العميل'], ['resolved', 'حُلّت'], ['all', 'الكل'], ['problems', 'المشكلات']];
  const late = paged ? n0(rows.late) : all.filter(csLate).length;
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('تذاكر الدعم والصيانة'))}</h1><div class="muted">${esc(tr('طلبات العملاء من الموظفين والبوابة والبريد ودردشة الموقع، بأهداف رد وحل وتوزيع آلي على الفرق.'))}</div></div><button class="btn pri" id="tkn">+ ${esc(tr('تذكرة'))}</button></div>
    ${late ? `<div class="card" style="padding:8px 12px;margin:8px 0;border-color:var(--bad,#c0392b)"><a href="#/tickets?s=late">${late} ${esc(tr('تذاكر تجاوزت هدف الرد أو الحل'))}</a></div>` : ''}
    <div class="row" style="gap:8px;flex-wrap:wrap;align-items:center"><nav class="tabs" style="flex-wrap:wrap">${TABS.map(([k, t]) => `<a href="#/tickets?s=${k}${tf ? '&tm=' + tf : ''}" class="${st === k ? 'on' : ''}">${esc(tr(t))}</a>`).join('')}</nav>
      ${b.teams.length ? `<select id="tktm" style="width:auto" aria-label="${esc(tr('الفريق'))}"><option value="">${esc(tr('كل الفرق'))}</option>${b.teams.map(t => opt(t.id, LANG === 'en' && t.name_en || uN(t.name), tf)).join('')}</select>` : ''}</div>
    <div style="margin-top:8px">${pgBar(pg, { q: cq, ph: 'بحث بالرقم أو الموضوع أو العميل أو الرقم التسلسلي' })}</div>
    ${tbl([{ t: 'الرقم', h: t => `<span class="num">${esc(t.no)}</span>${typeof tkSrcBadge === 'function' ? tkSrcBadge(t) : ''}${t.reopen_count ? ` <span class="badge wait">${esc(tr('أُعيد فتحها'))}</span>` : ''}${t.escalation_level ? ` <span class="badge bad">${esc(tr('مصعّدة'))}</span>` : ''}` },
      { t: 'الموضوع', h: t => `<span data-nt>${esc(t.subject)}</span><div class="small muted">${esc(tr(TK_K[t.kind]))}${t.category_id ? ' · ' + esc(catName(b.cats, t.category_id)) : ''}</div>` },
      { t: 'العميل', h: t => `<span data-nt>${esc((b.pm[t.party_id] || {}).name || t.contact || '—')}</span>` },
      { t: 'الفريق والمسؤول', h: t => `${t.team_id ? csNm(b.tmm[t.team_id]) + '<br>' : ''}<span class="small">${csNm(b.em[t.assigned_to])}</span>` },
      { t: 'الأولوية', h: t => `<span class="badge ${TK_P[t.priority][1]}">${esc(tr(TK_P[t.priority][0]))}</span>` }, { t: 'مستوى الخدمة', h: csSla }, { t: 'الحالة', h: t => tkBadge(t.status) }], ls, { empty: 'لا توجد تذاكر', onRow: true, cards: true })}`;
  if (typeof tkExtras === 'function' && b.me.admin) tkExtras(page, []);   // the support mailbox and website chat buttons (extras5.js)
  if ($('#tktm', page)) $('#tktm', page).onchange = e => location.hash = '#/tickets?s=' + st + (e.target.value ? '&tm=' + e.target.value : '');
  pgBind(page, '#/tickets', { s: st, tm: tf, q: cq, o: co });
  $('#tkn', page).onclick = () => csNewTicket(b);
  bindRows(page, ls, t => location.hash = '#/tickets/' + t.id);
};
async function csNewTicket(b) {
  const [items0, brs] = await Promise.all([db.get('items', { company_id: 'eq.' + S.cid, select: 'id,code,name,warranty_months', order: 'code' }).catch(() => []), db.get('branches', { company_id: 'eq.' + S.cid, select: 'id,name', order: 'name' }).catch(() => [])]);
  const items = items0.length ? items0 : (await csPick()).items;
  const d = modal(tr('تذكرة جديدة'), `<div class="fg" id="tkf">${field('العميل', `<select name="p" id="tkp"><option value="">—</option>${b.ps.filter(p => p.name !== 'عميل نقدي').map(p => opt(p.id, uN(p.name))).join('')}</select>`)}${field('جهة التواصل', inp('c', ''))}
      ${field('الموضوع', inp('s', '', 'required maxlength="200"'), 'wide')}${field('التفاصيل', '<textarea name="d" rows="3" maxlength="5000"></textarea>', 'wide')}
      ${field('الفئة', `<select name="cat" id="tkc"><option value="">—</option>${catOpts(b.cats)}</select>`)}
      ${field('النوع', `<select name="k">${Object.entries(TK_K).map(([k, t]) => opt(k, tr(t))).join('')}</select>`)}${field('الأولوية', `<select name="pr">${Object.entries(TK_P).map(([k, [t]]) => opt(k, tr(t), 'normal')).join('')}</select>`)}
      ${field('لغة العميل', `<select name="lg">${Object.entries(CS_LANG).map(([k, t]) => opt(k, tr(t), 'ar')).join('')}</select>`)}
      <div class="wide fg" id="tkcf"></div>
      ${field('الفريق', `<select name="tm"><option value="">${esc(tr('توزيع آلي'))}</option>${b.teams.filter(t => t.active).map(t => opt(t.id, LANG === 'en' && t.name_en || uN(t.name))).join('')}</select>`)}
      ${field('المسؤول', `<select name="a"><option value="">${esc(tr('توزيع آلي'))}</option>${pplOpts(b.ppl)}</select>`)}
      ${brs.length ? field('الفرع', `<select name="br"><option value="">—</option>${brs.map(x => opt(x.id, uN(x.name))).join('')}</select>`) : ''}
      ${field('الصنف', `<select name="i"><option value="">—</option>${items.map(i => opt(i.id, i.code + ' · ' + uN(i.name) + (i.warranty_months ? ` (${tr('ضمان')} ${arCount(i.warranty_months, 'شهر')})` : ''))).join('')}</select>`)}
      ${b.me.admin ? field('الفاتورة', '<select name="inv" id="tki"><option value="">—</option></select>') : ''}${field('الرقم التسلسلي', inp('sn', '', 'dir="ltr"'))}</div>`,
    { wide: true, onOk: async f => { const id = await db.rpc('ticket_save', { p_company: S.cid, p_id: null, p_doc: { party: f.p || null, contact: f.c, kind: f.k, priority: f.pr, subject: f.s, description: f.d,
      item: f.i || null, invoice: f.inv || null, serial: f.sn, assigned: f.a || null, team: f.tm || null, category: f.cat || null, language: f.lg, branch: f.br || null, custom: csCustom(f) } });
      toast(tr('تم الحفظ')); location.hash = '#/tickets/' + id; } });
  $('#tkc', d).onchange = e => { $('#tkcf', d).innerHTML = csFieldsHtml(csFields(b.cats, e.target.value)); };
  if ($('#tki', d)) $('#tkp', d).onchange = async e => { const inv = e.target.value ? await db.get('sales_invoices', { company_id: 'eq.' + S.cid, party_id: 'eq.' + e.target.value, status: 'eq.posted', order: 'date.desc', limit: 50, select: 'id,no,date' }).catch(() => []) : [];
    $('#tki', d).innerHTML = '<option value="">—</option>' + inv.map(i => opt(i.id, i.no + ' · ' + i.date)).join(''); };
}

// one ticket
async function csTicketPage(page, id) {
  const b = await csBase(); if (!b) return csDeny(page);
  const [t] = await db.get('service_tickets', { id: 'eq.' + id }).catch(() => []);
  if (!t) { page.innerHTML = `<div class="err">${esc(tr('التذكرة غير موجودة'))}</div>`; return; }
  const [notes, evs, links, arts, rmas, kids, macros, rcs, probs, cst, cl, mrg] = await Promise.all([
    db.get('ticket_notes', { ticket_id: 'eq.' + id, order: 'created_at' }).catch(() => []), db.get('cs_ticket_events', { ticket_id: 'eq.' + id, order: 'at.desc', limit: 60 }).catch(() => []),
    db.get('cs_ticket_articles', { ticket_id: 'eq.' + id }).catch(() => []), db.get('cs_kb_articles', { company_id: 'eq.' + S.cid, status: 'eq.published', select: 'id,title,title_en,audience' }).catch(() => []),
    db.get('cs_rma', { ticket_id: 'eq.' + id, order: 'created_at' }).catch(() => []), db.get('service_tickets', { parent_id: 'eq.' + id, select: 'id,no,subject,status' }).catch(() => []),
    db.get('cs_macros', { company_id: 'eq.' + S.cid, active: 'is.true', order: 'name' }).catch(() => []), db.get('cs_root_causes', { company_id: 'eq.' + S.cid, active: 'is.true', order: 'name' }).catch(() => []),
    db.get('cs_problems', { company_id: 'eq.' + S.cid, status: 'neq.resolved', select: 'id,no,title' }).catch(() => []), db.get('cs_settings', { company_id: 'eq.' + S.cid }).catch(() => []),
    t.contract_id ? db.rpc('cs_contract_left', { p_contract: t.contract_id }).catch(() => null) : null,
    db.get('service_tickets', { merged_into: 'eq.' + id, select: 'no' }).catch(() => [])]);
  const set = cst[0] || {}, am = {}; arts.forEach(a => am[a.id] = a);
  const party = b.pm[t.party_id], macs = macros.filter(m => !m.team_id || m.team_id === t.team_id), open = !['resolved', 'closed'].includes(t.status);
  const ent = (k, label) => cl && cl[k].total != null ? `<div class="small">${esc(tr(label))}: <b class="num ${cl[k].left <= 0 ? 'bad' : ''}">${cl[k].left}</b> / <span class="num">${cl[k].total}</span></div>` : '';
  page.innerHTML = `<div class="head"><div><div class="small"><a href="#/tickets">← ${esc(tr('تذاكر الدعم والصيانة'))}</a></div><h1><span class="num">${esc(t.no)}</span> · <span data-nt>${esc(t.subject)}</span></h1>
      <div class="muted small">${tkBadge(t.status)} <span class="badge ${TK_P[t.priority][1]}">${esc(tr(TK_P[t.priority][0]))}</span> ${csSla(t)} · ${esc(tr(TK_K[t.kind]))} · <span data-nt>${esc((party || {}).name || t.contact || '')}</span> · ${esc(csTime(t.created_at))}${typeof tkSrcBadge === 'function' ? tkSrcBadge(t) : ''}</div></div></div>
    ${t.merged_into ? `<div class="note">${esc(tr('هذه التذكرة مدموجة في تذكرة أخرى'))} <a href="#/tickets/${t.merged_into}">${esc(tr('فتح'))}</a></div>` : ''}
    <div class="row" style="align-items:flex-start;gap:14px;flex-wrap:wrap">
    <div style="flex:2 1 420px;min-width:0">
      <div class="card">${t.description ? `<p style="white-space:pre-wrap" data-nt>${esc(t.description)}</p>` : ''}${t.serial ? `<p class="small">${esc(tr('الرقم التسلسلي'))}: <span class="num">${esc(t.serial)}</span></p>` : ''}
        ${Object.keys(t.custom || {}).length ? `<p class="small">${csFields(b.cats, t.category_id).filter(f => t.custom[f.key] != null).map(f => `${esc(uN(f.label))}: <b>${esc(f.type === 'yesno' ? tr(t.custom[f.key] === 'true' ? 'نعم' : 'لا') : t.custom[f.key])}</b>`).join(' · ')}</p>` : ''}
        ${mrg.length ? `<p class="small muted">${esc(tr('دُمجت فيها'))}: ${mrg.map(m => `<span class="num">${esc(m.no)}</span>`).join('، ')}</p>` : ''}
        <h3>${esc(tr('المحادثة'))}</h3>${notes.map(n => `<div class="card" style="padding:8px 10px;margin:6px 0;${n.side === 'internal' ? 'background:var(--line)' : ''}"><div class="small muted">${esc(tr(n.side === 'internal' ? 'ملاحظة داخلية' : n.side === 'customer' ? 'العميل' : 'رد للعميل'))} · ${esc(csTime(n.created_at))}</div><div style="white-space:pre-wrap" data-xm="ticket:${n.id}"${n.by_user === S.session.user.id ? ' data-mine' : ''}>${esc(uT(n.body))}</div></div>`).join('') || `<p class="muted small">${esc(tr('لا توجد ردود بعد'))}</p>`}
        ${t.merged_into ? '' : `<form id="tkr" class="fg" novalidate>${macs.length ? field('رد جاهز', `<select id="tkm"><option value="">—</option>${macs.map(m => opt(m.id, uN(m.name))).join('')}</select>`, 'wide') : ''}
          ${field('ردّ أو ملاحظة', '<textarea name="n" id="tkn2" rows="4" maxlength="5000"></textarea>', 'wide')}<label class="row small" style="gap:6px"><input type="checkbox" name="int" id="tkint" style="width:auto"> ${esc(tr('ملاحظة داخلية (لا يراها العميل)'))}</label></form>
          <div class="row" style="gap:8px;flex-wrap:wrap"><button class="btn pri" id="tksend">${esc(tr('إرسال'))}</button>${t.from_email && typeof tkMailto === 'function' ? `<a class="btn" href="${esc(tkMailto(t))}">📧 ${esc(tr('الرد بالبريد'))}</a>` : ''}
            ${party && party.phone ? waBtn(party.phone, tr('بخصوص طلبكم') + ' ' + t.no + ': ', tr('واتساب'), 'btn wa') : ''}</div>
          <div class="small muted" id="tkmh"></div>`}
      </div>
      <div class="card"><h3>${esc(tr('قاعدة المعرفة'))}</h3>${links.map(l => am[l.article_id] ? `<div class="row small" style="justify-content:space-between"><span>📄 ${escN(am[l.article_id].title, am[l.article_id].title_en)}</span><button type="button" class="btn sm" data-unl="${l.article_id}">${esc(tr('إلغاء الربط'))}</button></div>` : '').join('')}
        <div class="row" style="gap:6px;margin-top:6px"><input type="search" id="kbq" placeholder="${esc(tr('ابحث في المقالات'))}" aria-label="${esc(tr('ابحث في المقالات'))}" value="${esc(t.subject)}"><button type="button" class="btn sm" id="kbs">${esc(tr('بحث'))}</button></div><div id="kbr"></div></div>
      <div class="card"><h3>${esc(tr('السجل'))}</h3>${evs.map(e => `<div class="small" style="border-bottom:1px solid var(--line);padding:4px 0"><span class="muted num">${esc(csTime(e.at))}</span> · ${esc(tr(CS_EV[e.kind] || e.kind))}${csEvTxt(e, b)}</div>`).join('')}</div>
    </div>
    <div style="flex:1 1 280px;min-width:0">
      <div class="card"><form id="tkf2" class="fg" novalidate>
        ${field('الحالة', `<select name="st">${Object.entries(TK_S).map(([k, [x]]) => opt(k, tr(x), t.status)).join('')}</select>`)}${field('الأولوية', `<select name="pr">${Object.entries(TK_P).map(([k, [x]]) => opt(k, tr(x), t.priority)).join('')}</select>`)}
        ${field('النوع', `<select name="k">${Object.entries(TK_K).map(([k, x]) => opt(k, tr(x), t.kind)).join('')}</select>`)}${field('الفئة', `<select name="cat" id="tkc2"><option value="">—</option>${catOpts(b.cats, t.category_id)}</select>`)}
        <div class="wide fg" id="tkcf2">${csFieldsHtml(csFields(b.cats, t.category_id), t.custom || {})}</div>
        ${field('الفريق', `<select name="tm">${none(t.team_id)}${b.teams.map(x => opt(x.id, LANG === 'en' && x.name_en || uN(x.name), t.team_id)).join('')}</select>`)}
        ${field('المسؤول', `<select name="a"><option value="">—</option>${pplOpts(b.ppl, t.assigned_to)}</select>`)}
        ${field('لغة العميل', `<select name="lg">${Object.entries(CS_LANG).map(([k, x]) => opt(k, tr(x), t.language)).join('')}</select>`)}
        ${rcs.length ? field('السبب الجذري', `<select name="rc">${none(t.root_cause_id)}${rcs.map(r => opt(r.id, LANG === 'en' && r.name_en || uN(r.name), t.root_cause_id)).join('')}</select>`) : ''}
        ${field('الحل', `<textarea name="res" rows="2" maxlength="3000">${esc(t.resolution || '')}</textarea>`, 'wide')}</form>
        <button class="btn pri" id="tksave" ${t.merged_into ? 'disabled' : ''}>${esc(tr('حفظ'))}</button></div>
      <div class="card small"><h3>${esc(tr('مستوى الخدمة'))}</h3>
        <div>${esc(tr('هدف الرد'))}: <span class="num">${esc(csTime(t.response_due))}</span>${t.first_reply_at ? ` · ${esc(tr('رُد'))} <span class="num">${esc(csTime(t.first_reply_at))}</span>` : ''}</div>
        <div>${esc(tr('هدف الحل'))}: <span class="num">${esc(csTime(t.resolve_due))}</span>${t.paused_secs > 0 ? ` · ${esc(tr('توقف'))} ${esc(csDur(t.paused_secs * 1000))}` : ''}</div>
        ${t.reopen_count ? `<div>${esc(tr('مرات إعادة الفتح'))}: <b class="num">${t.reopen_count}</b></div>` : ''}${t.escalation_level ? `<div>${esc(tr('مستوى التصعيد'))}: <b class="num">${t.escalation_level}</b></div>` : ''}
        <div>${esc(tr('الوقت المسجّل'))}: <b class="num">${n0(t.time_spent_h)}</b> ${esc(tr('ساعة'))}</div>
        ${t.warranty_until ? `<div>${esc(tr('الضمان'))}: ${t.warranty_until >= today() ? `<span class="badge ok">${esc(tr('في الضمان'))}</span>` : `<span class="badge">${esc(tr('انتهى'))} ${fdate(t.warranty_until)}</span>`}</div>` : ''}
        ${cl ? `<h3>${esc(tr('عقد الخدمة'))} <span class="num">${esc(cl.no)}</span></h3><div data-nt>${esc(cl.name)}</div>${cl.live ? '' : `<span class="badge bad">${esc(tr('العقد غير ساري'))}</span>`}${ent('tickets', 'التذاكر المتبقية')}${ent('hours', 'الساعات المتبقية')}${ent('visits', 'الزيارات المتبقية')}` : ''}</div>
      <div id="tkcapa"></div><div class="card"><h3>${esc(tr('إجراءات'))}</h3><div class="row" style="gap:6px;flex-wrap:wrap">
        <button type="button" class="btn sm" id="tktime">⏱ ${esc(tr('تسجيل وقت'))}</button><button type="button" class="btn sm" id="tkmerge">${esc(tr('دمج في تذكرة'))}</button>
        <button type="button" class="btn sm" id="tklink">${esc(tr('تذكرة أم'))}</button><button type="button" class="btn sm" id="tkprob">${esc(tr('ربط بمشكلة'))}</button>
        <button type="button" class="btn sm" id="tkrma">${esc(tr('أمر إرجاع وإصلاح'))}</button>${b.me.admin ? `<a class="btn sm" href="#/fieldjobs">${esc(tr('زيارة ميدانية'))}</a><button type="button" class="btn sm" id="tkcsat">${esc(tr('رابط التقييم'))}</button>` : ''}</div>
        ${t.parent_id ? `<p class="small">${esc(tr('التذكرة الأم'))}: <a href="#/tickets/${t.parent_id}">${esc(tr('فتح'))}</a></p>` : ''}
        ${kids.length ? `<p class="small">${esc(tr('التذاكر الفرعية'))}: ${kids.map(k => `<a href="#/tickets/${k.id}" class="num">${esc(k.no)}</a> ${tkBadge(k.status)}`).join(' ')}</p>` : ''}
        ${t.problem_id ? `<p class="small">${esc(tr('مرتبطة بمشكلة'))}: <span class="num">${esc((probs.find(p => p.id === t.problem_id) || {}).no || '')}</span></p>` : ''}
        ${rmas.map(r => `<p class="small"><a href="#/rma?id=${r.id}" class="num">${esc(r.no)}</a> <span class="badge ${RMA_S[r.status][1]}">${esc(tr(RMA_S[r.status][0]))}</span></p>`).join('')}</div>
    </div></div>`;
  const vars = { customer: (party || {}).name || t.contact || '', ticket: t.no, subject: t.subject, company: (S.company || {}).name || '', agent: ((b.em[b.me.emp] || {}).name) || '' };
  if (typeof capaTicket === 'function') capaTicket($('#tkcapa', page), t);   // 0307
  if ($('#tkm', page)) $('#tkm', page).onchange = e => { const m = macs.find(x => x.id === e.target.value); if (!m) { $('#tkmh', page).textContent = ''; return; }
    $('#tkn2', page).value = Object.entries(vars).reduce((s, [k, v]) => s.split('{' + k + '}').join(v), m.body); $('#tkint', page).checked = m.internal;
    $('#tkmh', page).textContent = [m.set_status && tr('الحالة بعد الإرسال') + ': ' + tr(TK_S[m.set_status][0]), m.set_priority && tr('الأولوية') + ': ' + tr(TK_P[m.set_priority][0])].filter(Boolean).join(' · '); };
  if ($('#tksend', page)) $('#tksend', page).onclick = () => busy($('#tksend', page), async () => { const body = $('#tkn2', page).value.trim(), mid = $('#tkm', page) && $('#tkm', page).value; if (!body) return toast(tr('اكتب الرد'));
    try { if (mid) await db.rpc('cs_macro_apply', { p_ticket: id, p_macro: mid, p_body: body }); else await db.rpc('ticket_note', { p_id: id, p_body: body, p_internal: $('#tkint', page).checked }); toast(tr('أُرسل')); route(); } catch (e) { toast(e.message); } });
  $('#tkc2', page).onchange = e => { $('#tkcf2', page).innerHTML = csFieldsHtml(csFields(b.cats, e.target.value), t.custom || {}); };
  $('#tksave', page).onclick = () => busy($('#tksave', page), async () => { const f = formData($('#tkf2', page));
    try { await db.rpc('ticket_save', { p_company: S.cid, p_id: id, p_doc: Object.assign({ status: f.st, priority: f.pr, kind: f.k, category: f.cat || '', team: f.tm || '', assigned: f.a || '', language: f.lg, resolution: f.res || '', custom: csCustom(f) }, 'rc' in f ? { root_cause: f.rc || '' } : {}) });
      toast(tr('تم الحفظ')); route(); } catch (e) { toast(e.message); } });
  const kbDraw = async () => { const r = await db.rpc('cs_kb_search', { p_company: S.cid, p_q: $('#kbq', page).value }).catch(() => []);
    $('#kbr', page).innerHTML = r.slice(0, 6).map(a => `<div class="small" style="border-bottom:1px solid var(--line);padding:4px 0"><b>${escN(a.title, a.title_en)}</b> ${a.audience === 'public' ? `<span class="badge info">${esc(tr('عام'))}</span>` : `<span class="badge">${esc(tr('داخلي'))}</span>`}
      <div class="muted" data-nt>${esc(LANG === 'en' && a.snippet_en || a.snippet)}</div><button type="button" class="btn sm" data-lk="${a.id}">${esc(tr('ربط بالتذكرة'))}</button>${a.audience === 'public' && set.help_on && set.help_key ? ` <button type="button" class="btn sm" data-ins="${a.id}">${esc(tr('إدراج الرابط في الرد'))}</button>` : ''}</div>`).join('') || `<p class="muted small">${esc(tr('لا نتائج'))}</p>`;
    $$('[data-lk]', page).forEach(x => x.onclick = async () => { await db.rpc('cs_kb_link', { p_ticket: id, p_article: x.dataset.lk, p_on: true }); route(); });
    $$('[data-ins]', page).forEach(x => x.onclick = () => { const a = r.find(z => z.id === x.dataset.ins), ta = $('#tkn2', page); if (!ta) return; ta.value += (ta.value ? '\n' : '') + (LANG === 'en' && a.title_en || a.title) + ': ' + csHelpUrl(set.help_key, a.id); ta.focus(); }); };   // nt-ok: goes into the reply being written
  $('#kbs', page).onclick = kbDraw;
  $$('[data-unl]', page).forEach(x => x.onclick = async () => { await db.rpc('cs_kb_link', { p_ticket: id, p_article: x.dataset.unl, p_on: false }); route(); });
  const others = async () => (await db.get('service_tickets', { company_id: 'eq.' + S.cid, merged_into: 'is.null', id: 'neq.' + id, status: 'neq.closed', order: 'created_at.desc', limit: 300, select: 'id,no,subject,party_id' }).catch(() => []));
  $('#tktime', page).onclick = () => modal(tr('تسجيل وقت'), `<div class="fg">${field('الساعات', inp('h', '', 'type="number" min="0.25" max="24" step="0.25" required'))}${field('ملاحظة', inp('n', '', 'maxlength="200"'))}</div>
      ${cl ? `<p class="small muted">${esc(tr('تُخصم من ساعات عقد الخدمة'))}</p>` : ''}`, { onOk: async f => { await db.rpc('cs_ticket_time', { p_ticket: id, p_hours: +f.h, p_note: f.n }); route(); } });
  $('#tkmerge', page).onclick = async () => { const os = (await others()).filter(o => !t.party_id || !o.party_id || o.party_id === t.party_id);
    modal(tr('دمج في تذكرة'), `<p class="small">${esc(tr('تنتقل رسائل هذه التذكرة إلى التذكرة الرئيسية وتُغلق هذه وتشير إليها.'))}</p>${field('التذكرة الرئيسية', `<select name="d" required><option value="">—</option>${os.map(o => opt(o.id, o.no + ' · ' + uT(o.subject))).join('')}</select>`)}`,
      { ok: 'دمج', onOk: async f => { await db.rpc('cs_ticket_merge', { p_src: id, p_dst: f.d }); location.hash = '#/tickets/' + f.d; } }); };
  $('#tklink', page).onclick = async () => { const os = await others();
    modal(tr('تذكرة أم'), `<p class="small">${esc(tr('حل التذكرة الأم يحل تذاكرها الفرعية المفتوحة.'))}</p>${field('التذكرة الأم', `<select name="p">${none(t.parent_id, tr('بلا (إلغاء الربط)'))}${os.map(o => opt(o.id, o.no + ' · ' + uT(o.subject), t.parent_id)).join('')}</select>`)}`,
      { onOk: async f => { await db.rpc('cs_ticket_link', { p_child: id, p_parent: f.p || null }); route(); } }); };
  $('#tkprob', page).onclick = () => modal(tr('ربط بمشكلة'), `${field('المشكلة', `<select name="p">${none(t.problem_id, tr('بلا (إلغاء الربط)'))}${probs.map(p => opt(p.id, p.no + ' · ' + uT(p.title), t.problem_id)).join('')}</select>`)}<p class="small muted"><a href="#/tickets?s=problems">${esc(tr('المشكلات'))}</a></p>`,
    { onOk: async f => { await db.rpc('cs_ticket_problem', { p_ticket: id, p_problem: f.p || null }); route(); } });
  $('#tkrma', page).onclick = () => rmaForm({ ticket: t, b });
  if ($('#tkcsat', page)) $('#tkcsat', page).onclick = async () => { const tk = await db.rpc('csat_link', { p_company: S.cid, p_kind: 'ticket', p_ref: id, p_label: t.no + ' · ' + t.subject, p_party: t.party_id || null }); const url = csatUrl(tk);
    modal(tr('رابط التقييم'), `<input readonly value="${esc(url)}" dir="ltr">${party && party.phone ? `<p>${waBtn(party.phone, tr('يسعدنا تقييمكم لخدمتنا في أقل من دقيقة:') + '\n' + url, tr('إرسال واتساب'), 'btn wa')}</p>` : ''}`, { ok: 'إغلاق' }); };
}

// problems: recurring issues behind several tickets
async function csProblems(page, b) {
  const [ps, rcs, tks] = await Promise.all([db.get('cs_problems', { company_id: 'eq.' + S.cid, order: 'created_at.desc' }), db.get('cs_root_causes', { company_id: 'eq.' + S.cid, order: 'name' }).catch(() => []),
    db.get('service_tickets', { company_id: 'eq.' + S.cid, problem_id: 'not.is.null', select: 'id,problem_id,status' }).catch(() => [])]);
  const PS = { open: ['قيد التحليل', 'wait'], known_error: ['خطأ معروف وله حل مؤقت', 'info'], resolved: ['حُلّت', 'ok'] };
  const cnt = p => tks.filter(x => x.problem_id === p.id), rcm = {}; rcs.forEach(r => rcm[r.id] = r);
  page.innerHTML = `<div class="head"><div><div class="small"><a href="#/tickets">← ${esc(tr('تذاكر الدعم والصيانة'))}</a></div><h1>${esc(tr('المشكلات'))}</h1><div class="muted">${esc(tr('سبب واحد وراء عدة تذاكر: حلّه مرة وتُحل تذاكره المفتوحة معه.'))}</div></div><button class="btn pri" id="prn">+ ${esc(tr('مشكلة'))}</button></div>
    ${tbl([{ t: 'الرقم', h: p => `<span class="num">${esc(p.no)}</span>` }, { t: 'المشكلة', h: p => `<span data-nt>${esc(p.title)}</span>${p.workaround ? `<div class="small muted" data-nt>${esc(tr('حل مؤقت'))}: ${esc(p.workaround)}</div>` : ''}` },
      { t: 'السبب الجذري', h: p => csNm(rcm[p.root_cause_id]) }, { t: 'التذاكر المفتوحة', r: 1, h: p => `${cnt(p).filter(x => !['resolved', 'closed'].includes(x.status)).length} / ${cnt(p).length}` },
      { t: 'الحالة', h: p => `<span class="badge ${PS[p.status][1]}">${esc(tr(PS[p.status][0]))}</span>` }], ps, { empty: 'لا توجد مشكلات', onRow: true, cards: true })}`;
  const form = p => { const d = modal(p ? p.no : tr('مشكلة جديدة'), `<div class="fg">${field('العنوان', inp('title', p && p.title, 'required maxlength="200"'), 'wide')}${field('الوصف', `<textarea name="description" rows="3" maxlength="5000">${esc(p && p.description || '')}</textarea>`, 'wide')}
      ${field('الحالة', `<select name="status">${opt('open', tr(PS.open[0]), p && p.status)}${opt('known_error', tr(PS.known_error[0]), p && p.status)}</select>`)}${field('السبب الجذري', `<select name="root_cause">${none(p && p.root_cause_id)}${rcs.map(r => opt(r.id, uN(r.name), p && p.root_cause_id)).join('')}</select>`)}
      ${field('المسؤول', `<select name="owner"><option value="">—</option>${pplOpts(b.ppl, p && p.owner_emp)}</select>`)}${field('الحل المؤقت', `<textarea name="workaround" rows="2" maxlength="3000">${esc(p && p.workaround || '')}</textarea>`, 'wide')}</div>
      ${p ? `<button type="button" class="btn" id="prr">${esc(tr('حل المشكلة'))}</button>` : ''}`,
      { onOk: async f => { await db.rpc('cs_problem_save', { p_company: S.cid, p_id: p ? p.id : null, p_doc: f }); route(); } });
    if ($('#prr', d)) $('#prr', d).onclick = () => modal(tr('حل المشكلة'), `${field('الحل', '<textarea name="r" rows="3" required></textarea>')}<label class="row small" style="gap:6px"><input type="checkbox" name="c" checked style="width:auto"> ${esc(tr('حل تذاكرها المفتوحة بالحل نفسه'))}</label>`,
      { onOk: async f => { const n = await db.rpc('cs_problem_resolve', { p_id: p.id, p_resolution: f.r, p_close_tickets: !!f.c }); toast(tr('حُلّت') + (n ? ' · ' + arCount(n, 'تذكرة') : '')); route(); } }); };
  $('#prn', page).onclick = () => form(null);
  bindRows(page, ps, p => p.status === 'resolved' ? modal(p.no, `<p data-nt>${esc(p.title)}</p><p><b>${esc(tr('الحل'))}:</b> <span data-nt>${esc(p.resolution || '')}</span></p>`, { ok: 'إغلاق' }) : form(p));
}

/* ---------- knowledge base and the public help page ---------- */
const csHelpUrl = (key, id) => location.origin + location.pathname + '#/hc/' + key + (id ? '/' + id : '');
VIEWS['#/kb'] = async (page, arg, q) => {
  const me = await csMe(); if (!me) return csDeny(page);
  const [arts, cats, cst] = await Promise.all([db.get('cs_kb_articles', { company_id: 'eq.' + S.cid, order: 'updated_at.desc' }), db.get('cs_categories', { company_id: 'eq.' + S.cid, order: 'sort,name' }).catch(() => []),
    db.get('cs_settings', { company_id: 'eq.' + S.cid }).catch(() => [])]);
  const set = cst[0] || {}, f = (q && q.get('f')) || 'all';
  const ls = arts.filter(a => f === 'all' ? a.status !== 'archived' : f === 'archived' ? a.status === 'archived' : a.audience === f && a.status !== 'archived');
  const KS = { draft: ['مسودة', 'wait'], published: ['منشور', 'ok'], archived: ['مؤرشف', ''] };
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('قاعدة المعرفة'))}</h1><div class="muted">${esc(tr('مقالات داخلية لفريقك، ومقالات عامة تظهر لعملائك في صفحة المساعدة وفي البوابة قبل فتح طلب.'))}</div></div>${me.admin ? `<button class="btn pri" id="kbn">+ ${esc(tr('مقال'))}</button>` : ''}</div>
    ${me.admin ? `<div class="card"><h3>${esc(tr('صفحة المساعدة العامة'))}</h3>${set.help_on && set.help_key ? `<p class="small"><span class="badge ok">${esc(tr('مفتوحة'))}</span> <input readonly dir="ltr" value="${esc(csHelpUrl(set.help_key))}" style="max-width:520px"></p>` : `<p class="small muted">${esc(tr('مغلقة. افتحها لتضع رابطها في موقعك وفي توقيع بريدك.'))}</p>`}
      <div class="row" style="gap:6px;flex-wrap:wrap"><button type="button" class="btn sm" id="hcset">${esc(tr('إعداد الصفحة'))}</button>${set.help_on && set.help_key ? `<a class="btn sm" href="${esc(csHelpUrl(set.help_key))}" target="_blank" rel="noopener">${esc(tr('معاينة'))}</a>` : ''}</div></div>` : ''}
    <nav class="tabs" style="flex-wrap:wrap">${[['all', 'الكل'], ['internal', 'داخلية'], ['public', 'عامة'], ['archived', 'المؤرشفة']].map(([k, t]) => `<a href="#/kb?f=${k}" class="${f === k ? 'on' : ''}">${esc(tr(t))}</a>`).join('')}</nav>
    ${tbl([{ t: 'العنوان', h: a => `${escN(a.title, a.title_en)}<div class="small muted">${esc(catName(cats, a.category_id))}${a.tags.length ? ' · ' + a.tags.map(esc).join('، ') : ''}</div>` },
      { t: 'الجمهور', h: a => a.audience === 'public' ? `<span class="badge info">${esc(tr('عام'))}</span>` : `<span class="badge">${esc(tr('داخلي'))}</span>` },
      { t: 'الحالة', h: a => `<span class="badge ${KS[a.status][1]}">${esc(tr(KS[a.status][0]))}</span>` }, { t: 'المشاهدات', r: 1, h: a => a.views }, { t: 'مفيد', r: 1, h: a => `👍 ${a.helpful_yes} · 👎 ${a.helpful_no}` },
      { t: 'آخر تحديث', h: a => fdate(a.updated_at) }], ls, { empty: 'لا توجد مقالات', onRow: true, cards: true })}`;
  const form = a => modal(a ? tr('تعديل المقال') : tr('مقال جديد'), `<div class="fg">${field('العنوان', inp('title', a && a.title, 'required maxlength="200"'), 'wide')}${field('العنوان بالإنجليزية', inp('title_en', a && a.title_en, 'maxlength="200" dir="ltr"'), 'wide')}
      ${field('النص', `<textarea name="body" rows="8" maxlength="20000" required>${esc(a && a.body || '')}</textarea>`, 'wide')}${field('النص بالإنجليزية', `<textarea name="body_en" rows="5" maxlength="20000" dir="ltr">${esc(a && a.body_en || '')}</textarea>`, 'wide')}
      ${field('الجمهور', `<select name="audience">${opt('internal', tr('داخلي (للفريق فقط)'), a && a.audience)}${opt('public', tr('عام (للعملاء)'), a && a.audience)}</select>`)}
      ${field('الحالة', `<select name="status">${Object.entries(KS).map(([k, [x]]) => opt(k, tr(x), a ? a.status : 'draft')).join('')}</select>`)}
      ${field('الفئة', `<select name="category"><option value="">—</option>${catOpts(cats, a && a.category_id)}</select>`)}${field('كلمات مفتاحية (مفصولة بفواصل)', inp('tags', a ? a.tags.join('، ') : '', 'maxlength="400"'))}</div>`,
    { wide: true, onOk: async f => { await db.rpc('cs_kb_save', { p_company: S.cid, p_id: a ? a.id : null, p_doc: Object.assign(f, { tags: f.tags.split(/[,،]/).map(x => x.trim()).filter(Boolean) }) }); route(); } });
  if ($('#kbn', page)) $('#kbn', page).onclick = () => form(null);
  if ($('#hcset', page)) $('#hcset', page).onclick = () => modal(tr('صفحة المساعدة العامة'), `<div class="fg"><label class="row small wide" style="gap:6px"><input type="checkbox" name="on" style="width:auto" ${set.help_on ? 'checked' : ''}> ${esc(tr('فتح الصفحة لعملائك (المقالات العامة المنشورة فقط)'))}</label>
      ${field('عنوان الصفحة', inp('t', set.help_title || '', 'maxlength="120"'), 'wide')}<label class="row small wide" style="gap:6px"><input type="checkbox" name="nk" style="width:auto"> ${esc(tr('رابط جديد (يتوقف الرابط القديم)'))}</label></div>`,
    { onOk: async f => { await db.rpc('cs_help_set', { p_company: S.cid, p_on: !!f.on, p_title: f.t, p_new_key: !!f.nk }); route(); } });
  bindRows(page, ls, a => me.admin ? form(a) : modal(LANG === 'en' && a.title_en || uT(a.title), `<div style="white-space:pre-wrap" data-nt>${esc(LANG === 'en' && a.body_en || a.body)}</div>`, { ok: 'إغلاق' }));
};
const hcToken = () => { const m = location.hash.match(/^#\/hc\/([0-9a-f]{32})(?:\/([0-9a-f-]{36}))?/); return m ? { key: m[1], id: m[2] || null } : null; };
async function csHelpView(h) {
  document.title = tr('مركز المساعدة');
  $('#app').innerHTML = `<div class="portal"><div class="muted">${esc(tr('جاري التحميل…'))}</div></div>`;
  const box = $('.portal'), q0 = new URLSearchParams(location.hash.split('?')[1] || '').get('q') || '';
  let d = null; try { d = await db.rpc('cs_help_view', { p_key: h.key, p_q: q0 || null }); } catch (e) { d = null; }
  if (!d) { box.innerHTML = `${brand()}<div class="card"><h2>${esc(tr('الرابط غير صالح'))}</h2></div>`; return; }
  const L = (ar, en) => LANG === 'en' && en ? en : ar;
  box.innerHTML = `<div class="phead">${d.logo ? `<img src="${esc(d.logo)}" alt="" class="plogo">` : ''}<div><h1 data-nt>${esc(L(d.company, d.company_en))}</h1><div class="muted" data-nt>${esc(d.title || tr('مركز المساعدة'))}</div></div><div class="sp"></div><button class="btn sm" id="plg">${LANG === 'en' ? 'العربية' : 'English'}</button></div>
    <div class="card"><form id="hcf" class="row" style="gap:8px"><input type="search" name="q" value="${esc(q0)}" placeholder="${esc(tr('ابحث عن إجابة'))}" aria-label="${esc(tr('ابحث عن إجابة'))}"><button class="btn pri">${esc(tr('بحث'))}</button></form></div>
    <div id="hcbody"></div><p class="small muted" style="text-align:center">${esc(tr('نظام وعد'))}</p>`;
  $('#plg').onclick = () => { setLang(LANG === 'en' ? 'ar' : 'en'); };
  $('#hcf').onsubmit = e => { e.preventDefault(); const v = formData($('#hcf')).q; location.hash = '#/hc/' + h.key + (v ? '?q=' + encodeURIComponent(v) : ''); csHelpView({ key: h.key }); };
  const body = $('#hcbody');
  if (h.id) {
    const a = await db.rpc('cs_help_article', { p_key: h.key, p_id: h.id }).catch(() => null);
    if (!a) { body.innerHTML = `<div class="card">${esc(tr('المقال غير موجود'))}</div>`; return; }
    body.innerHTML = `<div class="card"><p><a href="#/hc/${h.key}" id="hcback">← ${esc(tr('كل المقالات'))}</a></p><h2 data-nt>${esc(L(a.title, a.title_en))}</h2><div style="white-space:pre-wrap" data-nt>${esc(L(a.body, a.body_en))}</div>
      <p class="small muted">${esc(tr('آخر تحديث'))} ${fdate(a.updated_at)}</p><div class="row" id="hcv" style="gap:8px;align-items:center"><span>${esc(tr('هل أفادك هذا المقال؟'))}</span><button class="btn sm" data-v="1">👍 ${esc(tr('نعم'))}</button><button class="btn sm" data-v="0">👎 ${esc(tr('لا'))}</button></div></div>`;
    $('#hcback').onclick = e => { e.preventDefault(); location.hash = '#/hc/' + h.key; csHelpView({ key: h.key }); };
    $$('[data-v]', body).forEach(x => x.onclick = async () => { await db.rpc('cs_help_vote', { p_key: h.key, p_id: h.id, p_yes: x.dataset.v === '1' }).catch(() => null); $('#hcv').textContent = tr('شكرا لرأيك'); });
    return;
  }
  body.innerHTML = `<div class="card">${d.articles.length ? d.articles.map(a => `<div style="border-bottom:1px solid var(--line);padding:8px 0"><a href="#/hc/${h.key}/${a.id}" data-a="${a.id}"><b data-nt>${esc(L(a.title, a.title_en))}</b></a><div class="small muted" data-nt>${esc(L(a.snippet, a.snippet_en))}…</div></div>`).join('')
    : `<p class="muted">${esc(tr('لا نتائج'))}</p>`}</div>`;
  $$('[data-a]', body).forEach(x => x.onclick = e => { e.preventDefault(); location.hash = '#/hc/' + h.key + '/' + x.dataset.a; csHelpView({ key: h.key, id: x.dataset.a }); });
}

// the customer's portal: suggested articles while typing, his tickets with replies and the rating link
async function portalTicketsBox(box, token) {
  const ts = await db.rpc('portal_tickets', { p_token: token }).catch(() => null); if (ts == null) return;
  const old = $('#ptbox', box); if (old) old.remove();
  const el = document.createElement('div'); el.className = 'card'; el.id = 'ptbox';
  el.innerHTML = `<h2>${esc(tr('طلبات الدعم'))}</h2>${ts.map((t, i) => `<div style="margin:8px 0;border-bottom:1px solid var(--line);padding-bottom:8px"><b class="num">${esc(t.no)}</b> <span data-nt>${esc(t.subject)}</span> ${tkBadge(t.status)}
      ${t.notes.map(n => `<div class="small ${n.side === 'customer' ? '' : 'muted'}">${n.side === 'customer' ? '↱' : '↳'} <span data-nt style="white-space:pre-wrap">${esc(n.body)}</span></div>`).join('')}
      ${t.resolution ? `<div class="small">${esc(tr('الحل'))}: <span data-nt>${esc(t.resolution)}</span></div>` : ''}
      ${t.csat ? `<p class="small"><a class="btn sm" href="#/csat/${esc(t.csat)}" target="_blank" rel="noopener">★ ${esc(tr('قيّم خدمتنا'))}</a></p>` : ''}
      ${t.reply ? `<div class="row" style="gap:6px;margin-top:4px"><input data-ptr="${i}" maxlength="5000" placeholder="${esc(tr('اكتب ردك'))}" aria-label="${esc(tr('اكتب ردك'))}"><button type="button" class="btn sm" data-pts="${i}">${esc(tr('إرسال'))}</button></div>` : ''}</div>`).join('')}
    <h3>${esc(tr('طلب جديد'))}</h3><form id="ptf" class="fg" novalidate>${field('الموضوع', inp('s', '', 'maxlength="200" id="pts"'), 'wide')}${field('التفاصيل', '<textarea name="b" rows="3" maxlength="5000"></textarea>', 'wide')}</form>
    <div id="ptsug"></div><div id="pterr"></div><button class="btn" id="ptsend">${esc(tr('فتح طلب دعم'))}</button>`;
  box.insertBefore(el, box.lastElementChild);
  $$('[data-pts]', el).forEach(bt => bt.onclick = () => busy(bt, async () => { const t = ts[+bt.dataset.pts], v = $(`[data-ptr="${bt.dataset.pts}"]`, el).value.trim(); if (!v) return;
    try { await db.rpc('cs_portal_reply', { p_token: token, p_no: t.no, p_body: v }); toast(tr('أُرسل')); portalTicketsBox(box, token); } catch (e) { toast(e.message); } }));
  let tm = null;
  $('#pts', el).oninput = e => { clearTimeout(tm); tm = setTimeout(async () => { const r = await db.rpc('cs_portal_suggest', { p_token: token, p_text: e.target.value }).catch(() => []);
    $('#ptsug', el).innerHTML = r && r.length ? `<div class="note"><b>${esc(tr('قد تجد الإجابة هنا'))}:</b>${r.map(a => `<div><a href="#" data-pa="${a.id}" data-nt>${esc(LANG === 'en' && a.title_en || a.title)}</a></div>`).join('')}</div>` : '';
    $$('[data-pa]', el).forEach(x => x.onclick = async ev => { ev.preventDefault(); const a = await db.rpc('cs_portal_article', { p_token: token, p_id: x.dataset.pa }).catch(() => null); if (!a) return;
      modal(LANG === 'en' && a.title_en || uT(a.title), `<div style="white-space:pre-wrap" data-nt>${esc(LANG === 'en' && a.body_en || a.body)}</div>`, { ok: 'إغلاق' }); }); }, 400); };
  $('#ptsend', el).onclick = () => busy($('#ptsend', el), async () => { const f = formData($('#ptf', el)); try { const no = await db.rpc('portal_ticket_open', { p_token: token, p_subject: f.s, p_body: f.b }); toast(tr('أُرسل الطلب') + ' ' + no); portalTicketsBox(box, token); } catch (e) { showErr($('#pterr', el), e); } });
}

/* ---------- returns and repairs ---------- */
async function rmaForm({ ticket, b }) {
  const [items0, whs] = await Promise.all([db.get('items', { company_id: 'eq.' + S.cid, type: 'eq.stock', select: 'id,code,name', order: 'code' }).catch(() => []), db.get('warehouses', { company_id: 'eq.' + S.cid, active: 'is.true', select: 'id,name', order: 'name' }).catch(() => [])]);
  const t = ticket || {}, items = items0.length ? items0 : (await csPick()).items.filter(i => i.type === 'stock');
  modal(tr('أمر إرجاع وإصلاح'), `<div class="fg">${ticket ? `<p class="wide small">${esc(tr('التذكرة'))}: <span class="num">${esc(t.no)}</span></p>` : field('العميل', `<select name="party"><option value="">—</option>${b.ps.map(p => opt(p.id, uN(p.name))).join('')}</select>`)}
      ${field('الصنف', `<select name="item">${none(t.item_id)}${items.map(i => opt(i.id, i.code + ' · ' + uN(i.name), t.item_id)).join('')}</select>`)}${field('الرقم التسلسلي', inp('serial', t.serial || '', 'dir="ltr" maxlength="100"'))}
      ${field('الكمية', inp('qty', 1, 'type="number" min="1" step="1"'))}${field('النوع', `<select name="kind">${Object.entries(RMA_K).map(([k, x]) => opt(k, tr(x), 'repair')).join('')}</select>`)}
      ${field('المستودع (للقطع والبديل)', `<select name="warehouse"><option value="">${esc(tr('الافتراضي'))}</option>${whs.map(w => opt(w.id, uN(w.name))).join('')}</select>`)}
      <label class="row small" style="gap:6px"><input type="checkbox" name="in_warranty" style="width:auto" ${t.warranty_until && t.warranty_until >= today() ? 'checked' : ''}> ${esc(tr('في الضمان'))}</label>
      ${field('العطل كما وصفه العميل', '<textarea name="fault" rows="2" maxlength="3000"></textarea>', 'wide')}${field('حالة الجهاز عند الاستلام', inp('condition', '', 'maxlength="1000"'), 'wide')}</div>`,
    { onOk: async f => { const id = await db.rpc('cs_rma_save', { p_company: S.cid, p_id: null, p_doc: Object.assign(f, { ticket: ticket ? ticket.id : null }) }); location.hash = '#/rma?id=' + id; } });
}
VIEWS['#/rma'] = async (page, arg, q) => {
  const f = (q && q.get('f')) || 'open';
  const [b, rows, items0, whs] = await Promise.all([csBase(), db.get('cs_rma', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 1000 }).catch(e => Object.assign([], { err: e })), db.get('items', { company_id: 'eq.' + S.cid, select: 'id,code,name,type,track_serial,sale_price', order: 'code' }).catch(() => []),
    db.get('warehouses', { company_id: 'eq.' + S.cid, active: 'is.true', select: 'id,name', order: 'name' }).catch(() => [])]);
  if (!b) return csDeny(page);
  if (rows.err) throw rows.err;
  const items = items0.length ? items0 : (await csPick()).items, im = {}; items.forEach(i => im[i.id] = i);
  const ls = rows.filter(r => f === 'all' || (f === 'open' ? !['closed', 'rejected', 'returned'].includes(r.status) : r.vendor_claim !== 'none' && !['credited', 'rejected'].includes(r.vendor_claim)));
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('الإرجاع والإصلاح'))}</h1><div class="muted">${esc(tr('استلام الجهاز المعيب وتتبعه حتى إعادته، وقطع الغيار من المخزون، والوحدة البديلة، ومطالبة المورد بالضمان.'))}</div></div><button class="btn pri" id="rmn">+ ${esc(tr('أمر إرجاع'))}</button></div>
    <nav class="tabs">${[['open', 'المفتوحة'], ['vendor', 'مطالبات الموردين'], ['all', 'الكل']].map(([k, t]) => `<a href="#/rma?f=${k}" class="${f === k ? 'on' : ''}">${esc(tr(t))}</a>`).join('')}</nav>
    ${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.no)}</span>${r.in_warranty ? ` <span class="badge ok">${esc(tr('ضمان'))}</span>` : ''}` }, { t: 'العميل', h: r => `<span data-nt>${esc((b.pm[r.party_id] || {}).name || '—')}</span>` },
      { t: 'الصنف', h: r => `<span data-nt>${esc((im[r.item_id] || {}).name || '—')}</span>${r.serial ? ` <span class="num small">${esc(r.serial)}</span>` : ''}` }, { t: 'النوع', h: r => esc(tr(RMA_K[r.kind])) },
      { t: 'المورد', h: r => r.vendor_claim !== 'none' ? esc(tr(RMA_VC[r.vendor_claim])) : '—' }, { t: 'الحالة', h: r => `<span class="badge ${RMA_S[r.status][1]}">${esc(tr(RMA_S[r.status][0]))}</span>` }], ls, { empty: 'لا توجد أوامر إرجاع', onRow: true, cards: true })}`;
  $('#rmn', page).onclick = () => rmaForm({ b });
  const view = async r => {
    const [parts, sups0] = await Promise.all([db.get('cs_rma_parts', { rma_id: 'eq.' + r.id, order: 'at' }).catch(() => []), db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.supplier', select: 'id,name', order: 'name' }).catch(() => [])]);
    const sups = sups0.length ? sups0 : (await csPick()).suppliers;   // the sales manager does not read the suppliers' files (C34)
    const stockItems = items.filter(i => i.type === 'stock'), live = ['received', 'in_repair'].includes(r.status);
    const d = modal(r.no, `<p class="small muted"><span class="badge ${RMA_S[r.status][1]}">${esc(tr(RMA_S[r.status][0]))}</span> · ${esc(tr(RMA_K[r.kind]))} · <span data-nt>${esc((b.pm[r.party_id] || {}).name || '')}</span> · <span data-nt>${esc((im[r.item_id] || {}).name || '')}</span>
        ${r.ticket_id ? ` · <a href="#/tickets/${r.ticket_id}">${esc(tr('التذكرة'))}</a>` : ''}</p>${r.fault ? `<p data-nt>${esc(r.fault)}</p>` : ''}${r.resolution ? `<div class="note ok" data-nt>${esc(r.resolution)}</div>` : ''}<div id="rmcp"></div>
      <div class="row" style="gap:6px;flex-wrap:wrap">${(RMA_NEXT[r.status] || []).map(s => `<button type="button" class="btn sm" data-mv="${s}">→ ${esc(tr(RMA_S[s][0]))}</button>`).join('')}
        ${live && !r.replacement_ref ? `<button type="button" class="btn sm" id="rmrep">${esc(tr('صرف وحدة بديلة'))}</button>` : ''}${b.me.admin && !r.invoice_id && (r.labor_charge > 0 || parts.some(p => p.billable)) ? `<button type="button" class="btn sm" id="rminv">${esc(tr('فاتورة الإصلاح'))}</button>` : ''}
        ${r.invoice_id ? `<a class="btn sm" href="#/sales/${r.invoice_id}">${esc(tr('فاتورة الإصلاح'))}</a>` : ''}</div>
      <h3>${esc(tr('التشخيص والأجور'))}</h3><div id="rmf" class="fg">${field('التشخيص', `<textarea name="diagnosis" rows="2" maxlength="3000">${esc(r.diagnosis || '')}</textarea>`, 'wide')}${field('أجور الإصلاح على العميل (قبل الضريبة)', inp('labor', r.labor_charge, 'type="number" min="0" step="0.01"'))}</div><button type="button" class="btn sm" id="rmsv">${esc(tr('حفظ'))}</button>
      <h3>${esc(tr('قطع الغيار'))}</h3>${tbl([{ t: 'الصنف', h: p => esc(uN((im[p.item_id] || {}).name) || '') }, { t: 'الكمية', r: 1, h: p => qtyTxt(p.qty) }, { t: 'على', h: p => p.billable ? esc(tr('العميل')) + ' · ' + money(p.price) : esc(tr('الضمان')) + ' · ' + money(p.cost) },
        { t: '', h: p => p.billable && !p.invoiced ? `<button type="button" class="btn sm" data-rp="${p.id}">${esc(tr('حذف'))}</button>` : p.invoiced ? esc(tr('مفوترة')) : esc(tr('صُرفت')) }], parts, { empty: 'لا توجد قطع' })}
      ${live ? `<div id="rpf" class="fg">${field('القطعة', `<select name="item" required><option value="">—</option>${stockItems.filter(i => !i.track_serial).map(i => opt(i.id, i.code + ' · ' + uN(i.name))).join('')}</select>`)}${field('الكمية', inp('qty', 1, 'type="number" min="0.001" step="any"'))}
        ${field('المستودع', `<select name="warehouse"><option value="">${esc(tr('مستودع الأمر'))}</option>${whs.map(w => opt(w.id, uN(w.name))).join('')}</select>`)}<label class="row small" style="gap:6px"><input type="checkbox" name="billable" style="width:auto" ${r.in_warranty ? '' : 'checked'}> ${esc(tr('على العميل (تُفوتر)'))}</label>
        ${field('سعر البيع', inp('price', '', 'type="number" min="0" step="0.01"'))}</div><button type="button" class="btn sm" id="rpadd">+ ${esc(tr('قطعة'))}</button>
        <p class="small muted">${esc(tr('القطعة في الضمان تُصرف من المخزون الآن بمتوسط التكلفة على حساب «تكلفة الضمان والإصلاح» 5130، والقطعة على العميل تخرج من المخزون مع فاتورة الإصلاح.'))}</p>` : ''}
      <h3>${esc(tr('مطالبة المورد بالضمان'))}</h3><div id="rvf" class="fg">${field('المورد', `<select name="supplier">${none(r.supplier_id)}${sups.map(s => opt(s.id, uN(s.name), r.supplier_id)).join('')}</select>`)}
        ${field('الحالة', `<select name="status">${Object.entries(RMA_VC).map(([k, x]) => opt(k, tr(x), r.vendor_claim)).join('')}</select>`)}${field('مرجع المورد', inp('ref', r.vendor_ref || '', 'maxlength="100"'))}${field('المبلغ', inp('amount', r.vendor_amount == null ? '' : r.vendor_amount, 'type="number" min="0" step="0.01"'))}
        ${field('ملاحظة', inp('note', r.vendor_note || '', 'maxlength="1000"'), 'wide')}</div><button type="button" class="btn sm" id="rvsv">${esc(tr('حفظ المطالبة'))}</button>
      <p class="small muted">${esc(tr('إشعار المورد الدائن يُسجَّل في المشتريات.'))}</p>`, { wide: true, ok: 'إغلاق' });
    if (typeof cpRmaBox === 'function') cpRmaBox(d, r, b.pm[r.party_id], async () => { const [x] = await db.get('cs_rma', { id: 'eq.' + r.id }); view(x); }).catch(() => {});   // 0360
    const re = async fn => { try { await fn(); toast(tr('تم الحفظ')); const [x] = await db.get('cs_rma', { id: 'eq.' + r.id }); view(x); } catch (e) { toast(e.message); } };
    $$('[data-mv]', d).forEach(x => x.onclick = () => { const s = x.dataset.mv;
      if (['repaired', 'rejected'].includes(s)) modal(tr(RMA_S[s][0]), field('النتيجة', '<textarea name="n" rows="2" required></textarea>'), { onOk: async f => { await db.rpc('cs_rma_move', { p_rma: r.id, p_status: s, p_note: f.n }); const [y] = await db.get('cs_rma', { id: 'eq.' + r.id }); setTimeout(() => view(y), 50); } });
      else re(() => db.rpc('cs_rma_move', { p_rma: r.id, p_status: s, p_note: null })); });
    $('#rmsv', d).onclick = () => re(() => db.rpc('cs_rma_save', { p_company: S.cid, p_id: r.id, p_doc: csData($('#rmf', d)) }));
    $('#rvsv', d).onclick = () => re(() => db.rpc('cs_rma_vendor', { p_rma: r.id, p_doc: csData($('#rvf', d)) }));
    if ($('#rpadd', d)) $('#rpadd', d).onclick = () => { const f = csData($('#rpf', d)); re(() => db.rpc('cs_rma_part', { p_rma: r.id, p_doc: { item: f.item, qty: +f.qty, warehouse: f.warehouse || null, billable: !!f.billable, price: f.price || null } })); };
    $$('[data-rp]', d).forEach(x => x.onclick = () => re(() => db.rpc('cs_rma_part_remove', { p_part: x.dataset.rp })));
    if ($('#rminv', d)) $('#rminv', d).onclick = () => re(() => db.rpc('cs_rma_invoice', { p_rma: r.id }));
    if ($('#rmrep', d)) $('#rmrep', d).onclick = () => modal(tr('صرف وحدة بديلة'), `<div class="fg">${field('الصنف', `<select name="item">${stockItems.map(i => opt(i.id, i.code + ' · ' + uN(i.name), r.item_id)).join('')}</select>`)}
        ${field('المستودع', `<select name="warehouse"><option value="">${esc(tr('مستودع الأمر'))}</option>${whs.map(w => opt(w.id, uN(w.name))).join('')}</select>`)}${field('الرقم التسلسلي (للأصناف المتتبعة)', inp('serial', '', 'dir="ltr"'))}</div>
        <p class="small muted">${esc(tr('تخرج الوحدة من المخزون بمتوسط التكلفة على حساب «تكلفة الضمان والإصلاح» 5130.'))}</p>`,
      { onOk: async f => { await db.rpc('cs_rma_replace', { p_rma: r.id, p_doc: f }); route(); } });
  };
  bindRows(page, ls, view);
  const qid = q && q.get('id'); if (qid) { const r = rows.find(x => x.id === qid); if (r) view(r); }
};

/* ---------- service contracts ---------- */
// «زائدة» 2026-12-22: one contract register: these entitlements are the «استحقاقات الخدمة» tab of «العقود والاتفاقيات» and the old
// address lands there; an entitlement made from a contract takes its customer, title and dates (the contract is not typed twice)
// the old address lands on that tab only when this person has it (sales); a customer-service admin without «sales» keeps the old screen here
VIEWS['#/cscontracts'] = async (page, arg, q) => {
  if (can('sales') && modOn('sales')) { const qs = q && q.toString ? q.toString() : ''; location.replace('#/agreements?t=ent' + (qs ? '&' + qs : '')); return; }
  return csContractsView(page, q);
};
async function csContractsView(page, q) {
  const me = await csMe(); if (!me || !me.admin) return csDeny(page);
  const [cs, us, ps, sl, ags] = await Promise.all([db.get('cs_contracts', { company_id: 'eq.' + S.cid, order: 'created_at.desc' }), db.get('cs_contract_usage', { company_id: 'eq.' + S.cid, select: 'contract_id,kind,qty' }).catch(() => []),
    db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.customer', select: 'id,name', order: 'name' }), db.get('cs_sla_policies', { company_id: 'eq.' + S.cid, active: 'is.true', order: 'name' }).catch(() => []),
    db.get('agreements', { company_id: 'eq.' + S.cid, direction: 'eq.sale', select: 'id,no,title,party_id,start_date,end_date', order: 'created_at.desc', limit: 300 }).catch(() => [])]);
  const pm = {}; ps.forEach(p => pm[p.id] = p.name);
  const used = (c, k) => us.filter(u => u.contract_id === c.id && u.kind === k).reduce((a, u) => a + n0(u.qty), 0);
  const bar = (c, k, total, label) => total == null ? '' : `<div class="small">${esc(tr(label))}: <span class="num ${used(c, k) >= total ? 'bad' : ''}">${r2(used(c, k))} / ${total}</span></div>`;
  const CST = { active: ['ساري', 'ok'], suspended: ['موقوف', 'wait'], cancelled: ['ملغى', 'bad'] };
  page.innerHTML = `<div class="head"><div><h2 style="margin:0">${esc(tr('استحقاقات الخدمة'))}</h2><div class="muted">${esc(tr('ما يستحقه العميل في عقد الصيانة والدعم: عدد تذاكر أو ساعات أو زيارات ومستوى خدمة خاص، تُخصم منها كل تذكرة تُحل ووقت مسجّل وزيارة ميدانية. اختر العقد الأصلي فتُنقل بياناته.'))}</div></div><button class="btn pri" id="scn">+ ${esc(tr('استحقاقات'))}</button></div>
    ${tbl([{ t: 'الرقم', h: c => `<span class="num">${esc(c.no)}</span>` }, { t: 'العميل', h: c => `<span data-nt>${esc(pm[c.party_id] || '')}</span><div class="small muted" data-nt>${esc(c.name)}</div>` },
      { t: 'المدة', h: c => `<span class="num">${fdate(c.starts)} → ${c.ends ? fdate(c.ends) : '∞'}</span>` },
      { t: 'الاستهلاك', h: c => bar(c, 'ticket', c.tickets_total, 'التذاكر') + bar(c, 'hours', c.hours_total, 'الساعات') + bar(c, 'visit', c.visits_total, 'الزيارات') || '—' },
      { t: 'الحالة', h: c => `<span class="badge ${CST[c.status][1]}">${esc(tr(CST[c.status][0]))}</span>${c.ends && c.ends < today() ? ` <span class="badge">${esc(tr('انتهى'))}</span>` : ''}` }], cs, { empty: 'لا توجد عقود خدمة', onRow: true, cards: true })}`;
  const form = c => modal(c ? c.no : tr('عقد خدمة جديد'), `<div class="fg">${field('العميل', `<select name="party" required>${none(c && c.party_id)}${ps.map(p => opt(p.id, uN(p.name), c && c.party_id)).join('')}</select>`)}${field('اسم العقد', inp('name', c && c.name, 'required maxlength="150"'))}
      ${field('من', inp('starts', c ? c.starts : today(), 'type="date" required'))}${field('إلى', inp('ends', c && c.ends || '', 'type="date"'))}
      ${field('عدد التذاكر', inp('tickets', c && c.tickets_total || '', 'type="number" min="1"'))}${field('عدد الساعات', inp('hours', c && c.hours_total || '', 'type="number" min="0.5" step="0.5"'))}${field('عدد الزيارات', inp('visits', c && c.visits_total || '', 'type="number" min="1"'))}
      ${field('سياسة مستوى الخدمة', `<select name="sla">${none(c && c.sla_policy_id, tr('سياسات المنشأة العامة'))}${sl.map(s => opt(s.id, uN(s.name), c && c.sla_policy_id)).join('')}</select>`)}
      ${field('العقد الأصلي (العقود والاتفاقيات)', `<select name="agreement">${none(c && c.agreement_id)}${ags.map(a => opt(a.id, a.no + ' · ' + uT(a.title), c && c.agreement_id)).join('')}</select>`)}
      ${field('الحالة', `<select name="status">${Object.entries(CST).map(([k, [x]]) => opt(k, tr(x), c ? c.status : 'active')).join('')}</select>`)}${field('ملاحظات', `<textarea name="notes" rows="2" maxlength="2000">${esc(c && c.notes || '')}</textarea>`, 'wide')}</div>
      <p class="small muted">${esc(tr('اترك العدد فارغا إن لم يكن محدودا.'))}</p>`, { onOk: async f => { if (!f.party) throw new Error(tr('اختر العميل')); await db.rpc('cs_contract_save', { p_company: S.cid, p_id: c ? c.id : null, p_doc: f }); route(); } });
  const pull = (d, ag) => { const a = ags.find(x => x.id === ag), F = $('#mform', d); if (!a || !F) return;
    if (a.party_id && F.party.querySelector(`option[value="${a.party_id}"]`)) F.party.value = a.party_id; if (!F.name.value) F.name.value = a.title || ''; if (a.start_date) F.starts.value = a.start_date; F.ends.value = a.end_date || ''; };
  const newForm = ag => { const d = form(null) || $('#dlg'), sel = $('[name=agreement]', d); if (!sel) return; sel.onchange = () => pull(d, sel.value); if (ag) { sel.value = ag; pull(d, ag); } };
  $('#scn', page).onclick = () => newForm(null);
  bindRows(page, cs, form);
  const want = q && q.get && q.get('ag'); if (want && ags.some(a => a.id === want)) newForm(want);
}

/* ---------- complaints received through an authority ---------- */
// 0376: whoever a complaint is given to reads it and answers it; the register itself stays with sales
function csMyComplaints(page, rows) {
  if (!rows.length) return csDeny(page);
  const who = r => tr(r.authority === 'other' && r.authority_name ? r.authority_name : REG_A[r.authority]);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('الشكاوى عبر الجهات'))}</h1><div class="muted">${esc(tr('الشكاوى المسندة إليك: اقرأ الشكوى واكتب الرد المرسل للجهة قبل موعده.'))}</div></div></div>
    <div class="card" id="regm">${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.no)}</span>` }, { t: 'الجهة', h: r => esc(who(r)) + (r.authority_ref ? ` <span class="num small">${esc(r.authority_ref)}</span>` : '') }, { t: 'ملخص الشكوى', h: r => `<span data-nt>${esc(String(r.summary || '').slice(0, 160))}</span>` },
      { t: 'آخر موعد للرد', h: r => r.due_on ? `<span class="${r.status === 'open' && r.due_on <= today() ? 'bad' : ''}">${fdate(r.due_on)}</span>` : '—' }, { t: 'الحالة', h: r => `<span class="badge ${REG_S[r.status][1]}">${esc(tr(REG_S[r.status][0]))}</span>` }], rows, { onRow: true, cards: true })}</div>`;
  bindRows(page, rows, r => modal(r.no, `<p class="small muted">${esc(who(r))}${r.authority_ref ? ' · <span class="num">' + esc(r.authority_ref) + '</span>' : ''} · ${esc(tr('الاستلام'))} ${fdate(r.received_on)}${r.due_on ? ' · ' + esc(tr('آخر موعد للرد')) + ' ' + fdate(r.due_on) : ''}</p><p data-nt style="white-space:pre-wrap">${esc(r.summary || '')}</p>
    ${r.status !== 'open' ? `<div class="note"><b>${esc(tr('ردنا'))}</b><div data-nt style="white-space:pre-wrap">${esc(r.response || '')}</div></div>` : `<div class="fg">${field('ردنا', `<textarea name="response" rows="4" required maxlength="5000"></textarea>`, 'wide')}${field('تاريخ الرد', inp('on', today(), `type="date" required min="${esc(r.received_on)}" max="${today()}"`))}</div>`}`,
    r.status !== 'open' ? {} : { ok: tr('تسجيل الرد'), onOk: async f => { await db.rpc('cs_reg_reply', { p_id: r.id, p_response: f.response, p_on: f.on }); toast(tr('تم الحفظ')); route(); } }));
}
VIEWS['#/complaints'] = async (page, arg, q) => {
  const [b, rows, cst, tks] = await Promise.all([csBase(), db.get('cs_reg_complaints', { company_id: 'eq.' + S.cid, order: 'received_on.desc' }).catch(() => []), db.get('cs_settings', { company_id: 'eq.' + S.cid }).catch(() => []),
    db.get('service_tickets', { company_id: 'eq.' + S.cid, kind: 'eq.complaint', select: 'id,no,subject', order: 'created_at.desc', limit: 300 }).catch(() => [])]);   // one round
  if (!b || !b.me.admin) return csMyComplaints(page, rows.filter(r => r.owner_emp === S.emp));
  const rd = (cst[0] || {}).reg_due_days || {};
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('الشكاوى عبر الجهات'))}</h1><div class="muted">${esc(tr('شكاوى العملاء التي تصل عبر جهة رسمية: رقمها لدى الجهة، ومهلة الرد، والرد، والنتيجة.'))}</div></div><button class="btn pri" id="rgn">+ ${esc(tr('شكوى'))}</button></div>
    <div class="note small">${esc(tr('لا يحدد وعد مهلا نظامية للرد: اكتب المهلة كما وردت من الجهة، أو ضع مهلة منشأتك لكل جهة في إعدادات خدمة العملاء بعد التحقق منها لدى الجهة المختصة.'))}</div>
    ${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.no)}</span>` }, { t: 'الجهة', h: r => esc(r.authority === 'other' && r.authority_name ? r.authority_name : tr(REG_A[r.authority])) + (r.authority_ref ? ` <span class="num small">${esc(r.authority_ref)}</span>` : '') },
      { t: 'العميل', h: r => `<span data-nt>${esc((b.pm[r.party_id] || {}).name || r.complainant || '—')}</span>` }, { t: 'الاستلام', h: r => fdate(r.received_on) },
      { t: 'آخر موعد للرد', h: r => r.due_on ? `<span class="${r.status === 'open' && r.due_on <= today() ? 'bad' : ''}">${fdate(r.due_on)}</span>` : '—' },
      { t: 'النتيجة', h: r => esc(tr(REG_O[r.outcome])) }, { t: 'الحالة', h: r => `<span class="badge ${REG_S[r.status][1]}">${esc(tr(REG_S[r.status][0]))}</span>` }], rows, { empty: 'لا توجد شكاوى', onRow: true, cards: true })}`;
  const form = r => modal(r ? r.no : tr('شكوى جديدة'), `<div class="fg">${field('الجهة', `<select name="authority">${Object.entries(REG_A).map(([k, x]) => opt(k, tr(x) + (rd[k] ? ` (${arCount(rd[k], 'يوم')})` : ''), r ? r.authority : 'moc')).join('')}</select>`)}
      ${field('اسم الجهة (إن كانت أخرى)', inp('authority_name', r && r.authority_name, 'maxlength="120"'))}${field('رقم الشكوى لدى الجهة', inp('ref', r && r.authority_ref, 'maxlength="100"'))}
      ${field('العميل', `<select name="party">${none(r && r.party_id)}${b.ps.map(p => opt(p.id, uN(p.name), r && r.party_id)).join('')}</select>`)}${field('اسم الشاكي', inp('complainant', r && r.complainant, 'maxlength="150"'))}
      ${field('التذكرة', `<select name="ticket">${none(r && r.ticket_id)}${tks.map(t => opt(t.id, t.no + ' · ' + uT(t.subject), r && r.ticket_id)).join('')}</select>`)}
      ${field('تاريخ الاستلام', inp('received', r ? r.received_on : today(), 'type="date" required'))}${field('آخر موعد للرد', inp('due', r && r.due_on || '', 'type="date"'))}
      ${field('ملخص الشكوى', `<textarea name="summary" rows="3" required maxlength="5000">${esc(r && r.summary || '')}</textarea>`, 'wide')}${field('ردنا', `<textarea name="response" rows="3" maxlength="5000">${esc(r && r.response || '')}</textarea>`, 'wide')}
      ${field('تاريخ الرد', inp('responded', r && r.responded_on || '', 'type="date"'))}${field('الحالة', `<select name="status">${Object.entries(REG_S).map(([k, [x]]) => opt(k, tr(x), r ? r.status : 'open')).join('')}</select>`)}
      ${field('النتيجة', `<select name="outcome">${Object.entries(REG_O).map(([k, x]) => opt(k, tr(x), r ? r.outcome : 'pending')).join('')}</select>`)}${field('التعويض', inp('compensation', r && r.compensation, 'type="number" min="0" step="0.01"'))}
      ${field('المسؤول', `<select name="owner"><option value="">—</option>${pplOpts(b.ppl, r && r.owner_emp)}</select>`)}</div>`,
    { wide: true, onOk: async f => { await db.rpc('cs_reg_save', { p_company: S.cid, p_id: r ? r.id : null, p_doc: f }); route(); } });
  $('#rgn', page).onclick = () => form(null);
  bindRows(page, rows, form);
};

/* ---------- the dashboard ---------- */
VIEWS['#/csdash'] = async (page, arg, q) => {
  const me = await csMe(); if (!me || !me.admin) return csDeny(page);
  const days = +((q && q.get('d')) || 30), from = new Date(Date.now() + 3 * 3600e3 - (days - 1) * 864e5).toISOString().slice(0, 10);
  const [d, poor] = await Promise.all([db.rpc('cs_dashboard', { p_company: S.cid, p_from: from, p_to: today() }),
    db.get('csat_requests', { company_id: 'eq.' + S.cid, answered_at: 'gte.' + new Date(Date.now() - 30 * 864e5).toISOString(), followup_at: 'is.null', or: '(score.lte.2,nps.lte.6)', order: 'answered_at.desc' }).catch(() => [])]);
  const pct = v => v == null ? '—' : v + '%', hrs = v => v == null ? '—' : v + ' ' + tr('ساعة');
  const k = (t, v, cls = '') => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num ${cls}">${esc(String(v))}</div></div>`;
  const mx = Math.max(1, ...d.trend.map(x => Math.max(x.c, x.r)));
  const obj = (o, map) => tbl([{ t: '', h: x => esc(tr(map[x[0]] ? (Array.isArray(map[x[0]]) ? map[x[0]][0] : map[x[0]]) : x[0])) }, { t: 'العدد', r: 1, h: x => x[1] }], Object.entries(o).sort((a, b2) => b2[1] - a[1]));
  const SRC = { staff: 'الموظف', portal: 'البوابة', email: 'البريد', chat: 'المحادثة' };
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('لوحة خدمة العملاء'))}</h1><div class="muted">${esc(tr('حجم التذاكر والالتزام بمستوى الخدمة وأداء الفريق ورضا العملاء.'))}</div></div>
      <select id="cdd" style="width:auto" aria-label="${esc(tr('الفترة'))}">${[[7, 'آخر 7 أيام'], [30, 'آخر 30 يوما'], [90, 'آخر 90 يوما'], [365, 'آخر سنة']].map(([v, t]) => opt(v, tr(t), days)).join('')}</select></div>
    <div class="grid">${k('تذاكر جديدة', d.created)}${k('حُلّت', d.resolved)}${k('مفتوحة الآن', d.open_now)}${k('متأخرة الآن', d.breached_now, d.breached_now ? 'bad' : '')}
      ${k('الالتزام بهدف الرد', pct(d.resp_met))}${k('الالتزام بهدف الحل', pct(d.resolve_met))}${k('متوسط أول رد', hrs(d.avg_first_h))}${k('متوسط زمن الحل', hrs(d.avg_resolve_h))}
      ${k('وسيط زمن الحل', hrs(d.median_resolve_h))}${k('الحل من أول تواصل', pct(d.fcr))}${k('نسبة إعادة الفتح', pct(d.reopen_rate))}${k('رضا العملاء (4–5)', pct(d.csat.pct))}
      ${k('مؤشر صافي الترويج', d.nps.score == null ? '—' : d.nps.score)}${k('عقود قاربت حدها', d.contracts_low, d.contracts_low ? 'wait' : '')}${k('أوامر إرجاع مفتوحة', d.rma_open)}${k('بانتظار العميل', d.waiting_now)}</div>
    <div class="card"><h3>${esc(tr('التذاكر الجديدة والمحلولة'))}</h3><div style="display:flex;align-items:flex-end;gap:2px;height:120px;overflow-x:auto" role="img" aria-label="${esc(tr('التذاكر الجديدة والمحلولة'))}">${d.trend.map(x => `<div title="${esc(x.d)}: ${x.c} / ${x.r}" style="display:flex;gap:1px;align-items:flex-end;min-width:${d.unit === 'day' ? 6 : 18}px;height:100%"><div style="width:50%;height:${Math.round(x.c / mx * 100)}%;background:var(--brand-blue,#217FE1)"></div><div style="width:50%;height:${Math.round(x.r / mx * 100)}%;background:#2e9d6b"></div></div>`).join('')}</div>
      <div class="small muted"><span style="color:var(--brand-blue,#217FE1)">■</span> ${esc(tr('جديدة'))} · <span style="color:#2e9d6b">■</span> ${esc(tr('حُلّت'))}</div></div>
    <div class="card"><h3>${esc(tr('عمر التذاكر المفتوحة'))}</h3><div class="grid">${k('أقل من يوم', d.aging.d1)}${k('1–3 أيام', d.aging.d3)}${k('3–7 أيام', d.aging.d7)}${k('أكثر من أسبوع', d.aging.older, d.aging.older ? 'bad' : '')}</div></div>
    <div class="card"><h3>${esc(tr('أداء الموظفين'))}</h3>${tbl([{ t: 'الموظف', h: a => escN(a.name, a.name_en) }, { t: 'أُسندت', r: 1, h: a => a.assigned }, { t: 'حُلّت', r: 1, h: a => a.resolved }, { t: 'مفتوحة', r: 1, h: a => a.open },
      { t: 'متوسط الحل', r: 1, h: a => hrs(a.avg_h) }, { t: 'ضمن الهدف', r: 1, h: a => pct(a.met) }, { t: 'التقييم', r: 1, h: a => a.csat == null ? '—' : a.csat + ' / 5' }], d.agents, { empty: 'لا توجد بيانات', cards: true })}</div>
    <div class="card"><h3>${esc(tr('الفرق'))}</h3>${tbl([{ t: 'الفريق', h: x => escN(x.name, x.name_en) }, { t: 'جديدة', r: 1, h: x => x.created }, { t: 'مفتوحة', r: 1, h: x => x.open }, { t: 'متأخرة', r: 1, h: x => x.breached }], d.teams, { empty: 'لا توجد فرق' })}</div>
    <div class="row" style="gap:14px;flex-wrap:wrap;align-items:flex-start">
      <div class="card" style="flex:1 1 260px"><h3>${esc(tr('حسب القناة'))}</h3>${obj(d.by_source, SRC)}</div><div class="card" style="flex:1 1 260px"><h3>${esc(tr('حسب النوع'))}</h3>${obj(d.by_kind, TK_K)}</div>
      <div class="card" style="flex:1 1 260px"><h3>${esc(tr('حسب الأولوية'))}</h3>${obj(d.by_priority, TK_P)}</div>
      <div class="card" style="flex:1 1 260px"><h3>${esc(tr('أكثر الفئات'))}</h3>${tbl([{ t: 'الفئة', h: x => escN(x.name, x.name_en) }, { t: 'العدد', r: 1, h: x => x.n }], d.by_category)}</div>
      <div class="card" style="flex:1 1 260px"><h3>${esc(tr('أكثر الأصناف بلاغات'))}</h3>${tbl([{ t: 'الصنف', h: x => `<span data-nt>${esc(x.name)}</span>` }, { t: 'التذاكر', r: 1, h: x => x.n }, { t: 'شكاوى', r: 1, h: x => x.complaints }], d.items)}</div>
      <div class="card" style="flex:1 1 260px"><h3>${esc(tr('حسب فئة الصنف'))}</h3>${tbl([{ t: 'الفئة', h: x => `<span data-nt>${esc(x.name)}</span>` }, { t: 'العدد', r: 1, h: x => x.n }], d.item_cats)}</div>
      <div class="card" style="flex:1 1 260px"><h3>${esc(tr('الأسباب الجذرية'))}</h3>${tbl([{ t: 'السبب', h: x => escN(x.name, x.name_en) }, { t: 'العدد', r: 1, h: x => x.n }], d.root_causes)}</div>
      <div class="card" style="flex:1 1 260px"><h3>${esc(tr('مؤشر صافي الترويج'))}</h3><p class="small">${esc(tr('المروجون'))} ${d.nps.promoters} · ${esc(tr('المحايدون'))} ${d.nps.passives} · ${esc(tr('المنتقدون'))} ${d.nps.detractors}</p><p class="small muted">${esc(tr('متوسط التقييم'))}: ${d.csat.avg == null ? '—' : d.csat.avg + ' / 5'} (${d.csat.answers})</p></div></div>
    <div class="card"><h3>${esc(tr('تقييمات ضعيفة تحتاج متابعة'))}</h3>${tbl([{ t: 'التاريخ', h: r => fdate(r.answered_at) }, { t: 'المرجع', h: r => `<span data-nt>${esc(r.ref_label || '')}</span>` }, { t: 'التقييم', h: r => (r.score ? '★'.repeat(r.score) : '') + (r.nps != null ? ` · NPS ${r.nps}` : '') },
      { t: 'التعليق', h: r => `<span class="small" data-nt>${esc(r.comment || '')}</span>` }, { t: '', h: r => `<button type="button" class="btn sm" data-fu="${r.id}">${esc(tr('تمت المتابعة'))}</button>` }], poor, { empty: 'لا توجد تقييمات ضعيفة بلا متابعة' })}</div>`;
  $('#cdd', page).onchange = e => location.hash = '#/csdash?d=' + e.target.value;
  $$('[data-fu]', page).forEach(x => x.onclick = () => modal(tr('متابعة التقييم'), field('ما تم مع العميل', '<textarea name="n" rows="3" required maxlength="1000"></textarea>'), { onOk: async f => { await db.rpc('cs_csat_followup', { p_id: x.dataset.fu, p_note: f.n }); route(); } }));
};

/* ---------- setup ---------- */
VIEWS['#/cssetup'] = async (page, arg, q) => {
  const b = await csBase(); if (!b || !b.me.admin) return csDeny(page);
  const tab = (q && q.get('t')) || 'general';
  const TABS = [['general', 'عام'], ['sla', 'مستوى الخدمة'], ['esc', 'التصعيد'], ['teams', 'الفرق'], ['cats', 'الفئات والحقول'], ['causes', 'الأسباب الجذرية'], ['macros', 'الردود الجاهزة']];
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('إعدادات خدمة العملاء'))}</h1></div></div><nav class="tabs ctabs" style="margin-bottom:12px;flex-wrap:wrap">${TABS.map(([k, t]) => `<a href="#/cssetup?t=${k}" class="${k === tab ? 'on' : ''}">${esc(tr(t))}</a>`).join('')}</nav><div id="csb"></div>`;
  const el = $('#csb', page), save = async (fn, args) => { await db.rpc(fn, args); toast(tr('تم الحفظ')); route(); };
  const yes = v => v ? '✓' : '—', kindSel = (n, v, blankT) => `<select name="${n}"><option value="">${esc(tr(blankT || 'الكل'))}</option>${Object.entries(TK_K).map(([k, x]) => opt(k, tr(x), v)).join('')}</select>`;
  const priSel = (n, v, blankT) => `<select name="${n}"><option value="">${esc(tr(blankT || 'الكل'))}</option>${Object.entries(TK_P).map(([k, [x]]) => opt(k, tr(x), v)).join('')}</select>`;
  const teamSel = (n, v, blankT) => `<select name="${n}"><option value="">${esc(tr(blankT || '—'))}</option>${b.teams.map(t => opt(t.id, LANG === 'en' && t.name_en || uN(t.name), v)).join('')}</select>`;
  const act = v => `<label class="row small" style="gap:6px"><input type="checkbox" name="active" style="width:auto" ${v === false ? '' : 'checked'}> ${esc(tr('مفعّل'))}</label>`;
  if (tab === 'general') {
    const [s0] = await db.get('cs_settings', { company_id: 'eq.' + S.cid }).catch(() => []), s = s0 || { use_hours: false, day_start: '08:00', day_end: '17:00', work_days: [0, 1, 2, 3, 4], auto_close_waiting_days: 7, auto_close_resolved_days: 3, reopen_days: 7, csat_auto: true, nps_on: false, reg_due_days: {} };
    el.innerHTML = `<div class="card"><form id="gsf" class="fg">
      <label class="row small wide" style="gap:6px"><input type="checkbox" name="use_hours" style="width:auto" ${s.use_hours ? 'checked' : ''}> ${esc(tr('احسب أهداف مستوى الخدمة بساعات العمل وأيامه (وتُستثنى إجازات المنشأة الرسمية)'))}</label>
      ${field('بداية الدوام', inp('day_start', String(s.day_start).slice(0, 5), 'type="time"'))}${field('نهاية الدوام', inp('day_end', String(s.day_end).slice(0, 5), 'type="time"'))}
      <div class="wide"><label>${esc(tr('أيام العمل'))}</label><div class="row" style="gap:10px;flex-wrap:wrap">${CS_DAYS.map((x, i) => `<label class="row small" style="gap:4px"><input type="checkbox" name="wd${i}" style="width:auto" ${s.work_days.includes(i) ? 'checked' : ''}> ${esc(tr(x))}</label>`).join('')}</div></div>
      ${field('إغلاق تلقائي بعد انتظار العميل (أيام، فارغ = لا)', inp('auto_close_waiting_days', s.auto_close_waiting_days == null ? '' : s.auto_close_waiting_days, 'type="number" min="1" max="90"'))}
      ${field('إغلاق تلقائي بعد الحل (أيام، فارغ = لا)', inp('auto_close_resolved_days', s.auto_close_resolved_days == null ? '' : s.auto_close_resolved_days, 'type="number" min="1" max="90"'))}
      ${field('يعيد العميل فتح التذكرة برده خلال (أيام)', inp('reopen_days', s.reopen_days, 'type="number" min="0" max="90"'))}
      <label class="row small wide" style="gap:6px"><input type="checkbox" name="csat_auto" style="width:auto" ${s.csat_auto ? 'checked' : ''}> ${esc(tr('أنشئ رابط تقييم الخدمة تلقائيا عند حل التذكرة (يظهر للعميل في بوابته)'))}</label>
      <label class="row small wide" style="gap:6px"><input type="checkbox" name="nps_on" style="width:auto" ${s.nps_on ? 'checked' : ''}> ${esc(tr('اسأل العميل أيضا: ما احتمال أن توصي بنا (0–10)؟'))}</label>
      <div class="wide"><label>${esc(tr('مهلة الرد على الشكاوى عبر الجهات (أيام، مهلة منشأتك بعد التحقق من الجهة)'))}</label><div class="fg">${Object.entries(REG_A).map(([k2, x]) => field(x, inp('rd_' + k2, (s.reg_due_days || {})[k2] || '', 'type="number" min="1" max="365"'))).join('')}</div></div>
      </form><button class="btn pri" id="gss">${esc(tr('حفظ'))}</button>
      <p class="small muted">${esc(tr('بلا سياسة مستوى خدمة تبقى «وقت الرد المستهدف» في إعداد بريد الدعم هدفا للرد الأول.'))}</p></div>`;
    $('#gss', el).onclick = () => { const f = formData($('#gsf', el)), rd = {}; Object.keys(REG_A).forEach(k2 => { if (f['rd_' + k2]) rd[k2] = String(f['rd_' + k2]); });
      save('cs_settings_set', { p_company: S.cid, p_doc: Object.assign(f, { work_days: CS_DAYS.map((x, i) => f['wd' + i] ? i : -1).filter(i => i >= 0), reg_due_days: rd }) }).catch(e => toast(e.message)); };
  } else if (tab === 'sla') {
    const ls = await db.get('cs_sla_policies', { company_id: 'eq.' + S.cid, order: 'created_at' });
    el.innerHTML = `<div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:8px"><p class="muted small" style="flex:1">${esc(tr('هدف رد وهدف حل بالساعات. تُطبَّق السياسة الأدق: عقد العميل، ثم العميل، ثم الفئة، ثم النوع، ثم الأولوية. تتوقف الساعة والتذكرة بانتظار العميل.'))}</p>
      <div class="row" style="gap:6px"><button class="btn sm" id="slr">${esc(tr('أعد احتساب التذاكر المفتوحة'))}</button><button class="btn pri" id="sln">+ ${esc(tr('سياسة'))}</button></div></div>
      ${tbl([{ t: 'السياسة', h: p => esc(uN(p.name)) }, { t: 'الأولوية', h: p => p.priority ? esc(tr(TK_P[p.priority][0])) : '—' }, { t: 'النوع', h: p => p.kind ? esc(tr(TK_K[p.kind])) : '—' }, { t: 'الفئة', h: p => esc(catName(b.cats, p.category_id) || '—') },
        { t: 'العميل', h: p => `<span data-nt>${esc((b.pm[p.party_id] || {}).name || '—')}</span>` }, { t: 'الرد (ساعة)', r: 1, h: p => +p.response_hours }, { t: 'الحل (ساعة)', r: 1, h: p => p.resolve_hours == null ? '—' : +p.resolve_hours }, { t: 'مفعّل', h: p => yes(p.active) }], ls, { empty: 'لا توجد سياسات', onRow: true, cards: true })}`;
    const form = p => modal(p ? uN(p.name) : tr('سياسة جديدة'), `<div class="fg">${field('الاسم', inp('name', p && p.name, 'required maxlength="100"'))}${field('الأولوية', priSel('priority', p && p.priority))}${field('النوع', kindSel('kind', p && p.kind))}
        ${field('الفئة', `<select name="category"><option value="">${esc(tr('الكل'))}</option>${catOpts(b.cats, p && p.category_id)}</select>`)}${field('العميل', `<select name="party">${none(p && p.party_id, tr('الكل'))}${b.ps.map(x => opt(x.id, uN(x.name), p && p.party_id)).join('')}</select>`)}
        ${field('هدف الرد الأول (ساعات)', inp('response_hours', p && +p.response_hours, 'type="number" min="0.25" step="0.25" required'))}${field('هدف الحل (ساعات)', inp('resolve_hours', p && p.resolve_hours != null ? +p.resolve_hours : '', 'type="number" min="0.25" step="0.25"'))}${act(p && p.active)}</div>`,
      { onOk: async f => save('cs_sla_save', { p_company: S.cid, p_id: p ? p.id : null, p_doc: f }) });
    $('#sln', el).onclick = () => form(null); bindRows(el, ls, form);
    $('#slr', el).onclick = async () => { const n = await db.rpc('cs_sla_reapply', { p_company: S.cid }); toast(arCount(n, 'تذكرة')); };
  } else if (tab === 'esc') {
    const ls = await db.get('cs_esc_rules', { company_id: 'eq.' + S.cid, order: 'sort,created_at' });
    const NT = { lead: 'قائد الفريق', assignee: 'المسؤول عن التذكرة', person: 'موظف محدد', none: 'بلا تنبيه' };
    el.innerHTML = `<div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:8px"><p class="muted small" style="flex:1">${esc(tr('قبل الهدف أو بعده بدقائق: تنبيه، ورفع الأولوية، والنقل لفريق أعلى. تعمل القاعدة مرة واحدة لكل تذكرة، وتُفحص كل 10 دقائق وعند فتح شاشة التذاكر.'))}</p><button class="btn pri" id="esn">+ ${esc(tr('قاعدة'))}</button></div>
      ${tbl([{ t: 'القاعدة', h: r => esc(uN(r.name)) }, { t: 'الهدف', h: r => esc(tr(r.metric === 'response' ? 'الرد' : 'الحل')) + ' ' + (r.offset_min < 0 ? esc(tr('قبله')) + ' ' + -r.offset_min : r.offset_min > 0 ? esc(tr('بعده')) + ' ' + r.offset_min : esc(tr('عنده'))) + (r.offset_min ? ' ' + esc(tr('دقيقة')) : '') },
        { t: 'التنبيه', h: r => esc(tr(NT[r.notify])) }, { t: 'رفع الأولوية', h: r => yes(r.raise_priority) }, { t: 'النقل إلى', h: r => csNm(b.tmm[r.to_team]) }, { t: 'مفعّل', h: r => yes(r.active) }], ls, { empty: 'لا توجد قواعد', onRow: true, cards: true })}`;
    const form = r => modal(r ? uN(r.name) : tr('قاعدة تصعيد'), `<div class="fg">${field('الاسم', inp('name', r && r.name, 'required maxlength="100"'))}${field('الهدف', `<select name="metric">${opt('resolve', tr('الحل'), r && r.metric)}${opt('response', tr('الرد الأول'), r && r.metric)}</select>`)}
        ${field('بالدقائق (سالب = قبل الهدف)', inp('offset_min', r ? r.offset_min : -60, 'type="number" min="-10080" max="10080"'))}${field('للأولوية', priSel('priority', r && r.priority))}${field('لتذاكر الفريق', teamSel('team', r && r.team_id, 'الكل'))}
        ${field('نبّه', `<select name="notify">${Object.entries(NT).map(([k, x]) => opt(k, tr(x), r ? r.notify : 'lead')).join('')}</select>`)}${field('الموظف (إن كان محددا)', `<select name="notify_emp"><option value="">—</option>${pplOpts(b.ppl, r && r.notify_emp)}</select>`)}
        <label class="row small" style="gap:6px"><input type="checkbox" name="raise" style="width:auto" ${r && r.raise_priority ? 'checked' : ''}> ${esc(tr('ارفع الأولوية درجة'))}</label>${field('انقل إلى فريق', teamSel('to_team', r && r.to_team, 'لا'))}${act(r && r.active)}</div>`,
      { onOk: async f => save('cs_esc_save', { p_company: S.cid, p_id: r ? r.id : null, p_doc: f }) });
    $('#esn', el).onclick = () => form(null); bindRows(el, ls, form);
  } else if (tab === 'teams') {
    const mem = await db.get('cs_team_members', { company_id: 'eq.' + S.cid }).catch(() => []);
    el.innerHTML = `<div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:8px"><p class="muted small" style="flex:1">${esc(tr('توجَّه التذكرة لأدق فريق يطابق نوعها وفئتها ولغة العميل ومنطقته وفئة الصنف وفرعه، ثم تُسند لعضو: من يطابق مهاراته أولا، ثم بالتناوب أو للأقل تذاكر مفتوحة، ويُتخطى من بلغ حده.'))}</p><button class="btn pri" id="tmn">+ ${esc(tr('فريق'))}</button></div>
      ${tbl([{ t: 'الفريق', h: t => escN(t.name, t.name_en) }, { t: 'القائد', h: t => csNm(b.em[t.lead_emp]) }, { t: 'التوزيع', h: t => esc(tr(CS_MODE[t.assign_mode])) },
        { t: 'يستقبل', h: t => esc([t.kinds.map(k => tr(TK_K[k])).join('، '), t.languages.map(l => tr(CS_LANG[l] || l)).join('، '), t.regions.join('، '), t.item_categories.join('، '), t.category_ids.map(c => catName(b.cats, c)).join('، ')].filter(Boolean).join(' · ') || tr('الكل')) },
        { t: 'الأعضاء', r: 1, h: t => mem.filter(m => m.team_id === t.id && m.active).length }, { t: 'مفعّل', h: t => yes(t.active) }], b.teams, { empty: 'لا توجد فرق', onRow: true, cards: true })}`;
    const form = t => { const ms = mem.filter(m => t && m.team_id === t.id), mm = {}; ms.forEach(m => mm[m.employee_id] = m);
      const d = modal(t ? uN(t.name) : tr('فريق جديد'), `<div class="fg">${field('الاسم', inp('name', t && t.name, 'required maxlength="100"'))}${field('الاسم بالإنجليزية', inp('name_en', t && t.name_en, 'maxlength="100" dir="ltr"'))}
          ${field('القائد', `<select name="lead"><option value="">—</option>${pplOpts(b.ppl, t && t.lead_emp)}</select>`)}${field('التوزيع', `<select name="mode">${Object.entries(CS_MODE).map(([k, x]) => opt(k, tr(x), t ? t.assign_mode : 'round_robin')).join('')}</select>`)}
          ${field('الأنواع (فارغ = الكل)', `<select name="kinds" multiple size="3">${Object.entries(TK_K).map(([k, x]) => `<option value="${k}" ${t && t.kinds.includes(k) ? 'selected' : ''}>${esc(tr(x))}</option>`).join('')}</select>`)}
          ${field('الفئات (فارغ = الكل)', `<select name="cats" multiple size="3">${b.cats.map(c => `<option value="${c.id}" ${t && t.category_ids.includes(c.id) ? 'selected' : ''}>${esc(catName(b.cats, c.id))}</option>`).join('')}</select>`)}
          ${field('لغات العملاء (فارغ = الكل)', `<select name="langs" multiple size="3">${Object.entries(CS_LANG).map(([k, x]) => `<option value="${k}" ${t && t.languages.includes(k) ? 'selected' : ''}>${esc(tr(x))}</option>`).join('')}</select>`)}
          ${field('المناطق أو المدن (مفصولة بفواصل)', inp('regions', t ? t.regions.join('، ') : '', 'maxlength="400"'))}${field('فئات الأصناف (مفصولة بفواصل)', inp('icats', t ? t.item_categories.join('، ') : '', 'maxlength="400"'))}
          ${field('الترتيب', inp('sort', t ? t.sort : 100, 'type="number"'))}${act(t && t.active)}</div>
        <h3>${esc(tr('الأعضاء'))}</h3><div class="small muted">${esc(tr('المهارات كلمات مثل: en، شاشات، فواتير. حد التذاكر المفتوحة فارغ = بلا حد.'))}</div>
        <div data-lf>${b.ppl.map(e => `<div class="row" style="gap:6px;flex-wrap:wrap;border-bottom:1px solid var(--line);padding:4px 0"><label class="row small" style="gap:4px;min-width:180px"><input type="checkbox" data-me="${e.id}" style="width:auto" ${mm[e.id] && mm[e.id].active ? 'checked' : ''}> ${escN(e.name, e.name_en)}</label>
          <input data-ms="${e.id}" value="${esc(mm[e.id] ? mm[e.id].skills.join('، ') : '')}" placeholder="${esc(tr('المهارات'))}" aria-label="${esc(tr('المهارات'))}" style="max-width:220px"><input data-mx="${e.id}" type="number" min="1" value="${mm[e.id] && mm[e.id].max_open || ''}" placeholder="${esc(tr('الحد'))}" aria-label="${esc(tr('حد التذاكر المفتوحة'))}" style="max-width:90px"></div>`).join('')}</div>`,
        { wide: true, onOk: async (f, dd) => { const sel = n => [...$(`[name="${n}"]`, dd).selectedOptions].map(o => o.value), split = v => String(v || '').split(/[,،]/).map(x => x.trim()).filter(Boolean);
          const members = $$('[data-me]', dd).filter(c => c.checked || mm[c.dataset.me]).map(c => ({ emp: c.dataset.me, active: c.checked, skills: split($(`[data-ms="${c.dataset.me}"]`, dd).value), max_open: $(`[data-mx="${c.dataset.me}"]`, dd).value || null }));
          await save('cs_team_save', { p_company: S.cid, p_id: t ? t.id : null, p_doc: { name: f.name, name_en: f.name_en, lead: f.lead || null, mode: f.mode, kinds: sel('kinds'), category_ids: sel('cats'), languages: sel('langs'),
            regions: split(f.regions), item_categories: split(f.icats), sort: f.sort, active: !!f.active, members } }); } }); };
    $('#tmn', el).onclick = () => form(null); bindRows(el, b.teams, form);
  } else if (tab === 'cats') {
    const ls = b.cats.filter(c => !c.parent_id).flatMap(c => [c, ...b.cats.filter(s => s.parent_id === c.id)]);
    el.innerHTML = `<div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:8px"><p class="muted small" style="flex:1">${esc(tr('فئات رئيسية وفرعية، لكل فئة نوع وأولوية وفريق افتراضي وحقول خاصة يعبئها الموظف عند فتح التذكرة.'))}</p><button class="btn pri" id="ctn">+ ${esc(tr('فئة'))}</button></div>
      ${tbl([{ t: 'الفئة', h: c => (c.parent_id ? '— ' : '') + escN(c.name, c.name_en) }, { t: 'النوع', h: c => c.kind ? esc(tr(TK_K[c.kind])) : '—' }, { t: 'الأولوية', h: c => c.priority ? esc(tr(TK_P[c.priority][0])) : '—' },
        { t: 'الفريق', h: c => csNm(b.tmm[c.team_id]) }, { t: 'الحقول', h: c => esc(c.fields.map(f => uN(f.label)).join('، ') || '—') }, { t: 'مفعّل', h: c => yes(c.active) }], ls, { empty: 'لا توجد فئات', onRow: true, cards: true })}`;
    const form = c => { let fs = c ? c.fields.map(x => Object.assign({}, x)) : [];
      const d = modal(c ? uN(c.name) : tr('فئة جديدة'), `<div class="fg" id="ctf">${field('الاسم', inp('name', c && c.name, 'required maxlength="100"'))}${field('الاسم بالإنجليزية', inp('name_en', c && c.name_en, 'maxlength="100" dir="ltr"'))}
          ${field('الفئة الرئيسية', `<select name="parent"><option value="">${esc(tr('بلا (رئيسية)'))}</option>${b.cats.filter(x => !x.parent_id && (!c || x.id !== c.id)).map(x => opt(x.id, uN(x.name), c && c.parent_id)).join('')}</select>`)}
          ${field('النوع', kindSel('kind', c && c.kind, '—'))}${field('الأولوية', priSel('priority', c && c.priority, '—'))}${field('الفريق', teamSel('team', c && c.team_id))}${field('الترتيب', inp('sort', c ? c.sort : 100, 'type="number"'))}${act(c && c.active)}</div>
        <h3>${esc(tr('الحقول'))}</h3><div id="ctfs"></div><button type="button" class="btn sm" id="ctfa">+ ${esc(tr('حقل'))}</button>`,
        { wide: true, onOk: async (f, dd) => { await save('cs_category_save', { p_company: S.cid, p_id: c ? c.id : null, p_doc: Object.assign(f, { active: !!f.active, fields: fs.map(x => Object.assign(x, { options: String(x.optTxt != null ? x.optTxt : (x.options || []).join('، ')).split(/[,،]/).map(y => y.trim()).filter(Boolean) })) }) }); } });
      const draw = () => { $('#ctfs', d).innerHTML = fs.map((x, i) => `<div class="row" style="gap:6px;flex-wrap:wrap;border-bottom:1px solid var(--line);padding:4px 0"><input data-fk="${i}" value="${esc(x.key || '')}" placeholder="key" dir="ltr" aria-label="${esc(tr('رمز الحقل'))}" style="max-width:120px">
          <input data-fl="${i}" value="${esc(x.label || '')}" placeholder="${esc(tr('اسم الحقل'))}" aria-label="${esc(tr('اسم الحقل'))}" style="max-width:180px"><select data-ft="${i}" style="width:auto" aria-label="${esc(tr('نوع الحقل'))}">${Object.entries(CS_FT).map(([k, t]) => opt(k, tr(t), x.type || 'text')).join('')}</select>
          <input data-fo="${i}" value="${esc(x.optTxt != null ? x.optTxt : (x.options || []).join('، '))}" placeholder="${esc(tr('الخيارات مفصولة بفواصل'))}" aria-label="${esc(tr('الخيارات'))}" style="max-width:200px"><label class="row small" style="gap:4px"><input type="checkbox" data-fr="${i}" style="width:auto" ${x.required ? 'checked' : ''}> ${esc(tr('مطلوب'))}</label>
          <button type="button" class="btn sm" data-fd="${i}">×</button></div>`).join('');
        $$('[data-fk]', d).forEach(e => e.oninput = () => fs[+e.dataset.fk].key = e.value.trim()); $$('[data-fl]', d).forEach(e => e.oninput = () => fs[+e.dataset.fl].label = e.value);
        $$('[data-ft]', d).forEach(e => e.onchange = () => fs[+e.dataset.ft].type = e.value); $$('[data-fo]', d).forEach(e => e.oninput = () => fs[+e.dataset.fo].optTxt = e.value);
        $$('[data-fr]', d).forEach(e => e.onchange = () => fs[+e.dataset.fr].required = e.checked); $$('[data-fd]', d).forEach(e => e.onclick = () => { fs.splice(+e.dataset.fd, 1); draw(); }); };
      $('#ctfa', d).onclick = () => { fs.push({ key: '', label: '', type: 'text', required: false }); draw(); }; draw(); };
    $('#ctn', el).onclick = () => form(null); bindRows(el, ls, form);
  } else if (tab === 'causes') {
    const ls = await db.get('cs_root_causes', { company_id: 'eq.' + S.cid, order: 'name' });
    el.innerHTML = `<div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:8px"><p class="muted small" style="flex:1">${esc(tr('عند وجود أسباب جذرية لا تُغلق الشكوى دون سببها، ويظهر توزيعها في لوحة خدمة العملاء.'))}</p><button class="btn pri" id="rcn">+ ${esc(tr('سبب'))}</button></div>
      ${tbl([{ t: 'السبب', h: r => escN(r.name, r.name_en) }, { t: 'مفعّل', h: r => yes(r.active) }], ls, { empty: 'لا توجد أسباب', onRow: true })}`;
    const form = r => modal(r ? uN(r.name) : tr('سبب جذري'), `<div class="fg">${field('الاسم', inp('name', r && r.name, 'required maxlength="100"'))}${field('الاسم بالإنجليزية', inp('name_en', r && r.name_en, 'maxlength="100" dir="ltr"'))}${act(r && r.active)}</div>`,
      { onOk: async f => save('cs_root_cause_save', { p_company: S.cid, p_id: r ? r.id : null, p_name: f.name, p_name_en: f.name_en, p_active: !!f.active }) });
    $('#rcn', el).onclick = () => form(null); bindRows(el, ls, form);
  } else if (tab === 'macros') {
    const ls = await db.get('cs_macros', { company_id: 'eq.' + S.cid, order: 'name' });
    el.innerHTML = `<div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:8px"><p class="muted small" style="flex:1">${esc(tr('متغيرات النص'))}: <span dir="ltr">{customer} {ticket} {subject} {agent} {company}</span> — ${esc(tr('ويمكن أن يغيّر الرد الجاهز الحالة والأولوية عند إرساله.'))}</p><button class="btn pri" id="mcn">+ ${esc(tr('رد جاهز'))}</button></div>
      ${tbl([{ t: 'الاسم', h: m => esc(uN(m.name)) }, { t: 'النص', h: m => `<span class="small">${esc(uT(m.body.slice(0, 100)))}</span>` }, { t: 'الحالة بعده', h: m => m.set_status ? esc(tr(TK_S[m.set_status][0])) : '—' },
        { t: 'الفريق', h: m => csNm(b.tmm[m.team_id]) }, { t: 'الاستخدام', r: 1, h: m => m.uses }, { t: 'مفعّل', h: m => yes(m.active) }], ls, { empty: 'لا توجد ردود جاهزة', onRow: true, cards: true })}`;
    const form = m => modal(m ? uN(m.name) : tr('رد جاهز'), `<div class="fg">${field('الاسم', inp('name', m && m.name, 'required maxlength="100"'))}${field('للفريق', teamSel('team', m && m.team_id, 'الكل'))}
        ${field('النص', `<textarea name="body" rows="5" required maxlength="5000">${esc(m && m.body || '')}</textarea>`, 'wide')}<label class="row small" style="gap:6px"><input type="checkbox" name="internal" style="width:auto" ${m && m.internal ? 'checked' : ''}> ${esc(tr('ملاحظة داخلية'))}</label>
        ${field('الحالة بعد الإرسال', `<select name="status"><option value="">${esc(tr('بلا تغيير'))}</option>${['open', 'waiting', 'resolved', 'closed'].map(k => opt(k, tr(TK_S[k][0]), m && m.set_status)).join('')}</select>`)}${field('الأولوية', priSel('priority', m && m.set_priority, 'بلا تغيير'))}${act(m && m.active)}</div>`,
      { onOk: async f => save('cs_macro_save', { p_company: S.cid, p_id: m ? m.id : null, p_doc: Object.assign(f, { internal: !!f.internal, active: !!f.active }) }) });
    $('#mcn', el).onclick = () => form(null); bindRows(el, ls, form);
  }
};

// the bell (core.js loadNotifs)
async function csNotifs(add, safe) {
  if (!S.csTeam && !can('sales')) return;
  const a = await safe(db.rpc('cs_alerts', { p_company: S.cid })); if (!a) return;
  if (a.escalated) add(a.escalated + ' ' + tr('تذاكر عملاء صُعّدت إليك'), '#/tickets?s=active', { hot: 1 });
  if (a.mine_new) add(a.mine_new + ' ' + tr('تذاكر أُسندت إليك ولم يُرد عليها'), '#/tickets?s=mine', { hot: 1 });   // 0371
  if (a.mine_due) add(a.mine_due + ' ' + tr('من تذاكرك تقترب من هدفها أو تجاوزته'), '#/tickets?s=mine', { hot: 1 });
  if (a.breached) add(a.breached + ' ' + tr('تذاكر عملاء تجاوزت هدف الرد أو الحل'), '#/tickets?s=late', { hot: 1 });
  if (a.poor_csat) add(a.poor_csat + ' ' + tr('تقييمات عملاء ضعيفة تحتاج متابعة'), '#/csdash', { hot: 1 });
  if (a.reg_due) add(a.reg_due + ' ' + tr('شكاوى عبر الجهات يحل موعد الرد عليها'), '#/complaints', { hot: 1 });
}
