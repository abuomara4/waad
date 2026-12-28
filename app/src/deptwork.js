'use strict';
/* ===== 0385 the department's work (loaded on first visit, build.py LAZY_VIEWS; menu, bell and home in deptworkw.js, pure parts in deptworkpure.js)
   #/mywork    the employee: what he did, his tasks, his percentage
   #/deptwork  his manager, HR and the owner: departments, logs waiting for a mark, tasks, people; #/deptwork/<employee> one person; ?task=<id> one task
   Every list is counted, searched and paged by the server (dwkList). ===== */
const dwkMark = { great: ['ممتاز', 'ok'], done: ['مكتمل', 'ok'], improve: ['يحتاج تحسين', 'wait'], redo: ['يعاد', 'bad'] };
const dwkState = { open: ['مفتوحة', 'info'], done: ['منتهية', 'ok'], cancelled: ['ملغاة', ''] };
const dwkBadge = ([t, c]) => `<span class="badge ${c}">${esc(tr(t))}</span>`;
const dwkNm = x => `<span data-nt>${esc((LANG === 'en' && x.name_en) || uT(x.name) || '')}</span>`;
const dwkDep = d => d ? `<span data-nt>${esc((LANG === 'en' && d.name_en) || uN(d.name) || '')}</span>` : esc(tr('بدون قسم'));
const dwkTxt = t => `<div class="wktx" data-nt dir="auto">${esc(t || '')}</div>`;
const dwkNum = n => `<span class="num">${esc(n)}</span>`;
const dwkPct = n => n == null ? '—' : `<span class="num">${+n}%</span>`;
const dwkBar = (n, t) => `<div class="wkbar" role="progressbar" aria-valuemin="0" aria-valuemax="100" aria-valuenow="${+n || 0}" aria-label="${esc(t || tr('نسبة الإنجاز'))}"><i style="width:${+n || 0}%"></i></div>`;
const dwkDay = l => l.kind === 'week' ? `${esc(tr('أسبوع'))} ${dwkNum(l.day)}` : dwkNum(l.day);
const dwkPer = { week: 'هذا الأسبوع', month: 'هذا الشهر', quarter: 'هذا الربع', year: 'هذه السنة' };
const dwkKpi = (t, v, sub, cls) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num ${cls || ''}">${v}</div>${sub ? `<div class="muted small">${sub}</div>` : ''}</div>`;
const dwkSel = (name, xs, v, lab) => `<select name="${name}" aria-label="${esc(tr(lab))}">${xs.map(([k, t]) => opt(k, tr(t), v)).join('')}</select>`;
const dwkGone = x => x.gone ? ' ' + dwkBadge(['انتهت خدمته', '']) : '';
const dwkFiles = fs => (fs || []).length ? `<div class="row wkfs">${fs.map(f => `<a href="#" data-wkf="${f.id}" data-nt>📎 ${esc(f.name)}</a>`).join('')}</div>` : '';
const dwkBindFiles = box => $$('[data-wkf]', box).forEach(a => a.onclick = e => { e.preventDefault(); openAttachment(a.dataset.wkf, 'work_files'); });
const dwkDue = t => { const late = t.status === 'open' && t.due < rToday() && +t.fig !== 100; return `<span class="${late ? 'bad' : 'muted'} small">${esc(tr(t.period === 'day' ? 'ليوم' : 'حتى'))} ${dwkNum(t.due)}${late ? ' · ' + esc(tr('متأخرة')) : ''}</span>`; };
const dwkGoal = t => t.target ? `<span class="small">${esc(tr('المستهدف'))}: ${dwkNum(r2(+t.target))}${t.unit ? ' <span data-nt>' + esc(uN(t.unit)) + '</span>' : ''}</span>` : '';
const dwkHead = t => `${t.important ? dwkBadge(['مهمة عاجلة', 'bad']) + ' ' : ''}<b data-nt dir="auto">${esc(uT(t.title))}</b>`;
const dwkRule = 'نسبة الموظف هي متوسط مهامه في الفترة، ونسبة القسم متوسط نسب موظفيه. تُحسب النسبة التي أكدها المدير، وقبل تأكيده النسبة التي كتبها الموظف، ومن لم يكتب يُحسب صفرا.';
const dwkUse = 'هذه الصفحة لمتابعة العمل فقط: لا يدخل منها شيء تلقائيا في الراتب أو الجزاءات أو التقييم السنوي.';
const dwkOkr = 'المهام هنا يراها صاحبها ومديروه فقط. أما «الأهداف (OKRs)» فأهداف ربع سنوية أو سنوية يراها كل من في المنشأة.';
const dwkNote = () => `<details class="small muted" style="margin:12px 0"><summary>${esc(tr('كيف تُحسب النسبة؟'))}</summary><p>${esc(tr(dwkRule))}</p><p>${esc(tr(dwkUse))}</p><p>${esc(tr(dwkOkr))}</p></details>`;

// a list that lives on the server: a search box, filters, a count, pages, export. o: fn(p) → {n, rows}; row(x) → html or cols for a table; lim; ph; filters (html of named selects and inputs); cap for the export
function dwkList(box, o) {
  let off = 0, seq = 0, t = 0; const lim = o.lim || 50;
  box.innerHTML = `<form class="row wkq" role="search"><input type="search" name="q" maxlength="80" placeholder="${esc(tr(o.ph))}" aria-label="${esc(tr(o.ph))}">${o.filters || ''}${o.name ? `<button type="button" class="btn sm" data-wkx>${esc(tr('تصدير وطباعة'))}</button>` : ''}</form>
    ${o.bar || ''}<div class="small muted" data-wkn aria-live="polite"></div><div data-wkb></div><div class="row" data-wkp style="gap:8px;margin-top:10px"></div>`;
  const f = $('form', box), ask = extra => o.fn(Object.assign({}, formData(f), extra));
  const show = async () => { const my = ++seq, body = $('[data-wkb]', box);
    try { const r = await ask({ off, lim }); if (my !== seq || !box.isConnected) return;
      if (!r.rows.length && off && r.n) { off = 0; return show(); }
      $('[data-wkn]', box).innerHTML = r.n ? `${esc(tr('العدد'))}: ${dwkNum(r.n)}` : '';
      body.innerHTML = o.cols ? tbl(o.cols, r.rows, { empty: tr(formData(f).q ? 'لا نتائج لبحثك' : o.empty), page: false, onRow: !!o.open, cards: true }) : r.rows.length ? r.rows.map(o.row).join('') : `<div class="empty muted">${esc(tr(formData(f).q ? 'لا نتائج لبحثك' : o.empty))}</div>`;
      if (o.open) bindRows(body, r.rows, o.open);
      dwkBindFiles(body); if (o.bind) o.bind(body, r.rows); msgTr(body);
      $('[data-wkp]', box).innerHTML = r.n > lim ? `<button type="button" class="btn sm" data-d="-1" ${off ? '' : 'disabled'}>${esc(tr('السابق'))}</button><span class="small num">${off + 1}–${off + r.rows.length} / ${r.n}</span><button type="button" class="btn sm" data-d="1" ${off + lim < r.n ? '' : 'disabled'}>${esc(tr('التالي'))}</button>` : '';
      $$('[data-d]', box).forEach(b => b.onclick = () => { off = Math.max(0, off + lim * +b.dataset.d); show().then(() => box.scrollIntoView({ block: 'start' })); });
    } catch (e) { if (my === seq) showErr(body, e); } };
  const again = () => { off = 0; return show(); };
  f.onsubmit = e => { e.preventDefault(); clearTimeout(t); again(); };
  f.oninput = e => { if (e.target.type !== 'search') return; clearTimeout(t); t = setTimeout(again, 300); };
  f.onchange = e => { if (e.target.type !== 'search') again(); };
  const x = $('[data-wkx]', box); if (x) x.onclick = () => busy(x, async () => { try {
    const cap = o.cap || 1000, r = await ask({ off: 0, lim: cap }), d = document.createElement('div');
    d.innerHTML = `<p>${esc(tr('العدد'))}: ${dwkNum(r.n)}</p>` + tbl(o.xcols || o.cols, r.rows, { empty: tr(o.empty), page: false }); msgTr(d);
    if (r.n > cap) toast(tr('الملف فيه أول') + ' ' + cap + ' ' + tr('صف. ضيّق البحث أو الفترة لبقية الصفوف')); await exportMenu(d, o.name, tr(o.name)); } catch (e) { toast(e.message); } });
  show(); return { again, show };
}

