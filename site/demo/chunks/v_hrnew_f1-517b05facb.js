void 'v';   // not strict, as inside the page
'use strict';
/* ===== 0337 HR free fixes (f1) — the screens (loaded on first visit, build.py LAZY_VIEWS; menu and notices in hrf1.js, pure parts in hrf1pure.js)
   #/paygroups  payroll groups: several regular payrolls a month (by branch, category or pay day), each prepared and approved alone
   #/attfaces   punch photos against the employee's reference photo, judged by a person; 0362: with the sign of the phone's own comparison where the employee uses it */
const hf1No = page => { page.innerHTML = `<div class="err">${esc(tr('غير مصرح'))}</div>`; };
const hf1Head = (t, sub, right) => `<div class="head"><div><h1>${esc(tr(t))}</h1>${sub ? `<div class="muted">${esc(tr(sub))}</div>` : ''}</div><div class="row" style="gap:6px;flex-wrap:wrap">${right || ''}</div></div>`;
const hf1Kpi = (t, v) => `<div class="card kpi"><div class="muted small">${esc(tr(t))}</div><div class="v num">${esc(String(v))}</div></div>`;
const hf1Can = () => has('owner', 'admin', 'hr') || hrCan('hr_pay_prep');

/* ---------------- payroll groups ---------------- */
VIEWS['#/paygroups'] = async page => {
  if (!(hf1Can() || has('finance') || hrCan('hr_pay'))) return hf1No(page);
  const [rows, em, brs] = await Promise.all([db.rpc('pay_groups_list', { p_company: S.cid }), employeesMap(true), db.get('branches', { company_id: 'eq.' + S.cid, select: 'id,name', order: 'name' }).catch(() => [])]);
  const groups = rows.filter(r => r.id), main = rows.find(r => r.main) || { staff: 0 }, edit = hf1Can(), live = groups.filter(g => g.active);
  page.innerHTML = hf1Head('مجموعات الرواتب', 'لكل مجموعة مسيرها الشهري الخاص: يُعدّ ويُعتمد وحده، ومعه ملف حماية الأجور وملف البنك والقسائم. من لم يُضف لمجموعة يبقى في المسير الرئيسي.',
      `<a class="btn" href="#/payroll">${esc(tr('مسير الرواتب'))}</a>` + (edit ? `<button type="button" class="btn" id="pga">${esc(tr('توزيع الموظفين'))}</button><button type="button" class="btn pri" id="pgn">${esc(tr('مجموعة جديدة'))}</button>` : ''))
    + `<div class="grid">${hf1Kpi('المجموعات', live.length)}${hf1Kpi('في المسير الرئيسي', main.staff)}${hf1Kpi('في المجموعات', live.reduce((a, g) => a + (+g.staff || 0), 0))}</div>
    <div class="card" id="pgt">${tbl([{ t: 'المجموعة', h: g => `<span data-nt>${esc(g.name)}</span>` + (g.active ? '' : ` <span class="badge">${esc(tr('موقوفة'))}</span>`) },
      { t: 'يوم الصرف', h: g => g.pay_day ? `<span class="num">${g.pay_day}</span>` : '—' }, { t: 'الموظفون', r: 1, h: g => `<span class="num">${g.staff}</span>` }, { t: 'ملاحظة', h: g => esc(uN(g.note) || '') }],
      groups, { onRow: edit, empty: 'لا توجد مجموعات: كل الموظفين في مسير واحد' })}</div>
    <p class="muted small">${esc(tr('مثال: مسير للموظفين يُصرف يوم 27، ومسير للعمال يُصرف يوم 25، ومسير لفرع جدة. لا يدخل الموظف أكثر من مسير عادي واحد في الشهر. المادة 90: يُصرف أجر العامل الشهري مرة في الشهر على الأقل.'))}</p>`;
  const box = g => modal(g ? uN(g.name) : tr('مجموعة جديدة'), `<div class="fg">${field('اسم المجموعة', inp('name', g ? g.name : '', 'required maxlength="80"'))}${field('الاسم بالإنجليزية', inp('name_en', g ? g.name_en || '' : '', 'dir="ltr" maxlength="80"'))}
      ${field('يوم الصرف من الشهر', inp('pay_day', g && g.pay_day ? g.pay_day : '', 'type="number" min="1" max="31"'))}${field('ملاحظة', inp('note', g ? g.note || '' : '', 'maxlength="300"'))}
      ${g ? `<label class="row small wide" style="gap:6px"><input type="checkbox" name="active" style="width:auto"${g.active ? ' checked' : ''}> ${esc(tr('فعّالة (إيقافها يعيد موظفيها إلى المسير الرئيسي)'))}</label>` : ''}</div>`,
    { onOk: async f => { await db.rpc('pay_group_save', { p_company: S.cid, p: Object.assign({}, f, { id: g ? g.id : null, active: g ? !!f.active : true }) }); toast(tr('تم الحفظ')); route(); } });
  if ($('#pgn', page)) $('#pgn', page).onclick = () => box(null);
  if (edit) bindRows($('#pgt', page), groups, box);
  if ($('#pga', page)) $('#pga', page).onclick = () => {
    const act = Object.values(em).filter(e => !e.end_date || e.end_date >= today()).sort((a, b) => String(a.emp_no).localeCompare(String(b.emp_no), undefined, { numeric: true }));
    const gname = id => id ? ((groups.find(g => g.id === id) || {}).name || '') : tr('المسير الرئيسي');
    const d = modal(tr('توزيع الموظفين'), `<div class="fg">${field('إلى', `<select name="g"><option value="">${esc(tr('المسير الرئيسي'))}</option>${live.map(g => opt(g.id, uN(g.name))).join('')}</select>`)}
        ${field('تصفية: الفرع', `<select id="pgb"><option value="">${esc(tr('كل الفروع'))}</option>${brs.map(b => opt(b.id, uN(b.name))).join('')}</select>`)}
        ${field('تصفية: الجنسية', `<select id="pgs"><option value="">${esc(tr('الكل'))}</option>${opt('1', tr('سعودي'))}${opt('0', tr('غير سعودي'))}</select>`)}
        <div class="wide"><label class="row small" style="gap:6px"><input type="checkbox" id="pgall" style="width:auto"> ${esc(tr('تحديد الظاهرين'))}</label><div id="pgl" class="card" style="max-height:300px;overflow:auto;margin:0"></div></div></div>`,
      { ok: 'نقل', onOk: async f => { const ids = $$('[data-pe]:checked', d).map(x => x.dataset.pe); if (!ids.length) throw new Error(tr('اختر الموظفين'));
        const n = await db.rpc('pay_group_assign', { p_company: S.cid, p_group: f.g || null, p_emps: ids }); toast(tr('نُقل') + ' ' + n); delete cache.emps; route(); } });
    const draw = () => { const b = $('#pgb', d).value, sa = $('#pgs', d).value;
      $('#pgl', d).innerHTML = act.filter(e => (!b || e.branch_id === b) && (sa === '' || String(+!!e.is_saudi) === sa)).map(e => `<label class="row small" style="gap:6px"><input type="checkbox" data-pe="${esc(e.id)}" style="width:auto"> <span data-nt>${esc(e.full_name)}</span> <span class="num muted">${esc(e.emp_no)}</span> <span class="badge">${esc(gname(e.pay_group_id))}</span></label>`).join('') || `<p class="muted small">${esc(tr('لا يوجد موظفون'))}</p>`; };
    $('#pgb', d).onchange = draw; $('#pgs', d).onchange = draw; $('#pgall', d).onchange = ev => $$('[data-pe]', d).forEach(x => x.checked = ev.target.checked); draw();
  };
};

