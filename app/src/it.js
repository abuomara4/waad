'use strict';
/* ===== «تقنية المعلومات» (0225, 0232, 0289): the IT team's page (#/it) and every employee's own page (#/myit).
   The IT team = owner, system admin, or a member the owner named (it_team). 0289 made it a complete IT department: priority from
   impact × urgency, first-response and resolution targets (paused while waiting for the requester), escalation, support groups and
   on-call, attachments, rating and reopening, e-mail to ticket, knowledge base, major incidents with a status page, CMDB, the device's
   whole life (custody + fixed asset), licences, endpoints, certificates, access reviews and segregation of duties, security incidents,
   vulnerabilities, a controls register, backups, vendors, budget and a dashboard. The registers added by 0289 live in it_more.js.
   Every target and threshold is the company's own setting (team tab), not a legal rule. ===== */
const IT_CAT = { hardware: 'جهاز', software: 'برنامج', access: 'صلاحية أو حساب', network: 'شبكة وإنترنت', email: 'بريد إلكتروني', printer: 'طابعة', other: 'أخرى', onboarding: 'موظف جديد', offboarding: 'انتهاء خدمة', request: 'طلب خدمة' };
const IT_PRI = { low: 'منخفضة', normal: 'عادية', high: 'عالية', urgent: 'عاجلة' };
const IT_ST = { pending_approval: 'بانتظار الموافقة', rejected: 'مرفوض', open: 'جديد', in_progress: 'قيد العمل', waiting: 'بانتظار المستخدم', resolved: 'تم الحل', closed: 'مغلق' };
const IT_KIND = { laptop: 'حاسب محمول', desktop: 'حاسب مكتبي', phone: 'جوال', tablet: 'جهاز لوحي', monitor: 'شاشة', printer: 'طابعة', server: 'خادم', network: 'جهاز شبكة', storage: 'تخزين', other: 'أخرى' };
const IT_AST = { ordered: 'قيد الطلب', in_stock: 'في المخزن', assigned: 'مسلّم لموظف', repair: 'في الصيانة', retired: 'مستبعد', lost: 'مفقود', disposed: 'متلف' };
const IT_SWK = { subscription: 'اشتراك', perpetual: 'ترخيص دائم', free: 'مجاني', domain: 'نطاق (دومين)', cloud: 'خدمة سحابية' };
const IT_BILL = { monthly: 'شهري', yearly: 'سنوي', once: 'مرة واحدة' };
const IT_APPR = { none: 'بدون موافقة', manager: 'المدير المباشر', owner: 'المالك', admin: 'مدير النظام', hr: 'الموارد البشرية', finance: 'المالية', system_owner: 'مالك النظام' };
const IT_CHK = { normal: 'عادي', standard: 'قياسي (معتمد مسبقا)', emergency: 'طارئ' };
const IT_RISK = { low: 'منخفضة', medium: 'متوسطة', high: 'عالية' };
const IT_CHS = { draft: 'مسودة', submitted: 'بانتظار الاعتماد', approved: 'معتمد', rejected: 'مرفوض', done: 'نُفّذ', failed: 'فشل', cancelled: 'ملغى' };
const IT_PRS = { open: 'قيد التحليل', known_error: 'خطأ معروف وله حل مؤقت', resolved: 'حُلّت' };
// 0289: who is affected (impact) and how much the work stops (urgency) — the matrix gives the priority
const IT_IMP = { low: 'أنا فقط', medium: 'فريقي أو قسمي', high: 'المنشأة كلها أو العملاء' };
const IT_URG = { low: 'أستطيع العمل', medium: 'العمل أبطأ من المعتاد', high: 'العمل متوقف' };
const IT_SRC = { portal: 'طلب دعم تقني', email: 'البريد', system: 'النظام', catalog: 'كتالوج الخدمات', phone: 'الهاتف', major: 'حادث كبير' };
const IT_LIC = { user: 'لكل مستخدم', device: 'لكل جهاز', core: 'لكل نواة معالج', concurrent: 'متزامن', site: 'للموقع كاملا', subscription: 'اشتراك' };
const IT_DISP = { sold: 'بيع', recycled: 'إعادة تدوير', donated: 'تبرع', destroyed: 'إتلاف', returned_vendor: 'إعادة للمورد' };
const IT_EV = { ordered: 'طُلب', received: 'استُلم', assigned: 'سُلّم', returned: 'استُرجع', repair_out: 'أُرسل للصيانة', repair_in: 'عاد من الصيانة', maintenance: 'صيانة', audit: 'جرد', disposed: 'أُتلف', lost: 'فُقد', found: 'وُجد', note: 'ملاحظة' };
const IT_DEF_MATRIX = { high: { high: 'urgent', medium: 'high', low: 'normal' }, medium: { high: 'high', medium: 'normal', low: 'low' }, low: { high: 'normal', medium: 'low', low: 'low' } };
const itTeam = () => has('owner', 'admin', 'itadmin') || !!S.itTeam;   // «مدير التقنية» (0340) runs the desk, as it_cos() in the database
const itPriBadge = p => `<span class="badge ${p === 'urgent' ? 'bad' : p === 'high' ? 'wait' : ''}">${esc(tr(IT_PRI[p]))}</span>`;
const itStBadge = (t) => `<span class="badge ${['resolved', 'closed'].includes(t.status) ? 'ok' : t.due_at && new Date(t.due_at) < new Date() ? 'bad' : 'wait'}">${esc(tr(IT_ST[t.status]))}</span>`;
const itDT = v => v ? `<span class="num">${esc(saT(v))}</span>` : '—';
const itSel = (name, map, v, extra = '') => `<select name="${name}" ${extra}>${Object.entries(map).map(([k, x]) => opt(k, tr(x), v)).join('')}</select>`;
// the service-level state of a ticket: first response and resolution, each on time or late
function itSla(t) {
  if (['pending_approval', 'rejected'].includes(t.status)) return '';
  const now = new Date(), late = (at, due) => due && (at ? new Date(at) > new Date(due) : now > new Date(due));
  const r = t.response_due_at ? `<span class="badge ${late(t.first_response_at, t.response_due_at) ? 'bad' : t.first_response_at ? 'ok' : ''}" title="${esc(tr('أول استجابة'))}">${esc(tr('استجابة'))}</span>` : '';
  const s = `<span class="badge ${late(t.resolved_at, t.due_at) ? 'bad' : t.resolved_at ? 'ok' : ''}" title="${esc(tr('الحل'))}">${esc(tr('حل'))}</span>`;
  return r + ' ' + s + (t.status === 'waiting' ? ` <span class="badge">${esc(tr('متوقف'))}</span>` : '') + (t.esc_level ? ` <span class="badge bad">${esc(tr('مصعّد'))}</span>` : '');
}
const itStars = n => n ? `<span title="${n} / 5" aria-label="${n} / 5">${'★'.repeat(n)}${'☆'.repeat(5 - n)}</span>` : '';

// a knowledge-base article (counts a view; «this solved my problem» = a ticket avoided)
async function itKbOpen(id, onSolved) {
  const k = await db.rpc('it_kb_open', { p_id: id });
  const d = modal(k.no + ' · ' + uT(k.title), `<div style="white-space:pre-wrap">${esc(uT(k.body))}</div><p class="small muted">${esc(k.author || '')} · ${esc(fdate(k.updated_at))}</p>
    <div class="row" style="gap:6px;flex-wrap:wrap"><button type="button" class="btn pri" data-kbf="solved">${esc(tr('حلّت مشكلتي'))}</button><button type="button" class="btn" data-kbf="helpful">${esc(tr('مفيدة'))}</button><button type="button" class="btn" data-kbf="unhelpful">${esc(tr('غير مفيدة'))}</button></div>`);
  $$('[data-kbf]', d).forEach(b => b.onclick = () => busy(b, async () => { try { await db.rpc('it_kb_feedback', { p_id: id, p_kind: b.dataset.kbf }); } catch (e) { return toast(e.message); }
    toast(tr('شكرا لك')); if (b.dataset.kbf === 'solved') { d.close(); if (onSolved) onSolved(); } }));
}
const itKbList = rows => rows.length ? rows.map(k => `<a href="#" class="small" style="display:block;padding:3px 0" data-kb="${k.id}"><span class="num">${esc(k.no)}</span> ${esc(uT(k.title))}</a>`).join('') : '';