/* ---------------- the employee ---------------- */
const dwkMine = { open: 'مفتوحة', done: 'منتهية', all: 'كل المهام' };
VIEWS['#/mywork'] = async (page, arg, q) => {
  if (!S.emp) { page.innerHTML = `<div class="note">${esc(tr('هذه الصفحة لمن له ملف موظف.'))} <a href="#/deptwork">${esc(tr('عمل الأقسام'))}</a></div>`; return; }
  const per = dwkPer[q.get('p')] ? q.get('p') : 'month';
  const [m, open] = await Promise.all([db.rpc('mywork', { p_company: S.cid, p_kind: per }), db.rpc('mywork_tasks', { p_company: S.cid, p: { state: 'open', lim: 1000 } })]);
  const seen = () => db.rpc('work_seen', { p_company: S.cid }).then(() => { BELL_AT = 0; if (S.work) S.work.marked = S.work.tasks = S.work.confirmed = 0; drawNav(); }).catch(() => {});
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('عملي'))}</h1><div class="muted">${esc(tr('اكتب ما أنجزته، وتابع مهامك ونسبة إنجازك'))}</div><div class="muted small">${esc(tr('يقرأ ما تكتبه'))}: ${m.to ? `<span data-nt>${esc(uT(m.to))}</span>` : esc(tr('المالك'))}</div></div>
      <select id="wkper" aria-label="${esc(tr('الفترة'))}" style="width:auto">${Object.entries(dwkPer).map(([k, t]) => opt(k, tr(t), per)).join('')}</select></div>
    ${m.asked && !m.sent ? `<div class="note" id="wkask">${esc(tr('يطلب قسمك سجل عمل كل يوم عمل، ولم تكتب ما أنجزته اليوم بعد.'))}</div>` : ''}
    <div class="grid">${dwkKpi('نسبة إنجازي', dwkPct(m.pct), m.n ? esc(tr('المهام')) + ': ' + dwkNum(m.n) : esc(tr('لا مهام في هذه الفترة')))}${m.dept ? dwkKpi('نسبة إنجاز زملائي في القسم', dwkPct(m.dept.pct), m.dept.pct == null ? esc(tr('يظهر إذا كان معك خمسة زملاء أو أكثر لديهم مهام')) : dwkDep(m.dept) + ' · ' + esc(tr('تقريبا، حتى نهاية أمس'))) : ''}${dwkKpi('مهامي المفتوحة', m.open, m.late ? `<span class="bad">${esc(tr('متأخرة'))}: ${m.late}</span>` : '')}</div>
    ${dwkNote()}
    <form class="card" id="wknew" novalidate><h2>${esc(tr('ماذا أنجزت؟'))}</h2><div class="fg">
      ${field(tr('عن يوم'), `<select name="day">${DWP.days(m.today).map((d, i) => opt('day:' + d, (i === 0 ? tr('اليوم') + ' ' : i === 1 ? tr('أمس') + ' ' : '') + d, 'day:' + m.today)).join('')}${opt('week:' + m.today, tr('هذا الأسبوع كله'))}${DWP.lastWeek(m.today) ? opt('week:' + DWP.lastWeek(m.today), tr('الأسبوع الماضي كله')) : ''}</select>`)}
      <div>${`<label for="wktask">${esc(tr('مرتبط بمهمة (اختياري)'))}</label><select name="task" id="wktask">${none('', tr('بدون'))}${open.rows.map(t => `<option value="${t.id}" data-nt>${esc(uT(t.title))}</option>`).join('')}</select>`}</div>
      ${field(tr('ما أنجزته'), `<textarea name="body" rows="4" maxlength="4000" required placeholder="${esc(tr('مثال: أنهيت جرد الرف الأول وسلّمت ثلاث طلبات'))}"></textarea>`, 'wide')}${filePick()}</div>
      <div id="wkerr"></div><div class="row" style="margin-top:10px"><button class="btn pri" id="wksend">${esc(tr('إرسال لمديري'))}</button></div></form>
    <div class="card" id="wktasks"><h2>${esc(tr('مهامي'))}</h2><div></div></div><div class="card" id="wklogs"><h2>${esc(tr('سجل عملي'))}</h2><div></div></div>`;
  longSelects($('#wknew', page));
  $('#wkper', page).onchange = e => location.hash = '#/mywork?p=' + e.target.value;
  const tasks = dwkList($('#wktasks > div', page), { fn: p => db.rpc('mywork_tasks', { p_company: S.cid, p }), lim: 20, ph: 'ابحث في مهامي', name: 'مهامي', empty: 'لا توجد مهام',
    filters: dwkSel('state', Object.entries(dwkMine), 'open', 'الحالة'), row: dwkMyTask, bind: (box, rows) => $$('[data-wkt]', box).forEach(x => x.onclick = () => dwkProgress(rows.find(r => r.id === x.dataset.wkt))),
    xcols: [{ t: tr('المهمة'), h: t => esc(uT(t.title)) }, { t: tr('الموعد'), h: t => dwkNum(t.due) }, { t: tr('ما حققته'), h: t => esc(uN(t.note) || '') }, { t: tr('كتبت'), r: 1, h: t => dwkPct(t.pct) }, { t: tr('أكد المدير'), r: 1, h: t => dwkPct(t.ok) }, { t: tr('الحالة'), h: t => esc(tr(dwkState[t.status][0])) }] });
  dwkList($('#wklogs > div', page), { fn: p => db.rpc('mywork_logs', { p_company: S.cid, p }), lim: 20, ph: 'ابحث في سجل عملي', name: 'سجل عملي', empty: 'لم تكتب شيئا بعد',
    filters: dwkSel('state', [['all', 'الكل'], ['wait', 'لم يُقيَّم بعد'], ...Object.entries(dwkMark).map(([k, v]) => [k, v[0]])], 'all', 'الحالة'), row: dwkMyLog, bind: (box, rows) => dwkMyBind(box, rows, open.rows),
    xcols: [{ t: tr('التاريخ'), h: dwkDay }, { t: tr('ما أنجزته'), h: l => esc(uT(l.body)) }, { t: tr('التقييم'), h: l => l.mark ? esc(tr(dwkMark[l.mark][0])) : '—' }, { t: tr('الملاحظة'), h: l => esc(l.remark || '') }] });
  $('#wknew', page).onsubmit = async e => { e.preventDefault(); const f = formData(e.target), fs = [...$('[name=files]', e.target).files]; $('#wkerr', page).innerHTML = '';
    await busy($('#wksend', page), async () => { try {
      if (fs.length > 5) throw new Error(tr('حتى 5 ملفات في المرة')); const up = []; for (const x of fs) up.push(await readFile3(x));   // every file is checked before anything is saved
      const [kind, day] = f.day.split(':'), id = await db.rpc('work_log_save', { p_company: S.cid, p: { kind, day, body: f.body, task: f.task || null } });
      let bad = 0; for (const x of up) try { await db.ins('work_files', Object.assign({ company_id: S.cid, log_id: id, employee_id: S.emp }, x)); } catch (er) { bad++; }
      toast(tr(bad ? 'أُرسل السجل، ولم يُرفع بعض الملفات. أضفها من «تعديل»' : 'وصل سجلك لمديرك')); BELL_AT = 0; route(); } catch (er) { showErr($('#wkerr', page), er); } }); };
  seen();
  const go = { new: '#wknew', tasks: '#wktasks', logs: '#wklogs' }[q.get('t')]; if (go) { const el = $(go, page); el.scrollIntoView({ block: 'start' }); if (q.get('t') === 'new') $('textarea', el).focus({ preventScroll: true }); }
  return tasks;
};
const dwkFig = t => `${t.pct == null ? `<span class="muted small">${esc(tr('لم تُكتب نسبة بعد'))}</span>` : `<span class="small">${esc(tr('كتب الموظف'))}: <b>${dwkPct(t.pct)}</b></span>`}${t.ok == null ? '' : ` <span class="small">${esc(tr('أكد المدير'))}: <b>${dwkPct(t.ok)}</b>${t.ok !== t.ok_seen && t.ok_seen != null ? ` <span class="muted">(${esc(tr('كانت'))} ${dwkPct(t.ok_seen)})</span>` : ''}</span>`}${t.waiting ? ' ' + dwkBadge(['ينتظر تأكيد المدير', 'wait']) : ''}`;
const dwkMyTask = t => `<div class="wkl"><div class="row wkh"><span>${dwkHead(t)}${t.new ? ' ' + dwkBadge(['جديدة', 'info']) : ''}</span>${dwkBadge(dwkState[t.status])}</div>
  <div class="row small">${dwkDue(t)}${dwkGoal(t)}<span class="muted">${esc(tr('من'))} <span data-nt>${esc(uT(t.by || ''))}</span> · ${esc(tr(t.scope === 'dept' ? 'للقسم كله' : 'لأشخاص محددين'))}</span></div>${t.done ? `<div class="small muted">${esc(tr('تُعد منجزة إذا'))}: <span data-nt>${esc(uT(t.done))}</span></div>` : ''}
  ${dwkBar(t.fig)}<div class="row small">${dwkFig(t)}</div>${t.note ? dwkTxt(t.note) : ''}${t.reason ? `<div class="note small">${esc(tr('سبب تعديل النسبة'))}: <span data-nt>${esc(t.reason)}</span> · <span data-nt>${esc(uT(t.ok_name || ''))}</span></div>` : ''}
  ${t.status === 'open' ? `<button type="button" class="btn sm pri" data-wkt="${t.id}">${esc(tr(t.pct == null ? 'اكتب ما حققته' : 'تحديث ما حققته'))}</button>` : ''}</div>`;
function dwkProgress(t) {
  const d = modal(tr('ما حققته'), `<p>${dwkHead(t)}</p><div class="fg">${field(tr('ما حققته حتى الآن'), `<textarea name="note" rows="4" maxlength="2000" required>${esc(t.note || '')}</textarea>`, 'wide')}
    ${t.target ? field(tr('الرقم الذي حققته') + (t.unit ? ' (' + uN(t.unit) + ')' : ''), inp('val', t.val == null ? '' : +t.val, 'type="number" step="any" min="0" inputmode="decimal" required')) + `<div class="small muted" id="wkcalc" aria-live="polite"></div>` : field(tr('النسبة المئوية'), inp('pct', t.pct == null ? '' : t.pct, 'type="number" min="0" max="100" step="1" inputmode="numeric" required'))}</div>`,
    { ok: tr('حفظ'), onOk: async f => { await db.rpc('work_task_progress', { p_task: t.id, p: f }); toast(tr('تم الحفظ')); route(); } });
  if (t.target) { const v = $('[name=val]', d), c = () => { const p = v.value === '' ? null : DWP.pct(v.value, t.target); $('#wkcalc', d).textContent = tr('المستهدف') + ' ' + r2(+t.target) + (p == null ? '' : ' · ' + tr('النسبة') + ' ' + p + '%'); }; v.oninput = c; c(); }
}
const dwkMarked = l => l.mark ? `<div class="wkmk">${dwkBadge(dwkMark[l.mark])} <span class="small muted"><span data-nt>${esc(uT(l.by || ''))}</span> · ${dwkNum(saT(l.marked_at).slice(0, 10))}</span>${l.remark ? dwkTxt(l.remark) : ''}${l.reply ? `<div class="small muted">${esc(tr('رد الموظف'))}:</div>${dwkTxt(l.reply)}` : ''}</div>` : '';
const dwkEdited = l => l.edited ? `<div class="small warn">${esc(tr('عُدّل'))} ${dwkNum(saT(l.edited).slice(0, 16))}</div>` : '';
const dwkMyLog = l => `<div class="wkl"><div class="row wkh"><b>${dwkDay(l)}</b>${l.mark ? (l.new ? dwkBadge(['جديد', 'info']) : '') : dwkBadge(['لم يُقيَّم بعد', ''])}</div>${l.task_t ? `<div class="small muted">${esc(tr('المهمة'))}: <span data-nt>${esc(uT(l.task_t))}</span></div>` : ''}${dwkTxt(l.body)}${dwkEdited(l)}${dwkFiles(l.files)}${dwkMarked(l)}
  <div class="row">${l.mark ? (l.reply ? '' : `<button type="button" class="btn sm" data-wkr="${l.id}">${esc(tr('رد على التقييم'))}</button>`) : `${l.old ? '' : `<button type="button" class="btn sm" data-wke="${l.id}">${esc(tr('تعديل'))}</button>`}<button type="button" class="btn sm" data-wkd="${l.id}">${esc(tr('حذف'))}</button>`}</div></div>`;
function dwkMyBind(box, rows, tasks) {
  const of = k => rows.find(r => r.id === k);
  $$('[data-wkd]', box).forEach(b => sureBtn(b, async () => { try { await db.rpc('work_log_delete', { p_id: b.dataset.wkd }); toast(tr('تم الحذف')); route(); } catch (e) { toast(e.message); } }));
  $$('[data-wkr]', box).forEach(b => b.onclick = () => modal(tr('رد على التقييم'), dwkMarked(of(b.dataset.wkr)) + field(tr('ردك (مرة واحدة)'), '<textarea name="t" rows="3" maxlength="1000" required></textarea>'), { ok: tr('إرسال'), onOk: async f => { await db.rpc('work_log_reply', { p_id: b.dataset.wkr, p_text: f.t }); toast(tr('أُرسل ردك')); route(); } }));
  $$('[data-wke]', box).forEach(b => b.onclick = () => { const l = of(b.dataset.wke), known = !l.task || tasks.some(t => t.id === l.task);
    const d = modal(tr('تعديل السجل'), `<div class="fg">${field(tr('ما أنجزته'), `<textarea name="body" rows="5" maxlength="4000" required>${esc(l.body)}</textarea>`, 'wide')}
      <div class="wide"><label for="wketk">${esc(tr('مرتبط بمهمة (اختياري)'))}</label><select name="task" id="wketk">${none(l.task, tr('بدون'))}${known ? '' : `<option value="${l.task}" selected data-nt>${esc(uT(l.task_t || ''))}</option>`}${tasks.map(t => `<option value="${t.id}" data-nt${t.id === l.task ? ' selected' : ''}>${esc(uT(t.title))}</option>`).join('')}</select></div><div class="wide" id="wkfb"></div></div>`,
      { ok: tr('حفظ'), onOk: async f => { await db.rpc('work_log_save', { p_company: S.cid, p: { id: l.id, body: f.body, task: f.task || null } }); toast(tr('تم الحفظ')); route(); } });
    fileBox($('#wkfb', d), 'work_files', 'log_id', l.id); });
}

/* ---------------- the manager, HR and the owner ---------------- */
VIEWS['#/deptwork'] = async (page, arg, q) => {
  const per = dwkPer[q.get('p')] ? q.get('p') : 'month', [a, b] = DWP.span(per, rToday()), day = /^\d{4}-\d\d-\d\d$/.test(q.get('d') || '') ? q.get('d') : rToday();
  if (arg) return dwkPerson(page, arg, per);
  if (q.get('task')) return dwkTask(page, q.get('task'));
  let m; try { m = await db.rpc('deptwork', { p_company: S.cid, p_day: day, p_from: a, p_to: b }); } catch (e) { if (e.code !== '42501' && !/لمن له فريق/.test(e.message || '')) throw e; page.innerHTML = `<div class="note">${esc(tr('هذه الصفحة لمن له فريق أو قسم.'))} ${S.emp ? `<a href="#/mywork">${esc(tr('عملي'))}</a>` : ''}</div>`; return; }
  const ds = m.depts, sum = k => ds.reduce((n, d) => n + (+d[k] || 0), 0), wide = isHR(), w = sum('withtask'), avg = w ? Math.round(ds.reduce((n, d) => n + (+d.pct || 0) * d.withtask, 0) / w) : null;
  const tab = ['depts', 'in', 'tasks', 'people'].includes(q.get('t')) ? q.get('t') : wide ? 'depts' : 'in', dep = q.get('dep') || '';
  const url = o => { const u = Object.assign({ t: tab, p: per, d: day === rToday() ? '' : day, dep }, o); return '#/deptwork?' + Object.entries(u).filter(x => x[1]).map(([k, v]) => k + '=' + encodeURIComponent(v)).join('&'); };
  const canSet = m.can || ds.some(d => d.head);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('عمل الأقسام والفرق'))}</h1><div class="muted">${esc(tr('ما أنجزه كل موظف، والمهام ونسب الإنجاز'))}</div></div>
      <div class="row" style="gap:6px"><select id="wkper" aria-label="${esc(tr('الفترة'))}" style="width:auto">${Object.entries(dwkPer).map(([k, t]) => opt(k, tr(t), per)).join('')}</select>${canSet ? `<button type="button" class="btn pri" id="wkadd">${esc(tr('+ مهمة جديدة'))}</button>` : ''}</div></div>
    <div class="grid">${dwkKpi(day === rToday() ? 'كتبوا اليوم' : 'كتبوا في اليوم المختار', `${sum('sent')} / ${sum('acc')}`, sum('missing') ? `<span class="bad">${esc(tr('مطلوب منهم ولم يكتبوا'))}: ${sum('missing')}</span>` : m.workday ? '' : esc(tr('ليس يوم عمل')))}${dwkKpi('تنتظر التقييم', sum('wait'), sum('mine') !== sum('wait') ? esc(tr('منها لك أولا')) + ': ' + sum('mine') : '')}${dwkKpi('نسب تنتظر التأكيد', sum('confirm'), sum('confirm_mine') !== sum('confirm') ? esc(tr('منها لك أولا')) + ': ' + sum('confirm_mine') : '')}${dwkKpi('نسبة الإنجاز', dwkPct(avg))}</div>
    ${dwkNote()}
    <nav class="tabs" aria-label="${esc(tr('أقسام الصفحة'))}">${[['depts', 'الأقسام'], ['in', 'سجلات العمل'], ['tasks', 'المهام'], ['people', 'الموظفون']].map(([k, t]) => `<a href="${esc(url({ t: k }))}" class="${k === tab ? 'on' : ''}"${k === tab ? ' aria-current="page"' : ''}>${esc(tr(t))}</a>`).join('')}</nav><div class="card" id="wkmain"></div>`;
  $('#wkper', page).onchange = e => location.hash = url({ p: e.target.value });
  if (canSet) $('#wkadd', page).onclick = () => dwkForm(null, ds.filter(d => d.head && d.id), m.can, dep);
  const box = $('#wkmain', page), depF = dwkSel('dept', [], '', 'القسم').replace('></select>', `>${opt('', tr('كل الأقسام'), dep)}${ds.map(d => `<option value="${d.id || 'none'}"${(d.id || 'none') === dep ? ' selected' : ''} data-nt>${esc(d.id ? (LANG === 'en' && d.name_en) || uN(d.name) : tr('بدون قسم'))}</option>`).join('')}</select>`), deps = ds.length > 1 ? depF : '';
  const st = q.get('s') || '';
  if (tab === 'depts') {
    box.innerHTML = `<div class="row wkq"><input type="search" id="wkds" placeholder="${esc(tr('ابحث عن قسم أو مديره'))}" aria-label="${esc(tr('ابحث عن قسم أو مديره'))}"><label class="row" style="gap:6px">${esc(tr('اليوم'))} <input type="date" id="wkday" value="${esc(day)}" max="${rToday()}" style="width:auto"></label><button type="button" class="btn sm" id="wkdx">${esc(tr('تصدير وطباعة'))}</button></div><div id="wkdt"></div>
      <p class="small muted">${esc(tr('«طلب سجل يومي»: يصل موظفي القسم تذكير واحد بعد العصر إذا لم يكتبوا. بدونه يكتب من شاء ولا يصل أحدا تذكير.'))}</p>`;
    const cols = [{ t: tr('القسم'), h: d => dwkDep(d.id ? d : null) }, { t: tr('مديره'), h: d => d.boss ? `<span data-nt>${esc(uT(d.boss))}</span>` : '—' }, { t: tr('الموظفون'), r: 1, h: d => dwkNum(d.staff) }, { t: tr('كتبوا'), r: 1, h: d => dwkNum(d.sent) }, { t: tr('لم يكتبوا'), r: 1, h: d => dwkNum(Math.max(0, d.acc - d.sent)) },
      { t: tr('تنتظر التقييم'), r: 1, h: d => dwkNum(d.wait) }, { t: tr('نسبة الإنجاز'), r: 1, h: d => dwkPct(d.pct) }, { t: tr('طلب سجل يومي'), h: d => d.head ? `<button type="button" class="btn sm" data-ask="${d.id}" aria-pressed="${!!d.ask}">${esc(tr(d.ask ? 'مفعّل' : 'غير مفعّل'))}</button>` : d.id ? esc(tr(d.ask ? 'مفعّل' : 'غير مفعّل')) : '—' }];
    const draw = () => { const v = arWords($('#wkds', box).value), xs = ds.filter(d => arHit([d.name, d.name_en, d.boss].filter(Boolean).join(' ') || tr('بدون قسم'), v)), el = $('#wkdt', box);
      el.innerHTML = tbl(cols, xs, { empty: tr(ds.length ? 'لا نتائج لبحثك' : 'لا يوجد موظفون بعد'), page: false, onRow: true, cards: true }); bindRows(el, xs, d => location.hash = url({ t: 'people', dep: d.id || 'none' }));
      $$('[data-ask]', el).forEach(x => x.onclick = e => { e.stopPropagation(); busy(x, async () => { const d = ds.find(z => z.id === x.dataset.ask); try { await db.rpc('work_ask_set', { p_company: S.cid, p_dept: d.id, p_on: !d.ask }); toast(tr(d.ask ? 'أوقفت طلب السجل اليومي' : 'سيُطلب سجل عمل كل يوم عمل')); route(); } catch (er) { toast(er.message); } }); }); msgTr(el); };
    $('#wkds', box).oninput = draw; draw(); $('#wkday', box).onchange = e => e.target.value && (location.hash = url({ d: e.target.value }));
    $('#wkdx', box).onclick = () => { const d = document.createElement('div'); d.innerHTML = tbl(cols.slice(0, 7), ds, { page: false }); msgTr(d); exportMenu(d, 'عمل الأقسام', tr('عمل الأقسام') + ' ' + day); };
  } else if (tab === 'in') dwkInbox(box, { state: st, deps, can: m.can });
  else if (tab === 'tasks') dwkList(box, dwkTasksOpt({ deps, st, a, b, per }));
  else dwkList(box, { fn: p => db.rpc('deptwork_people', { p_company: S.cid, p: Object.assign({ day, from: a, to: b }, p) }), ph: 'ابحث بالاسم أو الرقم أو المسمى', name: 'عمل الموظفين', cap: 5000, empty: 'لا يوجد موظفون هنا', open: x => location.hash = '#/deptwork/' + x.id + '?p=' + per,
    filters: deps + dwkSel('state', [['', 'الكل'], ['missing', 'لم يكتبوا'], ['sent', 'كتبوا']], st, 'الحالة'),
    cols: [{ t: tr('الموظف'), h: x => dwkNm(x) + ` <span class="muted small num">${esc(x.no)}</span>` + dwkGone(x) }, { t: tr('القسم'), h: x => dwkDep(x.dept) }, { t: tr(day === rToday() ? 'اليوم' : 'اليوم المختار'), h: x => x.sent ? dwkBadge(['كتب', 'ok']) : !x.acc ? `<span class="muted small">${esc(tr('بلا حساب دخول'))}</span>` : x.asked ? dwkBadge(['لم يكتب', 'bad']) : `<span class="muted">${esc(tr('لم يكتب'))}</span>` },
      { t: tr('آخر سجل'), h: x => x.last ? dwkNum(x.last) : '—' }, { t: tr('تنتظر التقييم'), r: 1, h: x => dwkNum(x.wait) }, { t: tr('المهام'), r: 1, h: x => dwkNum(x.tasks) }, { t: tr('نسبة الإنجاز'), r: 1, h: x => dwkPct(x.pct) }] });
};
const dwkTasksOpt = ({ deps = '', st, a, b, per, emp }) => ({ fn: p => { const { span, ...x } = p; return db.rpc('deptwork_tasks', { p_company: S.cid, p: Object.assign({ emp: emp || null }, span === 'all' ? {} : { from: a, to: b }, x) }); }, ph: 'ابحث في المهام', name: 'المهام ونسب الإنجاز', cap: 2000, empty: 'لا توجد مهام',
  filters: deps + dwkSel('state', [['open', 'مفتوحة'], ['late', 'متأخرة'], ['waiting', 'تنتظر التأكيد'], ['done', 'منتهية'], ['all', 'كل المهام']], st || 'open', 'الحالة') + dwkSel('span', [['all', 'كل المواعيد'], ['p', dwkPer[per]]], 'all', 'الموعد'),
  row: t => `<div class="wkl"><div class="row wkh"><a href="#/deptwork?task=${t.id}${emp ? '&emp=' + emp : ''}">${dwkHead(t)}</a>${dwkBadge(dwkState[t.status])}</div><div class="row small">${dwkDue(t)}${dwkGoal(t)}<span class="muted">${t.scope === 'dept' ? dwkDep(t.dept) : esc(tr('أشخاص محددون')) + ': ' + dwkNum(t.n)}</span>${emp ? '' : `<span class="muted">${esc(tr('كتبوا'))} ${dwkNum(t.wrote)} / ${dwkNum(t.n)}</span>`}${t.waiting ? dwkBadge(['ينتظر التأكيد', 'wait']) : ''}</div>${dwkBar(t.pct)}<div class="small">${dwkPct(t.pct)}</div></div>`,
  xcols: [{ t: tr('المهمة'), h: t => esc(uT(t.title)) }, { t: tr('القسم'), h: t => t.scope === 'dept' ? dwkDep(t.dept) : esc(tr('أشخاص محددون')) }, { t: tr('الموعد'), h: t => dwkNum(t.due) }, { t: tr('المستهدف'), r: 1, h: t => t.target ? dwkNum(r2(+t.target)) + ' ' + esc(uN(t.unit) || '') : '—' }, { t: tr('الموظفون'), r: 1, h: t => dwkNum(t.n) }, { t: tr('كتبوا'), r: 1, h: t => dwkNum(t.wrote) }, { t: tr('نسبة الإنجاز'), r: 1, h: t => dwkPct(t.pct) }, { t: tr('الحالة'), h: t => esc(tr(dwkState[t.status][0])) }] });

