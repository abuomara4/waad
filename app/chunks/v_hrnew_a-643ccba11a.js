void 'v';   // not strict, as inside the page
'use strict';
/* ===== 0319 «غير موجودة» HR part A — the screens (loaded on first visit, build.py LAZY_VIEWS; menu in hrna.js, figures in hrnapure.js) ===== */
const hnaNo = page => { page.innerHTML = `<div class="err">${esc(tr('غير مصرح'))}</div>`; };
const hnaHead = (t, sub, right) => `<div class="head"><div><h1>${esc(tr(t))}</h1>${sub ? `<div class="muted">${esc(tr(sub))}</div>` : ''}</div><div class="row" style="gap:6px;flex-wrap:wrap">${right || ''}</div></div>`;
const hnaBtn = (id, t, cls) => `<button type="button" class="btn ${cls || ''}" id="${id}">${esc(tr(t))}</button>`;
const hnaOn = (page, id, fn) => { const b = $('#' + id, page); if (b) b.onclick = () => fn(b); };
const hnaKpi = (t, v, sub) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v">${v}</div>${sub ? `<div class="muted small">${sub}</div>` : ''}</div>`;
const hnaNum = v => `<span class="num">${esc(String(v == null ? '—' : v))}</span>`;
const hnaPct = (a, b) => b ? Math.round(a * 100 / b) : 0;
const hnaBar = p => `<div style="height:8px;background:var(--line);border-radius:4px;overflow:hidden;min-width:90px"><div style="height:100%;width:${Math.max(0, Math.min(100, p))}%;background:${p >= 80 ? 'var(--ok,#2e7d32)' : p >= 50 ? 'var(--brand-blue,#217FE1)' : 'var(--bad)'}"></div></div>`;
const hnaMins = m => { m = Math.round(+m || 0); return m ? `<span class="num">${Math.floor(m / 60)}:${String(m % 60).padStart(2, '0')}</span>` : '—'; };
const hnaExport = (page, id, box, name, title) => hnaOn(page, id, () => exportMenu($(box, page), name, tr(title)));

