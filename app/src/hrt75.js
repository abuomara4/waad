'use strict';
/* ===== HR findings of the trial company (0370): the settlement as approved, changing an approved leave, the rest day of a rotation, the nursing hour, the
   private link of whoever has left (#/sl/<token>). Figures in hrt75pure.js ===== */
const t75R = (t, v) => `<tr><td>${esc(tr(t))}</td><td class="r num">${v}</td></tr>`;
const t75Sum = (x, total) => `<div class="wrapcells"><div class="tw" style="margin-top:14px"><table><tbody>${t75R('الأجر الأخير', money(x.wage))}${t75R('مدة الخدمة', (+x.years || 0).toFixed(2) + ' ' + esc(tr('سنة')))}${t75R('المكافأة الكاملة (م84)', money(x.full_award))}${t75R('النسبة المستحقة', Math.round((+x.fraction || 0) * 100) + '%')}${HT75.settleRows(x).map(([t, v, q, u]) => `<tr><td>${esc(tr(t))}${q ? ` <span class="muted small">(<span class="num">${r2(q)}</span> ${esc(tr(u))})</span>` : ''}</td><td class="r num">${(v < 0 ? '−' : '') + money(Math.abs(v))}</td></tr>`).join('')}</tbody><tfoot><tr><td>${esc(tr('الإجمالي'))}</td><td class="r num"><b>${money(total)}</b></td></tr></tfoot></table></div></div>`;
/* ---------- end of service ---------- */
// the notice, in words: accepted resignation, waived, or the usual rule
const EOS_BASIS = { '79b': 'استقالة من عقد محدد المدة قبلتها المنشأة: لا مهلة إشعار لها (م2، م79 مكرر)', 74: 'اتُّفق على آخر يوم عمل بلا مهلة إشعار (م74/1)', 75: 'عقد غير محدد المدة ولم يُتفق على إنهائه بلا مهلة: تسري مهلة الإشعار (م75، م76)' };
const eosNotice = N => !N ? '' : N.accepted ? `<div class="note info" style="margin-top:10px" data-eosn>${esc(tr(N.basis === null ? 'لا يوجد عقد مسجل له، فلا تُحسب مهلة إشعار. أضف عقده ليُعرف حكمها' : EOS_BASIS[N.basis || '79b']))}. ${esc(tr('قدّمها في'))} <span class="num">${esc(N.accepted.asked || '')}</span> ${esc(tr('وقُبلت في'))} <span class="num">${esc(N.accepted.on || '')}</span>${N.accepted.by ? ' · ' + esc(tr('قبلها')) + ': <span data-nt>' + esc(N.accepted.by) + '</span>' : ''}${(N.accepted.deal || {}).by ? ' · ' + esc(tr('قرر المهلة')) + ': <span data-nt>' + esc(N.accepted.deal.by) + '</span>' : ''}</div>`
  : N.waived ? `<div class="note info" style="margin-top:10px" data-eosn>${esc(tr('أعفته المنشأة من مهلة الإشعار'))}: <b data-nt>${esc(N.waived)}</b></div>` : '';
