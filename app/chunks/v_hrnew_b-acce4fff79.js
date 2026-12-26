void 'v';   // not strict, as inside the page
'use strict';
/* ===== 0322 «غير موجودة» HR part B — the screens (loaded on first visit, build.py LAZY_VIEWS; menu and bell in hrnb.js, figures in hrnbpure.js) ===== */
const hnbNo = page => { page.innerHTML = `<div class="err">${esc(tr('غير مصرح'))}</div>`; };
const hnbHead = (t, sub, right) => `<div class="head"><div><h1>${esc(tr(t))}</h1>${sub ? `<div class="muted">${esc(tr(sub))}</div>` : ''}</div><div class="row" style="gap:6px;flex-wrap:wrap">${right || ''}</div></div>`;
const hnbBtn = (id, t, cls) => `<button type="button" class="btn ${cls || ''}" id="${id}">${esc(tr(t))}</button>`;
const hnbOn = (page, id, fn) => { const b = $('#' + id, page); if (b) b.onclick = () => fn(b); };
const hnbKpi = (t, v, sub) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v">${v}</div>${sub ? `<div class="muted small">${sub}</div>` : ''}</div>`;
const hnbNum = v => `<span class="num">${esc(String(v == null ? '—' : v))}</span>`;
const hnbBdg = (t, c) => `<span class="badge ${c || ''}">${esc(tr(t))}</span>`;
const hnbSt = (map, k) => hnbBdg((map[k] || [k])[0], (map[k] || [])[1]);
const hnbNm = n => `<span data-nt>${esc(n || '—')}</span>`;
const hnbArea = (name, v, rows, max) => `<textarea name="${name}" rows="${rows || 2}" maxlength="${max || 1000}">${esc(v || '')}</textarea>`;
const hnbDate = (name, v, req) => inp(name, v || '', 'type="date"' + (req ? ' required' : ''));
const hnbExport = (page, id, box, name, title) => hnbOn(page, id, () => exportMenu($(box, page), name, tr(title)));
async function hnbEmps() { await employeesMap().catch(() => ({})); return (cache.emps || []).filter(e => !e.end_date || e.end_date >= today()); }
const hnbEmpSel = (name, emps, sel, empty) => `<select name="${name}">${empty ? `<option value="">${esc(tr(empty))}</option>` : ''}${emps.map(e => opt(e.id, uT(e.full_name) + ' (' + e.emp_no + ')', sel || '')).join('')}</select>`;
const hnbChecks = (emps, on, key) => `<input placeholder="${esc(tr('بحث'))}" data-hnbq style="margin-bottom:6px"><div style="max-height:46vh;overflow:auto;display:grid;gap:4px">${emps.map(e => `<label class="row small" style="gap:6px" data-hnbn="${esc((e.full_name + ' ' + e.emp_no).toLowerCase())}"><input type="checkbox" data-${key}="${esc(e.id)}" style="width:auto"${on.has(e.id) ? ' checked' : ''}> <span data-nt>${esc(e.full_name)}</span> <span class="num muted">${esc(e.emp_no)}</span></label>`).join('')}</div>`;
function hnbChecksBind(d) { const q = $('[data-hnbq]', d); if (q) q.oninput = () => $$('[data-hnbn]', d).forEach(l => { l.style.display = arHit(l.dataset.hnbn, q.value) ? '' : 'none'; }); }
const hnbPicked = (d, key) => $$(`[data-${key}]`, d).filter(x => x.checked).map(x => x.getAttribute('data-' + key));

/* ---------------- 1. long-term incentives and share plans ---------------- */
const HNB_LK = { cash: 'حافز نقدي متعدد السنوات', shares: 'أسهم', rsu: 'وحدات أسهم مقيدة', options: 'خيارات أسهم', phantom: 'أسهم صورية (تُصرف نقدا)' };
const HNB_LL = { lose_all: 'يسقط كل ما لم يُصرف عند المغادرة', keep_vested: 'يحتفظ بما استحق ويسقط الباقي', pro_rata: 'استحقاق نسبي حتى تاريخ المغادرة' };
const HNB_LS = { draft: ['مسودة', 'wait'], approved: ['معتمدة', 'ok'], closed: ['مغلقة', ''], proposed: ['مقترحة', 'wait'], rejected: ['مرفوضة', 'bad'], ended: ['منتهية', ''] };
const hnbVestTxt = p => `${tr('على')} ${arCount(p.vest_months, 'شهر')}${p.cliff_months ? ' · ' + tr('فترة انتظار') + ' ' + arCount(p.cliff_months, 'شهر') : ''} · ${tr('كل')} ${p.every_months} ${tr('شهر')}`;
function hnbSchedule(g, p) {
  const s = HNB.schedule({ units: +g.units, grant_date: g.grant_date, vest_months: p.vest_months, cliff_months: p.cliff_months, every_months: p.every_months, kind: p.kind });
  return tbl([{ t: 'تاريخ الاستحقاق', h: x => fdate(x.on) + (x.on <= today() ? ' ' + hnbBdg('استُحق', 'ok') : '') }, { t: 'الوحدات', r: 1, h: x => hnbNum(x.units) }, { t: 'التراكمي', r: 1, h: x => hnbNum(x.cum) },
    { t: 'القيمة التقديرية', r: 1, h: x => money(x.units * (p.kind === 'options' ? Math.max(+p.unit_value - +g.price, 0) : +p.unit_value)) }], s, { page: false, search: false, empty: '—' });
}
VIEWS['#/lti'] = async page => {
  if (!hrCan('hr_pay')) return hnbNo(page);
  const [reg, plans, emps] = await Promise.all([db.rpc('lti_register', { p_company: S.cid, p_day: today() }), db.get('lti_plans', { company_id: 'eq.' + S.cid, order: 'created_at.desc' }), hnbEmps()]);
  const used = {}; reg.forEach(g => { used[g.plan_id] = (used[g.plan_id] || 0) + +g.units; });
  const own = has('owner', 'admin'), sum = k => reg.reduce((a, g) => a + (+g[k] || 0), 0), leavers = reg.filter(g => g.leaver);
  page.innerHTML = hnbHead('الحوافز طويلة الأجل والأسهم', 'خطط متعددة السنوات (نقدية أو أسهم أو خيارات) وحصص الموظفين وجداول استحقاقها، تُعتمد من شخص غير من أعدّها.',
      hnbBtn('ltx', 'تصدير وطباعة') + hnbBtn('ltp', 'خطة جديدة') + hnbBtn('ltg', 'منح حصة', 'pri'))
    + `<div id="ltbody"><div class="grid">${hnbKpi('الحصص', hnbNum(reg.length))}${hnbKpi('قيمة ما استُحق', money(sum('value')))}${hnbKpi('قيمة ما لم يُستحق بعد', money(sum('unvested_value')))}
      ${hnbKpi('مغادرون لم تُسوَّ حصصهم', hnbNum(leavers.length))}</div>
    ${leavers.length ? `<div class="note">${esc(tr('موظفون انتهت خدمتهم ولهم حصص قائمة: افتح الحصة واضغط «إنهاء الحصة» لتطبيق قاعدة المغادرة في الخطة.'))}</div>` : ''}
    <div class="card"><h2>${esc(tr('الخطط'))}</h2><div id="ltpt">${tbl([{ t: 'الخطة', h: p => esc(uN(p.name)) }, { t: 'النوع', h: p => esc(tr(HNB_LK[p.kind])) }, { t: 'الاستحقاق', h: p => esc(hnbVestTxt(p)) },
      { t: 'رصيد الخطة', r: 1, h: p => p.pool ? hnbNum((used[p.id] || 0) + ' / ' + p.pool) : '—' }, { t: 'الحالة', h: p => hnbSt(HNB_LS, p.status) }], plans, { onRow: true, empty: 'لا توجد خطط', page: false })}</div></div>
    <div class="card"><h2>${esc(tr('سجل الحصص'))}</h2><div id="ltgt">${tbl([{ t: 'الموظف', h: g => hnbNm(g.name) + ' <span class="num muted">' + esc(g.no) + '</span>' }, { t: 'الخطة', h: g => esc(g.plan) },
      { t: 'تاريخ المنح', h: g => fdate(g.grant_date) }, { t: 'الوحدات', r: 1, h: g => hnbNum(g.units) }, { t: 'استُحق', r: 1, h: g => hnbNum(g.vested) }, { t: 'صُرف', r: 1, h: g => hnbNum(g.used) },
      { t: 'لم يُستحق', r: 1, h: g => hnbNum(g.unvested) }, { t: 'القيمة المستحقة', r: 1, h: g => money(g.value) },
      { t: 'الحالة', h: g => hnbSt(HNB_LS, g.status) + (g.leaver ? ' ' + hnbBdg('انتهت خدمته', 'bad') : '') }], reg, { onRow: true, empty: 'لا توجد حصص' })}</div></div>
    <p class="muted small">${esc(tr('القيمة تقديرية بقيمة الوحدة في الخطة (للخيارات: الفرق فوق سعر الممارسة). موافقات الجمعية العامة واشتراطات هيئة السوق المالية للشركات المدرجة مسؤولية المنشأة، وتُرفق في ملاحظات الخطة.'))}</p></div>`;
  hnbExport(page, 'ltx', '#ltbody', 'lti-' + today(), 'الحوافز طويلة الأجل والأسهم');
  const planBox = p => modal(tr(p ? p.name : 'خطة جديدة'), `<div class="fg">${field('اسم الخطة', inp('name', p ? p.name : '', 'required maxlength="120"'), 'wide')}
      ${field('النوع', `<select name="kind">${Object.keys(HNB_LK).map(k => opt(k, tr(HNB_LK[k]), p ? p.kind : 'rsu')).join('')}</select>`)}
      ${field('قيمة الوحدة', inp('unit_value', p ? p.unit_value : 1, 'type="number" min="0" step="0.0001" required'))}${field('رصيد الخطة (وحدات)', inp('pool', p ? p.pool || '' : '', 'type="number" min="0" step="0.01"'))}
      ${field('مدة الاستحقاق (أشهر)', inp('vest_months', p ? p.vest_months : 36, 'type="number" min="1" max="120" required'))}${field('فترة الانتظار قبل أول استحقاق (أشهر)', inp('cliff_months', p ? p.cliff_months : 12, 'type="number" min="0" max="120"'))}
      ${field('يستحق كل', `<select name="every_months">${[1, 3, 6, 12].map(m => opt(m, m + ' ' + tr('شهر'), p ? p.every_months : 12)).join('')}</select>`)}
      ${field('عند المغادرة', `<select name="leaver">${Object.keys(HNB_LL).map(k => opt(k, tr(HNB_LL[k]), p ? p.leaver : 'keep_vested')).join('')}</select>`, 'wide')}
      ${field('شرط الأداء', hnbArea('condition', p && p.condition, 2, 2000), 'wide')}${field('ملاحظات (قرار المجلس أو الجمعية، المرجع النظامي)', hnbArea('note', p && p.note, 2, 2000), 'wide')}</div>`,
    { onOk: async f => { await db.rpc('lti_plan_save', { p_company: S.cid, p: Object.assign(f, { id: p ? p.id : null }) }); route(); } });
  hnbOn(page, 'ltp', () => planBox(null));
  bindRows($('#ltpt', page), plans, p => {
    if (p.status === 'draft' && !own) return planBox(p);
    const d = modal(uN(p.name), `<p>${esc(tr(HNB_LK[p.kind]))} · ${esc(hnbVestTxt(p))}</p><p class="muted small">${esc(tr(HNB_LL[p.leaver]))}</p>${p.condition ? `<p>${esc(p.condition)}</p>` : ''}
      <p class="muted small">${esc(tr('أعدّها'))}: ${hnbNm(p.created_name)}${p.approved_name ? ' · ' + esc(tr('اعتمدها')) + ': ' + hnbNm(p.approved_name) : ''}</p>
      <div class="row" style="gap:6px;flex-wrap:wrap">${p.status === 'draft' ? hnbBtn('lpe', 'تعديل') + (own ? hnbBtn('lpa', 'اعتماد الخطة', 'pri') : '') : ''}${p.status === 'approved' && own ? hnbBtn('lpc', 'إغلاق الخطة') : ''}</div>`, {});
    hnbOn(d, 'lpe', () => planBox(p));
    hnbOn(d, 'lpa', b => busy(b, async () => { try { await db.rpc('lti_plan_act', { p_id: p.id, p_act: 'approve' }); d.close(); route(); } catch (e) { toast(e.message); } }));
    hnbOn(d, 'lpc', b => busy(b, async () => { try { await db.rpc('lti_plan_act', { p_id: p.id, p_act: 'close' }); d.close(); route(); } catch (e) { toast(e.message); } }));
  });
  hnbOn(page, 'ltg', () => { const ap = plans.filter(p => p.status === 'approved'); if (!ap.length) { toast(tr('اعتمد خطة أولا')); return; }
    modal(tr('منح حصة'), `<div class="fg">${field('الخطة', `<select name="plan_id">${ap.map(p => opt(p.id, uN(p.name))).join('')}</select>`, 'wide')}${field('الموظف', hnbEmpSel('employee_id', emps, ''), 'wide')}
      ${field('تاريخ المنح', hnbDate('grant_date', today(), 1))}${field('الوحدات (أو المبلغ للحافز النقدي)', inp('units', '', 'type="number" min="0.01" step="0.01" required'))}
      ${field('سعر الممارسة (للخيارات)', inp('price', 0, 'type="number" min="0" step="0.0001"'))}${field('ملاحظات', hnbArea('note', '', 2), 'wide')}
      <p class="muted small wide">${esc(tr('تُقترح الحصة هنا ويعتمدها المالك أو مدير النظام، ولا يعتمد أحد حصته بنفسه.'))}</p></div>`,
      { onOk: async f => { await db.rpc('lti_grant_save', { p_company: S.cid, p: f }); route(); } }); });
  bindRows($('#ltgt', page), reg, g => {
    const p = plans.find(x => x.id === g.plan_id) || {};
    const d = modal(uN(g.name) + ' · ' + g.plan, `<div class="grid">${hnbKpi('الوحدات', hnbNum(g.units))}${hnbKpi('استُحق', hnbNum(g.vested))}${hnbKpi('صُرف', hnbNum(g.used))}</div>${hnbSchedule(g, p)}
      <p class="muted small">${esc(tr('اقترحها'))}: ${hnbNm(g.created_name)}${g.approved_name ? ' · ' + esc(tr('قرّرها')) + ': ' + hnbNm(g.approved_name) : ''}${g.end_on ? ' · ' + esc(tr('انتهت في')) + ' ' + fdate(g.end_on) : ''}</p>
      <div class="row" style="gap:6px;flex-wrap:wrap">${g.status === 'proposed' && own ? hnbBtn('lga', 'اعتماد', 'pri') + hnbBtn('lgr', 'رفض') : ''}
        ${['approved', 'ended'].includes(g.status) && g.vested > g.used ? hnbBtn('lgs', p.kind === 'options' ? 'تسجيل ممارسة أو صرف' : 'تسجيل صرف') : ''}${g.status === 'approved' ? hnbBtn('lge', 'إنهاء الحصة (مغادرة)') : ''}</div>`, { wide: true });
    const act = ok => busy(null, async () => { try { await db.rpc('lti_grant_decide', { p_id: g.id, p_ok: ok }); d.close(); route(); } catch (e) { toast(e.message); } });
    hnbOn(d, 'lga', () => act(true)); hnbOn(d, 'lgr', () => act(false));
    hnbOn(d, 'lgs', () => modal(tr('تسجيل صرف'), `<div class="fg">${field('النوع', `<select name="kind">${p.kind === 'options' ? opt('exercise', tr('ممارسة الخيار (يدفع الموظف سعر الممارسة)')) : ''}${opt('settle', tr('صرف (تسليم الأسهم أو دفع المبلغ)'))}</select>`, 'wide')}
        ${field('الوحدات', inp('units', +g.vested - +g.used, 'type="number" min="0.01" step="0.01" required'))}${field('المبلغ', inp('amount', '', 'type="number" min="0" step="0.01" placeholder="' + esc(tr('تلقائي')) + '"'))}
        ${field('التاريخ', hnbDate('on_date', today(), 1))}${field('المرجع', inp('ref', '', 'maxlength="120"'))}<p class="muted small wide">${esc(tr('الصرف النقدي يدخل مسير الرواتب أو سند صرف من المالية؛ هذا السجل يثبت الاستحقاق والكمية.'))}</p></div>`,
      { onOk: async f => { await db.rpc('lti_move_add', { p_grant: g.id, p: f }); route(); } }));
    hnbOn(d, 'lge', () => modal(tr('إنهاء الحصة'), `<div class="fg">${field('تاريخ الانتهاء', hnbDate('on', g.end_date || today(), 1))}${field('السبب', inp('note', '', 'maxlength="500"'), 'wide')}
        <p class="muted small wide">${esc(tr('قاعدة الخطة'))}: ${esc(tr(HNB_LL[p.leaver] || ''))}</p></div>`,
      { onOk: async f => { const k = await db.rpc('lti_grant_end', { p_id: g.id, p_on: f.on, p_note: f.note }); toast(tr('يحتفظ بـ') + ' ' + k); route(); } }));
  });
};
VIEWS['#/mylti'] = async page => {
  const rows = await db.rpc('my_lti', { p_company: S.cid });
  page.innerHTML = hnbHead('حوافزي طويلة الأجل', 'حصصك في خطط الحوافز وجدول استحقاقها.') + (rows.length ? rows.map(g => `<div class="card"><h2>${esc(g.plan)} ${hnbSt(HNB_LS, g.status)}</h2>
      <p>${esc(tr(HNB_LK[g.kind]))} · ${esc(hnbVestTxt(g))}</p><div class="grid">${hnbKpi('الوحدات', hnbNum(g.units))}${hnbKpi('استُحق', hnbNum(g.vested))}${hnbKpi('صُرف', hnbNum(g.used))}</div>
      ${hnbSchedule(g, g)}<p class="muted small">${esc(tr(HNB_LL[g.leaver]))}${g.condition ? ' · ' + esc(g.condition) : ''}</p></div>`).join('') : `<div class="card muted">${esc(tr('لا توجد لك حصص'))}</div>`);
};