/* ---------------- 1. org structure copies and restructuring drafts ---------------- */
VIEWS['#/orgplan'] = async (page, arg) => {
  if (!isHR()) return hnaNo(page);
  const deps = await db.get('departments', { company_id: 'eq.' + S.cid, order: 'name' });
  if (arg) return hnaPlan(page, arg, deps);
  const plans = await db.get('org_plans', { company_id: 'eq.' + S.cid, select: 'id,kind,name,as_of,status,created_name,created_at,applied_at', order: 'created_at.desc' }).catch(() => []);
  const st = { open: ['مفتوحة', 'info'], applied: ['مطبقة', 'ok'], archived: ['مؤرشفة', ''] };
  const cols = [{ t: 'الاسم', h: p => esc(uN(p.name)) }, { t: 'التاريخ', h: p => fdate(p.as_of) }, { t: 'أنشأها', h: p => `<span data-nt>${esc(p.created_name || '')}</span>` }];
  page.innerHTML = hnaHead('نسخ الهيكل وإعادة الهيكلة', 'احفظ نسخة مؤرخة من الهيكل، وجرّب هيكلا جديدا وقارن أثره على المناصب والتكلفة قبل اعتماده.', hnaBtn('ops', 'نسخة من الهيكل الآن') + hnaBtn('opd', 'مسودة إعادة هيكلة', 'pri'))
    + `<div class="card"><h2>${esc(tr('مسودات إعادة الهيكلة'))}</h2><div id="opdt">${tbl(cols.concat([{ t: 'الحالة', h: p => `<span class="badge ${st[p.status][1]}">${esc(tr(st[p.status][0]))}</span>` }]), plans.filter(p => p.kind === 'draft'), { onRow: true, empty: 'لا توجد مسودات' })}</div></div>
    <div class="card"><h2>${esc(tr('نسخ الهيكل المؤرخة'))}</h2><div id="opst">${tbl(cols, plans.filter(p => p.kind === 'snapshot'), { onRow: true, empty: 'لا توجد نسخ' })}</div></div>
    <p class="muted small">${esc(tr('تُحفظ نسخة تلقائيا قبل تطبيق أي مسودة. التطبيق يغيّر المدير المباشر والقسم والمسمى فقط؛ الرواتب تمر بمراجعة الرواتب، والمغادرون بإجراءات نهاية الخدمة.'))}</p>`;
  bindRows($('#opdt', page), plans.filter(p => p.kind === 'draft'), p => location.hash = '#/orgplan/' + p.id);
  bindRows($('#opst', page), plans.filter(p => p.kind === 'snapshot'), p => location.hash = '#/orgplan/' + p.id);
  hnaOn(page, 'ops', () => modal(tr('نسخة من الهيكل الآن'), field('الاسم', inp('n', tr('نسخة الهيكل') + ' ' + today(), 'required maxlength="120"'), 'wide'),
    { onOk: async f => { const id = await db.rpc('org_plan_take', { p_company: S.cid, p_name: f.n }); location.hash = '#/orgplan/' + id; } }));
  hnaOn(page, 'opd', () => modal(tr('مسودة إعادة هيكلة'), `<div class="fg">${field('الاسم', inp('n', tr('إعادة هيكلة') + ' ' + today().slice(0, 4), 'required maxlength="120"'), 'wide')}
      ${field('تبدأ من', `<select name="from"><option value="">${esc(tr('الهيكل الحالي'))}</option>${plans.map(p => opt(p.id, uN(p.name) + ' · ' + p.as_of)).join('')}</select>`, 'wide')}</div>`,
    { onOk: async f => { const id = await db.rpc('org_plan_draft', { p_company: S.cid, p_name: f.n, p_from: f.from || null }); location.hash = '#/orgplan/' + id; } }));
};
async function hnaPlan(page, id, deps) {
  const [[p], cur] = await Promise.all([db.get('org_plans', { id: 'eq.' + id }), db.rpc('org_plan_current', { p_company: S.cid })]);
  if (!p) { page.innerHTML = `<div class="err">${esc(tr('غير موجود'))}</div>`; return; }
  const dn = Object.fromEntries(deps.map(d => [d.id, (LANG === 'en' && d.name_en) || uN(d.name)])), draft = p.kind === 'draft', edit = draft && p.status === 'open';
  let rows = p.rows || [], vac = p.vacancies || [];
  const draw = () => {
    const nm = Object.fromEntries(rows.concat(cur).map(r => [r.id, r.name]));
    // a copy is compared with today's structure (what changed since); a draft is compared with today's structure (what it would change)
    const d = draft ? HNA.orgDiff(cur, rows, vac) : HNA.orgDiff(rows, cur, []);
    const sign = v => (v > 0 ? '+' : '') + money(v);
    page.innerHTML = hnaHead(p.name, (draft ? tr('مسودة إعادة هيكلة') : tr('نسخة مؤرخة من الهيكل')) + ' · ' + fdate(p.as_of),
      `<a class="btn" href="#/orgplan">${esc(tr('رجوع'))}</a>` + hnaBtn('opx', 'تصدير وطباعة') + (edit ? hnaBtn('opv', 'إضافة شاغر') + hnaBtn('opa', 'اعتماد وتطبيق', 'pri') + hnaBtn('opz', 'أرشفة') : ''))
      + `<div id="opbody"><div class="grid">${hnaKpi(draft ? 'الموظفون الآن ← بعد' : 'في النسخة ← الآن', hnaNum(d.before.n) + ' ← ' + hnaNum(d.after.n))}
        ${hnaKpi('التكلفة الشهرية', money(d.before.cost) + ' ← ' + money(d.after.cost), esc(tr('الفرق السنوي')) + ': <b class="num">' + sign(d.yearly) + '</b>')}
        ${hnaKpi('تغيير المدير أو القسم', hnaNum(d.moved.length), esc(tr('تغيير المسمى')) + ' ' + hnaNum(d.titles.length) + ' · ' + esc(tr('تغيير التكلفة')) + ' ' + hnaNum(d.costs.length))}
        ${hnaKpi(draft ? 'يغادرون الهيكل' : 'غادروا منذ النسخة', hnaNum(d.leaving.length), draft ? esc(tr('شواغر جديدة')) + ' ' + hnaNum(d.vacancies) : esc(tr('التحقوا بعدها')) + ' ' + hnaNum(d.joined.length))}
        ${hnaKpi('المدراء ومتوسط من يتبعهم', hnaNum(d.shape.before.managers) + ' / ' + hnaNum(d.shape.before.span) + ' ← ' + hnaNum(d.shape.after.managers) + ' / ' + hnaNum(d.shape.after.span), esc(tr('المستويات')) + ' ' + hnaNum(d.shape.before.depth) + ' ← ' + hnaNum(d.shape.after.depth))}</div>
      <div class="card"><h2>${esc(tr('الأثر على الأقسام'))}</h2>${tbl([{ t: 'القسم', h: x => esc(dn[x.dept] || tr('بلا قسم')) }, { t: 'العدد قبل', r: 1, h: x => hnaNum(x.n0) }, { t: 'العدد بعد', r: 1, h: x => hnaNum(x.n1) + (x.vac ? ` <span class="small muted">(${esc(tr('منها شواغر'))} ${x.vac})</span>` : '') },
        { t: 'التكلفة قبل', r: 1, h: x => money(x.c0) }, { t: 'التكلفة بعد', r: 1, h: x => money(x.c1) }, { t: 'الفرق', r: 1, h: x => `<span class="num ${x.c1 > x.c0 ? 'bad' : ''}">${sign(x.c1 - x.c0)}</span>` }], d.depts, { page: false, search: false })}</div>
      ${d.moved.length || d.titles.length || d.costs.length || d.leaving.length ? `<div class="card"><h2>${esc(tr('التغييرات'))}</h2>${tbl([{ t: 'الموظف', h: x => `<span data-nt>${esc(x.name || '')}</span>` }, { t: 'التغيير', h: x => x.txt }],
        d.moved.map(x => ({ name: x.name, txt: esc(tr('المدير')) + ': <span data-nt>' + esc(nm[x.from.mgr] || '—') + '</span> ← <span data-nt>' + esc(nm[x.to.mgr] || '—') + '</span> · ' + esc(tr('القسم')) + ': ' + esc(dn[x.from.dept] || '—') + ' ← ' + esc(dn[x.to.dept] || '—') }))
          .concat(d.titles.map(x => ({ name: x.name, txt: esc(tr('المسمى')) + ': ' + esc(x.from) + ' ← ' + esc(x.to) })), d.costs.map(x => ({ name: x.name, txt: esc(tr('التكلفة الشهرية')) + ': ' + money(x.from) + ' ← ' + money(x.to) })),
            d.leaving.map(x => ({ name: x.name, txt: `<span class="bad">${esc(tr(draft ? 'يغادر الهيكل' : 'غادر'))}</span>` }))), { empty: '—' })}</div>` : ''}
      ${vac.length ? `<div class="card"><h2>${esc(tr('الشواغر الجديدة'))}</h2><div id="opvt">${tbl([{ t: 'المسمى', h: v => esc(uT(v.title)) }, { t: 'القسم', h: v => esc(dn[v.dept] || '—') }, { t: 'العدد', r: 1, h: v => hnaNum(v.n || 1) }, { t: 'التكلفة الشهرية لكل شاغر', r: 1, h: v => money(v.cost) }], vac, { onRow: edit, page: false, search: false })}</div></div>` : ''}
      <div class="card"><h2>${esc(tr(draft ? 'الهيكل المقترح' : 'الهيكل في النسخة'))}</h2>${edit ? `<p class="muted small">${esc(tr('اضغط على الموظف لتغيير مديره أو قسمه أو مسماه أو تكلفته، أو لإخراجه من الهيكل. يُحفظ كل تغيير في المسودة فورا.'))}</p>` : ''}<div id="oprt">${tbl([
        { t: 'الرقم', h: r => hnaNum(r.no) }, { t: 'الموظف', h: r => `<span data-nt>${esc(r.name)}</span>` + (r.out ? ` <span class="badge bad">${esc(tr('يغادر الهيكل'))}</span>` : '') }, { t: 'المسمى', h: r => esc(uT(r.title) || '') },
        { t: 'القسم', h: r => esc(dn[r.dept] || '—') }, { t: 'المدير المباشر', h: r => `<span data-nt>${esc(nm[r.mgr] || '—')}</span>` }, { t: 'التكلفة الشهرية', r: 1, h: r => money(r.cost) }], rows, { onRow: edit, empty: 'لا يوجد موظفون' })}</div></div></div>`;
    hnaExport(page, 'opx', '#opbody', 'org-' + p.as_of, p.name);
    if (!edit) return;
    const save = async () => { await db.rpc('org_plan_save', { p_id: p.id, p_rows: rows, p_vac: vac, p_name: null }); draw(); };
    bindRows($('#oprt', page), rows, r => { const live = rows.filter(x => !x.out && x.id !== r.id);
      modal(uN(r.name), `<div class="fg">${field('المدير المباشر', `<select name="mgr"><option value="">— ${esc(tr('أعلى الهيكل'))}</option>${live.map(x => opt(x.id, uN(x.name) + ' (' + x.no + ')', r.mgr || '')).join('')}</select>`, 'wide')}
        ${field('القسم', `<select name="dept"><option value="">—</option>${deps.map(x => opt(x.id, dn[x.id], r.dept || '')).join('')}</select>`)}${field('المسمى', inp('title', r.title || '', 'maxlength="150"'))}
        ${field('التكلفة الشهرية', inp('cost', r.cost, 'type="number" min="0" step="0.01"'))}<label class="row small" style="gap:6px"><input type="checkbox" name="out"${r.out ? ' checked' : ''}> ${esc(tr('يغادر الهيكل'))}</label></div>`,
      { onOk: async f => { const old = Object.assign({}, r); Object.assign(r, { mgr: f.mgr || null, dept: f.dept || null, title: f.title || '', cost: +f.cost || 0, out: !!f.out });
        const c = HNA.orgCircle(rows); if (c) { Object.assign(r, old); throw new Error(tr('تسلسل دائري عند') + ' ' + c.name); }
        try { await save(); } catch (e) { Object.assign(r, old); throw e; } } }); });
    const vBox = v => modal(tr(v ? 'تعديل شاغر' : 'إضافة شاغر'), `<div class="fg">${field('المسمى', inp('title', v ? v.title : '', 'required maxlength="150"'))}${field('القسم', `<select name="dept"><option value="">—</option>${deps.map(x => opt(x.id, dn[x.id], v ? v.dept || '' : '')).join('')}</select>`)}
        ${field('العدد', inp('n', v ? v.n || 1 : 1, 'type="number" min="0" max="999"'))}${field('التكلفة الشهرية لكل شاغر', inp('cost', v ? v.cost : '', 'type="number" min="0" step="0.01" required'))}<p class="muted small wide">${esc(tr('العدد صفر يحذف الشاغر.'))}</p></div>`,
      { onOk: async f => { const x = { title: f.title, dept: f.dept || null, n: +f.n || 0, cost: +f.cost || 0 };
        if (v) { const i = vac.indexOf(v); if (x.n) vac[i] = x; else vac.splice(i, 1); } else if (x.n) vac.push(x); await save(); } });
    hnaOn(page, 'opv', () => vBox(null));
    if ($('#opvt', page)) bindRows($('#opvt', page), vac, vBox);
    hnaOn(page, 'opa', async b => { if (!has('owner', 'admin')) { toast(tr('يعتمد إعادة الهيكلة المالك أو مدير النظام')); return; }
      if (!await confirmBox(tr('اعتماد وتطبيق'), tr('يُحفظ الهيكل الحالي نسخة، ثم يتغير المدير المباشر والقسم والمسمى لمن تغيّروا في المسودة. لا تتغير الرواتب ولا تنتهي خدمة أحد.'), tr('تطبيق'))) return;
      busy(b, async () => { try { const r = await db.rpc('org_plan_apply', { p_id: p.id }); cache.emps = null;
        toast(tr('طُبّقت المسودة') + ': ' + r.changed); location.hash = '#/orgplan'; } catch (e) { toast(e.message); } }); });
    hnaOn(page, 'opz', b => busy(b, async () => { await db.rpc('org_plan_archive', { p_id: p.id }); location.hash = '#/orgplan'; }));
  };
  draw();
}

