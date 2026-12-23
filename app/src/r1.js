/* ===== 0343 production readiness: failed server calls reported to the Waad team (function name and error code only),
   and the bell notice when a webhook address stopped receiving (its deliveries were given up) ===== */
const SRV_SEEN = new Set();
// called by core.js api0 on a failed call; at most 10 different faults per page, each once, never about itself
function srvErrLog(path, status, code) {
  if (DEMO || !S.session || typeof srvErrWorth !== 'function') return;
  const fn = srvFnOf(path), c = fn && srvErrWorth(status, code);
  if (!c || fn === 'log_server_error' || fn === 'log_client_error') return;
  const k = fn + ':' + c; if (SRV_SEEN.has(k) || SRV_SEEN.size >= 10) return; SRV_SEEN.add(k);
  db.rpc('log_server_error', { p_company: S.cid || null, p_fn: fn, p_code: c, p_status: +status || 0 }).catch(() => {});
}
// the bell: an address whose deliveries were given up today or yesterday (owner / admins; one line per address per day)
async function r1Notifs(add, safe) {
  if (!has('owner', 'admin') || !S.cid) return;
  const rows = await safe(db.rpc('webhook_dead_alerts', { p_company: S.cid }));
  (rows || []).forEach(r => add(tr('توقف إرسال الإشعارات الآلية (Webhook) إلى') + ' ' + (r.host || '') + ' · ' + r.n + ' ' + tr('لم يُرسل'), '#/settings', { hot: 1, at: r.day }));
}
