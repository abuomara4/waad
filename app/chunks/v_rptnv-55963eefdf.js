void 'v';   // not strict, as inside the page
/* ===== 0333 reports «غير موجودة» part A — screens (loaded on their first visit): the reports sent and their kept copies with the
   outside recipients (#/rptsent), the fully loaded cost of each employee (#/empcost), the company's targets on the dashboards (#/kpiboard) ===== */
const rnvNo = page => { page.innerHTML = `<div class="err">${esc(tr('غير مصرح'))}</div>`; };
const rnvHead = (t, sub, right) => `<div class="head"><div><h1>${esc(tr(t))}</h1>${sub ? `<div class="muted">${esc(tr(sub))}</div>` : ''}</div><div class="row" style="gap:6px;flex-wrap:wrap">${right || ''}</div></div>`;
const rnvBtn = (id, t, cls) => `<button type="button" class="btn ${cls || ''}" id="${id}">${esc(tr(t))}</button>`;
const rnvOn = (root, id, fn) => { const b = $('#' + id, root); if (b) b.onclick = () => fn(b); };
const rnvKpi = (t, v, sub) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v">${v}</div>${sub ? `<div class="muted small">${sub}</div>` : ''}</div>`;
const rnvN = v => `<span class="num">${esc(String(v == null ? '—' : v))}</span>`;
const rnvDt = v => v ? `<span class="num">${esc(String(v).slice(0, 16).replace('T', ' '))}</span>` : '—';
const RNV_ORG = { board: 'مجلس الإدارة', partner: 'شريك', auditor: 'المراجع الخارجي', investor: 'مستثمر', bank: 'بنك أو جهة تمويل', other: 'أخرى' };
const RNV_ST = { sent: ['أُرسل', 'ok'], failed: ['تعذّر الإرسال', 'bad'], held: ['جاهز للإرسال منك', 'wait'] };
const RNV_DL = { attach: 'ملف PDF مرفق', link: 'رابط', pdf_pw: 'PDF بكلمة مرور' };
const RNV_TO = { owner: 'المالك', member: 'مستخدم', request: 'طلب', outsider: 'من خارج النظام' };

