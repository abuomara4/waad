'use strict';
/* ===== «المساعد» (0395): rules and arithmetic only, inside Waad. It prepares and explains; a person decides.
   #/payhelp?run=   every check of a draft payroll in one list, with its reason, the place to repair it and «تأكدت منه» (pay_help, pay_help_mark)
   phCard           the card on a payroll's page · phSay, phSign  its part in the approval windows (hrs81.js s81Approve, hr.js)
   phBill, phInbox  what a supplier's earlier bills suggest for the next one (bill_hint), in the bill form and in «فواتير الموردين الواردة».
   Words and sums: payhelppure.js. The functions other files call are async: build.py keeps a stand-in for each until this part arrives ===== */
const phVal = (k, v) => k === 'm' ? `<span class="num">${money(v)}</span>` : k === '+' ? `<span class="num" dir="ltr">${n0(v) > 0 ? '+' : ''}${moneyN(v)}</span>` : k === 'd' ? `<span class="num">${fdate(v)}</span>` : k === 'p' ? `<span class="num" dir="ltr">${n0(v) > 0 ? '+' : ''}${n0(v)}%</span>`
  : k === 'w' ? esc((v || []).map(w => tr(HS81.WHY[w] || w)).join('، ')) : k === 'x' ? `<span data-nt>${esc(String(v).split(' · ').map(uT).join(' · '))}</span>` : `<span class="num">${esc(String(v))}</span>`;
const phFigs = r => PH95.figs(r).map(([t, k, v]) => `<span style="white-space:normal">${esc(tr(t))}: <b>${phVal(k, v)}</b></span>`).join(' · ');
const phLv = l => `<span class="badge ${PH95.LV[l][1]}">${esc(tr(PH95.LV[l][0]))}</span>`;
// «أخطاء: 3 · للتأكد: 5»
const phCounts = c => [['error', 'أخطاء'], ['check', 'للتأكد'], ['done', 'تأكدتم منها']].filter(([k]) => c[k] || (k === 'error' && !c.check && !c.done)).map(([k, t]) => `${esc(tr(t))}: <b class="num${k === 'error' && c[k] ? ' bad' : ''}">${c[k]}</b>`).join(' · ');
const PH_AT = { docs: 'مستنداته وبدلاته', emp: 'ملف الموظف', payvar: 'فروقات المسير', retro: 'الأثر الرجعي للرواتب', loans: 'السلف والقروض', offcycle: 'مسيرات خارج الدورة', eos: 'المخالصة' };
const phLink = (run, t = 'فتح المساعد') => `<a href="#/payhelp?run=${esc(run)}" data-ia="dlgx">${esc(tr(t))}</a>`;

