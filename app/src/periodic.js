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
      <div style="margin-top:12px;border-top:1px dashed var(--line);padding-top:10px"><b>${esc(tr('من تصله التقارير'))}</b><div class="small muted" style="margin:2px 0 8px">${esc(tr('أرسل لكل مدير تقرير إدارته، أو لأي شخص ما تختاره من الإدارات، ولكل إدارة موعدها.'))}</div><a class="btn sm pri" id="rcplink" href="#/reportto">${esc(tr('تحديد من تصله التقارير'))}</a></div>` : ''}</div>`;
  if (!owner) return;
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

/* ===== report distribution (0171): one row for each department and who gets its report. The people, with a period for each department, are
   above it on #/reportto (0386, comms96.js) ===== */
const RPT_SEC = [['exec', 'لوحة الإدارة التنفيذية'], ['hr', 'الموارد البشرية'], ['recruit', 'التوظيف'], ['train', 'التدريب'], ['fin', 'المالية'], ['sales', 'المبيعات'], ['purch', 'المشتريات'], ['stock', 'المخزون'], ['mfg', 'التصنيع والجودة'], ['proj', 'المشاريع'], ['cs', 'خدمة العملاء'], ['it', 'تقنية المعلومات'], ['legal', 'الشؤون القانونية'], ['grc', 'الحوكمة والمخاطر'], ['adm', 'الشؤون الإدارية'], ['forecast', 'التنبيهات التنبؤية']];
const RPT_OUT = ['exec', 'hr', 'fin', 'sales', 'purch', 'stock', 'proj', 'forecast'];   // what someone outside the company may get (0345: never the internal departments)
const RPT_MOD = { hr: 'hr', recruit: 'hr', train: 'hr', fin: 'finance', sales: 'sales', cs: 'sales', purch: 'purch', stock: 'stock', mfg: 'stock', proj: 'proj' };
const RPT_KS = [['day', 'يومي'], ['week', 'أسبوعي'], ['month', 'شهري'], ['quarter', 'ربعي'], ['half', 'نصف سنوي'], ['year', 'سنوي']];
async function recipientsBox(box) {
  if (!box) return;
  let list = [];
  let sug = [], own = [];
  try { [list, sug, own] = await Promise.all([db.rpc('report_recipients_list', { p_company: S.cid }), db.rpc('report_managers_suggest', { p_company: S.cid }).catch(() => []), db.rpc('report_own_depts', { p_company: S.cid }).catch(() => [])]); } catch (e) { box.innerHTML = `<div class="err">${esc(e.message)}</div>`; return; }
  const on = list.filter(r => r.active);
  // 0346: the departments the company added (security, marketing …) stand beside the built-in ones; their head is the suggestion
  own = own || []; const SEC = [...RPT_SEC, ...own.map(o => [o.k, (LANG === 'en' && o.name_en) || uN(o.name)])]; sug = [...(sug || []), ...own.filter(o => o.head).map(o => ({ section: o.k, user_id: o.head }))];
  // 0345: one row for each department: who gets its report, and the manager Waad suggests
  // purchasing and inventory stand under finance: its report carries them, and each may still have its own manager (owner 2026-12-24)
  // 0348: recruitment and training stand under HR in the same way
  const UND = { purch: 'fin', stock: 'fin', recruit: 'hr', train: 'hr' }, under = k => !!UND[k], ORD = ['hr', 'recruit', 'train', 'fin', 'purch', 'stock'], ordOf = k => (ORD.indexOf(k) + 1) || 9;
  const dps = [...SEC].sort((a, b) => ordOf(a[0]) - ordOf(b[0])).filter(([k]) => k !== 'exec' && k !== 'forecast' && (!RPT_MOD[k] || modOn(RPT_MOD[k]))), whoGets = k => on.filter(r => (r.sections || []).includes(k)), whoSug = k => { const g = sug.find(x => x.section === k); return g && list.find(r => r.user_id === g.user_id); };
  const free = dps.filter(([k]) => !whoGets(k).length && whoSug(k));
  box.innerHTML = `<b>${esc(tr('تقرير كل إدارة لمديرها'))}</b>
    <div class="small muted" style="margin:2px 0 8px">${esc(tr('حدد من يصله تقرير كل إدارة: تقرير المالية للمدير المالي، والموارد البشرية لمديرها، وهكذا. يصل كل مدير تقرير إدارته فقط بأرقامها وما يحتاج متابعته فيها. ومن يدير أكثر من إدارة يصله تقرير مستقل لكل واحدة.'))}</div>
    <input type="search" id="rdsq" placeholder="${esc(tr('ابحث باسم الإدارة'))}" aria-label="${esc(tr('ابحث باسم الإدارة'))}" autocomplete="off" style="margin-bottom:8px">
    <div class="tablewrap"><table id="rdept"><thead><tr><th>${esc(tr('الإدارة'))}</th><th>${esc(tr('يصل تقريرها إلى'))}</th><th></th></tr></thead><tbody>${dps.map(([k, t]) => { const g = whoGets(k), s = whoSug(k); return `<tr><td${under(k) ? ' style="padding-inline-start:28px"' : ''}>${under(k) ? '↳ ' : ''}<b>${esc(tr(t))}</b></td>
      <td class="small">${g.length ? g.map(r => `<span data-nt>${esc(r.name)}</span>${r.email ? '' : ' <span class="bad">(' + esc(tr('لا يوجد بريد')) + ')</span>'}`).join(xT('، ', ', ')) : under(k) && whoGets(UND[k]).length ? `<span class="muted">${esc(tr(UND[k] === 'fin' ? 'ضمن تقرير المالية' : 'ضمن تقرير الموارد البشرية'))}</span>` : s ? `<span class="muted">${esc(tr('المقترح'))}: <span data-nt>${esc(s.name)}</span></span>` : `<span class="muted">${esc(tr('لم يُحدد'))}</span>`}</td>
      <td><button type="button" class="btn sm" data-rdep="${k}">${esc(tr(g.length ? 'تعديل' : 'تعيين المستلم'))}</button></td></tr>`; }).join('')}</tbody></table></div>
    ${free.length ? `<button type="button" class="btn sm pri" id="rdsug" style="margin-top:8px">${esc(tr('تعيين المقترحين'))} (${free.length})</button>` : ''}`;
  const kbox = ks => `<h4 style="margin:12px 0 6px">${esc(tr('التقارير التي تصله'))}</h4><div class="row" style="flex-wrap:wrap;gap:6px 14px">${RPT_KS.map(([k, t]) => `<label class="row small" style="gap:5px"><input type="checkbox" data-rdk="${k}" style="width:auto" ${ks.includes(k) ? 'checked' : ''}> ${esc(tr(t))}</label>`).join('')}</div>
      <p class="small muted">${esc(tr('من يصله تقرير آخر من قبل يبقى على مواعيده، وتعدّلها من القائمة التي فوق.'))}</p>`, RDK = ['day', 'week', 'month'], kval = d => $$('[data-rdk]', d).filter(x => x.checked).map(x => x.dataset.rdk);
  $('#rdsq', box).oninput = e => $$('#rdept tbody tr', box).forEach(x => { x.hidden = !arHit(x.textContent, e.target.value); });
  $$('[data-rdep]', box).forEach(b => b.onclick = () => {
    const k = b.dataset.rdep, cur = whoGets(k).map(r => r.user_id), s = whoSug(k), pick = new Set(cur.length ? cur : s ? [s.user_id] : []);
    const ord = [...list].sort((x, y) => pick.has(y.user_id) - pick.has(x.user_id) || (x.role === 'employee') - (y.role === 'employee') || String(x.name).localeCompare(String(y.name)));
    const d = modal(tr('تقرير') + ' ' + tr(SEC.find(x => x[0] === k)[1]), `<input type="search" id="rdq" placeholder="${esc(tr('ابحث بالاسم'))}" aria-label="${esc(tr('ابحث بالاسم'))}"><div id="rdl" style="max-height:260px;overflow:auto;margin-top:8px"></div>
      ${k === 'legal' || k === 'grc' || k === 'it' ? `<p class="small muted">${esc(tr('أعداد فقط: لا تظهر القضايا السرية ولا البلاغات.'))}</p>` : ''}<div id="rdw"></div>${kbox(RDK)}`, { onOk: async () => {
        await warn(); c96Agree(d);
        await db.rpc('report_section_assign', { p_company: S.cid, p_section: k, p_users: [...pick], p_kinds: kval(d) }); toast(tr('تم الحفظ')); recipientsBox(box); if (box.onsaved) box.onsaved(); } });
    // 0386: whoever is newly chosen and does not see this department by his work: the same warning as in the choice of one person
    const warn = async () => { const out = []; for (const u of pick) if (!cur.includes(u) && await c96Outside(u, k)) out.push(u); const w = $('#rdw', d), was = w.dataset.o === out.join() && ($('#rtok', d) || {}).checked; w.dataset.o = out.join();
      w.innerHTML = out.length ? c96Warn([tr(SEC.find(x => x[0] === k)[1])], out.map(u => (list.find(r => r.user_id === u) || {}).name || '—'), was) : ''; };
    const draw = () => { const q = $('#rdq', d).value, hit = ord.filter(r => arHit(r.name, q));
      $('#rdl', d).innerHTML = hit.slice(0, 60).map(r => `<label class="row small" style="gap:8px;padding:5px 0"><input type="checkbox" data-rdu="${r.user_id}" style="width:auto" ${pick.has(r.user_id) ? 'checked' : ''}> <span><b data-nt>${esc(r.name)}</b> <span class="muted">${esc(tr(ROLES[r.role] || r.role))}${r.email ? '' : ' · <span class="bad">' + esc(tr('لا يوجد بريد')) + '</span>'}</span></span></label>`).join('')
        || `<p class="small muted">${esc(tr('لا توجد نتائج'))}</p>`; $$('[data-rdu]', d).forEach(c => c.onchange = () => { if (c.checked) pick.add(c.dataset.rdu); else pick.delete(c.dataset.rdu); warn().catch(e => toast(e.message)); }); };
    $('#rdq', d).oninput = draw; draw(); warn().catch(e => toast(e.message)); });
  if ($('#rdsug', box)) $('#rdsug', box).onclick = async () => {
    const far = []; try { for (const [k] of free) if (await c96Outside(whoSug(k).user_id, k)) far.push(k); } catch (e) { toast(e.message); return; }
    const d = modal(tr('تعيين المقترحين'), `<p class="small muted" style="margin-top:0">${esc(tr('اقترحهم وعد من رؤساء الأقسام والأدوار وفرق العمل. راجعهم قبل الحفظ.'))}</p>${free.map(([k, t]) => { const s = whoSug(k); return `<label class="row small" style="gap:8px;padding:5px 0"><input type="checkbox" data-rds="${k}" style="width:auto" checked> <span><b>${esc(tr(t))}</b> ← <span data-nt>${esc(s.name)}</span>${s.email ? '' : ' <span class="bad">(' + esc(tr('لا يوجد بريد')) + ')</span>'}</span></label>`; }).join('')}<div id="rdw"></div>${kbox(RDK)}`, { onOk: async () => {
      farBox(); c96Agree(d); const ks = kval(d); for (const c of $$('[data-rds]', d).filter(x => x.checked)) await db.rpc('report_section_assign', { p_company: S.cid, p_section: c.dataset.rds, p_users: [whoSug(c.dataset.rds).user_id], p_kinds: ks });
      toast(tr('تم الحفظ')); recipientsBox(box); if (box.onsaved) box.onsaved(); } });
    const farBox = () => { const f = $$('[data-rds]', d).filter(x => x.checked && far.includes(x.dataset.rds)).map(x => x.dataset.rds), w = $('#rdw', d), was = w.dataset.o === f.join() && ($('#rtok', d) || {}).checked; w.dataset.o = f.join();
      w.innerHTML = c96Warn(f.map(k => tr(SEC.find(x => x[0] === k)[1])), f.length ? [...new Set(f.map(k => whoSug(k).name))] : null, was); };
    $$('[data-rds]', d).forEach(x => x.onchange = farBox); farBox(); };
}
