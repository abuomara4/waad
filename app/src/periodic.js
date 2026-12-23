/* ===== periodic management reports (0170): which reports the owner receives, and any period on request ===== */
const RPT_K = [['day', 'التقرير اليومي', 'يصل كل ليلة عند منتصف الليل عن اليوم المنتهي بمبيعاته وتحصيله وحضوره والاعتمادات المنتظرة وأهم التنبيهات'],
  ['week', 'التقرير الأسبوعي', 'يصل عند منتصف الليل مع بداية يوم الأحد عن الأسبوع المنتهي من الأحد إلى السبت'], ['month', 'التقرير الشهري', 'يصل عند منتصف الليل أول يوم في الشهر عن الشهر السابق'],
  ['quarter', 'التقرير الربعي', 'يصل عند منتصف الليل أول يوم بعد نهاية كل ربع من السنة المالية'],
  ['half', 'التقرير النصف سنوي', 'يصل عند منتصف الليل أول يوم بعد نهاية كل نصف من السنة المالية'], ['year', 'التقرير السنوي', 'يصل عند منتصف الليل أول يوم بعد نهاية السنة المالية']];   // the times of 0296 report_periods; quarters, halves and years on the fiscal year (0304)
const eom = (y, mo) => new Date(Date.UTC(y, mo, 0)).toISOString().slice(0, 10);   // the last day of month mo (1–12), with no time-zone shift
function reportsBox(box, co) {
  const on = Object.assign({ day: false, week: true, month: true, quarter: true, half: true, year: true }, (co && co.reports) || {}), owner = has('owner', 'admin');
  box.innerHTML = `<div style="border:1px solid var(--line);border-radius:12px;padding:12px 14px"><b>${esc(tr('تقارير الإدارة بالإيميل'))}</b>
    <div class="small muted" style="margin:2px 0 8px">${esc(tr('تصل لبريد المالك في ملفين PDF (عربي وإنجليزي) بلوحات تحليل لكل قسم ومقارنة بالفترة السابقة وبنفس الفترة من العام الماضي.'))}</div>
    <div class="small muted" style="margin:0 0 6px">${esc(tr('كل الأوقات بتوقيت الرياض'))}</div>
    ${RPT_K.map(([k, t, h]) => `<label class="row small" style="gap:6px;margin:3px 0"><input type="checkbox" data-rk="${k}" style="width:auto" ${on[k] ? 'checked' : ''} ${owner ? '' : 'disabled'}> <b>${esc(tr(t))}</b> <span class="muted">— ${esc(tr(h))}</span></label>`).join('')}
    ${owner ? `<div class="row" style="gap:8px;margin-top:8px;flex-wrap:wrap"><button type="button" class="btn sm" id="rptreq">${esc(tr('طلب تقرير لفترة الآن'))}</button>
      <a class="btn sm ghost" href="#/report">${esc(tr('افتح التقرير التفاعلي'))}</a><a class="btn sm ghost" href="#/rptsent">${esc(tr('التقارير المرسلة ومستلمون من خارج النظام'))}</a></div>
      <div id="rcpbox" style="margin-top:12px;border-top:1px dashed var(--line);padding-top:10px"></div>` : ''}</div>`;
  if (!owner) return;
  recipientsBox($('#rcpbox', box));
  $$('[data-rk]', box).forEach(c => c.onchange = async () => { const v = {}; $$('[data-rk]', box).forEach(x => v[x.dataset.rk] = x.checked);
    try { await db.rpc('reports_set', { p_company: S.cid, p: v }); toast(tr('تم الحفظ')); } catch (e) { c.checked = !c.checked; toast(e.message); } });
  $('#rptreq', box).onclick = () => {
    const y = +today().slice(0, 4), m = +today().slice(5, 7), q = Math.floor((m - 1) / 3) + 1;
    const d = modal(tr('طلب تقرير لفترة'), `<div class="fg">${field('نوع التقرير', `<select id="rqk">${[['week', 'أسبوعي'], ['month', 'شهري'], ['quarter', 'ربعي'], ['half', 'نصف سنوي'], ['year', 'سنوي'], ['custom', 'فترة محددة']].map(([k, t]) => opt(k, tr(t), 'month')).join('')}</select>`)}
      <div data-rq="week">${field('الأسبوع الذي يبدأ في (الأحد)', `<input type="date" id="rqw" value="${addDays(today(), -new Date(today()).getDay() - 7)}" max="${today()}">`)}</div>
      <div data-rq="month">${field('الشهر', `<input type="month" id="rqm" value="${m === 1 ? (y - 1) + '-12' : y + '-' + String(m - 1).padStart(2, '0')}" max="${today().slice(0, 7)}">`)}</div>
      <div data-rq="quarter">${field('الربع', `<select id="rqq">${[1, 2, 3, 4].map(n => opt(n, 'Q' + n, q === 1 ? 4 : q - 1)).join('')}</select>`)}</div>
      <div data-rq="half">${field('النصف', `<select id="rqh">${opt(1, tr('النصف الأول'), m > 6 ? 1 : 2)}${opt(2, tr('النصف الثاني'), m > 6 ? 1 : 2)}</select>`)}</div>
      <div data-rq="quarter half year">${field('السنة المالية المنتهية في سنة', `<input type="number" id="rqy" min="2020" max="${y + 1}" value="${q === 1 || m <= 6 ? y - 1 : y}">`)}</div>
      <div data-rq="custom">${field('من', `<input type="date" id="rqf" value="${y}-01-01" max="${today()}">`)}${field('إلى', `<input type="date" id="rqt" value="${today()}" max="${today()}">`)}</div></div>
      <p class="small muted">${esc(tr('يصل التقرير لبريدك خلال 10 دقائق تقريبا. حتى 5 تقارير في اليوم.'))}</p>`, { ok: 'إرسال الطلب', onOk: async () => {
        const k = $('#rqk', d).value, yy = +$('#rqy', d).value; let a, b;
        if (k === 'week') { a = $('#rqw', d).value; b = addDays(a, 6); }
        else if (k === 'month') { a = $('#rqm', d).value + '-01'; b = eom(+a.slice(0, 4), +a.slice(5, 7)); }
        // 0304: on the fiscal year that ends in the chosen year (quarter 1 = its first three months)
        else if (['quarter', 'half', 'year'].includes(k)) { const fe = n0(S.company.fy_end_month) || 12, [fs] = RPX.fyBounds(`${yy}-${String(fe).padStart(2, '0')}-01`, fe), mo = k === 'quarter' ? (+$('#rqq', d).value - 1) * 3 : k === 'half' ? (+$('#rqh', d).value - 1) * 6 : 0;
          const inside = new Date(Date.UTC(+fs.slice(0, 4), +fs.slice(5, 7) - 1 + mo, 15)).toISOString().slice(0, 10); [a, b] = RPX.period(k, inside, fe); }
        else { a = $('#rqf', d).value; b = $('#rqt', d).value; }
        await db.rpc('report_request', { p_company: S.cid, p_kind: k, p_from: a, p_to: b }); toast(tr('يصل التقرير لبريدك خلال 10 دقائق تقريبا')); } });
    const sw = () => { const k = $('#rqk', d).value; $$('[data-rq]', d).forEach(x => x.hidden = !x.dataset.rq.split(' ').includes(k)); }; $('#rqk', d).onchange = sw; sw(); };
}

