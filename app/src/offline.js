/* ===== offline mode (0166): attendance and the till keep working when the connection drops =====
   Punches and till sales made without a connection wait on this device (localStorage, per company and user) with the
   device's time and go to the server as soon as the connection returns: clock_offline / pos_sale_offline (flagged offline). */
const netErr = e => !!e && e.status === 0;
const offUid = () => (S.session && S.session.user && S.session.user.id) || '';
const offKey = () => 'waad.offq.' + (S.cid || '') + '.' + offUid();
const offQ = () => LS.get(offKey()) || [];
const offSave = q => { LS.set(offKey(), q.length ? q : null); offBadge(); };
const offId = () => (window.crypto && crypto.randomUUID ? crypto.randomUUID() : Date.now().toString(36) + '-' + Math.random().toString(36).slice(2, 12));
function offPush(x) { const q = offQ(); q.push(Object.assign({ id: offId(), at: new Date().toISOString() }, x)); offSave(q); }
function offBadge() {
  let b = document.getElementById('offb'); const n = S.cid ? offQ().length : 0;
  if (!n) { if (b) b.remove(); return; }
  if (!b) { b = document.createElement('button'); b.id = 'offb'; b.type = 'button'; b.className = 'btn sm'; b.style.cssText = 'position:fixed;bottom:14px;inset-inline-start:14px;z-index:60;box-shadow:0 2px 10px rgba(0,0,0,.2)'; b.onclick = () => offFlush(true); document.body.appendChild(b); }
  b.textContent = '⏳ ' + tr('بانتظار الإرسال') + ': ' + n;
}
let offBusy = false;
async function offFlush(manual) {
  if (offBusy || !S.session || !S.cid) return;
  const q = offQ(); if (!q.length) return;
  if (!navigator.onLine) { if (manual) toast(tr('لا يوجد اتصال، يُرسل تلقائيا عند عودته')); return; }
  offBusy = true; let sent = 0; const errs = LS.get(offKey() + '.err') || [];
  try {
    for (let i = 0; i < q.length; i++) {
      const x = q[i];
      try {
        if (x.kind === 'clock') await db.rpc('clock_offline', Object.assign({ p_company: S.cid, p_at: x.at, p_lat: x.lat == null ? null : x.lat, p_lng: x.lng == null ? null : x.lng, p_acc: x.acc == null ? null : x.acc, p_device: typeof attDevice === 'function' ? attDevice() : null }, x.photo ? { p_photo: x.photo } : {}));
        else if (x.kind === 'pos') await db.rpc('pos_sale_offline', { p_company: S.cid, p_shift: x.shift, p_doc: x.doc, p_cash: x.cash, p_card: x.card, p_client: x.id, p_at: x.at });
        sent++;
      } catch (e) {
        if (netErr(e)) { offSave(q.slice(i)); return; }   // still offline: keep this one and the rest, in order
        errs.push({ kind: x.kind, at: x.at, msg: e.message });   // refused by the server: shown to the user, not retried
      }
      offSave(q.slice(i + 1));
    }
  } finally {
    offBusy = false; LS.set(offKey() + '.err', errs.length ? errs.slice(-30) : null);
    if (sent) { toast(tr('أُرسل ما سُجّل دون اتصال') + ' (' + sent + ')'); if (/^#\/(attendance|pos|home|offline)/.test(location.hash || '#/home')) route(); }
    if (errs.length && manual !== 'silent') toast(tr('بعض ما سُجّل دون اتصال رُفض، راجع «العمل دون اتصال»'));
  }
}
window.addEventListener('online', () => { if (document.getElementById('offv')) boot(); else offFlush(); });
setInterval(() => { if (S.session && navigator.onLine && S.cid && offQ().length) offFlush('silent'); }, 60000);
// what the offline start screen needs, kept from the last online session
function offCtxSave() {
  if (!S.cid || !S.company) return;
  LS.set('waad.offctx', { cid: S.cid, uid: offUid(), name: S.company.name, att: !!S.company.att_offline && !!S.company.att_enabled, pos: !!S.company.pos_offline, emp: S.emp || null, empName: (S.myEmp || {}).full_name || '' });
  offBadge(); if (navigator.onLine && offQ().length) offFlush('silent');
}
const offCtx = () => { const c = LS.get('waad.offctx'); return c && c.uid === offUid() ? c : null; };
// a punch while offline (from the attendance card or the offline screen)
async function offClock(pos, photo) {
  const c = S.company || offCtx() || {};
  if (!(c.att_offline || c.att) || !(S.emp || c.emp)) return false;
  offPush({ kind: 'clock', lat: pos ? +pos.coords.latitude.toFixed(6) : null, lng: pos ? +pos.coords.longitude.toFixed(6) : null, acc: pos ? Math.round(pos.coords.accuracy) : null, photo: photo || null });
  toast(tr('لا يوجد اتصال: سُجّلت البصمة على جهازك بوقتها الحالي، وتُرسل تلقائيا عند عودة الاتصال'));
  return true;
}
function offlineView() {
  const c = offCtx(); S.cid = c.cid;
  $('#app').innerHTML = `<div class="portal" id="offv"><div class="phead"><div><h1>${esc(c.name || tr('وعد'))}</h1><div class="small muted">${esc(c.empName || '')}</div></div></div>
    <div class="card" style="text-align:center"><h2>📡 ${esc(tr('لا يوجد اتصال بالإنترنت'))}</h2><p class="muted">${esc(tr('يعود النظام تلقائيا عند عودة الاتصال.'))}</p>
      ${c.att && c.emp ? `<button class="btn pri big" id="offc">${esc(tr('تسجيل الحضور أو الانصراف دون اتصال'))}</button><p class="small muted">${esc(tr('تُحفظ البصمة بوقت جهازك وموقعه، وتظهر للموارد البشرية بأنها سُجّلت دون اتصال.'))}</p>` : ''}
      <p class="small" id="offn"></p><button class="btn" id="offr">${esc(tr('إعادة المحاولة'))}</button></div></div>`;
  const cnt = () => { $('#offn').textContent = offQ().length ? tr('بانتظار الإرسال') + ': ' + offQ().length : ''; };
  if ($('#offc')) $('#offc').onclick = () => busy($('#offc'), async () => { let pos = null;
    try { pos = await new Promise((res, rej) => navigator.geolocation ? navigator.geolocation.getCurrentPosition(res, rej, { enableHighAccuracy: true, timeout: 15000, maximumAge: 0 }) : rej(new Error('no geo'))); } catch (e) { pos = null; }
    await offClock(pos); cnt(); });
  $('#offr').onclick = () => boot(); cnt();
}
// a till sale while offline: cash or card only, a temporary receipt, the simplified tax invoice is issued when it syncs
function offPosSale(shift, doc, cash, card, lines, total) {
  offPush({ kind: 'pos', shift, doc, cash, card });
  const n = document.createElement('div');
  n.innerHTML = `<div style="max-width:80mm;margin:auto;font-size:12px"><h3 style="text-align:center;margin:0">${esc((S.company || {}).name || '')}</h3><p style="text-align:center;margin:4px 0"><b>${esc(tr('إيصال مؤقت، بيع دون اتصال'))}</b></p>
    <p class="num" style="text-align:center;margin:0">${esc(new Date().toLocaleString('sv-SE').slice(0, 16))}</p><table style="width:100%">${lines.map(l => `<tr><td>${esc(l.it.name)} × <span class="num">${+l.qty}</span></td><td class="num" style="text-align:left">${moneyN(l.qty * l.price)}</td></tr>`).join('')}</table>
    <p style="text-align:center"><b>${esc(tr('الإجمالي شامل الضريبة'))}: ${money(total)}</b></p><p style="text-align:center;font-size:11px">${esc(tr('تصدر الفاتورة الضريبية المبسطة عند عودة الاتصال، ويمكن طباعتها أو إرسالها للعميل بعدها.'))}</p></div>`;
  printBlock(n, tr('إيصال مؤقت'));
  toast(tr('لا يوجد اتصال: حُفظ البيع على جهازك ويُرسل عند عودة الاتصال'));
}
// how long after the device's time an offline punch reached the server (0261); over 2 hours is marked for review
const offLag = r => {
  const lag = [[r.in_offline, r.check_in, r.in_recv_at], [r.out_offline, r.check_out, r.out_recv_at]]
    .filter(x => x[0] && x[1] && x[2]).map(x => (new Date(x[2]) - new Date(x[1])) / 36e5);
  if (!lag.length) return '—';
  const h = Math.max(...lag);
  return `<span class="num ${h > 2 ? 'bad' : ''}">${h < 1 ? Math.max(0, Math.round(h * 60)) + ' ' + esc(tr('دقيقة')) : h.toFixed(1) + ' ' + esc(tr('ساعة'))}</span>`;
};
// «زائدة» 2026-12-22: the offline switches live where each belongs: attendance in «الحضور والانصراف» › الإعدادات (HR), the till in the
// POS settings (owner, admins, finance). offCard draws them with what this device still holds (and, for HR, the punches sent offline).
// #/offline sends HR to the attendance settings and the till's managers to the POS settings; anyone else still sees this device's queue there.
async function offCard(box, kind) {
  const hrOk = kind === 'att' && has('owner', 'admin', 'hr'), finOk = kind === 'pos' && has('owner', 'admin', 'finance'), c = S.company || {};
  const punches = hrOk ? await db.get('attendance', { company_id: 'eq.' + S.cid, or: '(in_offline.is.true,out_offline.is.true)', order: 'day.desc', limit: 100 }).catch(() => []) : [];
  const em = punches.length ? await employeesMap() : {}, q = offQ(), errs = LS.get(offKey() + '.err') || [];
  const el = document.createElement('div'); el.className = 'offcard'; box.appendChild(el);
  el.innerHTML = `${hrOk || finOk ? `<div class="card"><h2>${esc(tr('العمل دون اتصال'))}</h2><p class="muted small" style="margin-top:0">${esc(tr('عند انقطاع الإنترنت يستمر تسجيل الحضور والبيع في نقطة البيع، ويُحفظ على الجهاز ثم يُرسل تلقائيا عند عودة الاتصال، مع علامة «دون اتصال» للمراجعة.'))}</p>
      ${hrOk ? `<label class="row" style="gap:8px"><input type="checkbox" id="ofa" style="width:auto" ${c.att_offline ? 'checked' : ''}> ${esc(tr('السماح بتسجيل الحضور دون اتصال'))}</label>
        <label class="row" style="gap:8px;margin-top:6px">${esc(tr('يُقبل التسجيل دون اتصال إذا وصل خلال'))} <input type="number" id="ofh" min="1" max="48" style="width:5em" value="${esc(c.att_offline_hours || 48)}"> ${esc(tr('ساعة من وقته (من 1 إلى 48، والافتراضي 48)'))}</label>
        <p class="small muted">${esc(tr('وقت البصمة دون اتصال هو وقت جهاز الموظف، لذلك تظهر للموارد البشرية بعلامة خاصة لمراجعتها.'))}</p>` : ''}
      ${finOk ? `<label class="row" style="gap:8px;margin-top:6px"><input type="checkbox" id="ofp" style="width:auto" ${c.pos_offline ? 'checked' : ''}> ${esc(tr('السماح بالبيع دون اتصال في نقطة البيع (نقدا أو شبكة، حتى 72 ساعة)'))}</label>
        <p class="small muted">${esc(tr('البيع دون اتصال يطبع إيصالا مؤقتا، وتصدر الفاتورة الضريبية المبسطة وتُرسل للهيئة عند عودة الاتصال. راجع متطلبات هيئة الزكاة والضريبة والجمارك لنشاطك قبل تفعيله.'))}</p>` : ''}</div>` : ''}
    <div class="card"><h2>${esc(tr('على هذا الجهاز'))}</h2><p>${esc(tr('بانتظار الإرسال'))}: <b class="num">${q.length}</b> ${q.length ? `<button class="btn sm pri" id="ofs">${esc(tr('إرسال الآن'))}</button>` : ''}</p>
      ${errs.length ? `<h3>${esc(tr('رُفض من الخادم'))}</h3><ul class="small">${errs.map(x => `<li><span class="num">${esc(new Date(x.at).toLocaleString('sv-SE').slice(0, 16))}</span> · ${esc(tr(x.kind === 'clock' ? 'بصمة' : 'بيع'))}: <span class="bad">${esc(x.msg)}</span></li>`).join('')}</ul><button class="btn sm" id="ofe">${esc(tr('مسح القائمة'))}</button>` : ''}</div>
    ${hrOk ? `<div class="card"><h2>${esc(tr('بصمات سُجّلت دون اتصال'))}</h2>${tbl([{ t: 'اليوم', h: r => fdate(r.day) }, { t: 'الموظف', h: r => esc((em[r.employee_id] || {}).full_name || '') },
      { t: 'الحضور', h: r => `<span class="num">${r.check_in ? new Date(r.check_in).toLocaleTimeString('en-GB').slice(0, 5) : '—'}</span>${r.in_offline ? ` <span class="badge wait">${esc(tr('دون اتصال'))}</span>` : ''}` },
      { t: 'الانصراف', h: r => `<span class="num">${r.check_out ? new Date(r.check_out).toLocaleTimeString('en-GB').slice(0, 5) : '—'}</span>${r.out_offline ? ` <span class="badge wait">${esc(tr('دون اتصال'))}</span>` : ''}` },
      { t: 'وصل بعد', h: r => offLag(r) }], punches, { empty: 'لا توجد بصمات دون اتصال' })}
      <p class="small muted">${esc(tr('«وصل بعد» هو الفرق بين وقت الجهاز ووقت وصول البصمة إلى الخادم؛ الفرق الكبير يستحق المراجعة.'))}</p></div>` : ''}`;
  const set = (a, p) => async ev => { try { await db.rpc('offline_set', { p_company: S.cid, p_att: a ? ev.target.checked : null, p_pos: p ? ev.target.checked : null }); if (a) S.company.att_offline = ev.target.checked; if (p) S.company.pos_offline = ev.target.checked; offCtxSave(); toast(tr('تم الحفظ')); } catch (e) { ev.target.checked = !ev.target.checked; toast(e.message); } };
  if ($('#ofa', el)) $('#ofa', el).onchange = set(true, false);
  if ($('#ofh', el)) $('#ofh', el).onchange = async ev => { const h = +ev.target.value; try { await db.rpc('att_offline_hours_set', { p_company: S.cid, p_hours: h }); S.company.att_offline_hours = h; toast(tr('تم الحفظ')); } catch (e) { ev.target.value = c.att_offline_hours || 48; toast(e.message); } };
  if ($('#ofp', el)) $('#ofp', el).onchange = set(false, true);
  if ($('#ofs', el)) $('#ofs', el).onclick = () => offFlush(true);
  if ($('#ofe', el)) $('#ofe', el).onclick = () => { LS.set(offKey() + '.err', null); el.remove(); offCard(box, kind); };
}
// where #/offline lands now (core.js ROUTE_MOVED): null = the device queue below
const offMoved = () => isHR() && modOn('hr') ? '#/att/settings' : has('owner', 'admin', 'finance') && can('sales') && modOn('sales') ? '#/pos?set=1' : null;
VIEWS['#/offline'] = async page => {
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('العمل دون اتصال'))}</h1></div></div>`;
  return offCard(page, '');
};