/* ---------------- 2. course calendar ---------------- */
const HNB_TA = { enrolled: ['مسجل', 'info'], completed: ['أكمل', 'ok'], no_show: ['لم يحضر', 'bad'], withdrawn: ['انسحب', 'wait'] };
VIEWS['#/traincal'] = async page => {
  const hr = hrCan('hr_train'), q = new URLSearchParams(location.hash.split('?')[1] || ''), mo = /^\d{4}-\d{2}$/.test(q.get('m') || '') ? q.get('m') : today().slice(0, 7);
  const [y, m] = mo.split('-').map(Number), last = new Date(Date.UTC(y, m, 0)).getUTCDate(), from = mo + '-01', to = mo + '-' + String(last).padStart(2, '0');
  const list = await db.rpc('train_cal', { p_company: S.cid, p_from: from, p_to: to });
  const nav = k => { const d = new Date(Date.UTC(y, m - 1 + k, 1)); return '#/traincal?m=' + d.toISOString().slice(0, 7); };
  const on = day => list.filter(c => c.start <= day && c.end >= day);
  const seats = c => c.capacity ? hnbNum(c.used + ' / ' + c.capacity) : hnbNum(c.used);
  const mine = c => c.mine ? hnbSt(HNB_TA, c.mine) : c.waiting_me ? hnbBdg(tr('في الانتظار') + ' #' + c.wait_pos, 'wait') : c.self && (!c.capacity || c.used < c.capacity) ? hnbBdg('متاح التسجيل', 'ok') : c.self ? hnbBdg('ممتلئة: قائمة انتظار', 'wait') : '';
  const days = ['السبت', 'الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة'];
  page.innerHTML = hnbHead('تقويم الدورات', hr ? 'الدورات الحضورية بقاعاتها وسعتها، والتسجيل وقائمة الانتظار والحضور يوما بيوم.' : 'سجّل في الدورات المفتوحة، وإذا امتلأت تدخل قائمة الانتظار وتأخذ أول مقعد يُفرغ.',
      `<a class="btn" href="${nav(-1)}">‹</a><b class="num" style="align-self:center">${esc(mo)}</b><a class="btn" href="${nav(1)}">›</a>` + (hr ? `<a class="btn" href="#/training">${esc(tr('إدارة الدورات'))}</a>` : ''))
    + `<div class="card"><div class="tw"><table class="tcal"><thead><tr>${days.map(d => `<th>${esc(tr(d))}</th>`).join('')}</tr></thead><tbody>${HNB.calWeeks(y, m).map(w => `<tr>${w.map(d => `<td style="vertical-align:top;min-width:80px;height:64px${d === today() ? ';outline:2px solid var(--brand-blue,#217FE1)' : ''}">${d ? `<div class="num muted small">${+d.slice(8)}</div>`
        + on(d).map(c => `<a href="#" class="badge ${c.mine || c.waiting_me ? 'ok' : 'info'}" data-tc="${esc(c.id)}" style="display:block;margin:2px 0;white-space:normal">${esc(LANG === 'en' && c.title_en || uT(c.title))}</a>`).join('') : ''}</td>`).join('')}</tr>`).join('')}</tbody></table></div></div>
    <div class="card"><h2>${esc(tr('دورات الشهر'))}</h2><div id="tct">${tbl([{ t: 'الدورة', h: c => esc(LANG === 'en' && c.title_en || uT(c.title)) }, { t: 'الأيام', h: c => fdate(c.start) + (c.end !== c.start ? ' – ' + fdate(c.end) : '') },
      { t: 'الوقت', h: c => c.from_t ? hnbNum(String(c.from_t).slice(0, 5) + (c.to_t ? '–' + String(c.to_t).slice(0, 5) : '')) : '—' }, { t: 'القاعة', h: c => esc(c.room || uN(c.location) || '—') },
      { t: 'المقاعد', r: 1, h: seats }, { t: 'الانتظار', r: 1, h: c => hnbNum(c.waiting) }, { t: hr ? 'التسجيل الذاتي' : 'حالتي', h: c => hr ? (c.self ? hnbBdg('مفتوح', 'ok') : '—') : mine(c) }], list, { onRow: true, empty: 'لا توجد دورات هذا الشهر' })}</div></div>`;
  const open = c => hr ? hnbCourse(c) : hnbCourseMe(c);
  $$('[data-tc]', page).forEach(a => a.onclick = e => { e.preventDefault(); open(list.find(c => c.id === a.dataset.tc)); });
  bindRows($('#tct', page), list, open);
};
function hnbCourseMe(c) {
  const can = c.self && c.start > today() && (!c.until || c.until >= today());
  const d = modal(LANG === 'en' && c.title_en || uT(c.title), `<p>${fdate(c.start)}${c.end !== c.start ? ' – ' + fdate(c.end) : ''}${c.from_t ? ' · <span class="num">' + esc(String(c.from_t).slice(0, 5)) + '</span>' : ''}</p>
    <p>${esc(tr('القاعة'))}: ${esc(c.room || uN(c.location) || '—')}${c.provider ? ' · ' + esc(c.provider) : ''}${c.hours ? ' · ' + hnbNum(c.hours) + ' ' + esc(tr('ساعة')) : ''}</p>
    <p>${esc(tr('المقاعد'))}: ${c.capacity ? hnbNum(c.used + ' / ' + c.capacity) : hnbNum(c.used)}${c.until ? ' · ' + esc(tr('آخر موعد للتسجيل')) + ' ' + fdate(c.until) : ''}</p>
    <div class="row" style="gap:6px">${c.mine || c.waiting_me ? (c.start > today() ? hnbBtn('tcw', 'انسحاب') : '') : can ? hnbBtn('tce', c.capacity && c.used >= c.capacity ? 'انضم لقائمة الانتظار' : 'سجّلني', 'pri') : `<span class="muted small">${esc(tr('التسجيل في هذه الدورة عن طريق الموارد البشرية'))}</span>`}</div>`, {});
  hnbOn(d, 'tce', b => busy(b, async () => { try { const r = await db.rpc('train_enroll', { p_training: c.id }); toast(tr(r === 'seat' ? 'سُجّلت في الدورة' : 'أُضفت إلى قائمة الانتظار')); d.close(); route(); } catch (e) { toast(e.message); } }));
  hnbOn(d, 'tcw', b => busy(b, async () => { if (!await confirmBox(tr('انسحاب'), tr('ينتقل مقعدك لأول من في قائمة الانتظار.'), tr('انسحاب'))) return;
    try { await db.rpc('train_withdraw', { p_training: c.id }); d.close(); route(); } catch (e) { toast(e.message); } }));
}
async function hnbCourse(c) {
  const [[t], att, bk, mk, emps, brs] = await Promise.all([db.get('trainings', { id: 'eq.' + c.id }), db.get('training_attendees', { training_id: 'eq.' + c.id, status: 'neq.withdrawn' }), db.get('train_bookings', { training_id: 'eq.' + c.id, order: 'at' }),
    db.get('train_marks', { training_id: 'eq.' + c.id }), employeesMap().catch(() => ({})), db.get('branches', { company_id: 'eq.' + S.cid, select: 'id,name' }).catch(() => [])]);
  const nm = id => (emps[id] || {}).full_name || '—', wait = bk.filter(b => b.status === 'wait');
  const cdays = []; for (let x = t.start_date; x <= (t.end_date || t.start_date) && x <= today(); x = new Date(Date.parse(x) + 864e5).toISOString().slice(0, 10)) cdays.push(x);
  const pres = (e, day) => { const r = mk.find(m => m.employee_id === e && m.day === day); return r ? r.present : null; };
  const d = modal(uT(t.title), `<div class="fg">${field('القاعة', inp('room', t.room || '', 'maxlength="120"'))}${field('السعة (مقاعد)', inp('capacity', t.capacity || '', 'type="number" min="1" max="5000"'))}
      ${field('من الساعة', inp('start_time', t.start_time ? String(t.start_time).slice(0, 5) : '', 'type="time"'))}${field('إلى الساعة', inp('end_time', t.end_time ? String(t.end_time).slice(0, 5) : '', 'type="time"'))}
      ${field('آخر موعد للتسجيل', hnbDate('enroll_until', t.enroll_until))}${field('نسبة الحضور للإكمال %', inp('min_attend', t.min_attend, 'type="number" min="0" max="100"'))}
      ${field('للفرع', `<select name="branch_id"><option value="">${esc(tr('كل الفروع'))}</option>${brs.map(b => opt(b.id, uN(b.name), t.branch_id || '')).join('')}</select>`)}
      <label class="row small" style="gap:6px"><input type="checkbox" name="self_enroll" style="width:auto"${t.self_enroll ? ' checked' : ''}> ${esc(tr('يسجل الموظفون بأنفسهم'))}</label></div>
    <h3>${esc(tr('المسجلون'))} (${att.length}${t.capacity ? ' / ' + t.capacity : ''})</h3>
    ${cdays.length ? `<div class="row" style="gap:6px;align-items:center">${esc(tr('حضور يوم'))} <select id="tcday">${cdays.map(x => opt(x, x, cdays[cdays.length - 1])).join('')}</select></div>` : `<p class="muted small">${esc(tr('يُسجّل الحضور من أول يوم للدورة'))}</p>`}
    <div id="tcatt">${att.length ? att.map(a => `<label class="row small" style="gap:6px"><input type="checkbox" data-tca="${esc(a.employee_id)}" style="width:auto"> ${hnbNm(nm(a.employee_id))} ${hnbSt(HNB_TA, a.status)}
      <span class="muted">${cdays.map(x => pres(a.employee_id, x) === true ? '✓' : pres(a.employee_id, x) === false ? '✗' : '·').join(' ')}</span></label>`).join('') : `<p class="muted small">${esc(tr('لا يوجد مسجلون'))}</p>`}</div>
    <div class="row" style="gap:6px;flex-wrap:wrap">${cdays.length && att.length ? hnbBtn('tcm', 'حفظ حضور اليوم') + hnbBtn('tcz', 'إغلاق الدورة واحتساب الإكمال') : ''}</div>
    <h3>${esc(tr('قائمة الانتظار'))} (${wait.length})</h3>${wait.length ? wait.map((b, i) => `<div class="row small" style="gap:6px;align-items:center"><span class="num">${i + 1}</span> ${hnbNm(nm(b.employee_id))} <span class="muted num">${esc(saT(b.at))}</span>
      <button type="button" class="btn sm" data-tws="${esc(b.employee_id)}">${esc(tr('أعطه مقعدا'))}</button><button type="button" class="btn sm" data-twr="${esc(b.employee_id)}">${esc(tr('اعتذار'))}</button></div>`).join('') : `<p class="muted small">${esc(tr('لا أحد في الانتظار'))}</p>`}`,
    { wide: true, onOk: async f => { await db.upd('trainings', { id: 'eq.' + t.id }, { room: blank(f.room), capacity: f.capacity ? +f.capacity : null, start_time: blank(f.start_time), end_time: blank(f.end_time),
      enroll_until: blank(f.enroll_until), min_attend: f.min_attend === '' ? 80 : +f.min_attend, branch_id: blank(f.branch_id), self_enroll: !!f.self_enroll }); route(); } });
  const day = () => ($('#tcday', d) || {}).value;
  // the checkboxes show the chosen day's marks
  const fill = () => $$('[data-tca]', d).forEach(x => { x.checked = pres(x.dataset.tca, day()) === true; });
  if ($('#tcday', d)) { $('#tcday', d).onchange = fill; fill(); }
  hnbOn(d, 'tcm', b => busy(b, async () => { const all = $$('[data-tca]', d), p = all.filter(x => x.checked).map(x => x.dataset.tca), a = all.filter(x => !x.checked).map(x => x.dataset.tca);
    try { await db.rpc('train_mark', { p_training: t.id, p_day: day(), p_present: p, p_absent: a }); toast(tr('حُفظ الحضور')); d.close(); hnbCourse(c); } catch (e) { toast(e.message); } }));
  hnbOn(d, 'tcz', b => busy(b, async () => { if (!await confirmBox(tr('إغلاق الدورة'), tr('من بلغ نسبة الحضور يُسجَّل «أكمل» والباقون «لم يحضر».'), tr('إغلاق'))) return;
    try { const r = await db.rpc('train_close', { p_training: t.id }); toast(tr('أكمل') + ' ' + r.completed + ' · ' + tr('لم يحضر') + ' ' + r.no_show); route(); } catch (e) { toast(e.message); } }));
  $$('[data-tws],[data-twr]', d).forEach(x => x.onclick = () => busy(x, async () => {
    try { await db.rpc('train_wait_act', { p_training: t.id, p_emp: x.dataset.tws || x.dataset.twr, p_act: x.dataset.tws ? 'seat' : 'refuse' }); d.close(); hnbCourse(c); } catch (e) { toast(e.message); } }));
}

