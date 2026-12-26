/* ===== 0343 production readiness: failed server calls reported to the Waad team (function name and error code only),
   and the bell notice when a webhook address stopped receiving (its deliveries were given up) ===== */
const SRV_SEEN = new Set();
// called by core.js api0 on a failed call; at most 10 different faults per page, each once, never about itself
function srvErrLog(path, status, code) {
  if (DEMO || !S.session || typeof srvErrWorth !== 'function') return;
  const fn = srvFnOf(path), c = fn && srvErrWorth(status, code);
  if (!c || fn === 'log_server_error' || fn === 'log_client_error') return;
  const k = fn + ':' + c; if (SRV_SEEN.has(k) || SRV_SEEN.size >= 10) return; SRV_SEEN.add(k);
  db.rpc('log_server_error', { p_company: S.cid || null, p_fn: fn, p_code: c, p_status: +status || 0 }).catch(() => {});
}
/* ----- 0347: a task given from a report or from the SWOT analysis: an executive directive (0324) that remembers the figure it came from ----- */
// o: { sec, about, subject, kind, from, to }; done(id) after it was sent
async function rvTaskForm(o, done) {
  const [deps, ppl, sug] = await Promise.all([db.get('departments', { company_id: 'eq.' + S.cid, select: 'id,name,name_en,head_id', order: 'name' }).catch(() => []), db.rpc('staff_directory', { p_company: S.cid }).catch(() => []), db.rpc('report_managers_suggest', { p_company: S.cid }).catch(() => [])]);
  const dep = o.sec.startsWith('d:') ? o.sec.slice(2) : '', m = dep ? null : (sug || []).find(x => x.section === o.sec), heads = deps.filter(d => d.head_id), me = S.emp;
  const hd = dep && (deps.find(d => d.id === dep) || {}).head_id;
  const mem = m ? (await db.get('members', { company_id: 'eq.' + S.cid, user_id: 'eq.' + m.user_id, select: 'employee_id' }).catch(() => []))[0] : null, pre = hd || (mem && mem.employee_id) || '';
  modal(tr('تكليف بمهمة من التقرير'), `<p class="small muted">${esc(tr('تصل المهمة للمسؤول بتنبيه، ويفيد بما تم، وتظهر حالتها في التقرير القادم.'))}</p>
    <div class="fg">${field('المهمة', inp('s', o.subject || '', 'required maxlength="300"'), 'wide')}${field('المسؤول', `<select name="e"><option value="">—</option>${(ppl || []).filter(p => p.id !== me).map(p => opt(p.id, uN(p.name) + (p.job ? ' · ' + uN(p.job) : ''), pre)).join('')}</select>`)}
    ${heads.length ? field('أو مدير القسم', `<select name="d"><option value="">—</option>${heads.map(d => opt(d.id, (LANG === 'en' && d.name_en) || uN(d.name))).join('')}</select>`) : ''}${field('الموعد', `<input type="date" name="u" min="${today()}" value="${addDays(today(), 7)}" required>`)}
    ${field('الأولوية', `<select name="p">${opt('normal', tr('عادي'))}${opt('urgent', tr('عاجل'))}</select>`)}${field('التفاصيل', '<textarea name="b" rows="3" maxlength="10000"></textarea>', 'wide')}</div>`,
    { onOk: async f => { if (!f.e && !f.d) throw Error(tr('اختر المسؤول'));
      const id = await db.rpc('report_task', { p_company: S.cid, p: { to_emp: f.e || '', to_dept: f.e ? '' : f.d || '', subject: f.s, body: f.b, due: f.u, priority: f.p }, p_rpt: { sec: o.sec, about: o.about || '', kind: o.kind || '', from: o.from || '', to: o.to || '' } });
      toast(tr('أُرسلت المهمة')); if (done) await done(id); } });
}
const MA_KEYS = { overdue_ar: 'متأخرات العملاء (ريال)', overdue_ap: 'متأخرات الموردين (ريال)', cash_months: 'أشهر تغطيها السيولة', net_margin: 'هامش صافي الربح ٪', payroll_ratio: 'الرواتب من الإيرادات ٪', top_customer: 'حصة أكبر عميل ٪', sales_growth: 'نمو المبيعات عن العام الماضي ٪', turnover: 'معدل الدوران ٪',
  absence: 'نسبة الغياب آخر 30 يوما ٪', docs_expired: 'مستندات منتهية', contracts_expiring: 'عقود تنتهي خلال 60 يوما', tickets_open: 'تذاكر مفتوحة', it_overdue: 'تذاكر تقنية متأخرة', qc_reject: 'نسبة رفض الجودة ٪', slow_stock: 'أصناف راكدة منذ 180 يوما', legal_claims: 'مطالبات قضائية (ريال)' };
