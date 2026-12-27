'use strict';
/* ===== 0387 «المواعيد النظامية القادمة» : the statutory HR dates ahead, measured on this company =====
   A section of #/compliance (?t=dates), an entry in #/calendar and a line in the bell from 90 days before. Every figure comes from the database
   (statutory_dates), where each has its official source; no date or percentage is written here. Waad reminds, the company acts on the official platforms. */
const SD_W = r => [90, 30, 7].filter(n => r.days <= n).pop();   // the reminder a day belongs to
const sdName = r => r.kind === 'loc' ? tr('توطين') + ' ' + (LANG === 'en' ? r.name_en : r.name) : r.kind === 'nit' ? tr('أجر احتساب السعودي في نطاقات يرتفع') : LANG === 'en' ? r.title_en : r.title;
const sdLeft = r => r.days < 0 ? tr('مضى الموعد') : r.days === 0 ? tr('اليوم') : tr('الأيام الباقية') + ' ' + r.days;
async function sdRows(people) { const x = await db.rpc('statutory_dates', { p_company: S.cid, p_people: !!people }); return Object.assign(x, { mine: x.rows.filter(r => r.mine), rest: x.rows.filter(r => !r.mine) }); }

async function sdNotifs(add, safe) {
  if (!isHR() || !modOn('hr')) return;
  const x = await safe(sdRows(false)); if (!x) return;
  x.mine.filter(r => r.days <= 90 && r.days >= -60).forEach(r => add(sdName(r) + ' · ' + r.on + (r.kind === 'loc' ? r.need ? ' · ' + tr('ينقصك') + ' ' + r.need : '' : r.total != null ? ' · ' + tr('العدد') + ' ' + r.total : ''), '#/compliance?t=dates', { hot: SD_W(r) <= 30 ? 1 : 0 }));
}
// what concerns the company in a month of the calendar
async function sdMonth(ms, me) {
  if (!isHR() || !modOn('hr')) return [];
  const x = await sdRows(false).catch(() => null); return x ? x.mine.filter(r => r.on >= ms && r.on <= me).map(r => ({ d: r.on, t: sdName(r) })) : [];
}

const sdSrc = r => (r.sources || [{ ar: 'القرار الوزاري ' + r.decision, en: 'Ministerial decision ' + r.decision, url: r.url }]).map(s => `<a href="${esc(s.url)}" target="_blank" rel="noopener">${esc(LANG === 'en' ? s.en : s.ar)}</a>`).join(' · ');
// [label, value] pairs: today against what is required
function sdFacts(r) {
  const P = v => v == null ? '—' : r2(v) + '%';
  if (r.kind === 'loc') return [['العاملون في المهنة', r.total], ['السعوديون المحتسبون', r.counted], ['نسبتك اليوم', P(r.now_pct)], ['النسبة المطلوبة', P(r.pct)], ['ينقصك من السعوديين', r.need, r.need > 0]];
  if (r.kind === 'nit') return r.hidden ? [] : [['سعوديون بأجر أقل من الحد', r.total, r.total > 0], ['يقل احتسابهم', r.less, r.less > 0], ['نسبتك اليوم', P(r.now_pct)], ['نسبتك بعد الموعد إن بقيت الأجور', P(r.then_pct), r.then_pct < r.now_pct]];
  if (r.kind === 'gosi') return [['المشمولون بالنظام الجديد', r.total]].concat(r.hidden ? [] : [['زيادة على المنشأة شهريا', money(r.er), r.er > 0], ['ينقص من صافي رواتبهم شهريا', money(r.emp)]]);
  return [['انتهت رخصتهم منذ أكثر من سنة', r.expired, r.expired > 0], ['بلا رخصة مسجلة', r.none, r.none > 0]];
}
const sdText = r => r.kind === 'loc' ? tr('يسري على من عنده في هذه المهن') + ' ' + r.min + ' ' + tr('فأكثر') + '.'
  : r.kind === 'nit' ? `${tr('الاحتساب الكامل من')} ${money(r.full)}، ${tr('والنصف من')} ${money(r.half)}. ${r.hidden ? tr('الأعداد لمن يحق له الاطلاع على الرواتب.') : ''}`
  : (LANG === 'en' ? r.text_en : r.text) + (r.unsure ? ' ' + tr('منهم من لم يُحدد نظامه في ملفه، وعددهم') + ' ' + r.unsure + '.' : '');
