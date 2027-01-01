'use strict';
/* ===== 0330: administrative services, group B — referral chains on letters and the department report, the QR check of printed
   letters (public page #/v/<token>), buildings / offices / seats, utility bills per site, and the fleet: ride requests, the
   schedule, the trip log, traffic fines (the employee's written agreement before any deduction, Labor Law Art. 92) and accidents
   with insurance claims. Figures: admin30pure.js (ADM30). Menu entries: admin8.js admNav / admNavEmp. ===== */
const a3Fleet = () => has('owner', 'admin', 'hr', 'finance') || can('hr_cdocs');
const a3Util = () => (typeof admDesk === 'function' && admDesk()) || has('finance');
const a3T = ts => ts ? `<span class="num">${esc(ADM30.riyadh(ts))}</span>` : '';
const a3Now = () => ADM30.riyadh(Date.now()).replace(' ', 'T');
const a3No = page => { page.innerHTML = `<div class="err">${esc(tr('غير مصرح'))}</div>`; };
const a3Seg = (base, cur, tabs) => `<div class="seg" style="margin-bottom:10px">${tabs.map(([k, t]) => `<a class="${cur === k ? 'on' : ''}" href="${base}?t=${k}">${esc(tr(t))}</a>`).join('')}</div>`;
const a3Act = (root, sel, fn) => { const b = $(sel, root); if (b) b.onclick = () => Promise.resolve().then(fn).catch(e => toast(e.message)); };
const A3_TRIP = { requested: ['بانتظار القرار', 'wait'], approved: ['معتمدة بلا سيارة', 'info'], rejected: ['مرفوضة', 'bad'], assigned: ['جاهزة', 'info'], started: ['في الطريق', 'info'], done: ['انتهت', 'ok'], cancelled: ['ملغاة', ''] };
const A3_FINE = { open: ['بانتظار القرار', 'wait'], company: ['على المنشأة', 'info'], paid: ['مسددة', 'ok'], waiting: ['بانتظار موافقة الموظف', 'wait'], agreed: ['وافق الموظف', 'info'],
  deducting: ['تُخصم من الراتب', 'ok'], objected: ['اعترض الموظف', 'bad'], void: ['ملغاة', ''] };
const A3_CLAIM = { none: ['لا مطالبة', ''], filed: ['مقدمة لشركة التأمين', 'wait'], approved: ['معتمدة', 'info'], rejected: ['مرفوضة', 'bad'], paid: ['استُلم التعويض', 'ok'] };
const A3_FAULT = { unknown: 'لم يحدد بعد', ours: 'على سائقنا', other: 'على الطرف الآخر', shared: 'مشترك', none: 'لا خطأ على أحد' };
const A3_UK = { electricity: 'كهرباء', water: 'مياه', telecom: 'هاتف واتصالات', internet: 'إنترنت', gas: 'غاز', other: 'أخرى' };
const A3_UNIT = { kwh: 'kWh', m3: 'm³', gb: 'GB', min: 'min', l: 'L', other: '—' };
const A3_SITE = { building: 'مبنى', site: 'موقع عمل', warehouse: 'مستودع', housing: 'سكن عمال', other: 'أخرى' };
const A3_SPACE = { office: 'مكتب', desk: 'مقعد في مكتب مفتوح', room: 'غرفة', hall: 'صالة', store: 'مخزن', other: 'أخرى' };
const a3Emps = () => db.get('employees', { company_id: 'eq.' + S.cid, select: 'id,full_name,emp_no,branch_id', or: '(end_date.is.null,end_date.gte.' + today() + ')', order: 'full_name' }).catch(() => []);

/* ---------------- the bell ---------------- */
async function adm30Notifs(add, safe) {
  const rf = await safe(db.rpc('my_corr_refs', { p_company: S.cid }));
  if ((rf || []).length) add((rf || []).length + ' ' + tr('معاملات محالة إليك'), '#/myservices', (rf || []).some(r => r.late) ? { hot: 1 } : undefined);
  if (S.emp) {
    const [fi, tr_] = await Promise.all([safe(db.get('fleet_fines', { emp_id: 'eq.' + S.emp, status: 'eq.decided', bearer: 'eq.employee', emp_answer: 'is.null', select: 'id' })),
      safe(db.get('fleet_trips', { driver_id: 'eq.' + S.emp, status: 'in.(assigned,started)', select: 'id,depart_at', order: 'depart_at', limit: 20 }))]);
    if ((fi || []).length) add(tr('مخالفة مرورية تنتظر ردك'), '#/myservices', { hot: 1 });
    const soon = (tr_ || []).filter(t => Date.parse(t.depart_at) < Date.now() + 864e5); if (soon.length) add(soon.length + ' ' + tr('رحلات عليك قيادتها خلال يوم'), '#/myservices');
  }
  if (a3Fleet()) { const q = await safe(db.get('fleet_trips', { company_id: 'eq.' + S.cid, status: 'in.(requested,approved)', select: 'id', limit: 100 })); if ((q || []).length) add((q || []).length + ' ' + tr('طلبات سيارة بانتظار القرار أو السيارة'), '#/fleet'); }
}

/* ---------------- 1. referrals inside a letter (corrOpen calls it) ---------------- */
async function corrRefsHook(x, picks, d) {
  const refs = await db.get('corr_refs', { item_id: 'eq.' + x.id, order: 'created_at' }).catch(() => []);
  const me = S.session && S.session.user && S.session.user.id, mine = refs.find(r => r.to_user === me && r.status === 'open');
  const canRefer = ['open', 'draft'].includes(x.status) && (admDesk() || x.assignee === me || !!mine);
  const st = { open: ['عنده الآن', 'wait'], answered: ['أجاب', 'ok'], passed: ['أحالها', 'info'], cancelled: ['انتهت المعاملة', ''] };
  const box = document.createElement('div'); box.id = 'crrf';
  box.innerHTML = `<h3>${esc(tr('مسار الإحالة'))}</h3>${refs.length ? `<ol class="small" style="padding-inline-start:18px;margin:4px 0">${refs.map(r => `<li style="margin-bottom:4px"><b data-nt>${esc(r.from_name || '')}</b> ← <b data-nt>${esc(r.to_name || '')}</b> · ${a3T(r.created_at)}
      ${r.due ? ' · ' + esc(tr('الرد قبل')) + ' <span class="' + (r.status === 'open' && r.due < today() ? 'bad' : '') + '">' + fdate(r.due) + '</span>' : ''} ${admB(st, r.status)}
      ${r.note ? `<div class="muted">${esc(tr('التأشيرة'))}: <span data-nt>${esc(r.note)}</span></div>` : ''}${r.reply ? `<div>${esc(tr('الرد'))}: <span data-nt>${esc(r.reply)}</span></div>` : ''}</li>`).join('')}</ol>` : `<p class="small muted">${esc(tr('لم تُحل بعد'))}</p>`}
    <div class="row" style="gap:6px;flex-wrap:wrap">${canRefer ? `<button type="button" class="btn sm" id="crrfn">${esc(tr('إحالة'))}</button>` : ''}${mine ? `<button type="button" class="btn sm pri" id="crrfa">${esc(tr('الرد على الإحالة'))}</button>` : ''}</div>`;
  const anchor = $('#merr', d); if (anchor) anchor.before(box); else $('.db', d).appendChild(box);
  a3Act(box, '#crrfn', () => modal(tr('إحالة المعاملة'), `<div class="fg">
      ${field('إلى إدارة (مديرها)', `<select name="dept"><option value="">—</option>${(picks.deps || []).map(p => opt(p.id, (LANG === 'en' && p.name_en) || uN(p.name))).join('')}</select>`)}
      ${field('أو إلى شخص', `<select name="to"><option value="">—</option>${(picks.people || []).filter(p => p.user_id !== me).map(p => opt(p.user_id, uN(p.name))).join('')}</select>`)}
      ${field('الرد مطلوب قبل', inp('due', '', 'type="date" min="' + today() + '"'))}${field('التأشيرة', `<textarea name="note" rows="3" maxlength="1000" placeholder="${esc(tr('مثال: للاطلاع والإفادة، أو للرد خلال أسبوع'))}"></textarea>`, 'wide')}</div>`,
    { ok: 'إحالة', onOk: async f => { if (!f.dept && !f.to) throw new Error(tr('اختر إدارة أو شخصا')); await db.rpc('corr_refer', { p_item: x.id, p: f }); toast(tr('أُحيلت')); route(); } }));
  a3Act(box, '#crrfa', () => modal(tr('الرد على الإحالة'), field('ردك أو ما تم', `<textarea name="r" rows="4" maxlength="2000" required></textarea>`, 'wide'),
    { ok: 'إرسال', onOk: async f => { await db.rpc('corr_ref_answer', { p_ref: mine.id, p_reply: f.r }); toast(tr('أُرسل الرد')); route(); } }));
}