// a new ticket (any member): suggestions from the knowledge base while the subject is typed, screenshots attached
function itTicketForm(assets, cis) {
  const d = modal(tr('طلب دعم تقني'), `<div class="fg">${field('الموضوع', inp('subject', '', 'maxlength="200" required autocomplete="off"'), 'wide')}
    <div class="wide" id="itkbs" aria-live="polite"></div>
    ${field('النوع', `<select name="cat">${Object.entries(IT_CAT).filter(([k]) => !['onboarding', 'offboarding'].includes(k)).map(([k, v]) => opt(k, tr(v), 'hardware')).join('')}</select>`)}
    ${field('من المتأثر؟', itSel('imp', IT_IMP, 'low'))}${field('هل توقف العمل؟', itSel('urg', IT_URG, 'medium'))}
    ${assets && assets.length ? field('الجهاز (اختياري)', `<select name="asset"><option value="">—</option>${assets.map(a => opt(a.id, a.tag + ' · ' + tr(IT_KIND[a.kind]) + (a.model ? ' ' + a.model : ''))).join('')}</select>`) : ''}
    ${cis && cis.length ? field('الخدمة (اختياري)', `<select name="ci"><option value="">—</option>${cis.map(c => opt(c.id, uN(c.name))).join('')}</select>`) : ''}
    ${field('التفاصيل', `<textarea name="body" rows="4" maxlength="4000" placeholder="${esc(tr('ما المشكلة، ومتى بدأت، وما الذي جربته'))}"></textarea>`, 'wide')}
    ${filePick()}<p class="muted small wide">${esc(tr('تُحسب الأولوية من عدد المتأثرين ومدى توقف العمل، ويراها فريق التقنية ويعدّلها عند الحاجة.'))}</p></div>`, {
    ok: tr('إرسال'), wide: true, onOk: async f => {
      const fl = $('#mform input[type=file]');
      await saveWithFiles('ticket', { p_company: S.cid, p_category: f.cat, p_impact: f.imp, p_urgency: f.urg, p_subject: f.subject, p_body: f.body, p_asset: blank(f.asset), p_ci: blank(f.ci), p_kb: null }, fl && fl.files);
      toast(tr('وصل طلبك إلى فريق تقنية المعلومات')); route(); } });
  let tm = null;
  $('input[name=subject]', d).addEventListener('input', e => { clearTimeout(tm); const q = e.target.value.trim(); if (q.length < 4) { $('#itkbs', d).innerHTML = ''; return; }
    tm = setTimeout(async () => { const rows = await db.rpc('it_kb_search', { p_company: S.cid, p_q: q }).catch(() => []);
      const box = $('#itkbs', d); if (!box) return;
      box.innerHTML = rows.length ? `<div class="note"><b>${esc(tr('قد تجد الحل هنا قبل إرسال الطلب'))}</b>${itKbList(rows.slice(0, 5))}</div>` : '';
      $$('[data-kb]', box).forEach(a => a.onclick = ev => { ev.preventDefault(); d.close(); itKbOpen(a.dataset.kb, () => toast(tr('سعدنا بحل مشكلتك'))); }); }, 400); });
}

