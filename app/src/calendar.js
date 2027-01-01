/* ===== the unified calendar «التقويم» (#/calendar?m=YYYY-MM) =====
   One month of everything dated in Waad that the user may see — nothing new is stored, every source is read with the user's own
   permissions (RLS), so each person sees only their part: public holidays, leaves, meeting-room bookings, customer appointments,
   interviews, project tasks and milestones, document and contract expiries, payroll pay days, preventive maintenance.
   «تصدير .ics» downloads the month for Google / Outlook / Apple calendars (a file on the device; Waad syncs nothing; ics.js, stable UIDs). */
const CAL_K = { hol: ['إجازة رسمية', '#81988C'], leave: ['إجازة', '#1B6CC9'], room: ['قاعة اجتماعات', '#7a5cc7'], appt: ['موعد عميل', '#C9B27B'], intv: ['مقابلة', '#d9822b'],
  task: ['مهمة مشروع', '#142039'], ms: ['مرحلة مشروع', '#142039'], doc: ['انتهاء مستند', '#c0392b'], agr: ['انتهاء عقد', '#c0392b'], pay: ['صرف الرواتب', '#2e8b57'], mnt: ['صيانة', '#6b7280'], hear: ['جلسة قضائية', '#8e44ad'], board: ['اجتماع مجلس أو لجنة', '#C9B27B'], stat: ['موعد نظامي', '#b45309'] };