/* ---------------- 2. open and late letters per department ---------------- */
VIEWS['#/corrrep'] = async (page, arg, q) => {
  if (!admDesk()) return a3No(page);
  const from = (q && q.get('f')) || today().slice(0, 4) + '-01-01', to = (q && q.get('to')) || today();
  const r = await db.rpc('corr_dept_report', { p_company: S.cid, p_from: from, p_to: to });
  const tot = k => r.depts.reduce((s, x) => s + (+x[k] || 0), 0);
  page.innerHTML = `<div class="head"><div><a href="#/corr" class="small back">${esc(tr('رجوع'))}</a><h1>${esc(tr('تقرير المعاملات المفتوحة والمتأخرة'))}</h1><div class="muted small">${esc(tr('لكل إدارة ولكل شخص: المفتوح والمتأخر عن موعد الرد والإحالات المتأخرة ومتوسط أيام الإنجاز.'))}</div></div>
      <div class="row"><button class="btn" id="crrx">${esc(tr('تصدير وطباعة'))}</button></div></div>
    <form id="crrq" class="row" style="gap:6px;margin-bottom:10px">${field('من', inp('f', from, 'type="date"'))}${field('إلى', inp('to', to, 'type="date"'))}<button class="btn" style="align-self:end">${esc(tr('عرض'))}</button></form>
    <div id="crrb"><div class="grid"><div class="card kpi"><div class="muted small">${esc(tr('مفتوحة'))}</div><div class="v num">${tot('open')}</div></div><div class="card kpi"><div class="muted small">${esc(tr('متأخرة الرد'))}</div><div class="v num ${tot('late') ? 'bad' : ''}">${tot('late')}</div></div>
      <div class="card kpi"><div class="muted small">${esc(tr('إحالات متأخرة'))}</div><div class="v num">${tot('late_refs')}</div></div><div class="card kpi"><div class="muted small">${esc(tr('منتهية'))}</div><div class="v num">${tot('closed')}</div></div></div>
    <div class="card"><h2>${esc(tr('حسب الإدارة'))}</h2>${tbl([{ t: 'الإدارة', h: x => esc(x.dept ? ((LANG === 'en' && x.name_en) || uN(x.name)) : tr('بدون إدارة')) }, { t: 'الكل', r: 1, h: x => `<span class="num">${x.total}</span>` },
      { t: 'مفتوحة', r: 1, h: x => `<span class="num">${x.open}</span>` }, { t: 'متأخرة الرد', r: 1, h: x => `<span class="num ${+x.late ? 'bad' : ''}">${x.late}</span>` }, { t: 'إحالات متأخرة', r: 1, h: x => `<span class="num">${x.late_refs}</span>` },
      { t: 'منتهية', r: 1, h: x => `<span class="num">${x.closed}</span>` }, { t: 'متوسط أيام الإنجاز', r: 1, h: x => x.avg_days == null ? '—' : `<span class="num">${x.avg_days}</span>` }], r.depts, { empty: 'لا توجد معاملات في الفترة', page: false })}</div>
    <div class="card"><h2>${esc(tr('حسب الشخص'))}</h2>${tbl([{ t: 'المحال إليه', h: x => `<span data-nt>${esc(x.name)}</span>` }, { t: 'مفتوحة', r: 1, h: x => `<span class="num">${x.open}</span>` }, { t: 'متأخرة الرد', r: 1, h: x => `<span class="num ${+x.late ? 'bad' : ''}">${x.late}</span>` }], r.people, { empty: 'لا توجد معاملات مفتوحة', page: false })}</div>
    <div class="card"><h2>${esc(tr('المتأخرة عن موعد الرد'))}</h2><div id="crrl">${tbl([{ t: 'الرقم', h: x => `<span class="num">${esc(x.no || '—')}</span>` }, { t: 'الجهة', h: x => `<span data-nt>${esc(x.party)}</span>` }, { t: 'الموضوع', h: x => x.subject ? `<span data-nt>${esc(x.subject)}</span>` : `<span class="badge bad">${esc(tr('سري'))}</span>` },
      { t: 'الرد قبل', h: x => fdate(x.due) }, { t: 'أيام التأخر', r: 1, h: x => `<span class="num bad">${x.days}</span>` }, { t: 'عند', h: x => `<span data-nt>${esc(x.assignee)}</span>` }], r.late_rows, { empty: 'لا توجد معاملات متأخرة', onRow: true })}</div></div></div>`;
  $('#crrq', page).onsubmit = e => { e.preventDefault(); const f = formData(e.target); location.hash = '#/corrrep?f=' + f.f + '&to=' + f.to; };
  a3Act(page, '#crrx', () => exportMenu($('#crrb', page), 'corr-report', tr('تقرير المعاملات المفتوحة والمتأخرة')));
  if (typeof corrOpen === 'function') { const [deps, people] = await Promise.all([db.get('departments', { company_id: 'eq.' + S.cid, select: 'id,name,name_en', order: 'name' }).catch(() => []), db.rpc('chat_people', { p_company: S.cid }).catch(() => [])]);
    bindRows($('#crrl', page), r.late_rows, x => corrOpen(x.id, { deps, brs: [], people })); }
};