/* ---------------- 0349: how much of a month's wage may be taken for debts under a court order (a calculator, nothing is saved or deducted) ---------------- */
VIEWS['#/wagehold'] = async page => {
  if (!hrCan('hr_pay') && !has('finance')) return hnbNo(page);
  page.innerHTML = hnbHead('الحجز على الراتب للديون', 'الحد الأعلى لما يحجز من راتب الشهر لدين النفقة والديون الأخرى بأمر من محكمة التنفيذ.')
    + `<div class="card"><form id="whf" class="fg">${field('إجمالي راتب الشهر', inp('wage', '', 'type="number" min="0" step="0.01" required'))}${field('المطلوب للنفقة هذا الشهر', inp('ali', 0, 'type="number" min="0" step="0.01"'))}${field('المطلوب للديون الأخرى هذا الشهر', inp('oth', 0, 'type="number" min="0" step="0.01"'))}
      <label class="row small wide" style="gap:6px"><input type="checkbox" name="stated" style="width:auto"> ${esc(tr('الحكم أو أمر التنفيذ يحدد مبلغا أو نسبة أعلى من ربع الأجر'))}</label><button class="btn pri">${esc(tr('احسب'))}</button></form><div id="whr"></div></div>
    <div class="note">${esc(tr('نظام التنفيذ (المادة 26): نصف إجمالي الراتب لدين النفقة وثلثه للديون الأخرى، وعند اجتماعهما النصف للنفقة وثلث النصف الآخر لبقية الديون.'))} <a href="https://www.uqn.gov.sa/decisions-and-regulations/rules-and-regulations/4000869" target="_blank" rel="noopener">${esc(tr('المصدر'))}</a><br>${esc(tr('نظام العمل (المادة 92): لا يزيد الحسم لحكم قضائي على ربع الأجر المستحق شهريا ما لم يتضمن الحكم خلاف ذلك، ودين النفقة أولا. النص الملزم هو نص الأمر الذي وصلك.'))}</div>`;
  $('#whf', page).onsubmit = ev => { ev.preventDefault(); const f = formData(ev.target), r = HNB.garnish(f.wage, f.ali, f.oth, !!f.stated), row = (k, v) => `<tr><td>${esc(tr(k))}</td><td class="r">${money(v)}</td></tr>`;
    $('#whr', page).innerHTML = `<div class="tablewrap"><table><tbody>${row('يحجز للنفقة', r.alimony)}${row('يحجز للديون الأخرى', r.other)}${row('إجمالي الحجز', r.total)}${row('المتبقي من الراتب', r.left)}${r.short ? row('يؤجل من المطلوب', r.short) : ''}</tbody></table></div>
      ${r.overHalf ? `<div class="note">${esc(tr('إجمالي الحجز يتجاوز نصف الأجر، والمادة 93 من نظام العمل تضع النصف حدا للحسميات. راجع نص الأمر قبل التنفيذ.'))}</div>` : ''}`; };
};
/* ---------------- 3. the wage a profession needs under the localization decisions ---------------- */
// 0382: tourism localization (decision 137440): shown to a company of that activity only; a list is required from its own date
const hnbTour = (x, all) => { const nm = r => LANG === 'en' ? r.name_en : r.name, g = all[0] || {}, src = `<a href="${esc(g.guide_url || '')}" target="_blank" rel="noopener">${esc(tr('الدليل الإجرائي، القرار'))} 137440</a>`;
  const ask = x.can ? `<div class="row small" style="gap:8px;flex-wrap:wrap;align-items:center">${esc(tr('هل منشأتك مرخصة من وزارة السياحة؟'))} ${[['yes', 'نعم'], ['no', 'لا']].map(([k, t]) => `<button type="button" class="btn sm ${x.answer === k ? 'pri' : ''}" data-tour="${k}" aria-pressed="${x.answer === k}">${esc(tr(t))}</button>`).join('')}</div>` : '';
  if (!x.on) return x.answer === 'no' ? `<details class="small" style="margin-bottom:12px"><summary>${esc(tr('توطين القطاع السياحي: أجبت أن منشأتك غير مرخصة من وزارة السياحة'))}</summary>${ask}</details>` : '';
  const cols = c => [{ t: 'المهنة', h: r => `<b>${esc(nm(r))}</b>` + (r.other ? `<div class="muted small" style="white-space:normal;max-width:260px">${esc(tr('قرار آخر بنسبة أعلى'))}: ${esc(uN(r.other.name))} <span class="num">${r.other.pct}%</span>${r.other.min > 1 ? ` (${esc(tr('من'))} <span class="num">${r.other.min}</span> ${esc(tr('عاملين'))})` : ''}</div>` : '') }]
    .concat(c ? [{ t: 'يبدأ', h: r => fdate(r.from) }] : []).concat([{ t: 'النسبة', r: 1, h: r => hnbNum(r.pct + '%') }, { t: 'العاملون فيها', r: 1, h: r => hnbNum(r.total) }, { t: 'السعوديون', r: 1, h: r => hnbNum(r.saudis) }, { t: 'المحتسبون', r: 1, h: r => hnbNum(r.counted) },
      { t: 'العدد المطلوب', r: 1, h: r => x.whole ? hnbNum(r.required) : '—' }, { t: c ? 'تحتاج عند البدء' : 'ينقص الآن', r: 1, h: r => !x.whole ? '—' : r.need ? `<span class="badge ${c ? 'wait' : 'bad'} num">${r.need}</span>` : '0' }]);
  const now = x.rows.filter(r => r.on), next = x.rows.filter(r => !r.on);
  const grp = {}; all.forEach(o => { const f = o.phases[0], k = f.from + '|' + f.b[0][1]; (grp[k] = grp[k] || []).push(o); });
  return `<div class="card" style="border-inline-start:4px solid var(--brand-blue,#217FE1)"><h2>${esc(tr('توطين القطاع السياحي'))}</h2><p class="small">${esc(tr('يسري على منشآت القطاع السياحي التي ترخصها وزارة السياحة، من عامل واحد فأكثر. تُحسب كل مهنة وحدها، ومجموعة المدراء مجموعة واحدة.'))}</p>${x.whole ? '' : `<div class="note small">${esc(tr('الأعداد لفروعك فقط، والنسبة تُحسب على المنشأة كلها، فلا يظهر هنا المطلوب ولا الناقص.'))}</div>`}${ask}
    <h3>${esc(tr('يسري الآن'))}</h3>${tbl(cols(0), now, { page: false, search: false, empty: 'لا أحد في المهن التي يسري عليها القرار الآن' })}
    ${next.length ? `<h3>${esc(tr('لم يبدأ بعد'))}</h3>${tbl(cols(1), next, { page: false, search: false })}` : ''}
    ${x.unmatched.length ? `<details><summary>${esc(tr('مسميات لم تُعرف في قائمة القرار'))} <span class="num">${x.unmatched.length}</span></summary><p class="small muted">${esc(tr('القرار يسري على المسمى وعلى العمل الفعلي. اضغط المسمى واربطه بمهنته، أو حدد أنه خارج القرار.'))}</p><div id="pwtu">${tbl([{ t: 'المسمى', h: u => esc(uT(u.title)) }, { t: 'الموظفون', r: 1, h: u => hnbNum(u.n) }], x.unmatched, { onRow: hrCan('hr_emp'), search: false })}</div></details>` : ''}
    <p><button type="button" class="btn sm" id="pwtl">${esc(tr('ربط مسمى أو تعديل ربطه'))}</button></p>
    <details><summary>${esc(tr('مهن القرار ونسبها وتواريخها'))}</summary><div id="pwta">${tbl([{ t: 'يسري من', h: r => fdate(r.k.split('|')[0]) }, { t: 'النسبة', r: 1, h: r => hnbNum(r.k.split('|')[1] + '%') }, { t: 'المهن', h: r => `<span style="white-space:normal">${esc(r.l.map(o => o.code === 'tour_managers' ? tr('مجموعة المدراء') : LANG === 'en' ? o.name_en : o.name_ar).join('، '))}</span>` }], Object.entries(grp).sort().map(([k, l]) => ({ k, l })), { page: false, search: false })}</div></details>
    <p class="muted small">${src} · ${esc(tr('إذا شمل المهنة قرار آخر تُطبق النسبة الأعلى (الدليل، 3.2)، وأجر المهنة في القرار الآخر شرط للاحتساب هنا أيضا. للمساعدة وليس استشارة قانونية.'))}</p></div>`; };
