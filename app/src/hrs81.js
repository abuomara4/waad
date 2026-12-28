'use strict';
/* ===== second round of the trial company, HR (0375): what a settlement leaves out, its entry before posting, what to look at before a payroll is approved,
   the hour's wage as a company setting. Figures in hrs81pure.js ===== */
const s81Left = x => { const L = HS81.leftRows(x); return !L.length ? '' : `<div class="note" style="margin-top:10px" data-s81left><b>${esc(tr('لم يدخل في المخالصة'))}</b><ul style="margin:6px 0 0;padding-inline-start:18px">${L.map(r => `<li class="small">${r.href ? `<a href="${r.href}">${esc(tr(r.t))}</a>` : esc(tr(r.t))}${r.m ? ` · <span class="num">${esc(r.m)}</span>` : ''}${r.n != null ? ` · <span class="num">${r.n}</span>` : ''}${r.amt ? ` · <span class="num">${money(r.amt)}</span>` : ''}</li>`).join('')}</ul></div>`; };
// posting an approved settlement: the entry is the server's, only the date and the account it is paid from are chosen
async function s81Post(fs, done) {
  const cash = await cashAccounts();
  const d = modal(tr('ترحيل المخالصة محاسبيا'), `<p>${esc(tr('المبلغ'))}: <b class="num">${money(fs.total)}</b></p><div class="fg">${field('التاريخ', `<input type="date" name="d" value="${today()}" max="${today()}" required>`)}
      ${field('حساب الصرف', `<select name="cr">${cash.map(a => opt(a.code, a.code + ' · ' + uN(a.name), '1120')).join('')}</select>`)}</div><div id="s81e" aria-live="polite"></div>
      <p class="muted small">${esc(tr('الأجر والإضافي على الرواتب، والمكافأة والإجازات على مخصصها، والتأمينات بحصتيها على مستحقات التأمينات، والسلف على سلف الموظفين. وهو القيد نفسه لو صُرفت من «مسيرات خارج الدورة». وتُسجل المخالصة مصروفة.'))}</p><label class="row small" style="gap:6px" data-again hidden><input type="checkbox" name="again" style="width:auto"> ${esc(tr('القيد السابق ليس لهذا المبلغ، رحّل قيدا جديدا'))}</label>`,
    { ok: 'ترحيل', onOk: async (f, d) => { try { await db.rpc('settlement_post', { p_id: fs.id, p_date: f.d, p_dr: null, p_cr: f.cr, p_again: !!f.again }); } catch (e) { if (/يوجد قيد مرحّل/.test(e.message)) $('[data-again]', d).hidden = false; throw e; } toast(tr('رُحّل قيد المخالصة')); done(); } });
  const sel = $('[name=cr]', d), draw = async () => { try { const L = await db.rpc('settlement_entry', { p_id: fs.id, p_cr: sel.value });
    $('#s81e', d).innerHTML = `<div class="tw"><table><thead><tr><th>${esc(tr('الحساب'))}</th><th class="r">${esc(tr('مدين'))}</th><th class="r">${esc(tr('دائن'))}</th></tr></thead><tbody>${L.map(l => `<tr><td><span class="num">${esc(l.a)}</span> ${esc(tr(l.name || ''))}</td><td class="r num">${n0(l.d) ? money(l.d) : ''}</td><td class="r num">${n0(l.c) ? money(l.c) : ''}</td></tr>`).join('')}</tbody></table></div>`; } catch (e) { $('#s81e', d).innerHTML = `<div class="err">${esc(e.message)}</div>`; } };
  sel.onchange = draw; draw();
}
// the first names of a list, and how many more
const s81Who = (ids, em) => ids.slice(0, 8).map(i => `<span data-nt>${esc((em[i] || {}).full_name || '')}</span>`).join('، ') + (ids.length > 8 ? ` ${esc(tr('و'))} <span class="num">${ids.length - 8}</span> ${esc(tr('غيرهم'))}` : '');
// a settlement opened again keeps the hours and the bonus typed in his payroll line, which is gone: they are corrected here
function s81Typed(box, fs, x, done) {
  const T = fs.typed, L = x.last || {}, add = k => (L.later || {}).act === 'add' ? n0(L.later[k]) : 0; if (!T || fs.status !== 'draft' || !isHR() || !(n0(T.ot) || n0(T.bonus)) || n0(T.ot) !== n0(L.ot_typed) - add('ot') || n0(T.bonus) !== n0(L.bonus) - add('bonus')) return;
  const b = document.createElement('div'); b.className = 'note info'; b.style.marginTop = '10px'; b.id = 's81t';
  b.innerHTML = `${esc(tr('ساعات ومكافأة كُتبت في بند مسيره قبل إعادة فتح المخالصة، وهي داخلة فيها'))}: <span class="num">${n0(T.ot)}</span> ${esc(tr('ساعة'))} · <span class="num">${money(T.bonus)}</span> <button type="button" class="btn sm">${esc(tr('تعديل'))}</button>`;
  $('.tw', box).insertAdjacentElement('afterend', b);
  $('button', b).onclick = () => modal(tr('الساعات والمكافأة في المخالصة'), `<div class="fg">${field('ساعات العمل الإضافي', inp('ot', n0(T.ot), 'type="number" step="0.5" min="0" required'))}${field('مكافأة', inp('b', n0(T.bonus), 'type="number" step="0.01" min="0" required'))}</div><p class="small muted">${esc(tr('بعد الحفظ حدّث المخالصة المحفوظة ليدخل التعديل فيها.'))}</p>`,
    { onOk: async g => { await db.rpc('settlement_typed_set', { p_id: fs.id, p_ot: +g.ot || 0, p_bonus: +g.b || 0 }); toast(tr('تم الحفظ')); done(); } });
}
// typed by hand in a later payroll: HR adds it or drops it, and the settlement is not approved before
function s81Later(box, fs, x, done) {
  const L = (x.last || {}).later; if (!L || !isHR()) return;
  const b = document.createElement('div'); b.className = 'note'; b.style.marginTop = '10px'; b.id = 's81l';
  b.innerHTML = `<b>${esc(tr('مكتوب للموظف في مسير ولم يُصرف'))}</b>: ${s81Typ(L, 'حسميات لا تدخل المخالصة')}
    <div class="small">${esc(tr(L.act === 'add' ? 'القرار: أُضيفت إلى المخالصة' : L.act === 'drop' ? 'القرار: تُركت ولا تُصرف' : 'لا تُعتمد المخالصة قبل قرارك: تُضاف أو تُترك.'))}</div>
    ${fs && fs.status === 'draft' ? `<div class="row" style="gap:8px;margin-top:6px">${n0(L.bonus) || n0(L.ot) ? `<button type="button" class="btn sm" data-lt="1">${esc(tr('إضافتها إلى المخالصة'))}</button>` : ''}<button type="button" class="btn sm" data-lt="0">${esc(tr('تركها'))}</button></div><p class="small muted" style="margin:6px 0 0">${esc(tr('بعد الحفظ حدّث المخالصة المحفوظة ليدخل التعديل فيها.'))}</p>` : `<div class="small">${esc(tr('احفظ المخالصة أولا ثم قرر.'))}</div>`}`;
  $('.tw', box).insertAdjacentElement('afterend', b);
  $$('[data-lt]', b).forEach(k => k.onclick = () => busy(k, async () => { try { await db.rpc('settlement_later_set', { p_id: fs.id, p_add: k.dataset.lt === '1' }); toast(tr('تم الحفظ')); done(); } catch (e) { toast(e.message); } }));
}
// just before a payroll is approved, by whichever button: settlements that count on it for people who are not in it, and amounts typed for people of it that are not in their line.
// The check is a light call of its own; when it fails or is slow it says so, and the approver decides
async function s81Approve(run, em, title = 'اعتماد المسير', msg = 'بعد الاعتماد يُرحّل قيد الاستحقاق ولا يمكن تعديل المسير.') {
  const [x, ph] = await Promise.all([Promise.race([db.rpc('payroll_check', { p_run: run.id }).catch(() => null), new Promise(r => setTimeout(r, 6000, null))]), phSay(run, PH95.SAID)]), y = x || {}, m = y.settle_miss || [], k = y.kept || [], st = y.stale || [], { ch, gap } = s88Split(y.changed), ea = y.earlier || [], wd = y.words || [], bs = y.basis || [];
  // 0378: made of days another approved payroll has counted: the server refuses it, and here is the way out
  if (st.length) { modal(tr(title), `<div class="note" data-sstale>${s88Stale(st, em)}</div>${payPrep() ? '' : `<p>${esc(tr('اطلب من معدّ المسير إعادة احتسابه.'))}</p>`}`, payPrep() ? { ok: 'إعادة الاحتساب', onOk: async () => { await s88Recalc(run, st.concat(ch), em); } } : { ok: 'إغلاق' }); return false; }
  if (x && !m.length && !k.length && !ch.length && !gap.length && !ea.length && !wd.length && !bs.length && !ph.open) return new Promise(res => { modal(tr(title), `${ph.html}<p>${esc(tr(msg))}</p>`, { ok: 'اعتماد', onOk: async () => res(true) }).addEventListener('close', () => res(false), { once: true }); });   // 0395: the helper's line goes to the approver
  return new Promise(res => { const d = modal(tr(title), `${ph.html}${!x ? `<div class="note" data-sfail>${esc(tr('تعذر التحقق من المخالصات التي تعتمد على هذا المسير. راجع «مستحقات نهاية الخدمة» قبل الاعتماد، أو اعتمد إن كنت متأكدا.'))} <a href="#/dues">${esc(tr('مستحقات نهاية الخدمة'))}</a></div>` : ''}${ea.length ? `<div class="note" data-searlier style="margin-bottom:8px">${s88Earlier(ea)}</div>` : ''}${wd.length ? `<div class="note" data-swords style="margin-bottom:8px">${s88Words(wd, em)}</div>` : ''}${bs.length ? `<div class="note" data-sbasis style="margin-bottom:8px">${s88Basis(bs, em)}</div>` : ''}${gap.length ? `<div class="note" data-sgap style="margin-bottom:8px">${s88Gap(gap, em)}</div>` : ''}${ch.length ? `<div class="note" data-schanged>${s88Changed(ch, em)}${payPrep() ? ` <button type="button" class="btn sm" id="s88d">${esc(tr('إعادة احتسابهم'))}</button>` : ''}</div>` : ''}${m.length ? `<div class="note" data-smiss style="margin-top:8px">${s81Miss(m, em)}</div><p>${esc(tr('أعد احتساب المسير ليدخلوا فيه. وإن اعتمدته دونهم فأعد فتح مخالصاتهم.'))}</p>` : ''}${k.length ? `<div class="note" data-skept style="margin-top:8px">${esc(tr('مبالغ أو ساعات كُتبت لموظفين في هذا المسير ولم تدخل بنودهم'))} (<b class="num">${k.length}</b>): ${s81Who(k.map(y => y.emp), em)}. ${esc(tr('قرر إضافتها أو تركها من صفحة المسير.'))}</div>` : ''}<p class="small muted">${esc(tr(msg))}</p>`,
      { ok: ch.length ? 'اعتماده كما هو' : m.length ? 'اعتماد دونهم' : ph.open ? 'اعتماد رغم ذلك' : 'اعتماد', onOk: async () => res(true) });
    if ($('#s88d', d)) $('#s88d', d).onclick = () => busy($('#s88d', d), async () => { try { await s88Recalc(run, ch, em); d.close(); } catch (e) { showErr($('#merr', d), e); } });
    $('#dlg').addEventListener('close', () => res(false), { once: true }); });
}
// each thing counted twice: what it is, how much, and the payroll that took it first
const s88Item = i => `${esc(tr(HS81.WHY[i.why] || i.why))} <b class="num">${money(Math.abs(n0(i.amount)))}</b>${i.month ? ` <span class="muted">${esc(tr('في مسير'))} <span class="num">${esc(i.month)}</span></span>` : ''}`;
const s88Items = l => (l || []).map(s88Item).join('، ');
const s88Names = (l, em) => l.slice(0, 8).map(y => `${s81Who([y.emp], em)} <span class="muted">(${y.why.map(w => esc(tr(HS81.WHY[w] || w))).join('، ')})</span>`).join('، ') + (l.length > 8 ? ` ${esc(tr('و'))} <span class="num">${l.length - 8}</span> ${esc(tr('غيرهم'))}` : '');
// «gap» is not something a recalculation settles: the month before had a payroll and he was in none
const s88Split = l => ({ ch: (l || []).map(y => ({ emp: y.emp, why: y.why.filter(w => w !== 'gap') })).filter(y => y.why.length), gap: (l || []).filter(y => y.why.includes('gap')) });
// 0378: what may have paid the days already, from payroll_check or payroll_twice: off-cycle runs and the settlement, each with its date, amount and state
const S88_CHK = 'قد تكون هذه الأيام صُرفت يدويا، ولا يعرف وعد ذلك. راجع أولا ما بجانب كل اسم من مسيرات خارج الدورة والمخالصات، ولا تصرف شيئا قبل التأكد.';
const s88Seen = l => `<div class="muted" data-seen>${(l || []).length ? `${esc(tr('قد تكون صُرفت في'))}: ${l.map(p => `<a href="${p.k === 'fs' ? '#/dues' : '#/offcycle/' + esc(p.id)}" data-ia="dlgx">${esc(tr(p.k === 'fs' ? 'مخالصة' : 'مسير خارج الدورة'))}</a> <span class="num" style="white-space:nowrap">${fdate(p.on)}</span> · <span class="num">${money(p.amount)}</span> · ${esc(tr((STATUS[p.status] || [p.status])[0]))}`).join('، ')}` : esc(tr('لا مسير خارج الدورة ولا مخالصة له منذ ذلك الشهر في وعد'))}</div>`;
const s88Gap = (g, em) => `${esc(tr('باشروا قبل هذا الشهر ولم يدخلوا في مسير الشهر السابق'))} (<b class="num">${g.length}</b>)${g.slice(0, 20).map(y => `<div style="margin-top:4px">${s81Who([y.emp], em)}${s88Seen(y.paid)}</div>`).join('')}${g.length > 20 ? `<div>${esc(tr('و'))} <span class="num">${g.length - 20}</span> ${esc(tr('غيرهم'))}</div>` : ''}<div style="margin-top:4px">${esc(tr(S88_CHK))}</div>`;
// monthly, then daily inside the month: the days before the first week are in neither payroll
const s88Basis = (b, em) => `${esc(tr('تحولوا من الأجر الشهري إلى اليومي خلال الشهر، وأيامهم قبل أول أسبوع ليست في أي مسير'))} (<b class="num">${b.length}</b>)${b.slice(0, 20).map(y => `<div style="margin-top:4px">${s81Who([y.emp], em)}: <span class="num">${fdate(y.from)} – ${fdate(y.to)}</span> · <span class="num">${n0(y.days)}</span> ${esc(tr('يوم'))} · <span class="num">${money(y.amount)}</span>${s88Seen(y.paid)}</div>`).join('')}<div style="margin-top:4px">${esc(tr('المبلغ بأجرهم الشهري.'))} ${esc(tr(S88_CHK))}</div>`;
const s88Earlier = ea => `${esc(tr('مسير شهر سابق ما زال مسودة'))}: <b class="num">${ea.map(esc).join('، ')}</b>. ${esc(tr('الأفضل اعتماده أولا. وإن اعتمدت هذا قبله حُسب كل يوم مرة واحدة، ودخلت أيام الحضور المتأخرة في هذا المسير.'))}`;
const s88Words = (wd, em) => `${esc(tr('بنود فيها ما حُسب مرتين، وتبقى كما هي بقرار الموارد البشرية'))} (<b class="num">${wd.length}</b>): ${wd.slice(0, 20).map(y => `<div style="margin-top:4px">${s81Who([y.emp], em)}: ${s88Items(y.items)}. ${esc(tr('السبب'))}: <span data-nt>${esc(y.reason)}</span> · <span data-nt>${esc(y.by || '')}</span> <span class="num muted">${esc(saT(y.at))}</span></div>`).join('')}`;
// after the recalculation somebody may still hold what another payroll has taken: HR says why his line stays, and the payroll goes on for everybody
function s88Word(run, st, em) {
  modal(tr('بقي من يحتاج قرارا'), `<p class="small">${esc(tr('أُعيد احتسابهم وبقي في بنودهم ما دخل في مسير آخر. صحح بياناتهم وأعد الاحتساب، أو اكتب سبب اعتماد البند كما هو ليُصرف المسير للجميع.'))}</p>${st.slice(0, 50).map((y, i) => `<div style="margin-top:8px">${s81Who([y.emp], em)}: ${s88Items(y.items)}${field('سبب اعتماد بنده كما هو', `<input name="w${i}" maxlength="500">`)}</div>`).join('')}`,
    { ok: 'حفظ القرار', onOk: async f => { const l = st.slice(0, 50).map((y, i) => [y.emp, (f['w' + i] || '').trim(), y.items]).filter(x => x[1]); if (!l.length) throw new Error(tr('اكتب سبب اعتماد بنده كما هو')); for (const [e, w, it] of l) await db.rpc('payroll_line_accept', { p_run: run.id, p_emp: e, p_reason: w, p_items: it.map(({ why, ref, amount }) => ({ why, ref, amount })) }); toast(tr('تم الحفظ')); setTimeout(route, 0); } });
}
// 0378: whose line counts what another approved payroll has counted; whose file changed after the draft was worked out
const s88Stale = (st, em) => `${esc(tr('حُسبت لهم أيام أو حسميات دخلت في مسير معتمد آخر، فلا يُعتمد المسير قبل إعادة احتسابه'))} (<b class="num">${st.length}</b>): ${st.slice(0, 8).map(y => `${s81Who([y.emp], em)} <span class="muted">(</span>${s88Items(y.items)}<span class="muted">)</span>`).join('، ')}${st.length > 8 ? ` ${esc(tr('و'))} <span class="num">${st.length - 8}</span> ${esc(tr('غيرهم'))}` : ''}`;
const s88Changed = (ch, em) => `${esc(tr('تغيّرت بياناتهم بعد إعداد المسير ولم يُعد احتسابهم'))} (<b class="num">${ch.length}</b>): ${s88Names(ch, em)}`;
// the people named (or the whole payroll, when somebody has to come into it) are worked out again; what was typed stays, and every net that changed is shown
async function s88Recalc(run, rows, em) {
  const get = () => db.get('payroll_lines', { run_id: 'eq.' + run.id, select: 'employee_id,net' }), was = await get(), ids = [...new Set(rows.map(y => y.emp))];
  if (rows.some(y => y.why.includes('new')) || ids.length > 400) {
    await db.rpc('payroll_prepare', { p_company: S.cid, p_year: run.year, p_month: run.month, p_pay_date: run.pay_date, p_group: run.group_id || null });
    while (await db.rpc('payroll_prepare_continue', { p_run: run.id, p_limit: 400 }) > 0);
  } else for (let i = 0; i < ids.length; i += 100) await db.rpc('payroll_refresh', { p_run: run.id, p_emps: ids.slice(i, i + 100) });
  const d = HS81.diff(was, await get()), left = ((await db.rpc('payroll_check', { p_run: run.id }).catch(() => null)) || {}).stale || [];
  setTimeout(() => { route(); if (left.length) return s88Word(run, left, em); modal(tr('أُعيد الاحتساب'), d.length ? `<p class="small">${esc(tr('تغيّر صافي'))} <b class="num">${d.length}</b> ${esc(tr('من الموظفين، ومجموع الفرق'))} <b class="num">${money(d.reduce((a, x) => a + x.d, 0))}</b>. ${esc(tr('بقي ما كُتب في بنودهم من ساعات ومكافآت وحسميات. ويحتاج المسير اعتماد الموارد البشرية والمالية من جديد.'))}</p>
    ${tbl([{ t: 'الموظف', h: x => s81Who([x.emp], em) }, { t: 'الصافي قبل', r: 1, h: x => x.was == null ? '—' : money(x.was) }, { t: 'الصافي بعد', r: 1, h: x => x.now == null ? esc(tr('خرج من المسير')) : money(x.now) }, { t: 'الفرق', r: 1, h: x => `<b>${money(x.d)}</b>` }], d)}` : `<p>${esc(tr('لم يتغير صافي أحد.'))}</p>`, { ok: 'إغلاق', wide: d.length > 0 }); }, 0);
}
// one row for each person with an amount kept from a line he had lost, and HR's two answers
const s81Kept = (k, em, ed) => `${esc(tr('مبالغ أو ساعات كُتبت لموظفين في هذا المسير ولم تدخل بنودهم'))} (<b class="num">${k.length}</b>)${k.map(y => `<div class="row" style="gap:8px;margin-top:6px;align-items:center;flex-wrap:wrap" data-kept="${esc(y.emp)}"><span>${s81Who([y.emp], em)}: ${s81Typ(y)}</span>${ed ? `<button type="button" class="btn sm" data-kp="1">${esc(tr('إضافتها إلى بنده'))}</button><button type="button" class="btn sm" data-kp="0">${esc(tr('تركها'))}</button>` : ''}</div>`).join('')}`;
const s81Typ = (y, ded = 'حسميات') => [n0(y.bonus) ? `${esc(tr('مكافأة'))} <span class="num">${money(y.bonus)}</span>` : '', n0(y.ot) ? `${esc(tr('ساعات العمل الإضافي'))} <span class="num">${n0(y.ot)}</span>` : '', n0(y.ded) ? `${esc(tr(ded))} <span class="num">${money(y.ded)}</span>` : ''].filter(Boolean).join(' · ');
const s81Miss = (ids, em) => `${esc(tr('مخالصات تعتمد على هذا المسير وأصحابها ليسوا فيه'))} (<b class="num">${ids.length}</b>): ${ids.slice(0, 8).map(i => `<a href="#/eos?e=${esc(i)}" data-nt>${esc((em[i] || {}).full_name || '')}</a>`).join('، ')}${ids.length > 8 ? ` ${esc(tr('و'))} <span class="num">${ids.length - 8}</span> ${esc(tr('غيرهم'))}` : ''} · <a href="#/dues">${esc(tr('مستحقات نهاية الخدمة'))}</a>`;
// an approved settlement whose payroll of the month before went without him
async function s81Stale(box, fs) {
  if (!await db.rpc('settlement_stale', { p_id: fs.id }).catch(() => false) || !box.isConnected) return;
  const n = document.createElement('div'); n.className = 'note'; n.id = 's81st'; n.style.marginTop = '10px';
  n.innerHTML = `<b>${esc(tr(fs.status === 'paid' ? 'أجر الشهر السابق لم يُصرف' : 'تحتاج إعادة فتح'))}</b>: ${esc(tr('اعتُمد مسير الشهر السابق دون هذا الموظف، والمخالصة تحيل أجره إليه.'))} ${esc(tr(fs.status === 'paid' ? 'اصرفه بمسير خارج الدورة.' : 'أعد فتحها واحسبها من جديد.'))}`;
  ($('[data-eosfix]', box) || box.firstElementChild).insertAdjacentElement('afterend', n);
}
// a fine cancelled after he left: there is no next payroll to bring it back
async function s81FineBack(emp, amt) {
  const [fs] = await db.get('final_settlements', { employee_id: 'eq.' + emp, status: 'in.(approved,paid)', select: 'id' }).catch(() => []);
  modal(tr('أُلغي الجزاء'), `<p>${esc(tr('المبلغ الذي يعود للموظف'))}: <b class="num">${money(amt)}</b></p><p>${esc(tr(fs ? 'انتهت خدمته واعتُمدت مخالصته، فلا مسير قادم له: اصرف المبلغ بمسير فروقات من «مسيرات خارج الدورة».' : 'انتهت خدمته: يدخل المبلغ في مخالصته عند حسابها أو تحديثها.'))}</p><a class="btn" href="${fs ? '#/offcycle' : '#/eos?e=' + esc(emp)}">${esc(tr(fs ? 'مسيرات خارج الدورة' : 'افتح المخالصة'))}</a>`, { ok: 'إغلاق' });
}
// under the steps of a payroll: whose part this is, until when attendance was counted, who has no IBAN, whose raise reaches back
async function s81Ready(page, run, em) {
  // a very large payroll may be too much for the whole list: then at least the light part
  const x = await db.rpc('payroll_ready', { p_run: run.id }).catch(() => null) || await db.rpc('payroll_check', { p_run: run.id }).then(y => ({ no_iban: [], raises: [], ...y })).catch(() => null); if (!x || !page.isConnected) return;
  const who = ids => s81Who(ids, em), li = [];
  if (x.limited) { li.push(`${esc(tr('ترى موظفي فروعك فقط'))}: <b class="num">${x.mine}</b> ${esc(tr('من'))} <b class="num">${x.all}</b>. ${esc(tr('المجاميع هنا لهم وحدهم، وإعداد المسير واعتماده لمن يرى كل الفروع.'))}`); ['re', 'otf', 'sg', 'ap', 'rt', 'pd'].forEach(k => { const b = $('#' + k, page); if (b) b.remove(); }); }
  if (x.att_through && x.att_to && x.att_through < x.att_to) li.push(`${esc(tr('حُسب الحضور حتى'))} <b class="num">${fdate(x.att_through)}</b>. ${esc(tr('ما بعده من غياب وتأخير وإضافي يدخل في المسير التالي.'))}`);
  if (x.no_iban.length) li.push(`${esc(tr('بلا آيبان، فلا يدخلون ملف البنك'))} (<b class="num">${x.no_iban.length}</b>): ${who(x.no_iban)}`);
  if (n0(x.raises) > 0) li.push(`<b class="num">${n0(x.raises)}</b> ${esc(tr('موظفا لهم زيادة أو بدل بتاريخ يسبق هذا الشهر سُجل خلال 12 شهرا. ابحث عن فروقاتهم من'))} <a href="#/retro">${esc(tr('فروقات الرواتب'))}</a>`);
  if (x.raises.length) li.push(`${esc(tr('لهم زيادة أو بدل بأثر رجعي في شهر معتمد، ولم تُحسب فروقاتها'))} (<b class="num">${x.raises.length}</b>): ${who(x.raises)} · <a href="#/retro">${esc(tr('فروقات الرواتب'))}</a>`);
  const st = x.stale || [], { ch, gap } = s88Split(x.changed), rb = (id, t) => payPrep() && !x.limited ? ` <button type="button" class="btn sm" id="${id}">${esc(tr(t))}</button>` : '';
  if (st.length) li.push(`<span data-sstale>${s88Stale(st, em)}</span>${rb('s88a', 'إعادة الاحتساب')}`);
  if (ch.length) li.push(`<span data-schanged>${s88Changed(ch, em)}</span>${rb('s88b', 'إعادة احتسابهم')}`);
  if ((x.basis || []).length) li.push(`<span data-sbasis>${s88Basis(x.basis, em)}</span>`);
  if (gap.length) li.push(`<span data-sgap>${s88Gap(gap, em)}</span>`);
  if ((x.words || []).length) li.push(`<span data-swords>${s88Words(x.words, em)}</span>`);
  if ((x.earlier || []).length) li.push(s88Earlier(x.earlier));
  if (x.short_day) li.push(`${esc(tr('وردية بعض الموظفين أقصر من 8 ساعات، وأجر الساعة محسوب على 8 ساعات للجميع'))} (<b class="num">${x.short_day}</b>). ${esc(tr('يختار المالك طريقة الحساب من زر «أجر الساعة» في صفحة المسيرات.'))} <a href="#/payroll">${esc(tr('مسير الرواتب'))}</a>`);
  if ((x.settle_miss || []).length) li.push(s81Miss(x.settle_miss, em));
  if ((x.kept || []).length) li.push(s81Kept(x.kept, em, run.status === 'draft' && payPrep()));
  if (li.length) { const n = document.createElement('div'); n.className = 'note'; n.id = 's81r'; n.innerHTML = `<b>${esc(tr(x.limited ? 'جزء من المسير' : 'راجع قبل الاعتماد أو الصرف'))}</b><ul style="margin:6px 0 0;padding-inline-start:18px">${li.map(t => `<li class="small">${t}</li>`).join('')}</ul>`;
    const at = $('.paysteps', page); (at || $('.head', page)).insertAdjacentElement('afterend', n);
    [['s88a', st.concat(ch)], ['s88b', ch]].forEach(([id, l]) => { const b = $('#' + id, n); if (b) b.onclick = () => busy(b, async () => { try { await s88Recalc(run, l, em); } catch (e) { toast(e.message); } }); });
    $$('[data-kp]', n).forEach(b => b.onclick = () => busy(b, async () => { try { await db.rpc('payroll_kept_set', { p_run: run.id, p_emp: b.closest('[data-kept]').dataset.kept, p_add: b.dataset.kp === '1' }); toast(tr('تم الحفظ')); route(); } catch (e) { toast(e.message); } })); }
}
// a payment larger than what is in the account: said, never refused (the books may be behind the bank)
async function s81Cash(d, need, nib = [], em = {}) {
  const sel = $('[name=acc]', d); if (!sel) return;
  const box = document.createElement('p'); box.className = 'small'; box.setAttribute('aria-live', 'polite'); (sel.closest('label') || sel).insertAdjacentElement('afterend', box);
  // the whole net leaves the bank in the books and every payslip turns to paid: whoever has no IBAN is not in the bank file
  const nb = document.createElement('p'); nb.className = 'note small'; nb.dataset.nib = ''; if (nib.length) { nb.innerHTML = `${esc(tr('بلا آيبان، فلا يدخلون ملف البنك'))} (<b class="num">${nib.length}</b> · <b class="num">${money(nib.reduce((a, l) => a + n0(l.net), 0))}</b>): ${s81Who(nib.map(l => l.employee_id), em)}. ${esc(tr('التسجيل يشملهم وتظهر قسائمهم مصروفة: تأكد أن أجرهم وصلهم بطريق آخر.'))}`; box.insertAdjacentElement('afterend', nb); }
  const draw = async () => { nb.hidden = sel.value !== '1120'; const b = await db.rpc('pay_account_left', { p_company: S.cid, p_code: sel.value }).catch(() => null); box.className = 'small'; box.innerHTML = '';
    if (b != null && n0(b) < need) { box.className = 'note small'; box.innerHTML = `${esc(tr('رصيد الحساب في الدفاتر'))} <b class="num">${money(b)}</b>، ${esc(tr('أقل من مبلغ الصرف'))} <b class="num">${money(need)}</b>. ${esc(tr('تأكد أن الحساب صحيح وأن الإيداعات مسجلة.'))}`; } };
  sel.addEventListener('change', draw); draw();
}
// the hour's wage: no official text gives the divisor of a monthly wage, so the company chooses and sees what it changes
function s81Hour() { const cur = (S.company || {}).hour_basis || 'day8';
  modal(tr('أجر الساعة'), `${field('كيف يُحسب أجر الساعة من الأجر الشهري؟', `<select name="m">${opt('day8', tr('أجر اليوم ÷ 8 ساعات لكل الموظفين'), cur)}${opt('shift', tr('أجر اليوم ÷ ساعات وردية الموظف (8 على الأكثر)'), cur)}</select>`, 'wide')}
    <p class="small">${esc(tr('يدخل في الإضافي وحسم التأخير ومقابل الإجازة التعويضية. مثال: أجره 3,000 ودوامه 4 ساعات، فأجر ساعته 12.50 بالخيار الأول و25 بالثاني.'))}</p>
    <p class="muted small">${esc(tr('المادة 107 توجب أجر الساعة مضافا إليه 50% من الأجر الأساسي، والمادة 27 من اللائحة تطبق ذلك على العامل لبعض الوقت، ولم نجد نصا رسميا يحدد المقسوم عليه. راجع مختصا إن كان لديك دوام جزئي. يسري على المسيرات غير المعتمدة والقادمة.'))}</p>`,
    { onOk: async f => { await db.rpc('hour_basis_set', { p_company: S.cid, p_mode: f.m }); await loadContext(); toast(tr('تم الحفظ. أعد احتساب المسير المسودة ليظهر أثره')); route(); } }); }
