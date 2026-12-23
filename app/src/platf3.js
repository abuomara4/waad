/* ===== 0339: shared platform, partly built items (batch f3) — the letterhead designer (settings «الرسائل والطباعة»), account lock after failed
   sign-ins (settings «الأمان والدخول»), the webhook delivery log, and on the admin site: jobs on time (pg_cron + the GitHub kick),
   the status page's service figures, the paper contract's data-processing annex. Pure rules: platf3pure.js ===== */

/* ---------- the letterhead in the company's order (print_prefs.layout / align); core printHead calls this when a layout is set ---------- */
function printHeadLayout(title, ppIn) {
  const c = S.company || {}, pp = ppIn || printPrefs(), sd = layoutSides(pp.layout), al = pp.align || 'split';
  const col = /^#[0-9a-f]{6}$/i.test(pp.color || '') ? pp.color : '';
  const ids = pp.ids === false ? '' : [c.cr_no && 'السجل التجاري ' + c.cr_no, c.vat_no && 'الرقم الضريبي ' + c.vat_no].filter(Boolean).join(' · ');
  const part = k => k === 'logo' ? (c.logo && pp.logo !== 'none' ? `<img class="ph-logo" src="${esc(c.logo)}" alt="">` : '')
    : k === 'name' ? `<div class="ph-co"${col ? ` style="color:${col}"` : ''}>${esc(c.name || '')}</div>`
    : k === 'ids' ? (ids ? `<div class="ph-ids">${esc(ids)}</div>` : '')
    : k === 'address' ? (c.address ? `<div class="ph-ids">${esc(c.address)}</div>` : '')
    : k === 'title' ? (title ? `<div class="ph-t">${esc(title)}</div>` : '')
    : k === 'date' ? `<div>تاريخ الطباعة: <span class="num">${esc(today())}</span>${pp.hijri ? ` <span class="num">(${esc(hijriNum(today()))})</span>` : ''}</div>`
    : k === 'label' ? (pp.label ? `<div class="plabel" style="text-align:center;font-weight:700;color:#b91c1c;letter-spacing:1px;margin-bottom:2mm">${esc(pp.label)}</div>` : '') : '';
  const bd = col ? `border-bottom-color:${col};` : '';
  if (al === 'split') {
    const b = sd.brand, li = b.indexOf('logo'), rest = b.filter(k => k !== 'logo').map(part).join('');
    const brand = li === 0 ? `<div class="ph-brand">${part('logo')}<div>${rest}</div></div>` : li === b.length - 1 && li > 0 ? `<div class="ph-brand" style="flex-direction:row-reverse">${part('logo')}<div>${rest}</div></div>`
      : `<div class="ph-brand" style="flex-direction:column;align-items:flex-start;gap:1.5mm">${b.map(part).join('')}</div>`;
    return sd.top.map(part).join('') + `<div class="ph"${bd ? ` style="${bd}"` : ''}>${brand}<div class="ph-meta">${sd.meta.map(part).join('')}</div></div>`;
  }
  return sd.top.map(part).join('') + `<div class="ph" style="${bd}flex-direction:column;gap:1.5mm;align-items:${al === 'center' ? 'center' : 'flex-start'};text-align:${al === 'center' ? 'center' : 'start'}">${sd.all.map(part).join('')}</div>`;
}
const F3_PART = { logo: 'الشعار', name: 'اسم المنشأة', ids: 'السجل التجاري والرقم الضريبي', address: 'العنوان', title: 'عنوان المستند', date: 'تاريخ الطباعة', label: 'التصنيف (مثل: سري)' };
function f3Designer(box) {
  const pp0 = Object.assign({}, (S.company || {}).print_prefs);
  let lay = layoutClean(pp0.layout), al = pp0.align || 'split', drag = null;
  const draw = () => {
    const pv = Object.assign({}, (S.company || {}).print_prefs, { layout: lay, align: al });
    box.innerHTML = `<h3 style="margin:14px 0 6px">${esc(tr('مصمم الترويسة'))}</h3>
      <p class="muted small" style="margin-top:0">${esc(tr('اسحب الأجزاء لترتيبها (أو استخدم الأسهم)، وأخفِ ما لا تريده. يُطبَّق على كل المطبوعات وملفات PDF: الفواتير والخطابات والتقارير.'))}</p>
      <div class="row" style="gap:12px;align-items:flex-start;flex-wrap:wrap"><ol id="f3l" style="list-style:none;padding:0;margin:0;min-width:240px;flex:1">${lay.map((x, i) => `<li draggable="${x.k === 'label' ? 'false' : 'true'}" data-k="${x.k}" class="card" style="padding:6px 10px;margin:0 0 6px;display:flex;gap:8px;align-items:center;cursor:${x.k === 'label' ? 'default' : 'grab'}">
          <span aria-hidden="true" class="muted">${x.k === 'label' ? '📌' : '⋮⋮'}</span><label class="row small" style="gap:6px;flex:1"><input type="checkbox" data-on="${x.k}" style="width:auto" ${x.on ? 'checked' : ''}> ${esc(tr(F3_PART[x.k]))}</label>
          ${x.k === 'label' ? `<span class="small muted">${esc(tr('أعلى الصفحة دائما'))}</span>` : `<button type="button" class="btn sm" data-mv="${x.k}" data-d="-1" aria-label="${esc(tr('أعلى'))}"${i === 0 ? ' disabled' : ''}>▲</button><button type="button" class="btn sm" data-mv="${x.k}" data-d="1" aria-label="${esc(tr('أسفل'))}"${i === lay.length - 1 ? ' disabled' : ''}>▼</button>`}</li>`).join('')}</ol>
        <div style="flex:2;min-width:280px">${field('توزيع الترويسة', `<select id="f3a">${[['split', 'المنشأة في البداية والعنوان والتاريخ في النهاية'], ['start', 'كلها في عمود من البداية'], ['center', 'كلها في الوسط']].map(([k, t]) => opt(k, tr(t), al)).join('')}</select>`)}
          <div class="small muted" style="margin:6px 0 4px">${esc(tr('معاينة'))}</div><div class="pdoc" style="border:1px dashed var(--line,#ccc);padding:10px;background:#fff;color:#111;border-radius:6px">${printHeadLayout(tr('فاتورة ضريبية'), pv)}</div></div></div>
      <div class="row" style="gap:8px;margin-top:8px"><button type="button" class="btn pri sm" id="f3s">${esc(tr('حفظ الترويسة'))}</button><button type="button" class="btn sm" id="f3r">${esc(tr('الترتيب الافتراضي'))}</button></div>`;
    $$('[data-on]', box).forEach(c => c.onchange = () => { lay = lay.map(x => x.k === c.dataset.on ? { k: x.k, on: c.checked } : x); draw(); });
    $$('[data-mv]', box).forEach(b => b.onclick = () => { lay = layoutMove(lay, b.dataset.mv, +b.dataset.d); draw(); });
    $('#f3a', box).onchange = ev => { al = ev.target.value; draw(); };
    $$('#f3l li[draggable=true]', box).forEach(li => {
      li.ondragstart = ev => { drag = li.dataset.k; ev.dataTransfer.effectAllowed = 'move'; try { ev.dataTransfer.setData('text/plain', drag); } catch (_) {} };
      li.ondragover = ev => { ev.preventDefault(); li.style.outline = '2px dashed var(--pri,#1f3b57)'; };
      li.ondragleave = () => { li.style.outline = ''; };
      li.ondrop = ev => { ev.preventDefault(); li.style.outline = ''; if (drag && drag !== li.dataset.k) { lay = layoutMoveTo(lay, drag, li.dataset.k); draw(); } drag = null; };
    });
    const save = async (l, a) => { const cur = Object.assign({}, (S.company || {}).print_prefs);
      const r = await db.rpc('print_prefs_set', { p_company: S.cid, p_prefs: Object.assign(cur, { layout: l, align: a }) }); S.company.print_prefs = r || {}; toast(tr('تم الحفظ')); };
    $('#f3s', box).onclick = ev => busy(ev.target, () => save(lay, al)).catch(e => toast(e.message));
    $('#f3r', box).onclick = ev => busy(ev.target, async () => { await save(null, null); lay = layoutClean(null); al = 'split'; draw(); }).catch(e => toast(e.message));
  };
  draw();
}
{ const base = msgCard;
  msgCard = async function (el) { await base(el); const f = $('#ppf', el); if (!f) return; const d = document.createElement('div'); d.id = 'f3d'; f.insertAdjacentElement('afterend', d); f3Designer(d); }; }