const hnbTourBind = (page, x, all) => {
  $$('[data-tour]', page).forEach(b => b.onclick = () => busy(b, async () => { try { await db.rpc('rule_mark_set', { p_company: S.cid, p_rule: 'tourism', p_year: 0, p_answer: b.dataset.tour }); route(); } catch (e) { toast(e.message); } }));
  const link = title => modal(tr('ربط المسمى بمهنة سياحية'), `<div class="fg">${field('المسمى', inp('title', title || '', 'required maxlength="200"'), 'wide')}${field('المهنة في القرار', `<select name="code">${opt('', tr('خارج القرار'), '')}${all.map(o => opt(o.code, LANG === 'en' ? o.name_en : o.name_ar, '')).join('')}${opt('auto', tr('إلغاء الربط'), '')}</select>`, 'wide')}</div>`,
    { onOk: async f => { await db.rpc('loc_tour_set', { p_company: S.cid, p_title: f.title, p_code: f.code }); route(); } });
  if (!hrCan('hr_emp')) { const l = $('#pwtl', page); if (l) l.remove(); return; }
  hnbOn(page, 'pwtl', () => link('')); if ($('#pwtu', page)) bindRows($('#pwtu', page), x.unmatched, u => link(u.title));
};
VIEWS['#/profwage'] = async page => {
  if (!hrCan('hr_pay') && !hrCan('hr_emp')) return hnbNo(page);
  const [rules, rep, off0, jobs, links, tour] = await Promise.all([db.get('prof_wage_rules', { company_id: 'eq.' + S.cid, order: 'status,profession' }), hrCan('hr_pay') ? db.rpc('prof_wage_report', { p_company: S.cid }).catch(() => null) : null,
    db.get('loc_rules', { order: 'sort' }).catch(() => []), db.get('loc_jobs', { select: 'code,title,occ', order: 'title' }).catch(() => []), db.get('loc_titles', { company_id: 'eq.' + S.cid, order: 'title' }).catch(() => []),
    hrCan('hr_pay') && (S.company || {}).industry === 'hospitality' ? db.rpc('tourism_loc', { p_company: S.cid }).catch(() => null) : null]), off = off0.filter(o => !o.sector);   // 0382: tourism has its own card
  // 0349: the official decisions, ready; the company's own row still wins
  const lnm = o => LANG === 'en' ? o.name_en : o.name_ar, oBy = Object.fromEntries(off.map(o => [o.code, o])), pnm = n => { const o = off.find(x => x.name_ar === n); return o ? lnm(o) : n; }, td = today();
  const phOn = o => o.phases.filter(x => x.from <= td).pop() || null, phNx = o => o.phases.find(x => x.from > td) || null;
  const phPct = x => x ? x.b.map(b => b[1] + '%' + (b[0] > 1 ? ' (' + b[0] + ' ' + tr('عاملين فأكثر') + ')' : '')).join('، ') : '—';
  const phWage = x => !x ? '—' : !x.w ? `<span class="muted small">${esc(tr('لا يذكر القرار أجرا'))}</span>` : x.w.all ? money(x.w.all) : `${money(x.w.hi)} <span class="muted small">${esc(tr('بكالوريوس'))}</span><br>${money(x.w.lo)} <span class="muted small">${esc(tr('دبلوم'))}</span>`;
  const live = rules.filter(r => r.status === 'active');
  page.innerHTML = hnbHead('أجر المهنة في قرارات التوطين', 'لكل مهنة من قرار التوطين الرسمي: الأجر الذي يُحتسب به السعودي في نسبة مهنته، والنسبة المطلوبة، والتنبيه عند التعيين أو العرض.',
      hnbBtn('pwx', 'تصدير وطباعة') + hnbBtn('pwn', 'إضافة مهنة من قرار', 'pri'))
    + `<div class="note">${esc(tr('نظام العمل لا يضع حدا أدنى عاما للأجور، والمادة 89 تجيز لمجلس الوزراء وضعه عند الاقتضاء. الأجر هنا شرط احتساب في نسبة التوطين حسب قرار المهنة ودليله الإجرائي: من يقل أجره عنه موظف نظاميا لكنه لا يُحتسب في النسبة. أرقام القرارات الرسمية جاهزة هنا مع رابط كل دليل، وما تضيفه منشأتك بنفسها يتحقق منه شخص ثان.'))}</div>
    ${rep && rep.coming && rep.coming.length ? `<div class="card" id="pwcome" style="border-inline-start:4px solid var(--brand-blue,#217FE1)"><h2>${esc(tr('قرارات قادمة تمس مسميات عندك'))}</h2>${tbl([{ t: 'المهنة', h: x => esc(oBy[x.code] ? lnm(oBy[x.code]) : uN(x.profession)) }, { t: 'يبدأ', h: x => fdate(x.from) }, { t: 'النسبة', r: 1, h: x => hnbNum(x.pct + '%') },
        { t: 'العاملون فيها', r: 1, h: x => hnbNum(x.total) }, { t: 'السعوديون', r: 1, h: x => hnbNum(x.saudis) }, { t: 'تحتاج', r: 1, h: x => x.need ? `<span class="badge bad num">${x.need}</span>` : '0' }, { t: 'القرار', h: x => esc(x.decision_no) + ` <a href="${esc(x.source_url)}" target="_blank" rel="noopener">${esc(tr('المصدر'))}</a>` }], rep.coming)}</div>` : ''}
    ${tour ? `<div id="pwtour">${hnbTour(tour, off0.filter(o => o.sector === 'tourism'))}</div>` : ''}
    <div id="pwbody"><div class="card"><h2>${esc(tr('مهن أضافتها منشأتك'))}</h2><p class="muted small">${esc(tr('القرارات الرسمية جاهزة في الأسفل ولا تحتاج إدخالا. ما تضيفه هنا يقدم عليها في منشأتك.'))}</p><div id="pwt">${tbl([{ t: 'المهنة', h: r => esc(uN(r.profession)) + (r.occ_code ? ` <span class="num muted">${esc(r.occ_code)}</span>` : '') },
      { t: 'المسميات المرتبطة', h: r => esc((r.titles || []).join('، ') || '—') }, { t: 'الأجر المحتسب', r: 1, h: r => money(r.min_wage) + ' <span class="muted small">' + esc(tr(r.wage_basis === 'gosi' ? 'الأساسي + السكن' : 'الأجر الكامل')) + '</span>' },
      { t: 'نسبة التوطين', r: 1, h: r => r.loc_pct != null ? hnbNum(r.loc_pct + '%') + (r.min_staff ? ` <span class="muted small">${esc(tr('من'))} ${r.min_staff}</span>` : '') : '—' },
      { t: 'القرار', h: r => esc(r.decision_no) + (r.decision_date ? ' · ' + fdate(r.decision_date) : '') + ` <a href="${esc(r.source_url)}" target="_blank" rel="noopener">${esc(tr('المصدر'))}</a>` },
      { t: 'يسري', h: r => fdate(r.from_date) + (r.until_date ? ' – ' + fdate(r.until_date) : '') },
      { t: 'الحالة', h: r => r.status === 'retired' ? hnbBdg('موقوفة') : r.verified_at ? hnbBdg('تم التحقق', 'ok') + ' <span class="muted small" data-nt>' + esc(r.verified_name || '') + '</span>' : hnbBdg('للتحقق', 'wait') }], rules, { onRow: true, empty: 'لم تُدخل مهن بعد' })}</div></div>
    ${rep ? `<div class="card"><h2>${esc(tr('سعوديون أجرهم دون أجر مهنتهم'))}</h2><div id="pwb">${tbl([{ t: 'الموظف', h: x => hnbNm(x.name) + ' <span class="num muted">' + esc(x.no) + '</span>' }, { t: 'المهنة', h: x => esc(pnm(x.profession)) + (x.verified ? '' : ' ' + hnbBdg('للتحقق', 'wait')) },
        { t: 'أجره المحتسب', r: 1, h: x => money(x.wage) }, { t: 'أجر المهنة', r: 1, h: x => money(x.floor) + (x.floor_lo ? ` <span class="muted small">${esc(tr('ولحملة الدبلوم'))} ${money(x.floor_lo)}</span>` : '') }, { t: 'الفرق الشهري', r: 1, h: x => money(x.gap) }, { t: 'تكلفة الرفع سنويا', r: 1, h: x => money(x.yearly) }], rep.below,
        { empty: 'لا أحد دون أجر مهنته', foot: rep.below.length ? `<td colspan="4">${esc(tr('الإجمالي'))}</td><td class="r num">${money(rep.below.reduce((a, x) => a + +x.gap, 0))}</td><td class="r num">${money(rep.below.reduce((a, x) => a + +x.yearly, 0))}</td>` : '' })}</div>
        <p class="muted small">${esc(tr('التكلفة فرق الأجر فقط؛ يُضاف عليها نصيب المنشأة من التأمينات الاجتماعية على الفرق.'))}</p></div>
      <div class="card"><h2>${esc(tr('المهن ونسبها الآن'))}</h2>${tbl([{ t: 'المهنة', h: x => esc(pnm(x.profession)) }, { t: 'العاملون فيها', r: 1, h: x => hnbNum(x.total) }, { t: 'السعوديون', r: 1, h: x => hnbNum(x.saudis) },
        { t: 'المحتسبون', r: 1, h: x => hnbNum(x.counted) }, { t: 'النسبة الآن', r: 1, h: x => x.now_pct != null ? hnbNum(x.now_pct + '%') : '—' },
        { t: 'المطلوب', r: 1, h: x => x.pct != null ? hnbNum(x.pct + '%') + (x.need ? ' <span class="muted small">' + esc(tr('ينقص')) + ' ' + x.need + '</span>' : '') + (x.min_staff && x.total < x.min_staff ? ' <span class="muted small">' + esc(tr('لا تنطبق: العدد أقل من')) + ' ' + x.min_staff + '</span>' : x.now_pct != null && x.now_pct < x.pct ? ' ' + hnbBdg('دون المطلوب', 'bad') : '') : '—' }], rep.professions, { page: false, search: false, empty: '—' })}</div>
      ${rep.unmatched.length ? `<div class="card"><h2>${esc(tr('مسميات بلا مهنة مرتبطة'))}</h2><p class="muted small">${esc(tr('اضغط المسمى واربطه بمهنته الرسمية ليدخل في الحساب، أو حدد أنه لا يخضع لقرار.'))}</p><div id="pwu">${tbl([{ t: 'المسمى', h: x => esc(uT(x.title)) }, { t: 'الموظفون', r: 1, h: x => hnbNum(x.n) }], rep.unmatched, { onRow: hrCan('hr_emp'), page: false, search: false })}</div></div>` : ''}` : ''}</div>
    ${links.length ? `<div class="card"><h2>${esc(tr('مسميات ربطتها منشأتك'))}</h2><div id="pwl">${tbl([{ t: 'المسمى', h: x => esc(uT(x.title)) }, { t: 'المهنة الرسمية', h: x => x.code ? esc(oBy[x.code] ? lnm(oBy[x.code]) : x.code) + (x.qual ? ' · ' + esc(tr(x.qual === 'lo' ? 'دبلوم' : 'بكالوريوس')) : '') : `<span class="muted">${esc(tr('لا يخضع لقرار'))}</span>` }], links, { onRow: true })}</div></div>` : ''}
    <div class="card"><h2>${esc(tr('قرارات التوطين الرسمية'))}</h2><p class="muted small">${esc(tr('من الأدلة الإجرائية في موقع وزارة الموارد البشرية والتنمية الاجتماعية. النسبة والأجر لكل مهنة، والمسمى المطابق للمسمى الرسمي يرتبط وحده. قرارات نشاط بعينه تحتاج أن تربط مسمياتها بنفسك.'))}</p><div id="pwo">${tbl([{ t: 'المهنة', h: o => `<b>${esc(lnm(o))}</b>` + (o.act ? `<div class="muted small" style="white-space:normal;max-width:240px">${esc(LANG === 'en' ? o.act_en || o.act : o.act)}</div>` : '') },
      { t: 'النسبة الآن', h: o => esc(phPct(phOn(o))) }, { t: 'الأجر المحتسب', h: o => phWage(phOn(o) || phNx(o)) }, { t: 'التغيير القادم', h: o => phNx(o) ? fdate(phNx(o).from) + ': ' + esc(phPct(phNx(o))) : '—' },
      { t: 'القرار', h: o => esc(o.decision_no) + ` <a href="${esc(o.guide_url)}" target="_blank" rel="noopener">${esc(tr('المصدر'))}</a>` }], off, { onRow: true })}</div></div>
    <div class="card"><h2>${esc(tr('فحص أجر قبل التعيين أو العرض'))}</h2><form id="pwc" class="fg">${field('المسمى', inp('title', '', 'list="pwtl" required'))}<datalist id="pwtl">${live.flatMap(r => [r.profession].concat(r.titles || [])).map(x => `<option value="${esc(x)}">`).join('')}</datalist>
      ${field('الأساسي', inp('basic', '', 'type="number" min="0" step="0.01" required'))}${field('السكن', inp('housing', 0, 'type="number" min="0" step="0.01"'))}${field('الأجر الكامل', inp('total', '', 'type="number" min="0" step="0.01"'))}
      <label class="row small" style="gap:6px"><input type="checkbox" name="saudi" checked style="width:auto"> ${esc(tr('سعودي'))}</label><button class="btn pri">${esc(tr('فحص'))}</button><div id="pwr" class="wide"></div></form></div>`;
  if (tour) hnbTourBind(page, tour, off0.filter(o => o.sector === 'tourism'));
  hnbExport(page, 'pwx', '#pwbody', 'profession-wages-' + today(), 'أجر المهنة في قرارات التوطين');
  $('#pwc', page).onsubmit = async ev => { ev.preventDefault(); const f = formData(ev.target);
    try { const r = await db.rpc('prof_wage_check', { p_company: S.cid, p_title: f.title, p_basic: +f.basic || 0, p_housing: +f.housing || 0, p_total: +f.total || (+f.basic + +f.housing), p_saudi: !!f.saudi });
      $('#pwr', page).innerHTML = !r.found ? `<p class="muted">${esc(tr('لا توجد مهنة مرتبطة بهذا المسمى في جدولك'))}</p>` : `<p>${esc(pnm(r.profession))}: ${esc(tr('الأجر المحتسب'))} ${money(r.wage)}` + (r.floor ? ` ${esc(tr('مقابل'))} ${money(r.floor)}` : ` (${esc(tr('لا يذكر القرار أجرا'))})`) + ' — '
        + (r.below ? hnbBdg('لا يُحتسب في نسبة التوطين', 'bad') + ' ' + esc(tr('الفرق')) + ' ' + money(r.gap) : r.applies ? hnbBdg('يُحتسب', 'ok') : hnbBdg('غير سعودي: لا يدخل في الشرط', '')) + (r.verified ? '' : ' ' + hnbBdg('للتحقق', 'wait')) + '</p>';
    } catch (e) { toast(e.message); } };
  const box = r => modal(tr(r ? r.profession : 'إضافة مهنة من قرار'), `<div class="fg">${field('المهنة كما في القرار', inp('profession', r ? r.profession : '', 'required maxlength="150"'), 'wide')}${field('رمز المهنة في التصنيف السعودي', inp('occ_code', r ? r.occ_code || '' : '', 'maxlength="20"'))}
      ${field('الأجر المحتسب', inp('min_wage', r ? r.min_wage : '', 'type="number" min="1" step="0.01" required'))}${field('يُقارن به', `<select name="wage_basis">${opt('gosi', tr('الأجر الخاضع للتأمينات (الأساسي + السكن)'), r ? r.wage_basis : 'gosi')}${opt('gross', tr('الأجر الكامل'), r ? r.wage_basis : '')}</select>`, 'wide')}
      ${field('نسبة التوطين %', inp('loc_pct', r && r.loc_pct != null ? r.loc_pct : '', 'type="number" min="0" max="100" step="0.01"'))}${field('تنطبق من عدد العاملين في المهنة', inp('min_staff', r && r.min_staff != null ? r.min_staff : '', 'type="number" min="0"'))}
      ${field('يسري من', hnbDate('from_date', r && r.from_date, 1))}${field('حتى', hnbDate('until_date', r && r.until_date))}${field('رقم القرار', inp('decision_no', r ? r.decision_no : '', 'required maxlength="60"'))}${field('تاريخ القرار', hnbDate('decision_date', r && r.decision_date))}
      ${field('رابط القرار أو دليله في موقع الوزارة', inp('source_url', r ? r.source_url : 'https://www.hrsd.gov.sa/', 'type="url" required maxlength="400"'), 'wide')}
      ${field('مسميات منشأتك لهذه المهنة (سطر لكل مسمى)', hnbArea('titles', r ? (r.titles || []).join('\n') : '', 3, 3000), 'wide')}${field('ملاحظات', hnbArea('note', r && r.note, 2), 'wide')}
      ${r ? `<p class="muted small wide">${esc(tr('أي تعديل يعيد القاعدة إلى «للتحقق».'))}</p>` : ''}</div>`,
    { onOk: async f => { await db.rpc('prof_rule_save', { p_company: S.cid, p: Object.assign(f, { id: r ? r.id : null, titles: f.titles.split('\n').map(x => x.trim()).filter(Boolean) }) }); route(); } });
  hnbOn(page, 'pwn', () => box(null));
  // 0349: a title and its official profession
  const link = (title, cur) => modal(tr('ربط المسمى') + ' · ' + title, `<div class="fg">${field('المهنة الرسمية', `<select name="code">${opt('', tr('لا يخضع لقرار'), cur ? cur.code || '' : '')}${off.map(o => opt(o.code, lnm(o), cur ? cur.code || '' : '')).join('')}${cur ? opt('auto', tr('إلغاء الربط'), '') : ''}</select>`, 'wide')}
      ${field('المؤهل (لمهن أجرها حسب المؤهل)', `<select name="qual">${opt('', '—', cur && cur.qual || '')}${opt('hi', tr('بكالوريوس'), cur && cur.qual || '')}${opt('lo', tr('دبلوم'), cur && cur.qual || '')}</select>`)}</div>`,
    { onOk: async f => { await db.rpc('loc_title_set', { p_company: S.cid, p_title: title, p_code: f.code, p_qual: blank(f.qual) }); route(); } });
  if (hrCan('hr_emp')) { if (rep && $('#pwu', page)) bindRows($('#pwu', page), rep.unmatched, x => link(x.title, null)); if ($('#pwl', page)) bindRows($('#pwl', page), links, x => link(x.title, x)); }
  bindRows($('#pwo', page), off, o => modal(lnm(o), `<p>${esc(tr('القرار'))} ${esc(o.decision_no)} · ${fdate(o.decision_date)} · <a href="${esc(o.guide_url)}" target="_blank" rel="noopener">${esc(tr('المصدر'))}</a></p>
      ${tbl([{ t: 'يسري من', h: x => fdate(x.from) }, { t: 'النسبة', h: x => esc(phPct(x)) }, { t: 'الأجر المحتسب', h: x => phWage(x) }], o.phases)}${o.accred ? `<p>${esc(tr('الاعتماد المهني المطلوب'))}: ${esc(LANG === 'en' ? o.accred_en || o.accred : o.accred)}</p>` : ''}
      ${o.note ? `<div class="note">${esc(LANG === 'en' ? o.note_en || uN(o.note) : uN(o.note))}</div>` : ''}<h3>${esc(tr('المسميات الرسمية'))}</h3><p class="small" data-nt>${jobs.filter(j => j.code === o.code).map(j => esc(uT(j.title))).join('، ')}</p>`));
  bindRows($('#pwt', page), rules, r => {
    if (r.status === 'retired') return;
    const d = modal(uN(r.profession), `<p>${money(r.min_wage)} · ${esc(tr('قرار'))} ${esc(r.decision_no)} · <a href="${esc(r.source_url)}" target="_blank" rel="noopener">${esc(r.source_url)}</a></p>
      <p class="muted small">${esc(tr('أدخلها'))}: ${hnbNm(r.created_name)}${r.verified_name ? ' · ' + esc(tr('تحقق منها')) + ': ' + hnbNm(r.verified_name) : ''}</p>
      <div class="row" style="gap:6px">${hnbBtn('pwe', 'تعديل')}${r.verified_at ? '' : hnbBtn('pwv', 'تحققت من القرار الرسمي', 'pri')}${hnbBtn('pwz', 'إيقاف')}</div>`, {});
    hnbOn(d, 'pwe', () => box(r));
    const act = (a, b) => busy(b, async () => { try { await db.rpc('prof_rule_act', { p_id: r.id, p_act: a }); d.close(); route(); } catch (e) { toast(e.message); } });
    hnbOn(d, 'pwv', b => act('verify', b)); hnbOn(d, 'pwz', b => act('retire', b));
  });
};