// the inbox: read, mark one or many
function dwkInbox(box, { state, deps = '', can, emp }) {
  const pick = new Set(); let rows = [], list;
  const count = () => { const n = $('#wkcnt', box); if (n) { n.textContent = pick.size ? tr('المحدد') + ': ' + pick.size : ''; $('#wkmany', box).disabled = !pick.size; } };
  const row = l => `<div class="wkl" data-l="${l.id}"><div class="row wkh"><span class="row" style="gap:8px">${l.can && !l.mark ? `<input type="checkbox" data-pk="${l.id}" aria-label="${esc(tr('تحديد'))}">` : ''}${emp ? '' : `<a href="#/deptwork/${l.emp}"><b>${dwkNm(l)}</b></a> <span class="small muted">${dwkDep(l.dept)}</span>`}<span class="small">${dwkDay(l)}</span></span>${l.reply_new ? dwkBadge(['رد جديد', 'info']) : l.mark ? '' : dwkBadge(['تنتظر التقييم', 'wait'])}</div>
      ${l.task_t ? `<div class="small muted">${esc(tr('المهمة'))}: <span data-nt>${esc(uT(l.task_t))}</span></div>` : ''}${dwkTxt(l.body)}${dwkEdited(l)}${dwkFiles(l.files)}${dwkMarked(l)}${l.can ? `<button type="button" class="btn sm ${l.mark ? '' : 'pri'}" data-mk="${l.id}">${esc(tr(l.mark ? 'تعديل التقييم' : 'قيّم السجل'))}</button>` : ''}</div>`;
  list = dwkList(box, { fn: p => db.rpc('deptwork_logs', { p_company: S.cid, p: Object.assign({ emp: emp || null }, p) }), ph: emp ? 'ابحث في السجلات' : 'ابحث بالاسم أو في النص', name: 'سجلات العمل', cap: 2000, empty: 'لا توجد سجلات هنا',
    filters: deps + dwkSel('state', [['wait', 'تنتظر التقييم'], ['reply', 'ردود جديدة'], ['all', 'الكل'], ...Object.entries(dwkMark).map(([k, v]) => [k, v[0]])], state || (emp ? 'all' : 'wait'), 'الحالة') + `<label class="row small" style="gap:4px">${esc(tr('من'))} <input type="date" name="from" style="width:auto"></label><label class="row small" style="gap:4px">${esc(tr('إلى'))} <input type="date" name="to" style="width:auto"></label>`,
    bar: can ? `<div class="row wkq"><button type="button" class="btn sm" id="wkall">${esc(tr('تحديد كل المعروض'))}</button><button type="button" class="btn sm pri" id="wkmany" disabled>${esc(tr('تقييم المحدد'))}</button><span class="small" id="wkcnt" aria-live="polite"></span></div>` : '',
    row, bind: (b, rs) => { rows = rs; pick.clear(); count();
      $$('[data-pk]', b).forEach(c => c.onchange = () => { c.checked ? pick.add(c.dataset.pk) : pick.delete(c.dataset.pk); count(); });
      $$('[data-mk]', b).forEach(x => x.onclick = () => dwkMarkForm([rows.find(r => r.id === x.dataset.mk)], list));
      const nw = rs.filter(r => r.reply_new).map(r => r.id); if (nw.length) db.rpc('work_replies_seen', { p_company: S.cid, p_ids: nw }).then(() => { BELL_AT = 0; }).catch(() => {}); },
    xcols: [{ t: tr('الموظف'), h: l => dwkNm(l) }, { t: tr('القسم'), h: l => dwkDep(l.dept) }, { t: tr('التاريخ'), h: dwkDay }, { t: tr('ما أنجزه'), h: l => esc(uT(l.body)) }, { t: tr('التقييم'), h: l => l.mark ? esc(tr(dwkMark[l.mark][0])) : '—' }, { t: tr('الملاحظة'), h: l => esc(l.remark || '') }, { t: tr('رد الموظف'), h: l => esc(uT(l.reply) || '') }] });
  if (can) { $('#wkall', box).onclick = () => { const cs = $$('[data-pk]', box), on = cs.some(c => !c.checked); cs.forEach(c => { c.checked = on; on ? pick.add(c.dataset.pk) : pick.delete(c.dataset.pk); }); count(); }; $('#wkmany', box).onclick = () => dwkMarkForm(rows.filter(r => pick.has(r.id)), list); }
  return list;
}
// ls: the logs as the manager sees them, each with its version; one changed meanwhile is not marked: its new text comes into the window instead
function dwkMarkForm(ls, list) {
  const many = ls.length > 1, texts = () => ls.length > 1 ? ls.map(l => `<div class="wkl"><b>${dwkNm(l)}</b> <span class="small">${dwkDay(l)}</span>${dwkTxt(l.body)}${dwkEdited(l)}</div>`).join('') : dwkTxt(ls[0].body) + dwkEdited(ls[0]) + dwkFiles(ls[0].files), l0 = many ? {} : ls[0];
  const d = modal(tr(many ? 'تقييم المحدد' : 'قيّم السجل') + (many ? ' (' + ls.length + ')' : ''), `<div id="wkmt" style="max-height:220px;overflow:auto">${texts()}</div><fieldset class="wkms"><legend>${esc(tr('التقييم'))}</legend>${Object.entries(dwkMark).map(([k, v]) => `<label><input type="radio" name="mark" value="${k}" ${(l0.mark || 'done') === k ? 'checked' : ''}> ${esc(tr(v[0]))}</label>`).join('')}</fieldset>
    ${field(tr('ملاحظتك (مطلوبة مع «يحتاج تحسين» و«يعاد»)'), `<textarea name="remark" rows="3" maxlength="1000">${esc(l0.remark || '')}</textarea>`)}<p class="small muted">${esc(tr('يراها الموظف، ومن فوقك من المديرين، والمالك.'))}</p>`,
    { ok: tr('حفظ التقييم'), onOk: async f => {
      try { await db.rpc('work_log_mark', { p_items: ls.map(l => ({ id: l.id, v: l.v })), p_mark: f.mark, p_remark: f.remark || null }); }
      catch (e) { if (e.code === 'WK385') { const r = await db.rpc('deptwork_logs', { p_company: S.cid, p: { state: 'all', ids: ls.map(l => l.id), lim: 500 } }); ls = r.rows; $('#wkmt', d).innerHTML = texts(); msgTr($('#wkmt', d)); dwkBindFiles($('#wkmt', d)); list.show(); } throw e; }
      toast(tr('تم الحفظ')); BELL_AT = 0; await list.show(); } }); dwkBindFiles($('#wkmt', d));
}