/* ---------------- 1. the reports sent: kept copies, outside recipients, how reports travel ---------------- */
VIEWS['#/rptsent'] = async (page, arg, q) => {
  const own = has('owner', 'admin');
  if (arg) return rnvCopy(page, arg, own);
  const k = (q && q.get('k')) || '';
  const [list, outs, opn] = await Promise.all([db.rpc('report_copies_list', { p_company: S.cid, p_kind: k || null, p_limit: 300 }), own ? db.rpc('report_outsiders_list', { p_company: S.cid }) : [], own ? db.rpc('report_opens', { p_company: S.cid }).catch(() => []) : []]);
  const mode = (S.company && S.company.report_delivery) || 'attach';
  page.innerHTML = rnvHead('التقارير المرسلة', own ? 'نسخة من كل تقرير دوري أُرسل كما وصل في تاريخه، ومن يستلمه من داخل النظام وخارجه، وطريقة الإرسال.' : 'نسخ التقارير التي وصلتك، كما وصلت في تاريخها.',
      `<form id="rnf" class="row" style="gap:6px"><select name="k" aria-label="${esc(tr('نوع التقرير'))}"><option value="">${esc(tr('كل التقارير'))}</option>${Object.entries(RN_K).map(([x, t]) => opt(x, tr(t), k)).join('')}</select><button class="btn">${esc(tr('عرض'))}</button></form>`)
    + (own ? `<div class="card"><h2>${esc(tr('طريقة إرسال التقارير لمستخدمي وعد'))}</h2>
        <label class="row small" style="gap:6px;margin:4px 0"><input type="radio" name="rnd" value="attach" style="width:auto"${mode === 'attach' ? ' checked' : ''}> <b>${esc(tr('ملف PDF مرفق بالبريد'))}</b> <span class="muted">— ${esc(tr('كما كان: الأرقام داخل الملف المرفق'))}</span></label>
        <label class="row small" style="gap:6px;margin:4px 0"><input type="radio" name="rnd" value="link" style="width:auto"${mode === 'link' ? ' checked' : ''}> <b>${esc(tr('رابط فقط'))}</b> <span class="muted">— ${esc(tr('يصل البريد بلا أرقام، ويُفتح التقرير بعد تسجيل الدخول (أنسب لتقارير الرواتب)'))}</span></label></div>
      <div class="card"><div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:6px"><h2>${esc(tr('مستلمون من خارج النظام'))}</h2>${rnvBtn('rnoa', '+ مستلم', 'pri sm')}</div>
        <p class="small muted">${esc(tr('مجلس الإدارة والشركاء والمراجع الخارجي ومن ليس له حساب في وعد. يصل كل واحد التقارير والأقسام التي تختارها فقط، برابط خاص له مدة، أو بملف PDF محمي بكلمة مرور تعطيها له بنفسك.'))}</p>
        <p class="small muted">${esc(tr('تخرج التقارير من بريد منشأتك فقط ولا يرسلها وعد من بريده'))}. ${esc(tr('إن لم يكن بريد المنشأة مضبوطا تُحفظ النسخة برابطها هنا لترسلها بنفسك'))}.</p>
        ${tbl([{ t: 'المستلم', h: o => `<b data-nt>${esc(o.name)}</b>${o.title ? ` <span class="small muted" data-nt>${esc(o.title)}</span>` : ''}<div class="small muted">${esc(tr(RNV_ORG[o.org] || o.org))} · <span dir="ltr">${esc(o.email)}</span></div>` },
          { t: 'التقارير', h: o => esc((o.kinds || []).map(x => tr(RN_K[x] || x)).join(xT('، ', ', '))) }, { t: 'الأقسام', h: o => esc((o.sections || []).map(x => tr((RPT_SEC.find(s => s[0] === x) || [x, x])[1])).join(xT('، ', ', '))) },
          { t: 'الإرسال', h: o => esc(tr(RNV_DL[o.delivery])) + (o.delivery === 'pdf_pw' && !o.has_pw ? ` <span class="badge bad">${esc(tr('بلا كلمة مرور: يصل رابطا'))}</span>` : '') + `<div class="small muted">${esc(tr('مدة الرابط'))} ${rnvN(o.link_days)} ${esc(tr('يوما'))}</div>` },
          { t: 'آخر إرسال', h: o => rnvDt(o.last_sent) + ` <span class="small muted">(${rnvN(o.copies)})</span>` + (+o.held ? ` <span class="badge wait">${esc(tr('بانتظار إرسالك'))} ${rnvN(o.held)}</span>` : '') },
          { t: 'الحالة', h: o => o.active ? `<span class="badge ok">${esc(tr('نشط'))}</span>` : `<span class="badge">${esc(tr('موقوف'))}</span>` }], outs, { empty: 'لا يوجد مستلمون من خارج النظام', onRow: true })}</div>` : '')
    + (opn.length ? `<div class="card" id="rnop"><h2>${esc(tr('من يفتح تقاريره؟'))}</h2><p class="small muted">${esc(tr('آخر 90 يوما: ما أُرسل لكل مدير وما فتحه منه في وعد. فتح الملف المرفق في البريد لا يُحسب.'))}</p>${tbl([{ t: 'المستلم', h: o => `<span data-nt>${esc(o.name || '—')}</span>` }, { t: 'أُرسل له', r: 1, h: o => rnvN(o.sent) }, { t: 'فتح منها', r: 1, h: o => rnvN(o.opened) }, { t: 'النسبة', h: o => { const p = Math.round(100 * o.opened / o.sent); return `<span class="badge ${p >= 70 ? 'ok' : p >= 30 ? 'wait' : 'bad'} num">${p}%</span>`; } }, { t: 'آخر فتح', h: o => rnvDt(o.last) }], opn, { page: false, search: false })}</div>` : '')
    + `<div class="card"><h2>${esc(tr('النسخ المحفوظة'))}</h2>${tbl([{ t: 'التقرير', h: c => esc(tr(RN_K[c.kind] || c.kind)) }, { t: 'الفترة', h: c => `<span class="num">${esc(c.from)}${c.to !== c.from ? ' → ' + esc(c.to) : ''}</span>` },
        { t: 'المستلم', h: c => `<span data-nt>${esc(c.name || '—')}</span><div class="small muted">${esc(tr(RNV_TO[c.to_kind] || ''))}${c.branch ? ' · ' + esc(c.branch) : ''}${c.dept ? ' · ' + esc(c.dept) : ''}</div>` },
        { t: 'الطريقة', h: c => esc(tr(RNV_DL[c.delivery] || c.delivery)) }, { t: 'أُرسل', h: c => rnvDt(c.sent_at) },
        { t: 'الحالة', h: c => `<span class="badge ${(RNV_ST[c.status] || ['', ''])[1]}">${esc(tr((RNV_ST[c.status] || [c.status])[0]))}</span>${c.revoked_at ? ` <span class="badge">${esc(tr('أُلغي الرابط'))}</span>` : ''}` },
        ...(own ? [{ t: 'مرات الفتح', r: 1, h: c => c.to_kind === 'owner' ? '—' : c.views ? rnvN(c.views) : c.status === 'sent' ? `<span class="badge wait">${esc(tr('لم يُفتح'))}</span>` : '—' }] : [])], list, { empty: 'لا توجد تقارير مرسلة بعد', onRow: true })}</div>
    <p class="small muted">${esc(tr('النسخة هي ما وصل للمستلم في تاريخه ولا تتغير إذا عُدّلت الدفاتر بعده. الفترة الهادئة التي لم يُرسل فيها شيء لا تُحفظ.'))}</p>`;
  $('#rnf', page).onsubmit = ev => { ev.preventDefault(); const v = formData(ev.target).k; location.hash = '#/rptsent' + (v ? '?k=' + v : ''); };
  bindRows(page.querySelector('.card:last-of-type') || page, list, c => { location.hash = '#/rptsent/' + c.id; });
  if (!own) return;
  $$('[name=rnd]', page).forEach(r => r.onchange = async () => { try { await db.rpc('report_delivery_set', { p_company: S.cid, p_mode: r.value }); if (S.company) S.company.report_delivery = r.value; toast(tr('تم الحفظ')); } catch (e) { toast(e.message); route(); } });
  const oc = $$('.card', page)[1]; bindRows(oc, outs, o => rnvOutsider(o));
  rnvOn(page, 'rnoa', () => rnvOutsider(null));
};

