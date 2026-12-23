'use strict';
/* ===== 0328 «غير موجودة» HR part C: the menu entries and the employee's home summary =====
   The screens load on their first visit (hrnew_c.js: build.py LAZY_VIEWS). */

// the menu (core.js calls it in the HR group, the HR delegates' group, «فريقي» and «خدماتي»)
function hrncNav(it, who) {
  const push = (...xs) => xs.forEach(x => { if (!it.some(y => y.h === x.h)) it.push(x); });
  const p = k => !!(S.perms && S.perms.has(k));
  if (who === 'emp') { if (S.emp) push({ h: '#/teammsg', t: isMgr() ? 'رسائل فريقي ومديري' : 'رسائلي مع مديري', pill: NAVC.tmsg }); return; }
  if (who === 'mgr') { push({ h: '#/teamtoday', t: 'فريقي اليوم' }, { h: '#/myteam', t: 'فريقي كله (المباشر وغير المباشر)' }, { h: '#/teamroster', t: 'ورديات فريقي' }, { h: '#/teamdev', t: 'تدريب فريقي ومستنداته' }); return; }
  if (who === 'del') { if (p('hr_safety') || p('hr_emp')) push({ h: '#/safety', t: 'السلامة المهنية' }, { h: '#/safetykpi', t: 'مؤشرات السلامة والتوعية' }, { h: '#/safetyinsp', t: 'جولات التفتيش على السلامة' }); return; }
  if (!isHR()) return;
  push({ h: '#/safetyinsp', t: 'جولات التفتيش على السلامة' });
  // «ابدأ هنا» first in the HR group
  const at = it.map(x => x.g).lastIndexOf('الموارد البشرية');
  if (at >= 0 && !it.some(y => y.h === '#/hrstart')) it.splice(at + 1, 0, { h: '#/hrstart', t: 'ابدأ هنا: مهام الموارد البشرية' });
}

// the employee's own summary on the home page: last payslip, next leave, requests, papers near their end, courses, messages
async function hrncHome(page) {
  if (!S.emp || !page.isConnected) return;
  const h = await db.rpc('my_home', { p_company: S.cid }).catch(() => null); if (!h || !page.isConnected) return;
  NAVC.tmsg = +h.msgs || 0; if (NAVC.tmsg) drawNav();
  const DOC = { iqama: 'الإقامة', national_id: 'الهوية الوطنية', passport: 'جواز السفر', work_permit: 'رخصة العمل', health: 'الشهادة الصحية', driving: 'رخصة القيادة', professional: 'الترخيص المهني', other: 'مستند' };
  const ST = { pending: ['قيد المعالجة', 'warn'], approved: ['معتمد', 'ok'], rejected: ['مرفوض', 'bad'], cancelled: ['ملغى', ''] };
  const li = (t, v, href, cls) => `<a class="trow" href="${href}" style="display:flex;justify-content:space-between;gap:10px;padding:6px 0;border-bottom:1px solid var(--line)"><span>${esc(tr(t))}</span><b class="${cls || ''}">${v}</b></a>`;
  const rows = [];
  if (h.slip) rows.push(li('آخر قسيمة راتب', `<span class="num">${h.slip.month}/${h.slip.year}</span> · ${money(h.slip.net)}`, '#/payslips'));
  if (h.leave) rows.push(li('إجازتي القادمة', `<span class="num">${esc(h.leave.from)}</span> ← <span class="num">${esc(h.leave.to)}</span>`, '#/requests'));
  if (+h.pending) rows.push(li('طلباتي قيد المعالجة', `<span class="num">${h.pending}</span>`, '#/requests'));
  (h.docs || []).forEach(d => rows.push(li((DOC[d.t] ? tr(DOC[d.t]) : '') + (d.title ? ' · ' + d.title : '') + ' — ' + tr(d.d < today() ? 'منتهية' : 'تنتهي'), `<span class="num">${esc(d.d)}</span>`, '#/emp', d.d < today() ? 'bad' : 'warn')));
  if (h.contract_end) rows.push(li('ينتهي عقدي', `<span class="num">${esc(h.contract_end)}</span>`, '#/emp', 'warn'));
  if (h.probation_end) rows.push(li('تنتهي فترة التجربة', `<span class="num">${esc(h.probation_end)}</span>`, '#/emp'));
  if (+h.courses) rows.push(li('دورات مطلوب إكمالها', `<span class="num">${h.courses}</span>`, '#/mycourses', 'warn'));
  if (+h.talks) rows.push(li('توعيات سلامة بانتظار إقرارك', `<span class="num">${h.talks}</span>`, '#/profile', 'warn'));
  if (+h.msgs) rows.push(li('رسائل جديدة من مديري أو فريقي', `<span class="num">${h.msgs}</span>`, '#/teammsg', 'warn'));
  const rq = (h.requests || []).slice(0, 3).map(r => `<a class="trow" href="#/requests" style="display:flex;justify-content:space-between;gap:10px;padding:4px 0"><span class="small">${esc(tr(typeof REQ_KIND !== 'undefined' && REQ_KIND[r.kind] ? REQ_KIND[r.kind] : r.kind === 'leave' ? 'إجازة' : 'طلب'))} · <span class="num">${esc(String(r.at || '').slice(0, 10))}</span></span><span class="badge ${(ST[r.status] || ['', ''])[1]}">${esc(tr((ST[r.status] || [r.status])[0]))}</span></a>`).join('');
  if (!rows.length && !rq) return;
  const box = document.createElement('div'); box.className = 'card'; box.id = 'myhome';
  box.innerHTML = `<h2 style="font-size:1rem;margin:0 0 6px">${esc(tr('ملخصي'))}</h2>${rows.join('')}${rq ? `<div class="muted small" style="margin-top:8px">${esc(tr('آخر طلباتي'))}</div>${rq}` : ''}`;
  const old = $('#myhome', page); if (old) old.remove();
  const grid = $('.grid', page); if (grid) grid.insertAdjacentElement('afterend', box); else page.appendChild(box);
  msgTr(box);
}

// 0328: the safety officer (hr_safety without hr_emp) sees the staff's names, numbers and branches only, for incidents, protective equipment and talks
async function safetyPeople() { const r = await db.rpc('safety_people', { p_company: S.cid }).catch(() => []); const m = {}; (r || []).forEach(e => m[e.id] = e); return m; }
