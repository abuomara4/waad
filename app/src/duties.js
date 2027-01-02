'use strict';
/* ===== 0428 #/duties «الالتزامات النظامية»: every rule the company answers for, where it stands today =====
   The rules and their sums are duties_lib.js (DUTY, Arabic and English); answers, registers and counts come from duty_state. Nothing is sent to an authority. */
const duL = a => Array.isArray(a) ? a[LANG === 'en' ? 1 : LANG === 'ar' ? 0 : 1] : a;   // the lib speaks Arabic and English: the other languages read the English
const DU_ST = { late: ['يحتاج معالجة', 'bad'], ask: ['ينتظر إجابتك', 'wait'], soon: ['قريب أو ناقص', 'wait'], todo: ['لم يبدأ', 'info'], ok: ['مكتمل', 'ok'], na: ['لا ينطبق', ''] };
const duOn = () => has('owner', 'admin', 'hr', 'finance') || can('sales') || hrCan('hr_emp') || hrCan('hr_safety') || hrCan('hr_cdocs') || legalR();
const duV = v => v == null || v === '' ? '—' : typeof v === 'number' ? v.toLocaleString('en') : esc(duL(v));
const duSrc = r => r.u.map(s => `<a href="${esc(s[2])}" target="_blank" rel="noopener">${esc(duL(s))}</a>`).join(' · ');
const duLeft = d => { const n = Math.round((Date.parse(d) - Date.parse(today())) / 864e5); return n < 0 ? tr('مضى الموعد') : n === 0 ? tr('اليوم') : tr('الأيام الباقية') + ' ' + n; };

async function dutyNotifs(add, safe) {
  if (!duOn()) return;
  const s = await safe(db.rpc('duty_state', { p_company: S.cid, p_full: false })); if (!s) return;
  const l = DUTY.all(s, today()).filter(x => x.r.k !== 'incidents' && x.r.k !== 'breach' && x.r.k !== 'dsr' && x.r.k !== 'insurance');   // these have their own lines in the bell
  const late = l.filter(x => x.st === 'late'), near = []; l.forEach(x => x.dues.forEach(q => { const n = Math.round((Date.parse(q.d) - Date.parse(today())) / 864e5); if (x.st !== 'na' && n >= 0 && n <= 14) near.push([x, q]); }));
  if (late.length) add(tr('التزامات نظامية تحتاج معالجة') + ': ' + late.length, '#/duties?s=late', { hot: 1 });
  near.sort((a, b) => a[1].d < b[1].d ? -1 : 1).slice(0, 3).forEach(([x, q]) => add(duL(x.r.t) + (duL(q.t) ? ' · ' + duL(q.t) : '') + ' · ' + q.d, '#/duties?k=' + x.r.k));
}
// the warning when a non-Saudi is saved in an occupation reserved for Saudis (Article 36 of the regulation)
const dutyReserved = f => !f.saudi && [f.job, f.prof, f.iqama].some(t => t && DUTY.reserved(t));