/* ---------------- 4–7. government relations ---------------- */
const HNB_GAS = { requested: ['بانتظار التكليف', 'wait'], assigned: ['مكلّف', 'info'], in_progress: ['قيد التنفيذ', 'info'], waiting_docs: ['بانتظار مستندات', 'wait'], done: ['منجزة', 'ok'], refused: ['رفضتها الجهة', 'bad'], cancelled: ['ملغاة', ''] };
const HNB_GAA = ['الجوازات', 'وزارة الموارد البشرية والتنمية الاجتماعية', 'المؤسسة العامة للتأمينات الاجتماعية', 'وزارة التجارة', 'البلدية', 'الدفاع المدني', 'الغرفة التجارية', 'هيئة الزكاة والضريبة والجمارك', 'وزارة الخارجية', 'وزارة الصحة'];
const HNB_GAK = ['تجديد إقامة', 'إصدار تأشيرة خروج وعودة', 'تأشيرة خروج نهائي', 'نقل خدمات', 'إصدار أو تجديد رخصة عمل', 'تعديل مهنة', 'تجديد السجل التجاري', 'تجديد رخصة البلدية', 'شهادة الدفاع المدني', 'تصديق مستندات', 'إصدار تأشيرات عمل'];
const gaLists = () => `<datalist id="gaal">${HNB_GAA.map(x => `<option value="${esc(tr(x))}">`).join('')}</datalist><datalist id="gakl">${HNB_GAK.map(x => `<option value="${esc(tr(x))}">`).join('')}</datalist>`;
const gaOpen = t => !['done', 'refused', 'cancelled'].includes(t.status);
const gaDocs = (t, edit) => (t.docs || []).length ? (t.docs || []).map((x, i) => `<label class="row small" style="gap:6px"><input type="checkbox" data-gad="${i}" style="width:auto"${x.ok ? ' checked' : ''}${edit ? '' : ' disabled'}> ${esc(x.t)}</label>`).join('') : `<p class="muted small">${esc(tr('لا مستندات مطلوبة'))}</p>`;
const gaDocsOf = (t, d) => (t.docs || []).map((x, i) => ({ t: x.t, ok: !!($(`[data-gad="${i}"]`, d) || {}).checked }));
VIEWS['#/govaffairs'] = async page => {
  if (!hrCan('hr_emp')) return hnbNo(page);
  const q = new URLSearchParams(location.hash.split('?')[1] || ''), stf = q.get('s') || 'open';
  const [b, txs, emps, agents] = await Promise.all([db.rpc('ga_board', { p_company: S.cid }), db.get('ga_txns', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 2000 }), hnbEmps(),
    db.get('ga_agents', { company_id: 'eq.' + S.cid, active: 'is.true' })]);
  const em = Object.fromEntries((cache.emps || []).map(e => [e.id, e])), nm = id => (em[id] || {}).full_name || '';
  const rows = txs.filter(t => stf === 'all' || (stf === 'open' ? gaOpen(t) : stf === 'late' ? gaOpen(t) && t.due_on && t.due_on < today() : t.status === stf));
  page.innerHTML = hnbHead('الشؤون الحكومية', 'سجل المعاملات الحكومية من الطلب إلى الإنجاز: الجهة والنوع والمعقّب والموعد والمستندات. وعد ينظم العمل ولا يتصل بالمنصات الحكومية.',
      hnbBtn('gax', 'تصدير وطباعة') + hnbBtn('gat', 'فريق الشؤون الحكومية') + hnbBtn('gan', 'معاملة جديدة', 'pri'))
    + `<div id="gabody"><div class="grid">${hnbKpi('مفتوحة', hnbNum(b.open))}${hnbKpi('متأخرة', `<span class="num ${b.late ? 'bad' : ''}">${b.late}</span>`)}${hnbKpi('بانتظار التكليف', hnbNum(b.unassigned))}${hnbKpi('أُنجزت هذا الشهر', hnbNum(b.done_month))}
      ${hnbKpi('مخالفات قائمة', hnbNum(b.viol_open), money(b.viol_amount))}</div>
    <div class="card"><h2>${esc(tr('المعقبون'))}</h2>${tbl([{ t: 'المعقّب', h: a => hnbNm(a.name) }, { t: 'مفتوحة', r: 1, h: a => hnbNum(a.open) }, { t: 'متأخرة', r: 1, h: a => `<span class="num ${a.late ? 'bad' : ''}">${a.late}</span>` }, { t: 'أنجز هذا الشهر', r: 1, h: a => hnbNum(a.done_month) }], b.agents, { page: false, search: false, empty: 'حدد فريق الشؤون الحكومية أولا' })}</div>
    <div class="card"><div class="row" style="gap:6px;align-items:center;flex-wrap:wrap"><h2 style="margin:0">${esc(tr('المعاملات'))}</h2><select id="gasf">${[['open', 'المفتوحة'], ['late', 'المتأخرة'], ['requested', 'بانتظار التكليف'], ['done', 'المنجزة'], ['all', 'الكل']].map(([k, t]) => opt(k, tr(t), stf)).join('')}</select></div>
    <div id="gatt">${tbl([{ t: 'الرقم', h: t => hnbNum(t.seq) }, { t: 'الجهة', h: t => esc(t.agency) }, { t: 'المعاملة', h: t => esc(t.kind) + (t.urgent ? ' ' + hnbBdg('عاجل', 'bad') : '') }, { t: 'الموظف', h: t => t.employee_id ? hnbNm(nm(t.employee_id)) : '—' },
      { t: 'الطالب', h: t => hnbNm(t.requester_name) }, { t: 'المعقّب', h: t => t.agent_id ? hnbNm(nm(t.agent_id)) : '—' }, { t: 'الموعد', h: t => t.due_on ? `<span class="${gaOpen(t) && t.due_on < today() ? 'bad' : ''}">${fdate(t.due_on)}</span>` : '—' },
      { t: 'الحالة', h: t => hnbSt(HNB_GAS, t.status) }], rows, { onRow: true, empty: 'لا توجد معاملات' })}</div></div></div>`;
  hnbExport(page, 'gax', '#gabody', 'gov-affairs-' + today(), 'الشؤون الحكومية');
  $('#gasf', page).onchange = e => { location.hash = '#/govaffairs?s=' + e.target.value; };
  hnbOn(page, 'gat', () => { const on = new Set(agents.map(a => a.employee_id));
    const d = modal(tr('فريق الشؤون الحكومية'), `<p class="muted small">${esc(tr('المعقبون موظفون يرون المعاملات المسندة إليهم فقط في شاشة «مهامي في الشؤون الحكومية» على الجوال.'))}</p>${hnbChecks(emps, on, 'gam')}`,
      { onOk: async (f, dd) => { await db.rpc('ga_agents_set', { p_company: S.cid, p_emps: hnbPicked(dd, 'gam') }); route(); } }); hnbChecksBind(d); });
  hnbOn(page, 'gan', () => modal(tr('معاملة جديدة'), `${gaLists()}<div class="fg">${field('الجهة', inp('agency', '', 'list="gaal" required maxlength="80"'))}${field('المعاملة', inp('kind', '', 'list="gakl" required maxlength="120"'))}
      ${field('الموظف المعني', hnbEmpSel('employee_id', emps, '', '— المنشأة —'), 'wide')}${field('الموعد', hnbDate('due_on'))}<label class="row small" style="gap:6px"><input type="checkbox" name="urgent" style="width:auto"> ${esc(tr('عاجل'))}</label>
      ${field('التفاصيل', hnbArea('details', '', 3, 2000), 'wide')}</div>`,
    { onOk: async f => { await db.rpc('ga_request', { p_company: S.cid, p: f }); route(); } }));
  bindRows($('#gatt', page), rows, t => gaTxn(t, emps, agents, nm));
};
async function gaTxn(t, emps, agents, nm) {
  const log = await db.get('ga_log', { txn_id: 'eq.' + t.id, order: 'at' }).catch(() => []);
  const ag = agents.map(a => emps.find(e => e.id === a.employee_id)).filter(Boolean);
  const d = modal(tr('معاملة') + ' ' + t.seq + ' · ' + t.agency, `<p><b>${esc(t.kind)}</b> ${hnbSt(HNB_GAS, t.status)}${t.urgent ? ' ' + hnbBdg('عاجل', 'bad') : ''}</p>
    <p>${esc(tr('الموظف المعني'))}: ${t.employee_id ? hnbNm(nm(t.employee_id)) : esc(tr('المنشأة'))} · ${esc(tr('الطالب'))}: ${hnbNm(t.requester_name)}${t.ref_no ? ' · ' + esc(tr('المرجع')) + ' <span class="num">' + esc(t.ref_no) + '</span>' : ''}</p>
    ${t.details ? `<p>${esc(uT(t.details))}</p>` : ''}${t.result ? `<p class="note">${esc(t.result)}</p>` : ''}<h3>${esc(tr('المستندات المطلوبة'))}</h3>${gaDocs(t, false)}
    <h3>${esc(tr('سجل المعاملة'))}</h3>${tbl([{ t: 'الوقت', h: l => `<span class="num">${esc(saT(l.at))}</span>` }, { t: 'الخطوة', h: l => HNB_GAS[l.status] ? hnbSt(HNB_GAS, l.status) : esc(tr(l.status === 'fee' ? 'رسوم' : l.status)) },
      { t: 'بواسطة', h: l => hnbNm(l.by_name) }, { t: 'ملاحظة', h: l => esc(uN(l.note) || '') }], log, { page: false, search: false, empty: '—' })}
    <div class="row" style="gap:6px;flex-wrap:wrap">${gaOpen(t) ? hnbBtn('gaa', t.agent_id ? 'تغيير التكليف أو المستندات' : 'تكليف معقّب', 'pri') + hnbBtn('gas', 'تحديث الحالة') : ''}${!t.fee_id && t.status !== 'cancelled' ? hnbBtn('gaf', 'تسجيل الرسوم') : ''}</div>`, { wide: true });
  hnbOn(d, 'gaa', () => modal(tr('تكليف معقّب'), `<div class="fg">${field('المعقّب', `<select name="agent">${ag.map(e => opt(e.id, uT(e.full_name), t.agent_id || '')).join('')}</select>`, 'wide')}${field('الموعد', hnbDate('due', t.due_on))}
      ${field('المستندات المطلوبة (سطر لكل مستند)', hnbArea('docs', (t.docs || []).map(x => x.t).join('\n'), 5, 4000), 'wide')}</div>`,
    { onOk: async f => { const old = Object.fromEntries((t.docs || []).map(x => [x.t, x.ok]));
      await db.rpc('ga_assign', { p_id: t.id, p_agent: f.agent, p_due: blank(f.due), p_docs: f.docs.split('\n').map(x => x.trim()).filter(Boolean).map(x => ({ t: x, ok: !!old[x] })) }); route(); } }));
  hnbOn(d, 'gas', () => gaStepBox(t, true));
  hnbOn(d, 'gaf', () => modal(tr('تسجيل الرسوم'), `<div class="fg">${field('النوع', `<select name="kind">${[['iqama', 'إقامة'], ['work_permit', 'رخصة عمل'], ['exit_reentry', 'خروج وعودة'], ['transfer', 'نقل خدمات'], ['visa', 'تأشيرة'], ['other', 'أخرى']].map(([k, x]) => opt(k, tr(x))).join('')}</select>`)}
      ${field('المبلغ', inp('amount', '', 'type="number" min="0.01" step="0.01" required'))}${field('تاريخ الدفع', hnbDate('paid_on', today(), 1))}${field('المرجع', inp('ref', t.ref_no || '', 'maxlength="60"'))}
      <p class="muted small wide">${esc(tr('تذهب إلى «الرسوم الحكومية» وتقيدها المالية من هناك.'))}</p></div>`,
    { onOk: async f => { await db.rpc('ga_fee', { p_id: t.id, p: f }); route(); } }));
}
// a step by the agent (phone) or HR
const gaRenew = t => (t.employee_id || t.emp_name) && /تجديد|renew/i.test(t.kind) && /إقامة|اقامة|iqama|residence|رخصة|رخص العمل|work permit|driving|جواز|passport|هوية|national id/i.test(t.kind);   // as ga_doc_of (0370)
function gaStepBox(t, hr) {
  const sts = ['in_progress', 'waiting_docs', 'done', 'refused'].concat(hr ? ['cancelled'] : []);
  const d = modal(tr('تحديث الحالة') + ' · ' + t.kind, `<div class="fg">${field('الحالة', `<select name="st">${sts.map(s => opt(s, tr(HNB_GAS[s][0]), t.status === 'assigned' ? 'in_progress' : t.status)).join('')}</select>`, 'wide')}
      ${field('النتيجة أو الملاحظة', hnbArea('note', '', 3, 2000), 'wide')}${field('رقم المعاملة لدى الجهة', inp('ref', t.ref_no || '', 'maxlength="60"'))}<div data-gaexp hidden>${field('تاريخ الانتهاء الجديد (يُحدَّث به ملف الموظف)', hnbDate('exp', ''))}</div></div><h3>${esc(tr('المستندات المطلوبة'))}</h3>${gaDocs(t, true)}`,
    { onOk: async (f, dd) => { await db.rpc('ga_step', { p_id: t.id, p_status: f.st, p_note: blank(f.note), p_docs: gaDocsOf(t, dd), p_ref: blank(f.ref), p_expiry: blank(f.exp) }); route(); } });
  const gx = $('[data-gaexp]', d), gs = $('[name=st]', d), gsh = () => { gx.hidden = !(gs.value === 'done' && gaRenew(t)); }; gs.addEventListener('change', gsh); gsh();
  return d;
}
VIEWS['#/mygov'] = async page => {
  const ts = await db.rpc('my_ga_tasks', { p_company: S.cid }).catch(() => null);
  if (!ts) return hnbNo(page);
  const late = t => t.due_on && t.due_on < today();
  page.innerHTML = hnbHead('مهامي في الشؤون الحكومية', 'معاملاتك المفتوحة، المتأخر أولا، ومعها المستندات التي تحتاجها.')
    + (ts.length ? ts.map((t, i) => `<div class="card" style="${late(t) ? 'border-inline-start:4px solid var(--bad)' : t.urgent ? 'border-inline-start:4px solid var(--brand-blue,#217FE1)' : ''}">
      <div class="row" style="justify-content:space-between;gap:6px;flex-wrap:wrap"><b>${esc(t.agency)}</b>${hnbSt(HNB_GAS, t.status)}</div>
      <p style="margin:4px 0"><b>${esc(t.kind)}</b>${t.urgent ? ' ' + hnbBdg('عاجل', 'bad') : ''}</p>
      <p class="small" style="margin:4px 0">${t.emp_name ? hnbNm(t.emp_name) + ' <span class="num muted">' + esc(t.emp_no) + '</span> · ' : ''}${esc(tr('الموعد'))}: ${t.due_on ? `<b class="${late(t) ? 'bad' : ''}">${fdate(t.due_on)}</b>` : '—'}</p>
      ${t.details ? `<p class="muted small">${esc(uT(t.details))}</p>` : ''}<div>${gaDocs(t, false)}</div>
      <button type="button" class="btn pri" data-gtk="${i}" style="width:100%;margin-top:6px">${esc(tr('تحديث الحالة'))}</button></div>`).join('') : `<div class="card muted">${esc(tr('لا مهام مفتوحة'))}</div>`);
  $$('[data-gtk]', page).forEach(x => x.onclick = () => gaStepBox(ts[+x.dataset.gtk], false));
};
VIEWS['#/govreq'] = async page => {
  const me = S.myEmp && S.myEmp.id;
  if (!me) return hnbNo(page);
  const [mine, emps] = await Promise.all([db.get('ga_txns', { company_id: 'eq.' + S.cid, requester_emp: 'eq.' + me, order: 'created_at.desc', limit: 200 }), employeesMap().catch(() => ({}))]);
  const team = (cache.emps || []).filter(e => e.manager_id === me && (!e.end_date || e.end_date >= today()));
  page.innerHTML = hnbHead('طلباتي من الشؤون الحكومية', 'اطلب معاملة لك أو لأحد فريقك (تجديد إقامة، خروج وعودة، تصديق…) وتابع حالتها.', hnbBtn('grn', 'طلب جديد', 'pri'))
    + `<div class="card"><div id="grt">${tbl([{ t: 'الرقم', h: t => hnbNum(t.seq) }, { t: 'الجهة', h: t => esc(t.agency) }, { t: 'المعاملة', h: t => esc(t.kind) }, { t: 'الموظف', h: t => t.employee_id ? hnbNm((emps[t.employee_id] || {}).full_name || '') : '—' },
      { t: 'الحالة', h: t => hnbSt(HNB_GAS, t.status) }, { t: 'النتيجة', h: t => esc(t.result || '') }], mine, { onRow: true, empty: 'لا توجد طلبات' })}</div></div>`;
  hnbOn(page, 'grn', () => modal(tr('طلب جديد'), `${gaLists()}<div class="fg">${field('الجهة', inp('agency', '', 'list="gaal" required maxlength="80"'))}${field('المعاملة', inp('kind', '', 'list="gakl" required maxlength="120"'))}
      ${field('لمن', `<select name="employee_id">${opt(me, tr('لي'))}<option value="">${esc(tr('للقسم أو المنشأة'))}</option>${team.map(e => opt(e.id, uT(e.full_name))).join('')}</select>`, 'wide')}${field('مطلوبة قبل', hnbDate('due_on'))}
      <label class="row small" style="gap:6px"><input type="checkbox" name="urgent" style="width:auto"> ${esc(tr('عاجل'))}</label>${field('التفاصيل', hnbArea('details', '', 3, 2000), 'wide')}</div>`,
    { onOk: async f => { await db.rpc('ga_request', { p_company: S.cid, p: f }); route(); } }));
  bindRows($('#grt', page), mine, t => { const d = modal(t.agency + ' · ' + t.kind, `<p>${hnbSt(HNB_GAS, t.status)}</p>${t.result ? `<p>${esc(t.result)}</p>` : ''}${t.status === 'requested' ? hnbBtn('grc', 'إلغاء الطلب') : ''}`, {});
    hnbOn(d, 'grc', b => busy(b, async () => { try { await db.rpc('ga_step', { p_id: t.id, p_status: 'cancelled', p_note: null, p_docs: null, p_ref: null }); d.close(); route(); } catch (e) { toast(e.message); } })); });
};
const HNB_GVS = { open: ['مفتوحة', 'wait'], objected: ['معترض عليها', 'info'], cancelled: ['ألغتها الجهة', 'ok'], upheld: ['أيّدتها الجهة', 'bad'], paid: ['مسددة', ''], void: ['قيد ملغى', ''] };
VIEWS['#/govviol'] = async page => {
  if (!hrCan('hr_emp')) return hnbNo(page);
  const [vs, emps, brs] = await Promise.all([db.get('ga_violations', { company_id: 'eq.' + S.cid, order: 'viol_date.desc', limit: 2000 }), hnbEmps(), db.get('branches', { company_id: 'eq.' + S.cid, select: 'id,name' }).catch(() => [])]);
  const em = Object.fromEntries((cache.emps || []).map(e => [e.id, e])), live = vs.filter(v => ['open', 'objected', 'upheld'].includes(v.status));
  page.innerHTML = hnbHead('المخالفات الحكومية', 'المخالفات على المنشأة وجهتها ومبلغها، والاعتراض عليها وقرار الجهة، والسداد (يذهب للرسوم الحكومية لتقيده المالية).', hnbBtn('gvx', 'تصدير وطباعة') + hnbBtn('gvn', 'مخالفة جديدة', 'pri'))
    + `<div id="gvbody"><div class="grid">${hnbKpi('قائمة', hnbNum(live.length), money(live.reduce((a, v) => a + +v.amount, 0)))}${hnbKpi('تنتهي مهلة اعتراضها خلال أسبوع', hnbNum(vs.filter(v => v.status === 'open' && v.object_by && v.object_by >= today() && v.object_by <= new Date(Date.now() + 7 * 864e5).toISOString().slice(0, 10)).length))}
      ${hnbKpi('سُدد هذا العام', money(vs.filter(v => v.status === 'paid' && String(v.paid_on).slice(0, 4) === today().slice(0, 4)).reduce((a, v) => a + +v.amount, 0)))}</div>
    <div class="card"><div id="gvt">${tbl([{ t: 'التاريخ', h: v => fdate(v.viol_date) }, { t: 'الجهة', h: v => esc(v.agency) }, { t: 'الرقم', h: v => hnbNum(v.viol_no || '—') }, { t: 'المخالفة', h: v => esc(uT(v.about)) },
      { t: 'الموظف', h: v => v.employee_id ? hnbNm((em[v.employee_id] || {}).full_name) : '—' }, { t: 'المبلغ', r: 1, h: v => money(v.amount) },
      { t: 'آخر موعد للاعتراض', h: v => v.object_by ? `<span class="${v.status === 'open' && v.object_by < today() ? 'bad' : ''}">${fdate(v.object_by)}</span>` : '—' }, { t: 'الحالة', h: v => hnbSt(HNB_GVS, v.status) }], vs, { onRow: true, empty: 'لا توجد مخالفات مسجلة' })}</div></div></div>`;
  hnbExport(page, 'gvx', '#gvbody', 'gov-violations-' + today(), 'المخالفات الحكومية');
  const box = v => modal(tr(v ? 'تعديل مخالفة' : 'مخالفة جديدة'), `${gaLists()}<div class="fg">${field('الجهة', inp('agency', v ? v.agency : '', 'list="gaal" required maxlength="80"'))}${field('رقم المخالفة', inp('viol_no', v ? v.viol_no || '' : '', 'maxlength="60"'))}
      ${field('التاريخ', hnbDate('viol_date', v ? v.viol_date : today(), 1))}${field('المبلغ', inp('amount', v ? v.amount : '', 'type="number" min="0" step="0.01" required'))}${field('آخر موعد للاعتراض (حسب إشعار الجهة)', hnbDate('object_by', v && v.object_by))}
      ${field('الموظف المعني', hnbEmpSel('employee_id', emps, v && v.employee_id, '—'))}${brs.length ? field('الفرع', `<select name="branch_id"><option value="">—</option>${brs.map(b => opt(b.id, uN(b.name), v ? v.branch_id || '' : '')).join('')}</select>`) : ''}
      ${field('وصف المخالفة', hnbArea('about', v && v.about, 3, 2000), 'wide')}</div>`,
    { onOk: async f => { await db.rpc('ga_viol_save', { p_company: S.cid, p: Object.assign(f, { id: v ? v.id : null }) }); route(); } });
  hnbOn(page, 'gvn', () => box(null));
  bindRows($('#gvt', page), vs, v => {
    const own = has('owner', 'admin');
    const d = modal(v.agency + ' · ' + money(v.amount), `<p>${esc(uT(v.about))}</p>${v.objection ? `<p><b>${esc(tr('الاعتراض'))}</b> ${fdate(v.objected_on)}: ${esc(v.objection)}</p>` : ''}${v.decision ? `<p><b>${esc(tr('قرار الجهة'))}</b> ${fdate(v.decided_on)}: ${esc(uT(v.decision))}</p>` : ''}
      ${v.paid_on ? `<p>${esc(tr('سُددت في'))} ${fdate(v.paid_on)}</p>` : ''}<p class="muted small">${esc(tr('سجّلها'))}: ${hnbNm(v.created_name)}</p>
      <div class="row" style="gap:6px;flex-wrap:wrap">${v.status === 'open' ? hnbBtn('gve', 'تعديل') + hnbBtn('gvo', 'اعتراض') : ''}${v.status === 'objected' ? hnbBtn('gvd', 'قرار الجهة') : ''}
        ${['open', 'upheld'].includes(v.status) ? hnbBtn('gvp', 'تسجيل السداد', 'pri') : ''}${['open', 'objected'].includes(v.status) && own ? hnbBtn('gvv', 'إلغاء القيد (سُجّل خطأ)') : ''}</div>`, {});
    const act = (a, html) => modal(tr('المخالفة'), `<div class="fg">${html}</div>`, { onOk: async f => { await db.rpc('ga_viol_act', { p_id: v.id, p_act: f.act || a, p: f }); route(); } });
    hnbOn(d, 'gve', () => box(v));
    hnbOn(d, 'gvo', () => act('object', field('نص الاعتراض', hnbArea('text', '', 4, 2000), 'wide') + field('تاريخ الاعتراض', hnbDate('on', today(), 1))));
    hnbOn(d, 'gvd', () => act('', field('القرار', `<select name="act">${opt('cancelled', tr('ألغت الجهة المخالفة'))}${opt('upheld', tr('أيّدت الجهة المخالفة'))}</select>`, 'wide') + field('المبلغ بعد القرار', inp('amount', v.amount, 'type="number" min="0" step="0.01"'))
      + field('التاريخ', hnbDate('on', today(), 1)) + field('ملاحظة', inp('text', '', 'maxlength="1000"'), 'wide')));
    hnbOn(d, 'gvp', () => act('pay', field('تاريخ السداد', hnbDate('on', today(), 1)) + field('المرجع', inp('ref', v.viol_no || '', 'maxlength="60"')) + `<p class="muted small wide">${esc(tr('يُسجّل المبلغ في «الرسوم الحكومية» نوع «غرامة» لتقيده المالية.'))}</p>`));
    hnbOn(d, 'gvv', () => act('void', field('سبب الإلغاء', inp('text', '', 'required maxlength="500"'), 'wide')));
  });
};