// one person
async function dwkPerson(page, id, per) {
  const [a, b] = DWP.span(per, rToday()); let x;
  try { x = await db.rpc('deptwork_person', { p_company: S.cid, p_emp: id, p_from: a, p_to: b }); } catch (e) { page.innerHTML = `<div class="note">${esc(tr('هذا الموظف ليس من فريقك.'))} <a href="#/deptwork">${esc(tr('رجوع'))}</a></div>`; return; }
  page.innerHTML = `<div class="head"><div><h1>${dwkNm(x)}</h1><div class="muted"><span class="num">${esc(x.no)}</span> · <span data-nt>${esc((LANG === 'en' && x.job_en) || uN(x.job) || '')}</span> · ${dwkDep(x.dept)}</div></div>
      <div class="row" style="gap:6px"><select id="wkper" aria-label="${esc(tr('الفترة'))}" style="width:auto">${Object.entries(dwkPer).map(([k, t]) => opt(k, tr(t), per)).join('')}</select>${x.can ? `<button type="button" class="btn pri" id="wkadd">${esc(tr('+ مهمة له'))}</button>` : ''}<a class="btn" href="#/deptwork">${esc(tr('رجوع'))}</a></div></div>
    <div class="grid">${dwkKpi('نسبة الإنجاز', dwkPct(x.pct), x.n ? esc(tr('المهام')) + ': ' + dwkNum(x.n) : esc(tr('لا مهام في هذه الفترة')))}${dwkKpi('سجلات العمل', x.logs, x.acc ? '' : esc(tr('بلا حساب دخول')))}</div>${dwkNote()}
    <div class="card" id="wkpt"><h2>${esc(tr('المهام'))}</h2><div></div></div><div class="card" id="wkpl"><h2>${esc(tr('سجلات العمل'))}</h2><div></div></div>`;
  if (x.gone) $('.head .muted', page).insertAdjacentHTML('beforeend', dwkGone(x) + ' ' + dwkNum(x.gone));
  $('#wkper', page).onchange = e => location.hash = '#/deptwork/' + id + '?p=' + e.target.value;
  if (x.can) $('#wkadd', page).onclick = () => dwkForm(null, [], true, '', [{ id: x.id, name: x.name, name_en: x.name_en }]);
  dwkList($('#wkpt > div', page), dwkTasksOpt({ a, b, per, emp: id })); dwkInbox($('#wkpl > div', page), { can: x.can, emp: id });
}

