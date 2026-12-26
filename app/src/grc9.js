/* ---------- 0338 (chunk f2): governance, risk, audit and quality — fixes and missing parts ----------
   gpTk / gpOtpBar / gpOtpDlg   the external board member's one-time code by e-mail (gov.js gpPublicView): voting, signing,
                                documents, evaluation and disclosure wait for it; the session key stays on the device 12 hours
   grc9Team(box, s)             #/grc «الفرق والإعدادات»: handler exclusions waiting for the owner, the link code switch
   wbxCard(box)                 handler exclusions for the decider (the owner or the independent board member), never a handler
   planRevise(box, pl)          an approved audit plan opens for changes with a written reason, kept with a copy of its items
   qTeamTab(box)                #/quality7 «فريق الجودة»: quality staff reach inspections, CAPA, calibration and reviews
   pushTestBtn() / pushTestBind  «تنبيه تجريبي إلى جوالي»: checks on a real phone that alerts (hearing reminders too) arrive */
const gpSessKey = t => 'waad.gps.' + t;
function gpTk(token) {
  let s = null; try { s = sessionStorage.getItem(gpSessKey(token)); } catch (e) {}
  return s && /^[0-9a-f]{32}$/.test(s) ? token + '.' + s : token;
}
function gpOtpBar(box, token, st, again) {
  if (!st || !st.need) return;
  const ph = box.querySelector('.phead'); if (!ph) return;
  ph.insertAdjacentHTML('afterend', st.ok ? `<div class="note small" id="gpotp">✓ ${esc(tr('تحققت من بريدك: يمكنك التصويت والتوقيع وفتح المستندات من هذا الجهاز لمدة 12 ساعة.'))}</div>`
    : `<div class="card" id="gpotp"><h2>${esc(tr('رمز التحقق'))}</h2><p class="small">${esc(tr('حماية لصوتك وتوقيعك: قبل التصويت أو التوقيع أو فتح المستندات نرسل رمزا لمرة واحدة إلى بريدك المسجل لدى أمانة المجلس.'))}</p>
      ${st.email ? `<button type="button" class="btn pri" id="gpos">${esc(tr('أرسل الرمز إلى بريدي'))}</button> <span class="small muted" dir="ltr">${esc(st.hint || '')}</span>`
        : `<p class="small bad">${esc(tr('لا يوجد بريد مسجل لك. اطلب من أمانة المجلس إضافة بريدك، ثم افتح الرابط مرة أخرى.'))}</p>`}</div>`);
  const b = $('#gpos', box); if (b) b.onclick = () => gpOtpDlg(token, st, again);
}
async function gpOtpDlg(token, st, again) {
  if (!st.email) return toast(tr('لا يوجد بريد مسجل لك. اطلب من أمانة المجلس إضافة بريدك.'));
  let sent;
  try { sent = await db.rpc('gov_link_otp_send', { p_token: token }); }
  catch (e) { if (!/انتظر دقيقة/.test(e.message)) return toast(msgTr(e.message)); sent = { hint: st.hint }; }   // a code sent a moment ago still works
  modal(tr('رمز التحقق'), `<p class="small">${esc(tr('أرسلنا رمزا من ستة أرقام إلى'))} <span dir="ltr">${esc(sent.hint || '')}</span>. ${esc(tr('يصل خلال دقائق، وهو صالح 30 دقيقة.'))}</p>
    <div class="fg">${field('الرمز', '<input name="c" inputmode="numeric" autocomplete="one-time-code" maxlength="6" required dir="ltr">')}</div>`,
    { ok: 'تحقق', onOk: async f => {
      const s = await db.rpc('gov_link_otp_verify', { p_token: token, p_code: String(f.c || '').trim() });
      if (!s) throw new Error(tr('الرمز غير صحيح'));
      try { sessionStorage.setItem(gpSessKey(token), s); } catch (e) {}
      toast(tr('تم التحقق')); again(); } });
}