const SD_GO = { loc: ['#/profwage', 'أجور المهن ونسبها'], nit: ['#/nitaqat', 'نطاقات والتوطين'], gosi: ['#/employees', 'الموظفون'], permit: ['#/docs', 'الوثائق'] };
const sdCols = r => [{ t: 'الموظف', h: p => `<a href="#/employees/${esc(p.id)}">${esc(uN(p.name))}</a> <span class="muted small num">${esc(p.no || '')}</span>` }].concat(
  r.kind === 'permit' ? [{ t: 'انتهاء الرخصة', h: p => p.exp ? fdate(p.exp) : `<span class="badge bad">${esc(tr('لا رخصة مسجلة'))}</span>` }, { t: 'تاريخ المباشرة', h: p => fdate(p.hired) }]
  : r.kind === 'nit' ? [{ t: 'الأجر', r: 1, h: p => money(p.wage) }, { t: 'يحتسب اليوم', r: 1, h: p => String(+p.w0) }, { t: 'بعد الموعد', r: 1, h: p => String(+p.w1) }, { t: 'للاحتساب كاملا', r: 1, h: p => money(p.gap) }]
  : [{ t: 'زيادة على المنشأة', r: 1, h: p => money(p.er) }, { t: 'ينقص من الصافي', r: 1, h: p => money(p.emp) }]);
const SD_MAX = 1000;   // the server sends the first thousand of a list

