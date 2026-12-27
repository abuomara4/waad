'use strict';
/* ===== 0386: «من تصله التقارير» (#/reportto), the members of a department's chat and «محادثة جديدة». Pure logic: comms96pure.js.
   The chat page itself is extras5.js; report names and periods come from periodic.js. ===== */
const c96Nm = r => (LANG === 'en' && r.name_en) || uN(r.name || '—');
const c96Job = r => [(LANG === 'en' && r.job_en) || uN(r.job || ''), (LANG === 'en' && r.dept_en) || uN(r.dept || '')].filter(Boolean).join(' · ');
// a list of people searched on the server: load(q, offset) → {total, rows}; row(r) = the end of its line. Used by every picker of this file.
async function c96People(box, load, row, { ph = 'ابحث بالاسم أو المسمى أو القسم', group = true, empty = 'لا توجد نتائج', bind } = {}) {
  let q = '', rows = [], total = 0, turn = 0, t = 0;
  box.innerHTML = `<input type="search" class="c96q" placeholder="${esc(tr(ph))}" aria-label="${esc(tr(ph))}" autocomplete="off"><div class="c96l" role="list" aria-live="polite"></div>`;
  const l = $('.c96l', box);
  const draw = () => { let g = null; l.innerHTML = rows.map((r, i) => { const d = (LANG === 'en' && r.dept_en) || uN(r.dept || ''), h = group && d !== g ? `<div class="c96g">${esc(d || tr('بلا قسم'))}</div>` : ''; g = d;
    return `${h}<div class="c96r" role="listitem"><span><b data-nt>${esc(c96Nm(r))}</b><span class="small muted">${esc(c96Job(r))}</span></span><span class="c96a">${row(r, i)}</span></div>`; }).join('')
    + (rows.length ? rows.length < total ? `<button type="button" class="btn sm c96more">${esc(tr('عرض المزيد'))} (${total - rows.length})</button>` : '' : `<p class="small muted">${esc(tr(empty))}</p>`);
    if ($('.c96more', l)) $('.c96more', l).onclick = () => get(rows.length); if (bind) bind(l, rows); };
  const get = async (off = 0) => { const my = ++turn; try { const r = await load(q, off); if (my !== turn) return; total = r.total; rows = off ? rows.concat(r.rows) : r.rows; draw(); } catch (e) { if (my === turn) l.innerHTML = `<div class="err">${esc(e.message)}</div>`; } };
  $('.c96q', box).oninput = e => { q = e.target.value.trim(); clearTimeout(t); t = setTimeout(() => get(0), 250); };
  $('.c96q', box).onkeydown = e => { if (e.key === 'Enter') { e.preventDefault(); clearTimeout(t); get(0); } };
  await get(0); return { again: () => get(0) };
}