/* ---- #/grc «الفرق والإعدادات» ---- */
async function grc9Team(box, s) {
  const el = document.createElement('div'); box.append(el);
  if (has('owner')) await wbxCard(el);
  if (!has('owner') || !tierOn('riyada')) return;
  const on = s.gov_otp !== false;
  el.insertAdjacentHTML('beforeend', grcCard('g9o', 'رابط العضو الخارجي في المجلس', '', `<label class="row small" style="gap:8px"><input type="checkbox" id="g9ot" style="width:auto" ${on ? 'checked' : ''}>
    ${esc(tr('رمز لمرة واحدة بالبريد قبل التصويت والتوقيع وفتح المستندات من الرابط الخاص'))}</label>
    <p class="small muted">${esc(tr('يُرسل الرمز إلى بريد العضو المسجل في ملفه، ويبقى الجهاز موثقا 12 ساعة. العضو الذي ليس له بريد لا يصوّت من الرابط حتى يُضاف بريده. إيقافه يجعل الرابط وحده كافيا، ولا ننصح بذلك.'))}</p>`));
  $('#g9ot', el).onchange = async e => { const v = e.target.checked;
    if (!v && !confirm(tr('سيكفي الرابط وحده للتصويت والتوقيع. متابعة؟'))) { e.target.checked = true; return; }
    try { await db.rpc('gov_otp_set', { p_company: S.cid, p_on: v }); toast(tr('تم الحفظ')); } catch (er) { e.target.checked = !v; toast(er.message); } };
}

/* ---- excluding a whistleblowing handler: decided by the owner or the independent member ---- */
const WBX_ST = { pending: ['بانتظار القرار', 'wait'], approved: ['استُبعد', 'ok'], rejected: ['رُفض', ''], self: ['تنحّى بنفسه', ''] };
async function wbxCard(box) {
  let all = false;
  const el = document.createElement('div'); box.append(el);
  const draw = async () => {
    let rows; try { rows = await db.rpc('wb_exclusions_list', { p_company: S.cid, p_all: all }); } catch (e) { el.innerHTML = ''; return; }
    el.innerHTML = grcCard('wbx', 'طلبات استبعاد معالجي البلاغات', `<button type="button" class="btn sm" id="wbxa">${esc(tr(all ? 'المعلّقة فقط' : 'السجل كاملا'))}</button>`,
      tbl([{ t: 'البلاغ', h: x => `<span class="num">${esc(x.case_no)}</span>` }, { t: 'المعالج', h: x => esc(uN(x.name) || '') }, { t: 'طلبه', h: x => esc(x.by || '') + `<div class="small muted num">${esc(dt16(x.asked_at))}</div>` },
        { t: 'السبب', h: x => esc(uN(x.reason) || '') }, { t: 'القرار', h: x => bdg(...WBX_ST[x.status]) + (x.decided_by && x.status !== 'self' ? `<div class="small muted">${esc(x.decided_by)} <span class="num">${esc(dt16(x.decided_at))}</span></div>` : '')
          + (x.status === 'pending' && !x.mine ? ` <button type="button" class="btn sm pri" data-wxo="${x.id}" data-ok="1">${esc(tr('موافقة'))}</button> <button type="button" class="btn sm" data-wxo="${x.id}" data-ok="">${esc(tr('رفض'))}</button>` : '') }],
        rows, { empty: all ? 'لا يوجد' : 'لا توجد طلبات معلّقة' }) + `<p class="small muted">${esc(tr('يقرر الاستبعاد المالك أو العضو المستقل في المجلس، لا المعالجون أنفسهم. ترى هنا رقم البلاغ والسبب فقط، لا مضمون البلاغ. كل استبعاد وتنحٍّ يبقى في السجل.'))}</p>`);
    $('#wbxa', el).onclick = () => { all = !all; draw(); };
    $$('[data-wxo]', el).forEach(b => b.onclick = () => busy(b, async () => { try { await db.rpc('wb_exclude_decide', { p_id: b.dataset.wxo, p_ok: !!b.dataset.ok }); toast(tr('تم الحفظ')); draw(); } catch (e) { toast(e.message); } }));
  };
  await draw();
}