async function rnvOutsider(o) {
  const [brs, deps] = await Promise.all([db.get('branches', { company_id: 'eq.' + S.cid, order: 'code', select: 'id,code,name,name_en' }).catch(() => []), db.get('departments', { company_id: 'eq.' + S.cid, order: 'name', select: 'id,name,name_en' }).catch(() => [])]);
  const nm = x => (LANG === 'en' && x.name_en) || x.name, ks = o ? o.kinds : ['month', 'quarter'], ss = o ? o.sections : ['exec'];
  const d = modal(tr(o ? 'تعديل مستلم من خارج النظام' : 'مستلم من خارج النظام'), `<div class="fg">${field('الاسم', inp('name', o ? o.name : '', 'required maxlength="150"'))}${field('الصفة', inp('title', o ? o.title || '' : '', 'maxlength="150"'))}
      ${field('البريد', inp('email', o ? o.email : '', 'type="email" required dir="ltr" maxlength="200"'))}${field('الجهة', `<select name="org">${Object.entries(RNV_ORG).map(([x, t]) => opt(x, tr(t), o ? o.org : 'board')).join('')}</select>`)}</div>
    <h4 style="margin:12px 0 6px">${esc(tr('التقارير التي تصله'))}</h4><div class="row" style="flex-wrap:wrap;gap:6px 14px">${['week', 'month', 'quarter', 'half', 'year'].map(x => `<label class="row small" style="gap:5px"><input type="checkbox" data-rk3="${x}" style="width:auto"${ks.includes(x) ? ' checked' : ''}> ${esc(tr(RN_K[x]))}</label>`).join('')}</div>
    <h4 style="margin:12px 0 6px">${esc(tr('الأقسام التي تظهر في تقريره'))}</h4><div class="row" style="flex-wrap:wrap;gap:6px 14px">${RPT_SEC.filter(z => RPT_OUT.includes(z[0])).map(([x, t]) => `<label class="row small" style="gap:5px"><input type="checkbox" data-rs3="${x}" style="width:auto"${ss.includes(x) ? ' checked' : ''}> ${esc(tr(t))}</label>`).join('')}</div>
    <p class="small muted">${esc(tr('«لوحة الإدارة التنفيذية» تعني التقرير كاملا بكل الأقسام. قسم الموارد البشرية فيه أعداد الموظفين وتكلفة الرواتب: اختره لمن يحتاجه فقط.'))}</p>
    <div class="fg">${brs.length ? field('الفرع', `<select name="branch_id"><option value="">${esc(tr('كل الفروع'))}</option>${brs.map(b => opt(b.id, b.code + ' · ' + nm(b), o && o.branch_id)).join('')}</select>`) : ''}
      ${field('القسم (أرقام الموظفين لقسمه فقط)', `<select name="dept_id"><option value="">${esc(tr('كل الأقسام'))}</option>${deps.map(x => opt(x.id, nm(x), o && o.dept_id)).join('')}</select>`)}
      ${field('طريقة الإرسال', `<select name="delivery">${opt('link', tr('رابط خاص له مدة (بلا مرفق)'), o ? o.delivery : 'link')}${opt('pdf_pw', tr('ملف PDF محمي بكلمة مرور'), o ? o.delivery : 'link')}</select>`)}
      ${field('مدة الرابط بالأيام', inp('link_days', o ? o.link_days : 30, 'type="number" min="1" max="90"'))}
      ${o ? `<label class="row small" style="gap:6px"><input type="checkbox" name="active" style="width:auto"${o.active ? ' checked' : ''}> ${esc(tr('نشط'))}</label>` : ''}</div>
    ${o ? `<div class="row" style="gap:8px;margin-top:10px;flex-wrap:wrap">${rnvBtn('rnpw', o.has_pw ? 'تغيير كلمة مرور الملف' : 'تعيين كلمة مرور الملف', 'sm')}<span class="small muted">${esc(tr('تُحفظ ولا تُعرض مرة أخرى، وأعطها للمستلم بنفسك لا بالبريد نفسه.'))} ${esc(tr('تُستعمل كلمة المرور لإرسال واحد ثم تُمسح'))}. ${esc(tr('ضع كلمة جديدة قبل كل تقرير وإلا يصله رابطا'))}.</span></div>` : ''}`,
  { ok: 'حفظ', wide: true, onOk: async f => {
    const kinds = $$('[data-rk3]', d).filter(x => x.checked).map(x => x.dataset.rk3), sections = $$('[data-rs3]', d).filter(x => x.checked).map(x => x.dataset.rs3);
    await db.rpc('report_outsider_save', { p_company: S.cid, p_id: o ? o.id : null, p: { name: f.name, title: f.title, email: f.email, org: f.org, kinds, sections, branch_id: f.branch_id || '', dept_id: f.dept_id || '',
      delivery: f.delivery, link_days: f.link_days, active: o ? !!f.active : true } });
    toast(tr('تم الحفظ')); route(); } });
  if (o) rnvOn(d, 'rnpw', () => setTimeout(() => modal(tr('كلمة مرور ملف التقرير'), `<div class="fg">${field('كلمة المرور (8 أحرف على الأقل فيها أرقام وحروف)', '<input type="password" name="pw" autocomplete="new-password" minlength="8" maxlength="64" required dir="ltr">', 'wide')}</div>`,
    { ok: 'حفظ', onOk: async f => { await db.rpc('report_outsider_pw_set', { p_id: o.id, p_pw: f.pw }); toast(tr('تم الحفظ')); route(); } }), 0));
}

