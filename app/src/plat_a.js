'use strict';
/* ===== 0332: shared platform from the «غير موجودة» list — custom roles (#/roles), security and audit (#/secaudit: sessions, sign-in log,
   IP ranges, approvals report, security feed for the SIEM, recycle bin, privacy and export rights, the company's outgoing mailbox),
   notification settings (#/notifprefs), return a request for changes / ask a question, masked sensitive fields, export rights and the
   exporter's mark (docgen.js exportMenu), PowerPoint (pptx_lib.js). ===== */

/* ---------- this person's rights here: unmasked sensitive fields, export (cached per company) ---------- */
let PRIV = null;
async function privGet() {
  if (!S.cid) return null;
  if (PRIV && PRIV.cid === S.cid && Date.now() - PRIV.t < 120000) return PRIV.v;
  const v = await db.rpc('my_privacy', { p_company: S.cid }).catch(() => null);
  PRIV = { cid: S.cid, t: Date.now(), v }; return v;
}
// the employee form: ID, IBAN and pay masked when the company asks; a holder of the grant reveals them (logged)
async function sensForm(dlg, e) {
  if (e && e.fp_hidden) return fpForm(dlg, e);   // 0358: hidden by the database itself
  const p = await privGet(); if (!p || !p.mask || !e) return;
  const f = $('#mform', dlg); if (!f) return;
  const names = ['national_id', 'iban', 'basic', 'housing', 'transport'].filter(n => f[n] && f[n].value);
  if (!names.length) return;
  names.forEach(n => { const x = f[n]; x.dataset.real = x.value; x.dataset.rtype = x.type; x.type = 'text'; x.value = sensMask(n, x.value); x.readOnly = true; x.dataset.masked = '1'; });
  const restore = () => names.forEach(n => { const x = f[n]; if (x.dataset.masked) { x.type = x.dataset.rtype || 'text'; x.value = x.dataset.real; x.readOnly = n !== 'national_id' && n !== 'iban' ? x.readOnly : false; delete x.dataset.masked; } });
  const onSub = () => restore();
  dlg.addEventListener('submit', onSub, true);
  dlg.addEventListener('close', () => dlg.removeEventListener('submit', onSub, true), { once: true });
  const note = document.createElement('p'); note.className = 'muted small wide';
  note.innerHTML = esc(tr('أرقام الهوية والآيبان والرواتب مخفية بإعداد المنشأة.')) + (p.sens_ok ? ` <button type="button" class="btn sm" id="sensrv">${esc(tr('إظهار (يُسجَّل)'))}</button>` : '');
  const at = f[names[0]].closest('.fg') || f; at.insertAdjacentElement('afterbegin', note);
  if ($('#sensrv', dlg)) $('#sensrv', dlg).onclick = async ev => {
    try { await db.rpc('access_note', { p_company: S.cid, p_kind: 'reveal', p_emp: e.id, p_ref: names.join(','), p_label: e.full_name || '' }); restore(); ev.target.remove(); }
    catch (er) { toast(er.message); } };
}

/* ---------- 0358: hidden by the database (the values never reach the page): what the screens say about it ---------- */
const FP_KT = { id: 'أرقام الهوية', iban: 'أرقام الآيبان', pay: 'الأجور' };
const fpRouteNote = key => { const k = fpRouteKinds(key, S.fp); return k.length ? `<div class="note" role="status"><b>${esc(tr('هذه الشاشة تحتاج بيانات مخفية عنك'))}</b><br>${esc(k.map(x => tr(FP_KT[x])).join('، '))}. ${esc(tr('أخفاها المالك من «من يرى الهوية والآيبان والأجور». اطلب منه الرؤية الكاملة إن كان هذا عملك.'))}</div>` : ''; };
// a screen that goes on without the pay figures says so above them
function fpPartNote(key, page) { if (fpPartRoute(key, S.fp) && page.isConnected && !$('#fppn', page)) page.insertAdjacentHTML('afterbegin', `<div class="note small" id="fppn" role="status" style="margin-bottom:12px">${esc(tr('الأجور مخفية عنك، فالمجاميع والتوقعات والتكاليف هنا لا تشملها.'))}</div>`); }
function fpFileStop(...ks) { const k = S.fp ? ks.filter(x => S.fp[x]) : []; if (k.length) toast(tr('لا يكتمل الملف') + ': ' + k.map(x => tr(FP_KT[x])).join('، ') + ' ' + tr('مخفية عنك')); return k.length > 0; }
function fpForm(dlg, e) {
  const f = $('#mform', dlg); if (!f) return; dlg.fpShown = {};
  const note = document.createElement('div'); note.className = 'note small wide'; const first = f.national_id || f.basic, at = (first && first.closest('.fg')) || f;
  e.fp_hidden.forEach(k => FP_FIELDS[k].forEach(n => { const x = f[n]; if (!x) return; if (k === 'pay') { x.type = 'text'; x.value = FP_DOTS; x.readOnly = true; x.required = false; x.removeAttribute('min'); } else if (x.value) x.addEventListener('focus', () => x.select()); if (n === 'national_id' || n === 'iban') x.removeAttribute('maxlength'); }));
  note.innerHTML = `${esc(tr('مخفي عنك بإعداد المالك'))}: ${esc(e.fp_hidden.map(k => tr(FP_KT[k])).join('، '))}. ${esc(tr('الحفظ لا يغيّرها، ولتصحيح رقم اكتبه كاملا.'))} ${e.fp_hidden.filter(k => S.fp && S.fp[k] === 'reveal').map(k => `<button type="button" class="btn sm" data-fpr="${k}">${esc(tr('إظهار') + ' ' + tr(FP_KT[k]) + ' ' + tr('(يُسجَّل)'))}</button>`).join(' ')}`;
  at.insertAdjacentElement('afterbegin', note);
  $$('[data-fpr]', note).forEach(b => b.onclick = async () => { try { const r = await busy(b, () => db.rpc('fp_reveal', { p_emp: e.id, p_kind: b.dataset.fpr })); Object.entries(r).forEach(([n, v]) => { dlg.fpShown[n] = v; if (f[n]) f[n].value = v == null ? '' : v; }); if (f.iban) f.iban.dispatchEvent(new Event('input')); b.remove(); } catch (er) { toast(er.message); } });
}