/* ---------- the page ---------- */
VIEWS['#/payhelp'] = async (page, arg, q) => {
  if (!(has('owner', 'admin', 'hr', 'finance') || hrCan('hr_pay') || payPrep())) { page.innerHTML = `<div class="note">${esc(tr('هذه الصفحة للموارد البشرية والمالية.'))}</div>`; return; }
  const head = b => `<div class="head"><div><h1>${esc(tr('مساعد المسير'))}</h1><div class="muted">${esc(tr('يراجع المسير كله قبل الاعتماد ويقول لك ما وجد ولماذا. لا يغيّر رقما ولا يعتمد شيئا.'))}</div></div>${b || ''}</div>`;
  const runs = await db.get('payroll_runs', { company_id: 'eq.' + S.cid, order: 'year.desc,month.desc', select: 'id,year,month,status,pay_date,group_id', limit: 60 });
  if (!runs.length) { page.innerHTML = head() + `<div class="note">${esc(tr('لا توجد مسيرات بعد'))} <a href="#/payroll">${esc(tr('مسير الرواتب'))}</a></div>`; return; }
  const run = runs.find(r => r.id === (q && q.get('run'))) || runs.find(r => r.status === 'draft') || runs[0], pct = Math.min(500, Math.max(1, +((q && q.get('pct')) || 20) || 20));
  const x = await db.rpc('pay_help', { p_run: run.id, p_pct: pct }), rows = x.rows, draft = x.run.status === 'draft', ed = draft && payPrep(), whole = ed && !x.limited, st = { lv: draft ? 'open' : 'done', code: '' };
  const c = PH95.count(rows), openN = c.error + c.check + c.info, calc = rows.filter(r => !r.mark && ['calc', 'all'].includes(PH95.say(r).fix));
  const kpi = (t, v, cl) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num ${cl || ''}">${v}</div></div>`;
  const place = r => { const s = PH95.say(r), to = PH95.href(r, run.id), a = (t, h) => mayOpen(h) ? `<a class="btn sm" href="${esc(h)}">${esc(tr(t))}</a>` : '';
    if (s.fix === 'calc' || s.fix === 'all') return whole ? `<button type="button" class="btn sm" data-phc="${rows.indexOf(r)}">${esc(tr(s.fix === 'all' ? 'إعادة احتساب المسير' : 'إعادة احتسابه'))}</button>` : a('فتح المسير', '#/payroll/' + run.id);
    if (s.fix === 'emp') return isHR() ? `<button type="button" class="btn sm" data-phe="${esc(r.emp)}">${esc(tr('تعديل بياناته'))}</button>` : a('ملف الموظف', to);
    return a(s.fix === 'line' ? 'فتح بنده' : PH_AT[to.split(/[/?]/)[1]] || 'فتح المسير', to); };
  const seen = m => `<div class="small muted">${esc(tr('تأكد منه'))} <span data-nt>${esc(m.by || '')}</span> <span class="num">${esc(saT(m.at))}</span>: <span data-nt>${esc(m.note)}</span></div>`;
  const cols = [...(ed ? [{ t: '', h: r => PH95.canMark(r) && !r.mark ? `<input type="checkbox" data-phx="${rows.indexOf(r)}" style="width:auto" aria-label="${esc(tr('تحديد'))} ${esc(r.no)}">` : '' }] : []),
    { t: 'الموظف', h: r => `<div><span data-nt>${esc(uT(r.name))}</span> <span class="muted small num">${esc(r.no)}</span></div>` },
    { t: 'ما وجده المساعد', h: r => { const s = PH95.say(r); return `<div style="min-width:min(260px,50vw);white-space:normal">${phLv(r.level)} <b>${esc(tr(s.t))}</b><div class="small">${phFigs(r)}</div><div class="small muted">${esc(tr(s.why))}</div>${r.mark ? seen(r.mark) : ''}${r.was ? `<div class="small wait">${esc(tr('تغيرت الأرقام بعد تأكيده'))}</div>${seen(r.was)}` : ''}</div>`; } },
    ...(draft ? [{ t: 'الإجراء', h: r => `<div class="row" style="gap:6px;flex-wrap:wrap">${place(r)}${ed ? r.mark ? `<button type="button" class="btn sm" data-phu="${rows.indexOf(r)}">${esc(tr('إلغاء التأكيد'))}</button>` : PH95.canMark(r) ? `<button type="button" class="btn sm" data-phm="${rows.indexOf(r)}">${esc(tr('تأكدت منه'))}</button>` : '' : ''}</div>` }] : [])];
  page.innerHTML = head(`<div class="row"><a class="btn" href="#/payroll/${esc(run.id)}">${esc(tr('فتح المسير'))}</a>${whole && calc.length ? `<button type="button" class="btn pri" id="phall">${esc(tr('إعادة احتساب المسير'))}</button>` : ''}</div>`) +
    `<form class="row" id="phf" style="gap:8px;flex-wrap:wrap;align-items:flex-end;margin-bottom:10px">${field('المسير', `<select name="run">${runs.map(r => opt(r.id, r.month + '/' + r.year + ' · ' + tr(STATUS[r.status][0]), run.id)).join('')}</select>`)}
      ${field('نبهني إذا تغيّر الصافي أكثر من %', inp('pct', pct, 'type="number" min="1" max="500" style="width:90px"'))}<button class="btn">${esc(tr('مراجعة'))}</button></form>
    ${x.limited ? `<div class="note">${esc(tr('ترى موظفي فروعك فقط'))}</div>` : ''}${x.earlier.length ? `<div class="note">${s88Earlier(x.earlier)}</div>` : ''}
    ${draft ? `<div class="grid" style="margin-bottom:12px">${kpi('أخطاء', c.error, c.error ? 'bad' : '')}${kpi('للتأكد', c.check)}${kpi('تأكدتم منها', c.done)}${kpi('موظفون في المسير', x.lines)}</div>` : `<div class="note">${esc(tr('المسير معتمد. هنا ما أكدته الموارد البشرية قبل اعتماده.'))}</div>`}
    ${draft && !openN ? `<div class="note" id="phok">✓ ${esc(tr(c.done ? 'لا شيء ينتظر المراجعة.' : 'لم يجد المساعد ما يحتاج مراجعة.'))}</div>` : ''}
    ${rows.length ? `<div class="row" style="gap:8px;flex-wrap:wrap;margin-bottom:8px;align-items:flex-end">${draft ? field('الحالة', `<select id="phlv">${[['open', 'ما ينتظر المراجعة'], ['error', 'أخطاء'], ['check', 'للتأكد'], ['info', 'معلومات'], ['done', 'تأكدتم منها'], ['all', 'الكل']].map(([k, t]) => opt(k, tr(t), st.lv)).join('')}</select>`) : ''}
      ${field('النوع', `<select id="phcd"></select>`)}<input type="search" id="phq" placeholder="${esc(tr('بحث بالاسم أو الرقم'))}" aria-label="${esc(tr('بحث بالاسم أو الرقم'))}" autocomplete="off" style="max-width:260px">${ed ? `<button type="button" class="btn" id="phms">${esc(tr('تأكيد المحدد'))}</button><button type="button" class="btn" id="phma" hidden></button>` : ''}</div><div id="phl"></div>` : ''}
    <details class="card" style="margin-top:12px"><summary>${esc(tr('ماذا يفحص المساعد؟'))}</summary><ul class="small" style="columns:2 260px;margin:8px 0 0;padding-inline-start:18px">${Object.keys(PH95.C).map(k => { const n = rows.filter(r => r.code === k && !r.mark).length; return `<li>${esc(tr(PH95.C[k][1]))}${draft ? n ? ` <b class="num">${n}</b>` : ' <span class="ok">✓</span>' : ''}</li>`; }).join('')}</ul>
      <p class="small muted">${esc(tr('قواعد وحسابات داخل وعد على بيانات منشأتك فقط. ما لا يُسجل في وعد لا يراه.'))}</p></details>`;
  let list = [];
  const draw = () => { if (!rows.length) return; const base = PH95.pick(rows, { lv: st.lv }), gs = PH95.group(base); if (st.code && !gs.some(g => g.code === st.code)) st.code = '';
    $('#phcd', page).innerHTML = opt('', tr('كل الأنواع') + ' (' + base.length + ')', st.code) + gs.map(g => opt(g.code, tr(g.name) + ' (' + g.rows.length + ')', st.code)).join('');
    const ws = arWords($('#phq', page).value); list = PH95.pick(rows, st).filter(r => !ws.length || arHas(arKey(r.name + ' ' + r.no), ws));
    $('#phl', page).innerHTML = tbl(cols, list, { cards: true, search: false, empty: tr('لا شيء هنا') });
    const b = $('#phma', page), can = list.filter(r => !r.mark && PH95.canMark(r)); if (b) { b.hidden = !st.code || can.length < 2; b.textContent = tr('تأكيد كل المعروض') + ' (' + can.length + ')'; } };
  draw();
  $('#phf', page).onsubmit = ev => { ev.preventDefault(); const f = formData(ev.target), h = '#/payhelp?run=' + f.run + (+f.pct && +f.pct !== 20 ? '&pct=' + f.pct : ''); if (location.hash === h) route(); else location.hash = h; };
  if ($('#phlv', page)) $('#phlv', page).onchange = e => { st.lv = e.target.value; draw(); };
  if (rows.length) { $('#phcd', page).onchange = e => { st.code = e.target.value; draw(); }; let t; $('#phq', page).oninput = () => { clearTimeout(t); t = setTimeout(draw, 200); }; }
  const items = l => l.map(r => ({ emp: r.emp, code: r.code, ref: r.ref, sig: r.sig }));
  const mark = l => modal(tr('تأكدت منه'), `${l.length === 1 ? `<p><b data-nt>${esc(uT(l[0].name))}</b>: ${esc(tr(PH95.say(l[0]).t))}</p>` : `<p>${esc(tr('عدد الملاحظات'))}: <b class="num">${l.length}</b></p>`}${field('ماذا وجدت؟', '<textarea name="w" rows="3" maxlength="500" required></textarea>')}
      <p class="small muted">${esc(tr('تُحفظ ملاحظتك باسمك والوقت، ويراها من يعتمد المسير. وإن تغيرت الأرقام بعدها ترجع للمراجعة.'))}</p>`,
    { ok: 'حفظ التأكيد', onOk: async f => { await db.rpc('pay_help_mark', { p_run: run.id, p_items: items(l), p_note: (f.w || '').trim(), p_undo: false, p_pct: pct }); toast(tr('تم الحفظ')); setTimeout(route, 0); } });
  const again = async (b, l) => busy(b, async () => { try { await s88Recalc(run, l.map(r => ({ emp: r.emp, why: [PH95.say(r).fix === 'all' ? 'new' : 'wage'] })), await employeesMap(true)); } catch (e) { toast(e.message); } });
  if ($('#phall', page)) $('#phall', page).onclick = e => again(e.currentTarget, calc.map(r => ({ ...r, code: 'missing' })));
  if ($('#phms', page)) $('#phms', page).onclick = () => { const l = $$('[data-phx]:checked', page).map(b => rows[+b.dataset.phx]); if (!l.length) return toast(tr('حدد ملاحظة واحدة على الأقل')); mark(l); };
  if ($('#phma', page)) $('#phma', page).onclick = () => mark(list.filter(r => !r.mark && PH95.canMark(r)));
  if ($('#phl', page)) $('#phl', page).addEventListener('click', ev => { const b = ev.target.closest('button'); if (!b) return; const d = b.dataset;
    if (d.phm) return mark([rows[+d.phm]]);
    if (d.phu) return busy(b, async () => { try { await db.rpc('pay_help_mark', { p_run: run.id, p_items: items([rows[+d.phu]]), p_note: null, p_undo: true, p_pct: pct }); toast(tr('تم')); route(); } catch (e) { toast(e.message); } });
    if (d.phc) return again(b, [rows[+d.phc]]);
    if (d.phe) return busy(b, async () => { const e = (await employeesMap(true))[d.phe]; if (e) await employeeForm(e); }); });
};