// 0376: the field's own name («نوع الجهاز»), not its key in the form (f1)
const itFormK = (c, k) => { const f = ((c && c.fields) || []).find(x => x.key === k); return k === 'level' ? tr('المستوى') : k === 'days' ? tr('المدة بالأيام') : f ? uT(f.label) : k; };
// 0376: what a user of Waad may do, in words. Permissions set for him by name replace what his job gives, so then they are what is shown
function itLevel(i) {
  if (i.source !== 'waad') return i.level || '—';
  const p = String(i.level || '').split(' · '), w = p.flatMap(x => x.split('، ')).map(x => x.trim()).filter(Boolean), roles = w.filter(x => ROLES[x]), perms = w.filter(x => !ROLES[x]), lead = roles.filter(x => ['admin', 'hr', 'finance', 'itadmin', 'manager'].includes(x));
  return (perms.length ? lead.map(x => tr(ROLES[x])).concat(perms.map(x => tr(FPERMS[x] || x))) : roles.map(x => tr(ROLES[x]))).join('، ') || '—';
}
// one ticket: notes, files, and the IT team's actions; the requester rates, reopens or closes
async function itTicketView(t) {
  const team = itTeam(), cats = t.form && t.catalog_id ? await db.get('it_catalog', { id: 'eq.' + t.catalog_id, select: 'id,fields' }).catch(() => []) : [];
  const [notes, tasks] = await Promise.all([db.get('it_ticket_notes', { ticket_id: 'eq.' + t.id, order: 'at' }).catch(() => []), db.get('it_ticket_tasks', { ticket_id: 'eq.' + t.id, order: 'sort' }).catch(() => [])]);
  const [mem, em, probs, groups, cis, majors] = team ? await Promise.all([membersNamed(), namesMap(),
    db.get('it_problems', { company_id: 'eq.' + S.cid, status: 'neq.resolved', select: 'id,no,title' }).catch(() => []), db.get('it_groups', { company_id: 'eq.' + S.cid, active: 'is.true', order: 'name' }).catch(() => []),
    db.get('it_cis', { company_id: 'eq.' + S.cid, status: 'eq.active', order: 'name', select: 'id,name' }).catch(() => []),
    db.get('it_majors', { company_id: 'eq.' + S.cid, status: 'in.(investigating,identified,monitoring)', select: 'id,no,title' }).catch(() => [])]) : [[], {}, [], [], [], []];
  // 0303: a ticket can belong to a project (IT projects run in the projects section)
  const projs = team ? await db.get('projects', { company_id: 'eq.' + S.cid, select: 'id,name', order: 'name' }).catch(() => []) : [];
  // 0376: a leaver's steps were all ticked while his access was still open and the laptop still with him
  const [ac, dv] = team && t.category === 'offboarding' && t.employee_id ? await Promise.all([db.get('it_access', { employee_id: 'eq.' + t.employee_id, revoked_on: 'is.null', select: 'system' }).catch(() => []), db.get('it_assets', { employee_id: 'eq.' + t.employee_id, status: 'eq.assigned', select: 'tag' }).catch(() => [])]) : [[], []];
  const left = [...ac.map(x => `${esc(tr('صلاحية'))} <b data-nt>${esc(x.system)}</b>`), ...dv.map(x => `${esc(tr('جهاز'))} <b class="num">${esc(x.tag)}</b>`)].join('، ');
  const nm = m => m.name;
  const mine = t.requester === S.session.user.id, done = ['resolved', 'closed'].includes(t.status);
  const d = modal(t.no + ' · ' + uT(t.subject), `<p class="small muted" style="margin-top:0">${esc(uT(t.requester_name) || '')} · ${esc(tr(IT_CAT[t.category]))} · ${itPriBadge(t.priority)} · ${itStBadge(t)}
      · ${esc(tr(IT_SRC[t.source] || ''))}${t.reopened ? ` · <span class="badge wait">${esc(tr('أعيد فتحه'))} ${t.reopened}</span>` : ''}${t.csat ? ' · ' + itStars(t.csat) : ''}</p>
    <p class="small" style="margin-top:0">${esc(tr('من المتأثر؟'))}: <b>${esc(tr(IT_IMP[t.impact] || ''))}</b> · ${esc(tr('هل توقف العمل؟'))}: <b>${esc(tr(IT_URG[t.urgency] || ''))}</b><br>
      ${esc(tr('أول استجابة'))}: ${t.first_response_at ? itDT(t.first_response_at) : esc(tr('لم تتم')) + (t.response_due_at ? ' · ' + esc(tr('المستهدف')) + ' ' + itDT(t.response_due_at) : '')} · ${esc(tr('مستهدف الحل'))} ${itDT(t.due_at)} ${itSla(t)}</p>
    ${t.body ? `<p style="white-space:pre-wrap">${esc(uT(t.body))}</p>` : ''}${t.resolution ? `<div class="note ok"><b>${esc(tr('الحل'))}:</b> ${esc(uT(t.resolution))}</div>` : ''}
    ${t.form ? `<div class="small">${Object.entries(t.form).map(([k, v]) => `<div>${esc(itFormK(cats.find(c => c.id === t.catalog_id), k))}: <b>${esc(v === true ? tr('نعم') : v === false ? tr('لا') : uT(v))}</b></div>`).join('')}</div>` : ''}
    ${t.csat_note ? `<p class="small">${esc(tr('تعليق التقييم'))}: ${esc(t.csat_note)}</p>` : ''}
    ${tasks.length ? `<h3>${esc(tr('خطوات التنفيذ'))} <span class="badge num">${tasks.filter(k => k.done).length} / ${tasks.length}</span></h3>${tasks.map(k => `<label class="small" style="display:flex;gap:8px;align-items:center;padding:3px 0"><input type="checkbox" data-itk="${k.id}" ${k.done ? 'checked' : ''} ${team ? '' : 'disabled'}> ${esc(uT(k.title))}${k.done_by_name ? ` <span class="muted">(${esc(k.done_by_name)})</span>` : ''}</label>`).join('')}` : ''}
    ${left ? `<div class="note warn small" data-left>${esc(tr('ما زال مفتوحا في السجل، وتأشير الخطوة لا يغلقه'))}: ${left}. <a href="#/it?t=access">${esc(tr('الصلاحيات'))}</a> · <a href="#/it?t=assets">${esc(tr('الأجهزة'))}</a></div>` : ''}
    <h3>${esc(tr('المتابعة'))}</h3>${notes.length ? notes.map(n => `<div class="small" style="border-bottom:1px solid var(--line);padding:6px 0"><b>${esc(uT(n.by_name) || '')}</b> <span class="muted num">${esc(saT(n.at))}</span><div style="white-space:pre-wrap" data-xm="it:${n.id}"${n.by_user === S.session.user.id ? ' data-mine' : ''}>${esc(uT(n.body))}</div></div>`).join('') : `<p class="muted small">${esc(tr('لا توجد ملاحظات بعد'))}</p>`}
    <div id="itfb" style="margin-top:8px"></div>
    ${mine && done && !t.csat ? `<div class="card" style="margin-top:10px"><b>${esc(tr('قيّم الحل'))}</b><div class="row" style="gap:4px;margin:6px 0" role="radiogroup" aria-label="${esc(tr('قيّم الحل'))}">${[1, 2, 3, 4, 5].map(n => `<button type="button" class="btn sm" data-itr="${n}" aria-label="${n}">${'★'.repeat(n)}</button>`).join('')}</div>
      ${field('تعليق (اختياري)', `<input id="itrn" maxlength="1000">`)}</div>` : ''}
    <div class="fg" style="margin-top:10px">${field('ملاحظة', `<textarea id="itn" rows="2" maxlength="2000"></textarea>`, 'wide')}
    ${team ? field('الحالة', `<select id="its">${Object.entries(IT_ST).map(([k, v]) => opt(k, tr(v), t.status)).join('')}</select>`) + field('المكلّف', `<select id="ita">${none(t.assignee)}${mem.filter(m => (m.it && !m.gone) || m.user_id === t.assignee).map(m => opt(m.user_id, nm(m), t.assignee)).join('')}</select>`)
      + field('من المتأثر؟', `<select id="itim">${Object.entries(IT_IMP).map(([k, v]) => opt(k, tr(v), t.impact)).join('')}</select>`) + field('هل توقف العمل؟', `<select id="itur">${Object.entries(IT_URG).map(([k, v]) => opt(k, tr(v), t.urgency)).join('')}</select>`)
      + field('مجموعة الدعم', `<select id="itg">${none(t.group_id)}${groups.map(g => opt(g.id, uN(g.name), t.group_id)).join('')}</select>`) + (cis.length ? field('الخدمة أو العنصر', `<select id="itci">${none(t.ci_id)}${cis.map(c => opt(c.id, uN(c.name), t.ci_id)).join('')}</select>`) : '')
      + field('الحل', `<textarea id="itr" rows="2" maxlength="2000">${esc(t.resolution || '')}</textarea>`, 'wide')
      + (probs.length || t.problem_id ? field('مرتبط بمشكلة', `<select id="itp">${none(t.problem_id)}${probs.map(p => opt(p.id, p.no + ' · ' + uT(p.title), t.problem_id)).join('')}</select>`) : '')
      + (majors.length || t.major_id ? field('ضمن حادث كبير', `<select id="itmj">${none(t.major_id)}${majors.map(p => opt(p.id, p.no + ' · ' + uT(p.title), t.major_id)).join('')}</select>`) : '')
      + (projs.length || t.project_id ? field('المشروع', `<select id="itpj">${none(t.project_id)}${projs.map(p => opt(p.id, uN(p.name), t.project_id)).join('')}</select>`) : '') : ''}</div>`, {
    ok: tr('حفظ'), wide: true, onOk: async (f, dd) => {
      const note = $('#itn', dd).value.trim(); if (note) await db.rpc('it_ticket_note', { p_id: t.id, p_body: note });
      if (team) {
        const imp = $('#itim', dd).value, urg = $('#itur', dd).value, g = blank($('#itg', dd).value), ci = $('#itci', dd) ? blank($('#itci', dd).value) : t.ci_id;
        if (imp !== t.impact || urg !== t.urgency || (g || null) !== (t.group_id || null) || (ci || null) !== (t.ci_id || null)) await db.rpc('it_ticket_triage', { p_id: t.id, p_impact: imp, p_urgency: urg, p_group: g, p_ci: ci });
        await db.rpc('it_ticket_update', { p_id: t.id, p_status: $('#its', dd).value, p_assignee: blank($('#ita', dd).value), p_resolution: blank($('#itr', dd).value.trim()) });
        if ($('#itp', dd) && ($('#itp', dd).value || null) !== (t.problem_id || null)) await db.rpc('it_ticket_problem', { p_ticket: t.id, p_problem: blank($('#itp', dd).value) });
        if ($('#itmj', dd) && ($('#itmj', dd).value || null) !== (t.major_id || null)) await db.rpc('it_major_link', { p_ticket: t.id, p_major: blank($('#itmj', dd).value) });
        if ($('#itpj', dd) && ($('#itpj', dd).value || null) !== (t.project_id || null)) await db.rpc('it_project_link', { p_kind: 'ticket', p_id: t.id, p_project: blank($('#itpj', dd).value) });
      }
      route(); } });
  fileBox($('#itfb', d), 'it_files', 'ref_id', t.id).catch(() => {});
  const bar = $('.df', d);
  if (bar && mine && !done && !team) bar.insertAdjacentHTML('afterbegin', `<button type="button" class="btn" id="itcl">${esc(tr('إغلاق الطلب'))}</button>`);
  if (bar && mine && done) bar.insertAdjacentHTML('afterbegin', `<button type="button" class="btn" id="itro">${esc(tr('إعادة فتح الطلب'))}</button>`);
  if (bar && team && done && t.resolution) bar.insertAdjacentHTML('afterbegin', `<button type="button" class="btn" id="itkb">${esc(tr('مقالة معرفة من الحل'))}</button>`);
  $$('[data-itk]', d).forEach(c => c.onchange = async () => { try { await db.upd('it_ticket_tasks', { id: 'eq.' + c.dataset.itk }, { done: c.checked }); } catch (e) { c.checked = !c.checked; toast(e.message); } });
  const on = (s, fn) => { const b = $(s, d); if (b) b.onclick = fn; };
  on('#itcl', async () => { await db.rpc('it_ticket_update', { p_id: t.id, p_status: 'closed' }); d.close(); route(); });
  on('#itro', () => { d.close(); dlg(tr('إعادة فتح الطلب'), `<div class="fg">${field('لماذا لم يُحل؟', inp('why', '', 'required maxlength="500"'), 'wide')}</div>`, async f => { await db.rpc('it_ticket_reopen', { p_id: t.id, p_reason: f.why }); toast(tr('أُعيد فتح الطلب')); }); });
  on('#itkb', async () => { try { await db.rpc('it_kb_from', { p_ticket: t.id, p_problem: null }); toast(tr('أُنشئت مسودة مقالة في قاعدة المعرفة')); } catch (e) { toast(e.message); } });
  $$('[data-itr]', d).forEach(b => b.onclick = () => busy(b, async () => { try { await db.rpc('it_ticket_rate', { p_id: t.id, p_score: +b.dataset.itr, p_note: blank($('#itrn', d).value.trim()) }); toast(tr('شكرا على تقييمك')); d.close(); route(); } catch (e) { toast(e.message); } }));
  if (team && t.esc_level) db.rpc('it_esc_seen', { p_company: S.cid }).catch(() => {});
}

