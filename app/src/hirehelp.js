'use strict';
/* ===== 0396 «مساعد التوظيف» #/hirehelp?o=<opening>&do=sort|meet (loaded on first visit, build.py LAZY_VIEWS)
   1. sorts the applicants: reads the CVs not read yet on the device (cvats.js / cvmatch.js), then three groups by the opening's own
      requirements (dopure.js group). Name, age, gender, nationality, marital status and photo never count; nobody is refused and nothing is
      sent: HR ticks people and moves them.
   2. arranges the interviews: the free times of all the interviewers (interview_busy, dopure.js slots), a list HR edits, one approval
      (interview_plan), then a ready message for each candidate that HR sends himself. ===== */
const HHP = { op: null, sel: new Set(), err: new Map(), plan: null, done: null, ppl: new Set(), form: null, stop: false };
const HHP_G = [['fit', 'مناسب للمقابلة', 'ok', 'كل المتطلبات مذكورة في السيرة'], ['look', 'يحتاج نظرة', 'wait', 'ينقصه متطلب واحد، أو سيرته غير مرفقة أو لم تُقرأ'], ['not', 'لا يغطي المتطلبات', '', 'ينقصه متطلبان أو أكثر، والقرار لك بعد قراءة السيرة'], ['todo', 'لم تُقرأ سيرته بعد', '', 'اضغط «افرز المتقدمين»']];
const HHP_OFF = { holiday: 'عطلة رسمية', leave: 'أحد المقابِلين في إجازة', trip: 'أحد المقابِلين في رحلة عمل', rest: 'راحة أسبوعية لأحد المقابِلين', busy: 'لا وقت مشترك يكفي', interview: 'أحد المقابِلين لديه مقابلة أخرى', meeting: 'أحد المقابِلين لديه اجتماع', room: 'القاعة محجوزة', shift: 'خارج دوام أحد المقابِلين', range: 'خارج المدة المختارة ولم يُفحص' };
const HHP_DAY = ['الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت'], HHP_PAGE = 50;
const hhpDay = d => tr(HHP_DAY[new Date(d + 'T00:00:00Z').getUTCDay()]) + ' ' + d, hhpMin = s => { const m = /^(\d\d):(\d\d)/.exec(s || ''); return m ? +m[1] * 60 + +m[2] : null; };
const hhpName = c => (LANG === 'en' && c.full_name_en ? uT(c.full_name_en) : uT(c.full_name)), hhpIso = (d, m) => new Date(Date.parse(d + 'T00:00:00+03:00') + m * 6e4).toISOString();
const hhpReq = x => x.k === 'must' ? `<span data-nt>${esc(x.t)}</span>` : x.k === 'years' ? `${esc(tr('سنوات الخبرة'))} <span class="num">${x.has}</span> (${esc(tr('المطلوب'))} <span class="num">${x.need}</span>)` : x.k === 'edu' ? `${esc(tr('المؤهل'))}: ${esc(tr(CV_EDU[x.need] || ''))}` : esc(x.k === 'lang' ? tr(CV_LANG[x.t] || x.t) : cvSkill(x.t));

VIEWS['#/hirehelp'] = async (page, arg, q) => {
  if (!(isHR() || hrCan('hr_recruit'))) { page.innerHTML = `<div class="note">${esc(tr('هذه الصفحة للموارد البشرية.'))}</div>`; return; }
  const id = (q && q.get('o')) || arg, go = (q && q.get('do')) || '';
  if (!id) {
    const ops = await db.get('job_openings', { company_id: 'eq.' + S.cid, status: 'eq.open', select: 'id,title,created_at', order: 'created_at.desc' });
    page.innerHTML = `<div class="head"><div><a href="#/recruit" class="small back">${esc(tr('التوظيف'))}</a><h1>${esc(tr('مساعد التوظيف'))}</h1><div class="muted">${esc(tr('اختر الوظيفة ليفرز المساعد المتقدمين عليها ويرتب مقابلاتهم'))}</div></div></div>${tbl([{ t: 'الوظيفة', h: o => esc(uT(o.title)) }, { t: 'تاريخ الفتح', h: o => fdate(o.created_at) }], ops, { onRow: true, empty: 'لا توجد وظائف مفتوحة' })}`;
    bindRows(page, ops, o => { location.hash = '#/hirehelp?o=' + o.id; }); return;
  }
  const x = await db.rpc('hire_sheet', { p_opening: id }), o = x.opening, rows = x.rows;
  if (HHP.op !== id) Object.assign(HHP, { op: id, sel: new Set(), err: new Map(), plan: null, done: null, ppl: new Set(), form: null, stop: false });
  const alive = new Set(rows.map(r => r.id)); [...HHP.sel].forEach(i => { if (!alive.has(i)) HHP.sel.delete(i); });
  const meet = go === 'meet', base = '#/hirehelp?o=' + id;
  page.innerHTML = `<div class="head"><div><a href="#/recruit/${esc(id)}" class="small back">${esc(uT(o.title))}</a><h1>${esc(tr('مساعد التوظيف'))}</h1><div class="muted">${esc(tr('يجهز العمل ويبين السبب، والقرار لك. لا يرفض أحدا ولا يرسل شيئا.'))}</div></div></div>
    <div class="tabs" style="flex-wrap:wrap"><a class="tab${meet ? '' : ' on'}" href="${base}">${esc(tr('فرز المتقدمين'))}</a><a class="tab${meet ? ' on' : ''}" href="${base}&do=meet">${esc(tr('ترتيب المقابلات'))}</a></div><div id="hhpb"></div>`;
  return meet ? hhpMeet($('#hhpb', page), o, rows) : hhpSort($('#hhpb', page), o, rows, go === 'sort');
};

