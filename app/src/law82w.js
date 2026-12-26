'use strict';
/* ===== 0382 the rules due up to the end of January 2027: the small parts on existing screens =====
   the bell's training line, the wave 25 card in #/tax, the «ready to bid» tab of #/companydocs, the kind of a training in its form.
   Tourism localization is drawn in #/profwage (hrnew_b.js), the training disclosure in #/traindisc (law82v.js). */
const L82_SRC = { train: 'https://www.hrsd.gov.sa/sites/default/files/2023-08/19082023.pdf', law: 'https://www.uqn.gov.sa/decisions-and-regulations/4001762', reg: 'https://www.uqn.gov.sa/decisions-and-regulations/4002573',
  decree: 'https://www.uqn.gov.sa/decisions-and-regulations/4001759', wave: 'https://zatca.gov.sa/ar/MediaCenter/News/Pages/Wave25-E-invoicing.aspx' };
const l82Link = (k, t) => `<a href="${esc(L82_SRC[k])}" target="_blank" rel="noopener">${esc(tr(t))}</a>`;
const l82Help = t => `<p class="muted small">${esc(tr(t))}</p>`;

async function law82Notifs(add, safe) {
  if (!modOn('hr') || !hrCan('hr_train')) return;
  const d = await safe(db.rpc('train_due', { p_company: S.cid })); if (!d) return;
  add(tr(d.days < 0 ? 'فات موعد الإفصاح عن بيانات التدريب في قوى' : 'الإفصاح عن بيانات التدريب في قوى، آخر موعد') + ' ' + d.due, '#/traindisc?y=' + d.year, { hot: d.days <= 14 ? 1 : 0 });
}

/* ---------- #/tax: e-invoicing, wave 25 ---------- */
async function law82Wave(box) {
  if (!box || !can('vat')) return;
  const x = await db.rpc('wave25_state', { p_company: S.cid }).catch(() => null); if (!x || x.linked || !x.can || !box.isConnected) return;
  const w = LAW82.wave(x.years), a = x.answer, held = (x.years || []).filter(y => y.std != null || y.zero != null), started = today() >= LAW82.W25.start, lim = money(LAW82.W25.limit);
  const set = v => busy(null, async () => { try { await db.rpc('rule_mark_set', { p_company: S.cid, p_rule: 'wave25', p_year: 0, p_answer: v }); toast(tr('حُفظت إجابتك')); BELL_AT = 0; await law82Wave(box); } catch (e) { toast(e.message); } });
  const btns = `<div class="row" style="gap:8px;flex-wrap:wrap">${[['yes', 'نعم، تجاوزته في سنة أو أكثر'], ['no', 'لا، لم أتجاوزه في أي سنة منها'], ['linked', 'مرتبطون بفاتورة من نظام آخر']].map(([k, t]) => `<button type="button" class="btn sm ${a === k ? 'pri' : ''}" data-w25="${k}" aria-pressed="${a === k}">${esc(tr(t))}</button>`).join('')}</div>`;
  const src = `<p class="muted small">${l82Link('wave', 'إعلان الهيئة عن المجموعة الخامسة والعشرين')} · ${esc(tr('للمساعدة وليس استشارة قانونية. الهيئة تُشعر المنشآت المشمولة، وإشعارها هو المرجع.'))}</p>`;
  const quiet = (a === 'no' && w.st !== 'over') || a === 'linked';
  if (quiet) { box.innerHTML = `<details class="small" style="margin-bottom:12px"><summary>${esc(tr('الفوترة الإلكترونية، المجموعة 25'))}: ${esc(tr(a === 'no' ? 'أجبت أن إيراداتك لم تتجاوز الحد' : 'أجبت أنكم مرتبطون من نظام آخر'))}</summary><div style="padding:8px 0">${btns}${src}</div></details>`; }
  else {
    const inn = w.st === 'over' || a === 'yes';
    box.innerHTML = `<div class="card" style="border-inline-start:4px solid var(--brand-blue,#217FE1)"><h2>${esc(tr('الفوترة الإلكترونية: المجموعة الخامسة والعشرون'))}</h2>
      <p>${esc(tr('تشمل كل منشأة تجاوزت إيراداتها الخاضعة لضريبة القيمة المضافة'))} ${lim} ${esc(tr('في أي سنة من 2022 أو 2023 أو 2024 أو 2025. يبدأ ربطها بمنصة فاتورة من'))} <b class="num" style="white-space:nowrap">${fdate(LAW82.W25.start)}</b>.</p>
      ${w.st === 'over' ? `<div class="note warn">${esc(tr('مبيعاتك الخاضعة للنسبة الأساسية في وعد تجاوزت الحد في'))} <b class="num">${w.years.join('، ')}</b>${a === 'no' ? ' ' + esc(tr('خلافا لإجابتك، راجعها')) : ''}. ${esc(tr('منشأتك غير مرتبطة بعد.'))}</div>`
        : a === 'yes' ? `<div class="note warn">${esc(tr(started ? 'بدأ موعد الربط ومنشأتك غير مرتبطة بعد.' : 'بحسب إجابتك تشملك المجموعة، ومنشأتك غير مرتبطة بعد.'))}</div>`
        : w.st === 'maybe' ? `<div class="note">${esc(tr('مع المبيعات الخاضعة لنسبة الصفر تتجاوز مبيعاتك في وعد الحد في'))} <b class="num">${w.years.join('، ')}</b>. ${esc(tr('تأكد من إقراراتك أو من الهيئة.'))}</div>` : ''}
      ${held.length ? tbl([{ t: 'السنة', h: y => `<span class="num">${y.year}</span>` }, { t: 'المبيعات الخاضعة للنسبة الأساسية', r: 1, h: y => y.std == null ? esc(tr('لا بيانات في وعد')) : money(y.std) }, { t: 'المبيعات الخاضعة لنسبة الصفر', r: 1, h: y => y.zero == null ? '—' : money(y.zero) }], x.years, { page: false, search: false }) : ''}
      ${w.st === 'over' ? '' : `<p class="small">${esc(tr(held.length ? 'قد لا تكون كل مبيعات تلك السنوات مسجلة في وعد.' : 'لا توجد في وعد مبيعات لتلك السنوات.'))} ${esc(tr('هل تجاوزت إيراداتك الخاضعة للضريبة الحد في أي سنة منها؟ راجع إقراراتك الضريبية.'))}</p>`}${w.st === 'over' && a !== 'no' ? btns.replace(/<button[^>]*data-w25="(?:yes|no)"[\s\S]*?<\/button>/g, '') : btns}
      ${inn ? `<p class="small">${esc(tr('الربط من إعدادات المنشأة، «الربط مع فاتورة»، ويحتاج رمزا من بوابة فاتورة.'))} <a href="#/settings">${esc(tr('فتح الإعدادات'))}</a></p>` : ''}${src}</div>`; }
  $$('[data-w25]', box).forEach(b => b.onclick = () => set(b.dataset.w25));
}