// a catalog request: the item's own form; an access item asks the level and, when temporary, the days
function itCatalogOrder(c, sys) {
  const fs = Array.isArray(c.fields) ? c.fields : [];
  const fld = x => { const nm = 'f_' + x.key, rq = x.required ? 'required' : '';
    if (x.type === 'select') return field(x.label, `<select name="${esc(nm)}" ${rq}><option value="">—</option>${(x.options || []).map(o => opt(o, o)).join('')}</select>`);
    if (x.type === 'number') return field(x.label, inp(nm, '', `type="number" step="any" ${rq}`));
    if (x.type === 'date') return field(x.label, `<input type="date" name="${esc(nm)}" ${rq}>`);
    if (x.type === 'yesno') return field(x.label, `<select name="${esc(nm)}" ${rq}><option value="">—</option>${opt('نعم', tr('نعم'))}${opt('لا', tr('لا'))}</select>`);
    return field(x.label, inp(nm, '', `maxlength="500" ${rq}`), x.type === 'long' ? 'wide' : ''); };
  const ch = (c.chain && c.chain.length ? c.chain : c.approver !== 'none' ? [c.approver] : []);
  const s = sys && c.system_id ? sys.find(x => x.id === c.system_id) : null;
  dlg(uN(c.name), `${c.description ? `<p class="muted small" style="margin-top:0">${esc(uT(c.description))}</p>` : ''}${ch.length ? `<p class="small">${esc(tr('يحتاج موافقة'))}: <b>${ch.map(x => esc(tr(IT_APPR[x] || x))).join(' ← ')}</b></p>` : ''}
    <div class="fg">${fs.filter(x => !(c.system_id && ['level', 'days'].includes(x.key))).map(fld).join('')}
    ${c.system_id ? field('المستوى', s && s.levels && s.levels.length ? `<select name="f_level"><option value="">${esc(c.level || '—')}</option>${s.levels.map(l => opt(l, l)).join('')}</select>` : inp('f_level', c.level || '', 'maxlength="80"'))
      + field('المدة بالأيام (للوصول المؤقت)', inp('f_days', c.access_days || '', 'type="number" min="1" max="365"')) : ''}
    ${field('التفاصيل', `<textarea name="body" rows="3" maxlength="4000"></textarea>`, 'wide')}</div>`,
    async f => { const form = {}; Object.keys(f).filter(k => k.startsWith('f_')).forEach(k => { if (String(f[k]).trim()) form[k.slice(2)] = String(f[k]).trim(); });
      await db.rpc('it_catalog_order', { p_item: c.id, p_body: f.body, p_form: form }); toast(tr('وصل طلبك')); }, { ok: tr('إرسال') });
}