/* ---------------- 8–10. workers' housing ---------------- */
const HNB_HTC = { ac: 'التكييف', electric: 'الكهرباء', plumbing: 'السباكة', water: 'المياه', pest: 'الحشرات', furniture: 'الأثاث', cleaning: 'النظافة', other: 'أخرى' };
const HNB_HTS = { open: ['جديد', 'wait'], assigned: ['قيد الإصلاح', 'info'], done: ['أُصلح، بانتظار تأكيد الساكن', 'ok'], closed: ['مغلق', ''], rejected: ['مرفوض', 'bad'] };
const HNB_MEALS = { b: 'الفطور', l: 'الغداء', d: 'العشاء' };
VIEWS['#/myhousing'] = async page => {
  const h = await db.rpc('my_housing', { p_company: S.cid }).catch(() => null);
  if (!h) return hnbNo(page);
  page.innerHTML = hnbHead('سكني', 'سكنك وبلاغات الصيانة وحافلتك ووجباتك.', h.unit ? hnbBtn('mhn', 'بلاغ صيانة', 'pri') : '')
    + `<div class="grid">${hnbKpi('السكن', h.unit ? esc(uN(h.unit.name)) : esc(tr('لست مسكّنا في سكن المنشأة')), h.unit && h.unit.location ? esc(uN(h.unit.location)) : '')}
      ${h.ride ? hnbKpi('الحافلة', esc(h.ride.route), esc(tr('الذهاب')) + ' <span class="num">' + esc(String(h.ride.go || '—').slice(0, 5)) + '</span> · ' + esc(tr('العودة')) + ' <span class="num">' + esc(String(h.ride.back || '—').slice(0, 5)) + '</span>'
        + (h.ride.dest ? ' · ' + esc(h.ride.dest) : '') + (h.ride.plate ? ' · <span class="num">' + esc(h.ride.plate) + '</span>' : '') + (h.ride.driver ? ' · ' + hnbNm(h.ride.driver) : '')) : ''}
      ${h.meals.length ? hnbKpi('الوجبات', h.meals.map(m => (m.meals || []).map(x => esc(tr(HNB_MEALS[x]))).join('، ')).join(' · '), esc(h.meals.map(m => m.provider || uN(m.name)).join('، '))) : ''}</div>
    <div class="card"><h2>${esc(tr('بلاغاتي'))}</h2>${h.tickets.length ? h.tickets.map((t, i) => `<div class="row" style="gap:6px;align-items:center;flex-wrap:wrap;border-bottom:1px solid var(--line);padding:6px 0">
      <span class="num muted">#${t.seq}</span> <b>${esc(tr(HNB_HTC[t.cat]))}</b> ${hnbSt(HNB_HTS, t.status)} <span class="small">${esc(uT(t.about))}</span>${t.done_note ? ` <span class="muted small">— ${esc(uN(t.done_note))}</span>` : ''}
      ${t.status === 'done' ? `<button type="button" class="btn sm pri" data-mhc="${i}">${esc(tr('تم الإصلاح'))}</button><button type="button" class="btn sm" data-mhr="${i}">${esc(tr('لم يُصلح'))}</button>` : ''}</div>`).join('') : `<p class="muted">${esc(tr('لا توجد بلاغات'))}</p>`}</div>`;
  hnbOn(page, 'mhn', () => modal(tr('بلاغ صيانة'), `<div class="fg">${field('النوع', `<select name="cat">${Object.keys(HNB_HTC).map(k => opt(k, tr(HNB_HTC[k]))).join('')}</select>`)}${field('الغرفة', inp('room', '', 'maxlength="40"'))}
      ${field('المشكلة', hnbArea('about', '', 3, 1000), 'wide')}<label class="row small" style="gap:6px"><input type="checkbox" name="urgent" style="width:auto"> ${esc(tr('عاجل'))}</label></div>`,
    { onOk: async f => { await db.rpc('housing_ticket_open', { p_company: S.cid, p: f }); route(); } }));
  $$('[data-mhc]', page).forEach(x => x.onclick = () => modal(tr('قيّم الإصلاح'), field('التقييم', `<select name="rating">${[5, 4, 3, 2, 1].map(n => opt(n, '★'.repeat(n))).join('')}</select>`, 'wide'),
    { onOk: async f => { await db.rpc('housing_ticket_act', { p_id: h.tickets[+x.dataset.mhc].id, p_act: 'close', p: f }); route(); } }));
  $$('[data-mhr]', page).forEach(x => x.onclick = () => modal(tr('لم يُصلح'), field('ما المشكلة الآن؟', inp('note', '', 'maxlength="300"'), 'wide'),
    { onOk: async f => { await db.rpc('housing_ticket_act', { p_id: h.tickets[+x.dataset.mhr].id, p_act: 'reopen', p: f }); route(); } }));
};
VIEWS['#/housingtix'] = async page => {
  if (!hrCan('hr_emp')) return hnbNo(page);
  const q = new URLSearchParams(location.hash.split('?')[1] || ''), stf = q.get('s') || 'live';
  const [ts, units] = await Promise.all([db.get('housing_tickets', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 3000 }), db.get('housing_units', { company_id: 'eq.' + S.cid, select: 'id,name' }), employeesMap().catch(() => ({}))]);
  const un = Object.fromEntries(units.map(u => [u.id, u.name])), em = Object.fromEntries((cache.emps || []).map(e => [e.id, e]));
  const rows = ts.filter(t => stf === 'all' || (stf === 'live' ? ['open', 'assigned', 'done'].includes(t.status) : t.status === stf)), rated = ts.filter(t => t.rating);
  page.innerHTML = hnbHead('بلاغات صيانة السكن', 'ما يبلّغ عنه الساكنون من أعطال، من التكليف إلى تأكيد الساكن وتقييمه.', hnbBtn('htx', 'تصدير وطباعة'))
    + `<div id="htbody"><div class="grid">${hnbKpi('جديدة', hnbNum(ts.filter(t => t.status === 'open').length))}${hnbKpi('قيد الإصلاح', hnbNum(ts.filter(t => t.status === 'assigned').length))}
      ${hnbKpi('عاجلة مفتوحة', hnbNum(ts.filter(t => t.urgent && ['open', 'assigned'].includes(t.status)).length))}${hnbKpi('متوسط التقييم', rated.length ? hnbNum((rated.reduce((a, t) => a + t.rating, 0) / rated.length).toFixed(1)) : '—')}</div>
    <div class="card"><select id="htsf">${[['live', 'المفتوحة'], ['open', 'الجديدة'], ['closed', 'المغلقة'], ['all', 'الكل']].map(([k, t]) => opt(k, tr(t), stf)).join('')}</select>
    <div id="htt">${tbl([{ t: 'الرقم', h: t => hnbNum(t.seq) }, { t: 'السكن', h: t => esc(un[t.unit_id] || '') + (t.room ? ' · ' + esc(t.room) : '') }, { t: 'الساكن', h: t => hnbNm((em[t.employee_id] || {}).full_name) },
      { t: 'النوع', h: t => esc(tr(HNB_HTC[t.cat])) + (t.urgent ? ' ' + hnbBdg('عاجل', 'bad') : '') }, { t: 'المشكلة', h: t => esc(uT(t.about)) }, { t: 'المنفذ', h: t => esc(uT(t.assignee) || '—') },
      { t: 'التاريخ', h: t => fdate(saT(t.created_at).slice(0, 10)) }, { t: 'الحالة', h: t => hnbSt(HNB_HTS, t.status) + (t.rating ? ' ' + '★'.repeat(t.rating) : '') }], rows, { onRow: true, empty: 'لا توجد بلاغات' })}</div></div></div>`;
  hnbExport(page, 'htx', '#htbody', 'housing-reports-' + today(), 'بلاغات صيانة السكن');
  $('#htsf', page).onchange = e => { location.hash = '#/housingtix?s=' + e.target.value; };
  bindRows($('#htt', page), rows, t => { if (!['open', 'assigned'].includes(t.status)) return;
    modal(tr('بلاغ') + ' #' + t.seq, `<p>${esc(uT(t.about))}</p><div class="fg">${field('الإجراء', `<select name="act">${opt('assign', tr('تكليف بالإصلاح'))}${opt('done', tr('أُصلح'))}${opt('reject', tr('رفض البلاغ'))}</select>`, 'wide')}
        ${field('المنفذ', inp('assignee', t.assignee || '', 'maxlength="120"'))}${field('الموعد', hnbDate('due_on', t.due_on))}${field('ما تم أو سبب الرفض', inp('note', '', 'maxlength="1000"'), 'wide')}</div>
        <p class="muted small">${esc(tr('بعد «أُصلح» يؤكد الساكن الإصلاح ويقيّمه أو يعيد فتح البلاغ.'))}</p>`,
      { onOk: async f => { await db.rpc('housing_ticket_act', { p_id: t.id, p_act: f.act, p: f }); route(); } }); });
};
VIEWS['#/housinginsp'] = async (page, arg) => {
  if (!hrCan('hr_emp')) return hnbNo(page);
  if (arg) return hnbInsp(page, arg);
  const [ov, tpl, list] = await Promise.all([db.rpc('housing_overview', { p_company: S.cid }), db.get('housing_insp_tpl', { company_id: 'eq.' + S.cid }), db.get('housing_inspections', { company_id: 'eq.' + S.cid, order: 'insp_on.desc', limit: 500 })]);
  const t = tpl[0] || { items: [] }, un = Object.fromEntries(ov.map(u => [u.id, u.name]));
  page.innerHTML = hnbHead('جولات تفتيش السكن', 'جولات دورية على السكن بقائمة منشأتك، ومحضر لكل جولة بالملاحظات والإجراءات التصحيحية.', hnbBtn('hil', 'قائمة التفتيش') + hnbBtn('hin', 'جولة جديدة', 'pri'))
    + `${t.items.length ? '' : `<div class="note">${esc(tr('أضف بنود قائمة التفتيش أولا. أي اشتراطات رسمية للسكن تُنقل من مصدرها الرسمي وتُذكر في «المصدر»؛ وعد لا يضع بنودا من عنده.'))}</div>`}
    <div class="card"><h2>${esc(tr('السكن'))}</h2>${tbl([{ t: 'السكن', h: u => esc(uN(u.name)) }, { t: 'الأسرّة', r: 1, h: u => hnbNum(u.beds) }, { t: 'الساكنون', r: 1, h: u => `<span class="num ${u.occupants > u.beds ? 'bad' : ''}">${u.occupants}</span>` },
      { t: 'آخر جولة', h: u => u.last ? fdate(u.last.on) + (u.last.status === 'draft' ? ' ' + hnbBdg('مسودة', 'wait') : '') : hnbBdg('لم يُفتش', 'wait') }, { t: 'ملاحظات آخر جولة', r: 1, h: u => u.last ? hnbNum(u.last.fails) : '—' },
      { t: 'إجراءات مفتوحة', r: 1, h: u => u.last ? `<span class="num ${u.last.open_actions ? 'bad' : ''}">${u.last.open_actions}</span>` : '—' }, { t: 'بلاغات مفتوحة', r: 1, h: u => hnbNum(u.tickets) }], ov, { page: false, empty: 'لا يوجد سكن مسجل' })}</div>
    <div class="card"><h2>${esc(tr('المحاضر'))}</h2><div id="hit">${tbl([{ t: 'التاريخ', h: i => fdate(i.insp_on) }, { t: 'السكن', h: i => esc(un[i.unit_id] || '') }, { t: 'المفتش', h: i => hnbNm(i.inspector) },
      { t: 'النتيجة', h: i => { const s = HNB.inspScore(i.results); return hnbNum(s.ok + ' / ' + s.items) + (s.fail ? ' ' + hnbBdg(s.fail + ' ' + tr('ملاحظات'), 'bad') : ''); } },
      { t: 'الحالة', h: i => i.status === 'final' ? hnbBdg('معتمد', 'ok') : hnbBdg('مسودة', 'wait') }], list, { onRow: true, empty: 'لا توجد جولات' })}</div></div>`;
  bindRows($('#hit', page), list, i => { location.hash = '#/housinginsp/' + i.id; });
  hnbOn(page, 'hil', () => modal(tr('قائمة التفتيش'), `<div class="fg">${field('البنود (سطر لكل بند)', hnbArea('items', (t.items || []).join('\n'), 12, 16000), 'wide')}
      ${field('المصدر (رابط الاشتراطات الرسمية أو «داخلي»)', inp('source', t.source || '', 'maxlength="500"'), 'wide')}</div>`,
    { onOk: async f => { await db.rpc('housing_insp_tpl_set', { p_company: S.cid, p_items: f.items.split('\n').map(x => x.trim()).filter(Boolean), p_source: blank(f.source) }); route(); } }));
  hnbOn(page, 'hin', () => !ov.length ? toast(tr('أضف وحدة سكن أولا من سكن العمال')) : modal(tr('جولة جديدة'), `<div class="fg">${field('السكن', `<select name="unit">${ov.map(u => opt(u.id, uN(u.name))).join('')}</select>`, 'wide')}${field('التاريخ', hnbDate('on', today(), 1))}</div>`,
    { onOk: async f => { const id = await db.rpc('housing_insp_start', { p_company: S.cid, p_unit: f.unit, p_on: f.on }); location.hash = '#/housinginsp/' + id; } }));
};
async function hnbInsp(page, id) {
  const [[r], [tpl], units] = await Promise.all([db.get('housing_inspections', { id: 'eq.' + id }), db.get('housing_insp_tpl', { company_id: 'eq.' + S.cid }), db.get('housing_units', { company_id: 'eq.' + S.cid, select: 'id,name,location' })]);
  if (!r) { page.innerHTML = `<div class="err">${esc(tr('غير موجود'))}</div>`; return; }
  const u = units.find(x => x.id === r.unit_id) || {}, ed = r.status === 'draft', s = HNB.inspScore(r.results);
  page.innerHTML = hnbHead('محضر تفتيش السكن', u.name + ' · ' + fdate(r.insp_on), `<a class="btn" href="#/housinginsp">${esc(tr('رجوع'))}</a>` + hnbBtn('hpx', 'تصدير وطباعة') + (ed ? hnbBtn('hps', 'حفظ') + hnbBtn('hpf', 'اعتماد المحضر', 'pri') : ''))
    + `<div id="hpbody"><div class="card"><p><b>${esc(tr('السكن'))}</b>: ${esc(uN(u.name) || '')}${u.location ? ' · ' + esc(uN(u.location)) : ''} · <b>${esc(tr('التاريخ'))}</b>: ${fdate(r.insp_on)} · <b>${esc(tr('الأسرّة'))}</b> <span class="num">${r.beds}</span> · <b>${esc(tr('الساكنون'))}</b> <span class="num ${r.occupants > r.beds ? 'bad' : ''}">${r.occupants}</span></p>
      <div class="fg">${field('المفتش', inp('inspector', r.inspector || '', 'maxlength="120"' + (ed ? '' : ' readonly')))}</div>
      ${tpl && tpl.source ? `<p class="muted small">${esc(tr('مصدر القائمة'))}: ${esc(tpl.source)}</p>` : ''}</div>
    <div class="card"><h2>${esc(tr('البنود'))} <span class="muted small num">${s.ok} / ${s.items}</span></h2><div class="tw"><table><thead><tr><th>#</th><th>${esc(tr('البند'))}</th><th>${esc(tr('مطابق'))}</th><th>${esc(tr('ملاحظة'))}</th></tr></thead><tbody>
      ${r.results.map((x, i) => `<tr><td class="num">${i + 1}</td><td>${esc(x.t)}</td><td>${ed ? `<label class="small"><input type="radio" name="ok${i}" value="true" style="width:auto"${x.ok === true ? ' checked' : ''}> ${esc(tr('نعم'))}</label> <label class="small"><input type="radio" name="ok${i}" value="false" style="width:auto"${x.ok === false ? ' checked' : ''}> ${esc(tr('لا'))}</label>`
        : x.ok ? hnbBdg('نعم', 'ok') : hnbBdg('لا', 'bad')}</td><td>${ed ? `<input data-hpn="${i}" value="${esc(x.note || '')}" maxlength="300">` : esc(uN(x.note) || '')}</td></tr>`).join('')}</tbody></table></div></div>
    <div class="card"><h2>${esc(tr('الملاحظات العامة'))}</h2>${ed ? hnbArea('findings', r.findings, 3, 3000).replace('<textarea', '<textarea id="hpfi"') : `<p>${esc(r.findings || '—')}</p>`}</div>
    <div class="card"><h2>${esc(tr('الإجراءات التصحيحية'))}</h2>${ed ? `<p class="muted small">${esc(tr('سطر لكل إجراء: الإجراء | المسؤول | التاريخ'))}</p><textarea id="hpac" rows="4" maxlength="8000">${esc(r.actions.map(a => [a.t, a.who || '', a.due || ''].join(' | ')).join('\n'))}</textarea>`
      : r.actions.length ? r.actions.map((a, i) => `<label class="row small" style="gap:6px"><input type="checkbox" data-hpa="${i}" style="width:auto"${a.done ? ' checked' : ''}> ${esc(a.t)}${a.who ? ' · ' + esc(uT(a.who)) : ''}${a.due ? ' · ' + fdate(a.due) : ''}</label>`).join('') : '<p class="muted">—</p>'}</div>
    ${r.final_name ? `<p class="muted small">${esc(tr('اعتمده'))}: <span data-nt>${esc(r.final_name)}</span> · ${esc(saT(r.final_at))}</p>` : ''}</div>`;
  hnbExport(page, 'hpx', '#hpbody', 'housing-inspection-' + r.insp_on, 'محضر تفتيش السكن');
  const collect = () => ({ inspector: ($('[name=inspector]', page) || {}).value, findings: ($('#hpfi', page) || {}).value,
    results: r.results.map((x, i) => { const c = $(`[name=ok${i}]:checked`, page); return { ok: c ? c.value : null, note: ($(`[data-hpn="${i}"]`, page) || {}).value || null }; }),
    actions: (($('#hpac', page) || {}).value || '').split('\n').map(l => l.split('|').map(x => x.trim())).filter(a => a[0]).map(a => ({ t: a[0], who: a[1] || '', due: /^\d{4}-\d{2}-\d{2}$/.test(a[2] || '') ? a[2] : null })) });
  hnbOn(page, 'hps', b => busy(b, async () => { try { await db.rpc('housing_insp_save', { p_id: r.id, p: collect() }); toast(tr('تم الحفظ')); route(); } catch (e) { toast(e.message); } }));
  hnbOn(page, 'hpf', b => busy(b, async () => { try { await db.rpc('housing_insp_save', { p_id: r.id, p: collect() }); await db.rpc('housing_insp_final', { p_id: r.id }); route(); } catch (e) { toast(e.message); } }));
  $$('[data-hpa]', page).forEach(x => x.onchange = () => db.rpc('housing_insp_action', { p_id: r.id, p_n: +x.dataset.hpa, p_done: x.checked }).catch(e => { toast(e.message); x.checked = !x.checked; }));
}
VIEWS['#/camptrans'] = async page => {
  if (!hrCan('hr_emp')) return hnbNo(page);
  const q = new URLSearchParams(location.hash.split('?')[1] || ''), mo = /^\d{4}-\d{2}$/.test(q.get('m') || '') ? q.get('m') : today().slice(0, 7);
  let r; try { r = await db.rpc('camp_month', { p_company: S.cid, p_month: mo + '-01' }); } catch (e) { page.innerHTML = hnbHead('النقل والإعاشة') + `<div class="err">${esc(e.message)}</div>`; return; }
  const [units, projects, vehicles, emps] = await Promise.all([db.get('housing_units', { company_id: 'eq.' + S.cid, select: 'id,name' }), db.get('projects', { company_id: 'eq.' + S.cid, select: 'id,name' }).catch(() => []),
    db.get('vehicles', { company_id: 'eq.' + S.cid, select: 'id,plate' }).catch(() => []), hnbEmps()]);
  const byProj = {}; r.meals.forEach(m => { const k = m.project || tr('بلا مشروع'); byProj[k] = (byProj[k] || 0) + +m.cost; });
  page.innerHTML = hnbHead('النقل والإعاشة', 'حافلات السكن إلى المواقع وركابها، وخطط الوجبات وما قُدّم منها وتكلفته في الشهر.',
      `<input type="month" id="ctm" value="${esc(mo)}" style="width:auto">` + hnbBtn('ctx', 'تصدير وطباعة') + hnbBtn('ctr', 'مسار جديد') + hnbBtn('ctp', 'خطة وجبات', 'pri'))
    + `<div id="ctbody"><div class="grid">${hnbKpi('المسارات', hnbNum(r.routes.filter(x => x.active).length))}${hnbKpi('الركاب / المقاعد', hnbNum(r.routes.reduce((a, x) => a + +x.riders, 0) + ' / ' + r.routes.filter(x => x.active).reduce((a, x) => a + +x.seats, 0)))}
      ${hnbKpi('الوجبات المقدمة', hnbNum(r.meals.reduce((a, m) => a + +m.served, 0)))}${hnbKpi('تكلفة الإعاشة', money(r.meals.reduce((a, m) => a + +m.cost, 0)))}</div>
    <div class="card"><h2>${esc(tr('مسارات النقل'))}</h2><div id="ctrt">${tbl([{ t: 'المسار', h: x => esc(uN(x.name)) + (x.active ? '' : ' ' + hnbBdg('موقوف')) }, { t: 'من', h: x => esc(uN(x.unit) || '—') }, { t: 'إلى', h: x => esc(x.dest || '—') },
      { t: 'الذهاب / العودة', h: x => hnbNum(String(x.go || '—').slice(0, 5) + ' / ' + String(x.back || '—').slice(0, 5)) }, { t: 'الحافلة', h: x => hnbNum(x.plate || '—') }, { t: 'السائق', h: x => hnbNm(x.driver) },
      { t: 'الركاب', r: 1, h: x => `<span class="num ${x.riders > x.seats ? 'bad' : ''}">${x.riders} / ${x.seats}</span>` }], r.routes, { onRow: true, empty: 'لا توجد مسارات', page: false })}</div></div>
    <div class="card"><h2>${esc(tr('خطط الوجبات'))}</h2><div id="ctmt">${tbl([{ t: 'الخطة', h: m => esc(uN(m.name)) + (m.active ? '' : ' ' + hnbBdg('موقوفة')) }, { t: 'السكن / المشروع', h: m => esc([m.unit, m.project].filter(Boolean).join(' · ') || '—') },
      { t: 'المورد', h: m => esc(m.provider || '—') }, { t: 'الوجبات', h: m => esc((m.meals || []).map(x => tr(HNB_MEALS[x])).join('، ')) }, { t: 'سعر الوجبة', r: 1, h: m => money(m.price) },
      { t: 'المخطط', r: 1, h: m => hnbNum(m.planned) }, { t: 'المقدم', r: 1, h: m => hnbNum(m.served) + ` <span class="muted small">(${m.counted_days}/${m.days} ${esc(tr('يوم'))})</span>` }, { t: 'التكلفة', r: 1, h: m => money(m.cost) }], r.meals, { onRow: true, empty: 'لا توجد خطط', page: false })}</div></div>
    <div class="card"><h2>${esc(tr('تكلفة الإعاشة حسب المشروع'))}</h2>${tbl([{ t: 'المشروع', h: x => esc(x[0]) }, { t: 'التكلفة', r: 1, h: x => money(x[1]) }], Object.entries(byProj), { page: false, search: false, empty: '—' })}</div></div>`;
  hnbExport(page, 'ctx', '#ctbody', 'transport-catering-' + mo, 'النقل والإعاشة');
  $('#ctm', page).onchange = e => { if (e.target.value) location.hash = '#/camptrans?m=' + e.target.value; };
  const sel = (name, list, v, lab) => `<select name="${name}"><option value="">—</option>${list.map(x => opt(x.id, x[lab], v || '')).join('')}</select>`;
  const routeBox = x => modal(tr(x ? x.name : 'مسار جديد'), `<div class="fg">${field('اسم المسار', inp('name', x ? x.name : '', 'required maxlength="80"'))}${field('المقاعد', inp('seats', x ? x.seats : 30, 'type="number" min="1" max="200" required'))}
      ${field('من السكن', sel('unit_id', units, x && x.unit_id, 'name'))}${field('إلى المشروع', sel('project_id', projects, x && x.project_id, 'name'))}${field('أو الموقع', inp('dest', x ? x.dest_raw || '' : '', 'maxlength="200"'))}
      ${field('الحافلة', sel('vehicle_id', vehicles, x && x.vehicle_id, 'plate'))}${field('السائق', hnbEmpSel('driver_id', emps, x && x.driver_id, '—'))}
      ${field('وقت الذهاب', inp('go_time', x && x.go_time ? String(x.go_time).slice(0, 5) : '', 'type="time"'))}${field('وقت العودة', inp('back_time', x && x.back_time ? String(x.back_time).slice(0, 5) : '', 'type="time"'))}
      ${x ? `<label class="row small" style="gap:6px"><input type="checkbox" name="active" style="width:auto"${x.active ? ' checked' : ''}> ${esc(tr('نشط'))}</label>` : ''}</div>`,
    { onOk: async f => { await db.rpc('camp_route_save', { p_company: S.cid, p: Object.assign(f, { id: x ? x.id : null, active: x ? !!f.active : true }) }); route(); } });
  hnbOn(page, 'ctr', () => routeBox(null));
  bindRows($('#ctrt', page), r.routes, async x => {
    const [[full], riders] = await Promise.all([db.get('camp_routes', { id: 'eq.' + x.id }), db.get('camp_riders', { route_id: 'eq.' + x.id, to_date: 'is.null', select: 'employee_id' })]);
    const on = new Set(riders.map(y => y.employee_id));
    const d = modal(uN(x.name), `<div class="row" style="gap:6px">${hnbBtn('cre', 'تعديل المسار')}</div><h3>${esc(tr('الركاب'))} (${on.size} / ${x.seats})</h3>${hnbChecks(emps, on, 'crr')}`,
      { ok: 'حفظ الركاب', onOk: async (f, dd) => { const n = await db.rpc('camp_riders_set', { p_route: x.id, p_emps: hnbPicked(dd, 'crr') }); toast(tr('الركاب') + ': ' + n); route(); } });
    hnbChecksBind(d); hnbOn(d, 'cre', () => routeBox(Object.assign({}, full, { dest_raw: full.dest })));
  });
  const planBox = m => modal(tr(m ? m.name : 'خطة وجبات'), `<div class="fg">${field('اسم الخطة', inp('name', m ? m.name : '', 'required maxlength="80"'))}${field('المورد', inp('provider', m ? m.provider || '' : '', 'maxlength="120"'))}
      ${field('السكن', sel('unit_id', units, m && m.unit_id, 'name'))}${field('المشروع (لتحميل التكلفة)', sel('project_id', projects, m && m.project_id, 'name'))}
      <div class="wide row" style="gap:10px">${Object.keys(HNB_MEALS).map(k => `<label class="row small" style="gap:4px"><input type="checkbox" data-cml="${k}" style="width:auto"${!m || (m.meals || []).includes(k) ? (k === 'l' || m ? ' checked' : '') : ''}> ${esc(tr(HNB_MEALS[k]))}</label>`).join('')}</div>
      ${field('سعر الوجبة', inp('price', m ? m.price : '', 'type="number" min="0" step="0.01" required'))}${field('عدد الأشخاص المخطط', inp('persons', m ? m.persons : '', 'type="number" min="0"'))}
      ${field('من', hnbDate('from_date', m ? m.from_date : today(), 1))}${field('إلى', hnbDate('to_date', m && m.to_date))}
      ${m ? `<label class="row small" style="gap:6px"><input type="checkbox" name="active" style="width:auto"${m.active ? ' checked' : ''}> ${esc(tr('نشطة'))}</label>` : ''}</div>`,
    { onOk: async (f, dd) => { await db.rpc('camp_meal_save', { p_company: S.cid, p: Object.assign(f, { id: m ? m.id : null, meals: hnbPicked(dd, 'cml'), active: m ? !!f.active : true }) }); route(); } });
  hnbOn(page, 'ctp', () => planBox(null));
  bindRows($('#ctmt', page), r.meals, async m => {
    const [[full], days] = await Promise.all([db.get('camp_meal_plans', { id: 'eq.' + m.id }), db.get('camp_meal_days', { plan_id: 'eq.' + m.id, day: 'gte.' + mo + '-01', order: 'day.desc' })]);
    const d = modal(uN(m.name), `<div class="row" style="gap:6px">${hnbBtn('cme', 'تعديل الخطة')}</div><h3>${esc(tr('الوجبات المقدمة في يوم'))}</h3><div class="fg">${field('اليوم', hnbDate('day', today() > full.from_date ? today() : full.from_date, 1))}
      ${field('عدد الوجبات المقدمة', inp('served', '', 'type="number" min="0" required'))}${field('ملاحظة', inp('note', '', 'maxlength="300"'))}</div>
      ${tbl([{ t: 'اليوم', h: x => fdate(x.day) }, { t: 'الوجبات', r: 1, h: x => hnbNum(x.served) }, { t: 'التكلفة', r: 1, h: x => money(x.served * +full.price) }, { t: 'ملاحظة', h: x => esc(uN(x.note) || '') }], days.filter(x => x.day.slice(0, 7) === mo), { page: false, search: false, empty: '—' })}`,
      { onOk: async f => { await db.rpc('camp_meal_count', { p_plan: m.id, p_day: f.day, p_served: +f.served, p_note: blank(f.note) }); toast(tr('تم الحفظ')); route(); } });
    hnbOn(d, 'cme', () => planBox(full));
  });
};