/* ---------- #/companydocs?t=bid: the papers of a government tender ---------- */
const L82_ON = [['build', 'أعمال إنشاءات أو مقاولات'], ['eng', 'أعمال هندسية'], ['classification', 'أعمال يُشترط لها التصنيف'], ['local', 'وثائق المنافسة تطلب المحتوى المحلي'], ['licence', 'نشاط يحتاج ترخيصا من جهة مختصة'], ['sme', 'منشأتنا صغيرة أو متوسطة محلية']];
const L82_ST = { ok: ['ساري', 'ok'], expired: ['منتهي', 'bad'], missing: ['غير مسجل في وعد', 'bad'], nodate: ['بلا تاريخ انتهاء، تأكد من سريانه', 'wait'], branch: ['مسجل لفرع فقط، تأكد أنه يغطي المنشأة', 'wait'],
  ask: ['تأكد من التأكيد السنوي', 'wait'], confirm: ['حل موعد التأكيد السنوي', 'bad'] };
function law82Bid(box, docs, q) {
  const on = {}, first = !q.has('d'); L82_ON.forEach(([k]) => { on[k] = first ? k === 'build' && (S.company || {}).industry === 'contracting' : q.get(k) === '1'; });
  const day = /^\d{4}-\d{2}-\d{2}$/.test(q.get('d') || '') ? q.get('d') : today(), rows = LAW82.bid(docs, on, day), bad = LAW82.bidBad(rows), ask = rows.some(r => r.st === 'ask'), cr = rows.find(r => r.k === 'cr');
  const nm = k => CO_DOC_T[k][LANG === 'en' ? 1 : 0];
  box.innerHTML = `<div class="card"><form id="l82b"><p>${esc(tr('حدد ما ينطبق على المنافسة وتاريخ تقديم العرض، ويقارن وعد الوثائق المطلوبة بمستندات منشأتك.'))}</p>
      <div class="fg">${field('تاريخ تقديم العرض', `<input type="date" name="d" value="${esc(day)}" required>`)}</div>
      <div style="display:grid;gap:6px;margin:10px 0">${L82_ON.map(([k, t]) => `<label class="row small" style="gap:8px;flex-wrap:nowrap;min-height:32px"><input type="checkbox" name="${k}"${on[k] ? ' checked' : ''} style="width:auto"> <span>${esc(tr(t))}</span></label>`).join('')}</div>
      <button class="btn pri">${esc(tr('تحديث القائمة'))}</button> <button type="button" class="btn" id="l82x">${esc(tr('تصدير وطباعة'))}</button></form></div>
    <div id="l82r"><div class="note ${bad ? 'warn' : ask ? '' : 'ok'}" role="status">${bad ? `${esc(tr('وثائق تحتاج متابعة قبل التقديم'))}: <b class="num">${bad}</b>` : esc(tr(ask ? 'بقية الوثائق المحددة مسجلة وسارية في تاريخ التقديم.' : 'الوثائق المحددة مسجلة وسارية في تاريخ التقديم.'))}${ask ? ' ' + esc(tr('ويبقى أن تتأكد من التأكيد السنوي للسجل التجاري.')) : ''}</div>
      ${tbl([{ t: 'المادة', h: r => `<span class="num">15 (1)</span> <span data-nt>${LAW82.letter(r.l, LANG === 'en')}</span>` }, { t: 'المستند', h: r => `<b>${esc(nm(r.k))}</b>` }, { t: 'الحالة', h: r => `<span class="badge ${L82_ST[r.st][1]}">${esc(tr(L82_ST[r.st][0]))}</span>` },
        { t: 'الرقم', h: r => r.doc && r.doc.doc_no ? `<span class="num">${esc(r.doc.doc_no)}</span>` : '—' }, { t: 'الانتهاء', h: r => r.doc && r.k === 'cr' && r.doc.confirm_due ? fdate(r.doc.confirm_due) + ` <span class="muted small">${esc(tr('التأكيد السنوي'))}</span>` : r.doc && r.doc.expiry_date ? fdate(r.doc.expiry_date) : '—' }], rows, { page: false, search: false })}
      ${cr && cr.doc && cr.st !== 'ok' ? `<p class="small">${esc(tr('ليس للسجل التجاري تاريخ انتهاء في النظام الجديد، بل تأكيد سنوي لبياناته (المادة 11)، ويُعلق إذا مضى 90 يوما على موعد التأكيد دون تقديمه (المادة 15). سجّل موعد التأكيد القادم في مستند السجل.'))} <a href="https://www.uqn.gov.sa/details?p=26565" target="_blank" rel="noopener">${esc(tr('نظام السجل التجاري'))}</a></p>` : ''}
      <p class="small">${esc(tr('السجل والزكاة أو الضريبة والغرفة مطلوبة ممن يلزمه النظام بها. وللجهة الحكومية أن تطلب وثائق أخرى بحسب الأعمال، والجمعيات والكيانات غير الربحية تقدم شهادة تسجيلها. شروط المنافسة نفسها هي المرجع.'))}</p>
      <div class="note small"><b>${esc(tr('أي نظام يحكم المنافسة؟'))}</b> ${esc(tr('يعمل بالنظام الجديد بعد 120 يوما من نشره (المادة 101)، وبحسابنا من تاريخ 4 سبتمبر 2026 في صفحة أم القرى يكون ذلك نحو 2 يناير 2027. المنافسة التي طُرحت أثناء سريان النظام السابق (المرسوم الملكي 128 لعام 1440هـ) تبقى على أحكامه (المرسوم م/76، ثالثا)، ولوزير المالية تطبيق بعض أحكام النظام الجديد عليها.'))}</div>
      <p class="muted small">${l82Link('reg', 'اللائحة التنفيذية، المادة 15')} · ${l82Link('law', 'نظام المنافسات والمشتريات الحكومية')} · ${l82Link('decree', 'المرسوم الملكي م/76')} · ${esc(tr('للمساعدة وليس استشارة قانونية. وعد غير مرتبط بمنصة اعتماد ولا يتحقق من الشهادات لدى جهاتها.'))}</p></div>`;
  $('#l82b', box).onsubmit = e => { e.preventDefault(); const f = formData(e.target), p = new URLSearchParams({ t: 'bid', d: f.d || today() }); L82_ON.forEach(([k]) => { if (f[k]) p.set(k, '1'); }); location.hash = '#/companydocs?' + p; };
  $('#l82x', box).onclick = () => exportMenu($('#l82r', box), 'tender-papers-' + day, tr('وثائق المنافسات الحكومية'));
}