/* ---------- custom roles ---------- */
const CR_BASE = { manager: 'مدير قسم', accountant: 'محاسب', storekeeper: 'أمين مستودع' };
VIEWS['#/roles'] = async page => {
  if (!isHR()) { page.innerHTML = `<div class="empty">${esc(tr('غير مصرح'))}</div>`; return; }
  const [rows, mem] = await Promise.all([db.rpc('custom_roles_list', { p_company: S.cid }).catch(() => []), db.get('members', { company_id: 'eq.' + S.cid, select: 'user_id,role,extra_roles,employee_id,custom_role_id' }).catch(() => [])]);
  const em = await employeesMap().catch(() => ({})), who = m => (em[m.employee_id] || {}).full_name || tr(ROLES[m.role] || m.role);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('الأدوار المخصصة'))}</h1><div class="muted">${esc(tr('سمّ الأدوار كما في منشأتك (محاسب ذمم دائنة، مشرف فرع…) واختر صلاحياتها، ثم أسندها للأشخاص. تعديل الدور يحدّث صلاحيات كل من يحمله.'))}</div></div>
    <div class="row" style="gap:6px"><button type="button" class="btn pri" id="crn">${esc(tr('دور جديد'))}</button><button type="button" class="btn" id="crx">${esc(tr('تصدير وطباعة'))}</button></div></div>
    <div class="card" id="crbox">${tbl([{ t: 'الدور', h: r => `<b>${esc((LANG === 'en' && r.name_en) || uN(r.name))}</b>${r.active ? '' : ` <span class="badge">${esc(tr('موقوف'))}</span>`}${r.note ? `<div class="muted small">${esc(uN(r.note))}</div>` : ''}` },
      { t: 'الوظيفة الأساسية', h: r => esc(tr(CR_BASE[r.base_role] || r.base_role)) },
      { t: 'الصلاحيات', h: r => `<span class="small">${r.perms.map(p => esc(tr(FPERMS[p] || p))).join('، ')}${r.grants.length ? ' · <b>' + r.grants.map(g => esc(tr(g === 'export' ? 'التصدير' : 'البيانات الحساسة'))).join('، ') + '</b>' : ''}</span>` },
      { t: 'من يحمله', h: r => `<span class="small">${r.holders.map(h => esc(uN(h.name))).join('، ') || '—'}</span>` },
      { t: '', h: r => `<button type="button" class="btn sm" data-cre="${r.id}">${esc(tr('تعديل'))}</button> <button type="button" class="btn sm" data-cra="${r.id}">${esc(tr('إسناد'))}</button>` }], rows, { empty: 'لا توجد أدوار مخصصة بعد' })}</div>`;
  const form = r => {
    const pk = Object.keys(FPERMS);
    modal(r ? tr('تعديل دور') : tr('دور جديد'), `<div class="fg">${field('اسم الدور', inp('name', r ? r.name : '', 'required maxlength="80"'))}${field('الاسم بالإنجليزي', inp('name_en', r ? r.name_en || '' : '', 'maxlength="80" dir="ltr"'))}
      ${field('الوظيفة الأساسية', `<select name="base">${Object.entries(CR_BASE).map(([k, t]) => opt(k, tr(t), r ? r.base_role : 'accountant')).join('')}</select>`)}
      ${field('ملاحظة', inp('note', r ? r.note || '' : '', 'maxlength="500"'))}</div>
      <p class="small" style="margin:8px 0 4px"><b>${esc(tr('الصلاحيات'))}</b></p><div class="row" style="flex-wrap:wrap;gap:6px 14px">${pk.map(p => `<label class="row small" style="gap:4px"><input type="checkbox" name="p_${p}" style="width:auto"${r && r.perms.includes(p) ? ' checked' : ''}> ${esc(tr(FPERMS[p]))}</label>`).join('')}</div>
      <p class="small" style="margin:10px 0 4px"><b>${esc(tr('أذونات إضافية'))}</b></p>
      <label class="row small" style="gap:4px"><input type="checkbox" name="g_export" style="width:auto"${r && r.grants.includes('export') ? ' checked' : ''}> ${esc(tr('التصدير حين تقيّده المنشأة'))}</label>
      ${has('owner', 'admin') ? `<label class="row small" style="gap:4px"><input type="checkbox" name="g_sens" style="width:auto"${r && r.grants.includes('sens') ? ' checked' : ''}> ${esc(tr('رؤية الهوية والآيبان والرواتب كاملة'))}</label>` : ''}
      ${r ? `<label class="row small" style="gap:4px;margin-top:8px"><input type="checkbox" name="active" style="width:auto"${r.active ? ' checked' : ''}> ${esc(tr('فعّال'))}</label>` : ''}`, { wide: true, onOk: async f => {
        await db.rpc('custom_role_save', { p_company: S.cid, p_id: r ? r.id : null, p_name: f.name, p_name_en: f.name_en, p_base: f.base, p_perms: pk.filter(p => f['p_' + p]),
          p_grants: ['export', 'sens'].filter(g => f['g_' + g] || (g === 'sens' && !has('owner', 'admin') && r && r.grants.includes('sens'))), p_note: f.note, p_active: r ? !!f.active : true });
        toast(tr('تم الحفظ')); route(); } });
  };
  $('#crn', page).onclick = () => form(null);
  $('#crx', page).onclick = () => exportMenu($('#crbox', page), tr('الأدوار المخصصة'));
  $$('[data-cre]', page).forEach(b => b.onclick = () => form(rows.find(x => x.id === b.dataset.cre)));
  $$('[data-cra]', page).forEach(b => b.onclick = () => { const r = rows.find(x => x.id === b.dataset.cra);
    const cand = mem.filter(m => m.role !== 'owner' && m.user_id !== S.session.user.id);
    modal(tr('إسناد الدور') + ': ' + uN(r.name), `<p class="muted small">${esc(tr('يأخذ الشخص الوظيفة الأساسية وصلاحيات الدور بدل صلاحياته الحالية.'))}</p>
      ${field('الشخص', `<select name="u" required><option value="">—</option>${cand.map(m => opt(m.user_id, who(m) + (m.custom_role_id === r.id ? ' ✓' : ''))).join('')}</select>`)}
      <label class="row small" style="gap:4px"><input type="checkbox" name="off" style="width:auto"> ${esc(tr('فك الربط بالدور (تبقى صلاحياته الحالية)'))}</label>`, { onOk: async f => {
        if (!f.u) throw new Error(tr('اختر الشخص'));
        await db.rpc('custom_role_assign', { p_company: S.cid, p_user: f.u, p_role: f.off ? null : r.id }); toast(tr('تم الحفظ')); route(); } }); });
};

/* ---------- security and audit ---------- */
const SA_TABS = [['sessions', 'الجلسات النشطة'], ['logins', 'سجل الدخول'], ['ips', 'قيود عناوين IP'], ['approvals', 'من اعتمد ماذا ومتى'], ['siem', 'تصدير السجلات (SIEM)'],
  ['trash', 'سلة المحذوفات'], ['copy', 'استعادة من نسخة'], ['privacy', 'الخصوصية والتصدير'], ['mail', 'بريد المنشأة الصادر']];
const SA_AREA = { requests: 'طلبات الموظفين', appr: 'اعتماد المستندات المالية', solo: 'اعتماد المالك وحده', payroll: 'مسير الرواتب', settlement: 'المخالصة النهائية', petty: 'العهد النقدية',
  payment_batch: 'دفعات السداد', card: 'بطاقات المنشأة', iban: 'تغيير حساب مورد', salary_review: 'مراجعة الرواتب', journal: 'قيود يدوية', commission: 'العمولات', transfer: 'طلبات التحويل',
  supply: 'طلبات المستلزمات', budget: 'موازنات الأقسام' };
const SA_DEC = { approved: ['اعتمد', 'ok'], rejected: ['رفض', 'bad'], returned: ['أعاد للتعديل', 'wait'], posted: ['رحّل', 'ok'], paid: ['اعتمد', 'ok'], done: ['اعتمد', 'ok'] };
const saDate = (k, v) => inp(k, v, 'type="date" required');
const saTs = v => `<span class="num small">${esc(saT(v))}</span>`;
// 0421: the copy the owner downloaded from the settings is opened on his device and compared with the company as it is now. Only record
// numbers are sent; what comes back is taken from the company's own log, never from the file, and nothing that exists now is overwritten
function copyTab(box) {
  box.innerHTML = `<div class="card"><h2 style="margin-top:0">${esc(tr('استعادة من نسخة محفوظة'))}</h2><p class="muted small">${esc(tr('افتح ملف النسخة الكاملة (JSON) الذي نزّلته من قبل. يقارنه وعد بما في النظام الآن، ويعرض ما حُذف بعدها لتعيده. لا يُستبدل أي سجل موجود، ولا يُرفع الملف: يُقرأ على جهازك.'))}</p>
    <div class="row" style="gap:8px;flex-wrap:wrap"><label class="btn pri" style="margin:0;color:var(--prim-ink)">${esc(tr('اختيار ملف النسخة'))}<input type="file" id="cpf" accept=".json,application/json" hidden></label><a class="btn" href="#/settings">${esc(tr('تنزيل نسخة جديدة من الإعدادات'))}</a></div>
    <div id="cpp" class="small muted" role="status" style="margin-top:8px"></div><div id="cpr" style="margin-top:10px"></div></div>`;
  const say = t => { const e = $('#cpp', box); if (e) e.textContent = t; }, name = t => (typeof EXP_T !== 'undefined' && EXP_T[t] ? expPick(EXP_T[t]) : t);
  const lab = r => String(r.full_name || r.name || r.title || r.no || r.code || r.subject || r.memo || r.date || r.id || '').slice(0, 120);
  $('#cpf', box).onchange = async ev => {
    const file = ev.target.files[0]; ev.target.value = ''; if (!file) return; $('#cpr', box).innerHTML = '';
    try {
      if (/\.zip$/i.test(file.name)) throw new Error(tr('هذا ملف Excel المضغوط. اختر ملف النسخة الكاملة (JSON)'));
      if (file.size > 400 * 1048576) throw new Error(tr('الملف أكبر من أن يُفتح في المتصفح (400 ميجابايت)'));
      say(tr('يُقرأ الملف…')); let d; try { d = JSON.parse(await file.text()); } catch (e) { throw new Error(tr('الملف ليس نسخة من وعد')); }
      if (!d || !d.tables || !d.company_id) throw new Error(tr('الملف ليس نسخة من وعد'));
      if (d.company_id !== S.cid) throw new Error(tr('هذه نسخة منشأة أخرى'));
      const T = Object.entries(d.tables).filter(([, r]) => Array.isArray(r) && r.length && r[0].id != null), out = []; let at = 0, skip = 0;
      const one = async ([t, rows]) => { const by = new Map(rows.map(r => [String(r.id), r])), ids = [...by.keys()]; let gone = [];
        for (let i = 0; i < ids.length; i += 5000) { const x = await db.rpc('copy_check', { p_company: S.cid, p_table: t, p_ids: ids.slice(i, i + 5000) }); if (x == null) { skip++; gone = null; break; } gone.push(...x); }
        say(tr('تُقارن الجداول') + ' ' + (++at) + ' / ' + T.length); if (gone && gone.length) out.push({ t, n: rows.length, gone: gone.map(g => Object.assign(g, { l: lab(by.get(g.id)) })) }); };
      const q = T.slice(); await Promise.all([0, 1, 2, 3].map(async () => { while (q.length) await one(q.shift()); }));
      if (!box.isConnected) return;
      const can = out.reduce((a, x) => a + x.gone.filter(g => g.audit).length, 0), no = out.reduce((a, x) => a + x.gone.filter(g => !g.audit).length, 0);
      say(tr('تاريخ النسخة') + ': ' + saT(d.exported_at) + ' · ' + tr('جداول قورنت') + ': ' + (T.length - skip));
      if (!out.length) { $('#cpr', box).innerHTML = `<div class="note ok" id="cpok">${esc(tr('كل سجلات النسخة موجودة في النظام. لا شيء ناقص.'))}</div>`; return; }
      out.sort((a, b) => b.gone.length - a.gone.length);
      const list = out.flatMap(x => x.gone.map(g => Object.assign({ t: x.t }, g))).sort((a, b) => !!b.audit - !!a.audit || String(b.at || '').localeCompare(String(a.at || '')));
      $('#cpr', box).innerHTML = `<div class="grid" style="margin-bottom:10px"><div class="card kpi"><div class="muted small">${esc(tr('حُذف بعد النسخة ويمكن إعادته'))}</div><div class="v num">${can}</div></div><div class="card kpi"><div class="muted small">${esc(tr('ناقص ولا يُعاد من هنا'))}</div><div class="v num">${no}</div></div></div>
        ${no ? `<p class="small muted">${esc(tr('ما لا يُعاد من هنا: ما حذفه النظام حسب قواعد الاحتفاظ والخصوصية، وما لا يُسجَّل حذفه في سجل التدقيق. بياناته باقية في ملفك.'))}</p>` : ''}
        ${tbl([{ t: 'الجدول', h: x => esc(name(x.t)) }, { t: 'السجل', h: x => `<span data-nt>${esc(x.l)}</span>` }, { t: 'حُذف', h: x => x.at ? saTs(x.at) : '—' }, { t: 'حذفه', h: x => esc(x.by || '—') },
          { t: '', h: x => x.audit ? `<button type="button" class="btn sm" data-cpr="${x.audit}">${esc(tr('استعادة'))}</button>` : `<span class="muted small">${esc(tr('من الملف فقط'))}</span>` }], list)}`;
      $$('[data-cpr]', box).forEach(b => b.onclick = async () => { try { const n = await busy(b, () => db.rpc('trash_restore', { p_company: S.cid, p_audit: +b.dataset.cpr })); toast(tr('استُعيد') + ': ' + n); b.disabled = true; b.textContent = tr('أُعيد'); } catch (e) { toast(e.message); } });
    } catch (e) { say(''); $('#cpr', box).innerHTML = `<div class="note bad" role="alert">${esc(tr(e.message))}</div>`; }
  };
}
VIEWS['#/secaudit'] = async (page, arg, q) => {
  if (!has('owner', 'admin')) { page.innerHTML = `<div class="empty">${esc(tr('للمالك ومدير النظام فقط'))}</div>`; return; }
  const tab = (q && q.get('t')) || 'sessions';
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('الأمان والتدقيق'))}</h1><div class="muted">${esc(tr('من دخل ومن أين، ومن اعتمد ماذا، والمحذوفات، وقيود الدخول والتصدير.'))}</div></div></div>
    <nav class="tabs ctabs" style="margin-bottom:12px;flex-wrap:wrap">${SA_TABS.map(([k, t]) => `<a href="#/secaudit?t=${k}" class="${k === tab ? 'on' : ''}">${esc(tr(t))}</a>`).join('')}</nav><div id="sabody"></div>`;
  const box = $('#sabody', page), td = today(), m30 = new Date(Date.now() - 30 * 864e5).toISOString().slice(0, 10);
  const period = (id, from, to, extra = '') => `<div class="row" style="gap:8px;align-items:end;flex-wrap:wrap;margin-bottom:10px">${field('من', saDate('f', from))}${field('إلى', saDate('t', to))}${extra}<button type="button" class="btn" id="${id}">${esc(tr('عرض'))}</button><button type="button" class="btn" id="${id}x">${esc(tr('تصدير وطباعة'))}</button></div>`;
  if (tab === 'sessions') {
    const ss = await db.rpc('company_sessions', { p_company: S.cid }).catch(() => []);
    box.innerHTML = `<div class="card"><p class="muted small" style="margin-top:0">${esc(tr('كل جهاز دخل به أحد من منشأتك ولم يخرج. أنهِ جلسة جهاز مفقود أو موظف غادر، أو أخرج الشخص من كل أجهزته.'))}</p>
      ${tbl([{ t: 'الشخص', h: x => esc(uN(x.name) || '') + ` <span class="muted small">${esc(tr(ROLES[x.role] || x.role))}</span>` }, { t: 'الجهاز', h: x => esc(typeof uaShort === 'function' ? uaShort(x.ua) : x.ua) + (x.current ? ` <span class="badge ok">${esc(tr('هذا الجهاز'))}</span>` : '') },
        { t: 'عنوان IP', h: x => `<span class="num" dir="ltr">${esc(x.ip || '—')}</span>` }, { t: 'بدأت', h: x => saTs(x.created_at) }, { t: 'آخر نشاط', h: x => saTs(x.last) },
        { t: '', h: x => x.mine ? '' : `<button type="button" class="btn sm" data-se="${esc(x.id)}" data-u="${esc(x.user_id)}">${esc(tr('إنهاء'))}</button> <button type="button" class="btn sm danger" data-sa="${esc(x.user_id)}">${esc(tr('كل أجهزته'))}</button>` }], ss, { empty: 'لا توجد جلسات' })}</div>`;
    $$('[data-se]', box).forEach(b => b.onclick = async () => { try { await db.rpc('company_session_end', { p_company: S.cid, p_user: b.dataset.u, p_session: b.dataset.se }); toast(tr('أُنهيت الجلسة')); route(); } catch (e) { toast(e.message); } });
    $$('[data-sa]', box).forEach(b => b.onclick = async () => { if (!await confirmBox(tr('خروج من كل الأجهزة'), tr('تُنهى كل جلسات هذا الشخص، ويلزمه الدخول من جديد.'), tr('تأكيد'))) return;
      try { const n = await db.rpc('company_session_end', { p_company: S.cid, p_user: b.dataset.sa, p_session: null }); toast(tr('أُنهيت الجلسات') + ': ' + (n || 0)); route(); } catch (e) { toast(e.message); } });
  } else if (tab === 'logins') {
    box.innerHTML = `<div class="card">${period('lgo', m30, td, `<label class="row small" style="gap:4px;margin-bottom:8px"><input type="checkbox" id="lgf" style="width:auto"> ${esc(tr('المحاولات الفاشلة فقط'))}</label>`)}<div id="lgr"></div>
      <p class="muted small">${esc(tr('يُسجَّل كل دخول ناجح، وكل محاولة فاشلة لحساب في منشأتك. تُحفظ 400 يوم.'))}</p></div>`;
    const load = async () => { try { const r = await db.rpc('company_logins', { p_company: S.cid, p_from: $('[name=f]', box).value, p_to: $('[name=t]', box).value, p_failed: $('#lgf', box).checked });
      $('#lgr', box).innerHTML = tbl([{ t: 'الوقت', h: x => saTs(x.at) }, { t: 'الشخص', h: x => esc(uN(x.name) || '') }, { t: 'النتيجة', h: x => x.ok ? `<span class="badge ok">${esc(tr('نجح'))}</span>` : `<span class="badge bad">${esc(tr('فشل'))}</span>` },
        { t: 'الطريقة', h: x => esc(x.method || '') }, { t: 'عنوان IP', h: x => `<span class="num" dir="ltr">${esc(x.ip || '—')}</span>` }, { t: 'الجهاز', h: x => esc(typeof uaShort === 'function' ? uaShort(x.ua) : (x.ua || '')) }], r, { empty: 'لا يوجد دخول في الفترة' }); } catch (e) { toast(e.message); } };
    $('#lgo', box).onclick = load; $('#lgox', box).onclick = () => exportMenu($('#lgr', box), tr('سجل الدخول')); load();
  } else if (tab === 'ips') {
    const [co] = await db.get('companies', { id: 'eq.' + S.cid, select: 'allowed_ips' }).catch(() => [{}]), st = await db.rpc('ip_state').catch(() => ({}));
    const keys = await db.get('api_keys', { company_id: 'eq.' + S.cid, revoked_at: 'is.null', select: 'id,name,prefix,allowed_ips' }).catch(() => []);
    box.innerHTML = `<div class="card"><h2>${esc(tr('عناوين الدخول المسموحة للإدارة'))}</h2><p class="muted small" style="margin-top:0">${esc(tr('اكتب عناوين أو نطاقات شبكة منشأتك (مثل 212.100.1.0/24). من له صلاحية إدارية ويدخل من خارجها تتوقف صلاحياته حتى يعود لشبكة المنشأة. الموظفون والمالك غير مقيدين. اتركها فارغة للسماح من كل مكان.'))}</p>
      <p class="small">${esc(tr('عنوانك الآن'))}: <b class="num" dir="ltr">${esc(st.ip || '—')}</b></p>
      ${field('العناوين (واحد في كل سطر)', `<textarea id="ipl" rows="4" dir="ltr">${esc((co.allowed_ips || []).join('\n'))}</textarea>`)}<button type="button" class="btn pri" id="ips">${esc(tr('حفظ'))}</button></div>
      <div class="card"><h2>${esc(tr('عناوين مفاتيح الربط (API)'))}</h2>${tbl([{ t: 'المفتاح', h: k => esc(uN(k.name)) + ` <span class="num muted small">${esc(k.prefix)}…</span>` },
        { t: 'العناوين المسموحة', h: k => `<span class="num small" dir="ltr">${esc((k.allowed_ips || []).join(', ') || tr('الكل'))}</span>` }, { t: '', h: k => `<button type="button" class="btn sm" data-ki="${k.id}">${esc(tr('تعديل'))}</button>` }], keys, { empty: 'لا توجد مفاتيح', search: false })}</div>`;
    const lines = s => s.split(/[\n,،]+/).map(x => x.trim()).filter(Boolean);
    $('#ips', box).onclick = async ev => { try { await busy(ev.target, () => db.rpc('allowed_ips_set', { p_company: S.cid, p_ips: lines($('#ipl', box).value) })); toast(tr('تم الحفظ')); route(); } catch (e) { toast(e.message); } };
    $$('[data-ki]', box).forEach(b => b.onclick = () => { const k = keys.find(x => x.id === b.dataset.ki);
      modal(tr('عناوين المفتاح') + ': ' + uN(k.name), field('العناوين (واحد في كل سطر، فارغ = الكل)', `<textarea name="l" rows="4" dir="ltr">${esc((k.allowed_ips || []).join('\n'))}</textarea>`), { onOk: async f => {
        await db.rpc('api_key_ips_set', { p_key: k.id, p_ips: lines(f.l || '') }); toast(tr('تم الحفظ')); route(); } }); });
  } else if (tab === 'approvals') {
    box.innerHTML = `<div class="card">${period('apo', m30, td)}<div id="apr"></div><p class="muted small">${esc(tr('من سجلات الاعتماد في كل الأقسام: الطلبات والمستندات المالية والرواتب والمالية والمخزون. للمدقق الداخلي والخارجي.'))}</p></div>`;
    const load = async () => { try { const r = await db.rpc('approvals_report', { p_company: S.cid, p_from: $('[name=f]', box).value, p_to: $('[name=t]', box).value });
      $('#apr', box).innerHTML = tbl([{ t: 'الوقت', h: x => saTs(x.at) }, { t: 'المجال', h: x => esc(tr(SA_AREA[x.area] || x.area)) }, { t: 'المستند', h: x => esc(x.doc || '') },
        { t: 'القرار', h: x => { const [t, c] = SA_DEC[x.decision] || [x.decision, '']; return `<span class="badge ${c}">${esc(tr(t))}</span>`; } }, { t: 'بواسطة', h: x => esc(uN(x.name) || '') }, { t: 'ملاحظة', h: x => `<span class="small">${esc(uN(x.note) || '')}</span>` }], r, { empty: 'لا توجد اعتمادات في الفترة' }); } catch (e) { toast(e.message); } };
    $('#apo', box).onclick = load; $('#apox', box).onclick = () => exportMenu($('#apr', box), tr('تقرير الاعتمادات'), tr('من اعتمد ماذا ومتى')); load();
  } else if (tab === 'siem') {
    box.innerHTML = `<div class="card"><h2>${esc(tr('ملف للنظام الأمني لدى المنشأة'))}</h2><p class="muted small" style="margin-top:0">${esc(tr('التغييرات والاطلاع والتصدير والدخول في ملف واحد بصيغة يقرؤها نظام مراقبة الأمن (SIEM): JSON Lines أو CEF أو CSV. 92 يوما في الملف الواحد.'))}</p>
      <div class="row" style="gap:8px;align-items:end;flex-wrap:wrap">${field('من', saDate('f', m30))}${field('إلى', saDate('t', td))}${field('الصيغة', `<select id="sfmt">${opt('jsonl', 'JSON Lines')}${opt('cef', 'CEF')}${opt('csv', 'CSV')}</select>`)}<button type="button" class="btn pri" id="sdl">${esc(tr('تنزيل'))}</button></div></div>
      <div class="card"><h2>${esc(tr('سحب آلي من نظامكم'))}</h2><p class="small">${esc(tr('أنشئ مفتاح ربط بصلاحية «سجلات الأمن (audit)» من إعدادات المنشأة ← الربط البرمجي، ثم يطلب نظامكم كل بضع دقائق:'))}</p>
      <pre dir="ltr" class="small" style="white-space:pre-wrap;background:var(--line);color:var(--ink);padding:10px;border-radius:8px">POST ${esc(CFG.url)}/rest/v1/rpc/api_audit
apikey: &lt;anon key&gt;
{"p_key": "waad_…", "p_since": "2026-12-01T00:00:00Z", "p_limit": 1000}</pre>
      <p class="muted small">${esc(tr('يعيد حتى 1000 حدث بعد الوقت المعطى، وأحدث وقت في الرد هو بداية الطلب التالي. ألف طلب في الساعة لكل مفتاح، ويمكن تقييد المفتاح بعناوين IP.'))}</p></div>`;
    $('#sdl', box).onclick = async ev => { try { const f = $('[name=f]', box).value, t = $('[name=t]', box).value, k = $('#sfmt', box).value;
      const ev2 = await busy(ev.target, () => db.rpc('audit_feed', { p_company: S.cid, p_from: f, p_to: t }));
      const txt = siemText(ev2, k, S.company && S.company.name); anSave(new Blob([txt], { type: k === 'csv' ? 'text/csv;charset=utf-8' : 'text/plain;charset=utf-8' }), 'waad-security-' + f + '_' + t + '.' + (k === 'csv' ? 'csv' : k === 'cef' ? 'cef' : 'jsonl'));
      accessNote('export', { ref: 'siem', label: 'SIEM ' + k.toUpperCase() + ' ' + f + ' – ' + t }); if (ev2.length >= 1000) toast(tr('وصل الملف 1000 حدث: قصّر الفترة لتنزيل الباقي')); } catch (e) { toast(e.message); } };
  } else if (tab === 'trash') {
    box.innerHTML = `<div class="card">${period('tro', m30, td)}<div id="trr"></div><p class="muted small">${esc(tr('السجلات المحذوفة كما حُفظت في سجل التدقيق. الاستعادة ترجع السجل وكل ما حُذف معه في اللحظة نفسها. لا تُستعاد الصلاحيات والمستخدمون ومفاتيح الربط. المرفقات الكبيرة لا تُحفظ في السجل.'))}</p></div>`;
    const load = async () => { try { const r = await db.rpc('trash_list', { p_company: S.cid, p_from: $('[name=f]', box).value, p_to: $('[name=t]', box).value });
      $('#trr', box).innerHTML = tbl([{ t: 'حُذف', h: x => saTs(x.at) }, { t: 'الجدول', h: x => esc(typeof EXP_T !== 'undefined' && EXP_T[x.entity] ? expPick(EXP_T[x.entity]) : x.entity) }, { t: 'السجل', h: x => esc(uN(x.label) || x.entity_id || '') + (x.group > 1 ? ` <span class="muted small">+${x.group - 1}</span>` : '') },
        { t: 'حذفه', h: x => esc(x.by || '') }, { t: '', h: x => `<button type="button" class="btn sm" data-tr="${x.id}">${esc(tr('استعادة'))}</button>` }], r, { empty: 'لا توجد محذوفات في الفترة' });
      $$('[data-tr]', box).forEach(b => b.onclick = async () => { try { const n = await busy(b, () => db.rpc('trash_restore', { p_company: S.cid, p_audit: +b.dataset.tr })); toast(tr('استُعيد') + ': ' + n); load(); } catch (e) { toast(e.message); } }); } catch (e) { toast(e.message); } };
    $('#tro', box).onclick = load; $('#trox', box).onclick = () => exportMenu($('#trr', box), tr('سلة المحذوفات')); load();
  } else if (tab === 'copy') { copyTab(box);
  } else if (tab === 'privacy') {
    const [co] = await db.get('companies', { id: 'eq.' + S.cid, select: 'mask_sensitive,export_restricted' }).catch(() => [{}]), gl = await db.rpc('member_grants_list', { p_company: S.cid }).catch(() => []);
    box.innerHTML = `<div class="card"><label class="row" style="gap:6px"><input type="checkbox" id="pvm" style="width:auto"${co.mask_sensitive ? ' checked' : ''}> <b>${esc(tr('إخفاء أرقام الهوية والآيبان والرواتب على الشاشة'))}</b></label>
      <p class="muted small">${esc(tr('تظهر مخفية إلا آخر أرقامها في ملف الموظف. المالك ومدير النظام ومن له إذن «البيانات الحساسة» يظهرونها بزر، ويُسجَّل الإظهار في سجل الوصول.'))}</p>
      <p class="small"><a class="btn sm" href="#/fieldprivacy">${esc(tr('إخفاء من قاعدة البيانات نفسها: اختر من يرى الهوية والآيبان والأجور'))}</a></p>
      <p class="note small">${esc(tr('إخفاء على الشاشة فقط وليس حماية للبيانات'))}. ${esc(tr('من يملك صلاحية ملفات الموظفين أو الرواتب يصل إليها في التقارير والملفات والربط البرمجي'))}.</p>
      <label class="row" style="gap:6px"><input type="checkbox" id="pvx" style="width:auto"${co.export_restricted ? ' checked' : ''}> <b>${esc(tr('التصدير بإذن فقط'))}</b></label>
      <p class="muted small">${esc(tr('لا يصدّر القوائم (Excel وCSV وWord وPDF وPowerPoint والطباعة) إلا المالك ومدير النظام ومن له إذن «التصدير». كل ملف يحمل اسم من صدّره ووقته، ويُسجَّل في سجل الوصول.'))} ${esc(tr('يمنع أزرار التصدير فقط ولا يمنع النسخ من الشاشة'))}.</p>
      <button type="button" class="btn pri" id="pvs">${esc(tr('حفظ'))}</button></div>
      <div class="card"><h2>${esc(tr('الأذونات لكل شخص'))}</h2>${tbl([{ t: 'الشخص', h: x => esc(uN(x.name) || '') + ` <span class="muted small">${esc(tr(ROLES[x.role] || x.role))}</span>` },
        { t: 'التصدير', h: x => `<input type="checkbox" data-g="export" data-u="${x.user_id}" aria-label="${esc(tr('التصدير') + ' · ' + (uN(x.name) || ''))}" style="width:auto"${x.export ? ' checked' : ''}>` },
        { t: 'البيانات الحساسة', h: x => `<input type="checkbox" data-g="sens" data-u="${x.user_id}" aria-label="${esc(tr('البيانات الحساسة') + ' · ' + (uN(x.name) || ''))}" style="width:auto"${x.sens ? ' checked' : ''}>` }], gl, { empty: 'لا يوجد أشخاص بصلاحيات إدارية' })}</div>`;
    $('#pvs', box).onclick = async ev => { try { await busy(ev.target, () => db.rpc('privacy_set', { p_company: S.cid, p_mask: $('#pvm', box).checked, p_restrict: $('#pvx', box).checked })); PRIV = null; toast(tr('تم الحفظ')); } catch (e) { toast(e.message); } };
    $$('[data-g]', box).forEach(c => c.onchange = async () => { try { await db.rpc('member_grant_set', { p_company: S.cid, p_user: c.dataset.u, p_kind: c.dataset.g, p_on: c.checked }); toast(tr('تم الحفظ')); } catch (e) { c.checked = !c.checked; toast(e.message); } });
  } else if (tab === 'mail') {
    const [mb] = await db.get('company_mail_out', { company_id: 'eq.' + S.cid }).catch(() => []);
    const ST = { test: ['بانتظار رسالة الاختبار (خلال 10 دقائق)', 'wait'], ok: ['يعمل', 'ok'], auth: ['رُفض اسم المستخدم أو كلمة المرور', 'bad'], connect: ['تعذر الاتصال بالخادم', 'bad'], error: ['خطأ في الإرسال', 'bad'] };
    box.innerHTML = `<div class="card"><h2>${esc(tr('الرسائل الخارجية من بريد منشأتك'))}</h2><p class="muted small" style="margin-top:0">${esc(tr('العقود المرسلة للتوقيع، وروابط بوابة المجلس وبوابة الموردين تخرج من بريد منشأتك بدل بريد وعد، فيرد المستلم عليكم مباشرة. يلزم بريد على نطاق منشأتك وكلمة مرور تطبيق (Google Workspace: حسابك ← الأمان ← كلمات مرور التطبيقات). Microsoft 365 يعمل فقط إذا فعّل مدير حسابكم إرسال SMTP المصادق (للتحقق مع مزودكم).'))}</p>
      ${mb ? `<p>${esc(tr('الحالة'))}: ${mb.enabled ? `<span class="badge ${(ST[mb.status] || ['', ''])[1]}">${esc(tr((ST[mb.status] || [mb.status])[0]))}</span>` : `<span class="badge">${esc(tr('موقوف'))}</span>`} · <span class="num" dir="ltr">${esc(mb.email)}</span>${mb.sent ? ' · ' + esc(tr('أُرسل')) + ' <span class="num">' + mb.sent + '</span>' : ''}</p>` : ''}
      <div class="fg">${field('البريد المرسل منه', inp('me', mb ? mb.email : '', 'dir="ltr" placeholder="hr@company.com.sa"'))}${field('اسم المرسل', inp('mn', mb ? mb.from_name || '' : (S.company && S.company.name) || ''))}
        ${field('خادم SMTP', inp('mh', mb ? mb.host : 'smtp.gmail.com', 'dir="ltr"'))}${field('المنفذ', `<select name="mp">${opt(465, '465 (SSL)', mb ? mb.port : 465)}${opt(587, '587 (STARTTLS)', mb ? mb.port : 465)}</select>`)}
        ${field('اسم المستخدم', inp('mu', mb ? mb.username : '', 'dir="ltr"'))}${field(mb ? 'كلمة مرور التطبيق (اتركها فارغة لإبقائها)' : 'كلمة مرور التطبيق', '<input name="mw" type="password" autocomplete="new-password" dir="ltr">')}</div>
      <div class="row" style="gap:8px;margin-top:8px"><button type="button" class="btn pri" id="mbs">${esc(tr('حفظ وإرسال رسالة اختبار إلى بريدي'))}</button>${mb && mb.enabled ? `<button type="button" class="btn danger" id="mbo">${esc(tr('إيقاف وحذف كلمة المرور'))}</button>` : ''}</div>
      <p class="muted small">${esc(tr('كلمة المرور لا تظهر لأحد في وعد ولا في أي شاشة أو تصدير؛ يقرؤها خادم الإرسال فقط. حتى ينجح الاختبار تخرج الرسائل من بريد وعد كما هي اليوم.'))}</p>
      <p class="muted small">${esc(tr('التقارير الدورية للمستلمين من خارج النظام تخرج من بريد منشأتك فقط'))}. ${esc(tr('وبدونه تُحفظ نسخة كل تقرير برابطها في التقارير المرسلة لترسلها بنفسك'))}.</p></div>`;
    const v = n => ($(`[name=${n}]`, box) || {}).value;
    $('#mbs', box).onclick = async ev => { try { await busy(ev.target, () => db.rpc('company_mail_out_set', { p_company: S.cid, p_email: v('me'), p_name: v('mn'), p_host: v('mh'), p_port: +v('mp'), p_user: v('mu'), p_password: v('mw') || null })); toast(tr('حُفظ، تصلك رسالة الاختبار خلال 10 دقائق')); route(); } catch (e) { toast(e.message); } };
    if ($('#mbo', box)) $('#mbo', box).onclick = async () => { if (!await confirmBox(tr('إيقاف بريد المنشأة'), tr('تعود الرسائل لتخرج من بريد وعد، وتُحذف كلمة المرور.'), tr('إيقاف'))) return;
      try { await db.rpc('company_mail_out_off', { p_company: S.cid }); toast(tr('أُوقف')); route(); } catch (e) { toast(e.message); } };
  }
};

