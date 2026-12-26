/* ===== forecasts and predictions (0167): «التحليلات التنبؤية», one page with a tab per department.
   Every figure is a statistical estimate from the company's own data, computed in the database; nothing leaves Waad. ===== */
const prMod = m => !S.sub || (S.sub.modules || []).includes(m);
const PR_TABS = [['finance', 'المالية', () => prMod('finance') && can('reports')], ['hr', 'الموارد البشرية', () => prMod('hr') && has('owner', 'admin', 'hr')], ['sales', 'المبيعات والعملاء', () => prMod('sales') && can('sales')],
  ['stock', 'المخزون والمشتريات', () => prMod('stock') && (can('stock') || can('purch'))], ['projects', 'المشاريع والعمليات', () => (prMod('proj') || prMod('stock')) && (can('proj') || has('owner', 'admin'))]];
const PR_F = { resign: 'قدّم استقالة', no_raise: 'بدون زيادة منذ سنتين', low_review: 'تقييم أداء منخفض', absence: 'غياب أعلى من المعتاد', new: 'خدمة أقل من سنة', high_potential: 'إمكانات عالية (مطلوب في السوق)',
  late30: 'يتأخر أكثر من 30 يوما', overdue: 'عليه مبالغ متأخرة', buying_less: 'قلّت مشترياته للنصف' };
const prScore = (n, hi = 60, mid = 30) => `<span class="badge ${n >= hi ? 'bad' : n >= mid ? 'wait' : 'ok'}"><span class="num">${n}</span></span>`;
const prCard = (t, v, s) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v">${v}</div>${s ? `<div class="small muted">${s}</div>` : ''}</div>`;
const prSec = (t, note, body) => `<div class="card"><h2>${esc(tr(t))}</h2>${note ? `<p class="small muted" style="margin-top:-4px">${esc(tr(note))}</p>` : ''}${body}</div>`;
const prBars = (vals, labels, colorOf) => { const mx = Math.max(1, ...vals.map(v => Math.abs(v)));
  return `<div style="display:grid;grid-template-columns:repeat(${vals.length},minmax(0,1fr));gap:3px;align-items:end;height:120px">${vals.map((v, i) => `<div title="${esc(labels[i])}: ${esc(moneyN(v))}" style="height:${Math.max(2, Math.round(Math.abs(v) / mx * 116))}px;background:${colorOf(v, i)};border-radius:4px 4px 0 0"></div>`).join('')}</div>
    <div style="display:grid;grid-template-columns:repeat(${vals.length},minmax(0,1fr));gap:3px" class="small muted num">${labels.map(l => `<div class="barlbl">${esc(l)}</div>`).join('')}</div>`; };
// «ماذا نفعل؟» (0175, prescriptive): each recommendation says what to do, the figure behind it and where to do it
const prDo = (items, note) => `<div class="card prdo"><h2>💡 ${esc(tr('ماذا نفعل؟'))}</h2><p class="small muted" style="margin-top:-4px">${esc(tr(note || 'توصيات من التوقعات أدناه، مرتبة بالأهم. هي اقتراحات لمساعدتك على القرار، والقرار لك.'))}</p>
  ${items.length ? `<ol class="prdol">${items.map(i => `<li${i.lvl ? ` class="${i.lvl}"` : ''}>${i.html}${i.go ? ` <a class="small" href="${esc(i.go)}">${esc(tr(i.goLabel || 'افتح'))}</a>` : ''}</li>`).join('')}</ol>` : `<p class="muted">${esc(tr('لا توجد إجراءات مطلوبة الآن.'))}</p>`}</div>`;