/* ---------- the training form: its kind, and the units it is worth ---------- */
const law82Fields = v => field('نوع التدريب', `<select name="kind">${opt('', tr('غير محدد'), v.kind || '')}${Object.entries(LAW82.KINDS).map(([k, t]) => opt(k, tr(t), v.kind || '')).join('')}</select>`)
  + `<div data-l82m hidden>${field('المدة بأيام العمل، أو الساعات الدراسية للدراسة', inp('measure', v.measure, 'type="number" step="0.5" min="0"'))}</div><p class="muted small wide" data-l82u role="status"></p>`;
function law82Bind(d) {
  const g = k => d.querySelector(`[name=${k}]`), draw = () => { const k = g('kind').value, by = LAW82.BY_MEASURE.has(k), u = LAW82.units(k, g('hours').value, g('measure').value); d.querySelector('[data-l82m]').hidden = !by;
    d.querySelector('[data-l82u]').textContent = u == null ? '' : tr('الوحدات التدريبية بحسب دليل الإفصاح') + ': ' + Math.round(u * 100) / 100; };
  ['kind', 'hours', 'measure'].forEach(k => { g(k).addEventListener('input', draw); }); draw();
}
const law82Row = f => ({ kind: blank(f.kind), measure: LAW82.BY_MEASURE.has(f.kind) && f.measure !== '' ? +f.measure : null });
