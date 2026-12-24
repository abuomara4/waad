/* admin site only: jobs on time, the announced service figures and the DPA annex (0339). It lives apart from platf3.js because
   app/build.py puts only the listed files into the admin site: these cards were in the system's build, where nobody opens them. */
/* ---------- admin site: jobs on time, service figures, the DPA annex ---------- */
async function f3JobsCard(box) {
  const s = await db.rpc('platform_jobs_state');
  const yes = v => `<span class="badge ${v ? 'ok' : 'warn'}">${esc(tr(v ? 'مفعّل' : 'غير مفعّل'))}</span>`;
  box.innerHTML = `<h2>${esc(tr('توقيت المهام المجدولة'))}</h2>
    <p class="muted small" style="margin-top:0">${esc(tr('مؤقت GitHub يتأخر أحيانا ساعة أو أكثر. داخل قاعدة البيانات يعمل pg_cron كل 5 دقائق: ينفذ مهام قاعدة البيانات نفسها، وإذا كان هناك تقرير أو رسالة أو إشعار ربط مستحق يشغّل مهمة الإرسال في GitHub فورا. مؤقت GitHub يبقى احتياطا.'))}</p>
    <div class="kv small"><div>pg_cron: ${yes(s.cron)}</div><div>pg_net: ${yes(s.net)}</div><div>${esc(tr('رمز GitHub'))}: ${yes(s.token)}</div><div>${esc(tr('التشغيل الفوري'))}: ${yes(s.on)}</div>
      <div>${esc(tr('آخر دورة'))}: <span class="num">${esc(String(s.last_tick_at || '—').slice(0, 16).replace('T', ' '))}</span> (<span class="num">${s.ticks || 0}</span>)</div>
      <div>${esc(tr('آخر تشغيل فوري'))}: <span class="num">${esc(String(s.last_kick_at || '—').slice(0, 16).replace('T', ' '))}</span> (<span class="num">${s.kicks || 0}</span>)</div></div>
    <div class="fg" style="margin-top:8px">${field('المستودع', inp('repo', s.repo || '', 'dir="ltr" placeholder="owner/repo"'))}${field('رمز GitHub (يُحفظ ولا يظهر مرة أخرى)', '<input name="tok" type="password" dir="ltr" autocomplete="off" placeholder="github_pat_…">')}
      <label class="row small wide" style="gap:6px"><input type="checkbox" name="on" style="width:auto" ${s.on ? 'checked' : ''}> ${esc(tr('شغّل مهمة الإرسال فورا عند وجود عمل مستحق'))}</label>
      <div class="wide"><button type="button" class="btn pri sm" id="f3js">${esc(tr('حفظ'))}</button> ${s.token ? `<button type="button" class="btn sm danger" id="f3jd">${esc(tr('حذف الرمز'))}</button>` : ''}</div></div>
    <p class="muted small">${esc(tr('الرمز: رمز دقيق الصلاحيات من GitHub لهذا المستودع وحده، بصلاحية Actions: Read and write فقط.'))}</p>`;
  const v = n => $(`[name=${n}]`, box);
  $('#f3js', box).onclick = async ev => { try { await busy(ev.target, () => db.rpc('platform_jobs_set', { p_on: v('on').checked, p_repo: v('repo').value.trim() || null, p_token: v('tok').value.trim() || null })); toast(tr('تم الحفظ')); f3JobsCard(box); } catch (e) { toast(e.message); } };
  if ($('#f3jd', box)) $('#f3jd', box).onclick = async () => { if (!await confirmBox(tr('حذف الرمز'), tr('يتوقف التشغيل الفوري ويبقى مؤقت GitHub.'), tr('حذف'))) return;
    try { await db.rpc('platform_jobs_set', { p_on: false, p_repo: null, p_token: '' }); f3JobsCard(box); } catch (e) { toast(e.message); } };
}
async function f3SlaCard(box) {
  const s = await db.rpc('platform_sla_get') || {};
  box.innerHTML = `<h2>${esc(tr('أرقام الخدمة المعلنة في صفحة الحالة'))}</h2>
    <p class="muted small" style="margin-top:0">${esc(tr('قرار تجاري للمالك: لا يظهر شيء في صفحة الحالة حتى تكتب الأرقام وتختار النشر. لا تعلن نسبة إتاحة قبل الانتقال إلى خطة مدفوعة.'))}</p>
    <div class="fg">${field('نسبة الإتاحة الشهرية المستهدفة %', inp('uptime', s.uptime ?? '', 'type="number" min="90" max="100" step="0.01"'))}${field('أول رد على الدعم خلال (ساعة عمل)', inp('reply_hours', s.reply_hours ?? '', 'type="number" min="1" max="168"'))}
      ${field('أقصى مدة استعادة RTO (ساعة)', inp('rto_hours', s.rto_hours ?? '', 'type="number" min="1" max="720"'))}${field('أقصى فقد للبيانات RPO (ساعة)', inp('rpo_hours', s.rpo_hours ?? '', 'type="number" min="1" max="168"'))}
      ${field('إشعار الصيانة قبل (ساعة)', inp('notice_hours', s.notice_hours ?? '', 'type="number" min="1" max="720"'))}
      <label class="row small wide" style="gap:6px"><input type="checkbox" name="published" style="width:auto" ${s.published ? 'checked' : ''}> ${esc(tr('اعرضها في صفحة الحالة العامة'))}</label>
      <div class="wide"><button type="button" class="btn pri sm" id="f3ss">${esc(tr('حفظ'))}</button></div></div>`;
  $('#f3ss', box).onclick = async ev => { const p = {}; ['uptime', 'reply_hours', 'rto_hours', 'rpo_hours', 'notice_hours'].forEach(k => p[k] = $(`[name=${k}]`, box).value); p.published = $('[name=published]', box).checked;
    try { await busy(ev.target, () => db.rpc('platform_sla_set', { p })); toast(tr('تم الحفظ')); } catch (e) { toast(e.message); } };
}
if (typeof PV !== 'undefined') {
  { const base = PV.system; PV.system = async page => { await base(page); if (typeof pcan === 'function' && !pcan('settings')) return; const c = document.createElement('div'); c.className = 'card'; c.id = 'f3jobs'; page.appendChild(c); f3JobsCard(c).catch(e => { c.innerHTML = `<div class="err">${esc(e.message)}</div>`; }); }; }
  { const base = PV.status; PV.status = async page => { await base(page); if (typeof pcan === 'function' && !pcan('site')) return; const c = document.createElement('div'); c.className = 'card'; c.id = 'f3sla'; page.appendChild(c); f3SlaCard(c).catch(e => { c.innerHTML = `<div class="err">${esc(e.message)}</div>`; }); }; }
}
// the contract card: whether the data-processing annex was signed with the current contract, and its draft to print
if (typeof contractsCard === 'function') {
  const base = contractsCard;
  contractsCard = async function (box, c) {
    await base(box, c);
    const ks = await db.rpc('platform_contracts_of', { p_company: c.company_id }).catch(() => []), cur = ks[0];
    const d = document.createElement('div'); d.className = 'row'; d.id = 'f3dpa'; d.style.cssText = 'gap:8px;margin-top:8px;flex-wrap:wrap;align-items:center';
    d.innerHTML = `<b class="small">${esc(tr('ملحق معالجة البيانات (DPA)'))}:</b> ${cur ? `<span class="badge ${cur.dpa_signed ? 'ok' : 'warn'}">${esc(tr(cur.dpa_signed ? 'موقّع مع العقد' : 'غير موقّع'))}</span>` : `<span class="small muted">${esc(tr('سجّل العقد أولا'))}</span>`}
      <button type="button" class="btn sm" id="f3dp">${esc(tr('طباعة مسودة الملحق'))}</button>${cur && pcan('subs') ? ` <button type="button" class="btn sm" id="f3dt">${esc(tr(cur.dpa_signed ? 'إلغاء علامة التوقيع' : 'وُقّع مع العقد'))}</button>` : ''}`;
    box.appendChild(d);
    $('#f3dp', d).onclick = () => dpaPrint(c.name || '', cur && cur.contract_no);
    if ($('#f3dt', d)) $('#f3dt', d).onclick = async ev => { try { await busy(ev.target, () => db.rpc('platform_contract_dpa_set', { p_id: cur.id, p_on: !cur.dpa_signed })); toast(tr('تم الحفظ')); contractsCard(box, c); } catch (e) { toast(e.message); } };
  };
}
