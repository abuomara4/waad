void 'v';   // not strict, as inside the page
'use strict';
/* ===== 0355: marketing and HR free batch — the screens, loaded on their first visit (build.py LAZY_VIEWS): sharing a job (#/jobshare/<id>),
   pay compared with a salary survey (#/paymarket), marketing e-mail from the company's own mailbox (#/mailings), the public relations
   register (#/pr), the content calendar (#/content). Plain logic: mkt55pure.js (MK5). Nothing is posted or sent by Waad on its own. ===== */
const m5Can = () => can('sales') || can('mkt');
const m5No = page => { page.innerHTML = `<div class="note">${esc(tr('غير مصرح'))}</div>`; };
const m5Head = (t, sub, btns = '', back = '') => `<div class="head"><div>${back}<h1>${t}</h1>${sub ? `<div class="muted small">${sub}</div>` : ''}</div>${btns ? `<div class="row" style="flex-wrap:wrap;gap:6px">${btns}</div>` : ''}</div>`;
const m5Btn = (id, t, c = '') => `<button type="button" class="btn ${c}" id="${id}">${esc(tr(t))}</button>`;
const m5Kpi = xs => `<div class="grid" style="margin-bottom:12px">${xs.map(([t, v, c]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num ${c || ''}">${v}</div></div>`).join('')}</div>`;
const m5Tabs = (base, T, cur) => `<nav class="tabs" style="flex-wrap:wrap">${T.map(([k, t, n]) => `<a class="tab ${k === cur ? 'on' : ''}" ${k === cur ? 'aria-current="page"' : ''} href="${base}?t=${k}">${esc(tr(t))}${n ? ` <span class="badge wait num">${n}</span>` : ''}</a>`).join('')}</nav>`;
const m5Id = id => 'eq.' + id, m5Co = () => ({ company_id: 'eq.' + S.cid });
const m5On = (root, sel, fn) => { const x = $(sel, root); if (x) x.onclick = fn; };
const m5Act = (btn, fn) => busy(btn, fn).catch(e => toast(e.message));
async function m5Copy(text, msg) {
  try { await navigator.clipboard.writeText(text); }
  catch (e) { const a = document.createElement('textarea'); a.value = text; a.style.cssText = 'position:fixed;opacity:0'; (($('#dlg') || {}).open ? $('#dlg') : document.body).appendChild(a); a.select(); document.execCommand('copy'); a.remove(); }
  toast(tr(msg || 'نُسخ النص'));
}
const m5Camps = () => db.get('marketing_campaigns', Object.assign(m5Co(), { select: 'id,no,name', order: 'created_at.desc', limit: 500 })).catch(() => []);
const m5CampSel = (cs, sel, name = 'campaign') => `<select name="${name}">${none(sel || '', tr('بدون حملة'))}${cs.map(c => opt(c.id, uN(c.name), sel || '')).join('')}</select>`;
const m5Link = u => /^https?:\/\//.test(u || '') ? `<a href="${esc(u)}" target="_blank" rel="noopener noreferrer">${esc(tr('فتح الرابط'))}</a>` : '';
const m5Ask = (title, label, ok, fn, need = false) => modal(tr(title), field(tr(label), `<textarea name="v" rows="3" maxlength="500" ${need ? 'required' : ''}></textarea>`), { ok: tr(ok), onOk: async f => { if (need && !f.v) throw new Error(tr('اكتب السبب')); await fn(f.v); } });
const m5Sure = async (title, msg, okText, fn) => { if (await confirmBox(tr(title), tr(msg), tr(okText))) try { await fn(); } catch (e) { toast(e.message); } };

/* ---------- 1. sharing a published job ---------- */
VIEWS['#/jobshare'] = async (page, arg) => {
  if (!(isHR() || hrCan('hr_recruit')) || !arg) return m5No(page);
  const j = await db.rpc('job_share', { p_opening: arg }), url = location.origin + location.pathname + (j.slug ? '#/jobs/' + j.slug : '#/careers/' + j.token) + '?j=' + j.id;
  let en = LANG === 'en';
  page.innerHTML = m5Head(esc(tr('مشاركة الوظيفة')) + ': ' + `<span data-nt>${esc(j.title)}</span>`, esc(tr('عدّل النص ثم اختر أين تنشره. يفتح الموقع في نافذة جديدة وأنت من يضغط النشر، ووعد لا ينشر عنك.')), '', `<a class="small back" href="#/recruit/${j.id}">${esc(tr('الوظيفة'))}</a>`)
    + (j.live ? '' : `<div class="note" role="alert">${esc(tr('الوظيفة لا تظهر في صفحة الوظائف العامة: افتح «تعديل الوظيفة»، واجعل حالتها مفتوحة، وفعّل الظهور في الصفحة العامة. الرابط لا يعمل قبل ذلك.'))}</div>`)
    + `<div class="card"><div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:6px"><label for="m5jt">${esc(tr('نص المشاركة'))}</label><button type="button" class="btn sm" id="m5jl"></button></div>
      <textarea id="m5jt" rows="14" dir="auto" data-nt style="width:100%"></textarea>
      <div class="row" id="m5jb" style="flex-wrap:wrap;gap:8px;margin-top:10px"></div>
      <p class="muted small">${esc(tr('إن لم يظهر النص في لينكدإن فألصقه: يُنسخ تلقائيا عند الضغط. نص إكس مختصر ليناسب طول المنشور.'))}</p></div>
    <div class="card"><label for="m5ju">${esc(tr('الرابط العام للوظيفة'))}</label><input id="m5ju" readonly dir="ltr" value="${esc(url)}"><div class="row" style="gap:8px;margin-top:8px;flex-wrap:wrap">${m5Btn('m5jc', 'نسخ الرابط')}<a class="btn" href="${esc(url)}" target="_blank" rel="noopener">${esc(tr('معاينة'))}</a></div></div>`;
  const T = $('#m5jt', page), lang = () => { T.value = MK5.jobText(j, url, en); $('#m5jl', page).textContent = tr(en ? 'النص بالعربية' : 'النص بالإنجليزية'); draw(); };
  const draw = () => { const L = MK5.shareLinks(T.value, url, (en && j.title_en) || j.title);
    $('#m5jb', page).innerHTML = [['linkedin', 'لينكدإن'], ['x', 'إكس'], ['whatsapp', 'واتساب'], ['email', 'البريد']].map(([k, t]) => j.live ? `<a class="btn" data-sh="${k}" href="${esc(L[k])}" ${k === 'email' ? '' : 'target="_blank" rel="noopener noreferrer"'}>${esc(tr(t))}</a>` : `<button type="button" class="btn" disabled>${esc(tr(t))}</button>`).join('') + m5Btn('m5jx', 'نسخ النص', 'pri');
    m5On(page, '#m5jx', () => m5Copy(T.value)); const li = $('[data-sh=linkedin]', page); if (li) li.addEventListener('click', () => { m5Copy(T.value); }); };
  T.oninput = draw; $('#m5jl', page).onclick = () => { en = !en; lang(); }; $('#m5jc', page).onclick = () => m5Copy(url, 'نُسخ الرابط'); lang();
};

/* ---------- 2. pay compared with the market ---------- */
const M5_BAND = { low: ['دون الربيع الأدنى', 'bad'], below: ['دون الوسيط', 'wait'], above: ['عند الوسيط أو فوقه', 'ok'], high: ['فوق الربيع الأعلى', 'info'], none: ['بلا مقابل في الدراسة', ''] };
VIEWS['#/paymarket'] = async (page, arg, q) => {
  if (!(has('owner', 'admin', 'hr', 'finance') || hrCan('hr_pay'))) return m5No(page);
  const [ss, gs] = await Promise.all([db.get('pay_surveys', Object.assign(m5Co(), { order: 'survey_date.desc,created_at.desc' })), db.get('job_grades', Object.assign(m5Co(), { select: 'id,code,name,name_en', order: 'code' })).catch(() => [])]);
  const cur = ss.find(s => s.id === q.get('s')) || ss[0];
  page.innerHTML = m5Head(esc(tr('الأجور مقارنة بالسوق')), esc(tr('ارفع نتائج دراسة الرواتب التي اشترتها منشأتك، واربط سطورها بدرجاتك أو مسمياتك، فترى موقع أجوركم من السوق. وعد لا يقدم أرقام سوق من عنده.')),
      (ss.length > 1 ? `<select id="m5ss" aria-label="${esc(tr('الدراسة'))}">${ss.map(s => opt(s.id, uN(s.name) + ' · ' + s.survey_date, cur.id)).join('')}</select>` : '') + (cur ? m5Btn('m5sm', 'ربط السطور') : '') + m5Btn('m5sn', 'رفع دراسة', cur ? '' : 'pri'))
    + (cur ? '<div id="m5sb"></div>' : `<div class="card"><p>${esc(tr('لا توجد دراسة بعد. جهّز ملف Excel أو CSV فيه المسمى أو الدرجة، والربيع الأدنى، والوسيط، والربيع الأعلى، ثم ارفعه.'))}</p></div>`);
  $('#m5sn', page).onclick = () => m5Upload(gs);
  if ($('#m5ss', page)) $('#m5ss', page).onchange = e => location.hash = '#/paymarket?s=' + e.target.value;
  if (!cur) return;
  const d = await db.rpc('pay_market', { p_survey: cur.id }), s = MK5.summary(d.rows), by = MK5.byRow(d.rows), box = $('#m5sb', page); if (!box) return;
  const old = (new Date(today()) - new Date(cur.survey_date)) / 864e5 > 365, rows = d.rows.slice().sort((a, b) => (MK5.compa(a.pay, a.median) ?? 9e9) - (MK5.compa(b.pay, b.median) ?? 9e9));
  $('#m5sm', page).onclick = () => m5Map(cur, gs, d.rows);
  let f = q.get('b') || '';
  const cell = r => { const [t, c] = M5_BAND[MK5.band(r)]; return `<span class="badge ${c}">${esc(tr(t))}</span>`; };
  box.innerHTML = (old ? `<div class="note">${esc(tr('مضى على الدراسة أكثر من سنة، وقد تغير السوق بعدها.'))}</div>` : '')
    + (s.out ? `<div class="note">${esc(tr('موظفون بلا مقابل في الدراسة'))}: <b class="num">${s.out}</b>. ${esc(tr('اربط سطور الدراسة بدرجاتهم أو مسمياتهم.'))}</div>` : '')
    + m5Kpi([['نسبة أجوركم إلى وسيط السوق', s.compa == null ? '—' : s.compa + '%', s.compa != null && s.compa < 90 ? 'bad' : ''], ['دون الوسيط', s.under + ' / ' + s.n], ['دون الربيع الأدنى', s.cnt.low, s.cnt.low ? 'bad' : ''], ['فوق الربيع الأعلى', s.cnt.high], ['تكلفة الوصول إلى الوسيط شهريا', money(s.gap)], ['والتكلفة في السنة', money(s.year)]])
    + `<p class="muted small">${esc(tr(cur.basis === 'basic' ? 'المقارنة على الراتب الأساسي.' : 'المقارنة على الأجر الشامل: الأساسي والسكن والنقل والبدلات الشهرية.'))} ${esc(tr('التكلفة فرق الأجر فقط، قبل حصة المنشأة في التأمينات ومكافأة نهاية الخدمة. من يعمل بأجر يومي خارج المقارنة.'))}</p>
    <div class="card"><h2>${esc(tr('حسب سطور الدراسة'))}</h2>${tbl([{ t: 'المسمى أو الدرجة', h: r => `<b data-nt>${esc(r.label)}</b>` }, { t: 'الموظفون', r: 1, h: r => `<span class="num">${r.n}</span>` }, { t: 'متوسط أجوركم', r: 1, h: r => money(r.avg) }, { t: 'الربيع الأدنى', r: 1, h: r => money(r.p25) }, { t: 'الوسيط', r: 1, h: r => money(r.median) }, { t: 'الربيع الأعلى', r: 1, h: r => money(r.p75) },
      { t: 'النسبة إلى الوسيط', r: 1, h: r => `<b class="num ${r.compa < 90 ? 'bad' : ''}">${r.compa}%</b>` }, { t: 'الفرق إلى الوسيط شهريا', r: 1, h: r => money(r.gap) }], by, { cards: true, empty: 'لا يوجد موظف مرتبط بسطور الدراسة بعد، اضغط «ربط السطور»' })}</div>
    <div class="card"><div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:6px"><h2>${esc(tr('الموظفون'))}</h2><div class="row" style="gap:6px;flex-wrap:wrap"><select id="m5sf" aria-label="${esc(tr('التصفية'))}"><option value="">${esc(tr('الكل'))}</option>${Object.entries(M5_BAND).map(([k, [t]]) => opt(k, tr(t), f)).join('')}</select>${m5Btn('m5sx', 'تنزيل Excel')}</div></div><div id="m5se"></div></div>
    <div class="row" style="justify-content:flex-end">${m5Btn('m5sd', 'حذف الدراسة', 'danger')}</div>`;
  const list = () => rows.filter(r => !f || MK5.band(r) === f), draw = () => { $('#m5se', box).innerHTML = tbl([{ t: 'الموظف', h: r => `<span data-nt>${esc(r.name)}</span> <span class="muted small num">${esc(r.no || '')}</span>` }, { t: 'المسمى', h: r => `<span data-nt>${esc(r.job || '—')}</span>` }, { t: 'الدرجة', h: r => `<span data-nt>${esc(r.grade || '—')}</span>` }, { t: 'الأجر', r: 1, h: r => money(r.pay) }, { t: 'الوسيط', r: 1, h: r => money(r.median) },
    { t: 'النسبة إلى الوسيط', r: 1, h: r => { const c = MK5.compa(r.pay, r.median); return c == null ? '—' : `<span class="num">${c}%</span>`; } }, { t: 'الموقع', h: cell }], list(), { cards: true, empty: 'لا يوجد موظفون' }); };
  draw(); $('#m5sf', box).onchange = e => { f = e.target.value; draw(); };
  $('#m5sx', box).onclick = () => { anSave(xlsxBook([{ name: tr('مقارنة السوق'), rows: [[tr('الرقم'), tr('الموظف'), tr('المسمى'), tr('الدرجة'), tr('القسم'), tr('الأجر'), tr('الربيع الأدنى'), tr('الوسيط'), tr('الربيع الأعلى'), tr('النسبة إلى الوسيط'), tr('الموقع')],
    ...list().map(r => [r.no || '', r.name, r.job || '', r.grade || '', r.dept || '', +r.pay, r.p25 == null ? '' : +r.p25, r.median == null ? '' : +r.median, r.p75 == null ? '' : +r.p75, MK5.compa(r.pay, r.median) ?? '', tr(M5_BAND[MK5.band(r)][0])])] }]), 'pay-market-' + cur.survey_date + '.xlsx'); if (typeof accessNote === 'function') accessNote('export', { ref: 'paymarket', label: 'XLSX · ' + tr('الأجور مقارنة بالسوق') }); };
  $('#m5sd', box).onclick = () => m5Sure('حذف الدراسة', 'تُحذف الدراسة وسطورها، ولا يتغير أي راتب.', 'حذف', async () => { await db.rpc('pay_survey_delete', { p_id: cur.id }); toast(tr('حُذفت')); if (location.hash === '#/paymarket') route(); else location.hash = '#/paymarket'; });
};
const m5MapSel = (id, gs, ts, v) => `<select data-mp="${id}" aria-label="${esc(tr('يقابله عندنا'))}">${none(v, tr('بلا ربط'))}${gs.length ? `<optgroup label="${esc(tr('الدرجات'))}">${gs.map(g => opt('g:' + g.id, g.code + ' · ' + uN(g.name), v)).join('')}</optgroup>` : ''}<optgroup label="${esc(tr('المسميات'))}">${ts.map(t => opt('t:' + t, t, v)).join('')}</optgroup></select>`;
const m5Titles = async () => { const e = await db.get('employees', Object.assign(m5Co(), { select: 'job_title', or: '(end_date.is.null,end_date.gte.' + today() + ')', limit: 10000 })).catch(() => []), m = new Map(); e.forEach(x => { const t = (x.job_title || '').trim(); if (t && !m.has(MK5.fold(t))) m.set(MK5.fold(t), t); }); return [...m.values()].sort((a, b) => a.localeCompare(b, 'ar')); };
async function m5Upload(gs) {
  const ts = await m5Titles(); let got = null;
  const d = modal(tr('رفع دراسة رواتب'), `<div class="fg">${field(tr('اسم الدراسة'), inp('name', '', 'required maxlength="120"'))}${field(tr('تاريخ الدراسة'), inp('date', '', `type="date" required max="${today()}"`))}
      ${field(tr('أرقام الدراسة عن'), `<select name="basis">${opt('total', tr('الأجر الشامل (الأساسي والبدلات)'))}${opt('basic', tr('الراتب الأساسي'))}</select>`)}${field(tr('المبالغ في الملف'), `<select name="per">${opt('month', tr('شهرية'))}${opt('year', tr('سنوية (تُقسم على 12)'))}</select>`)}
      ${field(tr('ملف الدراسة (Excel أو CSV)'), '<input type="file" name="file" accept=".xlsx,.csv,text/csv">', 'wide')}</div>
    <p class="muted small">${esc(tr('الأعمدة: المسمى أو الدرجة، الربيع الأدنى، الوسيط، الربيع الأعلى. تأكد أن ترخيص الدراسة يسمح لمنشأتك باستعمالها، وتبقى داخل حساب منشأتك.'))} <a href="#" id="m5ut">${esc(tr('تنزيل قالب'))}</a></p><div id="m5up"></div>`,
    { wide: true, onOk: async f => { if (!got) throw new Error(tr('اختر ملف الدراسة')); const { rows } = MK5.surveyRows(got.body, got.cols, f.per); if (!rows.length) throw new Error(tr('لا يوجد سطر صحيح في الملف'));
      const mp = {}; $$('[data-mp]', d).forEach(x => mp[x.dataset.mp] = x.value);
      const id = await db.rpc('pay_survey_save', { p_company: S.cid, p: { name: f.name, date: f.date, basis: f.basis, rows: rows.map((r, i) => Object.assign({}, r, m5Split(mp[i]))) } }); toast(tr('حُفظت الدراسة')); location.hash = '#/paymarket?s=' + id; } });
  $('#m5ut', d).onclick = e => { e.preventDefault(); anSave(templateXlsx([[tr('المسمى أو الدرجة'), tr('الربيع الأدنى'), tr('الوسيط'), tr('الربيع الأعلى')], ...(ts.length ? ts.slice(0, 200) : gs.map(g => g.code)).map(t => [t, '', '', ''])]), 'salary-survey.xlsx'); };
  const show = () => { if (!got) return; const { rows, bad } = MK5.surveyRows(got.body, got.cols, $('[name=per]', d).value), used = new Set();
    $('#m5up', d).innerHTML = `${bad.length ? `<div class="err">${esc(tr('سطور لم تُقرأ (وسيط ناقص، أو ترتيب غير صحيح، أو مكررة)'))}: <span class="num">${bad.slice(0, 30).join('، ')}</span></div>` : ''}<p><b class="num">${rows.length}</b> ${esc(tr('سطرا جاهزا. راجع الربط ثم احفظ:'))}</p>
      <div style="max-height:320px;overflow:auto">${tbl([{ t: 'في الدراسة', h: r => `<span data-nt>${esc(r.label)}</span>` }, { t: 'الوسيط', r: 1, h: r => money(r.median) }, { t: 'يقابله عندنا', h: r => { let v = MK5.suggest(r.label, gs, ts); if (used.has(v)) v = ''; used.add(v); return m5MapSel(rows.indexOf(r), gs, ts, v); } }], rows, { page: false, search: false, cards: true })}</div>`; };
  $('[name=per]', d).onchange = show;
  $('[name=file]', d).onchange = async e => { const file = e.target.files[0]; got = null; $('#m5up', d).innerHTML = ''; if (!file) return;
    try { const x = await readSheetFile(file), cols = MK5.surveyCols(x.hdr); if (cols.label == null || cols.median == null) throw new Error(tr('لم نجد عمود «المسمى أو الدرجة» وعمود «الوسيط» في السطر الأول. نزّل القالب وانسخ أرقامك إليه.'));
      got = { body: x.body, cols }; if (!$('[name=name]', d).value) $('[name=name]', d).value = file.name.replace(/\.\w+$/, '').slice(0, 120); show(); } catch (er) { showErr($('#m5up', d), er); } };
}
const m5Split = v => { v = v || ''; return { grade: v.startsWith('g:') ? v.slice(2) : null, title: v.startsWith('t:') ? v.slice(2) : null }; };
async function m5Map(s, gs, emps) {
  const [rs, ts] = await Promise.all([db.get('pay_survey_rows', { survey_id: m5Id(s.id), order: 'sort' }), m5Titles()]);
  const cnt = {}; emps.forEach(e => { if (e.row) cnt[e.row] = (cnt[e.row] || 0) + 1; });
  const val = r => r.grade_id ? 'g:' + r.grade_id : r.job_title ? 't:' + (ts.find(t => MK5.fold(t) === MK5.fold(r.job_title)) || r.job_title) : '';
  rs.forEach(r => { if (r.job_title && !ts.some(t => MK5.fold(t) === MK5.fold(r.job_title))) ts.push(r.job_title); });
  const d = modal(tr('ربط سطور الدراسة'), `<p class="muted small" style="margin-top:0">${esc(tr('المسمى يسبق الدرجة إذا طابق الموظف الاثنين. كل درجة أو مسمى لسطر واحد.'))}</p>${tbl([{ t: 'في الدراسة', h: r => `<span data-nt>${esc(r.label)}</span>` }, { t: 'الوسيط', r: 1, h: r => money(r.median) }, { t: 'يقابله عندنا', h: r => m5MapSel(r.id, gs, ts, val(r)) }, { t: 'الموظفون', r: 1, h: r => `<span class="num">${cnt[r.id] || 0}</span>` }], rs, { page: false, search: false, cards: true })}`,
    { wide: true, onOk: async () => { const ch = rs.map(r => ({ r, v: $(`[data-mp="${r.id}"]`, d).value })).filter(x => x.v !== val(x.r));
      const vs = rs.map(r => $(`[data-mp="${r.id}"]`, d).value).filter(Boolean), dup = vs.find((v, i) => vs.indexOf(v) !== i); if (dup) throw new Error(tr('درجة أو مسمى مربوط بسطرين'));
      for (const x of ch.filter(x => val(x.r))) await db.rpc('pay_survey_map', { p_row: x.r.id, p_grade: null, p_title: null });   // free the old places first, so two rows can swap
      for (const x of ch.filter(x => x.v)) { const m = m5Split(x.v); await db.rpc('pay_survey_map', { p_row: x.r.id, p_grade: m.grade, p_title: m.title }); }
      toast(tr('تم الحفظ')); route(); } });
}

/* ---------- 3. marketing e-mail ---------- */
const M5_ML = { draft: ['مسودة', ''], scheduled: ['مجدولة', 'info'], sending: ['قيد الإرسال', 'wait'], done: ['اكتملت', 'ok'], cancelled: ['أُلغيت', 'bad'] };
const M5_AUD = { customers: 'كل العملاء', segment: 'شريحة محفوظة', leads: 'العملاء المحتملون', event: 'مسجلو فعالية' };
const m5St = (M, s) => `<span class="badge ${M[s][1]}">${esc(tr(M[s][0]))}</span>`;
const m5When = t => t ? `<span class="num" dir="ltr">${esc(new Date(t).toLocaleString('sv-SE', { timeZone: 'Asia/Riyadh' }).slice(0, 16))}</span>` : '—';
VIEWS['#/mailings'] = async (page, arg, q) => {
  if (!m5Can()) return m5No(page);
  const [h, cs] = await Promise.all([db.rpc('mkt_mail_home', { p_company: S.cid }), m5Camps()]), cm = {}; cs.forEach(c => cm[c.id] = c.name);
  const own = has('owner', 'admin'), cq = q.get('c') || '', BX = { test: 'بانتظار رسالة الاختبار', auth: 'رُفضت كلمة مرور البريد', connect: 'تعذر الاتصال بخادم البريد', error: 'خطأ في الإرسال', off: 'موقوف', ok: 'يعمل' };
  const box = h.ready ? '' : `<div class="note" role="alert"><b>${esc(tr('اربط بريد منشأتك أولا'))}</b><br>${esc(tr('الرسائل التسويقية تخرج من بريد منشأتك فقط، ولا تخرج من بريد وعد أبدا.'))} ${h.box ? esc(tr('الحالة')) + ': ' + esc(tr(BX[h.box.status] || h.box.status)) + '. ' : ''}${own ? `<a href="#/secaudit?t=mail" id="m5bx">${esc(tr('افتح إعداد بريد المنشأة'))}</a>` : esc(tr('اطلب من المالك أو مدير النظام ربطه من الإعدادات.'))}</div>`;
  if (h.rep) { page.innerHTML = m5Head(esc(tr('الرسائل التسويقية بالبريد')), '') + `<div class="note">${esc(tr('الرسائل التسويقية لمدير المبيعات أو التسويق.'))}</div>`; return; }
  if (arg) return m5Mailing(page, h.mailings.find(m => m.id === arg), h, cs, cm, box);
  const ms = h.mailings.filter(m => !cq || m.campaign === cq);
  page.innerHTML = m5Head(esc(tr('الرسائل التسويقية بالبريد')), esc(tr('رسالة إلى من وافق على التسويق بالبريد فقط، من بريد منشأتك، وفيها تعريفكم ورابط إلغاء الاشتراك.')), m5Btn('m5lc', 'موافقة عميل محتمل') + m5Btn('m5ls', 'إعدادات الإرسال') + m5Btn('m5ln', 'رسالة جديدة', 'pri')) + box
    + (h.paused ? `<div class="note">${esc(tr('رفض مزود بريدكم المزيد اليوم، ويُستأنف الإرسال'))} ${m5When(h.paused)}</div>` : '') + (cq ? `<div class="note">${esc(tr('رسائل الحملة'))}: <a href="#/marketing/${esc(cq)}" data-nt>${esc(cm[cq] || '')}</a> · <a href="#/mailings">${esc(tr('عرض الكل'))}</a></div>` : '')
    + m5Kpi([['عناوين وافقت على البريد', h.consented], ['أُرسل اليوم من الحد اليومي', h.today + ' / ' + h.cap]])
    + tbl([{ t: 'الرقم', h: m => `<span class="num">${esc(m.no)}</span>` }, { t: 'الرسالة', h: m => `<span data-nt>${esc(m.name)}</span>` }, { t: 'الحملة', h: m => m.campaign ? `<span data-nt>${esc(cm[m.campaign] || '')}</span>` : '—' }, { t: 'الحالة', h: m => m5St(M5_ML, m.status) }, { t: 'الموعد', h: m => m5When(m.send_at) },
      { t: 'المستلمون', r: 1, h: m => `<span class="num">${m.total}</span>` }, { t: 'أُرسلت', r: 1, h: m => `<span class="num">${m.sent}</span>` }, { t: 'فشلت', r: 1, h: m => `<span class="num ${m.failed ? 'bad' : ''}">${m.failed}</span>` }, { t: 'ألغوا الاشتراك', r: 1, h: m => `<span class="num">${m.unsub}</span>` }], ms, { onRow: true, cards: true, empty: 'لا توجد رسائل بعد' })
    + `<p class="muted small"><a href="#/consents">${esc(tr('الموافقة على التسويق'))}</a> · <a href="#/audience">${esc(tr('شرائح الجمهور'))}</a></p>`;
  bindRows(page, ms, m => location.hash = '#/mailings/' + m.id);
  $('#m5ln', page).onclick = () => m5MailForm(null, cs, cq); $('#m5ls', page).onclick = () => m5MailSet(h); $('#m5lc', page).onclick = m5LeadOk;
};
function m5MailSet(h) {
  const c = S.company || {}, own = has('owner', 'admin');
  modal(tr('إعدادات الإرسال'), `<div class="fg">${field(tr('تعريف المرسل (يظهر في كل رسالة)'), `<textarea name="identity" rows="3" maxlength="300" required data-nt>${esc(h.identity || [c.name, c.city, c.cr_no ? tr('السجل التجاري') + ' ' + c.cr_no : ''].filter(Boolean).join('، '))}</textarea>`, 'wide')}${field(tr('الحد اليومي للرسائل'), inp('cap', h.cap, `type="number" min="1" max="2000" ${own ? 'required' : 'disabled'}`))}</div>
    <p class="muted small">${esc(tr('الاسم النظامي ووسيلة تواصل: عنوان أو هاتف أو بريد. اجعل الحد اليومي أقل من حد مزود بريدكم، فالبريد نفسه يرسل القسائم والعقود. ما زاد يُرسل في الأيام التالية.'))}</p>`,
    { onOk: async f => { await db.rpc('mkt_mail_set_save', { p_company: S.cid, p: Object.assign({ identity: f.identity }, own ? { cap: f.cap } : {}) }); toast(tr('تم الحفظ')); route(); } });
}
async function m5LeadOk() {
  const ls = (await db.get('crm_leads', Object.assign(m5Co(), { select: 'id,no,title,contact_name,prospect,email', email: 'not.is.null', stage: 'not.in.(won,lost)', order: 'created_at.desc', limit: 1000 }))).filter(l => l.email);
  modal(tr('موافقة عميل محتمل على البريد'), ls.length ? `<div class="fg">${field(tr('العميل المحتمل'), `<select name="l" required><option value="">—</option>${ls.map(l => opt(l.id, (uT(l.contact_name) || uT(l.prospect) || uT(l.title)) + ' · ' + l.email)).join('')}</select>`, 'wide')}${field(tr('الحالة'), `<select name="g">${opt('1', tr('وافق'))}${opt('0', tr('سحب موافقته'))}</select>`)}${field(tr('كيف وافق؟ (نموذج موقع، رسالة منه بتاريخ…)'), inp('ev', '', 'maxlength="500"'), 'wide')}</div>`
    : `<p>${esc(tr('لا يوجد عميل محتمل مفتوح له بريد. أضف البريد في صفحة الفرصة.'))}</p>`, ls.length ? { onOk: async f => { if (!f.l) throw new Error(tr('اختر العميل المحتمل')); await db.rpc('consent_set', { p_company: S.cid, p: { lead: f.l, channels: ['email'], granted: f.g === '1', evidence: f.ev } }); toast(tr('تم الحفظ')); route(); } } : {});
}
async function m5MailForm(m, cs, camp) {
  const [tp, sg, ev] = await Promise.all([db.get('mkt_mail_templates', Object.assign(m5Co(), { order: 'name' })), db.get('mkt_segments', Object.assign(m5Co(), { active: 'eq.true', select: 'id,name', order: 'name' })).catch(() => []), db.get('mkt_events', Object.assign(m5Co(), { select: 'id,name', order: 'starts.desc', limit: 200 })).catch(() => [])]);
  const v = m || { audience: { kind: 'customers' }, campaign: camp }, a = v.audience || {}, k = LANG === 'en' ? 'en' : 'ar';
  const d = modal(tr(m && m.id ? 'تعديل الرسالة' : 'رسالة جديدة'), `<div class="fg">${field(tr('اسم داخلي'), inp('name', v.name || '', 'required maxlength="120"'))}${field(tr('الحملة'), m5CampSel(cs, v.campaign))}
      ${field(tr('الجمهور'), `<select name="kind">${Object.entries(M5_AUD).map(([x, t]) => opt(x, tr(t), a.kind)).join('')}</select>`)}<div id="m5fa"></div><div class="wide small" id="m5fc" role="status"></div>
      ${field(tr('ابدأ من قالب'), `<select id="m5ft"><option value="">—</option><optgroup label="${esc(tr('قوالبكم'))}">${tp.map((t, i) => opt('s' + i, uN(t.name))).join('')}</optgroup><optgroup label="${esc(tr('قوالب جاهزة'))}">${MK5.TPL.map((t, i) => opt('r' + i, t[k][0])).join('')}</optgroup></select>`)}<div style="align-self:end">${tp.length ? `<button type="button" class="btn sm" id="m5fd" disabled>${esc(tr('حذف هذا القالب'))}</button>` : ''}</div>
      ${field(tr('عنوان الرسالة'), inp('subject', v.subject || '', 'required maxlength="150" dir="auto"'), 'wide')}${field(tr('النص'), `<textarea name="body" rows="10" maxlength="8000" required dir="auto">${esc(v.body || '')}</textarea>`, 'wide')}</div>
    <p class="muted small">${esc(tr('اكتب {الاسم} و{المنشأة} حيث تريدهما. نضيف كلمة إعلان وتعريفكم ورابط إلغاء الاشتراك إلى كل رسالة.'))}</p><label class="row small" style="gap:6px"><input type="checkbox" name="tpl" style="width:auto"> ${esc(tr('احفظ العنوان والنص قالبا لنا باسم الرسالة'))}</label>`,
    { wide: true, onOk: async f => { const un = MK5.tplVars(f.subject + ' ' + f.body); if (un.length) throw new Error(tr('خانة لا نعرفها') + ': ' + un.join(' '));
      const id = await db.rpc('mkt_mailing_save', { p_company: S.cid, p: { id: v.id || null, name: f.name, subject: f.subject, body: f.body, campaign: f.campaign || null, audience: aud() } });
      if (f.tpl) { const o = tp.find(t => t.name === f.name), row = { name: f.name.slice(0, 80), subject: f.subject, body: f.body }; if (o) await db.upd('mkt_mail_templates', { id: m5Id(o.id) }, row); else await db.ins('mkt_mail_templates', Object.assign(row, m5New())); }
      toast(tr('تم الحفظ')); if (location.hash === '#/mailings/' + id) route(); else location.hash = '#/mailings/' + id; } });
  const aud = () => { const kd = $('[name=kind]', d).value, x = $('[name=who]', d); return Object.assign({ kind: kd }, x && x.value ? { [{ segment: 'segment', leads: 'campaign', event: 'event' }[kd]]: x.value } : {}); };
  let n = 0;
  const count = async () => { const my = ++n, x = aud(), b = $('#m5fc', d); if ((x.kind === 'segment' && !x.segment) || (x.kind === 'event' && !x.event)) { b.textContent = ''; return; }
    try { const r = await db.rpc('mkt_mail_count', { p_company: S.cid, p_aud: x }); if (my !== n) return; b.innerHTML = `${esc(tr('في الجمهور'))}: <b class="num">${r.matched}</b> · ${esc(tr('وافقوا ولهم بريد'))}: <b class="num ${r.sendable ? '' : 'bad'}">${r.sendable}</b>${r.sendable > r.cap ? ` · ${esc(tr('أيام الإرسال بالحد اليومي'))}: <b class="num">${MK5.mailDays(r.sendable, r.cap)}</b>` : ''}`; } catch (e) { if (my === n) b.textContent = e.message; } };
  const who = () => { const kd = $('[name=kind]', d).value, L = { segment: ['الشريحة', sg, a.segment], event: ['الفعالية', ev, a.event], leads: ['من حملة (اختياري)', cs, a.campaign] }[kd];
    $('#m5fa', d).innerHTML = L ? field(tr(L[0]), `<select name="who">${none(L[2] || '')}${L[1].map(x => opt(x.id, uN(x.name), L[2] || '')).join('')}</select>`) + (kd === 'segment' && !sg.length ? `<a class="small" href="#/audience">${esc(tr('أنشئ شريحة أولا'))}</a>` : '') : ''; if ($('[name=who]', d)) $('[name=who]', d).onchange = count; count(); };
  $('[name=kind]', d).onchange = who; who();
  $('#m5ft', d).onchange = e => { const x = e.target.value, i = +x.slice(1), t = x[0] === 's' ? [0, tp[i].subject, tp[i].body] : x ? MK5.TPL[i][k] : null; if ($('#m5fd', d)) $('#m5fd', d).disabled = x[0] !== 's'; if (t) { $('[name=subject]', d).value = t[1]; $('[name=body]', d).value = t[2]; } };
  if ($('#m5fd', d)) $('#m5fd', d).onclick = async e => { const s = $('#m5ft', d), i = +s.value.slice(1); try { await busy(e.target, () => db.del('mkt_mail_templates', { id: m5Id(tp[i].id) })); s.selectedOptions[0].remove(); s.value = ''; e.target.disabled = true; toast(tr('حُذف القالب')); } catch (er) { showErr($('#merr', d), er); } };
}
const m5New = () => ({ company_id: S.cid });
function m5Mailing(page, m, h, cs, cm, box) {
  const back = `<a class="small back" href="#/mailings">${esc(tr('الرسائل التسويقية بالبريد'))}</a>`;
  if (!m) { page.innerHTML = back + `<div class="note">${esc(tr('الرسالة غير موجودة'))}</div>`; return; }
  const co = (S.company || {}).name || '', ho = MK5.holes(m.subject + '\n' + m.body), dr = m.status === 'draft', live = m.status === 'scheduled' || m.status === 'sending', p = t => esc(MK5.fill(t, tr('سارة'), co));
  page.innerHTML = m5Head(`<span data-nt>${esc(m.name)}</span> ${m5St(M5_ML, m.status)}`, `<span class="num">${esc(m.no)}</span> · ${esc(tr(M5_AUD[m.audience.kind] || ''))}${m.campaign ? ` · <a href="#/marketing/${m.campaign}" data-nt>${esc(cm[m.campaign] || '')}</a>` : ''}${m.send_at ? ' · ' + m5When(m.send_at) : ''}`,
      (dr ? m5Btn('m5me', 'تعديل') + m5Btn('m5mt', 'رسالة اختبار إلى بريدي') + m5Btn('m5mg', 'إرسال أو جدولة', 'pri') : m5Btn('m5mc', 'نسخ إلى رسالة جديدة')) + (dr || live ? m5Btn('m5mx', dr ? 'إلغاء المسودة' : 'إيقاف الإرسال', 'danger') : ''), back) + box
    + (ho.length ? `<div class="note" role="alert">${esc(tr('بقيت في النص فراغات لم تُعبأ'))}: <span data-nt>${esc(ho.join('، '))}</span></div>` : '') + (dr && !h.identity ? `<div class="note">${esc(tr('اكتب تعريف المرسل في إعدادات الإرسال قبل الإرسال.'))} <button type="button" class="btn sm" id="m5mi">${esc(tr('إعدادات الإرسال'))}</button></div>` : '')
    + (dr ? '<div class="card small" id="m5mn" role="status"></div>' : m5Kpi([['المستلمون', m.total], ['أُرسلت', m.sent], ['بانتظار الدور', m.waiting], ['فشلت', m.failed, m.failed ? 'bad' : ''], ['ألغوا الاشتراك بعدها', m.unsub], ['لم تُرسل (سحبوا الموافقة أو أُوقفت)', m.skipped]]))
    + `<div class="card"><h2>${esc(tr('المعاينة'))}</h2><p><b data-nt dir="auto">${esc(MK5.subject(m.subject, tr('سارة'), co))}</b></p><div dir="${MK5.isAr(m.body) ? 'rtl' : 'ltr'}" style="border:1px solid var(--line);border-radius:10px;padding:16px;max-width:620px" data-nt><p class="muted small">${esc(MK5.isAr(m.body) ? tr('رسالة إعلانية من') + ' ' + co : 'Advertisement from ' + ((S.company || {}).name_en || co))}</p>
      <div style="white-space:pre-wrap;overflow-wrap:anywhere">${p(m.body)}</div><hr><p class="muted small" style="white-space:pre-line">${esc(h.identity || '')}</p><p class="small"><u>${esc(MK5.isAr(m.body) ? tr('إلغاء الاشتراك') : 'Unsubscribe')}</u></p></div></div>`;
  m5On(page, '#m5mi', () => m5MailSet(h)); m5On(page, '#m5me', () => m5MailForm(m, cs)); m5On(page, '#m5mc', () => m5MailForm({ audience: m.audience, campaign: m.campaign, subject: m.subject, body: m.body, name: '' }, cs));
  m5On(page, '#m5mt', e => m5Act(e.target, async () => { const to = await db.rpc('mkt_mailing_test', { p_id: m.id }); toast(tr('تصلك رسالة الاختبار خلال دقائق على') + ' ' + to); }));
  m5On(page, '#m5mx', () => m5Sure(dr ? 'إلغاء المسودة' : 'إيقاف الإرسال', dr ? 'لا يمكن إرسال رسالة ملغاة، ويمكن نسخها.' : 'من لم تصله الرسالة بعد لن تصله. ما أُرسل لا يُسترجع.', 'تأكيد', async () => { await db.rpc('mkt_mailing_cancel', { p_id: m.id }); route(); }));
  if (!dr) return;
  let cnt = null; db.rpc('mkt_mail_count', { p_company: S.cid, p_aud: m.audience }).then(r => { cnt = r; if ($('#m5mn', page)) $('#m5mn', page).innerHTML = `${esc(tr('في الجمهور'))}: <b class="num">${r.matched}</b> · ${esc(tr('ستصل إلى'))}: <b class="num">${r.sendable}</b> · ${esc(tr('الحد اليومي'))}: <b class="num">${r.cap}</b>`; }).catch(e => { if ($('#m5mn', page)) $('#m5mn', page).textContent = e.message; });
  m5On(page, '#m5mg', () => { if (ho.length) return toast(tr('عبئ الفراغات في النص أولا'));
    modal(tr('إرسال أو جدولة'), `<p>${esc(tr('ستصل إلى'))} <b class="num">${cnt ? cnt.sendable : '—'}</b> ${esc(tr('ممن وافقوا، بحد يومي'))} <b class="num">${h.cap}</b>. ${esc(tr('لا يُعدّل النص بعد التأكيد.'))}</p><div class="fg">${field(tr('الموعد بتوقيت الرياض (فارغ: الآن)'), inp('at', '', 'type="datetime-local"'))}</div>`,
      { ok: tr('تأكيد الإرسال'), onOk: async f => { const k = await db.rpc('mkt_mailing_schedule', { p_id: m.id, p_at: f.at ? f.at + ':00+03:00' : null }); toast(tr('جُدولت إلى') + ' ' + k); route(); } }); });
}

/* ---------- 4. public relations ---------- */
const M5_RV = { idea: ['فكرة', ''], draft: ['مسودة', ''], review: ['بانتظار الاعتماد', 'wait'], approved: ['معتمد', 'info'], published: ['منشور', 'ok'] };
const M5_TONE = { positive: ['إيجابية', 'ok'], neutral: ['محايدة', ''], negative: ['سلبية', 'bad'] };
const m5People = () => db.rpc('chat_people', { p_company: S.cid }).catch(() => []);
const m5Mine = ow => ow !== (S.session.user || {}).id || has('owner', 'admin');   // the writer does not approve his own text (the server decides)
VIEWS['#/pr'] = async (page, arg, q) => {
  if (!m5Can()) return m5No(page);
  if (arg) return m5Release(page, arg);
  const t = ['rel', 'cov', 'con', 'fol'].includes(q.get('t')) ? q.get('t') : 'rel', co = m5Co(), cq = q.get('c') || '';
  const [rel, con, fol, cs, ppl] = await Promise.all([db.get('pr_releases', Object.assign({}, co, { order: 'created_at.desc', limit: 500 })), db.get('pr_contacts', Object.assign({}, co, { order: 'name', limit: 2000 })), db.get('pr_followups', Object.assign({}, co, { order: 'due_on', done_at: 'is.null', limit: 500 })), m5Camps(), m5People()]);
  const rm = {}, km = {}, um = {}; rel.forEach(x => rm[x.id] = x); con.forEach(x => km[x.id] = x); ppl.forEach(x => um[x.user_id] = x.name);
  const late = fol.filter(x => x.due_on <= today()).length;
  page.innerHTML = m5Head(esc(tr('العلاقات العامة')), esc(tr('البيانات الصحفية واعتمادها، وما نُشر عنكم، وجهات الإعلام ومتابعتها.')), m5Btn('m5pn', { rel: 'بيان جديد', cov: 'تسجيل تغطية', con: 'جهة إعلامية جديدة', fol: 'متابعة جديدة' }[t], 'pri')) + m5Tabs('#/pr', [['rel', 'البيانات الصحفية'], ['cov', 'التغطية الإعلامية'], ['con', 'جهات الإعلام'], ['fol', 'المتابعة', late]], t) + '<div id="m5pb"></div>';
  const b = $('#m5pb', page), add = $('#m5pn', page), relSel = v => `<select name="release_id">${none(v || '')}${rel.map(r => opt(r.id, r.no + ' · ' + uT(r.title), v || '')).join('')}</select>`, conSel = (v, need) => `<select name="contact_id" ${need ? 'required' : ''}>${none(v || '')}${con.filter(c => c.active || c.id === v).map(c => opt(c.id, uN(c.name) + (c.outlet ? ' · ' + c.outlet : ''), v || '')).join('')}</select>`;
  const put = async (tb, x, row) => { if (x) await db.upd(tb, { id: m5Id(x.id) }, row); else await db.ins(tb, Object.assign(row, m5New())); toast(tr('تم الحفظ')); route(); };
  if (t === 'rel') {
    const rs = rel.filter(r => !cq || r.campaign_id === cq);
    b.innerHTML = tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.no)}</span>` }, { t: 'العنوان', h: r => `<span data-nt>${esc(r.title)}</span>` }, { t: 'الحالة', h: r => m5St(M5_RV, r.status) }, { t: 'موعد النشر', h: r => fdate(r.published_on || r.planned_on) }, { t: 'كتبه', h: r => `<span data-nt>${esc(um[r.written_by] || '—')}</span>` }], rs, { onRow: true, cards: true, empty: 'لا توجد بيانات صحفية بعد' });
    bindRows(b, rs, r => location.hash = '#/pr/' + r.id); add.onclick = () => m5RelForm(null, cs, cq);
  } else if (t === 'cov') {
    const from = q.get('from') || addDays(today(), -365), cv = await db.get('pr_coverage', Object.assign({}, co, { covered_on: 'gte.' + from, order: 'covered_on.desc', limit: 1000 })), n = k => cv.filter(x => x.tone === k).length;
    b.innerHTML = m5Kpi([['التغطيات خلال سنة', cv.length], ['إيجابية', n('positive'), 'ok'], ['محايدة', n('neutral')], ['سلبية', n('negative'), n('negative') ? 'bad' : '']]) + tbl([{ t: 'التاريخ', h: x => fdate(x.covered_on) }, { t: 'الوسيلة', h: x => `<span data-nt>${esc(x.outlet)}</span>` }, { t: 'العنوان', h: x => `<span data-nt>${esc(x.title)}</span>` }, { t: 'النبرة', h: x => m5St(M5_TONE, x.tone) }, { t: 'البيان', h: x => x.release_id && rm[x.release_id] ? `<a href="#/pr/${x.release_id}" class="num">${esc(rm[x.release_id].no)}</a>` : '—' }, { t: 'الرابط', h: x => m5Link(x.url) || '—' }], cv, { onRow: true, cards: true, empty: 'لا توجد تغطية مسجلة بعد' });
    const form = x => { const v = x || { covered_on: today(), tone: 'neutral' }, d = modal(tr(x ? 'تغطية إعلامية' : 'تسجيل تغطية'), `<div class="fg">${field(tr('الوسيلة الإعلامية'), inp('outlet', v.outlet, 'required maxlength="120"'))}${field(tr('التاريخ'), inp('covered_on', v.covered_on, 'type="date" required'))}${field(tr('عنوان الخبر'), inp('title', v.title, 'required maxlength="300"'), 'wide')}${field(tr('الرابط'), inp('url', v.url, 'type="url" dir="ltr" placeholder="https://" maxlength="1000"'), 'wide')}
        ${field(tr('النبرة'), `<select name="tone">${Object.entries(M5_TONE).map(([k, [z]]) => opt(k, tr(z), v.tone)).join('')}</select>`)}${field(tr('البيان المرتبط'), relSel(v.release_id))}${field(tr('الصحفي أو جهة الاتصال'), conSel(v.contact_id))}${field(tr('ملاحظات'), `<textarea name="note" rows="2" maxlength="1000">${esc(v.note || '')}</textarea>`, 'wide')}</div>${x ? `<div id="m5pf"></div>${m5Btn('m5pd', 'حذف التغطية', 'sm danger')}` : `<p class="muted small">${esc(tr('احفظ التغطية ثم افتحها لإرفاق قصاصة أو صورة.'))}</p>`}`,
        { onOk: async f => { if (!f.outlet || !f.title || !f.covered_on) throw new Error(tr('أدخل الوسيلة والعنوان والتاريخ')); if (f.url && !/^https?:\/\//.test(f.url)) throw new Error(tr('الرابط يبدأ بـ https://')); await put('pr_coverage', x, { outlet: f.outlet, title: f.title, covered_on: f.covered_on, url: blank(f.url), tone: f.tone, release_id: blank(f.release_id), contact_id: blank(f.contact_id), note: blank(f.note) }); } });
      if (x) { fileBox($('#m5pf', d), 'pr_files', 'coverage_id', x.id); m5On(d, '#m5pd', () => { d.close(); m5Sure('حذف التغطية', 'تُحذف التغطية ومرفقاتها.', 'حذف', async () => { await db.del('pr_coverage', { id: m5Id(x.id) }); route(); }); }); } };
    bindRows(b, cv, form); add.onclick = () => form(null);
  } else if (t === 'con') {
    b.innerHTML = tbl([{ t: 'الاسم', h: x => `<span data-nt>${esc(x.name)}</span>${x.active ? '' : ' ' + bdg('غير نشط')}` }, { t: 'الوسيلة', h: x => `<span data-nt>${esc(x.outlet || '—')}</span>` }, { t: 'الصفة', h: x => `<span data-nt>${esc(x.role || '—')}</span>` }, { t: 'المجال', h: x => `<span data-nt>${esc(x.beat || '—')}</span>` }, { t: 'البريد', h: x => x.email ? `<a dir="ltr" href="mailto:${esc(x.email)}">${esc(x.email)}</a>` : '—' }, { t: 'الجوال', h: x => x.phone ? `<span class="num" dir="ltr">${esc(x.phone)}</span>` : '—' }], con, { onRow: true, cards: true, empty: 'لا توجد جهات إعلامية بعد' });
    const form = x => { const v = x || { active: true }; modal(tr(x ? 'تعديل جهة إعلامية' : 'جهة إعلامية جديدة'), `<div class="fg">${field(tr('الاسم'), inp('name', v.name, 'required maxlength="120"'))}${field(tr('الوسيلة'), inp('outlet', v.outlet, 'maxlength="120"'))}${field(tr('الصفة'), inp('role', v.role, 'maxlength="80"'))}${field(tr('المجال الذي يغطيه'), inp('beat', v.beat, 'maxlength="120"'))}${field(tr('البريد'), inp('email', v.email, 'type="email" dir="ltr" maxlength="200"'))}${field(tr('الجوال'), inp('phone', v.phone, 'dir="ltr" maxlength="30"'))}
      ${field(tr('ملاحظات'), `<textarea name="note" rows="2" maxlength="500">${esc(v.note || '')}</textarea>`, 'wide')}<label class="row" style="gap:6px"><input type="checkbox" name="active" style="width:auto" ${v.active ? 'checked' : ''}> ${esc(tr('نشط'))}</label></div>`,
      { onOk: async f => { if (f.name.length < 2) throw new Error(tr('أدخل الاسم')); if (f.email && !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(f.email)) throw new Error(tr('البريد غير صحيح')); await put('pr_contacts', x, { name: f.name, outlet: blank(f.outlet), role: blank(f.role), beat: blank(f.beat), email: blank(f.email), phone: blank(f.phone), note: blank(f.note), active: f.active }); } }); };
    bindRows(b, con, form); add.onclick = () => form(null);
  } else {
    b.innerHTML = tbl([{ t: 'الموعد', h: x => `<span class="${x.due_on < today() ? 'bad' : ''}">${fdate(x.due_on)}</span>` }, { t: 'الجهة', h: x => `<span data-nt>${esc((km[x.contact_id] || {}).name || '')}</span>` }, { t: 'المطلوب', h: x => `<span data-nt>${esc(x.what)}</span>` }, { t: 'البيان', h: x => x.release_id && rm[x.release_id] ? `<a href="#/pr/${x.release_id}" class="num">${esc(rm[x.release_id].no)}</a>` : '—' }, { t: 'المسؤول', h: x => `<span data-nt>${esc(um[x.owner_id] || '—')}</span>` }, { t: '', h: x => `<button type="button" class="btn sm" data-fdn="${x.id}">${esc(tr('تمت'))}</button>` }], fol, { cards: true, empty: 'لا توجد متابعات مفتوحة' });
    b.addEventListener('click', e => { const x = e.target.closest('[data-fdn]'); if (x) m5Ask('إغلاق المتابعة', 'النتيجة (اختياري)', 'تمت', async v => { await db.upd('pr_followups', { id: m5Id(x.dataset.fdn) }, { done_at: new Date().toISOString(), result: blank(v) }); route(); }); });
    add.onclick = () => { if (!con.length) return toast(tr('أضف جهة إعلامية أولا')); modal(tr('متابعة جديدة'), `<div class="fg">${field(tr('الجهة'), conSel('', true))}${field(tr('الموعد'), inp('due_on', addDays(today(), 3), 'type="date" required'))}${field(tr('المطلوب'), inp('what', '', 'required maxlength="300"'), 'wide')}${field(tr('البيان المرتبط'), relSel(''))}${field(tr('المسؤول'), m5Who(ppl, S.session.user.id))}</div>`,
      { onOk: async f => { if (!f.contact_id || !f.due_on || f.what.length < 2) throw new Error(tr('اختر الجهة والموعد واكتب المطلوب')); await put('pr_followups', null, { contact_id: f.contact_id, due_on: f.due_on, what: f.what, release_id: blank(f.release_id), owner_id: f.owner }); } }); };
  }
};
const m5Who = (ppl, v) => `<select name="owner">${ppl.some(p => p.user_id === v) || !v ? '' : opt(v, tr('أنا'), v)}${ppl.map(p => opt(p.user_id, uN(p.name), v)).join('')}</select>`;
function m5RelForm(r, cs, camp) {
  const v = r || { campaign_id: camp };
  modal(tr(r ? 'تعديل البيان' : 'بيان جديد'), `<div class="fg">${field(tr('العنوان'), inp('title', v.title, 'required maxlength="200"'), 'wide')}${field(tr('النص'), `<textarea name="body" rows="12" maxlength="20000" dir="auto">${esc(v.body || '')}</textarea>`, 'wide')}${field(tr('للتواصل الإعلامي (الاسم والهاتف أو البريد)'), inp('contact', v.contact, 'maxlength="300"'), 'wide')}${field(tr('موعد النشر المخطط'), inp('planned_on', v.planned_on, 'type="date"'))}${field(tr('الحملة'), m5CampSel(cs, v.campaign_id))}</div>${r && r.status !== 'draft' ? `<p class="muted small">${esc(tr('تغيير النص يعيده مسودة تحتاج اعتمادا جديدا.'))}</p>` : ''}`,
    { wide: true, onOk: async f => { const id = await db.rpc('pr_release_save', { p_company: S.cid, p: { id: r ? r.id : null, title: f.title, body: f.body, contact: f.contact, planned_on: f.planned_on, campaign: f.campaign || null } }); toast(tr('تم الحفظ')); if (r) route(); else location.hash = '#/pr/' + id; } });
}
async function m5Release(page, id) {
  const [[r], cs, cv, ppl] = await Promise.all([db.get('pr_releases', { id: m5Id(id), company_id: 'eq.' + S.cid }), m5Camps(), db.get('pr_coverage', { release_id: m5Id(id), order: 'covered_on.desc' }), m5People()]), back = `<a class="small back" href="#/pr">${esc(tr('العلاقات العامة'))}</a>`;
  if (!r) { page.innerHTML = back + `<div class="note">${esc(tr('البيان غير موجود'))}</div>`; return; }
  const nm = u => (ppl.find(p => p.user_id === u) || {}).name || '—', s = r.status, mv = (to, p = {}) => db.rpc('pr_release_move', { p_id: r.id, p_to: to, p }).then(() => { toast(tr('تم الحفظ')); route(); }), full = `${r.title}\n\n${r.body}${r.contact ? '\n\n' + tr('للتواصل الإعلامي') + ': ' + r.contact : ''}`;
  page.innerHTML = m5Head(`<span data-nt>${esc(r.title)}</span> ${m5St(M5_RV, s)}`, `<span class="num">${esc(r.no)}</span> · ${esc(tr('كتبه'))} <span data-nt>${esc(nm(r.written_by))}</span>${r.approved_by ? ` · ${esc(tr('اعتمده'))} <span data-nt>${esc(nm(r.approved_by))}</span>` : ''}${r.published_on || r.planned_on ? ' · ' + fdate(r.published_on || r.planned_on) : ''} ${m5Link(r.url)}`,
      m5Btn('m5rc', 'نسخ النص') + m5Btn('m5rp', 'طباعة') + (s !== 'published' ? m5Btn('m5re', 'تعديل') : '') + (s === 'draft' ? m5Btn('m5rs', 'طلب الاعتماد', 'pri') : '') + (s === 'review' || s === 'approved' ? m5Btn('m5rb', 'إعادة للتعديل') : '') + (s === 'review' && m5Mine(r.written_by) ? m5Btn('m5ra', 'اعتماد', 'pri') : '') + (s === 'approved' ? m5Btn('m5ru', 'سُجل نشره', 'pri') : ''), back)
    + (r.back_note ? `<div class="note">${esc(tr('ملاحظة الإعادة'))}: <span data-nt>${esc(r.back_note)}</span></div>` : '') + (s === 'review' && !m5Mine(r.written_by) ? `<div class="note">${esc(tr('ينتظر اعتماد المالك أو الإدارة أو زميل غير كاتبه.'))}</div>` : '')
    + `<div class="card" id="m5rx"><h2 data-nt>${esc(r.title)}</h2><div data-nt dir="auto" style="white-space:pre-wrap;overflow-wrap:anywhere">${esc(r.body) || '—'}</div>${r.contact ? `<p class="small"><b>${esc(tr('للتواصل الإعلامي'))}:</b> <span data-nt>${esc(r.contact)}</span></p>` : ''}</div><div class="card" id="m5rf"></div>
    <div class="card"><h2>${esc(tr('ما نُشر عن هذا البيان'))}</h2>${tbl([{ t: 'التاريخ', h: x => fdate(x.covered_on) }, { t: 'الوسيلة', h: x => `<span data-nt>${esc(x.outlet)}</span>` }, { t: 'العنوان', h: x => `<span data-nt>${esc(x.title)}</span>` }, { t: 'النبرة', h: x => m5St(M5_TONE, x.tone) }, { t: 'الرابط', h: x => m5Link(x.url) || '—' }], cv, { cards: true, empty: 'لا توجد تغطية مسجلة بعد' })}</div>${s === 'draft' || s === 'review' ? m5Btn('m5rd', 'حذف البيان', 'sm danger') : ''}`;
  fileBox($('#m5rf', page), 'pr_files', 'release_id', r.id);
  m5On(page, '#m5rc', () => m5Copy(full)); m5On(page, '#m5rp', () => printBlock($('#m5rx', page), r.no)); m5On(page, '#m5re', () => m5RelForm(r, cs)); m5On(page, '#m5rs', e => m5Act(e.target, async () => { if (String(r.body || '').trim().length < 20) throw new Error(tr('نص البيان قصير: اكتب 20 حرفا على الأقل')); return mv('review'); })); m5On(page, '#m5ra', e => m5Act(e.target, () => mv('approved')));
  m5On(page, '#m5rb', () => m5Ask('إعادة للتعديل', 'ما المطلوب تعديله؟', 'إعادة', v => mv('draft', { note: v })));
  m5On(page, '#m5ru', () => modal(tr('تسجيل النشر'), `<div class="fg">${field(tr('تاريخ النشر'), inp('on', today(), 'type="date" required'))}${field(tr('رابط البيان المنشور (اختياري)'), inp('url', '', 'type="url" dir="ltr" placeholder="https://"'))}</div><p class="muted small">${esc(tr('بعد التسجيل لا يتغير النص.'))}</p>`, { onOk: f => mv('published', f) }));
  m5On(page, '#m5rd', () => m5Sure('حذف البيان', 'يُحذف البيان ومرفقاته.', 'حذف', async () => { await db.rpc('pr_release_delete', { p_id: r.id }); location.hash = '#/pr'; }));
}

/* ---------- 5. the content calendar ---------- */
const M5_CH = { x: 'إكس', instagram: 'إنستغرام', linkedin: 'لينكدإن', snapchat: 'سناب شات', tiktok: 'تيك توك', facebook: 'فيسبوك', youtube: 'يوتيوب', whatsapp: 'واتساب', website: 'الموقع أو المدونة', other: 'أخرى' };
VIEWS['#/content'] = async (page, arg, q) => {
  if (!m5Can()) return m5No(page);
  const ym = /^\d{4}-(0[1-9]|1[0-2])$/.test(q.get('m') || '') ? q.get('m') : today().slice(0, 7), vw = q.get('v') === 'list' ? 'list' : 'month', ch = M5_CH[q.get('ch')] ? q.get('ch') : '', cq = /^[0-9a-f-]{36}$/.test(q.get('c') || '') ? q.get('c') : '', st = M5_RV[q.get('st')] ? q.get('st') : '';
  const W = MK5.month(ym), a = W[0][0].d, z = W[W.length - 1][6].d, F = Object.assign(m5Co(), ch ? { channel: 'eq.' + ch } : {}, cq ? { campaign_id: 'eq.' + cq } : {}, st ? { status: 'eq.' + st } : {});
  const [ps, un, cs, ppl] = await Promise.all([db.get('content_posts', Object.assign({}, F, { and: `(planned_on.gte.${a},planned_on.lte.${z})`, order: 'planned_on,planned_time.nullslast,created_at', limit: 1000 })), db.get('content_posts', Object.assign({}, F, { planned_on: 'is.null', order: 'created_at.desc', limit: 200 })), m5Camps(), m5People()]);
  const um = {}, cm = {}; ppl.forEach(p => um[p.user_id] = p.name); cs.forEach(c => cm[c.id] = c.name);
  const go5 = o => { const p = Object.assign({ v: vw, m: ym, ch, c: cq, st }, o); location.hash = '#/content?' + Object.entries(p).filter(x => x[1]).map(x => x.join('=')).join('&'); };
  const name = new Date(ym + '-01T12:00:00Z').toLocaleDateString(dLoc('ar-SA-u-ca-gregory-nu-latn'), { month: 'long', year: 'numeric' }), chip = p => `<button type="button" class="m5p ${M5_RV[p.status][1]}" data-po="${p.id}" title="${esc(uT(p.title))}"><span class="small">${esc(tr(M5_CH[p.channel]))}</span> <span data-nt>${esc(p.title)}</span></button>`;
  const sel = (k, L, v, t) => `<select data-fl="${k}" aria-label="${esc(tr(t))}">${none(v, tr(t))}${L.map(([x, y]) => opt(x, y, v)).join('')}</select>`, inM = ps.filter(p => p.planned_on.slice(0, 7) === ym);
  const cols = [{ t: 'الموعد', h: p => p.planned_on ? fdate(p.planned_on) + (p.planned_time ? ` <span class="num">${esc(p.planned_time.slice(0, 5))}</span>` : '') : '—' }, { t: 'القناة', h: p => esc(tr(M5_CH[p.channel])) }, { t: 'المنشور', h: p => `<span data-nt>${esc(p.title)}</span>` }, { t: 'الحالة', h: p => m5St(M5_RV, p.status) }, { t: 'المسؤول', h: p => `<span data-nt>${esc(um[p.owner_id] || '—')}</span>` }, { t: 'الحملة', h: p => p.campaign_id ? `<span data-nt>${esc(cm[p.campaign_id] || '')}</span>` : '—' }];
  page.innerHTML = m5Head(esc(tr('تقويم المحتوى')), esc(tr('خطط منشوراتك حسب القناة واعتمدها، ثم انسخ النص وانشره بنفسك. وعد لا ينشر في حساباتك.')), m5Btn('m5cn', 'منشور جديد', 'pri'))
    + `<div class="card"><div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:8px"><div class="row" style="gap:6px"><button type="button" class="btn sm" id="m5cp" aria-label="${esc(tr('الشهر السابق'))}">‹</button><b id="m5cm" data-nt>${esc(name)}</b><button type="button" class="btn sm" id="m5cx" aria-label="${esc(tr('الشهر التالي'))}">›</button></div>
      <div class="row" role="group" aria-label="${esc(tr('طريقة العرض'))}" style="gap:4px"><button type="button" class="btn sm ${vw === 'month' ? 'pri' : ''}" data-vw="month" aria-pressed="${vw === 'month'}">${esc(tr('شهري'))}</button><button type="button" class="btn sm ${vw === 'list' ? 'pri' : ''}" data-vw="list" aria-pressed="${vw === 'list'}">${esc(tr('عرض كقائمة'))}</button></div></div>
      <div class="row m5fl" style="gap:6px;flex-wrap:wrap;margin-top:8px">${sel('ch', Object.entries(M5_CH).map(([k, t]) => [k, tr(t)]), ch, 'كل القنوات')}${sel('st', Object.entries(M5_RV).map(([k, [t]]) => [k, tr(t)]), st, 'كل الحالات')}${sel('c', cs.map(c => [c.id, c.name]), cq, 'كل الحملات')}</div></div>`
    + (vw === 'month' ? `<div class="m5cal" role="grid" aria-label="${esc(name)}"><div class="m5w m5h" role="row">${['الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت'].map(t => `<div role="columnheader"><span>${esc(tr(t))}</span></div>`).join('')}</div>${W.map(w => `<div class="m5w" role="row">${w.map(c => { const l = ps.filter(p => p.planned_on === c.d); return `<div role="gridcell" class="m5d${c.in ? '' : ' off'}${c.d === today() ? ' now' : ''}"><button type="button" class="m5n num" data-dy="${c.d}" aria-label="${esc(c.d + ' · ' + l.length + ' ' + tr('منشورات'))}">${+c.d.slice(8)}${l.length ? `<i>${l.length}</i>` : ''}</button>${l.slice(0, 4).map(chip).join('')}${l.length > 4 ? `<button type="button" class="m5p" data-dy="${c.d}">+${l.length - 4}</button>` : ''}</div>`; }).join('')}</div>`).join('')}</div>`
      : `<div class="card" id="m5cl">${tbl(cols, inM, { onRow: true, cards: true, empty: 'لا توجد منشورات في هذا الشهر' })}</div>`)
    + `<div class="card" id="m5cu"><h2>${esc(tr('بلا موعد'))}</h2>${tbl(cols.slice(1), un, { onRow: true, cards: true, empty: 'لا توجد أفكار بلا موعد' })}</div>`;
  const open = p => m5Post(p, cs, ppl, um), day = dd => { const l = ps.filter(p => p.planned_on === dd); if (!l.length) return m5PostForm(null, cs, ppl, { planned_on: dd, campaign_id: cq, channel: ch });
    const d = modal(fdate(dd), l.map(chip).join('') + `<div style="margin-top:10px">${m5Btn('m5da', 'منشور جديد في هذا اليوم', 'sm')}</div>`); d.querySelectorAll('[data-po]').forEach(x => x.onclick = () => { d.close(); open(l.find(p => p.id === x.dataset.po)); }); $('#m5da', d).onclick = () => { d.close(); m5PostForm(null, cs, ppl, { planned_on: dd, campaign_id: cq, channel: ch }); }; };
  $('#m5cn', page).onclick = () => m5PostForm(null, cs, ppl, { planned_on: ym === today().slice(0, 7) ? today() : ym + '-01', campaign_id: cq, channel: ch }); $('#m5cp', page).onclick = () => go5({ m: MK5.shift(ym, -1) }); $('#m5cx', page).onclick = () => go5({ m: MK5.shift(ym, 1) });
  $$('[data-vw]', page).forEach(x => x.onclick = () => go5({ v: x.dataset.vw })); $$('[data-fl]', page).forEach(x => x.onchange = () => go5({ [x.dataset.fl]: x.value })); $$('[data-dy]', page).forEach(x => x.onclick = () => day(x.dataset.dy)); $$('.m5cal [data-po]', page).forEach(x => x.onclick = () => open(ps.find(p => p.id === x.dataset.po)));
  if ($('#m5cl', page)) bindRows($('#m5cl', page), inM, open); bindRows($('#m5cu', page), un, open);
};
function m5PostForm(p, cs, ppl, def) {
  const v = p || Object.assign({ owner_id: S.session.user.id }, def);
  modal(tr(p ? 'تعديل المنشور' : 'منشور جديد'), `<div class="fg">${field(tr('العنوان الداخلي'), inp('title', v.title, 'required maxlength="160"'), 'wide')}${field(tr('القناة'), `<select name="channel" required>${Object.entries(M5_CH).map(([k, t]) => opt(k, tr(t), v.channel)).join('')}</select>`)}${field(tr('المسؤول'), m5Who(ppl, v.owner_id))}${field(tr('اليوم'), inp('on', v.planned_on, 'type="date"'))}${field(tr('الساعة'), inp('time', (v.planned_time || '').slice(0, 5), 'type="time"'))}
      ${field(tr('النص (اتركه فارغا إن كانت فكرة)'), `<textarea name="body" rows="8" maxlength="10000" dir="auto">${esc(v.body || '')}</textarea><div class="small muted num" id="m5pc" aria-live="polite"></div>`, 'wide')}${field(tr('الحملة'), m5CampSel(cs, v.campaign_id))}${field(tr('ملاحظات'), inp('note', v.note, 'maxlength="1000"'))}</div>${p && ['review', 'approved'].includes(p.status) ? `<p class="muted small">${esc(tr('تغيير النص يعيده مسودة تحتاج اعتمادا جديدا.'))}</p>` : ''}`,
    { wide: true, onOk: async f => { await db.rpc('content_save', { p_company: S.cid, p: Object.assign({ id: p ? p.id : null }, f, { campaign: f.campaign || null }) }); toast(tr('تم الحفظ')); route(); } });
  const t = $('#dlg [name=body]'), c = () => $('#m5pc').textContent = tr('عدد الأحرف') + ': ' + [...t.value].length; t.oninput = c; c();
}
function m5Post(p, cs, ppl, um) {
  const s = p.status, mv = (to, x = {}) => db.rpc('content_move', { p_id: p.id, p_to: to, p: x }).then(() => { toast(tr('تم الحفظ')); $('#dlg').close(); route(); });
  const d = modal(uT(p.title), `<p>${m5St(M5_RV, s)} · ${esc(tr(M5_CH[p.channel]))}${p.planned_on ? ' · ' + fdate(p.planned_on) + (p.planned_time ? ` <span class="num">${esc(p.planned_time.slice(0, 5))}</span>` : '') : ''} · <span data-nt>${esc(um[p.owner_id] || '')}</span> ${m5Link(p.url)}</p>${p.back_note ? `<div class="note">${esc(tr('ملاحظة الإعادة'))}: <span data-nt>${esc(p.back_note)}</span></div>` : ''}
    <div class="card" data-nt dir="auto" style="white-space:pre-wrap;overflow-wrap:anywhere">${esc(p.body) || '—'}</div>${p.note ? `<p class="small muted" data-nt>${esc(p.note)}</p>` : ''}${s === 'review' && !m5Mine(p.written_by) ? `<div class="note">${esc(tr('ينتظر اعتماد المالك أو الإدارة أو زميل غير كاتبه.'))}</div>` : ''}
    <div class="row" style="flex-wrap:wrap;gap:6px">${p.body ? m5Btn('m5oc', 'نسخ النص') : ''}${s !== 'published' ? m5Btn('m5oe', 'تعديل') : ''}${(s === 'idea' || s === 'draft') && p.body ? m5Btn('m5os', 'طلب الاعتماد', 'pri') : ''}${s === 'review' || s === 'approved' ? m5Btn('m5ob', 'إعادة للتعديل') : ''}${s === 'review' && m5Mine(p.written_by) ? m5Btn('m5oa', 'اعتماد', 'pri') : ''}${s === 'approved' ? m5Btn('m5ou', 'نشرته', 'pri') : ''}${s !== 'published' ? m5Btn('m5od', 'حذف', 'danger') : ''}</div><div id="m5oh"></div>`);
  const act = (id, fn) => m5On(d, id, e => busy(e.target, fn).catch(er => showErr($('#merr', d), er)));
  m5On(d, '#m5oc', () => m5Copy(p.body)); m5On(d, '#m5oe', () => { d.close(); m5PostForm(p, cs, ppl); }); act('#m5os', () => mv('review')); act('#m5oa', () => mv('approved'));
  m5On(d, '#m5ob', () => { d.close(); m5Ask('إعادة للتعديل', 'ما المطلوب تعديله؟', 'إعادة', v => mv('draft', { note: v })); });
  m5On(d, '#m5ou', () => { d.close(); modal(tr('تسجيل النشر'), field(tr('رابط المنشور (اختياري)'), inp('url', '', 'type="url" dir="ltr" placeholder="https://"')), { onOk: f => mv('published', f) }); });
  m5On(d, '#m5od', () => { d.close(); m5Sure('حذف المنشور', 'يُحذف المنشور من التقويم.', 'حذف', async () => { await db.rpc('content_delete', { p_id: p.id }); route(); }); });
}
