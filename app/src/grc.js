/* ---------- 0287: governance, risk, compliance and internal audit (the department review's free gaps) ----------
   #/grc     the GRC centre: dashboard / audit-committee report, risk appetite and KRIs, controls library and tests (RACM),
             regulatory obligations, the annual audit plan, the engagement file (working papers, evidence, samples, document
             requests, findings follow-up), continuous controls monitoring, PDPL registers, business continuity, vendor risk,
             gifts and conflicts of interest, whistleblowing cases, the teams and settings.
   #/mygrc   what a person is asked to do: findings he owns, auditors' document requests, gifts, his yearly disclosure,
             policy drafts waiting for his approval, policy exceptions.
   #/speakup/<token>  the public, anonymous reporting channel (no sign-in; a case number and a secret key to follow up).
   Policy versions / quiz / drafts / exceptions (hrplus.js #/policies) and the board minutes' cycle / calendar / charters
   (gov.js) call the helpers at the end of this file. Legal deadlines are company settings marked «to verify». */
const grcIs = a => !!(S.grc && S.grc.has(a));
// 0422 (owner, 2027-01-02): governance, risk and internal audit from «ريادة». The confidential reports channel stays on every plan: whoever handles it opens «البلاغات» alone
const grcOnP = () => typeof tierOn !== 'function' || tierOn('riyada');
const grcAny = () => grcOnP() && (has('owner', 'admin') || !!(S.grc && S.grc.size));
const grcCasesOnly = () => !grcOnP() && (has('owner') || !!(S.grc && S.grc.has('cases')));
const GRC_AREA = { audit: 'التدقيق الداخلي', risk: 'إدارة المخاطر', compliance: 'الالتزام', cases: 'معالجة البلاغات' };
const WB_CAT = { fraud: 'احتيال', corruption: 'رشوة أو فساد', harassment: 'تحرش أو إساءة', safety: 'السلامة والصحة', discrimination: 'تمييز', data: 'تسريب البيانات أو إساءة استخدامها',
  conflict: 'تعارض مصالح', financial: 'مخالفة مالية أو محاسبية', retaliation: 'انتقام من مبلّغ', other: 'أخرى' };
const WB_ST = { new: 'جديد', acknowledged: 'استُلم', investigating: 'قيد التحقيق', substantiated: 'ثبتت المخالفة', unsubstantiated: 'لم تثبت المخالفة', closed: 'مغلق' };
const WB_RT = { unknown: 'أفضّل عدم الذكر', employee: 'موظف', former: 'موظف سابق', supplier: 'مورد', customer: 'عميل', other: 'أخرى' };
const LMH = { low: 'منخفضة', medium: 'متوسطة', high: 'عالية' };
const OB_CAT = { labor: 'العمل', companies: 'الشركات', tax: 'الضريبة', zakat: 'الزكاة', pdpl: 'حماية البيانات الشخصية', cyber: 'الأمن السيبراني', sector: 'تنظيم القطاع',
  health_safety: 'السلامة والصحة المهنية', environment: 'البيئة', other: 'أخرى' };
const OB_FREQ = { once: 'مرة واحدة', ongoing: 'مستمر', monthly: 'شهري', quarterly: 'ربع سنوي', semiannual: 'نصف سنوي', annual: 'سنوي' };
const CT_FREQ = { event: 'عند كل عملية', daily: 'يومي', weekly: 'أسبوعي', monthly: 'شهري', quarterly: 'ربع سنوي', semiannual: 'نصف سنوي', annual: 'سنوي' };
const OB_ST = { not_assessed: 'لم يُقيّم', compliant: 'ملتزم', partial: 'التزام جزئي', non_compliant: 'غير ملتزم', na: 'لا ينطبق' };
const RC_ST = { new: 'جديد', assessing: 'قيد الدراسة', implemented: 'طُبّق', not_applicable: 'لا ينطبق' };
const CT_KIND = { preventive: 'وقائي', detective: 'كاشف', corrective: 'تصحيحي' };
const CT_NAT = { manual: 'يدوي', automated: 'آلي', it_dependent: 'يدوي يعتمد على النظام' };
const EFF = { not_tested: 'لم يُختبر', effective: 'فعّال', partial: 'فعّال جزئيا', ineffective: 'غير فعّال' };
const CEFF = { none: 'لا توجد ضوابط', weak: 'ضعيفة', adequate: 'كافية', strong: 'قوية' };
const KRI_M = { turnover: 'معدل دوران الموظفين ٪', saudization: 'نسبة السعودة ٪', overdue_ar: 'الذمم المتأخرة (ريال)', top_customer: 'حصة أكبر عميل من المبيعات ٪',
  it_overdue: 'طلبات الدعم التقني المتأخرة', findings_overdue: 'ملاحظات التدقيق المتأخرة', slow_stock: 'أصناف المخزون الراكد', overdue_ap: 'مستحقات موردين متأخرة (ريال)', cash_months: 'شهور يغطيها النقد', net_margin: 'هامش صافي الربح ٪ (12 شهرا)', payroll_ratio: 'الرواتب من الإيرادات ٪ (12 شهرا)', sales_growth: 'نمو المبيعات ٪ (90 يوما مقابل السنة الماضية)', absence: 'نسبة الغياب ٪ (30 يوما)', docs_expired: 'مستندات منتهية', contracts_expiring: 'عقود تنتهي خلال 60 يوما',
  tickets_open: 'تذاكر عملاء مفتوحة', qc_reject: 'نسبة المرفوض في الفحص ٪', safety_incidents: 'حوادث السلامة (سنة)', risk_actions_late: 'إجراءات مخاطر متأخرة', resolutions_late: 'قرارات مجلس متأخرة', capa_late: 'إجراءات تصحيحية متأخرة', legal_claims: 'مطالبات قضائية ضد المنشأة (ريال)', manual: 'يُدخل يدويا' };
const KRI_LV = { ok: ['ضمن الحد', 'ok'], warn: ['إنذار', 'wait'], breach: ['تجاوز الحد', 'bad'] };
const UNI_KIND = { unit: 'إدارة', process: 'عملية', system: 'نظام', project: 'مشروع', branch: 'فرع', other: 'أخرى' };
const PLAN_ST = { draft: 'مسودة', submitted: 'مقدمة', approved: 'معتمدة' };
const STEP_C = { pending: 'لم يُنفّذ', satisfactory: 'مرضٍ', exception: 'استثناء', na: 'لا ينطبق' };
const SMP_SRC = { sales_invoices: 'فواتير المبيعات', purchase_bills: 'فواتير المشتريات', payments: 'المدفوعات والمقبوضات', journal_entries: 'القيود اليومية' };
const FND_ST = { open: 'مفتوحة', in_progress: 'قيد المعالجة', verifying: 'بانتظار تحقق المدقق', closed: 'مغلقة' };
const CCM_R = { void_sales: 'فاتورة مبيعات ملغاة', void_bill: 'فاتورة مشتريات ملغاة', je_reversal: 'قيد عكسي', manual_je_large: 'قيد يدوي كبير', sod_bill_pay: 'نفس الشخص سجّل الفاتورة ودفعها', deleted_record: 'سجل محذوف' };
const CCM_ST = { open: 'بانتظار المراجعة', justified: 'مبرر', issue: 'مخالفة' };
const DSR_K = { access: 'الاطلاع', copy: 'نسخة من البيانات', correction: 'تصحيح', deletion: 'إتلاف', objection: 'اعتراض على المعالجة', withdraw_consent: 'سحب الموافقة', other: 'أخرى' };
const DSR_ST = { open: 'مفتوح', in_progress: 'قيد المعالجة', extended: 'مُدد', done: 'منجز', rejected: 'مرفوض' };
const BR_ST = { open: 'مفتوح', contained: 'تم احتواؤه', closed: 'مغلق' };
const EX_K = { tabletop: 'تمرين نظري', walkthrough: 'مراجعة الخطوات', simulation: 'محاكاة', full: 'تمرين كامل' };
const EX_R = { passed: 'ناجح', partial: 'ناجح جزئيا', failed: 'لم ينجح' };
const V_TIER = { critical: 'حرج', high: 'عالٍ', medium: 'متوسط', low: 'منخفض' };
const V_ST = { pending: 'بانتظار التقييم', approved: 'معتمد', conditional: 'معتمد بشروط', rejected: 'مرفوض' };
const V_RES = { pass: 'مقبول', conditional: 'مقبول بشروط', fail: 'غير مقبول' };
const V_CERT = { iso27001: 'ISO 27001', iso9001: 'ISO 9001', insurance: 'وثيقة تأمين', cr: 'السجل التجاري', zakat: 'شهادة الزكاة', gosi: 'شهادة التأمينات', saudization: 'شهادة السعودة', license: 'ترخيص', other: 'أخرى' };
const V_Q = ['لدى المورد سياسة مكتوبة لأمن المعلومات', 'يقصر الوصول إلى بياناتنا على موظفيه المعنيين', 'يحتفظ بنسخ احتياطية ويختبر استعادتها', 'يبلغنا عن أي حادثة تمس بياناتنا دون تأخير',
  'بياناتنا محفوظة داخل المملكة أو بموافقتنا المكتوبة', 'سجله التجاري وتراخيصه سارية', 'لا توجد قضايا أو مخالفات جوهرية معلنة ضده', 'لديه خطة لاستمرارية الأعمال', 'يلتزم بمدونة سلوك ومكافحة الرشوة', 'لديه تأمين مناسب لطبيعة الخدمة'];
const GIFT_D = { received: 'مستلمة', given: 'مقدمة', offered_declined: 'عُرضت ورُفضت' };
const GIFT_ST = { declared: 'مفصح عنها', approved: 'مقبولة', rejected: 'مرفوضة', returned: 'أُعيدت' };
const GCAL_K = { meeting: 'اجتماع', report: 'تقرير', disclosure: 'إفصاح', evaluation: 'تقييم', assembly: 'جمعية عامة', other: 'أخرى' };
const RISK_ALL = () => Object.assign({ all: 'كل الفئات' }, RISK_CAT);
const lab = (m, k) => esc(tr(m[k] || k || '—'));
const bdg = (t, c) => `<span class="badge ${c || ''}">${esc(tr(t))}</span>`;
const effB = v => bdg(EFF[v] || v, v === 'effective' ? 'ok' : v === 'ineffective' ? 'bad' : v === 'partial' ? 'wait' : '');
let GRC_US = [];
const uName = u => (GRC_US.find(x => x.user_id === u) || {}).name || '';

/* a register's form from a list of fields: [key, label, type, options] (type: text, area, date, num, sel, opt (with an empty choice), chk, url, user) */
function grcIn(f, r) {
  const [k, t, type, o] = f, v = r ? r[k] : (o && o.def !== undefined ? o.def : null), req = o && o.req ? ' required' : '', mx = (o && o.max) || 200;
  if (type === 'area') return field(t, `<textarea name="${k}" rows="${(o && o.rows) || 2}" maxlength="${(o && o.max) || 2000}"${req}>${esc(v == null ? '' : v)}</textarea>`, 'wide');
  if (type === 'date') return field(t, `<input type="date" name="${k}" value="${esc(v || '')}"${req}>`);
  if (type === 'num') return field(t, `<input type="number" name="${k}" step="any" ${o && o.min != null ? `min="${o.min}"` : ''} ${o && o.mx != null ? `max="${o.mx}"` : ''} value="${v == null ? '' : esc(v)}"${req}>`);
  if (type === 'sel' || type === 'opt') { const m = typeof o.m === 'function' ? o.m() : o.m;
    return field(t, `<select name="${k}"${req}>${type === 'opt' ? '<option value="">—</option>' : ''}${Object.entries(m).map(([a, b]) => opt(a, tr(b), v == null ? (o.def || '') : v)).join('')}</select>`); }
  if (type === 'user') return field(t, `<select name="${k}"${req}>${none(v || '')}${GRC_US.map(u => opt(u.user_id, uN(u.name), v || '')).join('')}</select>`);
  if (type === 'chk') return `<label class="row" style="gap:8px"><input type="checkbox" name="${k}" style="width:auto" ${v ? 'checked' : ''}> ${esc(tr(t))}</label>`;
  if (type === 'url') return field(t, `<input name="${k}" type="url" dir="ltr" maxlength="500" placeholder="https://" value="${esc(v || '')}">`, 'wide');
  return field(t, inp(k, v, `maxlength="${mx}"${req}`), o && o.wide ? 'wide' : '');
}
const grcVal = (type, x) => type === 'chk' ? !!x : type === 'num' ? (x === '' || x == null ? null : +x) : type === 'sel' ? x : blank(typeof x === 'string' ? x.trim() : x);
function grcForm(table, title, fields, r, more) {
  return dlg(r ? (uT(r.title) || uN(r.name) || uN(r.activity) || r.no || tr(title)) : tr(title), `<div class="fg">${fields.map(f => grcIn(f, r)).join('')}</div>${(more && more.note) ? `<p class="muted small">${esc(tr(more.note))}</p>` : ''}`, async f => {
    const row = {}; fields.forEach(([k, , type]) => { row[k] = grcVal(type, f[k]); });
    if (more && more.fix) more.fix(row, f);
    if (r) await db.upd(table, { id: 'eq.' + r.id }, row); else await db.ins(table, Object.assign(row, { company_id: S.cid }, (more && more.add) || {}));
  }, { wide: true });
}
const grcCard = (id, title, btn, body) => `<div class="card" id="${id}" style="margin-bottom:14px"><div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:6px"><h2>${esc(tr(title))}</h2>${btn || ''}</div>${body}</div>`;
const grcBtn = (id, t, pri) => `<button type="button" class="btn sm ${pri ? 'pri' : ''}" id="${id}">${esc(tr(t))}</button>`;
const grcFile = f => new Promise((ok, no) => { if (!f) { no(new Error(tr('اختر ملفا'))); return; } if (f.size > 15 * 1024 * 1024) { no(new Error(tr('الملف أكبر من 15 ميجابايت'))); return; }
  const r = new FileReader(); r.onload = () => ok(String(r.result).split(',')[1]); r.onerror = () => no(new Error(tr('تعذّر قراءة الملف'))); r.readAsDataURL(f); });
async function grcEvidenceGet(id) {
  try { const f = await fileBytes('audit_evidence', id); govSave(f.u, f.name, f.mime);
  } catch (e) { toast(e.message); }
}

// «زائدة» 2026-12-22: a plan without a board (below «ريادة» since 0359, tierOn('riyada')) has no audit committee nor board secretariat:
// the committee's report is «تقرير الإدارة» and approvals are the owner's
const GRC_AC = { 'اللوحة وتقرير لجنة المراجعة': 'اللوحة وتقرير الإدارة', 'تقارير لجنة المراجعة': 'تقارير الإدارة', 'طباعة تقرير لجنة المراجعة': 'طباعة تقرير الإدارة', 'تقرير لجنة المراجعة': 'تقرير الإدارة',
  'يعتمد الحدود المالك أو مجلس الإدارة عبر أمانة المجلس. الدرجة = الاحتمال × الأثر (1–25)، ويُقارن بها الخطر المتبقي.': 'يعتمد الحدود المالك. الدرجة = الاحتمال × الأثر (1–25)، ويُقارن بها الخطر المتبقي.',
  'يعتمد الخطة المالك أو لجنة المراجعة عبر أمانة المجلس، لا فريق التدقيق نفسه. تغيير الخطة بعد اعتمادها يُسجّل في سجل التغييرات.': 'يعتمد الخطة المالك، لا فريق التدقيق نفسه. تغيير الخطة بعد اعتمادها يُسجّل في سجل التغييرات.' };
const grcAC = t => tierOn('riyada') ? t : GRC_AC[t] || t;
// 0338 (f2): one page each for «المخاطر والالتزام» (#/grc) and «التدقيق الداخلي» (#/iaudit), the board apart (#/gov); the risk register,
// its appetite, residual risk and KRIs are one tab («سجل المخاطر وشهيتها»; old links t=reg and #/audit open it)
const GRC_AUD = new Set(['plan', 'charter', 'eng', 'find', 'lists', 'hours', 'ccm', 'creport']), GRC_BOTH = new Set(['dash', 'team']);
VIEWS['#/grc'] = (page, arg, q) => grcView(page, arg, q, 'risk');
// calendar months: 15 June and six months is 15 December, and the 31st falls on the month's last day
const grcAddMonths = (d, n) => { const [y, m, dd] = String(d).slice(0, 10).split('-').map(Number), last = new Date(Date.UTC(y, m + n, 0)).getUTCDate(); return new Date(Date.UTC(y, m - 1 + n, Math.min(dd, last))).toISOString().slice(0, 10); };
VIEWS['#/iaudit'] = (page, arg, q) => grcView(page, arg, q, 'audit');
async function grcView(page, arg, q, sect) {
  const direct = !!(S.ta && S.ta.direct);   // 0307: the independent member receives reports directly
  const only = direct || grcCasesOnly();
  if (!grcOnP() && (!only || sect === 'audit')) { page.innerHTML = tierNote('riyada'); return; }
  if (!grcAny() && !only) { page.innerHTML = `<div class="note">${esc(tr('هذه الصفحة لفرق المخاطر والالتزام والتدقيق الداخلي.'))} <a href="#/mygrc">${esc(tr('مهامي في الحوكمة والالتزام'))}</a></div>`; return; }
  const t0 = q && q.get && q.get('t'); if (t0 && !GRC_BOTH.has(t0)) sect = GRC_AUD.has(t0) ? 'audit' : 'risk';
  const tab = !grcAny() ? 'cases' : t0 === 'reg' ? 'risk' : t0 || (sect === 'audit' ? 'plan' : 'dash'), base = sect === 'audit' ? '#/iaudit' : '#/grc';
  GRC_US = await memberNames();
  const owner = has('owner'), adm = has('owner', 'admin'), named = owner && !grcIs('cases') ? await db.get('grc_team', { company_id: 'eq.' + S.cid, area: 'eq.cases', select: 'user_id' }).catch(() => []) : [];
  const canCases = direct || grcIs('cases') || (owner && !named.length);   // the owner handles reports only while no handler is named
  const TABS0 = !grcAny() ? [['cases', 'البلاغات']] : [['dash', grcAC('اللوحة وتقرير لجنة المراجعة')], ['creport', grcAC('تقارير لجنة المراجعة')], ['find', 'كل الملاحظات'], ['risk', 'سجل المخاطر وشهيتها'], ['losses', 'الحوادث والخسائر'], ['controls', 'الضوابط واختبارها'], ['csa', 'التقييم الذاتي للضوابط'], ['oblig', 'الالتزامات التنظيمية'], ['plan', 'خطة التدقيق السنوية'], ['charter', 'ميثاق التدقيق والجودة'],
    ['eng', 'ملف عمل التدقيق'], ['lists', 'قوائم التدقيق'], ['hours', 'ساعات المدققين'], ['ccm', 'المراقبة المستمرة'], ['pdpl', 'حماية البيانات الشخصية'], ['bcm', 'استمرارية الأعمال'], ['vendors', 'مخاطر الموردين'], ['ai', 'أنظمة الذكاء الاصطناعي'], ['ethics', 'الهدايا وتعارض المصالح'],
    ...(canCases ? [['cases', 'البلاغات']] : []), ...(adm ? [['team', 'الفرق والإعدادات']] : [])];
  const TABS = !grcAny() ? TABS0 : TABS0.filter(([k]) => GRC_BOTH.has(k) || (sect === 'audit') === GRC_AUD.has(k));
  page.innerHTML = `<div class="head"><div><h1>${esc(tr(sect === 'audit' ? 'التدقيق الداخلي' : 'المخاطر والالتزام'))}</h1><div class="muted">${esc(tr(sect === 'audit' ? 'خطة التدقيق السنوية وميثاقه، وملفات المهام وأوراق العمل والعينات، والملاحظات ومتابعتها، والمراقبة المستمرة، وتقارير اللجنة.' : 'سجل المخاطر وشهيتها، والحوادث والخسائر، والضوابط، والالتزامات التنظيمية، وحماية البيانات، واستمرارية الأعمال، والموردون، والبلاغات السرية.'))}</div></div>
      <div class="row">${grcAny() ? `<button type="button" class="btn" id="grclog">${esc(tr('سجل التغييرات'))}</button>` : ''}<a class="btn" href="#/mygrc">${esc(tr('مهامي في الحوكمة والالتزام'))}</a></div></div>
    <nav class="tabs ctabs" style="margin-bottom:12px;flex-wrap:wrap">${TABS.map(([k, t]) => `<a href="${base}?t=${k}" class="${k === tab ? 'on' : ''}">${esc(tr(t))}</a>`).join('')}</nav><div id="grcb"></div>`;
  if ($('#grclog', page)) $('#grclog', page).onclick = () => areaLog('grc');
  const box = $('#grcb', page), fn = GRC_TABS[tab];
  if (!fn) return;
  // 0371: once an audit team is named, the owner reads and the auditors write (0307): say it, and hide the forms the database would refuse
  if (sect === 'audit' && !GRC_BOTH.has(tab) && !grcIs('audit') && (await db.get('grc_team', { company_id: 'eq.' + S.cid, area: 'eq.audit', select: 'user_id', limit: 1 }).catch(() => [])).length)
    roGate(page, false, 'تطلع على سجلات التدقيق الداخلي دون تعديل: يكتبها فريق التدقيق الذي عيّنه المالك.', null);
  try { await fn(box, q); } catch (e) { box.innerHTML = `<div class="err">${esc(e.message)}</div>`; }
}