/* ---------- my sign-ins (on «أجهزتي وجلساتي») ---------- */
{ const base = VIEWS['#/sessions'];
  if (base) VIEWS['#/sessions'] = async (page, arg, q) => {
    await base(page, arg, q);
    const ls = await db.rpc('my_logins').catch(() => []), c = document.createElement('div'); c.className = 'card';
    c.innerHTML = `<h2>${esc(tr('آخر دخولك'))}</h2>${tbl([{ t: 'الوقت', h: x => saTs(x.at) }, { t: 'النتيجة', h: x => x.ok ? `<span class="badge ok">${esc(tr('نجح'))}</span>` : `<span class="badge bad">${esc(tr('فشل'))}</span>` },
      { t: 'عنوان IP', h: x => `<span class="num" dir="ltr">${esc(x.ip || '—')}</span>` }, { t: 'الجهاز', h: x => esc(typeof uaShort === 'function' ? uaShort(x.ua) : (x.ua || '')) }], ls, { empty: 'لا يوجد', search: false })}
      <p class="muted small">${esc(tr('إن رأيت محاولة لا تعرفها فغيّر كلمة المرور وفعّل التحقق بخطوتين.'))} <a href="#/notifprefs">${esc(tr('إعدادات التنبيهات'))}</a></p>`;
    page.appendChild(c);
  };
}