/* ---------------- 2. payslips from the company's own mailbox ---------------- */
// a payslip sheet for one line (same figures as the payslip in «قسائم الراتب»)
const HNA_ADD = [['basic', 'الراتب الأساسي'], ['housing', 'بدل السكن'], ['transport', 'بدل النقل'], ['allowances', 'بدلات أخرى'], ['arrears', 'مستحقات الشهر السابق'], ['overtime', 'العمل الإضافي'], ['bonus', 'مكافأة']];
const hnaGross = l => (+l.gross || 0) + (+l.arrears || 0) + (+l.overtime || 0) + (+l.bonus || 0);
const HNA_DED = [['gosi', 'التأمينات الاجتماعية'], ['absence', 'الغياب'], ['att_absence', 'غياب الحضور'], ['late_deduction', 'التأخير'], ['sick_deduction', 'حسم الإجازة المرضية'], ['deductions', 'حسميات'], ['penalty_fine', 'الجزاءات'], ['damages', 'التلفيات'], ['advance', 'سلفة']];
function hnaSlip(l, r, run) {
  const row = (t, v, neg) => +v ? `<tr><td>${esc(tr(t))}</td><td class="r num">${neg ? '−' : ''}${money(v)}</td></tr>` : '';
  const div = document.createElement('div');
  div.innerHTML = `<p><b data-nt>${esc(r.name)}</b> <span class="num muted">${esc(r.no)}</span> · ${esc(tr('قسيمة راتب'))} <span class="num">${run.month}/${run.year}</span></p><div class="tw"><table><tbody>
    ${HNA_ADD.map(([k, t]) => row(t, l[k])).join('')}${HNA_DED.map(([k, t]) => row(t, l[k], 1)).join('')}${row('حسميات أخرى', HNA.r2(hnaGross(l) - +l.net - HNA_DED.reduce((a, [k]) => a + (+l[k] || 0), 0)), 1)}</tbody><tfoot><tr><td>${esc(tr('الصافي'))}</td><td class="r num">${money(l.net)}</td></tr></tfoot></table></div>`;
  return div;
}
VIEWS['#/payslipmail'] = async (page, arg) => {
  if (!(has('owner', 'admin', 'hr', 'finance') || hrCan('hr_pay'))) return hnaNo(page);
  if (!arg) { location.hash = '#/payroll'; return; }
  const [d, lines] = await Promise.all([db.rpc('payslip_mail_list', { p_run: arg }), db.get('payroll_lines', { run_id: 'eq.' + arg }).catch(() => [])]);
  const lm = Object.fromEntries(lines.map(l => [l.employee_id, l])), rows = d.rows, co = (S.company || {}).name || '';
  rows.forEach(r => { if (r.held) r.email = ''; });   // 0358: an address nobody confirmed yet
  const withMail = rows.filter(r => r.email), sent = rows.filter(r => r.sent_at).length;
  const mail = r => { const l = lm[r.emp] || r, tot = hnaGross(l), ded = HNA.r2(tot - +l.net);
    const body = [tr('السلام عليكم') + ' ' + r.name, '', tr('قسيمة راتب') + ' ' + d.month + '/' + d.year, tr('الإجمالي') + ': ' + moneyN(tot),
      tr('الاستقطاعات') + ': ' + moneyN(ded), tr('الصافي') + ': ' + moneyN(l.net), '', tr('القسيمة كاملة في وعد: قسائم الراتب. ملف PDF مرفق إن طلبته.'), '', co].join('\n');
    return 'mailto:' + encodeURIComponent(r.email) + '?subject=' + encodeURIComponent(tr('قسيمة راتب') + ' ' + d.month + '/' + d.year + ' · ' + co) + '&body=' + encodeURIComponent(body); };
  // 0337: sent by the notify job from the company's own tested mailbox, each with its PDF; without it a ready message per employee as before
  const [mb] = await db.get('company_mail_out', { company_id: 'eq.' + S.cid, select: 'email,enabled,status' }).catch(() => []), mbOk = !!(mb && mb.enabled && mb.status === 'ok'), co0 = S.company || {};
  const stOf = r => r.channel === 'mail' ? (r.failed ? `<span class="badge bad">${esc(tr('تعذر الإرسال'))}</span>` : r.delivered_at ? `<span class="badge ok">${esc(tr('وصلت'))} ${fdate(r.delivered_at)}</span>` : `<span class="badge wait">${esc(tr('بانتظار الإرسال'))}</span>`)
    : r.sent_at ? `<span class="badge ok">${fdate(r.sent_at)}</span>` : '—';
  page.innerHTML = hnaHead('إرسال القسائم بالبريد', mbOk ? 'تُرسل القسائم من بريد المنشأة نفسه، ومع كل رسالة ملف PDF للقسيمة. تخرج خلال دقائق.' : 'تُفتح رسالة جاهزة لكل موظف في برنامج البريد على جهازك فتخرج من بريد المنشأة نفسها، ومعها ملف PDF للقسيمة إن احتجته.',
      `<a class="btn" href="#/payroll/${esc(arg)}">${esc(tr('رجوع'))}</a>` + hnaBtn('psz', 'تنزيل كل القسائم PDF') + (mbOk ? hnaBtn('psm', 'إرسال الكل من بريد المنشأة', 'pri') : ''))
    + `<div class="grid">${hnaKpi('في المسير', hnaNum(rows.length))}${hnaKpi('لهم بريد', hnaNum(withMail.length), rows.length - withMail.length ? esc(tr('بلا بريد')) + ' ' + hnaNum(rows.length - withMail.length) : '')}${hnaKpi('أُرسلت', hnaNum(sent) + ' / ' + hnaNum(withMail.length))}</div>
    <div class="card" id="pslt">${tbl([{ t: 'الموظف', h: r => `<span data-nt>${esc(r.name)}</span> <span class="num muted small">${esc(r.no)}</span>` }, { t: 'البريد', h: r => r.held ? `<a class="badge wait" href="#/mailholds">${esc(tr('ينتظر تأكيد البريد'))}</a>` : r.email ? `<span dir="ltr">${esc(r.email)}</span>` : `<span class="muted">${esc(tr('لا يوجد'))}</span>` },
      { t: 'الصافي', r: 1, h: r => money(r.net) }, { t: 'أُرسلت', h: r => stOf(r) },
      { t: '', h: r => (r.email ? `<a class="btn sm${r.sent_at ? '' : ' pri'}" data-ml="${esc(r.emp)}" href="${esc(mail(r))}">${esc(tr('رسالة'))}</a> ` : '') + `<button type="button" class="btn sm" data-pdf="${esc(r.emp)}">PDF</button>` }], rows, { empty: 'لا توجد قسائم' })}</div>
    ${mbOk ? `<p class="muted small">${esc(tr('يُرسل من'))} <span dir="ltr">${esc(mb.email)}</span>. ${esc(tr('البريد من حقل «البريد الشخصي» في ملف الموظف.'))}</p>`
      : `<p class="muted small">${esc(tr('للإرسال الآلي من بريد منشأتكم اربطه من الإعدادات ← الرسائل الخارجية من بريد منشأتك.'))} ${has('owner', 'admin') ? `<a href="#/settings">${esc(tr('الإعدادات'))}</a>` : ''} ${esc(tr('البريد من حقل «البريد الشخصي» في ملف الموظف.'))}</p>`}
    ${has('owner', 'admin', 'hr') ? `<label class="row small" style="gap:6px"><input type="checkbox" id="psa" style="width:auto"${co0.payslip_auto_mail ? ' checked' : ''}${mbOk || co0.payslip_auto_mail ? '' : ' disabled'}> ${esc(tr('إرسال القسائم تلقائيا عند الاعتماد النهائي للمسير'))}</label>` : ''}`;
  hnaOn(page, 'psm', b => busy(b, async () => { try { const n = await db.rpc('payslip_mail_queue', { p_run: arg }); toast(n ? tr('في قائمة الإرسال') + ': ' + n : tr('لا قسائم جديدة للإرسال')); route(); } catch (e) { toast(e.message); } }));
  if ($('#psa', page)) $('#psa', page).onchange = async ev => { try { await db.rpc('payslip_auto_set', { p_company: S.cid, p_on: ev.target.checked }); co0.payslip_auto_mail = ev.target.checked; toast(tr('تم الحفظ')); } catch (e) { ev.target.checked = !ev.target.checked; toast(e.message); } };
  const rm = Object.fromEntries(rows.map(r => [r.emp, r]));
  $$('[data-ml]', page).forEach(a => a.addEventListener('click', () => {
    db.rpc('payslip_mail_mark', { p_run: arg, p_emps: [a.dataset.ml] }).then(() => { const r = rm[a.dataset.ml]; if (r && !r.sent_at) { r.sent_at = new Date().toISOString(); a.classList.remove('pri'); } }).catch(() => {}); }));
  $$('[data-pdf]', page).forEach(b => b.onclick = () => { const r = rm[b.dataset.pdf], l = lm[b.dataset.pdf]; if (!l) return;
    accessNote('payslip', { emp: r.emp, ref: arg }); busy(b, () => pdfSave(docSheet(hnaSlip(l, r, d), tr('قسيمة راتب')), 'payslip-' + r.no + '-' + d.year + '-' + d.month)); });
  hnaOn(page, 'psz', b => busy(b, async () => { const list = rows.filter(r => lm[r.emp]);
    if (list.length > 300) { toast(tr('الملف حتى 300 قسيمة؛ نزّل قسائم الأقسام من ملف كل موظف')); return; }
    accessNote('export', { ref: 'payslips', label: tr('قسائم الراتب') });
    await pdfSave(list.map(r => docSheet(hnaSlip(lm[r.emp], r, d), tr('قسيمة راتب'))), 'payslips-' + d.year + '-' + d.month); }));
};