/* ---------------- 3. the QR on printed letters and the public check ---------------- */
const verifyUrl = tok => location.origin + location.pathname + '#/v/' + tok;
// the code and a line telling the reader how to check (in the letter's own language)
function verifyQr(tok, en, px) {
  if (!tok || typeof QR === 'undefined') return '';
  let svg = ''; try { svg = QR.svg(verifyUrl(tok), px || 74); } catch (e) { return ''; }
  return `<div class="vqr" style="display:flex;align-items:center;gap:6px;font-size:7.5pt;line-height:1.4;color:#444">${svg}<span>${en ? 'Scan to confirm this letter was issued by the company and still stands.' : 'امسح الرمز للتأكد أن المنشأة أصدرت هذا الخطاب وأنه قائم.'}</span></div>`;
}
const verifyToken = () => (location.hash.match(/^#\/v\/([0-9a-f]{32})$/i) || [])[1];
const A3_LK = { salary: 'تعريف بالراتب', service: 'شهادة خدمة', employment: 'خطاب تعريف', embassy: 'خطاب للسفارة', bank: 'خطاب للبنك' };
async function verifyView(token, into) {
  const app = into || $('#app') || document.body;
  app.innerHTML = `<div class="${into ? '' : 'auth'}"><div class="card" style="max-width:560px;margin:16px auto"><div id="vfy" class="muted">${esc(tr('جارٍ التحميل…'))}</div></div></div>`;
  let r = null; try { r = await db.rpc('doc_verify', { p_token: token }); } catch (e) { r = null; }
  const box = $('#vfy');
  if (!r || !r.ok) { box.innerHTML = `<h2 class="bad">${esc(tr('لم نجد خطابا بهذا الرمز'))}</h2><p>${esc(tr('قد يكون الرمز منسوخا أو الخطاب غير صادر من وعد. تواصل مع المنشأة مباشرة.'))}</p>`; return; }
  const ok = r.status === 'valid', row = (k, v) => v == null || v === '' ? '' : `<tr><th style="text-align:start;padding:4px 8px">${esc(tr(k))}</th><td data-nt>${v}</td></tr>`;
  box.className = ''; box.innerHTML = `<h2 class="${ok ? 'ok' : 'bad'}" style="margin-top:0">${esc(tr(ok ? 'خطاب صحيح صادر من المنشأة' : r.status === 'revoked' ? 'سحبت المنشأة هذا الخطاب' : 'أُلغي هذا الخطاب'))}</h2>
    <table class="small" style="width:100%"><tbody>${row('المنشأة', esc(r.company))}${row('نوع الخطاب', esc(r.type === 'letter' ? tr(A3_LK[r.kind] || 'خطاب') : tr('خطاب صادر')))}${row('الرقم', `<span class="num">${esc(r.no)}</span>`)}
      ${row('التاريخ', `<span class="num">${esc(String(r.date).slice(0, 10))}</span> <span class="num">(${esc(hijriNum(r.date))})</span>`)}${row('الموظف', esc(uN(r.name) || ''))}${row('المسمى الوظيفي', esc(uN(r.job) || ''))}
      ${row('آخر أربعة أرقام من الهوية', r.id4 ? `<span class="num">${esc(r.id4)}</span>` : '')}${row('إجمالي الراتب الشهري', r.gross != null ? money(r.gross) : '')}${row('موجه إلى', esc(r.addressee || uT(r.party) || ''))}
      ${row('الموضوع', esc(uT(r.subject) || ''))}${row('الموقّع', esc([r.signed_name, r.signed_title].filter(Boolean).join(' · ')))}${r.revoked_at ? row('تاريخ السحب', `<span class="num">${esc(ADM30.riyadh(r.revoked_at))}</span>`) : ''}</tbody></table>
    <p class="small muted">${esc(tr('قارن هذه البيانات بالخطاب الذي بين يديك: أي اختلاف يعني أن الخطاب عُدّل بعد صدوره.'))}</p>`;
}
// a signed-in user who opens a check link inside the system sees it in the page
VIEWS['#/v'] = async (page, tok) => verifyView(tok, page);
// HR withdraws a letter (the letter page calls it): its QR then shows it as withdrawn
async function letterRevoke(l) {
  modal(tr('سحب الخطاب'), `<p class="small">${esc(tr('يبقى الخطاب في السجل، ومن يمسح رمزه يرى أنه مسحوب.'))}</p>` + field('السبب', inp('n', '', 'required maxlength="300"'), 'wide'),
    { ok: 'سحب', onOk: async f => { await db.rpc('letter_revoke', { p_id: l.id, p_reason: f.n }); toast(tr('سُحب الخطاب')); route(); } });
}

/* ---------------- 4. my administrative services (every employee) ---------------- */
VIEWS['#/myservices'] = async page => {
  const [seat, refs, trips, fines] = await Promise.all([db.rpc('my_seat', { p_company: S.cid }).catch(() => null), db.rpc('my_corr_refs', { p_company: S.cid }).catch(() => []),
    db.rpc('my_trips', { p_company: S.cid }).catch(() => []), S.emp ? db.get('fleet_fines', { emp_id: 'eq.' + S.emp, order: 'violated_at.desc', limit: 30 }).catch(() => []) : []]);
  const mine = trips.filter(t => t.mine), drive = trips.filter(t => t.driving);
  const tripCols = [{ t: 'الرقم', h: t => `<span class="num">${esc(t.no)}</span>` }, { t: 'الانطلاق', h: t => a3T(t.depart_at) }, { t: 'من', h: t => `<span data-nt>${esc(t.from_place)}</span>` }, { t: 'إلى', h: t => `<span data-nt>${esc(t.to_place)}</span>` }, { t: 'الحالة', h: t => admB(A3_TRIP, t.status) }];
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('خدماتي الإدارية'))}</h1><div class="muted small">${esc(tr('مكان جلوسك، وطلب سيارة أو مشوار، والرحلات التي تقودها، والمخالفات المنسوبة إليك، والمعاملات المحالة إليك.'))}</div></div>
      <div class="row">${S.emp ? `<button class="btn pri" id="msrq">${esc(tr('+ طلب سيارة أو مشوار'))}</button>` : ''}</div></div>
    <div class="card"><h2>${esc(tr('مكاني'))}</h2>${seat ? `<p><b data-nt>${esc(seat.site)}</b>${seat.floor ? ' · ' + esc(tr('الدور')) + ' <span class="num">' + esc(seat.floor) + '</span>' : ''} · <span data-nt>${esc(seat.space)}</span>${seat.city ? ' · <span data-nt>' + esc(seat.city) + '</span>' : ''}</p>` : `<p class="muted small">${esc(tr('لم يُحدد لك مكان بعد'))}</p>`}</div>
    ${refs.length ? `<div class="card"><h2>${esc(tr('معاملات محالة إليك'))}</h2><div id="msrf">${tbl([{ t: 'الرقم', h: x => `<span class="num">${esc(x.no || '—')}</span>` }, { t: 'الموضوع', h: x => `<span data-nt>${esc(x.subject)}</span>` }, { t: 'من', h: x => `<span data-nt>${esc(x.from || '')}</span>` },
      { t: 'التأشيرة', h: x => `<span data-nt>${esc(x.note || '')}</span>` }, { t: 'الرد قبل', h: x => x.due ? `<span class="${x.late ? 'bad' : ''}">${fdate(x.due)}</span>` : '' }], refs, { onRow: true, page: false })}</div></div>` : ''}
    ${fines.length ? `<div class="card"><h2>${esc(tr('مخالفات منسوبة إليك'))}</h2><p class="small muted">${esc(tr('لا يُخصم من راتبك شيء مقابلها إلا بموافقتك المكتوبة (نظام العمل، المادة 92).'))}</p><div id="msfn">${tbl([{ t: 'الرقم', h: f => `<span class="num">${esc(f.no)}</span>` },
      { t: 'الوقت', h: f => a3T(f.violated_at) }, { t: 'المخالفة', h: f => `<span data-nt>${esc(f.kind)}</span>` }, { t: 'المبلغ', r: 1, h: f => money(f.amount) }, { t: 'الحالة', h: f => admB(A3_FINE, ADM30.fineStage(f)) },
      { t: '', h: f => ADM30.fineStage(f) === 'waiting' ? `<button type="button" class="btn sm pri" data-fa="${f.id}">${esc(tr('الرد'))}</button>` : '' }], fines, { page: false })}</div></div>` : ''}
    ${drive.length ? `<div class="card"><h2>${esc(tr('رحلات أقودها'))}</h2><div id="msdr">${tbl(tripCols.concat([{ t: 'السيارة', h: t => `<span data-nt>${esc(t.plate || '')}</span>` }, { t: '', h: t => t.status === 'assigned' ? `<button type="button" class="btn sm pri" data-ts="${t.id}">${esc(tr('انطلاق'))}</button>` : t.status === 'started' ? `<button type="button" class="btn sm pri" data-te="${t.id}">${esc(tr('وصول وإنهاء'))}</button>` : '' }]), drive, { page: false })}</div></div>` : ''}
    <div class="card"><h2>${esc(tr('طلباتي للسيارة'))}</h2><div id="msmy">${tbl(tripCols.concat([{ t: 'السيارة', h: t => `<span data-nt>${esc(t.plate || '')}</span>${t.driver_name && !t.driving ? ' · <span data-nt>' + esc(t.driver_name) + '</span>' : ''}` }, { t: '', h: t => ['requested', 'approved', 'assigned'].includes(t.status) ? `<button type="button" class="btn sm" data-tc="${t.id}">${esc(tr('إلغاء'))}</button>` : t.decide_note && t.status === 'rejected' ? `<span class="small muted" data-nt>${esc(t.decide_note)}</span>` : '' }]), mine, { empty: 'لا توجد طلبات', page: false })}</div></div>`;
  a3Act(page, '#msrq', () => modal(tr('طلب سيارة أو مشوار'), `<div class="fg">${field('الغرض', inp('purpose', '', 'required maxlength="300"'), 'wide')}${field('من', inp('from', '', 'required maxlength="200"'))}${field('إلى', inp('to', '', 'required maxlength="200"'))}
      ${field('وقت الانطلاق', inp('depart', '', 'type="datetime-local" required min="' + a3Now().slice(0, 16) + '"'))}${field('وقت العودة', inp('return', '', 'type="datetime-local"'))}${field('عدد الركاب', inp('passengers', 1, 'type="number" min="1" max="60"'))}
      ${field('السائق', `<select name="driver"><option value="true">${esc(tr('أحتاج سائقا'))}</option><option value="false">${esc(tr('أقود بنفسي (برخصة سارية)'))}</option></select>`)}</div>`,
    { ok: 'إرسال الطلب', onOk: async f => { await db.rpc('fleet_trip_request', { p_company: S.cid, p: Object.assign({}, f, { depart: ADM30.fromRiyadh(f.depart), return: ADM30.fromRiyadh(f.return), driver: f.driver === 'true' }) }); toast(tr('أُرسل الطلب')); route(); } }));
  $$('[data-tc]', page).forEach(b => b.onclick = () => confirmBox(tr('إلغاء الطلب'), tr('يُلغى طلب السيارة.'), tr('إلغاء الطلب')).then(y => y && db.rpc('fleet_trip_cancel', { p_id: b.dataset.tc, p_note: null }).then(route).catch(e => toast(e.message))));
  $$('[data-ts]', page).forEach(b => b.onclick = () => modal(tr('انطلاق'), field('قراءة العداد عند الانطلاق', inp('km', '', 'type="number" min="0" required inputmode="numeric"')), { ok: 'انطلاق', onOk: async f => { await db.rpc('fleet_trip_start', { p_id: b.dataset.ts, p_km: +f.km }); route(); } }));
  $$('[data-te]', page).forEach(b => b.onclick = () => modal(tr('وصول وإنهاء'), `<div class="fg">${field('قراءة العداد عند العودة', inp('km', '', 'type="number" min="0" required inputmode="numeric"'))}${field('ملاحظة', inp('n', '', 'maxlength="500"'), 'wide')}</div>`,
    { ok: 'إنهاء', onOk: async f => { await db.rpc('fleet_trip_end', { p_id: b.dataset.te, p_km: +f.km, p_note: f.n || null }); route(); } }));
  $$('[data-fa]', page).forEach(b => b.onclick = () => { const f = fines.find(x => x.id === b.dataset.fa);
    const d = modal(tr('الرد على المخالفة'), `<p class="small">${esc(f.kind)} · ${money(f.amount)} · ${a3T(f.violated_at)}</p><p class="small muted">${esc(tr('قرار المنشأة'))}: <span data-nt>${esc(f.decide_note || '')}</span></p>
      <div class="fg">${field('ردك', `<select name="a"><option value="yes">${esc(tr('أوافق كتابيا على خصم المبلغ من راتبي'))}</option><option value="no">${esc(tr('أعترض'))}</option></select>`, 'wide')}
      ${field('عدد الأقساط الشهرية', inp('inst', 1, 'type="number" min="1" max="120"'))}${field('السبب أو ملاحظة', inp('n', '', 'maxlength="500"'), 'wide')}</div>`,
      { ok: 'إرسال', onOk: async v => { await db.rpc('fleet_fine_answer', { p_id: f.id, p_agree: v.a === 'yes', p_inst: +v.inst || 1, p_note: v.n || null }); toast(tr('أُرسل ردك')); route(); } }); return d; });
  if (refs.length && typeof corrOpen === 'function') { const picks = { deps: await db.get('departments', { company_id: 'eq.' + S.cid, select: 'id,name,name_en', order: 'name' }).catch(() => []), brs: [], people: await db.rpc('chat_people', { p_company: S.cid }).catch(() => []) };
    bindRows($('#msrf', page), refs, x => corrOpen(x.item, picks)); }
};

/* ---------------- 5. buildings, offices and seats; utility bills ---------------- */
VIEWS['#/premises'] = async (page, arg, q) => {
  const t = (q && q.get('t')) || (admDesk() ? 'plan' : 'bills');
  if (!a3Util() || (t === 'plan' && !admDesk())) return a3No(page);
  const tabs = (admDesk() ? [['plan', 'المباني والمكاتب']] : []).concat([['bills', 'فواتير الخدمات'], ['cmp', 'مقارنة الاستهلاك']]);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('المباني والمرافق'))}</h1><div class="muted small">${esc(tr('المباني والمواقع والأدوار والمكاتب ومن يجلس أين، وفواتير الكهرباء والمياه والاتصالات لكل موقع مع مقارنة شهرية.'))}</div></div><div class="row" id="fcbt"></div></div>${a3Seg('#/premises', t, tabs)}<div id="fcb"></div>`;
  const box = $('#fcb', page), bt = $('#fcbt', page);
  if (t === 'plan') return a3Plan(box, bt);
  if (t === 'bills') return a3Bills(box, bt);
  return a3Cmp(box, bt, q);
};
async function a3Plan(box, bt) {
  const [ov, brs, emps] = await Promise.all([db.rpc('fac_overview', { p_company: S.cid }), db.get('branches', { company_id: 'eq.' + S.cid, select: 'id,name', order: 'name' }).catch(() => []), a3Emps()]);
  const bn = Object.fromEntries(brs.map(b => [b.id, b.name])), spaces = []; ov.sites.forEach(s => s.spaces.forEach(x => spaces.push(Object.assign({ site: s }, x))));
  const seated = ov.sites.reduce((n, s) => n + s.spaces.reduce((m, x) => m + x.people.length, 0), 0), cap = spaces.filter(x => x.active).reduce((n, x) => n + (+x.capacity || 0), 0);
  bt.innerHTML = `<button class="btn" id="fcs">${esc(tr('+ مبنى أو موقع'))}</button>${ov.sites.length ? `<button class="btn" id="fcp">${esc(tr('+ مكتب أو مكان'))}</button><button class="btn pri" id="fce">${esc(tr('تسكين موظف'))}</button>` : ''}<button class="btn" id="fcx">${esc(tr('تصدير وطباعة'))}</button>`;
  box.innerHTML = `<div class="grid"><div class="card kpi"><div class="muted small">${esc(tr('المواقع'))}</div><div class="v num">${ov.sites.length}</div></div><div class="card kpi"><div class="muted small">${esc(tr('السعة'))}</div><div class="v num">${cap}</div></div>
      <div class="card kpi"><div class="muted small">${esc(tr('الجالسون'))}</div><div class="v num">${seated}</div></div><div class="card kpi"><div class="muted small">${esc(tr('بلا مكان'))}</div><div class="v num">${ov.unseated.length}</div></div></div>
    <div id="fcl">${ov.sites.length ? ov.sites.map(s => `<div class="card"><div class="row" style="justify-content:space-between;align-items:center"><h2 style="margin:0"><span data-nt>${esc(s.name)}</span> <span class="badge">${esc(tr(A3_SITE[s.kind] || s.kind))}</span>${s.active ? '' : ` <span class="badge">${esc(tr('موقوف'))}</span>`}</h2>
        <button type="button" class="btn sm" data-es="${s.id}">${esc(tr('تعديل'))}</button></div><div class="small muted">${[s.branch ? bn[s.branch] : tr('المنشأة كلها'), s.city, s.address, s.area ? s.area + ' m²' : ''].filter(Boolean).map(esc).join(' · ')}</div>
      ${tbl([{ t: 'الدور', h: x => `<span class="num">${esc(x.floor || '—')}</span>` }, { t: 'المكان', h: x => `<span data-nt>${esc(x.name)}</span>${x.active ? '' : ' <span class="badge">' + esc(tr('موقوف')) + '</span>'}` }, { t: 'النوع', h: x => esc(tr(A3_SPACE[x.kind] || x.kind)) },
        { t: 'الإشغال', h: x => `<span class="num ${x.people.length >= x.capacity ? 'bad' : ''}">${x.people.length} / ${x.capacity}</span>` }, { t: 'من يجلس فيه', h: x => x.people.map(p => `<span data-nt>${esc(p.name)}</span>`).join('، ') },
        { t: '', h: x => `<button type="button" class="btn sm" data-ep="${x.id}">${esc(tr('تعديل'))}</button>` }], s.spaces, { empty: 'لا توجد مكاتب بعد', page: false })}</div>`).join('') : `<div class="card empty">${esc(tr('ابدأ بإضافة مبنى أو موقع، ثم أدواره ومكاتبه.'))}</div>`}
    ${ov.unseated.length ? `<div class="card"><h2>${esc(tr('موظفون بلا مكان'))} <span class="num">(${ov.unseated.length})</span></h2><p class="small" data-nt>${ov.unseated.slice(0, 300).map(e => esc(uN(e.name))).join('، ')}</p></div>` : ''}</div>`;
  const siteForm = s => modal(tr(s ? 'تعديل الموقع' : 'مبنى أو موقع'), `<div class="fg">${field('الاسم', inp('name', s && s.name, 'required maxlength="120"'), 'wide')}${field('النوع', `<select name="kind">${Object.entries(A3_SITE).map(([k, v]) => opt(k, tr(v), s && s.kind)).join('')}</select>`)}
      ${field('الفرع', `<select name="branch">${none(s && s.branch, tr('المنشأة كلها'))}${brs.map(b => opt(b.id, uN(b.name), s && s.branch)).join('')}</select>`)}${field('المدينة', inp('city', s && s.city, 'maxlength="60"'))}${field('المساحة (م²)', inp('area', s && s.area, 'type="number" min="0" step="0.01"'))}
      ${field('العنوان', inp('address', s && s.address, 'maxlength="300"'), 'wide')}${s ? field('الحالة', `<select name="active">${opt('true', tr('قائم'), String(s.active))}${opt('false', tr('موقوف'), String(s.active))}</select>`) : ''}</div>`,
    { onOk: async f => { if (s) f.id = s.id; await db.rpc('fac_site_save', { p_company: S.cid, p: f }); toast(tr('تم الحفظ')); route(); } });
  const spaceForm = x => modal(tr(x ? 'تعديل المكان' : 'مكتب أو مكان'), `<div class="fg">${field('الموقع', `<select name="site" required>${ov.sites.filter(s => s.active || (x && x.site.id === s.id)).map(s => opt(s.id, uN(s.name), x && x.site.id)).join('')}</select>`, 'wide')}
      ${field('الدور', inp('floor', x && x.floor, 'maxlength="30" placeholder="' + esc(tr('الأرضي، 1، 2…')) + '"'))}${field('اسم المكان أو رقمه', inp('name', x && x.name, 'required maxlength="80"'))}${field('النوع', `<select name="kind">${Object.entries(A3_SPACE).map(([k, v]) => opt(k, tr(v), x && x.kind)).join('')}</select>`)}
      ${field('السعة (أشخاص)', inp('capacity', x ? x.capacity : 1, 'type="number" min="0" max="1000" required'))}${x ? field('الحالة', `<select name="active">${opt('true', tr('قائم'), String(x.active))}${opt('false', tr('موقوف'), String(x.active))}</select>`) : ''}</div>`,
    { onOk: async f => { if (x) f.id = x.id; await db.rpc('fac_space_save', { p_company: S.cid, p: f }); toast(tr('تم الحفظ')); route(); } });
  a3Act(bt, '#fcs', () => siteForm(null)); a3Act(bt, '#fcp', () => spaceForm(null));
  $$('[data-es]', box).forEach(b => b.onclick = () => siteForm(ov.sites.find(s => s.id === b.dataset.es)));
  $$('[data-ep]', box).forEach(b => b.onclick = () => spaceForm(spaces.find(s => s.id === b.dataset.ep)));
  a3Act(bt, '#fce', () => modal(tr('تسكين موظف'), `<div class="fg">${field('الموظف', `<select name="emp" required><option value="">—</option>${emps.map(e => opt(e.id, uT(e.full_name) + (e.emp_no ? ' · ' + e.emp_no : ''))).join('')}</select>`, 'wide')}
      ${field('المكان', `<select name="space"><option value="">${esc(tr('بلا مكان (إخلاء مكانه)'))}</option>${spaces.filter(x => x.active).map(x => opt(x.id, uN(x.site.name) + ' · ' + (x.floor ? tr('الدور') + ' ' + x.floor + ' · ' : '') + uN(x.name) + ' (' + x.people.length + '/' + x.capacity + ')')).join('')}</select>`, 'wide')}
      ${field('من تاريخ', inp('from', today(), 'type="date" required'))}</div>`,
    { ok: 'حفظ', onOk: async f => { await db.rpc('fac_seat_set', { p_company: S.cid, p_emp: f.emp, p_space: f.space || null, p_from: f.from }); toast(tr('تم الحفظ')); route(); } }));
  a3Act(bt, '#fcx', () => exportMenu($('#fcl', box), 'buildings-seats', tr('المباني والمكاتب')));
}
async function a3Bills(box, bt) {
  const from = String(+today().slice(0, 4) - 1) + '-01-01';
  const [sites, rows] = await Promise.all([db.get('fac_sites', { company_id: 'eq.' + S.cid, select: 'id,name,active', order: 'name' }),
    db.get('fac_utilities', { company_id: 'eq.' + S.cid, period: 'gte.' + from, order: 'period.desc,created_at.desc', limit: 2000 })]);
  const sn = Object.fromEntries(sites.map(s => [s.id, s.name]));
  bt.innerHTML = `${sites.length ? `<button class="btn pri" id="fbn">${esc(tr('+ فاتورة خدمات'))}</button>` : ''}<button class="btn" id="fbx">${esc(tr('تصدير وطباعة'))}</button>`;
  box.innerHTML = `${sites.length ? '' : `<div class="note">${esc(tr(admDesk() ? 'أضف المباني والمواقع أولا من تبويب «المباني والمكاتب».' : 'لا توجد مبان مسجلة بعد: يضيفها مسؤول الشؤون الإدارية أو مالك المنشأة.'))}</div>`}<p class="small muted">${esc(tr('سجّل هنا الاستهلاك لكل موقع وعداد. الفاتورة نفسها تُسجل في المشتريات كفاتورة مورد، واربطها هنا حتى لا تُقيد مرتين.'))}</p>
    <div class="card" id="fbl">${tbl([{ t: 'الشهر', h: u => `<span class="num">${esc(String(u.period).slice(0, 7))}</span>` }, { t: 'الموقع', h: u => `<span data-nt>${esc(sn[u.site_id] || '')}</span>` }, { t: 'الخدمة', h: u => esc(tr(A3_UK[u.kind])) },
      { t: 'العداد أو الحساب', h: u => `<span class="num">${esc(u.account_no || '—')}</span>` }, { t: 'الاستهلاك', r: 1, h: u => u.consumption != null ? `<span class="num">${Number(u.consumption).toLocaleString('en')} ${esc(A3_UNIT[u.unit] || '')}</span>` : '—' },
      { t: 'المبلغ', r: 1, h: u => money(u.amount) }, { t: 'فاتورة المورد', h: u => u.bill_id ? '✓' : '' }, { t: 'الحالة', h: u => u.status === 'void' ? `<span class="badge">${esc(tr('ملغاة'))}</span>` : '' },
      { t: '', h: u => u.status === 'ok' ? `<button type="button" class="btn sm" data-uv="${u.id}">${esc(tr('إلغاء'))}</button>` : `<span class="small muted" data-nt>${esc(u.void_reason || '')}</span>` }], rows, { empty: 'لا توجد فواتير' })}</div>`;
  a3Act(bt, '#fbx', () => exportMenu($('#fbl', box), 'utility-bills', tr('فواتير الخدمات')));
  a3Act(bt, '#fbn', async () => {
    const bills = await db.get('purchase_bills', { company_id: 'eq.' + S.cid, select: 'id,no,supplier_ref,date,total', order: 'date.desc', limit: 200 }).catch(() => []);
    modal(tr('فاتورة خدمات'), `<div class="fg">${field('الموقع', `<select name="site" required>${sites.filter(s => s.active).map(s => opt(s.id, uN(s.name))).join('')}</select>`)}${field('الخدمة', `<select name="kind">${Object.entries(A3_UK).map(([k, v]) => opt(k, tr(v))).join('')}</select>`)}
      ${field('رقم العداد أو الحساب', inp('account', '', 'maxlength="40" dir="ltr"'))}${field('الشهر', inp('period', today().slice(0, 7), 'type="month" required max="' + today().slice(0, 7) + '"'))}${field('المبلغ', inp('amount', '', 'type="number" min="0" step="0.01" required'))}
      ${field('الاستهلاك', inp('consumption', '', 'type="number" min="0" step="0.001"'))}${field('الوحدة', `<select name="unit"><option value="">—</option>${Object.entries(A3_UNIT).map(([k, v]) => opt(k, v)).join('')}</select>`)}${field('تاريخ الاستحقاق', inp('due', '', 'type="date"'))}
      ${field('فاتورة المورد في المشتريات', `<select name="bill"><option value="">—</option>${bills.map(b => opt(b.id, [b.no, b.supplier_ref, b.date, Number(b.total || 0).toLocaleString('en')].filter(Boolean).join(' · '))).join('')}</select>`, 'wide')}${field('ملاحظة', inp('note', '', 'maxlength="300"'), 'wide')}</div>`,
      { onOk: async f => { f.period = f.period + '-01'; await db.rpc('fac_util_save', { p_company: S.cid, p: f }); toast(tr('تم الحفظ')); route(); } }); });
  $$('[data-uv]', box).forEach(b => b.onclick = () => modal(tr('إلغاء الفاتورة'), field('السبب', inp('n', '', 'required maxlength="300"'), 'wide'), { ok: 'إلغاء', onOk: async f => { await db.rpc('fac_util_void', { p_id: b.dataset.uv, p_reason: f.n }); route(); } }));
}
async function a3Cmp(box, bt, q) {
  const y = +((q && q.get('y')) || today().slice(0, 4)), pct = +((q && q.get('p')) || 20);
  const g = ADM30.utilCompare(await db.rpc('fac_util_report', { p_company: S.cid, p_year: y }), y, pct);
  const mn = m => LANG === 'en' ? new Date(Date.UTC(2000, m - 1, 1)).toLocaleString('en', { month: 'short' }) : String(m);
  const sg = v => v == null ? '' : `<div class="small num ${v > 0 ? 'bad' : 'ok'}">${v > 0 ? '+' : ''}${v}%</div>`;
  bt.innerHTML = `<button class="btn" id="fmx">${esc(tr('تصدير وطباعة'))}</button>`;
  box.innerHTML = `<form id="fmq" class="row" style="gap:6px;margin-bottom:10px">${field('السنة', inp('y', y, 'type="number" min="2000" max="2100"'))}${field('نبّه عند زيادة (%)', inp('p', pct, 'type="number" min="1" max="500"'))}<button class="btn" style="align-self:end">${esc(tr('عرض'))}</button></form>
    <p class="small muted">${esc(tr('تحت كل شهر: التغير عن الشهر السابق، وبالأحمر ما زاد عن الحد عن الشهر السابق أو عن الشهر نفسه في السنة الماضية. يُقارن الاستهلاك، أو المبلغ إن لم يُسجل الاستهلاك.'))}</p>
    <div class="card" id="fml">${g.length ? `<div class="tw"><table><thead><tr><th>${esc(tr('الموقع'))}</th><th>${esc(tr('الخدمة'))}</th>${Array.from({ length: 12 }, (_, i) => `<th class="r">${esc(mn(i + 1))}</th>`).join('')}<th class="r">${esc(tr('السنة'))}</th><th class="r">${esc(tr('السنة السابقة'))}</th></tr></thead><tbody>
      ${g.map(r => `<tr><td data-nt>${esc(r.site_name)}${r.account ? ' <span class="small muted num">' + esc(r.account) + '</span>' : ''}</td><td>${esc(tr(A3_UK[r.kind]))}${r.unit ? ' <span class="small muted">' + esc(A3_UNIT[r.unit] || '') + '</span>' : ''}</td>
        ${r.months.map(m => `<td class="r" style="${m.spike ? 'background:rgba(185,28,28,.08)' : ''}">${m.amount == null ? '—' : `<div class="num">${m.cons != null ? Number(m.cons).toLocaleString('en') : moneyN(m.amount)}</div>${sg(m.mom)}`}</td>`).join('')}
        <td class="r">${money(r.total)}${sg(r.yoy)}</td><td class="r">${money(r.prevTotal)}</td></tr>`).join('')}</tbody></table></div>` : `<div class="empty">${esc(tr('لا توجد فواتير في السنة'))}</div>`}</div>`;
  $('#fmq', box).onsubmit = e => { e.preventDefault(); const f = formData(e.target); location.hash = '#/premises?t=cmp&y=' + f.y + '&p=' + f.p; };
  a3Act(bt, '#fmx', () => exportMenu($('#fml', box), 'utility-compare-' + y, tr('مقارنة الاستهلاك') + ' ' + y));
}

