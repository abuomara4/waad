'use strict';
/* ===== «بانتظار اعتمادي» (0340, review item 69): one list of everything waiting for this person's decision, from every department:
   employees' requests, financial documents, purchasing, prices and discounts, payroll, budgets, board votes, policies, IT service requests…
   It reads the same sources as the bell (core.js loadNotifs, items marked appr), so the two never disagree; each line opens its screen. ===== */
const MYAPPR_AREA = [[/^#\/approvals/, 'طلبات الموظفين'], [/^#\/docappr/, 'المستندات المالية'], [/^#\/purchappr/, 'المشتريات'], [/^#\/priceappr/, 'الخصومات والأسعار'],
  [/^#\/payroll\//, 'الرواتب'], [/^#\/budgetctl/, 'الموازنات'], [/^#\/(board|boardpay|gov)/, 'مجلس الإدارة والحوكمة'], [/^#\/policies/, 'السياسات واللوائح'],
  [/^#\/(myit|it)\b/, 'تقنية المعلومات'], [/^#\/(bomver|mfg)/, 'التصنيع'], [/^#\/(ninebox|talent|perf)/, 'الأداء والمواهب'], [/^#\/(timesheets|projects|pmo)/, 'المشاريع']];
const myapprArea = h => (MYAPPR_AREA.find(([re]) => re.test(String(h || ''))) || [0, 'أخرى'])[1];
VIEWS['#/myappr'] = async page => {
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('بانتظار اعتمادي'))}</h1><div class="muted small">${esc(tr('كل ما ينتظر قرارك في كل الأقسام في مكان واحد. افتح البند لتعتمده أو ترفضه في شاشته.'))}</div></div>
    <div class="row" style="gap:6px"><button type="button" class="btn" id="mapr">${esc(tr('تحديث'))}</button><button type="button" class="btn" id="mapp">${esc(tr('طباعة'))}</button></div></div><div id="mapl"><p class="muted">${esc(tr('جاري التحميل…'))}</p></div>`;
  const draw = async fresh => {
    let all; try { all = fresh || !NOTIFS || !BELL_AT || Date.now() - BELL_AT > 60000 ? await (bellP || loadNotifs()) : NOTIFS; } catch (e) { all = []; }
    const box = $('#mapl', page); if (!box) return;
    const mine = (all || []).filter(x => x.appr), groups = {};
    mine.forEach(x => (groups[myapprArea(x.h)] = groups[myapprArea(x.h)] || []).push(x));
    box.innerHTML = mine.length ? Object.entries(groups).map(([g, xs]) => `<div class="card" style="margin-bottom:12px"><h2>${esc(tr(g))} <span class="badge wait num">${xs.length}</span></h2>
        ${xs.map(x => `<div class="row" style="justify-content:space-between;gap:8px;padding:6px 0;border-bottom:1px solid var(--line)"><span>${esc(x.t)}${x.n ? ' · ' + esc(x.n) : ''}${x.tail ? ' <span class="small muted">' + esc(x.tail) + '</span>' : ''}</span><a class="btn sm pri" href="${esc(x.h)}">${esc(tr('افتح'))}</a></div>`).join('')}</div>`).join('')
      : `<div class="note ok" data-empty>${esc(tr('لا شيء بانتظار اعتمادك'))}</div>`;
  };
  $('#mapr', page).onclick = () => busy($('#mapr', page), () => draw(true));
  $('#mapp', page).onclick = () => { const n = document.createElement('div'); n.innerHTML = $('#mapl', page).innerHTML; n.querySelectorAll('a.btn').forEach(a => a.remove()); printBlock(n, tr('بانتظار اعتمادي') + ' · ' + today()); };
  await draw(false);
};
