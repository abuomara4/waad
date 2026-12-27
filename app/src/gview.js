'use strict';
/* ===== 0384: looking into a subsidiary without changing it. The group's owner names one or more people, the companies and what they see (a card in the group's settings); the subsidiary's owner and admins see who may look and the days they did. The delegate finds the company
   in his switcher (core.js csOpt, viewBar). The refusal of every change is the database's (0384_group_delegates.sql). ===== */
const VW_SCOPE = { all: ['كل الإدارات', 'المالية والموارد البشرية والمبيعات والمشتريات والمخزون والمشاريع'], finance: ['المالية', 'الدفاتر والقوائم والضريبة والرواتب، ومعها سجلات الموظفين وفواتير العملاء والموردين والمخزون والمشاريع التي تُبنى عليها'],
  hr: ['الموارد البشرية', 'بيانات الموظفين ورواتبهم وحضورهم وطلباتهم والتوظيف'], sales: ['المبيعات', 'العملاء والعملاء المحتملون والعروض والفواتير'], purch: ['المشتريات', 'الموردون والأوامر وفواتيرهم'],
  stock: ['المخزون', 'الأصناف والمستودعات والحركات'], proj: ['المشاريع', 'المشاريع ومستخلصاتها'] };
const VW_END = { owner: 'أنهاه مالك المجموعة', date: 'انتهت مدته', left: 'لم يعد مستخدما في المجموعة', company: 'خرجت المنشأة من المجموعة', member: 'صار مستخدما في المنشأة', grantor: 'لم يعد مالك المجموعة يدير المنشأة', replaced: 'حل محله تفويض أحدث', account: 'حُذف حسابه', tier: 'متوقف: مجموعات الشركات في باقة «مؤسسات»' };
const vwScopes = s => (s || []).map(x => esc(tr((VW_SCOPE[x] || [x])[0]))).join('، ');
const vwDay = t => t ? `<span class="num">${esc(saT(t).slice(0, 10))}</span>` : '—';
function vwOpens(d) {
  modal(tr('سجل الاطلاع') + ': ' + uN(d.name), `<p class="muted small">${esc(tr('كل يوم فتح فيه بيانات المنشأة، ووقت أول فتح وآخره.'))}</p>${tbl([{ t: 'اليوم', h: o => `<span class="num">${esc(o.day)}</span>` },
    { t: 'أول فتح', h: o => `<span class="num">${esc(saT(o.first).slice(11, 16))}</span>` }, { t: 'آخر فتح', h: o => `<span class="num">${esc(saT(o.last).slice(11, 16))}</span>` }, { t: 'المرات', h: o => `<span class="num">${o.n}</span>` }], d.opens, { empty: 'لم يفتحها بعد', search: false, cards: false })}`);
}
const vwCols = co => [{ t: 'الشخص', h: d => `<b data-nt>${esc(d.name)}</b><div class="small muted">${esc(uN(d.reason))}</div>` }, ...(co ? [{ t: 'المنشأة', h: d => `<span data-nt>${esc(d.company)}</span>` }] : []), { t: 'يطلع على', h: d => vwScopes(d.scopes) },
  { t: 'من', h: d => vwDay(d.since) }, { t: 'حتى', h: d => d.until ? `<span class="num">${esc(d.until)}</span>` : esc(tr('مفتوح')) },
  { t: 'آخر اطلاع', h: d => d.opens.length ? `<button type="button" class="btn sm" data-vwo="${d.id}" aria-label="${esc(tr('سجل الاطلاع') + ' ' + uN(d.name))}"><span class="num">${esc(d.opens[0].day)}</span></button>` : esc(tr('لم يفتحها بعد')) },
  { t: 'الحالة', h: d => d.state ? `<span class="badge">${esc(tr(VW_END[d.state] || 'منتهٍ'))}</span>` : `<span class="badge ok">${esc(tr('فعّال'))}</span>` }];