/* ---------- notification settings ---------- */
let NPREF = null;
// core.js loadNotifs: what this person muted in the bell (a category the company keeps on stays)
function notifFilter(out) {
  const p = NPREF && NPREF.cid === S.cid ? NPREF.v : null; if (!p || !(p.muted_app || []).length) return out;
  const forced = new Set(p.forced || []), muted = new Set((p.muted_app || []).filter(k => !forced.has(k)));
  return out.filter(x => !muted.has(notifCatOf(x.h)));
}
async function notifPrefsLoad() { if (!S.cid) return; const v = await db.rpc('notif_prefs_me', { p_company: S.cid }).catch(() => null); NPREF = { cid: S.cid, v }; }
VIEWS['#/notifprefs'] = async page => {
  await notifPrefsLoad(); const p = (NPREF && NPREF.v) || {}, forced = new Set(p.forced || []), hrs = [...Array(24).keys()];
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('إعدادات التنبيهات'))}</h1><div class="muted">${esc(tr('اختر ما يصلك في جرس التنبيهات وما يصل جوالك، وساعات الهدوء التي تؤجَّل فيها تنبيهات الجوال.'))}</div></div></div>
    <div class="card"><div class="tw"><table><thead><tr><th>${esc(tr('الفئة'))}</th><th>${esc(tr('في النظام'))}</th><th>${esc(tr('على الجوال'))}</th></tr></thead><tbody>
      ${NOTIF_CATS.map(([k, t]) => `<tr><td>${esc(tr(t))}${forced.has(k) ? ` <span class="badge info">${esc(tr('تُبقيه المنشأة'))}</span>` : ''}</td>
        <td><input type="checkbox" data-na="${k}" aria-label="${esc(tr(t) + ' · ' + tr('في النظام'))}" style="width:auto"${!(p.muted_app || []).includes(k) ? ' checked' : ''}${forced.has(k) ? ' disabled' : ''}></td>
        <td><input type="checkbox" data-np="${k}" aria-label="${esc(tr(t) + ' · ' + tr('على الجوال'))}" style="width:auto"${!(p.muted_push || []).includes(k) ? ' checked' : ''}${forced.has(k) ? ' disabled' : ''}></td></tr>`).join('')}</tbody></table></div>
      <div class="row" style="gap:8px;align-items:end;flex-wrap:wrap;margin-top:10px">${field('ساعات الهدوء من', `<select id="nqf"><option value="">—</option>${hrs.map(h => opt(h, String(h).padStart(2, '0') + ':00', p.quiet_from)).join('')}</select>`)}
        ${field('إلى', `<select id="nqt"><option value="">—</option>${hrs.map(h => opt(h, String(h).padStart(2, '0') + ':00', p.quiet_to)).join('')}</select>`)}<button type="button" class="btn pri" id="nps">${esc(tr('حفظ'))}</button></div>
      <p class="muted small">${esc(tr('تنبيهات الجوال في ساعات الهدوء تصل بعدها بتوقيت الرياض. الرسائل لا تخرج عبر واتساب أو SMS.'))}</p></div>
    ${has('owner', 'admin') ? `<div class="card"><h2>${esc(tr('فئات تُبقيها المنشأة لكل موظفيها'))}</h2><p class="muted small" style="margin-top:0">${esc(tr('لا يستطيع أحد كتم هذه الفئات، ولا تؤجلها ساعات الهدوء.'))}</p>
      <div class="row" style="flex-wrap:wrap;gap:6px 14px">${NOTIF_CATS.map(([k, t]) => `<label class="row small" style="gap:4px"><input type="checkbox" data-nf="${k}" style="width:auto"${(p.company_forced || []).includes(k) ? ' checked' : ''}> ${esc(tr(t))}</label>`).join('')}</div>
      <button type="button" class="btn" id="nfs" style="margin-top:8px">${esc(tr('حفظ'))}</button></div>` : ''}`;
  $('#nps', page).onclick = async ev => { const off = a => $$(`[data-${a}]`, page).filter(c => !c.checked && !c.disabled).map(c => c.dataset[a]);
    const qf = $('#nqf', page).value, qt = $('#nqt', page).value;
    try { await busy(ev.target, () => db.rpc('notif_prefs_set', { p_muted_app: off('na'), p_muted_push: off('np'), p_quiet_from: qf === '' ? null : +qf, p_quiet_to: qt === '' ? null : +qt })); await notifPrefsLoad(); toast(tr('تم الحفظ')); } catch (e) { toast(e.message); } };
  if ($('#nfs', page)) $('#nfs', page).onclick = async ev => { try { await busy(ev.target, () => db.rpc('notif_forced_set', { p_company: S.cid, p_cats: $$('[data-nf]', page).filter(c => c.checked).map(c => c.dataset.nf) })); toast(tr('تم الحفظ')); route(); } catch (e) { toast(e.message); } };
};

/* ---------- requests: return for changes, ask a question (hr.js requestDetail calls reqAsksBind) ---------- */
const RQ_ACT = { returned: 'أُعيد للتعديل', clarify: 'استيضاح', answered: 'رد الموظف', resubmitted: 'أعاد الإرسال' };
async function reqAsksBind(d, r, decide) {
  const acts = (await db.get('request_actions', { request_id: 'eq.' + r.id, action: 'in.(returned,clarify,answered,resubmitted)', order: 'at' }).catch(() => [])) || [];
  const mine = r.employee_id && r.employee_id === S.emp, foot = $('.df', d), db_ = $('.db', d); if (!db_) return;
  const c = document.createElement('div'); c.className = 'card'; c.style.cssText = 'margin:12px 0 0;padding:12px';
  let html = acts.length ? `<b class="small">${esc(tr('الاستيضاح والتعديل'))}</b><ul class="small" style="margin:6px 0">${acts.map(a => `<li><b>${esc(tr(RQ_ACT[a.action] || a.action))}</b> ${fdt(a.at)}${a.note ? ' — ' + esc(uN(a.note)) : ''}</li>`).join('')}</ul>` : '';
  if (mine && (r.status === 'returned' || (r.status === 'pending' && r.clarify_open))) {
    html += r.status === 'returned' ? `<p class="small" style="margin:6px 0">${esc(tr('أُعيد طلبك للتعديل. أضف ما طُلب ثم أعد إرساله، أو ألغه.'))}</p>
      ${r.kind === 'leave' && r.from_date ? `<div class="fg">${field('من', `<input type="date" id="rqf" value="${esc(r.from_date)}">`)}${field('إلى', `<input type="date" id="rqt" value="${esc(r.to_date || '')}">`)}</div>` : r.kind === 'expense' ? `<div class="fg">${field('المبلغ', `<input type="number" id="rqm" min="0.01" step="0.01" value="${esc(r.amount)}">`)}</div>` : ''}
      ${field('ملاحظتك عند الإرسال', '<textarea id="rqn" rows="2" maxlength="1000"></textarea>')}<div class="row" style="gap:6px"><button type="button" class="btn pri sm" id="rqs">${esc(tr('أعد الإرسال'))}</button><button type="button" class="btn sm danger" id="rqw">${esc(tr('إلغاء الطلب'))}</button></div>`
      : `${field('ردك على الاستيضاح', '<textarea id="rqa" rows="2" maxlength="1000"></textarea>')}<button type="button" class="btn pri sm" id="rqq">${esc(tr('أرسل الرد'))}</button>`;
  }
  if (decide) html += `<div class="row" style="gap:6px;margin-top:6px"><button type="button" class="btn sm" id="rqr">${esc(tr('إعادة للتعديل'))}</button><button type="button" class="btn sm" id="rqc">${esc(tr('طلب استيضاح'))}</button></div>`;
  if (!html) return;
  c.innerHTML = html; db_.appendChild(c); msgTr(c);
  const after = m => { d.close(); toast(tr(m)); route(); if (typeof refreshCounts === 'function') refreshCounts(); };
  const note = () => ($('#mform', d).note || {}).value || '';
  if ($('#rqr', c)) $('#rqr', c).onclick = async ev => { try { await busy(ev.target, () => db.rpc('request_return', { p_id: r.id, p_note: note() })); after('أُعيد الطلب لصاحبه للتعديل'); } catch (e) { showErr($('#merr', d), e); } };
  if ($('#rqc', c)) $('#rqc', c).onclick = async ev => { try { await busy(ev.target, () => db.rpc('request_clarify', { p_id: r.id, p_question: note() })); after('أُرسل الاستيضاح'); } catch (e) { showErr($('#merr', d), e); } };
  if ($('#rqs', c)) $('#rqs', c).onclick = async ev => { try { await busy(ev.target, () => { const f = $('#rqf', c), t = $('#rqt', c), m = $('#rqm', c), nt = $('#rqn', c).value;   // 0352: other dates or another amount are filed anew with every check
    return f && (f.value !== r.from_date || t.value !== r.to_date) || m && +m.value !== +r.amount ? db.rpc('request_resubmit_as', { p_id: r.id, p_from: f ? blank(f.value) : null, p_to: t ? blank(t.value) : null, p_amount: m ? +m.value : null, p_note: nt }) : db.rpc('request_resubmit', { p_id: r.id, p_note: nt }); }); after('أُعيد إرسال الطلب'); } catch (e) { showErr($('#merr', d), e); } };
  if ($('#rqw', c)) $('#rqw', c).onclick = async ev => { if (!await confirmBox(tr('إلغاء الطلب'), tr('يُلغى الطلب المعاد ولا يعود.'), tr('إلغاء الطلب'))) return; try { await db.rpc('request_withdraw', { p_id: r.id }); toast(tr('أُلغي الطلب')); route(); } catch (e) { toast(e.message); } };
  if ($('#rqq', c)) $('#rqq', c).onclick = async ev => { try { await busy(ev.target, () => db.rpc('request_answer', { p_id: r.id, p_text: $('#rqa', c).value })); after('أُرسل ردك'); } catch (e) { showErr($('#merr', d), e); } };
  if (foot && decide) foot.title = tr('اكتب ما تريد تعديله أو سؤالك في «ملاحظة» ثم اختر');
}

/* ---------- the bell: my returned requests and questions, a management account outside the company's IP ranges ---------- */
async function platNotifs(add, safe) {
  if (!NPREF || NPREF.cid !== S.cid) await safe(notifPrefsLoad());
  const mh = DEMO || ADMIN ? [] : await safe(db.rpc('mail_holds_list', { p_company: S.cid })) || [];   // 0358: an address payslips would go to, written by someone from whom pay is hidden
  if (mh.some(x => x.mine)) add(tr('غُيّر بريدك أو جوالك في ملفك: أكّد أنه لك'), '#/mailholds', { hot: 1, at: mh.find(x => x.mine).at });
  { const o = mh.filter(x => !x.mine); if (o.length) add(tr('بريد أو جوال غيّره من لا يرى الأجور، ينتظر تأكيدك') + ': ' + o.length, '#/mailholds', { hot: 1, at: o[0].at }); }
  const [asks, ip] = await Promise.all([S.emp ? safe(db.rpc('my_request_asks', { p_company: S.cid })) : null, S.role && S.role !== 'employee' ? safe(db.rpc('ip_state')) : null]);
  (asks || []).forEach(a => add(tr(a.status === 'returned' ? 'أُعيد طلبك للتعديل' : 'استيضاح على طلبك') + (a.note ? ': ' + String(a.note).slice(0, 80) : ''), '#/requests', { hot: 1, at: a.at }));
  if (ip && ip.blocked) add(tr('دخلت من عنوان خارج شبكة منشأتك، فصلاحياتك الإدارية موقوفة حتى تعود إليها') + ' (' + (ip.ip || '?') + ')', '#/sessions', { hot: 1 });
}

/* ---------- export: rights, the exporter's mark, PowerPoint (docgen.js exportMenu) ---------- */
async function exportGate() {
  const p = await privGet(); if (!p || p.export_ok !== false) return true;
  modal(tr('التصدير غير مسموح'), `<p>${esc(tr('منشأتك تقصر التصدير والطباعة على من له إذن «التصدير». اطلبه من المالك أو مدير النظام.'))}</p>`, {}); return false;
}
function exportMark() { const n = typeof signerNameMe === 'function' ? signerNameMe() : ((S.myEmp && S.myEmp.full_name) || (S.session && S.session.user && S.session.user.email) || '');
  return tr('صدّره') + ': ' + n + ' — ' + saT(new Date()).slice(0, 16); }
// every table of a block as slides; a block with no table becomes text slides
function blockPptx(root, name, title) {
  const tabs = Array.from(root.querySelectorAll('table')), rowsOf = tb => typeof tableRows === 'function' ? tableRows(tb) : Array.from(tb.rows).map(r => Array.from(r.cells).map(c => c.innerText.trim()));
  const slides = tabs.length ? tabs.map((tb, i) => ({ title: (title || name) + (tabs.length > 1 ? ' ' + (i + 1) : ''), rows: rowsOf(tb).filter(r => r.some(v => String(v).trim())) }))
    : [{ title: title || name, lines: root.innerText.split('\n').map(s => s.trim()).filter(Boolean).slice(0, 140) }];
  const deck = { title: title || name, sub: [(S.company && S.company.name) || '', today()].filter(Boolean).join(' · '), mark: exportMark() + (printLabel() ? ' · ' + printLabel() : ''), rtl: document.documentElement.dir === 'rtl', slides };
  anSave(pptxBlob(deck), name + '.pptx');
}
