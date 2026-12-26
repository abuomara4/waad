/* ===== non-Saudi staff and sponsorship (0169): «الموظفون غير السعوديين» =====
   Waad does not connect to Muqeem or Qiwa: HR records what was done there; Waad reminds and calculates. */
const SPN = { company: ['على كفالة المنشأة', 'ok'], transfer: ['نقل كفالة قيد الإجراء', 'wait'], ajeer: ['عن طريق أجير', ''], other: ['على كفالة جهة أخرى', ''], family: ['على كفالة فرد من أسرته', ''], gcc: ['مواطن خليجي', ''], exempt: ['مستثنى', ''], unset: ['غير محدد', 'bad'] };
const DOC_N = { iqama: 'الإقامة', passport: 'الجواز', work_permit: 'رخصة العمل' };
const FEX = { requested: 'طُلبت', issued: 'صدرت', departed: 'غادر' };
const XFER_STEPS = ['موافقة الموظف كتابيا', 'تقديم طلب النقل', 'موافقة صاحب العمل الحالي أو انتهاء المهلة', 'سداد المقابل المالي والرسوم', 'اكتمال النقل وتحديث الإقامة'];
VIEWS['#/expats'] = async page => {
  const hr = has('owner', 'admin', 'hr');
  if (!hr && !(typeof hrCan === 'function' && hrCan('hr_emp'))) { page.innerHTML = '<div class="err">غير مصرح</div>'; return; }
  const [o, em, trs] = await Promise.all([db.rpc('expat_overview', { p_company: S.cid }), employeesMap(true), db.get('sponsor_transfers', { company_id: 'eq.' + S.cid, order: 'created_at.desc', limit: 100 }).catch(() => [])]);
  const td = today(), xs = Object.values(em).filter(e => !e.is_saudi && (!e.end_date || e.end_date >= td));
  const sp = o.by_sponsor || {}, fees = o.fees || {}, ren = o.renewals || { total: 0, by_month: [] };
  const d30 = o.docs.filter(d => d.days <= 30), sb = k => `<span class="badge ${SPN[k || 'unset'][1]}">${esc(tr(SPN[k || 'unset'][0]))}</span>`;
  page.innerHTML = `<div class="head"><div><h1>${esc(tr('الموظفون غير السعوديين'))}</h1><div class="muted">${esc(tr('الكفالة والإقامات ورخص العمل والجوازات، ومن هو خارج المملكة، ونقل الكفالة، وتكاليف التجديد. وعد لا يتصل بمقيم ولا قوى: تسجّل الموارد البشرية ما تم هناك، ووعد يذكّر ويحسب.'))}</div></div>
      ${hr ? `<div class="row" style="gap:6px"><button class="btn" id="xps">${esc(tr('تكاليف التجديد والإعدادات'))}</button><button class="btn pri" id="xpt">+ ${esc(tr('متابعة نقل كفالة'))}</button></div>` : ''}</div>
    <div class="grid">${[['غير السعوديين', o.total], ['على كفالة المنشأة', sp.company || 0], ['على كفالة أخرى أو أجير', (sp.other || 0) + (sp.ajeer || 0) + (sp.family || 0)], ['نقل كفالة قيد الإجراء', sp.transfer || 0],
      ['مستندات تنتهي خلال 30 يوما', d30.length], ['خارج المملكة الآن', o.abroad.length]].map(([t, v]) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num">${v}</div></div>`).join('')}</div>
    ${(sp.unset || 0) ? `<div class="note">⚠️ ${esc(tr('موظفون غير سعوديين بدون حالة كفالة'))}: <b class="num">${sp.unset}</b> · ${esc(tr('حدّدها من الجدول أدناه'))}</div>` : ''}
    <div class="card" id="xpe"><div class="row" style="gap:8px;flex-wrap:wrap;align-items:center"><h2 style="margin:0">${esc(tr('الموظفون'))}</h2>${xs.length > 300 ? '' : `<input type="search" id="xpq" placeholder="${esc(tr('بحث بالاسم أو الرقم أو الجنسية'))}" aria-label="${esc(tr('بحث بالاسم أو الرقم أو الجنسية'))}" style="flex:1;min-width:160px;max-width:320px">`}${hr && (sp.unset || 0) ? `<button type="button" class="btn sm" id="xpm">${esc(tr('تحديد الكفالة لعدة موظفين'))}</button>` : ''}</div>${tbl([{ t: 'الموظف', h: e => `<span data-nt>${esc(e.full_name)}</span> <span class="small muted num">${esc(e.emp_no)}</span>` },
      { t: 'الجنسية', h: e => esc(e.nationality && typeof natName === 'function' ? natName(e.nationality) : '—') }, { t: 'رقم الإقامة', h: e => `<span class="num">${esc(e.national_id || '—')}</span>` },
      { t: 'الكفالة', h: e => sb(e.sponsorship) + (e.sponsor_name ? `<div class="small muted" data-nt>${esc(e.sponsor_name)}</div>` : '') }, { t: 'المهنة في الإقامة', h: e => `<span data-nt>${esc(e.iqama_job || '—')}</span>` },
      { t: 'رقم الحدود', h: e => `<span class="num">${esc(e.border_no || '—')}</span>` }], xs, { empty: 'لا يوجد موظفون غير سعوديين', onRow: hr })}</div>
    <div class="grid2" style="display:grid;grid-template-columns:repeat(auto-fit,minmax(min(300px,100%),1fr));gap:12px">
      <div class="card"><h2>${esc(tr('حسب الجنسية'))}</h2>${o.by_nat.map(x => { const m = Math.max(1, ...o.by_nat.map(y => y.n)); return `<div class="row small" style="gap:8px;margin:5px 0"><span style="width:110px">${esc(x.nat !== '—' && typeof natName === 'function' ? natName(x.nat) : '—')}</span><div style="flex:1;height:9px;background:var(--line);border-radius:5px"><div style="width:${Math.round(x.n / m * 100)}%;height:100%;background:var(--brand-blue,#217FE1);border-radius:5px"></div></div><b class="num">${x.n}</b></div>`; }).join('') || `<p class="muted">—</p>`}</div>
      <div class="card"><h2>${esc(tr('تكاليف التجديد خلال 12 شهرا'))}</h2><div class="v" style="font-size:22px;font-weight:700">${money(ren.total)}</div>
        <div class="small muted">${esc(tr('بالمبالغ السنوية التي أدخلتها المنشأة'))} (${esc(tr('الإقامة'))} ${money(fees.iqama || 0)} · ${esc(tr('رخصة العمل'))} ${money(fees.work_permit || 0)})</div>
        ${ren.by_month.length ? tbl([{ t: 'الشهر', h: x => `<span class="num">${esc(String(x.month).slice(0, 7))}</span>` }, { t: 'المبلغ', r: 1, h: x => money(x.amount) }], ren.by_month, {}) : ''}
        ${!fees.iqama && !fees.work_permit ? `<p class="note small">${esc(tr('أدخل تكاليف التجديد السنوية لمنشأتك من «تكاليف التجديد والإعدادات» ليحسبها النظام ويدخلها في توقع التدفق النقدي.'))}</p>` : ''}</div></div>
    <div class="card"><h2>${esc(tr('إقامات ورخص عمل وجوازات تنتهي خلال 90 يوما'))}</h2>${tbl([{ t: 'الموظف', h: d => `<span data-nt>${esc(d.name)}</span>` }, { t: 'المستند', h: d => esc(tr(DOC_N[d.type] || d.type)) },
      { t: 'الرقم', h: d => `<span class="num">${esc(d.no || '')}</span>` }, { t: 'الانتهاء', h: d => fdate(d.expiry) }, { t: 'متبقي', r: 1, h: d => `<b class="numt ${d.days < 0 ? 'bad' : d.days <= 30 ? 'wait' : ''}">${d.days < 0 ? esc(tr('منتهي')) : esc(arCount(d.days, 'يوم'))}</b>` }], o.docs, { empty: 'لا توجد مستندات تنتهي قريبا' })}</div>
    <div class="card"><h2>${esc(tr('خارج المملكة الآن (خروج وعودة)'))}</h2>${tbl([{ t: 'الموظف', h: a => `<span data-nt>${esc(a.name)}</span>` }, { t: 'السفر', h: a => fdate(a.from) }, { t: 'العودة المتوقعة', h: a => a.back ? fdate(a.back) : '—' },
      { t: 'انتهاء التأشيرة', h: a => a.expires ? fdate(a.expires) : '—' }, { t: '', h: a => a.late ? `<span class="badge bad">${esc(tr('تأخر عن العودة'))}</span>` : '' }], o.abroad, { empty: 'لا يوجد أحد خارج المملكة' })}</div>
    <div class="card" id="xptr"><h2>${esc(tr('متابعة نقل الكفالة'))}</h2>${tbl([{ t: 'الموظف', h: x => `<span data-nt>${esc((em[x.employee_id] || {}).full_name || '')}</span>` }, { t: 'الاتجاه', h: x => esc(tr(x.direction === 'in' ? 'إلى كفالتنا' : 'من كفالتنا')) },
      { t: 'الطرف الآخر', h: x => `<span data-nt>${esc(x.other_party || '')}</span>` }, { t: 'الخطوات', h: x => `<span class="num">${x.steps.filter(s => s.done).length}/${x.steps.length}</span>` },
      { t: 'الحالة', h: x => `<span class="badge ${x.status === 'done' ? 'ok' : x.status === 'open' ? 'wait' : ''}">${esc(tr({ open: 'جارية', done: 'مكتملة', cancelled: 'ملغاة' }[x.status]))}</span>` }], trs, { empty: 'لا توجد متابعات نقل كفالة', onRow: hr })}</div>
    ${o.mismatch.length ? `<div class="card"><h2>${esc(tr('المهنة في الإقامة تختلف عن المسمى الوظيفي'))}</h2>${tbl([{ t: 'الموظف', h: x => `<span data-nt>${esc(x.name)}</span>` }, { t: 'المسمى في وعد', h: x => `<span data-nt>${esc(x.job)}</span>` }, { t: 'المهنة في الإقامة', h: x => `<span data-nt>${esc(x.iqama_job)}</span>` }], o.mismatch, {})}
      <p class="small muted">${esc(tr('راجع المهنة في الإقامة إذا كان العمل الفعلي مختلفا عنها.'))}</p></div>` : ''}
    <div class="card"><h2>${esc(tr('نهاية خدمة غير السعوديين: الخروج النهائي'))}</h2>${tbl([{ t: 'الموظف', h: x => `<span data-nt>${esc(x.name)}</span>` }, { t: 'نهاية الخدمة', h: x => fdate(x.end) },
      { t: 'الخروج النهائي', h: x => x.exit ? esc(tr(FEX[x.exit])) + (x.exit_on ? ' ' + fdate(x.exit_on) : '') : `<span class="badge wait">${esc(tr('لم يُسجّل'))}</span>` }], o.leaving, { empty: 'لا يوجد' })}</div>`;
  if ($('#xpq', page)) $('#xpq', page).oninput = ev => { const q = ev.target.value.trim().toLowerCase(); $$('#xpe tbody tr', page).forEach(tr0 => { tr0.hidden = !!q && !tr0.textContent.toLowerCase().includes(q); }); };
  if (!hr) return;
  // 0370: one state for many of those who have none
  if ($('#xpm', page)) $('#xpm', page).onclick = () => { const un = xs.filter(e => !e.sponsorship);
    const d = modal(tr('تحديد الكفالة لعدة موظفين'), `${field('الكفالة', `<select name="sp">${['company', 'transfer', 'ajeer'].map(k => opt(k, tr(SPN[k][0]))).join('')}</select>`, 'wide')}<label class="row small" style="gap:6px;margin:10px 0"><input type="checkbox" id="xma" style="width:auto"> ${esc(tr('تحديد الكل'))} (<span class="num">${un.length}</span>)</label>
        <div style="max-height:300px;overflow:auto">${un.map(e => `<label class="row small" style="gap:6px"><input type="checkbox" data-xm1="${esc(e.id)}" style="width:auto"> <span data-nt>${esc(e.full_name)}</span> <span class="num muted">${esc(e.emp_no)}</span></label>`).join('')}</div>`,
      { ok: 'حفظ', onOk: async (f, dd) => { const ids = $$('[data-xm1]:checked', dd).map(x => x.dataset.xm1); if (!ids.length) throw new Error(tr('اختر موظفا واحدا على الأقل')); const n = await db.rpc('expat_set_many', { p_company: S.cid, p_emps: ids, p_sponsorship: f.sp }); cache.emps = null; toast(tr('تم الحفظ') + ': ' + n); route(); } });
    $('#xma', d).onchange = ev => $$('[data-xm1]', d).forEach(x => { x.checked = ev.target.checked; }); };
  // one employee: sponsorship, border number, occupation, final exit
  bindRows($('#xpe', page), xs, e => { const d = modal(tr('بيانات الكفالة') + ' · ' + uT(e.full_name), `<div class="fg">
      ${field('الكفالة', `<select name="sp" id="xsp">${Object.entries(SPN).filter(([k]) => k !== 'unset').map(([k, v]) => opt(k, tr(v[0]), e.sponsorship || 'company')).join('')}</select>`)}
      <div id="xsn">${field('اسم الكفيل أو الجهة', inp('sn', e.sponsor_name || '', 'maxlength="150"'))}</div>
      ${field('رقم الحدود', inp('bn', e.border_no || '', 'dir="ltr" inputmode="numeric" maxlength="12"'))}${field('المهنة في الإقامة', inp('ij', e.iqama_job || '', 'maxlength="120"'))}
      ${e.end_date ? field('الخروج النهائي', `<select name="fx"><option value="">—</option>${Object.entries(FEX).map(([k, t]) => opt(k, tr(t), e.final_exit || '')).join('')}</select>`) + field('تاريخه', `<input type="date" name="fxo" value="${e.final_exit_on || ''}">`) : ''}</div>
      <p class="small muted">${esc(tr('رقم الإقامة هو رقم الهوية في ملف الموظف، وتواريخ انتهاء الإقامة والجواز ورخصة العمل من «مستندات الموظف».'))}</p>`,
    { onOk: async f => { await db.rpc('expat_set', { p_emp: e.id, p: { sponsorship: f.sp, sponsor_name: f.sn, border_no: f.bn, iqama_job: f.ij, final_exit: f.fx || '', final_exit_on: f.fxo || '' } }); toast(tr('تم الحفظ')); route(); } });
    const sw = () => { $('#xsn', d).hidden = !['other', 'family', 'ajeer'].includes($('#xsp', d).value); }; $('#xsp', d).onchange = sw; sw(); });
  // settings: yearly renewal costs (the company's own figures) and Nitaqat counting
  $('#xps', page).onclick = () => modal(tr('تكاليف التجديد والإعدادات'), `<p class="small muted">${esc(tr('أدخل ما تدفعه منشأتك سنويا لكل موظف (حسب فواتيرك الفعلية). وعد لا يفترض أي رسوم حكومية.'))}</p>
      <div class="fg">${field('تجديد الإقامة (سنويا)', inp('iq', fees.iqama || '', 'type="number" min="0" step="0.01"'))}${field('رخصة العمل / المقابل المالي (سنويا)', inp('wp', fees.work_permit || '', 'type="number" min="0" step="0.01"'))}
      ${field('التأمين الطبي عند التجديد', inp('in', fees.insurance || '', 'type="number" min="0" step="0.01"'))}${field('أخرى', inp('ot', fees.other || '', 'type="number" min="0" step="0.01"'))}</div>
      <label class="row small" style="gap:6px;margin-top:8px"><input type="checkbox" name="no" style="width:auto" ${S.company && S.company.nit_other_sponsor ? 'checked' : ''}> ${esc(tr('احتساب العاملين على كفالة جهة أخرى أو أجير ضمن عمالة المنشأة في تقدير نطاقات'))}</label>
      <p class="small muted">${esc(tr('التصنيف الرسمي في نطاقات من منصة قوى، وهذا الخيار للتقدير الداخلي فقط.'))}</p>`,
    { onOk: async f => { await db.rpc('expat_settings', { p_company: S.cid, p_fees: { iqama: f.iq, work_permit: f.wp, insurance: f.in, other: f.ot }, p_nit_other: !!f.no }); if (S.company) S.company.nit_other_sponsor = !!f.no; toast(tr('تم الحفظ')); route(); } });
  // a sponsorship transfer with its checklist
  const xform = x => { const steps = x ? x.steps : XFER_STEPS.map(t => ({ t: tr(t), done: false }));
    const d = modal(x ? tr('متابعة نقل كفالة') : tr('متابعة نقل كفالة جديدة'), `<div class="fg">${field('الموظف', `<select name="e" ${x ? 'disabled' : ''}>${xs.map(e => opt(e.id, uT(e.full_name), x ? x.employee_id : '')).join('')}</select>`)}
      ${field('الاتجاه', `<select name="dir">${opt('in', tr('إلى كفالتنا'), x ? x.direction : 'in')}${opt('out', tr('من كفالتنا'), x ? x.direction : 'in')}</select>`)}${field('الطرف الآخر', inp('o', x ? x.other_party || '' : '', 'maxlength="150"'))}</div>
      <div id="xst" style="margin-top:8px">${steps.map((s, i) => `<label class="row small" style="gap:6px;margin:4px 0"><input type="checkbox" data-sx="${i}" style="width:auto" ${s.done ? 'checked' : ''}> <input data-st="${i}" value="${esc(s.t)}" maxlength="120" style="flex:1"></label>`).join('')}</div>
      ${field('ملاحظة', inp('n', x ? x.note || '' : '', 'maxlength="500"'))}<p class="small muted">${esc(tr('خطوات متابعة داخلية؛ عدّلها حسب إجراءات قوى ومقيم الحالية.'))}</p>
      ${x && x.status === 'open' ? `<label class="row small" style="gap:6px"><input type="checkbox" name="done" style="width:auto"> ${esc(tr('اكتمل النقل'))}</label>` : ''}`,
      { onOk: async f => { const st = $$('[data-st]', d).map((i, k) => ({ t: i.value.trim(), done: $(`[data-sx="${k}"]`, d).checked })).filter(s => s.t);
        await db.rpc('transfer_save', { p_company: S.cid, p_id: x ? x.id : null, p: { employee: x ? x.employee_id : f.e, direction: f.dir, other: f.o, steps: st, status: f.done ? 'done' : (x ? x.status : 'open'), note: f.n } }); toast(tr('تم الحفظ')); route(); } }); };
  $('#xpt', page).onclick = () => xs.length ? xform(null) : toast(tr('لا يوجد موظفون غير سعوديين'));
  bindRows($('#xptr', page), trs, x => xform(x));
};