function sdCard(box, q, x) {
  const row = (r, i) => `<div class="sdr" data-sd="${i}" style="border-top:1px solid var(--line3);padding:12px 0"><div class="row" style="justify-content:space-between;gap:8px;flex-wrap:wrap"><b>${esc(sdName(r))}</b>
      <span><b class="num" style="white-space:nowrap">${fdate(r.on)}</b> <span class="badge ${r.days <= 7 ? 'bad' : r.days <= 90 ? 'wait' : 'info'}">${esc(sdLeft(r))}</span></span></div>
    <p class="small" style="margin:4px 0">${r.kind === 'nit' ? sdText(r) : esc(sdText(r))}</p>
    <div class="row small" style="gap:6px 18px;flex-wrap:wrap">${sdFacts(r).map(([t, v, b]) => `<span>${esc(tr(t))}: <b class="num ${b ? 'bad' : ''}">${typeof v === 'number' ? v.toLocaleString('en') : v}</b></span>`).join('')}</div>
    ${(r.people || []).length ? `<details style="margin-top:6px"><summary>${esc(tr('عرض الأسماء'))} (<span class="num">${r.people.length}</span>)</summary><input type="search" data-sdp="${i}" placeholder="${esc(tr('ابحث بالاسم أو الرقم الوظيفي'))}" aria-label="${esc(tr('ابحث بالاسم أو الرقم الوظيفي'))}" autocomplete="off" style="margin:8px 0;max-width:320px">${r.total > SD_MAX ? `<p class="muted small">${esc(tr('تظهر أول 1000 اسم.'))}</p>` : ''}<div data-sdl="${i}"></div></details>` : ''}
    <div class="small muted" style="margin-top:6px">${esc(tr('المصدر'))}: ${sdSrc(r)} · <a href="${SD_GO[r.kind][0]}">${esc(tr(SD_GO[r.kind][1]))}</a></div></div>`;
  const rest = x.rest.map((r, i) => `<li data-sd="r${i}" style="margin:4px 0"><b class="num">${fdate(r.on)}</b> ${esc(sdName(r))}${r.kind === 'loc' ? ` <b class="num">${r2(r.pct)}%</b> <span class="muted small">${esc(tr('العاملون عندك في هذه المهن'))}: <span class="num">${r.total}</span>، ${esc(tr('والحد'))} <span class="num">${r.min}</span></span>` : ''} <span class="small">${sdSrc(r)}</span></li>`).join('');
  box.innerHTML = `<div class="row" style="justify-content:space-between;gap:8px;flex-wrap:wrap"><h2 style="margin:0">${esc(tr('مواعيد نظامية قادمة'))}</h2><button type="button" class="btn sm" id="sdprint">${esc(tr('طباعة في صفحة'))}</button></div>
    <p class="muted small">${esc(tr('مواعيد القرارات الرسمية خلال سنة، محسوبة على موظفيك اليوم. وعد يحسب ويذكّرك، والإجراء تتمه أنت في المنصة الرسمية.'))}${x.whole ? '' : ' ' + esc(tr('الأعداد لفروعك فقط، والنسب النظامية تحسب على المنشأة كلها.'))}</p>
    ${x.rows.length ? `<input type="search" id="sdq" placeholder="${esc(tr('ابحث في المواعيد'))}" aria-label="${esc(tr('ابحث في المواعيد'))}" autocomplete="off" style="max-width:320px;margin-bottom:8px">` : ''}
    ${x.mine.map(row).join('') || `<p>${esc(tr('لا موعد قريبا يخص منشأتك حسب بيانات موظفيك.'))}</p>`}
    ${rest ? `<details id="sdrest" style="border-top:1px solid var(--line3);padding-top:10px"><summary>${esc(tr('مواعيد لا تخص منشأتك اليوم'))} (<span class="num">${x.rest.length}</span>)</summary><ul style="padding-inline-start:18px">${rest}</ul></details>` : ''}`;
  const draw = (i, s) => { const r = x.mine[i], k = arKey(s || ''); $(`[data-sdl="${i}"]`, box).innerHTML = tbl(sdCols(r), r.people.filter(p => !k || arKey(p.name + ' ' + (p.no || '')).includes(k)), { search: false, empty: 'لا نتيجة' }); };
  $$('details', box).forEach(d => { const i = d.querySelector('[data-sdp]'); if (i) d.addEventListener('toggle', () => { if (d.open && !d.dataset.on) { d.dataset.on = 1; draw(i.dataset.sdp); } }); });
  $$('[data-sdp]', box).forEach(i => i.oninput = () => draw(i.dataset.sdp, i.value));
  const f = $('#sdq', box); if (f) f.oninput = () => { const k = arKey(f.value), rs = $('#sdrest', box); let n = 0; $$('[data-sd]', box).forEach(e => { const on = !k || arKey(e.dataset.sd[0] === 'r' ? e.textContent : sdName(x.mine[+e.dataset.sd]) + ' ' + e.textContent).includes(k); e.hidden = !on; if (on && e.dataset.sd[0] === 'r') n++; }); if (rs) rs.open = !!k && n > 0; };
  // one page: numbers only, no names
  $('#sdprint', box).onclick = () => { const d = document.createElement('div');
    d.innerHTML = tbl([{ t: 'الموعد', h: r => `<b class="num" style="white-space:nowrap">${esc(r.on)}</b>` }, { t: 'الموضوع', h: r => esc(sdName(r)) }, { t: 'منشأتك اليوم', h: r => sdFacts(r).map(([t, v]) => esc(tr(t)) + ': <b class="num">' + v + '</b>').join('، ') || '—' },
      { t: 'المصدر', h: r => sdSrc(r) }], x.mine, { page: false, search: false, empty: 'لا موعد قريبا يخص منشأتك حسب بيانات موظفيك.' })
      + (x.rest.length ? `<p class="small" style="margin-top:4mm"><b>${esc(tr('مواعيد لا تخص منشأتك اليوم'))}</b>: ${x.rest.map(r => `<span class="num">${esc(r.on)}</span> ${esc(sdName(r))}`).join('، ')}</p>` : '') + `<p class="small">${esc(tr('المرجع هو نص القرار في مصدره الرسمي، والتصنيف والاحتساب النهائي في المنصات الرسمية.'))}</p>`;
    printBlock(d, tr('مواعيد نظامية قادمة')); };
  if (q && q.get('t') === 'dates') box.scrollIntoView({ block: 'start' });
}