/* ---------------- punch photos against the reference photo ---------------- */
const HF1_A = { match: ['مطابق', 'ok'], different: ['مختلف', 'bad'], unclear: ['غير واضح', 'wait'], unchecked: ['لم تُفحص', ''] };
const HF1_W = { missing: 'لم تصل نتيجة من الجوال', offline: 'سُجّلت دون اتصال', no_photo: 'لم تُلتقط صورة', model: 'لم تعمل أداة القراءة على الجوال', slow: 'الجوال بطيء', no_face: 'لم يظهر وجه', many_faces: 'أكثر من وجه' };
const HF1_V = { match: ['مطابق', 'ok'], mismatch: ['ليس الشخص نفسه', 'bad'], unclear: ['غير واضح', 'wait'] };
VIEWS['#/attfaces'] = async (page, arg, q) => {
  const to = (q && q.get('t')) || today(), from = (q && q.get('f')) || new Date(Date.now() - 7 * 864e5).toISOString().slice(0, 10), open = !(q && q.get('all'));
  const d = await db.rpc('att_face_queue', { p_company: S.cid, p_from: from, p_to: to, p_open: open }).catch(e => { if (e.status === 403) return null; throw e; });   // 0362: a named reviewer may be outside HR
  if (!d) return hf1No(page);
  d.pending = d.pending || []; d.unchecked = d.unchecked || 0;
  const smart = d.on || d.rows.some(r => r.auto);
  page.innerHTML = hf1Head('مراجعة صور البصمة', 'صورة البصمة بجانب الصورة المرجعية للموظف، ويحكم الموظف المختص: مطابق أو ليس الشخص نفسه.',
      `<form id="aff" class="row" style="gap:6px;flex-wrap:wrap"><input type="date" name="f" value="${esc(from)}" aria-label="${esc(tr('من'))}"><input type="date" name="t" value="${esc(to)}" aria-label="${esc(tr('إلى'))}">
        <label class="row small" style="gap:4px"><input type="checkbox" name="all" style="width:auto"${open ? '' : ' checked'}> ${esc(tr('مع المراجَعة'))}</label><button class="btn">${esc(tr('عرض'))}</button></form>`)
    + `<div class="grid">${hf1Kpi('بانتظار المراجعة', open ? d.rows.length : d.rows.filter(r => !r.verdict && (['different', 'unclear'].includes(r.auto) || (r.photo && r.auto !== 'match'))).length)}${hf1Kpi('ليس الشخص نفسه في الفترة', d.mismatch)}${hf1Kpi('موظفون بالصورة بلا صورة مرجعية', d.no_ref)}${smart ? hf1Kpi('بصمات لم تُفحص', d.unchecked) : ''}</div>
    ${d.pending.length ? `<div class="card" id="afp"><h2>${esc(tr('صور تسجيل وجه بانتظار التأكيد'))}</h2><p class="muted small">${esc(tr('قارن الصورة بالشخص نفسه ثم أكّدها. لا تعمل المطابقة قبل ذلك.'))}</p>${tbl([{ t: 'الموظف', h: r => `<span data-nt>${esc(r.name)}</span> <span class="num muted small">${esc(r.emp_no)}</span>` }, { t: 'أُرسلت', h: r => `<span class="num">${esc(saT(r.at).slice(0, 10))}</span>` }], d.pending, { onRow: true })}</div>` : ''}
    <div class="card" id="aft">${tbl([{ t: 'الموظف', h: r => `<span data-nt>${esc(r.name)}</span> <span class="num muted small">${esc(r.emp_no)}</span>` }, { t: 'اليوم', h: r => fdate(r.day) },
      { t: 'البصمة', h: r => esc(tr(r.side === 'in' ? 'حضور' : 'انصراف')) + (r.at ? ` <span class="num muted small">${esc(new Date(r.at).toLocaleTimeString('en-GB', { timeZone: 'Asia/Riyadh', hour: '2-digit', minute: '2-digit' }))}</span>` : '') },
      ...(smart ? [{ t: 'نتيجة الجوال', h: r => r.auto ? `<span class="badge ${HF1_A[r.auto][1]}">${esc(tr(HF1_A[r.auto][0]))}</span>${r.why ? ` <span class="muted small">${esc(tr(HF1_W[r.why]))}</span>` : ''}` : '—' }] : []),
      { t: 'صورة مرجعية', h: r => r.ref ? '✓' : `<span class="muted">${esc(tr('لا يوجد'))}</span>` },
      { t: 'الحكم', h: r => r.verdict ? `<span class="badge ${HF1_V[r.verdict][1]}">${esc(tr(HF1_V[r.verdict][0]))}</span>` + (r.by ? ` <span class="muted small">${esc(r.by)}</span>` : '') : '—' }], d.rows, { onRow: true, empty: 'لا توجد بصمات بصورة تنتظر المراجعة في هذه الفترة' })}</div>
    <p class="muted small">${esc(tr('تظهر هنا بصمات من فُعّلت لهم «صورة مع البصمة». الصورة المرجعية تُختار من إحدى بصمات الموظف بعد التأكد منه. الصور بيانات شخصية: لا تخرج من وعد، ولا يراها إلا من حددته المنشأة.'))}</p>
    ${smart ? `<p class="note small">${esc(tr('نتيجة الجوال قرينة وليست دليلا: قد تخطئ، وقد يتلاعب بها من يملك الجهاز. لا يُبنى عليها وحدها جزاء ولا خصم. البصمات التي وجدها الجوال مطابقة لا تنتظر هنا، وتظهر مع «مع المراجَعة».'))}</p>` : ''}`;
  if ($('#afp', page)) bindRows($('#afp', page), d.pending, async r => { let ph; try { ph = await db.rpc('face_enrol_photo', { p_emp: r.emp }); } catch (e) { return toast(e.message); }
    const m = modal(uN(r.name), `<\u0069mg src="${esc(ph)}" alt="${esc(tr('صورة التسجيل'))}" style="display:block;margin:0 auto 10px;width:100%;max-width:260px;border-radius:10px;border:1px solid var(--line)"><label class="row small" style="gap:8px;flex-wrap:nowrap"><input type="checkbox" name="ok" style="width:auto"> <span>${esc(tr('أعرف هذا الموظف، والصورة له'))}</span></label><button type="button" class="btn sm danger" id="afn" style="margin-top:10px">${esc(tr('ليست له أو غير واضحة، احذفها'))}</button>`,
      { ok: 'تأكيد', onOk: async f => { if (!f.ok) throw new Error(tr('أكّد أن الصورة لهذا الموظف')); await db.rpc('face_confirm', { p_emp: r.emp, p_ok: true }); toast(tr('تم التأكيد')); route(); } });
    $('#afn', m).onclick = ev => busy(ev.target, async () => { try { await db.rpc('face_confirm', { p_emp: r.emp, p_ok: false }); toast(tr('حُذفت')); m.close(); route(); } catch (e) { toast(e.message); } }); });
  $('#aff', page).onsubmit = ev => { ev.preventDefault(); const f = formData(ev.target); location.hash = '#/attfaces?f=' + f.f + '&t=' + f.t + (f.all ? '&all=1' : ''); };
  bindRows($('#aft', page), d.rows, async r => {
    let a; try { a = await db.rpc('att_photos', { p_att: r.att }); } catch (e) { return toast(e.message); }   // 0362: written in the access log
    const ref = a.ref ? { photo: a.ref, set_name: a.ref_by, set_at: a.ref_at } : null, ph = r.side === 'in' ? a.in : a.out, fig = (src, t) => `<figure style="margin:0;text-align:center;flex:1">${src ? `<\u0069mg src="${esc(src)}" alt="${esc(tr(t))}" style="width:100%;max-width:220px;border-radius:10px;border:1px solid var(--line)">` : `<div class="muted" style="padding:40px 0">${esc(tr('لا يوجد'))}</div>`}<figcaption class="small muted">${esc(tr(t))}</figcaption></figure>`;
    const m = modal(uN(r.name) + ' · ' + fdate(r.day), `<div class="row" style="gap:12px;align-items:flex-start">${fig(ref && ref.photo, 'الصورة المرجعية')}${fig(ph, 'صورة البصمة')}</div>
      ${r.auto ? `<p class="small">${esc(tr('نتيجة الجوال'))}: <span class="badge ${HF1_A[r.auto][1]}">${esc(tr(HF1_A[r.auto][0]))}</span> ${r.why ? esc(tr(HF1_W[r.why])) : ''}</p>` : ''}${ph ? '' : `<p class="muted small">${esc(tr('لا تُرسل صورة هذه البصمة إلى وعد، فاسأل الموظف أو من حضر معه.'))}</p>`}
      ${ref ? `<p class="muted small">${esc(tr('الصورة المرجعية من'))} ${esc(ref.set_name || '')} · <span class="num">${esc(saT(ref.set_at).slice(0, 10))}</span></p>` : ''}
      <div class="fg">${field('الحكم', `<select name="v">${Object.entries(HF1_V).map(([k, v]) => opt(k, tr(v[0]), r.verdict || (r.auto === 'different' ? 'unclear' : 'match'))).join('')}</select>`)}${field('ملاحظة (لازمة إن لم يكن الشخص نفسه)', inp('n', r.note || '', 'maxlength="300"'))}</div>
      <div class="row" style="gap:8px">${ph ? `<button type="button" class="btn sm" id="afr">${esc(tr('اعتماد هذه الصورة مرجعية'))}</button>` : ''}${ref ? `<button type="button" class="btn sm" id="afx">${esc(tr('حذف الصورة المرجعية'))}</button>` : ''}</div>`,
      { ok: 'حفظ', onOk: async f => { await db.rpc('att_face_mark', { p_att: r.att, p_side: r.side, p_verdict: f.v, p_note: f.n || null }); toast(tr('تم الحفظ')); route(); } });
    if ($('#afr', m)) $('#afr', m).onclick = ev => busy(ev.target, async () => { try { await db.rpc('att_face_ref_set', { p_company: S.cid, p_emp: r.emp, p_photo: null, p_att: r.att, p_side: r.side }); toast(tr('صارت الصورة المرجعية')); m.close(); route(); } catch (e) { toast(e.message); } });
    if ($('#afx', m)) $('#afx', m).onclick = ev => busy(ev.target, async () => { try { await db.rpc('att_face_ref_set', { p_company: S.cid, p_emp: r.emp, p_photo: null }); toast(tr('حُذفت')); m.close(); route(); } catch (e) { toast(e.message); } });
  });
};
