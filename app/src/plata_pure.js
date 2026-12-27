'use strict';
/* ===== 0332 pure rules of plat_a.js (node test: app/tests/plata_test.js): masked values, the security feed file, the notification categories ===== */
//: what a masked value shows — the last digits only
function sensMask(kind, v) {
  const s = String(v == null ? '' : v).replace(/\s/g, ''); if (!s) return '';
  if (kind === 'iban') return s.slice(0, 2) + '•'.repeat(Math.max(0, s.length - 6)) + s.slice(-4);
  if (kind === 'national_id') return '•'.repeat(Math.max(0, s.length - 4)) + s.slice(-4);
  return '••••';   // money: nothing shown
}
// [key, title, bell routes] — kept in step with notif_cats() / notif_cat() in 0332
const NOTIF_CATS = [['approvals', 'طلبات بانتظار اعتمادي', ['#/approvals', '#/purchappr', '#/docappr', '#/apprinbox', '#/exec']], ['myreq', 'نتائج طلباتي', ['#/requests', '#/myleave']],
  ['payroll', 'الرواتب والقسائم', ['#/payslips', '#/payroll']], ['docs', 'المستندات والتوقيع', ['#/sign', '#/docs', '#/cdocs', '#/profile']], ['chat', 'المحادثات والإشارات', ['#/chat', '#/home']],
  ['ann', 'الإعلانات والتعاميم', ['#/announcements', '#/circulars']], ['visitors', 'الزوار والخدمات الإدارية', ['#/visitors', '#/admin']], ['reminders', 'التذكيرات', ['#/mytasks', '#/timesheets', '#/mywork', '#/deptwork']],
  ['gov', 'المجلس والحوكمة والشؤون القانونية', ['#/board', '#/gov', '#/myres', '#/legal', '#/grc']], ['it', 'تقنية المعلومات', ['#/it', '#/myit']],
  ['finance', 'المالية والمبيعات والمشتريات', ['#/fin', '#/sales', '#/purch', '#/budgetctl', '#/tax', '#/stock', '#/shop']], ['other', 'تنبيهات أخرى', []]];
// pure (tested): the bell's category of a link
function notifCatOf(h) { const r = String(h || '').split('?')[0]; for (const [k, , rs] of NOTIF_CATS) if (rs.some(x => r === x || r.startsWith(x + '/'))) return k; return 'other'; }
// pure (tested): the security events as JSON Lines, CEF (ArcSight / most SIEMs) or CSV
function siemText(evs, kind, company) {
  const rows = evs || [];
  if (kind === 'csv') { const c = v => { const s = String(v == null ? '' : v); return /[",\n\r]/.test(s) || /^[=+\-@]/.test(s) ? '"' + (/^[=+\-@]/.test(s) ? "'" : '') + s.replace(/"/g, '""') + '"' : s; };
    return '\ufeff' + [['time', 'source', 'id', 'actor', 'actor_name', 'action', 'entity', 'entity_id', 'ip', 'detail']].concat(rows.map(e => [e.ts, e.src, e.rid, e.actor, e.actor_name, e.action, e.entity, e.entity_id, e.ip, e.detail])).map(r => r.map(c).join(',')).join('\r\n'); }
  if (kind === 'cef') { const h = s => String(s == null ? '' : s).replace(/\\/g, '\\\\').replace(/\|/g, '\\|'), x = s => String(s == null ? '' : s).replace(/\\/g, '\\\\').replace(/=/g, '\\=').replace(/\r?\n/g, ' ');
    const sev = e => e.action === 'login_failed' ? 5 : e.src === 'change' && e.action === 'delete' ? 4 : 2;
    return rows.map(e => `CEF:0|Waad|Waad|1|${h(e.src + ':' + e.action)}|${h(e.src + ' ' + e.action + (e.entity ? ' ' + e.entity : ''))}|${sev(e)}|rt=${new Date(e.ts).getTime()} suid=${x(e.actor)} suser=${x(e.actor_name)} src=${x(e.ip)} cs1Label=entity cs1=${x(e.entity)} cs2Label=entityId cs2=${x(e.entity_id)} cs3Label=company cs3=${x(company)} msg=${x(e.detail)} externalId=${x(e.src + '-' + e.rid)}`).join('\n') + (rows.length ? '\n' : ''); }
  return rows.map(e => JSON.stringify(Object.assign({ company }, e))).join('\n') + (rows.length ? '\n' : '');
}

if (typeof module !== 'undefined') module.exports = { sensMask, siemText, notifCatOf, NOTIF_CATS };