// one task: who achieved what; confirm, correct, edit, end
async function dwkTask(page, id) {
  const emp = new URLSearchParams(location.hash.split('?')[1] || '').get('emp') || ''; let r;
  try { r = await db.rpc('deptwork_task', { p_task: id, p: { lim: 1 } }); } catch (e) { page.innerHTML = `<div class="note">${esc(tr('هذه المهمة ليست لفريقك.'))} <a href="#/deptwork?t=tasks">${esc(tr('رجوع'))}</a></div>`; return; }
  const t = r.task, pick = new Set(), num = x => x.val == null ? '' : ` · ${esc(tr('الرقم'))}: ${dwkNum(r2(+x.val))}${t.unit ? ' <span data-nt>' + esc(uN(t.unit)) + '</span>' : ''}`; let rows = [], list;
  page.innerHTML = `<div class="head"><div><h1>${dwkHead(t)}</h1><div class="row small">${dwkBadge(dwkState[t.status])}${dwkDue(t)}${dwkGoal(t)}<span class="muted">${t.scope === 'dept' ? dwkDep(t.dept) : esc(tr('أشخاص محددون'))} · ${esc(tr('من'))} <span data-nt>${esc(uT(t.by || ''))}</span></span></div></div><div class="row" style="gap:6px">
      ${t.may ? (t.status === 'open' ? `<button type="button" class="btn" id="wked">${esc(tr('تعديل'))}</button><button type="button" class="btn pri" id="wkfin">${esc(tr('إنهاء المهمة'))}</button><button type="button" class="btn danger" id="wkcan">${esc(tr('إلغاء المهمة'))}</button>` : `<button type="button" class="btn" id="wkre">${esc(tr('إعادة فتحها'))}</button>`) : ''}<a class="btn" href="#/deptwork?t=tasks">${esc(tr('رجوع'))}</a></div></div>
    <div class="grid">${dwkKpi('نسبة الإنجاز', dwkPct(t.avg))}${dwkKpi('الموظفون', t.staff)}</div>${t.done ? `<div class="card"><b>${esc(tr('تُعد منجزة إذا'))}</b>${dwkTxt(t.done)}</div>` : ''}${dwkNote()}<div class="card" id="wktp"></div>`;
  const count = () => { const n = $('#wkcnt', page); if (n) { n.textContent = pick.size ? tr('المحدد') + ': ' + pick.size : ''; $('#wkok', page).disabled = !pick.size; } };
  const save = async (items, reason) => { await db.rpc('work_task_confirm', { p_task: id, p_items: items, p_reason: reason || null }); toast(tr('تم الحفظ')); BELL_AT = 0; route(); };
  const it = e => ({ e, v: (rows.find(r => r.e === e) || {}).v }), moved = e => { toast(e.message); list.show(); };   // what he saw goes with his answer; changed since: the list shows it anew
  list = dwkList($('#wktp', page), { fn: p => db.rpc('deptwork_task', { p_task: id, p: Object.assign(emp && !p.q ? { emp } : {}, p) }), ph: 'ابحث عن موظف', name: 'نسب إنجاز المهمة', cap: 5000, empty: 'لا يوجد موظفون هنا', filters: dwkSel('state', [['', 'الكل'], ['waiting', 'تنتظر التأكيد'], ['none', 'لم يكتبوا']], '', 'الحالة'),
    bar: t.status === 'cancelled' ? '' : `<div class="row wkq"><button type="button" class="btn sm" id="wkall">${esc(tr('تحديد ما ينتظر التأكيد'))}</button><button type="button" class="btn sm pri" id="wkok" disabled>${esc(tr('تأكيد نسب المحدد كما كُتبت'))}</button><span class="small" id="wkcnt" aria-live="polite"></span></div>`,
    row: x => `<div class="wkl"><div class="row wkh"><span class="row" style="gap:8px">${x.can && x.waiting ? `<input type="checkbox" data-pk="${x.e}" aria-label="${esc(tr('تحديد'))}">` : ''}<a href="#/deptwork/${x.e}"><b>${dwkNm(x)}</b></a>${dwkGone(x)}</span>${x.waiting ? '' : x.self_at ? '' : dwkBadge(['لم يكتب', ''])}</div>${dwkBar(x.fig)}<div class="row small">${dwkFig(x)}${num(x)}</div>${x.note ? dwkTxt(x.note) : ''}${x.reason ? `<div class="note small">${esc(tr('سبب تعديل النسبة'))}: <span data-nt>${esc(x.reason)}</span> · <span data-nt>${esc(uT(x.ok_name || ''))}</span></div>` : ''}
      ${x.can && t.status !== 'cancelled' ? `<div class="row">${x.waiting ? `<button type="button" class="btn sm pri" data-y="${x.e}">${esc(tr('تأكيد'))}</button>` : ''}<button type="button" class="btn sm" data-c="${x.e}">${esc(tr('تعديل النسبة'))}</button></div>` : ''}</div>`,
    bind: (b, rs) => { rows = rs; pick.clear(); count(); $$('[data-pk]', b).forEach(c => c.onchange = () => { c.checked ? pick.add(c.dataset.pk) : pick.delete(c.dataset.pk); count(); });
      $$('[data-y]', b).forEach(y => y.onclick = () => busy(y, () => save([it(y.dataset.y)]).catch(moved)));
      $$('[data-c]', b).forEach(c => c.onclick = () => { const x = rows.find(z => z.e === c.dataset.c); modal(tr('تعديل النسبة'), `<p>${dwkNm(x)} · ${esc(tr('كتب الموظف'))}: ${dwkPct(x.pct)}</p><div class="fg">${field(tr('النسبة الصحيحة'), inp('pct', x.fig, 'type="number" min="0" max="100" step="1" inputmode="numeric" required'))}${field(tr('سبب التعديل (يراه الموظف)'), '<textarea name="r" rows="2" maxlength="500"></textarea>', 'wide')}</div>`, { ok: tr('حفظ'), onOk: f => save([{ e: x.e, v: x.v, pct: f.pct }], f.r).catch(e => { if (e.code === 'WK385') list.show(); throw e; }) }); }); },
    xcols: [{ t: tr('الموظف'), h: x => dwkNm(x) }, { t: tr('الرقم الوظيفي'), h: x => dwkNum(x.no) }, { t: tr('ما حققه'), h: x => esc(uN(x.note) || '') }, { t: tr('الرقم'), r: 1, h: x => x.val == null ? '—' : dwkNum(r2(+x.val)) }, { t: tr('كتب الموظف'), r: 1, h: x => dwkPct(x.pct) }, { t: tr('أكد المدير'), r: 1, h: x => dwkPct(x.ok) }, { t: tr('سبب تعديل النسبة'), h: x => esc(uN(x.reason) || '') }] });
  const on = (s, fn) => { const x = $(s, page); if (x) x.onclick = () => fn(x); }, to = (s, m) => async x => { if (m && !await confirmBox(m[0], m[1], m[2])) return; busy(x, async () => { try { await db.rpc('work_task_state', { p_task: id, p_to: s }); toast(tr('تم الحفظ')); route(); } catch (e) { toast(e.message); } }); };
  on('#wkall', () => { const cs = $$('[data-pk]', page), all = cs.some(c => !c.checked); cs.forEach(c => { c.checked = all; all ? pick.add(c.dataset.pk) : pick.delete(c.dataset.pk); }); count(); });
  on('#wkok', x => busy(x, () => save([...pick].map(it)).catch(moved)));
  on('#wked', () => dwkForm(t, [], true)); on('#wkfin', to('done', [tr('إنهاء المهمة'), tr('لا يكتب عليها أحد بعد إنهائها، وتبقى نسبتها محسوبة.'), tr('إنهاء')])); on('#wkcan', to('cancelled', [tr('إلغاء المهمة'), tr('تختفي من مهام الموظفين ولا تُحسب في النسب.'), tr('إلغاء المهمة')])); on('#wkre', to('open'));
}