async function rnvCopy(page, id, own) {
  const c = await db.rpc('report_copy_get', { p_id: id });
  if (c.to_kind === 'member') db.rpc('report_opened', { p_company: S.cid, p_kind: c.kind, p_from: c.from }).catch(() => {});   // 0347
  page.innerHTML = rnvHead(RN_K[c.kind] || 'تقرير', '', `<a class="btn" href="#/rptsent">${esc(tr('كل التقارير المرسلة'))}</a>${rnvBtn('rncp', 'طباعة أو حفظ PDF', 'pri')}`)
    + `<div class="card" id="rncb">${c.status === 'quiet' ? `<p class="muted">${esc(tr('فترة هادئة: لم يُرسل فيها شيء.'))}</p>` : rnCopyHtml(c)}</div>
    ${own && c.token ? `<div class="card"><h2>${esc(tr('رابط المستلم'))}</h2>${c.status === 'held' ? `<p class="note small">${esc(tr('لم يُرسل هذا التقرير لأن بريد منشأتك غير مضبوط'))}. ${esc(tr('انسخ الرابط وأرسله من بريدك أو اطبع التقرير وأرسله'))}.</p>` : ''}<p class="small muted">${esc(tr('صلاحيته حتى'))} ${rnvDt(c.expires_at)}</p><div class="row" style="gap:6px;flex-wrap:wrap">${rnvBtn('rncl', 'نسخ الرابط', 'sm')}${rnvBtn('rncr', 'إلغاء الرابط', 'sm')}</div></div>` : ''}`;
  rnvOn(page, 'rncp', () => printBlock($('#rncb', page), (c.company || '') + ' · ' + tr(RN_K[c.kind] || '') + ' ' + c.from + ' → ' + c.to));
  rnvOn(page, 'rncl', () => { const u = location.origin + location.pathname + '#/rl/' + c.token; if (navigator.clipboard) navigator.clipboard.writeText(u); toast(tr('نُسخ الرابط')); });
  rnvOn(page, 'rncr', b => busy(b, async () => { if (!confirm(tr('إلغاء الرابط؟ لن يفتح التقرير بعدها.'))) return; await db.rpc('report_copy_revoke', { p_id: c.id }); toast(tr('أُلغي الرابط')); route(); }));
}