/* ---------- sorting ---------- */
const hhpPut = (rows, o) => rows.map(r => ({ r, g: DOP.group(Object.assign({}, r, { err: HHP.err.get(r.id) }), o.cv_reqs || {}) }));
function hhpSort(box, o, rows, auto) {
  if (!rows.length) { box.innerHTML = `<div class="empty">${esc(tr('لا يوجد متقدمون على هذه الوظيفة بعد'))}</div>`; return; }
  const ready = DOP.mustOf(o.cv_reqs) > 0, lim = { fit: HHP_PAGE, look: HHP_PAGE, not: HHP_PAGE, todo: HHP_PAGE }; let word = '';
  box.innerHTML = `<div class="card"><div class="row" style="gap:8px;flex-wrap:wrap">${ready ? `<button type="button" class="btn pri" id="hhprun">${esc(tr('افرز المتقدمين'))}</button>` : ''}<button type="button" class="btn${ready ? '' : ' pri'}" id="hhpreq">${esc(tr(ready ? 'متطلبات الوظيفة' : 'حدد متطلبات الوظيفة'))}</button><button type="button" class="btn" id="hhpstop" hidden>${esc(tr('إيقاف'))}</button><span id="hhpp" class="small" role="status" aria-live="polite"></span></div>
      <p class="small muted" style="margin:8px 0 0">${esc(tr(ready ? 'يقارن كل سيرة بمتطلبات الوظيفة فقط. الاسم والعمر والجنس والجنسية والحالة الاجتماعية والصورة لا تدخل في الفرز.' : 'لا يمكن الفرز قبل تحديد ما تطلبه الوظيفة. راجع المتطلبات المقترحة من الوصف الوظيفي واحفظها، ثم يبدأ الفرز.'))}</p></div>
    <input type="search" id="hhpq" autocomplete="off" style="max-width:360px;margin-bottom:10px" placeholder="${esc(tr('ابحث بالاسم أو المهارة'))}" aria-label="${esc(tr('ابحث بالاسم أو المهارة'))}"><div id="hhpg" data-nofind></div>
    <div class="card" id="hhpbar" style="position:sticky;bottom:8px;z-index:3" hidden><div class="row" style="gap:8px;flex-wrap:wrap"><b id="hhpn" role="status"></b><button type="button" class="btn sm" data-hhps="screening">${esc(tr('انقلهم إلى الفرز الأولي'))}</button><button type="button" class="btn sm" data-hhps="interview">${esc(tr('انقلهم إلى المقابلة'))}</button><a class="btn sm pri" href="#/hirehelp?o=${esc(o.id)}&do=meet">${esc(tr('رتب مقابلاتهم'))}</a><button type="button" class="btn sm" id="hhpclr">${esc(tr('إلغاء التحديد'))}</button></div></div>`;
  const bar = () => { $('#hhpbar', box).hidden = !HHP.sel.size; $('#hhpn', box).textContent = tr('المحددون') + ': ' + HHP.sel.size; };
  const line = ({ r, g }) => `<div class="row hhpr" style="gap:10px;align-items:flex-start;padding:10px 0;border-top:1px solid var(--line)"><input type="checkbox" data-hhpc="${esc(r.id)}" style="width:auto;margin-top:5px"${HHP.sel.has(r.id) ? ' checked' : ''} aria-label="${esc(tr('تحديد'))} ${esc(hhpName(r))}">
      <div style="flex:1;min-width:0"><div class="row" style="gap:6px;flex-wrap:wrap"><button type="button" class="linkbtn" data-hhpo="${esc(r.id)}">${esc(hhpName(r))}</button>${stBadge(r.stage)}${r.fresh && r.score != null ? `<span class="small muted">${esc(tr('المطابقة'))} <b class="num">${r.score}</b>/100</span>` : ''}</div>
      ${g.why ? `<div class="small">${esc(g.why === 'nocv' ? tr('لا توجد سيرة مرفقة') : tr('تعذّرت قراءة السيرة') + ': ' + HHP.err.get(r.id))}</div>` : ''}
      ${g.no.length ? `<div class="small" style="margin-top:4px">${esc(tr('ينقص'))}: ${g.no.map(x => `<span class="badge bad">✗ ${hhpReq(x)}</span>`).join(' ')}</div>` : ''}${g.ok.length ? `<div class="small" style="margin-top:4px">${esc(tr('مذكور'))}: ${g.ok.map(x => `<span class="badge ok">✓ ${hhpReq(x)}</span>`).join(' ')}</div>` : ''}
      ${g.ok.some(x => x.ev) ? `<details class="small"><summary>${esc(tr('من نص السيرة'))}</summary><ul class="cvev">${g.ok.filter(x => x.ev).map(x => `<li><b data-nt>${esc(x.t)}</b> <span class="muted" dir="auto" data-nt>«${esc(x.ev)}»</span></li>`).join('')}</ul></details>` : ''}</div></div>`;
  const draw = () => {
    const all = hhpPut(rows, o), ws = arWords(word), hay = z => arKey([z.r.full_name, z.r.full_name_en, z.r.phone, z.r.email].concat(z.g.ok.map(x => x.t), z.g.no.map(x => x.t)).join(' ')), hit = ws.length ? all.filter(z => arHas(hay(z), ws)) : all;
    $('#hhpg', box).innerHTML = !ready ? '' : HHP_G.map(([k, t, c, s]) => { const l = hit.filter(z => z.g.g === k), n = all.filter(z => z.g.g === k).length; if (!n && k === 'todo') return '';
      return `<div class="card" data-hhpk="${k}"><div class="row" style="justify-content:space-between;gap:8px;flex-wrap:wrap"><h2 style="margin:0">${esc(tr(t))} <span class="badge ${c} num">${ws.length ? l.length + '/' + n : n}</span></h2>${l.length && k !== 'todo' ? `<button type="button" class="btn sm" data-hhpa="${k}">${esc(tr('حدد الكل'))}</button>` : ''}</div><p class="small muted" style="margin:4px 0 8px">${esc(tr(s))}</p>${l.slice(0, lim[k]).map(line).join('') || `<p class="muted small">${esc(tr('لا أحد'))}</p>`}
        ${l.length > lim[k] ? `<button type="button" class="btn sm" data-hhpm="${k}">${esc(tr('عرض المزيد'))} (<span class="num">${l.length - lim[k]}</span>)</button>` : ''}</div>`; }).join('');
    $$('[data-hhpc]', box).forEach(b => b.onchange = () => { HHP.sel[b.checked ? 'add' : 'delete'](b.dataset.hhpc); bar(); });
    $$('[data-hhpa]', box).forEach(b => b.onclick = () => { const l = hit.filter(z => z.g.g === b.dataset.hhpa), on = l.some(z => !HHP.sel.has(z.r.id)); l.forEach(z => HHP.sel[on ? 'add' : 'delete'](z.r.id)); draw(); });
    $$('[data-hhpm]', box).forEach(b => b.onclick = () => { lim[b.dataset.hhpm] += HHP_PAGE * 4; draw(); });
    $$('[data-hhpo]', box).forEach(b => b.onclick = () => busy(b, async () => { const [c] = await db.get('candidates', { id: 'eq.' + b.dataset.hhpo, select: 'id,full_name,cv_match' }); if (c && c.cv_match) cvShow(c, c.cv_match); else location.hash = '#/recruit/' + o.id; }));
    bar();
  };
  $('#hhpq', box).oninput = e => { word = e.target.value; draw(); }; draw();
  $('#hhpreq', box).onclick = () => cvReqsDialog(o, () => { const h = '#/hirehelp?o=' + o.id + '&do=sort'; if (location.hash === h) route(); else location.hash = h; });
  $('#hhpclr', box).onclick = () => { HHP.sel.clear(); draw(); };
  $$('[data-hhps]', box).forEach(b => b.onclick = async () => { const n = HHP.sel.size, to = b.dataset.hhps;
    if (!await confirmBox(tr('نقل المحددين'), tr('المحددون') + ': ' + n + '. ' + tr(to === 'interview' ? 'ينتقلون إلى مرحلة المقابلة. لا تصلهم رسالة.' : 'ينتقلون إلى مرحلة الفرز الأولي. لا تصلهم رسالة.'), tr('انقل'))) return;
    try { const k = await db.rpc('hire_stage_set', { p_opening: o.id, p_ids: [...HHP.sel], p_stage: to }); toast(tr('نُقل') + ' ' + k + (k < n ? ' · ' + tr('الباقون في هذه المرحلة أو بعدها') : '')); route(); } catch (e) { toast(e.message); } });
  const run = async () => {
    const todo = rows.filter(r => r.cv && !r.fresh && !HHP.err.has(r.id)), P = $('#hhpp', box), R = $('#hhprun', box), Z = $('#hhpstop', box); HHP.stop = false;
    if (!todo.length) { P.textContent = tr('كل السير مقروءة، وهذا ترتيبها'); return; }
    R.disabled = true; Z.hidden = false; Z.onclick = () => { HHP.stop = true; }; let n = 0;
    for (const r of todo) { if (HHP.stop || !box.isConnected) break; P.textContent = `${tr('يقرأ السيرة')} ${n + 1} / ${todo.length}`;
      try { const c = { id: r.id }, m = await cvAnalyse(c, o); Object.assign(r, { m, score: m.score, fresh: true }); } catch (e) { HHP.err.set(r.id, e.message || String(e)); } n++; if (n % 10 === 0) draw(); }
    if (!box.isConnected) return; rows.sort((a, b) => (b.score == null ? -1 : b.score) - (a.score == null ? -1 : a.score)); R.disabled = false; Z.hidden = true; P.textContent = tr(HHP.stop ? 'توقف. قُرئت' : 'اكتمل الفرز. قُرئت') + ` ${n} ` + tr('سيرة'); draw();
  };
  if (ready) { $('#hhprun', box).onclick = () => { HHP.err.clear(); run(); }; if (auto) run(); }
}