const eosWaive = v => v.r === 'resign' && (v.nw || '').trim() ? { p_waived: v.nw.trim() } : {};
// an approved or paid settlement is shown, printed, signed and posted as it was approved; the calculator does not run for it
async function eosFixed(page, v, em) {
  const [fs] = await db.get('final_settlements', { employee_id: 'eq.' + v.e, status: 'in.(approved,paid)' }).catch(() => []);
  if (!fs) return false;
  const e = em[v.e] || {}, x = fs.data, sg = await db.get('signature_requests', { employee_id: 'eq.' + v.e, kind: 'eq.clearance', ref_id: 'eq.' + fs.id, status: 'neq.cancelled' }).catch(() => []), sig = sg[0], box = $('#er', page), gone = e.end_date && e.end_date < today();
  const byRun = fs.status === 'paid' && !fs.entry_id && (await db.get('pay_oc_lines', { employee_id: 'eq.' + v.e, select: 'run_id' }).catch(() => [])).length > 0;
  const fin = isFin() && (has('owner', 'admin', 'finance') || can('jepost'));
  box.innerHTML = `<div class="note ok" style="margin-top:14px" data-eosfix><b>${esc(tr(fs.status === 'paid' ? 'مخالصة مصروفة' : 'مخالصة معتمدة'))}</b> · <span class="num">${money(fs.total)}</span>${fs.approved_name ? ` · ${esc(tr('اعتمدها'))} <span data-nt>${esc(fs.approved_name)}</span> <span class="num">${esc(saT(fs.approved_at))}</span>` : ''}${fs.paid_on ? ` · ${esc(tr('صُرفت في'))} <span class="num">${fdate(fs.paid_on)}</span>` : ''}<div class="small">${esc(tr('هذه أرقامها كما اعتُمدت، وهي التي تُطبع وتُرحّل وتُصرف.'))}</div></div>
    <p class="small">${esc(tr('آخر يوم عمل'))}: <span class="num">${fdate(fs.end_date)}</span> · ${esc(tr(EOS_REASONS[fs.reason] || ''))}</p>
    ${t75Sum(x, fs.total)}${eosNotice(x.notice)}
    ${(fs.open_steps || []).length ? `<div class="note" style="margin-top:10px">${esc(tr('اعتُمدت وإخلاء الطرف غير مكتمل'))}: ${fs.open_steps.map(s => esc(tr(CLR_T[s] || s))).join('، ')} · <span data-nt>${esc(fs.open_note || '')}</span></div>` : ''}
    ${(fs.reopened || []).map(r => `<p class="small muted">${esc(tr('أُعيد فتحها'))} <span class="num">${esc(saT(r.at))}</span> · <span data-nt>${esc(r.by || '')}</span> · <span data-nt>${esc(r.reason || '')}</span> · ${esc(tr('كان إجماليها'))} <span class="num">${money(r.total)}</span></p>`).join('')}
    ${sig ? `<p class="small">${esc(tr(sig.status === 'signed' ? 'وقّعها الموظف' : 'بانتظار توقيع الموظف'))}${sig.signed_at ? ` <span class="num">${esc(saT(sig.signed_at))}</span>` : ''}</p>` : ''}
    <div class="row" style="margin-top:10px;flex-wrap:wrap"><button type="button" class="btn pri" id="eprint">${esc(tr('طباعة المخالصة النهائية'))}</button>
      ${isHR() && !(sig && sig.status === 'signed') ? (gone ? `<button type="button" class="btn" id="elink">${esc(tr('رابط توقيع خاص للموظف'))}</button>` : !sig ? `<button type="button" class="btn" id="esign">${esc(tr('طلب توقيع المخالصة'))}</button>` : '') : ''}
      ${!fs.entry_id && !byRun && fin ? `<button type="button" class="btn" id="epost">${esc(tr('ترحيل المخالصة محاسبيا'))}</button>` : ''}
      ${fs.status === 'approved' && isHR() && !(sig && sig.status === 'signed') ? `<button type="button" class="btn danger" id="ereopen">${esc(tr('إعادة فتح المخالصة'))}</button>` : ''}</div>
    <p class="muted small">${esc(tr('آخر موعد للصرف'))} <span class="num">${fdate(fs.due_on)}</span> ${esc(tr('(م88)'))}. ${esc(tr('للصرف بملف البنك أضفها إلى «مسيرات خارج الدورة» من نوع مخالصات، فتُسجل مصروفة معه.'))}</p>`;
  const on = (id, fn) => { const b = $('#' + id, box); if (b) b.onclick = () => fn(b); };
  on('eprint', () => { const n = document.createElement('div');
    n.innerHTML = `<p>${esc(tr('الموظف'))}: <b data-nt>${esc(e.full_name || '')}</b> · ${esc(tr('الرقم الوظيفي'))} <span class="num">${esc(e.emp_no || '')}</span></p><p>${esc(tr('آخر يوم عمل'))}: <span class="num">${esc(fs.end_date)}</span> · ${esc(tr(EOS_REASONS[fs.reason] || ''))}</p>${$('.tw', box).outerHTML}
      <p>${esc(tr('أقر أنا الموقع أدناه باستلامي جميع مستحقاتي المبينة أعلاه، وأنه لا توجد لي أي مطالبات أخرى لدى المنشأة.'))}</p>
      <div class="row" style="justify-content:space-between;margin-top:14mm">${['الموظف: الاسم والتوقيع والتاريخ', 'الموارد البشرية', 'المالية'].map(t => `<div style="min-width:52mm"><div>${esc(tr(t))}</div><div style="border-bottom:1px dotted #777;height:12mm"></div></div>`).join('')}</div>`;
    printBlock(n, tr('مخالصة نهائية')); });
  on('esign', () => signAsk(e, 'clearance', fs.id, tr('مخالصة نهائية') + ' · ' + e.full_name, tr('أقر أنا الموقع أدناه باستلامي جميع مستحقاتي، وإجماليها') + ' ' + fs.total + ' ' + tr('ريال') + '، ' + tr('وأنه لا توجد لي أي مطالبات أخرى لدى المنشأة.') + ' ' + tr('آخر يوم عمل') + ': ' + fs.end_date));
  on('elink', b => busy(b, async () => { try { const u = location.href.split('#')[0] + '#/sl/' + await db.rpc('settlement_link', { p_id: fs.id }), msg = tr('مخالصتك النهائية للاطلاع والتوقيع، ومعها آخر قسيمة راتب') + ': ' + u;
    const d = modal(tr('رابط توقيع خاص للموظف'), `<p class="small">${esc(tr('انتهت خدمته فلا يستطيع الدخول. أرسل له هذا الرابط بنفسك: يرى مخالصته وآخر قسيمة راتب ويوقّع من جواله. صالح 30 يوما، وكل رابط جديد يلغي ما قبله.'))}</p>
      <input readonly dir="ltr" value="${esc(u)}" data-ia="sel" aria-label="${esc(tr('الرابط'))}"><div class="row" style="margin-top:10px;gap:8px"><button type="button" class="btn pri" id="slc">${esc(tr('نسخ الرابط'))}</button>${waBtn(e.phone, msg, tr('إرسال بواتساب'), 'btn wa')}${e.email ? `<a class="btn" href="mailto:${encodeURIComponent(e.email)}?subject=${encodeURIComponent(tr('مخالصة نهائية'))}&body=${encodeURIComponent(msg)}">${esc(tr('بريد إلكتروني'))}</a>` : ''}</div>`, { ok: 'إغلاق' });
    $('#slc', d).onclick = async () => { try { await navigator.clipboard.writeText(u); toast(tr('نُسخ')); } catch (er) { toast(u); } }; } catch (er) { toast(er.message); } }));
  on('ereopen', () => modal(tr('إعادة فتح المخالصة'), `<p class="small">${esc(tr('تعود مسودة ليُعاد حسابها واعتمادها، ويبقى مبلغها السابق والسبب في سجلها.'))}</p>${field('السبب', '<textarea name="n" rows="3" required maxlength="500"></textarea>', 'wide')}`,
    { ok: 'إعادة الفتح', onOk: async f => { await db.rpc('settlement_reopen', { p_id: fs.id, p_reason: f.n || '' }); toast(tr('عادت مسودة')); $('#ef', page).requestSubmit(); } }));
  on('epost', async () => { const [acs, cash] = await Promise.all([accounts(), cashAccounts()]), dr = acs.filter(a => !a.is_header && (a.type === 'exp' || a.type === 'liab')), g = (dr.find(a => /نهاية الخدمة/.test(a.name) && a.type === 'liab') || dr.find(a => /نهاية الخدمة/.test(a.name)) || {}).code;
    modal(tr('ترحيل المخالصة محاسبيا'), `<p>${esc(tr('المبلغ'))}: <b class="num">${money(fs.total)}</b></p><div class="fg">${field('التاريخ', `<input type="date" name="d" value="${today()}" max="${today()}" required>`)}
      ${field('من حساب (مدين): مخصص أو مصروف نهاية الخدمة', `<select name="dr">${dr.map(a => opt(a.code, a.code + ' · ' + a.name, g)).join('')}</select>`, 'wide')}${field('إلى حساب الصرف (دائن)', `<select name="cr">${cash.map(a => opt(a.code, a.code + ' · ' + a.name, '1120')).join('')}</select>`, 'wide')}</div>
      <p class="muted small">${esc(tr('يُنشأ قيد يومية مرحّل باسم الموظف بالمبلغ المعتمد، وتُسجل المخالصة مصروفة. اختر الحسابين حسب سياسة منشأتك المحاسبية.'))}</p><label class="row small" style="gap:6px" data-again hidden><input type="checkbox" name="again" style="width:auto"> ${esc(tr('القيد السابق ليس لهذا المبلغ، رحّل قيدا جديدا'))}</label>`,
      { ok: 'ترحيل', onOk: async (f, d) => { try { await db.rpc('settlement_post', { p_id: fs.id, p_date: f.d, p_dr: f.dr, p_cr: f.cr, p_again: !!f.again }); } catch (e) { if (/يوجد قيد مرحّل/.test(e.message)) $('[data-again]', d).hidden = false; throw e; } toast(tr('رُحّل قيد المخالصة')); $('#ef', page).requestSubmit(); } }); });
  return true;
}
// the answer about the notice: a change asks for a reason; a «no» after his last day asks for his written consent
function dealSet(req, yes, change, gone, done, btn) {
  const go = (why, ok) => db.rpc('resign_notice_set', { p_request: req, p_agreed: yes, p_reason: why || null, p_consent: !!ok }), cons = !yes && gone;
  if (!change && !cons) return busy(btn, async () => { try { await go(); done(); } catch (e) { toast(e.message); } });
  modal(tr(yes ? 'تسجيل: اتُّفق على آخر يوم عمل بلا مهلة إشعار' : 'تسجيل: لم يُتفق على إنهاء بلا مهلة'), `${change ? `<p class="small">${esc(tr('اعتُمد الطلب بجواب آخر. يُحفظ الجوابان وسبب التغيير باسمك.'))}</p>` : ''}${cons ? `<p class="small">${esc(tr('انتهت خدمته، وهذا الجواب يحسب عليه مقابل المهلة. لا يُسجل إلا بموافقته الكتابية.'))}</p><label class="row small" style="gap:6px"><input type="checkbox" name="ok" style="width:auto" required> ${esc(tr('وافق الموظف كتابيا'))}</label>` : ''}
    ${field(cons ? 'السبب ومرجع الموافقة' : 'السبب', '<textarea name="n" rows="3" required minlength="5" maxlength="500"></textarea>', 'wide')}`, { ok: 'حفظ', onOk: async f => { await go(f.n, f.ok); done(); } });
}
// a settlement not approved yet is a draft: nothing is posted or signed from it
function eosDraft(page, v, x) {
  const box = $('#er', page), f = $('#ef', page); ['esign', 'epost'].forEach(id => { const b = $('#' + id, box); if (b) b.remove(); });
  const p = $('#eprint', box); if (p) { p.textContent = tr('طباعة مسودة'); const go = p.onclick; p.onclick = () => { const t = $('.tw', box), m = document.createElement('p'); m.innerHTML = `<b>${esc(tr('مسودة غير معتمدة'))}</b>`; t.prepend(m); try { go(); } finally { m.remove(); } }; p.insertAdjacentHTML('afterend', `<span class="small muted">${esc(tr('التوقيع والترحيل والصرف بعد الاعتماد من «مستحقات نهاية الخدمة»'))}</span>`); }
  const N = x.notice || {}, note = N.ask ? '' : eosNotice(N);
  if (note) $('.tw', box).insertAdjacentHTML('afterend', note);
  if (N.ask) { const b = document.createElement('div'); b.className = 'note'; b.style.marginTop = '10px'; b.id = 'eosask'; const sv = $('#esave', box); if (sv) sv.disabled = true;
    b.innerHTML = `<b>${esc(tr('هل اتُّفق مع الموظف على آخر يوم عمل بلا مهلة إشعار؟'))}</b><p class="small" style="margin:4px 0">${esc(tr('عقده غير محدد المدة، واعتُمد طلبه دون تسجيل ذلك. «نعم»: لا مقابل عن المهلة (م74/1). «لا»: يُحسب عليه مقابل ما بقي منها (م75، م76).'))}</p>${isHR() ? `<div class="row" style="gap:8px"><button type="button" class="btn sm pri" data-deal="1">${esc(tr('نعم، اتُّفق'))}</button><button type="button" class="btn sm" data-deal="0">${esc(tr('لا'))}</button></div>` : ''}`;
    $('.tw', box).insertAdjacentElement('afterend', b); $$('[data-deal]', b).forEach(k => k.onclick = () => dealSet(N.accepted.request, k.dataset.deal === '1', false, v.t <= today(), () => f.requestSubmit(), k)); }
  if (!N.ask && v.r === 'resign' && N.required && (N.short > 0 || N.unknown)) { const b = document.createElement('div'); b.className = 'row'; b.style.cssText = 'gap:8px;margin-top:10px;align-items:end;flex-wrap:wrap';
    b.innerHTML = `<div>${field('المنشأة أعفته من المهلة: اسم من أعفاه', `<input name="nwx" maxlength="150">`)}</div><button type="button" class="btn sm" id="nwb">${esc(tr('تطبيق الإعفاء'))}</button>`;
    $('.tw', box).insertAdjacentElement('afterend', b); $('#nwb', b).onclick = () => { f.nw.value = $('[name=nwx]', b).value.trim(); f.requestSubmit(); }; }
  const dl = (N.accepted || {}).deal;   // the answer is fixed once approved: the owner or an admin reopens it with a reason
  if (dl && dl.agreed != null && N.basis !== '79b' && has('owner', 'admin')) { const b = document.createElement('div'); b.style.marginTop = '8px'; b.innerHTML = `<button type="button" class="btn sm" id="dealch">${esc(tr('تغيير جواب المهلة'))}</button>`;
    ($('[data-eosn]', box) || $('.tw', box)).insertAdjacentElement('afterend', b); $('#dealch', b).onclick = e => dealSet(N.accepted.request, !dl.agreed, true, v.t <= today(), () => f.requestSubmit(), e.currentTarget); }
  if (x.contract_end_auto) $('.tw', box).insertAdjacentHTML('afterend', `<div class="note info" style="margin-top:10px">${esc(tr('نهاية العقد من عقده المسجل'))}: <span class="num">${esc(x.contract_end)}</span></div>`);
}
/* ---------- the rotation keeps the rest day ---------- */
const rstFrom = ws => ws > today() ? ws : today();   // never the days of this week already worked
const rstRestBox = () => `<div class="wide"><label class="row small" style="gap:6px"><input type="checkbox" name="norest" style="width:auto"> ${esc(tr('العمل في يوم راحة الوردية أيضا'))}</label><p class="muted small" style="margin:4px 0 0">${esc(tr('بدون هذا الخيار يبقى يوم راحة كل وردية راحة داخل التدوير. الراحة الأسبوعية 24 ساعة متتالية على الأقل بأجر كامل ولا يعوض عنها بنقد (م104)، والاستثناء في حالات المادتين 105 و106.'))}</p></div>`;
async function rstCheck(page) {
  if (!isHR()) return; const rows = await db.rpc('roster_rest_check', { p_company: S.cid }).catch(() => []); if (!rows.length || !page.isConnected) return;
  const n = document.createElement('div'); n.className = 'note'; n.id = 'rstn';
  n.innerHTML = `<b>${esc(tr('جداول بلا راحة أسبوعية'))}</b>: <span class="num">${rows.length}</span> ${esc(tr('موظف'))} · <span class="num">${rows.reduce((a, r) => a + r.days, 0)}</span> ${esc(tr('يوم'))}. ${esc(tr('كُتبت وردياتهم في يوم راحتها أيضا، فتُحسب غيابا إن لم يعملوا.'))} <button type="button" class="btn sm" id="rstb">${esc(tr('مراجعة وتصحيح'))}</button>`;
  $('.head', page).insertAdjacentElement('afterend', n);
  $('#rstb', n).onclick = () => modal(tr('إعادة يوم الراحة إلى الجداول'), `<p class="small">${esc(tr('يصبح يوم راحة الوردية راحة في الجدول. من عمل فيه تظهر ساعاته إضافية تنتظر اعتمادك، والأيام الداخلة في مسير معتمد لا تتغير.'))}</p>
      ${tbl([{ t: '', h: r => `<input type="checkbox" data-rst="${esc(r.emp)}" checked aria-label="${esc(r.name)}">` }, { t: 'الموظف', h: r => `<span data-nt>${esc((LANG === 'en' && r.name_en) || r.name)}</span> <span class="num muted small">${esc(r.emp_no)}</span>` }, { t: 'أيام', r: 1, h: r => `<span class="num">${r.days}</span>` },
        { t: 'منها حُسبت غيابا', r: 1, h: r => `<span class="num ${r.past ? 'bad' : ''}">${r.past}</span>` }, { t: 'عمل فيها', r: 1, h: r => `<span class="num">${r.worked}</span>` }, { t: 'الفترة', h: r => `<span class="num">${fdate(r.from)} – ${fdate(r.to)}</span>` }], rows, { page: false })}`,
    { wide: true, ok: 'تصحيح المحددين', onOk: async (f, d) => { const e = $$('[data-rst]:checked', d).map(x => x.dataset.rst); if (!e.length) throw new Error(tr('اختر موظفا واحدا على الأقل')); let k = 0; for (let i = 0; i < e.length; i += 500) k += await db.rpc('roster_rest_fix', { p_company: S.cid, p_emps: e.slice(i, i + 500) }); toast(tr('صُححت أيام الراحة') + ': ' + k); route(); } });
}
/* ---------- a leave already approved ---------- */
const LVC_A = { cancel: 'إلغاء الإجازة كلها', shorten: 'إنهاؤها قبل موعدها', sick: 'توقفت للمرض' }, LVC_S = { pending: ['بانتظار الموارد البشرية', 'wait'], applied: ['نُفّذ', 'ok'], rejected: ['رُفض', 'bad'], withdrawn: ['سُحب', ''] };
const lvcLine = k => `<div class="small" style="margin-top:6px"><b>${esc(tr(LVC_A[k.act]))}</b>${k.act !== 'cancel' && k.new_to ? ` · ${esc(tr('آخر يوم'))} <span class="num">${fdate(k.new_to)}</span>` : ''} <span class="badge ${LVC_S[k.status][1]}">${esc(tr(LVC_S[k.status][0]))}</span> · <span data-nt>${esc(k.reason)}</span>${k.decide_note ? ' · <span data-nt>' + esc(k.decide_note) + '</span>' : ''}${k.act === 'sick' && (k.effect || {}).rest_from ? ` · ${esc(tr('بقيتها'))} <span class="num">${fdate(k.effect.rest_from)} – ${fdate(k.effect.rest_to)}</span>` : ''}</div>`;
// in the details of an approved leave: what was changed, and the button to change it (the employee asks, HR writes it)
async function lvcBox(d, r) {
  if (r.kind !== 'leave' || !r.id) return; const mine = r.employee_id === S.emp && !has('owner'), hr = isHR() && !mine; if (!mine && !hr) return;
  const ks = await db.get('leave_changes', { request_id: 'eq.' + r.id, order: 'created_at.desc' }).catch(() => []), wait = ks.find(k => k.status === 'pending'), live = r.status === 'approved' && (hr || r.to_date >= today());
  if (!ks.length && !live) return; const host = $('#mform', d) || d.querySelector('form') || d; if (!host.isConnected) return;
  const c = document.createElement('div'); c.className = 'card'; c.id = 'lvc'; c.style.cssText = 'margin:12px 0 0;padding:12px';
  c.innerHTML = `<b>${esc(tr('تغيير الإجازة بعد اعتمادها'))}</b>${ks.map(lvcLine).join('')}<div class="row" style="gap:6px;margin-top:8px;flex-wrap:wrap">${wait ? (hr ? `<button type="button" class="btn sm pri" id="lvk">${esc(tr('قبول التعديل'))}</button><button type="button" class="btn sm" id="lvn">${esc(tr('رفض'))}</button>` : `<button type="button" class="btn sm" id="lvw">${esc(tr('سحب طلب التعديل'))}</button>`) : live ? `<button type="button" class="btn sm" id="lvb">${esc(tr(hr ? 'إنهاء الإجازة أو إلغاؤها' : 'اطلب إلغاءها أو إنهاءها مبكرا'))}</button>` : ''}</div>`;
  const at = host.querySelector('.df'); if (at) at.before(c); else host.appendChild(c);
  const on = (id, fn) => { const b = $('#' + id, c); if (b) b.onclick = () => fn(b); }, run = (b, fn, m) => busy(b, async () => { try { await fn(); d.close(); toast(tr(m)); route(); refreshCounts(); } catch (e) { toast(e.message); } });
  // 0370: as things stand today: an answer after the leave began keeps the days taken, and what follows from it is read before pressing
  on('lvk', b => busy(b, async () => { let x; try { x = await db.rpc('leave_change_view', { p_change: wait.id }); } catch (e) { toast(e.message); return; }
    if (x.act === x.asked && !(x.warn || []).length) return run(b, () => db.rpc('leave_change_decide', { p_change: wait.id, p_ok: true, p_note: null }), 'نُفّذ التعديل');
    d.close(); modal(tr('قبول التعديل'), `${x.act !== x.asked ? `<div class="note">${esc(tr('بدأت الإجازة قبل الرد: تبقى الأيام التي أخذها، وتنتهي في'))} <b class="num">${fdate(x.new_to)}</b></div>` : ''}${(x.warn || []).map(w => `<div class="note">${esc(tr(w))}</div>`).join('')}`,
      { ok: 'تنفيذ', onOk: async () => { await db.rpc('leave_change_decide', { p_change: wait.id, p_ok: true, p_note: null }); toast(tr('نُفّذ التعديل')); route(); refreshCounts(); } }); })); on('lvw', b => run(b, () => db.rpc('leave_change_withdraw', { p_change: wait.id }), 'سُحب الطلب'));
  on('lvn', () => { d.close(); modal(tr('رفض تعديل الإجازة'), field('السبب', '<textarea name="n" rows="2" required maxlength="500"></textarea>', 'wide'), { ok: 'رفض', onOk: async f => { await db.rpc('leave_change_decide', { p_change: wait.id, p_ok: false, p_note: f.n || '' }); route(); refreshCounts(); } }); });
  on('lvb', () => { d.close(); lvcDialog(r, hr); });
}
function lvcDialog(r, hr) {
  const td = today(), begun = r.from_date <= td, last = begun ? (td < r.to_date ? td : r.from_date) : r.from_date, can = r.to_date > r.from_date;
  const d = modal(tr(hr ? 'إنهاء الإجازة أو إلغاؤها' : 'اطلب إلغاءها أو إنهاءها مبكرا'), `<p class="small">${esc(tr('الإجازة'))} <span class="num">${fdate(r.from_date)} – ${fdate(r.to_date)}</span></p><div class="fg">
      ${field('التعديل', `<select name="a">${can ? opt('shorten', tr(LVC_A.shorten), begun ? 'shorten' : 'cancel') : ''}${!begun || hr ? opt('cancel', tr(LVC_A.cancel), begun ? 'shorten' : 'cancel') : ''}</select>`)}<div data-lvt>${field('آخر يوم في الإجازة بعد التعديل', `<input type="date" name="to" min="${r.from_date}" max="${HT75.add(r.to_date, -1)}" value="${last}">`)}</div>
      ${field('السبب', '<textarea name="n" rows="2" required maxlength="500"></textarea>', 'wide')}${hr ? `<label class="row small wide" style="gap:6px"><input type="checkbox" name="ok" style="width:auto"> ${esc(tr('التعديل بطلب الموظف أو بموافقته'))}</label>` : ''}</div><div id="lvp" class="small" role="status" style="margin-top:10px"></div>`,
    { ok: hr ? 'تنفيذ' : 'إرسال الطلب', onOk: async f => { const x = await db.rpc('leave_change', { p_id: r.id, p_act: f.a, p_to: f.a === 'cancel' ? null : f.to, p_reason: f.n || '', p_agreed: !!f.ok }); toast(tr(x.status === 'applied' ? 'نُفّذ التعديل' : 'أُرسل الطلب للموارد البشرية')); route(); refreshCounts(); } });
  const a = $('[name=a]', d), to = $('[name=to]', d); let k = 0;
  const pre = async () => { $('[data-lvt]', d).hidden = a.value === 'cancel'; const n = ++k, p = $('#lvp', d); try { const x = await db.rpc('leave_change_preview', { p_id: r.id, p_act: a.value, p_to: a.value === 'cancel' ? null : to.value || null }); if (n !== k) return;
      p.innerHTML = `<div class="note info">${x.balance ? esc(tr('يعود إلى الرصيد')) + ': <b class="num">' + x.back + '</b> ' + esc(tr('يوم')) : esc(tr('أيام الإجازة بعد التعديل')) + ': <b class="num">' + x.new_days + '</b>'}</div>${(x.warn || []).map(w => `<div class="note">${esc(tr(w))}</div>`).join('')}`; } catch (e) { if (n === k) p.innerHTML = `<div class="note">${esc(e.message)}</div>`; } };
  a.onchange = pre; to.onchange = pre; pre();
}
// #/leavecal: HR's list of what waits, the approved leaves of the month to open, and the nursing hours
async function lvcPage(page, reqs, em, ltn) {
  if (!isHR()) return; const [ks, nu] = await Promise.all([db.get('leave_changes', { company_id: 'eq.' + S.cid, status: 'eq.pending', order: 'created_at' }).catch(() => []), db.get('nursing_hours', { company_id: 'eq.' + S.cid, to_date: 'gte.' + today(), order: 'to_date' }).catch(() => [])]);
  const kr = ks.length ? await db.get('requests', { id: 'in.(' + ks.map(k => k.request_id).join(',') + ')' }).catch(() => []) : [], ls = reqs.filter(r => r.status === 'approved').sort((a, b) => a.from_date.localeCompare(b.from_date)), nm = id => (em[id] || {}).full_name || '', T = r => `<span data-nt>${esc(nm(r.employee_id))}</span>`, open = r => requestDetail(Object.assign({ _emp: em[r.employee_id] }, r));
  if (!page.isConnected) return; const w = document.createElement('div');
  w.innerHTML = (ks.length ? `<div class="card" id="lvcw"><h2>${esc(tr('طلبات تعديل إجازات معتمدة'))}</h2>${tbl([{ t: 'الموظف', h: T }, { t: 'التعديل', h: lvcLine }], ks, { onRow: true })}</div>` : '')
    + `<div class="card" id="lvcl"><h2>${esc(tr('الإجازات المعتمدة هذا الشهر'))}</h2><p class="small muted">${esc(tr('افتح الإجازة لإنهائها قبل موعدها أو إلغائها.'))}</p>${tbl([{ t: 'الموظف', h: T }, { t: 'النوع', h: r => esc(ltn[r.sub] || r.sub || '') }, { t: 'من', h: r => fdate(r.from_date) }, { t: 'إلى', h: r => fdate(r.to_date) }, { t: 'أيام', r: 1, h: r => `<span class="num">${r.days || ''}</span>` }], ls, { onRow: true, empty: 'لا أحد في إجازة خلال هذا الشهر.' })}</div>
    <div class="card" id="nurh"><div class="row" style="justify-content:space-between"><h2>${esc(tr('ساعة الرضاعة'))}</h2><button type="button" class="btn sm" id="nurn">${esc(tr('تسجيل'))}</button></div>${tbl([{ t: 'الموظفة', h: T }, { t: 'الوقت', h: n => esc(tr(NUR_AT[n.at])) }, { t: 'من', h: n => fdate(n.from_date) }, { t: 'حتى', h: n => fdate(n.to_date) }], nu, { onRow: true, empty: 'لا توجد' })}</div>`;
  page.appendChild(w);
  if (ks.length) bindRows($('#lvcw', w), ks, k => { const r = kr.find(x => x.id === k.request_id); if (r) open(r); });
  bindRows($('#lvcl', w), ls, open); bindRows($('#nurh', w), nu, n => nurDialog(n, em)); $('#nurn', w).onclick = () => nurDialog(null, em);
}
/* ---------- the nursing hour (Art. 154, Implementing Regulation Art. 31) ---------- */
const NUR_AT = { start: 'أول الدوام: تحضر بعد بدايته بساعة', end: 'آخر الدوام: تنصرف قبل نهايته بساعة', inside: 'خلال الدوام، في حضانة المنشأة' };
function nurDialog(n, em) {
  const hr = !!em, ladies = hr ? Object.values(em).filter(e => e.gender === 'f' && (!e.end_date || e.end_date >= today())) : [];
  const d = modal(tr('ساعة الرضاعة'), `<p class="small">${esc(tr('ساعة مدفوعة في اليوم لمدة 24 شهرا من تاريخ الوضع، فوق فترات الراحة، وتُحسب من ساعات العمل (م154 من النظام، م31 من اللائحة التنفيذية). بدون حضانة في المنشأة تختار الموظفة أول الدوام أو آخره بما يناسب العمل.'))}</p><div class="fg">
      ${hr ? field('الموظفة', `<select name="e" required>${n ? '' : '<option value="">—</option>'}${ladies.filter(e => !n || e.id === n.employee_id).map(e => opt(e.id, e.emp_no + ' · ' + e.full_name, n && n.employee_id)).join('')}</select>`, 'wide') : ''}${field('تاريخ الوضع', `<input type="date" name="b" value="${esc(n ? n.birth_on : '')}" max="${today()}" required>`)}${field('من', `<input type="date" name="f" value="${today()}"${hr ? '' : ` min="${today()}"`} required>`)}
      ${field('الوقت', `<select name="at">${Object.entries(NUR_AT).map(([k, t]) => opt(k, tr(t), n && n.at)).join('')}</select>`, 'wide')}</div>${n ? `<button type="button" class="btn sm" id="nurx" style="margin-top:8px">${esc(tr('إيقافها'))}</button>` : ''}`,
    { onOk: async f => { await db.rpc('nursing_set', { p_company: S.cid, p_emp: hr ? f.e || null : null, p_birth: blank(f.b), p_from: blank(f.f), p_at: f.at }); toast(tr('تم الحفظ')); route(); } });
  if (n) $('#nurx', d).onclick = b => busy($('#nurx', d), async () => { try { await db.rpc('nursing_end', { p_id: n.id }); d.close(); route(); } catch (e) { toast(e.message); } });
}
// «طلباتي»: her own card, once she had a maternity leave or has the hour
async function nurMine(page, rs) {
  if (!S.myEmp || S.myEmp.gender !== 'f') return; const [n] = await db.get('nursing_hours', { employee_id: 'eq.' + S.emp, to_date: 'gte.' + today(), order: 'from_date.desc', limit: 1 }).catch(() => []);
  const two = HT75.addM(today(), -24); if (!n && !rs.some(r => r.kind === 'leave' && r.sub === 'maternity' && r.status === 'approved' && r.to_date >= two)) return; if (!page.isConnected) return;
  const c = document.createElement('div'); c.className = 'card'; c.id = 'nurm'; c.innerHTML = `<h2>${esc(tr('ساعة الرضاعة'))}</h2><p class="small">${n ? `<b>${esc(tr(NUR_AT[n.at]))}</b> · ${esc(tr('حتى'))} <span class="num">${fdate(n.to_date)}</span>` : esc(tr('لك ساعة مدفوعة كل يوم عمل لمدة 24 شهرا من تاريخ الوضع. اختاري وقتها فلا يُحسب عليك تأخير أو خروج مبكر.'))}</p><button type="button" class="btn sm" id="nurmb">${esc(tr(n ? 'تعديل الوقت' : 'اختيار الوقت'))}</button>`;
  page.appendChild(c); $('#nurmb', c).onclick = () => nurDialog(n || null, null);
}
/* ---------- the request form: a leave whose length the law gives ---------- */
const LV_FIX = { maternity: '12 أسبوعا (84 يوما) بأجر كامل، منها ستة أسابيع بعد الوضع إلزامية، وتبدأ من أربعة أسابيع قبل التاريخ المرجح (م151). ولك التمديد شهرا بدون أجر. وإذا تأخر الوضع فنقص ما بعده عن ستة أسابيع فالباقي إجازة بدون أجر.', iddah: 'أربعة أشهر وعشرة أيام من تاريخ الوفاة بأجر كامل، والتمديد للحامل حتى الوضع بدون أجر (م160).' };
function lvForm(D) {
  const g = n => D.querySelector(`[name=${n}]`), sub = g('sub'); if (!sub || !g('event')) return;
  const fill = ev => { if (!g('kind') || g('kind').value !== 'leave') return; const s = sub.value, mat = s === 'maternity', b = $('#lvfx', D);
    const eb = g('event').closest('[data-k]'); if (mat) eb.hidden = false; const lab = eb.querySelector('label'); if (lab) lab.textContent = tr(mat ? 'تاريخ الوضع أو تاريخه المرجح في التقرير الطبي' : 'تاريخ الواقعة (الزواج/الوفاة/الولادة)');
    b.textContent = LV_FIX[s] ? tr(LV_FIX[s]) : ''; b.hidden = !LV_FIX[s];
    if (ev && ['sub', 'from', 'event', 'kind'].includes(ev.target.name)) { if (['iddah', 'iddahn'].includes(s)) g('from').value = g('event').value; const to = HT75.leaveEnd(s, g('from').value, mat ? null : g('event').value); if (to) { g('to').value = to; } } };
  g('event').closest('[data-k]').insertAdjacentHTML('afterend', '<div class="wide"><p class="small" id="lvfx" style="margin:0" hidden></p></div>');
  D.addEventListener('change', fill); fill();
}
/* ---------- the answer to a grievance, for the worker (Art. 72) ---------- */
const myGrievance = p => !p.griev_result ? '' : `<div class="small" style="margin-top:4px"><b>${esc(tr(p.griev_result === 'overturned' ? 'قُبل التظلم وأُلغي الجزاء' : 'رُفض التظلم'))}</b> <span class="num">${fdate(p.griev_on_decided)}</span>${p.griev_note ? ` · <span data-nt>${esc(p.griev_note)}</span>` : ''}${p.griev_result === 'upheld' ? `<div class="muted">${esc(tr('لك الاعتراض أمام المحكمة العمالية خلال 30 يوما من هذا التاريخ عدا العطل الرسمية (م72).'))}</div>` : ''}</div>`;
// what the bell adds: leave changes for HR, the answers for the worker
async function t75Bell(add) {
  const safe = p => p.catch(() => []), since = new Date(Date.now() - 14 * 864e5).toISOString();
  if (isHR()) { const n = await safe(db.get('leave_changes', { company_id: 'eq.' + S.cid, status: 'eq.pending', select: 'id' })); if (n.length) add(n.length + ' ' + tr('طلبات تعديل إجازات بانتظارك'), '#/leavecal', { hot: 1 }); }
  if (S.emp) { const [k, g] = await Promise.all([safe(db.get('leave_changes', { employee_id: 'eq.' + S.emp, status: 'in.(applied,rejected)', decided_at: 'gte.' + since, order: 'decided_at.desc', limit: 5 })), safe(db.get('penalties', { employee_id: 'eq.' + S.emp, griev_result: 'not.is.null', griev_on_decided: 'gte.' + since.slice(0, 10), select: 'id,griev_result,griev_on_decided' }))]);
    k.forEach(x => add(x.status === 'rejected' ? tr('رُفض تعديل إجازتك') : x.act === 'sick' ? tr('توقفت إجازتك السنوية لمرضك وتُستأنف بعدها') : x.act === 'cancel' ? tr('أُلغيت إجازتك') : tr('عُدّلت إجازتك'), '#/requests', { at: x.decided_at, ok: x.status !== 'rejected' }));
    g.forEach(x => add(tr(x.griev_result === 'overturned' ? 'قُبل تظلمك وأُلغي الجزاء' : 'صدر الرد على تظلمك'), '#/profile', { at: x.griev_on_decided + 'T12:00:00Z', hot: 1 })); }
}
/* ---------- the private link of whoever has left (no sign-in) ---------- */
const slToken = () => (location.hash.match(/^#\/sl\/([0-9a-f]{64})/) || [])[1] || null;
async function slView(token) {
  document.title = tr('وعد'); $('#app').innerHTML = `<div class="portal"><div class="muted">${esc(tr('جاري التحميل…'))}</div></div>`;
  let o = null; try { o = await db.rpc('settle_link_view', { p_token: token }); } catch (e) { o = null; }
  const box = $('.portal'); if (!o) { box.innerHTML = `<div class="card"><h2>${esc(tr('الرابط غير صالح'))}</h2><p class="small muted">${esc(tr('اطلب رابطا جديدا من الموارد البشرية.'))}</p></div>`; return; }
  const head = `<div class="phead"><div>${o.logo ? `<img src="${esc(o.logo)}" alt="" style="max-height:48px">` : ''}<h1 data-nt>${esc((LANG === 'en' && o.company_en) || o.company)}</h1><div class="small muted" data-nt>${esc((LANG === 'en' && o.name_en) || o.name || '')}</div></div><button class="btn sm" id="plg">${LANG === 'en' ? 'العربية' : 'English'}</button></div>`;
  const p = o.slip;
  box.innerHTML = head + (o.expired ? `<div class="card"><div class="note">${esc(tr('انتهت صلاحية الرابط'))}</div></div>` : `<div class="card"><h2>${esc(tr('مخالصة نهائية'))}</h2><p class="small">${esc(tr('آخر يوم عمل'))}: <span class="num">${fdate(o.end)}</span> · ${esc(tr('آخر موعد للصرف'))}: <span class="num">${fdate(o.due_on)}</span>${o.paid_on ? ' · ' + esc(tr('صُرفت في')) + ' <span class="num">' + fdate(o.paid_on) + '</span>' : ''}</p>${t75Sum(o.data, o.total)}</div>
    ${p ? `<div class="card wrapcells"><h2>${esc(tr('آخر قسيمة راتب'))} <span class="num">${p.month}/${p.year}</span></h2><div class="tw"><table><tbody>${t75R('إجمالي الأجر', money(p.gross))}${n0(p.arrears) ? t75R('مستحقات سابقة', money(p.arrears)) : ''}${n0(p.overtime) ? t75R('العمل الإضافي', money(p.overtime)) : ''}${n0(p.bonus) ? t75R('المكافأة', money(p.bonus)) : ''}${n0(p.gosi) ? t75R('التأمينات', '−' + money(p.gosi)) : ''}${n0(p.ded) ? t75R('الحسميات', '−' + money(p.ded)) : ''}</tbody><tfoot>${t75R('الصافي', money(p.net))}</tfoot></table></div></div>` : ''}
    <div class="card"><h2>${esc(tr('التوقيع'))}</h2>${o.signed_at ? `<div class="note ok">${esc(tr('وقّعت المخالصة'))} <span class="num">${esc(saT(o.signed_at))}</span></div>` : `<p style="white-space:pre-wrap">${esc(o.text || '')}</p><p class="small muted">${esc(tr('لا توقّع قبل أن تتأكد من الأرقام. إن كان لك اعتراض فراسل المنشأة قبل التوقيع.'))}</p>${field('اسمك الكامل', '<input id="sln" maxlength="150" autocomplete="name">')}<div id="slp" style="margin-top:8px"></div><button type="button" class="btn pri" id="slk" style="margin-top:10px">${esc(tr('توقيع المخالصة'))}</button>`}</div>`) + `<p class="small muted" style="text-align:center">${esc(tr('نظام وعد'))}</p>`;
  $('#plg').onclick = () => { setLang(LANG === 'en' ? 'ar' : 'en'); slView(token); };
  if ($('#slp')) { const pad = signPad($('#slp')); $('#slk').onclick = () => busy($('#slk'), async () => { const n = $('#sln').value.trim(); if (n.length < 3) return toast(tr('اكتب اسمك الكامل')); if (pad.empty()) return toast(tr('وقّع في المربع أولا'));
    try { await db.rpc('settle_link_sign', { p_token: token, p_name: n, p_signature: pad.png() }); slView(token); } catch (e) { toast(e.message); } }); }
}
EOS_REASONS.employer = 'إنهاء من صاحب العمل لسبب مشروع، ومنه الفصل مع المكافأة (م75)';   // D25: the fourth step of a violation is a dismissal with the award for a lawful reason (model work regulation, Art. 58/6)
// the answer asked from whoever approves a resignation from a contract without a term (0370): recorded with his name before the approval itself
async function resignDeal(r) {
  if (r.kind !== 'resign' || !isHR()) return ''; const [c] = await db.get('contracts', { employee_id: 'eq.' + r.employee_id, status: 'eq.active', order: 'start_date.desc', limit: 1 }).catch(() => []), was = ((r.payload || {}).notice_deal || {}).agreed;
  if (c && c.contract_type === 'fixed') return `<p class="small muted">${esc(tr('عقد محدد المدة: ينتهي بقبول الاستقالة ولا مهلة إشعار لها (م2، م79 مكرر).'))}</p>`;
  if (!c || c.contract_type !== 'indefinite') return '';
  return `<div class="card" style="margin:10px 0;padding:10px 12px" data-dealbox>${field('تم الاتفاق على آخر يوم عمل بلا مهلة إشعار', `<select name="deal"><option value="">${esc(tr('اختر'))}</option>${opt('1', tr('نعم: تنتهي خدمته يوم الاعتماد ولا مقابل عن المهلة (م74/1)'), was === true ? '1' : '')}${opt('0', tr('لا: يعمل حتى تمام 30 يوما من طلبه (م75)'), was === false ? '0' : '')}</select>`)}
    <p class="small muted" style="margin:4px 0 0">${esc(tr('للعقد غير محدد المدة. يُحفظ اختيارك باسمك وتتبعه المخالصة.'))}</p></div>`;
}
async function resignDealSave(r, f, d) { if (!$('[data-dealbox]', d)) return; if (!f.deal) throw new Error(tr('اختر: هل اتُّفق على آخر يوم عمل بلا مهلة إشعار؟')); await db.rpc('resign_notice_set', { p_request: r.id, p_agreed: f.deal === '1' }); }
// trips and leaves approved before 0370 whose days a closed payroll took as absence: HR gives them back with one press (#/retro)
async function tripsTaken(page) {
  if (!isHR()) return; await takesGaps(page); const xs = await db.rpc('trips_taken', { p_company: S.cid }).catch(() => []); if (!xs.length || !page.isConnected) return;
  const n = document.createElement('div'); n.className = 'note'; n.id = 'tkn'; n.innerHTML = `<b>${esc(tr('أيام رحلات عمل وإجازات معتمدة حُسمت غيابا في مسيرات معتمدة'))}</b>: <span class="num">${xs.length}</span> ${esc(tr('موظف'))} · ${money(xs.reduce((a, x) => a + n0(x.amount), 0))} <button type="button" class="btn sm" id="tkb">${esc(tr('ردّها في المسير القادم'))}</button>`;
  $('.head', page).insertAdjacentElement('afterend', n);
  $('#tkb', n).onclick = () => modal(tr('رد حسم أيام رحلات العمل والإجازات'), tbl([{ t: 'الموظف', h: x => `<span data-nt>${esc(x.name)}</span> <span class="num muted small">${esc(x.emp_no)}</span>` }, { t: 'أيام', r: 1, h: x => `<span class="num">${x.days}</span>` }, { t: 'المبلغ', r: 1, h: x => money(x.amount) }], xs, { page: false }), { ok: 'رد المبالغ', onOk: async () => { await db.rpc('trips_taken', { p_company: S.cid, p_apply: true }); toast(tr('تُصرف في المسير القادم')); route(); } });
}
// lines of closed payrolls whose days cannot be told exactly: nothing comes back by itself for them, HR looks and says so
const TKG = { unpaid: 'إجازة بدون أجر', sick: 'إجازة مرضية', absent: 'غياب' };
async function takesGaps(page) {
  const xs = await db.rpc('payroll_gaps', { p_company: S.cid }).catch(() => []); if (!xs.length || !page.isConnected) return;
  const n = document.createElement('div'); n.className = 'note'; n.id = 'tkg'; const hot = xs.filter(x => x.touched).length;
  n.innerHTML = `<b>${esc(tr('حسميات أيام لا يُعرف يومها بدقة'))}</b>: <span class="num">${xs.length}</span> ${esc(tr('موظف'))}${hot ? ` · <span class="badge bad">${esc(tr('تغيّرت أيامها بعد الصرف'))}: <span class="num">${hot}</span></span>` : ''}. ${esc(tr('لا يرد وعد مبالغها تلقائيا: راجعها وسوِّ الفرق إن وُجد بمسير خارج الدورة.'))} <button type="button" class="btn sm" id="tkgb">${esc(tr('مراجعة'))}</button>`;
  $('.head', page).insertAdjacentElement('afterend', n);
  $('#tkgb', n).onclick = () => { const d = modal(tr('حسميات أيام لا يُعرف يومها بدقة'), `<p class="small">${esc(tr('أُقفلت هذه المسيرات قبل أن يحفظ وعد أيام الحسم، وتغيّر الحضور أو الإجازات بعدها فلم تعد الأيام تطابق المبلغ.'))}</p><div class="wrapcells">${tbl([{ t: 'الموظف', h: x => `<span data-nt>${esc(x.name)}</span> <span class="num muted small">${esc(x.emp_no)}</span>${x.touched ? ` <span class="badge bad">${esc(tr('تغيّرت أيامها بعد الصرف'))}</span>` : ''}` },
      { t: 'الحسم', h: x => x.lines.map(l => `<div class="small"><span class="num">${l.month}/${l.year}</span> · ${esc(tr(TKG[l.kind]))} · <span class="num">${r2(l.days)}</span> ${esc(tr('يوم'))} · ${money(l.amount)}</div>`).join('') + `<button type="button" class="btn sm" style="margin-top:6px" data-tkg="${esc(x.emp)}">${esc(tr('تمت المراجعة'))}</button>` }], xs, { page: 20 })}</div>`, { wide: true, ok: 'إغلاق' });
    $('.db', d).onclick = e => { const b = e.target.closest('[data-tkg]'); if (!b) return; d.close(); modal(tr('تمت المراجعة'), field('نتيجة المراجعة', '<textarea name="n" rows="3" required minlength="5" maxlength="500"></textarea>', 'wide'), { ok: 'حفظ', onOk: async f => { await db.rpc('payroll_gaps', { p_company: S.cid, p_emp: b.dataset.tkg, p_note: f.n || '' }); toast(tr('حُفظ')); route(); } }); }; };
}