/* ---------- account lock after failed sign-ins (settings «الأمان والدخول») ---------- */
async function f3LockCard(box) {
  const co = S.company || {}, locks = await db.rpc('company_locks', { p_company: S.cid }).catch(() => []);
  box.innerHTML = `<h3 style="margin:14px 0 6px">${esc(tr('قفل الحساب بعد محاولات دخول فاشلة'))}</h3>
    <p class="muted small" style="margin-top:0">${esc(tr('حساب الإدارة (غير المالك) الذي تتكرر محاولات الدخول الفاشلة عليه تتوقف صلاحياته مؤقتا حتى تنتهي المدة أو يفكه المالك أو مدير النظام. حسابات الموظفين العاديين والمالك غير متأثرة.'))}</p>
    <div class="fg">${field('القفل بعد', `<select id="lka">${opt('', tr('متوقف'), co.lock_after == null ? '' : String(co.lock_after))}${[3, 5, 7, 10].map(n => opt(String(n), n + ' ' + tr('محاولات فاشلة'), co.lock_after == null ? '' : String(co.lock_after))).join('')}</select>`)}
      ${field('مدة القفل', `<select id="lkm">${[[15, '15 دقيقة'], [30, '30 دقيقة'], [60, 'ساعة'], [240, '4 ساعات'], [1440, '24 ساعة']].map(([n, t]) => opt(String(n), tr(t), String(co.lock_minutes || 15))).join('')}</select>`)}
      <div class="wide"><button type="button" class="btn pri sm" id="lks">${esc(tr('حفظ'))}</button></div></div>
    ${locks.length ? `<h3 style="margin:10px 0 6px">${esc(tr('المقفلة الآن'))}</h3>` + tbl([{ t: 'الشخص', h: x => esc(x.name || '') }, { t: 'حتى', h: x => `<span class="num">${esc(String(x.until).slice(0, 16).replace('T', ' '))}</span>` },
      { t: '', h: x => `<button type="button" class="btn sm" data-ulk="${esc(x.user_id)}">${esc(tr('فك القفل'))}</button>` }], locks, { search: false }) : ''}`;
  $('#lks', box).onclick = async ev => { const a = $('#lka', box).value, m = +$('#lkm', box).value;
    try { await busy(ev.target, () => db.rpc('lock_policy_set', { p_company: S.cid, p_after: a ? +a : null, p_minutes: m })); Object.assign(S.company, { lock_after: a ? +a : null, lock_minutes: m }); toast(tr('تم الحفظ')); } catch (e) { toast(e.message); } };
  $$('[data-ulk]', box).forEach(b => b.onclick = async () => { try { await db.rpc('acct_unlock', { p_company: S.cid, p_user: b.dataset.ulk }); toast(tr('فُك القفل')); f3LockCard(box); } catch (e) { toast(e.message); } });
}
{ const base = secCard;
  secCard = function (el) { base(el); if (!has('owner', 'admin')) return; const d = document.createElement('div'); d.id = 'f3lk'; el.appendChild(d); f3LockCard(d).catch(e => { d.innerHTML = `<div class="err">${esc(e.message)}</div>`; }); }; }
{ const base = secNotifs;
  secNotifs = async function (add, safe) { await base(add, safe); if (!S.role || S.role === 'employee' || S.role === 'owner') return;
    const ls = await safe(db.rpc('lock_state')); if (ls && ls.locked) add(tr('حسابك مقفل مؤقتا بعد محاولات دخول فاشلة حتى') + ' ' + String(ls.until || '').slice(11, 16) + '. ' + tr('يفكه المالك أو مدير النظام، أو انتظر انتهاء المدة.'), '#/sessions', { hot: 1 }); }; }