/* ---------------- 1. who gets the reports ---------------- */
VIEWS['#/reportto'] = async page => {
  if (!S.premium) { page.innerHTML = premiumNote('تقارير الإدارة بالإيميل (من اليومي إلى السنوي) وإرسالها للمديرين متاحة في باقة «ريادة».'); return; }
  c96Usual.clear();
  const [own, deps, brs] = await Promise.all([db.rpc('report_own_depts', { p_company: S.cid }).catch(() => []), db.get('departments', { company_id: 'eq.' + S.cid, order: 'name', select: 'id,name,name_en' }).catch(() => []), db.get('branches', { company_id: 'eq.' + S.cid, order: 'code', select: 'id,code,name,name_en' }).catch(() => [])]);
  const cx = { own: own || [], deps, brs }, SEC = c96Secs(cx), sep = xT('، ', ', '), ttl = (arr, src) => arr.map(k => tr((src.find(x => x[0] === k) || [k, k])[1])).join(sep), nm = id => { const x = deps.find(z => z.id === id) || brs.find(z => z.id === id); return x ? c96Nm(x) : ''; };
  let q = '', rows = [], total = 0, all = 0, turn = 0;
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('من تصله التقارير'))}</h1><div class="muted">${esc(tr('اختر الشخص، والإدارات التي يصله تقريرها، وموعد كل تقرير. يصله ملف PDF على بريده بما اخترته فقط.'))}</div></div>
      <div class="row" style="gap:6px;flex-wrap:wrap"><a class="btn" href="#/rptsent">${esc(tr('التقارير المرسلة'))}</a><button type="button" class="btn pri" id="rtadd">${esc(tr('+ أضف شخصا'))}</button></div></div>
    <div class="card"><p class="small muted" style="margin-top:0">${esc(tr('المالك يصله التقرير الكامل، ومواعيده في'))} <a href="#/settings">${esc(tr('إعدادات المنشأة'))}</a>.</p>
      <input type="search" id="rtq" placeholder="${esc(tr('ابحث بالاسم أو المسمى أو القسم'))}" aria-label="${esc(tr('ابحث بالاسم أو المسمى أو القسم'))}" autocomplete="off"><div id="rtl" aria-live="polite" style="margin-top:8px"></div></div>
    <div class="card" id="rtdep"></div>`;
  const row = r => `<tr><td data-l="${esc(tr('الشخص'))}"><div><b data-nt>${esc(c96Nm(r))}</b><div class="small muted">${esc(c96Job(r) || tr(ROLES[r.role] || r.role))}</div>${r.mail ? '' : `<div class="small bad">${esc(tr('لا يوجد بريد'))}</div>`}</div></td>
      <td data-l="${esc(tr('ما يصله ومتى'))}"><div class="c96w">${C96.groups(r.plan).map(g => `<div class="small"><b>${esc(ttl(g.kinds, RPT_KS))}</b>: ${esc(ttl(g.secs, SEC))}</div>`).join('')}${r.dept_id || r.branch_id ? `<div class="small muted">${esc([r.dept_id && tr('القسم') + ': ' + nm(r.dept_id), r.branch_id && tr('الفرع') + ': ' + nm(r.branch_id)].filter(Boolean).join(' · '))}</div>` : ''}</div></td>
      <td data-l="${esc(tr('آخر إرسال'))}" class="small">${r.last ? fdt(r.last) : '—'}</td>
      <td><div class="row" style="gap:6px;flex-wrap:wrap"><button type="button" class="btn sm" data-rte="${r.user_id}">${esc(tr('تعديل'))}</button><button type="button" class="btn sm" data-rtt="${r.user_id}"${r.mail ? '' : ' disabled'}>${esc(tr('أرسل له الآن'))}</button></div></td></tr>`;
  const draw = () => { const l = $('#rtl', page); if (!l) return;
    l.innerHTML = rows.length ? `<div class="tw tcards"><table id="rtt"><thead><tr><th>${esc(tr('الشخص'))}</th><th>${esc(tr('ما يصله ومتى'))}</th><th>${esc(tr('آخر إرسال'))}</th><th></th></tr></thead><tbody>${rows.map(row).join('')}</tbody></table></div>${rows.length < total ? `<button type="button" class="btn sm" id="rtm" style="margin-top:8px">${esc(tr('عرض المزيد'))} (${total - rows.length})</button>` : ''}`
      : `<p class="muted">${esc(tr(all ? 'لا توجد نتائج' : 'لا يوجد مستلمون بعد: التقارير تصل للمالك فقط.'))}</p>`;
    $$('[data-rte]', l).forEach(b => b.onclick = () => c96Edit(b.dataset.rte, cx, again)); $$('[data-rtt]', l).forEach(b => b.onclick = () => c96Try(rows.find(r => r.user_id === b.dataset.rtt)));
    if ($('#rtm', l)) $('#rtm', l).onclick = () => get(rows.length); };
  const get = async (off = 0) => { const my = ++turn, r = await db.rpc('report_to_list', { p_company: S.cid, p_q: q || null, p_offset: off }); if (my !== turn) return; total = r.total; all = r.all; rows = off ? rows.concat(r.rows) : r.rows; draw(); };
  const again = () => { get(0).catch(e => toast(e.message)); recipientsBox($('#rtdep', page)); };
  let t = 0; $('#rtq', page).oninput = e => { q = e.target.value.trim(); clearTimeout(t); t = setTimeout(() => get(0).catch(x => toast(x.message)), 250); };
  $('#rtadd', page).onclick = () => c96Add(cx, again);
  $('#rtdep', page).onsaved = () => get(0).catch(x => toast(x.message));
  await get(0); recipientsBox($('#rtdep', page));
};
// the departments a person may be sent: the company's own beside the built-in ones, only those of open modules
const c96Secs = cx => [...RPT_SEC, ...cx.own.map(o => [o.k, c96Nm(o)])].filter(([k]) => !RPT_MOD[k] || modOn(RPT_MOD[k]));
function c96Add(cx, done) {
  const d = modal(tr('أضف شخصا'), '<div id="rtp"></div>', {});
  c96People($('#rtp', d), async q => { const r = await db.rpc('report_to_pick', { p_company: S.cid, p_q: q || null }); return { total: r.rows.length, rows: r.rows }; },
    r => `<button type="button" class="btn sm${r.has ? '' : ' pri'}" data-rtu="${r.user_id}">${esc(tr(r.has ? 'تعديل' : 'اختيار'))}</button>`,
    { group: false, bind: l => $$('[data-rtu]', l).forEach(b => b.onclick = () => { d.close(); c96Edit(b.dataset.rtu, cx, done); }) });
}
// before saving (owner's decision 2026-12-27: warn, and allow): the one warning of this screen. depts and people are names; ok = already ticked
const c96Warn = (depts, people, ok) => depts.length ? `<div class="note warn" id="rtwarn" role="status"><b>${esc(tr('بيشوف أرقام'))}: ${esc(depts.join(xT('، ', ', ')))}</b>${people ? `<div data-nt>${esc(people.join(xT('، ', ', ')))}</div>` : ''}<div class="small">${esc(tr('الدور في وعد لا يعرض هذه الأرقام عادة. ستصل بالبريد خارج النظام، وتُفتح تقارير هذه الإدارات داخل النظام أيضا ولأي فترة، والقرار لك.'))}</div>
      <label class="row small" style="gap:6px;margin-top:6px"><input type="checkbox" id="rtok" style="width:auto"${ok ? ' checked' : ''}> ${esc(tr('أعرف ذلك وأريد إرسالها'))}</label></div>` : '';
function c96Agree(d) { if (!$('#rtwarn', d) || $('#rtok', d).checked) return; $('#rtwarn', d).scrollIntoView({ block: 'center' }); throw new Error(tr('أكد أولا أنك تريد إرسال أرقام خارج عمله المعتاد')); }
// is this department outside the person's work? asked of the server once for each person
const c96Usual = new Map();
async function c96Outside(user, section) { const k = S.cid + user; if (!c96Usual.has(k)) c96Usual.set(k, await db.rpc('report_to_person', { p_company: S.cid, p_user: user })); return C96.outside({ [section]: ['week'] }, c96Usual.get(k).usual).length > 0; }
// one person: the departments, the periods (one set for all, or a set for each), the warning, stop
async function c96Edit(user, cx, done) {
  let r; try { r = await db.rpc('report_to_person', { p_company: S.cid, p_user: user }); } catch (e) { toast(e.message); return; }
  const SEC = c96Secs(cx), nameOf = k => tr((SEC.find(x => x[0] === k) || RPT_SEC.find(x => x[0] === k) || [k, k])[1]), saved = r.active ? r.plan : {}, brL = r.branches || [];
  const pre = C96.SETS.find(x => x[0] === C96.setFor(r.roles)), okSec = k => SEC.some(x => x[0] === k);
  let plan = {}, base = ['week', 'month'], each = false;
  if (r.active) { plan = JSON.parse(JSON.stringify(r.plan)); each = C96.mixed(plan); base = C96.allKinds(plan); } else if (pre) pre[2].filter(okSec).forEach(k => { plan[k] = [...base]; });
  const chips = (attr, ks, lab) => `<span class="c96k" role="group" aria-label="${esc(lab)}">${RPT_KS.map(([k, t]) => `<label class="c96c"><input type="checkbox" ${attr} value="${k}"${ks.includes(k) ? ' checked' : ''}> <span>${esc(tr(t))}</span></label>`).join('')}</span>`;
  const d = modal(tr('تقارير') + ' · ' + uN(r.name), `<div class="small muted">${esc(tr(ROLES[r.role] || r.role))}${r.mail ? ' · <span dir="ltr">' + esc(r.mail) + '</span>' : ''}</div>${r.mail ? '' : `<div class="err">${esc(tr('لا يوجد بريد لهذا المستخدم: أضف بريده في ملف الموظف ليصله التقرير.'))}</div>`}
    <h4 style="margin:12px 0 6px">${esc(tr('مجموعات جاهزة'))}</h4><div>${C96.SETS.filter(x => x[2].some(okSec)).map(x => `<button type="button" class="chip" data-rtset="${x[0]}">${esc(tr(x[1]))}</button>`).join('')}</div>
    <h4 style="margin:12px 0 6px">${esc(tr('مواعيد الوصول'))}</h4><div id="rtb">${chips('data-rtb', base, tr('مواعيد الوصول'))}</div>
    <label class="row small" style="gap:6px;margin-top:6px"><input type="checkbox" id="rteach" style="width:auto"${each ? ' checked' : ''}> ${esc(tr('موعد مختلف لكل إدارة'))}</label>
    <h4 style="margin:12px 0 6px">${esc(tr('الإدارات التي يصله تقريرها'))}</h4><input type="search" id="rtsq" placeholder="${esc(tr('ابحث باسم الإدارة'))}" aria-label="${esc(tr('ابحث باسم الإدارة'))}" autocomplete="off"><div id="rts" style="margin-top:6px"></div>
    <div id="rtw"></div>
    <div class="fg">${cx.deps.length ? field('قسمه (أرقام الموظفين والحضور لقسمه فقط)', `<select id="rcpd"><option value="">${esc(tr('كل الأقسام'))}</option>${cx.deps.map(x => opt(x.id, c96Nm(x), r.dept_id || (r.active ? '' : r.heads || ''))).join('')}</select>`) : ''}
      ${cx.brs.length ? field('فرعه', `<select id="rcpb">${brL.length ? '' : `<option value="">${esc(tr('كل الفروع'))}</option>`}${cx.brs.filter(x => !brL.length || brL.includes(x.id)).map(x => opt(x.id, x.code + ' · ' + c96Nm(x), r.branch_id || '')).join('')}</select>`) : ''}</div>
    ${brL.length ? `<p class="small muted">${esc(tr('هذا المستخدم مقيد بفروعه: يصله تقرير فرعه فقط.'))}</p>` : ''}
    ${r.active ? `<label class="row small" style="gap:6px;margin-top:8px"><input type="checkbox" id="rcpoff" style="width:auto"> ${esc(tr('إيقاف إرسال التقارير له'))}</label>` : ''}`, { wide: true, onOk: async () => {
      if ($('#rcpoff', d) && $('#rcpoff', d).checked) { await db.rpc('report_to_stop', { p_company: S.cid, p_user: user }); toast(tr('تم الحفظ')); done(); return; }
      const b = C96.bad(plan); if (b) throw new Error(tr(b === 'none' ? 'اختر إدارة واحدة على الأقل' : 'اختر موعدا واحدا على الأقل لكل إدارة'));
      c96Agree(d);
      await db.rpc('report_to_save', { p_company: S.cid, p_user: user, p_plan: plan, p_dept: ($('#rcpd', d) || {}).value || null, p_branch: ($('#rcpb', d) || {}).value || null }); toast(tr('تم الحفظ')); done(); } });
  const warn = () => { const o = C96.toAgree(plan, r.usual, saved), was = ($('#rtok', d) || {}).checked && $('#rtw', d).dataset.o === o.join(); $('#rtw', d).dataset.o = o.join();
    $('#rtw', d).innerHTML = c96Warn(o.map(k => k === 'exec' ? tr('كل الإدارات') : nameOf(k)), null, was); };
  const draw = () => { const w = $('#rtsq', d).value; $('#rtb', d).hidden = each;
    $('#rts', d).innerHTML = SEC.filter(([k, t]) => arHit([t, tr(t)], w)).map(([k, t]) => { const on = !!plan[k];
      return `<div class="c96s"><label class="row small" style="gap:8px"><input type="checkbox" data-rs2="${k}" style="width:auto"${on ? ' checked' : ''}> <b>${esc(tr(t))}</b>${k === 'exec' ? ` <span class="muted">${esc(tr('التقرير الكامل بكل الإدارات'))}</span>` : !on && C96.carried(plan, k) ? ` <span class="muted">${esc(tr(C96.UNDER[k] === 'fin' ? 'ضمن تقرير المالية' : 'ضمن تقرير الموارد البشرية'))}</span>` : ''}</label>${on && each ? chips('data-rtk="' + k + '"', plan[k], tr(t)) : ''}</div>`; }).join('') || `<p class="small muted">${esc(tr('لا توجد نتائج'))}</p>`;
    $$('[data-rs2]', d).forEach(x => x.onchange = () => { if (x.checked) plan[x.dataset.rs2] = [...base]; else delete plan[x.dataset.rs2]; draw(); });
    $$('[data-rtk]', d).forEach(x => x.onchange = () => { const k = x.dataset.rtk; plan[k] = C96.order($$(`[data-rtk="${k}"]`, d).filter(z => z.checked).map(z => z.value)); warn(); });
    warn(); };
  $$('[data-rtb]', d).forEach(x => x.onchange = () => { base = $$('[data-rtb]', d).filter(z => z.checked).map(z => z.value); Object.keys(plan).forEach(k => { plan[k] = [...base]; }); });
  $('#rteach', d).onchange = e => { each = e.target.checked; if (!each) { base = C96.allKinds(plan).length ? C96.allKinds(plan) : base; $$('[data-rtb]', d).forEach(z => { z.checked = base.includes(z.value); }); Object.keys(plan).forEach(k => { plan[k] = [...base]; }); } draw(); };
  $$('[data-rtset]', d).forEach(b => b.onclick = () => { const s = C96.SETS.find(x => x[0] === b.dataset.rtset); plan = {}; s[2].filter(okSec).forEach(k => { plan[k] = [...base]; }); draw(); });
  $('#rtsq', d).oninput = draw; $('#rtsq', d).onkeydown = e => { if (e.key === 'Enter') e.preventDefault(); }; draw();
}
function c96Try(r) {
  const ks = C96.allKinds(r.plan);
  modal(tr('أرسل له الآن'), `<p class="small" style="margin-top:0">${esc(tr('تصل نسخة تجربة على بريد'))} <b data-nt>${esc(c96Nm(r))}</b> ${esc(tr('بما يصله في الموعد الذي تختاره، عن آخر فترة منتهية.'))}</p>${field('التقرير', `<select name="k">${ks.map(k => opt(k, tr(RPT_KS.find(x => x[0] === k)[1]))).join('')}</select>`)}`, { ok: 'إرسال', onOk: async f => {
    await db.rpc('report_to_try', { p_company: S.cid, p_user: r.user_id, p_kind: f.k }); toast(tr('تصله النسخة خلال 10 دقائق تقريبا')); } });
}

/* ---------------- 2. the members of a department's room ---------------- */
const C96_ST = { out: ['خارج المحادثة', 'bad'], ro: ['يقرأ فقط', 'wait'], guest: ['ضيف', 'info'], guest_ro: ['ضيف يقرأ فقط', 'wait'] };
// what the room is told: who did it, what, to whom
function c96Log(x) {
  const who = `<b data-nt>${esc(uN(x.who || '—'))}</b>`, by = x.by ? `<b data-nt>${esc(uN(x.by))}</b>` : '';
  const T = { add: ['أضاف', 'إلى المحادثة'], add_ro: ['أضاف', 'إلى المحادثة للقراءة فقط'], out: ['أزال', 'من المحادثة'], back: ['أعاد', 'إلى المحادثة'], back_ro: ['أعاد', 'إلى المحادثة للقراءة فقط'], read: ['جعل', 'للقراءة فقط'], write: ['أعاد الكتابة إلى', ''] }[x.what];
  const body = x.what === 'left' ? `${esc(tr('غادر المحادثة'))}: ${who}` : !by ? `${esc(tr('انضم إلى المحادثة'))}: ${who}` : `${by} ${esc(tr(T[0]))} ${who} ${esc(T[1] ? tr(T[1]) : '')}`;
  return `<div class="c96ev small muted">${body} · ${x5Time(x.at)}</div>`;
}
function c96Members(channel, title, done) {
  const d = modal(tr('أعضاء محادثة القسم') + (title ? ' · ' + title : ''), `<div id="cmh" class="small muted"></div><div id="cml"></div>`, { wide: true }); let changed = false;
  d.addEventListener('close', () => { if (changed && done) done(); }, { once: true });
  const act = r => { const b = (m, t, c = '') => `<button type="button" class="btn sm ${c}" data-cmu="${r.user_id}" data-cmm="${m}">${esc(tr(t))}</button>`, me = r.user_id === S.session.user.id;
    if (r.head || (r.top && !me && (r.st === 'in' || r.st === 'guest'))) return '';
    return { in: b('ro', 'قراءة فقط') + b('out', 'إخراج'), ro: b('in', 'السماح بالكتابة') + b('out', 'إخراج'), out: b('in', 'إعادته', 'pri'), guest: (r.top ? '' : b('guest_ro', 'قراءة فقط')) + b('gone', me ? 'مغادرة' : 'إزالة'), guest_ro: b('guest', 'السماح بالكتابة') + b('gone', 'إزالة') }[r.st] || ''; };
  let boss = false;
  c96People($('#cml', d), async (q, off) => { const r = await db.rpc('chat_room_members', { p_channel: channel, p_q: q || null, p_offset: off }); boss = r.boss;
      $('#cmh', d).innerHTML = `<p style="margin:0 0 6px">${esc(tr('في المحادثة'))} <b class="num">${r.in}</b> · ${esc(tr('الضيوف'))} <b class="num">${r.guests}</b>${r.out ? ` · ${esc(tr('خارجها'))} <b class="num">${r.out}</b>` : ''}${r.noacc ? ` · ${esc(tr('بلا حساب في وعد'))} <b class="num">${r.noacc}</b>` : ''}</p>
        <p style="margin:0 0 8px">${esc(tr('أعضاؤها موظفو القسم ومديره حسب الهيكل، ويطّلع عليها مالك المنشأة.'))} ${boss ? esc(tr('كل تغيير هنا يظهر لأعضاء المحادثة باسم من أجراه. الضيف يقرأ من وقت إضافته فقط، ومحادثة فريق المدير منفصلة عن هذه.')) : ''}</p>${boss ? `<button type="button" class="btn sm pri" id="cmadd" style="margin-bottom:8px">${esc(tr('+ أضف ضيفا'))}</button>` : ''}`;
      if ($('#cmadd', d)) $('#cmadd', d).onclick = () => c96Guest(channel, title, () => { if (done) done(); c96Members(channel, title, done); }); return r; },
    r => `${r.head ? `<span class="badge">${esc(tr('مدير القسم'))}</span>` : r.top ? `<span class="badge">${esc(tr(r.st === 'in' ? 'إدارة النظام' : 'المالك أو مدير النظام'))}</span>` : ''}${C96_ST[r.st] ? ` <span class="badge ${C96_ST[r.st][1]}" title="${esc(tr('منذ') + ' ' + saT(r.since) + (r.by ? ' · ' + r.by : ''))}">${esc(tr(C96_ST[r.st][0]))}</span>` : ''} ${boss ? act(r) : ''}`,
    { group: false, bind: l => $$('[data-cmu]', l).forEach(b => b.onclick = async () => { try { await busy(b, () => db.rpc('chat_room_set', { p_channel: channel, p_user: b.dataset.cmu, p_mode: b.dataset.cmm })); changed = true; toast(tr('تم الحفظ')); const s = $('.c96q', d); s.dispatchEvent(new Event('input')); } catch (e) { toast(e.message); } }) });
}
function c96Guest(channel, title, done) {
  const d = modal(tr('+ أضف ضيفا') + (title ? ' · ' + title : ''), `<p class="small muted" style="margin-top:0">${esc(tr('مدير قسم آخر أو المالك أو أي موظف من خارج القسم. يقرأ ما يُكتب بعد إضافته فقط، وتقدر تزيله متى شئت.'))}</p>
    <label class="row small" style="gap:6px;margin-bottom:6px"><input type="checkbox" id="cgro" style="width:auto"> ${esc(tr('للقراءة فقط'))}</label><div id="cgl"></div>`, {});
  c96People($('#cgl', d), (q, off) => db.rpc('chat_pick', { p_company: S.cid, p_scope: 'all', p_q: q || null, p_offset: off, p_channel: channel }), r => c96Tags(r) + `<button type="button" class="btn sm pri" data-cga="${r.user_id}">${esc(tr('إضافة'))}</button>`,
    { bind: l => $$('[data-cga]', l).forEach(b => b.onclick = async () => { try { await busy(b, () => db.rpc('chat_room_set', { p_channel: channel, p_user: b.dataset.cga, p_mode: $('#cgro', d).checked ? 'guest_ro' : 'guest' })); toast(tr('تمت الإضافة')); d.close(); done(); } catch (e) { toast(e.message); } }) });
}
const c96Tags = r => r.owner ? `<span class="badge info">${esc(tr('المالك'))}</span> ` : r.head ? `<span class="badge">${esc(tr('مدير قسم'))}</span> ` : '';
// every department's room, for the owner and the admins
async function c96Rooms(done) {
  const rooms = await db.rpc('chat_dept_rooms', { p_company: S.cid }), d = modal(tr('محادثات الأقسام'), `<input type="search" id="crq" placeholder="${esc(tr('ابحث باسم القسم أو مديره'))}" aria-label="${esc(tr('ابحث باسم القسم أو مديره'))}" autocomplete="off"><div id="crl" class="c96l"></div>`, { wide: true });
  const open = async (dept, fn) => { try { fn(await db.rpc('chat_dept_open', { p_company: S.cid, p_dept: dept })); } catch (e) { toast(e.message); } };
  const draw = () => { const w = $('#crq', d).value, hit = rooms.filter(r => arHit([r.name, r.name_en, r.head, r.head_en], w));
    $('#crl', d).innerHTML = hit.map(r => `<div class="c96r"><span><b>${esc(c96Nm(r))}</b><span class="small muted">${esc(r.head ? tr('مديره') + ': ' + ((LANG === 'en' && r.head_en) || uN(r.head)) : tr('بلا مدير'))} · ${esc(tr('الأعضاء'))} <span class="num">${r.n}</span>${r.guests ? ` · ${esc(tr('الضيوف'))} <span class="num">${r.guests}</span>` : ''}</span></span>
      <span class="c96a">${r.place || (has('owner') && !r.channel) ? `<button type="button" class="btn sm pri" data-cro="${r.dept}">${esc(tr('فتح'))}${r.new ? ` (${r.new})` : ''}</button>` : ''}<button type="button" class="btn sm" data-crm="${r.dept}">${esc(tr('الأعضاء'))}</button></span></div>`).join('') || `<p class="small muted">${esc(tr('لا توجد نتائج'))}</p>`;
    $$('[data-cro]', d).forEach(b => b.onclick = () => open(b.dataset.cro, id => { d.close(); c96Go(id); })); $$('[data-crm]', d).forEach(b => b.onclick = () => open(b.dataset.crm, id => c96Members(id, c96Nm(rooms.find(r => r.dept === b.dataset.crm)), done))); };
  $('#crq', d).oninput = draw; $('#crq', d).onkeydown = e => { if (e.key === 'Enter') e.preventDefault(); }; draw();
}
// opens a conversation, also when the address is already the same one
const c96Go = id => { const h = '#/chat?c=' + id; if (location.hash === h) route(); else location.hash = h; };

/* ---------------- 3. a new conversation: a manager's four choices; everybody else: my manager, my department, a colleague ---------------- */
async function c96New() {
  let i; try { i = await db.rpc('chat_new_info', { p_company: S.cid }); } catch (e) { toast(e.message); return; }
  const mgr = i.heads.length > 0 || i.team || i.top, c = (k, t, h, off) => `<button type="button" class="c96b" data-cn="${k}"${off ? ' disabled' : ''}><b>${esc(tr(t))}</b><span class="small muted">${h}</span></button>`, room = x => x.map(z => c96Nm(z)).join(xT('، ', ', '));
  const opts = mgr ? [i.heads.length ? c('dept', 'القسم كامل', esc(room(i.heads))) : i.top ? c('rooms', 'القسم كامل', esc(tr('اختر القسم'))) : i.dept ? c('mine', 'قسمي', esc(room([i.dept])), i.dept.out) : '',
      i.team ? c('team', 'موظف من قسمي', esc(tr('محادثة خاصة بينكما'))) : c('all', 'موظف', esc(tr('محادثة خاصة بينكما'))), c('heads', i.heads.length ? 'مدير قسم آخر' : 'مدير قسم', esc(tr('محادثة خاصة بينكما'))), i.owner ? '' : c('owner', 'المدير العام (المالك)', esc(tr('محادثة خاصة بينكما')))]
    : [i.manager ? c('boss', 'مديري', `<span data-nt>${esc(c96Nm(i.manager))}</span>${i.manager.user_id ? '' : ' · ' + esc(tr('بلا حساب في وعد'))}`, !i.manager.user_id) : '', i.dept ? c('mine', 'قسمي', esc(room([i.dept])) + (i.dept.out ? ' · ' + esc(tr('لست من أعضائها الآن')) : ''), i.dept.out) : '', c('all', 'زميل', esc(tr('محادثة خاصة بينكما')))];
  const d = modal(tr('محادثة جديدة'), `<div class="c96o">${opts.join('')}</div>${mgr && i.team ? `<p class="small" style="margin:10px 0 0"><a href="#" data-cn="all">${esc(tr('زميل آخر في المنشأة'))}</a></p>` : ''}<div id="cnl" style="margin-top:10px"></div><p class="small muted">${esc(tr('المحادثة الخاصة لا يراها إلا طرفاها، ومحادثة القسم يراها أعضاؤها ومالك المنشأة.'))}</p>`, { wide: true });
  const go_ = async fn => { try { const id = await fn(); d.close(); c96Go(id); } catch (e) { toast(e.message); } }, dm = u => go_(() => db.rpc('chat_dm', { p_company: S.cid, p_user: u })), dept = id => go_(() => db.rpc('chat_dept_open', { p_company: S.cid, p_dept: id }));
  const pick = scope => { d.style.width = ''; c96People($('#cnl', d), (q, off) => db.rpc('chat_pick', { p_company: S.cid, p_scope: scope, p_q: q || null, p_offset: off }), r => c96Tags(r) + `<button type="button" class="btn sm pri" data-cnu="${r.user_id}">${esc(tr('مراسلة'))}</button>`, { bind: l => $$('[data-cnu]', l).forEach(b => b.onclick = () => dm(b.dataset.cnu)) }); };
  $$('[data-cn]', d).forEach(b => b.onclick = e => { e.preventDefault(); const k = b.dataset.cn; $$('.c96b', d).forEach(x => x.classList.toggle('on', x === b));
    if (k === 'boss') return dm(i.manager.user_id); if (k === 'mine') return dept(i.dept.dept); if (k === 'rooms') { d.close(); return c96Rooms(); }
    if (k === 'dept') { if (i.heads.length === 1) return dept(i.heads[0].dept); $('#cnl', d).innerHTML = i.heads.map(h => `<button type="button" class="btn" data-cnd="${h.dept}" style="margin:3px">${esc(c96Nm(h))}</button>`).join(''); $$('[data-cnd]', d).forEach(x => x.onclick = () => dept(x.dataset.cnd)); return; }
    pick(k); });
}
// a word in the open conversation; the click shows it among its messages
function c96Find(channel, names, jump) {
  const d = modal(tr('بحث في المحادثة'), `<input type="search" id="cfq" placeholder="${esc(tr('اكتب كلمة من الرسالة'))}" aria-label="${esc(tr('اكتب كلمة من الرسالة'))}" autocomplete="off"><div id="cfl" class="c96l" aria-live="polite"></div>`, {}); let t = 0, turn = 0, rows = [];
  const get = async before => { const q = $('#cfq', d).value.trim(), my = ++turn, l = $('#cfl', d); if (q.length < 2) { l.innerHTML = ''; return; }
    try { const r = await db.rpc('chat_search', { p_channel: channel, p_q: q, p_before: before || null }); if (my !== turn) return; rows = before ? rows.concat(r) : r;
      l.innerHTML = rows.map(m => `<button type="button" class="c96f" data-cf="${m.id}"><span class="small muted"><b data-nt>${esc(uN(names[m.user_id] || '—'))}</b> · ${x5Time(m.at)}</span><span data-nt>${esc(uT(m.body))}</span></button>`).join('') + (r.length === 50 ? `<button type="button" class="btn sm" id="cfm">${esc(tr('عرض المزيد'))}</button>` : '') || `<p class="small muted">${esc(tr('لا توجد نتائج'))}</p>`;
      $$('[data-cf]', l).forEach(b => b.onclick = () => { d.close(); jump(+b.dataset.cf); }); if ($('#cfm', l)) $('#cfm', l).onclick = () => get(rows[rows.length - 1].id); } catch (e) { l.innerHTML = `<div class="err">${esc(e.message)}</div>`; } };
  $('#cfq', d).oninput = () => { clearTimeout(t); t = setTimeout(() => get(), 250); }; $('#cfq', d).onkeydown = e => { if (e.key === 'Enter') { e.preventDefault(); clearTimeout(t); get(); } };
}