/* ---------------- 4. housing in kind in the GOSI base ---------------- */
VIEWS['#/inkind'] = async (page) => {
  if (!(has('owner', 'admin', 'hr', 'finance') || hrCan('hr_pay'))) return hnaNo(page);
  const d = await db.rpc('housing_inkind_list', { p_company: S.cid }), edit = has('owner', 'admin', 'hr') || hrCan('hr_pay_prep'), on = d.rows.filter(r => r.on);
  page.innerHTML = hnaHead('السكن العيني والتأمينات', 'من تؤمّن له المنشأة سكنا بدل بدل نقدي، وما يدخل عن السكن في وعاء الاشتراك.')
    + `<div class="note"><b>${esc(tr('للتحقق'))}</b>: ${esc(tr('لم يثبت لوعد رقم رسمي لقيمة السكن العيني في وعاء الاشتراك. تحقق من التأمينات الاجتماعية ثم أدخل عدد أشهر الأجر الأساسي في السنة؛ وما دام الحقل فارغا يبقى الوعاء على البدل النقدي فقط.'))}</div>
    <div class="card"><form id="ikf" class="row" style="gap:8px;align-items:end"><div><label>${esc(tr('أشهر من الأجر الأساسي في السنة'))}</label><input type="number" name="m" min="0" max="12" step="0.01" value="${d.months == null ? '' : esc(d.months)}" style="width:120px"${has('owner', 'admin', 'hr') ? '' : ' disabled'}></div>
      ${has('owner', 'admin', 'hr') ? `<button class="btn pri">${esc(tr('حفظ'))}</button>` : ''}<span class="muted small">${esc(tr('يدخل الوعاء: الأساسي × الأشهر ÷ 12، ولا يقل عن بدل السكن النقدي إن وُجد. يُطبَّق في المسير عند احتسابه.'))}</span></form></div>
    <div class="grid">${hnaKpi('موظفون بسكن عيني', hnaNum(on.length))}${hnaKpi('زيادة الوعاء الشهري', money(on.reduce((a, r) => a + (+r.base_inkind - +r.base_now), 0)))}</div>
    <div class="card" id="ikt">${tbl([{ t: 'الموظف', h: r => `<span data-nt>${esc(r.name)}</span> <span class="num muted small">${esc(r.no)}</span>` }, { t: 'الراتب الأساسي', r: 1, h: r => money(r.basic) }, { t: 'بدل السكن', r: 1, h: r => money(r.housing) },
      { t: 'سكن عيني', h: r => `<input type="checkbox" data-ik="${esc(r.emp)}"${r.on ? ' checked' : ''}${edit ? '' : ' disabled'} aria-label="${esc(tr('سكن عيني'))}">` }, { t: 'الوعاء الآن', r: 1, h: r => money(r.base_now) }, { t: 'الوعاء مع السكن العيني', r: 1, h: r => money(r.base_inkind) }], d.rows, { empty: 'لا يوجد موظفون' })}</div>`;
  $('#ikf', page).onsubmit = async ev => { ev.preventDefault(); const v = formData(ev.target).m; try { await db.rpc('gosi_inkind_set', { p_company: S.cid, p_months: v === '' ? null : +v }); toast(tr('تم الحفظ')); route(); } catch (e) { toast(e.message); } };
  $$('[data-ik]', page).forEach(c => c.onchange = async () => {
    try { await db.rpc('housing_inkind_set', { p_company: S.cid, p_emp: c.dataset.ik, p_on: c.checked }); (d.rows.find(r => r.emp === c.dataset.ik) || {}).on = c.checked; toast(tr('تم الحفظ')); } catch (e) { c.checked = !c.checked; toast(e.message); } });
};