/* ---------- webhooks: the delivery log of one endpoint, resend, a test message ---------- */
const WH_ST = { ok: ['وصلت', 'ok'], retry: ['ستُعاد المحاولة', 'wait'], failed: ['لم يُرسل', 'bad'], queued: ['بالانتظار', ''] };
async function whLog(ep, after) {
  const draw = async () => {
    const rows = await db.rpc('webhook_log', { p_company: S.cid, p_endpoint: ep.id });
    const ts = v => v ? `<span class="num">${esc(String(v).slice(0, 16).replace('T', ' '))}</span>` : '—';
    return `<p class="muted small" style="margin-top:0" dir="ltr">${esc(ep.url)}</p>
      <p class="muted small">${esc(tr('إذا لم يرد رابطك بنجاح يُعاد الإرسال بعد دقيقة ثم 5 دقائق ثم 30 دقيقة ثم ساعتين ثم 6 ثم 12 ثم 24 ساعة (8 محاولات)، ثم يُحفظ في «لم يُرسل» لتعيد إرساله بنفسك.'))}</p>
      ${tbl([{ t: 'الوقت', h: r => ts(r.created_at) }, { t: 'الحدث', h: r => `<span class="num small" dir="ltr">${esc(r.event)}</span>` },
        { t: 'الحالة', h: r => { const [t, c] = WH_ST[r.state] || [r.state, '']; return `<span class="badge ${c}">${esc(tr(t))}</span>`; } },
        { t: 'المحاولات', h: r => `<span class="num">${r.attempts}</span>` }, { t: 'آخر رد', h: r => r.error ? `<span class="small" dir="ltr">${esc(r.error)}</span>` : r.status ? `<span class="num">${r.status}</span>` : '—' },
        { t: 'المحاولة التالية', h: r => ts(r.next_at) },
        { t: '', h: r => r.state === 'failed' || r.state === 'retry' ? `<button type="button" class="btn sm" data-whr="${r.id}">${esc(tr('أعد الإرسال الآن'))}</button>` : '' }], rows, { empty: 'لم تُرسل رسائل بعد', search: false })}
      <button type="button" class="btn sm" id="wht">${esc(tr('أرسل رسالة تجربة'))}</button>`;
  };
  const d = modal(tr('سجل الإرسال'), await draw(), { wide: true, ok: null });
  const bind = () => {
    $$('[data-whr]', d).forEach(b => b.onclick = async () => { try { await db.rpc('webhook_redeliver', { p_company: S.cid, p_id: +b.dataset.whr }); toast(tr('ستُرسل في الدورة القادمة خلال دقائق')); d.close(); whLog(ep, after); } catch (e) { toast(e.message); } });
    const t = $('#wht', d); if (t) t.onclick = async () => { try { await db.rpc('webhook_test', { p_company: S.cid, p_endpoint: ep.id }); toast(tr('ستُرسل رسالة التجربة خلال دقائق')); } catch (e) { toast(e.message); } };
  };
  bind();
  if (after) d.addEventListener('close', () => { if (!$('#dlg[open]')) after(); }, { once: true });
}

/* ---------- approvals: a phone alert's «اعتماد» button opens the document with the approve button ready ---------- */
function f3ApprFocus(q) {
  if (!q || !q.get || q.get('do') !== 'ok') return;
  let n = 0; const t = setInterval(() => { const b = document.querySelector('#dlg[open] #apok');
    if (b) { clearInterval(t); b.scrollIntoView({ block: 'center' }); b.focus(); b.style.outline = '3px solid var(--pri,#1f3b57)'; b.style.outlineOffset = '2px'; } else if (++n > 30) clearInterval(t); }, 150);
}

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
