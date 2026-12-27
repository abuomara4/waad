'use strict';
/* ===== «الامتثال»: one page that gathers what the company must act on (owner / admin / HR) =====
   Everything comes from data already in Waad: document and contract expiries (doc_alerts), last month's payroll and its
   wage-protection file, GOSI changes from that payroll (gosi_report), Nitaqat estimate, missing employee data, company
   documents and vehicles, medical insurance. No government system is contacted: each card links to the page that fixes it. */
VIEWS['#/compliance'] = async (page, arg, q) => {
  if (!isHR()) { page.innerHTML = `<div class="note">${esc(tr('هذه الصفحة للمالك والموارد البشرية.'))}</div>`; return; }
  const td = today(), prev = new Date(td + 'T12:00:00Z'); prev.setUTCDate(1); prev.setUTCMonth(prev.getUTCMonth() - 1);
  const py = prev.getUTCFullYear(), pm = prev.getUTCMonth() + 1;
  const mx = await db.rpc('compliance_more', { p_company: S.cid }).catch(() => ({})), ab = attOn() ? await db.rpc('absence_report', { p_company: S.cid }).catch(() => null) : null, abs = ab && { over: ab.filter(x => /^art80/.test(x.level)).length, warn: ab.filter(x => x.level === 'warn_due').length };
  const [al, em, runs, ins, coN, sdx] = await Promise.all([db.rpc('doc_alerts', { p_company: S.cid, p_within: 30 }).catch(() => []), employeesMap(true),
    db.get('payroll_runs', { company_id: 'eq.' + S.cid, order: 'year.desc,month.desc', limit: 6 }).catch(() => []),
    db.rpc('insurance_alerts', { p_company: S.cid }).catch(() => []), typeof coExpiring === 'function' ? coExpiring().catch(() => 0) : 0, sdRows(true).catch(() => null)]);
  const act = Object.values(em).filter(e => !e.end_date || e.end_date >= td);
  const last = runs.find(r => r.year === py && r.month === pm), lastOk = runs.find(r => r.status !== 'draft');
  const gosi = lastOk ? await db.rpc('gosi_report', { p_run: lastOk.id }).catch(() => []) : [];
  const gosiTodo = gosi.filter(x => x.status || (x.prev_base != null && r2(x.prev_base) !== r2(x.base))).length;
  const docsExp = al.filter(a => a.kind === 'doc' && a.level === 'expired').length, docsSoon = al.filter(a => a.kind === 'doc' && a.level !== 'expired').length;
  const missing = al.filter(a => a.kind === 'missing').length, contracts = al.filter(a => a.kind === 'contract').length, prob = al.filter(a => a.kind === 'probation').length;
  const noIban = act.filter(e => !e.iban).length, noId = act.filter(e => !e.national_id).length;
  // Nitaqat estimate (same rule as «نطاقات والتوطين»)
  const th = (S.company && S.company.nitaqat) || {}, pct = nitPct(act), [bt, bc] = nitBand(pct, th);   // the same staff as «نطاقات والتوطين» (nitPool)
  // [state ok|warn|bad|info, title, number, sentence, link, button]
  const cards = [
    !last ? ['bad', 'حماية الأجور', '—', `${tr('لم يُجهَّز مسير رواتب')} ${pm}/${py}. ${tr('جهّزه واعتمده ثم نزّل ملف حماية الأجور لرفعه في مدد.')}`, '#/payroll', 'مسير الرواتب']
      : last.status === 'draft' ? ['warn', 'حماية الأجور', '—', `${tr('مسير')} ${pm}/${py} ${tr('مسودة لم يُعتمد بعد. اعتمده ثم نزّل ملف حماية الأجور.')}`, '#/payroll/' + last.id, 'فتح المسير']
      : ['ok', 'حماية الأجور', '✓', `${tr('مسير')} ${pm}/${py} ${tr('معتمد. ملف حماية الأجور جاهز للتنزيل من المسير.')}`, '#/payroll/' + last.id, 'فتح المسير'],
    !lastOk ? ['info', 'التأمينات الاجتماعية', '—', tr('يظهر هنا ما يلزم تحديثه في التأمينات بعد اعتماد أول مسير.'), '#/payroll', 'مسير الرواتب']
      : [gosiTodo ? 'warn' : 'ok', 'التأمينات الاجتماعية', gosiTodo || '✓', gosiTodo ? tr('موظفون جدد أو منتهية خدمتهم أو تغيّر أجرهم الخاضع للاشتراك: حدّثهم في التأمينات (تقرير التأمينات في المسير).') : tr('لا تغييرات تحتاج تحديثا في التأمينات حسب آخر مسير.'), '#/payroll/' + lastOk.id, 'تقرير التأمينات'],
    [docsExp ? 'bad' : docsSoon ? 'warn' : 'ok', 'وثائق الموظفين', docsExp + docsSoon || '✓', docsExp || docsSoon ? `${docsExp} ${tr('منتهية')} · ${docsSoon} ${tr('تنتهي خلال 30 يوما')} (${tr('إقامات، جوازات، رخص عمل…')})` : tr('لا وثائق منتهية أو قريبة الانتهاء.'), '#/docs', 'الوثائق'],
    [missing ? 'bad' : 'ok', 'وثائق وعقود ناقصة', missing || '✓', missing ? tr('موظفون بلا عقد ساري، أو غير سعوديين بلا إقامة أو رخصة عمل مسجلة.') : tr('لكل موظف عقد، وللوافدين إقامة ورخصة عمل.'), '#/docs', 'الوثائق'],
    [contracts || prob ? 'warn' : 'ok', 'العقود وفترات التجربة', contracts + prob || '✓', contracts || prob ? `${contracts} ${tr('عقد محدد المدة ينتهي خلال 30 يوما')} · ${prob} ${tr('فترة تجربة تنتهي')}` : tr('لا عقود أو فترات تجربة تنتهي قريبا.'), '#/docs', 'الوثائق'],
    [noIban || noId ? 'bad' : 'ok', 'بيانات الرواتب الأساسية', noIban + noId || '✓', noIban || noId ? `${noIban} ${tr('بلا آيبان')} · ${noId} ${tr('بلا رقم هوية')} · ${tr('لازمة لملف حماية الأجور')}` : tr('لكل موظف رقم هوية وآيبان.'), '#/employees', 'الموظفون'],
    th.low == null ? ['info', 'نطاقات', '—', tr('أدخل نسب النطاقات من منصة قوى لمعرفة النطاق المتوقع.'), '#/nitaqat', 'نطاقات والتوطين']
      : [bc === 'ok' ? 'ok' : bc === 'info' ? 'warn' : 'bad', 'نطاقات', r2(pct) + '%', `${tr('النطاق المتوقع')}: ${tr(bt)} (${tr('تقدير داخلي، والتصنيف الرسمي في قوى')})`, '#/nitaqat', 'نطاقات والتوطين'],
    [coN ? 'warn' : 'ok', 'مستندات المنشأة والسيارات', coN || '✓', coN ? tr('سجل تجاري أو رخصة أو استمارة أو تأمين ينتهي خلال 30 يوما.') : tr('لا مستندات للمنشأة أو سيارات تنتهي قريبا.'), '#/companydocs', 'المستندات'],
    [ins.length ? 'warn' : 'ok', 'التأمين الطبي', ins.length || '✓', ins.length ? tr('موظفون بلا تأمين طبي أو وثيقة تقترب من نهايتها.') : tr('كل الموظفين مغطّون بالتأمين الطبي.'), '#/insurance', 'التأمين الطبي']];
  // 0305: what the page left out
  const M = k => n0(mx[k]), late = mx.visa_late || [], lic = M('license') + M('license_missing'), eosN = M('dues_late') + M('dues_soon');
  cards.push([M('qiwa') ? 'warn' : 'ok', 'توثيق العقود في قوى', M('qiwa') || '✓', M('qiwa') ? tr('موظفون لم يُسجّل توثيق عقودهم في منصة قوى. وثّقها هناك ثم سجّل التاريخ في ملف الموظف.') : tr('كل العقود مسجل توثيقها.'), '#/docs', 'الوثائق'],
    [late.length ? 'bad' : 'ok', 'التأخر عن العودة من السفر', late.length || '✓', late.length ? late.slice(0, 4).map(v => v.name + ' (' + v.days + ' ' + tr('يوم') + ')').join('، ') + (late.length > 4 ? ' …' : '') : tr('لا أحد تجاوز موعد العودة أو انتهاء تأشيرة الخروج والعودة.'), '#/travel', 'السفر'],
    [lic ? 'warn' : 'ok', 'الرخص المهنية', lic || '✓', lic ? `${M('license')} ${tr('منتهية أو تنتهي خلال 30 يوما')} · ${M('license_missing')} ${tr('وظيفته تتطلب رخصة ولم تُسجّل')}` : tr('الرخص المهنية المسجلة سارية.'), '#/licenses', 'الرخص المهنية'],
    [M('probation_open') ? 'bad' : 'ok', 'تجارب انتهت بلا قرار', M('probation_open') || '✓', M('probation_open') ? tr('انتهت فترة تجربتهم ولم يُسجّل قرار التثبيت أو الإنهاء.') : tr('لكل تجربة منتهية قرار مسجل.'), '#/probation', 'تقييم فترة التجربة'],
    [M('injury_gosi') || M('safety_open') ? 'bad' : 'ok', 'السلامة المهنية', M('injury_gosi') + M('safety_open') || '✓', M('injury_gosi') || M('safety_open') ? `${M('injury_gosi')} ${tr('إصابة لم يُسجّل إبلاغ التأمينات عنها')} · ${M('safety_open')} ${tr('إجراء تصحيحي متأخر')}` : tr('لا إصابات بلا إبلاغ ولا إجراءات متأخرة.'), '#/safety', 'السلامة المهنية'],
    [M('dues_late') ? 'bad' : eosN ? 'warn' : 'ok', 'مستحقات نهاية الخدمة (م88)', eosN || '✓', eosN ? `${M('dues_late')} ${tr('تجاوز موعد الصرف')} · ${M('dues_soon')} ${tr('خلال أسبوع')}` : tr('لا مستحقات متأخرة لمن انتهت خدمتهم.'), '#/dues', 'مستحقات نهاية الخدمة'],
    [M('gosi_unknown') ? 'warn' : 'ok', 'نظام التأمينات لكل سعودي', M('gosi_unknown') || '✓', M('gosi_unknown') ? tr('سعوديون باشروا بعد 3 يوليو 2024 ولم يُحدد نظامهم: من كان مسجلا قبلها عند صاحب عمل آخر يبقى على النظام السابق، فنسبته تختلف.') : tr('النظام محدد لكل من باشر بعد 3 يوليو 2024.'), '#/employees', 'الموظفون'],
    [mx.work_reg ? 'ok' : 'warn', 'لائحة تنظيم العمل (م13)', mx.work_reg ? '✓' : '—', tr(mx.work_reg ? 'اللائحة مسجلة وتستند إليها الجزاءات.' : 'سجّل لائحة منشأتك ورقم اعتمادها، وتابع إقرار الموظفين بها.'), '#/workreg', 'لائحة تنظيم العمل']);
  if (abs) cards.push([abs.over ? 'bad' : abs.warn ? 'warn' : 'ok', 'عداد الغياب (م80)', abs.over + abs.warn || '✓', abs.over + abs.warn ? `${abs.over} ${tr('تجاوز الحد')} · ${abs.warn} ${tr('يلزمه إنذار كتابي')}` : tr('لا أحد بلغ حد الإنذار بالغياب.'), '#/absence', 'عداد الغياب (م80)']);
  if (M('wages_late')) cards.push(['bad', 'موعد صرف الأجور (م90)', M('wages_late'), tr('مضى موعد الصرف ولم يُسجّل صرف المسير.'), '#/payroll', 'مسير الرواتب']);
  if (M('griev_late')) cards.push(['bad', 'تظلمات تجاوزت 15 يوما (م72)', M('griev_late'), tr('إذا لم يُبت في التظلم خلال 15 يوما حق للعامل الاعتراض أمام المحاكم العمالية.'), '#/penalties', 'المخالفات والجزاءات']);
  if (M('defer_consent')) cards.push(['warn', 'تأجيل إجازات بلا موافقة كتابية (م110)', M('defer_consent'), tr('التأجيل أكثر من 90 يوما لا يُحتسب حتى يوافق العامل كتابة.'), '#/leaveplan?t=carry', 'خطة الإجازات والترحيل']);
  if (sdx) { const near = sdx.mine.filter(r => r.days <= 90), n1 = near[0];   // 0387: the statutory dates ahead that concern the company
    cards.push([!n1 ? 'info' : n1.days <= 7 ? 'bad' : 'warn', 'مواعيد نظامية قادمة', sdx.mine.length || '—', n1 ? `${tr('أقربها')} ${n1.on}: ${sdName(n1)}` : sdx.mine.length ? tr('لا موعد منها خلال 90 يوما.') : tr('لا موعد قريبا يخص منشأتك حسب بيانات موظفيك.'), '#/compliance?t=dates', 'التفاصيل']); }
  const okN = cards.filter(c => c[0] === 'ok').length, scored = cards.filter(c => c[0] !== 'info').length, score = scored ? Math.round(okN / scored * 100) : 100;
  const CL = { ok: ['ok', 'سليم'], warn: ['wait', 'يحتاج متابعة'], bad: ['bad', 'عاجل'], info: ['info', 'معلومة'] };
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('الامتثال'))}</h1><div class="muted">${esc(tr('ما يلزم منشأتك نظاما في مكان واحد، من بيانات وعد نفسها. اضغط على أي بطاقة لمعالجتها.'))}</div></div></div>
    <div class="grid" style="margin-bottom:14px"><div class="card kpi"><div class="muted small">${esc(tr('نسبة الامتثال'))}</div><div class="v num ${score >= 80 ? '' : 'bad'}">${score}%</div></div>
      <div class="card kpi"><div class="muted small">${esc(tr('عاجل'))}</div><div class="v num ${cards.some(c => c[0] === 'bad') ? 'bad' : ''}">${cards.filter(c => c[0] === 'bad').length}</div></div>
      <div class="card kpi"><div class="muted small">${esc(tr('يحتاج متابعة'))}</div><div class="v num">${cards.filter(c => c[0] === 'warn').length}</div></div>
      <div class="card kpi"><div class="muted small">${esc(tr('الموظفون على رأس العمل'))}</div><div class="v num">${act.length}</div></div></div>
    <div class="cmpl">${cards.sort((a, b) => ['bad', 'warn', 'info', 'ok'].indexOf(a[0]) - ['bad', 'warn', 'info', 'ok'].indexOf(b[0])).map(([s, t, n, x, h, bn]) =>
      `<a class="card cmc ${s}" href="${h}"><div class="row" style="justify-content:space-between;gap:8px"><b>${esc(tr(t))}</b><span class="badge ${CL[s][0]}">${esc(tr(CL[s][1]))}</span></div>
        <div class="v num">${esc(String(n))}</div><div class="small">${esc(x)}</div><div class="small cml">${esc(tr(bn))} ←</div></a>`).join('')}</div>
    <div class="card" id="sdates" style="scroll-margin-top:80px;margin-bottom:12px" ${sdx ? '' : 'hidden'}></div>
    <p class="muted small">${esc(tr('وعد لا يتصل بمنصات مدد أو التأمينات أو قوى أو مقيم؛ يجهّز لك البيانات والملفات وأنت ترفعها.'))}</p>`;
  if (sdx) sdCard($('#sdates', page), q, sdx);
};