/* ---------------- 2. the fully loaded cost of each employee ---------------- */
VIEWS['#/empcost'] = async (page, arg, q) => {
  if (!(has('owner', 'admin', 'hr', 'finance') || hrCan('hr_pay'))) return rnvNo(page);
  const td = today(), from = (q && q.get('from')) || td.slice(0, 4) + '-01-01', to = (q && q.get('to')) || td, by = (q && q.get('by')) || 'dept', br = (q && q.get('b')) || '', dp = (q && q.get('d')) || '';
  const [d, brs, deps] = await Promise.all([db.rpc('emp_cost_report', { p_company: S.cid, p_from: from, p_to: to, p_branch: br || null, p_dept: dp || null }),
    db.get('branches', { company_id: 'eq.' + S.cid, order: 'code', select: 'id,code,name,name_en' }).catch(() => []), db.get('departments', { company_id: 'eq.' + S.cid, order: 'name', select: 'id,name,name_en' }).catch(() => [])]);
  const rows = d.rows || [], nm = x => (LANG === 'en' && x.name_en) || x.name, tot = rows.reduce((a, r) => a + RNP.costTotal(r), 0), days = rows.reduce((a, r) => a + n0(r.days), 0);
  const sum = k => rows.reduce((a, r) => a + n0(r[k]), 0), extras = tot - sum('pay');
  const C = [['pay', 'الرواتب والبدلات'], ['gosi', 'حصة المنشأة في التأمينات'], ['eos', 'مخصص مكافأة نهاية الخدمة'], ['med', 'التأمين الطبي'], ['iqama', 'الإقامة'], ['wp', 'رخصة العمل'], ['fees', 'رسوم حكومية أخرى'], ['tickets', 'التذاكر']];
  const cell = v => `<td class="r num" data-v="${n0(v)}">${money(v)}</td>`;
  const head = first => `<thead><tr>${first.map(t => rnTh(t)).join('')}${C.map(([, t]) => rnTh(t, 'r')).join('')}${rnTh('الإجمالي', 'r')}${rnTh('للفرد شهريا', 'r')}</tr></thead>`;
  const g = by === 'emp' ? [] : RNP.costGroup(rows, by === 'branch' ? 'branch' : 'dept');
  page.innerHTML = rnvHead('تكلفة الموظف الشاملة', 'ما يكلفه كل موظف وكل قسم فعلا: الراتب وحصة التأمينات ومخصص المكافأة والتأمين الطبي والإقامة ورخصة العمل والتذاكر.',
      `<form id="ecf" class="row" style="gap:6px;flex-wrap:wrap"><input type="date" name="from" value="${esc(from)}" aria-label="${esc(tr('من'))}"><input type="date" name="to" value="${esc(to)}" aria-label="${esc(tr('إلى'))}">
        ${brs.length ? `<select name="b" aria-label="${esc(tr('الفرع'))}"><option value="">${esc(tr('كل الفروع'))}</option>${brs.map(b => opt(b.id, b.code + ' · ' + nm(b), br)).join('')}</select>` : ''}
        <select name="d" aria-label="${esc(tr('القسم'))}"><option value="">${esc(tr('كل الأقسام'))}</option>${deps.map(x => opt(x.id, nm(x), dp)).join('')}</select>
        <select name="by" aria-label="${esc(tr('التجميع'))}">${opt('dept', tr('حسب القسم'), by)}${opt('branch', tr('حسب الفرع'), by)}${opt('emp', tr('كل موظف'), by)}</select><button class="btn">${esc(tr('عرض'))}</button></form>${rnvBtn('ecx', 'تصدير وطباعة')}`)
    + `<div id="ecb"><p class="muted small">${esc(tr('الفترة'))}: ${fdate(d.from)} – ${fdate(d.to)}</p>
    <div class="grid">${rnvKpi('التكلفة الشاملة', money(tot))}${rnvKpi('الموظفون في الفترة', rnvN(rows.length))}${rnvKpi('متوسط تكلفة الفرد شهريا', money(days ? r2(tot / (days / 30.4375)) : 0))}
      ${rnvKpi('فوق الراتب', money(extras), rnvN(tot ? Math.round(extras * 100 / tot) + '%' : '0%') + ' ' + esc(tr('من التكلفة')))}</div>
    <div class="card"><h2>${esc(tr('مكونات التكلفة'))}</h2>${hbars(C.map(([k, t]) => ({ label: tr(t), v: sum(k) })).filter(x => x.v > 0), v => money(v).replace(/[⁦⁩]/g, ''))}</div>
    ${by === 'emp' ? '' : `<div class="card"><h2>${esc(tr(by === 'branch' ? 'حسب الفرع' : 'حسب القسم'))}</h2><div class="tw"><table data-srt>${head([by === 'branch' ? 'الفرع' : 'القسم', 'الموظفون'])}<tbody>
      ${g.map(x => `<tr><td>${esc(x.key || tr(by === 'branch' ? 'بلا فرع' : 'بلا قسم'))}</td><td class="num" data-v="${x.n}">${x.n}</td>${C.map(([k]) => cell(x[k])).join('')}${cell(x.total)}${cell(x.monthly)}</tr>`).join('')}</tbody></table></div></div>`}
    <div class="card"><h2>${esc(tr('تفصيل الموظفين'))}</h2>${rows.length ? `<div class="tw"><table data-srt>${head(['الرقم', 'الموظف', 'القسم'])}<tbody>
      ${rows.map(r => { const t = RNP.costTotal(r); return `<tr><td class="num">${esc(r.no)}</td><td><a href="#/employees/${esc(r.id)}" data-nt>${esc((LANG === 'en' && r.name_en) || r.name)}</a></td><td>${esc((LANG === 'en' && r.dept_en) || r.dept || '—')}</td>${C.map(([k]) => cell(r[k])).join('')}${cell(t)}${cell(n0(r.days) ? r2(t / (n0(r.days) / 30.4375)) : 0)}</tr>`; }).join('')}</tbody></table></div>` : `<p class="muted small">${esc(tr('لا يوجد موظفون في الفترة'))}</p>`}</div></div>
    <p class="muted small">${esc(tr('الرواتب من المسيرات المعتمدة في الفترة. مخصص المكافأة ما استحقه الموظف خلال الفترة بآخر أجر: أجر نصف شهر عن كل سنة من الخمس الأولى وأجر شهر عن كل سنة بعدها (المادة 84 من نظام العمل)، دون تخفيض الاستقالة. التأمين الطبي القسط السنوي موزعا على الأيام، والإقامة ورخصة العمل على مدتها، والتذاكر المصدرة فقط. المخالفات والغرامات خارج التكلفة.'))}</p>`;
  $('#ecf', page).onsubmit = ev => { ev.preventDefault(); const f = formData(ev.target); location.hash = '#/empcost?' + new URLSearchParams(Object.entries(f).filter(([, v]) => v)).toString(); };
  rnvOn(page, 'ecx', () => exportMenu($('#ecb', page), 'employee-cost-' + from + '-' + to, tr('تكلفة الموظف الشاملة')));
};

