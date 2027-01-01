void 's';
const RATING = { 1: 'غير مرضٍ', 2: 'يحتاج إلى تحسين', 3: 'يلبي التوقعات', 4: 'يفوق التوقعات', 5: 'متميز' };
const RV_STATUS = { draft: ['لم يُرسل', 'wait'], submitted: ['بانتظار اعتماد الموارد البشرية', 'info'], approved: ['معتمد', 'ok'] };
const rvBadge = s => `<span class="badge ${RV_STATUS[s][1]}">${esc(RV_STATUS[s][0])}</span>`;
const ratingTxt = o => o == null ? '—' : `<span class="num">${(+o).toFixed(2)}</span> ${esc(RATING[Math.min(5, Math.max(1, Math.round(+o)))])}`;
VIEWS['#/reviews'] = async (page, arg) => {
if (arg) return reviewCycle(page, arg);
const hr = isHR() || hrCan('hr_disc');
const [cycles, revs, em] = await Promise.all([db.get('review_cycles', { company_id: 'eq.' + S.cid, order: 'period_end.desc' }), db.get('reviews', { company_id: 'eq.' + S.cid }), employeesMap().catch(() => ({}))]);
const cyc = {}; cycles.forEach(c => cyc[c.id] = c);
const mine = revs.filter(r => r.employee_id === S.emp && r.status === 'approved');
const team = revs.filter(r => S.emp && r.reviewer_id === S.emp && r.employee_id !== S.emp && cyc[r.cycle_id] && cyc[r.cycle_id].status === 'open' && !(r.status !== 'approved' && em[r.employee_id] && !onJob(em[r.employee_id])));   
const nm = id => esc(uT((em[id] || {}).full_name) || '—');

let perfCard = '';
if (hr) {
const lastCyc = cycles.find(c => c.status === 'open' && revs.some(r => r.cycle_id === c.id)) || cycles.find(c => revs.some(r => r.cycle_id === c.id));
if (lastCyc) {
const rs = revs.filter(r => r.cycle_id === lastCyc.id), done = rs.filter(r => r.status === 'approved');
const avg = done.length ? done.reduce((a, r) => a + n0(r.overall), 0) / done.length : 0;
const bars = [1, 2, 3, 4, 5].map(k => ({ label: String(k), values: [done.filter(r => Math.round(n0(r.overall)) === k).length] }));
perfCard = `<div class="card"><h2 style="margin-top:0">مؤشرات الأداء: ${esc(uN(lastCyc.name))}</h2>
        <div class="grid" style="margin:12px 0 4px">
          <div class="card kpi"><div class="muted small">نسبة الإنجاز</div><div class="v num">${rs.length ? Math.round(done.length / rs.length * 100) : 0}%</div><div class="muted small"><span class="num">${done.length}/${rs.length}</span> معتمد</div></div>
          <div class="card kpi"><div class="muted small">متوسط التقييم</div><div class="v num">${avg ? avg.toFixed(2) : '—'}</div><div class="muted small">من 5</div></div>
          <div class="card kpi"><div class="muted small">الأعلى أداء (4–5)</div><div class="v num">${done.filter(r => n0(r.overall) >= 3.5).length}</div></div>
          <div class="card kpi"><div class="muted small">يحتاج متابعة (أقل من 3)</div><div class="v num">${done.filter(r => r.overall != null && n0(r.overall) < 3).length}</div></div>
        </div>
        ${done.length ? `<div class="muted small" style="margin-bottom:6px">توزيع التقديرات (عدد الموظفين لكل درجة)</div>${barChart(bars, [{ name: 'عدد الموظفين', color: '#217FE1' }])}` : `<p class="muted small">لا توجد تقييمات معتمدة بعد في آخر دورة.</p>`}</div>`;
}
}
page.innerHTML = `<div class="head"><div><h1>تقييم الأداء</h1><div class="muted">أهداف بأوزان ودرجات من 1 إلى 5، يقيّم المدير المباشر وتعتمد الموارد البشرية ثم يطّلع الموظف</div></div>${hr ? '<button class="btn pri" id="nc">دورة تقييم جديدة</button>' : ''}</div>
    ${perfCard}
    ${team.length ? `<h2>تقييم فريقي</h2>${tbl([{ t: 'الموظف', h: r => nm(r.employee_id) }, { t: 'الدورة', h: r => esc(uN(cyc[r.cycle_id].name)) }, { t: 'الحالة', h: r => rvBadge(r.status) }, { t: 'النتيجة', h: r => ratingTxt(r.overall) }], team, { onRow: true })}<div style="height:18px"></div>` : ''}
    ${S.emp ? `<h2>تقييماتي</h2>${tbl([{ t: 'الدورة', h: r => esc(uN((cyc[r.cycle_id] || {}).name) || '') }, { t: 'النتيجة', h: r => ratingTxt(r.overall) }, { t: 'الاطلاع', h: r => r.ack_at ? '<span class="badge ok">اطّلعت</span>' : '<span class="badge wait">بانتظار اطلاعك</span>' }], mine, { empty: 'لا توجد تقييمات معتمدة لك بعد', onRow: true })}<div style="height:18px"></div>` : ''}
    ${hr ? `<h2>دورات التقييم</h2>${tbl([{ t: 'الدورة', k: 'name' }, { t: 'الفترة', h: c => fdate(c.period_start) + ' → ' + fdate(c.period_end) }, { t: 'الإنجاز', h: c => { const rs = revs.filter(r => r.cycle_id === c.id); return `<span class="num">${rs.filter(r => r.status === 'approved').length}/${rs.length}</span>`; } }, { t: 'الحالة', h: c => c.status === 'open' ? '<span class="badge info">مفتوحة</span>' : '<span class="badge">مغلقة</span>' }], cycles, { empty: 'لم تبدأ أي دورة تقييم', onRow: true })}` : ''}`;
const tbls = $$('.tw', page); let i = 0;
if (typeof feedbackMine === 'function') feedbackMine(page, em).catch(() => {});
if (team.length) bindRows(tbls[i++], team, r => reviewForm(r, em, cyc[r.cycle_id]));
if (S.emp) bindRows(tbls[i++], mine, r => reviewView(r, em, cyc[r.cycle_id], { ack: !r.ack_at }));
if (hr) bindRows(tbls[i++], cycles, c => location.hash = '#/reviews/' + c.id);

const wider = !hr && S.emp ? revs.filter(r => r.reviewer_id !== S.emp && r.employee_id !== S.emp && r.status !== 'draft' && cyc[r.cycle_id]) : [];
if (wider.length) { const c = document.createElement('div'); c.className = 'card';
c.innerHTML = `<h2 style="margin-top:0">${esc(tr('تقييمات الفرق تحت مشرفيك'))}</h2>${tbl([{ t: 'الموظف', h: r => nm(r.employee_id) }, { t: 'المقيّم', h: r => nm(r.reviewer_id) }, { t: 'الدورة', h: r => esc(uN(cyc[r.cycle_id].name)) }, { t: 'الحالة', h: r => rvBadge(r.status) }, { t: 'النتيجة', h: r => ratingTxt(r.overall) }], wider, { onRow: true })}<p class="muted small">${esc(tr('للاطلاع فقط: يقيّم المدير المباشر وتعتمد الموارد البشرية.'))}</p>`;
page.appendChild(c); bindRows(c, wider, r => reviewView(r, em, cyc[r.cycle_id], {})); }
if ($('#nc', page)) $('#nc', page).onclick = () => { const y = new Date().getFullYear();
const nm = modal('دورة تقييم جديدة', `<div class="fg">${field('اسم الدورة', inp('n', 'تقييم الأداء ' + y))}${enF('ne', 'Performance review ' + y)}${field('من', `<input type="date" name="s" value="${y}-01-01">`)}${field('إلى', `<input type="date" name="e" value="${y}-12-31">`)}</div><p class="muted small">يُنشأ تقييم لكل موظف على رأس العمل، ويكون المقيّم مديره المباشر. من ليس له مدير مباشر تقيّمه الموارد البشرية.</p>`, {
ok: 'بدء الدورة', onOk: async f => { const id = await db.rpc('start_review_cycle', { p_company: S.cid, p_name: f.n, p_start: f.s, p_end: f.e }); if ((f.ne || '').trim()) await db.rpc('review_cycle_set_name_en', { p_id: id, p_name_en: f.ne }); location.hash = '#/reviews/' + id; } });

let hand = false; $$('input[type=date]', nm).forEach(i => i.addEventListener('input', () => { hand = true; }));
$('input[name=n]', nm).oninput = e => { const w = /(?:^|\D)(20\d\d)(?!\d)/.exec(e.target.value); if (w && !hand) { $('input[name=s]', nm).value = w[1] + '-01-01'; $('input[name=e]', nm).value = w[1] + '-12-31'; } }; };
};
async function reviewCycle(page, id) {
const [[c], revs, em] = await Promise.all([db.get('review_cycles', { id: 'eq.' + id }), db.get('reviews', { cycle_id: 'eq.' + id }), employeesMap()]);
if (!c) throw new Error('الدورة غير موجودة');
revs.sort((a, b) => String((em[a.employee_id] || {}).emp_no).localeCompare(String((em[b.employee_id] || {}).emp_no)));
const nm = i => esc(uT((em[i] || {}).full_name) || '—');
const dist = [1, 2, 3, 4, 5].map(k => revs.filter(r => r.status === 'approved' && Math.round(+r.overall) === k).length);
page.innerHTML = `<div class="head"><div><a href="#/reviews" class="small back">تقييم الأداء</a><h1>${esc(uN(c.name))} ${c.status === 'open' ? '<span class="badge info">مفتوحة</span>' : '<span class="badge">مغلقة</span>'}</h1><div class="muted">${fdate(c.period_start)} → ${fdate(c.period_end)}</div></div>${c.status === 'open' ? `<button class="btn" id="cadd">${esc(tr('إضافة الموظفين الجدد'))}</button><button class="btn" id="cl">إغلاق الدورة</button>` : ''}</div>
    <div class="grid" style="margin-bottom:16px">${[5, 4, 3, 2, 1].map(k => `<div class="card kpi"><div class="muted small">${esc(RATING[k])}</div><div class="v num">${dist[k - 1]}</div></div>`).join('')}</div>
    ${tbl([{ t: 'الموظف', h: r => nm(r.employee_id) }, { t: 'المقيّم', h: r => r.reviewer_id ? nm(r.reviewer_id) : '<span class="muted">الموارد البشرية</span>' }, { t: 'الحالة', h: r => rvBadge(r.status) }, { t: 'النتيجة', h: r => ratingTxt(r.overall) }, { t: 'اطلاع الموظف', h: r => r.ack_at ? '<span class="badge ok">اطّلع</span>' : '—' }], revs, { onRow: true })}`;
bindRows(page, revs, r => r.status === 'submitted' ? reviewView(r, em, c, { decide: true }) : r.status === 'draft' && c.status === 'open' ? reviewForm(r, em, c) : reviewView(r, em, c));
if ($('#cadd', page)) $('#cadd', page).onclick = async () => { try { const n = await db.rpc('review_cycle_add', { p_cycle: c.id }); toast(n ? tr('أُضيف') + ' ' + arCount(n, 'موظف') : tr('كل الموظفين في الدورة بالفعل')); route(); } catch (er) { toast(er.message); } };
if ($('#cl', page)) $('#cl', page).onclick = async () => { if (!await confirmBox('إغلاق الدورة', 'لن يمكن تعديل أي تقييم في هذه الدورة بعد الإغلاق.', 'إغلاق')) return; try { await db.rpc('close_review_cycle', { p_id: id }); route(); } catch (e) { toast(e.message); } };
}
function reviewForm(r, em, c) {
const goals = (r.goals && r.goals.length ? r.goals : [{ t: '', w: 100, s: null, c: '' }]).map(g => Object.assign({}, g));
const e = em[r.employee_id] || {};
const d = modal('تقييم ' + (uT(e.full_name) || ''), `<p class="muted small">${esc(uN(c.name))} · ${esc(uN(e.job_title) || '')}${r.hr_comment ? ` · <span class="bad">ملاحظة الموارد البشرية: ${esc(r.hr_comment)}</span>` : ''}</p>
    <div class="tw"><table><thead><tr><th>الهدف</th><th>الوزن %</th><th>الدرجة</th><th>تعليق</th><th></th></tr></thead><tbody id="gl"></tbody></table></div>
    <div class="row" style="margin:8px 0 14px"><button type="button" class="btn sm" id="ga">+ هدف</button><span class="sp" style="flex:1"></span><span class="small">مجموع الأوزان: <b class="num" id="gw"></b>% · النتيجة: <b id="go"></b></span></div>
    <div class="fg">${field('نقاط القوة', `<textarea name="st" rows="2">${esc(r.strengths || '')}</textarea>`, 'wide')}${field('مجالات التطوير', `<textarea name="im" rows="2">${esc(r.improvements || '')}</textarea>`, 'wide')}${field('تعليق المقيّم', `<textarea name="cm" rows="2">${esc(r.manager_comment || '')}</textarea>`, 'wide')}</div>
    <p class="muted small">الدرجات: ${[1, 2, 3, 4, 5].map(k => k + ' ' + RATING[k]).join(' · ')}</p>`, {
wide: true, ok: 'إرسال للاعتماد', onOk: async f => { await save(f, true); toast('أُرسل التقييم للموارد البشرية'); route(); } });
const save = (f, submit) => db.rpc('save_review', { p_id: r.id, p_goals: goals.map(g => ({ t: g.t.trim(), w: +g.w || 0, s: g.s ? +g.s : null, c: (g.c || '').trim() || undefined })), p_strengths: f.st, p_improvements: f.im, p_comment: f.cm, p_submit: submit });
const draw = () => {
$('#gl', d).innerHTML = goals.map((g, i) => `<tr><td style="min-width:200px"><input data-i="${i}" data-k="t" value="${esc(g.t)}" placeholder="مثال: إنجاز المشروع في موعده"></td>
      <td style="width:90px"><input data-i="${i}" data-k="w" type="number" min="0" max="100" value="${esc(g.w)}"></td>
      <td style="width:150px"><select data-i="${i}" data-k="s"><option value="">—</option>${[1, 2, 3, 4, 5].map(k => opt(k, k + ' · ' + RATING[k], g.s)).join('')}</select></td>
      <td style="min-width:160px"><input data-i="${i}" data-k="c" value="${esc(g.c || '')}"></td><td><button type="button" class="btn sm danger" data-rm="${i}" aria-label="حذف الهدف">×</button></td></tr>`).join('');
$$('[data-k]', d).forEach(x => x.oninput = x.onchange = () => { goals[+x.dataset.i][x.dataset.k] = x.value; sums(); });
$$('[data-rm]', d).forEach(b => b.onclick = () => { goals.splice(+b.dataset.rm, 1); draw(); });
sums();
};
const sums = () => { const w = goals.reduce((a, g) => a + n0(g.w), 0), ok = w === 100 && goals.every(g => g.s);
$('#gw', d).textContent = w; $('#gw', d).className = 'num ' + (w === 100 ? 'ok' : 'bad');
$('#go', d).innerHTML = ok ? ratingTxt(goals.reduce((a, g) => a + n0(g.w) * n0(g.s), 0) / 100) : '—'; };
$('#ga', d).onclick = () => { if (goals.length < 10) { goals.push({ t: '', w: 0, s: null, c: '' }); draw(); } };
draw();
if (typeof feedbackBox === 'function') { const fb = document.createElement('div'); $('.db', d).appendChild(fb);
feedbackBox(c.id, r.employee_id).then(h => { fb.innerHTML = h + `<button type="button" class="btn sm" id="fba">${esc(tr('طلب تقييم 360 من الزملاء'))}</button>`; $('#fba', fb).onclick = () => feedbackAsk(c.id, e, em); }); }
const sv = document.createElement('button'); sv.type = 'button'; sv.className = 'btn'; sv.textContent = 'حفظ كمسودة';
$('.df', d).insertBefore(sv, $('#mok', d));
sv.onclick = async () => { try { await busy(sv, () => save(formData($('#mform', d)), false)); d.close(); toast('حُفظت المسودة'); route(); } catch (er) { showErr($('#merr', d), er); } };
}
function reviewView(r, em, c, { decide, ack } = {}) {
const e = em[r.employee_id] || S.myEmp || {};
const body = `<p><b>${esc(uT(e.full_name) || '')}</b> <span class="muted">${esc(c ? uN(c.name) : '')}</span> ${rvBadge(r.status)}</p>
    <div class="tw"><table><thead><tr><th>الهدف</th><th class="r">الوزن</th><th class="r">الدرجة</th><th>تعليق</th></tr></thead><tbody>${(r.goals || []).map(g => `<tr><td>${esc(g.t)}</td><td class="r num">${esc(g.w)}%</td><td class="r num">${g.s ? esc(g.s) : '—'}</td><td>${esc(g.c || '')}</td></tr>`).join('')}</tbody>
    <tfoot><tr><td>النتيجة</td><td></td><td class="r" colspan="2">${ratingTxt(r.overall)}</td></tr></tfoot></table></div>
    ${r.strengths ? `<p><b>نقاط القوة:</b> ${esc(r.strengths)}</p>` : ''}${r.improvements ? `<p><b>مجالات التطوير:</b> ${esc(r.improvements)}</p>` : ''}${r.manager_comment ? `<p><b>تعليق المقيّم:</b> ${esc(r.manager_comment)}</p>` : ''}
    ${r.hr_comment ? `<p><b>ملاحظة الموارد البشرية:</b> ${esc(r.hr_comment)}</p>` : ''}${r.ack_at ? `<p class="muted small">اطّلع الموظف في ${fdate(r.ack_at)}${r.employee_comment ? ': ' + esc(r.employee_comment) : ''}</p>` : ''}
    ${decide ? field('ملاحظة (إلزامية عند الإعادة)', '<textarea name="note" rows="2"></textarea>') : ''}${ack ? field('تعليقك (اختياري)', '<textarea name="note" rows="2"></textarea>') : ''}`;
const d = modal('تقييم الأداء', body, decide ? { ok: 'اعتماد', onOk: async f => { await db.rpc('decide_review', { p_id: r.id, p_approve: true, p_comment: blank(f.note) }); toast('اعتُمد التقييم'); route(); } }
: ack ? { ok: 'اطّلعت على التقييم', onOk: async f => { await db.rpc('acknowledge_review', { p_id: r.id, p_comment: blank(f.note) }); toast('شكرا، سُجّل اطلاعك'); route(); } } : {});
if (c && (isHR() || r.reviewer_id === S.emp) && typeof feedbackBox === 'function') { const fb = document.createElement('div'); $('.db', d).appendChild(fb);
feedbackBox(c.id, r.employee_id).then(h => { fb.innerHTML = h + (c.status === 'open' ? `<button type="button" class="btn sm" id="fba">${esc(tr('طلب تقييم 360 من الزملاء'))}</button>` : ''); if ($('#fba', fb)) $('#fba', fb).onclick = () => feedbackAsk(c.id, e, em); }); }
if (decide) {
const rb = document.createElement('button'); rb.type = 'button'; rb.className = 'btn danger'; rb.textContent = 'إعادة للمقيّم';
$('.df', d).insertBefore(rb, $('#mok', d));
rb.onclick = async () => { try { await busy(rb, () => db.rpc('decide_review', { p_id: r.id, p_approve: false, p_comment: $('#mform', d).note.value })); d.close(); toast('أُعيد التقييم للمقيّم'); route(); } catch (er) { showErr($('#merr', d), er); } };
}
}
VIEWS['#/recruit'] = async (page, arg) => {
if (!(isHR() || hrCan('hr_recruit'))) { page.innerHTML = '<div class="note">هذه الصفحة للموارد البشرية.</div>'; return; }
if (arg) return opening(page, arg);
const [ops, cands, deps, mbs, apps] = await Promise.all([db.get('job_openings', { company_id: 'eq.' + S.cid, order: 'created_at.desc' }), db.get('candidates', { company_id: 'eq.' + S.cid, select: 'opening_id,stage' }), db.get('departments', { company_id: 'eq.' + S.cid, order: 'name' }),
db.get('recruit_mailboxes', { company_id: 'eq.' + S.cid }).catch(() => []), db.get('mail_applications', { company_id: 'eq.' + S.cid, status: 'eq.new', select: 'id,from_name,from_email,phone,subject,received_at,created_at,file_name', order: 'created_at.desc', limit: 200 }).catch(() => [])]);
const mb = mbs[0], dm = {}; deps.forEach(d => dm[d.id] = d.name);
const cnt = (o, f) => cands.filter(c => c.opening_id === o.id && f(c)).length;
page.innerHTML = `<div class="head"><div><h1>التوظيف</h1><div class="muted">الوظائف الشاغرة والمرشحون حتى التعيين</div></div><div class="row" style="gap:6px"><button class="btn" id="mbx">📧 ${esc(tr('بريد التوظيف'))}</button><button class="btn" id="crl">${esc(tr('صفحة الوظائف'))}</button><button class="btn pri" id="no">وظيفة شاغرة جديدة</button></div></div>
    ${tbl([{ t: 'الوظيفة', k: 'title' }, { t: 'القسم', h: o => esc(dm[o.department_id] || '—') }, { t: 'العدد', r: 1, h: o => o.positions }, { t: 'المرشحون', r: 1, h: o => cnt(o, () => true) }, { t: 'في المقابلات', r: 1, h: o => cnt(o, c => c.stage === 'interview') }, { t: 'عُيّن', r: 1, h: o => cnt(o, c => c.stage === 'hired') }, { t: 'الحالة', h: o => `<span class="badge ${OPEN_ST[o.status][1]}">${esc(OPEN_ST[o.status][0])}</span>` + (o.status === 'open' && !o.public ? ` <span class="badge">${esc(tr('غير معروضة للعموم'))}</span>` : '') + inBadge(o) }], ops, { empty: 'لا توجد وظائف شاغرة', onRow: true })}`;
bindRows(page, ops, o => location.hash = '#/recruit/' + o.id);

$('.head', page).insertAdjacentHTML('afterend', mbStatusHtml(mb) + mailInboxHtml(apps, ops)); mailInboxBind(page);
$('#mbx', page).onclick = () => mailboxDialog(mb);
$('#no', page).onclick = () => openingForm(null, deps);
$('#crl', page).onclick = () => careersLinkDialog();
};
async function inCandBind(c, o, d) {
$$('#cin a', d).forEach(a => a.onclick = () => d.close());
const b = $('#cmove', d), go = () => moveRequest({ id: c.internal_emp }, { cand: c.id, title: o.title, title_en: o.title_en, dept: o.department_id, jd: o.jd_id });
if (b) b.onclick = go;
if (!c.internal_request) return;
const [r] = await db.get('requests', { id: 'eq.' + c.internal_request, select: 'id,status' }).catch(() => []); if (!r || !$('#cinr', d)) return;
$('#cinr', d).innerHTML = `${esc(tr('طلب النقل'))}: ${badge(r.status)}`; if (b && r.status === 'pending') b.remove();
}
async function candFiles(c, d) {
const draw = async () => {
const fs = await db.get('candidate_files', { candidate_id: 'eq.' + c.id, select: 'id,file_name,size,created_at', order: 'created_at' }).catch(() => []);
$('#cvl', d).innerHTML = fs.length ? fs.map(x => `<div class="row" style="gap:8px"><a href="#" data-cvo="${x.id}">${esc(x.file_name)}</a><span class="num">${Math.ceil(x.size / 1024)} KB</span><button type="button" class="btn sm" data-cvd="${x.id}" aria-label="${esc(tr('حذف المرفق'))}">×</button></div>`).join('') : esc(tr('لا توجد مرفقات'));
$$('[data-cvo]', d).forEach(a => a.onclick = e => { e.preventDefault(); openAttachment(a.dataset.cvo, 'candidate_files'); });
$$('[data-cvd]', d).forEach(b => sureBtn(b, async () => { try { await db.del('candidate_files', { id: 'eq.' + b.dataset.cvd }); draw(); } catch (er) { showErr($('#cverr', d), er); } }));
};
$('#cvf', d).onchange = async ev => { const file = ev.target.files[0]; if (!file) return;
try {
let a;
if (/\.(docx?)$/i.test(file.name)) { if (file.size > 3 * 1048576) throw new Error(tr('حجم الملف أكبر من 3 ميجابايت') + ': ' + file.name);
a = { name: file.name, mime: /\.docx$/i.test(file.name) ? 'application/vnd.openxmlformats-officedocument.wordprocessingml.document' : 'application/msword', data: await blobB64(file) }; }
else a = await readAttachment(file);
await db.ins('candidate_files', { company_id: S.cid, candidate_id: c.id, file_name: a.name, mime: a.mime, size: Math.round(a.data.length * 3 / 4), data: a.data });
$('#cverr', d).innerHTML = ''; draw();
} catch (er) { showErr($('#cverr', d), er); }
ev.target.value = ''; };
draw();
}
async function hireForm(c, o, deps) {
const [em, brF] = await Promise.all([employeesMap(true), empBranchField(null, 'br')]);
const nums = Object.values(em).map(e => +e.emp_no).filter(n => n > 0);
const next = String(nums.length ? Math.max(...nums) + 1 : 1000);
const basic = c.expected_salary ? r2(c.expected_salary / 1.35) : '';
modal('تعيين ' + uT(c.full_name), `<div class="fg">${field('الرقم الوظيفي', inp('emp_no', next, 'dir="ltr" required'))}${field('المسمى الوظيفي', inp('job_title', o.title))}${hireAsk(c)}
    ${field('القسم', `<select name="dep"><option value="">—</option>${deps.map(d => opt(d.id, uN(d.name), o.department_id)).join('')}</select>`)}${brF.html}
    ${field('المدير المباشر', `<select name="mgr"><option value="">—</option>${Object.values(em).filter(e => onJob(e)).map(e => opt(e.id, uT(e.full_name) + ' (' + e.emp_no + ')')).join('')}</select>`)}
    ${field('تاريخ المباشرة', `<input type="date" name="hd" value="${today()}">`)}${field('نهاية فترة التجربة (حد أقصى 180 يوما، م53)', '<input type="date" name="pe">')}
    ${field('الراتب الأساسي', inp('basic', basic, 'type="number" step="0.01" min="0" required'))}${field('بدل السكن', inp('housing', basic ? r2(basic * 0.25) : '', 'type="number" step="0.01" min="0"'))}${field('بدل النقل', inp('transport', basic ? r2(basic * 0.10) : '', 'type="number" step="0.01" min="0"'))}</div>
    <p class="muted small">يُنشأ سجل الموظف ببيانات المرشح (الاسم والهوية والجوال والبريد). إذا اكتمل عدد الشواغر تُغلق الوظيفة تلقائيا.</p>`, {
wide: true, ok: 'تعيين', onOk: async f => {
if (f.basic === '' || !(+f.basic >= 0)) throw new Error('أدخل الراتب الأساسي');
if (f.pe && (new Date(f.pe) - new Date(f.hd)) / 864e5 > 179) throw new Error('فترة التجربة لا تزيد على 180 يوما، م53');
await db.rpc('hire_candidate', { p_cand: c.id, p_emp: Object.assign({ emp_no: f.emp_no, job_title: f.job_title, department_id: f.dep, branch_id: f.br || null, manager_id: f.mgr, hire_date: f.hd, probation_end: f.pe, basic: +f.basic, housing: +f.housing || 0, transport: +f.transport || 0 }, hireSaid(f, f.hd)) });
cache.emps = null; toast('عُيّن المرشح وأُنشئ سجل الموظف'); route();
} });
}
VIEWS['#/training'] = async (page, arg) => {
if (!(isHR() || hrCan('hr_train'))) { page.innerHTML = '<div class="note">هذه الصفحة للموارد البشرية.</div>'; return; }
if (arg) return training(page, arg);
const [trs, att] = await Promise.all([db.get('trainings', { company_id: 'eq.' + S.cid, order: 'start_date.desc' }), db.get('training_attendees', { company_id: 'eq.' + S.cid, select: 'training_id,status,cert_expiry' })]);
const y = today().slice(0, 4), thisYear = trs.filter(t => String(t.start_date).startsWith(y));
const soon = att.filter(a => a.cert_expiry && a.cert_expiry >= today() && a.cert_expiry <= addDays(today(), 60)).length;
page.innerHTML = `<div class="head"><div><h1>التدريب</h1><div class="muted">الدورات والحضور والشهادات</div></div><div class="row" style="gap:6px;flex-wrap:wrap"><a class="btn" href="#/traindisc">الإفصاح السنوي في قوى</a><button class="btn pri" id="nt">دورة جديدة</button></div></div>
    <div class="grid" style="margin-bottom:16px"><div class="card kpi"><div class="muted small">دورات ${y}</div><div class="v num">${thisYear.length}</div></div>
      <div class="card kpi"><div class="muted small">ساعات التدريب المكتملة ${y}</div><div class="small muted">${esc(tr('ساعات الدورات × من أكملها'))}</div><div class="v num">${thisYear.reduce((a, t) => a + n0(t.hours) * att.filter(x => x.training_id === t.id && x.status === 'completed').length, 0)}</div></div>
      <div class="card kpi"><div class="muted small">تكلفة التدريب ${y}</div><div class="small muted">${esc(tr('كل الدورات، بما فيها قيد التنفيذ'))}</div><div class="v num">${money(thisYear.reduce((a, t) => a + n0(t.cost), 0))}</div></div>
      <div class="card kpi"><div class="muted small">شهادات تنتهي خلال 60 يوما</div><div class="v num ${soon ? 'bad' : ''}">${soon}</div></div></div>
    ${tbl([{ t: 'الدورة', k: 'title' }, { t: 'الجهة', h: t => esc(t.provider || '—') }, { t: 'التاريخ', h: t => fdate(t.start_date) + (t.end_date && t.end_date !== t.start_date ? ' → ' + fdate(t.end_date) : '') }, { t: 'الساعات', r: 1, h: t => t.hours == null ? '—' : t.hours }, { t: 'التكلفة', r: 1, h: t => money(t.cost) }, { t: 'المتدربون', r: 1, h: t => att.filter(a => a.training_id === t.id).length }], trs, { empty: 'لا توجد دورات بعد', onRow: true })}`;
bindRows(page, trs, t => location.hash = '#/training/' + t.id);
$('#nt', page).onclick = () => trainingForm(null);
};
VIEWS['#/hrreports'] = async page => {
if (!isHR() && !has('finance')) { page.innerHTML = '<div class="note">هذه الصفحة للموارد البشرية.</div>'; return; }
accessNote('report', { ref: 'hrreports', label: 'تقارير الموارد البشرية' });
const y = today().slice(0, 4), yAgo = addDays(today(), -365), in60 = addDays(today(), 60);

const [em, deps, reqs, lt, att, trs, cycles, revs, docAl, pe0, custody] = await Promise.all([employeesMap(true), db.get('departments', { company_id: 'eq.' + S.cid, order: 'name' }),
db.get('requests', { company_id: 'eq.' + S.cid, kind: 'eq.leave', status: 'eq.approved', from_date: 'gte.' + y + '-01-01', select: 'sub,days,employee_id' }), LEAVE_TYPES(),
isHR() ? db.get('training_attendees', { company_id: 'eq.' + S.cid }) : [], isHR() ? db.get('trainings', { company_id: 'eq.' + S.cid }) : [],
isHR() ? db.get('review_cycles', { company_id: 'eq.' + S.cid, order: 'period_end.desc' }) : [], isHR() ? db.get('reviews', { company_id: 'eq.' + S.cid, status: 'eq.approved' }) : [],
isHR() ? db.rpc('doc_alerts', { p_company: S.cid, p_within: 60 }).catch(() => []) : [], db.rpc('probation_ends', { p_company: S.cid }).catch(() => []),

isHR() ? db.get('custody_items', { company_id: 'eq.' + S.cid, status: 'eq.held', order: 'issued_on.desc' }).catch(() => []) : []]);
const all = Object.values(em), act = all.filter(atWork);
const pend = {}; pe0.forEach(p => pend[p.employee_id] = p.effective_end);
const custTotal = custody.reduce((a, c) => a + n0(c.value), 0);
const gross = e => fpHid(e, 'pay') ? null : n0(e.basic) + n0(e.housing) + n0(e.transport);
const pct = (a, b) => b ? Math.round(a / b * 1000) / 10 + '%' : '—';
const hires = all.filter(e => e.hire_date >= yAgo && e.hire_date <= today()).length;
const leavers = all.filter(e => e.end_date && e.end_date >= yAgo && e.end_date < today()).length;
const startHc = all.filter(e => e.hire_date < yAgo && (!e.end_date || e.end_date >= yAgo)).length;
const avgHc = (startHc + act.length) / 2;
const ref = await hrRef(null, today());   
const svc = act.length ? act.reduce((a, e) => a + (new Date(today()) - new Date(e.hire_date)) / 864e5 / 365, 0) / act.length : 0;
const saudi = act.filter(e => e.is_saudi).length, women = act.filter(e => e.gender === 'f').length;

const nitAct = nitPool(act);   
const dm = {}; deps.forEach(d => dm[d.id] = d.name);
const groups = [...deps.map(d => ({ n: d.name, l: act.filter(e => e.department_id === d.id) })), { n: 'بدون قسم', l: act.filter(e => !e.department_id || !dm[e.department_id]) }].filter(g => g.l.length);
const ltn = {}; lt.forEach(l => ltn[l.code] = l.name_ar);
const leaveBy = {}; reqs.forEach(r => leaveBy[r.sub] = (leaveBy[r.sub] || 0) + n0(r.days));
const alerts = [
...act.map(e => Object.assign({}, e, { probation_end: pend[e.id] || e.probation_end })).filter(e => e.probation_end && e.probation_end >= today() && e.probation_end <= in60).map(e => ({ d: e.probation_end, t: 'نهاية فترة التجربة', n: e.full_name })),
...att.filter(a => a.cert_expiry && a.cert_expiry <= in60 && em[a.employee_id] && (!em[a.employee_id].end_date || em[a.employee_id].end_date >= today())).map(a => ({ d: a.cert_expiry, t: (a.cert_expiry < today() ? 'شهادة منتهية: ' : 'انتهاء شهادة: ') + ((trs.find(t => t.id === a.training_id) || {}).title || ''), n: em[a.employee_id].full_name })),
...all.filter(e => e.end_date && e.end_date >= today() && e.end_date <= in60).map(e => ({ d: e.end_date, t: 'آخر يوم عمل', n: e.full_name })),
...docAl.filter(a => a.due).map(a => ({ d: a.due, t: (a.days_left < 0 ? 'منتهي: ' : 'انتهاء: ') + (DOC_T[a.label] || a.label), n: (em[a.employee_id] || {}).full_name || '' }))].sort((a, b) => a.d < b.d ? -1 : 1);
const lastCyc = cycles.find(c => revs.some(r => r.cycle_id === c.id));
const dist = lastCyc ? [5, 4, 3, 2, 1].map(k => ({ k, n: revs.filter(r => r.cycle_id === lastCyc.id && Math.round(+r.overall) === k).length })) : [];
const kpi = (t, v, s = '') => `<div class="card kpi"><div class="muted small">${esc(t)}</div><div class="v num">${v}</div>${s ? `<div class="muted small">${s}</div>` : ''}</div>`;
const tHrs = trs.filter(t => String(t.start_date).startsWith(y)).reduce((a, t) => a + n0(t.hours) * att.filter(x => x.training_id === t.id && x.status === 'completed').length, 0);
page.innerHTML = `<div class="head"><div><h1>تقارير الموارد البشرية</h1><div class="muted">حتى ${today()}</div></div><div class="row"><button class="btn" id="xd">تصدير الأقسام CSV</button><button class="btn" id="xe">تصدير الموظفين CSV</button></div></div>
    <div class="grid" style="margin-bottom:16px">${kpi('الموظفون على رأس العمل', ref ? ref.headcount : act.length)}${kpi('نسبة نطاقات (الموزونة)', ref ? (ref.nit_pct == null ? '—' : ref.nit_pct + '%') : nitAct.length ? Math.round(nitAct.reduce((a, e) => a + nitW(e), 0) / nitAct.length * 1000) / 10 + '%' : '—', (ref ? ref.saudi : saudi) + ' سعودي · ' + ((ref ? ref.headcount : act.length) - (ref ? ref.saudi : saudi)) + ' غير سعودي')}${kpi('نسبة النساء', pct(women, act.length))}
      ${kpi('متوسط مدة الخدمة', svc.toFixed(1), 'سنة')}${kpi('التعيينات (12 شهرا)', ref ? ref.joiners : hires)}${kpi('المغادرون (12 شهرا)', ref ? ref.leavers : leavers)}${kpi('معدل الدوران', ref ? ref.turnover + '%' : pct(leavers, avgHc), 'المغادرون ÷ متوسط العدد')}
      ${kpi('الرواتب الشهرية', S.fp && S.fp.pay ? FP_DOTS : money(act.reduce((a, e) => a + gross(e), 0)), 'إجمالي الأساسي والبدلات')}${isHR() ? kpi('ساعات التدريب ' + y, tHrs) : ''}</div>${hrRefNote(ref)}
    <div class="card"><h2>حسب القسم</h2>${tbl([{ t: 'القسم', k: 'n' }, { t: 'العدد', r: 1, h: g => g.l.length }, { t: 'سعودي', r: 1, h: g => g.l.filter(e => e.is_saudi).length }, { t: 'غير سعودي', r: 1, h: g => g.l.filter(e => !e.is_saudi).length }, { t: 'نسبة التوطين', r: 1, h: g => pct(g.l.filter(e => e.is_saudi).length, g.l.length) }, { t: 'الرواتب الشهرية', r: 1, h: g => S.fp && S.fp.pay ? FP_DOTS : money(g.l.reduce((a, e) => a + gross(e), 0)) }, { t: 'متوسط الراتب', r: 1, h: g => S.fp && S.fp.pay ? FP_DOTS : money(g.l.reduce((a, e) => a + gross(e), 0) / g.l.length) }], groups, { empty: 'لا يوجد موظفون' })}</div>
    <div class="card"><h2>الإجازات المعتمدة في ${y}</h2>${tbl([{ t: 'النوع', h: k => esc(ltn[k] || k) }, { t: 'الأيام', r: 1, h: k => leaveBy[k] }], Object.keys(leaveBy), { empty: 'لا توجد إجازات معتمدة هذه السنة' })}</div>
    <div class="card"><h2>تنبيهات خلال 60 يوما</h2>${tbl([{ t: 'التاريخ', h: a => fdate(a.d) }, { t: 'التنبيه', h: a => esc(a.t) }, { t: 'الموظف', h: a => esc(a.n) }], alerts, { empty: 'لا توجد تنبيهات' })}</div>
    ${isHR() ? `<div class="card"><div class="row" style="justify-content:space-between;align-items:center"><h2 style="margin:0">العهد المسلّمة للموظفين</h2><span class="muted small">إجمالي القيمة: <b class="num">${money(custTotal)}</b></span></div>
      ${tbl([{ t: 'الموظف', h: c => esc(uT((em[c.employee_id] || {}).full_name) || '—') }, { t: 'العهدة', h: c => esc((LANG === 'en' && c.name_en) || uN(c.name)) }, { t: 'الرقم التسلسلي', h: c => esc(c.serial || '—') }, { t: 'القيمة', r: 1, h: c => c.value == null ? '—' : money(c.value) }, { t: 'تاريخ التسليم', h: c => fdate(c.issued_on) }], custody, { empty: 'لا توجد عهد مسلّمة حاليا' })}</div>` : ''}
    ${lastCyc ? `<div class="card"><h2>توزيع نتائج ${esc(uN(lastCyc.name))}</h2>${tbl([{ t: 'التقدير', h: x => x.k + ' · ' + esc(RATING[x.k]) }, { t: 'العدد', r: 1, h: x => x.n }, { t: 'النسبة', r: 1, h: x => pct(x.n, dist.reduce((a, z) => a + z.n, 0)) }], dist)}</div>` : ''}`;
const dl = (name, rows) => { const csv = '﻿' + rows.map(r => r.map(tr)).map(r => r.map(v => (v = String(csvSafe(v)), /[",\n\r]/.test(v) ? '"' + v.replace(/"/g, '""') + '"' : v)).join(',')).join('\r\n');
const a = document.createElement('a'); a.href = URL.createObjectURL(new Blob([csv], { type: 'text/csv;charset=utf-8' })); a.download = name; a.click(); };
$('#xd', page).onclick = () => dl('departments-' + today() + '.csv', [['القسم', 'العدد', 'سعودي', 'غير سعودي', 'الرواتب الشهرية'], ...groups.map(g => [g.n, g.l.length, g.l.filter(e => e.is_saudi).length, g.l.filter(e => !e.is_saudi).length, r2(g.l.reduce((a, e) => a + gross(e), 0))])]);
$('#xe', page).onclick = () => dl('employees-' + today() + '.csv', [EXPORT_COLS.map(c => c[1]), ...act.map(e => EXPORT_COLS.map(c => c[2](e, em, dm)))]);
};
const EXPORT_COLS = [['emp_no', 'الرقم الوظيفي', e => e.emp_no], ['full_name', 'الاسم الكامل', e => e.full_name], ['full_name_en', 'الاسم بالإنجليزية', e => e.full_name_en || ''], ['national_id', 'رقم الهوية/الإقامة', e => e.national_id || ''], ['is_saudi', 'الجنسية', e => e.is_saudi ? 'سعودي' : 'غير سعودي'], ['gender', 'الجنس', e => e.gender === 'f' ? 'أنثى' : 'ذكر'],
['job_title', 'المسمى الوظيفي', e => e.job_title || ''], ['job_title_en', 'المسمى الوظيفي بالإنجليزية', e => e.job_title_en || ''], ['department', 'القسم', (e, em, dm) => dm[e.department_id] || ''], ['manager', 'الرقم الوظيفي للمدير', (e, em) => e.manager_id && em[e.manager_id] ? em[e.manager_id].emp_no : ''], ['hire_date', 'تاريخ المباشرة', e => e.hire_date],
['probation_end', 'نهاية فترة التجربة', e => e.probation_end || ''], ['basic', 'الراتب الأساسي', e => e.basic], ['housing', 'بدل السكن', e => e.housing], ['transport', 'بدل النقل', e => e.transport], ['iban', 'الآيبان', e => e.iban || ''], ['phone', 'الجوال', e => e.phone || ''], ['email', 'البريد', e => e.email || '']].concat([['nationality', 'بلد الجنسية'], ...PROFILE_COLS.filter(c => !['cost_center', 'work_site'].includes(c[0]))].map(([k, t]) => [k, t, e => profileShow(k, e[k] == null ? '' : e[k])]));
function mapHeaders(hdr) {
const idx = {};
hdr.forEach((h, i) => { const n = normHead(h); if (!n) return;
for (const [k, ar, alt] of IMPORT_COLS) if (!(k in idx) && [ar, trTo(ar), ...alt.split('|')].some(a => normHead(a) === n)) { idx[k] = i; break; } });
return idx;
}
const ZIP_LIM = { entries: 2000, entry: 10 << 20, total: 20 << 20, ratio: 100 };
const ZIP_USED = new WeakMap();   
async function unzipEntries(buf) {
const dv = new DataView(buf); let e = buf.byteLength - 22;
while (e >= 0 && dv.getUint32(e, true) !== 0x06054b50) e--;
if (e < 0) throw new Error('الملف ليس بصيغة Excel (.xlsx)، احفظه بصيغة xlsx أو CSV');
const out = {}; let p = dv.getUint32(e + 16, true);
if (dv.getUint16(e + 10, true) > ZIP_LIM.entries) throw new Error(ZIP_BIG);
for (let i = 0, n = dv.getUint16(e + 10, true); i < n; i++) {
const method = dv.getUint16(p + 10, true), size = dv.getUint32(p + 20, true), usize = dv.getUint32(p + 24, true), nl = dv.getUint16(p + 28, true), xl = dv.getUint16(p + 30, true), cl = dv.getUint16(p + 32, true), lo = dv.getUint32(p + 42, true);
const name = new TextDecoder().decode(new Uint8Array(buf, p + 46, nl));
if (usize > ZIP_LIM.entry || (method === 0 && size > ZIP_LIM.entry) || (usize > (1 << 20) && usize > size * ZIP_LIM.ratio)) throw new Error(ZIP_BIG);
out[name] = { method, data: new Uint8Array(buf, lo + 30 + dv.getUint16(lo + 26, true) + dv.getUint16(lo + 28, true), size) };
p += 46 + nl + xl + cl;
}
ZIP_USED.set(out, 0);
return out;
}
async function zipText(z, name) {
const e = z[name]; if (!e) return null;
if (e.method === 0) return new TextDecoder().decode(e.data);
if (typeof DecompressionStream === 'undefined') throw new Error('متصفحك لا يدعم قراءة ملفات Excel، احفظ الملف بصيغة CSV');

const rd = new Blob([e.data]).stream().pipeThrough(new DecompressionStream('deflate-raw')).getReader(), parts = [];
let n = 0;
for (;;) { const { done, value } = await rd.read(); if (done) break;
n += value.length; const used = (ZIP_USED.get(z) || 0) + value.length; ZIP_USED.set(z, used);
if (n > ZIP_LIM.entry || used > ZIP_LIM.total || (n > (1 << 20) && n > e.data.length * ZIP_LIM.ratio)) { rd.cancel().catch(() => {}); throw new Error(ZIP_BIG); }
parts.push(value); }
return new TextDecoder().decode(await new Blob(parts).arrayBuffer());
}
async function readXlsx(buf) {
const z = await unzipEntries(buf), xml = s => new DOMParser().parseFromString(s, 'application/xml');
const wb = xml(await zipText(z, 'xl/workbook.xml') || ''), sh = wb.getElementsByTagNameNS('*', 'sheet')[0];
let path = 'xl/worksheets/sheet1.xml';
if (sh) { const rid = sh.getAttribute('r:id'), rels = xml(await zipText(z, 'xl/_rels/workbook.xml.rels') || '<x/>');
const rel = [...rels.getElementsByTagNameNS('*', 'Relationship')].find(r => r.getAttribute('Id') === rid);
if (rel) { const t = rel.getAttribute('Target'); path = t.startsWith('/') ? t.slice(1) : 'xl/' + t; } }
const ssx = await zipText(z, 'xl/sharedStrings.xml');
const ss = ssx ? [...xml(ssx).getElementsByTagNameNS('*', 'si')].map(si => [...si.getElementsByTagNameNS('*', 't')].map(t => t.textContent).join('')) : [];
const sheet = await zipText(z, path); if (!sheet) throw new Error('تعذّر قراءة الورقة الأولى في الملف');
const col = ref => { let n = 0; for (const ch of ref.replace(/\d+/g, '')) n = n * 26 + ch.charCodeAt(0) - 64; return n - 1; };
return [...xml(sheet).getElementsByTagNameNS('*', 'row')].map(row => { const out = [];
for (const c of row.getElementsByTagNameNS('*', 'c')) { const t = c.getAttribute('t'), v = c.getElementsByTagNameNS('*', 'v')[0];
out[col(c.getAttribute('r') || 'A')] = t === 's' ? ss[+(v && v.textContent)] : t === 'inlineStr' ? [...c.getElementsByTagNameNS('*', 't')].map(x => x.textContent).join('') : t === 'b' ? (v && v.textContent === '1' ? 'true' : 'false') : v ? v.textContent : ''; }
return out; });
}
async function importEmployees(rows, tick) {
if (rows.length <= 500) return db.rpc('import_employees', { p_company: S.cid, p_rows: rows });
let n = 0;
try {
for (let i = 0; i < rows.length; i += 500) { n += await db.rpc('import_employees', { p_company: S.cid, p_rows: rows.slice(i, i + 500).map(r => Object.assign({}, r, { manager_emp_no: '' })) }); tick(n); }
const mg = rows.filter(r => r.manager_emp_no).map(r => ({ _row: r._row, emp_no: r.emp_no, manager_emp_no: r.manager_emp_no }));
for (let i = 0; i < mg.length; i += 500) await db.rpc('update_employees', { p_company: S.cid, p_rows: mg.slice(i, i + 500) });
} catch (e) { e.message = tr('استُورد قبل الخطأ') + ': ' + n + '. ' + errWords(e.message); throw e; }
return n;
}
async function impLists() {
const g = (t, q = {}) => db.get(t, Object.assign({ company_id: 'eq.' + S.cid }, q)).catch(() => null);
const [branch, shift, grade, establishment, work_site, cost_center] = await Promise.all([g('branches'), g('shifts'), g('job_grades'), g('establishments'), g('work_sites'), g('cost_centers')]);
return { branch, shift, grade, establishment, work_site, cost_center };
}
async function impServer(items, update, tick) {
for (let i = 0; i < items.length; i += 100) {
if (tick(i) === false) return;
const part = items.slice(i, i + 100), rs = await db.rpc('employees_file_check', { p_company: S.cid, p_rows: part.map(x => x.r), p_update: update });
(rs || []).forEach(z => { const x = part.find(y => String(y.r._row) === String(z.row)); if (x) x.errs.push(errWords(z.error)); });
}
}
async function mySafetyTalks(page) {
const at = await db.get('safety_talk_att', { employee_id: 'eq.' + S.emp }).catch(() => []); if (!at.length) return;
const ts = await db.get('safety_talks', { id: 'in.(' + at.map(a => a.talk_id).join(',') + ')', order: 'held_on.desc' }).catch(() => []), am = Object.fromEntries(at.map(a => [a.talk_id, a]));
if (!page.isConnected || !ts.length) return;
page.insertAdjacentHTML('beforeend', `<div class="card" id="mysf"><h2>${esc(tr('محاضر التوعية بالسلامة'))}</h2>${tbl([{ t: 'التاريخ', h: t => fdate(t.held_on) }, { t: 'الموضوع', h: t => `<span data-nt>${esc(t.topic)}</span>${t.points ? `<div class="small muted" style="white-space:pre-wrap" data-nt>${esc(t.points)}</div>` : ''}` },
{ t: '', h: t => am[t.id].ack_at ? `<span class="badge ok">${esc(tr('أكد من التطبيق'))}</span>` : `<button type="button" class="btn sm pri" data-sfa="${esc(t.id)}">${esc(tr('حضرتها وفهمتها'))}</button>` }], ts, { search: false })}</div>`);
$$('[data-sfa]', page).forEach(b => b.onclick = () => busy(b, async () => { try { await db.rpc('safety_talk_ack', { p_talk: b.dataset.sfa }); toast(tr('تم')); route(); } catch (e) { toast(e.message); } }));
}
async function myTrainingHtml() {
if (!S.emp) return '';
const att = await db.get('training_attendees', { employee_id: 'eq.' + S.emp }).catch(() => []);
if (!att.length) return '';
const trs = await db.get('trainings', { id: 'in.(' + att.map(a => a.training_id).join(',') + ')' }); const tm = {}; trs.forEach(t => tm[t.id] = t);
return `<div class="card"><h2>تدريبي</h2>${tbl([{ t: 'الدورة', h: a => esc(uT((tm[a.training_id] || {}).title) || '') }, { t: 'التاريخ', h: a => fdate((tm[a.training_id] || {}).start_date) }, { t: 'الحالة', h: a => `<span class="badge ${TA_ST[a.status][1]}">${esc(TA_ST[a.status][0])}</span>` }, { t: 'انتهاء الشهادة', h: a => fdate(a.cert_expiry) }], att)}</div>`;
}