/* ---------- on the payroll's page, and before it is signed or approved ---------- */
async function phCard(page, run, openLine) {
  const e = new URLSearchParams(location.hash.split('?')[1] || '').get('e'); if (e) { history.replaceState(null, '', location.hash.split('?')[0]); openLine(e); }   // «فتح بنده» of the helper
  if (run.status !== 'draft') return;
  const n = document.createElement('div'); n.className = 'card'; n.id = 'phcard'; n.setAttribute('role', 'status'); n.style.cssText = 'padding:12px 14px;margin:10px 0';
  n.innerHTML = `<span class="muted">${esc(tr('المساعد يراجع المسير…'))}</span>`; ($('.paysteps', page) || $('.head', page)).insertAdjacentElement('afterend', n);
  const x = await db.rpc('pay_help', { p_run: run.id }).catch(() => null); if (!page.isConnected) return;
  if (!x) { n.innerHTML = `<span class="muted">${esc(tr('تعذر على المساعد مراجعة المسير الآن.'))}</span> ${phLink(run.id, 'المحاولة من صفحته')}`; return; }
  const c = PH95.count(x.rows);
  n.innerHTML = `<div class="row" style="justify-content:space-between;gap:8px;flex-wrap:wrap;align-items:center"><div><b>${esc(tr('راجع المساعد المسير'))}</b><div class="small">${c.error + c.check + c.done ? phCounts(c) : `✓ ${esc(tr('لم يجد المساعد ما يحتاج مراجعة.'))}`}</div></div><a class="btn" href="#/payhelp?run=${esc(run.id)}">${esc(tr('عرض ما وجده'))}</a></div>`;
}
// for the approver: a line with what was found and who confirmed it, and the open errors by name (skip = what the window already says)
async function phSay(run, skip = []) {
  const x = await Promise.race([db.rpc('pay_help', { p_run: run.id }).catch(() => null), new Promise(r => setTimeout(r, 8000, null))]);
  if (!x) return { open: 0, text: tr('تعذر على المساعد مراجعة المسير الآن.'), html: `<div class="note" data-phfail style="margin-bottom:8px">${esc(tr('تعذر على المساعد مراجعة المسير الآن.'))} ${phLink(run.id)}</div>` };
  const c = PH95.count(x.rows), o = PH95.open(x.rows, skip), by = [...new Set(x.rows.filter(r => r.mark && r.mark.by).map(r => r.mark.by))], none = !(c.error + c.check + c.done);
  const line = none ? esc(tr('لم يجد المساعد ما يحتاج مراجعة.')) : `${esc(tr('راجع المساعد المسير'))}. ${phCounts(c)}${by.length ? ` (<span data-nt>${esc(by.slice(0, 3).join('، '))}</span>)` : ''}`;
  return { open: o.length, all: c.error, html: `<div class="note${o.length ? ' warn' : ''}" data-phsum style="margin-bottom:8px">${line}${o.length ? `<ul class="small" style="margin:6px 0 0;padding-inline-start:18px;max-height:38vh;overflow:auto">${o.slice(0, 20).map(r => `<li><b data-nt>${esc(uT(r.name))}</b>: ${esc(tr(PH95.say(r).t))}. ${phFigs(r)}</li>`).join('')}</ul>${o.length > 20 ? `<div class="small">${esc(tr('و'))} <span class="num">${o.length - 20}</span> ${esc(tr('غيرها'))}</div>` : ''}` : ''}${none ? '' : `<div class="small" style="margin-top:4px">${phLink(run.id)}</div>`}</div>` };
}
// HR's and finance's own steps: asked only when an error is still open
async function phSign(run) {
  const h = await phSay(run); if (!h.open) return true;
  return new Promise(res => { const d = modal(tr('اعتماد المسير'), `${h.html}<p>${esc(tr('ما زالت في المسير أخطاء لم تُعالج. الأفضل إصلاحها أو كتابة ما تأكدت منه قبل الاعتماد.'))}</p>`, { ok: 'اعتماد رغم ذلك', onOk: async () => res(true) }); d.addEventListener('close', () => res(false), { once: true }); });
}