/* ---------------- 5. wage-protection index ---------------- */
VIEWS['#/wpsindex'] = async (page, arg, q) => {
  if (!(has('owner', 'admin', 'hr', 'finance') || hrCan('hr_pay'))) return hnaNo(page);
  const k = +((q && q.get('m')) || 12), d = await db.rpc('wps_index', { p_company: S.cid, p_months: k });
  const ST = { on_time: ['في موعده', 'ok'], late: ['متأخر', 'bad'], unpaid: ['لم يُسجَّل صرفه', 'bad'], not_due: ['لم يحن موعده', 'info'] };
  page.innerHTML = hnaHead('مؤشر حماية الأجور', 'هل صُرفت رواتب كل شهر في موعدها؟ الموعد يوم الصرف في إعدادات المنشأة، وآخر الشهر إن لم يُحدد (المادة 90).',
      `<form id="wpf" class="row" style="gap:6px"><select name="m" aria-label="${esc(tr('الفترة'))}">${[6, 12, 24, 36].map(n => opt(n, arCount(n, 'شهر'), String(k))).join('')}</select><button class="btn">${esc(tr('عرض'))}</button></form>` + hnaBtn('wpx', 'تصدير وطباعة'))
    + `<div id="wpb"><div class="grid">${hnaKpi('نسبة الأشهر في موعدها', hnaNum(hnaPct(d.on_time, d.due) + '%'), hnaNum(d.on_time) + ' / ' + hnaNum(d.due))}${hnaKpi('أشهر متأخرة', hnaNum(d.late))}${hnaKpi('أشهر بلا صرف مسجل', hnaNum(d.unpaid))}
      ${hnaKpi('رواتب بآيبان صحيح', hnaNum(hnaPct(d.iban, d.lines) + '%'), hnaNum(d.iban) + ' / ' + hnaNum(d.lines))}</div>
    <div class="card">${tbl([{ t: 'الشهر', h: r => hnaNum(r.ym) }, { t: 'الموعد', h: r => fdate(r.due) }, { t: 'الحالة', h: r => `<span class="badge ${ST[r.state][1]}">${esc(tr(ST[r.state][0]))}</span>` },
      { t: 'تاريخ الصرف', h: r => r.paid_on ? fdate(r.paid_on) : '—' }, { t: 'أيام التأخير', r: 1, h: r => r.late_days ? `<span class="num bad">${r.late_days}</span>` : '—' },
      { t: 'الرواتب', r: 1, h: r => hnaNum(r.lines) }, { t: 'بآيبان', r: 1, h: r => hnaNum(r.iban) }, { t: 'الصافي', r: 1, h: r => money(r.net) }], d.rows, { empty: 'لا توجد أشهر' })}</div></div>
    <p class="muted small">${esc(tr('يُحسب من المسيرات وتاريخ تسجيل صرفها في وعد. وعد لا يتصل بمدد: يجهز الملف وترفعه المنشأة، والحالة الرسمية ما يظهر في مدد.'))} ${d.pay_day ? '' : `<a href="#/dues">${esc(tr('حدّد يوم صرف الرواتب'))}</a>`}</p>`;
  $('#wpf', page).onsubmit = ev => { ev.preventDefault(); location.hash = '#/wpsindex?m=' + formData(ev.target).m; };
  hnaExport(page, 'wpx', '#wpb', 'wps-index', 'مؤشر حماية الأجور');
};

/* ---------------- 7. monthly attendance by branch and department ---------------- */
VIEWS['#/attreport'] = async (page, arg, q) => {
  if (!(isHR() || hrCan('hr_att') || has('finance'))) return hnaNo(page);
  const m = (q && q.get('m')) || today().slice(0, 7), by = (q && q.get('by')) || 'dept';
  const d = await db.rpc('att_month_report', { p_company: S.cid, p_month: m + '-01' }), g = HNA.attGroup(d.rows, by);
  const T = { branch: 'حسب الفرع', dept: 'حسب القسم', both: 'حسب الفرع والقسم' };
  const sumCols = [{ t: 'الموظفون', r: 1, h: x => hnaNum(x.staff) }, { t: 'أيام حضور', r: 1, h: x => hnaNum(x.present) }, { t: 'غياب', r: 1, h: x => x.absent ? `<span class="num bad">${x.absent}</span>` : '0' },
    { t: 'نسبة الغياب', r: 1, h: x => hnaNum(x.absence_rate + '%') }, { t: 'إجازة', r: 1, h: x => hnaNum(x.leave) }, { t: 'بدون انصراف', r: 1, h: x => hnaNum(x.noout) },
    { t: 'التأخير', r: 1, h: x => hnaMins(x.late_min) }, { t: 'خروج مبكر', r: 1, h: x => hnaMins(x.early_min) }, { t: 'إضافي معتمد', r: 1, h: x => hnaMins(x.ot_min) }];
  page.innerHTML = hnaHead('تقرير الحضور الشهري', 'كل الموظفين في شهر واحد، مجمّعين حسب الفرع والقسم، قابلا للتصدير إلى Excel.',
      `<form id="arpf" class="row" style="gap:6px"><input type="month" name="m" value="${esc(m)}" max="${today().slice(0, 7)}" aria-label="${esc(tr('الشهر'))}"><select name="by" aria-label="${esc(tr('التجميع'))}">${Object.entries(T).map(([k, t]) => opt(k, tr(t), by)).join('')}</select><button class="btn">${esc(tr('عرض'))}</button></form>` + hnaBtn('arpx', 'تصدير وطباعة'))
    + `<div id="arpb"><p class="muted small">${esc(tr('الفترة'))}: ${fdate(d.from)} – ${fdate(d.to)}</p><div class="card"><h2>${esc(tr(T[by]))}</h2>${tbl((by !== 'dept' ? [{ t: 'الفرع', h: x => esc(uN(x.branch) || tr('بلا فرع')) }] : []).concat(by !== 'branch' ? [{ t: 'القسم', h: x => esc(uN(x.dept) || tr('بلا قسم')) }] : [], sumCols), g, { page: false, search: false, empty: 'لا توجد بيانات' })}</div>
    <div class="card"><h2>${esc(tr('تفصيل الموظفين'))}</h2>${tbl([{ t: 'الرقم', h: x => hnaNum(x.no) }, { t: 'الموظف', h: x => `<span data-nt>${esc(x.name)}</span>` }, { t: 'الفرع', h: x => esc(uN(x.branch) || '—') }, { t: 'القسم', h: x => esc(uN(x.dept) || '—') }].concat(sumCols.slice(1).filter(c => c.t !== 'نسبة الغياب')), d.rows, { empty: 'لا يوجد موظفون' })}</div></div>
    <p class="muted small">${esc(tr('الغياب والتأخير والإضافي المعتمد بالقواعد نفسها التي تنتقل إلى مسير الرواتب.'))}</p>`;
  $('#arpf', page).onsubmit = ev => { ev.preventDefault(); const f = formData(ev.target); location.hash = '#/attreport?m=' + f.m + '&by=' + f.by; };
  hnaExport(page, 'arpx', '#arpb', 'attendance-' + m, 'تقرير الحضور الشهري');
};