/* ---------------- 6. fleet: requests and schedule, trip log, fines, accidents, per vehicle ---------------- */
VIEWS['#/fleet'] = async (page, arg, q) => {
  if (!a3Fleet()) return a3No(page);
  const t = (q && q.get('t')) || 'req';
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('الحركة والنقل'))}</h1><div class="muted small">${esc(tr('طلبات السيارات وجدول السائقين وسجل الرحلات والمخالفات المرورية والحوادث ومطالبات التأمين. السيارات نفسها في «مستندات المنشأة والسيارات».'))}</div></div><div class="row" id="flbt"></div></div>
    ${a3Seg('#/fleet', t, [['req', 'الطلبات والجدول'], ['log', 'سجل الرحلات'], ['fines', 'المخالفات المرورية'], ['acc', 'الحوادث والتأمين'], ['sum', 'ملخص السيارات']])}<div id="flb"></div>`;
  const box = $('#flb', page), bt = $('#flbt', page);
  if (t === 'log') return a3Log(box, bt);
  if (t === 'fines') return a3Fines(box, bt);
  if (t === 'acc') return a3Acc(box, bt);
  if (t === 'sum') return a3Sum(box, bt, q);
  return a3Req(box, bt, q);
};
function a3Assign(t, sc) {
  return modal(tr('السيارة والسائق') + ' · ' + t.no, `<p class="small">${a3T(t.depart_at)} · <span data-nt>${esc(t.from_place)} ← ${esc(t.to_place)}</span>${t.need_driver ? '' : ' · ' + esc(tr('يقود الطالب بنفسه'))}</p><div class="fg">
      ${field('السيارة', `<select name="v" required>${sc.vehicles.map(v => opt(v.id, v.plate + (v.make ? ' · ' + v.make : '') + (v.held_by ? ' · ' + tr('في عهدة') + ' ' + v.held_by : ''), t.vehicle_id)).join('')}</select>`, 'wide')}
      ${field('السائق', `<select name="d">${t.need_driver ? '' : `<option value="">${esc(tr('الطالب نفسه'))}</option>`}${sc.drivers.map(d => opt(d.id, uN(d.name) + ' · ' + tr('الرخصة حتى') + ' ' + d.expiry, t.driver_id)).join('')}</select>`, 'wide')}</div>
    <p class="small muted">${esc(tr('يرفض النظام سيارة أو سائقا مشغولا في الوقت نفسه، أو سائقا رخصته لا تسري يوم الرحلة.'))}</p>`,
    { onOk: async f => { await db.rpc('fleet_trip_assign', { p_id: t.id, p_vehicle: f.v, p_driver: f.d || null }); toast(tr('تم الحفظ')); route(); } });
}
async function a3Req(box, bt, q) {
  const from = (q && q.get('d')) || today(), days = 7, to = addDays(from, days - 1);
  const [pend, sc] = await Promise.all([db.get('fleet_trips', { company_id: 'eq.' + S.cid, status: 'in.(requested,approved)', order: 'depart_at', limit: 200 }), db.rpc('fleet_schedule', { p_company: S.cid, p_from: from, p_to: to })]);
  const ids = [...new Set(pend.map(t => t.requested_by).filter(Boolean))], en = {}; if (ids.length) (await db.get('employees', { id: 'in.(' + ids.join(',') + ')', select: 'id,full_name' }).catch(() => [])).forEach(e => en[e.id] = e.full_name);
  bt.innerHTML = `<button class="btn" id="flsx">${esc(tr('تصدير وطباعة'))}</button>`;
  const dayList = Array.from({ length: days }, (_, i) => addDays(from, i));
  const cell = (vid, d) => { const ts = sc.trips.filter(x => x.vehicle === vid && ADM30.riyadh(x.depart).slice(0, 10) <= d && ADM30.riyadh(x.end).slice(0, 10) >= d);
    return ADM30.lanes(ts.map(x => Object.assign({ start: x.depart }, x))).map(l => `<div>${l.map(x => `<span class="badge ${A3_TRIP[x.status][1]}" title="${esc(uT(x.purpose))}"><span class="num">${esc(ADM30.riyadh(x.depart).slice(11))}</span> <span data-nt>${esc(x.driver_name || '')}</span></span>`).join(' ')}</div>`).join(''); };
  box.innerHTML = `<div class="card"><h2>${esc(tr('بانتظار القرار أو السيارة'))}</h2><div id="flp">${tbl([{ t: 'الرقم', h: t => `<span class="num">${esc(t.no)}</span>` }, { t: 'الطالب', h: t => `<span data-nt>${esc(en[t.requested_by] || '')}</span>` },
      { t: 'الانطلاق', h: t => a3T(t.depart_at) }, { t: 'المسار', h: t => `<span data-nt>${esc(t.from_place)} ← ${esc(t.to_place)}</span>` }, { t: 'الغرض', h: t => `<span data-nt>${esc(t.purpose)}</span>` }, { t: 'الركاب', r: 1, h: t => `<span class="num">${t.passengers}</span>` },
      { t: 'الحالة', h: t => admB(A3_TRIP, t.status) }, { t: '', h: t => t.status === 'requested' ? `<button type="button" class="btn sm pri" data-ok="${t.id}">${esc(tr('اعتماد'))}</button> <button type="button" class="btn sm" data-no="${t.id}">${esc(tr('رفض'))}</button>` : `<button type="button" class="btn sm pri" data-as="${t.id}">${esc(tr('السيارة والسائق'))}</button>` }], pend, { empty: 'لا توجد طلبات معلقة', page: false })}</div></div>
    <div class="card"><div class="row" style="justify-content:space-between;align-items:center"><h2 style="margin:0">${esc(tr('جدول السيارات'))}</h2><span class="row" style="gap:6px"><a class="btn sm" href="#/fleet?t=req&d=${addDays(from, -7)}">${esc(tr('السابق'))}</a><a class="btn sm" href="#/fleet?t=req&d=${addDays(from, 7)}">${esc(tr('التالي'))}</a></span></div>
      <div class="tw" id="fls"><table><thead><tr><th>${esc(tr('السيارة'))}</th>${dayList.map(d => `<th><span class="num">${esc(d.slice(5))}</span></th>`).join('')}</tr></thead><tbody>${sc.vehicles.map(v => `<tr><td><b data-nt>${esc(v.plate)}</b>${v.held_by ? `<div class="small muted">${esc(tr('في عهدة'))} <span data-nt>${esc(v.held_by)}</span></div>` : ''}</td>${dayList.map(d => `<td>${cell(v.id, d)}</td>`).join('')}</tr>`).join('') || `<tr><td colspan="${days + 1}" class="muted">${esc(tr('لا توجد سيارات نشطة'))}</td></tr>`}</tbody></table></div>
      <p class="small muted">${esc(tr('السائقون برخصة سارية'))}: <span data-nt>${sc.drivers.map(d => esc(uN(d.name))).join('، ') || '—'}</span></p></div>`;
  a3Act(bt, '#flsx', () => exportMenu($('#fls', box), 'fleet-schedule', tr('جدول السيارات')));
  $$('[data-ok]', box).forEach(b => b.onclick = () => db.rpc('fleet_trip_decide', { p_id: b.dataset.ok, p_ok: true, p_note: null }).then(() => { toast(tr('اعتُمد')); route(); }).catch(e => toast(e.message)));
  $$('[data-no]', box).forEach(b => b.onclick = () => modal(tr('رفض الطلب'), field('السبب', inp('n', '', 'required maxlength="300"'), 'wide'), { ok: 'رفض', onOk: async f => { await db.rpc('fleet_trip_decide', { p_id: b.dataset.no, p_ok: false, p_note: f.n }); route(); } }));
  $$('[data-as]', box).forEach(b => b.onclick = () => a3Assign(pend.find(t => t.id === b.dataset.as), sc));
}
async function a3Log(box, bt) {
  const [rows, sc] = await Promise.all([db.get('fleet_trips', { company_id: 'eq.' + S.cid, status: 'in.(assigned,started,done)', order: 'depart_at.desc', limit: 1000 }), db.rpc('fleet_schedule', { p_company: S.cid, p_from: today(), p_to: today() })]);
  const vn = Object.fromEntries(sc.vehicles.map(v => [v.id, v.plate])), dids = [...new Set(rows.map(r => r.driver_id).filter(Boolean))], dn = {};
  if (dids.length) (await db.get('employees', { id: 'in.(' + dids.join(',') + ')', select: 'id,full_name' }).catch(() => [])).forEach(e => dn[e.id] = e.full_name);
  bt.innerHTML = `<button class="btn pri" id="fltn">${esc(tr('+ تسجيل رحلة'))}</button><button class="btn" id="fltx">${esc(tr('تصدير وطباعة'))}</button>`;
  box.innerHTML = `<div class="card" id="fltl">${tbl([{ t: 'الرقم', h: t => `<span class="num">${esc(t.no)}</span>` }, { t: 'الانطلاق', h: t => a3T(t.started_at || t.depart_at) }, { t: 'السيارة', h: t => `<span data-nt>${esc(vn[t.vehicle_id] || '')}</span>` },
      { t: 'السائق', h: t => `<span data-nt>${esc(dn[t.driver_id] || '')}</span>` }, { t: 'من', h: t => `<span data-nt>${esc(t.from_place)}</span>` }, { t: 'إلى', h: t => `<span data-nt>${esc(t.to_place)}</span>` }, { t: 'الغرض', h: t => `<span data-nt>${esc(t.purpose)}</span>` },
      { t: 'العداد', r: 1, h: t => t.start_km != null ? `<span class="num">${t.start_km}${t.end_km != null ? ' → ' + t.end_km : ''}</span>` : '—' }, { t: 'كم', r: 1, h: t => t.end_km != null ? `<span class="num">${t.end_km - t.start_km}</span>` : '' }, { t: 'الحالة', h: t => admB(A3_TRIP, t.status) },
      { t: '', h: t => t.status === 'assigned' ? `<button type="button" class="btn sm" data-ts="${t.id}">${esc(tr('انطلاق'))}</button>` : t.status === 'started' ? `<button type="button" class="btn sm" data-te="${t.id}">${esc(tr('وصول وإنهاء'))}</button>` : '' }], rows, { empty: 'لا توجد رحلات' })}</div>`;
  a3Act(bt, '#fltx', () => exportMenu($('#fltl', box), 'trip-log', tr('سجل الرحلات')));
  a3Act(bt, '#fltn', () => modal(tr('تسجيل رحلة'), `<div class="fg">${field('الغرض', inp('purpose', '', 'required maxlength="300"'), 'wide')}${field('من', inp('from', '', 'required maxlength="200"'))}${field('إلى', inp('to', '', 'required maxlength="200"'))}
      ${field('السيارة', `<select name="vehicle" required>${sc.vehicles.map(v => opt(v.id, v.plate)).join('')}</select>`)}${field('السائق', `<select name="driver" required>${sc.drivers.map(d => opt(d.id, uN(d.name))).join('')}</select>`)}
      ${field('وقت الانطلاق', inp('depart', a3Now().slice(0, 16), 'type="datetime-local" required'))}${field('وقت العودة', inp('return', '', 'type="datetime-local"'))}
      ${field('العداد عند الانطلاق', inp('start_km', '', 'type="number" min="0"'))}${field('العداد عند العودة', inp('end_km', '', 'type="number" min="0"'))}</div>`,
    { onOk: async f => { await db.rpc('fleet_trip_log', { p_company: S.cid, p: Object.assign({}, f, { depart: ADM30.fromRiyadh(f.depart), return: ADM30.fromRiyadh(f.return) }) }); toast(tr('تم الحفظ')); route(); } }));
  $$('[data-ts]', box).forEach(b => b.onclick = () => modal(tr('انطلاق'), field('قراءة العداد عند الانطلاق', inp('km', '', 'type="number" min="0" required')), { onOk: async f => { await db.rpc('fleet_trip_start', { p_id: b.dataset.ts, p_km: +f.km }); route(); } }));
  $$('[data-te]', box).forEach(b => b.onclick = () => modal(tr('وصول وإنهاء'), field('قراءة العداد عند العودة', inp('km', '', 'type="number" min="0" required')), { onOk: async f => { await db.rpc('fleet_trip_end', { p_id: b.dataset.te, p_km: +f.km, p_note: null }); route(); } }));
}
async function a3Files(kind, id) { return db.get('fleet_files', { [kind === 'fine' ? 'fine_id' : 'accident_id']: 'eq.' + id, select: 'id,file_name,size', order: 'created_at' }).catch(() => []); }
const a3FilesHtml = (fs, st) => `<h3>${esc(tr('المرفقات'))}</h3>${fs.length ? fs.map(f => `<div class="small"><a href="#" data-ff="${f.id}">${esc(f.file_name)}</a> <span class="muted num">${Math.ceil(f.size / 1024)} KB</span></div>`).join('') : `<p class="small muted">${esc(tr('لا مرفقات'))}</p>`}
  ${st !== 'void' ? `<div class="row" style="gap:6px;margin-top:6px"><input type="file" id="fff" accept="image/*,application/pdf" capture="environment" aria-label="${esc(tr('إرفاق صورة أو ملف'))}"><button type="button" class="btn sm" id="ffa">${esc(tr('إرفاق'))}</button></div>` : ''}`;
function a3FilesBind(d, kind, id, again) {
  $$('[data-ff]', d).forEach(a => a.onclick = e => { e.preventDefault(); openAttachment(a.dataset.ff, 'fleet_files'); });
  a3Act(d, '#ffa', async () => { const fl = $('#fff', d).files[0]; if (!fl) return; if (fl.size > 5 * 1048576) throw new Error(tr('حجم الملف أكبر من 5 ميجابايت'));
    await db.rpc('fleet_file_add', { p_kind: kind, p_ref: id, p_name: fl.name.slice(0, 150), p_mime: fl.type, p_data: await blobB64(fl) }); toast(tr('أُرفق')); again(); });
}
async function a3Fines(box, bt) {
  const [rows, sc, emps] = await Promise.all([db.get('fleet_fines', { company_id: 'eq.' + S.cid, order: 'violated_at.desc', limit: 1000 }), db.rpc('fleet_schedule', { p_company: S.cid, p_from: today(), p_to: today() }), a3Emps()]);
  const vn = Object.fromEntries(sc.vehicles.map(v => [v.id, v.plate])), en = Object.fromEntries(emps.map(e => [e.id, e.full_name]));
  bt.innerHTML = `<button class="btn pri" id="ffn">${esc(tr('+ مخالفة'))}</button><button class="btn" id="ffx">${esc(tr('تصدير وطباعة'))}</button>`;
  box.innerHTML = `<p class="small muted">${esc(tr('يقترح وعد من كان يقود وقت المخالفة من الرحلات ومحاضر التسليم. تحميلها على الموظف يحتاج موافقته الكتابية قبل أي خصم من راتبه (نظام العمل، المادة 92)، ثم تُقسط من الراتب عبر السلف بعد اعتماد المالية.'))}</p>
    <div class="card" id="ffl">${tbl([{ t: 'الرقم', h: f => `<span class="num">${esc(f.no)}</span>` }, { t: 'رقم المخالفة', h: f => `<span class="num">${esc(f.violation_no || '')}</span>` }, { t: 'الوقت', h: f => a3T(f.violated_at) }, { t: 'السيارة', h: f => `<span data-nt>${esc(vn[f.vehicle_id] || '')}</span>` },
      { t: 'المخالفة', h: f => `<span data-nt>${esc(f.kind)}</span>` }, { t: 'السائق', h: f => `<span data-nt>${esc(en[f.emp_id] || '')}</span>` }, { t: 'المبلغ', r: 1, h: f => money(f.amount) }, { t: 'الحالة', h: f => admB(A3_FINE, ADM30.fineStage(f)) }], rows, { empty: 'لا توجد مخالفات', onRow: true })}</div>`;
  a3Act(bt, '#ffx', () => exportMenu($('#ffl', box), 'traffic-fines', tr('المخالفات المرورية')));
  const form = f => modal(tr(f ? 'تعديل المخالفة' : 'مخالفة مرورية'), `<div class="fg">${field('السيارة', `<select name="vehicle" required>${sc.vehicles.map(v => opt(v.id, v.plate, f && f.vehicle_id)).join('')}</select>`)}${field('رقم المخالفة', inp('vno', f && f.violation_no, 'maxlength="40" dir="ltr"'))}
      ${field('وقت المخالفة', inp('at', f ? ADM30.riyadh(f.violated_at).replace(' ', 'T') : '', 'type="datetime-local" required max="' + a3Now().slice(0, 16) + '"'))}${field('المبلغ', inp('amount', f && f.amount, 'type="number" min="0.01" step="0.01" required'))}
      ${field('نوع المخالفة', inp('kind', f && f.kind, 'required maxlength="200"'), 'wide')}${field('المكان', inp('place', f && f.place, 'maxlength="200"'))}${field('آخر موعد للسداد', inp('due', f && f.due_date, 'type="date"'))}
      ${field('السائق', `<select name="emp">${none(f && f.emp_id, tr('يحدده وعد من الرحلات والتسليم'))}${emps.map(e => opt(e.id, uT(e.full_name), f && f.emp_id)).join('')}</select>`, 'wide')}</div>`,
    { onOk: async v => { if (f) v.id = f.id; v.at = ADM30.fromRiyadh(v.at); await db.rpc('fleet_fine_save', { p_company: S.cid, p: v }); toast(tr('تم الحفظ')); route(); } });
  a3Act(bt, '#ffn', () => form(null));
  const open = async f => {
    const st = ADM30.fineStage(f), fs = await a3Files('fine', f.id);
    const d = modal(f.no + ' · ' + f.kind, `<p class="small">${a3T(f.violated_at)} · <span data-nt>${esc(vn[f.vehicle_id] || '')}</span> · ${money(f.amount)} · ${admB(A3_FINE, st)}</p>
      <p class="small">${esc(tr('السائق'))}: <b data-nt>${esc(en[f.emp_id] || tr('غير محدد'))}</b>${f.place ? ' · <span data-nt>' + esc(uN(f.place)) + '</span>' : ''}${f.due_date ? ' · ' + esc(tr('آخر موعد للسداد')) + ' ' + fdate(f.due_date) : ''}</p>
      ${f.decide_note ? `<p class="small">${esc(tr('القرار'))}: <span data-nt>${esc(f.decide_note)}</span> · <span data-nt>${esc(f.decided_name || '')}</span></p>` : ''}${f.emp_note ? `<p class="small">${esc(tr('رد الموظف'))}: <span data-nt>${esc(f.emp_note)}</span></p>` : ''}
      ${f.emp_answer === 'agreed' ? `<p class="small ok">${esc(tr('وافق الموظف كتابيا في وعد'))} · ${a3T(f.emp_answer_at)} · ${esc(tr('الأقساط'))} <span class="num">${f.inst}</span></p>` : ''}${f.paid_on ? `<p class="small">${esc(tr('سُددت في'))} ${fdate(f.paid_on)}</p>` : ''}
      ${a3FilesHtml(fs, f.status)}<div class="row" style="gap:6px;flex-wrap:wrap;margin-top:12px">${st === 'open' ? `<button type="button" class="btn" id="ffe">${esc(tr('تعديل'))}</button><button type="button" class="btn pri" id="ffd">${esc(tr('القرار'))}</button>` : ''}
        ${st === 'objected' ? `<button type="button" class="btn pri" id="ffc">${esc(tr('تتحملها المنشأة'))}</button>` : ''}${st === 'company' ? `<button type="button" class="btn pri" id="ffp">${esc(tr('تسجيل السداد'))}</button>` : ''}
        ${st === 'agreed' && isHR() ? `<button type="button" class="btn pri" id="ffk">${esc(tr('تقسيط من الراتب'))}</button>` : ''}${['open', 'company', 'waiting', 'objected', 'agreed'].includes(st) ? `<button type="button" class="btn danger" id="ffv">${esc(tr('إلغاء'))}</button>` : ''}</div>`, { wide: true });
    a3FilesBind(d, 'fine', f.id, () => open(f));
    a3Act(d, '#ffe', () => form(f));
    a3Act(d, '#ffd', () => modal(tr('من يتحمل المخالفة'), `<div class="fg">${field('القرار', `<select name="b"><option value="company">${esc(tr('تتحملها المنشأة'))}</option><option value="employee">${esc(tr('يتحملها الموظف (بموافقته الكتابية)'))}</option></select>`, 'wide')}${field('السبب', inp('n', '', 'required maxlength="500"'), 'wide')}</div>`,
      { onOk: async v => { await db.rpc('fleet_fine_decide', { p_id: f.id, p_bearer: v.b, p_note: v.n }); toast(tr('تم الحفظ')); route(); } }));
    a3Act(d, '#ffc', () => modal(tr('تتحملها المنشأة'), field('السبب', inp('n', '', 'required maxlength="500"'), 'wide'), { onOk: async v => { await db.rpc('fleet_fine_decide', { p_id: f.id, p_bearer: 'company', p_note: v.n }); route(); } }));
    a3Act(d, '#ffp', () => modal(tr('تسجيل السداد'), `<div class="fg">${field('من', `<select name="a">${opt('1120', tr('البنك'))}${opt('1110', tr('الصندوق'))}</select>`)}${field('التاريخ', inp('d', today(), 'type="date" required max="' + today() + '"'))}</div><p class="small muted">${esc(tr('يُسجل مصروفا على السيارة ويُقيد في الدفاتر إن كانت المالية مفعلة.'))}</p>`,
      { onOk: async v => { await db.rpc('fleet_fine_pay', { p_id: f.id, p_from: v.a, p_day: v.d }); toast(tr('تم الحفظ')); route(); } }));
    a3Act(d, '#ffk', async () => { const r = await db.rpc('fleet_fine_deduct', { p_id: f.id }); toast(tr('أُرسل طلب السلفة للاعتماد')); route(); return r; });
    a3Act(d, '#ffv', () => modal(tr('إلغاء المخالفة'), field('السبب', inp('n', '', 'required maxlength="300"'), 'wide'), { ok: 'إلغاء', onOk: async v => { await db.rpc('fleet_fine_void', { p_id: f.id, p_reason: v.n }); route(); } }));
  };
  bindRows($('#ffl', box), rows, open);
}
async function a3Acc(box, bt) {
  const [rows, sc, emps] = await Promise.all([db.get('fleet_accidents', { company_id: 'eq.' + S.cid, order: 'happened_at.desc', limit: 1000 }), db.rpc('fleet_schedule', { p_company: S.cid, p_from: today(), p_to: today() }), a3Emps()]);
  const vn = Object.fromEntries(sc.vehicles.map(v => [v.id, v.plate])), en = Object.fromEntries(emps.map(e => [e.id, e.full_name]));
  bt.innerHTML = `<button class="btn pri" id="fan">${esc(tr('+ حادث'))}</button><button class="btn" id="fax">${esc(tr('تصدير وطباعة'))}</button>`;
  box.innerHTML = `<p class="small muted">${esc(tr('رقم تقرير نجم أو المرور يُكتب يدويا: لا يرتبط وعد بهما. الإصلاح يفتح أمر صيانة تصحيحية للسيارة بفنيه وقطع غياره من المخزون.'))}</p>
    <div class="card" id="fal">${tbl([{ t: 'الرقم', h: a => `<span class="num">${esc(a.no)}</span>` }, { t: 'الوقت', h: a => a3T(a.happened_at) }, { t: 'السيارة', h: a => `<span data-nt>${esc(vn[a.vehicle_id] || '')}</span>` }, { t: 'السائق', h: a => `<span data-nt>${esc(en[a.emp_id] || '')}</span>` },
      { t: 'الخطأ', h: a => esc(tr(A3_FAULT[a.fault])) + (a.fault_pct != null ? ' <span class="num">' + a.fault_pct + '%</span>' : '') }, { t: 'التقدير', r: 1, h: a => a.damage_est != null ? money(a.damage_est) : '—' }, { t: 'المطالبة', h: a => admB(A3_CLAIM, a.claim_status) },
      { t: 'الحالة', h: a => admB({ open: ['مفتوح', 'wait'], closed: ['مغلق', 'ok'], void: ['ملغى', ''] }, a.status) }], rows, { empty: 'لا توجد حوادث', onRow: true })}</div>`;
  a3Act(bt, '#fax', () => exportMenu($('#fal', box), 'accidents', tr('الحوادث والتأمين')));
  const form = a => modal(tr(a ? 'تعديل الحادث' : 'حادث'), `<div class="fg">${field('السيارة', `<select name="vehicle" required>${sc.vehicles.map(v => opt(v.id, v.plate, a && a.vehicle_id)).join('')}</select>`)}
      ${field('وقت الحادث', inp('at', a ? ADM30.riyadh(a.happened_at).replace(' ', 'T') : '', 'type="datetime-local" required max="' + a3Now().slice(0, 16) + '"'))}${field('المكان', inp('place', a && a.place, 'maxlength="200"'))}
      ${field('السائق', `<select name="emp">${none(a && a.emp_id, tr('يحدده وعد من الرحلات والتسليم'))}${emps.map(e => opt(e.id, uT(e.full_name), a && a.emp_id)).join('')}</select>`)}
      ${field('ما حدث', `<textarea name="description" rows="3" maxlength="2000" required>${esc((a && a.description) || '')}</textarea>`, 'wide')}${field('إصابات', `<select name="injuries">${opt('false', tr('لا'), String(a && a.injuries))}${opt('true', tr('نعم'), String(a && a.injuries))}</select>`)}
      ${field('رقم تقرير نجم أو المرور', inp('report_no', a && a.report_no, 'maxlength="60" dir="ltr"'))}${field('الخطأ', `<select name="fault">${Object.entries(A3_FAULT).map(([k, v]) => opt(k, tr(v), a && a.fault)).join('')}</select>`)}
      ${field('نسبة خطأ سائقنا (%)', inp('fault_pct', a && a.fault_pct, 'type="number" min="0" max="100"'))}${field('تقدير الضرر', inp('damage', a && a.damage_est, 'type="number" min="0" step="0.01"'))}
      ${field('شركة التأمين', inp('insurer', a && a.insurer, 'maxlength="120"'))}${field('رقم الوثيقة', inp('policy_no', a && a.policy_no, 'maxlength="60" dir="ltr"'))}</div>`,
    { wide: true, onOk: async v => { if (a) v.id = a.id; v.at = ADM30.fromRiyadh(v.at); v.injuries = v.injuries === 'true'; await db.rpc('fleet_acc_save', { p_company: S.cid, p: v }); toast(tr('تم الحفظ')); route(); } });
  a3Act(bt, '#fan', () => form(null));
  const open = async a => {
    const fs = await a3Files('accident', a.id), op = a.status === 'open', cs = a.claim_status;
    const d = modal(a.no + ' · ' + (vn[a.vehicle_id] || ''), `<p class="small">${a3T(a.happened_at)}${a.place ? ' · <span data-nt>' + esc(uN(a.place)) + '</span>' : ''} · ${esc(tr('السائق'))}: <b data-nt>${esc(en[a.emp_id] || tr('غير محدد'))}</b>${a.injuries ? ' · <span class="badge bad">' + esc(tr('إصابات')) + '</span>' : ''}</p>
      <div class="card" style="white-space:pre-wrap" data-nt>${esc(a.description)}</div>
      <p class="small">${esc(tr('رقم تقرير نجم أو المرور'))}: <span class="num">${esc(a.report_no || '—')}</span> · ${esc(tr('الخطأ'))}: ${esc(tr(A3_FAULT[a.fault]))}${a.fault_pct != null ? ' <span class="num">' + a.fault_pct + '%</span>' : ''} · ${esc(tr('تقدير الضرر'))}: ${a.damage_est != null ? money(a.damage_est) : '—'}</p>
      <h3>${esc(tr('مطالبة التأمين'))} ${admB(A3_CLAIM, cs)}</h3><p class="small">${[a.insurer, a.policy_no && tr('الوثيقة') + ' ' + a.policy_no, a.claim_no && tr('المطالبة') + ' ' + a.claim_no].filter(Boolean).map(esc).join(' · ')}</p>
      <p class="small">${a.claim_amount != null ? esc(tr('المطالب به')) + ' ' + money(a.claim_amount) : ''}${a.approved_amount != null ? ' · ' + esc(tr('المعتمد')) + ' ' + money(a.approved_amount) : ''}${a.deductible != null ? ' · ' + esc(tr('نسبة التحمل')) + ' ' + money(a.deductible) : ''}${a.paid_amount != null ? ' · ' + esc(tr('المستلم')) + ' ' + money(a.paid_amount) : ''}</p>
      ${a.claim_note ? `<p class="small muted" data-nt>${esc(a.claim_note)}</p>` : ''}${a.repair_order ? `<p class="small">${esc(tr('أمر الإصلاح مفتوح في الصيانة'))} · <a href="#/breakdowns">${esc(tr('فتح'))}</a></p>` : ''}${a.close_note ? `<p class="small">${esc(tr('الإغلاق'))}: <span data-nt>${esc(a.close_note)}</span></p>` : ''}
      ${a3FilesHtml(fs, a.status)}<div class="row" style="gap:6px;flex-wrap:wrap;margin-top:12px">${op ? `<button type="button" class="btn" id="fae">${esc(tr('تعديل'))}</button>` : ''}
        ${op && cs === 'none' ? `<button type="button" class="btn" id="fcf">${esc(tr('تقديم مطالبة'))}</button>` : ''}${op && cs === 'filed' ? `<button type="button" class="btn" id="fca">${esc(tr('اعتمدتها الشركة'))}</button><button type="button" class="btn" id="fcr">${esc(tr('رفضتها الشركة'))}</button>` : ''}
        ${op && cs === 'approved' ? `<button type="button" class="btn" id="fcp2">${esc(tr('استُلم التعويض'))}</button>` : ''}${op && !a.repair_order ? `<button type="button" class="btn" id="far">${esc(tr('أمر إصلاح'))}</button>` : ''}
        ${op ? `<button type="button" class="btn pri" id="fac">${esc(tr('إغلاق الحادث'))}</button>` : ''}${op && cs === 'none' && !a.repair_order ? `<button type="button" class="btn danger" id="fav">${esc(tr('إلغاء'))}</button>` : ''}</div>`, { wide: true });
    a3FilesBind(d, 'accident', a.id, () => open(a));
    const claim = (to, body) => modal(tr('مطالبة التأمين'), `<div class="fg">${body}</div>`, { onOk: async v => { await db.rpc('fleet_acc_claim', { p_id: a.id, p_to: to, p: v }); toast(tr('تم الحفظ')); route(); } });
    a3Act(d, '#fae', () => form(a));
    a3Act(d, '#fcf', () => claim('filed', field('رقم المطالبة', inp('claim_no', '', 'required maxlength="60" dir="ltr"')) + field('المبلغ المطالب به', inp('amount', a.damage_est || '', 'type="number" min="0.01" step="0.01" required')) + field('شركة التأمين', inp('insurer', a.insurer, 'maxlength="120"')) + field('رقم الوثيقة', inp('policy_no', a.policy_no, 'maxlength="60" dir="ltr"')) + field('ملاحظة', inp('note', '', 'maxlength="500"'), 'wide')));
    a3Act(d, '#fca', () => claim('approved', field('المبلغ المعتمد', inp('amount', a.claim_amount, 'type="number" min="0" step="0.01" required')) + field('نسبة التحمل على المنشأة', inp('deductible', '', 'type="number" min="0" step="0.01"')) + field('ملاحظة', inp('note', '', 'maxlength="500"'), 'wide')));
    a3Act(d, '#fcr', () => claim('rejected', field('سبب الرفض', inp('note', '', 'required maxlength="500"'), 'wide')));
    a3Act(d, '#fcp2', () => claim('paid', field('المبلغ المستلم', inp('amount', a.approved_amount, 'type="number" min="0.01" step="0.01" required')) + field('ملاحظة', inp('note', '', 'maxlength="500"'), 'wide')));
    a3Act(d, '#far', async () => { await db.rpc('fleet_acc_repair', { p_id: a.id }); toast(tr('فُتح أمر إصلاح في الصيانة')); route(); });
    a3Act(d, '#fac', () => modal(tr('إغلاق الحادث'), field('ملاحظة الإغلاق', inp('n', '', 'required maxlength="500"'), 'wide'), { onOk: async v => { await db.rpc('fleet_acc_step', { p_id: a.id, p_to: 'closed', p_note: v.n }); route(); } }));
    a3Act(d, '#fav', () => modal(tr('إلغاء'), field('السبب', inp('n', '', 'required maxlength="500"'), 'wide'), { ok: 'إلغاء', onOk: async v => { await db.rpc('fleet_acc_step', { p_id: a.id, p_to: 'void', p_note: v.n }); route(); } }));
  };
  bindRows($('#fal', box), rows, open);
}
async function a3Sum(box, bt, q) {
  const from = (q && q.get('f')) || today().slice(0, 4) + '-01-01', to = (q && q.get('to')) || today();
  const rows = await db.rpc('fleet_summary', { p_company: S.cid, p_from: from, p_to: to });
  bt.innerHTML = `<button class="btn" id="fsx">${esc(tr('تصدير وطباعة'))}</button>`;
  box.innerHTML = `<form id="fsq" class="row" style="gap:6px;margin-bottom:10px">${field('من', inp('f', from, 'type="date"'))}${field('إلى', inp('to', to, 'type="date"'))}<button class="btn" style="align-self:end">${esc(tr('عرض'))}</button></form>
    <div class="card" id="fsl">${tbl([{ t: 'السيارة', h: v => `<b data-nt>${esc(v.plate)}</b> <span class="small muted" data-nt>${esc([v.make, v.model].filter(Boolean).join(' '))}</span>` }, { t: 'الرحلات', r: 1, h: v => `<span class="num">${v.trips}</span>` }, { t: 'الكيلومترات', r: 1, h: v => `<span class="num">${Number(v.km).toLocaleString('en')}</span>` },
      { t: 'المخالفات', r: 1, h: v => `<span class="num">${v.fines}</span>` }, { t: 'مبلغ المخالفات', r: 1, h: v => money(v.fines_amt) }, { t: 'منها على الموظفين', r: 1, h: v => money(v.fines_emp) }, { t: 'الحوادث', r: 1, h: v => `<span class="num">${v.accidents}</span>` }, { t: 'تعويضات مستلمة', r: 1, h: v => money(v.claims_paid) }], rows, { empty: 'لا توجد سيارات' })}</div>`;
  $('#fsq', box).onsubmit = e => { e.preventDefault(); const f = formData(e.target); location.hash = '#/fleet?t=sum&f=' + f.f + '&to=' + f.to; };
  a3Act(bt, '#fsx', () => exportMenu($('#fsl', box), 'fleet-summary', tr('ملخص السيارات')));
}