async function calEvents(ms, me) {
  const q = (t, p) => db.get(t, Object.assign({ company_id: 'eq.' + S.cid }, p)).catch(() => []);
  const ev = [], add = (k, d, t, href, d2) => { if (d) ev.push({ k, d: String(d).slice(0, 10), d2: d2 ? String(d2).slice(0, 10) : null, t, href }); };
  const [em, hol, lv, rb, ap, cd, tk, mst, ed, cdoc, agr, pr, mp] = await Promise.all([employeesMap().catch(() => ({})),
    q('holidays', { day: 'gte.' + ms, and: `(day.lte.${me})` }),
    q('requests', { kind: 'eq.leave', status: 'eq.approved', from_date: 'lte.' + me, to_date: 'gte.' + ms, select: 'id,employee_id,sub,from_date,to_date' }),
    q('room_bookings', { status: 'eq.booked', starts_at: 'gte.' + ms + 'T00:00:00+03:00', and: `(starts_at.lt.${CPM.addD(me, 1)}T00:00:00+03:00)`, select: 'id,title,starts_at' }),
    can('sales') ? q('bookings', { status: 'eq.booked', start_at: 'gte.' + ms + 'T00:00:00+03:00', and: `(start_at.lt.${CPM.addD(me, 1)}T00:00:00+03:00)`, select: 'id,name,start_at' }) : [],
    q('candidates', { interview_at: 'gte.' + ms + 'T00:00:00+03:00', and: `(interview_at.lt.${CPM.addD(me, 1)}T00:00:00+03:00)`, select: 'id,full_name,interview_at,opening_id' }),
    q('project_tasks', { due_date: 'gte.' + ms, and: `(due_date.lte.${me})`, status: 'neq.done', select: 'id,title,due_date,project_id,assignee_id' }),
    q('project_milestones', { end_date: 'gte.' + ms, and: `(end_date.lte.${me})`, select: 'id,name,end_date,project_id' }),
    q('employee_documents', { expiry_date: 'gte.' + ms, and: `(expiry_date.lte.${me})`, select: 'id,employee_id,title,doc_type,expiry_date' }),
    q('company_documents', { expiry_date: 'gte.' + ms, and: `(expiry_date.lte.${me})`, select: 'id,title,expiry_date' }),
    q('agreements', { end_date: 'gte.' + ms, and: `(end_date.lte.${me})`, status: 'eq.active', select: 'id,title,no,end_date' }),
    has('owner', 'admin', 'hr', 'finance') ? q('payroll_runs', { pay_date: 'gte.' + ms, and: `(pay_date.lte.${me})`, select: 'id,month,year,pay_date' }) : [],
    q('maint_plans', { active: 'eq.true', next_due: 'gte.' + ms, and: `(next_due.lte.${me})`, select: 'id,title,next_due' })]);
  const nm = id => ((em[id] || {}).full_name || '');
  hol.forEach(h => add('hol', h.day, h.name));
  lv.forEach(r => add('leave', r.from_date < ms ? ms : r.from_date, (r.employee_id === S.emp ? tr('إجازتي') : nm(r.employee_id)) + ' — ' + tr(r.sub === 'annual' ? 'سنوية' : r.sub === 'sick' ? 'مرضية' : 'إجازة'), '#/requests', r.to_date > me ? me : r.to_date));
  const mm = await db.rpc('my_meetings', { p_company: S.cid, p_from: ms, p_to: me }).catch(() => []), mmi = new Set(mm.map(x => x.id));   // 0309: meetings I am invited to, with a private one's title
  mm.forEach(b => add('room', b.starts_at, '👥 ' + saT(b.starts_at).slice(11) + ' ' + b.title + ' · ' + b.room, '#/rooms?d=' + saT(b.starts_at).slice(0, 10)));
  rb.filter(b => !mmi.has(b.id)).forEach(b => add('room', b.starts_at, saT(b.starts_at).slice(11) + ' ' + b.title, '#/rooms'));
  ap.forEach(b => add('appt', b.start_at, saT(b.start_at).slice(11) + ' ' + b.name, '#/bookings'));
  cd.forEach(c => add('intv', c.interview_at, tr('مقابلة') + ': ' + c.full_name, '#/recruit'));
  tk.forEach(t => add('task', t.due_date, t.title, '#/projects/' + t.project_id + '?t=plan'));
  if (S.emp && modOn('proj')) { const seen = new Set(tk.map(t => t.id)); (await db.rpc('my_project_tasks', { p_company: S.cid }).catch(() => [])).filter(t => t.status !== 'done' && t.due >= ms && t.due <= me && !seen.has(t.id)).forEach(t => add('task', t.due, t.title, '#/mypmo')); }   // 0376: given to me in a project I do not run
  mst.forEach(m => add('ms', m.end_date, m.name, '#/projects/' + m.project_id + '?t=plan'));
  ed.forEach(d => add('doc', d.expiry_date, (d.employee_id === S.emp ? tr('مستندي') : nm(d.employee_id)) + ' — ' + (d.title || tr((typeof DOC_T !== 'undefined' && DOC_T[d.doc_type]) || d.doc_type || '')), d.employee_id === S.emp ? '#/profile' : '#/docs'));
  cdoc.forEach(d => add('doc', d.expiry_date, d.title, '#/companydocs'));
  agr.forEach(a => add('agr', a.end_date, a.no + ' ' + a.title, '#/agreements'));
  pr.forEach(r => add('pay', r.pay_date, tr('صرف رواتب') + ' ' + r.month + '/' + r.year, '#/payroll/' + r.id));
  mp.forEach(m => add('mnt', m.next_due, m.title, '#/maintenance'));
  // 0307: hearings of my cases (or the legal team's) and my board meetings, already limited by the server
  (await db.rpc('gov_legal_dates', { p_company: S.cid, p_from: ms, p_to: me }).catch(() => [])).forEach(x => add(x.k, x.d, atLocal(x.at).slice(11) + ' ' + x.title + (x.place ? ' — ' + x.place : ''), x.k === 'hear' ? (legalR() ? '#/legal' : null) : govR() ? '#/gov' : '#/board'));
  if (typeof sdMonth === 'function') (await sdMonth(ms, me)).forEach(x => add('stat', x.d, x.t, '#/compliance?t=dates'));   // 0387
  return ev;
}
const calAdd = () => { const on = new Set(navItems().map(i => i.h)); return [[S.emp && '#/requests?new=1', 'إجازة أو استئذان'], [on.has('#/rooms') && '#/rooms', 'حجز قاعة اجتماعات'], [on.has('#/bookings') && '#/bookings', 'موعد عميل']].filter(x => x[0]); };
VIEWS['#/calendar'] = async (page, arg, q) => {
  const m = /^\d{4}-\d{2}$/.test((q && q.get('m')) || '') ? q.get('m') : today().slice(0, 7);
  const [y, mo] = m.split('-').map(Number), nd = new Date(Date.UTC(y, mo, 0)).getUTCDate(), ms = m + '-01', me = m + '-' + String(nd).padStart(2, '0');
  const shiftM = k => { const d = new Date(Date.UTC(y, mo - 1 + k, 1)); return d.toISOString().slice(0, 7); };
  const ev = await calEvents(ms, me);
  let off = new Set(JSON.parse((typeof LS !== 'undefined' && LS.get('waad.calOff')) || '[]'));
  const on = e => !off.has(e.k), dayEv = d => ev.filter(e => on(e) && (e.d2 ? e.d <= d && d <= e.d2 : e.d === d));
  const draw = () => {
    const first = new Date(Date.UTC(y, mo - 1, 1)).getUTCDay(), cells = [];
    for (let i = 0; i < first; i++) cells.push(null);
    for (let d = 1; d <= nd; d++) cells.push(m + '-' + String(d).padStart(2, '0'));
    const dn = LANG === 'en' ? [0, 1, 2, 3, 4, 5, 6].map(i => xMark(new Date(Date.UTC(2023, 0, 1 + i)).toLocaleDateString(dLoc(''), { weekday: 'short', timeZone: 'UTC' }))) : ['الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت'];
    page.innerHTML = `<div class="head"><div><h1>${esc(tr('التقويم'))}</h1><div class="muted small">${esc(tr('كل ما له تاريخ في وعد مما يحق لك رؤيته، في مكان واحد.'))}</div></div>
        <div class="row" style="gap:6px;align-items:center"><a class="btn sm" href="#/calendar?m=${shiftM(-1)}" aria-label="${esc(tr('الشهر السابق'))}">‹</a><b class="num">${m}</b><a class="btn sm" href="#/calendar?m=${shiftM(1)}" aria-label="${esc(tr('الشهر التالي'))}">›</a>
          <a class="btn sm" href="#/calendar">${esc(tr('اليوم'))}</a>${calAdd().length ? `<button class="btn sm pri" id="cadd">+ ${esc(tr('حدث'))}</button>` : ''}<button class="btn sm" id="cics">${esc(tr('تصدير .ics'))}</button></div></div>
      <div class="row" style="gap:6px;flex-wrap:wrap;margin-bottom:10px">${Object.entries(CAL_K).filter(([k]) => ev.some(e => e.k === k)).map(([k, [t, c]]) => `<label class="badge" style="cursor:pointer;border-inline-start:4px solid ${c}"><input type="checkbox" data-ck="${k}" ${off.has(k) ? '' : 'checked'} style="width:auto;margin-inline-end:4px">${esc(tr(t))} <span class="num">${ev.filter(e => e.k === k).length}</span></label>`).join('') || `<span class="muted small">${esc(tr('لا شيء في هذا الشهر'))}</span>`}</div>
      <div class="card" style="overflow-x:auto"><div style="display:grid;grid-template-columns:repeat(7,minmax(90px,1fr));gap:4px;min-width:640px">
        ${dn.map(x => `<div class="small muted" style="text-align:center">${esc(x)}</div>`).join('')}
        ${cells.map(d => { if (!d) return '<div></div>'; const es = dayEv(d), isT = d === today();
          return `<div class="calday" data-d="${d}" ${es.length ? `tabindex="0" role="button" aria-label="${esc(fdate(d) + ' · ' + es.length + ' ' + tr('مواعيد'))}"` : ''} style="min-height:84px;border:1px solid var(--line3);border-radius:8px;padding:4px;cursor:${es.length ? 'pointer' : 'default'};${isT ? 'outline:2px solid var(--acc, #217FE1)' : ''}">
            <div class="small num ${isT ? '' : 'muted'}"><b>${+d.slice(8)}</b></div>${es.slice(0, 3).map(e => `<div class="small" style="border-inline-start:3px solid ${CAL_K[e.k][1]};padding-inline-start:4px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis" title="${esc(e.t)}">${esc(e.t)}</div>`).join('')}${es.length > 3 ? `<div class="small muted">+${es.length - 3}</div>` : ''}</div>`; }).join('')}</div></div>`;
    $$('[data-ck]', page).forEach(c => c.onchange = () => { c.checked ? off.delete(c.dataset.ck) : off.add(c.dataset.ck); try { LS.set('waad.calOff', JSON.stringify([...off])); } catch (e) {} draw(); });
    $$('.calday[tabindex]', page).forEach(c => c.onkeydown = ev => { if (ev.key === 'Enter' || ev.key === ' ') { ev.preventDefault(); c.click(); } });   // the keyboard opens a day too
    $$('.calday', page).forEach(c => c.onclick = () => { const es = dayEv(c.dataset.d); if (!es.length) return;
      modal(fdate(c.dataset.d), `<ul style="padding-inline-start:18px;margin:0">${es.map(e => `<li style="margin:4px 0"><span class="badge" style="border-inline-start:4px solid ${CAL_K[e.k][1]}">${esc(tr(CAL_K[e.k][0]))}</span> ${e.href ? `<a href="${e.href}">${esc(e.t)}</a>` : esc(e.t)}${e.d2 && e.d2 !== e.d ? ` <span class="muted small num">${fdate(e.d)} – ${fdate(e.d2)}</span>` : ''}</li>`).join('')}</ul>`);
      $$('#dlg a[href^="#/"]').forEach(a => a.addEventListener('click', () => $('#dlg').close())); });
    if ($('#cadd', page)) $('#cadd', page).onclick = () => { const d = modal(tr('إضافة إلى التقويم'), `<p class="muted small" style="margin-top:0">${esc(tr('التقويم يجمع مواعيد الشاشات الأخرى. اختر ما تضيفه ويظهر هنا بعد حفظه.'))}</p><div class="row" style="gap:8px;flex-wrap:wrap">${calAdd().map(x => `<a class="btn" href="${x[0]}">${esc(tr(x[1]))}</a>`).join('')}</div>`);
      $$('a', d).forEach(a => a.addEventListener('click', () => d.close())); };
    $('#cics', page).onclick = () => {
      // 0338 (ics.js): the UID follows the record (its link and title), not its place in the list, so a newer month's file updates
      // the same events in Outlook / Google instead of adding them twice
      const h = s => { let x = 0; for (const c of String(s)) x = (x * 31 + c.codePointAt(0)) >>> 0; return x.toString(16); };
      icsSave('waad-' + m, ev.filter(on).map(e => ({ uid: ICS.uid(e.k, h((e.href || '') + '|' + e.t)), title: tr(CAL_K[e.k][0]) + ': ' + e.t, start: e.d, end: e.d2 || e.d, allDay: true })), { title: tr('التقويم') + ' ' + m });
    };
  };
  draw();
};