/* ---------- arranging the interviews ---------- */
async function hhpMeet(box, o, rows) {
  if (HHP.done) return hhpDone(box, o, rows);
  if (!rows.length) { box.innerHTML = `<div class="empty">${esc(tr('لا يوجد متقدمون على هذه الوظيفة بعد'))}</div>`; return; }
  const [em, rooms] = await Promise.all([employeesMap(), db.get('rooms', { company_id: 'eq.' + S.cid, active: 'is.true', select: 'id,name', order: 'name' }).catch(() => [])]), now = new Date().toISOString(), staff = Object.values(em).filter(onJob);
  const grp = Object.fromEntries(hhpPut(rows, o).map(z => [z.r.id, z.g.g])), has1 = r => r.interview_at && r.interview_at > now;
  if (!HHP.sel.size && DOP.mustOf(o.cv_reqs)) rows.filter(r => grp[r.id] === 'fit' && !has1(r)).slice(0, 60).forEach(r => HHP.sel.add(r.id));   // nobody ticked: those who meet the requirements are proposed
  const F = HHP.form = HHP.form || { from: addDaysH(today(), 1), to: addDaysH(today(), 7), a: '09:00', z: '15:00', mins: 45, gap: 15, wd: [0, 1, 2, 3, 4], mode: 'onsite', place: '', link: '', room: '', how: 'link', days: 5 };
  box.innerHTML = `<div class="card"><h2>${esc(tr('المرشحون'))} <span class="badge num" id="hhmc"></span></h2><input type="search" id="hhmq" autocomplete="off" style="max-width:360px" placeholder="${esc(tr('ابحث عن مرشح'))}" aria-label="${esc(tr('ابحث عن مرشح'))}"><div id="hhml" data-nofind style="max-height:240px;overflow:auto;margin-top:8px"></div></div>
    <div class="card"><h2>${esc(tr('المقابِلون'))}</h2><div id="hhmp" class="row" style="gap:6px;flex-wrap:wrap"></div><input type="search" id="hhme" autocomplete="off" style="max-width:360px;margin-top:8px" placeholder="${esc(tr('ابحث عن موظف بالاسم أو الرقم'))}" aria-label="${esc(tr('ابحث عن موظف بالاسم أو الرقم'))}"><div id="hhms" data-nofind class="row" style="gap:6px;flex-wrap:wrap;margin-top:8px"></div></div>
    <form class="card" id="hhmf" novalidate><h2>${esc(tr('الأوقات'))}</h2><div class="fg">${field(tr('من يوم'), `<input type="date" name="from" value="${F.from}" min="${today()}">`)}${field(tr('إلى يوم'), `<input type="date" name="to" value="${F.to}" min="${today()}">`)}${field(tr('من الساعة'), `<input type="time" name="a" value="${F.a}">`)}${field(tr('إلى الساعة'), `<input type="time" name="z" value="${F.z}">`)}
      ${field(tr('مدة المقابلة (دقيقة)'), inp('mins', F.mins, 'type="number" min="10" max="240" step="5" inputmode="numeric"'))}${field(tr('استراحة بين المقابلات (دقيقة)'), inp('gap', F.gap, 'type="number" min="0" max="120" step="5" inputmode="numeric"'))}
      <fieldset class="wide" style="border:0;padding:0;margin:0"><legend class="small">${esc(tr('أيام المقابلات'))}</legend><div class="row" style="gap:12px;flex-wrap:wrap">${HHP_DAY.map((t, i) => `<label class="row small" style="gap:4px"><input type="checkbox" name="w${i}" style="width:auto"${F.wd.includes(i) ? ' checked' : ''}> ${esc(tr(t))}</label>`).join('')}</div></fieldset>
      ${field(tr('النوع'), `<select name="mode">${Object.entries(HRX_MODE).map(([k, t]) => opt(k, tr(t), F.mode)).join('')}</select>`)}${rooms.length ? field(tr('القاعة'), `<select name="room">${opt('', tr('بلا قاعة'), F.room)}${rooms.map(r => opt(r.id, uN(r.name), F.room)).join('')}</select>`) : ''}${field(tr('المكان'), inp('place', F.place, 'maxlength="200"'))}${field(tr('رابط الاجتماع (https://)'), inp('link', F.link, 'maxlength="500" dir="ltr"'))}
      ${field(tr('كيف يُحدد موعد كل مرشح؟'), `<select name="how">${opt('link', tr('المرشح يختار من الأوقات برابط'), F.how)}${opt('each', tr('أنا أحدد لكل مرشح موعده'), F.how)}</select>`, 'wide')}</div><div id="hhmr"></div><button type="submit" class="btn pri">${esc(tr('اقترح المواعيد'))}</button>
      <p class="small muted" style="margin:8px 0 0">${esc(tr('يبحث عن وقت يناسب كل المقابِلين: خارج إجازاتهم ورحلاتهم والعطل الرسمية وراحتهم الأسبوعية، وداخل دوامهم، ودون تعارض مع مقابلاتهم واجتماعاتهم والقاعات التي حجزوها.'))}</p></form><div id="hhmo"></div>`;
  let word = '';
  const cl = () => { const ws = arWords(word), l = rows.filter(r => !ws.length || arHas(arKey([r.full_name, r.full_name_en, r.phone].join(' ')), ws)).sort((a, b) => HHP.sel.has(b.id) - HHP.sel.has(a.id)); $('#hhmc', box).textContent = HHP.sel.size;
    $('#hhml', box).innerHTML = l.slice(0, 100).map(r => `<label class="row small" style="gap:6px;padding:4px 0"><input type="checkbox" data-hhmk="${esc(r.id)}" style="width:auto"${HHP.sel.has(r.id) ? ' checked' : ''}> <span>${esc(hhpName(r))}</span>${has1(r) ? ` <span class="badge wait">${esc(tr('لديه موعد'))} <span class="num">${esc(saT(r.interview_at))}</span></span>` : ''}${grp[r.id] === 'fit' ? ` <span class="badge ok">${esc(tr('مناسب للمقابلة'))}</span>` : ''}</label>`).join('') + (l.length > 100 ? `<p class="small muted">${esc(tr('ابحث لترى غيرهم'))}: <span class="num">${l.length - 100}</span></p>` : '');
    $$('[data-hhmk]', box).forEach(b => b.onchange = () => { HHP.sel[b.checked ? 'add' : 'delete'](b.dataset.hhmk); $('#hhmc', box).textContent = HHP.sel.size; HHP.plan = null; $('#hhmo', box).innerHTML = ''; }); };
  $('#hhmq', box).oninput = e => { word = e.target.value; cl(); }; cl();
  const pl = () => { $('#hhmp', box).innerHTML = [...HHP.ppl].map(i => `<span class="badge info"><span data-nt>${esc((LANG === 'en' && (em[i] || {}).full_name_en) || (em[i] || {}).full_name || '')}</span> <button type="button" class="linkbtn" data-hhmx="${esc(i)}" aria-label="${esc(tr('إزالة'))}">×</button></span>`).join('') || `<span class="small muted">${esc(tr('لم تختر أحدا بعد'))}</span>`; $$('[data-hhmx]', box).forEach(b => b.onclick = () => { HHP.ppl.delete(b.dataset.hhmx); drop(); pl(); }); };
  const drop = () => { HHP.plan = null; $('#hhmo', box).innerHTML = ''; };
  const es = v => { const ws = arWords(v), l = ws.length ? staff.filter(e => !HHP.ppl.has(e.id) && arHas(arKey([e.full_name, e.full_name_en, e.emp_no].join(' ')), ws)).slice(0, 12) : []; $('#hhms', box).innerHTML = l.map(e => `<button type="button" class="chip" data-hhma="${esc(e.id)}" data-nt>${esc((LANG === 'en' && e.full_name_en) || e.full_name)} · ${esc(e.emp_no || '')}</button>`).join('') || (ws.length ? `<span class="small muted">${esc(tr('لا نتائج'))}</span>` : '');
    $$('[data-hhma]', box).forEach(b => b.onclick = () => { if (HHP.ppl.size >= 10) return toast(tr('حتى 10 مقابِلين')); HHP.ppl.add(b.dataset.hhma); $('#hhme', box).value = ''; es(''); drop(); pl(); $('#hhme', box).focus(); }); };
  $('#hhme', box).oninput = e => es(e.target.value); $('#hhme', box).onkeydown = e => { if (e.key === 'Enter') { e.preventDefault(); const b = $('[data-hhma]', box); if (b) b.click(); } }; pl();
  const read = () => { const f = formData($('#hhmf', box)); Object.assign(F, { from: f.from, to: f.to, a: f.a, z: f.z, mins: +f.mins || 0, gap: +f.gap || 0, wd: [0, 1, 2, 3, 4, 5, 6].filter(i => f['w' + i]), mode: f.mode, place: f.place, link: f.link, room: f.room || '', how: f.how }); };
  $('#hhmf', box).onchange = () => { read(); drop(); };
  $('#hhmf', box).onsubmit = ev => { ev.preventDefault(); read(); $('#hhmr', box).innerHTML = ''; busy($('#hhmf [type=submit]', box), async () => { try {
    if (!HHP.sel.size) throw new Error(tr('اختر المرشحين أولا')); if (!HHP.ppl.size) throw new Error(tr('اختر المقابِلين أولا')); if (!F.from || !F.to || F.to < F.from) throw new Error(tr('حدد تاريخ البداية والنهاية'));
    if (hhpMin(F.a) == null || hhpMin(F.z) == null || hhpMin(F.z) - hhpMin(F.a) < F.mins) throw new Error(tr('الفترة أقصر من مدة المقابلة')); if (F.mins < 10 || F.mins > 240) throw new Error(tr('مدة المقابلة من 10 إلى 240 دقيقة')); if (F.mode === 'remote' && !/^https:\/\//.test(F.link)) throw new Error(tr('رابط الاجتماع يبدأ بـ https://')); if (!F.wd.length) throw new Error(tr('اختر أيام المقابلات'));
    if (F.how === 'each' && HHP.sel.size > 60) throw new Error(tr('حتى 60 مرشحا في المرة الواحدة'));
    const ds = await db.rpc('interview_busy', { p_opening: o.id, p_emps: [...HHP.ppl], p_from: F.from, p_to: F.to, p_room: F.room || null }), t = saT(new Date()), want = Math.min(60, F.how === 'each' ? HHP.sel.size : HHP.sel.size + 3);
    const s = DOP.slots(ds, { from: hhpMin(F.a), to: hhpMin(F.z), wd: F.wd, mins: F.mins, gap: F.gap, n: want, now: { d: t.slice(0, 10), m: hhpMin(t.slice(11)) } }), cs = rows.filter(r => HHP.sel.has(r.id));
    HHP.plan = { ds, why: s.why, want, rows: s.slots.map((x, i) => ({ d: x.d, m: x.m, c: F.how === 'each' ? (cs[i] || {}).id || '' : '' })) }; hhpList(box, o, rows);
  } catch (e) { showErr($('#hhmr', box), e); } }); };
  if (HHP.plan) hhpList(box, o, rows);
}
const addDaysH = (d, n) => new Date(Date.parse(d + 'T00:00:00Z') + n * 864e5).toISOString().slice(0, 10);

// the proposal: every line may be changed, a time of HR's own says what it runs into
function hhpList(box, o, rows) {
  const P = HHP.plan, F = HHP.form, out = $('#hhmo', box), cs = rows.filter(r => HHP.sel.has(r.id)), each = F.how === 'each';
  const why = Object.entries(P.why).filter(([k]) => k !== 'day').map(([k, l]) => `${tr(HHP_OFF[k])}: ${l.length}`).join(' · '), few = P.rows.length < cs.length;
  const bump = x => { const k = DOP.clash(P.ds, x.d, x.m, F.mins); return k || (P.rows.some(y => y !== x && y.d === x.d && y.m < x.m + F.mins && x.m < y.m + F.mins) ? 'interview' : ''); };
  out.innerHTML = `<div class="card"><h2>${esc(tr('المواعيد المقترحة'))} <span class="badge num">${P.rows.length}</span></h2>${few ? `<div class="note warn small">${esc(tr(P.rows.length ? 'المواعيد أقل من المرشحين. وسّع المدة أو ساعات اليوم، أو أضف موعدا بنفسك.' : 'لا وقت مشترك في هذه المدة. وسّع المدة أو ساعات اليوم، أو قلل المقابِلين.'))}</div>` : ''}
    ${why ? `<p class="small muted">${esc(tr('أيام استُبعدت'))}: ${esc(why)}</p>` : ''}<div id="hhmt" data-nofind>${P.rows.map((x, i) => { const k = bump(x); return `<div class="row hhpr" style="gap:8px;flex-wrap:wrap;align-items:center;padding:8px 0;border-top:1px solid var(--line)"><span class="small" style="min-width:74px">${esc(tr(HHP_DAY[new Date(x.d + 'T00:00:00Z').getUTCDay()]))}</span><input type="date" data-hhd="${i}" value="${x.d}" min="${today()}" style="width:auto" aria-label="${esc(tr('اليوم'))} ${i + 1}"><input type="time" data-hht="${i}" value="${DOP.hm(x.m)}" style="width:auto" aria-label="${esc(tr('الوقت'))} ${i + 1}">
      ${each ? `<select data-hhk="${i}" style="flex:1 1 160px;min-width:0" aria-label="${esc(tr('المرشح'))} ${i + 1}"><option value="">${esc(tr('اختر المرشح'))}</option>${cs.map(c => opt(c.id, hhpName(c), x.c)).join('')}</select>` : ''}<button type="button" class="btn sm" data-hhx="${i}" aria-label="${esc(tr('حذف الموعد'))} ${i + 1}">×</button>${k ? `<span class="badge ${k === 'interview' ? 'bad' : 'wait'}">${esc(tr(HHP_OFF[k]))}</span>` : ''}</div>`; }).join('')}</div>
    <div class="row" style="gap:8px;flex-wrap:wrap;margin-top:10px"><button type="button" class="btn" id="hhmadd">${esc(tr('أضف موعدا'))}</button>${P.rows.length ? `<button type="button" class="btn pri" id="hhmok">${esc(tr('اعتمد وأنشئ المواعيد'))}</button>` : ''}</div>
    <p class="small muted" style="margin:8px 0 0">${esc(tr(each ? 'بعد الاعتماد يُحجز لكل مرشح موعده وينتقل إلى مرحلة المقابلة، وتجد رسالة جاهزة لكل واحد ترسلها بنفسك.' : 'بعد الاعتماد يُنشأ لكل مرشح رابط خاص يختار منه موعده، وتجد رسالة جاهزة لكل واحد ترسلها بنفسك.'))}</p><div id="hhmz"></div></div>`;
  const re = () => hhpList(box, o, rows);
  $$('[data-hhd]', out).forEach(b => b.onchange = () => { if (b.value) { P.rows[+b.dataset.hhd].d = b.value; re(); } }); $$('[data-hht]', out).forEach(b => b.onchange = () => { const m = hhpMin(b.value); if (m != null) { P.rows[+b.dataset.hht].m = m; re(); } });
  $$('[data-hhk]', out).forEach(b => b.onchange = () => { const x = P.rows[+b.dataset.hhk], y = P.rows.find(z => z !== x && b.value && z.c === b.value); if (y) y.c = x.c; x.c = b.value; re(); });   // a candidate chosen for two times: the two change places
  $$('[data-hhx]', out).forEach(b => b.onclick = () => { P.rows.splice(+b.dataset.hhx, 1); re(); });
  $('#hhmadd', out).onclick = () => { if (P.rows.length >= 60) return toast(tr('حتى 60 موعدا')); const l = P.rows[P.rows.length - 1]; P.rows.push(l ? { d: l.d, m: Math.min(l.m + F.mins + F.gap, 1435), c: each ? (cs.find(c => !P.rows.some(x => x.c === c.id)) || {}).id || '' : '' } : { d: F.from, m: hhpMin(F.a), c: each ? (cs[0] || {}).id : '' }); re(); };
  if ($('#hhmok', out)) $('#hhmok', out).onclick = async ev => { const b = ev.currentTarget, bad = P.rows.map(bump);
    try { if (bad.includes('interview')) throw new Error(tr('أحد المقابِلين لديه مقابلة أخرى في وقت من القائمة. غيّره أو احذفه.')); if (each && P.rows.some(x => !x.c)) throw new Error(tr('اختر مرشحا لكل موعد أو احذف الموعد')); } catch (e) { return showErr($('#hhmz', out), e); }
    const odd = bad.filter(Boolean).length; if (!await confirmBox(tr('اعتماد المواعيد'), tr('المواعيد') + ': ' + P.rows.length + '. ' + (odd ? tr('منها مواعيد عليها ملاحظة') + ': ' + odd + '. ' : '') + tr('لا تصل المرشحين رسالة حتى ترسلها بنفسك.'), tr('اعتمد'))) return;
    busy(b, async () => { try { const ids = each ? P.rows.map(x => x.c) : cs.map(c => c.id);
      const r = await db.rpc('interview_plan', { p_opening: o.id, p: { mode: F.mode, place: F.place || null, link: F.link || null, minutes: F.mins, people: [...HHP.ppl], room: F.room || null, days: F.days, how: F.how, cands: ids, slots: P.rows.map((x, i) => ({ at: hhpIso(x.d, x.m), cand: x.c || null, own: !!bad[i] })) } });
      const tk = Object.fromEntries((r.links || []).map(l => [l.c, l.token])), room = F.room && $('#hhmf [name=room]', box) ? $('#hhmf [name=room]', box).selectedOptions[0].textContent : '';
      HHP.done = { n: r.slots, pend: r.pending_rooms, sent: new Set(), left: each ? cs.length - ids.length : 0, list: ids.map(i => { const c = rows.find(y => y.id === i), x = P.rows.find(y => y.c === i); return Object.assign({}, c, { stage: each ? 'interview' : c.stage, interview_at: each ? hhpIso(x.d, x.m) : null, interview_type: F.mode, interview_place: room || F.place || null, interview_link: F.link || null, url: tk[i] ? hrxLink(tk[i]) : '' }); }) };
      HHP.plan = null; HHP.sel.clear(); hhpDone(box, o, rows); box.scrollIntoView({ block: 'start' });
    } catch (e) { showErr($('#hhmz', out), e); } }); };
}

// what was created, and a ready message for each candidate: HR presses send in his own WhatsApp or mail
function hhpDone(box, o, rows) {
  const D = HHP.done, link = D.list.some(c => c.url);
  box.innerHTML = `<div class="card"><h2>${esc(tr('أُنشئت المواعيد'))} <span class="badge ok num">${D.n}</span></h2>${D.pend ? `<div class="note small">${esc(tr('القاعة تحتاج موافقة، وحجوزات بانتظارها'))}: <b class="num">${D.pend}</b></div>` : ''}${D.left ? `<div class="note small">${esc(tr('مرشحون بلا موعد'))}: <b class="num">${D.left}</b></div>` : ''}
    <p class="small">${esc(tr(link ? 'لكل مرشح رابطه الخاص، ويظهر هنا مرة واحدة. أرسل الرسائل قبل أن تغلق الصفحة، أو أنشئ رابطا جديدا للمرشح من ملفه.' : 'أرسل لكل مرشح رسالة بموعده.'))}</p><div id="hhdl">${D.list.map((c, i) => `<div class="row hhpr" data-lfi style="gap:8px;flex-wrap:wrap;align-items:center;justify-content:space-between;padding:8px 0;border-top:1px solid var(--line)"><div style="min-width:0"><b>${esc(hhpName(c))}</b>${c.interview_at ? ` <span class="small num">${esc(saT(c.interview_at))}</span>` : ''}${D.sent.has(c.id) ? ` <span class="badge ok">${esc(tr('فُتحت رسالته'))}</span>` : ''}</div>
      <div class="row" style="gap:6px"><button type="button" class="btn sm pri" data-hhs="${i}">${esc(tr('الرسالة'))}</button>${c.url ? `<button type="button" class="btn sm" data-hhu="${i}">${esc(tr('نسخ الرابط'))}</button>` : ''}</div></div>`).join('')}</div>
    <div class="row" style="gap:8px;flex-wrap:wrap;margin-top:10px"><a class="btn" href="#/interviews?o=${esc(o.id)}">${esc(tr('مواعيد المقابلات'))}</a><button type="button" class="btn" id="hhnew">${esc(tr('ترتيب مقابلات أخرى'))}</button></div></div>`;
  $$('[data-hhs]', box).forEach(b => b.onclick = () => { const c = D.list[+b.dataset.hhs]; D.sent.add(c.id); candidateMessage(c, o, { link: c.url }); $('#dlg').addEventListener('close', () => { if (box.isConnected) hhpDone(box, o, rows); }, { once: true }); });
  $$('[data-hhu]', box).forEach(b => b.onclick = () => { const u = D.list[+b.dataset.hhu].url; navigator.clipboard && navigator.clipboard.writeText(u).then(() => toast(tr('نُسخ الرابط'))).catch(() => modal(tr('الرابط'), `<input readonly dir="ltr" value="${esc(u)}" aria-label="${esc(tr('الرابط'))}">`)); });
  $('#hhnew', box).onclick = async () => { if (link && D.sent.size < D.list.length && !await confirmBox(tr('ترتيب مقابلات أخرى'), tr('بقيت روابط لم تُفتح رسائلها، ولن تظهر مرة أخرى.'), tr('متابعة'))) return; HHP.done = null; route(); };
}