const MA_MONEY = /^(d_(sales|net_sales|profit|collections|expenses|purchases|payroll|receivables|payables|cash|stock_value)|overdue_a[rp]|legal_claims)$/;
const maName = k => tr((typeof KPI_DM !== 'undefined' && KPI_DM[k]) || MA_KEYS[k] || k), maVal = (k, v) => v == null ? '—' : MA_MONEY.test(k) ? money(v) : `<span class="num">${esc(String(Math.round(n0(v) * 100) / 100))}</span>`;

// the bell: an address whose deliveries were given up today or yesterday (owner / admins; one line per address per day)
const ABS_T = { never: 'موظف بلا أي تسجيل حضور', watch: 'غياب يقترب من حد الإنذار', warn_due: 'استحق إنذار الغياب الكتابي', warned: 'أُنذر ولم يعد إلى العمل', art80: 'غياب تجاوز الحد النظامي', art80_no_warning: 'غياب تجاوز الحد دون إنذار' };
async function r1Notifs(add, safe) {
  // 0346: an employee whose absence nears or passes the limits of art. 80(7): management, HR and his manager
  if (S.cid && (isHR() || has('manager') || hrCan('hr_att') || hrCan('hr_disc'))) ((await safe(db.rpc('absence_bell', { p_company: S.cid }))) || []).slice(0, 20).forEach(r => add(tr(ABS_T[r.level] || r.level) + ': ' + r.name + ' · ' + (r.streak >= 7 ? r.streak + ' ' + tr('أيام عمل متتالية') : r.total + ' ' + tr('يوما في السنة العقدية')), isHR() || hrCan('hr_att') || hrCan('hr_disc') ? '#/absence/' + r.emp : '#/att', { hot: r.level !== 'watch' && r.level !== 'never', at: r.day }));
  // 0347: a figure passed the limit the owner set (the owner and whoever he chose); the manager's comment before his report leaves
  if (S.cid) { ((await safe(db.rpc('metric_alert_bell', { p_company: S.cid }))) || []).slice(0, 10).forEach(r => add(tr('تجاوز حد') + ': ' + maName(r.metric) + (r.branch ? ' · ' + r.branch : '') + ' · ' + String(r.v), has('owner', 'admin') ? '#/limits' : '#/report', { hot: 1, at: r.at }));
    ((await safe(db.rpc('report_note_bell', { p_company: S.cid }))) || []).forEach(r => add(tr('اكتب تعليقك على تقرير قسمك قبل وصوله للإدارة'), '#/report?k=' + r.kind + '&f=' + r.from + '&t=' + r.to + '&s=' + r.sec, { at: r.to })); }
  if (!has('owner', 'admin') || !S.cid) return;
  const rows = await safe(db.rpc('webhook_dead_alerts', { p_company: S.cid }));
  (rows || []).forEach(r => add(tr('توقف إرسال الإشعارات الآلية (Webhook) إلى') + ' ' + (r.host || '') + ' · ' + r.n + ' ' + tr('لم يُرسل'), '#/settings?tab=int', { hot: 1, at: r.day }));
}