/* ---------------- 3. the company's targets on the dashboards' figures ---------------- */
const RNV_KS = { met: ['تحقق', 'ok'], on_track: ['على المسار', 'ok'], behind: ['متأخر عن المسار', 'wait'], off: ['لم يتحقق', 'bad'], none: ['لا رقم', ''] };
VIEWS['#/kpiboard'] = async page => {
  const d = await db.rpc('kpi_board', { p_company: S.cid }), own = !!d.manage, rows = d.rows || [];
  const fmt = (k, v) => v == null ? '—' : /saudization|gross_margin|wps_on_time/.test(k.metric) ? rnvN(v + '%') : /headcount|new_hires|overdue|low_stock|open_tickets/.test(k.metric) ? rnvN(Math.round(v)) : money(v);
  const st = rows.map(k => Object.assign({ k }, k.metric.startsWith('d_') ? RNP.kpiState(k, d.today) : { state: k.actual == null ? 'none' : (k.direction === 'below' ? +k.actual <= +k.target : +k.actual >= +k.target) ? 'met' : 'off', pct: null }));
  const cnt = s => st.filter(x => x.state === s).length;
  page.innerHTML = rnvHead('أهداف المؤشرات: الهدف مقابل الفعلي', 'أهداف تضعها المنشأة على أرقام لوحاتها للشهر أو الربع أو السنة المالية، وتظهر لكل مستخدم بقدر ما تعرضه له لوحاته.',
      own ? `${rnvBtn('kbr', 'تحديث من بيانات وعد')}<a class="btn" href="#/kpis">${esc(tr('مكتبة المؤشرات'))}</a>${rnvBtn('kbn', '+ هدف', 'pri')}` : '')
    + `<div class="grid">${rnvKpi('الأهداف', rnvN(rows.length))}${rnvKpi('تحققت أو على المسار', rnvN(cnt('met') + cnt('on_track')))}${rnvKpi('متأخرة عن المسار', rnvN(cnt('behind')))}${rnvKpi('لم تتحقق', rnvN(cnt('off')))}</div>
    <div class="card" id="kbt">${rows.length ? `<div class="tw"><table data-srt><thead><tr>${['الهدف', 'الفترة', 'المستهدف', 'المتوقع حتى اليوم', 'الفعلي', 'نسبة التحقق', 'الحالة', 'النتيجة الرئيسية'].map((t, i) => rnTh(t, i >= 2 && i <= 5 ? 'r' : '')).join('')}</tr></thead><tbody>
      ${st.map(({ k, state, pct, expected }, i) => `<tr class="${own ? 'click' : ''}" data-kb="${i}"><td><b data-nt>${esc(k.name)}</b><div class="small muted">${esc(tr(KPI_DM[k.metric] || (typeof KRI_M !== 'undefined' && KRI_M[k.metric]) || k.metric))}${k.branch ? ' · ' + esc(k.branch) : ''}${k.dept ? ' · ' + esc(k.dept) : ''}${k.owner_name ? ' · ' + esc(k.owner_name) : ''}</div></td>
        <td class="small">${k.period ? esc(tr(KPI_PER[k.period] || (typeof KPI_LPER !== 'undefined' && KPI_LPER[k.period]) || k.period)) + `<div class="muted num">${esc(k.from)} → ${esc(k.end)}</div>` : `<span class="muted">${esc(tr('آخر تحديث'))}</span> ${rnvDt(k.last_at)}`}</td>
        <td class="r" data-v="${n0(k.target)}">${(k.direction === 'below' ? '≤ ' : '≥ ') + fmt(k, k.target)}</td><td class="r" data-v="${expected == null ? '' : expected}">${expected != null && RNP.FLOW.includes(k.metric) ? fmt(k, expected) : '—'}</td>
        <td class="r" data-v="${k.actual == null ? '' : k.actual}"><b>${fmt(k, k.actual)}</b></td><td class="r" data-v="${pct == null ? '' : pct}">${pct == null ? '—' : rnvN(pct + '%')}${pct == null ? '' : `<div style="height:6px;background:var(--line);border-radius:3px;overflow:hidden;margin-top:3px"><div style="height:100%;width:${Math.max(0, Math.min(100, pct))}%;background:${state === 'off' ? 'var(--bad)' : state === 'behind' ? 'var(--warn,#b26a00)' : 'var(--ok,#2e7d32)'}"></div></div>`}</td>
        <td><span class="badge ${RNV_KS[state][1]}">${esc(tr(RNV_KS[state][0]))}</span></td>
        <td class="small">${k.kr ? `<span data-nt>${esc(k.kr.title)}</span><div class="muted">${esc(k.kr.objective || '')} · <span class="num">${esc(String(+k.kr.current))} / ${esc(String(+k.kr.target))}</span></div>` : '—'}</td></tr>`).join('')}</tbody></table></div>`
      : `<p class="muted small">${esc(tr(own ? 'لا توجد أهداف بعد. أضف هدفا على مؤشر من اللوحات (المبيعات، الربح، الرواتب، السعودة…).' : 'لا توجد أهداف على المؤشرات التي تراها.'))}</p>`}</div>
    <p class="small muted">${esc(tr('«المتوقع حتى اليوم» للأرقام التي تتراكم في الفترة (المبيعات، المصروفات…): المستهدف بنسبة ما مضى من الفترة. الأرقام من لوحات وعد بنفس صلاحياتها وفروعها.'))}</p>`;
  if (!own) return;
  rnvOn(page, 'kbn', () => kpiGoalForm(null));
  rnvOn(page, 'kbr', b => busy(b, async () => { const n = await db.rpc('kpi_refresh', { p_company: S.cid }); toast(tr('تم التحديث') + ': ' + n); route(); }));
  $$('[data-kb]', page).forEach(tr_ => tr_.onclick = () => { const k = rows[+tr_.dataset.kb]; if (k.metric.startsWith('d_')) kpiGoalForm(Object.assign({ active: true }, k)); else location.hash = '#/kpis'; });
};