/* ---------- a supplier's next bill ---------- */
const phOf = a => a.of === 2 ? esc(tr('في آخر فاتورتين')) : `${esc(tr('في'))} <span class="num">${a.used}</span> ${esc(tr('من آخر'))} <span class="num">${a.of}</span> ${esc(tr('فواتير'))}`;
const phAcc = (accs, code) => { const a = accs.find(z => z.code === code); return `<span class="num">${esc(code)}</span> ${esc(a ? uN(a.name) : '')}`; };
const phOkBtn = (k, t = 'قبول') => `<button type="button" class="btn sm" data-phk="${k}">${esc(tr(t))}</button>`;
async function phBill(page, x) {
  const lb = $('#lb', page), sup = $('#dpt', page), box = document.createElement('div'); box.id = 'phb'; box.setAttribute('aria-live', 'polite'); $('.dtot', page).insertAdjacentElement('afterend', box);
  let h = null, seq = 0, last = '';
  const codes = x.accs.map(a => a.code), blank0 = () => x.lines.filter(l => !l.what && !l.bc), acc = () => PH95.account(h, codes), cc = () => $('[name=cost_center]', page), cur = () => ($('#dcur', page) || {}).value || '', rate = () => n0(($('#dfx', page) || {}).value);
  const ccOn = () => h && h.cc && cc() && !cc().value && [...cc().options].some(o => o.value === h.cc.id), dueOn = () => h && h.due && h.due.days > 0 && !x.party().terms_days && $('#ddu', page).value === $('#ddt', page).value;
  const take = l => { const a = acc(); if (!a || l.what) return; l.what = 'a:' + a.code; if (l.vat == null && h.vat) l.vat = +h.vat.rate; };
  const paint = () => { $$('[data-ph]', lb).forEach(n => n.remove()); const a = acc(), out = [];
    $$('tr', lb).forEach(row => { const l = x.lines[+row.dataset.i]; if (!l) return;
      if (a && !l.what) row.cells[0].insertAdjacentHTML('beforeend', `<div class="small" data-ph style="margin-top:4px">${esc(tr('مقترح'))}: <b>${phAcc(x.accs, a.code)}</b> · ${phOf(a)} ${phOkBtn('l' + row.dataset.i)}</div>`);
      const it = h && l.what && l.what.startsWith('i:') ? h.items[l.what.slice(2)] : null, up = PH95.dearer(l.price, it, cur(), rate());
      if (up) row.cells[2].insertAdjacentHTML('beforeend', `<div class="small bad" data-ph style="margin-top:4px">${esc(tr('أعلى من آخر سعر'))} <span class="num">${up}%</span>: <span class="num">${it.cur && it.cur === cur() ? fxAmt(it.fx, it.cur) : money(it.price)}</span> · <span class="num">${fdate(it.on)}</span></div>`); });
    if (h) { const far = PH95.far(x.total(), h.usual), n = [a && blank0().length ? 1 : 0, ccOn() ? 1 : 0, dueOn() ? 1 : 0].reduce((s, v) => s + v, 0) + (a ? Math.max(0, blank0().length - 1) : 0);
      if (far) out.push(`<div class="note warn" data-phfar>${esc(tr('مبلغ هذه الفاتورة بعيد عن المعتاد من هذا المورد'))}: <b class="num">${money(x.total())}</b> · ${esc(tr('المعتاد'))} <b class="num">${money(h.usual.median)}</b>. ${esc(tr('تأكد من المبلغ والأصفار قبل الترحيل.'))}</div>`);
      const li = [ccOn() ? `${esc(tr('مركز التكلفة المعتاد'))}: <b data-nt>${esc(h.cc.name)}</b> · ${phOf(h.cc)} ${phOkBtn('cc')}` : '', dueOn() ? `${esc(tr('الاستحقاق المعتاد بعد'))} <b>${esc(arCount(h.due.days, 'يوم'))}</b> · ${phOf(h.due)} ${phOkBtn('due')}` : '',
        h.tax && a ? `${esc(tr('معالجة الضريبة المعتادة لهذا الحساب'))}: <b>${esc(tr(h.tax.use === 'x' ? 'لتوريدات معفاة' : h.tax.use === 'c' ? 'مشترك' : { S: 'خاضع للنسبة الأساسية', Z: 'نسبة الصفر', E: 'معفى', O: 'خارج النطاق' }[h.tax.cat] || ''))}</b>. ${esc(tr('تُسجل من صفحة الفاتورة بعد الترحيل.'))}` : '',
        h.paid && h.paid.days > 0 ? `${esc(tr('تسددون له عادة بعد'))} <b>${esc(arCount(h.paid.days, 'يوم'))}</b>` : ''].filter(Boolean);
      if (li.length || n > 1) out.push(`<div class="note small" data-phsug><b>${esc(tr('المساعد: من فواتير هذا المورد السابقة'))}</b>${li.length ? `<ul style="margin:6px 0 0;padding-inline-start:18px">${li.map(t => `<li style="margin-top:4px">${t}</li>`).join('')}</ul>` : ''}${n > 1 ? `<div style="margin-top:8px">${phOkBtn('all', 'قبول الكل')}</div>` : ''}</div>`); }
    const s = out.join(''); if (s !== last) { box.innerHTML = s; last = s; } };
  const load = async () => { const p = sup.value, k = ++seq; h = null; paint(); if (!p) return; const z = await db.rpc('bill_hint', { p_company: S.cid, p_party: p }).catch(() => null); if (k === seq && page.isConnected) { h = z; paint(); } };
  const doCc = () => { if (!ccOn()) return; cc().value = h.cc.id; cc().dispatchEvent(new Event('change', { bubbles: true })); }, doDue = () => { if (!dueOn()) return; const d = $('#ddu', page); d.value = addDays($('#ddt', page).value, h.due.days); d.dispatchEvent(new Event('input', { bubbles: true })); };
  $('#df', page).addEventListener('click', e => { const b = e.target.closest('[data-phk]'); if (!b) return; const k = b.dataset.phk;
    if (k[0] === 'l') take(x.lines[+k.slice(1)] || { what: 1 }); if (k === 'all') blank0().forEach(take); if (k === 'cc' || k === 'all') doCc(); if (k === 'due' || k === 'all') doDue();
    if (k[0] === 'l' || k === 'all') x.draw(); paint(); });
  // the lines are drawn again by the form itself: the suggestions follow them
  new MutationObserver(paint).observe(lb, { childList: true });
  ['input', 'change'].forEach(t => $('#df', page).addEventListener(t, e => { if (e.target === sup) { if (t === 'change') load(); return; } if (e.target.dataset.f !== 'what') setTimeout(paint, 0); }));
  // opened from «فواتير الموردين الواردة»: the supplier, his number, the date and the amount come with it, when nothing was written yet
  const id = new URLSearchParams(location.hash.split('?')[1] || '').get('inbox');
  if (/^[0-9a-f-]{36}$/.test(id || '') && !x.lines.some(l => l.what || l.price)) {
    const [s] = await db.get('supplier_inbox', { company_id: 'eq.' + S.cid, id: 'eq.' + id }).catch(() => []), f = $('#df', page).elements;
    if (s && page.isConnected && !x.lines.some(l => l.what || l.price)) {
      if (s.party_id && [...sup.options].some(o => o.value === s.party_id)) { sup.value = s.party_id; sup.dispatchEvent(new Event('change', { bubbles: true })); }
      if (s.supplier_ref) f.ref.value = s.supplier_ref; if (s.inv_date && s.inv_date <= today()) { $('#ddt', page).value = s.inv_date; $('#ddt', page).dispatchEvent(new Event('change', { bubbles: true })); }
      // the amount before VAT is known only when the invoice's own VAT was read; otherwise the total is shown and nothing is guessed
      if (s.amount != null && s.vat != null && n0(s.amount) > n0(s.vat)) { x.lines[0].price = r2(n0(s.amount) - n0(s.vat)); x.lines[0].vat = n0(s.vat) > 0 ? 15 : 0; x.draw(); if (f.vt) { f.vt.value = n0(s.vat); x.calc(); } }
      $('#df', page).insertAdjacentHTML('beforebegin', `<div class="note small" id="phin">${esc(tr('من الفاتورة الواردة'))} <span class="num">${esc(s.supplier_ref || '')}</span>${s.amount != null ? ` · ${esc(tr('المبلغ شامل الضريبة'))} <b class="num">${money(s.amount)}</b>` : ''}. ${esc(tr('راجع البنود، وبعد الترحيل اربطها من «فواتير الموردين الواردة».'))}</div>`); paint(); } }
  if (sup.value && !seq) load();
}
// in the window of an incoming invoice: the usual account, and an amount far from the usual
async function phInbox(box, party, amount) {
  if (!box) return; const k = box.phk = (box.phk || 0) + 1; if (!party) { box.innerHTML = ''; return; }
  const [h, accs] = await Promise.all([db.rpc('bill_hint', { p_company: S.cid, p_party: party }).catch(() => null), accounts().catch(() => [])]); if (box.phk !== k || !box.isConnected) return;
  const a = h && PH95.account(h, accs.map(z => z.code)), far = h && PH95.far(amount, h.usual);
  box.innerHTML = (far ? `<div class="note warn" data-phfar>${esc(tr('مبلغ هذه الفاتورة بعيد عن المعتاد من هذا المورد'))}: <b class="num">${money(amount)}</b> · ${esc(tr('المعتاد'))} <b class="num">${money(h.usual.median)}</b></div>` : '')
    + (a ? `<p class="small" data-phacc>${esc(tr('الحساب المعتاد لهذا المورد'))}: <b>${phAcc(accs, a.code)}</b> · ${phOf(a)}</p>` : '');
}