VIEWS['#/duties'] = async (page, arg, q) => {
  q = q || new URLSearchParams();
  let src; try { src = await db.rpc('duty_state', { p_company: S.cid, p_full: true }); } catch (e) { page.innerHTML = `<div class="note">${esc(tr('هذه الصفحة للمالك ومديري الأقسام.'))}</div>`; return; }
  const day = today(), list = DUTY.all(src, day), n = DUTY.counts(list), emps = (src.areas.includes('hr') || src.areas.includes('safety')) ? await (isHR() || hrCan('hr_emp') ? employeesMap() : safetyPeople()).catch(() => ({})) : {};
  const st0 = q.get('s') || '', k0 = q.get('k') || '', f = { s: st0, a: q.get('a') || '', q: '' };
  const kpi = (k, v) => `<button type="button" class="card kpi" data-dus="${k}" aria-pressed="${f.s === k}" style="text-align:start;cursor:pointer;font:inherit;color:inherit"><span class="muted small">${esc(tr(DU_ST[k][0]))}</span><span class="v num ${k === 'late' && v ? 'bad' : ''}" style="display:block">${v || 0}</span></button>`;
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('الالتزامات النظامية'))}</h1><div class="muted">${esc(tr('ما يلزم منشأتك بالأنظمة، وأين وصلت فيه. وعد يحسب ويذكّرك، والإجراء تتمه أنت في المنصة الرسمية.'))}</div></div><div class="row"><button type="button" class="btn" id="dux">${esc(tr('تصدير وطباعة'))}</button></div></div>
    <div class="grid" style="margin-bottom:14px">${['late', 'ask', 'soon', 'ok', 'na'].map(k => kpi(k, n[k])).join('')}</div>
    <div class="row" style="gap:8px;flex-wrap:wrap;margin-bottom:12px"><input type="search" id="duq" placeholder="${esc(tr('ابحث في الالتزامات'))}" aria-label="${esc(tr('ابحث في الالتزامات'))}" autocomplete="off" style="max-width:320px">
      <select id="dua" aria-label="${esc(tr('القسم'))}" style="max-width:280px"><option value="">${esc(tr('كل الأقسام'))}</option>${src.areas.map(a => opt(a, duL(DUTY.AREAS[a]), f.a)).join('')}</select></div>
    <div id="dul"></div><p class="muted small">${esc(tr('للمساعدة وليس استشارة قانونية. النص الرسمي هو المرجع، وعد غير مرتبط بأي جهة حكومية.'))}</p>`;
  const box = $('#dul', page), openK = new Set(k0 ? [k0] : []);
  const due = x => x.dues.slice(0, 6).map(d => `<li><b class="num" style="white-space:nowrap">${fdate(d.d)}</b> ${esc(duL(d.t) || '')} <span class="badge ${d.d < day ? 'bad' : 'wait'}">${esc(duLeft(d.d))}</span></li>`).join('');
  const card = x => `<details class="card" data-du="${x.r.k}" style="margin-bottom:8px;padding:12px 16px"${openK.has(x.r.k) ? ' open' : ''}><summary style="cursor:pointer"><b>${esc(duL(x.r.t))}</b> <span class="badge ${DU_ST[x.st][1]}">${esc(tr(DU_ST[x.st][0]))}</span>${x.next && x.st !== 'na' ? ` <span class="muted small">${esc(tr('الموعد القادم'))} <span class="num">${fdate(x.next)}</span></span>` : ''}</summary><div data-dub="${x.r.k}"></div></details>`;
  const body = x => { const r = x.r, e = $(`[data-dub="${r.k}"]`, box); if (!e) return;
    e.innerHTML = `<p style="margin:10px 0 4px">${esc(duL(r.n))}</p>${r.p ? `<p class="small muted" style="margin:0 0 8px">${esc(duL(r.p))}</p>` : ''}
      ${x.facts.length ? `<div class="row small" style="gap:6px 18px;flex-wrap:wrap;margin-bottom:8px">${x.facts.map(t => `<span>${esc(duL(t.l))}: <b class="num ${t.bad && typeof t.v === 'number' && t.v > 0 ? 'bad' : ''}">${duV(t.v)}</b></span>`).join('')}</div>` : ''}
      ${x.dues.length ? `<ul class="small" style="margin:0 0 8px;padding-inline-start:18px">${due(x)}</ul>` : ''}
      ${r.breach ? `<details class="small" style="margin-bottom:8px"><summary>${esc(tr('ما يتضمنه البلاغ'))}</summary><ul style="padding-inline-start:18px">${DU_BREACH.map(t => `<li>${esc(duL(t))}</li>`).join('')}</ul></details>` : ''}
      ${(x.people || []).length ? `<details class="small" style="margin-bottom:8px" data-dup><summary>${esc(tr('عرض الأسماء'))} (<span class="num">${x.people.length}</span>)</summary><div></div></details>` : ''}
      ${(r.f || []).length ? `<form data-duf class="fg" style="margin-bottom:8px">${r.f.map(c => duField(c, x.raw[c[0]], src)).join('')}<div class="wide"><button class="btn pri sm">${esc(tr('حفظ الإجابات'))}</button></div></form>` : ''}
      ${r.check ? `<div data-duc></div>` : ''}${r.b ? `<div data-dut></div>` : ''}
      <div class="row" style="gap:8px;flex-wrap:wrap;margin-top:8px">${r.go && (r.go[0] !== '#/grc?t=pdpl' && r.go[0] !== '#/grc?t=cases' || tierOn('riyada')) ? `<a class="btn sm" href="${r.go[0]}">${esc(duL(r.go[1]))}</a>` : ''}${r.print ? `<button type="button" class="btn sm" data-dupr>${esc(tr('طباعة النموذج'))}</button>` : ''}${r.keep ? '' : ''}
        <button type="button" class="btn sm" data-duna>${esc(tr(x.na ? 'ينطبق علينا' : 'لا ينطبق علينا'))}</button></div>
      <p class="muted small" style="margin:8px 0 0">${esc(tr('المصدر'))}: ${duSrc(r)}${x.own.by ? ` · ${esc(tr('آخر تحديث'))}: <span class="num">${fdate(x.own.at)}</span> ${esc(uN(x.own.by))}` : ''}</p>`;
    const save = (state, data) => db.rpc('duty_save', { p_company: S.cid, p_rule: r.k, p_state: state, p_data: data });
    const ff = $('[data-duf]', e); if (ff) ff.onsubmit = ev => { ev.preventDefault(); const v = formData(ff), d = {}; r.f.forEach(c => { const z = c[2] === 'sites' ? $$('[data-site]', ff).filter(i => i.checked).map(i => i.dataset.site) : v[c[0]]; if (z !== '' && z != null) d[c[0]] = c[2] === 'num' ? +z : z; });
      busy($('button', ff), async () => { try { await save(x.own.state === 'na' ? 'open' : x.own.state || 'open', d); toast(tr('تم الحفظ')); redo(r.k); } catch (er) { toast(er.message); } }); };
    $('[data-duna]', e).onclick = ev => busy(ev.target, async () => { try { await save(x.na ? 'open' : 'na', x.raw); toast(tr('تم الحفظ')); redo(r.k); } catch (er) { toast(er.message); } });
    const pp = $('[data-dup]', e); if (pp) pp.ontoggle = () => { if (pp.open && !pp.dataset.on) { pp.dataset.on = 1; pp.querySelector('div').innerHTML = tbl(duPeople(r.k), x.people, { empty: 'لا نتيجة' }); } };
    const pr = $('[data-dupr]', e); if (pr) pr.onclick = () => dutyPrint(r.print, x);
    if (r.check) duCheck($('[data-duc]', e), x, d => save('open', d).then(() => { toast(tr('تم الحفظ')); redo(r.k); }).catch(er => toast(er.message)));
    if (r.b) duTable($('[data-dut]', e), x, emps, () => redo(r.k)); };
  const redo = k => { openK.add(k); const y = scrollY; VIEWS['#/duties'](page, arg, new URLSearchParams({ s: f.s, a: f.a, k })).then(() => scrollTo(0, y)); };
  const shown = () => { const k = arKey(f.q); return list.filter(x => (!f.s || x.st === f.s || (f.s === 'soon' && x.st === 'todo')) && (!f.a || x.r.a === f.a) && (!k || arKey(x.r.t.join(' ') + ' ' + x.r.n.join(' ') + ' ' + x.log.map(l => (l.name || '') + ' ' + (l.emp_name || '')).join(' ')).includes(k))); };
  const draw = () => { const l = shown(); box.innerHTML = l.map(card).join('') || `<p class="empty">${esc(tr('لا نتيجة'))}</p>`;
    $$('[data-du]', box).forEach(d => { const x = list.find(z => z.r.k === d.dataset.du), fill = () => { if (d.open && !d.dataset.on) { d.dataset.on = 1; body(x); } openK[d.open ? 'add' : 'delete'](x.r.k); }; d.ontoggle = fill; fill(); }); };
  draw();
  $('#duq', page).oninput = ev => { f.q = ev.target.value; draw(); }; $('#dua', page).onchange = ev => { f.a = ev.target.value; draw(); };
  $$('[data-dus]', page).forEach(b => b.onclick = () => { f.s = f.s === b.dataset.dus ? '' : b.dataset.dus; $$('[data-dus]', page).forEach(z => z.setAttribute('aria-pressed', z.dataset.dus === f.s)); draw(); });
  $('#dux', page).onclick = () => { const d = document.createElement('div'); d.innerHTML = tbl([{ t: 'الالتزام', h: x => esc(duL(x.r.t)) }, { t: 'القسم', h: x => esc(duL(DUTY.AREAS[x.r.a])) }, { t: 'الحالة', h: x => esc(tr(DU_ST[x.st][0])) },
      { t: 'منشأتك اليوم', h: x => x.facts.map(t => esc(duL(t.l)) + ': ' + duV(t.v)).join('، ') || '—' }, { t: 'الموعد القادم', h: x => fdate(x.next) }, { t: 'المصدر', h: x => duSrc(x.r) }], shown(), { page: false, search: false }); exportMenu(d, 'duties-' + day, tr('الالتزامات النظامية')); };
  if (k0) { const d = $(`[data-du="${CSS.escape(k0)}"]`, box); if (d) d.scrollIntoView({ block: 'start' }); }
};
const duPeople = k => [{ t: 'الموظف', h: p => p.id && (isHR() || hrCan('hr_emp')) ? `<a href="#/employees/${esc(p.id)}">${esc(uN(p.name))}</a> <span class="muted small num">${esc(p.no || '')}</span>` : esc(uN(p.name)) + ` <span class="muted small num">${esc(p.no || '')}</span>` }]
  .concat(k === 'saudi_jobs' ? [{ t: 'المسمى', h: p => esc(uT(p.job) || '—') }] : k === 'permit_job' ? [{ t: 'المسمى', h: p => esc(uT(p.job) || '—') }, { t: 'المهنة في الإقامة', h: p => esc(uT(p.job2) || '—') }]
    : k === 'insurance' ? [{ t: 'تاريخ المباشرة', h: p => fdate(p.hire) }] : k === 'night' ? [{ t: 'ليال', r: 1, k: 'nights' }, { t: 'ساعات الليل', r: 1, h: p => String(p.hours) }, { t: 'أشهر متصلة', r: 1, k: 'months' }, { t: 'راحة أقل من 12 ساعة', r: 1, k: 'short' }] : []);

// one question or box of a rule; the labels are the lib's own
function duField(c, v, src) {
  const [k, t, ty] = c, l = duL(t);
  if (ty === 'sel') return field(l, `<select name="${k}"><option value="">—</option>${(c[3] || []).map(o => opt(o[0], duL(o[1]), v == null ? '' : v)).join('')}</select>`);
  if (ty === 'sites') { const ss = (src.facts || {}).sites || [], on = new Set(v || []); return `<div class="wide"><div class="small">${esc(l)}</div>${ss.map(s => `<label class="row small" style="gap:8px;min-height:32px"><input type="checkbox" data-site="${esc(s.id)}"${on.has(s.id) ? ' checked' : ''} style="width:auto"> <span>${esc(uN(s.name))}</span></label>`).join('') || `<span class="muted small">${esc(tr('لا مواقع عمل مسجلة'))}</span>`}</div>`; }
  return field(l, inp(k, v, ty === 'date' ? 'type="date"' : ty === 'num' ? 'type="number" step="any" min="0"' : 'maxlength="200"'));
}
function duCheck(box, x, save) {
  box.innerHTML = tbl([{ t: 'البند', h: c => `<a href="${c[2]}">${esc(duL(c[1]))}</a>` }, { t: 'الحالة', h: c => `<select data-chk="${c[0]}" aria-label="${esc(duL(c[1]))}"><option value="">—</option>${opt('yes', tr('ملتزم'), x.raw['c_' + c[0]] || '')}${opt('no', tr('يحتاج معالجة'), x.raw['c_' + c[0]] || '')}${opt('na', tr('لا ينطبق'), x.raw['c_' + c[0]] || '')}</select>` }], DUTY.CHECK, { page: false, search: false })
    + `<button type="button" class="btn pri sm" data-chs>${esc(tr('حفظ الإجابات'))}</button>`;
  $('[data-chs]', box).onclick = ev => busy(ev.target, () => { const d = {}; $$('[data-chk]', box).forEach(s => { if (s.value) d['c_' + s.dataset.chk] = s.value; }); return save(d); });
}
// the register of a rule: open lines, closed ones folded in the same table
const duCell = (c, l, emps) => { const k = c[0], v = k === 'employee_id' ? l.emp_name || (emps[l.employee_id] || {}).full_name : ['name', 'ref', 'on_date', 'due_on'].includes(k) ? l[k] : l.data[k];
  if (v == null || v === '') return '—'; if (c[2] === 'date') return fdate(v); if (c[2] === 'sel') { const o = (c[4] || []).find(z => z[0] === v); return esc(o ? duL(o[1]) : v); } return c[2] === 'emp' ? esc(uN(v)) : esc(uT(String(v))); };
function duTable(box, x, emps, done) {
  const r = x.r, rows = x.log.slice().sort((a, b) => (!!a.closed_on - !!b.closed_on) || (a.on_date < b.on_date ? 1 : -1));
  box.innerHTML = `<div class="row" style="justify-content:space-between;gap:8px;flex-wrap:wrap"><b>${esc(duL(r.log))}</b><button type="button" class="btn sm" data-dun>+ ${esc(tr('إضافة'))}</button></div>`
    + tbl(r.b.map(c => ({ t: duL(c[1]), h: l => duCell(c, l, emps) })).concat(r.auto ? [{ t: 'الموعد', h: l => l.closed_on ? '—' : fdate(r.auto(l)) }] : [], [{ t: 'الحالة', h: l => l.closed_on ? `<span class="badge">${esc(tr('مغلق'))}</span>` : `<span class="badge ok">${esc(tr('قائم'))}</span>` },
      { t: '', h: l => `<button type="button" class="btn sm" data-duz="${esc(l.id)}">${esc(tr(l.closed_on ? 'إعادة الفتح' : 'إغلاق'))}</button>` }]), rows, { onRow: true, empty: 'لا سجلات بعد' });
  const form = l => { const v = l || { data: {} }, val = c => ['employee_id', 'name', 'ref', 'on_date', 'due_on'].includes(c[0]) ? v[c[0]] : v.data[c[0]];
    const staff = Object.values(emps).filter(e => !e.end_date || e.end_date >= today() || e.id === v.employee_id).sort((a, b) => String(a.emp_no).localeCompare(String(b.emp_no)));
    modal(duL(r.t), `<div class="fg">${r.b.map(c => { const rq = c[3] ? ' required' : ''; const z = val(c);
      return field(duL(c[1]), c[2] === 'emp' ? `<select name="employee_id"${rq}><option value="">—</option>${staff.map(e => opt(e.id, uN(e.full_name) + ' (' + e.emp_no + ')', z || '')).join('')}</select>`
        : c[2] === 'sel' ? `<select name="${c[0]}"${rq}><option value="">—</option>${c[4].map(o => opt(o[0], duL(o[1]), z || '')).join('')}</select>`
        : inp(c[0], z, (c[2] === 'date' ? `type="date"` : c[2] === 'month' ? 'type="month" dir="ltr"' : c[2] === 'num' ? 'type="number" step="any" min="0"' : 'maxlength="200"') + rq), c[2] === 'text' && c[0] === 'name' ? 'wide' : ''); }).join('')}</div>`,
    { onOk: async g => { const miss = r.b.find(c => c[3] && (g[c[0]] == null || g[c[0]] === '')); if (miss) throw new Error(tr('اكتب') + ' «' + duL(miss[1]) + '»');
      const o = { data: {} }; r.b.forEach(c => { const z = g[c[0]]; if (['employee_id', 'name', 'ref', 'on_date', 'due_on'].includes(c[0])) o[c[0]] = z || ''; else if (z !== '' && z != null) o.data[c[0]] = c[2] === 'num' ? +z : z; });
      await db.rpc('duty_log_save', { p_company: S.cid, p_rule: r.k, p_id: l ? l.id : null, p: o }); toast(tr('تم الحفظ')); done(); } }); };
  $('[data-dun]', box).onclick = () => form(null); bindRows(box, rows, form);
  $$('[data-duz]', box).forEach(b => b.onclick = ev => { ev.stopPropagation(); const l = rows.find(z => z.id === b.dataset.duz); busy(b, async () => { try { await db.rpc('duty_log_close', { p_id: l.id, p_closed: !l.closed_on }); done(); } catch (e) { toast(e.message); } }); });
}
// the forms to print: a start the company completes and its lawyer reads
function dutyPrint(k, x) {
  const t = DUTY_DOCS[k], co = S.company || {}, nm = LANG === 'en' ? co.name_en || co.name : co.name, d = x.d || {}, fill = s => esc(s).replace(/\{co\}/g, `<b>${esc(nm || '')}</b>`).replace(/\{contact\}/g, esc(uT(d.contact) || co.email || '................')).replace(/\{who\}/g, esc(uT(d.who) || '................')).replace(/\{date\}/g, esc(d.on || '................')).replace(/\{committee\}/g, esc(d.committee || '................'));
  const el = document.createElement('div'); el.innerHTML = t.p.map(s => Array.isArray(s[0]) ? `<h3 style="margin:5mm 0 1mm">${fill(duL(s[0]))}</h3>${s.slice(1).map(z => `<p style="margin:0 0 2mm">${fill(duL(z))}</p>`).join('')}` : `<p style="margin:0 0 2mm">${fill(duL(s))}</p>`).join('')
    + `<div style="display:flex;justify-content:space-between;margin-top:14mm"><div>${esc(tr('الاسم'))}: ____________</div><div>${esc(tr('التاريخ'))}: ____________</div><div>${esc(tr('التوقيع'))}: ____________</div></div>`;
  printBlock(el, duL(t.t));
}