/* ---------------- 8. leave balances on a day ---------------- */
VIEWS['#/leavebal'] = async (page, arg, q) => {
  if (!(isHR() || hrCan('hr_att') || has('finance') || hrCan('hr_pay'))) return hnaNo(page);
  const dt = (q && q.get('d')) || today(), rows = await db.rpc('leave_balances_at', { p_company: S.cid, p_as_of: dt });
  const pay = has('owner', 'admin', 'hr', 'finance') || hrCan('hr_pay'), tot = k => rows.reduce((a, r) => a + (+r[k] || 0), 0);
  page.innerHTML = hnaHead('أرصدة الإجازات في تاريخ', 'رصيد الإجازة السنوية لكل موظف في يوم تختاره، للمخصصات ومراجعة نهاية السنة.',
      `<form id="lbf" class="row" style="gap:6px"><input type="date" name="d" value="${esc(dt)}" aria-label="${esc(tr('في تاريخ'))}"><button class="btn">${esc(tr('عرض'))}</button></form>` + hnaBtn('lbx', 'تصدير وطباعة'))
    + `<div id="lbb"><div class="grid">${hnaKpi('الموظفون', hnaNum(rows.length))}${hnaKpi('مجموع الأرصدة (يوم)', hnaNum(HNA.r2(tot('balance'))))}${pay ? hnaKpi('قيمتها بالأجر اليومي', money(rows.reduce((a, r) => a + Math.max(0, +r.balance) * +r.daily, 0))) : ''}</div>
    <div class="card">${tbl([{ t: 'الرقم', h: r => hnaNum(r.no) }, { t: 'الموظف', h: r => `<span data-nt>${esc(r.name)}</span>` }, { t: 'الفرع', h: r => esc(uN(r.branch) || '—') }, { t: 'القسم', h: r => esc(uN(r.dept) || '—') },
      { t: 'تاريخ المباشرة', h: r => fdate(r.hire) }, { t: 'المستحق حتى التاريخ', r: 1, h: r => hnaNum(r.accrued) }, { t: 'المستخدم', r: 1, h: r => hnaNum(r.taken) }, { t: 'الرصيد', r: 1, h: r => `<b class="num ${+r.balance < 0 ? 'bad' : ''}">${r.balance}</b>` },
      { t: 'محجوز بعده', r: 1, h: r => hnaNum(r.booked) }].concat(pay ? [{ t: 'القيمة', r: 1, h: r => money(Math.max(0, +r.balance) * +r.daily) }] : []), rows, { empty: 'لا يوجد موظفون' })}</div></div>
    <p class="muted small">${esc(tr('المستحق بنظام الإجازة السنوية لكل موظف (21 يوما، و30 بعد خمس سنوات — المادة 109) أو بسياسة المنشأة إن كانت أكثر. القيمة: الرصيد × (الأساسي + السكن + النقل ÷ 30).'))}</p>`;
  $('#lbf', page).onsubmit = ev => { ev.preventDefault(); location.hash = '#/leavebal?d=' + formData(ev.target).d; };
  hnaExport(page, 'lbx', '#lbb', 'leave-balances-' + dt, 'أرصدة الإجازات في تاريخ');
};

/* ---------------- 9. employee referrals ---------------- */
const HNA_RS = { submitted: ['جديد', 'info'], in_process: ['قيد المقابلات', 'info'], hired: ['عُيّن', 'ok'], rejected: ['لم يُقبل', ''], withdrawn: ['سُحب', ''] };
const HNA_BS = { none: ['—', ''], waiting: ['بانتظار المدة', 'wait'], paid: ['صُرفت', 'ok'], void: ['أُلغيت', ''] };
const hnaB = (m, k) => `<span class="badge ${(m[k] || ['', ''])[1]}">${esc(tr((m[k] || [k])[0]))}</span>`;
VIEWS['#/refer'] = async (page) => {
  if (!S.emp) { page.innerHTML = noEmpNote(); return; }
  const [o, mine] = await Promise.all([db.rpc('referral_openings', { p_company: S.cid }), db.get('job_referrals', { referrer_id: 'eq.' + S.emp, order: 'created_at.desc' })]);
  const cfg = o.cfg || {};
  page.innerHTML = hnaHead('رشّح معارفك', cfg.on ? (+cfg.bonus ? tr('مكافأة الترشيح') + ' ' + moneyN(cfg.bonus) + ' ' + tr('ريال بعد') + ' ' + (cfg.wait_days || 90) + ' ' + tr('يوما من مباشرة المرشح إن بقي على رأس العمل.') : '') : 'برنامج الترشيح غير مفعّل في المنشأة')
    + (cfg.note ? `<div class="note">${esc(uN(cfg.note))}</div>` : '')
    + `<div class="card"><h2>${esc(tr('الوظائف المتاحة'))}</h2><div id="rfo">${tbl([{ t: 'الوظيفة', h: x => esc(uT(x.title)) }, { t: 'القسم', h: x => esc(uN(x.dept) || '—') }, { t: '', h: () => `<span class="btn sm pri">${esc(tr('رشّح'))}</span>` }], o.openings, { onRow: true, empty: 'لا توجد وظائف متاحة الآن' })}</div></div>
    <div class="card"><h2>${esc(tr('ترشيحاتي'))}</h2>${tbl([{ t: 'المرشح', h: r => `<span data-nt>${esc(r.full_name)}</span>` }, { t: 'التاريخ', h: r => fdate(r.created_at) }, { t: 'الحالة', h: r => hnaB(HNA_RS, r.status) }, { t: 'المكافأة', h: r => hnaB(HNA_BS, r.bonus_status) + (r.bonus_due_on && r.bonus_status === 'waiting' ? ` <span class="small muted">${fdate(r.bonus_due_on)}</span>` : '') }], mine, { empty: 'لم ترشّح أحدا بعد' })}</div>`;
  bindRows($('#rfo', page), o.openings, x => modal(tr('رشّح لوظيفة') + ': ' + uT(x.title), `<div class="fg">${field('اسم المرشح', inp('name', '', 'required maxlength="150"'), 'wide')}${field('الجوال', inp('phone', '', 'dir="ltr" placeholder="05XXXXXXXX"'))}${field('البريد', inp('email', '', 'type="email" dir="ltr"'))}
      ${field('الجنس', `<select name="gender">${opt('m', tr('ذكر'))}${opt('f', tr('أنثى'))}</select>`)}${field('صلة المعرفة', inp('relation', '', 'maxlength="100"'))}${field('لماذا ترشحه؟', '<textarea name="note" rows="3" maxlength="1000"></textarea>', 'wide')}
      <p class="muted small wide">${esc(tr('أخبر المرشح أنك رشحته وأن الموارد البشرية ستتواصل معه. بياناته تُحفظ في ملفات المرشحين لهذه الوظيفة فقط.'))}</p></div>`,
    { ok: 'إرسال الترشيح', onOk: async f => { await db.rpc('referral_submit', { p_company: S.cid, p_opening: x.id, p: f }); toast(tr('أُرسل الترشيح')); route(); } }));
};
VIEWS['#/referrals'] = async (page) => {
  if (!(isHR() || hrCan('hr_recruit'))) return hnaNo(page);
  const rows = await db.rpc('referral_list', { p_company: S.cid }), cfg = (S.company || {}).referral_cfg || {}, set = has('owner', 'admin', 'hr');
  const due = rows.filter(r => r.due), hired = rows.filter(r => r.status === 'hired');
  page.innerHTML = hnaHead('ترشيحات الموظفين', 'يرشّح الموظفون معارفهم لوظائفكم المفتوحة؛ يدخل المرشح مسار التوظيف، وتُستحق المكافأة بعد مدة من مباشرته.', set ? hnaBtn('rfs', 'إعدادات البرنامج', cfg.on ? '' : 'pri') : '')
    + `${cfg.on ? '' : `<div class="note">${esc(tr('البرنامج غير مفعّل: لا يرى الموظفون صفحة الترشيح.'))}</div>`}
    <div class="grid">${hnaKpi('الترشيحات', hnaNum(rows.length))}${hnaKpi('عُيّنوا', hnaNum(hired.length), esc(tr('نسبة التعيين')) + ' ' + hnaNum(hnaPct(hired.length, rows.length) + '%'))}${hnaKpi('مكافآت مستحقة الآن', hnaNum(due.length), money(due.reduce((a, r) => a + +r.bonus, 0)))}</div>
    <div class="card" id="rft">${tbl([{ t: 'المرشح', h: r => `<span data-nt>${esc(r.full_name)}</span><div class="small muted" dir="ltr">${esc(r.phone || r.email || '')}</div>` }, { t: 'الوظيفة', h: r => esc(r.opening) },
      { t: 'رشّحه', h: r => `<span data-nt>${esc(r.referrer)}</span> <span class="num muted small">${esc(r.referrer_no)}</span>` }, { t: 'الحالة', h: r => hnaB(HNA_RS, r.status) },
      { t: 'المكافأة', h: r => (r.bonus ? money(r.bonus) + ' ' : '') + (r.due ? `<span class="badge ok">${esc(tr('مستحقة'))}</span>` : r.left_early ? `<span class="badge bad">${esc(tr('غادر قبل المدة'))}</span>` : hnaB(HNA_BS, r.bonus_status)) + (r.bonus_status === 'waiting' && !r.due ? ` <span class="small muted">${fdate(r.bonus_due_on)}</span>` : '') }],
      rows, { onRow: set, empty: 'لا توجد ترشيحات' })}</div>`;
  hnaOn(page, 'rfs', () => modal(tr('إعدادات البرنامج'), `<div class="fg"><label class="row small" style="gap:6px"><input type="checkbox" name="on"${cfg.on ? ' checked' : ''}> ${esc(tr('مفعّل'))}</label>
      ${field('المكافأة (ريال)', inp('bonus', cfg.bonus || 0, 'type="number" min="0" step="0.01"'))}${field('تُستحق بعد (يوما من المباشرة)', inp('wait_days', cfg.wait_days || 90, 'type="number" min="0" max="999"'))}
      ${field('الشروط كما يراها الموظف', `<textarea name="note" rows="3" maxlength="1000">${esc(cfg.note || '')}</textarea>`, 'wide')}<p class="muted small wide">${esc(tr('مدة التجربة 90 يوما في الغالب (المادة 53)؛ ربط المكافأة بانتهائها يقلل صرفها لمن لا يستمر.'))}</p></div>`,
    { onOk: async f => { const p = { on: !!f.on, bonus: +f.bonus || 0, wait_days: +f.wait_days || 0, note: f.note || '' }; await db.rpc('referral_cfg_set', { p_company: S.cid, p }); S.company.referral_cfg = p; route(); } }));
  if (set) bindRows($('#rft', page), rows, r => {
    if (r.due) return modal(tr('صرف مكافأة الترشيح'), `<p><span data-nt>${esc(r.referrer)}</span> · ${money(r.bonus)}</p>${field('مرجع الصرف (مثل مسير الشهر أو رقم السند)', inp('ref', '', 'maxlength="120"'), 'wide')}<p class="muted small">${esc(tr('أضف المبلغ في عمود المكافأة في مسير الشهر، أو اصرفه بسند، ثم سجّل المرجع هنا.'))}</p>`,
      { ok: 'تسجيل الصرف', onOk: async f => { await db.rpc('referral_pay', { p_id: r.id, p_ref: f.ref || null }); route(); } });
    if (r.bonus_status === 'waiting') return modal(tr('إلغاء المكافأة'), field('السبب', inp('n', '', 'required maxlength="300"'), 'wide'), { ok: 'إلغاء المكافأة', onOk: async f => { await db.rpc('referral_void', { p_id: r.id, p_note: f.n }); route(); } });
    if (r.candidate_id) location.hash = '#/recruit';
  });
};

