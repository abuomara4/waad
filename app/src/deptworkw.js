'use strict';
/* ===== 0385 the department's work: the menu, the bell and the home line. The screens load on their first visit (deptwork.js, build.py LAZY_VIEWS) ===== */
// who: 'emp' «خدماتي», 'mgr' «فريقي», 'hr' the HR group (owner, admin, HR). A head of a department with nobody under his name is known from the bell (S.work.lead)
function workNav(it, who) {
  if (S.view || !modOn('hr')) return;
  const push = x => { if (!it.some(y => y.h === x.h)) it.push(x); }, w = (S.work && S.work.cid === S.cid && S.work) || {}, n = (w.wait || 0) + (w.confirm || 0) + (w.replies || 0);
  const dept = { h: '#/deptwork', t: isHR() ? 'عمل الأقسام' : 'عمل فريقي', pill: n || undefined };
  if (who === 'emp') { if (S.emp) push({ h: '#/mywork', t: 'عملي', pill: (w.tasks || 0) + (w.marked || 0) + (w.confirmed || 0) || undefined }); if (w.lead && !isMgr() && !isHR()) push(dept); return; }
  if (who === 'mgr' && !S.hasTeam && !w.lead) return;   // the role «manager» with nobody under him: the page would only tell him so
  push(dept);
}
async function workNotifs(add, safe) {
  if (S.view || !modOn('hr')) return;
  const b = await safe(db.rpc('work_bell', { p_company: S.cid })); if (!b || typeof b !== 'object' || Array.isArray(b)) return;
  const was = JSON.stringify(S.work); S.work = Object.assign({ cid: S.cid }, b); if (JSON.stringify(S.work) !== was && $('#nav')) drawNav();
  const one = (n, t, h, o) => { if (n) add(n + ' ' + tr(t), h, o); };
  one(b.tasks, 'مهام جديدة من مديرك', '#/mywork?t=tasks', { hot: 1 }); one(b.marked, 'سجلات عمل اطلع عليها مديرك', '#/mywork?t=logs'); one(b.confirmed, 'مهام راجع مديرك نسبة إنجازك فيها', '#/mywork?t=tasks');
  if (b.ask) add(tr('لم تكتب ما أنجزته اليوم'), '#/mywork?t=new');
  one(b.wait, 'سجلات عمل تنتظر تقييمك', '#/deptwork?t=in'); one(b.confirm, 'نسب إنجاز تنتظر تأكيدك', '#/deptwork?t=tasks&s=waiting'); one(b.replies, 'ردود من فريقك على تقييمك', '#/deptwork?t=in&s=reply');
}
// the home page: a link for the employee; the manager's line only when something waits for him
async function workHome(page) {
  if (S.view || !modOn('hr') || (!S.emp && !isHR())) return;
  const b = await db.rpc('work_bell', { p_company: S.cid }).catch(() => null); if (!b || !page.isConnected) return;
  const n = x => `<b class="num">${+x}</b>`, w = [b.wait && n(b.wait) + ' ' + esc(tr('سجلات عمل تنتظر تقييمك')), b.confirm && n(b.confirm) + ' ' + esc(tr('نسب إنجاز تنتظر تأكيدك')), b.replies && n(b.replies) + ' ' + esc(tr('ردود من فريقك على تقييمك'))].filter(Boolean);
  const m = [b.tasks && n(b.tasks) + ' ' + esc(tr('مهام جديدة من مديرك')), b.marked && n(b.marked) + ' ' + esc(tr('سجلات عمل اطلع عليها مديرك')), b.ask && esc(tr('لم تكتب ما أنجزته اليوم'))].filter(Boolean);
  const h = (w.length ? `<a class="trow" href="${b.wait || b.replies ? '#/deptwork?t=in' : '#/deptwork?t=tasks&s=waiting'}" id="wkhm"><span>${w.join(' · ')}</span><span class="btn sm">${esc(tr('فتح'))}</span></a>` : '')
    + (S.emp ? `<a class="trow" href="#/mywork" id="wkhe"><span>${m.length ? m.join(' · ') : esc(tr('عملي: ما أنجزته، ومهامي ونسبة إنجازي'))}</span><span class="btn sm">${esc(tr('فتح'))}</span></a>` : '');
  const old = $('#wkhome', page); if (old) old.remove(); if (!h) return;
  const box = document.createElement('div'); box.className = 'card tasks'; box.id = 'wkhome'; box.innerHTML = h;
  const grid = $('.grid', page); if (grid) grid.insertAdjacentElement('afterend', box); else page.appendChild(box);
}
