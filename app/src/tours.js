'use strict';
/* Guided tours (Z1, renewal-and-fit review 2026-12-19, instead of the per-feature videos the owner postponed): one short tour per main
   area, step by step on the real screen, Arabic and English (and the workers' languages through tr). No outside library.
   A new screen offers its tour once («جولة سريعة» in its title bar); every tour restarts from the help window and the help centre.
   Each text is one sentence with no inner punctuation, so it translates as one piece. A step whose element is not on the screen
   (a narrow phone, a button this person does not have) is shown in the middle of the screen instead. */
const TOURS = {
  '#/home': { t: 'جولة في وعد', s: [
    ['#nav, #mb', 'القائمة فيها صفحات منشأتك مرتبة حسب الإدارات وتظهر لك الأهم لنشاطك أولا'],
    ['#navmode', 'من هنا تعرض كل الصفحات أو تعود إلى القائمة المختصرة'],
    ['#gsb', 'البحث يفتح أي صفحة أو سجل بسرعة'],
    ['#hb', 'رشيد مساعد وعد يشرح الصفحة التي أنت فيها ويجيب عن أسئلتك'],
    ['#um', 'من قائمة حسابك ترى التنبيهات وتغيّر اللغة وتفعّل التحقق بخطوتين']] },
  '#/employees': { t: 'جولة في الموظفين', s: [
    ['.head h1', 'هنا سجلات الموظفين ورواتبهم ومستنداتهم'],
    ['.head .btn.pri', 'أضف موظفا جديدا أو انقل موظفيك من ملف إكسل'],
    ['.tw, table', 'اضغط اسم الموظف لفتح ملفه الكامل وإنشاء دخول له']] },
  '#/payroll': { t: 'جولة في مسير الرواتب', s: [
    ['.head h1', 'مسير الرواتب يحسب الرواتب والتأمينات والخصومات كل شهر'],
    ['.head .btn.pri, .head .btn', 'جهّز مسير الشهر ثم راجع البنود قبل الاعتماد'],
    ['.tw, table', 'بعد الاعتماد يُرحّل القيد ويخرج ملف حماية الأجور وملف البنك']] },
  '#/att': { t: 'جولة في الحضور', s: [
    ['.head h1', 'الحضور والانصراف لكل موظف يوما بيوم'],
    ['.ctabs, .tabs', 'بدّل بين الحضور والورديات وتقويم الإجازات من هنا'],
    ['.tw, table', 'صحّح يوم الموظف أو اعتمد ساعاته الإضافية من سجله']] },
  '#/requests': { t: 'جولة في طلباتي', s: [
    ['.head h1', 'هنا طلباتك من إجازات وسلف وخطابات'],
    ['.head .btn.pri, .head .btn', 'اضغط طلب جديد واختر نوعه'],
    ['.tw, table, .card', 'تتابع حالة كل طلب حتى يُعتمد']] },
  '#/approvals': { t: 'جولة في الاعتمادات', s: [
    ['.head h1', 'هنا الطلبات التي تنتظر قرارك'],
    ['.tw, table, .card', 'افتح الطلب واعتمده أو ارفضه مع ذكر السبب']] },
  '#/sales': { t: 'جولة في المبيعات', s: [
    ['.head h1', 'فواتير المبيعات الضريبية والمبسطة'],
    ['.head .btn.pri', 'أنشئ فاتورة جديدة وتُرحّل في الحسابات تلقائيا'],
    ['.tw, table', 'من الفاتورة تطبعها أو ترسلها أو تصدر إشعارا دائنا']] },
  '#/purchases': { t: 'جولة في المشتريات', s: [
    ['.head h1', 'فواتير المشتريات من الموردين'],
    ['.head .btn.pri', 'سجّل فاتورة المورد وتُحسب الضريبة والمخزون تلقائيا'],
    ['.tw, table', 'تابع المستحق لكل مورد وسدّده من سندات الصرف']] },
  '#/items': { t: 'جولة في الأصناف', s: [
    ['.head h1', 'الأصناف والخدمات وأسعارها'],
    ['.head .btn.pri', 'أضف صنفا أو استورد قائمة أصنافك'],
    ['.tw, table', 'الكمية والتكلفة تتحدث مع كل بيع وشراء']] },
  '#/journal': { t: 'جولة في القيود', s: [
    ['.head h1', 'القيود اليومية لكل الحركات المالية'],
    ['.head .btn.pri', 'أغلب القيود تُرحّل تلقائيا وأضف قيدا يدويا عند الحاجة فقط'],
    ['.tw, table', 'افتح القيد لترى مصدره أو تعكسه']] },
  '#/reports': { t: 'جولة في التقارير', s: [
    ['.head h1', 'التقارير المالية من ميزان المراجعة إلى قائمة الدخل'],
    ['.tabs, .ctabs, .card', 'اختر التقرير والفترة ثم صدّره إلى إكسل أو بي دي إف']] },
  '#/projects': { t: 'جولة في المشاريع', s: [
    ['.head h1', 'المشاريع وتكاليفها وإيراداتها'],
    ['.head .btn.pri', 'أنشئ مشروعا وحدد ميزانيته ومديره'],
    ['.tw, table', 'افتح المشروع لتتابع المهام والساعات والمستخلصات']] },
  '#/tickets': { t: 'جولة في خدمة العملاء', s: [
    ['.head h1', 'تذاكر خدمة العملاء من كل القنوات'],
    ['.head .btn.pri', 'افتح تذكرة جديدة لعميل'],
    ['.tw, table', 'كل تذكرة لها موعد رد متفق عليه يظهر قربه في القائمة']] },
  '#/legal': { t: 'جولة في الشؤون القانونية', s: [
    ['.head h1', 'الشؤون القانونية من قضايا وعقود ووكالات'],
    ['.tabs, .ctabs', 'كل تبويب سجل مستقل مع تنبيهات المواعيد']] },
  '#/settings': { t: 'جولة في الإعدادات', s: [
    ['.head h1', 'إعدادات المنشأة وبياناتها الرسمية'],
    ['.card', 'أكمل السجل التجاري والعنوان الوطني والشعار لتظهر في الفواتير والخطابات'],
    ['#fitc', 'من هنا تخصص القائمة لنشاطك وتنشئ نسخة تدريبية']] }
};
let TOUR = null, TOUR_NEXT = null;
const tourSeen = () => LS.get('waad.tours') || {};
// the tours this person can take: its screen is in his menu (the plan, departments and permissions already decided)
function toursMine() {
  const ok = new Set(typeof fitAllowed === 'function' ? fitAllowed().map(i => i.h) : []);
  return Object.keys(TOURS).filter(k => k === '#/home' || ok.has(k));
}
const tourVis = el => { if (!el) return false; const r = el.getBoundingClientRect(); return r.width > 0 && r.height > 0 && getComputedStyle(el).visibility !== 'hidden' && !el.closest('[hidden]'); };
function tourEl(sel) { for (const s of sel.split(',')) { const el = [...document.querySelectorAll(s.trim())].find(tourVis); if (el) return el; } return null; }
function tourEnd() {
  if (!TOUR) return; const k = TOUR.key, back = TOUR.back;
  ['#tourhl', '#tourpop'].forEach(s => { const x = $(s); if (x) x.remove(); });
  window.removeEventListener('resize', tourPlace); window.removeEventListener('scroll', tourPlace, true); document.removeEventListener('keydown', tourKey, true);
  TOUR = null; LS.set('waad.tours', Object.assign(tourSeen(), { [k]: 1 }));
  if (back && back.isConnected) back.focus();
}
function tourKey(ev) { if (!TOUR) return; if (ev.key === 'Escape') { ev.preventDefault(); tourEnd(); } }
function tourPlace() {
  if (!TOUR) return; const hl = $('#tourhl'), pop = $('#tourpop'), el = TOUR.el; if (!hl || !pop) return;
  const narrow = innerWidth < 760;
  if (el && tourVis(el)) { const r = el.getBoundingClientRect(), p = 6;
    Object.assign(hl.style, { display: 'block', top: (r.top - p) + 'px', left: (r.left - p) + 'px', width: (r.width + 2 * p) + 'px', height: (r.height + 2 * p) + 'px' });
    if (narrow) Object.assign(pop.style, { top: 'auto', bottom: '12px', left: '12px', right: '12px', transform: 'none' });
    else { const below = r.bottom + 12 + pop.offsetHeight < innerHeight, w = pop.offsetWidth;
      const left = Math.min(Math.max(12, (document.dir === 'rtl' ? r.right - w : r.left)), innerWidth - w - 12);
      Object.assign(pop.style, { top: (below ? r.bottom + 12 : Math.max(12, r.top - pop.offsetHeight - 12)) + 'px', bottom: 'auto', left: left + 'px', right: 'auto', transform: 'none' }); }
  } else { hl.style.display = 'none';
    Object.assign(pop.style, narrow ? { top: 'auto', bottom: '12px', left: '12px', right: '12px', transform: 'none' } : { top: '50%', bottom: 'auto', left: '50%', right: 'auto', transform: 'translate(-50%,-50%)' }); }
}
function tourShow(i) {
  const t = TOURS[TOUR.key], n = t.s.length; TOUR.i = i; const [sel, txt] = t.s[i];
  TOUR.el = tourEl(sel); if (TOUR.el && TOUR.el.scrollIntoView) TOUR.el.scrollIntoView({ block: 'nearest' });
  const pop = $('#tourpop');
  pop.innerHTML = `<div class="small muted"><span class="num">${i + 1}</span> / <span class="num">${n}</span> · ${esc(tr(t.t))}</div>
    <p id="tourtx" style="margin:8px 0 12px">${esc(tr(txt))}</p>
    <div class="row" style="gap:8px;justify-content:space-between;flex-wrap:wrap"><button type="button" class="btn sm" id="tourx">${esc(tr('إنهاء الجولة'))}</button>
      <span class="row" style="gap:8px">${i ? `<button type="button" class="btn sm" id="tourp">${esc(tr('السابق'))}</button>` : ''}
      <button type="button" class="btn sm pri" id="tourn">${esc(tr(i + 1 < n ? 'التالي' : 'تم'))}</button></span></div>`;
  $('#tourx', pop).onclick = tourEnd;
  if ($('#tourp', pop)) $('#tourp', pop).onclick = () => tourShow(i - 1);
  $('#tourn', pop).onclick = () => i + 1 < n ? tourShow(i + 1) : tourEnd();
  tourPlace(); $('#tourn', pop).focus();
}
function tourStart(key) {
  if (!TOURS[key]) return; tourEnd();
  TOUR = { key, i: 0, el: null, back: document.activeElement };
  document.body.insertAdjacentHTML('beforeend', `<div id="tourhl" class="tourhl" aria-hidden="true"></div>
    <div id="tourpop" class="tourpop card" role="dialog" aria-modal="false" aria-live="polite" aria-labelledby="tourtx"></div>`);
  window.addEventListener('resize', tourPlace); window.addEventListener('scroll', tourPlace, true); document.addEventListener('keydown', tourKey, true);
  tourShow(0);
}
// after each screen draws (route in core.js): a tour asked for from the help, else the offer once per screen
function tourChip(key, page) {
  if (TOUR) tourEnd();
  if (TOUR_NEXT === key) { TOUR_NEXT = null; setTimeout(() => tourStart(key), 300); return; }
  if (key !== '#/home' || !TOURS[key] || tourSeen()[key] || DEMO || !page || $('.tourchip', page)) return;
  const h = $('.head', page); if (!h) return;
  h.insertAdjacentHTML('beforeend', `<span class="tourchip row" style="gap:4px"><button type="button" class="btn sm" data-tour="${esc(key)}">${esc(tr('جولة سريعة'))}</button>
    <button type="button" class="btn sm" data-tourx aria-label="${esc(tr('إخفاء'))}">×</button></span>`);
  $('[data-tour]', h).onclick = () => tourStart(key);
  $('[data-tourx]', h).onclick = () => { LS.set('waad.tours', Object.assign(tourSeen(), { [key]: 1 })); $('.tourchip', h).remove(); };
}
// from the help window and the help centre: open the screen, then its tour
function tourGo(key) { const cur = (location.hash || '#/home').split('?')[0]; if (cur === key) return tourStart(key); TOUR_NEXT = key; location.hash = key; }
function tourLink() { const k = (location.hash || '#/home').split('?')[0]; return TOURS[k] ? ` · <a href="#" data-tourgo="${esc(k)}">${esc(tr('ابدأ جولة هذه الصفحة'))}</a>` : ''; }
function toursList() {
  const ks = toursMine();
  return `<p class="muted small">${esc(tr('جولة قصيرة خطوة بخطوة على الشاشة نفسها لكل قسم رئيسي'))}</p><div class="row" style="gap:8px;flex-wrap:wrap">${ks.map(k =>
    `<button type="button" class="btn sm" data-tourgo="${esc(k)}">${esc(tr(TOURS[k].t))}</button>`).join('')}</div>`;
}
function bindTours(root) { $$('[data-tourgo]', root).forEach(a => a.onclick = ev => { ev.preventDefault(); const d = $('#dlg'); if (d && d.open) d.close(); tourGo(a.dataset.tourgo); }); }