/* ---------------- 10. onboarding progress ---------------- */
const HNA_ROLE = { hr: 'الموارد البشرية', manager: 'المدير المباشر', it: 'تقنية المعلومات', finance: 'المالية', admin: 'الشؤون الإدارية', buddy: 'الزميل المرافق', employee: 'الموظف الجديد' };
const HNA_LINK = { custody: 'تسليم عهدة', account: 'إنشاء حساب الدخول', it_access: 'منح صلاحية نظام' };
VIEWS['#/onbprogress'] = async (page) => {
  if (!(isHR() || hrCan('hr_emp'))) return hnaNo(page);
  const d = await db.rpc('onboard_progress', { p_company: S.cid }), tot = d.depts.reduce((a, x) => a + x.total, 0), done = d.depts.reduce((a, x) => a + x.done, 0);
  page.innerHTML = hnaHead('تقدم التهيئة', 'نسبة إكمال مهام التهيئة لكل قسم ولكل جهة (التقنية والمالية والشؤون الإدارية…)، والمهام المتأخرة.', `<a class="btn" href="#/onboardplus">${esc(tr('مهام التهيئة الموزعة'))}</a>`)
    + `<div class="grid">${hnaKpi('موظفون في التهيئة', hnaNum(d.depts.reduce((a, x) => a + x.hires, 0)))}${hnaKpi('نسبة الإكمال', hnaNum(hnaPct(done, tot) + '%'), hnaNum(done) + ' / ' + hnaNum(tot))}${hnaKpi('مهام متأخرة', hnaNum(d.late.length))}</div>
    <div class="card"><h2>${esc(tr('حسب القسم'))}</h2>${tbl([{ t: 'القسم', h: x => esc(uN(x.dept) || tr('بلا قسم')) }, { t: 'الموظفون', r: 1, h: x => hnaNum(x.hires) }, { t: 'أكملوا', r: 1, h: x => hnaNum(x.complete) }, { t: 'المهام', r: 1, h: x => hnaNum(x.done + '/' + x.total) },
      { t: 'متأخرة', r: 1, h: x => x.late ? `<span class="num bad">${x.late}</span>` : '0' }, { t: 'الإكمال', h: x => `<div class="row" style="gap:6px">${hnaBar(x.pct)}<span class="num">${x.pct}%</span></div>` }], d.depts, { page: false, search: false, empty: 'لا يوجد موظفون في التهيئة' })}</div>
    <div class="card"><h2>${esc(tr('حسب الجهة'))}</h2>${tbl([{ t: 'الجهة', h: x => esc(tr(HNA_ROLE[x.role] || x.role)) }, { t: 'المهام', r: 1, h: x => hnaNum(x.done + '/' + x.total) }, { t: 'متأخرة', r: 1, h: x => x.late ? `<span class="num bad">${x.late}</span>` : '0' },
      { t: 'الإكمال', h: x => hnaBar(hnaPct(x.done, x.total)) }], d.roles, { page: false, search: false })}</div>
    <div class="card"><h2>${esc(tr('مهام تُغلق تلقائيا'))}</h2>${tbl([{ t: 'تُغلق عند', h: x => esc(tr(HNA_LINK[x.link] || x.link)) }, { t: 'المهام', r: 1, h: x => hnaNum(x.done + '/' + x.total) }], d.links, { page: false, search: false, empty: 'لا توجد مهام مربوطة' })}
      <p class="muted small">${esc(tr('اربط مهمة في قالب التهيئة بتسليم العهدة أو إنشاء حساب الدخول أو منح صلاحية نظام، فتُغلق وحدها عند حدوث ذلك.'))}</p></div>
    ${d.late.length ? `<div class="card"><h2>${esc(tr('المهام المتأخرة'))}</h2><div id="obl">${tbl([{ t: 'الموظف', h: x => `<span data-nt>${esc(x.name)}</span>` }, { t: 'المهمة', h: x => esc(uT(x.title)) }, { t: 'الجهة', h: x => esc(tr(HNA_ROLE[x.role] || x.role)) }, { t: 'الاستحقاق', h: x => `<span class="bad">${fdate(x.due)}</span>` }], d.late, { onRow: true })}</div></div>` : ''}`;
  if ($('#obl', page)) bindRows($('#obl', page), d.late, x => location.hash = '#/onboardplus/' + x.emp);
};

