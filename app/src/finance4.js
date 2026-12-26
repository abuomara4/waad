/* Leases under IFRS 16 (0196) and the ten analytic dimensions (0197). */

/* ----- analytic dimensions: the company's own (region, channel, product line…) on journal lines ----- */
async function dimsLoad() {
  if (!can('je') && !can('ledger')) { S.dims = []; return S.dims; }
  const [ds, vs] = await Promise.all([db.get('analytic_dims', { company_id: 'eq.' + S.cid, order: 'slot' }).catch(() => []), db.get('analytic_values', { company_id: 'eq.' + S.cid, order: 'code' }).catch(() => [])]);
  S.dims = ds.map(d => Object.assign({}, d, { values: vs.filter(v => v.slot === d.slot) })); return S.dims;
}
const dimsOn = () => (S.dims || []).filter(d => d.active && d.values.some(v => v.active));
const dimName = d => (LANG === 'en' && d.name_en) || uN(d.name);
const dimHeads = () => dimsOn().map(d => `<th>${esc(dimName(d))}</th>`).join('');
const dimCells = l => dimsOn().map(d => `<td><select data-dim="${d.slot}" aria-label="${esc(dimName(d))}" style="min-width:110px">${none(((l || {}).dims || {})[d.slot] || '')}${d.values.filter(v => v.active).map(v => opt(v.id, v.code + ' · ' + uN(v.name), ((l || {}).dims || {})[d.slot] || '')).join('')}</select></td>`).join('');
const dimRead = tr => { const o = {}; $$('[data-dim]', tr).forEach(s => { if (s.value) o[s.dataset.dim] = s.value; }); return Object.keys(o).length ? o : undefined; };