const prB = x => `<b data-nt>${esc(x)}</b>`;
VIEWS['#/predict'] = async (page, arg) => {
  const tabs = PR_TABS.filter(t => t[2]()); if (!tabs.length) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const tab = tabs.some(t => t[0] === arg) ? arg : tabs[0][0];
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('التحليلات التنبؤية'))}</h1><div class="muted">${esc(tr('تقديرات إحصائية من بيانات منشأتك فقط، تُحسب داخل النظام ولا تخرج منه. هي للتخطيط والتنبيه المبكر، وليست أرقاما مضمونة.'))}</div></div></div>
    <div class="tabs">${tabs.map(([k, t]) => `<a class="tab ${k === tab ? 'on' : ''}" href="#/predict/${k}">${esc(tr(t))}</a>`).join('')}</div><div id="prb"><div class="muted">${esc(tr('جاري الحساب…'))}</div></div>`;
  const box = $('#prb', page);
  try { await ({ finance: prFinance, hr: prHR, sales: prSales, stock: prStock, projects: prProjects })[tab](box); } catch (e) { box.innerHTML = `<div class="err">${esc(e.message)}</div>`; }
  $$('table', box).forEach(t => t.closest('.card') && t.closest('.card').querySelector('h2') && !t.closest('.card').querySelector('[data-px]') && t.closest('.card').querySelector('h2').insertAdjacentHTML('beforeend', ` <button class="btn sm" data-px>${esc(tr('Excel'))}</button>`));
  $$('[data-px]', box).forEach(b => b.onclick = () => tablesXlsx(b.closest('.card'), b.closest('h2').firstChild.textContent.trim()));
};

async function prFinance(box) {
  const [cf, cu, ye, ol, pb] = await Promise.all([db.rpc('pr_cashflow', { p_company: S.cid, p_weeks: 13 }), db.rpc('pr_customers_pay', { p_company: S.cid }), db.rpc('pr_year_end', { p_company: S.cid }), db.rpc('pr_expense_outliers', { p_company: S.cid, p_days: 30 }),
    db.rpc('pr_profit_base', { p_company: S.cid })]);
  const [risk, acc] = await Promise.all([db.rpc('pr_cash_risk', { p_company: S.cid }), db.rpc('pr_accuracy', { p_company: S.cid })]);
  const low = cf.first_low_week, wk = cf.weeks, pbase = WI.profitBase(pb), plan = WI.cashPlan(cf);
  const mc = WI.monteCarlo(cf, risk, { runs: 1000, seed: 1 });   // seeded: the same data always shows the same range
  const todo = [];
  if (plan) {
    todo.push({ lvl: 'bad', html: `${esc(tr('السيولة: الرصيد المتوقع ينزل عن مستوى الرواتب في الأسبوع'))} <b class="num">${plan.week}</b> (${fdate(plan.date)})، ${esc(tr('والمبلغ اللازم لتغطيته'))} <b>${money(plan.need)}</b>. ${esc(tr('خطة لسده بالترتيب:'))}
      <ul class="small">${plan.steps.map(x => x.kind === 'collect' ? `<li>${esc(tr('حصّل من العميل'))} ${prB(x.name)} ${esc(tr('الفاتورة'))} <span class="num">${esc(x.no)}</span>: ${money(x.amount)} (${esc(tr('موعدها المتوقع'))} ${fdate(x.when)})${x.risk >= 60 ? ` <span class="badge bad">${esc(tr('خطر تعثر'))}</span>` : ''}</li>`
        : x.kind === 'defer' ? `<li>${esc(tr('اطلب من المورد'))} ${prB(x.name)} ${esc(tr('تأجيل الفاتورة'))} <span class="num">${esc(x.no)}</span>: ${money(x.amount)} (${esc(tr('تستحق'))} ${fdate(x.when)}) ${esc(tr('إلى ما بعد فترة النقص'))}</li>`
        : `<li>${esc(tr('ما يبقى بعد ذلك'))} ${money(x.amount)}: ${esc(tr('رتّب تمويلا قصير الأجل أو أدخل سيولة قبل'))} ${fdate(x.when)}</li>`).join('')}</ul>
      <div class="small muted">${esc(tr('بعد هذه الخطوات يصبح أقل رصيد متوقع'))} ${money(plan.after)} (${esc(tr('مستوى الرواتب'))} ${money(cf.payroll)})${plan.funding > 0 ? '، ' + esc(tr('ومجموع التمويل المطلوب')) + ' ' + money(plan.funding) : ''}.</div>`, go: '#/dunning', goLabel: 'تحصيل المتأخرات' });
  }
  if (!plan && mc && mc.any_low >= 30) todo.push({ lvl: 'wait', html: `${esc(tr('التوقع لا يُظهر نقصا، لكن مع تفاوت مواعيد سداد العملاء والمصروفات ينزل الرصيد عن مستوى الرواتب في'))} <b class="num">${mc.any_low}%</b> ${esc(tr('من السيناريوهات. احتفظ بهامش أو تابع التحصيل مبكرا.'))}` });
  WI.creditWatch(cu).forEach(c => todo.push({ lvl: 'wait', html: `${esc(tr('العميل'))} ${prB(c.name)}: ${esc(tr('مؤشر خطر التعثر'))} <b class="num">${c.risk}</b>${c.overdue > 0 ? '، ' + esc(tr('وعليه متأخر')) + ' ' + money(c.overdue) : ''}. ${esc(tr('اطلب دفعة مقدمة أو أوقف البيع الآجل له حتى يسدد.'))}`, go: '#/dunning', goLabel: 'تحصيل المتأخرات' }));
  if (pbase && pbase.profit < 0) todo.push({ lvl: 'bad', html: `${esc(tr('متوسط الشهر في آخر'))} <b class="num">${pbase.months}</b> ${esc(tr('شهرا خسارة'))} <b>${money(-pbase.profit)}</b>. ${pbase.breakeven != null ? esc(tr('نقطة التعادل مبيعات شهرية')) + ' <b>' + money(pbase.breakeven) + '</b> ' + esc(tr('مقابل')) + ' ' + money(pbase.R) + '. ' + esc(tr('جرّب أثر السعر والتكاليف في «الهدف ونقطة التعادل» أدناه.')) : esc(tr('تكلفة البضاعة أعلى من سعر بيعها: راجع الأسعار قبل زيادة المبيعات.'))}` });
  if (+ye.vat.expected > 0) todo.push({ html: `${esc(tr('جهّز ضريبة القيمة المضافة المتوقعة لهذا الربع'))} ${money(ye.vat.expected)} ${esc(tr('قبل'))} ${fdate(ye.vat.due_by)}.`, go: '#/reports?r=vat', goLabel: 'إقرار ضريبة القيمة المضافة' });
  box.innerHTML = `${prDo(todo)}${low ? `<div class="note bad">⚠️ ${esc(tr('السيولة: الرصيد المتوقع يقل عن الرواتب في الأسبوع'))} <b class="num">${low}</b> (${fdate(wk[low - 1].week)})</div>` : ''}
    <div class="grid">${prCard('الرصيد الحالي (الصندوق والبنوك)', money(cf.opening))}${prCard('الرصيد المتوقع بعد 13 أسبوعا', money(wk[wk.length - 1].balance))}${prCard('صافي الربح المتوقع لنهاية السنة', money(ye.year_end), esc(tr('الفعلي حتى اليوم')) + ' ' + money(ye.ytd))}
      ${prCard('ضريبة القيمة المضافة المتوقعة للربع', money(ye.vat.expected), esc(tr('حتى الآن')) + ' ' + money(ye.vat.so_far) + ' · ' + esc(tr('تُسدد قبل')) + ' ' + fdate(ye.vat.due_by))}</div>
    ${prSec('التدفق النقدي المتوقع (13 أسبوعا)', 'الداخل: فواتير العملاء المفتوحة في موعد سدادهم المعتاد والفواتير المتكررة. الخارج: فواتير الموردين في استحقاقها، الرواتب، أقساط القروض، الضريبة، ومتوسط المصروفات الأخرى آخر 90 يوما.',
      prBars(wk.map(w => w.balance), wk.map(w => w.week.slice(5)), v => v < cf.payroll ? 'var(--bad,#c62828)' : 'var(--brand-blue,#217FE1)')
      + tbl([{ t: 'الأسبوع', h: w => fdate(w.week) }, { t: 'داخل', r: 1, h: w => money(w.in) }, { t: 'خارج', r: 1, h: w => money(w.out) }, { t: 'الرصيد', r: 1, h: w => `<b class="${w.low ? 'bad' : ''}">${money(w.balance)}</b>` }], wk, {}))}
    ${prSec('موعد تحصيل العملاء ومخاطر التعثر', 'من تاريخ سداد كل عميل: كم يوما يتأخر عادة بعد الاستحقاق، ومتى يُتوقع سداد فواتيره المفتوحة، ومؤشر خطر من 0 إلى 100.',
      tbl([{ t: 'العميل', h: c => `<span data-nt>${esc(c.name)}</span>` }, { t: 'يتأخر عادة', r: 1, h: c => `<span class="num">${+c.avg_late}</span> ${esc(tr('يوما'))}` }, { t: 'المفتوح', r: 1, h: c => money(c.open_amount) },
        { t: 'السداد المتوقع', h: c => c.expected.slice(0, 3).map(x => `<span class="small num">${esc(x.no)}: ${fdate(x.expected)}</span>`).join('<br>') }, { t: 'الخطر', h: c => prScore(c.risk) },
        { t: 'الأسباب', h: c => `<span class="small">${c.reasons.map(r => esc(tr(PR_F[r] || r))).join('، ')}</span>` }], cu.slice(0, 50), { empty: 'لا توجد فواتير عملاء كافية' }))}
    ${prSec('مصروفات غير معتادة (آخر 30 يوما)', 'قيد مصروف أعلى بكثير من المعتاد لنفس الحساب (أكبر من المتوسط بثلاثة انحرافات معيارية وضعفه على الأقل).',
      tbl([{ t: 'التاريخ', h: x => fdate(x.date) }, { t: 'الحساب', h: x => `<span class="num">${esc(x.account_code)}</span> ${esc(x.account)}` }, { t: 'المبلغ', r: 1, h: x => `<b>${money(x.amount)}</b>` },
        { t: 'المعتاد', r: 1, h: x => money(x.usual) }, { t: 'أضعاف', r: 1, h: x => `<span class="num bad">×${+x.times}</span>` }, { t: 'البيان', h: x => `<span class="small" data-nt>${esc(x.memo || '')}</span>` }], ol, { empty: 'لا توجد مصروفات غير معتادة' }))}
    ${mc ? prSec('نطاق السيولة المتوقع (محاكاة 1,000 سيناريو)', 'في كل سيناريو يسدد كل عميل فواتيره المفتوحة بتأخير مأخوذ من تاريخ سداده الفعلي (أو من تأخر كل العملاء إن لم يكن له تاريخ)، وتؤخذ المصروفات الأخرى من أسابيع فعلية من آخر 90 يوما، وتبقى الرواتب وفواتير الموردين والأقساط والضريبة كما هي. المتشائم: 10% من السيناريوهات أقل منه، والمتفائل: 10% أعلى منه.',
      `<div class="grid">${prCard('احتمال أن ينزل الرصيد عن الرواتب خلال 13 أسبوعا', `<span class="num ${mc.any_low >= 50 ? 'bad' : mc.any_low >= 20 ? 'wait' : 'ok'}">${mc.any_low}%</span>`, esc(tr('مستوى الرواتب')) + ' ' + money(mc.payroll))}
        ${prCard('الرصيد بعد 13 أسبوعا: المتوقع', money(mc.weeks[mc.weeks.length - 1].p50), esc(tr('بين')) + ' ' + money(mc.weeks[mc.weeks.length - 1].p10) + ' ' + esc(tr('و')) + ' ' + money(mc.weeks[mc.weeks.length - 1].p90))}
        ${prCard('أقل رصيد في السيناريو المتشائم', money(Math.min(...mc.weeks.map(w => w.p10))))}</div>
      ${tbl([{ t: 'الأسبوع', h: w => fdate(w.week) }, { t: 'متشائم', r: 1, h: w => `<span class="${w.p10 < mc.payroll ? 'bad' : ''}">${money(w.p10)}</span>` }, { t: 'متوقع', r: 1, h: w => `<b>${money(w.p50)}</b>` },
        { t: 'متفائل', r: 1, h: w => money(w.p90) }, { t: 'احتمال النقص', r: 1, h: w => `<span class="num ${w.low >= 50 ? 'bad' : w.low >= 20 ? 'wait' : ''}">${w.low}%</span>` }], mc.weeks, {})}`) : ''}
    ${prSec('دقة التوقعات', 'نفس طريقة التوقع مطبقة على الماضي: لكل شهر من آخر 6 أشهر، ما كانت ستتوقعه من الـ12 شهرا التي قبله، مقابل ما حدث فعلا. ولمواعيد التحصيل: الموعد المتوقع لكل فاتورة سُددت في آخر 180 يوما من تأخر العميل قبلها، مقابل يوم السداد الفعلي.', prAccuracy(acc))}
    ${prSec('ماذا لو؟ (السيولة)', 'غيّر افتراضا وشاهد أثره على رصيد الـ13 أسبوعا. لا يُحفظ شيء ولا يتغير أي رقم في الحسابات.', `<div class="row prwi" style="gap:8px;flex-wrap:wrap">
        ${field('تأخر العملاء (أسابيع)', `<select id="wcd">${[0, 1, 2, 3, 4, 6, 8].map(v => opt(v, v)).join('')}</select>`)}
        ${field('نسبة ما يُحصَّل من العملاء %', '<input id="wcp" type="number" min="0" max="100" value="100" inputmode="numeric">')}
        ${field('تأجيل دفع الموردين (أسابيع)', `<select id="wbd">${[0, 1, 2, 3, 4].map(v => opt(v, v)).join('')}</select>`)}
        ${field('تغير الرواتب %', '<input id="wpp" type="number" value="0" inputmode="decimal">')}
        ${field('تغير المصروفات الأخرى %', '<input id="wop" type="number" value="0" inputmode="decimal">')}
        ${field('مبلغ لمرة واحدة (+ داخل، − خارج)', '<input id="wex" type="number" value="0" inputmode="decimal">')}
        ${field('في الأسبوع', `<select id="wew">${wk.map((w, i) => opt(i + 1, (i + 1) + ' · ' + fdate(w.week))).join('')}</select>`)}
        <div style="align-self:end"><button type="button" class="btn" id="wre">${esc(tr('إعادة'))}</button></div></div><div id="wout"></div>`)}
    ${prSec('الهدف ونقطة التعادل', 'من متوسط الأشهر التي فيها نشاط في آخر 12 شهرا: المبيعات، وتكلفة البضاعة المباعة (تتغير مع الكمية)، وباقي المصروفات (تُعامل ثابتة). أرقام شهرية.',
      pbase ? `<div class="grid">${prCard('المبيعات الشهرية', money(pbase.R))}${prCard('هامش المساهمة', pbase.cm == null ? '—' : `<span class="num">${pbase.cm}%</span>`, esc(tr('من كل 100 ريال مبيعات بعد تكلفة البضاعة')))}
          ${prCard('الربح الشهري', `<span class="${pbase.profit < 0 ? 'bad' : ''}">${money(pbase.profit)}</span>`)}${prCard('نقطة التعادل (مبيعات شهرية)', pbase.breakeven == null ? '—' : money(pbase.breakeven), pbase.safety == null ? '' : esc(tr('هامش الأمان')) + ` <span class="num">${pbase.safety}%</span>`)}</div>
        <div class="row" style="gap:8px;flex-wrap:wrap">${field('الربح الشهري المستهدف', `<input id="gtp" type="number" inputmode="decimal" value="${Math.max(0, Math.round(pbase.profit * 1.2))}">`)}<div id="gout" style="align-self:end"></div></div>
        <h3 style="margin-top:14px">${esc(tr('ماذا لو تغيّر:'))}</h3>
        <div class="row" style="gap:8px;flex-wrap:wrap">${field('سعر البيع %', '<input id="gpp" type="number" value="0" inputmode="decimal">')}${field('الكمية المباعة %', '<input id="gvp" type="number" value="0" inputmode="decimal">')}
          ${field('تكلفة البضاعة للوحدة %', '<input id="gcp" type="number" value="0" inputmode="decimal">')}${field('المصروفات الأخرى %', '<input id="gop" type="number" value="0" inputmode="decimal">')}</div><div id="gif"></div>
        <h3 style="margin-top:14px">${esc(tr('أكثر ما يحرك ربحك (أثر تغيّر 1%)'))}</h3>
        <ol>${WI.sensitivity(pbase).map(x => `<li>${esc(tr({ price: 'سعر البيع', volume: 'الكمية المباعة', cogs: 'تكلفة البضاعة', opex: 'المصروفات الأخرى' }[x.k]))}: ${x.per1 >= 0 ? '+' : '−'}${money(Math.abs(x.per1))} ${esc(tr('في الربح الشهري لكل 1% زيادة'))}</li>`).join('')}</ol>`
      : `<p class="muted">${esc(tr('لا توجد قيود مبيعات ومصروفات في آخر 12 شهرا.'))}</p>`)}`;
  // ---- «what if» on cash: recomputed on every change, nothing saved ----
  const base = WI.cash(cf), wiDraw = () => {
    const o = { collectDelay: +$('#wcd', box).value, collectPct: n0($('#wcp', box).value === '' ? 100 : $('#wcp', box).value), billDelay: +$('#wbd', box).value,
      payrollPct: n0($('#wpp', box).value), otherPct: n0($('#wop', box).value), extra: n0($('#wex', box).value) ? [{ week: +$('#wew', box).value, amount: n0($('#wex', box).value) }] : [] };
    const r = WI.cash(cf, o), cmp = (a, b2) => a === b2 ? '' : ` <span class="small ${a > b2 ? 'ok' : 'bad'}">(${a > b2 ? '+' : '−'}${moneyN(Math.abs(a - b2))})</span>`;
    $('#wout', box).innerHTML = `<div class="grid">${prCard('أقل رصيد', money(r.min_balance) + cmp(r.min_balance, base.min_balance), esc(tr('في الأسبوع')) + ` <span class="num">${r.min_week}</span>`)}
        ${prCard('الرصيد بعد 13 أسبوعا', money(r.end) + cmp(r.end, base.end))}${prCard('أول أسبوع ينقص فيه عن الرواتب', r.first_low_week ? `<span class="num bad">${r.first_low_week}</span> · ${fdate(r.weeks[r.first_low_week - 1].week)}` : `<span class="ok">${esc(tr('لا يوجد'))}</span>`, esc(tr('مستوى الرواتب')) + ' ' + money(r.payroll))}</div>
      ${prBars(r.weeks.map(w => w.balance), r.weeks.map(w => w.week.slice(5)), v => v < r.payroll ? 'var(--bad,#c62828)' : 'var(--brand-blue,#217FE1)')}
      ${r.beyond.collections > 0 || r.beyond.lost > 0 || r.beyond.bills > 0 ? `<p class="small muted">${[r.beyond.collections > 0 ? esc(tr('تحصيل ينتقل لما بعد الـ13 أسبوعا:')) + ' ' + money(r.beyond.collections) : '', r.beyond.lost > 0 ? esc(tr('تحصيل لا يصل في هذا الافتراض:')) + ' ' + money(r.beyond.lost) : '', r.beyond.bills > 0 ? esc(tr('دفعات موردين تنتقل لما بعد الـ13 أسبوعا:')) + ' ' + money(r.beyond.bills) : ''].filter(Boolean).join(' · ')}</p>` : ''}`;
  };
  $$('.prwi input, .prwi select', box).forEach(x => x.oninput = wiDraw);
  $('#wre', box).onclick = () => { $('#wcd', box).value = 0; $('#wcp', box).value = 100; $('#wbd', box).value = 0; $('#wpp', box).value = 0; $('#wop', box).value = 0; $('#wex', box).value = 0; wiDraw(); };
  wiDraw();
  // ---- target profit and «what if» on price, volume and costs ----
  if (pbase) {
    const gDraw = () => { const t = n0($('#gtp', box).value), need = WI.targetSales(pbase, t);
      $('#gout', box).innerHTML = need == null ? `<span class="bad">${esc(tr('لا يمكن الوصول لربح بزيادة المبيعات وحدها: تكلفة البضاعة تساوي سعر بيعها أو تزيد.'))}</span>`
        : `${esc(tr('يحتاج مبيعات شهرية'))} <b>${money(need)}</b>${pbase.R > 0 ? ` (${need >= pbase.R ? '+' : '−'}<span class="num">${Math.abs(Math.round((need / pbase.R - 1) * 1000) / 10)}%</span> ${esc(tr('عن المتوسط الحالي'))})` : ''}`;
      const r = WI.profitIf(pbase, { pricePct: n0($('#gpp', box).value), volumePct: n0($('#gvp', box).value), cogsPct: n0($('#gcp', box).value), opexPct: n0($('#gop', box).value) });
      $('#gif', box).innerHTML = `<p>${esc(tr('الربح الشهري يصبح'))} <b class="${r.profit < 0 ? 'bad' : ''}">${money(r.profit)}</b>${r.change ? ` <span class="small ${r.change > 0 ? 'ok' : 'bad'}">(${r.change > 0 ? '+' : '−'}${moneyN(Math.abs(r.change))})</span>` : ''} · ${esc(tr('المبيعات'))} ${money(r.R)} · ${esc(tr('تكلفة البضاعة'))} ${money(r.C)} · ${esc(tr('المصروفات الأخرى'))} ${money(r.F)}</p>`; };
    ['#gtp', '#gpp', '#gvp', '#gcp', '#gop'].forEach(i => $(i, box).oninput = gDraw); gDraw();
  }
}

// «دقة التوقعات» (0176): the backtest in figures a manager can judge — how close, and whether the method runs high or low
function prAccuracy(acc) {
  const M = i => (acc.months || [])[i - 1] || '', sa = WI.accuracy(acc.sales), pa = WI.accuracy(acc.profit), ca = WI.dateAccuracy(acc.collections);
  const rows = (list, title) => list && list.length ? `<h3 style="margin-top:12px">${esc(tr(title))}</h3>` + tbl([{ t: 'الشهر', h: x => `<span class="num">${esc(M(x.i))}</span>` }, { t: 'المتوقع وقتها', r: 1, h: x => money(x.predicted) },
    { t: 'الفعلي', r: 1, h: x => money(x.actual) }, { t: 'الفرق', r: 1, h: x => `<span class="${Math.abs(n0(x.predicted) - n0(x.actual)) > Math.abs(n0(x.actual)) * 0.2 ? 'wait' : ''}">${money(n0(x.predicted) - n0(x.actual))}</span>` }], list, {}) : '';
  const card = (t, a, unit) => a ? prCard(t, a.accuracy == null ? '—' : `<span class="num ${a.accuracy >= 80 ? 'ok' : a.accuracy >= 60 ? 'wait' : 'bad'}">${a.accuracy}%</span>`,
    esc(tr('متوسط الخطأ')) + ' ' + money(a.mae) + ' · ' + esc(tr(a.bias > 0 ? 'يميل للأعلى' : a.bias < 0 ? 'يميل للأقل' : 'بلا ميل')) + ' · ' + `<span class="num">${a.n}</span> ${esc(tr(unit))}`) : prCard(t, '—', esc(tr('يلزم 4 أشهر من القيود على الأقل')));
  return `<div class="grid">${card('دقة توقع المبيعات الشهرية', sa, 'أشهر')}${card('دقة توقع الربح الشهري', pa, 'أشهر')}
    ${ca ? prCard('دقة مواعيد التحصيل', `<span class="num">${ca.within7}%</span>`, esc(tr('من الفواتير سُددت خلال أسبوع من موعدها المتوقع')) + ' · ' + esc(tr('نصفها بفارق أقل من')) + ` <span class="num">${ca.median}</span> ` + esc(tr('يوما')) + ' · ' + `<span class="num">${ca.n}</span> ${esc(tr('فاتورة'))}`)
      : prCard('دقة مواعيد التحصيل', '—', esc(tr('لا توجد فواتير سُددت في آخر 180 يوما')))}</div>
    ${[sa, pa].some(a => a && a.accuracy != null && a.accuracy < 60) ? `<div class="note">${esc(tr('الدقة منخفضة: نشاطك يتقلب من شهر لآخر، فاعتمد على نطاق السيولة أعلاه (المتشائم والمتفائل) أكثر من الرقم الواحد، وراجع التوقع كل شهر.'))}</div>` : ''}
    ${rows(acc.sales, 'المبيعات الشهرية')}${rows(acc.profit, 'الربح الشهري')}`;
}

async function prHR(box) {
  const [at, pn, ab, ot, lb, hi, pm, em] = await Promise.all([db.rpc('pr_attrition', { p_company: S.cid }), db.rpc('pr_payroll_next', { p_company: S.cid }), db.rpc('pr_absence', { p_company: S.cid }), db.rpc('pr_overtime', { p_company: S.cid }).catch(() => []),
    db.rpc('pr_leave_build', { p_company: S.cid }), db.rpc('pr_hiring', { p_company: S.cid }), db.rpc('pr_promotion', { p_company: S.cid }), employeesMap(true)]);
  const xo = await db.rpc('expat_overview', { p_company: S.cid }).catch(() => null);   // renewals of iqamas and work permits (0169)
  // Nitaqat if the high-risk people leave (same weights as «نطاقات والتوطين»)
  const td = today(), act = Object.values(em).filter(e => !e.end_date || e.end_date >= td), risky = new Set(at.filter(a => a.score >= 50).map(a => a.employee_id));
  const ending = act.filter(e => e.end_date && e.end_date <= addDays(td, 90)).map(e => e.id); ending.forEach(i => risky.add(i));
  const pct = list => { const T = list.length, W = list.reduce((a, e) => a + nitW(e), 0); return T ? r2(W / T * 100) : 0; }, after = act.filter(e => !risky.has(e.id)), th = (S.company && S.company.nitaqat) || {};
  const hdo = [];
  WI.talks(at).forEach(a => hdo.push({ lvl: a.score >= 70 ? 'bad' : 'wait', html: `${esc(tr('جلسة حوار مع'))} ${prB(a.name)}${a.department ? ` <span class="small muted">(${esc(tr(a.department))})</span>` : ''}: ${esc(tr('مؤشر الترك'))} <b class="num">${a.score}</b> — ${a.factors.map(f => esc(tr(PR_F[f] || f))).join('، ')}. ${esc(tr('للاستماع وفهم وضعه، وليس قرارا بشأنه.'))}` }));
  WI.leavePlan(lb).forEach(x => hdo.push({ html: `${esc(tr('خطط لإجازة'))} ${prB(x.name)}: ${esc(tr('رصيده نهاية السنة'))} <b class="num">${x.year_end}</b> ${esc(tr('يوما إن لم يأخذ إجازة.'))}`, go: '#/requests', goLabel: 'الطلبات' }));
  WI.otPlan(ot).forEach(x => hdo.push({ lvl: 'wait', html: `${esc(tr('العمل الإضافي في'))} ${prB(tr(x.department))} ${esc(tr('يتجه إلى'))} <b class="num">${x.projected}</b> ${esc(tr('ساعة مقابل ميزانية'))} <b class="num">${x.budget}</b>: ${esc(tr('راجع توزيع العمل أو جداول الورديات.'))}`, go: '#/otbudget', goLabel: 'ميزانية العمل الإضافي' }));
  box.innerHTML = `${prDo(hdo, 'توصيات من التوقعات أدناه. مؤشر الترك للحوار مع الموظف فقط، ولا يُبنى عليه قرار بحقه.')}<div class="grid">${prCard('تكلفة الرواتب المتوقعة للسنة القادمة', money(pn.total), esc(tr('الحالية')) + ' ' + money(pn.base) + ' + ' + esc(tr('زيادات معتمدة')) + ' ' + money(pn.raises) + ' + ' + esc(tr('توظيف مخطط')) + ' ' + money(pn.hires))}
      ${prCard('مؤشر ترك مرتفع', `<span class="num">${at.filter(a => a.score >= 50).length}</span>`, esc(tr('من')) + ' ' + at.length)}${prCard('متوسط أيام التوظيف', hi.avg_days == null ? '—' : `<span class="num">${hi.avg_days}</span> ${esc(tr('يوما'))}`)}
      ${xo && xo.total ? prCard('تجديد الإقامات ورخص العمل خلال 12 شهرا', money(xo.renewals.total), `<a href="#/expats">${esc(tr('الموظفون غير السعوديين'))}</a>`) : ''}
      ${prCard('نسبة التوطين لو خرج المتوقع خروجهم', `<span class="num">${pct(after)}%</span>`, esc(tr('الآن')) + ' <span class="num">' + pct(act) + '%</span>' + (th.low != null ? ' · ' + esc(tr(nitBand(pct(after), th)[0])) : ''))}</div>
    ${prSec('من قد يترك العمل', 'مؤشر من إشارات موجودة في النظام (آخر زيادة، التقييم، الغياب، مدة الخدمة، الاستقالة). للحوار مع الموظف، وليس حكما عليه. يراه المالك والموارد البشرية فقط.',
      tbl([{ t: 'الموظف', h: a => `<span data-nt>${esc(a.name)}</span><div class="small muted">${esc(a.department || '')}</div>` }, { t: 'الخدمة (شهر)', r: 1, h: a => `<span class="num">${a.months}</span>` }, { t: 'المؤشر', h: a => prScore(a.score, 50, 25) },
        { t: 'الأسباب', h: a => `<span class="small">${a.factors.map(f => esc(tr(PR_F[f] || f))).join('، ')}</span>` }], at.filter(a => a.score > 0), { empty: 'لا توجد مؤشرات ترك' }))}
    ${prSec('جاهزية الترقية', 'من آخر تقييم أداء، وفجوات الجدارات مع وصفه الوظيفي، ومصفوفة المواهب، والدورات المجتازة، وسنوات الخدمة.',
      tbl([{ t: 'الموظف', h: p => `<span data-nt>${esc(p.name)}</span><div class="small muted">${esc(p.job || '')}</div>` }, { t: 'الجاهزية', h: p => `<span class="badge ${p.score >= 70 ? 'ok' : p.score >= 45 ? 'wait' : ''}"><span class="num">${p.score}</span></span>` },
        { t: 'التقييم', r: 1, h: p => p.review == null ? '—' : `<span class="num">${+p.review}</span>` }, { t: 'فجوات', r: 1, h: p => `<span class="num">${p.gaps}</span>` }, { t: 'المربع', h: p => p.grid && typeof NB !== 'undefined' && NB[p.grid] ? esc(tr(NB[p.grid][0])) : '—' },
        { t: 'دورات', r: 1, h: p => `<span class="num">${p.courses}</span>` }, { t: 'سنوات', r: 1, h: p => `<span class="num">${+p.years}</span>` }], pm.slice(0, 40), {}))}
    ${prSec('الغياب والإجازات المرضية المتوقعة (3 أشهر)', 'أيام الغياب من المسيرات والإجازات المرضية المعتمدة في نفس الأشهر من السنتين الماضيتين.',
      tbl([{ t: 'القسم', h: x => esc(tr(x.department)) }, { t: 'الشهر', h: x => `<span class="num">${x.month}</span>` }, { t: 'السنة الماضية', r: 1, h: x => `<span class="num">${+x.last_year}</span>` }, { t: 'قبل سنتين', r: 1, h: x => `<span class="num">${+x.two_years}</span>` }, { t: 'المتوقع (أيام)', r: 1, h: x => `<b class="num">${+x.expected}</b>` }], ab.filter(x => +x.expected > 0), { empty: 'لا يوجد غياب مسجل كاف' }))}
    ${prSec('العمل الإضافي حتى نهاية الشهر', 'المستخدم حتى اليوم ممتدا بنفس الوتيرة إلى آخر الشهر، مقابل ميزانية كل قسم.',
      tbl([{ t: 'القسم', h: x => esc(tr(x.department)) }, { t: 'الميزانية', r: 1, h: x => `<span class="num">${+x.budget}</span>` }, { t: 'حتى الآن', r: 1, h: x => `<span class="num">${+x.used}</span>` }, { t: 'المتوقع آخر الشهر', r: 1, h: x => `<b class="num ${x.over ? 'bad' : ''}">${+x.projected}</b>` }], ot, { empty: 'لا توجد ميزانية عمل إضافي لهذا الشهر' }))}
    ${prSec('رصيد الإجازات بنهاية السنة', 'الرصيد اليوم والرصيد المتوقع في 31 ديسمبر إذا لم تؤخذ إجازات.',
      tbl([{ t: 'الموظف', h: x => `<span data-nt>${esc(x.name)}</span>` }, { t: 'اليوم', r: 1, h: x => `<span class="num">${+x.balance}</span>` }, { t: 'نهاية السنة', r: 1, h: x => `<b class="num ${+x.year_end >= 30 ? 'bad' : ''}">${+x.year_end}</b>` }], lb.slice(0, 30), {}))}
    ${prSec('مدة التوظيف المتوقعة', 'من فتح الوظيفة إلى مباشرة المعيّن في الوظائف السابقة، حسب القسم.',
      tbl([{ t: 'الوظيفة المفتوحة', h: o => `<span data-nt>${esc(o.title)}</span>` }, { t: 'فُتحت', h: o => fdate(o.opened) }, { t: 'المرشحون', r: 1, h: o => `<span class="num">${o.candidates}</span>` }, { t: 'التعيين المتوقع', h: o => fdate(o.expected) }], hi.open, { empty: 'لا توجد وظائف مفتوحة' }))}
    <p class="small muted">${esc(tr(pn.eos_note))}</p>`;
}

async function prSales(box) {
  const [bu, ld, rp, ph, ps] = await Promise.all([db.rpc('pr_buying', { p_company: S.cid }), db.rpc('pr_leads', { p_company: S.cid }), db.rpc('pr_reps', { p_company: S.cid }), db.rpc('pr_pos_hours', { p_company: S.cid }),
    db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.customer', order: 'name', select: 'id,name' })]);
  const days = ['الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت'], mx = Math.max(1, ...ph.map(x => +x.sales)), hrs = [...new Set(ph.map(x => x.hour))].sort((a, b) => a - b);
  const RK = { high: ['توقف على غير عادته', 'bad'], medium: ['تأخر عن موعده', 'wait'], low: ['منتظم', 'ok'] };
  const sdo = WI.winBack(bu).map(c => ({ lvl: 'wait', html: `${esc(tr('تواصل مع العميل'))} ${prB(c.name)}: ${esc(tr('كان يشتري كل'))} <b class="num">${c.every}</b> ${esc(tr('يوما، وآخر شراء له'))} ${fdate(c.last)}${c.avg ? '، ' + esc(tr('ومتوسط فاتورته')) + ' ' + money(c.avg) : ''}.`, go: '#/crm', goLabel: 'العملاء المحتملون' }));
  box.innerHTML = `${prDo(sdo)}<div class="grid">${prCard('عملاء توقفوا عن الشراء', `<span class="num">${bu.filter(b => b.risk === 'high').length}</span>`)}${prCard('يُتوقع شراؤهم خلال 7 أيام', `<span class="num">${bu.filter(b => b.next_date >= today() && b.next_date <= addDays(today(), 7)).length}</span>`)}
      ${prCard('قيمة الفرص المفتوحة', money(ld.reduce((a, l) => a + n0(l.value), 0)))}${prCard('المتوقع منها بنسب الفوز السابقة', money(ld.reduce((a, l) => a + n0(l.value) * l.learned / 100, 0)))}</div>
    ${prSec('إيقاع شراء العملاء', 'كل عميل له 3 فواتير على الأقل: كم يوما بين مشترياته عادة، وموعد شرائه القادم، ومن توقف عن الشراء على غير عادته.',
      tbl([{ t: 'العميل', h: b => `<span data-nt>${esc(b.name)}</span>` }, { t: 'يشتري كل', r: 1, h: b => `<span class="num">${+b.every_days}</span> ${esc(tr('يوما'))}` }, { t: 'آخر شراء', h: b => fdate(b.last_date) },
        { t: 'الموعد القادم', h: b => fdate(b.next_date) }, { t: 'الحالة', h: b => `<span class="badge ${RK[b.risk][1]}">${esc(tr(RK[b.risk][0]))}</span>` }, { t: 'متوسط الفاتورة', r: 1, h: b => money(b.avg_amount) }], bu, { empty: 'لا يوجد عملاء لهم 3 فواتير أو أكثر' }))}
    ${prSec('منتجات مقترحة لعميل', 'أصناف اشتراها عملاء يشترون نفس ما يشتريه، ولم يشترها هو بعد.', `<div class="row" style="gap:6px">${field('العميل', `<select id="prc"><option value="">—</option>${ps.map(p => opt(p.id, p.name)).join('')}</select>`)}</div><div id="prs"></div>`)}
    ${prSec('احتمال الفوز بالفرص المفتوحة', 'نسبة الفوز السابقة لنفس المصدر ونفس المسؤول (مقرّبة نحو نسبة المنشأة حين تكون البيانات قليلة)، بجانب الاحتمال المدخل يدويا.',
      tbl([{ t: 'الفرصة', h: l => `<span data-nt>${esc(l.title)}</span>` }, { t: 'المرحلة', h: l => esc(tr(({ new: 'جديدة', contacted: 'تم التواصل', qualified: 'مؤهلة', proposal: 'عرض مقدم', negotiation: 'تفاوض' })[l.stage] || l.stage)) }, { t: 'القيمة', r: 1, h: l => money(l.value) },
        { t: 'المدخل', r: 1, h: l => l.entered == null ? '—' : `<span class="num">${l.entered}%</span>` }, { t: 'من التاريخ', r: 1, h: l => `<b class="num">${l.learned}%</b>` }], ld, { empty: 'لا توجد فرص مفتوحة' }))}
    ${prSec('تحقيق أهداف المندوبين نهاية الشهر', 'المبيعات حتى اليوم ممتدة بنفس الوتيرة إلى آخر الشهر.',
      tbl([{ t: 'المندوب', h: r => `<span data-nt>${esc(r.name)}</span>` }, { t: 'حتى اليوم', r: 1, h: r => money(r.so_far) }, { t: 'المتوقع', r: 1, h: r => money(r.projected) }, { t: 'الهدف', r: 1, h: r => r.target == null ? '—' : money(r.target) },
        { t: 'التحقيق', r: 1, h: r => r.reach == null ? '—' : `<b class="num ${+r.reach < 90 ? 'bad' : 'ok'}">${+r.reach}%</b>` }], rp, { empty: 'لا يوجد مندوبون بأهداف أو مبيعات هذا الشهر' }))}
    ${prSec('أوقات الذروة في نقطة البيع (آخر 90 يوما)', 'المبيعات حسب اليوم والساعة، لترتيب ورديات الكاشير.', ph.length ? `<div class="tw"><table><thead><tr><th></th>${hrs.map(h => `<th class="c num">${h}</th>`).join('')}</tr></thead><tbody>${[0, 1, 2, 3, 4, 5, 6].map(d => `<tr><td>${esc(tr(days[d]))}</td>${hrs.map(h => { const x = ph.find(y => y.dow === d && y.hour === h); const a = x ? +x.sales / mx : 0;
        return `<td class="c" title="${x ? esc(moneyN(x.sales)) + ' · ' + x.invoices : ''}" style="background:color-mix(in srgb,var(--brand-blue,#217FE1) ${Math.round(a * 85)}%,transparent);color:${a > .5 ? '#fff' : 'inherit'}"><span class="small num">${x ? x.invoices : ''}</span></td>`; }).join('')}</tr>`).join('')}</tbody></table></div>` : `<p class="muted">${esc(tr('لا توجد مبيعات من نقطة البيع'))}</p>`)}`;
  $('#prc', box).onchange = async e => { const v = e.target.value; if (!v) { $('#prs', box).innerHTML = ''; return; }
    const r = await db.rpc('pr_suggest', { p_company: S.cid, p_party: v }); $('#prs', box).innerHTML = tbl([{ t: 'الصنف', h: x => `<span class="num">${esc(x.code)}</span> <span data-nt>${esc(x.name)}</span>` }, { t: 'اشتراه عملاء مشابهون', r: 1, h: x => `<span class="num">${x.buyers}</span>` }], r, { empty: 'لا توجد اقتراحات لهذا العميل' }); };
  // «زائدة» 2026-12-22: the sales forecast (trend + weighted pipeline, finsales.js) is part of this tab; #/forecast opens here
  if (typeof salesFcView === 'function') { const fc = document.createElement('div'); box.prepend(fc);
    await salesFcView(fc).catch(e => { fc.innerHTML = `<div class="err">${esc(e.message)}</div>`; }); $$('h1', fc).forEach(h => { const h2 = document.createElement('h2'); h2.innerHTML = h.innerHTML; h.replaceWith(h2); }); }
}

async function prStock(box) {
  const [st, su, pr, ex] = await Promise.all([db.rpc('pr_stock', { p_company: S.cid }), db.rpc('pr_suppliers', { p_company: S.cid }), can('purch') ? db.rpc('pr_prices', { p_company: S.cid }) : null /* 0371: purchase prices are for purchasing; the storekeeper's page failed whole */, db.rpc('pr_expiry', { p_company: S.cid }).catch(() => [])]);
  const out = st.filter(s => s.days_left != null), slow = st.filter(s => s.slow);
  const tdo = WI.stockPlan(st).map(x => ({ lvl: x.days_left <= 7 ? 'bad' : 'wait', html: `${esc(tr('اطلب نحو'))} <b class="num">${x.qty}</b> ${esc(x.unit || '')} ${esc(tr('من'))} ${prB(x.name)} <span class="small num">(${esc(x.code)})</span>: ${esc(tr('ينفد بعد'))} <b class="num">${x.days_left}</b> ${esc(tr('يوما، والكمية تغطي'))} <span class="num">${x.cover}</span> ${esc(tr('يوما بمعدل الصرف الحالي.'))}`, go: '#/porders', goLabel: 'أوامر الشراء' }))
    .concat(WI.slowPlan(st).map(x => ({ html: `${prB(x.name)} ${esc(tr('راكد بقيمة'))} ${money(x.value)}${x.last_sale ? '، ' + esc(tr('آخر بيع')) + ' ' + fdate(x.last_sale) : ''}: ${esc(tr('اعرضه بخصم أو أوقف شراءه حتى يتحرك.'))}` })));
  box.innerHTML = `${prDo(tdo)}<div class="grid">${prCard('تنفد خلال أسبوعين', `<span class="num">${out.filter(s => s.days_left <= 14).length}</span>`)}${prCard('أصناف راكدة', `<span class="num">${slow.length}</span>`, money(slow.reduce((a, s) => a + n0(s.value), 0)))}
      ${pr ? prCard('أسعار شراء ترتفع أكثر من 5%', `<span class="num">${pr.filter(p => +p.change_90 > 5).length}</span>`) : ''}${prCard('دفعات لن تُباع قبل انتهاء صلاحيتها', `<span class="num">${ex.length}</span>`)}</div>
    ${prSec('متى ينفد كل صنف', 'الرصيد الحالي ÷ متوسط الصرف اليومي في آخر 90 يوما.',
      tbl([{ t: 'الصنف', h: s => `<span class="num">${esc(s.code)}</span> <span data-nt>${esc(s.name)}</span>` }, { t: 'الرصيد', r: 1, h: s => `<span class="num">${+s.on_hand}</span>` }, { t: 'يوميا', r: 1, h: s => `<span class="num">${+s.per_day}</span>` },
        { t: 'ينفد في', h: s => s.runs_out ? fdate(s.runs_out) : '—' }, { t: 'باقي (أيام)', r: 1, h: s => `<b class="num ${s.days_left <= 14 ? 'bad' : s.days_left <= 30 ? 'wait' : ''}">${s.days_left}</b>` }], out, { empty: 'لا توجد أصناف لها صرف' }))}
    ${prSec('أصناف راكدة متوقعة', 'لم تُبع منذ 90 يوما أو يكفي رصيدها أكثر من سنة.',
      tbl([{ t: 'الصنف', h: s => `<span class="num">${esc(s.code)}</span> <span data-nt>${esc(s.name)}</span>` }, { t: 'الرصيد', r: 1, h: s => `<span class="num">${+s.on_hand}</span>` }, { t: 'القيمة', r: 1, h: s => money(s.value) }, { t: 'آخر بيع', h: s => s.last_sale ? fdate(s.last_sale) : '—' }], slow, { empty: 'لا توجد أصناف راكدة' }))}
    ${prSec('تأخر الموردين', 'تاريخ الاستلام مقابل التاريخ المتوقع في أمر الشراء، وموعد الوصول المرجح لأوامر الشراء المفتوحة.',
      tbl([{ t: 'المورد', h: s => `<span data-nt>${esc(s.name)}</span>` }, { t: 'الأوامر', r: 1, h: s => `<span class="num">${s.orders}</span>` }, { t: 'مدة التوريد', r: 1, h: s => `<span class="num">${+s.lead_days}</span> ${esc(tr('يوما'))}` },
        { t: 'متوسط التأخير', r: 1, h: s => `<span class="num">${+s.late_days}</span>` }, { t: 'يتأخر في', r: 1, h: s => `<b class="num ${+s.late_pct > 30 ? 'bad' : ''}">${+s.late_pct}%</b>` },
        { t: 'الوصول المرجح', h: s => s.open_orders.slice(0, 3).map(o => `<span class="small num">${esc(o.no)}: ${fdate(o.likely)}</span>`).join('<br>') }], su, { empty: 'لا توجد استلامات كافية' }))}
    ${!pr ? '' : prSec('اتجاه أسعار الشراء', 'ميل سعر الوحدة في فواتير الموردين (3 فواتير على الأقل): نسبة التغير كل 90 يوما والسعر المتوقع بعدها.',
      tbl([{ t: 'الصنف', h: p => `<span class="num">${esc(p.code)}</span> <span data-nt>${esc(p.name)}</span>` }, { t: 'أول سعر', r: 1, h: p => money(p.first_price) }, { t: 'آخر سعر', r: 1, h: p => money(p.last_price) },
        { t: 'التغير / 90 يوما', r: 1, h: p => p.change_90 == null ? '—' : `<b class="num ${+p.change_90 > 5 ? 'bad' : +p.change_90 < 0 ? 'ok' : ''}">${+p.change_90}%</b>` }, { t: 'المتوقع', r: 1, h: p => money(p.next_price) }], pr, { empty: 'لا توجد فواتير مشتريات كافية' }))}
    ${prSec('دفعات قد تنتهي صلاحيتها قبل بيعها', 'الكمية المتبقية بعد البيع المتوقع حتى تاريخ الانتهاء.',
      tbl([{ t: 'الصنف', h: x => `<span data-nt>${esc(x.name)}</span>` }, { t: 'الدفعة', h: x => `<span class="num">${esc(x.batch || '—')}</span>` }, { t: 'الانتهاء', h: x => fdate(x.expiry) }, { t: 'الكمية', r: 1, h: x => `<span class="num">${+x.qty}</span>` },
        { t: 'لن يُباع', r: 1, h: x => `<b class="num bad">${+x.unsold}</b>` }], ex, { empty: 'لا توجد دفعات معرضة للانتهاء' }))}`;
}

async function prProjects(box) {
  const [pj, bd, ov, em] = await Promise.all([db.rpc('pr_projects', { p_company: S.cid }).catch(() => []), db.rpc('pr_breakdowns', { p_company: S.cid }).catch(() => []), db.rpc('pr_overload', { p_company: S.cid }).catch(() => []), employeesMap()]);
  const jdo = WI.projPlan(pj).map(p => ({ lvl: p.over > 0 ? 'bad' : 'wait', html: `${esc(tr('المشروع'))} ${prB(p.name)}: ${p.over > 0 ? esc(tr('التكلفة المتوقعة')) + ' ' + money(p.eac) + ' ' + esc(tr('تتجاوز الميزانية بـ')) + ` <b class="num">${p.over}%</b>. ` + esc(tr('راجع المشتريات والساعات المتبقية أو اطلب أمر تغيير.')) : ''}${p.late > 0 ? ' ' + esc(tr('متوقع تأخره')) + ` <b class="num">${p.late}</b> ` + esc(tr('يوما: أعد جدولة المهام أو أضف موارد.')) : ''}`, go: '#/projects', goLabel: 'المشاريع' }));
  box.innerHTML = `${prDo(jdo)}<div class="grid">${prCard('مشاريع متوقع تأخرها', `<span class="num">${pj.filter(p => p.late_days > 0).length}</span>`)}${prCard('مشاريع متوقع تجاوز ميزانيتها', `<span class="num">${pj.filter(p => +p.over_pct > 0).length}</span>`)}
      ${prCard('أعطال متوقعة خلال 30 يوما', `<span class="num">${bd.filter(b => b.next_date <= addDays(today(), 30)).length}</span>`)}${prCard('أسابيع بضغط أكثر من 100%', `<span class="num">${ov.length}</span>`)}</div>
    ${prSec('موعد انتهاء المشاريع وتكلفتها', 'تاريخ الانتهاء بسرعة الإنجاز الفعلية حتى اليوم، والتكلفة المتوقعة عند الانتهاء (التكلفة ÷ نسبة الإنجاز) مقابل الميزانية.',
      tbl([{ t: 'المشروع', h: p => `<span data-nt>${esc(p.name)}</span>` }, { t: 'الإنجاز', r: 1, h: p => p.actual == null ? '—' : `<span class="num">${+p.actual}%</span>` }, { t: 'الموعد المخطط', h: p => p.due_date ? fdate(p.due_date) : '—' },
        { t: 'الانتهاء المتوقع', h: p => p.finish ? fdate(p.finish) : '—' }, { t: 'تأخير (أيام)', r: 1, h: p => p.late_days ? `<b class="num bad">${p.late_days}</b>` : '—' }, { t: 'التكلفة المتوقعة', r: 1, h: p => p.eac == null ? '—' : money(p.eac) },
        { t: 'الميزانية', r: 1, h: p => p.budget == null ? '—' : money(p.budget) }, { t: 'التجاوز', r: 1, h: p => p.over_pct == null ? '—' : `<b class="num ${+p.over_pct > 0 ? 'bad' : 'ok'}">${+p.over_pct}%</b>` }], pj, { empty: 'لا توجد مشاريع نشطة' }))}
    ${prSec('الأعطال المتوقعة', 'متوسط الأيام بين الإصلاحات لكل سيارة وخطة صيانة، وموعد العطل التالي المرجح.',
      tbl([{ t: 'المعدة', h: b => `${b.kind === 'vehicle' ? '🚗' : '⚙'} <span data-nt>${esc(b.name)}</span>` }, { t: 'الإصلاحات', r: 1, h: b => `<span class="num">${b.repairs}</span>` }, { t: 'كل', r: 1, h: b => `<span class="num">${+b.every_days}</span> ${esc(tr('يوما'))}` },
        { t: 'آخر إصلاح', h: b => fdate(b.last_date) }, { t: 'التالي المرجح', h: b => `<b class="${b.next_date <= today() ? 'bad' : ''}">${fdate(b.next_date)}</b>` }, { t: 'التكلفة', r: 1, h: b => money(b.cost) }], bd, { empty: 'لا يوجد سجل إصلاحات كاف' }))}
    ${prSec('ضغط الموارد القادم', 'الأسابيع الثمانية القادمة التي يتجاوز فيها تخصيص موظف 100% على المشاريع.',
      tbl([{ t: 'الأسبوع', h: o => fdate(o.week) }, { t: 'الموظف', h: o => `<span data-nt>${esc(o.name)}</span>` }, { t: 'التخصيص', r: 1, h: o => `<b class="num bad">${o.alloc}%</b>` }], ov, { empty: 'لا يوجد ضغط زائد' }))}`;
}

// the bell: alerts for the signed-in role
async function prNotifs(add, safe) {
  if (typeof S !== "undefined" && S.premium === false) return;   // forecasts are in «ريادة» (0172)
  if (!has('owner', 'admin', 'hr', 'finance', 'accountant', 'storekeeper', 'sales', 'purch')) return;
  const r = await safe(db.rpc('pr_alerts', { p_company: S.cid }));
  (r || []).forEach(x => add('🔮 ' + xT(x.ar, x.en), x.url, { hot: x.lvl === 'bad' }));
}