/* ---------------- 11. the performance cycle, one step after another ---------------- */
VIEWS['#/perfcycle'] = async (page, arg) => {
  if (!(isHR() || hrCan('hr_disc'))) return hnaNo(page);
  const cycles = await db.get('review_cycles', { company_id: 'eq.' + S.cid, order: 'period_end.desc' });
  const cyc = cycles.find(c => c.id === arg) || cycles.find(c => c.status === 'open') || cycles[0];
  const wizard = () => { const y = new Date().getFullYear();
    modal(tr('معالج أول دورة تقييم'), `<p class="muted small">${esc(tr('خطوة واحدة تنشئ الدورة بإعداداتها: تقييم لكل موظف على رأس العمل يقيّمه مديره المباشر، ثم تتابع الخطوات من هذه الصفحة.'))}</p><div class="fg">
      ${field('اسم الدورة', inp('n', tr('تقييم الأداء') + ' ' + y, 'required maxlength="120"'))}${field('من', `<input type="date" name="s" value="${y}-01-01" required>`)}${field('إلى', `<input type="date" name="e" value="${y}-12-31" required>`)}
      <label class="row small wide" style="gap:6px"><input type="checkbox" name="self" checked> ${esc(tr('يقيّم الموظف نفسه أولا'))}</label>${field('مراجعة منتصف العام (اختياري)', `<input type="date" name="mid" value="${y}-06-30">`)}
      ${field('وزن الأهداف %', inp('wg', 70, 'type="number" min="1" max="100"'))}${field('وزن الجدارات %', inp('wc', 30, 'type="number" min="0" max="99"'))}${field('وزن OKRs %', inp('wo', 0, 'type="number" min="0" max="99"'))}</div>`,
    { ok: 'بدء الدورة', onOk: async f => { if (+f.wg + +f.wc + +f.wo !== 100) throw new Error(tr('مجموع الأوزان 100%'));
      const id = await db.rpc('start_review_cycle', { p_company: S.cid, p_name: f.n, p_start: f.s, p_end: f.e });
      await db.rpc('perf_cycle_setup', { p_cycle: id, p: { self_review: !!f.self, mid_year: f.mid || null, w_goals: +f.wg, w_comp: +f.wc, w_okr: +f.wo } });
      location.hash = '#/perfcycle/' + id; } }); };
  if (!cyc) {
    page.innerHTML = hnaHead('دورة الأداء خطوة بخطوة', 'الإعداد ثم التقييم الذاتي ثم تقييم المدير ثم المعايرة ثم الزيادة، في تسلسل واحد.', isHR() ? hnaBtn('pcw', 'معالج أول دورة تقييم', 'pri') : '') + `<div class="note">${esc(tr('لا توجد دورات تقييم بعد.'))}</div>`;
    hnaOn(page, 'pcw', wizard); return;
  }
  const p = await db.rpc('perf_cycle_progress', { p_cycle: cyc.id }), c = p.cycle, n = p.total || 0;
  const step = (i, t, ok, pct, body, link, linkT) => `<div class="card" style="border-inline-start:4px solid ${ok ? 'var(--ok,#2e7d32)' : 'var(--line)'}"><div class="row" style="justify-content:space-between;align-items:center">
      <h2 style="margin:0"><span class="num">${i}</span>. ${esc(tr(t))} ${ok ? `<span class="badge ok">${esc(tr('مكتملة'))}</span>` : ''}</h2>${link ? `<a class="btn sm${ok ? '' : ' pri'}" href="${link}">${esc(tr(linkT))}</a>` : ''}</div>
      ${pct == null ? '' : `<div class="row" style="gap:8px;margin:8px 0">${hnaBar(pct)}<span class="num">${pct}%</span></div>`}<div class="small muted">${body}</div></div>`;
  const setupOk = (c.w_goals || 0) > 0 && p.scale_set;
  page.innerHTML = hnaHead('دورة الأداء خطوة بخطوة', 'الإعداد ثم التقييم الذاتي ثم تقييم المدير ثم المعايرة ثم الزيادة، في تسلسل واحد.',
      `<select id="pcs" aria-label="${esc(tr('الدورة'))}">${cycles.map(x => opt(x.id, uN(x.name), cyc.id)).join('')}</select>` + (isHR() ? hnaBtn('pcw', 'دورة جديدة بالمعالج') : ''))
    + `<p class="muted">${fdate(c.period_start)} – ${fdate(c.period_end)} · ${esc(tr('التقييمات'))} ${hnaNum(n)}${p.no_reviewer ? ` · <span class="bad">${esc(tr('بلا مقيّم'))} ${p.no_reviewer}</span>` : ''}</p>`
    + step(1, 'الإعداد: النموذج والأوزان وسلم التقدير', setupOk, null, esc(tr('الأوزان')) + ': ' + hnaNum(c.w_goals + '/' + c.w_comp + '/' + c.w_okr) + ' · ' + esc(tr(c.self_review ? 'بتقييم ذاتي' : 'بلا تقييم ذاتي')) + ' · ' + esc(tr(p.scale_set ? 'سلم التقدير محدد' : 'سلم التقدير الافتراضي')), '#/perfsetup', 'نموذج التقييم والمعايرة')
    + (c.self_review ? step(2, 'التقييم الذاتي', n && p.self_done >= n, hnaPct(p.self_done, n), hnaNum(p.self_done + '/' + n) + ' ' + esc(tr('قيّموا أنفسهم')), '#/reviews/' + c.id, 'متابعة التقييمات') : step(2, 'التقييم الذاتي', true, null, esc(tr('غير مفعّل في هذه الدورة')), '', ''))
    + step(3, 'تقييم المدير واعتماد الموارد البشرية', n && p.approved >= n, hnaPct(p.approved, n), esc(tr('أرسلها المدراء')) + ' ' + hnaNum(p.submitted + '/' + n) + ' · ' + esc(tr('معتمد')) + ' ' + hnaNum(p.approved + '/' + n) + ' · ' + esc(tr('اطّلع الموظف')) + ' ' + hnaNum(p.acked), '#/reviews/' + c.id, 'متابعة التقييمات')
    + step(4, 'المعايرة', p.cal_sessions > 0 && p.cal_locked >= p.cal_sessions, p.cal_sessions ? hnaPct(p.cal_locked, p.cal_sessions) : 0, esc(tr('جلسات المعايرة')) + ' ' + hnaNum(p.cal_sessions) + ' · ' + esc(tr('مقفلة')) + ' ' + hnaNum(p.cal_locked) + ' · ' + esc(tr('تقديرات عُدّلت')) + ' ' + hnaNum(p.calibrated), '#/perfsetup', 'جلسات المعايرة')
    + step(5, 'الزيادة السنوية حسب التقييم', p.salary_reviews.some(s => s.status === 'applied'), null, esc(tr(p.matrix_set ? 'مصفوفة الزيادات محددة' : 'أدخل مصفوفة الزيادات')) + (p.salary_reviews.length ? ' · ' + p.salary_reviews.map(s => esc(uT(s.title))).join('، ') : ''), p.matrix_set ? '#/salaryreview' : '#/merit', p.matrix_set ? 'مراجعة الرواتب السنوية' : 'الزيادات والمكافأة السنوية');
  $('#pcs', page).onchange = ev => location.hash = '#/perfcycle/' + ev.target.value;
  hnaOn(page, 'pcw', wizard);
};