/* ===== report distribution (0171): the owner sends each manager his own reports and department sections ===== */
const RPT_SEC = [['exec', 'لوحة الإدارة التنفيذية'], ['hr', 'الموارد البشرية'], ['fin', 'المالية'], ['sales', 'المبيعات'], ['purch', 'المشتريات'], ['stock', 'المخزون'], ['proj', 'المشاريع'], ['forecast', 'التنبيهات التنبؤية']];
const RPT_KS = [['day', 'يومي'], ['week', 'أسبوعي'], ['month', 'شهري'], ['quarter', 'ربعي'], ['half', 'نصف سنوي'], ['year', 'سنوي']];
const rptSecFor = role => ({ hr: ['hr'], finance: ['fin', 'sales', 'purch', 'stock'], accountant: ['fin'], storekeeper: ['stock', 'purch'], admin: ['exec'] })[role] || [];
async function recipientsBox(box) {
  if (!box) return;
  let list = [];
  try { list = await db.rpc('report_recipients_list', { p_company: S.cid }); } catch (e) { box.innerHTML = `<div class="err">${esc(e.message)}</div>`; return; }
  const [deps, brs] = await Promise.all([db.get('departments', { company_id: 'eq.' + S.cid, order: 'name', select: 'id,name,name_en' }).catch(() => []), db.get('branches', { company_id: 'eq.' + S.cid, order: 'code', select: 'id,code,name,name_en' }).catch(() => [])]);
  const dnm = id => { const x = deps.find(z => z.id === id) || brs.find(z => z.id === id); return x ? ((LANG === 'en' && x.name_en) || x.name) : ''; };
  const on = list.filter(r => r.active), lab = (arr, src) => (arr || []).map(k => tr((src.find(x => x[0] === k) || [k, k])[1])).join(xT('، ', ', '));
  box.innerHTML = `<b>${esc(tr('إرسال التقارير للمديرين'))}</b>
    <div class="small muted" style="margin:2px 0 8px">${esc(tr('اختر لكل مدير التقارير التي تصله والأقسام التي تظهر فيها. يصله ملف PDF بأقسامه فقط على بريده.'))}</div>
    ${on.length ? `<div class="tablewrap"><table><thead><tr><th>${esc(tr('المستلم'))}</th><th>${esc(tr('التقارير'))}</th><th>${esc(tr('الأقسام'))}</th><th></th></tr></thead><tbody>${on.map(r => `<tr>
      <td><b>${esc(r.name)}</b><div class="small muted">${esc(tr(ROLES[r.role] || r.role))}${r.email ? '' : ' · <span style="color:var(--bad)">' + esc(tr('لا يوجد بريد')) + '</span>'}</div></td>
      <td class="small">${esc(lab(r.kinds, RPT_KS))}</td><td class="small">${esc(lab(r.sections, RPT_SEC))}${r.dept_id || r.branch_id ? `<div class="muted">${esc([r.dept_id && tr('القسم') + ': ' + dnm(r.dept_id), r.branch_id && tr('الفرع') + ': ' + dnm(r.branch_id)].filter(Boolean).join(' · '))}</div>` : ''}</td>
      <td><button type="button" class="btn sm" data-rcp="${r.user_id}">${esc(tr('تعديل'))}</button></td></tr>`).join('')}</tbody></table></div>`
      : `<p class="small muted">${esc(tr('لا يوجد مستلمون بعد: التقارير تصل للمالك فقط.'))}</p>`}
    <button type="button" class="btn sm" id="rcpadd" ${list.some(r => !r.active) ? '' : 'disabled'}>${esc(tr('+ إضافة مستلم'))}</button>`;
  const edit = r => {
    const d = modal(tr('تقارير') + ' · ' + r.name, `${r.email ? '' : `<div class="err">${esc(tr('لا يوجد بريد لهذا المستخدم: أضف بريده في ملف الموظف ليصله التقرير.'))}</div>`}
      <div class="small muted">${esc(tr(ROLES[r.role] || r.role))}${r.email ? ' · ' + esc(r.email) : ''}</div>
      <h4 style="margin:12px 0 6px">${esc(tr('التقارير التي تصله'))}</h4><div class="row" style="flex-wrap:wrap;gap:6px 14px">${RPT_KS.map(([k, t]) => `<label class="row small" style="gap:5px"><input type="checkbox" data-rk2="${k}" style="width:auto" ${r.kinds.includes(k) ? 'checked' : ''}> ${esc(tr(t))}</label>`).join('')}</div>
      <h4 style="margin:12px 0 6px">${esc(tr('الأقسام التي تظهر في تقريره'))}</h4><div class="row" style="flex-wrap:wrap;gap:6px 14px">${RPT_SEC.map(([k, t]) => `<label class="row small" style="gap:5px"><input type="checkbox" data-rs2="${k}" style="width:auto" ${r.sections.includes(k) ? 'checked' : ''}> ${esc(tr(t))}</label>`).join('')}</div>
      <p class="small muted" style="margin-top:10px">${esc(tr('«لوحة الإدارة التنفيذية» تعني التقرير كاملا بكل الأقسام. اختر ما يخص عمله فقط: الأرقام التي تصله تخرج من النظام إلى بريده.'))}</p>
      <div class="fg">${deps.length ? field('قسمه (أرقام الموظفين والحضور لقسمه فقط)', `<select id="rcpd"><option value="">${esc(tr('كل الأقسام'))}</option>${deps.map(x => opt(x.id, (LANG === 'en' && x.name_en) || x.name, r.dept_id || (r.active ? '' : r.heads || ''))).join('')}</select>`) : ''}
        ${brs.length ? field('فرعه', `<select id="rcpb">${(r.branches || []).length ? '' : `<option value="">${esc(tr('كل الفروع'))}</option>`}${brs.filter(x => !(r.branches || []).length || r.branches.includes(x.id)).map(x => opt(x.id, x.code + ' · ' + ((LANG === 'en' && x.name_en) || x.name), r.branch_id || '')).join('')}</select>`) : ''}</div>
      ${(r.branches || []).length ? `<p class="small muted">${esc(tr('هذا المستخدم مقيد بفروعه: يصله تقرير فرعه فقط.'))}</p>` : ''}
      ${r.active ? `<label class="row small" style="gap:6px;margin-top:8px"><input type="checkbox" id="rcpoff" style="width:auto"> ${esc(tr('إيقاف إرسال التقارير له'))}</label>` : ''}`, { ok: 'حفظ', onOk: async () => {
        const ks = $$('[data-rk2]', d).filter(x => x.checked).map(x => x.dataset.rk2), ss = $$('[data-rs2]', d).filter(x => x.checked).map(x => x.dataset.rs2), off = !!($('#rcpoff', d) && $('#rcpoff', d).checked);
        await db.rpc('report_recipient_save', { p_company: S.cid, p_user: r.user_id, p_sections: ss, p_kinds: ks, p_active: !off, p_dept: ($('#rcpd', d) || {}).value || null, p_branch: ($('#rcpb', d) || {}).value || null });
        toast(tr('تم الحفظ')); recipientsBox(box); } });
  };
  $$('[data-rcp]', box).forEach(b => b.onclick = () => edit(on.find(r => r.user_id === b.dataset.rcp)));
  $('#rcpadd', box).onclick = () => {
    const rest = list.filter(r => !r.active).sort((a, b) => (a.role === 'employee') - (b.role === 'employee') || String(a.name).localeCompare(String(b.name)));
    const d = modal(tr('إضافة مستلم للتقارير'), field('المستخدم', `<select id="rcpu">${rest.map(r => `<option value="${r.user_id}">${esc(r.name)} · ${esc(tr(ROLES[r.role] || r.role))}</option>`).join('')}</select>`), { ok: 'التالي', onOk: () => {
      const r = rest.find(x => x.user_id === $('#rcpu', d).value); if (!r) return;
      setTimeout(() => edit(Object.assign({}, r, { kinds: r.kinds.length ? r.kinds : ['week', 'month'], sections: r.sections.length ? r.sections : rptSecFor(r.role) })), 0); } });
  };
}