/* ---- the approved audit plan: opened with a reason, approved again ---- */
function planRevise(box, pl) {
  const rv = $('#gprv', box), lg = $('#gprl', box);
  if (rv) rv.onclick = () => dlg(tr('تعديل الخطة المعتمدة'), `<p class="small">${esc(tr('تعود الخطة مسودة لتعديل بنودها، ثم تُعتمد من جديد من المالك أو لجنة المراجعة. يُحفظ السبب ونسخة من البنود المعتمدة في سجل تعديلات الخطة.'))}</p>
    <div class="fg">${field('سبب التعديل', '<textarea name="r" rows="3" minlength="10" maxlength="2000" required></textarea>', 'wide')}</div>`,
    async f => { await db.rpc('audit_plan_revise', { p_plan: pl.id, p_reason: f.r }); toast(tr('فُتحت الخطة للتعديل')); }, { ok: tr('فتح للتعديل') });
  if (lg) lg.onclick = () => {
    const n = document.createElement('div');
    n.innerHTML = (pl.revisions || []).slice().reverse().map(r => `<div class="card"><p><b>${esc(r.by || '')}</b> · <span class="num">${esc(dt16(r.at))}</span></p><p>${esc(tr('السبب'))}: ${esc(uN(r.reason) || '')}</p>
      <p class="small muted">${esc(tr('كانت معتمدة من'))} ${esc(r.approved_by || '—')} <span class="num">${esc(r.approved_on || '')}</span></p>
      ${tbl([{ t: 'البند', h: i => esc(uT(i.title)) }, { t: 'الربع', r: 1, h: i => i.quarter ? 'Q' + i.quarter : '—' }, { t: 'الساعات', r: 1, h: i => i.hours == null ? '—' : String(i.hours) }, { t: 'المدقق', h: i => esc(i.auditor || '') }], r.items || [], { empty: 'لا توجد بنود', search: false })}</div>`).join('');
    const d = modal(tr('سجل تعديلات الخطة') + ' ' + pl.year, n.innerHTML + `<div class="row" style="margin-top:8px"><button type="button" class="btn" id="gprp">${esc(tr('طباعة'))}</button></div>`, { wide: true });
    $('#gprp', d).onclick = () => printBlock(n, tr('سجل تعديلات خطة التدقيق') + ' ' + pl.year);
  };
}

/* ---- #/quality7 «فريق الجودة» ---- */
async function qTeamTab(box) {
  const x = await db.rpc('quality_team_list', { p_company: S.cid }), on = new Set(x.team || []);
  box.innerHTML = grcCard('q9t', 'فريق الجودة', '', `<p class="small muted">${esc(tr('موظفو الجودة يصلون إلى فحص الجودة والإجراءات التصحيحية والمعايرة ومراجعة الإدارة دون صلاحية المخزون أو المشتريات. يعيّنهم المالك أو مدير النظام، ويُسجَّل التعيين في سجل التغييرات.'))}</p>
    <div class="tw"><table><thead><tr><th>${esc(tr('المستخدم'))}</th><th>${esc(tr('في فريق الجودة'))}</th></tr></thead><tbody>${(x.people || []).map(u => `<tr><td>${esc(uN(u.name))}</td><td><input type="checkbox" style="width:auto" data-q9u="${u.user_id}" ${on.has(u.user_id) ? 'checked' : ''} aria-label="${esc(uN(u.name))}"></td></tr>`).join('')}</tbody></table></div>`);
  $$('[data-q9u]', box).forEach(c => c.onchange = async () => { try { await db.rpc('quality_team_set', { p_company: S.cid, p_user: c.dataset.q9u, p_on: c.checked }); toast(tr('تم الحفظ')); } catch (e) { c.checked = !c.checked; toast(e.message); } });
}

/* ---- a test phone alert ---- */
const pushTestBtn = () => `<button type="button" class="btn sm" data-ptest>${esc(tr('تنبيه تجريبي إلى جوالي'))}</button>`;
function pushTestBind(box) {
  $$('[data-ptest]', box).forEach(b => b.onclick = () => busy(b, async () => {
    try { const r = await db.rpc('push_test_me');
      if (!r || !+r.devices) return modal(tr('تنبيه تجريبي'), `<p>${esc(tr('لم تفعّل التنبيهات على أي جهاز بعد. افتح وعد على جوالك، ثم من قائمة حسابك اختر «تفعيل التنبيهات»، ثم أرسل التنبيه التجريبي.'))}</p>`);
      toast(tr('سيصل التنبيه التجريبي إلى أجهزتك المفعّلة خلال دقائق')); } catch (e) { toast(e.message); } }));
}
