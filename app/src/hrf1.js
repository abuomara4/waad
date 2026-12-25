'use strict';
/* ===== 0337 HR free fixes (f1): menu entries, the manager's «not punched in yet» notice, Microsoft sign-in for the recruitment mailbox
   Screens on their first visit: hrnew_f1.js (#/paygroups, #/attfaces). Pure parts: hrf1pure.js (HF1). The HR menu's sub-sections are
   drawn by core.js drawNav with HF1.split. */

// core.js calls it in the HR group and the HR delegates' group
function hrf1Nav(it, who) {
  const push = (...xs) => xs.forEach(x => { if (!it.some(y => y.h === x.h)) it.push(x); });
  const p = k => !!(S.perms && S.perms.has(k));
  if (who === 'del') { if (p('hr_pay_prep')) push({ h: '#/paygroups', t: 'مجموعات الرواتب' }); if (p('hr_att')) push({ h: '#/attfaces', t: 'مراجعة صور البصمة' }, { h: '#/facecfg', t: 'مطابقة الوجه' }); return; }
  if (isHR()) push({ h: '#/paygroups', t: 'مجموعات الرواتب' }, { h: '#/attfaces', t: 'مراجعة صور البصمة' }, { h: '#/facecfg', t: 'مطابقة الوجه' });
}

// the bell (core.js loadNotifs): a manager's team members (his whole tree) not punched in 30 minutes after their shift began
async function hrf1Notifs(add, safe) {
  if (!S.emp || isHR() || !isMgr() || typeof attOn !== 'function' || !attOn()) return;
  const d = await safe(db.rpc('team_today', { p_company: S.cid, p_all: true }));
  if (!d || !Array.isArray(d.rows)) return;
  const now = new Date().toLocaleTimeString('en-GB', { timeZone: 'Asia/Riyadh', hour12: false }).slice(0, 5), a = HF1.absentNow(d.rows, now);
  if (a.length) add(tr('من فريقك لم يسجّلوا الحضور بعد') + ': ' + a.length, '#/teamtoday', { hot: true });
}

/* ---- the recruitment mailbox on Microsoft 365 / Outlook (cvats.js mailboxDialog): sign in with Microsoft, PKCE, no secret ---- */
const MS_AUTH = 'https://login.microsoftonline.com/organizations/oauth2/v2.0/authorize';
const msRedirect = () => location.origin + location.pathname;
let MS_CFG = null;
async function msMailCfg() { if (MS_CFG) return MS_CFG; try { MS_CFG = await fnCall('msmail', { op: 'cfg' }); } catch (e) { MS_CFG = { off: true }; } return MS_CFG; }
async function msMailStart(hint) {
  const cfg = await msMailCfg();
  if (!cfg || cfg.off || !cfg.client_id) throw new Error(tr('الربط بحساب Microsoft لم يُفعَّل في وعد بعد'));
  const ver = HF1.pkce(crypto.getRandomValues(new Uint8Array(64)));
  const ch = HF1.b64url(new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(ver))));
  const st = HF1.b64url(crypto.getRandomValues(new Uint8Array(18)));
  sessionStorage.setItem('waad.ms', JSON.stringify({ st, ver, cid: S.cid, at: Date.now() }));
  const q = { client_id: cfg.client_id, response_type: 'code', redirect_uri: msRedirect(), response_mode: 'query', scope: cfg.scope, code_challenge: ch, code_challenge_method: 'S256', state: st, prompt: 'select_account' };
  if (hint) q.login_hint = hint;
  location.href = MS_AUTH + '?' + new URLSearchParams(q);
}
// back from Microsoft: ?code=…&state=… on the app's own address, matched with the state kept on this tab; finished once signed in
const MS_BACK = (() => {
  try {
    const q = new URLSearchParams(location.search); if (!q.get('state') || !(q.get('code') || q.get('error'))) return null;
    const v = JSON.parse(sessionStorage.getItem('waad.ms') || 'null'); if (!v || v.st !== q.get('state') || Date.now() - v.at > 15 * 60000) return null;
    sessionStorage.removeItem('waad.ms');
    history.replaceState(null, '', location.pathname + '#/recruit');
    return { code: q.get('code'), err: q.get('error'), ver: v.ver, cid: v.cid, tries: 0 };
  } catch (e) { return null; }
})();
async function msMailFinish() {
  if (!MS_BACK || MS_BACK.done) return;
  if (!(S.session && S.cid === MS_BACK.cid)) { if (++MS_BACK.tries < 120) setTimeout(msMailFinish, 500); return; }
  MS_BACK.done = true;
  if (MS_BACK.err || !MS_BACK.code) { toast(tr('لم يكتمل الربط مع Microsoft')); return; }
  try { const r = await fnCall('msmail', { op: 'link', company: MS_BACK.cid, code: MS_BACK.code, verifier: MS_BACK.ver, redirect: msRedirect() });
    toast(tr('رُبط بريد التوظيف') + ': ' + r.email); if (location.hash.startsWith('#/recruit')) route(); else location.hash = '#/recruit'; }
  catch (e) { toast(e.message); }
}
if (MS_BACK) setTimeout(msMailFinish, 300);