/* ---------- every employee: status of the services, self-help, my tickets, my devices and access, what waits for me ---------- */
// a level of access in words: Waad's own roles and permissions are kept by their codes («accountant · employee · items، sales»); a level the
// company named itself stays as it is
const itPermW = l => l == null ? l : String(l).split(/(\s*[·،,+]\s*)/).map(x => ROLES[x] || FPERMS[x] ? tr(ROLES[x] || FPERMS[x]) : uN(x)).join('');
VIEWS['#/myit'] = async page => {
  const [tk, as, ac, cat, wait, st, my, rv, sys, secs] = await Promise.all([db.get('it_tickets', { company_id: 'eq.' + S.cid, requester: 'eq.' + S.session.user.id, order: 'created_at.desc' }).catch(() => []),
    S.emp ? db.get('it_assets', { employee_id: 'eq.' + S.emp, order: 'tag' }).catch(() => []) : [], S.emp ? db.get('it_access', { employee_id: 'eq.' + S.emp, revoked_on: 'is.null', order: 'system' }).catch(() => []) : [],
    db.get('it_catalog', { company_id: 'eq.' + S.cid, order: 'name' }).catch(() => []),
    db.get('it_tickets', { company_id: 'eq.' + S.cid, approver_user: 'eq.' + S.session.user.id, status: 'eq.pending_approval', order: 'created_at' }).catch(() => []),
    db.rpc('it_status', { p_company: S.cid }).catch(() => ({ services: [], incidents: [] })), db.rpc('it_my_alerts', { p_company: S.cid }).catch(() => ({})),
    db.get('it_review_items', { company_id: 'eq.' + S.cid, reviewer_user: 'eq.' + S.session.user.id, decision: 'is.null', order: 'person' }).catch(() => []),
    itTeam() ? db.get('it_systems', { company_id: 'eq.' + S.cid, select: 'id,name,levels' }).catch(() => []) : [], db.rpc('it_sec_mine', { p_company: S.cid }).catch(() => [])]);
  const SVC = { operational: ['يعمل', 'ok'], degraded: ['يعمل ببطء', 'wait'], outage: ['متوقف', 'bad'], maintenance: ['صيانة', 'wait'] };
  const MJ = { investigating: 'نتحقق من العطل', identified: 'عرفنا السبب', monitoring: 'نراقب بعد الإصلاح', resolved: 'عاد للعمل', closed: 'مغلق' };
  const openRv = rv.filter(i => i.decision == null);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('طلب دعم تقني'))}</h1><div class="muted">${esc(tr('ارفع طلبك لفريق تقنية المعلومات وتابعه هنا.'))}</div></div>
      <div class="row" style="gap:6px;flex-wrap:wrap"><button class="btn" id="itsec">${esc(tr('الإبلاغ عن حادث أمني'))}</button><button class="btn pri" id="itnew">${esc(tr('طلب دعم تقني'))}</button></div></div>
    ${st.incidents.length ? st.incidents.map(m => `<div class="note ${m.status === 'resolved' ? 'ok' : 'bad'}" style="margin-bottom:10px"><b>${esc(uT(m.title))}</b> <span class="badge">${esc(tr(MJ[m.status] || m.status))}</span>${m.service ? ` · ${esc(m.service)}` : ''}
        <div style="white-space:pre-wrap">${esc(m.notice || '')}</div><div class="small muted">${itDT((m.updates[0] || {}).at || m.started_at)}</div>
        ${m.status !== 'resolved' && !m.mine ? `<button type="button" class="btn sm" data-mjme="${m.id}">${esc(tr('أنا متأثر أيضا'))}</button>` : m.mine ? `<span class="small">${esc(tr('سجّلنا أنك متأثر'))}</span>` : ''}</div>`).join('') : ''}
    ${st.services.length ? `<div class="card" style="margin-bottom:14px"><h2>${esc(tr('حالة الأنظمة'))}</h2><div class="row" style="gap:8px;flex-wrap:wrap">${st.services.map(s => `<span class="badge ${(SVC[s.status] || [])[1] || ''}">${esc(uN(s.name))}: ${esc(tr((SVC[s.status] || [s.status])[0]))}</span>`).join('')}</div></div>` : ''}
    ${(my.pages || []).length ? `<div class="card" style="margin-bottom:14px"><h2>${esc(tr('استدعاءات المناوبة'))}</h2>${my.pages.map(p => `<div class="row" style="justify-content:space-between;gap:8px;padding:4px 0"><span><span class="num">${esc(p.no)}</span> ${esc(uT(p.subject))} · ${itDT(p.at)}</span><button type="button" class="btn sm pri" data-pga="${p.id}">${esc(tr('استلمت'))}</button></div>`).join('')}</div>` : ''}
    ${wait.length ? `<div class="card" id="itwait" style="margin-bottom:14px"><h2>${esc(tr('طلبات بانتظار موافقتك'))}</h2>${wait.map(w => `<div class="row" style="justify-content:space-between;gap:8px;border-bottom:1px solid var(--line);padding:6px 0;flex-wrap:wrap"><span><span class="num">${esc(w.no)}</span> <b>${esc(uT(w.subject))}</b> · ${esc(uT(w.requester_name) || '')}${w.approval_chain ? ` <span class="badge">${w.approval_step} / ${w.approval_chain.length}</span>` : ''}${w.body ? `<div class="small muted">${esc(uT(w.body))}</div>` : ''}
        ${w.form ? `<div class="small">${Object.entries(w.form).map(([k, v]) => `${esc(itFormK(cat.find(c => c.id === w.catalog_id), k))}: <b>${esc(v === true ? tr('نعم') : v === false ? tr('لا') : uT(v))}</b>`).join(' · ')}</div>` : ''}<div class="small bad" data-sod="${w.id}"></div></span>
      <span class="row" style="gap:6px"><button type="button" class="btn sm pri" data-itok="${w.id}">${esc(tr('موافقة'))}</button><button type="button" class="btn sm danger" data-itno="${w.id}">${esc(tr('رفض'))}</button></span></div>`).join('')}</div>` : ''}
    ${openRv.length ? `<div class="card" id="itrv" style="margin-bottom:14px"><h2>${esc(tr('مراجعة صلاحيات فريقك'))} <span class="badge num">${openRv.length}</span></h2><p class="muted small" style="margin-top:0">${esc(tr('أكّد كل صلاحية يحتاجها الموظف لعمله، واسحب ما لا يحتاجه.'))}</p>
      ${tbl([{ t: 'الموظف', h: i => esc(uT(i.person) || '—') }, { t: 'النظام', h: i => esc(i.system) + (i.privileged ? ` <span class="badge bad">${esc(tr('صلاحية مميزة'))}</span>` : '') }, { t: 'المستوى', h: i => esc(itLevel(i)) },
        { t: '', h: i => `<div class="row" style="gap:4px;flex-wrap:nowrap"><button class="btn sm" data-rvk="${i.id}">${esc(tr('إبقاء'))}</button><button class="btn sm danger" data-rvr="${i.id}">${esc(tr('سحب'))}</button></div>` }], openRv, { cards: true })}</div>` : ''}
    <div class="card" style="margin-bottom:14px"><h2>${esc(tr('ابحث عن حل'))}</h2><input id="itkq" placeholder="${esc(tr('اكتب المشكلة، مثل: نسيت كلمة المرور'))}" autocomplete="off"><div id="itkr" style="margin-top:6px"></div></div>
    ${cat.some(c => c.active) ? `<div class="card" style="margin-bottom:14px"><h2>${esc(tr('اطلب خدمة'))}</h2><div class="row" style="gap:8px;flex-wrap:wrap">${cat.filter(c => c.active).map(c => `<button type="button" class="btn" data-itcat="${c.id}" title="${esc(uT(c.description) || '')}">${esc(uN(c.name))}</button>`).join('')}</div></div>` : ''}
    <div class="card" id="itmine"><h2>${esc(tr('طلباتي'))}</h2>${tbl([{ t: 'الرقم', h: t => `<span class="num">${esc(t.no)}</span>` }, { t: 'الموضوع', h: t => esc(uT(t.subject)) + `<div class="small muted">${esc(tr(IT_CAT[t.category]))}</div>` },
      { t: 'الأولوية', h: t => itPriBadge(t.priority) }, { t: 'الحالة', h: t => itStBadge(t) + (t.status === 'resolved' && !t.csat ? ` <span class="badge wait">${esc(tr('قيّم الحل'))}</span>` : '') + (t.csat ? ' ' + itStars(t.csat) : '') },
      { t: 'التاريخ', h: t => `<span class="num">${esc(saT(t.created_at).slice(0, 10))}</span>` }], tk, { onRow: true, empty: 'لا توجد طلبات', cards: true })}</div>
    <div class="g2p">
      <div class="card"><h2>${esc(tr('أجهزتي'))}</h2>${tbl([{ t: 'الجهاز', h: a => `<b class="num">${esc(a.tag)}</b> ${esc(tr(IT_KIND[a.kind]))}<div class="small muted">${esc([a.brand, a.model].filter(Boolean).join(' '))}</div>` }, { t: 'منذ', h: a => fdate(a.assigned_on) }], as, { empty: 'لا توجد أجهزة مسجلة باسمك' })}
        <p class="small muted">${esc(tr('توقيع استلام الأجهزة في «توقيعاتي».'))} <a href="#/sign">${esc(tr('توقيعاتي'))}</a></p></div>
      <div class="card"><h2>${esc(tr('صلاحياتي في الأنظمة'))}</h2>${tbl([{ t: 'النظام', h: a => esc(a.system) + (a.level ? `<div class="small muted">${esc(a.level)}</div>` : '') }, { t: 'منذ', h: a => fdate(a.granted_on) + (a.expires_on ? `<div class="small muted">${esc(tr('حتى'))} ${esc(a.expires_on)}</div>` : '') }], ac, { empty: 'لا توجد صلاحيات مسجلة' })}</div></div>
    ${secs.length ? `<div class="card" style="margin-top:14px"><h2>${esc(tr('بلاغاتي الأمنية'))}</h2>${tbl([{ t: 'الرقم', h: s => `<span class="num">${esc(s.no)}</span>` }, { t: 'البلاغ', h: s => esc(uT(s.title)) }, { t: 'الحالة', h: s => esc(tr(IT_SECS[s.status] || s.status)) }], secs)}</div>` : ''}`;
  $('#itnew', page).onclick = async () => itTicketForm(as, await db.get('it_cis', { company_id: 'eq.' + S.cid, show_on_status: 'is.true', select: 'id,name', order: 'name' }).catch(() => []));
  $('#itsec', page).onclick = () => dlg(tr('الإبلاغ عن حادث أمني'), `<p class="small muted" style="margin-top:0">${esc(tr('رسالة مريبة، رابط ضغطته بالخطأ، جهاز مفقود، أو ملفات تغيرت فجأة: أبلغ فورا ولا تحذف شيئا.'))}</p>
    <div class="fg">${field('النوع', itSel('k', IT_SECK, 'phishing'))}${field('العنوان', inp('t', '', 'required maxlength="200"'), 'wide')}${field('ماذا حدث؟', `<textarea name="b" rows="4" maxlength="4000"></textarea>`, 'wide')}</div>`,
    async f => { const n = await db.rpc('it_sec_report', { p_company: S.cid, p_kind: f.k, p_title: f.t, p_body: f.b }); toast(tr('وصل بلاغك إلى فريق التقنية') + ' · ' + n); }, { ok: tr('إرسال') });
  bindRows($('#itmine', page), tk, t => itTicketView(t)); openById(tk, itTicketView);
  $$('[data-itcat]', page).forEach(b => b.onclick = () => itCatalogOrder(cat.find(x => x.id === b.dataset.itcat), sys));
  $$('[data-itok]', page).forEach(b => b.onclick = () => busy(b, async () => { await db.rpc('it_request_decide', { p_id: b.dataset.itok, p_ok: true }); toast(tr('تمت الموافقة')); route(); }));
  $$('[data-itno]', page).forEach(b => b.onclick = () => dlg(tr('سبب الرفض'), `<div class="fg">${field('السبب', inp('why', '', 'required maxlength="300"'), 'wide')}</div>`,
    async f => { await db.rpc('it_request_decide', { p_id: b.dataset.itno, p_ok: false, p_note: f.why }); }));
  $$('[data-sod]', page).forEach(x => db.rpc('it_sod_check', { p_ticket: x.dataset.sod }).then(r => { if (r && r.length) x.textContent = tr('تعارض في الصلاحيات') + ': ' + r.join('، '); }).catch(() => {}));
  $$('[data-pga]', page).forEach(b => b.onclick = () => busy(b, async () => { await db.rpc('it_page_ack', { p_id: b.dataset.pga }); route(); }));
  $$('[data-mjme]', page).forEach(b => b.onclick = () => busy(b, async () => { await db.rpc('it_major_affected', { p_id: b.dataset.mjme }); toast(tr('سجّلنا أنك متأثر')); route(); }));
  $$('[data-rvk]', page).forEach(b => b.onclick = () => busy(b, async () => { await db.rpc('it_review_decide', { p_item: b.dataset.rvk, p_keep: true }); route(); }));
  $$('[data-rvr]', page).forEach(b => b.onclick = () => dlg(tr('سحب الصلاحية'), `<div class="fg">${field('السبب', inp('why', '', 'required maxlength="300"'), 'wide')}</div>`,
    async f => { await db.rpc('it_review_decide', { p_item: b.dataset.rvr, p_keep: false, p_note: f.why }); }));
  let tm = null;
  $('#itkq', page).oninput = e => { clearTimeout(tm); const q = e.target.value.trim(); tm = setTimeout(async () => { const box = $('#itkr', page); if (!box) return;
    if (q.length < 3) { box.innerHTML = ''; return; }
    const rows = await db.rpc('it_kb_search', { p_company: S.cid, p_q: q }).catch(() => []);
    box.innerHTML = itKbList(rows) || `<p class="muted small">${esc(tr('لم نجد مقالة، ارفع طلب دعم تقني'))}</p>`;
    $$('[data-kb]', box).forEach(a => a.onclick = ev => { ev.preventDefault(); itKbOpen(a.dataset.kb); }); }, 350); };
};

/* ---------- the IT team ---------- */
// the sections of the IT page and their tabs (the registers added by 0289 are drawn by IT_MORE in it_more.js)
const IT_SECTIONS = [['desk', 'مكتب الخدمة', [['tickets', 'طلبات الدعم'], ['majors', 'الحوادث الكبرى'], ['kb', 'قاعدة المعرفة'], ['catalog', 'كتالوج الخدمات'], ['groups', 'المجموعات والمناوبة'], ['mail', 'البريد الوارد'], ['sla', 'مستوى الخدمة'], ['dash', 'لوحة المؤشرات']]],
  ['assets', 'الأصول والتهيئة', [['assets', 'الأجهزة'], ['audits', 'جرد الأجهزة'], ['cmdb', 'عناصر التهيئة'], ['software', 'البرامج والتراخيص'], ['endpoints', 'امتثال الأجهزة'], ['certs', 'الشهادات والنطاقات']]],
  ['sec', 'الأمن والحوكمة', [['access', 'صلاحيات الأنظمة'], ['reviews', 'مراجعات الصلاحيات'], ['systems', 'الأنظمة وفصل المهام'], ['secinc', 'الحوادث الأمنية'], ['phish', 'تمارين التصيّد'], ['vulns', 'الثغرات'], ['controls', 'سجل الضوابط'], ['backups', 'النسخ الاحتياطي والتعافي']]],
  ['plan', 'التخطيط والتغيير', [['changes', 'التغييرات'], ['releases', 'الإصدارات'], ['problems', 'المشكلات'], ['vendors', 'موردو التقنية'], ['budget', 'الميزانية والتكلفة'], ['alloc', 'تحميل التكلفة على الإدارات']]],
  ['team', 'الفريق والإعدادات', [['team', 'الفريق والإعدادات']]]];
const IT_ADV = ['cmdb', 'endpoints', 'vulns', 'controls'];   // the advanced registers (below)
VIEWS['#/it'] = async (page, arg, q) => {
  if (!itTeam()) { page.innerHTML = `<div class="note">${esc(tr('هذه الصفحة لفريق تقنية المعلومات. لمشكلة في جهازك أو برامجك افتح «طلب دعم تقني».'))} <a href="#/myit">${esc(tr('طلب دعم تقني'))}</a></div>`; return; }
  const tab = (q && q.get && q.get('t')) || 'tickets', sec = (IT_SECTIONS.find(s => s[2].some(x => x[0] === tab)) || IT_SECTIONS[0]);
  const emP = namesMap(); emP.catch(() => {});   // the staff list alongside the housekeeping (the alerts must follow it)
  await db.rpc('it_housekeep', { p_company: S.cid }).catch(() => {});
  const [al, em] = await Promise.all([db.rpc('it_alerts', { p_company: S.cid }), emP]);
  const en = id => (em[id] || {}).full_name || '—', act = Object.values(em).filter(e => onJob(e));
  const empSel = (n, v, req) => `<select name="${n}" ${req ? 'required' : ''}>${none(v)}${act.map(e => opt(e.id, uT(e.full_name) + ' (' + e.emp_no + ')', v)).join('')}</select>`;
  const L = (a, f) => (a || []).map(f);
  const alerts = [].concat(L(al.leavers_access, x => `${esc(tr('صلاحية مفتوحة لموظف انتهت خدمته'))}: <b>${esc(uN(x.name))}</b> · ${esc(x.system)}`),
    L(al.leavers_assets, x => `${esc(tr('جهاز لم يُسترد من موظف انتهت خدمته'))}: <b>${esc(uN(x.name))}</b> · <span class="num">${esc(x.tag)}</span>`),
    L(al.seats_over, x => `${esc(tr('مستخدمون أكثر من التراخيص'))}: <b>${esc(uN(x.name))}</b> <span class="num">${x.used} / ${x.seats}</span>`),
    L(al.renewals, x => `${esc(tr('تجديد اشتراك'))}: <b>${esc(uN(x.name))}</b> <span class="num">${esc(x.renews_on)}</span>${x.cost ? ' · ' + money(x.cost) : ''}`),
    L(al.warranty, x => `${esc(tr('ينتهي الضمان'))}: <span class="num">${esc(x.tag)} · ${esc(x.until)}</span>`),
    L(al.certs, x => `${esc(tr('تنتهي شهادة أو نطاق'))}: <b>${esc(uN(x.name))}</b> <span class="num">${esc(x.expires_on)}</span>`),
    L(al.contracts, x => `${esc(tr('آخر موعد لإشعار عدم التجديد'))}: <b>${esc(uT(x.title))}</b> · ${esc(x.vendor)} <span class="num">${esc(x.notice)}</span>`),
    L(al.access_ending, x => `${esc(tr('تنتهي صلاحية مؤقتة'))}: <b>${esc(uN(x.name))}</b> · ${esc(x.system)} <span class="num">${esc(x.until)}</span>`),
    L(al.backups, x => `${esc(tr('نسخة احتياطية تحتاج اختبار استرجاع'))}: <b>${esc(uN(x.name))}</b>${x.result === 'fail' ? ` <span class="badge bad">${esc(tr('فشل'))}</span>` : ''}`),
    L(al.sec_notify, x => `${esc(tr('حادث يمس بيانات شخصية لم يُبلّغ عنه'))}: <b>${esc(x.no)}</b> · ${esc(tr('المهلة'))} ${itDT(x.due)}`),
    al.vulns_late ? [`${esc(tr('ثغرات تجاوزت موعد معالجتها'))}: <b class="num">${al.vulns_late}</b>`] : [], al.reviews_late ? [`${esc(tr('مراجعات صلاحيات متأخرة'))}: <b class="num">${al.reviews_late}</b>`] : [],
    al.controls_late ? [`${esc(tr('خطط معالجة ضوابط متأخرة'))}: <b class="num">${al.controls_late}</b>`] : [], al.endpoints_bad ? [`${esc(tr('أجهزة غير ممتثلة'))}: <b class="num">${al.endpoints_bad}</b>`] : [],
    al.replace_due ? [`${esc(tr('أجهزة بلغت عمر الاستبدال'))}: <b class="num">${al.replace_due}</b>`] : []);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('تقنية المعلومات'))}</h1><div class="muted">${esc(tr('طلبات الدعم، وأجهزة المنشأة، والبرامج وتراخيصها، وصلاحيات الموظفين في الأنظمة.'))}</div></div>
      <a class="btn" href="#/myit">${esc(tr('طلب دعم تقني'))}</a></div>
    <div class="grid" style="margin-bottom:14px">${[['طلبات مفتوحة', al.tickets_open], ['متأخرة عن المستهدف', al.tickets_late, 1], ['تأخرت أول استجابة', al.response_late, 1], ['بلا مكلّف', al.unassigned], ['حوادث كبرى قائمة', al.majors, 1], ['حوادث أمنية مفتوحة', al.sec_open, 1], ['صلاحيات تحتاج مراجعة', al.review_due], ['تنبيهات', alerts.length]]
      .map(([t, v, b]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num ${b && v ? 'bad' : ''}">${v || 0}</div></div>`).join('')}</div>
    ${alerts.length ? `<details class="card" style="margin-bottom:14px" ${tab === 'tickets' ? 'open' : ''}><summary><b>${esc(tr('ما يحتاج انتباهك'))}</b> <span class="badge num">${alerts.length}</span></summary>${alerts.map(a => `<div class="small" style="padding:4px 0">• ${a}</div>`).join('')}</details>` : ''}
    <nav class="tabs ctabs" style="margin-bottom:6px;flex-wrap:wrap" aria-label="${esc(tr('أقسام تقنية المعلومات'))}">${IT_SECTIONS.map(s => `<a href="#/it?t=${s[2][0][0]}" class="${s === sec ? 'on' : ''}">${esc(tr(s[1]))}</a>`).join('')}</nav>
    ${sec[2].length > 1 ? `<nav class="tabs ctabs" style="margin-bottom:12px;flex-wrap:wrap">${sec[2].map(([k, t]) => `<a href="#/it?t=${k}" class="${k === tab ? 'on' : ''}">${esc(tr(t))}</a>`).join('')}</nav>` : ''}<div id="itbody"></div>`;
  // «زائدة» 2026-12-22: a small company's IT page without the heavy registers: CMDB, endpoint compliance, vulnerabilities and the controls
  // register sit behind «متقدم», open by themselves from 200 employees, when they hold an alert, or when opened by address
  { const adv = act.length >= 200 || LS.get('waad.itadv') === true || IT_ADV.includes(tab) || !!(al.vulns_late || al.controls_late || al.endpoints_bad);
    if (!adv) $$('nav.ctabs a', page).forEach(a => { const k = new URLSearchParams(a.getAttribute('href').split('?')[1] || '').get('t'); if (IT_ADV.includes(k)) a.remove(); });
    const nv = $$('nav.ctabs', page)[1]; if (nv && act.length < 200 && ['assets', 'sec'].includes(sec[0])) { nv.insertAdjacentHTML('beforeend', `<button type="button" class="btn sm ghost" id="itadv">${esc(tr(adv ? 'إخفاء الأقسام المتقدمة' : 'متقدم'))}</button>`);
      $('#itadv', page).onclick = () => { LS.set('waad.itadv', !adv); const h = '#/it?t=' + (IT_ADV.includes(tab) ? sec[2][0][0] : tab); if (location.hash === h) route(); else location.hash = h; }; } }
  const box = $('#itbody', page), ctx = { al, em, en, act, empSel };
  if (typeof IT_MORE !== 'undefined' && IT_MORE[tab]) return IT_MORE[tab](box, ctx);

  if (tab === 'tickets') {
    const tk = await db.get('it_tickets', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 500 });
    const me = S.session.user.id, flt = (q && q.get && q.get('f')) || 'all';
    const open = tk.filter(t => !['resolved', 'closed', 'rejected'].includes(t.status) && (flt === 'mine' ? t.assignee === me : flt === 'none' ? !t.assignee : flt === 'late' ? new Date(t.due_at) < new Date() : true)),
      done = tk.filter(t => ['resolved', 'closed', 'rejected'].includes(t.status));
    const cols = [{ t: 'الرقم', h: t => `<span class="num">${esc(t.no)}</span>` }, { t: 'الموضوع', h: t => esc(uT(t.subject)) + `<div class="small muted">${esc(uT(t.requester_name) || '')} · ${esc(tr(IT_CAT[t.category]))} · ${esc(tr(IT_SRC[t.source] || ''))}</div>` },
      { t: 'الأولوية', h: t => itPriBadge(t.priority) }, { t: 'الحالة', h: itStBadge }, { t: 'مستوى الخدمة', h: itSla }, { t: 'المكلّف', h: t => esc(t.assignee_name || '—') }, { t: 'المستهدف', h: t => itDT(t.due_at) }];
    box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:8px"><h2>${esc(tr('مفتوحة'))} <span class="badge num">${open.length}</span></h2>
        <div class="row" style="gap:6px;flex-wrap:wrap">${[['all', 'الكل'], ['mine', 'المسندة إلي'], ['none', 'بلا مكلّف'], ['late', 'المتأخرة']].map(([k, x]) => `<a class="btn sm ${k === flt ? 'pri' : ''}" href="#/it?t=tickets&f=${k}">${esc(tr(x))}</a>`).join('')}</div></div>
        ${tbl(cols, open, { onRow: true, empty: 'لا توجد طلبات مفتوحة', cards: true })}</div>
      <div class="card" style="margin-top:14px"><h2>${esc(tr('منتهية'))}</h2>${tbl(cols.concat([{ t: 'التقييم', h: t => itStars(t.csat) }]), done.slice(0, 100), { onRow: true, empty: 'لا توجد', cards: true })}</div>`;
    const cards = $$('.card', box); bindRows(cards[0], open, itTicketView); bindRows(cards[1], done.slice(0, 100), itTicketView); openById(tk, itTicketView);
    db.rpc('it_esc_seen', { p_company: S.cid }).catch(() => {});
  }

  if (tab === 'assets') {
    const [as, book] = await Promise.all([db.get('it_assets', { company_id: 'eq.' + S.cid, order: 'tag' }), db.rpc('it_asset_book', { p_company: S.cid }).catch(() => [])]);
    const bk = {}; book.forEach(b => bk[b.asset_id] = b);
    const view = a => itAssetView(a, ctx, bk[a.id]);
    box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:8px"><h2>${esc(tr('أجهزة المنشأة'))} <span class="badge num">${as.length}</span></h2>
        <div class="row" style="gap:6px;flex-wrap:wrap"><button class="btn" id="itlbl">${esc(tr('طباعة الملصقات'))}</button><button class="btn" id="itpo">${esc(tr('استلام من أمر شراء'))}</button><button class="btn pri" id="itan">${esc(tr('+ جهاز'))}</button></div></div>
      ${tbl([{ t: 'الجهاز', h: a => `<b class="num">${esc(a.tag)}</b> ${esc(tr(IT_KIND[a.kind]))}<div class="small muted">${esc([a.brand, a.model].filter(Boolean).join(' '))}${a.serial ? ' · <span dir="ltr">' + esc(a.serial) + '</span>' : ''}</div>` },
        { t: 'الحالة', h: a => `<span class="badge ${a.status === 'assigned' ? 'ok' : ['repair', 'lost', 'ordered'].includes(a.status) ? 'wait' : ''}">${esc(tr(IT_AST[a.status]))}</span>` },
        { t: 'الموظف', h: a => a.employee_id ? esc(en(a.employee_id)) + (em[a.employee_id] && em[a.employee_id].end_date ? ` <span class="badge bad">${esc(tr('انتهت خدمته'))}</span>` : '') : '—' },
        { t: 'الضمان', h: a => fdate(a.warranty_until) }, { t: 'الأصل الثابت', h: a => bk[a.id] ? `<span class="num">${esc(bk[a.id].code)}</span>` : '—' }, { t: 'التكلفة', r: 1, h: a => a.cost ? money(a.cost) : '—' }], as, { onRow: true, empty: 'لا توجد أجهزة مسجلة', cards: true })}</div>`;
    $('#itan', box).onclick = () => itAssetForm(null); bindRows(box, as, view); openById(as, view);
    $('#itpo', box).onclick = () => itReceivePo();
    $('#itlbl', box).onclick = () => { const w = document.createElement('div');
      w.innerHTML = `<div style="display:grid;grid-template-columns:repeat(3,1fr);gap:4mm">${as.filter(a => a.status !== 'disposed').map(a => `<div style="border:1px solid #999;padding:2mm;text-align:center;break-inside:avoid"><div style="font-size:9pt">${esc(S.company && uN(S.company.name) || '')}</div>${barcodeSvg(a.tag, { h: 30 })}<b style="font-size:10pt">${esc(a.tag)}</b></div>`).join('')}</div>`;
      printWith(w.firstElementChild, '@page{size:A4 portrait;margin:10mm}'); };
  }

  if (tab === 'software') return itSoftwareTab(box, ctx);
  if (tab === 'access') return itAccessTab(box, ctx);

  if (tab === 'catalog') {   // 0232 + 0289: what employees can request, its form, the approval chain and the access it grants
    const [items, sys] = await Promise.all([db.get('it_catalog', { company_id: 'eq.' + S.cid, order: 'name' }), db.get('it_systems', { company_id: 'eq.' + S.cid, order: 'name' }).catch(() => [])]);
    const T = { text: 'نص', long: 'نص طويل', number: 'رقم', date: 'تاريخ', select: 'قائمة', yesno: 'نعم / لا' };
    const fLines = c => (c && c.fields || []).map(x => [x.label, x.type, (x.options || []).join('، '), x.required ? '*' : ''].join(' | ')).join('\n');
    const parse = s => s.split('\n').map(l => l.trim()).filter(Boolean).map((l, i) => { const [lab, ty, op, rq] = l.split('|').map(x => (x || '').trim());
      const type = Object.keys(T).includes(ty) ? ty : Object.keys(T).find(k => tr(T[k]) === ty || T[k] === ty) || 'text';
      return { key: 'f' + (i + 1), label: lab.slice(0, 80), type, options: type === 'select' ? op.split(/[،,]/).map(x => x.trim()).filter(Boolean) : undefined, required: rq === '*' }; });
    const chainSel = (c, i) => `<select name="ch${i}"><option value="">—</option>${Object.entries(IT_APPR).filter(([k]) => k !== 'none').map(([k, v]) => opt(k, tr(v), c ? (c.chain || [])[i] || (i === 0 && !(c.chain || []).length && c.approver !== 'none' ? c.approver : '') : i === 0 ? 'manager' : '')).join('')}</select>`;
    const form = c => dlg(c ? uN(c.name) : tr('خدمة جديدة'), `<div class="fg">${field('اسم الخدمة', inp('name', c ? c.name : '', 'maxlength="120" required placeholder="' + esc(tr('مثال: جهاز محمول جديد')) + '"'))}
        ${field('النوع', `<select name="cat">${Object.entries(IT_CAT).filter(([k]) => !['onboarding', 'offboarding'].includes(k)).map(([k, v]) => opt(k, tr(v), c ? c.category : 'request')).join('')}</select>`)}
        ${field('مدة التنفيذ (أيام)', inp('days', c ? c.days : 3, 'type="number" min="1" max="60"'))}
        <div class="wide"><label>${esc(tr('سلسلة الموافقات بالترتيب'))}</label><div class="row" style="gap:6px;flex-wrap:wrap">${[0, 1, 2].map(i => chainSel(c, i)).join('')}</div></div>
        ${field('الوصف', inp('desc', c ? c.description || '' : '', 'maxlength="1000"'), 'wide')}
        ${field('حقول النموذج (سطر لكل حقل: الاسم | النوع | الخيارات | * للإلزامي)', `<textarea name="fields" rows="4" placeholder="${esc(tr('نوع الجهاز | قائمة | محمول، مكتبي | *'))}">${esc(fLines(c))}</textarea>`, 'wide')}
        <p class="muted small wide">${esc(tr('الأنواع'))}: ${Object.values(T).map(x => esc(tr(x))).join('، ')}</p>
        ${field('يمنح صلاحية في نظام', `<select name="sys">${none(c && c.system_id)}${sys.filter(s => !s.is_waad).map(s => opt(s.id, uN(s.name), c && c.system_id)).join('')}</select>`)}${field('المستوى الافتراضي', inp('lvl', c ? c.level || '' : '', 'maxlength="80"'))}
        ${field('مدة الوصول بالأيام (فارغ = دائم)', inp('adays', c && c.access_days || '', 'type="number" min="1" max="365"'))}
        ${field('خطوات التنفيذ (سطر لكل خطوة)', `<textarea name="tasks" rows="4">${esc(c ? (c.tasks || []).join('\n') : '')}</textarea>`, 'wide')}
        ${c ? field('الحالة', `<select name="act">${opt('true', tr('متاحة'), String(c.active))}${opt('false', tr('موقوفة'), String(c.active))}</select>`) : ''}</div>`,
      async f => { const chain = [f.ch0, f.ch1, f.ch2].filter(Boolean);
        const row = { name: f.name.trim(), category: f.cat, approver: chain[0] && chain[0] !== 'system_owner' ? chain[0] : 'none', chain, days: +f.days || 3, description: blank(f.desc), fields: parse(f.fields || ''),
          system_id: blank(f.sys), level: blank(f.lvl), access_days: f.adays ? +f.adays : null, tasks: f.tasks.split('\n').map(x => x.trim()).filter(Boolean) };
        if (c) await db.upd('it_catalog', { id: 'eq.' + c.id }, Object.assign(row, { active: f.act === 'true' })); else await db.ins('it_catalog', Object.assign(row, { company_id: S.cid })); }, { wide: true });
    box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('كتالوج الخدمات'))}</h2><button class="btn pri" id="itcn">${esc(tr('+ خدمة'))}</button></div>
      <p class="muted small" style="margin-top:0">${esc(tr('يطلبها الموظف من «طلب دعم تقني» بنموذجها. تمر على سلسلة الموافقات بالترتيب، ثم تفتح لفريق التقنية بخطواتها. خدمة الصلاحية تُسجَّل عند إنجازها في سجل الصلاحيات، وتنتهي وحدها إن كانت مؤقتة.'))}</p>
      ${tbl([{ t: 'الخدمة', h: c => `<b>${esc(uN(c.name))}</b>${c.active ? '' : ` <span class="badge">${esc(tr('موقوفة'))}</span>`}<div class="small muted">${esc(uT(c.description) || '')}</div>` },
        { t: 'الموافقات', h: c => ((c.chain && c.chain.length ? c.chain : [c.approver])).map(x => esc(tr(IT_APPR[x] || x))).join(' ← ') }, { t: 'الحقول', r: 1, h: c => (c.fields || []).length },
        { t: 'الخطوات', r: 1, h: c => (c.tasks || []).length }, { t: 'المدة', h: c => `<span class="num">${c.days}</span> ${esc(tr('يوم'))}` }], items, { onRow: true, empty: 'لا توجد خدمات', cards: true })}</div>`;
    $('#itcn', box).onclick = () => form(null); bindRows(box, items, form);
  }

  if (tab === 'changes') return itChangesTab(box, ctx);

  if (tab === 'problems') {   // 0232: repeated incidents grouped under a problem; 0289: a known error becomes an article
    const [pr, tk] = await Promise.all([db.get('it_problems', { company_id: 'eq.' + S.cid, order: 'created_at.desc' }), db.get('it_tickets', { company_id: 'eq.' + S.cid, problem_id: 'not.is.null', select: 'id,no,subject,problem_id' })]);
    const form = p => { const d = dlg(p ? p.no + ' · ' + uT(p.title) : tr('مشكلة جديدة'), `<div class="fg">${field('المشكلة', inp('title', p ? p.title : '', 'maxlength="200" required'), 'wide')}
        ${field('الوصف', `<textarea name="d" rows="2" maxlength="4000">${esc(p ? p.description || '' : '')}</textarea>`, 'wide')}${field('السبب الجذري', `<textarea name="rc" rows="2" maxlength="4000">${esc(p ? p.root_cause || '' : '')}</textarea>`, 'wide')}
        ${field('الحل المؤقت', `<textarea name="wa" rows="2" maxlength="4000">${esc(p ? p.workaround || '' : '')}</textarea>`, 'wide')}
        ${field('الحالة', `<select name="st">${Object.entries(IT_PRS).map(([k, v]) => opt(k, tr(v), p ? p.status : 'open')).join('')}</select>`)}
        ${p ? `<div class="wide small"><b>${esc(tr('الطلبات المرتبطة'))}:</b> ${tk.filter(t => t.problem_id === p.id).map(t => `<span class="num">${esc(t.no)}</span> ${esc(uT(t.subject))}`).join(' · ') || '—'}</div>
          <div class="wide"><button type="button" class="btn sm" id="prkb">${esc(tr('مقالة معرفة من الخطأ المعروف'))}</button></div><div class="wide" id="prf"></div>` : ''}</div>`,
      async f => { const row = { title: f.title.trim(), description: blank(f.d), root_cause: blank(f.rc), workaround: blank(f.wa), status: f.st, resolved_at: f.st === 'resolved' ? (p && p.resolved_at) || new Date().toISOString() : null };
        if (p) await db.upd('it_problems', { id: 'eq.' + p.id }, row); else await db.ins('it_problems', Object.assign(row, { company_id: S.cid })); }, { wide: true });
      if (p) { fileBox($('#prf', d), 'it_files', 'ref_id', p.id).catch(() => {}); $('#prkb', d).onclick = async () => { try { await db.rpc('it_kb_from', { p_ticket: null, p_problem: p.id }); toast(tr('أُنشئت مسودة مقالة في قاعدة المعرفة')); } catch (e) { toast(e.message); } }; } };
    box.innerHTML = `<div class="card"><div class="row" style="justify-content:space-between"><h2>${esc(tr('المشكلات'))}</h2><button class="btn pri" id="iprn">${esc(tr('+ مشكلة'))}</button></div>
      <p class="muted small" style="margin-top:0">${esc(tr('اجمع طلبات الدعم المتكررة تحت مشكلة واحدة، وسجّل سببها الجذري وحلها المؤقت. اربط الطلب بالمشكلة من نافذة الطلب.'))}</p>
      ${tbl([{ t: 'الرقم', h: p => `<span class="num">${esc(p.no)}</span>` }, { t: 'المشكلة', h: p => esc(uT(p.title)) }, { t: 'الطلبات', r: 1, h: p => tk.filter(t => t.problem_id === p.id).length },
        { t: 'الحالة', h: p => `<span class="badge ${p.status === 'resolved' ? 'ok' : 'wait'}">${esc(tr(IT_PRS[p.status]))}</span>` }], pr, { onRow: true, empty: 'لا توجد مشكلات', cards: true })}</div>`;
    $('#iprn', box).onclick = () => form(null); bindRows(box, pr, form);
  }

  if (tab === 'sla') {   // 0232 + 0289: first response and resolution per priority
    const to = today(), from = addDays(to, -90), rows = await db.rpc('it_sla_report', { p_company: S.cid, p_from: from, p_to: to });
    const pct = (a, b) => b ? `<b class="${a / b >= 0.9 ? 'ok' : 'bad'}">${Math.round(100 * a / b)}%</b>` : '—';
    box.innerHTML = `<div class="card"><h2>${esc(tr('مستوى الخدمة آخر 90 يوما'))}</h2>${tbl([{ t: 'الأولوية', h: r => itPriBadge(r.priority) }, { t: 'الطلبات', r: 1, h: r => r.n },
        { t: 'أول استجابة في الموعد', r: 1, h: r => pct(r.resp_met, r.responded) }, { t: 'متوسط أول استجابة (ساعة)', r: 1, h: r => r.avg_resp_hours == null ? '—' : r.avg_resp_hours },
        { t: 'تم حلها', r: 1, h: r => r.resolved }, { t: 'الحل في الموعد', r: 1, h: r => pct(r.met, r.resolved) },
        { t: 'مفتوحة ومتأخرة', r: 1, h: r => r.late_open ? `<span class="bad">${r.late_open}</span>` : 0 }, { t: 'متوسط وقت الحل (ساعة)', r: 1, h: r => r.avg_hours == null ? '—' : r.avg_hours }, { t: 'صُعّدت', r: 1, h: r => r.escalated || 0 }], rows, { empty: 'لا توجد طلبات' })}
      <p class="muted small">${esc(tr('المستهدفات من «الفريق والإعدادات». الوقت بانتظار رد المستخدم لا يُحتسب، ويُصعَّد الطلب لقائد المجموعة عند مضي النسبة المحددة من وقته ثم عند تجاوزه.'))}</p></div>`;
  }

  if (tab === 'team') return itTeamTab(box, ctx);
};