const vwWire = (box, rows) => $$('[data-vwo]', box).forEach(b => b.onclick = () => vwOpens(rows.find(d => d.id === b.dataset.vwo)));
// the group's owner (branches.js groupCard)
async function grpDelegatesCard(el, g) {
  const box = document.createElement('div'); box.id = 'gdlg'; box.style.marginTop = '16px'; el.appendChild(box);
  const draw = async () => {
    const all = await db.rpc('group_delegates_list', { p_group: g.id }), live = all.filter(d => !d.state || d.state === 'tier'), old = all.filter(d => !live.includes(d));
    box.innerHTML = `<div class="row" style="justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap"><h3 style="margin:0">${esc(tr('تفويض بالاطلاع'))}</h3><button type="button" class="btn sm pri" id="gdn">+ ${esc(tr('تفويض جديد'))}</button></div>
      <p class="muted small">${esc(tr('من تختاره يفتح المنشأة الفرعية من قائمة المنشآت ويرى ما تحدده دون أن يغيّر شيئا، ولا يُحسب من مستخدميها. كل يوم يفتحها فيه يُسجَّل هنا، ويراه مالك المنشأة ومديرها.'))}</p>
      ${tbl([...vwCols(true), { t: '', h: d => `<button type="button" class="btn sm" data-gde="${d.id}">${esc(tr('إنهاء'))}</button>` }], live, { empty: 'لا يوجد تفويض', search: false, cards: true })}
      ${old.length ? `<details><summary class="small">${esc(tr('التفويضات المنتهية'))} (<span class="num">${old.length}</span>)</summary>${tbl(vwCols(true), old, { search: false, cards: true })}</details>` : ''}`;
    vwWire(box, all);
    $('#gdn', box).onclick = () => busy($('#gdn', box), () => vwNew(g, draw));
    $$('[data-gde]', box).forEach(b => b.onclick = () => { const d = live.find(x => x.id === b.dataset.gde);
      modal(tr('إنهاء التفويض'), `<p><b data-nt>${esc(d.name)}</b> · <span data-nt>${esc(d.company)}</span></p><p class="muted small">${esc(tr('ينتهي اطلاعه في اللحظة نفسها، ويبقى السجل.'))}</p>`, { ok: 'إنهاء', onOk: async () => { await db.rpc('group_delegate_end', { p_id: d.id }); toast(tr('انتهى التفويض')); await draw(); } }); });
  };
  await draw().catch(() => box.remove());
}
async function vwNew(g, done) {
  const ppl = await db.rpc('group_delegate_people', { p_group: g.id });
  if (!ppl.length) return modal(tr('تفويض بالاطلاع'), `<p>${esc(tr('لا يوجد مستخدم آخر في منشآت المجموعة. أضف الشخص مستخدما في إحداها أولا، ثم فوّضه هنا.'))}</p>`);
  const d = modal(tr('تفويض بالاطلاع'), `<div class="fg">
      ${field('الشخص', `<select name="u" required><option value="">${esc(tr('اختر'))}</option>${ppl.map(p => opt(p.user_id, uN(p.name) + (p.job ? ' · ' + uN(p.job) : '') + ' · ' + p.in_names, '')).join('')}</select>`, 'wide')}
      <fieldset class="wide" style="border:0;padding:0;margin:0"><legend class="small"><b>${esc(tr('المنشآت التي يطلع عليها'))}</b></legend><div id="vwco" class="vwscope"><p class="muted small">${esc(tr('اختر الشخص أولا'))}</p></div></fieldset>
      <fieldset class="wide" style="border:0;padding:0;margin:0"><legend class="small"><b>${esc(tr('ما يطلع عليه'))}</b></legend><div class="vwscope">${Object.entries(VW_SCOPE).map(([k, [t, x]]) => `<label><input type="checkbox" data-vws="${k}"><span><b>${esc(tr(t))}</b><br><span class="small muted">${esc(tr(x))}</span></span></label>`).join('')}</div></fieldset>
      ${field('ينتهي في (اختياري)', inp('until', '', `type="date" min="${today()}"`))}${field('السبب', inp('why', '', 'required minlength="3" maxlength="300"'), 'wide')}</div>
    <p class="note small" id="vwhr" hidden>${esc(tr('سيرى رواتب موظفي المنشأة وبياناتهم الشخصية. فوّض من يحتاجها لعمله فقط.'))}</p>
    <p class="muted small">${esc(tr('تبقى مغلقة عنه: الجزاءات والتحقيقات والتظلمات والبلاغات، والإصابات والإجازات المرضية ومرفقات طلبات الموظفين، والقضايا ومجلس الإدارة والمحادثات، والمستخدمون والصلاحيات وإعدادات المنشأة.'))}</p>`,
  { ok: 'تفويض', wide: true, onOk: async f => {
    const cos = $$('[data-vwc]:checked', d).map(x => x.dataset.vwc), sc = $$('[data-vws]:checked', d).map(x => x.dataset.vws);
    if (!f.u) throw new Error('اختر الشخص'); if (!cos.length) throw new Error('اختر منشأة واحدة على الأقل'); if (!sc.length) throw new Error('اختر ما يطلع عليه');
    if ((f.why || '').trim().length < 3) throw new Error('اكتب سبب التفويض (3 أحرف على الأقل)');
    await db.rpc('group_delegate_add', { p_group: g.id, p_user: f.u, p_companies: cos, p_scopes: sc, p_until: blank(f.until), p_reason: f.why.trim() }); toast(tr('تم التفويض')); await done(); } });
  $('[name=u]', d).onchange = e => { const p = ppl.find(x => x.user_id === e.target.value), cs = p ? g.companies.filter(c => !p.in.includes(c.id)) : [];
    $('#vwco', d).innerHTML = !p ? `<p class="muted small">${esc(tr('اختر الشخص أولا'))}</p>` : cs.length ? cs.map(c => `<label><input type="checkbox" data-vwc="${c.id}"${cs.length === 1 ? ' checked' : ''}><span data-nt>${esc(c.name)}</span></label>`).join('')
      : `<p class="muted small">${esc(tr('هو مستخدم في كل منشآت المجموعة: صلاحيته فيها من صفحة المستخدمين.'))}</p>`; };
  $$('[data-vws]', d).forEach(x => x.onchange = () => {   // everything covers the rest
    if (x.checked) $$('[data-vws]', d).forEach(y => { if (y !== x && (x.dataset.vws === 'all' || y.dataset.vws === 'all')) y.checked = false; });
    $('#vwhr', d).hidden = !$$('[data-vws]:checked', d).some(y => ['all', 'hr', 'finance'].includes(y.dataset.vws)); });
}
// the subsidiary's own owner and admins (settings)
async function viewersCard(el) {
  const rows = await db.rpc('company_viewers', { p_company: S.cid }); if (!rows.length) return el.remove();
  el.hidden = false;
  el.innerHTML = `<h2>${esc(tr('من يطلع على هذه المنشأة'))}</h2><p class="muted small">${esc(tr('أشخاص فوّضهم مالك المجموعة بالاطلاع دون تعديل، وليسوا من مستخدميها.'))}</p>${tbl(vwCols(false), rows, { search: false, cards: true })}`;
  vwWire(el, rows);
}
/* ---------- the delegate's screens ---------- */
// what adds, saves or decides is hidden: the main and the red buttons, those that begin with «+» or with a word of change; what prints, exports or searches stays
const VW_READ = ['طباعة', 'تصدير', 'تنزيل', 'عرض', 'بحث', 'احسب'], VW_WRITE = ['إضافة', 'حفظ', 'اعتماد', 'تعديل', 'حذف', 'استيراد', 'ترحيل', 'إرسال', 'إنشاء', 'تسجيل', 'إصدار', 'إقفال', 'رفض'];
function viewTidy(root) {
  if (!S.view || !root) return;
  const word = (t, l) => l.some(k => t.startsWith(tr(k)));
  $$('button,a.btn', root).forEach(b => { const t = (b.textContent || '').trim(), main = b.matches('.pri,.danger');
    if (/^[+＋]|جديد|\bnew\b/i.test(t) || word(t, VW_WRITE)) b.dataset.vwx = 1; else if (main && (viewReads(t) || word(t, VW_READ))) b.dataset.vwr = 1; });
}
// started once by core.js viewBar
function viewKeep() {
  if (viewKeep.on) return; viewKeep.on = true;
  let q = 0; new MutationObserver(() => { if (S.view && !q) { q = 1; requestAnimationFrame(() => { q = 0; viewTidy($('#page')); }); } }).observe(document.documentElement, { childList: true, subtree: true });
  // the look lasts until the day ends (Riyadh): a page left open notes the visit of the new day
  const again = () => { if (S.view && S.view.day !== today() && S.session && navigator.onLine !== false && document.visibilityState === 'visible') { const v = S.view; v.day = today(); db.rpc('group_view_open', { p_company: S.cid }).then(() => route()).catch(e => { if (e.status === 403) { toast(e.message); boot(); } else v.day = null; }); } };
  setInterval(again, 60000); document.addEventListener('visibilitychange', again);
}