// a new task, or a change to an open one. deps: the departments he may set for; can: he has people of his own to pick from; who: people picked already
function dwkForm(t, deps, can, dep = '', who = []) {
  const chosen = new Map((t && t.people ? t.people : who).map(p => [p.id, p])), had = new Set(t ? chosen.keys() : []), sc = t ? t.scope : who.length || !deps.length ? 'people' : 'dept', td = rToday();
  const d = modal(tr(t ? 'تعديل المهمة' : 'مهمة أو هدف جديد'), `<div class="fg">${field(tr('المهمة أو الهدف'), inp('title', t && t.title, 'maxlength="200" required'), 'wide')}
    ${field(tr('متى تُعد منجزة؟ (اختياري)'), `<textarea name="done" rows="2" maxlength="1000">${esc((t && t.done) || '')}</textarea>`, 'wide')}
    ${t ? '' : field(tr('لمن'), `<select name="scope">${deps.length ? opt('dept', tr('القسم كله'), sc) : ''}${can ? opt('people', tr('أشخاص أختارهم'), sc) : ''}</select>`)}
    ${t ? '' : `<div data-sc="dept"><label for="wkfd">${esc(tr('القسم'))}</label><select name="dept" id="wkfd">${deps.map(x => `<option value="${x.id}" data-nt${x.id === dep ? ' selected' : ''}>${esc((LANG === 'en' && x.name_en) || uN(x.name))}</option>`).join('')}</select></div>`}
    <div class="wide" data-sc="people"><label for="wkpq">${esc(tr('الموظفون'))}</label><div class="row wkch" id="wkch"></div><input type="search" id="wkpq" maxlength="80" placeholder="${esc(tr('ابحث بالاسم أو الرقم أو المسمى'))}" autocomplete="off"><div class="wkpr" id="wkpr" aria-live="polite"></div></div>
    ${t ? '' : field(tr('الفترة'), `<select name="period">${[['week', 'أسبوع'], ['month', 'شهر'], ['quarter', 'ربع سنة'], ['day', 'يوم واحد'], ['date', 'حتى تاريخ أحدده']].map(([k, x]) => opt(k, tr(x), 'month')).join('')}</select>`) + `<div data-pr="span">${field(tr('أي فترة'), `<select name="when">${opt('now', tr('الحالية'), 'now')}${opt('next', tr('القادمة'), 'now')}</select>`)}</div>`}
    ${t && t.period !== 'date' ? '' : `<div data-pr="date">${field(tr('الموعد'), inp('due', t ? t.due : td, `type="date" min="${td}"`))}</div>`}
    ${field(tr('المستهدف رقما (اختياري)'), inp('target', t && t.target ? +t.target : '', 'type="number" step="any" min="0" inputmode="decimal"'))}${field(tr('الوحدة'), inp('unit', t && t.unit, `maxlength="30" placeholder="${esc(tr('مثال: زيارة'))}"`))}
    <label class="row wide" style="gap:6px"><input type="checkbox" name="important" value="1" ${t && t.important ? 'checked' : ''}> ${esc(tr('مهمة عاجلة، تظهر بعلامة'))}</label></div><p class="small muted">${esc(tr('مع المستهدف تُحسب النسبة من الرقم الذي يكتبه الموظف، وبدونه يكتب النسبة بنفسه. تُحسب المهام بالتساوي في المتوسط.'))}</p>`,
    { wide: true, ok: tr(t ? 'حفظ' : 'إضافة المهمة'), onOk: async f => {
      const s = t ? t.scope : f.scope, p = { title: f.title, done: f.done, target: f.target || null, unit: f.unit || null, important: !!f.important, due: f.due || null, scope: s };
      if (s === 'people') { p.people = [...chosen.keys()].filter(x => !had.has(x)); if (t) p.remove = [...had].filter(x => !chosen.has(x)); if (!chosen.size) throw new Error(tr('اختر موظفا واحدا على الأقل')); }
      if (t) p.id = t.id; else { p.period = f.period; if (s === 'dept') p.dept = f.dept; p.start = f.period === 'day' ? f.due : f.period === 'date' ? null : f.when === 'next' ? DWP.next(f.period, td) : td; }
      const id = await db.rpc('work_task_save', { p_company: S.cid, p }); toast(tr(t ? 'تم الحفظ' : 'وصلت المهمة لأصحابها')); if (t) route(); else { const h = '#/deptwork?task=' + id; location.hash = h; } } });
  const v = n => { const x = $(`[name=${n}]`, d); return x ? x.value : ''; }, sync = () => { const s = t ? t.scope : v('scope'); $$('[data-sc]', d).forEach(x => x.hidden = x.dataset.sc !== s); if (!t) { const day = ['day', 'date'].includes(v('period')); $$('[data-pr]', d).forEach(x => x.hidden = (x.dataset.pr === 'date') !== day); } };
  ['scope', 'period'].forEach(n => { const x = $(`[name=${n}]`, d); if (x) x.onchange = sync; }); sync();
  const chips = () => { const c = $('#wkch', d); c.innerHTML = [...chosen.values()].map(p => `<span class="badge info">${dwkNm(p)}${p.wrote ? '' : ` <button type="button" class="wkcx" data-rm="${p.id}" aria-label="${esc(tr('إزالة'))}">×</button>`}</span>`).join(''); $$('[data-rm]', c).forEach(b => b.onclick = () => { chosen.delete(b.dataset.rm); chips(); find(); }); };
  let seq = 0, tm = 0; const find = async () => { const my = ++seq, el = $('#wkpr', d); if ((t ? t.scope : v('scope')) !== 'people') return;
    try { const r = await db.rpc('deptwork_people', { p_company: S.cid, p: { q: $('#wkpq', d).value, can: true, lim: 20 } }); if (my !== seq || !el.isConnected) return; const xs = r.rows.filter(x => !chosen.has(x.id));
      el.innerHTML = xs.map(x => `<button type="button" class="wkpk" data-ad="${x.id}">${dwkNm(x)} <span class="muted small">${esc(x.no)} · ${x.job ? `<span data-nt>${esc((LANG === 'en' && x.job_en) || uN(x.job))}</span> · ` : ''}${dwkDep(x.dept)}</span></button>`).join('') + (r.n > 20 ? `<div class="small muted">${esc(tr('اكتب جزءا من الاسم لترى غيرهم'))} (${dwkNum(r.n)})</div>` : '') || `<div class="small muted">${esc(tr('لا نتائج لبحثك'))}</div>`; msgTr(el);
      $$('[data-ad]', el).forEach(b => b.onclick = () => { const x = xs.find(z => z.id === b.dataset.ad); b.remove(); chosen.set(x.id, x); chips(); find(); }); } catch (e) { showErr(el, e); } };
  $('#wkpq', d).oninput = () => { clearTimeout(tm); tm = setTimeout(find, 300); }; $('#wkpq', d).onkeydown = e => { if (e.key === 'Enter') { e.preventDefault(); clearTimeout(tm); find(); } };
  const s0 = $('[name=scope]', d); if (s0) s0.addEventListener('change', find); chips(); find();
}