const GRC_TABS = {
  async ai(box, q) { return VIEWS['#/aireg'](box, 'tab', q); },   // 0377: the register of AI systems (aireg.js)
  // «زائدة» 2026-12-22: the risk register with its heat map and the external auditor's access (extras7.js, was #/audit);
  // 0338: one risk page — the register on top, then appetite, residual risk and KRIs (riskAp)
  async reg(box, q) { return GRC_TABS.risk(box, q); },
  async risk(box, q) {
    box.innerHTML = '<div id="grreg"></div><div id="grap" style="margin-top:14px"></div>';
    await auditRiskReg($('#grreg', box)); return GRC_TABS.riskAp($('#grap', box), q);
  },
  /* ---- the dashboard and the audit committee's report ---- */
  async dash(box) {
    const d = await db.rpc('grc_dashboard', { p_company: S.cid }), w = d.whistle || {}, fi = d.findings || {}, c = d.compliance || {}, pv = d.privacy || {}, ag = fi.aging || {};
    const k = (t, v, bad) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num ${bad && v ? 'bad' : ''}">${v == null ? '—' : v}</div></div>`;
    const arrow = r => r.prev == null ? '' : r.score > r.prev ? ' <span class="bad" title="↑">▲</span>' : r.score < r.prev ? ' <span class="ok" title="↓">▼</span>' : ' <span class="muted">=</span>';
    box.innerHTML = `<div class="row" style="justify-content:flex-end;margin-bottom:8px">${grcBtn('gdp', grcAC('طباعة تقرير لجنة المراجعة'), 1)}</div><div id="gdr">
      <div class="grid" style="margin-bottom:14px">${k('مخاطر مفتوحة', d.risks_open)}${k('تتجاوز شهية المخاطر', d.over_appetite, 1)}${k('مؤشرات تجاوزت حدها', d.kri_breach, 1)}${k('ملاحظات تدقيق مفتوحة', fi.open)}
        ${k('ملاحظات متأخرة', fi.overdue, 1)}${k('بلاغات مفتوحة', w.open)}${k('التزامات مستحقة خلال أسبوعين', c.due, 1)}${k('طلبات أصحاب البيانات المتأخرة', pv.dsr_late, 1)}</div>
      <div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,340px),1fr));gap:14px;align-items:start">
        ${grcCard('gd1', 'أعلى المخاطر واتجاهها', '', tbl([{ t: 'الخطر', h: r => esc(uT(r.title)) + `<div class="small muted">${lab(RISK_CAT, r.category)}</div>` }, { t: 'المتأصل', r: 1, h: r => String(r.inherent) },
          { t: 'المتبقي', r: 1, h: r => { const [t, cl] = riskLevel(r.score); return `<span class="num">${r.score}</span> ${bdg(t, cl)}${arrow(r)}`; } }], d.risks || [], { empty: 'لا توجد مخاطر مسجلة' }))}
        ${grcCard('gd2', 'خطة التدقيق السنوية', '', d.plan ? `<p>${esc(tr('السنة'))} <b class="num">${d.plan.year}</b> · ${bdg(PLAN_ST[d.plan.status], d.plan.status === 'approved' ? 'ok' : 'wait')}${d.plan.approved_on ? ' <span class="small muted num">' + esc(d.plan.approved_on) + '</span>' : ''}</p>
          <p class="small">${esc(tr('البنود'))} <b class="num">${d.plan.items}</b> · ${esc(tr('بدأت'))} <b class="num">${d.plan.started}</b> · ${esc(tr('صدر تقريرها'))} <b class="num">${d.plan.done}</b></p>
          <p class="small">${esc(tr('الساعات المخططة'))} <b class="num">${d.plan.planned_hours}</b> · ${esc(tr('الساعات الفعلية'))} <b class="num">${d.plan.actual_hours}</b></p>` : `<p class="muted small">${esc(tr('لا توجد خطة لهذه السنة'))}</p>`)}
        ${grcCard('gd3', 'تقادم ملاحظات التدقيق المفتوحة', '', tbl([{ t: 'الأهمية', h: x => lab(LMH, x[0]) }, { t: 'لم يحن موعدها', r: 1, h: x => String(x[1].not_due) }, { t: '1–30', r: 1, h: x => String(x[1].d30) },
          { t: '31–90', r: 1, h: x => String(x[1].d90) }, { t: '91–180', r: 1, h: x => String(x[1].d180) }, { t: 'أكثر من 180', r: 1, h: x => String(x[1].over) }, { t: 'مُددت', r: 1, h: x => String(x[1].extended) }],
          ['high', 'medium', 'low'].filter(r => ag[r]).map(r => [r, ag[r]]), { empty: 'لا توجد ملاحظات مفتوحة' }) + `<p class="small muted">${esc(tr('بالأيام بعد الموعد المحدد'))} · ${esc(tr('بانتظار تحقق المدقق'))}: <b class="num">${fi.verifying || 0}</b></p>`)}
        ${grcCard('gd4', 'البلاغات (أعداد فقط)', '', `<p class="small">${esc(tr('هذه السنة'))} <b class="num">${w.this_year || 0}</b> · ${esc(tr('مفتوحة'))} <b class="num">${w.open || 0}</b> · ${esc(tr('ثبتت المخالفة'))} <b class="num">${w.substantiated || 0}</b></p>
          <p class="small">${esc(tr('تأخر الاستلام'))} <b class="num ${w.ack_late ? 'bad' : ''}">${w.ack_late || 0}</b> · ${esc(tr('تأخرت المعالجة'))} <b class="num ${w.resolve_late ? 'bad' : ''}">${w.resolve_late || 0}</b> · ${esc(tr('ادعاء انتقام'))} <b class="num ${w.retaliation ? 'bad' : ''}">${w.retaliation || 0}</b></p>
          <p class="small">${esc(tr('متوسط أيام المعالجة'))} <b class="num">${w.avg_days == null ? '—' : w.avg_days}</b></p>
          <p class="small muted">${Object.entries(w.by_category || {}).map(([a, n]) => lab(WB_CAT, a) + ' <span class="num">' + n + '</span>').join(' · ')}</p>`)}
        ${grcCard('gd5', 'الالتزام والضوابط', '', `<p class="small">${Object.entries(c.by_status || {}).map(([a, n]) => lab(OB_ST, a) + ' <b class="num">' + n + '</b>').join(' · ') || esc(tr('لا توجد التزامات مسجلة'))}</p>
          <p class="small">${esc(tr('تغييرات تنظيمية قيد الدراسة'))} <b class="num">${c.reg_changes || 0}</b> · ${esc(tr('ضوابط غير فعالة'))} <b class="num ${c.controls_ineffective ? 'bad' : ''}">${c.controls_ineffective || 0}</b> · ${esc(tr('ضوابط رئيسية لم تُختبر'))} <b class="num">${c.controls_untested || 0}</b> · ${esc(tr('استثناءات بانتظار المراجعة'))} <b class="num">${c.exceptions_open || 0}</b></p>`)}
        ${grcCard('gd6', 'حماية البيانات والقضايا والموردون', '', `<p class="small">${esc(tr('طلبات أصحاب البيانات المفتوحة'))} <b class="num">${pv.dsr_open || 0}</b> · ${esc(tr('حوادث تسرب مفتوحة'))} <b class="num">${pv.breaches_open || 0}</b> · ${esc(tr('تأخر إبلاغ الجهة المختصة'))} <b class="num ${pv.breach_notify_late ? 'bad' : ''}">${pv.breach_notify_late || 0}</b> · ${esc(tr('عمليات نقل خارج المملكة'))} <b class="num">${pv.transfers || 0}</b></p>
          <p class="small">${esc(tr('قضايا مفتوحة'))} <b class="num">${(d.legal || {}).open || 0}</b> · ${esc(tr('مطالبات ضد المنشأة'))} <b>${money((d.legal || {}).claims || 0)}</b></p>
          <p class="small">${esc(tr('موردون حرجون'))} <b class="num">${(d.vendors || {}).critical || 0}</b> · ${esc(tr('حان إعادة تقييمهم'))} <b class="num">${(d.vendors || {}).review_due || 0}</b> · ${esc(tr('شهادات تنتهي خلال 30 يوما'))} <b class="num">${(d.vendors || {}).certs_expiring || 0}</b></p>
          <p class="small">${esc(tr('عمليات حرجة'))} <b class="num">${(d.bcm || {}).critical || 0}</b> · ${esc(tr('خطط استمرارية'))} <b class="num">${(d.bcm || {}).plans || 0}</b> · ${esc(tr('تمارين حان موعدها'))} <b class="num">${(d.bcm || {}).exercises_due || 0}</b></p>
          <p class="small">${esc(tr('هدايا بانتظار القرار'))} <b class="num">${(d.ethics || {}).gifts_pending || 0}</b> · ${esc(tr('إفصاحات لم تُقدّم'))} <b class="num">${(d.ethics || {}).coi_missing || 0}</b> · ${esc(tr('استثناءات سياسات بانتظار القرار'))} <b class="num">${(d.ethics || {}).policy_exceptions || 0}</b></p>`)}
      <div id="gdaib" style="grid-column:1/-1"></div></div></div>`;
    VIEWS['#/aireg']($('#gdaib', box), 'dash').catch(() => {});
    $('#gdp', box).onclick = () => { const n = document.createElement('div'); n.innerHTML = `<p>${esc(tr('بتاريخ'))} <span class="num">${esc(d.as_of)}</span></p>` + $('#gdr', box).innerHTML; printBlock(n, tr(grcAC('تقرير لجنة المراجعة'))); };
  },

  /* ---- risk appetite, residual risk and KRIs ---- */
  async riskAp(box) {
    const [ap, over, risks, kris, ra] = await Promise.all([db.get('risk_appetite', { company_id: 'eq.' + S.cid, order: 'category' }), db.rpc('risk_over_appetite', { p_company: S.cid }),
      db.get('risks', { company_id: 'eq.' + S.cid, status: 'eq.open', order: 'created_at.desc' }), db.get('grc_kris', { company_id: 'eq.' + S.cid, order: 'name' }),
      db.get('risk_assessments', { company_id: 'eq.' + S.cid, order: 'at.desc', limit: 500 })]);
    const res = r => r.res_likelihood && r.res_impact ? r.res_likelihood * r.res_impact : null, canApprove = has('owner') || govTeam();
    box.innerHTML = grcCard('gra', 'شهية المخاطر', grcBtn('gran', '+ حد شهية', 1), tbl([{ t: 'الفئة', h: a => lab(RISK_ALL(), a.category) }, { t: 'أقصى درجة مقبولة', r: 1, h: a => String(a.max_score) },
        { t: 'البيان', h: a => esc(a.statement || '') }, { t: 'الاعتماد', h: a => a.approved_on ? bdg('معتمد', 'ok') + ` <span class="small muted">${esc(uT(a.approved_by_name) || '')} <span class="num">${esc(a.approved_on)}</span></span>` : bdg('بانتظار الاعتماد', 'wait') + (canApprove ? ` <button type="button" class="btn sm" data-apa="${a.id}">${esc(tr('اعتماد'))}</button>` : '') }],
        ap, { onRow: true, empty: 'لم تُحدد شهية المخاطر' }) + `<p class="small muted">${esc(tr(grcAC('يعتمد الحدود المالك أو مجلس الإدارة عبر أمانة المجلس. الدرجة = الاحتمال × الأثر (1–25)، ويُقارن بها الخطر المتبقي.')))}</p>`)
      + grcCard('gro', 'مخاطر تتجاوز الشهية', '', tbl([{ t: 'الخطر', h: x => esc(uT(x.title)) }, { t: 'الفئة', h: x => lab(RISK_CAT, x.category) }, { t: 'الدرجة', r: 1, h: x => `<b class="num bad">${x.score}</b>` }, { t: 'الحد', r: 1, h: x => String(x.appetite) }], over, { empty: 'لا توجد مخاطر تتجاوز الشهية' }))
      + grcCard('grr', 'الخطر المتأصل والمتبقي', '', tbl([{ t: 'الخطر', h: r => esc(uT(r.title)) + `<div class="small muted">${lab(RISK_CAT, r.category)}${r.owner_user ? ' · ' + esc(uName(r.owner_user)) : r.owner ? ' · ' + esc(r.owner) : ''}</div>` },
        { t: 'المتأصل', r: 1, h: r => String(r.likelihood * r.impact) }, { t: 'فاعلية الضوابط', h: r => r.control_eff ? lab(CEFF, r.control_eff) : '—' },
        { t: 'المتبقي', r: 1, h: r => { const s = res(r); if (s == null) return '—'; const [t, c] = riskLevel(s); return `<span class="num">${s}</span> ${bdg(t, c)}`; } },
        { t: 'التقييمات', r: 1, h: r => String(ra.filter(a => a.risk_id === r.id).length) }], risks, { onRow: true, empty: 'لا توجد مخاطر مفتوحة' }) + `<p class="small muted">${esc(tr('تُضاف المخاطر وتُعدّل من سجل المخاطر أعلى هذه الصفحة. كل تغيير في التقييم يُحفظ في سجل التقييمات لرؤية الاتجاه.'))}</p>`)
      + grcCard('grk', 'مؤشرات المخاطر الرئيسية', `<div class="row" style="gap:6px">${grcBtn('grkr', 'تحديث من بيانات وعد')}${grcBtn('grkn', '+ مؤشر', 1)}</div>`, tbl([{ t: 'المؤشر', h: x => esc(uN(x.name)) + `<div class="small muted">${lab(KRI_M, x.metric)}${x.risk_id ? ' · ' + esc(uT((risks.find(r => r.id === x.risk_id) || {}).title) || '') : ''}</div>` },
        { t: 'القيمة', r: 1, h: x => x.last_value == null ? '—' : `<b class="num">${x.last_value}</b>` }, { t: 'الإنذار', r: 1, h: x => x.warn == null ? '—' : String(x.warn) }, { t: 'الحد', r: 1, h: x => (x.direction === 'below' ? '≥ ' : '≤ ') + x.limit_val },
        { t: 'الحالة', h: x => x.last_level ? bdg(...KRI_LV[x.last_level]) : '—' }, { t: '', h: x => `<button type="button" class="btn sm" data-krh="${x.id}">${esc(tr('التاريخ'))}</button>` + (x.metric === 'manual' ? ` <button type="button" class="btn sm" data-krv="${x.id}">${esc(tr('تسجيل قيمة'))}</button>` : '') }],
        kris, { onRow: true, empty: 'لا توجد مؤشرات' }) + `<p class="small muted">${esc(tr('تُحسب المؤشرات من أرقام وعد الحية على مستوى المنشأة. تجاوز الحد يقدّم موعد مراجعة الخطر المرتبط إلى اليوم.'))}</p>`);
    const apForm = a => grcForm('risk_appetite', 'حد شهية', [['category', 'الفئة', 'sel', { m: RISK_ALL, def: 'all' }], ['max_score', 'أقصى درجة مقبولة (1–25)', 'num', { min: 1, mx: 25, req: 1 }], ['statement', 'بيان الشهية', 'area']], a);
    $('#gran', box).onclick = () => apForm(null);
    bindRows($('#gra', box), ap, apForm);
    $$('[data-apa]', box).forEach(b => b.onclick = e => { e.stopPropagation(); busy(b, async () => { try { await db.rpc('risk_appetite_approve', { p_id: b.dataset.apa }); toast(tr('اعتُمد')); route(); } catch (er) { toast(er.message); } }); });
    bindRows($('#grr', box), risks, r => {
      const hist = ra.filter(a => a.risk_id === r.id).slice(0, 8);
      grcForm('risks', 'تقييم الخطر المتبقي', [['res_likelihood', 'الاحتمال بعد الضوابط (1–5)', 'num', { min: 1, mx: 5 }], ['res_impact', 'الأثر بعد الضوابط (1–5)', 'num', { min: 1, mx: 5 }],
        ['control_eff', 'فاعلية الضوابط', 'opt', { m: CEFF }], ['owner_user', 'مالك الخطر (مستخدم)', 'user']], r);
      $('#mform .fg').insertAdjacentHTML('afterend', `<h3 style="font-size:15px">${esc(tr('سجل التقييمات'))}</h3>${tbl([{ t: 'التاريخ', h: a => fdate(a.at) }, { t: 'المتأصل', r: 1, h: a => String(a.likelihood * a.impact) },
        { t: 'المتبقي', r: 1, h: a => a.res_likelihood ? String(a.res_likelihood * a.res_impact) : '—' }, { t: 'بواسطة', h: a => esc(uT(a.by_name) || '') }], hist, { empty: 'لا توجد تقييمات' })}`);
    });
    const kriForm = x => grcForm('grc_kris', 'مؤشر خطر', [['name', 'اسم المؤشر', 'text', { req: 1, max: 150 }], ['metric', 'المقياس', 'sel', { m: KRI_M, def: 'turnover' }], ['risk_id', 'الخطر المرتبط', 'opt', { m: Object.fromEntries(risks.map(r => [r.id, r.title])) }],
      ['direction', 'يُنذر عندما تكون القيمة', 'sel', { m: { above: 'أعلى من الحد', below: 'أقل من الحد' }, def: 'above' }], ['warn', 'حد الإنذار', 'num'], ['limit_val', 'الحد الأقصى المقبول', 'num', { req: 1 }], ['active', 'نشط', 'chk', { def: true }]], x);
    $('#grkn', box).onclick = () => kriForm(null);
    bindRows($('#grk', box), kris, kriForm);
    $('#grkr', box).onclick = () => busy($('#grkr', box), async () => { try { const r = await db.rpc('kri_refresh', { p_company: S.cid }); toast(tr('تم التحديث') + (r && r.breach ? ' · ' + tr('تجاوز الحد') + ' ' + r.breach : '')); route(); } catch (e) { toast(e.message); } });
    $$('[data-krh]', box).forEach(b => b.onclick = e => { e.stopPropagation(); kriHistory(kris.find(x => x.id === b.dataset.krh)); });
    $$('[data-krv]', box).forEach(b => b.onclick = e => { e.stopPropagation(); dlg(tr('تسجيل قيمة'), `<div class="fg">${field('القيمة', '<input type="number" step="any" name="v" required>')}</div>`, async f => { await db.rpc('kri_record', { p_kri: b.dataset.krv, p_value: +f.v }); }); });
  },

  /* ---- controls library, links (RACM) and tests ---- */
  async controls(box) {
    const [cs, links, tests, risks, obs, pols] = await Promise.all([db.get('grc_controls', { company_id: 'eq.' + S.cid, order: 'code' }), db.get('grc_links', { company_id: 'eq.' + S.cid }),
      db.get('grc_control_tests', { company_id: 'eq.' + S.cid, order: 'tested_on.desc' }), db.get('risks', { company_id: 'eq.' + S.cid, order: 'title', select: 'id,title,status,likelihood,impact,res_likelihood,res_impact' }),
      db.get('grc_obligations', { company_id: 'eq.' + S.cid, order: 'code', select: 'id,code,title' }), db.get('policies', { company_id: 'eq.' + S.cid, order: 'title', select: 'id,title' })]);
    const now = today(), ctl = id => cs.find(c => c.id === id) || {};
    const racm = risks.filter(r => r.status === 'open').map(r => ({ r, cs: links.filter(l => l.risk_id === r.id).map(l => ctl(l.control_id)) }));
    box.innerHTML = grcCard('gcc', 'مكتبة الضوابط', grcBtn('gccn', '+ ضابط', 1), tbl([{ t: 'الضابط', h: c => `<span class="num">${esc(c.code || '')}</span> ${esc(uT(c.title))}${c.key_control ? ' ' + bdg('رئيسي', 'wait') : ''}${c.active ? '' : ' ' + bdg('موقوف')}<div class="small muted">${esc(c.process || '')} · ${lab(CT_KIND, c.kind)} · ${lab(CT_NAT, c.nature)} · ${lab(CT_FREQ, c.frequency)}</div>` },
        { t: 'المالك', h: c => esc(c.owner_user ? uName(c.owner_user) : uN(c.owner_name) || '—') }, { t: 'التصميم', h: c => effB(c.design) }, { t: 'التشغيل', h: c => effB(c.operating) },
        { t: 'الاختبار القادم', h: c => fdate(c.next_test) + (c.next_test && c.next_test < now ? ' ' + bdg('حان', 'bad') : '') }, { t: 'الروابط', r: 1, h: c => String(links.filter(l => l.control_id === c.id).length) }], cs, { onRow: true, empty: 'لا توجد ضوابط' }))
      + grcCard('gcr', 'مصفوفة المخاطر والضوابط', '', tbl([{ t: 'الخطر', h: x => esc(uT(x.r.title)) }, { t: 'المتأصل', r: 1, h: x => String(x.r.likelihood * x.r.impact) },
        { t: 'الضوابط', h: x => x.cs.map(c => `${esc(uT(c.title) || '')} ${effB(c.operating)}`).join('<br>') || bdg('بلا ضابط', 'bad') }], racm, { empty: 'لا توجد مخاطر مفتوحة' }));
    const form = c => grcForm('grc_controls', 'ضابط', [['code', 'الرمز (يُولّد إن تُرك فارغا)', 'text', { max: 30 }], ['title', 'الضابط', 'text', { req: 1, wide: 1 }], ['process', 'العملية', 'text', { max: 150 }],
      ['kind', 'النوع', 'sel', { m: CT_KIND, def: 'preventive' }], ['nature', 'الطبيعة', 'sel', { m: CT_NAT, def: 'manual' }], ['frequency', 'التكرار', 'sel', { m: CT_FREQ, def: 'monthly' }],
      ['owner_user', 'مالك الضابط (مستخدم)', 'user'], ['owner_name', 'أو اسم المالك', 'text', { max: 150 }], ['next_test', 'موعد الاختبار القادم', 'date'], ['description', 'الوصف وطريقة التنفيذ', 'area'],
      ['key_control', 'ضابط رئيسي', 'chk'], ['active', 'نشط', 'chk', { def: true }]], c);
    $('#gccn', box).onclick = () => form(null);
    bindRows($('#gcc', box), cs, c => {
      const ls = links.filter(l => l.control_id === c.id), ts = tests.filter(t => t.control_id === c.id);
      const lt = l => l.risk_id ? tr('خطر') + ': ' + ((risks.find(r => r.id === l.risk_id) || {}).title || '') : l.obligation_id ? tr('متطلب') + ': ' + ((obs.find(o => o.id === l.obligation_id) || {}).title || '') : tr('سياسة') + ': ' + ((pols.find(p => p.id === l.policy_id) || {}).title || '');
      const d = modal(uT(c.title), `<p class="small">${effB(c.design)} ${effB(c.operating)} · ${esc(tr('آخر اختبار'))} ${fdate(c.last_tested)}</p>${c.description ? `<p class="small" style="white-space:pre-wrap">${esc(uT(c.description))}</p>` : ''}
        <h3 style="font-size:15px">${esc(tr('مرتبط بـ'))}</h3>${ls.map(l => `<div class="small row" style="justify-content:space-between;border-bottom:1px solid var(--line);padding:4px 0"><span>${esc(lt(l))}</span><button type="button" class="btn sm danger" data-gld="${l.id}">${esc(tr('حذف'))}</button></div>`).join('') || `<p class="muted small">${esc(tr('غير مرتبط'))}</p>`}
        <div class="row" style="gap:6px;flex-wrap:wrap;margin-top:6px"><select id="glk" style="width:auto"><option value="">${esc(tr('اربط بخطر أو متطلب أو سياسة'))}</option>
          ${risks.map(r => opt('r:' + r.id, tr('خطر') + ': ' + uT(r.title), '')).join('')}${obs.map(o => opt('o:' + o.id, tr('متطلب') + ': ' + (o.code ? o.code + ' ' : '') + uT(o.title), '')).join('')}${pols.map(p => opt('p:' + p.id, tr('سياسة') + ': ' + uT(p.title), '')).join('')}</select>${grcBtn('glka', 'ربط')}</div>
        <h3 style="font-size:15px">${esc(tr('الاختبارات'))}</h3>${tbl([{ t: 'التاريخ', h: t => fdate(t.tested_on) }, { t: 'النوع', h: t => esc(tr(t.kind === 'design' ? 'تصميم' : 'تشغيل')) }, { t: 'العينة', r: 1, h: t => t.sample_size == null ? '—' : t.exceptions + ' / ' + t.sample_size },
          { t: 'النتيجة', h: t => effB(t.result) }, { t: 'المختبر', h: t => esc(t.tested_by_name || '') }], ts, { empty: 'لم يُختبر' })}
        <div class="row" style="gap:6px;margin-top:8px">${grcBtn('gctn', '+ اختبار', 1)}${grcBtn('gced', 'تعديل الضابط')}</div>`, { wide: true });
      $$('[data-gld]', d).forEach(b => b.onclick = () => busy(b, async () => { await db.del('grc_links', { id: 'eq.' + b.dataset.gld }); d.close(); route(); }));
      $('#glka', d).onclick = () => busy($('#glka', d), async () => { const v = $('#glk', d).value; if (!v) return; const [k, id] = v.split(':');
        try { await db.ins('grc_links', { company_id: S.cid, control_id: c.id, risk_id: k === 'r' ? id : null, obligation_id: k === 'o' ? id : null, policy_id: k === 'p' ? id : null }); d.close(); route(); } catch (e) { toast(e.message); } });
      $('#gced', d).onclick = () => { d.close(); form(c); };
      $('#gctn', d).onclick = () => { d.close(); grcForm('grc_control_tests', 'اختبار ضابط', [['kind', 'نوع الاختبار', 'sel', { m: { operating: 'فاعلية التشغيل', design: 'فاعلية التصميم' }, def: 'operating' }],
        ['tested_on', 'تاريخ الاختبار', 'date', { def: today(), req: 1 }], ['period_from', 'الفترة من', 'date'], ['period_to', 'الفترة إلى', 'date'], ['population', 'حجم المجتمع', 'num', { min: 0 }],
        ['sample_size', 'حجم العينة', 'num', { min: 0 }], ['exceptions', 'الاستثناءات في العينة', 'num', { min: 0, def: 0 }], ['result', 'النتيجة', 'sel', { m: { effective: 'فعّال', partial: 'فعّال جزئيا', ineffective: 'غير فعّال' }, def: 'effective' }],
        ['method', 'طريقة الاختبار', 'area'], ['evidence', 'الأدلة المطلع عليها', 'area']], null, { add: { control_id: c.id }, fix: r => { if (r.exceptions == null) r.exceptions = 0; } }); };
    });
  },

  /* ---- regulatory obligations and changes ---- */
  async oblig(box) {
    const [obs, chk, rc, cds] = await Promise.all([db.get('grc_obligations', { company_id: 'eq.' + S.cid, order: 'code' }), db.get('grc_obligation_checks', { company_id: 'eq.' + S.cid, order: 'checked_on.desc' }),
      db.get('grc_reg_changes', { company_id: 'eq.' + S.cid, order: 'created_at.desc' }), db.rpc('cdoc_brief', { p_company: S.cid }).catch(() => [])]);
    // 0318: a requirement linked to a company document takes its date from it and is alerted once, as the document
    const cdm = Object.fromEntries(cds.map(d => [d.id, coDocName(d) + (d.expiry_date ? ' · ' + d.expiry_date : '')]));
    const now = today(), stB = s => bdg(OB_ST[s], s === 'compliant' ? 'ok' : s === 'non_compliant' ? 'bad' : s === 'partial' ? 'wait' : '');
    box.innerHTML = `<div class="note small" style="margin-bottom:8px">${esc(tr('تواريخ السجل التجاري والرخص التي لها مستند تُسجَّل مرة واحدة في «مستندات المنشأة»، ومنها تنبيه انتهائها، فلا تكررها هنا.'))} <a href="#/companydocs">${esc(tr('مستندات المنشأة'))}</a>${tierOn('riyada') && legalR() ? ` · <a href="#/legal?t=calendar">${esc(tr('تقويم الامتثال'))}</a>` : ''}</div><div class="note" style="margin-bottom:12px">${esc(tr('وعد لا يضع قائمة جاهزة بالمتطلبات: أضف كل متطلب من مصدره الرسمي مع رقم المادة ورابط النص المنشور، حتى يبقى السجل صحيحا وقابلا للتحقق.'))}</div>`
      + grcCard('gob', 'سجل الالتزامات التنظيمية', `<div class="row" style="gap:6px">${grcBtn('gobi', 'استيراد من Excel')}${grcBtn('gobt', 'أسماء أنظمة للبدء')}${grcBtn('gobn', '+ متطلب', 1)}</div>`, tbl([{ t: 'المتطلب', h: o => `<span class="num">${esc(o.code || '')}</span> ${esc(uT(o.title))}${o.active ? '' : ' ' + bdg('موقوف')}<div class="small muted">${esc(o.source)}${o.article ? ' · ' + esc(o.article) : ''} · ${lab(OB_CAT, o.category)}</div>` },
        { t: 'المسؤول', h: o => esc(o.owner_user ? uName(o.owner_user) : uN(o.owner_name) || '—') }, { t: 'التكرار', h: o => lab(OB_FREQ, o.frequency) },
        { t: 'الاستحقاق', h: o => fdate(o.next_due) + (o.company_doc_id ? ` <a class="small" href="#/companydocs" data-stop>${esc(tr('من مستندات المنشأة'))}</a>` : o.next_due && o.next_due <= now ? ' ' + bdg('حان', 'bad') : '') }, { t: 'الحالة', h: o => stB(o.status) }], obs, { onRow: true, empty: 'لا توجد متطلبات مسجلة' }))
      + grcCard('grc2', 'التغييرات التنظيمية', grcBtn('grcn', '+ تغيير', 1), tbl([{ t: 'التغيير', h: x => esc(uT(x.title)) + `<div class="small muted">${esc(x.source)}${x.effective_on ? ' · ' + esc(tr('يسري')) + ' <span class="num">' + esc(x.effective_on) + '</span>' : ''}</div>` },
        { t: 'الأثر', h: x => bdg(LMH[x.impact], x.impact === 'high' ? 'bad' : x.impact === 'medium' ? 'wait' : '') }, { t: 'المسؤول', h: x => esc(uN(x.owner_name) || '—') }, { t: 'الحالة', h: x => lab(RC_ST, x.status) }], rc, { onRow: true, empty: 'لا توجد تغييرات مسجلة' }));
    const form = o => grcForm('grc_obligations', 'متطلب تنظيمي', [['code', 'الرمز (يُولّد إن تُرك فارغا)', 'text', { max: 30 }], ['title', 'المتطلب', 'text', { req: 1, wide: 1 }], ['source', 'النظام أو اللائحة (الاسم الرسمي)', 'text', { req: 1 }],
      ['article', 'المادة', 'text', { max: 100 }], ['regulator', 'الجهة المنظمة', 'text', { max: 150 }], ['category', 'المجال', 'sel', { m: OB_CAT, def: 'other' }], ['source_url', 'رابط النص الرسمي', 'url'],
      ['requirement', 'نص المتطلب أو ملخصه', 'area', { max: 4000 }], ['owner_user', 'المسؤول (مستخدم)', 'user'], ['owner_name', 'أو اسم المسؤول', 'text', { max: 150 }], ['frequency', 'التكرار', 'sel', { m: OB_FREQ, def: 'annual' }],
      ['next_due', 'الاستحقاق القادم', 'date'], ['company_doc_id', 'مستند المنشأة المرتبط (السجل أو الرخصة)', 'opt', { m: cdm }], ['evidence_required', 'الدليل المطلوب', 'area'], ['active', 'نشط', 'chk', { def: true }]], o);
    $('#gobn', box).onclick = () => form(null); on7(box, '#gobi', obImport); on7(box, '#gobt', () => obTemplates(obs));
    bindRows($('#gob', box), obs, o => {
      const cs = chk.filter(c => c.obligation_id === o.id);
      const d = modal(uT(o.title), `<p class="small">${esc(o.source)}${o.article ? ' · ' + esc(o.article) : ''}${o.source_url ? ` · <a href="${esc(o.source_url)}" target="_blank" rel="noopener">${esc(tr('النص الرسمي'))}</a>` : ''} · ${stB(o.status)}</p>
        ${o.requirement ? `<p class="small" style="white-space:pre-wrap">${esc(o.requirement)}</p>` : ''}${o.evidence_required ? `<p class="small"><b>${esc(tr('الدليل المطلوب'))}:</b> ${esc(o.evidence_required)}</p>` : ''}
        <h3 style="font-size:15px">${esc(tr('سجل التقييمات'))}</h3>${tbl([{ t: 'التاريخ', h: c => fdate(c.checked_on) }, { t: 'الحالة', h: c => stB(c.status) }, { t: 'الدليل', h: c => esc(uT(c.evidence) || '') }, { t: 'بواسطة', h: c => esc(uT(c.by_name) || '') }], cs, { empty: 'لم يُقيّم' })}
        <div class="row" style="gap:6px;margin-top:8px">${grcBtn('gocn', '+ تقييم الالتزام', 1)}${grcBtn('goed', 'تعديل')}</div>`, { wide: true });
      $('#goed', d).onclick = () => { d.close(); form(o); };
      $('#gocn', d).onclick = () => { d.close(); grcForm('grc_obligation_checks', 'تقييم الالتزام', [['checked_on', 'التاريخ', 'date', { def: today(), req: 1 }], ['status', 'النتيجة', 'sel', { m: { compliant: 'ملتزم', partial: 'التزام جزئي', non_compliant: 'غير ملتزم', na: 'لا ينطبق' }, def: 'compliant' }],
        ['evidence', 'الدليل', 'area', { max: 4000 }], ['note', 'ملاحظة', 'area']], null, { add: { obligation_id: o.id }, note: 'يُحسب الاستحقاق القادم من التكرار. التقييم دليل يُحفظ ولا يُعدّل.' }); };
    });
    const rcForm = x => grcForm('grc_reg_changes', 'تغيير تنظيمي', [['title', 'التغيير', 'text', { req: 1, wide: 1 }], ['source', 'المصدر الرسمي', 'text', { req: 1 }], ['source_url', 'الرابط', 'url'], ['published_on', 'تاريخ النشر', 'date'],
      ['effective_on', 'تاريخ السريان', 'date'], ['impact', 'الأثر', 'sel', { m: LMH, def: 'medium' }], ['obligation_id', 'المتطلب المتأثر', 'opt', { m: Object.fromEntries(obs.map(o => [o.id, (o.code ? o.code + ' ' : '') + o.title])) }],
      ['status', 'الحالة', 'sel', { m: RC_ST, def: 'new' }], ['owner_name', 'المسؤول', 'text', { max: 150 }], ['summary', 'الملخص وما يلزم', 'area', { max: 4000 }]], x);
    $('#grcn', box).onclick = () => rcForm(null);
    bindRows($('#grc2', box), rc, rcForm);
  },

  /* ---- audit universe and the annual risk-based plan ---- */
  async plan(box, q) {
    const y = +((q && q.get && q.get('y')) || new Date(today()).getFullYear());
    const [st7, decs] = await Promise.all([db.get('grc_settings', { company_id: 'eq.' + S.cid, select: 'listed' }).catch(() => []), db.get('gov_resolutions', { company_id: 'eq.' + S.cid, outcome: 'eq.approved', select: 'id,no,text', order: 'created_at.desc', limit: 200 }).catch(() => [])]), listed = !!(st7[0] || {}).listed;
    const [uni, plans, engs] = await Promise.all([db.get('audit_universe', { company_id: 'eq.' + S.cid, order: 'name' }), db.get('audit_plans', { company_id: 'eq.' + S.cid, order: 'year.desc' }),
      db.get('audit_engagements', { company_id: 'eq.' + S.cid, select: 'id,title,status,plan_item_id,actual_hours' })]);
    const pl = plans.find(p => p.year === y), items = pl ? await db.get('audit_plan_items', { plan_id: 'eq.' + pl.id, order: 'quarter.nullslast,title' }) : [];
    const due = u => u.last_audited ? grcAddMonths(u.last_audited, u.cycle_months) : null;
    const canApprove = has('owner') || govTeam(), eOf = i => engs.find(e => e.plan_item_id === i.id);
    box.innerHTML = grcCard('gpu', 'عالم التدقيق', grcBtn('gpun', '+ وحدة أو عملية', 1), tbl([{ t: 'الوحدة', h: u => esc(uN(u.name)) + `<div class="small muted">${lab(UNI_KIND, u.kind)}${u.owner_name ? ' · ' + esc(uN(u.owner_name)) : ''}</div>` },
        { t: 'الخطر', h: u => bdg(LMH[u.risk_rating], u.risk_rating === 'high' ? 'bad' : u.risk_rating === 'medium' ? 'wait' : '') }, { t: 'الدورة (شهر)', r: 1, h: u => String(u.cycle_months) },
        { t: 'آخر تدقيق', h: u => fdate(u.last_audited) }, { t: 'التدقيق القادم', h: u => { const d = due(u); return d ? fdate(d) + (d <= today() ? ' ' + bdg('حان', 'bad') : '') : bdg('لم يُدقق', 'wait'); } }],
        uni.filter(u => u.active), { onRow: true, empty: 'أضف الإدارات والعمليات والأنظمة التي يغطيها التدقيق' }))
      + grcCard('gpp', tr('خطة التدقيق') + ' ' + y, `<div class="row" style="gap:6px;flex-wrap:wrap"><select id="gpy" style="width:auto">${[y - 1, y, y + 1].concat(plans.map(p => p.year)).filter((v, i, a) => a.indexOf(v) === i).sort().map(v => opt(v, v, y)).join('')}</select>
          ${pl ? (pl.status === 'approved' ? grcBtn('gprv', 'تعديل الخطة المعتمدة') : grcBtn('gpin', '+ بند', 1) + (canApprove ? grcBtn('gpap', 'اعتماد الخطة') : '') + grcBtn('gped', 'تعديل')) : grcBtn('gpnew', 'إنشاء خطة السنة', 1)}${pl && (pl.revisions || []).length ? grcBtn('gprl', 'سجل تعديلات الخطة') : ''}</div>`,
        pl ? `<p class="small">${bdg(PLAN_ST[pl.status], pl.status === 'approved' ? 'ok' : 'wait')}${pl.approved_on ? ` ${esc(tr('اعتمدها'))} ${esc(uT(pl.approved_by_name) || '')}${pl.approved_body ? ' (' + esc(pl.approved_body) + ')' : ''} <span class="num">${esc(pl.approved_on)}</span>` : ''}
            · ${esc(tr('الساعات المتاحة'))} <b class="num">${pl.available_hours == null ? '—' : pl.available_hours}</b> · ${esc(tr('المخطط'))} <b class="num">${items.reduce((a, i) => a + n0(i.planned_hours), 0)}</b>
            · ${esc(tr('الفعلي'))} <b class="num">${items.reduce((a, i) => a + n0((eOf(i) || {}).actual_hours), 0)}</b></p>
          ${tbl([{ t: 'البند', h: i => esc(uT(i.title)) + (i.universe_id ? `<div class="small muted">${esc(uN((uni.find(u => u.id === i.universe_id) || {}).name) || '')}</div>` : '') }, { t: 'الربع', r: 1, h: i => i.quarter ? 'Q' + i.quarter : '—' },
            { t: 'الساعات', r: 1, h: i => i.planned_hours == null ? '—' : String(i.planned_hours) }, { t: 'المدقق', h: i => esc(i.auditor_name || '') },
            { t: 'التنفيذ', h: i => { const e = eOf(i); return e ? `<a href="#/iaudit?t=eng&id=${e.id}">${esc(tr(AUD_ST[e.status]))}</a>` : `<button type="button" class="btn sm" data-gpst="${i.id}">${esc(tr('بدء المهمة'))}</button>`; } }], items, { onRow: true, empty: 'لا توجد بنود' })}
          <p class="small muted">${esc(tr(grcAC('يعتمد الخطة المالك أو لجنة المراجعة عبر أمانة المجلس، لا فريق التدقيق نفسه. تغيير الخطة بعد اعتمادها يُسجّل في سجل التغييرات.')))}</p>` : `<p class="muted small">${esc(tr('لا توجد خطة لهذه السنة'))}</p>`);
    const uForm = u => grcForm('audit_universe', 'وحدة تدقيق', [['name', 'الاسم', 'text', { req: 1, max: 150 }], ['kind', 'النوع', 'sel', { m: UNI_KIND, def: 'process' }], ['owner_name', 'المسؤول', 'text', { max: 150 }],
      ['risk_rating', 'تقييم الخطر', 'sel', { m: LMH, def: 'medium' }], ['cycle_months', 'دورة التدقيق بالأشهر', 'num', { min: 1, mx: 60, def: 12 }], ['last_audited', 'آخر تدقيق', 'date'], ['notes', 'ملاحظات', 'area'], ['active', 'نشط', 'chk', { def: true }]], u);
    $('#gpun', box).onclick = () => uForm(null);
    bindRows($('#gpu', box), uni.filter(u => u.active), uForm);
    $('#gpy', box).onchange = e => { location.hash = '#/iaudit?t=plan&y=' + e.target.value; };
    if ($('#gpnew', box)) $('#gpnew', box).onclick = () => grcForm('audit_plans', tr('خطة التدقيق') + ' ' + y, [['title', 'العنوان', 'text'], ['available_hours', 'الساعات المتاحة للفريق', 'num', { min: 0 }], ['notes', 'ملاحظات', 'area']], null, { add: { year: y } });
    if (!pl) return;
    planRevise(box, pl);   // 0338: an approved plan is locked; it opens with a written reason and is approved again (grc9.js)
    if ($('#gped', box)) $('#gped', box).onclick = () => grcForm('audit_plans', tr('خطة التدقيق') + ' ' + y, [['title', 'العنوان', 'text'], ['available_hours', 'الساعات المتاحة للفريق', 'num', { min: 0 }], ['notes', 'ملاحظات', 'area']], pl);
    const iForm = i => grcForm('audit_plan_items', 'بند الخطة', [['title', 'المهمة', 'text', { req: 1, wide: 1 }], ['universe_id', 'من عالم التدقيق', 'opt', { m: Object.fromEntries(uni.map(u => [u.id, u.name])) }],
      ['quarter', 'الربع', 'opt', { m: { 1: 'الربع الأول', 2: 'الربع الثاني', 3: 'الربع الثالث', 4: 'الربع الرابع' } }], ['planned_hours', 'الساعات المخططة', 'num', { min: 0 }], ['auditor_name', 'المدقق', 'text', { max: 150 }]], i,
      { add: { plan_id: pl.id }, fix: r => { r.quarter = r.quarter ? +r.quarter : null; } });
    if ($('#gpin', box)) { $('#gpin', box).onclick = () => iForm(null); bindRows($('#gpp', box), items, iForm); }
    if ($('#gpap', box)) $('#gpap', box).onclick = () => dlg(tr('اعتماد الخطة'), `<div class="fg">${field('الجهة المعتمدة', inp('body', (has('owner') && !listed) || !tierOn('riyada') ? tr('المالك') : tr('لجنة المراجعة'), 'maxlength="150"'))}${field('قرار اللجنة' + (listed ? ' *' : ''), `<select name="res"><option value="">—</option>${decs.map(r => opt(r.id, r.no + ' · ' + uT(String(r.text).slice(0, 60)))).join('')}</select>`)}</div>${listed ? `<p class="small muted">${esc(tr('المنشأة مدرجة: المادة 74 من لائحة حوكمة الشركات تجعل اعتماد الخطة للجنة المراجعة، فاختر قرارها المسجل.'))}</p>` : ''}`,
      async f => { await db.rpc('audit_plan_approve', { p_plan: pl.id, p_body: f.body, p_resolution: blank(f.res) }); toast(tr('اعتُمدت الخطة')); }, { ok: tr('اعتماد') });
    $$('[data-gpst]', box).forEach(b => b.onclick = e => { e.stopPropagation(); busy(b, async () => { const i = items.find(x => x.id === b.dataset.gpst);
      try { const [e2] = await db.ins('audit_engagements', { company_id: S.cid, title: i.title, area: (uni.find(u => u.id === i.universe_id) || {}).name || null, auditor: i.auditor_name, plan_item_id: i.id, budget_hours: i.planned_hours });
        location.hash = '#/iaudit?t=eng&id=' + e2.id; } catch (er) { toast(er.message); } }); });
  },

  /* ---- the engagement file: working papers, evidence, samples, document requests, findings ---- */
  async eng(box, q) {
    const id = q && q.get && q.get('id');
    if (!id) { const engs = await db.get('audit_engagements', { company_id: 'eq.' + S.cid, order: 'planned_on.desc.nullslast' });
      box.innerHTML = grcCard('gel', 'اختر مهمة التدقيق', '', tbl([{ t: 'المهمة', h: a => esc(uT(a.title)) + (a.area ? `<div class="small muted">${esc(uN(a.area))}</div>` : '') }, { t: 'الموعد', h: a => fdate(a.planned_on) }, { t: 'الحالة', h: a => esc(tr(AUD_ST[a.status])) }], engs, { onRow: true, empty: 'لا توجد مهام تدقيق' }));
      bindRows($('#gel', box), engs, a => { location.hash = '#/iaudit?t=eng&id=' + a.id; }); return; }
    const [[a], steps, ev, smp, rq, fs, risks] = await Promise.all([db.get('audit_engagements', { id: 'eq.' + id }), db.get('audit_steps', { engagement_id: 'eq.' + id, order: 'seq' }),
      db.get('audit_evidence', { engagement_id: 'eq.' + id, select: 'id,title,file_name,by_name,created_at,step_id,finding_id', order: 'created_at' }), db.get('audit_samples', { engagement_id: 'eq.' + id, order: 'ref_date' }),
      db.get('audit_doc_requests', { engagement_id: 'eq.' + id, order: 'created_at' }), db.get('audit_findings', { engagement_id: 'eq.' + id, order: 'created_at' }), db.get('risks', { company_id: 'eq.' + S.cid, select: 'id,title', order: 'title' })]);
    if (!a) { box.innerHTML = `<div class="err">${esc(tr('المهمة غير موجودة'))}</div>`; return; }
    const rep = ['reported', 'closed'].includes(a.status), me = S.session.user.id;
    box.innerHTML = `<div class="card" style="margin-bottom:14px"><div class="row" style="justify-content:space-between;flex-wrap:wrap;gap:6px"><div><h2 style="margin:0">${esc(uT(a.title))}</h2>
        <div class="small muted">${esc(uN(a.area) || '')} · ${esc(a.auditor || '')} · ${bdg(AUD_ST[a.status], rep ? 'ok' : 'wait')}${a.source !== 'internal' ? ' · ' + bdg(F_SRC[a.source]) + ' ' + esc(a.source_body || '') + ' ' + esc(a.source_ref || '') : ''} ${auB(a.opinion)}${a.report_on ? ' · ' + esc(tr('صدر التقرير')) + ' <span class="num">' + esc(a.report_on) + '</span>' : ''}
          · ${esc(tr('الساعات'))} <span class="num">${a.actual_hours == null ? '—' : a.actual_hours} / ${a.budget_hours == null ? '—' : a.budget_hours}</span></div></div>
        <div class="row" style="gap:6px;flex-wrap:wrap">${grcBtn('gehr', 'الساعات والحالة')}${rep ? grcBtn('gero', 'إعادة فتح المهمة') : a.source === 'internal' || a.source === 'quality' ? grcBtn('geis', 'إصدار التقرير', 1) : ''}${grcBtn('gepr', 'طباعة التقرير')}<a class="btn sm" href="#/iaudit?t=eng">${esc(tr('كل المهام'))}</a></div></div>
        ${a.scope ? `<p class="small muted">${esc(uT(a.scope))}</p>` : ''}</div>`
      + grcCard('ges', 'أوراق العمل (برنامج التدقيق)', rep ? '' : `<div class="row" style="gap:6px">${grcBtn('gecl', 'تطبيق قائمة')}${grcBtn('gesn', '+ خطوة', 1)}</div>`, tbl([{ t: '#', r: 1, h: s => esc(s.ref || String(s.seq)) }, { t: 'الإجراء', h: s => esc(s.procedure) + (s.result ? `<div class="small muted">${esc(s.result)}</div>` : '') },
        { t: 'الخلاصة', h: s => bdg(STEP_C[s.conclusion], s.conclusion === 'exception' ? 'bad' : s.conclusion === 'satisfactory' ? 'ok' : '') },
        { t: 'أعدّها', h: s => s.prepared_at ? esc(s.prepared_by_name || '') : `<button type="button" class="btn sm" data-gsp="${s.id}">${esc(tr('توقيع المُعِدّ'))}</button>` },
        { t: 'راجعها', h: s => s.reviewed_at ? esc(s.reviewed_by_name || '') : s.prepared_at && s.prepared_by !== me ? `<button type="button" class="btn sm" data-gsr="${s.id}">${esc(tr('توقيع المراجع'))}</button>` : '—' }], steps, { onRow: true, empty: 'لا توجد خطوات' }))
      + grcCard('gef', 'الملاحظات', rep ? '' : grcBtn('gefn', '+ ملاحظة', 1), tbl([{ t: 'الملاحظة', h: f => esc(uT(f.title)) + `<div class="small muted">${lab(LMH, f.rating)}</div>` }, { t: 'المسؤول', h: f => esc(f.owner_user ? uName(f.owner_user) : f.owner || '—') },
        { t: 'الموعد', h: f => fdate(f.due) + (f.ext_status === 'requested' ? ' ' + bdg('طلب تمديد', 'wait') : '') + (f.due && f.due < today() && f.status !== 'closed' ? ' ' + bdg('متأخر', 'bad') : '') },
        { t: 'الحالة', h: f => bdg(FND_ST[f.status], f.status === 'closed' ? 'ok' : f.status === 'verifying' ? 'wait' : '') }], fs, { onRow: true, empty: 'لا توجد ملاحظات' }))
      + grcCard('get7', 'سجل وقت المدققين', '', '<div id="get7b"></div>')
      + grcCard('gev', 'الأدلة والمرفقات', rep ? `<span class="small muted">${esc(tr('محفوظة بعد صدور التقرير'))}</span>` : `<div class="row" style="gap:6px;flex-wrap:wrap"><input id="gevt" placeholder="${esc(tr('عنوان الدليل'))}" maxlength="200" style="width:auto"><input type="file" id="gevf" style="width:auto">${grcBtn('gevu', 'رفع')}</div>`,
        ev.map(x => `<div class="small row" style="justify-content:space-between;border-bottom:1px solid var(--line);padding:4px 0"><a href="#" data-gevd="${x.id}">📎 ${esc(uT(x.title))}</a><span class="muted">${esc(uT(x.by_name) || '')} <span class="num">${fdate(x.created_at)}</span></span></div>`).join('') || `<p class="muted small">${esc(tr('لا توجد أدلة'))}</p>`)
      + grcCard('gem', 'العينات من بيانات وعد', rep ? '' : grcBtn('gemn', 'سحب عينة', 1), tbl([{ t: 'المصدر', h: s => lab(SMP_SRC, s.source) }, { t: 'الرقم', h: s => `<span class="num">${esc(s.ref_no || '')}</span>` }, { t: 'التاريخ', h: s => fdate(s.ref_date) },
        { t: 'المبلغ', r: 1, h: s => money(s.amount) }, { t: 'النتيجة', h: s => `<select data-gms="${s.id}" style="width:auto" ${rep ? 'disabled' : ''}>${opt('pending', tr('لم يُفحص'), s.result)}${opt('ok', tr('سليم'), s.result)}${opt('exception', tr('استثناء'), s.result)}</select>` }], smp, { empty: 'لم تُسحب عينات' }) + '<div id="gemd"></div>')
      + grcCard('ger', 'طلبات المستندات من الإدارات', grcBtn('gern', '+ طلب', 1), tbl([{ t: 'الطلب', h: r => esc(uT(r.text)) + (r.reply ? `<div class="small muted">${esc(uT(r.reply))}</div>` : '') }, { t: 'إلى', h: r => esc(uT(r.to_name) || uName(r.to_user)) },
        { t: 'الموعد', h: r => fdate(r.due) }, { t: 'الحالة', h: r => bdg({ open: 'مفتوح', provided: 'قُدّم', closed: 'مغلق' }[r.status], r.status === 'provided' ? 'wait' : r.status === 'closed' ? 'ok' : '') + (r.status === 'provided' ? ` <button type="button" class="btn sm" data-grc="${r.id}">${esc(tr('إغلاق'))}</button>` : '') }], rq, { empty: 'لا توجد طلبات' }));
    // engagement hours and status
    $('#gehr', box).onclick = () => grcForm('audit_engagements', 'المهمة', [['budget_hours', 'الساعات المقدرة', 'num', { min: 0 }], ['status', 'الحالة', 'sel', { m: rep ? { reported: AUD_ST.reported, closed: AUD_ST.closed } : a.source === 'internal' ? { planned: AUD_ST.planned, fieldwork: AUD_ST.fieldwork } : { fieldwork: AUD_ST.fieldwork, closed: AUD_ST.closed }, def: a.status }], ['conclusion', 'الخلاصة', 'area']], a);
    on7(box, '#geis', () => auditIssue(a));
    $('#gepr', box).onclick = async () => { const [v] = await db.get('audit_report_versions', { engagement_id: 'eq.' + a.id, order: 'version.desc', limit: 1 }).catch(() => []), n = document.createElement('div');
      n.innerHTML = rep && v ? auditReportHtml(v.content, { by: v.issued_by_name, at: v.issued_at, hash: v.text_hash, dist: (a.distribution || []).map(uName).filter(Boolean).join('، ') }) : auditReportHtml({ title: a.title, area: a.area, auditor: a.auditor, on: a.report_on, scope: a.scope, conclusion: a.conclusion, opinion: a.opinion, summary: a.exec_summary, findings: fs.map(f => Object.assign({}, f, { owner: f.owner_user ? uName(f.owner_user) : f.owner })) }, rep ? { by: a.approved_by_name, at: a.approved_at, hash: a.report_hash } : null);
      exportMenu(n, a.title, tr('تقرير تدقيق داخلي')); };
    // working papers
    const sForm = s => grcForm('audit_steps', 'ورقة عمل', [['seq', 'الترتيب', 'num', { min: 1, def: steps.length + 1 }], ['ref', 'المرجع', 'text', { max: 30 }], ['procedure', 'إجراء الاختبار', 'area', { req: 1, max: 4000, rows: 3 }],
      ['result', 'ما وُجد', 'area', { max: 4000 }], ['conclusion', 'الخلاصة', 'sel', { m: STEP_C, def: 'pending' }]], s, { add: { engagement_id: a.id }, note: s && s.reviewed_at ? 'تعديل ورقة عمل مراجَعة يلغي توقيع المراجع.' : '' });
    on7(box, '#gesn', () => sForm(null)); if (!rep) bindRows($('#ges', box), steps, sForm);
    on7(box, '#gecl', async () => { const ls = await db.get('audit_checklists', { company_id: 'eq.' + S.cid, active: 'is.true', order: 'name' }); if (!ls.length) return toast(tr('أضف قائمة من «قوائم التدقيق» أولا')); dlg(tr('تطبيق قائمة'), `<div class="fg">${field('القائمة', `<select name="l">${ls.map(l => opt(l.id, uN(l.name) + ' (' + l.items.length + ')')).join('')}</select>`)}</div>`, async f => { await db.rpc('audit_checklist_apply', { p_eng: a.id, p_list: f.l }); }); });
    on7(box, '#gero', () => dlg(tr('إعادة فتح المهمة'), `<div class="fg">${field('السبب', '<textarea name="r" rows="3" required></textarea>', 'wide')}</div>`, async f => { await db.rpc('audit_reopen', { p_eng: a.id, p_reason: f.r }); }));
    auditTime($('#get7b', box), a); drawsCard($('#gemd', box), a);
    const sign = (sel, kind) => $$(sel, box).forEach(b => b.onclick = e => { e.stopPropagation(); busy(b, async () => { try { await db.rpc('audit_step_sign', { p_step: b.dataset.gsp || b.dataset.gsr, p_kind: kind, p_note: null }); route(); } catch (er) { toast(er.message); } }); });
    sign('[data-gsp]', 'prepare'); sign('[data-gsr]', 'review');
    // findings
    const fForm = f => grcForm('audit_findings', 'ملاحظة تدقيق', [['title', 'الملاحظة', 'text', { req: 1, wide: 1 }], ['rating', 'الأهمية', 'sel', { m: LMH, def: 'medium' }], ['risk_id', 'الخطر المرتبط', 'opt', { m: Object.fromEntries(risks.map(r => [r.id, r.title])) }],
      ['detail', 'التفاصيل', 'area'], ['recommendation', 'التوصية', 'area'], ['owner_user', 'المسؤول عن المعالجة (مستخدم يُنبَّه)', 'user'], ['due', 'الموعد', 'date']], f, { add: { engagement_id: a.id } });
    if ($('#gefn', box)) $('#gefn', box).onclick = () => fForm(null);
    bindRows($('#gef', box), fs, f => {
      const d = modal(uT(f.title), `<p class="small">${lab(LMH, f.rating)} · ${bdg(FND_ST[f.status])} · ${esc(tr('المسؤول'))}: ${esc(f.owner_user ? uName(f.owner_user) : f.owner || '—')} · ${esc(tr('الموعد'))}: ${fdate(f.due)}${f.orig_due ? ' (' + esc(tr('الأصلي')) + ' ' + fdate(f.orig_due) + ')' : ''}</p>
        ${f.detail ? `<p class="small" style="white-space:pre-wrap">${esc(uT(f.detail))}</p>` : ''}${f.recommendation ? `<p class="small"><b>${esc(tr('التوصية'))}:</b> ${esc(f.recommendation)}</p>` : ''}
        ${f.action_plan ? `<p class="small"><b>${esc(tr('خطة العمل'))}:</b> ${esc(uT(f.action_plan))}</p>` : ''}${f.response ? `<p class="small"><b>${esc(tr('رد الإدارة'))}:</b> ${esc(uT(f.response))}</p>` : ''}${f.evidence ? `<p class="small"><b>${esc(tr('دليل المعالجة'))}:</b> ${esc(uT(f.evidence))}</p>` : ''}
        ${ev.filter(x => x.finding_id === f.id).map(x => `<a href="#" class="small" data-gevd="${x.id}">📎 ${esc(uT(x.title))}</a>`).join(' ')}
        ${f.ext_status === 'requested' ? `<div class="note small">${esc(tr('طلب تمديد إلى'))} <b class="num">${esc(f.ext_due)}</b>: ${esc(f.ext_reason || '')}<div class="row" style="gap:6px;margin-top:6px">${grcBtn('gfxa', 'موافقة على التمديد', 1)}${grcBtn('gfxr', 'رفض التمديد')}</div></div>` : ''}
        ${f.verify_note ? `<p class="small muted">${esc(tr('ملاحظة المدقق'))}: ${esc(f.verify_note)}</p>` : ''}
        <div class="row" style="gap:6px;margin-top:8px;flex-wrap:wrap">${f.status === 'verifying' ? grcBtn('gfva', 'تحقق وإغلاق', 1) + grcBtn('gfvr', 'إعادة للمسؤول') : ''}${f.status !== 'closed' && f.status !== 'verifying' ? grcBtn('gfcl', 'إغلاق بعد التحقق') : ''}${grcBtn('gfed', 'تعديل')}</div>`, { wide: true });
      $$('[data-gevd]', d).forEach(x => x.onclick = e => { e.preventDefault(); grcEvidenceGet(x.dataset.gevd); });
      $('#gfed', d).onclick = () => { d.close(); fForm(f); };
      const vr = (ok, needNote) => () => { d.close(); dlg(tr(ok ? 'تحقق وإغلاق' : 'إعادة للمسؤول'), `<div class="fg">${field('ملاحظة المدقق', `<textarea name="n" rows="3" maxlength="2000" ${needNote ? 'required' : ''}></textarea>`, 'wide')}</div>`,
        async x => { await db.rpc('finding_verify', { p_id: f.id, p_ok: ok, p_note: x.n }); }); };
      if ($('#gfva', d)) { $('#gfva', d).onclick = vr(true); $('#gfvr', d).onclick = vr(false, true); }
      if ($('#gfcl', d)) $('#gfcl', d).onclick = vr(true);
      if ($('#gfxa', d)) { const xd = ok => () => busy($('#gfxa', d), async () => { try { await db.rpc('finding_extend_decide', { p_id: f.id, p_ok: ok, p_note: null }); d.close(); route(); } catch (e) { toast(e.message); } });
        $('#gfxa', d).onclick = xd(true); $('#gfxr', d).onclick = xd(false); }
    });
    // evidence
    $$('[data-gevd]', box).forEach(x => x.onclick = e => { e.preventDefault(); grcEvidenceGet(x.dataset.gevd); });
    if ($('#gevu', box)) $('#gevu', box).onclick = () => busy($('#gevu', box), async () => { try { const fl = $('#gevf', box).files[0], data = await grcFile(fl);
      await db.ins('audit_evidence', { company_id: S.cid, engagement_id: a.id, title: $('#gevt', box).value.trim() || fl.name, file_name: fl.name, mime: fl.type || null, data }); toast(tr('رُفع المستند')); route(); } catch (e) { toast(e.message); } });
    // samples
    on7(box, '#gemn', () => sampleDlg(a, steps));
    $$('[data-gms]', box).forEach(s => s.onchange = async () => { try { await db.upd('audit_samples', { id: 'eq.' + s.dataset.gms }, { result: s.value }); toast(tr('تم الحفظ')); } catch (e) { toast(e.message); } });
    // document requests
    $('#gern', box).onclick = () => grcForm('audit_doc_requests', 'طلب مستند', [['to_user', 'إلى (مستخدم)', 'user', { req: 1 }], ['text', 'المطلوب', 'area', { req: 1 }], ['due', 'الموعد', 'date']], null,
      { add: { engagement_id: a.id }, fix: r => { r.to_name = uName(r.to_user) || null; } });
    $$('[data-grc]', box).forEach(b => b.onclick = () => busy(b, async () => { try { await db.upd('audit_doc_requests', { id: 'eq.' + b.dataset.grc }, { status: 'closed' }); route(); } catch (e) { toast(e.message); } }));
  },

  /* ---- continuous controls monitoring ---- */
  async ccm(box) {
    const [ex, st] = await Promise.all([db.get('grc_exceptions', { company_id: 'eq.' + S.cid, order: 'occurred_on.desc', limit: 1000 }), db.get('grc_settings', { company_id: 'eq.' + S.cid })]);
    box.innerHTML = grcCard('gcm', 'استثناءات الضوابط من عمليات وعد', `<div class="row" style="gap:6px;flex-wrap:wrap"><input type="date" id="gcmf" value="${new Date(Date.now() - 90 * 864e5).toISOString().slice(0, 10)}" style="width:auto">${grcBtn('gcms', 'فحص الآن', 1)}</div>`,
      tbl([{ t: 'الاستثناء', h: x => lab(CCM_R, x.rule) + `<div class="small muted">${esc(uT(x.detail) || '')}</div>` }, { t: 'المرجع', h: x => `<span class="num">${esc(x.ref_no || '')}</span>` }, { t: 'التاريخ', h: x => fdate(x.occurred_on) },
        { t: 'المبلغ', r: 1, h: x => x.amount == null ? '—' : money(x.amount) }, { t: 'المراجعة', h: x => bdg(CCM_ST[x.status], x.status === 'issue' ? 'bad' : x.status === 'justified' ? 'ok' : 'wait') + (x.reviewed_by_name ? `<div class="small muted">${esc(x.reviewed_by_name)}</div>` : '') }],
        ex, { onRow: true, empty: 'لا توجد استثناءات' }) + `<p class="small muted">${esc(tr('يجمع الفحص: الفواتير الملغاة، والقيود العكسية، والقيود اليدوية من'))} ${money(((st[0] || {}).je_limit) || 100000)} ${esc(tr('فأكثر، ودفع الفاتورة بيد من سجّلها، والسجلات المحذوفة. يراجعها المدقق ويكتب ملاحظته.'))}</p>`);
    $('#gcms', box).onclick = () => busy($('#gcms', box), async () => { try { const n = await db.rpc('ccm_scan', { p_company: S.cid, p_from: $('#gcmf', box).value || null }); toast(tr('استثناءات جديدة') + ': ' + n); route(); } catch (e) { toast(e.message); } });
    bindRows($('#gcm', box), ex, x => dlg(tr(CCM_R[x.rule]), `<div class="fg">${field('القرار', `<select name="st">${Object.entries(CCM_ST).map(([k, v]) => opt(k, tr(v), x.status)).join('')}</select>`)}
      ${field('ملاحظة المراجعة', `<textarea name="n" rows="3" maxlength="2000">${esc(x.note || '')}</textarea>`, 'wide')}</div>`, async f => { await db.rpc('ccm_review', { p_id: x.id, p_status: f.st, p_note: f.n }); }));
  },

  /* ---- PDPL: records of processing, data-subject requests, breaches ---- */
  async pdpl(box) {
    const [ro, rq, br, st] = await Promise.all([db.get('pdpl_ropa', { company_id: 'eq.' + S.cid, order: 'activity' }), db.get('pdpl_requests', { company_id: 'eq.' + S.cid, order: 'received_on.desc' }),
      db.get('pdpl_breaches', { company_id: 'eq.' + S.cid, order: 'discovered_at.desc' }), db.get('grc_settings', { company_id: 'eq.' + S.cid })]);
    const s = st[0] || { dsr_days: 30, breach_hours: 72 }, now = today(), nowT = new Date().toISOString();
    box.innerHTML = `<div class="note" style="margin-bottom:12px">${esc(tr('مهلة الرد على طلبات أصحاب البيانات'))} <b class="num">${s.dsr_days}</b> ${esc(tr('يوما، ومهلة إبلاغ الجهة المختصة عن التسرب'))} <b class="num">${s.breach_hours}</b> ${esc(tr('ساعة'))} — ${esc(tr('إعدادات للمنشأة، تحقق منها في نظام حماية البيانات الشخصية ولائحته التنفيذية على موقع سدايا قبل الاعتماد عليها.'))}</div>`
      + grcCard('gpr', 'سجل أنشطة المعالجة', grcBtn('gprn', '+ نشاط', 1), tbl([{ t: 'النشاط', h: x => esc(uN(x.activity)) + `<div class="small muted">${esc(uT(x.purpose) || '')}</div>` }, { t: 'البيانات', h: x => esc(x.data_categories || '') + (x.sensitive ? ' ' + bdg('حساسة', 'bad') : '') },
        { t: 'نقل خارج المملكة', h: x => x.transfer_outside ? bdg('نعم', 'wait') + ' ' + esc(x.transfer_countries || '') : '—' }, { t: 'تقييم الأثر', h: x => x.dpia_required ? (x.dpia_on ? fdate(x.dpia_on) : bdg('مطلوب', 'bad')) : '—' },
        { t: 'المراجعة', h: x => fdate(x.review_on) }], ro, { onRow: true, empty: 'لا توجد أنشطة مسجلة' }))
      + grcCard('gpq', 'طلبات أصحاب البيانات', grcBtn('gpqn', '+ طلب', 1), tbl([{ t: 'الرقم', h: x => `<span class="num">${esc(x.no || '')}</span>` }, { t: 'صاحب البيانات', h: x => esc(x.subject_name) }, { t: 'النوع', h: x => lab(DSR_K, x.kind) },
        { t: 'المهلة', h: x => fdate(x.due_on) + (x.due_on && x.due_on < now && !['done', 'rejected'].includes(x.status) ? ' ' + bdg('متأخر', 'bad') : '') }, { t: 'الحالة', h: x => lab(DSR_ST, x.status) }], rq, { onRow: true, empty: 'لا توجد طلبات' }))
      + grcCard('gpb', 'سجل حوادث تسرب البيانات', grcBtn('gpbn', '+ حادثة', 1), tbl([{ t: 'الرقم', h: x => `<span class="num">${esc(x.no || '')}</span>` }, { t: 'الحادثة', h: x => esc(uT(x.description.slice(0, 120))) },
        { t: 'الخطورة', h: x => lab(LMH, x.risk_level) }, { t: 'الإبلاغ قبل', h: x => x.authority_notified_at ? bdg('أُبلغت الجهة', 'ok') : `<span class="num">${esc(saT(x.notify_by))}</span>` + (x.notify_by && x.notify_by < nowT ? ' ' + bdg('متأخر', 'bad') : '') },
        { t: 'الحالة', h: x => lab(BR_ST, x.status) }], br, { onRow: true, empty: 'لا توجد حوادث' }));
    const roForm = x => grcForm('pdpl_ropa', 'نشاط معالجة', [['activity', 'النشاط', 'text', { req: 1, wide: 1 }], ['purpose', 'الغرض', 'area'], ['legal_basis', 'الأساس النظامي للمعالجة', 'area'], ['data_categories', 'فئات البيانات', 'area'],
      ['subjects', 'أصحاب البيانات', 'text'], ['recipients', 'الجهات المستلمة', 'area'], ['retention', 'مدة الحفظ', 'text'], ['systems', 'الأنظمة', 'text'], ['security_measures', 'إجراءات الحماية', 'area'], ['owner_name', 'المسؤول', 'text', { max: 150 }],
      ['review_on', 'موعد المراجعة', 'date'], ['sensitive', 'تتضمن بيانات حساسة', 'chk'], ['transfer_outside', 'تُنقل البيانات خارج المملكة', 'chk'], ['transfer_countries', 'الدول', 'text'], ['transfer_basis', 'أساس النقل', 'area'],
      ['dpia_required', 'يلزم تقييم الأثر على حماية البيانات', 'chk'], ['dpia_on', 'تاريخ التقييم', 'date'], ['dpia_result', 'نتيجة التقييم', 'area'], ['ended_on', 'انتهى النشاط في', 'date']], x, { note: 'يُحفظ السطر خمس سنوات بعد انتهاء النشاط، فسجّل تاريخ انتهائه ولا تحذفه.' });
    $('#gprn', box).onclick = () => roForm(null); bindRows($('#gpr', box), ro, roForm);
    const rqForm = x => grcForm('pdpl_requests', 'طلب صاحب بيانات', [['subject_name', 'الاسم', 'text', { req: 1, max: 150 }], ['contact', 'وسيلة التواصل', 'text'], ['kind', 'نوع الطلب', 'sel', { m: DSR_K, def: 'access' }],
      ['received_on', 'تاريخ الاستلام', 'date', { def: today() }], ['identity_checked', 'تم التحقق من الهوية', 'chk'], ['status', 'الحالة', 'sel', { m: DSR_ST, def: 'open' }], ['detail', 'التفاصيل', 'area'], ['response', 'الرد', 'area', { max: 4000 }], ['ext_on', 'أُشعر بالتمديد في', 'date'], ['ext_why', 'سبب التمديد', 'area', { max: 1000 }]], x,
      { note: 'تُحسب المهلة من تاريخ الاستلام وإعداد المنشأة. التمديد مرة واحدة حتى 30 يوما، بإشعار مسبق وسبب.' });
    $('#gpqn', box).onclick = () => rqForm(null); bindRows($('#gpq', box), rq, rqForm);
    if (typeof dsrTool === 'function') dsrTool(box).catch(() => {});   // 0303: carry out a request (export, correct, anonymise)
    const dt = v => v ? new Date(v).toISOString() : null;
    const brForm = x => grcForm('pdpl_breaches', 'حادثة تسرب', [['description', 'وصف الحادثة', 'area', { req: 1, max: 4000 }], ['data_categories', 'البيانات المتأثرة', 'area'], ['subjects_count', 'عدد أصحاب البيانات المتأثرين', 'num', { min: 0 }],
      ['risk_level', 'الخطورة', 'sel', { m: LMH, def: 'medium' }], ['authority_ref', 'رقم البلاغ لدى الجهة المختصة', 'text'], ['actions', 'الإجراءات المتخذة', 'area', { max: 4000 }], ['status', 'الحالة', 'sel', { m: BR_ST, def: 'open' }]], x,
      { fix: (r, f) => { ['discovered_at', 'contained_at', 'authority_notified_at', 'subjects_notified_at'].forEach(k => { if (f[k] !== undefined) r[k] = dt(f[k]); }); if (!x && !r.discovered_at) delete r.discovered_at; } });
    const brOpen = x => { brForm(x); const at = (k, t) => field(t, `<input type="datetime-local" name="${k}" value="${esc(x && x[k] ? atLocal(x[k]) : '')}">`);
      $('#mform .fg').insertAdjacentHTML('beforeend', at('discovered_at', 'وقت الاكتشاف') + at('contained_at', 'وقت الاحتواء') + at('authority_notified_at', 'وقت إبلاغ الجهة المختصة') + at('subjects_notified_at', 'وقت إبلاغ أصحاب البيانات')); };
    $('#gpbn', box).onclick = () => brOpen(null); bindRows($('#gpb', box), br, brOpen);
  },

  /* ---- business continuity ---- */
  async bcm(box) {
    const [pr, pl, ct, ex] = await Promise.all([db.get('bcm_processes', { company_id: 'eq.' + S.cid, order: 'critical.desc,name' }), db.get('bcm_plans', { company_id: 'eq.' + S.cid, order: 'title' }),
      db.get('bcm_contacts', { company_id: 'eq.' + S.cid, order: 'level,seq' }), db.get('bcm_exercises', { company_id: 'eq.' + S.cid, order: 'held_on.desc' })]);
    const imp = p => Math.max(n0(p.impact_fin), n0(p.impact_ops), n0(p.impact_legal), n0(p.impact_rep));
    box.innerHTML = grcCard('gbp', 'تحليل الأثر على الأعمال', grcBtn('gbpn', '+ عملية', 1), tbl([{ t: 'العملية', h: p => esc(uN(p.name)) + (p.critical ? ' ' + bdg('حرجة', 'bad') : '') + `<div class="small muted">${esc(uN(p.dept) || '')}${p.owner_name ? ' · ' + esc(uN(p.owner_name)) : ''}</div>` },
        { t: 'أقصى أثر', r: 1, h: p => String(imp(p) || '—') }, { t: 'زمن الاستعادة المستهدف (ساعة)', r: 1, h: p => p.rto_hours == null ? '—' : String(p.rto_hours) }, { t: 'أقصى فقد مقبول للبيانات (ساعة)', r: 1, h: p => p.rpo_hours == null ? '—' : String(p.rpo_hours) },
        { t: 'أقصى توقف محتمل (ساعة)', r: 1, h: p => p.mtpd_hours == null ? '—' : String(p.mtpd_hours) }], pr, { onRow: true, empty: 'لا توجد عمليات' }))
      + grcCard('gbl', 'خطط الاستمرارية', grcBtn('gbln', '+ خطة', 1), tbl([{ t: 'الخطة', h: p => esc(uT(p.title)) + `<div class="small muted">${esc(tr('الإصدار'))} <span class="num">${p.version}</span>${p.owner_name ? ' · ' + esc(uN(p.owner_name)) : ''}</div>` },
        { t: 'الاعتماد', h: p => fdate(p.approved_on) }, { t: 'المراجعة', h: p => fdate(p.review_on) }, { t: 'جهات الاتصال', r: 1, h: p => String(ct.filter(c => c.plan_id === p.id).length) },
        { t: 'آخر تمرين', h: p => { const e = ex.find(x => x.plan_id === p.id); return e ? fdate(e.held_on) + ' ' + bdg(EX_R[e.result], e.result === 'passed' ? 'ok' : e.result === 'failed' ? 'bad' : 'wait') : bdg('لم يُختبر', 'wait'); } }], pl, { onRow: true, empty: 'لا توجد خطط' }));
    const sc = { m: { 1: '1', 2: '2', 3: '3', 4: '4', 5: '5' } };
    const prForm = p => grcForm('bcm_processes', 'عملية', [['name', 'العملية', 'text', { req: 1, max: 150 }], ['dept', 'الإدارة', 'text', { max: 150 }], ['owner_name', 'المسؤول', 'text', { max: 150 }],
      ['rto_hours', 'زمن الاستعادة المستهدف (ساعة)', 'num', { min: 0 }], ['rpo_hours', 'أقصى فقد مقبول للبيانات (ساعة)', 'num', { min: 0 }], ['mtpd_hours', 'أقصى توقف محتمل (ساعة)', 'num', { min: 0 }],
      ['impact_fin', 'الأثر المالي (1–5)', 'opt', sc], ['impact_ops', 'الأثر التشغيلي (1–5)', 'opt', sc], ['impact_legal', 'الأثر النظامي (1–5)', 'opt', sc], ['impact_rep', 'أثر السمعة (1–5)', 'opt', sc],
      ['dependencies', 'الاعتماديات (أنظمة، موردون، أشخاص)', 'area'], ['critical', 'عملية حرجة', 'chk']], p, { fix: r => ['impact_fin', 'impact_ops', 'impact_legal', 'impact_rep'].forEach(k => { r[k] = r[k] ? +r[k] : null; }) });
    $('#gbpn', box).onclick = () => prForm(null); bindRows($('#gbp', box), pr, prForm);
    const plForm = p => grcForm('bcm_plans', 'خطة استمرارية', [['title', 'الخطة', 'text', { req: 1, wide: 1 }], ['owner_name', 'المسؤول', 'text', { max: 150 }], ['approved_on', 'تاريخ الاعتماد', 'date'], ['review_on', 'موعد المراجعة', 'date'],
      ['scope', 'النطاق', 'area'], ['strategy', 'استراتيجية الاستمرارية', 'area', { max: 4000 }], ['steps', 'خطوات التفعيل والاستعادة', 'area', { max: 8000, rows: 5 }]], p, { note: p ? 'تغيير الخطة يرفع رقم إصدارها.' : '' });
    $('#gbln', box).onclick = () => plForm(null);
    bindRows($('#gbl', box), pl, p => {
      const cs = ct.filter(c => c.plan_id === p.id), es = ex.filter(x => x.plan_id === p.id);
      const d = modal(uT(p.title), `${p.strategy ? `<p class="small" style="white-space:pre-wrap">${esc(p.strategy)}</p>` : ''}${p.steps ? `<details class="small"><summary>${esc(tr('خطوات التفعيل والاستعادة'))}</summary><div style="white-space:pre-wrap">${esc(p.steps)}</div></details>` : ''}
        <h3 style="font-size:15px">${esc(tr('شجرة الاتصال في الطوارئ'))}</h3>${tbl([{ t: 'المستوى', r: 1, h: c => String(c.level) }, { t: 'الاسم', h: c => esc(uN(c.name)) + (c.role ? `<div class="small muted">${esc(c.role)}</div>` : '') }, { t: 'الجوال', h: c => `<span class="num" dir="ltr">${esc(c.phone || '')}</span>` },
          { t: 'البديل', h: c => esc(c.backup_name || '') + (c.backup_phone ? ` <span class="num" dir="ltr">${esc(c.backup_phone)}</span>` : '') }, { t: '', h: c => `<button type="button" class="btn sm danger" data-gbcd="${c.id}">${esc(tr('حذف'))}</button>` }], cs, { empty: 'لا توجد جهات اتصال' })}
        <h3 style="font-size:15px">${esc(tr('التمارين والاختبارات'))}</h3>${tbl([{ t: 'التاريخ', h: e => fdate(e.held_on) }, { t: 'النوع', h: e => lab(EX_K, e.kind) }, { t: 'النتيجة', h: e => lab(EX_R, e.result) }, { t: 'الملاحظات', h: e => esc(e.findings || '') }, { t: 'القادم', h: e => fdate(e.next_on) }], es, { empty: 'لم يُختبر' })}
        <div class="row" style="gap:6px;margin-top:8px;flex-wrap:wrap">${grcBtn('gbcn', '+ جهة اتصال')}${grcBtn('gben', '+ تمرين', 1)}${grcBtn('gbed', 'تعديل الخطة')}</div>`, { wide: true });
      $$('[data-gbcd]', d).forEach(b => b.onclick = () => busy(b, async () => { await db.del('bcm_contacts', { id: 'eq.' + b.dataset.gbcd }); b.closest('tr').remove(); }));
      $('#gbed', d).onclick = () => { d.close(); plForm(p); };
      $('#gbcn', d).onclick = () => { d.close(); grcForm('bcm_contacts', 'جهة اتصال', [['level', 'المستوى', 'num', { min: 1, mx: 5, def: 1 }], ['seq', 'الترتيب', 'num', { min: 1, def: cs.length + 1 }], ['name', 'الاسم', 'text', { req: 1, max: 150 }],
        ['role', 'الدور', 'text', { max: 150 }], ['phone', 'الجوال', 'text', { max: 30 }], ['backup_name', 'البديل', 'text', { max: 150 }], ['backup_phone', 'جوال البديل', 'text', { max: 30 }]], null, { add: { plan_id: p.id } }); };
      $('#gben', d).onclick = () => { d.close(); grcForm('bcm_exercises', 'تمرين', [['held_on', 'التاريخ', 'date', { req: 1, def: today() }], ['kind', 'النوع', 'sel', { m: EX_K, def: 'tabletop' }], ['result', 'النتيجة', 'sel', { m: EX_R, def: 'passed' }],
        ['participants', 'المشاركون', 'area'], ['findings', 'الملاحظات', 'area'], ['actions', 'الإجراءات التصحيحية', 'area'], ['next_on', 'موعد التمرين القادم', 'date']], null, { add: { plan_id: p.id } }); };
    });
  },

  /* ---- third parties / vendors ---- */
  async vendors(box) {
    const [vr, va, vc, ps] = await Promise.all([db.get('vendor_risk', { company_id: 'eq.' + S.cid, order: 'tier' }), db.get('vendor_assessments', { company_id: 'eq.' + S.cid, order: 'at.desc' }),
      db.get('vendor_certs', { company_id: 'eq.' + S.cid, order: 'expires_on.nullslast' }), db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.supplier', select: 'id,name', order: 'name' })]);
    const qs = await db.get('vendor_q', { company_id: 'eq.' + S.cid, order: 'sent_at.desc' }).catch(() => []);
    const pn = id => (ps.find(p => p.id === id) || {}).name || '—', now = today(), soon = new Date(Date.now() + 30 * 864e5).toISOString().slice(0, 10);
    box.innerHTML = grcCard('gvr', 'تقييم مخاطر الموردين', grcBtn('gvrn', '+ مورد', 1), tbl([{ t: 'المورد', h: v => esc(pn(v.party_id)) + `<div class="small muted">${esc(v.services || '')}${v.data_access ? ' · ' + esc(tr('يصل إلى بياناتنا')) : ''}</div>` },
        { t: 'التصنيف', h: v => bdg(V_TIER[v.tier], v.tier === 'critical' || v.tier === 'high' ? 'bad' : '') }, { t: 'الدرجة', r: 1, h: v => v.score == null ? '—' : String(v.score) },
        { t: 'الحالة', h: v => bdg(V_ST[v.status], v.status === 'approved' ? 'ok' : v.status === 'rejected' ? 'bad' : 'wait') }, { t: 'إعادة التقييم', h: v => fdate(v.next_review) + (v.next_review && v.next_review <= now ? ' ' + bdg('حان', 'bad') : '') }], vr, { onRow: true, empty: 'لا توجد تقييمات موردين' }))
      + grcCard('gvc', 'شهادات الموردين وتأميناتهم', grcBtn('gvcn', '+ شهادة', 1), tbl([{ t: 'المورد', h: c => esc(pn(c.party_id)) }, { t: 'الشهادة', h: c => lab(V_CERT, c.kind) + (c.ref ? ` <span class="num">${esc(c.ref)}</span>` : '') },
        { t: 'تنتهي', h: c => fdate(c.expires_on) + (c.expires_on && c.expires_on <= soon ? ' ' + bdg(c.expires_on < now ? 'منتهية' : 'تنتهي قريبا', 'bad') : '') }, { t: 'ملاحظة', h: c => esc(uN(c.note) || '') }], vc, { onRow: true, empty: 'لا توجد شهادات' }));
    const sup = Object.fromEntries(ps.map(p => [p.id, p.name]));
    const vForm = v => grcForm('vendor_risk', 'مورد', [['party_id', 'المورد', 'sel', { m: sup, req: 1 }], ['services', 'الخدمات', 'text', { max: 300 }], ['tier', 'تصنيف الخطورة', 'sel', { m: V_TIER, def: 'medium' }],
      ['status', 'الحالة', 'sel', { m: V_ST, def: 'pending' }], ['data_access', 'يصل إلى بيانات المنشأة أو أنظمتها', 'chk'], ['dd_done', 'اكتملت العناية الواجبة', 'chk'], ['dd_notes', 'نتائج العناية الواجبة', 'area'], ['review_months', 'إعادة التقييم كل (شهر)', 'num', { min: 1, mx: 60, def: 12 }], ['notes', 'ملاحظات', 'area']], v);
    $('#gvrn', box).onclick = () => vForm(null);
    bindRows($('#gvr', box), vr, v => {
      const as = va.filter(a => a.vendor_id === v.id);
      const d = modal(pn(v.party_id), `<p class="small">${bdg(V_TIER[v.tier])} ${bdg(V_ST[v.status])} · ${esc(tr('العناية الواجبة'))}: ${esc(tr(v.dd_done ? 'مكتملة' : 'غير مكتملة'))}</p>
        ${tbl([{ t: 'التاريخ', h: a => fdate(a.at) }, { t: 'الدرجة', r: 1, h: a => String(a.score) }, { t: 'النتيجة', h: a => lab(V_RES, a.result) }, { t: 'بواسطة', h: a => esc(uT(a.by_name) || '') }, { t: 'ملاحظة', h: a => esc(uN(a.note) || '') }], as, { empty: 'لم يُقيّم' })}
        <div class="row" style="gap:6px;margin-top:8px">${qs.filter(x => x.vendor_id === v.id).map(x => `<button type="button" class="btn sm" data-vqo="${x.id}">${esc(tr('استبيان المورد'))} ${bdg(...VQ_ST[x.status])}</button>`).join('')}${grcBtn('gvqs', 'إرسال الاستبيان للمورد', 1)}${grcBtn('gvan', 'تقييم جديد')}${grcBtn('gved', 'تعديل')}</div>`, { wide: true });
      $('#gved', d).onclick = () => { d.close(); vForm(v); }; on7(d, '#gvqs', () => { d.close(); vqSend(v); }); $$('[data-vqo]', d).forEach(b => b.onclick = () => { const x = qs.find(z => z.id === b.dataset.vqo); if (!x.answers) return toast(tr('لم يُجب المورد بعد')); d.close(); vqReview(x); });
      $('#gvan', d).onclick = () => { d.close();
        const dd = dlg(tr('استبيان تقييم المورد'), `<div class="fg">${V_Q.map((qq, i) => `<label class="row wide" style="gap:8px"><input type="checkbox" name="q${i}" style="width:auto"> ${esc(tr(qq))}</label>`).join('')}
            ${field('الدرجة', '<input type="number" name="score" min="0" max="100" value="0" required>')}${field('النتيجة', `<select name="res">${Object.entries(V_RES).map(([k, t]) => opt(k, tr(t), 'fail')).join('')}</select>`)}
            ${field('ملاحظة', '<textarea name="note" rows="2" maxlength="2000"></textarea>', 'wide')}</div><p class="small muted">${esc(tr('الدرجة نسبة الإجابات بنعم، ويمكنك تعديلها والنتيجة بحسب تقديرك.'))}</p>`,
          async f => { const ans = {}; V_Q.forEach((qq, i) => { ans[qq] = !!f['q' + i]; }); await db.ins('vendor_assessments', { company_id: S.cid, vendor_id: v.id, answers: ans, score: +f.score, result: f.res, note: blank(f.note) }); });
        const F = $('#mform', dd), upd = () => { const y = V_Q.filter((qq, i) => F['q' + i].checked).length, sc = Math.round(100 * y / V_Q.length); F.score.value = sc; F.res.value = sc >= 80 ? 'pass' : sc >= 50 ? 'conditional' : 'fail'; };
        V_Q.forEach((qq, i) => F['q' + i].addEventListener('change', upd)); };
    });
    const cForm = c => grcForm('vendor_certs', 'شهادة مورد', [['party_id', 'المورد', 'sel', { m: sup, req: 1 }], ['kind', 'النوع', 'sel', { m: V_CERT, def: 'cr' }], ['ref', 'الرقم', 'text', { max: 100 }], ['issued_on', 'الإصدار', 'date'],
      ['expires_on', 'الانتهاء', 'date'], ['note', 'ملاحظة', 'area']], c);
    $('#gvcn', box).onclick = () => cForm(null); bindRows($('#gvc', box), vc, cForm);
  },

  /* ---- gifts, sensitive positions, conflict-of-interest disclosures ---- */
  async ethics(box) {
    const y = new Date(today()).getFullYear();
    const [gs, sn, coi, em] = await Promise.all([db.get('grc_gifts', { company_id: 'eq.' + S.cid, order: 'occurred_on.desc' }), db.get('grc_sensitive', { company_id: 'eq.' + S.cid }),
      db.get('grc_coi', { company_id: 'eq.' + S.cid, year: 'eq.' + y }), namesMap()]);
    const en = id => (em[id] || {}).full_name || '—', act = Object.values(em).filter(e => !e.end_date || e.end_date >= today());
    box.innerHTML = grcCard('geg', 'سجل الهدايا والضيافة', '', tbl([{ t: 'الرقم', h: g => `<span class="num">${esc(g.no || '')}</span>` }, { t: 'الموظف', h: g => esc(en(g.employee_id)) }, { t: 'الهدية', h: g => lab(GIFT_D, g.direction) + ' · ' + esc(uT(g.counterparty)) + `<div class="small muted">${esc(uT(g.description))}</div>` },
        { t: 'القيمة', r: 1, h: g => money(g.value) }, { t: 'التاريخ', h: g => fdate(g.occurred_on) }, { t: 'الحالة', h: g => bdg(GIFT_ST[g.status], g.status === 'approved' ? 'ok' : g.status === 'rejected' ? 'bad' : g.needs_approval && g.status === 'declared' ? 'wait' : '') }], gs, { onRow: true, empty: 'لا توجد هدايا مفصح عنها' })
        + `<p class="small muted">${esc(tr('يفصح الموظف من «مهامي في الحوكمة والالتزام». ما تحت حد الاعتماد في الإعدادات يُسجّل دون قرار.'))}</p>`)
      + grcCard('gen', 'المناصب الحساسة (إفصاح سنوي عن تعارض المصالح)', `<div class="row" style="gap:6px;flex-wrap:wrap"><select id="gene" style="width:auto"><option value="">${esc(tr('اختر موظفا'))}</option>${act.filter(e => !sn.some(s => s.employee_id === e.id)).map(e => opt(e.id, uT(e.full_name) + ' (' + e.emp_no + ')', '')).join('')}</select>
          <input id="genr" placeholder="${esc(tr('السبب'))}" maxlength="300" style="width:auto">${grcBtn('gena', 'إضافة', 1)}</div>`,
        tbl([{ t: 'الموظف', h: s => esc(en(s.employee_id)) + (s.reason ? `<div class="small muted">${esc(uN(s.reason))}</div>` : '') },
          { t: tr('إفصاح') + ' ' + y, h: s => { const c = coi.find(x => x.employee_id === s.employee_id); return c ? (c.has_conflict ? bdg('أفصح عن تعارض', 'bad') : bdg('لا تعارض', 'ok')) + ` <span class="small muted num">${fdate(c.signed_at)}</span>` : bdg('لم يُقدّم', 'wait'); } },
          { t: '', h: s => `<button type="button" class="btn sm danger" data-gend="${s.employee_id}">${esc(tr('إزالة'))}</button>` }], sn, { empty: 'لا توجد مناصب حساسة' }))
      + grcCard('gec', tr('الإفصاحات') + ' ' + y, '', tbl([{ t: 'الموظف', h: c => esc(en(c.employee_id)) }, { t: 'تعارض', h: c => c.has_conflict ? bdg('نعم', 'bad') : bdg('لا', 'ok') }, { t: 'التفاصيل', h: c => esc(uT(c.details) || '') + (c.related ? `<div class="small muted">${esc(c.related)}</div>` : '') },
        { t: 'ملاحظة المراجعة', h: c => esc(uN(c.review_note) || '') }], coi, { onRow: true, empty: 'لا توجد إفصاحات' }));
    bindRows($('#geg', box), gs, g => dlg(g.no || tr('هدية'), `<p class="small">${esc(en(g.employee_id))} · ${lab(GIFT_D, g.direction)} · ${esc(uT(g.counterparty))} · ${money(g.value)}</p><p class="small">${esc(uT(g.description))}</p>
      ${g.decided_by_name ? `<p class="small muted">${esc(uT(g.decided_by_name))}: ${esc(uN(g.decision_note) || '')}</p>` : ''}<div class="fg">${field('القرار', `<select name="st">${Object.entries(GIFT_ST).filter(([k]) => k !== 'declared').map(([k, v]) => opt(k, tr(v), g.status)).join('')}</select>`)}
      ${field('ملاحظة', '<textarea name="n" rows="2" maxlength="1000"></textarea>', 'wide')}</div>`, async f => { await db.rpc('gift_decide', { p_id: g.id, p_status: f.st, p_note: f.n }); }));
    $('#gena', box).onclick = () => busy($('#gena', box), async () => { const e = $('#gene', box).value; if (!e) return;
      try { await db.rpc('grc_sensitive_set', { p_company: S.cid, p_emp: e, p_on: true, p_reason: $('#genr', box).value || null }); route(); } catch (er) { toast(er.message); } });
    $$('[data-gend]', box).forEach(b => b.onclick = () => busy(b, async () => { try { await db.rpc('grc_sensitive_set', { p_company: S.cid, p_emp: b.dataset.gend, p_on: false, p_reason: null }); route(); } catch (er) { toast(er.message); } }));
    bindRows($('#gec', box), coi, c => dlg(en(c.employee_id), `<p class="small">${esc(uT(c.details) || '')}</p><div class="fg">${field('ملاحظة المراجعة', `<textarea name="n" rows="3" maxlength="2000">${esc(c.review_note || '')}</textarea>`, 'wide')}</div>`,
      async f => { await db.upd('grc_coi', { id: 'eq.' + c.id }, { review_note: blank(f.n) }); }));
  },

  /* ---- whistleblowing: the channel and the case handlers' inbox ---- */
  async cases(box) {
    const [st, inbox, stats] = await Promise.all([db.get('grc_settings', { company_id: 'eq.' + S.cid }), db.rpc('wb_inbox', { p_company: S.cid }), db.rpc('wb_stats', { p_company: S.cid })]);
    const s = st[0] || {}, link = s.wb_token ? location.origin + location.pathname + '#/speakup/' + s.wb_token : '', now = today(), rt = await db.rpc('wb_retal_mine', { p_company: S.cid }).catch(() => []);
    box.innerHTML = (rt.length ? `<div class="note warn" style="margin-bottom:12px"><b>${esc(tr('إجراء على مبلّغ محمي بعد بلاغه'))}</b><ul style="margin:4px 0;padding-inline-start:18px">${rt.map(x => `<li><span class="num">${esc(x.no)}</span> ${esc(uN(x.name))}: ${esc(tr(x.kind === 'end' ? 'انتهت خدمته' : 'فُتح عليه جزاء'))} <span class="num">${fdate(x.on)}</span></li>`).join('')}</ul>${esc(tr('تأكد أن للإجراء سببا حقيقيا غير البلاغ، فإثبات ذلك على صاحب العمل.'))}</div>` : '') + `<div class="note" style="margin-bottom:12px">${esc(tr('البلاغات لا يراها إلا معالجو البلاغات الذين يعيّنهم المالك. لا يُحفظ عنوان المبلّغ ولا وقت الإرسال (التاريخ فقط)، ولا يظهر البلاغ في سجل التغييرات.'))}</div>${S.ta && !S.ta.cases_named ? `<div class="note bad" style="margin-bottom:12px"><b>${esc(tr('عيّن معالجا مستقلا'))}</b>: ${esc(tr('لا يوجد معالج للبلاغات، فتصل إلى المالك. قد يكون المالك هو المبلَّغ عنه، ويرى المبلّغ في صفحة القناة أن المالك هو من يستلم.'))} ${has('owner') ? `<a href="#/grc?t=team">${esc(tr('الفرق والإعدادات'))}</a>` : ''}</div>` : ''}`
      + grcCard('gwc', 'قناة البلاغات', '', `<p class="small">${s.wb_enabled ? bdg('مفعلة', 'ok') : bdg('غير مفعلة', 'wait')} ${link && s.wb_enabled ? `<input readonly dir="ltr" value="${esc(link)}" style="width:100%;margin-top:6px" data-ia="sel">` : ''}</p>
        <div class="row" style="gap:6px;flex-wrap:wrap">${grcBtn('gwe', s.wb_enabled ? 'إيقاف القناة' : 'تفعيل القناة', !s.wb_enabled)}${s.wb_enabled ? grcBtn('gwl', 'رابط جديد (يوقف القديم)') : ''}${grcBtn('gws', 'إعدادات القناة')}</div>
        <p class="small muted">${esc(tr('انشر الرابط للموظفين والموردين والعملاء. مدد الاستلام والمعالجة أهداف داخلية تحددها المنشأة، تحقق من أي مدة نظامية تخص نشاطك.'))}</p>`)
      + `<div class="grid" style="margin-bottom:14px">${[['بلاغات مفتوحة', stats.open], ['تأخر الاستلام', stats.ack_late], ['تأخرت المعالجة', stats.resolve_late], ['ادعاء انتقام', stats.retaliation]].map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num ${t !== 'بلاغات مفتوحة' && v ? 'bad' : ''}">${v || 0}</div></div>`).join('')}</div>`
      + grcCard('gwi', 'البلاغات', '', tbl([{ t: 'الرقم', h: c => `<span class="num">${esc(c.no)}</span>` }, { t: 'البلاغ', h: c => esc(uT(c.subject)) + `<div class="small muted">${lab(WB_CAT, c.category)} · ${lab(WB_RT, c.reporter_type)}${c.anonymous ? ' · ' + esc(tr('دون اسم')) : ''}${c.route === 'independent' ? ' · ' + bdg('إلى العضو المستقل مباشرة', 'wait') : ''}</div>` },
        { t: 'الاستلام', h: c => fdate(c.created_on) }, { t: 'المعالج', h: c => esc(c.handler || '—') },
        { t: 'الحالة', h: c => bdg(WB_ST[c.status], c.closed_on ? 'ok' : 'wait') + (c.waiting ? ' ' + bdg('رسالة من المبلّغ', 'bad') : '') + (c.retaliation ? ' ' + bdg('انتقام', 'bad') : '')
          + (!c.closed_on && (c.due_resolve < now || (!c.acked_on && c.due_ack < now)) ? ' ' + bdg('متأخر', 'bad') : '') }], inbox, { onRow: true, empty: 'لا توجد بلاغات' }));
    $('#gwe', box).onclick = () => busy($('#gwe', box), async () => { if (!s.wb_enabled && S.ta && !S.ta.cases_named && !confirm(tr('لا يوجد معالج مستقل: ستصل البلاغات إلى المالك. تفعيل القناة الآن؟'))) return; try { await db.rpc('wb_enable', { p_company: S.cid, p_on: !s.wb_enabled, p_new_link: false }); route(); } catch (e) { toast(e.message); } });
    if ($('#gwl', box)) $('#gwl', box).onclick = () => { if (confirm(tr('سيتوقف الرابط الحالي. متابعة؟'))) busy($('#gwl', box), async () => { try { await db.rpc('wb_enable', { p_company: S.cid, p_on: true, p_new_link: true }); route(); } catch (e) { toast(e.message); } }); };
    $('#gws', box).onclick = () => dlg(tr('إعدادات القناة'), `<div class="fg">${field('نص ترحيبي للمبلّغ', `<textarea name="i" rows="3" maxlength="2000">${esc(s.wb_intro || '')}</textarea>`, 'wide')}
        ${field('هدف الاستلام (أيام)', `<input type="number" name="a" min="1" max="90" value="${s.wb_ack_days || 7}">`)}${field('هدف المعالجة (أيام)', `<input type="number" name="r" min="7" max="365" value="${s.wb_resolve_days || 90}">`)}</div>`,
      async f => { await db.rpc('grc_settings_set', { p_company: S.cid, p: { wb_intro: f.i, wb_ack_days: +f.a, wb_resolve_days: +f.r } }); });
    bindRows($('#gwi', box), inbox, c => grcCaseDlg(c.id));
    if (S.ta && S.ta.direct && !has('owner')) await wbxCard(box);   // 0338: the independent member decides handler exclusions
  },

  /* ---- the teams (independence) and the settings ---- */
  async team(box) {
    const [tm, st] = await Promise.all([db.get('grc_team', { company_id: 'eq.' + S.cid }), db.get('grc_settings', { company_id: 'eq.' + S.cid })]), s = st[0] || {}, owner = has('owner');
    box.innerHTML = grcCard('gtt', 'الفرق', '', `<div class="tw"><table><thead><tr><th>${esc(tr('المستخدم'))}</th>${Object.values(GRC_AREA).map(a => `<th>${esc(tr(a))}</th>`).join('')}</tr></thead><tbody>
        ${GRC_US.map(u => `<tr><td>${esc(uN(u.name))}</td>${Object.keys(GRC_AREA).map(a => `<td><input type="checkbox" style="width:auto" data-gta="${a}" data-gtu="${u.user_id}" ${tm.some(t => t.user_id === u.user_id && t.area === a) ? 'checked' : ''} ${(a === 'audit' || a === 'cases') && !owner ? 'disabled' : ''}></td>`).join('')}</tr>`).join('')}</tbody></table></div>
        <p class="small muted">${esc(tr('يعيّن المالك فريق التدقيق الداخلي ومعالجي البلاغات. بعد تعيين فريق التدقيق لا يكتب سجلات التدقيق غيره (يطلع المالك ومدير النظام دون تعديل)، وبعد تعيين معالجي البلاغات لا يراها غيرهم ولا المالك.'))}</p>`)
      + grcCard('gtx', 'الإعدادات', '', `<form id="gtsf" class="fg">${field('حد قبول الهدايا دون قرار (ريال، فارغ = كل هدية تحتاج قرارا)', `<input type="number" name="gl" min="0" step="any" value="${s.gift_limit == null ? '' : esc(s.gift_limit)}">`)}
        ${field('القيد اليدوي الكبير في المراقبة المستمرة (ريال)', `<input type="number" name="jl" min="1" step="any" value="${esc(s.je_limit || 100000)}">`)}
        ${field('مهلة الرد على طلبات أصحاب البيانات (يوم) — للتحقق', `<input type="number" name="dd" min="1" max="180" value="${esc(s.dsr_days || 30)}">`)}${field('مهلة إبلاغ الجهة المختصة عن التسرب (ساعة) — للتحقق', `<input type="number" name="bh" min="1" max="720" value="${esc(s.breach_hours || 72)}">`)}
        <p class="small muted wide">${esc(tr('المهلتان النظاميتان تُحددان من نظام حماية البيانات الشخصية ولائحته التنفيذية (سدايا). وعد لا يفترضهما؛ القيم الأولية للتحقق قبل الاعتماد.'))}</p>
        <div class="wide"><button type="submit" class="btn pri">${esc(tr('حفظ'))}</button></div></form>`);
    if (owner) await gov7Settings(box, s, tm);   // 0307
    await grc9Team(box, s);   // 0338: handler exclusions waiting for the owner, the board link's one-time code
    $$('[data-gta]', box).forEach(c => c.onchange = async () => { try { await db.rpc('grc_team_set', { p_company: S.cid, p_user: c.dataset.gtu, p_area: c.dataset.gta, p_on: c.checked }); toast(tr('تم الحفظ')); } catch (e) { c.checked = !c.checked; toast(e.message); } });
    $('#gtsf', box).onsubmit = async ev => { ev.preventDefault(); const f = formData($('#gtsf', box));
      try { await db.rpc('grc_settings_set', { p_company: S.cid, p: { gift_limit: f.gl, je_limit: +f.jl, dsr_days: +f.dd, breach_hours: +f.bh } }); toast(tr('تم الحفظ')); } catch (e) { toast(e.message); } };
  },
};

/* a whistleblowing case, for its handlers */
async function grcCaseDlg(id) {
  let c; try { c = await db.rpc('wb_case', { p_id: id }); c.prot = await db.rpc('wb_protected_of', { p_id: id }).catch(() => null); } catch (e) { toast(e.message); return; }
  const me = S.session.user.id;
  const d = modal(c.no + ' · ' + uT(c.subject), `<p class="small">${lab(WB_CAT, c.category)} · ${lab(WB_RT, c.reporter_type)} · ${esc(tr('استُلم'))} <span class="num">${esc(c.created_on)}</span> · ${esc(tr('هدف الاستلام'))} <span class="num">${esc(c.due_ack)}</span> · ${esc(tr('هدف المعالجة'))} <span class="num">${esc(c.due_resolve)}</span></p>
    ${c.anonymous ? `<p class="small">${bdg('دون اسم')}</p>` : `<p class="small"><b>${esc(tr('المبلّغ'))}:</b> ${esc(uT(c.contact_name) || '')} · <span dir="ltr">${esc(uT(c.contact) || '')}</span></p>`}
    <div class="card" style="white-space:pre-wrap">${esc(uT(c.body))}</div>
    <p class="small">${c.occurred ? esc(tr('متى')) + ': ' + esc(c.occurred) + ' · ' : ''}${c.place ? esc(tr('أين')) + ': ' + esc(uN(c.place)) + ' · ' : ''}${c.people ? esc(tr('الأشخاص المعنيون')) + ': ' + esc(c.people) : ''}</p>
    ${(c.files || []).map(f => `<button type="button" class="btn sm" data-wbf="${f.id}">📎 ${esc(uN(f.name))}</button>`).join(' ')}
    ${(c.exclusions || []).filter(x => x.status === 'pending').map(x => `<div class="note small">${esc(tr('طلب استبعاد معالج'))}: <b>${esc(uN(x.name) || '')}</b> · ${esc(uN(x.reason))} (${esc(x.by || '')}) ${esc(tr('بانتظار قرار المالك أو العضو المستقل في المجلس'))}</div>`).join('')}
    ${c.retaliation ? `<div class="note small">${esc(tr('ذكر المبلّغ أنه تعرض لانتقام بسبب بلاغه.'))}</div>` : ''}
    <h3 style="font-size:15px">${esc(tr('المحادثة مع المبلّغ'))}</h3>${(c.messages || []).map(m => `<div class="small" style="padding:6px 8px;margin:4px 0;border-radius:8px;background:${m.side === 'handler' ? 'var(--soft,#eef)' : 'var(--line,#eee)'}"><b>${esc(tr(m.side === 'handler' ? 'المعالج' : 'المبلّغ'))}</b> <span class="muted num">${esc(m.on)}</span><div style="white-space:pre-wrap">${esc(uT(m.body))}</div></div>`).join('') || `<p class="muted small">${esc(tr('لا توجد رسائل'))}</p>`}
    <div class="row" style="gap:6px;margin-top:6px"><textarea id="gwa" rows="2" maxlength="4000" placeholder="${esc(tr('رد يراه المبلّغ برمزه السري'))}" style="flex:1"></textarea>${grcBtn('gwas', 'إرسال', 1)}</div>
    <h3 style="font-size:15px">${esc(tr('ملاحظات التحقيق الداخلية'))}</h3>${(c.notes || []).map(n => `<div class="small" style="border-bottom:1px solid var(--line);padding:4px 0"><b>${esc(n.by || '')}</b> <span class="muted num">${fdate(n.at)}</span><div style="white-space:pre-wrap">${esc(uT(n.body))}</div></div>`).join('') || `<p class="muted small">${esc(tr('لا توجد ملاحظات'))}</p>`}
    <div class="row" style="gap:6px;margin-top:6px"><textarea id="gwn" rows="2" maxlength="4000" placeholder="${esc(tr('لا يراها المبلّغ'))}" style="flex:1"></textarea>${grcBtn('gwns', 'حفظ')}</div>
    <details class="small" style="margin:8px 0"><summary>${esc(tr('حماية المبلّغ من الانتقام'))}${c.prot ? ': <b>' + esc(uN(c.prot)) + '</b>' : ''}</summary><p class="muted">${esc(tr('اكتب الرقم الوظيفي للمبلّغ المحمي، فينبهك وعد إذا فُتح عليه جزاء أو انتهت خدمته بعد البلاغ. لا يظهر ذلك لغير معالجي هذا البلاغ.'))}</p><div class="row" style="gap:6px"><input id="gwp" maxlength="30" aria-label="${esc(tr('الرقم الوظيفي'))}" placeholder="${esc(tr('الرقم الوظيفي'))}" style="max-width:180px">${grcBtn('gwps', 'حفظ')}</div></details>
    <h3 style="font-size:15px">${esc(tr('القرار'))}</h3><div class="fg">${field('الحالة', `<select id="gwst">${Object.entries(WB_ST).map(([k, v]) => opt(k, tr(v), c.status)).join('')}</select>`)}
      ${field('الخطورة', `<select id="gwsv"><option value="">—</option>${Object.entries(LMH).map(([k, v]) => opt(k, tr(v), c.severity || '')).join('')}</select>`)}
      ${field('المعالج', `<select id="gwh">${none(c.handler_user || '')}${(c.handlers || []).map(h => opt(h.user_id, uN(h.name) || '', c.handler_user || '')).join('')}</select>`)}
      ${field('نتيجة المعالجة', `<textarea id="gwo" rows="2" maxlength="4000">${esc(c.outcome || '')}</textarea>`, 'wide')}</div>
    <div class="row" style="gap:6px;flex-wrap:wrap">${grcBtn('gwup', 'حفظ القرار', 1)}${c.route === 'independent' ? '' : grcBtn('gwx', 'أتنحى عن هذا البلاغ (تعارض مصالح)')}
      <select id="gwxo" ${c.route === 'independent' ? 'hidden' : ''} style="width:auto"><option value="">${esc(tr('استبعاد معالج معني بالبلاغ'))}</option>${(c.handlers || []).filter(h => h.user_id !== me).map(h => opt(h.user_id, uN(h.name) || '', '')).join('')}</select></div>`, { wide: true });
  const again = () => { d.close(); grcCaseDlg(id); }, act = (b, fn) => busy(b, async () => { try { await fn(); again(); } catch (e) { toast(e.message); } });
  $('#gwas', d).onclick = () => act($('#gwas', d), () => db.rpc('wb_answer', { p_id: id, p_body: $('#gwa', d).value }));
  $('#gwps', d).onclick = () => act($('#gwps', d), () => db.rpc('wb_protect', { p_id: id, p_emp_no: $('#gwp', d).value }));
  $('#gwns', d).onclick = () => act($('#gwns', d), () => db.rpc('wb_note', { p_id: id, p_body: $('#gwn', d).value }));
  $('#gwup', d).onclick = () => act($('#gwup', d), async () => { const h = $('#gwh', d).value; if (h && h !== c.handler_user) await db.rpc('wb_assign', { p_id: id, p_user: h });
    await db.rpc('wb_update', { p_id: id, p_status: $('#gwst', d).value, p_severity: $('#gwsv', d).value || null, p_outcome: $('#gwo', d).value }); });
  $$('[data-wbf]', d).forEach(b => b.onclick = () => busy(b, async () => { try { const f = await db.rpc('wb_file', { p_file: b.dataset.wbf }), bin = atob(f.data), u = new Uint8Array(bin.length); for (let i = 0; i < bin.length; i++) u[i] = bin.charCodeAt(i); govSave(u, f.name, f.mime); } catch (e) { toast(e.message); } }));
  $$('[data-wxd]', d).forEach(b => b.onclick = () => act(b, () => db.rpc('wb_exclude_decide', { p_id: b.dataset.wxd, p_ok: !!b.dataset.ok })));
  if ($('#gwx', d)) $('#gwx', d).onclick = () => { if (confirm(tr('لن ترى هذا البلاغ بعد التنحي. متابعة؟'))) busy($('#gwx', d), async () => { try { await db.rpc('wb_exclude', { p_id: id, p_user: null }); d.close(); route(); } catch (e) { toast(e.message); } }); };
  $('#gwxo', d).onchange = e => { const u = e.target.value; const r = u && prompt(tr('سبب الاستبعاد (يقرره المالك أو العضو المستقل في المجلس)')); if (r) act($('#gwx', d), async () => { await db.rpc('wb_exclude', { p_id: id, p_user: u, p_reason: r }); toast(tr('بانتظار موافقة معالج آخر')); }); };
}

/* ---------- «مهامي في الحوكمة والالتزام»: findings, document requests, gifts, disclosure, draft approvals, exceptions ---------- */
VIEWS['#/mygrc'] = async page => {
  if (!grcOnP()) { const g = (await db.get('grc_settings', { company_id: 'eq.' + S.cid, select: 'wb_enabled,wb_token' }).catch(() => []))[0] || {};
    page.innerHTML = `${tierNote('riyada')}${g.wb_enabled && g.wb_token ? `<div class="note">${esc(tr('للإبلاغ عن مخالفة بسرية ودون ذكر اسمك'))}: <a href="#/speakup/${esc(g.wb_token)}">${esc(tr('قناة البلاغات'))}</a></div>` : ''}`; return; }
  const y = new Date(today()).getFullYear();
  const [mf, bell, gifts, coi, drafts, pex, pols, st] = await Promise.all([db.rpc('my_findings', { p_company: S.cid }), db.rpc('grc_bell', { p_company: S.cid }),
    S.emp ? db.get('grc_gifts', { employee_id: 'eq.' + S.emp, order: 'occurred_on.desc' }) : [], S.emp ? db.get('grc_coi', { employee_id: 'eq.' + S.emp, year: 'eq.' + y }) : [],
    db.get('policy_drafts', { company_id: 'eq.' + S.cid, status: 'eq.in_review', select: 'id,title,body,change_note,approvers,created_by_name' }).catch(() => []),
    db.get('policy_exceptions', { company_id: 'eq.' + S.cid, requested_by: 'eq.' + S.session.user.id, order: 'created_at.desc' }).catch(() => []),
    db.get('policies', { company_id: 'eq.' + S.cid, active: 'is.true', select: 'id,title', order: 'title' }).catch(() => []), db.get('grc_settings', { company_id: 'eq.' + S.cid, select: 'wb_enabled,wb_token' }).catch(() => [])]);
  const me = S.session.user.id, myDrafts = drafts.filter(d => (d.approvers || []).includes(me)), s = st[0] || {};
  const votes = myDrafts.length ? await db.get('policy_draft_votes', { user_id: 'eq.' + me, select: 'draft_id,decision' }).catch(() => []) : [];
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('مهامي في الحوكمة والالتزام'))}</h1><div class="muted">${esc(tr('ملاحظات التدقيق المسندة إليك، وطلبات المستندات، والإفصاح عن الهدايا وتعارض المصالح، واعتماد مسودات السياسات.'))}</div></div></div>
    ${s.wb_enabled && s.wb_token ? `<div class="note" style="margin-bottom:12px">${esc(tr('للإبلاغ عن مخالفة بسرية ودون ذكر اسمك'))}: <a href="#/speakup/${esc(s.wb_token)}">${esc(tr('قناة البلاغات'))}</a></div>` : ''}
    ${grcCard('mgf', 'ملاحظات التدقيق المسندة إليك', '', mf.findings.map(f => `<div style="border-bottom:1px solid var(--line);padding:8px 0"><b>${esc(uT(f.title))}</b> · ${lab(LMH, f.rating)} · ${bdg(FND_ST[f.status], f.status === 'verifying' ? 'wait' : '')} · ${esc(tr('الموعد'))} ${fdate(f.due)}${f.due && f.due < today() ? ' ' + bdg('متأخر', 'bad') : ''}
      <div class="small muted">${esc(f.engagement)}</div>${f.detail ? `<div class="small" style="white-space:pre-wrap">${esc(uT(f.detail))}</div>` : ''}${f.recommendation ? `<div class="small"><b>${esc(tr('التوصية'))}:</b> ${esc(f.recommendation)}</div>` : ''}
      ${f.verify_note ? `<div class="small note">${esc(tr('ملاحظة المدقق'))}: ${esc(f.verify_note)}</div>` : ''}${f.ext_status === 'requested' ? `<div class="small">${bdg('طلب تمديد', 'wait')} <span class="num">${esc(f.ext_due)}</span></div>` : ''}
      ${f.status !== 'verifying' ? `<div class="row" style="gap:6px;margin-top:6px;flex-wrap:wrap"><button type="button" class="btn sm pri" data-mfr="${f.id}">${esc(tr('الرد وخطة العمل'))}</button><button type="button" class="btn sm" data-mfe="${f.id}">${esc(tr('إرفاق دليل'))}</button>${f.ext_status !== 'requested' ? `<button type="button" class="btn sm" data-mfx="${f.id}">${esc(tr('طلب تمديد'))}</button>` : ''}</div>` : ''}</div>`).join('') || `<p class="muted small">${esc(tr('لا توجد ملاحظات مسندة إليك'))}</p>`)}
    ${mf.requests.length ? grcCard('mgr', 'طلبات المستندات من المدققين', '', mf.requests.map(r => `<div style="border-bottom:1px solid var(--line);padding:8px 0"><div>${esc(uT(r.text))}</div><div class="small muted">${esc(r.engagement)} · ${esc(tr('الموعد'))} ${fdate(r.due)}</div><button type="button" class="btn sm pri" data-mrr="${r.id}">${esc(tr('الرد'))}</button></div>`).join('')) : ''}
    ${myDrafts.length ? grcCard('mgd', 'مسودات سياسات بانتظار اعتمادك', '', myDrafts.map(d => { const v = votes.find(x => x.draft_id === d.id); return `<div style="border-bottom:1px solid var(--line);padding:8px 0"><b>${esc(uT(d.title))}</b> <span class="small muted">${esc(uT(d.created_by_name) || '')}</span>${d.change_note ? `<div class="small muted">${esc(d.change_note)}</div>` : ''}
      <details class="small"><summary>${esc(tr('النص'))}</summary><div style="white-space:pre-wrap">${esc(uT(d.body))}</div></details>${v ? bdg(v.decision === 'approve' ? 'اعتمدت' : 'رفضت', v.decision === 'approve' ? 'ok' : 'bad') : ''}
      <div class="row" style="gap:6px;margin-top:6px"><button type="button" class="btn sm pri" data-mdv="${d.id}" data-ok="1">${esc(tr('اعتماد'))}</button><button type="button" class="btn sm" data-mdv="${d.id}" data-ok="">${esc(tr('رفض'))}</button></div></div>`; }).join('')) : ''}
    ${S.emp ? grcCard('mgg', 'الهدايا والضيافة', grcBtn('mggn', '+ إفصاح عن هدية', 1), tbl([{ t: 'الرقم', h: g => `<span class="num">${esc(g.no || '')}</span>` }, { t: 'الهدية', h: g => lab(GIFT_D, g.direction) + ' · ' + esc(uT(g.counterparty)) },
      { t: 'القيمة', r: 1, h: g => money(g.value) }, { t: 'الحالة', h: g => lab(GIFT_ST, g.status) + (g.decision_note ? `<div class="small muted">${esc(uN(g.decision_note))}</div>` : '') }], gifts, { empty: 'لم تفصح عن هدايا' })) : ''}
    ${S.emp && (bell.coi_due || coi.length) ? grcCard('mgc', tr('إفصاح تعارض المصالح') + ' ' + y, grcBtn('mgcn', coi.length ? 'تحديث' : 'تقديم الإفصاح', !coi.length), coi.length ? `<p class="small">${coi[0].has_conflict ? bdg('أفصحت عن تعارض', 'wait') : bdg('لا تعارض', 'ok')} <span class="num small muted">${fdate(coi[0].signed_at)}</span></p>` : `<p class="small">${bdg('مطلوب منك هذه السنة لأن وظيفتك من المناصب الحساسة', 'bad')}</p>`) : ''}
    ${grcCard('mgx', 'طلبات الاستثناء من السياسات', grcBtn('mgxn', '+ طلب استثناء'), tbl([{ t: 'السياسة', h: x => esc(uT((pols.find(p => p.id === x.policy_id) || {}).title) || '') + (x.scope ? `<div class="small muted">${esc(uT(x.scope))}</div>` : '') },
      { t: 'المدة', h: x => `<span class="num">${esc(x.valid_from)} – ${esc(x.valid_to)}</span>` }, { t: 'الحالة', h: x => bdg({ requested: 'بانتظار القرار', approved: 'موافق عليه', rejected: 'مرفوض' }[x.status], x.status === 'approved' ? 'ok' : x.status === 'rejected' ? 'bad' : 'wait') + (x.note ? `<div class="small muted">${esc(uN(x.note))}</div>` : '') }], pex, { empty: 'لا توجد طلبات' }))}`;
  const F = id => mf.findings.find(f => f.id === id);
  $$('[data-mfr]', page).forEach(b => b.onclick = () => { const f = F(b.dataset.mfr);
    dlg(uT(f.title), `<div class="fg">${field('خطة العمل', `<textarea name="plan" rows="3" maxlength="4000">${esc(f.action_plan || '')}</textarea>`, 'wide')}${field('رد الإدارة', `<textarea name="resp" rows="2" maxlength="4000">${esc(f.response || '')}</textarea>`, 'wide')}
      ${field('ما تم ودليل المعالجة', `<textarea name="ev" rows="2" maxlength="4000">${esc(f.evidence || '')}</textarea>`, 'wide')}<label class="row" style="gap:8px"><input type="checkbox" name="sub" style="width:auto"> ${esc(tr('عولجت الملاحظة: أطلب التحقق والإغلاق من المدقق'))}</label></div>`,
      async x => { await db.rpc('finding_respond', { p_id: f.id, p_plan: x.plan, p_response: x.resp, p_evidence: x.ev, p_submit: !!x.sub }); toast(tr('تم الحفظ')); }, { wide: true }); });
  $$('[data-mfe]', page).forEach(b => b.onclick = () => dlg(tr('إرفاق دليل'), `<div class="fg">${field('العنوان', inp('t', '', 'maxlength="200"'))}${field('الملف', '<input type="file" name="f" required>')}</div>`,
    async () => { const fl = $('#mform').f.files[0], data = await grcFile(fl); await db.rpc('finding_evidence_add', { p_id: b.dataset.mfe, p_title: $('#mform').t.value, p_name: fl.name, p_mime: fl.type || null, p_data: data }); toast(tr('رُفع المستند')); }));
  $$('[data-mfx]', page).forEach(b => b.onclick = () => dlg(tr('طلب تمديد'), `<div class="fg">${field('الموعد الجديد', '<input type="date" name="d" required>')}${field('السبب', '<textarea name="r" rows="2" maxlength="1000" required></textarea>', 'wide')}</div>`,
    async x => { await db.rpc('finding_extend', { p_id: b.dataset.mfx, p_due: x.d, p_reason: x.r }); toast(tr('أُرسل الطلب')); }));
  $$('[data-mrr]', page).forEach(b => b.onclick = () => dlg(tr('الرد'), `<div class="fg">${field('الرد', '<textarea name="r" rows="3" maxlength="4000"></textarea>', 'wide')}${field('المستند (اختياري)', '<input type="file" name="f">')}</div>`,
    async x => { const fl = $('#mform').f.files[0], data = fl ? await grcFile(fl) : null; await db.rpc('doc_request_reply', { p_id: b.dataset.mrr, p_reply: x.r, p_name: fl ? fl.name : null, p_mime: fl ? fl.type || null : null, p_data: data }); toast(tr('أُرسل')); }));
  $$('[data-mdv]', page).forEach(b => b.onclick = () => { const ok = !!b.dataset.ok;
    dlg(tr(ok ? 'اعتماد' : 'رفض'), `<div class="fg">${field('ملاحظة', `<textarea name="n" rows="2" maxlength="2000" ${ok ? '' : 'required'}></textarea>`, 'wide')}</div>`, async x => { const r = await db.rpc('policy_draft_vote', { p_draft: b.dataset.mdv, p_ok: ok, p_note: x.n }); toast(tr(r === 'approved' ? 'اكتمل اعتماد المسودة' : 'سُجّل قرارك')); }); });
  if ($('#mggn', page)) $('#mggn', page).onclick = () => dlg(tr('إفصاح عن هدية'), `<div class="fg">${field('النوع', `<select name="d">${Object.entries(GIFT_D).map(([k, v]) => opt(k, tr(v), 'received')).join('')}</select>`)}
      ${field('الجهة أو الشخص', inp('c', '', 'maxlength="200" required'))}${field('الوصف', '<textarea name="ds" rows="2" maxlength="1000" required></textarea>', 'wide')}${field('القيمة التقديرية', '<input type="number" name="v" min="0" step="any" value="0">')}
      ${field('التاريخ', `<input type="date" name="o" value="${today()}" required>`)}</div>`,
    async x => { const n = await db.rpc('gift_declare', { p_company: S.cid, p: { direction: x.d, counterparty: x.c, description: x.ds, value: x.v, occurred_on: x.o } }); toast(tr('سُجّل الإفصاح') + ' ' + n); });
  if ($('#mgcn', page)) $('#mgcn', page).onclick = () => { const c = coi[0];
    dlg(tr('إفصاح تعارض المصالح') + ' ' + y, `<div class="fg"><label class="row" style="gap:8px"><input type="radio" name="c" value="no" style="width:auto" ${c && !c.has_conflict ? 'checked' : ''}> ${esc(tr('أقر بعدم وجود أي مصلحة تتعارض مع عملي'))}</label>
      <label class="row" style="gap:8px"><input type="radio" name="c" value="yes" style="width:auto" ${c && c.has_conflict ? 'checked' : ''}> ${esc(tr('توجد مصلحة أفصح عنها'))}</label>
      ${field('تفاصيل التعارض', `<textarea name="det" rows="3" maxlength="4000">${esc(c ? c.details || '' : '')}</textarea>`, 'wide')}${field('الأطراف ذات العلاقة (شركات أو أقارب يتعاملون مع المنشأة)', `<textarea name="rel" rows="2" maxlength="2000">${esc(c ? c.related || '' : '')}</textarea>`, 'wide')}</div>`,
      async () => { const Fm = $('#mform'); await db.rpc('coi_declare', { p_company: S.cid, p_conflict: coiPick(Fm), p_details: Fm.det.value, p_related: Fm.rel.value }); toast(tr('سُجّل الإفصاح')); }, { ok: tr('توقيع وإرسال'), wide: true }); };
  $('#mgxn', page).onclick = () => policyExceptionForm(pols);
  await myGrc7(page);   // 0307
  if (typeof myGrc8 === 'function') await myGrc8(page);   // 0335: controls to confirm, engagements to rate
  { const el = document.createElement('div'); page.append(el); await VIEWS['#/aireg'](el, 'mine').catch(e => { el.innerHTML = `<div class="err">${esc(e.message)}</div>`; }); }   // 0377
};
function policyExceptionForm(pols, pid) {
  if (!pols.length) return toast(tr('لا توجد سياسة منشورة لطلب استثناء منها'));
  dlg(tr('طلب استثناء من سياسة'), `<div class="fg">${field('السياسة', `<select name="p" required>${pols.map(p => opt(p.id, uT(p.title), pid || '')).join('')}</select>`)}${field('نطاق الاستثناء', inp('s', '', 'maxlength="300"'))}
    ${field('السبب', '<textarea name="r" rows="3" maxlength="2000" required></textarea>', 'wide')}${field('من', `<input type="date" name="f" value="${today()}" required>`)}${field('إلى', '<input type="date" name="t" required>')}</div>`,
  async x => { await db.rpc('policy_exception_request', { p_policy: x.p, p_emp: S.emp || null, p_scope: x.s, p_reason: x.r, p_from: x.f, p_to: x.t }); toast(tr('أُرسل الطلب')); });
}

/* ---------- the public reporting channel: #/speakup/<token> (no sign-in) ---------- */
const speakupToken = () => (location.hash.match(/^#\/speakup\/([0-9a-f]{32})/) || [])[1] || null;
async function speakupView(token) {
  document.title = tr('قناة البلاغات') + ' · ' + tr('وعد');
  $('#app').innerHTML = `<div class="portal"><div class="muted">${esc(tr('جار التحميل…'))}</div></div>`;
  let ch = null, err = ''; try { ch = await db.rpc('wb_channel', { p_token: token }); } catch (e) { err = e.message; }
  const box = $('.portal'), again = () => speakupView(token);
  if (!ch) { box.innerHTML = `<div class="card"><h2>${esc(tr('الرابط غير صالح'))}</h2><p class="muted">${esc(err)}</p></div>`; return; }
  box.innerHTML = `<div class="phead"><div><h1>${esc((LANG === 'en' && ch.company_en) || ch.company)}</h1><div class="small muted">${esc(tr('قناة البلاغات السرية'))}</div></div><button class="btn sm" id="plg">${LANG === 'en' ? 'العربية' : 'English'}</button></div>
    <div class="card"><p class="small">${esc(tr('أبلغ عن أي مخالفة أو سلوك غير نظامي. لا تحتاج حسابا، ويمكنك عدم ذكر اسمك. لا يُحفظ عنوان جهازك ولا وقت الإرسال.'))}</p>
      ${ch.intro ? `<p class="small" style="white-space:pre-wrap">${esc(ch.intro)}</p>` : ''}<p class="small muted">${esc(tr('تستلم المنشأة البلاغ خلال'))} <b class="num">${ch.ack_days}</b> ${esc(tr('أيام، وتهدف لمعالجته خلال'))} <b class="num">${ch.resolve_days}</b> ${esc(tr('يوما.'))}</p>${ch.handled_by_owner ? `<div class="note small">${esc(tr('يستلم البلاغات حاليا مالك المنشأة، لأنها لم تعيّن معالجا مستقلا بعد.'))}</div>` : ''}</div>
    <div class="card" id="suf"><h2>${esc(tr('بلاغ جديد'))}</h2><form id="sufm" class="fg">
      ${field('نوع المخالفة', `<select name="category" required><option value="">—</option>${Object.entries(WB_CAT).map(([k, v]) => opt(k, tr(v), '')).join('')}</select>`)}${field('صفتك', `<select name="reporter_type">${Object.entries(WB_RT).map(([k, v]) => opt(k, tr(v), 'unknown')).join('')}</select>`)}
      ${field('عنوان مختصر', inp('subject', '', 'maxlength="200" required'), 'wide')}${field('ماذا حدث؟', '<textarea name="body" rows="6" maxlength="8000" required></textarea>', 'wide')}
      ${field('متى؟', inp('occurred', '', 'maxlength="200"'))}${field('أين؟', inp('place', '', 'maxlength="200"'))}${field('الأشخاص المعنيون', '<textarea name="people" rows="2" maxlength="1000"></textarea>', 'wide')}
      <label class="row wide" style="gap:8px"><input type="checkbox" name="anonymous" style="width:auto" checked> ${esc(tr('أبلغ دون ذكر اسمي'))}</label>
      <div class="wide" id="suc" hidden><div class="fg">${field('اسمك', inp('contact_name', '', 'maxlength="150"'))}${field('وسيلة التواصل', inp('contact', '', 'maxlength="200"'))}</div></div>
      ${ch.direct ? `<label class="row wide" style="gap:8px"><input type="checkbox" name="direct" style="width:auto"> ${esc(tr('أرسله مباشرة إلى العضو المستقل في المجلس أو لجنة المراجعة، ولا يراه معالجو البلاغات ولا الإدارة'))}</label>` : ''}
      ${field('مرفقات (PDF أو صور، حتى 5 ملفات، 3 ميجابايت للملف)', '<input type="file" id="suff" multiple accept="application/pdf,image/jpeg,image/png,image/webp">', 'wide')}<p class="small muted wide" style="margin:0">${esc(tr('قد تحمل الملفات اسم من أنشأها أو مكان التصوير. الصور يُحذف منها ذلك قبل الإرسال، أما ملفات PDF فراجعها بنفسك.'))}</p>
      <div class="wide"><button type="submit" class="btn pri">${esc(tr('إرسال البلاغ'))}</button></div></form></div>
    <div class="card" id="suk"><h2>${esc(tr('متابعة بلاغ سابق'))}</h2><div class="row" style="gap:6px;flex-wrap:wrap"><input id="sukk" dir="ltr" autocomplete="off" placeholder="${esc(tr('الرمز السري'))}" style="flex:1;min-width:220px">${grcBtn('sukb', 'عرض', 1)}</div><div id="sukv"></div></div>
    <p class="small muted" style="text-align:center">${esc(tr('نظام وعد'))}</p>`;
  $('#plg').onclick = () => { setLang(LANG === 'en' ? 'ar' : 'en'); again(); };
  const fm = $('#sufm'); fm.anonymous.onchange = () => { $('#suc').hidden = fm.anonymous.checked; };
  fm.onsubmit = async ev => { ev.preventDefault(); const b = fm.querySelector('button[type=submit]'), f = formData(fm), files = [...$('#suff').files].slice(0, 5);
    await busy(b, async () => { try { const r = await db.rpc('wb_submit', { p_token: token, p: Object.assign(f, { anonymous: !!f.anonymous, direct: !!f.direct }) });
      let bad = 0; for (const x of files) { try { const c = await wbClean(x); await db.rpc('wb_attach', { p_key: r.key, p_name: c.name, p_mime: c.mime, p_data: c.data }); } catch (e) { bad++; } }
      $('#suf').innerHTML = `<h2>${esc(tr('تم استلام بلاغك'))}</h2><p>${esc(tr('رقم البلاغ'))}: <b class="num">${esc(r.no)}</b></p>
        <p>${esc(tr('الرمز السري للمتابعة'))}:</p><p><code dir="ltr" style="font-size:18px;user-select:all">${esc(r.key)}</code></p>
        ${bad ? `<div class="note bad small">${esc(tr('ملفات لم تُرفع'))}: <b class="num">${bad}</b>. ${esc(tr('أرفقها من «متابعة بلاغ سابق».'))}</div>` : ''}<div class="note small">${esc(tr('احفظ الرمز الآن في مكان آمن: لا يُعرض مرة أخرى ولا يمكن استعادته، وهو الطريقة الوحيدة لمتابعة البلاغ والرد على أسئلة المعالجين.'))}</div>`;
    } catch (e) { toast(e.message); } }); };
  const show = async () => { const k = $('#sukk').value.trim(), v = $('#sukv'); if (!k) return;
    let c; try { c = await db.rpc('wb_follow', { p_key: k }); } catch (e) { v.innerHTML = `<p class="err">${esc(e.message)}</p>`; return; }
    v.innerHTML = `<p class="small"><b class="num">${esc(c.no)}</b> · ${esc(uT(c.subject))} · ${bdg(WB_ST[c.status], c.closed_on ? 'ok' : 'wait')} · <span class="num">${esc(c.created_on)}</span></p>
      ${(c.messages || []).map(m => `<div class="small" style="padding:6px 8px;margin:4px 0;border-radius:8px;background:${m.side === 'handler' ? 'var(--soft,#eef)' : 'var(--line,#eee)'}"><b>${esc(tr(m.side === 'handler' ? 'المعالج' : 'أنت'))}</b> <span class="muted num">${esc(m.on)}</span><div style="white-space:pre-wrap">${esc(uT(m.body))}</div></div>`).join('')}
      ${c.closed_on ? '' : `<textarea id="sukm" rows="3" maxlength="4000" placeholder="${esc(tr('رسالتك أو معلومات إضافية'))}" style="width:100%;margin-top:6px"></textarea>
        <label class="row small" style="gap:8px"><input type="checkbox" id="sukr" style="width:auto"> ${esc(tr('تعرضت لانتقام بسبب بلاغي'))}</label><div class="row" style="gap:6px;flex-wrap:wrap"><input type="file" id="sukf" style="width:auto" accept="application/pdf,image/jpeg,image/png,image/webp" aria-label="${esc(tr('مرفق'))}">${grcBtn('suks', 'إرسال', 1)}</div>`}${(c.files || []).map(x => `<div class="small muted">📎 ${esc(x)}</div>`).join('')}`;
    if ($('#suks')) $('#suks').onclick = () => busy($('#suks'), async () => { try { const fl = $('#sukf').files[0]; if (fl) { const x = await wbClean(fl); await db.rpc('wb_attach', { p_key: k, p_name: x.name, p_mime: x.mime, p_data: x.data }); } if (!fl || $('#sukm').value.trim()) await db.rpc('wb_reply', { p_key: k, p_body: $('#sukm').value, p_retaliation: $('#sukr').checked }); show(); } catch (e) { toast(e.message); } }); };
  $('#sukb').onclick = show; $('#sukk').onkeydown = e => { if (e.key === 'Enter') show(); };
}

// a reporter's file: a picture is drawn again (the camera's place, time and device stay behind) and takes a neutral name; a PDF is sent as it is
async function wbClean(f) {
  if (f.size > 12 * 1048576) throw new Error(tr('الملف كبير'));
  if (/^image\//.test(f.type)) { const u = URL.createObjectURL(f); try { const im = new Image(); im.src = u; await im.decode(); const k = Math.min(1, 2000 / Math.max(im.naturalWidth, im.naturalHeight)), c = document.createElement('canvas'); c.width = Math.round(im.naturalWidth * k); c.height = Math.round(im.naturalHeight * k); const g = c.getContext('2d'); g.fillStyle = '#fff'; g.fillRect(0, 0, c.width, c.height); g.drawImage(im, 0, 0, c.width, c.height);
    return { name: tr('صورة') + '.jpg', mime: 'image/jpeg', data: c.toDataURL('image/jpeg', 0.85).split(',')[1] }; } finally { URL.revokeObjectURL(u); } }
  if (f.type !== 'application/pdf' || f.size > 3 * 1048576) throw new Error(tr('ملف PDF حتى 3 ميجابايت'));
  return { name: tr('مستند') + '.pdf', mime: 'application/pdf', data: await blobB64(f) };
}

/* ---------- the bell ---------- */
async function grcNotifs(add, safe) {
  if (!S.cid || !S.session) return;
  const r = await safe(db.rpc('grc_bell', { p_company: S.cid })); if (!r) return;
  // «زائدة» 2026-12-22: «مهامي في الحوكمة والالتزام» is in the menu only while it holds a task
  const mine = (+r.findings || 0) + (+r.doc_requests || 0) + (+r.draft_votes || 0) + (r.coi_due ? 1 : 0) + (+r.ai_review || 0) + (+r.ai_cancel || 0); if (mine !== (S.grcMine || 0)) { S.grcMine = mine; if (typeof drawNav === 'function' && $('#nav')) drawNav(); }
  const a = (n, t, h, hot) => { if (n) add(n + ' ' + tr(t), h, hot ? { hot: 1 } : undefined); };
  a(r.findings, 'ملاحظات تدقيق مسندة إليك', '#/mygrc', r.findings_late); a(r.doc_requests, 'طلبات مستندات من المدققين', '#/mygrc', 1); a(r.draft_votes, 'مسودات سياسات بانتظار اعتمادك', '#/mygrc', 1);
  a(r.minutes, 'محاضر بانتظار اعتمادك وتوقيعك', '#/board', 1); if (r.coi_due) add(tr('مطلوب منك إفصاح تعارض المصالح لهذه السنة'), '#/mygrc', { hot: 1 });
  a(r.ai_review, 'أنظمة ذكاء اصطناعي حان موعد مراجعتها', '#/mygrc', 1); a(r.ai_cancel, 'أنظمة ذكاء اصطناعي أُلغي اعتمادها وأنت المسؤول عنها', '#/mygrc', 1); a(r.ai_lone, 'أنظمة ذكاء اصطناعي بلا مسؤول تحتاج مراجعة', '#/grc?t=ai', 1); a(r.ai_peer, 'أنظمة ذكاء اصطناعي تحتاج مراجعة شخص آخر', '#/grc?t=ai', 1); a(r.ai_new, 'أدوات ذكاء اصطناعي أبلغ عنها الموظفون', '#/grc?t=ai');   // 0377
  a(r.wb_new, 'بلاغات جديدة', '#/grc?t=cases', 1); a(r.wb_waiting, 'رسائل من مبلّغين', '#/grc?t=cases', 1); a(r.wb_late, 'بلاغات تجاوزت هدف المعالجة', '#/grc?t=cases', 1);
  a(r.verify, 'ملاحظات بانتظار تحقق المدقق', '#/iaudit?t=eng'); a(r.extensions, 'طلبات تمديد ملاحظات', '#/iaudit?t=eng', 1); a(r.requests_answered, 'ردود على طلبات المستندات', '#/iaudit?t=eng');
  a(r.dsr_due, 'طلبات أصحاب بيانات تقترب مهلتها', '#/grc?t=pdpl', 1); a(r.breach_notify, 'حوادث تسرب لم تُبلّغ الجهة المختصة عنها', '#/grc?t=pdpl', 1); a(r.gifts, 'هدايا بانتظار القرار', '#/grc?t=ethics');
  a(r.obligations_due, 'التزامات تنظيمية مستحقة', '#/grc?t=oblig'); a(r.exceptions, 'طلبات استثناء من السياسات', '#/policies');
  a(r.kri, 'مؤشرات مخاطر تجاوزت حدها', '#/grc?t=risk', 1); a(r.appetite, 'مخاطر تتجاوز الشهية', '#/grc?t=risk', 1); a(r.vendors, 'موردون حان إعادة تقييمهم', '#/grc?t=vendors'); a(r.certs, 'شهادات موردين تنتهي قريبا', '#/grc?t=vendors');
}

/* ---------- policies (hrplus.js #/policies): versions, targeting, yearly acknowledgement, quiz, drafts, exceptions ---------- */
const polWriter = () => isHR() || grcIs('compliance');
const polForMe = p => !((p.target_depts || []).length + (p.target_emps || []).length) || !!(S.myEmp && ((p.target_depts || []).includes(S.myEmp.department_id) || (p.target_emps || []).includes(S.myEmp.id)));
async function policyAckDo(p, done) {
  if (!p.quiz || !p.quiz.length) { await db.rpc('policy_ack', { p_policy: p.id, p_answers: null }); done(); return; }
  dlg(tr('اختبار فهم السياسة'), `<div class="fg">${p.quiz.map((qq, i) => `<div class="wide"><b>${i + 1}. ${esc(qq.q)}</b>${qq.options.map((o, j) => `<label class="row small" style="gap:8px"><input type="radio" name="q${i}" value="${j}" style="width:auto" required> ${esc(o)}</label>`).join('')}</div>`).join('')}</div>`,
    async f => { const ans = p.quiz.map((qq, i) => f['q' + i] == null || f['q' + i] === '' ? null : String(f['q' + i])); const r = await db.rpc('policy_ack', { p_policy: p.id, p_answers: ans }); toast(tr('اجتزت الاختبار') + (r && r.score != null ? ' ' + r.score + '%' : '')); done(); }, { ok: tr('إرسال الإجابات والإقرار'), wide: true });
}
async function policyHistoryDlg(p) {
  let h; try { h = await db.rpc('policy_history', { p_policy: p.id }); } catch (e) { toast(e.message); return; }
  modal(tr('سجل إصدارات السياسة') + ' · ' + uT(p.title), `${(h.versions || []).map(v => `<details style="border-bottom:1px solid var(--line);padding:6px 0" ${v.version === h.current ? 'open' : ''}><summary>${esc(tr('الإصدار'))} <b class="num">${v.version}</b> ${v.status === 'current' ? bdg('الحالي', 'ok') : bdg('سابق')}
      <span class="small muted num">${fdate(v.published_at)}</span> · ${esc(tr('أقر به'))} <b class="num">${v.acks}</b>${v.approved_by ? ' · ' + esc(tr('اعتمده')) + ' ' + esc(v.approved_by) : ''}</summary>${v.note ? `<p class="small muted">${esc(uN(v.note))}</p>` : ''}<div class="small" style="white-space:pre-wrap">${esc(uT(v.body))}</div></details>`).join('')}
    <h3 style="font-size:15px">${esc(tr('الإقرارات بكل إصدار'))}</h3>${tbl([{ t: 'الموظف', h: a => esc(uT(a.emp)) + ` <span class="small muted num">${esc(a.emp_no || '')}</span>` }, { t: 'الإصدار', r: 1, h: a => String(a.version) }, { t: 'السنة', r: 1, h: a => a.year ? String(a.year) : '—' },
      { t: 'التاريخ', h: a => fdate(a.at) }, { t: 'الاختبار', r: 1, h: a => a.score == null ? '—' : a.score + '%' }], h.acks || [], { empty: 'لا توجد إقرارات' })}`, { wide: true });
}
async function policySettingsDlg(p) {
  const [deps, keys] = await Promise.all([db.get('departments', { company_id: 'eq.' + S.cid, select: 'id,name', order: 'name' }).catch(() => []), db.get('policy_quiz_keys', { policy_id: 'eq.' + p.id }).catch(() => [])]);
  const key = (keys[0] || {}).answers || [], qs0 = (p.quiz || []).map((qq, i) => qq.q + '\n' + qq.options.map((o, j) => (key[i] === j ? '* ' : '') + o).join('\n')).join('\n\n');
  dlg(tr('الاستهداف والاختبار') + ' · ' + uT(p.title), `<div class="fg"><div class="wide"><b>${esc(tr('الإدارات المستهدفة (بلا اختيار = كل الموظفين)'))}</b><div class="row" style="gap:10px;flex-wrap:wrap">${deps.map(dp => `<label class="small"><input type="checkbox" name="d_${dp.id}" style="width:auto" ${(p.target_depts || []).includes(dp.id) ? 'checked' : ''}> ${esc(uN(dp.name))}</label>`).join('') || esc(tr('لا توجد إدارات'))}</div></div>
      <label class="row wide" style="gap:8px"><input type="checkbox" name="y" style="width:auto" ${p.ack_yearly ? 'checked' : ''}> ${esc(tr('يُطلب الإقرار كل سنة (مثل مدونة السلوك)'))}</label>
      ${field('اختبار الفهم (سؤال في أول سطر ثم الخيارات، وضع * قبل الإجابة الصحيحة، وسطر فارغ بين الأسئلة)', `<textarea name="q" rows="8" maxlength="6000">${esc(qs0)}</textarea>`, 'wide')}</div>
    <p class="small muted">${esc(tr('حتى 10 أسئلة، ويلزم 80% للإقرار. الإجابات الصحيحة لا تصل إلى الموظفين.'))}</p>`,
  async f => { const ds = deps.filter(dp => f['d_' + dp.id]).map(dp => dp.id);
    const quiz = String(f.q || '').split(/\n\s*\n/).map(b => b.split('\n').map(x => x.trim()).filter(Boolean)).filter(b => b.length).map(b => { const opts = b.slice(1); const ans = opts.findIndex(o => o.startsWith('*'));
      return { q: b[0], options: opts.map(o => o.replace(/^\*\s*/, '')), answer: ans }; });
    if (quiz.some(qq => qq.answer < 0)) throw new Error(tr('حدد الإجابة الصحيحة لكل سؤال'));
    await db.rpc('policy_settings_set', { p_policy: p.id, p_depts: ds, p_yearly: !!f.y, p_quiz: quiz }); toast(tr('تم الحفظ')); }, { wide: true });
}
async function policyDraftsDlg(pols, seed) {   // seed: a ready text to start a new draft from (aipol.js)
  const [ds, vs] = await Promise.all([db.get('policy_drafts', { company_id: 'eq.' + S.cid, order: 'created_at.desc' }), db.get('policy_draft_votes', { company_id: 'eq.' + S.cid })]);
  GRC_US = GRC_US.length ? GRC_US : await memberNames();
  const D_ST = { draft: 'مسودة', in_review: 'قيد الاعتماد', approved: 'معتمدة، جاهزة للنشر', rejected: 'مرفوضة', published: 'منشورة' };
  const d = modal(tr('مسودات السياسات'), `<p class="small muted">${esc(tr('تُصاغ السياسة أو تعديلها كمسودة، ثم يعتمدها كل المعتمدين المختارين، ثم تُنشر إصدارا جديدا. تبقى الإقرارات السابقة محفوظة مع إصدارها.'))}</p>
    ${tbl([{ t: 'المسودة', h: x => esc(uT(x.title)) + `<div class="small muted">${x.policy_id ? esc(tr('تعديل')) + ': ' + esc(uT((pols.find(p => p.id === x.policy_id) || {}).title) || '') : esc(tr('سياسة جديدة'))}</div>` },
      { t: 'المعتمدون', h: x => (x.approvers || []).map(u => { const v = vs.find(z => z.draft_id === x.id && z.user_id === u); return esc(uName(u) || '') + (v ? ' ' + (v.decision === 'approve' ? '✓' : '✗') : ''); }).join('، ') || '—' },
      { t: 'الحالة', h: x => bdg(D_ST[x.status], x.status === 'approved' ? 'ok' : x.status === 'rejected' ? 'bad' : 'wait') }], ds, { onRow: true, empty: 'لا توجد مسودات' })}
    <div class="row" style="margin-top:8px">${grcBtn('pdn', '+ مسودة', 1)} ${grcBtn('pdai', 'قالب: سياسة استخدام الذكاء الاصطناعي')}</div>`, { wide: true });
  const form = (x, sd) => { d.close(); const v = x || sd || {};
    dlg(x ? uT(x.title) : tr('مسودة سياسة'), `<div class="fg">${field('السياسة', `<select name="p">${none(v.policy_id || '', tr('سياسة جديدة'))}${pols.map(p => opt(p.id, uT(p.title), v.policy_id || '')).join('')}</select>`)}
        ${field('العنوان', inp('title', v.title || '', 'required maxlength="200"'))}${field('العنوان بالإنجليزية', inp('title_en', v.title_en || '', 'dir="ltr" maxlength="200"'))}
        ${field('النص', `<textarea name="body" rows="8">${esc(v.body || '')}</textarea>`, 'wide')}${field('النص بالإنجليزية (اختياري)', `<textarea name="body_en" rows="4" dir="ltr">${esc(v.body_en || '')}</textarea>`, 'wide')}
        ${field('ما الذي تغيّر', `<textarea name="note" rows="2" maxlength="2000">${esc(v.change_note || '')}</textarea>`, 'wide')}
        ${x && x.status !== 'published' ? `<div class="wide"><b>${esc(tr('المعتمدون'))}</b><div class="row" style="gap:10px;flex-wrap:wrap">${GRC_US.map(u => `<label class="small"><input type="checkbox" name="a_${u.user_id}" style="width:auto" ${(x.approvers || []).includes(u.user_id) ? 'checked' : ''}> ${esc(uN(u.name))}</label>`).join('')}</div></div>
          <label class="row wide" style="gap:8px"><input type="checkbox" name="send" style="width:auto"> ${esc(tr('إرسال للمعتمدين'))}</label>` : ''}
        ${x && x.status === 'approved' ? `<label class="row wide" style="gap:8px"><input type="checkbox" name="pub" style="width:auto"> ${esc(tr('نشر المسودة إصدارا جديدا'))}</label>` : ''}</div>`,
      async f => { if (x && x.status === 'approved' && f.pub) { await db.rpc('policy_draft_publish', { p_draft: x.id }); toast(tr('نُشرت السياسة')); return; }
        const id = await db.rpc('policy_draft_save', { p_company: S.cid, p_draft: x ? x.id : null, p_policy: blank(f.p), p_title: f.title, p_title_en: blank(f.title_en), p_body: f.body, p_body_en: blank(f.body_en), p_note: blank(f.note) });
        if (f.send) await db.rpc('policy_draft_submit', { p_draft: id, p_approvers: GRC_US.filter(u => f['a_' + u.user_id]).map(u => u.user_id) }); toast(tr('تم الحفظ')); }, { wide: true }); };
  $('#pdn', d).onclick = () => form(null); on7(d, '#pdai', () => form(null, AI_POLICY)); if (seed) return form(null, seed);
  bindRows(d, ds, x => x.status === 'published' ? null : form(x));
}
async function policyExceptionsDlg(pols) {
  const [xs, em] = await Promise.all([db.get('policy_exceptions', { company_id: 'eq.' + S.cid, order: 'created_at.desc' }), namesMap()]);
  const d = modal(tr('الاستثناءات من السياسات'), tbl([{ t: 'السياسة', h: x => esc(uT((pols.find(p => p.id === x.policy_id) || {}).title) || '') + (x.scope ? `<div class="small muted">${esc(uT(x.scope))}</div>` : '') },
    { t: 'الموظف', h: x => esc(x.employee_id && em[x.employee_id] ? uT(em[x.employee_id].full_name) : x.requested_by_name || '') }, { t: 'السبب', h: x => esc(uN(x.reason)) }, { t: 'المدة', h: x => `<span class="num">${esc(x.valid_from)} – ${esc(x.valid_to)}</span>` },
    { t: 'القرار', h: x => x.status === 'requested' ? `<button type="button" class="btn sm pri" data-pxa="${x.id}">${esc(tr('موافقة'))}</button> <button type="button" class="btn sm" data-pxr="${x.id}">${esc(tr('رفض'))}</button>` : bdg(x.status === 'approved' ? 'موافق عليه' : 'مرفوض', x.status === 'approved' ? (x.valid_to < today() ? '' : 'ok') : 'bad') + (x.decided_by_name ? `<div class="small muted">${esc(uT(x.decided_by_name))}</div>` : '') }],
    xs, { empty: 'لا توجد طلبات' }), { wide: true });
  const dec = ok => b => b.onclick = () => { const n = ok ? null : prompt(tr('سبب الرفض')); if (!ok && !n) return; busy(b, async () => { try { await db.rpc('policy_exception_decide', { p_id: b.dataset.pxa || b.dataset.pxr, p_ok: ok, p_note: n }); d.close(); policyExceptionsDlg(pols); } catch (e) { toast(e.message); } }); };
  $$('[data-pxa]', d).forEach(dec(true)); $$('[data-pxr]', d).forEach(dec(false));
}

/* ---------- board minutes: circulate, members approve and sign, final approval locks; calendar and charters (gov.js) ---------- */
const MIN_ST = { draft: ['مسودة', ''], circulated: ['معروض على الأعضاء', 'wait'], approved: ['معتمد', 'ok'] };
async function govMinutesTab(box, bodies) {
  const ms = await db.get('gov_meetings', { company_id: 'eq.' + S.cid, status: 'eq.held', order: 'at.desc', limit: 100 }), bn = id => (bodies.find(b => b.id === id) || {}).name || '—';
  box.innerHTML = grcCard('gmm', 'اعتماد المحاضر', '', tbl([{ t: 'الاجتماع', h: m => `<span class="num">${esc(m.no || '')}</span> <b>${esc(bn(m.body_id))}</b> <span class="num small">${esc(atLocal(m.at).replace('T', ' '))}</span>` },
    { t: 'المحضر', h: m => m.minutes ? bdg(...MIN_ST[m.minutes_status || 'draft']) + (m.minutes_round ? ` <span class="small muted">${esc(tr('الجولة'))} <span class="num">${m.minutes_round}</span></span>` : '') : bdg('لم يُكتب', 'bad') }], ms, { onRow: true, empty: 'لا توجد اجتماعات منعقدة' })
    + `<p class="small muted">${esc(tr('يُعرض المحضر على الأعضاء فيعلّقون ويعتمدون ويوقّعون من بوابة المجلس أو رابطهم الخاص. تعديل النص أو الحضور أو القرارات أثناء العرض يعيده مسودة، وبعد الاعتماد النهائي يُقفل، والتصحيح بإصدار جديد مرتبط به.'))}</p>`);
  bindRows($('#gmm', box), ms, m => { location.hash = '#/gov?t=meeting&id=' + m.id; });   // 0307: the meeting's file
}
async function govCalendarTab(box, bodies) {
  const y = new Date(today()).getFullYear(), [cal, done, al] = await Promise.all([db.get('gov_calendar', { company_id: 'eq.' + S.cid, order: 'month,day.nullsfirst' }), db.get('gov_calendar_done', { company_id: 'eq.' + S.cid, year: 'eq.' + y }),
    db.rpc('gov_extra_alerts', { p_company: S.cid })]);
  const bn = id => (bodies.find(b => b.id === id) || {}).name || '—', today0 = today();
  box.innerHTML = ((al.members_ending || []).length ? grcCard('gcae', 'عضويات تنتهي خلال 60 يوما', '', al.members_ending.map(x => `<div class="small">${esc(uN(x.name))} · ${esc(uT(x.body))} · <span class="num">${esc(x.until)}</span></div>`).join('')) : '')
    + grcCard('gca', tr('التقويم السنوي للمجلس واللجان') + ' ' + y, grcBtn('gcan', '+ بند', 1), tbl([{ t: 'الشهر', r: 1, h: c => String(c.month) + (c.day ? '/' + c.day : '') }, { t: 'البند', h: c => esc(uT(c.title)) + `<div class="small muted">${lab(GCAL_K, c.kind)}${c.body_id ? ' · ' + esc(bn(c.body_id)) : ''}${c.owner_name ? ' · ' + esc(uN(c.owner_name)) : ''}</div>` },
      { t: tr('السنة') + ' ' + y, h: c => { const dn = done.find(x => x.calendar_id === c.id); return dn ? bdg('تم', 'ok') + ` <span class="small muted num">${esc(dn.done_on)}</span>` : `<button type="button" class="btn sm" data-gcd="${c.id}">${esc(tr('تم'))}</button>` + (c.month < +today0.slice(5, 7) ? ' ' + bdg('متأخر', 'bad') : ''); } }],
      cal.filter(c => c.active), { onRow: true, empty: 'أضف الاجتماعات الدورية والتقارير والإفصاحات المطلوبة خلال السنة' }) + `<p class="small muted">${esc(tr('وعد لا يحدد عدد الاجتماعات الإلزامية ولا مواعيدها: أدخلها من نظام الشركات ولوائح الجهة المنظمة لنشاطك ونظام المنشأة الأساس.'))}</p>`)
    + grcCard('gch', 'مواثيق المجالس واللجان', '', tbl([{ t: 'المجلس أو اللجنة', h: b => esc(uN(b.name)) }, { t: 'الإصدار', r: 1, h: b => String(b.charter_version || 0) },
      { t: 'الاعتماد', h: b => b.charter ? (b.charter_approved_on ? bdg('معتمد', 'ok') + ` <span class="small num">${esc(b.charter_approved_on)}</span>` : bdg('بانتظار الاعتماد', 'wait')) : bdg('لا يوجد ميثاق', 'bad') },
      { t: 'المراجعة', h: b => fdate(b.charter_review_on) + (b.charter_review_on && b.charter_review_on <= today0 ? ' ' + bdg('حان', 'bad') : '') }], bodies, { onRow: true, empty: 'لا توجد مجالس أو لجان' }));
  const cForm = c => grcForm('gov_calendar', 'بند التقويم', [['title', 'البند', 'text', { req: 1, wide: 1 }], ['kind', 'النوع', 'sel', { m: GCAL_K, def: 'meeting' }], ['body_id', 'المجلس أو اللجنة', 'opt', { m: Object.fromEntries(bodies.map(b => [b.id, b.name])) }],
    ['month', 'الشهر', 'num', { min: 1, mx: 12, req: 1 }], ['day', 'اليوم', 'num', { min: 1, mx: 31 }], ['owner_name', 'المسؤول', 'text', { max: 150 }], ['notes', 'ملاحظات', 'area', { max: 1000 }], ['active', 'نشط', 'chk', { def: true }]], c);
  $('#gcan', box).onclick = () => cForm(null);
  bindRows($('#gca', box), cal.filter(c => c.active), cForm);
  $$('[data-gcd]', box).forEach(b => b.onclick = e => { e.stopPropagation(); busy(b, async () => { try { await db.ins('gov_calendar_done', { calendar_id: b.dataset.gcd, company_id: S.cid, year: y }); route(); } catch (er) { toast(er.message); } }); });
  bindRows($('#gch', box), bodies, b => { const d = grcForm('gov_bodies', 'الميثاق', [['charter', 'نص الميثاق', 'area', { max: 20000, rows: 10 }], ['charter_review_on', 'موعد المراجعة', 'date']], b, { note: 'تغيير النص يرفع رقم الإصدار ويلغي الاعتماد السابق.' });
    if (b.charter && !b.charter_approved_on) $('#mform .fg', d).insertAdjacentHTML('afterend', `<div class="row">${grcBtn('gcha', 'اعتماد الميثاق الحالي', 1)}</div>`);
    const a = $('#gcha', d); if (a) a.onclick = () => busy(a, async () => { try { await db.rpc('gov_charter_approve', { p_body: b.id }); d.close(); route(); } catch (e) { toast(e.message); } }); });
}
// the board portal (signed in): minutes waiting for my approval and signature
async function boardMinutesCard(el) {
  if (!el) return;
  const ms = await db.rpc('my_minutes', { p_company: S.cid }).catch(() => []);
  if (!ms.length) return;
  el.innerHTML = grcCard('bmm', 'محاضر بانتظار اعتمادك وتوقيعك', '', ms.map(m => `<div style="border-bottom:1px solid var(--line);padding:8px 0"><b>${esc(uT(m.body))}</b> · <span class="num">${esc(atLocal(m.at).replace('T', ' '))}</span> ${m.signed ? bdg('وقّعت', 'ok') : m.approved ? bdg('اعتمدت', 'ok') : ''}
    <div class="row" style="gap:6px;margin-top:6px">${m.signed ? '' : `<button type="button" class="btn sm pri" data-bma="${m.id}" data-a="sign">${esc(tr('قراءة وتوقيع'))}</button>`}<button type="button" class="btn sm" data-bma="${m.id}" data-a="comment">${esc(tr('ملاحظة'))}</button></div></div>`).join(''));
  minutesBind(el, '[data-bma]', 'bma', ms, (id, a, n, nm, sg) => db.rpc('gov_minutes_act', { p_meeting: id, p_action: a, p_note: n, p_name: nm, p_sign: sg }), route);
}
function minutesBind(root, sel, key, ms, send, again) {
  $$(sel, root).forEach(b => b.onclick = () => { const m = ms.find(x => x.id === b.dataset[key]);
    if (b.dataset.a === 'sign') return minutesSign(m, async (a, n, nm, sg) => { await send(m.id, a, n, nm, sg); again(); });
    modal(tr('ملاحظتك على المحضر'), `<div class="card small" style="max-height:40vh;overflow:auto">${minutesHtml(m.content)}</div><div class="fg">${field('ملاحظة', '<textarea name="n" rows="3" maxlength="4000" required></textarea>', 'wide')}</div>`, { ok: tr('إرسال'), wide: true, onOk: async f => { await send(m.id, 'comment', f.n, null, null); toast(tr('تم الحفظ')); again(); } }); });
}
// the external member's private link: the same actions
function gpMinutes(token, o, box) {
  const ms = (o.meetings || []).filter(m => m.minutes_status === 'circulated'); if (!ms.length) return;
  box.insertAdjacentHTML('afterbegin', grcCard('gpmm', 'محاضر بانتظار اعتمادك وتوقيعك', '', ms.map(m => `<div style="border-bottom:1px solid var(--line);padding:8px 0"><span class="num">${esc(atLocal(m.at).replace('T', ' '))}</span> ${m.my_signed ? bdg('وقّعت', 'ok') : m.my_approved ? bdg('اعتمدت', 'ok') : ''}
    <div class="row" style="gap:6px;margin-top:6px">${m.my_signed ? '' : `<button type="button" class="btn sm pri" data-gpma="${m.id}" data-a="sign">${esc(tr('قراءة وتوقيع'))}</button>`}<button type="button" class="btn sm" data-gpma="${m.id}" data-a="comment">${esc(tr('ملاحظة'))}</button></div></div>`).join('')));
  minutesBind(box, '[data-gpma]', 'gpma', ms.map(m => Object.assign({ me: o.member }, m)), (id, a, n, nm, sg) => db.rpc('gov_portal_minutes', { p_token: token, p_meeting: id, p_action: a, p_note: n, p_name: nm, p_sign: sg }), () => gpPublicView(token));
}