VIEWS['#/dims'] = async (page, arg, q) => {
  if (!can('je')) { page.innerHTML = `<p class="muted">${esc(tr('غير مصرح'))}</p>`; return; }
  await dimsLoad();
  const slot = +((q && q.get('d')) || (S.dims[0] || {}).slot || 1), from = (q && q.get('from')) || fyStart(), to = (q && q.get('to')) || today();
  const cur = S.dims.find(d => d.slot === slot);
  const rep = cur ? await db.rpc('dim_report', { p_company: S.cid, p_slot: slot, p_from: from, p_to: to }).catch(() => []) : [];
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('الأبعاد التحليلية'))}</h1><div class="muted">${esc(tr('مركز التكلفة هو البعد الأول، ومعه حتى عشرة أبعاد خاصة بمنشأتك مثل المنطقة أو القناة أو خط المنتج. تختار قيمها في سطور القيود اليدوية ومسوداتها، والقيد العكسي يحمل أبعاد أصله.'))}</div></div>
      <button type="button" class="btn pri" id="dmn">+ ${esc(tr('بعد'))}</button></div>
    <div class="card"><div class="tabs" style="flex-wrap:wrap">${can('coa') || can('reports') ? `<button type="button" data-go="#/costcenters">${esc(tr('مركز التكلفة (البعد الأول)'))}</button>` : ''}${S.dims.map(d => `<button type="button" class="${d.slot === slot ? 'on' : ''}" data-go="#/dims?d=${d.slot}">${d.slot}. ${esc(dimName(d))}${d.active ? '' : ' (' + esc(tr('موقوف')) + ')'}</button>`).join('') || `<p class="muted">${esc(tr('لا توجد أبعاد بعد'))}</p>`}</div>
      ${cur ? `<div class="row" style="gap:6px;margin:8px 0;flex-wrap:wrap"><button type="button" class="btn sm" id="dme">${esc(tr('تعديل البعد'))}</button><button type="button" class="btn sm pri" id="dvn">+ ${esc(tr('قيمة'))}</button></div>
        ${tbl([{ t: 'الرمز', h: v => `<span class="num">${esc(v.code)}</span>` }, { t: 'الاسم', h: v => esc(uN(v.name)) }, { t: 'الحالة', h: v => v.active ? `<span class="badge ok">${esc(tr('متاح'))}</span>` : `<span class="badge">${esc(tr('موقوف'))}</span>` }], cur.values, { empty: 'لا قيم بعد', onRow: true })}` : ''}</div>
    ${cur ? `<div class="card"><form id="dmf" class="row" style="gap:6px;flex-wrap:wrap;align-items:center"><b>${esc(tr('تقرير البعد'))}</b><label style="margin:0">${esc(tr('من'))}</label><input type="date" name="from" value="${esc(from)}" style="width:auto"><label style="margin:0">${esc(tr('إلى'))}</label><input type="date" name="to" value="${esc(to)}" style="width:auto"><button class="btn sm">${esc(tr('عرض'))}</button></form>
      ${tbl([{ t: 'القيمة', h: r => r.code ? `<span class="num">${esc(r.code)}</span> ${esc(uN(r.name) || '')}` : `<span class="muted">${esc(tr('بدون قيمة'))}</span>` }, { t: 'الإيرادات', r: 1, h: r => money(r.revenue) }, { t: 'المصروفات', r: 1, h: r => money(r.expense) }, { t: 'الصافي', r: 1, h: r => `<b>${money(r.net)}</b>` }], rep, { empty: 'لا حركة في هذه الفترة' })}</div>` : ''}`;
  const dimForm = d => modal(d ? dimName(d) : tr('بعد تحليلي'), `<div class="fg">${d ? '' : field('الرقم (1 إلى 10)', `<select name="slot">${[1, 2, 3, 4, 5, 6, 7, 8, 9, 10].filter(n => !S.dims.some(x => x.slot === n)).map(n => opt(n, n)).join('')}</select>`)}
      ${field('الاسم', inp('name', d ? d.name : '', 'required maxlength="40"'))}${field('الاسم بالإنجليزية', inp('name_en', d ? d.name_en || '' : '', 'dir="ltr" maxlength="40"'))}${d ? field('الحالة', `<select name="active">${opt('true', tr('متاح'), String(d.active))}${opt('false', tr('موقوف'), String(d.active))}</select>`) : ''}</div>`,
    { onOk: async f => { if (d) await db.upd('analytic_dims', { company_id: 'eq.' + S.cid, slot: 'eq.' + d.slot }, { name: f.name.trim(), name_en: f.name_en.trim() || null, active: f.active === 'true' });
      else { if (!f.slot) throw new Error(tr('استُخدمت الأبعاد العشرة')); await db.ins('analytic_dims', { company_id: S.cid, slot: +f.slot, name: f.name.trim(), name_en: f.name_en.trim() || null }); location.hash = '#/dims?d=' + f.slot; return; }
      toast(tr('تم الحفظ')); route(); } });
  $('#dmn', page).onclick = () => { if (S.dims.length >= 10) return toast(tr('استُخدمت الأبعاد العشرة')); dimForm(null); };
  if (cur) {
    $('#dme', page).onclick = () => dimForm(cur);
    const valForm = v => modal(v ? v.code : tr('قيمة'), `<div class="fg">${field('الرمز', inp('code', v ? v.code : '', 'required maxlength="20" dir="ltr"'))}${field('الاسم', inp('name', v ? v.name : '', 'required maxlength="80"'))}
        ${v ? field('الحالة', `<select name="active">${opt('true', tr('متاح'), String(v.active))}${opt('false', tr('موقوف'), String(v.active))}</select>`) : ''}</div>`,
      { onOk: async f => { const row = { code: f.code.trim(), name: f.name.trim() }; if (v) await db.upd('analytic_values', { id: 'eq.' + v.id }, Object.assign(row, { active: f.active === 'true' })); else await db.ins('analytic_values', Object.assign(row, { company_id: S.cid, slot })); route(); } });
    $('#dvn', page).onclick = () => valForm(null);
    bindRows(page.querySelectorAll('.card')[0], cur.values, v => valForm(v));
    $('#dmf', page).onsubmit = e => { e.preventDefault(); const f = formData(e.target); location.hash = '#/dims?d=' + slot + '&from=' + f.from + '&to=' + f.to; };
  }
};

/* ----- leases (IFRS 16, lessee) ----- */
// remeasurement (0199, ¶39–46): the new payment, the months left and the rate; the figures are shown before posting
function leaseRemeasure(r, b) {
  const left = r.months - n0(b.months_done);
  const d = modal(tr('إعادة قياس') + ' ' + r.no, `<p class="small muted">${esc(tr('عند تغيّر الإيجار أو المدة أو معدل الخصم: يُعاد قياس الالتزام بالقيمة الحالية للدفعات الجديدة، ويُعدّل أصل حق الاستخدام بالفرق. تقصير المدة يخفض الأصل والالتزام بالنسبة أولا ويُثبت الفرق ربحا أو خسارة (الفقرات 39 إلى 46). يبدأ التغيير من أول شهر لم يُرحّل.'))}</p>
    <div class="fg">${field('الدفعة الجديدة', inp('pay', r.payment, 'type="number" min="0.01" step="0.01" required'))}${field('الأشهر المتبقية', inp('left', left, 'type="number" min="1" max="600" required'))}
      ${field('معدل الخصم السنوي % (المعدّل)', inp('rate', r.rate_pct, 'type="number" min="0" max="50" step="0.001"'))}${field('ملاحظة', inp('note', '', 'maxlength="300"'), 'wide')}</div>
    <div id="lmv"></div>`, { ok: 'معاينة', onOk: async f => {
      const a = { p_id: r.id, p_payment: +f.pay, p_months_left: +f.left, p_rate: +f.rate || 0 };
      if (d.dataset.ok !== JSON.stringify(a)) {
        const x = await db.rpc('lease_remeasure_preview', a), row = (t, v) => `<tr><td>${esc(tr(t))}</td><td class="num">${money(v)}</td></tr>`;
        $('#lmv', d).innerHTML = `<div class="tw"><table><tbody><tr><td>${esc(tr('تاريخ التغيير'))}</td><td>${fdate(x.date)}</td></tr>${row('الالتزام قبل التغيير', x.liability)}${row('القيمة الدفترية قبل التغيير', x.carrying)}
          ${n0(x.dec_rou) ? row('تخفيض الأصل لتقصير المدة', x.dec_rou) + row('تخفيض الالتزام لتقصير المدة', x.dec_liab) : ''}${row('الالتزام بعد إعادة القياس', x.new_liability)}${row('تعديل الأصل', x.adjust)}${row('أصل حق الاستخدام بعد التغيير', x.new_rou)}
          ${n0(x.gain) ? row(n0(x.gain) > 0 ? 'ربح' : 'خسارة', Math.abs(n0(x.gain))) : ''}</tbody></table></div>`;
        d.dataset.ok = JSON.stringify(a); $('#mok', d).textContent = tr('ترحيل إعادة القياس'); throw new Error(tr('راجع الأرقام ثم اضغط «ترحيل إعادة القياس»'));
      }
      await db.rpc('lease_remeasure', Object.assign(a, { p_note: f.note || null })); toast(tr('أُعيد قياس العقد')); route(); } });
}
const LS_ST = { draft: ['مسودة', ''], active: ['قائم', 'ok'], ended: ['منتهٍ', ''] };
VIEWS['#/leases'] = async page => {
  if (!can('je')) { page.innerHTML = `<p class="muted">${esc(tr('غير مصرح'))}</p>`; return; }
  const [rows, bal, parties, ccs] = await Promise.all([db.get('leases', { company_id: 'eq.' + S.cid, order: 'start_date.desc' }), db.rpc('lease_balances', { p_company: S.cid }).catch(() => []),
    db.get('parties', { company_id: 'eq.' + S.cid, kind: 'eq.supplier', select: 'id,name', order: 'name' }).catch(() => []), ccList().catch(() => [])]);
  const bm = {}; bal.forEach(b => bm[b.id] = b); const pm = {}; parties.forEach(p => pm[p.id] = p.name);
  const tot = k => bal.reduce((a, b) => a + n0(b[k]), 0);
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('عقود الإيجار (IFRS 16)'))}</h1><div class="muted">${esc(tr('للمستأجر: أصل حق الاستخدام والتزام الإيجار بالقيمة الحالية للدفعات، ثم الإهلاك والفائدة شهريا. العقد قصير الأجل (12 شهرا أو أقل) أو لأصل منخفض القيمة يُعفى ويُسجل مصروفا عند الدفع (الفقرات 5 إلى 8). راجع الأرقام مع محاسبك.'))}</div></div>
      <div class="row" style="gap:6px"><button type="button" class="btn" id="lsr">${esc(tr('ترحيل الإهلاك والفائدة حتى اليوم'))}</button><button type="button" class="btn pri" id="lsn">+ ${esc(tr('عقد إيجار'))}</button></div></div>
    <div class="g3"><div class="card kpi"><div class="muted small">${esc(tr('التزامات الإيجار'))}</div><div class="v">${money(tot('liability'))}</div></div><div class="card kpi"><div class="muted small">${esc(tr('القيمة الدفترية لأصول حق الاستخدام'))}</div><div class="v">${money(tot('carrying'))}</div></div><div class="card kpi"><div class="muted small">${esc(tr('العقود القائمة'))}</div><div class="v num">${rows.filter(r => r.status === 'active').length}</div></div></div>
    ${tbl([{ t: 'الرقم', h: r => `<span class="num">${esc(r.no)}</span>` }, { t: 'العقد', h: r => esc(uN(r.name)) + `<div class="small muted">${esc(pm[r.party_id] || '')}${r.exempt ? ' · ' + esc(tr('معفى')) : ''}</div>` }, { t: 'البداية', h: r => fdate(r.start_date) },
      { t: 'المدة', r: 1, h: r => arCount(r.months, 'شهر') }, { t: 'الدفعة', r: 1, h: r => money(r.payment) }, { t: 'الالتزام', r: 1, h: r => bm[r.id] ? money(bm[r.id].liability) : '—' },
      { t: 'الحالة', h: r => `<span class="badge ${LS_ST[r.status][1]}">${esc(tr(LS_ST[r.status][0]))}</span>` }], rows, { empty: 'لا توجد عقود', onRow: true })}`;
  schedBlocked(page, 'lease').catch(() => {});
  $('#lsr', page).onclick = async () => { try { const n = await db.rpc('lease_run', { p_company: S.cid, p_through: today() }); toast(tr('رُحّل') + ' ' + arCount(n, 'شهر')); route(); } catch (e) { toast(e.message); } };
  const form = r => modal(r ? r.no : tr('عقد إيجار'), `<div class="fg">${field('الأصل المستأجر', inp('name', r ? r.name : '', 'required maxlength="120"'), 'wide')}
      ${field('المؤجر', `<select name="party">${none(r && r.party_id)}${parties.map(p => opt(p.id, uN(p.name), r && r.party_id)).join('')}</select>`)}${field('تاريخ البداية', inp('start', r ? r.start_date : today(), 'type="date" required'))}
      ${field('المدة بالأشهر', inp('months', r ? r.months : 12, 'type="number" min="1" max="600" required'))}${field('الدفعة', inp('payment', r ? r.payment : '', 'type="number" min="0.01" step="0.01" required'))}
      ${field('كل', `<select name="every">${[[1, 'شهر'], [3, 'ربع سنة'], [6, 'نصف سنة'], [12, 'سنة']].map(([v, t]) => opt(v, tr(t), r ? r.every_months : 1)).join('')}</select>`)}
      ${field('توقيت الدفع', `<select name="advance">${opt('true', tr('مقدما (أول الفترة)'), String(r ? r.advance : true))}${opt('false', tr('مؤخرا (آخر الفترة)'), String(r ? r.advance : true))}</select>`)}
      ${field('معدل الخصم السنوي % (الضمني أو معدل الاقتراض الإضافي)', inp('rate', r ? r.rate_pct : '', 'type="number" min="0" max="50" step="0.001"'))}${field('التكاليف المباشرة الأولية', inp('idc', r ? r.idc : 0, 'type="number" min="0" step="0.01"'))}
      ${field('يُدفع من', `<select name="paid_from">${opt('1120', tr('البنك'), r ? r.paid_from : '1120')}${opt('1110', tr('الصندوق'), r ? r.paid_from : '1120')}</select>`)}${field('مركز التكلفة', `<select name="cc">${none(r && r.cost_center_id)}${ccs.filter(c => c.active).map(c => opt(c.id, ccName(c), r && r.cost_center_id)).join('')}</select>`)}
      <label class="row small wide" style="gap:6px"><input type="checkbox" name="exempt" style="width:auto" ${r && r.exempt ? 'checked' : ''}> ${esc(tr('معفى: قصير الأجل (12 شهرا أو أقل) أو أصل منخفض القيمة'))}</label>
      <label class="row small wide" style="gap:6px"><input type="checkbox" name="low" style="width:auto"> ${esc(tr('أصل منخفض القيمة (عقد أطول من 12 شهرا)'))}</label></div>`,
    { onOk: async f => { await db.rpc('lease_save', { p_company: S.cid, p: { id: r ? r.id : null, name: f.name, party: f.party, start: f.start, months: +f.months, payment: +f.payment, every: +f.every, advance: f.advance === 'true', rate: +f.rate || 0, idc: +f.idc || 0,
        exempt: !!f.exempt, low_value: !!f.low, paid_from: f.paid_from, cc: f.cc } }); toast(tr('تم الحفظ')); route(); } });
  $('#lsn', page).onclick = () => form(null);
  bindRows(page, rows, async r => {
    const sch = r.exempt ? [] : await db.rpc('lease_schedule', { p_payment: r.payment, p_every: r.every_months, p_months: r.months, p_annual_pct: r.rate_pct, p_advance: r.advance, p_include0: !!r.cont });
    const b = bm[r.id] || { paid: [] }, paid = new Set(b.paid || []), td = today();
    const due = m => { const d0 = new Date(r.start_date + 'T00:00:00'); d0.setMonth(d0.getMonth() + m); return d0.toISOString().slice(0, 10); };
    const payRows = r.exempt ? [...Array(r.months / r.every_months).keys()].map(k => ({ m: k * r.every_months, payment: r.payment })) : sch.filter(s => (s.m > 0 || r.cont) && n0(s.payment) > 0);
    const d = modal(r.no + ' · ' + uN(r.name), `<p class="small">${fdate(r.start_date)} · ${esc(arCount(r.months, 'شهر'))} · ${money(r.payment)} ${esc(tr('كل'))} ${r.every_months} ${esc(tr('شهر'))} · ${esc(tr(r.advance ? 'مقدما' : 'مؤخرا'))} · ${r.rate_pct}%</p>
      ${r.status !== 'draft' && !r.exempt ? `<p>${esc(tr('الالتزام الأولي'))} ${money(r.liability0)} · ${esc(tr('أصل حق الاستخدام'))} ${money(r.rou0)} · ${esc(tr('الالتزام الآن'))} <b>${money(b.liability)}</b> · ${esc(tr('القيمة الدفترية'))} <b>${money(b.carrying)}</b></p>` : ''}
      ${!r.exempt ? `<details${r.status === 'draft' ? ' open' : ''}><summary>${esc(tr('جدول الالتزام'))}</summary><div class="tw"><table><thead><tr><th>${esc(tr('الشهر'))}</th><th>${esc(tr('الرصيد أول الشهر'))}</th><th>${esc(tr('الفائدة'))}</th><th>${esc(tr('الدفعة'))}</th><th>${esc(tr('الرصيد آخر الشهر'))}</th></tr></thead><tbody>
        ${sch.map(s => `<tr><td class="num">${s.m}</td><td class="num">${money(s.opening)}</td><td class="num">${money(s.interest)}</td><td class="num">${n0(s.payment) ? money(s.payment) : ''}</td><td class="num">${money(s.closing)}</td></tr>`).join('')}</tbody></table></div></details>` : ''}
      ${r.status === 'active' ? `<h3>${esc(tr('الدفعات'))}</h3>${payRows.filter(p => !paid.has(p.m)).slice(0, 6).map(p => `<div class="row" style="gap:8px;margin:4px 0"><span class="num">${fdate(due(p.m))}</span> ${money(p.payment)} <button type="button" class="btn sm" data-lp="${p.m}" ${due(p.m) > td ? 'disabled' : ''}>${esc(tr('سداد'))}</button></div>`).join('') || `<p class="muted small">${esc(tr('سُددت كل الدفعات المستحقة'))}</p>`}` : ''}
      <div class="row" style="gap:6px;margin-top:10px;flex-wrap:wrap">${r.status === 'draft' ? `<button type="button" class="btn pri" id="lst">${esc(tr('بدء العقد وترحيل قيده'))}</button><button type="button" class="btn" id="lse">${esc(tr('تعديل'))}</button><button type="button" class="btn danger" id="lsd">${esc(tr('حذف'))}</button>` : ''}
        ${r.status === 'active' && !r.exempt ? `<button type="button" class="btn" id="lsm">${esc(tr('إعادة القياس (تغيّر الإيجار أو المدة)'))}</button>` : ''}
        ${r.status === 'active' ? `<button type="button" class="btn danger" id="lsx">${esc(tr('إنهاء العقد'))}</button>` : ''}</div>
      ${r.prev_id ? `<p class="small muted">${esc(tr('استمرار لعقد سابق بعد إعادة القياس'))}</p>` : ''}`, { wide: true, ok: 'إغلاق' });
    const act = (sel, fn) => { if ($(sel, d)) $(sel, d).onclick = async () => { try { await fn(); d.close(); toast(tr('تم الحفظ')); route(); } catch (e) { showErr($('#merr', d), e); } }; };
    act('#lst', () => db.rpc('lease_start', { p_id: r.id })); act('#lsd', () => db.rpc('lease_delete', { p_id: r.id }));
    act('#lsx', () => db.rpc('lease_end', { p_id: r.id, p_date: td }));
    if ($('#lse', d)) $('#lse', d).onclick = () => { d.close(); form(r); };
    if ($('#lsm', d)) $('#lsm', d).onclick = () => { d.close(); leaseRemeasure(r, b); };
    $$('[data-lp]', d).forEach(x => x.onclick = async () => { try { await db.rpc('lease_pay', { p_id: r.id, p_m: +x.dataset.lp, p_date: td }); d.close(); toast(tr('سُجّل السداد')); route(); } catch (e) { showErr($('#merr', d), e); } });
  });
};