/* ---------------- 11. risk assessment per activity / site ---------------- */
const HNB_HSES = { draft: ['مسودة', 'wait'], submitted: ['بانتظار الاعتماد', 'info'], approved: ['معتمد', 'ok'], returned: ['معاد للتعديل', 'bad'], archived: ['مؤرشف (حلّت محله مراجعة)', ''] };
const hseBand = s => { const [t, c] = HNB.risk(s); return `<span class="num">${s}</span> ${hnbBdg(t, c)}`; };
VIEWS['#/hse'] = async (page, arg) => {
  if (arg) return hnbHse(page, arg);
  const rows = await db.get('hse_assess', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 2000 });
  if (!hrCan('hr_emp') && !rows.length) return hnbNo(page);
  const live = rows.filter(r => r.status !== 'archived');
  page.innerHTML = hnbHead('تقييم المخاطر لكل نشاط', 'لكل نشاط أو موقع: المخاطر ومن يتعرض لها، والاحتمال × الشدة قبل الضوابط وبعدها، ومسؤول كل ضابط إضافي وموعد المراجعة.', hnbBtn('hsx', 'تصدير وطباعة') + (hrCan('hr_emp') ? hnbBtn('hsn', 'تقييم جديد', 'pri') : ''))
    + `<div id="hsbody"><div class="grid">${hnbKpi('معتمدة', hnbNum(live.filter(r => r.status === 'approved').length))}${hnbKpi('بانتظار الاعتماد', hnbNum(live.filter(r => r.status === 'submitted').length))}
      ${hnbKpi('حان موعد مراجعتها', hnbNum(live.filter(r => r.status === 'approved' && r.review_on && r.review_on <= today()).length))}${hnbKpi('ضوابط إضافية لم تُنفذ', hnbNum(live.filter(r => r.status === 'approved').reduce((a, r) => a + HNB.hseMax(r.hazards).open, 0)))}</div>
    <div class="card"><div id="hst">${tbl([{ t: 'الرقم', h: r => hnbNum(r.seq) }, { t: 'النشاط', h: r => esc(uN(r.activity)) }, { t: 'الموقع', h: r => esc(r.site || '—') }, { t: 'التاريخ', h: r => fdate(r.assessed_on) },
      { t: 'أعلى خطر', h: r => hseBand(HNB.hseMax(r.hazards).init) }, { t: 'أعلى خطر متبقٍ', h: r => hseBand(HNB.hseMax(r.hazards).res) },
      { t: 'المراجعة', h: r => r.review_on ? `<span class="${r.status === 'approved' && r.review_on <= today() ? 'bad' : ''}">${fdate(r.review_on)}</span>` : '—' }, { t: 'الحالة', h: r => hnbSt(HNB_HSES, r.status) }], rows, { onRow: true, empty: 'لا توجد تقييمات' })}</div></div>
    <p class="muted small">${esc(tr('الدرجة = الاحتمال × الشدة (1–5): 15 فأكثر حرج، 10–14 عالٍ، 5–9 متوسط، أقل من 5 منخفض، وهي درجات سجل المخاطر في وعد. لا يُعتمد تقييم فيه خطر متبقٍ حرج.'))}</p></div>`;
  hnbExport(page, 'hsx', '#hsbody', 'risk-assessments-' + today(), 'تقييم المخاطر لكل نشاط');
  bindRows($('#hst', page), rows, r => { location.hash = '#/hse/' + r.id; });
  hnbOn(page, 'hsn', () => hnbHseHead(null));
};
async function hnbHseHead(r) {
  const [brs, deps, projects] = await Promise.all([db.get('branches', { company_id: 'eq.' + S.cid, select: 'id,name' }).catch(() => []), db.get('departments', { company_id: 'eq.' + S.cid, select: 'id,name' }).catch(() => []),
    db.get('projects', { company_id: 'eq.' + S.cid, select: 'id,name' }).catch(() => [])]);
  const sel = (name, list, v) => `<select name="${name}"><option value="">—</option>${list.map(x => opt(x.id, uN(x.name), v || '')).join('')}</select>`;
  modal(tr(r ? 'بيانات التقييم' : 'تقييم جديد'), `<div class="fg">${field('النشاط', inp('activity', r ? r.activity : '', 'required maxlength="200"'), 'wide')}${field('الموقع', inp('site', r ? r.site || '' : '', 'maxlength="200"'))}
      ${field('المشروع', sel('project_id', projects, r && r.project_id))}${field('الفرع', sel('branch_id', brs, r && r.branch_id))}${field('القسم', sel('dept_id', deps, r && r.dept_id))}
      ${field('تاريخ التقييم', hnbDate('assessed_on', r ? r.assessed_on : today(), 1))}${field('موعد المراجعة', hnbDate('review_on', r && r.review_on))}${field('فريق التقييم', inp('team', r ? r.team || '' : '', 'maxlength="500"'), 'wide')}
      ${field('ملاحظات', hnbArea('note', r && r.note, 2, 2000), 'wide')}</div>`,
    { onOk: async f => { const id = await db.rpc('hse_save', { p_company: S.cid, p: Object.assign(f, { id: r ? r.id : null, hazards: r ? r.hazards : [] }) }); location.hash = '#/hse/' + id; route(); } });
}
async function hnbHse(page, id) {
  const [r] = await db.get('hse_assess', { id: 'eq.' + id });
  if (!r) { page.innerHTML = `<div class="err">${esc(tr('غير موجود'))}</div>`; return; }
  const ed = ['draft', 'returned'].includes(r.status), hz = r.hazards || [], mx = HNB.hseMax(hz);
  const save = async list => { await db.rpc('hse_save', { p_company: S.cid, p: { id: r.id, activity: r.activity, site: r.site, project_id: r.project_id, branch_id: r.branch_id, dept_id: r.dept_id, assessed_on: r.assessed_on, review_on: r.review_on, team: r.team, note: r.note, hazards: list } }); route(); };
  page.innerHTML = hnbHead(tr('تقييم مخاطر') + ' ' + r.seq + ': ' + r.activity, (r.site ? r.site + ' · ' : '') + fdate(r.assessed_on), `<a class="btn" href="#/hse">${esc(tr('رجوع'))}</a>` + hnbBtn('hex', 'تصدير وطباعة')
      + (ed ? hnbBtn('heh', 'بيانات التقييم') + hnbBtn('hea', 'إضافة خطر') + hnbBtn('hes', 'رفع للاعتماد', 'pri') : '') + (r.status === 'submitted' ? hnbBtn('hep', 'اعتماد', 'pri') + hnbBtn('her', 'إعادة للتعديل') : '') + (r.status === 'approved' ? hnbBtn('hev', 'مراجعة جديدة') : ''))
    + `<div id="hebody">${r.status === 'returned' && r.return_note ? `<div class="note">${esc(tr('أُعيد للتعديل'))}: ${esc(r.return_note)}</div>` : ''}
    <div class="grid">${hnbKpi('الحالة', hnbSt(HNB_HSES, r.status))}${hnbKpi('أعلى خطر', hseBand(mx.init))}${hnbKpi('أعلى خطر متبقٍ', hseBand(mx.res))}${hnbKpi('موعد المراجعة', r.review_on ? fdate(r.review_on) : '—')}</div>
    <div class="card"><div id="het">${tbl([{ t: '#', h: h => hnbNum(hz.indexOf(h) + 1) }, { t: 'الخطر', h: h => esc(h.hazard) }, { t: 'من يتعرض له', h: h => esc(uT(h.who) || '') },
      { t: 'قبل', h: h => hseBand(HNB.score(h, false)) }, { t: 'الضوابط الحالية', h: h => esc(h.controls || '') }, { t: 'ضوابط إضافية', h: h => esc(h.more || '') + (h.more ? (h.done ? ' ' + hnbBdg('نُفذ', 'ok') : h.due ? ' · ' + fdate(h.due) : '') : '') },
      { t: 'المسؤول', h: h => esc(h.owner || '') }, { t: 'بعد', h: h => h.l2 && h.s2 ? hseBand(HNB.score(h, true)) : '—' }], hz, { onRow: ed || r.status === 'approved', page: false, empty: 'أضف المخاطر' })}</div></div>
    <p class="muted small">${esc(tr('فريق التقييم'))}: ${esc(r.team || '—')} · ${esc(tr('أعدّه'))}: ${hnbNm(r.created_name)}${r.approved_name ? ' · ' + esc(tr('اعتمده')) + ': ' + hnbNm(r.approved_name) : ''}</p></div>`;
  hnbExport(page, 'hex', '#hebody', 'risk-assessment-' + r.seq, tr('تقييم مخاطر') + ' ' + r.activity);
  const n15 = 'type="number" min="1" max="5"';
  const hzBox = (h, i) => modal(tr(h ? 'تعديل خطر' : 'إضافة خطر'), `<div class="fg">${field('الخطر', inp('hazard', h ? h.hazard : '', 'required maxlength="300"'), 'wide')}${field('من يتعرض له', inp('who', h ? h.who : '', 'maxlength="200"'), 'wide')}
      ${field('الاحتمال (1–5)', inp('l', h ? h.l : 3, n15 + ' required'))}${field('الشدة (1–5)', inp('s', h ? h.s : 3, n15 + ' required'))}${field('الضوابط الحالية', hnbArea('controls', h && h.controls, 2), 'wide')}
      ${field('ضوابط إضافية', hnbArea('more', h && h.more, 2), 'wide')}${field('المسؤول', inp('owner', h ? h.owner : '', 'maxlength="120"'))}${field('الموعد', hnbDate('due', h && h.due))}
      ${field('الاحتمال بعد الضوابط', inp('l2', h && h.l2 || '', n15))}${field('الشدة بعد الضوابط', inp('s2', h && h.s2 || '', n15))}</div>${h ? hnbBtn('hzd', 'حذف الخطر من المسودة') : ''}`,
    { onOk: async f => { const x = Object.assign({}, f, { l: +f.l, s: +f.s, l2: f.l2 ? +f.l2 : null, s2: f.s2 ? +f.s2 : null, done: h ? !!h.done : false }); const list = hz.slice(); if (h) list[i] = x; else list.push(x); await save(list); } });
  hnbOn(page, 'heh', () => hnbHseHead(r));
  hnbOn(page, 'hea', () => hzBox(null));
  bindRows($('#het', page), hz, h => { const i = hz.indexOf(h);
    if (ed) { const d = hzBox(h, i); hnbOn(d, 'hzd', b => busy(b, async () => { const list = hz.slice(); list.splice(i, 1); d.close(); await save(list); })); return; }
    if (h.more) modal(h.hazard, `<p>${esc(h.more)}</p>`, { ok: h.done ? 'إلغاء التنفيذ' : 'نُفذ الضابط', onOk: async () => { await db.rpc('hse_done', { p_id: r.id, p_n: i, p_done: !h.done }); route(); } }); });
  const act = (a, b, note) => busy(b, async () => { try { await db.rpc('hse_act', { p_id: r.id, p_act: a, p_note: note || null }); route(); } catch (e) { toast(e.message); } });
  hnbOn(page, 'hes', b => act('submit', b)); hnbOn(page, 'hep', b => act('approve', b));
  hnbOn(page, 'her', () => modal(tr('إعادة للتعديل'), field('السبب', inp('note', '', 'required maxlength="1000"'), 'wide'), { onOk: async f => { await db.rpc('hse_act', { p_id: r.id, p_act: 'return', p_note: f.note }); route(); } }));
  hnbOn(page, 'hev', b => busy(b, async () => { try { const nid = await db.rpc('hse_review', { p_id: r.id }); location.hash = '#/hse/' + nid; } catch (e) { toast(e.message); } }));
}
